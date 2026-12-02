--!strict
-- WorldVFX
-- World dressing from the VFX pack: planets (Galaxy world), animated pool caustics, pool-tile
-- skins and diving-board skins.
--
--   WorldVFX.Planet("planet_gas_orange", CFrame.new(0, 600, -900), 250, { Ring = true })
--   WorldVFX.Caustics(poolFloorPart)               -- two scrolling caustic layers (client)
--   WorldVFX.PoolSkin(poolFloorPart, "pool_tile_neon")
--   WorldVFX.BoardSkin(boardMeshPart, "board_galaxy")

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local VFX = require(script.Parent:WaitForChild("VFX"))

local WorldVFX = {}

-- Average colour per planet, used when the planet mesh/texture isn't imported yet.
local PLANET_FALLBACK = {
	planet_gas_orange = Color3.fromRGB(235, 140, 60),
	planet_ice = Color3.fromRGB(170, 230, 255),
	planet_lava = Color3.fromRGB(90, 45, 50),
	planet_candy = Color3.fromRGB(255, 170, 215),
	planet_ocean = Color3.fromRGB(50, 140, 230),
	planet_storm_purple = Color3.fromRGB(140, 80, 220),
	planet_moon = Color3.fromRGB(165, 165, 180),
}

export type PlanetOptions = { Ring: boolean?, Spin: number?, Parent: Instance? }

-- Builds a planet (MeshPart with the planet texture if available, else a coloured Ball).
function WorldVFX.Planet(textureName: string, cframe: CFrame, radius: number, options: PlanetOptions?): Model
	local opts = options or {}
	local model = Instance.new("Model")
	model.Name = textureName
	local body: BasePart
	local mesh = VFX.Mesh("planet_sphere")
	local texId = VFX.Texture(textureName)
	if mesh and texId then
		mesh.TextureID = texId
		mesh.Size = Vector3.one * radius * 2
		body = mesh
	else
		local ball = Instance.new("Part")
		ball.Shape = Enum.PartType.Ball
		ball.Size = Vector3.one * radius * 2
		ball.Material = Enum.Material.SmoothPlastic
		ball.Color = PLANET_FALLBACK[textureName] or Color3.fromRGB(150, 150, 200)
		body = ball
	end
	body.Name = "Body"
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CastShadow = false
	body.CFrame = cframe
	body.Parent = model
	model.PrimaryPart = body

	if opts.Ring then
		local ring = VFX.Mesh("planet_ring")
		local ringTex = VFX.Texture("planet_ring_strip")
		if ring and ringTex then
			ring.TextureID = ringTex
			ring.Size = Vector3.new(radius * 4.6, 0.1, radius * 4.6)
			ring.Anchored = true
			ring.CanCollide = false
			ring.CanQuery = false
			ring.CFrame = cframe * CFrame.Angles(math.rad(18), 0, math.rad(8))
			ring.Name = "Ring"
			ring.Parent = model
		end
	end

	model.Parent = opts.Parent or VFX.Folder()
	local spin = opts.Spin or 0.03
	if spin ~= 0 then
		-- Slow spin, client-side (cheap: one CFrame per planet per frame)
		local conn: RBXScriptConnection
		conn = RunService.Heartbeat:Connect(function(dt)
			if not body.Parent then
				conn:Disconnect()
				return
			end
			body.CFrame *= CFrame.Angles(0, spin * dt, 0)
		end)
	end
	return model
end

-- Two caustic Texture layers on the top face of a pool floor, scrolling in different directions.
function WorldVFX.Caustics(floor: BasePart, tint: Color3?, studsPerTile: number?): { Texture }
	local id = VFX.Texture("water_caustics_tile")
	if not id then
		return {}
	end
	local layers = {}
	for i, dir in { Vector2.new(1, 0.6), Vector2.new(-0.7, 1) } do
		local t = Instance.new("Texture")
		t.Name = "Caustics" .. i
		t.Face = Enum.NormalId.Top
		t.Texture = id
		t.Color3 = tint or Color3.fromRGB(220, 250, 255)
		t.Transparency = 0.45 + 0.15 * i
		t.StudsPerTileU = (studsPerTile or 24) * (1 + 0.37 * (i - 1))
		t.StudsPerTileV = t.StudsPerTileU
		t.Parent = floor
		-- Endless scroll: tween offset by one tile, repeat
		local info = TweenInfo.new(14 + i * 5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1)
		TweenService:Create(t, info, {
			OffsetStudsU = dir.X * t.StudsPerTileU,
			OffsetStudsV = dir.Y * t.StudsPerTileV,
		}):Play()
		table.insert(layers, t)
	end
	return layers
end

-- Applies a seamless pool-tile skin to every face of a part (floor + walls).
function WorldVFX.PoolSkin(part: BasePart, skin: string, studsPerTile: number?): boolean
	local id = VFX.Texture(skin)
	if not id then
		return false
	end
	for _, old in part:GetChildren() do
		if old:IsA("Texture") and old.Name == "PoolSkin" then
			old:Destroy()
		end
	end
	for _, face in Enum.NormalId:GetEnumItems() do
		local t = Instance.new("Texture")
		t.Name = "PoolSkin"
		t.Face = face
		t.Texture = id
		t.StudsPerTileU = studsPerTile or 8
		t.StudsPerTileV = studsPerTile or 8
		t.Parent = part
	end
	return true
end

-- Board skins are made for the pack's diving_board mesh (planar top UVs).
function WorldVFX.BoardSkin(board: MeshPart, skin: string): boolean
	local id = VFX.Texture(skin)
	if not id then
		return false
	end
	board.TextureID = id
	return true
end

return WorldVFX
