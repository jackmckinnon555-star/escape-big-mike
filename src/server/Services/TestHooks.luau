--!strict
-- TestHooks: STUDIO-ONLY commands for automated play-tests (Studio MCP execute_luau / the command bar).
-- Live servers never create the hook. Usage from a server-context script in Studio:
--   local hooks = game:GetService("ServerStorage"):WaitForChild("TestHooks")
--   hooks:Invoke("state")                    --> round attributes, players, AI killers, townsfolk
--   hooks:Invoke("skip")                     -- end the current phase now
--   hooks:Invoke("setTime", 30)              -- seconds left in the current phase
--   hooks:Invoke("forceKiller", userId|nil)  -- this player is Big Mike next round (needs 2+ players)
--   hooks:Invoke("killers", false)           -- freeze (false) / unfreeze (true) every AI Big Mike
--   hooks:Invoke("killerTo", x, y, z)        -- move the first AI Big Mike (ground position)
--   hooks:Invoke("alarm", n)                 -- add n to the police alarm
--   hooks:Invoke("police")                   -- the police arrive now (gate opens)
--   hooks:Invoke("give", userId?, kind)      -- give "Bat" | "Pan" | "Medkit"
--   hooks:Invoke("hit", userId?)             -- Big Mike's sickle lands (wound, then catch)
--   hooks:Invoke("guard", userId?)           -- the movement guard's view (trusted/body/live position, limit, timers)
--   hooks:Invoke("follow", i, userId?)       -- townsperson i follows the player
--   hooks:Invoke("tp", userId?, x, y, z)     -- teleport a player
--   hooks:Invoke("catch", userId?)           -- the player is caught
--   hooks:Invoke("hide", userId?)            -- hide the player in the nearest wardrobe
--   hooks:Invoke("leave", userId?)           -- leave the wardrobe
--   hooks:Invoke("shopBuy", itemId, userId?) / ("shopEquip", itemId, userId?)  -- Candy shop
--   hooks:Invoke("product", key, userId?) / ("pass", key, userId?)            -- Robux (id 0 = Studio simulation)
--   hooks:Invoke("navAudit", opts?)          -- can a giant Big Mike reach every spot? (Lib/NavAudit)
--   hooks:Invoke("group", state, userId?)    -- GroupBonus state: "member" | "not-member" | "pending-rejoin" ...
--   hooks:Invoke("ambient")                  -- the ambient trick-or-treaters and porch hosts
--   hooks:Invoke("ashby") / ("radioOnline") / ("sedation", n) / ("stun", seconds?)  -- Dr. Ashby (AshbyService)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local TestHooks = {}
local ctx: any

local function playerOf(userId: unknown): Player
	local p = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else Players:GetPlayers()[1]
	assert(p, "no such player in this server")
	return p
end

local function floor3(v: Vector3): { number }
	return { math.floor(v.X), math.floor(v.Y), math.floor(v.Z) }
end

