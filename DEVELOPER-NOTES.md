# Spooky Season (Escape Big Mike)

Public name **"Spooky Season (Escape Big Mike)"** (the owner, 2026-10-19). The slug stays `escape-big-mike`, and the
staging experience keeps its "Escape Big Mike [STAGING]" name. An asymmetric Halloween horror game for Roblox. **One player is Big Mike, a giant twice a hero's height; everyone
else is a Hero** trying to save the townsfolk of Maple Lane. The loop is modelled on *Halloween: The Game*
(IllFonic, 2026): 1 killer vs heroes, NPC townsfolk to warn and escort, police you call in, a killer who hunts from
the shadows. The setting, characters, names, art and audio are all original or licensed. Nothing is taken from that
game or the film series (see **IP** below).

## The match (one "night", 6 minutes)
| | Heroes | Big Mike |
|---|---|---|
| Goal | Save people: escort townsfolk to the **ambulance / SAFE ZONE** (south), escape through the **north gate** once the police arrive, or through the **west hedge** behind the old tractor | Catch heroes and townsfolk |
| Moves | <ul><li>Sprint with stamina, flashlight, hide in wardrobes</li><li>**Warn** townsfolk (they follow you)</li><li>**Call the police** from phones (houses, the diner, the store)</li><li>Swing a **bat/pan** to stun Mike</li><li>**First Aid Kit** heals a wound</li><li>v4: **fix fuse boxes** in the blackout, set off **car alarms**, throw **firecrackers**, fuel and start the **old tractor**</li></ul> | <ul><li>**Slash** (cooldown)</li><li>**Stalk** (slow + silent, fills **Dread**)</li><li>**Sense** (see everyone nearby through walls)</li><li>**Search** wardrobes</li><li>v4: **Lights Out** and **Roar**</li></ul> |
| Health | 2 hits: wounded (short speed burst), then caught. **Second Chance** (Robux) once a night | Unkillable; stuns stop him for 3 s |

- **Dread tiers:** I (start), then II (faster walk, quicker slash), then III (every slash catches, for 60 s, then back to II).
  Stalking fills Dread for every hero in view, and half as fast for every townsperson.
- **Townsfolk:** the town scales with the heroes: **8** for 1-3 heroes, **10** for 4-6, **12** for 7 or more (one per
  home, and never more than 31 heroes and townsfolk together). A hero leads 2 at once, 3 when the town has 10 or more
  or when playing solo. A solo night needs 4 rescues plus an escape to win.
- **Shadows:** townsfolk spot Big Mike from 55 studs in the light, but only 22 in the dark or while he stalks. When
  one sees him they scream: every hero gets a ping on his position, and the police alarm rises.
- **Special civilians:** 2 of the townsfolk each night (3 when the town has 10 or more), shown as gold stars on the
  map. Rescuing one pays +30 Candy instead of +10. The line under a special's name says whether the perk is ready
  ("SHERIFF · FREEZE READY", "NURSE · READY IN 12s").
  - **Sheriff Dale** stuns Big Mike once while following you.
  - **Nurse Ivy** patches up her wounded hero.
  - **Mayor Pruitt**, when rescued, brings the police running (+50 alarm).
- **Ambient townsfolk** (atmosphere only): 3 groups of trick-or-treaters in costumes walk the sidewalks and 4 porch
  hosts hand out candy at lit houses. They run off when they see Big Mike near (30 studs, 12 while he stalks or stands
  in the dark; never through walls) and come back 45 s later. They can't be warned or caught, nobody bumps into them,
  and they never count for the alarm, Candy or the winner.
- **Police:** a phone call adds +30 to the alarm, a scream +10 (at most once every 6 s, town-wide) and a townsperson
  caught +5. At 100% the police are dispatched and arrive 40 s later. The gate then opens and the clock drops to at
  most 90 s. Townsfolk walked out of the open gate count as rescued.
