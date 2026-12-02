--!strict
-- HatchAnimator
-- Plays every hatch in the 3D world, on every nearby client:
--   throw (egg in hand -> arc -> bounce) -> shake & crack (3 stages of rising
--   intensity, white flash per shake) -> rise & spin -> burst -> pet reveal
--   (big, then shrinks to follower size) with name + "1 in N" billboard ->
--   handoff to the pet-follow system.
--
-- Nothing here touches the player's controls or camera (except an optional
-- small shake for rare pets). The hatch is anchored where the egg landed, so
-- the player can walk away and watch.
--
-- Every visual is a function of time since the server's start stamp, using a
-- seeded Random, so all clients (and late arrivals) see the same thing.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local EggsFolder = ReplicatedStorage:WaitForChild("Eggs")
local Config = require(EggsFolder:WaitForChild("EggConfig"))
local EggUtil = require(EggsFolder:WaitForChild("EggUtil"))
local EggModels = require(EggsFolder:WaitForChild("EggModels"))
local EggClientAPI = require(EggsFolder:WaitForChild("EggClientAPI"))
local ThrowAnimator = require(script.Parent:WaitForChild("ThrowAnimator"))
local CameraShake = require(script.Parent:WaitForChild("CameraShake"))

local T = Config.Timing
local localPlayer = Players.LocalPlayer

-- Optional VFX pack (ReplicatedStorage.VFX): nicer shards, sparkles and light rays when present.
local VFX: any = nil
do
	local folder = ReplicatedStorage:FindFirstChild("VFX")
	local mod = folder and folder:FindFirstChild("VFX")
	if mod and mod:IsA("ModuleScript") then
		local ok, result = pcall(require, mod)
		VFX = if ok then result else nil
	end
end
local function packTexture(name: string): string?
	return if VFX then VFX.Texture(name) else nil
end

local HatchAnimator = {}

-- Called with (text, color) for "X hatched a SECRET pet!" banners (set by EggClient).
HatchAnimator.Announce = nil :: ((string, Color3) -> ())?

local MAX_OTHER_HATCHES = 6 -- cap how many other players' hatches we draw at once
local SPARKLE_TEX = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE_TEX = "rbxasset://textures/particles/smoke_main.dds"
local EGG_HALF_HEIGHT = 1.5
local HAND_SCALE = 0.42
local PET_HOVER = 3.2

export type HatchInfo = {
	id: number,
	owner: number,
	egg: string,
	pet: string,
	uid: string,
	chance: number,
	land: Vector3,
	start: number,
	seed: number,
}

type Shard = { part: BasePart, velocity: Vector3, spin: CFrame }

type Hatch = {
	info: HatchInfo,
	rarity: Config.Rarity,
	timeline: EggUtil.Timeline,
	isOwner: boolean,
	rng: Random,
	folder: Folder,
	anchor: Part, -- invisible part at the landing spot (sounds, particles, lights)
	egg: Model?,
	shell: BasePart?,
	cracks: { BasePart },
	cracksShown: number,
	eggHighlight: Highlight?,
	ambient: ParticleEmitter,
	fragments: ParticleEmitter,
	light: PointLight,
	releaseCF: CFrame?,
	shakeTimes: { number },
	shakesDone: number,
	buildupSound: Sound?,
	eventsDone: { [string]: boolean },
	eggCF: CFrame, -- last egg CFrame (pet appears there)
	shards: { Shard },
	pet: Model?,
	petScale: number,
	petYaw: number,
	rays: { BasePart },
	billboard: BillboardGui?,
	gradient: UIGradient?,
	lastT: number,
}

local hatches: { [number]: Hatch } = {}
local connection: RBXScriptConnection? = nil

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

local function easeOutBack(x: number): number
	local c1, c3 = 1.70158, 2.70158
	return 1 + c3 * (x - 1) ^ 3 + c1 * (x - 1) ^ 2
end

local function smooth(x: number): number
	x = clamp01(x)
	return x * x * (3 - 2 * x)
end

local function rarityColors(rarity: Config.Rarity): ColorSequence
	if rarity.Gradient then
		local keys = {}
		local n = #rarity.Gradient
		for i, c in rarity.Gradient do
			table.insert(keys, ColorSequenceKeypoint.new((i - 1) / (n - 1), c))
		end
		return ColorSequence.new(keys)
	end
	return ColorSequence.new(rarity.Color, Color3.new(1, 1, 1))
