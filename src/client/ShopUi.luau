--!strict
-- ShopUi: the Candy shop and the Robux store (client), plus the Second Chance popup.
--   SHOP button (left edge, above MAP), only while you're out of town (lobby, caught, escaped). Gamepad: D-pad Left.
--   Panel (centred; moved down where its tabs would sit under Roblox's chat window, see fitPanel): your Candy
--     balance and Candy multiplier, and four tabs - Big Mike Masks, Flashlights, Trails, Candy &
--     Passes. Items show BUY (Candy; greyed when you can't afford it, and tapping it then shows the Candy packs),
--     EQUIP, EQUIPPED, or a VIP / MONSTER PACK lock that opens the pass prompt. The Robux tab lists the passes and
--     the Candy packs with R$ prices, the best-value pack highlighted.
--   Second Chance popup (Net.ReviveOffer): DisplayOrder 20, above the caught overlay (4); a countdown; the big
--     button fires PromptProduct("SecondChance"); "No thanks" closes it. Gamepad: X buys, B declines.
-- The server decides everything (prices, ownership, balance); this only reads attributes, leaderstats, Shared.Catalog
-- and Shared.Config.Products, and fires requests (ShopBuy, ShopEquip, PromptProduct, PromptPass). Robux prices shown
-- are the ones Roblox really charges once an item exists (GetProductInfo), Products.json's until then.
-- Gamepad (rbx-games controller kit rules): selectable buttons, focus on open and kept inside the panel, L1/R1 switch
-- tabs, B closes; nothing writes SelectedObject while a Roblox purchase prompt or the Roblox menu is up.
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Ui = require(script.Parent.Ui)

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local Catalog = require(Shared:WaitForChild("Catalog"))
local GroupLogic = require(Shared:WaitForChild("GroupBonusLogic"))
-- JSON modules (Rojo): read untyped
-- this universe's ids (Shared.Env + Shared.ProductCatalog), exactly as the server resolves them
local Products: any = (require :: any)(Shared:WaitForChild("ProductCatalog")).resolve(
	(require :: any)(ConfigFolder:WaitForChild("Products")),
	(require :: any)(Shared:WaitForChild("Env")).current((require :: any)(ConfigFolder:WaitForChild("Universes")))
)
local GroupCfg = GroupLogic.sanitize((require :: any)(ConfigFolder:WaitForChild("Group")))

local ShopUi = {}
local ctx: any
local player: Player
local info: Instance
local S: any -- Config.shop
local C = Ui.Colors

local GOLD = Color3.fromRGB(255, 210, 90)
local BLACK = Color3.new(0, 0, 0)
local BUY = Color3.fromRGB(176, 88, 16)
local EQUIP = Color3.fromRGB(44, 70, 112)
local EQUIPPED = Color3.fromRGB(30, 84, 44)
local GREY = Color3.fromRGB(58, 54, 56)
local ROBUX = Color3.fromRGB(30, 124, 58)
local PASS_LOCK: { [string]: { text: string, color: Color3 } } = {
	Vip = { text = "VIP", color = Color3.fromRGB(150, 108, 18) },
	MaskPack = { text = "MONSTER PACK", color = Color3.fromRGB(96, 46, 150) },
	DoubleCandy = { text = "2x CANDY", color = Color3.fromRGB(150, 50, 110) },
}
local PASS_ORDER = { "Vip", "DoubleCandy", "MaskPack" }
local PASS_BADGE: { [string]: string } = { Vip = "VIP", DoubleCandy = "2x", MaskPack = "MP" }
local ATTR: { [string]: string } = {
	killerSkin = "EquippedKillerSkin",
	flashlight = "EquippedFlashlight",
	trail = "EquippedTrail",
}
local TABS = {
	{ key = "killerSkin", label = "BIG MIKE MASKS", note = "Big Mike wears your mask whenever you play him." },
	{ key = "flashlight", label = "FLASHLIGHTS", note = "Your flashlight's colour in town." },
	{ key = "trail", label = "TRAILS", note = "A trail behind you in town. It stops while you hide." },
	{ key = "robux", label = "CANDY & PASSES", note = "" },
}
local ROW_H = 64

-- UI
local buttonGui: ScreenGui
local panelGui: ScreenGui
local popupGui: ScreenGui
local shopBtn: TextButton
local shopStroke: UIStroke
local shopBadge: TextLabel
local panel: Frame
local balanceLabel: TextLabel
local multLabel: TextLabel
local multInfo: TextLabel
local statusLabel: TextLabel
local list: ScrollingFrame
local tabButtons: { [string]: TextButton } = {}
local actionButtons: { [string]: TextButton } = {}
local popup: Frame
local chanceBuy: TextButton
local chanceBar: Frame
local chanceCount: TextLabel
local nudge: TextButton
local nudgeSeq = 0
local pulsing = false -- the SHOP button's gold "something to buy" pulse is on

-- state
local open = false
local dirty = true
local currentTab = "killerSkin"
local promptUntil = 0 -- a Roblox purchase prompt may be up until then: never touch SelectedObject
local lastPad = false
local lastInPanel: GuiObject? = nil
local statusSeq = 0
local chanceUntil = 0 -- os.clock() deadline of the Second Chance offer (0 = none)
local chanceTotal = 8
local chanceShown = false
local glyphs: { { img: ImageLabel, key: Enum.KeyCode } } = {}
-- Robux prices as Roblox actually charges them ("products.Key" / "passes.Key"), fetched for items with a real id,
-- so a card never shows a price other than the one the Creator Dashboard is set to (Products.json until then).
local livePrice: { [string]: number } = {}

local setOpen: (boolean) -> ()

-- helpers ------------------------------------------------------------------------------------------------------------

local function fmt(n: number): string
	local s = tostring(math.floor(n))
	local sign, digits = string.match(s, "^(-?)(%d+)$")
	if not digits then
		return s
	end
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return (sign or "") .. out
end

local function fmtMult(m: number): string
	local s = string.format("%.2f", m)
	s = (string.gsub(s, "0+$", ""))
	s = (string.gsub(s, "%.$", ""))
	return "x" .. s
end

local function remote(name: string): RemoteEvent
	return ctx.remotes:WaitForChild(name) :: RemoteEvent
end

local function role(): string
	return (player:GetAttribute("Role") :: string?) or "Lobby"
end

local function inTown(): boolean
	local r = role()
	return r == "Hero" or r == "Killer"
end

local function candy(): number
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and ls:FindFirstChild("Candy")
	return if v and v:IsA("IntValue") then v.Value else 0
end

local function ownsPass(key: string): boolean
	return player:GetAttribute("Owns" .. key) == true
end

local function ownedSet(): { [string]: boolean }
	local set = Catalog.fromCsv(player:GetAttribute("OwnedItems"))
	for _, slot in Catalog.slots do
		local d = Catalog.default(slot)
		if d then
			set[d.id] = true -- defaults are always owned, even before the server publishes
		end
	end
	return set
end

local function equippedId(slot: string): string
	local v = player:GetAttribute(ATTR[slot])
	if type(v) == "string" and v ~= "" then
		return v
	end
	local d = Catalog.default(slot)
	return if d then d.id else ""
end

local function isPadType(t: Enum.UserInputType): boolean
	return string.find(t.Name, "^Gamepad") ~= nil
end

-- Roblox's own button art, which follows the player's pad (Xbox letters / PlayStation shapes).
local function glyph(parent: Instance, key: Enum.KeyCode, anchor: Vector2, pos: UDim2, size: number): ImageLabel
	local img = Ui.new("ImageLabel", {
		Name = "PadGlyph",
		AnchorPoint = anchor,
		Position = pos,
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		Image = UserInputService:GetImageForKeyCode(key),
		Visible = lastPad,
		ZIndex = 6,
		Parent = parent,
	})
	table.insert(glyphs, { img = img, key = key })
	return img
end

local function refreshGlyphs()
	for _, g in glyphs do
		g.img.Visible = lastPad
		g.img.Image = UserInputService:GetImageForKeyCode(g.key)
	end
end

local function canFocus(): boolean
	return lastPad and os.clock() > promptUntil and not GuiService.MenuIsOpen
end

local function setStatus(text: string, color: Color3?)
	statusSeq += 1
	local seq = statusSeq
	statusLabel.Text = text
	statusLabel.TextColor3 = color or C.text
	if text ~= "" then
		task.delay(5, function()
			if statusSeq == seq then
				statusLabel.Text = ""
			end
		end)
	end
end

-- The Robux price to show: what Roblox charges once the item exists, else Products.json.
local function priceOf(group: string, key: string): number
	local entry = Products[group][key]
	return livePrice[`{group}.{key}`] or (if entry then entry.price else 0)
end

-- Can this universe sell it yet? Id 0 = not created on Roblox: Studio simulates, a live server can't (the server
-- answers "Coming soon" and never offers Second Chance), so the store shows SOON instead of a price.
local function sellable(group: string, key: string): boolean
	local entry = Products[group][key]
	return entry ~= nil and (entry.id ~= 0 or RunService:IsStudio())
end

local function chanceLabel(): string
	return `SECOND CHANCE - R$ {priceOf("products", "SecondChance")}`
end

-- Robux prompts: hand Roblox's prompt the pad (kit pitfall 16). Items with id 0 never show a Roblox prompt (Studio
-- simulates, live says "Coming soon"), so they leave the focus alone. The window ends early on the finished events,
-- or when the server turns the request down (Notify kind Catalog.REFUSED: no prompt is coming).
local function promptOpening(id: number)
	if id ~= 0 then
		promptUntil = os.clock() + 45
		if GuiService.SelectedObject ~= nil then
			GuiService.SelectedObject = nil
		end
	end
