--!strict
-- KillerService: the AI Big Mike (solo servers, or rounds where nobody volunteers to play him), plus the helpers
-- every Big Mike shares (stun routing, the list of killer models). One thread per AI killer, 10 ticks a second.
--
-- States:  Dormant -> Patrol <-> Investigate (heard a sprint / a phone call)
--                       |  ^         |
--                       v  |         v
--                      Chase ----> Search (lost sight: walks to the last seen spot, may check a wardrobe)
--                        Extract (saw a hero climb into a wardrobe: walks over and drags them out)
--
-- Prey = heroes in town (not hidden) and townsfolk. Sight: range + field of view (Rules.inView), then a raycast;
-- a lit flashlight is visible from further away. When nobody has been seen for a while he relocates, out of
-- sight, near a random hero. He is a giant (Config.killer.scale): pathing uses his real radius and height
-- (Config.ai.agentRadius / agentHeight) and the town is built so that agent fits through every doorway.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Lib = script.Parent.Parent:WaitForChild("Lib")
local World = script.Parent.Parent:WaitForChild("World")
local Nav = require(Lib:WaitForChild("Nav"))
local KillerRig = require(World:WaitForChild("KillerRig"))

local KillerService = {}
local ctx: any
local A: any -- Config.ai
local layout: any
local folder: Folder?
local active = false
local generation = 0 -- bumped by Clear(): a killer still being built when the night is cleared is thrown away
local enraged = false
local rng = Random.new()

type Prey = { key: any, root: BasePart, hero: Player?, resident: any?, flashlight: boolean }
type Extract = { player: Player, closet: any }

type Killer = {
	rig: KillerRig.Rig,
	agent: Nav.Agent,
	alive: boolean,
	state: string,
	target: any?, -- Prey.key
	seenAt: { [any]: number },
	lastSeenPos: Vector3?,
	lastAnySeen: number,
	lastStalk: number,
	goal: Vector3?,
	goalUntil: number,
	searchUntil: number?,
	extract: Extract?,
	pausedUntil: number,
	roarReadyAt: number, -- v4: his roar's cooldown (os.clock)
	-- diagnostics (TestHooks "state"): how often he relocated, and where he was wedged before an unstick teleport
	stalks: number,
	unsticks: number,
	stuckAt: { { number } },
}

local killers: { Killer } = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function preyList(): { Prey }
	local list: { Prey } = {}
	local Heroes = ctx.Services.HeroService
	for _, p in Heroes.ActiveHeroes() do
		local root = Heroes.Root(p)
		if root and not p:GetAttribute("Hidden") then
			table.insert(list, { key = p, root = root, hero = p, flashlight = p:GetAttribute("Flashlight") == true })
		end
	end
	for _, r in ctx.Services.ResidentService.Hunted() do
		table.insert(list, { key = r, root = r.root, resident = r, flashlight = false })
	end
	return list
end

-- Where his sickle measures prey: a hero's guarded body (HeroService.BodyPosition - hovering over or sinking under
-- the ground, or blinking away, dodges nothing; heroes are client-owned), a townsperson's root.
local function strikePos(prey: Prey): Vector3
	local hero = prey.hero
	return (if hero then ctx.Services.HeroService.BodyPosition(hero) else nil) or prey.root.Position
end

local function find(list: { Prey }, key: any): Prey?
	for _, p in list do
		if p.key == key then
			return p
		end
	end
	return nil
end

local function canSee(k: Killer, prey: Prey): boolean
	local eye = k.rig.head.Position
	local look = k.rig.root.CFrame.LookVector
	local target = prey.root.Position + Vector3.new(0, 1.5, 0)
	local d = target - eye
	local range = if prey.flashlight then A.flashlightSightRange else A.sightRange
	if not ctx.Rules.inView(d.X, d.Y, d.Z, look.X, look.Y, look.Z, range, A.closeAwareness, A.fovDot) then
		return false
	end
	return Nav.clear(eye, target) or Nav.clear(eye, prey.root.Position)
