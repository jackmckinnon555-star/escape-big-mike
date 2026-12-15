--!strict
-- TownMap: the town map of Maple Lane (client-only; no server code).
--   Full map  M / Select (gamepad) / the MAP button toggles it; the X, B or a tap outside the map closes it.
--             The whole town, the SAFE ZONE ("SAVE TOWNSFOLK HERE") and the EXIT, a map key, and a live list
--             of the special townsfolk still in town.
--   Minimap   North-up and centred on you during HeadStart/Hunt (tap it to open the full map).
--   Markers   You (arrow), other heroes (blue, named), townsfolk (white; yellow following, "following you"
--             when they follow you; orange fleeing; hidden once rescued or caught), SPECIAL townsfolk (gold
--             star + "ROLE - Name"), unused phones, and Net.Ping alerts (red "!" for their duration).
--             Big Mike's own map shows the town, the zones, himself and pings: never heroes or townsfolk
--             (unless Config.map.killerSeesTownsfolk). Nobody else's map ever shows Big Mike.
--   Guidance  TownMapGuide: a beacon + an edge arrow to the safe zone while you lead townsfolk, and to the exit
--             once the police are here (heroes only).
-- Geometry comes from the live Workspace.Map (TownMapGeo, re-read when it changes); markers refresh ~10x a
-- second from the townsperson model attributes (DisplayName / State / LeaderUserId / Special) and player Roles.
local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Draw = require(script.Parent.TownMapDraw)
local Guide = require(script.Parent.TownMapGuide)
local Logic = require(script.Parent.TownMapLogic)
local TownMapGeo = require(script.Parent.TownMapGeo)
local Ui = require(script.Parent.Ui)

local TownMap = {}
local C = Ui.Colors
local K = Draw.Colors

local ctx: any
local cfg: any -- Config.map
local roles: { [string]: any } -- Config.specials.roles
local player: Player
local info: Instance

local TICK = 0.1 -- marker refresh (s)
local REBUILD_QUIET = 0.5 -- re-read the map this long after it stops changing

local STATE_COLOR: { [string]: Color3 } = { Home = K.folk, Following = K.following, Fleeing = K.fleeing }
local SPECIAL_RING: { [string]: Color3 } = { Following = C.text, Fleeing = K.fleeing }

-- map geometry
local geo: TownMapGeo.Geo? = nil
local mapFolder: Instance? = nil
local mapConns: { RBXScriptConnection } = {}
local dirtyAt: number? = nil

