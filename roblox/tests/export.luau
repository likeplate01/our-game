-- OWNER: Agent 1. Writes a finished scene as JSON for tests/view.mjs. Usage: lune run tests/export.luau out.json
local process, fs, serde = require("@lune/process"), require("@lune/fs"), require("@lune/serde")
local studio = require("./studio")
local Config = studio.load("src/shared/Config.luau")
local parts = {}
-- Fills three plots so the picture shows the game in the middle of a session
for i, pass in Config.passes do pass.id = 0 end
studio.load("src/server/init.server.luau")
local ids = {}
for _, e in Config.eggs do for _, p in e.pets do table.insert(ids, if type(p) == "table" then p.id else p) end end
for i = 1, 4 do
	local pets, equipped = {}, {}
	for k = 1, 15 do
		pets["p" .. k] = { id = ids[(k * (i + 2) + i) % #ids + 1], tier = (k + i) % 6 }
		equipped[k] = "p" .. k
	end
	studio.stores.Players_v1 = studio.stores.Players_v1 or {}
	studio.stores.Players_v1["u" .. i] = serde.encode("json", { data = { version = 1, coins = 5e5, pets = pets, equipped = equipped, held = Config.eggs[i + 1].id, upgrades = { slots = 9 }, rebirths = 5 } })
	studio.join(({ "Lena", "Max", "Robin", "Yusuf" })[i], i)
end
studio.run(2)
local function add(inst)
	for _, p in inst:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency < 0.99 then
			local shape = if p.ClassName == "WedgePart" then "wedge" elseif p:FindFirstChildOfClass("SpecialMesh") then "ball" else p.Shape.Name:lower()
			local c = { p.CFrame:GetComponents() }
			table.insert(parts, { n = p.Name, s = { p.Size.X, p.Size.Y, p.Size.Z }, c = c, k = p.Color:ToHex(), m = p.Material.Name, t = p.Transparency, h = shape })
		end
	end
end
add(studio.workspace:FindFirstChild("World"))
fs.writeFile(process.args[1] or "/tmp/scene.json", serde.encode("json", parts))
print(#parts .. " parts")
