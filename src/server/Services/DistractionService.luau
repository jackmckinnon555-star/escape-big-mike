--!strict
-- DistractionService: the heroes' ways to pull Big Mike away (Config.distract; docs/V4-PLAN.md Track F).
--   Car alarms  - every parked car ("CarAlarm"-tagged by MapBuilder; never the police cruiser) has a hero prompt "Set
--                 off alarm" once per night, from the Hunt on. The lights flash, the alarm wails (3D), an AI Big Mike
--                 within alarmRadius comes to look and a player Big Mike gets a "CAR ALARM" ping.
--   Firecracker - a bundle (perBundle throws) laid at free item spots each night. Clicking with it out sends an aim
--                 point (client/AshbyClient). The server throws it from where the movement guard vouches the hero is:
--                 within throwRange, within throwAngle of their facing, and it lands where the line first meets
--                 something. After `fuse` s it bangs: an AI Big Mike within bangRadius comes to look, and a player Big
--                 Mike gets a "BANG" ping.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Lib = script.Parent.Parent:WaitForChild("Lib")
local World = script.Parent.Parent:WaitForChild("World")
local Nav = require(Lib:WaitForChild("Nav"))
local Gear = require(World:WaitForChild("Gear"))
local Props = require(World:WaitForChild("Props"))

local DistractionService = {}
local ctx: any
local D: any -- Config.distract

type Lamp = { part: BasePart, material: Enum.Material, color: Color3, flash: Color3 }
type Car = { model: Model, body: BasePart, prompt: ProximityPrompt, lamps: { Lamp }, used: boolean }

local cars: { Car } = {}
local folder: Folder?
local token = 0
local lastThrow: { [Player]: number } = {}
local alarms = 0
local bangs = 0

local HEAD_FLASH = Color3.fromRGB(255, 250, 220)
local TAIL_FLASH = Color3.fromRGB(255, 40, 30)

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function info(): Folder
	return ctx.Services.RoundService.Info()
end

-- Everyone a thrown cracker flies past: every character and every Big Mike.
local function ignoreList(): { Instance }
	local out: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(out, p.Character)
		end
	end
	for _, m in ctx.Services.KillerService.Models() do
		table.insert(out, m)
	end
	if folder then
		table.insert(out, folder :: Folder)
	end
	return out
end

-- Tell a player Big Mike where the noise is (an AI hears it through KillerService.Noise).
local function pingKiller(pos: Vector3, label: string, seconds: number)
	local kp = ctx.Services.KillerPlayerService.Player()
	if kp then
		ctx.Services.RemoteGate.Fire(kp, ctx.Net.Ping, pos, label, seconds)
	end
end

local function setLamps(car: Car, on: boolean)
	for _, l in car.lamps do
		l.part.Material = if on then Enum.Material.Neon else Enum.Material.SmoothPlastic
		l.part.Color = if on then l.flash else Color3.fromRGB(30, 28, 26)
	end
end

local function restoreLamps(car: Car)
	for _, l in car.lamps do
		l.part.Material = l.material
		l.part.Color = l.color
	end
end

-- The alarm goes off (the caller has checked the hero).
local function setOff(car: Car, player: Player?)
	car.used = true
	car.prompt:SetAttribute("Active", false)
	alarms += 1
	local pos = car.body.Position
	ctx.Services.RemoteGate.FireAll(ctx.Net.WorldSound, "carAlarm", car.body)
	ctx.Services.KillerService.Noise(pos, D.alarmRadius)
	pingKiller(pos, "CAR ALARM", D.alarmSeconds)
	if player then
		ctx.Services.RemoteGate.Notify(player, "The alarm is wailing. Big Mike will come to look - get clear!", "alarm")
	end
	local night = token
	task.spawn(function()
		local stop = os.clock() + D.alarmSeconds
		local on = true
		while os.clock() < stop and night == token and car.model.Parent do
			setLamps(car, on)
			on = not on
			task.wait(0.3)
		end
		if car.model.Parent then
			restoreLamps(car)
		end
	end)
end

