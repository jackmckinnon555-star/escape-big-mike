--!strict
-- KillerRig: builds Big Mike. An ORIGINAL design: a giant (about twice a hero's height, see Config.killer.scale) in
-- harvest-coloured overalls under a tattered coat, with a "MIKE" name patch, a curved harvest sickle (he reaps
-- sideways) and a Halloween costume mask.
-- Skins swap the mask, its effects and the colours. The Shop sells them by id (Shared.Catalog): Pumpkin (default),
-- Patchwork, Scarecrow, Bone, Inferno (VIP) and Wraith (Monster Pack). AI killers wear Config.killer.skins in order.
-- To add a skin: add an entry to SKINS (suit colour + a mask builder); list it in Config.killer.skins for the AI.
-- Keep skins original: no lookalikes of protected film/game characters (rbx-games IP rule). In particular never a
-- blank white human-face mask, never navy/slate-grey workwear on the default skin, never a kitchen or carving knife
-- and never an overhead stab: together with the name "Mike" and Halloween night those read as one film's slasher.
-- Everything is Parts plus built-in effects (Fire, Smoke, ParticleEmitter with its default texture, PointLight).
-- Every costume part is massless and never collides, so the body underneath is all that touches the world.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local Build = require(script.Parent.Build)

local KillerRig = {}

export type Rig = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	head: BasePart,
	rigType: string,
}

type Parts = {
	head: BasePart,
	chest: BasePart,
	waist: BasePart,
	rightGrip: BasePart,
	leftGrip: BasePart,
	gripOffset: CFrame,
	feet: { BasePart },
	k: number, -- body size relative to a default hero (about 2.1 for the giant): props scale with it
}

-- Costume part welded to a body part with a fixed offset (independent of where the body part is right now).
local function wear(
	parent: BasePart,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material,
	props: { [string]: any }?
): Part
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = true
	if props then
		for k, v in props do
			(p :: any)[k] = v
		end
	end
	p.CFrame = parent.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = parent
	weld.Part1 = p
	weld.C0 = offset
	weld.Parent = p
	p.Parent = parent.Parent
	return p
end

-- An invisible anchor for an effect or a light.
local function anchor(parent: BasePart, offset: CFrame): Part
	return wear(
		parent,
		Vector3.new(0.2, 0.2, 0.2),
		offset,
		Color3.new(),
		Enum.Material.SmoothPlastic,
		{ Transparency = 1, CastShadow = false }
	)
end

local function hideHead(head: BasePart)
	head.Transparency = 1
	for _, d in head:GetChildren() do
		if d:IsA("Decal") then
			d:Destroy()
		end
	end
end

local function shade(c: Color3, f: number): Color3
	return Color3.new(math.clamp(c.R * f, 0, 1), math.clamp(c.G * f, 0, 1), math.clamp(c.B * f, 0, 1))
end

local function pointLight(parent: BasePart, color: Color3, range: number, brightness: number): PointLight
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = parent
	return light
end

-- Glowing sparks drifting upwards (default particle texture).
local function embers(parent: BasePart, k: number, rate: number, color: Color3)
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(color, Color3.fromRGB(255, 60, 10))
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Size = NumberSequence.new(0.14 * k, 0)
	e.Transparency = NumberSequence.new(0.1, 1)
	e.Lifetime = NumberRange.new(0.8, 1.7)
	e.Rate = rate
	e.Speed = NumberRange.new(1.2 * k, 2.6 * k)
	e.SpreadAngle = Vector2.new(30, 30)
	e.Acceleration = Vector3.new(0, 1.5 * k, 0)
	e.RotSpeed = NumberRange.new(-120, 120)
	e.EmissionDirection = Enum.NormalId.Top
	e.Parent = parent
end

-- Soft drifting haze (default particle texture, unlit): smoke curls, shadow wisps, falling straw.
local function haze(
	parent: BasePart,
	k: number,
	rate: number,
	color: Color3,
	size: number,
	rise: number,
	transparency: number
)
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(color)
	e.LightEmission = 0
	e.LightInfluence = 0.2
	e.Size = NumberSequence.new(size * k * 0.5, size * k)
	e.Transparency = NumberSequence.new(transparency, 1)
	e.Lifetime = NumberRange.new(1.4, 2.6)
	e.Rate = rate
	e.Speed = NumberRange.new(0.3 * k, 0.9 * k)
	e.SpreadAngle = Vector2.new(40, 40)
	e.Acceleration = Vector3.new(0, rise * k, 0)
	e.Drag = 1
	e.RotSpeed = NumberRange.new(-30, 30)
	e.Rotation = NumberRange.new(0, 360)
	e.EmissionDirection = Enum.NormalId.Top
	e.Parent = parent
end

