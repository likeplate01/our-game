-- OWNER: Agent 1. Simulated people play for hours. Usage (inside roblox/): lune run tests/balance.luau [hours]
local process = require("@lune/process")
local studio = require("./studio")
local Config, Rules = studio.load("src/shared/Config.luau"), studio.load("src/shared/Rules.luau")
local DipGame = studio.load("src/server/DipGame.luau")
local HOURS = tonumber(process.args[1]) or 6

local function gauss(mean, dev) return mean + dev * math.sqrt(-2 * math.log(1 - math.random())) * math.cos(2 * math.pi * math.random()) end
local people = {
	{ name = "beginner", react = 0.42, dev = 0.13, asleep = 0.12, courage = 0.35, walk = 9 },
	{ name = "normal", react = 0.33, dev = 0.09, asleep = 0.06, courage = 0.5, walk = 7 },
	{ name = "good", react = 0.27, dev = 0.05, asleep = 0.02, courage = 0.7, walk = 5 },
}
local function play(who, egg, profile) -- returns tier or nil (boom), and how long it took
	local dip = DipGame.new(egg, Rules, profile, math.random, 0)
	local now, letGo, press = 0, nil, 0.3
	while not dip.over do
		now += 1 / 30
		if press and now >= press then
			DipGame.hold(dip, true, press, now)
			press = nil
		end
		if letGo and now >= letGo then
			DipGame.hold(dip, false, letGo, now)
			letGo = nil
			press = math.max(now + 0.15, dip.surge.at + dip.surge.len + math.max(0.05, gauss(0.2, 0.08)))
		end
		for _, e in DipGame.step(dip, now) do
			if e.phase == "surge" then
				if not press then
					letGo = e.warnAt + (if math.random() < who.asleep then 1.3 else math.max(0.15, gauss(who.react, who.dev)))
				elseif press > e.warnAt - 0.1 then
					press = e.at + e.len + 0.2
				end
			elseif e.phase == "crack" and dip.cracks == dip.maxCracks - 1 and math.random() > who.courage then
				DipGame.hatch(dip, now)
			end
		end
	end
	return if dip.over == "boom" then nil else dip.tier, now
end

print("== one Pebble Egg, 4000 dips each, no upgrades / share of dips ending in each tier, going until the last crack")
for _, who in people do
	local p = { coins = 0, bank = 0, rebirths = 0, shells = 0, pets = {}, equipped = {}, upgrades = {}, index = {}, passes = {} }
	local out, time, mult = { boom = 0 }, 0, 0
	for _ = 1, 4000 do
		local tier, t = play(who, "pebble", p)
		time += t
		out[tier or "boom"] = (out[tier or "boom"] or 0) + 1
		mult += if tier then Rules.tier(tier).mult else 0
	end
	local line = {}
	for _, k in { "boom", 0, 1, 2, 3, 4, 5 } do table.insert(line, `{if k == "boom" then "BOOM" else Rules.tier(k).name} {math.round((out[k] or 0) / 40)}%`) end
	print(string.format("%-9s %s | %.0f s per dip, x%.1f on average", who.name, table.concat(line, "  "), time / 4000, mult / 4000))
end

local function life(who)
	local p = { coins = Config.startCoins, bank = 0, rebirths = 0, shells = 0, pets = {}, equipped = {}, upgrades = {}, index = {}, passes = {} }
	local t, marks, uid, nextEruption, longest, lastNew, dips = 0, {}, 0, 300, 0, 0, 0
	local function mark(k)
		if not marks[k] then
			marks[k] = t
			longest = math.max(longest, t - lastNew)
			lastNew = t
		end
	end
	local function pass(s) p.coins += Rules.income(p) * s; t += s end
	local function equipBest()
		local all = {}
		for id in p.pets do table.insert(all, id) end
		table.sort(all, function(a, b) return Rules.petIncome(p.pets[a]) > Rules.petIncome(p.pets[b]) end)
		p.equipped = {}
		for i, id in all do
			if i <= Rules.slots(p) then table.insert(p.equipped, id) elseif i > 40 then
				p.coins += Rules.sellValue(p.pets[id])
				p.pets[id] = nil
			end
		end
	end
	local function hatch(egg)
		local tier, time = play(who, egg, p)
		dips += 1
		pass(time + who.walk)
		if tier then
			uid += 1
			local id = Rules.rollPet(egg, math.random())
			p.pets["p" .. uid] = { id = id, tier = tier }
			p.index[Rules.indexKey(id, tier)] = true
			if Config.petById[id].rarity == "secret" then mark("first secret") end
			if tier == 5 then mark("first Solar") end
			equipBest()
		else
			p.shells += 1
			if p.shells >= Config.shellsPerEgg then p.shells -= Config.shellsPerEgg; hatch(Rules.shellEgg(p)) end
		end
	end
	while t < HOURS * 3600 do
		if t > nextEruption then
			nextEruption = t + 300
			p.shells += 2
			hatch(Rules.eruptionEgg(p, math.random()))
		end
		local price = Rules.rebirthPrice(p.rebirths)
		if price and p.coins >= price and Rules.income(p) > 0 then
			local keep = Rules.bestPet(p)
			p.pets, p.equipped, p.coins, p.upgrades = { [keep] = p.pets[keep] }, { keep }, Config.startCoins, {}
			p.rebirths += 1
			mark("rebirth " .. p.rebirths)
		end
		-- upgrades that cost less than 2 minutes of income
		for _, u in Config.upgrades do
			local cost = Rules.upgradePrice(u.id, p.upgrades[u.id] or 0)
			if cost and cost <= p.coins and cost < Rules.income(p) * 120 then
				p.coins -= cost
				p.upgrades[u.id] = (p.upgrades[u.id] or 0) + 1
				equipBest()
			end
		end
		-- the best egg they can pay for within 45 seconds, otherwise they keep saving for a moment
		local best
		for i, e in Config.eggs do
			if Rules.eggUnlocked(p, e.id) and Rules.priceFor(p, e.id) <= p.coins + Rules.income(p) * 45 then best = e end
		end
		-- people save up when the next rebirth is close
		if best and price and (price - p.coins) / math.max(1, Rules.income(p)) < 300 and Rules.priceFor(p, best.id) > price * 0.05 then best = nil end
		if best and Rules.priceFor(p, best.id) <= p.coins then
			p.coins -= Rules.priceFor(p, best.id)
			mark(best.name)
			hatch(best.id)
		else
			pass(3)
		end
	end
	marks.longest, marks.dips, marks.book = math.max(longest, t - lastNew), dips * 60, Rules.indexCount(p) * 60
	return marks
end
print(`\n== {HOURS} hours of play without a break: median minutes until something happens for the first time (30 lives)`)
for _, who in people do
	local all = {}
	for _ = 1, 30 do
		for k, v in life(who) do all[k] = all[k] or {}; table.insert(all[k], v / 60) end
	end
	local rows = {}
	for k, list in all do
		table.sort(list)
		if #list >= 15 then table.insert(rows, { k = k, v = list[math.ceil(#list / 2)] }) end
	end
	table.sort(rows, function(a, b) return a.v < b.v end)
	local text = {}
	for _, r in rows do table.insert(text, `{r.k} {string.format("%.1f", r.v)}`) end
	print(who.name .. ": " .. table.concat(text, ", "))
end