end

local function promptProduct(key: string)
	local item = Products.products[key]
	if not item then
		return
	end
	promptOpening(item.id)
	remote(ctx.Net.PromptProduct):FireServer(key)
end

local function promptPass(key: string)
	local pass = Products.passes[key]
	if not pass or ownsPass(key) then
		return
	end
	promptOpening(pass.id)
	remote(ctx.Net.PromptPass):FireServer(key)
end

-- Header: balance + multiplier ----------------------------------------------------------------------------------------

local function refreshHeader()
	balanceLabel.Text = `CANDY  {fmt(candy())}`
	local vip, double = ownsPass("Vip"), ownsPass("DoubleCandy")
	local groupState = player:GetAttribute("GroupState")
	local groupM = if GroupLogic.enabled(GroupCfg) and type(groupState) == "string"
		then GroupLogic.multiplier(groupState, GroupCfg.bonusPct)
		else 1
	local total = Catalog.multiplier(vip, double, S) * groupM
	multLabel.Text = `CANDY BONUS {fmtMult(total)}`
	multLabel.TextColor3 = if total > 1 then C.good else C.text
	local vipPct = math.floor(S.vipCandyBonus * 100 + 0.5)
	local parts = {}
	if vip then
		table.insert(parts, `VIP +{vipPct}%`)
	end
	if double then
		table.insert(parts, `2x Candy`)
	end
	if groupM > 1 then
		table.insert(parts, `Group +{GroupCfg.bonusPct}%`)
	end
	multInfo.Text = if #parts > 0 then table.concat(parts, "  |  ") else `Boost it: VIP +{vipPct}%  |  2x Candy`
end

-- Rows ----------------------------------------------------------------------------------------------------------------

