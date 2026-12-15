--!strict
-- template: group-bonus@1
-- Lune spec for GroupBonusLogic (engine-free). Runs in place inside the template AND when copied to a game:
--   template: lune run templates/group-bonus/tests/groupbonus.spec.luau   (requires ../shared/GroupBonusLogic)
--   game:     lune run tests/lune/groupbonus.spec.luau                    (requires ../../src/shared/GroupBonusLogic)
local process = require("@lune/process")

local function load(): any
	local ok, m = pcall(function()
		return require("../../src/shared/GroupBonusLogic")
	end)
	if ok then
		return m
	end
	return require("../shared/GroupBonusLogic")
end
local Logic = load()

local failures, count = 0, 0
local function check(name: string, cond: boolean, detail: string?)
	count += 1
	if not cond then
		failures += 1
		print(`FAIL {name}{if detail then " :: " .. detail else ""}`)
	end
end

-- config
local cfg = Logic.sanitize({ groupId = 129038546, bonusPct = 10 })
check("sanitize keeps valid", cfg.groupId == 129038546 and cfg.bonusPct == 10 and cfg.label == "rewards")
check("sanitize label", Logic.sanitize({ groupId = 1, bonusPct = 10, label = "Cash" }).label == "Cash")
check(
	"sanitize long label",
	Logic.sanitize({ groupId = 1, bonusPct = 10, label = string.rep("x", 25) }).label == "rewards"
)
check("sanitize nil -> off", Logic.sanitize(nil).groupId == 0 and not Logic.enabled(Logic.sanitize(nil)))
check("sanitize groupId 0 -> off", not Logic.enabled(Logic.sanitize({ groupId = 0, bonusPct = 10 })))
check("sanitize fractional id", Logic.sanitize({ groupId = 1.5, bonusPct = 10 }).groupId == 0)
check("sanitize negative id", Logic.sanitize({ groupId = -4, bonusPct = 10 }).groupId == 0)
check("sanitize string id", Logic.sanitize({ groupId = "129038546", bonusPct = 10 }).groupId == 0)
check("sanitize NaN pct", Logic.sanitize({ groupId = 1, bonusPct = 0 / 0 }).bonusPct == 0)
check("sanitize clamps pct", Logic.sanitize({ groupId = 1, bonusPct = 500 }).bonusPct == 100)
check("enabled", Logic.enabled(cfg))

-- multiplier
check("member x1.10", math.abs(Logic.multiplier("member", 10) - 1.1) < 1e-12)
for _, st in { "unknown", "not-member", "request-pending", "pending-rejoin", "bogus" } do
	check(`{st} x1`, Logic.multiplier(st, 10) == 1)
end
check("member NaN pct x1", Logic.multiplier("member", 0 / 0) == 1)
check("member huge pct clamps", Logic.multiplier("member", 1e9) == 2)
check("member 0 pct x1", Logic.multiplier("member", 0) == 1)

-- ensureData
local data: any = {}
local g = Logic.ensureData(data)
check("ensureData creates", data.group == g and g.rewarded == false and g.verifiedAt == 0 and g.state == "")
data.group = { rewarded = "yes", verifiedAt = 0 / 0, state = 5 }
g = Logic.ensureData(data)
check("ensureData fixes types", g.rewarded == false and g.verifiedAt == 0 and g.hintAt == 0 and g.state == "")
data.group = { rewarded = true, verifiedAt = 7, hintAt = 3, state = "member" }
g = Logic.ensureData(data)
check("ensureData keeps", g.rewarded == true and g.verifiedAt == 7 and g.state == "member")

-- join-time check
check("load ok member", Logic.fromLoadCheck(true, true, "") == "member")
check("load ok not", Logic.fromLoadCheck(true, false, "") == "not-member")
check("load error unknown", Logic.fromLoadCheck(false, nil, "member") == "unknown")
check("load keeps pending request", Logic.fromLoadCheck(true, false, "request-pending") == "request-pending")
check("load pending-rejoin but not member", Logic.fromLoadCheck(true, false, "pending-rejoin") == "not-member")
check("load truthy non-true", Logic.fromLoadCheck(true, 1, "") == "not-member")

