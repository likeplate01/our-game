--!strict
-- OWNER: Agent 2. Connects everything on the player's side: messages from the server, input, camera, and the frame loop.
if not game:IsLoaded() then
	game.Loaded:Wait() -- first of all, so every file and the whole world is here
end
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Net = require(Shared:WaitForChild("Net")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Models = require(Shared:WaitForChild("Models")) :: any
local Kit = require("./Kit")
local Sounds = require("./Sounds")
local Dips = require("./Dips")
local Hud = require("./Hud")
local Panels = require("./Panels")
local Ambient = require("./Ambient")

local me = Players.LocalPlayer
local state: any = nil
local holding = false

local function now(): number
	return workspace:GetServerTimeNow()
end
local function send(name: string, ...: any)
	Net.event(name):FireServer(...)
end

---------------------------------------------------------------- coins between two messages from the server

local function growth(): number
	return state.income * math.max(0, now() - state.at)
end
local function coins(): number
	return if not state then 0 elseif state.passes.autocollect then state.coins + growth() else state.coins
end
local function bank(): number
	return if not state then 0 elseif state.passes.autocollect then state.bank else state.bank + growth()
end

---------------------------------------------------------------- dipping

local function hold(down: boolean)
	local show = Dips.mine()
	if down and (not show or show.ending) then
		return
	end
	if holding ~= down then
		holding = down
		send("Hold", down, now())
		if show then
			Dips.setDown(show, down)
		end
	end
end
local function hatch()
	local show = Dips.mine()
	if show and not show.ending then
		send("Hatch")
	end
end

---------------------------------------------------------------- screen

local screen = Kit.new("ScreenGui", me:WaitForChild("PlayerGui"), {
	Name = "Game", ResetOnSpawn = false, IgnoreGuiInset = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 5,
})
local root = Kit.frame(screen, { name = "Root", size = UDim2.fromScale(1, 1) })
local scale = Kit.new("UIScale", root, {})
local function fit()
	local size = screen.AbsoluteSize
	if size.X > 0 and size.Y > 0 then
		-- Everything is designed for at least 1100 x 560
		local s = math.clamp(math.min(size.X / 1100, size.Y / 560), 0.4, 1.35)
		scale.Scale = s
		root.Size = UDim2.fromScale(1 / s, 1 / s)
	end
end
screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
fit()

local actions = {
	send = send, hold = hold, hatch = hatch, coins = coins, bank = bank,
	open = function(name: string)
		Panels.open(name)
	end,
	toast = function(text: string, kind: string)
		Hud.toast(text, kind)
	end,
	panelChanged = function(open: boolean)
		Hud.setPanelOpen(open)
	end,
	toggleSound = function(): boolean
		Sounds.setMuted(not Sounds.muted)
		return not Sounds.muted
	end,
}
Hud.build(root, actions :: any)
Panels.build(root, actions)

---------------------------------------------------------------- camera and walking while dipping

local controls: any = nil
task.spawn(function()
	local ok, result = pcall(function()
		return (require(me:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule")) :: any):GetControls()
	end)
	controls = if ok then result else nil
end)

local cameraOn = false
local cameraFrom = CFrame.new()
local cameraSince = 0
local function setDipMode(on: boolean)
	if cameraOn == on then
		return
	end
	cameraOn = on
	local camera = workspace.CurrentCamera
	if on then
		Panels.close()
		cameraFrom = camera.CFrame
		cameraSince = os.clock()
		camera.CameraType = Enum.CameraType.Scriptable
		local show = Dips.mine()
		local character = me.Character
		local station = show and show.plot:FindFirstChild("Station") :: any
		if character and station then
			character:PivotTo(station.CFrame + Vector3.new(0, 3.4, 0)) -- stand at the crane, so others see who is dipping
		end
		if controls then
			controls:Disable()
		end
	else
		holding = false
		camera.CameraType = Enum.CameraType.Custom
		if controls then
			controls:Enable()
		end
	end
	GuiService.TouchControlsEnabled = not on -- the joystick would sit where the thumb holds
end

local function stepCamera()
	local show = Dips.mine()
	setDipMode(show ~= nil)
	if show then
		workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable -- Roblox resets it when a character respawns
		local a = show.base * Vector3.new(0, 9.5, 18.5)
		local b = show.base * Vector3.new(0, -2.6, 0)
		local to = CFrame.lookAt(a, b)
		local t = math.clamp((os.clock() - cameraSince) / 0.45, 0, 1)
		t = 1 - (1 - t) ^ 3
		local s = Dips.shake
		local c = os.clock()
		workspace.CurrentCamera.CFrame = cameraFrom:Lerp(to, t) * CFrame.new(math.sin(c * 71) * s * 0.8, math.cos(c * 83) * s * 0.8, 0)
	end
end

---------------------------------------------------------------- messages from the server

local lastCollect = 0
Net.event("State").OnClientEvent:Connect(function(new: any)
	local old = state
	state = new
	if old and new.coins > old.coins and new.earned > old.earned and new.bank < old.bank + old.income * math.max(0, new.at - old.at) - 0.5 then
		local amount = new.coins - old.coins
		if amount > new.income * 1.5 or os.clock() - lastCollect > 3 then
			lastCollect = os.clock()
			Sounds.coins()
			Hud.toast("+$" .. Rules.short(amount), "coins")
			Ambient.collected(amount, new.income)
		end
	end
	Ambient.setPlot(new.plot)
	Hud.setState(new)
	Panels.setState(new)
end)

Net.event("Dip").OnClientEvent:Connect(function(info: any)
	local mine = info.userId == me.UserId
	if mine and info.phase == "start" then
		holding = false
	end
	Dips.event(info)
	if mine and info.phase == "hatched" then
		task.delay(0.6, Hud.showHatch, info)
	end
end)

Net.event("Toast").OnClientEvent:Connect(function(text: string, kind: string)
	Hud.toast(text, kind)
end)
Net.event("Eruption").OnClientEvent:Connect(function(info: any)
	Hud.eruption(info)
	Ambient.eruption(info)
end)

local function welcomeBack()
	local amount = me:GetAttribute("OfflineCoins")
	if type(amount) == "number" and amount >= 1 then
		me:SetAttribute("OfflineCoins", nil)
		task.delay(1.5, Hud.showWelcomeBack, amount)
	end
end
me:GetAttributeChangedSignal("OfflineCoins"):Connect(welcomeBack)

---------------------------------------------------------------- keyboard and gamepad

local HOLD: { [Enum.KeyCode]: boolean } = { [Enum.KeyCode.Space] = true, [Enum.KeyCode.ButtonA] = true, [Enum.KeyCode.ButtonR2] = true }
local TAP: { [Enum.KeyCode]: boolean } = { [Enum.KeyCode.E] = true, [Enum.KeyCode.ButtonX] = true }
UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
	if UserInputService:GetFocusedTextBox() then
		return
	elseif HOLD[input.KeyCode] then
		hold(true)
	elseif TAP[input.KeyCode] and not processed then -- processed: someone is typing in the chat
		if Dips.mine() then
			hatch()
		elseif not Panels.current() then
			Hud.primary()
		end
	end
end)
UserInputService.InputEnded:Connect(function(input: InputObject)
	if HOLD[input.KeyCode] then
		hold(false)
	end
end)
UserInputService.WindowFocusReleased:Connect(function()
	hold(false)
end)

---------------------------------------------------------------- go

Models.setupLighting()
Ambient.build()
Sounds.startMusic()
welcomeBack()

-- Walking up to my own egg stand opens the egg window, once per visit
local atStand = false
local function visitStand()
	local character = me.Character
	local plots = workspace:FindFirstChild("World") and (workspace :: any).World.Plots
	local plot = state and plots and plots:FindFirstChild(tostring(state.plot))
	if character and plot then
		local near = (character:GetPivot().Position - plot.EggStand.CFrame.Position).Magnitude < 8
		if near and not atStand and not Panels.current() and not Dips.mine() and not state.held then
			Panels.open("eggs")
		end
		atStand = near
	end
end

local slow = 0
RunService.RenderStepped:Connect(function(dt: number)
	Dips.step(dt)
	stepCamera()
	Hud.step(dt)
	if Ambient.step(dt, state) then
		Hud.toast("Too hot! Eggs only.", "error")
	end
	slow += dt
	if slow > 0.1 then
		slow = 0
		visitStand()
		Panels.step()
		Ambient.setBank("$" .. Rules.short(math.floor(bank())))
	end
end)
send("Ready")
