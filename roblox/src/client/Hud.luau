--!strict
-- OWNER: Agent 2. Everything that's always on the screen: coins, menu buttons, the big action button, the dipping controls,
-- messages, and the cards after a hatch or a boom.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Models = require(Shared:WaitForChild("Models")) :: any
local Kit = require("./Kit")
local Dips = require("./Dips")
local Sounds = require("./Sounds")
local C = Kit.colors

-- What the main script gives us
export type Actions = {
	send: (name: string, ...any) -> (), open: (panel: string) -> (), hold: (down: boolean) -> (), hatch: () -> (),
	coins: () -> number, bank: () -> number, toggleSound: () -> boolean,
}

local Hud = {}
local ui: any = {}
local act: Actions
local state: any = nil
local quickEgg = Config.eggs[1].id
local card: any = nil
local shownCoins = 0

local function now(): number
	return workspace:GetServerTimeNow()
end

---------------------------------------------------------------- building

local MENU = {
	{ id = "eggs", text = "Eggs", color = C.orange },
	{ id = "pets", text = "Creatures", color = C.green },
	{ id = "upgrades", text = "Upgrades", color = C.blue },
	{ id = "book", text = "Book", color = C.red },
	{ id = "rebirth", text = "Rebirth", color = Kit.hex("#b14bff") },
	{ id = "passes", text = "Shop", color = C.gold },
}

local function menuPicture(id: string): Model
	if id == "eggs" then
		return Models.egg("mossy")
	elseif id == "pets" then
		return Models.pet("sparkmouse", 0)
	end
	return Kit.icon(({ upgrades = "up", book = "book", rebirth = "rebirth", passes = "crown" } :: any)[id])
end

function Hud.build(root: Instance, actions: Actions)
	act = actions
	ui.root = root

	-- Coins
	local top = Kit.frame(root, { name = "Coins", pos = UDim2.new(0.5, 0, 0, 6), anchor = Vector2.new(0.5, 0), w = 270, h = 56, color = C.ink, clear = 0.15, corner = 28 })
	Kit.view(top, Kit.icon("coin"), { x = 6, y = 4, w = 48, h = 48, zoom = 1.45 })
	ui.coins = Kit.text(top, { text = "0", textSize = 34, x = 56, y = 2, w = 206, h = 34, textColor = C.gold })
	ui.income = Kit.text(top, { text = "", textSize = 16, x = 56, y = 34, w = 206, h = 18, textColor = Kit.hex("#a9f0a4") })
	ui.top = top

	-- Menu on the left, two columns
	local menu = Kit.frame(root, { name = "Menu", pos = UDim2.new(0, 12, 0.5, 14), anchor = Vector2.new(0, 0.5), w = 172, h = 276 })
	ui.menu, ui.menuButtons, ui.dots = menu, {}, {}
	for i, m in MENU do
		local b = Kit.button(menu, { name = m.id, text = "", x = ((i - 1) % 2) * 88, y = (i - 1) // 2 * 94, w = 80, h = 84, color = m.color, onClick = function()
			act.open(m.id)
		end })
		Kit.view(b.face, menuPicture(m.id), { pos = UDim2.fromScale(0.5, 0), anchor = Vector2.new(0.5, 0), w = 58, h = 58, zoom = 1.35 })
		Kit.text(b.face, { text = m.text, textSize = 15, pos = UDim2.new(0, -4, 1, -23), size = UDim2.new(1, 8, 0, 22) })
		local dot = Kit.frame(b.button, { name = "Dot", x = 63, y = -5, w = 22, h = 22, color = C.red, corner = 11, stroke = C.white, z = 5 })
		dot.Visible = false
		ui.dots[m.id], ui.menuButtons[m.id] = dot, b
	end

	-- Not in the top corners: Roblox puts the chat and the player list there
	ui.sound = Kit.button(root, { name = "Sound", text = "Sound: on", textSize = 14, pos = UDim2.new(1, -12, 0.62, 0), anchor = Vector2.new(1, 0.5), w = 104, h = 38, color = C.lighter, onClick = function()
		ui.sound.set(if act.toggleSound() then "Sound: on" else "Sound: off")
	end })
	ui.eruption = Kit.frame(root, { name = "Eruption", pos = UDim2.new(0.5, 0, 0, 68), anchor = Vector2.new(0.5, 0), w = 250, h = 40, color = C.red, corner = 14, stroke = C.ink })
	ui.eruptionText = Kit.text(ui.eruption, { text = "", textSize = 18, size = UDim2.fromScale(1, 1) })
	ui.eruption.Visible = false

	-- The big button at the bottom
	ui.action = Kit.button(root, { name = "Action", text = "", sub = "", textSize = 32, pos = UDim2.new(0.5, 0, 1, -16), anchor = Vector2.new(0.5, 1), w = 300, h = 88, corner = 20, color = C.orange, silent = true, onClick = function()
		Hud.primary()
	end })
	ui.hint = Kit.frame(root, { name = "Hint", pos = UDim2.new(0.5, 0, 1, -116), anchor = Vector2.new(0.5, 1), w = 520, h = 34, color = C.ink, clear = 0.25, corner = 17 })
	ui.hintText = Kit.text(ui.hint, { text = "", textSize = 18, size = UDim2.fromScale(1, 1), textColor = C.white, outline = 0 })

	Hud.buildDip(root)

	ui.toasts = Kit.frame(root, { name = "Toasts", pos = UDim2.new(0.5, 0, 0, 114), anchor = Vector2.new(0.5, 0), w = 560, h = 150, z = 20 })
	ui.toastList = {}
