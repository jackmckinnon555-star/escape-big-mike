--!strict
-- MapService: builds the town and the lobby once at server start (World/MapBuilder) and hands every other
-- service the layout: spawns, patrol nodes, fuse spots, candy spots, closets, the gate and the fuse box.
-- Round-scoped objects (fuses, candy, killers) live under Workspace.Round and are rebuilt every round.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local MapBuilder = require(script.Parent.Parent:WaitForChild("World"):WaitForChild("MapBuilder"))
local Nav = require(script.Parent.Parent:WaitForChild("Lib"):WaitForChild("Nav"))

local MapService = {}
local layout: MapBuilder.Layout
local roundFolder: Folder
local lights: { { light: Light, pos: Vector3, range: number } } = {}
local furniture: { Instance } = {}

function MapService.Init(_c)
	-- idempotent: a map baked into the place by an earlier edit-mode preview is replaced, never doubled
	local old = Workspace:FindFirstChild("Map")
	if old then
		old:Destroy()
	end
	local t0 = os.clock()
	layout = MapBuilder.build(Workspace)
	local parts = 0
	for _, d in layout.root:GetDescendants() do
		if d:IsA("BasePart") then
			parts += 1
		end
	end
	print(string.format("[MapService] built Maple Lane: %d parts in %.2f s", parts, os.clock() - t0))

	local existing = Workspace:FindFirstChild("Round")
	if existing then
		existing:Destroy()
	end
	roundFolder = Instance.new("Folder")
	roundFolder.Name = "Round"
	roundFolder.Parent = Workspace
	-- round NPCs and pickups never block anyone's line of sight
	Nav.excludeAlways({ roundFolder })
	Players.RespawnTime = 3

	for _, d in layout.root:GetDescendants() do
		if (d.Name == "Furniture" or d.Name == "Wardrobe") and d:IsA("Model") then
			table.insert(furniture, d)
		end
	end
	Nav.setFurniture(furniture) -- blows (Nav.reach) land over furniture, never through walls

	-- every map light, for "is Big Mike standing in the light?" (townsfolk spot him from further away)
	for _, d in layout.root:GetDescendants() do
		if d:IsA("PointLight") or d:IsA("SpotLight") then
			local part = d.Parent
			if part and part:IsA("BasePart") then
				table.insert(lights, { light = d :: Light, pos = part.Position, range = d.Range * 0.75 })
			end
		end
	end
end

-- Is this point lit by a map light (or a hero's flashlight pointed at it)?
function MapService.IsLit(pos: Vector3): boolean
	for _, l in lights do
		if l.light.Enabled and (l.pos - pos).Magnitude <= l.range then
			return true
		end
	end
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Flashlight") and p:GetAttribute("Role") == "Hero" and p.Character then
			local head = p.Character:FindFirstChild("Head") :: BasePart?
			if head then
				local d = pos - head.Position
				if d.Magnitude < 50 and d.Unit:Dot(head.CFrame.LookVector) > 0.8 then
					return true
				end
			end
		end
	end
	return false
end

-- Every house's Furniture model and wardrobe (Nav.reachable ignores them: a phone or item sits on a table, and a
-- wardrobe is no wall; the house walls behind them still block).
function MapService.Furniture(): { Instance }
	return furniture
end

function MapService.Layout(): MapBuilder.Layout
	return layout
end

function MapService.RoundFolder(): Folder
	return roundFolder
end

-- A fresh, empty sub-folder of Workspace.Round (any previous one with the name is destroyed).
function MapService.NewRoundFolder(name: string): Folder
	local old = roundFolder:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = roundFolder
	return f
end

return MapService