-- Flame tongues licking up out of the parent's whole volume (default particle texture, fully lit). A Fire instance
-- alone looks small on a giant's head from across the street (Studio screenshots 2026-10-13).
local function flames(parent: BasePart, k: number, rate: number)
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 200, 80)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 110, 20)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(170, 30, 5)),
	})
	e.LightEmission = 0.8
	e.LightInfluence = 0
	e.Size = NumberSequence.new(0.9 * k, 0.2 * k)
	e.Transparency = NumberSequence.new(0.05, 1)
	e.Lifetime = NumberRange.new(0.5, 1)
	e.Rate = rate
	e.Speed = NumberRange.new(2 * k, 4 * k)
	e.SpreadAngle = Vector2.new(20, 20)
	e.Acceleration = Vector3.new(0, 3 * k, 0)
	e.RotSpeed = NumberRange.new(-90, 90)
	e.Rotation = NumberRange.new(0, 360)
	e.EmissionDirection = Enum.NormalId.Top
	e.Parent = parent
end

local function fire(parent: BasePart, size: number, heat: number)
	local f = Instance.new("Fire")
	f.Size = math.clamp(size, 2, 30)
	f.Heat = heat
	f.Color = Color3.fromRGB(255, 130, 30)
	f.SecondaryColor = Color3.fromRGB(190, 30, 10)
	f.Parent = parent
end

local GLOW = Color3.fromRGB(255, 170, 40)
local BALL = Enum.PartType.Ball
local NEON = Enum.Material.Neon
local FABRIC = Enum.Material.Fabric

type Skin = { suit: Color3, skinTone: Color3, coat: Color3, mask: (Parts) -> () }

-- A carved jack-o'-lantern shell (shared by Pumpkin and Inferno). Returns the shell size and its centre offset.
local function pumpkinShell(head: BasePart, shell: Color3, lobe: Color3, material: Enum.Material): (number, CFrame)
	local s = head.Size.Y * 1.9
	local up = CFrame.new(0, s * 0.12, 0)
	wear(head, Vector3.new(s, s, s), up, shell, material, { Shape = BALL })
	for _, x in { -0.24, 0.24 } do
		wear(
			head,
			Vector3.new(s * 0.8, s * 0.8, s * 0.8),
			up * CFrame.new(x * s, -s * 0.05, 0.02 * s),
			lobe,
			material,
			{
				Shape = BALL,
			}
		)
	end
	wear(
		head,
		Vector3.new(s * 0.22, s * 0.13, s * 0.13),
		up * CFrame.new(0, s * 0.5, 0) * CFrame.Angles(0, 0, math.rad(80)),
		Color3.fromRGB(56, 60, 30),
		Enum.Material.Wood,
		{ Shape = Enum.PartType.Cylinder }
	)
	return s, up
end

