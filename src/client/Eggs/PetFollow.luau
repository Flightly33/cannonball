--!strict
-- PetFollow
-- Renders every player's equipped pets on this client and makes them follow
-- smoothly (no physics, so no jitter or pets flying away).
--
-- Reads the "EquippedPets" player attribute set by the server.
-- Newly hatched pets stay hidden until their reveal ends, then start from the
-- exact spot the reveal finished (seamless handoff).
--
-- Already have a pet-follow system? Set Enabled = false in EggClient and use
-- EggClientAPI.IsPending / TakeHandoff / PetRevealed in yours instead.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local EggsFolder = ReplicatedStorage:WaitForChild("Eggs")
local EggModels = require(EggsFolder:WaitForChild("EggModels"))
local EggClientAPI = require(EggsFolder:WaitForChild("EggClientAPI"))

local PetFollow = {}

local FOLLOW_DISTANCE = 5
local SPACING = 3.2
local HOVER = 1.5
local RENDER_DISTANCE = 250

type PetEntry = {
	uid: string,
	petId: string,
	model: Model,
	cf: CFrame,
	phase: number,
}

local folder = Instance.new("Folder")
folder.Name = "PetsLocal"
folder.Parent = workspace

local byPlayer: { [Player]: { [string]: PetEntry } } = {}

local function parse(value: any): { [string]: string }
	local result = {}
	if type(value) == "string" then
		for entry in value:gmatch("[^;]+") do
			local uid, petId = entry:match("^([^=]+)=(.+)$")
			if uid and petId then
				result[uid] = petId
			end
		end
	end
	return result
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Makes the models match the attribute (adds new pets, removes unequipped).
local function sync(player: Player)
	local wanted = parse(player:GetAttribute("EquippedPets"))
	local entries = byPlayer[player]
	if not entries then
		entries = {}
		byPlayer[player] = entries
	end
	for uid, entry in entries do
		if wanted[uid] ~= entry.petId then
			entry.model:Destroy()
			entries[uid] = nil
		end
	end
	for uid, petId in wanted do
		if not entries[uid] and not EggClientAPI.IsPending(player.UserId, uid) then
			local ok, model = pcall(EggModels.BuildPet, petId)
			if ok then
				local root = rootOf(player)
				local start = EggClientAPI.TakeHandoff(player.UserId, uid)
					or (if root then root.CFrame * CFrame.new(0, 0, FOLLOW_DISTANCE) else CFrame.new())
				model:PivotTo(start)
				model.Parent = folder
				entries[uid] = { uid = uid, petId = petId, model = model, cf = start, phase = math.random() * 10 }
			end
		end
	end
end

local function removePlayer(player: Player)
	local entries = byPlayer[player]
	if entries then
		for _, entry in entries do
			entry.model:Destroy()
		end
	end
	byPlayer[player] = nil
end

local function watch(player: Player)
	player:GetAttributeChangedSignal("EquippedPets"):Connect(function()
		sync(player)
	end)
	sync(player)
end

local clock = 0
local function step(dt: number)
	clock += dt
	local cameraPos = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position or Vector3.zero
	local alpha = 1 - math.exp(-dt * 8)
	for player, entries in byPlayer do
		local root = rootOf(player)
		local list = {}
		for _, entry in entries do
			table.insert(list, entry)
		end
		table.sort(list, function(a, b)
			return a.uid < b.uid
		end)
		local visible = root ~= nil and (root.CFrame.Position - cameraPos).Magnitude < RENDER_DISTANCE
		for i, entry in list do
			if not visible then
				entry.model.Parent = nil
				continue
			end
			entry.model.Parent = folder
			local r = root :: BasePart
			-- Fan the pets out in an arc behind the owner.
			local n = #list
			local offsetX = (i - (n + 1) / 2) * SPACING
			local back = FOLLOW_DISTANCE + math.abs(offsetX) * 0.3
			local flat = CFrame.new(r.CFrame.Position) * CFrame.Angles(0, select(2, r.CFrame:ToOrientation()), 0)
			local goalPos = (flat * CFrame.new(offsetX, 0, back)).Position
			-- Hover with a gentle bob (each pet on its own phase).
			goalPos += Vector3.new(0, HOVER - 1 + math.sin(clock * 3 + entry.phase) * 0.35, 0)
			local pos = entry.cf.Position:Lerp(goalPos, alpha)
			-- Face the direction of travel, or the owner's facing when idle.
			local move = goalPos - entry.cf.Position
			local look = if Vector3.new(move.X, 0, move.Z).Magnitude > 0.3
				then Vector3.new(move.X, 0, move.Z).Unit
				else flat.LookVector
			local goalCF = CFrame.lookAt(pos, pos + look)
			entry.cf = entry.cf.Rotation:Lerp(goalCF.Rotation, alpha) + pos
			entry.model:PivotTo(entry.cf)
		end
	end
end

function PetFollow.Start()
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(removePlayer)
	-- When a reveal finishes, spawn that pet from where the reveal ended.
	EggClientAPI.PetRevealed:Connect(function(_uid, _petId, _cf, ownerUserId)
		local owner = Players:GetPlayerByUserId(ownerUserId)
		if owner then
			sync(owner)
		end
	end)
	RunService.PreRender:Connect(step)
end

return PetFollow
