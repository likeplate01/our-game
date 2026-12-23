--!strict
-- OWNER: Agent 2. Draws every egg that hangs over the lava, for all players, from the server's "Dip" events.
-- It only draws. Heat, cracks and hatching are decided by the server.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Models = require(Shared:WaitForChild("Models")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Kit = require("./Kit")
local Sounds = require("./Sounds")

export type Surge = { at: number, len: number, from: number, hit: boolean, beeps: number }
export type Show = {
	userId: number, egg: string, plot: Model, base: CFrame, model: Model, shell: BasePart, rope: BasePart, ring: BasePart,
	light: PointLight, fire: ParticleEmitter, shellColor: Color3, down: boolean, y: number, turn: number, shake: number, glow: number,
	heat: number, heatRate: number, tier: number, cracks: number, maxCracks: number, sink: number, lift: number, surge: Surge?, ending: number?,
}

local Dips = {
	shows = {} :: { [number]: Show },
	shake = 0, -- camera shake, read by the main script
}
local me = Players.LocalPlayer
local folder = Instance.new("Folder")
folder.Name = "DipEffects"
folder.Parent = workspace

-- Things that fly away: { part, velocity, spin, dies }
type Bit = { part: BasePart, velocity: Vector3, spin: Vector3, dies: number, life: number }
local bits: { Bit } = {}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function block(props: { [string]: any }): any
	local all: { [string]: any } = { Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false, Material = Enum.Material.SmoothPlastic }
	for k, v in props do
		all[k] = v
	end
	return Kit.new("Part", folder, all)
end

function Dips.confetti(at: Vector3, colors: { Color3 }, count: number, power: number, glowing: boolean?)
	for i = 1, count do
		local s = 0.3 + math.random() * 0.6
		local part = block({
			Size = Vector3.new(s, s, s * 0.4), CFrame = CFrame.new(at), Color = colors[i % #colors + 1],
			Material = if glowing then Enum.Material.Neon else Enum.Material.SmoothPlastic,
		})
		local a, up = math.random() * math.pi * 2, 0.5 + math.random()
		local life = 0.9 + math.random() * 0.8
		table.insert(bits, {
			part = part, velocity = Vector3.new(math.cos(a) * (0.3 + math.random() * 0.7), up, math.sin(a) * (0.3 + math.random() * 0.7)) * power,
			spin = Vector3.new(math.random() * 14, math.random() * 14, 0), dies = life, life = life,
		})
	end
end

local function flash(at: Vector3, color: Color3, size: number)
	local ball = block({ Shape = Enum.PartType.Ball, Size = Vector3.new(2, 2, 2), CFrame = CFrame.new(at), Color = color, Material = Enum.Material.Neon, Transparency = 0.2 })
	Kit.tween(ball, 0.35, { Size = Vector3.new(size, size, size), Transparency = 1 })
	task.delay(0.4, function()
		ball:Destroy()
	end)
end

local function remove(show: Show)
	show.model:Destroy()
	show.rope:Destroy()
	show.ring:Destroy()
	if Dips.shows[show.userId] == show then
		Dips.shows[show.userId] = nil
	end
	if show.userId == me.UserId then
		Sounds.sizzle(false, 0)
	end
end

local function findPlot(info: any): Model?
	local world = workspace:FindFirstChild("World")
	local plots = world and world:FindFirstChild("Plots")
	return plots and plots:FindFirstChild(tostring(info.plot)) :: any
end

-- A zigzag of dark splinters on the shell. Every crack sits on another side, the first one faces the camera.
local function drawCrack(show: Show, index: number)
	local cf, size = show.shell.CFrame, show.shell.Size
	local side = CFrame.Angles(0, (index - 1) * 1.15, 0)
	local last: Vector3? = nil
	for i = 0, 5 do
		local up = 1.5 - i * 0.55
		local r = math.sqrt(math.max(0, 1 - (up / (size.Y / 2)) ^ 2)) * size.X / 2 + 0.04
		local x = (if i % 2 == 0 then 0.35 else -0.35) + (index % 2) * 0.2
		local p = side * Vector3.new(x, up, math.sqrt(math.max(0.01, r * r - x * x)))
		if last then
			local a, b = last :: Vector3, p
			Kit.new("Part", show.model, {
				Name = "Crack", Anchored = true, CanCollide = false, CanTouch = false, CanQuery = false, CastShadow = false,
				Size = Vector3.new(0.2, 0.2, (a - b).Magnitude + 0.1), CFrame = cf * CFrame.lookAt((a + b) / 2, b), Color = Kit.hex("#ff4a1c"), Material = Enum.Material.Neon,
			})
		end
		last = p
	end
end

function Dips.start(info: any)
	local plot = findPlot(info)
	if not plot then
		return
	end
	local old = Dips.shows[info.userId]
	if old then
		remove(old)
	end
	local base = CFrame.Angles(0, ((plot:GetAttribute("Plot") :: number) - 1) / Models.PLOTS * math.pi * 2, 0) * CFrame.new(0, 0, -Models.HOOK_R) * CFrame.Angles(0, math.pi, 0)
	local model = Models.egg(info.egg)
	local shell = model.PrimaryPart
	model:PivotTo(base * CFrame.new(0, Models.HOOK_Y - 4, 0) * CFrame.Angles(0, math.pi, 0))
	model.Parent = folder
	local show: Show = {
		userId = info.userId, egg = info.egg, plot = plot, base = base, model = model, shell = shell, shellColor = shell.Color,
		rope = block({ Name = "Rope", Size = Vector3.new(0.25, 1, 0.25), Color = Kit.hex("#2b2530") }),
		ring = block({ Name = "Ring", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, 1, 1), Color = Kit.hex("#fff0a0"), Material = Enum.Material.Neon, Transparency = 1 }),
		light = Kit.new("PointLight", shell, { Range = 0, Brightness = 2, Color = Kit.hex("#ff8a2b") }),
		fire = Kit.new("ParticleEmitter", shell, {
			Texture = "rbxasset://textures/particles/fire_main.dds", Color = ColorSequence.new(Kit.hex("#ff9a3c")), LightEmission = 0.8, Rate = 0,
			Lifetime = NumberRange.new(0.3, 0.7), Speed = NumberRange.new(3, 6), EmissionDirection = Enum.NormalId.Top, SpreadAngle = Vector2.new(30, 30),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.2), NumberSequenceKeypoint.new(1, 0) }),
		}),
		down = info.down == true, y = Models.HOOK_Y - 4, turn = 0, shake = 0, glow = 0,
		heat = info.heat or 0, heatRate = info.heatRate or 1, tier = info.tier or 0, cracks = 0, maxCracks = info.maxCracks or 3,
		sink = info.sink or 0.12, lift = info.lift or 0.25, surge = nil, ending = nil,
	}
	Dips.shows[info.userId] = show
	for i = 1, info.cracks or 0 do
		show.cracks = i
		drawCrack(show, i)
	end
