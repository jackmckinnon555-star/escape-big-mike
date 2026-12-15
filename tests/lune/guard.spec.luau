--!strict
-- Lune unit tests for the movement guard's pure rules in src/shared/Rules.luau (guardStep, guardTrusts, guardBody,
-- heldLimit, guardLimit, heroSpeed, lenientStamina, guardStamina, offLimits) and Config.guard (engine-free). A small
-- harness runs exactly the per-sample logic HeroService.guard runs, against simulated clients - honest ones with
-- replication lag and stalls, and modified ones - on positions along one street (the guard measures flat distance).
-- Run: lune run tests/lune/guard.spec.luau
local process = require("@lune/process")
local Rules = require("../../src/shared/Rules")
local Config: any = require("../../src/shared/Config")

local failures, count = 0, 0
local function check(name: string, cond: boolean, detail: string?)
	count += 1
	if not cond then
		failures += 1
		print(`FAIL {name}{if detail then " :: " .. detail else ""}`)
	end
end

math.randomseed(20261014) -- deterministic replication jitter

local G = Config.guard
local H = Config.hero
local K = Config.killer
local lenient = Rules.lenientStamina(H, G.staminaSlack)
local SPRINT_ABOVE = H.walkSpeed * H.speedTolerance
local DT = 1 / 60 -- one client frame

local function limitOf(speed: number): number
	return speed * H.speedTolerance + G.slack
end

-- The server's track of one player, as HeroService keeps it (minus the engine).
type Sim = {
	pos: number, -- the trusted position along the street
	guard: Rules.GuardState,
	limit: number,
	cap: number,
	capUntil: number,
	st: Rules.StaminaState, -- a hero's server-side stamina copy
	winDist: number,
	winT: number,
	snaps: number,
	holds: number,
	untrusted: number, -- samples after which no range check would trust the body
	firstSnap: number?,
	everExhausted: boolean,
}

local function newSim(at: number, now: number): Sim
	return {
		pos = at,
		guard = { t = now, bank = 0, overSince = nil, waryUntil = 0 },
		limit = 0,
		cap = 0,
		capUntil = 0,
		st = { stamina = H.staminaMax, exhausted = false, sinceSprint = 99 },
		winDist = 0,
		winT = now,
		snaps = 0,
		holds = 0,
		untrusted = 0,
		firstSnap = nil,
		everExhausted = false,
	}
end

-- Big Mike's speeds as KillerPlayerService.SpeedCap gives them: the server's own, and Stalk's (nil while he walks).
type Speeds = { imposed: number, chosen: number? }

-- One guard sample, exactly as HeroService.guard runs it. expected = Big Mike's speeds; nil = a hero, whose speed
-- comes from the server's stamina copy.
local function sample(
	sim: Sim,
	live: number,
	now: number,
	expected: Speeds?,
	grace: boolean?,
	boosted: boolean?
): string
	local imposed = if expected
		then expected.imposed
		else Rules.heroSpeed(H.walkSpeed, H.sprintSpeed, boosted == true, sim.st.exhausted)
	local chosen = if expected and expected.chosen then limitOf(expected.chosen) else nil
	sim.limit, sim.cap, sim.capUntil =
		Rules.guardLimit(sim.cap, sim.capUntil, limitOf(imposed), chosen, now, G.capHoldSeconds)
	local moved = math.abs(live - sim.pos)
	local s, verdict = Rules.guardStep(sim.guard, moved, now, sim.limit, G, grace == true, sim.cap)
	sim.guard = s
	-- a hero's accepted (or snapped: they were running, not resting) movement feeds the stamina window
	if expected == nil and (verdict == "accept" or verdict == "snap") then
		sim.winDist += moved
		local span = now - sim.winT
		if span >= G.staminaWindow then
			local seen = if boosted then 0 else sim.winDist / span
			sim.st = Rules.guardStamina(sim.st, seen, span, SPRINT_ABOVE, lenient)
			sim.winDist, sim.winT = 0, now
			sim.everExhausted = sim.everExhausted or sim.st.exhausted
		end
	end
	if verdict == "accept" then
		sim.pos = live
	elseif verdict == "hold" then
		sim.holds += 1
	elseif verdict == "snap" then
		sim.snaps += 1
		sim.firstSnap = sim.firstSnap or now
	end
	if not Rules.guardTrusts(sim.guard, math.abs(live - sim.pos), now, sim.limit, G.nearSlack) then
		sim.untrusted += 1
	end
	return verdict
end

type Frame = { t: number, x: number }

