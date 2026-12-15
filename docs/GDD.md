# Escape Big Mike: game design (v1, 2026-10-12)

## Pitch
Halloween night on Maple Lane. One player is **Big Mike**, a hulking masked prowler who hunts from the shadows.
The other players are **Heroes**: they warn their neighbours, walk them to the ambulance, call the police, and
fight back with whatever is lying around. It's the asymmetric loop of *Halloween: The Game* (1 killer vs heroes +
NPC townsfolk + police), rebuilt as an original Roblox IP at a mild maturity level.

## Pillars
1. **The killer is a player.** The fun is reading another human. The AI Big Mike exists so solo players and empty
   queues still get a night.
2. **Light vs. shadow.** Big Mike is strongest unseen (stalking builds Dread; townsfolk only spot him close up in
   the dark). The heroes' tools make noise and light (flashlights, phones, screams).
3. **Save people, not just yourself.** A hero who leaves alone usually loses the night (the winner rule counts
   rescued townsfolk).
4. **Short, readable rounds.** 20 s lobby, 10 s head start, 6 min hunt, 10 s results.

## Round timeline
| Phase | Length | What happens |
|---|---|---|
| Intermission | 20 s | Lobby (pumpkin patch, fire pit, signs). Big Mike queue toggle. |
| HeadStart | 10 s | Heroes spawn on Maple Lane by the ambulance. Big Mike is frozen in his house on Harvest Road. |
| Hunt | 360 s | Everything below. Ends early when no hero is left in town. |
| Police arrive | at alarm 100 + 40 s | North gate opens; the clock drops to at most 90 s (at least 40 s). |
| Results | 10 s | Winner, saved/lost, per-player outcome. Then everyone respawns in the lobby. |

## The town (v3, 2026-10-27)
Maple Lane runs north-south; **Harvest Road** crosses it (a four-way stop, crosswalks, street signs). Everything playable
is inside the hedge.
- **Homes:** 13 houses plus Big Mike's (west on Harvest Road). Each house has its own seeded look: siding, shutters,
  string lights, porch dressing (pumpkins, a skeleton, an inflatable ghost...), yard toys, sometimes a car in the drive.
- **The Harvest Road shops:** Maple Hill Chapel (by the cemetery; a confessional to hide in), Pruitt's General Store
  (the Mayor's), the Gas & Go (pumps under a lit canopy), Maple Moon Diner and Harvest Hardware (dark inside). Each
  has a hide spot, an item, two townsfolk homes, candy and a back or side door for a chase loop. The diner and the
  store have phones: **11 phones** in town (each call +30 alarm).
- **Areas:** cemetery (a mausoleum), pumpkin field (a farm stand), park (a gazebo, a playground), woods (logs,
  boulders, toadstools), and the new community garden with a bus stop.
- **Light vs. shadow:** v3 adds 8 light sources, the plan's cap. 6 are lit zones in the map (chapel candles, the store,
  the diner, the canopy, the gazebo lantern, the farm stand lantern); the other 2 are the glows of the 2 new phones
  (round props, not lit zones). The hardware store and most of the town stay dark.
- **Depth:** a treeline and house silhouettes beyond the hedge (scenery only).

## Dr. Theo Ashby (v3, 2026-10-27)
**Purpose:** a comeback beat for the heroes, so a caught player gets back into the night.
- **The radios:** emergency radios on two shop counters come online 150 s into the Hunt.
- **The call:** any hero can call (5 s hold, noisy). The earliest-caught hero respawns as **Dr. Theo Ashby**, the town's
  retired doctor and Big Mike expert.
- **His kit:** darts that stun and sedate, and a meter that fills while he stays close.
- **The win:** sedating a stunned Big Mike on a full meter ends the night outright for the heroes.
- **Big Mike's answer:** a player Big Mike can wreck the radios, keep away from Ashby, and watch his meter.
- **Specs and tests:** numbers in `Config.ashby`; rules in `Rules.sedationStep / sedationHit / dartHits / ashbyPick`
  (spec `ashby.spec.luau`); design and sources in `docs/V3-PLAN.md` Track D; Studio test in `docs/PLAYTEST-MCP-5.md`.

## v4: more to do, and a scarier Big Mike (2026-11-02)
**Purpose:** the owner found the night "a bit devoid in content" and asked for a scarier Big Mike. Each new beat gives
the heroes something to do between rescues, and each scare makes his presence felt before he's in sight.
- **The blackout** (100-140 s in): the town goes dark, fuses turn up, and three fuse boxes bring it back a sector at a
  time. The dark helps Big Mike (shorter sightings), so fixing the power is a real team job.
- **Distractions:** car alarms (once per car) and thrown firecrackers pull an AI Big Mike off a trail, and ping a
  player Big Mike, who may come anyway.
- **The tractor:** 3 gas cans (slow to carry, no hiding) fuel the old tractor; starting it is loud. It opens a second
  exit through the west hedge, police or not: a plan B when the alarm never fills.
