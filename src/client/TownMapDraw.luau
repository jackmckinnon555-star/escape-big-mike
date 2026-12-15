--!strict
-- TownMapDraw: the town map's drawing kit, UI Instances only (no images).
--   Canvas  - a frame the size of the town's bounds. Everything on it is placed in scale (u, v), so the same
--             drawing works at any size: the full map fits it to the screen, the minimap blows it up and slides
--             it under a clipping window. Marker glyphs and text are sized in px from the canvas's `unit`.
--   town    - the static shapes from TownMapGeo, plus the SAFE ZONE (green, pulsing) and EXIT zones.
--   sync    - the live markers (you, heroes, townsfolk, specials, phones, alerts), updated in place by key.
-- The glyphs (chevron, star, phone ...) are also used by the map key and the in-world guide arrows.
local TweenService = game:GetService("TweenService")

local Logic = require(script.Parent.TownMapLogic)
local TownMapGeo = require(script.Parent.TownMapGeo)
local Ui = require(script.Parent.Ui)

local Draw = {}
local C = Ui.Colors

Draw.Colors = {
	canvas = Color3.fromRGB(12, 10, 14),
	safe = C.good,
	exitLocked = C.bad,
	exitOpen = C.good,
	me = C.pumpkin,
	killer = C.bad,
	hero = Color3.fromRGB(80, 150, 255),
	folk = C.text,
	following = C.fuse,
	fleeing = C.pumpkin,
	special = Color3.fromRGB(255, 196, 40),
	phone = Color3.fromRGB(200, 40, 40),
	ping = C.bad,
	outline = Color3.fromRGB(8, 6, 10),
}
local K = Draw.Colors

type Style = { color: Color3, z: number, t: number?, round: boolean?, stroke: Color3?, min: number? }

-- Static shapes by TownMapGeo kind. z orders them; min = extra px so hairlines (fences) still show.
local STYLE: { [string]: Style } = {
	ground = { color = Color3.fromRGB(26, 34, 26), z = 1 },
	area = { color = Color3.fromRGB(40, 40, 46), z = 2, t = 0.15 },
	row = { color = Color3.fromRGB(50, 32, 18), z = 3 }, -- furrows, darker than the field's tint
	road = { color = Color3.fromRGB(64, 62, 70), z = 4 },
	walk = { color = Color3.fromRGB(98, 94, 88), z = 4 },
	hedge = { color = Color3.fromRGB(40, 82, 44), z = 5 },
	lamp = { color = Color3.fromRGB(255, 196, 110), z = 5, t = 0.72, round = true },
	car = { color = Color3.fromRGB(78, 78, 86), z = 6, stroke = K.outline },
	house = { color = Color3.fromRGB(132, 112, 92), z = 6, stroke = K.outline },
	mikeHouse = { color = Color3.fromRGB(78, 30, 28), z = 6, stroke = Color3.fromRGB(150, 32, 30) },
	shop = { color = Color3.fromRGB(150, 122, 66), z = 6, stroke = K.outline }, -- the Harvest Road shops
	shed = { color = Color3.fromRGB(104, 90, 74), z = 6, stroke = K.outline },
	fence = { color = Color3.fromRGB(14, 14, 18), z = 6, min = 1 },
	stone = { color = Color3.fromRGB(150, 150, 160), z = 6, min = 1 },
	tree = { color = Color3.fromRGB(28, 64, 32), z = 7, t = 0.05, round = true, stroke = Color3.fromRGB(14, 30, 16) },
	ambulance = { color = Color3.fromRGB(236, 236, 240), z = 8, stroke = Color3.fromRGB(200, 30, 30) },
	pillar = { color = Color3.fromRGB(124, 120, 114), z = 8 },
	gate = { color = K.exitLocked, z = 9, min = 2 },
}

local AREA_TINT: { [string]: Color3 } = {
	Cemetery = Color3.fromRGB(56, 54, 70),
	PumpkinField = Color3.fromRGB(78, 52, 26),
	Park = Color3.fromRGB(34, 64, 36),
	Woods = Color3.fromRGB(16, 44, 20),
	Garden = Color3.fromRGB(52, 70, 34),
}

