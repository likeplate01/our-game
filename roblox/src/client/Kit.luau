--!strict
-- OWNER: Agent 2. The building blocks of every screen: colours, text, buttons, 3D pictures and little icons made of parts.
-- Positions are in "design pixels". One UIScale on the root makes them fit every screen, from phones to TVs.
local TweenService = game:GetService("TweenService")
local Sounds = require("./Sounds")

local Kit = {}

local function hex(c: string): Color3
	return Color3.fromHex(c)
end
Kit.hex = hex
Kit.colors = {
	ink = hex("#1d1226"), panel = hex("#38264a"), light = hex("#50386a"), lighter = hex("#6b4d8a"),
	orange = hex("#ff8a2b"), green = hex("#4fc24a"), blue = hex("#3d9df2"), red = hex("#ee4b3a"), gold = hex("#ffc93c"),
	grey = hex("#7b6a8c"), white = Color3.new(1, 1, 1), soft = hex("#d9cbe8"), pink = hex("#ff6bf0"),
}
local C = Kit.colors
local FONT = Enum.Font.FredokaOne

function Kit.new(class: string, parent: Instance?, props: { [string]: any }): any
	local i = Instance.new(class) :: any
	for k, v in props do
		i[k] = v
	end
	i.Parent = parent
	return i
end
local new = Kit.new

function Kit.corner(parent: Instance, radius: number)
	new("UICorner", parent, { CornerRadius = UDim.new(0, radius) })
end
function Kit.stroke(parent: Instance, color: Color3, thickness: number): any
	return new("UIStroke", parent, { Color = color, Thickness = thickness, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end

type FrameInfo = { x: number?, y: number?, w: number?, h: number?, pos: UDim2?, size: UDim2?, anchor: Vector2?, color: Color3?, clear: number?, corner: number?, stroke: Color3?, name: string?, z: number? }
local function place(o: FrameInfo): { [string]: any }
	return {
		Position = o.pos or UDim2.fromOffset(o.x or 0, o.y or 0),
		Size = o.size or UDim2.fromOffset(o.w or 100, o.h or 100),
		AnchorPoint = o.anchor or Vector2.zero,
		Name = o.name or "Frame",
		ZIndex = o.z or 1,
	}
end

function Kit.frame(parent: Instance, o: FrameInfo): any
	local p = place(o)
	p.BackgroundColor3 = o.color or C.panel
	p.BackgroundTransparency = o.clear or (if o.color then 0 else 1)
	p.BorderSizePixel = 0
	local f = new("Frame", parent, p)
	if o.corner then
		Kit.corner(f, o.corner)
	end
	if o.stroke then
		Kit.stroke(f, o.stroke, 3)
	end
	return f
end

type TextInfo = FrameInfo & { text: string, textSize: number?, textColor: Color3?, align: string?, outline: number?, wrap: boolean? }
function Kit.text(parent: Instance, o: TextInfo): any
	local p = place(o :: any)
	p.BackgroundTransparency = 1
	p.Font = FONT
	p.Text = o.text
	p.TextSize = o.textSize or 20
	p.TextColor3 = o.textColor or C.white
	p.TextWrapped = o.wrap == true
	p.TextXAlignment = if o.align == "left" then Enum.TextXAlignment.Left elseif o.align == "right" then Enum.TextXAlignment.Right else Enum.TextXAlignment.Center
	local t = new("TextLabel", parent, p)
	if o.outline ~= 0 then
		new("UIStroke", t, { Color = C.ink, Thickness = o.outline or 2 })
	end
	return t
end

-- A chunky button with a darker lip below. Returns { button, face, label, set(text, color), sub }
type ButtonInfo = FrameInfo & { text: string, textSize: number?, onClick: (() -> ())?, sub: string?, silent: boolean? }
function Kit.button(parent: Instance, o: ButtonInfo): any
	local color = o.color or C.green
	local p = place(o :: any)
	p.BackgroundColor3 = color:Lerp(C.ink, 0.45)
	p.BorderSizePixel = 0
	p.AutoButtonColor = false
	p.Text = ""
	local b = new("TextButton", parent, p)
	Kit.corner(b, o.corner or 14)
	Kit.stroke(b, C.ink, 3)
	local face = Kit.frame(b, { name = "Face", size = UDim2.new(1, 0, 1, -6), color = color, corner = o.corner or 14 })
	new("UIGradient", face, { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(205, 200, 215)) })
	local label = Kit.text(face, { name = "Label", text = o.text, textSize = o.textSize or 22, size = if o.sub then UDim2.fromScale(1, 0.62) else UDim2.fromScale(1, 1) })
	local sub = Kit.text(face, { name = "Sub", text = o.sub or "", textSize = math.floor((o.textSize or 22) * 0.62), pos = UDim2.fromScale(0, 0.56), size = UDim2.fromScale(1, 0.36) })
	sub.Visible = o.sub ~= nil

	local self = { button = b, face = face, label = label, sub = sub, enabled = true }
	function self.set(text: string, newColor: Color3?, subText: string?)
		if label.Text ~= text then
			label.Text = text
		end
		if subText and sub.Text ~= subText then
			sub.Text = subText
		end
		if newColor and face.BackgroundColor3 ~= newColor then
			face.BackgroundColor3 = newColor
			b.BackgroundColor3 = newColor:Lerp(C.ink, 0.45)
		end
	end
	local function press(down: boolean)
		face.Position = UDim2.fromOffset(0, if down then 4 else 0)
	end
	b.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			press(true)
		end
	end)
	b.InputEnded:Connect(function()
		press(false)
	end)
	b.Activated:Connect(function()
		if o.onClick then
			if not o.silent then
				Sounds.click()
			end
			o.onClick()
		end
	end)
	return self
