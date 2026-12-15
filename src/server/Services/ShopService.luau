--!strict
-- ShopService: the Candy shop (Shared.Catalog) and the cosmetics it sells.
--   Buy(player, itemId)        spend Candy on a catalog item; it's equipped right away
--   Equip(player, itemId)      wear an owned item: a default, one bought for Candy, or one an owned pass unlocks
--   EquippedKillerSkin(player) the KillerRig skin a player Big Mike wears (KillerPlayerService.Become)
--   CandyMultiplier(player)    the passes' Candy multiplier (HeroService.AddCandy; the group bonus is separate)
-- Hero cosmetics - the flashlight colour (Head.Flashlight, made by HeroService), a Trail on the HumanoidRootPart and
-- a small gold VIP tag (lobby only, so it never gives a hiding hero away) - go on every hero character and never on
-- Big Mike's. Everything is cosmetic: nothing changes speed, health, sight or the odds of being Big Mike.
-- Publishes OwnedItems (csv of every owned item id, defaults and pass unlocks included) and EquippedKillerSkin /
-- EquippedFlashlight / EquippedTrail (catalog item ids) for ShopUi.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Catalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Catalog"))

local ShopService = {}
local ctx: any
local S: any -- Config.shop

local ATTR: { [string]: string } = {
	killerSkin = "EquippedKillerSkin",
	flashlight = "EquippedFlashlight",
	trail = "EquippedTrail",
}
local TRAIL = "ShopTrail"
local TRAIL_TOP = "ShopTrailTop"
local TRAIL_BOTTOM = "ShopTrailBottom"
local VIP_TAG = "VipTag"

local function data(player: Player): any?
	return ctx.Services.DataService.Get(player)
end

local function bought(player: Player): { [string]: boolean }
	local d = data(player)
	return if d and type(d.owned) == "table" then d.owned else {}
end

local function passes(player: Player): { [string]: boolean }
	return ctx.Services.PurchaseService.OwnedPasses(player)
end

local function equipped(player: Player, slot: string): Catalog.Item?
	local d = data(player)
	local id = if d and type(d.equipped) == "table" then d.equipped[slot] else nil
	return Catalog.effective(slot, id, bought(player), passes(player))
end

local function passName(key: string): string
	local pass = ctx.Products.passes[key]
	return if pass then pass.name else key
end

function ShopService.EquippedKillerSkin(player: Player): string
	local item = equipped(player, "killerSkin")
	return if item then item.value else "Pumpkin"
end

-- Multiplier for Candy rewards from passes (VIP, 2x). The group bonus is applied separately.
function ShopService.CandyMultiplier(player: Player): number
	local P = ctx.Services.PurchaseService
	return Catalog.multiplier(P.Owns(player, "Vip"), P.Owns(player, "DoubleCandy"), S)
end

-- Cosmetics ---------------------------------------------------------------------------------------------------------

local function inTown(player: Player): boolean
	local role = player:GetAttribute("Role")
	return role == "Hero" or role == "Killer"
end

local function isBigMike(player: Player, char: Model): boolean
	return player:GetAttribute("Role") == "Killer" or char:HasTag(ctx.Net.KILLER_TAG)
end

local function clearCosmetics(char: Model)
	local root = char:FindFirstChild("HumanoidRootPart")
	local head = char:FindFirstChild("Head")
	for _, parent in { root, head } do
		if parent then
			for _, name in { TRAIL, TRAIL_TOP, TRAIL_BOTTOM, VIP_TAG } do
				local old = parent:FindFirstChild(name)
				if old then
					old:Destroy()
				end
			end
		end
	end
end

-- Hard stripes need paired keypoints (a ColorSequence blends between neighbours).
local function stripes(a: Color3, b: Color3, bands: number): ColorSequence
	local keys = {}
	for i = 0, bands - 1 do
		local c = if i % 2 == 0 then a else b
		local t0, t1 = i / bands, (i + 1) / bands
		table.insert(keys, ColorSequenceKeypoint.new(if i == 0 then 0 else t0 + 0.001, c))
		table.insert(keys, ColorSequenceKeypoint.new(if i == bands - 1 then 1 else t1, c))
	end
	return ColorSequence.new(keys)
