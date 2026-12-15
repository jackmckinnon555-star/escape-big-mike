--!strict
-- Net: the single list of remotes. The server creates them (RemoteGate); the client waits for them.
-- Every client->server remote is validated and rate-limited on the server. Never trust arguments.

local Net = {}

Net.FOLDER = "Remotes"
Net.ROUND_INFO = "RoundInfo" -- Folder in ReplicatedStorage; its attributes are the round state
Net.KILLER_TAG = "BigMike" -- CollectionService tag on every Big Mike (AI rig or player character)
Net.RESIDENT_TAG = "Resident" -- CollectionService tag on every townsperson NPC

-- client -> server (RemoteEvent)
Net.ToggleFlashlight = "ToggleFlashlight" -- ()
Net.LeaveHiding = "LeaveHiding" -- ()
Net.SetWantKiller = "SetWantKiller" -- (on: boolean)
Net.KillerAttack = "KillerAttack" -- ()
Net.KillerStalk = "KillerStalk" -- (on: boolean)
Net.KillerSense = "KillerSense" -- ()
Net.GroupJoinHint = "GroupJoinHint" -- (statusName: string)  group-bonus template: a hint, never a grant
Net.RejoinRequest = "RejoinRequest" -- ()  group-bonus template: rejoin to switch the bonus on
Net.PromptProduct = "PromptProduct" -- (productKey: string)  Robux developer product (Shared.Config.Products)
Net.PromptPass = "PromptPass" -- (passKey: string)  Robux game pass
Net.ShopBuy = "ShopBuy" -- (itemId: string)  buy a Candy item from Shared.Catalog
Net.ShopEquip = "ShopEquip" -- (itemId: string)  equip an owned (or default) item
Net.DeclineSecondChance = "DeclineSecondChance" -- ()  "No thanks" on the Second Chance popup (ends the round hold)
Net.AshbyFire = "AshbyFire" -- (aim: Vector3)  Dr. Ashby fires his tranquilizer pistol at a world point
Net.ThrowFirecracker = "ThrowFirecracker" -- (aim: Vector3)  throw the carried firecracker at a world point
Net.KillerLightsOut = "KillerLightsOut" -- ()  Big Mike kills the electric lights around him
Net.KillerRoar = "KillerRoar" -- ()  Big Mike roars

-- server -> client (RemoteEvent)
Net.Notify = "Notify" -- (text: string, kind: string?)  kinds: info, good, bad, alarm, scream, police, hit, refused (Catalog.REFUSED)
Net.Caught = "Caught" -- (killer: Model?)  jumpscare for the caught player
Net.Hit = "Hit" -- ()  you were wounded
Net.Escaped = "Escaped" -- (reward: number)
Net.RoundResults = "RoundResults" -- (summary: { winner, rows = { { name, role, outcome } }, rescued, lost, ... })
Net.Ping = "Ping" -- (position: Vector3, label: string, seconds: number)  a world marker
Net.SenseResult = "SenseResult" -- ({ Model })  characters/NPCs Big Mike senses (highlight briefly)
Net.ReviveOffer = "ReviveOffer" -- (seconds: number)  you were caught: offer the Second Chance product
-- (key: string, where: Vector3 | BasePart)  a 3D one-shot from Config.sounds every client plays there: a car alarm,
-- a firecracker's bang, Big Mike's roar, the tractor's engine, the town's power blowing (where = nil: 2D, everywhere)
Net.WorldSound = "WorldSound"
-- (pos: Vector3, seconds: number)  a hero was staggered by Big Mike's roar: shake their camera
Net.Roared = "Roared"

