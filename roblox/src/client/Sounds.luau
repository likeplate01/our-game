--!strict
-- OWNER: Agent 2. Every sound. Only files that ship with every Roblox client are used, so nothing has to be uploaded.
-- "tone" is a clean G note. Played faster or slower it becomes any other note, so all melodies are made from it.
local SoundService = game:GetService("SoundService")

local FILES = {
	tone = "rbxasset://sounds/volume_slider.ogg",
	boom = "rbxasset://sounds/impact_explosion_03.mp3",
	splash = "rbxasset://sounds/impact_water.mp3",
	bubble = "rbxasset://sounds/action_swim.mp3",
	thud = "rbxasset://sounds/action_jump_land.mp3",
}

local Sounds = { muted = false }

local master = Instance.new("SoundGroup")
master.Name = "Game"
master.Parent = SoundService

local pool: { Sound } = {}
local at = 0
for i = 1, 24 do
	local s = Instance.new("Sound")
	s.Name = "Voice" .. i
	s.SoundGroup = master
	s.Parent = master
	pool[i] = s
end

local function play(file: string, speed: number, volume: number)
	if Sounds.muted then
		return
	end
	at = at % #pool + 1
	local s = pool[at]
	s:Stop()
	if s.SoundId ~= file then
		s.SoundId = file
	end
	s.PlaybackSpeed = speed
	s.Volume = volume
	s.TimePosition = 0
	s:Play()
end

-- semitones above G4
local function note(n: number, volume: number)
	play(FILES.tone, 2 ^ (n / 12), volume)
end
local function tune(notes: { number }, gap: number, volume: number)
	for i, n in notes do
		task.delay((i - 1) * gap, note, n, volume)
	end
end

function Sounds.click()
	note(12, 0.35)
end
function Sounds.open()
	tune({ 7, 12 }, 0.05, 0.3)
end
function Sounds.deny()
	tune({ -3, -7 }, 0.09, 0.5)
end
function Sounds.buy()
	tune({ 5, 9, 12 }, 0.06, 0.5)
end
function Sounds.coins()
	tune({ 12, 16, 19, 24 }, 0.045, 0.4)
end
function Sounds.sell()
	tune({ 12, 7 }, 0.07, 0.4)
end
function Sounds.dip()
	play(FILES.splash, 0.65, 0.45)
end
function Sounds.lift()
	note(9, 0.3)
end
function Sounds.warn(step: number) -- quick beeps that climb until the surge hits
	note(14 + step, 0.7)
end
function Sounds.surge()
	play(FILES.splash, 0.4, 0.55)
end
function Sounds.dodge()
	tune({ 16, 21 }, 0.05, 0.35)
end
function Sounds.crack()
	play(FILES.boom, 2.6, 0.5)
	play(FILES.thud, 1.6, 1.5)
end
function Sounds.boom()
	play(FILES.boom, 0.9, 0.9)
	tune({ 0, -4, -8, -12 }, 0.12, 0.4)
end
function Sounds.farBoom()
	play(FILES.boom, 1.1, 0.25)
end
function Sounds.tier(tier: number)
	local base = tier * 2
	tune({ base, base + 4, base + 7, base + 12 }, 0.055, 0.6)
end
function Sounds.rattle()
	play(FILES.thud, 1.8, 1.2)
end
function Sounds.hatch(rarity: string, tier: number)
	if rarity == "secret" or tier >= 5 then
		tune({ 0, 4, 7, 12, 7, 12, 16, 19, 24, 19, 24, 28 }, 0.085, 0.7)
	elseif rarity == "rare" or tier >= 3 then
		tune({ 0, 4, 7, 12, 16, 19 }, 0.08, 0.6)
	else
		tune({ 5, 9, 12, 17 }, 0.08, 0.55)
	end
end
function Sounds.big()
	tune({ 7, 12, 16, 19 }, 0.07, 0.4)
end
function Sounds.rumble()
	play(FILES.boom, 0.45, 0.8)
end
function Sounds.rebirth()
	tune({ 0, 7, 12, 16, 19, 24, 28, 31, 36 }, 0.09, 0.6)
end

-- The bubbling of your own egg in the lava
local sizzle = Instance.new("Sound")
sizzle.SoundId = FILES.bubble
sizzle.Looped = true
sizzle.PlaybackSpeed = 0.55
sizzle.Volume = 0
sizzle.SoundGroup = master
sizzle.Parent = master
local sizzling = false
function Sounds.sizzle(on: boolean, tier: number)
	sizzle.Volume = if on and not Sounds.muted then 2 else 0
	sizzle.PlaybackSpeed = 0.5 + tier * 0.09
	if on ~= sizzling then
		sizzling = on
		if on then
			sizzle:Play()
		else
			sizzle:Stop()
		end
	end
end

-- A soft music box: four chords, one note every 0.28 seconds, with small random changes so it doesn't get annoying.
local CHORDS = { { 0, 4, 7, 12 }, { -3, 0, 4, 9 }, { -7, -3, 0, 5 }, { -5, -1, 2, 7 } }
function Sounds.startMusic()
	task.spawn(function()
		local beat = 0
		while true do
			local chord = CHORDS[beat // 16 % 4 + 1]
			local step = beat % 8
			if step == 0 then
				note(chord[1] - 12, 0.11)
			end
			if step % 2 == 0 or math.random() < 0.35 then
				note(chord[({ 1, 3, 2, 4, 3, 2, 4, 3 })[step + 1]] + (if math.random() < 0.15 then 12 else 0), 0.05)
			end
			beat += 1
			task.wait(0.28)
		end
	end)
end

function Sounds.setMuted(muted: boolean)
	Sounds.muted = muted
	master.Volume = if muted then 0 else 1
end

return Sounds
