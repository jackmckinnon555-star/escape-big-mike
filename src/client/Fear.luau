--!strict
-- Fear: the horror layer.
--   Heroes  - heartbeat + red vignette as Big Mike gets close (silent while he stalks, unless he's right on you),
--             chase music when he's after you, a camera that peeks through the wardrobe slats, the jumpscare.
--   Big Mike - Sense highlights (people through walls, briefly) and pings (phone calls).
--   Everyone - world-space pings, flickering porch/street lights, the police and ambulance light bars, and Big Mike's
--             own 3D sounds: a heavy stomp on every stride (none while he stalks), a growl when he's near and
--             breathing when he's right behind you. Heroes feel his footsteps as a camera thud.
-- The 3D sounds are local Sound instances on each killer's root (they never replicate), ids from Config.sounds.
-- v4 (docs/V4-PLAN.md Track H):
--   Presence - electric lights, lanterns and flashlights near Big Mike flicker and dim, and die right beside him; the
--              fog thickens with a hero's heartbeat; phones and radios near him crackle with static. Local Brightness and
--              Density only: the server's lights (PowerService, MapService.IsLit) are untouched.
--   The stare - every Big Mike's head slowly turns to the nearest hero he has a line of sight to. Held on you, your
--              heart jumps, your view squeezes and darkens and static whispers ("He's looking right at you.").
--   His lullaby - a hummed tune, a 3D loop heard only close by, while he stalks. Roared: a staggered hero's camera shakes.
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Fear = {}
local ctx: any
local Hud: any
local Sounds: any
local Controls: any
local player: Player

local mode = "normal" -- normal | hide | jumpscare
local scareKiller: Model? = nil
local scareStart = 0
local shown = 0
local chased = false
local shake = 0 -- footstep thud, decays every frame
local roarUntil = 0 -- os.clock() a roar's stagger shake ends
local watched = 0 -- 0..1: how hard Big Mike's stare is on this hero (eased)
local staticLevel = 0 -- 0..1: phones / radios crackling near him, for this listener

-- Every Big Mike model in the world (AI rigs and a player's character), looked up once per frame.
local function bigMikes(): { Model }
	local out = {}
	for _, m in CollectionService:GetTagged(ctx.Net.KILLER_TAG) do
		if m:IsA("Model") and m.Parent and m.PrimaryPart then
			table.insert(out, m)
		end
	end
	return out
end

-- Humanoid states never replicate (SetStateEnabled only affects the machine it runs on), and a player's character
-- runs its Humanoid on that player's client, so KillerRig.dress on the server can't stop a PLAYER Big Mike from
-- climbing (a wardrobe's slats read as a ladder to his giant body), tripping or sitting. His own client switches
-- those states off as soon as his character is tagged Big Mike; a respawned character starts with them back on.
local lockedHumanoid: Humanoid? = nil
local GIANT_OFF = {
	Enum.HumanoidStateType.FallingDown,
	Enum.HumanoidStateType.Ragdoll,
	Enum.HumanoidStateType.Seated,
	Enum.HumanoidStateType.Climbing,
}

local function lockGiantStates()
	local char = player.Character
	if not char or not char:HasTag(ctx.Net.KILLER_TAG) then
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum == lockedHumanoid then
		return
	end
	lockedHumanoid = hum
	for _, state in GIANT_OFF do
		hum:SetStateEnabled(state, false)
	end
end

local function resetCamera()
	mode = "normal"
	scareKiller = nil
	local cam = Workspace.CurrentCamera
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if cam then
		cam.CameraType = Enum.CameraType.Custom
		if hum and not Hud.isSpectating() then
			cam.CameraSubject = hum
		end
	end
end

-- Big Mike's voice ---------------------------------------------------------------------------------------------

type Voice = {
	root: BasePart,
	step: Sound?,
	growl: Sound?,
	breath: Sound?,
	lullaby: Sound?,
	lastPos: Vector3,
	speed: number,
	nextStep: number,
}
local voices: { [Model]: Voice } = {}

local function sound3d(parent: BasePart, key: string): Sound?
	local def = ctx.Config.sounds[key]
	if not def or def.id == "" then
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = `BigMike_{key}`
	s.SoundId = def.id
	s.Volume = def.volume
	s.Looped = def.looped == true
	s.PlaybackSpeed = def.speed or 1
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 8
	s.RollOffMaxDistance = def.rolloff or 70
	s.Parent = parent
	return s
end

local function dropVoice(m: Model)
	local v = voices[m]
	if not v then
		return
	end
	for _, s in { v.step, v.growl, v.breath, v.lullaby } do
		if s then
			s:Destroy()
		end
	end
	voices[m] = nil
end

local function voiceFor(m: Model): Voice?
	local root = m.PrimaryPart
	local v = voices[m]
	if v and v.root == root then
		return v
	end
	dropVoice(m)
	if not root then
		return nil
	end
	local nv: Voice = {
		root = root,
		step = sound3d(root, "footstep"),
		growl = sound3d(root, "growl"),
		breath = sound3d(root, "breath"),
		lullaby = sound3d(root, "lullaby"),
		lastPos = root.Position,
		speed = 0,
		nextStep = 0,
	}
	voices[m] = nv
	return nv
end

local function setLoop(s: Sound?, on: boolean)
	if not s then
		return
	end
	if on and not s.IsPlaying then
		s:Play()
	elseif not on and s.IsPlaying then
		s:Stop()
	end
end

local live: { [Model]: boolean } = {} -- reused every frame

local function voicesStep(dt: number, mikes: { Model }, heroRoot: BasePart?)
	local K = ctx.Config.killer
	local own = player.Character
	local ownRoot = own and own:FindFirstChild("HumanoidRootPart") :: BasePart?
	local cam = Workspace.CurrentCamera
	local listener = if ownRoot then ownRoot.Position elseif cam then cam.Focus.Position else Vector3.zero
	local now = os.clock()
	table.clear(live)
	for _, m in mikes do
		local v = voiceFor(m)
		if not v then
			continue
		end
		live[m] = true
		local pos = v.root.Position
		local moved = Vector3.new(pos.X - v.lastPos.X, 0, pos.Z - v.lastPos.Z).Magnitude
		v.lastPos = pos
		local speed = if dt > 0 then moved / dt else 0
		if speed > 60 then
			speed = 0 -- a teleport, not a stride
		end
		v.speed += (speed - v.speed) * math.min(1, dt * 8)
		local stalking = m:GetAttribute("Stalking") == true
		local mine = m == own
		-- footsteps: one stomp per stride (long giant strides), never while he stalks
		if v.speed > 1.5 and not stalking then
			if now >= v.nextStep then
				local stride = v.root.Size.Y * 1.6
				v.nextStep = now + math.clamp(stride / v.speed, 0.3, 0.95)
				local s = v.step
				if s then
					s.PlaybackSpeed = (ctx.Config.sounds.footstep.speed or 1) * (0.94 + math.random() * 0.12)
					s.TimePosition = 0
					s:Play()
				end
				if heroRoot and not mine then
					local d = (pos - heroRoot.Position).Magnitude
					if d < K.stepShakeRange then
						shake = math.max(shake, 1 - d / K.stepShakeRange)
					end
				end
			end
		end
		local d = (pos - listener).Magnitude
		local stunned = m:GetAttribute("Stunned") == true
		setLoop(v.growl, not mine and not stalking and not stunned and d <= K.growlRange)
		setLoop(v.breath, not mine and d <= K.breathRange)
		-- v4: he hums while he stalks (the loop's short rolloff keeps it to the ones he's creeping up on)
		setLoop(v.lullaby, not mine and stalking and not stunned)
	end
	for m in voices do
		if not live[m] then
			dropVoice(m)
		end
	end
end

-- Presence (v4) ------------------------------------------------------------------------------------------------

-- Every light Big Mike's presence can reach: the town's electric lights (Powered), the flickering fire lights and the
-- heroes' flashlights. `base` is the brightness the light was built with (nothing else ever changes it).
type Lamp = { base: number, flicker: boolean }
local lamps: { [Light]: Lamp } = {}

local function track(inst: Instance)
	if not inst:IsA("Light") then
		return
	end
	local flicker = inst:HasTag("Flicker")
	if flicker or inst:GetAttribute("Powered") == true or inst.Name == "Flashlight" then
		lamps[inst] = { base = inst.Brightness, flicker = flicker }
	end
end

-- Every 0.08 s: each light's brightness from its own flicker and how close a Big Mike stands (never his own glow).
local function lightsTick(mikes: { Model })
	local F = ctx.Config.fear
	for light, l in lamps do
		local part = light.Parent
		if not part or not part:IsA("BasePart") then
			continue
		end
		local pos = part.Position
		local p = 1
		for _, m in mikes do
			local d = ((m.PrimaryPart :: BasePart).Position - pos).Magnitude
			if d < F.presenceRange and not light:IsDescendantOf(m) then
				local close = math.clamp(1 - (d - F.presenceDark) / (F.presenceRange - F.presenceDark), 0, 1)
				local here = if d <= F.presenceDark
					then 0
					elseif math.random() < 0.06 + close * 0.3 then math.random() * 0.3
					else 1 - close * 0.6
				p = math.min(p, here)
			end
		end
		local target = l.base * p
		if l.flicker and math.random() < 0.07 then
			target *= math.random() * 0.35
		end
		-- a light snaps down and eases back up
		if target < light.Brightness then
			light.Brightness = target
		else
			light.Brightness += (target - light.Brightness) * 0.5
		end
	end
end

-- Phones and radios ("Static"-tagged models) near Big Mike crackle: the loudest one this listener stands near.
local STATIC_HEAR = 30
local function staticFor(mikes: { Model }, listener: Vector3): number
	local range = ctx.Config.fear.staticRange
	local best = 0
	for _, src in CollectionService:GetTagged("Static") do
		if not src:IsA("Model") or not src.Parent then
			continue
		end
		local at = src:GetPivot().Position
		local heard = 1 - (at - listener).Magnitude / STATIC_HEAR
		if heard <= 0 then
			continue
		end
		for _, m in mikes do
			local near = 1 - ((m.PrimaryPart :: BasePart).Position - at).Magnitude / range
			if near > 0 then
				best = math.max(best, near * heard)
			end
		end
	end
	return best
end

-- The fog: the night's own Atmosphere density, thickened towards fear.fogMax with a hero's heartbeat.
local fogBase: { [Atmosphere]: number } = {}
local function fog(level: number)
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atmo then
		return
	end
	local base = fogBase[atmo]
	if not base then
		base = atmo.Density
		fogBase[atmo] = base
	end
	local maxD = math.max(base, ctx.Config.fear.fogMax)
	atmo.Density = base + (maxD - base) * level
end

-- The stare (v4) -----------------------------------------------------------------------------------------------

-- A Big Mike's neck (R15 Neck in the Head, R6 Neck in the Torso; a Motor6D or an AnimationConstraint), the part it
-- turns from, and the joint frame's rotation in that part's space. yaw / pitch: where his head points now (radians,
-- eased); target: the hero character he is looking at (re-picked 5x a second, only with a line of sight).
type Stare = {
	joint: Instance,
	part0: BasePart,
	frame: CFrame,
	head: BasePart,
	yaw: number,
	pitch: number,
	target: Model?,
	posed: boolean,
}
local stares: { [Model]: Stare } = {}
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function neckOf(m: Model): Stare?
	local head = m:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return nil
	end
	for _, d in m:GetDescendants() do
		if d.Name ~= "Neck" then
			continue
		end
		local part0: BasePart? = nil
		local frame = CFrame.identity
		if d:IsA("Motor6D") then
			part0, frame = d.Part0, d.C0.Rotation
		elseif d:IsA("AnimationConstraint") and d.Attachment0 then
			local a0 = d.Attachment0 :: Attachment
			local p0 = a0.Parent
			if p0 and p0:IsA("BasePart") then
				part0, frame = p0, a0.CFrame.Rotation
			end
		end
		if part0 then
			local s: Stare = {
				joint = d :: Instance,
				part0 = part0,
				frame = frame,
				head = head,
				yaw = 0,
				pitch = 0,
				target = nil,
				posed = false,
			}
			return s
		end
	end
	return nil
end

local function stareFor(m: Model): Stare?
	local s = stares[m]
	if s and s.joint.Parent and s.head.Parent == m then
		return s
	end
	local found = neckOf(m)
	stares[m] = found :: any
	return found
end

-- Can Big Mike's head see this hero's head? (Nothing between them but the two of them.)
local function sees(m: Model, s: Stare, char: Model, at: Vector3): boolean
	rayParams.FilterDescendantsInstances = { m, char }
	return Workspace:Raycast(s.head.Position, at - s.head.Position, rayParams) == nil
end

-- 5x a second: each Big Mike picks the nearest hero (not hiding, not stunned) in stareRange he has a line of sight to.
local function pickTargets(mikes: { Model })
	local range = ctx.Config.fear.stareRange
	for _, m in mikes do
		local s = stareFor(m)
		if not s then
			continue
		end
		s.target = nil
		if m:GetAttribute("Stunned") == true then
			continue
		end
		local best = range
		for _, p in Players:GetPlayers() do
			local char = p.Character
			if char == m or not char or p:GetAttribute("Role") ~= "Hero" or p:GetAttribute("Hidden") then
				continue
			end
			local head = char:FindFirstChild("Head") :: BasePart?
			if not head then
				continue
			end
			local d = (head.Position - s.head.Position).Magnitude
			if d < best and sees(m, s, char, head.Position) then
				best, s.target = d, char
			end
		end
	end
	for m in stares do
		if not m.Parent or not table.find(mikes, m) then
			stares[m] = nil
		end
	end
end

-- Where the head turned by (yaw, pitch) looks, in the world.
local function lookOf(s: Stare): Vector3
	return s.part0.CFrame:VectorToWorldSpace((CFrame.Angles(0, s.yaw, 0) * CFrame.Angles(s.pitch, 0, 0)).LookVector)
end

-- After the Animator has posed this frame (as KillerSwing does): turn each head towards its target, slowly.
local function stareStep(dt: number)
	local F = ctx.Config.fear
	local maxYaw, maxPitch = math.rad(F.stareYaw), math.rad(F.starePitch)
	for _, s in stares do
		local wantYaw, wantPitch = 0, 0
		local target = s.target
		local th = target and target:FindFirstChild("Head") :: BasePart?
		if th then
			local dir = s.part0.CFrame:VectorToObjectSpace(th.Position - s.head.Position)
			wantYaw = math.clamp(math.atan2(-dir.X, -dir.Z), -maxYaw, maxYaw)
			wantPitch = math.clamp(math.atan2(dir.Y, Vector2.new(dir.X, dir.Z).Magnitude), -maxPitch, maxPitch)
		end
		local k = math.min(1, dt * 2.5)
		s.yaw += (wantYaw - s.yaw) * k
		s.pitch += (wantPitch - s.pitch) * k
		if th or math.abs(s.yaw) + math.abs(s.pitch) > 0.01 then
			-- the turn in the torso's space, carried into the joint's own frame
			local turn = CFrame.Angles(0, s.yaw, 0) * CFrame.Angles(s.pitch, 0, 0)
			local joint: any = s.joint -- a Motor6D or an AnimationConstraint: both have Transform
			joint.Transform = s.frame:Inverse() * turn * s.frame
			s.posed = true
		elseif s.posed then
			local joint: any = s.joint
			joint.Transform = CFrame.identity -- back to the Animator
			s.posed = false
		end
	end
end

-- Is a Big Mike's head pointing right at this hero (within stareCone) as his target? 0..1 eased towards it.
local stareTime = 0
local stareToastAt = 0
local function watchedStep(dt: number, hero: boolean)
	local F = ctx.Config.fear
	local char = player.Character
	local head = char and char:FindFirstChild("Head") :: BasePart?
	local on = false
	if hero and head and not player:GetAttribute("Hidden") then
		local cone = math.cos(math.rad(F.stareCone))
		for _, s in stares do
			if s.target == char then
				local to = head.Position - s.head.Position
				if to.Magnitude > 0.1 and lookOf(s):Dot(to.Unit) >= cone then
					on = true
					break
				end
			end
		end
	end
	stareTime = if on then stareTime + dt else 0
	local want = if stareTime >= F.stareHold then 1 else 0
	watched += (want - watched) * math.min(1, dt * (if want > watched then 5 else 1.5))
	if want == 1 and os.clock() >= stareToastAt then
		stareToastAt = os.clock() + 20
		Hud.toast("He's looking right at you.", "bad")
	end
end

-- Frame update -------------------------------------------------------------------------------------------------

local function update(dt: number)
	lockGiantStates()
	local mikes = bigMikes()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hero = player:GetAttribute("Role") == "Hero"
	local level = 0
	chased = false
	if hero and root then
		local terror = ctx.Config.killer.terrorRadius
		local best = math.huge
		for _, m in mikes do
			if m == player.Character then
				continue
			end
			local d = ((m.PrimaryPart :: BasePart).Position - root.Position).Magnitude
			-- a stalking Big Mike makes no heartbeat until he's almost on top of you (he's a giant: 12 studs)
			if m:GetAttribute("Stalking") ~= true or d < 12 then
				best = math.min(best, d)
			end
			local ai = m:GetAttribute("State") ~= nil
			if
				(ai and m:GetAttribute("TargetUserId") == player.UserId and m:GetAttribute("State") == "Chase")
				or (not ai and d < 30 and m:GetAttribute("Stalking") ~= true)
			then
				chased = true
			end
		end
		level = math.clamp(1 - (best - 12) / (terror - 12), 0, 1)
	end
	-- v4: his stare makes the heart jump
	watchedStep(dt, hero)
	level = math.max(level, watched * 0.9)
	shown += (level - shown) * math.min(1, dt * 4)
	Hud.setFear(shown, watched)
	Controls.fovSqueeze = watched * 8
	Sounds.loop("heartbeat", shown, 0.85 + shown * 0.6)
	Sounds.loop("chase", if chased then 1 else 0)
	local state = ctx.info:GetAttribute("State")
	local inTown = (hero or player:GetAttribute("Role") == "Killer") and (state == "HeadStart" or state == "Hunt")
	Sounds.loop("ambience", if inTown then 1 else 0.35)
	voicesStep(dt, mikes, if hero and not player:GetAttribute("Hidden") then root else nil)
	-- v4: the fog closes in with the heartbeat; static near phones and radios, and under his stare
	fog(if hero then shown else 0)
	Sounds.loop("static", math.max(staticLevel, watched * 0.6))
end

-- Runs right after the default camera each frame.
local function camera(dt: number)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local t = os.clock()
	if mode == "hide" then
		local peek = player:GetAttribute("HidePeek")
		if typeof(peek) == "CFrame" then
			cam.CameraType = Enum.CameraType.Scriptable
			cam.FieldOfView = 62
			cam.CFrame = peek * CFrame.Angles(math.sin(t * 0.7) * 0.015, math.sin(t * 0.45) * 0.05, 0)
		end
	elseif mode == "jumpscare" then
		local m = scareKiller
		local head = m and m:FindFirstChild("Head") :: BasePart?
		local age = t - scareStart
		if head and age < 1.0 then
			cam.CameraType = Enum.CameraType.Scriptable
			cam.FieldOfView = 55
			local hc = head.CFrame
			-- start outside the (giant) mask and lunge in towards it
			local hs = head.Size.Y
			local eye = (hc * CFrame.new(0, 0.25 * hs, -math.max(3.6, hs * 2.6) + age * 1.6)).Position
			local shakeCf =
				CFrame.Angles((math.random() - 0.5) * 0.06, (math.random() - 0.5) * 0.06, (math.random() - 0.5) * 0.04)
			cam.CFrame = CFrame.lookAt(eye, hc.Position + Vector3.new(0, 0.15 * hs, 0)) * shakeCf
		end
	elseif mode == "normal" and cam.CameraType == Enum.CameraType.Custom then
		local roar = math.max(0, roarUntil - t) -- v4: a roar's stagger rattles the view
		local k = (if chased then shown * 0.006 else 0) + shake * 0.03 + math.min(roar, 1) * 0.045
		if k > 0.0005 then
			cam.CFrame *= CFrame.Angles(
				(math.random() - 0.5) * k,
				(math.random() - 0.5) * k,
				(math.random() - 0.5) * k * 0.5
			)
		end
	end
	shake *= math.exp(-dt * 8)
end

-- A world-space marker at pos for a few seconds (BillboardGui on a local anchor part).
local function ping(pos: Vector3, label: string, seconds: number)
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.CFrame = CFrame.new(pos + Vector3.new(0, 6, 0))
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(150, 46)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.Parent = anchor
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
	l.TextColor3 = Color3.fromRGB(255, 70, 50)
	l.TextStrokeTransparency = 0.2
	l.Text = `! {label} !`
	l.TextScaled = true
	l.Parent = bb
	anchor.Parent = Workspace.CurrentCamera
	task.delay(seconds, function()
		anchor:Destroy()
	end)
end

-- Big Mike's Sense: highlight each sensed character/NPC through walls.
local function sensed(models: { Model })
	local seconds = ctx.Config.killer.senseSeconds
	for _, m in models do
		if typeof(m) == "Instance" and m:IsA("Model") and m.Parent then
			local h = Instance.new("Highlight")
			h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			h.FillColor = Color3.fromRGB(255, 40, 40)
			h.FillTransparency = 0.5
			h.OutlineColor = Color3.fromRGB(255, 200, 200)
			h.Adornee = m
			h.Parent = Workspace.CurrentCamera
			task.delay(seconds, function()
				h:Destroy()
			end)
		end
	end
	Hud.toast(if #models > 0 then `You sense {#models} nearby...` else "You sense no one nearby.", "bad")
end

local sirenOn = false
local function siren()
	sirenOn = not sirenOn
	for i, inst in CollectionService:GetTagged("Siren") do
		if inst:IsA("BasePart") then
			local lit = (i % 2 == 0) == sirenOn
			inst.Transparency = if lit then 0 else 0.75
			local l = inst:FindFirstChildOfClass("PointLight")
			if l then
				l.Enabled = lit
			end
		end
	end
end

function Fear.init(c, hud, sounds, controls)
	ctx = c
	Hud = hud
	Sounds = sounds
	Controls = controls
	player = c.player
	RunService.RenderStepped:Connect(update)
	RunService:BindToRenderStep("EscapeFearCamera", Enum.RenderPriority.Camera.Value + 1, camera)
	-- v4: the lights his presence reaches, the stare (posed after the Animator, as KillerSwing does)
	for _, d in Workspace:GetDescendants() do
		track(d)
	end
	Workspace.DescendantAdded:Connect(track)
	Workspace.DescendantRemoving:Connect(function(d: Instance)
		if d:IsA("Light") then
			lamps[d :: Light] = nil
		end
	end)
	RunService.PreSimulation:Connect(stareStep)
	c.remotes:WaitForChild(c.Net.Roared).OnClientEvent:Connect(function(_pos: unknown, seconds: unknown)
		roarUntil = os.clock() + (if type(seconds) == "number" then seconds else 1.6)
	end)
	player:GetAttributeChangedSignal("Hidden"):Connect(function()
		if player:GetAttribute("Hidden") then
			mode = "hide"
		elseif mode == "hide" then
			resetCamera()
		end
	end)
	c.remotes:WaitForChild(c.Net.Caught).OnClientEvent:Connect(function(killer: Model?)
		Sounds.play("sting")
		Hud.showCaught(killer ~= nil)
		if killer then
			mode = "jumpscare"
			scareKiller = killer
			scareStart = os.clock()
		end
	end)
	c.remotes:WaitForChild(c.Net.Hit).OnClientEvent:Connect(function()
		Sounds.play("hit")
	end)
	c.remotes:WaitForChild(c.Net.Ping).OnClientEvent:Connect(ping)
	c.remotes:WaitForChild(c.Net.SenseResult).OnClientEvent:Connect(sensed)
	player.CharacterAdded:Connect(function(char: Model)
		local root = char:WaitForChild("HumanoidRootPart", 5) :: BasePart?
		resetCamera()
		-- after a jumpscare the camera is wherever it was; put it back behind the new character
		local cam = Workspace.CurrentCamera
		if cam and root then
			local cf = root.CFrame
			cam.CFrame = CFrame.lookAt(cf.Position - cf.LookVector * 12 + Vector3.new(0, 5, 0), cf.Position)
		end
	end)
	task.spawn(function()
		local acc = 0
		while true do
			local mikes = bigMikes()
			lightsTick(mikes)
			acc += 1
			if acc % 5 == 0 then
				siren()
			end
			if acc % 3 == 0 then
				pickTargets(mikes)
				local own = player.Character
				local ownRoot = own and own:FindFirstChild("HumanoidRootPart") :: BasePart?
				local cam = Workspace.CurrentCamera
				local listener = if ownRoot then ownRoot.Position elseif cam then cam.Focus.Position else nil
				staticLevel = if listener then staticFor(mikes, listener) else 0
			end
			task.wait(0.08)
		end
	end)
end

return Fear
