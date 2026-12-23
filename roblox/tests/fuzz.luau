-- OWNER: Agent 2. Presses random buttons for 25 minutes of play time to find crashes. Usage: lune run tests/fuzz.luau 1   or   2 rich
local Player = require("./player")
local process = require("@lune/process")
local serde = require("@lune/serde")
math.randomseed(tonumber(process.args[1]) or 1)
local studio = Player.studio
local Config = studio.load("src/shared/Config.luau")
for i, p in Config.passes do p.id = 100 + i end
if process.args[2] == "rich" then
	studio.passIds = { [102] = true }
	studio.load("src/server/init.server.luau")
	studio.stores.Players_v1.u11 = serde.encode("json", { data = { version = 1, coins = 9e8, earned = 9e9, rebirths = 1, shells = 11, pets = {}, equipped = {}, nextUid = 90, bank = 5000, upgrades = {}, index = {}, lastSeen = 1.8e9 - 9000, hatched = 40, booms = 9, bestTier = 5 } })
else
	studio.load("src/server/init.server.luau")
end
local me = Player.join("Ada", 11)
me.ping = 0.08
local Dips = me.load("src/client/Dips.luau")
local presses, start = {}, studio.time
local count = 0
while studio.time < start + 1500 do
	local buttons = {}
	for _, d in me.screen:GetDescendants() do
		if d:IsA("TextButton") and d.Name ~= "HoldAnywhere" and d.Name ~= "Hold" then
			local ok, i = true, d
			while i and i ~= me.screen do if i:IsA("GuiObject") and not i.Visible then ok = false end i = i.Parent end
			if ok then table.insert(buttons, d) end
		end
	end
	local show = Dips.mine()
	if show and math.random() < 0.93 then
		if me.find("HoldAnywhere") then me.hold(math.random() < 0.7) end
	elseif #buttons > 0 then
		local b = buttons[math.random(#buttons)]
		presses[b.Name] = (presses[b.Name] or 0) + 1
		count += 1
		studio.eventOf(b, "Activated"):Fire()
	end
	if math.random() < 0.05 then
		studio.characters[me.player]:PivotTo(studio.workspace.World.Plots["1"][({ "Collect", "EggStand", "Spawn" })[math.random(3)]].CFrame)
		me.run(0.1)
		studio.fireServer(me.player, "Collect")
	end
	me.run(math.random() * 0.8)
end
local left = 0
for _, c in studio.workspace.DipEffects:GetChildren() do left += 1 end
print(count, "presses", serde.encode("json", presses))
print("hatched", me.state.hatched, "booms", me.state.booms, "rebirths", me.state.rebirths, "coins", me.state.coins, "leftover effects", left, "gui objects", #me.screen:GetDescendants(), "log", #studio.log)
