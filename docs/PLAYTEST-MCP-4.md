# Playtest MCP-4: two players, local server (Studio 0.743, local file, 2026-10-19)

This is STAGING.md step 4's 2-client test, run with Studio's own multi-client mode: Test → Start Test Session →
Server and Clients (F7), then Test → Add Clients twice. Two stand-in players joined, Player1 (-1) and Player2 (-2), each in
its own client window. The Studio MCP drove each data model: server `Server`, Player1's client and Player2's client.
- Player1 was picked as Big Mike: the weighted killer pick, and `forceKiller` on the second night.
- Real clicks and key presses went to the owning client.
- Snap-backs are counted by the movement guard (`GuardSnaps`).

| # | Check | Result |
|---|---|---|
| 1 | Two players join a local server; the next night picks Player1 as Big Mike, Player2 as a hero | PASS |
| 2 | **Player Big Mike slashes a real hero** (6 studs, a real click on Player1's client): hero health 2 -> 1, Player2's client gets the Hit | PASS |
| 3 | **The reap renders on the OTHER player's screen:** Player2's client saw Big Mike's hand go rest (3.3,-2.1) -> drawn out right (5.6,0.6) -> swept across in front (0.5,1.1,-3.1) -> held | PASS |
| 4 | **Hero hides, Big Mike searches:** Player2 hides in House_3's wardrobe through the real HideService checks; Player1 sees only "Search" (not "Hide") and holds E; the (wounded) hider is dragged out and caught | PASS |
| 5 | **Big Mike's player leaves mid-hunt** (kicked): an AI Big Mike (Pumpkin) takes over where he was and patrols, the night carries on, and Player2's client sees the AI | PASS |
| 6 | Movement guard during all of it: Player1 0 snaps, Player2 0 snaps | PASS |
| 7 | Server console: clean except `rbxassetid://203785492 ... Asset type does not match`. That id is not in this game's source and appears only with Studio's stand-in test avatars | NOTE |

**Fixed after this test:** after a takeover the head-start banner still named the departed player ("Player1 moves in
..."). `KillerPlayerService.Abandon` now clears `KillerName`. The fix is in source (gates pass); it reaches staging
with the next `publish_places.py` run.

**How to run it again:** keyboard focus must be in Studio (activate the window first). F7 starts the session.
`Test → Add Clients` adds one client per click (the menu toggles: click once to focus, once to open). Close the
session's `Server` / `Place1` windows afterwards.