-- UI
local hudGui: ScreenGui
local fullGui: ScreenGui
local mapButton: TextButton
local guideAvoid: { GuiObject } = {} -- HUD the guide arrows step around (the minimap, Hud's banner and hero panel)
local mini: Frame
local miniCanvas: Draw.Canvas
local miniArrow: Frame
local miniArrowColor: Color3? = nil
local safePip: TextLabel
local exitPip: TextLabel
local miniSize = 170
local miniK = 1
local header: Frame
local hint: TextLabel
local mapHolder: Frame
local loading: TextLabel
local fullCanvas: Draw.Canvas
local legend: ScrollingFrame
local status: TextLabel
local fullUnit = 10 -- marker size unit of the full map (px), from its layout
local legendUnit = 0
local legendView = ""

-- state
local fullOpen = false
local lastRole = ""
local lastState = ""
local lastSelected: GuiObject? = nil
local toggleKey = Enum.KeyCode.M
local pings: { [string]: { x: number, z: number, label: string, untilAt: number } } = {}
local pingSeq = 0
-- marker keys per townsperson / phone. Strong keys (an Instance's Lua wrapper can be collected while the Instance
-- lives, which would re-key its marker); entries are pruned once the instance leaves the game.
local ids: { [Instance]: string } = {}
local idSeq = 0
local lastPrune = 0

local setOpen: (boolean) -> ()

local function role(): string
	local r = player:GetAttribute("Role")
	return if type(r) == "string" then r else "Lobby"
end

local function stateName(): string
	local s = info:GetAttribute("State")
	return if type(s) == "string" then s else "Waiting"
end

local function num(inst: Instance, name: string): number
	return tonumber(inst:GetAttribute(name)) or 0
end

local function currentView(): Logic.View
	return Logic.view(role(), cfg.killerSeesTownsfolk == true, stateName())
end

local function viewKey(v: Logic.View): string
	return `{v.heroes}{v.folk}{v.phones}{v.me}{v.killer}`
end

local function rootOf(m: Instance?): BasePart?
	if not m then
		return nil
	end
	local r = m:FindFirstChild("HumanoidRootPart")
	if r and r:IsA("BasePart") then
		return r
	end
	if m:IsA("Model") then
		return m.PrimaryPart
	end
	return nil
end

-- A stable marker key per instance.
local function idOf(inst: Instance, prefix: string): string
	local id = ids[inst]
	if not id then
		idSeq += 1
		id = `{prefix}{idSeq}`
		ids[inst] = id
	end
	return id
end

local function esc(s: string): string
	local out = string.gsub(s, "[&<>\"']", {
		["&"] = "&amp;",
		["<"] = "&lt;",
		[">"] = "&gt;",
		['"'] = "&quot;",
		["'"] = "&apos;",
	})
	return out
end

local function font(color: Color3, text: string): string
	return `<font color="#{color:ToHex()}">{text}</font>`
end

-- Markers -----------------------------------------------------------------------------------------------------

local function specialLine(f: Logic.Folk): string
	local where = "waiting at home - warn them!"
	if f.state == "Following" then
		if f.mine then
			where = "following you"
		else
			local leader = if f.leader ~= 0 then Players:GetPlayerByUserId(f.leader) else nil
			where = if leader then `following {leader.DisplayName}` else "following a hero"
		end
	elseif f.state == "Fleeing" then
		where = "fleeing Big Mike!"
	end
	return `{font(K.special, esc(f.title or f.name))}  {font(C.muted, esc(where))}`
end

-- Everything this player's map shows right now, plus the key's lines about the specials.
local function collect(view: Logic.View, b: Logic.Bounds): ({ Draw.Mark }, { string }, number)
	local marks: { Draw.Mark } = {}
	local specials: { string } = {}
	local inTown = 0
	for key, p in pings do
		table.insert(marks, {
			key = key,
			kind = "ping",
			x = p.x,
			z = p.z,
			color = K.ping,
			label = p.label,
			labelColor = K.ping,
		})
	end

	local root = rootOf(player.Character)
	if view.me and root and Logic.inside(b, root.Position.X, root.Position.Z) then
		local look = root.CFrame.LookVector
		local color = if view.killer then K.killer else K.me
		table.insert(marks, {
			key = "me",
			kind = "me",
			x = root.Position.X,
			z = root.Position.Z,
			color = color,
			rot = Logic.heading(look.X, look.Z),
			label = "YOU",
			labelColor = color,
		})
	end

	if view.heroes then
		for _, p in Players:GetPlayers() do
			if p ~= player and p:GetAttribute("Role") == "Hero" then
				local r = rootOf(p.Character)
				if r and Logic.inside(b, r.Position.X, r.Position.Z) then
					table.insert(marks, {
						key = `hero{p.UserId}`,
						kind = "hero",
						x = r.Position.X,
						z = r.Position.Z,
						color = K.hero,
						label = p.DisplayName,
						labelColor = K.hero,
					})
				end
			end
		end
	end

	if view.folk then
		for _, m in CollectionService:GetTagged(ctx.Net.RESIDENT_TAG) do
			if not m:IsDescendantOf(Workspace) then
				continue
			end
			local r = rootOf(m)
			if not r then
				continue
			end
			local f = Logic.townsperson(m:GetAttributes(), m.Name, player.UserId, roles)
			if not f.show then
				continue
			end
			inTown += 1
			local pos = r.Position
			if f.special ~= "" then
				table.insert(marks, {
					key = idOf(m, "folk"),
					kind = "special",
					x = pos.X,
					z = pos.Z,
					color = K.special,
					ring = SPECIAL_RING[f.state],
					label = if f.mine then `{f.title}  (following you)` else f.title,
					labelColor = K.special,
				})
				table.insert(specials, specialLine(f))
			else
				table.insert(marks, {
					key = idOf(m, "folk"),
					kind = "folk",
					x = pos.X,
					z = pos.Z,
					color = STATE_COLOR[f.state] or K.folk,
					label = if f.mine then "following you" else nil,
					labelColor = K.following,
				})
			end
		end
	end

	if view.phones then
		local round = Workspace:FindFirstChild("Round")
		local objectives = round and round:FindFirstChild("Objectives")
		if objectives then
			for _, m in objectives:GetChildren() do
				if m.Name ~= "Phone" or not m:IsA("Model") then
					continue
				end
				local prompt = m:FindFirstChildWhichIsA("ProximityPrompt", true)
				if prompt and prompt:GetAttribute("Active") ~= false then
					local pos = m:GetPivot().Position
					table.insert(
						marks,
						{ key = idOf(m, "phone"), kind = "phone", x = pos.X, z = pos.Z, color = K.phone }
					)
				end
			end
		end
	end
	table.sort(specials)
	return marks, specials, inTown
end

-- The live part of the map key.
local function statusText(view: Logic.View, specials: { string }, inTown: number): string
	local police = info:GetAttribute("PoliceHere") == true
	local lines: { string } = {}
	if view.killer then
		table.insert(lines, `<b>{font(K.killer, "BIG MIKE'S MAP")}</b>`)
		if not view.folk then
			table.insert(
				lines,
				`It never shows heroes or townsfolk. A hero calling the police shows up as a {font(K.ping, "!")} alert - and SENSE finds people near you.`
			)
		end
		table.insert(lines, `Heroes bring townsfolk to the {font(K.safe, "SAFE ZONE")} at the ambulance.`)
	elseif not Logic.inNight(stateName()) then
		table.insert(lines, `<b>{font(C.pumpkin, "MAPLE LANE")}</b>`)
		table.insert(
			lines,
			`When the night begins, warn the townsfolk and bring them to the {font(K.safe, "SAFE ZONE")} at the ambulance.`
		)
	else
		local saved = font(K.safe, `{math.floor(num(info, "Rescued"))} saved`)
		local lost = font(K.exitLocked, `{math.floor(num(info, "Lost"))} lost`)
		table.insert(lines, `<b>TOWNSFOLK</b>  {inTown} in town  •  {saved}  •  {lost}`)
		table.insert(lines, `<b>{font(K.special, "SPECIAL TOWNSFOLK")}</b>`)
		if #specials > 0 then
			for _, s in specials do
				table.insert(lines, s)
			end
		else
			table.insert(lines, font(C.muted, "None left in town."))
		end
	end
	if Logic.inNight(stateName()) then
		if police then
			table.insert(lines, font(K.exitOpen, "<b>EXIT OPEN</b> - escape through the north gate!"))
		else
			local policeAt = num(info, "PoliceAt")
			local left = policeAt - Workspace:GetServerTimeNow()
			table.insert(
				lines,
				if policeAt > 0 and left > 0
					then font(C.fuse, `<b>EXIT LOCKED</b> - police arrive in {math.ceil(left)}s`)
					else font(K.exitLocked, `<b>EXIT LOCKED</b> - police alarm {math.floor(num(info, "Alarm"))}%`)
			)
		end
	end
	return table.concat(lines, "\n")
end

local function refreshMarkers()
	local g = geo
	if not g or not (fullOpen or mini.Visible) then
		return
	end
	local view = currentView()
	local marks, specials, inTown = collect(view, g.bounds)
	if fullOpen then
		Draw.sync(fullCanvas, marks)
		local s = statusText(view, specials, inTown)
		if status.Text ~= s then
			status.Text = s
		end
	end
	if mini.Visible then
		-- only what the minimap's window can show: fewer frames, and nothing (like a special's star, drawn with
		-- a turned square) ever relies on the window's clipping
		local root = rootOf(player.Character)
		if root then
			local p = root.Position
			local reach = (miniSize / 2 + 16) / miniK
			local near: { Draw.Mark } = {}
			for _, m in marks do
				local _, _, out = Logic.clampSquare(m.x - p.X, m.z - p.Z, reach)
				if not out then
					table.insert(near, m)
				end
			end
			marks = near
		end
		Draw.sync(miniCanvas, marks)
	end
