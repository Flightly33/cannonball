--!strict
-- TutorialClient
-- Runs the starter tutorial for new players:
--   1. Go to board  -> beam + bobbing arrow + glowing outline guide them to THEIR board
--                      (climbing the wrong board shows "That's not your board!")
--   2. Jump         -> "Press SPACE / tap JUMP" with a pulsing key hint
--                      (walking off the end shows "Walking off doesn't count!")
--   3. Splash       -> big "SPLASH! +X coins" celebration
--   4. Upgrade      -> (optional) rings your Upgrades button
--   5. Done         -> saved on the server so it never shows again
-- The player can skip at any time.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local TutorialFolder = ReplicatedStorage:WaitForChild("Tutorial")
local Config = require(TutorialFolder:WaitForChild("TutorialConfig"))
local API = require(TutorialFolder:WaitForChild("TutorialClientAPI"))
local TutorialUI = require(TutorialFolder:WaitForChild("TutorialUI"))
local TutorialGuide = require(TutorialFolder:WaitForChild("TutorialGuide"))

if not Config.Enabled then
	return
end

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui
local remote = TutorialFolder:WaitForChild("TutorialRemote") :: RemoteEvent
local T = Config.Text
local C = Config.Colors

type State = "GoToBoard" | "Jump" | "Leaving" | "WalkedOff" | "Flying" | "Splash" | "Upgrade" | "Done"

-- Session state ---------------------------------------------------------------
local running = false
local state: State = "GoToBoard"
local stateStart = 0
local ui: TutorialUI.TutorialUI? = nil
local guide: TutorialGuide.TutorialGuide? = nil
local board: Model? = nil
local heartbeatConn: RBXScriptConnection? = nil
local inputConn: RBXScriptConnection? = nil
local upgradeConn: RBXScriptConnection? = nil

local lastLaunchSignal = -math.huge
local lastSplashSignal = -math.huge
local splashCoins: number? = nil
local coinsBeforeJump: number? = nil
local lastWrongBoardToast = -math.huge
local groundedSince: number? = nil
local upgradeButton: GuiObject? = nil

-- Helpers -------------------------------------------------------------------
local function now(): number
	return os.clock()
end

