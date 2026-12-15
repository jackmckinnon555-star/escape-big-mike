--!strict
-- SpecialsLogic: the pure half of the special townsfolk (Sheriff Dale, Nurse Ivy, Mayor Pruitt). No engine calls,
-- no requires and no clock: callers pass `now` and a rand(m) -> [1, m] function, so ResidentService (server), the
-- town map (client) and the Lune spec (tests/lune/specials.spec.luau) all share the same rules.
--
-- A special is a normal townsperson (warn, follow, flee, rescue, catch) plus a perk while following a hero:
--   Sheriff - once a night, freezes a Big Mike who comes close and is in his line of sight.
--   Nurse   - patches up her hero when they are wounded and close by, at most once per `nurseHealEvery` s.
--   Mayor   - when rescued he phones the police (+`mayorAlarm` alarm).

local SpecialsLogic = {}

export type RoleDef = { name: string, perk: string }
export type SpecialsConfig = {
	count: number,
	roles: { [string]: RoleDef },
	sheriffStunRange: number,
	nurseHealEvery: number,
	nurseHealDelay: number,
	nurseHealRange: number,
	mayorAlarm: number,
}
export type Rewards = { rescue: number, rescueSpecial: number }

-- The nurse's patch-up timer. readyAt = when she may heal again (nil = ready now); woundedSince = when her hero
-- was first seen wounded and close (nil = not now).
export type NurseState = { readyAt: number?, woundedSince: number? }

-- The vertical gap a sheriff still reaches (Big Mike's root sits higher than a townsperson's).
SpecialsLogic.SHERIFF_MAX_DY = 12

-- Role keys in a stable order (table iteration order is not), so a seeded rand always gives the same night.
function SpecialsLogic.roleKeys(roles: { [string]: RoleDef }): { string }
	local keys = {}
	for k in roles do
		table.insert(keys, k)
	end
	table.sort(keys)
	return keys
end

local function shuffle<T>(list: { T }, rand: (number) -> number)
	for i = #list, 2, -1 do -- Fisher-Yates
		local j = rand(i)
		list[i], list[j] = list[j], list[i]
	end
end

-- Which of tonight's `total` townsfolk are specials: an array of `total` entries, each "" (a regular townsperson)
-- or a role key. Exactly min(count, #keys, total) specials, every role at most once, slots and roles random.
function SpecialsLogic.assign(total: number, count: number, keys: { string }, rand: (number) -> number): { string }
	local out: { string } = table.create(math.max(0, total), "")
	local n = math.min(math.floor(count), #keys, total)
	if n <= 0 then
		return out
	end
	local roles = table.clone(keys)
	shuffle(roles, rand)
	local slots = table.create(total, 0)
	for i = 1, total do
		slots[i] = i
	end
	shuffle(slots, rand)
	for i = 1, n do
		out[slots[i]] = roles[i]
	end
	return out
end

-- KillerPlayerService.OnCatch kind for a caught townsperson.
function SpecialsLogic.catchKind(special: string): string
	return if special ~= "" then "special" else "resident"
end

-- Candy for the hero who brings this townsperson to safety.
function SpecialsLogic.rescueReward(special: string, rewards: Rewards): number
	return if special ~= "" then rewards.rescueSpecial else rewards.rescue
end

-- "SHERIFF": the small line under a special's name (nameplate and town map).
function SpecialsLogic.roleLabel(key: string): string
	return string.upper(key)
end

-- The Warn prompt's ObjectText: "Sheriff Dale (Sheriff)"; a regular townsperson is just their name.
function SpecialsLogic.promptText(name: string, key: string): string
	return if key ~= "" then `{name} ({key})` else name
end

-- What the hero hears when someone starts following them.
function SpecialsLogic.followText(name: string, perk: string?): string
	local tail = "Get them to the ambulance at the south end!"
	if perk and perk ~= "" then
		return `{name} is following you! Perk: {perk}. {tail}`
	end
	return `{name} is following you. {tail}`
end

-- Round-start toast for heroes: "Sheriff Dale and Nurse Ivy are somewhere in town. Find them on the map!"
function SpecialsLogic.announce(names: { string }): string
	local n = #names
	if n == 0 then
		return ""
	end
	local who = names[1]
	if n == 2 then
		who = `{names[1]} and {names[2]}`
	elseif n > 2 then
		who = `{table.concat(names, ", ", 1, n - 1)} and {names[n]}`
	end
	local verb = if n == 1 then "is" else "are"
	return `{who} {verb} somewhere in town. Find them on the map!`
end

-- Sheriff: may he freeze this Big Mike now? Line of sight is the caller's raycast, done only when this says yes.
-- flatDist = horizontal distance, dy = height difference (both sheriff root -> killer root).
function SpecialsLogic.sheriffCanStun(
	used: boolean,
	following: boolean,
	hunting: boolean,
	stunned: boolean,
	flatDist: number,
	dy: number,
	range: number
): boolean
	return not used
		and following
		and hunting
		and not stunned
		and flatDist <= range
		and math.abs(dy) <= SpecialsLogic.SHERIFF_MAX_DY
end

function SpecialsLogic.newNurse(): NurseState
	return { readyAt = nil, woundedSince = nil }
end

-- Nurse: one tick (mutates s). Returns true when she heals her hero now. She needs her hero wounded AND within
-- reach for `delay` seconds in a row (she patches them up, not instantly mid-hit), and at most one heal every
-- `every` seconds. The cooldown survives her going home and following again, so re-warning her is no exploit.
function SpecialsLogic.nurseStep(
	s: NurseState,
	now: number,
	following: boolean,
	wounded: boolean,
	near: boolean,
	every: number,
	delay: number
): boolean
	if not (following and wounded and near) then
		s.woundedSince = nil
		return false
	end
	local since = s.woundedSince or now
	s.woundedSince = since
	if now - since < delay or now < (s.readyAt or -math.huge) then
		return false
	end
	s.readyAt = now + every
	s.woundedSince = nil
	return true
end

-- Config sanity (used by the Lune spec): returns false and a reason for the first problem found.
function SpecialsLogic.validate(cfg: SpecialsConfig, residentsCount: number): (boolean, string?)
	if cfg.count < 0 or cfg.count ~= math.floor(cfg.count) then
		return false, "count must be a whole number >= 0"
	end
	if cfg.count > residentsCount then
		return false, "more specials than townsfolk"
	end
	local keys = SpecialsLogic.roleKeys(cfg.roles)
	if cfg.count > #keys then
		return false, "more specials than roles"
	end
	for _, k in keys do
		local def = cfg.roles[k]
		if not string.match(k, "^%u%a*$") then
			return false, `role key {k} must be one capitalised word`
		end
		if type(def.name) ~= "string" or def.name == "" or type(def.perk) ~= "string" or def.perk == "" then
			return false, `role {k} needs a name and a perk`
		end
	end
	for _, field in { "sheriffStunRange", "nurseHealEvery", "nurseHealRange", "mayorAlarm" } do
		local v = (cfg :: any)[field]
		if type(v) ~= "number" or v <= 0 then
			return false, `{field} must be > 0`
		end
	end
	if type(cfg.nurseHealDelay) ~= "number" or cfg.nurseHealDelay < 0 then
		return false, "nurseHealDelay must be >= 0"
	end
	return true, nil
end

return SpecialsLogic
