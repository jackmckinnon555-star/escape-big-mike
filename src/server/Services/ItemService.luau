--!strict
-- ItemService: what heroes find in the houses.
--   Baseball Bat (2 hits) / Frying Pan (1 hit) - swing at Big Mike to stun him for a few seconds.
--   First Aid Kit - stand still for a moment to heal a wound.
-- Items lie on kitchen tables and bedroom floors (one per house), picked up with a prompt into the Backpack.
-- v4 adds the Fuse (PowerService), the Firecracker (DistractionService) and the Gas Can (TractorService), each
-- spawned by its own service at a free item spot (SpawnExtra) and built by World/Gear.
-- A hero carries one of each kind: one weapon (Bat or Pan), one First Aid Kit, one Fuse, one Firecracker, one Gas
-- Can. Big Mike can't pick anything up.
local Players = game:GetService("Players")

local Props = require(script.Parent.Parent:WaitForChild("World"):WaitForChild("Props"))
local Gear = require(script.Parent.Parent:WaitForChild("World"):WaitForChild("Gear"))
local Nav = require(script.Parent.Parent:WaitForChild("Lib"):WaitForChild("Nav"))

local ItemService = {}
local ctx: any
local I: any -- Config.items
local layout: any
local folder: Folder?
local rng = Random.new()
local cooldown: { [Player]: number } = {}
local used: { [number]: boolean } = {} -- item spot indices that have had something on them tonight

local GEAR = { Fuse = true, Firecracker = true, GasCan = true }

-- The carry slot a kind takes: the Bat and the Pan share "weapon"; every other kind is its own slot.
local function slotOf(kind: string): string
	return if kind == "Bat" or kind == "Pan" then "weapon" else kind
end

local function holding(player: Player, kind: string): boolean
	local slot = slotOf(kind)
	local containers: { Instance? } = { player:FindFirstChildOfClass("Backpack"), player.Character }
	for _, container in containers do
		if container then
			for _, t in container:GetChildren() do
				if t:IsA("Tool") then
					local k = t:GetAttribute("Kind")
					if type(k) == "string" and slotOf(k) == slot then
						return true
					end
				end
			end
		end
	end
	return false
end
ItemService.Holding = holding

-- The tool of this kind the hero carries (in the Backpack or in hand), if any.
function ItemService.Find(player: Player, kind: string): Tool?
	local containers: { Instance? } = { player.Character, player:FindFirstChildOfClass("Backpack") }
	for _, container in containers do
		if container then
			for _, t in container:GetChildren() do
				if t:IsA("Tool") and t:GetAttribute("Kind") == kind then
					return t
				end
			end
		end
	end
	return nil
end

local function swing(player: Player, tool: Tool)
	local now = os.clock()
	if (cooldown[player] or 0) > now or ctx.Services.HeroService.Role(player) ~= "Hero" then
		return
	end
	cooldown[player] = now + I.weaponCooldown
	-- the default Animate script plays its slash animation when the tool gets a "toolanim" value
	local anim = Instance.new("StringValue")
	anim.Name = "toolanim"
	anim.Value = "Slash"
	anim.Parent = tool
	task.wait(0.15)
	-- measured from where the movement guard vouches the hero is (the live body, kept within what they could have
	-- run since its last sample), never the raw live root: a blink up to Big Mike for the swing (a modified client)
	-- stuns nobody
	local Heroes = ctx.Services.HeroService
	local root = Heroes.Root(player)
	-- the guarded body when the guard is briefly unsure of a moving hero (a burst on a live server): it is held to what
	-- they could have moved, so it still reaches nothing a blink would
	local pos = Heroes.TrustedPosition(player) or Heroes.BodyPosition(player)
	if not root or not pos then
		return
	end
	local closest = math.huge
	for _, m in ctx.Services.KillerService.Models() do
		local kroot = m.PrimaryPart :: BasePart
		-- a player Big Mike is client-owned too: struck at his guarded body (no dodging by a blink or a hover)
		local owner = Players:GetPlayerFromCharacter(m)
		local at = (if owner then Heroes.BodyPosition(owner) else nil) or kroot.Position
		local d = at - pos
		local flat = Vector3.new(d.X, 0, d.Z)
		closest = math.min(closest, flat.Magnitude)
		if
			flat.Magnitude <= I.weaponRange
			and math.abs(d.Y) < 6
			and (flat.Magnitude < 3 or flat.Unit:Dot(root.CFrame.LookVector) > 0.25)
			and Nav.reach(pos, at) -- low ray: no stuns through walls or closed windows
			and m:GetAttribute("Stunned") ~= true
		then
			ctx.Services.KillerService.Stun(m, ctx.Config.killer.stunSeconds)
			ctx.Services.HeroService.AddCandy(player, ctx.Config.rewards.stun)
			local data = ctx.Services.DataService.Get(player)
			if data then
				data.stuns += 1
			end
			ctx.Services.RemoteGate.NotifyAll(`{player.DisplayName} stunned Big Mike! RUN!`, "good")
			local uses = ((tool:GetAttribute("Uses") :: number?) or 1) - 1
			tool:SetAttribute("Uses", uses)
			if uses <= 0 then
				ctx.Services.RemoteGate.Notify(player, `Your {tool.Name} broke.`, "info")
				tool:Destroy()
			end
			return
		end
	end
	if closest <= I.weaponRange + 8 then
		Heroes.Refuse(player, "Missed! Face Big Mike and swing up close.")
	end
