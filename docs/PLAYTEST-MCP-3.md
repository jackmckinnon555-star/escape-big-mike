# Playtest MCP-3: anti-cheat guard, sickle reap, reach (Studio, local file, 2026-10-14)

Before the first staging publish, the 2026-10-13 readiness audit (8 agents, each dimension adversarially verified)
found movement-guard holes, an IP likeness risk and runbook gaps. They were fixed, then reviewed by 3 adversarial lenses
(exploit closure, false positives, regressions). This pass checks the result in Studio. It ran in a separate test
window (a copy of the build), so the window kept for the publish was never touched. Real held keys and clicks
throughout; snap-backs are counted by `HeroService.GuardSnaps` (TestHooks `state` / `guard`).

| # | Check | Result |
|---|---|---|
| 1 | Hero walk 3 s, sprint 6 s, walk 3 s (real W/Shift): 195.7 studs (expected ~198) | PASS, 0 snaps |
| 2 | Sprint until the client's stamina runs out (15 s): 21-22 studs/s, then walking 12, short re-sprints as it regenerates; the server's stamina copy never cut in first | PASS, 0 snaps |
| 3 | Leave a wardrobe and walk straight off | PASS, 0 snaps |
| 4 | **Cheat:** leave a wardrobe, then the client teleports itself 60 studs within the 1.5 s grace: ignored during grace, snapped back to the exit, the blinked position never trusted | PASS (1 snap, as intended) |
| 5 | After that snap-back, trust returns (a hide request succeeds) | PASS |
| 6 | Phone, real held E (3 s) inside the room: alarm 0 -> 30 (prompt reach now uses the guard's trusted position) | PASS |
| 7 | Second Chance revive, then sprint off at once with the revive boost: 53.5 studs in 3 s | PASS, 0 new snaps |
| 8 | Hero stands and jumps on a car roof (root y 8.7), then jumps off | PASS, 0 new snaps |
| 9 | Sprint into the closed gate: stopped by the gate at z -182.3 (gate line -183) | PASS, 0 new snaps |
| 10 | Police -> gate opens -> run through -> Escaped, the night ends | PASS |
| 11 | Player Big Mike: walk 13.5-14 studs/s, Stalk (hold Q) exactly 8 | PASS, 0 snaps |
| 12 | Big Mike slash at 6 studs (target anchored so it can't flee mid-test): caught | PASS |
| 13 | Slash across furniture (a House_2 table between them, 8 studs): caught | PASS (after fix) |
| 14 | Slash through a house wall (7.5 studs): swing fires, nobody caught | PASS |
| 15 | Sickle reap drawn on the client (hand relative to torso): rest (3.3,-2.1) -> drawn out right (5.5,1.5) -> swept across in front (0.5,1.1,-3.1) -> rest; the server still waits the full wind-up | PASS (after fix) |
| 16 | Redesigned default Big Mike: vine-olive overalls, curved sickle (screen capture) | PASS |
| 17 | Console clean; `check_game` ALL GATES PASS (6 Lune suites incl. the 108-check guard spec) | PASS |

**Fixed during this pass:**
- **The slash never animated.** Avatars now use AnimationConstraint joints, and each client animates characters
  itself, so arm poses set on the server (C0 or attachments) never showed. `KillerRig.swing` now only marks the swing
  (`SwingAt`/`SwingFor` on the model) and the new `client/KillerSwing` draws the reap on every client by overriding
  the shoulder's `Transform` each frame.
- **Furniture blocked blows.** `Nav.reach` (slash, bat/pan stun, Sheriff stun) cast its low ray through tables and
  couch backs. It now ignores the same furniture prompts do (`Nav.setFurniture`, registered by MapService). Walls
  and closed windows still stop it (check 14).
- `HeroService.GuardSnaps` / `GuardInfo` plus the TestHooks `guard` command, to see the guard from tests.

**Test notes:** townsfolk run from Big Mike within seconds, so slash tests anchor the target first. Requiring a
service from the MCP command bar gives a separate, uninitialised module copy: read live state through TestHooks.

**Not yet tested:** two real clients (latency between a player Big Mike and a hero, the AI takeover when he leaves),
a phone, real Robux prompts, and asset loading inside the group-owned universe (STAGING.md step 4).