Net.ClientToServer = {
	Net.ToggleFlashlight,
	Net.LeaveHiding,
	Net.SetWantKiller,
	Net.KillerAttack,
	Net.KillerStalk,
	Net.KillerSense,
	Net.GroupJoinHint,
	Net.RejoinRequest,
	Net.PromptProduct,
	Net.PromptPass,
	Net.ShopBuy,
	Net.ShopEquip,
	Net.DeclineSecondChance,
	Net.AshbyFire,
	Net.ThrowFirecracker,
	Net.KillerLightsOut,
	Net.KillerRoar,
}
Net.ServerToClient = {
	Net.Notify,
	Net.Caught,
	Net.Hit,
	Net.Escaped,
	Net.RoundResults,
	Net.Ping,
	Net.SenseResult,
	Net.ReviveOffer,
	Net.WorldSound,
	Net.Roared,
}

-- RoundInfo attributes (server-written): State ("Waiting" | "Intermission" | "HeadStart" | "Hunt" | "Results"),
-- EndsAt (Workspace:GetServerTimeNow() seconds), Message, Alarm (0-100), PoliceAt (server time, 0 = not dispatched),
-- PoliceHere, Rescued, Lost, ResidentsTotal, Alive, KillerName, RoundId, Radio ("" before the Hunt | "dark" | "online" |
-- "called"; AshbyService), AshbyName (the player who returned as Dr. Ashby tonight, "" = nobody yet).
-- v4: PowerOut (the blackout is on), PowerFixed / PowerBoxes (fuse boxes fixed / in town; PowerService),
-- TractorFuel / TractorNeed (gas cans poured / needed), TractorRunning, TractorGone (it broke through the hedge;
-- TractorService).
-- Player attributes (server-written): Role ("Lobby" | "Hero" | "Killer" | "Caught" | "Escaped"), WantKiller,
-- Health, Hidden, HidePeek (CFrame), Flashlight, Followers, Dread, DreadTier, Stalking, Stunned, SenseReadyAt,
-- Ashby (true while this hero is Dr. Theo Ashby), Sedation (a player Big Mike's meter, 0-100).
-- v4: Carrying (a hero holds a gas can: no sprint), StaggerUntil (server time a roar's stagger ends),
-- LightsOutReadyAt / RoarReadyAt (a player Big Mike's cooldowns, server time).
-- Tool attributes: Kind ("Bat" | "Pan" | "Medkit" | "Tranq" | "Fuse" | "Firecracker" | "GasCan"), Uses (hits / darts /
-- throws left).
-- Radio model attributes (AshbyService): State ("dark" | "online" | "wrecked" | "called"), BackAt (server time a
-- wrecked radio comes back).
-- Shop attributes (ShopService / PurchaseService): OwnedItems (comma-separated item ids), EquippedKillerSkin,
-- EquippedFlashlight, EquippedTrail (catalog item ids, e.g. "skin.Bone"), Owns<PassKey> (bool), RoundCandy (candy earned
-- this night).
-- Killer model attributes: State (AI only), TargetUserId (AI only), Stalking, Stunned, Skin, SwingAt (server time) +
-- SwingFor (seconds): a sickle swing that every client draws (client/KillerSwing), Sedation (0-100, AshbyService).
-- Townsperson model attributes (ResidentService; read by the town map): DisplayName, State ("Home" | "Following" |
-- "Fleeing" | "Rescued" | "Caught"), LeaderUserId (0 = none), Special ("" or a Config.specials.roles key).
-- Townsperson specials also carry Perk (the perk's state, e.g. "FREEZE READY") and PerkReady (boolean).
-- ProximityPrompt attribute "For" = "Hero" | "Killer" | "Ashby" (the client shows a prompt only to that role; "Ashby" =
-- a hero who is Dr. Ashby) and
-- "Active" = false hides it for everyone (the server never toggles Enabled on role prompts). Wardrobe prompts also
-- carry "ReachAt" (Vector3, the wardrobe's front) and "ReachExit" (CFrame): what HideService measures reach from, so
-- the client hides a prompt the server would refuse through a wall (client/Prompts mirrors Lib/Nav.reachable).

return Net
