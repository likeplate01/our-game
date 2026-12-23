--!strict
-- OWNER: Agent 1. Game passes. Nothing random, no coins and no second chances are ever sold.
local MarketplaceService = game:GetService("MarketplaceService")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")) :: any

local Passes = {}

-- Which passes the player already owns.
function Passes.owned(player: Player): { [string]: boolean }
	local out = {}
	for _, pass in Config.passes do
		if pass.id > 0 then
			local ok, has = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.id)
			end)
			out[pass.key] = ok and has == true
		end
	end
	return out
end

-- Which passes may be shown to this player. "double" could count as buying coins indirectly, and coins buy eggs with
-- a random creature inside. So it's hidden wherever paid random items are restricted, or if Roblox can't tell us.
function Passes.offers(player: Player): { [string]: boolean }
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	local restricted = not ok or type(info) ~= "table" or info.ArePaidRandomItemsRestricted ~= false
	local out = {}
	for _, pass in Config.passes do
		out[pass.key] = pass.id > 0 and not (pass.key == "double" and restricted)
	end
	out.coins2x = out.double == true
	return out
end

function Passes.prompt(player: Player, key: string, offers: { [string]: boolean })
	if not offers[key] then
		return
	end
	for _, pass in Config.passes do
		if pass.key == key and pass.id > 0 then
			MarketplaceService:PromptGamePassPurchase(player, pass.id)
		end
	end
end

function Passes.onBought(callback: (player: Player, key: string) -> ())
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, bought)
		if not bought then
			return
		end
		for _, pass in Config.passes do
			if pass.id == passId and pass.id > 0 then
				callback(player :: Player, pass.key)
			end
		end
	end)
end

return Passes
