local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")

-- Read by Features/Misc/Utility.luau.
-- The menu's own watermark and hotkey list are switched in Settings > Menu, so they are not repeated here.
-- Rejoin and server hop are left out: AR2 servers are reserved servers, which a client cannot teleport into, and the
-- game's own "Return To Lobby" request is checked for who called it.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Utility",
		Icon = "wrench",
	})

	--@ session
	do
		local Section = Tab:Section({ Name = "Session", Icon = "gear", Side = 1 })
		Section:Toggle({ Name = "Anti AFK", Default = false, Description = "Stops Roblox kicking you after 20 minutes idle.", Flag = "Misc/AntiAFK" })
		Section:Toggle({ Name = "Join Alerts", Default = false, Tooltip = "A notification when someone joins or leaves.", Flag = "Misc/JoinAlerts" })
		local Staff = Section:Toggle({
			Name = "Staff Alert",
			Default = true,
			Description = "A notification when a moderator, administrator, developer or tester is in your server, with their rank.",
			Flag = "Misc/Staff/Alert",
			Callback = function(Value)
				-- switched on: look at everyone again and announce the staff who are here now
				if Value and Game.StaffCheck then
					Game.StaffCheck()
				end
			end,
		})
		Staff:Settings():Toggle({
			Name = "Leave Server",
			Default = false,
			Tooltip = "Leaves the game as soon as one is found. Testers count too.",
			Flag = "Misc/Staff/Leave",
		})

		local Nearby = Section:Toggle({
			Name = "Nearby Player Alert",
			Default = true,
			Description = "A notification when a player comes within range. Squad mates are left out.",
			Flag = "Misc/NearbyPlayer",
		})
		Nearby:Settings():Slider({ Name = "Range", Min = 20, Max = 500, Default = 120, Suffix = " st", Tooltip = "How close a player has to get.", Flag = "Misc/NearbyPlayer/Range" })

		local Low = Section:Toggle({
			Name = "Low Health Alert",
			Default = true,
			Description = "A notification when your health drops under the set share.",
			Flag = "Misc/LowHealth",
		})
		Low:Settings():Slider({ Name = "Threshold", Min = 5, Max = 80, Default = 35, Suffix = "%", Tooltip = "The share of full health.", Flag = "Misc/LowHealth/Threshold" })
	end

	--@ staff
	do
		local Section = Tab:Section({ Name = "Staff", Icon = "user", Side = 2, Description = "Moderators, administrators, developers and testers in this server" })

		-- shows only players the lookup in Features/Misc/Utility found a staff rank for, with the rank on their row. Not
		-- saved in configs: it is who is here right now.
		Game.StaffList = Section:PlayerList({
			Name = "Staff",
			Actions = {},
			Search = false,
			Height = 4 * 30 + 4,
			Empty = "No staff in the server",
			NoSave = true,
			Filter = function(Player)
				return Game.StaffRanks ~= nil and Game.StaffRanks[Player] ~= nil
			end,
			TagColors = {
				Contractor = Color3.fromRGB(120, 170, 220),
				Tester = Color3.fromRGB(120, 170, 220),
				Moderator = Color3.fromRGB(240, 170, 80),
				["Senior Moderator"] = Color3.fromRGB(240, 170, 80),
				Administrator = Color3.fromRGB(230, 88, 88),
				["Chief Administrator"] = Color3.fromRGB(230, 88, 88),
				Developer = Color3.fromRGB(230, 88, 88),
			},
		})
	end

	--@ watermark
	do
		local Section = Tab:Section({ Name = "Watermark", Icon = "layout", Side = 2, Description = "Live numbers at the end of the menu's watermark" })

		Section:Toggle({ Name = "Frame Rate", Default = false, Tooltip = "Frames per second, averaged over half a second.", Flag = "Misc/FrameRate" })
		Section:Toggle({ Name = "Ping", Default = false, Tooltip = "Round trip time to the server.", Flag = "Misc/Ping" })
	end
end
