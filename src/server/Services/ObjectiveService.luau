--!strict
-- ObjectiveService: the police and the way out.
--   Alarm (0-100) rises when a hero calls the police from a house phone (each phone works once) and when
--   townsfolk scream. At 100 the police are dispatched; when they arrive the north gate swings open and any
--   hero who reaches the exit road escapes (townsfolk brought there are rescued too).
--   Big Mike hears every call: a player Big Mike gets a ping on the house, an AI one comes to look.
-- Also scatters candy (the soft currency) around town each round.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Nav = require(script.Parent.Parent:WaitForChild("Lib"):WaitForChild("Nav"))
local Props = require(script.Parent.Parent:WaitForChild("World"):WaitForChild("Props"))

local ObjectiveService = {}
local ctx: any
local P: any -- Config.police
local layout: any
local folder: Folder?
local alarm = 0
local dispatched = false
local policeHere = false
local roundToken = 0
local escapeConn: RBXScriptConnection?
local rng = Random.new()
-- a candy's 3-stud hitbox is touched by a limb: where the guard vouches the toucher is (HeroService.Near) is within
-- this many studs of it (a limb's reach from the root, plus room for the guard's sample age)
local CANDY_REACH = 8

local function info(): Folder
	return ctx.Services.RoundService.Info()
end

local function isHero(player: Player): boolean
	return ctx.Services.HeroService.Role(player) == "Hero"
end

local function poseGate(angle: number)
	local g = layout.gate
	g.left:PivotTo(g.leftHinge * CFrame.Angles(0, math.rad(angle), 0))
	g.right:PivotTo(g.rightHinge * CFrame.Angles(0, -math.rad(angle), 0))
end

local function closeGate()
	policeHere = false
	poseGate(0)
	layout.gate.spot.Enabled = false
	layout.gate.lamp.Material = Enum.Material.SmoothPlastic
	layout.gate.lamp.Color = Color3.fromRGB(40, 44, 40)
	if escapeConn then
		escapeConn:Disconnect()
		escapeConn = nil
	end
	info():SetAttribute("PoliceHere", false)
end

local function inZone(zone: any, pos: Vector3): boolean
	local rel = zone.cf:PointToObjectSpace(pos)
	return math.abs(rel.X) <= zone.size.X / 2
		and math.abs(rel.Y) <= zone.size.Y / 2
		and math.abs(rel.Z) <= zone.size.Z / 2
end

-- The police arrive: the gate opens and the exit road becomes the way out.
function ObjectiveService.PoliceArrive()
	if policeHere then
		return
	end
	policeHere = true
	info():SetAttribute("PoliceHere", true)
	layout.gate.lamp.Material = Enum.Material.Neon
	layout.gate.lamp.Color = Color3.fromRGB(80, 140, 255)
	layout.gate.spot.Color = Color3.fromRGB(150, 190, 255)
	layout.gate.spot.Enabled = true
	task.spawn(function()
		for i = 1, 30 do
			if not policeHere then
				return
			end
			poseGate(95 * math.sin(i / 30 * math.pi / 2))
			task.wait(0.08)
		end
	end)
	ctx.Services.RemoteGate.NotifyAll("THE POLICE ARE HERE! The north gate is open - escape!", "police")
	ctx.Services.KillerService.SetEnraged(true)
	ctx.Services.RoundService.OnPoliceArrived()
	local acc = 0
	escapeConn = RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.2 then
			return
		end
		acc = 0
		for _, p in ctx.Services.HeroService.ActiveHeroes() do
			-- where the movement guard vouches the hero is, never the raw live body: it moves no faster than the hero
			-- may run, a server move seeds it with the destination, it is nil while the live body has run ahead of it,
			-- and the guard never accepts a hero beyond the gate before the police arrive (Rules.offLimits snaps one
			-- who noclipped or flew out there to wait), so neither a teleport, a blink nor a crossing of the shut
			-- gate escapes: the walk from the gate to the exit zone (23+ studs) starts when it opens
			local pos = ctx.Services.HeroService.TrustedPosition(p)
			if pos and inZone(layout.escape, pos) then
				ctx.Services.HeroService.Escape(p)
			end
		end
	end)
end

local function dispatch()
	if dispatched then
		return
	end
	dispatched = true
	local at = Workspace:GetServerTimeNow() + P.dispatchSeconds
	info():SetAttribute("PoliceAt", at)
	ctx.Services.RemoteGate.NotifyAll(`The police are on their way! ({P.dispatchSeconds} s)`, "police")
	local token = roundToken
	task.delay(P.dispatchSeconds, function()
		if token == roundToken and ctx.Services.RoundService.InRound() then
			ObjectiveService.PoliceArrive()
		end
	end)