-- Play a client against the guard for `seconds`. move(t, x, dt) -> the client's next position (one frame).
-- The server samples every guard.sampleSeconds and sees the client 80-200 ms late (never back in time); during a
-- stall ({from, to}) nothing new arrives, then it all lands at once. A snap puts the client back on the trusted
-- position, while its older positions are still on their way (as on a real server).
-- expected(t) = Big Mike's server speeds at t (nil = a hero). Returns the trusted position at `mark`, if given.
local function play(
	sim: Sim,
	seconds: number,
	move: (number, number, number) -> number,
	expected: ((number) -> Speeds)?,
	stalls: { { number } }?,
	mark: number?
): number?
	local frames: { Frame } = { { t = 0, x = sim.pos } }
	local x = sim.pos
	local t = 0
	local nextSample = G.sampleSeconds
	local seenT = 0
	local marked: number? = nil
	while t < seconds do
		t += DT
		x = move(t, x, DT)
		table.insert(frames, { t = t, x = x })
		if t >= nextSample then
			nextSample += G.sampleSeconds
			local stalled = false
			for _, s in stalls or {} do
				if t >= s[1] and t < s[2] then
					stalled = true
				end
			end
			if not stalled then
				seenT = math.max(seenT, t - (0.08 + math.random() * 0.12))
			end
			local seen = frames[1].x
			for i = #frames, 1, -1 do
				if frames[i].t <= seenT then
					seen = frames[i].x
					break
				end
			end
			if sample(sim, seen, t, if expected then expected(t) else nil) == "snap" then
				x = sim.pos
			end
			if mark and not marked and t >= mark then
				marked = sim.pos
			end
		end
	end
	return marked
end

-- an honest hero holding sprint the whole time: client stamina (Controls) decides sprint or walk
local function honestHero(): (number, number, number) -> number
	local st: Rules.StaminaState = { stamina = H.staminaMax, exhausted = false, sinceSprint = 99 }
	return function(_t: number, x: number, dt: number): number
		local sprinting
		st, sprinting = Rules.staminaStep(st, true, true, dt, H)
		return x + (if sprinting then H.sprintSpeed else H.walkSpeed) * dt
	end
end

local function steady(speed: number): (number, number, number) -> number
	return function(_t: number, x: number, dt: number): number
		return x + speed * dt
	end
end

local STALLS = { { 4, 4.6 }, { 9.3, 10.1 }, { 15, 15.5 }, { 21.2, 22 }, { 26, 26.4 } }

