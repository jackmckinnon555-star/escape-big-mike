--!strict
-- TownMapGuide: "where to save" in the world, for heroes. While you lead townsfolk: a tall translucent green
-- beacon over the ambulance and an on-screen arrow "SAFE ZONE  <n> studs" (at the screen edge when the zone is
-- off screen, pointing down at it when it's in view). Once the police are here, the same for the EXIT.
-- Everything is client-only: the beacons are parented to the camera, so they never replicate.
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Draw = require(script.Parent.TownMapDraw)
local Logic = require(script.Parent.TownMapLogic)
local TownMapGeo = require(script.Parent.TownMapGeo)
local Ui = require(script.Parent.Ui)

local Guide = {}

local BEACON_HEIGHT = 170
local PAD = 6 -- px kept between an arrow and the HUD it steps around

type Target = {
	text: string,
	color: Color3,
	zone: TownMapGeo.Zone?,
	beacon: Model?,
	tweens: { Tween },
	arrow: Frame,
	chevron: Frame,
	label: TextLabel,
	shown: number, -- the distance on the label (whole studs), so the text is only rewritten when it changes
}

local targets: { [string]: Target } = {}
local order: { string } = {}
local gui: ScreenGui
local origin: Frame -- this gui's (0, 0), to measure other ScreenGuis' elements in its pixels

local function beaconPart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, t: number): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Cylinder
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = t
	p.Parent = parent
	return p
end

-- A tall column of green light standing in the zone, with a glowing disc on the ground.
local function makeBeacon(zone: TownMapGeo.Zone, color: Color3): (Model, { Tween })
	local m = Instance.new("Model")
	m.Name = "TownMapBeacon"
	local ground = zone.cy - zone.sy / 2 + 1
	local up = CFrame.Angles(0, 0, math.rad(90)) -- cylinders run along X: stand them up
	local column = CFrame.new(zone.cx, ground + BEACON_HEIGHT / 2, zone.cz) * up
	local glow = beaconPart(m, "Glow", Vector3.new(BEACON_HEIGHT, 10, 10), column, color, 0.72)
	local core = beaconPart(m, "Core", Vector3.new(BEACON_HEIGHT, 2.6, 2.6), column, color, 0.4)
	local d = math.max(6, math.min(zone.sx, zone.sz) - 2)
	beaconPart(m, "Disc", Vector3.new(0.3, d, d), CFrame.new(zone.cx, ground + 0.15, zone.cz) * up, color, 0.6)
	m.Parent = Workspace.CurrentCamera
	local info = TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
	local tweens = {
		TweenService:Create(glow, info, { Transparency = 0.9 }),
		TweenService:Create(core, info, { Transparency = 0.65 }),
	}
	for _, t in tweens do
		t:Play()
	end
	return m, tweens
end

local function makeArrow(color: Color3): (Frame, Frame, TextLabel)
	local arrow = Instance.new("Frame")
	arrow.Name = "GuideArrow"
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Size = UDim2.new()
	arrow.BackgroundTransparency = 1
	arrow.Visible = false
	arrow.Parent = gui
	local chevron = Instance.new("Frame")
	chevron.Name = "Pointer"
	chevron.AnchorPoint = Vector2.new(0.5, 0.5)
	chevron.Size = UDim2.fromOffset(40, 40)
	chevron.BackgroundTransparency = 1
	chevron.Parent = arrow
	Draw.chevron(chevron, color, 0.28)
	local label = Draw.tag(arrow, "", Draw.Colors.canvas, 18, color)
	label.Name = "Distance"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
	Ui.stroke(Color3.new(0, 0, 0), 1.5, 0.3).Parent = label
	return arrow, chevron, label
end

function Guide.init(screenGui: ScreenGui)
	gui = screenGui
	origin = Instance.new("Frame")
	origin.Name = "Origin"
	origin.Size = UDim2.new()
	origin.BackgroundTransparency = 1
	origin.Parent = gui
	for _, spec in { { "rescue", "SAFE ZONE" }, { "exit", "EXIT" } } do
		local color = Draw.Colors.safe
		local arrow, chevron, label = makeArrow(color)
		targets[spec[1]] = {
			text = spec[2],
			color = color,
			zone = nil,
			beacon = nil,
			tweens = {},
			arrow = arrow,
			chevron = chevron,
			label = label,
			shown = -1,
		}
		table.insert(order, spec[1])
	end
end

