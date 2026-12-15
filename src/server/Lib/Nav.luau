--!strict
-- Nav: walks a Humanoid NPC (AI Big Mike, townsfolk) towards a goal. Straight MoveTo when the way is clear,
-- PathfindingService waypoints otherwise; re-paths when the goal moves; notices being stuck.
-- Also the shared line-of-sight raycast (characters and round NPCs never block it) and NPC animations.
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Nav = {}

export type Agent = {
	humanoid: Humanoid,
	root: BasePart,
	path: Path,
	waypoints: { PathWaypoint },
	wp: number,
	pathGoal: Vector3?,
	pathAt: number,
	repathEvery: number,
	fails: number,
	moving: boolean,
	stuckPos: Vector3,
	stuckAt: number,
	stuckCount: number,
}

local sight = RaycastParams.new()
sight.FilterType = Enum.RaycastFilterType.Exclude
sight.IgnoreWater = true
local always: { Instance } = {}
local filterAt = -1

-- Instances that never block sight (e.g. Workspace.Round with every NPC and pickup in it).
function Nav.excludeAlways(list: { Instance })
	always = list
	filterAt = -1
end

local function refresh()
	local now = os.clock()
	if now - filterAt < 0.2 then
		return
	end
	filterAt = now
	local list = table.clone(always)
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	sight.FilterDescendantsInstances = list
end

-- True when nothing solid lies between the two points.
function Nav.clear(from: Vector3, to: Vector3): boolean
	refresh()
	return Workspace:Raycast(from, to - from, sight) == nil
end

