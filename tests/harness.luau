-- Test harness: loads game modules under Lune with stubbed engine services.
-- Instances are real (Lune's roblox library validates class/property names and
-- value types against Roblox's reflection database); engine-only methods Lune
-- lacks (PivotTo, ScaleTo, Emit, Play...) are shimmed in plain Luau.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local Harness = {}
Harness.roblox = roblox
local Instance = roblox.Instance
local CFrame = roblox.CFrame
local Vector3 = roblox.Vector3

---------------------------------------------------------------------------
-- Signals / services
---------------------------------------------------------------------------
function Harness.signal()
	local handlers = {}
	local sig = {}
	function sig:Connect(fn)
		table.insert(handlers, fn)
		return { Disconnect = function() local i = table.find(handlers, fn); if i then table.remove(handlers, i) end end }
	end
	function sig:Once(fn) return sig:Connect(fn) end
	function sig:Wait() end
	function sig:Fire(...) for _, h in table.clone(handlers) do h(...) end end
	sig.handlers = handlers
	return sig
end

local tweens = {}
Harness.TweenService = {
	Create = function(_, inst, _info, props)
		local completed = Harness.signal()
		return {
			Play = function()
				for k, v in props do inst[k] = v end -- validates + applies instantly
				table.insert(tweens, completed)
			end,
			Cancel = function() end,
			Completed = completed,
		}
	end,
}
function Harness.flushTweens()
	local list = table.clone(tweens)
	table.clear(tweens)
	for _, c in list do c:Fire(roblox.Enum.PlaybackState.Completed) end
end

Harness.RunService = {
	PreRender = Harness.signal(), PreSimulation = Harness.signal(), Heartbeat = Harness.signal(),
	IsStudio = function() return true end,
	BindToRenderStep = function() end, UnbindFromRenderStep = function() end,
}
Harness.Debris = { AddItem = function() end }
Harness.CollectionService = { GetTagged = function() return {} end }
Harness.GuiService = { SelectedObject = nil, IsTenFootInterface = function() return false end }
Harness.UserInputService = { InputBegan = Harness.signal(), TouchEnabled = false }

local workspaceInst = Instance.new("Workspace")
local camera = Instance.new("Camera")
camera.CFrame = CFrame.new(0, 10, 30)
camera.Parent = workspaceInst
workspaceInst.CurrentCamera = camera
local serverTime = 0
Harness.workspace = workspaceInst
Harness.workspaceInstance = workspaceInst
function Harness.setServerTime(t) serverTime = t end

-- Fake players. Harness.addPlayer builds a minimal R15-style character.
local players = {}
local localPlayer
local function makePlayer(userId, name)
	local attrs, attrSignals = {}, {}
	local p = {
		UserId = userId, Name = name, DisplayName = name, Character = nil, Parent = "Players",
		PlayerGui = Instance.new("PlayerGui"), CharacterAdded = Harness.signal(),
	}
	function p:GetAttribute(k) return attrs[k] end
	function p:SetAttribute(k, v)
		attrs[k] = v
		if attrSignals[k] then attrSignals[k]:Fire() end
	end
	function p:GetAttributeChangedSignal(k)
		attrSignals[k] = attrSignals[k] or Harness.signal()
		return attrSignals[k]
	end
	function p:WaitForChild(n) return p[n] end
	function p:FindFirstChild(n) return p[n] end
	function p:FindFirstChildOfClass(c) if c == "PlayerGui" then return p.PlayerGui end return nil end
	return p
end
function Harness.addPlayer(userId, name, rig)
	local p = makePlayer(userId, name)
	local character = Instance.new("Model")
	character.Name = name
	local root = Instance.new("Part"); root.Name = "HumanoidRootPart"; root.CFrame = CFrame.new(0, 3, 0); root.Parent = character
	if rig == "R6" then
		local torso = Instance.new("Part"); torso.Name = "Torso"; torso.Parent = character
		local arm = Instance.new("Part"); arm.Name = "Right Arm"; arm.Parent = character
		local m = Instance.new("Motor6D"); m.Name = "Right Shoulder"
		m.C0 = CFrame.new(1, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0)
		m.Part0 = torso; m.Part1 = arm; m.Transform = CFrame.new(); m.Parent = torso
	else
		local upper = Instance.new("Part"); upper.Name = "RightUpperArm"; upper.Parent = character
		local m = Instance.new("Motor6D"); m.Name = "RightShoulder"; m.C0 = CFrame.new(1, 0.5, 0); m.Transform = CFrame.new(); m.Parent = upper
		local lower = Instance.new("Part"); lower.Name = "RightLowerArm"; lower.Parent = character
		local e = Instance.new("Motor6D"); e.Name = "RightElbow"; e.Transform = CFrame.new(); e.Parent = lower
		local hand = Instance.new("Part"); hand.Name = "RightHand"; hand.CFrame = CFrame.new(1.5, 2.5, 0); hand.Parent = character
	end
	character.Parent = workspaceInst
	p.Character = character
	players[userId] = p
	return p
end
function Harness.setLocalPlayer(p) localPlayer = p end
Harness.Players = setmetatable({
	GetPlayerByUserId = function(_, id) return players[id] end,
	GetPlayers = function() local l = {} for _, p in players do table.insert(l, p) end return l end,
	PlayerAdded = Harness.signal(), PlayerRemoving = Harness.signal(),
}, { __index = function(_, k) if k == "LocalPlayer" then return localPlayer end return nil end })

---------------------------------------------------------------------------
-- Shims for engine methods Lune doesn't implement
---------------------------------------------------------------------------
local scales = setmetatable({}, { __mode = "k" })

local function parts(model)
	local list = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then table.insert(list, d) end
	end
	return list
end
local function pivotOf(model)
	if model.PrimaryPart then return model.PrimaryPart.CFrame end
	local p = model:FindFirstChildWhichIsA("BasePart", true)
	return p and p.CFrame or CFrame.new()
end

local Shims = {}
function Shims.GetPivot(model) return pivotOf(model) end
function Shims.PivotTo(model, cf)
	assert(typeof(cf) == "CFrame", "PivotTo expects a CFrame, got " .. typeof(cf))
	local delta = cf * pivotOf(model):Inverse()
	for _, p in parts(model) do p.CFrame = delta * p.CFrame end
end
function Shims.ScaleTo(model, s)
	assert(type(s) == "number" and s > 0, "ScaleTo expects a positive number, got " .. tostring(s))
	local current = scales[model] or 1
	local factor = s / current
	local pivot = pivotOf(model)
	for _, p in parts(model) do
		local rel = pivot:ToObjectSpace(p.CFrame)
		p.Size = p.Size * factor
		p.CFrame = pivot * (CFrame.new(rel.Position * factor) * (rel - rel.Position))
	end
	scales[model] = s
end
function Shims.GetScale(model) return scales[model] or 1 end
function Shims.GetExtentsSize(model)
	local pivot = pivotOf(model)
	local minV, maxV = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, p in parts(model) do
		local rel = pivot:PointToObjectSpace(p.CFrame.Position)
		minV = minV:Min(rel - p.Size / 2); maxV = maxV:Max(rel + p.Size / 2)
	end
	return maxV - minV
end
function Shims.GetBoundingBox(model) return pivotOf(model), Shims.GetExtentsSize(model) end
function Shims.Emit(emitter, n) assert(emitter:IsA("ParticleEmitter")); assert(type(n) == "number") end
function Shims.Play(obj) end
function Shims.Stop(obj) end
Harness.Shims = Shims

local function callShim(name, obj, ...)
	if type(obj) == "table" then -- stub tables implement their own methods
		return obj[name](obj, ...)
	end
	return Shims[name](obj, ...)
end

---------------------------------------------------------------------------
-- Module loader
---------------------------------------------------------------------------
local cache = {}
local ROOTS = {
	["src/shared/Eggs/"] = true, ["src/client/Eggs/"] = true, ["src/server/Eggs/"] = true,
	["src/shared/Tutorial/"] = true,
}

local function folderProxy(dir)
	local proxy = {}
	function proxy:WaitForChild(name) return proxy:FindFirstChild(name) or error("no module " .. dir .. name) end
	function proxy:FindFirstChild(name)
		if fs.isFile(dir .. name .. ".luau") then
			return { __path = dir .. name .. ".luau", IsA = function(_, c) return c == "ModuleScript" end }
		end
		if name == "Remotes" then return Harness.remotes end
		return nil
	end
	return proxy
end
Harness.folderProxy = folderProxy

-- Remote stubs (FireServer/InvokeServer recorded).
Harness.sent = {}
local function remote(name)
	return {
		Name = name, OnClientEvent = Harness.signal(),
		FireServer = function(_, ...) table.insert(Harness.sent, { name, ... }) end,
		InvokeServer = function(_, ...) table.insert(Harness.sent, { name, ... }); return { ok = true } end,
	}
end
Harness.remotes = setmetatable({}, { __index = function(t, k)
	if k == "WaitForChild" or k == "FindFirstChild" then return function(_, n) return t[n] end end
	local r = remote(k); rawset(t, k, r); return r
end })

-- Real Instances placed here are returned by ReplicatedStorage:FindFirstChild (e.g. VFXTextures).
Harness.rsChildren = {}
local ReplicatedStorage = {
	WaitForChild = function(_, name)
		if name == "Eggs" then return folderProxy("src/shared/Eggs/") end
		if name == "Tutorial" then return folderProxy("src/shared/Tutorial/") end
		if name == "VFX" then return folderProxy("src/shared/VFX/") end
		error("ReplicatedStorage has no " .. name)
	end,
	FindFirstChild = function(_, name)
		if name == "VFX" and Harness.vfxEnabled then
			local proxy = folderProxy("src/shared/VFX/")
			proxy.IsA = function() return true end
			return proxy
		end
		return Harness.rsChildren[name]
	end,
}

local services = {
	TweenService = Harness.TweenService, RunService = Harness.RunService, Debris = Harness.Debris,
	CollectionService = Harness.CollectionService, GuiService = Harness.GuiService,
	UserInputService = Harness.UserInputService, Players = Harness.Players, ReplicatedStorage = ReplicatedStorage,
}
local game = { GetService = function(_, name) return services[name] or error("no stub for service " .. name) end }

local baseEnv = {
	game = game, workspace = Harness.workspace, print = print, error = error, assert = assert, warn = print,
	pcall = pcall, type = type, typeof = typeof, tostring = tostring, tonumber = tonumber, select = select,
	pairs = pairs, ipairs = ipairs, next = next, setmetatable = setmetatable, getmetatable = getmetatable,
	math = math, string = string, table = table, os = os,
	task = { delay = function() end, spawn = function() end, wait = function() end, defer = function() end },
	__shim = callShim,
	__serverNow = function() return serverTime end,
	__bindable = function()
		local sig = Harness.signal()
		return { Event = sig, Fire = function(_, ...) sig:Fire(...) end }
	end,
	__noConnect = function() return { Disconnect = function() end } end,
}
for k, v in roblox :: any do baseEnv[k] = v end
baseEnv.TweenInfo = { new = function(t, style, dir, repeats, reverses, delay)
	assert(type(t) == "number", "TweenInfo time must be a number")
	assert(style == nil or tostring(style):find("EasingStyle"), "bad EasingStyle " .. tostring(style))
	assert(dir == nil or tostring(dir):find("EasingDirection"), "bad EasingDirection " .. tostring(dir))
	return { Time = t, RepeatCount = repeats, Reverses = reverses, DelayTime = delay }
end }
baseEnv.Random = { new = function(seed)
	local state = (seed or os.time()) % 2147483647
	if state <= 0 then state += 2147483646 end
	local function nextRaw() state = (state * 16807) % 2147483647; return state / 2147483647 end
	return {
		NextNumber = function(_, a, b) local r = nextRaw(); if a then return a + (b - a) * r end return r end,
		NextInteger = function(_, a, b) return math.floor(a + (b - a + 1) * nextRaw()) end,
	}
end }
Harness.env = baseEnv

local SHIMMED = { "PivotTo", "GetPivot", "ScaleTo", "GetExtentsSize", "GetBoundingBox", "Emit", "Play", "Stop" }
local EXPR = "([%w_][%w_%.%[%]]*)"

local function transform(source)
	source = source:gsub("workspace:GetServerTimeNow%(%)", "__serverNow()")
	source = source:gsub('Instance%.new%("BindableEvent"%)', "__bindable()")
	-- Lune instances have no events: `x.SomeEvent:Connect(` -> no-op.
	-- (Stub objects like player/signals keep their real :Connect.)
	source = source:gsub(EXPR .. "%.(%u%w*):Connect%(", function(expr, event)
		if expr:match("^Harness") or event == "OnClientEvent" or expr:match("API$") or expr:match("^EggClientAPI")
			or expr == "UserInputService" or expr == "RunService" or expr == "Players" then
			return expr .. "." .. event .. ":Connect("
		end
		return "__noConnect("
	end)
	for _, name in SHIMMED do
		source = source:gsub(EXPR .. ":" .. name .. "%(%)", '__shim("' .. name .. '", %1)')
		source = source:gsub(EXPR .. ":" .. name .. "%(", '__shim("' .. name .. '", %1, ')
	end
	return source
end

function Harness.load(path)
	if cache[path] then return cache[path] end
	local dir = path:match("^(.*/)")
	local env = table.clone(baseEnv)
	env.script = { Parent = folderProxy(dir), Name = path:match("([^/]+)%.luau$") }
	env.require = function(m) return Harness.load(m.__path) end
	local fn = luau.load(luau.compile(transform(fs.readFile(path))), { debugName = path, environment = env })
	cache[path] = fn()
	return cache[path]
end

function Harness.compile(path) luau.compile(fs.readFile(path)) end

---------------------------------------------------------------------------
-- Tiny test runner
---------------------------------------------------------------------------
local passed, failed = 0, 0
function Harness.test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1; print("PASS " .. name)
	else failed += 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end
function Harness.done()
	print(("\n%d passed, %d failed"):format(passed, failed))
	if failed > 0 then error("tests failed") end
end

return Harness
