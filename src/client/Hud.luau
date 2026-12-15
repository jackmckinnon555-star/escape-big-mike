--!strict
-- Hud: everything on screen. Two ScreenGuis:
--   EscapeHud - banner, hero panel / Big Mike panel, toasts, buttons (kept inside the safe area)
--   EscapeFx  - full-screen layers: fear vignette, hit flash, caught/escaped overlays (ignores the inset)
-- Round state comes from ReplicatedStorage.RoundInfo attributes; player state from the player's attributes.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Ui = require(script.Parent.Ui)
local GroupBonusClient = require(script.Parent:WaitForChild("GroupBonusClient"))

local Hud = {}
local ctx: any
local player: Player
local info: Folder
local C = Ui.Colors

local hud: ScreenGui
local fx: ScreenGui
local title: TextLabel
local sub: TextLabel
local toasts: Frame
local edges: { Frame } = {}
local hitFlash: Frame
local heroPanel: Frame
local healthLabel: TextLabel
local alarmFill: Frame
local alarmLabel: TextLabel
local townLabel: TextLabel
local staminaFill: Frame
local healLabel: TextLabel
local killerPanel: Frame
local dreadFill: Frame
local dreadLabel: TextLabel
local slashLabel: TextLabel
local senseLabel: TextLabel
local lightsOutLabel: TextLabel
local roarLabel: TextLabel
local lightLabel: TextLabel
local powerLabel: TextLabel
local hideBox: Frame
local caught: Frame
local escaped: Frame
local results: Frame
local resultsTitle: TextLabel
local resultsSummary: TextLabel
local resultsList: ScrollingFrame
local spectate: Frame
local spectateName: TextLabel
local spectateBtn: TextButton
local queueBtn: TextButton
local hint: TextLabel
local candyPop: TextLabel

local groupChip: any = nil -- the factory group-join card (lobby only)
local groupDismissed = false -- its "x" hides it for the rest of the session
local groupWanted: boolean? = nil
local padSpectate = false -- gamepad bindings for the spectate bar / queue toggle (map toggle owns ButtonSelect)
local padQueue = false
local spectating: Player? = nil
local fearLevel = 0

local function clock(seconds: number): string
	return ctx.Rules.formatClock(seconds)
end

local function role(): string
	return (player:GetAttribute("Role") :: string?) or "Lobby"
end

local function serverNow(): number
	return Workspace:GetServerTimeNow()
end

local function attrNum(inst: Instance, name: string, default: number): number
	local v = inst:GetAttribute(name)
	return if type(v) == "number" then v else default
end

