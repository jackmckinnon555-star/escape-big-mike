--!strict
-- template: group-bonus@1
-- GroupBonusLogic: the pure, engine-free half of the group join bonus. No Roblox globals, no yields, no clock:
-- callers pass `now`. Required by the server service (GroupBonus), the client chip (GroupBonusClient) and the
-- Lune spec (tests/lune/groupbonus.spec.luau), so every rule below is unit-tested outside Roblox.
-- Copy to: src/shared/GroupBonusLogic.luau (ReplicatedStorage.Shared.GroupBonusLogic).

local Logic = {}

export type State = "unknown" | "member" | "not-member" | "request-pending" | "pending-rejoin"
export type Config = { groupId: number, bonusPct: number, label: string }
export type GroupData = { rewarded: boolean, verifiedAt: number, hintAt: number, state: string }
export type Session = {
	state: State,
	checks: number, -- group API calls made because of client hints this session (cap MAX_CHECKS)
	lastHintAt: number, -- `now` of the last accepted hint (-inf before the first)
	busy: boolean, -- a hint-triggered check ladder is running
	rejoining: boolean, -- a rejoin teleport is in flight
}
export type HintDecision = "check" | "pending" | "rejoin" | "ignore"
export type LadderStep = { step: string, delay: number }
export type Chip = { visible: boolean, text: string, action: "join" | "rejoin" | "none" }

Logic.MAX_CHECKS = 4 -- hint-triggered group API calls per player per session
Logic.HINT_GAP = 10 -- seconds between accepted hints (RemoteGate also rate-limits at 0.1/s)
Logic.LOAD_TRIES = 3 -- IsInGroupAsync attempts per load round (1 call + 2 retries)
Logic.LOAD_ROUNDS = 3 -- load rounds before giving up for the session (state stays "unknown")
Logic.LOAD_RETRY_SECONDS = 60
Logic.BONUS_MIN = 5 -- factory band for bonusPct (factory_lint warns outside it)
Logic.BONUS_MAX = 25

-- The check ladder run after a client says it joined. Step 1 is the first GetRolesInGroupAsync call for this
-- user on this server (fresh); step 2 retries it after 5 s; step 3 scans GetGroupsAsync. All fail -> rejoin.
Logic.LADDER = table.freeze({
	table.freeze({ step = "roles", delay = 0 }),
	table.freeze({ step = "roles-retry", delay = 5 }),
	table.freeze({ step = "groups", delay = 0 }),
}) :: { LadderStep }

-- Enum.GroupMembershipStatus item names, the only values GroupJoinHint accepts.
Logic.HINTS = table.freeze({ Joined = true, AlreadyMember = true, JoinRequestPending = true, None = true }) :: {
	[string]: boolean,
}
Logic.STATES = table.freeze({
	unknown = true,
	member = true,
	["not-member"] = true,
	["request-pending"] = true,
	["pending-rejoin"] = true,
}) :: { [string]: boolean }

local function isFiniteNumber(v: any): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- Normalise a raw Group.json table. Anything invalid becomes groupId 0 (feature off) / bonusPct 0.
-- Optional `label` (<= 24 chars) names what the bonus boosts in the chip text ("Cash"); default "rewards".
function Logic.sanitize(raw: any): Config
	local groupId, bonusPct, label = 0, 0, "rewards"
	if type(raw) == "table" then
		local g, b, l = raw.groupId, raw.bonusPct, raw.label
		if type(l) == "string" and #l > 0 and #l <= 24 then
			label = l
		end
		if isFiniteNumber(g) and g > 0 and g == math.floor(g) then
			groupId = g
		end
		if isFiniteNumber(b) then
			bonusPct = math.clamp(b, 0, 100)
		end
	end
	return { groupId = groupId, bonusPct = bonusPct, label = label }
end

function Logic.enabled(cfg: Config): boolean
	return cfg.groupId > 0 and cfg.bonusPct >= 0
end

-- Payout multiplier: 1 + bonusPct/100 only while the membership is server-verified this session.
function Logic.multiplier(state: string, bonusPct: number): number
	if state ~= "member" or not isFiniteNumber(bonusPct) then
		return 1
	end
	return 1 + math.clamp(bonusPct, 0, 100) / 100
end

function Logic.newSession(): Session
	return { state = "unknown", checks = 0, lastHintAt = -math.huge, busy = false, rejoining = false }
end