local SKINS: { [string]: Skin } = {
	-- A carved jack-o'-lantern helmet: a glowing face, embers drifting out of it, a curl of smoke from the stem.
	Pumpkin = {
		suit = Color3.fromRGB(62, 70, 38), -- vine-olive overalls, the colour of the pumpkin's stem
		skinTone = Color3.fromRGB(150, 120, 100),
		coat = Color3.fromRGB(46, 36, 30),
		mask = function(b: Parts)
			local head = b.head
			hideHead(head)
			local s, up = pumpkinShell(
				head,
				Color3.fromRGB(222, 104, 20),
				Color3.fromRGB(184, 80, 14),
				Enum.Material.SmoothPlastic
			)
			local face = -s * 0.47
			for _, x in { -0.19, 0.19 } do
				wear(
					head,
					Vector3.new(s * 0.17, s * 0.17, 0.2),
					up * CFrame.new(x * s, s * 0.1, face) * CFrame.Angles(0, 0, math.rad(45)),
					GLOW,
					NEON,
					{ CastShadow = false }
				)
			end
			wear(head, Vector3.new(s * 0.52, s * 0.1, 0.2), up * CFrame.new(0, -s * 0.16, face), GLOW, NEON, {
				CastShadow = false,
			})
			for _, x in { -0.18, -0.06, 0.06, 0.18 } do
				wear(
					head,
					Vector3.new(s * 0.07, s * 0.07, 0.24),
					up * CFrame.new(x * s, -s * 0.1, face) * CFrame.Angles(0, 0, math.rad(45)),
					GLOW,
					NEON,
					{ CastShadow = false }
				)
			end
			-- the glow sits in front of the carved face, so it lights the street, not the shell itself
			pointLight(anchor(head, up * CFrame.new(0, 0, -s * 0.75)), Color3.fromRGB(255, 140, 40), 12, 1.4)
			embers(anchor(head, up * CFrame.new(0, -s * 0.16, face - 0.15)), b.k, 6, Color3.fromRGB(255, 190, 70))
			haze(anchor(head, up * CFrame.new(0, s * 0.5, 0)), b.k, 4, Color3.fromRGB(60, 56, 54), 0.9, 1.2, 0.55)
		end,
	},
	-- A stitched rag mask with mismatched eyes: one glowing red button, one stitched-shut X.
	Patchwork = {
		suit = Color3.fromRGB(70, 54, 42),
		skinTone = Color3.fromRGB(150, 120, 100),
		coat = Color3.fromRGB(52, 40, 32),
		mask = function(b: Parts)
			local head = b.head
			hideHead(head)
			local h = head.Size
			local sack = wear(
				head,
				h * Vector3.new(1.3, 1.35, 1.3),
				CFrame.new(0, h.Y * 0.08, 0),
				Color3.fromRGB(186, 164, 128),
				FABRIC
			)
			local fz = -sack.Size.Z / 2 - 0.02
			local thread = Color3.fromRGB(30, 22, 18)
			-- patches and seams
			wear(
				head,
				Vector3.new(h.X * 0.5, h.Y * 0.45, 0.06),
				CFrame.new(h.X * 0.3, h.Y * 0.32, fz),
				Color3.fromRGB(140, 120, 96),
				FABRIC
			)
			wear(
				head,
				Vector3.new(0.08, h.Y * 1.2, 0.08),
				CFrame.new(-h.X * 0.05, h.Y * 0.1, fz - 0.02),
				thread,
				FABRIC
			)
			-- left eye: glowing button
			wear(
				head,
				Vector3.new(0.12, h.X * 0.3, h.X * 0.3),
				CFrame.new(-h.X * 0.3, h.Y * 0.18, fz - 0.04) * CFrame.Angles(0, math.rad(90), 0),
				Color3.fromRGB(230, 30, 30),
				NEON,
				{ Shape = Enum.PartType.Cylinder, CastShadow = false }
			)
			-- right eye: stitched X
			for _, a in { 45, -45 } do
				wear(
					head,
					Vector3.new(h.X * 0.32, 0.09, 0.08),
					CFrame.new(h.X * 0.3, h.Y * 0.18, fz - 0.04) * CFrame.Angles(0, 0, math.rad(a)),
					thread,
					FABRIC
				)
			end
			-- stitched mouth
			wear(head, Vector3.new(h.X * 0.7, 0.08, 0.08), CFrame.new(0, -h.Y * 0.22, fz - 0.04), thread, FABRIC)
			for i = -3, 3 do
				wear(
					head,
					Vector3.new(0.07, h.Y * 0.16, 0.08),
					CFrame.new(i * h.X * 0.1, -h.Y * 0.22, fz - 0.05),
					thread,
					FABRIC
				)
			end
			pointLight(sack, Color3.fromRGB(255, 40, 40), 8, 1.5)
		end,
	},
	-- A burlap sack head cinched with rope, straw bursting out under it, amber eyes cut into the cloth, a stitched
	-- grin and a ragged straw hat. Bits of straw drift off him as he walks.
	Scarecrow = {
		suit = Color3.fromRGB(88, 76, 54),
		skinTone = Color3.fromRGB(150, 120, 100),
		coat = Color3.fromRGB(66, 54, 38),
		mask = function(b: Parts)
			local head = b.head
			hideHead(head)
			local h = head.Size
			local burlap = Color3.fromRGB(168, 140, 92)
			local sack = wear(head, h * Vector3.new(1.35, 1.4, 1.35), CFrame.new(0, h.Y * 0.1, 0), burlap, FABRIC)
			-- the gathered top of the sack, flopped to one side
			wear(
				head,
				h * Vector3.new(0.7, 0.45, 0.7),
				CFrame.new(h.X * 0.12, h.Y * 0.86, 0) * CFrame.Angles(0, 0, math.rad(-18)),
				shade(burlap, 0.9),
				FABRIC
			)
			local fz = -sack.Size.Z / 2 - 0.02
			-- rope round the neck, straw sticking out under it
			wear(
				head,
				Vector3.new(h.X * 1.42, h.Y * 0.12, h.Z * 1.42),
				CFrame.new(0, -h.Y * 0.52, 0),
				Color3.fromRGB(96, 74, 44),
				FABRIC
			)
			local straw = Color3.fromRGB(222, 190, 92)
			for i = 0, 11 do
				wear(
					head,
					Vector3.new(0.1 * b.k, h.Y * 0.5, 0.1 * b.k),
					CFrame.new(0, -h.Y * 0.66, 0)
						* CFrame.Angles(0, i / 12 * math.pi * 2, 0)
						* CFrame.new(0, 0, -h.Z * 0.68)
						* CFrame.Angles(math.rad(-40 - (i % 3) * 12), 0, 0),
					straw,
					Enum.Material.Grass,
					{ CastShadow = false }
				)
			end
			-- jagged cut eyes glowing amber
			local amber = Color3.fromRGB(255, 176, 50)
			for _, side in { -1, 1 } do
				wear(
					head,
					Vector3.new(h.X * 0.24, h.Y * 0.2, 0.12),
					CFrame.new(side * h.X * 0.29, h.Y * 0.2, fz) * CFrame.Angles(0, 0, math.rad(45 + side * 10)),
					amber,
					NEON,
					{ CastShadow = false }
				)
			end
			-- a stitched grin that curls up at the ends
			local thread = Color3.fromRGB(34, 24, 16)
			for i = -3, 3 do
				local y = -h.Y * 0.24 + i * i * h.Y * 0.014
				wear(
					head,
					Vector3.new(h.X * 0.12, 0.08, 0.08),
					CFrame.new(i * h.X * 0.11, y, fz - 0.03),
					thread,
					FABRIC
				)
				wear(
					head,
					Vector3.new(0.06, h.Y * 0.14, 0.08),
					CFrame.new(i * h.X * 0.11, y, fz - 0.04),
					thread,
					FABRIC
				)
			end
			-- a ragged straw hat: a tilted brim and a dented crown (cylinders stand up after a quarter turn)
			local hat = Color3.fromRGB(150, 118, 60)
			local tilt = CFrame.Angles(math.rad(-8), 0, math.rad(6))
			wear(
				head,
				Vector3.new(h.Y * 0.08, h.X * 2.5, h.X * 2.5),
				CFrame.new(0, h.Y * 0.74, 0) * tilt * CFrame.Angles(0, 0, math.rad(90)),
				hat,
				Enum.Material.Grass,
				{ Shape = Enum.PartType.Cylinder }
			)
			wear(
				head,
				Vector3.new(h.Y * 0.42, h.X * 1.25, h.X * 1.25),
				CFrame.new(0, h.Y * 0.94, 0) * tilt * CFrame.Angles(0, 0, math.rad(90)),
				shade(hat, 0.85),
				Enum.Material.Grass,
				{ Shape = Enum.PartType.Cylinder }
			)
			pointLight(anchor(head, CFrame.new(0, h.Y * 0.2, fz - h.Z * 0.4)), amber, 9, 1.2)
			-- loose straw falling off him
			local bits = anchor(head, CFrame.new(0, -h.Y * 0.6, 0))
			haze(bits, b.k, 3, straw, 0.25, -3, 0)
		end,
	},
	-- A cracked skull mask (cranium, sockets, nose hole, teeth) with red pinpoint eyes. Rust-red coveralls.
	Bone = {
		suit = Color3.fromRGB(104, 58, 38),
		skinTone = Color3.fromRGB(150, 120, 100),
		coat = Color3.fromRGB(58, 40, 30),
		mask = function(b: Parts)
			local head = b.head
			hideHead(head)
			local h = head.Size
			local bone = Color3.fromRGB(222, 210, 178)
			local dark = Color3.fromRGB(14, 10, 10)
			local d = h.X * 1.35
			local cran = wear(
				head,
				Vector3.new(d, d, d),
				CFrame.new(0, h.Y * 0.22, h.Z * 0.06),
				bone,
				Enum.Material.SmoothPlastic,
				{
					Shape = BALL,
				}
			)
			local front = cran.Size.Z / 2 - h.Z * 0.06 -- distance from the head centre to the cranium's face
			-- cheekbones and a narrower jaw below the cranium
			wear(
				head,
				h * Vector3.new(1.05, 0.5, 0.95),
				CFrame.new(0, -h.Y * 0.16, -h.Z * 0.12),
				bone,
				Enum.Material.SmoothPlastic
			)
			local jaw = wear(
				head,
				h * Vector3.new(0.78, 0.3, 0.82),
				CFrame.new(0, -h.Y * 0.46, -h.Z * 0.06),
				shade(bone, 0.94),
				Enum.Material.SmoothPlastic
			)
			-- deep eye sockets with red pinpoints
			for _, side in { -1, 1 } do
				local socket = CFrame.new(side * h.X * 0.25, h.Y * 0.12, -front + h.Z * 0.12)
				wear(head, Vector3.new(h.X * 0.4, h.X * 0.4, h.X * 0.4), socket, dark, Enum.Material.SmoothPlastic, {
					Shape = BALL,
					CastShadow = false,
				})
				wear(
					head,
					Vector3.new(h.X * 0.1, h.X * 0.1, h.X * 0.1),
					socket * CFrame.new(0, 0, -h.X * 0.16),
					Color3.fromRGB(255, 40, 30),
					NEON,
					{ Shape = BALL, CastShadow = false }
				)
			end
			-- nose hole: a dark diamond
			wear(
				head,
				Vector3.new(h.X * 0.15, h.X * 0.15, 0.12),
				CFrame.new(0, -h.Y * 0.1, -h.Z * 0.6) * CFrame.Angles(0, 0, math.rad(45)),
				dark,
				Enum.Material.SmoothPlastic,
				{ CastShadow = false }
			)
			-- teeth: a dark gap with a row of bone teeth across it
			local mouthZ = -jaw.Size.Z / 2 - h.Z * 0.06 - 0.03
			wear(
				head,
				Vector3.new(h.X * 0.66, h.Y * 0.16, 0.06),
				CFrame.new(0, -h.Y * 0.36, mouthZ),
				dark,
				Enum.Material.SmoothPlastic,
				{
					CastShadow = false,
				}
			)
			for i = -3, 3 do
				wear(
					head,
					Vector3.new(h.X * 0.07, h.Y * 0.14, 0.08),
					CFrame.new(i * h.X * 0.09, -h.Y * 0.36, mouthZ - 0.02),
					bone,
					Enum.Material.SmoothPlastic,
					{ CastShadow = false }
				)
			end
			-- cracks across the cranium
			for _, c in { { 0.22, 0.62, 25 }, { -0.3, 0.5, -35 }, { 0.05, 0.85, 70 } } do
				wear(
					head,
					Vector3.new(0.07, h.Y * 0.42, 0.07),
					CFrame.new(c[1] * h.X, c[2] * h.Y, -front * 0.82) * CFrame.Angles(math.rad(-30), 0, math.rad(c[3])),
					dark,
					Enum.Material.SmoothPlastic,
					{ CastShadow = false }
				)
			end
			pointLight(anchor(head, CFrame.new(0, h.Y * 0.1, -front - h.Z * 0.5)), Color3.fromRGB(255, 50, 40), 9, 1.3)
		end,
	},
	-- The VIP mask: a charred jack-o'-lantern on fire. Glowing cracks, a white-hot snarl, flames, embers and smoke.
	Inferno = {
		suit = Color3.fromRGB(34, 28, 26),
		skinTone = Color3.fromRGB(90, 60, 50),
		coat = Color3.fromRGB(40, 22, 16),
		mask = function(b: Parts)
			local head = b.head
			hideHead(head)
			local s, up =
				pumpkinShell(head, Color3.fromRGB(150, 44, 14), Color3.fromRGB(110, 30, 10), Enum.Material.CrackedLava)
			local face = -s * 0.47
			local hot = Color3.fromRGB(255, 236, 160)
			-- slanted, angry eyes
			for _, side in { -1, 1 } do
				wear(
					head,
					Vector3.new(s * 0.26, s * 0.1, 0.2),
					up * CFrame.new(side * s * 0.19, s * 0.12, face) * CFrame.Angles(0, 0, math.rad(-side * 22)),
					hot,
					NEON,
					{ CastShadow = false }
				)
			end
			-- a jagged snarl: a wide slit with fangs biting into it from above and below
			wear(head, Vector3.new(s * 0.6, s * 0.09, 0.2), up * CFrame.new(0, -s * 0.17, face), hot, NEON, {
				CastShadow = false,
			})
			for i, x in { -0.24, -0.12, 0, 0.12, 0.24 } do
				local y = if i % 2 == 0 then -s * 0.12 else -s * 0.22
				wear(
					head,
					Vector3.new(s * 0.08, s * 0.08, 0.24),
					up * CFrame.new(x * s, y, face) * CFrame.Angles(0, 0, math.rad(45)),
					hot,
					NEON,
					{ CastShadow = false }
				)
			end
			-- effects sit ON the shell (its top is s/2 above `up`): emitted inside it, the flames were hidden
			local crown = anchor(head, up * CFrame.new(0, s * 0.5, 0))
			fire(crown, s * 1.6, 16)
			embers(crown, b.k, 16, Color3.fromRGB(255, 210, 90))
			haze(crown, b.k, 5, Color3.fromRGB(44, 34, 32), 1.3, 2.4, 0.5)
			-- the whole top of the shell is ablaze: flame tongues rise from an invisible plate just under its surface
			local plate = wear(
				head,
				Vector3.new(s * 0.5, 0.2, s * 0.5),
				up * CFrame.new(0, s * 0.44, 0),
				Color3.new(),
				Enum.Material.SmoothPlastic,
				{ Transparency = 1, CastShadow = false }
			)
			flames(plate, b.k, 60)
			embers(anchor(head, up * CFrame.new(0, -s * 0.17, face - 0.15)), b.k, 8, Color3.fromRGB(255, 170, 60))
			-- a burning glow that gutters (Fear.luau flickers every "Flicker"-tagged light)
			local glow = pointLight(anchor(head, up * CFrame.new(0, 0, -s * 0.8)), Color3.fromRGB(255, 90, 30), 16, 2)
			glow:AddTag("Flicker")
		end,
	},
	-- The Monster Pack mask: a deep hood around a void, two pale eyes floating in it, shadow pouring off him.
	Wraith = {
		suit = Color3.fromRGB(20, 18, 26),
		skinTone = Color3.fromRGB(20, 18, 26),
		coat = Color3.fromRGB(14, 12, 18),
		mask = function(b: Parts)
			local head = b.head
			hideHead(head)
			local h = head.Size
			local cloth = Color3.fromRGB(24, 22, 30)
			-- the void where a face should be
			wear(
				head,
				h * Vector3.new(1.0, 1.2, 0.9),
				CFrame.new(0, h.Y * 0.05, 0),
				Color3.fromRGB(2, 2, 4),
				Enum.Material.SmoothPlastic,
				{
					CastShadow = false,
				}
			)
			-- the hood: back, sides that reach past the face, a top, a peak falling back and a low brow
			wear(head, h * Vector3.new(1.55, 1.6, 0.5), CFrame.new(0, h.Y * 0.15, h.Z * 0.56), cloth, FABRIC)
			for _, side in { -1, 1 } do
				wear(
					head,
					h * Vector3.new(0.3, 1.55, 1.55),
					CFrame.new(side * h.X * 0.66, h.Y * 0.12, -h.Z * 0.06) * CFrame.Angles(0, math.rad(side * 6), 0),
					cloth,
					FABRIC
				)
			end
			wear(head, h * Vector3.new(1.62, 0.3, 1.6), CFrame.new(0, h.Y * 0.9, -h.Z * 0.02), cloth, FABRIC)
			wear(
				head,
				h * Vector3.new(0.9, 0.9, 0.7),
				CFrame.new(0, h.Y * 0.98, h.Z * 0.62) * CFrame.Angles(math.rad(40), 0, 0),
				cloth,
				FABRIC
			)
			wear(
				head,
				h * Vector3.new(1.5, 0.26, 0.42),
				CFrame.new(0, h.Y * 0.64, -h.Z * 0.66) * CFrame.Angles(math.rad(-15), 0, 0),
				cloth,
				FABRIC
			)
			-- a mantle over the shoulders
			local c = b.chest.Size
			local mantle = wear(b.chest, c * Vector3.new(1.3, 0.5, 1.35), CFrame.new(0, c.Y * 0.32, 0), cloth, FABRIC)
			-- eyes: two pale slits
			local eye = Color3.fromRGB(150, 235, 255)
			for _, side in { -1, 1 } do
				wear(
					head,
					Vector3.new(h.X * 0.2, h.Y * 0.07, 0.1),
					CFrame.new(side * h.X * 0.22, h.Y * 0.15, -h.Z * 0.47) * CFrame.Angles(0, 0, math.rad(side * 12)),
					eye,
					NEON,
					{ CastShadow = false }
				)
			end
			pointLight(anchor(head, CFrame.new(0, h.Y * 0.15, -h.Z * 1.1)), eye, 8, 1.4)
			-- shadow pouring off the hood and the shoulders: a dusky violet, a shade lighter than the night, or it
			-- vanishes against the sky (Studio screenshots 2026-10-13)
			haze(mantle, b.k, 14, Color3.fromRGB(46, 30, 66), 1.7, 0.4, 0.2)
		end,
	},
}

