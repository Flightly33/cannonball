-- Egg hatching system tests. Run from the repo root:  lune run tests/eggs.luau
local fs = require("@lune/fs")
local H = require("./harness")
local roblox = H.roblox
local test = H.test
local V3, CF = roblox.Vector3.new, roblox.CFrame.new

-- 1. Everything compiles ----------------------------------------------------
for _, dir in { "src/shared/Eggs", "src/client/Eggs", "src/server/Eggs" } do
	for _, file in fs.readDir(dir) do
		test("compiles " .. dir .. "/" .. file, function() H.compile(dir .. "/" .. file) end)
	end
end

local Config = H.load("src/shared/Eggs/EggConfig.luau")
local EggUtil = H.load("src/shared/Eggs/EggUtil.luau")
local EggModels = H.load("src/shared/Eggs/EggModels.luau")

-- 2. Config & drop chances ------------------------------------------------------
test("config validates", function()
	local problems = EggUtil.Validate()
	assert(#problems == 0, table.concat(problems, "; "))
end)

test("chance text formatting", function()
	local cases = {
		{ 0.0001, "1 in 10,000" }, { 0.001, "1 in 1,000" }, { 0.01, "1 in 100" }, { 0.04, "1 in 25" },
		{ 0.2, "1 in 5" }, { 0.55, "1 in 1.8" }, { 0.5, "1 in 2" }, { 1 / 2000, "1 in 2,000" },
	}
	for _, c in cases do
		local got = EggUtil.ChanceText(c[1])
		assert(got == c[2], ("ChanceText(%s) = %q, want %q"):format(c[1], got, c[2]))
	end
	assert(EggUtil.Commas(1234567) == "1,234,567" and EggUtil.Commas(123456) == "123,456" and EggUtil.Commas(999) == "999")
end)

test("chances come from the real drop table and sum to 1", function()
	for eggId, egg in Config.Eggs do
		local sum = 0
		for _, drop in egg.Drops do sum += EggUtil.GetChance(eggId, drop.Pet) end
		assert(math.abs(sum - 1) < 1e-9, eggId .. " chances sum to " .. sum)
	end
	assert(EggUtil.ChanceText(EggUtil.GetChance("GalaxyEgg", "RainbowJellyfish")) == "1 in 2,000")
	assert(EggUtil.ChanceText(EggUtil.GetChance("TropicalEgg", "MiniWhale")) == "1 in 10,000")
	assert(EggUtil.ChanceText(EggUtil.GetChance("SplashEgg", "GoldenDuck")) == "1 in 1,000")
	assert(EggUtil.GetChance("SplashEgg", "RainbowJellyfish") == 0, "pet not in egg should be 0")
end)

test("weighted roll matches configured odds (200k rolls)", function()
	local rng = H.env.Random.new(12345)
	local counts, N = {}, 200000
	for _ = 1, N do
		local pet = EggUtil.PickPet("SplashEgg", rng)
		counts[pet] = (counts[pet] or 0) + 1
	end
	for _, drop in Config.Eggs.SplashEgg.Drops do
		local p = EggUtil.GetChance("SplashEgg", drop.Pet)
		local expected = N * p
		local sigma = math.sqrt(N * p * (1 - p))
		local got = counts[drop.Pet] or 0
		assert(math.abs(got - expected) < 4 * sigma + 1, ("%s: got %d, expected %.0f"):format(drop.Pet, got, expected))
	end
end)

test("rarity suspense times follow the design bands", function()
	local bands = { Common = { 1, 2 }, Uncommon = { 1, 2 }, Rare = { 2, 3 }, Epic = { 2, 3 },
		Legendary = { 3, 4 }, Mythic = { 3, 4 }, Secret = { 5, 6 } }
	for name, band in bands do
		local s = Config.Rarities[name].SuspenseTime
		assert(s >= band[1] and s <= band[2], name .. " suspense " .. s)
	end
	local prev = 0
	for _, name in { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret" } do
		local tl = EggUtil.Timeline(name)
		assert(tl.release < tl.land and tl.land < tl.suspenseEnd and tl.suspenseEnd < tl.riseEnd
			and tl.riseEnd < tl.burstEnd and tl.burstEnd < tl.revealEnd, name .. " timeline out of order")
		assert(tl.revealEnd > prev, "rarer pets should take longer")
		prev = tl.revealEnd
		print(("      %-9s open->pet %.1fs, name shown until %.1fs"):format(name, tl.burstEnd, tl.revealEnd))
	end
end)

-- 3. Save data sanitising --------------------------------------------------------
-- (Adapter needs DataStoreService etc.; load it with extra stubs.)
local store = {}

local Adapter
test("data adapter loads", function()
	local env = H.env
	local origGame = env.game
	local services = {}
	env.game = {
		GetService = function(_, name)
			if name == "DataStoreService" then
				return { GetDataStore = function() return {
					GetAsync = function(_, k) return store[k] end,
					UpdateAsync = function(_, k, fn) store[k] = fn(store[k]) end,
				} end }
			elseif name == "Players" then return H.Players
			elseif name == "RunService" then return H.RunService
			elseif name == "ReplicatedStorage" then
				return { WaitForChild = function() return H.folderProxy("src/shared/Eggs/") end }
			end
			error("no stub " .. name)
		end,
		BindToClose = function() end,
	}
	Adapter = H.load("src/server/Eggs/EggDataAdapter.luau")
	env.game = origGame
	assert(Adapter.Sanitize)
end)

test("sanitize drops invalid/tampered save data", function()
	local data = Adapter.Sanitize({
		Eggs = { SplashEgg = 3, FakeEgg = 99, GalaxyEgg = -2, TropicalEgg = "lots" },
		Pets = { p1 = { Id = "RubberDuck", Egg = "SplashEgg", T = 5 }, p2 = { Id = "NotAPet" }, p3 = "junk",
			p4 = { Id = "Shark" }, p5 = { Id = "Turtle" }, p6 = { Id = "Penguin" } },
		Equipped = { "p1", "p2", "p1", "p4", "p5", "p6" },
		CarriedEgg = "GalaxyEgg",
		NextUid = 7.9,
	})
	assert(data.Eggs.SplashEgg == 3 and data.Eggs.FakeEgg == nil and data.Eggs.GalaxyEgg == nil and data.Eggs.TropicalEgg == nil)
	assert(data.Pets.p1 and not data.Pets.p2 and not data.Pets.p3)
	assert(#data.Equipped == Config.MaxEquippedPets, "equipped should be capped, got " .. #data.Equipped)
	assert(data.Equipped[1] == "p1" and not table.find(data.Equipped, "p2"), "invalid/duplicate equips removed")
	assert(data.CarriedEgg == nil, "can't carry an egg you don't own")
	assert(data.NextUid == 7)
	local blank = Adapter.Sanitize(nil)
	assert(next(blank.Eggs) == nil and blank.NextUid == 1)
end)

-- 4. Models -------------------------------------------------------------------
test("every pet builds with a PrimaryPart and non-colliding anchored parts", function()
	for petId in Config.Pets do
		local m = EggModels.BuildPet(petId)
		assert(m.PrimaryPart, petId .. " has no PrimaryPart")
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") then
				assert(d.Anchored and not d.CanCollide and not d.CanQuery, petId .. "." .. d.Name .. " is collidable")
			end
		end
	end
end)

test("eggs build deterministically with hidden cracks on the shell surface", function()
	for eggId in Config.Eggs do
		local a = EggModels.BuildEgg(eggId, H.env.Random.new(42), 24)
		local b = EggModels.BuildEgg(eggId, H.env.Random.new(42), 24)
		assert(#a.cracks == 48, "expected 48 crack segments")
		for i, crack in a.cracks do
			assert(crack.Transparency == 1, "cracks start hidden")
			assert((crack.CFrame.Position - b.cracks[i].CFrame.Position).Magnitude < 1e-6, "same seed must build the same egg")
		end
		-- First segment of each crack sits on the ellipsoid (x/1.2)^2+(y/1.5)^2+(z/1.2)^2 ~ 1
		for i = 1, #a.cracks, 2 do
			local p = a.cracks[i].CFrame.Position
			local r = (p.X / 1.2) ^ 2 + (p.Y / 1.5) ^ 2 + (p.Z / 1.2) ^ 2
			assert(r > 0.9 and r < 1.15, "crack off the shell surface: " .. r)
		end
	end
end)

-- 5. Full hatch animation, frame by frame, for every rarity ----------------------
local owner = H.addPlayer(1, "Thrower", "R15")
local watcher = H.addPlayer(2, "Watcher", "R6")
H.setLocalPlayer(watcher)
local HatchAnimator = H.load("src/client/Eggs/HatchAnimator.luau")
local EggClientAPI = H.load("src/shared/Eggs/EggClientAPI.luau")

local revealed = {}
EggClientAPI.PetRevealed:Connect(function(uid, petId, cf, ownerId)
	table.insert(revealed, { uid = uid, petId = petId, cf = cf, owner = ownerId })
end)
local announcements = {}
HatchAnimator.Announce = function(msg) table.insert(announcements, msg) end

local function runHatch(id, petId, eggId, startTime)
	local info = { id = id, owner = 1, egg = eggId, pet = petId, uid = "p" .. id,
		chance = EggUtil.GetChance(eggId, petId), land = V3(0, 0, -8), start = startTime, seed = 1000 + id }
	H.setServerTime(startTime)
	HatchAnimator.Play(info)
	assert(EggClientAPI.IsPending(1, info.uid), "pet should be pending during the reveal")
	local tl = EggUtil.Timeline(EggUtil.RarityOf(petId).Name)
	local t, dt = 0, 1 / 60
	local sawBillboard = false
	while t < tl.revealEnd + 0.5 do
		t += dt
		H.setServerTime(startTime + t)
		H.RunService.PreRender:Fire(dt)
		H.RunService.PreSimulation:Fire(dt)
		local folder = H.workspace:FindFirstChild("Hatch_" .. id)
		if folder and folder:FindFirstChild("PetReveal") then
			sawBillboard = true
			local bb = folder.PetReveal
			local texts = {}
			for _, d in bb:GetDescendants() do if d:IsA("TextLabel") then table.insert(texts, d.Text) end end
			assert(table.find(texts, Config.Pets[petId].Name), "pet name missing from billboard")
			assert(table.find(texts, EggUtil.ChanceText(info.chance)), "drop chance missing from billboard")
		end
	end
	H.flushTweens()
	assert(sawBillboard, "billboard never appeared")
	assert(not EggClientAPI.IsPending(1, info.uid), "pet still pending after reveal")
	local last = revealed[#revealed]
	assert(last and last.uid == info.uid and last.petId == petId, "PetRevealed not fired")
end

local id = 0
for rarityName in Config.Rarities do
	local petId
	for pid, pet in Config.Pets do if pet.Rarity == rarityName then petId = pid break end end
	local eggId
	for eid, egg in Config.Eggs do
		for _, d in egg.Drops do if d.Pet == petId then eggId = eid end end
	end
	test("hatch animation runs start to finish: " .. rarityName .. " (" .. petId .. ")", function()
		id += 1
		runHatch(id, petId, eggId, id * 100)
	end)
end

test("secret hatch announces to nearby players", function()
	assert(#announcements >= 1, "no announcement")
	local found = false
	for _, msg in announcements do
		if msg:find("SECRET", 1, true) and msg:find("1 in 2,000", 1, true) then found = true end
	end
	assert(found, "secret announcement text wrong: " .. table.concat(announcements, " | "))
end)

test("late joiner mid-hatch still sees the correct phase (no crash)", function()
	id += 1
	local info = { id = id, owner = 1, egg = "SplashEgg", pet = "Turtle", uid = "late", chance = 0.12,
		land = V3(0, 0, -8), start = 5000, seed = 7 }
	H.setServerTime(5000 + 3.0) -- joined 3s in, during the shaking
	HatchAnimator.Play(info)
	for _ = 1, 400 do
		H.setServerTime(H.env.__serverNow() + 1 / 60)
		H.RunService.PreRender:Fire(1 / 60)
	end
	assert(not EggClientAPI.IsPending(1, "late"))
end)

test("far-away hatches are skipped but the pet is still released", function()
	id += 1
	local info = { id = id, owner = 1, egg = "SplashEgg", pet = "RubberDuck", uid = "far", chance = 0.55,
		land = V3(5000, 0, 5000), start = 9000, seed = 9 }
	H.setServerTime(9000)
	local delayed
	H.env.task.delay = function(_, fn) delayed = fn end
	HatchAnimator.Play(info)
	assert(H.workspace:FindFirstChild("Hatch_" .. id) == nil, "should not build visuals far away")
	assert(delayed, "release should be scheduled")
	delayed()
	assert(not EggClientAPI.IsPending(1, "far"))
	H.env.task.delay = function() end
end)

-- 6. Throw animation on both rigs -------------------------------------------------
local ThrowAnimator = H.load("src/client/Eggs/ThrowAnimator.luau")
test("throw animation swings the arm overhead then forward on R15 and R6, then resets", function()
	for _, p in { owner, watcher } do
		local character = p.Character
		local start = 20000
		H.setServerTime(start)
		ThrowAnimator.Play(character, start)
		local shoulder = character:FindFirstChild("RightShoulder", true) or character:FindFirstChild("Right Shoulder", true)
		local rot = shoulder.C0 - shoulder.C0.Position
		local highest, lowestForward = -1, 1
		for frame = 1, 60 do
			H.setServerTime(start + frame / 60)
			H.RunService.PreSimulation:Fire(1 / 60)
			-- Where does the (downward-hanging) arm point, in body space?
			local body = rot * shoulder.Transform * rot:Inverse()
			local arm = body:VectorToWorldSpace(roblox.Vector3.new(0, -1, 0))
			highest = math.max(highest, arm.Y)
			if arm.Y < 0.2 then lowestForward = math.min(lowestForward, arm.Z) end
		end
		assert(highest > 0.85, character.Name .. ": arm never raised overhead (max up " .. highest .. ")")
		assert(lowestForward < -0.5, character.Name .. ": arm never swung forward (min z " .. lowestForward .. ")")
		local final = shoulder.Transform
		assert((final.Position).Magnitude < 1e-6 and final.LookVector:Dot(roblox.Vector3.new(0, 0, -1)) > 0.999,
			character.Name .. ": shoulder not reset after the throw")
		assert(ThrowAnimator.GripCFrame(character), "no grip on " .. character.Name)
	end
end)

-- 7. Inventory UI builds every tab ---------------------------------------------
test("inventory UI renders Eggs, Pets and Shop tabs", function()
	H.setLocalPlayer(owner)
	local EggUI = H.load("src/client/Eggs/EggUI.luau")
	local ui = EggUI.new({ Open = function() end, Carry = function() end, Equip = function() end, Buy = function() end })
	local gui = owner.PlayerGui:FindFirstChild("EggGui")
	assert(gui, "no EggGui")
	ui.SetInventory({
		Eggs = { SplashEgg = 2, GalaxyEgg = 1 },
		Pets = { p1 = { Id = "RubberDuck", Egg = "SplashEgg", T = 0 }, p2 = { Id = "RainbowJellyfish", Egg = "GalaxyEgg", T = 0 } },
		Equipped = { "p2" }, CarriedEgg = "SplashEgg", Coins = 12345,
	})
	ui.OpenTab("Eggs")
	ui.SelectEgg("SplashEgg")
	local content = gui.Panel:FindFirstChildOfClass("ScrollingFrame")
	local function cards() local n = 0 for _, c in content:GetChildren() do if c:IsA("GuiObject") then n += 1 end end return n end
	assert(cards() == 2, "expected 2 egg cards, got " .. cards())
	ui.OpenTab("Pets")
	assert(cards() == 2, "expected 2 pet cards")
	ui.OpenTab("Shop")
	local count = 0
	for _ in Config.Eggs do count += 1 end
	assert(cards() == count, "expected a shop card per egg")
	-- Shop lists the real drop chance text.
	local found = false
	for _, d in content:GetDescendants() do
		if d:IsA("TextLabel") and d.Text:find("Rainbow Jellyfish  1 in 2,000", 1, true) then found = true end
	end
	assert(found, "shop doesn't show the Rainbow Jellyfish drop chance")
	ui.Toast("hello")
	ui.SetInventory({ Eggs = {}, Pets = {}, Equipped = {}, Coins = 0 })
	ui.OpenTab("Eggs")
	assert(cards() == 1, "empty state should show a single 'visit the shop' button")
end)

H.done()
