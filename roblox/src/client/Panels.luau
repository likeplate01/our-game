--!strict
-- OWNER: Agent 2. The six windows: eggs, creatures, upgrades, book, rebirth, shop.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Models = require(Shared:WaitForChild("Models")) :: any
local Kit = require("./Kit")
local Sounds = require("./Sounds")
local C = Kit.colors

local Panels = {}
local W, H = 780, 470
local frame: any, title: any, note: any, body: any
local current: string? = nil
local act: any
local state: any = nil
local selected: string? = nil -- uid of the tapped creature
local signature = "" -- what the open window was built from
local live: { () -> () } = {} -- things that follow the coins while a window is open

local TITLES = { eggs = "Eggs", pets = "Your creatures", upgrades = "Upgrades", book = "Creature book", rebirth = "Rebirth", passes = "Shop" }

function Panels.build(root: Instance, actions: any)
	act = actions
	frame = Kit.frame(root, { name = "Panel", pos = UDim2.new(0.5, 40, 0.5, 14), anchor = Vector2.new(0.5, 0.5), w = W, h = H, color = C.panel, corner = 24, stroke = C.ink, z = 8 })
	frame.Active = true -- taps on the window don't reach the world behind it
	frame.Visible = false
	title = Kit.text(frame, { text = "", textSize = 32, x = 24, y = 10, w = 400, h = 44, align = "left", outline = 3 })
	note = Kit.text(frame, { text = "", textSize = 17, pos = UDim2.new(1, -78, 0, 10), anchor = Vector2.new(1, 0), w = 420, h = 44, align = "right", textColor = C.soft })
	Kit.button(frame, { name = "Close", text = "X", textSize = 24, pos = UDim2.new(1, -14, 0, 10), anchor = Vector2.new(1, 0), w = 50, h = 48, color = C.red, corner = 14, onClick = function()
		Panels.close()
	end })
	body = Kit.new("ScrollingFrame", frame, {
		Name = "Body", Position = UDim2.fromOffset(18, 64), Size = UDim2.new(1, -36, 1, -80), BackgroundTransparency = 1, BorderSizePixel = 0,
		ScrollBarThickness = 8, ScrollBarImageColor3 = C.lighter, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
	})
end

local function height(h: number)
	body.CanvasSize = UDim2.fromOffset(0, h)
end
local INNER = W - 36 - 12

---------------------------------------------------------------- eggs

