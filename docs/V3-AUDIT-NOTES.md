# v3 audit notes (workflow wf_3db6bbb4-9cf, 2026-10-21): map and townsfolk coupling points, risks and numbers

MAP COUPLING POINTS:
- Config.guard.town box `{minX=-186, maxX=186, minZ=-262, maxZ=180, gateZ=-183}`, enforced by Rules.offLimits in HeroService.guard :: Heroes and Big Mike outside this rectangle, or past gateZ before the police arrive, are snapped back. Spectators inside it are sent to the lobby. Any district or street beyond ±186 or north of the gate needs the box changed, and the box must still exclude the lobby (z > 180). [src/shared/Config/init.luau:65-68; src/shared/Rules.luau:261-279; src/server/Services/HeroService.luau:556-563,593-599]
- guard.spec hard-coded coordinates :: Several checks assume the current box:
- 'lobby outside the town' at x 300
- 'hero out of town' at x 200
- Killer at x -190
- hero spawns in z 128..138
- lobby spawn 238 > maxZ
- escape zone -228±22 beyond the gate
- the gate at -182.2/-184

Widening the box east or west past 200 fails the Lune gate. [tests/lune/guard.spec.luau:363-395]
- Height bands: guard.rootY (Hero 2..9.5, Killer 5..13) and killerMaxRise 6 :: Nothing a hero or the giant must stand on may be more than about 6 studs above the street. That rules out porches with steps, stages, hills or upper floors unless both bands and the rise rule are retuned. Otherwise range checks and blows clamp heights wrongly, and the guard snaps Big Mike back. [src/shared/Config/init.luau:56-64; src/server/Services/HeroService.luau:148-150,593-599; tests/lune/guard.spec.luau:291-295,399-400]
- HeroService.ResetAll treats z > 186 as 'already in the lobby' :: Players at z ≥ 186 are not respawned at round end. Any town content south of z 186 (or the lobby moving) would leave players stranded in town. [src/server/Services/HeroService.luau:428-429]
- Lobby anchors :: These must stay together:
- Layout lobbySpawn (0,3.5,238)
- the project's LobbySpawn SpawnLocation (0,0.25,238)
- place_lint's rule 'LobbySpawn z > 190'
- lobby hedges at z 186..286
- the spectator snap target

Moving the lobby means editing all of them. [src/server/World/MapBuilder.luau:312-316,774; default.project.json:53-69; tools/place_lint.luau:50-55; src/server/Services/HeroService.luau:562]
- Gate geometry vs gateZ, gateFront, the gate patrol node and the town-map fallback :: These all assume the gate at z -183:
- buildGate (pillars x ±18, hinges x ±16)
- Config.guard.town.gateZ
- layout.gateFront (0,0,-176), a NavAudit target
- the patrol node (0,0,-165)
- the ROAD CLOSED sign
- TownMapGeo GATE_FALLBACK
- ObjectiveService.poseGate, which swings the hinge models

Moving the gate or widening the north street means changing all of them. [src/server/World/MapBuilder.luau:180-249,739,750-758,786; src/shared/Config/init.luau:68; src/client/TownMapGeo.luau:35; src/server/Services/ObjectiveService.luau:38-55]
- Escape zone, written in two places in MapBuilder plus a client fallback :: The ZoneCenter/ZoneSize attributes on EscapeRoad and layout.escape must match (the comment says so). Escapes are decided from layout.escape; ResidentService escorts a follower out within 24 studs of it; and the town map and guide read the attributes. TownMapGeo EXIT_FALLBACK repeats the numbers. [src/server/World/MapBuilder.luau:274-278,784; src/server/Services/ObjectiveService.luau:100-103; src/server/Services/ResidentService.luau:156-158,706-723; src/client/TownMapGeo.luau:34]
- Rescue zone (ambulance), written in two places plus a client fallback, near the hero spawns :: buildRescue's attributes and its returned zone must match. ResidentService rescues followers inside it. NavAudit targets the zone 8 studs north of its centre. TownMapGeo RESCUE_FALLBACK and AMBULANCE_OFFSET hard-code (0,6,165) and (0,0,170). The patrol lane stops at z 150 to stay off the ambulance; hero spawns sit 27+ studs north of it. [src/server/World/MapBuilder.luau:252-272,452-454,763-769; src/server/Services/ResidentService.luau:721; src/server/Lib/NavAudit.luau:79-81; src/client/TownMapGeo.luau:32-33,337-345]
- Layout tables built in MapBuilder.build: patrol, closets, itemSpots, phoneSpots, residentSpots, candySpots, tour, killerSpawns :: New buildings and areas only take part in the game if MapBuilder adds them to these tables at build time. Services copy them once at Init:
- HideService and ItemService copy layout.closets and itemSpots.
- ObjectiveService copies phoneSpots and candySpots.
- ResidentService copies residentSpots and patrol.

House.build and House.shed return these fields, so reusing them wires things automatically. A new building type must return the same fields. [src/server/World/MapBuilder.luau:33-51,497-531,727-739,772-790; src/server/World/House.luau:32-42,388-393]
- Patrol nodes are reused for 4 different jobs :: Every patrol node must be ground level (y 0), walkable by the giant, and sensibly spread, because it is used for:
- AI patrol choice (pickPatrol);
- stalk teleports, which need a node 50..95 studs from a hero and hidden from all heroes;
- the paid-revive fallback spawn (farthest node from Big Mike);
- townsperson flee goals.

