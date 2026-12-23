--!strict
-- OWNER: Agent 1. Loads and saves player profiles.
-- A lock in the save makes sure two servers never write the same profile, which is how items get duplicated.
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

export type Profile = {
	version: number, coins: number, earned: number, rebirths: number, shells: number, held: string?,
	pets: { [string]: { id: string, tier: number } }, equipped: { string }, nextUid: number,
	bank: number, upgrades: { [string]: number }, index: { [string]: boolean }, lastSeen: number,
	hatched: number, booms: number, bestTier: number,
}
export type Session = { profile: Profile, canSave: boolean, key: string, isNew: boolean }

local STORE = "Players_v1"
local LOCK_SECONDS = 180 -- a lock older than this belongs to a crashed server
local TRIES = 5

local Data = {}
local store: DataStore? = nil

pcall(function()
	store = DataStoreService:GetDataStore(STORE)
end)

function Data.template(startCoins: number): Profile
	return {
		version = 1, coins = startCoins, earned = 0, rebirths = 0, shells = 0, held = nil,
		pets = {}, equipped = {}, nextUid = 1, bank = 0, upgrades = {}, index = {}, lastSeen = os.time(),
		hatched = 0, booms = 0, bestTier = 0,
	}
end

-- Fills in anything an older save doesn't have yet, and drops broken numbers.
local function repair(saved: any, fresh: Profile): Profile
	if type(saved) ~= "table" then
		return fresh
	end
	local out: any = saved
	for key, default in fresh :: any do
		if type(out[key]) ~= type(default) then
			out[key] = default
		elseif type(default) == "number" and (out[key] ~= out[key] or math.abs(out[key]) == math.huge) then
			out[key] = default
		end
	end
	local equipped = {}
	for _, uid in out.equipped do
		if out.pets[uid] and not table.find(equipped, uid) then
			table.insert(equipped, uid)
		end
	end
	out.equipped = equipped
	return out
end
Data.repair = repair

function Data.load(userId: number, startCoins: number): Session
	local key = "u" .. userId
	local fresh = Data.template(startCoins)
	local current = store
	if not current then
		return { profile = fresh, canSave = false, key = key, isNew = true }
	end
	for attempt = 1, TRIES do
		local locked, result = false, nil :: any
		local ok, err = pcall(function()
			current:UpdateAsync(key, function(old: any)
				old = old or {}
				local lock = old.lock
				locked = lock ~= nil and lock.job ~= game.JobId and os.time() - lock.time < LOCK_SECONDS and attempt < TRIES
				if locked then
					return nil -- leave it alone, the other server is still saving
				end
				result = old.data
				old.lock = { job = game.JobId, time = os.time() }
				return old
			end)
		end)
		if ok and not locked then
			return { profile = repair(result, fresh), canSave = true, key = key, isNew = result == nil }
		end
		if not ok then
			warn("[Data] load failed:", err)
			if RunService:IsStudio() then
				break -- normal in Studio while the game isn't published yet
			end
		end
		task.wait(if locked then 6 else 2)
	end
	-- Never start someone with an empty profile and then save it over their real one.
	return { profile = fresh, canSave = false, key = key, isNew = false }
end

-- Returns false if another server owns the profile now.
function Data.save(session: Session, release: boolean): boolean
	local current = store
	if not session.canSave or not current then
		return true
	end
	session.profile.lastSeen = os.time()
	local lost = false
	for attempt = 1, 3 do
		local ok, err = pcall(function()
			current:UpdateAsync(session.key, function(old: any)
				old = old or {}
				if old.lock and old.lock.job ~= game.JobId then
					lost = true
					return nil
				end
				old.data = session.profile
				old.lock = if release then nil else { job = game.JobId, time = os.time() }
				return old
			end)
		end)
		if ok then
			break
		end
		warn("[Data] save failed:", err)
		task.wait(attempt)
	end
	if lost or release then
		session.canSave = false
	end
	return not lost
end

return Data
