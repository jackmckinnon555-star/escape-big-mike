--!strict
-- AshbyClient: Dr. Theo Ashby on the client (server: AshbyService).
--   Aim   - while Ashby holds his Tranq Pistol, a click (or a tap, or the pad's trigger) sends the world point under
--           the cursor (the screen centre on a gamepad) as Net.AshbyFire. The server decides what it hits.
--           v4: a hero holding a Firecracker throws it the same way (Net.ThrowFirecracker; DistractionService).
--   Panel - a small strip above the hero / Big Mike panel:
--             Ashby:          DARTS n · SEDATION bar (the Big Mike nearest to him)
--             Big Mike:       SEDATION bar, once Dr. Ashby is in town ("Dr. Ashby is hunting you")
--             other heroes:   "RADIO ONLINE" while a radio can be used (RoundInfo Radio)

local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ui = require(script.Parent:WaitForChild("Ui"))

local AshbyClient = {}
local ctx: any
local player: Player
local remote: RemoteEvent
local throwRemote: RemoteEvent
local panel: Frame
local title: TextLabel
local fill: Frame
local bar: Frame
local AMBER = Color3.fromRGB(255, 170, 60)
local SLEEP = Color3.fromRGB(120, 170, 255)

local aimParams = RaycastParams.new()
aimParams.FilterType = Enum.RaycastFilterType.Exclude
aimParams.IgnoreWater = true

-- The world point the player aims at: under the mouse or the last touch, or the screen centre on a gamepad.
local function aimPoint(): Vector3?
	local cam = Workspace.CurrentCamera
	if not cam then
		return nil
	end
	local screen: Vector2
	local last = UserInputService:GetLastInputType()
	if last.Name:sub(1, 7) == "Gamepad" then
		screen = cam.ViewportSize / 2
	else
		screen = UserInputService:GetMouseLocation()
	end
	local ray = cam:ViewportPointToRay(screen.X, screen.Y)
	local ignore: { Instance } = {}
	if player.Character then
		table.insert(ignore, player.Character)
	end
	aimParams.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * 400, aimParams)
	return if hit then hit.Position else ray.Origin + ray.Direction * 400
end

-- Ashby's Tranq Pistol fires a dart, and (v4) any hero's Firecracker is thrown, at the aim point.
local function watchTool(tool: Instance)
	if not tool:IsA("Tool") or tool:GetAttribute("AimWired") then
		return
	end
	local kind = tool:GetAttribute("Kind")
	local target = if kind == "Tranq" then remote elseif kind == "Firecracker" then throwRemote else nil
	if not target then
		return
	end
	tool:SetAttribute("AimWired", true);
	(tool :: Tool).Activated:Connect(function()
		local at = aimPoint()
		if at then
			target:FireServer(at)
		end
	end)
end

local function watchCharacter(char: Model)
	for _, c in char:GetChildren() do
		watchTool(c)
	end
	char.ChildAdded:Connect(watchTool)
end

-- The Big Mike nearest to this player (his sedation is the one Ashby is working on).
local function nearestMike(): Model?
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local best, bestD = nil, math.huge
	for _, m in CollectionService:GetTagged(ctx.Net.KILLER_TAG) do
		if m:IsA("Model") and m.PrimaryPart then
			local d = if root then (m.PrimaryPart.Position - root.Position).Magnitude else 0
			if d < bestD then
				best, bestD = m, d
			end
		end
	end
	return best
end

local function darts(): number?
	local holders: { Instance? } = { player.Character, player:FindFirstChildOfClass("Backpack") }
	for _, h in holders do
		if h then
			for _, t in h:GetChildren() do
				if t:IsA("Tool") and t:GetAttribute("Kind") == "Tranq" then
					return (t:GetAttribute("Uses") :: number?) or 0
				end
			end
		end
	end
	return nil
end

local function showBar(text: string, value: number?)
	panel.Visible = true
	title.Text = text
	bar.Visible = value ~= nil
	if value then
		local max = ctx.Config.ashby.sedationMax
		fill.Size = UDim2.fromScale(math.clamp(value / max, 0, 1), 1)
		fill.BackgroundColor3 = if value >= max then AMBER else SLEEP
	end
end

local function refresh()
	local role = player:GetAttribute("Role")
	local inHunt = ctx.info:GetAttribute("State") == "Hunt"
	if not inHunt or player:GetAttribute("Hidden") == true then
		panel.Visible = false
		return
	end
	if role == "Hero" and player:GetAttribute("Ashby") == true then
		local m = nearestMike()
		local v = if m then (m:GetAttribute("Sedation") :: number?) or 0 else 0
		local n = darts()
		local full = v >= ctx.Config.ashby.sedationMax
		local stunned = m ~= nil and m:GetAttribute("Stunned") == true
		local status = if full and stunned
			then "HOLD E ON HIM: SEDATE!"
			elseif full then "FULLY SEDATED: STUN HIM, THEN SEDATE"
			else `SEDATION {math.floor(v)}%`
		showBar(`DR. ASHBY  ·  DARTS {n or 0}  ·  {status}`, v)
	elseif role == "Killer" then
		local v = (player:GetAttribute("Sedation") :: number?) or 0
		local ashby = ctx.info:GetAttribute("AshbyName")
		if (type(ashby) == "string" and ashby ~= "") or v > 0 then
			showBar(`DR. ASHBY IS HUNTING YOU  ·  SEDATION {math.floor(v)}%`, v)
		elseif ctx.info:GetAttribute("Radio") == "online" then
			showBar("RADIOS ONLINE: WRECK THEM (HOLD E)", nil)
		else
			panel.Visible = false
		end
	elseif role == "Hero" and ctx.info:GetAttribute("Radio") == "online" then
		showBar("RADIO ONLINE: HOLD E ON A RADIO TO CALL DR. ASHBY", nil)
	else
		panel.Visible = false
	end
end

function AshbyClient.init(c)
	ctx = c
	player = c.player
	remote = c.remotes:WaitForChild(c.Net.AshbyFire) :: RemoteEvent
	throwRemote = c.remotes:WaitForChild(c.Net.ThrowFirecracker) :: RemoteEvent
	local gui = Ui.new("ScreenGui", {
		Name = "AshbyHud",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		Parent = player:WaitForChild("PlayerGui"),
	})
	panel = Ui.new("Frame", {
		Name = "Ashby",
		AnchorPoint = Vector2.new(0.5, 1),
		-- above the hero / Big Mike panel (EscapeHud: 92 px tall, 16 px off the bottom) and its candy pop
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(440, 44),
		BackgroundColor3 = Ui.Colors.panel,
		BackgroundTransparency = 0.2,
		Visible = false,
		Parent = gui,
	}, {
		Ui.corner(10),
		Ui.stroke(Color3.new(0, 0, 0), 2),
		Ui.new("UISizeConstraint", { MaxSize = Vector2.new(440, 44) }),
	})
	title = Ui.label({
		Size = UDim2.new(1, -16, 0.52, 0),
		Position = UDim2.fromOffset(8, 3),
		TextColor3 = Ui.Colors.text,
		Parent = panel,
	})
	bar = Ui.new("Frame", {
		Size = UDim2.new(1, -16, 0.26, 0),
		Position = UDim2.new(0, 8, 0.64, 0),
		BackgroundColor3 = Ui.Colors.bg,
		Parent = panel,
	}, { Ui.corner(4) })
	fill = Ui.new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = SLEEP,
		Parent = bar,
	}, { Ui.corner(4) })
	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
	local last = 0
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now - last >= 0.15 then
			last = now
			refresh()
		end
	end)
end

return AshbyClient