-- Marker glyph size (in units) and draw order by kind.
local GLYPH: { [string]: { size: number, z: number } } = {
	phone = { size = 1.3, z = 4 },
	folk = { size = 1.05, z = 5 },
	hero = { size = 1.35, z = 6 },
	special = { size = 2.1, z = 7 },
	ping = { size = 1.8, z = 8 },
	me = { size = 2.5, z = 9 },
}

export type Mark = {
	key: string,
	kind: string, -- me | hero | folk | special | phone | ping
	x: number,
	z: number,
	color: Color3?,
	ring: Color3?, -- specials: outline colour by state
	label: string?, -- shown on canvases with names
	labelColor: Color3?,
	rot: number?, -- me: facing
}

type Marker = { root: Frame, glyph: Frame, style: string }

export type Canvas = {
	frame: Frame,
	geo: Frame,
	zones: Frame,
	marks: Frame,
	unit: number,
	names: boolean, -- labels next to markers, long zone labels
	centerSelf: boolean, -- the minimap draws "me" itself, fixed at its centre
	bounds: Logic.Bounds?,
	geoRef: TownMapGeo.Geo?,
	markers: { [string]: Marker },
	tweens: { Tween },
	safeLabel: TextLabel?,
	exitFill: Frame?,
	exitStroke: UIStroke?,
	exitLabel: TextLabel?,
	exitPulse: Frame?,
	gateBar: Frame?,
	exitOpen: boolean?,
	killerView: boolean?,
}

local function new(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className)
	for k, v in props do
		(inst :: any)[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function corner(parent: Instance, scale: number?, px: number?)
	new("UICorner", { CornerRadius = UDim.new(scale or 0, px or 0) }, parent)
end

local function stroke(parent: Instance, color: Color3, thickness: number, transparency: number?): UIStroke
	return new("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

-- A text tag (auto-sized, on a dark pill).
function Draw.tag(parent: Instance, text: string, color: Color3, size: number, bg: Color3?): TextLabel
	local l = new("TextLabel", {
		Name = "Tag",
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.new(),
		BackgroundColor3 = bg or C.bg,
		BackgroundTransparency = if bg then 0.05 else 0.3,
		BorderSizePixel = 0,
		FontFace = Ui.Body,
		TextSize = size,
		TextColor3 = color,
		TextStrokeTransparency = if bg then 1 else 0.6,
		Text = text,
	}, parent)
	corner(l, 0, 4)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 4),
		PaddingRight = UDim.new(0, 4),
		PaddingTop = UDim.new(0, 1),
		PaddingBottom = UDim.new(0, 1),
	}, l)
	return l
end

-- Arrow head pointing up ("^"), filling its parent. Rotate the parent to aim it.
function Draw.chevron(parent: Instance, color: Color3, thickness: number?): Frame
	local f = new("Frame", {
		Name = "Chevron",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, parent)
	for _, side in { -1, 1 } do
		local bar = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + side * 0.2, 0.42),
			Size = UDim2.fromScale(0.62, thickness or 0.22),
			Rotation = side * 45,
			BackgroundColor3 = color,
			BorderSizePixel = 0,
		}, f)
		corner(bar, 0.5)
		stroke(bar, K.outline, 1.5, 0.2)
	end
	return f
end

local function disc(
	parent: Instance,
	color: Color3,
	scale: number,
	pos: UDim2?,
	outline: Color3?,
	thick: number?
): Frame
	local d = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = pos or UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(scale, scale),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	}, parent)
	corner(d, 0.5)
	stroke(d, outline or K.outline, thick or 1.5)
	return d
end

-- Eight-point star: two squares (0 and 45 degrees) over a slightly larger outline pair.
function Draw.star(parent: Instance, color: Color3, outline: Color3?): Frame
	local f = new("Frame", {
		Name = "Star",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, parent)
	local edge = if outline then 5 else 3
	for i, fill in { outline or K.outline, color } do
		local grow = if i == 1 then edge else 0
		for _, rot in { 0, 45 } do
			new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(0.7, grow, 0.7, grow),
				Rotation = rot,
				BackgroundColor3 = fill,
				BorderSizePixel = 0,
				ZIndex = i,
			}, f)
		end
	end
	-- a dark centre dot makes it read as a badge, not a blob
	local dot = disc(f, Color3.new(color.R * 0.55, color.G * 0.45, color.B * 0.3), 0.22, nil, K.outline, 1)
	dot.ZIndex = 3
	return f
end

