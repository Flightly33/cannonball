--!strict
-- AuraVFX
-- Player auras built from the VFX pack: rising wisp beams around the body, a spinning stud-rune
-- ground ring, and theme particles. Light enough to run on many players at once.
--
--   local handle = AuraVFX.Attach(character, "Galaxy")
--   handle:Destroy()
-- Catalog: AuraVFX.Catalog (add your own entries; keys are the aura ids you sell/award).
-- Auras are cosmetic; render them on every client (e.g. from a replicated "Aura" attribute).

local VFX = require(script.Parent:WaitForChild("VFX"))

local AuraVFX = {}
AuraVFX.__index = AuraVFX

export type AuraDef = {
	Name: string,
	Rarity: string,
	Theme: string,
	Wisps: number, -- rising beams around the body
	Particle: string?, -- pack texture rising from the feet
	ParticleFlipbook: string?, -- flipbook mode if Particle is a flipbook
	Ring: boolean,
	Sparkles: boolean,
	Lightning: boolean?,
}

AuraVFX.Catalog = {
	Aqua = { Name = "Aqua Aura", Rarity = "Rare", Theme = "Aqua", Wisps = 3, Particle = "bubble", Ring = true, Sparkles = false },
	Fire = { Name = "Inferno Aura", Rarity = "Epic", Theme = "Fire", Wisps = 4, Particle = "fire_flipbook", ParticleFlipbook = "Loop", Ring = false, Sparkles = false },
	Stud = { Name = "Stud Aura", Rarity = "Epic", Theme = "Gold", Wisps = 3, Particle = "stud", Ring = true, Sparkles = true },
	Galaxy = { Name = "Galaxy Aura", Rarity = "Legendary", Theme = "Galaxy", Wisps = 5, Particle = "twinkle_flipbook", ParticleFlipbook = "Loop", Ring = true, Sparkles = true },
	Storm = { Name = "Storm Aura", Rarity = "Legendary", Theme = "Neon", Wisps = 4, Particle = "energy_streak", Ring = true, Sparkles = false, Lightning = true },
	Rainbow = { Name = "Rainbow Aura", Rarity = "Mythic", Theme = "Rainbow", Wisps = 6, Particle = "sparkle_star", Ring = true, Sparkles = true },
} :: { [string]: AuraDef }

export type Aura = typeof(setmetatable({} :: { parts: { Instance } }, AuraVFX))