end

local function setState(k: Killer, state: string)
	k.state = state
	if state ~= "Chase" then
		k.target = nil
	end
	if state ~= "Search" and state ~= "Investigate" then
		k.searchUntil = nil
	end
end

local function investigate(k: Killer, pos: Vector3)
	setState(k, "Investigate")
	k.goal = pos
	k.searchUntil = nil
end

-- v4: Big Mike's roar lands (after its wind-up): heroes within killer.roarRange he has a line of sight to (from his
-- eyes) are staggered - roarSlow x their speed for roarSeconds (client Controls applies it, the movement guard enforces
-- it) - and their view shakes; townsfolk within roarFleeRange run. Returns how many heroes it staggered.
local function roarLands(eye: Vector3, origin: Vector3): number
	local K = ctx.Config.killer
	local Heroes = ctx.Services.HeroService
	local untilT = Workspace:GetServerTimeNow() + K.roarSeconds
	local n = 0
	for _, p in Heroes.ActiveHeroes() do
		local pos = Heroes.BodyPosition(p)
		if pos and not p:GetAttribute("Hidden") and (pos - origin).Magnitude <= K.roarRange and Nav.clear(eye, pos) then
			p:SetAttribute("StaggerUntil", untilT)
			ctx.Services.RemoteGate.Fire(p, ctx.Net.Roared, origin, K.roarSeconds)
			n += 1
		end
	end
	ctx.Services.ResidentService.Scatter(origin, K.roarFleeRange)
	return n
end

-- The roar starts: every client hears it from him (Config.sounds.roar), and it lands after killer.roarWindUp unless
-- he is stunned meanwhile, or gone.
local function roar(model: Model, root: BasePart, head: BasePart, canLand: () -> boolean)
	ctx.Services.RemoteGate.FireAll(ctx.Net.WorldSound, "roar", root)
	task.delay(ctx.Config.killer.roarWindUp, function()
		if model.Parent and model:GetAttribute("Stunned") ~= true and canLand() then
			roarLands(head.Position, root.Position)
		end
	end)
end

-- The AI roars (it stands still for the wind-up).
local function aiRoar(k: Killer)
	local K = ctx.Config.killer
	local now = os.clock()
	k.roarReadyAt = now + K.roarCooldown
	k.pausedUntil = math.max(k.pausedUntil, now + K.roarWindUp)
	Nav.stop(k.agent)
	roar(k.rig.model, k.rig.root, k.rig.head, function()
		return k.alive
	end)
end

-- A player Big Mike's roar (KillerPlayerService checks the cooldown and the wind-up's stand-still).
function KillerService.Roar(model: Model, root: BasePart, head: BasePart, canLand: () -> boolean)
	roar(model, root, head, canLand)
end

