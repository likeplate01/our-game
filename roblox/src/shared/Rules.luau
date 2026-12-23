--!strict
-- OWNER: Agent 2. The maths of the game: pure functions, no Roblox services, tested in tests/rules.spec.luau.
-- Random numbers are always passed in (0 <= random01 < 1), so results can be tested.
local Config = require("./Config")

export type OwnedPet = { id: string, tier: number }
export type Profile = {
	coins: number,
	rebirths: number,
	shells: number,
	held: string?,
	pets: { [string]: OwnedPet },
	equipped: { string },
	bank: number,
	upgrades: { [string]: number },
	index: { [string]: boolean },
	passes: { [string]: boolean },
}

local Rules = {}

local function clamp(v: number, a: number, b: number): number
	return math.max(a, math.min(b, v))
end

local function level(profile: Profile, id: string): number
	return profile.upgrades[id] or 0
end

-- ---------------------------------------------------------------- lava

-- tier = 0 (Raw) to 5 (Solar)
function Rules.tier(tier: number): Config.Tier
	return Config.tiers[clamp(math.floor(tier), 0, #Config.tiers - 1) + 1]
end
Rules.maxTier = #Config.tiers - 1

-- Heat is counted in "seconds in the lava at normal speed".
function Rules.heatPerSecond(profile: Profile): number
	return 1 + level(profile, "motor") * Config.motorPerLevel
end

function Rules.tierForHeat(heat: number): number
	local best = 0
	for i, t in Config.tiers do
		if heat >= t.at then
			best = i - 1
		end
	end
	return best
end

-- 0 to 1: how far the egg is on its way to the next tier. Solar is always 1.
function Rules.tierProgress(heat: number): number
	local n = Rules.tierForHeat(heat)
	if n >= Rules.maxTier then
		return 1
	end
	local from, to = Rules.tier(n).at, Rules.tier(n + 1).at
	return clamp((heat - from) / (to - from), 0, 1)
end

function Rules.maxCracks(profile: Profile): number
	return Config.baseCracks + level(profile, "shell")
end

-- gap = quiet seconds before the warning starts, warn = seconds of warning, len = seconds the surge hurts
-- eggId = better eggs are wilder and warn a little later
function Rules.nextSurge(tier: number, random01: number, profile: Profile?, eggId: string?): { gap: number, warn: number, len: number }
	local t = Rules.tier(tier)
	local bonus = if profile then level(profile, "sensor") * Config.sensorPerLevel else 0
	local wild = if eggId then Config.eggById[eggId].wild else 0
	return {
		gap = t.gap * (1 + (random01 * 2 - 1) * Config.surgeSpread),
		warn = math.max(Config.minWarn, t.warn + bonus - wild),
		len = Config.surgeLength,
	}
end

-- ---------------------------------------------------------------- eggs and creatures

-- Which creature hatches. The shop shows exactly these chances.
function Rules.rollPet(eggId: string, random01: number): string
	local egg = Config.eggById[eggId]
	local sum = 0
	for _, id in egg.pets do
		sum += Config.petById[id].chance
		if random01 < sum then
			return id
		end
	end
	return egg.pets[1] -- only reachable through rounding
end

function Rules.eggPrice(eggId: string): number
	return Config.eggById[eggId].price
end

function Rules.eggUnlocked(profile: Profile, eggId: string): boolean
	local egg = Config.eggById[eggId]
	return egg ~= nil and profile.rebirths >= egg.rebirths
end

-- Someone with no creature, no egg and too few coins could never play again, so the first egg is free for them.
function Rules.starterIsFree(profile: Profile): boolean
	return next(profile.pets) == nil and profile.held == nil and profile.coins + profile.bank < Config.eggs[1].price
end

function Rules.priceFor(profile: Profile, eggId: string): number
	if eggId == Config.eggs[1].id and Rules.starterIsFree(profile) then
		return 0
	end
	return Rules.eggPrice(eggId)
end

function Rules.petCount(profile: Profile): number
	local n = 0
	for _ in profile.pets do
		n += 1
	end
	return n
end

function Rules.indexKey(petId: string, tier: number): string
	return petId .. ":" .. tier
end

function Rules.indexCount(profile: Profile): number
	local n = 0
	for _, has in profile.index do
		if has then
			n += 1
		end
	end
	return n
end
Rules.indexTotal = #Config.pets * #Config.tiers

-- The best egg this player has already hatched something from. Used for free eggs, so they're never useless.
function Rules.bestKnownEgg(profile: Profile): number
	local best = 1
	for key in profile.index do
		local pet = Config.petById[(string.split(key, ":"))[1]]
		if pet then
			for i, egg in Config.eggs do
				if egg.id == pet.egg and i > best and Rules.eggUnlocked(profile, egg.id) then
					best = i
				end
			end
		end
	end
	return best
end

function Rules.shellEgg(profile: Profile): string
	return Config.eggs[Rules.bestKnownEgg(profile)].id
end

-- Eggs the volcano throws out: your best egg, sometimes one better.
function Rules.eruptionEgg(profile: Profile, random01: number): string
	local i = Rules.bestKnownEgg(profile)
	local better = Config.eggs[i + 1]
	if better and random01 < Config.eruption.betterChance and Rules.eggUnlocked(profile, better.id) then
		return better.id
	end
	return Config.eggs[i].id
end

-- ---------------------------------------------------------------- coins

-- What one creature earns per second, before the player's own bonuses.
function Rules.petIncome(pet: OwnedPet): number
	local p = Config.petById[pet.id]
	return if p then p.income * Rules.tier(pet.tier).mult else 0
end

function Rules.multiplier(profile: Profile): number
	local m = 1 + profile.rebirths * Config.rebirthBonus
	m *= 1 + math.floor(Rules.indexCount(profile) / Config.indexStep) * Config.indexBonus
	if profile.passes.double then
		m *= 2
	end
	return m
end

-- Coins per second of everything on the plot.
function Rules.income(profile: Profile): number
	local sum = 0
	for _, uid in profile.equipped do
		local pet = profile.pets[uid]
		if pet then
			sum += Rules.petIncome(pet)
		end
	end
	return sum * Rules.multiplier(profile)
end

function Rules.offlineSeconds(profile: Profile): number
	return (Config.offlineBaseHours + level(profile, "offline")) * 3600
end

function Rules.offlineCoins(profile: Profile, seconds: number): number
	local s = clamp(seconds, 0, Rules.offlineSeconds(profile))
	return math.floor(Rules.income(profile) * s * Config.offlineRate)
end

function Rules.sellValue(pet: OwnedPet): number
	return math.max(1, math.floor(Rules.petIncome(pet) * Config.sellSeconds))
end

function Rules.slots(profile: Profile): number
	return Config.baseSlots + level(profile, "slots") + (if profile.passes.bigplot then Config.bigPlotSlots else 0)
end

-- Price of the NEXT level, or nil when it's maxed out. levelNow = the level the player has.
function Rules.upgradePrice(id: string, levelNow: number): number?
	local u = Config.upgradeById[id]
	if not u or levelNow >= u.max then
		return nil
	end
	return math.floor(u.price * u.growth ^ levelNow)
end

function Rules.rebirthPrice(rebirths: number): number?
	if rebirths >= Config.maxRebirths then
		return nil
	end
	return math.floor(Config.rebirthPrice * Config.rebirthGrowth ^ rebirths)
end

-- A rebirth resets coins, creatures and upgrades, but you keep your best creature, the book, shells and passes.
-- Returns the uid to keep.
function Rules.bestPet(profile: Profile): string?
	local best: string?, bestIncome = nil, -1
	for uid, pet in profile.pets do
		local v = Rules.petIncome(pet)
		if v > bestIncome or (v == bestIncome and best ~= nil and uid < best) then
			best, bestIncome = uid, v
		end
	end
	return best
end

-- ---------------------------------------------------------------- text

local SUFFIX = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc" }

-- 1234 -> "1.23K", 4000 -> "4K"
function Rules.short(n: number): string
	if n < 1000 then
		return if n < 10 and n % 1 > 0.049 then string.format("%.1f", n) else tostring(math.floor(n))
	end
	local i = 1
	while n >= 1000 and i < #SUFFIX do
		n /= 1000
		i += 1
	end
	local digits = if n < 10 then 2 elseif n < 100 then 1 else 0
	local p = 10 ^ digits
	local text = string.format("%." .. digits .. "f", math.floor(n * p + 1e-6) / p)
	if digits > 0 then
		text = string.gsub(string.gsub(text, "0+$", ""), "%.$", "") -- "4.00" -> "4"
	end
	return text .. SUFFIX[i]
end

return Rules
