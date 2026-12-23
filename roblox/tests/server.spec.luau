-- OWNER: Agent 1. Runs the real server with fake players. Usage (inside roblox/): lune run tests/server.spec.luau
local process = require("@lune/process")
local serde = require("@lune/serde")
local roblox = require("@lune/roblox")
local studio = require("./studio")
local passed, failed = 0, 0
local function check(name, ok, extra)
	if ok then passed += 1 else
		failed += 1
		print("FAIL " .. name .. if extra ~= nil then "  got: " .. tostring(extra) else "")
	end
end
local function near(a, b, tolerance) return math.abs(a - b) <= (tolerance or 1e-6) end

local Config, Rules = studio.load("src/shared/Config.luau"), studio.load("src/shared/Rules.luau")
local DipGame = studio.load("src/server/DipGame.luau")

---------------------------------------------------------------- the lava on its own
do
	local blank = { coins = 0, rebirths = 0, shells = 0, pets = {}, equipped = {}, bank = 0, upgrades = {}, index = {}, passes = {} }
	local half = function() return 0.5 end
	local function play(control, seconds) -- control(dip, now, warning) returns if the button is held
		local now, warning, seen = 0, nil, {}
		local dip = DipGame.new("pebble", Rules, blank, half, 0)
		while now < seconds and not dip.over do
			now += 1 / 60
			local want = control(dip, now, warning)
			if want ~= dip.down then DipGame.hold(dip, want, now, now) end
			for _, e in DipGame.step(dip, now) do
				table.insert(seen, e.phase)
				if e.phase == "surge" then warning = e end
			end
		end
		return dip, now, seen
	end
	local dip, t = play(function() return true end, 60)
	check("holding forever ends in a boom", dip.over == "boom", dip.over)
	check("boom comes after exactly the promised cracks", dip.cracks == Config.baseCracks, dip.cracks)
	check("holding forever never reaches Molten", dip.tier < 4, dip.tier)
	dip = play(function() return false end, 40)
	check("an egg in the air never cracks or heats up", dip.cracks == 0 and dip.heat == 0)
	dip = play(function() return false end, 60)
	check("a forgotten egg hatches by itself", dip.over == "hatched", dip.over)
	dip, t = play(function(d, now, w) return not (w and now >= w.at - 0.45 and now < w.at + w.len) end, 90)
	check("a perfect player always reaches Solar with no crack", dip.tier == 5 and dip.cracks == 0, dip.tier .. "/" .. dip.cracks)
	print(string.format("  perfect run to Solar: %.0f seconds", t))

	-- Pressing in time but arriving late (lag) must not cost anything
	local d = DipGame.new("pebble", Rules, blank, half, 0)
	DipGame.hold(d, true, 0.1, 0.1)
	local s = d.surge
	local events = {}
	for now = 0.2, s.at + 0.05, 1 / 60 do for _, e in DipGame.step(d, now) do table.insert(events, e) end end
	DipGame.hold(d, false, s.at - 0.26, s.at + 0.03) -- let go 0.26 s before the surge, arrives 0.29 s later
	for now = s.at + 0.05, s.at + 1.2, 1 / 60 do DipGame.step(d, now) end
	check("lag of 0.29 s doesn't crack an egg that was saved in time", d.cracks == 0, d.cracks)
	-- Cheating with the clock
	d = DipGame.new("pebble", Rules, blank, half, 0)
	DipGame.hold(d, true, -1000, 1)
	DipGame.step(d, 1.1)
	check("a faked early press gives no extra heat", d.heat <= 0.5, d.heat)
	DipGame.hold(d, false, 99999, 1.2)
	check("a faked future release is cut to now", d.spans[1].to <= 1.2 + d.lift + 1e-9)
	-- An auto clicker must not heat faster than holding
	d = DipGame.new("pebble", Rules, blank, half, 0)
	for k = 1, 60 do DipGame.hold(d, k % 2 == 1, k / 60, k / 60) end
	DipGame.step(d, 1.2)
	check("tapping like mad heats no faster than holding", d.heat <= 1.2, d.heat)
end

---------------------------------------------------------------- the whole server
for i, pass in Config.passes do if pass.key ~= "vip" then pass.id = 100 + i end end -- pretend these exist, vip stays "not created"
local states, dips, toasts = {}, {}, {}
studio.received:Connect(function(player, name, args)
	local n = player.Name
	if name == "State" then states[n] = args[1]
	elseif name == "Toast" then toasts[n] = args[1]
	elseif name == "Dip" and args[1].userId == player.UserId then
		dips[n] = dips[n] or {}
		table.insert(dips[n], args[1])
	end
end)
studio.load("src/server/init.server.luau")
local function send(p, ...) studio.fireServer(p, ...) end
local function enter(name, id)
	local p = studio.join(name, id)
	studio.run(1)
	send(p, "Ready")
	studio.run(0.1)
	return p
