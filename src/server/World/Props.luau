--!strict
-- Props: every reusable scenery and gameplay object, built from plain Parts (no meshes, no unions, no assets).
-- Each builder takes a parent and a ground-level CFrame whose -Z is the object's front.
local Build = require(script.Parent.Build)

local Props = {}

local C = {
	pumpkin = Color3.fromRGB(222, 110, 24),
	pumpkinDark = Color3.fromRGB(176, 78, 16),
	glow = Color3.fromRGB(255, 176, 48),
	stem = Color3.fromRGB(78, 88, 40),
	metalDark = Color3.fromRGB(40, 42, 46),
	lamp = Color3.fromRGB(255, 206, 140),
	bark = Color3.fromRGB(66, 50, 40),
	deadBark = Color3.fromRGB(74, 68, 62),
	stone = Color3.fromRGB(104, 104, 110),
	wood = Color3.fromRGB(98, 72, 50),
	fence = Color3.fromRGB(150, 140, 125),
	hay = Color3.fromRGB(196, 160, 82),
	black = Color3.fromRGB(16, 16, 18),
}
Props.Colors = C

local LEAF_COLORS = {
	Color3.fromRGB(196, 84, 22),
	Color3.fromRGB(164, 44, 30),
	Color3.fromRGB(204, 138, 36),
	Color3.fromRGB(120, 62, 30),
}

function Props.jackOLantern(parent: Instance, cf: CFrame, size: number, withLight: boolean): Model
	local m = Build.model(parent, "JackOLantern")
	local center = cf * CFrame.new(0, size * 0.42, 0)
	local body = Build.ball(m, size, center.Position, C.pumpkin, Enum.Material.SmoothPlastic, false)
	body.Size = Vector3.new(size, size, size)
	-- two side lobes give the squashed pumpkin silhouette
	Build.ball(
		m,
		size * 0.82,
		(center * CFrame.new(size * 0.22, -size * 0.06, 0)).Position,
		C.pumpkinDark,
		Enum.Material.SmoothPlastic,
		false
	)
	Build.ball(
		m,
		size * 0.82,
		(center * CFrame.new(-size * 0.22, -size * 0.06, 0)).Position,
		C.pumpkinDark,
		Enum.Material.SmoothPlastic,
		false
	)
	local face = -size * 0.47
	for _, x in { -0.2, 0.2 } do
		Build.decor(
			m,
			Vector3.new(size * 0.16, size * 0.16, 0.2),
			center * CFrame.new(x * size, size * 0.12, face) * CFrame.Angles(0, 0, math.rad(45)),
			C.glow,
			Enum.Material.Neon
		)
	end
	Build.decor(
		m,
		Vector3.new(size * 0.5, size * 0.1, 0.2),
		center * CFrame.new(0, -size * 0.14, face),
		C.glow,
		Enum.Material.Neon
	)
	for _, x in { -0.16, 0, 0.16 } do -- teeth notches
		Build.decor(
			m,
			Vector3.new(size * 0.07, size * 0.07, 0.24),
			center * CFrame.new(x * size, -size * 0.08, face) * CFrame.Angles(0, 0, math.rad(45)),
			C.glow,
			Enum.Material.Neon
		)
	end
	Build.cylinder(
		m,
		size * 0.2,
		size * 0.12,
		(center * CFrame.new(0, size * 0.42, 0)).Position,
		C.stem,
		Enum.Material.Wood,
		false
	)
	if withLight then
		Build.light(body, Color3.fromRGB(255, 140, 40), 12, 1.6, false)
	end
	return m
end

function Props.streetLight(parent: Instance, cf: CFrame, flicker: boolean): Model
	local m = Build.model(parent, "StreetLight")
	Build.cylinder(m, 16, 0.7, cf.Position, C.metalDark, Enum.Material.Metal, true)
	Build.decor(m, Vector3.new(0.4, 0.4, 4), cf * CFrame.new(0, 15.6, -1.8), C.metalDark, Enum.Material.Metal)
	local head = Build.decor(m, Vector3.new(1.4, 0.5, 1.8), cf * CFrame.new(0, 15.2, -3.6), C.lamp, Enum.Material.Neon)
	Build.light(head, C.lamp, 32, 1.2, flicker):SetAttribute("Powered", true) -- electric (PowerService)
	return m
end

