--!strict
-- template: group-bonus@1
-- GroupBonus: the factory group-join bonus (owner rule 2026-10-12: every game ships one).
-- A persistent payout bonus while the player is a SERVER-VERIFIED group member, plus a one-time reward guarded by
-- data.group.rewarded. Never required to play. The client can only HINT that it joined; the hint never grants,
-- it only lets the server run its own checks (see templates/group-bonus/README.md for the API facts + ladder).
-- Copy to: src/server/Services/GroupBonus.luau and add "GroupBonus" to ORDER (after DataService + RemoteGate).
--
-- ctx contract (read in Init/Start):
--   ctx.Services.DataService.Get(player) -> data?        profile data table (data.group is created if missing)
--   ctx.Services.DataService.OnLoaded(fn(player, data))  runs once per loaded profile (and for already-loaded)
--   ctx.Services.RemoteGate.On(name, handler, {rate, burst}) / .Notify(player, text, kind?) (Notify optional)
--   ctx.Net.GroupJoinHint / ctx.Net.RejoinRequest       client->server remote names (default to those strings)
--   ctx.Group = Group.json {groupId, bonusPct, label?}  (fallback ctx.Config.Group)
--   ctx.GroupRewards = { grant(player, data) -> boolean?, describe() -> string }  game-specific one-time reward;
--       grant returns false ONLY when it changed nothing (the reward is then retried next verification)
--   ctx.Services.Telemetry.Custom(player, name, value?)  optional
-- Player attributes: GroupMember (bool), GroupState ("unknown"|"member"|"not-member"|"request-pending"|
--   "pending-rejoin"), GroupRewardText (string, "" once rewarded).
local Players = game:GetService("Players")
local GroupService = game:GetService("GroupService")
local TeleportService = game:GetService("TeleportService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Logic = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GroupBonusLogic"))

local GroupBonus = {}
local ctx: any
local cfg: Logic.Config = Logic.sanitize(nil)
local sessions: { [Player]: Logic.Session } = {}
local changedCallbacks: { (Player, string) -> () } = {}

local function telemetry(player: Player, name: string, value: any?)
	local t = ctx.Services.Telemetry
	if t and t.Custom then
		pcall(t.Custom, player, name, value)
	end
end

local function notify(player: Player, text: string)
	local rg = ctx.Services.RemoteGate
	if rg and rg.Notify then
		pcall(rg.Notify, player, text, "info")
	end
end

local function describe(): string
	local rewards = ctx.GroupRewards
	if rewards and rewards.describe then
		local ok, text = pcall(rewards.describe)
		if ok and type(text) == "string" then
			return text
		end
	end
	return ""
end

local function setState(player: Player, state: Logic.State)
	local s = sessions[player]
	if not s then
		return
	end
	local prev = s.state
	s.state = state
	player:SetAttribute("GroupState", state)
	player:SetAttribute("GroupMember", state == "member")
	local data = ctx.Services.DataService.Get(player)
	if data then
		local g = Logic.ensureData(data)
		if state == "member" then
			g.verifiedAt = os.time()
		end
		if state ~= "unknown" then -- keep the last KNOWN state across sessions (rejoin path, pending requests)
			g.state = state
		end
	end
	if prev ~= state then
		for _, fn in changedCallbacks do
			task.spawn(fn, player, state)
		end
	end
end

local function maybeReward(player: Player)
	local s = sessions[player]
	local data = ctx.Services.DataService.Get(player)
	local rewards = ctx.GroupRewards
	if not s or not data or not rewards or not rewards.grant then
		return
	end
	local g = Logic.ensureData(data)
	if not Logic.shouldReward(s.state, g) then
		return
	end
	g.rewarded = true -- mark first: an error inside grant must never lead to a second grant
	local ok, res = pcall(rewards.grant, player, data)
	if ok and res == false then
		g.rewarded = false
		return
	end
	if not ok then
		warn(`[GroupBonus] reward grant failed for {player.UserId}: {res}`)
	end
	player:SetAttribute("GroupRewardText", "")
	telemetry(player, "GroupRewardGranted")
	local text = describe()
	notify(player, if text ~= "" then `Thanks for joining! You got {text}` else "Thanks for joining the group!")
end

local function verified(player: Player, path: string)
	local data = ctx.Services.DataService.Get(player)
	local stored = if data then Logic.ensureData(data).state else nil
	setState(player, "member")
	telemetry(player, "GroupVerified", Logic.verifiedPath(stored, path))
	maybeReward(player)
end

-- Join-time check. Player:IsInGroupAsync is cached on this server for the whole session, so it is only
-- trusted here (at join); later checks use the hint ladder.
local function loadCheck(player: Player)
	if player.UserId <= 0 then -- Studio "Player1" test clients: no web identity, never call the API
		setState(player, "not-member")
		return
	end
	for _ = 1, Logic.LOAD_ROUNDS do
		local ok, member = false, false
		for attempt = 1, Logic.LOAD_TRIES do
			local okCall, res = pcall(player.IsInGroupAsync, player, cfg.groupId)
			if okCall then
				ok, member = true, res == true
				break
			end
			task.wait(attempt)
		end
		local s = sessions[player]
		if player.Parent ~= Players or not s then
			return
		end
		if s.state == "member" then -- a hint ladder (or test hook) verified meanwhile
			return
		end
		if ok then
			local data = ctx.Services.DataService.Get(player)
			local stored = if data then Logic.ensureData(data).state else nil
			local state: Logic.State = Logic.fromLoadCheck(true, member, stored)
			if state == "member" then
				verified(player, "session")
			elseif s.lastHintAt == -math.huge then -- a hint already moved the state on; don't clobber it
				setState(player, state)
			end
			return
		end
		setState(player, "unknown")
		task.wait(Logic.LOAD_RETRY_SECONDS)
	end