end

local function makeTrail(root: BasePart, value: string, hidden: boolean)
	local top = Instance.new("Attachment")
	top.Name = TRAIL_TOP
	top.Position = Vector3.new(0, 0.55, 0.45) -- behind the back (+Z is behind the root)
	top.Parent = root
	local bottom = Instance.new("Attachment")
	bottom.Name = TRAIL_BOTTOM
	bottom.Position = Vector3.new(0, -0.75, 0.45)
	bottom.Parent = root
	local c = Catalog.color(value)
	local t = Instance.new("Trail")
	t.Name = TRAIL
	t.Attachment0 = top
	t.Attachment1 = bottom
	t.Lifetime = 0.55
	t.MinLength = 0.1
	t.LightEmission = 0.6
	t.LightInfluence = 0.3
	t.FaceCamera = false
	t.Color = ColorSequence.new(c)
	t.Transparency = NumberSequence.new(0.25, 1)
	t.WidthScale = NumberSequence.new(1, 0.3)
	if value == "Ember" then
		t.Color = ColorSequence.new(c, Color3.fromRGB(170, 25, 10))
		t.LightEmission = 0.9
		t.Lifetime = 0.45
	elseif value == "Ghost" then
		t.Color = ColorSequence.new(c, Color3.new(1, 1, 1))
		t.Transparency = NumberSequence.new(0.55, 1)
		t.Lifetime = 0.9
		t.LightEmission = 0.3
	elseif value == "Candy" then
		t.Color = stripes(c, Color3.new(1, 1, 1), 8)
		t.LightEmission = 0.2
	elseif value == "Spectral" then
		t.Color = ColorSequence.new(c, Color3.fromRGB(90, 220, 255))
		t.LightEmission = 1
		t.Lifetime = 0.7
	end
	t.Enabled = not hidden
	t.Parent = root
end

local function makeVipTag(head: BasePart, visible: boolean)
	local gui = Instance.new("BillboardGui")
	gui.Name = VIP_TAG
	gui.Size = UDim2.fromOffset(44, 18)
	gui.StudsOffset = Vector3.new(0, 3, 0) -- above the name
	gui.MaxDistance = 45
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.Adornee = head
	gui.Enabled = visible
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(30, 22, 8)
	label.BackgroundTransparency = 0.2
	label.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
	label.Text = "VIP"
	label.TextColor3 = Color3.fromRGB(255, 210, 90)
	label.TextScaled = true
	label.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = label
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 210, 90)
	stroke.Thickness = 1.5
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = label
	gui.Parent = head
end

-- (Re)apply every hero cosmetic to the player's current character. Big Mike's character only ever gets cleared.
function ShopService.ApplyCosmetics(player: Player)
	local char = player.Character
	if not char then
		return
	end
	clearCosmetics(char)
	if isBigMike(player, char) then
		return
	end
	local head = char:FindFirstChild("Head") :: BasePart?
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local light = head and head:FindFirstChild("Flashlight")
	if light and light:IsA("SpotLight") then
		local item = equipped(player, "flashlight")
		light.Color = Catalog.color(if item then item.value else "Warm")
	end
	local trail = equipped(player, "trail")
	if root and trail and trail.value ~= "None" then
		makeTrail(root, trail.value, player:GetAttribute("Hidden") == true)
	end
	if head and ctx.Services.PurchaseService.Owns(player, "Vip") then
		makeVipTag(head, not inTown(player))
	end
end

local function publish(player: Player)
	if not data(player) then
		return
	end
	local b, p = bought(player), passes(player)
	local all: { [string]: boolean } = {}
	for _, item in Catalog.items do
		if Catalog.isOwned(item, b, p) then
			all[item.id] = true
		end
	end
	player:SetAttribute("OwnedItems", Catalog.toCsv(all))
	for slot, attr in ATTR do
		local item = equipped(player, slot)
		player:SetAttribute(attr, if item then item.id else "")
	end