function KillerRig.skinNames(): { string }
	local names = {}
	for name in SKINS do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

function KillerRig.hasSkin(name: string): boolean
	return SKINS[name] ~= nil
end

-- The body: about `scale` times a hero in every direction (the head a little smaller, so he reads as hulking),
-- plain coveralls colours, no accessories, clothing or face (the costume adds those).
function KillerRig.description(skinName: string, scale: number): HumanoidDescription
	local skin = SKINS[skinName] or SKINS.Pumpkin
	local desc = Instance.new("HumanoidDescription")
	desc.HeightScale = scale
	desc.WidthScale = scale
	desc.DepthScale = scale
	desc.HeadScale = scale * 0.9
	desc.BodyTypeScale = 0
	desc.ProportionScale = 0
	desc.HeadColor = skin.skinTone
	desc.TorsoColor = skin.suit
	desc.LeftArmColor = skin.suit
	desc.RightArmColor = skin.suit
	desc.LeftLegColor = skin.suit
	desc.RightLegColor = skin.suit
	return desc
end

local function buildR15(scale: number, skinName: string): Model?
	local desc = KillerRig.description(skinName, scale)
	local ok, result = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	if ok and result then
		return result
	end
	warn(`[KillerRig] R15 rig failed ({result}); using the built-in R6 rig`)
	return nil
