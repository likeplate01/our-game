--!strict
-- OWNER: Agent 1. One egg in the lava. Pure logic without Roblox services, so it can be tested on its own.
--
-- The egg goes down while the player holds the button and comes up when they let go. Surges hit at announced
-- times. An egg that is still in the lava when a surge hits gets a crack. Too many cracks = boom.
-- Nothing here is a lucky roll: the gaps between surges vary, but every surge is announced before it hits.

export type Surge = { at: number, len: number, warnAt: number, told: boolean }
export type Event = any -- { phase: string, ... }, see the list of phases in MESSAGES.md
export type Dip = {
	egg: string, startTime: number, maxCracks: number, cracks: number, tier: number, heat: number,
	down: boolean, spans: { { from: number, to: number? } }, heatRate: number, lift: number,
	surge: Surge, rng: () -> number, lastMove: number, over: string?, rules: any, profile: any,
}

local GRACE = 0.3 -- how late a button press may arrive and still count at the moment it was pressed
local LIFT = 0.25 -- seconds until the egg has left the lava after letting go
local SINK = 0.12 -- seconds until the egg touches the lava after pressing
local MIN_OVERLAP = 0.05 -- shorter contact with a surge than this doesn't count
local LEAD = 0.2 -- surges are sent this much before the warning is shown, so slow internet doesn't shorten it
local IDLE_LIMIT = 45 -- egg hanging in the air this long is hatched automatically
local MAX_TIER = 5

local DipGame = { GRACE = GRACE, SINK = SINK, MAX_TIER = MAX_TIER }

local function planSurge(dip: Dip, after: number)
	local s = dip.rules.nextSurge(dip.tier, dip.rng(), dip.profile, dip.egg)
	local warnAt = after + math.max(0.1, s.gap)
	dip.surge = { warnAt = warnAt, at = warnAt + s.warn, len = s.len, told = false }
end

function DipGame.new(egg: string, rules: any, profile: any, rng: () -> number, now: number): Dip
	local dip: Dip = {
		egg = egg, startTime = now, maxCracks = rules.maxCracks(profile), cracks = 0, tier = 0, heat = 0,
		down = false, spans = {}, heatRate = rules.heatPerSecond(profile),
		lift = LIFT,
		surge = nil :: any, rng = rng, lastMove = now, over = nil, rules = rules, profile = profile,
	}
	planSurge(dip, now + 0.4)
	return dip
end

-- Seconds the egg spent in the lava between a and b.
local function timeInLava(dip: Dip, a: number, b: number): number
	local sum = 0
	for _, span in dip.spans do
		local from, to = math.max(a, span.from), math.min(b, span.to or b)
		if to > from then
			sum += to - from
		end
	end
	return sum
end

function DipGame.hold(dip: Dip, down: boolean, t: number, now: number): Event?
	if dip.over or down == dip.down then
		return nil
	end
	-- Trust the player's clock only a little: never in the future, never more than GRACE in the past,
	-- and never before their own previous move.
	t = math.clamp(t, now - GRACE, now)
	t = math.max(t, dip.lastMove)
	dip.lastMove = t
	dip.down = down
	if down then
		-- Never overlap the span before it, or tapping very fast would heat the egg twice at the same time
		local before = dip.spans[#dip.spans]
		table.insert(dip.spans, { from = math.max(t + SINK, if before then before.to or 0 else 0), to = nil })
	else
		local span = dip.spans[#dip.spans]
		span.to = math.max(span.from, t + dip.lift)
	end
	return { phase = if down then "down" else "up", t = t }
end

local function updateHeat(dip: Dip, now: number, events: { Event })
	dip.heat = timeInLava(dip, dip.startTime, now) * dip.heatRate
	local tier = math.min(MAX_TIER, dip.rules.tierForHeat(dip.heat))
	while dip.tier < tier do
		dip.tier += 1
		table.insert(events, { phase = "tier", tier = dip.tier })
	end
end

local function judgeSurge(dip: Dip, upTo: number, events: { Event })
	local s = dip.surge
	if timeInLava(dip, s.at, math.min(upTo, s.at + s.len)) > MIN_OVERLAP then
		dip.cracks += 1
		if dip.cracks >= dip.maxCracks then
			dip.over = "boom"
			table.insert(events, { phase = "boom" })
		else
			table.insert(events, { phase = "crack", cracks = dip.cracks })
		end
	end
end

-- Call often. Returns everything that happened since the last call.
function DipGame.step(dip: Dip, now: number): { Event }
	local events: { Event } = {}
	if dip.over then
		return events
	end
	local s = dip.surge
	if not s.told and now >= s.warnAt - LEAD then
		s.told = true
		table.insert(events, { phase = "surge", at = s.at, len = s.len, warnAt = s.warnAt })
	end
	-- Judge a little late, so a "let go" that was pressed in time but travelled slowly still counts.
	if now >= s.at + s.len + GRACE then
		judgeSurge(dip, now, events)
		if dip.over then
			return events
		end
		planSurge(dip, s.at + s.len)
	end
	updateHeat(dip, now, events)
	if dip.tier >= MAX_TIER then
		-- Nothing hotter exists. A surge that is running right now is ignored: they made it.
		dip.over = "hatched"
		table.insert(events, { phase = "hatched", tier = dip.tier })
	elseif not dip.down and now - dip.lastMove > IDLE_LIMIT then
		dip.over = "hatched"
		table.insert(events, { phase = "hatched", tier = dip.tier })
	end
	return events
end

function DipGame.hatch(dip: Dip, now: number): { Event }
	local events: { Event } = {}
	if dip.over then
		return events
	end
	-- A surge that already hit still counts. One that started within the last GRACE seconds doesn't,
	-- because the player may have pressed Hatch before it on their screen.
	if now - GRACE > dip.surge.at then
		judgeSurge(dip, now - GRACE, events)
		if dip.over then
			return events
		end
	end
	updateHeat(dip, now, events)
	dip.over = "hatched"
	table.insert(events, { phase = "hatched", tier = dip.tier })
	return events
end

return DipGame