local function eggs()
	note.Text = "Heat makes creatures earn more, not rarer."
	local y = 0
	if state.shells > 0 then
		local row = Kit.frame(body, { y = y, w = INNER, h = 62, color = C.light, corner = 16 })
		Kit.view(row, Kit.icon("shell"), { x = 10, y = 6, w = 50, h = 50 })
		Kit.text(row, { text = "Shells: " .. state.shells .. " of " .. Config.shellsPerEgg, textSize = 22, x = 72, y = 6, w = 300, h = 28, align = "left" })
		Kit.text(row, { text = "You get one for every boom. Good for a free " .. Config.eggById[Rules.shellEgg(state)].name .. ".", textSize = 15, x = 72, y = 33, w = 420, h = 20, align = "left", textColor = C.soft })
		local ready = state.shells >= Config.shellsPerEgg and not state.held
		Kit.button(row, { text = "Use", textSize = 20, x = INNER - 130, y = 8, w = 118, h = 46, color = if ready then C.gold else C.grey, onClick = function()
			if ready then
				Sounds.buy()
				act.send("UseShells")
				Panels.close()
			else
				Sounds.deny()
			end
		end })
		y += 72
	end
	for _, egg in Config.eggs do
		local open = Rules.eggUnlocked(state, egg.id)
		local row = Kit.frame(body, { y = y, w = INNER, h = 118, color = C.light, corner = 16 })
		Kit.view(row, Models.egg(egg.id), { x = 6, y = 6, w = 92, h = 106, zoom = 1.25 })
		Kit.text(row, { text = egg.name, textSize = 22, x = 100, y = 8, w = 200, h = 28, align = "left" })
		for i, petId in egg.pets do
			local pet = Config.petById[petId]
			local r = Config.rarities[pet.rarity]
			local x = 100 + (i - 1) * 112
			local known = false
			for tier = 0, Rules.maxTier do
				known = known or state.index[Rules.indexKey(petId, tier)] == true
			end
			local box = Kit.frame(row, { x = x, y = 38, w = 106, h = 72, color = C.panel, corner = 10 })
			local v = Kit.view(box, Models.pet(petId, 0), { x = 2, y = 2, w = 52, h = 52, zoom = 1.3 })
			if not known then
				v.ImageColor3 = Color3.new(0, 0, 0) -- only a shadow until you own it
			end
			Kit.text(box, { text = string.format("%g%%", pet.chance * 100), textSize = 19, x = 52, y = 6, w = 54, h = 24, textColor = Kit.hex(r.color) })
			Kit.text(box, { text = "$" .. Rules.short(pet.income) .. "/s", textSize = 14, x = 50, y = 30, w = 56, h = 18, textColor = C.soft, outline = 0 })
			Kit.text(box, { text = if known then pet.name else r.name, textSize = 13, x = 2, y = 53, w = 102, h = 17, textColor = Kit.hex(r.color), outline = 0 })
		end
		local price = Rules.priceFor(state, egg.id)
		local b = Kit.button(row, { text = if price == 0 then "Free" else "$" .. Rules.short(price), textSize = 24, x = INNER - 166, y = 34, w = 152, h = 58, color = C.green, silent = true, onClick = function()
			if state.held then
				Sounds.deny()
				act.toast("Dip the egg you already have first.", "info")
			elseif open and act.coins() >= Rules.priceFor(state, egg.id) then
				Sounds.buy()
				act.send("BuyEgg", egg.id)
				Panels.close()
			else
				Sounds.deny()
				act.send("BuyEgg", egg.id) -- the server answers with what's missing
			end
		end })
		if not open then
			b.set("Rebirth " .. egg.rebirths, C.grey)
		else
			table.insert(live, function()
				b.set(b.label.Text, if act.coins() >= Rules.priceFor(state, egg.id) and not state.held then C.green else C.grey)
			end)
		end
		y += 128
	end
	height(y)
end

---------------------------------------------------------------- creatures

local function sortedPets(): { string }
	local uids = {}
	for uid in state.pets do
		table.insert(uids, uid)
	end
	table.sort(uids, function(a: string, b: string): boolean
		local x: number, y: number = Rules.petIncome(state.pets[a]), Rules.petIncome(state.pets[b])
		return if x == y then a < b else x > y
	end)
	return uids
end

