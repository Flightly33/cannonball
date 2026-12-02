--!strict
-- EggConfig
-- Rarities, eggs, drop tables and pets. All balance values live here.
-- The "1 in N" text above hatched pets is calculated from these drop weights
-- (EggUtil.GetChance), so changing a weight changes what players see.

local Config = {}

---------------------------------------------------------------------------
-- RARITIES
-- SuspenseTime: how long the egg shakes/cracks before hatching (seconds).
--   (Common 1-2s, Rare/Epic 2-3s, Legendary/Mythic 3-4s, Secret 5-6s)
-- RevealTime: how long the name + chance stay above the pet.
---------------------------------------------------------------------------
export type Rarity = {
	Name: string,
	Order: number,
	Color: Color3,
	Gradient: { Color3 }?, -- animated gradient text (Secret)
	SuspenseTime: number,
	RevealTime: number,
	Shakes: number, -- number of shake "hits" during suspense
	Fragments: number, -- shell fragment particles at the burst
	Sparkles: number, -- sparkle particles per second around the pet
	LightBrightness: number,
	Rays: number, -- rotating light rays behind the pet (0 = none)
	Shockwave: boolean,
	CameraShake: number, -- 0 = none; applied to the owner only
	AnnounceRadius: number, -- nearby players get a banner (0 = off)
}

Config.Rarities = {
	Common = {
		Name = "Common", Order = 1, Color = Color3.fromRGB(215, 220, 230),
		SuspenseTime = 1.3, RevealTime = 2.6, Shakes = 4, Fragments = 14, Sparkles = 6,
		LightBrightness = 2, Rays = 0, Shockwave = false, CameraShake = 0, AnnounceRadius = 0,
	},
	Uncommon = {
		Name = "Uncommon", Order = 2, Color = Color3.fromRGB(100, 230, 90),
		SuspenseTime = 1.8, RevealTime = 2.8, Shakes = 5, Fragments = 18, Sparkles = 10,
		LightBrightness = 3, Rays = 0, Shockwave = false, CameraShake = 0, AnnounceRadius = 0,
	},
	Rare = {
		Name = "Rare", Order = 3, Color = Color3.fromRGB(60, 160, 255),
		SuspenseTime = 2.3, RevealTime = 3.0, Shakes = 7, Fragments = 26, Sparkles = 16,
		LightBrightness = 4, Rays = 0, Shockwave = true, CameraShake = 0, AnnounceRadius = 0,
	},
	Epic = {
		Name = "Epic", Order = 4, Color = Color3.fromRGB(180, 90, 255),
		SuspenseTime = 2.9, RevealTime = 3.3, Shakes = 9, Fragments = 34, Sparkles = 24,
		LightBrightness = 5, Rays = 4, Shockwave = true, CameraShake = 0.15, AnnounceRadius = 0,
	},
	Legendary = {
		Name = "Legendary", Order = 5, Color = Color3.fromRGB(255, 200, 40),
		SuspenseTime = 3.4, RevealTime = 3.8, Shakes = 11, Fragments = 45, Sparkles = 34,
		LightBrightness = 7, Rays = 6, Shockwave = true, CameraShake = 0.35, AnnounceRadius = 60,
	},
	Mythic = {
		Name = "Mythic", Order = 6, Color = Color3.fromRGB(255, 80, 50),
		SuspenseTime = 3.9, RevealTime = 4.2, Shakes = 13, Fragments = 60, Sparkles = 44,
		LightBrightness = 9, Rays = 8, Shockwave = true, CameraShake = 0.5, AnnounceRadius = 90,
	},
	Secret = {
		Name = "Secret", Order = 7, Color = Color3.fromRGB(255, 255, 255),
		Gradient = {
			Color3.fromRGB(255, 70, 70), Color3.fromRGB(255, 190, 40), Color3.fromRGB(90, 240, 90),
			Color3.fromRGB(60, 200, 255), Color3.fromRGB(170, 90, 255), Color3.fromRGB(255, 80, 200),
		},
		SuspenseTime = 5.5, RevealTime = 5.5, Shakes = 18, Fragments = 80, Sparkles = 60,
		LightBrightness = 12, Rays = 10, Shockwave = true, CameraShake = 0.7, AnnounceRadius = 150,
	},
} :: { [string]: Rarity }