A new district without nodes is never patrolled, fled to or stalked in. [src/server/Services/KillerService.luau:122-189,227-236; src/server/Services/HeroService.luau:352-376; src/server/Services/ResidentService.luau:617-630]
- Wardrobes / hiding spots registry :: - HideService takes layout.closets at Init and connects their prompts in Start, so a closet made later is never usable. Every hide spot must be created with Props.closet so it gets ReachAt/ReachExit, the For/Active attributes and a 'Wardrobe' model name.
- The client Prompts and the server furniture lists find wardrobes by that model name.
- The Search check needs Big Mike within 12 flat studs of `front` (3.5 studs out from the door), with |dy| ≤ 12, from the door side. NavAudit checks every front with reach 4.
- The walk tour should include it. [src/server/Services/HideService.luau:53-62,121-149,177-194; src/server/World/Props.luau:343-407; src/server/Services/MapService.luau:44-49; src/client/Prompts.luau:124-128; src/shared/Config/init.luau:93; src/server/Lib/NavAudit.luau:63-65]
- Prompt reach: ReachAt/ReachExit plus the low-ray furniture whitelist :: Prompts must work the same on server and client:
- The server checks phone and item prompts with Near(player, at, 14) and Nav.reachable, ignoring Furniture.
- Wardrobes use the ReachAt `front` and the ReachExit door-side rule.
- The client hides any prompt the server would refuse, using the same ray.

Any new surface that holds a phone or item must be inside a Model named exactly 'Furniture', or the ray at about y 3 hits it and the prompt goes dead. [src/server/Services/ObjectiveService.luau:144-148; src/server/Services/ItemService.luau:158-162; src/client/Prompts.luau:33-95; src/shared/Net.luau:67-70]
- Item spawn list :: - ItemService picks min(6, heroes + 1) weapons plus 3 medkits from layout.itemSpots, at most one per `house` key (Rules.pickSpots).
- New spots need a distinct house key to spread items; sheds use 101..104.
- Item CFrames sit on surfaces: y 0.1 for floors, 3.4 for table tops.
- NavAudit checks each item spot with reach 7. [src/server/Services/ItemService.luau:177-189; src/shared/Rules.luau:288-327; src/shared/Config/init.luau:152-160; src/server/World/MapBuilder.luau:505-507,729; src/server/Lib/NavAudit.luau:70-72]
- Phone list :: - Phones exist only where a house has `lit` (the side-table CFrame), and EVERY phone spawns every round.
- Each call adds +30 alarm, so more phones make the police arrive sooner (balance).
- The map shows phone markers by reading Round.Objectives 'Phone' models.
- NavAudit checks each phone with reach 7.
- The lit rule `idx%4~=2` decides which houses have phones. [src/server/World/House.luau:338-339; src/server/World/MapBuilder.luau:481,508-510; src/server/Services/ObjectiveService.luau:135-176,197-207; src/shared/Config/init.luau:146-150; src/client/TownMap.luau:264-282]
- Resident homes and civilian count :: More civilians means changing several things together:
- residentSpots: floor CFrames, 2 per non-big house, picked one per house first.
- Config.residents.count (6), which specials.spec ties to specials.count (2).
- NAMES (12), which repeat beyond that.
- The winner rule counts abandoned townsfolk as lost, so balance shifts.
- Each extra townsperson is another R15 rig plus a nav agent ticking on the server.
- The README and GDD say '6 townsfolk'. [src/server/World/House.luau:340-343; src/server/World/MapBuilder.luau:511-515; src/shared/Config/init.luau:134-144,170-171; src/server/Services/ResidentService.luau:56-69,785-825; tests/lune/specials.spec.luau:27-29; README.md:20-28; docs/GDD.md:38]
- NavAudit reachability and walk-test tour (giant agent radius 2.5, height 12.5) :: Every new patrol node, wardrobe front, phone, item, resident spot and hero spawn becomes a NavAudit target, pathed from killerSpawns[1] in Big Mike's house. The rooms of new buildings must add `tour` stops for the physical walk test. After any layout change, run TestHooks 'navAudit' (0 unreachable) and its walk mode (0 stalls), then update the README's '206 spots / 153 stops'. [src/server/Lib/NavAudit.luau:55-146,158-230; src/shared/Config/init.luau:128-131; README.md:131-136]
- Furniture / Wardrobe name contract (Nav.setFurniture) :: MapService collects Models named 'Furniture' or 'Wardrobe' anywhere under Map. Blows (Nav.reach) and prompt reach pass through them; walls still block. New furniture models that use other names would stop slashes, stuns and prompts across a room. [src/server/Services/MapService.luau:44-49,83-87; src/server/Lib/Nav.luau:188-225; src/client/Prompts.luau:124-145]
- Map lights affect stealth (MapService.IsLit) :: Every PointLight or SpotLight under Map at boot becomes a lit zone (range x 0.75). There, townsfolk spot Big Mike at 55 studs instead of 22. Decorating with lights erodes the light-vs-shadow pillar. Lights created after MapService.Init are ignored. [src/server/Services/MapService.luau:51-81; src/server/Services/ResidentService.luau:586-599; docs/GDD.md:12-13]
- Client town map: folder and name conventions (TownMapGeo) and styles :: Content shows on the map only if it follows these conventions:
- Buildings go in Map.Houses as Models.
- Roads go in Map.Streets (Asphalt). Any non-road part there is drawn as sidewalk.
- Areas go in Map.Areas as Models whose props are DIRECT children; nested folders are skipped.
- Cars and street lamps go in Map.Dressing.
- New sheds need a name in SHEDS, or 3+ walls 6+ tall.
- New area names need AREA_NAMES and AREA_TINT entries, otherwise they get caps and a default grey.
- A far-flung prop inflates its area's tint box.
- A new top-level folder is invisible to the map. [src/client/TownMapGeo.luau:37-40,114-121,149-259; src/client/TownMapLogic.luau:36-57; src/client/TownMapDraw.luau:39-64]
- Town-map bounds and aspect, plus its Lune spec :: Bounds are computed from what is drawn. If those reads fail, the fallback is the hard-coded -186..186 / -262..186. Content outside the hedge changes the map's aspect and the minimap's coverage (minimapRange 120). townmap.spec's TOWN aspect `(372+12)/(448+12)` and its comment should be updated (it is only an input). Its areaLabel checks should get any new area names. [src/client/TownMapGeo.luau:354-380; tests/lune/townmap.spec.luau:47-51,276-318; src/shared/Config/init.luau:187-192]
- Seeded RNG order (Random.new(1031)) shared by every builder :: Any new rng call inserted before existing ones reshuffles tree, tombstone and pumpkin positions, and house furniture colour. That can silently break giant paths. Use a separate Random for new content, or add the draws at the end, then re-run navAudit. [src/server/World/MapBuilder.luau:409; src/server/World/House.luau:179,319-322,335]
- Big Mike spawns and head start :: killerSpawns come from BigMikesHouse's front room (two AIs straddle the door). RoundService, KillerService and KillerPlayerService all use them, and NavAudit paths from killerSpawns[1]. Moving his house means checking the head-start freeze and the walk-out-the-door lane. [src/server/World/House.luau:380-384; src/server/World/MapBuilder.luau:522-525; src/server/Services/RoundService.luau:114; src/server/Services/KillerService.luau:455; src/server/Services/KillerPlayerService.luau:237]
- Hero spawns :: 12 fixed CFrames at z 128..138. RoundService cycles through them. A paid revive picks the one farthest from Big Mike, falling back to patrol nodes. guard.spec checks they lie inside the box. More players than spawns means doubling up on the same spot. [src/server/World/MapBuilder.luau:763-769; src/server/Services/RoundService.luau:126; src/server/Services/HeroService.luau:352-376; tests/lune/guard.spec.luau:392]
- Candy spots :: There are about 135 candidate points; 40 are spawned per round (Config.objectives.candyCount). Points must be at ground or floor level and outside props; one was moved off a street-light pole. More spots dilute candy unless candyCount rises. [src/server/World/MapBuilder.luau:459-464; src/server/World/House.luau:350-357; src/server/Services/ObjectiveService.luau:208-215; src/shared/Config/init.luau:162-164]
- Docs that state map facts :: Keep these in step:
- CONTRACTS-V2 'Map facts': box, zones, Map children, spawns, doorway sizes.
- README layout and NavAudit counts.
- The MapBuilder header diagram.
- GDD tuning table: townsfolk 6, alarm. [docs/CONTRACTS-V2.md:97-116; README.md:36-45,131-136; src/server/World/MapBuilder.luau:1-13; docs/GDD.md:27-39]

