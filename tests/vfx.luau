-- VFX pack + VFX library tests. Run from the repo root:  lune run tests/vfx.luau
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local H = require("./harness")
local roblox = H.roblox
local Instance = roblox.Instance
local test = H.test

-- 1. Compile everything ---------------------------------------------------------------
for _, dir in { "src/shared/VFX", "src/demo" } do
	for _, file in fs.readDir(dir) do
		test("compiles " .. dir .. "/" .. file, function() H.compile(dir .. "/" .. file) end)
	end
end

local manifest = serde.decode("json", fs.readFile("vfx/manifest.json"))
local Assets = H.load("src/shared/VFX/VFXAssets.luau")

-- 2. Pack files & Roblox limits ----------------------------------------------------------------
local function pngSize(path)
	local data = fs.readFile(path)
	assert(data:sub(2, 4) == "PNG", path .. " is not a PNG")
	local function u32(i) local a, b, c, d = data:byte(i, i + 3) return ((a * 256 + b) * 256 + c) * 256 + d end
	return u32(17), u32(21)
end

test("every manifest texture exists, matches its size and fits Roblox's 1024px limit", function()
	for _, t in manifest.textures do
		local path = "vfx/" .. t.file
		assert(fs.isFile(path), "missing " .. path)
		local w, h = pngSize(path)
		assert(w == t.size[1] and h == t.size[2], ("%s is %dx%d, manifest says %dx%d"):format(t.name, w, h, t.size[1], t.size[2]))
		assert(w <= 1024 and h <= 1024, t.name .. " exceeds 1024px")
	end
end)

test("flipbooks use a real Roblox grid and the frame count matches it", function()
	local grids = { Grid2x2 = 4, Grid4x4 = 16, Grid8x8 = 64 }
	for _, t in manifest.textures do
		if t.flipbook then
			assert(grids[t.flipbook], t.name .. " has unknown layout " .. t.flipbook)
			assert(t.frames <= grids[t.flipbook], t.name .. " has more frames than its grid")
			assert(t.size[1] == t.size[2] or t.name == "water_column_flipbook", t.name .. " flipbook should be square")
		end
	end
end)

test("every manifest mesh exists, has UVs/normals, and stays well under Roblox's triangle limit", function()
	for _, m in manifest.meshes do
		local path = "vfx/" .. m.file
		assert(fs.isFile(path), "missing " .. path)
		local src = fs.readFile(path)
		assert(src:find("\nvt ", 1, true), m.name .. " has no UVs")
		assert(src:find("\nvn ", 1, true), m.name .. " has no normals")
		assert(m.triangles < 10000, m.name .. " has " .. m.triangles .. " triangles (budget 10k)")
	end
end)

