--!strict
-- Catalog: everything the shop sells for Candy (or unlocks with a Robux pass), plus the pure shop rules both sides
-- share (ownership, the Candy multiplier, the Second Chance gate). No requires and no engine calls at load time, so
-- the Lune spec loads it (Lune has no Color3: colours are RGB triplets, turned into Color3 by Catalog.color).
-- Owner: ShopService / PurchaseService / ShopUi (see docs/CONTRACTS-V2.md).
--   slot     where it's equipped: "killerSkin" | "flashlight" | "trail"
--   value    killerSkin: a KillerRig skin id; flashlight/trail: a colour key (Catalog.rgb) the server applies
--   price    Candy (nil = not sold for Candy)
--   pass     a Shared.Config.Products pass key that unlocks it (nil = none)
--   default  owned by everyone
-- Cosmetic only: nothing here changes how strong a hero or Big Mike is, and nothing sells the Big Mike role or a
-- better chance at it. Nothing is random: every item is exactly what the card shows.

export type Item = {
	id: string,
	slot: string,
	value: string,
	name: string,
	price: number?,
	pass: string?,
	default: boolean?,
	blurb: string?,
}

local Catalog = {}

Catalog.slots = { "killerSkin", "flashlight", "trail" }

-- The skins KillerRig builds (agent C). The Lune spec checks every killerSkin value is one of these.
Catalog.killerSkins = { "Pumpkin", "Patchwork", "Scarecrow", "Bone", "Inferno", "Wraith" }

Catalog.items = {
	-- Big Mike's masks (worn only when you play Big Mike; never on a hero)
	{
		id = "skin.Pumpkin",
		slot = "killerSkin",
		value = "Pumpkin",
		name = "Pumpkin",
		default = true,
		blurb = "The classic glowing jack-o'-lantern",
	},
	{
		id = "skin.Patchwork",
		slot = "killerSkin",
		value = "Patchwork",
		name = "Patchwork",
		price = 1500,
		blurb = "A stitched rag mask",
	},
	{
		id = "skin.Scarecrow",
		slot = "killerSkin",
		value = "Scarecrow",
		name = "Harvest Scarecrow",
		price = 3000,
		blurb = "Burlap sack and straw",
	},
	{
		id = "skin.Bone",
		slot = "killerSkin",
		value = "Bone",
		name = "Bone Mask",
		price = 5000,
		blurb = "A grinning skull",
	},
	{
		id = "skin.Inferno",
		slot = "killerSkin",
		value = "Inferno",
		name = "Inferno Pumpkin",
		pass = "Vip",
		blurb = "A pumpkin on fire - VIP only",
	},
	{
		id = "skin.Wraith",
		slot = "killerSkin",
		value = "Wraith",
		name = "Wraith",
		pass = "MaskPack",
		blurb = "A hooded shadow with icy glowing eyes",
	},
	-- flashlight beams (heroes)
	{
		id = "light.Warm",
		slot = "flashlight",
		value = "Warm",
		name = "Warm White",
		default = true,
		blurb = "A trusty old torch",
	},
	{ id = "light.Ice", slot = "flashlight", value = "Ice", name = "Ice Blue", price = 300, blurb = "Cold and clear" },
	{
		id = "light.Toxic",
		slot = "flashlight",
		value = "Toxic",
		name = "Toxic Green",
		price = 300,
		blurb = "Glows like swamp gas",
	},
	{
		id = "light.BloodMoon",
		slot = "flashlight",
		value = "BloodMoon",
		name = "Blood Moon",
		price = 600,
		blurb = "Paint the night red",
	},
	{
		id = "light.Gold",
		slot = "flashlight",
		value = "Gold",
		name = "VIP Gold",
		pass = "Vip",
		blurb = "Pure gold light - VIP only",
	},
	-- trails (heroes)
	{ id = "trail.None", slot = "trail", value = "None", name = "No Trail", default = true, blurb = "Leave no trace" },
	{
		id = "trail.Ember",
		slot = "trail",
		value = "Ember",
		name = "Ember",
		price = 800,
		blurb = "Sparks at your heels",
	},
	{
		id = "trail.Ghost",
		slot = "trail",
		value = "Ghost",
		name = "Ghost Mist",
		price = 1200,
		blurb = "A pale, drifting wisp",
	},
	{
		id = "trail.Candy",
		slot = "trail",
		value = "Candy",
		name = "Candy Stripe",
		price = 1500,
		blurb = "Pink and white, like a candy cane",
	},
	{
		id = "trail.Spectral",
		slot = "trail",
		value = "Spectral",
		name = "Spectral",
		pass = "MaskPack",
		blurb = "Purple ghost-fire - Monster Pack",
	},
} :: { Item }

-- RGB swatches for every value: flashlight/trail colours (applied by the server) and mask swatches (shop cards).
Catalog.rgb = {
	-- masks (shop swatches only)
	Pumpkin = { 255, 140, 26 },
	Patchwork = { 176, 140, 100 },
	Scarecrow = { 205, 170, 90 },
	Bone = { 235, 228, 205 },
	Inferno = { 255, 70, 20 },
	Wraith = { 110, 70, 170 },
	-- flashlights
	Warm = { 255, 244, 222 },
	Ice = { 150, 210, 255 },
	Toxic = { 140, 255, 110 },
	BloodMoon = { 255, 90, 80 },
	Gold = { 255, 210, 90 },
	-- trails
	None = { 90, 84, 80 },
	Ember = { 255, 120, 30 },
	Ghost = { 200, 220, 255 },
	Candy = { 255, 120, 200 },
	Spectral = { 150, 90, 255 },
} :: { [string]: { number } }

