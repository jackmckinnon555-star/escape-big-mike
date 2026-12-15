# Playtest MCP-6: v4, more to do and a scarier Big Mike (Studio, local file, 2026-11-02)

**Setup:**
- Build: the v4 source (tracks E-H, `docs/V4-PLAN.md`), pushed into my local test window `ebm-v4.rbxl` (PlaceId 0) with `tools/studio_mcp.py sync` (all 59 scripts, match=true; the four new modules were created empty first).
- How it was driven: Studio MCP. TestHooks set up the scenarios. Every prompt was a real client hold (`InputHoldBegin` for the prompt's full HoldDuration), and the abilities and sprint were real key presses.
- Night types: solo heroes against the AI Big Mike (frozen with `killers false` for the scare checks), then `forceKiller` on the solo player for a player Big Mike.

| # | Check | Result |
|---|---|---|
| 1 | Offline gates (`check_game.py`): format, lint, types, 7 Lune specs (guard +14 v4 checks: loadedSpeed, the field lane), build, place lint, size 421 KiB, factory | PASS |
| 2 | Boot: 21 services, 3,954 parts. PowerService puts 38 electric lights in 3 sectors (10 / 20 / 8). 15 parked cars armed; the police cruiser is not one of them. The tractor stands at (-170, 2.4, -144) and the hedge gap is solid | PASS |
| 3 | A night's items: 4 gas cans (3 + 1 spare) and 3 firecracker bundles at free item spots, beside the usual weapons and kits | PASS |
| 4 | **Blackout:** all 38 lamps go dark, PowerOut, 4 fuses spawn, the 3 box prompts turn on, and heroes get "THE POWER'S OUT!" | PASS |
| 5 | **Fuse box:** a real 4 s hold at the west pole box with a fuse. "power 1/3", that sector's 10 lamps back on, its lamp green, the fuse used, +10 Candy. The HUD reads "POWER OUT - FUSE BOXES FIXED 1/3" | PASS |
| 6 | **Presence**, on the hero's client, with Big Mike 18 studs away: lamps within 40 studs drop to 0.18-0.25 brightness and flicker, a lamp 50 studs off is untouched. The fog goes 0.36 → 0.53 | PASS |
| 7 | **The stare:** his neck (an AnimationConstraint on the R15 rig) turns 44° toward the hero and tilts 12° down. Held on the hero: FOV 70 → 62, heartbeat 0.81, static 0.21, and the toast "He's looking right at you." (once per 20 s) | PASS |
| 8 | **AI roar** (TestHooks `roar`): the hero, 18 studs away in his sight, is staggered (StaggerUntil +1.6 s). On their client WalkSpeed is 6 (12 × 0.5) with "STAGGERED BY THE ROAR!", and 12 again after | PASS |
| 9 | **Car alarm:** a real 0.6 s hold at the red car on Maple Lane. The tail lights flash neon, "The alarm is wailing...", and the prompt goes inactive for the night. With Big Mike 143 studs away (radius 130) he keeps patrolling; at under 130 he turns to Investigate | PASS, after fix 2 |
| 10 | **Firecracker:** held out, thrown 25 studs ahead. Uses 2 → 1 ("Firecracker x2" → "Firecracker"), and it bangs after its 1.2 s fuse. A throw aimed behind the hero is refused: "Face the way you want to throw it." | PASS |
| 11 | **Gas can:** Carrying = true, and a second can is refused (one at a time). The HUD reads "CARRYING GAS". Real Shift + W: WalkSpeed stays 9.6 (12 × 0.8), with no sprint FOV kick | PASS |
| 12 | **Tractor:** three real 3 s pours give FUEL 1/3, 2/3, 3/3 (Carrying clears after each), the gauge goes red, amber, green, and the prompt turns into "Start the tractor" (5 s). The HUD reads "TRACTOR FUEL 3/3 - START IT!" | PASS, after fix 1 |
| 13 | **Break-out:** a real 5 s start. It drives 30 studs west in 4 s, the hedge gap goes non-solid as the nose reaches it, it stops in the exit lane at x -200, TractorGone is set, and heroes get "The west hedge is down!" plus a FIELD EXIT ping | PASS |
| 14 | **Field escape:** the hero walks (Humanoid:MoveTo) from the field through the gap. The movement guard never snaps them, they escape at x ≈ -187, and Nurse Ivy, following, is rescued ("got Nurse Ivy to safety!") | PASS |
| 15 | **Night cleanup:** the tractor home with an empty tank, the gap solid, the prompt "Pour fuel" and inactive, all 38 lamps lit, every car re-armed | PASS |
| 16 | **Player Big Mike:** his HUD shows "LIGHTS OUT READY (G)" and "ROAR READY (R)", and the key hint lists both. A real **G** kills the one lamp in range (the toast, a 45 s cooldown). A real **R**: WalkSpeed 0 during the wind-up, 13.5 after, a 40 s cooldown. The labels count down | PASS |
| 17 | **NavAudit:** the giant's pathfinder reaches all 245 spots with the tractor and the split hedge in place | PASS, 0 unreachable |
| 18 | **Walk test:** the real giant rig walked all 190 tour stops in 461 s | PASS, 0 stalls, 0 failures |
| 19 | Console | clean (the known stand-in-avatar asset warning only, as in MCP-4/5) |

## Fixed during this test
1. **The tractor sank 2.4 studs into the ground** (check 12). TractorService pivoted the model to the layout's ground CFrame, but the pivot is the body's centre. It now keeps the pivot it was built with.
2. **"Get closer to the car." at 5.6 studs** (check 9). The reach ray (`Nav.reachable`) ran into the car's own solid body. Cars and the tractor now pass their own model in the ignore list, as the function intends.
3. **Wording:** "1 lights died" now reads "1 light died".

## Not covered here (next)
- **Hiding with a gas can** (HideService refuses: "A gas can won't fit in a wardrobe.") was not run; the check sits before the reach wait.
- **The owner's live retest on staging**, under real network jitter and with real players:
  - every new E prompt (fuse box, car, tractor), and the firecracker aim on touch and gamepad;
  - the scares as a player sees them (the stare's head turn, the presence flicker, the lullaby);
  - a player Big Mike's Roar against moving heroes.