end

function Hud.buildDip(root: Instance)
	-- While dipping, the whole screen is the button. Nobody has to look where their thumb is.
	local touch = Kit.new("TextButton", root, { Name = "HoldAnywhere", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Visible = false, ZIndex = 2 })
	ui.touch = touch
	local dip = Kit.frame(root, { name = "Dip", size = UDim2.fromScale(1, 1), z = 3 })
	dip.Visible = false
	ui.dip = dip
	ui.edge = Kit.frame(dip, { name = "Flash", size = UDim2.fromScale(1, 1), color = C.red, clear = 1 })
	-- Strokes are drawn around the outside of a frame, so this frame is smaller than the screen
	local border = Kit.frame(dip, { name = "Edge", pos = UDim2.fromOffset(16, 16), size = UDim2.new(1, -32, 1, -32) })
	ui.edgeStroke = Kit.new("UIStroke", border, { Color = C.red, Thickness = 16, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Miter })

	ui.call = Kit.text(dip, { name = "Call", text = "", textSize = 54, pos = UDim2.new(0.5, 0, 0, 74), anchor = Vector2.new(0.5, 0), w = 700, h = 64, outline = 4 })
	local fuse = Kit.frame(dip, { name = "Fuse", pos = UDim2.new(0.5, 0, 0, 142), anchor = Vector2.new(0.5, 0), w = 420, h = 22, color = C.ink, corner = 11, stroke = C.ink })
	ui.fuse = fuse
	ui.fuseFill = Kit.frame(fuse, { size = UDim2.fromScale(1, 1), color = C.gold, corner = 11 })

	-- Heat bar with the name of this level and the next one
	local heat = Kit.frame(dip, { name = "Heat", pos = UDim2.new(0.5, 0, 1, -122), anchor = Vector2.new(0.5, 1), w = 560, h = 40, color = C.ink, corner = 20, stroke = C.ink })
	ui.heatFill = Kit.frame(heat, { size = UDim2.fromScale(0, 1), color = C.gold, corner = 20 })
	ui.heatName = Kit.text(heat, { text = "Raw", textSize = 24, x = 18, w = 260, h = 40, align = "left" })
	ui.heatNext = Kit.text(heat, { text = "", textSize = 18, pos = UDim2.new(1, -18, 0, 0), anchor = Vector2.new(1, 0), w = 260, h = 40, align = "right" })

	ui.cracks = Kit.frame(dip, { name = "Cracks", pos = UDim2.new(0.5, 0, 1, -170), anchor = Vector2.new(0.5, 1), w = 400, h = 36 })

	ui.hold = Kit.button(dip, { name = "Hold", text = "HOLD", sub = "to dip the egg", textSize = 38, pos = UDim2.new(0.5, -95, 1, -14), anchor = Vector2.new(0.5, 1), w = 370, h = 96, corner = 22, color = C.orange, silent = true })
	ui.hatch = Kit.button(dip, { name = "Hatch", text = "HATCH", sub = "", textSize = 28, pos = UDim2.new(0.5, 190, 1, -14), anchor = Vector2.new(0.5, 1), w = 180, h = 96, corner = 22, color = C.green, silent = true, onClick = function()
		act.hatch()
	end })

	-- Pressing: the big area or the Hold button. Letting go counts everywhere, even if the finger slid away.
	local finger: InputObject? = nil
	local function press(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			finger = input
			act.hold(true)
		end
	end
	touch.InputBegan:Connect(press)
	ui.hold.button.InputBegan:Connect(press)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if finger and (input == finger or input.UserInputType == Enum.UserInputType.MouseButton1) then
			finger = nil
			act.hold(false)
		end
	end)
