--!strict
-- PowerService: the town's electric lights (Config.blackout; docs/V4-PLAN.md Track E).
--   Sectors  - every map light with the attribute Powered (street lights, porch and room lamps, shed bulbs, the shop
--              ceilings, the Gas & Go canopy) belongs to the sector of its nearest fuse box (layout.fuseBoxes). Fire
--              (candles, lanterns, jack-o'-lanterns) never goes out.
--   Blackout - a random time into the Hunt every sector dies. Heroes find Fuses (laid at free item spots) and hold E
--              at a blown box to bring its sector back; a fixed box stays fixed.
--   Lights Out - a player Big Mike kills the powered lights around him for a while (KillPower; KillerPlayerService).
-- A light is on only while its sector has power and no Lights Out holds it. MapService.IsLit reads Light.Enabled, so
-- the dark is real: townsfolk spot Big Mike from shorter range in it. The light's neon glow parts dim with it.
-- RoundInfo attributes: PowerOut (the blackout is on), PowerFixed (boxes fixed), PowerBoxes (boxes in town).
local Players = game:GetService("Players")

local Nav = require(script.Parent.Parent:WaitForChild("Lib"):WaitForChild("Nav"))
local Gear = require(script.Parent.Parent:WaitForChild("World"):WaitForChild("Gear"))

local PowerService = {}
local ctx: any
local B: any -- Config.blackout

type Glow = { part: BasePart, material: Enum.Material, color: Color3 }
type Lamp = { light: Light, glows: { Glow }, sector: number, killedUntil: number }
type Sector = { lamps: { Lamp }, powered: boolean, box: Gear.FuseBox?, cf: CFrame }

local sectors: { Sector } = {}
local lamps: { Lamp } = {}
local folder: Folder?
local token = 0
local blackout = false
local fixed = 0

local function info(): Folder
	return ctx.Services.RoundService.Info()
end

local DARK = Color3.fromRGB(40, 38, 34)

-- Put one lamp's light and glow in step with its sector and any Lights Out.
local function apply(l: Lamp, now: number)
	local on = sectors[l.sector].powered and now >= l.killedUntil
	if l.light.Enabled ~= on then
		l.light.Enabled = on
		for _, g in l.glows do
			g.part.Material = if on then g.material else Enum.Material.SmoothPlastic
			g.part.Color = if on then g.color else DARK
		end
	end
end

local function applyAll()
	local now = os.clock()
	for _, l in lamps do
		apply(l, now)
	end
end

local function publish()
	local i = info()
	i:SetAttribute("PowerOut", blackout)
	i:SetAttribute("PowerFixed", fixed)
	i:SetAttribute("PowerBoxes", #sectors)
end

-- The neon parts that glow for a light: its own part if neon, and the neon lamp parts right beside it in the same
-- model (a porch light's PointLight sits on an invisible part next to the glowing lamp).
local function glowsFor(light: Light): { Glow }
	local out: { Glow } = {}
	local part = light.Parent
	if not part or not part:IsA("BasePart") then
		return out
	end
	local function add(p: BasePart)
		table.insert(out, { part = p, material = p.Material, color = p.Color })
	end
	if part.Material == Enum.Material.Neon then
		add(part)
	end
	local model = part.Parent
	if model then
		for _, d in model:GetChildren() do
			if d ~= part and d:IsA("BasePart") and d.Material == Enum.Material.Neon then
				if (d.Position - part.Position).Magnitude <= 1.6 then
					add(d)
				end
			end
		end
	end
	return out
end

-- How many electric lights within range of pos are on right now (Lights Out refuses where there are none).
function PowerService.LitNear(pos: Vector3, range: number): number
	local n = 0
	for _, l in lamps do
		local part = l.light.Parent :: BasePart
		if l.light.Enabled and (part.Position - pos).Magnitude <= range then
			n += 1
		end
	end
	return n
end

-- Lights Out: every powered light within range of pos dies for `seconds` (its sector's power is untouched).
-- Returns how many went out.
function PowerService.KillPower(pos: Vector3, range: number, seconds: number): number
	local now = os.clock()
	local n = 0
	for _, l in lamps do
		local part = l.light.Parent :: BasePart
		if (part.Position - pos).Magnitude <= range then
			if l.light.Enabled then
				n += 1
			end
			l.killedUntil = math.max(l.killedUntil, now + seconds)
			apply(l, now)
		end
	end
	local night = token
	task.delay(seconds + 0.05, function()
		if night == token then
			applyAll()
		end
	end)
	return n
end

local function onFix(player: Player, i: number, night: number)
	local s = sectors[i]
	local box = s.box
	if not box or s.powered or night ~= token or ctx.Services.HeroService.Role(player) ~= "Hero" then
		return
	end
	if not ctx.Services.ItemService.Find(player, "Fuse") then
		ctx.Services.HeroService.Refuse(player, "You need a fuse. Look in the houses.")
		return
	end
	local at = box.model:GetPivot().Position
	local from = ctx.Services.HeroService.ReachNear(player, at, B.reachRange)
	if not from or not Nav.reachable(from, at, ctx.Services.MapService.Furniture()) then
		ctx.Services.HeroService.Refuse(player, "Get closer to the fuse box.")
		return
	end
	if night ~= token or s.powered or not ctx.Services.ItemService.Consume(player, "Fuse") then
		return
	end
	s.powered = true
	fixed += 1
	Gear.setFuseBox(box, true)
	box.prompt:SetAttribute("Active", false)
	applyAll()
	ctx.Services.HeroService.AddCandy(player, ctx.Config.rewards.fix)
	if fixed >= #sectors then
		blackout = false
		ctx.Services.RemoteGate.NotifyAll(`{player.DisplayName} fixed the last fuse box. The lights are back!`, "good")
	else
		ctx.Services.RemoteGate.NotifyAll(`{player.DisplayName} fixed a fuse box: power {fixed}/{#sectors}.`, "good")
	end
	publish()
end

-- The power dies: every sector goes dark, the boxes blow, and Fuses turn up around town.
function PowerService.Blackout()
	if blackout or not ctx.Services.RoundService.InRound() then
		return
	end
	blackout = true
	fixed = 0
	for _, s in sectors do
		s.powered = false
		if s.box then
			Gear.setFuseBox(s.box, false)
			s.box.prompt:SetAttribute("Active", true)
		end
	end
	applyAll()
	publish()
	ctx.Services.ItemService.SpawnExtra("Fuse", B.fuses)
	ctx.Services.RemoteGate.FireAll(ctx.Net.WorldSound, "powerDown", nil)
	for _, p in Players:GetPlayers() do
		local role = ctx.Services.HeroService.Role(p)
		if role == "Hero" then
			ctx.Services.RemoteGate.Notify(
				p,
				"THE POWER'S OUT! Find fuses in the houses and fix the fuse boxes.",
				"alarm"
			)
			for _, s in sectors do
				ctx.Services.RemoteGate.Fire(p, ctx.Net.Ping, s.cf.Position, "FUSE BOX", B.pingSeconds)
			end
		elseif role == "Killer" then
			ctx.Services.RemoteGate.Notify(p, "The town's power is out. The dark is yours.", "bad")
		end
	end
	-- an AI Big Mike doesn't need telling: the dark simply helps him (townsfolk spot him later)
end

-- A new night: power on everywhere, fresh boxes.
function PowerService.SetupRound()
	PowerService.Cleanup()
	folder = ctx.Services.MapService.NewRoundFolder("Power")
	local night = token
	for i, s in sectors do
		local box = Gear.fuseBox(folder :: Folder, s.cf)
		s.box = box
		box.prompt.Triggered:Connect(function(player: Player)
			onFix(player, i, night)
		end)
	end
	publish()
end

-- The Hunt began: the power dies blackout.atMin..atMax seconds from now.
function PowerService.OnHunt()
	local night = token
	local wait = B.atMin + math.random() * (B.atMax - B.atMin)
	task.delay(wait, function()
		if night == token then
			PowerService.Blackout()
		end
	end)
end

function PowerService.Cleanup()
	token += 1
	blackout = false
	fixed = 0
	if folder then
		folder:Destroy()
		folder = nil
	end
	for _, s in sectors do
		s.powered = true
		s.box = nil
	end
	for _, l in lamps do
		l.killedUntil = 0
	end
	applyAll()
	publish()
end

-- Test helpers (TestHooks only).
function PowerService.Info(): { [string]: any }
	local out = {}
	for i, s in sectors do
		local lit = 0
		for _, l in s.lamps do
			if l.light.Enabled then
				lit += 1
			end
		end
		out[i] = { powered = s.powered, lamps = #s.lamps, lit = lit, pos = s.cf.Position }
	end
	return { blackout = blackout, fixed = fixed, sectors = out }
end

function PowerService.Init(c)
	ctx = c
	B = c.Config.blackout
end

function PowerService.Start()
	local layout = ctx.Services.MapService.Layout()
	for _, cf in layout.fuseBoxes do
		table.insert(sectors, { lamps = {}, powered = true, box = nil, cf = cf })
	end
	if #sectors == 0 then
		return
	end
	for _, d in layout.root:GetDescendants() do
		if d:IsA("Light") and d:GetAttribute("Powered") == true then
			local part = d.Parent
			if part and part:IsA("BasePart") then
				local best, bestD = 1, math.huge
				for i, s in sectors do
					local dist = (s.cf.Position - part.Position).Magnitude
					if dist < bestD then
						best, bestD = i, dist
					end
				end
				local l: Lamp = { light = d, glows = glowsFor(d), sector = best, killedUntil = 0 }
				table.insert(lamps, l)
				table.insert(sectors[best].lamps, l)
			end
		end
	end
	publish()
end

return PowerService