local function pets()
	local uids = sortedPets()
	local slots = Rules.slots(state)
	note.Text = #state.equipped .. " of " .. slots .. " on your plot,  " .. #uids .. " of " .. Config.maxPets .. " owned"
	local pet = selected and state.pets[selected]
	local bar = Kit.frame(body, { w = INNER, h = 66, color = C.light, corner = 16 })
	if pet then
		local uid = selected :: string
		local info = Config.petById[pet.id]
		local on = table.find(state.equipped, uid) ~= nil
		Kit.text(bar, { text = Rules.tier(pet.tier).name .. " " .. info.name, textSize = 21, x = 16, y = 8, w = 330, h = 28, align = "left", textColor = Kit.hex(Rules.tier(pet.tier).color) })
		Kit.text(bar, { text = "earns $" .. Rules.short(Rules.petIncome(pet) * Rules.multiplier(state)) .. " per second", textSize = 16, x = 16, y = 36, w = 330, h = 22, align = "left", textColor = C.soft })
		Kit.button(bar, { text = if on then "Take off" else "Put on plot", textSize = 18, x = INNER - 344, y = 9, w = 160, h = 48, color = if on then C.grey else C.green, onClick = function()
			act.send(if on then "Unequip" else "Equip", uid)
		end })
		Kit.button(bar, { text = "Sell  $" .. Rules.short(Rules.sellValue(pet)), textSize = 18, x = INNER - 174, y = 9, w = 160, h = 48, color = C.red, silent = true, onClick = function()
			Sounds.sell()
			selected = nil
			act.send("Sell", uid)
		end })
	else
		Kit.text(bar, { text = if #uids == 0 then "Hatch your first egg to get a creature." else "Tap a creature to move or sell it.", textSize = 19, x = 16, y = 0, w = 460, h = 66, align = "left", textColor = C.soft })
		if #uids > 0 then
			Kit.button(bar, { text = "Best on plot", textSize = 20, x = INNER - 194, y = 9, w = 180, h = 48, color = C.blue, onClick = function()
				act.send("EquipBest")
			end })
		end
	end
	local columns, size, gap = 6, 112, 11
	for i, uid in uids do
		local p = state.pets[uid]
		local info = Config.petById[p.id]
		local tier = Rules.tier(p.tier)
		local on = table.find(state.equipped, uid) ~= nil
		local b = Kit.new("TextButton", body, {
			Name = "Pet", Text = "", AutoButtonColor = false, BackgroundColor3 = if uid == selected then C.lighter else C.light, BorderSizePixel = 0,
			Position = UDim2.fromOffset(((i - 1) % columns) * (size + gap) + 4, 80 + (i - 1) // columns * (size + 26)), Size = UDim2.fromOffset(size, size + 14),
		})
		Kit.corner(b, 14)
		Kit.stroke(b, Kit.hex(Config.rarities[info.rarity].color), 3)
		Kit.view(b, Models.pet(p.id, p.tier), { x = 14, y = 16, w = 84, h = 74, zoom = 1.3 })
		Kit.text(b, { text = tier.name, textSize = 15, x = 0, y = 3, w = size, h = 18, textColor = Kit.hex(tier.color) })
		Kit.text(b, { text = info.name, textSize = 13, x = 0, y = 88, w = size, h = 16, outline = 0 })
		Kit.text(b, { text = "$" .. Rules.short(Rules.petIncome(p)) .. "/s", textSize = 14, x = 0, y = 104, w = size, h = 18, textColor = Kit.hex("#a9f0a4") })
		if on then
			Kit.frame(b, { name = "OnPlot", x = 92, y = 6, w = 14, h = 14, color = C.green, corner = 7, stroke = C.white })
		end
		b.Activated:Connect(function()
			Sounds.click()
			selected = if selected == uid then nil else uid
			Panels.refresh(true)
		end)
	end
	height(80 + math.ceil(#uids / columns) * (size + 26) + 10)
end

---------------------------------------------------------------- upgrades

local function upgrades()
	note.Text = "A rebirth resets these."
	for i, u in Config.upgrades do
		local level = state.upgrades[u.id] or 0
		local price = Rules.upgradePrice(u.id, level)
		local row = Kit.frame(body, { y = (i - 1) * 76, w = INNER, h = 68, color = C.light, corner = 16 })
		Kit.text(row, { text = u.name, textSize = 22, x = 18, y = 8, w = 300, h = 28, align = "left" })
		Kit.text(row, { text = u.desc, textSize = 16, x = 18, y = 36, w = 400, h = 22, align = "left", textColor = C.soft })
		for k = 1, u.max do
			Kit.frame(row, { x = INNER - 190 - (u.max - k + 1) * 17, y = 27, w = 12, h = 14, color = if k <= level then C.gold else C.ink, corner = 4 })
		end
		local b = Kit.button(row, { name = "Buy", text = if price then "$" .. Rules.short(price) else "Max", textSize = 21, x = INNER - 166, y = 9, w = 152, h = 50, color = C.grey, silent = true, onClick = function()
			if price and act.coins() >= price then
				Sounds.tier(level + 1)
			else
				Sounds.deny()
			end
			if price then
				act.send("BuyUpgrade", u.id)
			end
		end })
		table.insert(live, function()
			b.set(b.label.Text, if price and act.coins() >= price then C.green else C.grey)
		end)
	end
	height(#Config.upgrades * 76)
end

---------------------------------------------------------------- book

local function book()
	local count = Rules.indexCount(state)
	local step = Config.indexStep
	note.Text = count .. " of " .. Rules.indexTotal .. " found.  Every " .. step .. ": +" .. math.floor(Config.indexBonus * 100 + 0.5) .. "% coins (now +" .. math.floor(count // step * Config.indexBonus * 100 + 0.5) .. "%)"
	local w, h = 176, 112
	for i, pet in Config.pets do
		local rarity = Config.rarities[pet.rarity]
		local col, row = (i - 1) % 4, (i - 1) // 4
		local box = Kit.frame(body, { x = 3 + col * (w + 7), y = row * (h + 10) + 3, w = w, h = h, color = C.light, corner = 14 })
		local found = 0
		for tier = 0, Rules.maxTier do
			local has = state.index[Rules.indexKey(pet.id, tier)] == true
			if has then
				found += 1
			end
			Kit.frame(box, { x = 92 + (tier % 3) * 25, y = 50 + (tier // 3) * 27, w = 20, h = 22, color = if has then Kit.hex(Rules.tier(tier).color) else C.ink, corner = 7 })
		end
		local v = Kit.view(box, Models.pet(pet.id, 0), { x = 4, y = 26, w = 82, h = 82, zoom = 1.25 })
		if found == 0 then
			v.ImageColor3 = Color3.new(0, 0, 0)
		end
		if found == Rules.maxTier + 1 then
			Kit.stroke(box, C.gold, 3)
		end
		Kit.text(box, { text = if found > 0 then pet.name else "???", textSize = 17, x = 10, y = 5, w = w - 16, h = 22, align = "left", textColor = Kit.hex(rarity.color) })
		Kit.text(box, { text = found .. "/" .. Rules.maxTier + 1, textSize = 14, x = 92, y = 28, w = 70, h = 18, textColor = C.soft, outline = 0 })
	end
	height(math.ceil(#Config.pets / 4) * (h + 10) + 6)
end

---------------------------------------------------------------- rebirth

local function rebirth()
	note.Text = "You have " .. state.rebirths .. (if state.rebirths == 1 then " rebirth" else " rebirths")
	local price = Rules.rebirthPrice(state.rebirths)
	local bonus = Config.rebirthBonus * 100
	Kit.view(body, Kit.icon("rebirth"), { x = 20, y = 10, w = 150, h = 170 })
	Kit.text(body, { text = "Your creatures earn +" .. math.floor((state.rebirths + 1) * bonus) .. "% for good", textSize = 26, x = 190, y = 16, w = 530, h = 34, align = "left", textColor = C.gold, outline = 3 })
	local lines = { "You lose: your coins, your upgrades and all creatures but one", "You keep: your best creature, your book, your shells" }
	for _, egg in Config.eggs do
		if egg.rebirths == state.rebirths + 1 then
			table.insert(lines, "You unlock: the " .. egg.name)
		end
	end
	for i, line in lines do
		Kit.text(body, { text = line, textSize = 19, x = 190, y = 34 + i * 32, w = 530, h = 28, align = "left", textColor = if i == 1 then Kit.hex("#ffb0a5") else Kit.hex("#a9f0a4") })
	end
	if not price then
		Kit.text(body, { text = "You did it all. There is no higher rebirth.", textSize = 26, y = 230, w = INNER, h = 40 })
		height(0)
		return
	end
	local bar = Kit.frame(body, { x = 40, y = 214, w = INNER - 80, h = 36, color = C.ink, corner = 18 })
	local fill = Kit.frame(bar, { size = UDim2.fromScale(0.05, 1), color = C.gold, corner = 18 })
	local text = Kit.text(bar, { text = "", textSize = 19, size = UDim2.fromScale(1, 1) })
	local sure = false
	local b: any
	b = Kit.button(body, { text = "Rebirth", textSize = 28, x = INNER / 2 - 150, y = 274, w = 300, h = 74, color = C.grey, onClick = function()
		if act.coins() < price then
			Sounds.deny()
		elseif not sure then
			sure = true -- a second tap, so nobody loses everything by accident
			b.set("Tap again to do it", C.red)
		else
			Sounds.rebirth()
			act.send("Rebirth")
			Panels.close()
		end
	end })
	table.insert(live, function()
		local coins = act.coins()
		fill.Size = UDim2.fromScale(math.clamp(coins / price, 0.05, 1), 1)
		text.Text = "$" .. Rules.short(math.min(coins, price)) .. " of $" .. Rules.short(price)
		if not sure then
			b.set("Rebirth", if coins >= price then C.gold else C.grey)
		end
	end)
	height(0)
end

---------------------------------------------------------------- shop

local function passes()
	note.Text = "Buy once, keep forever. Everything in the game can be reached without paying."
	local y = 0
	for _, pass in Config.passes do
		local owned = state.passes[pass.key] == true
		if owned or (state.offers and state.offers[pass.key]) then
			local row = Kit.frame(body, { y = y, w = INNER, h = 78, color = C.light, corner = 16 })
			Kit.view(row, Kit.icon(if pass.key == "vip" then "crown" elseif pass.key == "bigplot" then "up" else "coin"), { x = 8, y = 8, w = 62, h = 62 })
			Kit.text(row, { text = pass.name, textSize = 24, x = 82, y = 12, w = 400, h = 30, align = "left" })
			Kit.text(row, { text = pass.desc, textSize = 16, x = 82, y = 42, w = 470, h = 22, align = "left", textColor = C.soft })
			Kit.button(row, { text = if owned then "Yours" else pass.robux .. " Robux", textSize = 20, x = INNER - 166, y = 13, w = 152, h = 52, color = if owned then C.grey else C.green, onClick = function()
				if not owned then
					act.send("BuyPass", pass.key)
				end
			end })
			y += 88
		end
	end
	height(y)
end

---------------------------------------------------------------- opening, closing, refreshing

local BUILD: { [string]: () -> () } = { eggs = eggs, pets = pets, upgrades = upgrades, book = book, rebirth = rebirth, passes = passes }

-- Windows are only rebuilt when something they show has changed, never because of coins alone.
local function sign(): string
	local n = 0
	for _ in state.pets do
		n += 1
	end
	local levels = 0
	for _, l in state.upgrades do
		levels += l
	end
	local owned = 0
	for _, has in state.passes do
		owned += if has then 1 else 0
	end
	return table.concat({ current :: any, n, levels, owned, state.shells, state.rebirths, state.held or "", table.concat(state.equipped, ","), Rules.indexCount(state) }, "|")
end

function Panels.refresh(force: boolean?)
	if not current or not state then
		return
	end
	local s = sign()
	if s == signature and not force then
		return
	end
	local scroll = body.CanvasPosition
	local sameWindow = string.split(signature, "|")[1] == current
	signature = s
	body:ClearAllChildren()
	live = {}
	title.Text = (TITLES :: any)[current]
	BUILD[current]()
	body.CanvasPosition = if sameWindow then scroll else Vector2.zero
	Panels.step()
end

function Panels.step()
	for _, f in live do
		f()
	end
end

function Panels.setState(newState: any)
	state = newState
	if selected and not state.pets[selected] then
		selected = nil
	end
	Panels.refresh()
end

function Panels.open(name: string)
	if not state then
		return
	elseif current == name then
		Panels.close()
		return
	end
	Sounds.open()
	current, selected, signature = name, nil, ""
	frame.Visible = true
	Panels.refresh(true)
	Kit.pop(frame, 0.85)
	act.panelChanged(true)
end

function Panels.close()
	if current then
		current = nil
		frame.Visible = false
		body:ClearAllChildren()
		live = {}
		act.panelChanged(false)
	end
end

function Panels.current(): string?
	return current
end

return Panels
