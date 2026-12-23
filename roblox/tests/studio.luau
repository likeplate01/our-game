-- OWNER: Agent 1. A tiny stand-in for Roblox, so the real server code can run in tests: lune run tests/server.spec.luau
-- Time is virtual: studio.run(60) plays one minute in a moment.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local studio = { time = 1000, log = {} :: { string }, kicked = {}, stores = {} :: any, storeDown = false, passIds = {} :: any, restricted = false, prompts = {} :: any }
local Instance = roblox.Instance

---------------------------------------------------------------- scheduler
local queue: { { at: number, order: number, thread: thread, args: { any } } } = {}
local order = 0
local function push(thread, delay, ...)
	order += 1
	table.insert(queue, { at = studio.time + delay, order = order, thread = thread, args = { ... } })
end
local function resume(thread, ...)
	local ok, err = coroutine.resume(thread, ...)
	if not ok then
		error(debug.traceback(thread, tostring(err)), 0)
	end
end
local function toThread(f)
	return if type(f) == "thread" then f else coroutine.create(f)
end
local task = {
	spawn = function(f, ...)
		local t = toThread(f)
		resume(t, ...)
		return t
	end,
	defer = function(f, ...)
		local t = toThread(f)
		push(t, 0, ...)
		return t
	end,
	delay = function(s, f, ...)
		local t = toThread(f)
		push(t, s, ...)
		return t
	end,
	wait = function(s)
		local from = studio.time
		push(coroutine.running(), math.max(s or 0, 1 / 60))
		coroutine.yield()
		return studio.time - from
	end,
	cancel = function(t)
		for i, q in queue do
			if q.thread == t then
				table.remove(queue, i)
				break
			end
		end
	end,
}
studio.task = task

local function signal()
	local s = { list = {} }
	function s:Connect(f)
		table.insert(self.list, f)
		return { Disconnect = function()
			local i = table.find(self.list, f)
			if i then
				table.remove(self.list, i)
			end
		end }
	end
	function s:Once(f)
		local c
		c = self:Connect(function(...)
			c:Disconnect()
			f(...)
		end)
	end
	function s:Fire(...)
		for _, f in table.clone(self.list) do
			task.spawn(f, ...)
		end
	end
	return s
end
studio.signal = signal
local heartbeat = signal()

function studio.run(seconds, step)
	step = step or 1 / 60
	local stop = studio.time + seconds
	while studio.time < stop - 1e-9 do
		studio.time += step
		heartbeat:Fire(step)
		while true do
			local best
			for i, q in queue do
				if q.at <= studio.time and (not best or q.at < queue[best].at or (q.at == queue[best].at and q.order < queue[best].order)) then
					best = i
				end
			end
			if not best then
				break
			end
			local q = table.remove(queue, best)
			resume(q.thread, table.unpack(q.args))
		end
	end
end

---------------------------------------------------------------- the parts of the engine the server uses
local game = Instance.new("DataModel")
local Players, Workspace = game:GetService("Players"), game:GetService("Workspace")
local ReplicatedStorage, RunService = game:GetService("ReplicatedStorage"), game:GetService("RunService")
studio.game, studio.Players, studio.workspace = game, Players, Workspace
local list = {} -- players
local signals: { [string]: any } = {}
local added, removing, closers = signal(), signal(), {}

local function idOf(inst) -- lune hands out a new wrapper each time, so events are stored by a hidden id
	local id = inst:GetAttribute("__id")
	if not id then
		order += 1
		id = order
		inst:SetAttribute("__id", id)
	end
	return id
end
local function eventOf(inst, name)
	local key = idOf(inst) .. name
	signals[key] = signals[key] or signal()
	return signals[key]
end
studio.eventOf = eventOf

local function property(class, name, get, set)
	roblox.implementProperty(class, name, get, set or function() end)
end
local method = roblox.implementMethod
method("Instance", "WaitForChild", function(self, name)
	return self:FindFirstChild(name) or error(`WaitForChild would hang: {self:GetFullName()}.{name}`)
end)
method("Workspace", "GetServerTimeNow", function()
	return studio.time
end)
property("Players", "PlayerAdded", function() return added end)
property("Players", "PlayerRemoving", function() return removing end)
property("Players", "MaxPlayers", function() return 8 end)
method("Players", "GetPlayers", function() return table.clone(list) end)
method("Players", "GetPlayerFromCharacter", function(_, c)
	for _, p in list do
		if c and studio.characters[p] == c then
			return p
		end
	end
	return nil
end)
studio.characters = {} :: any
property("Player", "Character", function(self)
	for p, c in studio.characters do
		if p == self then
			return c
		end
	end
	return nil
end)
property("Player", "RespawnLocation", function() return nil end)
property("Player", "CharacterAdded", function(self) return eventOf(self, "CharacterAdded") end)
method("Player", "Kick", function(self, text)
	studio.kicked[self.Name] = text
	studio.leave(self)
end)
property("RunService", "Heartbeat", function() return heartbeat end)
method("RunService", "IsServer", function() return true end)
method("RunService", "IsClient", function() return false end)
method("RunService", "IsStudio", function() return false end)
property("BasePart", "Touched", function(self) return eventOf(self, "Touched") end)
property("RemoteEvent", "OnServerEvent", function(self) return eventOf(self, "OnServerEvent") end)
studio.received = signal() -- (player, remoteName, ...) everything the server sends
-- Sent data is copied like on the real network, and must be something Roblox can send
local function copy(v, path)
	if type(v) ~= "table" then
		assert(type(v) ~= "function", "can't send a function: " .. path)
		assert(v == v, "NaN sent: " .. path)
		return v
	end
	local out, strings, numbers = {}, 0, 0
	for k, x in v do
		if type(k) == "number" then numbers += 1 else strings += 1 end
		out[k] = copy(x, path .. "." .. tostring(k))
	end
	assert(strings == 0 or numbers == 0, "mixed table keys can't be sent: " .. path)
	return out
