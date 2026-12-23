--!strict
-- OWNER: Agent 2. Every number and name of the game. No Roblox types in here, so it also runs in tests.
-- Colours are hex strings: "#rrggbb".

export type Look = { body: string, color: string, accent: string, size: number?, extras: { string }? }
export type Pet = { id: string, name: string, egg: string, rarity: string, chance: number, income: number, look: Look }
export type Egg = { id: string, name: string, price: number, rebirths: number, wild: number, color: string, spots: string, pets: { string } }
export type Tier = { id: string, name: string, at: number, mult: number, gap: number, warn: number, color: string }
export type Upgrade = { id: string, name: string, desc: string, max: number, price: number, growth: number }
export type Pass = { key: string, name: string, desc: string, id: number, robux: number }

local Config = {}

Config.gameName = "Dip an Egg in Lava"
Config.startCoins = 55 -- enough for two eggs, so the first minute has no waiting
Config.maxPets = 60 -- creatures a player can own, on the plot or not

-- Heat levels. at = seconds the egg must have spent IN the lava. mult = how much more the creature earns.
-- gap = seconds between two lava surges, warn = how long a surge is announced before it hits.
-- Tier numbers are 0 (Raw) to 5 (Solar), so use Rules.tier(n) instead of indexing this list yourself.
Config.tiers = {
	{ id = "raw", name = "Raw", at = 0, mult = 1, gap = 2.4, warn = 1.10, color = "#cfc6b4" },
	{ id = "warm", name = "Warm", at = 1.5, mult = 1.5, gap = 2.1, warn = 0.92, color = "#ffd23f" },
	{ id = "hot", name = "Hot", at = 4, mult = 2.5, gap = 1.8, warn = 0.78, color = "#ff9a2e" },
	{ id = "glowing", name = "Glowing", at = 8, mult = 4, gap = 1.5, warn = 0.66, color = "#ff5a36" },
	{ id = "molten", name = "Molten", at = 13, mult = 7, gap = 1.2, warn = 0.55, color = "#ff2e63" },
	{ id = "solar", name = "Solar", at = 20, mult = 12, gap = 1.2, warn = 0.55, color = "#fff6c9" },
} :: { Tier }
Config.surgeLength = 0.45 -- seconds a surge hurts
Config.surgeSpread = 0.3 -- the gap varies by up to this share in both directions
Config.minWarn = 0.5 -- never shorter, or players with lag can't react
Config.baseCracks = 3 -- this many cracks and the egg goes BOOM

Config.shellsPerEgg = 5 -- a boom gives 1 shell, this many make a free egg

export type Rarity = { name: string, chance: number, income: number, color: string }
Config.rarities = {
	common = { name = "Common", chance = 0.60, income = 1, color = "#c9d1d9" },
	uncommon = { name = "Uncommon", chance = 0.28, income = 2, color = "#5fd06a" },
	rare = { name = "Rare", chance = 0.10, income = 5, color = "#4aa8ff" },
	secret = { name = "Secret", chance = 0.02, income = 20, color = "#ff6bf0" },
} :: { [string]: Rarity }
Config.rarityOrder = { "common", "uncommon", "rare", "secret" }

-- income = coins per second of a Raw common creature from this egg
-- wild = seconds taken off every surge warning, so better eggs are harder to dip
local eggs = {
	{ id = "pebble", name = "Pebble Egg", price = 25, rebirths = 0, wild = 0, income = 0.5, color = "#9a948a", spots = "#6d675e" },
	{ id = "mossy", name = "Mossy Egg", price = 400, rebirths = 0, wild = 0, income = 3, color = "#6fae4e", spots = "#3f7031" },
	{ id = "frost", name = "Frost Egg", price = 10000, rebirths = 0, wild = 0.01, income = 18, color = "#a9e4ff", spots = "#ffffff" },
	{ id = "snack", name = "Snack Egg", price = 300000, rebirths = 0, wild = 0.02, income = 110, color = "#f0c27a", spots = "#d9573a" },
	{ id = "storm", name = "Storm Egg", price = 10000000, rebirths = 0, wild = 0.03, income = 700, color = "#5866c9", spots = "#ffe45c" },
	{ id = "star", name = "Star Egg", price = 400000000, rebirths = 1, wild = 0.04, income = 4500, color = "#2b2f77", spots = "#fff3a8" },
	{ id = "void", name = "Void Egg", price = 15000000000, rebirths = 3, wild = 0.05, income = 30000, color = "#241433", spots = "#b14bff" },
}