function Nav.flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- costs = PathfindingModifier label -> cost per stud (e.g. the giant's { Indoor = Config.ai.indoorCost }); nil = none.
function Nav.new(
	humanoid: Humanoid,
	root: BasePart,
	radius: number,
	height: number,
	repathEvery: number,
	costs: { [string]: number }?
): Agent
	local now = os.clock()
	local a: Agent = {
		humanoid = humanoid,
		root = root,
		path = PathfindingService:CreatePath({
			AgentRadius = radius,
			AgentHeight = height,
			AgentCanJump = false,
			WaypointSpacing = 5,
			Costs = costs,
		}),
		waypoints = {},
		wp = 1,
		pathGoal = nil,
		pathAt = 0,
		repathEvery = repathEvery,
		fails = 0,
		moving = false,
		stuckPos = root.Position,
		stuckAt = now,
		stuckCount = 0,
	}
	a.path.Blocked:Connect(function(index: number)
		if index >= a.wp then
			a.pathGoal = nil
		end
	end)
	return a
end

-- Floor to the bottom of the root part when standing. R15 rigs carry it in HipHeight; an R6 rig (HipHeight 0)
-- stands on legs as long as its torso, which is the root's height (also after Model:ScaleTo).
function Nav.hipHeight(humanoid: Humanoid, root: BasePart): number
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		return root.Size.Y
	end
	return humanoid.HipHeight
end

-- Can the agent walk straight there? Four rays must be clear: two low ones down the middle (1 and 3.2 studs above
-- the feet, so couches, fences, hay bales and table tops count even under a giant's hips) and two at hip height
-- at the body's edges.
local function directOk(a: Agent, goal: Vector3): boolean
	local from = a.root.Position
	local diff = Nav.flat(goal - from)
	if diff.Magnitude > 34 then
		return false
	end
	if diff.Magnitude < 0.5 then
		return true
	end
	local side = diff.Unit:Cross(Vector3.yAxis) * (a.root.Size.X * 0.85)
	local to = Vector3.new(goal.X, from.Y, goal.Z)
	local feet = -(Nav.hipHeight(a.humanoid, a.root) + a.root.Size.Y / 2)
	local shin = Vector3.new(0, feet + 1, 0)
	local knee = Vector3.new(0, math.min(feet + 3.2, 0), 0)
	return Nav.clear(from + shin, to + shin)
		and Nav.clear(from + knee, to + knee)
		and Nav.clear(from + side, to + side)
		and Nav.clear(from - side, to - side)
end

local function computePath(a: Agent, goal: Vector3): boolean
	local ok = pcall(function()
		a.path:ComputeAsync(a.root.Position, goal)
	end)
	a.pathAt = os.clock()
	a.pathGoal = goal
	if ok and a.path.Status == Enum.PathStatus.Success then
		a.waypoints = a.path:GetWaypoints()
		a.wp = 2
		a.fails = 0
		return true
	end
	a.waypoints = {}
	a.wp = 1
	a.fails += 1
	return false
end

-- Walk towards goal at speed. Returns false when no path could be found (a.fails counts them).
function Nav.moveTo(a: Agent, goal: Vector3, speed: number): boolean
	local hum = a.humanoid
	hum.WalkSpeed = speed
	a.moving = true
	if directOk(a, goal) then
		a.waypoints = {}
		a.pathGoal = nil
		a.fails = 0
		hum:MoveTo(goal)
		return true
	end
	local pg = a.pathGoal
	local repath = pg == nil
		or Nav.flat(goal - pg).Magnitude > 6
		or os.clock() - a.pathAt > a.repathEvery
		or a.wp > #a.waypoints
	if repath and not computePath(a, goal) then
		hum:MoveTo(goal)
		return false
	end
	local pos = a.root.Position
	local wpt = a.waypoints[a.wp]
	while wpt and Nav.flat(wpt.Position - pos).Magnitude < 3 do
		a.wp += 1
		wpt = a.waypoints[a.wp]
	end
	if wpt then
		if wpt.Action == Enum.PathWaypointAction.Jump then
			hum.Jump = true
		end
		hum:MoveTo(wpt.Position)
	end
	return true
end

-- Done with an agent (its NPC is gone): the Path is never parented and its Blocked handler closes over the agent,
-- so only Destroy frees it.
function Nav.release(a: Agent)
	a.moving = false
	a.waypoints = {}
	a.path:Destroy()
end

local reachParams = RaycastParams.new()
reachParams.FilterType = Enum.RaycastFilterType.Exclude
reachParams.IgnoreWater = true
local furniture: { Instance } = {} -- MapService.Furniture(): never stops a blow (Nav.reach)

function Nav.setFurniture(list: { Instance })
	furniture = list
end

-- Is a prompt target really within reach, not through a wall? A level ray at a low height (under every window sill,
-- since glass is CanQuery = false) from the actor to the target. Characters and the round folder never block it,
-- and neither does anything in `ignore` (furniture the target sits on, the target's own model).
function Nav.reachable(from: Vector3, to: Vector3, ignore: { Instance }): boolean
	refresh()
	local list = table.clone(always)
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	for _, inst in ignore do
		table.insert(list, inst)
	end
	reachParams.FilterDescendantsInstances = list
	local y = math.min(from.Y, to.Y + 1)
	local a = Vector3.new(from.X, y, from.Z)
	local b = Vector3.new(to.X, y, to.Z)
	return Workspace:Raycast(a, b - a, reachParams) == nil
end

-- Can a blow (slash, swing, stun) land from one body to another? The ray runs level at the LOWER of the two root
-- heights (a hero's ~3, under every window sill at 4.5; the giant's root is ~6.4): window glass is CanQuery = false,
-- so any ray above the sill would pass straight through a closed window. Walls stop it; furniture doesn't (a ray at a
-- townsperson's root height clips tables and couch backs, and the giant swings over them).
function Nav.reach(fromRoot: Vector3, toRoot: Vector3): boolean
	local y = math.min(fromRoot.Y, toRoot.Y)
	return Nav.reachable(Vector3.new(fromRoot.X, y, fromRoot.Z), Vector3.new(toRoot.X, y - 1, toRoot.Z), furniture)
end

function Nav.stop(a: Agent)
	a.moving = false
	a.humanoid:MoveTo(a.root.Position)
end

function Nav.arrived(a: Agent, goal: Vector3, r: number): boolean
	return Nav.flat(goal - a.root.Position).Magnitude <= r
end

-- Height of the root above the ground when standing (any Humanoid rig; no Agent needed).
function Nav.standOffset(humanoid: Humanoid, root: BasePart): number
	return Nav.hipHeight(humanoid, root) + root.Size.Y / 2 + 0.3
end

function Nav.standHeight(a: Agent): number
	return Nav.standOffset(a.humanoid, a.root)
end

-- Place the agent standing on a ground point (keeps its facing).
function Nav.teleport(a: Agent, model: Model, ground: Vector3)
	model:PivotTo(CFrame.new(ground + Vector3.new(0, Nav.standHeight(a), 0)) * a.root.CFrame.Rotation)
	a.waypoints = {}
	a.pathGoal = nil
end

-- Call every tick. Returns true when the agent has been wedged for ~6 s (the caller should relocate it).
function Nav.stuck(a: Agent): boolean
	local now = os.clock()
	if now - a.stuckAt < 2 then
		return false
	end
	local pos = a.root.Position
	local wedged = false
	if a.moving and Nav.flat(pos - a.stuckPos).Magnitude < 1 then
		a.stuckCount += 1
		a.humanoid.Jump = true
		a.pathGoal = nil -- force a fresh path
		if a.stuckCount >= 3 then
			wedged = true
			a.stuckCount = 0
		end
	else
		a.stuckCount = 0
	end
	a.stuckPos = pos
	a.stuckAt = now
	return wedged
end

local ANIMS = {
	R15 = { idle = "rbxassetid://507766388", walk = "rbxassetid://507777826" },
	R6 = { idle = "rbxassetid://180435571", walk = "rbxassetid://180426354" },
}

-- Walk/idle animations for an NPC, driven by Humanoid.Running (played on the server; NPC animations replicate).
-- walkBase = the speed at which the walk cycle plays at 1x: a bigger body takes longer strides, so a giant passes a
-- larger walkBase and reads as heavy and slow (the animation may drop to 0.3x).
function Nav.animate(humanoid: Humanoid, walkBase: number)
	local ids = if humanoid.RigType == Enum.HumanoidRigType.R15 then ANIMS.R15 else ANIMS.R6
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local function load(id: string): AnimationTrack?
		local anim = Instance.new("Animation")
		anim.AnimationId = id
		local ok, track = pcall(function()
			return (animator :: Animator):LoadAnimation(anim)
		end)
		return if ok then track else nil
	end
	local idle, walk = load(ids.idle), load(ids.walk)
	if idle then
		idle.Looped = true
		idle:Play()
	end
	humanoid.Running:Connect(function(speed: number)
		if not walk then
			return
		end
		if speed > 0.6 then
			if not walk.IsPlaying then
				walk:Play(0.2)
			end
			walk:AdjustSpeed(math.clamp(speed / walkBase, 0.3, 1.8))
		elseif walk.IsPlaying then
			walk:Stop(0.25)
		end
	end)
end

return Nav