end

local function runLadder(player: Player, s: Logic.Session)
	s.busy = true
	local foundPath: string? = nil
	for _, step in Logic.ladderSteps(s) do
		if step.delay > 0 then
			task.wait(step.delay)
		end
		if player.Parent ~= Players or sessions[player] ~= s then
			s.busy = false
			return
		end
		s.checks += 1
		local found = false
		if step.step == "groups" then
			local ok, list = pcall(GroupService.GetGroupsAsync, GroupService, player.UserId)
			found = ok and Logic.groupsContain(list, cfg.groupId)
		else
			local ok, roles = pcall(GroupService.GetRolesInGroupAsync, GroupService, player.UserId, cfg.groupId)
			found = ok and Logic.rolesSayMember(roles)
		end
		if found then
			foundPath = step.step
			break
		end
	end
	s.busy = false
	if foundPath then
		verified(player, foundPath)
	else
		setState(player, Logic.afterLadder(false))
		notify(player, `You're in! Rejoin to switch on +{Logic.formatPct(cfg.bonusPct)}%`)
	end
end

local function onHint(player: Player, statusName: any)
	local s = sessions[player]
	if not s or not Logic.enabled(cfg) or player.UserId <= 0 then
		return
	end
	local decision = Logic.decideHint(s, statusName, os.clock())
	if decision == "ignore" then
		return
	end
	telemetry(player, "GroupJoinHint", statusName)
	local data = ctx.Services.DataService.Get(player)
	if data then
		Logic.ensureData(data).hintAt = os.time()
	end
	if decision == "pending" then
		setState(player, "request-pending")
	elseif decision == "rejoin" then
		setState(player, "pending-rejoin")
	else
		runLadder(player, s)
	end
end

local function onRejoin(player: Player)
	local s = sessions[player]
	if not s or not Logic.canRejoin(s) then
		return
	end
	if RunService:IsStudio() then
		notify(player, "Rejoin isn't available in Studio: stop and start the test instead.")
		return
	end
	s.rejoining = true
	telemetry(player, "GroupRejoin")
	local ok, err = pcall(TeleportService.TeleportAsync, TeleportService, game.PlaceId, { player })
	if not ok then
		s.rejoining = false
		warn(`[GroupBonus] rejoin teleport failed for {player.UserId}: {err}`)
		notify(player, "Couldn't rejoin right now. Leave and join again to switch the bonus on.")
	end
end

function GroupBonus.Init(c: any)
	ctx = c
	cfg = Logic.sanitize(c.Group or (c.Config and c.Config.Group))
	assert(ctx.Services.DataService and ctx.Services.RemoteGate, "GroupBonus needs DataService and RemoteGate")
	if not Logic.enabled(cfg) then
		warn("[GroupBonus] Group.json groupId is 0: group bonus disabled")
	end
	if not ctx.GroupRewards then
		warn("[GroupBonus] ctx.GroupRewards missing: no one-time reward will be granted")
	end
end

function GroupBonus.Start()
	local net = ctx.Net or {}
	local rg = ctx.Services.RemoteGate
	rg.On(net.GroupJoinHint or "GroupJoinHint", onHint, { rate = 0.1, burst = 1 })
	rg.On(net.RejoinRequest or "RejoinRequest", onRejoin, { rate = 0.1, burst = 1 })
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)
	ctx.Services.DataService.OnLoaded(function(player: Player, data: any)
		if sessions[player] then
			return
		end
		local s = Logic.newSession()
		sessions[player] = s
		local g = Logic.ensureData(data)
		player:SetAttribute("GroupRewardText", if g.rewarded then "" else describe())
		player:SetAttribute("GroupState", s.state)
		player:SetAttribute("GroupMember", false)
		if Logic.enabled(cfg) then
			loadCheck(player)
		end
	end)
end

-- True only while membership is server-verified this session.
function GroupBonus.IsMember(player: Player): boolean
	local s = sessions[player]
	return s ~= nil and s.state == "member"
end

-- Payout multiplier for this player: 1 + bonusPct/100 while verified, else 1.
function GroupBonus.Multiplier(player: Player): number
	local s = sessions[player]
	return Logic.multiplier(if s then s.state else "unknown", cfg.bonusPct)
end

function GroupBonus.State(player: Player): string
	local s = sessions[player]
	return if s then s.state else "unknown"
end

function GroupBonus.BonusPct(): number
	return cfg.bonusPct
end

-- Register fn(player, newState); e.g. to refresh a multiplier attribute when the bonus switches on.
function GroupBonus.OnChanged(fn: (Player, string) -> ())
	table.insert(changedCallbacks, fn)
end

-- Studio-only test hook (TestHooks group(state)): force a state; "member" runs the normal verify + reward path.
function GroupBonus.SetStateForTest(player: Player, state: string)
	assert(RunService:IsStudio(), "SetStateForTest is Studio-only")
	assert(Logic.STATES[state], `unknown group state {state}`)
	local s = sessions[player]
	if not s then
		return
	end
	if state == "member" then
		verified(player, "test")
	else
		setState(player, state :: Logic.State)
	end
end

return GroupBonus