-- Four creatures per egg, in the order of rarityOrder. extras are little parts that Models.luau adds.
local creatures: { [string]: { { id: string, name: string, look: Look } } } = {
	pebble = {
		{ id = "pebblit", name = "Pebblit", look = { body = "blob", color = "#a39d92", accent = "#6d675e", extras = { "ears" } } },
		{ id = "mudsnout", name = "Mudsnout", look = { body = "quad", color = "#8a6a4a", accent = "#d99a8a", extras = { "snout", "ears" } } },
		{ id = "gravelbug", name = "Gravelbug", look = { body = "bug", color = "#5d6470", accent = "#c7b48a", extras = { "horn" } } },
		{ id = "geodon", name = "Geodon", look = { body = "quad", color = "#7a7685", accent = "#b85cff", size = 1.25, extras = { "crystals", "tail" } } },
	},
	mossy = {
		{ id = "sproutling", name = "Sproutling", look = { body = "blob", color = "#8bd06a", accent = "#4c8a35", extras = { "leaf" } } },
		{ id = "ferntoad", name = "Ferntoad", look = { body = "toad", color = "#5da04a", accent = "#e2e87a", extras = { "leaf" } } },
		{ id = "barkhound", name = "Barkhound", look = { body = "quad", color = "#8a5f3a", accent = "#6fae4e", extras = { "ears", "tail", "snout" } } },
		{ id = "elderbloom", name = "Elderbloom", look = { body = "golem", color = "#5b4632", accent = "#ff8fc4", size = 1.3, extras = { "leaf", "crown" } } },
	},
	frost = {
		{ id = "snowpuff", name = "Snowpuff", look = { body = "blob", color = "#f4fbff", accent = "#a9e4ff", extras = { "ears", "tail" } } },
		{ id = "icicrab", name = "Icicrab", look = { body = "bug", color = "#7fcdf2", accent = "#e8fbff", extras = { "claws" } } },
		{ id = "glacierfox", name = "Glacierfox", look = { body = "quad", color = "#d4f1ff", accent = "#4aa8ff", extras = { "ears", "tail", "snout" } } },
		{ id = "aurorawl", name = "Aurorawl", look = { body = "bird", color = "#7ae7c7", accent = "#b48bff", size = 1.3, extras = { "crown", "glow" } } },
	},
	snack = {
		{ id = "croissantcrab", name = "Croissant Crab", look = { body = "bug", color = "#d9964a", accent = "#f7d9a0", extras = { "claws" } } },
		{ id = "tacotoad", name = "Taco Toad", look = { body = "toad", color = "#f2c14e", accent = "#7ccf5a", extras = { "leaf" } } },
		{ id = "bobabear", name = "Boba Bear", look = { body = "golem", color = "#c99a6b", accent = "#3b2418", extras = { "ears", "snout" } } },
		{ id = "shawarmashark", name = "Shawarma Shark", look = { body = "shark", color = "#c4703a", accent = "#f4ead2", size = 1.4, extras = { "wrap" } } },
	},
	storm = {
		{ id = "sparkmouse", name = "Sparkmouse", look = { body = "quad", color = "#ffe45c", accent = "#5866c9", size = 0.85, extras = { "ears", "tail" } } },
		{ id = "thundergoat", name = "Thundergoat", look = { body = "quad", color = "#8f98d8", accent = "#ffe45c", extras = { "horns", "snout" } } },
		{ id = "cloudwhale", name = "Cloudwhale", look = { body = "whale", color = "#dfe6ff", accent = "#7a86e0", size = 1.2 } },
		{ id = "tempestag", name = "Tempestag", look = { body = "quad", color = "#3d4794", accent = "#7ffcff", size = 1.4, extras = { "horns", "crystals", "glow" } } },
	},
	star = {
		{ id = "cometcat", name = "Cometcat", look = { body = "quad", color = "#4a4fb8", accent = "#fff3a8", extras = { "ears", "tail" } } },
		{ id = "moonmoth", name = "Moonmoth", look = { body = "bug", color = "#cfc7ff", accent = "#8f7dff", extras = { "wings" } } },
		{ id = "orbitoad", name = "Orbitoad", look = { body = "toad", color = "#3a7bd5", accent = "#ffb84a", extras = { "ring" } } },
		{ id = "supernowl", name = "Supernowl", look = { body = "bird", color = "#fff3a8", accent = "#ff6a3d", size = 1.45, extras = { "crown", "ring", "glow" } } },
	},
	void = {
		{ id = "shadeling", name = "Shadeling", look = { body = "blob", color = "#3a2352", accent = "#d9a6ff", extras = { "horns" } } },
		{ id = "voidjelly", name = "Voidjelly", look = { body = "jelly", color = "#7a35c9", accent = "#ff8bf5", extras = { "glow" } } },
		{ id = "nullhound", name = "Nullhound", look = { body = "quad", color = "#15101f", accent = "#b14bff", size = 1.2, extras = { "ears", "tail", "snout", "glow" } } },
		{ id = "eclipserpent", name = "Eclipserpent", look = { body = "snake", color = "#0d0a14", accent = "#ffb03a", size = 1.7, extras = { "horns", "ring", "glow" } } },
	},
}