end

function Dips.setDown(show: Show, down: boolean)
	if show.down == down or show.ending then
		return
	end
	show.down = down
	if show.userId == me.UserId then
		if down then
			Sounds.dip()
		else
			Sounds.lift()
		end
	end
end

function Dips.boom(show: Show, info: any)
	local at = show.shell.CFrame.Position
	local mine = info.userId == me.UserId
	flash(at, Kit.hex("#fff0a0"), 34)
	Dips.confetti(at, { show.shellColor, Kit.hex("#ff5a1f"), Kit.hex("#3a2020"), Kit.hex("#ffb03a") }, 34, 34)
	if mine then
		Dips.shake = 1
		Sounds.boom()
	else
		Sounds.farBoom()
	end
	remove(show)
end

-- The egg rattles, bursts, and the creature floats where the egg was
function Dips.hatched(show: Show, info: any)
	local mine = info.userId == me.UserId
	show.ending = now() + 0.55
	show.down = false
	show.surge = nil
	if mine then
		Sounds.sizzle(false, 0)
		task.spawn(function()
			for _ = 1, 4 do
				Sounds.rattle()
				task.wait(0.13)
			end
		end)
	end
	task.delay(0.55, function()
		local at = show.shell.CFrame.Position
		local pet = Models.pet(info.pet, info.tier)
		local tier = Rules.tier(info.tier)
		flash(at, Kit.hex(tier.color), 20)
		Dips.confetti(at, { show.shellColor, Kit.hex(tier.color), Kit.colors.white, Kit.colors.gold }, if mine then 30 else 14, 26, info.tier >= 3)
		local base = show.base
		remove(show)
		pet.Parent = folder
		local born = os.clock()
		while os.clock() - born < 2.6 do
			local t = os.clock() - born
			pet:PivotTo(base * CFrame.new(0, 3 + math.sin(t * 3) * 0.4 + t * 0.6, 0) * CFrame.Angles(0, t * 3.2, 0))
			task.wait()
		end
		pet:Destroy()
	end)