end

-- Map key -----------------------------------------------------------------------------------------------------

local function rebuildLegend(unit: number)
	local view = currentView()
	local vk = viewKey(view)
	if unit == legendUnit and vk == legendView then
		return
	end
	legendUnit, legendView = unit, vk
	for _, ch in legend:GetChildren() do
		if ch:IsA("GuiObject") and ch ~= status then
			ch:Destroy()
		end
	end
	local textSize = math.max(11, math.floor(unit * 1.15))
	status.TextSize = textSize
	local rows: { { kind: string, color: Color3, text: string } } = {}
	local function row(kind: string, color: Color3, text: string)
		table.insert(rows, { kind = kind, color = color, text = text })
	end
	if view.killer then
		row("zone", K.safe, "Safe zone: heroes bring townsfolk here")
		row("zone", K.exitLocked, "Exit: opens when the police arrive")
		row("me", K.killer, "You (Big Mike)")
		if view.folk then
			row("folk", K.folk, "Townsfolk")
			row("special", K.special, "Special townsfolk")
		end
		row("ping", K.ping, "Alert: someone calling the police")
	else
		row("zone", K.safe, "SAFE ZONE: bring townsfolk here")
		row("zone", K.exitLocked, "EXIT: opens when the police arrive")
		if view.me then
			row("me", K.me, "You")
		end
		row("hero", K.hero, "Other heroes")
		row("folk", K.folk, "Townsfolk: warn them")
		row("folk", K.following, "Following a hero")
		row("folk", K.fleeing, "Fleeing Big Mike")
		row("special", K.special, "SPECIAL townsfolk (perks!)")
		row("phone", K.phone, "Phone: call the police")
		row("ping", K.ping, "Alert: Big Mike was seen")
	end
	Ui.label({
		Name = "KeyTitle",
		Size = UDim2.new(1, 0, 0, textSize + 6),
		Text = "MAP KEY",
		TextColor3 = C.pumpkin,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 10,
		Parent = legend,
	})
	local rowH = math.floor(unit * 2.3)
	local glyphBox = math.floor(unit * 2.6)
	for i, r in rows do
		local f = Ui.new("Frame", {
			Name = "KeyRow",
			Size = UDim2.new(1, 0, 0, rowH),
			BackgroundTransparency = 1,
			LayoutOrder = 10 + i,
			Parent = legend,
		})
		local big = r.kind == "me" or r.kind == "special"
		local size = math.min(rowH - 2, math.floor(unit * (if big then 2 else 1.4)))
		local g = Draw.glyph(r.kind, r.color, size)
		g.Position = UDim2.new(0, math.floor(glyphBox / 2), 0.5, 0)
		g.Parent = f
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Position = UDim2.fromOffset(glyphBox + 4, 0)
		t.Size = UDim2.new(1, -(glyphBox + 4), 1, 0)
		t.FontFace = Ui.Body
		t.TextSize = textSize
		t.TextColor3 = C.text
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.TextWrapped = true
		t.Text = r.text
		t.Parent = f
	end
