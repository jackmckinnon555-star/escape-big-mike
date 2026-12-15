--!strict
-- DataService: session-locked player profiles via the vendored ProfileStore (Apache-2.0, pinned commit).
-- Uses ProfileStore.Mock when DataStores are unavailable (Studio without API access, unpublished place),
-- so the game runs anywhere without touching live data.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ProfileStore = require(script.Parent.Parent:WaitForChild("Vendor"):WaitForChild("ProfileStore"))

local DataService = {}

local STORE_NAME = "PlayerData_v1"
local TEMPLATE = {
	version = 1,
	candy = 0,
	escapes = 0,
	caught = 0, -- times caught as a hero
	catches = 0, -- people caught as Big Mike
	rescues = 0,
	calls = 0,
	stuns = 0,
	rounds = 0,
	killerRounds = 0,
	firstJoin = 0,
	group = { rewarded = false, verifiedAt = 0, hintAt = 0, state = "unknown" }, -- GroupBonus
	owned = {} :: { [string]: boolean }, -- Candy-shop item ids bought
	equipped = { killerSkin = "skin.Pumpkin", flashlight = "light.Warm", trail = "trail.None" }, -- item ids
	secondChances = 0,
	robuxSpent = 0,
	receipts = {} :: { [string]: number }, -- PurchaseService: developer-product receipts already granted
	receiptOrder = {} :: { string },
}
DataService.TEMPLATE = TEMPLATE

local store: any
local profiles: { [Player]: any } = {}
local loadedCallbacks: { (Player, any) -> ...any } = {}

-- Studio play-tests use the in-memory Mock unless the place opts in with the ServerScriptService
-- attribute RealDataInStudio = true. Live servers always use real DataStores.
local function useMock(): boolean
	if RunService:IsStudio() then
		return game:GetService("ServerScriptService"):GetAttribute("RealDataInStudio") ~= true
	end
	return false
end

function DataService.Init(_c)
	ProfileStore.SetConstant("AUTO_SAVE_PERIOD", 60)
	local s = ProfileStore.New(STORE_NAME, TEMPLATE)
	store = if useMock() then s.Mock else s
	DataService.IsMock = store ~= s
	if DataService.IsMock then
		warn("[DataService] using ProfileStore.Mock (no DataStore access): progress is not saved")
	end
end

-- Register a callback run once a player's profile is loaded (and for players already loaded).
function DataService.OnLoaded(fn: (Player, any) -> ...any)
	table.insert(loadedCallbacks, fn)
	for player, profile in profiles do
		task.spawn(fn, player, profile.Data)
	end
end

function DataService.Get(player: Player): any?
	local p = profiles[player]
	return p and p.Data
end

-- The ProfileStore profile (PurchaseService needs LastSavedData / Save for idempotent receipts).
function DataService.GetProfile(player: Player): any?
	return profiles[player]
end

local function onPlayerAdded(player: Player)
	local profile = store:StartSessionAsync(`Player_{player.UserId}`, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})
	if profile == nil then
		player:Kick("Your data could not be loaded. Please rejoin in a moment.")
		return
	end
	profile:AddUserId(player.UserId) -- GDPR
	profile:Reconcile()
	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		player:Kick("Your session ended in another server. Please rejoin.")
	end)
	if player.Parent ~= Players then
		profile:EndSession()
		return
	end
	if profile.Data.firstJoin == 0 then
		profile.Data.firstJoin = os.time()
	end
	profiles[player] = profile
	for _, fn in loadedCallbacks do
		task.spawn(fn, player, profile.Data)
	end
end

local function onPlayerRemoving(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	profile:EndSession()
	profiles[player] = nil
end

function DataService.Start()
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
end

return DataService
