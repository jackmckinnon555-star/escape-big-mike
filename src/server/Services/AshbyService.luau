--!strict
-- AshbyService: Dr. Theo Ashby, the retired town doctor who has studied the Big Mike legend for years (Config.ashby;
-- pure rules in Rules.sedationStep / sedationHit / dartHits / ashbyPick, Lune spec ashby.spec.luau).
--   Radios  - two emergency radios (MapBuilder layout.radioSpots) stay dark until ashby.radioDelay into the Hunt.
--             Then a hero holds E on one to call Dr. Ashby (once a night; Big Mike hears it like a phone call). A
--             player Big Mike can wreck an online radio (hold E): offline for ashby.wreckSeconds. The AI ignores them.
--   Return  - the call brings back the EARLIEST-caught hero who is still caught and took no Second Chance tonight
--             (Rules.ashbyPick; a hero still deciding on a paid Second Chance is waited for, never overruled). If
--             nobody is caught yet, the next hero caught returns. He arrives at the safest spawn (HeroService.Return),
--             unhurt, shielded a moment, dressed as Ashby (AshbyKit) with a tranquilizer pistol, and is a full hero:
--             warn, rescue, hide, escape. Player attribute Ashby = true. He is never offered a Second Chance.
--   Darts   - the client sends only an aim point (Net.AshbyFire). The server fires from where the movement guard
--             vouches he is, at most ashby.dartAngle off the way his body faces, and hits a Big Mike whose (guarded)
--             body lies within ashby.dartRadius of the aim ray, in range, with nothing solid between. A hit stuns him
--             ashby.dartStun and adds ashby.perDart sedation.
--   Sedation- 0..100 per Big Mike (model attribute Sedation; a player Big Mike's player attribute too, for his HUD):
--             fills while Ashby stays close with nothing between, wears off otherwise. Full AND stunned (a dart, a bat,
--             the Sheriff) = a "Sedate" prompt on Big Mike for Ashby only. Starting the hold keeps him down for it
--             (once a stun); finishing it ends the night: "BIG MIKE SEDATED!" - every hero still in town escapes,
--             every townsperson still in town is saved, and Ashby gets ashby.sedateBonus Candy.
-- Reference: the mechanic is borrowed from Halloween: The Game (2026), where radios call a famous doctor back as a
-- respawned player; our character, look, name and words are our own (docs/V3-PLAN.md, Track D).
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Nav = require(script.Parent.Parent:WaitForChild("Lib"):WaitForChild("Nav"))
local AshbyKit = require(script.Parent.Parent:WaitForChild("World"):WaitForChild("AshbyKit"))

local AshbyService = {}
local ctx: any
local A: any -- Config.ashby

type RadioState = { kit: AshbyKit.Radio, state: string, pos: Vector3 }

local folder: Folder?
local radios: { RadioState } = {}
local token = 0 -- bumped every night (and by Cleanup): a stale timer does nothing
local called = false
local returned = false -- Ashby has come back tonight
local pendingToldAt = -math.huge -- "the next hero caught returns" was announced (once a call)
local order: { Player } = {} -- heroes in the order they were caught tonight
local caughtAt: { [Player]: number } = {}
local failed: { [Player]: boolean } = {} -- a return that failed: never picked again tonight
local returning: Player? = nil
local returningUntil = 0
local sedation: { [Model]: number } = {}
local sedatePrompts: { [Model]: ProximityPrompt } = {}
local pinned: { [Model]: boolean } = {} -- a Sedate hold kept him down during this stun already
local dartReady: { [Player]: number } = {}

local function info(): Folder
	return ctx.Services.RoundService.Info()
end

local function isHero(player: Player): boolean
	return ctx.Services.HeroService.Role(player) == "Hero"
end

local function isAshby(player: Player): boolean
	return isHero(player) and player:GetAttribute("Ashby") == true
end

-- Every Dr. Ashby in town (there is at most one a night, but nothing here relies on it).
local function ashbys(): { Player }
	local out = {}
	for _, p in ctx.Services.HeroService.ActiveHeroes() do
		if p:GetAttribute("Ashby") == true then
			table.insert(out, p)
		end
	end
	return out
end

-- Where a blow or a dart lands on this Big Mike: a player Big Mike's guarded body (no dodging by a blink or a
-- hover), the AI rig's root.
local function mikeAt(m: Model): Vector3?
	local root = m.PrimaryPart
	if not root then
		return nil
	end
	local owner = Players:GetPlayerFromCharacter(m)
	return (if owner then ctx.Services.HeroService.BodyPosition(owner) else nil) or root.Position
