--!strict
-- PurchaseService: Robux game passes (ownership cache, published as Owns<Key> player attributes) and developer
-- products (idempotent receipts). Same pattern as plus-one-floor:
--   * ProcessReceipt grants once per receipt id and returns PurchaseGranted only after that id is in the SAVED
--     profile (ProfileStore LastSavedData), so a crash can never lose a paid grant or grant it twice.
--   * Items with id 0 don't exist yet: live servers say "Coming soon"; Studio simulates the purchase through the
--     same grant path with a fake receipt, so every flow can be play-tested before the items exist on staging.
-- Products: Candy packs, and Second Chance - Big Mike just caught you, jump back into town wounded (once a night,
-- never in the last minute, never once the police are here). Passes: Vip, DoubleCandy, MaskPack (Candy multipliers
-- and cosmetics, applied by ShopService). Nothing sells the Big Mike role or a better chance at it, and nothing is
-- random: PolicyGate.CanSellPaidRandom stays the single switch any future paid random item must pass (Init refuses
-- a product marked random).
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Catalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Catalog"))

local PurchaseService = {}
local ctx: any
local S: any -- Config.shop
local IS_STUDIO = RunService:IsStudio()
local RECEIPT_CACHE_SIZE = 100

local owned: { [Player]: { [string]: boolean } } = {}
local passesReady: { [Player]: boolean } = {}
local passKeyById: { [number]: string } = {}
local productKeyById: { [number]: string } = {}
local granting: { [string]: boolean } = {} -- receipt ids whose grant is running (Second Chance yields to respawn)

-- Second Chance, per player. Server memory only: a rejoin is a new session, and a new session is never offered one.
type Offer = { roundId: number, expires: number, holdUntil: number }
local offers: { [Player]: Offer } = {}
local usedRound: { [Player]: number } = {} -- RoundInfo.RoundId of the night this player used their Second Chance
local holdPolledAt = -math.huge -- the last time RoundService asked HoldsRound (it then keeps the night open for us)

function PurchaseService.Owns(player: Player, passKey: string): boolean
	local o = owned[player]
	return o ~= nil and o[passKey] == true
end

-- Every pass this player owns, { [passKey] = true } (Catalog.isOwned takes this).
function PurchaseService.OwnedPasses(player: Player): { [string]: boolean }
	return owned[player] or {}
end

-- Yields (max 10 s) until pass ownership has been checked for this player.
function PurchaseService.WaitForPasses(player: Player)
	local t0 = os.clock()
	while not passesReady[player] and player.Parent == Players and os.clock() - t0 < 10 do
		task.wait(0.1)
	end
end

local function notify(player: Player, text: string, kind: string)
	ctx.Services.RemoteGate.Notify(player, text, kind)
end

-- A prompt request the server turned down (no Roblox prompt will open). Shown like "info" by the HUD; ShopUi
-- reads the kind to hand the gamepad focus straight back instead of waiting out its prompt window.
local function refuse(player: Player, text: string)
	notify(player, text, Catalog.REFUSED)
end

-- Side effects after a grant changed the profile (leaderstats, shop attributes, cosmetics). Never let them fail
-- the grant: a receipt whose Candy is already in the profile must still be recorded, or a retry would pay twice.
local function safely(label: string, fn: (Player) -> ...any, player: Player)
	local ok, err = pcall(fn, player)
	if not ok then
		warn(`[PurchaseService] {label} failed: {err}`)
	end
end

local function setOwned(player: Player, passKey: string)
	local o = owned[player]
	if not o then
		o = {}
		owned[player] = o
	end
	o[passKey] = true
	player:SetAttribute("Owns" .. passKey, true)
	ctx.Services.ShopService.Refresh(player) -- pass items unlock, the Candy multiplier and the VIP tag change
end

