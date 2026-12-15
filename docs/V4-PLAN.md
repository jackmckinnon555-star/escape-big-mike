# V4 plan: more to do, and a scarier Big Mike (owner, 2026-11-02)

**Why:** the owner said "I want there to be more things for the players to interact with and do... the game is a bit devoid in content. Let's also work on making Mike even scarier."

**Picked by the owner:**
- Hero activities: **Blackout + fuse boxes**, **Distractions**, **Tractor escape**.
- Scare upgrades, all four: **Presence effects**, **The stare**, **New Big Mike abilities**, **New sounds**.

**Ground rules (unchanged):**
- **IP:** original IP only. Borrow mechanics freely, never a franchise's look, names or audio.
- **Audio:** only licensed Creator Store audio (APM Music / Pro Sound Effects), each id load-audited in Studio and credited in `Config.sounds`.
- **Trust:** every hero action is checked on the server against the movement guard (`HeroService.ReachNear` / `TrustedPosition`). The client only ever sends intent or an aim point.
- **Nav:** the giant must still reach every spot (NavAudit 0 unreachable, walk test 0 stalls), and no new solid part may narrow a lane below his 5-stud agent.
- **Lights:** the v3 light cap holds. New props use neon or emissive glow, not new PointLights, except where noted.

## Track E: Blackout + fuse boxes
- **Electric lights:** every electric map light carries the attribute `Powered = true`, set where it is built:
  - street lights;
  - house porch and interior lamps, shed bulbs;
  - shop ceiling panels, the Gas & Go canopy.
  - Fire stays lit: jack-o'-lanterns, the chapel candles, the farm-stand and gazebo lanterns, vehicle light bars.
- **PowerService (new):**
  - **Sectors:** collects the powered lights at boot. Each light belongs to the sector of its nearest fuse box (`layout.fuseBoxes`, 3 boxes).
  - **Switching:** `SetSector(i, on)` toggles the lights and dims their neon glow parts. `MapService.IsLit` reads `Enabled`, so a dark sector really is dark for townsfolk sight and for Big Mike's stalking.
- **The blackout:** at `blackout.at` (random 100-140 s into the Hunt) every sector goes dark.
  - Toast: "THE POWER'S OUT!" and a power-down sound.
  - The heroes' map and world markers ping the 3 fuse boxes.
- **Fuses:** a new item, the **Fuse** (Tool, `Kind = "Fuse"`, its own slot: a hero may carry one fuse as well as a weapon and a kit).
  - `blackout.fuses` (4) spawn at item spots when the blackout starts.
- **Repair:** a hero holding a fuse holds E 4 s at a fuse box (`Props.fuseBox`, on a power pole, glowing red while broken). That sector's lights come back, and the hero gets `rewards.fix` Candy.
  - A fixed box stays fixed.
- **HUD:** the hero HUD shows "POWER 1/3" during a blackout.

## Track F: Distractions
- **Car alarms:**
  - **Where:** every parked car (street and driveway cars, not the police or ambulance vehicles) has a hero prompt "Set off alarm" (hold 0.6 s, once per car per night).
  - **What:** the headlights and tail lights flash (neon, no PointLight) and a 3D alarm sound plays for `distract.alarmSeconds`.
  - **Big Mike:** an AI Big Mike within `distract.alarmRadius` investigates; a player Big Mike gets a "CAR ALARM" ping.
- **Firecracker:** a new item (Tool `Kind = "Firecracker"`, its own slot), `distract.firecrackers` per night at item spots.
  - **Throw:** click to throw; the client sends its aim point.
  - **Server check:** range from the guarded position (`distract.throwRange`), the aim within 60° of the facing, and line of sight to the landing point (Nav.clear). Otherwise the cracker lands where the ray hits.
  - **Bang:** after `distract.fuse` s it goes off. Flash (a ParticleEmitter burst), bang sound, then Noise to an AI Big Mike within `distract.bangRadius` and a "BANG" ping for a player Big Mike.

## Track G: Tractor escape (a second way out)
- **The tractor:** an old tractor (Part-built, `Props.tractor`) at the west edge of the pumpkin field, nose to the west hedge.
- **Gas cans:** `tractor.cans` (3) to fill, from `tractor.canSpots` (4: the Gas & Go forecourt, the barn, Harvest Hardware, the tool shed). A can is a Tool (`Kind = "GasCan"`).
  - **While carrying:** no sprint and walk at `tractor.carryFactor` (0.8). The client applies it, and the movement guard enforces it (Rules.heroSpeed takes a carrying flag).
  - A carrier can't hide.