local function pickPatrol(k: Killer): Vector3
	local nodes = layout.patrol
	local heroes = ctx.Services.HeroService.ActiveHeroes()
	local here = k.rig.root.Position
	local best, bestScore = nodes[1], math.huge
	for _ = 1, 5 do
		local n = nodes[rng:NextInteger(1, #nodes)]
		local score = rng:NextNumber() * 40
		if flat(n - here).Magnitude < 12 then
			score += 200
		end
		if #heroes > 0 then
			local root = ctx.Services.HeroService.Root(heroes[rng:NextInteger(1, #heroes)])
			if root then
				score += flat(n - root.Position).Magnitude -- drift towards heroes
			end
		end
		if score < bestScore then
			best, bestScore = n, score
		end
	end
	return best
end

-- Relocate out of sight near a random hero. Returns true if he moved.
local function stalk(k: Killer): boolean
	k.lastStalk = os.clock()
	local Heroes = ctx.Services.HeroService
	local heroes = Heroes.ActiveHeroes()
	if #heroes == 0 then
		return false
	end
	local vroot = Heroes.Root(heroes[rng:NextInteger(1, #heroes)])
	if not vroot then
		return false
	end
	local candidates = {}
	for _, n in layout.patrol do
		local d = flat(n - vroot.Position).Magnitude
		if d >= A.stalkMinDist and d <= A.stalkMaxDist then
			local ok = true
			for _, p in heroes do
				local r = Heroes.Root(p)
				if
					r
					and (
						flat(n - r.Position).Magnitude < 35
						-- a hero would see a giant's head (~9 studs up) over a fence or a car
						or Nav.clear(r.Position + Vector3.new(0, 1.5, 0), n + Vector3.new(0, 9, 0))
					)
				then
					ok = false
					break
				end
			end
			if ok then
				table.insert(candidates, n)
			end
		end
	end
	if #candidates == 0 then
		return false
	end
	Nav.teleport(k.agent, k.rig.model, candidates[rng:NextInteger(1, #candidates)])
	k.stalks += 1
	investigate(k, vroot.Position)
	return true
end

-- Swing at prey. A hero is wounded (or caught on the second hit); townsfolk are caught.
local function attack(k: Killer, prey: Prey)
	k.agent.humanoid:MoveTo(prey.root.Position)
	KillerRig.swing(k.rig, A.windUp)
	-- the swing yields: the night may have ended (Clear), the prey been removed, or a stun landed mid-swing
	if not k.alive or not active or not prey.root.Parent or os.clock() < k.pausedUntil then
		return
	end
	local at = strikePos(prey)
	if flat(at - k.rig.root.Position).Magnitude > A.catchRange + 1.5 then
		return
	end
	if not Nav.reach(k.rig.root.Position, at) then
		return -- a wall or a closed window is in the way
	end
	local caught = false
	if prey.hero then
		local p = prey.hero
		if p:GetAttribute("Role") ~= "Hero" or p:GetAttribute("Hidden") then
			return
		end
		ctx.Services.HeroService.Hit(p, k.rig.model, false)
		caught = p:GetAttribute("Role") ~= "Hero"
	elseif prey.resident then
		caught = ctx.Services.ResidentService.Catch(prey.resident, k.rig.model)
	end
	if caught then
		k.pausedUntil = math.max(k.pausedUntil, os.clock() + A.pauseAfterCatch)
		setState(k, "Patrol")
		k.goal = nil
		Nav.stop(k.agent)
	else
		k.pausedUntil = math.max(k.pausedUntil, os.clock() + A.pauseAfterHit) -- never cut a stun short
	end
end

local function nearestNode(pos: Vector3): Vector3?
	local best, bestD = nil, math.huge
	for _, n in layout.patrol do
		local d = (n - pos).Magnitude
		if d < bestD then
			best, bestD = n, d
		end
	end
	return best
end

local function tick(k: Killer)
	local now = os.clock()
	if not active or now < k.pausedUntil then
		Nav.stop(k.agent)
		return
	end
	local Heroes = ctx.Services.HeroService
	local Hide = ctx.Services.HideService
	local prey = preyList()
	local myPos = k.rig.root.Position

	-- 1) perception
	local best: Prey? = nil
	local bestD = math.huge
	for _, p in prey do
		if canSee(k, p) then
			k.seenAt[p.key] = now
			local d = (p.root.Position - myPos).Magnitude
			if d < bestD then
				best, bestD = p, d
			end
		end
	end
	if best then
		-- v4: after a long quiet spell he roars as the chase begins (Config.killer.aiRoarQuiet, roarCooldown)
		local K = ctx.Config.killer
		if
			k.state ~= "Chase"
			and k.state ~= "Extract"
			and now - k.lastAnySeen >= K.aiRoarQuiet
			and now >= k.roarReadyAt
		then
			k.lastAnySeen = now
			k.lastSeenPos = best.root.Position
			k.state = "Chase"
			k.target = best.key
			aiRoar(k)
			return
		end
		k.lastAnySeen = now
		k.lastSeenPos = best.root.Position
		if k.state ~= "Extract" then
			k.state = "Chase"
			k.target = best.key
		end
	elseif k.state ~= "Chase" and k.state ~= "Extract" then
		for _, p in Heroes.ActiveHeroes() do
			local root = Heroes.Root(p)
			if
				root
				and not p:GetAttribute("Hidden")
				and Heroes.IsSprinting(p)
				and (root.Position - myPos).Magnitude <= A.hearRange
			then
				investigate(k, root.Position)
				break
			end
		end
	end

	-- 2) act
	if k.state == "Chase" then
		local t = k.target and find(prey, k.target)
		local hiddenHero = k.target and typeof(k.target) == "Instance" and (k.target :: Player):GetAttribute("Hidden")
		if hiddenHero then
			-- they ducked into a wardrobe out of his sight (OnHidden handles the in-sight case)
			setState(k, "Search")
			k.goal = k.lastSeenPos
		elseif not t then
			setState(k, "Patrol")
			k.goal = nil
		else
			local seenAgo = now - (k.seenAt[t.key] or 0)
			if seenAgo > A.loseSightSeconds then
				setState(k, "Search")
				k.goal = k.lastSeenPos
			else
				local at = strikePos(t)
				local d = flat(at - myPos).Magnitude
				-- his root rides ~3 studs higher than a hero's, so the height check allows for the giant
				if d <= A.catchRange and math.abs(at.Y - myPos.Y) < 7 and seenAgo < 0.5 then
					attack(k, t)
				else
					-- he keeps "tracking" for a moment after losing sight, then heads for the last seen spot
					local goal = if seenAgo < 1.2 then t.root.Position else (k.lastSeenPos or t.root.Position)
					Nav.moveTo(k.agent, goal, A.chaseSpeed + (if enraged then A.enragedBonus else 0))
				end
			end
		end
	elseif k.state == "Extract" then
		local e = k.extract
		if not e or Hide.ClosetOf(e.player) ~= e.closet then
			k.extract = nil
			setState(k, "Search")
			k.goal = myPos
		elseif Nav.arrived(k.agent, e.closet.front, A.arriveRadius + 0.5) then
			Nav.stop(k.agent)
			KillerRig.swing(k.rig, A.windUp)
			if not k.alive or not active or os.clock() < k.pausedUntil then
				return -- the night ended, or a stun landed, during the swing
			end
			if Hide.ClosetOf(e.player) == e.closet then
				Hide.ForceOut(e.player)
				Heroes.Catch(e.player, k.rig.model)
			end
			k.extract = nil
			setState(k, "Patrol")
			k.goal = nil
			k.pausedUntil = math.max(k.pausedUntil, os.clock() + A.pauseAfterCatch)
		else
			Nav.moveTo(k.agent, e.closet.front, A.chaseSpeed)
		end
	elseif k.state == "Search" or k.state == "Investigate" then
		local goal = k.goal
		if not goal then
			setState(k, "Patrol")
		elseif Nav.arrived(k.agent, goal, A.arriveRadius) or k.agent.fails >= 3 then
			k.agent.fails = 0
			Nav.stop(k.agent)
			if not k.searchUntil then
				k.searchUntil = now + A.searchSeconds
				for _, o in Hide.OccupiedNear(goal, 18) do
					if rng:NextNumber() < A.closetCheckChance then
						k.extract = { player = o.player, closet = o.closet }
						setState(k, "Extract")
						break
					end
				end
			elseif now > (k.searchUntil :: number) then
				setState(k, "Patrol")
				k.goal = nil
			end
		else
			Nav.moveTo(k.agent, goal, A.investigateSpeed)
		end
	else -- Patrol
		if now - k.lastAnySeen > A.stalkAfterSeconds and now - k.lastStalk > A.stalkCooldown and stalk(k) then
			return
		end
		local goal = k.goal
		if not goal or Nav.arrived(k.agent, goal, A.arriveRadius) or now > k.goalUntil or k.agent.fails >= 3 then
			k.agent.fails = 0
			goal = pickPatrol(k)
			k.goal = goal
			k.goalUntil = now + 25
		end
		Nav.moveTo(k.agent, goal :: Vector3, A.patrolSpeed)
	end
	if Nav.stuck(k.agent) then
		local here = k.rig.root.Position
		k.unsticks += 1
		if #k.stuckAt < 10 then
			table.insert(k.stuckAt, { math.floor(here.X), math.floor(here.Y), math.floor(here.Z) })
		end
		local n = nearestNode(here)
		if n then
			Nav.teleport(k.agent, k.rig.model, n)
		end
		k.goal = nil
	end
end

local function publish(k: Killer)
	local m = k.rig.model
	m:SetAttribute("State", if active then k.state else "Dormant")
	local t = k.target
	m:SetAttribute("TargetUserId", if t and typeof(t) == "Instance" then (t :: Player).UserId else 0)
end

local function run(k: Killer)
	while k.alive and k.rig.model.Parent do
		local ok, err = (pcall :: any)(tick, k)
		if not ok then
			warn(`[KillerService] tick failed: {err}`)
		end
		publish(k)
		task.wait(0.1)
	end
end

local function spawnOne(index: number, ground: Vector3, facing: CFrame, skinName: string?): Killer?
	local skin = if skinName and KillerRig.hasSkin(skinName)
		then skinName
		else ctx.Config.killer.skins[(index - 1) % #ctx.Config.killer.skins + 1]
	if not folder then
		folder = ctx.Services.MapService.NewRoundFolder("Killers")
	end
	local gen = generation
	local parent = folder :: Folder
	local rig = KillerRig.build(skin, ctx.Config.killer.scale, parent) -- yields (CreateHumanoidModelFromDescriptionAsync)
	if gen ~= generation or folder ~= parent then
		rig.model:Destroy() -- the night was cleared while he was being built: never leave a ghost killer behind
		return nil
	end
	rig.humanoid.WalkSpeed = 0
	local now = os.clock()
	local k: Killer = {
		rig = rig,
		-- the giant's real size; indoors costs more, so a long leg goes round a house, not through it
		agent = Nav.new(rig.humanoid, rig.root, A.agentRadius, A.agentHeight, 0.8, { Indoor = A.indoorCost }),
		alive = true,
		state = "Dormant",
		target = nil,
		seenAt = {},
		lastSeenPos = nil,
		lastAnySeen = now,
		lastStalk = now,
		goal = nil,
		goalUntil = 0,
		searchUntil = nil,
		extract = nil,
		pausedUntil = 0,
		roarReadyAt = 0,
		stalks = 0,
		unsticks = 0,
		stuckAt = {},
	}
	Nav.teleport(k.agent, rig.model, ground)
	rig.model:PivotTo(CFrame.new(rig.root.Position) * facing.Rotation)
	pcall(function()
		rig.root:SetNetworkOwner(nil)
	end)
	-- long giant strides: the walk cycle plays at 1x only at ~7x his hip height per second, so he lumbers
	Nav.animate(rig.humanoid, 7 * Nav.hipHeight(rig.humanoid, rig.root))
	table.insert(killers, k)
	publish(k)
	task.spawn(run, k)
	return k
end

-- AI killers for a round (they wait, dormant, until Activate).
function KillerService.SpawnForRound(count: number)
	KillerService.Clear()
	for i = 1, count do
		local spawn = layout.killerSpawns[(i - 1) % #layout.killerSpawns + 1]
		spawnOne(i, Vector3.new(spawn.Position.X, 0.1, spawn.Position.Z), spawn)
	end
end

-- An AI Big Mike takes over (the player Big Mike left or died), wearing that player's mask. During the head start
-- (dormant) he waits like a round-start AI until Activate; mid-hunt he starts patrolling at once.
function KillerService.SpawnReplacement(ground: Vector3, facing: CFrame, skinName: string?, dormant: boolean?)
	local k = spawnOne(#killers + 1, ground, facing, skinName)
	if not k then
		return -- cleared mid-build
	end
	if not dormant then
		active = true
		setState(k, "Patrol")
	end
end

function KillerService.Activate()
	active = true
	local now = os.clock()
	for _, k in killers do
		setState(k, "Patrol")
		k.lastAnySeen = now
		k.lastStalk = now
	end
end

function KillerService.Clear()
	generation += 1
	active = false
	enraged = false
	for _, k in killers do
		k.alive = false
		k.rig.model:Destroy()
		Nav.release(k.agent)
	end
	table.clear(killers)
	if folder then
		folder:Destroy()
		folder = nil
	end
end

function KillerService.SetEnraged(on: boolean)
	enraged = on
end

-- Every Big Mike in the world (AI rigs and a player's character).
function KillerService.Models(): { Model }
	local out = {}
	for _, m in CollectionService:GetTagged(ctx.Net.KILLER_TAG) do
		if m:IsA("Model") and m.Parent and m.PrimaryPart then
			table.insert(out, m)
		end
	end
	return out
end

-- A hero landed a hit: stun whichever Big Mike this is.
function KillerService.Stun(model: Model, seconds: number)
	local player = Players:GetPlayerFromCharacter(model)
	if player then
		ctx.Services.KillerPlayerService.Stun(player, seconds)
		return
	end
	for _, k in killers do
		if k.rig.model == model then
			k.pausedUntil = os.clock() + seconds
			model:SetAttribute("Stunned", true)
			task.delay(seconds, function()
				-- a later, longer stun (Dr. Ashby holding him for the Sedate) keeps him down past this one
				if model.Parent and os.clock() >= k.pausedUntil - 0.05 then
					model:SetAttribute("Stunned", false)
				end
			end)
			Nav.stop(k.agent)
		end
	end
end

-- A loud noise at pos: every AI killer within radius that isn't busy comes to look.
function KillerService.Noise(pos: Vector3, radius: number)
	for _, k in killers do
		if k.state ~= "Chase" and k.state ~= "Extract" and (k.rig.root.Position - pos).Magnitude <= radius then
			investigate(k, pos)
		end
	end
end

-- A hero just hid. Any AI killer who saw them in the last moment knows exactly which wardrobe.
function KillerService.OnHidden(player: Player, closet: any)
	local now = os.clock()
	for _, k in killers do
		local seen = k.seenAt[player]
		if seen and now - seen <= A.sawEnterWindow and k.state ~= "Extract" then
			k.extract = { player = player, closet = closet }
			setState(k, "Extract")
		end
	end
end

-- Test helpers (TestHooks only).
function KillerService.ForceRoar(): number -- every active AI Big Mike roars now (cooldown ignored)
	local n = 0
	for _, k in killers do
		if k.alive and k.state ~= "Dormant" then
			aiRoar(k)
			n += 1
		end
	end
	return n
end

function KillerService.SetActive(on: boolean)
	active = on
end

function KillerService.Info(): { any }
	local out = {}
	for _, k in killers do
		local p = k.rig.root.Position
		local t = k.target
		table.insert(out, {
			skin = k.rig.model:GetAttribute("Skin"),
			rig = k.rig.rigType,
			state = k.state,
			target = if t and typeof(t) == "Instance" then (t :: Player).Name elseif t then "resident" else nil,
			pos = { math.floor(p.X), math.floor(p.Y), math.floor(p.Z) },
			moving = k.agent.moving,
			stalks = k.stalks,
			unsticks = k.unsticks,
			stuckAt = k.stuckAt,
		})
	end
	return out
end

function KillerService.TeleportFirst(pos: Vector3)
	local k = killers[1]
	if k then
		Nav.teleport(k.agent, k.rig.model, pos)
	end
end

function KillerService.Init(c)
	ctx = c
	A = c.Config.ai
	layout = ctx.Services.MapService.Layout() -- MapService initialises first
end

return KillerService
