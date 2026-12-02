--!strict
-- SplashVFX
-- The layered cannonball splash, scaling from a small plop to an absurd endgame explosion.
--
--   SplashVFX.Play(position, power, themeName?) -> duration
--     position : impact point on the water surface (Vector3)
--     power    : 0 = tiny, 0.25 = solid, 0.5 = big, 0.8 = massive, 1+ = absurd (keeps growing)
--     themeName: splash colour ("Blue", "Aqua", "Purple", "Pink", "Orange", "Green", "Gold",
--                "Rainbow", "Galaxy", "Neon", "Toxic", "Fire")
--
-- Layers (tier they start at):
--   1 impact flash, spray burst, droplets, ripple ring          (all)
--   2 3D water crown, foam ring                                 (power >= 0.15)
--   3 expanding shockwave (+ wave-crest mesh if imported)       (power >= 0.25)
--   4 water columns, mist                                       (power >= 0.45)
--   5 column ring, secondary shockwaves, splash cloud, sparkle  (power >= 0.75)
-- Call from the client that should see it (e.g. every client on a replicated impact event).

local VFX = require(script.Parent:WaitForChild("VFX"))
local TweenService = game:GetService("TweenService")

local SplashVFX = {}

local GRAVITY = Vector3.new(0, -workspace.Gravity * 0.35, 0)

local function tex(name: string): (string, boolean)
	return VFX.TextureOr(name)
end

local function flatRing(anchor: Part, name: string, color: ColorSequence, size: number, life: number, alpha: number)
	local id, real = tex(name)
	local e = VFX.Emitter(anchor, {
		Texture = id,
		Color = color,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		EmissionDirection = Enum.NormalId.Top,
		Speed = NumberRange.new(0.01),
		Lifetime = NumberRange.new(life),
		Size = VFX.NS(0, size * 0.1, 0.25, size * 0.65, 1, size),
		Transparency = VFX.NS(0, alpha, 0.6, alpha + (1 - alpha) * 0.4, 1, 1),
		LightEmission = 0.6,
		ZOffset = 0.2,
	})
	if not real then
		e.Size = VFX.NS(0, size * 0.05, 1, size * 0.5)
	end
	return e
end

