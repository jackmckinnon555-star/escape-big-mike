--!strict
-- KillerPlayerService: a player plays Big Mike.
--   Become  - respawns the player as Big Mike (a giant, ~2x a hero: Config.killer.scale; mask, sickle) in his house,
--             frozen until Activate.
--   Slash   - KillerAttack: a swing with a cooldown; the nearest hero or townsperson in front of him is hit.
--   Stalk   - KillerStalk: walk slowly and silently (no heartbeat for heroes); every person in view fills the
--             Dread meter. Tier 2 = faster and quicker swings; tier 3 = every hit catches, for 60 s.
--   Sense   - KillerSense: briefly see every hero and townsperson nearby through walls (long cooldown).
--   Search  - wardrobes (HideService); stuns from heroes' weapons stop him for a few seconds.
--   v4 Lights Out - KillerLightsOut: the electric lights around him die for a while (PowerService.KillPower).
--   v4 Roar - KillerRoar: he stands and roars; after the wind-up, heroes he can see close by are staggered and the
--             townsfolk near him run (KillerService.Roar).
-- If the Big Mike player leaves mid-round an AI Big Mike takes over where he stood.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local Lib = script.Parent.Parent:WaitForChild("Lib")
local World = script.Parent.Parent:WaitForChild("World")
local Nav = require(Lib:WaitForChild("Nav"))
local KillerRig = require(World:WaitForChild("KillerRig"))

local KillerPlayerService = {}
local ctx: any
local K: any -- Config.killer

local killer: Player? = nil
local rig: KillerRig.Rig? = nil
local active = false
local dread = 0
local tier3Until = 0
local stalking = false
local stunnedUntil = 0
local attackReadyAt = 0
local senseReadyAt = 0
local swinging = false
local catches = 0
local lightsOutReadyAt = 0
local roarReadyAt = 0
local roaringUntil = 0 -- he stands still for the roar's wind-up

local function now(): number
	return os.clock()
end

local function tier(): number
	if tier3Until > now() then
		return 3
	end
	return math.min(2, ctx.Rules.dreadTier(dread, K.dreadTierAt))
end

function KillerPlayerService.Player(): Player?
	return killer
end

function KillerPlayerService.IsKiller(player: Player): boolean
	return killer == player and player:GetAttribute("Role") == "Killer"
end

-- Free to act: round running, not stunned, not mid-swing.
function KillerPlayerService.CanAct(): boolean
	return active and now() >= stunnedUntil and not swinging
end

function KillerPlayerService.Catches(): number
	return catches
end

local function publish()
	local p = killer
	if not p then
		return
	end
	local t = tier()
	p:SetAttribute("Dread", math.floor(dread))
	p:SetAttribute("DreadTier", t)
	p:SetAttribute("Stalking", stalking)
	p:SetAttribute("Stunned", now() < stunnedUntil)
	local m = rig and rig.model
	if m then
		m:SetAttribute("Stalking", stalking)
		m:SetAttribute("Stunned", now() < stunnedUntil)
		local root = rig and rig.root
		if root then
			local lit = ctx.Services.MapService.IsLit(root.Position)
			p:SetAttribute("InLight", lit)
			m:SetAttribute("InLight", lit)
		end
	end
end

local function speed(): number
	if not active or now() < stunnedUntil or now() < roaringUntil then
		return 0
	end
	if stalking then
		return K.stalkSpeed
	end
	return K.walkSpeed[tier()]
end

-- The walk speeds HeroService's movement guard limits this player by as Big Mike (Rules.guardLimit): the one the
-- server sets (0 stunned or before the hunt, else his tier's walk; a drop is held while it reaches his client) and
-- Stalk's, which he chooses himself (applied at once, so toggling Stalk can't renew that hold), or nil while he
-- walks. Both nil when they aren't Big Mike tonight.
function KillerPlayerService.SpeedCap(player: Player): (number?, number?)
	if killer ~= player then
		return nil, nil
	end
	local imposed = if not active or now() < stunnedUntil or now() < roaringUntil then 0 else K.walkSpeed[tier()]
	return imposed, if stalking and imposed > 0 then K.stalkSpeed else nil
end