end

---------------------------------------------------------------- the big button

local function bestAffordable(): string
	local best = Config.eggs[1].id
	for _, egg in Config.eggs do
		if Rules.eggUnlocked(state, egg.id) and act.coins() >= egg.price then
			best = egg.id
		end
	end
	return best
end

-- What a tap on the big button does right now
local function mode(): string
	if not state then
		return "none"
	elseif state.held then
		return "dip"
	elseif state.shells >= Config.shellsPerEgg then
		return "shells"
	end
	quickEgg = bestAffordable()
	return if act.coins() >= Rules.priceFor(state, quickEgg) then "buy" else "poor"
end

function Hud.primary()
	if card then
		Hud.closeCard()
	end
	local m = mode()
	if Dips.mine() or m == "none" then
		return
	elseif m == "dip" then
		act.send("StartDip")
	elseif m == "shells" then
		Sounds.buy()
		act.send("UseShells")
	elseif m == "buy" then
		Sounds.buy()
		act.send("BuyEgg", quickEgg)
	else
		Sounds.deny()
		Hud.toast(if act.bank() >= 1 then "Collect your coins on the green pad first." else "Your creatures are still earning.", "info")
	end
end

local function refreshAction()
	local dipping = Dips.mine() ~= nil
	ui.action.button.Visible = state ~= nil and not dipping and not ui.panelOpen
	ui.menu.Visible = not dipping
	ui.dip.Visible = dipping
	ui.touch.Visible = dipping
	ui.top.Visible = not dipping
	if not state or dipping then
		ui.hint.Visible = false
		return
	end
	local m = mode()
	local hint = ""
	if m == "dip" then
		local egg = Config.eggById[state.held]
		ui.action.set("DIP IT!", C.orange, egg.name)
		if state.hatched < 3 then
			hint = "Hang your " .. egg.name .. " over the lava!"
		end
	elseif m == "shells" then
		ui.action.set("FREE EGG", C.gold, "for " .. Config.shellsPerEgg .. " shells")
	else
		local egg = Config.eggById[quickEgg]
		local price = Rules.priceFor(state, quickEgg)
		ui.action.set("BUY EGG", if m == "buy" then C.green else C.grey, egg.name .. (if price == 0 then "  free!" else "  $" .. Rules.short(price)))
		if m == "buy" and state.hatched + state.booms < 3 then
			hint = if state.hatched + state.booms == 0 then "Get your first egg!" else "Get the next egg. Hotter eggs earn more!"
		elseif act.bank() + act.coins() >= price and act.bank() >= 1 and m == "poor" then
			hint = "Step on the green pad on your plot to collect your coins"
		elseif m == "poor" then
			hint = "Your creatures are earning coins for the next egg..."
		end
	end
	ui.hint.Visible = hint ~= "" and not ui.panelOpen and not card
	ui.hintText.Text = hint
end

---------------------------------------------------------------- dipping

local function drawCracks(cracks: number, max: number)
	ui.cracks:ClearAllChildren()
	for i = 1, max do
		local x = (i - (max + 1) / 2) * 42
		local egg = Kit.frame(ui.cracks, { pos = UDim2.new(0.5, x, 0.5, 0), anchor = Vector2.new(0.5, 0.5), w = 28, h = 34, color = if i <= cracks then C.red else Kit.hex("#fff4e0"), corner = 14, stroke = C.ink })
		if i <= cracks then
			Kit.text(egg, { text = "X", textSize = 20, size = UDim2.fromScale(1, 1), outline = 0 })
		end
	end
