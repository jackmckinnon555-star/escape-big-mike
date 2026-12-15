--!strict
-- AshbyKit: everything Dr. Theo Ashby needs that is built from Parts (no assets).
--   radio       - an emergency radio set on a counter: "Call Dr. Ashby" (heroes) and "Wreck" (a player Big Mike).
--   tranq       - the tranquilizer pistol Tool (AshbyService fires it; the client sends only an aim point).
--   description - his body: a cream shirt and charcoal trousers on a plain R15 (LoadCharacterWithHumanoidDescription).
--   dress       - his costume on that body: a tweed vest and tie, a flat cap, round glasses, a grey moustache, a
--                 notebook in his left hand, and a gold "DR. THEO ASHBY" nameplate.
-- Dr. Ashby is our own character: the retired town doctor who has studied the Big Mike legend for years. No trench
-- coat, no revolver, nothing from any film (docs/V3-PLAN.md, Track D).
local Build = require(script.Parent:WaitForChild("Build"))
local Props = require(script.Parent:WaitForChild("Props"))

local AshbyKit = {}

AshbyKit.NAME = "Dr. Theo Ashby"

local OLIVE = Color3.fromRGB(74, 84, 58)
local AMBER = Color3.fromRGB(255, 170, 60)
local DARK_DIAL = Color3.fromRGB(46, 40, 30)
local TWEED = Color3.fromRGB(116, 88, 60)
local SHIRT = Color3.fromRGB(232, 226, 210)
local TROUSERS = Color3.fromRGB(70, 64, 58)
local SKIN = Color3.fromRGB(234, 184, 146)
local GREY = Color3.fromRGB(182, 180, 174)
local TIE = Color3.fromRGB(120, 30, 36)
local LEATHER = Color3.fromRGB(86, 52, 34)
local GOLD = Color3.fromRGB(255, 205, 70)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- cylinders run along X: this stands one up

export type Radio = {
	model: Model,
	dial: BasePart,
	call: ProximityPrompt,
	wreck: ProximityPrompt,
}

-- An emergency radio set standing on a counter at cf (the set's base at cf, facing cf's LookVector): an olive metal
-- case 1.8 wide (it fits beside a shop's register), a dial that glows amber when online, a whip antenna and the
-- handset lying on top. Both prompts start inactive. No PointLight: the map's light budget is spent (v3: 8 new
-- sources), and the neon dial reads from across the shop without lighting Big Mike up.
function AshbyKit.radio(parent: Instance, cf: CFrame): Radio
	local m = Build.model(parent, "Radio")
	m:AddTag("Static") -- v4: it crackles when Big Mike is near (client/Fear)
	local case = Build.decor(m, Vector3.new(1.8, 1.2, 1), cf * CFrame.new(0, 0.6, 0), OLIVE, Enum.Material.Metal)
	case.Name = "Case"
	local dial = Build.decor(
		m,
		Vector3.new(0.9, 0.5, 0.06),
		cf * CFrame.new(-0.25, 0.7, -0.51),
		DARK_DIAL,
		Enum.Material.SmoothPlastic
	)
	dial.Name = "Dial"
	for i = 0, 1 do -- two knobs
		Build.decor(
			m,
			Vector3.new(0.12, 0.24, 0.24),
			cf * CFrame.new(0.4 + i * 0.3, 0.45, -0.54) * CFrame.Angles(0, math.rad(90), 0),
			Color3.fromRGB(28, 28, 28),
			Enum.Material.SmoothPlastic,
			{ Shape = Enum.PartType.Cylinder }
		)
	end
	-- the whip antenna, leaning back a little
	Build.decor(
		m,
		Vector3.new(3.2, 0.08, 0.08),
		cf * CFrame.new(0.65, 1.2, 0.3) * CFrame.Angles(math.rad(10), 0, 0) * CFrame.new(0, 1.6, 0) * UPRIGHT,
		Color3.fromRGB(150, 150, 150),
		Enum.Material.Metal,
		{ Shape = Enum.PartType.Cylinder }
	)
	-- the handset lying on top
	Build.decor(
		m,
		Vector3.new(1.1, 0.25, 0.3),
		cf * CFrame.new(-0.2, 1.33, 0.15),
		Color3.fromRGB(30, 30, 30),
		Enum.Material.SmoothPlastic
	)
	m.PrimaryPart = case
	local call = Props.prompt(case, "Call Dr. Ashby", "Emergency Radio", 5, "Hero", 9)
	-- a player Big Mike: the giant's root rides ~6 studs up and he stands ~3 off the counter
	local wreck = Props.prompt(case, "Wreck", "Emergency Radio", 2, "Killer", 13)
	call:SetAttribute("Active", false)
	wreck:SetAttribute("Active", false)
	return { model = m, dial = dial, call = call, wreck = wreck }