-- Respawn a player as Big Mike at a spawn point, frozen until Activate(). Returns false if the player left (or the
-- respawn failed) on the way: the caller then puts an AI Big Mike in.
function KillerPlayerService.Become(player: Player, spawn: CFrame): boolean
	killer = player
	active = false
	dread, tier3Until, stalking, stunnedUntil, attackReadyAt, senseReadyAt, catches = 0, 0, false, 0, 0, 0, 0
	lightsOutReadyAt, roarReadyAt, roaringUntil = 0, 0, 0
	player:SetAttribute("LightsOutReadyAt", 0)
	player:SetAttribute("RoarReadyAt", 0)
	player:SetAttribute("Role", "Killer")
	-- the respawn below and the move into his house are server moves: until he is placed, the movement guard ignores
	-- the body still loading in the lobby (and seeds again with the exact spot once he stands there)
	ctx.Services.HeroService.Grace(player, 15, spawn.Position)
	player:SetAttribute("Hidden", false)
	player:SetAttribute("AttackReadyAt", 0)
	player:SetAttribute("SenseReadyAt", 0)
	player:SetAttribute("Tier3Until", 0)
	local skin = ctx.Services.ShopService.EquippedKillerSkin(player) -- the mask this player equipped in the shop
	if not KillerRig.hasSkin(skin) then
		skin = "Pumpkin"
	end
	-- a lobby respawn still loading (a very short intermission) would land after his and replace the giant
	local respawnWait = os.clock() + 5
	while ctx.Services.HeroService.Respawning(player) and os.clock() < respawnWait do
		task.wait(0.1)
	end
	-- the giant body comes from the description's scales (R15), exactly like the AI rig's
	local loaded = pcall(function()
		player:LoadCharacterWithHumanoidDescriptionAsync(KillerRig.description(skin, K.scale))
	end)
	local char = player.Character
	if killer ~= player or not loaded or player.Parent ~= Players or not char then
		-- left mid-load (PlayerRemoving already ran Release/Abandon) or the respawn failed: no player Big Mike tonight
		if killer == player then
			KillerPlayerService.Release()
			if player.Parent == Players then
				player:SetAttribute("Role", "Lobby")
			end
		end
		return false
	end
	char:WaitForChild("HumanoidRootPart", 10)
	char:WaitForChild("Head", 10)
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum and hum.RigType == Enum.HumanoidRigType.R6 and K.scale ~= 1 then
		char:ScaleTo(K.scale) -- R6 ignores description scales
	end
	rig = KillerRig.dress(char, skin)
	local r = rig :: KillerRig.Rig
	r.humanoid.UseJumpPower = true
	r.humanoid.JumpPower = 0 -- he never jumps: he wades through knee-high fences (Build.LOW_GROUP), hedges stop him
	r.humanoid.WalkSpeed = 0
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		backpack:ClearAllChildren()
	end
	-- standing on his house's floor, facing the front door (the spawn's facing); the movement guard is told first
	local ground = Vector3.new(spawn.Position.X, 0.1, spawn.Position.Z)
	local placed = CFrame.new(ground + Vector3.new(0, Nav.standOffset(r.humanoid, r.root), 0)) * spawn.Rotation
	ctx.Services.HeroService.Grace(player, 2, placed.Position)
	char:PivotTo(placed)
	r.root.Anchored = true
	-- his head rides twice as high, so the camera may pull back further than a hero's (restored on Release)
	player.CameraMaxZoomDistance = math.max(StarterPlayer.CameraMaxZoomDistance, K.cameraMaxZoom)
	-- no Click-to-Move for the giant: its pathfinder plans for a hero-sized body and cuts door jambs he can't clear
	-- (a hero-sized path from his bedroom stopped him on his own front door's jamb in Studio, 2026-10-13, while
	-- steering straight at the door walked him through). Stick and keys only; restored on Release.
	player.DevComputerMovementMode = Enum.DevComputerMovementMode.KeyboardMouse
	player.DevTouchMovementMode = Enum.DevTouchMovementMode.DynamicThumbstick
	local data = ctx.Services.DataService.Get(player)
	if data then
		data.killerRounds += 1
	end
	r.humanoid.Died:Connect(function()
		-- fell out, or reset by an exploit (the reset button is off for Big Mike): an AI takes the role for the
		-- rest of the night, the head start included
		if killer == player and ctx.Services.RoundService.InRound() then
			KillerPlayerService.Abandon()
		end
	end)
	-- the same when anything else replaces the giant mid-night (a respawn swaps the character without a death):
	-- a night never runs without a Big Mike
	local model = r.model
	model.AncestryChanged:Connect(function()
		if
			not model:IsDescendantOf(Workspace)
			and killer == player
			and rig
			and rig.model == model
			and ctx.Services.RoundService.InRound()
		then
			KillerPlayerService.Abandon()
		end
	end)
	publish()
	return true