-- Banner text for the current round state and this player's role.
local function refreshBanner()
	local state = (info:GetAttribute("State") :: string?) or "Waiting"
	local left = clock(attrNum(info, "EndsAt", 0) - serverNow())
	local r = role()
	local police = info:GetAttribute("PoliceHere") == true
	local t, s, col = "SPOOKY SEASON", "", C.pumpkin
	if state == "Waiting" then
		t, s = "SPOOKY SEASON", "Escape Big Mike  •  Waiting for players..."
	elseif state == "Intermission" then
		t, s = `NEXT NIGHT IN {left}`, "Want to play Big Mike? Use the button below."
	elseif state == "Results" then
		t, s = (info:GetAttribute("Message") :: string?) or "THE NIGHT IS OVER", "The next night begins soon"
	elseif r == "Killer" then
		if state == "HeadStart" then
			t, s, col = "YOU ARE BIG MIKE", `You wake in {left}. Hunt the heroes and the townsfolk.`, C.bad
		else
			t, s, col = "HUNT", `Stay in the shadows  •  {left}`, C.bad
		end
	elseif r == "Caught" then
		t, s, col = "BIG MIKE GOT YOU", `Spectate the others  •  {left}`, C.bad
	elseif r == "Escaped" then
		t, s, col = "YOU ESCAPED!", `Waiting for the others  •  {left}`, C.good
	elseif r == "Lobby" then
		t, s = "A NIGHT IS UNDERWAY", `Spectate or wait  •  {left}`
	elseif state == "HeadStart" then
		local name = info:GetAttribute("KillerName")
		t, s, col =
			"BIG MIKE IS WAKING UP",
			`{if name ~= "" then name else "Big Mike"} moves in {left}. Find the townsfolk.`,
			C.bad
	elseif police then
		t, s, col = "THE POLICE ARE HERE!", `Escape through the north gate  •  {left}`, C.good
	else
		t, s = "SAVE MAPLE LANE", `Warn the townsfolk. Call the police.  •  {left}`
	end
	title.Text = t
	title.TextColor3 = col
	sub.Text = s

	local inRound = state == "HeadStart" or state == "Hunt"
	heroPanel.Visible = r == "Hero" and inRound
	killerPanel.Visible = r == "Killer" and inRound
	hideBox.Visible = player:GetAttribute("Hidden") == true
	spectate.Visible = inRound and r ~= "Hero" and r ~= "Killer"
	queueBtn.Visible = not inRound and r == "Lobby"
	if groupChip then
		-- the join card only ever shows in the lobby, never in town; set only on change, so its "x" sticks
		local want = r ~= "Hero" and r ~= "Killer" and not groupDismissed
		if want ~= groupWanted then
			groupWanted = want
			groupChip.setVisible(want)
		end
	end
	Hud.bindPad(spectate.Visible, queueBtn.Visible)
	queueBtn.Text = if player:GetAttribute("WantKiller") == false then "BIG MIKE QUEUE: OFF" else "BIG MIKE QUEUE: ON"
	if not spectate.Visible and spectating then
		Hud.stopSpectate()
	end
	if spectating then
		Hud.recheckSpectate()
	end

	-- hero panel
	if heroPanel.Visible then
		local hp = attrNum(player, "Health", ctx.Config.hero.maxHealth)
		healthLabel.Text = if hp >= ctx.Config.hero.maxHealth then "HEALTHY" else "WOUNDED"
		healthLabel.TextColor3 = if hp >= ctx.Config.hero.maxHealth then C.good else C.bad
		local alarm = attrNum(info, "Alarm", 0)
		local policeAt = attrNum(info, "PoliceAt", 0)
		alarmFill.Size = UDim2.fromScale(math.clamp(alarm / 100, 0, 1), 1)
		if police then
			alarmLabel.Text = "POLICE ON SCENE - NORTH GATE OPEN"
		elseif policeAt > 0 then
			alarmLabel.Text = `POLICE ARRIVE IN {clock(policeAt - serverNow())}`
		else
			alarmLabel.Text = `POLICE ALARM {math.floor(alarm)}%`
		end
		local followers = attrNum(player, "Followers", 0)
		townLabel.Text = `SAVED {attrNum(info, "Rescued", 0)}  •  LOST {attrNum(info, "Lost", 0)}  •  OF {attrNum(
			info,
			"ResidentsTotal",
			0
		)}{if followers > 0 then `  •  FOLLOWING YOU: {followers}` else ""}`
		local healing = attrNum(player, "HealingUntil", 0) - serverNow()
		healLabel.Visible = healing > 0
		healLabel.Text = `HEALING... {string.format("%.1f", math.max(0, healing))}s - stand still`
		-- v4: the blackout's fuse boxes, then the tractor's fuel (whichever the night has going)
		local boxes = attrNum(info, "PowerBoxes", 0)
		local fuel, need = attrNum(info, "TractorFuel", 0), attrNum(info, "TractorNeed", 0)
		local staggered = attrNum(player, "StaggerUntil", 0) > serverNow()
		if staggered then
			powerLabel.Text = "STAGGERED BY THE ROAR!"
			powerLabel.TextColor3 = C.bad
		elseif info:GetAttribute("PowerOut") == true then
			powerLabel.Text = `POWER OUT - FUSE BOXES FIXED {attrNum(info, "PowerFixed", 0)}/{boxes}`
			powerLabel.TextColor3 = C.fuse
		elseif player:GetAttribute("Carrying") == true then
			powerLabel.Text = "CARRYING GAS - bring it to the tractor"
			powerLabel.TextColor3 = C.fuse
		elseif need > 0 and info:GetAttribute("TractorGone") ~= true then
			powerLabel.Text = `TRACTOR FUEL {fuel}/{need}{if fuel >= need then " - START IT!" else ""}`
			powerLabel.TextColor3 = C.muted
		else
			powerLabel.Text = ""
		end
	end

	-- Big Mike panel
	if killerPanel.Visible then
		local K = ctx.Config.killer
		local dread = attrNum(player, "Dread", 0)
		local tier = attrNum(player, "DreadTier", 1)
		dreadFill.Size = UDim2.fromScale(math.clamp(dread / K.dreadMax, 0, 1), 1)
		local t3 = attrNum(player, "Tier3Until", 0) - serverNow()
		dreadLabel.Text = if tier >= 3
			then `DREAD III - EVERY SLASH CATCHES ({math.ceil(math.max(0, t3))}s)`
			else `DREAD {if tier == 2 then "II" else "I"}  -  hold Q to stalk`
		dreadFill.BackgroundColor3 = if tier >= 3
			then C.bad
			elseif tier == 2 then C.pumpkin
			else Color3.fromRGB(150, 110, 60)
		local slash = attrNum(player, "AttackReadyAt", 0) - serverNow()
		slashLabel.Text = if player:GetAttribute("Stunned")
			then "STUNNED!"
			elseif slash > 0 then "SLASH ..."
			else "SLASH READY"
		slashLabel.TextColor3 = if slash > 0 or player:GetAttribute("Stunned") then C.muted else C.text
		local sense = attrNum(player, "SenseReadyAt", 0) - serverNow()
		senseLabel.Text = if sense > 0 then `SENSE {math.ceil(sense)}s` else "SENSE READY (F)"
		senseLabel.TextColor3 = if sense > 0 then C.muted else C.text
		local lo = attrNum(player, "LightsOutReadyAt", 0) - serverNow()
		lightsOutLabel.Text = if lo > 0 then `LIGHTS OUT {math.ceil(lo)}s` else "LIGHTS OUT READY (G)"
		lightsOutLabel.TextColor3 = if lo > 0 then C.muted else C.text
		local roar = attrNum(player, "RoarReadyAt", 0) - serverNow()
		roarLabel.Text = if roar > 0 then `ROAR {math.ceil(roar)}s` else "ROAR READY (R)"
		roarLabel.TextColor3 = if roar > 0 then C.muted else C.text
		local stalking = player:GetAttribute("Stalking") == true
		local lit = player:GetAttribute("InLight") == true
		lightLabel.Text = if stalking
			then "STALKING - silent"
			elseif lit then "IN THE LIGHT - townsfolk can see you"
			else "IN THE SHADOWS"
		lightLabel.TextColor3 = if lit and not stalking then C.fuse else C.muted
	end
