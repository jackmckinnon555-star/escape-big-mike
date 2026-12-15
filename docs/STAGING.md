# Escape Big Mike: staging runbook

This follows the factory flow proven on plus-one-floor (`rbx-games/PROGRESS.md`, "Track 3 publish"). **Owner** steps
need you; **Claude** steps run in a session with Studio MCP + computer use. Every publish or create click needs your
"yes" in chat first.

**Status (2026-10-18):**
- Step 1 is done: universe 10770892883, place 133834905748007, published 2026-10-14. Ids are filled and verified (docs/PLAYTEST-STAGING-1.md).
- Studio API access was turned ON by Claude (computer use, at the owner's request) on 2026-10-18 and verified with a DataStore read.
- 2026-10-18: step 2 is done (owner's key `ebm-staging-oc-2026-10`; doctor E1-E5 PASS via section_e).
- Step 3 items are done at the owner-approved prices: `tools/sync_products.py` created 3 passes + 4 products (canary first) and wrote the ids to `ids.staging`.
  - Passes: VIP 2039577621, 2x Candy 2036319934, Monster Pack 2036361885.
  - Products: 500 Candy 3719577976, 1,500 Candy 3719578219, 5,000 Candy 3719578232, Second Chance 3719577782 (store page off).
- Republished as version 3 (owner: "yes, publish").
  - A live Luau check shows env = staging and all 7 ids resolve.
  - Studio test purchases on the staging place pass: Candy pack granted; Second Chance revives within the hold and refunds 150 Candy after the night ends.
- 2026-10-19: the 2-client test PASSES (docs/PLAYTEST-MCP-4.md, Studio local server):
  - player Big Mike vs a real hero, and the reap seen by the other player;
  - Search drags out a hider;
  - the AI takes over when Big Mike leaves.
  - A cosmetic fix (clearing the head-start name after a takeover) waits for the next republish.
- 2026-10-19: the owner ran the phone check and one REAL Second Chance purchase on live staging: "Both Looked Good". **Staging (steps 1-4) is complete.**
- Next: step 5, production, which needs the owner's explicit approval.
- 2026-10-19 production approved; public name "Spooky Season (Escape Big Mike)".
- 2026-10-20 production experience created by the owner (Studio publish with MCP off): universe **10772075445**, place **76457337143434**, group-owned, private.
  - The ids are in game.json + Universes.json (never in servePlaceIds).
  - The production key `ebm-production-oc-2026-10` (passes + products, restricted to production) is stored.
  - The owner ran `sync_products.py --env production --apply` with the typed phrase. 7 items were created and verified in sync:
    - VIP 2041718762, 2x Candy 2040017118, Monster Pack 2038205309;
    - 500 Candy 3720326163, 1,500 Candy 3720326169, 5,000 Candy 3720326176, Second Chance 3720326178 (store page off).
  - The final build passed the gates and a local smoke test.
- 2026-10-21 13:15Z: Claude published the final build into the production experience at the owner's request. The publishing window's MCP server was OFF, and MCP was confirmed unable to reach it. The public API shows the update; details are in rbx-games/PROGRESS.md.
- Next: the Creator Hub settings (docs/STORE-PAGE.md), then Public. (A pass purchase still needs a 2nd account; the owner's account auto-owns the group passes.)
- Items now come from `sync_products.py <slug>` (dry run, then `--apply --plan-hash`), not by hand in Creator Hub.
- 2026-10-29: **v3 republished to staging as version 4** (owner: "Yes, publish to staging"). This build carries the abilities fix, the civilians, the Harvest Road district and Dr. Theo Ashby, and passes `check_game` and docs/PLAYTEST-MCP-5.md.
  - `--restart-servers` was refused (HTTP 403 "Scope not authorized": the staging key lacks the restart scope). Restart any running staging server by hand: Creator Hub → Servers → Restart servers for updates.
  - Next: the owner's live retest on staging (E prompts, flashlight with their own avatar, an Ashby night); then production with the owner's yes.
- 2026-10-29 19:00Z: **v3 PUBLISHED TO PRODUCTION** by Claude at the owner's request ("Begin 2,3,4"; the owner skipped the staging retest). Same flow as 10-21:
  - **Before publishing:** a fresh copy of `build/escape-big-mike.rbxl` (all gates passed) was checked over MCP while still PlaceId 0: both universe ids, all 7 production product ids, 18 services including AshbyService.
  - **MCP off:** that window's MCP toggle was turned off and the window confirmed gone from `list_roblox_studios`.
  - **Publish:** Publish → "Update existing experience…" → Do It Different Studios → Spooky Season → overwrite. The public games API shows `updated 2026-10-29T19:00:15Z`.
  - **After:** the window exited. The saved toggle was switched back on from a new local window of Claude's own (it reads `true`), without touching the other sessions' windows.
  - **Seen on the way:**
    - The experience is already **Public**.
    - Studio says it is available to players **ages 16+**; "Expand your audience" is an owner step in Creator Hub.
    - The games API reports **maxPlayers 50**, not the planned 8.

- 2026-11-02: **v4 published to staging as version 5** (owner: "Yes, publish to staging"), with `publish_places.py escape-big-mike` (dry run first; target universe 10770892883, place 133834905748007).
  - **The build:** the blackout and fuse boxes, car alarms and firecrackers, the tractor escape, presence, the stare, Lights Out and Roar, and the new sounds (`docs/V4-PLAN.md`).
  - **Checks:** it passes `check_game` and `docs/PLAYTEST-MCP-6.md` (NavAudit 0 unreachable, walk test 190/190, 0 stalls). Production is untouched (still v3).
  - **Before testing:** restart any running staging server by hand (Creator Hub → Servers → Restart servers for updates; the staging key has no restart scope).
  - **Next:** the owner's live retest on staging (the new E prompts, the firecracker aim on each device, the scares, a player Big Mike's Roar), then production with the owner's yes.

## 0. Before staging (done in this build)
- `check_game.py escape-big-mike` passes all gates; the Studio MCP play-test passes (docs/PLAYTEST-MCP-*.md).
- Robux items have **id 0**: Studio simulates purchases, and a live server would say "Coming soon".

## 1. Create the STAGING experience (computer use with your "yes" on the final click, or you click it yourself)
**Production is created later, at step 5.** Creating it first would need Studio's "Enable Studio as MCP server"
toggle OFF while the blank production place is open, and that toggle cuts every other session's Studio off MCP.
Staging needs nothing from production. (Decided 2026-10-13; the 2026-10-13 readiness audit confirmed nothing breaks.)
1. **Fresh window:** `check_game.py escape-big-mike` (ALL GATES PASS rebuilds `build/escape-big-mike.rbxl`), then open
   that file in a NEW Studio window. Never publish from a long-open window: edits made in it are not on disk.
2. **Publish:** File → Publish to Roblox → **"Escape Big Mike [STAGING]"**, Creator = **Do It Different Studios** (the
   default is "Me"; change it), private. Decline Team Create (it defaults ON).
3. **Settings:** Game Settings → Security → **Enable Studio Access to API Services ON** → Save (real DataStores in
   Studio only with the `RealDataInStudio` attribute).
4. **Ids** (all four files; `check_game` does not cross-check them yet):
   - `game.PlaceId` from the staging window (via MCP or the command bar); the universe from
     `https://apis.roblox.com/universes/v1/places/{placeId}/universe` (public, no key).
   - `game.json`: `environments.staging.universeId` + `placeId`, and `rojo.servePlaceIds: [0, <staging placeId>]`.
   - `default.project.json`: `servePlaceIds: [0, <staging placeId>]`. Never a production id in either list.
   - `src/shared/Config/Universes.json`: `"staging": <staging universeId>`. Without it a live staging server resolves
     as "local" and sells nothing ("Coming soon").
5. **After the publish:** the Studio window's name becomes "Escape Big Mike [STAGING]", so MCP snippets assert
   `game.PlaceId == <staging placeId>` (or 0 for the local file), and `studio_mcp.py --studio` filters use the new name.
   In Studio on the staging place, once item ids exist, TestHooks `product` / `pass` open REAL prompts (no simulation).

## 2. Owner settings (Creator Hub)
- **Server size:** 8 (1 Big Mike + 7 heroes; the AI handles small servers).
- **Maturity questionnaire:** violence = mild/unrealistic (no blood; "caught", never killed on screen); fear =
  jump scares. Likely rating **Mild 9+**. Answer honestly.
- **Group** Do It Different Studios → **"Anyone can join"** (the group bonus needs it, OWNER-SETUP O12).
- **Open Cloud key** `ebm-staging-oc-2026-10`, restricted to the STAGING universe. Scopes:
  - universe-places Write
  - luau-execution-session R+W
  - game-pass R+W
  - developer-product R+W
  - 90 days, no IP lock
- Copy the key, then run `D:\Claude\rbx-games\tools\set_key_clipboard.cmd escape-big-mike staging`. It reads the
  clipboard, uses non-echo prompts for every question and refuses a key with no scopes. **Never paste it in chat or
  into a terminal prompt.** (Not `set_key.cmd`: its "Store anyway? [y/N]" prompt echoes.)

## 3. Robux items on staging (after the prices are approved)
- The factory has no product-sync tool yet (no dry run, no adopt-by-name, no rate-ledger budget for these writes), so
  **you create the 3 passes and 4 products in Creator Hub** (staging experience → Monetization), with exactly the
  `name` and `price` in `src/shared/Config/Products.json`, and paste the ids in chat (ids are not secrets).
- Claude writes each id into `ids.staging` of that item in Products.json (`ids.production` stays 0), then re-runs
  `check_game.py`.
- **Republish:** Products.json and Universes.json are baked into the place, so staging servers keep the old (all-0)
  version until a new one is published: `publish_places.py escape-big-mike --dry-run`, then after your "yes"
  `publish_places.py escape-big-mike` (needs the key; Published version). Shut down old staging servers before testing.
- Pass icons: 512×512 renders of the Inferno mask, the 2x Candy and the Monster Pack (Studio captures).
- The shop UI shows the price Roblox really charges (GetProductInfo) once an id exists. Keep Products.json in step, because the server's robuxSpent for passes uses it.
- Experience questionnaire: **paid random items: NO**.
- **Approve the prices first.** Current proposal:

  | Item | Robux | What it is |
  |---|---|---|
  | VIP pass | 499 | +25% Candy, Inferno Pumpkin mask, VIP Gold flashlight, VIP tag |
  | 2x Candy pass | 199 | doubles every Candy reward |
  | Monster Pack pass | 299 | Wraith mask + Spectral trail |
  | 500 / 1,500 / 5,000 Candy | 49 / 129 / 349 | Candy packs (the shop badges 5,000 as BEST VALUE) |
  | Second Chance | 25 | caught → back into town once a night, wounded; never in the last minute or after the police arrive |

## 4. Verify on staging
- `doctor.py escape-big-mike --mcp --smoke --leak-scan`. Until production exists, doctor's D1 is TODO and it SKIPs the
  E/F checks (they wait on all five ids); run `doctor.section_d/section_e/section_f` directly for staging, as
  three-fronts does (its PROGRESS.md). Its F smoke probes `Shared.Formulas`, which this game doesn't have: treat F as
  publish-only proof here.
- **Asset load check in the group-owned universe:** on a staging client, `ContentProvider:PreloadAsync` over the 11
  `Config.sounds` ids and the 4 Nav animation ids; the console must show no `[Sounds] ... did not load`. Record it in
  the next PLAYTEST doc.
- A 2-client local test (Studio → Test → Clients and Servers, 2 players): a player Big Mike vs a real hero, a hero
  hiding while Big Mike searches the wardrobe, the AI takeover when Big Mike leaves.
- **Phone playtest on staging (owner):** touch buttons, map, shop, the Second Chance popup.
- **Group bonus alt-account run:** template test matrix rows 8-10, logged in `docs/PLAYTEST-GROUP-1.md`. Staging is
  public for about 15 minutes only.
- A real Robux purchase test on staging with a cheap product (Second Chance R$ 25), refunding nothing. This proves the
  receipt path end to end.

## 5. Then production
Only after you approve: publish the place to production, copy the item ids (passes and products are per universe),
and set the experience public.
