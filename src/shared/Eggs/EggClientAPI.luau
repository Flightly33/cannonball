--!strict
-- EggClientAPI (client-side hooks)
-- Lets your existing client code react to hatches, and lets the pet-follow
-- system know when a newly hatched pet should start following.
--
--   local EggClientAPI = require(ReplicatedStorage.Eggs.EggClientAPI)
--   EggClientAPI.HatchStarted:Connect(function(info) ... end)   -- every hatch you can see
--   EggClientAPI.PetRevealed:Connect(function(uid, petId, cframe, ownerUserId) ... end)
--     -> fires when the reveal ends; start YOUR follow system for that pet
--        at `cframe` for a seamless handoff.
--   EggClientAPI.IsPending(uid) -> true while a pet is still in its reveal
--     (hide it in your follow system until PetRevealed fires).

local API = {}

local hatchStarted = Instance.new("BindableEvent")
local petRevealed = Instance.new("BindableEvent")
API.HatchStarted = hatchStarted.Event
API.PetRevealed = petRevealed.Event

local pending: { [string]: boolean } = {}
local handoff: { [string]: CFrame } = {}

-- Pet uids are unique per player, so pending keys combine owner + uid.
local function key(ownerUserId: number, uid: string): string
	return tostring(ownerUserId) .. ":" .. uid
end

function API.IsPending(ownerUserId: number, uid: string): boolean
	return pending[key(ownerUserId, uid)] == true
end

-- Where a freshly revealed pet should spawn in the follow system (consumed once).
function API.TakeHandoff(ownerUserId: number, uid: string): CFrame?
	local k = key(ownerUserId, uid)
	local cf = handoff[k]
	handoff[k] = nil
	return cf
end

-- Internal (used by the hatch animator).
function API._markPending(ownerUserId: number, uid: string, info: any)
	pending[key(ownerUserId, uid)] = true
	hatchStarted:Fire(info)
end

function API._release(ownerUserId: number, uid: string, petId: string, cframe: CFrame?)
	local k = key(ownerUserId, uid)
	pending[k] = nil
	if cframe then
		handoff[k] = cframe
		task.delay(5, function()
			handoff[k] = nil
		end)
	end
	petRevealed:Fire(uid, petId, cframe, ownerUserId)
end

return API
