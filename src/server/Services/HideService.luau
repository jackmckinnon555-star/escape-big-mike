--!strict
-- HideService: wardrobes. A hero who hides is anchored inside, made invisible, and their camera peeks out
-- through the slats (client). The AI Big Mike ignores hidden heroes unless he saw them get in or decides to
-- check while searching; a player Big Mike uses the wardrobe's "Search" prompt and drags out whoever is inside.
local Players = game:GetService("Players")

local Nav = require(script.Parent.Parent:WaitForChild("Lib"):WaitForChild("Nav"))

local HideService = {}
local ctx: any
local closets: { any } = {}
local occupant: { [any]: Player } = {}
local closetOf: { [Player]: any } = {}
local cooldown: { [Player]: number } = {}
local saved: { [Player]: { { inst: Instance, value: number } } } = {}

local function setInvisible(player: Player)
	local char = player.Character
	if not char then
		return
	end
	local list = {}
	for _, d in char:GetDescendants() do
		if d:IsA("BasePart") or d:IsA("Decal") then
			table.insert(list, { inst = d :: Instance, value = (d :: any).Transparency });
			(d :: any).Transparency = 1
		end
	end
	saved[player] = list
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
end

local function restore(player: Player)
	local list = saved[player]
	saved[player] = nil
	if list then
		for _, e in list do
			if e.inst.Parent then
				(e.inst :: any).Transparency = e.value
			end
		end
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	end
end

-- On the wardrobe's door side, with nothing solid in between (no hiding or searching through a wall). pos is where
-- the movement guard vouches the player is (HeroService.TrustedPosition / Near), never the raw live body.
local function reachable(pos: Vector3, closet: any): boolean
	if closet.exit:PointToObjectSpace(pos).Z > 2.6 then
		return false -- behind or beside it: the door face is at exit-local z = +2.6
	end
	local ignore = table.clone(ctx.Services.MapService.Furniture())
	table.insert(ignore, closet.model)
	return Nav.reachable(pos, closet.front, ignore)
end

local function hide(player: Player, closet: any)
	local Heroes = ctx.Services.HeroService
	if not table.find(closets, closet) then
		return
	end
	if Heroes.Role(player) ~= "Hero" or closetOf[player] or occupant[closet] then
		return
	end
	if (cooldown[player] or 0) > os.clock() then
		return
	end
	if player:GetAttribute("Carrying") == true then
		Heroes.Refuse(player, "A gas can won't fit in a wardrobe.") -- v4 (TractorService)
		return
	end
	local root = Heroes.Root(player)
	local pos = Heroes.ReachNear(player, closet.exit.Position, 14) -- yields briefly for a moving hero
	if not root or not pos or not reachable(pos, closet) then
		if root then
			Heroes.Refuse(player, "Get right up to the wardrobe door.")
		end
		return
	end
	-- re-check after the wait: someone else may have taken it, or this hero hid or left the town meanwhile
	if Heroes.Role(player) ~= "Hero" or closetOf[player] or occupant[closet] then
		return
	end
	occupant[closet] = player
	closetOf[player] = closet
	closet.prompt:SetAttribute("Active", false)
	Heroes.SetFlashlight(player, false)
	root.Anchored = true
	Heroes.Teleport(player, closet.inside)
	setInvisible(player)
	player:SetAttribute("HidePeek", closet.peek)
	player:SetAttribute("Hidden", true)
	ctx.Services.KillerService.OnHidden(player, closet)
end

HideService.Hide = hide

-- Take a player out of their wardrobe. toExit = step out in front of it (false when they're being removed).
function HideService.Release(player: Player, toExit: boolean)
	local closet = closetOf[player]
	if not closet then
		return
	end
	closetOf[player] = nil
	occupant[closet] = nil
	closet.prompt:SetAttribute("Active", true)
	player:SetAttribute("Hidden", false)
	restore(player)
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.Anchored = false
		if toExit then
			ctx.Services.HeroService.Teleport(player, closet.exit)
		end
	end
	cooldown[player] = os.clock() + ctx.Config.hero.hideCooldown
end

-- Big Mike drags someone out: they step out in front of the wardrobe.
function HideService.ForceOut(player: Player)
	HideService.Release(player, true)
end

-- A player Big Mike searches a wardrobe: whoever is inside is caught.
local function search(player: Player, closet: any)
	local KP = ctx.Services.KillerPlayerService
	if not KP.IsKiller(player) or not KP.CanAct() then
		return
	end
	local char = player.Character
	-- where the movement guard vouches he is: his live body (not its last sample, up to ~2 studs behind a giant
	-- walking up), but never one that blinked ahead of what he could have walked
	local pos = ctx.Services.HeroService.TrustedPosition(player)
	if not char or not pos then
		return
	end
	-- measured flat: the giant's root rides ~6 studs above the floor the wardrobe front is marked on
	local d = pos - closet.front
	if Vector3.new(d.X, 0, d.Z).Magnitude > ctx.Config.killer.searchReach or math.abs(d.Y) > 12 then
		return
	end
	if not reachable(pos, closet) then
		return -- through a wall: Big Mike has to come round to the wardrobe's door
	end
	local hider = occupant[closet]
	if hider then
		HideService.ForceOut(hider)
		ctx.Services.HeroService.Catch(hider, char)
	else
		ctx.Services.RemoteGate.Notify(player, "Empty.", "info")
	end
end

function HideService.ClosetOf(player: Player): any?
	return closetOf[player]
end

function HideService.IsHidden(player: Player): boolean
	return closetOf[player] ~= nil
end

-- Occupied wardrobes within radius of pos: { { player, closet } }.
function HideService.OccupiedNear(pos: Vector3, radius: number): { { player: Player, closet: any } }
	local out = {}
	for closet, player in occupant do
		if (closet.front - pos).Magnitude <= radius then
			table.insert(out, { player = player, closet = closet })
		end
	end
	return out
end

function HideService.ReleaseAll()
	for player in closetOf do
		HideService.Release(player, false)
	end
	table.clear(cooldown)
end

function HideService.Closets(): { any }
	return closets
end

function HideService.Init(c)
	ctx = c
	closets = ctx.Services.MapService.Layout().closets -- MapService initialises first
end

function HideService.Start()
	for _, closet in closets do
		closet.prompt.Triggered:Connect(function(player: Player)
			hide(player, closet)
		end)
		closet.searchPrompt.Triggered:Connect(function(player: Player)
			search(player, closet)
		end)
	end
	ctx.Services.RemoteGate.On(ctx.Net.LeaveHiding, function(player: Player)
		HideService.Release(player, true)
	end, { rate = 2, burst = 3 })
	Players.PlayerRemoving:Connect(function(player)
		HideService.Release(player, false)
		cooldown[player] = nil
	end)
end

return HideService
