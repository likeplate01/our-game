--!strict
-- OWNER: Agent 2. Builds everything you can see out of plain parts: the world, the eggs, the creatures.
-- Nothing has to be uploaded. The server calls buildWorld() once, egg() and pet() whenever it needs one.
--
-- The map is the flat top of a volcano. The lava pit is in the middle, 8 plots stand around it like
-- slices of a cake. Every plot is built in its own coordinates: x = sideways, y = up, r = distance
-- from the middle of the pit.
local Config = require("./Config")
local Rules = require("./Rules")

local Models = {}

-- Shared measurements, the client uses them for the crane and the camera.
Models.PIT = 42 -- radius of the lava pit
Models.LAVA_Y = -5 -- height of the lava, the ground is at 0
Models.HOOK_R = 29 -- the egg hangs this far from the middle
Models.HOOK_Y = 17 -- height of the crane's tip
Models.EGG_UP_Y = 1.6 -- height of the egg when it's safe
Models.EGG_OUT_Y = -2.7 -- the egg just doesn't touch the lava any more
Models.EGG_DOWN_Y = -5.4 -- height of the egg in the lava
Models.PLOTS = 8
Models.PADS = 15
Models.EDGE = 134 -- the invisible wall around the map

local function hex(color: string): Color3
	return Color3.fromHex(color)
end

type PartInfo = {
	size: Vector3,
	cf: CFrame,
	color: Color3,
	name: string?,
	shape: string?, -- "block" (default), "ball" (any proportions), "cylinder" (long side = x), "wedge"
	material: Enum.Material?,
	transparency: number?,
	collide: boolean?,
	shadow: boolean?,
}

local function part(parent: Instance, o: PartInfo): BasePart
	local p: BasePart
	if o.shape == "wedge" then
		p = Instance.new("WedgePart")
	else
		local q = Instance.new("Part")
		if o.shape == "cylinder" then
			q.Shape = Enum.PartType.Cylinder
		elseif o.shape == "ball" then
			if o.size.X == o.size.Y and o.size.Y == o.size.Z then
				q.Shape = Enum.PartType.Ball
			else
				local mesh = Instance.new("SpecialMesh") -- a stretched ball
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = q
			end
		end
		p = q
	end
	p.Name = o.name or "Part"
	p.Size = o.size
	p.CFrame = o.cf
	p.Color = o.color
	p.Material = o.material or Enum.Material.SmoothPlastic
	p.Transparency = o.transparency or 0
	p.Anchored = true
	p.CanCollide = o.collide == true
	p.CanTouch = false
	p.CanQuery = o.collide == true
	p.CastShadow = o.shadow ~= false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Makes a model bigger or smaller around its pivot. Not Model:ScaleTo(), because that may also scale the round meshes.
local function resize(model: Model, k: number)
	local from = model:GetPivot()
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			local rel = from:Inverse() * p.CFrame
			p.Size *= k
			p.CFrame = from * CFrame.new(rel.Position * k) * (rel - rel.Position)
		end
	end
end

local V = Vector3.new
local CF = CFrame.new
local ANG = CFrame.Angles
local RAD = math.rad

local function label(parent: Instance, name: string, text: string, size: UDim2, pos: UDim2, color: Color3): TextLabel
	local t = Instance.new("TextLabel")
	t.Name = name
	t.BackgroundTransparency = 1
	t.Size = size
	t.Position = pos
	t.Font = Enum.Font.FredokaOne
	t.Text = text
	t.TextColor3 = color
	t.TextScaled = true
	t.TextStrokeTransparency = 0.4
	t.Parent = parent
	return t
end

-- ---------------------------------------------------------------- eggs

function Models.egg(eggId: string): Model
	local egg = Config.eggById[eggId]
	local model = Instance.new("Model")
	model.Name = "Egg"
	model:SetAttribute("Egg", eggId)
	local neon = eggId == "star" or eggId == "void" or eggId == "storm"
	local shell = part(model, { name = "Shell", shape = "ball", size = V(3.2, 4.2, 3.2), cf = CF(0, 0, 0), color = hex(egg.color) })
	-- Spots sit on the surface of the egg, spread with the golden angle so they never look like a grid.
	for i = 1, 11 do
		local up = 1 - 2 * (i - 0.5) / 11
		local side = math.sqrt(1 - up * up)
		local a = i * 2.39996
		local s = 0.55 + (i % 3) * 0.22
		part(model, {
			name = "Spot",
			shape = "ball",
			size = V(s, s, s),
			cf = CF(math.cos(a) * side * 1.5, up * 1.98, math.sin(a) * side * 1.5),
			color = hex(egg.spots),
			material = if neon then Enum.Material.Neon else nil,
			shadow = false,
		})
	end
	model.PrimaryPart = shell
	return model