-- guardStep: the token bucket ------------------------------------------------------------------------------------
do
	local lim = limitOf(H.sprintSpeed)
	local s0: Rules.GuardState = { t = 0, bank = 0, overSince = nil, waryUntil = 0 }
	local s1, v1 = Rules.guardStep(s0, lim * 0.1, 0.1, lim, G, false)
	check("at the limit: accepted", v1 == "accept")
	check("at the limit: nothing banked", s1.bank == 0, tostring(s1.bank))
	local _, v2 = Rules.guardStep(s0, lim * 0.1 + 1, 0.1, lim, G, false)
	check("just over the limit: held, not snapped", v2 == "hold")
	local _, v3 = Rules.guardStep(s0, lim * 0.1 + G.jump + 1, 0.1, lim, G, false)
	check("a teleport: snapped at once", v3 == "snap")
	-- standing still banks at most bankSeconds of the limit
	local s: Rules.GuardState = s0
	for i = 1, 30 do
		s = Rules.guardStep(s, 0, i * 0.1, lim, G, false)
	end
	check("standing banks up to bankSeconds", math.abs(s.bank - lim * G.bankSeconds) < 1e-6, tostring(s.bank))
	local sb, vb = Rules.guardStep(s, lim * (G.bankSeconds + 0.1) - 0.01, 3.1, lim, G, false)
	check("a burst within the bank passes (a lag spike)", vb == "accept")
	check(
		"...but no range check trusts it for bankSeconds",
		not Rules.guardTrusts(sb, 0, 3.1 + G.bankSeconds - 0.01, lim, G.nearSlack)
			and Rules.guardTrusts(sb, 0, 3.1 + G.bankSeconds, lim, G.nearSlack)
	)
	local sj = Rules.guardStep(s, lim * 0.1 + G.nearSlack - 0.01, 3.1, lim, G, false)
	check(
		"spending no more bank than nearSlack (jitter) stays trusted",
		Rules.guardTrusts(sj, 0, 3.1, lim, G.nearSlack)
	)
	local _, vc = Rules.guardStep(s, lim * (G.bankSeconds + 0.1) + 1, 3.1, lim, G, false)
	check("more than the bank does not", vc ~= "accept")
	-- held too long -> snap
	local h: Rules.GuardState = s0
	local verdict = ""
	local tt = 0
	repeat
		tt += 0.1
		h, verdict = Rules.guardStep(h, lim * tt + 5, tt, lim, G, false) -- always 5 studs ahead of the allowance
	until verdict ~= "hold" or tt > 5
	check("over the allowance: snapped after overSeconds", verdict == "snap" and tt >= G.overSeconds, tostring(tt))
	check("a snap clears the bank", h.bank == 0 and h.overSince == nil)
	-- a hold accrues each sample at its own limit: a limit raised for a moment pays out for that moment only (Stalk
	-- switched off for one sample must not pay the walk's limit for the whole hold)
	local hs: Rules.GuardState = s0
	for i = 1, 5 do
		hs = Rules.guardStep(hs, 6, i * 0.1, 10, G, false) -- held: 0.5 s at 10 studs/s accrues 5 studs
	end
	local _, vr = Rules.guardStep(hs, 5 + 30 * 0.1 + 0.5, 0.6, 30, G, false)
	check("a hold pays each sample at its own limit", vr == "hold", vr)
	local _, va = Rules.guardStep(hs, 5 + 30 * 0.1 - 0.01, 0.6, 30, G, false)
	check("...and the raised limit for its own sample", va == "accept", va)
	-- grace (a server move seeds the bank with graceSlack, as HeroService does): far samples are ignored - never
	-- adopted, no time banked - and the settling room is spent once, not per sample
	local seeded: Rules.GuardState = { t = 0, bank = G.graceSlack, overSince = nil, waryUntil = 0 }
	local g, vg = Rules.guardStep(seeded, 80, 0.5, lim, G, true)
	check("grace: a stale far sample is ignored", vg == "ignore")
	check("grace: ignoring banks no time", g.t == 0.5 and g.bank == G.graceSlack)
	local g2, vg2 = Rules.guardStep(g, lim * 0.1 + G.graceSlack - 0.1, 0.6, lim, G, true)
	check("grace: settling room", vg2 == "accept")
	local _, vg3 = Rules.guardStep(g2, lim * 0.1 + G.graceSlack - 0.1, 0.7, lim, G, true)
	check("grace: the settling room is spent once", vg3 ~= "accept")
	local _, vg4 = Rules.guardStep(g2, lim * 0.1 + G.graceSlack - 0.1, 0.7, lim, G, false)
	check("outside grace an over-allowance sample is held, not ignored", vg4 == "hold")
end

-- guardTrusts: a blink between samples is never a place to measure from
do
	local lim = limitOf(H.sprintSpeed)
	local s: Rules.GuardState = { t = 10, bank = 5, overSince = nil, waryUntil = 0 }
	check("live body where it could be: trusted", Rules.guardTrusts(s, lim * 0.05 + 1, 10.05, lim, G.nearSlack))
	check("blinked 15 studs between samples: not trusted", not Rules.guardTrusts(s, 15, 10.05, lim, G.nearSlack))
	check("the bank never vouches for a blink", not Rules.guardTrusts(s, lim * 0.05 + G.nearSlack + 1, 10.05, lim, 3))
	check(
		"held over the limit: not trusted",
		not Rules.guardTrusts({ t = 10, bank = 0, overSince = 9.9, waryUntil = 0 }, 0, 10, lim, 3)
	)
	check(
		"wary of a burst: not trusted",
		not Rules.guardTrusts({ t = 10, bank = 0, overSince = nil, waryUntil = 10.2 }, 0, 10.1, lim, 3)
	)
	check("blink range is small", G.nearSlack + limitOf(H.sprintSpeed) * G.sampleSeconds < K.attackRange)
end

-- guardBody: range checks measure the live body, kept within what the player could have moved since the sample, at
-- a height held to its role's band
do
	local s: Rules.GuardState = { t = 10, bank = 0, overSince = nil, waryUntil = 0 }
	local lim = limitOf(K.walkSpeed[1])
	local dx, dz, y = Rules.guardBody(s, 1, 0, 6.6, 10.1, lim, G.rootY.Killer)
	check("honest body: the live position counts", dx == 1 and dz == 0 and y == 6.6)
	local bx, bz = Rules.guardBody(s, 6, 8, 6.6, 10.1, lim, G.rootY.Killer)
	local reach = math.sqrt(bx * bx + bz * bz)
	check(
		"run ahead: held to limit x elapsed, in the same direction",
		math.abs(reach - lim * 0.1) < 1e-9 and math.abs(bx / bz - 6 / 8) < 1e-9,
		tostring(reach)
	)
	local zx, zz = Rules.guardBody(s, 3, 4, 6.6, 10, lim, G.rootY.Killer)
	check("no time since the sample: the trusted position", zx == 0 and zz == 0)
	local _, _, hover = Rules.guardBody(s, 0, 0, 15, 10.05, limitOf(H.sprintSpeed), G.rootY.Hero)
	local _, _, sunk = Rules.guardBody(s, 0, 0, -1.5, 10.05, limitOf(H.sprintSpeed), G.rootY.Hero)
	-- the player Big Mike's slash needs |dY| < 8 and the AI's < 7 from his root (~6.6), a weapon stun < 6
	check("a hovering hero is struck where a hero can stand", math.abs(hover - 6.6) < 6, tostring(hover))
	check("a sunken hero too", math.abs(sunk - 6.6) < 6, tostring(sunk))
	check("a hero on a car roof (root ~8.8) keeps their height", G.rootY.Hero[2] >= 8.8)
	check("a hero on the street (root ~2.5-3.3) keeps theirs", G.rootY.Hero[1] <= 2.5)
	check(
		"Big Mike on the street (~6.6) or a car roof (~12.1) keeps his",
		G.rootY.Killer[1] <= 6.4 and G.rootY.Killer[2] >= 12.1
	)
	-- a giant closing in at a walk, slashing a hero just inside his reach: whatever the age of the guard's last
	-- sample (it runs every sampleSeconds on a 60 Hz Heartbeat), his measured origin is his live body
	local inReach = true
	for tier = 1, 3 do
		local w = K.walkSpeed[tier]
		for age = 0, G.sampleSeconds + 1 / 60, 0.005 do
			local ox = Rules.guardBody(s, w * age, 0, 6.6, 10 + age, limitOf(w), G.rootY.Killer)
			local live = w * age
			local origin = ox
			local d = (live + K.attackRange - 0.1) - origin -- the hero stands attackRange - 0.1 ahead of his live root
			inReach = inReach and d <= K.attackRange and Rules.guardTrusts(s, live, 10 + age, limitOf(w), G.nearSlack)
		end
	end
	check("slash at full walk: in reach at any sample age", inReach)
end

-- heldLimit: drops wait, rises don't
do
	local cap, untilT = Rules.heldLimit(0, 0, 20, 0, 1)
	check("first limit applies", cap == 20 and untilT == 1)
	cap, untilT = Rules.heldLimit(cap, untilT, 2, 0.5, 1)
	check("a drop is held", cap == 20)
	cap, untilT = Rules.heldLimit(cap, untilT, 2, 1.0, 1)
	check("...then applies", cap == 2)
	cap = Rules.heldLimit(cap, untilT, 30, 1.1, 1)
	check("a rise applies at once", cap == 30)
end

-- guardLimit: a limit the player chose (Stalk) applies at once and never renews the server's hold
do
	local limit, cap, untilT = Rules.guardLimit(0, 0, 20, nil, 0, 1)
	check("no choice: the server's limit", limit == 20 and cap == 20)
	limit, cap, untilT = Rules.guardLimit(cap, untilT, 20, 12, 0.5, 1)
	check("stalking: the chosen limit at once", limit == 12 and cap == 20)
	limit, cap, untilT = Rules.guardLimit(cap, untilT, 2, nil, 0.6, 1)
	check("a server drop (a stun) is still held", limit == 20 and untilT == 1.5)
	limit = Rules.guardLimit(cap, untilT, 2, 12, 0.7, 1)
	check("...and a choice below it still applies", limit == 12)
	limit = Rules.guardLimit(cap, untilT, 2, nil, 1.5, 1)
	check("...until the hold ends", limit == 2)
end

-- heroSpeed / lenientStamina / guardStamina
check("hero: sprint while stamina lasts", Rules.heroSpeed(12, 21, false, false) == 21)
check("hero: walk once dry", Rules.heroSpeed(12, 21, false, true) == 12)
check("hero: a boost sprints even when dry", Rules.heroSpeed(12, 21, true, true) == 21)
-- v4 loadedSpeed: a gas can caps at walk x carryFactor (no sprint) unless boosted; a roar's stagger scales it
check("v4: nothing held, no roar: unchanged", Rules.loadedSpeed(21, 12, false, false, false, 0.8, 0.5) == 21)
check(
	"v4: a gas can caps a sprint at a slow walk",
	math.abs(Rules.loadedSpeed(21, 12, false, true, false, 0.8, 0.5) - 9.6) < 1e-6
)
check("v4: a gas can never speeds a slower hero", Rules.loadedSpeed(6, 12, false, true, false, 0.8, 0.5) == 6)
check("v4: a boost (a hit) runs even with a gas can", Rules.loadedSpeed(21, 12, true, true, false, 0.8, 0.5) == 21)
check("v4: a stagger halves a walk", Rules.loadedSpeed(12, 12, false, false, true, 0.8, 0.5) == 6)
check("v4: a stagger stacks on a carry", math.abs(Rules.loadedSpeed(21, 12, false, true, true, 0.8, 0.5) - 4.8) < 1e-6)
check(
	"v4: Config carry/roar factors slow (0..1)",
	Config.tractor.carryFactor > 0
		and Config.tractor.carryFactor < 1
		and Config.killer.roarSlow > 0
		and Config.killer.roarSlow < 1
)
check("lenient drains slower", lenient.staminaDrainPerSec < H.staminaDrainPerSec)
check(
	"lenient regens faster, at once",
	lenient.staminaRegenPerSec > H.staminaRegenPerSec and lenient.staminaRegenDelay == 0
)
check("lenient keeps the recovery point", lenient.staminaRecoverAt == H.staminaRecoverAt)
do
	local dry: Rules.StaminaState = { stamina = 5, exhausted = true, sinceSprint = 0 }
	local still = Rules.guardStamina(dry, H.sprintSpeed, 0.5, SPRINT_ABOVE, lenient)
	check("dry and still sprinting: no regen", still.stamina == 5 and still.exhausted)
	local walking = Rules.guardStamina(dry, H.walkSpeed, 0.5, SPRINT_ABOVE, lenient)
	check("dry and walking: regen", walking.stamina > 5)
	local full: Rules.StaminaState = { stamina = 100, exhausted = false, sinceSprint = 99 }
	check(
		"a wounded sprint counts",
		Rules.guardStamina(full, H.sprintSpeed * H.woundedFactor, 0.5, SPRINT_ABOVE, lenient).stamina < 100
	)
	check("a walk never counts", Rules.guardStamina(full, H.walkSpeed, 0.5, SPRINT_ABOVE, lenient).stamina == 100)
end

-- offLimits: spectators stay out of town; heroes and Big Mike stay in it, and off the exit road until the police
-- arrive
do
	local B = G.town
	check("lobby in the lobby", not Rules.offLimits("Lobby", 0, 238, B, false))
	check("lobby at the hero spawn", Rules.offLimits("Lobby", 0, 133, B, false))
	check("lobby on the exit road", Rules.offLimits("Lobby", 0, -228, B, true))
	check("lobby outside the town", not Rules.offLimits("Lobby", 300, 0, B, false))
	check("caught (unfrozen) in town", Rules.offLimits("Caught", -40, 10, B, false))
	check("escaped on the exit road", not Rules.offLimits("Escaped", 0, -228, B, true))
	check("escaped back in town", Rules.offLimits("Escaped", 0, -100, B, true))
	check(
		"heroes and Big Mike anywhere in town",
		not Rules.offLimits("Hero", 0, 0, B, false)
			and not Rules.offLimits("Killer", 0, 0, B, false)
			and not Rules.offLimits("Hero", 170, -170, B, false)
	)
	-- the closed gate's bars are at z -183 (0.6 thick): a hero pressed against them stands at z > -182.3
	check("a hero at the closed gate", not Rules.offLimits("Hero", 0, -182.2, B, false))
	check("a hero through the closed gate (noclip)", Rules.offLimits("Hero", 0, -184, B, false))
	check("a hero waiting in the exit zone before the police", Rules.offLimits("Hero", 0, -228, B, false))
	check("Big Mike through the closed gate", Rules.offLimits("Killer", 0, -200, B, false))
	check("a hero on the exit road once the gate is open", not Rules.offLimits("Hero", 0, -228, B, true))
	check(
		"a hero (or Big Mike) out of town, over a hedge",
		Rules.offLimits("Hero", 200, 0, B, true)
			and Rules.offLimits("Hero", 0, 238, B, true)
			and Rules.offLimits("Killer", -190, 40, B, false)
	)
	check("hero spawns in the box", B.minZ < 128 and 138 < B.maxZ)
	check("lobby spawn outside the box", 238 > B.maxZ)
	check("escape zone beyond the gate", -228 + 22 < B.gateZ and -228 - 22 > B.minZ)
	-- v4: the field lane beyond the west hedge's tractor gap (x -214..-186, z -156..-132)
	check("v4: a hero in the field lane while the hedge stands", Rules.offLimits("Hero", -200, -144, B, false, false))
	check(
		"v4: a hero in the field lane once the tractor is through",
		not Rules.offLimits("Hero", -200, -144, B, false, true)
	)
	check("v4: an open field lane never lets Big Mike out", Rules.offLimits("Killer", -200, -144, B, true, true))
	check("v4: the field lane is no way round the hedge", Rules.offLimits("Hero", -200, -100, B, false, true))
	check("v4: the lane opens nothing else (the closed gate)", Rules.offLimits("Hero", 0, -228, B, false, true))
	check("v4: an escaped hero may stand in the lane", not Rules.offLimits("Escaped", -200, -144, B, false, true))
	check("v4: the lane sits outside the box, against the west hedge", B.field ~= nil and B.field.maxX <= B.minX)
end

-- config sanity
check("sampled often", G.sampleSeconds <= 0.1)
check("a stock jump fails the rise check", 50 * 50 / (2 * 196.2) > G.killerMaxRise)
check("no hedge is low enough to climb", G.killerMaxRise < 12)
check("grace covers a round trip", G.graceSeconds >= 1)

-- simulations ----------------------------------------------------------------------------------------------------

-- an honest hero sprinting on and off for 30 s, with replication jitter and five lag spikes: never rubber-banded,
-- and the server's lenient stamina copy never runs dry before the client's
do
	local sim = newSim(0, 0)
	play(sim, 30, honestHero(), nil, STALLS)
	check("honest sprinter: never snapped", sim.snaps == 0, `snaps {sim.snaps}, holds {sim.holds}`)
	check("honest sprinter: server stamina never dry", not sim.everExhausted)
	-- each lag spike's catch-up is untrusted a moment (held, then wary of the burst): the prompt waits, nothing more
	check("honest sprinter: trusted through all but the lag spikes", sim.untrusted < 300 * 0.25, `{sim.untrusted}/300`)
	-- with jitter alone (no spikes) every range check trusts them
	local smooth = newSim(0, 0)
	play(smooth, 30, honestHero(), nil)
	check("honest sprinter, jitter only: always trusted", smooth.untrusted == 0, `{smooth.untrusted} untrusted`)
end

-- an honest walker with the same lag
do
	local sim = newSim(0, 0)
	play(sim, 30, steady(H.walkSpeed), nil, STALLS)
	check("honest walker: never snapped", sim.snaps == 0, `snaps {sim.snaps}`)
	check("honest walker: stamina untouched", sim.st.stamina >= H.staminaMax - 15, tostring(sim.st.stamina))
	local smooth = newSim(0, 0)
	play(smooth, 30, steady(H.walkSpeed), nil)
	check("honest walker, jitter only: always trusted", smooth.untrusted == 0, `{smooth.untrusted} untrusted`)
end

-- the bank (time spent slower than the limit) passes a lag spike's burst, but cashed in as a blink it is no place to
-- measure from: a giant walking up, then blinking the bank forward just as he slashes, finds nobody in reach through
-- the wind-up; a hero sprinting up, then blinking at Big Mike with a bat, stuns nobody
do
	local function blink(speed: number, expected: Speeds?, windUp: number): (string, boolean)
		local sim = newSim(0, 0)
		local x = 0
		for i = 1, 20 do -- 2 s at full speed: the bank fills with the tolerance's unused room
			x += speed * 0.1
			sample(sim, x, i * 0.1, expected)
		end
		x += speed * 0.1 + sim.guard.bank - 0.01 -- one sample's run plus the whole bank, at once
		local verdict = sample(sim, x, 2.1, expected)
		-- he walks on through the wind-up; a range check may come at any moment, between samples too
		local trusted = Rules.guardTrusts(sim.guard, 0, 2.1, sim.limit, G.nearSlack)
		for i = 1, math.floor(windUp / 0.05 + 1e-6) do
			local tt = 2.1 + i * 0.05
			if i % 2 == 0 then
				x += speed * 0.1
				sample(sim, x, tt, expected)
			end
			trusted = trusted or Rules.guardTrusts(sim.guard, speed * 0.05 * (i % 2), tt, sim.limit, G.nearSlack)
		end
		return verdict, trusted
	end
	local kv, kt = blink(K.walkSpeed[1], { imposed = K.walkSpeed[1] }, K.attackWindUp)
	check("Big Mike's blink of the bank: accepted (it looks like a lag spike)", kv == "accept", kv)
	check("...but untrusted through his slash's wind-up", not kt)
	local hv, ht = blink(H.sprintSpeed, nil, 0.15)
	check("a hero's blink of the bank: accepted", hv == "accept", hv)
	check("...but untrusted through the weapon swing's wait", not ht)
	check("the wary time covers the slash's wind-up", G.bankSeconds > K.attackWindUp)
end

-- a sprint that never tires (client stamina edited out): allowed while the lenient stamina copy lasts, then held to a
-- walk. The first snap comes once the copy is dry, the held limit has dropped, the bank is spent and overSeconds pass.
do
	local sim = newSim(0, 0)
	local at15 = play(sim, 30, steady(H.sprintSpeed), nil, nil, 15) :: number
	local first = sim.firstSnap or math.huge
	local dry = G.staminaSlack * H.staminaMax / H.staminaDrainPerSec
	local walkLimit = limitOf(H.walkSpeed)
	-- + 3 s: replication jitter can make a stamina window average just under a sprint (it regens, leniently), so the
	-- copy may run dry ~2 s after `dry`
	local latest = dry + G.capHoldSeconds + walkLimit * G.bankSeconds / (H.sprintSpeed - walkLimit) + G.overSeconds + 3
	check(
		"endless sprint: rubber-banded once the server's stamina is gone",
		first > dry and first < latest,
		`{first} (dry at {dry}, latest {latest})`
	)
	local lastHalf = sim.pos - at15
	check(
		"endless sprint: the last 15 s are held to a walk",
		lastHalf < walkLimit * 15,
		`{math.floor(lastHalf)} studs; a walk allows {walkLimit * 15}, a sprint {H.sprintSpeed * 15}`
	)
	check("endless sprint: stays dry while sprinting on", sim.st.exhausted)
end

-- a speed hack (40 studs/s) is snapped within about overSeconds and never trusted beyond the sprint limit; a teleport
-- is snapped at once
do
	local sim = newSim(0, 0)
	play(sim, 3, steady(40), nil)
	check("speed hack: snapped within ~1 s", (sim.firstSnap or math.huge) < G.overSeconds + 1, tostring(sim.firstSnap))
	check("speed hack: never trusted past a sprint", sim.pos <= limitOf(H.sprintSpeed) * 3, tostring(sim.pos))
	local tp = newSim(0, 0)
	play(tp, 2, function(t: number, x: number, _dt: number): number
		return if t >= 1 and t < 1 + DT then x + 60 else x
	end, nil)
	check(
		"teleport: snapped at the first sample that sees it",
		(tp.firstSnap or math.huge) < 1.4,
		tostring(tp.firstSnap)
	)
	check("teleport: trusted position never moved", tp.pos < 1, tostring(tp.pos))
end

-- an honest hero through a 0.9 s lag spike mid-sprint
do
	local sim = newSim(0, 0)
	play(sim, 4, steady(H.sprintSpeed), nil, { { 1, 1.9 } })
	check("0.9 s lag spike at a sprint: no snap", sim.snaps == 0, `holds {sim.holds}`)
end

-- Big Mike stunned at t=3 for stunSeconds: an honest client stops when the stun reaches it, a modified one walks on
do
	local stunEnd = 3 + K.stunSeconds
	local function server(t: number): Speeds
		return { imposed = if t >= 3 and t < stunEnd then 0 else K.walkSpeed[1] }
	end
	local honest = newSim(0, 0)
	play(honest, 8, function(t: number, x: number, dt: number): number
		local stopped = t >= 3.25 and t < stunEnd + 0.25 -- WalkSpeed 0 lands a quarter second late
		return x + (if stopped then 0 else K.walkSpeed[1]) * dt
	end, server, { { 5, 5.4 } })
	check("stunned Big Mike (honest): never snapped", honest.snaps == 0, `snaps {honest.snaps}`)
	local cheat = newSim(0, 0)
	play(cheat, 8, steady(K.walkSpeed[1]), server)
	local first = cheat.firstSnap or math.huge
	check("stunned Big Mike walking on: snapped during the stun", first > 3 and first < stunEnd, tostring(first))
end

-- Big Mike stalking from t=2: an honest client slows to stalkSpeed (a round trip late: the stalk limit applies at
-- once), a modified one keeps his walk
do
	local function stalkFrom(tier: number): (number) -> Speeds
		return function(t: number): Speeds
			return { imposed = K.walkSpeed[tier], chosen = if t >= 2 then K.stalkSpeed else nil }
		end
	end
	local server = stalkFrom(1)
	local honest = newSim(0, 0)
	play(honest, 6, function(t: number, x: number, dt: number): number
		return x + (if t >= 2.3 then K.stalkSpeed else K.walkSpeed[1]) * dt
	end, server, { { 3, 3.5 } })
	check("stalking Big Mike (honest): never snapped", honest.snaps == 0, `snaps {honest.snaps}`)
	-- the fastest giant (tier 3), his WalkSpeed landing 0.4 s late
	local fast = newSim(0, 0)
	play(fast, 6, function(t: number, x: number, dt: number): number
		return x + (if t >= 2.4 then K.stalkSpeed else K.walkSpeed[3]) * dt
	end, stalkFrom(3), { { 1.7, 2.2 } })
	check("stalking tier-3 Big Mike (honest, late): never snapped", fast.snaps == 0, `snaps {fast.snaps}`)
	-- a modified client keeps his walk: his trusted position advances no faster than Stalk's limit (a token bucket:
	-- limit x time + the bank), and the hold he runs into ends in a snap
	local cheat = newSim(0, 0)
	local at5 = play(cheat, 20, steady(K.walkSpeed[1]), server, nil, 5) :: number
	local stalkLimit = limitOf(K.stalkSpeed)
	local progress = cheat.pos - at5
	check(
		"stalking at a walk: trusted no faster than Stalk",
		progress <= stalkLimit * (15 + G.bankSeconds + G.sampleSeconds),
		`{math.floor(progress)} studs in 15 s`
	)
	check("stalking at a walk: snapped", cheat.snaps > 0)