end

function KillerPlayerService.Activate()
	if not killer or not rig then
		return
	end
	active = true
	rig.root.Anchored = false
	rig.humanoid.WalkSpeed = speed()
	ctx.Services.RemoteGate.Notify(
		killer,
		"Hunt them down. Stay in the shadows - townsfolk who see you call for help.",
		"bad"
	)
end

-- The Big Mike player is gone (left or died): an AI Big Mike in the same mask takes over where he was. During the
-- head start the AI waits in his house until the hunt begins (RoundService then activates every AI killer), so a
-- night never runs without a Big Mike.
function KillerPlayerService.Abandon()
	local m = rig and rig.model
	local root = m and m.PrimaryPart
	local wasActive = active
	local p = killer
	local skin = m and m:GetAttribute("Skin")
	KillerPlayerService.Release()
	if p and p.Parent == Players then
		p:SetAttribute("Role", "Lobby") -- they reset: back to the lobby as a spectator
	end
	if not ctx.Services.RoundService.InRound() then
		return
	end
	-- the AI plays him now: the head-start banner ("<name> moves in ...") names nobody
	ctx.Services.RoundService.Info():SetAttribute("KillerName", "")
	local spawn = ctx.Services.MapService.Layout().killerSpawns[1]
	local at = if wasActive and root then root.CFrame else spawn
	ctx.Services.KillerService.SpawnReplacement(
		Vector3.new(at.Position.X, 0.1, at.Position.Z),
		at.Rotation,
		if type(skin) == "string" then skin else nil,
		not wasActive
	)
	ctx.Services.RemoteGate.NotifyAll("Big Mike's player left - the AI takes over!", "info")
end

-- Round over (or abandoned). The character is respawned by HeroService.ResetAll.
function KillerPlayerService.Release()
	if rig and rig.model then
		rig.model:RemoveTag(ctx.Net.KILLER_TAG)
	end
	local p = killer
	if p and p.Parent == Players then
		p.CameraMaxZoomDistance = StarterPlayer.CameraMaxZoomDistance
		p.DevComputerMovementMode = StarterPlayer.DevComputerMovementMode
		p.DevTouchMovementMode = StarterPlayer.DevTouchMovementMode
	end
	killer = nil
	rig = nil
	active = false
	stalking = false
end

function KillerPlayerService.Stun(player: Player, seconds: number)
	if killer ~= player then
		return
	end
	stunnedUntil = now() + seconds
	stalking = false
	if rig then
		rig.humanoid.WalkSpeed = 0
	end
	publish()
end

-- Rewards and Dread for a catch (also called for AI catches; ignored unless it's the player's character).
function KillerPlayerService.OnCatch(model: Model, kind: string)
	local p = killer
	if not p or not rig or rig.model ~= model then
		return
	end
	catches += 1
	local data = ctx.Services.DataService.Get(p)
	if data then
		data.catches += 1
	end
	local R = ctx.Config.rewards
	ctx.Services.HeroService.AddCandy(
		p,
		if kind == "hero"
			then R.killerHeroCatch
			elseif kind == "special" then R.killerSpecialCatch
			else R.killerResidentCatch
	)
	ctx.Services.HeroService.RefreshStats(p)
	dread = math.min(K.dreadMax, dread + 25)
end

-- pos = where a blow lands: a hero's guarded body (HeroService.BodyPosition: hovering, sinking or a blink away
-- dodges nothing), a townsperson's root (server-owned)
type Target = { root: BasePart, pos: Vector3, hero: Player?, resident: any? }