end

-- Show a radio's state: the dial glows amber while it can be used.
function AshbyKit.setRadioLit(r: Radio, lit: boolean)
	r.dial.Material = if lit then Enum.Material.Neon else Enum.Material.SmoothPlastic
	r.dial.Color = if lit then AMBER else DARK_DIAL
end

local function part(tool: Tool, handle: BasePart, size: Vector3, offset: CFrame, color: Color3, mat: Enum.Material)
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = mat
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = handle.CFrame * offset
	local w = Instance.new("Weld")
	w.Part0 = handle
	w.Part1 = p
	w.C0 = offset
	w.Parent = p
	p.Parent = tool
	return p
end

-- The tranquilizer pistol: a grip (Handle), a long barrel along -Z and a dart canister. Attribute Kind = "Tranq",
-- Uses = darts left. Tagged EscapeItem, so ItemService's cleanup takes it with the night's other items.
function AshbyKit.tranq(darts: number): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Tranq Pistol"
	tool.ToolTip = `Click to fire a dart at Big Mike ({darts} left)`
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.3, 0.9, 0.45)
	handle.Color = Color3.fromRGB(60, 44, 32)
	handle.Material = Enum.Material.Wood
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.TopSurface = Enum.SurfaceType.Smooth
	handle.BottomSurface = Enum.SurfaceType.Smooth
	handle.Parent = tool
	local steel = Color3.fromRGB(70, 74, 80)
	part(tool, handle, Vector3.new(0.3, 0.32, 1.1), CFrame.new(0, 0.5, -0.35), steel, Enum.Material.Metal)
	part(
		tool,
		handle,
		Vector3.new(1.3, 0.16, 0.16),
		CFrame.new(0, 0.55, -1.45) * CFrame.Angles(0, math.rad(90), 0),
		steel,
		Enum.Material.Metal
	).Shape =
		Enum.PartType.Cylinder
	-- the CO2 canister under the barrel, in a doctor's bright orange
	part(
		tool,
		handle,
		Vector3.new(0.8, 0.2, 0.2),
		CFrame.new(0, 0.28, -0.85) * CFrame.Angles(0, math.rad(90), 0),
		Color3.fromRGB(230, 120, 30),
		Enum.Material.SmoothPlastic
	).Shape =
		Enum.PartType.Cylinder
	tool.Grip = CFrame.new(0, -0.1, 0) * CFrame.Angles(math.rad(-90), 0, 0)
	tool:SetAttribute("Kind", "Tranq")
	tool:SetAttribute("Uses", darts)
	tool:AddTag("EscapeItem")
	return tool
end

-- Keep the pistol's tooltip in step with the darts left.
function AshbyKit.setDarts(tool: Tool, darts: number)
	tool:SetAttribute("Uses", darts)
	tool.ToolTip = if darts > 0 then `Click to fire a dart at Big Mike ({darts} left)` else "Out of darts"
end

-- His body: a plain R15 in shirt and trousers. The costume (dress) goes on after it loads.
function AshbyKit.description(): HumanoidDescription
	local d = Instance.new("HumanoidDescription")
	d.HeadColor = SKIN
	d.TorsoColor = SHIRT
	d.LeftArmColor = SHIRT
	d.RightArmColor = SHIRT
	d.LeftLegColor = TROUSERS
	d.RightLegColor = TROUSERS
	d.HeightScale = 1
	d.WidthScale = 1
	d.DepthScale = 1
	d.HeadScale = 1
	return d
end

