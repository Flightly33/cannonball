--!strict
-- WindVFX
-- Wind that forms around a falling player and builds with speed (directive section 7):
--   Low      : thin air streaks trailing upward
--   Medium   : + motion-blurred air rings, swirling wind bands
--   High     : + spinning spiral ribbon (mesh, if imported), energy streaks
--   Extreme  : + lightning flickers, speed-line screen overlay (local player only)
--
--   local wind = WindVFX.Attach(character, "Blue")
--   wind:SetSpeed(fallSpeedStudsPerSecond)   -- call every frame while falling
--   wind:Destroy()                           -- on impact
-- Thresholds are in WindVFX.Tiers (studs/s); tune them to your jump speeds.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local VFX = require(script.Parent:WaitForChild("VFX"))

local WindVFX = {}
WindVFX.__index = WindVFX

WindVFX.Tiers = { Low = 30, Medium = 110, High = 260, Extreme = 520 }

export type Wind = typeof(setmetatable(
	{} :: {
		character: Model,
		root: BasePart,
		attach: Attachment,
		streaks: ParticleEmitter,
		rings: ParticleEmitter,
		energy: ParticleEmitter,
		lightning: ParticleEmitter,
		bandAtts: { Attachment },
		beams: { Beam },
		spiral: MeshPart?,
		overlay: ImageLabel?,
		gui: ScreenGui?,
		conn: RBXScriptConnection?,
		speed: number,
		clock: number,
	},
	WindVFX
))

function WindVFX.Attach(character: Model, themeName: string?): Wind?
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return nil
	end
	local theme = VFX.Theme(themeName)
	local light = ColorSequence.new(theme.Light)
	local attach = Instance.new("Attachment")
	attach.Name = "WindVFX"
	attach.Parent = root

	local streakTex = VFX.TextureOr("wind_streak")
	local streaks = VFX.Emitter(attach, {
		Texture = streakTex,
		Color = light,
		Lifetime = NumberRange.new(0.18, 0.32),
		Size = VFX.NS(0, 0.25, 1, 0.1),
		Transparency = VFX.NS(0, 0.3, 1, 1),
		Speed = NumberRange.new(30, 60),
		EmissionDirection = Enum.NormalId.Top,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Shape = Enum.ParticleEmitterShape.Cylinder,
		ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		LightEmission = 0.8,
	})
	local ringTex = VFX.TextureOr("air_ring")
	local rings = VFX.Emitter(attach, {
		Texture = ringTex,
		Color = theme.Main,
		Lifetime = NumberRange.new(0.35),
		Size = VFX.NS(0, 3, 1, 9),
		Transparency = VFX.NS(0, 0.2, 1, 1),
		Speed = NumberRange.new(25),
		EmissionDirection = Enum.NormalId.Top,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		LightEmission = 0.7,
	})
	local energyTex = VFX.TextureOr("energy_streak")
	local energy = VFX.Emitter(attach, {
		Texture = energyTex,
		Color = theme.Main,
		Lifetime = NumberRange.new(0.15, 0.25),
		Size = VFX.NS(0, 0.6, 1, 0.2),
		Speed = NumberRange.new(80, 140),
		EmissionDirection = Enum.NormalId.Top,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		SpreadAngle = Vector2.new(12, 12),
		LightEmission = 1,
	})
	local boltTex, boltReal = VFX.TextureOr("lightning_variants")
	local lightning = VFX.Emitter(attach, {
		Texture = boltTex,
		Color = ColorSequence.new(theme.Light),
		Lifetime = NumberRange.new(0.08, 0.14),
		Size = NumberSequence.new(5),
		Speed = NumberRange.new(0),
		Rotation = NumberRange.new(-180, 180),
		LightEmission = 1,
		ZOffset = 1,
	})
	VFX.ApplyFlipbook(lightning, "lightning_variants", boltReal, "Random", 0)

	-- Swirling wind bands: beams between attachments that orbit the player.
	local bandTex = VFX.TextureOr("wind_swirl_strip")
	local bandAtts, beams = {}, {}
	for _ = 1, 3 do
		local a0 = Instance.new("Attachment")
		local a1 = Instance.new("Attachment")
		a0.Parent = root
		a1.Parent = root
		local beam = Instance.new("Beam")
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Texture = bandTex
		beam.TextureMode = Enum.TextureMode.Wrap
		beam.TextureLength = 6
		beam.TextureSpeed = 3
		beam.Color = theme.Main
		beam.LightEmission = 0.8
		beam.FaceCamera = true
		beam.Width0 = 1.2
		beam.Width1 = 0.6
		beam.CurveSize0 = 3
		beam.CurveSize1 = -3
		beam.Segments = 16
		beam.Transparency = NumberSequence.new(1)
		beam.Parent = root
		table.insert(bandAtts, a0)
		table.insert(bandAtts, a1)
		table.insert(beams, beam)
	end

	local self = setmetatable({
		character = character,
		root = root,
		attach = attach,
		streaks = streaks,
		rings = rings,
		energy = energy,
		lightning = lightning,
		bandAtts = bandAtts,
		beams = beams,
		spiral = nil,
		overlay = nil,
		gui = nil,
		conn = nil,
		speed = 0,
		clock = 0,
	}, WindVFX)

	-- Spiral ribbon mesh (only if imported into ReplicatedStorage.VFXMeshes)
	local spiral = VFX.Mesh("wind_spiral")
	if spiral then
		spiral.Anchored = true
		spiral.CanCollide = false
		spiral.CanQuery = false
		spiral.CastShadow = false
		spiral.Material = Enum.Material.Neon
		spiral.Color = theme.Accent
		spiral.Transparency = 1
		spiral.Size = Vector3.new(3.4, 5, 3.4)
		spiral.Parent = VFX.Folder()
		self.spiral = spiral
	end

	-- Speed lines overlay for the local player's own character
	local player = Players.LocalPlayer
	if player and player.Character == character then
		local gui = Instance.new("ScreenGui")
		gui.Name = "WindSpeedLines"
		gui.IgnoreGuiInset = true
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 5
		local img = Instance.new("ImageLabel")
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromScale(1, 1)
		img.AnchorPoint = Vector2.new(0.5, 0.5)
		img.Position = UDim2.fromScale(0.5, 0.5)
		img.Image = VFX.TextureOr("speed_lines_overlay")
		img.ImageColor3 = theme.Light
		img.ImageTransparency = 1
		img.ScaleType = Enum.ScaleType.Stretch
		img.Parent = gui
		gui.Parent = player:FindFirstChildOfClass("PlayerGui")
		self.gui = gui
		self.overlay = img
	end

	self.conn = RunService.PreRender:Connect(function(dt)
		self:_update(dt)
	end)
	return self