function Props.tree(parent: Instance, cf: CFrame, rng: Random): Model
	local m = Build.model(parent, "Tree")
	local h = rng:NextNumber(9, 13)
	Build.cylinder(m, h, rng:NextNumber(1.4, 2), cf.Position, C.bark, Enum.Material.Wood, true)
	for i = 1, 3 do
		local d = rng:NextNumber(7, 10.5)
		local off = Vector3.new(rng:NextNumber(-2.4, 2.4), h + rng:NextNumber(-1, 2.5), rng:NextNumber(-2.4, 2.4))
		Build.ball(
			m,
			d,
			cf.Position + off,
			LEAF_COLORS[(i + rng:NextInteger(0, 3)) % #LEAF_COLORS + 1],
			Enum.Material.Grass,
			false
		)
	end
	return m
end

function Props.deadTree(parent: Instance, cf: CFrame, rng: Random): Model
	local m = Build.model(parent, "DeadTree")
	local h = rng:NextNumber(12, 17)
	Build.cylinder(m, h, rng:NextNumber(1.2, 1.7), cf.Position, C.deadBark, Enum.Material.Wood, true)
	for i = 1, 4 do
		local y = h * (0.45 + i * 0.12)
		local yaw = rng:NextNumber(0, math.pi * 2)
		local len = rng:NextNumber(4, 7)
		local tilt = math.rad(rng:NextNumber(35, 60))
		local branch = CFrame.new(cf.Position + Vector3.new(0, y, 0))
			* CFrame.Angles(0, yaw, 0)
			* CFrame.Angles(0, 0, tilt)
			* CFrame.new(len / 2, 0, 0)
		Build.decor(m, Vector3.new(len, 0.45, 0.45), branch, C.deadBark, Enum.Material.Wood)
	end
	return m
end

function Props.car(parent: Instance, cf: CFrame, color: Color3): Model
	local m = Build.model(parent, "Car")
	Build.solid(m, Vector3.new(6.4, 2.4, 13), cf * CFrame.new(0, 2.2, 0), color, Enum.Material.SmoothPlastic).Name =
		"Body"
	Build.solid(
		m,
		Vector3.new(5.8, 2.1, 6.4),
		cf * CFrame.new(0, 4.4, 0.6),
		Color3.fromRGB(30, 34, 40),
		Enum.Material.Glass,
		{ Transparency = 0.15 }
	)
	for _, x in { -3, 3 } do
		for _, z in { -4.2, 4.2 } do
			local w = Build.decor(
				m,
				Vector3.new(1, 2.6, 2.6),
				cf * CFrame.new(x, 1.3, z),
				C.black,
				Enum.Material.SmoothPlastic
			)
			w.Shape = Enum.PartType.Cylinder
		end
	end
	for _, x in { -2.2, 2.2 } do
		Build.decor(
			m,
			Vector3.new(1.2, 0.5, 0.2),
			cf * CFrame.new(x, 2.6, -6.55),
			Color3.fromRGB(200, 200, 170),
			Enum.Material.Neon
		).Name =
			"Headlight"
		-- v4: tail lights, dark until a car alarm flashes them (DistractionService)
		Build.decor(
			m,
			Vector3.new(1.2, 0.5, 0.2),
			cf * CFrame.new(x, 2.6, 6.55),
			Color3.fromRGB(90, 16, 16),
			Enum.Material.SmoothPlastic
		).Name =
			"Taillight"
	end
	return m
end

-- Tombstone styles: 1 (or nil) a rounded slab, 2 a cross, 3 an obelisk, 4 a low marker with flowers. Every style
-- draws the same five numbers from `rng` in the same order, so picking a style never reshuffles the seeded town.
function Props.tombstone(parent: Instance, cf: CFrame, rng: Random, style: number?): Model
	local m = Build.model(parent, "Tombstone")
	local w, h = rng:NextNumber(2.4, 3.4), rng:NextNumber(3, 4.6)
	local tilt = CFrame.Angles(math.rad(rng:NextNumber(-7, 7)), 0, math.rad(rng:NextNumber(-6, 6)))
	local c = Build.shade(C.stone, rng:NextNumber(0.75, 1.1))
	-- low scenery: the giant Big Mike wades through it (Build.LOW_GROUP), so a tilted slab can't wedge him
	local low = { CollisionGroup = Build.LOW_GROUP }
	local base = cf * tilt
	if style == 2 then
		Build.solid(m, Vector3.new(w, 0.5, 1.2), base * CFrame.new(0, -0.05, 0), c, Enum.Material.Slate, low)
		Build.solid(
			m,
			Vector3.new(0.7, h + 0.6, 0.7),
			base * CFrame.new(0, (h + 0.6) / 2, 0),
			c,
			Enum.Material.Slate,
			low
		)
		Build.decor(m, Vector3.new(w * 0.85, 0.6, 0.6), base * CFrame.new(0, h * 0.78, 0), c, Enum.Material.Slate)
	elseif style == 3 then
		-- the shaft tops out under 5.5: nothing in town a hero can stand on is more than ~6 studs up
		Build.solid(m, Vector3.new(w, 0.8, w * 0.8), base * CFrame.new(0, 0.1, 0), c, Enum.Material.Slate, low)
		Build.solid(
			m,
			Vector3.new(w * 0.42, h, w * 0.42),
			base * CFrame.new(0, 0.5 + h / 2, 0),
			Build.shade(c, 1.08),
			Enum.Material.Marble,
			low
		)
		Build.decor(
			m,
			Vector3.new(w * 0.3, w * 0.3, w * 0.3),
			base * CFrame.new(0, 0.5 + h, 0) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
			Build.shade(c, 1.08),
			Enum.Material.Marble
		)
	elseif style == 4 then
		Build.solid(
			m,
			Vector3.new(w * 1.2, h * 0.5, 0.9),
			base * CFrame.new(0, h * 0.25 - 0.2, 0),
			c,
			Enum.Material.Slate,
			low
		)
		for i, x in { -0.3, 0.3 } do
			Build.decor(
				m,
				Vector3.new(0.6, 0.6, 0.6),
				cf * CFrame.new(x * w, 0.3, -1),
				if i == 1 then Color3.fromRGB(150, 40, 60) else Color3.fromRGB(196, 170, 70),
				Enum.Material.Fabric,
				{ Shape = Enum.PartType.Ball }
			)
		end
	else
		Build.solid(m, Vector3.new(w, h, 0.8), base * CFrame.new(0, h / 2 - 0.3, 0), c, Enum.Material.Slate, low)
		local cap = Build.decor(
			m,
			Vector3.new(0.8, w, w),
			base * CFrame.new(0, h - 0.3, 0) * CFrame.Angles(0, math.rad(90), 0),
			c,
			Enum.Material.Slate
		)
		cap.Shape = Enum.PartType.Cylinder
	end
	return m
end

-- Split-rail fence from a to b (ground points). Survivors can jump it. It is only knee-high to the giant Big Mike, who
-- wades through it (Build.LOW_GROUP: a thin post under his hips would otherwise wedge him); the AI still paths
-- round through the gaps, because the fence blocks the pathfinder and his direct-move rays.
function Props.fence(parent: Instance, a: Vector3, b: Vector3, color: Color3?)
	local col = color or C.fence
	local dir = b - a
	local len = dir.Magnitude
	if len < 0.5 then
		return
	end
	local cf = CFrame.lookAt(a, b)
	local posts = math.max(1, math.floor(len / 5))
	local low = { CastShadow = false, CollisionGroup = Build.LOW_GROUP }
	for i = 0, posts do
		local p = cf * CFrame.new(0, 1.7, -len * i / posts)
		Build.solid(parent, Vector3.new(0.5, 3.4, 0.5), p, col, Enum.Material.WoodPlanks, low)
	end
	for _, y in { 1.2, 2.7 } do
		Build.solid(
			parent,
			Vector3.new(0.25, 0.35, len),
			cf * CFrame.new(0, y, -len / 2),
			col,
			Enum.Material.WoodPlanks,
			low
		)
	end
end

function Props.mailbox(parent: Instance, cf: CFrame)
	Build.solid(
		parent,
		Vector3.new(0.4, 3.6, 0.4),
		cf * CFrame.new(0, 1.8, 0),
		C.wood,
		Enum.Material.Wood,
		{ CastShadow = false, CollisionGroup = Build.LOW_GROUP }
	)
	Build.decor(parent, Vector3.new(1, 1, 1.8), cf * CFrame.new(0, 3.9, 0), C.metalDark, Enum.Material.Metal)
end

function Props.hayBale(parent: Instance, cf: CFrame)
	Build.solid(
		parent,
		Vector3.new(4, 2.4, 2.6),
		cf * CFrame.new(0, 1.2, 0),
		C.hay,
		Enum.Material.Fabric,
		{ CastShadow = false, CollisionGroup = Build.LOW_GROUP }
	)
end

-- decorOnly: the post doesn't collide either (porch and garden dressing: a thin solid post in a yard could wedge
-- the giant, and nobody needs to bump into a scarecrow)
function Props.scarecrow(parent: Instance, cf: CFrame, decorOnly: boolean?)
	local m = Build.model(parent, "Scarecrow")
	if decorOnly then
		Build.decor(m, Vector3.new(0.5, 9, 0.5), cf * CFrame.new(0, 4.5, 0), C.wood, Enum.Material.Wood)
	else
		Build.solid(m, Vector3.new(0.5, 9, 0.5), cf * CFrame.new(0, 4.5, 0), C.wood, Enum.Material.Wood)
	end
	Build.decor(m, Vector3.new(6, 0.5, 0.5), cf * CFrame.new(0, 6.8, 0), C.wood, Enum.Material.Wood)
	Build.decor(
		m,
		Vector3.new(3, 3, 1.4),
		cf * CFrame.new(0, 6.3, 0),
		Color3.fromRGB(120, 40, 36),
		Enum.Material.Fabric
	)
	Build.ball(m, 2, (cf * CFrame.new(0, 8.6, 0)).Position, Color3.fromRGB(190, 168, 120), Enum.Material.Fabric, false)
	Build.cylinder(m, 1.4, 1.4, (cf * CFrame.new(0, 9.3, 0)).Position, C.black, Enum.Material.Fabric, false)
	Build.cylinder(m, 0.15, 3, (cf * CFrame.new(0, 9.3, 0)).Position, C.black, Enum.Material.Fabric, false)
	return m