end

-- ---------------------------------------------------------------- creatures

-- Every body returns where the head is, so eyes and extras fit onto all of them.
-- Creatures look towards -Z and stand on y = 0.
type Head = { pos: Vector3, r: number, back: Vector3, backR: number }

local bodies: { [string]: (Model, Color3, Color3) -> Head } = {}

local function ball(m: Instance, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material?): BasePart
	return part(m, { shape = "ball", size = size, cf = CF(pos), color = color, material = material, shadow = false })
end
local function rod(m: Instance, from: Vector3, to: Vector3, thick: number, color: Color3): BasePart
	local mid = (from + to) / 2
	local cf = CFrame.lookAt(mid, to) * ANG(0, RAD(90), 0) -- cylinders are long along x
	return part(m, { shape = "cylinder", size = V((to - from).Magnitude, thick, thick), cf = cf, color = color, shadow = false })
end

function bodies.blob(m, c, a)
	ball(m, V(3.4, 3, 3.2), V(0, 1.5, 0), c)
	ball(m, V(2.2, 1.7, 0.8), V(0, 1.1, -1.3), a) -- belly
	ball(m, V(0.9, 0.6, 1.2), V(-0.8, 0.3, -0.7), a)
	ball(m, V(0.9, 0.6, 1.2), V(0.8, 0.3, -0.7), a)
	return { pos = V(0, 1.9, 0), r = 1.6, back = V(0, 1.2, 1.5), backR = 1.6 }
end

function bodies.quad(m, c, a)
	ball(m, V(2.4, 2.1, 3.6), V(0, 1.9, 0.5), c)
	ball(m, V(2.3, 2.2, 2.2), V(0, 3, -1.6), c)
	for _, x in { -0.8, 0.8 } do
		for _, z in { -0.6, 1.6 } do
			rod(m, V(x, 0, z), V(x, 1.6, z), 0.75, c)
			ball(m, V(0.9, 0.5, 1), V(x, 0.25, z - 0.1), a)
		end
	end
	return { pos = V(0, 3, -1.6), r = 1.12, back = V(0, 2.2, 2.2), backR = 1.2 }
end

function bodies.toad(m, c, a)
	ball(m, V(3.8, 2.6, 3.6), V(0, 1.4, 0.2), c)
	ball(m, V(3, 1.5, 1.4), V(0, 0.9, -1.2), a)
	for _, x in { -1, 1 } do
		ball(m, V(1.1, 1.1, 1.1), V(x * 0.95, 2.75, -0.8), c) -- eye bumps
		ball(m, V(1.2, 0.6, 1.8), V(x * 1.6, 0.3, -0.7), c)
	end
	return { pos = V(0, 2.3, -0.55), r = 1.25, back = V(0, 1.5, 1.8), backR = 1.4 }
end

function bodies.bug(m, c, a)
	ball(m, V(3.6, 2.2, 3.4), V(0, 1.6, 0.4), c)
	part(m, { shape = "ball", size = V(0.25, 2.3, 3.5), cf = CF(0, 1.65, 0.45), color = a, shadow = false }) -- wing line
	ball(m, V(1.9, 1.7, 1.6), V(0, 1.7, -1.6), a)
	for _, x in { -1, 1 } do
		for i = -1, 1 do
			rod(m, V(x * 1.3, 1.2, i * 1.1 + 0.3), V(x * 2.3, 0, i * 1.4 + 0.3), 0.35, a)
		end
	end
	return { pos = V(0, 1.8, -1.6), r = 0.92, back = V(0, 2, 1.6), backR = 1.4 }
end

function bodies.bird(m, c, a)
	ball(m, V(2.8, 3.6, 2.6), V(0, 2.4, 0), c)
	ball(m, V(1.9, 2.4, 0.8), V(0, 2, -1.05), a)
	part(m, { shape = "wedge", size = V(0.6, 0.6, 0.9), cf = CF(0, 3, -1.6) * ANG(0, 0, RAD(180)), color = hex("#ffb03a"), shadow = false })
	for _, x in { -1, 1 } do
		part(m, { name = "Wing", shape = "ball", size = V(0.7, 2.6, 1.8), cf = CF(x * 1.5, 2.3, 0.3) * ANG(0, 0, RAD(x * 14)), color = a, shadow = false })
		rod(m, V(x * 0.6, 0, -0.1), V(x * 0.6, 0.9, 0), 0.3, hex("#ffb03a"))
	end
	return { pos = V(0, 3.4, -0.35), r = 1.15, back = V(0, 1.6, 1.2), backR = 1.2 }
end

