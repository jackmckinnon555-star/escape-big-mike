--!strict
-- House: one single-storey suburban house, built in its own local frame (local -Z = the front door side).
-- Rooms: a front room across the whole width, then a kitchen (back-left) and a bedroom (back-right), each
-- reached from the front room. Front door + back door give every house a chase loop.
-- Sized for the giant Big Mike (about 2x a hero: a 10.7-stud body plus his mask, ~2.5 studs of radius): walls are
-- 16 tall and every doorway is 12 wide and 14 tall. Furniture stands against the walls so a 5-stud-wide lane runs
-- from the front door to each doorway, through the kitchen to the back door, and to the front of every wardrobe.
-- Returns the gameplay anchors the round systems need (closets, item spots, patrol nodes, candy spots) and a
-- `tour` (every room and wardrobe in walking order) for NavAudit's physical walk test.
-- v3: every house also gets its own seeded look (HouseDecor: siding, trim, shutters, porch and yard dressing, room
-- decor, sometimes a car in the drive) from its own Random. The shared `rng` is drawn exactly as before, in the same
-- order, so the seeded town (and every path NavAudit checked) is unchanged.
local Build = require(script.Parent.Build)
local HouseDecor = require(script.Parent.HouseDecor)
local Props = require(script.Parent.Props)

local House = {}

export type Spec = {
	index: number,
	center: Vector3, -- ground-level centre of the footprint
	facing: Vector3, -- unit vector the front door faces (towards the street)
	w: number, -- width along the front
	d: number, -- depth front to back
	yard: number, -- front wall to the lot line (sidewalk edge)
	siding: Color3,
	roof: Color3,
	lit: boolean, -- warm windows and an interior lamp
	flicker: boolean,
	coatCloset: boolean,
	big: boolean?, -- Big Mike's house: boarded windows, darker, no lights
}

export type Stop = { label: string, pos: Vector3 }

export type Result = {
	model: Model,
	closets: { Props.Closet },
	itemSpots: { CFrame }, -- weapons and first-aid kits
	phone: CFrame?, -- lit houses only
	residentSpots: { CFrame }, -- where townsfolk wait (floor level)
	patrol: { Vector3 },
	candy: { Vector3 },
	spawn: CFrame, -- front room, facing the front door
	tour: { Stop }, -- yard -> rooms -> wardrobes -> back yard -> out again (NavAudit walk test)
	porch: CFrame?, -- lit houses: where a porch host stands (feet level, facing the street, clear of the door lane)
	driveway: CFrame?, -- a car belongs in the drive here (MapBuilder parks it in Dressing, so the map draws it)
	carColor: Color3,
}

local H = 16 -- wall height
local T = 1 -- outer wall thickness
local IT = 0.6 -- interior wall thickness
-- The contract asks for at least 9 wide and 12.5-13 tall. 12 wide leaves a player Big Mike (4.2 studs across the
-- shoulders) ~4 studs of slack a side: at 10 a diagonal approach caught his body on the jamb (Studio, 2026-10-13).
local DOOR = { width = 12, top = 14 }
local WIN = { width = 6, bottom = 4.5, top = 11 }

local INTERIOR = Color3.fromRGB(150, 134, 112)
local FLOOR = Color3.fromRGB(92, 66, 46)
local TRIM = Color3.fromRGB(196, 188, 172)