end

function Props.trashCan(parent: Instance, cf: CFrame)
	local can = Build.cylinder(parent, 3, 2, cf.Position, Color3.fromRGB(56, 66, 60), Enum.Material.Metal, true)
	can.CollisionGroup = Build.LOW_GROUP
end

-- Sign board with world-space text (sized in studs; TextScaled is set last, never TextWrapped).
function Props.sign(
	parent: Instance,
	cf: CFrame,
	width: number,
	height: number,
	title: string,
	subtitle: string?,
	color: Color3?
): BasePart
	local board =
		Build.solid(parent, Vector3.new(width, height, 0.6), cf, Color3.fromRGB(44, 32, 26), Enum.Material.WoodPlanks)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	-- TextScaled stops at 100 px, so a tall board needs fewer pixels per stud or its title stays small
	gui.PixelsPerStud = math.clamp(math.floor(240 / height), 12, 40)
	gui.LightInfluence = 0
	gui.Parent = board
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(0.94, if subtitle then 0.62 else 0.9)
	t.Position = UDim2.fromScale(0.03, 0.04)
	t.FontFace = Font.fromEnum(Enum.Font.Creepster)
	t.TextColor3 = color or Color3.fromRGB(255, 140, 26)
	t.TextStrokeTransparency = 0.4
	t.Text = title
	t.TextScaled = true
	t.Parent = gui
	if subtitle then
		local s = Instance.new("TextLabel")
		s.BackgroundTransparency = 1
		s.Size = UDim2.fromScale(0.94, 0.28)
		s.Position = UDim2.fromScale(0.03, 0.68)
		s.FontFace = Font.fromEnum(Enum.Font.GothamBold)
		s.TextColor3 = Color3.fromRGB(236, 228, 210)
		s.Text = subtitle
		s.TextScaled = true -- wraps on its own; never assign TextWrapped (it silently clears TextScaled)
		s.Parent = gui
	end
	return board
end

-- A ProximityPrompt for one role. The client shows it only to that role (attribute "For"); the server never
-- toggles Enabled on it, it sets the "Active" attribute instead, and re-checks the role when it fires.
function Props.prompt(
	parent: Instance,
	action: string,
	object: string,
	hold: number,
	forRole: string,
	distance: number?
): ProximityPrompt
	local p = Instance.new("ProximityPrompt")
	p.ActionText = action
	p.ObjectText = object
	p.HoldDuration = hold
	p.MaxActivationDistance = distance or 8
	p.RequiresLineOfSight = false
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	p:SetAttribute("For", forRole)
	p:SetAttribute("Active", true)
	p.Parent = parent
	return p
end

export type Closet = {
	model: Model,
	prompt: ProximityPrompt, -- "Hide" (heroes)
	searchPrompt: ProximityPrompt, -- "Search" (Big Mike)
	inside: CFrame, -- where a hidden character's root goes
	exit: CFrame, -- where it comes out
	peek: CFrame, -- camera for the hidden player (looking out through the slats)
	front: Vector3, -- where Big Mike stands to drag someone out
}

-- Wardrobe hide spot. The upper door is slats, so the hider can peek out between them.
function Props.closet(parent: Instance, cf: CFrame, color: Color3): Closet
	local m = Build.model(parent, "Wardrobe")
	local W, H, D, T = 5.4, 8.6, 3.8, 0.4
	local function panel(size: Vector3, offset: CFrame): BasePart
		return Build.solid(m, size, cf * offset, color, Enum.Material.WoodPlanks, { CastShadow = false })
	end
	panel(Vector3.new(W, H, T), CFrame.new(0, H / 2, D / 2 - T / 2)) -- back
	panel(Vector3.new(T, H, D), CFrame.new(-W / 2 + T / 2, H / 2, 0))
	panel(Vector3.new(T, H, D), CFrame.new(W / 2 - T / 2, H / 2, 0))
	panel(Vector3.new(W, T, D), CFrame.new(0, H - T / 2, 0)) -- top
	panel(Vector3.new(W, T, D), CFrame.new(0, T / 2, 0)) -- floor
	local doorColor = Build.shade(color, 0.85)
	local door = Build.solid(
		m,
		Vector3.new(W - 2 * T, 4.6, T),
		cf * CFrame.new(0, 2.7, -D / 2 + T / 2),
		doorColor,
		Enum.Material.WoodPlanks
	)
	door.Name = "Door"
	for i = 0, 6 do -- thin slats from y = 5.05 to 8.0 with wide gaps, so a hider can watch the room
		Build.solid(
			m,
			Vector3.new(W - 2 * T, 0.2, T),
			cf * CFrame.new(0, 5.15 + i * 0.46, -D / 2 + T / 2),
			doorColor,
			Enum.Material.WoodPlanks,
			{ CastShadow = false }
		)
	end
	local att = Instance.new("Attachment")
	att.CFrame = CFrame.new(0, 0, -T / 2 - 0.1)
	att.Parent = door
	local hidePrompt = Props.prompt(att, "Hide", "Wardrobe", 0.2, "Hero")
	-- the giant Big Mike's root rides ~6 studs up and his body keeps him ~3 studs off the door: reach further
	local searchPrompt = Props.prompt(att, "Search", "Wardrobe", 0.6, "Killer", 12)
	local exit = cf * CFrame.new(0, 3.2, -D / 2 - 2.6)
	-- where Big Mike stands to search or drag someone out: far enough out that his ~2.5-stud radius fits
	local front = (cf * CFrame.new(0, 0, -D / 2 - 3.5)).Position
	for _, p in { hidePrompt, searchPrompt } do
		-- what HideService measures reach from, so the client can hide a prompt the server would refuse (Net.luau)
		p:SetAttribute("ReachAt", front)
		p:SetAttribute("ReachExit", exit)
	end
	return {
		model = m,
		prompt = hidePrompt,
		searchPrompt = searchPrompt,
		inside = cf * CFrame.new(0, 3.2, 0.2),
		exit = exit,
		peek = cf * CFrame.new(0, 6.5, -D / 2 + 1.4),
		front = front,
	}