local function onAlarm(player: Player, car: Car)
	local Heroes = ctx.Services.HeroService
	if car.used or Heroes.Role(player) ~= "Hero" or player:GetAttribute("Hidden") then
		return
	end
	if info():GetAttribute("State") ~= "Hunt" then
		return
	end
	local at = car.body.Position
	local from = Heroes.ReachNear(player, at, D.reachRange)
	-- the car's own (solid) body never blocks the reach ray
	local ignore: { Instance } = table.clone(ctx.Services.MapService.Furniture())
	table.insert(ignore, car.model)
	if not from or not Nav.reachable(from, at, ignore) then
		Heroes.Refuse(player, "Get closer to the car.")
		return
	end
	setOff(car, player)
end

-- The cracker fizzes where it landed, then bangs.
local function bang(land: Vector3, from: Vector3)
	local f = folder
	if not f then
		return
	end
	local stick = Instance.new("Part")
	stick.Name = "Firecracker"
	stick.Shape = Enum.PartType.Cylinder
	stick.Size = Vector3.new(1.1, 0.34, 0.34)
	stick.Color = Color3.fromRGB(176, 30, 30)
	stick.Material = Enum.Material.SmoothPlastic
	stick.Anchored = true
	stick.CanCollide = false
	stick.CanQuery = false
	stick.CanTouch = false
	stick.CFrame = CFrame.new(from)
	local fizz = Instance.new("ParticleEmitter")
	fizz.Rate = 30
	fizz.Lifetime = NumberRange.new(0.15, 0.35)
	fizz.Speed = NumberRange.new(3, 6)
	fizz.SpreadAngle = Vector2.new(60, 60)
	fizz.Size = NumberSequence.new(0.25, 0)
	fizz.Color = ColorSequence.new(Color3.fromRGB(255, 200, 80))
	fizz.LightEmission = 1
	fizz.Parent = stick
	stick.Parent = f
	-- a quick toss from the hand to where it lands
	TweenService:Create(stick, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		CFrame = CFrame.new(land + Vector3.new(0, 0.17, 0)) * CFrame.Angles(0, math.random() * math.pi, 0),
	}):Play()
	local night = token
	task.delay(D.fuse, function()
		if night ~= token or not stick.Parent then
			return
		end
		bangs += 1
		fizz.Enabled = false
		stick.Transparency = 1
		local flash = Instance.new("ParticleEmitter")
		flash.Rate = 0
		flash.Lifetime = NumberRange.new(0.2, 0.5)
		flash.Speed = NumberRange.new(12, 22)
		flash.SpreadAngle = Vector2.new(180, 180)
		flash.Size = NumberSequence.new(0.6, 0)
		flash.Color = ColorSequence.new(Color3.fromRGB(255, 240, 180), Color3.fromRGB(255, 120, 40))
		flash.LightEmission = 1
		flash.Parent = stick
		flash:Emit(60)
		ctx.Services.RemoteGate.FireAll(ctx.Net.WorldSound, "firecracker", land)
		ctx.Services.KillerService.Noise(land, D.bangRadius)
		pingKiller(land, "BANG", 5)
		task.delay(1.5, function()
			stick:Destroy()
		end)
	end)
end

