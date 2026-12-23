--!strict
-- OWNER: Agent 1. The server decides everything. Clients only send wishes, which are checked here.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Net = require(Shared:WaitForChild("Net")) :: any
local Data = require(script:WaitForChild("Data"))
local DipGame = require(script:WaitForChild("DipGame"))
local Passes = require(script:WaitForChild("Passes"))
local World = require(script:WaitForChild("World"))

type Session = {
	player: Player, data: Data.Session, profile: any, plot: number, settledAt: number, dip: DipGame.Dip?,
	offers: { [string]: boolean }, ready: boolean, eruptionPicks: number, calls: { [string]: { count: number, from: number } },
}
local sessions: { [Player]: Session } = {}
local random = Random.new()

local function now(): number
	return workspace:GetServerTimeNow()
end
local function toast(player: Player, text: string, kind: string)
	Net.event("Toast"):FireClient(player, text, kind)
end

---------------------------------------------------------------- coins and state

-- Creatures earn all the time, but it's only added up when something needs the number.
local function settle(s: Session)
	local t = now()
	local amount = Rules.income(s.profile) * math.max(0, t - s.settledAt)
	s.settledAt = t
	if amount > 0 then
		if s.profile.passes.autocollect then
			s.profile.coins += amount
			s.profile.earned += amount
		else
			s.profile.bank += amount
		end
	end
end

local function updateStats(s: Session)
	local stats = s.player:FindFirstChild("leaderstats") :: any
	if stats then
		stats.Coins.Value = math.floor(s.profile.coins)
		stats.Rebirths.Value = s.profile.rebirths
	end
end

local function sendState(s: Session)
	if not s.ready then
		return
	end
	local p = s.profile
	Net.event("State"):FireClient(s.player, {
		coins = p.coins, earned = p.earned, rebirths = p.rebirths, shells = p.shells, held = p.held,
		pets = p.pets, equipped = p.equipped, bank = p.bank, upgrades = p.upgrades, index = p.index, passes = p.passes,
		hatched = p.hatched, booms = p.booms, bestTier = p.bestTier,
		income = Rules.income(p), -- per second. bank (or coins with autocollect) keeps growing by this since `at`
		at = s.settledAt, plot = s.plot, offers = s.offers, dipping = s.dip ~= nil, saving = s.data.canSave,
	})
	updateStats(s)
end

local function collect(s: Session)
	settle(s)
	local amount = math.floor(s.profile.bank)
	if amount >= 1 then
		s.profile.bank -= amount
		s.profile.coins += amount
		s.profile.earned += amount
		sendState(s)
	end
end

---------------------------------------------------------------- dipping

local function tellAll(s: Session, event: any)
	event.userId = s.player.UserId
	event.egg = if s.dip then s.dip.egg else event.egg
	Net.event("Dip"):FireAllClients(event)
end

local function startInfo(s: Session, dip: DipGame.Dip): any
	return {
		phase = "start", userId = s.player.UserId, egg = dip.egg, plot = s.plot, startTime = dip.startTime, maxCracks = dip.maxCracks,
		cracks = dip.cracks, tier = dip.tier, heat = dip.heat, heatRate = dip.heatRate, down = dip.down, lift = dip.lift, sink = DipGame.SINK,
	}
end

local function finishDip(s: Session, event: any)
	local dip, p = s.dip :: DipGame.Dip, s.profile
	settle(s)
	p.held = nil
	if event.phase == "boom" then
		p.shells += 1
		p.booms += 1
	else
		local petId = Rules.rollPet(dip.egg, random:NextNumber())
		local uid = tostring(p.nextUid)
		p.nextUid += 1
		p.pets[uid] = { id = petId, tier = dip.tier }
		p.hatched += 1
		p.bestTier = math.max(p.bestTier, dip.tier)
		local key = Rules.indexKey(petId, dip.tier)
		event.pet, event.uid, event.new = petId, uid, p.index[key] ~= true
		p.index[key] = true
		if #p.equipped < Rules.slots(p) then
			table.insert(p.equipped, uid)
			event.placed = true
		end
		World.showPets(s.plot, p)
	end
	tellAll(s, event)
	s.dip = nil
	World.setEgg(s.plot, nil)
	sendState(s)
	if event.pet then
		local pet = Config.petById[event.pet]
		if pet.rarity == "secret" or dip.tier == DipGame.MAX_TIER then
			for _, other in sessions do
				if other ~= s then
					toast(other.player, `{s.player.DisplayName} hatched a {Rules.tier(dip.tier).name} {pet.name}!`, "big")
				end
			end
		end
	end