function bodies.snake(m, c, a)
	-- a coil that rises into a neck
	for i = 0, 13 do
		local t = i / 13
		local ang = t * 7.6
		local rad = 1.75 - t * 0.9
		local s = 1.05 - t * 0.12
		ball(m, V(s, s, s), V(math.cos(ang) * rad, 0.55 + t * 1.3, math.sin(ang) * rad), if i % 3 == 0 then a else c)
	end
	ball(m, V(1.05, 1.9, 1.05), V(0, 2.6, -0.3), c)
	ball(m, V(1.8, 1.5, 2), V(0, 3.7, -0.8), c)
	return { pos = V(0, 3.8, -0.8), r = 0.95, back = V(0, 2.2, 0.6), backR = 1 }
end

function bodies.golem(m, c, a)
	ball(m, V(3.4, 3.2, 2.6), V(0, 2.4, 0.1), c)
	ball(m, V(2.2, 2, 0.8), V(0, 2.2, -1.1), a)
	ball(m, V(2.5, 2.2, 2.2), V(0, 4.5, -0.2), c)
	for _, x in { -1, 1 } do
		ball(m, V(1.2, 2.5, 1.3), V(x * 2, 2.3, -0.2), c)
		ball(m, V(1.4, 1.5, 1.6), V(x * 0.85, 0.7, -0.1), c)
	end
	return { pos = V(0, 4.5, -0.2), r = 1.18, back = V(0, 2.6, 1.3), backR = 1.5 }
end

function bodies.whale(m, c, a)
	ball(m, V(3.4, 3, 5.4), V(0, 2.2, 0), c)
	ball(m, V(2.9, 1.8, 4.6), V(0, 1.4, -0.3), a)
	for _, x in { -1, 1 } do
		part(m, { name = "Wing", shape = "ball", size = V(2.2, 0.4, 1.2), cf = CF(x * 2.1, 1.5, -0.3) * ANG(0, RAD(x * -20), RAD(x * -16)), color = c, shadow = false })
		part(m, { shape = "ball", size = V(1.8, 0.35, 1.1), cf = CF(x * 0.8, 3, 3) * ANG(RAD(25), RAD(x * 25), 0), color = c, shadow = false })
	end
	return { pos = V(0, 2.5, -1.35), r = 1.5, back = V(0, 3.4, 0.6), backR = 1.5 }
end

function bodies.shark(m, c, a)
	ball(m, V(2.6, 2.6, 5.4), V(0, 2.3, 0), c)
	ball(m, V(2.2, 1.6, 4.4), V(0, 1.7, -0.4), a)
	part(m, { shape = "wedge", size = V(0.35, 1.7, 1.7), cf = CF(0, 4.1, 0.3) * ANG(0, RAD(180), 0), color = c, shadow = false }) -- fin
	part(m, { shape = "wedge", size = V(0.35, 2, 1.4), cf = CF(0, 3.1, 3) * ANG(0, RAD(180), 0), color = c, shadow = false }) -- tail
	for _, x in { -1, 1 } do
		part(m, { name = "Wing", shape = "ball", size = V(1.9, 0.35, 1.1), cf = CF(x * 1.7, 1.6, -0.2) * ANG(0, RAD(x * -25), RAD(x * -18)), color = c, shadow = false })
	end
	for i = -2, 2 do -- teeth
		part(m, { size = V(0.24, 0.34, 0.16), cf = CF(i * 0.32, 1.95, -2.42 + math.abs(i) * 0.1), color = Color3.new(1, 1, 1), shadow = false })
	end
	return { pos = V(0, 2.75, -1.6), r = 1.05, back = V(0, 3, 1.5), backR = 1.2 }
end

function bodies.jelly(m, c, a)
	ball(m, V(3.6, 2.6, 3.6), V(0, 3.9, 0), c)
	ball(m, V(3.7, 0.7, 3.7), V(0, 3, 0), a)
	for i = 0, 6 do
		local ang = i / 7 * math.pi * 2
		local x, z = math.cos(ang) * 1.15, math.sin(ang) * 1.15
		rod(m, V(x, 3, z), V(x * 1.35, 0.7 + (i % 2) * 0.6, z * 1.35), 0.3, if i % 2 == 0 then a else c)
	end
	return { pos = V(0, 4, -0.35), r = 1.5, back = V(0, 4.6, 0.5), backR = 1.6 }
end

local extras: { [string]: (Model, Head, Color3, Color3) -> () } = {}

function extras.ears(m, h, c, a)
	for _, x in { -1, 1 } do
		ball(m, V(0.75, 1.15, 0.45), h.pos + V(x * h.r * 0.68, h.r * 0.95, 0.1), c)
		ball(m, V(0.4, 0.7, 0.3), h.pos + V(x * h.r * 0.68, h.r * 0.93, -0.08), a)
	end
