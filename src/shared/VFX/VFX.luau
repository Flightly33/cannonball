--!strict
-- VFX (core)
-- Finds the VFX pack's textures/meshes and provides shared helpers for every effect module.
--
-- Where assets come from (first match wins):
--   1. An uploaded id in VFXAssets (vfx/asset_ids.json -> make_luau_assets.py)
--   2. ReplicatedStorage.VFXTextures.<name>  (Decal / Texture / ImageLabel / StringValue)
--      ReplicatedStorage.VFXMeshes.<name>    (a MeshPart template, e.g. from the 3D Importer)
--   3. A built-in Roblox texture, so effects still work before anything is uploaded.
-- The easy path: Asset Manager > Bulk Import the vfx/textures PNGs, drag them into a Folder
-- named VFXTextures in ReplicatedStorage (keeps the file names), and import the vfx/meshes OBJs
-- into a Folder named VFXMeshes. No ids to copy.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Assets = require(script.Parent:WaitForChild("VFXAssets"))

local VFX = {}

VFX.Assets = Assets

-- Built-in textures that ship with every Roblox client.
VFX.Builtin = {
	Sparkle = "rbxasset://textures/particles/sparkles_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Fire = "rbxasset://textures/particles/fire_main.dds",
}

-- Sensible built-in stand-ins per pack texture (anything not listed uses Sparkle).
local FALLBACKS: { [string]: string } = {
	mist = VFX.Builtin.Smoke,
	foam_puff = VFX.Builtin.Smoke,
	smoke_puff_flipbook = VFX.Builtin.Smoke,
	fire_flipbook = VFX.Builtin.Fire,
	aura_flame_tongue = VFX.Builtin.Fire,
	galaxy_dust = VFX.Builtin.Smoke,
}

local cacheTex: { [string]: string } = {} -- hits only, so textures imported later still resolve

local function folderValue(folderName: string, name: string): Instance?
	local folder = ReplicatedStorage:FindFirstChild(folderName)
	return folder and folder:FindFirstChild(name)
end

-- Returns the pack texture's content id, or nil if it isn't available yet.
function VFX.Texture(name: string): string?
	local cached = cacheTex[name]
	if cached then
		return cached
	end
	local info = Assets.Textures[name]
	local id: string? = info and info.Id or nil
	if not id then
		local inst = folderValue("VFXTextures", name)
		if inst then
			if inst:IsA("Decal") or inst:IsA("Texture") then
				id = inst.Texture
			elseif inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
				id = inst.Image
			elseif inst:IsA("StringValue") then
				id = inst.Value
			end
		end
	end
	if id == "" then
		return nil
	end
	if id then
		cacheTex[name] = id
	end
	return id
end

-- Pack texture or a built-in stand-in. Second result: true when the real pack texture is used.
function VFX.TextureOr(name: string, fallback: string?): (string, boolean)
	local id = VFX.Texture(name)
	if id then
		return id, true
	end
	return fallback or FALLBACKS[name] or VFX.Builtin.Sparkle, false
end

-- Applies flipbook settings for a pack flipbook texture (only if the real texture is in use).
-- mode: "OneShot" | "Loop" | "PingPong" | "Random"; fps: frames per second (0 = static frame).
function VFX.ApplyFlipbook(emitter: ParticleEmitter, name: string, isReal: boolean, mode: string?, fps: number?)
	local info = Assets.Textures[name]
	if not (isReal and info and info.Flipbook) then
		return
	end
	emitter.FlipbookLayout = (Enum.ParticleFlipbookLayout :: any)[info.Flipbook]
	emitter.FlipbookMode = (Enum.ParticleFlipbookMode :: any)[mode or "Loop"]
	if fps then
		emitter.FlipbookFramerate = NumberRange.new(fps)
	end
	emitter.FlipbookStartRandom = mode == "Random" or mode == "Loop"
end

-- MeshPart template clone for a pack mesh, or nil (callers fall back to primitives).
function VFX.Mesh(name: string): MeshPart?
	local template = folderValue("VFXMeshes", name)
	if template then
		if template:IsA("MeshPart") then
			return template:Clone()
		elseif template:IsA("Model") then
			local mp = template:FindFirstChildWhichIsA("MeshPart", true)
			if mp then
				return mp:Clone()
			end
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Quality & settings
---------------------------------------------------------------------------
export type Quality = "Low" | "Medium" | "High"

-- Reads the local player's "VFXQuality" attribute (set it from your settings menu).
function VFX.Quality(): Quality
	local player = Players.LocalPlayer
	local q = player and player:GetAttribute("VFXQuality")
	if q == "Low" or q == "Medium" or q == "High" then
		return q
	end
	return "High"
end

-- Particle-count multiplier for the current quality.
function VFX.Density(): number
	local q = VFX.Quality()
	return if q == "Low" then 0.35 elseif q == "Medium" then 0.7 else 1
end

