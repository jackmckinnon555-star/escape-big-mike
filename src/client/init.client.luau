--!strict
-- Client entry: wires the HUD, controls, prompt filtering, sounds and the fear layer.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net"))

local ctx = {
	Config = require(Shared:WaitForChild("Config")),
	Net = Net,
	Rules = require(Shared:WaitForChild("Rules")),
	remotes = ReplicatedStorage:WaitForChild(Net.FOLDER),
	info = ReplicatedStorage:WaitForChild(Net.ROUND_INFO),
	player = Players.LocalPlayer,
}

local Sounds = require(script:WaitForChild("Sounds"))
local Hud = require(script:WaitForChild("Hud"))
local Controls = require(script:WaitForChild("Controls"))
local Prompts = require(script:WaitForChild("Prompts"))
local Fear = require(script:WaitForChild("Fear"))
local TownMap = require(script:WaitForChild("TownMap"))
local ShopUi = require(script:WaitForChild("ShopUi"))
local KillerSwing = require(script:WaitForChild("KillerSwing"))
local AshbyClient = require(script:WaitForChild("AshbyClient"))

Sounds.init(ctx)
Hud.init(ctx)
Controls.init(ctx, Hud)
Prompts.init(ctx)
Fear.init(ctx, Hud, Sounds, Controls)
TownMap.init(ctx)
ShopUi.init(ctx)
KillerSwing.init(ctx)
AshbyClient.init(ctx)

-- sound cues for server events
ctx.remotes:WaitForChild(Net.Notify).OnClientEvent:Connect(function(_text: string, kind: string?)
	if kind == "scream" then
		Sounds.play("scream")
	elseif kind == "police" then
		Sounds.play("siren")
	end
end)
ctx.remotes:WaitForChild(Net.Escaped).OnClientEvent:Connect(function()
	Sounds.play("escape")
end)
-- v4: a sound in the world (a car alarm, a firecracker, the power going down, the tractor): 3D at a part or a point,
-- or town-wide when the server names no place
ctx.remotes:WaitForChild(Net.WorldSound).OnClientEvent:Connect(function(key: unknown, where: unknown)
	if typeof(key) ~= "string" then
		return
	end
	if typeof(where) == "Vector3" or (typeof(where) == "Instance" and where:IsA("BasePart")) then
		Sounds.at(key, where :: any)
	else
		Sounds.play(key)
	end
end)
