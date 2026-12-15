--!strict
-- MapBuilder: lays out "Maple Lane" on Halloween night, plus the lobby, and returns every gameplay anchor.
--
--   north (-Z)   escape corridor -> GATE (z = -183), closed until the police arrive
--                cemetery (NE, a mausoleum on the hedge)       pumpkin field (NW, a farm stand)
--   z = -20      Harvest Road crosses Maple Lane; Big Mike's house on Harvest Road (west). The Harvest Road shops:
--                Maple Hill Chapel and Pruitt's General Store (north side, east), Maple Moon Diner and Harvest
--                Hardware (south side, west), Gas & Go (south side, east); the community garden and a bus stop
--                (south side, just east of Maple Lane)
--                park (SE, a gazebo and a playground)          woods (SW, logs and rocks)
--   south (+Z)   the ambulance (rescue point) and the heroes' spawn; the lobby sits behind the south hedge
--   beyond       Map.Backdrop: a treeline and house silhouettes outside the hedge (scenery only)
--
-- Everything is built into a detached folder and parented once. Seeded RNG: every server builds the same town.
-- The shared Random(1031) is drawn exactly as it always was; everything added in v3 (house themes, shops, street
-- and area dressing, the backdrop) draws from its own Random, so the seeded trees, tombstones and pumpkins - and
-- every path NavAudit checked - stay where they were.
-- Sized for the giant Big Mike (about 2x a hero): every doorway is 12 wide and 14 tall (House, Shops), sheds are as
-- tall as houses, fence gaps and the gaps between neighbours, shops, cars, tombstones and trees leave him 9+ studs
-- to pass. Lib/NavAudit checks that he can reach every spot from his spawn (TestHooks "navAudit").
local Backdrop = require(script.Parent.Backdrop)
local Build = require(script.Parent.Build)
local Props = require(script.Parent.Props)
local House = require(script.Parent.House)
local Shops = require(script.Parent.Shops)

local MapBuilder = {}

export type Spot = { cf: CFrame, house: number }

export type Gate = {
	left: Model,
	right: Model,
	leftHinge: CFrame,
	rightHinge: CFrame,
	lamp: BasePart,
	spot: SpotLight,
}

export type Zone = { cf: CFrame, size: Vector3 }