function AuraVFX.Attach(character: Model, auraId: string): Aura?
	local def = AuraVFX.Catalog[auraId]
	local root = character:FindFirstChild("HumanoidRootPart")
	if not def or not (root and root:IsA("BasePart")) then
		return nil
	end
	local theme = VFX.Theme(def.Theme)
	local density = VFX.Density()
	local parts: { Instance } = {}

	local feet = Instance.new("Attachment")
	feet.Name = "AuraFeet"
	feet.Position = Vector3.new(0, -2.9, 0)
	feet.Parent = root
	table.insert(parts, feet)

	-- Rising wisps: beams from around the feet up past the head, scrolling upward.
	local wispTex = VFX.TextureOr("aura_wisp_strip")
	local n = math.max(1, math.floor(def.Wisps * (if density < 0.5 then 0.5 else 1)))
	for i = 1, n do
		local a = (i / n) * math.pi * 2
		local bottom = Instance.new("Attachment")
		bottom.Position = Vector3.new(math.cos(a) * 1.6, -2.9, math.sin(a) * 1.6)
		bottom.Parent = root
		local top = Instance.new("Attachment")
		top.Position = Vector3.new(math.cos(a + 0.5) * 0.9, 3.2, math.sin(a + 0.5) * 0.9)
		top.Parent = root
		local beam = Instance.new("Beam")
		beam.Attachment0 = bottom
		beam.Attachment1 = top
		beam.Texture = wispTex
		beam.TextureMode = Enum.TextureMode.Wrap
		beam.TextureLength = 4
		beam.TextureSpeed = -1.4 -- scroll upward
		beam.Color = theme.Main
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.FaceCamera = true
		beam.Width0 = 1.6
		beam.Width1 = 0.4
		beam.CurveSize0 = 1.2
		beam.CurveSize1 = -0.6
		beam.Transparency = VFX.NS(0, 1, 0.2, 0.35, 0.8, 0.45, 1, 1)
		beam.Parent = root
		table.insert(parts, bottom)
		table.insert(parts, top)
		table.insert(parts, beam)
	end

	-- Ground ring of studs/runes, slowly spinning.
	if def.Ring then
		local ringTex = VFX.TextureOr("aura_ring_studs")
		local ring = VFX.Emitter(feet, {
			Texture = ringTex,
			Color = theme.Main,
			Rate = 1.2,
			Lifetime = NumberRange.new(1.6),
			Size = VFX.NS(0, 5, 1, 7),
			Transparency = VFX.NS(0, 1, 0.2, 0.25, 0.8, 0.35, 1, 1),
			Speed = NumberRange.new(0.01),
			EmissionDirection = Enum.NormalId.Top,
			Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
			RotSpeed = NumberRange.new(40),
			LightEmission = 1,
		})
		table.insert(parts, ring)
	end

	-- Theme particles rising from the feet.
	if def.Particle then
		local id, real = VFX.TextureOr(def.Particle)
		local p = VFX.Emitter(feet, {
			Texture = id,
			Color = if def.Particle == "fire_flipbook" then ColorSequence.new(Color3.new(1, 1, 1)) else theme.Main,
			Rate = 8 * density,
			Lifetime = NumberRange.new(0.8, 1.4),
			Size = VFX.NS(0, 0.5, 0.5, 0.7, 1, 0),
			Speed = NumberRange.new(3, 6),
			SpreadAngle = Vector2.new(20, 20),
			EmissionDirection = Enum.NormalId.Top,
			Shape = Enum.ParticleEmitterShape.Disc,
			ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
			Rotation = NumberRange.new(0, 360),
			LightEmission = 0.9,
		})
		if def.Particle == "energy_streak" then
			p.Orientation = Enum.ParticleOrientation.VelocityParallel
		end
		VFX.ApplyFlipbook(p, def.Particle, real, def.ParticleFlipbook or "Loop", 20)
		table.insert(parts, p)
	end

	if def.Sparkles then
		local sp = VFX.Emitter(root, {
			Texture = VFX.TextureOr("sparkle_star"),
			Color = ColorSequence.new(theme.Light),
			Rate = 4 * density,
			Lifetime = NumberRange.new(0.6, 1.0),
			Size = VFX.NS(0, 0, 0.5, 0.6, 1, 0),
			Speed = NumberRange.new(0.5, 1.5),
			Shape = Enum.ParticleEmitterShape.Sphere,
			ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
			RotSpeed = NumberRange.new(-90, 90),
			LightEmission = 1,
		})
		table.insert(parts, sp)
	end

	if def.Lightning then
		local id, real = VFX.TextureOr("lightning_variants")
		local bolt = VFX.Emitter(root, {
			Texture = id,
			Color = ColorSequence.new(theme.Light),
			Rate = 3,
			Lifetime = NumberRange.new(0.08, 0.12),
			Size = NumberSequence.new(3.5),
			Speed = NumberRange.new(0),
			Shape = Enum.ParticleEmitterShape.Cylinder,
			LightEmission = 1,
			Rotation = NumberRange.new(-30, 30),
		})
		VFX.ApplyFlipbook(bolt, "lightning_variants", real, "Random", 0)
		table.insert(parts, bolt)
	end

	-- Soft light so the aura tints the surroundings a little.
	local glow = Instance.new("PointLight")
	glow.Color = theme.Accent
	glow.Range = 9
	glow.Brightness = 1.2
	glow.Shadows = false
	glow.Parent = root
	table.insert(parts, glow)

	return setmetatable({ parts = parts }, AuraVFX)
end

function AuraVFX.Destroy(self: Aura)
	for _, p in self.parts do
		p:Destroy()
	end
	table.clear(self.parts)
end

return AuraVFX