end

local function handle(s: Session, events: { any })
	for _, event in events do
		if event.phase == "boom" or event.phase == "hatched" then
			finishDip(s, event)
		else
			tellAll(s, event)
		end
	end
end

RunService.Heartbeat:Connect(function()
	local t = now()
	for _, s in sessions do
		if s.dip then
			handle(s, DipGame.step(s.dip, t))
		end
	end
end)

---------------------------------------------------------------- what players may ask for

-- Runs fn for a loaded player, at most `limit` times per second, so nobody can flood the server.
local function on(name: string, limit: number, fn: (s: Session, ...any) -> ())
	Net.event(name).OnServerEvent:Connect(function(player: Player, ...: any)
		local s = sessions[player]
		if not s then
			return
		end
		local c = s.calls[name]
		if not c or os.clock() - c.from >= 1 then
			c = { count = 0, from = os.clock() }
			s.calls[name] = c
		end
		c.count += 1
		if c.count <= limit then
			fn(s, ...)
		end
	end)
end

on("Ready", 2, function(s)
	s.ready = true
	settle(s)
	sendState(s)
	for _, other in sessions do
		if other.dip then
			Net.event("Dip"):FireClient(s.player, startInfo(other, other.dip))
		end
	end
end)

on("BuyEgg", 5, function(s, eggId)
	local p = s.profile
	if type(eggId) ~= "string" or not Config.eggById[eggId] then
		return
	elseif p.held or s.dip then
		toast(s.player, "Dip the egg you already have first.", "info")
		return
	elseif not Rules.eggUnlocked(p, eggId) then
		local need = Config.eggById[eggId].rebirths
		toast(s.player, `You need {need} rebirth{if need == 1 then "" else "s"} for this egg.`, "info")
		return
	end
	settle(s)
	local price = Rules.priceFor(p, eggId)
	if p.coins < price then
		toast(s.player, `You need {Rules.short(price - p.coins)} more coins.`, "info")
		return
	end
	p.coins -= price
	p.held = eggId
	sendState(s)
end)

on("UseShells", 3, function(s)
	local p = s.profile
	if p.held or s.dip then
		toast(s.player, "Dip the egg you already have first.", "info")
	elseif p.shells >= Config.shellsPerEgg then
		p.shells -= Config.shellsPerEgg
		p.held = Rules.shellEgg(p)
		sendState(s)
	end
end)

on("StartDip", 3, function(s)
	local p = s.profile
	if not p.held or s.dip then
		return
	elseif Rules.petCount(p) >= Config.maxPets then
		toast(s.player, "Your storage is full. Sell a creature first.", "info")
		return
	end
	local dip = DipGame.new(p.held, Rules, p, function()
		return random:NextNumber()
	end, now())
	s.dip = dip
	World.setEgg(s.plot, dip.egg)
	Net.event("Dip"):FireAllClients(startInfo(s, dip))
	sendState(s)
end)

on("Hold", 20, function(s, down, t)
	if not s.dip or type(down) ~= "boolean" then
		return
	end
	local time = now()
	if type(t) ~= "number" or t ~= t then
		t = time
	end
	local event = DipGame.hold(s.dip, down, t, time)
	if event then
		tellAll(s, event)
	end
end)

on("Hatch", 5, function(s)
	if s.dip then
		handle(s, DipGame.hatch(s.dip, now()))
	end
end)

on("Equip", 15, function(s, uid)
	local p = s.profile
	if type(uid) ~= "string" or not p.pets[uid] or table.find(p.equipped, uid) then
		return
	elseif #p.equipped >= Rules.slots(p) then
		toast(s.player, "Your plot is full. Take a creature off it first.", "info")
		return
	end
	settle(s)
	table.insert(p.equipped, uid)
	World.showPets(s.plot, p)
	sendState(s)
end)

on("Unequip", 15, function(s, uid)
	local i = type(uid) == "string" and table.find(s.profile.equipped, uid)
	if i then
		settle(s)
		table.remove(s.profile.equipped, i)
		World.showPets(s.plot, s.profile)
		sendState(s)
	end
end)