end

-- Rotary phone on a table: "Call the police" (heroes only).
function Props.phone(parent: Instance, cf: CFrame): (Model, ProximityPrompt)
	local m = Build.model(parent, "Phone")
	m:AddTag("Static") -- v4: it crackles when Big Mike is near (client/Fear)
	local red = Color3.fromRGB(150, 28, 28)
	local body =
		Build.decor(m, Vector3.new(1.1, 0.45, 0.9), cf * CFrame.new(0, 0.22, 0), red, Enum.Material.SmoothPlastic)
	body.Name = "Body"
	Build.decor(
		m,
		Vector3.new(1.3, 0.3, 0.3),
		cf * CFrame.new(0, 0.6, 0),
		Build.shade(red, 0.8),
		Enum.Material.SmoothPlastic,
		{ Shape = Enum.PartType.Cylinder }
	)
	Build.decor(
		m,
		Vector3.new(0.05, 0.6, 0.6),
		cf * CFrame.new(0, 0.46, -0.1) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(230, 226, 214),
		Enum.Material.SmoothPlastic,
		{ Shape = Enum.PartType.Cylinder }
	)
	Build.light(body, Color3.fromRGB(255, 80, 60), 5, 0.8, false)
	m.PrimaryPart = body
	return m, Props.prompt(body, "Call the police", "Phone", 3, "Hero", 9)
end

