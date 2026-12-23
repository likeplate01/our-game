-- OWNER: Agent 2. A fake player with a real screen: runs the real client code on top of Agent 1's tests/studio.luau, connected
-- to the real server code. Buttons can be pressed by name, and snapshot() writes down everything that's visible.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local studio = require("./studio")
local Player = { studio = studio, sounds = {} :: any }
local property, method, eventOf = roblox.implementProperty, roblox.implementMethod, studio.eventOf
local CFrame, Vector2 = roblox.CFrame, roblox.Vector2
local none = function() end

for _, name in { "Activated", "InputBegan", "InputEnded" } do
	property("GuiObject", name, function(self) return eventOf(self, name) end, none)
end
property("GuiButton", "Activated", function(self) return eventOf(self, "Activated") end, none)
property("RemoteEvent", "OnClientEvent", function(self) return eventOf(self, "OnClientEvent") end, none)
method("Instance", "GetPropertyChangedSignal", function(self, name) return eventOf(self, "Changed" .. name) end)
method("Instance", "GetAttributeChangedSignal", function(self, name) return eventOf(self, "Attribute" .. name) end)
Player.screen = Vector2.new(1280, 720)

method("Sound", "Play", function(self)
	table.insert(Player.sounds, { file = string.match(self.SoundId, "[^/]+$"), speed = self.PlaybackSpeed, volume = self.Volume, time = studio.time })
end)
method("Sound", "Stop", none)

-- studio.luau forgets the limits of Random:NextNumber(min, max), and then the volcano gets no rim
studio.env.Random = { new = function()
	return {
		NextNumber = function(_, a, b) return (a or 0) + math.random() * ((b or 1) - (a or 0)) end,
		NextInteger = function(_, a, b) return math.random(a, b) end,
	}
end }

function Player.join(name, userId)
	local signal = studio.signal
	local render = signal()
	local input = { InputBegan = signal(), InputEnded = signal(), WindowFocusReleased = signal(), GetFocusedTextBox = function() return nil end }
	local gui = studio.game:GetService("GuiService")
	property("GuiService", "TouchControlsEnabled", function() return true end, none)
	if not studio.workspace.CurrentCamera then
		local camera = roblox.Instance.new("Camera")
		camera.Parent = studio.workspace
		camera.CFrame = CFrame.new(0, 30, -110)
		studio.workspace.CurrentCamera = camera
	end
	studio.nextSetup = nil
	local player = studio.join(name, userId)
	for _, n in { "PlayerGui", "PlayerScripts" } do
		local f = roblox.Instance.new("Folder")
		f.Name = n
		f.Parent = player
	end

	local services = {
		Players = setmetatable({ LocalPlayer = player, GetPlayerByUserId = function(_, id) return if id == userId then player else nil end }, { __index = function(_, k)
			return function(_, ...) return studio.Players[k](studio.Players, ...) end
		end }),
		RunService = { IsServer = function() return false end, IsClient = function() return true end, IsStudio = function() return false end, RenderStepped = render },
		UserInputService = input, GuiService = gui,
		TweenService = { Create = function(_, target, info, goal)
			return { Play = function()
				studio.task.delay(info.Time, function() -- no in-between steps, only the end
					if target.Parent then
						for k, v in goal do target[k] = v end
					end
				end)
			end }
		end },
	}
	local env = table.clone(studio.env)
	env.game = { IsLoaded = function() return true end, GetService = function(_, n) return services[n] or studio.game:GetService(n) end }
	env.TweenInfo = { new = function(t) return { Time = t } end }
	env.math = math
	local real = roblox.Instance.new
	env.Instance = { new = function(class)
		local i = real(class)
		if class == "ScreenGui" then i.AbsoluteSize = Player.screen end -- normally measured by Roblox
		return i
	end }
	local loaded = {}
	local function load(path)
		if loaded[path] == nil then
			local dir = path:match("^(.*)/[^/]+$")
			local e = table.clone(env)
			e.require = function(target)
				if type(target) == "string" then return load(`{dir}/{(target:gsub("^%./", ""))}.luau`) end
				return load(target:GetAttribute("__path"))
			end
			loaded[path] = luau.load(fs.readFile(path), { debugName = path, environment = e })() or true
		end
		return loaded[path]
	end

	local self = { player = player, load = load, input = input, state = nil, toasts = {}, dips = {} }
	method("RemoteEvent", "FireServer", function(remote, ...)
		local args = table.pack(...)
		studio.task.delay(self.ping or 0, function() studio.fireServer(player, remote.Name, table.unpack(args, 1, args.n)) end)
	end)
	studio.received:Connect(function(to, event, args)
		if to == player or to.Name == name then
			if event == "State" then self.state = args[1] end
			if event == "Toast" then table.insert(self.toasts, args[1]) end
			if event == "Dip" then table.insert(self.dips, args[1]) end
			studio.task.delay(self.ping or 0, function()
				eventOf(studio.game:GetService("ReplicatedStorage").Net:FindFirstChild(event), "OnClientEvent"):Fire(table.unpack(args))
			end)
		end
	end)
	studio.run(1)
	load("src/client/main.client.luau")

	function self.run(seconds, each)
		local stop = studio.time + seconds
		while studio.time < stop - 1e-9 do
			studio.run(1 / 60)
			render:Fire(1 / 60)
			if each and each() then break end
		end
	end
	local screen = player.PlayerGui:FindFirstChild("Game")
	self.screen = screen
	local function shown(i)
		while i and i ~= screen do
			if i:IsA("GuiObject") and not i.Visible then return false end
			i = i.Parent
		end
		return true
	end
	-- A visible thing on the screen by its name, or by the text on it
	function self.find(what)
		for _, d in screen:GetDescendants() do
			if (d.Name == what and d:IsA("GuiObject") or (d:IsA("TextLabel") and d.Text == what)) and shown(d) then
				local b = d
				while b and b ~= screen and not b:IsA("TextButton") do b = b.Parent end
				return if d.Name ~= what and b and b ~= screen then b else d
			end
		end
		return nil
	end
	function self.press(what)
		local b = self.find(what)
		assert(b, "there is no visible button " .. what)
		while not b:IsA("TextButton") do b = b.Parent end
		eventOf(b, "Activated"):Fire()
		self.run(0.05)
	end
	local finger = { UserInputType = roblox.Enum.UserInputType.Touch, KeyCode = "Unknown" }
	function self.hold(down)
		if down then
			eventOf(assert(self.find("HoldAnywhere"), "can't hold now"), "InputBegan"):Fire(finger)
		else
			input.InputEnded:Fire(finger)
		end
	end
	return self