function House.build(parent: Instance, s: Spec, rng: Random): Result
	local m = Build.model(parent, if s.big then "BigMikesHouse" else `House_{s.index}`)
	local hcf = CFrame.lookAt(s.center, s.center + s.facing)
	local w, d = s.w, s.d
	local function at(x: number, y: number, z: number): CFrame
		return hcf * CFrame.new(x, y, z)
	end
	local name = if s.big then "Big Mike's house" else `house {s.index}`
	-- the house's own look, from its own Random (never the shared one); Big Mike's keeps his dark colours
	local theme = HouseDecor.theme(s.index, s.big == true)

	local pane = if s.lit then Color3.fromRGB(255, 196, 110) else Color3.fromRGB(34, 42, 60)
	local boarded = s.big == true
	local function window(along: number): Build.Opening
		return { at = along, width = WIN.width, bottom = WIN.bottom, top = WIN.top, pane = pane, boarded = boarded }
	end
	local function doorway(along: number): Build.Opening
		return { at = along, width = DOOR.width, bottom = 0, top = DOOR.top }
	end

	-- floor (top at y = 0.1, bottom buried) and ceiling
	Build.solid(m, Vector3.new(w, 1, d), at(0, -0.4, 0), FLOOR, Enum.Material.WoodPlanks, { CastShadow = false })
	Build.solid(m, Vector3.new(w, 0.8, d), at(0, H + 0.4, 0), INTERIOR, Enum.Material.Plaster)

	-- outer walls: front door in the middle, back door into the kitchen (local x = -w/4)
	local siding = if s.big then s.siding else theme.siding
	Build.wall(m, at(-w / 2, 0, -d / 2 + T / 2), w, H, T, {
		doorway(w / 2),
		window(w / 2 - w / 3),
		window(w / 2 + w / 3),
	}, siding, Enum.Material.WoodPlanks)
	Build.wall(m, at(-w / 2, 0, d / 2 - T / 2), w, H, T, {
		doorway(w / 4),
		window(w * 3 / 4),
	}, siding, Enum.Material.WoodPlanks)
	local sideLen = d - 2 * T
	-- side walls run from the front wall to the back wall along local +Z (a -90 degree turn maps X to +Z)
	local turn = CFrame.Angles(0, math.rad(-90), 0)
	Build.wall(m, at(-w / 2 + T / 2, 0, -d / 2 + T) * turn, sideLen, H, T, {
		window(sideLen / 4),
		window(sideLen * 3 / 4),
	}, siding, Enum.Material.WoodPlanks)
	Build.wall(m, at(w / 2 - T / 2, 0, -d / 2 + T) * turn, sideLen, H, T, {
		window(sideLen * 3 / 4),
	}, siding, Enum.Material.WoodPlanks)

	-- interior: divider across the house at z = 0 with doorways at x = -w/4 (kitchen) and x = +w/4 (bedroom),
	-- and a wall between kitchen and bedroom at x = 0
	local inner = w - 2 * T
	Build.wall(m, at(-w / 2 + T, 0, 0), inner, H, IT, {
		doorway(w / 4 - T),
		doorway(w * 3 / 4 - T),
	}, INTERIOR, Enum.Material.Plaster)
	Build.wall(m, at(0, 0, IT / 2) * turn, d / 2 - T - IT / 2, H, IT, {}, INTERIOR, Enum.Material.Plaster)

	-- gable roof: two wedges meeting at a ridge over z = 0 (a wedge is tall at +Z)
	local rh = if s.big then 10 else 8
	local half = d / 2 + 1.5
	Build.wedge(
		m,
		Vector3.new(w + 2, rh, half),
		at(0, H + 0.8 + rh / 2, -half / 2),
		s.roof,
		Enum.Material.RoofShingles,
		true
	)
	Build.wedge(
		m,
		Vector3.new(w + 2, rh, half),
		at(0, H + 0.8 + rh / 2, half / 2) * CFrame.Angles(0, math.pi, 0),
		s.roof,
		Enum.Material.RoofShingles,
		true
	)
	-- trim strip under the eaves
	Build.decor(
		m,
		Vector3.new(w + 0.6, 0.6, 0.4),
		at(0, H + 0.5, -d / 2 - 0.2),
		if s.big then TRIM else theme.trim,
		Enum.Material.SmoothPlastic
	)

	-- porch slab in front of the door
	Build.solid(
		m,
		Vector3.new(DOOR.width + 4, 1, 5),
		at(0, -0.3, -d / 2 - 2.5),
		Color3.fromRGB(110, 106, 100),
		Enum.Material.Concrete,
		{
			CastShadow = false,
		}
	)
	if not s.big then
		local lampAt = at(DOOR.width / 2 + 1.2, DOOR.top - 1.5, -d / 2 - 0.3)
		Build.decor(m, Vector3.new(0.8, 1.2, 0.4), lampAt, Color3.fromRGB(255, 214, 150), Enum.Material.Neon)
		if s.lit then
			Build.light(
				Build.decor(
					m,
					Vector3.new(0.2, 0.2, 0.2),
					lampAt * CFrame.new(0, 0, -0.9),
					Color3.new(),
					Enum.Material.SmoothPlastic,
					{
						Transparency = 1,
					}
				),
				Color3.fromRGB(255, 190, 120),
				18,
				0.8,
				s.flicker
			):SetAttribute("Powered", true) -- electric: a blackout kills it (PowerService)
		end
	end
	-- walkway to the sidewalk
	local walkLen = s.yard - 5
	if walkLen > 0.5 then
		Build.decor(
			m,
			Vector3.new(6, 0.2, walkLen),
			at(0, 0.02, -d / 2 - 5 - walkLen / 2),
			Color3.fromRGB(96, 94, 92),
			Enum.Material.Concrete
		)
	end

	-- furniture (collides, so it is queryable; it is low, so it never blocks Big Mike's eye line). Everything
	-- stands against a wall, clear of the door lanes.
	local furn = Build.model(m, "Furniture")
	local fabric = Color3.fromHSV(rng:NextNumber(), 0.35, 0.35)
	local left, right = -w / 2 + T, w / 2 - T -- inner faces of the side walls
	local front, back = -d / 2 + T, d / 2 - T -- inner faces of the front and back walls
	-- couch along the left wall of the front room, facing into the room
	local couchZ = (front + 2 + front + 11) / 2
	Build.solid(
		furn,
		Vector3.new(3.2, 1.6, 9),
		at(left + 1 + 1.6, 0.9, couchZ),
		fabric,
		Enum.Material.Fabric,
		{ CastShadow = false }
	)
	Build.solid(
		furn,
		Vector3.new(1, 2.6, 9),
		at(left + 0.5, 1.4, couchZ),
		fabric,
		Enum.Material.Fabric,
		{ CastShadow = false }
	)
	-- TV on a low stand in the front-left corner, against the front wall
	local tvX = left + 7.5
	Build.solid(
		furn,
		Vector3.new(6, 2.4, 2),
		at(tvX, 1.3, front + 1.1),
		Color3.fromRGB(50, 40, 32),
		Enum.Material.Wood,
		{
			CastShadow = false,
		}
	)
	Build.decor(
		furn,
		Vector3.new(5, 3, 0.3),
		at(tvX, 4.1, front + 1.3),
		Color3.fromRGB(60, 90, 140),
		Enum.Material.Neon,
		{
			Transparency = if s.lit then 0.2 else 0.85,
		}
	)
	-- side table (the phone) in the front-right corner
	local sideTable = at(right - 2.5, 0, front + 2.5)
	Build.solid(
		furn,
		Vector3.new(2.6, 2.6, 2.6),
		sideTable * CFrame.new(0, 1.4, 0),
		Color3.fromRGB(80, 58, 40),
		Enum.Material.Wood,
		{
			CastShadow = false,
		}
	)
	-- kitchen: counter along the left wall, a table against the kitchen/bedroom wall (the lane from the inner
	-- doorway to the back door runs between them)
	Build.solid(
		furn,
		Vector3.new(2.6, 3.4, back - 5),
		at(left + 1.3, 1.8, (back + 4) / 2),
		Color3.fromRGB(170, 166, 156),
		Enum.Material.Marble,
		{
			CastShadow = false,
		}
	)
	local tableCf = at(-IT / 2 - 3.2, 0, d / 4 + 1)
	Build.solid(
		furn,
		Vector3.new(4, 0.4, 6),
		tableCf * CFrame.new(0, 3.2, 0),
		Color3.fromRGB(110, 80, 52),
		Enum.Material.Wood,
		{
			CastShadow = false,
		}
	)
	for _, x in { -1.6, 1.6 } do
		for _, z in { -2.6, 2.6 } do
			Build.decor(
				furn,
				Vector3.new(0.4, 3, 0.4),
				tableCf * CFrame.new(x, 1.5, z),
				Color3.fromRGB(80, 58, 40),
				Enum.Material.Wood
			)
		end
	end
	-- bedroom: bed in the back-right corner, against the back wall
	local bedCf = at(right - 3.5, 0, back - 4.5)
	Build.solid(
		furn,
		Vector3.new(6, 1.8, 9),
		bedCf * CFrame.new(0, 1, 0),
		Color3.fromRGB(70, 50, 40),
		Enum.Material.Wood,
		{
			CastShadow = false,
		}
	)
	Build.decor(
		furn,
		Vector3.new(5.8, 0.4, 7),
		bedCf * CFrame.new(0, 2.05, 0.8),
		Build.shade(fabric, 1.5),
		Enum.Material.Fabric
	)

	-- hide spots
	local closets = {}
	local wardrobe = Color3.fromRGB(86, 62, 44)
	-- bedroom wardrobe with its back on the kitchen/bedroom wall, door facing +X (the bed is 8 studs across)
	local bedroomCloset = Props.closet(m, at(IT / 2 + 2, 0.1, d / 4 + 1) * CFrame.Angles(0, math.rad(-90), 0), wardrobe)
	table.insert(closets, bedroomCloset)
	local coatCloset: Props.Closet? = nil
	if s.coatCloset then
		-- coat closet on the right wall of the front room, door facing -X, between the side table and the doorway
		coatCloset = Props.closet(m, at(right - 2, 0.1, -d / 4 + 1) * CFrame.Angles(0, math.rad(90), 0), wardrobe)
		table.insert(closets, coatCloset :: Props.Closet)
	end

	-- interior lamp
	if s.lit then
		local lamp = Build.decor(
			m,
			Vector3.new(1.6, 0.4, 1.6),
			at(0, H - 0.3, -d / 4),
			Color3.fromRGB(255, 220, 170),
			Enum.Material.Neon
		)
		Build.light(lamp, Color3.fromRGB(255, 196, 140), 24, 0.9, s.flicker):SetAttribute("Powered", true)
	end

	-- front-yard dressing (the shared rng is drawn exactly as before: the tree's side, then the tree, the lanterns)
	local yardMid = -d / 2 - s.yard / 2
	local treeSide = 1
	if s.big then
		Props.deadTree(m, at(w / 3, 0, yardMid), rng)
		Props.jackOLantern(m, at(-4.5, 0.2, -d / 2 - 2), 2.6, true)
	else
		treeSide = if rng:NextNumber() < 0.5 then 1 else -1
		Props.tree(m, at(treeSide * w / 3, 0, yardMid), rng)
		Props.jackOLantern(m, at(-5, 0.2, -d / 2 - 2.2), rng:NextNumber(1.8, 2.6), s.index % 3 == 0)
		if rng:NextNumber() < 0.6 then
			Props.jackOLantern(m, at(5, 0.2, -d / 2 - 2.4), rng:NextNumber(1.6, 2.2), false)
		end
	end
	-- A car in the drive on the right (x 12.8..19.2, the yard's whole depth) when the tree stands on the left, so it
	-- never squeezes a gap: it closes the strip between itself and the house front, and leaves 6.8 studs to the door
	-- lane. The candy spot at x -w/3 and the mailbox at x 7.5 stay clear.
	local driveway = theme.driveway and not s.big and treeSide < 0 and s.yard >= 14
	-- split-rail fence on the lot line with a 12-stud gap at the walkway, stopping 1 stud past the house so the
	-- side yards between neighbours stay wide open (and stopping at the drive when there is one)
	local lot = -d / 2 - s.yard + 0.4
	Props.mailbox(m, at(7.5, 0, lot + 1.2))
	Props.fence(m, (at(-w / 2 - 1, 0, lot)).Position, (at(-6, 0, lot)).Position)
	Props.fence(m, (at(6, 0, lot)).Position, (at(if driveway then 10.5 else w / 2 + 1, 0, lot)).Position)
	if driveway then
		-- the drive itself: a concrete slab (decor, like the walkway) from the house front to the sidewalk under the car
		-- MapBuilder parks at `driveway`; its top (0.15) sits clear of the leaf patches raked across the yard (0.08)
		Build.decor(
			m,
			Vector3.new(8, 0.2, s.yard),
			at(16, 0.05, -d / 2 - s.yard / 2),
			Color3.fromRGB(96, 94, 92),
			Enum.Material.Concrete
		)
	end
	local frame: HouseDecor.Frame = {
		at = at,
		w = w,
		d = d,
		yard = s.yard,
		h = H,
		lit = s.lit,
		big = s.big == true,
		treeSide = treeSide,
		driveway = driveway,
		coatCloset = s.coatCloset,
	}
	HouseDecor.outside(m, frame, theme)
	HouseDecor.inside(m, frame, theme)

	-- gameplay anchors (y = floor top)
	local fy = 0.1
	local itemSpots = {
		tableCf * CFrame.new(0, 3.4, 0) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
		at(w / 4 - 1, fy, back - 2.5) * CFrame.Angles(0, math.rad(90), 0), -- bedroom floor, beside the bed
	}
	-- lit houses have a working phone on the front-room side table
	local phone = if s.lit then sideTable * CFrame.new(0, 2.7, 0) else nil
	local residentSpots = {
		at(w / 4 - 2, fy, -d / 4 - 1), -- front room, near the side table
		at(-w / 4 - 1, fy, d / 4 + 1), -- kitchen
	}
	local frontRoom = at(0, fy, -d / 4).Position
	local kitchen = at(-w / 4, fy, d / 4 - 1).Position
	local bedroom = at(w / 4 - 1, fy, d / 4 - 3).Position
	local frontYard = at(0, 0, yardMid).Position
	local backYard = at(-w / 4, 0, d / 2 + 8).Position
	local patrol = { frontRoom, kitchen, bedroom, frontYard, backYard }
	local candy = {
		at(3.5, 0.4, -d / 2 - 2).Position, -- porch
		at(-w / 3, 0, yardMid + 3).Position,
		at(w / 2 + 4, 0, 0).Position, -- side yard
		at(-w / 2 - 4, 0, d / 4).Position,
		at(w / 4, fy, -d / 4 - 2).Position, -- front room floor
		at(-w / 4 - 3, fy, d / 4 - 3).Position, -- kitchen floor
	}
	local tour: { Stop } = {
		{ label = `{name}: front yard`, pos = frontYard },
		{ label = `{name}: front room`, pos = frontRoom },
		{ label = `{name}: kitchen`, pos = kitchen },
		{ label = `{name}: back yard`, pos = backYard },
		{ label = `{name}: kitchen (back door)`, pos = kitchen },
		{ label = `{name}: bedroom`, pos = bedroom },
		{ label = `{name}: bedroom wardrobe`, pos = bedroomCloset.front },
		{ label = `{name}: front room (again)`, pos = frontRoom },
	}
	if coatCloset then
		table.insert(tour, { label = `{name}: coat closet`, pos = coatCloset.front })
	end
	table.insert(tour, { label = `{name}: front yard (out)`, pos = frontYard })
	return {
		model = m,
		closets = closets,
		itemSpots = itemSpots,
		phone = phone,
		residentSpots = residentSpots,
		patrol = patrol,
		candy = candy,
		-- front room, in line with the front door and facing it: Big Mike walks straight out instead of cutting
		-- across the room at the door jamb (a diagonal approach caught a player giant on it for ~2 s, Studio
		-- 2026-10-13). MapBuilder puts a second AI 6 studs along +X, so the pair straddles the door's centre line.
		spawn = at(-3, 3.5, -d / 4),
		tour = tour,
		-- on the grass left of the porch slab: 3.5 studs clear of the door lane, 4.5 from the left jack-o'-lantern
		porch = if s.lit and not s.big then at(-9.5, 0, -d / 2 - 2) else nil,
		driveway = if driveway then at(16, 0, -d / 2 - 7) else nil,
		carColor = theme.car,
	}
end

export type ShedResult = {
	closet: Props.Closet,
	itemSpot: CFrame,
	patrol: Vector3,
	tour: { Stop },
}

-- A one-room outbuilding (shed, crypt, barn, cabin) with one doorway, a hide spot and an item spot. Walls are as
-- tall as a house's and the doorway as big, so the giant Big Mike walks straight in.
function House.shed(
	parent: Instance,
	name: string,
	cf: CFrame,
	w: number,
	d: number,
	color: Color3,
	material: Enum.Material,
	roofColor: Color3,
	light: boolean
): ShedResult
	local m = Build.model(parent, name)
	local h = H
	local function at(x: number, y: number, z: number): CFrame
		return cf * CFrame.new(x, y, z)
	end
	Build.solid(m, Vector3.new(w, 1, d), at(0, -0.4, 0), Build.shade(color, 0.7), material, { CastShadow = false })
	Build.wall(m, at(-w / 2, 0, -d / 2 + T / 2), w, h, T, {
		{ at = w / 2, width = DOOR.width, bottom = 0, top = DOOR.top },
	}, color, material)
	Build.wall(m, at(-w / 2, 0, d / 2 - T / 2), w, h, T, {}, color, material)
	local turn = CFrame.Angles(0, math.rad(-90), 0)
	Build.wall(m, at(-w / 2 + T / 2, 0, -d / 2 + T) * turn, d - 2 * T, h, T, {}, color, material)
	Build.wall(m, at(w / 2 - T / 2, 0, -d / 2 + T) * turn, d - 2 * T, h, T, {}, color, material)
	Build.solid(m, Vector3.new(w + 2, 1, d + 2), at(0, h + 0.5, 0), roofColor, Enum.Material.Slate)
	if light then
		local bulb = Build.decor(
			m,
			Vector3.new(0.6, 0.6, 0.6),
			at(0, h - 0.6, 0),
			Color3.fromRGB(255, 210, 150),
			Enum.Material.Neon
		)
		Build.light(bulb, Color3.fromRGB(255, 190, 120), 20, 0.7, true):SetAttribute("Powered", true)
	end
	local closet = Props.closet(
		m,
		at(-w / 2 + T + 2, 0.1, d / 4 - 0.6) * CFrame.Angles(0, math.rad(90 + 180), 0),
		Color3.fromRGB(70, 56, 44)
	)
	local outside = at(0, 0.1, -d / 2 - 6).Position
	local itemSpot = at(w / 4, 0.1, d / 4)
	return {
		closet = closet,
		itemSpot = itemSpot,
		patrol = outside,
		tour = {
			{ label = `{name}: outside`, pos = outside },
			{ label = `{name}: inside`, pos = at(0, 0.1, -d / 8).Position },
			{ label = `{name}: wardrobe`, pos = closet.front },
			{ label = `{name}: item spot`, pos = itemSpot.Position },
			{ label = `{name}: outside (out)`, pos = outside },
		},
	}
end

return House
