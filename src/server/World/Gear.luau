--!strict
-- Gear: the v4 things heroes find and use (docs/V4-PLAN.md), all built from Parts (no assets).
--   fuseBox   - a grey utility box on a pole or a wall with a status lamp (green = powered, red = blown) and a
--               "Fix the fuse box" prompt (PowerService).
--   tool      - the Fuse, the Firecracker and the Gas Can Tools (Kind attribute; ItemService gives them).
--   item      - each one lying on a surface with a "Pick up" prompt.
--   tractor   - the old tractor at the edge of the pumpkin field (TractorService).
-- Pickups glow with a neon accent instead of a PointLight: the v3 light cap holds.
local Build = require(script.Parent:WaitForChild("Build"))
local Props = require(script.Parent:WaitForChild("Props"))

local Gear = {}

local STEEL = Color3.fromRGB(120, 124, 128)
local STEEL_DARK = Color3.fromRGB(62, 64, 68)
local RED = Color3.fromRGB(176, 30, 30)
local LAMP_OK = Color3.fromRGB(90, 230, 120)
local LAMP_BROKEN = Color3.fromRGB(255, 50, 40)
local FUSE_GLASS = Color3.fromRGB(190, 230, 255)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- cylinders run along X: this stands one up

export type FuseBox = { model: Model, prompt: ProximityPrompt, lamp: BasePart, door: BasePart }

-- A utility box whose back is at cf (on a pole or a wall), facing cf.LookVector. Decor only: nothing collides, so
-- no lane narrows. The prompt starts inactive (the box is fine until the blackout).
function Gear.fuseBox(parent: Instance, cf: CFrame): FuseBox
	local m = Build.model(parent, "FuseBox")
	local body =
		Build.decor(m, Vector3.new(1.6, 2, 0.6), cf * CFrame.new(0, 0, -0.3), STEEL, Enum.Material.DiamondPlate)
	body.Name = "Body"
	local door = Build.decor(
		m,
		Vector3.new(1.4, 1.8, 0.08),
		cf * CFrame.new(0, -0.05, -0.64),
		Build.shade(STEEL, 0.85),
		Enum.Material.Metal
	)
	door.Name = "Door"
	-- a yellow warning stripe and the status lamp on top of the door
	Build.decor(
		m,
		Vector3.new(1.4, 0.16, 0.06),
		cf * CFrame.new(0, 0.62, -0.7),
		Color3.fromRGB(230, 190, 40),
		Enum.Material.SmoothPlastic
	)
	local lamp = Build.decor(
		m,
		Vector3.new(0.3, 0.3, 0.3),
		cf * CFrame.new(0, 1.18, -0.3),
		LAMP_OK,
		Enum.Material.Neon,
		{ Shape = Enum.PartType.Ball }
	)
	lamp.Name = "Lamp"
	-- the conduit running up to the wires
	Build.decor(m, Vector3.new(0.18, 3, 0.18), cf * CFrame.new(0, 2.5, -0.3), STEEL_DARK, Enum.Material.Metal)
	m.PrimaryPart = body
	local att = Instance.new("Attachment")
	att.CFrame = CFrame.new(0, 0, -0.5)
	att.Parent = body
	local prompt = Props.prompt(att, "Fix the fuse box", "Fuse Box", 4, "Hero", 9)
	prompt:SetAttribute("Active", false)
	return { model = m, prompt = prompt, lamp = lamp, door = door }
end

-- Show a fuse box's state: a green lamp while it powers its lights, a red one (and an open door) while blown.
function Gear.setFuseBox(box: FuseBox, powered: boolean)
	box.lamp.Color = if powered then LAMP_OK else LAMP_BROKEN
	box.door.Transparency = if powered then 0 else 0.6
end

local function part(
	tool: Tool,
	handle: BasePart,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	mat: Enum.Material,
	shape: Enum.PartType?
)
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = mat
	if shape then
		p.Shape = shape
	end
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