MAP RISKS:
- Another session is editing src/server/World/MapBuilder.luau and Props.luau right now (both rewritten at 07:31 during this audit; no git). Coordinate before implementing the expansion, re-read both files, and expect line numbers to keep moving.
- The in-flight sign fix sets `s.TextWrapped = true` after `TextScaled` (Props.luau:312-313). The factory skill says this clears TextScaled, which would leave the subtitle at TextSize 14 (tiny). Remove that line and verify `TextScaled`/`TextBounds` in Studio.
- The SAFE ZONE sign's two posts (MapBuilder.luau:264-265) stand about 0.6 studs in front of its text face and hide parts of 'Bring the townsfolk here'. This is the same bug the lobby fix addresses, and it is still unfixed. It may be the sign the owner meant, since it faces the hero spawn.
- Every new rng draw inserted before existing ones reshuffles the seeded woods, cemetery and pumpkins. That can break giant paths without warning, so re-run TestHooks navAudit and its walk mode after every layout change.
- More lights (lanterns, porch lights) make more of the town 'lit'. Townsfolk then spot Big Mike from 55 studs instead of 22, which weakens the stealth pillar. Each PointLight also costs every client (StreamingEnabled is off), and Flicker lights are animated per frame.
- Expanding past the current hedge breaks the guard.spec hard-coded points (x 200/300/-190). It also needs Config.guard.town, the lobby test in HeroService.ResetAll (z > 186), the TownMapGeo fallbacks and the townmap.spec aspect updated.
- Multi-storey buildings, stairs, stages or hills conflict with killerMaxRise 6 and the rootY bands, so Big Mike gets snapped back and blow heights are clamped wrong. Keep new content single-storey and flat, or retune the guard and its Lune spec together.
- Content placed in a new top-level folder, in nested folders inside an area, or as furniture not named 'Furniture' will be invisible on the town map or will block prompts and blows. Doorways under 12x14, gaps under about 9 studs, and low solid props outside LowProp will wedge the giant.
- Lowering window sills below 4.5 lets slashes, stuns and prompts pass through closed windows, because glass is CanQuery=false and the reach ray runs at about y 3.
- All 14 houses share one floor plan and identical furniture placement, and sheds are almost empty. This is a large part of the 'devoid of content' feel. Varying it changes the NavAudit lanes (a 5-stud furniture lane for the giant), so every furniture change needs the walk test.


RESIDENTS SUMMARY:
TOWNSFOLK / CIVILIANS slice (read-only). Paths below are relative to D:/Claude/rbx-games/escape-big-mike/.

How it works today: each night ResidentService builds Config.residents.count = 6 rescuable townsfolk. Each is a bare R15 HumanoidDescription NPC with a random skin, shirt and trouser colour and height, and a name from a 12-entry pool. They are placed in at most one per house from 26 indoor spots in 13 houses. 2 of the 6 are specials, drawn from exactly 3 roles (Sheriff, Nurse, Mayor), each with a Part-built costume and a gold nameplate. There are only 5 states: Home, Following, Fleeing, Rescued and Caught. There is no "Warned" or "Saved" state: warning someone puts them straight into Following, and "saved" is Rescued.