end

-- Layout ------------------------------------------------------------------------------------------------------

local function layoutFull()
	local size = fullGui.AbsoluteSize
	if size.X < 50 or size.Y < 50 then
		return
	end
	local g = geo
	local aspect = 0.83
	if g then
		aspect = (g.bounds.maxX - g.bounds.minX) / (g.bounds.maxZ - g.bounds.minZ)
	end
	local L = Logic.fullLayout(size.X, size.Y, aspect)
	header.Position = UDim2.fromOffset(L.header.x, L.header.y)
	header.Size = UDim2.fromOffset(L.header.w, L.header.h)
	mapHolder.Position = UDim2.fromOffset(L.map.x, L.map.y)
	mapHolder.Size = UDim2.fromOffset(L.map.w, L.map.h)
	legend.Position = UDim2.fromOffset(L.legend.x, L.legend.y)
	legend.Size = UDim2.fromOffset(L.legend.w, L.legend.h)
	fullUnit = L.unit
	if g then
		Draw.ensure(fullCanvas, g, L.unit)
		Draw.setZones(fullCanvas, info:GetAttribute("PoliceHere") == true, currentView().killer)
	end
	if fullOpen then
		rebuildLegend(fullUnit)
	end
end

local function setMiniArrow(color: Color3)
	if miniArrowColor == color and miniArrow then
		return
	end
	miniArrowColor = color
	if miniArrow then
		miniArrow:Destroy()
	end
	local px = math.floor(math.clamp(miniSize / 22, 6, 9) * 2.6)
	miniArrow = Draw.glyph("me", color, px)
	miniArrow.Name = "You"
	miniArrow.Position = UDim2.fromScale(0.5, 0.5)
	miniArrow.ZIndex = 5
	miniArrow.Parent = mini
