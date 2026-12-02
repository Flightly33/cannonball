--!strict
-- TutorialService (server)
-- Remembers who finished the tutorial and relays server-side jump events.
--
-- From your SERVER jump code (if your launch/splash is decided on the server):
--   local TutorialService = require(ServerScriptService.Tutorial.TutorialService)
--   TutorialService.NotifyLaunched(player)
--   TutorialService.NotifySplash(player, coinsEarned)
--   TutorialService.HasCompleted(player) --> boolean
--   TutorialService.Restart(player)
--
-- Optional: set TutorialService.OnCompleted = function(player, skipped) ... end
-- to grant a one-time reward (only called once per player, ever).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage:WaitForChild("Tutorial"):WaitForChild("TutorialConfig"))

local TutorialService = {}
TutorialService.OnCompleted = nil :: ((Player, boolean) -> ())?

local remote = Instance.new("RemoteEvent")
remote.Name = "TutorialRemote"
remote.Parent = ReplicatedStorage:WaitForChild("Tutorial")

local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(Config.DataStoreName)
	end)
	if ok then
		store = result
	else
		warn("[Tutorial] DataStore unavailable (enable Studio API access to test saving):", result)
	end
end

local completed: { [Player]: boolean } = {}
local lastRequest: { [Player]: number } = {}

local function keyFor(player: Player): string
	return "u_" .. player.UserId
end

local function withRetry<T>(fn: () -> T, attempts: number): (boolean, T?)
	for i = 1, attempts do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(("[Tutorial] DataStore attempt %d/%d failed: %s"):format(i, attempts, tostring(result)))
		if i < attempts then
			task.wait(i * 2)
		end
	end
	return false, nil
end

local function load(player: Player)
	local done = false
	if store and not (Config.AlwaysShowInStudio and RunService:IsStudio()) then
		local s = store :: DataStore
		local ok, value = withRetry(function()
			return s:GetAsync(keyFor(player))
		end, 3)
		-- If loading fails we show the tutorial (it's skippable) rather than
		-- risk hiding it from a brand-new player.
		done = ok and value == true
	end
	if player.Parent == nil then
		return
	end
	completed[player] = done
	player:SetAttribute("TutorialDone", done)
	player:SetAttribute("TutorialLoaded", true)
end

local function markCompleted(player: Player, skipped: boolean)
	if completed[player] then
		return
	end
	completed[player] = true
	player:SetAttribute("TutorialDone", true)

	if store then
		local s = store :: DataStore
		task.spawn(withRetry, function()
			s:SetAsync(keyFor(player), true)
		end, 3)
	end

	local callback = TutorialService.OnCompleted
	if callback then
		task.spawn(callback, player, skipped)
	end
end

remote.OnServerEvent:Connect(function(player: Player, action: unknown)
	-- Simple rate limit: one request per second per player.
	local now = os.clock()
	if lastRequest[player] and now - lastRequest[player] < 1 then
		return
	end
	lastRequest[player] = now

	if action == "Complete" then
		markCompleted(player, false)
	elseif action == "Skip" then
		markCompleted(player, true)
	end
end)

Players.PlayerAdded:Connect(load)
for _, player in Players:GetPlayers() do
	task.spawn(load, player)
end

Players.PlayerRemoving:Connect(function(player)
	completed[player] = nil
	lastRequest[player] = nil
end)

function TutorialService.HasCompleted(player: Player): boolean
	return completed[player] == true
end

function TutorialService.NotifyLaunched(player: Player)
	remote:FireClient(player, "Launched")
end

function TutorialService.NotifySplash(player: Player, coins: number?)
	remote:FireClient(player, "Splash", coins)
end

-- Shows the tutorial again (does not undo the one-time OnCompleted reward).
function TutorialService.Restart(player: Player)
	remote:FireClient(player, "Restart")
end

return TutorialService