end

local function heal(player: Player, tool: Tool)
	local Heroes = ctx.Services.HeroService
	if Heroes.Role(player) ~= "Hero" or tool:GetAttribute("Healing") then
		return
	end
	if ((player:GetAttribute("Health") :: number?) or 2) >= ctx.Config.hero.maxHealth then
		ctx.Services.RemoteGate.Notify(player, "You're not hurt.", "info")
		return
	end
	-- standing still, as the movement guard vouches for it (TrustedPosition: the live body within what the hero could
	-- have moved since the last sample, so a sample taken mid-sprint before the click isn't charged to the 3 studs)
	local start = Heroes.TrustedPosition(player) or Heroes.BodyPosition(player)
	if not start then
		return
	end
	tool:SetAttribute("Healing", true)
	player:SetAttribute("HealingUntil", workspace:GetServerTimeNow() + I.healSeconds)
	task.wait(I.healSeconds)
	player:SetAttribute("HealingUntil", 0)
	tool:SetAttribute("Healing", false)
	local after = Heroes.TrustedPosition(player) or Heroes.BodyPosition(player)
	if
		Heroes.Role(player) == "Hero"
		and after
		and (after - start).Magnitude < 3
		and tool.Parent == player.Character
	then
		Heroes.Heal(player)
		ctx.Services.RemoteGate.Notify(player, "Patched up.", "good")
		tool:Destroy()
	else
		ctx.Services.RemoteGate.Notify(player, "Healing interrupted - stand still.", "info")
	end
end

-- Give a tool straight to a hero (pick-ups and tests).
function ItemService.Give(player: Player, kind: string): Tool?
	if holding(player, kind) then
		return nil
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return nil
	end
	if GEAR[kind] then
		-- used through a prompt (Fuse, Gas Can) or by its own service (the Firecracker's throw: DistractionService)
		local tool = Gear.tool(kind)
		if kind == "Firecracker" then
			Gear.setUses(tool, ctx.Config.distract.perBundle)
		end
		tool.Parent = backpack
		if kind == "GasCan" then
			player:SetAttribute("Carrying", true) -- slow, no sprint (Controls; HeroService's guard)
			tool.AncestryChanged:Connect(function()
				if
					not tool:IsDescendantOf(player) and not (player.Character and tool:IsDescendantOf(player.Character))
				then
					player:SetAttribute("Carrying", ItemService.Find(player, "GasCan") ~= nil)
				end
			end)
		end
		return tool
	end
	local tool = Props.tool(kind)
	tool:SetAttribute("Uses", I.weaponUses[kind] or 1)
	tool:AddTag("EscapeItem")
	tool.Activated:Connect(function()
		if kind == "Medkit" then
			heal(player, tool)
		else
			swing(player, tool)
		end
	end)
	tool.Parent = backpack
	return tool
end

-- Take one tool of this kind from the hero (a Fuse into a fuse box, a Gas Can into the tractor). True if they had one.
function ItemService.Consume(player: Player, kind: string): boolean
	local tool = ItemService.Find(player, kind)
	if not tool then
		return false
	end
	tool:Destroy()
	if kind == "GasCan" then
		player:SetAttribute("Carrying", ItemService.Find(player, "GasCan") ~= nil)
	end
	return true
end

local function spawnItem(kind: string, cf: CFrame)
	if not folder then
		return
	end
	local model, prompt
	if GEAR[kind] then
		model, prompt = Gear.item(folder, kind, cf)
	else
		model, prompt = Props.item(folder, kind, cf)
	end
	prompt.Triggered:Connect(function(player: Player)
		if not model.Parent or ctx.Services.HeroService.Role(player) ~= "Hero" then
			return
		end
		local at = model:GetPivot().Position
		-- the guard's trusted position (or its guarded body for a moving hero), never the raw live body; yields briefly
		local pos = ctx.Services.HeroService.ReachNear(player, at, 14)
		if not pos or not Nav.reachable(pos, at, ctx.Services.MapService.Furniture()) then
			ctx.Services.HeroService.Refuse(player, "Get a little closer to pick that up.")
			return
		end
		if not model.Parent or ctx.Services.HeroService.Role(player) ~= "Hero" then
			return -- taken (or the night ended) while we waited
		end
		if holding(player, kind) then
			local what = if kind == "Medkit"
				then "a First Aid Kit"
				elseif kind == "Fuse" then "a fuse"
				elseif kind == "Firecracker" then "a firecracker"
				elseif kind == "GasCan" then "a gas can"
				else "a weapon"
			ctx.Services.RemoteGate.Notify(player, `You already carry {what}.`, "info")
			return
		end
		if ItemService.Give(player, kind) then
			model:Destroy()
		end
	end)
end

function ItemService.SetupRound(heroCount: number)
	ItemService.Cleanup()
	folder = ctx.Services.MapService.NewRoundFolder("Items")
	local weapons = math.min(6, heroCount + I.extraWeapons)
	local spots = layout.itemSpots
	local picks = ctx.Rules.pickSpots(spots, weapons + I.medkits, function(m: number)
		return rng:NextInteger(1, m)
	end)
	table.clear(used)
	for i, idx in picks do
		local kind = if i <= weapons then I.weapons[(i - 1) % #I.weapons + 1] else "Medkit"
		spawnItem(kind, spots[idx].cf)
		used[idx] = true
	end
end

-- Lay `count` of a kind at item spots nothing has used tonight (one per house while houses last; a used spot only
-- when every spot is taken). For the v4 gear (Fuse, Firecracker). Returns where they went.
function ItemService.SpawnExtra(kind: string, count: number): { Vector3 }
	local spots = layout.itemSpots
	local free = {}
	for i, s in spots do
		if not used[i] then
			table.insert(free, { house = s.house, idx = i })
		end
	end
	local picks = ctx.Rules.pickSpots(free, math.min(count, #free), function(m: number)
		return rng:NextInteger(1, m)
	end)
	local out = {}
	for _, j in picks do
		local idx = free[j].idx
		used[idx] = true
		spawnItem(kind, spots[idx].cf)
		table.insert(out, spots[idx].cf.Position)
	end
	return out
end

-- Lay one of a kind at an exact spot (the Gas Cans' fixed spots: TractorService).
function ItemService.SpawnAt(kind: string, cf: CFrame)
	spawnItem(kind, cf)
end

function ItemService.Cleanup()
	if folder then
		folder:Destroy()
		folder = nil
	end
	for _, p in Players:GetPlayers() do
		p:SetAttribute("Carrying", false)
		p:SetAttribute("HealingUntil", 0)
		local containers: { Instance? } = { p:FindFirstChildOfClass("Backpack"), p.Character }
		for _, container in containers do
			if container then
				for _, t in container:GetChildren() do
					if t:IsA("Tool") and t:HasTag("EscapeItem") then
						t:Destroy()
					end
				end
			end
		end
	end
end

function ItemService.Init(c)
	ctx = c
	I = c.Config.items
	layout = ctx.Services.MapService.Layout() -- MapService initialises first
end

function ItemService.Start()
	Players.PlayerRemoving:Connect(function(p)
		cooldown[p] = nil
	end)
end

return ItemService
