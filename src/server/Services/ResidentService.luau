--!strict
-- ResidentService: the townsfolk of Maple Lane (NPCs).
--   Home      - waiting indoors. A hero uses "Warn" and they follow that hero.
--   Following - walks after their hero; brought to the ambulance (or out of the open north gate) = Rescued.
--   Fleeing   - saw Big Mike: screams, runs away, then waits wherever they ended up.
-- A townsperson who sees Big Mike - from far off if he stands in the light, only up close in the shadows or
-- while he stalks - screams: every hero gets a ping on his position and the police alarm rises (one scream at most
-- every residents.screamAlarmCooldown s town-wide, so a bigger town never brings the police sooner).
--
-- How many: the town scales with the heroes who must save it (Rules.residentsFor: 8 for 1-3 heroes, 10 for 4-6, 12
-- for 7+, one per home, heroes + townsfolk <= 31). A big town (residents.bigTownAt or more) has one more special and
-- lets every hero lead one more, as does a solo night (Rules.specialsFor / maxFollowersFor). The night's townsfolk
-- build in parallel, and path computes run off the shared 5 Hz tick (walk), so neither the setup nor the tick grows
-- with the town.
--
-- Specials: each night Rules.specialsFor of the townsfolk are special (Sheriff Dale, Nurse Ivy, Mayor Pruitt).
-- They are ordinary townsfolk plus a Part-built costume, a gold nameplate and a perk while following a hero
-- (pure rules and timing in Shared.SpecialsLogic, Lune-tested):
--   Sheriff - once a night, freezes a Big Mike who comes within sheriffStunRange in his line of sight.
--   Nurse   - patches up her wounded hero (HeroService.Heal), at most every nurseHealEvery seconds.
--   Mayor   - when rescued he phones the police (+mayorAlarm).
-- The nameplate's role line says whether the perk is ready ("SHERIFF · FREEZE READY", "NURSE · READY IN 12s"), from
-- the model attributes Perk / PerkReady (refreshPerk; worded by Rules.perkState).
-- Regular townsfolk wear a few Part-built pieces (a beanie, a cap, a witch hat, a bow, cat ears, a scarf, glasses, a
-- candy bucket) drawn from a Random of their own. NewBody and Wear dress AmbientService's trick-or-treaters too.
-- Every townsperson model carries the attributes the town map reads: DisplayName, Special (fixed at build) and
-- State, LeaderUserId. setState() is the only place state or leader change, so the map never sees stale values.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Nav = require(script.Parent.Parent:WaitForChild("Lib"):WaitForChild("Nav"))
local Build = require(script.Parent.Parent:WaitForChild("World"):WaitForChild("Build"))
local SpecialsLogic = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SpecialsLogic"))

local ResidentService = {}
local ctx: any
local R: any -- Config.residents
local S: any -- Config.specials
local layout: any
local folder: Folder?
local rng = Random.new()
-- costume draws (hats, extras, candy colours) come from a Random of their own: a new piece never shifts anyone's
-- skin, clothes or height
local look = Random.new()
local running = false
local roundToken = 0 -- bumped by Clear: a late round-start announcement (or a late build) for an old night never lands
local maxFollowers = 2 -- tonight's (Rules.maxFollowersFor), set by SetupRound
local lastScreamAlarm = -math.huge -- when a scream last raised the alarm (residents.screamAlarmCooldown, town-wide)
-- the night's setup waits this long for its townsfolk to build; a straggler after that is left out of the night
local BUILD_WAIT = 20

-- A bare townsperson body (NewBody). torso = the UpperTorso; hand = the RightHand (a candy bucket hangs from it).
export type Body = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	head: BasePart,
	torso: BasePart,
	hand: BasePart?,
}

export type Resident = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	head: BasePart,
	agent: Nav.Agent,
	name: string,
	special: string, -- "" or a Config.specials.roles key
	state: string, -- Home | Following | Fleeing | Rescued | Caught
	leader: Player?,
	fleeGoal: Vector3?,
	fleeUntil: number,
	panicUntil: number,
	lastScream: number,
	prompt: ProximityPrompt,
	plate: BillboardGui,
	status: TextLabel,
	role: TextLabel?, -- a special's role + perk line ("SHERIFF · FREEZE READY")
	stunUsed: boolean, -- Sheriff: his one FREEZE of the night
	nurse: SpecialsLogic.NurseState, -- Nurse: her patch-up timer
	pathing: boolean, -- a walk is in flight in its own thread (walk: maybe a path compute)
	halts: number, -- bumped by every halt: a path that lands after one is dropped
}

local residents: { Resident } = {}

-- Original names (none from a film or another game). Shuffled each night; a night has at most 10 regulars.
local NAMES = {
	"Mrs. Alvarez",
	"Mr. Chen",
	"Grandpa Joe",
	"Dana",
	"Mr. Okafor",
	"Ms. Patel",
	"Old Mr. Hale",
	"Rosa",
	"Mrs. Kim",
	"Bea",
	"Mr. Novak",
	"Aunt Lou",
	"Mrs. Duarte",
	"Mr. Sorensen",
	"Granny Mae",
	"Milo",
	"Ms. Abara",
	"Coach Reyes",
	"Mrs. Haddad",
	"Mr. Petrov",
	"Hattie",
	"Ms. Nakamura",
	"Old Mrs. Finch",
	"Mr. Boateng",
	"Mrs. Rossi",
	"Gus",
}
local SKIN = {
	Color3.fromRGB(255, 220, 190),
	Color3.fromRGB(234, 184, 146),
	Color3.fromRGB(196, 140, 100),
	Color3.fromRGB(142, 96, 66),
	Color3.fromRGB(96, 64, 44),
}

local CREAM = Color3.fromRGB(236, 228, 210) -- a regular townsperson's name
local GOLD = Color3.fromRGB(255, 205, 70) -- a special's name (the map's gold star matches)
local ROLE_TEXT = Color3.fromRGB(255, 236, 170) -- a ready perk...
local ROLE_DIM = Color3.fromRGB(170, 162, 146) -- ...and a spent or cooling one
local FOLLOW = Color3.fromRGB(255, 214, 90)
local SAFE = Color3.fromRGB(110, 230, 140)
local PANIC = Color3.fromRGB(255, 80, 60)
local BADGE = Color3.fromRGB(232, 186, 64)
local RED = Color3.fromRGB(196, 28, 36)
-- The Nurse's cross is GREEN on purpose: a red cross on white is the protected Red Cross emblem (Geneva
-- Conventions); the ICRC asks games not to use it.
local MEDIC_GREEN = Color3.fromRGB(40, 170, 90)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- cylinders run along X: this stands one up
local FACING = CFrame.Angles(0, math.rad(90), 0) -- ...and this turns one into a disc facing forward (-Z)

-- costume colours: knits and caps, witch hats, and the bits every kid's costume shares
local KNIT = {
	Color3.fromRGB(214, 104, 22), -- pumpkin orange
	Color3.fromRGB(104, 52, 138), -- purple
	Color3.fromRGB(32, 32, 36), -- black
	Color3.fromRGB(52, 96, 62), -- forest green
	Color3.fromRGB(132, 34, 42), -- maroon
	Color3.fromRGB(206, 160, 44), -- mustard
	Color3.fromRGB(44, 112, 124), -- teal
	Color3.fromRGB(228, 222, 206), -- cream
}
local WITCH = { Color3.fromRGB(26, 24, 30), Color3.fromRGB(70, 34, 96), Color3.fromRGB(30, 58, 40) }
local CANDY = {
	Color3.fromRGB(230, 60, 60),
	Color3.fromRGB(250, 200, 50),
	Color3.fromRGB(80, 170, 240),
	Color3.fromRGB(120, 210, 90),
	Color3.fromRGB(240, 120, 200),
	Color3.fromRGB(255, 150, 40),
}
local WHITE = Color3.fromRGB(240, 240, 236)
local INK = Color3.fromRGB(20, 20, 24)
local PUMPKIN = Color3.fromRGB(226, 112, 24)
local STEM = Color3.fromRGB(70, 104, 44)
local PINK = Color3.fromRGB(250, 170, 190)

