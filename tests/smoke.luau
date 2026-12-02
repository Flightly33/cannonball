-- Smoke test: builds the tutorial UI and world guide with Lune's Roblox
-- instance library (validated against Roblox's reflection database), so wrong
-- property names / value types fail here instead of in Studio.
-- Run from the repo root:  lune run tests/smoke.luau
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local Instance = roblox.Instance

-- Minimal stubs for engine services Lune doesn't provide.
local function signal()
	return { Connect = function() return { Disconnect = function() end } end, Once = function() end, Wait = function() end }
end
local TweenService = {
	Create = function(_, inst, _info, props)
		for k, v in props do inst[k] = v end -- also validates the tweened props
		return { Play = function() end, Completed = signal() }
	end,
}
local CollectionService = { GetTagged = function() return {} end }
local workspaceInst = Instance.new("Workspace")
local services = { TweenService = TweenService, CollectionService = CollectionService }
local game = { GetService = function(_, name) return services[name] or error("no stub for " .. name) end }

-- Flat environment (luau.load does not follow __index on the environment).
local env = {
	game = game, workspace = workspaceInst, print = print, error = error, assert = assert,
	pcall = pcall, type = type, typeof = typeof, tostring = tostring, tonumber = tonumber,
	pairs = pairs, ipairs = ipairs, next = next, select = select, setmetatable = setmetatable,
	getmetatable = getmetatable, math = math, string = string, table = table, os = os, warn = print,
}
for k, v in roblox :: any do env[k] = v end
-- TweenInfo isn't in Lune; accept the same arguments Roblox does.
env.TweenInfo = { new = function(t, style, dir, repeats, reverses, delay)
	assert(type(t) == "number", "TweenInfo time must be a number")
	assert(style == nil or tostring(style):find("EasingStyle"), "bad EasingStyle")
	assert(dir == nil or tostring(dir):find("EasingDirection"), "bad EasingDirection")
	return { Time = t, RepeatCount = repeats, Reverses = reverses, DelayTime = delay }
end }

local cache = {}
local function load(path: string)
	if cache[path] then return cache[path] end
	local source = fs.readFile(path)
	local folder = "src/shared/Tutorial/"
	local scriptStub = { Parent = { WaitForChild = function(_, name) return { __path = folder .. name .. ".luau" } end } }
	local moduleEnv = table.clone(env)
	moduleEnv.script = scriptStub
	moduleEnv.require = function(m) return load(m.__path) end
	moduleEnv.task = { delay = function() end, spawn = function() end, wait = function() end }
	-- Lune instances have no events; replace `x.Activated:Connect(f)` with a no-op.
	source = source:gsub("[%w_%.]+%.Activated:Connect%(", "__noConnect(")
	moduleEnv.__noConnect = function() return { Disconnect = function() end } end
	local fn = luau.load(luau.compile(source), { debugName = path, environment = moduleEnv })
	cache[path] = fn()
	return cache[path]
end

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1; print("PASS " .. name) else failed += 1; print("FAIL " .. name .. ": " .. tostring(err)) end
end

-- Compile every script (syntax check), including the ones we can't execute here.
for _, path in { "src/client/TutorialClient.client.luau", "src/client/BoardJumpInput.client.luau",
	"src/server/Tutorial/TutorialService.luau", "src/server/Tutorial/TutorialMain.server.luau",
	"src/shared/Tutorial/TutorialClientAPI.luau" } do
	test("compiles " .. path, function() luau.compile(fs.readFile(path)) end)
end

local Config = load("src/shared/Tutorial/TutorialConfig.luau")
local TutorialUI = load("src/shared/Tutorial/TutorialUI.luau")
local TutorialGuide = load("src/shared/Tutorial/TutorialGuide.luau")

test("config text has {INPUT} placeholders where needed", function()
	assert(Config.Text.JumpBody:find("{INPUT}", 1, true))
	assert(Config.Text.WalkedOff:find("{INPUT}", 1, true))
end)

local playerGui = Instance.new("PlayerGui")
local ui
test("UI builds", function()
	ui = TutorialUI.new(playerGui, function() end)
	assert(playerGui:FindFirstChild("TutorialGui"))
end)
test("UI steps, progress, toast, celebrate", function()
	ui:ShowStep("Title", "Body", "SPACE")
	ui:SetProgress(2, 4)
	ui:SetKeyText("TAP JUMP")
	ui:Toast("hello")
	ui:Celebrate("SPLASH!", "+10 coins!")
	ui:HideCard()
end)
test("mobile hint rings the real jump button", function()
	local touchGui = Instance.new("ScreenGui"); touchGui.Name = "TouchGui"; touchGui.Parent = playerGui
	local frame = Instance.new("Frame"); frame.Name = "TouchControlFrame"; frame.Parent = touchGui
	local jump = Instance.new("ImageButton"); jump.Name = "JumpButton"; jump.Parent = frame
	ui:ShowMobileJumpHint(playerGui, function() end)
	assert(jump:FindFirstChild("TutorialRing"), "ring not parented to jump button")
	ui:HideMobileJumpHint()
	assert(not jump:FindFirstChild("TutorialRing"), "ring not cleaned up")
	touchGui:Destroy()
end)
test("mobile fallback JUMP button when no TouchGui", function()
	ui:ShowMobileJumpHint(playerGui, function() end)
	assert(ui.fallbackJump and ui.fallbackJump.Visible)
	ui:HideMobileJumpHint()
	assert(not ui.fallbackJump.Visible)
end)
test("UI destroy", function() ui:Destroy(); assert(not playerGui:FindFirstChild("TutorialGui")) end)

-- Board with a JumpZone: 4 wide, 1 tall, 12 long, top surface at y = 20.5
local board = Instance.new("Model"); board.Name = "StarterBoard"
local zonePart = Instance.new("Part"); zonePart.Name = "JumpZone"
zonePart.Size = roblox.Vector3.new(4, 1, 12); zonePart.CFrame = roblox.CFrame.new(0, 20, 0); zonePart.Parent = board
local entrance = Instance.new("Part"); entrance.Name = "TutorialEntrance"; entrance.Position = roblox.Vector3.new(0, 1, 20); entrance.Parent = board
board.Parent = workspaceInst

test("zone geometry", function()
	local zone = TutorialGuide.GetZone(board)
	local V = roblox.Vector3.new
	assert(TutorialGuide.IsInZone(zone, V(0, 23, 0)), "standing on board should count")
	assert(TutorialGuide.IsInZone(zone, V(0, 29, 0)), "small hop should still count")
	assert(not TutorialGuide.IsInZone(zone, V(0, 23, 7)), "past the tip should not count")
	assert(not TutorialGuide.IsInZone(zone, V(0, 5, 0)), "under the board should not count")
	local top = TutorialGuide.ZoneTop(zone)
	assert(math.abs(top.Y - 20.5) < 1e-3, "zone top should be board surface, got " .. top.Y)
end)

local guide
test("guide builds and attaches", function()
	guide = TutorialGuide.new(board)
	local root = Instance.new("Part"); root.Name = "HumanoidRootPart"
	guide:AttachTo(root)
	assert(guide.beam.Attachment0 and guide.beam.Attachment1)
end)
test("guide updates and retargets to entrance when below board", function()
	local V = roblox.Vector3.new
	guide:Update(1 / 60, V(0, 3, 30))
	assert((guide.targetAttachment.WorldPosition - V(0, 3, 20)).Magnitude < 1e-3, "should point at entrance")
	guide:Update(1 / 60, V(0, 21, 0))
	assert(math.abs(guide.targetAttachment.WorldPosition.Y - 22.5) < 1e-3, "should point at board top")
	guide:SetVisible(false)
	guide:Destroy()
end)

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then error("smoke tests failed") end
