--!strict
-- Env: which environment this server/client runs in, from game.GameId (the universe id) vs the universe ids in
-- Config/Universes.json (mirrors game.json environments.*.universeId). GameId 0 = an unpublished local place.
-- Pure resolve() for tests; current() is the engine wrapper. An unknown universe is treated as "local"
-- (so purchases stay simulated/"Coming soon" and never use another universe's ids).
local Env = {}

export type Name = "local" | "staging" | "production"
export type Universes = { staging: number, production: number }

function Env.resolve(gameId: number, universes: Universes): Name
	if gameId ~= 0 then
		if universes.production ~= 0 and gameId == universes.production then
			return "production"
		end
		if universes.staging ~= 0 and gameId == universes.staging then
			return "staging"
		end
	end
	return "local"
end

function Env.current(universes: Universes): Name
	return Env.resolve(game.GameId, universes)
end

return Env
