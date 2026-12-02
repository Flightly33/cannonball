-- Server-side egg security & data tests. Run:  lune run tests/server_eggs.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local H = require("./harness")
local roblox = H.roblox
local Instance = roblox.Instance
local test = H.test

---------------------------------------------------------------------------
-- Extra stubs for server code
---------------------------------------------------------------------------
local store, saves = {}, 0
local clock = 1000
local remotesByName = {}
local fired = {}

local env = H.env
env.os = setmetatable({ clock = function() return clock end }, { __index = os })
env.RaycastParams = { new = function() return {} end }
env.__raycast = function(_origin, _dir) return { Position = roblox.Vector3.new(0, 0, -7) } end
env.__remote = function(kind)
	local r = { kind = kind }
	r.OnServerEvent = H.signal()
	function r:FireClient(_, ...) table.insert(fired, { r.Name, ... }) end
	function r:FireAllClients(...) table.insert(fired, { r.Name, ... }) end
	return setmetatable(r, { __newindex = function(t, k, v)
		if k == "Name" then remotesByName[v] = t end
		rawset(t, k, v)
	end })
end
env.game = {
	GetService = function(_, name)
		if name == "DataStoreService" then
			return { GetDataStore = function() return {
				GetAsync = function(_, k) return store[k] end,
				UpdateAsync = function(_, k, fn) saves += 1; store[k] = fn(store[k]) end,
			} end }
		elseif name == "Players" then return H.Players
		elseif name == "RunService" then return H.RunService
		elseif name == "ReplicatedStorage" then
			return { WaitForChild = function() return H.folderProxy("src/shared/Eggs/") end, FindFirstChild = function() return nil end }
		end
		error("no stub " .. name)
	end,
	BindToClose = function() end,
}

-- Load EggService with server-specific source rewrites.
local function loadServer(path)
	local src = fs.readFile(path)
	src = src:gsub('local r = Instance%.new%("RemoteFunction"%)', 'local r = __remote("RemoteFunction")')
	src = src:gsub('local r = Instance%.new%("RemoteEvent"%)', 'local r = __remote("RemoteEvent")')
	src = src:gsub("remotes%.Parent = EggsFolder", "-- (parenting skipped in tests)")
	src = src:gsub("r%.Parent = remotes", "-- (parenting skipped in tests)")
	src = src:gsub("workspace:Raycast%(", "__raycast(")
	src = src:gsub("workspace:GetServerTimeNow%(%)", "__serverNow()")
	src = src:gsub('Instance%.new%("BindableEvent"%)', "__bindable()")
	for _, name in { "ScaleTo", "PivotTo" } do
		src = src:gsub("([%w_]+):" .. name .. "%(", '__shim("' .. name .. '", %1, ')
	end
	local e = table.clone(env)
	e.script = { Parent = H.folderProxy("src/server/Eggs/") }
	e.require = function(m) return H.load(m.__path) end
	return luau.load(luau.compile(src), { debugName = path, environment = e })()
end

-- Player with a character, Humanoid, and 2000 coins.
local player = H.addPlayer(10, "Buyer", "R15")
local humanoid = Instance.new("Humanoid")
humanoid.Health = 100
humanoid.Parent = player.Character
local stats = Instance.new("Folder")
stats.Name = "leaderstats"
local coins = Instance.new("IntValue")
coins.Name = "Coins"
coins.Value = 2000
coins.Parent = stats
player.leaderstats = stats

local EggService = loadServer("src/server/Eggs/EggService.luau")
local Adapter = H.load("src/server/Eggs/EggDataAdapter.luau")
local Buy = remotesByName.BuyEgg.OnServerInvoke
local Open = remotesByName.OpenEgg.OnServerInvoke
local Equip = remotesByName.EquipPet.OnServerInvoke

-- Simulate the player joining (load runs synchronously with these stubs).
env.task.spawn = function(fn, ...) fn(...) end
H.Players.PlayerAdded:Fire(player)

test("player data loads on join", function()
	assert(Adapter.Get(player), "data not loaded")
	assert(player:GetAttribute("EggDataLoaded") == true)
end)

test("buying rejects bad requests and missing coins", function()
	assert(not Buy(player, "FakeEgg", 1).ok, "unknown egg accepted")
	clock += 1
	assert(not Buy(player, "SplashEgg", 7).ok, "non-configured amount accepted")
	clock += 1
	assert(not Buy(player, 123, "x").ok, "bad types accepted")
	clock += 1
	assert(not Buy(player, "GalaxyEgg", 1).ok, "bought without enough coins")
	assert(coins.Value == 2000, "coins changed on failed purchase")
end)

