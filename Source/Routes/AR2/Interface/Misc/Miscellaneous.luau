local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Miscellaneous",
		Icon = "globe",
	})

	local Spectate = Tab:Section({ Name = "Spectate", Side = 2 })

	-- spectating is on while Game.SpectateTarget is set: the Spectate button sets it and Cancel clears it
	Spectate:PlayerList({
		Name = "Players",
		Actions = { "Spectate" },
		Momentary = { "Spectate" },
		Callback = function(Player)
			-- already watching someone: switching players needs no new warning
			if Game.SpectateTarget then
				Game.SpectateTarget = Player
				return
			end

			Base.Window:Dialog({
				Title = "Spectate",
				Text = "Spectating loads the map around the other player while your own character stays where it is. "
					.. "This can cause lag, missing or late rendering and brief frame drops, especially when they are far away. "
					.. "Pressing Cancel in the Spectate section brings your view back.",
				Confirm = "Continue",
				Cancel = "Cancel",
				Callback = function(Accepted)
					if Accepted then
						Game.SpectateTarget = Player
					end
				end,
			})
		end,
	})

	-- the list's own buttons only work with someone selected, this one always does
	Spectate:Button({
		Name = "Cancel",
		Callback = function()
			Game.SpectateTarget = nil
		end,
	})

	Spectate:Segmented({
		Name = "View",
		Options = { "Third Person", "First Person" },
		Default = "Third Person",
		Flag = "Misc/Spectate/View",
	})

	Spectate:Slider({
		Name = "Distance",
		Min = 4,
		Max = 40,
		Default = 12,
		Suffix = "studs",
		Flag = "Misc/Spectate/Distance",
	})

	-- read by Features/Misc/Miscellaneous.luau. AR2 draws no name tag over characters, so there is no "hide own name"
	local Character = Tab:Section({ Name = "Character", Side = 2 })
	Character:Toggle({ Name = "Third Person Lock", Default = false, Description = "Keeps the camera out of first person, aiming included. Scopes still zoom in.", Flag = "Misc/ThirdPerson" })
end
