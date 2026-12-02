--!strict
-- EggDataAdapter  ★ THE ONE FILE TO EDIT TO CONNECT YOUR EXISTING DATA ★
--
-- EggService never touches DataStores or currency directly; it only calls the
-- functions below. Out of the box they use a standalone DataStore and your
-- leaderstats "Coins" value, so the system works in an empty place.
--
-- To integrate with your existing data (ProfileStore, your own DataStore
-- module, etc.), replace the bodies of:
--   Load(player)          -> return the player's egg data table (see EggData)
--   Get(player)           -> same table if loaded, else nil
--   GetCoins / SpendCoins -> read / deduct your currency
--   Save(player)          -> persist now (called right after every hatch/purchase)
--   Release(player)       -> final save when the player leaves
-- The egg data table can simply be a sub-table of your existing profile, e.g.
--   profile.Data.EggSystem = profile.Data.EggSystem or Adapter.Default()

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Eggs"):WaitForChild("EggConfig"))

export type PetRecord = { Id: string, Egg: string, T: number }
export type EggData = {
	Eggs: { [string]: number }, -- eggId -> count owned
	Pets: { [string]: PetRecord }, -- pet uid -> record
	Equipped: { string }, -- pet uids
	CarriedEgg: string?, -- eggId the player is holding
	NextUid: number,
}

local Adapter = {}

local STORE_NAME = "EggSystem_v1"
local AUTOSAVE_INTERVAL = 90

local store: DataStore? = nil
do
	local ok, result = pcall(DataStoreService.GetDataStore, DataStoreService, STORE_NAME)
	if ok then
		store = result
	else
		warn("[Eggs] DataStore unavailable; data will not save this session:", result)
	end
end

local loaded: { [Player]: EggData } = {}
local failed: { [Player]: boolean } = {}
local dirty: { [Player]: boolean } = {}

function Adapter.Default(): EggData
	return { Eggs = {}, Pets = {}, Equipped = {}, CarriedEgg = nil, NextUid = 1 }
end

-- Cleans up anything invalid (removed eggs/pets, bad types) so old or
-- tampered saves can't break the game.
function Adapter.Sanitize(raw: any): EggData
	local data = Adapter.Default()
	if type(raw) ~= "table" then
		return data
	end
	if type(raw.Eggs) == "table" then
		for eggId, count in raw.Eggs do
			if Config.Eggs[eggId] and type(count) == "number" and count > 0 then
				data.Eggs[eggId] = math.floor(count)
			end
		end
	end
	if type(raw.Pets) == "table" then
		for uid, rec in raw.Pets do
			if type(uid) == "string" and type(rec) == "table" and Config.Pets[rec.Id] then
				data.Pets[uid] = { Id = rec.Id, Egg = tostring(rec.Egg or ""), T = tonumber(rec.T) or 0 }
			end
		end
	end
	if type(raw.Equipped) == "table" then
		for _, uid in raw.Equipped do
			if data.Pets[uid] and not table.find(data.Equipped, uid) and #data.Equipped < Config.MaxEquippedPets then
				table.insert(data.Equipped, uid)
			end
		end
	end
	if type(raw.CarriedEgg) == "string" and (data.Eggs[raw.CarriedEgg] or 0) > 0 then
		data.CarriedEgg = raw.CarriedEgg
	end
	data.NextUid = math.max(1, math.floor(tonumber(raw.NextUid) or 1))
	return data
end

local function retry<T>(fn: () -> T): (boolean, T?)
	for attempt = 1, 4 do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(("[Eggs] DataStore attempt %d failed: %s"):format(attempt, tostring(result)))
		task.wait(attempt * 1.5)
	end
	return false, nil
end

local function keyFor(player: Player): string
	return "u_" .. player.UserId
end

function Adapter.Load(player: Player): EggData?
	if loaded[player] then
		return loaded[player]
	end
	local raw = nil
	if store then
		local s = store :: DataStore
		local ok, result = retry(function()
			return s:GetAsync(keyFor(player))
		end)
		if not ok then
			-- Don't hand out a blank profile that would overwrite their real
			-- save later; egg actions stay disabled for this session.
			failed[player] = true
			warn("[Eggs] Could not load data for", player.Name)
			return nil
		end
		raw = result
	end
	if player.Parent == nil then
		return nil
	end
	local data = Adapter.Sanitize(raw)
	loaded[player] = data
	return data
end

function Adapter.Get(player: Player): EggData?
	return loaded[player]
end

function Adapter.Save(player: Player)
	local data = loaded[player]
	if not data or failed[player] or not store then
		return
	end
	dirty[player] = false
	local s = store :: DataStore
	local ok = retry(function()
		return s:UpdateAsync(keyFor(player), function()
			return data
		end)
	end)
	if not ok then
		dirty[player] = true
	end
end

function Adapter.MarkDirty(player: Player)
	dirty[player] = true
end

function Adapter.Release(player: Player)
	Adapter.Save(player)
	loaded[player] = nil
	failed[player] = nil
	dirty[player] = nil
end

---------------------------------------------------------------------------
-- Currency: uses leaderstats.Coins by default.
---------------------------------------------------------------------------
local function coinsValue(player: Player): (IntValue | NumberValue)?
	local stats = player:FindFirstChild("leaderstats")
	local coins = stats and stats:FindFirstChild("Coins")
	if coins and (coins:IsA("IntValue") or coins:IsA("NumberValue")) then
		return coins
	end
	return nil
end

function Adapter.GetCoins(player: Player): number
	local v = coinsValue(player)
	return if v then v.Value else 0
end

function Adapter.SpendCoins(player: Player, amount: number): boolean
	local v = coinsValue(player)
	if not v or v.Value < amount then
		return false
	end
	v.Value -= amount
	return true
end

-- Studio convenience: give test coins if the place has no Coins leaderstat.
function Adapter.EnsureTestCoins(player: Player)
	if not RunService:IsStudio() or coinsValue(player) then
		return
	end
	task.delay(2, function()
		if player.Parent and not coinsValue(player) then
			local stats = player:FindFirstChild("leaderstats") or Instance.new("Folder")
			stats.Name = "leaderstats"
			local coins = Instance.new("IntValue")
			coins.Name = "Coins"
			coins.Value = Config.StandaloneTestCoins
			coins.Parent = stats
			stats.Parent = player
		end
	end)
end

-- Autosave + shutdown save for the standalone implementation.
task.spawn(function()
	while true do
		task.wait(AUTOSAVE_INTERVAL)
		for player, isDirty in dirty do
			if isDirty and player.Parent then
				task.spawn(Adapter.Save, player)
			end
		end
	end
end)

game:BindToClose(function()
	local pending = 0
	for _, player in Players:GetPlayers() do
		pending += 1
		task.spawn(function()
			Adapter.Save(player)
			pending -= 1
		end)
	end
	local deadline = os.clock() + 25
	while pending > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
end)

return Adapter