end
function extras.snout(m, h, _, a)
	ball(m, V(1.1, 0.8, 0.9), h.pos + V(0, -h.r * 0.28, -h.r * 0.95), a)
	ball(m, V(0.42, 0.3, 0.3), h.pos + V(0, -h.r * 0.1, -h.r * 0.95 - 0.4), hex("#2a1a1a"))
end
function extras.tail(m, h, c, a)
	ball(m, V(0.8, 0.8, 1.6), h.back + V(0, 0.5, 0.6), c)
	ball(m, V(0.9, 0.9, 0.9), h.back + V(0, 0.9, 1.3), a)
end
function extras.horn(m, h, _, a)
	for i = 0, 2 do
		local s = 0.6 - i * 0.16
		ball(m, V(s, s, s), h.pos + V(0, h.r * 0.92 + i * 0.36, -h.r * 0.35), a)
	end
end
function extras.horns(m, h, _, a)
	for _, x in { -1, 1 } do
		rod(m, h.pos + V(x * h.r * 0.45, h.r * 0.75, 0), h.pos + V(x * h.r * 1.05, h.r * 1.6, 0.2), 0.34, a)
		rod(m, h.pos + V(x * h.r * 0.95, h.r * 1.5, 0.2), h.pos + V(x * h.r * 0.85, h.r * 2.1, -0.1), 0.26, a)
	end
end
function extras.leaf(m, h)
	rod(m, h.pos + V(0, h.r * 0.85, 0), h.pos + V(0, h.r * 0.85 + 0.7, 0), 0.18, hex("#3f7031"))
	for _, x in { -1, 1 } do
		part(m, { shape = "ball", size = V(1.2, 0.25, 0.65), cf = CF(h.pos + V(x * 0.55, h.r * 0.85 + 0.8, 0)) * ANG(0, 0, RAD(x * 24)), color = hex("#7ccf5a"), shadow = false })
	end
end
function extras.crown(m, h)
	for i = 0, 5 do
		local ang = i / 6 * math.pi * 2
		part(m, { size = V(0.3, 0.7, 0.3), cf = CF(h.pos + V(math.cos(ang) * h.r * 0.55, h.r * 0.98, math.sin(ang) * h.r * 0.55)) * ANG(0, -ang, 0), color = hex("#ffd23f"), material = Enum.Material.Neon, shadow = false })
	end
end
function extras.crystals(m, h, _, a)
	for i = -1, 1 do
		part(m, { size = V(0.55, 1.5 - math.abs(i) * 0.4, 0.55), cf = CF(h.back + V(i * 0.65, h.backR * 0.75, -0.7 - i * 0.2)) * ANG(RAD(18), RAD(45), RAD(i * -20)), color = a, material = Enum.Material.Neon, shadow = false })
	end
end
function extras.wings(m, h, _, a)
	for _, x in { -1, 1 } do
		part(m, { name = "Wing", shape = "ball", size = V(2.8, 0.25, 1.7), cf = CF(h.back + V(x * 1.9, 0.9, -0.6)) * ANG(0, RAD(x * -12), RAD(x * 28)), color = a, transparency = 0.15, shadow = false })
	end
end
function extras.claws(m, h, c, a)
	for _, x in { -1, 1 } do
		rod(m, h.pos + V(x * 1, -0.6, -0.2), h.pos + V(x * 1.9, -0.2, -1), 0.4, c)
		ball(m, V(1.1, 0.8, 1.2), h.pos + V(x * 2, 0, -1.4), c)
		ball(m, V(0.4, 0.4, 0.8), h.pos + V(x * 1.75, 0.15, -2), a)
	end
end
function extras.ring(m, h, _, a)
	for i = 0, 15 do
		local ang = i / 16 * math.pi * 2
		ball(m, V(0.42, 0.3, 0.42), h.pos + V(math.cos(ang) * h.r * 1.75, math.sin(ang) * 0.35, math.sin(ang) * h.r * 1.75), a, Enum.Material.Neon)
	end
end
function extras.wrap(m) -- the shark is rolled up in flatbread
	part(m, { shape = "cylinder", size = V(2.7, 3, 3), cf = CF(0, 2.15, 1) * ANG(0, RAD(90), 0), color = hex("#e8cf9a"), shadow = false })
	part(m, { shape = "cylinder", size = V(1, 3.1, 3.1), cf = CF(0, 2.15, 2) * ANG(0, RAD(90), 0), color = hex("#f3f0ea"), shadow = false }) -- paper
	for i = 0, 6 do
		local ang = i / 7 * math.pi * 2
		ball(m, V(0.7, 0.7, 0.5), V(math.cos(ang) * 1.15, 2.15 + math.sin(ang) * 1.15, -0.4), hex(if i % 3 == 0 then "#d9402f" elseif i % 3 == 1 then "#7ccf5a" else "#fff4e0"))
	end