-- Make sure data.group exists with the right field types (games without it in their template still work).
function Logic.ensureData(data: any): GroupData
	local g = data.group
	if type(g) ~= "table" then
		g = {}
		data.group = g
	end
	if type(g.rewarded) ~= "boolean" then
		g.rewarded = false
	end
	if not isFiniteNumber(g.verifiedAt) then
		g.verifiedAt = 0
	end
	if not isFiniteNumber(g.hintAt) then
		g.hintAt = 0
	end
	if type(g.state) ~= "string" then
		g.state = ""
	end
	return g :: GroupData
end

-- Result of the join-time Player:IsInGroupAsync round. `stored` is data.group.state from the last session:
-- a still-pending join request stays "request-pending" instead of falling back to "not-member".
function Logic.fromLoadCheck(ok: boolean, isMember: any, stored: string?): State
	if not ok then
		return "unknown"
	end
	if isMember == true then
		return "member"
	end
	if stored == "request-pending" then
		return "request-pending"
	end
	return "not-member"
end

-- Decide what a GroupJoinHint does. Mutates session.lastHintAt when the hint is accepted (not when ignored).
-- The hint NEVER grants anything: "check" only allows the server to run its own checks.
function Logic.decideHint(session: Session, statusName: any, now: number): (HintDecision, string)
	if type(statusName) ~= "string" or not Logic.HINTS[statusName] then
		return "ignore", "bad-status"
	end
	if session.state == "member" then
		return "ignore", "already-member"
	end
	if session.busy then
		return "ignore", "busy"
	end
	if now - session.lastHintAt < Logic.HINT_GAP then
		return "ignore", "rate"
	end
	session.lastHintAt = now
	if statusName == "None" then
		return "ignore", "declined"
	end
	if statusName == "JoinRequestPending" then
		return "pending", "request-pending"
	end
	if session.checks >= Logic.MAX_CHECKS then
		return "rejoin", "budget"
	end
	return "check", "joined"
end

-- The ladder steps still affordable within the per-session check budget.
function Logic.ladderSteps(session: Session): { LadderStep }
	local out = {}
	local left = Logic.MAX_CHECKS - session.checks
	for _, s in Logic.LADDER do
		if #out >= left then
			break
		end
		table.insert(out, s)
	end
	return out
end

function Logic.afterLadder(found: boolean): State
	return if found then "member" else "pending-rejoin"
end

-- GetRolesInGroupAsync result -> member? Accepts only an explicit IsMember == true.
function Logic.rolesSayMember(result: any): boolean
	return type(result) == "table" and result.IsMember == true
end

-- GetGroupsAsync result (array of {Id, Name, Rank, ...}) -> contains groupId?
function Logic.groupsContain(list: any, groupId: number): boolean
	if type(list) ~= "table" or groupId <= 0 then
		return false
	end
	for _, g in list do
		if type(g) == "table" and (g.Id == groupId or g.id == groupId) then
			return true
		end
	end
	return false
end

-- One-time reward: only for a verified member who has never been rewarded on this account.
function Logic.shouldReward(state: string, data: GroupData): boolean
	return state == "member" and data.rewarded ~= true
end

function Logic.canRejoin(session: Session): boolean
	return session.state == "pending-rejoin" and not session.rejoining
end

-- Telemetry path for a verification: a "session" check that follows a stored pending-rejoin is the rejoin path.
function Logic.verifiedPath(stored: string?, path: string): string
	if path == "session" and stored == "pending-rejoin" then
		return "rejoin"
	end
	return path
end

function Logic.formatPct(pct: number): string
	if not isFiniteNumber(pct) then
		return "0"
	end
	if pct == math.floor(pct) then
		return string.format("%d", pct)
	end
	return string.format("%.1f", pct)
end

-- What the client chip shows for a state. rewardText is the game's GroupRewards.describe() (empty once rewarded).
function Logic.chip(cfg: Config, state: string, rewardText: string?, hideWhenMember: boolean?): Chip
	if not Logic.enabled(cfg) then
		return { visible = false, text = "", action = "none" }
	end
	local pct = Logic.formatPct(cfg.bonusPct)
	if state == "member" then
		return { visible = hideWhenMember == false, text = `Group bonus +{pct}% on`, action = "none" }
	end
	if state == "pending-rejoin" then
		return { visible = true, text = `You're in! Rejoin to switch on +{pct}%`, action = "rejoin" }
	end
	if state == "request-pending" then
		return {
			visible = true,
			text = `Join request sent. +{pct}% switches on once it's accepted`,
			action = "join",
		}
	end
	local extra = if rewardText and rewardText ~= "" then ` + {rewardText}` else ""
	return { visible = true, text = `Join our group: +{pct}% {cfg.label}{extra}`, action = "join" }
end

return Logic
