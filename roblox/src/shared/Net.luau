--!strict
-- OWNER: Agent 1. The only place where server and client meet.
-- Server: Net.event("BuyEgg").OnServerEvent:Connect(...)   Client: Net.event("BuyEgg"):FireServer(...)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local NAMES = {
	-- client to server
	"BuyEgg", "StartDip", "Hold", "Hatch", "Equip", "Unequip", "EquipBest", "Sell", "Collect", "BuyUpgrade", "Rebirth", "UseShells",
	"BuyPass", "Ready",
	-- server to client
	"State", "Dip", "Eruption", "Toast",
}

local Net = {}

if RunService:IsServer() then
	local folder = Instance.new("Folder")
	folder.Name = "Net"
	for _, name in NAMES do
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
	end
	folder.Parent = ReplicatedStorage
end

function Net.event(name: string): RemoteEvent
	return ReplicatedStorage:WaitForChild("Net"):WaitForChild(name) :: RemoteEvent
end

return Net