end

-- Asset-free fallback: a classic R6 body built from Parts and the standard R6 joints.
local function buildR6(skin: Skin): Model
	local m = Instance.new("Model")
	local function part(name: string, size: Vector3, color: Color3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = m
		return p
	end
	local root = part("HumanoidRootPart", Vector3.new(2, 2, 1), skin.suit)
	root.Transparency = 1
	local torso = part("Torso", Vector3.new(2, 2, 1), skin.suit)
	local head = part("Head", Vector3.new(2, 1, 1), skin.skinTone)
	local la = part("Left Arm", Vector3.new(1, 2, 1), skin.suit)
	local ra = part("Right Arm", Vector3.new(1, 2, 1), skin.suit)
	local ll = part("Left Leg", Vector3.new(1, 2, 1), skin.suit)
	local rl = part("Right Leg", Vector3.new(1, 2, 1), skin.suit)
	local function joint(name: string, p0: BasePart, p1: BasePart, c0: CFrame, c1: CFrame)
		local j = Instance.new("Motor6D")
		j.Name = name
		j.Part0 = p0
		j.Part1 = p1
		j.C0 = c0
		j.C1 = c1
		j.Parent = p0
	end
	local R = CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0)
	joint("RootJoint", root, torso, R, R)
	joint("Neck", torso, head, CFrame.new(0, 1, 0) * R, CFrame.new(0, -0.5, 0) * R)
	local RS = CFrame.new(0, 0, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0)
	local LS = CFrame.new(0, 0, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0)
	joint("Right Shoulder", torso, ra, CFrame.new(1, 0.5, 0) * RS, CFrame.new(-0.5, 0.5, 0) * RS)
	joint("Left Shoulder", torso, la, CFrame.new(-1, 0.5, 0) * LS, CFrame.new(0.5, 0.5, 0) * LS)
	joint("Right Hip", torso, rl, CFrame.new(1, -1, 0) * RS, CFrame.new(0.5, 1, 0) * RS)
	joint("Left Hip", torso, ll, CFrame.new(-1, -1, 0) * LS, CFrame.new(-0.5, 1, 0) * LS)
	-- lay the parts out roughly where the joints will put them
	torso.CFrame = root.CFrame
	head.CFrame = root.CFrame * CFrame.new(0, 1.5, 0)
	ra.CFrame = root.CFrame * CFrame.new(1.5, 0, 0)
	la.CFrame = root.CFrame * CFrame.new(-1.5, 0, 0)
	rl.CFrame = root.CFrame * CFrame.new(0.5, -2, 0)
	ll.CFrame = root.CFrame * CFrame.new(-0.5, -2, 0)
	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R6
	hum.Parent = m
	m.PrimaryPart = root
	return m
