--!strict
-- HeroService: player roles, leaderstats, flashlights, wounds, catches and escapes, plus the movement guard.
-- Roles (player attribute "Role"): Lobby -> Hero (in town) -> Caught | Escaped -> Lobby (round reset).
-- Big Mike's player has the role "Killer" (KillerPlayerService). Heroes take two hits: the first wounds them
-- (with a short burst of speed to get away), the second - or any hit from a tier-3 Big Mike - catches them.
--
-- Movement guard (anti-exploit; Config.guard, pure rules in Rules.guardStep and friends, Lune-tested). Characters
-- are client-owned, so the server never takes a live position on trust:
--   - Heroes and a player Big Mike are sampled every guard.sampleSeconds. A sample must lie within the speed the
--     server gave them since the TRUSTED position (the last sample it accepted): for a hero a sprint while boosted or
--     while the server's own stamina copy lasts (Rules.guardStamina; sprinting and stamina are client-side in
--     Controls, never trusted), else a walk; for Big Mike KillerPlayerService.SpeedCap (0 while stunned, his tier's
--     walk, and Stalk's speed applied at once: Rules.guardLimit). Big Mike also never rises more than
--     guard.killerMaxRise above his floor (he never jumps), and neither of them is ever outside the town or beyond
--     the closed gate (Rules.offLimits). Over the allowance = hold (a lag spike catches up), then snap back to the
--     trusted position; out of bounds or too high = snap at once.
--   - Every server move (Teleport and Grace: spawns, wardrobes, Second Chance, Big Mike's spawn, TestHooks) SEEDS the
--     trusted position with its destination. For guard.graceSeconds the samples the client sent before it saw the
--     move are ignored, never adopted, and grace banks no time (Rules.guardStep "ignore").
--   - Every reward, hit and escape range check measures from TrustedPosition / Near, never the raw live root: the
--     live body, but no further from the last trusted sample than the player could have moved since, at a height
--     held to guard.rootY (Rules.guardBody). They are nil while the guard is holding the player, wary of a burst that
--     spent the bank, or the live body has run ahead of it (a blink between samples), so a blink earns nothing.
--     Blows aimed AT a hero or Big Mike land on BodyPosition (the same body, never nil), so hovering, sinking or
--     blinking away dodges nothing.
--   - Spectators (Lobby, Caught, Escaped) stay out of town: one inside the town box is put back in the lobby.
-- The AI Big Mike is server-owned and not guarded.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Build = require(script.Parent.Parent:WaitForChild("World"):WaitForChild("Build"))

local HeroService = {}
local ctx: any
local H: any -- Config.hero
local G: any -- Config.guard

-- The movement guard's view of one hero or player Big Mike (see the top of this file).
type Track = {
	pos: Vector3, -- the trusted position: the last accepted sample, or a server move's destination
	t: number, -- the last sample (os.clock): the allowance accrues from here (Rules.guardStep)
	bank: number, -- studs allowed beyond that: banked by moving slower than the limit, or accrued while held
	overSince: number?, -- start of the current run of samples over the allowance
	waryUntil: number, -- range checks don't trust the body before this (a burst spent the bank)
	limit: number, -- the speed limit in force, studs/s (Rules.guardLimit)
	cap: number, -- the server's own limit, held a moment after a slow-down (Rules.heldLimit)
	capUntil: number,
	floorY: number, -- the lowest trusted height since the last server move (Big Mike's climb is measured from it)
	winDist: number, -- a hero's stamina window: flat studs accepted since winT
	winT: number,
}
type Stamina = { stamina: number, exhausted: boolean, sinceSprint: number }
local track: { [Player]: Track } = {}
local graceUntil: { [Player]: number } = {}
local stamina: { [Player]: Stamina } = {} -- heroes: the server's own stamina copy (Rules.guardStamina)
local staminaCfg: any -- Rules.lenientStamina(Config.hero, guard.staminaSlack)
local killerTop = 0 -- Big Mike's fastest walk: the limit while no SpeedCap applies (after the night)
local lastGround: { [Player]: Vector3 } = {}
local candyFraction: { [Player]: number } = {} -- the group bonus's fractional candy, carried between payouts
local roundCandy: { [Player]: number } = {} -- Candy earned this night (shown on the results card)
local shieldUntil: { [Player]: number } = {} -- Second Chance: a brief window no hit lands
local respawning: { [Player]: boolean } = {} -- a lobby respawn in flight (LoadCharacterAsync yields)
local snaps: { [Player]: number } = {} -- times the movement guard snapped this player back (tests, telemetry)

function HeroService.Role(player: Player): string
	return (player:GetAttribute("Role") :: string?) or "Lobby"
end

local function setRole(player: Player, role: string)
	player:SetAttribute("Role", role)
end

function HeroService.Humanoid(player: Player): Humanoid?
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Health > 0 then
		return hum
	end
	return nil
end

function HeroService.Root(player: Player): BasePart?
	local char = player.Character
	if not char or not HeroService.Humanoid(player) then
		return nil
	end
	return char:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- Heroes still in town with a live character.
function HeroService.ActiveHeroes(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Role") == "Hero" and HeroService.Root(p) then
			table.insert(list, p)
		end
	end
	return list
end

function HeroService.IsSprinting(player: Player): boolean
	local root = HeroService.Root(player)
	if not root then
		return false
	end
	local v = root.AssemblyLinearVelocity
	return Vector3.new(v.X, 0, v.Z).Magnitude > H.walkSpeed + 3
end

-- Last known ground position (for anything that must happen where a player was).
function HeroService.LastPosition(player: Player): Vector3?
	local root = HeroService.Root(player)
	return if root then root.Position else lastGround[player]
end

local function flatDist(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- A server move: its destination becomes the trusted position, and for `seconds` the guard ignores the samples the
-- client sent before it saw the move. The bank starts at guard.graceSlack: one-time room to settle (fall onto the
-- spot). The speed limits and the stamina window carry over.
local function seed(player: Player, at: Vector3, seconds: number)
	local now = os.clock()
	local old = track[player]
	graceUntil[player] = now + seconds
	track[player] = {
		pos = at,
		t = now,
		bank = G.graceSlack,
		overSince = nil,
		waryUntil = 0,
		limit = if old then old.limit else 0,
		cap = if old then old.cap else 0,
		capUntil = if old then old.capUntil else 0,
		floorY = at.Y,
		winDist = if old then old.winDist else 0,
		winT = if old then old.winT else now,
	}
end

-- A server move the guard must not measure across, made by the caller (a respawn, Big Mike's spawn): `at` is where
-- the player is about to be, and becomes the trusted position.
function HeroService.Grace(player: Player, seconds: number, at: Vector3)
	seed(player, at, seconds)
end

-- The live body as the movement guard lets it count (Rules.guardBody): no further from the trusted position than
-- the player could have moved since that sample, at a height held to the role's guard.rootY band.
local function body(player: Player, tr: Track, live: Vector3): Vector3
	local band = G.rootY[HeroService.Role(player)] or G.rootY.Hero
	local dx, dz, y = ctx.Rules.guardBody(tr, live.X - tr.pos.X, live.Z - tr.pos.Z, live.Y, os.clock(), tr.limit, band)
	return Vector3.new(tr.pos.X + dx, y, tr.pos.Z + dz)
end

-- Where the movement guard vouches this player is (heroes and a player Big Mike): the live body, kept within what
-- they could have moved since the last trusted sample, or nil when the guard has no track, is holding them over the
-- limit, is wary of a burst that just spent the bank, or the live body has run further than it could have (a
-- blink). Every reward, hit and escape range check measures from here (or Near), never the raw live root.
function HeroService.TrustedPosition(player: Player): Vector3?
	local tr = track[player]
	local root = HeroService.Root(player)
	if not tr or not root then
		return nil
	end
	local live = root.Position
	if not ctx.Rules.guardTrusts(tr, flatDist(live, tr.pos), os.clock(), tr.limit, G.nearSlack) then
		return nil
	end
	return body(player, tr, live)
end

-- Where a blow aimed AT this hero or player Big Mike lands (a slash, a swing, a stun): the same guarded body as
-- TrustedPosition, but never nil while they have a body - a hold or a blink leaves them on (or near) their trusted
-- position, where the guard will put them back. Hovering over or sinking under the ground dodges nothing either.
function HeroService.BodyPosition(player: Player): Vector3?
	local root = HeroService.Root(player)
	if not root then
		return nil
	end
	local tr = track[player]
	return if tr then body(player, tr, root.Position) else root.Position
end

-- The trusted position when it is within range (studs) of point, else nil: the reach check for rewards (candy).
function HeroService.Near(player: Player, point: Vector3, range: number): Vector3?
	local pos = HeroService.TrustedPosition(player)
	return if pos and (pos - point).Magnitude <= range then pos else nil
end

-- Near, for something the player just pressed or clicked (a prompt, an item). On a real server a moving hero's
-- updates arrive in bursts, and the guard is unsure of them for a moment (holding, or wary of a burst): that used to
-- refuse the press silently. Wait up to guard.reachWait for the guard to vouch for them; if it still won't, measure
-- from the guarded body instead (BodyPosition: the live body held to what they could have moved since the last
-- trusted sample, so a blink or a speed hack still reaches nothing). A trusted position out of range is a real "too
-- far" and returns at once. Yields; nil = out of reach.
function HeroService.ReachNear(player: Player, point: Vector3, range: number): Vector3?
	local deadline = os.clock() + G.reachWait
	while true do
		local trusted = HeroService.TrustedPosition(player)
		if trusted then
			return if (trusted - point).Magnitude <= range then trusted else nil
		end
		if os.clock() >= deadline or not HeroService.Root(player) then
			break
		end
		task.wait()
	end
	local guarded = HeroService.BodyPosition(player)
	return if guarded and (guarded - point).Magnitude <= range then guarded else nil
end

-- Tell a hero why a press did nothing (a short toast; the HUD shows Catalog.REFUSED like "info").
function HeroService.Refuse(player: Player, text: string)
	ctx.Services.RemoteGate.Notify(player, text, "refused")
end

function HeroService.Teleport(player: Player, cf: CFrame)
	seed(player, cf.Position, G.graceSeconds)
	local char = player.Character
	if char then
		char:PivotTo(cf)
	end
end

-- The hero's flashlight: a SpotLight in the Head. On a live server the avatar's appearance (a dynamic head, for one)
-- can land after CharacterAdded and swap the Head part, taking the light with it, so it is made again whenever it is
-- missing. `head` is the new Head when the caller already has it (the old one may still be parented).
local function ensureFlashlight(player: Player, head: Instance?): SpotLight?
	local char = player.Character
	local h = head or (char and char:FindFirstChild("Head"))
	if not h or not h:IsA("BasePart") then
		return nil
	end
	local light = h:FindFirstChild("Flashlight")
	if light and light:IsA("SpotLight") then
		return light
	end
	local new = Instance.new("SpotLight")
	new.Name = "Flashlight"
	new.Face = Enum.NormalId.Front
	new.Angle = 55
	new.Range = 55
	new.Brightness = 3.2
	new.Color = Color3.fromRGB(255, 244, 222)
	new.Shadows = true
	new.Enabled = player:GetAttribute("Flashlight") == true
	new.Parent = h
	return new
end

function HeroService.SetFlashlight(player: Player, on: boolean)
	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	local light = if on then ensureFlashlight(player) else head and head:FindFirstChild("Flashlight") :: SpotLight?
	if light then
		light.Enabled = on
	end
	player:SetAttribute("Flashlight", on and light ~= nil)
end

-- Returns the Candy actually credited (after the group and pass multipliers).
function HeroService.AddCandy(player: Player, n: number): number
	local data = ctx.Services.DataService.Get(player)
	if not data or n <= 0 then
		return 0
	end
	-- +10% Candy for verified group members, exact: the fraction carries over to the next payout
	local mult = ctx.Services.GroupBonus.Multiplier(player) * ctx.Services.ShopService.CandyMultiplier(player)
	local total = n * mult + (candyFraction[player] or 0)
	local whole = math.floor(total + 1e-9)
	candyFraction[player] = total - whole
	data.candy += whole
	roundCandy[player] = (roundCandy[player] or 0) + whole
	player:SetAttribute("RoundCandy", roundCandy[player])
	local ls = player:FindFirstChild("leaderstats")
	local v = ls and ls:FindFirstChild("Candy") :: IntValue?
	if v then
		v.Value = data.candy
	end
	return whole
end

function HeroService.RefreshStats(player: Player)
	local data = ctx.Services.DataService.Get(player)
	local ls = player:FindFirstChild("leaderstats")
	if not data or not ls then
		return
	end
	local keys: { [string]: string } = { Candy = "candy", Escapes = "escapes", Catches = "catches" }
	for name, key in keys do
		local v = ls:FindFirstChild(name) :: IntValue?
		if v then
			v.Value = data[key]
		end
	end
end

-- New night: everyone's "earned tonight" counter back to 0.
function HeroService.ResetRoundCandy()
	table.clear(roundCandy)
	for _, p in Players:GetPlayers() do
		p:SetAttribute("RoundCandy", 0)
	end
end

-- Put a player into town as a hero.
function HeroService.SendToMap(player: Player, cf: CFrame)
	setRole(player, "Hero")
	player:SetAttribute("Hidden", false)
	player:SetAttribute("Health", H.maxHealth)
	player:SetAttribute("BoostUntil", 0)
	player:SetAttribute("Followers", 0)
	-- a fresh night (or a Second Chance) starts on full stamina, on the client (Controls) and in the guard's copy
	stamina[player] = { stamina = H.staminaMax, exhausted = false, sinceSprint = 99 }
	local hum = HeroService.Humanoid(player)
	if hum then
		hum.WalkSpeed = H.walkSpeed
	end
	HeroService.FitHeight(player)
	HeroService.Teleport(player, cf)
end

-- Respawn in the lobby. Tracked while it loads: a load that lands after the next night made this player Big Mike
-- would replace the giant with their own avatar, so KillerPlayerService.Become waits it out (Respawning).
local function lobbyRespawn(player: Player)
	respawning[player] = true
	local ok, err = pcall(player.LoadCharacterAsync, player)
	respawning[player] = nil
	if not ok then
		warn(`[HeroService] lobby respawn failed for {player.Name}: {err}`)
	end
end

function HeroService.Respawning(player: Player): boolean
	return respawning[player] == true
end

local function backToLobby(player: Player, delaySeconds: number, expectRole: string)
	task.delay(delaySeconds, function()
		if player.Parent == Players and player:GetAttribute("Role") == expectRole then
			lobbyRespawn(player)
		end
	end)
end

-- Big Mike (or the dawn, when killer is nil) caught a hero. Returns false if they weren't a hero.
function HeroService.Catch(player: Player, killer: Model?): boolean
	if HeroService.Role(player) ~= "Hero" then
		return false
	end
	local Svc = ctx.Services
	Svc.HideService.Release(player, false)
	setRole(player, "Caught")
	local wasAshby = player:GetAttribute("Ashby") == true
	player:SetAttribute("Ashby", false)
	HeroService.SetFlashlight(player, false)
	local data = Svc.DataService.Get(player)
	if data then
		data.caught += 1
	end
	local root = HeroService.Root(player)
	if root then
		root.Anchored = true
		lastGround[player] = root.Position
	end
	Svc.RemoteGate.Fire(player, ctx.Net.Caught, killer)
	Svc.RemoteGate.NotifyAll(
		if killer
			then `{player.DisplayName} was caught by Big Mike!`
			else `{player.DisplayName} didn't make it out in time.`,
		"bad"
	)
	if killer then
		-- v4: his roar over the whole town: everyone knows someone just fell (the caught hero hears the sting instead)
		for _, p in Players:GetPlayers() do
			if p ~= player then
				Svc.RemoteGate.Fire(p, ctx.Net.WorldSound, "catchRoar", nil)
			end
		end
		Svc.KillerPlayerService.OnCatch(killer, "hero")
		if not wasAshby then
			-- Robux Second Chance (once a night, never at the end); Dr. Ashby is never offered one
			Svc.PurchaseService.OfferSecondChance(player)
		end
	end
	-- after the offer: a radio call waits for a hero still deciding on a paid Second Chance
	Svc.AshbyService.OnCaught(player)
	backToLobby(player, ctx.Config.round.caughtLobbyDelay, "Caught")
	Svc.RoundService.OnHeroResolved()
	return true
end

-- Big Mike's sickle lands. instant = a tier-3 hit (straight to caught).
function HeroService.Hit(player: Player, killer: Model, instant: boolean): boolean
	if HeroService.Role(player) ~= "Hero" then
		return false
	end
	if (shieldUntil[player] or 0) > os.clock() then
		return false -- just came back with a Second Chance: a moment to get away
	end
	ctx.Services.HideService.Release(player, true)
	local health = ((player:GetAttribute("Health") :: number?) or H.maxHealth) - 1
	if instant or health <= 0 then
		return HeroService.Catch(player, killer)
	end
	player:SetAttribute("Health", health)
	player:SetAttribute("BoostUntil", Workspace:GetServerTimeNow() + 2)
	ctx.Services.RemoteGate.Fire(player, ctx.Net.Hit)
	ctx.Services.RemoteGate.Notify(player, "You're wounded! Run - find a First Aid Kit.", "hit")
	return true
end

-- The safest way back into town (a Second Chance, Dr. Ashby): never next to Big Mike. The hero spawn farthest from
-- every Big Mike, or (if he is camping the spawns) the farthest patrol node - NavAudit proves every node is reachable.
local function safestSpawn(): CFrame
	local layout = ctx.Services.MapService.Layout()
	local function farthest(cands: { CFrame }): (CFrame, number)
		local best, bestD = cands[1], -math.huge
		for _, cf in cands do
			local near = math.huge
			for _, m in ctx.Services.KillerService.Models() do
				local d = m:GetPivot().Position - cf.Position
				near = math.min(near, Vector3.new(d.X, 0, d.Z).Magnitude)
			end
			if near > bestD then
				best, bestD = cf, near
			end
		end
		return best, bestD
	end
	local spawn, clearance = farthest(layout.heroSpawns)
	if clearance < ctx.Config.killer.terrorRadius then
		local nodes = {}
		for _, n in layout.patrol do
			table.insert(nodes, CFrame.new(n + Vector3.new(0, 3.2, 0)))
		end
		spawn = farthest(nodes)
	end
	return spawn
end

-- A caught hero back into town at the safest spawn (Revive, Return): a fresh body (their own avatar, or `desc`),
-- `health`, and `shield` seconds in which no hit lands, plus a short burst of speed to get away.
local function backIntoTown(player: Player, desc: HumanoidDescription?, health: number, shield: number)
	local spawn = safestSpawn()
	setRole(player, "Hero") -- before the respawn, so the delayed lobby return and onCharacter leave it alone
	-- the new body loads in the lobby before SendToMap moves it: the guard measures from the spawn meanwhile
	HeroService.Grace(player, 3, spawn.Position)
	if desc then
		player:LoadCharacterWithHumanoidDescriptionAsync(desc)
	else
		player:LoadCharacterAsync()
	end
	HeroService.SendToMap(player, spawn)
	player:SetAttribute("Health", health)
	shieldUntil[player] = os.clock() + shield
	player:SetAttribute("BoostUntil", Workspace:GetServerTimeNow() + 2)
end

-- Second Chance (PurchaseService grant): a caught hero jumps back into town, wounded. Returns true on success.
function HeroService.Revive(player: Player): boolean
	if HeroService.Role(player) ~= "Caught" or not ctx.Services.RoundService.InRound() then
		return false
	end
	backIntoTown(player, nil, 1, 2.5)
	local data = ctx.Services.DataService.Get(player)
	if data then
		data.secondChances += 1
	end
	ctx.Services.RemoteGate.NotifyAll(`{player.DisplayName} got a Second Chance!`, "good")
	ctx.Services.RoundService.OnHeroResolved()
	return true
end

-- Dr. Ashby (AshbyService): a caught hero comes back into town in his body (`desc`), unhurt, with a moment's shield.
-- The caller dresses him and hands him his pistol. Yields; returns true on success.
function HeroService.Return(player: Player, desc: HumanoidDescription, shield: number): boolean
	if HeroService.Role(player) ~= "Caught" or not ctx.Services.RoundService.InRound() then
		return false
	end
	backIntoTown(player, desc, H.maxHealth, shield)
	ctx.Services.RoundService.OnHeroResolved()
	return true
end

function HeroService.Heal(player: Player)
	player:SetAttribute("Health", H.maxHealth)
end

function HeroService.Escape(player: Player)
	if HeroService.Role(player) ~= "Hero" then
		return
	end
	local Svc = ctx.Services
	setRole(player, "Escaped")
	player:SetAttribute("Ashby", false)
	HeroService.SetFlashlight(player, false)
	local reward = ctx.Config.rewards.escape
	local data = Svc.DataService.Get(player)
	if data then
		data.escapes += 1
	end
	local gained = HeroService.AddCandy(player, reward)
	HeroService.RefreshStats(player)
	Svc.RemoteGate.Fire(player, ctx.Net.Escaped, gained) -- what they really got (VIP / 2x / group)
	Svc.RemoteGate.NotifyAll(`{player.DisplayName} escaped Big Mike!`, "good")
	backToLobby(player, ctx.Config.round.escapeLobbyDelay, "Escaped")
	Svc.RoundService.OnHeroResolved()
end

-- Everyone back to the lobby state (round over). Characters still in town (and Big Mike's) respawn in the lobby.
function HeroService.ResetAll()
	for _, p in Players:GetPlayers() do
		local role = HeroService.Role(p)
		setRole(p, "Lobby")
		p:SetAttribute("Ashby", false)
		p:SetAttribute("Hidden", false)
		p:SetAttribute("Health", H.maxHealth)
		p:SetAttribute("Followers", 0)
		if role ~= "Lobby" then
			local root = HeroService.Root(p)
			-- respawn anyone not already standing in the lobby (z > 186), and always the killer's costume
			if role == "Killer" or not root or root.Position.Z < 186 then
				task.spawn(function()
					-- re-check: with a very short intermission the next night may already have made them Big Mike
					if p.Parent == Players and HeroService.Role(p) == "Lobby" then
						lobbyRespawn(p)
					end
				end)
			end
		end
	end
end

-- Owner's ask: Big Mike must be much bigger than the players. A tall avatar (some reach 7+ studs) is scaled down to
-- Config.hero.maxAvatarHeight. Run when a hero is sent into town (the avatar's body scales are applied by then -
-- measuring right after spawn reads the pre-appearance body) and again a few seconds after each spawn.
-- R6 rigs (HipHeight 0) are already small and skipped.
function HeroService.FitHeight(player: Player)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local head = char and char:FindFirstChild("Head") :: BasePart?
	if not char or not hum or not root or not head or HeroService.Role(player) == "Killer" then
		return
	end
	if hum.RigType ~= Enum.HumanoidRigType.R15 then
		return
	end
	local feet = root.Position.Y - root.Size.Y / 2 - hum.HipHeight
	local height = head.Position.Y + head.Size.Y / 2 - feet
	if height > H.maxAvatarHeight + 0.05 then
		char:ScaleTo(char:GetScale() * H.maxAvatarHeight / height)
	end
end
local function onCharacter(player: Player, char: Model)
	if HeroService.Role(player) == "Killer" then
		return -- KillerPlayerService dresses Big Mike
	end
	-- heroes never bump into the ambient trick-or-treaters and porch hosts (Build.PEOPLE_GROUP)
	Build.asPeople(char)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	local head = char:WaitForChild("Head", 10) :: BasePart?
	if not hum or not head then
		return
	end
	if HeroService.Role(player) ~= "Hero" then
		hum.WalkSpeed = H.lobbyWalkSpeed
	end
	player:SetAttribute("Flashlight", false)
	ensureFlashlight(player, head)
	-- the avatar's appearance can swap the Head after this (live servers: dynamic heads): the light, its colour and
	-- the VIP tag go with the old one, so dress the new one
	char.ChildAdded:Connect(function(child)
		if child.Name == "Head" and child:IsA("BasePart") then
			task.defer(function()
				if player.Character == char and HeroService.Role(player) ~= "Killer" then
					ensureFlashlight(player, child)
					ctx.Services.ShopService.ApplyCosmetics(player)
				end
			end)
		end
	end)
	task.delay(3, function()
		if player.Character == char then
			HeroService.FitHeight(player)
		end
	end)
	hum.Died:Connect(function()
		if HeroService.Role(player) == "Hero" then
			lastGround[player] = head.Position
			ctx.Services.HideService.Release(player, false)
			setRole(player, "Caught")
			player:SetAttribute("Ashby", false)
			ctx.Services.AshbyService.OnCaught(player)
			ctx.Services.RoundService.OnHeroResolved()
		end
	end)
end

local function onPlayerAdded(player: Player)
	setRole(player, "Lobby")
	player:SetAttribute("Ashby", false)
	player:SetAttribute("Hidden", false)
	player:SetAttribute("WantKiller", true)
	player:SetAttribute("Health", H.maxHealth)
	player.CharacterAdded:Connect(function(char)
		onCharacter(player, char)
	end)
	-- the appearance is final now: whatever it replaced, the hero has a flashlight and their cosmetics
	player.CharacterAppearanceLoaded:Connect(function(char)
		if player.Character == char and HeroService.Role(player) ~= "Killer" then
			ensureFlashlight(player)
			ctx.Services.ShopService.ApplyCosmetics(player)
		end
	end)
	if player.Character then
		task.spawn(onCharacter, player, player.Character)
	end
end

local function tolerate(speed: number): number
	return speed * H.speedTolerance + G.slack
end

-- The fastest this hero or player Big Mike may move right now (flat studs/s), from server state only: the limit the
-- server sets, and a lower one the player chose (Big Mike's Stalk) or nil (Rules.guardLimit).
local function limitsFor(player: Player, role: string, serverNow: number): (number, number?)
	if role == "Killer" then
		local imposed, chosen = ctx.Services.KillerPlayerService.SpeedCap(player)
		return tolerate(imposed or killerTop), if chosen then tolerate(chosen) else nil
	end
	local st = stamina[player]
	local boosted = ((player:GetAttribute("BoostUntil") :: number?) or 0) > serverNow
	local speed = ctx.Rules.heroSpeed(H.walkSpeed, H.sprintSpeed, boosted, st ~= nil and st.exhausted)
	-- v4: a gas can in hand (no sprint) and Big Mike's roar (a stagger) slow them; Rules.heldLimit holds the old
	-- limit a moment while the slow-down reaches their client
	speed = ctx.Rules.loadedSpeed(
		speed,
		H.walkSpeed,
		boosted,
		player:GetAttribute("Carrying") == true,
		((player:GetAttribute("StaggerUntil") :: number?) or 0) > serverNow,
		ctx.Config.tractor.carryFactor,
		ctx.Config.killer.roarSlow
	)
	return tolerate(speed), nil
end

-- A hero's accepted movement feeds the server's stamina copy, a window (guard.staminaWindow) at a time: averaging
-- over the window keeps a lag spike's burst from reading as a sprint.
local function stepStamina(player: Player, tr: Track, moved: number, now: number, serverNow: number)
	tr.winDist += moved
	local span = now - tr.winT
	if span < G.staminaWindow then
		return
	end
	-- a boost (a hit, a Second Chance) is the server's own speed-up: never charged
	local boosted = ((player:GetAttribute("BoostUntil") :: number?) or 0) > serverNow
	local st = stamina[player] or { stamina = H.staminaMax, exhausted = false, sinceSprint = 99 }
	local speed = if boosted then 0 else tr.winDist / span
	stamina[player] = ctx.Rules.guardStamina(st, speed, span, H.walkSpeed * H.speedTolerance, staminaCfg)
	tr.winDist, tr.winT = 0, now
end

-- The movement guard (see the top of this file). Runs every guard.sampleSeconds.
local function guard()
	local now = os.clock()
	local serverNow = Workspace:GetServerTimeNow()
	local Rules = ctx.Rules
	local gateOpen = ctx.Services.ObjectiveService.PoliceIsHere()
	local fieldOpen = ctx.Services.TractorService.IsOpen() -- v4: the field exit lane, beyond the tractor's gap
	for _, p in Players:GetPlayers() do
		local role = HeroService.Role(p)
		local root = HeroService.Root(p)
		if role ~= "Hero" and role ~= "Killer" then
			track[p] = nil
			-- a spectator inside the town goes back to the lobby (an anchored body is a catch the server froze there;
			-- a lobby respawn in flight is on its way out anyway)
			if root and not root.Anchored and not respawning[p] then
				local pos = root.Position
				local char = p.Character
				if char and Rules.offLimits(role, pos.X, pos.Z, G.town, gateOpen) then
					char:PivotTo(ctx.Services.MapService.Layout().lobbySpawn)
				end
			end
			continue
		end
		if not root then
			continue
		end
		local tr = track[p]
		if not tr then
			-- fallback only: every way into these roles (SendToMap, Revive, Become) seeds the track with a server move
			seed(p, root.Position, 0)
			continue
		end
		local grace = (graceUntil[p] or 0) > now
		if root.Anchored then
			-- frozen by the server (Big Mike's head start, a wardrobe): the body is where the server put it. Stamina
			-- neither drains nor refills meanwhile (the client's doesn't either while hidden).
			if not grace then
				tr.pos, tr.t, tr.bank, tr.overSince = root.Position, now, 0, nil
				tr.floorY = math.min(tr.floorY, root.Position.Y)
				tr.winDist, tr.winT = 0, now
				lastGround[p] = root.Position
			end
			continue
		end
		local pos = root.Position
		local imposed, chosen = limitsFor(p, role, serverNow)
		tr.limit, tr.cap, tr.capUntil = Rules.guardLimit(tr.cap, tr.capUntil, imposed, chosen, now, G.capHoldSeconds)
		local moved = flatDist(pos, tr.pos)
		local verdict: string
		if
			Rules.offLimits(role, pos.X, pos.Z, G.town, gateOpen, fieldOpen)
			or (role == "Killer" and pos.Y - tr.floorY > G.killerMaxRise)
		then
			-- out of town or past the closed gate (noclip, or flight over a hedge), or Big Mike risen higher than he can
			-- step (he never jumps: an edited JumpPower, or flying). A fall is fine; only a rise counts.
			verdict = if grace then "ignore" else "snap"
		else
			local s: any
			s, verdict = Rules.guardStep(tr, moved, now, tr.limit, G, grace, tr.cap)
			tr.t, tr.bank, tr.overSince, tr.waryUntil = s.t, s.bank, s.overSince, s.waryUntil
		end
		if verdict == "accept" then
			tr.pos = pos
			tr.floorY = math.min(tr.floorY, pos.Y)
			lastGround[p] = pos
			if role == "Hero" then
				stepStamina(p, tr, moved, now, serverNow)
			end
		elseif verdict == "ignore" then
			tr.t = now -- grace banks no time
		elseif verdict == "snap" then
			if role == "Hero" then
				-- the distance they tried still counts for stamina: a hero snapped back was running too fast, not
				-- resting (else a modified client would refill its stamina copy between snaps)
				stepStamina(p, tr, moved, now, serverNow)
			end
			root.CFrame = CFrame.new(tr.pos) * root.CFrame.Rotation
			root.AssemblyLinearVelocity = Vector3.zero
			tr.t, tr.bank, tr.overSince = now, 0, nil
			snaps[p] = (snaps[p] or 0) + 1
		end
	end
end

-- How often the movement guard has snapped this player back (out-of-town snaps to the lobby are not counted).
function HeroService.GuardSnaps(player: Player): number
	return snaps[player] or 0
end

-- The guard's view of a player, for Studio tests (TestHooks "guard"); times are seconds from now.
function HeroService.GuardInfo(player: Player): { [string]: any }
	local tr = track[player]
	local root = HeroService.Root(player)
	local now = os.clock()
	return {
		trusted = HeroService.TrustedPosition(player),
		body = HeroService.BodyPosition(player),
		live = if root then root.Position else nil,
		anchored = if root then root.Anchored else nil,
		track = if tr then tr.pos else nil,
		limit = if tr then tr.limit else nil,
		bank = if tr then tr.bank else nil,
		grace = (graceUntil[player] or 0) - now,
		over = if tr and tr.overSince then now - tr.overSince else nil,
		wary = if tr and tr.waryUntil then tr.waryUntil - now else nil,
		sampled = if tr then now - tr.t else nil,
		snaps = snaps[player] or 0,
	}
end

function HeroService.Init(c)
	ctx = c
	H = c.Config.hero
	G = c.Config.guard
	staminaCfg = c.Rules.lenientStamina(H, G.staminaSlack)
	killerTop = math.max(table.unpack(c.Config.killer.walkSpeed))
end

function HeroService.Start()
	for _, p in Players:GetPlayers() do
		onPlayerAdded(p)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(p)
		track[p] = nil
		graceUntil[p] = nil
		stamina[p] = nil
		candyFraction[p] = nil
		roundCandy[p] = nil
		shieldUntil[p] = nil
		respawning[p] = nil
		snaps[p] = nil
		task.delay(1, function()
			lastGround[p] = nil
		end)
	end)
	ctx.Services.DataService.OnLoaded(function(player: Player, data: any)
		local ls = Instance.new("Folder")
		ls.Name = "leaderstats"
		for _, name in { "Candy", "Escapes", "Catches" } do
			local v = Instance.new("IntValue")
			v.Name = name
			v.Value = data[string.lower(name)]
			v.Parent = ls
		end
		ls.Parent = player
	end)
	ctx.Services.RemoteGate.On(ctx.Net.ToggleFlashlight, function(player: Player)
		local on = not player:GetAttribute("Flashlight")
		-- only a hero in town switches one on (MapService.IsLit counts it: a spectator must never light Big Mike up);
		-- anyone may switch theirs off
		if on and (player:GetAttribute("Hidden") or HeroService.Role(player) ~= "Hero") then
			HeroService.Refuse(
				player,
				if player:GetAttribute("Hidden")
					then "No light while you're hiding."
					else "Your flashlight works in town, during the night."
			)
			return
		end
		HeroService.SetFlashlight(player, on)
	end, { rate = 4, burst = 4 })
	ctx.Services.RemoteGate.On(ctx.Net.SetWantKiller, function(player: Player, on: unknown)
		if type(on) == "boolean" then
			player:SetAttribute("WantKiller", on)
		end
	end, { rate = 2, burst = 4 })
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= G.sampleSeconds then
			acc = 0
			guard()
		end
	end)
end

return HeroService