end
function extras.glow(m, _, _, a)
	local light = Instance.new("PointLight")
	light.Color = a
	light.Range = 12
	light.Brightness = 1.5
	light.Parent = m:FindFirstChildWhichIsA("BasePart")
end

local function sparkle(parent: Instance, color: Color3, texture: string, rate: number, speed: number, size: number)
	local e = Instance.new("ParticleEmitter")
	e.Texture = texture
	e.Color = ColorSequence.new(color)
	e.Rate = rate
	e.Speed = NumberRange.new(speed * 0.5, speed)
	e.Lifetime = NumberRange.new(0.5, 1.1)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) })
	e.LightEmission = 0.8
	e.SpreadAngle = Vector2.new(35, 35)
	e.EmissionDirection = Enum.NormalId.Top
	e.Parent = parent
end

-- A finished creature. Heat shows: hotter ones are tinted, bigger, glow, burn, and Solar ones shine.
function Models.pet(petId: string, tier: number): Model
	local pet = Config.petById[petId]
	local look = pet.look
	local t = Rules.tier(tier)
	local heat = hex(t.color)
	local tint = ({ 0, 0.08, 0.16, 0.26, 0.38, 0.42 })[tier + 1] or 0
	local glow = if tier == 5 then hex("#ffc21f") else heat -- Solar is gold, plain yellow-white looks washed out
	local color = hex(look.color):Lerp(glow, tint)
	local accent = hex(look.accent):Lerp(glow, if tier == 5 then 0.75 else tint * 0.5)

	local model = Instance.new("Model")
	model.Name = pet.name
	model:SetAttribute("Pet", petId)
	model:SetAttribute("Tier", tier)
	-- The invisible root lies flat between its feet, so PivotTo(spot) stands the creature on that spot
	local root = part(model, { name = "Root", size = V(3, 0.2, 3), cf = CF(0, 0, 0), color = color, transparency = 1, shadow = false })
	model.PrimaryPart = root

	local head = bodies[look.body](model, color, accent)
	for _, name in look.extras or {} do
		extras[name](model, head, color, accent)
	end
	for _, x in { -1, 1 } do -- big friendly eyes
		local e = math.max(0.62, head.r * 0.56)
		local at = head.pos + V(x * head.r * 0.45, head.r * 0.22, -head.r * 0.84)
		ball(model, V(e, e, e * 0.6), at, Color3.new(1, 1, 1))
		ball(model, V(e * 0.55, e * 0.6, e * 0.35), at + V(-x * 0.04, 0, -e * 0.22), hex("#14101a"))
	end

	if tier >= 3 then
		for _, p in model:GetChildren() do
			if p:IsA("BasePart") and p.Color == accent then
				p.Material = Enum.Material.Neon
			end
		end
		local light = Instance.new("PointLight")
		light.Color = heat
		light.Range = 8 + tier * 2
		light.Brightness = 1.2
		light.Parent = root
	end
	if tier == 4 then
		sparkle(root, hex("#ff7a2e"), "rbxasset://textures/particles/fire_main.dds", 14, 5, 1.6)
	elseif tier == 5 then
		sparkle(root, hex("#fff0a0"), "rbxasset://textures/particles/sparkles_main.dds", 22, 6, 0.9)
	end

	resize(model, (look.size or 1) * (1 + tier * 0.05))

	local gui = Instance.new("BillboardGui")
	gui.Name = "Tag"
	gui.Size = UDim2.fromScale(7, 2.4)
	gui.StudsOffsetWorldSpace = V(0, 6.4 * (look.size or 1), 0)
	gui.MaxDistance = 55
	gui.LightInfluence = 0
	gui.Parent = root
	local r = Config.rarities[pet.rarity]
	label(gui, "PetName", pet.name, UDim2.fromScale(1, 0.42), UDim2.fromScale(0, 0), hex(r.color))
	label(gui, "Tier", t.name, UDim2.fromScale(1, 0.29), UDim2.fromScale(0, 0.41), heat)
	label(gui, "Income", "$" .. Rules.short(Rules.petIncome({ id = petId, tier = tier })) .. "/s", UDim2.fromScale(1, 0.29), UDim2.fromScale(0, 0.7), Color3.new(1, 1, 1))
	return model
end

-- ---------------------------------------------------------------- world

local ROCK, ROCK_DARK, ROCK_LIGHT = hex("#4a4048"), hex("#352d35"), hex("#6b5d63")
local WOOD, METAL = hex("#8a5a35"), hex("#59606b")
Models.plotColors = { "#ff6b6b", "#ffa94d", "#ffe066", "#69db7c", "#38d9a9", "#4dabf7", "#9775fa", "#f783ac" }

