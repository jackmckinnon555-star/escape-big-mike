--!strict
-- Sounds: the client's sound board. Ids come from Config.sounds; an empty id is skipped, and any sound that
-- fails to load (ContentProvider) is dropped silently, so a missing asset never breaks the game.
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

local Workspace = game:GetService("Workspace")

local Sounds = {}
local sounds: { [string]: Sound } = {}
local baseVolume: { [string]: number } = {}
local cuts: { [string]: number } = {}
local defs: { [string]: any } = {}

function Sounds.init(c)
	local folder = Instance.new("Folder")
	folder.Name = "EscapeSounds"
	folder.Parent = SoundService
	local list: { Instance } = {}
	for name, def in c.Config.sounds do
		defs[name] = def
		if def.id ~= "" then
			local s = Instance.new("Sound")
			s.Name = name
			s.SoundId = def.id
			s.Volume = def.volume
			s.Looped = def.looped == true
			s.PlaybackSpeed = def.speed or 1
			s.Parent = folder
			sounds[name] = s
			baseVolume[name] = def.volume
			if def.cut then
				cuts[name] = def.cut
			end
			table.insert(list, s)
		end
	end
	task.spawn(function()
		ContentProvider:PreloadAsync(list, function(assetId: string, status: Enum.AssetFetchStatus)
			if status ~= Enum.AssetFetchStatus.Success then
				for name, s in sounds do
					if s.SoundId == assetId then
						sounds[name] = nil
						s:Destroy()
						warn(`[Sounds] {name} did not load; skipped`)
					end
				end
			end
		end)
	end)
end

function Sounds.play(name: string)
	local s = sounds[name]
	if s then
		s:Play()
		local cut = cuts[name]
		if cut then
			task.delay(cut, function()
				if s.Parent then
					s:Stop()
				end
			end)
		end
	end
end

-- Play a one-shot in 3D at a part or a world point (a car alarm, a firecracker, a roar, the tractor), with its
-- Config.sounds speed, cut and rolloff; the sound cleans itself up. Skipped if the sound failed to load.
function Sounds.at(name: string, where: BasePart | Vector3)
	local def = defs[name]
	if not def or not sounds[name] then
		return
	end
	local parent: BasePart
	local anchor: Part? = nil
	if typeof(where) == "Vector3" then
		local a = Instance.new("Part")
		a.Anchored = true
		a.CanCollide = false
		a.CanQuery = false
		a.CanTouch = false
		a.Transparency = 1
		a.Size = Vector3.new(0.2, 0.2, 0.2)
		a.CFrame = CFrame.new(where)
		a.Parent = Workspace.CurrentCamera
		anchor = a
		parent = a
	else
		parent = where :: BasePart
	end
	local s = Instance.new("Sound")
	s.SoundId = def.id
	s.Volume = def.volume
	s.PlaybackSpeed = def.speed or 1
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 10
	s.RollOffMaxDistance = def.rolloff or 120
	s.Parent = parent
	s:Play()
	local life = def.cut or 12
	task.delay(life, function()
		s:Destroy()
		if anchor then
			anchor:Destroy()
		end
	end)
end

-- Keep a looped sound at a volume (0..1 of its base) and speed; volume ~0 stops it.
function Sounds.loop(name: string, level: number, speed: number?)
	local s = sounds[name]
	if not s then
		return
	end
	if level > 0.02 then
		s.Volume = (baseVolume[name] or 1) * level
		s.PlaybackSpeed = speed or (defs[name] and defs[name].speed) or 1
		if not s.IsPlaying then
			s:Play()
		end
	elseif s.IsPlaying then
		s:Stop()
	end
end

return Sounds