-- One marker icon of `px` pixels, centred on its parent's origin.
function Draw.glyph(kind: string, color: Color3, px: number, ring: Color3?): Frame
	local g = new("Frame", {
		Name = "Glyph",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(px, px),
		BackgroundTransparency = 1,
	})
	if kind == "me" then
		disc(g, color, 0.42, UDim2.fromScale(0.5, 0.64), K.outline, 2)
		local head = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.34),
			Size = UDim2.fromScale(0.86, 0.86),
			BackgroundTransparency = 1,
		}, g)
		Draw.chevron(head, color, 0.24)
	elseif kind == "special" then
		Draw.star(g, color, ring)
	elseif kind == "phone" then
		local body = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.62),
			Size = UDim2.fromScale(0.9, 0.62),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
		}, g)
		corner(body, 0.25)
		stroke(body, K.outline, 1.2)
		local handset = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.2),
			Size = UDim2.fromScale(1, 0.24),
			BackgroundColor3 = C.text,
			BorderSizePixel = 0,
		}, g)
		corner(handset, 0.5)
		stroke(handset, K.outline, 1.2)
	elseif kind == "ping" then
		disc(g, color, 1, nil, C.text, 1.5)
		new("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			FontFace = Font.fromEnum(Enum.Font.GothamBlack),
			TextColor3 = C.text,
			Text = "!",
			TextScaled = true,
			ZIndex = 2,
		}, g)
	elseif kind == "zone" then
		local sw = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 0.72),
			BackgroundColor3 = color,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
		}, g)
		corner(sw, 0, 3)
		stroke(sw, color, 2)
	else -- hero / folk: a dot
		disc(g, color, 1, nil, ring or K.outline, if ring then 2 else 1.5)
	end
	return g
end

-- Canvas ----------------------------------------------------------------------------------------------------

function Draw.canvas(parent: Instance, names: boolean, centerSelf: boolean): Canvas
	local frame = new("Frame", {
		Name = "Canvas",
		BackgroundColor3 = K.canvas,
		BorderSizePixel = 0,
	}, parent)
	local function layer(name: string, z: number): Frame
		return new("Frame", {
			Name = name,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = z,
		}, frame)
	end
	return {
		frame = frame,
		geo = layer("Town", 1),
		zones = layer("Zones", 2),
		marks = layer("Markers", 3),
		unit = 0,
		names = names,
		centerSelf = centerSelf,
		bounds = nil,
		geoRef = nil,
		markers = {},
		tweens = {},
	}
end

local function clearMarkers(c: Canvas)
	for _, m in c.markers do
		m.root:Destroy()
	end
	table.clear(c.markers)
end

-- Forget the drawing (no map yet, or the map went away).
function Draw.clear(c: Canvas)
	for _, t in c.tweens do
		t:Cancel()
	end
	table.clear(c.tweens)
	c.geo:ClearAllChildren()
	c.zones:ClearAllChildren()
	clearMarkers(c)
	c.bounds = nil
	c.geoRef = nil
	c.safeLabel = nil
	c.exitFill = nil
	c.exitStroke = nil
	c.exitLabel = nil
	c.exitPulse = nil
	c.gateBar = nil
	c.exitOpen = nil
	c.killerView = nil
end

local function pulse(c: Canvas, parent: Instance, color: Color3, px: number): Frame
	local ring = new("Frame", {
		Name = "Pulse",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(px, px),
		BackgroundTransparency = 1,
		ZIndex = 3,
	}, parent)
	corner(ring, 0.5)
	local s = stroke(ring, color, 3, 0)
	local info = TweenInfo.new(1.3, Enum.EasingStyle.Sine, Enum.EasingDirection.Out, -1)
	local a = TweenService:Create(ring, info, { Size = UDim2.fromOffset(px * 2.6, px * 2.6) })
	local b = TweenService:Create(s, info, { Transparency = 1 })
	a:Play()
	b:Play()
	table.insert(c.tweens, a)
	table.insert(c.tweens, b)
	return ring
end

local function zoneBox(c: Canvas, z: TownMapGeo.Zone, color: Color3, name: string): (Frame, UIStroke)
	local b = c.bounds :: Logic.Bounds
	local W, H = b.maxX - b.minX, b.maxZ - b.minZ
	local u, v = Logic.toUV(b, z.cx, z.cz)
	local f = new("Frame", {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(u, v),
		Size = UDim2.new(z.sx / W, 2, z.sz / H, 2),
		BackgroundColor3 = color,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
	}, c.zones)
	corner(f, 0, 3)
	return f, stroke(f, color, 2.5)