end

local function find(m: Model, ...: string): BasePart
	for _, name in { ... } do
		local p = m:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			return p
		end
	end
	error(`[KillerRig] rig is missing {table.concat({ ... }, "/")}`)
end

-- Tattered coat strips hanging from the belt: four across the back, two down each side.
local STRIPS = {
	{ x = -0.4, z = 0.52, len = 1.5 },
	{ x = -0.13, z = 0.54, len = 1.85 },
	{ x = 0.13, z = 0.54, len = 1.6 },
	{ x = 0.4, z = 0.52, len = 1.9 },
	{ x = -0.53, z = 0.15, len = 1.45, side = true },
	{ x = 0.53, z = 0.15, len = 1.7, side = true },
	{ x = -0.53, z = -0.3, len = 1.3, side = true },
	{ x = 0.53, z = -0.3, len = 1.4, side = true },
}

local function costume(m: Model, b: Parts, skin: Skin)
	local k = b.k
	local boot = Color3.fromRGB(34, 26, 22)
	for _, foot in b.feet do
		wear(
			foot,
			foot.Size * Vector3.new(1.15, 1, 1.25) + Vector3.new(0, 0.2 * k, 0),
			CFrame.new(0, 0.05 * k, -0.08 * k),
			boot,
			Enum.Material.Leather
		)
	end
	for _, hand in { b.rightGrip, b.leftGrip } do
		wear(
			hand,
			Vector3.new(hand.Size.X * 1.12, 0.5 * k, hand.Size.Z * 1.12),
			b.gripOffset,
			Color3.fromRGB(56, 50, 44),
			Enum.Material.Leather
		)
	end
	local w = b.waist.Size
	wear(
		b.waist,
		Vector3.new(w.X * 1.04, 0.35 * k, w.Z * 1.06),
		CFrame.new(0, w.Y * 0.32, 0),
		Color3.fromRGB(26, 22, 20),
		Enum.Material.Leather
	)
	-- the tattered coat: ragged strips of cloth from the belt down past the knees, kicked slightly outwards
	for _, s in STRIPS do
		local len = s.len * k
		local top = CFrame.new(s.x * w.X, w.Y * 0.3, s.z * w.Z)
		if s.side then
			wear(
				b.waist,
				Vector3.new(0.08 * k, len, w.Z * 0.42),
				top * CFrame.Angles(0, 0, math.rad(if s.x < 0 then -7 else 7)) * CFrame.new(0, -len / 2, 0),
				skin.coat,
				FABRIC,
				{ CastShadow = false }
			)
		else
			wear(
				b.waist,
				Vector3.new(w.X * 0.26, len, 0.08 * k),
				top * CFrame.Angles(math.rad(-9), 0, 0) * CFrame.new(0, -len / 2, 0),
				skin.coat,
				FABRIC,
				{ CastShadow = false }
			)
		end
	end
	-- name patch on the left chest
	local c = b.chest.Size
	local patch = wear(
		b.chest,
		Vector3.new(c.X * 0.3, c.Y * 0.16, 0.08),
		CFrame.new(-c.X * 0.24, c.Y * 0.22, -c.Z / 2 - 0.04),
		Color3.fromRGB(220, 214, 196),
		FABRIC
	)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.Parent = patch
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
	label.TextColor3 = Color3.fromRGB(170, 20, 20)
	label.Text = "MIKE"
	label.TextScaled = true
	label.Parent = gui
	-- a harvest sickle: a wooden handle in the fist, an iron collar, and a blade that curves out in front, over the
	-- top and back towards the hand (short straight segments along the arc, tapering to the point)
	local grip = b.rightGrip
	local tool = b.gripOffset * CFrame.new(0, -0.05 * k, -0.2 * k)
	wear(
		grip,
		Vector3.new(0.3 * k, 0.3 * k, 1.1 * k),
		tool * CFrame.new(0, 0, -0.15 * k),
		Color3.fromRGB(70, 44, 28),
		Enum.Material.Wood
	)
	wear(
		grip,
		Vector3.new(0.36 * k, 0.36 * k, 0.22 * k),
		tool * CFrame.new(0, 0, -0.78 * k),
		Color3.fromRGB(60, 56, 52),
		Enum.Material.Metal
	)
	local radius = 0.85 * k
	local centre = Vector3.new(0, radius, -0.85 * k)
	local function arcPoint(deg: number): Vector3
		local a = math.rad(deg)
		return centre + Vector3.new(0, radius * math.sin(a), -radius * math.cos(a))
	end
	local segments, from, to = 8, -90, 140 -- degrees round the curve: from the collar to the point
	for i = 1, segments do
		local p0 = arcPoint(from + (to - from) * (i - 1) / segments)
		local p1 = arcPoint(from + (to - from) * i / segments)
		local mid = (p0 + p1) / 2
		-- flat sideways, its width running in towards the curve's centre (the sharp inner edge)
		wear(
			grip,
			Vector3.new(0.08 * k, (0.3 - 0.2 * (i - 1) / (segments - 1)) * k, (p1 - p0).Magnitude + 0.04 * k),
			tool * CFrame.lookAt(mid, p1, (centre - mid).Unit),
			Color3.fromRGB(150, 150, 156),
			Enum.Material.Metal,
			{ Reflectance = 0.15 }
		)
	end
	m:SetAttribute("Costumed", true)