local function info(): Folder
	return ctx.Services.RoundService.Info()
end

local function bump(attr: string)
	info():SetAttribute(attr, ((info():GetAttribute(attr) :: number?) or 0) + 1)
end

-- The one place a townsperson's state or leader changes, so the model attributes the town map reads stay current.
local function setState(r: Resident, state: string, leader: Player?)
	r.state = state
	r.leader = leader
	r.model:SetAttribute("State", state)
	r.model:SetAttribute("LeaderUserId", if leader then leader.UserId else 0)
end

local function setStatus(r: Resident, text: string, color: Color3)
	r.status.Text = text
	r.status.TextColor3 = color
end

local function showHome(r: Resident)
	setStatus(r, r.name, if r.special ~= "" then GOLD else CREAM)
end

local function showFollowing(r: Resident)
	local leader = r.leader
	setStatus(r, if leader then `following {leader.DisplayName}` else r.name, FOLLOW)
end

local function followerCount(player: Player): number
	local n = 0
	for _, r in residents do
		if r.state == "Following" and r.leader == player then
			n += 1
		end
	end
	return n
end

local function refreshFollowers(player: Player?)
	if player then
		player:SetAttribute("Followers", followerCount(player))
	end
end

-- Stop a townsperson where they stand. A path still being computed for them (walk) is dropped when it lands.
local function halt(r: Resident)
	r.halts += 1
	Nav.stop(r.agent)
end

-- Walk a townsperson towards `goal`. Nav.moveTo yields while PathfindingService computes a path, and every
-- townsperson shares one 5 Hz tick, so it runs in a thread of its own: task.spawn resumes it at once, so a straight
-- MoveTo (no compute, no yield) is done before this returns, and a compute leaves the tick free for everyone else.
-- While one is in flight the townsperson keeps walking its last path (the tick only sets the speed), and a halt in
-- the meantime (home, caught, a stuck teleport) wins over the path that lands late: its MoveTo is cancelled and the
-- path itself dropped (as Nav.teleport does), or the next walk within repathEvery would follow its stale waypoints
-- from where they were computed.
local function walk(r: Resident, goal: Vector3, speed: number)
	r.humanoid.WalkSpeed = speed
	if r.pathing then
		return
	end
	r.pathing = true
	local halts = r.halts
	task.spawn(function()
		local ok, err = (pcall :: any)(Nav.moveTo, r.agent, goal, speed)
		r.pathing = false
		if not ok then
			warn(`[ResidentService] {r.name}: {err}`)
		elseif r.halts ~= halts then
			r.agent.waypoints = {}
			r.agent.pathGoal = nil
			Nav.stop(r.agent)
		end
	end)
end

local function goHome(r: Resident)
	local old = r.leader
	setState(r, "Home", nil)
	r.prompt:SetAttribute("Active", true)
	showHome(r)
	halt(r)
	refreshFollowers(old)
end

-- Is pos inside the zone box (grown by `margin` studs on every side)?
local function inZone(zone: any, pos: Vector3, margin: number?): boolean
	local m = margin or 0
	local rel = zone.cf:PointToObjectSpace(pos)
	return math.abs(rel.X) <= zone.size.X / 2 + m
		and math.abs(rel.Y) <= zone.size.Y / 2 + m
		and math.abs(rel.Z) <= zone.size.Z / 2 + m
end

-- A hero escapes the moment they enter the exit zone, a few steps ahead of anyone following them. Townsfolk this
-- close to the zone (the road between the gate and the zone is ~23 studs) go out with their hero.
local ESCAPE_TRAIL = 24

local function fadeOut(r: Resident)
	task.spawn(function()
		for i = 1, 10 do
			for _, d in r.model:GetDescendants() do
				if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
					d.Transparency = math.max(d.Transparency, i / 10)
				end
			end
			task.wait(0.12)
		end
		r.model:Destroy()
	end)
end

-- Are the police dispatched or already here? (Nothing can bring them sooner then.)
local function policeComing(): boolean
	local i = info()
	return i:GetAttribute("PoliceHere") == true or ((i:GetAttribute("PoliceAt") :: number?) or 0) > 0
end

-- Mayor perk: safe at the ambulance, he phones the police himself.
local function mayorCalls(r: Resident)
	if policeComing() then
		ctx.Services.RemoteGate.NotifyAll(`{r.name} is safe - and the police are already on their way.`, "police")
	else
		-- toast first: his call can be the one that dispatches the police, and that toast should come after his
		ctx.Services.RemoteGate.NotifyAll(`{r.name} is on the phone to the police!`, "police")
		ctx.Services.ObjectiveService.AddAlarm(S.mayorAlarm)
	end
end

-- quiet = the night is ending on a heroes' win (SaveAll): nobody phones the police any more.
local function rescue(r: Resident, quiet: boolean?)
	local leader = r.leader
	setState(r, "Rescued", nil)
	r.prompt:SetAttribute("Active", false)
	setStatus(r, "SAFE", SAFE)
	bump("Rescued")
	if leader then
		ctx.Services.HeroService.AddCandy(leader, SpecialsLogic.rescueReward(r.special, ctx.Config.rewards))
		local data = ctx.Services.DataService.Get(leader)
		if data then
			data.rescues += 1
		end
		ctx.Services.RemoteGate.NotifyAll(`{leader.DisplayName} got {r.name} to safety!`, "good")
	end
	if r.special == "Mayor" and not quiet then
		mayorCalls(r)
	end
	refreshFollowers(leader)
	fadeOut(r)
end

-- Big Mike is sedated (AshbyService): every townsperson still in town is safe. A follower's hero gets the rescue
-- reward as usual. Returns how many were saved.
function ResidentService.SaveAll(): number
	local saved = 0
	for _, r in ResidentService.Hunted() do
		halt(r)
		rescue(r, true)
		saved += 1
	end
	return saved
end

-- Big Mike catches a townsperson. Returns true if they were caught now.
function ResidentService.Catch(r: Resident, killer: Model?): boolean
	if r.state == "Rescued" or r.state == "Caught" then
		return false
	end
	local leader = r.leader
	setState(r, "Caught", nil)
	r.prompt:SetAttribute("Active", false)
	setStatus(r, "", Color3.new())
	r.plate.Enabled = false
	refreshFollowers(leader)
	bump("Lost")
	halt(r)
	r.root.Anchored = true
	ctx.Services.RemoteGate.NotifyAll(`Big Mike caught {r.name}{if r.special ~= "" then "!" else "."}`, "bad")
	ctx.Services.ObjectiveService.AddAlarm(R.alarmPerCatch)
	if killer then
		ctx.Services.KillerPlayerService.OnCatch(killer, SpecialsLogic.catchKind(r.special))
	end
	fadeOut(r)
	return true
end