local function newRow(order: number, height: number?): Frame
	return Ui.new("Frame", {
		Name = `Row{order}`,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, height or ROW_H),
		BackgroundColor3 = C.panel,
		BorderSizePixel = 0,
		Parent = list,
	}, { Ui.corner(10) })
end

local function sectionLabel(order: number, text: string)
	Ui.label({
		Name = `Section{order}`,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 22),
		Text = text,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = list,
	})
end

-- A swatch drawn from plain frames: a mask face, a lens, a trail streak, or a badge.
local function swatch(row: Frame, kind: string, color: Color3, badge: string?)
	local box = Ui.new("Frame", {
		Name = "Swatch",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(44, 44),
		BackgroundTransparency = 1,
		Parent = row,
	})
	if kind == "killerSkin" then
		local face = Ui.new("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			Parent = box,
		}, { Ui.corner(12), Ui.stroke(Color3.new(0, 0, 0), 2) })
		for _, x in { 0.3, 0.7 } do
			Ui.new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(x, 0.4),
				Size = UDim2.fromOffset(9, 7),
				BackgroundColor3 = Color3.fromRGB(20, 12, 8),
				BorderSizePixel = 0,
				Rotation = if x < 0.5 then 12 else -12,
				Parent = face,
			})
		end
		Ui.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.72),
			Size = UDim2.fromOffset(22, 4),
			BackgroundColor3 = Color3.fromRGB(20, 12, 8),
			BorderSizePixel = 0,
			Parent = face,
		})
	elseif kind == "flashlight" then
		Ui.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(34, 34),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			Parent = box,
		}, { Ui.corner(17), Ui.stroke(color, 4, 0.55) })
	elseif kind == "trail" then
		local bar = Ui.new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.new(1, 0, 0, 14),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			Parent = box,
		}, { Ui.corner(7) })
		Ui.new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(1, 0),
			}),
			Parent = bar,
		})
	else
		local tile = Ui.new("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			Parent = box,
		}, { Ui.corner(10), Ui.stroke(Color3.new(0, 0, 0), 2) })
		Ui.label({
			Size = UDim2.fromScale(1, 1),
			FontFace = Font.fromEnum(Enum.Font.GothamBlack),
			Text = badge or "",
			Parent = tile,
		})
	end
end

local function texts(row: Frame, name: string, blurb: string)
	Ui.label({
		Name = "Name",
		Position = UDim2.fromOffset(64, 8),
		Size = UDim2.new(0.64, -76, 0, 24),
		Text = name,
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = row,
	})
	Ui.label({
		Name = "Blurb",
		Position = UDim2.fromOffset(64, 33),
		Size = UDim2.new(0.64, -76, 0, row.Size.Y.Offset - 40),
		Text = blurb,
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true, -- assigned before TextScaled (Ui.label), so long blurbs take two lines
		Parent = row,
	})
end

local function action(row: Frame, id: string, text: string, color: Color3, live: boolean, onClick: () -> ()): TextButton
	local b = Ui.button(text, color, {
		Name = id,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.new(0.36, 0, 0, 42),
		AutoButtonColor = live,
		Parent = row,
	}, onClick)
	if not live then
		b.TextColor3 = C.muted
	end
	Ui.new("UISizeConstraint", { MaxSize = Vector2.new(180, 42), Parent = b })
	actionButtons[id] = b
	return b
end

local function itemRow(item: Catalog.Item, order: number, owned: { [string]: boolean }, balance: number)
	local row = newRow(order)
	swatch(row, item.slot, Catalog.color(item.value))
	local blurb = item.blurb or ""
	local passKey = item.pass
	if passKey and not owned[item.id] then
		local pass = Products.passes[passKey]
		if pass then
			blurb ..= `  -  {pass.name} R$ {priceOf("passes", passKey)}`
		end
	end
	texts(row, item.name, blurb)
	local id = "Act_" .. item.id
	local price = item.price
	if equippedId(item.slot) == item.id then
		action(row, id, "EQUIPPED", EQUIPPED, false, function() end)
	elseif owned[item.id] then
		action(row, id, "EQUIP", EQUIP, true, function()
			remote(ctx.Net.ShopEquip):FireServer(item.id)
		end)
	elseif price then
		local cost: number = price
		local can = balance >= cost
		action(row, id, `BUY  {fmt(cost)} CANDY`, if can then BUY else GREY, true, function()
			if candy() >= cost then
				remote(ctx.Net.ShopBuy):FireServer(item.id)
			else
				-- the upsell: show the Candy packs instead of a dead button
				setStatus(`You need {fmt(cost - candy())} more Candy - grab a Candy pack!`, C.fuse)
				ShopUi.showTab("robux")
			end
		end)
		if not can then
			actionButtons[id].TextColor3 = C.muted
			actionButtons[id].AutoButtonColor = false
		end
	elseif passKey then
		local lock = PASS_LOCK[passKey]
		action(
			row,
			id,
			if lock then lock.text else string.upper(passKey),
			if lock then lock.color else GREY,
			true,
			function()
				promptPass(passKey)
			end
		)
	end
end