-- An item lying on a surface (Bat, Pan or Medkit) with a pick-up prompt (heroes only).
function Props.item(parent: Instance, kind: string, cf: CFrame): (Model, ProximityPrompt)
	local m = Build.model(parent, kind)
	local main: Part
	if kind == "Bat" then
		main = Build.decor(
			m,
			Vector3.new(3.4, 0.45, 0.45),
			cf * CFrame.new(0, 0.25, 0),
			Color3.fromRGB(196, 150, 96),
			Enum.Material.Wood,
			{
				Shape = Enum.PartType.Cylinder,
			}
		)
		Build.decor(
			m,
			Vector3.new(0.9, 0.5, 0.5),
			cf * CFrame.new(-1.3, 0.25, 0),
			Color3.fromRGB(30, 30, 30),
			Enum.Material.Fabric,
			{
				Shape = Enum.PartType.Cylinder,
			}
		)
	elseif kind == "Pan" then
		main = Build.decor(
			m,
			Vector3.new(0.25, 1.9, 1.9),
			cf * CFrame.new(0, 0.14, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(40, 40, 44),
			Enum.Material.Metal,
			{
				Shape = Enum.PartType.Cylinder,
			}
		)
		Build.decor(
			m,
			Vector3.new(1.8, 0.2, 0.3),
			cf * CFrame.new(1.7, 0.14, 0),
			Color3.fromRGB(30, 26, 24),
			Enum.Material.Wood
		)
	else
		main = Build.decor(
			m,
			Vector3.new(1.4, 0.9, 1),
			cf * CFrame.new(0, 0.45, 0),
			Color3.fromRGB(236, 236, 236),
			Enum.Material.SmoothPlastic
		)
		Build.decor(
			m,
			Vector3.new(0.7, 0.2, 1.04),
			cf * CFrame.new(0, 0.5, 0),
			Color3.fromRGB(210, 30, 30),
			Enum.Material.SmoothPlastic
		)
		Build.decor(
			m,
			Vector3.new(0.22, 0.6, 1.04),
			cf * CFrame.new(0, 0.5, 0),
			Color3.fromRGB(210, 30, 30),
			Enum.Material.SmoothPlastic
		)
	end
	main.Name = "Main"
	Build.light(main, Color3.fromRGB(255, 236, 200), 6, 0.6, false)
	m.PrimaryPart = main
	local label = if kind == "Bat" then "Baseball Bat" elseif kind == "Pan" then "Frying Pan" else "First Aid Kit"
	return m, Props.prompt(main, "Pick up", label, 0.3, "Hero", 9)
end

-- The Tool a hero carries. Handle runs along -Z from the grip.
function Props.tool(kind: string): Tool
	local tool = Instance.new("Tool")
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.TopSurface = Enum.SurfaceType.Smooth
	handle.BottomSurface = Enum.SurfaceType.Smooth
	local function extra(size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Size = size
		p.Color = color
		p.Material = material
		p.Shape = shape or Enum.PartType.Block
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CFrame = handle.CFrame * offset
		local w = Instance.new("Weld")
		w.Part0 = handle
		w.Part1 = p
		w.C0 = offset
		w.Parent = p
		p.Parent = tool
	end
	if kind == "Bat" then
		tool.Name = "Baseball Bat"
		tool.ToolTip = "Swing to stun Big Mike (2 hits)"
		handle.Size = Vector3.new(0.4, 0.4, 3.6)
		handle.Color = Color3.fromRGB(196, 150, 96)
		handle.Material = Enum.Material.Wood
		extra(Vector3.new(0.6, 0.6, 1.8), CFrame.new(0, 0, -0.9), Color3.fromRGB(206, 160, 104), Enum.Material.Wood)
		tool.Grip = CFrame.new(0, 0, 1.3)
	elseif kind == "Pan" then
		tool.Name = "Frying Pan"
		tool.ToolTip = "Swing to stun Big Mike (1 hit)"
		handle.Size = Vector3.new(0.3, 0.2, 2)
		handle.Color = Color3.fromRGB(30, 26, 24)
		handle.Material = Enum.Material.Wood
		extra(
			Vector3.new(0.22, 1.9, 1.9),
			CFrame.new(0, 0, -1.8) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(40, 40, 44),
			Enum.Material.Metal,
			Enum.PartType.Cylinder
		)
		tool.Grip = CFrame.new(0, 0, 0.6)
	else
		tool.Name = "First Aid Kit"
		tool.ToolTip = "Use to heal a wound (stand still)"
		handle.Size = Vector3.new(1.2, 0.8, 0.9)
		handle.Color = Color3.fromRGB(236, 236, 236)
		handle.Material = Enum.Material.SmoothPlastic
		extra(
			Vector3.new(0.6, 0.18, 0.92),
			CFrame.new(0, 0, 0),
			Color3.fromRGB(210, 30, 30),
			Enum.Material.SmoothPlastic
		)
		extra(
			Vector3.new(0.2, 0.55, 0.92),
			CFrame.new(0, 0, 0),
			Color3.fromRGB(210, 30, 30),
			Enum.Material.SmoothPlastic
		)
	end
	tool:SetAttribute("Kind", kind)
	handle.Parent = tool
	return tool
end

-- The rescue point at the south end of Maple Lane: an ambulance with flashing lights.
function Props.ambulance(parent: Instance, cf: CFrame): Model
	local m = Build.model(parent, "Ambulance")
	local white = Color3.fromRGB(234, 234, 236)
	Build.solid(m, Vector3.new(7, 6.6, 15), cf * CFrame.new(0, 4.2, 0), white, Enum.Material.SmoothPlastic)
	Build.decor(
		m,
		Vector3.new(7.08, 0.8, 15.08),
		cf * CFrame.new(0, 3.6, 0),
		Color3.fromRGB(196, 30, 30),
		Enum.Material.SmoothPlastic
	)
	Build.solid(
		m,
		Vector3.new(6.6, 2.4, 3.2),
		cf * CFrame.new(0, 5.2, -8.6),
		Color3.fromRGB(40, 46, 56),
		Enum.Material.Glass,
		{ Transparency = 0.2 }
	)
	for _, x in { -3.2, 3.2 } do
		for _, z in { -5, 5 } do
			local w = Build.decor(
				m,
				Vector3.new(1, 2.8, 2.8),
				cf * CFrame.new(x, 1.4, z),
				Props.Colors.black,
				Enum.Material.SmoothPlastic
			)
			w.Shape = Enum.PartType.Cylinder
		end
	end
	for i, x in { -2.2, 0, 2.2 } do
		local bar = Build.decor(
			m,
			Vector3.new(1.6, 0.6, 0.9),
			cf * CFrame.new(x, 7.8, -6.8),
			if i == 2 then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(255, 40, 40),
			Enum.Material.Neon
		)
		bar:AddTag("Siren")
		Build.light(bar, bar.Color, 12, 0.7, false)
	end
	return m
end

local CANDY_COLORS = {
	Color3.fromRGB(240, 70, 90),
	Color3.fromRGB(120, 200, 90),
	Color3.fromRGB(170, 90, 230),
	Color3.fromRGB(80, 170, 240),
}

-- Candy pickup: a small decor model plus an invisible touch box (the only CanTouch part).
function Props.candy(parent: Instance, pos: Vector3, rng: Random): (Model, BasePart)
	local m = Build.model(parent, "Candy")
	if rng:NextNumber() < 0.5 then
		-- candy corn
		Build.cylinder(m, 0.45, 1, pos, Color3.fromRGB(250, 200, 40), Enum.Material.SmoothPlastic, false)
		Build.cylinder(
			m,
			0.4,
			0.72,
			pos + Vector3.new(0, 0.45, 0),
			Color3.fromRGB(255, 120, 20),
			Enum.Material.Neon,
			false
		)
		Build.cylinder(
			m,
			0.35,
			0.38,
			pos + Vector3.new(0, 0.85, 0),
			Color3.fromRGB(250, 246, 236),
			Enum.Material.SmoothPlastic,
			false
		)
	else
		-- wrapped sweet
		local c = CANDY_COLORS[rng:NextInteger(1, #CANDY_COLORS)]
		local center = CFrame.new(pos + Vector3.new(0, 0.55, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0)
		Build.ball(m, 0.9, center.Position, c, Enum.Material.Neon, false)
		for _, x in { -0.75, 0.75 } do
			Build.decor(
				m,
				Vector3.new(0.6, 0.7, 0.2),
				center * CFrame.new(x, 0, 0) * CFrame.Angles(0, math.rad(90), 0),
				Build.shade(c, 0.8),
				Enum.Material.SmoothPlastic
			)
		end
	end
	local hit = Build.decor(
		m,
		Vector3.new(3, 3, 3),
		CFrame.new(pos + Vector3.new(0, 1.4, 0)),
		Color3.new(),
		Enum.Material.SmoothPlastic,
		{
			Transparency = 1,
			CanTouch = true,
		}
	)
	hit.Name = "Hitbox"
	return m, hit
end

-- Street furniture and Halloween dressing (v3, "a fuller town") ------------------------------------------------
-- The giant Big Mike's rules hold for everything below (see Build): a small solid prop is LowProp (heroes and
-- townsfolk bump into it, he wades through it), nothing solid has a top a hero could stand on more than ~6 studs
-- up, and yard, porch and room dressing is decor (no collision, no queries), so it never closes a lane, never stops
-- a prompt or a blow and never hides anyone from anyone. Small parts never cast shadows.
local LOW = { CastShadow = false, CollisionGroup = Build.LOW_GROUP }

-- World-space text on one face of a part (street-name blades, a stop sign, small boards). Never TextWrapped.
function Props.label(part: BasePart, face: Enum.NormalId, text: string, color: Color3, font: Enum.Font?)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = part
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(0.92, 0.8)
	t.Position = UDim2.fromScale(0.04, 0.1)
	t.FontFace = Font.fromEnum(font or Enum.Font.GothamBold)
	t.TextColor3 = color
	t.Text = text
	t.TextScaled = true
	t.Parent = gui
end

function Props.hydrant(parent: Instance, cf: CFrame): Model
	local m = Build.model(parent, "Hydrant")
	local red = Color3.fromRGB(176, 36, 30)
	local body = Build.cylinder(m, 2.2, 1, cf.Position, red, Enum.Material.Metal, true)
	body.CollisionGroup = Build.LOW_GROUP
	body.CastShadow = false
	Build.ball(m, 1, cf.Position + Vector3.new(0, 2.2, 0), Build.shade(red, 0.85), Enum.Material.Metal, false)
	Build.decor(m, Vector3.new(1.7, 0.45, 0.45), cf * CFrame.new(0, 1.5, 0), Build.shade(red, 0.8), Enum.Material.Metal)
	return m
end

-- A park bench facing local -Z: one low solid block (seat and legs), the backrest and arms are decor.
function Props.bench(parent: Instance, cf: CFrame, color: Color3?): Model
	local m = Build.model(parent, "Bench")
	local wood = color or Color3.fromRGB(104, 74, 50)
	Build.solid(m, Vector3.new(5, 1.9, 1.6), cf * CFrame.new(0, 0.95, 0), wood, Enum.Material.WoodPlanks, LOW)
	Build.decor(
		m,
		Vector3.new(5, 1.5, 0.3),
		cf * CFrame.new(0, 2.6, 0.75) * CFrame.Angles(math.rad(-12), 0, 0),
		wood,
		Enum.Material.WoodPlanks
	)
	for _, x in { -2.6, 2.6 } do
		Build.decor(m, Vector3.new(0.3, 1.1, 1.6), cf * CFrame.new(x, 2.3, 0), C.metalDark, Enum.Material.Metal)
	end
	return m
end

-- A stop sign on a street corner, facing the traffic that stops (local -Z), with optional street-name blades on
-- top (one along the sign, one across it; text on both sides).
function Props.stopSign(parent: Instance, cf: CFrame, names: { string }?): Model
	local m = Build.model(parent, "StopSign")
	Build.solid(
		m,
		Vector3.new(0.3, 10.6, 0.3),
		cf * CFrame.new(0, 5.3, 0),
		Color3.fromRGB(150, 150, 156),
		Enum.Material.Metal,
		LOW
	)
	-- an octagon from three plates (a band, a column and a square filling the corners), the band in front with the text
	local red = Color3.fromRGB(190, 26, 26)
	local face = cf * CFrame.new(0, 8, -0.25)
	local band =
		Build.decor(m, Vector3.new(2.4, 1, 0.1), face * CFrame.new(0, 0, -0.02), red, Enum.Material.SmoothPlastic)
	Build.decor(m, Vector3.new(1, 2.4, 0.1), face, red, Enum.Material.SmoothPlastic)
	Build.decor(m, Vector3.new(1.72, 1.72, 0.1), face, red, Enum.Material.SmoothPlastic)
	Props.label(band, Enum.NormalId.Front, "STOP", Color3.new(1, 1, 1))
	if names then
		for i, name in names do
			local blade = Build.decor(
				m,
				Vector3.new(4.2, 0.7, 0.1),
				cf * CFrame.new(0, 9.4 + (i - 1) * 0.8, 0) * CFrame.Angles(0, if i == 2 then math.rad(90) else 0, 0),
				Color3.fromRGB(34, 92, 52),
				Enum.Material.SmoothPlastic
			)
			Props.label(blade, Enum.NormalId.Front, name, Color3.new(1, 1, 1))
			Props.label(blade, Enum.NormalId.Back, name, Color3.new(1, 1, 1))
		end
	end
	return m
end

-- A coin-op newspaper box (front = local -Z).
function Props.newsBox(parent: Instance, cf: CFrame, color: Color3): Model
	local m = Build.model(parent, "NewsBox")
	Build.solid(m, Vector3.new(1.8, 3.2, 1.5), cf * CFrame.new(0, 1.6, 0), color, Enum.Material.SmoothPlastic, LOW)
	Build.decor(
		m,
		Vector3.new(1.4, 0.9, 0.06),
		cf * CFrame.new(0, 2.4, -0.78),
		Color3.fromRGB(196, 200, 206),
		Enum.Material.Glass,
		{ Transparency = 0.3 }
	)
	return m
end

-- A wooden power pole with a crossarm. Returns the two wire anchors (crossarm ends) for Props.wire.
function Props.powerPole(parent: Instance, cf: CFrame): (Vector3, Vector3)
	local m = Build.model(parent, "PowerPole")
	local wood = Color3.fromRGB(84, 66, 50)
	local pole = Build.cylinder(m, 20, 0.9, cf.Position, wood, Enum.Material.Wood, true)
	pole.CollisionGroup = Build.LOW_GROUP
	Build.decor(m, Vector3.new(6, 0.5, 0.5), cf * CFrame.new(0, 18.6, 0), wood, Enum.Material.Wood)
	for _, x in { -2.6, 2.6 } do
		Build.decor(
			m,
			Vector3.new(0.35, 0.6, 0.35),
			cf * CFrame.new(x, 19.1, 0),
			Color3.fromRGB(70, 110, 90),
			Enum.Material.Glass
		)
	end
	return (cf * CFrame.new(-2.6, 19.3, 0)).Position, (cf * CFrame.new(2.6, 19.3, 0)).Position
end

-- A straight overhead wire (decor) between two points.
function Props.wire(parent: Instance, a: Vector3, b: Vector3)
	local len = (b - a).Magnitude
	if len < 0.5 then
		return
	end
	Build.decor(
		parent,
		Vector3.new(0.12, 0.12, len),
		CFrame.lookAt(a, b) * CFrame.new(0, 0, -len / 2),
		C.black,
		Enum.Material.SmoothPlastic
	)
end

-- A bus shelter over a bench, with a BUS sign; it faces local -Z (the street). Only the bench collides.
function Props.busStop(parent: Instance, cf: CFrame): Model
	local m = Build.model(parent, "BusStop")
	Props.bench(m, cf * CFrame.new(0, 0, 0.3))
	Build.decor(m, Vector3.new(7.4, 0.3, 3.2), cf * CFrame.new(0, 8, 0.3), C.metalDark, Enum.Material.Metal)
	Build.decor(
		m,
		Vector3.new(7, 6.2, 0.15),
		cf * CFrame.new(0, 4.6, 1.75),
		Color3.fromRGB(150, 170, 186),
		Enum.Material.Glass,
		{ Transparency = 0.55 }
	)
	for _, x in { -3.55, 3.55 } do
		Build.decor(m, Vector3.new(0.25, 8, 0.25), cf * CFrame.new(x, 4, 1.75), C.metalDark, Enum.Material.Metal)
	end
	Build.decor(m, Vector3.new(0.2, 8.6, 0.2), cf * CFrame.new(-4.8, 4.3, 0), C.metalDark, Enum.Material.Metal)
	local sign = Build.decor(
		m,
		Vector3.new(1.6, 1.6, 0.12),
		cf * CFrame.new(-4.8, 7.6, 0) * CFrame.Angles(0, math.rad(90), 0),
		Color3.fromRGB(30, 80, 160),
		Enum.Material.SmoothPlastic
	)
	Props.label(sign, Enum.NormalId.Front, "BUS", Color3.new(1, 1, 1))
	Props.label(sign, Enum.NormalId.Back, "BUS", Color3.new(1, 1, 1))
	return m
end

-- A plastic yard skeleton, standing, one arm raised (decor).
function Props.skeleton(parent: Instance, cf: CFrame): Model
	local m = Build.model(parent, "Skeleton")
	local bone = Color3.fromRGB(226, 222, 206)
	local function piece(size: Vector3, offset: CFrame)
		Build.decor(m, size, cf * offset, bone, Enum.Material.SmoothPlastic)
	end
	Build.ball(m, 1.1, (cf * CFrame.new(0, 5.4, 0)).Position, bone, Enum.Material.SmoothPlastic, false)
	Build.decor(m, Vector3.new(0.7, 0.22, 0.1), cf * CFrame.new(0, 5.5, -0.52), C.black, Enum.Material.SmoothPlastic)
	piece(Vector3.new(0.3, 2, 0.3), CFrame.new(0, 3.9, 0))
	piece(Vector3.new(1.4, 0.25, 0.7), CFrame.new(0, 4.4, 0))
	piece(Vector3.new(1.1, 0.25, 0.6), CFrame.new(0, 3.85, 0))
	piece(Vector3.new(1.2, 0.4, 0.5), CFrame.new(0, 2.8, 0))
	piece(Vector3.new(0.22, 1.9, 0.22), CFrame.new(-0.9, 3.9, 0) * CFrame.Angles(0, 0, math.rad(-12)))
	piece(Vector3.new(0.22, 1.9, 0.22), CFrame.new(1.1, 5, 0) * CFrame.Angles(0, 0, math.rad(-150)))
	for _, x in { -0.35, 0.35 } do
		piece(Vector3.new(0.25, 2.6, 0.25), CFrame.new(x, 1.3, 0))
	end
	return m
end

-- An inflatable ghost about `height` studs tall (decor).
function Props.inflatableGhost(parent: Instance, cf: CFrame, height: number): Model
	local m = Build.model(parent, "InflatableGhost")
	local white = Color3.fromRGB(236, 236, 244)
	local h = height
	Build.cylinder(m, h * 0.62, h * 0.42, cf.Position, white, Enum.Material.SmoothPlastic, false)
	Build.ball(m, h * 0.42, (cf * CFrame.new(0, h * 0.62, 0)).Position, white, Enum.Material.SmoothPlastic, false)
	for _, x in { -1, 1 } do
		Build.decor(
			m,
			Vector3.new(h * 0.07, h * 0.1, 0.1),
			cf * CFrame.new(x * h * 0.08, h * 0.66, -h * 0.215),
			C.black,
			Enum.Material.SmoothPlastic
		)
		Build.decor(
			m,
			Vector3.new(h * 0.3, h * 0.08, h * 0.08),
			cf * CFrame.new(x * h * 0.26, h * 0.45, 0) * CFrame.Angles(0, 0, x * 0.5),
			white,
			Enum.Material.SmoothPlastic
		)
	end
	return m
end

-- A garden gnome with a pointed hat (decor).
function Props.gnome(parent: Instance, cf: CFrame, hat: Color3): Model
	local m = Build.model(parent, "Gnome")
	local p = cf.Position
	Build.cylinder(m, 1, 0.9, p, Color3.fromRGB(52, 84, 140), Enum.Material.SmoothPlastic, false)
	Build.ball(m, 0.6, p + Vector3.new(0, 1.25, 0), Color3.fromRGB(230, 190, 160), Enum.Material.SmoothPlastic, false)
	Build.decor(m, Vector3.new(0.5, 0.5, 0.2), cf * CFrame.new(0, 1, -0.4), Color3.new(1, 1, 1), Enum.Material.Fabric)
	Build.cylinder(m, 0.45, 0.7, p + Vector3.new(0, 1.4, 0), hat, Enum.Material.SmoothPlastic, false)
	Build.cylinder(m, 0.5, 0.35, p + Vector3.new(0, 1.85, 0), hat, Enum.Material.SmoothPlastic, false)
	return m
end

-- A kid's bike on its kickstand (decor). Wheels turn about local X.
function Props.bike(parent: Instance, cf: CFrame, color: Color3): Model
	local m = Build.model(parent, "Bike")
	local lean = cf * CFrame.Angles(0, 0, math.rad(8))
	for _, z in { -1.3, 1.3 } do
		Build.decor(
			m,
			Vector3.new(0.2, 2.2, 2.2),
			lean * CFrame.new(0, 1.1, z),
			C.black,
			Enum.Material.SmoothPlastic,
			{ Shape = Enum.PartType.Cylinder }
		)
	end
	Build.decor(m, Vector3.new(0.2, 0.2, 2.8), lean * CFrame.new(0, 1.7, 0), color, Enum.Material.Metal)
	Build.decor(m, Vector3.new(0.4, 0.15, 0.8), lean * CFrame.new(0, 2.3, 0.6), C.black, Enum.Material.Fabric)
	Build.decor(m, Vector3.new(1.2, 0.15, 0.15), lean * CFrame.new(0, 2.5, -1.1), color, Enum.Material.Metal)
	return m
end

-- A swing set (decor: a yard toy is never an obstacle), two seats, front = local -Z.
function Props.swingSet(parent: Instance, cf: CFrame, color: Color3): Model
	local m = Build.model(parent, "SwingSet")
	Build.decor(m, Vector3.new(8.6, 0.35, 0.35), cf * CFrame.new(0, 7.5, 0), color, Enum.Material.Metal)
	for _, x in { -4, 4 } do
		for _, s in { -1, 1 } do
			Build.decor(
				m,
				Vector3.new(0.3, 8, 0.3),
				cf * CFrame.new(x, 3.75, s * 1.1) * CFrame.Angles(s * 0.28, 0, 0),
				color,
				Enum.Material.Metal
			)
		end
	end
	for _, x in { -1.8, 1.8 } do
		Build.decor(m, Vector3.new(1.4, 0.2, 0.8), cf * CFrame.new(x, 2, 0), C.black, Enum.Material.Fabric)
		Build.decor(m, Vector3.new(0.08, 5.4, 0.08), cf * CFrame.new(x, 4.75, 0), C.metalDark, Enum.Material.Metal)
	end
	return m
end

-- A shrub of two overlapping balls (decor).
function Props.bush(parent: Instance, pos: Vector3, size: number, color: Color3): Model
	local m = Build.model(parent, "Bush")
	Build.ball(m, size, pos + Vector3.new(0, size * 0.3, 0), color, Enum.Material.Grass, false)
	Build.ball(
		m,
		size * 0.75,
		pos + Vector3.new(size * 0.4, size * 0.22, size * 0.15),
		Build.shade(color, 0.85),
		Enum.Material.Grass,
		false
	)
	return m
end

-- A flower bed along local X, `len` studs long (decor).
function Props.flowerBed(parent: Instance, cf: CFrame, len: number, colors: { Color3 }): Model
	local m = Build.model(parent, "FlowerBed")
	Build.decor(
		m,
		Vector3.new(len, 0.3, 2),
		cf * CFrame.new(0, 0.12, 0),
		Color3.fromRGB(58, 40, 28),
		Enum.Material.Ground
	)
	local n = math.max(2, math.floor(len / 2))
	for i = 1, n do
		Build.decor(
			m,
			Vector3.new(0.7, 0.7, 0.7),
			cf * CFrame.new(-len / 2 + (i - 0.5) * len / n, 0.55, if i % 2 == 0 then 0.4 else -0.4),
			colors[(i - 1) % #colors + 1],
			Enum.Material.Fabric,
			{ Shape = Enum.PartType.Ball }
		)
	end
	return m
end

-- A heap of raked leaves (decor).
function Props.leafPile(parent: Instance, pos: Vector3, size: number, rng: Random): Model
	local m = Build.model(parent, "LeafPile")
	local c = LEAF_COLORS[rng:NextInteger(1, #LEAF_COLORS)]
	Build.cylinder(m, 0.5, size, pos, c, Enum.Material.Fabric, false)
	Build.cylinder(m, 0.5, size * 0.7, pos + Vector3.new(0, 0.4, 0), Build.shade(c, 0.85), Enum.Material.Fabric, false)
	Build.ball(m, size * 0.45, pos + Vector3.new(0, 0.5, 0), Build.shade(c, 1.1), Enum.Material.Fabric, false)
	return m
end

-- A string of neon bulbs from a to b (decor): a dark wire and n bulbs in the given colours.
function Props.stringLights(parent: Instance, a: Vector3, b: Vector3, n: number, colors: { Color3 })
	Props.wire(parent, a, b)
	for i = 1, n do
		Build.decor(
			parent,
			Vector3.new(0.45, 0.45, 0.45),
			CFrame.new(a:Lerp(b, (i - 0.5) / n) - Vector3.new(0, 0.3, 0)),
			colors[(i - 1) % #colors + 1],
			Enum.Material.Neon,
			{ Shape = Enum.PartType.Ball }
		)
	end
end

-- A witch's cauldron with a glowing brew (decor, no light).
function Props.cauldron(parent: Instance, cf: CFrame): Model
	local m = Build.model(parent, "Cauldron")
	Build.cylinder(m, 1.5, 2.2, cf.Position, Color3.fromRGB(28, 28, 32), Enum.Material.Metal, false)
	Build.cylinder(
		m,
		0.15,
		1.9,
		cf.Position + Vector3.new(0, 1.4, 0),
		Color3.fromRGB(110, 255, 90),
		Enum.Material.Neon,
		false
	)
	return m
end

-- A wooden crate, optionally heaped with produce (pumpkins, apples, gourds) in `fill` (decor unless solid).
function Props.crate(parent: Instance, cf: CFrame, size: Vector3, fill: Color3?, solid: boolean?): Model
	local m = Build.model(parent, "Crate")
	local wood = Color3.fromRGB(132, 100, 64)
	if solid then
		Build.solid(m, size, cf * CFrame.new(0, size.Y / 2, 0), wood, Enum.Material.WoodPlanks, LOW)
	else
		Build.decor(m, size, cf * CFrame.new(0, size.Y / 2, 0), wood, Enum.Material.WoodPlanks)
	end
	if fill then
		Build.decor(
			m,
			Vector3.new(size.X * 0.9, 0.5, size.Z * 0.9),
			cf * CFrame.new(0, size.Y + 0.05, 0),
			fill,
			Enum.Material.SmoothPlastic
		)
	end
	return m
end

-- A boulder (LowProp: knee-high to the giant), two rough blocks.
function Props.rock(parent: Instance, cf: CFrame, size: number): Model
	local m = Build.model(parent, "Rock")
	local grey = Color3.fromRGB(86, 88, 92)
	Build.solid(
		m,
		Vector3.new(size, size * 0.6, size * 0.8),
		cf * CFrame.new(0, size * 0.25, 0) * CFrame.Angles(math.rad(8), math.rad(20), math.rad(-6)),
		grey,
		Enum.Material.Slate,
		LOW
	)
	Build.decor(
		m,
		Vector3.new(size * 0.55, size * 0.45, size * 0.5),
		cf * CFrame.new(size * 0.35, size * 0.35, size * 0.1) * CFrame.Angles(math.rad(-10), math.rad(35), math.rad(12)),
		Build.shade(grey, 0.85),
		Enum.Material.Slate
	)
	return m
end

-- A fallen log along local X (LowProp), with a pale cut end.
function Props.log(parent: Instance, cf: CFrame, len: number, dia: number): Model
	local m = Build.model(parent, "Log")
	Build.solid(
		m,
		Vector3.new(len, dia, dia),
		cf * CFrame.new(0, dia / 2 - 0.15, 0),
		C.bark,
		Enum.Material.Wood,
		{ Shape = Enum.PartType.Cylinder, CastShadow = false, CollisionGroup = Build.LOW_GROUP }
	)
	Build.decor(
		m,
		Vector3.new(0.1, dia * 0.86, dia * 0.86),
		cf * CFrame.new(len / 2 + 0.02, dia / 2 - 0.15, 0),
		Color3.fromRGB(176, 140, 96),
		Enum.Material.Wood,
		{ Shape = Enum.PartType.Cylinder }
	)
	return m
end

-- A little cluster of toadstools; `glow` gives them faint neon caps (decor).
function Props.mushrooms(parent: Instance, pos: Vector3, glow: boolean, rng: Random): Model
	local m = Build.model(parent, "Mushrooms")
	local cap = if glow then Color3.fromRGB(110, 220, 200) else Color3.fromRGB(176, 40, 32)
	for i = 1, 2 do
		local s = rng:NextNumber(0.6, 1.1) * (if i == 1 then 1 else 0.7)
		local p = pos + Vector3.new(rng:NextNumber(-0.8, 0.8), 0, rng:NextNumber(-0.8, 0.8))
		Build.cylinder(m, s * 0.9, s * 0.3, p, Color3.fromRGB(226, 220, 200), Enum.Material.SmoothPlastic, false)
		Build.cylinder(
			m,
			s * 0.3,
			s * 1.1,
			p + Vector3.new(0, s * 0.85, 0),
			cap,
			if glow then Enum.Material.Neon else Enum.Material.SmoothPlastic,
			false
		)
	end
	return m
end

-- Room dressing (decor): a rug, a framed picture on a wall, a floor lamp with no light, a potted plant, books.
function Props.rug(parent: Instance, cf: CFrame, size: Vector2, color: Color3)
	Build.decor(parent, Vector3.new(size.X, 0.08, size.Y), cf * CFrame.new(0, 0.14, 0), color, Enum.Material.Fabric)
	Build.decor(
		parent,
		Vector3.new(size.X * 0.7, 0.08, size.Y * 0.6),
		cf * CFrame.new(0, 0.16, 0),
		Build.shade(color, 1.35),
		Enum.Material.Fabric
	)
end

-- A picture on a wall: cf is the wall face, local -Z out into the room.
function Props.frame(parent: Instance, cf: CFrame, size: Vector2, picture: Color3)
	Build.decor(
		parent,
		Vector3.new(size.X, size.Y, 0.15),
		cf * CFrame.new(0, 0, -0.08),
		Color3.fromRGB(70, 50, 34),
		Enum.Material.Wood
	)
	Build.decor(
		parent,
		Vector3.new(size.X - 0.4, size.Y - 0.4, 0.1),
		cf * CFrame.new(0, 0, -0.13),
		picture,
		Enum.Material.SmoothPlastic
	)
end

function Props.floorLamp(parent: Instance, cf: CFrame, shade: Color3)
	Build.decor(parent, Vector3.new(0.25, 5.2, 0.25), cf * CFrame.new(0, 2.6, 0), C.metalDark, Enum.Material.Metal)
	Build.decor(
		parent,
		Vector3.new(1.4, 1.2, 1.4),
		cf * CFrame.new(0, 5.6, 0),
		shade,
		Enum.Material.Fabric,
		{ Transparency = 0.1 }
	)
end

function Props.pottedPlant(parent: Instance, pos: Vector3, leaf: Color3)
	Build.cylinder(parent, 1.4, 1.4, pos, Color3.fromRGB(150, 84, 54), Enum.Material.Slate, false)
	Build.ball(parent, 2.1, pos + Vector3.new(0, 2.2, 0), leaf, Enum.Material.Grass, false)
end

-- A short row of books along local X standing on a surface at cf.
function Props.books(parent: Instance, cf: CFrame, colors: { Color3 })
	for i, c in colors do
		Build.decor(
			parent,
			Vector3.new(0.3, 1, 0.8),
			cf * CFrame.new((i - (#colors + 1) / 2) * 0.34, 0.5, 0),
			c,
			Enum.Material.SmoothPlastic
		)
	end
end

return Props
