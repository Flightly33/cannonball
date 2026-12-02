-- Boots the tutorial service. Your own server scripts can require
-- TutorialService directly to hook jumps or grant a completion reward.
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Tutorial"):WaitForChild("TutorialConfig"))

if Config.Enabled then
	require(script.Parent:WaitForChild("TutorialService"))
end