local function robuxRows(start: number): number
	local order = start
	sectionLabel(order, "PASSES - YOURS FOREVER")
	for _, key in PASS_ORDER do
		local pass = Products.passes[key]
		if pass then
			order += 1
			local row = newRow(order, ROW_H + 12) -- pass blurbs are long: room for two lines
			local lock = PASS_LOCK[key]
			swatch(row, "badge", if lock then lock.color else GREY, PASS_BADGE[key])
			texts(row, pass.name, pass.blurb or "")
			local id = "Act_pass." .. key
			if ownsPass(key) then
				action(row, id, "OWNED", EQUIPPED, false, function() end)
			elseif not sellable("passes", key) then
				action(row, id, "SOON", GREY, false, function() end)
			else
				action(row, id, `R$ {priceOf("passes", key)}`, ROBUX, true, function()
					promptPass(key)
				end)
			end
		end
	end
	order += 1
	sectionLabel(order, "CANDY PACKS")
	local packs = {}
	local priced: { [string]: any } = {} -- the packs at the prices Roblox really charges (best value, bonus %)
	for key, p in Products.products do
		if type(p.candy) == "number" then
			table.insert(packs, key)
			priced[key] = { candy = p.candy, price = priceOf("products", key) }
		end
	end
	table.sort(packs, function(a, b)
		return priced[a].price < priced[b].price
	end)
	local best, bonus = Catalog.bestValue(priced)
	for _, key in packs do
		local p = Products.products[key]
		order += 1
		local row = newRow(order)
		local isBest = key == best and #packs > 1
		swatch(row, "badge", Catalog.color("Candy"), if p.candy >= 1000 then `{p.candy / 1000}K` else tostring(p.candy))
		local extra = if (bonus[key] or 0) > 0 then `  -  +{bonus[key]}% bonus Candy` else ""
		texts(row, p.name, (p.blurb or "") .. extra)
		if sellable("products", key) then
			action(
				row,
				"Act_product." .. key,
				`R$ {priced[key].price}`,
				if isBest then Color3.fromRGB(176, 128, 16) else ROBUX,
				true,
				function()
					promptProduct(key)
				end
			)
		else
			action(row, "Act_product." .. key, "SOON", GREY, false, function() end)
		end
		if isBest then
			Ui.stroke(GOLD, 2.5).Parent = row
			Ui.label({
				Name = "BestValue",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -14, 0, -2),
				Size = UDim2.fromOffset(92, 16),
				BackgroundColor3 = GOLD,
				BackgroundTransparency = 0,
				FontFace = Font.fromEnum(Enum.Font.GothamBlack),
				Text = "BEST VALUE",
				TextColor3 = Color3.fromRGB(40, 24, 4),
				TextStrokeTransparency = 1,
				ZIndex = 3,
				Parent = row,
			})
		end
	end
	if sellable("products", "SecondChance") then
		order += 1
		Ui.label({
			Name = "ChanceNote",
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 20),
			Text = `Second Chance (R$ {priceOf("products", "SecondChance")}) is offered the moment Big Mike catches you.`,
			TextColor3 = C.muted,
			TextStrokeTransparency = 1,
			Parent = list,
		})
	end
	return order
end

local function firstFocus(): GuiObject?
	local best: GuiObject? = nil
	local bestOrder = math.huge
	for _, b in actionButtons do
		local row = b.Parent :: GuiObject?
		local order = if row then row.LayoutOrder else math.huge
		if b.Parent and order < bestOrder then
			best, bestOrder = b, order
		end
	end
	return best or tabButtons[currentTab]
end

local function render()
	dirty = false
	local sel = GuiService.SelectedObject
	local keep = if sel and sel:IsDescendantOf(list) then sel.Name else nil
	for _, ch in list:GetChildren() do
		if ch:IsA("GuiObject") then
			ch:Destroy()
		end
	end
	table.clear(actionButtons)
	refreshHeader()
	for _, tab in TABS do
		local b = tabButtons[tab.key]
		b.BackgroundColor3 = if tab.key == currentTab then C.pumpkin else C.panel
		b.TextColor3 = if tab.key == currentTab then Color3.fromRGB(30, 14, 4) else C.text
	end
	local order = 0
	if currentTab == "robux" then
		robuxRows(order)
	else
		for _, tab in TABS do
			if tab.key == currentTab and tab.note ~= "" then
				sectionLabel(order, tab.note)
			end
		end
		local owned, balance = ownedSet(), candy()
		for _, item in Catalog.inSlot(currentTab) do
			order += 1
			itemRow(item, order, owned, balance)
		end
	end
	-- the pad keeps its place across a re-render (buying swaps the button it was on)
	if open and keep and canFocus() then
		GuiService.SelectedObject = actionButtons[keep] or firstFocus()
	end
end

function ShopUi.showTab(key: string)
	currentTab = key
	list.CanvasPosition = Vector2.zero
	render()
	if open and canFocus() then
		GuiService.SelectedObject = firstFocus()
	end
end

-- Shop button + open/close ----------------------------------------------------------------------------------------------

local function anyAffordable(): boolean
	local owned, balance = ownedSet(), candy()
	for _, item in Catalog.items do
		local price = item.price
		if price and not owned[item.id] and balance >= price then
			return true
		end
	end
	return false
end