local NAMES = { Fuse = "Fuse", Firecracker = "Firecracker", GasCan = "Gas Can" }
local TIPS = {
	Fuse = "Take it to a blown fuse box (hold E) to bring the lights back",
	Firecracker = "Click to throw it: the bang draws Big Mike away",
	GasCan = "Heavy: no sprinting. Pour it into the old tractor (hold E)",
}

-- The Tool a hero carries. Attributes Kind and Uses (1; the Firecracker's bundle sets its own: Gear.setUses); tagged
-- EscapeItem so the night's cleanup takes it.
function Gear.setUses(tool: Tool, uses: number)
	tool:SetAttribute("Uses", uses)
	local kind = tool:GetAttribute("Kind")
	local name = NAMES[if type(kind) == "string" then kind else ""] or tool.Name
	tool.Name = if uses > 1 then `{name} x{uses}` else name
end

function Gear.tool(kind: string): Tool
	local tool = Instance.new("Tool")
	tool.Name = NAMES[kind] or kind
	tool.ToolTip = TIPS[kind] or ""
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
	if kind == "Fuse" then
		-- a big cartridge fuse: a glass body with brass caps
		handle.Size = Vector3.new(0.9, 0.42, 0.42)
		handle.Shape = Enum.PartType.Cylinder
		handle.Color = FUSE_GLASS
		handle.Material = Enum.Material.Glass
		handle.Transparency = 0.2
		for _, x in { -0.5, 0.5 } do
			part(
				tool,
				handle,
				Vector3.new(0.18, 0.5, 0.5),
				CFrame.new(x, 0, 0),
				Color3.fromRGB(200, 160, 70),
				Enum.Material.Metal,
				Enum.PartType.Cylinder
			)
		end
		tool.Grip = CFrame.Angles(0, math.rad(90), 0)
	elseif kind == "Firecracker" then
		-- a red paper stick with a gold band and a short wick
		handle.Size = Vector3.new(1.1, 0.34, 0.34)
		handle.Shape = Enum.PartType.Cylinder
		handle.Color = RED
		handle.Material = Enum.Material.SmoothPlastic
		part(
			tool,
			handle,
			Vector3.new(0.16, 0.36, 0.36),
			CFrame.new(0.2, 0, 0),
			Color3.fromRGB(230, 190, 60),
			Enum.Material.SmoothPlastic,
			Enum.PartType.Cylinder
		)
		part(
			tool,
			handle,
			Vector3.new(0.4, 0.06, 0.06),
			CFrame.new(0.72, 0, 0),
			Color3.fromRGB(60, 50, 40),
			Enum.Material.Fabric
		)
		tool.Grip = CFrame.Angles(0, math.rad(90), 0)
	else
		-- the gas can: a red jerry can with a handle and a spout
		handle.Size = Vector3.new(0.5, 1.5, 1.2)
		handle.Color = RED
		handle.Material = Enum.Material.Metal
		part(
			tool,
			handle,
			Vector3.new(0.3, 0.25, 0.7),
			CFrame.new(0, 0.85, 0),
			Build.shade(RED, 0.7),
			Enum.Material.Metal
		)
		part(
			tool,
			handle,
			Vector3.new(0.18, 0.5, 0.18),
			CFrame.new(0, 0.85, -0.5) * CFrame.Angles(math.rad(-30), 0, 0),
			STEEL_DARK,
			Enum.Material.Metal
		)
		tool.Grip = CFrame.new(0, -0.6, 0)
	end
	handle.Parent = tool
	tool:SetAttribute("Kind", kind)
	tool:SetAttribute("Uses", 1)
	tool:AddTag("EscapeItem")
	return tool
end

-- A pickup lying on a surface at cf, with a "Pick up" prompt (heroes only). Returns the model and the prompt.
function Gear.item(parent: Instance, kind: string, cf: CFrame): (Model, ProximityPrompt)
	local m = Build.model(parent, kind)
	local main: Part
	if kind == "Fuse" then
		main =
			Build.decor(m, Vector3.new(0.9, 0.42, 0.42), cf * CFrame.new(0, 0.22, 0), FUSE_GLASS, Enum.Material.Neon, {
				Shape = Enum.PartType.Cylinder,
				Transparency = 0.15,
			})
		for _, x in { -0.5, 0.5 } do
			Build.decor(
				m,
				Vector3.new(0.18, 0.5, 0.5),
				cf * CFrame.new(x, 0.22, 0),
				Color3.fromRGB(200, 160, 70),
				Enum.Material.Metal,
				{
					Shape = Enum.PartType.Cylinder,
				}
			)
		end
	elseif kind == "Firecracker" then
		-- a little bundle of two (distract.perBundle)
		main = Build.decor(
			m,
			Vector3.new(1.1, 0.34, 0.34),
			cf * CFrame.new(0, 0.17, 0),
			RED,
			Enum.Material.SmoothPlastic,
			{
				Shape = Enum.PartType.Cylinder,
			}
		)
		for _, z in { 0.36 } do
			Build.decor(
				m,
				Vector3.new(1.1, 0.34, 0.34),
				cf * CFrame.new(0.05, 0.17, z),
				RED,
				Enum.Material.SmoothPlastic,
				{
					Shape = Enum.PartType.Cylinder,
				}
			)
		end
		Build.decor(
			m,
			Vector3.new(0.18, 0.4, 1.1),
			cf * CFrame.new(0.2, 0.17, 0),
			Color3.fromRGB(255, 200, 60),
			Enum.Material.Neon
		)
	else
		main = Build.decor(m, Vector3.new(1.2, 1.5, 0.5), cf * CFrame.new(0, 0.75, 0), RED, Enum.Material.Metal)
		Build.decor(
			m,
			Vector3.new(0.7, 0.25, 0.3),
			cf * CFrame.new(0, 1.62, 0),
			Build.shade(RED, 0.7),
			Enum.Material.Metal
		)
		Build.decor(
			m,
			Vector3.new(1.24, 0.12, 0.54),
			cf * CFrame.new(0, 0.9, 0),
			Color3.fromRGB(255, 210, 60),
			Enum.Material.Neon
		)
	end
	main.Name = "Main"
	m.PrimaryPart = main
	m:SetAttribute("Kind", kind)
	return m, Props.prompt(main, "Pick up", NAMES[kind] or kind, 0.3, "Hero", 9)
end

export type Tractor = { model: Model, body: BasePart, prompt: ProximityPrompt, gauge: BasePart, exhaust: BasePart }

local TRACTOR_GREEN = Color3.fromRGB(46, 104, 52)
local TRACTOR_YELLOW = Color3.fromRGB(214, 170, 40)

-- The old tractor, its ground point at cf, its nose (-Z) to the west hedge: a chassis and a hood, a seat with a
-- steering wheel, two big rear wheels and two small front ones, an exhaust stack and a fuel gauge lamp (neon: red
-- while empty, amber while filling, green when full). The chassis and the rear wheels are LowProp solids (heroes walk
-- round it, the giant wades through, like the hay bales); the rest is decor. One prompt, on the fuel cap.
function Gear.tractor(parent: Instance, cf: CFrame): Tractor
	local m = Build.model(parent, "Tractor")
	local low = { CollisionGroup = Build.LOW_GROUP }
	local body =
		Build.solid(m, Vector3.new(3.4, 2.4, 7), cf * CFrame.new(0, 2.4, 0), TRACTOR_GREEN, Enum.Material.Metal, low)
	body.Name = "Body"
	Build.decor(m, Vector3.new(2.8, 1.6, 3.4), cf * CFrame.new(0, 4.2, -1.6), TRACTOR_GREEN, Enum.Material.Metal)
	Build.decor(m, Vector3.new(2.6, 0.5, 0.2), cf * CFrame.new(0, 3.2, -3.6), STEEL_DARK, Enum.Material.DiamondPlate)
	-- the seat and the steering wheel
	Build.decor(
		m,
		Vector3.new(1.6, 0.4, 1.4),
		cf * CFrame.new(0, 4.4, 2.2),
		Color3.fromRGB(30, 30, 32),
		Enum.Material.Fabric
	)
	Build.decor(
		m,
		Vector3.new(1.6, 1.4, 0.3),
		cf * CFrame.new(0, 5.1, 2.9),
		Color3.fromRGB(30, 30, 32),
		Enum.Material.Fabric
	)
	Build.decor(
		m,
		Vector3.new(0.2, 1.4, 1.4),
		cf * CFrame.new(0, 5.2, 0.9) * CFrame.Angles(math.rad(-30), 0, 0) * UPRIGHT,
		STEEL_DARK,
		Enum.Material.Metal,
		{ Shape = Enum.PartType.Cylinder }
	)
	-- wheels: cylinders run along X, so these already turn across the tractor's length
	for _, x in { -2.3, 2.3 } do
		local rear = Build.solid(
			m,
			Vector3.new(1.2, 5, 5),
			cf * CFrame.new(x, 2.5, 2),
			Color3.fromRGB(24, 24, 26),
			Enum.Material.Rubber,
			{ Shape = Enum.PartType.Cylinder, CollisionGroup = Build.LOW_GROUP }
		)
		rear.Name = "RearWheel"
		Build.decor(
			m,
			Vector3.new(1.3, 2.4, 2.4),
			cf * CFrame.new(x, 2.5, 2),
			TRACTOR_YELLOW,
			Enum.Material.Metal,
			{ Shape = Enum.PartType.Cylinder }
		)
		Build.decor(
			m,
			Vector3.new(0.9, 2.6, 2.6),
			cf * CFrame.new(x * 0.8, 1.3, -2.6),
			Color3.fromRGB(24, 24, 26),
			Enum.Material.Rubber,
			{ Shape = Enum.PartType.Cylinder }
		)
	end
	local exhaust = Build.decor(
		m,
		Vector3.new(2.4, 0.4, 0.4),
		cf * CFrame.new(0.9, 6, -2.4) * UPRIGHT,
		STEEL_DARK,
		Enum.Material.Metal,
		{ Shape = Enum.PartType.Cylinder }
	)
	exhaust.Name = "Exhaust"
	-- the fuel cap (the prompt's part) and its gauge lamp
	local cap = Build.decor(
		m,
		Vector3.new(0.3, 0.6, 0.6),
		cf * CFrame.new(1.45, 4.1, 0.6),
		TRACTOR_YELLOW,
		Enum.Material.Metal,
		{ Shape = Enum.PartType.Cylinder }
	)
	cap.Name = "FuelCap"
	local gauge = Build.decor(
		m,
		Vector3.new(0.35, 0.35, 0.35),
		cf * CFrame.new(1.45, 4.6, 0.6),
		LAMP_BROKEN,
		Enum.Material.Neon,
		{ Shape = Enum.PartType.Ball }
	)
	gauge.Name = "Gauge"
	m.PrimaryPart = body
	local prompt = Props.prompt(cap, "Pour fuel", "Old Tractor", 3, "Hero", 10)
	prompt:SetAttribute("Active", false)
	return { model = m, body = body, prompt = prompt, gauge = gauge, exhaust = exhaust }
end

-- The gauge lamp: red while empty, amber while filling, green when full.
function Gear.setGauge(t: Tractor, fuel: number, need: number)
	t.gauge.Color = if fuel >= need then LAMP_OK elseif fuel > 0 then Color3.fromRGB(255, 170, 40) else LAMP_BROKEN
end

return Gear