end

function Hud.toast(text: string, kind: string?)
	local color = if kind == "good" or kind == "police"
		then C.good
		elseif kind == "bad" or kind == "hit" then C.bad
		elseif kind == "alarm" or kind == "scream" then C.fuse
		else C.text
	local t = Ui.label({
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.35,
		Text = text,
		TextColor3 = color,
		LayoutOrder = math.floor(os.clock() * 100),
		Parent = toasts,
	})
	Ui.corner(8).Parent = t
	Ui.padding(4).Parent = t
	Ui.pop(t)
	local items = {}
	for _, ch in toasts:GetChildren() do
		if ch:IsA("TextLabel") then
			table.insert(items, ch)
		end
	end
	if #items > 4 then
		table.sort(items, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		items[1]:Destroy()
	end
	task.delay(4.5, function()
		if t.Parent then
			Ui.fade(t, "TextTransparency", 1, 0.5)
			Ui.fade(t, "BackgroundTransparency", 1, 0.5)
			task.wait(0.55)
			t:Destroy()
		end
	end)
end

function Hud.setStamina(frac: number, exhausted: boolean)
	staminaFill.Size = UDim2.fromScale(math.clamp(frac, 0, 1), 1)
	staminaFill.BackgroundColor3 = if exhausted then C.bad else C.pumpkin
end

-- 0..1: how close Big Mike is. Darkens and reddens the screen edges (heroes only). `watched` (0..1, v4): his stare is
-- on you - the edges close in and go black.
function Hud.setFear(level: number, watched: number?)
	fearLevel = level
	local w = watched or 0
	local r = role()
	local wounded = r == "Hero" and attrNum(player, "Health", 2) < ctx.Config.hero.maxHealth
	local base = if r == "Hero" then (if wounded then 0.35 else 0.2) elseif r == "Killer" then 0.3 else 0
	-- hiding: keep the view through the slats readable even with Big Mike right outside
	local cap = if player:GetAttribute("Hidden") then 0.4 else 0.95
	local amount = math.clamp(base + level * 0.75 + w * 0.2, 0, cap)
	local color = Color3.new(0, 0, 0)
		:Lerp(Color3.fromRGB(120, 0, 0), if r == "Killer" then 0.25 else level)
		:Lerp(Color3.new(0, 0, 0), w * 0.8)
	for _, e in edges do
		e.BackgroundTransparency = 1 - amount
		e.BackgroundColor3 = color
	end
end

function Hud.flashHit()
	hitFlash.Visible = true
	hitFlash.BackgroundTransparency = 0.35
	Ui.fade(hitFlash, "BackgroundTransparency", 1, 0.7)
	task.delay(0.75, function()
		hitFlash.Visible = false
	end)
end

function Hud.showCaught(withKiller: boolean)
	-- a red flash you can still see Big Mike through, then black with the title
	caught.Visible = true
	caught.BackgroundColor3 = Color3.fromRGB(170, 0, 0)
	caught.BackgroundTransparency = 0.55
	local l = caught:FindFirstChild("Title") :: TextLabel
	l.Text = if withKiller then "BIG MIKE GOT YOU" else "DAWN BROKE... YOU DIDN'T MAKE IT"
	l.Visible = false
	task.delay(if withKiller then 0.9 else 0.2, function()
		caught.BackgroundColor3 = Color3.new(0, 0, 0)
		caught.BackgroundTransparency = 0.05
		l.Visible = true
		Ui.pop(l)
	end)
	task.delay(ctx.Config.round.caughtLobbyDelay + 1.2, function()
		Ui.fade(caught, "BackgroundTransparency", 1, 0.6)
		task.wait(0.6)
		caught.Visible = false
	end)
end

local function showEscaped(reward: number)
	escaped.Visible = true
	escaped.BackgroundTransparency = 0.3
	local r = escaped:FindFirstChild("Reward") :: TextLabel
	r.Text = `+{reward} CANDY`
	Ui.pop(escaped:FindFirstChild("Title") :: TextLabel)
	task.delay(3.2, function()
		Ui.fade(escaped, "BackgroundTransparency", 1, 0.6)
		task.wait(0.6)
		escaped.Visible = false
	end)
end

local function showResults(summary: any)
	-- the results card replaces any caught/escaped overlay still on screen
	caught.Visible = false
	escaped.Visible = false
	for _, ch in resultsList:GetChildren() do
		if ch:IsA("TextLabel") then
			ch:Destroy()
		end
	end
	local heroesWon = summary.winner == "Heroes"
	-- sedatedBy: Dr. Ashby put Big Mike to sleep (AshbyService), the heroes' outright win
	resultsTitle.Text = if type(summary.sedatedBy) == "string"
		then "BIG MIKE SEDATED!"
		elseif heroesWon then "THE HEROES WIN"
		else "BIG MIKE WINS"
	resultsTitle.TextColor3 = if heroesWon then C.good else C.bad
	resultsSummary.Text =
		`Townsfolk saved {summary.rescued}, lost {summary.lost}  •  Heroes escaped {summary.escaped}, caught {summary.caught}`
	for i, row in summary.rows do
		local good = row.outcome == "Escaped"
		local text = if row.role == "Big Mike"
			then `BIG MIKE: {row.name}  -  {row.outcome}`
			else `{row.name}  -  {if good then "ESCAPED" else "CAUGHT"}`
		local candy = if type(row.candy) == "number" then row.candy else 0
		if candy > 0 then
			text ..= `   +{candy} candy`
		end
		Ui.label({
			Size = UDim2.new(1, 0, 0, 26),
			Text = text,
			TextColor3 = if row.role == "Big Mike" then C.pumpkin elseif good then C.good else C.bad,
			LayoutOrder = i,
			Parent = resultsList,
		})
	end
	results.Visible = true
	Ui.pop(results)
	task.delay(ctx.Config.round.resultsSeconds - 0.5, function()
		results.Visible = false
	end)
end

-- Spectating: cycle the camera through heroes still in town (and Big Mike).
local function watchable(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		local hum = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
		local r = p:GetAttribute("Role")
		if p ~= player and (r == "Hero" or r == "Killer") and hum then
			table.insert(list, p)
		end
	end
	return list
end

local function watch(step: number)
	local list = watchable()
	if #list == 0 then
		Hud.stopSpectate()
		Hud.toast("Nobody to watch right now.", "info")
		return
	end
	local idx = (spectating and table.find(list, spectating)) or 0
	idx = (idx - 1 + step) % #list + 1
	local target = list[idx]
	spectating = target
	local hum = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
	local cam = Workspace.CurrentCamera
	if hum and cam then
		cam.CameraSubject = hum
	end
	spectateName.Text = if target:GetAttribute("Role") == "Killer"
		then `{target.DisplayName} (Big Mike)`
		else target.DisplayName
	spectateName.Visible = true
	spectateBtn.Text = "STOP"
end

function Hud.stopSpectate()
	spectating = nil
	local cam = Workspace.CurrentCamera
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if cam and hum then
		cam.CameraSubject = hum
	end
	spectateName.Visible = false
	spectateBtn.Text = "SPECTATE"
end

-- Gamepad: ButtonSelect toggles the town map, so the spectate bar and the queue toggle get their own buttons while
-- they're on screen. They're never visible together (one needs a night, the other the lobby between nights).
function Hud.bindPad(spectateOn: boolean, queueOn: boolean)
	if spectateOn ~= padSpectate then
		padSpectate = spectateOn
		if spectateOn then
			ContextActionService:BindActionAtPriority(
				"HudSpectate",
				function(_: string, st: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
					if st ~= Enum.UserInputState.Begin then
						return Enum.ContextActionResult.Pass
					end
					if input.KeyCode == Enum.KeyCode.ButtonL1 then
						watch(-1)
					elseif input.KeyCode == Enum.KeyCode.DPadDown and spectating then
						Hud.stopSpectate()
					else
						watch(1) -- R1, or D-pad Down to start watching
					end
					return Enum.ContextActionResult.Sink
				end,
				false,
				Enum.ContextActionPriority.Medium.Value,
				Enum.KeyCode.ButtonR1,
				Enum.KeyCode.ButtonL1,
				Enum.KeyCode.DPadDown
			)
		else
			ContextActionService:UnbindAction("HudSpectate")
		end
	end
	if queueOn ~= padQueue then
		padQueue = queueOn
		if queueOn then
			ContextActionService:BindActionAtPriority(
				"HudQueue",
				function(_: string, st: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
					if st ~= Enum.UserInputState.Begin then
						return Enum.ContextActionResult.Pass
					end
					Hud.toggleQueue()
					return Enum.ContextActionResult.Sink
				end,
				false,
				Enum.ContextActionPriority.Medium.Value,
				Enum.KeyCode.DPadDown
			)
		else
			ContextActionService:UnbindAction("HudQueue")
		end
	end
end

-- Re-check the spectated player (5x a second): caught / escaped / left -> the next player; respawned (a Second
-- Chance, or our own respawn stole the camera) -> follow the new body.
function Hud.recheckSpectate()
	local tgt = spectating
	if not tgt then
		return
	end
	local tr = tgt:GetAttribute("Role")
	local hum = tgt.Parent == Players and tgt.Character and tgt.Character:FindFirstChildOfClass("Humanoid")
	if hum and (tr == "Hero" or tr == "Killer") then
		local cam = Workspace.CurrentCamera
		if cam and cam.CameraSubject ~= hum then
			cam.CameraSubject = hum
		end
	else
		watch(1)
	end
end

-- The BIG MIKE QUEUE toggle (button and gamepad share it).
function Hud.toggleQueue()
	local on = player:GetAttribute("WantKiller") == false
	ctx.remotes:WaitForChild(ctx.Net.SetWantKiller):FireServer(on)
	Hud.toast(if on then "You might be Big Mike next night." else "You'll always be a hero.", "info")
end

function Hud.isSpectating(): boolean
	return spectating ~= nil
end

-- The keys for what this player can do right now: Big Mike's, a hero's in town (with the flashlight's state), or -
-- out of town, where the hero keys do nothing - what to do while waiting.
local function refreshHint()
	local last = UserInputService:GetLastInputType()
	local r = role()
	local light = if player:GetAttribute("Flashlight") == true then "ON" else "OFF"
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		hint.Visible = false
	elseif r ~= "Killer" and r ~= "Hero" then
		hint.Visible = true
		hint.Text = "Waiting for the night: open the SHOP or the MAP, or set your BIG MIKE QUEUE"
	elseif last.Name:find("Gamepad") then
		hint.Visible = true
		hint.Text = if r == "Killer"
			then "R2 slash   L2 stalk   Y sense   L1 lights out   R1 roar   X search wardrobe"
			else `L3 sprint   Y light: {light}   X use / hide   B leave wardrobe`
	else
		hint.Visible = true
		hint.Text = if r == "Killer"
			then "CLICK slash   Q stalk (hold)   F sense   G lights out   R roar   E search wardrobe"
			else `SHIFT sprint (hold)   F light: {light}   E use / hide   1-2 items, click to use`
	end
end

local function bar(parent: Instance, pos: UDim2, size: UDim2, color: Color3): (Frame, Frame)
	local back = Ui.new("Frame", {
		Position = pos,
		Size = size,
		BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.2,
		Parent = parent,
	}, { Ui.corner(6), Ui.stroke(Color3.new(0, 0, 0), 1.5) })
	local fill = Ui.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = back,
	}, { Ui.corner(6) })
	return back, fill
end

local function build()
	local pg = player:WaitForChild("PlayerGui")
	hud = Ui.new("ScreenGui", {
		Name = "EscapeHud",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		DisplayOrder = 5,
		Parent = pg,
	})
	fx = Ui.new("ScreenGui", {
		Name = "EscapeFx",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.None,
		DisplayOrder = 4,
		Parent = pg,
	})

	-- fear vignette: four gradient edges
	local function edge(size: UDim2, pos: UDim2, rot: number)
		local f = Ui.new("Frame", {
			Size = size,
			Position = pos,
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Parent = fx,
		})
		Ui.new("UIGradient", {
			Rotation = rot,
			Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
			Parent = f,
		})
		table.insert(edges, f)
	end
	edge(UDim2.fromScale(1, 0.3), UDim2.fromScale(0, 0), 90)
	edge(UDim2.fromScale(1, 0.3), UDim2.fromScale(0, 0.7), -90)
	edge(UDim2.fromScale(0.25, 1), UDim2.fromScale(0, 0), 0)
	edge(UDim2.fromScale(0.25, 1), UDim2.fromScale(0.75, 0), 180)
	hitFlash = Ui.new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(200, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 10,
		Parent = fx,
	})

	-- banner
	local banner = Ui.new("Frame", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 6),
		Size = UDim2.fromScale(0.5, 0.13),
		BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.4,
		Parent = hud,
	}, {
		Ui.corner(12),
		Ui.stroke(C.pumpkin, 1.5, 0.5),
		Ui.new("UISizeConstraint", { MinSize = Vector2.new(280, 64), MaxSize = Vector2.new(620, 108) }),
	})
	title = Ui.label({
		Name = "Title",
		Size = UDim2.fromScale(0.94, 0.58),
		Position = UDim2.fromScale(0.03, 0.04),
		FontFace = Ui.Title,
		TextColor3 = C.pumpkin,
		Text = "SPOOKY SEASON",
		Parent = banner,
	})
	sub = Ui.label({
		Name = "Sub",
		Size = UDim2.fromScale(0.94, 0.32),
		Position = UDim2.fromScale(0.03, 0.62),
		Text = "",
		Parent = banner,
	})

	-- toasts
	toasts = Ui.new("Frame", {
		Name = "Toasts",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0.215, 20), -- below the lobby's group-join card
		Size = UDim2.fromScale(0.42, 0.3),
		BackgroundTransparency = 1,
		Parent = hud,
	}, {
		Ui.new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
		Ui.new("UISizeConstraint", { MaxSize = Vector2.new(520, 400) }),
	})

	-- hero panel (bottom centre): health, alarm, townsfolk, stamina
	heroPanel = Ui.new("Frame", {
		Name = "HeroPanel",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.fromOffset(380, 92),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = hud,
	})
	healLabel = Ui.label({
		Position = UDim2.fromOffset(0, -26),
		Size = UDim2.new(1, 0, 0, 22),
		TextColor3 = C.good,
		Text = "",
		Visible = false,
		Parent = heroPanel,
	})
	healthLabel =
		Ui.label({ Size = UDim2.new(0.3, 0, 0, 20), Text = "HEALTHY", TextColor3 = C.good, Parent = heroPanel })
	townLabel = Ui.label({
		Position = UDim2.fromScale(0.3, 0),
		Size = UDim2.new(0.7, 0, 0, 20),
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Right,
		Parent = heroPanel,
	})
	local _, af = bar(heroPanel, UDim2.fromOffset(0, 26), UDim2.new(1, 0, 0, 22), Color3.fromRGB(70, 120, 255))
	alarmFill = af
	alarmLabel = Ui.label({
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, 22),
		Text = "POLICE ALARM 0%",
		ZIndex = 3,
		Parent = heroPanel,
	})
	local _, sf = bar(heroPanel, UDim2.fromOffset(0, 56), UDim2.new(1, 0, 0, 12), C.pumpkin)
	staminaFill = sf
	powerLabel = Ui.label({
		Name = "Power",
		Position = UDim2.fromOffset(0, 72),
		Size = UDim2.new(1, 0, 0, 18),
		Text = "",
		Parent = heroPanel,
	})

	-- Big Mike panel (bottom centre): dread, slash, sense, light, then v4's Lights Out and Roar
	killerPanel = Ui.new("Frame", {
		Name = "KillerPanel",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.fromOffset(420, 108),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = hud,
	})
	lightLabel = Ui.label({ Size = UDim2.new(1, 0, 0, 20), Text = "", Parent = killerPanel })
	local _, df = bar(killerPanel, UDim2.fromOffset(0, 26), UDim2.new(1, 0, 0, 24), C.pumpkin)
	dreadFill = df
	dreadLabel = Ui.label({
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, 24),
		Text = "DREAD I",
		ZIndex = 3,
		Parent = killerPanel,
	})
	slashLabel = Ui.label({
		Position = UDim2.fromOffset(0, 58),
		Size = UDim2.new(0.5, -4, 0, 22),
		Text = "",
		Parent = killerPanel,
	})
	senseLabel = Ui.label({
		Position = UDim2.new(0.5, 4, 0, 58),
		Size = UDim2.new(0.5, -4, 0, 22),
		Text = "",
		Parent = killerPanel,
	})
	lightsOutLabel = Ui.label({
		Position = UDim2.fromOffset(0, 84),
		Size = UDim2.new(0.5, -4, 0, 22),
		Text = "",
		Parent = killerPanel,
	})
	roarLabel = Ui.label({
		Position = UDim2.new(0.5, 4, 0, 84),
		Size = UDim2.new(0.5, -4, 0, 22),
		Text = "",
		Parent = killerPanel,
	})

	candyPop = Ui.label({
		Name = "CandyPop",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -120),
		Size = UDim2.fromOffset(160, 26),
		TextColor3 = C.fuse,
		Text = "",
		TextTransparency = 1,
		TextStrokeTransparency = 1,
		Parent = hud,
	})

	-- hiding
	hideBox = Ui.new("Frame", {
		Name = "Hiding",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -120),
		Size = UDim2.fromScale(0.4, 0.16),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = hud,
	}, { Ui.new("UISizeConstraint", { MinSize = Vector2.new(240, 90), MaxSize = Vector2.new(460, 130) }) })
	Ui.label({
		Size = UDim2.fromScale(1, 0.4),
		Text = "Hiding... but Big Mike searches wardrobes.",
		Parent = hideBox,
	})
	Ui.button("LEAVE WARDROBE", Color3.fromRGB(70, 40, 30), {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromScale(0.6, 0.5),
		Parent = hideBox,
	}, function()
		Hud.leaveHiding()
	end)

	-- lobby: Big Mike queue toggle
	queueBtn = Ui.button("BIG MIKE QUEUE: ON", Color3.fromRGB(90, 30, 20), {
		Name = "Queue",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -20),
		Size = UDim2.fromOffset(260, 46),
		Visible = false,
		Parent = hud,
	}, function()
		Hud.toggleQueue()
	end)

	-- spectate
	spectate = Ui.new("Frame", {
		Name = "Spectate",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -20),
		Size = UDim2.fromScale(0.44, 0.08),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = hud,
	}, { Ui.new("UISizeConstraint", { MinSize = Vector2.new(280, 44), MaxSize = Vector2.new(520, 60) }) })
	Ui.button("<", C.panel, { Size = UDim2.fromScale(0.14, 1), Parent = spectate }, function()
		watch(-1)
	end)
	spectateBtn = Ui.button("SPECTATE", Color3.fromRGB(90, 50, 20), {
		Size = UDim2.fromScale(0.36, 1),
		Position = UDim2.fromScale(0.16, 0),
		Parent = spectate,
	}, function()
		if spectating then
			Hud.stopSpectate()
		else
			watch(1)
		end
	end)
	spectateName = Ui.label({
		Size = UDim2.fromScale(0.3, 1),
		Position = UDim2.fromScale(0.54, 0),
		Text = "",
		Visible = false,
		Parent = spectate,
	})
	Ui.button(
		">",
		C.panel,
		{ Size = UDim2.fromScale(0.14, 1), Position = UDim2.fromScale(0.86, 0), Parent = spectate },
		function()
			watch(1)
		end
	)

	-- controls hint
	hint = Ui.label({
		Name = "Hint",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -8),
		Size = UDim2.fromScale(0.34, 0.035),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = C.muted,
		Text = "",
		Parent = hud,
	})
	Ui.new("UISizeConstraint", { MinSize = Vector2.new(200, 16), MaxSize = Vector2.new(480, 24), Parent = hint })

	-- group-join card (factory group bonus), under the banner while in the lobby
	groupChip = GroupBonusClient.mount({
		parent = hud,
		onDismiss = function()
			groupDismissed = true
		end,
		position = UDim2.new(0.5, 0, 0.14, 14),
		size = UDim2.fromScale(0.4, 0.075),
		theme = { background = C.bg, accent = C.pumpkin, text = C.text, font = Enum.Font.GothamBold },
	})

	-- results
	results = Ui.new("Frame", {
		Name = "Results",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.4, 0.55),
		BackgroundColor3 = C.bg,
		BackgroundTransparency = 0.15,
		Visible = false,
		Parent = hud,
	}, {
		Ui.corner(14),
		Ui.stroke(C.pumpkin, 2),
		Ui.padding(12),
		Ui.new("UISizeConstraint", { MinSize = Vector2.new(280, 240), MaxSize = Vector2.new(500, 460) }),
	})
	resultsTitle = Ui.label({
		Size = UDim2.fromScale(1, 0.16),
		FontFace = Ui.Title,
		TextColor3 = C.pumpkin,
		Text = "",
		Parent = results,
	})
	resultsSummary =
		Ui.label({ Position = UDim2.fromScale(0, 0.17), Size = UDim2.fromScale(1, 0.08), Text = "", Parent = results })
	resultsList = Ui.new("ScrollingFrame", {
		Position = UDim2.fromScale(0, 0.28),
		Size = UDim2.fromScale(1, 0.72),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = results,
	}, { Ui.new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })

	-- caught / escaped overlays (full screen)
	caught = Ui.new("Frame", {
		Name = "Caught",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 20,
		Parent = fx,
	})
	Ui.label({
		Name = "Title",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromScale(0.8, 0.16),
		FontFace = Ui.Title,
		TextColor3 = Color3.fromRGB(255, 60, 40),
		Text = "BIG MIKE GOT YOU",
		ZIndex = 21,
		Parent = caught,
	})
	Ui.label({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.56),
		Size = UDim2.fromScale(0.6, 0.05),
		Text = "Back to the lobby... you can spectate the others.",
		ZIndex = 21,
		Parent = caught,
	})
	escaped = Ui.new("Frame", {
		Name = "Escaped",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(10, 40, 18),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 20,
		Parent = fx,
	})
	Ui.label({
		Name = "Title",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.fromScale(0.7, 0.15),
		FontFace = Ui.Title,
		TextColor3 = C.good,
		Text = "YOU ESCAPED!",
		ZIndex = 21,
		Parent = escaped,
	})
	Ui.label({
		Name = "Reward",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.4, 0.06),
		TextColor3 = C.fuse,
		Text = "",
		ZIndex = 21,
		Parent = escaped,
	})