local function loadPasses(player: Player)
	owned[player] = owned[player] or {}
	for key, pass in ctx.Products.passes do
		if pass.id ~= 0 then
			-- a VIP whose check fails would lose their bonus for the whole session: retry a blip
			for attempt = 1, 3 do
				local ok, has =
					pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.id)
				if ok then
					if has and player.Parent == Players then
						setOwned(player, key)
					end
					break
				end
				warn(`[PurchaseService] pass check failed for {key} (try {attempt}): {has}`)
				if attempt < 3 then
					task.wait(attempt)
				end
			end
		end
		if player.Parent ~= Players then
			owned[player] = nil -- left while we checked: PlayerRemoving already ran, so don't keep them alive
			return
		end
		if player:GetAttribute("Owns" .. key) == nil then
			player:SetAttribute("Owns" .. key, false)
		end
	end
	passesReady[player] = true
end

-- Second Chance ---------------------------------------------------------------------------------------------------

local function roundInfo(): Instance
	return ctx.Services.RoundService.Info()
end

local function currentRoundId(): number
	return (roundInfo():GetAttribute("RoundId") :: number?) or 0
end

local function chanceState(player: Player): Catalog.ChanceState
	local info = roundInfo()
	return {
		role = (player:GetAttribute("Role") :: string?) or "Lobby",
		roundState = (info:GetAttribute("State") :: string?) or "Waiting",
		timeLeft = ((info:GetAttribute("EndsAt") :: number?) or 0) - Workspace:GetServerTimeNow(),
		policeHere = info:GetAttribute("PoliceHere") == true,
		roundId = (info:GetAttribute("RoundId") :: number?) or 0,
		usedRoundId = usedRound[player],
	}
end

-- A product a live server can't sell yet (id 0) is never offered there: the popup would only say "Coming soon".
local function sellable(key: string): boolean
	local item = ctx.Products.products[key]
	return item ~= nil and (item.id ~= 0 or IS_STUDIO)
end

-- RoundService ends the night the moment no hero is left in town. Contract: while this returns true it keeps the
-- night running instead, so a caught LAST hero can still take the offer (and finish the Robux prompt). Bounded:
-- the offer window, or Config.shop.secondChancePromptHold once the prompt is open. Calling it every tick is also how
-- we know the round honours the hold (see OfferSecondChance).
function PurchaseService.HoldsRound(): boolean
	local now = os.clock()
	holdPolledAt = now
	for p, offer in offers do
		if now < offer.holdUntil and p.Parent == Players and p:GetAttribute("Role") == "Caught" then
			return true
		end
	end
	return false
end

-- Did this player take a Second Chance this night? (AshbyService: such a hero never returns as Dr. Ashby.)
function PurchaseService.UsedSecondChance(player: Player): boolean
	return usedRound[player] ~= nil and usedRound[player] == currentRoundId()
end

-- Is this caught player deciding on a Second Chance right now (the offer, or its Robux prompt, still open)?
function PurchaseService.OfferOpen(player: Player): boolean
	local offer = offers[player]
	return offer ~= nil and offer.roundId == currentRoundId() and os.clock() < offer.holdUntil
end

-- "No thanks" on the popup: drop the offer (and its round hold) right away.
function PurchaseService.DeclineSecondChance(player: Player)
	offers[player] = nil
end

-- Called by HeroService.Catch when Big Mike (not the dawn) catches a hero: offer Second Chance if allowed.
function PurchaseService.OfferSecondChance(player: Player)
	if not sellable("SecondChance") then
		return
	end
	local st = chanceState(player)
	if Catalog.secondChanceBlock(st, S) then
		return
	end
	-- The last hero caught ends the night at once unless RoundService waits on HoldsRound: never offer a revive
	-- that can't happen (the night would be over before they could tap).
	if #ctx.Services.HeroService.ActiveHeroes() == 0 and os.clock() - holdPolledAt > 1 then
		return
	end
	local window = S.secondChanceOfferSeconds + S.secondChanceGraceSeconds
	offers[player] = { roundId = st.roundId, expires = os.clock() + window, holdUntil = os.clock() + window }
	ctx.Services.RemoteGate.Fire(player, ctx.Net.ReviveOffer, S.secondChanceOfferSeconds)
end

-- Product grants. Each runs exactly once per receipt and returns the thank-you toast.
local GRANTS: { [string]: (Player, any, any) -> string } = {}

local function refreshCandy(player: Player)
	safely("RefreshStats", ctx.Services.HeroService.RefreshStats, player)
	safely("ShopService.Refresh", ctx.Services.ShopService.Refresh, player)
end

