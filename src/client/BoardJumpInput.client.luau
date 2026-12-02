--!strict
-- BoardJumpInput (optional; off until you set TutorialConfig.LaunchFromBoard)
-- Makes the obvious inputs work on a diving board:
--   * Space / mobile jump button / gamepad A while on a board -> your board launch
--     (the normal hop is disabled while standing on the board)
--   * Walking off the end of a board -> your board launch with isWalkOff = true
-- Boards are found via the AnyBoardTag tag (and StarterBoardTag).
-- The server must still validate every launch request.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local TutorialFolder = ReplicatedStorage:WaitForChild("Tutorial")
local Config = require(TutorialFolder:WaitForChild("TutorialConfig"))
local API = require(TutorialFolder:WaitForChild("TutorialClientAPI"))
local TutorialGuide = require(TutorialFolder:WaitForChild("TutorialGuide"))

local launch = Config.LaunchFromBoard
if not launch then
	return
end

local player = Players.LocalPlayer
local LAUNCH_COOLDOWN = 1.0
local WALK_OFF_WINDOW = 0.5

local currentBoard: Model? = nil
local leftBoard: Model? = nil
local leftAt = 0
local lastLaunch = -math.huge
local jumpingDisabledOn: Humanoid? = nil

local function getParts(): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and root and root:IsA("BasePart") and humanoid.Health > 0 then
		return humanoid, root
	end
	return nil, nil
end

local function boardUnder(position: Vector3): Model?
	for _, tag in { Config.StarterBoardTag, Config.AnyBoardTag } do
		for _, inst in CollectionService:GetTagged(tag) do
			if inst:IsA("Model") and TutorialGuide.IsInZone(TutorialGuide.GetZone(inst), position) then
				return inst
			end
		end
	end
	return nil
end

local function setJumpEnabled(humanoid: Humanoid, enabled: boolean)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, enabled)
	jumpingDisabledOn = if enabled then nil else humanoid
end

local function doLaunch(board: Model, isWalkOff: boolean)
	local t = os.clock()
	if t - lastLaunch < LAUNCH_COOLDOWN then
		return
	end
	lastLaunch = t
	leftBoard = nil;
	(launch :: (Model, boolean) -> ())(board, isWalkOff)
	API.NotifyLaunched()
end

UserInputService.JumpRequest:Connect(function()
	if currentBoard then
		doLaunch(currentBoard, false)
	end
end)

RunService.Heartbeat:Connect(function()
	local humanoid, root = getParts()
	if not humanoid or not root then
		currentBoard = nil
		return
	end

	local board = boardUnder(root.Position)
	if board ~= currentBoard then
		if currentBoard and not board then
			leftBoard = currentBoard
			leftAt = os.clock()
		end
		currentBoard = board
		setJumpEnabled(humanoid, board == nil)
	elseif jumpingDisabledOn ~= nil and jumpingDisabledOn ~= humanoid then
		-- Respawned: the new humanoid starts with jumping enabled.
		currentBoard = nil
		jumpingDisabledOn = nil
	end

	-- Walked off: just left a board and started falling without launching.
	if Config.LaunchOnWalkOff and leftBoard and not board then
		if os.clock() - leftAt > WALK_OFF_WINDOW then
			leftBoard = nil
		elseif humanoid:GetState() == Enum.HumanoidStateType.Freefall then
			local surfaceY = TutorialGuide.ZoneTop(TutorialGuide.GetZone(leftBoard)).Y
			if root.Position.Y < surfaceY + 2 then
				doLaunch(leftBoard, true)
			end
		end
	end
end)