-- Townsfolk Big Mike can still go after.
function ResidentService.Hunted(): { Resident }
	local out = {}
	for _, r in residents do
		if (r.state == "Home" or r.state == "Following" or r.state == "Fleeing") and r.model.Parent then
			table.insert(out, r)
		end
	end
	return out
end

function ResidentService.All(): { Resident }
	return residents
end

-- How many townsfolk one hero may lead at once tonight (Rules.maxFollowersFor: more in a big town).
function ResidentService.MaxFollowers(): number
	return maxFollowers
end

local function warnResident(player: Player, r: Resident)
	local Heroes = ctx.Services.HeroService
	if Heroes.Role(player) ~= "Hero" or (r.state ~= "Home" and r.state ~= "Fleeing") then
		return
	end
	-- the movement guard's trusted position (or its guarded body for a moving hero), never the raw live body; yields
	local pos = Heroes.ReachNear(player, r.root.Position, 14)
	if not pos or not Nav.reachable(pos, r.root.Position, ctx.Services.MapService.Furniture()) then
		Heroes.Refuse(player, `Get closer to {r.name}.`)
		return
	end
	if Heroes.Role(player) ~= "Hero" or (r.state ~= "Home" and r.state ~= "Fleeing") then
		return -- someone else warned them (or they were caught) while we waited
	end
	if followerCount(player) >= maxFollowers then
		ctx.Services.RemoteGate.Notify(
			player,
			`You can lead {maxFollowers} at a time. Get them to safety first.`,
			"info"
		)
		return
	end
	setState(r, "Following", player)
	r.prompt:SetAttribute("Active", false)
	showFollowing(r)
	refreshFollowers(player)
	local def = if r.special ~= "" then S.roles[r.special] else nil
	ctx.Services.RemoteGate.Notify(player, SpecialsLogic.followText(r.name, if def then def.perk else nil), "good")
end