local function buildPlot(parent: Instance, index: number)
	local plot = Instance.new("Model")
	plot.Name = tostring(index)
	plot:SetAttribute("Plot", index)
	local base = ANG(0, (index - 1) / Models.PLOTS * math.pi * 2, 0)
	-- at(x, y, r): a spot on this plot that faces the lava
	local function at(x: number, y: number, r: number): CFrame
		return base * CF(x, y, -r) * ANG(0, math.pi, 0)
	end
	local color = hex(Models.plotColors[index])
	local soft = color:Lerp(hex("#fff4e4"), 0.55)

	part(plot, { name = "Floor", size = V(44, 1, 54), cf = at(0, 0, 89), color = soft, collide = true })
	for _, x in { -1, 1 } do
		part(plot, { name = "Fence", size = V(1, 2.4, 54), cf = at(x * 21.6, 1.4, 89), color = color, collide = true })
		part(plot, { name = "Post", shape = "ball", size = V(2.4, 2.4, 2.4), cf = at(x * 21.6, 3.2, 62.5), color = color, material = Enum.Material.Neon })
	end
	part(plot, { name = "Fence", size = V(44, 2.4, 1), cf = at(0, 1.4, 116), color = color, collide = true })

	local spawnPart = part(plot, { name = "Spawn", size = V(6, 0.3, 6), cf = at(0, 0.6, 76), color = color, shadow = false })
	spawnPart.CanTouch = false
	local collect = part(plot, { name = "Collect", size = V(9, 0.4, 7), cf = at(-13, 0.7, 70), color = hex("#5fd06a"), material = Enum.Material.Neon, shadow = false })
	collect.CanTouch = true
	local cg = Instance.new("BillboardGui")
	cg.Name = "Bank"
	cg.Size = UDim2.fromScale(9, 3)
	cg.StudsOffsetWorldSpace = V(0, 4.5, 0)
	cg.MaxDistance = 90
	cg.LightInfluence = 0
	cg.Parent = collect
	label(cg, "Amount", "$0", UDim2.fromScale(1, 0.62), UDim2.fromScale(0, 0), hex("#b9ffbf"))
	label(cg, "Hint", "Step here to collect", UDim2.fromScale(1, 0.34), UDim2.fromScale(0, 0.64), Color3.new(1, 1, 1))

	local pads = Instance.new("Folder")
	pads.Name = "Pads"
	pads.Parent = plot
	for i = 1, Models.PADS do
		local col, row = (i - 1) % 5, (i - 1) // 5
		local pad = part(pads, { name = tostring(i), shape = "cylinder", size = V(0.4, 6.6, 6.6), cf = at((col - 2) * 8.2, 0.65, 86 + row * 10.5) * ANG(0, 0, RAD(90)), color = color:Lerp(hex("#2b2530"), 0.35), shadow = false })
		-- The part is a lying cylinder, so creatures should use this attribute instead of the part's CFrame.
		pad:SetAttribute("Stand", at((col - 2) * 8.2, 0.85, 86 + row * 10.5))
	end

	-- Where you stand to dip, and the shelf with the eggs next to it
	part(plot, { name = "Bridge", size = V(16, 1, 14), cf = at(0, 0, 55.5), color = WOOD, material = Enum.Material.WoodPlanks, collide = true })
	local station = part(plot, { name = "Station", size = V(8, 0.4, 6), cf = at(0, 0.65, 54), color = hex("#ff9a2e"), material = Enum.Material.Neon, shadow = false })
	station.CanTouch = true
	local stand = part(plot, { name = "EggStand", size = V(9, 2.6, 3), cf = at(13, 1.7, 68), color = WOOD, material = Enum.Material.WoodPlanks, collide = true })
	part(plot, { name = "Roof", size = V(10.5, 0.6, 5.5), cf = at(13, 8.6, 68), color = color, collide = false })
	for _, x in { -1, 1 } do
		part(plot, { name = "Pole", size = V(0.5, 7.5, 0.5), cf = at(13 + x * 4.6, 4.6, 69.4), color = WOOD, collide = true })
	end
	for i = 1, 3 do
		local e = Models.egg(Config.eggs[i].id)
		resize(e, 0.52)
		e:PivotTo(at(13 + (i - 2) * 2.8, 4.1, 68))
		e.Name = "ShelfEgg"
		e.Parent = plot
	end
	local sg = Instance.new("BillboardGui")
	sg.Name = "Title"
	sg.Size = UDim2.fromScale(9, 2.2)
	sg.StudsOffsetWorldSpace = V(0, 9, 0)
	sg.MaxDistance = 90
	sg.LightInfluence = 0
	sg.Parent = stand
	label(sg, "Text", "Buy eggs", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), hex("#ffe066"))

	-- Crane: the client hangs the rope and the egg below "Hook"
	local crane = Instance.new("Model")
	crane.Name = "Crane"
	crane.Parent = plot
	part(crane, { name = "Foot", size = V(5, 1.4, 5), cf = at(10.5, 1.1, 52), color = METAL, collide = true })
	part(crane, { name = "Tower", size = V(2, 13, 2), cf = at(10.5, 8, 52), color = color, collide = true })
	part(crane, { name = "Cabin", size = V(3.6, 3, 3.6), cf = at(10.5, 13.5, 52), color = METAL })
	local top = (base * CF(10.5, 15.6, -52)).Position
	local tip = (base * CF(0, Models.HOOK_Y + 1, -Models.HOOK_R)).Position
	part(crane, { name = "Arm", size = V(1.4, 1.4, (tip - top).Magnitude + 2), cf = CFrame.lookAt((top + tip) / 2, tip), color = color })
	part(crane, { name = "Weight", size = V(3, 2.6, 3), cf = CF(top + (top - tip).Unit * 4), color = ROCK_DARK })
	part(crane, { name = "Hook", shape = "ball", size = V(1.6, 1.6, 1.6), cf = at(0, Models.HOOK_Y, Models.HOOK_R), color = METAL })

	-- Big board at the back: whose plot is this?
	local sign = part(plot, { name = "Sign", size = V(24, 7, 1), cf = at(0, 9, 116.4) * ANG(0, 0, 0), color = hex("#2b2530"), collide = true })
	for _, x in { -1, 1 } do
		part(plot, { name = "Pole", size = V(1, 9, 1), cf = at(x * 10, 4.5, 116.8), color = WOOD, collide = true })
	end
	local surface = Instance.new("SurfaceGui")
	surface.Name = "Board"
	surface.Face = Enum.NormalId.Front
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = 30
	surface.LightInfluence = 0.2
	surface.Parent = sign
	label(surface, "Owner", "Free plot", UDim2.fromScale(0.94, 0.55), UDim2.fromScale(0.03, 0.06), color)
	label(surface, "Income", "", UDim2.fromScale(0.94, 0.3), UDim2.fromScale(0.03, 0.62), Color3.new(1, 1, 1))

	plot.Parent = parent