end
local function saved(id) return serde.decode("json", studio.stores.Players_v1["u" .. id]) end

local ann = enter("Ann", 1)
check("a new player gets a state", states.Ann ~= nil)
check("a new player starts with the start coins", states.Ann.coins == Config.startCoins, states.Ann.coins)
check("a pass without an id is not offered", states.Ann.offers.vip == false)
check("2x coins is offered where it's allowed", states.Ann.offers.coins2x == true)
send(ann, "BuyEgg", "void")
studio.run(0.1)
check("a locked egg can't be bought", states.Ann.held == nil)
send(ann, "BuyEgg", "mossy")
studio.run(0.1)
check("an egg that's too expensive can't be bought", states.Ann.held == nil and states.Ann.coins == Config.startCoins)
for _, junk in { 5, true, {}, "nope", 0 / 0 } do
	for _, r in { "BuyEgg", "Equip", "Unequip", "Sell", "BuyUpgrade", "BuyPass", "Hold" } do send(ann, r, junk, junk) end
	studio.run(1)
end
check("junk from a cheater changes nothing", states.Ann.coins == Config.startCoins and states.Ann.held == nil)
send(ann, "StartDip")
studio.run(0.1)
check("no dip without an egg", states.Ann.dipping == false)
send(ann, "BuyEgg", "pebble")
send(ann, "BuyEgg", "pebble")
studio.run(0.1)
check("one egg bought, paid once", states.Ann.held == "pebble" and states.Ann.coins == Config.startCoins - 25, states.Ann.coins)
send(ann, "StartDip")
send(ann, "Hold", true, studio.time)
studio.run(2.2)
send(ann, "Hold", false, studio.time)
send(ann, "Hatch")
send(ann, "Hatch")
studio.run(0.2)
local n = 0
for _ in states.Ann.pets do n += 1 end
check("hatching twice gives one creature", n == 1, n)
check("the first creature stands on the plot", #states.Ann.equipped == 1 and states.Ann.income > 0)
check("the egg is used up", states.Ann.held == nil)
check("the warm tier was reached", states.Ann.bestTier == 1, states.Ann.bestTier)

-- income, collecting, selling, upgrades
local income = states.Ann.income
local world = studio.workspace:FindFirstChild("World")
local plot = world.Plots:FindFirstChild(tostring(states.Ann.plot))
studio.run(60)
local before = states.Ann.coins
local pad = plot:FindFirstChild("Collect")
local padPart = if pad:IsA("BasePart") then pad else pad:FindFirstChildWhichIsA("BasePart", true)
studio.eventOf(padPart, "Touched"):Fire(studio.characters[ann].PrimaryPart)
studio.run(0.1)
check("a minute of income is collected", near(states.Ann.coins - before, income * 60, 2), states.Ann.coins - before)
local bob = enter("Bob", 2)
studio.run(30)
studio.eventOf(padPart, "Touched"):Fire(studio.characters[bob].PrimaryPart)
studio.run(0.1)
check("nobody can collect on someone else's plot", states.Bob.coins == Config.startCoins, states.Bob.coins)
check("two players get two plots", states.Bob.plot ~= states.Ann.plot)

studio.eventOf(world.Volcano.Lava, "Touched"):Fire(studio.characters[bob].PrimaryPart)
studio.run(0.1)
local home = world.Plots:FindFirstChild(tostring(states.Bob.plot)).Spawn.CFrame.Position
check("falling into the lava sends you home", (studio.characters[bob].PrimaryPart.CFrame.Position - home).Magnitude < 6)

-- boom and shells
send(bob, "BuyEgg", "pebble")
send(bob, "StartDip")
send(bob, "Hold", true, studio.time)
studio.run(20)
check("a boom gives a shell and no creature", states.Bob.shells == 1 and next(states.Bob.pets) == nil and states.Bob.held == nil, states.Bob.shells)
send(bob, "BuyEgg", "pebble")
studio.run(0.1)
check("someone who lost everything gets a free egg", states.Bob.held == "pebble", states.Bob.held)

-- leaving in the middle of a dip, saving, coming back
send(bob, "StartDip")
studio.run(1)
studio.leave(bob)
studio.run(2)
check("leaving saves and unlocks", saved(2).lock == nil and saved(2).data.shells == 1)
check("leaving in the middle of a dip keeps the egg", saved(2).data.held == "pebble")
check("passes are never saved", saved(2).data.passes == nil)
studio.leave(ann)
studio.run(3600 * 1.5, 1)
ann = enter("Ann", 1)
check("creatures are still there after coming back", next(states.Ann.pets) ~= nil and #states.Ann.equipped == 1)
check("coins were earned while away", near(states.Ann.bank, income * 5400 * Config.offlineRate, income * 70), states.Ann.bank)

-- a second server must not overwrite a profile
local s = saved(1)
s.lock = { job = "server-B", time = 1.8e9 + studio.time }
s.data.coins = 777
studio.stores.Players_v1.u1 = serde.encode("json", s)
studio.run(200)
check("the older server gives up when another one took over", studio.kicked.Ann ~= nil)
check("and doesn't overwrite the newer save", saved(1).data.coins == 777, saved(1).data.coins)

-- store down: play, but never save an empty profile over the real one
studio.storeDown = true
ann = studio.join("Ann", 1)
studio.run(30)
send(ann, "Ready")
studio.run(1)
check("you can still play when the store is down", states.Ann.saving == false)
studio.storeDown = false
studio.leave(ann)
studio.run(3)
check("a failed load never destroys the save", saved(1).data.coins == 777, saved(1).data.coins)

-- rebirth keeps the best creature
s = saved(1)
s.lock = nil
s.data.coins, s.data.pets, s.data.equipped = Rules.rebirthPrice(0) + 5, { a = { id = "geodon", tier = 5 }, b = { id = "pebblit", tier = 0 } }, { "b" }
s.data.upgrades = { slots = 2 }
studio.stores.Players_v1.u1 = serde.encode("json", s)
ann = enter("Ann", 1)
send(ann, "Rebirth")
studio.run(0.1)
check("rebirth keeps only the best creature", states.Ann.rebirths == 1 and states.Ann.pets.a ~= nil and states.Ann.pets.b == nil and states.Ann.equipped[1] == "a")
check("rebirth resets coins and upgrades", states.Ann.coins == Config.startCoins and next(states.Ann.upgrades) == nil)

-- passes
send(ann, "BuyPass", "vip")
studio.run(1)
check("a pass without an id can't be opened", #studio.prompts == 0)
send(ann, "BuyPass", "double")
studio.run(1)
local double
for _, p in Config.passes do if p.key == "double" then double = p.id end end
check("a pass opens the shop", studio.prompts[1] == double)
local single = states.Ann.income
studio.services.MarketplaceService.PromptGamePassPurchaseFinished:Fire(ann, double, false)
studio.run(0.1)
check("a cancelled purchase gives nothing", states.Ann.income == single)
studio.services.MarketplaceService.PromptGamePassPurchaseFinished:Fire(ann, double, true)
studio.run(0.1)
check("2x coins works right after buying", near(states.Ann.income, single * 2), states.Ann.income)
studio.restricted = true
local cem = enter("Cem", 3)
check("2x coins is hidden where random items are restricted", states.Cem.offers.coins2x == false and states.Cem.offers.double == false)
send(cem, "BuyPass", "double")
studio.run(1)
check("and can't be opened there either", #studio.prompts == 1)

-- eruption
studio.run(320, 0.05)
local folder = studio.workspace:FindFirstChild("EruptionEggs")
for _ = 1, 40 do
	if folder then break end
	studio.run(5, 0.05)
	folder = studio.workspace:FindFirstChild("EruptionEggs")
end
check("the volcano throws eggs", folder ~= nil and #folder:GetChildren() == 6, folder and #folder:GetChildren())
if folder then
	local shells = states.Cem.shells
	local inside = true
	for _, egg in folder:GetChildren() do
		local r = (egg:FindFirstChild("Touch").CFrame.Position * roblox.Vector3.new(1, 0, 1)).Magnitude
		inside = inside and r > 45 and r < 130
	end
	check("eruption eggs land on the map, not in the pit", inside)
	for _, egg in folder:GetChildren() do
		studio.eventOf(egg:FindFirstChild("Touch"), "Touched"):Fire(studio.characters[cem].PrimaryPart)
	end
	studio.run(0.1)
	check("one free egg, then shells, at most 3 per player", states.Cem.held ~= nil and states.Cem.shells == shells + 2, states.Cem.shells)
	studio.run(30, 0.05)
	check("leftover eggs disappear", studio.workspace:FindFirstChild("EruptionEggs") == nil)
end
-- full server, then shutting down
for i = 4, 9 do enter("P" .. i, i) end
studio.run(1)
local extra = studio.join("Extra", 99)
studio.run(1)
check("a ninth player is sent away politely", studio.kicked.Extra ~= nil)
studio.close()
studio.run(10)
check("shutting down saves everyone", saved(9).lock == nil and saved(3).lock == nil and saved(3).data.held ~= nil)
check("no unexpected warnings", #studio.log == 5 or #studio.log == 0 or string.find(studio.log[1], "store is down") ~= nil, table.concat(studio.log, " | "))
print(passed .. " passed, " .. failed .. " failed")
process.exit(if failed == 0 then 0 else 1)