local COMMANDS: { [string]: (...any) -> any } = {
	state = function()
		local players = {}
		for _, p in Players:GetPlayers() do
			local root = ctx.Services.HeroService.Root(p)
			table.insert(players, {
				name = p.Name,
				userId = p.UserId,
				attributes = p:GetAttributes(),
				data = ctx.Services.DataService.Get(p),
				pos = if root then floor3(root.Position) else nil,
				snaps = ctx.Services.HeroService.GuardSnaps(p), -- movement-guard snap-backs (should stay 0 in honest play)
			})
		end
		local townsfolk = {}
		for i, r in ctx.Services.ResidentService.All() do
			table.insert(townsfolk, {
				index = i, -- for the follow command
				special = r.special, -- "" or Sheriff / Nurse / Mayor
				name = r.name,
				state = r.state,
				leader = if r.leader then r.leader.Name else nil,
				pos = if r.model.Parent then floor3(r.root.Position) else nil,
			})
		end
		return {
			round = ctx.Services.RoundService.Info():GetAttributes(),
			players = players,
			aiKillers = ctx.Services.KillerService.Info(),
			killerPlayer = if ctx.Services.KillerPlayerService.Player()
				then ctx.Services.KillerPlayerService.Player().Name
				else nil,
			townsfolk = townsfolk,
			mock = ctx.Services.DataService.IsMock,
		}
	end,
	skip = function()
		ctx.Services.RoundService.Skip()
		return true
	end,
	setTime = function(seconds)
		ctx.Services.RoundService.SetTimeLeft(tonumber(seconds) or 0)
		return true
	end,
	forceKiller = function(userId)
		ctx.Services.RoundService.Info():SetAttribute("ForceKiller", userId)
		return userId
	end,
	killers = function(on)
		ctx.Services.KillerService.SetActive(on == true)
		return on == true
	end,
	killerTo = function(x, y, z)
		ctx.Services.KillerService.TeleportFirst(Vector3.new(x, y, z))
		return true
	end,
	alarm = function(n)
		ctx.Services.ObjectiveService.AddAlarm(tonumber(n) or 0)
		return ctx.Services.ObjectiveService.Alarm()
	end,
	police = function()
		ctx.Services.ObjectiveService.PoliceArrive()
		return true
	end,
	give = function(userId, kind)
		local tool = ctx.Services.ItemService.Give(playerOf(userId), kind)
		return if tool then tool.Name else nil
	end,
	hit = function(userId)
		local models = ctx.Services.KillerService.Models()
		local p = playerOf(userId)
		local killer = models[1] or p.Character
		ctx.Services.HeroService.Hit(p, killer, false)
		return p:GetAttribute("Health"), p:GetAttribute("Role")
	end,
	guard = function(userId)
		return ctx.Services.HeroService.GuardInfo(playerOf(userId))
	end,
	follow = function(i, userId)
		ctx.Services.ResidentService.ForceFollow(tonumber(i) or 1, playerOf(userId))
		return true
	end,
	tp = function(userId, x, y, z)
		ctx.Services.HeroService.Teleport(playerOf(userId), CFrame.new(x, y, z))
		return true
	end,
	catch = function(userId)
		return ctx.Services.HeroService.Catch(playerOf(userId), nil)
	end,
	hide = function(userId)
		local p = playerOf(userId)
		local root = ctx.Services.HeroService.Root(p)
		assert(root, "no character")
		local best, bestD = nil, math.huge
		for _, c in ctx.Services.HideService.Closets() do
			local d = (c.exit.Position - root.Position).Magnitude
			if d < bestD then
				best, bestD = c, d
			end
		end
		assert(best, "no wardrobes")
		ctx.Services.HeroService.Teleport(p, best.exit)
		task.wait(0.2)
		ctx.Services.HideService.Hide(p, best) -- the same function the wardrobe prompt calls
		return p:GetAttribute("Hidden")
	end,
	shopBuy = function(itemId, userId)
		return ctx.Services.ShopService.Buy(playerOf(userId), itemId)
	end,
	shopEquip = function(itemId, userId)
		return ctx.Services.ShopService.Equip(playerOf(userId), itemId)
	end,
	product = function(key, userId) -- id 0 in Studio = simulated purchase through the real receipt path
		ctx.Services.PurchaseService.PromptProduct(playerOf(userId), key)
		return true
	end,
	pass = function(key, userId)
		ctx.Services.PurchaseService.PromptPass(playerOf(userId), key)
		return true
	end,
	navAudit = function(opts) -- Big Mike reachability audit (Lib/NavAudit)
		local Lib = script.Parent.Parent:WaitForChild("Lib")
		return (require :: any)(Lib:WaitForChild("NavAudit")).run(ctx, opts)
	end,
	group = function(state, userId)
		ctx.Services.GroupBonus.SetStateForTest(playerOf(userId), state)
		return playerOf(userId):GetAttribute("GroupState")
	end,
	leave = function(userId)
		ctx.Services.HideService.Release(playerOf(userId), true)
		return true
	end,
	ambient = function() -- the trick-or-treaters and porch hosts (AmbientService)
		return ctx.Services.AmbientService.Info()
	end,
	ashby = function() -- radios, the call, who is returning, each Big Mike's sedation
		return ctx.Services.AshbyService.Info()
	end,
	ashbyPick = function() -- what the return pick sees right now (candidates, offers, holds)
		return ctx.Services.AshbyService.PickInfo()
	end,
	radioOnline = function() -- the emergency radios come online now (skips ashby.radioDelay)
		ctx.Services.AshbyService.ForceOnline()
		return true
	end,
	sedation = function(v) -- set every Big Mike's sedation meter
		for _, m in ctx.Services.KillerService.Models() do
			ctx.Services.AshbyService.SetSedation(m, tonumber(v) or 0)
		end
		return true
	end,
	stun = function(seconds) -- stun every Big Mike, as a bat would
		for _, m in ctx.Services.KillerService.Models() do
			ctx.Services.KillerService.Stun(m, tonumber(seconds) or ctx.Config.killer.stunSeconds)
		end
		return true
	end,
	-- v4 --------------------------------------------------------------------------------------------------------
	power = function() -- the blackout, its sectors and how many of each sector's lamps are lit
		return ctx.Services.PowerService.Info()
	end,
	blackout = function() -- the power dies now (skips blackout.atMin..atMax)
		ctx.Services.PowerService.Blackout()
		return ctx.Services.PowerService.Info()
	end,
	distract = function() -- car alarms armed / used, alarms and bangs tonight
		return ctx.Services.DistractionService.Info()
	end,
	carAlarm = function(i) -- set off parked car i's alarm (no hero needed)
		return ctx.Services.DistractionService.TestAlarm(tonumber(i) or 1)
	end,
	throw = function(userId, x, y, z) -- a hero's throw at a point (they must hold the Firecracker out)
		ctx.Services.DistractionService.TestThrow(
			playerOf(userId),
			Vector3.new(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0)
		)
		return ctx.Services.DistractionService.Info()
	end,
	tractor = function() -- fuel, running, through the hedge, where it is, whether the hedge gap is solid
		return ctx.Services.TractorService.Info()
	end,
	tractorFuel = function(n) -- set the tank (0..cans)
		ctx.Services.TractorService.SetFuel(tonumber(n) or 0)
		return ctx.Services.TractorService.Info()
	end,
	tractorStart = function() -- fill it and start it now
		ctx.Services.TractorService.ForceStart()
		return ctx.Services.TractorService.Info()
	end,
	roar = function() -- every active AI Big Mike roars now (cooldown ignored)
		return ctx.Services.KillerService.ForceRoar()
	end,
	killPower = function(x, y, z, range, seconds) -- a Lights Out at a point
		return ctx.Services.PowerService.KillPower(
			Vector3.new(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0),
			tonumber(range) or ctx.Config.killer.lightsOutRange,
			tonumber(seconds) or ctx.Config.killer.lightsOutSeconds
		)
	end,
}

function TestHooks.Init(c)
	ctx = c
end

function TestHooks.Start()
	if not RunService:IsStudio() then
		return
	end
	local hook = Instance.new("BindableFunction")
	hook.Name = "TestHooks"
	hook.OnInvoke = function(command: string, ...: any)
		local fn = COMMANDS[command]
		assert(fn, `unknown TestHooks command {command}`)
		return fn(...)
	end
	hook.Parent = ServerStorage
	print("[TestHooks] ready (Studio only)")
end

return TestHooks