export type Layout = {
	root: Folder,
	lobbySpawn: CFrame,
	heroSpawns: { CFrame },
	killerSpawns: { CFrame },
	patrol: { Vector3 },
	itemSpots: { Spot },
	phoneSpots: { Spot },
	residentSpots: { Spot },
	candySpots: { Vector3 },
	closets: { Props.Closet },
	gate: Gate,
	escape: Zone, -- north exit road (open once the police arrive)
	rescue: Zone, -- the ambulance at the south end (townsfolk brought here are safe)
	gateFront: Vector3, -- just inside the closed gate (ground level)
	tour: { House.Stop }, -- every room, wardrobe and shed in walking order (NavAudit's walk test)
	-- Ambient townsfolk (AmbientService; atmosphere only): closed walking loops of ground points at sidewalk height
	-- (y 0.35, at most 24 studs apart) on the sidewalks and crosswalks, every leg clear of poles, signs, hydrants and
	-- buildings by 1.4+ studs (walk them with plain MoveTo, point to point, then back to the first)...
	ambientRoutes: { { Vector3 } },
	-- ...and porch hosts: one doorstep spot per lit house (feet level, facing the street, clear of the door lane)
	porchSpots: { CFrame },
	-- Dr. Ashby's emergency radios (AshbyService): the set's base on a shop counter, facing into the shop
	radioSpots: { CFrame },
	-- the town's fuse boxes (PowerService): the box's back centre, mounted on a pole or a wall, facing out
	-- (LookVector). Each one powers the electric lights nearest to it.
	fuseBoxes: { CFrame },
	tractor: CFrame, -- v4: where the old tractor parks, facing the west hedge
	tractorGap: BasePart, -- the west hedge segment it breaks through
	fieldEscape: Zone, -- the field exit (open once the tractor is through)
	mapMin: Vector3,
	mapMax: Vector3,
}

local ROAD = Color3.fromRGB(38, 38, 42)
local WALK = Color3.fromRGB(100, 98, 94)
local HEDGE = Color3.fromRGB(30, 54, 32)
local LINE = Color3.fromRGB(196, 168, 60)

local SIDINGS = {
	Color3.fromRGB(124, 112, 96),
	Color3.fromRGB(92, 104, 116),
	Color3.fromRGB(112, 90, 78),
	Color3.fromRGB(132, 128, 118),
	Color3.fromRGB(94, 102, 84),
	Color3.fromRGB(140, 116, 96),
}
local ROOFS = {
	Color3.fromRGB(46, 40, 40),
	Color3.fromRGB(62, 46, 40),
	Color3.fromRGB(40, 44, 52),
}

local function road(parent: Instance, x0: number, x1: number, z0: number, z1: number)
	Build.solid(
		parent,
		Vector3.new(x1 - x0, 1, z1 - z0),
		CFrame.new((x0 + x1) / 2, -0.45, (z0 + z1) / 2),
		ROAD,
		Enum.Material.Asphalt,
		{ CastShadow = false }
	)
end

local function sidewalk(parent: Instance, x0: number, x1: number, z0: number, z1: number)
	Build.solid(
		parent,
		Vector3.new(x1 - x0, 1, z1 - z0),
		CFrame.new((x0 + x1) / 2, -0.15, (z0 + z1) / 2),
		WALK,
		Enum.Material.Concrete,
		{ CastShadow = false }
	)
end

local function hedge(parent: Instance, x0: number, x1: number, z0: number, z1: number, height: number): BasePart
	return Build.solid(
		parent,
		Vector3.new(x1 - x0, height, z1 - z0),
		CFrame.new((x0 + x1) / 2, height / 2 - 0.5, (z0 + z1) / 2),
		HEDGE,
		Enum.Material.LeafyGrass
	)
end

-- Plain pumpkin (no face): two parts. Cheap enough to fill a field.
local function pumpkin(parent: Instance, pos: Vector3, size: number)
	Build.ball(
		parent,
		size,
		pos + Vector3.new(0, size * 0.4, 0),
		Color3.fromRGB(214, 104, 22),
		Enum.Material.SmoothPlastic,
		false
	)
	Build.cylinder(
		parent,
		size * 0.22,
		size * 0.14,
		pos + Vector3.new(0, size * 0.82, 0),
		Color3.fromRGB(78, 88, 40),
		Enum.Material.Wood,
		false
	)
end

-- Flat leaf patch: a few same-colour slabs at random yaw on one plane (never overlapping another patch).
local function leafPatch(parent: Instance, pos: Vector3, rng: Random)
	local c = Color3.fromRGB(rng:NextInteger(110, 150), rng:NextInteger(54, 80), rng:NextInteger(22, 34))
	for _ = 1, 3 do
		Build.decor(
			parent,
			Vector3.new(rng:NextNumber(3, 6), 0.2, rng:NextNumber(2.5, 5)),
			CFrame.new(pos + Vector3.new(rng:NextNumber(-1.5, 1.5), -0.02, rng:NextNumber(-1.5, 1.5)))
				* CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
			c,
			Enum.Material.Fabric
		)
	end
end

-- A blue post office collection box on a sidewalk (LowProp body, decor top).
local function postBox(parent: Instance, cf: CFrame)
	local m = Build.model(parent, "PostBox")
	local blue = Color3.fromRGB(36, 56, 110)
	Build.solid(
		m,
		Vector3.new(2, 3.4, 2),
		cf * CFrame.new(0, 1.7, 0),
		blue,
		Enum.Material.Metal,
		{ CastShadow = false, CollisionGroup = Build.LOW_GROUP }
	)
	Build.decor(
		m,
		Vector3.new(2, 2, 2),
		cf * CFrame.new(0, 3.4, 0) * CFrame.Angles(0, 0, math.rad(90)),
		blue,
		Enum.Material.Metal,
		{ Shape = Enum.PartType.Cylinder }
	)
end

-- Ambient townsfolk loops (Layout.ambientRoutes): sidewalk height, the curb side of each sidewalk, crossing at the
-- crosswalks. Street lights stand at x +-15.5 (Maple Lane) and z -35.5 (Harvest Road); poles, hydrants, signs and
-- the bus stop keep to the lot side, so every leg stays 1.4+ studs clear of anything solid.
-- Corners in, a closed loop out: every leg is split into points at most 24 studs apart, so a walker never asks
-- Humanoid:MoveTo for more than it covers before MoveTo's 8-second give-up.
local WALK_Y = 0.35
local function route(corners: { { number } }): { Vector3 }
	local out = {}
	for i, p in corners do
		local q = corners[i % #corners + 1]
		local a, b = Vector3.new(p[1], WALK_Y, p[2]), Vector3.new(q[1], WALK_Y, q[2])
		local n = math.max(1, math.ceil((b - a).Magnitude / 24))
		for k = 0, n - 1 do
			table.insert(out, a:Lerp(b, k / n))
		end
	end
	return out
end

local function buildLighting()
	local Lighting = game:GetService("Lighting")
	for _, child in Lighting:GetChildren() do
		if child:IsA("PostEffect") or child:IsA("Atmosphere") or child:IsA("Sky") then
			child:Destroy()
		end
	end
	Lighting.ClockTime = 0.2
	Lighting.Brightness = 1.4
	Lighting.Ambient = Color3.fromRGB(34, 34, 52)
	Lighting.OutdoorAmbient = Color3.fromRGB(64, 64, 96)
	Lighting.EnvironmentDiffuseScale = 0.25
	Lighting.EnvironmentSpecularScale = 0.3
	Lighting.ExposureCompensation = 0.25
	Lighting.GeographicLatitude = 30
	local sky = Instance.new("Sky")
	sky.MoonAngularSize = 18
	sky.StarCount = 4000
	sky.Parent = Lighting
	local atmo = Instance.new("Atmosphere")
	atmo.Density = 0.36
	atmo.Offset = 0.15
	atmo.Color = Color3.fromRGB(96, 98, 124)
	atmo.Decay = Color3.fromRGB(46, 38, 66)
	atmo.Glare = 0
	atmo.Haze = 1.6
	atmo.Parent = Lighting
	local cc = Instance.new("ColorCorrectionEffect")
	cc.Brightness = 0.02
	cc.Contrast = 0.14
	cc.Saturation = -0.08
	cc.TintColor = Color3.fromRGB(222, 226, 255)
	cc.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.7
	bloom.Size = 24
	bloom.Threshold = 0.92
	bloom.Parent = Lighting
end

local function buildGate(parent: Instance): Gate
	local g = Build.model(parent, "Gate")
	local stone = Color3.fromRGB(96, 92, 88)
	for _, x in { -18, 18 } do
		Build.solid(g, Vector3.new(4, 20, 7), CFrame.new(x, 9.5, -183), stone, Enum.Material.Cobblestone)
		Build.decor(
			g,
			Vector3.new(5, 1, 8),
			CFrame.new(x, 20, -183),
			Build.shade(stone, 0.8),
			Enum.Material.Cobblestone
		)
	end
	local iron = Color3.fromRGB(26, 26, 30)
	local function door(name: string, hingeX: number, dir: number): (Model, CFrame)
		local d = Build.model(g, name)
		local hinge = CFrame.new(hingeX, 0, -183)
		for _, y in { 1.2, 7, 13.4 } do
			Build.solid(
				d,
				Vector3.new(16, 0.6, 0.6),
				hinge * CFrame.new(dir * 8, y, 0),
				iron,
				Enum.Material.Metal,
				{ CastShadow = false }
			)
		end
		for i = 0, 10 do
			Build.solid(
				d,
				Vector3.new(0.4, 14, 0.4),
				hinge * CFrame.new(dir * (0.6 + i * 1.48), 7, 0),
				iron,
				Enum.Material.Metal,
				{ CastShadow = false }
			)
		end
		for i = 0, 10, 2 do -- spear tips
			Build.decor(
				d,
				Vector3.new(0.5, 0.5, 0.5),
				hinge * CFrame.new(dir * (0.6 + i * 1.48), 14.2, 0) * CFrame.Angles(0, 0, math.rad(45)),
				iron,
				Enum.Material.Metal
			)
		end
		d.WorldPivot = hinge
		return d, hinge
	end
	local left, leftHinge = door("LeftDoor", -16, 1)
	local right, rightHinge = door("RightDoor", 16, -1)
	-- floodlight above the right pillar: dark until the power is back
	local lamp = Build.decor(
		g,
		Vector3.new(2.4, 1.2, 1.6),
		CFrame.new(18, 21.2, -180.5),
		Color3.fromRGB(40, 44, 40),
		Enum.Material.SmoothPlastic
	)
	local spot = Instance.new("SpotLight")
	spot.Face = Enum.NormalId.Front
	spot.Angle = 70
	spot.Range = 60
	spot.Brightness = 3
	spot.Color = Color3.fromRGB(140, 255, 150)
	spot.Enabled = false
	spot.Parent = lamp
	lamp.CFrame = CFrame.lookAt(lamp.Position, Vector3.new(0, 0, -160))
	return { left = left, right = right, leftHinge = leftHinge, rightHinge = rightHinge, lamp = lamp, spot = spot }
end

-- The rescue point at the south end of Maple Lane: townsfolk escorted here are safe.
local function buildRescue(parent: Instance): Zone
	local m = Build.model(parent, "RescuePoint")
	Props.ambulance(m, CFrame.new(0, 0, 170) * CFrame.Angles(0, math.rad(90), 0))
	local board = CFrame.new(14, 6.5, 156) * CFrame.Angles(0, math.rad(20), 0)
	Props.sign(m, board, 12, 4, "SAFE ZONE", "Bring the townsfolk here", Color3.fromRGB(110, 230, 140))
	-- posts behind the board (its text faces local -Z), never in front of the text
	for _, x in { -4.5, 4.5 } do
		local at = (board * CFrame.new(x, 0, 0.7)).Position
		Build.solid(
			m,
			Vector3.new(0.8, 6, 0.8),
			CFrame.new(at.X, 3, at.Z) * board.Rotation,
			Props.Colors.wood,
			Enum.Material.Wood
		)
	end
	Props.streetLight(m, CFrame.lookAt(Vector3.new(-13, 0.35, 160), Vector3.new(-5, 0.35, 165)), false)
	Build.decor(m, Vector3.new(26, 0.2, 1), CFrame.new(0, 0.12, 152), Color3.fromRGB(110, 230, 140), Enum.Material.Neon)
	-- the exact zone, for the client town map (TownMapGeo reads these before its fallbacks)
	m:SetAttribute("ZoneCenter", Vector3.new(0, 6, 165))
	m:SetAttribute("ZoneSize", Vector3.new(30, 14, 28))
	return { cf = CFrame.new(0, 6, 165), size = Vector3.new(30, 14, 28) }
end

local function buildEscape(parent: Instance)
	local e = Build.model(parent, "EscapeRoad")
	-- must match the layout's escape zone below (ObjectiveService / ResidentService use that one)
	e:SetAttribute("ZoneCenter", Vector3.new(0, 6, -228))
	e:SetAttribute("ZoneSize", Vector3.new(36, 14, 44))
	hedge(e, -24, -18, -256, -186, 18)
	hedge(e, 18, 24, -256, -186, 18)
	hedge(e, -24, 24, -262, -256, 18)
	road(e, -12, 12, -256, -180)
	local green = Color3.fromRGB(70, 255, 120)
	Build.decor(e, Vector3.new(24, 0.2, 1.2), CFrame.new(0, 0.1, -206), green, Enum.Material.Neon)
	-- the EXIT gantry stands high enough (board bottom ~15) for the giant Big Mike to walk under it
	for _, x in { -13, 13 } do
		Build.solid(
			e,
			Vector3.new(1.2, 20, 1.2),
			CFrame.new(x, 10, -207),
			Color3.fromRGB(40, 40, 44),
			Enum.Material.Metal
		)
	end
	Build.decor(e, Vector3.new(27.2, 1.2, 1.2), CFrame.new(0, 20.4, -207), green, Enum.Material.Neon)
	Props.sign(e, CFrame.new(0, 17.2, -207) * CFrame.Angles(0, math.pi, 0), 10, 3.6, "EXIT", nil, green)
	-- a waiting police cruiser with alternating lights (the client animates the "Siren" tag)
	local car = Props.car(e, CFrame.new(0, 0, -238) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(230, 230, 236))
	for i, x in { -1.4, 1.4 } do
		local bar = Build.decor(
			car,
			Vector3.new(1.6, 0.6, 0.9),
			CFrame.new(x, 5.8, -238.6),
			if i == 1 then Color3.fromRGB(255, 40, 40) else Color3.fromRGB(40, 90, 255),
			Enum.Material.Neon
		)
		bar:AddTag("Siren")
		Build.light(bar, bar.Color, 22, 2, false)
	end
end

-- v4: the field exit (TractorService), beyond the west hedge's TractorGap (z -150..-138): a dirt track in a lane
-- hedged on three sides (x -214..-186, z -156..-132; Config.guard.town.field), an EXIT sign facing the town. The way
-- out is shut until the old tractor breaks through the gap; the zone (layout.fieldEscape) starts inside the gap.
local function buildFieldExit(parent: Instance)
	local f = Build.model(parent, "FieldExit")
	Build.decor(
		f,
		Vector3.new(30, 0.12, 12),
		CFrame.new(-200, 0.05, -144),
		Color3.fromRGB(74, 54, 36),
		Enum.Material.Ground
	)
	hedge(f, -214, -186, -156, -150, 12)
	hedge(f, -214, -186, -138, -132, 12)
	hedge(f, -220, -214, -156, -132, 12)
	local green = Color3.fromRGB(70, 255, 120)
	Props.sign(f, CFrame.new(-212, 8, -144) * CFrame.Angles(0, math.rad(-90), 0), 8, 3, "EXIT", nil, green)
end

local function buildLobby(parent: Instance, rng: Random)
	local l = Build.model(parent, "Lobby")
	hedge(l, -56, -50, 186, 286, 12)
	hedge(l, 50, 56, 186, 286, 12)
	hedge(l, -56, 56, 280, 286, 12)
	-- title board facing the spawn; its posts stand BEHIND the board so they never cover the text
	for _, x in { -16, 16 } do
		Build.solid(l, Vector3.new(1.2, 16, 1.2), CFrame.new(x, 8, 199.6), Props.Colors.wood, Enum.Material.Wood)
	end
	Props.sign(
		l,
		CFrame.new(0, 11, 200.5) * CFrame.Angles(0, math.pi, 0),
		38,
		11,
		"SPOOKY SEASON",
		"Escape Big Mike: one of you is Big Mike. The rest save the town."
	)
	Props.sign(
		l,
		CFrame.new(-44, 6, 236) * CFrame.Angles(0, math.rad(-90), 0),
		16,
		7,
		"CONTROLS",
		"HERO: Shift sprint, F light, E use.  BIG MIKE: Click slash, Q stalk, F sense",
		Color3.fromRGB(236, 228, 210)
	)
	Props.sign(
		l,
		CFrame.new(44, 6, 236) * CFrame.Angles(0, math.rad(90), 0),
		16,
		7,
		"CANDY",
		"Escape +25. Rescue a neighbour +10. Call the police +5. Stun Big Mike +5.",
		Color3.fromRGB(255, 196, 60)
	)
	-- fire pit with hay-bale seats
	local pit = CFrame.new(0, 0, 258)
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		Build.solid(
			l,
			Vector3.new(1.4, 1.2, 1.4),
			pit * CFrame.new(math.cos(a) * 3, 0.5, math.sin(a) * 3),
			Props.Colors.stone,
			Enum.Material.Slate,
			{
				CastShadow = false,
			}
		)
	end
	local embers = Build.decor(
		l,
		Vector3.new(3.4, 0.6, 3.4),
		pit * CFrame.new(0, 0.3, 0),
		Color3.fromRGB(255, 110, 30),
		Enum.Material.Neon
	)
	Build.light(embers, Color3.fromRGB(255, 140, 60), 40, 2.6, true)
	-- string of warm bulbs over the lobby path, hung high on two poles so it never crosses the title board
	-- as seen from the spawn
	for _, x in { -31, 31 } do
		Build.solid(l, Vector3.new(0.8, 16.5, 0.8), CFrame.new(x, 8.25, 230), Props.Colors.wood, Enum.Material.Wood)
	end
	Build.decor(
		l,
		Vector3.new(62, 0.12, 0.12),
		CFrame.new(0, 16.1, 230),
		Color3.fromRGB(30, 26, 24),
		Enum.Material.Plastic
	)
	for i = 0, 8 do
		local bulb = Build.decor(
			l,
			Vector3.new(0.7, 0.7, 0.7),
			CFrame.new(-24 + i * 6, 15.7, 230),
			Color3.fromRGB(255, 196, 120),
			Enum.Material.Neon,
			{ Shape = Enum.PartType.Ball }
		)
		if i % 3 == 1 then
			Build.light(bulb, Color3.fromRGB(255, 180, 110), 22, 1, false)
		end
	end
	for i = 0, 3 do
		local a = i / 4 * math.pi * 2 + math.pi / 4
		Props.hayBale(l, pit * CFrame.new(math.cos(a) * 9, 0, math.sin(a) * 9) * CFrame.Angles(0, -a, 0))
	end
	-- pumpkin patch rows
	for row = 0, 2 do
		for col = 0, 5 do
			local x = -40 + col * 6 + rng:NextNumber(-1, 1)
			local z = 214 + row * 8 + rng:NextNumber(-1, 1)
			pumpkin(l, Vector3.new(x, 0, z), rng:NextNumber(1.6, 2.8))
			pumpkin(l, Vector3.new(-x, 0, z), rng:NextNumber(1.6, 2.8))
		end
	end
	Props.jackOLantern(l, CFrame.new(-9, 0, 205) * CFrame.Angles(0, math.pi, 0), 3.4, true)
	Props.jackOLantern(l, CFrame.new(9, 0, 205) * CFrame.Angles(0, math.pi, 0), 3.4, true)
	Props.streetLight(l, CFrame.lookAt(Vector3.new(-30, 0, 270), Vector3.new(-26, 0, 266)), false)
	Props.streetLight(l, CFrame.lookAt(Vector3.new(30, 0, 270), Vector3.new(26, 0, 266)), false)
end

function MapBuilder.build(parent: Instance): Layout
	local rng = Random.new(1031)
	local root = Instance.new("Folder")
	root.Name = "Map"
	buildLighting()

	local patrol: { Vector3 } = {}
	local itemSpots: { Spot } = {}
	local phoneSpots: { Spot } = {}
	local residentSpots: { Spot } = {}
	local candy: { Vector3 } = {}
	local closets: { Props.Closet } = {}
	local killerSpawns: { CFrame } = {}
	local tour: { House.Stop } = {}
	local porchSpots: { CFrame } = {}
	local radioSpots: { CFrame } = {}
	local driveways: { { cf: CFrame, color: Color3 } } = {}
	-- every v3 addition (street and area dressing) draws from this one, never from `rng` (see the header)
	local extra = Random.new(2611)

	-- streets
	local streets = Build.folder(root, "Streets")
	road(streets, -12, 12, -180, 180)
	road(streets, -180, -12, -32, -8)
	road(streets, 12, 180, -32, -8)
	for _, x in { -18, 12 } do
		sidewalk(streets, x, x + 6, -180, -38)
		sidewalk(streets, x, x + 6, -2, 180)
	end
	for _, z in { -38, -8 } do
		sidewalk(streets, -180, -12, z, z + 6)
		sidewalk(streets, 12, 180, z, z + 6)
	end
	for z = -174, 174, 14 do
		if z < -36 or z > -4 then
			Build.decor(streets, Vector3.new(0.5, 0.12, 6), CFrame.new(0, 0.05, z), LINE, Enum.Material.SmoothPlastic)
		end
	end
	for x = 20, 174, 14 do
		for _, sx in { -1, 1 } do
			Build.decor(
				streets,
				Vector3.new(6, 0.12, 0.5),
				CFrame.new(sx * x, 0.05, -20),
				LINE,
				Enum.Material.SmoothPlastic
			)
		end
	end
	for z = -170, 150, 30 do -- stops short of the ambulance at z 166..174
		table.insert(patrol, Vector3.new(0, 0, z))
	end
	for x = 40, 170, 30 do
		table.insert(patrol, Vector3.new(x, 0, -20))
		table.insert(patrol, Vector3.new(-x, 0, -20))
	end
	for z = -170, 170, 24 do
		if z < -40 or z > 0 then
			table.insert(candy, Vector3.new(-14, 0.4, z)) -- -15 put two candies inside street-light poles
			table.insert(candy, Vector3.new(15, 0.4, z + 12))
		end
	end
	-- the shops' aprons (sidewalk height, between the sidewalk and each shop front; the Gas & Go's forecourt runs back
	-- to its kiosk) and crosswalks on all four sides of the Maple Lane / Harvest Road crossing
	sidewalk(streets, 78, 96, -44, -38) -- Maple Hill Chapel
	sidewalk(streets, 154, 180, -44, -38) -- Pruitt's General Store
	sidewalk(streets, 150, 180, -2, 24) -- Gas & Go forecourt
	sidewalk(streets, -96, -78, -2, 2) -- Maple Moon Diner
	sidewalk(streets, -180, -154, -2, 2) -- Harvest Hardware
	local paint = Color3.fromRGB(222, 222, 214)
	for i = -4, 4 do
		for _, z in { -35, -5 } do -- across Maple Lane
			Build.decor(
				streets,
				Vector3.new(1.2, 0.12, 4),
				CFrame.new(i * 2.4, 0.06, z),
				paint,
				Enum.Material.SmoothPlastic
			)
		end
		for _, x in { -15, 15 } do -- across Harvest Road
			Build.decor(
				streets,
				Vector3.new(4, 0.12, 1.2),
				CFrame.new(x, 0.06, -20 + i * 2.4),
				paint,
				Enum.Material.SmoothPlastic
			)
		end
	end

	-- houses
	local housesFolder = Build.folder(root, "Houses")
	local specs: { House.Spec } = {}
	local idx = 0
	local function addHouse(center: Vector3, facing: Vector3, w: number, d: number, yard: number, big: boolean?)
		idx += 1
		table.insert(specs, {
			index = idx,
			center = center,
			facing = facing,
			w = w,
			d = d,
			yard = yard,
			siding = if big then Color3.fromRGB(64, 60, 58) else SIDINGS[(idx - 1) % #SIDINGS + 1],
			roof = if big then Color3.fromRGB(34, 30, 30) else ROOFS[(idx - 1) % #ROOFS + 1],
			lit = not big and idx % 4 ~= 2,
			flicker = idx % 3 == 0,
			coatCloset = idx % 2 == 1,
			big = big,
		})
	end
	-- Houses are 40 x 34 (Big Mike's 48 x 38) so the giant fits every room. Front walls stay where they were
	-- (on the same lot lines), so each house grows backwards; neighbours keep a 15-stud side yard.
	addHouse(Vector3.new(-125, 0, -68), Vector3.new(0, 0, 1), 48, 38, 11, true) -- Big Mike's house (index 1)
	for _, z in { 140, 85, 30, -70, -125 } do
		addHouse(Vector3.new(-49, 0, z), Vector3.new(1, 0, 0), 40, 34, 14)
		addHouse(Vector3.new(49, 0, z), Vector3.new(-1, 0, 0), 40, 34, 14)
	end
	addHouse(Vector3.new(125, 0, -69), Vector3.new(0, 0, 1), 40, 34, 14)
	addHouse(Vector3.new(-125, 0, 29), Vector3.new(0, 0, -1), 40, 34, 14)
	addHouse(Vector3.new(125, 0, 29), Vector3.new(0, 0, -1), 40, 34, 14)
	for _, spec in specs do
		local r = House.build(housesFolder, spec, rng)
		for _, stop in r.tour do
			table.insert(tour, stop)
		end
		for _, c in r.closets do
			table.insert(closets, c)
		end
		for _, cf in r.itemSpots do
			table.insert(itemSpots, { cf = cf, house = spec.index })
		end
		if r.phone then
			table.insert(phoneSpots, { cf = r.phone, house = spec.index })
		end
		if not spec.big then
			for _, cf in r.residentSpots do
				table.insert(residentSpots, { cf = cf, house = spec.index })
			end
		end
		for _, p in r.patrol do
			table.insert(patrol, p)
		end
		for _, p in r.candy do
			table.insert(candy, p)
		end
		if spec.big then
			table.insert(killerSpawns, r.spawn)
			table.insert(killerSpawns, r.spawn * CFrame.new(6, 0, 0))
		end
		if r.porch then
			table.insert(porchSpots, r.porch)
		end
		if r.driveway then
			table.insert(driveways, { cf = r.driveway, color = r.carColor })
		end
		-- two leaf patches per front yard, either side of the walkway
		local hcf = CFrame.lookAt(spec.center, spec.center + spec.facing)
		for _, x in { -spec.w / 4, spec.w / 4 } do
			leafPatch(housesFolder, (hcf * CFrame.new(x, 0, -spec.d / 2 - spec.yard * 0.55)).Position, rng)
		end
	end

	-- the Harvest Road shops: Models in Houses (the town map draws them as buildings, tagged Shop). Lots: between the
	-- Maple Lane houses' back yards (x +-66) and houses 12-14 (x +-105) a shop is 18 wide at x +-(78..96), leaving the
	-- back-yard lane 12 studs and the gap to the next house 9; between houses 12-14 (x +-145) and the hedge it is 26
	-- wide at x +-(154..180), flush with the hedge. North shops' fronts are at z -44 (a 6-stud apron to the
	-- sidewalk), south shops' at z 2. House keys 201+: Rules.pickSpots spreads items and townsfolk one per shop.
	-- Two of them have a phone (the diner and the store): 11 phones in all.
	local dressing = Build.folder(root, "Dressing") -- street dressing (below); the Gas & Go's canopy goes here too
	local function north(x: number, z: number): CFrame
		return CFrame.lookAt(Vector3.new(x, 0, z), Vector3.new(x, 0, z + 1)) -- faces +Z, the road
	end
	local shops = {
		{ build = Shops.chapel, cf = north(87, -60) },
		{ build = Shops.generalStore, cf = north(167, -61) },
		{ build = Shops.gasStation, cf = CFrame.new(169, 0, 35) }, -- the kiosk; its canopy stands in front
		{ build = Shops.diner, cf = CFrame.new(-87, 0, 18) },
		{ build = Shops.hardware, cf = CFrame.new(-167, 0, 18) },
	}
	for i, shop in shops do
		local key = 200 + i
		local r = shop.build(housesFolder, shop.cf, dressing)
		for _, stop in r.tour do
			table.insert(tour, stop)
		end
		for _, c in r.closets do
			table.insert(closets, c)
		end
		for _, cf in r.itemSpots do
			table.insert(itemSpots, { cf = cf, house = key })
		end
		if r.phone then
			table.insert(phoneSpots, { cf = r.phone, house = key })
		end
		if r.radio then
			table.insert(radioSpots, r.radio)
		end
		for _, cf in r.residentSpots do
			table.insert(residentSpots, { cf = cf, house = key })
		end
		for _, p in r.patrol do
			table.insert(patrol, p)
		end
		for _, p in r.candy do
			table.insert(candy, p)
		end
	end

	-- NavCosts: an invisible "Indoor" PathfindingModifier volume over every house and shop floor. The giant's agent
	-- pays Config.ai.indoorCost per stud inside (Nav.new costs), so a long leg goes round a building instead of in the
	-- back door and out the front (Studio walk test 2026-10-27: barn to park, wedged on house 8's back door jamb). The
	-- pathfinder reads only a queryable volume, so it is CanQuery in Build.NAV_GROUP, which collides with nothing:
	-- raycasts, bodies and touches pass through it. The town map doesn't read this folder.
	local navCosts = Build.folder(root, "NavCosts")
	for _, building in housesFolder:GetChildren() do
		local floor: BasePart? = nil
		for _, d in building:GetChildren() do
			-- the floor slab: the widest flat solid at ground level (House and Shops both lay it at y -0.4)
			if
				d:IsA("BasePart")
				and d.CanCollide
				and d.Size.Y <= 1.2
				and math.abs(d.Position.Y + 0.4) < 0.3
				and (not floor or d.Size.X * d.Size.Z > floor.Size.X * floor.Size.Z)
			then
				floor = d
			end
		end
		if floor then
			local zone = Build.decor(
				navCosts,
				Vector3.new(floor.Size.X, 14, floor.Size.Z),
				floor.CFrame * CFrame.new(0, 7.4, 0),
				Color3.new(),
				Enum.Material.SmoothPlastic,
				{ Transparency = 1, Name = `{building.Name}Indoor`, CanQuery = true, CollisionGroup = Build.NAV_GROUP }
			)
			local mod = Instance.new("PathfindingModifier")
			mod.Label = "Indoor"
			mod.Parent = zone
		end
	end

	-- street dressing (the Dressing folder was made with the shops)
	local function light(pos: Vector3, toward: Vector3, flicker: boolean)
		Props.streetLight(dressing, CFrame.lookAt(pos, pos + toward), flicker)
	end
	for i, z in { 160, 70, -50, -140 } do
		light(Vector3.new(-15.5, 0.35, z), Vector3.new(1, 0, 0), i == 3)
	end
	for i, z in { 115, 25, -95, -160 } do
		light(Vector3.new(15.5, 0.35, z), Vector3.new(-1, 0, 0), i == 2)
	end
	for i, x in { -150, -70, 70, 150 } do
		light(Vector3.new(x, 0.35, -35.5), Vector3.new(0, 0, 1), i == 1)
	end
	-- v3 moved the first two (were z 55 and -100) when the drives came: 10+ studs from house 6's and house 9's car slots
	Props.car(dressing, CFrame.new(-7.5, 0, 30), Color3.fromRGB(96, 34, 32))
	Props.car(dressing, CFrame.new(7.5, 0, -103) * CFrame.Angles(0, math.pi, 0), Color3.fromRGB(44, 62, 92))
	Props.car(dressing, CFrame.new(-7.5, 0, -150), Color3.fromRGB(78, 78, 82))
	Props.car(
		dressing,
		CFrame.lookAt(Vector3.new(-80, 0, -13.5), Vector3.new(-70, 0, -13.5)),
		Color3.fromRGB(112, 100, 80)
	)
	Props.car(dressing, CFrame.lookAt(Vector3.new(84, 0, -26.5), Vector3.new(74, 0, -26.5)), Color3.fromRGB(60, 76, 58))
	for _, p in
		{ Vector3.new(-10.5, 0, 120), Vector3.new(10.5, 0, 10), Vector3.new(-10.5, 0, -60), Vector3.new(10.5, 0, -135) }
	do
		Props.trashCan(dressing, CFrame.new(p))
	end
	-- v3 street dressing. A curb-parked car leaves 15+ studs of road free beside it, stands 9+ studs (corner to
	-- corner) from every other car, including any drive's car slot (House: x 18.5..31.5 off Maple Lane), and keeps
	-- the crossings the ambient loops use clear. Cars in the drives (House) park here too, so the town map draws them.
	table.insert(driveways, { cf = CFrame.new(7.5, 0, 86), color = Color3.fromRGB(150, 140, 120) })
	table.insert(driveways, {
		cf = CFrame.new(-7.5, 0, -82) * CFrame.Angles(0, math.pi, 0),
		color = Color3.fromRGB(40, 40, 46),
	})
	table.insert(driveways, {
		cf = CFrame.lookAt(Vector3.new(-130, 0, -26.5), Vector3.new(-140, 0, -26.5)),
		color = Color3.fromRGB(70, 90, 110),
	})
	table.insert(driveways, {
		cf = CFrame.lookAt(Vector3.new(128, 0, -13.5), Vector3.new(138, 0, -13.5)),
		color = Color3.fromRGB(120, 50, 40),
	})
	for _, car in driveways do -- the drives' cars and the four new curb-parked ones
		Props.car(dressing, car.cf, car.color)
	end
	-- v4: every parked car has an alarm a hero can set off (DistractionService) and crackles when Big Mike is near
	-- (client/Fear). The police cruiser at the gate is built elsewhere and stays quiet.
	for _, c in dressing:GetChildren() do
		if c.Name == "Car" then
			c:AddTag("CarAlarm")
			c:AddTag("Static")
		end
	end
	-- a four-way stop at the crossing; the NE and SW signs carry the street names
	local names = { "MAPLE LN", "HARVEST RD" }
	local function corner(x: number, z: number, dx: number, dz: number, withNames: boolean)
		local at = Vector3.new(x, WALK_Y, z)
		Props.stopSign(dressing, CFrame.lookAt(at, at + Vector3.new(dx, 0, dz)), if withNames then names else nil)
	end
	corner(16.8, -36.8, 1, 0, true) -- westbound Harvest Road
	corner(-16.8, -3.2, -1, 0, true) -- eastbound
	corner(-16.8, -36.8, 0, -1, false) -- southbound Maple Lane
	corner(16.8, -3.2, 0, 1, false) -- northbound
	-- hydrants and post boxes on the lot side of the sidewalks (LowProp), never at a drive's mouth: houses 4 and 13
	-- may park a car at z 97.8..104.2 / x -112.2..-105.8, so theirs stand 5.8 studs short of it
	for _, p in
		{
			Vector3.new(-16.8, WALK_Y, 92),
			Vector3.new(16.8, WALK_Y, 52),
			Vector3.new(-16.8, WALK_Y, -84),
			Vector3.new(16.8, WALK_Y, -118),
			Vector3.new(44, WALK_Y, -2.8),
			Vector3.new(-118, WALK_Y, -2.8),
			Vector3.new(140, WALK_Y, -37.2),
			Vector3.new(-58, WALK_Y, -37.2),
		}
	do
		Props.hydrant(dressing, CFrame.new(p))
	end
	postBox(dressing, CFrame.new(22, WALK_Y, -3))
	postBox(dressing, CFrame.new(-48, WALK_Y, -37))
	-- power poles along the north side of Harvest Road, wired pole to pole (west of the chapel: its gable sign would
	-- sit behind the wires)
	local anchors: { { Vector3 } } = {}
	for _, x in { -165, -95, -40, 40 } do
		local a, b = Props.powerPole(dressing, CFrame.new(x, WALK_Y, -37.3) * CFrame.Angles(0, math.rad(90), 0))
		table.insert(anchors, { a, b })
	end
	for i = 1, #anchors - 1 do
		Props.wire(dressing, anchors[i][1], anchors[i + 1][1])
		Props.wire(dressing, anchors[i][2], anchors[i + 1][2])
	end
	-- the bus stop in front of the community garden, on the lot side of the south sidewalk
	Props.busStop(dressing, CFrame.new(87, 0, -0.6))
	-- street trees where the lots are open (north and south ends of Maple Lane), 20+ studs apart and 9+ from
	-- everything solid
	for _, p in
		{
			Vector3.new(-30, 0, -166),
			Vector3.new(30, 0, -166),
			Vector3.new(-54, 0, -168),
			Vector3.new(54, 0, -168),
			Vector3.new(-27, 0, 170),
			Vector3.new(27, 0, 170),
			Vector3.new(-60, 0, 170),
			Vector3.new(60, 0, 170),
		}
	do
		Props.tree(dressing, CFrame.new(p), extra)
	end
	-- leaves raked against the curbs (decor)
	for _, p in
		{
			Vector3.new(-11, 0.05, 30),
			Vector3.new(11, 0.05, 100),
			Vector3.new(-11, 0.05, -110),
			Vector3.new(11, 0.05, -60),
			Vector3.new(40, 0.05, -9.2),
			Vector3.new(-120, 0.05, -30.8),
			Vector3.new(100, 0.05, -30.8),
			Vector3.new(-60, 0.05, -9.2),
		}
	do
		Props.leafPile(dressing, p, extra:NextNumber(3, 4.5), extra)
	end

	-- areas: cemetery (NE), pumpkin field (NW), park (SE), woods (SW)
	local areas = Build.folder(root, "Areas")
	local black = Color3.fromRGB(22, 22, 26)
	-- cemetery
	local cem = Build.model(areas, "Cemetery")
	Props.fence(cem, Vector3.new(78, 0, -176), Vector3.new(78, 0, -144), black)
	Props.fence(cem, Vector3.new(78, 0, -130), Vector3.new(78, 0, -98), black)
	Props.fence(cem, Vector3.new(78, 0, -98), Vector3.new(118, 0, -98), black)
	Props.fence(cem, Vector3.new(132, 0, -98), Vector3.new(178, 0, -98), black)
	for gx = 0, 4 do -- x up to ~141: the crypt sits at x 154..170 with its door (and patrol node) facing west
		for gz = 0, 4 do
			if (gx + gz) % 4 ~= 3 then
				local p =
					Vector3.new(92 + gx * 11.5 + rng:NextNumber(-1.5, 1.5), 0, -164 + gz * 12 + rng:NextNumber(-1, 1))
				-- the style comes from the grid slot, not from `rng`: every style draws the same five numbers
				Props.tombstone(cem, CFrame.new(p) * CFrame.Angles(0, math.pi, 0), rng, (gx * 2 + gz) % 4 + 1)
				if gz < 4 then
					table.insert(candy, p + Vector3.new(4, 0, 6))
				end
			end
		end
	end
	Props.deadTree(cem, CFrame.new(100, 0, -108), rng)
	Props.deadTree(cem, CFrame.new(168, 0, -110), rng)
	-- the cemetery's name on an iron arch over the west gap (z -144..-130). It used to hang at 6-9 studs: a lintel
	-- at the giant's chest that squeezed his route against the fence posts (Studio walk test 2026-10-13). The board's
	-- bottom is now ~15 up, like the EXIT gantry, and the arch posts stand outside the gap.
	for _, z in { -144.7, -129.3 } do
		Build.solid(cem, Vector3.new(1, 18, 1), CFrame.new(78, 9, z), black, Enum.Material.Metal)
	end
	Build.decor(cem, Vector3.new(0.6, 0.6, 16.4), CFrame.new(78, 18, -137), black, Enum.Material.Metal)
	Props.sign(
		cem,
		CFrame.new(78, 16.2, -137) * CFrame.Angles(0, math.rad(90), 0),
		12,
		2.4,
		"MAPLE HILL CEMETERY",
		nil,
		Color3.fromRGB(200, 200, 210)
	)
	local crypt = House.shed(
		cem,
		"Crypt",
		CFrame.lookAt(Vector3.new(162, 0, -150), Vector3.new(150, 0, -150)),
		18,
		16,
		Color3.fromRGB(110, 108, 112),
		Enum.Material.Slate,
		Color3.fromRGB(70, 70, 74),
		false
	)
	-- a family mausoleum against the north hedge: a solid block (nothing to climb: 13 tall, no steps up to it) with a
	-- decor portico. Its front stands 9+ studs from the first row of tombstones.
	local maus = Build.model(cem, "Mausoleum")
	local marble = Color3.fromRGB(150, 148, 152)
	Build.solid(maus, Vector3.new(18, 13, 5), CFrame.new(109, 6.5, -177.5), marble, Enum.Material.Marble)
	for _, x in { 101.5, 105.5, 112.5, 116.5 } do
		Build.cylinder(
			maus,
			11,
			1.2,
			Vector3.new(x, 0.4, -174.4),
			Build.shade(marble, 1.1),
			Enum.Material.Marble,
			false
		)
	end
	local frieze = Build.decor(maus, Vector3.new(20, 1, 3), CFrame.new(109, 11.9, -174.6), marble, Enum.Material.Marble)
	Props.label(frieze, Enum.NormalId.Back, "HOLLOWAY", Color3.fromRGB(40, 38, 44), Enum.Font.Fantasy) -- faces south
	for _, side in { -1, 1 } do -- the pediment: two wedges rising to the middle
		Build.wedge(
			maus,
			Vector3.new(3, 3, 10),
			CFrame.new(109 + side * 5, 13.9, -174.6) * CFrame.Angles(0, math.rad(-90 * side), 0),
			marble,
			Enum.Material.Marble,
			false
		)
	end
	Build.decor(maus, Vector3.new(20, 0.4, 2.4), CFrame.new(109, 0.2, -173.8), marble, Enum.Material.Marble)
	Build.decor(
		maus,
		Vector3.new(4.4, 7.4, 0.3),
		CFrame.new(109, 3.9, -174.95),
		Color3.fromRGB(30, 34, 32),
		Enum.Material.Metal
	)
	-- pumpkin field
	local field = Build.model(areas, "PumpkinField")
	for row = 0, 4 do -- rows stop at z = -122; the barn sits at z -116..-100
		local z = -166 + row * 11
		Build.decor(
			field,
			Vector3.new(76, 0.2, 4),
			CFrame.new(-124, -0.02, z),
			Color3.fromRGB(62, 44, 30),
			Enum.Material.Ground
		)
		for col = 0, 8 do
			if rng:NextNumber() < 0.75 then
				pumpkin(
					field,
					Vector3.new(-158 + col * 8.5 + rng:NextNumber(-1.5, 1.5), 0, z),
					rng:NextNumber(1.6, 3.2)
				)
			end
		end
	end
	Props.scarecrow(field, CFrame.new(-118, 0, -138))
	-- (no bale near the barn door: its patrol node is at x -144)
	for _, p in
		{ Vector3.new(-96, 0, -150), Vector3.new(-104, 0, -112), Vector3.new(-132, 0, -128), Vector3.new(-90, 0, -128) }
	do
		Props.hayBale(field, CFrame.new(p) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0))
	end
	local barn = House.shed(
		field,
		"Barn",
		CFrame.lookAt(Vector3.new(-160, 0, -108), Vector3.new(-150, 0, -108)),
		22,
		20,
		Color3.fromRGB(122, 40, 32),
		Enum.Material.WoodPlanks,
		Color3.fromRGB(50, 40, 36),
		true
	)
	for _, p in { Vector3.new(-120, 0, -150), Vector3.new(-100, 0, -165), Vector3.new(-140, 0, -128) } do
		table.insert(candy, p)
	end
	-- a farm stand facing Maple Lane at the field's east end: a low counter (LowProp) under a decor roof, pumpkins
	-- for sale and a lantern
	local stand = Build.model(field, "FarmStand")
	local scf = CFrame.lookAt(Vector3.new(-76, 0, -162), Vector3.new(-66, 0, -162))
	Build.solid(
		stand,
		Vector3.new(6, 2.8, 2),
		scf * CFrame.new(0, 1.4, 0),
		Props.Colors.wood,
		Enum.Material.WoodPlanks,
		{ CastShadow = false, CollisionGroup = Build.LOW_GROUP }
	)
	for _, x in { -3.2, 3.2 } do
		for _, z in { -1.2, 2.2 } do
			Build.decor(
				stand,
				Vector3.new(0.4, 7, 0.4),
				scf * CFrame.new(x, 3.5, z),
				Props.Colors.wood,
				Enum.Material.Wood
			)
		end
	end
	Build.decor(
		stand,
		Vector3.new(7.6, 0.3, 4.6),
		scf * CFrame.new(0, 7.2, 0.5) * CFrame.Angles(math.rad(-10), 0, 0),
		Color3.fromRGB(150, 44, 36),
		Enum.Material.WoodPlanks
	)
	for i, x in { -2, 0, 2 } do
		pumpkin(stand, (scf * CFrame.new(x, 2.8, 0)).Position, 1.2 + i * 0.15)
	end
	for _, x in { -4.6, 4.6 } do
		Props.crate(stand, scf * CFrame.new(x, 0, 0.4), Vector3.new(2, 1.6, 2), Color3.fromRGB(214, 104, 22))
	end
	local board = Build.decor(
		stand,
		Vector3.new(5, 1.2, 0.2),
		scf * CFrame.new(0, 7.9, -1.4),
		Color3.fromRGB(236, 226, 200),
		Enum.Material.WoodPlanks
	)
	Props.label(board, Enum.NormalId.Front, "PUMPKINS", Color3.fromRGB(150, 44, 36), Enum.Font.Creepster)
	local lantern = Build.decor(
		stand,
		Vector3.new(0.6, 0.8, 0.6),
		scf * CFrame.new(2.6, 6, -0.8),
		Color3.fromRGB(255, 190, 110),
		Enum.Material.Neon
	)
	Build.light(lantern, Color3.fromRGB(255, 170, 90), 12, 0.8, true)
	table.insert(candy, (scf * CFrame.new(0, 0, -3.5)).Position)
	-- park
	local park = Build.model(areas, "Park")
	for _, p in { Vector3.new(90, 0, 75), Vector3.new(112, 0, 92), Vector3.new(150, 0, 80), Vector3.new(95, 0, 130) } do
		Props.tree(park, CFrame.new(p), rng)
	end
	for _, p in { Vector3.new(142, 0, 110), Vector3.new(124, 0, 166), Vector3.new(172, 0, 126) } do
		Props.tree(park, CFrame.new(p), rng)
	end
	for _, p in { Vector3.new(118, 0, 120), Vector3.new(148, 0, 138), Vector3.new(86, 0, 160) } do
		Props.hayBale(park, CFrame.new(p) * CFrame.Angles(0, rng:NextNumber(0, 3), 0))
	end
	for _, p in { Vector3.new(100, 0, 100), Vector3.new(130, 0, 130), Vector3.new(110, 0, 150) } do
		Props.jackOLantern(park, CFrame.new(p), 3, true)
		table.insert(candy, p + Vector3.new(4, 0, 0))
	end
	local toolShed = House.shed(
		park,
		"ToolShed",
		CFrame.lookAt(Vector3.new(160, 0, 158), Vector3.new(150, 0, 158)),
		18,
		16,
		Color3.fromRGB(78, 92, 74),
		Enum.Material.WoodPlanks,
		Color3.fromRGB(44, 44, 40),
		true
	)
	-- a gazebo in the open east half of the park: a low wooden floor (a step), six decor posts (open on every side,
	-- so the AI walks in like anyone: a hero gets no safe room) and a two-tier roof, with a lantern and a bench
	local gazebo = Build.model(park, "Gazebo")
	local gc = Vector3.new(160, 0, 100)
	local trim = Color3.fromRGB(226, 220, 206)
	local slate = Color3.fromRGB(60, 56, 60)
	local deck = Build.cylinder(gazebo, 0.6, 13, gc, Color3.fromRGB(120, 92, 66), Enum.Material.WoodPlanks, true)
	deck.CastShadow = false
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		Build.decor(
			gazebo,
			Vector3.new(0.5, 8.6, 0.5),
			CFrame.new(gc + Vector3.new(math.cos(a) * 5.8, 4.9, math.sin(a) * 5.8)),
			trim,
			Enum.Material.Wood
		)
	end
	Build.cylinder(gazebo, 0.6, 14.4, gc + Vector3.new(0, 9.2, 0), slate, Enum.Material.Slate, false)
	Build.cylinder(gazebo, 1.4, 9, gc + Vector3.new(0, 9.8, 0), slate, Enum.Material.Slate, false)
	Build.cylinder(gazebo, 1.4, 4, gc + Vector3.new(0, 11.2, 0), trim, Enum.Material.Wood, false)
	local glow = Build.decor(
		gazebo,
		Vector3.new(0.7, 1, 0.7),
		CFrame.new(gc + Vector3.new(0, 7.6, 0)),
		Color3.fromRGB(255, 190, 110),
		Enum.Material.Neon
	)
	Build.light(glow, Color3.fromRGB(255, 180, 100), 14, 0.7, true)
	Props.bench(gazebo, CFrame.lookAt(gc + Vector3.new(0, 0.6, 4.4), gc + Vector3.new(0, 0.6, 0)))
	-- a playground (decor: a swing set, a slide, a seesaw and a sandbox) in the west half, clear of the trees
	local play = Build.model(park, "Playground")
	Props.swingSet(play, CFrame.new(98, 0, 110), Color3.fromRGB(40, 110, 150))
	local slide = CFrame.new(108, 0, 120)
	local red = Color3.fromRGB(190, 50, 40)
	Build.decor(play, Vector3.new(3, 0.4, 3), slide * CFrame.new(0, 5, 0), red, Enum.Material.SmoothPlastic)
	for _, x in { -1.3, 1.3 } do
		Build.decor(play, Vector3.new(0.3, 5.2, 0.3), slide * CFrame.new(x, 2.6, 1.3), trim, Enum.Material.Metal)
		Build.decor(
			play,
			Vector3.new(0.25, 6, 0.25),
			slide * CFrame.new(x, 2.8, 2.4) * CFrame.Angles(math.rad(-14), 0, 0),
			Props.Colors.metalDark,
			Enum.Material.Metal
		)
	end
	Build.decor(
		play,
		Vector3.new(1.8, 0.2, 8.4),
		slide * CFrame.new(0, 2.6, -4.6) * CFrame.Angles(math.rad(-34), 0, 0),
		Color3.fromRGB(230, 190, 40),
		Enum.Material.SmoothPlastic
	)
	local saw = CFrame.new(92, 0, 121)
	Build.decor(play, Vector3.new(1, 1, 1), saw * CFrame.new(0, 0.5, 0), Props.Colors.metalDark, Enum.Material.Metal)
	Build.decor(
		play,
		Vector3.new(0.6, 0.3, 9),
		saw * CFrame.new(0, 1.1, 0) * CFrame.Angles(math.rad(10), 0, 0),
		Color3.fromRGB(60, 130, 80),
		Enum.Material.WoodPlanks
	)
	Build.decor(play, Vector3.new(6, 0.5, 6), CFrame.new(102, 0.2, 128), Props.Colors.wood, Enum.Material.WoodPlanks)
	Build.decor(
		play,
		Vector3.new(5.2, 0.5, 5.2),
		CFrame.new(102, 0.3, 128),
		Color3.fromRGB(196, 176, 120),
		Enum.Material.Sand
	)
	table.insert(candy, Vector3.new(102, 0, 116))
	table.insert(candy, Vector3.new(160, 0.6, 96))
	-- woods
	local woods = Build.model(areas, "Woods")
	local cabinAt = Vector3.new(-160, 0, 160)
	local woodsNode = Vector3.new(-125, 0, 115)
	local trunks: { Vector3 } = {}
	-- Trees keep 10 studs apart (a 7+ stud gap between trunks for the giant), clear of the cabin (and the patrol
	-- node at its door) and of the woods patrol node. A bounded retry keeps the seeded layout deterministic.
	local function treeSpotOk(p: Vector3): boolean
		if (p - cabinAt).Magnitude < 24 or (p - woodsNode).Magnitude < 9 then
			return false
		end
		for _, q in trunks do
			if (p - q).Magnitude < 10 then
				return false
			end
		end
		return true
	end
	for i = 1, 16 do
		local p = CFrame.new(rng:NextNumber(-170, -84), 0, rng:NextNumber(66, 172))
		for _ = 1, 40 do
			if treeSpotOk(p.Position) then
				break
			end
			p = CFrame.new(rng:NextNumber(-170, -84), 0, rng:NextNumber(66, 172))
		end
		table.insert(trunks, p.Position)
		if i % 3 == 0 then
			Props.deadTree(woods, p, rng)
		else
			Props.tree(woods, p, rng)
		end
		if i % 4 == 0 then
			table.insert(candy, p.Position + Vector3.new(3, 0, 3))
		end
	end
	-- fallen logs and boulders between the trees (LowProp: knee-high to the giant), each 10+ studs from every trunk
	-- (plus its own half-length), the cabin, the patrol node, the candy by the trees and the other logs, so none of
	-- them pinches a gap; then toadstools at the foot of every other trunk (decor, some glowing faintly). Bounded
	-- retries from `extra`, so every server still builds the same woods.
	local litter: { Vector3 } = {}
	local function litterOk(p: Vector3, r: number): boolean
		if (p - cabinAt).Magnitude < 24 + r or (p - woodsNode).Magnitude < 10 + r then
			return false
		end
		for _, q in trunks do
			if (p - q).Magnitude < 11 + r then
				return false
			end
		end
		for _, q in litter do
			if (p - q).Magnitude < 14 + r then
				return false
			end
		end
		return true
	end
	for i = 1, 7 do
		local isLog = i <= 3
		local r = if isLog then 4.5 else 2
		for _ = 1, 40 do
			local p = Vector3.new(extra:NextNumber(-166, -94), 0, extra:NextNumber(74, 168))
			if litterOk(p, r) then
				local yaw = CFrame.new(p) * CFrame.Angles(0, extra:NextNumber(0, math.pi), 0)
				if isLog then
					Props.log(woods, yaw, extra:NextNumber(6.5, 9), extra:NextNumber(1.4, 2))
				else
					Props.rock(woods, yaw, extra:NextNumber(2.4, 3.6))
				end
				table.insert(litter, p)
				break
			end
		end
	end
	for i, q in trunks do
		if i % 2 == 0 then
			Props.mushrooms(woods, q + Vector3.new(extra:NextNumber(-2.2, 2.2), 0, -2.4), i % 4 == 0, extra)
		end
	end
	local cabin = House.shed(
		woods,
		"Cabin",
		CFrame.lookAt(cabinAt, cabinAt + Vector3.new(10, 0, 0)),
		18,
		16,
		Color3.fromRGB(96, 70, 48),
		Enum.Material.Wood,
		Color3.fromRGB(46, 38, 32),
		false
	)
	-- the community garden (a new area, south of Harvest Road between house 7's back yard and house 14): four raised
	-- beds (Ground slabs: the town map draws them as furrows) with pumpkins, a scarecrow, an arch with its name, a
	-- bench and a rain barrel. Only the bench and the barrel are solid (LowProp), 11+ studs from the houses.
	local garden = Build.model(areas, "Garden")
	local soil = Color3.fromRGB(62, 44, 30)
	for _, x in { 81, 94 } do
		for _, z in { 19, 41 } do
			Build.decor(garden, Vector3.new(3.4, 0.4, 14), CFrame.new(x, 0.1, z), soil, Enum.Material.Ground)
			for k = -1, 1, 2 do
				pumpkin(
					garden,
					Vector3.new(x + extra:NextNumber(-0.6, 0.6), 0.3, z + k * 3.5),
					extra:NextNumber(1.1, 1.7)
				)
			end
		end
	end
	Props.scarecrow(garden, CFrame.new(87.5, 0, 30) * CFrame.Angles(0, math.rad(15), 0), true)
	-- the arch's board rides above the bus shelter's roof (y 8.15, 5.6 studs in front of it): at 8.6 the roof hid up
	-- to 70% of the name from Harvest Road; at 10.6..12.4 every eye line from the road clears it (only a low eye at the
	-- curb, under the shelter's roof, still loses the board's lower half)
	for _, x in { 81.5, 93.5 } do
		Build.decor(garden, Vector3.new(0.5, 12.4, 0.5), CFrame.new(x, 6.2, 4), Props.Colors.wood, Enum.Material.Wood)
	end
	local arch =
		Props.sign(garden, CFrame.new(87.5, 11.5, 4), 11.4, 1.8, "COMMUNITY GARDEN", nil, Color3.fromRGB(150, 210, 110))
	arch.CanCollide = false
	arch.CanQuery = false
	arch.CastShadow = false
	Props.bench(garden, CFrame.new(87.5, 0, 54))
	local barrel =
		Build.cylinder(garden, 3, 2.4, Vector3.new(92, 0, 56), Color3.fromRGB(70, 90, 120), Enum.Material.Metal, true)
	barrel.CollisionGroup = Build.LOW_GROUP
	barrel.CastShadow = false
	table.insert(candy, Vector3.new(87.5, 0, 12))
	table.insert(candy, Vector3.new(87.5, 0, 44))
	table.insert(patrol, Vector3.new(87.5, 0, 22)) -- garden

	for i, shed in { crypt, barn, toolShed, cabin } do
		table.insert(closets, shed.closet)
		table.insert(itemSpots, { cf = shed.itemSpot, house = 100 + i })
		table.insert(patrol, shed.patrol)
		for _, stop in shed.tour do
			table.insert(tour, stop)
		end
	end
	table.insert(patrol, Vector3.new(125, 0, -135)) -- cemetery
	table.insert(patrol, Vector3.new(-124, 0, -140)) -- field
	table.insert(patrol, Vector3.new(125, 0, 115)) -- park
	table.insert(patrol, woodsNode) -- woods
	table.insert(patrol, Vector3.new(0, 0, -165)) -- gate

	-- perimeter hedge (gap in the north side for the gate)
	local edge = Build.folder(root, "Perimeter")
	hedge(edge, -186, -18, -186, -180, 18)
	hedge(edge, 18, 186, -186, -180, 18)
	hedge(edge, -186, 186, 180, 186, 18)
	-- the west side in three: the 12-stud segment beside the pumpkin field is the one the old tractor breaks through
	-- (TractorService hides it, then restores it at the night's end)
	hedge(edge, -186, -180, -180, -150, 18)
	local tractorGap = hedge(edge, -186, -180, -150, -138, 18)
	tractorGap.Name = "TractorGap"
	hedge(edge, -186, -180, -138, 180, 18)
	hedge(edge, 180, 186, -180, 180, 18)
	buildFieldExit(root)

	local gate = buildGate(root)
	Props.sign(
		root,
		CFrame.new(0, 17.6, -181.2) * CFrame.Angles(0, math.pi, 0),
		20,
		3.4,
		"ROAD CLOSED",
		"Call the police to open the gate",
		Color3.fromRGB(255, 214, 90)
	)
	buildEscape(root)
	local rescue = buildRescue(root)
	buildLobby(root, rng)

	-- heroes line up on Maple Lane just north of the ambulance, facing north
	local heroSpawns = {}
	for row = 0, 2 do
		for col = 0, 3 do
			table.insert(heroSpawns, CFrame.new(-7.5 + col * 5, 3.2, 128 + row * 5))
		end
	end

	-- scenery beyond the hedge (its own top-level folder; the town map and every gameplay ray ignore it)
	Backdrop.build(root)

	-- Ambient loops: Maple Lane south and north of the crossing (up one sidewalk, across, down the other) and Harvest
	-- Road east and west (out along the north sidewalk, across, back along the south one). They cross Maple Lane on
	-- the crosswalks (z -35 / -5) and Harvest Road at x +-20, and the far ends mid-block, clear of parked cars.
	local ambientRoutes = {
		route({ { -13.4, 112 }, { -13.4, -5.2 }, { 13.4, -5.2 }, { 13.4, 112 } }),
		route({ { -13.4, -34.8 }, { -13.4, -125 }, { 13.4, -125 }, { 13.4, -34.8 } }),
		route({ { 20, -33.6 }, { 172, -33.6 }, { 172, -5.2 }, { 20, -5.2 } }),
		route({ { -20, -33.6 }, { -172, -33.6 }, { -172, -5.2 }, { -20, -5.2 } }),
	}

	root.Parent = parent
	return {
		root = root,
		lobbySpawn = CFrame.new(0, 3.5, 238),
		heroSpawns = heroSpawns,
		killerSpawns = killerSpawns,
		patrol = patrol,
		itemSpots = itemSpots,
		phoneSpots = phoneSpots,
		residentSpots = residentSpots,
		candySpots = candy,
		closets = closets,
		gate = gate,
		escape = { cf = CFrame.new(0, 6, -228), size = Vector3.new(36, 14, 44) },
		rescue = rescue,
		-- v4 (TractorService): the old tractor at the pumpkin field's west edge, nose to the hedge; the hedge segment it
		-- breaks through; the field exit zone (from inside the gap out into the lane beyond: buildFieldExit)
		tractor = CFrame.lookAt(Vector3.new(-170, 0, -144), Vector3.new(-200, 0, -144)),
		tractorGap = tractorGap,
		fieldEscape = { cf = CFrame.new(-197, 6, -144), size = Vector3.new(26, 14, 16) },
		gateFront = Vector3.new(0, 0, -176),
		tour = tour,
		ambientRoutes = ambientRoutes,
		porchSpots = porchSpots,
		radioSpots = radioSpots,
		-- west and centre on the Harvest Road power poles (road side), east on the Gas & Go kiosk's west wall: decor
		-- boxes, so no lane narrows for the giant
		fuseBoxes = {
			CFrame.lookAt(Vector3.new(-95, 4.6, -36.85), Vector3.new(-95, 4.6, 0)),
			CFrame.lookAt(Vector3.new(40, 4.6, -36.85), Vector3.new(40, 4.6, 0)),
			CFrame.lookAt(Vector3.new(157.95, 4.6, 38), Vector3.new(0, 4.6, 38)),
		},
		mapMin = Vector3.new(-180, -20, -256),
		mapMax = Vector3.new(180, 60, 180),
	}
end

return MapBuilder