end
method("RemoteEvent", "FireClient", function(self, player, ...)
	studio.received:Fire(player, self.Name, copy({ ... }, self.Name))
end)
method("RemoteEvent", "FireAllClients", function(self, ...)
	for _, p in table.clone(list) do
		studio.received:Fire(p, self.Name, copy({ ... }, self.Name))
	end
end)
function studio.fireServer(player, name, ...)
	local remote = ReplicatedStorage:FindFirstChild("Net"):FindFirstChild(name)
	eventOf(remote, "OnServerEvent"):Fire(player, ...)
end

-- Bounding boxes and pivots: good enough for parts that are only turned by quarter turns
local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
local function bounds(model)
	local lo, hi = Vector3.new(1e9, 1e9, 1e9), Vector3.new(-1e9, -1e9, -1e9)
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			local c, s = p.CFrame, p.Size / 2
			local r, u, l = c.RightVector * s.X, c.UpVector * s.Y, c.LookVector * s.Z
			local e = Vector3.new(math.abs(r.X) + math.abs(u.X) + math.abs(l.X), math.abs(r.Y) + math.abs(u.Y) + math.abs(l.Y), math.abs(r.Z) + math.abs(u.Z) + math.abs(l.Z))
			lo, hi = lo:Min(c.Position - e), hi:Max(c.Position + e)
		end
	end
	return CFrame.new((lo + hi) / 2), hi - lo
end
method("Model", "GetBoundingBox", bounds)
method("Model", "GetExtentsSize", function(self)
	local _, s = bounds(self)
	return s
end)
method("Model", "GetPivot", function(self)
	return if self.PrimaryPart then self.PrimaryPart.CFrame else (bounds(self))
end)
method("Model", "PivotTo", function(self, to)
	local from = if self.PrimaryPart then self.PrimaryPart.CFrame else (bounds(self))
	for _, p in self:GetDescendants() do
		if p:IsA("BasePart") then
			p.CFrame = to * from:Inverse() * p.CFrame
		end
	end
end)
method("BasePart", "GetPivot", function(self) return self.CFrame end)
method("BasePart", "PivotTo", function(self, to) self.CFrame = to end)
method("Model", "ScaleTo", function(self, k)
	local from = self:GetPivot()
	for _, p in self:GetDescendants() do
		if p:IsA("BasePart") then
			local rel = from:Inverse() * p.CFrame
			p.Size *= k
			p.CFrame = from * (CFrame.new(rel.Position * k) * (rel - rel.Position))
		end
	end
end)
method("Workspace", "Raycast", function(_, from, dir)
	return { Position = Vector3.new(from.X, 0, from.Z), Normal = Vector3.new(0, 1, 0), Instance = Workspace }
end)

-- Saves go through text, like in the real store, so anything that can't be saved fails here too
local serde = require("@lune/serde")
local services = {
	DataStoreService = { GetDataStore = function(_, name)
		studio.stores[name] = studio.stores[name] or {}
		local data = studio.stores[name]
		return { UpdateAsync = function(_, key, f)
			task.wait(0.2)
			assert(not studio.storeDown, "store is down")
			local old = data[key] and serde.decode("json", data[key])
			local new = f(old)
			if new ~= nil then
				data[key] = serde.encode("json", new)
			end
			return new
		end }
	end },
	MarketplaceService = { PromptGamePassPurchaseFinished = signal(), UserOwnsGamePassAsync = function(_, _, id)
		assert(id > 0, "asked the store about pass 0")
		return studio.passIds[id] == true
	end, PromptGamePassPurchase = function(_, p, id)
		assert(id > 0, "tried to sell pass 0")
		table.insert(studio.prompts, id)
	end },
	PolicyService = { GetPolicyInfoForPlayerAsync = function() return { ArePaidRandomItemsRestricted = studio.restricted } end },
}
studio.services = services