end

-- Stalk switched off for a moment (0.15 s, long enough to cover a guard sample) every 0.95 s: a modified client
-- stalking at his walk's limit the whole time gets the walk's limit only while Stalk is really off - Stalk is his own
-- choice, so switching it never renews the hold on the faster limit. An honest client doing the same (its speed a
-- round trip behind the server's) is never rubber-banded.
do
	local function pulsing(t: number): Speeds
		return { imposed = K.walkSpeed[1], chosen = if t % 0.95 < 0.15 then nil else K.stalkSpeed }
	end
	local walkLimit, stalkLimit = limitOf(K.walkSpeed[1]), limitOf(K.stalkSpeed)
	local cheat = newSim(0, 0)
	local at10 = play(cheat, 30, steady(walkLimit), pulsing, nil, 10) :: number
	-- per 0.95 s at most two samples' (0.2 s) of the walk's limit, the rest at Stalk's, plus the bank
	local bound = (walkLimit * 0.2 + stalkLimit * 0.75) / 0.95
	local rate = (cheat.pos - at10) / 20
	check(
		"Stalk pulses: trusted no faster than Stalk between them",
		rate <= bound + walkLimit * G.bankSeconds / 20,
		`{math.floor(rate * 10) / 10} studs/s (bound {math.floor(bound * 10) / 10}, a walk's limit {walkLimit})`
	)
	check("Stalk pulses at a walk's limit: snapped", cheat.snaps > 0)
	local honest = newSim(0, 0)
	play(honest, 30, function(t: number, x: number, dt: number): number
		local seen = pulsing(math.max(0, t - 0.3)) -- WalkSpeed lands a round trip late
		return x + (if seen.chosen then K.stalkSpeed else K.walkSpeed[1]) * dt
	end, pulsing, STALLS)
	check("Stalk pulses (honest): never snapped", honest.snaps == 0, `snaps {honest.snaps}`)
end

-- a server move: the destination is trusted, stale positions are ignored, and grace is no free move
do
	-- as HeroService.seed: the destination is the trusted position, with a one-time settling bank
	local function seeded(at: number): Sim
		local sim = newSim(at, 0)
		sim.guard.bank = G.graceSlack
		return sim
	end
	-- honest: the client keeps sending its old spot for 0.3 s, then settles (falls) onto the destination
	local sim = seeded(100)
	local ignored, snapped = 0, 0
	for i = 1, 30 do
		local t = i * 0.1
		local live = if t < 0.35 then 0 else 100.5
		local v = sample(sim, live, t, nil, t < G.graceSeconds)
		ignored += if v == "ignore" then 1 else 0
		snapped += if v == "snap" then 1 else 0
	end
	check("server move: stale positions ignored", ignored >= 3, tostring(ignored))
	check("server move: settles without a snap", snapped == 0 and sim.pos == 100.5, tostring(sim.pos))
	-- modified: the client never takes the move (stays where it was) - never adopted, snapped once grace ends
	local cheat = seeded(100)
	local verdicts: { string } = {}
	for i = 1, 20 do
		local t = i * 0.1
		table.insert(verdicts, sample(cheat, 0, t, nil, t < G.graceSeconds))
	end
	check("server move refused: never adopted", cheat.pos == 100)
	check("server move refused: snapped when grace ends", table.find(verdicts, "snap") ~= nil)
	-- modified: waits out grace, then claims a spot far off - the ignored samples banked no time for it
	local late = seeded(100)
	for i = 1, 15 do
		sample(late, 0, i * 0.1, nil, true)
	end
	check("grace is no free move", sample(late, 100 + G.graceSlack + G.jump + 5, 1.6, nil, false) == "snap")
	-- modified: runs off at 3x a sprint during grace - the settling room is spent once, never per sample
	local chain = seeded(100)
	local x = 100
	for i = 1, 15 do
		x += limitOf(H.sprintSpeed) * 0.1 * 3
		sample(chain, x, i * 0.1, nil, true)
	end
	check(
		"grace can't be chained into a free move",
		chain.pos - 100 <= limitOf(H.sprintSpeed) * 1.5 + G.graceSlack,
		tostring(chain.pos - 100)
	)
end

print(`guard.spec: {count - failures}/{count} passed`)
if failures > 0 then
	process.exit(1)
end
