--!strict
-- NavAudit: can the giant Big Mike get everywhere he needs to? (Studio checks, through TestHooks "navAudit".)
--
--   run(ctx)                    pathfinding audit with Big Mike's real agent (Config.ai.agentRadius/agentHeight)
--                               from his spawn to every patrol node, wardrobe front, phone, item and townsperson
--                               spot, hero spawn, the rescue zone and the gate front. A spot on furniture (a phone
--                               on a side table) passes if he can stand within `reach` of it. Yields between path
--                               computes so Studio never freezes.
--                               -> { checked, unreachable = { {label, pos} }, near = { {label, dist} }, agent, ms }
--   run(ctx, { walk = true })   starts a physical walk test in the background: a test giant (the real rig, scale
--                               and agent; no BigMike tag, so nobody reacts to it) walks Layout.tour - every room,
--                               wardrobe and shed - and records stalls (no progress for 2.5 s) and legs it could not
--                               finish. opts.from / opts.to pick a slice of the tour, opts.speed the walk speed.
--   run(ctx, { walkStatus = true })  the walk test's report so far (and whether it is still running).
--   run(ctx, { walkStop = true })    stop it and remove the test giant.
local PathfindingService = game:GetService("PathfindingService")
local Workspace = game:GetService("Workspace")

local Lib = script.Parent
local Nav = require(Lib:WaitForChild("Nav"))
local KillerRig = require(Lib.Parent:WaitForChild("World"):WaitForChild("KillerRig"))

local NavAudit = {}

type Target = { label: string, pos: Vector3, reach: number }
type Stall = { label: string, pos: { number }, kind: string }
type WalkState = {
	running: boolean,
	done: number,
	total: number,
	stalls: { Stall },
	failed: { Stall },
	current: string,
	startedAt: number,
	endedAt: number?,
	stop: boolean,
}

local walk: WalkState? = nil

local function round3(v: Vector3): { number }
	return { math.floor(v.X * 10 + 0.5) / 10, math.floor(v.Y * 10 + 0.5) / 10, math.floor(v.Z * 10 + 0.5) / 10 }
end

