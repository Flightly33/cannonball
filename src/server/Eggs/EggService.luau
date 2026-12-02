--!strict
-- EggService (server-authoritative)
-- Buying, carrying and opening eggs; rolling pets; equipping pets.
-- The client only *asks*; every check and every random roll happens here.
--
-- Hatch flow: OpenEgg request -> validate -> roll pet -> remove egg, add pet and
-- SAVE immediately (a disconnect mid-animation never loses the pet) ->
-- broadcast HatchStart to every client, which plays the animation in the world.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local EggsFolder = ReplicatedStorage:WaitForChild("Eggs")
local Config = require(EggsFolder:WaitForChild("EggConfig"))
local EggUtil = require(EggsFolder:WaitForChild("EggUtil"))
local EggModels = require(EggsFolder:WaitForChild("EggModels"))
local Adapter = require(script.Parent:WaitForChild("EggDataAdapter"))

local EggService = {}

-- Fired after a successful hatch: (player, petId, uid, eggId). Hook quests,
-- achievements or analytics here.
local hatchedEvent = Instance.new("BindableEvent")
EggService.PetHatched = hatchedEvent.Event

---------------------------------------------------------------------------
-- Remotes
---------------------------------------------------------------------------
local remotes = Instance.new("Folder")
remotes.Name = "Remotes"

local function remoteFunction(name: string): RemoteFunction
	local r = Instance.new("RemoteFunction")
	r.Name = name
	r.Parent = remotes
	return r
end
local function remoteEvent(name: string): RemoteEvent
	local r = Instance.new("RemoteEvent")
	r.Name = name
	r.Parent = remotes
	return r
end

local BuyEgg = remoteFunction("BuyEgg")
local OpenEgg = remoteFunction("OpenEgg")
local EquipPet = remoteFunction("EquipPet")
local GetInventory = remoteFunction("GetInventory")
local CarryEgg = remoteEvent("CarryEgg")
local InventoryChanged = remoteEvent("InventoryChanged")
local HatchStart = remoteEvent("HatchStart")
remotes.Parent = EggsFolder

for _, problem in EggUtil.Validate() do
	warn("[Eggs] Config problem: " .. problem)
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local rng = Random.new()
local hatchingUntil: { [Player]: number } = {}
local lastOpen: { [Player]: number } = {}
local lastRequest: { [Player]: { [string]: number } } = {}
local hatchCounter = 0

local function throttled(player: Player, action: string, interval: number): boolean
	local now = os.clock()
	local perPlayer = lastRequest[player]
	if not perPlayer then
		perPlayer = {}
		lastRequest[player] = perPlayer
	end
	if perPlayer[action] and now - perPlayer[action] < interval then
		return true
	end
	perPlayer[action] = now
	return false
end

local function countPets(data: Adapter.EggData): number
	local n = 0
	for _ in data.Pets do
		n += 1
	end
	return n
end

-- What the client needs to draw its inventory.
local function snapshot(player: Player, data: Adapter.EggData)
	return {
		Eggs = table.clone(data.Eggs),
		Pets = table.clone(data.Pets),
		Equipped = table.clone(data.Equipped),
		CarriedEgg = data.CarriedEgg,
		Coins = Adapter.GetCoins(player),
	}
end

-- Equipped pets are replicated as an attribute so every client can render
-- everyone's pets: "uid=petId;uid=petId"
local function publishEquipped(player: Player, data: Adapter.EggData)
	local parts = {}
	for _, uid in data.Equipped do
		local rec = data.Pets[uid]
		if rec then
			table.insert(parts, uid .. "=" .. rec.Id)
		end
	end
	player:SetAttribute("EquippedPets", table.concat(parts, ";"))
end

local function pushInventory(player: Player, data: Adapter.EggData)
	publishEquipped(player, data)
	InventoryChanged:FireClient(player, snapshot(player, data))
end

---------------------------------------------------------------------------
-- Carried egg (welded to the right hand; replicated to everyone)
---------------------------------------------------------------------------
local function handOf(character: Model): BasePart?
	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	return if hand and hand:IsA("BasePart") then hand else nil
end

local function removeCarriedModel(character: Model?)
	local existing = character and character:FindFirstChild("CarriedEgg")
	if existing then
		existing:Destroy()
	end
end

