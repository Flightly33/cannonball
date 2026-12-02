--!strict
-- EggModels
-- Builds egg and pet models. Everything is anchored and non-collidable: the
-- hatch animation and pet follow move them with PivotTo on the client.
--
-- Using your own art: put Models in ReplicatedStorage.PetModels / EggModels
-- named after the pet/egg id (e.g. "RubberDuck"). They're used instead of the
-- procedural ones. Pet models should face -Z (front) and be ~2-3 studs big.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(script.Parent:WaitForChild("EggConfig"))

local EggModels = {}

local function prepare(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
		end
	end
end

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	cf: CFrame,
	shape: ("Ball" | "Block" | "Ellipsoid" | "Cylinder")?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CastShadow = false
	if shape == "Ball" then
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.one * size.X
	elseif shape == "Cylinder" then
		p.Shape = Enum.PartType.Cylinder
		p.Size = size
	elseif shape == "Ellipsoid" then
		p.Size = size
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	else
		p.Size = size
	end
	p.CFrame = cf
	p.Parent = parent
	return p
end

local BLACK = Color3.fromRGB(25, 25, 35)
local WHITE = Color3.fromRGB(255, 255, 255)

local function eyes(parent: Instance, y: number, z: number, spread: number, size: number)
	for _, side in { -1, 1 } do
		local base = CFrame.new(side * spread, y, z)
		part(parent, "Eye", Vector3.one * size, BLACK, base, "Ball")
		part(parent, "Shine", Vector3.one * size * 0.38, WHITE, base * CFrame.new(side * size * 0.12, size * 0.18, -size * 0.38), "Ball")
	end
end

local Builders: { [string]: (Model, Config.Pet) -> Part } = {}

function Builders.Duck(m, pet)
	local body = part(m, "Body", Vector3.new(2, 1.7, 2.2), pet.Color, CFrame.new(), "Ellipsoid")
	part(m, "Head", Vector3.one * 1.35, pet.Color, CFrame.new(0, 1.1, -0.55), "Ball")
	part(m, "Beak", Vector3.new(0.7, 0.28, 0.6), pet.Accent, CFrame.new(0, 1.0, -1.3), "Ellipsoid")
	eyes(m, 1.3, -1.12, 0.32, 0.26)
	for _, s in { -1, 1 } do
		part(m, "Wing", Vector3.new(0.35, 0.9, 1.2), pet.Color, CFrame.new(s * 1.0, 0.1, 0.15) * CFrame.Angles(0, 0, s * 0.3), "Ellipsoid")
	end
	part(m, "Tail", Vector3.new(0.6, 0.5, 0.6), pet.Color, CFrame.new(0, 0.5, 1.05) * CFrame.Angles(0.6, 0, 0), "Ellipsoid")
	return body
end

function Builders.Crab(m, pet)
	local body = part(m, "Body", Vector3.new(2.3, 1.2, 1.7), pet.Color, CFrame.new(), "Ellipsoid")
	for _, s in { -1, 1 } do
		part(m, "Stalk", Vector3.new(0.5, 0.14, 0.14), pet.Color, CFrame.new(s * 0.35, 0.75, -0.55) * CFrame.Angles(0, 0, math.pi / 2), "Cylinder")
		part(m, "Claw", Vector3.new(0.9, 0.7, 0.8), pet.Accent, CFrame.new(s * 1.45, 0.25, -0.7), "Ellipsoid")
		part(m, "Pincer", Vector3.new(0.5, 0.25, 0.5), pet.Accent, CFrame.new(s * 1.45, 0.62, -0.9), "Ellipsoid")
		for i = -1, 1 do
			part(m, "Leg", Vector3.new(0.7, 0.14, 0.14), pet.Color, CFrame.new(s * 1.15, -0.45, i * 0.45) * CFrame.Angles(0, 0, s * -0.6))
		end
	end
	eyes(m, 1.05, -0.58, 0.35, 0.3)
	return body
end

function Builders.Turtle(m, pet)
	local body = part(m, "Body", Vector3.new(1.8, 0.8, 2.2), pet.Color, CFrame.new(0, -0.2, 0), "Ellipsoid")
	part(m, "Shell", Vector3.new(2.1, 1.4, 2.2), pet.Accent, CFrame.new(0, 0.3, 0.1), "Ellipsoid")
	part(m, "Head", Vector3.one * 0.95, pet.Color, CFrame.new(0, 0.15, -1.35), "Ball")
	eyes(m, 0.3, -1.72, 0.22, 0.22)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			part(m, "Flipper", Vector3.new(0.7, 0.25, 0.5), pet.Color, CFrame.new(sx * 0.95, -0.4, sz * 0.7), "Ellipsoid")
		end
	end
	return body
end

function Builders.Blob(m, pet)
	local body = part(m, "Body", Vector3.new(2.1, 1.8, 2.1), pet.Color, CFrame.new(), "Ellipsoid")
	body.Material = Enum.Material.Glass
	body.Transparency = 0.15
	part(m, "Drop", Vector3.new(0.5, 0.7, 0.5), pet.Accent, CFrame.new(0, 1.2, 0), "Ellipsoid")
	part(m, "Core", Vector3.one * 0.8, pet.Accent, CFrame.new(0, -0.2, 0.2), "Ball").Transparency = 0.4
	eyes(m, 0.25, -0.95, 0.38, 0.38)
	return body
end

function Builders.Penguin(m, pet)
	local body = part(m, "Body", Vector3.new(1.8, 2.3, 1.8), pet.Color, CFrame.new(), "Ellipsoid")
	part(m, "Belly", Vector3.new(1.3, 1.8, 0.5), WHITE, CFrame.new(0, -0.15, -0.72), "Ellipsoid")
	part(m, "Beak", Vector3.new(0.45, 0.25, 0.5), pet.Accent, CFrame.new(0, 0.55, -0.98), "Ellipsoid")
	eyes(m, 0.8, -0.82, 0.3, 0.26)
	for _, s in { -1, 1 } do
		part(m, "Flipper", Vector3.new(0.25, 1.1, 0.5), pet.Color, CFrame.new(s * 0.95, -0.1, 0) * CFrame.Angles(0, 0, s * 0.25), "Ellipsoid")
		part(m, "Foot", Vector3.new(0.5, 0.15, 0.6), pet.Accent, CFrame.new(s * 0.4, -1.15, -0.3), "Ellipsoid")
	end
	return body
end

function Builders.Fish(m, pet)
	local body = part(m, "Body", Vector3.new(1.4, 1.4, 2.8), pet.Color, CFrame.new(), "Ellipsoid")
	part(m, "Belly", Vector3.new(1.1, 0.7, 2.2), pet.Accent, CFrame.new(0, -0.38, -0.1), "Ellipsoid")
	part(m, "Fin", Vector3.new(0.18, 0.9, 0.8), pet.Color, CFrame.new(0, 0.8, 0.15) * CFrame.Angles(-0.5, 0, 0))
	part(m, "Tail", Vector3.new(0.18, 1.3, 0.6), pet.Color, CFrame.new(0, 0, 1.6))
	for _, s in { -1, 1 } do
		part(m, "SideFin", Vector3.new(0.6, 0.12, 0.45), pet.Color, CFrame.new(s * 0.75, -0.3, -0.2) * CFrame.Angles(0, 0, s * -0.4))
	end
	eyes(m, 0.25, -0.95, 0.5, 0.26)
	return body
end

function Builders.Axolotl(m, pet)
	local body = part(m, "Body", Vector3.new(1.4, 1.1, 2.4), pet.Color, CFrame.new(0, -0.1, 0.3), "Ellipsoid")
	part(m, "Head", Vector3.new(1.7, 1.3, 1.4), pet.Color, CFrame.new(0, 0.15, -0.9), "Ellipsoid")
	for _, s in { -1, 1 } do
		for i = 0, 2 do
			part(m, "Gill", Vector3.new(0.55, 0.18, 0.18), pet.Accent, CFrame.new(s * 0.95, 0.45 - i * 0.28, -0.7) * CFrame.Angles(0, 0, s * (0.5 - i * 0.4)), "Ellipsoid")
		end
	end
	part(m, "Tail", Vector3.new(0.18, 0.8, 1.2), pet.Accent, CFrame.new(0, 0, 1.8))
	eyes(m, 0.35, -1.55, 0.42, 0.24)
	return body
end

function Builders.Whale(m, pet)
	local body = part(m, "Body", Vector3.new(2.4, 2.0, 3.2), pet.Color, CFrame.new(), "Ellipsoid")
	part(m, "Belly", Vector3.new(1.9, 1.0, 2.8), pet.Accent, CFrame.new(0, -0.55, -0.1), "Ellipsoid")
	for _, s in { -1, 1 } do
		part(m, "Fluke", Vector3.new(0.9, 0.15, 0.6), pet.Color, CFrame.new(s * 0.45, 0.2, 1.85) * CFrame.Angles(0, s * 0.4, 0), "Ellipsoid")
		part(m, "Flipper", Vector3.new(0.8, 0.15, 0.5), pet.Color, CFrame.new(s * 1.2, -0.4, -0.3) * CFrame.Angles(0, 0, s * -0.4), "Ellipsoid")
	end
	part(m, "Spout", Vector3.new(0.3, 0.5, 0.3), Color3.fromRGB(170, 230, 255), CFrame.new(0, 1.2, -0.4), "Ellipsoid").Transparency = 0.3
	eyes(m, 0.2, -1.42, 0.7, 0.28)
	return body
end

function Builders.Jelly(m, pet)
	local body = part(m, "Body", Vector3.new(2.1, 1.5, 2.1), pet.Color, CFrame.new(0, 0.4, 0), "Ellipsoid")
	body.Material = Enum.Material.Glass
	body.Transparency = 0.2
	part(m, "Inner", Vector3.new(1.3, 0.9, 1.3), pet.Accent, CFrame.new(0, 0.35, 0), "Ellipsoid").Material = Enum.Material.Neon
	for i = 1, 6 do
		local a = (i / 6) * math.pi * 2
		local t = part(m, "Tentacle", Vector3.new(1.3, 0.12, 0.12), pet.Accent, CFrame.new(math.cos(a) * 0.55, -0.6, math.sin(a) * 0.55) * CFrame.Angles(0, 0, math.pi / 2), "Cylinder")
		t.Transparency = 0.15
	end
	eyes(m, 0.35, -0.98, 0.35, 0.26)
	local light = Instance.new("PointLight")
	light.Color = pet.Accent
	light.Range = 8
	light.Brightness = 1.5
	light.Parent = body
	return body
end

-- Optional VFX pack: soft-toy pet meshes (vfx/meshes/pet_<shape>.obj) + baked textures.
local VFX: any = nil
do
	local folder = ReplicatedStorage:FindFirstChild("VFX")
	local mod = folder and folder:FindFirstChild("VFX")
	if mod and mod:IsA("ModuleScript") then
		local ok, result = pcall(require, mod)
		VFX = if ok then result else nil
	end
end

local function packPet(petId: string, pet: Config.Pet): Model?
	if not VFX then
		return nil
	end
	local mesh = VFX.Mesh("pet_" .. pet.Shape:lower())
	local texture = VFX.Texture("pet_" .. petId)
	if not (mesh and texture) then
		if mesh then
			mesh:Destroy()
		end
		return nil
	end
	mesh.Name = "Body"
	mesh.TextureID = texture
	mesh.Color = Color3.new(1, 1, 1)
	mesh.Material = Enum.Material.SmoothPlastic
	local m = Instance.new("Model")
	m.Name = petId
	mesh.CFrame = CFrame.new()
	mesh.Parent = m
	m.PrimaryPart = mesh
	prepare(m)
	return m
end

function EggModels.BuildPet(petId: string): Model
	local fromPack = Config.Pets[petId] and packPet(petId, Config.Pets[petId])
	if fromPack then
		return fromPack
	end
	local custom = ReplicatedStorage:FindFirstChild("PetModels")
	local template = custom and custom:FindFirstChild(petId)
	if template and template:IsA("Model") then
		local clone = template:Clone()
		prepare(clone)
		if not clone.PrimaryPart then
			clone.PrimaryPart = clone:FindFirstChildWhichIsA("BasePart", true)
		end
		return clone
	end

	local pet = Config.Pets[petId]
	assert(pet, "unknown pet " .. tostring(petId))
	local m = Instance.new("Model")
	m.Name = petId
	local builder = Builders[pet.Shape] or Builders.Blob
	m.PrimaryPart = builder(m, pet)
	prepare(m)
	return m
end

export type EggBuild = { model: Model, shell: BasePart, cracks: { BasePart } }

-- Builds an egg (2.4 x 3 x 2.4 studs) with `crackCount` hidden crack lines
-- placed with the given Random so every client builds the same egg.
function EggModels.BuildEgg(eggId: string, rng: Random, crackCount: number?): EggBuild
	local egg = Config.Eggs[eggId]
	assert(egg, "unknown egg " .. tostring(eggId))
	local custom = ReplicatedStorage:FindFirstChild("EggModels")
	local template = custom and custom:FindFirstChild(eggId)
	local m: Model
	local shell: BasePart
	local a, b = 1.2, 1.5 -- ellipsoid half-sizes (x/z, y)
	if template and template:IsA("Model") then
		m = template:Clone()
		shell = (m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)) :: BasePart
		a, b = shell.Size.X / 2, shell.Size.Y / 2
	else
		m = Instance.new("Model")
		shell = part(m, "Shell", Vector3.new(a * 2, b * 2, a * 2), egg.Color, CFrame.new(), "Ellipsoid")
		-- Spots
		for _ = 1, 7 do
			local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.7, 1), rng:NextNumber(-1, 1)).Unit
			local p = Vector3.new(dir.X * a, dir.Y * b, dir.Z * a)
			local n = Vector3.new(p.X / (a * a), p.Y / (b * b), p.Z / (a * a)).Unit
			local s = rng:NextNumber(0.45, 0.75)
			part(m, "Spot", Vector3.new(s, s, 0.16), egg.SpotColor, CFrame.lookAt(p, p + n), "Ellipsoid")
		end
	end
	m.Name = eggId
	m.PrimaryPart = shell

	-- Cracks: short zig-zag lines lying on the shell surface, hidden until revealed.
	local cracks = {}
	for _ = 1, crackCount or 24 do
		local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.55, 1), rng:NextNumber(-1, 1)).Unit
		local p = Vector3.new(dir.X * a, dir.Y * b, dir.Z * a)
		local n = Vector3.new(p.X / (a * a), p.Y / (b * b), p.Z / (a * a)).Unit
		local base = CFrame.lookAt(p + n * 0.03, p + n * 2) * CFrame.Angles(0, 0, rng:NextNumber(0, math.pi * 2))
		local bend = rng:NextNumber(0.5, 1.0) * (if rng:NextNumber() < 0.5 then -1 else 1)
		local seg1 = part(m, "Crack", Vector3.new(0.6, 0.07, 0.06), BLACK, base)
		local seg2 = part(m, "Crack", Vector3.new(0.45, 0.07, 0.06), BLACK, base * CFrame.new(0.28, 0, 0) * CFrame.Angles(0, 0, bend) * CFrame.new(0.2, 0, 0))
		for _, seg in { seg1, seg2 } do
			seg.Transparency = 1
			table.insert(cracks, seg)
		end
	end

	prepare(m)
	return { model = m, shell = shell, cracks = cracks }
end

return EggModels
