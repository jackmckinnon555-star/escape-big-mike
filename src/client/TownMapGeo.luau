--!strict
-- TownMapGeo: reads the live town (Workspace.Map, built by MapBuilder) into flat 2D shapes for the town map:
-- roads and sidewalks, house and shed footprints, hedges, fences, trees, tombstones, street lights, area tints
-- and labels, the gate, the exit road, the ambulance and the two zones. Reading only, no UI. Units are world
-- studs on the X/Z plane. Nothing here assumes the town's size, so a rescaled town reads the same way.
local Logic = require(script.Parent.TownMapLogic)

local TownMapGeo = {}

export type Rect = {
	kind: string, -- see TownMapDraw.STYLE
	cx: number,
	cz: number,
	sx: number, -- along the shape's own X (before rot)
	sz: number,
	rot: number, -- GUI rotation in degrees (clockwise), 0 = axis-aligned
	name: string?, -- areas: the area model's name (picks the tint)
}
export type Label = { text: string, x: number, z: number }
export type Zone = { cx: number, cy: number, cz: number, sx: number, sy: number, sz: number }
export type Geo = {
	bounds: Logic.Bounds,
	rects: { Rect },
	labels: { Label },
	rescue: Zone, -- the ambulance: "save" townsfolk here
	exit: Zone, -- the exit road beyond the gate (open once the police arrive)
	gate: Rect?,
}

-- The contract's zones (docs/CONTRACTS-V2.md "Map facts"). Used only when the models don't carry
-- ZoneCenter / ZoneSize attributes; the rescue zone then follows the ambulance if it moves.
local RESCUE_FALLBACK: Zone = { cx = 0, cy = 6, cz = 165, sx = 30, sy = 14, sz = 28 }
local AMBULANCE_OFFSET = Vector3.new(0, 0, 5) -- the ambulance (0, 0, 170) from the zone centre (0, 6, 165)
local EXIT_FALLBACK: Zone = { cx = 0, cy = 6, cz = -228, sx = 36, sy = 14, sz = 44 }
local GATE_FALLBACK: Rect = { kind = "gate", cx = 0, cz = -183, sx = 32, sz = 1.5, rot = 0 }

local TALL = 6 -- collidable parts at least this tall make up a building's walls and roof (floors, porches and
-- furniture are lower, fences 3.4)
-- outbuildings drawn as small buildings by name (the mausoleum and the gazebo have no tall walls to find)
local SHEDS = { Crypt = true, Barn = true, ToolShed = true, Cabin = true, Mausoleum = true, Gazebo = true }
local TREES = { Tree = true, DeadTree = true }

type Box = { minX: number, minZ: number, maxX: number, maxZ: number, n: number }

local function newBox(): Box
	return { minX = math.huge, minZ = math.huge, maxX = -math.huge, maxZ = -math.huge, n = 0 }
end

local function grow(b: Box, x0: number, z0: number, x1: number, z1: number)
	b.minX = math.min(b.minX, x0)
	b.minZ = math.min(b.minZ, z0)
	b.maxX = math.max(b.maxX, x1)
	b.maxZ = math.max(b.maxZ, z1)
	b.n += 1
end

-- World-axis footprint of a (possibly rotated) part.
local function growPart(b: Box, p: BasePart)
	local cf, h = p.CFrame, p.Size / 2
	local r, u, l = cf.RightVector, cf.UpVector, cf.LookVector
	local ex = math.abs(r.X) * h.X + math.abs(u.X) * h.Y + math.abs(l.X) * h.Z
	local ez = math.abs(r.Z) * h.X + math.abs(u.Z) * h.Y + math.abs(l.Z) * h.Z
	local c = cf.Position
	grow(b, c.X - ex, c.Z - ez, c.X + ex, c.Z + ez)
end

local function boxRect(b: Box, kind: string): Rect
	return {
		kind = kind,
		cx = (b.minX + b.maxX) / 2,
		cz = (b.minZ + b.maxZ) / 2,
		sx = b.maxX - b.minX,
		sz = b.maxZ - b.minZ,
		rot = 0,
	}
end

-- A part's footprint: its own rectangle when it is only turned about Y (fences, rails), else its world box.
local function partRect(p: BasePart, kind: string): Rect
	local cf = p.CFrame
	local block = not p:IsA("Part") or (p :: Part).Shape == Enum.PartType.Block
	if block and math.abs(cf.UpVector.Y) > 0.98 then
		local r = cf.RightVector
		local sx, sz, rot = Logic.squareUp(p.Size.X, p.Size.Z, math.deg(math.atan2(r.Z, r.X)))
		return { kind = kind, cx = cf.X, cz = cf.Z, sx = sx, sz = sz, rot = rot }
	end
	local b = newBox()
	growPart(b, p)
	return boxRect(b, kind)
end

local function partsBox(root: Instance, keep: ((BasePart) -> boolean)?): Box
	local b = newBox()
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and (keep == nil or keep(d)) then
			growPart(b, d)
		end
	end
	return b
end

