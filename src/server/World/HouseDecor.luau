--!strict
-- HouseDecor: each house's own look for the v3 "fuller town". A seeded theme (siding, trim and shutter colours,
-- string lights, what stands on the porch and in the yard, a car in the drive) plus non-blocking room dressing.
-- Every draw comes from the house's OWN Random (seeded by its index), never from MapBuilder's shared Random(1031): a
-- draw added there would reshuffle the seeded trees, tombstones and pumpkins and could close one of the giant's paths.
-- Everything built here is decor (no collision, no queries): it never closes a lane, stops a prompt or a blow, or
-- hides anyone. The one solid extra, a car in the drive, is placed by House and parked by MapBuilder in Dressing.
--
-- A house's local frame (House.build; -Z = the street, F = the front wall's face at z = -d/2):
--   door lane    x -6..6 from the door to the lot line (the walkway and the fence gap)
--   porch slab   x -8..8, z F..F-5;  jack-o'-lanterns at x -5 and +5;  the porch host's spot at x = -9.5, z = F-2
--   tree         x = +-w/3 (side picked by House's shared draw), halfway down the yard
--   drive        x 12.8..19.2 when the tree stands on the left (House): the car fills the yard's depth
-- so porch dressing stands at x 10.2 or x -16.5 (beyond the host), and yard dressing on the open side or the far corner.
local Build = require(script.Parent.Build)
local Props = require(script.Parent.Props)

local HouseDecor = {}

export type Theme = {
	rng: Random,
	siding: Color3,
	trim: Color3,
	shutter: Color3?, -- nil: no shutters
	lights: { Color3 }?, -- string lights along the eave (lit houses only)
	porch: { string }, -- two porch kinds (see PORCH)
	yard: { string }, -- two yard kinds (see YARD)
	driveway: boolean, -- wants a car in the drive (House parks it only if the tree leaves room)
	car: Color3,
	rug: Color3,
	picture: Color3,
	leaf: Color3,
}

-- What House knows about the house being dressed.
export type Frame = {
	at: (x: number, y: number, z: number) -> CFrame,
	w: number,
	d: number,
	yard: number,
	h: number, -- wall height
	lit: boolean,
	big: boolean,
	treeSide: number, -- +1 or -1: the tree is at x = treeSide * w / 3
	driveway: boolean, -- a car stands in the drive (x 12.8..19.2)
	coatCloset: boolean,
}

-- Muted Halloween-suburb sidings (dusty, never neon) and trims.
local SIDINGS = {
	Color3.fromRGB(122, 132, 110), -- sage
	Color3.fromRGB(96, 112, 132), -- slate blue
	Color3.fromRGB(164, 138, 84), -- mustard
	Color3.fromRGB(132, 78, 66), -- brick red
	Color3.fromRGB(176, 164, 140), -- cream
	Color3.fromRGB(118, 108, 128), -- grey lavender
	Color3.fromRGB(78, 112, 112), -- teal
	Color3.fromRGB(140, 104, 108), -- dusty rose
	Color3.fromRGB(112, 104, 92), -- taupe
	Color3.fromRGB(84, 92, 104), -- charcoal blue
}
local TRIMS = {
	Color3.fromRGB(220, 214, 200),
	Color3.fromRGB(196, 186, 160),
	Color3.fromRGB(64, 48, 40),
	Color3.fromRGB(34, 32, 34),
}
local SHUTTERS = {
	Color3.fromRGB(40, 66, 50),
	Color3.fromRGB(30, 30, 34),
	Color3.fromRGB(96, 34, 38),
	Color3.fromRGB(36, 48, 80),
	Color3.fromRGB(150, 110, 40),
}
local ORANGE = Color3.fromRGB(255, 140, 40)
local PURPLE = Color3.fromRGB(170, 80, 255)
local GREEN = Color3.fromRGB(110, 255, 90)
local LIGHT_SETS = { { ORANGE, PURPLE }, { ORANGE }, { GREEN, PURPLE }, { ORANGE, GREEN, PURPLE } }
local CARS = {
	Color3.fromRGB(110, 36, 34),
	Color3.fromRGB(46, 60, 88),
	Color3.fromRGB(150, 150, 150),
	Color3.fromRGB(56, 74, 56),
	Color3.fromRGB(176, 160, 120),
	Color3.fromRGB(30, 30, 34),
}
local RUGS = {
	Color3.fromRGB(110, 40, 40),
	Color3.fromRGB(46, 70, 96),
	Color3.fromRGB(120, 96, 50),
	Color3.fromRGB(70, 86, 60),
}
local PICTURES = {
	Color3.fromRGB(70, 110, 150),
	Color3.fromRGB(150, 120, 70),
	Color3.fromRGB(90, 130, 90),
	Color3.fromRGB(140, 80, 90),
}
local FLOWERS = { Color3.fromRGB(200, 60, 40), Color3.fromRGB(230, 170, 40), Color3.fromRGB(150, 60, 160) }
local HAT = { Color3.fromRGB(190, 40, 36), Color3.fromRGB(40, 110, 60), Color3.fromRGB(60, 60, 150) }

-- Porch and yard kinds. Porch: things a family puts out for Halloween. Yard: things that just live there.
local PORCH = { "pumpkins", "tombstones", "skeleton", "scarecrow", "ghost", "hay", "cauldron" }
local YARD = { "flowers", "bushes", "swing", "bike", "gnome", "leaves" }
local BIG_YARD = { swing = true } -- needs the open side of the yard

local function pick(rng: Random, list: { string }, n: number): { string }
	local pool = table.clone(list)
	local out = {}
	for _ = 1, math.min(n, #pool) do
		local i = rng:NextInteger(1, #pool)
		table.insert(out, pool[i])
		table.remove(pool, i)
	end
	return out
end

-- The seeded theme of house `index`. Big Mike's house keeps its dark look and gets none of the cheer.
function HouseDecor.theme(index: number, big: boolean): Theme
	local rng = Random.new(52000 + index * 7)
	return {
		rng = rng,
		siding = SIDINGS[rng:NextInteger(1, #SIDINGS)],
		trim = TRIMS[rng:NextInteger(1, #TRIMS)],
		shutter = if not big and rng:NextNumber() < 0.7 then SHUTTERS[rng:NextInteger(1, #SHUTTERS)] else nil,
		lights = if not big and rng:NextNumber() < 0.6 then LIGHT_SETS[rng:NextInteger(1, #LIGHT_SETS)] else nil,
		porch = if big then {} else pick(rng, PORCH, 2),
		yard = if big then {} else pick(rng, YARD, 2),
		driveway = not big and rng:NextNumber() < 0.55,
		car = CARS[rng:NextInteger(1, #CARS)],
		rug = if big then Color3.fromRGB(40, 30, 28) else RUGS[rng:NextInteger(1, #RUGS)],
		picture = if big then Color3.fromRGB(60, 20, 20) else PICTURES[rng:NextInteger(1, #PICTURES)],
		leaf = Color3.fromRGB(46 + rng:NextInteger(0, 20), 74 + rng:NextInteger(0, 24), 40),
	}
end

-- A plain pumpkin (no face): two parts.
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

local function porchThing(m: Model, kind: string, cf: CFrame, t: Theme)
	local rng = t.rng
	if kind == "pumpkins" then
		for i, off in { Vector3.new(0, 0, 0), Vector3.new(1.6, 0, 0.6), Vector3.new(-0.6, 0, 1.4) } do
			pumpkin(m, (cf * CFrame.new(off)).Position, rng:NextNumber(1.2, 2) * (if i == 1 then 1.2 else 1))
		end
	elseif kind == "tombstones" then
		for i, x in { -1.2, 1.4 } do
			local s = cf * CFrame.new(x, 0, 0) * CFrame.Angles(0, rng:NextNumber(-0.3, 0.3), math.rad(i * 4 - 6))
			local c = Color3.fromRGB(120, 120, 128)
			Build.decor(m, Vector3.new(1.8, 2.4, 0.4), s * CFrame.new(0, 1.1, 0), c, Enum.Material.Slate)
			Build.decor(
				m,
				Vector3.new(0.4, 1.8, 1.8),
				s * CFrame.new(0, 2.3, 0) * CFrame.Angles(0, math.rad(90), 0),
				c,
				Enum.Material.Slate,
				{ Shape = Enum.PartType.Cylinder }
			)
		end
	elseif kind == "skeleton" then
		Props.skeleton(m, cf * CFrame.Angles(0, rng:NextNumber(-0.4, 0.4), 0))
	elseif kind == "scarecrow" then
		Props.scarecrow(m, cf * CFrame.new(0, -1.6, 0) * CFrame.Angles(0, rng:NextNumber(-0.3, 0.3), 0), true)
	elseif kind == "ghost" then
		Props.inflatableGhost(m, cf, rng:NextNumber(5.5, 7))
	elseif kind == "hay" then
		Build.decor(m, Vector3.new(3.6, 2.2, 2.4), cf * CFrame.new(0, 1.1, 0), Props.Colors.hay, Enum.Material.Fabric)
		for _, x in { -1.6, 1.6 } do -- corn stalks
			Build.decor(
				m,
				Vector3.new(0.5, 5, 0.5),
				cf * CFrame.new(x, 2.5, 0.9) * CFrame.Angles(0, 0, x * 0.06),
				Color3.fromRGB(176, 150, 90),
				Enum.Material.Fabric
			)
		end
		pumpkin(m, (cf * CFrame.new(0.4, 2.2, 0)).Position, 1.4)
	elseif kind == "cauldron" then
		Props.cauldron(m, cf)
	end
end

local function yardThing(m: Model, kind: string, cf: CFrame, t: Theme)
	local rng = t.rng
	if kind == "flowers" then
		Props.flowerBed(m, cf, 5, FLOWERS)
	elseif kind == "bushes" then
		Props.bush(m, cf.Position, rng:NextNumber(2.6, 3.4), t.leaf)
		Props.bush(m, (cf * CFrame.new(2.6, 0, 1)).Position, rng:NextNumber(2, 2.8), t.leaf)
	elseif kind == "swing" then
		Props.swingSet(m, cf, SHUTTERS[rng:NextInteger(1, #SHUTTERS)])
	elseif kind == "bike" then
		Props.bike(m, cf * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0), HAT[rng:NextInteger(1, #HAT)])
	elseif kind == "gnome" then
		Props.gnome(m, cf * CFrame.Angles(0, rng:NextNumber(-0.5, 0.5), 0), HAT[rng:NextInteger(1, #HAT)])
		Props.gnome(m, cf * CFrame.new(1.4, 0, 0.6), HAT[rng:NextInteger(1, #HAT)])
	elseif kind == "leaves" then
		Props.leafPile(m, cf.Position, rng:NextNumber(3.5, 5), rng)
	end
end

-- Outside: shutters, string lights along the eave, porch and yard dressing.
function HouseDecor.outside(m: Model, f: Frame, t: Theme)
	if f.big then
		return
	end
	local at, w, F = f.at, f.w, -f.d / 2
	-- shutters beside both front windows (windows are 6 wide at x = +-w/3, sills 4.5 .. 11)
	local shutter = t.shutter
	if shutter then
		for _, sx in { -1, 1 } do
			for _, edge in { -1, 1 } do
				Build.decor(
					m,
					Vector3.new(1.4, 6.5, 0.2),
					at(sx * w / 3 + edge * 3.8, 7.75, F - 0.12),
					shutter,
					Enum.Material.WoodPlanks
				)
			end
		end
	end
	-- string lights under the eave (lit houses: somebody's home)
	local lights = t.lights
	if lights and f.lit then
		Props.stringLights(
			m,
			at(-w / 2 + 1, f.h - 0.3, F - 0.5).Position,
			at(w / 2 - 1, f.h - 0.3, F - 0.5).Position,
			9,
			lights
		)
	end
	-- porch: one thing on the right of the door, one at the far left (the host stands at x -9.5, a candy spot sits at
	-- x -w/3, 4 studs out)
	local slots = { at(10.2, 0, F - 3.2), at(-16.5, 0, F - 2.4) }
	for i, kind in t.porch do
		porchThing(m, kind, slots[i], t)
	end
	-- yard: big things only on the open side (never in the drive); small ones take the open side if it is free, then
	-- the tree-side corner by the lot line (a house with a car in the drive gets one yard thing)
	local open = -f.treeSide
	local openFree = not (f.driveway and open > 0)
	local small = { at(f.treeSide * (w / 2 - 2.5), 0, F - f.yard + 3) }
	if openFree then
		table.insert(small, 1, at(open * 15, 0, F - 10.5))
	end
	local kinds = table.clone(t.yard)
	table.sort(kinds, function(a: string, b: string): boolean -- big things first: they need the open side
		return BIG_YARD[a] == true and BIG_YARD[b] ~= true
	end)
	for _, kind in kinds do
		if BIG_YARD[kind] then
			if openFree then
				yardThing(m, kind, at(open * 13.5, 0, F - 9.5), t)
				openFree = false
				table.remove(small, 1)
			end
		elseif #small > 0 then
			yardThing(m, kind, table.remove(small, 1) :: CFrame, t)
		end
	end
end

-- Inside: rugs, pictures, a floor lamp (no light), a plant, a bookshelf, dishes on the counter. All decor, and all
-- clear of the 5-stud lanes NavAudit walks (House keeps its furniture where it was).
function HouseDecor.inside(m: Model, f: Frame, t: Theme)
	local at, w, d = f.at, f.w, f.d
	local left, right = -w / 2 + 1, w / 2 - 1 -- inner faces of the side walls...
	local back = d / 2 - 1 -- ...and of the back wall
	local dark = f.big
	Props.rug(m, at(-4, 0, -d / 4 + 0.5), Vector2.new(9, 6), t.rug)
	Props.frame(m, at(0, 8, -0.3), Vector2.new(3.2, 2.4), t.picture)
	Props.floorLamp(
		m,
		at(left + 1.5, 0.1, -2),
		if dark then Color3.fromRGB(60, 50, 44) else Color3.fromRGB(236, 214, 170)
	)
	if not f.coatCloset then
		Props.pottedPlant(m, at(right - 1.5, 0.1, -2.5).Position, if dark then Color3.fromRGB(70, 60, 40) else t.leaf)
	end
	-- a bookshelf on the bedroom side of the kitchen/bedroom wall, between the doorway and the wardrobe
	local shelf = at(0.8, 0, 3.6)
	Build.decor(m, Vector3.new(0.9, 6, 3), shelf * CFrame.new(0, 3, 0), Color3.fromRGB(86, 62, 44), Enum.Material.Wood)
	for _, y in { 1.6, 4 } do
		Build.decor(
			m,
			Vector3.new(0.95, 1.3, 2.6),
			shelf * CFrame.new(0, y, 0),
			if dark then Color3.fromRGB(70, 40, 36) else t.picture,
			Enum.Material.SmoothPlastic
		)
	end
	-- dishes on the kitchen counter (its top is at y 3.5 along the left wall, z from 4.5 to back - 0.5)
	for _, z in { 6, 7.6 } do
		Build.decor(
			m,
			Vector3.new(0.12, 1.2, 1.2),
			at(left + 1.3, 3.56, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(226, 226, 220),
			Enum.Material.SmoothPlastic,
			{ Shape = Enum.PartType.Cylinder }
		)
	end
	Build.cylinder(
		m,
		0.9,
		1.3,
		at(left + 1.3, 3.5, back - 4).Position,
		Props.Colors.metalDark,
		Enum.Material.Metal,
		false
	)
	-- bedroom: a rug by the bed and a picture over it
	Props.rug(m, at(right - 9, 0, back - 5), Vector2.new(4, 6), Build.shade(t.rug, 1.2))
	Props.frame(m, at(right - 3.5, 8, back), Vector2.new(3, 2), t.picture)
end

return HouseDecor