local function throw(player: Player, aim: unknown)
	local Heroes = ctx.Services.HeroService
	if typeof(aim) ~= "Vector3" or not ctx.Services.RoundService.InRound() or Heroes.Role(player) ~= "Hero" then
		return
	end
	local a = aim :: Vector3
	if a.X ~= a.X or a.Y ~= a.Y or a.Z ~= a.Z or a.Magnitude > 1e5 then
		return -- NaN or absurd
	end
	local char = player.Character
	local tool = ctx.Services.ItemService.Find(player, "Firecracker")
	if not char or not tool or tool.Parent ~= char or player:GetAttribute("Hidden") then
		return
	end
	local now = os.clock()
	if now - (lastThrow[player] or 0) < 0.6 then
		return
	end
	local origin = Heroes.TrustedPosition(player)
	local root = Heroes.Root(player)
	if not origin or not root then
		return
	end
	local flatAim = Vector3.new(a.X - origin.X, 0, a.Z - origin.Z)
	local look = root.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if
		flatAim.Magnitude > 2
		and flatLook.Magnitude > 0.1
		and flatAim.Unit:Dot(flatLook.Unit) < math.cos(math.rad(D.throwAngle))
	then
		Heroes.Refuse(player, "Face the way you want to throw it.")
		return
	end
	lastThrow[player] = now
	local hand = origin + Vector3.new(0, 1.5, 0)
	local d = a - hand
	if d.Magnitude > D.throwRange then
		d = d.Unit * D.throwRange
	end
	-- it lands where the line first meets something (never through a wall), then drops to the ground
	rayParams.FilterDescendantsInstances = ignoreList()
	local land = hand + d
	local hit = Workspace:Raycast(hand, d, rayParams)
	if hit then
		land = hit.Position + hit.Normal * 0.3
	end
	local down = Workspace:Raycast(land + Vector3.new(0, 0.5, 0), Vector3.new(0, -60, 0), rayParams)
	if down then
		land = down.Position
	end
	local uses = ((tool:GetAttribute("Uses") :: number?) or 1) - 1
	if uses <= 0 then
		tool:Destroy()
	else
		Gear.setUses(tool, uses)
	end
	bang(land, hand)
end

-- A new night: firecrackers at free item spots (after ItemService laid tonight's items), every alarm armed.
function DistractionService.SetupRound()
	DistractionService.Cleanup()
	folder = ctx.Services.MapService.NewRoundFolder("Distractions")
	ctx.Services.ItemService.SpawnExtra("Firecracker", D.firecrackers)
	for _, car in cars do
		car.used = false
		car.prompt:SetAttribute("Active", false)
	end
end

-- The Hunt began: the car alarms can be set off from now on.
function DistractionService.OnHunt()
	for _, car in cars do
		car.prompt:SetAttribute("Active", not car.used)
	end
end

function DistractionService.Cleanup()
	token += 1
	alarms, bangs = 0, 0
	if folder then
		folder:Destroy()
		folder = nil
	end
	for _, car in cars do
		car.used = false
		car.prompt:SetAttribute("Active", false)
		restoreLamps(car)
	end
end

-- Test helpers (TestHooks only).
function DistractionService.Info(): { [string]: any }
	local used = 0
	for _, car in cars do
		if car.used then
			used += 1
		end
	end
	return { cars = #cars, used = used, alarms = alarms, bangs = bangs }
end

function DistractionService.TestAlarm(i: number): boolean
	local car = cars[i]
	if not car or car.used then
		return false
	end
	setOff(car, nil)
	return true
end

function DistractionService.TestThrow(player: Player, aim: Vector3)
	lastThrow[player] = nil
	throw(player, aim)
end

function DistractionService.Init(c)
	ctx = c
	D = c.Config.distract
end

function DistractionService.Start()
	local layout = ctx.Services.MapService.Layout()
	for _, m in layout.root:GetDescendants() do
		if not m:IsA("Model") or not m:HasTag("CarAlarm") then
			continue
		end
		local body = m:FindFirstChild("Body")
		if not body or not body:IsA("BasePart") then
			continue
		end
		local lamps: { Lamp } = {}
		for _, p in m:GetChildren() do
			if p:IsA("BasePart") and (p.Name == "Headlight" or p.Name == "Taillight") then
				table.insert(lamps, {
					part = p,
					material = p.Material,
					color = p.Color,
					flash = if p.Name == "Headlight" then HEAD_FLASH else TAIL_FLASH,
				})
			end
		end
		local prompt = Props.prompt(body, "Set off alarm", "Car", D.alarmHold, "Hero", 9)
		prompt:SetAttribute("Active", false)
		local car: Car = { model = m, body = body, prompt = prompt, lamps = lamps, used = false }
		table.insert(cars, car)
		prompt.Triggered:Connect(function(player: Player)
			onAlarm(player, car)
		end)
	end
	ctx.Services.RemoteGate.On(ctx.Net.ThrowFirecracker, function(player: Player, aim: unknown)
		throw(player, aim)
	end, { rate = 3, burst = 3 })
	Players.PlayerRemoving:Connect(function(p)
		lastThrow[p] = nil
	end)
end

return DistractionService