-- Engine side only (Lune has no Color3).
function Catalog.color(value: string): Color3
	local c = Catalog.rgb[value] or Catalog.rgb.None
	return Color3.fromRGB(c[1], c[2], c[3])
end

function Catalog.byId(id: string): Item?
	for _, item in Catalog.items do
		if item.id == id then
			return item
		end
	end
	return nil
end

function Catalog.default(slot: string): Item?
	for _, item in Catalog.items do
		if item.slot == slot and item.default then
			return item
		end
	end
	return nil
end

function Catalog.inSlot(slot: string): { Item }
	local list = {}
	for _, item in Catalog.items do
		if item.slot == slot then
			table.insert(list, item)
		end
	end
	return list
end

-- Owned = a default, bought for Candy, or unlocked by an owned pass.
function Catalog.isOwned(item: Item, bought: { [string]: boolean }, passes: { [string]: boolean }): boolean
	if item.default then
		return true
	end
	if bought[item.id] == true then
		return true
	end
	return item.pass ~= nil and passes[item.pass] == true
end

-- What a slot really shows: the saved choice if it is still a valid, owned item of that slot, else the default.
-- (Read-time, never written back: a pass check that failed for a moment must not wipe a VIP's choice.)
function Catalog.effective(
	slot: string,
	equippedId: unknown,
	bought: { [string]: boolean },
	passes: { [string]: boolean }
): Item?
	local item = if type(equippedId) == "string" then Catalog.byId(equippedId) else nil
	if item and item.slot == slot and Catalog.isOwned(item, bought, passes) then
		return item
	end
	return Catalog.default(slot)
end

-- The pass part of the Candy multiplier (the group bonus is applied separately, in HeroService.AddCandy).
function Catalog.multiplier(
	ownsVip: boolean,
	ownsDouble: boolean,
	shop: { vipCandyBonus: number, doubleCandy: number }
): number
	return (if ownsVip then 1 + shop.vipCandyBonus else 1) * (if ownsDouble then shop.doubleCandy else 1)
end

-- OwnedItems attribute: item ids, comma-separated, in catalog order (stable, so the attribute only fires on change).
function Catalog.toCsv(owned: { [string]: boolean }): string
	local ids = {}
	for _, item in Catalog.items do
		if owned[item.id] then
			table.insert(ids, item.id)
		end
	end
	return table.concat(ids, ",")
end

function Catalog.fromCsv(csv: unknown): { [string]: boolean }
	local set = {}
	if type(csv) == "string" then
		for id in string.gmatch(csv, "[^,]+") do
			set[id] = true
		end
	end
	return set
end

-- The Candy pack with the most Candy per Robux (the shop's "BEST VALUE" badge), and each pack's bonus over the
-- smallest pack's rate, as a whole percent.
function Catalog.bestValue(products: { [string]: any }): (string?, { [string]: number })
	local best, bestRate, baseRate = nil :: string?, 0, math.huge
	for key, p in products do
		if type(p.candy) == "number" and type(p.price) == "number" and p.price > 0 then
			local rate = p.candy / p.price
			if rate > bestRate then
				best, bestRate = key, rate
			end
			baseRate = math.min(baseRate, rate)
		end
	end
	local bonus: { [string]: number } = {}
	for key, p in products do
		if type(p.candy) == "number" and type(p.price) == "number" and p.price > 0 then
			bonus[key] = math.floor((p.candy / p.price / baseRate - 1) * 100 + 0.5)
		end
	end
	return best, bonus
end

export type ChanceState = {
	role: string, -- the player's Role attribute
	roundState: string, -- RoundInfo.State
	timeLeft: number, -- seconds left in the night
	policeHere: boolean,
	roundId: number,
	usedRoundId: number?, -- the night this player last used a Second Chance
}

-- Can a Second Chance be offered/sold right now? Returns nil when yes, else why not (shown to the player).
function Catalog.secondChanceBlock(s: ChanceState, shop: { secondChanceLastSeconds: number }): string?
	if s.role ~= "Caught" then
		return "Second Chance is for heroes Big Mike just caught"
	end
	if s.roundState ~= "Hunt" then
		return "The night is over"
	end
	if s.policeHere then
		return "The police are already here"
	end
	if s.timeLeft <= shop.secondChanceLastSeconds then
		return "Too close to dawn for a Second Chance"
	end
	if s.usedRoundId == s.roundId then
		return "You already used your Second Chance tonight"
	end
	return nil
end

-- A paid Second Chance receipt: may it revive (nil), or is it refunded in Candy (why)? Once a night, always.
-- offered = bought from the offer the server made this night (the rules held when it was made; the police or dawn
-- may have come while Roblox's prompt was up, and the buyer still gets what they paid for). Anything else - e.g.
-- a LocalScript opening Roblox's prompt itself - must pass the full rules right now. HeroService.Revive still
-- checks the hero is caught and the night is running.
function Catalog.secondChanceGrantBlock(
	s: ChanceState,
	offered: boolean,
	shop: { secondChanceLastSeconds: number }
): string?
	if s.usedRoundId == s.roundId then
		return "You already used your Second Chance tonight"
	end
	if offered then
		return nil
	end
	return Catalog.secondChanceBlock(s, shop)
end

-- Notify kind for a prompt request the server turned down (no Roblox prompt opens). The HUD shows it like "info";
-- ShopUi uses it to give the gamepad focus back at once.
Catalog.REFUSED = "refused"

return Catalog