end

local function playSound(id: string, parent: Instance, volume: number, speed: number?): Sound?
	if id == "" then
		return nil
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed or 1
	s.RollOffMaxDistance = 120
	s.RollOffMinDistance = 10
	s.Parent = parent
	s:Play()
	Debris:AddItem(s, 6)
	return s
end

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = SPARKLE_TEX
	e.LightEmission = 1
	e.Rate = 0
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end

local function characterOf(userId: number): Model?
	local player = Players:GetPlayerByUserId(userId)
	return player and player.Character
end

local function cameraPosition(): Vector3
	local cam = workspace.CurrentCamera
	return if cam then cam.CFrame.Position else Vector3.zero
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------
local function buildHatch(info: HatchInfo, isOwner: boolean): Hatch
	local rarity = EggUtil.RarityOf(info.pet)
	local timeline = EggUtil.Timeline(rarity.Name)
	local rng = Random.new(info.seed)
	local eggDef = Config.Eggs[info.egg]

	local folder = Instance.new("Folder")
	folder.Name = "Hatch_" .. info.id
	folder.Parent = workspace

	local anchor = Instance.new("Part")
	anchor.Name = "Anchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(1, 1, 1)
	anchor.CFrame = CFrame.new(info.land + Vector3.new(0, EGG_HALF_HEIGHT, 0))
	anchor.Parent = folder

	local build = EggModels.BuildEgg(info.egg, rng, 24)
	build.model:ScaleTo(HAND_SCALE)
	build.model.Parent = folder

	local highlight = Instance.new("Highlight")
	highlight.Adornee = build.model
	highlight.FillColor = Color3.new(1, 1, 1)
	highlight.FillTransparency = 1
	highlight.OutlineTransparency = 1
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = folder

	local ambient = emitter(anchor, {
		Color = ColorSequence.new(eggDef.SpotColor, Color3.new(1, 1, 1)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.5, 0.9),
		Speed = NumberRange.new(1.5, 3),
		SpreadAngle = Vector2.new(180, 180),
		Transparency = NumberSequence.new(0.2, 1),
	})

	local shardTex = packTexture("shell_shards_variants")
	local fragments = emitter(anchor, {
		Texture = shardTex or "",
		Color = ColorSequence.new(eggDef.Color, eggDef.SpotColor),
		LightEmission = 0,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0.1) }),
		Lifetime = NumberRange.new(0.6, 1.1),
		Speed = NumberRange.new(8, 18),
		SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, -35, 0),
		RotSpeed = NumberRange.new(-360, 360),
		Rotation = NumberRange.new(0, 360),
		Drag = 1,
	})
	if shardTex then
		fragments.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 0.3) })
		VFX.ApplyFlipbook(fragments, "shell_shards_variants", true, "Random", 0)
	end

	local light = Instance.new("PointLight")
	light.Color = rarity.Color
	light.Brightness = 0
	light.Range = 14
	light.Shadows = false
	light.Parent = anchor

	-- Shake schedule: intervals shrink as the suspense builds.
	local shakeTimes = {}
	local n = rarity.Shakes
	for k = 1, n do
		table.insert(shakeTimes, timeline.land + rarity.SuspenseTime * 0.92 * (k / n) ^ 0.6)
	end

	return {
		info = info,
		rarity = rarity,
		timeline = timeline,
		isOwner = isOwner,
		rng = rng,
		folder = folder,
		anchor = anchor,
		egg = build.model,
		shell = build.shell,
		cracks = build.cracks,
		cracksShown = 0,
		eggHighlight = highlight,
		ambient = ambient,
		fragments = fragments,
		light = light,
		releaseCF = nil,
		shakeTimes = shakeTimes,
		shakesDone = 0,
		buildupSound = nil,
		eventsDone = {},
		eggCF = anchor.CFrame,
		shards = {},
		pet = nil,
		petScale = 1,
		petYaw = 0,
		rays = {},
		billboard = nil,
		gradient = nil,
		lastT = -1,
	}
end

---------------------------------------------------------------------------
-- One-shot events
---------------------------------------------------------------------------
local function once(h: Hatch, name: string): boolean
	if h.eventsDone[name] then
		return false
	end
	h.eventsDone[name] = true
	return true
end

local function flash(h: Hatch, strength: number)
	local hl = h.eggHighlight
	if not hl then
		return
	end
	hl.FillTransparency = 1 - 0.85 * strength
	TweenService:Create(hl, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		FillTransparency = 1,
	}):Play()
