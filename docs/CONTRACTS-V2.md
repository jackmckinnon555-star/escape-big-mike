# Escape Big Mike: v2 work contracts (2026-10-12)

The owner asked for four things before staging:
1. **A town map**: players can see **where to save** townsfolk, plus the **civilians and the special civilians**.
2. **Points and a shop** that make players want to spend **Robux**.
3. **Big Mike scary and much bigger than a player**, and **never stuck anywhere**.
4. **Special civilians** (new; the design is below).

Four agents build this in parallel, each owning disjoint files. The orchestrator owns the shared plumbing and
integrates afterwards. Read the game's `README.md` and `docs/GDD.md` for the current game.

## Rules for every agent
- **Only edit files you own** (table below). If you need a change in someone else's file, put it in your final
  report as a "contract request". Do not make the change yourself.
- `src/shared/Config/init.luau` is shared. Edit **only your own section**, `Read` it right before each `Edit`, and
  never rewrite the whole file.
- Every Luau file starts with `--!strict`. Match the surrounding style: tabs, 120 columns, comments that explain why.
- Before you finish, run these from `D:\Claude\rbx-games\escape-big-mike`, with `$env:PATH = "$env:USERPROFILE\.rokit\bin;$env:PATH"`:
  - `stylua <your files>`
  - `selene <your files>`
  - `rojo sourcemap default.project.json -o sourcemap.json`
  - `luau-lsp analyze --platform=roblox --sourcemap=sourcemap.json "--definitions=@roblox=D:\Claude\rbx-games\.state\luau-lsp\globalTypes-1.70.1.d.luau" "--ignore=**/Vendor/**" src`

  Fix every error in **your** files. Other agents' work-in-progress may show errors you should ignore.
  For a Lune test, also run `lune run tests/lune/<spec>.spec.luau`.
- No external assets except: built-in textures, the existing sound ids, and new **audio** from Roblox's licensed
  Creator Store creators (APMOfficial, ProSoundEffects, DistrokidOfficial), load-audited first. Everything else
  is built from Parts, built-in effects (Fire / Smoke / Sparkles / ParticleEmitter with its default texture,
  Trail, Highlight, Beam), and UI Instances.
- **IP:** everything is original. No Michael Myers (no blank white human mask, no navy/slate workwear on the default
  skin, no kitchen/carving knife, no overhead stab; README "Do not"), no Haddonfield,
  no names, art or music from *Halloween* or *Halloween: The Game*.
- **Roblox Studio** is used by **agent C only** (one Studio window: `list_roblox_studios`, name
  `escape-big-mike.rbxl`). Every other agent works offline. Nobody touches other Studio windows
  (plus-one-floor, steal-valley ...).
- Do not commit to git and do not publish anything.

## File ownership
| Owner | Files |
|---|---|
| Orchestrator | `src/shared/Net.luau`, `src/shared/Rules.luau`, `src/server/init.server.luau`, `src/client/init.client.luau`, `src/client/Hud.luau`, `src/client/Controls.luau`, `src/client/Prompts.luau`, `src/client/Ui.luau`, `src/client/Sounds.luau`, Services `RemoteGate`, `DataService`, `HeroService`, `RoundService`, `TestHooks`, `MapService`, `ObjectiveService`, `ItemService`, `GroupBonus`, `tools/place_lint.luau`, `tests/lune/rules.spec.luau` |
| A: town map | `src/client/TownMap.luau` (+ any new `src/client/TownMap*.luau`), Config section `map` |
| B: shop + Robux | Services `PurchaseService`, `ShopService`, `PolicyGate`; `src/shared/Catalog.luau`; `src/shared/Config/Products.json`; `src/client/ShopUi.luau` (+ new `src/client/ShopUi*.luau`); new `tests/lune/catalog.spec.luau`; Config section `shop` |
| C: giant Big Mike | `src/server/World/*` (Build, Props, House, MapBuilder, KillerRig), `src/server/Lib/Nav.luau`, `src/server/Lib/NavAudit.luau`, Services `KillerService`, `KillerPlayerService`, `HideService`, `src/client/Fear.luau`; Config sections `killer`, `ai`, `sounds` |
| D: special civilians | Service `ResidentService`; new `src/shared/SpecialsLogic.luau`; new `tests/lune/specials.spec.luau`; Config sections `specials`, `residents` |

