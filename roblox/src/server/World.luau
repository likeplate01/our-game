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
	if root.Parent == nil then
		root.Parent = workspace
	end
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
	plot:SetAttribute("OwnerId", if player then player.UserId else 0)
	plot:SetAttribute("OwnerName", if player then player.DisplayName else "")
	local sign = plot:FindFirstChild("Sign")
	local label = sign and sign:FindFirstChildWhichIsA("TextLabel", true)
	if label then
		label.Text = if player then player.DisplayName .. "'s lava lab" else "Free plot"
	end
end

-- Puts a model on top of a part, whatever its pivot is.
local function standOn(model: Model, part: BasePart)
	model:PivotTo(part.CFrame)
	local box, size = model:GetBoundingBox()
	local bottom = box.Position.Y - size.Y / 2 -- box is a CFrame
	local top = part.CFrame.Position.Y + part.Size.Y / 2
	model:PivotTo(model:GetPivot() + Vector3.new(0, top - bottom, 0))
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
			standOn(model, pads:FindFirstChild(tostring(i)))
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
	local spawnPart = World.plot(index):FindFirstChild("Spawn") :: BasePart
	if spawnPart:IsA("SpawnLocation") then
		player.RespawnLocation = spawnPart
	end
	character:WaitForChild("HumanoidRootPart", 10)
	task.wait() -- Roblox places the character once itself, so wait until that has happened
	if character.Parent then
		character:PivotTo(spawnPart.CFrame + Vector3.new(0, spawnPart.Size.Y / 2 + 4, 0))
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

function World.onCollectPad(index: number, callback: (player: Player) -> ())
	local pad = World.plot(index):FindFirstChild("Collect") :: any
	local part = if pad:IsA("BasePart") then pad else pad:FindFirstChildWhichIsA("BasePart", true)
	part.Touched:Connect(function(hit: BasePart)
		local player = Players:GetPlayerFromCharacter(hit.Parent :: any)
		if player and plotOwner[index] == player then
			callback(player)
		end
	end)
end

-- Throws eggs across the map. onPick returns true if the player got something for it.
function World.throwEggs(count: number, seconds: number, onPick: (player: Player) -> boolean)
	local volcano = (root :: any):FindFirstChild("Volcano")
	local center, size = volcano:GetBoundingBox()
	local inner = math.max(size.X, size.Z) / 2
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
		local angle, radius = math.random() * math.pi * 2, inner + 6 + math.random() * 60
		local from = center.Position + Vector3.new(math.cos(angle) * radius, 200, math.sin(angle) * radius)
		local hit = workspace:Raycast(from, Vector3.new(0, -500, 0), params)
		if hit and hit.Normal.Y > 0.9 and not hit.Instance:IsDescendantOf(volcano) then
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
