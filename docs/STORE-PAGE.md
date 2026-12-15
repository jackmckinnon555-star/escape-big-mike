# Spooky Season (Escape Big Mike): store page and go-public checklist

Draft for the production experience (the owner pastes it into Creator Hub → the experience → Configure).

## Name
`Spooky Season (Escape Big Mike)`

## Description (Creator Hub limit 1,000 characters; this is about 900)
```
It's Halloween night on Maple Lane, and Big Mike is awake.

One player becomes BIG MIKE, a towering pumpkin-headed giant with a harvest sickle. Everyone else is a HERO who has to save the town before dawn.

HEROES
- Warn the townsfolk and lead them to the ambulance
- Find the special townsfolk: the Sheriff, the Nurse and the Mayor
- Call the police from house phones, then escape through the north gate
- Hide in wardrobes, grab a bat, a pan or a first-aid kit
- Open the town map to find the safe zone, the townsfolk and the exit

BIG MIKE
- Stalk from the shadows to build Dread and move faster
- Sense heroes through walls and search their hiding spots
- Catch everyone before the police arrive

Earn Candy every night and unlock masks, flashlights and trails in the Candy Shop.
Join Do It Different Studios for +10% Candy!
```

## Settings before going Public (owner, Creator Hub)
- **Genre:** Horror (or the closest the Creator Hub offers).
- **Server size:** 8 (1 Big Mike + up to 7 heroes; the AI plays Big Mike on small servers).
- **Devices:** Computer, Phone, Tablet (controller works too; leave Console as you prefer).
- **Group:** Do It Different Studios → "Anyone can join" (the +10% Candy join bonus needs it).
- **Icon + thumbnails:** see below.
- **Maturity & compliance questionnaire** (answer honestly; this is guidance, not legal advice):
  - Violence: mild / unrealistic. Characters are "caught", there is no blood and no gore, and no one is killed on screen.
  - Fear: jump scares and a scary atmosphere.
  - Paid random items: **No** (no crates or loot boxes).
  - Everything else: none.
  - The expected label is "Mild". Roblox assigns the final rating.
- Then **Visibility → Public**.

## Icon and thumbnails
Rendered from the game in Studio (see docs/PLAYTEST notes): icon 512×512, thumbnails 1920×1080, pass icons 512×512 (the
pass icons go up with `tools/sync_products.py --icons`, the store icon and thumbnails by the owner in Creator Hub).

**The v3 set (2026-10-29).**
- **Where the files are:**
  - Final images: `marketing/out/`. All of them in one view: `contact-sheet.png`.
  - Source captures: `marketing/shots/`.
  - Rebuild with `python marketing/make_art.py`.
- **How they were made:** a play-test of the local v3 build, with the HUD hidden and a scripted camera. The shot list was synthesized from the cached store-art plan, whose three designs were checked by IP, policy and feasibility judges.

| File | What it shows | Overlay text (in-game wording) |
|---|---|---|
| `icon.png` | The giant Big Mike (Pumpkin) in the pumpkin field, the sickle low at his side, a hero fleeing for scale | none |
| `thumb-1-big-mike.png` | Big Mike striding through the pumpkin field after two fleeing heroes | ONE OF YOU IS / BIG MIKE (lobby sign) |
| `thumb-2-save-maple-lane.png` | A hero leading townsfolk (Nurse Ivy's gold plate) along the decorated Maple Lane porches | SAVE MAPLE LANE (HUD banner) |
| `thumb-3-police.png` | Heroes and townsfolk running out through the open north gate, Maple Lane behind | THE POLICE ARE HERE! (police toast) |
| `thumb-4-dr-ashby.png` | Dr. Theo Ashby beside a hero at the glowing emergency radio (Harvest Hardware) | CALL DR. ASHBY (the radio prompt) |
| `thumb-5-masks.png` | Inferno Pumpkin, Pumpkin and Wraith side by side in the lobby | BIG MIKE MASKS (shop tab), VIP, MONSTER PACK |
| `pass-vip.png` | The Inferno Pumpkin mask worn by the giant | VIP |
| `pass-2x-candy.png` | A heap of the game's candy pickups at the farm stand | 2x CANDY |
| `pass-monster-pack.png` | The Wraith mask, and a hero running with the Spectral trail | MONSTER PACK |

**Rules applied (from the judges):**
- **The BIG MIKE wordmark:** cream, never an orange wordmark beside a jack-o'-lantern.
- **The icon:** no pumpkin-and-blade close-up and no text. The VIP crop keeps the sickle out.
- **Banned framings:** no doorway framing, no view through closet slats, and no killer watching a lit house.
- **The "MIKE" patch:** its lettering is hidden in every frame, since it must stay illegible.
- **No forbidden content:** no prices, Robux symbols, First Aid Kit, Dread tiers, owner avatar or real DisplayName.
- **Labels:** every pass label stays within 240 px of the icon centre (checked by `make_art.py`), and every overlay label is at least 40 px.

**Staged for the camera (tell players nothing that isn't in the game):**
- **Stand-ins:** the heroes are plain stand-in avatars. Dr. Ashby is built from the game's own description and costume code (`AshbyKit`). The townsfolk are clones of a real night's townsfolk.
- **Poses:** frozen at a walk-cycle frame.
- **Lighting:** capture-only lights key the subjects. That includes an amber light by the radio, because in game its neon dial lights nothing.
- **Hidden for capture, on the client only:** the "MIKE" patch lettering, the town-map beacon over the exit, and the lobby sign behind the mask lineup.
- **The candy heap:** illustrative, made of real candy pickups.
- **The Ashby thumbnail:** shot at the Harvest Hardware radio, the game's second radio, which has more room than the Gas & Go kiosk.

**Upload order:**
- **Pass icons:**
  - Staging is DONE (2026-10-29: 3 icons uploaded, verify in sync).
  - Production: the owner runs `sync_products.py escape-big-mike --env production --icons --apply` with the typed phrase.
- **Store icon and thumbnails:** the owner uploads them in Creator Hub, and only after v3 is live in production, because the thumbnails show v3 content (the shops, Dr. Ashby).

**Owner copy notes still open (policy review):**
- The VIP and Monster Pack blurbs should say the masks are worn only when you play Big Mike.
- The Wraith's eyes render ice-blue. The in-game blurb and README now say "icy glowing eyes" (2026-10-29); check the store description matches.
