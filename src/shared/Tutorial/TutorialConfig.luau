--!strict
-- TutorialConfig
-- Every value you might want to tune for the starter tutorial lives here.
-- Shared by client and server (do not put secrets in here).

local CollectionService = game:GetService("CollectionService")

local Config = {}

-- Master switch.
Config.Enabled = true

-- In Studio, replay the tutorial on every Play session (handy while testing).
Config.AlwaysShowInStudio = true

-- DataStore used to remember who finished the tutorial.
-- Bump the version suffix to show the tutorial to everyone again.
Config.DataStoreName = "CannonballTutorial_v1"

---------------------------------------------------------------------------
-- WORLD SETUP (tag your boards in Studio: Tag Editor / Properties > Tags)
---------------------------------------------------------------------------

-- The board new players should use. Tag the board MODEL with this tag.
Config.StarterBoardTag = "StarterBoard"

-- Optional: tag EVERY diving board model with this, so the tutorial can tell
-- players "That's not your board!" when they climb the wrong one.
Config.AnyBoardTag = "DivingBoard"

-- Recommended: inside each board model, add an invisible, non-collidable,
-- anchored Part named "JumpZone" covering the walkable top of the board.
-- Without it the tutorial falls back to the model's bounding box, which also
-- counts the platform/ladder as "on the board".
Config.ZonePartName = "JumpZone"

-- Extra height above the zone that still counts as "on the board"
-- (so a little hop straight up doesn't count as leaving).
Config.ZoneExtraHeight = 10

-- Optional: a Part or Attachment inside the board model named this, placed at
-- the bottom of the ladder/stairs. While the player is below the board the
-- guide beam points here instead of straight at the board.
Config.EntranceName = "TutorialEntrance"

---------------------------------------------------------------------------
-- JUMP DETECTION
-- Best: call the hooks from your jump code (see TUTORIAL.md). The values below
-- are only used by the automatic fallback detection.
---------------------------------------------------------------------------

-- Leaving the board with at least this upward speed (studs/s) counts as a
-- real launch. A normal Roblox jump is ~50, so keep this above that.
Config.LaunchMinUpwardVelocity = 70

-- How long after leaving the board we wait for a launch signal (seconds).
Config.LaunchGraceTime = 0.6

-- If your pool uses Part water (not Terrain water), set the surface height so
-- splashes are detected. Terrain water is detected via the Swimming state.
Config.WaterSurfaceY = nil :: number?

-- Give up waiting for a splash after this many seconds.
Config.SplashTimeout = 25

-- If your coins live in leaderstats, the tutorial reads the gain from here
-- when your code doesn't pass the coin amount to NotifySplash.
Config.CoinsLeaderstatName = "Coins"

---------------------------------------------------------------------------
-- OPTIONAL UPGRADE STEP
---------------------------------------------------------------------------

-- Path (from PlayerGui) to your Upgrades button, e.g. {"HUD", "Buttons", "Upgrades"}.
-- If set and found, the tutorial ends by pointing at it. nil = skip this step.
Config.UpgradeButtonPath = nil :: { string }?
Config.UpgradeStepTimeout = 10

---------------------------------------------------------------------------
-- LOOK & TEXT
---------------------------------------------------------------------------

Config.Colors = {
	Primary = Color3.fromRGB(0, 200, 255), -- cyan
	Accent = Color3.fromRGB(255, 196, 0), -- yellow
	Good = Color3.fromRGB(110, 230, 70), -- lime
	Warn = Color3.fromRGB(255, 110, 80), -- coral
	Dark = Color3.fromRGB(20, 40, 90), -- outline navy
	CardTop = Color3.fromRGB(70, 190, 255),
	CardBottom = Color3.fromRGB(30, 110, 230),
	Text = Color3.fromRGB(255, 255, 255),
}

Config.Font = Enum.Font.FredokaOne

-- {INPUT} is replaced with "SPACE", "TAP JUMP" or "A" depending on the device.
Config.Text = {
	GoToBoardTitle = "Welcome, Cannonballer!",
	GoToBoardBody = "Follow the arrow to your diving board.",
	JumpTitle = "Now CANNONBALL!",
	JumpBody = "Stand on the board and press {INPUT}.",
	FlyingTitle = "Tuck in!",
	FlyingBody = "Here comes the splash...",
	SplashTitle = "SPLASH!",
	UpgradeTitle = "Jump even higher!",
	UpgradeBody = "Spend coins on upgrades for bigger splashes.",
	DoneTitle = "You're a natural!",
	DoneBody = "Bigger jumps = bigger splashes = more coins.",
	WrongBoard = "That's not your board yet! Follow the arrow.",
	WalkedOff = "Oops! Press {INPUT} while standing ON the board to launch!",
	Missed = "Let's try that again!",
	Skip = "Skip",
}

---------------------------------------------------------------------------
-- BOARD LOOKUP (override if your boards are assigned per player)
---------------------------------------------------------------------------

-- Return the board model this player should use for the tutorial.
-- Default: the first model tagged StarterBoardTag.
function Config.GetBoardForPlayer(_player: Player): Model?
	for _, inst in CollectionService:GetTagged(Config.StarterBoardTag) do
		if inst:IsA("Model") then
			return inst
		end
	end
	return nil
end

-- Called when a mobile player taps the tutorial's fallback JUMP button
-- (only shown if the default Roblox jump button can't be found).
-- Default: perform a normal humanoid jump, which fires JumpRequest.
function Config.OnFallbackJumpPressed(humanoid: Humanoid)
	humanoid.Jump = true
end

---------------------------------------------------------------------------
-- OPTIONAL: BOARD JUMP INPUT BRIDGE (fixes "Space doesn't launch")
---------------------------------------------------------------------------
-- If set, the BoardJumpInput script makes the normal jump input (Space, the
-- mobile jump button, gamepad A) trigger YOUR board launch while the player
-- stands on any board tagged AnyBoardTag, and disables the normal hop there.
-- Wire it to your existing launch, e.g.:
--   function(board, isWalkOff) ReplicatedStorage.Remotes.RequestLaunch:FireServer(board, isWalkOff) end
-- nil = bridge off (use this if your jump code already handles it).
Config.LaunchFromBoard = nil :: ((board: Model, isWalkOff: boolean) -> ())?

-- Walking off the tip of a board also calls LaunchFromBoard (with
-- isWalkOff = true) so nobody gets a "dead" fall. Set false to disable.
Config.LaunchOnWalkOff = true

return Config
