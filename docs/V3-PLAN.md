# Spooky Season v3: abilities fixes, more civilians, a fuller town (2026-10-27)

The owner played the live production build on PC (2026-10-21) and reported four things:
- The hero "abilities" don't work: the flashlight (F), the E prompts (hide, use) and items.
- More civilians.
- More depth to the map: "it feels a bit devoid of content". The owner picked BOTH a denser town and a new district.
- The lobby sign text is cut off.

Background from the 2026-10-21 audit (workflow `wf_3db6bbb4-9cf`) is in `docs/V3-AUDIT-NOTES.md`: every coupling point, risk and number.

## Track A: hero abilities (Claude, done in source)
- **Flashlight (root cause found and reproduced):** the owner's avatar has a dynamic head. On a live server the avatar's appearance replaces the Head part after `CharacterAdded`, and the SpotLight we had put in the old Head goes with it. HeroService now (re)makes the light whenever it is missing: on demand in `SetFlashlight`, on `CharacterAppearanceLoaded`, and when a new `Head` is added. ShopService re-applies the light colour and the VIP tag. F outside town now toasts why it does nothing.
- **E prompts and item pickup:** every press measured reach from the movement guard's `TrustedPosition`, which is nil for a moment while the guard is unsure of a moving hero (live servers deliver movement in bursts). That refused presses silently.
  - The new `HeroService.ReachNear` waits up to `guard.reachWait` (0.6 s) for the guard to vouch for the hero, then falls back to `BodyPosition`. That fallback is held to what the hero could have moved, so a blink still gains nothing.
  - Used by: hide, pick up, phone, warn.
  - Swing and heal fall back the same way. A miss near Big Mike now says so, and every refusal toasts a reason (`HeroService.Refuse`).
- **HUD hint:** it is now role-aware. Out of town it says what to do while waiting, because the hero keys do nothing in the lobby. In town it shows the flashlight state.
- **Signs:**
  - The lobby title's posts and the SAFE ZONE posts now stand behind their boards.
  - The bulb string is raised onto poles.
  - `Props.sign` scales PixelsPerStud so titles fill their boards, and never assigns `TextWrapped`, which clears `TextScaled`.