end

-- The radios' summary on RoundInfo (Net.luau): "called" once the call is made, else "online" while any can be used.
local function publishRadios()
	local summary = "dark"
	if called then
		summary = "called"
	else
		for _, r in radios do
			if r.state == "online" then
				summary = "online"
			end
		end
	end
	info():SetAttribute("Radio", summary)
end

local function setRadio(r: RadioState, state: string)
	r.state = state
	r.kit.model:SetAttribute("State", state)
	local online = state == "online"
	AshbyKit.setRadioLit(r.kit, online)
	r.kit.call:SetAttribute("Active", online)
	r.kit.wreck:SetAttribute("Active", online)
	publishRadios()
end

local function bigMikePlayer(): Player?
	return ctx.Services.KillerPlayerService.Player()
end

-- The radios come online (or one comes back after a wreck): pinged on every hero's and Big Mike's map.
local function announceOnline(list: { RadioState })
	for _, p in Players:GetPlayers() do
		local role = ctx.Services.HeroService.Role(p)
		if role == "Hero" or role == "Killer" then
			for _, r in list do
				ctx.Services.RemoteGate.Fire(p, ctx.Net.Ping, r.pos, "RADIO", A.radioPingSeconds)
			end
		end
		if role == "Hero" then
			ctx.Services.RemoteGate.Notify(
				p,
				if #list > 1
					then "RADIO ONLINE! Hold E on an emergency radio to call Dr. Theo Ashby."
					else "A radio is back online! Hold E on it to call Dr. Theo Ashby.",
				"good"
			)
		elseif role == "Killer" then
			ctx.Services.RemoteGate.Notify(
				p,
				"The emergency radios are working. Wreck them (hold E) before someone calls for help.",
				"bad"
			)
		end
	end
end