local function refreshCarriedModel(player: Player)
	local character = player.Character
	removeCarriedModel(character)
	local data = Adapter.Get(player)
	if not character or not data or not data.CarriedEgg then
		return
	end
	if (data.Eggs[data.CarriedEgg] or 0) <= 0 then
		data.CarriedEgg = nil
		return
	end
	local hand = handOf(character)
	if not hand then
		return
	end
	local build = EggModels.BuildEgg(data.CarriedEgg, Random.new(1), 0)
	local model = build.model
	model.Name = "CarriedEgg"
	model:ScaleTo(0.42)
	local isR15 = hand.Name == "RightHand"
	local grip = if isR15 then hand.CFrame * CFrame.new(0, -0.45, -0.25) else hand.CFrame * CFrame.new(0, -1.3, -0.3)
	model:PivotTo(grip)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.Massless = true
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hand
			weld.Part1 = d
			weld.Parent = d
		end
	end
	model.Parent = character
end

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------
BuyEgg.OnServerInvoke = function(player: Player, eggId: unknown, amount: unknown)
	if throttled(player, "Buy", 0.25) then
		return { ok = false, err = "Slow down!" }
	end
	if type(eggId) ~= "string" or type(amount) ~= "number" then
		return { ok = false, err = "Bad request" }
	end
	local egg = Config.Eggs[eggId]
	if not egg or not table.find(Config.BuyAmounts, amount) then
		return { ok = false, err = "Bad request" }
	end
	local data = Adapter.Get(player)
	if not data then
		return { ok = false, err = "Your data is still loading" }
	end
	local cost = egg.Price * amount
	if not Adapter.SpendCoins(player, cost) then
		return { ok = false, err = "Not enough coins" }
	end
	data.Eggs[eggId] = (data.Eggs[eggId] or 0) + amount
	Adapter.MarkDirty(player)
	task.spawn(Adapter.Save, player)
	pushInventory(player, data)
	return { ok = true }
end

CarryEgg.OnServerEvent:Connect(function(player: Player, eggId: unknown)
	if throttled(player, "Carry", 0.25) then
		return
	end
	local data = Adapter.Get(player)
	if not data then
		return
	end
	if eggId == nil or eggId == false then
		data.CarriedEgg = nil
	elseif type(eggId) == "string" and (data.Eggs[eggId] or 0) > 0 then
		data.CarriedEgg = eggId
	else
		return
	end
	Adapter.MarkDirty(player)
	refreshCarriedModel(player)
	pushInventory(player, data)
end)

EquipPet.OnServerInvoke = function(player: Player, uid: unknown, equip: unknown)
	if throttled(player, "Equip", 0.15) then
		return { ok = false, err = "Slow down!" }
	end
	local data = Adapter.Get(player)
	if not data or type(uid) ~= "string" or type(equip) ~= "boolean" or not data.Pets[uid] then
		return { ok = false, err = "Bad request" }
	end
	local index = table.find(data.Equipped, uid)
	if equip and not index then
		if #data.Equipped >= Config.MaxEquippedPets then
			return { ok = false, err = ("You can equip up to %d pets"):format(Config.MaxEquippedPets) }
		end
		table.insert(data.Equipped, uid)
	elseif not equip and index then
		table.remove(data.Equipped, index)
	end
	Adapter.MarkDirty(player)
	pushInventory(player, data)
	return { ok = true }
end

GetInventory.OnServerInvoke = function(player: Player)
	local data = Adapter.Get(player)
	return if data then snapshot(player, data) else nil
end

-- Finds where the thrown egg lands: in front of the player (or the client's
-- suggested point, clamped), dropped onto whatever is below.
local function landingPoint(_character: Model, root: BasePart, suggested: unknown): Vector3
	local flatLook = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	if flatLook.Magnitude < 0.01 then
		flatLook = Vector3.new(0, 0, -1)
	end
	local rootPos = root.CFrame.Position
	local target = rootPos + flatLook.Unit * Config.ThrowDistance
	if typeof(suggested) == "Vector3" then
		local s = suggested :: Vector3
		local offset = Vector3.new(s.X - rootPos.X, 0, s.Z - rootPos.Z)
		if offset.Magnitude == offset.Magnitude then -- not NaN
			if offset.Magnitude > Config.MaxThrowDistance then
				offset = offset.Unit * Config.MaxThrowDistance
			end
			target = rootPos + offset
		end
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	params.IgnoreWater = false

	local hit = workspace:Raycast(target + Vector3.new(0, 8, 0), Vector3.new(0, -60, 0), params)
	if hit then
		return hit.Position
	end
	-- Nothing below (e.g. edge of a platform): drop it at the player's feet.
	local feet = workspace:Raycast(rootPos, Vector3.new(0, -60, 0), params)
	return if feet then feet.Position else rootPos - Vector3.new(0, 3, 0)
end