---------------------------------------------------------------- loading scripts
local fakeGame = setmetatable({ JobId = "server-A" }, { __index = function(_, k)
	if k == "GetService" then
		return function(_, name) return services[name] or game:GetService(name) end
	elseif k == "BindToClose" then
		return function(_, f) table.insert(closers, f) end
	end
	return (game :: any)[k]
end })
studio.fakeGame = fakeGame
local loaded = {}
local env: any
local function load(path)
	if loaded[path] == nil then
		local dir = path:match("^(.*)/[^/]+$")
		local function find(target)
			if type(target) == "string" then
				return load(`{dir}/{target:gsub("^%./", "")}.luau`)
			end
			return load(if type(target) == "table" then target.__path else target:GetAttribute("__path"))
		end
		local e = table.clone(env)
		e.require = find
		e.script = setmetatable({}, { __index = function(_, k)
			if k == "WaitForChild" then
				return function(_, name) return { __path = `{dir}/{name}.luau` } end
			end
			return { __path = `{dir}/{k}.luau` }
		end })
		loaded[path] = luau.load(fs.readFile(path), { debugName = path, environment = e })() or true
	end
	return loaded[path]
end
studio.load = load
if not fs.isFile("src/shared/Models.luau") then
	-- Until the real models exist: plain blocks with the agreed names
	local function part(name, parent, x, y, z)
		local p = Instance.new("Part")
		p.Name, p.Anchored = name, true
		p.CFrame = roblox.CFrame.new(x, y, z)
		p.Parent = parent
		return p
	end
	local function creature(name)
		local m = Instance.new("Model")
		m.Name = name
		m.PrimaryPart = part("Body", m, 0, 0, 0)
		return m
	end
	loaded["src/shared/Models.luau"] = { egg = creature, pet = creature, buildWorld = function()
		local world = Instance.new("Model")
		world.Name = "World"
		local volcano, plots = Instance.new("Model"), Instance.new("Folder")
		volcano.Name, plots.Name, volcano.Parent, plots.Parent = "Volcano", "Plots", world, world
		part("Cone", volcano, 0, 0, 0)
		for i = 1, 8 do
			local plot, pads = Instance.new("Model"), Instance.new("Folder")
			plot.Name, pads.Name, pads.Parent, plot.Parent = tostring(i), "Pads", plot, plots
			for _, n in { "Spawn", "Collect", "Sign", "Station" } do part(n, plot, i * 50, 0, 80) end
			for k = 1, 15 do part(tostring(k), pads, i * 50 + k, 0, 90) end
		end
		return world
	end }
end
local shared = Instance.new("Folder")
shared.Name = "Shared"
for _, name in { "Config", "Rules", "Net", "Models" } do
	local m = Instance.new("ModuleScript")
	m.Name = name
	m:SetAttribute("__path", `src/shared/{name}.luau`)
	m.Parent = shared
end
shared.Parent = ReplicatedStorage
local clock0 = 1000
env = {
	game = fakeGame, workspace = Workspace, task = task, warn = function(...) table.insert(studio.log, table.concat({ ... } :: any, " ")) end, print = print,
	os = { time = function() return math.floor(1.8e9 + studio.time) end, clock = function() return studio.time - clock0 end, date = os.date },
	Random = { new = function() return { NextNumber = function() return math.random() end, NextInteger = function(_, a, b) return math.random(a, b) end } end },
	RaycastParams = { new = function() return {} end },
	Instance = { new = function(class, parent)
		local i = Instance.new(class)
		if parent then i.Parent = parent end
		return i
	end },
}
for _, k in { "Vector3", "Vector2", "CFrame", "Color3", "BrickColor", "UDim", "UDim2", "Enum", "NumberRange", "NumberSequence", "NumberSequenceKeypoint", "ColorSequence", "ColorSequenceKeypoint", "Font", "Rect", "Region3" } do
	env[k] = (roblox :: any)[k]
end
for _, k in { "math", "string", "table", "coroutine", "bit32", "utf8", "buffer", "debug", "type", "typeof", "tostring", "tonumber", "pairs", "ipairs", "next", "select", "pcall", "xpcall", "error", "assert", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal", "rawlen", "unpack", "newproxy" } do
	env[k] = (getfenv() :: any)[k]
end
studio.env = env

function studio.join(name, userId)
	local p = Instance.new("Player")
	p.Name = name
	pcall(function() p.DisplayName = name end)
	pcall(function() p.UserId = userId end)
	p.Parent = Players
	table.insert(list, p)
	local c = Instance.new("Model")
	c.Name = name
	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Parent = c
	c.PrimaryPart = root
	c.Parent = Workspace
	studio.characters[p] = c
	added:Fire(p)
	return p
end
function studio.leave(p)
	local i = table.find(list, p)
	if not i then
		return
	end
	removing:Fire(p)
	table.remove(list, i)
	studio.characters[p] = nil
	p.Parent = nil
end
function studio.close()
	for _, f in closers do task.spawn(f) end
end
return studio