-- The floor under a point (the first solid surface below it), or y = 0.1.
local function ground(pos: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local round = Workspace:FindFirstChild("Round")
	params.FilterDescendantsInstances = if round then { round } else {}
	local hit = Workspace:Raycast(pos + Vector3.new(0, 2, 0), Vector3.new(0, -40, 0), params)
	return if hit then hit.Position else Vector3.new(pos.X, 0.1, pos.Z)
end

local function targets(layout: any): { Target }
	local list: { Target } = {}
	local function add(label: string, pos: Vector3, reach: number?)
		table.insert(list, { label = label, pos = pos, reach = reach or 4 })
	end
	for i, p in layout.patrol do
		add(`patrol #{i}`, p)
	end
	for i, c in layout.closets do
		add(`wardrobe #{i} front`, c.front)
	end
	-- phones and kitchen-table items sit on furniture: he only has to get within slashing distance
	for _, s in layout.phoneSpots do
		add(`phone (house {s.house})`, s.cf.Position, 7)
	end
	for i, s in layout.itemSpots do
		add(`item #{i} (house {s.house})`, s.cf.Position, 7)
	end
	for i, s in layout.residentSpots do
		add(`townsperson #{i} (house {s.house})`, s.cf.Position, 4)
	end
	for i, cf in layout.heroSpawns do
		add(`hero spawn #{i}`, Vector3.new(cf.Position.X, 0.1, cf.Position.Z), 4)
	end
	-- the rescue zone: any reachable point in it (the ambulance fills its middle)
	local rz = layout.rescue.cf.Position
	add("rescue zone", Vector3.new(rz.X, 0.1, rz.Z - 8), 6)
	add("gate front", layout.gateFront, 4)
	return list
end

-- Path from start to the target (or to a point within reach of it, for spots on furniture).
-- Returns nil when unreachable, else the distance from the target to where he ends up.
local function reachable(path: Path, start: Vector3, t: Target): number?
	local goals = { ground(t.pos) }
	if t.reach > 4 then
		local r = t.reach - 1
		for i = 0, 7 do
			local a = i / 8 * math.pi * 2
			table.insert(goals, ground(t.pos + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)))
		end
	end
	for _, goal in goals do
		local ok = pcall(function()
			path:ComputeAsync(start, goal)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			local wps = path:GetWaypoints()
			local last = wps[#wps]
			local d = if last then Nav.flat(last.Position - t.pos).Magnitude else math.huge
			if d <= t.reach then
				return d
			end
		end
		task.wait()
	end
	return nil
end

local function audit(ctx: any): any
	local A = ctx.Config.ai
	local layout = ctx.Services.MapService.Layout()
	local t0 = os.clock()
	local path = PathfindingService:CreatePath({
		AgentRadius = A.agentRadius,
		AgentHeight = A.agentHeight,
		AgentCanJump = false,
		WaypointSpacing = 5,
	})
	local start = ground(layout.killerSpawns[1].Position)
	local unreachable = {}
	local near = {}
	local list = targets(layout)
	for _, t in list do
		local d = reachable(path, start, t)
		if not d then
			table.insert(unreachable, { label = t.label, pos = round3(t.pos) })
		elseif d > 2 then
			table.insert(near, { label = t.label, dist = math.floor(d * 10 + 0.5) / 10 })
		end
		task.wait()
	end
	path:Destroy()
	return {
		checked = #list,
		unreachable = unreachable,
		near = near,
		agent = { radius = A.agentRadius, height = A.agentHeight, scale = ctx.Config.killer.scale },
		from = round3(start),
		ms = math.floor((os.clock() - t0) * 1000),
	}
end

local walker: Model? = nil

local function stopWalker()
	if walker then
		walker:Destroy()
		walker = nil
	end
end

-- Drive a test giant along the tour; a leg fails after a generous timeout (he is then placed at the stop).
local function walkTour(ctx: any, opts: any)
	local layout = ctx.Services.MapService.Layout()
	local A = ctx.Config.ai
	local tour = layout.tour
	local from = math.clamp(tonumber(opts.from) or 1, 1, #tour)
	local to = math.clamp(tonumber(opts.to) or #tour, from, #tour)
	local speed = tonumber(opts.speed) or A.chaseSpeed
	local state: WalkState = {
		running = true,
		done = 0,
		total = to - from + 1,
		stalls = {},
		failed = {},
		current = "",
		startedAt = os.clock(),
		endedAt = nil,
		stop = false,
	}
	walk = state
	stopWalker()
	local skin = ctx.Config.killer.skins[1]
	local rig = KillerRig.build(skin, ctx.Config.killer.scale, ctx.Services.MapService.NewRoundFolder("NavAudit"))
	rig.model:RemoveTag(ctx.Net.KILLER_TAG) -- a test dummy: townsfolk, heroes and the map ignore it
	rig.model.Name = "NavAuditGiant"
	walker = rig.model
	pcall(function()
		rig.root:SetNetworkOwner(nil)
	end)
	local agent = Nav.new(rig.humanoid, rig.root, A.agentRadius, A.agentHeight, 0.8, { Indoor = A.indoorCost })
	Nav.animate(rig.humanoid, 7 * Nav.hipHeight(rig.humanoid, rig.root))
	local spawn = layout.killerSpawns[1].Position
	Nav.teleport(agent, rig.model, Vector3.new(spawn.X, 0.1, spawn.Z))
	task.wait(0.5)
	for i = from, to do
		if state.stop or not rig.model.Parent then
			break
		end
		local stop = tour[i]
		state.current = stop.label
		local goal = stop.pos
		local dist = Nav.flat(goal - rig.root.Position).Magnitude
		local deadline = os.clock() + dist / speed * 2.5 + 8
		local lastPos, lastMove = rig.root.Position, os.clock()
		local stalled = false
		local arrived = false
		while os.clock() < deadline and not state.stop do
			if Nav.arrived(agent, goal, 3.5) then
				arrived = true
				break
			end
			Nav.moveTo(agent, goal, speed)
			task.wait(0.1)
			local p = rig.root.Position
			if Nav.flat(p - lastPos).Magnitude > 1 then
				lastPos, lastMove = p, os.clock()
			elseif os.clock() - lastMove > 2.5 and not stalled then
				stalled = true
				table.insert(state.stalls, { label = stop.label, pos = round3(p), kind = "stall" })
			end
		end
		Nav.stop(agent)
		if not arrived and not state.stop then
			table.insert(state.failed, { label = stop.label, pos = round3(rig.root.Position), kind = "timeout" })
			Nav.teleport(agent, rig.model, Vector3.new(goal.X, goal.Y, goal.Z))
			task.wait(0.3)
		end
		state.done += 1
	end
	state.running = false
	state.endedAt = os.clock()
	stopWalker()
	Nav.release(agent)
end

local function report(): any
	local w = walk
	if not w then
		return { walk = "not started" }
	end
	return {
		running = w.running,
		done = w.done,
		total = w.total,
		current = w.current,
		stalls = w.stalls,
		failed = w.failed,
		seconds = math.floor(((w.endedAt or os.clock()) - w.startedAt) * 10 + 0.5) / 10,
	}
end

function NavAudit.run(ctx: any, opts: any?): any
	local o = if type(opts) == "table" then opts else {}
	if o.walkStatus then
		return report()
	end
	if o.walkStop then
		local w = walk
		if w then
			w.stop = true
		end
		stopWalker()
		return report()
	end
	if o.walk then
		local w = walk
		if w and w.running then
			return { error = "a walk test is already running", status = report() }
		end
		task.spawn(function()
			local ok, err = (pcall :: any)(walkTour, ctx, o)
			if not ok then
				warn(`[NavAudit] walk test failed: {err}`)
				local cur = walk
				if cur then
					cur.running = false
					table.insert(cur.failed, { label = "error: " .. tostring(err), pos = { 0, 0, 0 }, kind = "error" })
				end
				stopWalker()
			end
		end)
		return { started = true, stops = #ctx.Services.MapService.Layout().tour }
	end
	return audit(ctx)
end

return NavAudit
