--!strict
-- Build: small helpers for making anchored Parts. Two kinds of part:
--   solid  - collides and blocks raycasts (walls, trunks, cars): Big Mike can't see or walk through it.
--   decor  - no collision, no queries, no touches, no shadow: costs almost nothing and never blocks sight.
-- Rule: anything that collides must also be queryable, so Mike's direct-move raycasts see it.
local PhysicsService = game:GetService("PhysicsService")

local Build = {}

export type Props = { [string]: any }

-- Collision groups for the giant Big Mike. His hips ride ~4 studs up, so the Humanoid treats anything lower (a
-- fence rail, a post, a tombstone, a hay bale) as a step and climbs it, and a thin post under one edge of his body
-- can wedge him for good (Studio walk test 2026-10-13: 25 s on a cemetery fence post). Low scenery is therefore
-- in LOW_GROUP, which never collides with his body (KillerRig puts every Big Mike part in GIANT_GROUP): he wades
-- through it. Heroes and townsfolk still collide with it (and jump fences), and it still blocks raycasts, sight
-- and the pathfinder, so the AI keeps walking round through the gaps.
Build.GIANT_GROUP = "BigMike"
Build.LOW_GROUP = "LowProp"
-- The ambient townsfolk (AmbientService: trick-or-treaters, porch hosts) are scenery that walks. They stand on the
-- world (Default: a Humanoid finds its floor only through parts its group collides with) but never touch Big Mike,
-- low props or each other, so they can't wedge the giant in a doorway, snag on a mailbox or jam on a corner.
-- AmbientService also turns CanCollide off on every ambient part and switches the root, head and torsos off again
-- before every physics step, but a Humanoid turns its torsos back on and that is what clients see (Studio 2026-10-27:
-- 22 of 44 ambient torso parts collided on the client), so heroes and townsfolk are in PEOPLE_GROUP, which collides
-- with everything Default does except Ambient: nobody ever bumps into a trick-or-treater or a porch host.
Build.AMBIENT_GROUP = "Ambient"
Build.PEOPLE_GROUP = "People" -- every hero's character (HeroService) and every townsperson (ResidentService)
-- Pathfinding-only volumes (MapBuilder NavCosts: PathfindingModifier regions). The pathfinder reads a modifier volume
-- only when it is CanQuery (Studio 2026-10-27: a CanQuery-off volume changed no path at any cost), so they are
-- queryable but in a group that collides with nothing, Default included: every raycast (sight, reach, aim, the
-- camera) passes through them as if they weren't there.
Build.NAV_GROUP = "NavOnly"
local GROUPS = { Build.GIANT_GROUP, Build.LOW_GROUP, Build.AMBIENT_GROUP, Build.PEOPLE_GROUP, Build.NAV_GROUP }
for _, group in GROUPS do
	if not PhysicsService:IsCollisionGroupRegistered(group) then
		PhysicsService:RegisterCollisionGroup(group)
	end
end
PhysicsService:CollisionGroupSetCollidable(Build.GIANT_GROUP, Build.LOW_GROUP, false)
for _, other in { Build.GIANT_GROUP, Build.LOW_GROUP, Build.AMBIENT_GROUP, Build.PEOPLE_GROUP } do
	PhysicsService:CollisionGroupSetCollidable(Build.AMBIENT_GROUP, other, false)
end
for _, other in { "Default", table.unpack(GROUPS) } do
	PhysicsService:CollisionGroupSetCollidable(Build.NAV_GROUP, other, false)
end

-- Put a character (a hero's, a townsperson's) in PEOPLE_GROUP, now and for any part added later (an accessory, a
-- costume piece, a tool). Returns the connection that keeps late parts in the group.
function Build.asPeople(model: Model): RBXScriptConnection
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = Build.PEOPLE_GROUP
		end
	end
	return model.DescendantAdded:Connect(function(d)
		if d:IsA("BasePart") then
			d.CollisionGroup = Build.PEOPLE_GROUP
		end
	end)
end

local function apply(p: BasePart, props: Props?)
	if props then
		for k, v in props do
			(p :: any)[k] = v
		end
	end
end

local function base(className: string): Part
	local p = (Instance.new(className) :: any) :: Part
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

function Build.solid(
	parent: Instance,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	props: Props?
): Part
	local p = base("Part")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.CanCollide = true
	p.CanQuery = true
	p.CanTouch = false
	p.CastShadow = true
	apply(p, props)
	p.Parent = parent
	return p