- **Dr. Theo Ashby** (v3; `AshbyService`, `Config.ashby`): the retired town doctor who has studied the Big Mike
  legend for years.
  - **The call:** two emergency radios (the Gas & Go and Harvest Hardware counters) come online 150 s into the night.
    A hero holds E for 5 s to call him, once a night; Big Mike hears it like a phone call.
  - **Who comes back:** the **earliest-caught hero** returns as Ashby, the next one caught if nobody is yet. A hero who
    took a Second Chance tonight is never picked, and one still deciding on a paid Second Chance is waited for.
  - **How he plays:** a full hero, unhurt, with a tranquilizer pistol (8 darts, 70 studs; a hit stuns Big Mike 2 s and
    adds +20 sedation). His presence within 20 studs adds +10/s, and the meter wears off at 4/s.
  - **The win:** a full meter on a stunned Big Mike lets Ashby hold E to **sedate** him. That ends the night as a
    heroes' win, "BIG MIKE SEDATED!": everyone left in town is saved.
  - **Counterplay:** a player Big Mike can wreck a radio (hold E 2 s, dead for 60 s) and sees his sedation meter.
  - **Origin:** the mechanic is borrowed from *Halloween: The Game*'s radio-called Loomis respawn. The character, look,
    name and words are ours (see IP).
- **v4: more to do** (`docs/V4-PLAN.md`; owner, 2026-11-02):
  - **Blackout** (`PowerService`, `Config.blackout`): 100-140 s into the Hunt every electric light in town dies (fire
    stays lit) and 4 **fuses** turn up in houses. A hero with a fuse holds E 4 s at one of 3 **fuse boxes** (two
    Harvest Road power poles, the Gas & Go wall) to bring its third of the town back (+10 Candy). The dark is real:
    townsfolk spot Big Mike later in it.
  - **Car alarms** (`DistractionService`, `Config.distract`): hold E at any parked car (not the police cruiser), once
    per car per night, from the Hunt on. Its lights flash and it wails for 9 s; an AI Big Mike within 130 studs comes
    to look, a player Big Mike gets a "CAR ALARM" ping.
  - **Firecrackers:** 3 bundles of 2 a night at item spots. Hold one out and click to throw (45 studs, the way you
    face); it bangs 1.2 s later and pulls Big Mike the same way ("BANG" ping).
  - **The old tractor** (`TractorService`, `Config.tractor`): it sits at the pumpkin field's west edge, out of gas. 4
    **gas cans** (3 needed, 1 spare) turn up at item spots. A carrier can't sprint (walks at 0.8x) or hide. Hold E 3 s
    to pour, then 5 s to start it: it roars (Big Mike hears), ploughs through the west hedge and opens the **field
    exit**, police or not. Townsfolk walked out behind you are rescued.
- **v4: a scarier Big Mike:**
  - **Presence:** lights within 40 studs of him flicker and dim, and die within 16 (flashlights too). The fog closes in
    with your heartbeat, and phones, radios and parked cars near him crackle with static.
  - **The stare:** his head slowly turns to the nearest hero he can see (60 studs). Held on you, your heart jumps, your
    view squeezes and darkens, static whispers: "He's looking right at you."
  - **Lights Out** (player Big Mike, G / L1): the electric lights within 45 studs die for 20 s (45 s cooldown).
  - **Roar** (player Big Mike, R / R1; the AI roars when a chase starts after 20 s without seeing anyone): he stands
    for 0.8 s, then heroes he can see within 30 studs are staggered to half speed for 1.6 s with a shaking view, and
    townsfolk within 40 scatter (even from the hero they follow). 40 s cooldown.
  - **Sounds:** he hums a lullaby while he stalks (close by only), and his roar carries over the whole town when he
    catches a hero.
- **Winner:** the Heroes if saved (escaped heroes + rescued townsfolk) ≥ lost (caught heroes + caught or abandoned
  townsfolk); otherwise Big Mike. Sedating Big Mike is an outright heroes' win.