-- A costume piece welded to a body part at a fixed offset. Massless and non-colliding, so a special walks, paths
-- and is seen exactly like any townsperson; it fades away with them when they are rescued or caught.
local function wear(
	body: BasePart,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = "Costume"
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CFrame = body.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = body
	weld.Part1 = p
	weld.C0 = offset
	weld.Parent = p
	p.Parent = body.Parent
	return p
end

local function shade(c: Color3, f: number): Color3
	return c:Lerp(Color3.new(), 1 - f)
end

type Outfit = {
	torso: Color3,
	legs: Color3,
	height: number,
	dress: (head: BasePart, torso: BasePart) -> (),
}

-- Original costumes, all built from Parts (no assets). Offsets scale with the body part, so any height works.
local OUTFITS: { [string]: Outfit } = {
	-- tan uniform shirt, a wide-brim hat and a gold star badge on the left chest
	Sheriff = {
		torso = Color3.fromRGB(196, 164, 110),
		legs = Color3.fromRGB(78, 60, 42),
		height = 1.04,
		dress = function(head: BasePart, torso: BasePart)
			local hx, hy = head.Size.X, head.Size.Y / 2
			local felt = Color3.fromRGB(122, 86, 50)
			local brimY = hy * 0.7
			wear(
				head,
				Vector3.new(0.12, hx * 2.3, hx * 2.3),
				CFrame.new(0, brimY, 0) * UPRIGHT,
				felt,
				Enum.Material.Fabric,
				Enum.PartType.Cylinder
			)
			wear(
				head,
				Vector3.new(0.8, hx * 0.95, hx * 0.95),
				CFrame.new(0, brimY + 0.4, 0) * UPRIGHT,
				felt,
				Enum.Material.Fabric,
				Enum.PartType.Cylinder
			)
			wear(
				head,
				Vector3.new(0.16, hx * 0.99, hx * 0.99),
				CFrame.new(0, brimY + 0.14, 0) * UPRIGHT,
				Color3.fromRGB(52, 36, 24),
				Enum.Material.Fabric,
				Enum.PartType.Cylinder
			)
			-- two gold squares an eighth-turn apart read as a star; the character's left is -X, the front is -Z
			local at = CFrame.new(-torso.Size.X * 0.24, torso.Size.Y * 0.18, -torso.Size.Z / 2 - 0.04)
			for _, deg in { 0, 45 } do
				wear(
					torso,
					Vector3.new(0.34, 0.34, 0.05),
					at * CFrame.Angles(0, 0, math.rad(deg)),
					BADGE,
					Enum.Material.Metal
				)
			end
			wear(
				torso,
				Vector3.new(0.07, 0.16, 0.16),
				at * CFrame.new(0, 0, -0.03) * FACING,
				Color3.fromRGB(170, 128, 30),
				Enum.Material.Metal,
				Enum.PartType.Cylinder
			)
		end,
	},
	-- white uniform and a white cap with a green cross on its folded front (not red: see MEDIC_GREEN)
	Nurse = {
		torso = Color3.fromRGB(238, 240, 244),
		legs = Color3.fromRGB(226, 230, 236),
		height = 0.98,
		dress = function(head: BasePart, _torso: BasePart)
			local hx, hz, hy = head.Size.X, head.Size.Z, head.Size.Y / 2
			local white = Color3.fromRGB(248, 248, 244)
			local capY = hy * 0.82 + 0.12
			local w, d = hx * 0.82, hz * 0.72
			wear(head, Vector3.new(w, 0.38, d), CFrame.new(0, capY, 0.04), white, Enum.Material.SmoothPlastic)
			local panelZ = 0.04 - d / 2 - 0.02
			wear(
				head,
				Vector3.new(w + 0.06, 0.5, 0.06),
				CFrame.new(0, capY + 0.04, panelZ),
				white,
				Enum.Material.SmoothPlastic
			)
			local cross = CFrame.new(0, capY + 0.04, panelZ - 0.045)
			wear(head, Vector3.new(0.3, 0.09, 0.03), cross, MEDIC_GREEN, Enum.Material.SmoothPlastic)
			wear(head, Vector3.new(0.09, 0.3, 0.03), cross, MEDIC_GREEN, Enum.Material.SmoothPlastic)
		end,
	},
	-- a dark suit, a tall top hat with a red band and a red sash from the right shoulder to the left hip
	Mayor = {
		torso = Color3.fromRGB(46, 48, 58),
		legs = Color3.fromRGB(38, 40, 48),
		height = 1.0,
		dress = function(head: BasePart, torso: BasePart)
			local hx, hy = head.Size.X, head.Size.Y / 2
			local black = Color3.fromRGB(26, 26, 30)
			local brimY = hy * 0.75
			wear(
				head,
				Vector3.new(0.12, hx * 1.6, hx * 1.6),
				CFrame.new(0, brimY, 0) * UPRIGHT,
				black,
				Enum.Material.Fabric,
				Enum.PartType.Cylinder
			)
			wear(
				head,
				Vector3.new(1.25, hx * 0.9, hx * 0.9),
				CFrame.new(0, brimY + 0.62, 0) * UPRIGHT,
				black,
				Enum.Material.Fabric,
				Enum.PartType.Cylinder
			)
			wear(
				head,
				Vector3.new(0.2, hx * 0.93, hx * 0.93),
				CFrame.new(0, brimY + 0.17, 0) * UPRIGHT,
				RED,
				Enum.Material.Fabric,
				Enum.PartType.Cylinder
			)
			-- the sash runs corner to corner (+X,+Y is the right shoulder) and wraps the front and back
			local tw, th = torso.Size.X, torso.Size.Y
			local length = math.sqrt(tw * tw + th * th) * 0.95
			wear(
				torso,
				Vector3.new(length, 0.42, torso.Size.Z + 0.1),
				CFrame.Angles(0, 0, math.atan2(th, tw)),
				RED,
				Enum.Material.Fabric
			)
			wear(
				torso,
				Vector3.new(0.06, 0.3, 0.3),
				CFrame.new(-tw * 0.28, -th * 0.28, -torso.Size.Z / 2 - 0.09) * FACING,
				BADGE,
				Enum.Material.Metal,
				Enum.PartType.Cylinder
			)
		end,
	},
}

-- Costume pieces for everyone else, all Part-built (no assets) through `wear`, keyed by name (Wear). Offsets scale with
-- the body part: hx / hy / hz = the head's width, half-height and depth, tw / th / tz the torso's; the front is -Z
-- and the character's right +X. Regular townsfolk draw a hat and maybe an extra (dressUp); AmbientService's
-- trick-or-treaters wear the kid costumes (ghostSheet, pumpkinSuit, catTail, bones) and its porch hosts a candyBowl.
local PIECES: { [string]: (b: Body, c: Color3) -> () } = {
	-- a knit beanie with a turned-up cuff and a pom-pom
	beanie = function(b: Body, c: Color3)
		local h = b.head
		local hx, hy = h.Size.X, h.Size.Y / 2
		local fabric = Enum.Material.Fabric
		local cyl = Enum.PartType.Cylinder
		wear(h, Vector3.new(hy * 0.8, hx * 1.04, hx * 1.04), CFrame.new(0, hy * 0.68, 0) * UPRIGHT, c, fabric, cyl)
		wear(
			h,
			Vector3.new(hy * 0.3, hx * 1.1, hx * 1.1),
			CFrame.new(0, hy * 0.34, 0) * UPRIGHT,
			shade(c, 0.78),
			fabric,
			cyl
		)
		wear(h, Vector3.one * hx * 0.34, CFrame.new(0, hy * 1.14, 0), KNIT[8], fabric, Enum.PartType.Ball)
	end,
	-- a ball cap: a round crown, a bill over the eyes and a button on top
	cap = function(b: Body, c: Color3)
		local h = b.head
		local hx, hy, hz = h.Size.X, h.Size.Y / 2, h.Size.Z
		wear(
			h,
			Vector3.new(hy * 0.5, hx * 1.03, hx * 1.03),
			CFrame.new(0, hy * 0.8, 0) * UPRIGHT,
			c,
			Enum.Material.Fabric,
			Enum.PartType.Cylinder
		)
		wear(h, Vector3.new(hx * 0.78, 0.1, hz * 0.5), CFrame.new(0, hy * 0.58, -hz * 0.65), c, Enum.Material.Fabric)
		wear(
			h,
			Vector3.one * hx * 0.16,
			CFrame.new(0, hy * 1.06, 0),
			shade(c, 0.7),
			Enum.Material.Fabric,
			Enum.PartType.Ball
		)
	end,
	-- a witch hat: a wide brim and a stepped cone (stacked discs, narrowing) with a bent tip and a band
	witchHat = function(b: Body, c: Color3)
		local h = b.head
		local hx, hy = h.Size.X, h.Size.Y / 2
		local cyl = Enum.PartType.Cylinder
		local brimY = hy * 0.72
		local tier = hy * 0.6
		wear(h, Vector3.new(0.1, hx * 2.1, hx * 2.1), CFrame.new(0, brimY, 0) * UPRIGHT, c, Enum.Material.Fabric, cyl)
		for i = 0, 3 do
			local d = hx * (0.92 - i * 0.2)
			local y = brimY + tier * 0.55 + i * tier * 0.94
			wear(h, Vector3.new(tier, d, d), CFrame.new(0, y, 0) * UPRIGHT, c, Enum.Material.Fabric, cyl)
		end
		local band = if c == WITCH[1] then PUMPKIN else Color3.fromRGB(170, 120, 210)
		wear(
			h,
			Vector3.new(tier * 0.4, hx * 0.95, hx * 0.95),
			CFrame.new(0, brimY + tier * 0.3, 0) * UPRIGHT,
			band,
			Enum.Material.Fabric,
			cyl
		)
		local top = brimY + tier * 0.55 + 3 * tier * 0.94 + tier / 2
		wear(
			h,
			Vector3.new(hx * 0.12, tier * 0.9, hx * 0.12),
			CFrame.new(hx * 0.08, top + tier * 0.3, 0) * CFrame.Angles(0, 0, math.rad(-40)),
			c,
			Enum.Material.Fabric
		)
	end,
	-- a hair bow on the right of the head: two loops round a knot
	bow = function(b: Body, c: Color3)
		local h = b.head
		local hx, hy = h.Size.X, h.Size.Y / 2
		local knot = CFrame.new(hx * 0.3, hy * 0.86, 0)
		wear(h, Vector3.new(hx * 0.12, hx * 0.14, hx * 0.12), knot, shade(c, 0.8), Enum.Material.Fabric)
		for _, s in { -1, 1 } do
			wear(
				h,
				Vector3.new(hx * 0.28, hx * 0.2, hx * 0.08),
				knot * CFrame.new(s * hx * 0.16, 0, 0) * CFrame.Angles(0, 0, math.rad(-s * 20)),
				c,
				Enum.Material.Fabric
			)
		end
	end,
	-- a cat-ear headband: a band over the head and two ears, each a diamond half sunk into the head (a triangle)
	catEars = function(b: Body, c: Color3)
		local h = b.head
		local hx, hy, hz = h.Size.X, h.Size.Y / 2, h.Size.Z
		wear(h, Vector3.new(hx * 1.04, hy * 0.14, hz * 0.18), CFrame.new(0, hy * 0.86, 0), c, Enum.Material.Plastic)
		for _, s in { -1, 1 } do
			local ear = CFrame.new(s * hx * 0.3, hy * 0.98, 0) * CFrame.Angles(0, 0, math.rad(45))
			wear(h, Vector3.new(hx * 0.34, hx * 0.34, hz * 0.12), ear, c, Enum.Material.Fabric)
			wear(
				h,
				Vector3.new(hx * 0.18, hx * 0.18, hz * 0.05),
				ear * CFrame.new(0, 0, -hz * 0.07),
				PINK,
				Enum.Material.Fabric
			)
		end
	end,
	-- a scarf round the neck, one end hanging down the front with a cream stripe
	scarf = function(b: Body, c: Color3)
		local t = b.torso
		local tw, th, tz = t.Size.X, t.Size.Y, t.Size.Z
		wear(t, Vector3.new(tw * 0.62, th * 0.2, tz * 1.12), CFrame.new(0, th * 0.42, 0), c, Enum.Material.Fabric)
		local tail = CFrame.new(-tw * 0.16, th * 0.1, -tz * 0.6) * CFrame.Angles(0, 0, math.rad(6))
		wear(t, Vector3.new(tw * 0.17, th * 0.55, tz * 0.12), tail, c, Enum.Material.Fabric)
		wear(
			t,
			Vector3.new(tw * 0.18, th * 0.06, tz * 0.14),
			tail * CFrame.new(0, -th * 0.18, 0),
			KNIT[8],
			Enum.Material.Fabric
		)
	end,
	-- round glasses: two rims and a bridge
	glasses = function(b: Body, c: Color3)
		local h = b.head
		local hx, hy, hz = h.Size.X, h.Size.Y / 2, h.Size.Z
		local frame = shade(c, 0.5)
		for _, s in { -1, 1 } do
			wear(
				h,
				Vector3.new(0.05, hx * 0.3, hx * 0.3),
				CFrame.new(s * hx * 0.21, hy * 0.12, -hz * 0.52) * FACING,
				frame,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Cylinder
			)
		end
		wear(
			h,
			Vector3.new(hx * 0.14, 0.05, 0.05),
			CFrame.new(0, hy * 0.14, -hz * 0.53),
			frame,
			Enum.Material.SmoothPlastic
		)
	end,
	-- a jack-o'-lantern candy bucket in the right hand (it swings with the arm)
	candyBucket = function(b: Body, _c: Color3)
		local hand = b.hand
		if not hand then
			return
		end
		local cyl = Enum.PartType.Cylinder
		local at = CFrame.new(0.12, -0.62, 0)
		wear(hand, Vector3.new(0.7, 0.85, 0.85), at * UPRIGHT, PUMPKIN, Enum.Material.SmoothPlastic, cyl)
		wear(
			hand,
			Vector3.new(0.08, 0.9, 0.9),
			at * CFrame.new(0, 0.34, 0) * UPRIGHT,
			shade(PUMPKIN, 0.7),
			Enum.Material.SmoothPlastic,
			cyl
		)
		wear(hand, Vector3.new(0.05, 0.4, 0.05), CFrame.new(0.12, -0.14, 0), INK, Enum.Material.SmoothPlastic)
		for _, s in { -1, 1 } do
			wear(
				hand,
				Vector3.new(0.15, 0.15, 0.04),
				at * CFrame.new(s * 0.16, 0.08, -0.43) * CFrame.Angles(0, 0, math.rad(45)),
				INK,
				Enum.Material.SmoothPlastic
			)
		end
	end,
	-- a porch host's candy bowl, held in front at the waist and heaped with sweets
	candyBowl = function(b: Body, c: Color3)
		local t = b.torso
		local th, tz = t.Size.Y, t.Size.Z
		local cyl = Enum.PartType.Cylinder
		local at = CFrame.new(0, -th * 0.42, -tz * 0.5 - 0.7)
		wear(t, Vector3.new(0.3, 1.0, 1.0), at * UPRIGHT, c, Enum.Material.SmoothPlastic, cyl)
		wear(t, Vector3.new(0.26, 1.5, 1.5), at * CFrame.new(0, 0.26, 0) * UPRIGHT, c, Enum.Material.SmoothPlastic, cyl)
		for i = 1, 6 do
			local a = i / 6 * math.pi * 2
			wear(
				t,
				Vector3.one * 0.3,
				at * CFrame.new(math.cos(a) * 0.38, 0.44, math.sin(a) * 0.38),
				CANDY[look:NextInteger(1, #CANDY)],
				Enum.Material.SmoothPlastic,
				Enum.PartType.Ball
			)
		end
	end,
	-- a ghost sheet: a white drape from the shoulders to the shins and a hood with two eye holes
	ghostSheet = function(b: Body, _c: Color3)
		local h, t = b.head, b.torso
		local hx, hy, hz = h.Size.X, h.Size.Y / 2, h.Size.Z
		local tw, th = t.Size.X, t.Size.Y
		wear(
			t,
			Vector3.new(th * 2.3, tw * 1.12, tw * 1.12),
			CFrame.new(0, -th * 0.65, 0) * UPRIGHT,
			WHITE,
			Enum.Material.Fabric,
			Enum.PartType.Cylinder
		)
		wear(
			h,
			Vector3.new(hx * 1.25, hy * 2.3, hz * 1.3),
			CFrame.new(0, hy * 0.05, 0),
			WHITE,
			Enum.Material.Fabric,
			Enum.PartType.Ball
		)
		for _, s in { -1, 1 } do
			wear(
				h,
				Vector3.new(0.04, hx * 0.28, hx * 0.2),
				CFrame.new(s * hx * 0.2, hy * 0.2, -hz * 0.66) * FACING,
				INK,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Cylinder
			)
		end
	end,
	-- a pumpkin suit: a round orange belly with a carved face, and a stem cap with a leaf
	pumpkinSuit = function(b: Body, _c: Color3)
		local h, t = b.head, b.torso
		local hx, hy = h.Size.X, h.Size.Y / 2
		local tw, th, tz = t.Size.X, t.Size.Y, t.Size.Z
		wear(
			t,
			Vector3.new(tw * 1.35, th * 1.3, tz * 2),
			CFrame.new(0, -th * 0.1, 0),
			PUMPKIN,
			Enum.Material.SmoothPlastic,
			Enum.PartType.Ball
		)
		for _, s in { -1, 1 } do
			wear(
				t,
				Vector3.new(tw * 0.16, tw * 0.16, 0.05),
				CFrame.new(s * tw * 0.2, th * 0.15, -tz * 0.96) * CFrame.Angles(0, 0, math.rad(45)),
				INK,
				Enum.Material.SmoothPlastic
			)
		end
		wear(
			t,
			Vector3.new(tw * 0.5, th * 0.1, 0.05),
			CFrame.new(0, -th * 0.22, -tz * 0.95),
			INK,
			Enum.Material.SmoothPlastic
		)
		wear(
			h,
			Vector3.new(hy * 0.5, hx * 0.32, hx * 0.32),
			CFrame.new(0, hy * 1.1, 0) * UPRIGHT,
			STEM,
			Enum.Material.Wood,
			Enum.PartType.Cylinder
		)
		wear(
			h,
			Vector3.new(hx * 0.4, 0.06, hx * 0.22),
			CFrame.new(hx * 0.22, hy * 1.0, 0) * CFrame.Angles(0, 0, math.rad(15)),
			STEM,
			Enum.Material.Fabric
		)
	end,
	-- a cat's tail out of the back, curving up
	catTail = function(b: Body, c: Color3)
		local t = b.torso
		local th, tz = t.Size.Y, t.Size.Z
		wear(
			t,
			Vector3.new(0.16, 0.16, th * 1.1),
			CFrame.new(0, -th * 0.35, tz * 0.5 + th * 0.4) * CFrame.Angles(math.rad(-35), 0, 0),
			c,
			Enum.Material.Fabric
		)
	end,
	-- a skeleton suit: white ribs and a spine on the chest (the costume's black clothes and white head do the rest)
	bones = function(b: Body, _c: Color3)
		local t = b.torso
		local tw, th, tz = t.Size.X, t.Size.Y, t.Size.Z
		for _, y in { 0.24, 0.07, -0.1 } do
			wear(
				t,
				Vector3.new(tw * 0.6, th * 0.07, 0.04),
				CFrame.new(0, th * y, -tz * 0.5 - 0.02),
				WHITE,
				Enum.Material.SmoothPlastic
			)
		end
		wear(
			t,
			Vector3.new(tw * 0.08, th * 0.62, 0.05),
			CFrame.new(0, th * 0.05, -tz * 0.5 - 0.03),
			WHITE,
			Enum.Material.SmoothPlastic
		)
	end,
}

-- Put a costume piece (a PIECES key) on a body, in `color` where the piece takes one (nil = a random knit colour).
-- AmbientService dresses its trick-or-treaters and porch hosts with these. An unknown key is ignored.
function ResidentService.Wear(b: Body, piece: string, color: Color3?)
	local put = PIECES[piece]
	if put then
		put(b, color or KNIT[look:NextInteger(1, #KNIT)])
	end
end

local HATS = { "beanie", "cap", "witchHat", "bow", "catEars" }
local EXTRAS = { "scarf", "glasses", "candyBucket" }

-- A regular townsperson's look (all from `look`): most wear a hat, about half an extra. Returns the hat ("" = none),
-- so a tall one lifts the nameplate.
local function dressUp(b: Body): string
	local hat = ""
	if look:NextNumber() < 0.75 then
		hat = HATS[look:NextInteger(1, #HATS)]
		local palette = if hat == "witchHat" then WITCH else KNIT
		ResidentService.Wear(b, hat, palette[look:NextInteger(1, #palette)])
	end
	if look:NextNumber() < 0.5 then
		ResidentService.Wear(b, EXTRAS[look:NextInteger(1, #EXTRAS)], KNIT[look:NextInteger(1, #KNIT)])
	end
	return hat
end

-- A bare R15 townsperson body from a description: scripts stripped, unkillable, never falls over, ragdolls or sits,
-- and no overhead name or health bar. Yields (CreateHumanoidModelFromDescriptionAsync); nil when Roblox can't build
-- it. AmbientService builds its trick-or-treaters and porch hosts with it too.
function ResidentService.NewBody(desc: HumanoidDescription, name: string): Body?
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn(`[ResidentService] could not build {name}: {model}`)
		return nil
	end
	local m = model :: Model
	m.Name = name
	for _, d in m:GetDescendants() do
		if d:IsA("LocalScript") or d:IsA("Script") then
			d:Destroy()
		end
	end
	local humanoid = m:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = m:FindFirstChild("HumanoidRootPart") :: BasePart
	local head = m:FindFirstChild("Head") :: BasePart
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.BreakJointsOnDeath = false
	humanoid.MaxHealth = math.huge
	humanoid.Health = math.huge
	for _, state in
		{ Enum.HumanoidStateType.FallingDown, Enum.HumanoidStateType.Ragdoll, Enum.HumanoidStateType.Seated }
	do
		humanoid:SetStateEnabled(state, false)
	end
	return {
		model = m,
		humanoid = humanoid,
		root = root,
		head = head,
		torso = (m:FindFirstChild("UpperTorso") or m:FindFirstChild("Torso") or root) :: BasePart,
		hand = (m:FindFirstChild("RightHand") or m:FindFirstChild("Right Arm")) :: BasePart?,
	}
end

-- World-space name tag. A special's is gold with a second, smaller role line ("SHERIFF · FREEZE READY": refreshPerk)
-- and shows from further off. lift = studs above the head (a tall hat pushes it up). Returns the tag, the name line
-- and (a special's) the role line.
local function nameplate(
	head: BasePart,
	name: string,
	special: string,
	lift: number
): (BillboardGui, TextLabel, TextLabel?)
	local isSpecial = special ~= ""
	local bb = Instance.new("BillboardGui")
	bb.Name = "Nameplate"
	bb.Size = if isSpecial then UDim2.fromScale(8, 1.9) else UDim2.fromScale(6, 1.2)
	bb.StudsOffsetWorldSpace = Vector3.new(0, lift, 0)
	bb.MaxDistance = if isSpecial then 90 else 60
	bb.LightInfluence = 0
	bb.Parent = head
	local label = Instance.new("TextLabel")
	label.Name = "Status"
	label.BackgroundTransparency = 1
	label.Size = if isSpecial then UDim2.fromScale(1, 0.62) else UDim2.fromScale(1, 1)
	label.FontFace = Font.fromEnum(if isSpecial then Enum.Font.GothamBlack else Enum.Font.GothamBold)
	label.TextColor3 = if isSpecial then GOLD else CREAM
	label.TextStrokeTransparency = if isSpecial then 0.2 else 0.4
	label.Text = name
	label.TextScaled = true
	label.Parent = bb
	local role: TextLabel? = nil
	if isSpecial then
		local line = Instance.new("TextLabel")
		line.Name = "Role"
		line.BackgroundTransparency = 1
		line.Position = UDim2.fromScale(0, 0.64)
		line.Size = UDim2.fromScale(1, 0.34)
		line.FontFace = Font.fromEnum(Enum.Font.GothamBold)
		line.TextColor3 = ROLE_TEXT
		line.TextStrokeTransparency = 0.3
		line.Text = SpecialsLogic.roleLabel(special)
		line.TextScaled = true
		line.Parent = bb
		role = line
	end
	return bb, label, role
end

-- A special's perk, where everyone can read it: the nameplate's role line ("SHERIFF · FREEZE READY", dimmed while
-- spent or cooling down) and the model attributes Perk (that state, e.g. "READY IN 12s") and PerkReady. The Sheriff's
-- one FREEZE, the Nurse's patch-up cooldown, the Mayor's call (pointless once the police are on their way). Worded by
-- Rules.perkState; written only when it changes (the Nurse's countdown once a second).
local function refreshPerk(r: Resident, now: number)
	local role = r.role
	if not role then
		return
	end
	local used, readyIn = false, 0
	if r.special == "Sheriff" then
		used = r.stunUsed
	elseif r.special == "Nurse" then
		readyIn = math.max(0, (r.nurse.readyAt or now) - now)
	elseif r.special == "Mayor" then
		used = policeComing()
	end
	local state = ctx.Rules.perkState(r.special, used, readyIn)
	if r.model:GetAttribute("Perk") == state then
		return
	end
	local ready = not used and readyIn <= 0
	r.model:SetAttribute("Perk", state)
	r.model:SetAttribute("PerkReady", ready)
	local label = SpecialsLogic.roleLabel(r.special)
	role.Text = if state ~= "" then `{label} · {state}` else label
	role.TextColor3 = if ready then ROLE_TEXT else ROLE_DIM
end

local function build(spot: CFrame, name: string, special: string, parent: Folder): Resident?
	local outfit = OUTFITS[special]
	local desc = Instance.new("HumanoidDescription")
	local skin = SKIN[rng:NextInteger(1, #SKIN)]
	desc.HeadColor = skin
	desc.LeftArmColor = skin
	desc.RightArmColor = skin
	if outfit then
		desc.TorsoColor = outfit.torso
		desc.LeftLegColor = outfit.legs
		desc.RightLegColor = outfit.legs
		desc.HeightScale = outfit.height
	else
		desc.TorsoColor = Color3.fromHSV(rng:NextNumber(), rng:NextNumber(0.3, 0.6), rng:NextNumber(0.45, 0.8))
		local legs = Color3.fromHSV(rng:NextNumber(0.55, 0.7), rng:NextNumber(0.2, 0.5), rng:NextNumber(0.2, 0.45))
		desc.LeftLegColor = legs
		desc.RightLegColor = legs
		desc.HeightScale = rng:NextNumber(0.92, 1.04)
	end
	local b = ResidentService.NewBody(desc, name)
	if not b then
		return nil
	end
	local m, humanoid, root, head = b.model, b.humanoid, b.root, b.head
	Build.asPeople(m) -- never bumps into the ambient trick-or-treaters and porch hosts (Build.PEOPLE_GROUP)
	local lift = 3.4 -- a special's tag clears the tall hats
	if outfit then
		outfit.dress(head, b.torso)
	else
		lift = if dressUp(b) == "witchHat" then 3.1 else 2.6
	end
	local plate, label, role = nameplate(head, name, special, lift)
	local att = Instance.new("Attachment")
	att.Parent = root
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Warn"
	prompt.ObjectText = SpecialsLogic.promptText(name, special)
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt:SetAttribute("For", "Hero")
	prompt:SetAttribute("Active", true)
	prompt.Parent = att
	-- the town map's contract (Net.luau): set before parenting so the first replication already carries them
	m:SetAttribute("DisplayName", name)
	m:SetAttribute("Special", special)
	m:SetAttribute("State", "Home")
	m:SetAttribute("LeaderUserId", 0)
	m:AddTag(ctx.Net.RESIDENT_TAG)
	local r: Resident = {
		model = m,
		humanoid = humanoid,
		root = root,
		head = head,
		agent = Nav.new(humanoid, root, 1.6, 5.5, 1),
		name = name,
		special = special,
		state = "Home",
		leader = nil,
		fleeGoal = nil,
		fleeUntil = 0,
		panicUntil = 0,
		lastScream = -math.huge,
		prompt = prompt,
		plate = plate,
		status = label,
		role = role,
		stunUsed = false,
		nurse = SpecialsLogic.newNurse(),
		pathing = false,
		halts = 0,
	}
	refreshPerk(r, os.clock()) -- a special's perk line (and its attributes) ride along with the first replication
	m.Parent = parent
	Nav.teleport(r.agent, m, spot.Position)
	m:PivotTo(CFrame.new(root.Position) * (spot.Rotation * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)))
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
	Nav.animate(humanoid, 10)
	prompt.Triggered:Connect(function(player: Player)
		warnResident(player, r)
	end)
	return r
end

-- Does this townsperson see a Big Mike right now? Returns the killer model.
local function spotsKiller(r: Resident): Model?
	local eye = r.head.Position
	for _, m in ctx.Services.KillerService.Models() do
		local root = m.PrimaryPart :: BasePart
		local d = (root.Position - eye).Magnitude
		local stealthy = m:GetAttribute("Stalking") == true or not ctx.Services.MapService.IsLit(root.Position)
		local range = if stealthy then R.shadowSightRange else R.sightRange
		if d <= range and Nav.clear(eye, root.Position + Vector3.new(0, 1.5, 0)) then
			return m
		end
	end
	return nil
end

local function scream(r: Resident, killer: Model)
	local now = os.clock()
	r.lastScream = now
	local pos = (killer.PrimaryPart :: BasePart).Position
	-- every scream still pings and warns; the alarm counts one at most every screamAlarmCooldown s, town-wide
	if now - lastScreamAlarm >= R.screamAlarmCooldown then
		lastScreamAlarm = now
		ctx.Services.ObjectiveService.AddAlarm(R.alarmPerSighting)
	end
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Role") == "Hero" then
			ctx.Services.RemoteGate.Notify(p, `{r.name} screams - Big Mike is near them!`, "scream")
			ctx.Services.RemoteGate.Fire(p, ctx.Net.Ping, pos, "BIG MIKE", 4)
		end
	end
	local kp = Players:GetPlayerFromCharacter(killer)
	if kp then
		ctx.Services.RemoteGate.Notify(kp, `{r.name} saw you and screamed. Stay in the shadows!`, "alarm")
	end
end

local function fleeFrom(r: Resident, danger: Vector3)
	local best, bestD = nil, -1
	for _ = 1, 8 do
		local n = layout.patrol[rng:NextInteger(1, #layout.patrol)]
		local d = (n - danger).Magnitude
		if d > bestD then
			best, bestD = n, d
		end
	end
	setState(r, "Fleeing", nil)
	r.fleeGoal = best
	r.fleeUntil = os.clock() + R.fleeSeconds
	setStatus(r, "!!", PANIC)
end

-- Sheriff perk: once a night, freeze a Big Mike who comes close while the sheriff follows a hero.
local function sheriffTick(r: Resident)
	if r.stunUsed or r.state ~= "Following" then
		return
	end
	local hunting = info():GetAttribute("State") == "Hunt" -- a frozen head-start Big Mike would waste it
	local from = r.root.Position
	for _, m in ctx.Services.KillerService.Models() do
		local kroot = m.PrimaryPart :: BasePart
		local d = kroot.Position - from
		local stunned = m:GetAttribute("Stunned") == true
		if
			SpecialsLogic.sheriffCanStun(
				r.stunUsed,
				true,
				hunting,
				stunned,
				Nav.flat(d).Magnitude,
				d.Y,
				S.sheriffStunRange
			) and Nav.reach(r.root.Position, kroot.Position)
		then
			r.stunUsed = true
			ctx.Services.KillerService.Stun(m, ctx.Config.killer.stunSeconds)
			for _, p in Players:GetPlayers() do -- everyone hears it: good news for heroes, bad for a player Big Mike
				local kind = if p:GetAttribute("Role") == "Killer" then "bad" else "good"
				ctx.Services.RemoteGate.Notify(p, `{r.name}: FREEZE!`, kind)
			end
			setStatus(r, "FREEZE!", PANIC)
			refreshPerk(r, os.clock())
			task.delay(2, function()
				if r.state == "Following" then
					showFollowing(r)
				end
			end)
			return
		end
	end
end

-- Nurse perk: patch up her hero once they've been wounded and close by for a moment (SpecialsLogic.nurseStep).
local function nurseTick(r: Resident, now: number)
	local leader = r.leader
	local following = r.state == "Following" and leader ~= nil
	local wounded, near = false, false
	if following and leader then
		local maxHealth = ctx.Config.hero.maxHealth
		wounded = ((leader:GetAttribute("Health") :: number?) or maxHealth) < maxHealth
		near = ctx.Services.HeroService.Near(leader, r.root.Position, S.nurseHealRange) ~= nil
	end
	local heal = SpecialsLogic.nurseStep(r.nurse, now, following, wounded, near, S.nurseHealEvery, S.nurseHealDelay)
	if heal and leader then
		ctx.Services.HeroService.Heal(leader)
		ctx.Services.RemoteGate.Notify(leader, `{r.name} patched you up!`, "good")
		refreshPerk(r, now)
	end
end

local function tickOne(r: Resident)
	if r.state == "Rescued" or r.state == "Caught" or not r.model.Parent then
		return
	end
	local now = os.clock()
	refreshPerk(r, now)
	local seen = spotsKiller(r)
	if seen then
		r.panicUntil = now + 4
		if now - r.lastScream > R.sightingCooldown then
			scream(r, seen)
		end
		if r.state == "Home" then
			fleeFrom(r, (seen.PrimaryPart :: BasePart).Position)
		end
	end
	local pos = r.root.Position
	if r.state == "Following" then
		local leader = r.leader
		local gateOpen = info():GetAttribute("PoliceHere") == true
		local fieldOpen = info():GetAttribute("TractorGone") == true -- v4: the field exit (TractorService)
		if
			leader
			and leader:GetAttribute("Role") == "Escaped"
			and (
				(gateOpen and inZone(layout.escape, pos, ESCAPE_TRAIL))
				or (fieldOpen and inZone(layout.fieldEscape, pos, ESCAPE_TRAIL))
			)
		then
			rescue(r) -- their hero just went out through the gate (or the field), and they were right behind
			return
		end
		local lroot = leader and ctx.Services.HeroService.Root(leader)
		if not leader or not lroot or leader:GetAttribute("Role") ~= "Hero" then
			goHome(r)
			return
		end
		if
			inZone(layout.rescue, pos)
			or (gateOpen and inZone(layout.escape, pos))
			or (fieldOpen and inZone(layout.fieldEscape, pos))
		then
			rescue(r)
			return
		end
		local d = Nav.flat(lroot.Position - pos).Magnitude
		if d > 90 then
			ctx.Services.RemoteGate.Notify(leader, `You lost {r.name}. Go back for them!`, "alarm")
			goHome(r)
		elseif d > 6 then
			walk(r, lroot.Position, if now < r.panicUntil then R.panicSpeed else R.followSpeed)
		else
			halt(r)
		end
	elseif r.state == "Fleeing" then
		local goal = r.fleeGoal
		if not goal or now > r.fleeUntil or Nav.arrived(r.agent, goal, 4) then
			goHome(r)
		else
			walk(r, goal, R.panicSpeed)
		end
	end
	if Nav.stuck(r.agent) and r.state == "Following" and r.leader then
		-- to where the movement guard trusts the hero is: a teleporting hero must not drag a follower to the ambulance
		local lroot = ctx.Services.HeroService.Root(r.leader)
		local lpos = ctx.Services.HeroService.TrustedPosition(r.leader)
		if lroot and lpos then
			halt(r) -- a path computed from where they were stuck is no use after the teleport
			Nav.teleport(r.agent, r.model, lpos - Vector3.new(0, 3, 0) + lroot.CFrame.LookVector * -4)
		end
	end
	if r.special == "Sheriff" then
		sheriffTick(r)
	elseif r.special == "Nurse" then
		nurseTick(r, now)
	end
end

-- Round start: tell the heroes which specials are in town. SetupRound runs before the heroes are sent in, so this
-- waits for the night to begin (and gives up if the round ends first).
local function announce(token: number, names: { string })
	local text = SpecialsLogic.announce(names)
	if text == "" then
		return
	end
	local deadline = os.clock() + 30
	while os.clock() < deadline do
		if token ~= roundToken then
			return
		end
		local state = info():GetAttribute("State")
		if state == "HeadStart" or state == "Hunt" then
			break
		end
		task.wait(0.25)
	end
	if token ~= roundToken then
		return
	end
	for _, p in Players:GetPlayers() do
		if p:GetAttribute("Role") == "Hero" then
			ctx.Services.RemoteGate.Notify(p, text, "good")
		end
	end
end

-- A new night for this many heroes (RoundService; nil = 1): Rules.residentsFor townsfolk, at most one per home,
-- Rules.specialsFor of them special, and Rules.maxFollowersFor per hero (more in a big town, or for a solo hero).
function ResidentService.SetupRound(heroCount: number?)
	ResidentService.Clear()
	local token = roundToken
	local parent = ctx.Services.MapService.NewRoundFolder("Residents")
	folder = parent
	local Rules = ctx.Rules
	local function rand(m: number): number
		return rng:NextInteger(1, m)
	end
	local heroes = heroCount or 1
	local spots = layout.residentSpots
	local picks = Rules.pickSpots(spots, Rules.residentsFor(heroes, R, Rules.homesIn(spots)), rand)
	local total = #picks
	maxFollowers = Rules.maxFollowersFor(total, R.bigTownAt, ctx.Config.hero.maxFollowers, R.bigTownFollowers, heroes)
	local count = Rules.specialsFor(total, R.bigTownAt, S.count, S.bigTownCount)
	local roles = SpecialsLogic.assign(total, count, SpecialsLogic.roleKeys(S.roles), rand)
	local names = table.clone(NAMES) -- a fresh shuffle each night, so regular names never repeat within one
	for i = #names, 2, -1 do
		local j = rand(i)
		names[i], names[j] = names[j], names[i]
	end
	-- Every townsperson builds in a thread of its own (each build yields on CreateHumanoidModelFromDescriptionAsync)
	-- and the night waits for them all, up to BUILD_WAIT s: the setup takes about one build, not one per townsperson.
	-- A build that lands after that (or after a Clear) is thrown away, never left standing in town.
	local built: { [number]: Resident } = {}
	local pending = total
	local open = true
	local regular = 0
	for i, idx in picks do
		local special = roles[i] or ""
		local name: string
		if special ~= "" then
			name = S.roles[special].name
		else
			regular += 1
			name = names[(regular - 1) % #names + 1]
		end
		task.spawn(function()
			local ok, r = (pcall :: any)(build, spots[idx].cf, name, special, parent)
			if not ok then
				warn(`[ResidentService] could not build {name}: {r}`)
			elseif r then
				if open and token == roundToken then
					built[i] = r
				else
					r.agent.path:Destroy()
					r.model:Destroy()
				end
			end
			pending -= 1
		end)
	end
	local deadline = os.clock() + BUILD_WAIT
	while pending > 0 and os.clock() < deadline and token == roundToken do
		task.wait(0.05)
	end
	open = false
	if token ~= roundToken then
		return -- cleared while building (every build above throws itself away)
	end
	local made = 0
	local specialNames: { string } = {}
	for i = 1, total do
		local r = built[i]
		if r then
			table.insert(residents, r) -- in pick order (TestHooks "follow" indexes them)
			made += 1
			if r.special ~= "" then
				table.insert(specialNames, r.name)
			end
		end
	end
	info():SetAttribute("ResidentsTotal", made)
	info():SetAttribute("Rescued", 0)
	info():SetAttribute("Lost", 0)
	running = true
	task.spawn(announce, token, specialNames)
end

function ResidentService.Clear()
	running = false
	roundToken += 1
	lastScreamAlarm = -math.huge
	for _, r in residents do
		-- a Path is never parented, and Nav's Blocked handler holds the agent that holds it: only Destroy frees them
		r.agent.path:Destroy()
	end
	table.clear(residents)
	if folder then
		folder:Destroy()
		folder = nil
	end
	for _, p in Players:GetPlayers() do
		p:SetAttribute("Followers", 0)
	end
end

-- v4: Big Mike's roar. Townsfolk within range of pos, at home or following a hero, panic and run (a hero loses the
-- ones who followed them; any hero can warn them again). Returns how many ran.
function ResidentService.Scatter(pos: Vector3, range: number): number
	local n = 0
	for _, r in residents do
		if
			(r.state == "Home" or r.state == "Following")
			and r.model.Parent
			and (r.root.Position - pos).Magnitude <= range
		then
			local old = r.leader
			fleeFrom(r, pos)
			r.prompt:SetAttribute("Active", true)
			refreshFollowers(old)
			n += 1
		end
	end
	return n
end

-- Test helper: make townsperson i follow a player.
function ResidentService.ForceFollow(i: number, player: Player)
	local r = residents[i]
	if not r or r.state == "Rescued" or r.state == "Caught" or not r.model.Parent then
		return
	end
	local root = ctx.Services.HeroService.Root(player)
	if root then
		Nav.teleport(r.agent, r.model, root.Position - Vector3.new(0, 3, 0) + root.CFrame.LookVector * -4)
	end
	goHome(r) -- a clean Home (prompt, label, old leader's count) in case warnResident refuses the follow
	warnResident(player, r)
end

function ResidentService.Init(c)
	ctx = c
	R = c.Config.residents
	S = c.Config.specials
	maxFollowers = c.Config.hero.maxFollowers
	layout = ctx.Services.MapService.Layout() -- MapService initialises first
end

function ResidentService.Start()
	task.spawn(function()
		while true do
			if running then
				for _, r in table.clone(residents) do
					local ok, err = (pcall :: any)(tickOne, r)
					if not ok then
						warn(`[ResidentService] {r.name}: {err}`)
					end
				end
			end
			task.wait(0.2)
		end
	end)
end

return ResidentService
