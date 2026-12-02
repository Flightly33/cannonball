--!strict
-- CameraShake
-- Adds a small, decaying rotational wobble on top of whatever the normal
-- camera is doing. It never takes control of the camera: the default camera
-- recomputes its CFrame every frame, and we only nudge it afterwards.

local RunService = game:GetService("RunService")

local CameraShake = {}

local trauma = 0
local bound = false
local clock = 0
local lastOffset = CFrame.identity

local MAX_ANGLE = math.rad(2.2)
local DECAY = 1.4 -- trauma lost per second

-- Runs just before the default camera: removes last frame's wobble so the
-- camera scripts never read (and accumulate) our offset.
local function undo()
	local camera = workspace.CurrentCamera
	if camera and lastOffset ~= CFrame.identity then
		camera.CFrame *= lastOffset:Inverse()
	end
	lastOffset = CFrame.identity
end

local function update(dt: number)
	clock += dt
	trauma = math.max(0, trauma - DECAY * dt)
	if trauma <= 0 then
		RunService:UnbindFromRenderStep("EggCameraShake")
		RunService:UnbindFromRenderStep("EggCameraShakeUndo")
		bound = false
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local power = trauma * trauma
	local pitch = math.noise(clock * 18, 0.3) * MAX_ANGLE * power
	local yaw = math.noise(clock * 18, 4.7) * MAX_ANGLE * power
	local roll = math.noise(clock * 18, 9.1) * MAX_ANGLE * power
	lastOffset = CFrame.Angles(pitch, yaw, roll)
	camera.CFrame *= lastOffset
end

-- amount: 0..1 (0.3 = gentle, 0.7 = big). Respects a "CameraShake" player
-- attribute set to false by your settings menu.
function CameraShake.Add(amount: number)
	local player = game:GetService("Players").LocalPlayer
	if player and player:GetAttribute("CameraShake") == false then
		return
	end
	trauma = math.clamp(trauma + amount, 0, 1)
	if not bound then
		bound = true
		RunService:BindToRenderStep("EggCameraShakeUndo", Enum.RenderPriority.Camera.Value - 1, undo)
		RunService:BindToRenderStep("EggCameraShake", Enum.RenderPriority.Camera.Value + 1, update)
	end
end

return CameraShake