---------------------------------------------------------------------------
-- PETS
-- Shape picks the procedural model (see EggModels). Replace with your own
-- models by putting a Model named after the pet id in ReplicatedStorage.PetModels.
---------------------------------------------------------------------------
export type Pet = {
	Name: string,
	Rarity: string,
	Shape: string,
	Color: Color3,
	Accent: Color3,
	CoinBonus: number, -- e.g. 0.1 = +10% coins (read it in your reward code)
}

Config.Pets = {
	RubberDuck = { Name = "Rubber Duck", Rarity = "Common", Shape = "Duck",
		Color = Color3.fromRGB(255, 220, 40), Accent = Color3.fromRGB(255, 140, 20), CoinBonus = 0.05 },
	PoolCrab = { Name = "Pool Crab", Rarity = "Uncommon", Shape = "Crab",
		Color = Color3.fromRGB(255, 100, 80), Accent = Color3.fromRGB(255, 190, 150), CoinBonus = 0.1 },
	Turtle = { Name = "Turtle", Rarity = "Rare", Shape = "Turtle",
		Color = Color3.fromRGB(120, 210, 90), Accent = Color3.fromRGB(150, 100, 50), CoinBonus = 0.2 },
	WaterBlob = { Name = "Water Blob", Rarity = "Epic", Shape = "Blob",
		Color = Color3.fromRGB(60, 200, 255), Accent = Color3.fromRGB(200, 245, 255), CoinBonus = 0.35 },
	GoldenDuck = { Name = "Golden Duck", Rarity = "Legendary", Shape = "Duck",
		Color = Color3.fromRGB(255, 200, 40), Accent = Color3.fromRGB(255, 240, 160), CoinBonus = 0.75 },

	Penguin = { Name = "Penguin", Rarity = "Common", Shape = "Penguin",
		Color = Color3.fromRGB(40, 50, 70), Accent = Color3.fromRGB(255, 160, 30), CoinBonus = 0.15 },
	Dolphin = { Name = "Dolphin", Rarity = "Uncommon", Shape = "Fish",
		Color = Color3.fromRGB(110, 170, 230), Accent = Color3.fromRGB(230, 240, 255), CoinBonus = 0.25 },
	Shark = { Name = "Shark", Rarity = "Rare", Shape = "Fish",
		Color = Color3.fromRGB(120, 140, 165), Accent = Color3.fromRGB(240, 240, 245), CoinBonus = 0.4 },
	Axolotl = { Name = "Axolotl", Rarity = "Epic", Shape = "Axolotl",
		Color = Color3.fromRGB(255, 170, 200), Accent = Color3.fromRGB(255, 90, 150), CoinBonus = 0.6 },
	GoldenFish = { Name = "Golden Fish", Rarity = "Legendary", Shape = "Fish",
		Color = Color3.fromRGB(255, 190, 30), Accent = Color3.fromRGB(255, 120, 20), CoinBonus = 1.2 },
	MiniWhale = { Name = "Mini Whale", Rarity = "Mythic", Shape = "Whale",
		Color = Color3.fromRGB(60, 100, 220), Accent = Color3.fromRGB(200, 225, 255), CoinBonus = 2.0 },

	CometCrab = { Name = "Comet Crab", Rarity = "Rare", Shape = "Crab",
		Color = Color3.fromRGB(120, 90, 255), Accent = Color3.fromRGB(120, 240, 255), CoinBonus = 0.8 },
	NebulaJelly = { Name = "Nebula Jelly", Rarity = "Epic", Shape = "Jelly",
		Color = Color3.fromRGB(200, 90, 255), Accent = Color3.fromRGB(255, 150, 240), CoinBonus = 1.3 },
	RainbowJellyfish = { Name = "Rainbow Jellyfish", Rarity = "Secret", Shape = "Jelly",
		Color = Color3.fromRGB(255, 120, 220), Accent = Color3.fromRGB(120, 255, 240), CoinBonus = 6.0 },
} :: { [string]: Pet }