end

local function buildVolcano(parent: Instance)
	local v = Instance.new("Model")
	v.Name = "Volcano"
	local rng = Random.new(7)
	-- The lava: one big glowing disc. It has CanTouch, so the server can send swimmers home.
	local lava = part(v, { name = "Lava", shape = "cylinder", size = V(2, Models.PIT * 2 + 4, Models.PIT * 2 + 4), cf = CF(0, Models.LAVA_Y - 1, 0) * ANG(0, 0, RAD(90)), color = hex("#ff5a1f"), material = Enum.Material.Neon, shadow = false })
	lava.CanTouch = true
	for _ = 1, 26 do -- darker crust drifting on it
		local a, r = rng:NextNumber(0, 6.28), math.sqrt(rng:NextNumber()) * (Models.PIT - 5)
		local s = rng:NextNumber(3, 8)
		part(v, { name = "Crust", shape = "cylinder", size = V(0.3, s, s * rng:NextNumber(0.6, 1)), cf = CF(math.cos(a) * r, Models.LAVA_Y + 0.06, math.sin(a) * r) * ANG(0, a * 3, RAD(90)), color = hex("#5e2216"), material = Enum.Material.Basalt, shadow = false })
	end
	local glow = Instance.new("PointLight")
	glow.Color = hex("#ff7a2e")
	glow.Range = 60
	glow.Brightness = 3
	glow.Parent = lava

	-- Ragged rim. Lower in front of every station, so you can always see your egg.
	local n = 64
	for i = 0, n - 1 do
		local a = i / n * math.pi * 2
		local slice = a / (math.pi * 2) * Models.PLOTS
		local open = math.abs(slice - math.round(slice)) < 0.24
		local h = if open then 1.2 else rng:NextNumber(3, 7)
		local w = Models.PIT * 2 * math.pi / n + 1.6
		part(v, {
			name = "Rim",
			size = V(w, h + 9, rng:NextNumber(4.5, 6.5)),
			cf = ANG(0, a, 0) * CF(0, h - (h + 9) / 2, -(Models.PIT + 2)) * ANG(RAD(rng:NextNumber(-6, 6)), 0, RAD(if open then 0 else rng:NextNumber(-7, 7))),
			color = if i % 3 == 0 then ROCK_LIGHT elseif i % 3 == 1 then ROCK else ROCK_DARK,
			material = Enum.Material.Basalt,
			collide = true,
		})
	end
	-- Rocks and torches between the plots. Not part of "Volcano", because the server measures that to place eggs.
	local decor = Instance.new("Model")
	decor.Name = "Decor"
	for i = 1, Models.PLOTS do
		local a = (i - 0.5) / Models.PLOTS * math.pi * 2
		for k = 1, 5 do
			local r = 74 + k * 10 + rng:NextNumber(-3, 3)
			local s = rng:NextNumber(3, 5 + k)
			part(decor, { name = "Rock", size = V(s, s * rng:NextNumber(0.7, 1.5), s), cf = ANG(0, a + rng:NextNumber(-0.03, 0.03) * k / 2, 0) * CF(0, s * 0.3, -r) * ANG(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6), rng:NextNumber(-0.4, 0.4)), color = if k % 2 == 0 then ROCK else ROCK_LIGHT, material = Enum.Material.Basalt, collide = true })
		end
		local torch = ANG(0, a, 0) * CF(0, 0, -66)
		part(decor, { name = "TorchPole", size = V(0.8, 7, 0.8), cf = torch * CF(0, 3.5, 0), color = WOOD, collide = true })
		local flame = part(decor, { name = "Torch", shape = "ball", size = V(1.8, 1.8, 1.8), cf = torch * CF(0, 7.6, 0), color = hex("#ffb03a"), material = Enum.Material.Neon, shadow = false })
		sparkle(flame, hex("#ff9a2e"), "rbxasset://textures/particles/fire_main.dds", 12, 4, 2)
		local l = Instance.new("PointLight")
		l.Color = hex("#ffb066")
		l.Range = 26
		l.Brightness = 1.4
		l.Parent = flame
	end
	v.Parent = parent
	decor.Parent = parent
