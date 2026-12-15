--!strict
-- TractorService: a second way out (Config.tractor; docs/V4-PLAN.md Track G).
--   Gas cans  - tractor.cans (+ spareCans) laid at free item spots each night. A can is a Tool (Kind "GasCan"): its
--               carrier can't sprint, walks at carryFactor and can't hide (ItemService sets Carrying; Controls and
--               HeroService's movement guard apply it, HideService refuses).
--   Fuel      - a carrier holds E pourSeconds at the old tractor (Gear.tractor, by the pumpkin field's west hedge):
--               TractorFuel n/cans, shown to every hero.
--   Start     - full, any hero holds E startSeconds. The engine roars: an AI Big Mike within noiseRadius comes to look,
--               a player Big Mike gets a "TRACTOR" ping.
--   Break-out - it ploughs driveDistance studs west over driveSeconds; the hedge segment in its way (layout.tractorGap)
--               goes as its nose reaches it, and the field exit opens (TractorGone): any hero whom the movement guard
--               vouches is in layout.fieldEscape escapes, exactly as at the gate, police or not. Townsfolk they lead
--               out are rescued (ResidentService). The guard lets heroes into the lane beyond (Rules.offLimits).
-- The tractor and the hedge are back in place at the night's end.
local RunService = game:GetService("RunService")

local Lib = script.Parent.Parent:WaitForChild("Lib")
local World = script.Parent.Parent:WaitForChild("World")
local Nav = require(Lib:WaitForChild("Nav"))
local Gear = require(World:WaitForChild("Gear"))

local TractorService = {}
local ctx: any
local T: any -- Config.tractor
local layout: any

local tractor: Gear.Tractor? = nil
local home: CFrame = CFrame.identity
local gap: BasePart? = nil
local gapProps: { CanCollide: boolean, CanQuery: boolean, Transparency: number } =
	{ CanCollide = true, CanQuery = true, Transparency = 0 }
local fuel = 0
local running = false
local gone = false
local token = 0
local escapeConn: RBXScriptConnection?
local smoke: ParticleEmitter? = nil

local function info(): Folder
	return ctx.Services.RoundService.Info()
end

local function publish()
	local i = info()
	i:SetAttribute("TractorFuel", fuel)
	i:SetAttribute("TractorNeed", T.cans)
	i:SetAttribute("TractorRunning", running)
	i:SetAttribute("TractorGone", gone)
end

function TractorService.IsOpen(): boolean
	return gone
end

local function inZone(zone: any, pos: Vector3): boolean
	local rel = zone.cf:PointToObjectSpace(pos)
	return math.abs(rel.X) <= zone.size.X / 2
		and math.abs(rel.Y) <= zone.size.Y / 2
		and math.abs(rel.Z) <= zone.size.Z / 2
end

local function setGap(open: boolean)
	local g = gap
	if not g then
		return
	end
	g.CanCollide = if open then false else gapProps.CanCollide
	g.CanQuery = if open then false else gapProps.CanQuery
	g.Transparency = if open then 1 else gapProps.Transparency
end

local function setPrompt(t: Gear.Tractor)
	local full = fuel >= T.cans
	t.prompt.ActionText = if full then "Start the tractor" else "Pour fuel"
	t.prompt.HoldDuration = if full then T.startSeconds else T.pourSeconds
	t.prompt:SetAttribute("Active", not running and not gone)
	Gear.setGauge(t, fuel, T.cans)
end

-- The field exit is open: from now on a hero the guard vouches is in the zone escapes (as ObjectiveService does at
-- the gate).
local function openExit()
	gone = true
	publish()
	for _, p in ctx.Services.HeroService.ActiveHeroes() do
		ctx.Services.RemoteGate.Notify(p, "The west hedge is down! Escape through the pumpkin field!", "good")
		ctx.Services.RemoteGate.Fire(p, ctx.Net.Ping, layout.fieldEscape.cf.Position, "FIELD EXIT", T.pingSeconds)
	end
	local acc = 0
	escapeConn = RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.2 then
			return
		end
		acc = 0
		for _, p in ctx.Services.HeroService.ActiveHeroes() do
			local pos = ctx.Services.HeroService.TrustedPosition(p)
			if pos and inZone(layout.fieldEscape, pos) then
				ctx.Services.HeroService.Escape(p)
			end
		end
	end)
end

-- The engine catches: it ploughs west through the hedge.
local function drive(t: Gear.Tractor)
	running = true
	publish()
	setPrompt(t)
	local night = token
	ctx.Services.RemoteGate.FireAll(ctx.Net.WorldSound, "tractor", t.body)
	ctx.Services.KillerService.Noise(t.body.Position, T.noiseRadius)
	local kp = ctx.Services.KillerPlayerService.Player()
	if kp then
		ctx.Services.RemoteGate.Fire(kp, ctx.Net.Ping, t.body.Position, "TRACTOR", T.pingSeconds)
		ctx.Services.RemoteGate.Notify(kp, "The heroes started the old tractor by the pumpkin field!", "alarm")
	end
	local s = smoke
	if s then
		s.Enabled = true
	end
	task.spawn(function()
		local start = os.clock()
		local look = home.LookVector
		-- how far ahead the hedge's inner face is (the gap runs along Z, so Size.X is its thickness): the gap goes as
		-- the nose (half the body's length ahead) reaches it
		local g = gap
		local toHedge = if g then (g.Position - home.Position):Dot(look) - g.Size.X / 2 else 0
		local nose = t.body.Size.Z / 2
		local broke = false
		while night == token and t.model.Parent do
			local a = math.clamp((os.clock() - start) / T.driveSeconds, 0, 1)
			local along = T.driveDistance * a
			t.model:PivotTo(home + look * along)
			if not broke and along + nose >= toHedge then
				broke = true
				setGap(true)
			end
			if a >= 1 then
				break
			end
			task.wait()
		end
		if night ~= token then
			return
		end
		if not broke then
			setGap(true)
		end
		if s then
			s.Enabled = false
		end
		openExit()
	end)
end

local function onPrompt(player: Player)
	local t = tractor
	local Heroes = ctx.Services.HeroService
	if not t or running or gone or Heroes.Role(player) ~= "Hero" or not ctx.Services.RoundService.InRound() then
		return
	end
	local full = fuel >= T.cans
	if not full and not ctx.Services.ItemService.Find(player, "GasCan") then
		Heroes.Refuse(player, "It's out of gas. Find gas cans around town.")
		return
	end
	local at = t.body.Position
	local from = Heroes.ReachNear(player, at, T.reachRange)
	-- the tractor's own (solid) body and wheels never block the reach ray
	local ignore: { Instance } = table.clone(ctx.Services.MapService.Furniture())
	table.insert(ignore, t.model)
	if not from or not Nav.reachable(from, at, ignore) then
		Heroes.Refuse(player, "Get closer to the tractor.")
		return
	end
	if running or gone then
		return
	end
	if full then
		Heroes.AddCandy(player, ctx.Config.rewards.tractorStart)
		ctx.Services.RemoteGate.NotifyAll(
			`{player.DisplayName} started the old tractor! It's breaking through the west hedge!`,
			"good"
		)
		drive(t)
		return
	end
	if not ctx.Services.ItemService.Consume(player, "GasCan") then
		return
	end
	fuel += 1
	Heroes.AddCandy(player, ctx.Config.rewards.fuel)
	publish()
	setPrompt(t)
	for _, p in Heroes.ActiveHeroes() do
		ctx.Services.RemoteGate.Notify(
			p,
			if fuel >= T.cans
				then `{player.DisplayName} filled the tractor. Start it (hold E)!`
				else `{player.DisplayName} poured gas into the tractor: FUEL {fuel}/{T.cans}`,
			"good"
		)
	end
end

-- A new night: an empty tank, the tractor home, the hedge whole, gas cans at free item spots (after ItemService laid
-- tonight's items).
function TractorService.SetupRound()
	TractorService.Cleanup()
	ctx.Services.ItemService.SpawnExtra("GasCan", T.cans + T.spareCans)
	local t = tractor
	if t then
		setPrompt(t)
	end
end

-- The Hunt began: tell the heroes where the tractor is.
function TractorService.OnHunt()
	local t = tractor
	if not t then
		return
	end
	for _, p in ctx.Services.HeroService.ActiveHeroes() do
		ctx.Services.RemoteGate.Fire(p, ctx.Net.Ping, t.body.Position, "OLD TRACTOR", T.pingSeconds)
	end
end

function TractorService.Cleanup()
	token += 1
	fuel, running, gone = 0, false, false
	if escapeConn then
		escapeConn:Disconnect()
		escapeConn = nil
	end
	local t = tractor
	if t then
		t.model:PivotTo(home)
		setPrompt(t)
		t.prompt:SetAttribute("Active", false)
	end
	if smoke then
		smoke.Enabled = false
	end
	setGap(false)
	publish()
end

-- Test helpers (TestHooks only).
function TractorService.Info(): { [string]: any }
	local t = tractor
	return {
		fuel = fuel,
		need = T.cans,
		running = running,
		gone = gone,
		at = if t then t.body.Position else nil,
		gapSolid = if gap then gap.CanCollide else nil,
	}
end

function TractorService.SetFuel(n: number)
	fuel = math.clamp(n, 0, T.cans)
	publish()
	local t = tractor
	if t then
		setPrompt(t)
	end
end

function TractorService.ForceStart()
	local t = tractor
	if t and not running and not gone then
		fuel = T.cans
		drive(t)
	end
end

function TractorService.Init(c)
	ctx = c
	T = c.Config.tractor
end

function TractorService.Start()
	layout = ctx.Services.MapService.Layout()
	home = layout.tractor
	gap = layout.tractorGap
	local g = gap
	if g then
		gapProps = { CanCollide = g.CanCollide, CanQuery = g.CanQuery, Transparency = g.Transparency }
	end
	local t = Gear.tractor(layout.root, home)
	tractor = t
	home = t.model:GetPivot() -- its body's centre, as built (the layout's CFrame is its ground point)
	local puff = Instance.new("ParticleEmitter")
	puff.Rate = 18
	puff.Lifetime = NumberRange.new(0.8, 1.4)
	puff.Speed = NumberRange.new(3, 5)
	puff.SpreadAngle = Vector2.new(15, 15)
	puff.Size = NumberSequence.new(0.6, 2.2)
	puff.Transparency = NumberSequence.new(0.3, 1)
	puff.Color = ColorSequence.new(Color3.fromRGB(60, 60, 64))
	puff.EmissionDirection = Enum.NormalId.Right -- the exhaust stack is a cylinder stood up: its +X points up
	puff.Enabled = false
	puff.Parent = t.exhaust
	smoke = puff
	t.prompt.Triggered:Connect(onPrompt)
	TractorService.Cleanup()
end

return TractorService