end

-- Turn any character into Big Mike: the mask, the costume, and an unkillable, unshovable humanoid.
-- Works on the AI rig and on a player's own character (R15 or R6). The body is scaled already (description).
function KillerRig.dress(m: Model, skinName: string): Rig
	local skin = SKINS[skinName] or SKINS.Pumpkin
	local humanoid = m:FindFirstChildOfClass("Humanoid") :: Humanoid
	assert(humanoid, "[KillerRig] character has no Humanoid")
	local rigType = if humanoid.RigType == Enum.HumanoidRigType.R15 then "R15" else "R6"
	local root = find(m, "HumanoidRootPart")
	local b: Parts
	if rigType == "R15" then
		local chest = find(m, "UpperTorso")
		local hand = find(m, "RightHand")
		b = {
			head = find(m, "Head"),
			chest = chest,
			waist = find(m, "LowerTorso"),
			rightGrip = hand,
			leftGrip = find(m, "LeftHand"),
			gripOffset = CFrame.new(0, -hand.Size.Y * 0.3, 0),
			feet = { find(m, "LeftFoot"), find(m, "RightFoot") },
			k = chest.Size.X / 1.95,
		}
	else
		local torso = find(m, "Torso")
		local arm = find(m, "Right Arm")
		b = {
			head = find(m, "Head"),
			chest = torso,
			waist = torso,
			rightGrip = arm,
			leftGrip = find(m, "Left Arm"),
			gripOffset = CFrame.new(0, -arm.Size.Y * 0.45, 0),
			feet = { find(m, "Left Leg"), find(m, "Right Leg") },
			k = torso.Size.X / 2,
		}
	end
	for _, d in m:GetChildren() do
		if d:IsA("Accessory") or d:IsA("Clothing") or d:IsA("ShirtGraphic") then
			d:Destroy()
		end
	end
	skin.mask(b)
	costume(m, b, skin)

	humanoid.MaxHealth = math.huge
	humanoid.Health = math.huge
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	for _, state in
		{
			Enum.HumanoidStateType.FallingDown,
			Enum.HumanoidStateType.Ragdoll,
			Enum.HumanoidStateType.Seated,
			Enum.HumanoidStateType.Climbing,
		}
	do
		humanoid:SetStateEnabled(state, false)
	end
	-- heavy, so heroes can't shove him around; and he wades through knee-high scenery instead of climbing onto it
	-- and wedging (Build.LOW_GROUP: fences, tombstones, hay bales, mailboxes, bins)
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			p.CollisionGroup = Build.GIANT_GROUP
			if not p.Massless then
				p.CustomPhysicalProperties = PhysicalProperties.new(3, 0.6, 0)
			end
		end
	end

	m:SetAttribute("Skin", skinName)
	m:AddTag("BigMike")
	return {
		model = m,
		humanoid = humanoid,
		root = root,
		head = b.head,
		rigType = rigType,
	}