end

local function layoutMini()
	local vp = hudGui.AbsoluteSize
	if vp.Y < 50 then
		return
	end
	-- Config.map.minimapSize px, smaller on short (phone) screens
	local s = math.floor(math.clamp(math.min(tonumber(cfg.minimapSize) or 170, vp.Y * 0.3), 90, 360))
	local changed = s ~= miniSize
	miniSize = s
	miniK = s / math.max(10, tonumber(cfg.minimapRange) or 120)
	mini.Size = UDim2.fromOffset(s, s)
	local g = geo
	if g then
		local b = g.bounds
		miniCanvas.frame.Size = UDim2.fromOffset((b.maxX - b.minX) * miniK, (b.maxZ - b.minZ) * miniK)
		Draw.ensure(miniCanvas, g, math.clamp(math.floor(s / 22), 6, 9))
		Draw.setZones(miniCanvas, info:GetAttribute("PoliceHere") == true, currentView().killer)
	end
	if changed and miniArrowColor then
		local color = miniArrowColor
		miniArrowColor = nil
		setMiniArrow(color)
	end
end

-- Map geometry ------------------------------------------------------------------------------------------------

local function rebuild()
	local map = mapFolder
	if not map or not map:IsDescendantOf(Workspace) then
		geo = nil
		Draw.clear(fullCanvas)
		Draw.clear(miniCanvas)
		Guide.set("rescue", nil)
		Guide.set("exit", nil)
		loading.Visible = true
		return
	end
	local ok, result = pcall(TownMapGeo.read, map)
	if not ok then
		warn(`[TownMap] could not read the town: {result}`)
		return
	end
	geo = result :: TownMapGeo.Geo
	loading.Visible = false
	layoutFull()
	layoutMini()
end

local function hookMap(map: Instance)
	for _, conn in mapConns do
		conn:Disconnect()
	end
	table.clear(mapConns)
	mapFolder = map
	local function changed(d: Instance)
		-- shapes only: lights, sounds and prompts coming and going don't move anything
		if d:IsA("BasePart") or d:IsA("Model") or d:IsA("Folder") then
			dirtyAt = os.clock()
		end
	end
	table.insert(mapConns, map.DescendantAdded:Connect(changed))
	table.insert(mapConns, map.DescendantRemoving:Connect(changed))
	table.insert(
		mapConns,
		map.AncestryChanged:Connect(function()
			dirtyAt = os.clock()
		end)
	)
	dirtyAt = os.clock() - REBUILD_QUIET -- read it on the next tick
end

-- Open / close and modes -----------------------------------------------------------------------------------------

local function hintText(): string
	local last = UserInputService:GetLastInputType()
	if last.Name:find("Gamepad") then
		return "SELECT or B to close"
	elseif UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Tap X to close"
	end
	return `{toggleKey.Name} to close`
end