end

function Dips.event(info: any)
	if info.phase == "start" then
		Dips.start(info)
		return
	end
	local show = Dips.shows[info.userId]
	if not show or show.ending then
		return
	end
	local mine = info.userId == me.UserId
	if info.phase == "down" or info.phase == "up" then
		if not mine then -- my own egg already moved the moment I pressed
			Dips.setDown(show, info.phase == "down")
		end
	elseif info.phase == "surge" then
		show.surge = { at = info.at, len = info.len, from = info.warnAt or now(), hit = false, beeps = 0 }
	elseif info.phase == "crack" then
		show.cracks = info.cracks
		drawCrack(show, info.cracks)
		show.shake = 1
		Dips.confetti(show.shell.CFrame.Position, { show.shellColor, Kit.hex("#ff5a1f") }, 8, 16)
		if mine then
			Dips.shake = 0.5
			Sounds.crack()
		end
	elseif info.phase == "tier" then
		show.tier = info.tier
		show.heat = math.max(show.heat, Rules.tier(info.tier).at)
		show.glow = 1
		if mine then
			Sounds.tier(info.tier)
		end
	elseif info.phase == "boom" then
		Dips.boom(show, info)
	elseif info.phase == "hatched" then
		Dips.hatched(show, info)
	elseif info.phase == "gone" then
		remove(show)
	end
end

local function approach(from: number, to: number, step: number): number
	return if from < to then math.min(to, from + step) else math.max(to, from - step)
end