---------------------------------------------------------------------------
-- Colour themes (splash colours, auras, trails)
---------------------------------------------------------------------------
local function seq(...: Color3): ColorSequence
	local cols = { ... }
	if #cols == 1 then
		return ColorSequence.new(cols[1])
	end
	local keys = {}
	for i, c in cols do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / (#cols - 1), c))
	end
	return ColorSequence.new(keys)
end
VFX.Sequence = seq

local RGB = Color3.fromRGB
export type Theme = { Main: ColorSequence, Light: Color3, Accent: Color3, Special: string? }

VFX.Themes = {
	Blue = { Main = seq(RGB(90, 200, 255), RGB(40, 140, 255)), Light = RGB(200, 240, 255), Accent = RGB(40, 140, 255) },
	Aqua = { Main = seq(RGB(80, 255, 230), RGB(30, 200, 210)), Light = RGB(210, 255, 250), Accent = RGB(20, 190, 200) },
	Purple = { Main = seq(RGB(190, 120, 255), RGB(130, 60, 230)), Light = RGB(235, 215, 255), Accent = RGB(140, 70, 240) },
	Pink = { Main = seq(RGB(255, 140, 210), RGB(255, 80, 170)), Light = RGB(255, 225, 245), Accent = RGB(255, 70, 160) },
	Orange = { Main = seq(RGB(255, 190, 80), RGB(255, 120, 40)), Light = RGB(255, 235, 200), Accent = RGB(255, 120, 30) },
	Green = { Main = seq(RGB(140, 255, 110), RGB(60, 210, 80)), Light = RGB(220, 255, 210), Accent = RGB(50, 200, 70) },
	Gold = { Main = seq(RGB(255, 230, 110), RGB(255, 180, 30)), Light = RGB(255, 250, 210), Accent = RGB(255, 190, 40), Special = "Gold" },
	Rainbow = {
		Main = seq(RGB(255, 80, 80), RGB(255, 200, 50), RGB(90, 235, 90), RGB(60, 190, 255), RGB(170, 90, 255)),
		Light = RGB(255, 255, 255),
		Accent = RGB(255, 120, 220),
		Special = "Rainbow",
	},
	Galaxy = { Main = seq(RGB(120, 70, 255), RGB(230, 90, 220), RGB(90, 210, 255)), Light = RGB(240, 220, 255), Accent = RGB(200, 80, 255), Special = "Galaxy" },
	Neon = { Main = seq(RGB(60, 255, 255), RGB(255, 60, 240)), Light = RGB(230, 255, 255), Accent = RGB(255, 60, 240), Special = "Neon" },
	Toxic = { Main = seq(RGB(190, 255, 60), RGB(80, 220, 40)), Light = RGB(240, 255, 200), Accent = RGB(120, 255, 40), Special = "Toxic" },
	Fire = { Main = seq(RGB(255, 230, 120), RGB(255, 120, 30), RGB(220, 40, 20)), Light = RGB(255, 240, 200), Accent = RGB(255, 100, 20), Special = "Fire" },
} :: { [string]: Theme }

function VFX.Theme(name: string?): Theme
	return VFX.Themes[name or "Blue"] or VFX.Themes.Blue
end

---------------------------------------------------------------------------
-- Instance helpers
---------------------------------------------------------------------------
local effectsFolder: Folder? = nil
function VFX.Folder(): Folder
	if not effectsFolder or not effectsFolder.Parent then
		local f = workspace:FindFirstChild("VFX")
		if not (f and f:IsA("Folder")) then
			f = Instance.new("Folder")
			f.Name = "VFX"
			f.Parent = workspace
		end
		effectsFolder = f :: Folder
	end
	return effectsFolder :: Folder
end

-- Invisible anchored part to hang emitters/attachments on. Destroyed after `life` seconds.
function VFX.Anchor(cframe: CFrame, life: number?): Part
	local p = Instance.new("Part")
	p.Name = "VFXAnchor"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(0.2, 0.2, 0.2)
	p.CFrame = cframe
	p.Parent = VFX.Folder()
	if life then
		Debris:AddItem(p, life)
	end
	return p
end

-- Creates a ParticleEmitter (Rate 0 unless given) with the given properties.
function VFX.Emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Rate = 0
	e.LightEmission = 0.4
	e.LightInfluence = 0
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

-- Number sequence helper: VFX.NS(0, 1, 0.5, 3, 1, 0) -> keypoints (t, v) pairs.
function VFX.NS(...: number): NumberSequence
	local args = { ... }
	if #args == 1 then
		return NumberSequence.new(args[1])
	end
	local keys = {}
	for i = 1, #args, 2 do
		table.insert(keys, NumberSequenceKeypoint.new(args[i], args[i + 1]))
	end
	return NumberSequence.new(keys)
end

function VFX.Cleanup(inst: Instance, after: number)
	Debris:AddItem(inst, after)
end

return VFX