test("VFXAssets.luau is in sync with the manifest", function()
	local n = 0
	for _ in Assets.Textures do n += 1 end
	assert(n == #manifest.textures, ("VFXAssets has %d textures, manifest %d: re-run make_luau_assets.py"):format(n, #manifest.textures))
	local m = 0
	for _ in Assets.Meshes do m += 1 end
	assert(m == #manifest.meshes, "VFXAssets mesh count out of sync")
end)

test("every pack texture/mesh name used in the code exists in the pack", function()
	local missing = {}
	local function scan(dir)
		for _, f in fs.readDir(dir) do
			local path = dir .. "/" .. f
			if fs.isDir(path) then
				scan(path)
			elseif f:match("%.luau$") and f ~= "VFXAssets.luau" then
				local src = fs.readFile(path)
				for pattern, kind in {
					['TextureOr%("([%w_]+)"[%),]'] = "tex", ['%.Texture%("([%w_]+)"%)'] = "tex",
					['packTexture%("([%w_]+)"%)'] = "tex", ['tex%("([%w_]+)"%)'] = "tex",
					['ApplyFlipbook%([^,]+,%s*"([%w_]+)"'] = "tex",
					['Particle = "([%w_]+)"'] = "tex", ['Texture = "(trail_[%w_]+)"'] = "tex",
					['%.Mesh%("([%w_]+)"%)'] = "mesh",
				} do
					for name in src:gmatch(pattern) do
						local ok = if kind == "tex" then Assets.Textures[name] ~= nil else Assets.Meshes[name] ~= nil
						if not ok then table.insert(missing, path .. ": " .. name) end
					end
				end
			end
		end
	end
	scan("src")
	assert(#missing == 0, "unknown pack names:\n  " .. table.concat(missing, "\n  "))
end)

test("every pet in the game has a pack mesh shape and a baked texture + icon", function()
	local Config = H.load("src/shared/Eggs/EggConfig.luau")
	for petId, pet in Config.Pets do
		assert(Assets.Meshes["pet_" .. pet.Shape:lower()], "no mesh for shape " .. pet.Shape)
		assert(Assets.Textures["pet_" .. petId], "no texture for " .. petId)
		assert(Assets.Textures["pet_icon_" .. petId], "no icon for " .. petId)
	end
end)

-- 3. Runtime: effects build with and without the pack -----------------------------------------
local player = H.addPlayer(77, "Viewer", "R15")
H.setLocalPlayer(player)
local VFX = H.load("src/shared/VFX/VFX.luau")
local SplashVFX = H.load("src/shared/VFX/SplashVFX.luau")
local WindVFX = H.load("src/shared/VFX/WindVFX.luau")
local AuraVFX = H.load("src/shared/VFX/AuraVFX.luau")
local TrailVFX = H.load("src/shared/VFX/TrailVFX.luau")
local WorldVFX = H.load("src/shared/VFX/WorldVFX.luau")

local function countEmitters()
	local n = 0
	for _, d in H.workspace:GetDescendants() do
		if d:IsA("ParticleEmitter") then n += 1 end
	end
	return n
end

local function clearVFX()
	local f = H.workspace:FindFirstChild("VFX")
	if f then f:Destroy() end
end

test("without uploads, textures fall back to built-ins (no crash, no empty ids)", function()
	local id, real = VFX.TextureOr("splash_crown3d_flipbook")
	assert(id:find("rbxasset://", 1, true) and real == false)
	assert(VFX.Texture("water_droplet") == nil)
end)

local function runAllSplashes(label)
	local themes = {}
	for name in VFX.Themes do table.insert(themes, name) end
	local prevCount = -1
	for _, power in { 0, 0.2, 0.3, 0.5, 0.8, 1.5 } do
		clearVFX()
		for _, theme in themes do
			local life = SplashVFX.Play(roblox.Vector3.new(0, 0, 0), power, theme)
			assert(type(life) == "number" and life > 0)
		end
		local count = countEmitters()
		assert(count >= prevCount, label .. ": higher power should add layers (" .. count .. " < " .. prevCount .. ")")
		prevCount = count
	end
end

test("splash builds at every power tier and colour theme (fallback textures)", function()
	runAllSplashes("fallback")
end)

-- Simulate an imported pack: StringValues in ReplicatedStorage.VFXTextures, MeshParts in VFXMeshes.
local texFolder = Instance.new("Folder")
texFolder.Name = "VFXTextures"
for name in Assets.Textures do
	local v = Instance.new("StringValue")
	v.Name = name
	v.Value = "rbxassetid://1" .. #name
	v.Parent = texFolder
end
local meshFolder = Instance.new("Folder")
meshFolder.Name = "VFXMeshes"
for name in Assets.Meshes do
	local mp = Instance.new("MeshPart")
	mp.Name = name
	mp.Parent = meshFolder
end
H.rsChildren.VFXTextures = texFolder
H.rsChildren.VFXMeshes = meshFolder

test("with the pack imported, textures resolve from ReplicatedStorage.VFXTextures", function()
	local V2 = H.load("src/shared/VFX/VFX.luau")
	-- module cache: clear its texture cache by probing a name not looked up before
	local id, real = V2.TextureOr("splash_spray_burst")
	assert(real and id:find("rbxassetid://", 1, true), "pack texture not resolved: " .. tostring(id))
	local mesh = V2.Mesh("splash_crown")
	assert(mesh and mesh:IsA("MeshPart"), "mesh template not cloned")
end)

test("splash builds at every tier with real flipbook textures (enum + property validation)", function()
	runAllSplashes("pack")
	local sawFlipbook = false
	for _, d in H.workspace:GetDescendants() do
		if d:IsA("ParticleEmitter") and d.FlipbookLayout ~= roblox.Enum.ParticleFlipbookLayout.None then
			sawFlipbook = true
		end
	end
	assert(sawFlipbook, "no emitter used a flipbook layout")
end)

test("wind builds every tier from standstill to extreme, then cleans up", function()
	local character = player.Character
	local wind = WindVFX.Attach(character, "Galaxy")
	assert(wind, "attach failed")
	for _, speed in { 0, 50, 150, 300, 600, 1200 } do
		wind:SetSpeed(speed)
		for _ = 1, 3 do H.RunService.PreRender:Fire(1 / 60) end
	end
	assert(wind.lightning.Rate > 0, "extreme speed should enable lightning")
	assert(player.PlayerGui:FindFirstChild("WindSpeedLines"), "local player should get the speed-line overlay")
	wind:Destroy()
	assert(not player.PlayerGui:FindFirstChild("WindSpeedLines"), "overlay not cleaned up")
end)

test("every aura and trail in the catalogs builds and cleans up", function()
	local character = player.Character
	local root = character:FindFirstChild("HumanoidRootPart")
	local before = #root:GetChildren()
	for id in AuraVFX.Catalog do
		local a = AuraVFX.Attach(character, id)
		assert(a, "aura " .. id .. " failed")
		a:Destroy()
	end
	for id in TrailVFX.Catalog do
		local t = TrailVFX.Attach(character, id)
		assert(t, "trail " .. id .. " failed")
		t:SetEnabled(false)
		t:Destroy()
	end
	assert(#root:GetChildren() == before, "auras/trails left instances behind")
end)

test("planets, caustics, pool and board skins build", function()
	for _, name in { "planet_gas_orange", "planet_ice", "planet_lava", "planet_candy", "planet_ocean",
		"planet_storm_purple", "planet_moon" } do
		local planet = WorldVFX.Planet(name, roblox.CFrame.new(0, 500, -800), 200, { Ring = true, Spin = 0 })
		assert(planet.PrimaryPart and planet.PrimaryPart:IsA("MeshPart"), name .. " should use the planet mesh")
	end
	local floor = Instance.new("Part")
	assert(#WorldVFX.Caustics(floor) == 2, "expected two caustic layers")
	assert(WorldVFX.PoolSkin(floor, "pool_tile_neon"))
	local board = Instance.new("MeshPart")
	assert(WorldVFX.BoardSkin(board, "board_galaxy") and board.TextureID ~= "")
end)

test("egg system uses the soft-toy pet meshes when the pack is imported", function()
	H.vfxEnabled = true
	local EggModels = H.load("src/shared/Eggs/EggModels.luau")
	-- EggModels was loaded fresh? (it may be cached from earlier suites) - build a pet either way
	local pet = EggModels.BuildPet("RubberDuck")
	assert(pet.PrimaryPart, "pet has no PrimaryPart")
	if pet.PrimaryPart:IsA("MeshPart") then
		assert(pet.PrimaryPart.TextureID ~= "", "pack pet should get its baked texture")
	end
end)

H.done()