end
local cracksShown = ""

local function stepDip()
	local show = Dips.mine()
	if not show then
		cracksShown = ""
		return
	end
	local tier = Rules.tier(show.tier)
	local top = show.tier >= Rules.maxTier
	local progress = Rules.tierProgress(show.heat)
	local nextTier = Rules.tier(show.tier + 1)
	ui.heatFill.Size = UDim2.fromScale(math.max(0.07, progress), 1)
	ui.heatFill.BackgroundColor3 = Kit.hex(tier.color):Lerp(Kit.hex(nextTier.color), progress)
	ui.heatName.Text = tier.name .. "  x" .. tier.mult
	ui.heatNext.Text = if top then "MAX" else "next: " .. nextTier.name .. "  x" .. nextTier.mult
	ui.hatch.set("HATCH", if show.tier == 0 then C.grey else C.green, "as " .. tier.name .. "  x" .. tier.mult)
	ui.hold.face.Position = UDim2.fromOffset(0, if show.down then 5 else 0)

	local key = show.cracks .. "/" .. show.maxCracks
	if key ~= cracksShown then
		if cracksShown ~= "" and show.cracks > 0 then
			ui.edge.BackgroundTransparency = 0.6
			Kit.tween(ui.edge, 0.5, { BackgroundTransparency = 1 })
		end
		cracksShown = key
		drawCracks(show.cracks, show.maxCracks)
	end

	-- The call: when to hold and when to let go. The bar is empty at the last moment that's still safe.
	local surge = show.surge
	local t = now()
	local text, color, fuse, edge = if show.down or show.ending then "" else "HOLD!", C.white, nil :: number?, 1
	if surge and not show.ending and t >= surge.from and t < surge.at + surge.len then
		local safe = surge.at - show.lift
		if show.down then
			text = "LET GO!"
			color = if t % 0.2 < 0.1 then C.red else C.gold
		else
			text = if t < surge.at then "WAIT..." else "SURGE!"
			color = C.gold
		end
		edge = if t < surge.at then 0.5 else 0
		fuse = math.clamp((safe - t) / math.max(0.05, safe - surge.from), 0, 1)
	end
	ui.call.Text = text
	ui.call.TextColor3 = color
	ui.fuse.Visible = fuse ~= nil
	ui.fuseFill.Size = UDim2.fromScale(math.max(0.05, fuse or 0), 1)
	ui.fuseFill.BackgroundColor3 = if (fuse or 0) < 0.35 then C.red else C.gold
	ui.edgeStroke.Transparency = edge
end

---------------------------------------------------------------- messages and cards

