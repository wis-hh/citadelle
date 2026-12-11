local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Movement",
		Icon = "globe",
	})

	--@ spectate
	do
		local Section = Tab:Section({ Name = "Spectate", Icon = "user", Side = 2 })

		-- spectating is on while Game.SpectateTarget is set: the Spectate button sets it and Stop clears it
		Section:PlayerList({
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
						.. "Press Stop Spectating to bring your view back.",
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

		Section:Segmented({ Name = "View", Options = { "Third Person", "First Person" }, Default = "Third Person", Tooltip = "Watch from behind them or through their eyes.", Flag = "Misc/Spectate/View" })
		Section:Slider({ Name = "Distance", Min = 4, Max = 40, Default = 12, Suffix = "st", Tooltip = "How far behind them the camera sits.", Flag = "Misc/Spectate/Distance", DependsOn = "Misc/Spectate/View", DependsValue = "Third Person" })

		-- the list's own buttons only work with someone selected, this one always does
		Section:Button({
			Name = "Stop Spectating",
			Callback = function()
				Game.SpectateTarget = nil
			end,
		})
	end

	--@ float
	do
		local Section = Tab:Section({ Name = "Float", Icon = "globe", Side = 1 })

		local Float = Section:Toggle({
			Name = "Float",
			Default = false,
			Keybind = false,
			KeybindName = "Float",
			Description = "Slowly rises into the sky while on. You can still steer. The server may notice you flying.",
			Flag = "Misc/Float/Enabled",
		})
		Section:Slider({
			Name = "Rise Speed",
			Min = 1,
			Max = 30,
			Default = 4,
			Suffix = " st/s",
			Tooltip = "How fast you go up.",
			Flag = "Misc/Float/Speed",
			DependsOn = Float,
		})

		local SlowFall = Section:Toggle({
			Name = "Slow Fall",
			Default = true,
			Description = "After you turn Float off, you come down gently instead of dropping. Normal falls are not affected.",
			Flag = "Misc/Float/SlowFall",
		})
		Section:Slider({
			Name = "Fall Speed",
			Min = 2,
			Max = 40,
			Default = 8,
			Suffix = " st/s",
			Tooltip = "The fastest you fall while Slow Fall is on.",
			Flag = "Misc/Float/FallSpeed",
			DependsOn = SlowFall,
		})
	end

	--@ spin bot
	do
		local Section = Tab:Section({ Name = "Spin Bot", Icon = "reset", Side = 1 })

		local Spin = Section:Toggle({
			Name = "Spin Bot",
			Default = false,
			Keybind = false,
			KeybindName = "Spin Bot",
			Description = "Spins your character on the spot. Other players see it, you do not. Mostly for show, and the server may notice.",
			Flag = "Misc/Spin/Enabled",
		})
		Section:Slider({
			Name = "Speed",
			Min = 60,
			Max = 3600,
			Default = 720,
			Suffix = " deg/s",
			Tooltip = "How fast it turns. 360 is one turn a second.",
			Flag = "Misc/Spin/Speed",
			DependsOn = Spin,
		})
	end

	--@ teleport
	do
		local Section = Tab:Section({ Name = "Teleport", Icon = "globe", Side = 2, Description = "Kills you, then takes you to the player" })

		-- the list's own button: kill you, and take you to the selected player once you have respawned, with the game's
		-- own teleport. A jump right after a spawn is the one the server does not fight. Asked about once.
		local Warned = false

		Section:PlayerList({
			Name = "Teleport Players",
			NoSave = true,
			Actions = { "Teleport" },
			Momentary = { "Teleport" },
			Callback = function(Player)
				local function Go()
					if Game.Teleport then
						Game.Teleport.Visit(Player)
					end
				end

				if Warned then
					Go()
					return
				end

				Base.Window:Dialog({
					Title = "Teleport",
					Text = "To get you there, this kills you first (it keeps trying until the fall counts), and you lose what you carry. "
						.. "Once you have respawned you are taken to where the player is. Respawn yourself if you are not on Fast Respawn.",
					Confirm = "Kill And Teleport",
					Cancel = "Cancel",
					Callback = function(Accepted)
						if Accepted then
							Warned = true
							Go()
						end
					end,
				})
			end,
		})
	end

	--@ respawn
	do
		local Section = Tab:Section({ Name = "Respawn", Icon = "reset", Side = 1 })

		local Fast = Section:Toggle({
			Name = "Fast Respawn",
			Default = false,
			Description = "Skips the death screen: after a short look at your body you respawn on your own.",
			Flag = "Misc/FastRespawn",
		})
		Fast:Settings():Slider({
			Name = "Death Camera",
			Min = 0,
			Max = 5,
			Default = 1.5,
			Decimals = 1,
			Suffix = " s",
			Tooltip = "How long the camera stays on your body before you respawn. The game's own is 10 seconds.",
			Flag = "Misc/FastRespawn/Delay",
		})

		Section:Toggle({
			Name = "Respawn Teleport",
			Default = false,
			Description = "After you die and respawn, moves you back to where you died. The server may refuse a jump that far.",
			Flag = "Misc/Respawn/Enabled",
		})
		Section:Button({
			Name = "Teleport To Death Point",
			Callback = function()
				if Game.Teleport then
					Game.Teleport.Death()
				end
			end,
		})
		Section:Dropdown({
			Name = "Kill Method",
			Options = { "Fall", "Void" },
			Default = "Fall",
			Multi = false,
			Tooltip = "Fall: thrown up and dropped. Void: sent under the map to be destroyed. Void is a guess: if the server does not notice, you can be left without a body and have to rejoin.",
			Flag = "Misc/Kill/Method",
		})
		Section:Slider({
			Name = "Fall Height",
			Min = 100,
			Max = 1500,
			Default = 300,
			Suffix = " st",
			Tooltip = "How high you are thrown. A smaller jump is less likely to be rubberbanded, a bigger fall hurts more.",
			Flag = "Misc/Kill/Height",
			DependsOn = "Misc/Kill/Method",
			DependsValue = "Fall",
		})
		Section:Button({
			Name = "Force Kill",
			Tooltip = "Throws you far up and lets you fall, trying again when the server puts you back. The game has no way to die on request.",
			Callback = function()
				Base.Window:Dialog({
					Title = "Force Kill",
					Text = "You will be thrown into the air and fall, again and again (up to 10 times) until it counts and you die. "
						.. "You lose what you carry. Turn Float off first, and get out of any vehicle.",
					Confirm = "Kill Me",
					Cancel = "Cancel",
					Callback = function(Accepted)
						if Accepted and Game.Teleport then
							Game.Teleport.Kill()
						end
					end,
				})
			end,
		})
	end
end
