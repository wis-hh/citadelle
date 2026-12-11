local Players = game:GetService("Players")
local Warning = require("@core/Warning")

-- Load requires the route only when called: requiring it builds the menu, so nothing of it exists until the warning is
-- accepted
local Routes = {
	{
		Name = "Apocalypse Rising 2",
		Load = function()
			return require("@routes/AR2/main")
		end,
		UniverseId = 358276974,
	},
}

for _, Route in Routes do
	if Route.UniverseId and Route.UniverseId == game.GameId then
		-- nothing loads until the character is in the world for the first time, past the game's menus
		Warning.WaitForCharacter()

		local Accepted = Warning.Ask({
			Title = "Citadelle is detected",
			Text = `{Route.Name}'s anti-cheat can detect this script, and using it can get this account banned. Use an account you are willing to lose.\n\nPress Continue to load it, or Cancel to stop now. Nothing has been changed in the game yet.`,
			Confirm = "Continue",
			Cancel = "Cancel",
			Delay = 3,
		})

		if not Accepted then
			return
		end

		return Route.Load()(Route)
	end
end

Players.LocalPlayer:Kick("Citadelle does not support this game.")
