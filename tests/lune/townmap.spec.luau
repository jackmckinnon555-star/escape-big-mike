--!strict
-- Lune unit tests for src/client/TownMapLogic.luau (the town map's pure rules), Config.map, and a static check that
-- the map's contract (docs/CONTRACTS-V2.md, track A) is still wired in the client sources and fed by ResidentService.
-- Run from the game folder: lune run tests/lune/townmap.spec.luau
local fs = require("@lune/fs")
local process = require("@lune/process")
local Logic = require("../../src/client/TownMapLogic")
local SpecialsLogic = require("../../src/shared/SpecialsLogic")
local Config: any = require("../../src/shared/Config")

local failures, count = 0, 0
local function check(name: string, cond: boolean, detail: string?)
	count += 1
	if not cond then
		failures += 1
		print(`FAIL {name}{if detail then " :: " .. detail else ""}`)
	end
end

local function near(a: number, b: number, eps: number?): boolean
	return math.abs(a - b) <= (eps or 1e-6)
end

local function finite(x: number): boolean
	return x == x and x ~= math.huge and x ~= -math.huge
end

-- Config.map ---------------------------------------------------------------------------------------------------
local M = Config.map
check("map: toggle key", M.toggleKey == "M", tostring(M.toggleKey))
check(
	"map: minimap size is a sane px size",
	type(M.minimapSize) == "number" and M.minimapSize >= 90 and M.minimapSize <= 360
)
check("map: minimap range > 0", type(M.minimapRange) == "number" and M.minimapRange > 0)
check("map: Big Mike sees no townsfolk by default", M.killerSeesTownsfolk == false)

-- inNight / caps / areaLabel -----------------------------------------------------------------------------------
check("night: HeadStart", Logic.inNight("HeadStart"))
check("night: Hunt", Logic.inNight("Hunt"))
for _, s in { "Waiting", "Intermission", "Results", "" } do
	check(`night: not {s}`, not Logic.inNight(s))
end
check("night: nil", not Logic.inNight(nil))
check("caps: one word", Logic.caps("Sheriff") == "SHERIFF")
check("caps: camel case", Logic.caps("PumpkinField") == "PUMPKIN FIELD", Logic.caps("PumpkinField"))
check("area: cemetery", Logic.areaLabel("Cemetery") == "CEMETERY")
check("area: pumpkin field", Logic.areaLabel("PumpkinField") == "PUMPKIN FIELD")
check("area: park", Logic.areaLabel("Park") == "PARK")
check("area: woods", Logic.areaLabel("Woods") == "WOODS")
check("area: garden (v3: short, the area is narrow)", Logic.areaLabel("Garden") == "GARDEN")
check("area: anything else", Logic.areaLabel("OldMill") == "OLD MILL")
-- the map's role line must match the nameplate's (SpecialsLogic.roleLabel) for every configured role
for key in Config.specials.roles do
	check(`caps matches roleLabel for {key}`, Logic.caps(key) == SpecialsLogic.roleLabel(key))
end

-- view: who sees what ------------------------------------------------------------------------------------------
local hero = Logic.view("Hero", false, "Hunt")
check("view hero: heroes, folk, phones", hero.heroes and hero.folk and hero.phones)
check("view hero: own arrow, not Big Mike's map", hero.me and not hero.killer)
for _, st in { "Waiting", "Intermission", "Results" } do
	local idle = Logic.view("Lobby", false, st)
	check(`view outside a night ({st}): no people or phones`, not idle.heroes and not idle.folk and not idle.phones)
end
check("view with no state: no people", not Logic.view("Lobby", false, nil).folk)
local killer = Logic.view("Killer", false, "Hunt")
check("view killer: no heroes", not killer.heroes)
check("view killer: no townsfolk", not killer.folk)
check("view killer: no phones", not killer.phones)
check("view killer: himself, his map", killer.me and killer.killer)
local seer = Logic.view("Killer", true, "Hunt")
check("view killer (killerSeesTownsfolk): townsfolk", seer.folk)
check("view killer (killerSeesTownsfolk): still no heroes or phones", not seer.heroes and not seer.phones)
for _, r in { "Lobby", "Caught", "Escaped" } do
	local v = Logic.view(r, false, "Hunt")
	check(`view {r}: watches like a hero`, v.heroes and v.folk and v.phones and not v.killer)
	check(`view {r}: no arrow`, not v.me)
end

-- minimap: in town during a night only
for _, r in { "Hero", "Killer" } do
	check(`minimap {r} HeadStart`, Logic.showMinimap("HeadStart", r))
	check(`minimap {r} Hunt`, Logic.showMinimap("Hunt", r))
	check(`minimap {r} not in Intermission`, not Logic.showMinimap("Intermission", r))
	check(`minimap {r} not in Results`, not Logic.showMinimap("Results", r))
end
for _, r in { "Lobby", "Caught", "Escaped" } do
	check(`minimap hidden for {r}`, not Logic.showMinimap("Hunt", r))
end

-- guides: the safe zone while leading townsfolk, the exit once the police are here; heroes only
local function guides(role: string, state: string?, followers: number, police: boolean): string
	local a, b = Logic.guides(role, state, followers, police)
	return `{a}/{b}`
end
check("guide: alone, no police", guides("Hero", "Hunt", 0, false) == "false/false")
check("guide: leading -> safe zone", guides("Hero", "Hunt", 1, false) == "true/false")
check("guide: leading two", guides("Hero", "Hunt", 2, false) == "true/false")
check("guide: police -> exit", guides("Hero", "Hunt", 0, true) == "false/true")
check("guide: both", guides("Hero", "Hunt", 1, true) == "true/true")
check("guide: head start counts", guides("Hero", "HeadStart", 1, false) == "true/false")
check("guide: never for Big Mike", guides("Killer", "Hunt", 3, true) == "false/false")
check("guide: never once caught", guides("Caught", "Hunt", 1, true) == "false/false")
check("guide: never in the lobby", guides("Lobby", "Hunt", 1, true) == "false/false")
check("guide: never after the night", guides("Hero", "Results", 1, true) == "false/false")

-- townsperson: the model attributes ResidentService writes -----------------------------------------------------
local ME = 42
local roles = Config.specials.roles
local function folk(attrs: { [string]: any }, me: number?)
	return Logic.townsperson(attrs, "Townsperson", me or ME, roles)
end

local home = folk({ DisplayName = "Rosa", State = "Home", LeaderUserId = 0, Special = "" })
check("folk home: shown", home.show and home.state == "Home")
check("folk home: regular", home.special == "" and home.title == nil)
check("folk home: name", home.name == "Rosa")
check("folk home: nobody's", home.leader == 0 and not home.mine)

local mine = folk({ DisplayName = "Rosa", State = "Following", LeaderUserId = ME, Special = "" })
check("folk following me: mine", mine.show and mine.state == "Following" and mine.mine)
local theirs = folk({ DisplayName = "Rosa", State = "Following", LeaderUserId = 7, Special = "" })
check("folk following another hero: not mine", theirs.show and not theirs.mine and theirs.leader == 7)
local fleeing = folk({ DisplayName = "Rosa", State = "Fleeing", LeaderUserId = 0, Special = "" })
check("folk fleeing: shown", fleeing.show and fleeing.state == "Fleeing" and not fleeing.mine)
local stale = folk({ DisplayName = "Rosa", State = "Fleeing", LeaderUserId = ME, Special = "" })
check("folk fleeing with a stale leader: not 'following you'", not stale.mine)
check("folk rescued: hidden", not folk({ DisplayName = "Rosa", State = "Rescued", Special = "" }).show)
check("folk caught: hidden", not folk({ DisplayName = "Rosa", State = "Caught", Special = "" }).show)
check(
	"special rescued: hidden",
	not folk({ DisplayName = "Sheriff Dale", State = "Rescued", Special = "Sheriff" }).show
)
check("special caught: hidden", not folk({ DisplayName = "Nurse Ivy", State = "Caught", Special = "Nurse" }).show)

local bare = folk({})
check("folk without attributes: home, regular", bare.show and bare.state == "Home" and bare.special == "")
check("folk without attributes: model name", bare.name == "Townsperson")
check("folk unknown state -> home", folk({ State = "Dancing" }).state == "Home")
check("folk non-string special -> regular", folk({ Special = 3 }).special == "")
check("folk empty name -> model name", folk({ DisplayName = "" }).name == "Townsperson")
check("folk string leader id", folk({ State = "Following", LeaderUserId = "42" }).mine)
check("folk leader 0 is nobody", not folk({ State = "Following", LeaderUserId = 0 }, 0).mine)
-- Studio test servers hand out negative UserIds (Player1 = -1)
check("folk studio user ids", folk({ State = "Following", LeaderUserId = -1 }, -1).mine)

local sheriff = folk({ DisplayName = "Sheriff Dale", State = "Home", LeaderUserId = 0, Special = "Sheriff" })
check("special: flagged", sheriff.show and sheriff.special == "Sheriff")
check("special: contract title", sheriff.title == "SHERIFF - Sheriff Dale", tostring(sheriff.title))
local nameless = folk({ State = "Home", Special = "Nurse" })
check(
	"special without DisplayName: the role's name",
	nameless.name == "Nurse Ivy" and nameless.title == "NURSE - Nurse Ivy"
)
local unknown = folk({ DisplayName = "Pat", Special = "Coach" })
check("special not in Config: still a special", unknown.special == "Coach" and unknown.title == "COACH - Pat")
local myNurse = folk({ DisplayName = "Nurse Ivy", State = "Following", LeaderUserId = ME, Special = "Nurse" })
check("special following me", myNurse.mine and myNurse.title == "NURSE - Nurse Ivy")
for key, def in roles do
	local f = folk({ DisplayName = def.name, State = "Home", LeaderUserId = 0, Special = key })
	check(`special {key}: "ROLE - Name"`, f.title == `{SpecialsLogic.roleLabel(key)} - {def.name}`, tostring(f.title))
end
check("no roles table", Logic.townsperson({ Special = "Mayor" }, "Bob", ME, nil).title == "MAYOR - Bob")

-- geometry helpers ---------------------------------------------------------------------------------------------
local B = { minX = -10, minZ = -20, maxX = 10, maxZ = 20 }
local u, v = Logic.toUV(B, -10, -20)
check("uv: north-west corner is the top left", near(u, 0) and near(v, 0))
u, v = Logic.toUV(B, 10, 20)
check("uv: south-east corner is the bottom right", near(u, 1) and near(v, 1))
u, v = Logic.toUV(B, 0, 0)
check("uv: centre", near(u, 0.5) and near(v, 0.5))
u, v = Logic.toUV(B, 0, -15)
check("uv: north (-Z) is up", v < 0.5)
check("inside: centre", Logic.inside(B, 0, 0))
check("inside: edge", Logic.inside(B, 10, -20))
check("inside: outside", not Logic.inside(B, 10.1, 0) and not Logic.inside(B, 0, 21))

check("heading: north is up (0)", near(Logic.heading(0, -1), 0))
check("heading: east is right (90)", near(Logic.heading(1, 0), 90))
check("heading: south is down (180)", near(math.abs(Logic.heading(0, 1)), 180))
check("heading: west is left (-90)", near(Logic.heading(-1, 0), -90))
check("heading: north-east", near(Logic.heading(1, -1), 45))

check("unit: floor", Logic.unit(0) == 8)
check("unit: mid", Logic.unit(420) == 10)
check("unit: ceiling", Logic.unit(5000) == 18)

-- squareUp: quarter turns become plain boxes
local sx, sz, rot = Logic.squareUp(0.25, 30, 90)
check("squareUp: 90 swaps", sx == 30 and sz == 0.25 and rot == 0)
sx, sz, rot = Logic.squareUp(0.25, 30, -90)
check("squareUp: -90 swaps", sx == 30 and sz == 0.25 and rot == 0)
sx, sz, rot = Logic.squareUp(0.25, 30, 180)
check("squareUp: 180 keeps", sx == 0.25 and sz == 30 and rot == 0)
sx, sz, rot = Logic.squareUp(0.25, 30, -180)
check("squareUp: -180 keeps", sx == 0.25 and sz == 30 and rot == 0)
sx, sz, rot = Logic.squareUp(4, 6, 0)
check("squareUp: 0", sx == 4 and sz == 6 and rot == 0)
sx, sz, rot = Logic.squareUp(4, 6, 89.9995)
check("squareUp: float noise", sx == 6 and sz == 4 and rot == 0)
sx, sz, rot = Logic.squareUp(4, 6, 30)
check("squareUp: a real angle stays", sx == 4 and sz == 6 and rot == 30)

-- clampSquare (minimap edge pips)
local ox, oy, out = Logic.clampSquare(10, -5, 50)
check("clamp: inside", ox == 10 and oy == -5 and not out)
ox, oy, out = Logic.clampSquare(100, 0, 50)
check("clamp: east", near(ox, 50) and near(oy, 0) and out)
ox, oy, out = Logic.clampSquare(100, 100, 50)
check("clamp: corner", near(ox, 50) and near(oy, 50) and out)
ox, oy, out = Logic.clampSquare(-200, 100, 50)
check("clamp: keeps the direction", near(ox, -50) and near(oy, 25) and out)
ox, oy, out = Logic.clampSquare(50, 0, 50)
check("clamp: on the edge is inside", not out and ox == 50)

-- edge: the on-screen guide arrow
local W, H = 1000, 800
local inset = { left = 50, top = 100, right = 50, bottom = 120 }
local x, y, r, onScreen = Logic.edge(500, 400, true, W, H, inset)
check("edge: target in view -> arrow on it, pointing down", x == 500 and y == 400 and r == 180 and onScreen)
x, y, r, onScreen = Logic.edge(2000, 390, true, W, H, inset)
check("edge: off right", near(x, 950) and near(y, 390) and near(r, 90) and not onScreen, `{x},{y},{r}`)
x, y, r = Logic.edge(-500, 390, true, W, H, inset)
check("edge: off left", near(x, 50) and near(y, 390) and near(r, -90), `{x},{y},{r}`)
x, y, r = Logic.edge(500, -300, true, W, H, inset)
check("edge: off top", near(x, 500) and near(y, 100) and near(r, 0), `{x},{y},{r}`)
x, y, r = Logic.edge(500, 2000, true, W, H, inset)
check("edge: off bottom", near(x, 500) and near(y, 680) and near(math.abs(r), 180), `{x},{y},{r}`)
x, y, r, onScreen = Logic.edge(500, 390, false, W, H, inset)
check("edge: right behind you -> bottom, pointing down", near(x, 500) and near(y, 680) and near(math.abs(r), 180))
check("edge: behind is never 'on screen'", not onScreen)
x, y, r = Logic.edge(200, 300, false, W, H, inset)
check("edge: behind, mirrored to the right half", x > 500 and y > 390 and r > 0 and r < 180, `{x},{y},{r}`)
x, y, r = Logic.edge(940, 120, false, W, H, inset)
check("edge: behind is never pointing up", y > 390 and math.abs(r) > 90, `{x},{y},{r}`)
math.randomseed(7)
local inside = true
for _ = 1, 2000 do
	local sx2, sy2 = math.random(-3000, 4000), math.random(-3000, 4000)
	local ex, ey, er = Logic.edge(sx2, sy2, math.random() < 0.5, W, H, inset)
	local ok = finite(ex) and finite(ey) and finite(er)
	ok = ok and ex >= 50 - 1e-6 and ex <= 950 + 1e-6 and ey >= 100 - 1e-6 and ey <= 680 + 1e-6
	if not ok then
		inside = false
	end
end
check("edge: always inside the inset screen", inside)
x, y, r = Logic.edge(10, 10, true, 0, 0, { left = 0, top = 0, right = 0, bottom = 0 })
check("edge: a zero-size screen stays finite", finite(x) and finite(y) and finite(r))

-- pushOut: a guide arrow steps off the HUD, inward from the edge the element hugs (1920 x 1080 screen)
local SW, SH = 1920, 1080
local miniBox = { x0 = 1730, y0 = 400, x1 = 1910, y1 = 580 } -- minimap on the right edge
local panelBox = { x0 = 760, y0 = 950, x1 = 1160, y1 = 1070 } -- hero panel at the bottom
local bannerBox = { x0 = 650, y0 = 60, x1 = 1270, y1 = 175 } -- banner at the top
x, y = Logic.pushOut(1850, 500, 20, miniBox, SW, SH)
check("pushOut: off the minimap, to its left", near(x, 1710) and near(y, 500), `{x},{y}`)
x, y = Logic.pushOut(960, 1000, 20, panelBox, SW, SH)
check("pushOut: off the hero panel, up", near(x, 960) and near(y, 930), `{x},{y}`)
x, y = Logic.pushOut(900, 150, 20, bannerBox, SW, SH)
check("pushOut: off the banner, down", near(x, 900) and near(y, 195), `{x},{y}`)
x, y = Logic.pushOut(1850, 300, 20, miniBox, SW, SH)
check("pushOut: clear of it -> unchanged", x == 1850 and y == 300)
x, y = Logic.pushOut(1850, 395, 20, miniBox, SW, SH)
check("pushOut: the arrow's edge touching counts", near(x, 1710) and near(y, 395), `{x},{y}`)
x, y = Logic.pushOut(60, 500, 20, { x0 = 6, y0 = 440, x1 = 128, y1 = 560 }, SW, SH)
check("pushOut: left-edge element pushes right", near(x, 148) and near(y, 500), `{x},{y}`)
-- phone landscape: a 99 px minimap at the right edge is still a right-edge element (not top / bottom)
x, y = Logic.pushOut(600, 190, 14, { x0 = 550, y0 = 136, x1 = 661, y1 = 247 }, 667, 375)
check("pushOut: phone minimap pushes left", near(x, 536) and near(y, 190), `{x},{y}`)

check("distance text", Logic.distanceText("SAFE ZONE", 123.4) == "SAFE ZONE  123 studs")
check("distance text rounds", Logic.distanceText("EXIT", 99.6) == "EXIT  100 studs")

-- fullLayout: phone, tablet, PC and TV, landscape and portrait --------------------------------------------------
-- the town's aspect from the contract's map facts: x -186..186 (hedge), z -262 (exit road end)..186, + 6 margin.
-- v3 kept it: the shops district is inside the hedge, and Map.Backdrop (outside it) is never drawn.
local TOWN = (372 + 12) / (448 + 12)
local SCREENS = {
	{ 1920, 1080 },
	{ 2560, 1440 },
	{ 1366, 768 },
	{ 1280, 720 },
	{ 1024, 768 },
	{ 768, 1024 },
	{ 844, 390 },
	{ 667, 375 },
	{ 390, 844 },
	{ 375, 667 },
	{ 800, 800 },
}
for _, s in SCREENS do
	for _, aspect in { TOWN, 0.6, 1.4 } do
		local w, h = s[1], s[2]
		local L = Logic.fullLayout(w, h, aspect)
		local tag = `{w}x{h} @{string.format("%.2f", aspect)}`
		local function within(b: Logic.Box): boolean
			return b.x >= -1e-6 and b.y >= -1e-6 and b.x + b.w <= w + 1e-6 and b.y + b.h <= h + 1e-6
		end
		check(`layout {tag}: header on screen`, within(L.header))
		check(`layout {tag}: map on screen`, within(L.map), `{L.map.x},{L.map.y} {L.map.w}x{L.map.h}`)
		check(`layout {tag}: key on screen`, within(L.legend), `{L.legend.x},{L.legend.y} {L.legend.w}x{L.legend.h}`)
		check(`layout {tag}: map keeps the town's shape`, near(L.map.w / L.map.h, aspect, 1e-6))
		check(`layout {tag}: map under the header`, L.map.y >= L.header.y + L.header.h)
		check(`layout {tag}: key under the header`, L.legend.y >= L.header.y + L.header.h)
		if L.wide then
			check(`layout {tag}: landscape key right of the map`, L.legend.x >= L.map.x + L.map.w)
		else
			check(`layout {tag}: portrait key under the map`, L.legend.y >= L.map.y + L.map.h)
		end
		check(`layout {tag}: wide = landscape`, L.wide == (w >= h * 1.05))
		check(`layout {tag}: marker unit`, L.unit >= 8 and L.unit <= 18)
		-- the real town gets a fifth of the screen at least; odd shapes (stress cases) a bit less
		local share = if aspect == TOWN then 0.2 else 0.15
		check(`layout {tag}: the map is big`, L.map.w * L.map.h >= share * w * h, `{L.map.w * L.map.h / (w * h)}`)
		check(`layout {tag}: the key is usable`, L.legend.w >= 120 and L.legend.h >= 110)
	end
end

-- contract wiring (static): the user's asks are in the sources, and ResidentService feeds the map -------------
local function source(path: string): string
	if not fs.isFile(path) then
		print(`FAIL cannot read {path}: run from the game folder (lune run tests/lune/townmap.spec.luau)`)
		process.exit(1)
	end
	return fs.readFile(path)
end
local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end
local townMap = source("src/client/TownMap.luau")
local draw = source("src/client/TownMapDraw.luau")
local guide = source("src/client/TownMapGuide.luau")
local client = source("src/client/init.client.luau")
local residents = source("src/server/Services/ResidentService.luau")
local net = source("src/shared/Net.luau")

check("wired: client init calls TownMap.init(ctx)", has(client, "TownMap.init(ctx)"))
check("wired: MAP button position", has(townMap, "UDim2.new(0, 12, 0.42, 54)"))
check("wired: MAP button label", has(townMap, 'Ui.button("MAP"'))
check("wired: minimap position", has(townMap, "UDim2.new(1, -12, 0.32, 0)") and has(townMap, "Vector2.new(1, 0)"))
check("wired: Select toggles", has(townMap, "Enum.KeyCode.ButtonSelect"))
check("wired: B closes", has(townMap, "Enum.KeyCode.ButtonB"))
check("wired: Config.map.toggleKey", has(townMap, "cfg.toggleKey"))
check("wired: reads the Resident tag", has(townMap, "ctx.Net.RESIDENT_TAG"))
check("wired: Net.Ping alerts", has(townMap, "ctx.Net.Ping"))
check("safe zone label", has(draw, '"SAVE TOWNSFOLK HERE"'))
check("exit locked label", has(draw, "LOCKED - call the police"))
check("exit open label", has(draw, '"ESCAPE"'))
check("guide arrow text", has(guide, '"SAFE ZONE"') and has(guide, '"EXIT"'))
check("guide beacon is neon", has(guide, "Enum.Material.Neon"))
check("guide beacon is client-only (camera)", has(guide, "Workspace.CurrentCamera"))
check(
	"guide arrows keep off the MAP button column",
	has(townMap, 'Guide.step(if role() == "Hero" then root else nil, mapButton, guideAvoid)')
)
check("guide arrows step around the minimap", has(townMap, "table.insert(guideAvoid, mini)"))
-- the Hud elements the arrows step around are looked up by name: keep the names in step with Hud.luau
local hudSrc = source("src/client/Hud.luau")
check("Hud: ScreenGui EscapeHud", has(hudSrc, 'Name = "EscapeHud"'))
for _, name in { "Banner", "HeroPanel", "Hiding" } do
	check(`Hud: {name} (guide arrows avoid it)`, has(hudSrc, `Name = "{name}"`) and has(townMap, `"{name}"`))
end
check("Net: Resident tag", has(net, 'Net.RESIDENT_TAG = "Resident"'))
check("Net: Ping remote", has(net, 'Net.Ping = "Ping"'))
for _, attr in { "DisplayName", "Special", "State", "LeaderUserId" } do
	check(`ResidentService sets {attr}`, has(residents, `SetAttribute("{attr}"`))
end
check("ResidentService tags townsfolk", has(residents, "AddTag(ctx.Net.RESIDENT_TAG)"))
-- every state ResidentService writes is one the map knows (Home / Following / Fleeing shown, the rest hidden)
local KNOWN = { Home = true, Following = true, Fleeing = true, Rescued = true, Caught = true }
local states = 0
for st in string.gmatch(residents, 'setState%(r, "(%a+)"') do
	states += 1
	check(`ResidentService state {st} is known to the map`, KNOWN[st] == true)
end
check("ResidentService writes all five states", states >= 5, tostring(states))

-- v3 map (static): the Harvest Road shops draw as their own kind, every named area has a tint, the backdrop stays
-- off the map, the layout hands AmbientService its routes and porch spots, and the cross street is Harvest Road
local geoSrc = source("src/client/TownMapGeo.luau")
local logicSrc = source("src/client/TownMapLogic.luau")
local builder = source("src/server/World/MapBuilder.luau")
check("geo: Shop-tagged buildings draw as kind shop", has(geoSrc, 'GetAttribute("Shop")') and has(geoSrc, '"shop"'))
check("draw: a style for shops", string.find(draw, "\n%s*shop = {") ~= nil)
check("draw: shops get the buildings' rounded corners", has(draw, 'r.kind == "shop"'))
check("geo: the backdrop is never read (scenery outside the hedge)", not has(geoSrc, "Backdrop"))
check(
	"geo: the mausoleum and the gazebo draw as outbuildings",
	has(geoSrc, "Mausoleum = true") and has(geoSrc, "Gazebo = true")
)
local areaNames = string.match(logicSrc, "local AREA_NAMES = (%b{})") or ""
local areaTints = string.match(draw, "local AREA_TINT: [^=]+= (%b{})") or ""
local named = 0
for key in string.gmatch(areaNames, "(%a+) = ") do
	named += 1
	check(`area {key}: has a tint`, string.find(areaTints, key .. " = ", 1, true) ~= nil)
end
check("areas: the names table was read", named >= 5, tostring(named))
check("builder: the Garden area model", has(builder, 'Build.model(areas, "Garden")'))
for _, field in { "ambientRoutes: { { Vector3 } }", "porchSpots: { CFrame }" } do
	check(`layout field {field}`, has(builder, field))
end
check("builder: shops are tagged for the map", has(source("src/server/World/Shops.luau"), 'SetAttribute("Shop", true)'))
-- never "Elm Street" (a horror-franchise name): the cross street is Harvest Road everywhere players or docs see it
for _, path in { "src/server/World/MapBuilder.luau", "README.md", "docs/CONTRACTS-V2.md", "docs/GDD.md" } do
	check(`{path}: no "Elm" street name`, not has(source(path), "Elm St"))
end
check("builder: Harvest Road", has(builder, "Harvest Road"))

print(`townmap.spec: {count - failures}/{count} passed`)
if failures > 0 then
	process.exit(1)
end