local function isWall(p: BasePart): boolean
	return p.CanCollide and p.Size.Y >= TALL and p.Transparency < 1
end

-- A building's footprint: its walls and roof. Falls back to every part if it has no tall walls.
local function buildingBox(m: Instance): Box
	local b = partsBox(m, isWall)
	if b.n == 0 then
		b = partsBox(m)
	end
	return b
end

-- Sheds by name, or anything with walls (3+ tall collidable parts) at least 8 studs across.
local function isBuilding(m: Model): boolean
	if SHEDS[m.Name] then
		return true
	end
	local b = partsBox(m, isWall)
	return b.n >= 3 and math.min(b.maxX - b.minX, b.maxZ - b.minZ) >= 8
end

local function zoneFrom(model: Instance?, fallback: Zone): (Zone, boolean)
	if model then
		local c = model:GetAttribute("ZoneCenter")
		local s = model:GetAttribute("ZoneSize")
		if typeof(c) == "Vector3" and typeof(s) == "Vector3" then
			return { cx = c.X, cy = c.Y, cz = c.Z, sx = s.X, sy = s.Y, sz = s.Z }, true
		end
	end
	return fallback, false
end

function TownMapGeo.read(map: Instance): Geo
	local rects: { Rect } = {}
	local labels: { Label } = {}
	local all = newBox()

	local function put(r: Rect)
		table.insert(rects, r)
		local hx, hz = r.sx / 2, r.sz / 2
		if r.rot ~= 0 then
			local radius = math.max(hx, hz)
			hx, hz = radius, radius
		end
		grow(all, r.cx - hx, r.cz - hz, r.cx + hx, r.cz + hz)
	end

	-- the town's ground: inside the perimeter hedge
	local perimeter = map:FindFirstChild("Perimeter")
	if perimeter then
		local b = partsBox(perimeter)
		if b.n > 0 then
			put(boxRect(b, "ground"))
		end
	end

	-- areas: a tint and a label each, plus what's in them
	local areas = map:FindFirstChild("Areas")
	if areas then
		for _, area in areas:GetChildren() do
			if not (area:IsA("Model") or area:IsA("Folder")) then
				continue
			end
			local b = partsBox(area)
			if b.n == 0 then
				continue
			end
			local tint = boxRect(b, "area")
			tint.name = area.Name
			put(tint)
			table.insert(labels, { text = Logic.areaLabel(area.Name), x = tint.cx, z = tint.cz })
			for _, ch in area:GetChildren() do
				if ch:IsA("BasePart") then
					local r = partRect(ch, "fence")
					local long, thin = math.max(r.sx, r.sz), math.min(r.sx, r.sz)
					if ch.Material == Enum.Material.Ground and ch.Size.Y <= 1 then
						r.kind = "row" -- pumpkin-field furrows
						put(r)
					elseif ch.CanCollide and long >= 6 and thin <= 1.2 then
						put(r) -- fence rails (posts are too small to draw)
					end
				elseif ch:IsA("Model") then
					if TREES[ch.Name] then
						local tb = partsBox(ch)
						if tb.n > 0 then
							local r = boxRect(tb, "tree")
							local d = math.clamp(math.min(r.sx, r.sz), 3, 12)
							r.sx, r.sz = d, d
							put(r)
						end
					elseif ch.Name == "Tombstone" then
						local tb = partsBox(ch, function(p)
							return p.CanCollide
						end)
						if tb.n > 0 then
							put(boxRect(tb, "stone"))
						end
					elseif isBuilding(ch) then
						put(boxRect(buildingBox(ch), "shed"))
					end
				end
			end
		end
	end

	-- streets: asphalt is road, the rest sidewalk; paint lines are too thin to matter
	local streets = map:FindFirstChild("Streets")
	if streets then
		for _, d in streets:GetDescendants() do
			if d:IsA("BasePart") then
				local r = partRect(d, if d.Material == Enum.Material.Asphalt then "road" else "walk")
				if math.min(r.sx, r.sz) >= 1.5 then
					put(r)
				end
			end
		end
	end

	-- houses and the Harvest Road shops (attribute Shop; leaf decor parts sit loose in the folder and are skipped)
	local houses = map:FindFirstChild("Houses")
	if houses then
		for _, h in houses:GetChildren() do
			if h:IsA("Model") then
				local b = buildingBox(h)
				if b.n > 0 then
					local kind = if h.Name == "BigMikesHouse"
						then "mikeHouse"
						elseif h:GetAttribute("Shop") == true then "shop"
						else "house"
					put(boxRect(b, kind))
				end
			end
		end
	end

	-- dressing: cars as obstacles, and the pools of light (townsfolk spot Big Mike from further in the light)
	local dressing = map:FindFirstChild("Dressing")
	if dressing then
		for _, d in dressing:GetDescendants() do
			if d:IsA("Model") and d.Name == "Car" then
				local b = partsBox(d, function(p)
					return p.CanCollide
				end)
				if b.n > 0 then
					put(boxRect(b, "car"))
				end
			elseif (d:IsA("PointLight") or d:IsA("SpotLight")) and d.Parent and d.Parent:IsA("BasePart") then
				local pos = (d.Parent :: BasePart).Position
				local size = math.clamp((d :: Light).Brightness * 6 + 6, 8, 16)
				put({ kind = "lamp", cx = pos.X, cz = pos.Z, sx = size, sz = size, rot = 0 })
			end
		end
	end

	-- perimeter hedges
	if perimeter then
		for _, d in perimeter:GetDescendants() do
			if d:IsA("BasePart") then
				put(partRect(d, "hedge"))
			end
		end
	end

	-- the exit road beyond the gate: its road, its hedges and the waiting police car
	local escape = map:FindFirstChild("EscapeRoad")
	local exitRoad: Box? = nil
	if escape then
		local rb = newBox()
		for _, d in escape:GetDescendants() do
			if d:IsA("BasePart") and not d:FindFirstAncestor("Car") then
				if d.Material == Enum.Material.Asphalt then
					put(partRect(d, "road"))
					growPart(rb, d)
				elseif d.Material == Enum.Material.LeafyGrass then
					put(partRect(d, "hedge"))
				end
			elseif d:IsA("Model") and d.Name == "Car" then
				local b = partsBox(d, function(p)
					return p.CanCollide
				end)
				if b.n > 0 then
					put(boxRect(b, "car"))
				end
			end
		end
		if rb.n > 0 then
			exitRoad = rb
		end
	end

	-- the gate: two pillars, and the bar between them (coloured by whether the police are here)
	local gate: Rect? = nil
	local gateModel = map:FindFirstChild("Gate")
	if gateModel then
		local pillars: { Box } = {}
		for _, d in gateModel:GetChildren() do
			if d:IsA("BasePart") and d.CanCollide and d.Size.Y >= 10 then
				local b = newBox()
				growPart(b, d)
				table.insert(pillars, b)
				put(boxRect(b, "pillar"))
			end
		end
		if #pillars >= 2 then
			table.sort(pillars, function(a, b)
				return a.minX < b.minX
			end)
			local a, b = pillars[1], pillars[#pillars]
			local x0, x1 = a.maxX, b.minX
			gate = {
				kind = "gate",
				cx = (x0 + x1) / 2,
				cz = (a.minZ + a.maxZ + b.minZ + b.maxZ) / 4,
				sx = math.max(2, x1 - x0),
				sz = 1.5,
				rot = 0,
			}
		end
	end
	if not gate then
		gate = table.clone(GATE_FALLBACK)
	end

	-- the ambulance (rescue point)
	local rescueModel = map:FindFirstChild("RescuePoint")
	local ambulance: Rect? = nil
	if rescueModel then
		local amb = rescueModel:FindFirstChild("Ambulance")
		if amb then
			local b = partsBox(amb)
			if b.n > 0 then
				ambulance = boxRect(b, "ambulance")
				put(ambulance :: Rect)
			end
		end
	end

	-- zones: the models' ZoneCenter / ZoneSize attributes, else the contract's boxes (following the ambulance
	-- and the exit road if the town was moved)
	local rescue, rescueExact = zoneFrom(rescueModel, RESCUE_FALLBACK)
	if not rescueExact and ambulance then
		-- the ambulance's box isn't centred on it (cab, light bar), so only follow it once it has really moved
		local ax, az = RESCUE_FALLBACK.cx + AMBULANCE_OFFSET.X, RESCUE_FALLBACK.cz + AMBULANCE_OFFSET.Z
		if math.abs(ambulance.cx - ax) > 10 or math.abs(ambulance.cz - az) > 10 then
			rescue = table.clone(RESCUE_FALLBACK)
			rescue.cx, rescue.cz = ambulance.cx - AMBULANCE_OFFSET.X, ambulance.cz - AMBULANCE_OFFSET.Z
		end
	end
	local exit, exitExact = zoneFrom(escape, EXIT_FALLBACK)
	if not exitExact and exitRoad then
		local r = exitRoad
		if not Logic.inside(r, exit.cx, exit.cz) then
			exit = table.clone(EXIT_FALLBACK)
			exit.cx, exit.cz = (r.minX + r.maxX) / 2, (r.minZ + r.maxZ) / 2
		end
	end
	grow(
		all,
		rescue.cx - rescue.sx / 2,
		rescue.cz - rescue.sz / 2,
		rescue.cx + rescue.sx / 2,
		rescue.cz + rescue.sz / 2
	)
	grow(all, exit.cx - exit.sx / 2, exit.cz - exit.sz / 2, exit.cx + exit.sx / 2, exit.cz + exit.sz / 2)
	if all.n == 0 then
		all = newBox()
		grow(all, -186, -262, 186, 186)
	end

	local margin = 6
	return {
		bounds = {
			minX = all.minX - margin,
			minZ = all.minZ - margin,
			maxX = all.maxX + margin,
			maxZ = all.maxZ + margin,
		},
		rects = rects,
		labels = labels,
		rescue = rescue,
		exit = exit,
		gate = gate,
	}
end

return TownMapGeo