---------------------------------------------------------------------------
-- EGGS
-- Drops: weights (any positive numbers). Chance = weight / total weight.
---------------------------------------------------------------------------
export type Drop = { Pet: string, Weight: number }
export type Egg = {
	Name: string,
	Price: number,
	Order: number,
	Color: Color3,
	SpotColor: Color3,
	Drops: { Drop },
}

Config.Eggs = {
	SplashEgg = {
		Name = "Splash Egg", Price = 500, Order = 1,
		Color = Color3.fromRGB(120, 220, 255), SpotColor = Color3.fromRGB(255, 255, 255),
		Drops = {
			{ Pet = "RubberDuck", Weight = 5500 },
			{ Pet = "PoolCrab", Weight = 3000 },
			{ Pet = "Turtle", Weight = 1200 },
			{ Pet = "WaterBlob", Weight = 290 },
			{ Pet = "GoldenDuck", Weight = 10 },
		},
	},
	TropicalEgg = {
		Name = "Tropical Egg", Price = 5000, Order = 2,
		Color = Color3.fromRGB(255, 170, 60), SpotColor = Color3.fromRGB(110, 230, 90),
		Drops = {
			{ Pet = "Penguin", Weight = 5000 },
			{ Pet = "Dolphin", Weight = 3200 },
			{ Pet = "Shark", Weight = 1500 },
			{ Pet = "Axolotl", Weight = 280 },
			{ Pet = "GoldenFish", Weight = 19 },
			{ Pet = "MiniWhale", Weight = 1 },
		},
	},
	GalaxyEgg = {
		Name = "Galaxy Egg", Price = 50000, Order = 3,
		Color = Color3.fromRGB(60, 40, 140), SpotColor = Color3.fromRGB(255, 120, 230),
		Drops = {
			{ Pet = "CometCrab", Weight = 6000 },
			{ Pet = "NebulaJelly", Weight = 3200 },
			{ Pet = "GoldenFish", Weight = 700 },
			{ Pet = "MiniWhale", Weight = 95 },
			{ Pet = "RainbowJellyfish", Weight = 5 },
		},
	},
} :: { [string]: Egg }

---------------------------------------------------------------------------
-- GAMEPLAY / LIMITS
---------------------------------------------------------------------------
Config.MaxEquippedPets = 3
Config.MaxPetsOwned = 200
Config.AutoEquipNewPets = true -- equip a newly hatched pet if a slot is free
Config.BuyAmounts = { 1, 3 }
Config.ThrowDistance = 7 -- studs in front of the player
Config.MaxThrowDistance = 14 -- server clamp for client-suggested targets
Config.AnimationRenderDistance = 300 -- clients further away skip the animation
Config.OpenCooldown = 0.75 -- seconds between open requests

-- Timeline (seconds). Suspense time comes from the rarity.
Config.Timing = {
	WindUp = 0.22,
	Release = 0.34, -- egg leaves the hand at this time
	Flight = 0.5,
	Bounce = 0.3,
	Rise = 0.75,
	Burst = 0.35,
	PetGrow = 0.35,
	PetShrinkDelay = 1.0,
	PetShrink = 0.9,
	RevealScale = 2.4, -- pet appears this many times bigger, then shrinks to 1
}

-- Built-in Roblox sounds as placeholders. Swap for Creator Store sound ids
-- ("rbxassetid://123..."); set any to "" to mute it.
Config.Sounds = {
	Throw = "rbxasset://sounds/swoosh.wav",
	Land = "rbxasset://sounds/action_jump_land.mp3",
	Shake = "rbxasset://sounds/clickfast.wav",
	Crack = "rbxasset://sounds/snap.mp3",
	Buildup = "rbxasset://sounds/action_falling.mp3",
	Hatch = "rbxasset://sounds/electronicpingshort.wav",
	RareHatch = "rbxasset://sounds/victory.wav",
}

-- Optional: Studio-only starting coins when your game has no leaderstats Coins.
Config.StandaloneTestCoins = 100000

return Config