local function getCharacterParts(): (Humanoid?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid and root and root:IsA("BasePart") and humanoid.Health > 0 then
		return humanoid, root
	end
	return nil, nil
end

type InputKind = "Keyboard" | "Touch" | "Gamepad"

local function inputKind(): InputKind
	local last = UserInputService:GetLastInputType()
	if last == Enum.UserInputType.Touch then
		return "Touch"
	elseif last.Name:sub(1, 7) == "Gamepad" then
		return "Gamepad"
	elseif last == Enum.UserInputType.Keyboard or last.Name:sub(1, 5) == "Mouse" then
		return "Keyboard"
	end
	return if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then "Touch" else "Keyboard"
end

local function inputWords(): (string, string)
	local kind = inputKind()
	if kind == "Touch" then
		return "the JUMP button", "TAP JUMP"
	elseif kind == "Gamepad" then
		return "A", "PRESS A"
	end
	return "SPACE", "SPACE"
end

local function fill(text: string): string
	local words = inputWords()
	return (text:gsub("{INPUT}", words))
end

local function readCoins(): number?
	local stats = player:FindFirstChild("leaderstats")
	local coins = stats and stats:FindFirstChild(Config.CoinsLeaderstatName)
	if coins and (coins:IsA("IntValue") or coins:IsA("NumberValue")) then
		return coins.Value
	end
	return nil
end

local function formatNumber(n: number): string
	local suffixes = { "", "K", "M", "B", "T", "Qa", "Qi" }
	local i = 1
	while math.abs(n) >= 1000 and i < #suffixes do
		n /= 1000
		i += 1
	end
	if i == 1 then
		return tostring(math.floor(n))
	end
	return (("%.1f"):format(n):gsub("%.0$", "")) .. suffixes[i]
end

local function findUpgradeButton(): GuiObject?
	local path = Config.UpgradeButtonPath
	if not path then
		return nil
	end
	local node: Instance? = playerGui
	for _, name in path do
		node = node and node:FindFirstChild(name)
	end
	if node and node:IsA("GuiObject") and node.Visible then
		return node
	end
	return nil
end

local function totalSteps(): number
	return if Config.UpgradeButtonPath then 4 else 3
end

local function isOnBoard(target: Model, position: Vector3): boolean
	return TutorialGuide.IsInZone(TutorialGuide.GetZone(target), position)
end

local function standingOnWrongBoard(position: Vector3): boolean
	for _, inst in CollectionService:GetTagged(Config.AnyBoardTag) do
		if inst ~= board and inst:IsA("Model") and isOnBoard(inst, position) then
			return true
		end
	end
	return false
end

-- State machine -------------------------------------------------------------
local finish: (skipped: boolean) -> ()

local function setState(newState: State)
	state = newState
	stateStart = now()
	local u = ui :: TutorialUI.TutorialUI
	local g = guide :: TutorialGuide.TutorialGuide

	u:HideMobileJumpHint()
	if upgradeConn then
		upgradeConn:Disconnect()
		upgradeConn = nil
	end

	if newState == "GoToBoard" then
		g:SetVisible(true)
		u:ShowStep(T.GoToBoardTitle, T.GoToBoardBody, nil)
		u:SetProgress(1, totalSteps())
	elseif newState == "Jump" then
		-- Keep the outline + arrow, drop the beam (they're already there).
		g:SetVisible(true)
		g.beam.Enabled = false
		local _, keyText = inputWords()
		u:ShowStep(T.JumpTitle, fill(T.JumpBody), keyText)
		u:SetProgress(2, totalSteps())
		coinsBeforeJump = readCoins()
		if inputKind() == "Touch" then
			u:ShowMobileJumpHint(playerGui, function()
				local humanoid = getCharacterParts()
				if humanoid then
					Config.OnFallbackJumpPressed(humanoid)
				end
			end)
		end
	elseif newState == "Flying" then
		g:SetVisible(false)
		u:ShowStep(T.FlyingTitle, T.FlyingBody, nil)
		groundedSince = nil
	elseif newState == "Splash" then
		u:HideCard()
		u:SetProgress(3, totalSteps())
		-- Prefer the amount your code reported; otherwise read the leaderstat
		-- gain a moment later (rewards usually arrive just after impact).
		task.delay(0.6, function()
			if not running then
				return
			end
			local coins = splashCoins
			if coins == nil and coinsBeforeJump then
				local after = readCoins()
				if after and after > coinsBeforeJump then
					coins = after - coinsBeforeJump
				end
			end
			local sub = if coins then ("+%s coins!"):format(formatNumber(coins)) else nil
			u:Celebrate(T.SplashTitle, sub, 2.6)
		end)
	elseif newState == "Upgrade" then
		local button = upgradeButton :: GuiObject
		u:ShowStep(T.UpgradeTitle, T.UpgradeBody, nil)
		u:SetProgress(4, totalSteps())
		u:RingAround(button, C.Good)
		if button:IsA("GuiButton") then
			upgradeConn = button.Activated:Connect(function()
				setState("Done")
			end)
		end
	elseif newState == "Done" then
		u:ShowStep(T.DoneTitle, T.DoneBody, nil)
		u:SetProgress(totalSteps(), totalSteps())
		u.skipButton.Visible = false
		task.delay(3.5, function()
			if running and state == "Done" then
				finish(false)
			end
		end)
	end
end

local function step(dt: number)
	local u = ui :: TutorialUI.TutorialUI
	local g = guide :: TutorialGuide.TutorialGuide
	local target = board :: Model
	local humanoid, root = getCharacterParts()
	g:Update(dt, root and root.Position)
	if not humanoid or not root then
		return
	end

	local t = now()
	local elapsed = t - stateStart
	local pos = root.Position
	local onBoard = isOnBoard(target, pos)
	local humanoidState = humanoid:GetState()
	local launchedRecently = t - lastLaunchSignal < 2
	local splashedRecently = lastSplashSignal >= stateStart

	if state == "GoToBoard" then
		if onBoard then
			setState("Jump")
		elseif t - lastWrongBoardToast > 4 and standingOnWrongBoard(pos) then
			lastWrongBoardToast = t
			u:Toast(T.WrongBoard, C.Warn, 3)
		end
	elseif state == "Jump" then
		if launchedRecently then
			setState("Flying")
		elseif not onBoard then
			setState("Leaving")
		end
	elseif state == "Leaving" then
		-- Decide whether they launched, walked off the end, or walked back.
		if launchedRecently or root.AssemblyLinearVelocity.Y >= Config.LaunchMinUpwardVelocity then
			setState("Flying")
		elseif onBoard then
			setState("Jump")
		elseif elapsed > Config.LaunchGraceTime then
			local top = TutorialGuide.ZoneTop(TutorialGuide.GetZone(target)).Y
			local falling = humanoidState == Enum.HumanoidStateType.Freefall
				or humanoidState == Enum.HumanoidStateType.Swimming
			if falling or pos.Y < top - 3 then
				u:Toast(fill(T.WalkedOff), C.Warn, 4)
				setState("WalkedOff")
			else
				setState("GoToBoard") -- just walked back towards the ladder
			end
		end
	elseif state == "WalkedOff" then
		-- Wait until they're out of the air, then send them back up.
		if humanoidState ~= Enum.HumanoidStateType.Freefall or elapsed > 4 then
			setState("GoToBoard")
		end
	elseif state == "Flying" then
		local hitWater = splashedRecently
			or humanoidState == Enum.HumanoidStateType.Swimming
			or (Config.WaterSurfaceY ~= nil and pos.Y <= (Config.WaterSurfaceY :: number))
		if hitWater then
			setState("Splash")
			return
		end
		-- Landed on something solid (missed the pool) or took far too long.
		local grounded = humanoidState == Enum.HumanoidStateType.Running
			or humanoidState == Enum.HumanoidStateType.Landed
		if grounded and elapsed > 1 then
			groundedSince = groundedSince or t
		elseif not grounded then
			groundedSince = nil
		end
		if (groundedSince and t - (groundedSince :: number) > 1.5) or elapsed > Config.SplashTimeout then
			u:Toast(T.Missed, C.Primary, 2.5)
			setState("GoToBoard")
		end
	elseif state == "Splash" then
		if elapsed > 3.2 then
			upgradeButton = findUpgradeButton()
			setState(if upgradeButton then "Upgrade" else "Done")
		end
	elseif state == "Upgrade" then
		if elapsed > Config.UpgradeStepTimeout then
			setState("Done")
		end
	end
end

function finish(skipped: boolean)
	if not running then
		return
	end
	running = false
	API._setActive(false)
	remote:FireServer(if skipped then "Skip" else "Complete")
	if heartbeatConn then
		heartbeatConn:Disconnect()
		heartbeatConn = nil
	end
	if inputConn then
		inputConn:Disconnect()
		inputConn = nil
	end
	if upgradeConn then
		upgradeConn:Disconnect()
		upgradeConn = nil
	end
	if guide then
		guide:Destroy()
		guide = nil
	end
	local u = ui
	ui = nil
	if u then
		u:HideCard()
		u:HideMobileJumpHint()
		task.delay(if skipped then 0.3 else 3, function()
			u:Destroy()
		end)
	end
end

local function start(targetBoard: Model)
	if running then
		return
	end
	running = true
	API._setActive(true)
	board = targetBoard
	lastLaunchSignal = -math.huge
	lastSplashSignal = -math.huge
	splashCoins = nil

	ui = TutorialUI.new(playerGui, function()
		finish(true)
	end)
	guide = TutorialGuide.new(targetBoard)
	local _, root = getCharacterParts()
	if root then
		(guide :: TutorialGuide.TutorialGuide):AttachTo(root)
	end

	-- Keep the key hint in sync if they switch between keyboard/touch/gamepad.
	inputConn = UserInputService.LastInputTypeChanged:Connect(function()
		if running and ui and state == "Jump" then
			local _, keyText = inputWords()
			ui:SetKeyText(keyText)
			ui.body.Text = fill(T.JumpBody)
		end
	end)

	setState("GoToBoard")
	heartbeatConn = RunService.Heartbeat:Connect(step)
end

-- Signals from your game code -------------------------------------------------
API.Launched:Connect(function()
	lastLaunchSignal = now()
end)

API.Splashed:Connect(function(coins: number?)
	lastSplashSignal = now()
	splashCoins = coins
end)

remote.OnClientEvent:Connect(function(action: string, value: any)
	if action == "Launched" then
		lastLaunchSignal = now()
	elseif action == "Splash" then
		lastSplashSignal = now()
		splashCoins = if typeof(value) == "number" then value else nil
	elseif action == "Restart" then
		API.Restart()
	end
end)

-- Respawn: re-attach the beam and send them back to the first step.
player.CharacterAdded:Connect(function(character)
	if not running then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if running and guide and root and root:IsA("BasePart") then
		guide:AttachTo(root)
		if state ~= "Done" and state ~= "Splash" then
			setState("GoToBoard")
		end
	end
end)

-- Boot ----------------------------------------------------------------------
local function waitForBoard(timeout: number): Model?
	local deadline = now() + timeout
	repeat
		local found = Config.GetBoardForPlayer(player)
		if found then
			return found
		end
		task.wait(0.5)
	until now() > deadline
	return nil
end

local function tryStart()
	if running then
		return
	end
	local targetBoard = waitForBoard(30)
	if not targetBoard then
		warn(
			("[Tutorial] No starter board found. Tag your starter board model with %q (and set its ModelStreamingMode to Persistent if StreamingEnabled is on)."):format(
				Config.StarterBoardTag
			)
		)
		return
	end
	if not player.Character then
		player.CharacterAdded:Wait()
	end
	start(targetBoard)
end

API.RestartRequested:Connect(function()
	task.spawn(tryStart)
end)

-- Wait for the server to tell us whether this player has finished before.
local loadDeadline = now() + 15
while not player:GetAttribute("TutorialLoaded") and now() < loadDeadline do
	task.wait(0.25)
end
if player:GetAttribute("TutorialDone") ~= true then
	tryStart()
end
