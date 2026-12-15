--!strict
-- Lune spec for the shop: Shared.Catalog (items + pure shop rules), Shared.Config.Products (Robux items) and
-- Config.shop. Engine-free. Run from the game folder: lune run tests/lune/catalog.spec.luau
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local Catalog: any = require("../../src/shared/Catalog")
local Config: any = require("../../src/shared/Config")
local Products: any = serde.decode("json", fs.readFile("src/shared/Config/Products.json"))

local failures, count = 0, 0
local function check(name: string, cond: boolean, detail: string?)
	count += 1
	if not cond then
		failures += 1
		print(`FAIL {name}{if detail then " :: " .. detail else ""}`)
	end
end

local function isWhole(n: any): boolean
	return type(n) == "number" and n == n and n == math.floor(n) and n < math.huge
end

-- Catalog items ------------------------------------------------------------------------------------------------------
local SKINS = { Pumpkin = true, Patchwork = true, Scarecrow = true, Bone = true, Inferno = true, Wraith = true }
local slotSet = {}
for _, slot in Catalog.slots do
	slotSet[slot] = true
end
local ids, defaults, skinValues = {}, {}, {}
for i, item in Catalog.items do
	local tag = `item {i} ({item.id})`
	check(`{tag} has an id`, type(item.id) == "string" and item.id ~= "")
	check(`{tag} id unique`, ids[item.id] == nil)
	ids[item.id] = true
	check(`{tag} slot known`, slotSet[item.slot] == true, tostring(item.slot))
	check(`{tag} has a name`, type(item.name) == "string" and item.name ~= "")
	check(`{tag} has a value`, type(item.value) == "string" and item.value ~= "")
	if item.price ~= nil then
		check(`{tag} price > 0 and whole`, isWhole(item.price) and item.price > 0, tostring(item.price))
	end
	check(`{tag} obtainable`, item.default == true or item.price ~= nil or item.pass ~= nil)
	check(`{tag} default is free`, not (item.default and (item.price ~= nil or item.pass ~= nil)))
	check(`{tag} one way to buy`, not (item.price ~= nil and item.pass ~= nil))
	if item.pass ~= nil then
		check(`{tag} pass exists in Products.json`, Products.passes[item.pass] ~= nil, tostring(item.pass))
	end
	if item.default then
		defaults[item.slot] = (defaults[item.slot] or 0) + 1
	end
	if item.slot == "killerSkin" then
		check(`{tag} skin value is a KillerRig skin`, SKINS[item.value] == true, item.value)
		skinValues[item.value] = true
	else
		check(`{tag} has a colour`, Catalog.rgb[item.value] ~= nil, item.value)
	end
	check(`{tag} has a swatch`, Catalog.rgb[item.value] ~= nil, item.value)
	check(`{tag} byId`, Catalog.byId(item.id) == item)
