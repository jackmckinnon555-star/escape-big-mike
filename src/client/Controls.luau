--!strict
-- Controls: role-aware input. Keyboard, gamepad and touch (ContextActionService touch buttons).
--   Hero     - sprint with stamina (Shift / L3 / RUN), flashlight (F / Y / LIGHT), leave a wardrobe (E / B / Space).
--   Big Mike - slash (click / R2 / SLASH), stalk while held (Q / L2 / STALK toggles on touch), sense (F / Y / SENSE),
--              v4 Lights Out (G / L1 / DARK) and Roar (R / R1 / ROAR).
-- Sprint is client-side for responsiveness. The server never trusts it: its movement guard (HeroService) keeps its
-- own, more forgiving copy of this stamina and rubber-bands a sprint that outlasts it, or anything faster.
local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local Controls = {}
Controls.fovSqueeze = 0 -- degrees off the field of view (Fear: Big Mike's stare)
local ctx: any
local Hud: any
local player: Player
local H: any
local wantSprint = false
local stalkOn = false
local stamina: any
local fov = 70
local bound: { string } = {}

local SINK = Enum.ContextActionResult.Sink

local function humanoid(): Humanoid?
	local char = player.Character
	return char and char:FindFirstChildOfClass("Humanoid")
end

local function remote(name: string): RemoteEvent
	return ctx.remotes:WaitForChild(name) :: RemoteEvent
end

local function bind(
	name: string,
	fn: (string, Enum.UserInputState, InputObject) -> Enum.ContextActionResult,
	touch: boolean,
	title: string?,
	...: any
)
	ContextActionService:BindAction(name, fn, touch, ...)
	if title then
		ContextActionService:SetTitle(name, title)
	end
	table.insert(bound, name)
end

local function unbindAll()
	for _, name in bound do
		ContextActionService:UnbindAction(name)
	end
	table.clear(bound)
	wantSprint = false
	if stalkOn then
		stalkOn = false
		remote(ctx.Net.KillerStalk):FireServer(false)
	end
end

-- hero ---------------------------------------------------------------------------------------------------------

local function onSprint(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if input.UserInputType == Enum.UserInputType.Touch then
		if state == Enum.UserInputState.Begin then
			wantSprint = not wantSprint -- touch: tap to toggle
			ContextActionService:SetTitle("Sprint", if wantSprint then "WALK" else "RUN")
		end
	elseif state == Enum.UserInputState.Begin then
		wantSprint = true
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		wantSprint = false
	end
	return SINK
end

local function onFlashlight(_: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		remote(ctx.Net.ToggleFlashlight):FireServer()
	end
	return SINK
end

local function leave()
	if player:GetAttribute("Hidden") then
		remote(ctx.Net.LeaveHiding):FireServer()
	end
end

local function onLeave(_: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		leave()
	end
	return SINK
end

-- Big Mike -----------------------------------------------------------------------------------------------------

local function onSlash(_: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		remote(ctx.Net.KillerAttack):FireServer()
	end
	return SINK
end

local function onStalk(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	local want = stalkOn
	if input.UserInputType == Enum.UserInputType.Touch then
		if state == Enum.UserInputState.Begin then
			want = not stalkOn
		end
	elseif state == Enum.UserInputState.Begin then
		want = true
	elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
		want = false
	end
	if want ~= stalkOn then
		stalkOn = want
		remote(ctx.Net.KillerStalk):FireServer(want)
		if ContextActionService:GetButton("KillerStalk") then
			ContextActionService:SetTitle("KillerStalk", if want then "WALK" else "STALK")
		end
	end
	return SINK
end

local function onSense(_: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		remote(ctx.Net.KillerSense):FireServer()
	end
	return SINK
end

local function onLightsOut(_: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		remote(ctx.Net.KillerLightsOut):FireServer()
	end
	return SINK
end

local function onRoar(_: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		remote(ctx.Net.KillerRoar):FireServer()
	end
	return SINK
end

local function setCore(name: string, value: any)
	task.spawn(function()
		for _ = 1, 10 do
			if pcall(function()
				StarterGui:SetCore(name, value)
			end) then
				return
			end
			task.wait(0.5)
		end
	end)
end

local function onRole()
	unbindAll()
	local role = player:GetAttribute("Role")
	if role == "Killer" then
		bind("KillerAttack", onSlash, true, "SLASH", Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)
		bind("KillerStalk", onStalk, true, "STALK", Enum.KeyCode.Q, Enum.KeyCode.ButtonL2)
		bind("KillerSense", onSense, true, "SENSE", Enum.KeyCode.F, Enum.KeyCode.ButtonY)
		bind("KillerLightsOut", onLightsOut, true, "DARK", Enum.KeyCode.G, Enum.KeyCode.ButtonL1)
		bind("KillerRoar", onRoar, true, "ROAR", Enum.KeyCode.R, Enum.KeyCode.ButtonR1)
	else
		bind("Sprint", onSprint, true, "RUN", Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift, Enum.KeyCode.ButtonL3)
		bind("Flashlight", onFlashlight, true, "LIGHT", Enum.KeyCode.F, Enum.KeyCode.ButtonY)
	end
	-- Big Mike can't reset (an AI would take over) and has no backpack
	setCore("ResetButtonCallback", role ~= "Killer")
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, role ~= "Killer")
	end)
end

local function step(dt: number)
	local hum = humanoid()
	local cam = Workspace.CurrentCamera
	local role = player:GetAttribute("Role")
	local active = role == "Hero" and hum ~= nil and not player:GetAttribute("Hidden")
	local sprinting = false
	if active and hum then
		local moving = hum.MoveDirection.Magnitude > 0.1
		local boosted = ((player:GetAttribute("BoostUntil") :: number?) or 0) > Workspace:GetServerTimeNow()
		stamina, sprinting = ctx.Rules.staminaStep(stamina, wantSprint, moving, dt, H)
		local wounded = ((player:GetAttribute("Health") :: number?) or H.maxHealth) < H.maxHealth
		local base = if sprinting or boosted then H.sprintSpeed else H.walkSpeed
		-- v4: a gas can in hand (no sprint) and Big Mike's roar (a stagger): the same rule the server's guard uses
		local carrying = player:GetAttribute("Carrying") == true
		local staggered = ((player:GetAttribute("StaggerUntil") :: number?) or 0) > Workspace:GetServerTimeNow()
		base = ctx.Rules.loadedSpeed(
			base,
			H.walkSpeed,
			boosted,
			carrying,
			staggered,
			ctx.Config.tractor.carryFactor,
			ctx.Config.killer.roarSlow
		)
		hum.WalkSpeed = base * (if wounded and not boosted then H.woundedFactor else 1)
		sprinting = (sprinting and not carrying) or boosted
	elseif role ~= "Hero" then
		stamina = { stamina = H.staminaMax, exhausted = false, sinceSprint = 99 }
	end
	Hud.setStamina(stamina.stamina / H.staminaMax, stamina.exhausted)
	-- a small field-of-view kick while sprinting; v4: Big Mike's stare squeezes it (Fear sets fovSqueeze)
	local target = (if sprinting then 78 else 70) - Controls.fovSqueeze
	fov += (target - fov) * math.min(1, dt * 6)
	if cam and cam.CameraType == Enum.CameraType.Custom then
		cam.FieldOfView = fov
	end
end

function Controls.init(c, hud)
	ctx = c
	Hud = hud
	player = c.player
	H = c.Config.hero
	stamina = { stamina = H.staminaMax, exhausted = false, sinceSprint = 99 }
	Hud.leaveHiding = leave
	player:GetAttributeChangedSignal("Role"):Connect(onRole)
	onRole()
	player:GetAttributeChangedSignal("Hidden"):Connect(function()
		if player:GetAttribute("Hidden") then
			ContextActionService:BindActionAtPriority(
				"LeaveHiding",
				onLeave,
				false,
				Enum.ContextActionPriority.High.Value,
				Enum.KeyCode.E,
				Enum.KeyCode.ButtonB,
				Enum.KeyCode.Space
			)
		else
			ContextActionService:UnbindAction("LeaveHiding")
		end
	end)
	RunService.RenderStepped:Connect(step)
end

return Controls
