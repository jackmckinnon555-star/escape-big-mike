--!strict
-- Config: every gameplay number for Escape Big Mike in one place.
-- Pure data: no requires and no engine calls, so the Lune tests load it too.
--
-- The match: one player is Big Mike, everyone else is a Hero. Heroes warn the townsfolk and escort them to the
-- ambulance, call the police from house phones, fight back with what they find, and escape through the north
-- gate once the police arrive. Big Mike stalks from the shadows. A solo player faces an AI Big Mike.

local Config = {
	round = {
		minPlayers = 1,
		intermissionSeconds = 20,
		headStartSeconds = 10, -- Big Mike can't move this long
		roundSeconds = 360,
		resultsSeconds = 10,
		escapeLobbyDelay = 2.5,
		caughtLobbyDelay = 2.6,
		policeEndSeconds = 90, -- once the police arrive the clock drops to at most this (raised to policeMinSeconds)
		policeMinSeconds = 40,
	},

	hero = {
		lobbyWalkSpeed = 16,
		walkSpeed = 12,
		sprintSpeed = 21,
		woundedFactor = 0.85, -- speed multiplier while wounded
		maxHealth = 2, -- hits until caught
		staminaMax = 100,
		staminaDrainPerSec = 17, -- about 6 s of sprint from full
		staminaRegenPerSec = 12,
		staminaRegenDelay = 0.8,
		staminaRecoverAt = 25, -- after running dry you can sprint again once stamina reaches this
		speedTolerance = 1.35, -- the movement guard allows the server-side speed * this + guard.slack (see guard)
		hideCooldown = 2,
		maxFollowers = 2, -- townsfolk one hero can lead at once
		-- very tall avatars are scaled down to this rig height (feet to head top, accessories ignored), so Big Mike
		-- (about 10.5 studs, 12.5 with his mask) always towers over every hero; a default avatar is about 5.45
		maxAvatarHeight = 5.8,
	},

	-- Movement guard (owner: HeroService; pure rules in Rules.guardStep and friends, Lune spec guard.spec.luau).
	-- Characters are client-owned, so every sample of a hero or a player Big Mike is checked against the speed the
	-- server gave them, and every reward, hit and escape range check reads the guard's trusted position.
	guard = {
		sampleSeconds = 0.1, -- heroes and a player Big Mike are sampled this often
		slack = 2, -- studs/s allowed on top of speed * hero.speedTolerance
		bankSeconds = 0.4, -- moving slower than the limit banks at most this much of it (a lag spike's burst)
		overSeconds = 1, -- over the allowance this long -> snapped back to the trusted position
		jump = 20, -- a sample this far past its allowance is a teleport: snapped back at once
		graceSeconds = 1.5, -- after a server move, positions the client sent before it saw the move are ignored...
		graceSlack = 6, -- ...and the move starts the bank at this many studs: one-time room to settle (falling)
		-- a range check trusts the live body this far beyond what it could have moved since the sample; a sample that
		-- spends more bank than this is a burst: untrusted for bankSeconds
		nearSlack = 3,
		-- a press (prompt, item) waits up to this long for the guard to vouch for a moving hero before it measures
		-- from the guarded body instead (HeroService.ReachNear): live servers deliver movement in bursts
		reachWait = 0.6,
		capHoldSeconds = 1, -- a server slow-down (a stun, a boost or stamina ending) reaches the client late
		-- the root heights (Y) each role stands at in town, from the street (y ~0.1) up to a car roof (5.5): a hero's
		-- root rides ~3 above its feet (R6 and scaled avatars alike), Big Mike's ~6.6. Range checks and blows measure a
		-- body at its height held to this band, so hovering over (or sinking under) the ground dodges nothing.
		rootY = { Hero = { 2, 9.5 }, Killer = { 5, 13 } },
		staminaWindow = 0.5, -- the server's stamina copy steps on the average speed over this long...
		staminaSlack = 1.5, -- ...and forgives this much more than the client's (a sprint lasts 1.5x, regen 1.5x)
		-- Big Mike never jumps (JumpPower 50 would lift him 6.4) and steps onto nothing above his ~4.2-stud hips
		-- (Build): a car roof (5.5) is the highest he can stand. Hedges are 12-18 tall.
		killerMaxRise = 6,
		-- the town box (MapBuilder; Rules.offLimits): the town inside its hedges and the exit road out to z -262; the
		-- gate is at z -183 and the lobby lies south of the hedge at z 180..186. Spectators (Lobby, Caught, Escaped)
		-- are kept out of it; heroes and Big Mike are kept in it, and off the exit road until the police arrive.
		-- v4: `field` is the hedged lane beyond the west hedge's tractor gap (MapBuilder.buildFieldExit): heroes may
		-- stand in it once the tractor is through, never Big Mike.
		town = {
			minX = -186,
			maxX = 186,
			minZ = -262,
			maxZ = 180,
			gateZ = -183,
			field = { minX = -214, maxX = -186, minZ = -156, maxZ = -132 },
		},
	},

	-- Big Mike, player-controlled (scale, skins, ranges and fear effects apply to the AI Big Mike too)
	killer = {
		walkSpeed = { 13.5, 14.5, 16 }, -- by Dread tier: faster than a walking hero, slower than a sprint
		stalkSpeed = 8,
		attackCooldown = { 1.6, 1.3, 1.1 },
		attackRange = 9, -- flat, root to root: a giant's long arm and sickle (he is ~2 studs wider than a hero)
		attackWindUp = 0.3,
		dreadPerSecond = 9, -- per person in view while stalking
		dreadTierAt = { 100, 220 }, -- meter reaching these unlocks tier 2 / tier 3
		dreadMax = 300,
		tier3Seconds = 60, -- tier 3 (one-hit catches) lasts this long, then drops back to tier 2
		stalkViewRange = 80,
		senseRange = 110,
		senseSeconds = 3.5,
		senseCooldown = 28,
		stunSeconds = 3,
		terrorRadius = 50, -- heroes' heartbeat range (silent while stalking)
		-- owner: a giant Big Mike, ~2x a hero. Measured in Studio 2026-10-13, AI rig and player alike: a 10.4-stud
		-- body (12.4 with the mask) vs 5.45 for a default hero. Every doorway in town is 12 wide and 14 tall for him
		-- (World/House); Lib/NavAudit checks he reaches every spot.
		scale = 2.1,
		skins = { "Pumpkin", "Patchwork" }, -- AI killers use these in order; a player Big Mike wears his equipped skin
		searchReach = 12, -- flat distance from a wardrobe's front at which his Search works
		-- a player Big Mike's camera may pull back this far (heroes keep StarterPlayer's 22): his body is twice a
		-- hero's, so a hero's zoom would leave him filling the screen
		cameraMaxZoom = 32,
		-- fear effects heroes get from him (client, Fear.luau): 3D footsteps with a camera thud, a growl, breathing
		stepShakeRange = 40, -- his footsteps shake your camera inside this range
		growlRange = 45, -- he growls when this close (and not stalking)
		breathRange = 16, -- ...and you hear him breathe this close, even while he stalks
		-- v4 abilities for a player Big Mike (KillerPlayerService; Track H3). The AI gets Roar (KillerService).
		lightsOutRange = 45, -- every electric light this close dies (PowerService)...
		lightsOutSeconds = 20, -- ...for this long
		lightsOutCooldown = 45,
		roarWindUp = 0.8,
		roarRange = 30, -- heroes this close with nothing solid between are staggered...
		roarSlow = 0.5, -- ...to this fraction of their speed...
		roarSeconds = 1.6, -- ...for this long
		roarFleeRange = 40, -- townsfolk this close run
		roarCooldown = 40,
		aiRoarQuiet = 20, -- the AI roars when it starts a chase after this long without seeing anyone
	},

	-- The horror layer on each client (Fear.luau; Track H1/H2). Purely visual: the server's light rules are untouched.
	fear = {
		presenceRange = 40, -- lights within this of Big Mike flicker and dim...
		presenceDark = 16, -- ...and go dark this close
		fogMax = 0.55, -- the Atmosphere's density at the heartbeat's peak (the night's own is ~0.36)
		stareRange = 60, -- his head tracks the nearest hero this close
		stareYaw = 70, -- degrees either way his head can turn...
		starePitch = 30, -- ...and tilt
		stareCone = 12, -- degrees: his head pointing at you this closely...
		stareHold = 0.6, -- ...for this long means he is looking right at you
		staticRange = 35, -- phones and radios this close to him crackle
	},

	-- Big Mike, AI (solo servers, or when nobody volunteers)
	ai = {
		survivorsPerKiller = 6,
		maxKillers = 2,
		patrolSpeed = 9,
		investigateSpeed = 11.5,
		chaseSpeed = 14.5,
		enragedBonus = 2,
		sightRange = 75,
		flashlightSightRange = 115,
		closeAwareness = 16,
		fovDot = 0.25,
		hearRange = 48,
		loseSightSeconds = 3.5,
		searchSeconds = 4,
		catchRange = 7.5, -- flat, root to root (a giant's reach)
		windUp = 0.35,
		pauseAfterHit = 1.2,
		pauseAfterCatch = 3,
		stalkAfterSeconds = 35,
		stalkCooldown = 40,
		stalkMinDist = 50,
		stalkMaxDist = 95,
		closetCheckChance = 0.4,
		sawEnterWindow = 1.5,
		-- pathfinding agent = the giant's real body (root 4.2 x 2.1 wide, 10.4 tall + mask): doorways are 12 x 14
		agentRadius = 2.5,
		agentHeight = 12.5,
		arriveRadius = 5, -- "close enough" to a patrol/search goal (he can't squeeze right up to furniture)
		-- a stud indoors costs his pathfinder this many outdoors (MapBuilder NavCosts: one "Indoor" volume per house and
		-- shop floor): on a long leg it would otherwise cut through a house, in the back door and out the front, hugging
		-- a jamb its voxels miss (Studio walk test 2026-10-27: wedged on house 8's back door, barn to park). He still
		-- walks in whenever the goal is inside.
		indoorCost = 5,
	},

	-- Rescuable townsfolk (owner: ResidentService; pure rules in Rules.residentsFor / specialsFor / maxFollowersFor).
	-- The count scales with the heroes: every townsperson raises the bar to win (Rules.winner counts the caught and
	-- the abandoned as lost), fills Big Mike's prey list and adds a screamer, so a solo night stays small.
	residents = {
		-- townsfolk a night by hero count: [h] for h heroes, the last entry past the end (1-3 -> 8, 4-6 -> 10, 7+ -> 12).
		-- A solo night (8) needs 4 rescues plus an escape to win; rules.spec checks every hero count can win.
		countByHeroes = { 8, 8, 8, 10, 10, 10, 12 },
		-- ...never more than the distinct homes in the layout (one townsperson a house), and heroes + townsfolk never
		-- more than this: a player Big Mike's Sense highlights each of them, and Roblox draws at most 31 Highlights
		maxPeople = 31,
		-- a night with this many townsfolk or more is a big town: specials.bigTownCount specials (else
		-- specials.count) and a hero may lead bigTownFollowers at once (else hero.maxFollowers). A solo hero always
		-- leads bigTownFollowers: alone they need 4 of 8, and two trips of two would leave no follower to lose.
		bigTownAt = 10,
		bigTownFollowers = 3,
		walkSpeed = 10,
		followSpeed = 15, -- keeps up with a walking hero, not a sprinting one
		panicSpeed = 18,
		sightRange = 55, -- spots Big Mike this far in the light...
		shadowSightRange = 22, -- ...but only this far when he's in the shadows or stalking
		alarmPerSighting = 10, -- a scream raises the police alarm this much...
		sightingCooldown = 15, -- ...each townsperson screams (a ping and a toast for every hero) at most this often...
		-- ...and the alarm counts one scream at most this often, town-wide: a bigger town has more screamers, never
		-- an earlier police
		screamAlarmCooldown = 6,
		alarmPerCatch = 5, -- Big Mike catches a townsperson
		fleeSeconds = 6,
		-- a townsperson in a stalking player Big Mike's view fills Dread at this fraction of a hero (killer.dreadPerSecond)
		dreadWeight = 0.5,
	},

	-- Ambient townsfolk (owner: AmbientService): atmosphere only. Trick-or-treater groups walking sidewalk loops
	-- (MapBuilder layout.ambientRoutes) and porch hosts holding a candy bowl at lit houses (layout.porchSpots). Built
	-- once per server; never rescuable or hunted, no prompts, no alarm, no Candy, not in the winner tally.
	ambient = {
		groups = 3, -- trick-or-treater groups...
		groupSize = { 2, 3 }, -- ...of this many kids (inclusive range)
		hosts = 4, -- porch hosts
		kidHeight = { 0.68, 0.78 }, -- HeightScale range of a kid (a grown-up townsperson is 0.92-1.04)
		walkSpeed = 7, -- a trick-or-treat dawdle (heroes walk 12)
		runSpeed = 16, -- running from Big Mike
		spacing = 2.6, -- studs between kids walking in a loose line
		catchUp = 10, -- a kid this far from their place in the line runs to catch up (a corner swings it ~8)
		unstickHop = 6, -- a kid wedged 3 s skips this far at most towards where they should be
		tickSeconds = 0.5, -- 2 Hz: Humanoid:MoveTo along the route, no pathfinding
		-- a Big Mike (AI or player) they SEE this close (nothing solid between: the townsfolk's rule) makes them run
		-- and fade out, or only this close while he stalks or stands in the shadows...
		fleeRange = 30,
		stealthFleeRange = 12,
		fadeSeconds = 1.5,
		returnSeconds = 45, -- ...and come back this much later...
		returnClear = 60, -- ...at a route point (a host: their porch) at least this far from every Big Mike
	},

	police = {
		alarmPerCall = 30,
		callHoldSeconds = 3,
		dispatchSeconds = 40, -- alarm full -> police arrive after this
	},

	-- Dr. Theo Ashby (owner: AshbyService; pure rules in Rules.sedationStep / dartHits / ashbyPick, Lune spec
	-- ashby.spec.luau). The retired town doctor who has studied the Big Mike legend for years. Two emergency radios
	-- (MapBuilder layout.radioSpots) come online radioDelay into the Hunt; a hero who calls on one brings the
	-- earliest-caught hero back into town as Ashby, with a tranquilizer pistol. Darts and his steady presence fill
	-- Big Mike's sedation meter; full meter + a stunned Big Mike = Ashby can sedate him and end the night for the heroes.
	ashby = {
		radioDelay = 150, -- seconds into the Hunt before the radios come online
		callHoldSeconds = 5, -- a hero holds E this long to call (noisy: Big Mike hears it like a phone call)
		wreckHoldSeconds = 2, -- a player Big Mike holds this long to wreck a radio...
		wreckSeconds = 60, -- ...and it stays offline this long (the AI ignores radios)
		radioPingSeconds = 25, -- heroes' map and world marker on each radio when it comes online
		reachRange = 14, -- as a phone
		returnShield = 2.5, -- no hit lands on Ashby this long after he arrives (as a Second Chance)
		darts = 8,
		dartRange = 70,
		dartCooldown = 1.2,
		dartStun = 2, -- seconds a dart freezes Big Mike (a bat or a pan: killer.stunSeconds)
		dartAngle = 35, -- the aim may be at most this far (degrees, flat) off the way Ashby's body faces
		dartRadius = 4, -- Big Mike's body counts as hit within this many studs of the aim ray
		sedationMax = 100,
		nearRate = 10, -- sedation per second while Ashby is this close to Big Mike with nothing solid between...
		nearRange = 20,
		perDart = 20, -- ...per dart that hits...
		decay = 4, -- ...and it wears off this fast otherwise
		sedateHoldSeconds = 3, -- the Sedate prompt (Ashby only, on a stunned Big Mike with a full meter)...
		sedateRange = 12, -- ...from this far (the giant's root rides ~6.6 studs up)
		sedateBonus = 40, -- Candy for the Ashby who sedates him
	},

	-- The blackout (owner: PowerService; docs/V4-PLAN.md Track E). Every electric map light (attribute Powered)
	-- belongs to the sector of its nearest fuse box (MapBuilder layout.fuseBoxes). Partway into the Hunt every sector
	-- goes dark; a hero carrying a Fuse fixes a box to bring its sector back.
	blackout = {
		atMin = 100, -- seconds into the Hunt the power dies: a random time between these
		atMax = 140,
		fuses = 4, -- Fuses laid at free item spots when the power dies (one spare for 3 boxes)
		fixSeconds = 4, -- hold E at a box with a Fuse
		reachRange = 12,
		pingSeconds = 20, -- heroes' map and world markers on the blown boxes
	},

	-- Distractions (owner: DistractionService; Track F): car alarms and firecrackers that lure Big Mike away.
	distract = {
		alarmHold = 0.6, -- hold E at a parked car to set its alarm off (once per car per night)
		alarmSeconds = 9,
		alarmRadius = 130, -- an AI Big Mike this close comes to look
		firecrackers = 3, -- bundles laid at free item spots each night...
		perBundle = 2, -- ...of this many throws each
		throwRange = 45, -- studs from where the guard vouches the thrower is
		throwAngle = 60, -- degrees: the aim may be at most this far (flat) off the way the hero faces
		fuse = 1.2, -- seconds from landing to the bang
		bangRadius = 110,
		reachRange = 10,
	},

	-- The tractor escape (owner: TractorService; Track G): a second way out, through the west hedge.
	tractor = {
		cans = 3, -- Gas Cans to fill it...
		spareCans = 1, -- ...and this many more laid at free item spots (a can is lost with a caught carrier)
		carryFactor = 0.8, -- a hero carrying a can walks this much slower and can't sprint
		pourSeconds = 3,
		startSeconds = 5,
		reachRange = 12,
		driveSeconds = 4, -- the tractor ploughs through the hedge over this long...
		driveDistance = 30, -- ...this far west (from the field's edge out into the exit lane)
		noiseRadius = 160, -- its engine: an AI Big Mike this close comes to look
		pingSeconds = 25,
	},

	items = {
		weapons = { "Bat", "Pan" },
		weaponUses = { Bat = 2, Pan = 1 },
		weaponRange = 8,
		weaponCooldown = 1,
		medkits = 3,
		healSeconds = 3,
		extraWeapons = 1, -- weapons spawned = heroes + this (max 6)
	},

	objectives = {
		candyCount = 40,
	},

	-- Special townsfolk (owner: ResidentService; pure rules in Shared.SpecialsLogic). Each night `count` of the
	-- townsfolk (Rules.residentsFor) are specials with a perk while they follow a hero; a big town
	-- (residents.bigTownAt or more) has `bigTownCount` (Rules.specialsFor). Model attribute Special = the role key; the
	-- town map shows them with a gold star + role. Role keys are one capitalised word (the map and nameplate show them
	-- upper-cased). The nameplate's role line and the model attributes Perk / PerkReady say whether the perk is ready.
	specials = {
		count = 2,
		bigTownCount = 3,
		roles = {
			Sheriff = { name = "Sheriff Dale", perk = "Stuns Big Mike once if he comes close" },
			Nurse = { name = "Nurse Ivy", perk = "Patches up the hero she follows when they're hurt" },
			Mayor = { name = "Mayor Pruitt", perk = "Rescue him and the police come running (+50 alarm)" },
		},
		-- the Sheriff follows ~6 studs behind his hero, and Big Mike's reach is attackRange (9): 6 + 9 = 15, plus margin
		-- for the 0.2 s tick, so the Sheriff fires before Big Mike can slash the hero he follows
		sheriffStunRange = 17,
		nurseHealEvery = 20, -- at most one heal this often...
		nurseHealDelay = 3, -- ...after her hero has been wounded and close by this long (she patches, not instantly)
		nurseHealRange = 16, -- studs from her hero
		mayorAlarm = 50, -- keep the "+50 alarm" in the Mayor's perk text in step (the Lune spec checks it)
	},

	-- Town map (owner: TownMap client). Big Mike's map shows the town but never where people are.
	map = {
		toggleKey = "M",
		minimapSize = 170, -- px
		minimapRange = 120, -- studs shown across the minimap
		killerSeesTownsfolk = false,
	},

	-- Shop and Robux (owner: ShopService / PurchaseService / ShopUi). Catalog items live in Shared.Catalog,
	-- Robux products and passes in Shared.Config.Products (ids 0 until created on staging).
	shop = {
		vipCandyBonus = 0.25, -- +25% Candy with the VIP pass
		doubleCandy = 2, -- the 2x Candy pass multiplier
		secondChanceLastSeconds = 60, -- no Second Chance in the last minute of a night...
		secondChanceOfferSeconds = 8, -- ...and the offer stays up this long after you're caught
		secondChanceGraceSeconds = 3, -- a tap right at the end of the countdown still counts (network lag)
		secondChancePromptHold = 30, -- max seconds a caught last hero's open Robux prompt holds the night open
		secondChanceRefundCandy = 150, -- paid, but the revive couldn't happen (night ended): Candy instead
	},

	rewards = {
		escape = 25,
		rescue = 10,
		rescueSpecial = 30, -- a special townsperson (see specials)
		call = 5,
		stun = 5,
		candy = 1,
		killerHeroCatch = 8,
		killerResidentCatch = 4,
		killerSpecialCatch = 10,
		win = 10,
		fix = 10, -- a fuse box brought back (v4)
		fuel = 5, -- a gas can poured into the tractor (v4)
		tractorStart = 10, -- the tractor started (v4)
	},

	-- Sound ids (rbxassetid://...). An empty id is skipped; ids that fail to load are dropped on the client.
	-- All from Roblox's licensed Creator Store libraries (APM Music, Pro Sound Effects, DistroKid official), each
	-- load-audited in Studio on 2026-10-12. cut = stop a one-shot after this many seconds.
	sounds = {
		heartbeat = { id = "rbxassetid://9043365842", volume = 0.9, looped = true }, -- APM "Heartbeat 02 96BPM"
		chase = { id = "rbxassetid://71374905925238", volume = 0.45, looped = true }, -- "The Chase Protocol"
		ambience = { id = "rbxassetid://138890398994853", volume = 0.3, looped = true }, -- "Horror Cinematic Dark..."
		sting = { id = "rbxassetid://1846887425", volume = 1, looped = false }, -- APM "Evil Mind 9" (caught)
		scream = { id = "rbxassetid://9114397739", volume = 0.6, looped = false, cut = 3 }, -- PSE "Female Scream"
		siren = { id = "rbxassetid://9117810961", volume = 0.7, looped = false }, -- PSE "Police Siren..."
		hit = { id = "rbxassetid://9038129814", volume = 0.8, looped = false, cut = 2.5 }, -- APM "End Stab"
		escape = { id = "rbxassetid://1846011760", volume = 0.8, looped = false, cut = 5 }, -- APM "Progress Award 2"
		-- 3D sounds on Big Mike's body (Fear.luau puts them on each killer's root; heard up to `rolloff` studs away).
		-- speed = playback speed: pitched down, they sound like a giant. All PSE, load-audited in Studio 2026-10-12.
		-- PSE "Foot Stomp 1 (SFX)", one stomp per stride
		footstep = { id = "rbxassetid://9114523161", volume = 1.6, looped = false, speed = 0.62, rolloff = 75 },
		-- PSE "Creature Growls Lion Deep Guttural Rumbling (SFX)"
		growl = { id = "rbxassetid://9125469893", volume = 0.9, looped = true, speed = 0.8, rolloff = 55 },
		-- PSE "Creature Mix Weird Deep Monster Breathing 1 (SFX)"
		breath = { id = "rbxassetid://9113983944", volume = 0.8, looped = true, speed = 0.9, rolloff = 24 },
		-- v4 (docs/V4-PLAN.md), each load-audited in Studio 2026-11-02 (ContentProvider: Success, length checked).
		-- APM "Music Box Lullaby": a 3D loop on Big Mike while he stalks, heard only up close
		lullaby = { id = "rbxassetid://9047785119", volume = 0.7, looped = true, speed = 0.82, rolloff = 26 },
		-- PSE "Creature Mix Giant Crab Monster Roar Growl 1 (SFX)": his Roar (3D) and the catch roar (town-wide)
		roar = { id = "rbxassetid://9113980319", volume = 1.4, looped = false, speed = 0.72, rolloff = 140 },
		catchRoar = { id = "rbxassetid://9113980319", volume = 0.55, looped = false, speed = 0.6 },
		-- PSE "Car Alarm Exterior Van Yelp Alarm 2 Takes 2 (SFX)", cut to the alarm's length
		carAlarm = { id = "rbxassetid://9113719335", volume = 0.9, looped = false, cut = 9, rolloff = 140 },
		-- PSE "Explosion Oxyacetylene Gas 1 (SFX)", pitched up and cut short: the firecracker's bang
		firecracker = {
			id = "rbxassetid://9114361763",
			volume = 1.1,
			looped = false,
			speed = 1.35,
			cut = 1.6,
			rolloff = 160,
		},
		-- DistroKid "Static Noise TV Horror": phones and radios crackle as Big Mike nears, and his stare
		static = { id = "rbxassetid://133315589251772", volume = 0.35, looped = true },
		-- PSE "Lightning Flashes Quick Electrical Bursts 55 (SFX)", pitched down: the town's power blowing
		powerDown = { id = "rbxassetid://9116279561", volume = 0.9, looped = false, speed = 0.55 },
		-- PSE "Gas Powered Cart 1 (SFX)" (a utility vehicle's engine): the old tractor starting and driving
		tractor = { id = "rbxassetid://9112786418", volume = 1.0, looped = false, cut = 7, rolloff = 160 },
	},
}

return Config