Every NPC ticks in one sequential 5 Hz loop. Several systems treat every townsperson as part of the night:
- AI Big Mike prey (preyList, via ResidentService.Hunted)
- player Big Mike slash, Sense and Dread targets
- the police alarm: +10 per scream on a 15 s cooldown per townsperson, +5 per catch
- the winner tally: anyone left in town at dawn counts as lost
- the HUD "SAVED x • LOST y • OF N" line and the town map markers (CollectionService tag "Resident")

Because of this, raising N changes balance, economy and alarm pace together. It does not just add bodies.

Recommendations:
- **(a) Rescuable count:** scale N with the number of heroes: 8 for 1-3 heroes, 10 for 4-7, 12 for 8 or more, never above 13 (the number of distinct houses). Put this in a new pure Rules.residentsFor with a Lune test, and pass the hero count from RoundService into SetupRound. Set specials to 2 at N=8 and 3 at N≥10. Raise maxFollowers to 3 at N≥10. Add a global scream-alarm cooldown of 6 s, and weight townsfolk at 0.5 in the player Big Mike's Dread. Add about 8 more names. Shorten the HUD line. Build the NPCs in parallel, and take pathfinding out of the sequential tick loop.
- **(b) Ambient civilians:** put them in a SEPARATE AmbientService. Give them no "Resident" tag, no State attribute, no prompt and no nameplate. Put them under Workspace.Round so sight, reach and prompt rays ignore them, and keep them out of Hunted() and targets(). Use plain MoveTo along the sidewalks with no pathfinding, a 2 Hz tick, and a flee-and-fade reaction within 35 studs of Big Mike with a 45 s respawn. Start with about 10: 3 groups of 2 trick-or-treaters plus 4 porch hosts. They should have no effect on the alarm, Candy or the winner.
- **(c) New specials:** add the role in Config, an OUTFITS costume, a perk hook in tickOne or rescue(), and a pure rule in SpecialsLogic. Fix the 3-role assumptions hard-coded in specials.spec, which will fail or crash otherwise.

About "abilities do not work for towns person": I found no code-level defect in the three perks. All of them fire only under narrow conditions, and nothing on screen shows whether a perk is ready, so they can easily look broken. Details are in the facts.