on("EquipBest", 3, function(s)
	local p = s.profile
	settle(s)
	local uids: { string } = {}
	for uid in p.pets do
		table.insert(uids, uid)
	end
	table.sort(uids, function(a: string, b: string): boolean
		local x: number, y: number = Rules.petIncome(p.pets[a]), Rules.petIncome(p.pets[b])
		return if x == y then a < b else x > y
	end)
	table.clear(p.equipped)
	for i = 1, math.min(#uids, Rules.slots(p)) do
		p.equipped[i] = uids[i]
	end
	World.showPets(s.plot, p)
	sendState(s)
end)

on("Sell", 15, function(s, uid)
	local p = s.profile
	local pet = type(uid) == "string" and p.pets[uid]
	if not pet then
		return
	end
	settle(s)
	local value = Rules.sellValue(pet)
	p.coins += value
	p.earned += value
	p.pets[uid] = nil
	local i = table.find(p.equipped, uid)
	if i then
		table.remove(p.equipped, i)
		World.showPets(s.plot, p)
	end
	sendState(s)
end)

on("Collect", 5, function(s)
	if World.near(s.player, s.plot, "Collect", 40) then
		collect(s)
	end
end)

on("BuyUpgrade", 10, function(s, id)
	local p = s.profile
	if type(id) ~= "string" or not Config.upgradeById[id] then
		return
	end
	local level = p.upgrades[id] or 0
	local price = Rules.upgradePrice(id, level)
	if not price then
		return
	end
	settle(s)
	if p.coins < price then
		toast(s.player, `You need {Rules.short(price - p.coins)} more coins.`, "info")
		return
	end
	p.coins -= price
	p.upgrades[id] = level + 1
	World.showPets(s.plot, p)
	sendState(s)
end)

on("Rebirth", 2, function(s)
	local p = s.profile
	local price = Rules.rebirthPrice(p.rebirths)
	settle(s)
	if not price or s.dip or p.coins < price then
		return
	end
	local keep = Rules.bestPet(p)
	p.pets = if keep then { [keep] = p.pets[keep] } else {}
	p.equipped = if keep then { keep } else {}
	p.coins, p.bank, p.upgrades, p.held = Config.startCoins, 0, {}, nil
	p.rebirths += 1
	World.showPets(s.plot, p)
	sendState(s)
	for _, other in sessions do
		toast(other.player, if other == s then `Rebirth {p.rebirths}! You earn {math.floor(p.rebirths * Config.rebirthBonus * 100)}% more for good.` else `{s.player.DisplayName} reached rebirth {p.rebirths}!`, "big")
	end
end)

on("BuyPass", 2, function(s, key)
	if type(key) == "string" and not s.profile.passes[key] then
		Passes.prompt(s.player, key, s.offers)
	end
end)

Passes.onBought(function(player, key)
	local s = sessions[player]
	if s then
		settle(s)
		s.profile.passes[key] = true
		player:SetAttribute("VIP", s.profile.passes.vip == true)
		World.showPets(s.plot, s.profile)
		sendState(s)
		toast(player, "Thank you! It's active right now.", "big")
	end
end)

---------------------------------------------------------------- joining and leaving

local function join(player: Player)
	local plot = World.claim(player)
	if not plot then
		player:Kick("This server is full. Please join another one.")
		return
	end
	local data = Data.load(player.UserId, Config.startCoins)
	if player.Parent ~= Players then
		Data.save(data, true)
		World.release(plot)
		return
	end
	local p = data.profile :: any
	-- Forget creatures and eggs that no longer exist in the config
	for uid, pet in p.pets do
		if not Config.petById[pet.id] then
			p.pets[uid] = nil
		end
	end
	for i = #p.equipped, 1, -1 do
		if not p.pets[p.equipped[i]] then
			table.remove(p.equipped, i)
		end
	end
	if p.held and not Config.eggById[p.held] then
		p.held = nil
	end
	p.passes = Passes.owned(player)
	while #p.equipped > Rules.slots(p) do
		table.remove(p.equipped)
	end
	local s: Session = {
		player = player, data = data, profile = p, plot = plot, settledAt = now(), dip = nil, offers = Passes.offers(player),
		ready = false, eruptionPicks = 0, calls = {},
	}
	if player.Parent ~= Players then
		Data.save(data, true)
		World.release(plot)
		return
	end

	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	local coins = Instance.new("NumberValue")
	coins.Name = "Coins"
	coins.Parent = stats
	local rebirths = Instance.new("IntValue")
	rebirths.Name = "Rebirths"
	rebirths.Parent = stats
	stats.Parent = player

	player:SetAttribute("Plot", plot)
	player:SetAttribute("VIP", p.passes.vip == true)
	sessions[player] = s
	updateStats(s)
	World.showPets(plot, p)
	if player.Character then
		task.spawn(World.spawnCharacter, player, player.Character, plot)
	end
	player.CharacterAdded:Connect(function(character)
		World.spawnCharacter(player, character, plot)
	end)

	local away = os.time() - p.lastSeen
	local offline = if data.isNew then 0 else Rules.offlineCoins(p, away)
	if away > 60 and offline >= 1 then
		p.bank += offline
		s.eruptionPicks = 0
		player:SetAttribute("OfflineCoins", offline) -- the client shows this once as a welcome back message
	end
	if not data.canSave and not RunService:IsStudio() then
		toast(player, "Roblox can't load your save right now. Please rejoin later, this visit won't be saved.", "error")
	end
	sendState(s)
end

local function leave(player: Player)
	local s = sessions[player]
	if not s then
		return
	end
	sessions[player] = nil
	settle(s)
	if s.dip then
		Net.event("Dip"):FireAllClients({ phase = "gone", userId = player.UserId, egg = s.dip.egg })
	end
	World.release(s.plot)
	s.profile.passes = nil -- checked again on every visit
	Data.save(s.data, true)
end

World.build()
World.onCollectPad(function(player)
	local s = sessions[player]
	if s then
		collect(s)
	end
end)
World.onLava(function(player)
	local s = sessions[player]
	if s then
		World.sendHome(player, s.plot)
		toast(player, "Eggs like lava. You don't.", "info")
	end
end)
Players.PlayerAdded:Connect(join)
Players.PlayerRemoving:Connect(leave)
for _, player in Players:GetPlayers() do
	task.spawn(join, player)
end

---------------------------------------------------------------- background jobs

task.spawn(function() -- autosave
	while true do
		task.wait(90)
		for player, s in sessions do
			settle(s)
			local passes = s.profile.passes
			local copy = table.clone(s.profile)
			copy.passes = nil
			local ok = Data.save({ profile = copy, canSave = s.data.canSave, key = s.data.key, isNew = false }, false)
			s.profile.passes = passes
			if not ok then
				s.data.canSave = false
				player:Kick("Your save was opened on another server. Please rejoin.")
			end
			task.wait(1)
		end
	end
end)

task.spawn(function() -- keeps the numbers on the plots and the leaderboard moving
	while true do
		task.wait(1)
		for _, s in sessions do
			settle(s)
			updateStats(s)
			World.setNumbers(s.plot, Rules.short(Rules.income(s.profile)), Rules.short(s.profile.bank))
		end
	end
end)

task.spawn(function() -- volcano eruptions
	local e = Config.eruption
	while true do
		task.wait(e.every - e.warning)
		Net.event("Eruption"):FireAllClients({ phase = "warn", at = now() + e.warning })
		task.wait(e.warning)
		local players = 0
		for _, s in sessions do
			s.eruptionPicks = 0
			players += 1
		end
		Net.event("Eruption"):FireAllClients({ phase = "start", untilTime = now() + e.duration })
		if players > 0 then
			World.throwEggs(players * e.eggsPerPlayer, e.duration, function(player)
				local s = sessions[player]
				if not s or s.eruptionPicks >= e.eggsPerPlayer then
					return false
				end
				s.eruptionPicks += 1
				if s.profile.held or s.dip then
					s.profile.shells += 1
					toast(player, "Your hands are full, so you get a shell.", "good")
				else
					s.profile.held = Rules.eruptionEgg(s.profile, random:NextNumber())
					toast(player, `You caught a free {Config.eggById[s.profile.held].name}!`, "good")
				end
				sendState(s)
				return true
			end)
		end
		task.wait(e.duration)
		Net.event("Eruption"):FireAllClients({ phase = "end" })
	end
end)

game:BindToClose(function()
	if RunService:IsStudio() then
		return
	end
	local open = 0
	for player in table.clone(sessions) do
		open += 1
		task.spawn(function()
			leave(player)
			open -= 1
		end)
	end
	local start = os.clock()
	while open > 0 and os.clock() - start < 25 do
		task.wait(0.1)
	end
end)