function SplashVFX.Play(position: Vector3, power: number, themeName: string?): number
	power = math.max(0, power)
	local theme = VFX.Theme(themeName)
	local density = VFX.Density()
	local quality = VFX.Quality()
	local s = 3 + 26 * power ^ 0.8 -- splash scale (studs)
	local life = 2.5 + 2 * math.min(power, 1.5)
	local anchor = VFX.Anchor(CFrame.new(position), life + 2)
	local light = ColorSequence.new(theme.Light)

	-- 1. Impact flash ---------------------------------------------------------
	local flashTex = tex("impact_flash")
	local flash = VFX.Emitter(anchor, {
		Texture = flashTex,
		Color = light,
		Lifetime = NumberRange.new(0.12, 0.16),
		Size = VFX.NS(0, s * 0.6, 1, s * 1.1),
		Transparency = VFX.NS(0, 0, 1, 1),
		Rotation = NumberRange.new(0, 360),
		LightEmission = 1,
		ZOffset = 1,
		Speed = NumberRange.new(0),
	})
	flash:Emit(1)

	-- Spray burst flipbook (hero billboard of droplets fanning out)
	local sprayTex, sprayReal = tex("splash_spray_burst")
	local spray = VFX.Emitter(anchor, {
		Texture = sprayTex,
		Color = theme.Main,
		Lifetime = NumberRange.new(0.55),
		Size = NumberSequence.new(s * 1.1),
		Transparency = VFX.NS(0, 0, 0.8, 0, 1, 1),
		Speed = NumberRange.new(0),
		Rotation = NumberRange.new(-12, 12),
		LightEmission = 0.3,
	})
	VFX.ApplyFlipbook(spray, "splash_spray_burst", sprayReal, "OneShot", 16 / 0.55)
	spray:Emit(if power > 0.5 then 2 else 1)

	-- Droplets
	local dropTex, dropReal = tex("water_droplets_variants")
	local drops = VFX.Emitter(anchor, {
		Texture = dropTex,
		Color = theme.Main,
		Lifetime = NumberRange.new(0.6, 1.1 + power * 0.6),
		Size = VFX.NS(0, s * 0.07, 1, s * 0.035),
		Speed = NumberRange.new(s * 0.9, s * 2.0),
		SpreadAngle = Vector2.new(35, 35),
		EmissionDirection = Enum.NormalId.Top,
		Acceleration = GRAVITY * (1 + power),
		Drag = 0.4,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Rotation = NumberRange.new(0),
	})
	VFX.ApplyFlipbook(drops, "water_droplets_variants", dropReal, "Random", 0)
	drops:Emit(math.floor((18 + 160 * math.min(power, 1.5)) * density))

	-- Ripple ring on the surface
	local ripple = flatRing(anchor, "ripple_ring", theme.Main, s * 2.6, 1.2 + power, 0.2)
	ripple:Emit(1)

	-- 2. Crown + foam -----------------------------------------------------------
	if power >= 0.15 then
		local crownTex, crownReal = tex("splash_crown3d_flipbook")
		local crown = VFX.Emitter(anchor, {
			Texture = crownTex,
			Color = theme.Main,
			Lifetime = NumberRange.new(0.75 + power * 0.25),
			Size = NumberSequence.new(s * 1.35),
			Transparency = VFX.NS(0, 0, 0.85, 0, 1, 1),
			Speed = NumberRange.new(0),
			LightEmission = 0.25,
			ZOffset = 0.5,
		})
		VFX.ApplyFlipbook(crown, "splash_crown3d_flipbook", crownReal, "OneShot", 16 / (0.75 + power * 0.25))
		crown:Emit(1)

		if quality ~= "Low" then
			local foamTex = tex("foam_puff")
			local foam = VFX.Emitter(anchor, {
				Texture = foamTex,
				Color = light,
				Lifetime = NumberRange.new(1.0, 1.8),
				Size = VFX.NS(0, s * 0.25, 1, s * 0.45),
				Transparency = VFX.NS(0, 0.1, 0.7, 0.3, 1, 1),
				Speed = NumberRange.new(s * 0.4, s * 0.8),
				SpreadAngle = Vector2.new(90, 5),
				EmissionDirection = Enum.NormalId.Top,
				Acceleration = Vector3.new(0, -s * 0.6, 0),
				Drag = 3,
				Rotation = NumberRange.new(0, 360),
			})
			foam:Emit(math.floor((8 + 14 * math.min(power, 1)) * density))
		end
	end

	-- 3. Shockwave ------------------------------------------------------------------
	if power >= 0.25 then
		local shock = flatRing(anchor, "shockwave_ring", theme.Main, s * 4, 0.9 + power * 0.4, 0)
		shock:Emit(1)
		local wave = VFX.Mesh("water_wave_ring")
		if wave then
			wave.Anchored = true
			wave.CanCollide = false
			wave.CanQuery = false
			wave.Color = theme.Accent
			wave.Material = Enum.Material.Glass
			wave.Transparency = 0.25
			wave.Size = Vector3.new(s * 0.6, s * 0.12, s * 0.6)
			wave.CFrame = CFrame.new(position)
			wave.Parent = VFX.Folder()
			local t = TweenService:Create(wave, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = Vector3.new(s * 5, s * 0.03, s * 5),
				Transparency = 1,
			})
			t:Play()
			VFX.Cleanup(wave, 1.5)
		end
	end

	-- 4. Columns + mist ----------------------------------------------------------------
	if power >= 0.45 and quality ~= "Low" then
		local colTex, colReal = tex("water_column_flipbook")
		local col = VFX.Emitter(anchor, {
			Texture = colTex,
			Color = theme.Main,
			Lifetime = NumberRange.new(1.1),
			Size = NumberSequence.new(s * 1.6),
			Transparency = VFX.NS(0, 0, 0.85, 0, 1, 1),
			Speed = NumberRange.new(0),
			LightEmission = 0.25,
		})
		VFX.ApplyFlipbook(col, "water_column_flipbook", colReal, "OneShot", 16 / 1.1)
		col:Emit(1)

		local mistTex = tex("mist")
		local mist = VFX.Emitter(anchor, {
			Texture = mistTex,
			Color = light,
			Lifetime = NumberRange.new(1.5, 2.5),
			Size = VFX.NS(0, s * 0.6, 1, s * 1.4),
			Transparency = VFX.NS(0, 0.45, 1, 1),
			Speed = NumberRange.new(s * 0.3, s * 0.9),
			SpreadAngle = Vector2.new(60, 60),
			EmissionDirection = Enum.NormalId.Top,
			Drag = 2,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-20, 20),
		})
		mist:Emit(math.floor(10 * density))
	end

	-- 5. Massive: column ring, secondary shockwaves, splash cloud -------------------------
	if power >= 0.75 and quality == "High" then
		local count = math.clamp(math.floor(3 + power * 3), 3, 8)
		local colTex, colReal = tex("water_column_flipbook")
		for i = 1, count do
			local a = (i / count) * math.pi * 2
			local offset = Vector3.new(math.cos(a), 0, math.sin(a)) * s * 0.9
			local sub = VFX.Anchor(CFrame.new(position + offset), life)
			local c = VFX.Emitter(sub, {
				Texture = colTex,
				Color = theme.Main,
				Lifetime = NumberRange.new(1.0),
				Size = NumberSequence.new(s * 1.1),
				Transparency = VFX.NS(0, 0, 0.85, 0, 1, 1),
				Speed = NumberRange.new(0),
			})
			VFX.ApplyFlipbook(c, "water_column_flipbook", colReal, "OneShot", 16)
			task.delay(0.08 * i, function()
				if c.Parent then
					c:Emit(1)
				end
			end)
		end
		for k = 1, if power >= 1 then 3 else 2 do
			task.delay(0.18 * k, function()
				if anchor.Parent then
					local ring = flatRing(anchor, "shockwave_ring", ColorSequence.new(theme.Light), s * (4 + k * 1.5), 1.1, 0.15)
					ring:Emit(1)
				end
			end)
		end
		local sparkTex = tex("sparkle_star")
		local glitter = VFX.Emitter(anchor, {
			Texture = sparkTex,
			Color = ColorSequence.new(theme.Light),
			Lifetime = NumberRange.new(0.8, 1.6),
			Size = VFX.NS(0, s * 0.08, 0.5, s * 0.12, 1, 0),
			Speed = NumberRange.new(s * 0.8, s * 1.8),
			SpreadAngle = Vector2.new(70, 70),
			EmissionDirection = Enum.NormalId.Top,
			Acceleration = GRAVITY * 0.5,
			LightEmission = 1,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-180, 180),
		})
		glitter:Emit(math.floor(40 * power))
	end

	-- Theme specials ---------------------------------------------------------------------
	local special = theme.Special
	if special == "Rainbow" then
		local rt = tex("rainbow_ring")
		local e = VFX.Emitter(anchor, {
			Texture = rt,
			Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
			EmissionDirection = Enum.NormalId.Top,
			Speed = NumberRange.new(0.01),
			Lifetime = NumberRange.new(1.2),
			Size = VFX.NS(0, s * 0.3, 1, s * 3.5),
			Transparency = VFX.NS(0, 0, 0.6, 0.2, 1, 1),
			LightEmission = 0.8,
		})
		e:Emit(1)
	elseif special == "Galaxy" then
		local gt = tex("galaxy_dust")
		local dust = VFX.Emitter(anchor, {
			Texture = gt,
			Lifetime = NumberRange.new(1.5, 2.5),
			Size = VFX.NS(0, s * 0.4, 1, s * 1.0),
			Transparency = VFX.NS(0, 0.2, 1, 1),
			Speed = NumberRange.new(s * 0.3, s * 0.8),
			SpreadAngle = Vector2.new(80, 80),
			EmissionDirection = Enum.NormalId.Top,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-30, 30),
			LightEmission = 0.8,
		})
		dust:Emit(math.floor(8 * density))
	elseif special == "Fire" then
		local ft, freal = tex("fire_flipbook")
		local fire = VFX.Emitter(anchor, {
			Texture = ft,
			Lifetime = NumberRange.new(0.6, 1.0),
			Size = VFX.NS(0, s * 0.35, 1, s * 0.15),
			Speed = NumberRange.new(s * 0.5, s * 1.2),
			SpreadAngle = Vector2.new(50, 50),
			EmissionDirection = Enum.NormalId.Top,
			LightEmission = 1,
		})
		VFX.ApplyFlipbook(fire, "fire_flipbook", freal, "Loop", 24)
		fire:Emit(math.floor(14 * density))
	elseif special == "Toxic" then
		local bt = tex("bubble")
		local bubbles = VFX.Emitter(anchor, {
			Texture = bt,
			Color = theme.Main,
			Lifetime = NumberRange.new(1, 2),
			Size = VFX.NS(0, s * 0.05, 1, s * 0.12),
			Speed = NumberRange.new(s * 0.2, s * 0.6),
			SpreadAngle = Vector2.new(60, 60),
			EmissionDirection = Enum.NormalId.Top,
			Acceleration = Vector3.new(0, s * 0.3, 0),
		})
		bubbles:Emit(math.floor(20 * density))
	elseif special == "Gold" or special == "Neon" then
		local st = tex(if special == "Gold" then "coin_spin_flipbook" else "sparkle_star")
		local e = VFX.Emitter(anchor, {
			Texture = st,
			Color = ColorSequence.new(if special == "Gold" then Color3.new(1, 1, 1) else theme.Light),
			Lifetime = NumberRange.new(0.8, 1.4),
			Size = NumberSequence.new(s * 0.12),
			Speed = NumberRange.new(s * 0.8, s * 1.6),
			SpreadAngle = Vector2.new(60, 60),
			EmissionDirection = Enum.NormalId.Top,
			Acceleration = GRAVITY,
			LightEmission = if special == "Neon" then 1 else 0.2,
		})
		if special == "Gold" then
			local _, real = tex("coin_spin_flipbook")
			VFX.ApplyFlipbook(e, "coin_spin_flipbook", real, "Loop", 20)
		end
		e:Emit(math.floor(16 * density))
	end

	return life
end

-- Suggested power from your jump numbers (tweak to taste): fall speed in studs/s and an upgrade
-- multiplier. Returns 0..1+ for Play().
function SplashVFX.PowerFrom(fallSpeed: number, splashMultiplier: number?): number
	return math.max(0, (fallSpeed / 600) ^ 0.75 * (splashMultiplier or 1))
end

return SplashVFX