end

local function revealCracks(h: Hatch, fraction: number)
	local target = math.floor(#h.cracks * fraction + 0.5)
	while h.cracksShown < target do
		h.cracksShown += 1
		h.cracks[h.cracksShown].Transparency = 0
	end
end

local function glowCracks(h: Hatch)
	for i = 1, h.cracksShown do
		local c = h.cracks[i]
		c.Material = Enum.Material.Neon
		c.Color = h.rarity.Color
	end
end

local function onShake(h: Hatch, k: number)
	local n = #h.shakeTimes
	local p = k / n
	flash(h, 0.55 + 0.45 * p)
	revealCracks(h, p ^ 0.85)
	h.fragments:Emit(math.floor(2 + 6 * p))
	h.ambient.Rate = 4 + 26 * p
	playSound(Config.Sounds.Shake, h.anchor, 0.35 + 0.4 * p, 0.85 + 0.6 * p)
	if k % 3 == 0 then
		playSound(Config.Sounds.Crack, h.anchor, 0.5, 1 + 0.3 * p)
	end
end

local function spawnShockwave(h: Hatch, color: Color3, size: number, duration: number)
	local ring = Instance.new("Part")
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.2
	ring.Size = Vector3.new(0.15, 1, 1)
	ring.CFrame = CFrame.new(h.info.land + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	ring.Parent = h.folder
	TweenService:Create(ring, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.15, size, size),
		Transparency = 1,
	}):Play()
	Debris:AddItem(ring, duration + 0.1)
end

local function burst(h: Hatch)
	local rarity = h.rarity
	local center = h.eggCF.Position
	local eggDef = Config.Eggs[h.info.egg]

	-- Bright flash sphere.
	local ball = Instance.new("Part")
	ball.Shape = Enum.PartType.Ball
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanQuery = false
	ball.CanTouch = false
	ball.Material = Enum.Material.Neon
	ball.Color = Color3.new(1, 1, 1)
	ball.Size = Vector3.one * 2
	ball.CFrame = CFrame.new(center)
	ball.Parent = h.folder
	local ballSize = 9 + rarity.Order * 1.5
	TweenService:Create(ball, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * ballSize,
		Transparency = 1,
	}):Play()
	Debris:AddItem(ball, 0.5)

	h.light.Brightness = rarity.LightBrightness * 2.5
	h.light.Range = 18 + rarity.Order * 3
	TweenService:Create(h.light, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Brightness = rarity.LightBrightness * 0.5,
	}):Play()

	h.anchor.CFrame = CFrame.new(center)
	h.fragments.Speed = NumberRange.new(12, 26)
	h.fragments:Emit(rarity.Fragments)
	h.ambient.Rate = 0

	-- A handful of bigger shell shards that tumble away under gravity.
	for i = 1, 8 do
		local shard = Instance.new("Part")
		shard.Anchored = true
		shard.CanCollide = false
		shard.CanQuery = false
		shard.CanTouch = false
		shard.Color = if i % 3 == 0 then eggDef.SpotColor else eggDef.Color
		shard.Material = Enum.Material.SmoothPlastic
		shard.Size = Vector3.new(h.rng:NextNumber(0.5, 0.9), h.rng:NextNumber(0.5, 0.9), 0.15)
		shard.CFrame = CFrame.new(center)
		shard.Parent = h.folder
		local a = (i / 8) * math.pi * 2 + h.rng:NextNumber(-0.3, 0.3)
		table.insert(h.shards, {
			part = shard,
			velocity = Vector3.new(math.cos(a) * 14, h.rng:NextNumber(10, 18), math.sin(a) * 14),
			spin = CFrame.Angles(h.rng:NextNumber(-8, 8), h.rng:NextNumber(-8, 8), h.rng:NextNumber(-8, 8)),
		})
		Debris:AddItem(shard, 1.4)
	end

	if rarity.Shockwave then
		spawnShockwave(h, rarity.Color, 14 + rarity.Order * 3, 0.7)
		if rarity.Order >= 6 then
			task.delay(0.15, function()
				if h.folder.Parent then
					spawnShockwave(h, Color3.new(1, 1, 1), 22 + rarity.Order * 3, 0.9)
				end
			end)
		end
	end

	if h.egg then
		h.egg:Destroy()
		h.egg = nil
	end
	if h.eggHighlight then
		h.eggHighlight:Destroy()
		h.eggHighlight = nil
	end
	if h.buildupSound then
		h.buildupSound:Stop()
	end

	playSound(Config.Sounds.Hatch, h.anchor, 0.8, 1)
	if rarity.Order >= 5 then
		playSound(Config.Sounds.RareHatch, h.anchor, 0.7, 1)
	end

	-- Camera shake: owner only, plus a lighter one for nearby players on Secret.
	if h.isOwner and rarity.CameraShake > 0 then
		CameraShake.Add(rarity.CameraShake)
	elseif rarity.Gradient and (cameraPosition() - center).Magnitude < rarity.AnnounceRadius then
		CameraShake.Add(rarity.CameraShake * 0.4)
	end

	-- Announcement for nearby players on very rare hatches.
	if not h.isOwner and rarity.AnnounceRadius > 0 and HatchAnimator.Announce then
		local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
		local pos = if root and root:IsA("BasePart") then root.CFrame.Position else cameraPosition()
		if (pos - center).Magnitude <= rarity.AnnounceRadius then
			local owner = Players:GetPlayerByUserId(h.info.owner)
			local pet = Config.Pets[h.info.pet]
			HatchAnimator.Announce(
				("%s hatched a %s %s! (%s)"):format(
					owner and owner.DisplayName or "Someone",
					rarity.Name:upper(),
					pet.Name,
					EggUtil.ChanceText(h.info.chance)
				),
				rarity.Color
			)
		end
	end