local function onOpenKey(_: string, st: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	-- only when no other UI has the pad (the d-pad navigates menus) and no Roblox prompt or menu is up
	if st ~= Enum.UserInputState.Begin or GuiService.SelectedObject ~= nil or not canFocus() then
		return Enum.ContextActionResult.Pass
	end
	setOpen(true)
	return Enum.ContextActionResult.Sink
end

local openKeyBound = false
local function refreshButton()
	local available = not inTown()
	shopBtn.Visible = available
	local want = available and not open
	if want ~= openKeyBound then
		openKeyBound = want
		if want then
			ContextActionService:BindAction("ShopOpen", onOpenKey, false, Enum.KeyCode.DPadLeft)
		else
			ContextActionService:UnbindAction("ShopOpen")
		end
	end
	shopBadge.Visible = available and anyAffordable()
end

local function onClose(_: string, st: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if st ~= Enum.UserInputState.Begin or os.clock() < promptUntil then
		return Enum.ContextActionResult.Pass -- B on an open Robux prompt belongs to the prompt
	end
	setOpen(false)
	return Enum.ContextActionResult.Sink
end

local function onTabKey(_: string, st: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if st ~= Enum.UserInputState.Begin or os.clock() < promptUntil then
		return Enum.ContextActionResult.Pass
	end
	local idx = 1
	for i, tab in TABS do
		if tab.key == currentTab then
			idx = i
		end
	end
	idx = (idx - 1 + (if input.KeyCode == Enum.KeyCode.ButtonL1 then -1 else 1)) % #TABS + 1
	ShopUi.showTab(TABS[idx].key)
	return Enum.ContextActionResult.Sink
end

setOpen = function(on: boolean)
	if on and inTown() then
		on = false
	end
	if open == on then
		return
	end
	open = on
	panelGui.Enabled = on
	if on then
		setStatus("")
		render()
		Ui.pop(panel)
		local high = Enum.ContextActionPriority.High.Value + 2
		ContextActionService:BindActionAtPriority("ShopClose", onClose, false, high, Enum.KeyCode.ButtonB)
		ContextActionService:BindActionAtPriority(
			"ShopTabs",
			onTabKey,
			false,
			high,
			Enum.KeyCode.ButtonL1,
			Enum.KeyCode.ButtonR1
		)
		if canFocus() then
			GuiService.SelectedObject = firstFocus()
		end
	else
		ContextActionService:UnbindAction("ShopClose")
		ContextActionService:UnbindAction("ShopTabs")
		local sel = GuiService.SelectedObject
		if sel and sel:IsDescendantOf(panelGui) then
			GuiService.SelectedObject = nil
		end
		lastInPanel = nil
	end
	refreshButton()
end

-- Second Chance popup --------------------------------------------------------------------------------------------------

-- The server's rules (Catalog.secondChanceBlock) as far as the client can see them: the popup never offers what
-- the server would refuse.
local function chanceEligible(): boolean
	local left = ((info:GetAttribute("EndsAt") :: number?) or 0) - Workspace:GetServerTimeNow()
	return role() == "Caught"
		and info:GetAttribute("State") == "Hunt"
		and info:GetAttribute("PoliceHere") ~= true
		and left > S.secondChanceLastSeconds
end

local function onChanceKey(name: string, st: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if st ~= Enum.UserInputState.Begin or not chanceShown then
		return Enum.ContextActionResult.Pass
	end
	if name == "ChanceBuy" then
		ShopUi.takeChance()
	else
		ShopUi.declineChance()
	end
	return Enum.ContextActionResult.Sink
end

local function showChance(on: boolean)
	if chanceShown == on then
		return
	end
	chanceShown = on
	popupGui.Enabled = on
	if on then
		local high = Enum.ContextActionPriority.High.Value + 3
		ContextActionService:BindActionAtPriority("ChanceBuy", onChanceKey, false, high, Enum.KeyCode.ButtonX)
		ContextActionService:BindActionAtPriority("ChanceNo", onChanceKey, false, high, Enum.KeyCode.ButtonB)
		Ui.pop(popup)
	else
		ContextActionService:UnbindAction("ChanceBuy")
		ContextActionService:UnbindAction("ChanceNo")
	end
end

function ShopUi.takeChance()
	showChance(false) -- the deadline stays: a cancelled Robux prompt brings the popup back while time is left
	promptProduct("SecondChance")
end

function ShopUi.declineChance()
	chanceUntil = 0
	showChance(false)
	-- let the server drop the offer at once (it holds the night open while a caught last hero decides)
	remote(ctx.Net.DeclineSecondChance):FireServer()
end

local function onReviveOffer(seconds: unknown)
	local s = if type(seconds) == "number" then math.clamp(seconds, 1, 30) else S.secondChanceOfferSeconds
	chanceTotal = s
	chanceUntil = os.clock() + s
	if chanceEligible() then
		showChance(true)
	end
end

-- After a night: what 2x Candy would have paid (once per night, only without the pass; tap = the Robux tab).
-- It waits for the results card (Hud) to close, so it never covers it, and shows in the lobby, one tap from the shop.
local function onResults(_summary: unknown)
	local earned = player:GetAttribute("RoundCandy")
	if ownsPass("DoubleCandy") or type(earned) ~= "number" or earned <= 0 then
		return
	end
	nudgeSeq += 1
	local seq = nudgeSeq
	nudge.Visible = false
	nudge.Text = `+{fmt(earned)} CANDY TONIGHT  -  WITH 2x: +{fmt(earned * S.doubleCandy)}`
	task.delay(ctx.Config.round.resultsSeconds, function()
		if nudgeSeq ~= seq or inTown() or ownsPass("DoubleCandy") then
			return
		end
		nudge.Visible = true
		Ui.pop(nudge)
		task.delay(12, function()
			if nudgeSeq == seq then
				nudge.Visible = false
			end
		end)
	end)
end

-- Chat-safe panel placement --------------------------------------------------------------------------------------------
-- Roblox's chat window (top-left, 475 px wide, ~25% of the screen tall, plus its input bar) takes the clicks under it.
-- On PC screens narrower than ~1750 px and up to ~900 px tall the centred panel's tab row sat under it (2026-11-02), so
-- there the panel moves down until its tabs clear the chat, giving up height only if it would leave the screen.

local TABS_Y = 98 -- the tab row's top inside the panel (10 padding + title + balance)

-- The bottom-right corner of the chat window + input bar in GUI pixels, or nil while there is none.
local function chatCorner(): Vector2?
	local window = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
	if not window or not window.Enabled or window.AbsoluteSize.Y <= 0 then
		return nil
	end
	local x = window.AbsolutePosition.X + window.AbsoluteSize.X
	local y = window.AbsolutePosition.Y + window.AbsoluteSize.Y
	local bar = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	if bar and bar.Enabled and bar.AbsoluteSize.Y > 0 then
		x = math.max(x, bar.AbsolutePosition.X + bar.AbsoluteSize.X)
		y = math.max(y, bar.AbsolutePosition.Y + bar.AbsoluteSize.Y)
	end
	return Vector2.new(x, y)
end

local function fitPanel()
	local cam = Workspace.CurrentCamera
	local limit = panel and panel:FindFirstChildOfClass("UISizeConstraint")
	if not cam or not limit then
		return
	end
	-- from the viewport: a ScreenGui's AbsoluteSize still holds the old size while ViewportSize fires
	local topLeft, bottomRight = GuiService:GetGuiInset()
	local v = cam.ViewportSize
	local w, h = v.X - topLeft.X - bottomRight.X, v.Y - topLeft.Y - bottomRight.Y
	local pw = math.clamp(0.72 * w, 300, 780)
	local ph = math.clamp(0.8 * h, 300, 580)
	local top = 0.52 * h - ph / 2
	-- touch-first devices keep their layout (chat starts collapsed there)
	local touchFirst = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local corner = if touchFirst then nil else chatCorner()
	if corner and 0.5 * w - pw / 2 < corner.X and top + TABS_Y < corner.Y + 4 then
		top = corner.Y + 4 - TABS_Y
		ph = math.max(300, math.min(ph, h - 8 - top))
	end
	limit.MaxSize = Vector2.new(780, ph)
	panel.Position = UDim2.new(0.5, 0, 0, top + ph / 2)
end

-- Build ------------------------------------------------------------------------------------------------------------------

local function buildButton(pg: Instance)
	buttonGui = Ui.new("ScreenGui", {
		Name = "ShopButton",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		DisplayOrder = 6, -- with the MAP button (TownMap), under the full map (7) and the shop panel (8)
		Parent = pg,
	})
	shopBtn = Ui.button("SHOP", Color3.fromRGB(128, 62, 14), {
		Name = "ShopButton",
		Position = UDim2.new(0, 12, 0.42, 0),
		Size = UDim2.fromOffset(110, 44),
		Visible = false,
		Parent = buttonGui,
	}, function()
		setOpen(not open)
	end)
	shopStroke = shopBtn:FindFirstChildOfClass("UIStroke") :: UIStroke
	-- something new you can afford: a gold "!" and a pulsing gold edge
	shopBadge = Ui.label({
		Name = "Badge",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, 4, 0, -4), -- on the corner, clear of "SHOP" (offsets count from the 6 px padding)
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = GOLD,
		BackgroundTransparency = 0,
		FontFace = Font.fromEnum(Enum.Font.GothamBlack),
		Text = "!",
		TextColor3 = Color3.fromRGB(40, 24, 4),
		TextStrokeTransparency = 1,
		Visible = false,
		ZIndex = 5,
		Parent = shopBtn,
	})
	Ui.corner(10).Parent = shopBadge
	glyph(shopBtn, Enum.KeyCode.DPadLeft, Vector2.new(0, 0.5), UDim2.new(1, 8, 0.5, 0), 26)
	nudge = Ui.button("", Color3.fromRGB(70, 30, 70), {
		Name = "DoubleNudge",
		Position = UDim2.new(0, 12, 0.42, -52),
		Size = UDim2.fromOffset(250, 44),
		Visible = false,
		Parent = buttonGui,
	}, function()
		nudge.Visible = false
		setOpen(true)
		if open then
			ShopUi.showTab("robux")
		end
	end)
	local edge = nudge:FindFirstChildOfClass("UIStroke")
	if edge then
		edge.Color = GOLD
	end
end

local function buildPanel(pg: Instance)
	panelGui = Ui.new("ScreenGui", {
		Name = "ShopPanel",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		DisplayOrder = 8, -- over the HUD (5), the map (6/7); under the Second Chance popup (20)
		Enabled = false,
		Parent = pg,
	})
	-- dim everything (reaching past the safe-area insets); a tap outside the panel closes it
	local backdrop = Ui.new("TextButton", {
		Name = "Backdrop",
		Position = UDim2.fromOffset(-300, -300),
		Size = UDim2.new(1, 600, 1, 600),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Selectable = false,
		Text = "",
		Parent = panelGui,
	})
	backdrop.Activated:Connect(function()
		setOpen(false)
	end)
	panel = Ui.new("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.72, 0.8),
		BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.04,
		Active = true,
		SelectionGroup = true, -- the pad stays inside the shop while it's open
		SelectionBehaviorUp = Enum.SelectionBehavior.Stop,
		SelectionBehaviorDown = Enum.SelectionBehavior.Stop,
		SelectionBehaviorLeft = Enum.SelectionBehavior.Stop,
		SelectionBehaviorRight = Enum.SelectionBehavior.Stop,
		Parent = panelGui,
	}, {
		Ui.corner(14),
		Ui.stroke(C.pumpkin, 2),
		Ui.padding(10),
		Ui.new("UISizeConstraint", { MinSize = Vector2.new(300, 300), MaxSize = Vector2.new(780, 580) }),
	})
	-- keep the tabs out from under the chat (see fitPanel); the chat window loads after this and follows the screen
	local cam = Workspace.CurrentCamera
	if cam then
		cam:GetPropertyChangedSignal("ViewportSize"):Connect(fitPanel)
	end
	for _, cls in { "ChatWindowConfiguration", "ChatInputBarConfiguration" } do
		local chatConfig = TextChatService:FindFirstChildOfClass(cls)
		if chatConfig then
			chatConfig:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitPanel)
		end
	end
	fitPanel()

	-- header
	Ui.label({
		Name = "Title",
		Size = UDim2.new(1, -84, 0, 40),
		FontFace = Ui.Title,
		TextColor3 = C.pumpkin,
		Text = "THE CANDY SHOP",
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = panel,
	})
	local close = Ui.button("X", Color3.fromRGB(96, 24, 24), {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(40, 40),
		Modal = true, -- frees a locked mouse (shift-lock) while the shop is open, or nothing in it could be clicked
		Parent = panel,
	}, function()
		setOpen(false)
	end)
	glyph(close, Enum.KeyCode.ButtonB, Vector2.new(1, 0.5), UDim2.new(0, -6, 0.5, 0), 26)

	-- balance + multiplier
	local bal = Ui.new("Frame", {
		Name = "Balance",
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundColor3 = C.panel,
		BorderSizePixel = 0,
		Parent = panel,
	}, { Ui.corner(8) })
	balanceLabel = Ui.label({
		Name = "Candy",
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(0.42, -10, 1, -8),
		TextColor3 = C.fuse,
		Text = "CANDY  0",
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = bal,
	})
	multLabel = Ui.label({
		Name = "Multiplier",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 2),
		Size = UDim2.new(0.58, -10, 0.55, -2),
		Text = "CANDY BONUS x1",
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = bal,
	})
	multInfo = Ui.label({
		Name = "MultiplierInfo",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0.55, 0),
		Size = UDim2.new(0.58, -10, 0.45, -3),
		Text = "",
		TextColor3 = C.muted,
		TextStrokeTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = bal,
	})

	-- tabs
	local tabs = Ui.new("Frame", {
		Name = "Tabs",
		Position = UDim2.fromOffset(0, 88),
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Parent = panel,
	}, {
		Ui.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	for i, tab in TABS do
		tabButtons[tab.key] = Ui.button(tab.label, C.panel, {
			Name = "Tab_" .. tab.key,
			LayoutOrder = i,
			Size = UDim2.new(0.25, -5, 1, 0),
			Parent = tabs,
		}, function()
			ShopUi.showTab(tab.key)
		end)
	end
	glyph(tabButtons[TABS[1].key], Enum.KeyCode.ButtonL1, Vector2.new(0.5, 0.5), UDim2.fromScale(0, 0), 22)
	glyph(tabButtons[TABS[#TABS].key], Enum.KeyCode.ButtonR1, Vector2.new(0.5, 0.5), UDim2.fromScale(1, 0), 22)

	-- the list
	list = Ui.new("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(0, 136),
		Size = UDim2.new(1, 0, 1, -162),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = C.pumpkin,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Selectable = false,
		Parent = panel,
	}, {
		Ui.new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		Ui.new("UIPadding", { PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 4) }),
	})
	statusLabel = Ui.label({
		Name = "Status",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 20),
		Text = "",
		Parent = panel,
	})
end

local function buildPopup(pg: Instance)
	popupGui = Ui.new("ScreenGui", {
		Name = "SecondChance",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		DisplayOrder = 20, -- above the caught overlay (EscapeFx, 4) and every other screen
		Enabled = false,
		Parent = pg,
	})
	popup = Ui.new("Frame", {
		Name = "Offer",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.7),
		Size = UDim2.fromScale(0.46, 0.3),
		BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.05,
		Active = true,
		Parent = popupGui,
	}, {
		Ui.corner(14),
		Ui.stroke(C.good, 2.5),
		Ui.padding(10),
		Ui.new("UISizeConstraint", { MinSize = Vector2.new(300, 170), MaxSize = Vector2.new(560, 240) }),
	})
	Ui.label({
		Name = "Title",
		Size = UDim2.fromScale(1, 0.2),
		FontFace = Ui.Title,
		TextColor3 = C.good,
		Text = "IT'S NOT OVER YET!",
		Parent = popup,
	})
	local chance = Products.products.SecondChance
	local blurb = if chance and chance.blurb then chance.blurb else "Jump back into town once this night"
	Ui.label({
		Name = "Blurb",
		Position = UDim2.fromScale(0, 0.21),
		Size = UDim2.fromScale(1, 0.13),
		Text = blurb,
		TextColor3 = C.muted,
		Parent = popup,
	})
	local buy = Ui.button(chanceLabel(), Color3.fromRGB(30, 130, 60), {
		Name = "Buy",
		Position = UDim2.fromScale(0, 0.37),
		Size = UDim2.fromScale(1, 0.34),
		-- a shift-locked mouse is pinned to the screen centre: free it, or a caught PC player couldn't click this
		Modal = true,
		Parent = popup,
	}, function()
		ShopUi.takeChance()
	end)
	chanceBuy = buy
	local buyStroke = buy:FindFirstChildOfClass("UIStroke")
	if buyStroke then
		buyStroke.Color = GOLD -- Ui.button's own edge, gilded (a second UIStroke would be ignored)
	end
	-- The text fills the button (TextScaled), so the pad glyph and the countdown get their own 40 px margins: on top
	-- of the text they'd hide "SE..." and, worse, the price. UIPadding moves children too, hence the outward offsets.
	local pad = buy:FindFirstChildOfClass("UIPadding")
	if pad then
		pad.PaddingLeft = UDim.new(0, 40)
		pad.PaddingRight = UDim.new(0, 40)
	end
	glyph(buy, Enum.KeyCode.ButtonX, Vector2.new(0, 0.5), UDim2.new(0, -36, 0.5, 0), 30)
	chanceCount = Ui.label({
		Name = "Count",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 36, 0.5, 0),
		Size = UDim2.new(0, 34, 0.8, 0),
		FontFace = Font.fromEnum(Enum.Font.GothamBlack),
		TextColor3 = GOLD,
		Text = "8",
		ZIndex = 3,
		Parent = buy,
	})
	local barBack = Ui.new("Frame", {
		Name = "Timer",
		Position = UDim2.fromScale(0, 0.74),
		Size = UDim2.fromScale(1, 0.05),
		BackgroundColor3 = C.panel,
		BorderSizePixel = 0,
		Parent = popup,
	}, { Ui.corner(4) })
	chanceBar = Ui.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.good,
		BorderSizePixel = 0,
		Parent = barBack,
	}, { Ui.corner(4) })
	local no = Ui.button("No thanks", C.panel, {
		Name = "NoThanks",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromScale(0.42, 0.17),
		Parent = popup,
	}, function()
		ShopUi.declineChance()
	end)
	no.TextColor3 = C.muted
	glyph(no, Enum.KeyCode.ButtonB, Vector2.new(1, 0.5), UDim2.new(0, -6, 0.5, 0), 22)