end

---------------------------------------------------------------- pictures
local function parts(root, skip)
	local out = {}
	for _, p in root:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency < 1 and p.Name ~= "HumanoidRootPart" and not (skip and p:FindFirstAncestorWhichIsA("ViewportFrame")) then
			local mesh = p:FindFirstChildOfClass("SpecialMesh")
			table.insert(out, { s = { p.Size.X, p.Size.Y, p.Size.Z }, c = { p.CFrame:GetComponents() }, k = if mesh then "sphere" elseif p:IsA("WedgePart") then "wedge" else p.Shape.Name, col = { p.Color.R, p.Color.G, p.Color.B }, m = p.Material.Name, t = p.Transparency })
		end
	end
	return out
end
local function rgb(c) return { c.R, c.G, c.B } end
local function udim(u) return { u.X.Scale, u.X.Offset, u.Y.Scale, u.Y.Offset } end
local function gui(i)
	local o: any = { cls = i.ClassName, name = i.Name, kids = {} }
	if i:IsA("GuiObject") then
		if not i.Visible then return nil end
		o.pos, o.size, o.anchor = udim(i.Position), udim(i.Size), { i.AnchorPoint.X, i.AnchorPoint.Y }
		o.bg, o.clear, o.z, o.rot = rgb(i.BackgroundColor3), i.BackgroundTransparency, i.ZIndex, i.Rotation
	end
	if i:IsA("TextLabel") then
		o.text, o.textSize, o.textColor, o.align, o.wrap, o.fade = i.Text, i.TextSize, rgb(i.TextColor3), i.TextXAlignment.Name, i.TextWrapped, i.TextTransparency
	elseif i:IsA("ScrollingFrame") then
		o.canvas, o.scroll = i.CanvasSize.Y.Offset, i.CanvasPosition.Y
	elseif i:IsA("ViewportFrame") then
		o.parts, o.tint = parts(i), rgb(i.ImageColor3)
		local cam = i:FindFirstChildOfClass("Camera")
		o.cam, o.fov = { cam.CFrame:GetComponents() }, cam.FieldOfView
		return o
	end
	for _, k in i:GetChildren() do
		if k:IsA("UICorner") then o.corner = k.CornerRadius.Offset
		elseif k:IsA("UIStroke") then o.stroke = { k.Thickness, k.Color.R, k.Color.G, k.Color.B, if k.ApplyStrokeMode.Name == "Border" then 1 else 0, 1 - k.Transparency }
		elseif k:IsA("UIScale") then o.scale = k.Scale
		elseif k:IsA("UIGradient") then o.gradient = true
		elseif k:IsA("GuiObject") then
			local g = gui(k)
			if g then table.insert(o.kids, g) end
		end
	end
	return o
end
function Player.snapshot(self, path)
	local serde = require("@lune/serde")
	local camera = studio.workspace.CurrentCamera
	fs.writeFile(path, serde.encode("json", {
		w = Player.screen.X, h = Player.screen.Y, world = parts(studio.workspace, true), cam = { camera.CFrame:GetComponents() }, fov = camera.FieldOfView, gui = gui(self.screen),
	}))
end
return Player