end

function Build.decor(
	parent: Instance,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	props: Props?
): Part
	local p = base("Part")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	apply(p, props)
	p.Parent = parent
	return p
end

function Build.wedge(
	parent: Instance,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	solid: boolean
)
	local p = base("WedgePart")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.CanCollide = solid
	p.CanQuery = solid
	p.CanTouch = false
	p.CastShadow = solid
	p.Parent = parent
	return p
end

-- Upright cylinder (Roblox cylinders run along X, so it is turned a quarter about Z).
function Build.cylinder(
	parent: Instance,
	height: number,
	diameter: number,
	bottomCenter: Vector3,
	color: Color3,
	material: Enum.Material,
	solid: boolean
): Part
	local p = base("Part")
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(height, diameter, diameter)
	p.CFrame = CFrame.new(bottomCenter + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	p.Color = color
	p.Material = material
	p.CanCollide = solid
	p.CanQuery = solid
	p.CanTouch = false
	p.CastShadow = solid
	p.Parent = parent
	return p
end

function Build.ball(
	parent: Instance,
	diameter: number,
	center: Vector3,
	color: Color3,
	material: Enum.Material,
	solid: boolean
): Part
	local p = base("Part")
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.new(diameter, diameter, diameter)
	p.CFrame = CFrame.new(center)
	p.Color = color
	p.Material = material
	p.CanCollide = solid
	p.CanQuery = solid
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

function Build.folder(parent: Instance, name: string): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

function Build.model(parent: Instance?, name: string): Model
	local m = Instance.new("Model")
	m.Name = name
	if parent then
		m.Parent = parent
	end
	return m
end

function Build.light(parent: Instance, color: Color3, range: number, brightness: number, flicker: boolean?): PointLight
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
	if flicker then
		l:AddTag("Flicker")
	end
	return l
end

export type Opening = {
	at: number, -- centre, measured along the wall from its start
	width: number,
	bottom: number, -- 0 for a doorway
	top: number,
	pane: Color3?, -- window glass colour (nil = open hole)
	boarded: boolean?,
}

-- A straight wall from `origin` along its local +X for `length`, `height` tall, with door/window holes.
-- origin = the wall's start at floor level; its local Z is the wall's thickness axis.
function Build.wall(
	parent: Instance,
	origin: CFrame,
	length: number,
	height: number,
	thickness: number,
	openings: { Opening },
	color: Color3,
	material: Enum.Material
)
	table.sort(openings, function(a, b)
		return a.at < b.at
	end)
	local function seg(x0: number, x1: number, y0: number, y1: number)
		if x1 - x0 < 0.05 or y1 - y0 < 0.05 then
			return
		end
		Build.solid(
			parent,
			Vector3.new(x1 - x0, y1 - y0, thickness),
			origin * CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, 0),
			color,
			material
		)
	end
	local cursor = 0
	for _, o in openings do
		local x0, x1 = o.at - o.width / 2, o.at + o.width / 2
		seg(cursor, x0, 0, height)
		seg(x0, x1, 0, o.bottom)
		seg(x0, x1, o.top, height)
		if o.pane then
			-- Glass blocks bodies but not Big Mike's eyes: CanQuery off.
			Build.solid(
				parent,
				Vector3.new(x1 - x0, o.top - o.bottom, thickness * 0.3),
				origin * CFrame.new((x0 + x1) / 2, (o.bottom + o.top) / 2, 0),
				o.pane,
				Enum.Material.Glass,
				{ Transparency = 0.45, CanQuery = false, CastShadow = false }
			)
		end
		if o.boarded then
			local plank = Color3.fromRGB(84, 62, 44)
			for i, ang in { 18, -14 } do
				Build.decor(
					parent,
					Vector3.new(x1 - x0 + 0.8, 0.7, 0.3),
					origin
						* CFrame.new((x0 + x1) / 2, (o.bottom + o.top) / 2 + (i - 1.5) * 0.6, -thickness / 2 - 0.2)
						* CFrame.Angles(0, 0, math.rad(ang)),
					plank,
					Enum.Material.WoodPlanks
				)
			end
		end
		cursor = x1
	end
	seg(cursor, length, 0, height)
end

function Build.shade(c: Color3, f: number): Color3
	return Color3.new(math.clamp(c.R * f, 0, 1), math.clamp(c.G * f, 0, 1), math.clamp(c.B * f, 0, 1))
end

return Build