local function grantCandy(player: Player, data: any, item: any): string
	data.candy += item.candy -- bought Candy is exactly what the card says: no multipliers
	refreshCandy(player)
	return `Thanks! +{item.candy} Candy`
end

-- How long after an offer's hold a purchase still counts as "bought from the offer" (Roblox's receipt can lag).
local OFFER_RECEIPT_SLACK = 15

GRANTS.SecondChance = function(player: Player, data: any, _item: any): string
	local st = chanceState(player)
	local offer = offers[player]
	offers[player] = nil
	-- Bought from our offer: honour it even if the police came or dawn got close while Roblox's prompt was up.
	-- Bought any other way (a LocalScript can open Roblox's prompt itself), the night's rules apply right now.
	local offered = offer ~= nil and offer.roundId == st.roundId and os.clock() <= offer.holdUntil + OFFER_RECEIPT_SLACK
	local why = Catalog.secondChanceGrantBlock(st, offered, S)
	if why == nil then
		local before = usedRound[player]
		usedRound[player] = st.roundId -- first, so a second receipt arriving while this one respawns them refunds
		if ctx.Services.HeroService.Revive(player) then
			return "SECOND CHANCE! You're back in town - wounded, so stay out of sight."
		end
		usedRound[player] = before
		why = if ctx.Services.RoundService.InRound()
			then "You were already back in town"
			else "The night ended before your Second Chance"
	end
	-- Paid, but no revive can happen: never lose the purchase.
	data.candy += S.secondChanceRefundCandy
	refreshCandy(player)
	return `{why} - here's {S.secondChanceRefundCandy} Candy instead.`
end

local function receiptSaved(profile: any, purchaseId: string): boolean
	local saved = profile.LastSavedData
	return saved ~= nil and saved.receipts ~= nil and saved.receipts[purchaseId] ~= nil
end

local function processReceipt(info: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local profile = ctx.Services.DataService.GetProfile(player)
	if not profile or not profile:IsActive() then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local key = productKeyById[info.ProductId]
	local item = key and ctx.Products.products[key]
	if not key or not item then
		warn(`[PurchaseService] unknown product id {info.ProductId}`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(info.PurchaseId)
	if granting[purchaseId] then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- the same receipt is being granted right now
	end
	local data = profile.Data
	if data.receipts[purchaseId] == nil then
		granting[purchaseId] = true
		local ok, result = pcall(GRANTS[key], player, data, item)
		granting[purchaseId] = nil
		if not ok then
			warn(`[PurchaseService] grant {key} failed: {result}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		data.receipts[purchaseId] = os.time()
		table.insert(data.receiptOrder, purchaseId)
		while #data.receiptOrder > RECEIPT_CACHE_SIZE do
			local old = table.remove(data.receiptOrder, 1)
			if old then
				data.receipts[old] = nil
			end
		end
		if type(info.CurrencySpent) == "number" then
			data.robuxSpent += info.CurrencySpent -- Studio simulations carry none
		end
		notify(player, result, "good")
	end
	-- Wait until the grant is in the saved copy before telling Roblox it is done. If saving is slow, return
	-- NotProcessedYet: Roblox calls again later and the receipt id makes the retry grant nothing twice.
	local deadline = os.clock() + 45
	while profile:IsActive() and os.clock() < deadline do
		if receiptSaved(profile, purchaseId) then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		profile:Save()
		local t0 = os.clock()
		repeat
			task.wait(0.5)
		until receiptSaved(profile, purchaseId) or not profile:IsActive() or os.clock() - t0 > 15
	end
	if receiptSaved(profile, purchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- Server-side checks so the client can only prompt products that make sense right now.
local function canOffer(player: Player, key: string): (boolean, string?)
	if not ctx.Services.DataService.Get(player) then
		return false, "Still loading - try again in a moment"
	end
	if key == "SecondChance" then
		local why = Catalog.secondChanceBlock(chanceState(player), S)
		if why then
			return false, why
		end
		local offer = offers[player]
		if not offer or offer.roundId ~= currentRoundId() or os.clock() > offer.expires then
			return false, "Second Chance is offered right after Big Mike catches you"
		end
	end
	return true
end

-- Studio-only simulated purchase for items without an id. Runs the same grant path with a fake receipt.
local simCounter = 0
local function simulateProduct(player: Player, key: string)
	simCounter += 1
	local fakeId = -simCounter
	productKeyById[fakeId] = key
	task.spawn(function()
		local decision = processReceipt({
			PlayerId = player.UserId,
			ProductId = fakeId,
			PurchaseId = `studio-{os.time()}-{simCounter}`,
		})
		productKeyById[fakeId] = nil
		print(`[PurchaseService] Studio simulated {key}: {decision.Name}`)
	end)
end

function PurchaseService.PromptProduct(player: Player, key: unknown)
	if type(key) ~= "string" then
		return
	end
	local item = ctx.Products.products[key]
	if not item then
		return
	end
	local ok, why = canOffer(player, key)
	if not ok then
		refuse(player, why or "Not available right now")
		return
	end
	if item.id == 0 then
		if IS_STUDIO then
			simulateProduct(player, key)
		else
			refuse(player, "Coming soon!")
		end
		return
	end
	local offer = offers[player]
	if key == "SecondChance" and offer then
		-- the Robux prompt is open: keep a last hero's night running while they decide (bounded)
		offer.holdUntil = math.max(offer.holdUntil, os.clock() + S.secondChancePromptHold)
	end
	MarketplaceService:PromptProductPurchase(player, item.id)
end

function PurchaseService.PromptPass(player: Player, key: unknown)
	if type(key) ~= "string" then
		return
	end
	local pass = ctx.Products.passes[key]
	if not pass then
		return
	end
	if PurchaseService.Owns(player, key) then
		refuse(player, `You already own {pass.name}.`)
		return
	end
	if pass.id == 0 then
		if IS_STUDIO then
			setOwned(player, key)
			notify(player, `[Studio] simulated pass: {pass.name}`, "good")
		else
			refuse(player, "Coming soon!")
		end
		return
	end
	MarketplaceService:PromptGamePassPurchase(player, pass.id)
end

function PurchaseService.Init(c)
	ctx = c
	S = c.Config.shop
	for key, pass in ctx.Products.passes do
		assert(pass.random == nil, `pass {key}: paid random items need the PolicyGate flow (rbx-games/CLAUDE.md)`)
		if pass.id ~= 0 then
			passKeyById[pass.id] = key
		end
	end
	for key, item in ctx.Products.products do
		assert(item.random == nil, `product {key}: paid random items need the PolicyGate flow (rbx-games/CLAUDE.md)`)
		if item.id ~= 0 then
			productKeyById[item.id] = key
		end
		if type(item.candy) == "number" and GRANTS[key] == nil then
			GRANTS[key] = grantCandy
		end
		assert(GRANTS[key], `product {key} has no grant function`)
	end
end

function PurchaseService.Start()
	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		local key = passKeyById[passId]
		if purchased and key then
			setOwned(player, key)
			local data = ctx.Services.DataService.Get(player)
			if data then
				data.robuxSpent += ctx.Products.passes[key].price
			end
			notify(player, `Thanks! {ctx.Products.passes[key].name} unlocked.`, "good")
		end
	end)
	-- A cancelled Second Chance prompt hands the hold back to the offer window (they may still tap again).
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId, productId, purchased)
		local player = Players:GetPlayerByUserId(userId)
		local offer = player and offers[player]
		if offer and not purchased and productKeyById[productId] == "SecondChance" then
			offer.holdUntil = offer.expires
		end
	end)
	for _, p in Players:GetPlayers() do
		task.spawn(loadPasses, p)
	end
	Players.PlayerAdded:Connect(loadPasses)
	Players.PlayerRemoving:Connect(function(p)
		owned[p] = nil
		passesReady[p] = nil
		offers[p] = nil
		usedRound[p] = nil
	end)
	local RG = ctx.Services.RemoteGate
	RG.On(ctx.Net.PromptProduct, PurchaseService.PromptProduct, { rate = 1, burst = 3 })
	RG.On(ctx.Net.PromptPass, PurchaseService.PromptPass, { rate = 1, burst = 3 })
	RG.On(ctx.Net.DeclineSecondChance, PurchaseService.DeclineSecondChance, { rate = 1, burst = 2 })
end

return PurchaseService