- **Fuel and start:**
  - **Fuel:** hold E 3 s at the tractor to pour; FUEL 1/3 shows to all heroes.
  - **Start:** once full, any hero holds E 5 s to start it. The engine roars; a player Big Mike gets a "TRACTOR" ping and an AI investigates.
  - **Break-out:** the tractor drives `tractor.breakDistance` studs west through the hedge. The hedge segment in front of it is removed (restored at night's end), and the **field exit** opens.
- **Escape:**
  - A hero who reaches `layout.fieldEscape` escapes, exactly as at the gate. Townsfolk walked out with them are rescued.
  - The field exit is open whether or not the police have come.
- **Guard:** `Rules.offLimits` lets heroes into the field-exit lane once it is open (`TownBounds.field`), still never through a closed hedge.

## Track H: a scarier Big Mike
- **H1 Presence** (client only, Fear.luau):
  - **Light:** within `fear.presenceRange` (40) of any Big Mike, lights flicker hard and dim. Within `fear.blackoutRange` (16) they go dark.
  - **Fog:** the Atmosphere thickens with the heartbeat level.
  - **Static:** phones, radios and car alarms near him crackle with static.
  - Purely visual: the server's lighting rules are untouched.
- **H2 The stare** (client only):
  - **Head tracking:** every Big Mike's head slowly turns to track the nearest hero within `fear.stareRange` (60): yaw ±70°, pitch ±30°, the Neck joint posed after the Animator, as KillerSwing does.
  - **Being watched:** if his head points at you (within 12°) with line of sight for 0.6 s:
    - your heartbeat jumps and your vision squeezes (FOV -8, a dark vignette);
    - you hear a whisper of static;
    - toast: "He's looking right at you."
- **H3 Abilities** (a player Big Mike; the AI gets Roar):
  - **Lights Out** (G / L1 / touch): every powered light within `killer.lightsOutRange` (45) dies for `killer.lightsOutSeconds` (20); cooldown `killer.lightsOutCooldown` (45). It uses PowerService, so it is real darkness.
  - **Roar** (R / R1 / touch), after a 0.8 s wind-up:
    - Heroes within `killer.roarRange` (30) with line of sight are **staggered**: walk speed x `killer.roarSlow` (0.5) for `killer.roarSeconds` (1.6). Attribute `StaggerUntil`; client Controls applies it, the guard enforces it.
    - Their camera shakes.
    - Townsfolk within 40 flee.
    - Cooldown `killer.roarCooldown` (40).
  - **The AI** roars when it starts a chase after 20+ s without seeing anyone (same cooldown).
- **H4 Sounds** (licensed, load-audited):
  - **lullaby:** a soft hummed tune, a 3D loop on Big Mike only while he stalks, heard within ~26 studs.
  - **roar:** for the ability and the AI.
  - **catchRoar:** heard town-wide when he catches someone.
  - **Props:** `carAlarm`, `firecracker`, `static`, `powerDown` and `tractor` too.

## Order of work
E (power: the base for H3's Lights Out) → H (scares) → F (distractions) → G (tractor) → then:
- docs and specs;
- check_game;
- a Studio play-test: NavAudit and the walk test, every new interaction, the scares from a hero's view;
- the staging publish, after asking the owner.

## Status (2026-11-02)
All four tracks are built. `check_game` passes every gate, and the Studio play-test is `docs/PLAYTEST-MCP-6.md` (every interaction PASS, NavAudit 0 unreachable). Not yet on staging.

**Where the build differs from the plan above:**
- **Gas cans** spawn at free item spots (`ItemService.SpawnExtra`, like the fuses and firecrackers), not at 4 fixed `canSpots`. That way they're searched for like everything else, and no new spot can block a lane. There are `tractor.cans` + `tractor.spareCans` (3 + 1): the spare covers a can lost with a caught carrier.
- **Firecrackers** come in bundles of `distract.perBundle` (2 throws), 3 bundles a night. The tool's name shows what is left ("Firecracker x2").
- **The field exit** is a hedged lane beyond the west hedge (`MapBuilder.buildFieldExit`, x -214..-186, z -156..-132), with an EXIT sign. The breakable hedge segment is `layout.tractorGap` (z -150..-138). The escape zone (`layout.fieldEscape`) starts inside the gap, so a hero escapes as they pass through. The tractor (`Gear.tractor`) is LowProp solids plus decor: heroes walk round it, the giant wades through.
- **The guard:** `Rules.offLimits(..., fieldOpen)` lets heroes, never Big Mike, stand in the lane once TractorGone (`Config.guard.town.field`). `Rules.loadedSpeed` is the carry and stagger rule, shared by the client and the guard.
- **Presence** dims lights by local Brightness only (the server's `Light.Enabled` is PowerService's). It also covers the heroes' flashlights and the fire lights. Static sources are the "Static"-tagged phones, radios and parked cars.
- **The stare** picks the nearest hero Big Mike has a line of sight to (never through walls, so it leaks nothing to a player Big Mike). It runs on every client, after the Animator, as KillerSwing does.
- **The Roar** stops a player Big Mike for its wind-up (his speed cap is 0 meanwhile), and also scatters townsfolk who follow a hero.