end
for _, slot in Catalog.slots do
	check(`slot {slot} has exactly one default`, defaults[slot] == 1, tostring(defaults[slot]))
	local d = Catalog.default(slot)
	check(`slot {slot} default lookup`, d ~= nil and d.slot == slot and d.default == true)
	check(`slot {slot} sells something`, #Catalog.inSlot(slot) > 1)
end
for name in SKINS do
	check(`skin {name} is sold`, skinValues[name] == true)
end
check("Catalog.killerSkins matches the contract", #Catalog.killerSkins == 6)
for _, name in Catalog.killerSkins do
	check(`Catalog.killerSkins has {name}`, SKINS[name] == true)
end
check("contract ids kept", Catalog.byId("skin.Pumpkin") ~= nil and Catalog.byId("light.Warm") ~= nil)
check("contract ids kept (trail)", Catalog.byId("trail.None") ~= nil)
check("unknown id", Catalog.byId("nope") == nil)
for value, c in Catalog.rgb do
	local ok = type(c) == "table" and #c == 3
	if ok then
		for _, v in c do
			ok = ok and isWhole(v) and v >= 0 and v <= 255
		end
	end
	check(`rgb {value} is 3 bytes`, ok)
end

-- DataService's saved defaults must be these catalog defaults (a stale id would equip nothing on a first join).
local dataSrc = fs.readFile("src/server/Services/DataService.luau")
for _, slot in Catalog.slots do
	local d = Catalog.default(slot)
	local saved = string.match(dataSrc, slot .. '%s*=%s*"([^"]+)"')
	check(`DataService default {slot} = catalog default`, d ~= nil and saved == d.id, tostring(saved))
end
-- KillerRig builds every skin the shop sells.
local rigSrc = fs.readFile("src/server/World/KillerRig.luau")
for name in SKINS do
	check(`KillerRig.SKINS has {name}`, string.find(rigSrc, "\n\t" .. name .. " = {", 1, true) ~= nil)
end

-- Products.json ------------------------------------------------------------------------------------------------------
check("passes table", type(Products.passes) == "table")
check("products table", type(Products.products) == "table")
for _, key in { "Vip", "DoubleCandy", "MaskPack" } do
	check(`pass {key} exists`, Products.passes[key] ~= nil)
end
for _, key in { "Candy500", "Candy1500", "Candy5000", "SecondChance" } do
	check(`product {key} exists`, Products.products[key] ~= nil)
end
check("Products.json is schemaVersion 2", Products.schemaVersion == 2)
local robuxIds = { staging = {}, production = {} }
for _, group in { "passes", "products" } do
	for key, p in Products[group] do
		local tag = `{group}.{key}`
		check(`{tag} has per-environment ids`, type(p.ids) == "table" and p.id == nil)
		for _, env in { "staging", "production" } do
			local id = if type(p.ids) == "table" then p.ids[env] else nil
			check(`{tag} ids.{env} whole >= 0`, isWhole(id) and id >= 0, tostring(id))
			if isWhole(id) and id > 0 then
				check(`{tag} ids.{env} unique`, robuxIds[env][id] == nil)
				robuxIds[env][id] = true
			end
		end
		check(`{tag} price whole > 0`, isWhole(p.price) and p.price > 0, tostring(p.price))
		check(`{tag} name`, type(p.name) == "string" and p.name ~= "")
		check(`{tag} blurb`, type(p.blurb) == "string" and p.blurb ~= "")
		-- rbx-games rule: no paid random items unless the whole PolicyGate flow exists (it doesn't)
		check(`{tag} is not random`, p.random == nil)
		local text = string.lower((p.name or "") .. " " .. (p.blurb or ""))
		check(
			`{tag} never sells the Big Mike role`,
			not string.find(text, "priority") and not string.find(text, "chance to be")
		)
	end
end
local packs = {}
for key, p in Products.products do
	if key ~= "SecondChance" then
		check(`{key} grants Candy`, isWhole(p.candy) and p.candy > 0, tostring(p.candy))
		table.insert(packs, p)
	end
end
table.sort(packs, function(a, b)
	return a.price < b.price
end)
for i = 2, #packs do
	check(
		`bigger pack is better value ({packs[i].name})`,
		packs[i].candy / packs[i].price > packs[i - 1].candy / packs[i - 1].price
	)
end
local best, bonus = Catalog.bestValue(Products.products)
check("best value is the biggest pack", best == "Candy5000", tostring(best))
check("smallest pack has no bonus", bonus.Candy500 == 0, tostring(bonus.Candy500))
check("biggest pack bonus", bonus.Candy5000 ~= nil and bonus.Candy5000 > 0, tostring(bonus.Candy5000))
check("second chance gives no Candy bonus badge", bonus.SecondChance == nil)

-- Config.shop ----------------------------------------------------------------------------------------------------------
local S = Config.shop
check("vip bonus in (0, 1]", type(S.vipCandyBonus) == "number" and S.vipCandyBonus > 0 and S.vipCandyBonus <= 1)
check("double candy > 1", type(S.doubleCandy) == "number" and S.doubleCandy > 1)
check("offer seconds", type(S.secondChanceOfferSeconds) == "number" and S.secondChanceOfferSeconds >= 3)
check(
	"last seconds leave a real night",
	S.secondChanceLastSeconds > 0 and S.secondChanceLastSeconds < Config.round.roundSeconds
)
check("grace", type(S.secondChanceGraceSeconds) == "number" and S.secondChanceGraceSeconds >= 0)
check("prompt hold bounded", S.secondChancePromptHold > 0 and S.secondChancePromptHold <= 60)
check("refund candy", isWhole(S.secondChanceRefundCandy) and S.secondChanceRefundCandy > 0)
check(
	"vip blurb matches vipCandyBonus",
	string.find(Products.passes.Vip.blurb, `+{math.floor(S.vipCandyBonus * 100 + 0.5)}%`, 1, true) ~= nil
)

-- Pure rules -----------------------------------------------------------------------------------------------------------
-- multiplier
check("x1 with no passes", Catalog.multiplier(false, false, S) == 1)
check("vip", math.abs(Catalog.multiplier(true, false, S) - (1 + S.vipCandyBonus)) < 1e-9)
check("double", Catalog.multiplier(false, true, S) == S.doubleCandy)
check("both", math.abs(Catalog.multiplier(true, true, S) - (1 + S.vipCandyBonus) * S.doubleCandy) < 1e-9)

-- ownership
local noPass = {}
local vipPass = { Vip = true }
local inferno = Catalog.byId("skin.Inferno")
local bone = Catalog.byId("skin.Bone")
local pumpkin = Catalog.byId("skin.Pumpkin")
check("default owned", Catalog.isOwned(pumpkin, {}, noPass))
check("priced not owned", not Catalog.isOwned(bone, {}, noPass))
check("bought owned", Catalog.isOwned(bone, { ["skin.Bone"] = true }, noPass))
check("pass item locked", not Catalog.isOwned(inferno, {}, noPass))
check("pass item unlocked", Catalog.isOwned(inferno, {}, vipPass))
check("pass item not via other pass", not Catalog.isOwned(inferno, {}, { MaskPack = true }))

-- effective equipped (read-time fallback)
check("effective: owned choice", Catalog.effective("killerSkin", "skin.Bone", { ["skin.Bone"] = true }, noPass) == bone)
check("effective: unowned -> default", Catalog.effective("killerSkin", "skin.Bone", {}, noPass) == pumpkin)
check("effective: pass lost -> default", Catalog.effective("killerSkin", "skin.Inferno", {}, noPass) == pumpkin)
check("effective: pass kept", Catalog.effective("killerSkin", "skin.Inferno", {}, vipPass) == inferno)
check("effective: wrong slot -> default", Catalog.effective("killerSkin", "light.Warm", {}, noPass) == pumpkin)
check("effective: junk -> default", Catalog.effective("trail", 42, {}, noPass) == Catalog.default("trail"))
check(
	"effective: unknown id -> default",
	Catalog.effective("trail", "trail.Gone", {}, noPass) == Catalog.default("trail")
)

-- csv round trip
local set = { ["skin.Bone"] = true, ["light.Warm"] = true, ["trail.Ember"] = true }
local csv = Catalog.toCsv(set)
check("csv catalog order", csv == "skin.Bone,light.Warm,trail.Ember", csv)
local back = Catalog.fromCsv(csv)
local n = 0
for id in back do
	n += 1
	check(`csv keeps {id}`, set[id] == true)
end
check("csv size", n == 3)
check("csv empty", next(Catalog.fromCsv("")) == nil)
check("csv junk", next(Catalog.fromCsv(nil)) == nil)
check("csv drops unknown ids on write", Catalog.toCsv({ nope = true }) == "")

-- Second Chance gate
local base =
	{ role = "Caught", roundState = "Hunt", timeLeft = 200, policeHere = false, roundId = 7, usedRoundId = nil }
local function with(over: { [string]: any }): any
	local s = table.clone(base)
	for k, v in over do
		s[k] = v
	end
	return s
end
check("chance: allowed", Catalog.secondChanceBlock(base, S) == nil)
check("chance: hero", Catalog.secondChanceBlock(with({ role = "Hero" }), S) ~= nil)
check("chance: escaped", Catalog.secondChanceBlock(with({ role = "Escaped" }), S) ~= nil)
check("chance: lobby", Catalog.secondChanceBlock(with({ role = "Lobby" }), S) ~= nil)
check("chance: head start", Catalog.secondChanceBlock(with({ roundState = "HeadStart" }), S) ~= nil)
check("chance: results", Catalog.secondChanceBlock(with({ roundState = "Results" }), S) ~= nil)
check("chance: police", Catalog.secondChanceBlock(with({ policeHere = true }), S) ~= nil)
check("chance: last minute", Catalog.secondChanceBlock(with({ timeLeft = S.secondChanceLastSeconds }), S) ~= nil)
check("chance: just before", Catalog.secondChanceBlock(with({ timeLeft = S.secondChanceLastSeconds + 1 }), S) == nil)
check("chance: used tonight", Catalog.secondChanceBlock(with({ usedRoundId = 7 }), S) ~= nil)
check("chance: used last night", Catalog.secondChanceBlock(with({ usedRoundId = 6 }), S) == nil)

-- Second Chance receipts: from our offer, the revive is honoured even if the police / dawn came during the prompt;
-- bought any other way (a client opening Roblox's prompt itself), the rules apply; never twice a night.
local G = Catalog.secondChanceGrantBlock
check("grant: offered", G(base, true, S) == nil)
check("grant: not offered but eligible", G(base, false, S) == nil)
check("grant: offered, police came during the prompt", G(with({ policeHere = true }), true, S) == nil)
check("grant: offered, dawn close", G(with({ timeLeft = 5 }), true, S) == nil)
check("grant: unoffered, police", G(with({ policeHere = true }), false, S) ~= nil)
check("grant: unoffered, last minute", G(with({ timeLeft = S.secondChanceLastSeconds }), false, S) ~= nil)
check("grant: unoffered, not caught", G(with({ role = "Hero" }), false, S) ~= nil)
check("grant: unoffered, lobby (rejoin)", G(with({ role = "Lobby", roundState = "Intermission" }), false, S) ~= nil)
check("grant: offered, used tonight", G(with({ usedRoundId = 7 }), true, S) ~= nil)
check("grant: unoffered, used tonight", G(with({ usedRoundId = 7 }), false, S) ~= nil)
check("grant: used last night", G(with({ usedRoundId = 6 }), true, S) == nil)
check("refused kind is a non-empty string", type(Catalog.REFUSED) == "string" and Catalog.REFUSED ~= "")
for _, k in { "info", "good", "bad", "alarm", "scream", "police", "hit" } do
	check(`refused kind differs from the HUD kind {k}`, Catalog.REFUSED ~= k)
end

if failures > 0 then
	print(`catalog.spec: {failures}/{count} FAILED`)
	process.exit(1)
end
print(`catalog.spec: all {count} checks passed`)