end

-- Set by Controls (so the LEAVE button and the keys share one code path).
Hud.leaveHiding = function() end

function Hud.init(c)
	ctx = c
	player = c.player
	info = c.info
	build()
	info.AttributeChanged:Connect(refreshBanner)
	player.AttributeChanged:Connect(function(name: string)
		refreshBanner()
		if name == "Flashlight" then
			refreshHint()
		end
		if name == "Role" then
			refreshHint()
			if role() == "Hero" then
				caught.Visible = false -- a Second Chance revive: don't leave the caught screen over the hero
			end
		end
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 0.2 then
			acc = 0
			refreshBanner()
		end
	end)
	local remotes = c.remotes
	remotes:WaitForChild(c.Net.Notify).OnClientEvent:Connect(function(text: string, kind: string?)
		Hud.toast(text, kind)
	end)
	remotes:WaitForChild(c.Net.Escaped).OnClientEvent:Connect(showEscaped)
	remotes:WaitForChild(c.Net.RoundResults).OnClientEvent:Connect(showResults)
	remotes:WaitForChild(c.Net.Hit).OnClientEvent:Connect(Hud.flashHit)
	-- +candy pop-up
	task.spawn(function()
		local ls = player:WaitForChild("leaderstats", 60)
		local candy = ls and ls:WaitForChild("Candy", 10) :: IntValue?
		if not candy then
			return
		end
		local last = candy.Value
		candy.Changed:Connect(function(v: number)
			local gained = v - last
			last = v
			if gained > 0 then
				candyPop.Text = `+{gained} CANDY`
				candyPop.TextTransparency = 0
				candyPop.TextStrokeTransparency = 0.5
				Ui.pop(candyPop)
				task.delay(1.2, function()
					Ui.fade(candyPop, "TextTransparency", 1, 0.4)
					Ui.fade(candyPop, "TextStrokeTransparency", 1, 0.4)
				end)
			end
		end)
	end)
	UserInputService.LastInputTypeChanged:Connect(refreshHint)
	refreshHint()
	refreshBanner()
	Hud.setFear(0)
end

function Hud.fearLevel(): number
	return fearLevel
end

return Hud