end

-- Per frame: the Second Chance countdown, the shop's pad focus, the SHOP button's pulse.
local function step()
	local now = os.clock()
	if chanceShown then
		local left = chanceUntil - now
		if left <= 0 or not chanceEligible() then
			chanceUntil = 0
			showChance(false)
		else
			chanceCount.Text = tostring(math.ceil(left))
			chanceBar.Size = UDim2.fromScale(math.clamp(left / chanceTotal, 0, 1), 1)
		end
	end
	if open then
		if inTown() then
			setOpen(false)
		elseif canFocus() then
			local sel = GuiService.SelectedObject
			if sel and sel:IsDescendantOf(panel) then
				lastInPanel = sel
			elseif sel == nil or not sel:IsDescendantOf(panelGui) then
				local back = lastInPanel
				GuiService.SelectedObject = if back and back:IsDescendantOf(panel) then back else firstFocus()
			end
		end
	end
	local pulse = shopBtn.Visible and shopBadge.Visible
	if pulse ~= pulsing then
		pulsing = pulse
		shopStroke.Color = if pulse then GOLD else BLACK
		shopStroke.Transparency = 0
	end
	if pulse then
		shopStroke.Transparency = 0.35 + 0.35 * math.sin(now * 4)
	end
end

local function onDataChanged()
	if open then
		render()
	else
		dirty = true
	end
	refreshButton()
