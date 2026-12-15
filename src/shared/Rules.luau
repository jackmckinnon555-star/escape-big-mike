--!strict
-- Rules: pure game math for Escape Big Mike. NO engine calls and NO requires, so the game and the Lune tests
-- share it. Every function is deterministic given its inputs.

local Rules = {}

-- "4:05" style clock. Negative and fractional input is clamped and rounded up (a clock never shows 0 early).
function Rules.formatClock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

-- How many AI Big Mikes hunt a round with this many heroes.
function Rules.killersFor(heroes: number, perKiller: number, maxKillers: number): number
	if heroes <= 0 then
		return 0
	end
	return math.clamp(math.ceil(heroes / perKiller), 1, maxKillers)
end

-- Weighted pick: returns the index of the chosen weight (weights <= 0 never win), or nil if none can.
-- roll is a number in [0, 1).
function Rules.pickWeighted(weights: { number }, roll: number): number?
	local total = 0
	for _, w in weights do
		if w > 0 then
			total += w
		end
	end
	if total <= 0 then
		return nil
	end
	local target = roll * total
	local acc = 0
	local last: number? = nil
	for i, w in weights do
		if w > 0 then
			acc += w
			last = i
			if target < acc then
				return i
			end
		end
	end
	return last
end

-- Killer-turn weight: grows with rounds played as a hero since the player's last turn as Big Mike.
function Rules.killerWeight(roundsSinceKiller: number): number
	return 1 + roundsSinceKiller * roundsSinceKiller
end

-- Dread tier (1-3) for a meter value.
function Rules.dreadTier(meter: number, tierAt: { number }): number
	if meter >= tierAt[2] then
		return 3
	elseif meter >= tierAt[1] then
		return 2
	end
	return 1
end

export type StaminaConfig = {
	staminaMax: number,
	staminaDrainPerSec: number,
	staminaRegenPerSec: number,
	staminaRegenDelay: number,
	staminaRecoverAt: number,
}

export type StaminaState = {
	stamina: number,
	exhausted: boolean, -- ran dry: no sprint until stamina >= staminaRecoverAt
	sinceSprint: number, -- seconds since the last sprinting frame
}

-- Advance stamina by dt. wantSprint = sprint input held; moving = the character is trying to move.
-- Returns the new state and whether the character is sprinting this frame.
function Rules.staminaStep(
	s: StaminaState,
	wantSprint: boolean,
	moving: boolean,
	dt: number,
	cfg: StaminaConfig
): (StaminaState, boolean)
	local stamina, exhausted, since = s.stamina, s.exhausted, s.sinceSprint
	if exhausted and stamina >= cfg.staminaRecoverAt then
		exhausted = false
	end
	local sprinting = wantSprint and moving and not exhausted and stamina > 0
	if sprinting then
		stamina = math.max(0, stamina - cfg.staminaDrainPerSec * dt)
		since = 0
		if stamina <= 0 then
			exhausted = true
		end
	else
		since += dt
		if since >= cfg.staminaRegenDelay then
			stamina = math.min(cfg.staminaMax, stamina + cfg.staminaRegenPerSec * dt)
		end
	end
	return { stamina = stamina, exhausted = exhausted, sinceSprint = since }, sprinting
end

-- Movement guard (HeroService; Config.guard) ---------------------------------------------------------------------
-- Characters are client-owned, so the server checks every sample of where a hero or a player Big Mike says they are
-- against the speed the server gave them, measured from the TRUSTED position (the last sample it accepted).

