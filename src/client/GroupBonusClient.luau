--!strict
-- template: group-bonus@1
-- GroupBonusClient: the non-modal group chip/card. The game's HUD decides WHERE and WHEN it shows (e.g. after
-- the 2nd smash, once per session); this module owns WHAT it says and the join/rejoin flow:
--   Join   -> GroupService:PromptJoinAsync(groupId) (client-only, in pcall) -> fire GroupJoinHint(status.Name).
--             The hint never grants anything; the server verifies on its own (see server GroupBonus).
--   Rejoin -> fire RejoinRequest (only offered in state "pending-rejoin"); the server teleports to a new server.
-- Copy to: src/client/GroupBonusClient.luau and require it from the client entry (factory_lint checks this):
--   local GroupBonusClient = require(script:WaitForChild("GroupBonusClient"))
--   local chip = GroupBonusClient.mount({ parent = hudScreenGui, position = UDim2.fromScale(0.5, 0.12) })
--   chip.setVisible(true) -- when the HUD wants the card; it hides itself while the player is a verified member
-- Reads player attributes GroupState / GroupRewardText (set by the server) and Shared.Config.Group.
local Players = game:GetService("Players")
local GroupService = game:GetService("GroupService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Logic = require(Shared:WaitForChild("GroupBonusLogic"))

local GroupBonusClient = {}

export type Theme = { background: Color3?, accent: Color3?, text: Color3?, font: Enum.Font? }
export type Options = {
	parent: Instance,
	size: UDim2?,
	position: UDim2?,
	anchorPoint: Vector2?,
	config: { groupId: number, bonusPct: number, label: string? }?, -- default: Shared.Config.Group
	remotesFolder: string?, -- default "Remotes" (Net.FOLDER)
	hintRemote: string?, -- default "GroupJoinHint"
	rejoinRemote: string?, -- default "RejoinRequest"
	hideWhenMember: boolean?, -- default true
	onPromptOpened: (() -> ())?, -- e.g. GamepadMenu.promptOpened before any Roblox prompt
	onDismiss: (() -> ())?, -- the card's "x" was pressed (HUD bookkeeping: once per session, cooldowns)
	theme: Theme?,
}
export type Chip = {
	frame: Frame,
	refresh: () -> (),
	setVisible: (visible: boolean) -> (),
	prompt: () -> string?,
	destroy: () -> (),
}

local player = Players.LocalPlayer
local prompting = false

local function loadConfig(opts: Options?): Logic.Config
	if opts and opts.config then
		return Logic.sanitize(opts.config)
	end
	local ok, raw = pcall(function()
		return (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Group"))
	end)
	return Logic.sanitize(if ok then raw else nil)
end

local function remote(opts: Options?, key: "hint" | "rejoin"): RemoteEvent?
	local folder = ReplicatedStorage:WaitForChild(opts and opts.remotesFolder or "Remotes", 10)
	if not folder then
		return nil
	end
	local name = if key == "hint"
		then (opts and opts.hintRemote or "GroupJoinHint")
		else (opts and opts.rejoinRemote or "RejoinRequest")
	local r = folder:WaitForChild(name, 10)
	return if r and r:IsA("RemoteEvent") then r else nil
end

-- Open the Roblox group join prompt and hint the server. Returns the Enum.GroupMembershipStatus name, or nil
-- when the prompt could not be shown (disabled, already prompting, or the call failed).
function GroupBonusClient.prompt(opts: Options?): string?
	local cfg = loadConfig(opts)
	if not Logic.enabled(cfg) or prompting then
		return nil
	end
	prompting = true
	if opts and opts.onPromptOpened then
		pcall(opts.onPromptOpened)
	end
	local ok, status = pcall(GroupService.PromptJoinAsync, GroupService, cfg.groupId)
	prompting = false
	if not ok or typeof(status) ~= "EnumItem" then
		return nil
	end
	local name = (status :: EnumItem).Name
	local hint = remote(opts, "hint")
	if hint then
		hint:FireServer(name)
	end
	return name
end

-- Ask the server to rejoin (teleport to a new server) so the bonus switches on. Only valid in "pending-rejoin".
function GroupBonusClient.rejoin(opts: Options?)
	if player:GetAttribute("GroupState") ~= "pending-rejoin" then
		return
	end
	local r = remote(opts, "rejoin")
	if r then
		r:FireServer()
	end
end

-- The chip text/action for the current attributes (for HUDs that draw their own card).
function GroupBonusClient.describe(opts: Options?): Logic.Chip
	local state = player:GetAttribute("GroupState")
	local rewardText = player:GetAttribute("GroupRewardText")
	return Logic.chip(
		loadConfig(opts),
		if type(state) == "string" then state else "unknown",
		if type(rewardText) == "string" then rewardText else "",
		if opts then opts.hideWhenMember else nil
	)
end

-- Build the default card under opts.parent. Instance names (GroupBonusChip / Text / Action / Close) are stable
-- for automation and controller selection.
function GroupBonusClient.mount(opts: Options): Chip
	local theme: Theme = opts.theme or {}
	local wanted = false
	local checkingUntil = 0
	local messageUntil = 0
	local message = ""

	local frame = Instance.new("Frame")
	frame.Name = "GroupBonusChip"
	frame.Size = opts.size or UDim2.fromScale(0.34, 0.09)
	frame.Position = opts.position or UDim2.fromScale(0.5, 0.12)
	frame.AnchorPoint = opts.anchorPoint or Vector2.new(0.5, 0)
	frame.BackgroundColor3 = theme.background or Color3.fromRGB(28, 32, 48)
	frame.BackgroundTransparency = 0.1
	frame.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.25, 0)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = theme.accent or Color3.fromRGB(255, 200, 60)
	stroke.Parent = frame

	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(0.04, 0.12)
	label.Size = UDim2.fromScale(0.6, 0.76)
	label.Font = theme.font or Enum.Font.GothamBold
	label.TextColor3 = theme.text or Color3.new(1, 1, 1)
	label.TextScaled = true
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = frame

	local action = Instance.new("TextButton")
	action.Name = "Action"
	action.Position = UDim2.fromScale(0.66, 0.16)
	action.Size = UDim2.fromScale(0.24, 0.68)
	action.BackgroundColor3 = theme.accent or Color3.fromRGB(255, 200, 60)
	action.Font = theme.font or Enum.Font.GothamBold
	action.TextColor3 = Color3.fromRGB(30, 30, 30)
	action.TextScaled = true
	action.Selectable = true
	action.Parent = frame
	local actionCorner = Instance.new("UICorner")
	actionCorner.CornerRadius = UDim.new(0.3, 0)
	actionCorner.Parent = action

	local close = Instance.new("TextButton")
	close.Name = "Close"
	close.Text = "x"
	close.Position = UDim2.fromScale(0.92, 0.1)
	close.Size = UDim2.fromScale(0.06, 0.4)
	close.BackgroundTransparency = 1
	close.Font = theme.font or Enum.Font.GothamBold
	close.TextColor3 = theme.text or Color3.new(1, 1, 1)
	close.TextScaled = true
	close.Selectable = true
	close.Parent = frame

	local current: Logic.Chip = GroupBonusClient.describe(opts)

	local function refresh()
		current = GroupBonusClient.describe(opts)
		local now = os.clock()
		if now < messageUntil then
			label.Text = message
		elseif now < checkingUntil then
			label.Text = "Checking your membership..."
		else
			label.Text = current.text
		end
		action.Visible = current.action ~= "none" and now >= checkingUntil
		action.Text = if current.action == "rejoin" then "Rejoin" else "Join"
		action.Active = not prompting
		frame.Visible = wanted and current.visible
	end

	local function flash(text: string, seconds: number)
		message = text
		messageUntil = os.clock() + seconds
		refresh()
		task.delay(seconds + 0.05, refresh)
	end

	local function doPrompt(): string?
		local status = GroupBonusClient.prompt(opts)
		if status == nil then
			if Logic.enabled(loadConfig(opts)) then
				flash("Couldn't open the group prompt. Try again in a moment.", 4)
			end
		elseif status == "Joined" or status == "AlreadyMember" then
			checkingUntil = os.clock() + 12 -- the server ladder takes ~5 s; GroupState changes end it early
			refresh()
			task.delay(12.05, refresh)
		else
			refresh()
		end
		return status
	end

	local connections = {
		action.Activated:Connect(function()
			if current.action == "rejoin" then
				GroupBonusClient.rejoin(opts)
				flash("Rejoining...", 6)
			elseif current.action == "join" then
				doPrompt()
			end
		end),
		close.Activated:Connect(function()
			wanted = false
			refresh()
			if opts.onDismiss then
				pcall(opts.onDismiss)
			end
		end),
		player:GetAttributeChangedSignal("GroupState"):Connect(function()
			checkingUntil = 0
			refresh()
		end),
		player:GetAttributeChangedSignal("GroupRewardText"):Connect(refresh),
	}

	frame.Parent = opts.parent
	refresh()

	return {
		frame = frame,
		refresh = refresh,
		setVisible = function(visible: boolean)
			wanted = visible
			refresh()
		end,
		prompt = doPrompt,
		destroy = function()
			for _, c in connections do
				c:Disconnect()
			end
			frame:Destroy()
		end,
	}
end

return GroupBonusClient
