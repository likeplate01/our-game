-- Run from the roblox folder: lune run tests/rules.spec.luau
local Config = require("../src/shared/Config")
local Rules = require("../src/shared/Rules")

local passed, failed = 0, 0
local function check(name: string, ok: boolean, got: any?)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL  " .. name, got)
	end
end

local function profile(over: { [string]: any }?): any
	local p: any = { coins = 0, rebirths = 0, shells = 0, held = nil, pets = {}, equipped = {}, bank = 0, upgrades = {}, index = {}, passes = {} }
	for k, v in over or {} do
		p[k] = v
	end
	return p
end

-- Config
local seen = {}
for _, egg in Config.eggs do
	local sum = 0
	for _, id in egg.pets do
		check("creature id is unique: " .. id, not seen[id])
		seen[id] = true
		sum += Config.petById[id].chance
	end
	check(egg.id .. " chances add up to 100%", math.abs(sum - 1) < 1e-9, sum)
end
for i = 2, #Config.eggs do
	check("eggs get more expensive", Config.eggs[i].price > Config.eggs[i - 1].price)
end
for i = 2, #Config.tiers do
	local a, b = Config.tiers[i - 1], Config.tiers[i]
	check("tiers get later, better and harder", b.at > a.at and b.mult > a.mult and b.gap <= a.gap and b.warn <= a.warn)
end
for _, pass in Config.passes do
	check("a pass never sells luck, eggs or a second chance", not string.find(string.lower(pass.desc), "luck") and not string.find(string.lower(pass.desc), "egg"))
end

-- Lava
check("0 heat is Raw", Rules.tierForHeat(0) == 0)
check("just before Warm", Rules.tierForHeat(Config.tiers[2].at - 0.001) == 0)
check("exactly Warm", Rules.tierForHeat(Config.tiers[2].at) == 1)
check("Solar is the end", Rules.tierForHeat(9999) == 5 and Rules.maxTier == 5)
check("progress halfway", math.abs(Rules.tierProgress((Config.tiers[2].at + Config.tiers[3].at) / 2) - 0.5) < 1e-9)
check("progress at Solar", Rules.tierProgress(9999) == 1)
for tier = 0, 5 do
	for _, r in { 0, 0.5, 0.999 } do
		for _, egg in Config.eggs do
			local s = Rules.nextSurge(tier, r, nil, egg.id)
			check("a surge always leaves time to react", s.warn >= Config.minWarn and s.gap > 0.7 and s.len > 0, s.warn)
		end
	end
end
check("better eggs are wilder", Rules.nextSurge(1, 0.5, nil, "void").warn < Rules.nextSurge(1, 0.5, nil, "pebble").warn)
check("sensor warns earlier", Rules.nextSurge(3, 0.5, profile({ upgrades = { sensor = 5 } })).warn > Rules.nextSurge(3, 0.5).warn)
check("cracks", Rules.maxCracks(profile()) == 3 and Rules.maxCracks(profile({ upgrades = { shell = 2 } })) == 5)

-- Hatching: measured chances match the shown ones
for _, egg in Config.eggs do
	local n, count = 20000, {}
	for i = 1, n do
		local id = Rules.rollPet(egg.id, (i - 0.5) / n)
		count[id] = (count[id] or 0) + 1
	end
	for _, id in egg.pets do
		check(id .. " hatches as often as shown", math.abs((count[id] or 0) / n - Config.petById[id].chance) < 0.001, count[id])
	end
end
check("roll at the very end is valid", Config.petById[Rules.rollPet("pebble", 0.9999999999)] ~= nil)

-- Coins
local rich = profile({ pets = { a = { id = "pebblit", tier = 0 }, b = { id = "geodon", tier = 5 }, c = { id = "pebblit", tier = 5 } }, equipped = { "a", "b" } })
check("income counts only the plot", math.abs(Rules.income(rich) - (0.5 + 0.5 * 20 * 12)) < 1e-9, Rules.income(rich))
rich.passes.double = true
check("2x pass", math.abs(Rules.income(rich) - 2 * (0.5 + 120)) < 1e-9)
rich.rebirths = 2
check("rebirths", math.abs(Rules.income(rich) - (1 + 2 * Config.rebirthBonus) * 2 * 120.5) < 1e-9)
check("a missing creature is ignored", Rules.income(profile({ equipped = { "ghost" } })) == 0)
check("offline is limited", Rules.offlineCoins(rich, 1e9) == Rules.offlineCoins(rich, 2 * 3600))
check("a clock running backwards gives nothing", Rules.offlineCoins(rich, -500) == 0)
check("best creature", Rules.bestPet(rich) == "b" and Rules.bestPet(profile()) == nil)
check("sell is at least 1", Rules.sellValue({ id = "pebblit", tier = 0 }) >= 1)

-- Nobody gets stuck
check("broke and empty: first egg is free", Rules.priceFor(profile(), "pebble") == 0)
check("not free with coins", Rules.priceFor(profile({ coins = 30 }), "pebble") == 25)
check("not free with a creature", Rules.priceFor(profile({ pets = { a = { id = "pebblit", tier = 0 } } }), "pebble") == 25)
check("not free while holding an egg", Rules.priceFor(profile({ held = "pebble" }), "pebble") == 25)
check("only the first egg is ever free", Rules.priceFor(profile(), "mossy") == Config.eggById.mossy.price)

-- Prices, slots, free eggs
check("upgrade price grows", Rules.upgradePrice("slots", 1) == Config.upgradeById.slots.price * Config.upgradeById.slots.growth and Rules.upgradePrice("slots", 0) == Config.upgradeById.slots.price)
check("maxed and unknown upgrades have no price", Rules.upgradePrice("slots", 8) == nil and Rules.upgradePrice("nope", 0) == nil)
check("slots", Rules.slots(profile({ upgrades = { slots = 2 }, passes = { bigplot = true } })) == 9)
check("rebirth price", Rules.rebirthPrice(1) == Config.rebirthPrice * Config.rebirthGrowth and Rules.rebirthPrice(Config.maxRebirths) == nil)
check("locked egg", not Rules.eggUnlocked(profile(), "star") and Rules.eggUnlocked(profile({ rebirths = 1 }), "star") and not Rules.eggUnlocked(profile(), "nope"))
local known = profile({ index = { ["snowpuff:2"] = true, ["pebblit:0"] = true } })
check("shell egg is your best known egg", Rules.shellEgg(known) == "frost" and Rules.shellEgg(profile()) == "pebble")
check("eruption egg", Rules.eruptionEgg(known, 0.9) == "frost" and Rules.eruptionEgg(known, 0.01) == "snack")
check("eruption never gives a locked egg", Rules.eruptionEgg(profile({ index = { ["sparkmouse:0"] = true } }), 0.01) == "storm")

-- Text
for n, want in { [0] = "0", [7] = "7", [0.5] = "0.5", [999] = "999", [1000] = "1K", [1234] = "1.23K", [15600] = "15.6K", [999999] = "999K", [2500000] = "2.5M", [1e12] = "1T" } do
	check("short " .. n, Rules.short(n) == want, Rules.short(n))
end

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then
	require("@lune/process").exit(1)
end
