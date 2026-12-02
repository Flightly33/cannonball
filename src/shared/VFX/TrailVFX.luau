--!strict
-- TrailVFX
-- Jump/cannonball trails from the VFX pack textures.
--
--   local trail = TrailVFX.Attach(character, "Rainbow")
--   trail:SetEnabled(true)   -- e.g. only while airborne
--   trail:Destroy()

local VFX = require(script.Parent:WaitForChild("VFX"))

local TrailVFX = {}
TrailVFX.__index = TrailVFX

export type TrailDef = { Name: string, Texture: string, Theme: string?, Tint: boolean, Width: number, Life: number, Glow: number }

TrailVFX.Catalog = {
	Water = { Name = "Splash Trail", Texture = "trail_water", Theme = "Blue", Tint = true, Width = 2.2, Life = 0.5, Glow = 0.4 },
	Neon = { Name = "Neon Trail", Texture = "trail_neon", Theme = "Neon", Tint = true, Width = 1.6, Life = 0.45, Glow = 1 },
	Stars = { Name = "Star Trail", Texture = "trail_stars", Theme = "Gold", Tint = true, Width = 2.4, Life = 0.7, Glow = 1 },
	Studs = { Name = "Stud Trail", Texture = "trail_studs", Theme = "Gold", Tint = true, Width = 2.0, Life = 0.6, Glow = 0.3 },
	Rainbow = { Name = "Rainbow Trail", Texture = "trail_rainbow", Tint = false, Width = 2.6, Life = 0.6, Glow = 0.6 },
	Fire = { Name = "Inferno Trail", Texture = "trail_fire", Tint = false, Width = 2.4, Life = 0.5, Glow = 1 },
	Galaxy = { Name = "Galaxy Trail", Texture = "trail_galaxy", Tint = false, Width = 2.6, Life = 0.7, Glow = 0.8 },
} :: { [string]: TrailDef }

export type TrailHandle = typeof(setmetatable({} :: { trail: Trail, a0: Attachment, a1: Attachment }, TrailVFX))

function TrailVFX.Attach(character: Model, trailId: string): TrailHandle?
	local def = TrailVFX.Catalog[trailId]
	local root = character:FindFirstChild("HumanoidRootPart")
	if not def or not (root and root:IsA("BasePart")) then
		return nil
	end
	local a0 = Instance.new("Attachment")
	a0.Name = "TrailTop"
	a0.Position = Vector3.new(0, def.Width / 2, 0)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Name = "TrailBottom"
	a1.Position = Vector3.new(0, -def.Width / 2, 0)
	a1.Parent = root
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Texture = VFX.TextureOr(def.Texture)
	trail.TextureMode = Enum.TextureMode.Wrap
	trail.TextureLength = def.Width * 2
	trail.Lifetime = def.Life
	trail.MinLength = 0.05
	trail.FaceCamera = true
	trail.LightEmission = def.Glow
	trail.LightInfluence = 0
	trail.Color = if def.Tint then VFX.Theme(def.Theme).Main else ColorSequence.new(Color3.new(1, 1, 1))
	trail.Transparency = VFX.NS(0, 0.1, 0.7, 0.4, 1, 1)
	trail.WidthScale = VFX.NS(0, 1, 1, 0.2)
	trail.Parent = root
	return setmetatable({ trail = trail, a0 = a0, a1 = a1 }, TrailVFX)
end

function TrailVFX.SetEnabled(self: TrailHandle, enabled: boolean)
	self.trail.Enabled = enabled
end

function TrailVFX.Destroy(self: TrailHandle)
	self.trail:Destroy()
	self.a0:Destroy()
	self.a1:Destroy()
end

return TrailVFX
