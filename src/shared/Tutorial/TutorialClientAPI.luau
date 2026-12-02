--!strict
-- TutorialClientAPI
-- Hooks your CLIENT-side jump code can call so the tutorial knows exactly
-- when a real launch and splash happen (more reliable than auto-detection).
--
--   local TutorialAPI = require(ReplicatedStorage.Tutorial.TutorialClientAPI)
--   TutorialAPI.NotifyLaunched()        -- right after your board launch starts
--   TutorialAPI.NotifySplash(coins)     -- when the player hits the water
--   TutorialAPI.IsActive()              -- true while the tutorial is running
--   TutorialAPI.Restart()               -- e.g. from a "Replay tutorial" setting
--
-- Server-side code can use ServerScriptService.Tutorial.TutorialService instead.

local API = {}

local launched = Instance.new("BindableEvent")
local splashed = Instance.new("BindableEvent")
local restart = Instance.new("BindableEvent")

API.Launched = launched.Event
API.Splashed = splashed.Event
API.RestartRequested = restart.Event

local active = false

function API.NotifyLaunched()
	launched:Fire()
end

function API.NotifySplash(coins: number?)
	splashed:Fire(coins)
end

function API.Restart()
	restart:Fire()
end

function API.IsActive(): boolean
	return active
end

-- Used internally by the tutorial controller.
function API._setActive(value: boolean)
	active = value
end

return API
