# Playtest STAGING-1: the published staging place (Studio, 2026-10-18)

The owner published **"Escape Big Mike [STAGING]"** on 2026-10-14 (16:30 UTC) from the latest tested build:
- universe **10770892883**, root place **133834905748007**;
- group-owned (Do It Different Studios, 129038546) and private.

The ids came from the group's public games list and `apis.roblox.com/universes/v1/places/{id}/universe`. They are filled
into `game.json` (staging + `rojo.servePlaceIds`), `default.project.json` (`servePlaceIds`) and
`Config/Universes.json` (`staging`). Production stays 0 by design (STAGING.md step 1).

The place was opened in Studio with `RobloxStudioBeta.exe -task EditPlace -placeId 133834905748007 -universeId
10770892883`. Every MCP snippet asserted `game.PlaceId == 133834905748007`.

| # | Check | Result |
|---|---|---|
| 1 | The published place is the latest tested build (client KillerSwing, the sickle KillerRig, the HeroService guard, Nav furniture fix; Group creator 129038546) | PASS |
| 2 | **Asset load in the group-owned universe:** the 11 `Config.sounds` ids and the 4 Nav animation ids, all through `ContentProvider:PreloadAsync` | PASS: 15/15 Success |
| 3 | A night runs: HeadStart -> Hunt, 1 AI Big Mike, 6 townsfolk, 0 guard snaps | PASS |
| 4 | Robux items: `Env.current` = "local", because the published `Universes.json` was still all 0 | EXPECTED; republish after the item ids |
| 5 | Studio Access to API Services | Was off (console `StudioAccessToApisNotAllowed`). Turned ON via Experience Settings → Security → Save (owner's request); a Studio DataStore read now succeeds |

## Republish with real item ids (2026-10-18)

The owner approved the proposed prices and stored the key. `tools/sync_products.py` created the 3 passes and 4
products: Second Chance first as a canary, then the rest, and a re-plan shows all 7 OK. Doctor E1-E5 PASS.
`publish_places.py escape-big-mike` (owner: "yes, publish") published **version 3**.

| # | Check | Result |
|---|---|---|
| 6 | Live Roblox server (Open Cloud Luau execution on version 3): PlaceId/GameId match, `Env.current` = **staging**, all 7 resolved ids = the created items, client KillerSwing present | PASS |
| 7 | Studio on the staging place, real id, Roblox **test purchase** of 500 Candy (shown as 45 R$ after the owner's Plus saving; "your account will not be charged"): Candy 100 -> 600, receipt recorded once | PASS |
| 8 | Second Chance bought after the night had ended (the click came > 30 s after the prompt opened, past `secondChancePromptHold`): refunded **150 Candy** as designed, receipt recorded | PASS (refund path) |
| 9 | Second Chance real id, bought within the hold: revived as a hero, health 1, the night continues, no refund, `secondChances` = 1, 0 guard snaps | PASS |
| 10 | Pass ownership: the owner's account owns all 3 group passes (Roblox creator ownership), so the owner can't test-buy passes; dev products are unaffected | NOTE |

Studio test purchases report no `CurrencySpent`, so `robuxSpent` stays 0 there; a real purchase fills it.

**Still to do on staging (STAGING.md step 4):**
- a 2-client test: a player Big Mike vs a real hero, Big Mike searching a hider's wardrobe, the AI taking over when he
  leaves;
- a phone check;
- one REAL Robux purchase on the live staging server (Second Chance, 25 R$ list), made by the owner from their own
  account.