end

local function buildGround(parent: Instance)
	local ground = Instance.new("Model")
	ground.Name = "Ground"
	-- The flat top is a ring of blocks, because a hole in one part isn't possible without uploads.
	local n = 32
	local inner, outer = Models.PIT + 1, Models.EDGE + 6
	for i = 0, n - 1 do
		local a = i / n * math.pi * 2
		local mid = (inner + outer) / 2
		part(ground, {
			name = "Top",
			size = V(2 * math.pi * outer / n + 2, 8, outer - inner),
			cf = ANG(0, a, 0) * CF(0, -4.2 - (i % 2) * 0.05, -mid),
			color = hex("#5a4a4f"),
			material = Enum.Material.Basalt,
			collide = true,
		})
		-- The slope down to the sea, and an invisible wall so nobody falls
		part(ground, {
			name = "Slope",
			size = V(2 * math.pi * (outer + 60) / n + 4, 8, 150),
			cf = ANG(0, a, 0) * CF(0, -46, -(outer + 52)) * ANG(RAD(-37), 0, 0),
			color = if i % 2 == 0 then ROCK else ROCK_DARK,
			material = Enum.Material.Basalt,
		})
		part(ground, { name = "Wall", size = V(2 * math.pi * Models.EDGE / n + 2, 80, 2), cf = ANG(0, a, 0) * CF(0, 40, -Models.EDGE), color = ROCK, transparency = 1, collide = true, shadow = false })
	end
	part(ground, { name = "Sea", size = V(2000, 2, 2000), cf = CF(0, -86, 0), color = hex("#1f6f9e"), material = Enum.Material.Glass, shadow = false })
	ground.Parent = parent
end

-- Builds Workspace.World. Call it once, on the server.
function Models.buildWorld(): Model
	local world = Instance.new("Model")
	world.Name = "World"
	buildGround(world)
	buildVolcano(world)
	local plots = Instance.new("Folder")
	plots.Name = "Plots"
	plots.Parent = world
	for i = 1, Models.PLOTS do
		buildPlot(plots, i)
	end
	return world
end

-- Warm evening light. Works on the server and the client.
function Models.setupLighting()
	local L = game:GetService("Lighting")
	L.ClockTime = 17.4
	L.Brightness = 2.4
	L.Ambient = hex("#6b5570")
	L.OutdoorAmbient = hex("#8a7690")
	L.EnvironmentDiffuseScale = 0.6
	L.EnvironmentSpecularScale = 0.4
	if not L:FindFirstChild("GameAtmosphere") then
		local atmosphere = Instance.new("Atmosphere")
		atmosphere.Name = "GameAtmosphere"
		atmosphere.Density = 0.28
		atmosphere.Color = hex("#ffc9a3")
		atmosphere.Decay = hex("#7a4a6b")
		atmosphere.Haze = 1.4
		atmosphere.Parent = L
		local bloom = Instance.new("BloomEffect")
		bloom.Intensity = 0.55
		bloom.Size = 22
		bloom.Threshold = 1.3
		bloom.Parent = L
	end
end

return Models