-- Who comes back as Dr. Ashby (Rules.ashbyPick over tonight's catches, earliest first). Starts the return, waits
-- for a hero deciding on a Second Chance, or leaves the call pending until the next hero is caught.
local function tryReturn()
	if not called or returned or returning or not ctx.Services.RoundService.InRound() then
		return
	end
	-- never at dawn: the night's last heroes are "caught" by the clock then (RoundService), with no night left
	local round = info()
	local left = ((round:GetAttribute("EndsAt") :: number?) or 0) - Workspace:GetServerTimeNow()
	if round:GetAttribute("State") ~= "Hunt" or left < 5 then
		return
	end
	local Purchase = ctx.Services.PurchaseService
	local cands = {}
	for i, p in order do
		cands[i] = {
			caught = p.Parent == Players and ctx.Services.HeroService.Role(p) == "Caught" and not failed[p],
			usedChance = Purchase.UsedSecondChance(p),
			offerOpen = Purchase.OfferOpen(p),
		}
	end
	local idx, waiting = ctx.Rules.ashbyPick(cands)
	if idx then
		local p = order[idx]
		returning = p
		-- the catch's jumpscare and the lobby respawn come first (HeroService.Catch: round.caughtLobbyDelay), then
		-- the respawn itself: bounded, and the night is held open meanwhile (HoldsRound)
		returningUntil = os.clock() + ctx.Config.round.caughtLobbyDelay + 15
		task.spawn(AshbyService.ReturnAs, p, token)
	elseif not waiting and pendingToldAt < 0 then
		pendingToldAt = os.clock()
		for _, h in ctx.Services.HeroService.ActiveHeroes() do
			ctx.Services.RemoteGate.Notify(
				h,
				"Dr. Ashby is on his way: the next hero Big Mike catches comes back as him.",
				"info"
			)
		end
	end
end

-- Bring `player` back into town as Dr. Ashby (tryReturn picked them). Yields.
function AshbyService.ReturnAs(player: Player, night: number)
	local Heroes = ctx.Services.HeroService
	local ready = (caughtAt[player] or 0) + ctx.Config.round.caughtLobbyDelay + 0.6
	while os.clock() < ready and night == token do
		task.wait(0.1)
	end
	local loadWait = os.clock() + 5
	while Heroes.Respawning(player) and os.clock() < loadWait and night == token do
		task.wait(0.1)
	end
	local ok, back = false, false
	if night == token and player.Parent == Players then
		ok, back = (pcall :: any)(Heroes.Return, player, AshbyKit.description(), A.returnShield)
	end
	if night ~= token then
		return -- the night ended meanwhile (Cleanup reset everything)
	end
	returning = nil
	if not ok or not back then
		if not ok then
			warn(`[AshbyService] return failed for {player.Name}: {back}`)
		end
		failed[player] = true
		tryReturn() -- the next in line, if any
		return
	end
	returned = true
	player:SetAttribute("Ashby", true)
	local char = player.Character
	if char then
		AshbyKit.dress(char)
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		AshbyKit.tranq(A.darts).Parent = backpack
	end
	info():SetAttribute("AshbyName", player.DisplayName)
	ctx.Services.RemoteGate.NotifyAll(
		`DR. THEO ASHBY IS IN TOWN! {player.DisplayName} came back to put Big Mike to sleep.`,
		"good"
	)
	ctx.Services.RemoteGate.Notify(
		player,
		"You're Dr. Ashby. Dart Big Mike and stay close to sedate him - when he's stunned and fully sedated, hold E on him.",
		"good"
	)
	local mike = bigMikePlayer()
	if mike then
		ctx.Services.RemoteGate.Notify(mike, "Dr. Ashby has come for you. Don't let him get close.", "bad")
	end
end

local function radioReach(player: Player, r: RadioState, range: number): boolean
	local from = ctx.Services.HeroService.ReachNear(player, r.pos, range)
	return from ~= nil and Nav.reachable(from, r.pos, ctx.Services.MapService.Furniture())
end

local function onCall(player: Player, r: RadioState, night: number)
	if r.state ~= "online" or called or not isHero(player) then
		return
	end
	-- the guard's trusted position (or its guarded body for a moving hero), never the raw live body; yields briefly
	if not radioReach(player, r, A.reachRange) then
		ctx.Services.HeroService.Refuse(player, "Get closer to the radio.")
		return
	end
	if night ~= token or r.state ~= "online" or called or not isHero(player) then
		return -- someone else called (or Big Mike wrecked it, or the night ended) while we waited
	end
	called = true
	for _, other in radios do
		setRadio(other, "called")
	end
	ctx.Services.HeroService.AddCandy(player, ctx.Config.rewards.call)
	ctx.Services.KillerService.Noise(r.pos, 1000)
	for _, p in Players:GetPlayers() do
		local role = ctx.Services.HeroService.Role(p)
		if role == "Killer" then
			ctx.Services.RemoteGate.Notify(p, "Someone radioed for Dr. Ashby!", "alarm")
			ctx.Services.RemoteGate.Fire(p, ctx.Net.Ping, r.pos, "RADIO CALL", 8)
		elseif role == "Hero" or role == "Caught" then
			ctx.Services.RemoteGate.Notify(p, `{player.DisplayName} radioed Dr. Theo Ashby!`, "good")
		end
	end
	tryReturn()
end

local function onWreck(player: Player, r: RadioState, night: number)
	local Killer = ctx.Services.KillerPlayerService
	if r.state ~= "online" or called or not Killer.IsKiller(player) or not Killer.CanAct() then
		return
	end
	-- the giant stands ~3 studs off the counter and his root rides ~6.6 up
	if not ctx.Services.HeroService.ReachNear(player, r.pos, 16) then
		ctx.Services.HeroService.Refuse(player, "Get closer to the radio.")
		return
	end
	if night ~= token or r.state ~= "online" or called then
		return
	end
	setRadio(r, "wrecked")
	r.kit.model:SetAttribute("BackAt", Workspace:GetServerTimeNow() + A.wreckSeconds)
	ctx.Services.RemoteGate.Notify(player, `Radio wrecked. It's dead for {A.wreckSeconds} s.`, "good")
	for _, h in ctx.Services.HeroService.ActiveHeroes() do
		ctx.Services.RemoteGate.Notify(h, `Big Mike wrecked a radio! It's dead for {A.wreckSeconds} s.`, "bad")
	end
	task.delay(A.wreckSeconds, function()
		if
			night == token
			and (r.state :: string) == "wrecked"
			and not called
			and ctx.Services.RoundService.InRound()
		then
			setRadio(r, "online")
			announceOnline({ r })
		end
	end)
end

-- The night ends on Big Mike sedated (RoundService.Sedated first, so the end of the Hunt knows why).
local function sedate(player: Player)
	local Svc = ctx.Services
	if not Svc.RoundService.Sedated(player.DisplayName) then
		return
	end
	for _, m in Svc.KillerService.Models() do
		Svc.KillerService.Stun(m, 30) -- out cold until the night's over
	end
	Svc.HeroService.AddCandy(player, A.sedateBonus)
	Svc.RemoteGate.NotifyAll(`BIG MIKE SEDATED! Dr. Ashby ({player.DisplayName}) put him to sleep.`, "good")
	Svc.ResidentService.SaveAll()
	for _, p in Svc.HeroService.ActiveHeroes() do
		Svc.HideService.Release(p, false)
		Svc.HeroService.Escape(p)
	end
end

-- The Sedate prompt on a Big Mike (made once per body; shown to Ashby only, while he is full and stunned).
local function sedatePrompt(m: Model): ProximityPrompt?
	local existing = sedatePrompts[m]
	if existing and existing.Parent then
		return existing
	end
	local root = m.PrimaryPart
	if not root then
		return nil
	end
	local att = Instance.new("Attachment")
	att.Name = "SedateAt"
	att.Parent = root
	local p = Instance.new("ProximityPrompt")
	p.ActionText = "Sedate"
	p.ObjectText = "Big Mike"
	p.HoldDuration = A.sedateHoldSeconds
	p.MaxActivationDistance = A.sedateRange
	p.RequiresLineOfSight = false
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.GamepadKeyCode = Enum.KeyCode.ButtonX
	p:SetAttribute("For", "Ashby")
	p:SetAttribute("Active", false)
	p.Parent = att
	local function ready(): boolean
		return (sedation[m] or 0) >= A.sedationMax and m:GetAttribute("Stunned") == true
	end
	p.PromptButtonHoldBegan:Connect(function(player: Player)
		-- starting the hold keeps him down for it, once a stun (a dart lasts ashby.dartStun < the hold)
		if isAshby(player) and ready() and not pinned[m] then
			pinned[m] = true
			ctx.Services.KillerService.Stun(m, A.sedateHoldSeconds + 0.75)
			local mike = Players:GetPlayerFromCharacter(m)
			if mike then
				ctx.Services.RemoteGate.Notify(mike, "Dr. Ashby is sedating you!", "bad")
			end
		end
	end)
	p.Triggered:Connect(function(player: Player)
		if not isAshby(player) or not ready() then
			return
		end
		local at = mikeAt(m)
		if not at or not ctx.Services.HeroService.ReachNear(player, at, A.sedateRange + 2) then
			ctx.Services.HeroService.Refuse(player, "Get right up to Big Mike.")
			return
		end
		if isAshby(player) and ready() then
			sedate(player)
		end
	end)
	sedatePrompts[m] = p
	return p
end

-- Sedation, every tick (5 Hz): fill while an Ashby is close with nothing between, else wear off; show the Sedate
-- prompt while a Big Mike is full and stunned.
local function step(dt: number)
	local list = ashbys()
	for _, m in ctx.Services.KillerService.Models() do
		local at = mikeAt(m)
		if not at then
			continue
		end
		local near = false
		for _, a in list do
			if a:GetAttribute("Hidden") ~= true then
				local Heroes = ctx.Services.HeroService
				local pos = Heroes.TrustedPosition(a) or Heroes.BodyPosition(a)
				if pos and (pos - at).Magnitude <= A.nearRange and Nav.clear(pos + Vector3.new(0, 1.5, 0), at) then
					near = true
					break
				end
			end
		end
		local before = sedation[m] or 0
		local meter = ctx.Rules.sedationStep(before, dt, near, A)
		sedation[m] = meter
		local shown = math.floor(meter)
		if m:GetAttribute("Sedation") ~= shown then
			m:SetAttribute("Sedation", shown)
			local owner = Players:GetPlayerFromCharacter(m)
			if owner then
				owner:SetAttribute("Sedation", shown)
			end
		end
		local stunned = m:GetAttribute("Stunned") == true
		if not stunned then
			pinned[m] = nil
		end
		if #list > 0 or meter > 0 then
			local p = sedatePrompt(m)
			if p then
				local active = #list > 0 and stunned and meter >= A.sedationMax
				if p:GetAttribute("Active") ~= active then
					p:SetAttribute("Active", active)
				end
			end
		end
	end
	for m in sedation do
		if not m.Parent then
			sedation[m] = nil
			sedatePrompts[m] = nil
			pinned[m] = nil
		end
	end
end

-- A dart (Net.AshbyFire). aim = the world point the client aimed at; only its direction from the guarded eye counts.
local function fire(player: Player, aim: unknown)
	if typeof(aim) ~= "Vector3" then
		return
	end
	local point = aim :: Vector3
	if point ~= point or point.Magnitude > 1e5 then -- NaN or absurd
		return
	end
	if not isAshby(player) or player:GetAttribute("Hidden") == true then
		return
	end
	local char = player.Character
	local tool = char and char:FindFirstChildOfClass("Tool")
	if not tool or tool:GetAttribute("Kind") ~= "Tranq" then
		return
	end
	local darts = (tool:GetAttribute("Uses") :: number?) or 0
	local now = os.clock()
	if darts <= 0 or (dartReady[player] or 0) > now then
		return
	end
	local Heroes = ctx.Services.HeroService
	local root = Heroes.Root(player)
	local from = Heroes.TrustedPosition(player) or Heroes.BodyPosition(player)
	if not root or not from then
		return
	end
	dartReady[player] = now + A.dartCooldown
	darts -= 1
	AshbyKit.setDarts(tool, darts)
	local eye = from + Vector3.new(0, 1.5, 0)
	local look = root.CFrame.LookVector
	local aimRel = point - eye
	local hit: Model? = nil
	local hitAt: Vector3? = nil
	local best = math.huge
	for _, m in ctx.Services.KillerService.Models() do
		local at = mikeAt(m)
		if at then
			local rel = at - eye
			if
				rel.Magnitude < best
				and ctx.Rules.dartHits(aimRel.X, aimRel.Y, aimRel.Z, look.X, look.Z, rel.X, rel.Y, rel.Z, A)
				and Nav.clear(eye, at)
			then
				hit, hitAt, best = m, at, rel.Magnitude
			end
		end
	end
	-- the dart's flight, for everyone: a thin streak from the barrel to where it struck (or as far as it flew)
	local reach = if aimRel.Magnitude > 1e-3 then aimRel.Unit * math.min(A.dartRange, aimRel.Magnitude) else look
	local stop = hitAt or (eye + reach)
	if folder then
		local len = (stop - eye).Magnitude
		if len > 0.5 then
			local streak = Instance.new("Part")
			streak.Name = "Dart"
			streak.Anchored = true
			streak.CanCollide = false
			streak.CanQuery = false
			streak.CanTouch = false
			streak.CastShadow = false
			streak.Material = Enum.Material.Neon
			streak.Color = Color3.fromRGB(255, 170, 60)
			streak.Size = Vector3.new(0.08, 0.08, len)
			streak.CFrame = CFrame.lookAt(eye, stop) * CFrame.new(0, 0, -len / 2)
			streak.Parent = folder
			task.delay(0.15, function()
				streak:Destroy()
			end)
		end
	end
	if hit then
		if hit:GetAttribute("Stunned") ~= true then
			ctx.Services.KillerService.Stun(hit, A.dartStun)
		end
		local meter = ctx.Rules.sedationHit(sedation[hit] or 0, A)
		sedation[hit] = meter
		hit:SetAttribute("Sedation", math.floor(meter))
		local owner = Players:GetPlayerFromCharacter(hit)
		if owner then
			owner:SetAttribute("Sedation", math.floor(meter))
			ctx.Services.RemoteGate.Notify(owner, "A dart! You feel drowsy...", "bad")
		end
		Heroes.AddCandy(player, ctx.Config.rewards.stun)
		local data = ctx.Services.DataService.Get(player)
		if data then
			data.stuns += 1
		end
		ctx.Services.RemoteGate.Notify(
			player,
			if meter >= A.sedationMax
				then "Dart hit! He's fully sedated - hold E on him while he's down!"
				else `Dart hit! Big Mike is {math.floor(meter)}% sedated.`,
			"good"
		)
	end
	if darts <= 0 then
		ctx.Services.RemoteGate.Notify(player, "Out of darts. Stay close to him to keep him drowsy.", "info")
		task.delay(0.3, function()
			tool:Destroy()
		end)
	end
end

-- A new night: the radios go up dark in their spots.
function AshbyService.SetupRound()
	AshbyService.Cleanup()
	folder = ctx.Services.MapService.NewRoundFolder("Ashby")
	local spots = ctx.Services.MapService.Layout().radioSpots
	local night = token
	for _, cf in spots do
		local kit = AshbyKit.radio(folder :: Folder, cf)
		local r: RadioState = { kit = kit, state = "dark", pos = kit.model:GetPivot().Position }
		kit.call.Triggered:Connect(function(player: Player)
			onCall(player, r, night)
		end)
		kit.wreck.Triggered:Connect(function(player: Player)
			onWreck(player, r, night)
		end)
		table.insert(radios, r)
		setRadio(r, "dark")
	end
	publishRadios()
end

-- The Hunt began: the radios come online ashby.radioDelay from now.
function AshbyService.OnHunt()
	local night = token
	task.delay(A.radioDelay, function()
		if night ~= token or called or not ctx.Services.RoundService.InRound() then
			return
		end
		local list = {}
		for _, r in radios do
			if r.state == "dark" then
				setRadio(r, "online")
				table.insert(list, r)
			end
		end
		if #list > 0 then
			announceOnline(list)
		end
	end)
end

-- HeroService: a hero was caught (by Big Mike, at dawn, or by dying).
function AshbyService.OnCaught(player: Player)
	if not ctx.Services.RoundService.InRound() then
		return
	end
	if not table.find(order, player) then
		table.insert(order, player)
	end
	caughtAt[player] = os.clock()
	tryReturn()
end

-- RoundService: keep the night open while a caught hero is on the way back as Ashby (bounded), or the call is
-- waiting on a hero deciding on a Second Chance (bounded by PurchaseService's own offer window). Polled 5x a second
-- during the Hunt, which also re-tries a call that was waiting.
function AshbyService.HoldsRound(): boolean
	if returning then
		if os.clock() < returningUntil then
			return true
		end
		returning = nil -- gave up waiting on a stuck respawn
	end
	if not called or returned then
		return false
	end
	tryReturn()
	if returning then
		return true
	end
	for _, p in order do
		if p.Parent == Players and ctx.Services.PurchaseService.OfferOpen(p) then
			return true
		end
	end
	return false
end

-- The night is over (or failed): everything back to a clean slate.
function AshbyService.Cleanup()
	token += 1
	if folder then
		folder:Destroy()
		folder = nil
	end
	table.clear(radios)
	called, returned, returning, returningUntil = false, false, nil, 0
	pendingToldAt = -math.huge
	table.clear(order)
	table.clear(caughtAt)
	table.clear(failed)
	for m, p in sedatePrompts do
		if p.Parent then
			(p.Parent :: Instance):Destroy()
		end
		if m.Parent then
			m:SetAttribute("Sedation", nil)
		end
	end
	table.clear(sedatePrompts)
	table.clear(sedation)
	table.clear(pinned)
	for _, p in Players:GetPlayers() do
		p:SetAttribute("Sedation", nil)
	end
	local i = info()
	i:SetAttribute("Radio", "")
	i:SetAttribute("AshbyName", "")
end

-- Test helpers (TestHooks only).
function AshbyService.Info(): { [string]: any }
	local list = {}
	for _, r in radios do
		table.insert(list, { state = r.state, pos = r.pos })
	end
	local meters = {}
	for m, v in sedation do
		table.insert(meters, { name = m.Name, sedation = v, stunned = m:GetAttribute("Stunned") == true })
	end
	return {
		radios = list,
		called = called,
		returned = returned,
		returning = if returning then returning.Name else nil,
		order = #order,
		meters = meters,
	}
end

-- What tryReturn would see right now (TestHooks "ashbyPick"; no side effects).
function AshbyService.PickInfo(): { [string]: any }
	local Purchase = ctx.Services.PurchaseService
	local round = info()
	local cands = {}
	for i, p in order do
		cands[i] = {
			name = p.Name,
			caught = p.Parent == Players and ctx.Services.HeroService.Role(p) == "Caught" and not failed[p],
			usedChance = Purchase.UsedSecondChance(p),
			offerOpen = Purchase.OfferOpen(p),
		}
	end
	local idx, waiting = ctx.Rules.ashbyPick(cands)
	return {
		called = called,
		returned = returned,
		returning = if returning then returning.Name else nil,
		inRound = ctx.Services.RoundService.InRound(),
		state = round:GetAttribute("State"),
		left = ((round:GetAttribute("EndsAt") :: number?) or 0) - Workspace:GetServerTimeNow(),
		cands = cands,
		pick = idx,
		waiting = waiting,
		purchaseHolds = Purchase.HoldsRound(),
	}
end

function AshbyService.ForceOnline()
	for _, r in radios do
		if r.state ~= "called" then
			setRadio(r, "online")
		end
	end
	announceOnline(radios)
end

function AshbyService.SetSedation(m: Model, v: number)
	sedation[m] = math.clamp(v, 0, A.sedationMax)
end

function AshbyService.Init(c)
	ctx = c
	A = c.Config.ashby
end

function AshbyService.Start()
	Players.PlayerRemoving:Connect(function(p)
		dartReady[p] = nil
		caughtAt[p] = nil
		failed[p] = nil
		if returning == p then
			returning = nil
		end
	end)
	ctx.Services.RemoteGate.On(ctx.Net.AshbyFire, fire, { rate = 2, burst = 3 })
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.2 then
			return
		end
		local span = acc
		acc = 0
		if ctx.Services.RoundService.InRound() then
			step(span)
		end
	end)
end

return AshbyService