end

local function makeLabel(parent: Instance, text: string, color: Color3, pos: UDim2, size: UDim2, strokeColor: Color3, strokeThickness: number): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = pos
	l.Size = size
	l.Font = Enum.Font.FredokaOne
	l.Text = text
	l.TextColor3 = color
	l.TextScaled = true
	local stroke = Instance.new("UIStroke")
	stroke.Color = strokeColor
	stroke.Thickness = strokeThickness
	stroke.Parent = l
	local scale = Instance.new("UIScale")
	scale.Scale = 0
	scale.Parent = l
	l.Parent = parent
	return l
end

local function popIn(label: TextLabel, delay: number)
	local scale = label:FindFirstChildOfClass("UIScale")
	if scale then
		TweenService:Create(scale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out, 0, false, delay), {
			Scale = 1,
		}):Play()
	end
end

local function revealPet(h: Hatch)
	local rarity = h.rarity
	local petDef = Config.Pets[h.info.pet]
	local pet = EggModels.BuildPet(h.info.pet)
	pet:PivotTo(h.eggCF)
	pet:ScaleTo(0.3)
	pet.Parent = h.folder
	h.pet = pet

	-- Brief glow around the pet.
	local glow = Instance.new("Highlight")
	glow.Adornee = pet
	glow.FillColor = rarity.Color
	glow.FillTransparency = 0.35
	glow.OutlineColor = rarity.Color
	glow.OutlineTransparency = 0
	glow.DepthMode = Enum.HighlightDepthMode.Occluded
	glow.Parent = h.folder
	TweenService:Create(glow, TweenInfo.new(1.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.3), {
		FillTransparency = 1,
		OutlineTransparency = 0.6,
	}):Play()

	-- Rarity sparkles that keep going during the reveal.
	emitter(h.anchor, {
		Texture = packTexture("sparkle_star") or SPARKLE_TEX,
		Color = rarityColors(rarity),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.7, 1.3),
		Speed = NumberRange.new(2, 5),
		SpreadAngle = Vector2.new(180, 180),
		Rate = rarity.Sparkles,
	})
	-- Small burst of particles in the rarity colour.
	local pop = emitter(h.anchor, {
		Color = rarityColors(rarity),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.5, 0.9),
		Speed = NumberRange.new(10, 20),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 3,
	})
	pop:Emit(12 + rarity.Order * 6)
	if rarity.Order >= 5 then
		local smoke = emitter(h.anchor, {
			Texture = SMOKE_TEX,
			Color = ColorSequence.new(rarity.Color),
			LightEmission = 0.6,
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 6) }),
			Transparency = NumberSequence.new(0.5, 1),
			Lifetime = NumberRange.new(0.8, 1.2),
			Speed = NumberRange.new(4, 8),
			SpreadAngle = Vector2.new(180, 180),
		})
		smoke:Emit(10)
	end

	-- Light rays behind the pet (Epic and up), rotated every frame in update.
	for i = 1, rarity.Rays do
		local ray = Instance.new("Part")
		ray.Anchored = true
		ray.CanCollide = false
		ray.CanQuery = false
		ray.CanTouch = false
		ray.CastShadow = false
		ray.Material = Enum.Material.Neon
		ray.Color = if rarity.Gradient then rarity.Gradient[(i - 1) % #rarity.Gradient + 1] else rarity.Color
		ray.Transparency = 0.45
		ray.Size = Vector3.new(0.35, 7 + rarity.Order, 0.05)
		ray.Parent = h.folder
		table.insert(h.rays, ray)
	end

	-- Rotating light-ray burst behind the pet (pack texture), Rare and up.
	local raysTex = packTexture("reveal_rays")
	if raysTex and rarity.Order >= 3 then
		local raysGui = Instance.new("BillboardGui")
		raysGui.Name = "RevealRays"
		raysGui.Adornee = h.anchor
		raysGui.Size = UDim2.fromScale(7 + rarity.Order, 7 + rarity.Order)
		raysGui.LightInfluence = 0
		raysGui.MaxDistance = 160
		raysGui.Parent = h.folder
		local img = Instance.new("ImageLabel")
		img.Name = "Rays"
		img.BackgroundTransparency = 1
		img.Size = UDim2.fromScale(1, 1)
		img.Image = raysTex
		img.ImageColor3 = rarity.Color
		img.ImageTransparency = 0.25
		img.Parent = raysGui
	end

	-- Floating name + drop chance.
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "PetReveal"
	billboard.Adornee = h.anchor
	billboard.Size = UDim2.new(11, 0, if rarity.Gradient then 5.2 else 3.8, 0)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 3.6, 0)
	billboard.LightInfluence = 0
	billboard.MaxDistance = 160
	billboard.AlwaysOnTop = true
	billboard.Parent = h.folder
	h.billboard = billboard

	local dark = Color3.fromRGB(20, 25, 45)
	local hasBanner = rarity.Gradient ~= nil
	local nameY = if hasBanner then 0.45 else 0.32
	local chanceY = if hasBanner then 0.8 else 0.78

	if hasBanner then
		local owner = Players:GetPlayerByUserId(h.info.owner)
		local banner = makeLabel(billboard, ("✦ %s'S SECRET HATCH ✦"):format((owner and owner.DisplayName or "SOMEONE"):upper()), Color3.new(1, 1, 1), UDim2.fromScale(0.5, 0.11), UDim2.fromScale(1, 0.2), dark, 2)
		popIn(banner, 0)
	end

	-- Soft glow: a blurred-looking copy behind the name in the rarity colour.
	local glowLabel = makeLabel(billboard, petDef.Name, rarity.Color, UDim2.fromScale(0.5, nameY), UDim2.fromScale(1.04, 0.5), rarity.Color, 6)
	glowLabel.TextTransparency = 0.55
	local glowStroke = glowLabel:FindFirstChildOfClass("UIStroke") :: UIStroke
	glowStroke.Transparency = 0.7

	local nameLabel = makeLabel(billboard, petDef.Name, rarity.Color, UDim2.fromScale(0.5, nameY), UDim2.fromScale(1, 0.48), dark, 3)
	if rarity.Gradient then
		nameLabel.TextColor3 = Color3.new(1, 1, 1)
		local gradient = Instance.new("UIGradient")
		gradient.Color = rarityColors(rarity)
		gradient.Parent = nameLabel
		h.gradient = gradient
	end
	local chanceLabel = makeLabel(billboard, EggUtil.ChanceText(h.info.chance), Color3.new(1, 1, 1), UDim2.fromScale(0.5, chanceY), UDim2.fromScale(0.7, 0.28), dark, 2.5)

	popIn(glowLabel, 0.05)
	popIn(nameLabel, 0.05)
	popIn(chanceLabel, 0.2)