end

-- Build an AI Big Mike (R15 from a HumanoidDescription; an asset-free R6 rig, scaled, if that fails) in `parent`.
-- The body is parented BEFORE it is dressed: an R15 Humanoid applies its description scale the first time the rig
-- enters the DataModel, and that pass would scale costume parts built at full size a second time (2.1x too big).
-- The caller places him (Nav.teleport) right away, before the next physics step.
function KillerRig.build(skinName: string, scale: number, parent: Instance): Rig
	local skin = SKINS[skinName] or SKINS.Pumpkin
	local m = buildR15(scale, skinName)
	if not m then
		local r6 = buildR6(skin)
		if scale ~= 1 then
			r6:ScaleTo(scale)
		end
		m = r6
	end
	local model = m :: Model
	model.Name = "BigMike"
	for _, d in model:GetDescendants() do
		if d:IsA("LocalScript") or d:IsA("Script") then
			d:Destroy()
		end
	end
	model:PivotTo(CFrame.new(0, 400, 0)) -- out of everyone's way until the caller places him
	model.Parent = parent
	local rig = KillerRig.dress(model, skinName)
	rig.humanoid.UseJumpPower = true
	rig.humanoid.JumpPower = 0 -- like the player Big Mike he never jumps (he wades through knee-high fences)
	model.PrimaryPart = rig.root
	return rig
end

-- A sideways reap with the sickle (never an overhead stab: see the IP note at the top). Every client draws it
-- (client/KillerSwing): characters are animated on each client, and the avatar's AnimationConstraint joints ignore a
-- pose set here, so the server only marks the swing on the model. Yields for `duration` (the wind-up).
function KillerRig.swing(rig: Rig, duration: number)
	rig.model:SetAttribute("SwingFor", duration)
	rig.model:SetAttribute("SwingAt", Workspace:GetServerTimeNow())
	task.wait(duration)
end

return KillerRig