test("buying deducts coins, adds eggs and saves", function()
	clock += 1
	local before = saves
	local r = Buy(player, "SplashEgg", 3)
	assert(r.ok, tostring(r.err))
	assert(coins.Value == 500, "coins = " .. coins.Value)
	assert(Adapter.Get(player).Eggs.SplashEgg == 3)
	assert(saves > before, "purchase was not saved")
end)

test("buying is rate limited", function()
	local r = Buy(player, "SplashEgg", 1) -- same clock tick as the last purchase
	assert(not r.ok and r.err == "Slow down!")
end)

test("can't open an egg you don't own", function()
	clock += 5
	local r = Open(player, "GalaxyEgg")
	assert(not r.ok and r.err:find("own"), tostring(r.err))
end)

local firstUid
test("opening commits the pet and saves BEFORE the animation", function()
	clock += 5
	local before = saves
	table.clear(fired)
	local r = Open(player, "SplashEgg")
	assert(r.ok, tostring(r.err))
	firstUid = r.uid
	local data = Adapter.Get(player)
	assert(data.Eggs.SplashEgg == 2, "egg not consumed")
	assert(data.Pets[r.uid] and data.Pets[r.uid].Id == r.pet, "pet not added")
	assert(saves > before, "hatch not saved immediately")
	local hatch
	for _, f in fired do if f[1] == "HatchStart" then hatch = f[2] end end
	assert(hatch, "HatchStart not broadcast")
	assert(hatch.pet == r.pet and hatch.uid == r.uid and hatch.owner == 10)
	local EggUtil = H.load("src/shared/Eggs/EggUtil.luau")
	assert(hatch.chance == EggUtil.GetChance("SplashEgg", r.pet), "chance doesn't match drop table")
	assert(typeof(hatch.land) == "Vector3")
	assert(player:GetAttribute("Hatching") == true)
	assert((player:GetAttribute("EquippedPets") or ""):find(r.uid .. "=", 1, true), "new pet not auto-equipped")
end)

test("can't open another egg while one is hatching", function()
	clock += 1.0 -- past the cooldown, but the hatch is still playing
	local r = Open(player, "SplashEgg")
	assert(not r.ok and r.err:find("hatching"), tostring(r.err))
end)

test("can open again once the egg has burst", function()
	clock += 20
	local r = Open(player, "SplashEgg")
	assert(r.ok, tostring(r.err))
end)

test("dead players can't open eggs", function()
	clock += 20
	humanoid.Health = 0
	local r = Open(player, "SplashEgg")
	assert(not r.ok, "opened while dead")
	assert(Adapter.Get(player).Eggs.SplashEgg == 1, "egg consumed on failed open")
	humanoid.Health = 100
end)

test("client-suggested throw targets are clamped/validated", function()
	clock += 20
	local r = Open(player, "SplashEgg", roblox.Vector3.new(0 / 0, 0, 0)) -- NaN
	assert(r.ok, "NaN target should fall back safely: " .. tostring(r.err))
end)

test("equip cap and unequip", function()
	local data = Adapter.Get(player)
	for i = 1, 4 do
		data.Pets["x" .. i] = { Id = "RubberDuck", Egg = "SplashEgg", T = 0 }
	end
	table.clear(data.Equipped)
	local okCount = 0
	for i = 1, 4 do
		clock += 1
		if Equip(player, "x" .. i, true).ok then okCount += 1 end
	end
	assert(okCount == 3, "equipped " .. okCount .. " (cap is 3)")
	clock += 1
	assert(Equip(player, "x1", false).ok)
	assert(#data.Equipped == 2)
	clock += 1
	assert(not Equip(player, "doesnotexist", true).ok, "equipped a pet the player doesn't own")
end)

test("GetCoinBonus sums equipped pets", function()
	local bonus = EggService.GetCoinBonus(player)
	assert(math.abs(bonus - 0.10) < 1e-9, "bonus " .. bonus)
end)

test("leaving saves and releases data", function()
	local before = saves
	H.Players.PlayerRemoving:Fire(player)
	assert(saves > before, "not saved on leave")
	assert(Adapter.Get(player) == nil)
	local saved = store["u_10"]
	assert(saved and saved.Pets[firstUid], "first hatched pet missing from the save")
end)

H.done()
