--!strict
-- Prompts: shows each role-tagged ProximityPrompt only to its role. A prompt with attribute For = "Hero" is for
-- heroes (hide, warn, call, pick up); For = "Killer" is Big Mike's (search wardrobe, wreck a radio); For = "Ashby" is
-- the hero who is Dr. Ashby (Sedate). Attribute Active = false
-- hides it for everyone. Enabled is set locally here and never by the server, so the two never fight.
-- (The server re-checks the role whenever a prompt fires; this is only what each player sees.)
-- Prompts don't need line of sight (a third-person camera is often outside the room), so the server refuses a press
-- made through a wall (Lib/Nav.reachable). The same check runs here, so a prompt only shows when the press would count
-- instead of filling up and doing nothing.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Prompts = {}
local player: Player
local tracked: { [ProximityPrompt]: boolean } = {}
local blocked: { [ProximityPrompt]: boolean } = {}
local furniture: { Instance } = {}

local SWEEP_EVERY = 0.2
local SWEEP_MARGIN = 4 -- studs beyond a prompt's range: checked before a sprinting hero gets into range

local reachParams = RaycastParams.new()
reachParams.FilterType = Enum.RaycastFilterType.Exclude
reachParams.IgnoreWater = true

local function apply(p: ProximityPrompt)
	local forRole = p:GetAttribute("For")
	local role = player:GetAttribute("Role")
	local mine = forRole == nil
		or forRole == role
		-- Dr. Ashby's own prompts (Sedate) are for the hero who is him
		or (forRole == "Ashby" and role == "Hero" and player:GetAttribute("Ashby") == true)
	p.Enabled = mine and p:GetAttribute("Active") ~= false and not player:GetAttribute("Hidden") and not blocked[p]
end

-- The point the server measures a prompt's reach to: a wardrobe's front, else the prompt's own part or attachment
-- (a phone's body, an item's main part, a townsperson's root: each the pivot the server uses).
local function target(p: ProximityPrompt): Vector3?
	local at = p:GetAttribute("ReachAt")
	if typeof(at) == "Vector3" then
		return at
	end
	local parent = p.Parent
	if parent and parent:IsA("Attachment") then
		return parent.WorldPosition
	elseif parent and parent:IsA("BasePart") then
		return parent.Position
	end
	return nil
end

-- Lib/Nav.reachable (plus HideService's door-side rule for wardrobes): a level ray under the window sills from the
-- player to the target, through characters, the round folder, furniture and the prompt's own model.
local function canReach(p: ProximityPrompt, from: Vector3, to: Vector3): boolean
	local exit = p:GetAttribute("ReachExit")
	if typeof(exit) == "CFrame" and exit:PointToObjectSpace(from).Z > 2.6 then
		return false
	end
	local ignore = table.clone(furniture)
	local round = Workspace:FindFirstChild("Round")
	if round then
		table.insert(ignore, round)
	end
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	local model = p:FindFirstAncestorOfClass("Model")
	if model then
		table.insert(ignore, model)
	end
	reachParams.FilterDescendantsInstances = ignore
	local y = math.min(from.Y, to.Y + 1)
	local a = Vector3.new(from.X, y, from.Z)
	local b = Vector3.new(to.X, y, to.Z)
	return Workspace:Raycast(a, b - a, reachParams) == nil
end

local function sweep()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	for p in tracked do
		local isBlocked = false
		local to = target(p)
		if root and to and (to - root.Position).Magnitude <= p.MaxActivationDistance + SWEEP_MARGIN then
			isBlocked = not canReach(p, root.Position, to)
		end
		if (blocked[p] == true) ~= isBlocked then
			if isBlocked then
				blocked[p] = true
			else
				blocked[p] = nil
			end
			apply(p)
		end
	end
end

local function track(inst: Instance)
	if not inst:IsA("ProximityPrompt") or tracked[inst] then
		return
	end
	local p = inst :: ProximityPrompt
	if p:GetAttribute("For") == nil then
		return
	end
	tracked[p] = true
	apply(p)
	p:GetAttributeChangedSignal("Active"):Connect(function()
		apply(p)
	end)
	p.AncestryChanged:Connect(function()
		if not p:IsDescendantOf(game) then
			tracked[p] = nil
			blocked[p] = nil
		end
	end)
end

local function applyAll()
	for p in tracked do
		apply(p)
	end
end

local function addFurniture(d: Instance)
	if (d.Name == "Furniture" or d.Name == "Wardrobe") and d:IsA("Model") then
		table.insert(furniture, d)
	end
end

function Prompts.init(c)
	player = c.player
	for _, d in Workspace:GetDescendants() do
		track(d)
	end
	Workspace.DescendantAdded:Connect(track)
	player:GetAttributeChangedSignal("Role"):Connect(applyAll)
	player:GetAttributeChangedSignal("Hidden"):Connect(applyAll)
	player:GetAttributeChangedSignal("Ashby"):Connect(applyAll)
	task.spawn(function()
		-- every house's Furniture model and wardrobe (MapService.Furniture): a phone or item sits on a table
		local map = Workspace:WaitForChild("Map")
		for _, d in map:GetDescendants() do
			addFurniture(d)
		end
		map.DescendantAdded:Connect(addFurniture)
	end)
	local last = 0
	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now - last >= SWEEP_EVERY then
			last = now
			sweep()
		end
	end)
end

return Prompts