end

local function fadeOutReveal(h: Hatch)
	local billboard = h.billboard
	if billboard then
		for _, d in billboard:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, TweenInfo.new(0.35), { TextTransparency = 1 }):Play()
			elseif d:IsA("UIStroke") then
				TweenService:Create(d, TweenInfo.new(0.35), { Transparency = 1 }):Play()
			end
		end
	end
	for _, ray in h.rays do
		TweenService:Create(ray, TweenInfo.new(0.35), { Transparency = 1 }):Play()
	end
	local raysGui = h.folder:FindFirstChild("RevealRays")
	local raysImg = raysGui and raysGui:FindFirstChild("Rays")
	if raysImg and raysImg:IsA("ImageLabel") then
		TweenService:Create(raysImg, TweenInfo.new(0.35), { ImageTransparency = 1 }):Play()
	end
	TweenService:Create(h.light, TweenInfo.new(0.5), { Brightness = 0 }):Play()
	for _, d in h.anchor:GetChildren() do
		if d:IsA("ParticleEmitter") then
			d.Rate = 0
		end
	end
end

local function isEquipped(ownerUserId: number, uid: string): boolean
	local owner = Players:GetPlayerByUserId(ownerUserId)
	local list = owner and owner:GetAttribute("EquippedPets")
	if type(list) ~= "string" then
		return false
	end
	for entry in list:gmatch("[^;]+") do
		if entry:match("^([^=]+)") == uid then
			return true
		end
	end
	return false