end

function ObjectiveService.AddAlarm(n: number)
	if dispatched or not ctx.Services.RoundService.InRound() then
		return
	end
	alarm = math.clamp(alarm + n, 0, 100)
	info():SetAttribute("Alarm", math.floor(alarm))
	if alarm >= 100 then
		dispatch()
	end
end

local function spawnPhone(spot: any)
	if not folder then
		return
	end
	local model, prompt = Props.phone(folder, spot.cf)
	prompt.Triggered:Connect(function(player: Player)
		if prompt:GetAttribute("Active") == false or not isHero(player) then
			return
		end
		local at = model:GetPivot().Position
		-- the guard's trusted position (or its guarded body for a moving hero), never the raw live body; yields briefly
		local from = ctx.Services.HeroService.ReachNear(player, at, 14)
		if not from or not Nav.reachable(from, at, ctx.Services.MapService.Furniture()) then
			ctx.Services.HeroService.Refuse(player, "Get closer to the phone.")
			return
		end
		if prompt:GetAttribute("Active") == false or not isHero(player) then
			return -- someone else called on it (or the night ended) while we waited
		end
		prompt:SetAttribute("Active", false)
		local body = model:FindFirstChild("Body")
		local light = body and body:FindFirstChildOfClass("PointLight")
		if light then
			light.Enabled = false
		end
		local data = ctx.Services.DataService.Get(player)
		if data then
			data.calls += 1
		end
		ctx.Services.HeroService.AddCandy(player, ctx.Config.rewards.call)
		ObjectiveService.AddAlarm(P.alarmPerCall)
		local pos = model:GetPivot().Position
		ctx.Services.KillerService.Noise(pos, 1000)
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("Role") == "Killer" then
				ctx.Services.RemoteGate.Notify(p, "Someone is calling the police!", "alarm")
				ctx.Services.RemoteGate.Fire(p, ctx.Net.Ping, pos, "PHONE CALL", 8)
			elseif p:GetAttribute("Role") == "Hero" then
				ctx.Services.RemoteGate.Notify(
					p,
					`{player.DisplayName} called the police. Alarm {math.floor(alarm)}%`,
					"police"
				)
			end
		end
	end)
end

local function spawnCandy(pos: Vector3)
	if not folder then
		return
	end
	local model, hit = Props.candy(folder, pos, rng)
	hit.Touched:Connect(function(part: BasePart)
		if not model.Parent then
			return
		end
		local char = part:FindFirstAncestorOfClass("Model")
		local player = char and Players:GetPlayerFromCharacter(char)
		-- a touch is reported by the client's physics: the guard's trusted position must be there too
		if player and isHero(player) and ctx.Services.HeroService.Near(player, hit.Position, CANDY_REACH) then
			model:Destroy()
			ctx.Services.HeroService.AddCandy(player, ctx.Config.rewards.candy)
		end
	end)
end

function ObjectiveService.SetupRound()
	ObjectiveService.Cleanup()
	roundToken += 1
	folder = ctx.Services.MapService.NewRoundFolder("Objectives")
	alarm = 0
	dispatched = false
	info():SetAttribute("Alarm", 0)
	info():SetAttribute("PoliceAt", 0)
	for _, spot in layout.phoneSpots do
		spawnPhone(spot)
	end
	local spots = table.clone(layout.candySpots)
	for i = #spots, 2, -1 do
		local j = rng:NextInteger(1, i)
		spots[i], spots[j] = spots[j], spots[i]
	end
	for i = 1, math.min(ctx.Config.objectives.candyCount, #spots) do
		spawnCandy(spots[i])
	end
end

function ObjectiveService.Cleanup()
	roundToken += 1
	if folder then
		folder:Destroy()
		folder = nil
	end
	closeGate()
	alarm = 0
	dispatched = false
	info():SetAttribute("Alarm", 0)
	info():SetAttribute("PoliceAt", 0)
end

function ObjectiveService.PoliceIsHere(): boolean
	return policeHere
end

function ObjectiveService.Alarm(): number
	return alarm
end

function ObjectiveService.Init(c)
	ctx = c
	P = c.Config.police
	layout = ctx.Services.MapService.Layout() -- MapService initialises first
end

function ObjectiveService.Start()
	closeGate()
end

return ObjectiveService