## Track B: civilians (workflow implementer B)
Owns: `ResidentService`, a NEW `AmbientService`, `RoundService`, `KillerPlayerService` (Dread weighting only), `Rules` (append new pure functions only), the `Config` sections `residents` / `specials` / `rewards` / new `ambient`, `Build` (one new collision group only), `init.server` (register the service), `tests/lune/{specials,rules}.spec`, and the README / GDD townsfolk numbers.
Must not touch: HeroService, HideService, ItemService, ObjectiveService, Hud, Controls, World/*, TownMap*.
1. **Rescuable townsfolk scale with heroes:** pure `Rules.residentsFor(heroes, cfg)` gives 8 for 1-3 heroes, 10 for 4-6, 12 for 7+. It is capped by the number of distinct homes in `layout.residentSpots` (the new district adds homes).
   - `Rules.specialsFor(n)` gives 2 for n < 10, else 3.
   - `Rules.maxFollowersFor(n)` gives 2 for n < 10, else 3. It is used where `Config.hero.maxFollowers` is read in ResidentService.
   - RoundService passes the hero count into `ResidentService.SetupRound(heroCount)`.
   - Keep the solo night winnable: a solo hero at N = 8 needs 4 rescues plus an escape. Check `Rules.winner` math in the spec.
2. **Variety:** add 10+ original names. Give regular townsfolk Part-built accessories (beanie, cap, witch hat, bow, scarf, glasses, kid costumes like a cat-ear headband or a candy bucket), welded massless and non-colliding through the existing `wear` helper. Draw them from a SEPARATE Random.
3. **Alarm pace:** `Config.residents.screamAlarmCooldown` = 6 s is a global cap on scream alarm (pings and toasts may stay per person). Move the hard-coded catch +5 to `Config.residents.alarmPerCatch`.
4. **Dread:** townsfolk count 0.5 in a player Big Mike's Dread step.
5. **Scale safely:**
   - Build the round's townsfolk in parallel (task.spawn plus a join) so the setup time stays flat.
   - Take PathfindingService computes off the shared 5 Hz tick: a per-resident in-flight path task, with the tick using the last path.
   - Keep H + N ≤ 31 (the Sense highlight cap).
6. **Perk readiness:** a special's nameplate role line shows its state, e.g. "SHERIFF · FREEZE READY" / "FREEZE USED", "NURSE · HEALS YOU" / "NURSE · READY IN 12s". Server attributes drive it; the server code that builds the nameplates updates them.
7. **Ambient civilians (AmbientService, NEW):** atmosphere only.
   - **Who:** trick-or-treater groups (2-3 kids in Part costumes: a ghost sheet, a witch hat, a pumpkin bucket) walking sidewalk loops, and porch hosts holding a candy bowl at lit houses. Start with `Config.ambient`: 3 groups plus 4 hosts.
   - **Where they live:** under `Workspace.Round` (sight, reach and prompt rays ignore it) in a folder that survives rounds. Build them ONCE per server and reuse them.
   - **Excluded from:** the "Resident" tag, Hunted(), targets(), the alarm, Candy and the winner tally. They have no prompts.
   - **Collisions:** a new collision group "Ambient" that collides with nothing but the world: not with GiantProp/giant, heroes, townsfolk or itself.
   - **Movement:** `Humanoid:MoveTo` along `layout.ambientRoutes`, no pathfinding, ticked at 2 Hz. Porch hosts stand at `layout.porchSpots`. If the layout lacks these fields, derive simple loops on the Maple Lane sidewalks (x = ±15) as a fallback.
   - **Big Mike:** when a Big Mike (AI or player) comes within 30 studs, they run and fade out, then come back 45 s later at a route point far from him.
8. **Tests:** rules.spec (residentsFor / specialsFor / maxFollowersFor / winner reachability), specials.spec (no hard 3-role or count assumptions broken), townmap.spec stays green.

## Track C: the map (workflow implementer C)
Owns: `World/MapBuilder`, `World/House`, `World/Props`, any NEW `World/*` modules, `client/TownMapGeo` / `TownMapDraw` / `TownMapLogic` (names, tints, kinds only), `tests/lune/townmap.spec`, `tools/place_lint.luau` if needed, and the map facts in README / CONTRACTS-V2 / GDD.
Must not touch: Config, services, Rules, Hud, Build's collision groups. If Config needs to change (for example `objectives.candyCount`), list it in the report.
1. **New district, "Harvest Road shops":** the cross street (comments and docs called it "Elm St"; never use "Elm Street", which is a horror-franchise name) is renamed **Harvest Road**.
   - **Buildings:** 4-5 single-storey shops in its free lots inside the existing hedge: x ±(70..100) and ±(150..180) on both sides of z -32..-8, avoiding houses 12/13/14 and Big Mike's house. Ideas (original names only):
     - Midnight Diner (booths, counter)
     - Gas & Go gas station (a canopy over pumps, a kiosk)
     - Pruitt's General Store (aisles; the Mayor's store)
     - Harvest Hardware
     - a small chapel (its steeple is decor, not walkable)
   - **Each building:**
     - giant-legal (12x14 doorways, interior lanes ≥ 5 studs, flat, nothing to stand on > 6 studs)
     - furniture in Models named exactly "Furniture"
     - ≥ 1 hiding spot built with `Props.closet` (a storage locker, a walk-in freezer, a confessional...)
     - item spots (house keys 201+)
     - resident spots (2 each: more homes for track B)
     - candy spots, ground patrol nodes and `tour` stops
     - a phone in 2 of them at most (each call is +30 alarm)
   - **Exterior:** storefront glass (CanQuery false, sills ≥ 4.5), SurfaceGui shop signs with LightInfluence 0, parked cars, a bus stop, benches, mailboxes, newspaper boxes, hydrants, power poles with wires, crosswalk paint, stop signs, and "MAPLE LN" / "HARVEST RD" street signs.
2. **A denser town:**
   - **Houses:** each house gets a seeded theme from a SEPARATE Random (never insert draws into the shared Random(1031)): siding/trim colours, porch decor (jack-o'-lanterns, fake tombstones, a Part-built skeleton, scarecrow, inflatable ghost, hay, string lights as Neon decor), yard items (mailbox, flower bed, bushes, a tree, swing set, kid bike, garden gnome, leaf piles) and some driveways with parked cars.
   - **Interiors:** add NON-BLOCKING decor (CanCollide false or the LowProp group: rugs, wall frames, lamps without lights, plants, books, dishes). Keep furniture positions so NavAudit's lanes hold.
   - **Streets:** hydrants, curb-parked cars, crosswalks, stop signs, benches, leaf piles, street trees with ≥ 9-stud gaps.
   - **Areas:**
     - park: playground and gazebo
     - woods: logs (LowProp), rocks, mushrooms
     - cemetery: tombstone variety and a mausoleum facade
     - pumpkin field: a farm stand
   - **Backdrop:** treeline and distant-house silhouettes OUTSIDE the hedge for depth, in a new top-level `Map.Backdrop` folder, which the town map ignores. They are anchored, with CanCollide/CanQuery/CastShadow false and a low part count.
3. **Budgets:**
   - total parts ≤ 5,000 (StreamingEnabled is off; about 2.4k today)
   - ≤ 8 NEW light sources (every light is a lit zone that weakens stealth: list them)
   - CastShadow false on small decor
   - Part-only (no unions or meshes)
   - the place file stays < 10 MiB
4. **Wiring:**
   - The Layout gets the new closets / itemSpots / phoneSpots / residentSpots / candySpots / patrol / tour entries.
   - It also gets two NEW fields for track B:
     - `ambientRoutes: { { Vector3 } }`: closed walking loops on sidewalks and paths, made of ground points at sidewalk height, never through buildings, doorways or props.
     - `porchSpots: { CFrame }`: doorstep standing spots facing the street at lit houses, clear of the 12-wide door lanes.
5. **Town map:** shops are Models in `Map.Houses` (they draw as buildings). New areas get `AREA_NAMES` / `AREA_TINT` entries. townmap.spec is updated.

## Track D: Dr. Theo Ashby, a caught hero returns as the town's Big Mike expert (Claude, after B and C land)
The owner asked for "a Dr. Loomis inclusion: someone can respawn as Loomis; cite the actual game" (2026-10-27). Loomis is a Halloween-franchise character: his name, look (trench coat and revolver), backstory and lines are protected, so we ship the MECHANIC under an original character.

**How the reference game does it** (Halloween: The Game; press and fan guides, no official rules):
- A reinforcements countdown runs. When it ends, CB radios on the map come online and a player calls Loomis.
- The first player who died respawns as Loomis, or the next to die if nobody has died yet. Escaped players don't (guides disagree).
- One guide says he spawns with a gun and 12 bullets. Shots only stagger Michael.
- Michael can cut a radio's power; a repair kit fixes it.
- While Loomis or the police stay near Michael, a handcuff meter fills. When it is full they down him and complete "Arrest", which ends the match on "MICHAEL DETAINED!".
- Sources:
  - https://www.gamesradar.com/games/horror/how-to-detain-michael-in-halloween-the-game/
  - https://allthings.how/halloween-the-game-how-to-arrest-michael-myers/
  - https://www.whisperofthehouse.com/halloween-the-game/how-to-arrest-michael-myers
  - https://halloween-thegame.wiki/guides/how-to-respawn-as-police

**Our version:**
- **Dr. Theo Ashby:** the retired town doctor who has studied the Big Mike legend for years. NOT someone who treated him as a child (too close to Loomis).
  - Costume: a Part-built tweed vest, round glasses, a notebook and a flashlight on the player's body (a `LoadCharacterWithHumanoidDescriptionAsync` description, like Big Mike's).
  - No trench coat, no revolver, no "evil" monologues.
- **Emergency radios:** 2 spots (in track C's buildings), dark until `ashby.radioDelay` (150 s) into the Hunt. Then the HUD shows "RADIO ONLINE" and the map marks them.
  - A living hero holds E for 5 s (reach as for phones; noise alerts Big Mike like a call).
  - Once per night.
- **Who returns:** the EARLIEST-caught hero still in the server, who has not escaped and has not used a Second Chance this night. If nobody is caught yet, the call is "pending" and the next hero caught returns as Ashby.
  - The respawn is at the hero spawn farthest from Big Mike (as `HeroService.Revive`), with a 2.5 s shield.
- **Ashby:**
  - A full hero (warn, rescue, hide, escape), with the attribute `Ashby` = true.
  - **Tranquilizer pistol tool:** 8 darts, range 70, 1.2 s cooldown. The client sends its aim point. The server checks it against the root facing (≤ 35°), line of sight from the guarded position, and Big Mike's guarded body within 4 studs of the aim ray. A hit stuns Big Mike for 2 s and adds sedation.
  - He is never offered a Second Chance.
- **Sedation (0..100), in pure Rules with a Lune spec:**
  - +10/s while Ashby is within 20 studs of Big Mike with line of sight; +20 per dart hit; −4/s otherwise.
  - When it is full AND Big Mike is stunned (dart, bat/pan or Sheriff), a "Sedate" prompt (hold 3 s, Ashby only) appears on Big Mike.
  - Completing it ends the night on a heroes' win, "BIG MIKE SEDATED!": the heroes still in town count as escaped, the townsfolk still in town as saved, and Ashby gets a Candy bonus.
- **Counterplay:** a player Big Mike can wreck a radio (hold 2 s) and take it offline for 60 s. The AI ignores radios. A player Big Mike's HUD shows the sedation meter.
- **Touches:**
  - a NEW AshbyService
  - Config `ashby`
  - Rules (sedation, who returns)
  - Props (radio, tool)
  - MapBuilder (radio spots)
  - HeroService (respawn hook)
  - RoundService (the new win)
  - Hud / TownMap (radio status, darts, meter)
  - KillerPlayerService (the radio wreck, the meter)
  - specs and docs

**Built and Studio-tested 2026-10-27 (docs/PLAYTEST-MCP-5.md):** the call, the return, darts, the sedation win and (2026-10-29) a player Big Mike's radio wreck all pass.
- New files:
  - `src/server/Services/AshbyService.luau`: radios, the call, who returns, darts, sedation, the Sedate win.
  - `src/server/World/AshbyKit.luau`: the radio set, the tranquilizer pistol, his description and costume.
  - `src/client/AshbyClient.luau`: aim and fire, plus the DARTS and SEDATION strip.
  - `tests/lune/ashby.spec.luau`: 43 checks.
- Edits:
  - Config `ashby`.
  - Rules: `sedationStep`, `sedationHit`, `dartHits`, `ashbyPick`.
  - Net: `AshbyFire`, plus the attribute contract.
  - HeroService:
    - `safestSpawn` and `backIntoTown` are shared by Revive and the new `Return`.
    - Catch never offers Ashby a Second Chance, and calls `AshbyService.OnCaught` after the offer.
  - PurchaseService: `UsedSecondChance`, `OfferOpen`.
  - RoundService:
    - `Sedated`: the night ends on "BIG MIKE SEDATED!" and the heroes win.
    - `AshbyService.HoldsRound` keeps the night open while a caught last hero is on the way back.
  - ResidentService: `SaveAll`.
  - KillerService: a longer, later stun is no longer cleared by an earlier one's timer.
  - client Prompts: `For = "Ashby"`.
  - Hud: the results title.
  - TestHooks: `ambient`, `ashby`, `radioOnline`, `sedation`, `stun`.
- Choices the plan left open:
  - **Timing:** Ashby returns no sooner than the catch jumpscare plus the lobby respawn (`round.caughtLobbyDelay` + 0.6 s).
  - **Waiting on a paid revive:** a hero still deciding on a paid Second Chance is waited for. They are never skipped while deciding.
  - **Sedate hold:**
    - Starting the hold keeps Big Mike stunned for the hold, once per stun. A dart stuns 2 s and the hold is 3 s.
    - A failed hold costs nothing except the stun.
  - **Darts:**
    - A dart on an already-stunned Big Mike adds sedation but doesn't renew the stun.
    - The pistol is removed when it runs out of darts, so he can pick up a bat.
  - **Radio spots:** `layout.radioSpots` sits on the Gas & Go and Harvest Hardware counters (Shops `radio` anchor, wired in MapBuilder). Neither shop has a phone.

## Then (Claude)
- check_game, then a Studio play-test:
  - NavAudit (0 unreachable) and its walk test (0 stalls)
  - the flashlight visible with the owner's avatar
  - prompts, ambient townsfolk, and the part and light counts
  - screenshots
- After that, the store art (re-run `wf_620df7bd-e2e` from its cache) once the new town is in.
- The owner then gets the choice of a staging publish, and later a production publish (each needs the owner's yes).