local UP, OUT, DEEP = Models.EGG_UP_Y, Models.EGG_OUT_Y, Models.EGG_DOWN_Y
local function stepShow(show: Show, dt: number)
	local mine = show.userId == me.UserId
	local t = now()

	-- Height. The egg touches the lava after `sink` seconds and has left it after `lift` seconds, exactly like the server counts.
	if show.y > UP + 0.01 and not show.down and not show.ending then
		show.y = approach(show.y, UP, dt * 26)
	elseif show.down then
		show.y = approach(show.y, DEEP, dt * (if show.y > OUT then (UP - OUT) / show.sink else 14))
	else
		local goal = if show.ending then 4 else UP
		show.y = approach(show.y, goal, dt * (if show.y < OUT then (OUT - DEEP) / show.lift else 22))
	end
	local inLava = show.y < OUT - 0.01
	if inLava then
		local before = Rules.tierForHeat(show.heat)
		show.heat += dt * show.heatRate
		if Rules.tierForHeat(show.heat) > before and show.tier <= before then
			show.heat = Rules.tier(before + 1).at - 0.001 -- wait for the server to confirm the next tier
		end
	end
	if mine then
		Sounds.sizzle(inLava, show.tier)
	end

	show.shake = math.max(0, show.shake - dt * 2.2)
	show.glow = math.max(0, show.glow - dt * 1.6)
	show.turn += dt * (if inLava then 0.4 else 0.9)

	-- The surge: a white-hot ring closes in on the egg, then the lava jumps
	local surge = show.surge
	if surge and t >= surge.from then
		local left = surge.at - t
		if left > 0 then
			local progress = 1 - left / math.max(0.05, surge.at - surge.from)
			local d = 26 - 18 * progress
			show.ring.Size = Vector3.new(0.3, d, d)
			show.ring.Transparency = 0.75 - 0.5 * progress
			show.ring.Color = Kit.hex("#ff9a2e"):Lerp(Kit.hex("#fffbe0"), progress)
			if mine and progress * 5 > surge.beeps then
				surge.beeps += 1
				Sounds.warn(surge.beeps)
			end
		elseif t < surge.at + surge.len then
			if not surge.hit then
				surge.hit = true
				local at = (show.base * CFrame.new(0, Models.LAVA_Y, 0)).Position
				Dips.confetti(at, { Kit.hex("#fff0a0"), Kit.hex("#ff9a2e"), Kit.hex("#ff5a1f") }, if mine then 16 else 6, 17, true)
				if mine then
					Sounds.surge()
					Dips.shake = math.max(Dips.shake, 0.3)
				end
			end
			show.ring.Size = Vector3.new(1.6, 13, 13)
			show.ring.Transparency = 0.1
			show.ring.Color = Kit.hex("#fffbe0")
			if inLava then
				show.shake = 1
			end
		else
			show.surge = nil
			show.ring.Transparency = 1
			if mine and not inLava then
				Sounds.dodge()
			end
		end
	else
		show.ring.Transparency = 1
	end
	show.ring.CFrame = show.base * CFrame.new(0, Models.LAVA_Y + 0.1, 0) * CFrame.Angles(0, 0, math.rad(90))

	local rattle = if show.ending then 1 else show.shake
	local wobble = CFrame.Angles(math.sin(t * 60) * 0.13 * rattle, 0, math.cos(t * 51) * 0.16 * rattle)
	show.model:PivotTo(show.base * CFrame.new(math.sin(t * 70) * 0.2 * rattle, show.y, 0) * wobble * CFrame.Angles(0, math.sin(show.turn) * 0.5, 0))
	local length = Models.HOOK_Y - show.y - 1.8
	show.rope.Size = Vector3.new(0.25, length, 0.25)
	show.rope.CFrame = show.base * CFrame.new(0, show.y + 1.8 + length / 2, 0)

	-- Colour: the shell takes on the colour of its heat, from Glowing on it really glows
	local tier = Rules.tier(show.tier)
	local hot = Kit.hex(tier.color):Lerp(Kit.hex(Rules.tier(show.tier + 1).color), Rules.tierProgress(show.heat))
	local amount = math.min(0.8, show.heat / 9)
	show.shell.Color = show.shellColor:Lerp(hot, amount):Lerp(Kit.colors.white, show.glow * 0.7)
	show.shell.Material = if show.tier >= 3 then Enum.Material.Neon else Enum.Material.SmoothPlastic
	show.light.Range = 6 + show.tier * 4
	show.light.Color = hot
	show.fire.Rate = if show.tier >= 2 then show.tier * 7 else 0
end

function Dips.step(dt: number)
	for _, show in Dips.shows do
		stepShow(show, dt)
	end
	for i = #bits, 1, -1 do
		local b = bits[i]
		b.dies -= dt
		if b.dies <= 0 then
			b.part:Destroy()
			bits[i] = bits[#bits]
			bits[#bits] = nil
		else
			b.velocity += Vector3.new(0, -60 * dt, 0)
			b.part.CFrame = b.part.CFrame * CFrame.Angles(b.spin.X * dt, b.spin.Y * dt, 0) + b.velocity * dt
			b.part.Transparency = 1 - math.min(1, b.dies / b.life * 2)
		end
	end
	Dips.shake = math.max(0, Dips.shake - dt * 1.8)
end

function Dips.mine(): Show?
	return Dips.shows[me.UserId]
end

return Dips
