--!strict
-- Lune unit tests for src/shared/SpecialsLogic.luau, Config.specials and the perk line (Rules.perkState), engine-free.
-- Nothing here assumes how many roles there are or how many townsfolk a night has: a new role or a new town size
-- only has to keep the config valid.
-- Run: lune run tests/lune/specials.spec.luau
local process = require("@lune/process")
local Logic = require("../../src/shared/SpecialsLogic")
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

-- rand(m) -> [1, m] from Luau's seeded PRNG (deterministic runs). Not rules.spec's small LCG: `seed % m` keeps only
-- its low bits, which are too patterned for the distribution checks below (slot 1 was never picked).
math.randomseed(20261012)
local function rand(m: number): number
	return math.random(1, m)
end

local S = Config.specials
local RC = Config.residents
local keys = Logic.roleKeys(S.roles)

-- config: the specials fit the smallest town a night ever has (S.count) and the smallest big town (S.bigTownCount)
local smallest = math.huge
for _, n in RC.countByHeroes do
	smallest = math.min(smallest, n)
end
local ok, why = Logic.validate(S, smallest)
check("Config.specials is valid", ok, why)
check("specials fit in the smallest town", S.count <= smallest, `{S.count} vs {smallest}`)
local big = table.clone(S)
big.count = S.bigTownCount
local okBig, whyBig = Logic.validate(big, RC.bigTownAt)
check("big-town specials are valid", okBig, whyBig)
check("a big town has at least as many specials", S.bigTownCount >= S.count)
check("a big town is bigger than the smallest", RC.bigTownAt > smallest)
for n = 0, RC.maxPeople do
	local k = Rules.specialsFor(n, RC.bigTownAt, S.count, S.bigTownCount)
	check(`specials for {n} townsfolk fit`, k >= 0 and k <= n and k <= #keys, tostring(k))
end
check("contract roles present", S.roles.Sheriff ~= nil and S.roles.Nurse ~= nil and S.roles.Mayor ~= nil)
check("contract names", S.roles.Sheriff.name == "Sheriff Dale" and S.roles.Nurse.name == "Nurse Ivy")
check("contract mayor name", S.roles.Mayor.name == "Mayor Pruitt")
local alarmInText = string.match(S.roles.Mayor.perk, "%+(%d+) alarm")
check(
	"mayor perk text matches mayorAlarm",
	alarmInText == nil or tonumber(alarmInText) == S.mayorAlarm,
	`{alarmInText} vs {S.mayorAlarm}`
)
check("special rescue pays more", Config.rewards.rescueSpecial > Config.rewards.rescue)
check("special catch pays more", Config.rewards.killerSpecialCatch > Config.rewards.killerResidentCatch)
check("stun seconds defined", type(Config.killer.stunSeconds) == "number" and Config.killer.stunSeconds > 0)
check("nurse delay shorter than the cooldown", S.nurseHealDelay < S.nurseHealEvery)
check("nurse reach covers a following townsperson", S.nurseHealRange >= 6)

-- validate rejects bad configs
local function bad(patch: { [string]: any }, residents: number?): boolean
	local cfg = table.clone(S)
	for k, v in patch do
		cfg[k] = v
	end
	return not Logic.validate(cfg, residents or 6)
end
check("validate: more specials than townsfolk", bad({ count = 2 }, 1))
check("validate: more specials than roles", bad({ count = #keys + 1 }, #keys + 10))
check("validate: fractional count", bad({ count = 1.5 }))
check("validate: negative count", bad({ count = -1 }))
check("validate: zero range", bad({ sheriffStunRange = 0 }))
check("validate: missing nurse delay", bad({ nurseHealDelay = "x" }))
check("validate: bad role key", bad({ roles = { ["fire chief"] = { name = "Chief", perk = "x" } }, count = 1 }))
check("validate: role without perk", bad({ roles = { Chief = { name = "Chief", perk = "" } }, count = 1 }))
local zero = table.clone(S)
zero.count = 0
check("validate: zero specials is fine", (Logic.validate(zero, 0)))

-- roleKeys: stable (sorted) order, every role exactly once
local sorted, everyRole = true, true
for i = 2, #keys do
	sorted = sorted and keys[i - 1] < keys[i]
end
for k in S.roles do
	everyRole = everyRole and table.find(keys, k) ~= nil
end
check("roleKeys sorted", sorted, table.concat(keys, ","))
check("roleKeys lists every role", everyRole and #keys >= 3)
local keysBefore = table.clone(keys)

-- assign
local function specialsIn(list: { string }): ({ string }, boolean)
	local found, seen, dup = {}, {}, false
	for _, k in list do
		if k ~= "" then
			if seen[k] then
				dup = true
			end
			seen[k] = true
			table.insert(found, k)
		end
	end
	return found, dup
end
-- 2 specials among 6 slots, 600 nights: each role should appear 2/#keys of nights, each slot 1/3 (within ~18%)
local roleHits: { [string]: number } = {}
for _, k in keys do
	roleHits[k] = 0
end
local slotHits: { number } = { 0, 0, 0, 0, 0, 0 }
local trials = 600
for trial = 1, trials do
	local a = Logic.assign(6, 2, keys, rand)
	local found, dup = specialsIn(a)
	check(`assign #{trial} shape`, #a == 6 and #found == 2 and not dup)
	for i, k in a do
		if k ~= "" then
			roleHits[k] = (roleHits[k] or 0) + 1
			slotHits[i] += 1
		end
	end
end
local perRole = trials * 2 / #keys
for k, n in roleHits do
	check(`assign: {k} appears about 2/{#keys} of nights`, n > perRole * 0.82 and n < perRole * 1.18, tostring(n))
end
for i, n in slotHits do
	check(`assign: slot {i} special about 1/3 of nights`, n > 140 and n < 260, tostring(n))
end
local everyKey = Logic.assign(#keys + 3, #keys, keys, rand)
local allFound, dupAll = specialsIn(everyKey)
check("assign: every role once, no repeats", #allFound == #keys and not dupAll)
check("assign: capped by roles", #specialsIn(Logic.assign(#keys + 7, #keys + 6, keys, rand)) == #keys)
check("assign: capped by townsfolk", #specialsIn(Logic.assign(1, 2, keys, rand)) == 1)
check("assign: zero count", #specialsIn(Logic.assign(6, 0, keys, rand)) == 0 and #Logic.assign(6, 0, keys, rand) == 6)
check("assign: no townsfolk", #Logic.assign(0, 2, keys, rand) == 0)
check("assign: no roles", #specialsIn(Logic.assign(6, 2, {}, rand)) == 0)
check("assign: keeps keys intact", table.concat(keys, ",") == table.concat(keysBefore, ","))
-- tonight's sizes (Rules.specialsFor): a big town's specials are all distinct roles too
for _, n in { 8, 10, 12 } do
	local want = Rules.specialsFor(n, RC.bigTownAt, S.count, S.bigTownCount)
	local found, dup = specialsIn(Logic.assign(n, want, keys, rand))
	check(`assign: {n} townsfolk get {want} specials`, #found == math.min(want, #keys) and not dup)
end

-- rewards, catches, labels
local rewards = { rescue = 10, rescueSpecial = 30 }
check("rescue reward regular", Logic.rescueReward("", rewards) == 10)
check("rescue reward special", Logic.rescueReward("Nurse", rewards) == 30)
check("catch kind regular", Logic.catchKind("") == "resident")
check("catch kind special", Logic.catchKind("Sheriff") == "special")
check("role label", Logic.roleLabel("Sheriff") == "SHERIFF")
check("prompt text special", Logic.promptText("Sheriff Dale", "Sheriff") == "Sheriff Dale (Sheriff)")
check("prompt text regular", Logic.promptText("Rosa", "") == "Rosa")
local follow = Logic.followText("Nurse Ivy", S.roles.Nurse.perk)
check("follow text names the perk", string.find(follow, S.roles.Nurse.perk, 1, true) ~= nil, follow)
check("follow text says where", string.find(follow, "ambulance", 1, true) ~= nil)
check(
	"follow text regular",
	Logic.followText("Rosa", nil) == "Rosa is following you. Get them to the ambulance at the south end!"
)

-- announcement
check("announce none", Logic.announce({}) == "")
check(
	"announce one",
	Logic.announce({ "Sheriff Dale" }) == "Sheriff Dale is somewhere in town. Find them on the map!",
	Logic.announce({ "Sheriff Dale" })
)
check(
	"announce two",
	Logic.announce({ "Sheriff Dale", "Nurse Ivy" })
		== "Sheriff Dale and Nurse Ivy are somewhere in town. Find them on the map!"
)
check(
	"announce three",
	Logic.announce({ "Sheriff Dale", "Nurse Ivy", "Mayor Pruitt" })
		== "Sheriff Dale, Nurse Ivy and Mayor Pruitt are somewhere in town. Find them on the map!"
)

-- sheriff
local range = S.sheriffStunRange
check("sheriff stuns in range", Logic.sheriffCanStun(false, true, true, false, range - 1, 3, range))
check("sheriff stuns at the edge", Logic.sheriffCanStun(false, true, true, false, range, 0, range))
check("sheriff once a night", not Logic.sheriffCanStun(true, true, true, false, 2, 0, range))
check("sheriff only while following", not Logic.sheriffCanStun(false, false, true, false, 2, 0, range))
check("sheriff only in the hunt", not Logic.sheriffCanStun(false, true, false, false, 2, 0, range))
check("sheriff skips a stunned Big Mike", not Logic.sheriffCanStun(false, true, true, true, 2, 0, range))
check("sheriff out of range", not Logic.sheriffCanStun(false, true, true, false, range + 0.5, 0, range))
check(
	"sheriff not through floors",
	not Logic.sheriffCanStun(false, true, true, false, 2, Logic.SHERIFF_MAX_DY + 1, range)
)
check("sheriff reaches a giant's root", Logic.sheriffCanStun(false, true, true, false, 2, -6, range))

-- nurse: wounded + close for `delay` s, then at most one heal per `every` s
local every, delay = 20, 3
local n = Logic.newNurse()
check("nurse idle not following", not Logic.nurseStep(n, 0, false, true, true, every, delay))
check("nurse waits while not hurt", not Logic.nurseStep(n, 1, true, false, true, every, delay))
check("nurse starts patching", not Logic.nurseStep(n, 2, true, true, true, every, delay) and n.woundedSince == 2)
check("nurse still patching", not Logic.nurseStep(n, 4.9, true, true, true, every, delay))
check("nurse heals after the delay", Logic.nurseStep(n, 5, true, true, true, every, delay) and n.readyAt == 25)
check("nurse cooldown", not Logic.nurseStep(n, 9, true, true, true, every, delay))
check("nurse cooldown later", not Logic.nurseStep(n, 24.9, true, true, true, every, delay))
check("nurse heals again after cooldown", Logic.nurseStep(n, 25, true, true, true, every, delay))
local far = Logic.newNurse()
Logic.nurseStep(far, 0, true, true, true, every, delay)
check("nurse: hero ran off resets the patch", not Logic.nurseStep(far, 2, true, true, false, every, delay))
check("nurse: patch restarts when back", not Logic.nurseStep(far, 3, true, true, true, every, delay))
check("nurse: ...and completes", Logic.nurseStep(far, 6, true, true, true, every, delay))
local hop = Logic.newNurse()
Logic.nurseStep(hop, 0, true, true, true, every, delay)
check("nurse heals first time", Logic.nurseStep(hop, 3, true, true, true, every, delay))
Logic.nurseStep(hop, 4, false, false, false, every, delay) -- she went home
check("nurse: re-warning her keeps the cooldown", not Logic.nurseStep(hop, 10, true, true, true, every, delay))
check("nurse: zero delay heals at once", Logic.nurseStep(Logic.newNurse(), 0, true, true, true, every, 0))

-- the perk line under a special's name (Rules.perkState; ResidentService shows "SHERIFF · FREEZE READY")
check("perk: sheriff ready", Rules.perkState("Sheriff", false, 0) == "FREEZE READY")
check("perk: sheriff used", Rules.perkState("Sheriff", true, 0) == "FREEZE USED")
check("perk: nurse ready", Rules.perkState("Nurse", false, 0) == "HEALS YOU")
check(
	"perk: nurse cooling down",
	Rules.perkState("Nurse", false, 12) == "READY IN 12s",
	Rules.perkState("Nurse", false, 12)
)
check("perk: nurse rounds up", Rules.perkState("Nurse", false, 0.2) == "READY IN 1s")
check(
	"perk: nurse cooldown fits her timer",
	Rules.perkState("Nurse", false, S.nurseHealEvery) == `READY IN {S.nurseHealEvery}s`
)
check("perk: mayor before the police", Rules.perkState("Mayor", false, 0) == "CALLS THE POLICE")
check("perk: mayor once they're coming", Rules.perkState("Mayor", true, 0) == "POLICE ON THE WAY")
check("perk: unknown role has no line", Rules.perkState("Chief", false, 0) == "")
for _, k in keys do
	-- a new role needs its own words in Rules.perkState (and an OUTFITS costume in ResidentService)
	check(`perk: role {k} has a perk line`, Rules.perkState(k, false, 0) ~= "")
end
-- the role line fits the nameplate: TextScaled shrinks a long line on an 8-stud tag, so keep it short
for _, k in keys do
	for _, args in { { false, 0 }, { true, 0 }, { false, 99 } } do
		local line = `{Logic.roleLabel(k)} · {Rules.perkState(k, args[1] :: boolean, args[2] :: number)}`
		check(`perk: "{line}" fits the tag`, utf8.len(line) :: number <= 26, tostring(utf8.len(line)))
	end
end

print(`specials.spec: {count - failures}/{count} passed`)
if failures > 0 then
	process.exit(1)
end