end

-- Draw (or redraw) the town on a canvas. A no-op when it already shows this geometry at this unit.
function Draw.ensure(c: Canvas, g: TownMapGeo.Geo, unit: number)
	if c.geoRef == g and c.unit == unit then
		return
	end
	Draw.clear(c)
	c.geoRef = g
	c.unit = unit
	c.bounds = g.bounds
	local b = g.bounds
	local W, H = b.maxX - b.minX, b.maxZ - b.minZ
	for _, r in g.rects do
		local st = STYLE[r.kind]
		if not st then
			continue
		end
		local u, v = Logic.toUV(b, r.cx, r.cz)
		local min = st.min or 0
		local f = new("Frame", {
			Name = r.kind,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(u, v),
			Size = UDim2.new(r.sx / W, min, r.sz / H, min),
			Rotation = r.rot,
			BackgroundColor3 = if r.kind == "area" then AREA_TINT[r.name or ""] or st.color else st.color,
			BackgroundTransparency = st.t or 0,
			BorderSizePixel = 0,
			ZIndex = st.z,
		}, c.geo)
		if st.round then
			corner(f, 0.5)
		elseif
			r.kind == "house"
			or r.kind == "mikeHouse"
			or r.kind == "shop"
			or r.kind == "shed"
			or r.kind == "car"
		then
			corner(f, 0, 2)
		end
		if st.stroke then
			stroke(f, st.stroke, 1)
		end
	end
	if g.gate then
		-- the gate bar between the pillars, recoloured by setZones
		local r = g.gate
		local u, v = Logic.toUV(b, r.cx, r.cz)
		c.gateBar = new("Frame", {
			Name = "gate",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(u, v),
			Size = UDim2.new(r.sx / W, 2, r.sz / H, 2),
			BackgroundColor3 = K.exitLocked,
			BorderSizePixel = 0,
			ZIndex = STYLE.gate.z,
		}, c.geo)
	end
	local textSize = math.max(9, math.floor(unit * (if c.names then 1.25 else 1.2)))
	for _, l in g.labels do
		local u, v = Logic.toUV(b, l.x, l.z)
		new("TextLabel", {
			Name = "AreaLabel",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(u, v),
			AutomaticSize = Enum.AutomaticSize.XY,
			Size = UDim2.new(),
			BackgroundTransparency = 1,
			FontFace = Ui.Body,
			TextSize = textSize,
			TextColor3 = C.muted,
			TextTransparency = 0.1,
			TextStrokeTransparency = 0.4,
			Text = l.text,
			ZIndex = 20,
		}, c.geo)
	end

	-- SAFE ZONE: green, pulsing, labelled
	local safe = zoneBox(c, g.rescue, K.safe, "SafeZone")
	pulse(c, safe, K.safe, math.max(unit * 2, 12))
	local safeLabel = Draw.tag(c.zones, "SAVE TOWNSFOLK HERE", K.canvas, textSize + 2, K.safe)
	safeLabel.Name = "SafeLabel"
	safeLabel.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
	safeLabel.AnchorPoint = Vector2.new(0.5, 1)
	local su, sv = Logic.toUV(b, g.rescue.cx, g.rescue.cz - g.rescue.sz / 2)
	safeLabel.Position = UDim2.new(su, 0, sv, -4)
	safeLabel.ZIndex = 5
	c.safeLabel = safeLabel

	-- EXIT: red until the police are here, then green (and pulsing)
	local exit, exitStroke = zoneBox(c, g.exit, K.exitLocked, "ExitZone")
	c.exitFill = exit
	c.exitStroke = exitStroke
	local exitPulse = pulse(c, exit, K.exitOpen, math.max(unit * 2, 12))
	exitPulse.Visible = false
	c.exitPulse = exitPulse
	local exitLabel = Draw.tag(c.zones, "", K.canvas, textSize + 2, K.exitLocked)
	exitLabel.Name = "ExitLabel"
	exitLabel.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
	exitLabel.ZIndex = 5
	if c.names then
		-- to the east of the exit road: open ground on the map
		exitLabel.AnchorPoint = Vector2.new(0, 0.5)
		local eu, ev = Logic.toUV(b, g.exit.cx + g.exit.sx / 2, g.exit.cz)
		exitLabel.Position = UDim2.new(eu, 6, ev, 0)
	else
		exitLabel.AnchorPoint = Vector2.new(0.5, 0.5)
		local eu, ev = Logic.toUV(b, g.exit.cx, g.exit.cz)
		exitLabel.Position = UDim2.fromScale(eu, ev)
	end
	c.exitLabel = exitLabel