end

-- Ownership changed (a pass, a purchase, a refund): attributes and the current character.
function ShopService.Refresh(player: Player)
	publish(player)
	ShopService.ApplyCosmetics(player)
end

-- Buy / Equip -------------------------------------------------------------------------------------------------------

function ShopService.Buy(player: Player, itemId: unknown): boolean
	local item = if type(itemId) == "string" then Catalog.byId(itemId) else nil
	local d = data(player)
	if not item or not d then
		return false
	end
	local Gate = ctx.Services.RemoteGate
	if Catalog.isOwned(item, bought(player), passes(player)) then
		Gate.Notify(player, `You already own {item.name}.`, "info")
		return false
	end
	local price = item.price
	if not price then
		Gate.Notify(player, `{item.name} comes with {passName(item.pass or "")}.`, "info")
		return false
	end
	if d.candy < price then
		Gate.Notify(player, `You need {price - d.candy} more Candy for {item.name}.`, "bad")
		return false
	end
	d.candy -= price
	d.owned[item.id] = true
	d.equipped[item.slot] = item.id
	ctx.Services.HeroService.RefreshStats(player)
	ShopService.Refresh(player)
	Gate.Notify(player, `{item.name} is yours - equipped!`, "good")
	return true
end

function ShopService.Equip(player: Player, itemId: unknown): boolean
	local item = if type(itemId) == "string" then Catalog.byId(itemId) else nil
	local d = data(player)
	if not item or not d then
		return false
	end
	if not Catalog.isOwned(item, bought(player), passes(player)) then
		ctx.Services.RemoteGate.Notify(
			player,
			if item.pass then `Unlock {item.name} with {passName(item.pass)}.` else `Buy {item.name} first.`,
			"info"
		)
		return false
	end
	d.equipped[item.slot] = item.id
	ShopService.Refresh(player)
	return true
end

-- Wiring -------------------------------------------------------------------------------------------------------------

local function onCharacter(player: Player, char: Model)
	local head = char:WaitForChild("Head", 10)
	if not head or not char:WaitForChild("HumanoidRootPart", 10) then
		return
	end
	if not isBigMike(player, char) then
		head:WaitForChild("Flashlight", 5) -- HeroService adds it on spawn; colour it once it's there
	end
	if player.Character == char then
		ShopService.ApplyCosmetics(player)
	end
end

local function onPlayer(player: Player)
	player.CharacterAdded:Connect(function(char)
		onCharacter(player, char)
	end)
	if player.Character then
		task.spawn(onCharacter, player, player.Character)
	end
	-- the VIP tag shows only out of town; a hidden hero's trail stops
	player:GetAttributeChangedSignal("Role"):Connect(function()
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		local tag = head and head:FindFirstChild(VIP_TAG)
		if tag and tag:IsA("BillboardGui") then
			tag.Enabled = not inTown(player)
		end
		if char and isBigMike(player, char) then
			clearCosmetics(char)
		end
	end)
	player:GetAttributeChangedSignal("Hidden"):Connect(function()
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local trail = root and root:FindFirstChild(TRAIL)
		if trail and trail:IsA("Trail") then
			trail.Enabled = player:GetAttribute("Hidden") ~= true
		end
	end)
end

function ShopService.Init(c)
	ctx = c
	S = c.Config.shop
end

function ShopService.Start()
	ctx.Services.DataService.OnLoaded(function(player: Player, d: any)
		if type(d.owned) ~= "table" then
			d.owned = {}
		end
		if type(d.equipped) ~= "table" then
			d.equipped = {}
		end
		ShopService.Refresh(player)
	end)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerAdded:Connect(onPlayer)
	local RG = ctx.Services.RemoteGate
	RG.On(ctx.Net.ShopBuy, function(player: Player, itemId: unknown)
		ShopService.Buy(player, itemId)
	end, { rate = 2, burst = 4 })
	RG.On(ctx.Net.ShopEquip, function(player: Player, itemId: unknown)
		ShopService.Equip(player, itemId)
	end, { rate = 4, burst = 6 })
end

return ShopService