Config.eggs = {} :: { Egg } -- cheapest first
Config.eggById = {} :: { [string]: Egg }
Config.pets = {} :: { Pet }
Config.petById = {} :: { [string]: Pet }

for _, e in eggs do
	local egg: Egg = { id = e.id, name = e.name, price = e.price, rebirths = e.rebirths, wild = e.wild, color = e.color, spots = e.spots, pets = {} }
	for i, c in creatures[e.id] do
		local rarity = Config.rarityOrder[i]
		local r = Config.rarities[rarity]
		local pet: Pet = { id = c.id, name = c.name, egg = e.id, rarity = rarity, chance = r.chance, income = e.income * r.income, look = c.look }
		table.insert(egg.pets, pet.id)
		table.insert(Config.pets, pet)
		Config.petById[pet.id] = pet
	end
	table.insert(Config.eggs, egg)
	Config.eggById[egg.id] = egg
end

-- Bought with coins, reset by a rebirth. price = first level, growth = factor per level.
Config.upgrades = {
	{ id = "slots", name = "Bigger Plot", desc = "+1 creature on your plot", max = 8, price = 200, growth = 5 },
	{ id = "shell", name = "Tough Shell", desc = "Eggs survive 1 more crack", max = 2, price = 40000, growth = 60 },
	{ id = "motor", name = "Crane Motor", desc = "Eggs heat up 10% faster", max = 5, price = 800, growth = 8 },
	{ id = "sensor", name = "Lava Sensor", desc = "Surges are announced 0.02 seconds earlier", max = 5, price = 1500, growth = 9 },
	{ id = "offline", name = "Night Shift", desc = "+1 hour of coins while you're away", max = 6, price = 3000, growth = 6 },
} :: { Upgrade }
Config.upgradeById = {} :: { [string]: Upgrade }
for _, u in Config.upgrades do
	Config.upgradeById[u.id] = u
end
Config.baseSlots = 4
Config.bigPlotSlots = 3 -- from the Huge Plot pass
Config.sensorPerLevel = 0.02
Config.motorPerLevel = 0.10
Config.offlineBaseHours = 2
Config.offlineRate = 0.5 -- share of the normal income while away

Config.rebirthPrice = 80000000
Config.rebirthGrowth = 3
Config.rebirthBonus = 0.75 -- +75% coins each
Config.maxRebirths = 20

Config.indexStep = 10 -- every 10 entries in the collection book ...
Config.indexBonus = 0.05 -- ... give +5% coins for good
Config.sellSeconds = 30 -- selling a creature pays this many seconds of its income

Config.eruption = { every = 300, warning = 10, duration = 25, eggsPerPlayer = 3, betterChance = 0.2 }

-- One-time passes. Fair by design: nothing random is ever sold, no coins, no luck, no second chance after a boom.
-- id = 0 means "not created yet", then the button stays hidden. Our human fills these in after publishing.
Config.passes = {
	{ key = "vip", name = "VIP", desc = "Golden crane, golden sign and a sparkle trail. Looks only.", id = 0, robux = 79 },
	{ key = "autocollect", name = "Auto Collect", desc = "Coins go straight to you.", id = 0, robux = 99 },
	{ key = "bigplot", name = "Huge Plot", desc = "+3 creatures on your plot.", id = 0, robux = 149 },
	{ key = "double", name = "2x Coins", desc = "Your creatures earn double.", id = 0, robux = 199 },
} :: { Pass }

return Config
