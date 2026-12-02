-- Boots the egg system. Other server scripts can require EggService for
-- GiveEggs / GetCoinBonus / PetHatched.
require(script.Parent:WaitForChild("EggService"))
