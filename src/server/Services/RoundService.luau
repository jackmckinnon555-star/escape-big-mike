--!strict
-- RoundService: the night loop.
--   Waiting (not enough players) -> Intermission -> HeadStart (Big Mike frozen) -> Hunt -> Results -> ...
-- Each round one player who opted in ("WantKiller") becomes Big Mike, picked by a weight that grows with every
-- round they've played as a hero (Rules.killerWeight) - nobody can buy the role. With one player, or nobody
-- willing, an AI Big Mike hunts instead. The round state lives in attributes on ReplicatedStorage.RoundInfo.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local RoundService = {}
local ctx: any
local R: any -- Config.round
local info: Folder
local endsAt = 0
local skip = false
local inRound = false
local sedatedBy: string? = nil -- the Dr. Ashby who sedated Big Mike tonight (display name): the heroes win
local sinceKiller: { [Player]: number } = {}
local rng = Random.new()

function RoundService.Info(): Folder
	return info
end

function RoundService.InRound(): boolean
	return inRound
end

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function timeLeft(): number
	return endsAt - now()
end

local function set(state: string, seconds: number, message: string)
	endsAt = now() + seconds
	info:SetAttribute("State", state)
	info:SetAttribute("EndsAt", endsAt)
	info:SetAttribute("Message", message)
end

local function aliveCount(): number
	local n = #ctx.Services.HeroService.ActiveHeroes()
	info:SetAttribute("Alive", n)
	return n
end

-- Wait out the current phase. stopWhen() ends it early (checked 5x a second).
local function waitPhase(stopWhen: (() -> boolean)?)
	while timeLeft() > 0 and not skip do
		if stopWhen and stopWhen() then
			break
		end
		task.wait(0.2)
	end
	skip = false
end