-- A costume piece welded to a body part (massless, non-colliding, never queried: he moves, hides and is hit exactly
-- like any hero). Named "AshbyCostume" so a re-dress can find the old pieces.
local function wear(body: BasePart, size: Vector3, offset: CFrame, color: Color3, mat: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = "AshbyCostume"
	p.Size = size
	p.Color = color
	p.Material = mat
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = body.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = body
	weld.Part1 = p
	weld.C0 = offset
	weld.Parent = p
	p.Parent = body.Parent
	return p
end

-- Dress a loaded character as Dr. Ashby. Safe to call again (a new Head after an appearance load): the old pieces
-- and nameplate go first. Offsets scale with the body parts.
function AshbyKit.dress(char: Model)
	for _, d in char:GetDescendants() do
		if d.Name == "AshbyCostume" or d.Name == "AshbyPlate" then
			d:Destroy()
		end
	end
	local head = char:FindFirstChild("Head") :: BasePart?
	local torso = (char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")) :: BasePart?
	local hand = (char:FindFirstChild("LeftHand") or char:FindFirstChild("Left Arm")) :: BasePart?
	if torso then
		local s = torso.Size
		-- the tweed vest over the shirt, and a tie down its front
		wear(
			torso,
			Vector3.new(s.X * 1.06, s.Y * 0.8, s.Z * 1.2),
			CFrame.new(0, -s.Y * 0.08, 0),
			TWEED,
			Enum.Material.Fabric
		)
		wear(
			torso,
			Vector3.new(s.X * 0.13, s.Y * 0.62, 0.06),
			CFrame.new(0, s.Y * 0.06, -s.Z * 0.62),
			TIE,
			Enum.Material.Fabric
		)
		for i = 0, 2 do
			wear(
				torso,
				Vector3.new(0.12, 0.12, 0.05),
				CFrame.new(s.X * 0.16, s.Y * (0.08 - i * 0.18), -s.Z * 0.61),
				Color3.fromRGB(44, 34, 26),
				Enum.Material.SmoothPlastic
			).Shape =
				Enum.PartType.Ball
		end
	end
	if head then
		local hx, hy, hz = head.Size.X, head.Size.Y / 2, head.Size.Z
		-- a tweed flat cap: a low crown and a short brim over the eyes
		wear(
			head,
			Vector3.new(hx * 1.08, hy * 0.42, hz * 1.12),
			CFrame.new(0, hy * 0.86, 0.02),
			TWEED,
			Enum.Material.Fabric
		)
		wear(
			head,
			Vector3.new(hx * 0.96, 0.08, hz * 0.34),
			CFrame.new(0, hy * 0.7, -hz * 0.62),
			Build.shade(TWEED, 0.8),
			Enum.Material.Fabric
		)
		-- round glasses: two rims and a bridge
		for _, sgn in { -1, 1 } do
			wear(
				head,
				Vector3.new(0.05, hx * 0.3, hx * 0.3),
				CFrame.new(sgn * hx * 0.21, hy * 0.12, -hz * 0.52) * CFrame.Angles(0, math.rad(90), 0),
				Color3.fromRGB(150, 120, 60),
				Enum.Material.Metal
			).Shape =
				Enum.PartType.Cylinder
		end
		wear(
			head,
			Vector3.new(hx * 0.14, 0.05, 0.05),
			CFrame.new(0, hy * 0.14, -hz * 0.53),
			Color3.fromRGB(150, 120, 60),
			Enum.Material.Metal
		)
		-- a grey moustache
		wear(head, Vector3.new(hx * 0.4, 0.12, 0.08), CFrame.new(0, -hy * 0.28, -hz * 0.52), GREY, Enum.Material.Fabric)
		local bb = Instance.new("BillboardGui")
		bb.Name = "AshbyPlate"
		bb.Size = UDim2.fromScale(7, 1.1)
		bb.StudsOffsetWorldSpace = Vector3.new(0, 2.8, 0)
		bb.MaxDistance = 90
		bb.LightInfluence = 0
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(1, 1)
		label.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
		label.TextColor3 = GOLD
		label.TextStrokeTransparency = 0.2
		label.Text = "DR. THEO ASHBY"
		label.TextScaled = true
		label.Parent = bb
		bb.Parent = head
	end
	if hand then
		-- his notebook on the Big Mike legend
		wear(hand, Vector3.new(0.14, 0.85, 0.62), CFrame.new(0, -0.5, 0), LEATHER, Enum.Material.Fabric)
	end
end

return AshbyKit