local function onClose(_: string, st: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if st == Enum.UserInputState.Begin then
		setOpen(false)
	end
	return Enum.ContextActionResult.Sink
end

local function refreshMode()
	local r, st = role(), stateName()
	local police = info:GetAttribute("PoliceHere") == true
	local view = currentView()
	local g = geo

	-- leaving the town (caught) or the night ending closes the full map; it can be reopened
	if fullOpen and ((r ~= lastRole and r == "Caught") or (st ~= lastState and st == "Results")) then
		setOpen(false)
	end
	lastRole, lastState = r, st

	local showMini = g ~= nil and not fullOpen and Logic.showMinimap(st, r)
	if mini.Visible ~= showMini then
		mini.Visible = showMini
	end
	setMiniArrow(if view.killer then K.killer else K.me)
	exitPip.BackgroundColor3 = if police then K.exitOpen else K.exitLocked

	local rescueOn, exitOn = Logic.guides(r, st, num(player, "Followers"), police)
	Guide.set("rescue", if rescueOn and g then g.rescue else nil)
	Guide.set("exit", if exitOn and g then g.exit else nil)

	Draw.setZones(fullCanvas, police, view.killer)
	Draw.setZones(miniCanvas, police, view.killer)
	if fullOpen then
		rebuildLegend(fullUnit)
	end
end

setOpen = function(on: boolean)
	if fullOpen == on then
		return
	end
	fullOpen = on
	fullGui.Enabled = on
	if on then
		ContextActionService:BindActionAtPriority(
			"TownMapClose",
			onClose,
			false,
			Enum.ContextActionPriority.High.Value + 1,
			Enum.KeyCode.ButtonB
		)
		hint.Text = hintText()
		layoutFull()
		rebuildLegend(fullUnit)
		Ui.pop(mapHolder)
	else
		ContextActionService:UnbindAction("TownMapClose")
		local sel = GuiService.SelectedObject
		if sel and sel:IsDescendantOf(fullGui) then
			GuiService.SelectedObject = nil
		end
	end
	refreshMode()
	refreshMarkers()
end

local function onToggle(_: string, st: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if st == Enum.UserInputState.Begin then
		local before = lastSelected
		setOpen(not fullOpen)
		if input.KeyCode == Enum.KeyCode.ButtonSelect and before == nil then
			-- Roblox's own Select press can switch on gamepad UI navigation and grab a button; the map is
			-- something you look at (you keep walking), so hand the stick back to the character
			task.delay(0.05, function()
				if GuiService.SelectedObject ~= nil then
					GuiService.SelectedObject = nil
				end
			end)
		end
	end
	return Enum.ContextActionResult.Sink
end

-- Build -------------------------------------------------------------------------------------------------------

local function buildHud(pg: Instance)
	hudGui = Ui.new("ScreenGui", {
		Name = "TownMapHud",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		DisplayOrder = 6,
		Parent = pg,
	})
	mapButton = Ui.button("MAP", Color3.fromRGB(34, 62, 46), {
		Name = "MapButton",
		Position = UDim2.new(0, 12, 0.42, 54),
		Size = UDim2.fromOffset(110, 44),
		Parent = hudGui,
	}, function()
		setOpen(not fullOpen)
	end)

	mini = Ui.new("Frame", {
		Name = "Minimap",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0.32, 0),
		Size = UDim2.fromOffset(miniSize, miniSize),
		BackgroundColor3 = K.canvas,
		ClipsDescendants = true,
		Visible = false,
		Parent = hudGui,
	}, { Ui.corner(6), Ui.stroke(C.pumpkin, 2, 0.35) })
	miniCanvas = Draw.canvas(mini, false, true)
	setMiniArrow(K.me)
	Ui.label({
		Name = "North",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 2),
		Size = UDim2.fromOffset(18, 14),
		Text = "N",
		TextColor3 = C.text,
		ZIndex = 6,
		Parent = mini,
	})
	safePip = Draw.tag(mini, "SAFE", K.canvas, 11, K.safe)
	exitPip = Draw.tag(mini, "EXIT", K.canvas, 11, K.exitLocked)
	for _, pip in { safePip, exitPip } do
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
		pip.ZIndex = 6
		pip.Visible = false
	end
	-- a small corner button opens the full map; the rest of the minimap lets touches through to the camera
	local open = Ui.button("+", Color3.fromRGB(34, 62, 46), {
		Name = "Open",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -3, 1, -3),
		Size = UDim2.fromOffset(26, 26),
		Selectable = false,
		ZIndex = 7,
		Parent = mini,
	}, function()
		setOpen(true)
	end)
	local pad = open:FindFirstChildOfClass("UIPadding")
	if pad then
		pad:Destroy() -- Ui.button's 6 px padding leaves no room for the "+" at this size
	end
end