end

local function finish(h: Hatch, handoff: CFrame?)
	hatches[h.info.id] = nil
	local pet = h.pet
	h.pet = nil
	if pet and handoff and not isEquipped(h.info.owner, h.info.uid) then
		-- Not equipped (slots full): the pet hops into its owner instead of
		-- popping out of existence, so it's clear it went to the inventory.
		local character = characterOf(h.info.owner)
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local value = Instance.new("NumberValue")
		value.Value = 0
		local fromCF = handoff
		local conn = value.Changed:Connect(function(a: number)
			local goal = if root and root:IsA("BasePart") then root.CFrame.Position else fromCF.Position
			local pos = fromCF.Position:Lerp(goal, a) + Vector3.new(0, 3 * math.sin(math.pi * a), 0)
			pet:PivotTo(CFrame.new(pos) * fromCF.Rotation)
			pet:ScaleTo(math.max(0.05, 1 - 0.9 * a))
		end)
		local tween = TweenService:Create(value, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Value = 1 })
		tween.Completed:Once(function()
			conn:Disconnect()
			pet:Destroy()
		end)
		tween:Play()
		handoff = nil
	elseif pet then
		pet:Destroy()
	end
	EggClientAPI._release(h.info.owner, h.info.uid, h.info.pet, handoff)
	task.delay(1.5, function()
		h.folder:Destroy()
	end)
end