- **Who plays Big Mike:**
  - A weighted rotation among players with **BIG MIKE QUEUE: ON** (lobby button). Your weight grows every round you
    play as a hero. **The role can't be bought.**
  - A **solo player**, or a server where nobody volunteers, faces an **AI Big Mike** (sight cones, hearing, wardrobe
    checks, stalking relocation).
  - If the Big Mike player leaves or resets, even during the head start, an AI in his mask takes over.

## The town
- **Maple Lane** runs north-south from the ambulance (south) to the gate (north). **Harvest Road** crosses it (a
  four-way stop with crosswalks). Big Mike's house is on Harvest Road, west.
- **Harvest Road shops** (v3): Maple Hill Chapel, Pruitt's General Store, the Gas & Go, Maple Moon Diner and Harvest
  Hardware. Each has a hide spot, an item, townsfolk, candy and a second door. The diner and the store have phones
  (11 in town).
- **Areas:** cemetery, pumpkin field, park, woods and the community garden. Houses each have their own look and
  Halloween dressing. A treeline and house silhouettes beyond the hedge are scenery only.

## Town map: where to save
- **M** / gamepad **Select** / the **MAP** button (left edge) opens the full town map. A **minimap** (right edge)
  shows during a night.
- The map shows the **SAFE ZONE** ("SAVE TOWNSFOLK HERE"), the **EXIT** (locked until the police arrive), you, other
  heroes, unused phones and scream alerts.
- It also shows every **civilian**: white, yellow while following, orange while fleeing.
- **Special civilians** are gold stars with role and name; the side panel lists each one's status.
- While you lead townsfolk, a green **beacon** stands over the ambulance and an on-screen **arrow** points to it.
  Once the police are here, both point to the exit.
- Big Mike's own map shows the town and zones but never where people are.

## Points, shop and Robux
- **Candy** is the points currency. You earn it for pickups, rescues (+10, specials +30), calls, stuns and escapes;
  as Big Mike, for catches and wins. The results card shows "+N candy" per player.
- **Candy Shop** (SHOP button, lobby only):
  - Big Mike masks: Patchwork 1,500, Harvest Scarecrow 3,000, Bone Mask 5,000.
  - Flashlight colours, from 300.
  - Trails, from 800.
- **Robux** (`src/shared/Config/Products.json`):

  | Item | Robux | What it is |
  |---|---|---|
  | VIP pass | 499 | +25% Candy, Inferno Pumpkin mask, VIP Gold flashlight, VIP tag |
  | 2x Candy pass | 199 | Doubles every Candy reward |
  | Monster Pack pass | 299 | Wraith mask + Spectral trail |
  | 500 / 1,500 / 5,000 Candy | 49 / 129 / 349 | Candy packs (5,000 is the BEST VALUE) |
  | **Second Chance** | 25 | Offered the moment Big Mike catches you. You return to town wounded, once a night. Never in the last minute or after the police arrive. The night waits (bounded) while a last hero decides |

- Bonuses stack: VIP ×1.25 · 2x ×2 · group ×1.1.
- **Nothing is random**, and nothing sells the Big Mike role or a better chance at it. PolicyGate is the single
  switch any future paid-random item must pass.
- Receipts are idempotent: a grant is acknowledged only once it's in the saved profile. A paid Second Chance that
  can't revive refunds 150 Candy.
- **All Robux ids are 0** until the items are created on staging (`docs/STAGING.md`). Until then Studio simulates
  purchases through the real grant path, and live servers say "Coming soon".

## Controls
| | Keyboard / mouse | Gamepad | Touch |
|---|---|---|---|
| Hero | Shift sprint · F flashlight · E use/hide · 1-2 items, click to swing or throw · M map | L3 · Y · X · B leaves a wardrobe · Select map | RUN / LIGHT buttons, prompts, MAP |
| Big Mike | Click slash · hold Q stalk · F sense · G lights out · R roar · E search wardrobe · M map | R2 · L2 · Y · L1 · R1 · X · Select map | SLASH / STALK (toggle) / SENSE / DARK / ROAR buttons, MAP |
| Lobby | SHOP · MAP · BIG MIKE QUEUE | D-pad Left shop, L1/R1 tabs, B closes | buttons |

