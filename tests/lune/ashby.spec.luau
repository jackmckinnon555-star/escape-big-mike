--!strict
-- Lune unit tests for Dr. Theo Ashby: Config.ashby, the sedation meter (Rules.sedationStep / sedationHit), the dart
-- aim check (Rules.dartHits) and who returns as him (Rules.ashbyPick). Engine-free.
-- Run: lune run tests/lune/ashby.spec.luau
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

local A = Config.ashby
local R = Config.round
local K = Config.killer

-- config: the radios come online with time to use them, and the numbers hang together
check("radios come online inside the Hunt", A.radioDelay > 0 and A.radioDelay < R.roundSeconds)
check(
	"a call, a respawn and a hunt fit after the radios open",
	R.roundSeconds - A.radioDelay >= 120,
	`{R.roundSeconds - A.radioDelay} s`
)
check("a wreck is shorter to do than a call", A.wreckHoldSeconds < A.callHoldSeconds)
check("a wrecked radio comes back before dawn", A.radioDelay + A.wreckSeconds < R.roundSeconds)
check("darts: some, a range and a cooldown", A.darts >= 1 and A.dartRange > 0 and A.dartCooldown > 0)
check("a dart stuns no longer than a bat", A.dartStun > 0 and A.dartStun <= K.stunSeconds)
check("a dart can't fill the meter alone", A.perDart < A.sedationMax)
check("the darts can fill the meter", A.darts * A.perDart >= A.sedationMax)
check("the meter wears off slower than it fills", A.decay > 0 and A.decay < A.nearRate)
check("Ashby has to come close to fill it by presence", A.nearRange < K.attackRange * 3 and A.nearRange > K.attackRange)
check("the sedate prompt reaches the giant's root", A.sedateRange >= 10, tostring(A.sedateRange))
check("sedating pays", A.sedateBonus > 0)

-- the sedation meter
local cfg = A :: Rules.SedationConfig
check("fills while near", Rules.sedationStep(0, 1, true, cfg) == A.nearRate)
check("wears off while far", Rules.sedationStep(50, 1, false, cfg) == 50 - A.decay)
check("never below 0", Rules.sedationStep(1, 10, false, cfg) == 0)
check("never above the max", Rules.sedationStep(A.sedationMax - 1, 10, true, cfg) == A.sedationMax)
check("a dart adds perDart", Rules.sedationHit(10, cfg) == 10 + A.perDart)
check("a dart never overfills", Rules.sedationHit(A.sedationMax, cfg) == A.sedationMax)
local t, m = 0, 0
while m < A.sedationMax and t < 100 do
	m = Rules.sedationStep(m, 0.2, true, cfg)
	t += 0.2
end
check(
	"presence alone fills the meter in ~sedationMax/nearRate s",
	math.abs(t - A.sedationMax / A.nearRate) < 0.3,
	`{t}`
)
local darts, meter = 0, 0
while meter < A.sedationMax do
	meter = Rules.sedationHit(meter, cfg)
	darts += 1
end
check("darts alone need ceil(max/perDart) hits", darts == math.ceil(A.sedationMax / A.perDart), `{darts}`)
check("darts alone fit the clip", darts <= A.darts)

-- the dart aim check: Ashby at the origin facing -Z (Roblox's forward), Big Mike's body 30 studs ahead
local dc = A :: Rules.DartConfig
local function hits(aim: { number }, look: { number }, target: { number }): boolean
	return Rules.dartHits(aim[1], aim[2], aim[3], look[1], look[2], target[1], target[2], target[3], dc)
end
local fwd = { 0, -1 }
check("dead ahead hits", hits({ 0, 0, -30 }, fwd, { 0, 0, -30 }))
check("aimed past him still hits (a ray, not a point)", hits({ 0, 0, -200 }, fwd, { 0, 0, -30 }))
check("a little off the ray hits", hits({ 0, 0, -30 }, fwd, { A.dartRadius - 0.5, 0, -30 }))
check("off the ray misses", not hits({ 0, 0, -30 }, fwd, { A.dartRadius + 0.5, 0, -30 }))
check("behind him misses", not hits({ 0, 0, -30 }, fwd, { 0, 0, 10 }))
check("out of range misses", not hits({ 0, 0, -1 }, fwd, { 0, 0, -(A.dartRange + 1) }))
check("at the range hits", hits({ 0, 0, -1 }, fwd, { 0, 0, -A.dartRange + 0.5 }))
-- aim within the cone of the facing
local inside = math.rad(A.dartAngle - 3)
local outside = math.rad(A.dartAngle + 3)
check(
	"aim inside the cone hits",
	hits(
		{ 30 * math.sin(inside), 0, -30 * math.cos(inside) },
		fwd,
		{ 30 * math.sin(inside), 0, -30 * math.cos(inside) }
	)
)
check(
	"aim outside the cone misses (a client can't shoot sideways)",
	not hits(
		{ 30 * math.sin(outside), 0, -30 * math.cos(outside) },
		fwd,
		{ 30 * math.sin(outside), 0, -30 * math.cos(outside) }
	)
)
check("aiming straight back misses", not hits({ 0, 0, 30 }, fwd, { 0, 0, 30 }))
check("a facing of any length works", hits({ 0, 0, -30 }, { 0, -7 }, { 0, 0, -30 }))
check("aim up at his head hits (pitch isn't the cone)", hits({ 0, 6, -20 }, fwd, { 0, 6, -20 }))
check("straight up has no flat aim: misses", not hits({ 0, 30, 0 }, fwd, { 0, 30, 0 }))
check("a zero aim misses", not hits({ 0, 0, 0 }, fwd, { 0, 0, -30 }))
check("a zero facing misses", not hits({ 0, 0, -30 }, { 0, 0 }, { 0, 0, -30 }))

-- who returns as Ashby
local function c(caught: boolean, used: boolean, offer: boolean): Rules.AshbyCandidate
	return { caught = caught, usedChance = used, offerOpen = offer }
end
local i, wait = Rules.ashbyPick({})
check("nobody caught: pending", i == nil and wait == false)
i, wait = Rules.ashbyPick({ c(true, false, false), c(true, false, false) })
check("the earliest caught returns", i == 1 and not wait)
i, wait = Rules.ashbyPick({ c(false, false, false), c(true, false, false) })
check("an escaped / left / revived hero is skipped", i == 2 and not wait)
i, wait = Rules.ashbyPick({ c(true, true, false), c(true, false, false) })
check("a hero who took a Second Chance tonight is skipped", i == 2 and not wait)
i, wait = Rules.ashbyPick({ c(true, false, true), c(true, false, false) })
check("the earliest is deciding on a Second Chance: wait for them", i == nil and wait == true)
i, wait = Rules.ashbyPick({ c(true, true, true), c(true, false, false) })
check("an open offer on an excluded hero doesn't hold the call", i == 2 and not wait)
i, wait = Rules.ashbyPick({ c(false, false, false), c(true, true, false) })
check("nobody eligible: pending", i == nil and wait == false)

print(`ashby.spec: {count - failures}/{count} passed`)
if failures > 0 then
	process.exit(1)
end
