--!strict
-- EggClient: boots the egg UI, hatch animations and pet follow on the client.
-- The client only sends requests; the server decides everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local EggsFolder = ReplicatedStorage:WaitForChild("Eggs")
local Config = require(EggsFolder:WaitForChild("EggConfig"))
local EggUtil = require(EggsFolder:WaitForChild("EggUtil"))
local EggClientAPI = require(EggsFolder:WaitForChild("EggClientAPI"))
local Remotes = EggsFolder:WaitForChild("Remotes")

local HatchAnimator = require(script.Parent:WaitForChild("HatchAnimator"))
local PetFollow = require(script.Parent:WaitForChild("PetFollow"))
local EggUI = require(script.Parent:WaitForChild("EggUI"))

-- Set to false if your game already has its own pet-follow system (then use
-- EggClientAPI.IsPending / TakeHandoff / PetRevealed in it).
local USE_BUILT_IN_PET_FOLLOW = true

local player = Players.LocalPlayer
local BuyEgg = Remotes:WaitForChild("BuyEgg") :: RemoteFunction
local OpenEgg = Remotes:WaitForChild("OpenEgg") :: RemoteFunction
local EquipPet = Remotes:WaitForChild("EquipPet") :: RemoteFunction
local GetInventory = Remotes:WaitForChild("GetInventory") :: RemoteFunction
local CarryEgg = Remotes:WaitForChild("CarryEgg") :: RemoteEvent
local InventoryChanged = Remotes:WaitForChild("InventoryChanged") :: RemoteEvent
local HatchStart = Remotes:WaitForChild("HatchStart") :: RemoteEvent

local busy = false
local ui

local function invoke(remote: RemoteFunction, ...: any): any
	local ok, result = pcall(remote.InvokeServer, remote, ...)
	if not ok then
		return { ok = false, err = "Connection problem, try again" }
	end
	return result
end

ui = EggUI.new({
	Open = function(eggId: string)
		if busy then
			return
		end
		busy = true
		local result = invoke(OpenEgg, eggId)
		busy = false
		if not result or not result.ok then
			ui.Toast(result and result.err or "Couldn't open egg", Color3.fromRGB(255, 90, 80))
		end
	end,
	Carry = function(eggId: string?)
		CarryEgg:FireServer(eggId)
	end,
	Equip = function(uid: string, equip: boolean)
		local result = invoke(EquipPet, uid, equip)
		if not result or not result.ok then
			ui.Toast(result and result.err or "Couldn't equip", Color3.fromRGB(255, 90, 80))
		end
	end,
	Buy = function(eggId: string, amount: number)
		local result = invoke(BuyEgg, eggId, amount)
		if result and result.ok then
			ui.Toast(("Bought %d %s%s! Open it from the EGGS tab"):format(amount, Config.Eggs[eggId].Name, if amount > 1 then "s" else ""), Color3.fromRGB(90, 200, 80))
		else
			ui.Toast(result and result.err or "Purchase failed", Color3.fromRGB(255, 90, 80))
		end
	end,
})

InventoryChanged.OnClientEvent:Connect(function(inventory)
	ui.SetInventory(inventory)
end)

HatchStart.OnClientEvent:Connect(function(info)
	HatchAnimator.Play(info)
end)

HatchAnimator.Announce = function(message: string, color: Color3)
	ui.Toast("✦ " .. message, color:Lerp(Color3.new(0, 0, 0), 0.25), 5)
end

-- "New pet!" notification for the owner when their reveal finishes.
EggClientAPI.PetRevealed:Connect(function(uid: string, petId: string, _cf, ownerUserId: number)
	if ownerUserId ~= player.UserId then
		return
	end
	local pet = Config.Pets[petId]
	local rarity = EggUtil.RarityOf(petId)
	local equipped = false
	local list = player:GetAttribute("EquippedPets")
	if type(list) == "string" then
		equipped = list:find(uid .. "=", 1, true) ~= nil
	end
	ui.Toast(
		("New pet! %s (%s)%s"):format(pet.Name, rarity.Name, if equipped then "" else " - added to your inventory"),
		rarity.Color:Lerp(Color3.new(0, 0, 0), 0.3),
		3.5
	)
end)

-- G on keyboard / Y on gamepad toggles the panel.
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.G or input.KeyCode == Enum.KeyCode.ButtonY then
		ui.Toggle()
	end
end)

if USE_BUILT_IN_PET_FOLLOW then
	PetFollow.Start()
end

-- Initial inventory (in case the first push arrived before we connected).
task.spawn(function()
	while not player:GetAttribute("EggDataLoaded") do
		task.wait(0.5)
	end
	local inventory = invoke(GetInventory)
	if type(inventory) == "table" and inventory.Eggs then
		ui.SetInventory(inventory)
	end
end)
