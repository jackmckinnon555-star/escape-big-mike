# Playtest MCP-2: Studio, local file (PlaceId 0), 2026-10-13

v2 adds the town map, Candy shop + Robux, the giant Big Mike, special townsfolk, and fixes for the 19 confirmed
findings of the v2 integration review. Driven over Studio MCP: `TestHooks`, real held-E prompt presses, real GUI
clicks (`instance_path`), screen captures. Solo play; data on ProfileStore.Mock; Robux purchases are Studio
simulations (product ids are 0 until staging).

## v2 features (verified while building, 2026-10-12/13)

| # | Check | Result |
|---|---|---|
| 1 | Full town map (M): townsfolk, gold special marker "MAYOR - Mayor Pruitt", SAFE ZONE, EXIT (locked until the police come), unused phones | PASS |
| 2 | Minimap in town; in-world guide to the safe zone while leading townsfolk, to the exit once the police are here | PASS |
| 3 | Candy Shop UI (Candy tab: skins, flashlights, trails; equip) and Robux tab (passes + candy packs) | PASS |
| 4 | Height normalization: tall avatars scaled to 5.8 studs (hero measured 5.82); Big Mike 1.8x a hero's body, 2.2x overall | PASS |
| 5 | Nav audit: a giant Big Mike reaches every target (206 checked, 0 unreachable); walk test 153 stops, 0 stalls | PASS |
| 6 | Specials: Sheriff stuns Big Mike once, Nurse heals her hero, Mayor adds +50 alarm on rescue (rules in the `specials` Lune suite; the markers and nameplates checked in Studio) | PASS |

## Review fixes, re-tested on the rebuilt place (2026-10-13)

| # | Check | Result |
|---|---|---|
| 7 | Phone, real held E (3 s) from inside the room: alarm 0 -> 30 | PASS |
| 8 | Phone through a house wall (5 studs, other side): the server refuses (alarm unchanged) | PASS |
| 9 | ...and the prompt no longer shows there (client mirrors the server's reach check; see below) | PASS (after fix) |
| 10 | Item, real held E: Baseball Bat into the Backpack, removed from the world | PASS |
| 11 | Wardrobe, real E press from the front: Hidden = true; leave -> Hidden = false | PASS |
| 12 | Wardrobe from behind, through the house wall: Hide and Search prompts hidden | PASS |
| 13 | Warn -> Following (townsperson placed next to a wardrobe) | PASS (after fix) |
| 14 | Second Chance: last hero caught with 200 s left -> the night is held -> real click on Buy -> revived as a hero, health 1, 234 studs from Big Mike | PASS |
| 15 | Second Chance in the last 60 s is not offered (by design: "Too close to dawn") and the night ends | PASS |
| 16 | Player Big Mike after rapid skips (Results -> Intermission -> HeadStart in about a second): giant (10.4 studs), tagged, at his spawn, frozen; Hunt -> unfrozen, speed 13.5 | PASS (after fix) |
| 17 | Big Mike's character replaced mid-hunt (out-of-band respawn): the AI takes over (1 AI killer), player -> Lobby, the night keeps a Big Mike | PASS (new guard) |
| 18 | Police -> escape road: Escaped, night ends in Results, +28 candy (leaderstats and RoundCandy) | PASS |
| 19 | Console: clean (only the expected ProfileStore Mock notice) | PASS |
| 20 | `check_game.py escape-big-mike`: ALL GATES PASS (format, lint, strict types, 5 Lune suites, build, place lint, size 270 KiB, factory) | PASS |

**Fixed during this test:**
- **Prompts through walls (UX).** The server already refused a press made through a wall, but the prompt still
  showed and filled for 3 s, then did nothing. `client/Prompts` now runs the same check as `Lib/Nav.reachable`
  (a low level ray, ignoring characters, the round folder and furniture) 5x a second for prompts in range, and hides
  a prompt the server would refuse. Wardrobe prompts carry `ReachAt` / `ReachExit` attributes so the client
  measures from the same point as `HideService`.
- **Wardrobes count as furniture** for reach (like couches and tables). A wardrobe between a hero and a townsperson
  no longer blocks Warn; the house walls behind still do.
- **Lobby-respawn race.** A lobby respawn still loading when the next night made that player Big Mike landed after
  his and replaced the giant, leaving a night with no Big Mike. Normal timing (10 s results + 20 s intermission)
  makes this practically unreachable; rapid test skips hit it. `HeroService` now tracks lobby respawns in flight
  and `KillerPlayerService.Become` waits them out. Any character swap mid-night is now handled like Big Mike's
  death: the AI takes over.

**Not yet tested (needs 2+ real clients or a device):** a player Big Mike searching a wardrobe a real hero hides
in; two humans in a chase (latency); the AI takeover when the Big Mike player actually leaves; phone touch layout;
real Robux purchase prompts (need staging product ids). Use Studio -> Test -> Clients and Servers, or staging.
