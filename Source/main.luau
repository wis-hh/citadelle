local Players = game:GetService("Players")
local Warning = require("@core/Warning")
local Updates = require("@core/Updates")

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
		-- the update check runs while the game is still starting, so it costs no waiting
		local Update = nil
		local Asked = os.clock()
		task.spawn(function()
			Update = Updates.Check()
		end)

		-- nothing loads until the character is in the world for the first time, past the game's menus
		Warning.WaitForCharacter()

		-- counted from when it was asked: most of the time the character took longer than this already
		while not Update and os.clock() - Asked < 8 do
			task.wait(0.1)
		end

		-- a newer version, beta or not: it is offered before anything of this one loads. Execute runs its loadstring in
		-- place of this script, Skip goes on with this one.
		if Update and Update.Status == "Available" then
			local Latest = Update.Latest

			local Execute = Warning.Ask({
				Title = "Update available",
				Text = `{Latest.Tag}{Latest.Beta and " (beta)" or ""} is out, and this is {Update.Current}. Execute loads the new version now, Skip keeps going with this one.`,
				Code = Update.Loadstring,
				Accent = Color3.fromRGB(104, 150, 222),
				Confirm = "Execute",
				Cancel = "Skip",
			})

			if Execute then
				local Ok, Chunk = pcall(function()
					return loadstring(game:HttpGet(Latest.Url))
				end)

				if Ok and Chunk then
					task.spawn(Chunk)
					return
				end

				-- nothing of the new version ran, so this one carries on
				warn("Citadelle: the update could not be loaded, continuing with this version.")
			end
		end

		-- answered Continue with "Remember my answer" ticked before: not asked again. Only that answer is kept, a
		-- remembered Cancel would be a script that never loads
		local Remembered = "Citadelle/accepted.txt"

		if not (typeof(isfile) == "function" and isfile(Remembered)) then
			local Accepted, Remember = Warning.Ask({
				Title = "Citadelle is detected",
				Text = `{Route.Name}'s anti-cheat can detect this script, and using it can get this account banned. Use an account you are willing to lose.\n\nPress Continue to load it, or Cancel to stop now. Nothing has been changed in the game yet.`,
				Confirm = "Continue",
				Cancel = "Cancel",
				Delay = 3,
				Remember = true,
			})

			if not Accepted then
				return
			end

			if Remember then
				pcall(function()
					if not isfolder("Citadelle") then
						makefolder("Citadelle")
					end
					writefile(Remembered, "Continue")
				end)
			end
		end

		local Loaded = Route.Load()(Route)

		-- the menu exists now, so the status can be shown as a notification
		local Summary = Updates.Summary(Update)
		if Summary then
			require("@core/Base").Notify({ Text = Summary, Icon = "info" })
		end

		return Loaded
	end
end

Players.LocalPlayer:Kick("Citadelle does not support this game.")