-- hints
local s = Logic.newSession()
local d, why = Logic.decideHint(s, "Bogus", 100)
check("bad status ignored", d == "ignore" and why == "bad-status")
check("bad status keeps rate window", s.lastHintAt == -math.huge)
d = Logic.decideHint(s, 42, 100)
check("non-string ignored", d == "ignore")
d = Logic.decideHint(s, "Joined", 100)
check("joined -> check", d == "check" and s.lastHintAt == 100)
d, why = Logic.decideHint(s, "Joined", 105)
check("rate limited", d == "ignore" and why == "rate")
d = Logic.decideHint(s, "None", 111)
check("declined ignored", d == "ignore" and s.lastHintAt == 111)
d = Logic.decideHint(s, "JoinRequestPending", 122)
check("request pending", d == "pending")
s.busy = true
d, why = Logic.decideHint(s, "AlreadyMember", 140)
check("busy ignored", d == "ignore" and why == "busy")
s.busy = false
s.checks = Logic.MAX_CHECKS
d, why = Logic.decideHint(s, "AlreadyMember", 160)
check("budget -> rejoin", d == "rejoin" and why == "budget")
s.state = "member"
d, why = Logic.decideHint(s, "Joined", 200)
check("member ignores hints", d == "ignore" and why == "already-member")

-- ladder + budget
local fresh = Logic.newSession()
local steps = Logic.ladderSteps(fresh)
check("ladder 3 steps", #steps == 3 and steps[1].step == "roles" and steps[2].delay == 5 and steps[3].step == "groups")
fresh.checks = 3
steps = Logic.ladderSteps(fresh)
check("budget leaves 1 step", #steps == 1 and steps[1].step == "roles")
fresh.checks = 4
check("budget exhausted", #Logic.ladderSteps(fresh) == 0)
check("ladder never exceeds MAX", Logic.MAX_CHECKS >= #Logic.LADDER)
check("afterLadder found", Logic.afterLadder(true) == "member")
check("afterLadder not found", Logic.afterLadder(false) == "pending-rejoin")

-- API result parsing
check("roles member", Logic.rolesSayMember({ IsMember = true, Roles = {} }))
check("roles not member", not Logic.rolesSayMember({ IsMember = false }))
check("roles junk", not Logic.rolesSayMember(nil) and not Logic.rolesSayMember({ IsMember = "true" }))
local groups = { { Id = 5, Name = "a" }, { Id = 129038546, Name = "b" } }
check("groups contain", Logic.groupsContain(groups, 129038546))
check("groups missing", not Logic.groupsContain(groups, 7))
check("groups junk", not Logic.groupsContain("x", 5) and not Logic.groupsContain({ 5 }, 5))
check("groups id 0", not Logic.groupsContain({ { Id = 0 } }, 0))

-- reward guard
check("reward once", Logic.shouldReward("member", { rewarded = false, verifiedAt = 0, hintAt = 0, state = "" }))
check("no second reward", not Logic.shouldReward("member", { rewarded = true, verifiedAt = 0, hintAt = 0, state = "" }))
check("no reward unverified", not Logic.shouldReward("pending-rejoin", Logic.ensureData({})))

-- rejoin + telemetry path
local r = Logic.newSession()
check("rejoin only when pending", not Logic.canRejoin(r))
r.state = "pending-rejoin"
check("rejoin allowed", Logic.canRejoin(r))
r.rejoining = true
check("rejoin once", not Logic.canRejoin(r))
check("path rejoin", Logic.verifiedPath("pending-rejoin", "session") == "rejoin")
check("path session", Logic.verifiedPath("", "session") == "session")
check("path roles", Logic.verifiedPath("pending-rejoin", "roles") == "roles")

-- chip text
local off = Logic.chip(Logic.sanitize(nil), "unknown", "", nil)
check("chip hidden when disabled", not off.visible and off.action == "none")
local c = Logic.chip(cfg, "not-member", "3 Keys", nil)
check("chip join", c.visible and c.action == "join" and string.find(c.text, "+10%", 1, true) ~= nil)
check("chip reward text", string.find(c.text, "3 Keys", 1, true) ~= nil)
check("chip no reward text", string.find(Logic.chip(cfg, "unknown", "", nil).text, " + ", 1, true) == nil)
c = Logic.chip(cfg, "pending-rejoin", "", nil)
check("chip rejoin", c.action == "rejoin" and string.find(c.text, "Rejoin to switch on +10%", 1, true) ~= nil)
check("chip request pending", Logic.chip(cfg, "request-pending", "", nil).action == "join")
check("chip member hidden", not Logic.chip(cfg, "member", "", nil).visible)
check("chip member shown", Logic.chip(cfg, "member", "", false).visible)
check("formatPct int", Logic.formatPct(10) == "10")
check("formatPct frac", Logic.formatPct(12.5) == "12.5")

print(`groupbonus.spec: {count - failures}/{count} passed`)
if failures > 0 then
	process.exit(1)
end
