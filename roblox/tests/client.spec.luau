-- OWNER: Agent 2. The real client and the real server play together. Usage (inside roblox/): lune run tests/client.spec.luau
-- With a folder as argument it also writes snapshots of the screen there: lune run tests/client.spec.luau /tmp/shots
local process = require("@lune/process")
local Player = require("./player")
local studio = Player.studio
local folder = process.args[1]
local passed, failed = 0, 0
local function check(name, ok, extra)
	if ok then passed += 1 else
		failed += 1
		print("FAIL " .. name .. if extra ~= nil then "  got: " .. tostring(extra) else "")
	end
end
studio.load("src/server/init.server.luau")
local me = Player.join("Ada", 11)
local function snap(name)
	if folder then Player.snapshot(me, folder .. "/" .. name .. ".json") end
end
local Dips = me.load("src/client/Dips.luau")

-- Plays one egg like a person: reacts `delay` seconds after a warning, hatches at `goal`
local function dip(goal, delay, onFrame)
	me.press("Action")
	me.run(0.7)
	local from = #me.dips
	me.run(120, function()
		local show = Dips.mine()
		if not show or show.ending then return true end
		local s = show.surge
		local danger = s and studio.time > s.from + delay and studio.time < s.at + s.len
		if show.tier >= goal and not danger then
			me.press("Hatch")
			return true
		end
		if danger and show.down then me.hold(false) elseif not danger and not show.down then me.hold(true) end
		if onFrame then onFrame(show) end
		return false
	end)
	me.hold(false)
	me.run(0.3)
	return me.dips[#me.dips]
end

me.run(0.5)
check("coins of a new player are on the screen", me.find("$55") ~= nil)
check("a hint tells new players what to do", me.find("Hint") ~= nil)
check("no shop button before the passes exist", me.find("passes") == nil)
snap("1-start")
me.press("eggs")
check("egg window opens", me.find("Pebble Egg") ~= nil)
snap("2-eggs")
me.press("$25")
check("buying closes the window and the egg is held", me.state.held == "pebble" and me.find("Pebble Egg") ~= nil, me.state.held)
check("the big button now says dip", me.find("DIP IT!") ~= nil)

local shot, warned = {}, false
local last = dip(2, 0.3, function(show)
	if not shot.down and show.tier == 1 and show.down and not show.surge then shot.down = true; snap("3-hold") end
	if not shot.warn and show.surge and show.down and studio.time > show.surge.from + 0.25 then shot.warn = true; snap("4-letgo") end
	if not shot.surge and show.surge and show.surge.hit then shot.surge = true; snap("5-surge") end
	if show.surge and not show.down and me.find("WAIT...") then warned = true end
end)
check("a careful player reaches Hot without a crack", last.phase == "hatched" and last.tier == 2, last.phase .. "/" .. tostring(last.tier))
check("the screen says wait during a surge", warned)
me.run(0.7)
check("the hatch card shows the creature", me.find("Card") ~= nil and me.find(me.load("src/shared/Config.luau").petById[last.pet].name) ~= nil)
check("the camera is free again", studio.workspace.CurrentCamera.CameraType.Name == "Custom", studio.workspace.CurrentCamera.CameraType.Name)
snap("6-hatch")
me.run(6)
check("the card closes by itself", me.find("Card") == nil)
snap("7-plot")
check("the creature stands on the plot", me.state.equipped[1] ~= nil)

-- Money: fast forward so there's something to buy
me.run(60)
local bank = me.state.income
check("the first creature earns", bank > 0, bank)
local pad = studio.workspace.World.Plots["1"].Collect
me.player.Character = studio.characters[me.player]
studio.characters[me.player]:PivotTo(pad.CFrame)
local before = me.state.coins
studio.fireServer(me.player, "Collect")
me.run(0.2)
check("the pad pays out", me.state.coins > before, me.state.coins)
snap("8-collect")

-- Somebody who never lets go
if not me.state.held then me.press("Action"); me.run(0.3) end
me.press("Action")
me.run(0.6)
me.hold(true)
local cracked = false
me.run(60, function()
	local show = Dips.mine()
	if show and show.cracks == 2 and not cracked then cracked = true; snap("9-cracks") end
	return show == nil
end)
me.hold(false)
check("holding forever ends in a boom", me.dips[#me.dips].phase == "boom", me.dips[#me.dips].phase)
me.run(0.3)
check("the boom card shows the shell", me.find("BOOM!") ~= nil and me.state.shells == 1)
snap("10-boom")
me.run(4)

for _, name in { "pets", "upgrades", "book", "rebirth" } do
	me.press(name)
	me.run(0.5)
	check(name .. " window opens", me.find("Panel") ~= nil)
	snap("11-" .. name)
	me.press("Close")
	check(name .. " window closes", me.find("Panel") == nil)
end
if #studio.log > 0 then print("warnings: " .. table.concat(studio.log, "\n")) end
check("no warnings", #studio.log == 0)
print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then process.exit(1) end
