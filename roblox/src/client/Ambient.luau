--!strict
-- OWNER: Agent 2. Makes the world feel alive: hopping creatures, drifting lava, signs, coins, eruptions, golden VIP cranes.
-- All of it only happens on this player's screen.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Models = require(Shared:WaitForChild("Models")) :: any
local Kit = require("./Kit")
local Dips = require("./Dips")

local Ambient = {}
local me = Players.LocalPlayer
local world: any = nil
local crusts: { { part: BasePart, angle: number, radius: number, speed: number, turn: CFrame } } = {}
type Hopper = { model: Model, home: CFrame, phase: number, income: number, plot: number }
local hoppers: { Hopper } = {}
local myPlot = 0
local lastScan, lastCoin = 0, 0
local column: BasePart? = nil
local eruptUntil = 0

local function plot(index: number): any
	return world.Plots:FindFirstChild(tostring(index))
end

local function rootPart(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: any
end

function Ambient.build()
	local found: any = workspace:WaitForChild("World")
	found:WaitForChild("Plots")
	local volcano: any = found:WaitForChild("Volcano")
	world = found
	for _, p in volcano:GetChildren() do
		if p.Name == "Crust" then
			local at = p.CFrame.Position
			table.insert(crusts, { part = p, angle = math.atan2(at.Z, at.X), radius = Vector3.new(at.X, 0, at.Z).Magnitude, speed = 0.02 + math.random() * 0.05, turn = p.CFrame - at })
		end
	end
end

function Ambient.setPlot(index: number)
	myPlot = index
	for i = 1, Models.PLOTS do
		local p = plot(i)
		local gui = p and p:FindFirstChild("Collect") and p.Collect:FindFirstChild("Bank")
		if gui then
			gui.Enabled = i == index -- other players' coins are none of my business
		end
	end
end

local gold = Kit.hex("#ffcf3a")
local function paintVip(p: any, index: number)
	local owner = Players:GetPlayerByUserId(p:GetAttribute("Owner") or 0)
	local vip = owner ~= nil and owner:GetAttribute("VIP") == true
	if p:GetAttribute("Golden") ~= vip then
		p:SetAttribute("Golden", vip)
		local normal = Kit.hex(Models.plotColors[index])
		for _, name in { "Tower", "Arm" } do
			local part = p.Crane:FindFirstChild(name)
			if part then
				part.Color = if vip then gold else normal
				part.Material = if vip then Enum.Material.Neon else Enum.Material.SmoothPlastic
			end
		end
		local label = p.Sign:FindFirstChildWhichIsA("TextLabel", true)
		if label then
			label.TextColor3 = if vip then gold else normal
		end
	end
	local root = owner and rootPart(owner)
	if vip and root and not root:FindFirstChild("VipTrail") then
		Kit.new("ParticleEmitter", root, {
			Name = "VipTrail", Texture = "rbxasset://textures/particles/sparkles_main.dds", Color = ColorSequence.new(gold), LightEmission = 1, Rate = 10,
			Lifetime = NumberRange.new(0.6, 1.2), Speed = NumberRange.new(0.5, 1.5), Size = NumberSequence.new(0.5), SpreadAngle = Vector2.new(180, 180),
		})
	end
end

-- Every half second: which creatures stand where, and who is a VIP?
local function scan()
	hoppers = {}
	for i = 1, Models.PLOTS do
		local p = plot(i)
		if p then
			for _, m in p:GetChildren() do
				local pet = m:GetAttribute("Pet")
				if pet and m:IsA("Model") then
					local home = m:GetAttribute("Home") -- where the server put it, before I made it hop
					if not home then
						home = m:GetPivot()
						m:SetAttribute("Home", home)
					end
					local earns = Rules.petIncome({ id = pet, tier = m:GetAttribute("Tier") or 0 })
					table.insert(hoppers, { model = m, home = home, phase = (#hoppers * 0.7) % 3, income = earns, plot = i })
				end
			end
			paintVip(p, i)
		end
	end
end

-- A little "+$5" that floats up from one of my creatures
local function coinPop(state: any)
	local mine: { Hopper } = {}
	for _, h in hoppers do
		if h.plot == myPlot and h.income > 0 and h.model.Parent then
			table.insert(mine, h)
		end
	end
	if #mine == 0 then
		return
	end
	local h = mine[math.random(1, #mine)]
	local root = h.model.PrimaryPart
	if not root then
		return
	end
	local gui = Kit.new("BillboardGui", root, { Size = UDim2.fromScale(5, 1.6), StudsOffsetWorldSpace = Vector3.new(0, 4, 0), MaxDistance = 80, LightInfluence = 0, AlwaysOnTop = true })
	local text = Kit.text(gui, { text = "+$" .. Rules.short(h.income * Rules.multiplier(state)), size = UDim2.fromScale(1, 1), textColor = Kit.colors.gold })
	text.TextScaled = true
	Kit.tween(gui, 1.1, { StudsOffsetWorldSpace = Vector3.new(0, 8, 0) })
	Kit.tween(text, 1.1, { TextTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	task.delay(1.2, function()
		gui:Destroy()
	end)
end

function Ambient.collected(amount: number, income: number)
	local p = plot(myPlot)
	if p then
		local count = math.clamp(math.floor(amount / math.max(1, income)), 5, 24)
		Dips.confetti(p.Collect.CFrame.Position + Vector3.new(0, 1, 0), { gold, Kit.hex("#ffe27a"), Kit.hex("#e09a1c") }, count, 22, true)
	end
end

function Ambient.eruption(info: any)
	if info.phase == "start" then
		eruptUntil = info.untilTime
		if column then
			(column :: BasePart):Destroy()
		end
		column = Kit.new("Part", workspace, {
			Name = "LavaColumn", Shape = Enum.PartType.Cylinder, Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false,
			Material = Enum.Material.Neon, Color = Kit.hex("#ff7a2e"), Size = Vector3.new(4, 14, 14), CFrame = CFrame.new(0, Models.LAVA_Y, 0) * CFrame.Angles(0, 0, math.rad(90)),
		})
	elseif info.phase == "end" and column then
		(column :: BasePart):Destroy()
		column = nil
	end
end

local slow = 0
-- Returns true when I fell into the lava
function Ambient.step(dt: number, state: any): boolean
	if not world then
		return false
	end
	local t = os.clock()
	for _, c in crusts do
		c.angle += c.speed * dt
		c.part.CFrame = CFrame.new(math.cos(c.angle) * c.radius, c.part.CFrame.Position.Y, math.sin(c.angle) * c.radius) * CFrame.Angles(0, -c.angle, 0) * c.turn
	end

	if column then
		local left = eruptUntil - workspace:GetServerTimeNow()
		if left <= 0 then
			(column :: BasePart):Destroy()
			column = nil
		else
			local h = 60 * math.clamp((25 - left) * 2, 0.1, 1) * math.clamp(left / 2, 0.05, 1) + math.sin(t * 9) * 3
			local wide = 12 + math.sin(t * 13) * 1.5;
			(column :: BasePart).Size = Vector3.new(h, wide, wide);
			(column :: BasePart).CFrame = CFrame.new(0, Models.LAVA_Y + h / 2, 0) * CFrame.Angles(0, 0, math.rad(90))
			if math.random() < dt * 14 then
				Dips.confetti(Vector3.new(0, h * 0.9, 0), { Kit.hex("#ff9a2e"), Kit.hex("#ff5a1f"), Kit.hex("#fff0a0") }, 5, 55, true)
			end
		end
	end

	if t - lastScan > 0.5 then
		lastScan = t
		scan()
	end

	-- Creatures hop. Only close ones, 20 times per second, so weak phones keep up.
	slow += dt
	if slow >= 0.05 then
		slow = 0
		local camera = workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else Vector3.zero
		local moved = 0
		for _, h in hoppers do
			if moved < 26 and h.model.Parent and (h.home.Position - eye).Magnitude < 85 then
				moved += 1
				local beat = (t * 1.4 + h.phase) % 3
				local up = if beat < 1 then math.sin(beat * math.pi) else 0
				h.model:PivotTo(h.home * CFrame.new(0, up * 1.1, 0) * CFrame.Angles(0, math.sin(t * 0.7 + h.phase * 2) * 0.35, 0))
			end
		end
	end

	-- My own pad and my own mistakes
	if state and myPlot > 0 then
		if t - lastCoin > 1.4 then
			lastCoin = t
			coinPop(state)
		end
		local root = rootPart(me)
		if root then
			local at = root.CFrame.Position
			if at.Y < -2 and Vector3.new(at.X, 0, at.Z).Magnitude < Models.PIT + 4 then
				Dips.confetti(at, { Kit.hex("#ff9a2e"), Kit.hex("#fff0a0") }, 12, 24, true)
				root.AssemblyLinearVelocity = Vector3.zero;
				(me.Character :: Model):PivotTo(plot(myPlot).Spawn.CFrame + Vector3.new(0, 4, 0))
				return true
			end
		end
	end
	return false
end

function Ambient.setBank(text: string)
	local p = world and plot(myPlot)
	local label = p and p:FindFirstChild("Collect") and p.Collect:FindFirstChild("Bank") and p.Collect.Bank:FindFirstChild("Amount")
	if label and label.Text ~= text then
		label.Text = text
	end
end

return Ambient