-- Turn a guide on (zone) or off (nil). Idempotent; a new zone table (the map was rebuilt) moves the beacon.
function Guide.set(name: string, zone: TownMapGeo.Zone?)
	local t = targets[name]
	if not t or t.zone == zone then
		return
	end
	for _, tw in t.tweens do
		tw:Cancel()
	end
	table.clear(t.tweens)
	if t.beacon then
		t.beacon:Destroy()
		t.beacon = nil
	end
	t.zone = zone
	if zone then
		local m, tweens = makeBeacon(zone, t.color)
		t.beacon = m
		t.tweens = tweens
	else
		t.arrow.Visible = false
	end
end

function Guide.active(): boolean
	for _, t in targets do
		if t.zone then
			return true
		end
	end
	return false
end

-- A GUI element's box in this gui's pixels, grown by PAD. AbsolutePosition is one space shared by every ScreenGui,
-- but this gui ignores the topbar inset and the safe area while the HUD keeps inside them: measure from `origin`.
local function boxOf(g: GuiObject): Logic.Rect
	local o, p, s = origin.AbsolutePosition, g.AbsolutePosition, g.AbsoluteSize
	local x0, y0 = p.X - o.X, p.Y - o.Y
	return { x0 = x0 - PAD, y0 = y0 - PAD, x1 = x0 + s.X + PAD, y1 = y0 + s.Y + PAD }
end

-- Per frame, after the camera moved: place the arrows. root = the local hero's HumanoidRootPart. `column` is the
-- left-edge button column (the MAP button; the SHOP button sits right above it), kept clear down the whole left
-- edge. An arrow that would sit on one of the `avoid` elements (minimap, banner, hero panel) steps inward off it.
function Guide.step(root: BasePart?, column: GuiObject?, avoid: { GuiObject })
	local cam = Workspace.CurrentCamera
	local size = gui.AbsoluteSize
	local w, h = size.X, size.Y
	if not root or not cam or w < 10 or not Guide.active() then
		for _, t in targets do
			if t.arrow.Visible then
				t.arrow.Visible = false
			end
		end
		return
	end
	local scale = math.clamp(math.min(w, h) / 720, 0.7, 1.2)
	local px = math.floor(40 * scale)
	local r = px / 2
	local left = math.min(70, w * 0.1)
	if column and column.Visible then
		left = math.clamp(boxOf(column).x1 + r, left, w * 0.4)
	end
	local inset = {
		left = left,
		right = math.min(70, w * 0.1),
		top = math.min(140, h * 0.24),
		bottom = math.min(150, h * 0.28),
	}
	local boxes: { Logic.Rect } = {}
	for _, g in avoid do
		if g.Visible then
			table.insert(boxes, boxOf(g))
		end
	end
	local placed: { Vector2 } = {}
	for _, name in order do
		local t = targets[name]
		local zone = t.zone
		if not zone then
			t.arrow.Visible = false
			continue
		end
		local p = root.Position
		local dx, dz = zone.cx - p.X, zone.cz - p.Z
		if math.abs(dx) <= zone.sx / 2 and math.abs(dz) <= zone.sz / 2 then
			t.arrow.Visible = false -- you're in it
			continue
		end
		local aim = Vector3.new(zone.cx, zone.cy - zone.sy / 2 + 8, zone.cz)
		local v = cam:WorldToViewportPoint(aim)
		local x, y, rot = Logic.edge(v.X, v.Y, v.Z > 0, w, h, inset)
		for _, b in boxes do
			x, y = Logic.pushOut(x, y, r, b, w, h)
		end
		-- two guides pointing the same way would overlap: move the second one along (towards the middle, so away
		-- from the panel or banner it may just have stepped off)
		for _, q in placed do
			if math.abs(q.X - x) < 160 * scale and math.abs(q.Y - y) < 70 * scale then
				y += if y > h / 2 then -80 * scale else 80 * scale
			end
		end
		table.insert(placed, Vector2.new(x, y))
		t.arrow.Position = UDim2.fromOffset(x, y)
		t.chevron.Size = UDim2.fromOffset(px, px)
		t.chevron.Rotation = rot
		-- the label sits behind the arrow head, i.e. towards the middle of the screen for an edge arrow
		local rad = math.rad(rot)
		local dist = px * 0.9 + math.abs(math.sin(rad)) * 70 * scale
		t.label.Position = UDim2.fromOffset(-math.sin(rad) * dist, math.cos(rad) * dist)
		t.label.TextSize = math.floor(18 * scale)
		local studs = math.floor(math.sqrt(dx * dx + dz * dz) + 0.5)
		if studs ~= t.shown then
			t.shown = studs
			t.label.Text = Logic.distanceText(t.text, studs)
		end
		t.arrow.Visible = true
	end
end

return Guide
