--!strict
-- PolicyGate: per-player PolicyService flags, fetched once with pcall. On any error the player gets the
-- RESTRICTIVE defaults (no paid random items, no paid trading, no external links), never the permissive ones.
local PolicyService = game:GetService("PolicyService")
local Players = game:GetService("Players")

local PolicyGate = {}

export type Policy = {
	ArePaidRandomItemsRestricted: boolean,
	IsPaidItemTradingAllowed: boolean,
	AllowedExternalLinkReferences: { string },
	ok: boolean,
}

local RESTRICTIVE: Policy = {
	ArePaidRandomItemsRestricted = true,
	IsPaidItemTradingAllowed = false,
	AllowedExternalLinkReferences = {},
	ok = false,
}

local cache: { [Player]: Policy } = {}

local function fetch(player: Player): Policy
	for attempt = 1, 3 do
		local ok, info = pcall(PolicyService.GetPolicyInfoForPlayerAsync, PolicyService, player)
		if ok and type(info) == "table" then
			return {
				ArePaidRandomItemsRestricted = info.ArePaidRandomItemsRestricted ~= false,
				IsPaidItemTradingAllowed = info.IsPaidItemTradingAllowed == true,
				AllowedExternalLinkReferences = info.AllowedExternalLinkReferences or {},
				ok = true,
			}
		end
		task.wait(attempt)
	end
	return RESTRICTIVE
end

function PolicyGate.Get(player: Player): Policy
	local cached = cache[player]
	if cached then
		return cached
	end
	local p = fetch(player)
	if player.Parent == Players then
		cache[player] = p
	end
	return p
end

-- The pilot ships with paid random items OFF; this is the single switch any future random item must pass.
function PolicyGate.CanSellPaidRandom(player: Player): boolean
	return not PolicyGate.Get(player).ArePaidRandomItemsRestricted
end

function PolicyGate.Start()
	Players.PlayerAdded:Connect(function(p)
		PolicyGate.Get(p)
	end)
	Players.PlayerRemoving:Connect(function(p)
		cache[p] = nil
	end)
end

return PolicyGate