---------------------------------------------------------------------------
-- Per-frame update (pure function of t for positions; events fire once)
---------------------------------------------------------------------------
local function update(h: Hatch, t: number, dt: number)
	local tl = h.timeline
	local land = h.info.land
	local restCF = CFrame.new(land + Vector3.new(0, EGG_HALF_HEIGHT, 0))

	-- 1) In hand / throw ---------------------------------------------------
	if t < tl.release then
		local character = characterOf(h.info.owner)
		local grip = character and ThrowAnimator.GripCFrame(character)
		local cf = grip or (restCF + Vector3.new(0, 4, 0))
		h.releaseCF = cf
		if h.egg then
			h.egg:PivotTo(cf)
		end
		h.eggCF = cf
		return
	end

	if once(h, "release") then
		playSound(Config.Sounds.Throw, h.anchor, 0.5, 1.1)
	end

	-- 2) Flight arc + bounce ------------------------------------------------
	local flightEnd = tl.release + T.Flight
	if t < tl.land and h.egg then
		local from = (h.releaseCF or (restCF + Vector3.new(0, 4, 0))).Position
		local cf: CFrame
		if t < flightEnd then
			local s = clamp01((t - tl.release) / T.Flight)
			local pos = from:Lerp(restCF.Position, s) + Vector3.new(0, 2.5 * 4 * s * (1 - s), 0)
			-- Two full tumbles so it lands upright.
			cf = CFrame.new(pos) * CFrame.Angles(-s * math.pi * 4, 0, s * 0.6)
			h.egg:ScaleTo(HAND_SCALE + (1 - HAND_SCALE) * smooth(s))
		else
			if once(h, "land") then
				h.egg:ScaleTo(1)
				playSound(Config.Sounds.Land, h.anchor, 0.6, 1.2)
				h.fragments:Emit(4)
				h.ambient.Rate = 4
			end
			local s = clamp01((t - flightEnd) / T.Bounce)
			local hop = if s < 0.62 then 0.9 * math.sin(math.pi * s / 0.62) else 0.25 * math.sin(math.pi * (s - 0.62) / 0.38)
			local squash = if s < 0.62 then 0.12 * math.sin(math.pi * s / 0.62) else 0
			cf = restCF * CFrame.new(0, hop, 0) * CFrame.Angles(squash, 0, -squash)
		end
		h.egg:PivotTo(cf)
		h.eggCF = cf
		return
	end
	if once(h, "landSafety") and h.egg then
		h.egg:ScaleTo(1) -- in case a slow frame skipped the bounce
	end

	-- 3) Shaking & cracking -------------------------------------------------
	if t < tl.suspenseEnd and h.egg then
		while h.shakesDone < #h.shakeTimes and t >= h.shakeTimes[h.shakesDone + 1] do
			h.shakesDone += 1
			onShake(h, h.shakesDone)
		end
		local progress = clamp01((t - tl.land) / h.rarity.SuspenseTime)
		local k = h.shakesDone
		local wobble = 0
		local axis = 1
		if k > 0 then
			local since = t - h.shakeTimes[k]
			local amp = math.rad(6 + 18 * (k / #h.shakeTimes))
			wobble = amp * math.sin(since * 38) * math.exp(-since * 7)
			axis = if k % 2 == 0 then 1 else -1
		end
		-- Stage 3 (final 30%): lift off, spin faster, constant jitter, glowing cracks.
		local stage3 = clamp01((progress - 0.7) / 0.3)
		if stage3 > 0 and once(h, "stage3") then
			glowCracks(h)
			h.buildupSound = playSound(Config.Sounds.Buildup, h.anchor, 0.5, 0.9)
			h.light.Brightness = 0.5
		end
		if stage3 > 0 then
			glowCracks(h)
			h.light.Brightness = h.rarity.LightBrightness * 0.4 * stage3
		end
		local lift = 1.4 * smooth(stage3)
		local spin = (stage3 ^ 2) * math.pi * 2 * 1.5 * (t - tl.land)
		local jitter = stage3 * 0.12
		local jx = math.noise(t * 25, h.info.seed % 97) * jitter
		local jz = math.noise(t * 25, (h.info.seed % 89) + 13) * jitter
		local cf = restCF
			* CFrame.new(jx, lift, jz)
			* CFrame.Angles(0, spin, 0)
			* CFrame.Angles(wobble * (axis > 0 and 1 or 0.4), 0, wobble * (axis < 0 and 1 or 0.4))
		h.egg:PivotTo(cf)
		h.eggCF = cf
		return
	end

	-- 4) Rise & spin ----------------------------------------------------------
	if t < tl.riseEnd and h.egg then
		if once(h, "riseStart") then
			revealCracks(h, 1)
			glowCracks(h)
			flash(h, 1)
		end
		local s = clamp01((t - tl.suspenseEnd) / T.Rise)
		local height = 1.4 + 3.6 * s * s
		-- Continue from where the stage-3 spin ended, then accelerate.
		local baseSpin = math.pi * 3 * h.rarity.SuspenseTime
		local spin = baseSpin + math.pi * 2 * (3 * s + 5 * s * s)
		local pulse = 1 + 0.08 * math.sin(t * 40) * s
		h.egg:ScaleTo(pulse)
		h.light.Brightness = h.rarity.LightBrightness * (0.4 + 0.6 * s)
		h.ambient.Rate = 30 + 40 * s
		local cf = restCF * CFrame.new(0, height, 0) * CFrame.Angles(0, spin, 0)
		h.egg:PivotTo(cf)
		h.eggCF = cf
		return
	end

	-- 5) Burst ----------------------------------------------------------------
	if once(h, "burst") then
		h.eggCF = restCF * CFrame.new(0, 5, 0)
		burst(h)
	end
	for _, shard in h.shards do
		if shard.part.Parent then
			shard.velocity += Vector3.new(0, -workspace.Gravity * 0.25 * dt, 0)
			shard.part.CFrame = (shard.part.CFrame + shard.velocity * dt) * shard.spin:Lerp(CFrame.identity, 1 - dt)
			shard.part.Transparency = math.min(1, shard.part.Transparency + dt * 0.8)
		end
	end
	if t < tl.burstEnd then
		return
	end

	-- 6) Pet reveal -------------------------------------------------------------
	if once(h, "reveal") then
		revealPet(h)
	end
	local pet = h.pet
	if not pet then
		return
	end
	local rt = t - tl.burstEnd
	local scale: number
	if rt < T.PetGrow then
		scale = 0.3 + (T.RevealScale - 0.3) * easeOutBack(clamp01(rt / T.PetGrow))
	elseif rt < T.PetGrow + T.PetShrinkDelay then
		scale = T.RevealScale
	else
		scale = T.RevealScale + (1 - T.RevealScale) * smooth((rt - T.PetGrow - T.PetShrinkDelay) / T.PetShrink)
	end
	if math.abs(scale - h.petScale) > 1e-3 then
		pet:ScaleTo(math.max(0.05, scale))
		h.petScale = scale
	end

	-- Hover from where the egg burst down to a comfortable height, bob, and
	-- turn to face whoever is watching.
	local hover = 5 + (PET_HOVER - 5) * smooth(rt / 0.8)
	local bob = math.sin(rt * 3) * 0.25
	local center = land + Vector3.new(0, hover + bob, 0)
	local toCam = cameraPosition() - center
	local targetYaw = math.atan2(-toCam.X, -toCam.Z)
	local diff = (targetYaw - h.petYaw + math.pi) % (2 * math.pi) - math.pi
	h.petYaw += diff * (1 - math.exp(-dt * 6))
	local spinIn = (1 - smooth(rt / 0.6)) * math.pi * 4 -- finishes the egg's spin
	local petCF = CFrame.new(center) * CFrame.Angles(0, h.petYaw + spinIn, 0)
	pet:PivotTo(petCF)
	h.anchor.CFrame = CFrame.new(center)

	-- Light rays fan out behind the pet, facing the camera.
	if #h.rays > 0 then
		local facing = CFrame.lookAt(center, cameraPosition())
		for i, ray in h.rays do
			local a = (i / #h.rays) * math.pi * 2 + rt * 0.8
			local len = ray.Size.Y
			ray.CFrame = facing * CFrame.Angles(0, 0, a) * CFrame.new(0, len / 2 + 0.8, 2)
		end
	end
	local raysGui = h.folder:FindFirstChild("RevealRays")
	if raysGui then
		local img = raysGui:FindFirstChild("Rays") :: ImageLabel?
		if img then
			img.Rotation = rt * 25
		end
	end
	if h.gradient then
		h.gradient.Offset = Vector2.new(math.sin(rt * 2) * 0.5, 0)
		h.gradient.Rotation = (rt * 60) % 360
	end

	local revealEnd = tl.revealEnd
	if t >= revealEnd - 0.4 and once(h, "fade") then
		fadeOutReveal(h)
	end
	if t >= revealEnd then
		finish(h, petCF)
	end
end

local function step(dt: number)
	local now = serverNow()
	for _, h in hatches do
		local t = now - h.info.start
		local ok, err = pcall(update, h, t, dt)
		if not ok then
			warn("[Eggs] Hatch animation error:", err)
			finish(h, nil)
		end
		h.lastT = t
	end
	if next(hatches) == nil and connection then
		connection:Disconnect()
		connection = nil
	end
end

---------------------------------------------------------------------------
-- Entry point (called by EggClient for every HatchStart from the server)
---------------------------------------------------------------------------
function HatchAnimator.Play(info: HatchInfo)
	local isOwner = info.owner == localPlayer.UserId
	EggClientAPI._markPending(info.owner, info.uid, info)

	local rarity = EggUtil.RarityOf(info.pet)
	local timeline = EggUtil.Timeline(rarity.Name)
	local elapsed = serverNow() - info.start

	-- Decide whether to draw it here: too far, too late, or too many others.
	local others = 0
	for _, h in hatches do
		if not h.isOwner then
			others += 1
		end
	end
	local far = (cameraPosition() - info.land).Magnitude > Config.AnimationRenderDistance
	local skip = elapsed >= timeline.revealEnd or (not isOwner and (far or others >= MAX_OTHER_HATCHES))
	if skip then
		local remaining = math.max(0, timeline.revealEnd - elapsed)
		task.delay(remaining, function()
			EggClientAPI._release(info.owner, info.uid, info.pet, nil)
		end)
		return
	end

	local character = characterOf(info.owner)
	if character and elapsed < ThrowAnimator.Duration then
		ThrowAnimator.Play(character, info.start)
	end

	local h = buildHatch(info, isOwner)
	hatches[info.id] = h
	if not connection then
		connection = RunService.PreRender:Connect(step)
	end
end

return HatchAnimator