## Run it
- **Build + open:** run `rojo build default.project.json -o build/escape-big-mike.rbxl`, then open the file in Studio.
  The map is built at runtime, so Edit mode shows only the baseplate and lobby spawn. Press Play.
- **Live sync:** launch config `rojo-escape-big-mike` (port 34880), then Studio → Plugins → Rojo → Connect.
- **Without Rojo:** `tools\.venv\Scripts\python.exe ..\tools\studio_mcp.py sync <game dir> <files> --studio escape-big-mike`.
  This only updates scripts that already exist; new modules need a rebuild.
- **Gates:** `D:\Claude\rbx-games\tools\.venv\Scripts\python.exe D:\Claude\rbx-games\tools\check_game.py escape-big-mike`.
  It runs format · lint · strict types · 6 Lune specs · build · place lint · size · factory lint.
- **Studio test hooks** (server context, Studio only):
  - Call them as `game.ServerStorage.TestHooks:Invoke(cmd, ...)`. Commands:
    - Round: `state`, `skip`, `setTime`, `forceKiller`, `killers`, `killerTo`, `alarm`, `police`.
    - Heroes: `give`, `hit`, `follow`, `tp`, `catch`, `hide`, `leave`.
    - Shop: `shopBuy`, `shopEquip`, `product`, `pass`.
    - Other: `navAudit`, `group`.
  - `forceKiller` with your own UserId lets one player test Big Mike solo; a hero-less round runs on the clock.
  - `tp` sets the root at the given Y; use about 6.7 for the giant.

## Layout
```
src/shared   Config/ (init: every number; Group.json; Products.json), Net (remotes + attribute contract),
             Rules, SpecialsLogic, Catalog (pure, Lune-tested), GroupBonusLogic
src/server   init.server (bootstrap) · Lib/ Nav (NPC pathing + sight), NavAudit (giant reachability + walk test) ·
             World/ Build, Props, House, HouseDecor (each house's seeded look), Shops (Harvest Road shops),
                    Backdrop (scenery beyond the hedge), MapBuilder (Maple Lane + lobby), KillerRig (giant + 6 masks) ·
             Services/ RemoteGate, DataService (ProfileStore; Mock in Studio), GroupBonus, PolicyGate,
                       PurchaseService (Robux), ShopService (Candy shop + cosmetics), MapService, RoundService,
                       HeroService, HideService, ObjectiveService (alarm/police/gate/candy), ItemService,
                       ResidentService (townsfolk + specials), AmbientService (trick-or-treaters + porch hosts),
                       KillerService (AI Big Mike), KillerPlayerService, TestHooks
src/client   Hud, Controls, Prompts (role-filtered prompts), Fear (heartbeat/vignette/jumpscare/footsteps/sense),
             TownMap + TownMapDraw/Geo/Logic/Guide, ShopUi, GroupBonusClient, Sounds, Ui
tests/lune   rules · specials · catalog · townmap · groupbonus · guard   ·   tools/place_lint.luau
```

## Group bonus (factory rule)
This game uses the factory's group-join bonus (`templates/group-bonus`).
- Verified members of **Do It Different Studios** (129038546) get **+10% Candy** on every payout and a one-time
  **100 Candy**.
- The join card shows only in the lobby. Membership is verified server-side; a client hint never grants anything.
- Configure it in `src/shared/Config/Group.json`. Test with `TestHooks:Invoke("group", "member" | "not-member")`.