OpenEgg.OnServerInvoke = function(player: Player, eggId: unknown, suggestedTarget: unknown)
	local now = os.clock()
	if lastOpen[player] and now - lastOpen[player] < Config.OpenCooldown then
		return { ok = false, err = "Slow down!" }
	end
	if (hatchingUntil[player] or 0) > now then
		return { ok = false, err = "Your egg is still hatching!" }
	end
	if type(eggId) ~= "string" or not Config.Eggs[eggId] then
		return { ok = false, err = "Bad request" }
	end
	local data = Adapter.Get(player)
	if not data then
		return { ok = false, err = "Your data is still loading" }
	end
	if (data.Eggs[eggId] or 0) <= 0 then
		return { ok = false, err = "You don't own that egg" }
	end
	if countPets(data) >= Config.MaxPetsOwned then
		return { ok = false, err = "Your pet inventory is full" }
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return { ok = false, err = "You can't open eggs right now" }
	end
	lastOpen[player] = now
	-- Work out where the egg lands before changing any data, so nothing here
	-- can fail after the egg has been consumed.
	local land = landingPoint(character, root, suggestedTarget)

	-- Roll and commit BEFORE the animation.
	local petId = EggUtil.PickPet(eggId, rng)
	local uid = "p" .. data.NextUid
	data.NextUid += 1
	data.Eggs[eggId] -= 1
	if data.Eggs[eggId] <= 0 then
		data.Eggs[eggId] = nil
	end
	data.Pets[uid] = { Id = petId, Egg = eggId, T = os.time() }
	if Config.AutoEquipNewPets and #data.Equipped < Config.MaxEquippedPets then
		table.insert(data.Equipped, uid)
	end
	if data.CarriedEgg == eggId and not data.Eggs[eggId] then
		data.CarriedEgg = nil
	end
	Adapter.MarkDirty(player)
	task.spawn(Adapter.Save, player)

	local rarity = EggUtil.RarityOf(petId)
	local timeline = EggUtil.Timeline(rarity.Name)
	hatchingUntil[player] = now + timeline.burstEnd
	player:SetAttribute("Hatching", true)
	task.delay(timeline.burstEnd, function()
		if hatchingUntil[player] and os.clock() >= hatchingUntil[player] then
			player:SetAttribute("Hatching", nil)
		end
	end)

	-- Hide the carried egg while the throw plays; put it back after.
	removeCarriedModel(character)
	task.delay(timeline.release + 0.6, function()
		if player.Parent then
			refreshCarriedModel(player)
		end
	end)

	hatchCounter += 1
	HatchStart:FireAllClients({
		id = hatchCounter,
		owner = player.UserId,
		egg = eggId,
		pet = petId,
		uid = uid,
		chance = EggUtil.GetChance(eggId, petId),
		land = land,
		start = workspace:GetServerTimeNow(),
		seed = rng:NextInteger(1, 2 ^ 30),
	})
	pushInventory(player, data)
	hatchedEvent:Fire(player, petId, uid, eggId)
	return { ok = true, pet = petId, uid = uid }
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------
local function onPlayerAdded(player: Player)
	Adapter.EnsureTestCoins(player)
	local data = Adapter.Load(player)
	if not data or player.Parent == nil then
		return
	end
	player:SetAttribute("EggDataLoaded", true)
	pushInventory(player, data)
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("HumanoidRootPart", 10)
		task.wait(0.2) -- let the rig finish assembling
		refreshCarriedModel(player)
	end)
	if player.Character then
		refreshCarriedModel(player)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player)
	hatchingUntil[player] = nil
	lastOpen[player] = nil
	lastRequest[player] = nil
	Adapter.Release(player)
end)

-- Studio helper: `_G.GiveEggs(game.Players.YourName, "GalaxyEgg", 5)` in the
-- server command bar.
-- selene: allow(global_usage)
if RunService:IsStudio() then
	(_G :: any).GiveEggs = function(player: Player, eggId: string, count: number)
		local data = Adapter.Get(player)
		if data and Config.Eggs[eggId] then
			data.Eggs[eggId] = (data.Eggs[eggId] or 0) + count
			pushInventory(player, data)
		end
	end
end

-- Public API for your other server scripts.
function EggService.GiveEggs(player: Player, eggId: string, count: number): boolean
	local data = Adapter.Get(player)
	if not data or not Config.Eggs[eggId] or count <= 0 then
		return false
	end
	data.Eggs[eggId] = (data.Eggs[eggId] or 0) + math.floor(count)
	Adapter.MarkDirty(player)
	pushInventory(player, data)
	return true
end

-- Sum of CoinBonus from equipped pets (e.g. 0.35 = +35%). Use in your rewards.
function EggService.GetCoinBonus(player: Player): number
	local data = Adapter.Get(player)
	local bonus = 0
	if data then
		for _, uid in data.Equipped do
			local rec = data.Pets[uid]
			local pet = rec and Config.Pets[rec.Id]
			if pet then
				bonus += pet.CoinBonus
			end
		end
	end
	return bonus
end

return EggService
