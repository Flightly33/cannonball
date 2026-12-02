--!strict
-- ThrowAnimator
-- Procedural overhand throw on the right arm, for R6 and R15, without needing
-- an uploaded animation asset. Runs on every client for the thrower's
-- character (Motor6D.Transform does not replicate), so everyone sees it.
--
-- Rotations are written in "body space" (X = right, Y = up, Z = back) and
-- converted into each joint's own frame, so the same curve works on R6 (whose
-- joints are rotated 90°) and on R15/Rthro rigs.

local RunService = game:GetService("RunService")

local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Eggs"):WaitForChild("EggConfig"))
local T = Config.Timing

local ThrowAnimator = {}

local DURATION = T.Release + 0.4
local WINDUP_ANGLE = math.rad(200) -- arm up and slightly back
local RELEASE_ANGLE = math.rad(40) -- arm forward and down

type Active = { motor: Motor6D, rot: CFrame, start: number, elbow: Motor6D?, elbowRot: CFrame? }
local active: { [Model]: Active } = {}
local connection: RBXScriptConnection? = nil

local function rotationOnly(cf: CFrame): CFrame
	return cf - cf.Position
end

local function findShoulder(character: Model): (Motor6D?, Motor6D?)
	local r15 = character:FindFirstChild("RightUpperArm")
	if r15 then
		local shoulder = r15:FindFirstChild("RightShoulder")
		local lower = character:FindFirstChild("RightLowerArm")
		local elbow = lower and lower:FindFirstChild("RightElbow")
		return (if shoulder and shoulder:IsA("Motor6D") then shoulder else nil),
			(if elbow and elbow:IsA("Motor6D") then elbow else nil)
	end
	local torso = character:FindFirstChild("Torso")
	local r6 = torso and torso:FindFirstChild("Right Shoulder")
	return (if r6 and r6:IsA("Motor6D") then r6 else nil), nil
end

local function easeOut(x: number): number
	return 1 - (1 - x) * (1 - x)
end
local function easeIn(x: number): number
	return x * x
end

-- Arm angle (radians about body X) and blend weight at time t.
local function curve(t: number): (number, number)
	if t < T.WindUp then
		local a = easeOut(t / T.WindUp)
		return WINDUP_ANGLE * a, math.min(1, t / 0.08)
	elseif t < T.Release then
		local a = easeIn((t - T.WindUp) / (T.Release - T.WindUp))
		return WINDUP_ANGLE + (RELEASE_ANGLE - WINDUP_ANGLE) * a, 1
	end
	local a = math.clamp((t - T.Release) / (DURATION - T.Release), 0, 1)
	return RELEASE_ANGLE * (1 - easeOut(a)), 1 - a
end

local function toJoint(rot: CFrame, body: CFrame): CFrame
	return rot:Inverse() * body * rot
end

-- Uses the server-synchronised clock so the arm's release lines up exactly
-- with the egg leaving the hand (which is timed from the same clock).
local function now(): number
	return workspace:GetServerTimeNow()
end

local function step()
	local t0 = now()
	for character, a in active do
		local t = t0 - a.start
		if t >= DURATION or not a.motor.Parent then
			if a.motor.Parent then
				a.motor.Transform = CFrame.identity
			end
			active[character] = nil
		else
			local angle, weight = curve(t)
			local target = toJoint(a.rot, CFrame.Angles(angle, 0, 0))
			a.motor.Transform = a.motor.Transform:Lerp(target, weight)
			if a.elbow and a.elbowRot then
				-- Slight elbow bend during the wind-up for a more natural arc.
				local bend = if t < T.Release then math.rad(55) * math.sin(math.pi * t / T.Release) else 0
				a.elbow.Transform = a.elbow.Transform:Lerp(toJoint(a.elbowRot, CFrame.Angles(bend, 0, 0)), weight)
			end
		end
	end
	if next(active) == nil and connection then
		connection:Disconnect()
		connection = nil
	end
end

-- Plays the throw that started at `startTime` (server time), so late viewers
-- join mid-throw at the right point.
function ThrowAnimator.Play(character: Model, startTime: number)
	local shoulder, elbow = findShoulder(character)
	if not shoulder then
		return
	end
	active[character] = {
		motor = shoulder,
		rot = rotationOnly(shoulder.C0),
		start = startTime,
		elbow = elbow,
		elbowRot = if elbow then rotationOnly(elbow.C0) else nil,
	}
	if not connection then
		-- PreSimulation runs after the Animator has written this frame's
		-- pose, so our Transform wins without stopping the walk animation.
		connection = RunService.PreSimulation:Connect(step)
	end
end

-- Where the egg sits in the hand right now (world CFrame), or nil.
function ThrowAnimator.GripCFrame(character: Model): CFrame?
	local hand = character:FindFirstChild("RightHand")
	if hand and hand:IsA("BasePart") then
		return hand.CFrame * CFrame.new(0, -0.45, -0.25)
	end
	local arm = character:FindFirstChild("Right Arm")
	if arm and arm:IsA("BasePart") then
		return arm.CFrame * CFrame.new(0, -1.3, -0.3)
	end
	return nil
end

ThrowAnimator.Duration = DURATION
return ThrowAnimator
