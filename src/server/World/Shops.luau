--!strict
-- Shops: the Harvest Road shops district (v3). Five single-storey buildings in the free lots along Harvest Road,
-- inside the hedge (MapBuilder picks the lots): Maple Hill Chapel and Pruitt's General Store north of the road (east),
-- Maple Moon Diner and Harvest Hardware south of it (west), and the Gas & Go south of it (east).
--
-- Each is giant-legal like a house (House): walls 16 tall, every doorway 12 wide and 14 tall, a flat floor, lanes of
-- ~6+ studs between the furniture (narrowest: 5.95 at the store's locker, 6.2 round the Gas & Go's snack shelf; the
-- giant's agent needs 5), and nothing a hero can stand on more than ~6 studs up
-- (shelves stop at 5.5, booths at 4.4). Furniture sits in Models named exactly "Furniture" (prompts and blows pass
-- over it: MapService / Prompts), every shop has a Props.closet hide spot (a confessional, a storage locker, a
-- walk-in freezer...), and only two have a phone (the diner and the store: each call is +30 alarm). Storefront glass
-- is Build.wall glass (CanQuery off) with 4.5-stud sills, so a blow or a prompt never passes a closed window.
--
-- Every builder works in the shop's own frame (cf: ground-level centre, local -Z = the street; at(x, y, z) as in
-- House) and returns the same anchors House.build does, so MapBuilder wires them into the Layout the same way. The
-- third argument is where outdoor structures go (Dressing: only the Gas & Go's canopy uses it).
local Build = require(script.Parent.Build)
local House = require(script.Parent.House)
local Props = require(script.Parent.Props)

local Shops = {}

export type Result = {
	model: Model,
	closets: { Props.Closet },
	itemSpots: { CFrame },
	phone: CFrame?,
	-- an emergency radio's spot on the counter (AshbyService): the set's base, facing into the shop. Only the shops
	-- without a phone have one (the Gas & Go and the hardware store), so a counter is never crowded.
	radio: CFrame?,
	residentSpots: { CFrame }, -- floor level, two per shop (more homes for townsfolk)
	patrol: { Vector3 }, -- ground level: inside, out front, out back
	candy: { Vector3 },
	tour: { House.Stop }, -- outside -> rooms -> hide spot -> item -> out the back -> round to the front
}

local H = 16 -- wall height (as House)
local T = 1 -- wall thickness
local DOOR = { width = 12, top = 14 } -- the giant's doorway (House)
local LOW = { CastShadow = false, CollisionGroup = Build.LOW_GROUP }
local SOLID = { CastShadow = false }

local LIT = Color3.fromRGB(255, 214, 150) -- a lit shop window
local DARK = Color3.fromRGB(34, 42, 60) -- a dark one

type Walls = { front: { Build.Opening }, back: { Build.Opening }, left: { Build.Opening }, right: { Build.Opening } }

type Shell = {
	m: Model,
	furn: Model,
	at: (x: number, y: number, z: number) -> CFrame,
}

local function door(along: number): Build.Opening
	return { at = along, width = DOOR.width, bottom = 0, top = DOOR.top }
end

local function glass(along: number, width: number, top: number, pane: Color3): Build.Opening
	return { at = along, width = width, bottom = 4.5, top = top, pane = pane }
end

-- Floor, four walls (front/back openings measured from local x = -w/2, side ones from the front wall's inner face)
-- and, unless the shop builds its own roof, a flat roof that is also the ceiling. Tagged Shop for the town map.
local function shell(
	parent: Instance,
	name: string,
	cf: CFrame,
	w: number,
	d: number,
	walls: Walls,
	color: Color3,
	material: Enum.Material,
	floor: Color3,
	roof: Color3?
): Shell
	local m = Build.model(parent, name)
	m:SetAttribute("Shop", true)
	local function at(x: number, y: number, z: number): CFrame
		return cf * CFrame.new(x, y, z)
	end
	Build.solid(m, Vector3.new(w, 1, d), at(0, -0.4, 0), floor, Enum.Material.WoodPlanks, SOLID)
	Build.wall(m, at(-w / 2, 0, -d / 2 + T / 2), w, H, T, walls.front, color, material)
	Build.wall(m, at(-w / 2, 0, d / 2 - T / 2), w, H, T, walls.back, color, material)
	local turn = CFrame.Angles(0, math.rad(-90), 0)
	Build.wall(m, at(-w / 2 + T / 2, 0, -d / 2 + T) * turn, d - 2 * T, H, T, walls.left, color, material)
	Build.wall(m, at(w / 2 - T / 2, 0, -d / 2 + T) * turn, d - 2 * T, H, T, walls.right, color, material)
	if roof then
		Build.solid(m, Vector3.new(w + 2, 1, d + 2), at(0, H + 0.5, 0), roof, Enum.Material.Slate)
	end
	return { m = m, furn = Build.model(m, "Furniture"), at = at }
end

-- A shop board standing on the flat roof's front edge (text facing the street), with two decor props behind it.
local function roofSign(s: Shell, d: number, width: number, title: string, subtitle: string?, color: Color3)
	Props.sign(s.m, s.at(0, H + 3.4, -d / 2 - 0.7), width, 4.4, title, subtitle, color)
	for _, x in { -width / 3, width / 3 } do
		Build.decor(
			s.m,
			Vector3.new(0.5, 3, 0.5),
			s.at(x, H + 2.5, -d / 2 + 0.2),
			Props.Colors.wood,
			Enum.Material.Wood
		)
	end
end

-- A ceiling light: a glowing panel with a PointLight (every map light is a lit zone: MapService.IsLit).
local function ceilingLight(s: Shell, at: CFrame, color: Color3, range: number, brightness: number, flicker: boolean)
	local panel = Build.decor(s.m, Vector3.new(2, 0.2, 5), at, color, Enum.Material.Neon)
	Build.light(panel, color, range, brightness, flicker):SetAttribute("Powered", true) -- electric (PowerService)
end

-- A row of goods on a shelf face: one coloured strip (cheap, reads as stock from across the room).
local GOODS = {
	Color3.fromRGB(200, 70, 50),
	Color3.fromRGB(220, 180, 60),
	Color3.fromRGB(70, 130, 190),
	Color3.fromRGB(90, 160, 90),
	Color3.fromRGB(230, 120, 40),
}
local function goods(parent: Instance, size: Vector3, cf: CFrame, i: number)
	Build.decor(parent, size, cf, GOODS[(i - 1) % #GOODS + 1], Enum.Material.SmoothPlastic)
end

-- Maple Hill Chapel (18 x 32), by the cemetery. Pews either side of an 8-stud aisle (LowProp: the giant wades), an
-- altar under a rose window, a confessional (the hide spot) and a side door into the lane behind the Maple Lane
-- houses for a chase loop. The steeple is decor: nothing up there to stand on. Candlelight (one flickering light).
function Shops.chapel(parent: Instance, cf: CFrame, _forecourt: Instance): Result
	local w, d = 18, 32
	local name = "Maple Hill Chapel"
	local white = Color3.fromRGB(206, 200, 186)
	local stained = {
		Color3.fromRGB(170, 40, 50),
		Color3.fromRGB(50, 80, 170),
		Color3.fromRGB(200, 150, 40),
		Color3.fromRGB(60, 140, 80),
	}
	local s = shell(parent, "MapleHillChapel", cf, w, d, {
		front = { door(w / 2) },
		back = { { at = w / 2, width = 4, bottom = 11.5, top = 15, pane = stained[1] } },
		left = { glass(4, 4, 11.5, stained[2]), glass(11, 4, 11.5, stained[3]), glass(26, 4, 11.5, stained[4]) },
		-- the side door (local +X side) opens z 3..15 into the lane behind the Maple Lane houses
		right = { glass(5, 4, 11.5, stained[3]), glass(12, 4, 11.5, stained[2]), door(24) },
	}, white, Enum.Material.WoodPlanks, Color3.fromRGB(96, 70, 50), nil)
	local m, furn, at = s.m, s.furn, s.at
	-- ceiling and a gable roof whose ridge runs front to back (the gable faces the street, like a church)
	Build.solid(m, Vector3.new(w, 0.8, d), at(0, H + 0.4, 0), Color3.fromRGB(120, 100, 80), Enum.Material.Wood)
	local rh, half = 9, w / 2 + 1.5
	for _, side in { -1, 1 } do
		Build.wedge(
			m,
			Vector3.new(d + 2, rh, half),
			at(side * half / 2, H + 0.8 + rh / 2, 0) * CFrame.Angles(0, math.rad(-90 * side), 0),
			Color3.fromRGB(46, 42, 46),
			Enum.Material.RoofShingles,
			true
		)
	end
	-- steeple (decor): a tower over the front of the ridge, a stepped spire and a cross
	Build.decor(m, Vector3.new(5, 12, 5), at(0, H + 6.8, -12), white, Enum.Material.WoodPlanks)
	Build.decor(m, Vector3.new(3, 3.4, 5.1), at(0, H + 9.6, -12), Color3.fromRGB(30, 26, 24), Enum.Material.WoodPlanks)
	local y = H + 12.8
	for _, step in { { 4.2, 2 }, { 3, 2.6 }, { 1.8, 3 }, { 0.8, 3 } } do
		Build.decor(
			m,
			Vector3.new(step[1], step[2], step[1]),
			at(0, y + step[2] / 2, -12),
			Color3.fromRGB(56, 52, 56),
			Enum.Material.Slate
		)
		y += step[2]
	end
	local gold = Color3.fromRGB(200, 160, 70)
	Build.decor(m, Vector3.new(0.3, 2.4, 0.3), at(0, y + 1.2, -12), gold, Enum.Material.Metal)
	Build.decor(m, Vector3.new(1.4, 0.3, 0.3), at(0, y + 1.6, -12), gold, Enum.Material.Metal)
	Props.sign(m, at(0, H + 3.2, -d / 2 - 1.35), 10, 2.8, "MAPLE HILL CHAPEL", nil, Color3.fromRGB(236, 226, 196))

	-- pews face the altar (+Z), backrests toward the door; the last row on the side door's side ends at z 1.2
	local wood = Color3.fromRGB(96, 64, 42)
	for _, x in { -6, 6 } do
		for _, z in { -10, -6.5, -3, 0.5 } do
			Build.solid(furn, Vector3.new(4, 1.8, 1.4), at(x, 0.9, z), wood, Enum.Material.WoodPlanks, LOW)
			Build.decor(
				furn,
				Vector3.new(4, 1.8, 0.3),
				at(x, 2.6, z - 0.7) * CFrame.Angles(math.rad(-8), 0, 0),
				wood,
				Enum.Material.WoodPlanks
			)
		end
	end
	-- altar (flush with the back wall: no pocket behind it) with candles, a cross under the rose window, candlelight
	Build.solid(
		furn,
		Vector3.new(6, 3.4, 2.4),
		at(0, 1.7, 13.8),
		Color3.fromRGB(196, 186, 168),
		Enum.Material.Marble,
		SOLID
	)
	Build.decor(furn, Vector3.new(6.2, 0.1, 1.6), at(0, 3.45, 13.6), Color3.fromRGB(110, 40, 120), Enum.Material.Fabric)
	for _, x in { -2.3, 2.3 } do
		Build.cylinder(
			furn,
			1.2,
			0.4,
			at(x, 3.45, 14.2).Position,
			Color3.fromRGB(240, 230, 200),
			Enum.Material.SmoothPlastic,
			false
		)
		Build.decor(
			furn,
			Vector3.new(0.25, 0.4, 0.25),
			at(x, 4.85, 14.2),
			Color3.fromRGB(255, 170, 60),
			Enum.Material.Neon
		)
	end
	Build.decor(m, Vector3.new(0.6, 5, 0.3), at(0, 8.5, d / 2 - 1.2), gold, Enum.Material.Metal)
	Build.decor(m, Vector3.new(3, 0.6, 0.3), at(0, 9.6, d / 2 - 1.2), gold, Enum.Material.Metal)
	local glow =
		Build.decor(m, Vector3.new(0.4, 0.4, 0.4), at(0, 6, 11), Color3.new(), Enum.Material.Neon, { Transparency = 1 })
	Build.light(glow, Color3.fromRGB(255, 160, 90), 18, 0.8, true)
	-- the confessional (hide spot): back to the left wall, door into the aisle, a little cross on top
	local conf = Props.closet(m, at(-8 + 1.9, 0.1, 7) * CFrame.Angles(0, math.rad(-90), 0), Color3.fromRGB(70, 46, 34))
	Build.decor(m, Vector3.new(0.3, 1.4, 0.3), at(-6.1, 9.4, 7), gold, Enum.Material.Metal)
	Build.decor(m, Vector3.new(0.3, 0.3, 0.9), at(-6.1, 9.6, 7), gold, Enum.Material.Metal)

	local item = at(5, 0.1, 13) * CFrame.Angles(0, math.rad(90), 0)
	local outside = at(0, 0, -20).Position
	local back = at(0, 0, 24).Position
	return {
		model = m,
		closets = { conf },
		itemSpots = { item },
		phone = nil,
		residentSpots = { at(5.5, 0.1, -12.5), at(3, 0.1, 8.5) },
		patrol = { at(0, 0, 2).Position, outside, back },
		candy = {
			at(0, 0.1, -6).Position,
			at(-6, 0.1, -13).Position,
			at(-5, 0.4, -19.5).Position,
			at(6, 0, 22).Position,
		},
		tour = {
			{ label = `{name}: outside`, pos = outside },
			{ label = `{name}: aisle`, pos = at(0, 0.1, -8).Position },
			{ label = `{name}: confessional`, pos = conf.front },
			{ label = `{name}: altar`, pos = at(1, 0.1, 9).Position },
			{ label = `{name}: item spot`, pos = item.Position },
			{ label = `{name}: side door (out)`, pos = at(14, 0, 9).Position },
			{ label = `{name}: back yard`, pos = back },
			{ label = `{name}: outside (again)`, pos = outside },
		},
	}
end

-- Pruitt's General Store (26 x 34), the Mayor's store, against the east hedge. Two shelving aisles (5.5 tall) with
-- 6.5-7 stud lanes, a checkout counter with a phone, produce crates, and a storage locker (the hide spot) by the
-- back door.
function Shops.generalStore(parent: Instance, cf: CFrame, _forecourt: Instance): Result
	local w, d = 26, 34
	local name = "Pruitt's General Store"
	local s = shell(parent, "GeneralStore", cf, w, d, {
		front = { glass(3.7, 4.6, 11.5, LIT), door(w / 2), glass(22.3, 4.6, 11.5, LIT) },
		back = { door(w / 2) },
		left = {},
		right = {},
	}, Color3.fromRGB(140, 66, 54), Enum.Material.Brick, Color3.fromRGB(130, 104, 78), Color3.fromRGB(44, 40, 40))
	local m, furn, at = s.m, s.furn, s.at
	local shelf = Color3.fromRGB(150, 150, 146)
	-- checkout counter in the front-right corner (flush with both walls), the phone on its left end
	Build.solid(
		furn,
		Vector3.new(5, 3.4, 2.2),
		at(9.5, 1.7, -14.9),
		Color3.fromRGB(110, 76, 50),
		Enum.Material.Wood,
		SOLID
	)
	Build.decor(furn, Vector3.new(1.2, 0.8, 1), at(10.6, 3.8, -14.9), Props.Colors.metalDark, Enum.Material.Metal)
	-- two gondolas front to back (z -6..5); lanes: wall..-5.5 (6.5), -3.5..3.5 (7), 5.5..wall (6.5). They stop 5+
	-- studs short of the locker's corner, so the left lane opens into the back of the store, not into a pinch.
	for i, x in { -4.5, 4.5 } do
		Build.solid(furn, Vector3.new(2, 5.5, 11), at(x, 2.75, -0.5), shelf, Enum.Material.Metal, SOLID)
		for j, side in { -1, 1 } do
			goods(furn, Vector3.new(0.12, 3.6, 10.4), at(x + side * 1.06, 3, -0.5), i * 2 + j)
		end
	end
	-- wall shelving on the hedge side (decor: it keeps the lane its full 6.5 studs)
	Build.decor(furn, Vector3.new(0.9, 5, 13), at(-11.55, 2.5, -0.5), shelf, Enum.Material.Metal)
	goods(furn, Vector3.new(0.1, 3.4, 12.4), at(-11.05, 2.8, -0.5), 3)
	Props.crate(furn, at(-10, 0.1, -13.5), Vector3.new(2.4, 2, 2.4), Color3.fromRGB(214, 104, 22))
	Props.crate(furn, at(-7.4, 0.1, -13.5), Vector3.new(2.4, 2, 2.4), Color3.fromRGB(176, 30, 36))
	ceilingLight(s, at(0, H - 0.3, 0), Color3.fromRGB(230, 236, 255), 22, 0.7, false)
	-- the storage locker (hide spot): back to the hedge-side wall, door into the back of the store
	local locker =
		Props.closet(m, at(-12 + 1.9, 0.1, 13) * CFrame.Angles(0, math.rad(-90), 0), Color3.fromRGB(96, 110, 104))
	-- outside: the board, a striped awning, a bench and two newspaper boxes on the apron (sidewalk height 0.35)
	roofSign(s, d, 22, "PRUITT'S GENERAL STORE", "Mayor Pruitt, proprietor", Color3.fromRGB(255, 196, 80))
	Build.decor(
		m,
		Vector3.new(w - 1, 0.25, 2.6),
		at(0, 14.6, -d / 2 - 1.2) * CFrame.Angles(math.rad(14), 0, 0),
		Color3.fromRGB(160, 36, 40),
		Enum.Material.Fabric
	)
	Build.decor(m, Vector3.new(w - 1, 0.5, 0.15), at(0, 14.1, -d / 2 - 2.45), Color3.new(1, 1, 1), Enum.Material.Fabric)
	Props.bench(m, at(-8, 0.35, -d / 2 - 3))
	Props.newsBox(m, at(9, 0.35, -d / 2 - 4), Color3.fromRGB(40, 70, 140))
	Props.newsBox(m, at(11.2, 0.35, -d / 2 - 4), Color3.fromRGB(200, 170, 40))

	local item = at(8, 0.1, 12) * CFrame.Angles(0, math.rad(90), 0)
	local outside = at(0, 0, -d / 2 - 3).Position
	local back = at(0, 0, d / 2 + 7).Position
	return {
		model = m,
		closets = { locker },
		itemSpots = { item },
		phone = at(8.2, 3.4, -14.9),
		residentSpots = { at(-8.5, 0.1, -9.5), at(2.5, 0.1, 10.5) },
		patrol = { at(0, 0, -9).Position, outside, back },
		candy = {
			at(0, 0.1, -9).Position,
			at(-8.75, 0.1, 0).Position,
			at(8.75, 0.1, 3).Position,
			at(8, 0.4, -d / 2 - 2.5).Position,
			at(-6, 0, d / 2 + 5).Position,
		},
		tour = {
			{ label = `{name}: outside`, pos = outside },
			{ label = `{name}: checkout`, pos = at(0, 0.1, -10).Position },
			{ label = `{name}: left aisle`, pos = at(-8.75, 0.1, 2).Position },
			{ label = `{name}: storage locker`, pos = locker.front },
			{ label = `{name}: back of the store`, pos = at(0, 0.1, 11).Position },
			{ label = `{name}: item spot`, pos = item.Position },
			{ label = `{name}: back door (out)`, pos = back },
			{ label = `{name}: outside (again)`, pos = outside },
		},
	}
end

-- Gas & Go: a 22 x 22 kiosk against the east hedge (coolers, a snack shelf, a counter and an ice freezer, the hide
-- spot) and a pump island under a canopy 28 studs in front of it. Only the island's two columns are solid (the pumps
-- are LowProp), 10+ studs from anything else. One white light under the canopy. `cf` is the kiosk's. The canopy is
-- built into `forecourt` (MapBuilder: Dressing), so the town map draws the kiosk alone as the building and the
-- canopy's light as a pool of light, not one box over the whole forecourt.
function Shops.gasStation(parent: Instance, cf: CFrame, forecourt: Instance): Result
	local w, d = 22, 22
	local name = "Gas & Go"
	local s = shell(
		parent,
		"GasAndGo",
		cf,
		w,
		d,
		{
			front = { glass(2.5, 3, 11, LIT), door(w / 2), glass(19.5, 3, 11, LIT) },
			back = { door(w / 2) },
			left = {},
			right = {},
		},
		Color3.fromRGB(214, 212, 204),
		Enum.Material.Concrete,
		Color3.fromRGB(150, 150, 146),
		Color3.fromRGB(150, 30, 30)
	)
	local m, furn, at = s.m, s.furn, s.at
	-- inside: a counter by the door, coolers along the left wall, one snack shelf midway between the coolers and the
	-- freezer: lanes 6.2 either side of it, 7.2 to the counter
	Build.solid(
		furn,
		Vector3.new(4, 3.4, 2),
		at(8, 1.7, -7.5),
		Color3.fromRGB(150, 36, 36),
		Enum.Material.SmoothPlastic,
		SOLID
	)
	Build.decor(furn, Vector3.new(1.2, 0.8, 1), at(8.5, 3.8, -7.5), Props.Colors.metalDark, Enum.Material.Metal)
	Build.solid(
		furn,
		Vector3.new(1.8, 5.5, 12),
		at(-9.1, 2.75, 2),
		Color3.fromRGB(200, 204, 208),
		Enum.Material.Metal,
		SOLID
	)
	Build.decor(
		furn,
		Vector3.new(0.1, 4.6, 11.4),
		at(-8.15, 2.9, 2),
		Color3.fromRGB(150, 220, 255),
		Enum.Material.Glass,
		{ Transparency = 0.35 }
	)
	Build.decor(furn, Vector3.new(0.1, 0.3, 11.4), at(-8.12, 5.3, 2), Color3.fromRGB(150, 230, 255), Enum.Material.Neon)
	-- the snack shelf (x -2..0, z -2.5..3): 6.2 studs to the coolers (x -8.2) and to the freezer's near corner
	-- (6.2, 3.3), 7.2 to the counter's; the freezer's front (2.7, 6) and the inside patrol node (4.5, 0) stay 4+
	-- off it. At x -1..1 the freezer corner was 5.2 away, and the legs into and out of the freezer cut past it.
	Build.solid(
		furn,
		Vector3.new(2, 4.5, 5.5),
		at(-1, 2.25, 0.25),
		Color3.fromRGB(150, 150, 146),
		Enum.Material.Metal,
		SOLID
	)
	for j, side in { -1, 1 } do
		goods(furn, Vector3.new(0.12, 3, 5), at(-1 + side * 1.06, 2.5, 0.25), j + 2)
	end
	local freezer =
		Props.closet(m, at(10 - 1.9, 0.1, 6) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(200, 210, 216))
	Props.sign(m, at(0, 15.1, -d / 2 - 0.35), 11, 1.6, "SNACKS - ICE - COFFEE", nil, Color3.fromRGB(255, 236, 200))
	-- an ice chest under the right window
	local ice = Build.solid(
		m,
		Vector3.new(3, 2.4, 1.6),
		at(7.8, 1.2, -d / 2 - 1),
		Color3.fromRGB(220, 230, 240),
		Enum.Material.SmoothPlastic,
		LOW
	)
	Props.label(ice, Enum.NormalId.Front, "ICE", Color3.fromRGB(40, 110, 200))

	-- the pump island under the canopy (centre 28 studs in front of the kiosk)
	local canopyModel = Build.model(forecourt, "GasCanopy")
	local pumps = Build.model(canopyModel, "Furniture")
	local isle = at(-3, 0, -28)
	Build.solid(
		canopyModel,
		Vector3.new(3, 0.6, 14),
		isle * CFrame.new(0, 0.3, 0),
		Color3.fromRGB(150, 146, 140),
		Enum.Material.Concrete,
		SOLID
	)
	for _, z in { -5.5, 5.5 } do
		Build.solid(
			canopyModel,
			Vector3.new(1.2, 14.4, 1.2),
			isle * CFrame.new(0, 7.8, z),
			Color3.fromRGB(220, 220, 220),
			Enum.Material.Metal
		)
	end
	-- the pumps are LowProp: posts 2.4 studs from a column would make a picket the giant could catch on
	for i, z in { -2, 2 } do
		Build.solid(
			pumps,
			Vector3.new(1.6, 4.4, 1),
			isle * CFrame.new(0, 2.8, z),
			if i == 1 then Color3.fromRGB(200, 40, 36) else Color3.fromRGB(230, 200, 60),
			Enum.Material.SmoothPlastic,
			LOW
		)
		for _, x in { -0.82, 0.82 } do
			Build.decor(
				pumps,
				Vector3.new(0.05, 0.8, 0.7),
				isle * CFrame.new(x, 4, z),
				Color3.fromRGB(120, 220, 160),
				Enum.Material.Neon
			)
		end
	end
	local canopy = isle * CFrame.new(0, 15.7, 0)
	Build.decor(canopyModel, Vector3.new(26, 1.4, 18), canopy, Color3.fromRGB(190, 36, 36), Enum.Material.SmoothPlastic)
	local panel = Build.decor(
		canopyModel,
		Vector3.new(24, 0.1, 16),
		canopy * CFrame.new(0, -0.75, 0),
		Color3.fromRGB(235, 240, 255),
		Enum.Material.Neon
	)
	Build.light(panel, Color3.fromRGB(225, 235, 255), 24, 1, false):SetAttribute("Powered", true)
	Props.sign(
		canopyModel,
		isle * CFrame.new(0, 17.8, -9.3),
		12,
		2.6,
		"GAS & GO",
		"Open 24 hours",
		Color3.fromRGB(255, 90, 60)
	)

	local item = at(-5, 0.1, 8)
	local outside = at(0, 0, -d / 2 - 4).Position
	local pumpside = (isle * CFrame.new(-7, 0, 0)).Position
	local back = at(0, 0, d / 2 + 5).Position
	return {
		model = m,
		closets = { freezer },
		itemSpots = { item },
		phone = nil,
		-- on the counter's door end, clear of the register (x 7.9..9.1), facing into the kiosk
		radio = at(6.95, 3.4, -7.5) * CFrame.Angles(0, math.pi, 0),
		residentSpots = { at(-4.5, 0.1, -7), at(5, 0.1, -2) },
		patrol = { at(4.5, 0, 0).Position, outside, pumpside, back },
		candy = {
			at(0, 0.1, -7).Position,
			at(-4.5, 0.1, 5).Position,
			(isle * CFrame.new(-6.5, 0.4, -4)).Position,
			(isle * CFrame.new(6, 0.4, 4)).Position,
		},
		tour = {
			{ label = `{name}: pumps`, pos = pumpside },
			{ label = `{name}: outside`, pos = outside },
			{ label = `{name}: inside`, pos = at(4.5, 0.1, -3).Position },
			{ label = `{name}: ice freezer`, pos = freezer.front },
			{ label = `{name}: item spot`, pos = item.Position },
			{ label = `{name}: back door (out)`, pos = back },
			{ label = `{name}: outside (again)`, pos = outside },
		},
	}
end

-- Maple Moon Diner (18 x 32), a long dining car: booths along one wall, a counter with stools (decor) along the
-- other, a 9-stud lane between them; a kitchen at the back with a stove, a walk-in freezer (the hide spot) and the
-- back door. A phone on the counter. Teal light, a neon stripe and the board on the roof. (Not "Midnight Diner":
-- that is a manga and TV series title.)
function Shops.diner(parent: Instance, cf: CFrame, _forecourt: Instance): Result
	local w, d = 18, 32
	local name = "Maple Moon Diner"
	local warm = Color3.fromRGB(255, 220, 160)
	local s = shell(parent, "MapleMoonDiner", cf, w, d, {
		front = { door(w / 2) },
		back = { door(w / 2) },
		left = { glass(4, 4, 10.5, warm), glass(10.5, 4, 10.5, warm), glass(17, 4, 10.5, warm) },
		right = {
			glass(4, 4, 10.5, warm),
			glass(10.5, 4, 10.5, warm),
			glass(17, 4, 10.5, warm),
			glass(23.5, 4, 10.5, warm),
		},
	}, Color3.fromRGB(176, 184, 190), Enum.Material.Metal, Color3.fromRGB(60, 58, 64), Color3.fromRGB(56, 60, 66))
	local m, furn, at = s.m, s.furn, s.at
	local vinyl = Color3.fromRGB(170, 30, 36)
	local chrome = Color3.fromRGB(200, 204, 210)
	-- booths against the left wall: a table between two high-backed benches (top 4.4)
	for _, z in { -10, -3.5, 3 } do
		Build.solid(
			furn,
			Vector3.new(3.6, 2.8, 2.2),
			at(-6.2, 1.4, z),
			Color3.fromRGB(220, 220, 214),
			Enum.Material.Marble,
			SOLID
		)
		for _, side in { -1, 1 } do
			Build.solid(
				furn,
				Vector3.new(3.6, 4.4, 1.4),
				at(-6.2, 2.2, z + side * 2.2),
				vinyl,
				Enum.Material.Fabric,
				SOLID
			)
		end
	end
	-- the counter along the right wall (x 5..8), stools on the lane side (decor), the phone at its front end
	Build.solid(furn, Vector3.new(3, 3.4, 16), at(6.5, 1.7, -3), vinyl, Enum.Material.SmoothPlastic, SOLID)
	Build.decor(
		furn,
		Vector3.new(3.4, 0.2, 16.4),
		at(6.4, 3.5, -3),
		Color3.fromRGB(226, 226, 232),
		Enum.Material.Marble
	)
	for _, z in { -8, -3.5, 1 } do
		Build.cylinder(furn, 2.3, 0.4, at(4.1, 0.1, z).Position, chrome, Enum.Material.Metal, false)
		Build.cylinder(furn, 0.4, 1.5, at(4.1, 2.4, z).Position, vinyl, Enum.Material.Fabric, false)
	end
	Build.decor(
		furn,
		Vector3.new(1.6, 1.2, 1.6),
		at(6.5, 4.2, 2.5),
		Color3.fromRGB(200, 230, 240),
		Enum.Material.Glass,
		{ Transparency = 0.4 }
	)
	Build.decor(furn, Vector3.new(1.4, 1.8, 1.2), at(6.8, 4.5, -0.5), Props.Colors.metalDark, Enum.Material.Metal)
	-- kitchen: a stove under a hood on the right, the walk-in freezer on the left, the back door between them
	Build.solid(furn, Vector3.new(3, 3.4, 4), at(6.5, 1.7, 11), Color3.fromRGB(70, 70, 76), Enum.Material.Metal, SOLID)
	Build.decor(m, Vector3.new(3.2, 1.2, 4.2), at(6.5, 10, 11), chrome, Enum.Material.Metal)
	local freezer =
		Props.closet(m, at(-8 + 1.9, 0.1, 11) * CFrame.Angles(0, math.rad(-90), 0), Color3.fromRGB(214, 222, 228))
	ceilingLight(s, at(0, H - 0.3, -2), Color3.fromRGB(190, 240, 255), 22, 0.8, false)
	-- outside: a teal neon stripe round the top, chrome bands at the sill line, the board, a newspaper box
	local teal = Color3.fromRGB(60, 230, 220)
	Build.decor(m, Vector3.new(w + 0.2, 0.4, 0.2), at(0, 14.6, -d / 2 - 0.1), teal, Enum.Material.Neon)
	for _, x in { -1, 1 } do
		Build.decor(m, Vector3.new(0.2, 0.4, d), at(x * (w / 2 + 0.1), 14.6, 0), teal, Enum.Material.Neon)
		Build.decor(m, Vector3.new(0.15, 0.5, d), at(x * (w / 2 + 0.08), 3.8, 0), chrome, Enum.Material.Metal)
	end
	roofSign(s, d, 17.4, "MAPLE MOON DINER", "Open all night", Color3.fromRGB(90, 235, 225)) -- 18-wide front
	Props.newsBox(m, at(7.8, 0.35, -d / 2 - 2), Color3.fromRGB(176, 40, 36))

	local item = at(1.5, 0.1, 13)
	local outside = at(0, 0, -d / 2 - 3).Position
	local back = at(0, 0, d / 2 + 6).Position
	return {
		model = m,
		closets = { freezer },
		itemSpots = { item },
		phone = at(6.5, 3.6, -9),
		residentSpots = { at(-2.5, 0.1, -8), at(1.5, 0.1, 8.5) },
		patrol = { at(0, 0, -4).Position, outside, back },
		candy = {
			at(0, 0.1, -12).Position,
			at(1, 0.1, 2).Position,
			at(-2, 0.1, 13).Position,
			at(5, 0.4, -d / 2 - 2).Position,
			at(5, 0, d / 2 + 5).Position,
		},
		tour = {
			{ label = `{name}: outside`, pos = outside },
			{ label = `{name}: booths`, pos = at(0, 0.1, -9).Position },
			{ label = `{name}: counter`, pos = at(1, 0.1, 0).Position },
			{ label = `{name}: walk-in freezer`, pos = freezer.front },
			{ label = `{name}: item spot`, pos = item.Position },
			{ label = `{name}: back door (out)`, pos = back },
			{ label = `{name}: outside (again)`, pos = outside },
		},
	}
end

-- Harvest Hardware (26 x 32), against the west hedge, dark inside (no light: the creepy one). A central gondola and
-- racks on both walls (5.5 tall), 9.5-stud lanes, a counter by the door, a pegboard, and a storage locker (the hide
-- spot) by the back door.
function Shops.hardware(parent: Instance, cf: CFrame, _forecourt: Instance): Result
	local w, d = 26, 32
	local name = "Harvest Hardware"
	local s = shell(parent, "HarvestHardware", cf, w, d, {
		front = { glass(3.7, 4.6, 11.5, DARK), door(w / 2), glass(22.3, 4.6, 11.5, DARK) },
		back = { door(w / 2) },
		left = {},
		right = {},
	}, Color3.fromRGB(92, 100, 82), Enum.Material.WoodPlanks, Color3.fromRGB(110, 110, 106), Color3.fromRGB(40, 40, 38))
	local m, furn, at = s.m, s.furn, s.at
	local rack = Color3.fromRGB(120, 92, 60)
	Build.solid(
		furn,
		Vector3.new(5, 3.4, 2.2),
		at(9.5, 1.7, -13.9),
		Color3.fromRGB(96, 70, 48),
		Enum.Material.Wood,
		SOLID
	)
	Build.decor(furn, Vector3.new(1.2, 0.8, 1), at(10.6, 3.8, -13.9), Props.Colors.metalDark, Enum.Material.Metal)
	-- a central gondola and a rack on each side wall: lanes -10.5..-1 and 1..10.5
	Build.solid(furn, Vector3.new(2, 5.5, 12), at(0, 2.75, 1), rack, Enum.Material.Wood, SOLID)
	goods(furn, Vector3.new(0.12, 3.6, 11.4), at(-1.06, 3, 1), 1)
	goods(furn, Vector3.new(0.12, 3.6, 11.4), at(1.06, 3, 1), 2)
	for i, x in { -11.25, 11.25 } do
		Build.solid(furn, Vector3.new(1.5, 5.5, 12), at(x, 2.75, 1), rack, Enum.Material.Wood, SOLID)
		goods(furn, Vector3.new(0.12, 3.6, 11.4), at(x - math.sign(x) * 0.81, 3, 1), i + 3)
	end
	-- a pegboard of tools left of the back door
	Build.decor(
		m,
		Vector3.new(5.5, 5, 0.2),
		at(-9.25, 7, d / 2 - 1.15),
		Color3.fromRGB(150, 120, 80),
		Enum.Material.Wood
	)
	for i, x in { -11, -9.3, -7.6 } do
		Build.decor(
			m,
			Vector3.new(0.4, 2.6 - i * 0.3, 0.2),
			at(x, 7, d / 2 - 1.3) * CFrame.Angles(0, 0, math.rad(i * 12 - 24)),
			Props.Colors.metalDark,
			Enum.Material.Metal
		)
	end
	local locker =
		Props.closet(m, at(12 - 1.9, 0.1, 11.5) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(70, 84, 96))
	roofSign(s, d, 22, "HARVEST HARDWARE", "Tools - Paint - Lumber", Color3.fromRGB(240, 200, 90))
	-- a wheelbarrow and sacks out front (decor)
	local wb = at(-9, 0.35, -d / 2 - 2.2)
	Build.decor(m, Vector3.new(2.2, 1, 3), wb * CFrame.new(0, 1.4, 0), Color3.fromRGB(40, 110, 70), Enum.Material.Metal)
	Build.decor(
		m,
		Vector3.new(0.4, 1.2, 1.2),
		wb * CFrame.new(0, 0.6, -1.6),
		Props.Colors.black,
		Enum.Material.SmoothPlastic,
		{ Shape = Enum.PartType.Cylinder }
	)
	for _, z in { -0.4, 0.6 } do
		Build.decor(
			m,
			Vector3.new(1.8, 0.8, 1),
			at(-11.6, 0.75 + z * 0.8, -d / 2 - 1.6 + z),
			Color3.fromRGB(190, 176, 140),
			Enum.Material.Fabric
		)
	end

	local item = at(-7, 0.1, 11.5)
	local outside = at(0, 0, -d / 2 - 3).Position
	local back = at(0, 0, d / 2 + 6).Position
	return {
		model = m,
		closets = { locker },
		itemSpots = { item },
		phone = nil,
		-- on the counter's door end, clear of the register (x 10..11.2), facing into the dark shop
		radio = at(8.3, 3.4, -13.9) * CFrame.Angles(0, math.pi, 0),
		residentSpots = { at(-6, 0.1, -10.5), at(4, 0.1, -8) },
		patrol = { at(0, 0, -9).Position, outside, back },
		candy = {
			at(0, 0.1, -9).Position,
			at(-5.75, 0.1, 1).Position,
			at(5.75, 0.1, 3).Position,
			at(-4, 0.4, -d / 2 - 2).Position,
			at(6, 0, d / 2 + 5).Position,
		},
		tour = {
			{ label = `{name}: outside`, pos = outside },
			{ label = `{name}: front`, pos = at(0, 0.1, -9).Position },
			{ label = `{name}: left aisle`, pos = at(-5.75, 0.1, 0).Position },
			{ label = `{name}: storage locker`, pos = locker.front },
			{ label = `{name}: item spot`, pos = item.Position },
			{ label = `{name}: back door (out)`, pos = back },
			{ label = `{name}: outside (again)`, pos = outside },
		},
	}
end

return Shops
