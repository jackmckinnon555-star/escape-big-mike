# Playtest MCP-1: Studio, local file (PlaceId 0), 2026-10-12

Driven over Studio MCP: `TestHooks`, real mouse clicks and key presses, and screen captures. Solo play, so the
player Big Mike was tested with `forceKiller` on a hero-less round. Data on ProfileStore.Mock.

| # | Check | Result |
|---|---|---|
| 1 | Boot: 12 services, map built | PASS: 2,382 parts in 0.02 s, console clean |
| 2 | Round flow Intermission → HeadStart → Hunt → Results → Intermission | PASS |
| 3 | 6 townsfolk spawn in different houses; AI Big Mike (R15, Pumpkin) dormant in his house | PASS |
| 4 | Warn → follow → escort ~140 studs → rescued at the ambulance (Rescued = 1) | PASS |
| 5 | Bat: real click swings, stuns AI Big Mike, uses 2 → 1, +5 candy | PASS |
| 6 | AI hit: wounded (health 1, speed boost), second hit 1.6 s later → caught, jumpscare, lobby respawn | PASS |
| 7 | Results winner rule (1 saved vs 6 lost → Big Mike) | PASS |
| 8 | Player Big Mike: costume on an R15 body 7.8 studs tall, frozen in head start, killer HUD | PASS |
| 9 | Sense (F): 2 sensed, highlight through a wall, 28 s cooldown | PASS |
| 10 | Slash (click): townsperson caught, Lost = 1, Catches = 1, +4 candy, +25 Dread | PASS |
| 11 | Stalk (hold Q): Dread 25 → 52 in 3 s with one person in view; speed 8, back to 13.5 on release | PASS |
| 12 | Prompt filter: killer sees 25 Search / 0 Hide prompts | PASS |
| 13 | Townsperson spots Big Mike → scream toast, alarm +10, flees | PASS |
| 14 | Alarm 30 → 100 → police in 40 s; arrival opens gate 95°, clock → 87 s; exit road → Escaped | PASS |
| 15 | Killer's costume removed at round end (respawned as their own avatar, role Lobby) | PASS |
| 16 | Wardrobe hide: camera peeks through the slats; vignette capped while hidden | PASS (after slat/camera fix) |
| 17 | 10 licensed sounds load-audited (ContentProvider) | PASS: all Success |
| 18 | Group bonus: the owner's account (already in Do It Different Studios) is verified at join; one-time 100 Candy granted once, not twice | PASS |
| 19 | Group bonus +10%: 10 one-candy pickups as a member = +11 (exact; the fraction carries over) | PASS |
| 20 | Join card: shows in the lobby for non-members (`+10% Candy  Join  x`), hidden in town and for members | PASS |

**Fixed during the test:** Big Mike scaled 1.25 → 1.35. The pumpkin light moved in front of the face (the shell was
blowing out). The ambulance light bar was softened. The camera resets behind the character after a jumpscare.
Wardrobe slats are thinner with wider gaps, and the peek camera sits further back. The results card now clears a caught/escaped overlay still on screen. The group bonus started as ceil(n x 1.1), which made a 1-candy pickup worth 2; it's now an exact +10% with the fraction carried.

**Not yet tested (needs 2+ real clients):** a hero hiding while a *player* Big Mike searches the wardrobe; two
humans in a chase (latency feel); the AI takeover when the Big Mike player leaves; touch-button layout on a phone.
Use Studio → Test → Clients and Servers (2 players), or a staging server.