end

-- The zones' state: the exit opens when the police arrive; Big Mike's map labels the safe zone plainly.
function Draw.setZones(c: Canvas, exitOpen: boolean, killerView: boolean)
	if not c.exitLabel or (c.exitOpen == exitOpen and c.killerView == killerView) then
		return
	end
	c.exitOpen = exitOpen
	c.killerView = killerView
	local color = if exitOpen then K.exitOpen else K.exitLocked
	local exitFill, exitStroke, exitLabel = c.exitFill :: Frame, c.exitStroke :: UIStroke, c.exitLabel :: TextLabel
	exitFill.BackgroundColor3 = color
	exitStroke.Color = color
	exitLabel.BackgroundColor3 = color
	if not c.names then
		exitLabel.Text = "EXIT"
	elseif killerView then
		exitLabel.Text = if exitOpen then "EXIT\nOPEN - heroes escape here" else "EXIT\nLOCKED until the police come"
	else
		-- two lines keep it inside the open ground east of the exit road on a phone
		exitLabel.Text = if exitOpen then "ESCAPE" else "EXIT\nLOCKED - call the police"
	end
	if c.exitPulse then
		c.exitPulse.Visible = exitOpen
	end
	if c.gateBar then
		c.gateBar.BackgroundColor3 = color
	end
	if c.safeLabel then
		c.safeLabel.Text = if not c.names then "SAFE" elseif killerView then "SAFE ZONE" else "SAVE TOWNSFOLK HERE"
	end
end

local function styleKey(c: Canvas, m: Mark): string
	local color = if m.color then m.color:ToHex() else ""
	local ring = if m.ring then m.ring:ToHex() else ""
	local label = if c.names and m.label then m.label else ""
	local lc = if m.labelColor then m.labelColor:ToHex() else ""
	return `{m.kind}|{color}|{ring}|{label}|{lc}`
end

local function buildMarker(c: Canvas, m: Mark, style: string): Marker
	local spec = GLYPH[m.kind] or GLYPH.folk
	local px = math.max(6, math.floor(c.unit * spec.size + 0.5))
	local root = new("Frame", {
		Name = m.kind,
		Size = UDim2.new(),
		BackgroundTransparency = 1,
		ZIndex = spec.z,
	}, c.marks)
	local glyph = Draw.glyph(m.kind, m.color or K.folk, px, m.ring)
	glyph.Position = UDim2.new()
	glyph.Parent = root
	if c.names and m.label and m.label ~= "" then
		local t = Draw.tag(root, m.label, m.labelColor or C.text, math.max(9, math.floor(c.unit * 1.15)))
		t.AnchorPoint = Vector2.new(0, 0.5)
		t.Position = UDim2.fromOffset(math.floor(px / 2) + 3, 0)
		t.ZIndex = 2
	end
	return { root = root, glyph = glyph, style = style }
end

-- Bring the canvas's live markers in line with `marks` (create, move, restyle, remove).
function Draw.sync(c: Canvas, marks: { Mark })
	local b = c.bounds
	if not b then
		return
	end
	local seen: { [string]: boolean } = {}
	for _, m in marks do
		if c.centerSelf and m.kind == "me" then
			continue
		end
		seen[m.key] = true
		local style = styleKey(c, m)
		local old = c.markers[m.key]
		local mk: Marker
		if old and old.style == style then
			mk = old
		else
			if old then
				old.root:Destroy()
			end
			mk = buildMarker(c, m, style)
			c.markers[m.key] = mk
		end
		local u, v = Logic.toUV(b, m.x, m.z)
		mk.root.Position = UDim2.fromScale(u, v)
		if m.rot then
			mk.glyph.Rotation = m.rot
		end
	end
	for key, mk in c.markers do
		if not seen[key] then
			mk.root:Destroy()
			c.markers[key] = nil
		end
	end
end

return Draw