end

local function ramp(speed: number, from: number, to: number): number
	return math.clamp((speed - from) / (to - from), 0, 1)
end

function WindVFX.SetSpeed(self: Wind, studsPerSecond: number)
	self.speed = math.abs(studsPerSecond)
end

function WindVFX._update(self: Wind, dt: number)
	if not self.root.Parent then
		self:Destroy()
		return
	end
	self.clock += dt
	local T = WindVFX.Tiers
	local v = self.speed
	local density = VFX.Density()
	local low = ramp(v, T.Low, T.Medium)
	local med = ramp(v, T.Medium, T.High)
	local high = ramp(v, T.High, T.Extreme)
	local extreme = ramp(v, T.Extreme, T.Extreme * 1.8)

	self.streaks.Rate = (10 + 50 * low + 60 * med) * density * (if v > T.Low then 1 else 0)
	self.streaks.Size = VFX.NS(0, 0.2 + 0.6 * med, 1, 0.05)
	self.rings.Rate = if med > 0 then (2 + 6 * med + 6 * high) * density else 0
	self.energy.Rate = if high > 0 then (10 + 40 * high) * density else 0
	self.lightning.Rate = if extreme > 0 and VFX.Quality() ~= "Low" then 4 + 10 * extreme else 0

	-- Bands orbit the player and fade in with medium speed
	local bandAlpha = 1 - 0.75 * med
	for i, beam in self.beams do
		local a = self.clock * (4 + 6 * high) + i * (math.pi * 2 / 3)
		local r = 2.2 + 0.6 * math.sin(self.clock * 3 + i)
		self.bandAtts[i * 2 - 1].Position = Vector3.new(math.cos(a) * r, -2.5, math.sin(a) * r)
		self.bandAtts[i * 2].Position = Vector3.new(math.cos(a + 1.6) * r, 2.5, math.sin(a + 1.6) * r)
		beam.Transparency = NumberSequence.new(bandAlpha)
		beam.TextureSpeed = 2 + 6 * med
	end

	local spiral = self.spiral
	if spiral then
		spiral.Transparency = 1 - 0.7 * high
		spiral.CFrame = CFrame.new(self.root.CFrame.Position) * CFrame.Angles(0, self.clock * (6 + 10 * high), 0)
	end

	local overlay = self.overlay
	if overlay then
		overlay.ImageTransparency = 1 - 0.55 * math.max(high * 0.5, extreme)
		overlay.Rotation = math.sin(self.clock * 40) * 1.5
		overlay.Size = UDim2.fromScale(1.05 + 0.03 * math.sin(self.clock * 25), 1.05 + 0.03 * math.cos(self.clock * 23))
	end
end

function WindVFX.Destroy(self: Wind)
	if self.conn then
		self.conn:Disconnect()
		self.conn = nil
	end
	-- Let live particles finish instead of popping
	for _, e in { self.streaks, self.rings, self.energy, self.lightning } do
		e.Rate = 0
	end
	VFX.Cleanup(self.attach, 1)
	for _, a in self.bandAtts do
		a:Destroy()
	end
	for _, b in self.beams do
		b:Destroy()
	end
	if self.spiral then
		self.spiral:Destroy()
	end
	if self.gui then
		self.gui:Destroy()
	end
end

return WindVFX
