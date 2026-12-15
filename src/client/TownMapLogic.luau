--!strict
-- TownMapLogic: the town map's pure rules. No engine calls and no Roblox types, so they can be checked in Lune.
-- World axes: north is -Z (the top of the map) and east is +X (the right), as in MapBuilder.
local Logic = {}

export type Bounds = { minX: number, minZ: number, maxX: number, maxZ: number }

-- What a map shows, by the viewer's role.
export type View = {
	heroes: boolean, -- other heroes (blue)
	folk: boolean, -- townsfolk, regular and special
	phones: boolean, -- unused phones
	me: boolean, -- your own arrow
	killer: boolean, -- Big Mike's restricted map
}

-- One townsperson as the map draws it.
export type Folk = {
	show: boolean, -- false once Rescued or Caught
	state: string, -- Home | Following | Fleeing
	special: string, -- "" or a Config.specials.roles key
	name: string,
	leader: number, -- UserId of the hero they follow (0 = none)
	mine: boolean, -- following the local player
	title: string?, -- specials only: "SHERIFF - Sheriff Dale"
}

export type Insets = { left: number, top: number, right: number, bottom: number }

export type Box = { x: number, y: number, w: number, h: number }
export type FullLayout = { header: Box, map: Box, legend: Box, unit: number, wide: boolean }
export type Rect = { x0: number, y0: number, x1: number, y1: number }

local NIGHT = { HeadStart = true, Hunt = true }

-- Area model names that read better spelled out. A label is centred on its area and drawn at a fixed size, so it
-- must fit: the garden is only ~16 studs wide between two houses (the in-world arch says COMMUNITY GARDEN; on the
-- map that ran ~110 studs, across both houses).
local AREA_NAMES = {
	Cemetery = "CEMETERY",
	PumpkinField = "PUMPKIN FIELD",
	Park = "PARK",
	Woods = "WOODS",
	Garden = "GARDEN",
}

-- Is a night underway (the town is in play)?
function Logic.inNight(state: string?): boolean
	return state ~= nil and NIGHT[state] == true
end

-- "PumpkinField" -> "PUMPKIN FIELD", "Sheriff" -> "SHERIFF".
function Logic.caps(name: string): string
	local spaced = string.gsub(name, "(%l)(%u)", "%1 %2")
	return string.upper(spaced)
end

function Logic.areaLabel(name: string): string
	return AREA_NAMES[name] or Logic.caps(name)
end

-- Big Mike (unless Config.map.killerSeesTownsfolk) sees the town, the zones, himself and pings: never people.
-- Heroes see everything but Big Mike. Lobby, caught and escaped players see what a hero sees, without an arrow.
-- Outside a night nobody sees people or phones: the player about to become Big Mike is still a "Lobby" while the
-- round is set up (townsfolk already spawned), and must not get a free look at where everyone is.
function Logic.view(role: string, killerSeesTownsfolk: boolean, state: string?): View
	if role == "Killer" then
		return { heroes = false, folk = killerSeesTownsfolk, phones = false, me = true, killer = true }
	end
	local night = Logic.inNight(state)
	return { heroes = night, folk = night, phones = night, me = role == "Hero", killer = false }
end

-- The minimap is for the people in town during a night.
function Logic.showMinimap(state: string?, role: string): boolean
	return Logic.inNight(state) and (role == "Hero" or role == "Killer")
end

-- Which in-world guides (beacon + edge arrow) a player gets: the safe zone while leading townsfolk, the exit once
-- the police are here. Heroes only.
function Logic.guides(role: string, state: string?, followers: number, policeHere: boolean): (boolean, boolean)
	local active = role == "Hero" and Logic.inNight(state)
	return active and followers > 0, active and policeHere
end

-- Reads a townsperson's model attributes (ResidentService). Anything missing falls back: no State = Home,
-- no Special = regular, no DisplayName = the role's name or the model name, no LeaderUserId = nobody.
function Logic.townsperson(
	attrs: { [string]: any },
	fallbackName: string,
	myUserId: number,
	roles: { [string]: any }?
): Folk
	local state = attrs.State
	if state == "Rescued" or state == "Caught" then
		return {
			show = false,
			state = state,
			special = "",
			name = fallbackName,
			leader = 0,
			mine = false,
			title = nil,
		}
	end
	if state ~= "Following" and state ~= "Fleeing" then
		state = "Home"
	end
	local special = if type(attrs.Special) == "string" then attrs.Special else ""
	local role = if special ~= "" and roles then roles[special] else nil
	local name = attrs.DisplayName
	if type(name) ~= "string" or name == "" then
		name = if type(role) == "table" and type(role.name) == "string" then role.name else fallbackName
	end
	local leader = tonumber(attrs.LeaderUserId) or 0
	return {
		show = true,
		state = state,
		special = special,
		name = name,
		leader = leader,
		mine = state == "Following" and leader ~= 0 and leader == myUserId,
		title = if special ~= "" then `{Logic.caps(special)} - {name}` else nil,
	}
end

-- World (x, z) -> canvas scale (u, v), 0..1 across the bounds.
function Logic.toUV(b: Bounds, x: number, z: number): (number, number)
	return (x - b.minX) / (b.maxX - b.minX), (z - b.minZ) / (b.maxZ - b.minZ)
end

function Logic.inside(b: Bounds, x: number, z: number): boolean
	return x >= b.minX and x <= b.maxX and z >= b.minZ and z <= b.maxZ
end

-- A facing (look vector x, z) as a GUI rotation in degrees: 0 = north (up), clockwise positive.
function Logic.heading(lx: number, lz: number): number
	return math.deg(math.atan2(lx, -lz))
end

