--!strict
-- Backdrop: depth beyond the hedge. Two-storey house silhouettes (a lit window or two) just outside the town and a
-- dark treeline further out, all round, so the 18-stud hedge no longer looks like the edge of the world.
-- Pure scenery in its own top-level folder (Map.Backdrop): anchored, no collision, no queries, no shadows, no lights,
-- few parts. Nobody can reach it (the hedges are 18 tall and the movement guard keeps everyone inside x/z +-186),
-- the town map never reads it (TownMapGeo reads named folders only), and having no lights it adds no lit zones
-- (MapService.IsLit). Seeded from its own Random.
local Build = require(script.Parent.Build)

local Backdrop = {}

local CROWNS = { Color3.fromRGB(16, 26, 20), Color3.fromRGB(20, 30, 22), Color3.fromRGB(24, 28, 24) }
local HOUSE = Color3.fromRGB(22, 22, 28)
local ROOF = Color3.fromRGB(14, 14, 18)
local WINDOW = Color3.fromRGB(255, 186, 110)

-- Everything here is decor (Build.decor and decor-like balls/wedges): never collides, never blocks a ray.
local function ball(f: Folder, d: number, pos: Vector3, color: Color3)
	Build.ball(f, d, pos, color, Enum.Material.Grass, false)
end

-- A tall house facing `toward` (the town): a block, a gable roof, maybe a lit window or two.
local function house(f: Folder, pos: Vector3, toward: Vector3, rng: Random)
	local w, d, h = rng:NextNumber(18, 24), rng:NextNumber(14, 18), rng:NextNumber(18, 24)
	local cf = CFrame.lookAt(pos, Vector3.new(toward.X, pos.Y, toward.Z))
	Build.decor(f, Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), HOUSE, Enum.Material.SmoothPlastic)
	local rh, half = 8, d / 2 + 1
	for _, side in { -1, 1 } do
		Build.wedge(
			f,
			Vector3.new(w + 1, rh, half),
			cf * CFrame.new(0, h + rh / 2, side * half / 2) * CFrame.Angles(0, if side < 0 then 0 else math.pi, 0),
			ROOF,
			Enum.Material.Slate,
			false
		)
	end
	for _ = 1, rng:NextInteger(0, 2) do
		Build.decor(
			f,
			Vector3.new(2.2, 3, 0.3),
			cf * CFrame.new(rng:NextNumber(-w / 3, w / 3), if rng:NextNumber() < 0.5 then h * 0.3 else h * 0.75, -d / 2),
			WINDOW,
			Enum.Material.Neon
		)
	end
end

function Backdrop.build(root: Instance): Folder
	local f = Build.folder(root, "Backdrop")
	local rng = Random.new(3313)
	-- the treeline: a ring of big dark crowns ~250 studs out
	local function crown(x: number, z: number)
		local dia = rng:NextNumber(30, 40)
		ball(f, dia, Vector3.new(x, dia * 0.38, z), CROWNS[rng:NextInteger(1, #CROWNS)])
	end
	for z = -300, 320, 22 do
		crown(-252 + rng:NextNumber(-8, 8), z)
		crown(252 + rng:NextNumber(-8, 8), z)
	end
	for x = -230, 230, 24 do
		crown(x, -300 + rng:NextNumber(-8, 8))
		crown(x, 330 + rng:NextNumber(-8, 8))
	end
	-- houses just outside the hedge (tall enough to show over it), facing the town
	local center = Vector3.new(0, 0, 0)
	for _, z in { -150, -40, 70, 180 } do
		house(f, Vector3.new(-222, 0, z + rng:NextNumber(-12, 12)), center, rng)
		house(f, Vector3.new(222, 0, z + rng:NextNumber(-12, 12)), center, rng)
	end
	for _, x in { -150, -80, 80, 150 } do
		house(f, Vector3.new(x + rng:NextNumber(-10, 10), 0, -232), center, rng)
		house(f, Vector3.new(x + rng:NextNumber(-10, 10), 0, 304), Vector3.new(0, 0, 238), rng)
	end
	-- never a collider, never in a ray: wedges and balls are built non-solid above, decor is decor; make sure
	for _, d in f:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end
	return f
end

return Backdrop
