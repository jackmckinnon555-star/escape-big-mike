--!strict
-- RemoteGate: creates every RemoteEvent from Net and wraps client->server handlers with a per-player
-- token bucket and pcall, so one bad or spammy client can never break a service.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local RemoteGate = {}
local ctx: any
local folder: Folder
local buckets: { [Player]: { [string]: { tokens: number, last: number } } } = {}

function RemoteGate.Init(c)
	ctx = c
	folder = Instance.new("Folder")
	folder.Name = ctx.Net.FOLDER
	for _, name in ctx.Net.ClientToServer do
		local r = Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = folder
	end
	for _, name in ctx.Net.ServerToClient do
		local r = Instance.new("RemoteEvent")
		r.Name = name
		-- server-to-client only: drop anything a client fires at it (unheard events would queue up on the server)
		r.OnServerEvent:Connect(function() end)
		r.Parent = folder
	end
	folder.Parent = ReplicatedStorage
	Players.PlayerRemoving:Connect(function(p)
		buckets[p] = nil
	end)
end

local function allow(player: Player, name: string, ratePerSec: number, burst: number): boolean
	local now = os.clock()
	local pb = buckets[player]
	if not pb then
		pb = {}
		buckets[player] = pb
	end
	local b = pb[name]
	if not b then
		b = { tokens = burst, last = now }
		pb[name] = b
	end
	b.tokens = math.min(burst, b.tokens + (now - b.last) * ratePerSec)
	b.last = now
	if b.tokens < 1 then
		return false
	end
	b.tokens -= 1
	return true
end

-- Connect a validated handler. opts.rate = allowed calls per second, opts.burst = bucket size.
function RemoteGate.On(name: string, handler: (Player, ...any) -> ...any, opts: { rate: number, burst: number }?)
	local remote = folder:FindFirstChild(name) :: RemoteEvent
	assert(remote, `unknown remote {name}`)
	local rate = if opts then opts.rate else 4
	local burst = if opts then opts.burst else 8
	remote.OnServerEvent:Connect(function(player: Player, ...)
		if not allow(player, name, rate, burst) then
			return
		end
		local ok, err = pcall(handler, player, ...)
		if not ok then
			warn(`[RemoteGate] {name} from {player.UserId}: {err}`)
		end
	end)
end

function RemoteGate.Fire(player: Player, name: string, ...: any)
	local remote = folder:FindFirstChild(name) :: RemoteEvent
	if remote then
		remote:FireClient(player, ...)
	end
end

function RemoteGate.FireAll(name: string, ...: any)
	local remote = folder:FindFirstChild(name) :: RemoteEvent
	if remote then
		remote:FireAllClients(...)
	end
end

function RemoteGate.Notify(player: Player, text: string, kind: string?)
	RemoteGate.Fire(player, ctx.Net.Notify, text, kind or "info")
end

function RemoteGate.NotifyAll(text: string, kind: string?)
	RemoteGate.FireAll(ctx.Net.Notify, text, kind or "info")
end

return RemoteGate
