--!strict
-- AmbientService: atmosphere-only townsfolk, so Maple Lane looks lived in on Halloween night.
--   Trick-or-treaters - groups of Config.ambient.groupSize kids in Part-built costumes (a ghost sheet, a witch, a
--                       pumpkin, a black cat, a skeleton), each swinging a pumpkin bucket, walking a closed sidewalk
--                       loop (MapBuilder layout.ambientRoutes) in a loose line.
--   Porch hosts       - grown-ups holding a candy bowl on the doorsteps of lit houses (layout.porchSpots).
-- They are scenery, never part of the night: no "Resident" tag, never in ResidentService.Hunted() (so never Big
-- Mike's prey, nor a slash, Sense or Dread target, nor one of the 31 Sense highlights), no prompts, no names, no
-- screams or alarm, no Candy and not in the winner tally.
-- Built ONCE per server (all bodies in parallel, at Start) and reused every night, in Workspace.Round.Ambient: every
-- sight, reach and prompt ray ignores the Round folder, and MapService only ever replaces a round sub-folder by its
-- own name, so this one outlives every night. Every part is in Build.AMBIENT_GROUP (it stands on the world but never
-- touches Big Mike, low props or another ambient body) with CanCollide, CanQuery and CanTouch off. Heroes and
-- townsfolk are in Build.PEOPLE_GROUP, which never collides with Ambient, so nobody bumps into scenery even though a
-- Humanoid switches its torsos back on as it steps (and clients see that). noCollide still switches the root, head and
-- torsos off before every server physics step, so the pathfinder doesn't route townsfolk round a kid.
-- Movement: Humanoid:MoveTo along the route every Config.ambient.tickSeconds (2 Hz), no pathfinding. A layout
-- without ambientRoutes / porchSpots gets loops on the Maple Lane and Harvest Road sidewalks and the porches of the
-- east Maple Lane houses (fallbackRoutes / fallbackPorches).
-- Big Mike: when they SEE one (AI or player; the townsfolk's own rule: nothing solid between) within fleeRange, or
-- stealthFleeRange while he stalks or stands in the shadows, they run from him and fade out. While gone they are
-- parked far under the map, and come back returnSeconds later at a route point (a host: their own porch) at least
-- returnClear from every Big Mike.
local RunService = game:GetService("RunService")
local Lib = script.Parent.Parent:WaitForChild("Lib")
local World = script.Parent.Parent:WaitForChild("World")
local Nav = require(Lib:WaitForChild("Nav"))
local Build = require(World:WaitForChild("Build"))

local AmbientService = {}
local ctx: any
local A: any -- Config.ambient
-- costumes, clothes, routes and porches come from a Random of their own: nothing else's draws ever move
local look = Random.new()
local routes: { { Vector3 } } = {}
local porches: { CFrame } = {}

-- ResidentService.NewBody's body (services never require each other, so the shape is repeated here)
type Body = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	head: BasePart,
	torso: BasePart,
	hand: BasePart?,
}

type Walker = {
	body: Body,
	fades: { { inst: Instance, alpha: number } }, -- every visible part and decal, at its own transparency
	held: { BasePart }, -- the parts its Humanoid keeps switching CanCollide back on (noCollide)
	lastPos: Vector3, -- unstick: where they were when they last moved a stud...
	stillSince: number, -- ...and since when they haven't
}

-- A Big Mike as a tick sees him: where he stands, and whether he is hard to notice (stalking, or in the shadows).
type Mike = { pos: Vector3, sneaky: boolean }

type Party = {
	kind: string, -- "Kids" | "Host"
	members: { Walker },
	route: number, -- kids: the loop they walk (an index into routes)
	point: number, -- kids: the route point they head for
	step: number, -- kids: +1 or -1, which way round the loop
	spot: CFrame?, -- a host's porch
	gone: boolean, -- ran from Big Mike: faded out and parked until backAt
	busy: boolean, -- fading in or out: the tick leaves them be
	backAt: number,
}

local parties: { Party } = {}

-- The R15 parts a Humanoid keeps collidable as it steps (its limbs it keeps off; NewBody disables the falling-down,
-- ragdoll and seated states that would turn them on).
local HELD = { "HumanoidRootPart", "Head", "UpperTorso", "LowerTorso" }
-- Where a party that ran off waits, anchored and invisible, until it comes back: far under the map, out of every
-- lane a chased hero or a follower could take, whatever the Humanoid does with CanCollide.
local PARKED = CFrame.new(0, -150, 0)

local SKIN = {
	Color3.fromRGB(255, 220, 190),
	Color3.fromRGB(234, 184, 146),
	Color3.fromRGB(196, 140, 100),
	Color3.fromRGB(142, 96, 66),
	Color3.fromRGB(96, 64, 44),
}
local WHITE = Color3.fromRGB(240, 240, 236)
local BLACK = Color3.fromRGB(26, 24, 30)
local PURPLE = Color3.fromRGB(104, 52, 138)
local ORANGE = Color3.fromRGB(226, 112, 24)
local GREEN = Color3.fromRGB(56, 92, 46)

-- A trick-or-treater's costume: clothes (head / arms nil = a skin tone) and the pieces worn (ResidentService.Wear).
-- Every kid also swings a pumpkin candy bucket.
type Costume = {
	torso: Color3,
	legs: Color3,
	arms: Color3?,
	head: Color3?,
	pieces: { { piece: string, color: Color3? } },
}

local COSTUMES: { Costume } = {
	-- a ghost: white all over, under a sheet with eye holes
	{ torso = WHITE, legs = WHITE, arms = WHITE, pieces = { { piece = "ghostSheet" } } },
	-- a witch: purple dress, black stockings, a black witch hat
	{ torso = PURPLE, legs = BLACK, pieces = { { piece = "witchHat", color = BLACK } } },
	-- a pumpkin: a round orange suit with a carved face and a stem cap
	{ torso = ORANGE, legs = GREEN, pieces = { { piece = "pumpkinSuit" } } },
	-- a black cat: ears and a tail
	{
		torso = BLACK,
		legs = BLACK,
		arms = BLACK,
		pieces = { { piece = "catEars", color = BLACK }, { piece = "catTail", color = BLACK } },
	},
	-- a skeleton: black suit, white bones and a white face
	{ torso = BLACK, legs = BLACK, arms = BLACK, head = WHITE, pieces = { { piece = "bones" } } },
}

-- A porch host's festive extra (about half wear one) and the colour of their candy bowl.
local HOST_HATS: { { piece: string, color: Color3 } } = {
	{ piece = "witchHat", color = BLACK },
	{ piece = "witchHat", color = PURPLE },
	{ piece = "catEars", color = BLACK },
	{ piece = "beanie", color = ORANGE },
}
local BOWLS = { ORANGE, BLACK, PURPLE }

-- Fallback loops for a layout without ambientRoutes, at sidewalk height (top 0.35). Maple Lane's sidewalks run x 12..18
-- either side: x = +-13 clears the street-light poles at +-15.5 and the bins at +-10.5, and the loops cross the street
-- where it is clear (no car, bin or hero spawn). Harvest Road's run z -38..-32 and -8..-2: z -33 clears the lamps at
-- -35.5, and the west loop turns at x -90, out of Big Mike's front yard.
local function fallbackRoutes(): { { Vector3 } }
	local function v(x: number, z: number): Vector3
		return Vector3.new(x, 0.35, z)
	end
	return {
		{ v(-13, 110), v(-13, 16), v(13, 16), v(13, 110) }, -- Maple Lane, south block
		{ v(-13, -48), v(-13, -165), v(13, -165), v(13, -48) }, -- Maple Lane, north block
		{ v(-20, -33), v(-90, -33), v(-90, -5), v(-20, -5) }, -- Harvest Road, west
		{ v(20, -5), v(100, -5), v(100, -33), v(20, -33) }, -- Harvest Road, east
	}
end

-- Fallback porches for a layout without porchSpots: the east Maple Lane houses (x 49, front wall x 32, all lit), on
-- the porch slab under the porch lamp, 1.5 studs clear of the 12-wide door lane, facing the street.
local function fallbackPorches(): { CFrame }
	local out = {}
	for _, z in { 140, 85, 30, -70, -125 } do
		local at = Vector3.new(29.5, 0.2, z - 7.5)
		table.insert(out, CFrame.lookAt(at, at - Vector3.xAxis))
	end
	return out
end

local function wrap(i: number, n: number): number
	return (i - 1) % n + 1
end

-- Unit flat direction from a to b (+Z when they coincide).
local function heading(a: Vector3, b: Vector3): Vector3
	local d = Nav.flat(b - a)
	return if d.Magnitude > 0.1 then d.Unit else Vector3.zAxis
end

-- Where kid i walks relative to the point the group heads for (dir = the way they walk): in a loose line behind the
-- first, zigzagging a little so they don't file along like ducklings.
local function slot(i: number, dir: Vector3): Vector3
	return -dir * ((i - 1) * A.spacing) + dir:Cross(Vector3.yAxis) * (if i % 2 == 0 then 0.8 else -0.3)
end

-- Stand a body on a ground point, facing `facing` (its rotation only).
local function place(w: Walker, ground: Vector3, facing: CFrame)
	local b = w.body
	b.model:PivotTo(CFrame.new(ground + Vector3.new(0, Nav.standOffset(b.humanoid, b.root), 0)) * facing.Rotation)
	w.lastPos = b.root.Position
	w.stillSince = os.clock()
end

-- Server-owned physics: a body handed to a nearby client would jitter (and that client could move it).
local function serverOwns(w: Walker)
	pcall(function()
		w.body.root:SetNetworkOwner(nil)
	end)
end

-- Fade a party out (to invisible) or back in (to each piece's own transparency) over fadeSeconds. Yields.
local function fade(p: Party, out: boolean)
	local steps = 10
	for s = 1, steps do
		local k = if out then s / steps else 1 - s / steps
		for _, w in p.members do
			for _, f in w.fades do
				(f.inst :: any).Transparency = f.alpha + (1 - f.alpha) * k
			end
		end
		task.wait(A.fadeSeconds / steps)
	end
end

-- The flat distance from a point to the nearest Big Mike (math.huge with none about).
local function nearestMike(at: Vector3, mikes: { Mike }): number
	local best = math.huge
	for _, m in mikes do
		best = math.min(best, Nav.flat(m.pos - at).Magnitude)
	end
	return best
end

-- A route point (route, index) at least returnClear from every Big Mike, at random among those (so groups coming
-- back spread out); nil when there is none.
local function returnPoint(mikes: { Mike }): (number?, number?)
	local options: { { number } } = {}
	for ri, pts in routes do
		for pi, pt in pts do
			if nearestMike(pt, mikes) >= A.returnClear then
				table.insert(options, { ri, pi })
			end
		end
	end
	if #options == 0 then
		return nil, nil
	end
	local o = options[look:NextInteger(1, #options)]
	return o[1], o[2]
end

-- Line a group of kids up at point `pi` of route `ri`, heading for the next point round the loop.
local function lineUp(p: Party, ri: number, pi: number)
	local pts = routes[ri]
	local nextI = wrap(pi + p.step, #pts)
	local dir = heading(pts[pi], pts[nextI])
	for i, w in p.members do
		place(w, pts[pi] + slot(i, dir), CFrame.lookAt(Vector3.zero, dir))
	end
	p.route, p.point = ri, nextI
end

-- Big Mike is close: everyone in the party runs straight away from him and fades out, then waits, parked (anchored,
-- invisible and far under the map: never an unseen obstacle where they fled), until backAt.
local function runOff(p: Party, from: Vector3, now: number)
	p.gone = true
	p.busy = true
	p.backAt = now + A.returnSeconds
	for _, w in p.members do
		local b = w.body
		b.humanoid.WalkSpeed = A.runSpeed
		b.humanoid:MoveTo(b.root.Position + heading(from, b.root.Position) * 40)
	end
	task.spawn(function()
		fade(p, true)
		for _, w in p.members do
			w.body.humanoid:MoveTo(w.body.root.Position)
			w.body.root.Anchored = true
			w.body.model:PivotTo(PARKED)
		end
		p.busy = false
	end)
end

-- Back after running off: kids at a route point far from every Big Mike, a host on their own porch once he has left
-- it. While there is no such place they try again shortly.
local function comeBack(p: Party, mikes: { Mike }, now: number)
	if p.kind == "Host" then
		local spot = p.spot :: CFrame
		if nearestMike(spot.Position, mikes) < A.returnClear then
			p.backAt = now + 5
			return
		end
		place(p.members[1], spot.Position, spot)
	else
		local ri, pi = returnPoint(mikes)
		if not ri or not pi then
			p.backAt = now + 5
			return
		end
		lineUp(p, ri, pi)
	end
	p.busy = true
	for _, w in p.members do
		w.body.root.Anchored = false
		w.body.humanoid:MoveTo(w.body.root.Position) -- stand while fading in, never off to where they fled
		serverOwns(w)
	end
	task.spawn(function()
		fade(p, false)
		p.gone = false
		p.busy = false
	end)
end

-- A body that hasn't moved a stud in 3 s while it should walk (wedged on something its route didn't expect) hops
-- towards `ground` (the first kid: the point they head for; the others: their place in the line), but never more
-- than unstickHop studs: a skip past the snag, never a pop down the street (a route leg can be 90+ studs). Still
-- wedged 3 s later, it skips on.
local function unstick(w: Walker, ground: Vector3, facing: CFrame, now: number)
	local pos = w.body.root.Position
	if Nav.flat(pos - w.lastPos).Magnitude > 1 then
		w.lastPos = pos
		w.stillSince = now
	elseif now - w.stillSince > 3 then
		local feet = Vector3.new(pos.X, ground.Y, pos.Z)
		local way = Nav.flat(ground - feet)
		place(w, feet + (if way.Magnitude > A.unstickHop then way.Unit * A.unstickHop else way), facing)
	end
end

-- Kids walk their loop: the group moves on to the next point once the first kid is there; the rest keep their
-- places in the line behind, and one who fell out of it (a short skip past a snag) runs to catch up.
local function walkKids(p: Party, now: number)
	local pts = routes[p.route]
	local n = #pts
	local target = pts[p.point]
	local lead = p.members[1].body.root
	if Nav.flat(target - lead.Position).Magnitude < 3 then
		p.point = wrap(p.point + p.step, n)
		target = pts[p.point]
	end
	local dir = heading(pts[wrap(p.point - p.step, n)], target)
	local facing = CFrame.lookAt(Vector3.zero, dir)
	for i, w in p.members do
		local ground = if i == 1 then target else lead.Position + slot(i, dir) - slot(1, dir)
		local behind = i > 1 and Nav.flat(ground - w.body.root.Position).Magnitude > A.catchUp
		w.body.humanoid.WalkSpeed = if behind then A.runSpeed else A.walkSpeed
		w.body.humanoid:MoveTo(target + slot(i, dir))
		unstick(w, Vector3.new(ground.X, target.Y, ground.Z), facing, now)
	end
end

-- A host keeps to their porch: walks back if nudged off it, is put back if far off, and faces the street.
local function tendPorch(p: Party)
	local w = p.members[1]
	local b = w.body
	local spot = p.spot :: CFrame
	local off = Nav.flat(spot.Position - b.root.Position).Magnitude
	if off > 1.5 and off <= 15 then
		b.humanoid.WalkSpeed = A.walkSpeed
		b.humanoid:MoveTo(spot.Position)
	elseif off > 15 or b.root.CFrame.LookVector:Dot(spot.LookVector) < 0.9 then
		place(w, spot.Position, spot) -- far off (pushed, fell): put back; home again: turn back to the street
	end
end

local function tickParty(p: Party, now: number, mikes: { Mike })
	if p.busy then
		return
	end
	if p.gone then
		if now >= p.backAt then
			comeBack(p, mikes, now)
		end
		return
	end
	-- the nearest Big Mike one of them sees, by the townsfolk's own rule (ResidentService.spotsKiller): within
	-- fleeRange, stealthFleeRange while he is sneaky, and nothing solid between. Never a free radar through walls: a
	-- porch host doesn't vanish because he stalks the front room behind her, nor kids run ahead of him in a dark yard.
	local closest, from = math.huge, nil
	for _, w in p.members do
		local eye = w.body.head.Position
		for _, m in mikes do
			local d = (m.pos - eye).Magnitude
			if
				d < closest
				and d <= (if m.sneaky then A.stealthFleeRange else A.fleeRange)
				and Nav.clear(eye, m.pos + Vector3.new(0, 1.5, 0))
			then
				closest, from = d, m.pos
			end
		end
	end
	if from then
		runOff(p, from, now)
	elseif p.kind == "Host" then
		tendPorch(p)
	else
		walkKids(p, now)
	end
end

local function tick()
	local now = os.clock()
	local mikes: { Mike } = {}
	for _, m in ctx.Services.KillerService.Models() do
		local pos = (m.PrimaryPart :: BasePart).Position
		local sneaky = m:GetAttribute("Stalking") == true or not ctx.Services.MapService.IsLit(pos)
		table.insert(mikes, { pos = pos, sneaky = sneaky })
	end
	for _, p in parties do
		local ok, err = (pcall :: any)(tickParty, p, now, mikes)
		if not ok then
			warn(`[AmbientService] {p.kind}: {err}`)
		end
	end
end

-- Before every physics step (RunService.PreSimulation): the Humanoid has switched its root, head and torsos back to
-- CanCollide since the last one, so switch them off again before they can touch a hero or a townsperson in Default
-- (the Ambient group can't drop Default: a Humanoid finds its floor only through parts its group collides with, and
-- its floor ray is its own, so they still stand and walk). It also keeps CanQuery = false in force. About 13 bodies
-- x 4 parts, a write only when the Humanoid turned one on.
local function noCollide()
	for _, p in parties do
		for _, w in p.members do
			for _, part in w.held do
				if part.CanCollide then
					part.CanCollide = false
				end
			end
		end
	end
end

-- One ambient body: built (yields), dressed, made scenery (the Ambient group; no collisions, queries or touches)
-- and its fade and held lists taken. Unparented: the caller places it.
local function newWalker(desc: HumanoidDescription, name: string, dress: (Body) -> ()): Walker?
	local body = ctx.Services.ResidentService.NewBody(desc, name) :: Body?
	if not body then
		return nil
	end
	dress(body)
	local fades: { { inst: Instance, alpha: number } } = {}
	for _, d in body.model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = Build.AMBIENT_GROUP
			d.CanCollide = false -- the torsos come back on (the Humanoid): Build.PEOPLE_GROUP never collides with them
			d.CanQuery = false
			d.CanTouch = false
			if d.Transparency < 1 then
				table.insert(fades, { inst = d :: Instance, alpha = d.Transparency })
			end
		elseif d:IsA("Decal") then
			table.insert(fades, { inst = d :: Instance, alpha = d.Transparency })
		end
	end
	local held: { BasePart } = {}
	for _, partName in HELD do
		local part = body.model:FindFirstChild(partName)
		if part and part:IsA("BasePart") then
			table.insert(held, part)
		end
	end
	return { body = body, fades = fades, held = held, lastPos = Vector3.zero, stillSince = 0 }
end

local function kidDescription(c: Costume): HumanoidDescription
	local desc = Instance.new("HumanoidDescription")
	local skin = SKIN[look:NextInteger(1, #SKIN)]
	desc.HeadColor = c.head or skin
	desc.LeftArmColor = c.arms or skin
	desc.RightArmColor = c.arms or skin
	desc.TorsoColor = c.torso
	desc.LeftLegColor = c.legs
	desc.RightLegColor = c.legs
	desc.HeightScale = look:NextNumber(A.kidHeight[1], A.kidHeight[2])
	desc.WidthScale = 0.85
	desc.DepthScale = 0.85
	return desc
end

local function hostDescription(): HumanoidDescription
	local desc = Instance.new("HumanoidDescription")
	local skin = SKIN[look:NextInteger(1, #SKIN)]
	desc.HeadColor = skin
	desc.LeftArmColor = skin
	desc.RightArmColor = skin
	desc.TorsoColor = Color3.fromHSV(look:NextNumber(), look:NextNumber(0.3, 0.6), look:NextNumber(0.45, 0.8))
	local legs = Color3.fromHSV(look:NextNumber(0.55, 0.7), look:NextNumber(0.2, 0.5), look:NextNumber(0.2, 0.45))
	desc.LeftLegColor = legs
	desc.RightLegColor = legs
	desc.HeightScale = look:NextNumber(0.92, 1.04)
	return desc
end

-- Every ambient townsperson, once: plan the parties (all draws from `look`), build every body in a thread of its own
-- and wait for them all (one build's time, not one per body), then put them out and start the 2 Hz tick.
local function buildAll()
	local Residents = ctx.Services.ResidentService
	local parent = ctx.Services.MapService.NewRoundFolder("Ambient") -- only this service ever names it: it stays
	local pending = 0
	-- false once the wait below gives up: the parties are put out (and their member lists compacted) without the
	-- builds still in flight, so one that lands later is thrown away, never written over a kid already out
	local open = true
	local function spawnBody(p: Party, i: number, desc: HumanoidDescription, name: string, dress: (Body) -> ())
		pending += 1
		task.spawn(function()
			local ok, w = (pcall :: any)(newWalker, desc, name, dress)
			if ok and w and open then
				p.members[i] = w
			elseif ok and w then
				w.body.model:Destroy()
			elseif not ok then
				warn(`[AmbientService] could not build {name}: {w}`)
			end
			pending -= 1
		end)
	end

	local planned: { Party } = {}
	if #routes > 0 then
		for g = 1, A.groups do
			local p: Party = {
				kind = "Kids",
				members = {},
				route = wrap(g, #routes),
				point = 1,
				step = if look:NextNumber() < 0.5 then 1 else -1,
				spot = nil,
				gone = false,
				busy = false,
				backAt = 0,
			}
			local order = table.create(#COSTUMES, 0)
			for i = 1, #COSTUMES do
				order[i] = i
			end
			for i = #order, 2, -1 do -- every kid in a group wears a different costume
				local j = look:NextInteger(1, i)
				order[i], order[j] = order[j], order[i]
			end
			for i = 1, math.min(look:NextInteger(A.groupSize[1], A.groupSize[2]), #COSTUMES) do
				local c = COSTUMES[order[i]]
				spawnBody(p, i, kidDescription(c), "TrickOrTreater", function(b: Body)
					for _, piece in c.pieces do
						Residents.Wear(b, piece.piece, piece.color)
					end
					Residents.Wear(b, "candyBucket")
				end)
			end
			table.insert(planned, p)
		end
	end
	local spots = table.clone(porches)
	for i = #spots, 2, -1 do
		local j = look:NextInteger(1, i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	for h = 1, math.min(A.hosts, #spots) do
		local p: Party = {
			kind = "Host",
			members = {},
			route = 0,
			point = 0,
			step = 1,
			spot = spots[h],
			gone = false,
			busy = false,
			backAt = 0,
		}
		local hat = if look:NextNumber() < 0.5 then HOST_HATS[look:NextInteger(1, #HOST_HATS)] else nil
		local bowl = BOWLS[look:NextInteger(1, #BOWLS)]
		spawnBody(p, 1, hostDescription(), "PorchHost", function(b: Body)
			if hat then
				Residents.Wear(b, hat.piece, hat.color)
			end
			Residents.Wear(b, "candyBowl", bowl)
		end)
		table.insert(planned, p)
	end

	local deadline = os.clock() + 30
	while pending > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
	open = false

	for _, p in planned do
		-- keep the bodies that built, in order (a failed build leaves a gap)
		local members: { Walker } = {}
		for i = 1, #COSTUMES do -- the largest a party can be
			local w = p.members[i]
			if w then
				table.insert(members, w)
			end
		end
		p.members = members
		if #members == 0 then
			continue
		end
		for _, w in members do
			w.body.model.Parent = parent
		end
		if p.kind == "Host" then
			local spot = p.spot :: CFrame
			place(members[1], spot.Position, spot)
		else
			lineUp(p, p.route, look:NextInteger(1, #routes[p.route]))
		end
		for _, w in members do
			serverOwns(w)
			-- the walk cycle plays at 1x at their own pace: a kid's short legs patter, a host's stroll
			Nav.animate(w.body.humanoid, if p.kind == "Host" then 10 else A.walkSpeed)
		end
		table.insert(parties, p)
	end
end

-- Diagnostics (TestHooks can list them): every party's kind and size, whether it has run off, and where its first
-- member stands.
function AmbientService.Info(): { any }
	local out = {}
	for _, p in parties do
		local pos = p.members[1].body.root.Position
		table.insert(out, {
			kind = p.kind,
			size = #p.members,
			route = if p.kind == "Kids" then p.route else nil,
			gone = p.gone,
			pos = { math.floor(pos.X), math.floor(pos.Y), math.floor(pos.Z) },
		})
	end
	return out
end

function AmbientService.Init(c)
	ctx = c
	A = c.Config.ambient
	-- the map's own walking loops and porches (MapBuilder), when it has them; read as optional fields
	local layout: any = c.Services.MapService.Layout()
	local given: { { Vector3 } } = {}
	if type(layout.ambientRoutes) == "table" then
		for _, route in layout.ambientRoutes do
			if #route >= 2 then
				table.insert(given, route)
			end
		end
	end
	routes = if #given > 0 then given else fallbackRoutes()
	porches = if type(layout.porchSpots) == "table" and #layout.porchSpots > 0
		then layout.porchSpots
		else fallbackPorches()
end

function AmbientService.Start()
	local ok, err = (pcall :: any)(buildAll)
	if not ok then
		warn(`[AmbientService] build failed: {err}`)
	end
	RunService.PreSimulation:Connect(noCollide)
	while true do
		local tickOk, tickErr = (pcall :: any)(tick)
		if not tickOk then
			warn(`[AmbientService] tick failed: {tickErr}`)
		end
		task.wait(A.tickSeconds)
	end
end

return AmbientService