end

function Kit.tween(target: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?)
	TweenService:Create(target, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), goal):Play()
end

-- A jump in size, for things that should be noticed
function Kit.pop(target: Instance, from: number?)
	local s = (target:FindFirstChildOfClass("UIScale") or new("UIScale", target, {})) :: UIScale
	s.Scale = from or 1.25
	Kit.tween(s, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
end

-- Shows a model as a picture. The camera looks at its face from the front.
function Kit.view(parent: Instance, model: Model, o: FrameInfo & { zoom: number? }): any
	local p = place(o :: any)
	p.BackgroundTransparency = 1
	p.Ambient = Color3.fromRGB(190, 175, 200)
	p.LightColor = Color3.fromRGB(255, 240, 220)
	p.LightDirection = Vector3.new(-1, -1.4, 1.2)
	local v = new("ViewportFrame", parent, p)
	for _, d in model:GetDescendants() do
		if d:IsA("BillboardGui") or d:IsA("ParticleEmitter") or d:IsA("Light") then
			d:Destroy()
		end
	end
	model.Parent = v
	local box, size = model:GetBoundingBox()
	local camera = new("Camera", v, { FieldOfView = 30 })
	local far = size.Magnitude / 2 / math.tan(math.rad(15)) / (o.zoom or 1.15)
	camera.CFrame = CFrame.lookAt(box.Position + Vector3.new(0.5, 0.32, -1).Unit * far, box.Position)
	v.CurrentCamera = camera
	return v
end

-- Little pictures for the buttons, made of parts like everything else
function Kit.icon(name: string): Model
	local m = Instance.new("Model")
	local function part(shape: Enum.PartType?, size: Vector3, cf: CFrame, color: string): Part
		local q = new("Part", m, { Size = size, CFrame = cf, Color = hex(color), Material = Enum.Material.SmoothPlastic, Anchored = true })
		if shape then
			q.Shape = shape
		end
		return q
	end
	local turn = CFrame.Angles
	if name == "coin" then
		part(Enum.PartType.Cylinder, Vector3.new(0.5, 3, 3), turn(0, math.rad(90), 0), "#ffc93c")
		part(Enum.PartType.Cylinder, Vector3.new(0.6, 2.2, 2.2), turn(0, math.rad(90), 0), "#ffe27a")
		part(nil, Vector3.new(0.5, 1.3, 0.7), CFrame.new(), "#e09a1c")
	elseif name == "up" then
		part(nil, Vector3.new(1.1, 1.8, 0.8), CFrame.new(0, -0.8, 0), "#6fe06a")
		for i = -1, 1, 2 do
			part(nil, Vector3.new(2, 0.9, 0.8), CFrame.new(i * 0.6, 0.55, 0) * turn(0, 0, math.rad(i * -45)), "#6fe06a")
		end
	elseif name == "book" then
		for i = -1, 1, 2 do
			part(nil, Vector3.new(1.7, 2.6, 0.2), CFrame.new(i * 0.85, 0, 0.18) * turn(0, math.rad(i * 14), 0), "#c2413a")
			part(nil, Vector3.new(1.55, 2.35, 0.3), CFrame.new(i * 0.8, 0, -0.02) * turn(0, math.rad(i * 14), 0), "#fff4dc")
			for k = -1, 1 do
				part(nil, Vector3.new(1, 0.16, 0.1), CFrame.new(i * 0.8, k * 0.6, -0.2) * turn(0, math.rad(i * 14), 0), "#c9a97a")
			end
		end
	elseif name == "rebirth" then
		for i = 0, 2 do -- a glowing star
			part(nil, Vector3.new(2, 2, 0.6), turn(0, 0, math.rad(i * 30)), "#ffb03a")
		end
		part(Enum.PartType.Cylinder, Vector3.new(0.9, 1.7, 1.7), turn(0, math.rad(90), 0), "#fff0a0")
	elseif name == "crown" then
		part(nil, Vector3.new(2.8, 0.8, 0.8), CFrame.new(0, -0.8, 0), "#ffc93c")
		for i = -1, 1 do
			part(nil, Vector3.new(0.7, 1.5, 0.7), CFrame.new(i * 1.03, 0.1, 0), "#ffc93c")
			part(Enum.PartType.Ball, Vector3.new(0.7, 0.7, 0.7), CFrame.new(i * 1.03, 1.05, 0), if i == 0 then "#ee4b3a" else "#3d9df2")
		end
	elseif name == "shell" then
		part(Enum.PartType.Ball, Vector3.new(2.6, 2.6, 2.6), CFrame.new(0, 0, 0), "#fff0d8")
		for i = -2, 2 do
			part(nil, Vector3.new(0.7, 0.7, 2.9), CFrame.new(i * 0.55, 0.9, 0) * turn(0, 0, math.rad(45)), "#38264a")
		end
	end
	return m
end

return Kit
