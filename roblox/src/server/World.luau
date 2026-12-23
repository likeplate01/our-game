--!strict
-- OWNER: Agent 1. Plots, the creatures standing on them, and the eggs a volcano eruption throws out.
-- The look comes from Models.luau. This file only places things.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config")) :: any
local Rules = require(Shared:WaitForChild("Rules")) :: any
local Models = require(Shared:WaitForChild("Models")) :: any

local World = {}
local root: Model
local plotOwner: { [number]: Player } = {}
local shown: { [number]: { [number]: { key: string, model: Model } } } = {} -- plot -> pad -> creature
local plotCount = 0

function World.build()
	root = Models.buildWorld()
	root.Parent = workspace
	Models.setupLighting()
	plotCount = #(root :: any).Plots:GetChildren()
	for i = 1, plotCount do
		shown[i] = {}
		World.setSign(i, nil)
	end
end

function World.plot(index: number): any
	return (root :: any).Plots:FindFirstChild(tostring(index))
end

function World.claim(player: Player): number?
	for i = 1, plotCount do
		if not plotOwner[i] then
			plotOwner[i] = player
			World.setSign(i, player)
			return i
		end
	end
	return nil
end

function World.release(index: number)
	plotOwner[index] = nil :: any
	World.setSign(index, nil)
	World.showPets(index, nil)
end

function World.setSign(index: number, player: Player?)
	local plot = World.plot(index)
	plot:SetAttribute("Owner", if player then player.UserId else 0)
	plot:SetAttribute("OwnerName", if player then player.DisplayName else "")
	plot:SetAttribute("Egg", nil)
	plot.Sign.Board.Owner.Text = if player then player.DisplayName else "Free plot"
	World.setIncome(index, nil)
end

-- What everyone can read on the sign. The coins on the green pad are only written by the owner's own client.
function World.setIncome(index: number, income: string?)
	World.plot(index).Sign.Board.Income.Text = if income then "$" .. income .. " per second" else ""
end

-- Players who join in the middle of a dip see the egg because of this
function World.setEgg(index: number, eggId: string?)
	World.plot(index):SetAttribute("Egg", eggId)
end

-- Shows exactly the equipped creatures. Only models that changed are rebuilt.
function World.showPets(index: number, profile: any?)
	local plot, now = World.plot(index), shown[index]
	local pads = plot:FindFirstChild("Pads")
	for i = 1, #pads:GetChildren() do
		local uid = profile and profile.equipped[i]
		local pet = uid and profile.pets[uid]
		local key = if pet then uid .. pet.id .. pet.tier else ""
		local old = now[i]
		if old and old.key ~= key then
			old.model:Destroy()
			now[i] = nil :: any
			old = nil :: any
		end
		if pet and not old then
			local model: Model = Models.pet(pet.id, pet.tier)
			model:SetAttribute("Pet", pet.id)
			model:SetAttribute("Tier", pet.tier)
			model:SetAttribute("Uid", uid)
			local stand = pads:FindFirstChild(tostring(i)):GetAttribute("Stand")
			model:PivotTo(stand)
			model:SetAttribute("Home", stand) -- clients let it hop around this spot
			model.Parent = plot
			now[i] = { key = key, model = model }
		end
	end
	if profile then
		plot:SetAttribute("Slots", Rules.slots(profile))
	else
		plot:SetAttribute("Slots", Config.baseSlots)
	end
end

function World.spawnCharacter(player: Player, character: Model, index: number)
	character:WaitForChild("HumanoidRootPart", 10)
	task.wait() -- Roblox places the character once itself, so wait until that has happened
	if character.Parent then
		World.sendHome(player, index)
	end
end

function World.near(player: Player, index: number, partName: string, distance: number): boolean
	local character = player.Character
	local plot = World.plot(index)
	local part = plot and plot:FindFirstChild(partName)
	if not character or not part then
		return false
	end
	return (character:GetPivot().Position - part:GetPivot().Position).Magnitude <= distance
end

-- Calls back whenever the owner of a plot steps on its green pad
function World.onCollectPad(callback: (player: Player) -> ())
	for i = 1, plotCount do
		World.plot(i).Collect.Touched:Connect(function(hit: BasePart)
			local player = Players:GetPlayerFromCharacter(hit.Parent :: any)
			if player and plotOwner[i] == player then
				callback(player)
			end
		end)
	end
end

-- Whoever falls into the lava is put back onto their plot. Nobody dies.
function World.onLava(callback: (player: Player) -> ())
	local busy: { [Player]: boolean } = {}
	;(root :: any).Volcano.Lava.Touched:Connect(function(hit: BasePart)
		local player = Players:GetPlayerFromCharacter(hit.Parent :: any)
		if player and not busy[player] then
			busy[player] = true
			callback(player)
			task.wait(0.5)
			busy[player] = nil
		end
	end)
end

function World.sendHome(player: Player, index: number)
	local character = player.Character
	if character then
		local body = character.PrimaryPart
		if body then
			body.AssemblyLinearVelocity = Vector3.zero
		end
		character:PivotTo(World.plot(index).Spawn.CFrame + Vector3.new(0, 4, 0))
	end
end

-- Throws eggs across the map. onPick returns true if the player got something for it.
function World.throwEggs(count: number, seconds: number, onPick: (player: Player) -> boolean)
	local volcano = (root :: any):FindFirstChild("Volcano")
	local folder = Instance.new("Folder")
	folder.Name = "EruptionEggs"
	folder.Parent = workspace
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { folder }
	local made = 0
	for _ = 1, count * 6 do
		if made >= count then
			break
		end
		local angle, radius = math.random() * math.pi * 2, Models.PIT + 10 + math.random() * (Models.EDGE - Models.PIT - 24)
		local from = Vector3.new(math.cos(angle) * radius, 60, math.sin(angle) * radius)
		local hit = workspace:Raycast(from, Vector3.new(0, -500, 0), params)
		if hit and hit.Normal.Y > 0.9 and hit.Position.Y < 3 and not hit.Instance:IsDescendantOf(volcano) then
			made += 1
			local egg: Model = Models.egg("pebble")
			egg.Name = "LavaEgg"
			for _, part in egg:GetDescendants() do
				if part:IsA("BasePart") then
					part.Color = Color3.fromRGB(255, 120, 40)
					part.Material = Enum.Material.Neon
				end
			end
			local _, eggSize = egg:GetBoundingBox()
			egg:PivotTo(CFrame.new(hit.Position + Vector3.new(0, eggSize.Y / 2 + 0.5, 0)))
			local touch = Instance.new("Part")
			touch.Name = "Touch"
			touch.Anchored, touch.CanCollide, touch.Transparency = true, false, 1
			touch.Size = Vector3.new(6, 6, 6)
			touch.CFrame = CFrame.new(hit.Position + Vector3.new(0, 3, 0))
			touch.Parent = egg
			egg.Parent = folder
			local taken = false
			touch.Touched:Connect(function(part: BasePart)
				local player = Players:GetPlayerFromCharacter(part.Parent :: any)
				if player and not taken and onPick(player) then
					taken = true
					egg:Destroy()
				end
			end)
		end
	end
	task.delay(seconds, function()
		folder:Destroy()
	end)
end

return World