export type GuardState = {
	t: number, -- the last sample (or a server move): the allowance accrues from here at each sample's limit
	-- studs allowed beyond that: banked by moving slower than the limit (a lag spike's burst spends them), or, while
	-- held, everything accrued since the trusted position
	bank: number,
	overSince: number?, -- first sample of the current run over the allowance
	waryUntil: number, -- no range check trusts the body before this: a burst just spent the bank
}

export type GuardConfig = {
	bankSeconds: number, -- at most this many seconds of the limit can be banked
	overSeconds: number, -- over the allowance this long -> snap
	jump: number, -- this far past the allowance in one sample is a teleport -> snap at once
	nearSlack: number, -- a sample that spends more bank than this is a burst (see guardStep)
}

-- One guard sample. moved = flat studs from the trusted position, limit = studs/s allowed right now.
-- The allowance is a token bucket: limit x the time since the last sample, plus the bank (at most bankSeconds of the
-- limit), so a burst after a lag spike passes while a sustained over-speed never does. Verdicts:
--   "accept" - the sample becomes the trusted position. One that spent more than nearSlack of the bank (a lag
--              spike's catch-up, or a blink the bank covered) leaves the body untrusted for bankSeconds
--              (guardTrusts): the bank can't be cashed in as a blink straight into a slash, a stun or a prompt.
--   "hold"   - keep the old trusted position and let a lag spike catch up: the allowance keeps accruing, each sample
--              at its own limit (never the whole held time at a later, higher one: a limit raised for a moment would
--              otherwise pay out for all of it)
--   "snap"   - put the character back on the trusted position (over for overSeconds, or a jump past `jump`)
--   "ignore" - grace only (just after a server move): a position the client sent before it saw the move. It is
--              never adopted and banks no time, so grace can't be spent on a free move.
-- A server move's settling room (falling onto the spot) is a one-time bank the caller seeds the state with, never a
-- per-sample extra, so it can't be chained into a free move either.
-- room = the limit that sizes the bank (bankSeconds of it), when it isn't `limit`: the server's own limit, not a
-- lower one the player chose (Rules.guardLimit), so a lag spike just as Big Mike starts to stalk keeps what he banked
-- at a walk for the catch-up.
function Rules.guardStep(
	s: GuardState,
	moved: number,
	now: number,
	limit: number,
	cfg: GuardConfig,
	grace: boolean,
	room: number?
): (GuardState, string)
	local fresh = limit * math.max(0, now - s.t)
	local allowance = s.bank + fresh
	if moved <= allowance then
		local bank = math.clamp(allowance - moved, 0, math.max(limit, room or 0) * cfg.bankSeconds)
		local wary = if moved - fresh > cfg.nearSlack then now + cfg.bankSeconds else s.waryUntil
		return { t = now, bank = bank, overSince = nil, waryUntil = wary }, "accept"
	end
	if grace then
		return { t = now, bank = s.bank, overSince = nil, waryUntil = s.waryUntil }, "ignore"
	end
	local since = s.overSince or now
	if moved - allowance > cfg.jump or now - since >= cfg.overSeconds then
		return { t = now, bank = 0, overSince = nil, waryUntil = s.waryUntil }, "snap"
	end
	return { t = now, bank = allowance, overSince = since, waryUntil = s.waryUntil }, "hold"
end

-- Does the guard vouch for a live position `liveMoved` flat studs from the trusted one? Only while it isn't holding
-- or wary of a burst, and only within what the player could have moved since the last sample (plus nearSlack): a
-- live body that ran further (a blink between samples) is not where any range check may measure from.
function Rules.guardTrusts(s: GuardState, liveMoved: number, now: number, limit: number, nearSlack: number): boolean
	return s.overSince == nil and now >= s.waryUntil and liveMoved <= limit * math.max(0, now - s.t) + nearSlack
end

-- Where a range check or a blow measures a guarded body. dx, dz = the live position - the trusted one (flat), y =
-- the live height. The live body counts (the last sample is up to guard.sampleSeconds old: ~2 studs behind a giant
-- closing in at a walk), but no further than the player could have moved since that sample (limit x elapsed; while
-- held, that keeps the body by its trusted position), at a height held to the band its role stands in (band =
-- { low, high }: the street up to a car roof). The guard checks flat speed only, so a body hovering over (or sunk
-- under) the ground is measured where it could stand. Returns the flat offset from the trusted position and the
-- height.
function Rules.guardBody(
	s: GuardState,
	dx: number,
	dz: number,
	y: number,
	now: number,
	limit: number,
	band: { number }
): (number, number, number)
	local d = math.sqrt(dx * dx + dz * dz)
	local budget = limit * math.max(0, now - s.t)
	local k = if d > budget then budget / d else 1
	return dx * k, dz * k, math.clamp(y, band[1], band[2])
end

-- A speed limit that falls only after `hold` seconds at the lower value: a server-side slow-down (a stun, a boost
-- or stamina running out, a Dread tier ending) reaches the client a round trip late, and the character keeps its
-- old speed until then. A rise applies at once. Returns the limit in force and until when a higher one is held.
function Rules.heldLimit(cap: number, capUntil: number, limit: number, now: number, hold: number): (number, number)
	if limit >= cap or now >= capUntil then
		return limit, now + hold
	end
	return cap, capUntil
end

-- The speed limit in force for one guard sample. imposed = the limit the server set (held after a drop: heldLimit);
-- chosen = a lower limit the player picked themselves (Big Mike's Stalk), or nil. A chosen limit applies at once and
-- never touches the hold: if it did, toggling it off for a moment would renew the hold on the faster limit every
-- time, and a modified Big Mike could stalk at a walk forever. (An honest client is a round trip late slowing to
-- Stalk; the stalk limit sits far enough above stalkSpeed for the hold to catch up.) Returns the limit in force and
-- the new held state (cap, capUntil).
function Rules.guardLimit(
	cap: number,
	capUntil: number,
	imposed: number,
	chosen: number?,
	now: number,
	hold: number
): (number, number, number)
	local held, heldUntil = Rules.heldLimit(cap, capUntil, imposed, now, hold)
	return math.min(held, chosen or math.huge), held, heldUntil
end

-- The flat speed (studs/s) the server allows a hero: a sprint while boosted (a hit, a Second Chance) or while their
-- server-side stamina lasts, a walk once it has run dry. Wounds are not counted (the guard errs lenient).
function Rules.heroSpeed(walkSpeed: number, sprintSpeed: number, boosted: boolean, exhausted: boolean): number
	return if boosted or not exhausted then sprintSpeed else walkSpeed
end

-- v4: what a load and a roar do to a hero's speed (`speed`: what they may do otherwise, from heroSpeed on the
-- server or the client's own walk/sprint). Carrying a gas can caps them at walkSpeed x carryFactor (no sprint) unless
-- a boost (a hit) carries them; Big Mike's roar staggers them to roarSlow x whatever they may do.
function Rules.loadedSpeed(
	speed: number,
	walkSpeed: number,
	boosted: boolean,
	carrying: boolean,
	staggered: boolean,
	carryFactor: number,
	roarSlow: number
): number
	local s = speed
	if carrying and not boosted then
		s = math.min(s, walkSpeed * carryFactor)
	end
	if staggered then
		s *= roarSlow
	end
	return s
end

-- The server's copy of the stamina rules, `slack` times more forgiving than the client's: a sprint lasts slack x as
-- long, regen is slack x as fast and starts at once. Lag and rounding can then only make the server more lenient.
function Rules.lenientStamina(cfg: StaminaConfig, slack: number): StaminaConfig
	return {
		staminaMax = cfg.staminaMax,
		staminaDrainPerSec = cfg.staminaDrainPerSec / slack,
		staminaRegenPerSec = cfg.staminaRegenPerSec * slack,
		staminaRegenDelay = 0,
		staminaRecoverAt = cfg.staminaRecoverAt,
	}
end

-- Step the server's stamina copy on the average flat speed the guard saw over dt (the client's own stamina is never
-- trusted). Faster than sprintAbove counts as sprinting, exactly as staminaStep would; a hero who keeps sprinting
-- after running dry gets no regen (a modified client would otherwise refill while it sprints on).
function Rules.guardStamina(
	s: StaminaState,
	speed: number,
	dt: number,
	sprintAbove: number,
	cfg: StaminaConfig
): StaminaState
	local sprinting = speed > sprintAbove
	if sprinting and s.exhausted and s.stamina < cfg.staminaRecoverAt then
		return { stamina = s.stamina, exhausted = true, sinceSprint = 0 }
	end
	return (Rules.staminaStep(s, sprinting, sprinting, dt, cfg))
end

export type Box = { minX: number, maxX: number, minZ: number, maxZ: number }
export type TownBounds = { minX: number, maxX: number, minZ: number, maxZ: number, gateZ: number, field: Box? }

-- Is a player with this role somewhere they may not be? The town box is the town inside its hedges plus the exit
-- road beyond the gate (z < gateZ); gateOpen = the police are here. v4: fieldOpen = the old tractor broke through
-- the west hedge, opening the lane beyond it (b.field) to heroes.
--   - Heroes and Big Mike: anywhere outside the box, and beyond the gate while it is shut. Nobody walks through the
--     closed gate or an 18-stud hedge, so a body there came by noclip or flight (waiting on the exit road to escape
--     the moment the police arrive). A hero may stand in the open field lane; Big Mike never.
--   - Anyone else (Lobby, Caught): anywhere inside the box. An Escaped hero may stay on the exit road they just
--     left by, until their lobby respawn.
function Rules.offLimits(
	role: string,
	x: number,
	z: number,
	b: TownBounds,
	gateOpen: boolean,
	fieldOpen: boolean?
): boolean
	local inBox = x >= b.minX and x <= b.maxX and z >= b.minZ and z <= b.maxZ
	if role == "Hero" and fieldOpen and b.field then
		local f = b.field
		if x >= f.minX and x <= f.maxX and z >= f.minZ and z <= f.maxZ then
			return false
		end
	end
	if role == "Hero" or role == "Killer" then
		return not inBox or (z < b.gateZ and not gateOpen)
	end
	if not inBox then
		return false -- the lobby (or the empty field round the town)
	end
	return not (role == "Escaped" and z < b.gateZ)
end

-- Clock left after the police arrive: clamp what is left into [minSeconds, maxSeconds].
function Rules.policeSeconds(remaining: number, minSeconds: number, maxSeconds: number): number
	return math.clamp(remaining, minSeconds, maxSeconds)
end

export type Spot = { house: number }

-- Pick n spot indices, at most one per house while houses last, using rand(m) -> integer in [1, m].
-- Falls back to reusing houses only when there are fewer distinct houses than n.
function Rules.pickSpots(spots: { Spot }, n: number, rand: (number) -> number): { number }
	local order = table.create(#spots, 0)
	for i = 1, #spots do
		order[i] = i
	end
	for i = #order, 2, -1 do -- Fisher-Yates
		local j = rand(i)
		order[i], order[j] = order[j], order[i]
	end
	local picked: { number } = {}
	local usedHouse: { [number]: boolean } = {}
	for _, idx in order do
		if #picked >= n then
			break
		end
		local h = spots[idx].house
		if not usedHouse[h] then
			usedHouse[h] = true
			table.insert(picked, idx)
		end
	end
	if #picked < n then
		local taken: { [number]: boolean } = {}
		for _, idx in picked do
			taken[idx] = true
		end
		for _, idx in order do
			if #picked >= n then
				break
			end
			if not taken[idx] then
				taken[idx] = true
				table.insert(picked, idx)
			end
		end
	end
	return picked
end

-- Is a point in front of the viewer and in range? (No occlusion test: the caller raycasts.)
-- d* = target - eye, l* = the viewer's unit look vector.
function Rules.inView(
	dx: number,
	dy: number,
	dz: number,
	lx: number,
	ly: number,
	lz: number,
	range: number,
	closeAwareness: number,
	fovDot: number
): boolean
	local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
	if dist > range then
		return false
	end
	if dist <= closeAwareness then
		return true
	end
	return (dx * lx + dy * ly + dz * lz) / dist >= fovDot
end

export type Tally = {
	heroesEscaped: number,
	heroesCaught: number,
	rescued: number,
	residentsCaught: number,
}

-- Who won the night: the Heroes if they saved at least as many people (escaped heroes + rescued townsfolk)
-- as Big Mike caught (heroes + townsfolk), otherwise Big Mike.
function Rules.winner(t: Tally): string
	local saved = t.heroesEscaped + t.rescued
	local lost = t.heroesCaught + t.residentsCaught
	return if saved >= lost then "Heroes" else "BigMike"
end

-- Townsfolk (ResidentService; Config.residents / Config.specials) ------------------------------------------------
-- Every rescuable townsperson raises the bar to win (the caught and the abandoned count as lost), is prey for Big
-- Mike and another screamer, so the town's size follows the heroes who have to save it.

export type TownsfolkConfig = {
	countByHeroes: { number }, -- [h] = townsfolk for h heroes; past the end, the last entry
	maxPeople: number, -- heroes + townsfolk never exceed this (the Sense highlight cap)
}

-- The distinct homes among these spots: pickSpots puts at most one townsperson in each while they last.
function Rules.homesIn(spots: { Spot }): number
	local seen: { [number]: boolean } = {}
	local n = 0
	for _, s in spots do
		if not seen[s.house] then
			seen[s.house] = true
			n += 1
		end
	end
	return n
end

-- Rescuable townsfolk tonight for this many heroes: countByHeroes[heroes] (a hero-less test night gets the first
-- entry, a crowd the last), at most one per distinct home (`homes`; nil = no cap) and at most maxPeople - heroes: a
-- player Big Mike's Sense highlights every hero and townsperson in range, and Roblox draws only 31 Highlights.
function Rules.residentsFor(heroes: number, cfg: TownsfolkConfig, homes: number?): number
	local list = cfg.countByHeroes
	if #list == 0 then
		return 0
	end
	local h = math.max(0, math.floor(heroes))
	local n = math.min(list[math.clamp(h, 1, #list)], cfg.maxPeople - h)
	if homes then
		n = math.min(n, homes)
	end
	return math.max(0, n)
end

-- Specials among tonight's n townsfolk: `count`, or `bigCount` on a big-town night (n >= bigTownAt), never more
-- than n. (SpecialsLogic.assign also caps them by the roles there are.)
function Rules.specialsFor(n: number, bigTownAt: number, count: number, bigCount: number): number
	return math.max(0, math.min(n, if n >= bigTownAt then bigCount else count))
end

-- Townsfolk one hero may lead at once tonight: `base` (Config.hero.maxFollowers), or `big` on a big-town night
-- (n >= bigTownAt): with 10-12 to save in a 6-minute night, two per escort trip can't reach the win. A solo hero
-- (heroes <= 1; nil = not given) leads `big` too: alone they need 4 of 8, and two trips of two would leave no slack
-- to lose a single follower on the way (caught, or lost past the follow range) without a third trip.
function Rules.maxFollowersFor(n: number, bigTownAt: number, base: number, big: number, heroes: number?): number
	return if n >= bigTownAt or (heroes ~= nil and heroes <= 1) then big else base
end

-- What a special's perk can do right now: the line under their name (ResidentService's nameplate, "SHERIFF · FREEZE
-- READY") and the model attribute Perk. used = spent for tonight (the Sheriff's FREEZE) or pointless now (the
-- Mayor's call once the police are on their way); readyIn = seconds until it works again (the Nurse's patch-up
-- cooldown; 0 = ready, rounded up). "" for a role without a perk line.
function Rules.perkState(role: string, used: boolean, readyIn: number): string
	if role == "Sheriff" then
		return if used then "FREEZE USED" else "FREEZE READY"
	elseif role == "Nurse" then
		local s = math.ceil(readyIn)
		return if s > 0 then `READY IN {s}s` else "HEALS YOU"
	elseif role == "Mayor" then
		return if used then "POLICE ON THE WAY" else "CALLS THE POLICE"
	end
	return ""
end

-- Dr. Theo Ashby (AshbyService; Config.ashby) -----------------------------------------------------------------------

export type SedationConfig = { sedationMax: number, nearRate: number, perDart: number, decay: number }

-- Big Mike's sedation meter over dt seconds: it fills while Ashby is close with nothing solid between (near), else
-- wears off. Clamped to 0..sedationMax.
function Rules.sedationStep(meter: number, dt: number, near: boolean, cfg: SedationConfig): number
	local rate = if near then cfg.nearRate else -cfg.decay
	return math.clamp(meter + rate * dt, 0, cfg.sedationMax)
end

-- A dart that hits adds perDart (clamped).
function Rules.sedationHit(meter: number, cfg: SedationConfig): number
	return math.clamp(meter + cfg.perDart, 0, cfg.sedationMax)
end

export type DartConfig = { dartRange: number, dartAngle: number, dartRadius: number }

-- Does a dart aimed from Ashby's eye at an aim point hit Big Mike? a* = aim point - eye, l* = the flat way Ashby's
-- body faces (need not be unit), t* = Big Mike's body - eye. The aim may be at most dartAngle (flat) off the facing;
-- Big Mike must lie ahead along the aim ray, within dartRange, and within dartRadius of the ray. (No occlusion test:
-- the caller raycasts.)
function Rules.dartHits(
	ax: number,
	ay: number,
	az: number,
	lx: number,
	lz: number,
	tx: number,
	ty: number,
	tz: number,
	cfg: DartConfig
): boolean
	local alen = math.sqrt(ax * ax + ay * ay + az * az)
	local aflat = math.sqrt(ax * ax + az * az)
	local llen = math.sqrt(lx * lx + lz * lz)
	if alen < 1e-3 or aflat < 1e-3 or llen < 1e-3 then
		return false
	end
	if (ax * lx + az * lz) / (aflat * llen) < math.cos(math.rad(cfg.dartAngle)) then
		return false
	end
	local ux, uy, uz = ax / alen, ay / alen, az / alen
	local along = tx * ux + ty * uy + tz * uz
	if along <= 0 or along > cfg.dartRange then
		return false
	end
	local px, py, pz = tx - ux * along, ty - uy * along, tz - uz * along
	return math.sqrt(px * px + py * py + pz * pz) <= cfg.dartRadius
end

-- One caught hero, in the order Big Mike caught them tonight. caught = still in the server and still caught (not
-- escaped, not back in town); usedChance = took a Second Chance tonight; offerOpen = deciding on one right now.
export type AshbyCandidate = { caught: boolean, usedChance: boolean, offerOpen: boolean }

-- Who returns as Dr. Ashby once a radio call is made: the earliest-caught hero who is still caught and never took a
-- Second Chance tonight. If that hero is still deciding on a paid Second Chance, wait (never take a revive away from
-- someone mid-decision): returns nil, true. Nil, false = nobody yet (the next hero caught returns).
function Rules.ashbyPick(order: { AshbyCandidate }): (number?, boolean)
	for i, c in order do
		if c.caught and not c.usedChance then
			if c.offerOpen then
				return nil, true
			end
			return i, false
		end
	end
	return nil, false
end

return Rules