## Contracts already in place (scaffolded by the orchestrator)
- **Net remotes (client to server):** `PromptProduct(key)`, `PromptPass(key)`, `ShopBuy(itemId)`, `ShopEquip(itemId)`.
  Register handlers with `ctx.Services.RemoteGate.On(name, fn, {rate, burst})`.
  **Server to client:** `ReviveOffer(seconds)`, plus all the earlier ones.
- **Attributes:** listed at the bottom of `src/shared/Net.luau`. For the map, the **townsperson model**
  attributes are: `DisplayName`, `State` (Home | Following | Fleeing | Rescued | Caught), `LeaderUserId` (0 = none),
  and `Special` ("" or a key of `Config.specials.roles`). Player attributes: `Role`, `Followers`, `Health`, `RoundCandy`,
  `OwnedItems`, `Equipped*`, `Owns<Pass>`. RoundInfo attributes: `State`, `PoliceHere`, `PoliceAt`, `Alarm`, ...
- **ctx** (server): `ctx.Config`, `ctx.Net`, `ctx.Rules`, `ctx.Products` (Products.json), `ctx.Catalog` (Catalog.luau),
  `ctx.Group`, `ctx.Services.<Name>`. The Init order is `init.server.luau` ORDER. PolicyGate, PurchaseService and
  ShopService run right after GroupBonus.