function Hud.toast(text: string, kind: string)
	local list = ui.toastList
	if list[1] and list[1].text == text and #list == 1 and os.clock() - list[1].born < 1 then
		return -- the same message twice in a row
	end
	local big = kind == "big"
	local colors: { [string]: Color3 } = { info = C.light, good = C.green, big = C.gold, error = C.red, coins = Kit.hex("#d99a1f") }
	local f = Kit.frame(ui.toasts, { pos = UDim2.fromScale(0.5, 0), anchor = Vector2.new(0.5, 0), w = if big then 540 else math.clamp(#text * 10 + 50, 220, 540), h = if big then 48 else 38, color = colors[kind] or C.light, corner = 16, stroke = C.ink, z = 20 })
	Kit.text(f, { text = text, textSize = if big then 21 else 18, size = UDim2.new(1, -20, 1, 0), pos = UDim2.fromOffset(10, 0), wrap = #text > 50, z = 21 })
	Kit.pop(f, 0.6)
	table.insert(list, 1, { frame = f, text = text, born = os.clock(), life = if big then 5 else 2.8 })
	while #list > 3 do
		table.remove(list).frame:Destroy()
	end
	if kind == "error" then
		Sounds.deny()
	elseif big then
		Sounds.big()
	elseif kind == "good" then
		Sounds.buy()
	end
end

local function stepToasts()
	local y = 0
	local list = ui.toastList
	for i = #list, 1, -1 do
		if os.clock() - list[i].born > list[i].life then
			list[i].frame:Destroy()
			table.remove(list, i)
		end
	end
	for _, t in list do
		t.frame.Position = UDim2.new(0.5, 0, 0, y)
		y += t.frame.Size.Y.Offset + 6
	end
end

function Hud.closeCard()
	if card then
		card.frame:Destroy()
		card = nil
	end
end

local function openCard(w: number, h: number, seconds: number, color: Color3): any
	Hud.closeCard()
	local f = Kit.frame(ui.root, { name = "Card", pos = UDim2.fromScale(0.5, 0.42), anchor = Vector2.new(0.5, 0.5), w = w, h = h, color = C.panel, corner = 24, stroke = color, z = 10 })
	card = { frame = f, dies = os.clock() + seconds }
	Kit.pop(f, 0.4)
	return f
end

function Hud.showHatch(info: any)
	local pet = Config.petById[info.pet]
	local rarity = Config.rarities[pet.rarity]
	local tier = Rules.tier(info.tier)
	local f = openCard(400, 340, if info.new then 6 else 4, Kit.hex(rarity.color))
	Sounds.hatch(pet.rarity, info.tier)
	local rays = Kit.frame(f, { name = "Rays", pos = UDim2.fromOffset(200, 128), anchor = Vector2.new(0.5, 0.5), w = 10, h = 10, z = 10 })
	for i = 0, 5 do
		local ray = Kit.frame(rays, { pos = UDim2.fromScale(0.5, 0.5), anchor = Vector2.new(0.5, 0.5), w = 26, h = 215, color = Kit.hex(tier.color), clear = 0.55, z = 10 })
		ray.Rotation = i * 30
	end
	card.rays = rays
	Kit.view(f, Models.pet(info.pet, info.tier), { x = 95, y = 24, w = 210, h = 200, z = 11 })
	Kit.text(f, { text = tier.name:upper(), textSize = 26, x = 0, y = 12, w = 400, h = 30, textColor = Kit.hex(tier.color), z = 12, outline = 3 })
	Kit.text(f, { text = pet.name, textSize = 34, x = 0, y = 222, w = 400, h = 40, z = 12, outline = 3 })
	Kit.text(f, { text = rarity.name .. "   $" .. Rules.short(Rules.petIncome({ id = info.pet, tier = info.tier })) .. "/s", textSize = 21, x = 0, y = 262, w = 400, h = 26, textColor = Kit.hex(rarity.color), z = 12 })
	local note = if info.new then "NEW in your book!" elseif info.placed then "Already working on your plot" else "Your plot is full"
	Kit.text(f, { text = note, textSize = 17, x = 0, y = 292, w = 400, h = 24, textColor = if info.new then C.gold else C.soft, z = 12 })
	if not info.placed then
		-- Only offer the swap if it would help
		local income, worst = Rules.petIncome({ id = info.pet, tier = info.tier }), math.huge
		for _, uid in state.equipped do
			local p = state.pets[uid]
			worst = math.min(worst, if p then Rules.petIncome(p) else math.huge)
		end
		if income > worst then
			Kit.button(f, { text = "Put it on the plot", textSize = 18, pos = UDim2.new(0.5, 0, 1, 26), anchor = Vector2.new(0.5, 0.5), w = 210, h = 46, color = C.blue, z = 13, onClick = function()
				act.send("EquipBest")
				Hud.closeCard()
			end })
			card.dies += 3
		end
	end
	Kit.new("TextButton", f, { Name = "Close", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", ZIndex = 12 }).Activated:Connect(Hud.closeCard)
end

function Hud.showBoom(shells: number)
	local f = openCard(360, 170, 2.6, C.red)
	Kit.text(f, { text = "BOOM!", textSize = 60, y = 14, w = 360, h = 70, textColor = C.orange, z = 12, outline = 4 })
	Kit.text(f, { text = "+1 shell   (" .. math.min(shells, Config.shellsPerEgg) .. " of " .. Config.shellsPerEgg .. " for a free egg)", textSize = 19, y = 90, w = 360, h = 26, z = 12 })
	for i = 1, Config.shellsPerEgg do
		Kit.frame(f, { pos = UDim2.new(0.5, (i - (Config.shellsPerEgg + 1) / 2) * 36, 0, 140), anchor = Vector2.new(0.5, 0.5), w = 24, h = 28, color = if i <= shells then Kit.hex("#fff4e0") else C.light, corner = 12, stroke = C.ink, z = 12 })
	end
end

function Hud.showWelcomeBack(coins: number)
	if ui.panelOpen or card or Dips.mine() then
		task.delay(1, Hud.showWelcomeBack, coins) -- not now, the player is busy
		return
	end
	local f = openCard(440, 180, 9, C.gold)
	Kit.text(f, { text = "Welcome back!", textSize = 36, y = 16, w = 440, h = 44, z = 12, outline = 3 })
	Kit.text(f, { text = "$" .. Rules.short(coins), textSize = 44, y = 62, w = 440, h = 52, textColor = C.gold, z = 12, outline = 3 })
	Kit.text(f, { text = "Your creatures earned this while you were away.\nIt's waiting on your green pad.", textSize = 17, y = 118, w = 440, h = 48, textColor = C.soft, z = 12 })
end

function Hud.eruption(info: any)
	ui.eruptionInfo = info
	if info.phase == "warn" then
		Hud.toast("The volcano is about to erupt! Grab the free eggs!", "big")
		Sounds.rumble()
	elseif info.phase == "start" then
		Sounds.rumble()
		Dips.shake = 1
	end
end

---------------------------------------------------------------- every frame

function Hud.setState(newState: any)
	if state and state.shells ~= newState.shells and newState.shells > state.shells and newState.booms > state.booms then
		Hud.showBoom(newState.shells)
	end
	state = newState
end

function Hud.setPanelOpen(open: boolean)
	ui.panelOpen = open
	if open then
		Hud.closeCard()
	end
end

local slow = 0
function Hud.step(dt: number)
	stepDip()
	stepToasts()
	if card then
		if card.rays then
			card.rays.Rotation += dt * 40
		end
		if os.clock() > card.dies or Dips.mine() then
			Hud.closeCard()
		end
	end

	-- Coins count up quickly instead of jumping
	if state then
		local coins = act.coins()
		shownCoins += (coins - shownCoins) * math.min(1, dt * 9)
		if math.abs(coins - shownCoins) < math.max(1, coins * 0.001) then
			shownCoins = coins
		end
		local text = "$" .. Rules.short(shownCoins)
		if ui.coins.Text ~= text then
			ui.coins.Text = text
		end
	end

	slow += dt
	if slow < 0.1 then
		return
	end
	slow = 0
	refreshAction()
	if state then
		ui.income.Text = "+$" .. Rules.short(state.income) .. " per second"
		local affordable = false
		for _, u in Config.upgrades do
			local price = Rules.upgradePrice(u.id, state.upgrades[u.id] or 0)
			affordable = affordable or (price ~= nil and act.coins() >= price)
		end
		ui.dots.upgrades.Visible = affordable
		local rebirth = Rules.rebirthPrice(state.rebirths)
		ui.dots.rebirth.Visible = rebirth ~= nil and act.coins() >= rebirth
		ui.dots.eggs.Visible = state.shells >= Config.shellsPerEgg
		local anyPass = false
		for _, pass in Config.passes do
			anyPass = anyPass or (state.passes[pass.key] or (state.offers and state.offers[pass.key])) == true
		end
		ui.menuButtons.passes.button.Visible = anyPass -- no shop button before the passes exist
	end

	ui.eruption.Position = UDim2.new(0.5, 0, 0, if Dips.mine() then 8 else 68)
	local e = ui.eruptionInfo
	local t = now()
	if e and e.phase == "warn" and t < e.at then
		ui.eruption.Visible = true
		ui.eruptionText.Text = "ERUPTION IN " .. math.ceil(e.at - t)
	elseif e and e.phase == "start" and t < e.untilTime then
		ui.eruption.Visible = true
		ui.eruptionText.Text = "FREE EGGS!  " .. math.ceil(e.untilTime - t) .. "s"
	else
		ui.eruption.Visible = false
	end
end

return Hud