local function buildFull(pg: Instance)
	fullGui = Ui.new("ScreenGui", {
		Name = "TownMapFull",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		DisplayOrder = 7, -- over the HUD (5), under the Second Chance popup (20)
		Enabled = false,
		Parent = pg,
	})
	-- dim everything (reaching past the safe-area insets); a tap outside the map closes it
	local backdrop = Ui.new("TextButton", {
		Name = "Backdrop",
		Position = UDim2.fromOffset(-300, -300),
		Size = UDim2.new(1, 600, 1, 600),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.25,
		AutoButtonColor = false,
		Text = "",
		Selectable = false,
		Parent = fullGui,
	})
	backdrop.Activated:Connect(function()
		setOpen(false)
	end)

	header = Ui.new("Frame", {
		Name = "Header",
		BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.15,
		Active = true,
		Parent = fullGui,
	}, { Ui.corner(10), Ui.stroke(C.pumpkin, 1.5, 0.4) })
	Ui.label({
		Name = "Title",
		Position = UDim2.fromScale(0.02, 0.1),
		Size = UDim2.fromScale(0.5, 0.8),
		FontFace = Ui.Title,
		TextColor3 = C.pumpkin,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "MAPLE LANE - TOWN MAP",
		Parent = header,
	})
	hint = Ui.label({
		Name = "Hint",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -60, 0.5, 0),
		Size = UDim2.new(0.4, -60, 0.5, 0),
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
		Parent = header,
	})
	local close = Ui.button("X", C.blood, {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -6, 0.5, 0),
		Size = UDim2.new(0, 44, 1, -10),
		Modal = true, -- frees a locked mouse (shift-lock / first person) while the map is up
		Parent = header,
	}, function()
		setOpen(false)
	end)
	Ui.new("UIAspectRatioConstraint", { AspectRatio = 1, Parent = close })

	mapHolder = Ui.new("Frame", {
		Name = "Map",
		BackgroundColor3 = K.canvas,
		Active = true,
		Parent = fullGui,
	}, { Ui.stroke(C.pumpkin, 2, 0.3) })
	fullCanvas = Draw.canvas(mapHolder, true, false)
	fullCanvas.frame.Size = UDim2.fromScale(1, 1)
	loading = Ui.label({
		Name = "Loading",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.8, 0.08),
		Text = "Loading the town...",
		TextColor3 = C.muted,
		ZIndex = 5,
		Parent = mapHolder,
	})

	legend = Ui.new("ScrollingFrame", {
		Name = "Key",
		BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Selectable = false,
		Active = true,
		Parent = fullGui,
	}, {
		Ui.corner(10),
		Ui.stroke(C.pumpkin, 1.5, 0.4),
		Ui.padding(10),
		Ui.new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	status = Instance.new("TextLabel")
	status.Name = "Status"
	status.BackgroundTransparency = 1
	status.Size = UDim2.fromScale(1, 0)
	status.AutomaticSize = Enum.AutomaticSize.Y
	status.FontFace = Ui.Body
	status.TextSize = 14
	status.TextColor3 = C.text
	status.TextXAlignment = Enum.TextXAlignment.Left
	status.TextYAlignment = Enum.TextYAlignment.Top
	status.RichText = true
	status.TextWrapped = true
	status.LayoutOrder = 1
	status.Text = ""
	status.Parent = legend
end

-- A zone pinned to the minimap's edge while it is out of range (on the minimap itself otherwise).
local function placePip(pip: TextLabel, z: TownMapGeo.Zone, p: Vector3, half: number)
	local ox, oy, out = Logic.clampSquare((z.cx - p.X) * miniK, (z.cz - p.Z) * miniK, half - 18)
	pip.Visible = out
	if out then
		pip.Position = UDim2.new(0.5, ox, 0.5, oy)
	end
end

-- Per frame (after the camera): slide the minimap under you and place the guide arrows.
local function step()
	local root = rootOf(player.Character)
	local g = geo
	if mini.Visible and g and root then
		local b = g.bounds
		local p = root.Position
		local half = miniSize / 2
		miniCanvas.frame.Position = UDim2.fromOffset(half - (p.X - b.minX) * miniK, half - (p.Z - b.minZ) * miniK)
		local look = root.CFrame.LookVector
		miniArrow.Rotation = Logic.heading(look.X, look.Z)
		placePip(safePip, g.rescue, p, half)
		placePip(exitPip, g.exit, p, half)
	end
	Guide.step(if role() == "Hero" then root else nil, mapButton, guideAvoid)
end

function TownMap.init(c)
	ctx = c
	cfg = c.Config.map
	roles = (c.Config.specials and c.Config.specials.roles) or {}
	player = c.player
	info = c.info
	local ok, keyCode = pcall(function()
		return (Enum.KeyCode :: any)[cfg.toggleKey]
	end)
	if ok and typeof(keyCode) == "EnumItem" then
		toggleKey = keyCode :: Enum.KeyCode
	end

	local pg = player:WaitForChild("PlayerGui")
	buildHud(pg)
	buildFull(pg)
	local guideGui = Ui.new("ScreenGui", {
		Name = "TownMapGuide",
		ResetOnSpawn = false,
		IgnoreGuiInset = true, -- viewport coordinates, to match Camera:WorldToViewportPoint
		ScreenInsets = Enum.ScreenInsets.None,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 6,
		Parent = pg,
	})
	Guide.init(guideGui)
	-- the arrows step around the minimap and the Hud's banner (top), hero panel (bottom) and the wardrobe box above
	-- it (in that order: off the panel, then off the box). Hud builds its gui before the map (init.client.luau);
	-- a missing element is simply not avoided.
	table.insert(guideAvoid, mini)
	local hud = pg:FindFirstChild("EscapeHud")
	for _, name in { "Banner", "HeroPanel", "Hiding" } do
		local g = hud and hud:FindFirstChild(name)
		if g and g:IsA("GuiObject") then
			table.insert(guideAvoid, g)
		end
	end

	ContextActionService:BindActionAtPriority(
		"TownMapToggle",
		onToggle,
		false,
		Enum.ContextActionPriority.High.Value,
		toggleKey,
		Enum.KeyCode.ButtonSelect
	)

	-- the town: built by the server at start-up, re-read if it is ever replaced or changed
	Workspace.ChildAdded:Connect(function(child)
		if child.Name == "Map" then
			hookMap(child)
		end
	end)
	local existing = Workspace:FindFirstChild("Map")
	if existing then
		hookMap(existing)
	end

	task.spawn(function()
		ctx.remotes:WaitForChild(ctx.Net.Ping).OnClientEvent:Connect(function(pos: any, label: any, seconds: any)
			if typeof(pos) ~= "Vector3" then
				return
			end
			pingSeq += 1
			pings[`ping{pingSeq}`] = {
				x = pos.X,
				z = pos.Z,
				label = if type(label) == "string" then label else "",
				untilAt = os.clock() + math.clamp(tonumber(seconds) or 4, 0.5, 30),
			}
			refreshMarkers()
		end)
	end)

	fullGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutFull)
	hudGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutMini)
	player:GetAttributeChangedSignal("Role"):Connect(refreshMode)
	player:GetAttributeChangedSignal("Followers"):Connect(refreshMode)
	info.AttributeChanged:Connect(function(name: string)
		if name == "State" or name == "PoliceHere" then
			refreshMode()
		end
	end)
	UserInputService.LastInputTypeChanged:Connect(function()
		if fullOpen then
			hint.Text = hintText()
		end
	end)

	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		lastSelected = GuiService.SelectedObject
		acc += dt
		if acc < TICK then
			return
		end
		acc = 0
		if dirtyAt and os.clock() - dirtyAt >= REBUILD_QUIET then
			dirtyAt = nil
			rebuild()
		end
		local now = os.clock()
		for key, p in pings do
			if p.untilAt <= now then
				pings[key] = nil
			end
		end
		if now - lastPrune > 5 then
			lastPrune = now
			for inst in ids do
				if not inst:IsDescendantOf(game) then
					ids[inst] = nil
				end
			end
		end
		refreshMode()
		refreshMarkers()
	end)
	RunService:BindToRenderStep("TownMapStep", Enum.RenderPriority.Camera.Value + 2, step)
	layoutMini()
	refreshMode()
end

return TownMap
