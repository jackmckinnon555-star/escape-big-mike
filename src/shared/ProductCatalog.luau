--!strict
-- ProductCatalog: Products.json v2 -> the ids for THIS environment. Each item carries ids {staging, production};
-- resolve() copies the catalog and sets item.id = item.ids[env] or 0. Local (and unknown universes) always get 0:
-- Studio simulates the purchase; a live server shows "Coming soon". NO engine calls and NO requires.
local ProductCatalog = {}

export type Ids = { staging: number?, production: number? }
export type Raw = {
	schemaVersion: number,
	passes: { [string]: { [string]: any } },
	products: { [string]: { [string]: any } },
}

local function resolveSet(set: { [string]: { [string]: any } }, env: string): { [string]: { [string]: any } }
	local out: { [string]: { [string]: any } } = {}
	for key, item in set do
		local copy = table.clone(item)
		local ids = item.ids
		local id = if env ~= "local" and type(ids) == "table" then ids[env] else nil
		copy.id = if type(id) == "number" then id else 0
		out[key] = copy
	end
	return out
end

function ProductCatalog.resolve(raw: Raw, env: string): { passes: { [string]: any }, products: { [string]: any } }
	assert(raw.schemaVersion == 2, "Products.json must be schemaVersion 2")
	return { passes = resolveSet(raw.passes, env), products = resolveSet(raw.products, env) }
end

return ProductCatalog