## Big Mike: the giant
- **Size:** HumanoidDescription scale 2.1. That is a 10.4-stud body, 12.4 with the mask, vs a default 5.45-stud
  hero. Tall avatars are scaled down to 5.8 studs (`Config.hero.maxAvatarHeight`), so he is always about 1.8× a
  hero's body and 2.2× overall.
- **Fear:** 3D heavy footsteps with a camera thud, a growl, and breathing you hear up close even while he stalks.
- **Masks** (`KillerRig.SKINS`):
  - **Pumpkin** (default): a burning jack-o'-lantern.
  - **Patchwork**: a stitched rag mask.
  - **Harvest Scarecrow**: burlap and straw.
  - **Bone Mask**: a grinning skull.
  - **Inferno Pumpkin** (VIP).
  - **Wraith**: a hooded shadow with icy glowing eyes (Monster Pack).
  - A player Big Mike wears the mask equipped in the shop.
- **Never stuck:**
  - Doorways are 12 wide and 14 tall, walls 16, sheds and shops scaled to match; lanes between furniture are 5+ studs
    (6.5+ in the shops) and gaps between solid things outdoors 9+.
  - He wades through knee-high scenery (collision group `LowProp`: fences, tombstones, hay bales, mailboxes, bins,
    pews, logs, rocks, hydrants, benches, sign and power poles), which heroes still collide with and can jump.
  - `TestHooks:Invoke("navAudit")` checks reachability with his real agent: 245 spots since v3 (206 before), which
    must all be reachable. Its walk test covers 190 stops (153 before): every room, doorway, wardrobe, shed and shop,
    and must finish with 0 stalls. Re-run both after any layout change.
- **Camera:** a player Big Mike gets a 32-stud camera zoom and no Click-to-Move.
- **Adding a skin:** add it to `SKINS` (suit colour + a mask builder), to `Catalog.items` (price or pass), and to
  `Catalog.killerSkins`.

## IP
This is an original IP: Maple Lane, Big Mike and his masks are all original.
- **Do not** make Big Mike a Michael Myers lookalike. Besides the white mask, no single trait gives it away; the
  combination does. So the default skin keeps harvest colours (never navy or slate workwear), he carries a curved
  harvest sickle (never a kitchen or carving knife), and he reaps sideways (never an overhead stab). The 2026-10-13
  staging readiness audit flagged the earlier slate coveralls, carving knife and overhead stab, and they were changed
  before the first upload.
- Do not import models, audio or art from *Halloween: The Game* or the films. That IP is actively licensed, Roblox
  removes infringing experiences, and it would break the factory rule in `rbx-games/CLAUDE.md`.
- Gameplay mechanics themselves aren't protected. That's why the loop can follow the genre while the presentation
  stays ours.
- The Nurse's cross is **green** on purpose: a red cross on white is the protected Red Cross emblem.
- **Dr. Theo Ashby is not Dr. Loomis.** The owner asked for "a Loomis inclusion" (2026-10-27), and we ship only the
  mechanic: a caught player returns, called by radio, as a Big Mike expert who can end the night.
  - **Character:** Ashby is the town's retired doctor who studied the legend. He never treated Big Mike, has no
    asylum backstory and no monologues.
  - **Look:** a tweed vest, a flat cap, round glasses, a notebook; never a trench coat.
  - **Tools:** a tranquilizer pistol, never a revolver. The win is "sedated", not an arrest.
  - **Words:** never use the Loomis name, his lines or a likeness.

## Audio
All sounds come from Roblox's licensed Creator Store libraries (APM Music, Pro Sound Effects, DistroKid official).
Each was load-audited in Studio (2026-10-12/13; v4's lullaby, roar, catch roar, car alarm, firecracker, static,
power-down and tractor on 2026-11-02); ids and credits are in `Config.sounds`. A sound that fails to load is dropped
silently.

## Obsidian vault
Project note: `rbx-games - escape-big-mike.md` in the LihFolk vault (root). Hub: Roblox Projects Hub. Before Roblox work, run `vault.py` (see CLAUDE.md, Rules).
