# Playtest MCP-5: v3, the denser town, the civilians and Dr. Theo Ashby (Studio, local file, 2026-10-27)

**Setup:**
- Build: `rojo build` of the v3 source (tracks A-D), opened as a local file (PlaceId 0) in its own Studio window.
- How it was driven: Studio MCP. TestHooks drove the scenarios; real key presses went to the client.
- Night type: solo, so the AI Big Mike played him. He was frozen with `killers false` for the Ashby steps.

| # | Check | Result |
|---|---|---|
| 1 | Offline gates (`check_game.py`): format, lint, types, 7 Lune specs (ashby 43/43 new), build, place lint, size 383 KiB, factory | PASS |
| 2 | The town builds: 3,915 parts (MapService), 61 map lights (v2: 2,444 parts, 55 lights) | PASS |
| 3 | **NavAudit:** the giant's pathfinder reaches all 245 spots (v2: 206) | PASS, 0 unreachable |
| 4 | **Walk test, first run:** the real giant rig walked all 190 tour stops (v2: 153) and stalled once. Barn → park "ToolShed: outside" wedged on house 8's back-door jamb, every time (see Fixed) | FAIL, then fixed |
| 5 | **Walk test after the fix:** 190/190 stops, 451 s | PASS, 0 stalls, 0 failures |
| 6 | **Ambient townsfolk, first look from the client:** 22 of 44 torso parts collided (the Humanoid turns them back on), so heroes would bump kids and hosts (see Fixed) | FAIL, then fixed |
| 7 | **Ambient townsfolk after the fix:** 3 trick-or-treater groups (2/3/2 kids) and 4 porch hosts are out. On the client, the hero's 17 parts are in `People`, and People vs Ambient = not collidable | PASS |
| 8 | **Solo-night town:** 8 townsfolk, 2 specials (Rules.residentsFor / specialsFor) | PASS |
| 9 | **Radios:** 2 are built dark on the Gas & Go and Harvest Hardware counters. `radioOnline` turns both on (amber neon dial). The client sees "Call Dr. Ashby"; "Wreck" stays hidden from a hero. The Ashby strip reads "RADIO ONLINE" | PASS |
| 10 | **The call:** a real 5.5 s E hold at the Gas & Go counter. Both radios go "called", the hero gets +5 Candy, and nobody is caught yet, so the call is pending | PASS |
| 11 | **Caught LAST hero returns as Ashby:** the night held (state stayed Hunt) and he was back 3.3 s later. Role Hero, attribute Ashby, health 2, at the spawn farthest from Big Mike. 12 costume parts, the gold DR. THEO ASHBY plate, the Tranq Pistol with 8 darts | PASS |
| 12 | **Dart at 20 studs:** Big Mike stunned and sedation +20. A dart aimed 60° off his facing spends a dart and hits nothing (the 35° cone) | PASS |
| 13 | **Sedate:** a full meter alone shows no prompt. Full plus a 2 s (dart-length) stun shows "Sedate"; a real 3.5 s E hold kept him down through the hold. Then "BIG MIKE SEDATED!", the hero Escaped, all 8 townsfolk Rescued, Candy paid | PASS |
| 14 | Console | clean (the known stand-in-avatar asset warning only, as in MCP-4) |
| 15 | **Radio wreck, 2026-10-29:** a player Big Mike on a hero-less night (`forceKiller` on the solo player). He sees "Wreck" and not "Call", and his strip reads "RADIOS ONLINE: WRECK THEM (HOLD E)". A real 2.6 s E hold wrecks the Gas & Go radio: state "wrecked", the dial dark, BackAt +60 s. The other radio stays online, so the town line still reads "online". The wrecked radio comes back online on its own after 60 s | PASS |

| 16 | **Second Chance wait, 2026-10-29:** a radio call, then the AI's real catch opens a Second Chance offer (the client shows "SECOND CHANCE - R$ 25" for 8 s). While the offer is open, the pick waits (`ashbyPick`: offerOpen, waiting = true) and the night is held. When the 11 s window closes, the hero returns as Ashby: at 12.1 s and 11.3 s on two runs | PASS |

**Open observation (16):** in an earlier test window the same flow took 25-70 s, not ~11 s. The return pick never fired during a long MCP poll, then happened just after it ended. It did not reproduce in a fresh window under either polling style, and nothing in the pick or the hold yields. Watch for a slow Ashby return in the owner's live test; TestHooks `ashbyPick` shows what the pick sees.

## Fixed during this test
1. **Ambient collision**, found by check 6. The server's per-step noCollide never reaches the client: a Humanoid turns its torsos back on and that replicates.
   - New `Build.PEOPLE_GROUP` ("People"): HeroService (`Build.asPeople` on every hero character) and ResidentService (every townsperson) are in it.
   - It collides with everything Default does except Ambient.
2. **Through-house path**, found by check 4. On a long leg the pathfinder cut through house 8, in the back door and out the front, hugging a 1-stud jamb its voxels miss. The real AI would have wedged ~6 s, then teleported.
   - New `MapBuilder` NavCosts: one "Indoor" PathfindingModifier volume over each of the 18 house and shop floors (19 volumes counted in Studio).
   - The giant's agent (KillerService, NavAudit) pays `ai.indoorCost` = 5 per indoor stud.
   - Studio showed that a modifier volume only counts when CanQuery is on. So the volumes are CanQuery, in `Build.NAV_GROUP` ("NavOnly"), which collides with nothing, Default included: every raycast passes through them (checked on server and client).
   - The barn → park path no longer enters a house, and it is shorter (459 vs 480 studs).
3. **The radio needs no PointLight.** The map review counted 8 new v3 light sources, the plan's cap, so the radio's dial is neon only.

## Not covered here (next)
- **The owner's live retest on staging:**
  - the E prompts under real network jitter (Track A's ReachNear);
  - the flashlight with the owner's avatar;
  - an Ashby night with real players.
