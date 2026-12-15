--!strict
-- place_lint.luau: static checks on the BUILT place file (run by tools/check_game.py via Lune).
--   lune run tools/place_lint.luau build/escape-big-mike.rbxl
-- Fails (exit 1) on: classes the Place Publishing API skips or that we ban, a missing/extra service,
-- a script without --!strict (vendored code excepted), numeric asset requires, loadstring,
-- and settings this game relies on (ground level, lobby spawn, Future lighting, streaming off, TextChatService chat).
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local path = process.args[1] or "build/escape-big-mike.rbxl"
local game = roblox.deserializePlace(fs.readFile(path))

local failures = 0
local checks = 0
local function check(name: string, ok: boolean, detail: string?)
	checks += 1
	if not ok then
		failures += 1
		print(`FAIL {name}{if detail then ": " .. detail else ""}`)
	end
end

-- 1) Banned classes (Place Publishing skips CSG/wraps; EditableMesh/SurfaceAppearance are not publishable).
local BANNED = {
	UnionOperation = true,
	NegateOperation = true,
	IntersectOperation = true,
	PartOperation = true,
	EditableMesh = true,
	EditableImage = true,
	SurfaceAppearance = true,
	BaseWrap = true,
	WrapLayer = true,
	WrapTarget = true,
}
local banned = {}
for _, inst in game:GetDescendants() do
	if BANNED[inst.ClassName] then
		table.insert(banned, inst:GetFullName())
	end
end
check("no banned classes", #banned == 0, table.concat(banned, ", "))

-- 2) World settings the builders assume.
local ws = game:GetService("Workspace")
local bp = ws:FindFirstChild("Baseplate")
local bpTop = bp and (bp :: any).CFrame.Position.Y + (bp :: any).Size.Y / 2
check("Baseplate top at y = 0", bp ~= nil and math.abs(bpTop - 0) < 0.01, bp and `top is {bpTop}` or "missing")
local spawn = ws:FindFirstChild("LobbySpawn")
check("LobbySpawn is a SpawnLocation", spawn ~= nil and spawn.ClassName == "SpawnLocation")
if spawn then
	local z = (spawn :: any).CFrame.Position.Z
	check("LobbySpawn sits in the lobby (z > 190)", z > 190, `z is {z}`)
end
check("StreamingEnabled off", (ws :: any).StreamingEnabled == false)
check(
	"Lighting.Technology = Future",
	tostring((game:GetService("Lighting") :: any).Technology) == "Enum.Technology.Future"
)
-- a Rojo-built place without a TextChatService entry comes out as LegacyChatService (retired), so
-- default.project.json pins ChatVersion (2026-11-02 chat-window audit)
local chatVersion = tostring((game:GetService("TextChatService") :: any).ChatVersion)
check("ChatVersion is TextChatService", chatVersion == "Enum.ChatVersion.TextChatService", chatVersion)

-- 3) Required tree.
local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local SP = game:GetService("StarterPlayer")
local shared = RS:FindFirstChild("Shared")
check("ReplicatedStorage.Shared", shared ~= nil)
if shared then
	for _, name in { "Config", "Net", "Rules" } do
		local m = shared:FindFirstChild(name)
		check(`Shared.{name} ModuleScript`, m ~= nil and m.ClassName == "ModuleScript")
	end
end
local server = SSS:FindFirstChild("Server")
check("ServerScriptService.Server is a Script", server ~= nil and server.ClassName == "Script")
local world = server and server:FindFirstChild("World")
for _, name in { "Build", "Props", "House", "HouseDecor", "Shops", "Backdrop", "MapBuilder", "KillerRig", "AshbyKit" } do
	local m = world and world:FindFirstChild(name)
	check(`Server.World.{name}`, m ~= nil and m.ClassName == "ModuleScript")
end
local lib = server and server:FindFirstChild("Lib")
local nav = lib and lib:FindFirstChild("Nav")
check("Server.Lib.Nav", nav ~= nil and nav.ClassName == "ModuleScript")
local sps = SP:FindFirstChild("StarterPlayerScripts")
local client = sps and sps:FindFirstChild("Client")
check("StarterPlayerScripts.Client is a LocalScript", client ~= nil and client.ClassName == "LocalScript")
for _, name in { "Hud", "Ui", "Controls", "Fear", "Sounds", "Prompts", "AshbyClient" } do
	local m = client and client:FindFirstChild(name)
	check(`Client.{name}`, m ~= nil and m.ClassName == "ModuleScript")
end

-- 4) Every service in the bootstrap ORDER exists, and no service module is left out of ORDER.
if server then
	local src = (server :: any).Source :: string
	local orderBlock = string.match(src, "local ORDER = (%b{})") or ""
	local order = {}
	for name in string.gmatch(orderBlock, '"(%w+)"') do
		order[name] = true
	end
	local services = server:FindFirstChild("Services")
	check("Server.Services folder", services ~= nil)
	local present = {}
	if services then
		for _, m in services:GetChildren() do
			present[m.Name] = true
			check(`service {m.Name} listed in ORDER`, order[m.Name] == true)
		end
	end
	for name in order do
		check(`ORDER entry {name} exists`, present[name] == true)
	end
end

-- 5) Script hygiene.
for _, inst in game:GetDescendants() do
	if inst:IsA("LuaSourceContainer") then
		local full = inst:GetFullName()
		local src = (inst :: any).Source :: string
		local vendored = string.find(full, "Vendor", 1, true) ~= nil
		local isJson = inst.ClassName == "ModuleScript"
			and string.sub(src, 1, 6) == "return"
			and not string.find(src, "--!", 1, true)
		if not vendored and not isJson then
			check(`--!strict {full}`, string.sub(src, 1, 9) == "--!strict")
		end
		check(`no numeric require {full}`, string.find(src, "require%s*%(%s*%d") == nil)
		check(`no loadstring {full}`, string.find(src, "loadstring", 1, true) == nil)
	end
end

print(`place_lint: {checks - failures}/{checks} passed ({path})`)
if failures > 0 then
	process.exit(1)
end