RESIDENT FACTS:
- Spawn count: Config.residents.count = 6 rescuable townsfolk per night. SetupRound picks the spots with Rules.pickSpots(spots, R.count, rand) and builds them one by one. The total that reaches the HUD is the number actually built ('made'), not R.count. [src/shared/Config/init.luau:134-135; src/server/Services/ResidentService.luau:785-825]
- Where they spawn (homes): Each non-Big-Mike house gives 2 resident spots at floor level: the front room near the side table, at(w/4-2, 0.1, -d/4-1), and the kitchen, at(-w/4-1, 0.1, d/4+1). There are 14 houses: Big Mike's (index 1), 10 on Maple Lane at x=±49, z∈{140,85,30,-70,-125}, and 3 on Elm. That makes 13 eligible houses and 26 spots. pickSpots shuffles, takes at most one spot per house while houses last, and only then reuses houses. N≤13 therefore means one townsperson per house. Sheds (crypt, barn, tool shed, cabin) hold no townsfolk. [src/server/World/House.luau:340-343; src/server/World/MapBuilder.luau:484-491,506-509; src/shared/Rules.luau:288-327]
- Phones vs homes: Only lit houses have a phone: lit = not big and idx%4~=2, so houses 2, 6, 10 and 14 are dark. That leaves 9 phones. Townsfolk placement ignores whether a house is lit. [src/server/World/MapBuilder.luau:476; src/server/World/House.luau:338-339]
- Appearance: build() makes a HumanoidDescription R15 through Players:CreateHumanoidModelFromDescriptionAsync, which yields once per NPC. Skin comes from 5 SKIN tones. A regular townsperson gets a random HSV torso and legs and HeightScale 0.92-1.04, with no hair, face or accessories. A special uses OUTFITS[role]: fixed torso and leg colours, a fixed height, and welded massless non-colliding costume Parts. Scripts are stripped from the model, Health is infinite, and FallingDown, Ragdoll and Seated are disabled. The root is server-owned. Idle and walk animations come from Nav.animate. [src/server/Services/ResidentService.luau:70-76,303-443,481-584]
- Names: There are 12 regular names (Mrs. Alvarez … Aunt Lou), shuffled per night and indexed with modulo, so names repeat only past 12 regulars. A special takes Config.specials.roles[key].name. The nameplate is a BillboardGui: a regular one is cream, 6x1.2, MaxDistance 60; a special's is gold, 7x1.9, MaxDistance 90, with a role line. [src/server/Services/ResidentService.luau:56-69,445-479,795-810]
- States: There are 5 states: Home, Following, Fleeing, Rescued and Caught. setState() is the only writer of the State and LeaderUserId attributes.
- Warn prompt: 'Warn', hold 0.5 s, client range 10. The server requires the hero's trusted position within 14 studs plus Nav.reachable, and refuses past maxFollowers. It sends Home or Fleeing straight to Following.
- A follower walks at followSpeed 15, or panicSpeed 18 for 4 s after seeing Big Mike. It stops within 6 studs, and goes Home in place if its hero gets more than 90 studs away or stops being a Hero.
- Home triggers Fleeing on a sighting: the townsperson runs to the farthest of 8 random patrol nodes for 6 s, then goes Home wherever it ends up.
- Rescued happens in the rescue zone (30x14x28 at 0,6,165), in the open exit zone, or within 24 studs (ESCAPE_TRAIL) behind a hero who just escaped.
- Caught: the NPC is anchored and fades out. [src/server/Services/ResidentService.luau:41,101-106,138-145,156-158,187-229,246-265,617-630,688-741; src/server/World/MapBuilder.luau:269-271; src/shared/Config/init.luau:35,134-144]
- Specials: Each night SpecialsLogic.assign makes min(count=2, #roles=3, N) townsfolk special, with random slots and roles and no repeats.
- Sheriff Dale: once a night, while Following, during Hunt, Big Mike not already stunned, flat distance ≤17 (sheriffStunRange), |dy|≤12, and Nav.reach line of sight. Calls KillerService.Stun for 3 s and notifies everyone 'FREEZE!'.
- Nurse Ivy: while Following, if her hero's Health is below 2 and the hero is within 16 studs (HeroService.Near) for 3 s straight, she calls HeroService.Heal, at most once every 20 s. The cooldown survives a re-warn.
- Mayor Pruitt: on rescue, AddAlarm(+50), unless the police are already dispatched or here, in which case only a toast.
- Rescue pays rescueSpecial 30 instead of 10. A player Big Mike catching a special earns killerSpecialCatch 10 instead of 4.
- The perks run from tickOne (Sheriff, Nurse) and rescue() (Mayor). Nothing on screen shows whether a perk is ready: the Sheriff's stunUsed and the Nurse's cooldown are server-side Lua fields only. This explains the 'abilities don't work' impression: the perks fire only in narrow windows and give no hint before they fire. [src/shared/SpecialsLogic.luau:51-68,115-162; src/server/Services/ResidentService.luau:174-185,201-203,632-686,750-754; src/shared/Config/init.luau:170-184,206-217]
- Round-start announcement: announce() waits up to 30 s for HeadStart or Hunt, then tells every hero, for example, 'Sheriff Dale and Nurse Ivy are somewhere in town. Find them on the map!' The text comes from SpecialsLogic.announce and handles any number of names. [src/server/Services/ResidentService.luau:757-783; src/shared/SpecialsLogic.luau:100-113]
- HUD counter: The hero panel townLabel shows `SAVED {Rescued} • LOST {Lost} • OF {ResidentsTotal}` plus ' • FOLLOWING YOU: n'. It is a TextScaled label 266x20 px: 0.7 of a 380 px panel. Rescued and Lost are RoundInfo attributes incremented by bump() in rescue() and Catch(). ResidentsTotal is set in SetupRound. The HUD's LOST does NOT include townsfolk abandoned at dawn; the results card does (RoundService adds #Hunted()). The results line reads 'Townsfolk saved X, lost Y • Heroes escaped…'. The town map key shows '{inTown} in town • saved • lost' and lists the specials. [src/client/Hud.luau:158-163,604-629,319; src/server/Services/ResidentService.luau:96-98,192,219,820-822; src/client/TownMap.luau:223-262,306-317; src/client/Ui.luau:61-73]
- Map markers: TownMap reads every CollectionService 'Resident'-tagged model every 0.1 s (TICK). TownMapLogic.townsperson turns its attributes into marker data. Rescued and Caught markers are hidden. Specials show as gold stars titled 'ROLE - Name'. Big Mike's map never shows townsfolk (Config.map.killerSeesTownsfolk=false). [src/client/TownMap.luau:40,223-262; src/client/TownMapLogic.luau:63-69,85-122; src/shared/Net.luau:10; src/shared/Config/init.luau:191]
- Candy per rescue / economy: A rescue pays rewards.rescue 10 (a special pays 30) to the leading hero, through AddCandy. The multipliers are VIP 1.25, 2x Candy 2 and group 1.1, so at most ×2.75. Most rescue Candy a night can pay out:
- N=6 with 2 specials: 4×10 + 2×30 = 100.
- N=8 with 2 specials: 120 (+20%).
- N=10 with 3 specials: 160 (+60%).
- N=12 with 3 specials: 180 (+80%).
Other income per night: 40 candy pickups ×1, 9 phones × call 5 = 45 (calls still pay after dispatch), escape 25, stun 5. A solo hero's maximum is about 210 now and 230 at N=8. Big Mike's catch Candy: resident 4, special 10, so his most from townsfolk is 36 now, 66 at N=12, plus +8 per hero and +10 for a win. Shop context: masks cost 1,500 / 3,000 / 5,000; Candy packs are 500, 1,500 and 5,000 for 49, 129 and 349 Robux. [src/server/Services/ResidentService.luau:193-198; src/shared/SpecialsLogic.luau:75-78; src/server/Services/HeroService.luau:209-228; src/server/Services/KillerPlayerService.luau:278-298; src/server/Services/ObjectiveService.luau:155-160,213-215; src/shared/Config/init.luau:162-164,206-217; README.md:47-61]
- Police alarm math: Alarm runs 0-100. Each phone pays +30 and works once (9 phones; 4 calls are enough: 30×4 ≥ 100). A scream is +10 (alarmPerSighting), with a 15 s cooldown PER townsperson and no global cooldown. A townsperson caught is +5 (hard-coded literal). The Mayor's rescue is +50. AddAlarm does nothing once the police are dispatched. At 100 the police are dispatched and arrive 40 s later; the gate opens and the clock is clamped to 40-90 s. More townsfolk means more independent screamers and more catch alarm, so the police come earlier. [src/server/Services/ObjectiveService.luau:108-133,160; src/server/Services/ResidentService.luau:183,223,601-615,694-698; src/shared/Config/init.luau:141-149; src/server/Services/RoundService.luau:273-280; tests/lune/rules.spec.luau:98]
- Scream / sighting: Each tick, spotsKiller checks every Big Mike model. If he is within 22 studs (stalking or unlit: MapService.IsLit scans every map light and flashlight), or within 55 when he stands in the light, and a Nav.clear raycast from the eye succeeds, the townsperson sees him. A scream Notifies every hero, Fires Ping (labelled 'BIG MIKE', 4 s) at his position, and notifies a player Big Mike. [src/server/Services/ResidentService.luau:586-615; src/server/Services/MapService.luau:62-81; src/shared/Config/init.luau:139-140]
- Win/lose dependence on N: Rules.winner: Heroes win if escaped + rescued ≥ caughtHeroes + caughtTownsfolk. Townsfolk still in town at dawn (#Hunted()) are added to lost. If every hero escapes, the heroes need r ≥ (N−H)/2 rescues:
- Solo (H=1): N=6 needs r≥3, N=8 needs r≥4 (3.5 rounds up), N=10 needs r≥5, N=12 needs r≥6.
- 4 heroes: N=6 needs r≥1, N=10 needs r≥3, N=12 needs r≥4.
Raising N without scaling it to the hero count makes solo nights much harder. A solo night is against an AI Big Mike. [src/shared/Rules.luau:352-365; src/server/Services/RoundService.luau:155-175]
- Big Mike AI targeting of residents: KillerService.preyList adds every Hunted() townsperson (Home, Following or Fleeing, still parented) as prey, with flashlight=false. Each 10 Hz tick he runs canSee on every prey: inView (range 75, FOV dot 0.25, 360° within 16) then up to 2 raycasts. He chases the NEAREST seen prey, with no preference for heroes. A caught townsperson pauses him for 3 s (pauseAfterCatch) and sends him back to Patrol. Patrol nodes include every house's front room, kitchen and bedroom, which is exactly where townsfolk wait. Patrol drifts toward heroes, and the stalk relocation targets heroes only. [src/server/Services/KillerService.luau:63-76,94-104,122-144,147-189,191-225,249-267; src/server/World/House.luau:344-349; src/shared/Config/init.luau:104-132]
- Player Big Mike vs residents: targets() includes every Hunted() townsperson, measured at its root. Slash (range 9, cone dot > 0.3) catches a townsperson. Sense highlights townsfolk within 110 studs; the client creates one Highlight per model, and Roblox caps visible Highlights at 31. The Dread step counts EVERY target in view, townsfolk included: 9 Dread/s each within 80 studs (dot > 0.55, plus a raycast) while stalking. More townsfolk means faster Dread tiers. [src/server/Services/KillerPlayerService.luau:302-318,320-363,365-390,392-430; src/client/Fear.luau:326-342; src/shared/Config/init.luau:76-86]
- Server cost per resident: One loop runs tickOne for every townsperson in turn at 0.2 s intervals, each call wrapped in pcall.
- Every live townsperson: per Big Mike model, one IsLit (O(lights + players)) plus at most 1 raycast.
- Following: Nav.moveTo → directOk costs 4 raycasts when the goal is ≤34 studs away. Otherwise PathfindingService ComputeAsync, re-pathed at most once a second (repathEvery 1, agent radius 1.6, height 5.5).
- Fleeing: the goal is usually over 34 studs away, so about 1 ComputeAsync per second.
- Specials: the Sheriff adds 1 Nav.reach raycast only when its rule passes.
ComputeAsync YIELDS inside the sequential loop, so several pathing townsfolk stretch the 0.2 s tick for all of them. Rough worst case at N=12: about 60 IsLit and about 300 raycasts per second, plus up to about 12 path computes per second. On top of that come the AI killer's 10 Hz × (H+N) canSee and the player Big Mike's 10 Hz × (H+N) Dread rays while he stalks. Each townsperson is a full R15 Humanoid, about 15 parts plus costume, with server-owned physics. [src/server/Services/ResidentService.luau:559,586-599,688-755,865-879; src/server/Lib/Nav.luau:64-92,103-178; src/server/Services/KillerService.luau:392-401]
- Round setup cost: SetupRound builds the townsfolk in order, with one yielding CreateHumanoidModelFromDescriptionAsync per NPC. It runs before the heroes are sent into town, so a larger N lengthens the gap between intermission and head start. [src/server/Services/ResidentService.luau:500-502,811; src/server/Services/RoundService.luau:103-109]
- Sight/reach exclusion: MapService excludes Workspace.Round from every Nav.clear sight ray (Nav.excludeAlways). Nav.reachable and the client's Prompts.canReach also ignore the Round folder, furniture and player characters. The townsfolk live in Round/Residents, so they never block line of sight or prompts. They are in the Default collision group, so they do physically collide with heroes and with Big Mike (GIANT_GROUP only ignores LowProp). [src/server/Services/MapService.luau:37-41,97-107; src/server/Lib/Nav.luau:33-58,200-216; src/client/Prompts.luau:51-75; src/server/World/Build.luau:15-25]
- Test hooks: TestHooks 'state' lists every townsperson (index, special, name, state, leader, pos). 'follow i userId' runs ForceFollow: it teleports the townsperson behind the hero, sends it Home, then Warns it. [src/server/Services/TestHooks.luau:56-66,120-123; src/server/Services/ResidentService.luau:844-856]
- Tests touching this slice: specials.spec:
- validates Config.specials against Config.residents.count;
- hard-codes 3 roles: #keys==3 in sorted order (line 67), 'more specials than roles' with count=4 (54), 'capped by roles'==3 (104);
- roleHits is pre-seeded only with Mayor/Nurse/Sheriff (83), so a new key causes nil arithmetic;
- checks each role appears about 2/3 of nights (97).
rules.spec checks followSpeed sits between hero walk and sprint, shadow sight range < light sight range, and calls-to-police ≤4. It has no townsfolk-count assumptions. townmap.spec statically checks that ResidentService sets DisplayName, Special, State and LeaderUserId, tags townsfolk 'Resident', and only ever writes states in KNOWN {Home, Following, Fleeing, Rescued, Caught}, with at least 5 setState calls. [tests/lune/specials.spec.luau:27-43,53-54,66-67,83-109; tests/lune/rules.spec.luau:90-98,149; tests/lune/townmap.spec.luau:364-377]

RESIDENT COUPLING:
- Config.residents.count (6), plus a new scaling rule: add a pure Rules.residentsFor(heroes) with a rules.spec test. Recommended: 8 for 1-3 heroes, 10 for 4-7, 12 for 8 or more, capped at 13 (distinct houses). Pass #heroes from RoundService (known at lines 97-102) into ResidentService.SetupRound(heroCount); SetupRound takes no arguments today. :: N drives the winner threshold, the economy, alarm pace, AI prey density and Dread. A fixed high N makes solo nights against the AI too hard (a solo hero needs 6 rescues at N=12). [src/shared/Config/init.luau:134-135; src/server/Services/RoundService.luau:97-107; src/server/Services/ResidentService.luau:785-794]
- Config.specials.count (2), to become 3 at N≥10. It must be ≤ residents.count and ≤ the number of roles (currently 3); SpecialsLogic.validate enforces both. :: With more townsfolk, 2 specials gets diluted. Going above 3 needs new roles. [src/shared/Config/init.luau:170-171; src/shared/SpecialsLogic.luau:165-175]
- NAMES pool (12 regular names). Add at least 8 more, for example 20 in total. Ambient civilians should use a separate pool, or no names at all. :: Past 12 regular townsfolk, the modulo index repeats names within a night, which makes toasts and the map ambiguous. [src/server/Services/ResidentService.luau:56-69,795-810]
- Resident spots and houses: 13 eligible houses × 2 spots = 26. To exceed 13 one-per-house, or to vary spots, add spots in House.build (porch, bedroom) or new houses in MapBuilder.addHouse. Run NavAudit after any change. :: pickSpots doubles up houses past 13, and new spots must be reachable for the giant. [src/server/World/House.luau:340-343; src/server/World/MapBuilder.luau:484-509; src/server/Lib/NavAudit.luau:73-81; src/shared/Rules.luau:290-327]
- Config.hero.maxFollowers (2): recommended 3 when N≥10. :: With 10-12 townsfolk and a 360 s night, 2 per trip makes the rescues the win needs hard to finish. Escort trips cover up to about 300 studs at walk speed 12. [src/shared/Config/init.luau:35; src/server/Services/ResidentService.luau:255-258]
- Win rule and tally: Rules.winner, and RoundService adding #Hunted() at dawn. :: Every rescuable townsperson raises the bar to win. Ambient civilians must never enter this tally: keep them out of ResidentService.Hunted() and out of the Rescued/Lost attributes. [src/shared/Rules.luau:359-365; src/server/Services/RoundService.luau:155-175]
- Alarm tuning: alarmPerSighting 10 and sightingCooldown 15 (per townsperson), the hard-coded catch alarm AddAlarm(5), and mayorAlarm 50. Recommended: move the +5 into Config.residents.alarmPerCatch, and add Config.residents.globalScreamAlarmCooldown = 6 s. Pings still go out per townsperson, but the alarm counts at most once per 6 s. :: More townsfolk means more independent screams and catches, so the police arrive early and the clock is cut to ≤90 s. Every scream also spams a toast and a Ping to every hero. [src/shared/Config/init.luau:141-142,183; src/server/Services/ResidentService.luau:223,601-615,694-698; src/server/Services/ObjectiveService.luau:124-133]
- Player Big Mike's Dread: step() counts every target in view, townsfolk included. Recommended: weight townsfolk at 0.5 or cap seen at 3. :: At 9 Dread/s per visible person, extra townsfolk shorten the time to Dread II (100) and III (220) for a player Big Mike. [src/server/Services/KillerPlayerService.luau:404-415; src/shared/Config/init.luau:78-80]
- KillerPlayerService.targets() and KillerService.preyList() both iterate ResidentService.Hunted(). :: These lists decide who can be slashed, sensed, chased or counted for Dread. Ambient civilians must NOT be added. Sense highlights are capped at 31 visible (H + N must stay ≤ 31). [src/server/Services/KillerPlayerService.luau:304-318; src/server/Services/KillerService.luau:63-76; src/client/Fear.luau:326-342]
- Rewards: rescue 10, rescueSpecial 30, killerResidentCatch 4, killerSpecialCatch 10. Keep them as they are for N≤10. At N=12 consider 8/25 and 3/8 so the rescue pool stays near +50% instead of +80%. :: Per-night Candy against the long-horizon shop prices (5,000-Candy mask) and the value of the Robux Candy packs. [src/shared/Config/init.luau:206-217; src/shared/SpecialsLogic.luau:75-78; README.md:47-61]
- HUD town line: `SAVED x • LOST y • OF N • FOLLOWING YOU: n` in a TextScaled 266x20 px label. Recommended text: `SAVED 3/10 • LOST 1 • LEADING 2`. :: Two-digit counts lengthen an already 47-character string, and TextScaled then shrinks it further on phones. This is the same kind of problem as the cut-off sign the user reported. [src/client/Hud.luau:158-163,623-629]
- Town map: it reads every model tagged Net.RESIDENT_TAG ('Resident') and its DisplayName, State, LeaderUserId and Special attributes. :: Ambient civilians must not carry the 'Resident' tag, or they will show as rescuable markers and inflate 'in town'. [src/client/TownMap.luau:223-262; src/shared/Net.luau:10; tests/lune/townmap.spec.luau:364-377]
- townmap.spec state whitelist: any setState(r, "X") in ResidentService must be in KNOWN {Home, Following, Fleeing, Rescued, Caught}. :: Adding an 'Ambient', 'Idle' or 'Hiding' state inside ResidentService fails the gate. That is one more reason to build ambient civilians in a separate service. [tests/lune/townmap.spec.luau:370-377]
- Round folder exclusion: every NPC must live under Workspace.Round (MapService.NewRoundFolder). :: Nav.clear sight rays, Nav.reachable/Nav.reach blows and prompts, and the client Prompts.canReach all ignore only the Round folder, characters and furniture. An ambient NPC anywhere else would block Big Mike's line of sight, the townsfolk's sightings, slashes and Warn/phone prompts. [src/server/Services/MapService.luau:37-41,97-107; src/server/Lib/Nav.luau:33-58,200-216; src/client/Prompts.luau:56-70]
- Collision groups: Build registers GiantProp and LowProp only. Townsfolk stay in Default and collide with heroes and Big Mike. :: Ambient NPCs on porches or sidewalks could wedge the giant (radius 2.5, 12-wide doors) or body-block a fleeing hero. Register an 'Ambient' group that does not collide with GIANT_GROUP or with itself, and keep ambient spots off doorways and walkways. [src/server/World/Build.luau:15-25; src/server/World/KillerRig.luau:960-963]
- New special role touch points:
1. Config.specials.roles: key is one capitalised word, plus name and perk, plus any tuning fields.
2. SpecialsConfig type and the validate field list.
3. An OUTFITS entry, or the special gets random clothes.
4. A perk hook in tickOne (while following), rescue() (on rescue) or Catch().
5. A pure helper in SpecialsLogic.
6. README and GDD text. :: Without an OUTFITS entry the special has no costume. Without the hook it has no perk. validate rejects role keys that do not match ^%u%a*$. [src/shared/Config/init.luau:170-184; src/shared/SpecialsLogic.luau:13-22,165-195; src/server/Services/ResidentService.luau:201-203,311-443,750-754; README.md:19-24; docs/GDD.md:38]
- specials.spec hard-codes exactly 3 roles: #keys==3 in sorted order, 'more specials than roles' with count=4, 'capped by roles'==3, roleHits pre-seeded only with Mayor/Nurse/Sheriff, and 'about 2/3 of nights'. :: A 4th role makes several checks fail. roleHits[newKey] += 1 errors on nil, which crashes the spec, and check_game.py then fails. [tests/lune/specials.spec.luau:54,67,83-104]
- Sequential NPC build and tick: build() yields on CreateHumanoidModelFromDescriptionAsync, and tickOne can yield in Nav.moveTo → ComputeAsync. :: Setup time and the effective tick period both grow linearly with N. Build in parallel (task.spawn plus a join) or from a pre-built template, and move path computes off the shared loop. [src/server/Services/ResidentService.luau:500-502,811,865-879; src/server/Lib/Nav.luau:126-164]
- Docs and contracts that state 6 townsfolk and 2 specials. :: The README, the GDD tuning table and the playtest checklists will be wrong after the change. [README.md:20; docs/GDD.md:38; docs/CONTRACTS-V2.md:259-282; docs/PLAYTEST-STAGING-1.md:18]

RESIDENT RISKS:
- The 'abilities do not work for towns person' report is ambiguous. If it means the SPECIAL perks: the code paths look correct, but every perk fires only in a narrow window, and nothing in the UI shows readiness.
- Sheriff: once a night, only while Following, only in Hunt, Big Mike within 17 studs flat with Nav.reach line of sight.
- Nurse: only when her hero is wounded and within 16 studs for 3 s, then a 20 s cooldown.
- Mayor: only on rescue, and the alarm only if the police are not already dispatched.
Fix: show perk state on the nameplate role line and in the follow toast, for example 'SHERIFF - FREEZE READY' / 'used' and the Nurse's cooldown. Verify with TestHooks follow + killerTo. If 'towns person' means the HERO role (bat/pan, flashlight, sprint, medkit), that is HeroService/ItemService/Controls and outside this slice: another slice should check it.
- Raising N without scaling it to the hero count breaks solo balance. Against the AI Big Mike, a solo hero needs ⌈(N−1)/2⌉ rescues AND an escape: 3 at N=6, 6 at N=12.
- Each extra townsperson is an extra independent screamer (+10 alarm per 15 s each) and +5 per catch, so the police and the ≤90 s clock come earlier. Without a global scream cooldown, a larger town also floods every hero with scream toasts and pings.
- Ambient civilians placed outside Workspace.Round would block sight, blow and prompt raycasts: Nav.clear, Nav.reach, Prompts.canReach. If they ever got the 'Resident' tag or entered Hunted() or targets(), they would show on the map as rescuable, count as lost at dawn, feed Big Mike Candy and Dread, and eat into the 31-Highlight Sense cap.
- Ambient NPCs in the Default collision group can wedge the giant Big Mike in doorways and yards, or body-block fleeing heroes. NavAudit currently reports 206 spots and 0 stalls; it must be re-run after porch or sidewalk NPCs are added. If an ambient humanoid is CanCollide, PathfindingService may treat it as an obstacle: unverified, check in Studio.
- ComputeAsync yields inside the single sequential resident loop. With 10-12 following or fleeing townsfolk, the 5 Hz tick can stretch, which makes followers lag, get lost (>90 studs) or fail to flee. Raise N only after moving path computes off the loop.
- Round setup yields once per NPC (CreateHumanoidModelFromDescriptionAsync). 12 rescuable + 10 ambient built one after another could add several seconds before HeadStart. Build ambient once per server and reuse it, or build in parallel.
- Adding a 4th special role crashes specials.spec (roleHits nil arithmetic) and fails the 3-role assertions. Update the spec in the same change, or check_game.py will fail.
- Townsfolk have no hair, faces or clothing beyond solid colours, so adding more of them in the same look may not make the town feel less empty. Variety (Part-built hats, scarves, kid costumes) matters more than raw count. Any catalog accessory IDs must be load-audited and must not copy Halloween: The Game assets (IP rule).
- Economy: raising N to 12 at unchanged rewards raises the most rescue Candy a night by about 80% (100 to 180 base; ×2.75 with every multiplier). That shortens the 5,000-Candy mask grind and lowers the value of the Robux Candy packs.
- A suggested new special, the Firefighter ('blocks one blow'), needs a hook in HeroService.Hit, outside ResidentService. Its shieldUntil table is module-local, so a new HeroService API is required, and that touches the movement-guard-sensitive hit path.