-- Lune unit tests for src/shared/Rules.luau and the shape of Config (engine-free).
-- Run: lune run tests/lune/rules.spec.luau
local process = require("@lune/process")
local Rules = require("../../src/shared/Rules")
local Config = require("../../src/shared/Config")

local failures, count = 0, 0
local function check(name: string, cond: boolean, detail: string?)
	count += 1
	if not cond then
		failures += 1
		print(`FAIL {name}{if detail then " :: " .. detail else ""}`)
	end
end

-- formatClock
check("clock 0", Rules.formatClock(0) == "0:00")
check("clock 245", Rules.formatClock(245) == "4:05")
check("clock rounds up", Rules.formatClock(59.2) == "1:00", Rules.formatClock(59.2))
check("clock negative", Rules.formatClock(-3) == "0:00")
check("clock 360", Rules.formatClock(360) == "6:00")

-- killersFor (AI)
local A = Config.ai
check("0 heroes -> 0", Rules.killersFor(0, A.survivorsPerKiller, A.maxKillers) == 0)
check("1 hero -> 1", Rules.killersFor(1, A.survivorsPerKiller, A.maxKillers) == 1)
check("6 heroes -> 1", Rules.killersFor(6, A.survivorsPerKiller, A.maxKillers) == 1)
check("7 heroes -> 2", Rules.killersFor(7, A.survivorsPerKiller, A.maxKillers) == 2)
check("30 heroes capped", Rules.killersFor(30, A.survivorsPerKiller, A.maxKillers) == A.maxKillers)
check("one skin per AI killer", #Config.killer.skins >= A.maxKillers)

-- pickWeighted / killerWeight
check("weighted: none", Rules.pickWeighted({ 0, 0 }, 0.5) == nil)
check("weighted: empty", Rules.pickWeighted({}, 0.5) == nil)
check("weighted: only one can win", Rules.pickWeighted({ 0, 5, 0 }, 0.99) == 2)
check("weighted: low roll", Rules.pickWeighted({ 1, 1 }, 0) == 1)
check("weighted: high roll", Rules.pickWeighted({ 1, 1 }, 0.999) == 2)
check("weighted: roll 1 stays in range", Rules.pickWeighted({ 1, 3 }, 1) == 2)
local counts = { 0, 0 }
for i = 0, 999 do
	local idx = Rules.pickWeighted({ Rules.killerWeight(0), Rules.killerWeight(2) }, i / 1000) :: number
	counts[idx] += 1
end
check("weighted: proportional (1 vs 5)", counts[1] > 150 and counts[1] < 250, `{counts[1]}/{counts[2]}`)
check("killer weight grows", Rules.killerWeight(3) > Rules.killerWeight(1) and Rules.killerWeight(0) == 1)

-- Dread tiers
local K = Config.killer
check("dread tier 1", Rules.dreadTier(0, K.dreadTierAt) == 1)
check("dread tier 2", Rules.dreadTier(K.dreadTierAt[1], K.dreadTierAt) == 2)
check("dread tier 3", Rules.dreadTier(K.dreadTierAt[2] + 1, K.dreadTierAt) == 3)
check("dread max reaches tier 3", Rules.dreadTier(K.dreadMax, K.dreadTierAt) == 3)
check("tier speeds rise", K.walkSpeed[1] < K.walkSpeed[2] and K.walkSpeed[2] < K.walkSpeed[3])
check("tier cooldowns fall", K.attackCooldown[1] > K.attackCooldown[2] and K.attackCooldown[2] > K.attackCooldown[3])

-- stamina: full sprint drains in about 6 s, then exhausted until staminaRecoverAt
local H = Config.hero
local st = { stamina = H.staminaMax, exhausted = false, sinceSprint = 99 }
local sprintTime, sprinting = 0, true
while sprinting and sprintTime < 30 do
	st, sprinting = Rules.staminaStep(st, true, true, 0.1, H)
	if sprinting then
		sprintTime += 0.1
	end
end
check("sprint lasts ~6 s", sprintTime > 5 and sprintTime < 7, tostring(sprintTime))
check("exhausted after draining", st.exhausted == true)
local _, again = Rules.staminaStep(st, true, true, 0.1, H)
check("no sprint while exhausted", again == false)
local t = 0
while st.exhausted and t < 30 do
	st = Rules.staminaStep(st, false, true, 0.1, H)
	t += 0.1
end
check("recovers from exhaustion", not st.exhausted, tostring(t))
check("recovery takes a few seconds", t > 1.5 and t < 6, tostring(t))
local idle = { stamina = 50, exhausted = false, sinceSprint = 0 }
local after = Rules.staminaStep(idle, false, false, 0.5, H)
check("no regen before the delay", after.stamina == 50, tostring(after.stamina))
local standing, sprintStanding =
	Rules.staminaStep({ stamina = 80, exhausted = false, sinceSprint = 0 }, true, false, 0.5, H)
check("holding sprint while standing still doesn't sprint", sprintStanding == false and standing.stamina == 80)

-- the chase balance: a sprinting hero outruns every Big Mike; a walking one doesn't
check("sprint beats Big Mike tier 3", H.sprintSpeed > K.walkSpeed[3])
check("walking loses to Big Mike tier 1", H.walkSpeed < K.walkSpeed[1])
check("wounded walk still slower", H.walkSpeed * H.woundedFactor < K.walkSpeed[1])
check("sprint beats the AI chase", H.sprintSpeed > A.chaseSpeed + A.enragedBonus)
check("stalking is slow", K.stalkSpeed < H.walkSpeed)
check("townsfolk keep up with a walking hero", Config.residents.followSpeed > H.walkSpeed)
check("townsfolk can't keep up with a sprint", Config.residents.followSpeed < H.sprintSpeed)

-- police clock
local R = Config.round
check("police clamps high", Rules.policeSeconds(300, R.policeMinSeconds, R.policeEndSeconds) == R.policeEndSeconds)
check("police raises low", Rules.policeSeconds(5, R.policeMinSeconds, R.policeEndSeconds) == R.policeMinSeconds)
check("police keeps middle", Rules.policeSeconds(60, R.policeMinSeconds, R.policeEndSeconds) == 60)
check("calls needed for police", math.ceil(100 / Config.police.alarmPerCall) <= 4)

-- winner
check(
	"heroes win on a tie",
	Rules.winner({ heroesEscaped = 1, heroesCaught = 1, rescued = 2, residentsCaught = 2 }) == "Heroes"
)
check(
	"Big Mike wins",
	Rules.winner({ heroesEscaped = 0, heroesCaught = 3, rescued = 1, residentsCaught = 2 }) == "BigMike"
)
check("heroes win", Rules.winner({ heroesEscaped = 3, heroesCaught = 0, rescued = 4, residentsCaught = 2 }) == "Heroes")

-- townsfolk scale with the heroes (Rules.residentsFor / specialsFor / maxFollowersFor; Config.residents)
local RC = Config.residents
local SC = Config.specials
local function folkFor(heroes: number, homes: number?): number
	return Rules.residentsFor(heroes, RC, homes)
end
local function specialsFor(n: number): number
	return Rules.specialsFor(n, RC.bigTownAt, SC.count, SC.bigTownCount)
end
local function leadFor(n: number, heroes: number?): number
	return Rules.maxFollowersFor(n, RC.bigTownAt, H.maxFollowers, RC.bigTownFollowers, heroes)
end
check("1 hero -> 8 townsfolk", folkFor(1) == 8, tostring(folkFor(1)))
check("3 heroes -> 8 townsfolk", folkFor(3) == 8)
check("4 heroes -> 10 townsfolk", folkFor(4) == 10)
check("6 heroes -> 10 townsfolk", folkFor(6) == 10)
check("7 heroes -> 12 townsfolk", folkFor(7) == 12)
check("12 heroes -> 12 townsfolk", folkFor(12) == 12)
check("a hero-less test night gets a solo town", folkFor(0) == folkFor(1))
check("one townsperson a home: capped by homes", folkFor(7, 9) == 9 and folkFor(1, 13) == 8)
check("no homes, no townsfolk", folkFor(4, 0) == 0)
check("no counts configured -> none", Rules.residentsFor(3, { countByHeroes = {}, maxPeople = 31 }, nil) == 0)
check("Sense highlight cap is Roblox's 31", RC.maxPeople <= 31)
for h = 0, 40 do
	check(`{h} heroes + their townsfolk fit the Sense highlights`, folkFor(h) <= math.max(0, RC.maxPeople - h))
end
for h = 2, #RC.countByHeroes do
	check(`more heroes never shrink the town ({h})`, folkFor(h) >= folkFor(h - 1))
end
check("homesIn counts distinct houses", Rules.homesIn({ { house = 1 }, { house = 1 }, { house = 2 } }) == 2)
check("homesIn empty", Rules.homesIn({}) == 0)
check("8 townsfolk -> 2 specials", specialsFor(8) == 2)
check("9 townsfolk -> 2 specials", specialsFor(9) == 2)
check("10 townsfolk -> 3 specials", specialsFor(10) == 3)
check("12 townsfolk -> 3 specials", specialsFor(12) == 3)
check("never more specials than townsfolk", specialsFor(1) == 1 and specialsFor(0) == 0)
check("8 townsfolk -> lead 2 at once", leadFor(8) == 2)
check("9 townsfolk -> lead 2 at once", leadFor(9) == 2)
check("10 townsfolk -> lead 3 at once", leadFor(10) == 3)
check("12 townsfolk -> lead 3 at once", leadFor(12) == 3)
check("a big town leads more, not fewer", RC.bigTownFollowers >= H.maxFollowers)
check("a solo hero leads 3 at once", leadFor(8, 1) == 3 and leadFor(8, 0) == 3)
check("two heroes in a small town lead 2 each", leadFor(8, 2) == 2 and leadFor(9, 3) == 2)
check("a big town with company still leads 3", leadFor(10, 4) == 3 and leadFor(12, 7) == 3)
-- Every night is winnable: with every hero out through the gate, the rescues the heroes need (escaped + rescued >=
-- the townsfolk left behind) exist in the town and fit in two escort trips each with a slot to spare (a follower
-- caught or lost on the way must not cost a third trip); one fewer loses (the bar is real).
for h = 1, 12 do
	local n = folkFor(h)
	local need = 0
	while
		need <= n
		and Rules.winner({ heroesEscaped = h, heroesCaught = 0, rescued = need, residentsCaught = n - need })
			~= "Heroes"
	do
		need += 1
	end
	check(`{h} heroes can win ({need} of {n} rescues)`, need <= n)
	check(`{h} heroes: {need} rescues fit two trips each, a slot to spare`, need < h * leadFor(n, h) * 2)
	if need > 0 then
		local short = { heroesEscaped = h, heroesCaught = 0, rescued = need - 1, residentsCaught = n - need + 1 }
		check(`{h} heroes: one rescue short loses`, Rules.winner(short) == "BigMike")
	end
end
check(
	"solo night: 4 rescues plus an escape win, 3 don't",
	folkFor(1) == 8
		and Rules.winner({ heroesEscaped = 1, heroesCaught = 0, rescued = 4, residentsCaught = 4 }) == "Heroes"
		and Rules.winner({ heroesEscaped = 1, heroesCaught = 0, rescued = 3, residentsCaught = 5 }) == "BigMike"
)
-- alarm pace and Dread: a bigger town must not bring the police (or Big Mike's Dread tiers) sooner
check(
	"scream alarm: one at a time town-wide, faster than one townsperson's",
	RC.screamAlarmCooldown > 0 and RC.screamAlarmCooldown < RC.sightingCooldown
)
check("catch alarm below a phone call", RC.alarmPerCatch > 0 and RC.alarmPerCatch < Config.police.alarmPerCall)
check("townsfolk weigh less than a hero in Dread", RC.dreadWeight > 0 and RC.dreadWeight < 1)
-- enough original names that no regular repeats within a night (static: NAMES in ResidentService)
local fs = require("@lune/fs")
local residentSrc = fs.readFile("src/server/Services/ResidentService.luau")
local namesBlock = string.match(residentSrc, "local NAMES = (%b{})") or ""
local names, dupName = {}, false
for name in string.gmatch(namesBlock, '"([^"]+)"') do
	dupName = dupName or table.find(names, name) ~= nil
	table.insert(names, name)
end
local mostRegulars = RC.countByHeroes[#RC.countByHeroes] - specialsFor(RC.countByHeroes[#RC.countByHeroes])
check(`names: {#names} for up to {mostRegulars} regulars`, #names >= mostRegulars and #names >= 22)
check("names: no repeats", not dupName)
-- ambient townsfolk (AmbientService): scenery that dawdles, flees Big Mike and comes back clear of him
local AM = Config.ambient
check("ambient: kids are shorter than grown-ups", AM.kidHeight[1] <= AM.kidHeight[2] and AM.kidHeight[2] < 0.92)
-- AmbientService has five kid costumes and gives every kid in a group a different one
check(
	"ambient: group sizes fit the costumes",
	AM.groupSize[1] >= 1 and AM.groupSize[1] <= AM.groupSize[2] and AM.groupSize[2] <= 5
)
check("ambient: counts", AM.groups >= 0 and AM.hosts >= 0)
check("ambient: a dawdle, slower than a walking hero", AM.walkSpeed < H.walkSpeed)
check("ambient: they outrun a walking Big Mike", AM.runSpeed > K.walkSpeed[1])
check("ambient: they come back clear of where they fled", AM.returnClear > AM.fleeRange)
check(
	"ambient: a sneaky Big Mike gets closer, and no closer unseen than to a townsperson",
	AM.stealthFleeRange > 0 and AM.stealthFleeRange < AM.fleeRange and AM.stealthFleeRange <= RC.shadowSightRange
)
check(
	"ambient: kids don't run at every corner (the line's swing stays under catchUp)",
	AM.catchUp > AM.spacing * (AM.groupSize[2] - 1) * math.sqrt(2) + 1.1
)
check("ambient: a wedged kid skips, never pops down the street", AM.unstickHop > 1 and AM.unstickHop <= 8)
check("ambient: 2 Hz at most", AM.tickSeconds >= 0.5)

-- pickSpots: distinct houses while possible, fallback when not
local seed = 7
local function rand(m: number): number
	seed = (seed * 1103515245 + 12345) % 2147483648
	return seed % m + 1
end
local spots = {}
for h = 1, 6 do
	for _ = 1, 3 do
		table.insert(spots, { house = h })
	end
end
for trial = 1, 50 do
	local picked = Rules.pickSpots(spots, 4, rand)
	local houses = {}
	local distinct = true
	for _, i in picked do
		if houses[spots[i].house] then
			distinct = false
		end
		houses[spots[i].house] = true
	end
	check(`pickSpots distinct houses #{trial}`, #picked == 4 and distinct)
end
local few = { { house = 1 }, { house = 1 }, { house = 2 } }
check("pickSpots falls back to repeat houses", #Rules.pickSpots(few, 3, rand) == 3)
check("pickSpots never invents spots", #Rules.pickSpots(few, 5, rand) == 3)

-- inView
check("in front, in range", Rules.inView(0, 0, -10, 0, 0, -1, 75, 14, 0.25))
check("behind but close", Rules.inView(0, 0, 10, 0, 0, -1, 75, 14, 0.25))
check("behind and far", not Rules.inView(0, 0, 30, 0, 0, -1, 75, 14, 0.25))
check("out of range", not Rules.inView(0, 0, -80, 0, 0, -1, 75, 14, 0.25))
check("flashlight range", Rules.inView(0, 0, -80, 0, 0, -1, A.flashlightSightRange, 14, 0.25))
check("side at 90 deg", not Rules.inView(30, 0, 0, 0, 0, -1, 75, 14, 0.25))

-- config sanity
check("round longer than head start", R.roundSeconds > R.headStartSeconds)
check("residents shadow range < light range", Config.residents.shadowSightRange < Config.residents.sightRange)
check("weapon uses defined", Config.items.weaponUses.Bat >= 1 and Config.items.weaponUses.Pan >= 1)
for name, def in Config.sounds do
	check(`sound {name} id format`, def.id == "" or string.match(def.id, "^rbxassetid://%d+$") ~= nil, def.id)
end

print(`rules.spec: {count - failures}/{count} passed`)
if failures > 0 then
	process.exit(1)
end