- **Scares:** presence (lights die near him, fog, static), the stare (his head tracks you; held on you, the view
  closes in), the lullaby while he stalks, a town-wide roar on every catch.
- **Big Mike's new tools:** Lights Out (the electric lights round him die for 20 s) and Roar (staggers the heroes he
  can see, scatters the townsfolk near him). The AI roars at the start of a chase after a quiet spell.
- **Specs and tests:** numbers in `Config.blackout / distract / tractor / fear` and the `killer` block; rules in
  `Rules.loadedSpeed` and `Rules.offLimits` (field lane), spec `guard.spec.luau`; design in `docs/V4-PLAN.md`; Studio
  test in `docs/PLAYTEST-MCP-6.md`.

## Tuning (Config.luau)
| | Value | Why |
|---|---|---|
| Hero walk / sprint | 12 / 21 | Sprint beats every Big Mike tier; walking loses to tier I |
| Stamina | ~6 s sprint, regen after 0.8 s, exhausted until 25% | Can't outrun forever: break line of sight, hide, stun |
| Big Mike walk by Dread tier | 13.5 / 14.5 / 16 | Relentless walker, never runs |
| Stalk speed | 8 | Slow and silent (no heartbeat beyond 10 studs) |
| Slash cooldown by tier | 1.6 / 1.3 / 1.1 s, range 7 | |
| Dread | 9/s per hero in view while stalking, 4.5/s per townsperson; tiers at 100 / 220; tier III lasts 60 s | A bigger town doesn't rush him to tier III |
| Sense | 110 studs, 3.5 s highlight, 28 s cooldown | |
| Stun (bat 2 hits, pan 1 hit) | 3 s | |
| Townsfolk | 8 / 10 / 12 per night for 1-3 / 4-6 / 7+ heroes (one per home; heroes + townsfolk ≤ 31, the Sense highlight cap); follow at 15, panic at 18; sight 55 (light) / 22 (shadow) | Every townsperson raises the bar to win, so the town follows the heroes. A solo night needs 4 rescues + an escape. Escorting means walking, not sprinting |
| Specials / escorts | 2 specials and 2 followers per hero; 3 and 3 when the town has 10+; a solo hero leads 3 | Two per trip can't save 10-12 in a 6-minute night; alone, 4 rescues in two trips of 2 leave no follower to lose |
| Alarm | call +30 (each phone once), scream +10 (at most once per 6 s, town-wide), townsperson caught +5 | ~3 calls, or calls plus screams; more screamers never bring the police sooner |
| Ambient townsfolk | 3 trick-or-treater groups (2-3 kids) + 4 porch hosts; run from a Big Mike they see within 30 studs (12 while he stalks or in the dark), back after 45 s | Atmosphere only: never warned, hunted or counted (alarm, Candy, winner), never bumped into, and never a radar through walls |

## AI Big Mike (solo / no volunteer)
Patrol (drifts toward heroes) → Investigate (sprint noise within 48 studs, phone calls) → Chase (sight cone 75,
flashlights visible at 115, 360° within 14) → Search (last seen spot, may check an occupied wardrobe, 40%) →
Extract (saw you climb in: drags you out). Unseen for 35 s → relocates out of sight near a random hero. Stuck
detection and nav-mesh pathfinding come from `Lib/Nav`.

## Maturity (target: Mild)
No blood or gore. People are "caught", never killed on screen. Caught townsfolk fade away. The jumpscare is a
1 s close-up of the mask with a red flash. Weapons only stun.

## Economy (v1)
Candy (soft currency): +1 per pickup, escape +25, rescue +10, call +5, stun +5; Big Mike +8 per hero, +4 per
townsperson, +10 for winning. Persisted with ProfileStore (`PlayerData_v1`). Group members (factory group-join bonus) get +10% on every payout and a one-time 100 Candy. v2 adds the Candy Shop (masks, flashlights, trails) and Robux: the VIP / 2x Candy / Monster Pack passes, Candy packs, and a capped Second Chance revive. See the README's \"Points, shop and Robux\" section. Leaderboard: Candy, Escapes, Catches.

## Not in v1 (backlog, by value)
1. ~~Candy shop~~ (v2 shipped masks, flashlights and trails). Next: hero emotes, more masks. Cosmetic only. Paid random stays OFF.
2. Doors and barricades (heroes slam, Big Mike breaks), windows to vault.
3. Police patrol NPCs that stun Big Mike on sight; arming townsfolk with spare weapons.
4. Second map; a 2-killer mode for big servers.
5. Badges, daily quests, a Big Mike "mori" camera for the killer.
6. Staging alt-account run of the group bonus (template test matrix rows 8-10), recorded in docs/PLAYTEST-GROUP-1.md.
7. Phone/tablet layout pass on staging (Studio MCP can't simulate touch layouts reliably).
