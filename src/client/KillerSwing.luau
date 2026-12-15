--!strict
-- KillerSwing: draws Big Mike's sickle reap on this client, for every Big Mike (AI rig or player character).
-- The server only marks a swing on the model (attributes SwingAt = server time, SwingFor = seconds; KillerRig.swing):
-- each client animates characters itself, and the avatar's AnimationConstraint joints ignore a pose set on the
-- server, so the right shoulder's Transform is overridden here every frame of the swing, after the Animator wrote it.
-- The reap: drawn back out to his right (70% of SwingFor, the wind-up), swept across in front of him at chest height,
-- then held a moment. Never an overhead stab (rbx-games IP rule; see World/KillerRig).
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local KillerSwing = {}

local HOLD = 0.3 -- seconds the arm stays swept through before the Animator gets it back

type Swing = { joint: Instance, t0: number, dur: number, drawn: CFrame, through: CFrame }
local active: { [Model]: Swing } = {}

local function shoulderOf(m: Model): Instance?
	for _, d in m:GetDescendants() do
		if
			(d.Name == "RightShoulder" or d.Name == "Right Shoulder")
			and (d:IsA("Motor6D") or d:IsA("AnimationConstraint"))
		then
			return d
		end
	end
	return nil
end

local function setTransform(joint: Instance, cf: CFrame)
	-- a Motor6D or an AnimationConstraint (shoulderOf): both have Transform
	(joint :: any).Transform = cf
end

local function start(m: Model)
	local t0 = m:GetAttribute("SwingAt")
	local dur = m:GetAttribute("SwingFor")
	local joint = shoulderOf(m)
	local hum = m:FindFirstChildOfClass("Humanoid")
	if type(t0) ~= "number" or type(dur) ~= "number" or dur <= 0 or not joint or not hum then
		return
	end
	-- in both rigs' shoulder frames Y is up; R15 raises the arm forward about X, R6 about Z
	local raiseAxis = if hum.RigType == Enum.HumanoidRigType.R15 then Vector3.xAxis else Vector3.zAxis
	local function pose(yaw: number, raise: number): CFrame
		return CFrame.fromAxisAngle(Vector3.yAxis, math.rad(yaw)) * CFrame.fromAxisAngle(raiseAxis, math.rad(raise))
	end
	-- negative yaw = out to his right
	active[m] = { joint = joint, t0 = t0, dur = dur, drawn = pose(-80, 85), through = pose(45, 80) }
end

local function step()
	if next(active) == nil then
		return
	end
	local now = Workspace:GetServerTimeNow()
	for m, s in active do
		local e = now - s.t0
		if not s.joint.Parent or e > s.dur + HOLD then
			active[m] = nil
		elseif e >= 0 then
			local windUp = s.dur * 0.7
			local cf = if e < windUp
				then CFrame.new():Lerp(s.drawn, e / windUp)
				elseif e < s.dur then s.drawn:Lerp(s.through, (e - windUp) / (s.dur - windUp))
				else s.through
			setTransform(s.joint, cf)
		end
	end
end

local function watch(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	local m = inst :: Model
	m:GetAttributeChangedSignal("SwingAt"):Connect(function()
		start(m)
	end)
end

function KillerSwing.init(ctx)
	local tag = ctx.Net.KILLER_TAG
	for _, m in CollectionService:GetTagged(tag) do
		watch(m)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(watch)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(function(inst)
		if inst:IsA("Model") then
			active[inst :: Model] = nil
		end
	end)
	-- after the Animator has written this frame's pose, before physics moves the parts
	RunService.PreSimulation:Connect(step)
end

return KillerSwing