- **HeroService:**
  - `AddCandy(player, n)` multiplies by `GroupBonus.Multiplier(player) * ShopService.CandyMultiplier(player)` and
    adds to `RoundCandy`.
  - `Revive(player) -> boolean` is the Second Chance: a caught hero respawns at a hero spawn with Health 1.
    It returns false if the round is over or they aren't caught.
  - `Catch(player, killer)` calls `PurchaseService.OfferSecondChance(player)` when Big Mike (not the dawn) catches someone.
  - **Movement guard** (anti-exploit, added 2026-10-14 after the staging readiness audit; `Config.guard`, pure rules
    in `Rules.guardStep` and friends, `tests/lune/guard.spec.luau`). Heroes and a player Big Mike are sampled every
    0.1 s against the speed the server gave them: a hero's sprint only while boosted or while the server's own stamina
    copy lasts, Big Mike's `KillerPlayerService.SpeedCap`. Big Mike may not rise more than `guard.killerMaxRise` above
    his floor. Neither may leave the town box or pass the gate before the police arrive (`Rules.offLimits`): a sample
    there is snapped back. Spectators (Lobby, Caught, Escaped) found inside the town are put back in the lobby.
    - **Range checks:** every reward, hit and escape check measures from `TrustedPosition(player)` or
      `Near(player, point, range)` (both return a `Vector3?`), **never** from the live `Root(player).Position`.
      Either one is the live body kept within what the player could have moved since the guard's last sample, at a
      height held to `guard.rootY` (`Rules.guardBody`). They return nil while the guard is holding the player, is
      wary of a burst that spent its bank (for `guard.bankSeconds`), or the live body has run ahead of it (a
      blink), so refuse when they do.
    - **Blows aimed at a hero or a player Big Mike** (a slash, the AI's swing, a weapon stun) measure the target at
      `BodyPosition(player) -> Vector3?`: the same guarded body, but never nil while they have a body, so hovering,
      sinking under the ground or blinking away dodges nothing.
    - **Server moves:** move a hero or Big Mike only with `Teleport(player, cf)`. If you move them yourself (a
      respawn), call `Grace(player, seconds, at)` first, with `at` = where they will be. Either one seeds the trusted
      position with the destination.
- **KillerPlayerService:**
  - `Become` uses `ShopService.EquippedKillerSkin(player)`, which returns a KillerRig skin id.
  - `OnCatch(model, kind)` takes kind `"hero" | "resident" | "special"`.
  - `SpeedCap(player) -> (number?, number?)` gives the speeds the movement guard limits Big Mike by
    (`Rules.guardLimit`). The first is the one the server sets: 0 while stunned or before the hunt, else his tier's
    walk; a drop is held while it reaches his client. The second is `stalkSpeed` while he stalks (else nil): he
    chooses it, so it applies at once and can't renew that hold. Both are nil for anyone else.
- **DataService** profile fields:
  - `candy`, `owned` (`{[itemId]=true}`), `equipped` (`{killerSkin, flashlight, trail}` = item ids)
  - `receipts`, `receiptOrder`, `secondChances`, `robuxSpent`
  - `DataService.GetProfile(player)` for receipts.
- **TestHooks** (Studio, server context: `game.ServerStorage.TestHooks:Invoke(...)`):
  `state`, `skip`, `setTime`, `forceKiller`, `killers`, `killerTo`, `alarm`, `police`, `give`, `hit`, `follow`,
  `tp`, `catch`, `hide`, `leave`, `shopBuy`, `shopEquip`, `product`, `pass`, `navAudit`, `group`.

## Map facts (MapBuilder; north = -Z)
- Town box x -180..180, z -180..180. Maple Lane runs N-S at x -12..12; Harvest Road (renamed in v3)
  runs E-W at z -32..-8, with crosswalks at z -35 / -5 and x +-15 and a four-way stop.
- Exit road beyond the gate: z -256..-186. The gate is at z -183, x -16..16.
- **Rescue point (the "save" zone):** the ambulance at (0, 0, 170). Zone box: center (0, 6, 165), size (30, 14, 28).
  Model `Workspace.Map.RescuePoint`.
- **Exit zone** (open once `RoundInfo.PoliceHere`): center (0, 6, -228), size (36, 14, 44). Model `Workspace.Map.EscapeRoad`.
- **Workspace.Map children:**
  - `Streets` (road and sidewalk parts, the shops' aprons and the Gas & Go forecourt; crosswalk paint is decor)
  - `Houses` (models `House_<n>` and `BigMikesHouse`, plus leaf decor parts; and the five shops, attribute
    `Shop = true`: `MapleHillChapel`, `GeneralStore`, `GasAndGo`, `MapleMoonDiner`, `HarvestHardware`)
  - `Dressing` (street lights, cars incl. the ones in drives, the Gas & Go's `GasCanopy`, signs, hydrants, poles)
  - `Areas`: `Cemetery` (with a `Mausoleum`), `PumpkinField` (`FarmStand`), `Park` (`Gazebo`, `Playground`),
    `Woods` (with sheds Crypt, Barn, ToolShed, Cabin), and `Garden` (v3, the community garden)
  - `Perimeter`, `Gate`, `EscapeRoad`, `RescuePoint`, `Lobby` (lobby at z 186..286)
  - `Backdrop` (v3): scenery outside the hedge, no collision, queries or lights; the town map never reads it
- **Harvest Road shops (v3):** north side (fronts at z -44): Maple Hill Chapel x 78..96 (side door into the lane
  behind house 9), Pruitt's General Store x 154..180; south side (fronts at z 2): Maple Moon Diner x -96..-78,
  Harvest Hardware x -180..-154, the Gas & Go kiosk x 158..180 / z 24..46 with its pump canopy at (166, 7). House
  keys 201..205 in `itemSpots` / `phoneSpots` / `residentSpots`. Phones in the diner and the store only (11 in all).
- **Layout for ambient townsfolk (v3):** `ambientRoutes` (4 closed loops at sidewalk height y 0.35, points at most
  24 studs apart, every leg 1.4+ studs clear of anything solid: Maple Lane south and north of the crossing, Harvest
  Road east and west) and `porchSpots` (one per lit house, feet level, facing the
  street, 3.5 studs clear of the door lane).
- **Workspace.Round:**
  - `Objectives` (Phone models with prompt attribute `Active`, and Candy models)
  - `Items`
  - `Residents` (townsfolk tagged `Resident`)
  - `Killers` (AI Big Mike, tagged `BigMike`)
  - A player Big Mike is a player character tagged `BigMike`.
- Heroes spawn at x -7.5..7.5, z 128..138. Big Mike spawns in BigMikesHouse's front room at (-122, y, -58.5), facing his front door (+Z). A second AI spawns at (-128, y, -58.5). (Updated after track C.)
- After track C: doorways are 12 wide and 14 tall, walls 16. The cemetery's west gap (x 78, z -144..-130) has an iron arch with posts at z -144.7 / -129.3 and the sign bottom at about 15. Knee-high scenery is in collision group LowProp, which Big Mike ignores.

## A: town map (client)
- **Full-screen map:**
  - Toggles with **M**, **ButtonSelect** (gamepad), or a **MAP** button at the left edge: `Position = UDim2.new(0, 12, 0.42, 54)`, about 110x44.
  - Has a close X; B closes it on gamepad.
- **Minimap:** only during HeadStart/Hunt.
  - `Config.map.minimapSize` px, at the right edge (`AnchorPoint (1,0)`, `Position UDim2.new(1, -12, 0.32, 0)`).
  - North-up, centred on you, showing `minimapRange` studs across.
- **Drawn from the live workspace** (read `Workspace.Map` once, rebuild if it changes): roads, house footprints
  (bounding boxes), area labels (CEMETERY, PUMPKIN FIELD, PARK, WOODS), hedges, the gate, the exit road, and the
  ambulance. North = -Z is at the top.
- **Markers:**
  - **SAFE ZONE**: big, green, pulsing, labelled "SAVE TOWNSFOLK HERE".
  - **EXIT**: red "LOCKED - call the police" until `PoliceHere`, then green "ESCAPE".
  - **You**: an arrow showing your facing. Other heroes: blue, named on the full map.
  - **Townsfolk**: hidden once Rescued or Caught.
    - Regular: white dot. Following: yellow, plus "following you" when `LeaderUserId` is you. Fleeing: orange.
    - **Special**: a gold star with role + name, e.g. "SHERIFF - Sheriff Dale".
  - Unused phones (Phone models whose prompt `Active ~= false`): small phone icons.
  - `Net.Ping` events: a red "!" for their duration. Big Mike himself is never drawn for heroes.
- **Big Mike's view:** when `Role == "Killer"` and `Config.map.killerSeesTownsfolk` is false, show only the town, the
  zones, himself and pings. No heroes and no townsfolk.
- **"Where to save" guidance in the world:**
  - When you lead townsfolk (`Followers > 0`): a client-only beacon (a tall translucent green neon column) over the
    ambulance, and an on-screen edge arrow "SAFE ZONE  <n> studs".
  - Once the police are here: the same beacon and arrow for the EXIT.
  - Show the beacon to heroes only.
- Works with mouse, gamepad and touch, and scales across phone, tablet and PC (scale + UISizeConstraint).
  Dynamic markers update about 10 times a second.
- Style: dark horror palette. You may require `script.Parent.Ui` (read-only): `Ui.Colors`, `Ui.Title`
  (Creepster), `Ui.Body`.
- **Acceptance:** gates clean for TownMap*. It needs no server code. A short note on how you'd verify it in Studio.

## B: points shop + Robux
**Design, from the roblox-genres research on this genre:**
- Leaders sell soft-currency packs, one VIP pass, a capped revive and cosmetics. No crates.
- **Never sell killer priority or role weight.** No paid random items: PolicyGate stays the single switch if one
  is ever added.
- Candy is the points currency. The results card already shows "+N candy" per player.

**PurchaseService:**
- Reuse the plus-one-floor pattern: `D:\Claude\rbx-games\plus-one-floor\src\server\Services\PurchaseService.luau`.
  - ProcessReceipt is idempotent and returns PurchaseGranted only once the receipt id is in the saved profile.
  - Id 0 means a Studio-simulated purchase through the same grant path; on a live server it says "Coming soon".
- Passes: `Vip`, `DoubleCandy`, `MaskPack`, exposed as `Owns<Key>` attributes. Products: `Candy500`, `Candy1500`,
  `Candy5000`, `SecondChance` (see Products.json; tune prices and blurbs as you see fit).
- **`OfferSecondChance(player)`**: fires `ReviveOffer(Config.shop.secondChanceOfferSeconds)` only when all of these hold:
  - the role is Caught;
  - the round state is Hunt;
  - the time left is more than `secondChanceLastSeconds`;
  - the police aren't here yet;
  - the player hasn't used one this night (track per `RoundInfo.RoundId`).
- **SecondChance grant:** calls `HeroService.Revive(player)`. If that returns false, grant **150 Candy** instead, so a paid
  receipt is never lost, and toast why. Re-check eligibility in `canOffer` before prompting.

**ShopService:**
- `Buy(player, itemId)` for Candy and `Equip(player, itemId)` (owned, default, or unlocked by an owned pass).
- `EquippedKillerSkin(player)` returns the skin id, falling back to "Pumpkin". `CandyMultiplier(player)` =
  (1 + `vipCandyBonus` if VIP) × (`doubleCandy` if 2x).
- Applies hero cosmetics on every character:
  - the flashlight colour (SpotLight `Head.Flashlight`, created by HeroService);
  - a Trail between two attachments on the HumanoidRootPart.
  - Never on the Big Mike character.
- Optional: a small gold VIP tag.
- Publishes `OwnedItems` (csv) and `EquippedKillerSkin` / `EquippedFlashlight` / `EquippedTrail` attributes.
- Remotes: `ShopBuy`, `ShopEquip`, `PromptProduct`, `PromptPass`, all rate-limited.

**ShopUi** (client):
- A **SHOP** button at the left edge: `Position = UDim2.new(0, 12, 0.42, 0)`, about 110x44, available in the lobby
  and when not in town.
- The panel shows the Candy balance (leaderstats.Candy) and your current Candy multiplier, with tabs:
  - **Big Mike Masks**
  - **Flashlights**
  - **Trails**
  - **Candy & Passes**: Robux packs and passes with "R$ <price>" buttons and blurbs. Highlight the best value.
- Items show Buy (Candy, greyed out if unaffordable), Equip, Equipped, or "VIP" / "Monster Pack" locks that open
  the pass prompt.
- **Second Chance popup** on `ReviveOffer`:
  - a ScreenGui with DisplayOrder ≥ 20 (above the caught overlay, which is DisplayOrder 4);
  - a big "SECOND CHANCE - R$ 25" button with a countdown, which fires `PromptProduct("SecondChance")`;
  - a "No thanks" option.
- Gamepad-friendly: Selectable buttons, focus on open, B to close.

**Catalog / Products:**
- Keep the slots and ids that Catalog.luau already uses. Killer skin values are exactly `Pumpkin`, `Patchwork`,
  `Scarecrow`, `Bone`, `Inferno`, `Wraith` (agent C builds those masks).
- You may retune prices.
- `tests/lune/catalog.spec.luau` checks:
  - ids are unique and each slot has exactly one default;
  - prices are > 0;
  - pass keys exist in Products.json (read it with `@lune/fs` + `@lune/serde`);
  - skin values are in that list.

**Acceptance:** gates clean, plus a note on Studio verification. Use `TestHooks` `product` / `pass` / `shopBuy` /
`shopEquip` once the orchestrator integrates.

## C: giant, scary, never-stuck Big Mike
**Big:**
- Both the AI rig (`KillerRig.build`) and a **player** Big Mike (`KillerRig.dress` on the player's character in
  `KillerPlayerService.Become`) stand at **about 2x a default hero's height**. A hero is about 5.3 studs tall; target
  a body of 10-11 studs, plus the mask.
- Use HumanoidDescription scales or `Model:ScaleTo`, whichever keeps HipHeight, animations, welds and costume correct.
- Retune for the size: attack and catch ranges, `Nav.new` agent radius/height, the wardrobe Search prompt reach
  (`HideService` distance checks), the head-start spawn and the AI stand height.

**Scary:**
- Upgrade the masks with built-in effects: fire, embers or smoke from the jack-o'-lantern, glowing eyes, a harvest
  sickle (it replaced the earlier knife; see README "Do not"), tattered coat strips, and heavier, slower-reading animation speed.
- Add **3D sounds on Big Mike** (heavy footsteps while moving, breathing or growling while near) from licensed
  creators. Load-audit them, add them to `Config.sounds`, and have heroes hear them via Sound instances on the
  killer root (RollOffMaxDistance about 70).
- Build the **4 new original skins** in `KillerRig.SKINS`: `Scarecrow` (burlap / straw), `Bone` (a skull mask that is
  not a blank human face), `Inferno` (a burning pumpkin, the VIP mask), and `Wraith` (a hooded shadow with glowing
  eyes, the Monster Pack mask).
- Optional: client scare FX in `Fear.luau` (camera shake on his footsteps when close).

**Never stuck:**
- Rescale the town so a 2x Big Mike fits everywhere he needs to go, as AI or player. Doorways need at least
  12.5-13 studs height and 9 width, and walls at least 15. This covers interior doorways, sheds (crypt, barn, tool
  shed, cabin), fence gaps, the spaces between houses, cars, tombstones and trees.
- Decor stays `CanCollide = false`. Make sure the spots and zones above (wardrobes, phones, item spots, townsfolk
  spots, patrol nodes) are still valid after rescaling.

**NavAudit** (`Lib/NavAudit.luau`, `run(ctx, opts)`):
- With Big Mike's real agent params, compute a path from his spawn to every:
  - patrol node and wardrobe front;
  - phone, item and townsperson spot;
  - hero spawn, the rescue zone, and the gate front.
- Report `{checked, unreachable = {{label, pos}}}`. Yield (`task.wait`) between computes so Studio never freezes.
- Optional: a physical walk test that drives a test AI giant along a route of nodes and reports stalls.

**Studio** (you alone):
- Sync your files into the open place with `D:\Claude\rbx-games\tools\.venv\Scripts\python.exe D:\Claude\rbx-games\tools\studio_mcp.py sync D:\Claude\rbx-games\escape-big-mike <files...> --studio escape-big-mike`.
  This needs Edit mode, and only works for scripts that already exist in the place.
- Play, then run `TestHooks:Invoke("navAudit")` and the walk test. Fix until there are **0 unreachable spots** and no
  stalls, or document each exception.
- Check that a **player** Big Mike fits through every doorway (`forceKiller` + `tp` + `character_navigation`).
- Capture a screenshot of the giant next to a hero, and one of each new mask. Stop Play when you're done.
- Every Luau snippet asserts `game.PlaceId == 0`.

**Acceptance:** gates clean, plus a navAudit report in your output.

## D: special civilians
**Specials:**
- Each night, `Config.specials.count` of the `residents.count` townsfolk are **specials**, picked from
  `Config.specials.roles` (Sheriff Dale, Nurse Ivy, Mayor Pruitt).
- They keep all the normal townsperson behaviour (warn, follow, flee, rescue, catch), plus a perk while **following**
  a hero:
  - **Sheriff:** once per night, when any Big Mike model (`KillerService.Models()`) comes within `sheriffStunRange`
    with line of sight, he stuns him (`KillerService.Stun(model, Config.killer.stunSeconds)`) and everyone gets
    "Sheriff Dale: FREEZE!".
  - **Nurse:** every `nurseHealEvery` s, heals her hero if wounded (`HeroService.Heal`), with a toast.
  - **Mayor:** when rescued, `ObjectiveService.AddAlarm(mayorAlarm)` and "Mayor Pruitt is on the phone to the police!".
- **Rewards:**
  - Rescuing a special pays `rewards.rescueSpecial`.
  - Big Mike catching a special calls `KillerPlayerService.OnCatch(killer, "special")` (regular: `"resident"`).
  - Rescued and Lost counters work as before.
- **Look:** original costume pieces built from Parts, a gold nameplate ("Sheriff Dale" plus a small "SHERIFF" line),
  and a Warn prompt ObjectText like "Sheriff Dale (Sheriff)".
  - Sheriff: wide-brim hat, a star badge.
  - Nurse: a white cap with a red cross.
  - Mayor: a top hat and a red sash.
- **Announce** at round start to heroes, e.g. "Sheriff Dale and Nurse Ivy are somewhere in town. Find them on the map!"
- **Model attributes on every townsperson** (the map reads these): `DisplayName`, `State`, `LeaderUserId`, `Special`.
  Keep them current on every state change.
- Put pure logic (picking specials, perk timing) in `src/shared/SpecialsLogic.luau` with `tests/lune/specials.spec.luau`.

**Acceptance:** gates clean, plus a note on Studio verification.
