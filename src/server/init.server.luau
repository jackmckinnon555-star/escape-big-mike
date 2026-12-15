--!strict
-- Bootstrap: loads every service in dependency order, runs Init(ctx) on all, then Start() on all.
-- Services never require each other directly; they use ctx.Services.<Name> after Init.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ServicesFolder = script:WaitForChild("Services")

local ctx = {
	Config = require(Shared.Config),
	Net = require(Shared.Net),
	Rules = require(Shared.Rules),
	Group = require(Shared.Config.Group), -- {groupId, bonusPct, label}: the factory group-join bonus
	-- Robux passes + developer products, with THIS universe's ids (staging / production; local = 0 = simulated)
	Products = require(Shared.ProductCatalog).resolve(
		require(Shared.Config.Products) :: any,
		require(Shared.Env).current(require(Shared.Config.Universes) :: any)
	),
	Catalog = require(Shared.Catalog), -- the Candy shop
	GroupRewards = {} :: any,
	Services = {} :: { [string]: any },
}

-- One-time reward for joining the factory group (templates/group-bonus). The +10% Candy bonus itself is applied
-- in HeroService.AddCandy through GroupBonus.Multiplier.
local GROUP_REWARD_CANDY = 100
ctx.GroupRewards = {
	grant = function(player: Player, data: any): boolean?
		data.candy += GROUP_REWARD_CANDY
		ctx.Services.HeroService.RefreshStats(player)
		return true
	end,
	describe = function(): string
		return `{GROUP_REWARD_CANDY} Candy`
	end,
}

-- Order matters for Init: remotes and data first, the map before anything that reads it.
local ORDER = {
	"RemoteGate",
	"DataService",
	"GroupBonus", -- factory rule: every game ships the group-join bonus
	"PolicyGate",
	"PurchaseService",
	"ShopService",
	"MapService",
	"RoundService",
	"HeroService",
	"HideService",
	"ObjectiveService",
	"ItemService",
	"PowerService", -- the town's electric lights: the blackout, the fuse boxes, Big Mike's Lights Out
	"DistractionService", -- car alarms and firecrackers: the heroes pull Big Mike away
	"TractorService", -- the old tractor: fuel it, start it, break through the west hedge (a second way out)
	"ResidentService",
	"AshbyService", -- Dr. Theo Ashby: the emergency radios, the caught hero who returns as him, his darts
	"AmbientService", -- atmosphere-only townsfolk (trick-or-treaters, porch hosts): never part of the night
	"KillerService",
	"KillerPlayerService",
	"TestHooks", -- Studio only; inert on live servers
}

for _, name in ORDER do
	local module = ServicesFolder:FindFirstChild(name)
	assert(module and module:IsA("ModuleScript"), `missing service {name}`)
	ctx.Services[name] = (require :: any)(module)
end
for _, name in ORDER do
	local svc = ctx.Services[name]
	if svc.Init then
		svc.Init(ctx)
	end
end
for _, name in ORDER do
	local svc = ctx.Services[name]
	if svc.Start then
		task.spawn(svc.Start)
	end
end
print(`[escape-big-mike] server started: {#ORDER} services`)
