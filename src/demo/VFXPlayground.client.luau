--!strict
-- VFXPlayground (demo place only): try every effect from the VFX pack with the keyboard.
--   1-5 : splash at increasing power (small -> absurd) in front of you
--   T   : next splash colour        Y : next aura        U : next trail
--   F   : 4-second fake high-speed fall (wind builds from Low to Extreme)
-- Effects use built-in stand-in textures until the pack is imported (see VFX.md).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local VFXFolder = ReplicatedStorage:WaitForChild("VFX")
local VFX = require(VFXFolder:WaitForChild("VFX"))
local SplashVFX = require(VFXFolder:WaitForChild("SplashVFX"))
local WindVFX = require(VFXFolder:WaitForChild("WindVFX"))
local AuraVFX = require(VFXFolder:WaitForChild("AuraVFX"))
local TrailVFX = require(VFXFolder:WaitForChild("TrailVFX"))
local WorldVFX = require(VFXFolder:WaitForChild("WorldVFX"))

local player = Players.LocalPlayer

local themes = { "Blue", "Aqua", "Purple", "Pink", "Orange", "Green", "Gold", "Rainbow", "Galaxy", "Neon", "Toxic", "Fire" }
local auraIds, trailIds = {}, {}
for id in AuraVFX.Catalog do
	table.insert(auraIds, id)
end
for id in TrailVFX.Catalog do
	table.insert(trailIds, id)
end
table.sort(auraIds)
table.sort(trailIds)

local themeIndex, auraIndex, trailIndex = 1, 0, 0
local aura: any, trail: any = nil, nil
local POWERS = { 0.08, 0.25, 0.5, 0.85, 1.4 }

-- On-screen help
local gui = Instance.new("ScreenGui")
gui.Name = "VFXPlaygroundHelp"
gui.ResetOnSpawn = false
local label = Instance.new("TextLabel")
label.AnchorPoint = Vector2.new(0, 1)
label.Position = UDim2.new(0, 16, 1, -16)
label.Size = UDim2.fromOffset(360, 112)
label.BackgroundColor3 = Color3.fromRGB(10, 30, 55)
label.BackgroundTransparency = 0.2
label.TextColor3 = Color3.new(1, 1, 1)
label.Font = Enum.Font.FredokaOne
label.TextSize = 16
label.TextXAlignment = Enum.TextXAlignment.Left
label.TextYAlignment = Enum.TextYAlignment.Top
local pad = Instance.new("UIPadding")
pad.PaddingLeft = UDim.new(0, 10)
pad.PaddingTop = UDim.new(0, 8)
pad.Parent = label
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = label
label.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")

local function refresh()
	local _, packLoaded = VFX.TextureOr("splash_crown3d_flipbook")
	label.Text = ("VFX PLAYGROUND  %s\n1-5 splash  •  T colour: %s\nY aura: %s  •  U trail: %s\nF fake fall (wind)"):format(
		if packLoaded then "(pack loaded)" else "(stand-in textures)",
		themes[themeIndex],
		auraIds[auraIndex] or "off",
		trailIds[trailIndex] or "off"
	)
end
refresh()

local function root(): BasePart?
	local character = player.Character
	local r = character and character:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end

local function fakeFall()
	local character = player.Character
	if not character then
		return
	end
	local wind = WindVFX.Attach(character, themes[themeIndex])
	if not wind then
		return
	end
	local t0 = os.clock()
	local conn: RBXScriptConnection
	conn = RunService.Heartbeat:Connect(function()
		local t = os.clock() - t0
		wind:SetSpeed(t / 4 * 1000) -- 0 -> 1000 studs/s over 4 s
		if t > 4 then
			conn:Disconnect()
			wind:Destroy()
			local r = root()
			if r then
				SplashVFX.Play(r.Position - Vector3.new(0, 3, 0) + r.CFrame.LookVector * 8, 1.2, themes[themeIndex])
			end
		end
	end)
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	local key = input.KeyCode
	local r = root()
	for i = 1, 5 do
		if key == (Enum.KeyCode :: any)[({ "One", "Two", "Three", "Four", "Five" })[i]] and r then
			local at = r.Position + r.CFrame.LookVector * (10 + POWERS[i] * 30) - Vector3.new(0, 3, 0)
			SplashVFX.Play(at, POWERS[i], themes[themeIndex])
		end
	end
	if key == Enum.KeyCode.T then
		themeIndex = themeIndex % #themes + 1
	elseif key == Enum.KeyCode.Y then
		if aura then
			aura:Destroy()
			aura = nil
		end
		auraIndex = (auraIndex + 1) % (#auraIds + 1)
		if auraIndex > 0 and player.Character then
			aura = AuraVFX.Attach(player.Character, auraIds[auraIndex])
		end
	elseif key == Enum.KeyCode.U then
		if trail then
			trail:Destroy()
			trail = nil
		end
		trailIndex = (trailIndex + 1) % (#trailIds + 1)
		if trailIndex > 0 and player.Character then
			trail = TrailVFX.Attach(player.Character, trailIds[trailIndex])
		end
	elseif key == Enum.KeyCode.F then
		fakeFall()
	end
	refresh()
end)

player.CharacterAdded:Connect(function()
	aura, trail, auraIndex, trailIndex = nil, nil, 0, 0
	refresh()
end)

-- A couple of planets in the sky so the Galaxy assets can be seen too.
WorldVFX.Planet("planet_gas_orange", CFrame.new(-250, 260, -700), 90, { Ring = true })
WorldVFX.Planet("planet_ocean", CFrame.new(320, 200, -650), 55)