-- Marker size unit (px) for a map drawn `px` across its short side.
function Logic.unit(px: number): number
	return math.clamp(math.floor(px / 42), 8, 18)
end

-- A footprint turned by a whole number of quarter turns is just an axis-aligned box: swap its sides on odd turns
-- and drop the rotation. The minimap clips the town to a small window, and Roblox's ClipsDescendants has caveats
-- with rotated frames, so the map keeps rotation only for shapes that are really at an angle.
function Logic.squareUp(sx: number, sz: number, rot: number): (number, number, number)
	local q = rot / 90
	local k = math.floor(q + 0.5)
	if math.abs(q - k) > 0.01 then
		return sx, sz, rot
	end
	if k % 2 ~= 0 then
		return sz, sx, 0
	end
	return sx, sz, 0
end

-- Clamp an offset from the minimap centre into its square (half-width `limit`). Returns the point and whether
-- it had to be pulled in (the target is off the minimap).
function Logic.clampSquare(ox: number, oy: number, limit: number): (number, number, boolean)
	local m = math.max(math.abs(ox), math.abs(oy))
	if m <= limit then
		return ox, oy, false
	end
	local s = limit / m
	return ox * s, oy * s, true
end

-- Where an on-screen guide sits. (sx, sy) is the target's viewport point and inFront whether it is in front of
-- the camera. Returns the guide's x, y (inside the screen minus `inset`), the arrow's rotation (0 = up,
-- clockwise) and whether the target itself is on screen (then the arrow points down at it).
function Logic.edge(
	sx: number,
	sy: number,
	inFront: boolean,
	w: number,
	h: number,
	inset: Insets
): (number, number, number, boolean)
	local x0, y0 = inset.left, inset.top
	local x1, y1 = math.max(x0 + 1, w - inset.right), math.max(y0 + 1, h - inset.bottom)
	if inFront and sx >= x0 and sx <= x1 and sy >= y0 and sy <= y1 then
		return sx, sy, 180, true
	end
	local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
	local dx, dy = sx - cx, sy - cy
	if not inFront then
		-- behind the camera the projection is mirrored: flip it, and keep the arrow in the lower half
		-- ("turn around") so it never points up at something behind you
		dx, dy = -dx, math.abs(dy) + (y1 - y0) * 0.5
	end
	if math.abs(dx) < 1e-3 and math.abs(dy) < 1e-3 then
		dy = 1
	end
	local t = math.huge
	if dx > 0 then
		t = math.min(t, (x1 - cx) / dx)
	elseif dx < 0 then
		t = math.min(t, (x0 - cx) / dx)
	end
	if dy > 0 then
		t = math.min(t, (y1 - cy) / dy)
	elseif dy < 0 then
		t = math.min(t, (y0 - cy) / dy)
	end
	return cx + dx * t, cy + dy * t, math.deg(math.atan2(dx, -dy)), false
end

-- Move a guide arrow (centre x, y; half size r) off a HUD element `b` it would cover, inward from the screen edge
-- that element hugs: a minimap on the right edge pushes it left, a panel at the bottom pushes it up, a banner at
-- the top pushes it down. w x h is the screen. Returns the point unchanged when they don't touch.
function Logic.pushOut(x: number, y: number, r: number, b: Rect, w: number, h: number): (number, number)
	if x + r <= b.x0 or x - r >= b.x1 or y + r <= b.y0 or y - r >= b.y1 then
		return x, y
	end
	local cx, cy = (b.x0 + b.x1) / 2, (b.y0 + b.y1) / 2
	local toLeft, toRight, toTop, toBottom = cx, w - cx, cy, h - cy
	local nearest = math.min(toLeft, toRight, toTop, toBottom)
	if nearest == toRight then
		return b.x0 - r, y
	elseif nearest == toLeft then
		return b.x1 + r, y
	elseif nearest == toBottom then
		return x, b.y0 - r
	end
	return x, b.y1 + r
end

function Logic.distanceText(text: string, studs: number): string
	return `{text}  {math.floor(studs + 0.5)} studs`
end

-- The full-screen map's layout for a w x h screen and a map of the given aspect (width / height). Landscape:
-- the key sits to the right of the map; portrait: under it.
function Logic.fullLayout(w: number, h: number, aspect: number): FullLayout
	local m = math.clamp(math.floor(math.min(w, h) * 0.03), 8, 24)
	local headerH = math.clamp(math.floor(h * 0.08), 36, 56)
	local header = { x = m, y = m, w = w - m * 2, h = headerH }
	local top = m * 2 + headerH
	local wide = w >= h * 1.05
	local mapBox: Box
	local legend: Box
	if wide then
		local lw = math.clamp(math.floor(w * 0.26), 170, 340)
		local availW = math.max(60, w - lw - m * 3)
		local availH = math.max(60, h - top - m)
		local mw = math.min(availW, availH * aspect)
		local mh = mw / aspect
		mapBox = { x = m + (availW - mw) / 2, y = top + (availH - mh) / 2, w = mw, h = mh }
		legend = { x = w - m - lw, y = top, w = lw, h = availH }
	else
		local lh = math.clamp(math.floor(h * 0.26), 120, 300)
		local availW = math.max(60, w - m * 2)
		local availH = math.max(60, h - top - lh - m * 2)
		local mw = math.min(availW, availH * aspect)
		local mh = mw / aspect
		mapBox = { x = m + (availW - mw) / 2, y = top, w = mw, h = mh }
		local ly = top + mh + m
		legend = { x = m, y = ly, w = availW, h = math.max(lh, h - ly - m) }
	end
	return {
		header = header,
		map = mapBox,
		legend = legend,
		unit = Logic.unit(math.min(mapBox.w, mapBox.h)),
		wide = wide,
	}
end

return Logic
