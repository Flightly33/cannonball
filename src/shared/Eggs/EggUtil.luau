--!strict
-- EggUtil: drop-chance maths and formatting shared by server and client.

local Config = require(script.Parent:WaitForChild("EggConfig"))

local EggUtil = {}

local function totalWeight(eggId: string): number
	local egg = Config.Eggs[eggId]
	assert(egg, "unknown egg " .. tostring(eggId))
	local total = 0
	for _, drop in egg.Drops do
		total += drop.Weight
	end
	return total
end

-- Probability (0..1) of getting petId from eggId, summed if the pet appears
-- in the drop table more than once. Returns 0 if the egg can't drop it.
function EggUtil.GetChance(eggId: string, petId: string): number
	local egg = Config.Eggs[eggId]
	if not egg then
		return 0
	end
	local weight = 0
	for _, drop in egg.Drops do
		if drop.Pet == petId then
			weight += drop.Weight
		end
	end
	local total = totalWeight(eggId)
	return if total > 0 then weight / total else 0
end

-- 1234567 -> "1,234,567"
function EggUtil.Commas(n: number): string
	local s = tostring(math.floor(n + 0.5))
	local sign, digits = s:match("^(%-?)(%d+)$")
	if not digits then
		return s
	end
	local formatted = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return (sign or "") .. formatted
end

-- 0.0001 -> "1 in 10,000", 0.55 -> "1 in 1.8", 0.2 -> "1 in 5"
function EggUtil.ChanceText(probability: number): string
	if probability <= 0 then
		return "1 in ∞"
	end
	local n = 1 / probability
	if n < 10 then
		local rounded = math.floor(n * 10 + 0.5) / 10
		if rounded == math.floor(rounded) then
			return "1 in " .. tostring(math.floor(rounded))
		end
		return ("1 in %.1f"):format(rounded)
	end
	return "1 in " .. EggUtil.Commas(n)
end

-- 1200 -> "1.2K"
function EggUtil.Short(n: number): string
	local suffixes = { "", "K", "M", "B", "T", "Qa" }
	local i = 1
	while math.abs(n) >= 1000 and i < #suffixes do
		n /= 1000
		i += 1
	end
	if i == 1 then
		return tostring(math.floor(n))
	end
	return (("%.1f"):format(n):gsub("%.0$", "")) .. suffixes[i]
end

-- Weighted random pick. The server passes its own Random so results can't be
-- influenced by clients.
function EggUtil.PickPet(eggId: string, rng: Random): string
	local egg = Config.Eggs[eggId]
	assert(egg, "unknown egg " .. tostring(eggId))
	local roll = rng:NextNumber() * totalWeight(eggId)
	for _, drop in egg.Drops do
		roll -= drop.Weight
		if roll < 0 then
			return drop.Pet
		end
	end
	return egg.Drops[#egg.Drops].Pet
end

-- Eggs sorted by Order, as { id, egg } pairs.
function EggUtil.SortedEggs(): { { id: string, egg: Config.Egg } }
	local list = {}
	for id, egg in Config.Eggs do
		table.insert(list, { id = id, egg = egg })
	end
	table.sort(list, function(a, b)
		return a.egg.Order < b.egg.Order
	end)
	return list
end

function EggUtil.RarityOf(petId: string): Config.Rarity
	local pet = Config.Pets[petId]
	return Config.Rarities[pet and pet.Rarity or "Common"] or Config.Rarities.Common
end

-- Returns a list of problems with the config (empty = OK). Run by tests and
-- by the server at startup.
function EggUtil.Validate(): { string }
	local problems = {}
	for petId, pet in Config.Pets do
		if not Config.Rarities[pet.Rarity] then
			table.insert(problems, ("pet %s has unknown rarity %s"):format(petId, pet.Rarity))
		end
	end
	for eggId, egg in Config.Eggs do
		if #egg.Drops == 0 then
			table.insert(problems, ("egg %s has no drops"):format(eggId))
		end
		for _, drop in egg.Drops do
			if not Config.Pets[drop.Pet] then
				table.insert(problems, ("egg %s drops unknown pet %s"):format(eggId, drop.Pet))
			end
			if not (drop.Weight > 0) then
				table.insert(problems, ("egg %s has non-positive weight for %s"):format(eggId, drop.Pet))
			end
		end
		if egg.Price < 0 then
			table.insert(problems, ("egg %s has a negative price"):format(eggId))
		end
	end
	return problems
end

-- Total timeline of a hatch for a rarity (seconds from OPEN press).
export type Timeline = {
	release: number,
	land: number,
	suspenseEnd: number,
	riseEnd: number,
	burstEnd: number,
	revealEnd: number,
}

function EggUtil.Timeline(rarityName: string): Timeline
	local T = Config.Timing
	local rarity = Config.Rarities[rarityName] or Config.Rarities.Common
	local release = T.Release
	local land = release + T.Flight + T.Bounce
	local suspenseEnd = land + rarity.SuspenseTime
	local riseEnd = suspenseEnd + T.Rise
	local burstEnd = riseEnd + T.Burst
	local revealEnd = burstEnd + T.PetGrow + rarity.RevealTime
	return {
		release = release,
		land = land,
		suspenseEnd = suspenseEnd,
		riseEnd = riseEnd,
		burstEnd = burstEnd,
		revealEnd = revealEnd,
	}
end

return EggUtil