local function eligible(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if ctx.Services.DataService.Get(p) and ctx.Services.HeroService.Root(p) then
			table.insert(list, p)
		end
	end
	return list
end

-- One willing player becomes Big Mike (nil = the AI plays him).
local function pickKiller(players: { Player }): Player?
	local forced = info:GetAttribute("ForceKiller") -- Studio tests only (TestHooks); works even solo
	if typeof(forced) == "number" then
		for _, p in players do
			if p.UserId == forced then
				return p
			end
		end
	end
	if #players < 2 then
		return nil
	end
	local weights = {}
	for i, p in players do
		weights[i] = if p:GetAttribute("WantKiller") == false then 0 else ctx.Rules.killerWeight(sinceKiller[p] or 0)
	end
	local idx = ctx.Rules.pickWeighted(weights, rng:NextNumber())
	return if idx then players[idx] else nil
end

local function playRound(players: { Player })
	local Svc = ctx.Services
	local layout = Svc.MapService.Layout()
	info:SetAttribute("RoundId", ((info:GetAttribute("RoundId") :: number?) or 0) + 1)
	local killer = pickKiller(players)
	local heroes = {}
	for _, p in players do
		if p ~= killer then
			table.insert(heroes, p)
		end
	end
	inRound = true
	sedatedBy = nil
	Svc.HeroService.ResetRoundCandy()
	Svc.ObjectiveService.SetupRound()
	Svc.AshbyService.SetupRound()
	Svc.PowerService.SetupRound()
	Svc.ItemService.SetupRound(#heroes)
	Svc.DistractionService.SetupRound() -- after the items: its firecrackers take free item spots
	Svc.TractorService.SetupRound() -- after the items: its gas cans sit at their own spots
	-- the town scales with the heroes who must save it (Rules.residentsFor); its townsfolk build in parallel
	Svc.ResidentService.SetupRound(#heroes)
	-- Big Mike first, while the heroes are still in the lobby: building him yields (respawn / rig), and nothing may
	-- yield between the heroes arriving in town and the head-start clock starting.
	local bigMike = false
	if killer and killer.Parent == Players then
		sinceKiller[killer] = 0
		info:SetAttribute("KillerName", killer.DisplayName)
		bigMike = Svc.KillerPlayerService.Become(killer, layout.killerSpawns[1])
	end
	if bigMike and killer then
		Svc.RemoteGate.NotifyAll(`{killer.DisplayName} is Big Mike tonight.`, "bad")
	elseif #Svc.KillerService.Models() == 0 then
		-- no player Big Mike (none picked, or the pick left during setup): the AI hunts
		info:SetAttribute("KillerName", "")
		local A = ctx.Config.ai
		Svc.KillerService.SpawnForRound(ctx.Rules.killersFor(math.max(1, #heroes), A.survivorsPerKiller, A.maxKillers))
	end
	for i, p in heroes do
		if p.Parent == Players then
			Svc.HeroService.SendToMap(p, layout.heroSpawns[(i - 1) % #layout.heroSpawns + 1])
			local data = Svc.DataService.Get(p)
			if data then
				data.rounds += 1
			end
			sinceKiller[p] = (sinceKiller[p] or 0) + 1
		end
	end
	aliveCount()

	set("HeadStart", R.headStartSeconds, "Big Mike is waking up...")
	waitPhase(function()
		return aliveCount() == 0 and #heroes > 0 -- a hero-less round (solo Big Mike test) runs on the clock
	end)
	Svc.KillerPlayerService.Activate()
	Svc.KillerService.Activate()
	set("Hunt", R.roundSeconds, "Warn the townsfolk. Call the police. Survive.")
	Svc.AshbyService.OnHunt()
	Svc.PowerService.OnHunt()
	Svc.DistractionService.OnHunt()
	Svc.TractorService.OnHunt()
	waitPhase(function()
		-- polled first and every tick: while a caught LAST hero is deciding on Second Chance (bounded by the offer
		-- window / prompt hold in PurchaseService), or is on their way back as Dr. Ashby (AshbyService), the night
		-- stays open, so the revive or the return can still happen
		local held = Svc.PurchaseService.HoldsRound()
		held = Svc.AshbyService.HoldsRound() or held
		return not held and aliveCount() == 0 and #heroes > 0 -- a hero-less round (solo Big Mike test) runs on the clock
	end)

	-- dawn: any hero still in town didn't make it
	for _, p in Svc.HeroService.ActiveHeroes() do
		Svc.HeroService.Catch(p, nil)
	end
	inRound = false
	local tally = { heroesEscaped = 0, heroesCaught = 0, rescued = 0, residentsCaught = 0 }
	tally.rescued = (info:GetAttribute("Rescued") :: number?) or 0
	tally.residentsCaught = (info:GetAttribute("Lost") :: number?) or 0
	local rows = {}
	for _, p in heroes do
		if p.Parent == Players then
			local outcome = Svc.HeroService.Role(p)
			if outcome == "Escaped" then
				tally.heroesEscaped += 1
			else
				tally.heroesCaught += 1
			end
			table.insert(
				rows,
				{ name = p.DisplayName, role = "Hero", outcome = outcome, candy = p:GetAttribute("RoundCandy") or 0 }
			)
		end
	end
	-- townsfolk still in town at dawn count as lost; the win is paid BEFORE Big Mike's row reads his night's candy
	tally.residentsCaught += #Svc.ResidentService.Hunted()
	-- Big Mike sedated: the heroes win the night outright (everyone left in town was saved: AshbyService)
	local winner = if sedatedBy then "Heroes" else ctx.Rules.winner(tally)
	local killerPlayer = Svc.KillerPlayerService.Player()
	if winner == "BigMike" and killerPlayer then
		Svc.HeroService.AddCandy(killerPlayer, ctx.Config.rewards.win)
		Svc.HeroService.RefreshStats(killerPlayer)
	end
	if killerPlayer then
		table.insert(rows, 1, {
			name = killerPlayer.DisplayName,
			role = "Big Mike",
			outcome = `{Svc.KillerPlayerService.Catches()} caught`,
			candy = killerPlayer:GetAttribute("RoundCandy") or 0,
		})
	end
	Svc.KillerService.Clear()
	Svc.KillerPlayerService.Release()
	Svc.RemoteGate.FireAll(ctx.Net.RoundResults, {
		winner = winner,
		killerName = info:GetAttribute("KillerName"),
		rescued = tally.rescued,
		lost = tally.residentsCaught,
		escaped = tally.heroesEscaped,
		caught = tally.heroesCaught,
		rows = rows,
		sedatedBy = sedatedBy,
	})
	set(
		"Results",
		R.resultsSeconds,
		if sedatedBy
			then "BIG MIKE SEDATED!"
			elseif winner == "Heroes" then "THE HEROES SAVED MAPLE LANE"
			else "BIG MIKE WINS THE NIGHT"
	)
	waitPhase()
	Svc.AshbyService.Cleanup()
	Svc.PowerService.Cleanup()
	Svc.DistractionService.Cleanup()
	Svc.TractorService.Cleanup()
	Svc.ResidentService.Clear()
	Svc.ItemService.Cleanup()
	Svc.ObjectiveService.Cleanup()
	Svc.HideService.ReleaseAll()
	Svc.HeroService.ResetAll()
end

local function cleanupAfterFailure()
	inRound = false
	local Svc = ctx.Services
	for _, step in
		{
			function()
				Svc.KillerService.Clear()
			end,
			function()
				Svc.KillerPlayerService.Release()
			end,
			function()
				Svc.AshbyService.Cleanup()
			end,
			function()
				Svc.PowerService.Cleanup()
			end,
			function()
				Svc.DistractionService.Cleanup()
			end,
			function()
				Svc.TractorService.Cleanup()
			end,
			function()
				Svc.ResidentService.Clear()
			end,
			function()
				Svc.ItemService.Cleanup()
			end,
			function()
				Svc.ObjectiveService.Cleanup()
			end,
			function()
				Svc.HideService.ReleaseAll()
			end,
			function()
				Svc.HeroService.ResetAll()
			end,
		}
	do
		pcall(step)
	end
end

local function loop()
	while true do
		local players = eligible()
		if #players < R.minPlayers then
			set("Waiting", 0, "Waiting for players...")
			task.wait(1)
			continue
		end
		set("Intermission", R.intermissionSeconds, "The next night begins soon")
		waitPhase(function()
			return #eligible() < R.minPlayers
		end)
		players = eligible()
		if #players >= R.minPlayers then
			local ok, err = (pcall :: any)(playRound, players)
			if not ok then
				warn(`[RoundService] round failed: {err}`)
				cleanupAfterFailure()
				task.wait(3)
			end
		end
	end
end

function RoundService.OnHeroResolved()
	aliveCount()
end

function RoundService.OnPoliceArrived()
	if info:GetAttribute("State") ~= "Hunt" then
		return
	end
	endsAt = now() + ctx.Rules.policeSeconds(timeLeft(), R.policeMinSeconds, R.policeEndSeconds)
	info:SetAttribute("EndsAt", endsAt)
	info:SetAttribute("Message", "THE POLICE ARE HERE! Escape through the north gate!")
end

-- Dr. Ashby sedated Big Mike (AshbyService): the night ends now, on a heroes' win. Call it before saving the
-- townsfolk and sending the heroes out, so the end of the Hunt already knows why it ended.
function RoundService.Sedated(byName: string): boolean
	if not inRound or info:GetAttribute("State") ~= "Hunt" or sedatedBy then
		return false
	end
	sedatedBy = byName
	info:SetAttribute("Message", "BIG MIKE SEDATED!")
	skip = true
	return true
end

-- Test helpers (TestHooks only).
function RoundService.Skip()
	skip = true
end

function RoundService.SetTimeLeft(seconds: number)
	endsAt = now() + seconds
	info:SetAttribute("EndsAt", endsAt)
end

function RoundService.Init(c)
	ctx = c
	R = c.Config.round
	info = Instance.new("Folder")
	info.Name = c.Net.ROUND_INFO
	local defaults: { [string]: any } = {
		State = "Waiting",
		EndsAt = 0,
		Message = "",
		Alarm = 0,
		PoliceAt = 0,
		PoliceHere = false,
		Rescued = 0,
		Lost = 0,
		ResidentsTotal = 0,
		Alive = 0,
		KillerName = "",
		RoundId = 0,
		Radio = "",
		AshbyName = "",
		PowerOut = false, -- v4 (PowerService)
		PowerFixed = 0,
		PowerBoxes = 0,
		TractorFuel = 0, -- v4 (TractorService)
		TractorNeed = 0,
		TractorRunning = false,
		TractorGone = false,
	}
	for k, v in defaults do
		info:SetAttribute(k, v)
	end
	info.Parent = ReplicatedStorage
end

function RoundService.Start()
	Players.PlayerRemoving:Connect(function(p)
		sinceKiller[p] = nil
	end)
	task.spawn(loop)
end

return RoundService
