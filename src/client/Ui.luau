--!strict
-- Ui: tiny helpers for building the HUD with plain Instances (no framework). Sizes are scale-based with
-- min/max constraints so the same layout works on phones, tablets and PCs.
local TweenService = game:GetService("TweenService")

local Ui = {}

Ui.Colors = {
	bg = Color3.fromRGB(10, 8, 12),
	panel = Color3.fromRGB(22, 18, 24),
	text = Color3.fromRGB(240, 232, 216),
	muted = Color3.fromRGB(170, 160, 150),
	pumpkin = Color3.fromRGB(255, 140, 26),
	blood = Color3.fromRGB(176, 20, 24),
	good = Color3.fromRGB(90, 230, 120),
	fuse = Color3.fromRGB(255, 214, 90),
	bad = Color3.fromRGB(240, 70, 60),
}

Ui.Title = Font.fromEnum(Enum.Font.Creepster)
Ui.Body = Font.fromEnum(Enum.Font.GothamBold)

function Ui.new(className: string, props: { [string]: any }, children: { any }?): any
	local inst = Instance.new(className)
	local parent = props.Parent
	for k, v in props do
		if k ~= "Parent" then
			(inst :: any)[k] = v
		end
	end
	if children then
		for _, child in children do
			child.Parent = inst
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

function Ui.corner(radius: number?): Instance
	return Ui.new("UICorner", { CornerRadius = UDim.new(0, radius or 10) })
end

function Ui.stroke(color: Color3?, thickness: number?, transparency: number?): Instance
	return Ui.new("UIStroke", {
		Color = color or Color3.new(0, 0, 0),
		Thickness = thickness or 2,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Ui.padding(px: number): Instance
	local u = UDim.new(0, px)
	return Ui.new("UIPadding", { PaddingTop = u, PaddingBottom = u, PaddingLeft = u, PaddingRight = u })
end

-- TextLabel with scaled text. TextScaled is assigned last (never TextWrapped, which clears it).
function Ui.label(props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = Ui.Body
	l.TextColor3 = Ui.Colors.text
	l.TextStrokeTransparency = 0.5
	local parent = props.Parent
	for k, v in props do
		if k ~= "Parent" then
			(l :: any)[k] = v
		end
	end
	l.TextScaled = true
	if parent then
		l.Parent = parent
	end
	return l
end

function Ui.button(text: string, color: Color3, props: { [string]: any }, onClick: () -> ()): TextButton
	local b = Instance.new("TextButton")
	b.BackgroundColor3 = color
	b.AutoButtonColor = true
	b.FontFace = Ui.Body
	b.Text = text
	b.TextColor3 = Ui.Colors.text
	b.TextStrokeTransparency = 0.5
	local parent = props.Parent
	for k, v in props do
		if k ~= "Parent" then
			(b :: any)[k] = v
		end
	end
	b.TextScaled = true
	Ui.corner(10).Parent = b
	Ui.stroke(Color3.fromRGB(0, 0, 0), 2).Parent = b
	Ui.padding(6).Parent = b
	b.Activated:Connect(onClick)
	if parent then
		b.Parent = parent
	end
	return b
end

function Ui.pop(inst: GuiObject)
	local scale = inst:FindFirstChildOfClass("UIScale") or Ui.new("UIScale", { Parent = inst })
	scale.Scale = 0.8
	TweenService:Create(scale, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
		:Play()
end

function Ui.fade(inst: GuiObject, prop: string, to: number, seconds: number)
	TweenService:Create(inst, TweenInfo.new(seconds), { [prop] = to }):Play()
end

return Ui
