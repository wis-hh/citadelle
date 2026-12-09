local Players = game:GetService("Players")
local Routes = {
	{
		Name = "Apocalypse Rising 2",
		Load = require("@routes/AR2/main"),
		UniverseId = 358276974,
	},
}

for _, Route in Routes do
	if Route.UniverseId and Route.UniverseId == game.GameId then
		return Route:Load()
	end
end

Players.LocalPlayer:Kick("Citadelle does not support this game.")