local function targets(): { Target }
	local list: { Target } = {}
	local Heroes = ctx.Services.HeroService
	for _, p in Heroes.ActiveHeroes() do
		local root = Heroes.Root(p)
		local pos = Heroes.BodyPosition(p)
		if root and pos and not p:GetAttribute("Hidden") then
			table.insert(list, { root = root, pos = pos, hero = p })
		end
	end
	for _, r in ctx.Services.ResidentService.Hunted() do
		table.insert(list, { root = r.root, pos = r.root.Position, resident = r })
	end
	return list
end

local function attack(player: Player)
	if not KillerPlayerService.IsKiller(player) or not KillerPlayerService.CanAct() or now() < attackReadyAt then
		return
	end
	local r = rig :: KillerRig.Rig
	local t = tier()
	attackReadyAt = now() + K.attackCooldown[t]
	player:SetAttribute("AttackReadyAt", Workspace:GetServerTimeNow() + K.attackCooldown[t])
	swinging = true
	KillerRig.swing(r, K.attackWindUp)
	swinging = false
	if not active or now() < stunnedUntil then
		return -- a stun during the wind-up cancels the slash
	end
	-- measured from where the movement guard vouches he is (his live body, kept within what he could have walked
	-- since its last sample), never the raw live root: a blink next to a hero for the wind-up (a modified client)
	-- finds nobody in reach
	local origin = ctx.Services.HeroService.TrustedPosition(player)
	if not origin then
		return
	end
	local look = r.root.CFrame.LookVector
	local best: Target? = nil
	local bestD = math.huge
	for _, target in targets() do
		local d = target.pos - origin
		local flat = Vector3.new(d.X, 0, d.Z)
		local dist = flat.Magnitude
		-- he is a giant: his root rides ~3 studs above a hero's, and he can slash someone right at his feet
		if dist <= K.attackRange and math.abs(d.Y) < 8 and (dist < 3.5 or flat.Unit:Dot(look) > 0.3) then
			if dist < bestD and Nav.reach(origin, target.pos) then -- low ray: never through glass
				best, bestD = target, dist
			end
		end
	end
	if not best then
		return
	end
	if best.hero then
		ctx.Services.HeroService.Hit(best.hero, r.model, t == 3)
	elseif best.resident then
		ctx.Services.ResidentService.Catch(best.resident, r.model)
	end
end

local function sense(player: Player)
	if not KillerPlayerService.IsKiller(player) or not active or now() < senseReadyAt then
		return
	end
	-- from where the movement guard trusts he is (checked before the long cooldown is spent)
	local origin = ctx.Services.HeroService.TrustedPosition(player)
	if not origin then
		return
	end
	senseReadyAt = now() + K.senseCooldown
	player:SetAttribute("SenseReadyAt", Workspace:GetServerTimeNow() + K.senseCooldown)
	local found: { Model } = {}
	for _, target in targets() do
		if (target.pos - origin).Magnitude <= K.senseRange then
			local m = target.root.Parent
			if m and m:IsA("Model") then
				table.insert(found, m)
			end
			if target.hero then
				ctx.Services.RemoteGate.Notify(target.hero, "You feel like something is watching you...", "bad")
			end
		end
	end
	ctx.Services.RemoteGate.Fire(player, ctx.Net.SenseResult, found)
	publish()
end

-- v4 Lights Out: the electric lights within lightsOutRange of where the guard trusts he is die for lightsOutSeconds.
-- Nothing is spent where no electric light is on.
local function lightsOut(player: Player)
	if not KillerPlayerService.IsKiller(player) or not KillerPlayerService.CanAct() or now() < lightsOutReadyAt then
		return
	end
	local origin = ctx.Services.HeroService.TrustedPosition(player)
	if not origin then
		return
	end
	local Power = ctx.Services.PowerService
	if Power.LitNear(origin, K.lightsOutRange) == 0 then
		ctx.Services.RemoteGate.Notify(player, "No electric lights near you.", "info")
		return
	end
	lightsOutReadyAt = now() + K.lightsOutCooldown
	player:SetAttribute("LightsOutReadyAt", Workspace:GetServerTimeNow() + K.lightsOutCooldown)
	local n = Power.KillPower(origin, K.lightsOutRange, K.lightsOutSeconds)
	ctx.Services.RemoteGate.FireAll(ctx.Net.WorldSound, "powerDown", origin)
	ctx.Services.RemoteGate.Notify(
		player,
		`Lights out: {n} {if n == 1 then "light" else "lights"} died around you.`,
		"bad"
	)