end

-- Ask Roblox what each existing item (id ~= 0) really costs; Products.json prices stay until an answer comes.
local function fetchPrices()
	local changed = false
	for _, group in { "products", "passes" } do
		local infoType = if group == "passes" then Enum.InfoType.GamePass else Enum.InfoType.Product
		for key, entry in Products[group] do
			if type(entry.id) == "number" and entry.id ~= 0 then
				local ok, res = pcall(MarketplaceService.GetProductInfo, MarketplaceService, entry.id, infoType)
				local price = if ok and type(res) == "table" then res.PriceInRobux else nil
				if type(price) == "number" and price > 0 then
					livePrice[`{group}.{key}`] = price
					changed = changed or price ~= entry.price
				end
			end
		end
	end
	if changed then
		chanceBuy.Text = chanceLabel()
		if open then
			render()
		end
	end
end

function ShopUi.init(c: any)
	ctx = c
	player = c.player
	info = c.info
	S = c.Config.shop
	lastPad = isPadType(UserInputService:GetLastInputType())
	local pg = player:WaitForChild("PlayerGui")
	buildButton(pg)
	buildPanel(pg)
	buildPopup(pg)

	player.AttributeChanged:Connect(function(name: string)
		if name == "Role" then
			if inTown() then
				setOpen(false)
				nudge.Visible = false
			end
			refreshButton()
		elseif
			name == "OwnedItems"
			or name == "GroupState"
			or string.sub(name, 1, 8) == "Equipped"
			or string.sub(name, 1, 4) == "Owns"
		then
			onDataChanged()
		end
	end)
	task.spawn(function()
		local ls = player:WaitForChild("leaderstats", 60)
		local v = ls and ls:WaitForChild("Candy", 10)
		if v and v:IsA("IntValue") then
			v.Changed:Connect(onDataChanged)
			onDataChanged()
		end
	end)

	-- server toasts also land in the panel while it's open (it covers the HUD's toast column)
	remote(c.Net.Notify).OnClientEvent:Connect(function(text: unknown, kind: unknown)
		if kind == Catalog.REFUSED then
			promptUntil = 0 -- the server turned the request down: no Roblox prompt is coming, the pad is ours again
		end
		if open and type(text) == "string" then
			setStatus(text, if kind == "good" then C.good elseif kind == "bad" then C.bad else C.text)
		end
	end)
	remote(c.Net.ReviveOffer).OnClientEvent:Connect(onReviveOffer)
	remote(c.Net.RoundResults).OnClientEvent:Connect(onResults)

	-- Roblox's purchase prompts end the "prompt is up" window; a cancelled Second Chance brings its popup back
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(_userId, productId, purchased)
		promptUntil = 0
		local chance = Products.products.SecondChance
		if
			chance
			and productId == chance.id
			and not purchased
			and chanceUntil - os.clock() > 1
			and chanceEligible()
		then
			showChance(true)
		end
	end)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function()
		promptUntil = 0
	end)

	UserInputService.LastInputTypeChanged:Connect(function(t: Enum.UserInputType)
		-- a mouse lying on the desk twitches: movement never flips us off the pad (kit pitfall 18)
		if isPadType(t) then
			lastPad = true
		elseif
			t == Enum.UserInputType.Keyboard
			or t == Enum.UserInputType.Touch
			or t == Enum.UserInputType.MouseButton1
			or t == Enum.UserInputType.MouseButton2
			or t == Enum.UserInputType.MouseWheel
		then
			lastPad = false
		else
			return
		end
		refreshGlyphs()
		if not lastPad and open then
			local sel = GuiService.SelectedObject
			if sel and sel:IsDescendantOf(panelGui) then
				GuiService.SelectedObject = nil
			end
		end
	end)

	RunService.Heartbeat:Connect(step)
	if dirty then
		refreshHeader()
	end
	refreshButton()
	task.spawn(fetchPrices)
end

return ShopUi