end

-- v4 Roar: he stands for the wind-up while it builds; a stun meanwhile cancels it (KillerService.Roar).
local function roar(player: Player)
	if not KillerPlayerService.IsKiller(player) or not KillerPlayerService.CanAct() or now() < roarReadyAt then
		return
	end
	local r = rig :: KillerRig.Rig
	roarReadyAt = now() + K.roarCooldown
	player:SetAttribute("RoarReadyAt", Workspace:GetServerTimeNow() + K.roarCooldown)
	roaringUntil = now() + K.roarWindUp
	stalking = false
	r.humanoid.WalkSpeed = 0
	publish()
	ctx.Services.KillerService.Roar(r.model, r.root, r.head, function()
		return killer == player and rig == r and active and now() >= stunnedUntil
	end)
end

-- Stalking fills Dread for every person in view: a hero counts 1, a townsperson Config.residents.dreadWeight (a
-- bigger town must not race him to Dread II and III).
local function step(dt: number)
	local p, r = killer, rig
	if not p or not r or not active then
		return
	end
	if not r.model.Parent then
		return
	end
	-- Dread is measured from where the movement guard vouches he is (TrustedPosition), never his raw live body: a
	-- body pushed round a corner (a modified client) counts nobody. No Dread while the guard doesn't vouch for him.
	local origin = if stalking then ctx.Services.HeroService.TrustedPosition(p) else nil
	if stalking and origin and now() >= stunnedUntil then
		local seen = 0
		local eye = origin + (r.head.Position - r.root.Position)
		local look = r.root.CFrame.LookVector
		for _, target in targets() do
			local d = target.pos - eye
			if d.Magnitude <= K.stalkViewRange and d.Unit:Dot(look) > 0.55 and Nav.clear(eye, target.pos) then
				seen += if target.resident then ctx.Config.residents.dreadWeight else 1
			end
		end
		local before = tier()
		dread = math.min(K.dreadMax, dread + seen * K.dreadPerSecond * dt)
		if before < 3 and dread >= K.dreadTierAt[2] then
			tier3Until = now() + K.tier3Seconds
			p:SetAttribute("Tier3Until", Workspace:GetServerTimeNow() + K.tier3Seconds)
			ctx.Services.RemoteGate.Notify(p, "DREAD III - every slash catches. It won't last.", "bad")
			ctx.Services.RemoteGate.NotifyAll("A terrible dread falls over Maple Lane...", "bad")
		elseif before < 2 and tier() == 2 then
			ctx.Services.RemoteGate.Notify(p, "DREAD II - you move faster and slash quicker.", "bad")
		end
	end
	if tier3Until > 0 and now() >= tier3Until then
		tier3Until = 0
		dread = K.dreadTierAt[1] + 10 -- back to tier 2
	end
	r.humanoid.WalkSpeed = speed()
end

function KillerPlayerService.Init(c)
	ctx = c
	K = c.Config.killer
end

function KillerPlayerService.Start()
	local Gate = ctx.Services.RemoteGate
	Gate.On(ctx.Net.KillerAttack, function(player: Player)
		attack(player)
	end, { rate = 3, burst = 3 })
	Gate.On(ctx.Net.KillerStalk, function(player: Player, on: unknown)
		if KillerPlayerService.IsKiller(player) and type(on) == "boolean" then
			stalking = on and now() >= stunnedUntil
			publish()
		end
	end, { rate = 6, burst = 8 })
	Gate.On(ctx.Net.KillerSense, function(player: Player)
		sense(player)
	end, { rate = 2, burst = 2 })
	Gate.On(ctx.Net.KillerLightsOut, function(player: Player)
		lightsOut(player)
	end, { rate = 2, burst = 2 })
	Gate.On(ctx.Net.KillerRoar, function(player: Player)
		roar(player)
	end, { rate = 2, burst = 2 })
	Players.PlayerRemoving:Connect(function(player)
		if killer == player then
			KillerPlayerService.Abandon()
		end
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 0.1 then
			step(acc)
			acc = 0
			publish()
		end
	end)
end

return KillerPlayerService
