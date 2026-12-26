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
		local Section = Tab:Section({ Name = "Alerts", Icon = "gear", Side = 1 })
		Section:Toggle({ Name = "Shot At Warning", Default = false, Color = Color3.fromRGB(255, 90, 60), Tooltip = "An arrow and a notice when someone's shot passes close to your head. Squad mates and whitelisted players are left out.", Needs = { "Upvalues", "Drawing" }, Flag = "Misc/ShotWarning" })

		Section:Toggle({ Name = "Join Alerts", Default = false, Tooltip = "A notification when someone joins or leaves.", Flag = "Misc/JoinAlerts" })
		local Staff = Section:Toggle({
			Name = "Staff Alert",
			Default = true,
			Tooltip = "A notification when a moderator, administrator, developer or tester is in your server, with their rank.",
			Flag = "Misc/Staff/Alert",
			Callback = function(Value)
				-- switched on: look at everyone again and announce the staff who are here now
				if Value and Game.StaffCheck then
					Game.StaffCheck()
				end
			end,
		})
		local StaffSettings = Staff:Settings()
		StaffSettings:Toggle({
			Name = "Leave Server",
			Default = false,
			Tooltip = "Leaves the game as soon as one is found. Testers count too.",
			Flag = "Misc/Staff/Leave",
		})
		StaffSettings:Toggle({
			Name = "Unload On Detection",
			Default = false,
			Tooltip = "Unloads the script when one is found or already here. Testers count too.",
			Flag = "Misc/Staff/Unload",
		})

		local Nearby = Section:Toggle({
			Name = "Nearby Player Alert",
			Default = true,
			Tooltip = "A notification when a player comes within range. Squad mates are left out.",
			Flag = "Misc/NearbyPlayer",
		})
		Nearby:Settings():Slider({ Name = "Range", Min = 20, Max = 500, Default = 120, Suffix = " st", Tooltip = "How close a player has to get.", Flag = "Misc/NearbyPlayer/Range" })

		local Low = Section:Toggle({
			Name = "Low Health Alert",
			Default = true,
			Tooltip = "A notification when your health drops under the set share.",
			Flag = "Misc/LowHealth",
		})
		Low:Settings():Slider({ Name = "Threshold", Min = 5, Max = 80, Default = 35, Suffix = "%", Tooltip = "The share of full health.", Flag = "Misc/LowHealth/Threshold" })
	end

	--@ auto ping
	do
		local Section = Tab:Section({ Name = "Auto Ping", Icon = "search", Side = 1 })
		Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Auto Ping",
			Tooltip = "Pings silent aim's target for your squad when you can see them, with the ping type you last used.",
			Flag = "Combat/Ping/Enabled",
		})
		Section:Slider({ Name = "Max Distance", Min = 50, Max = 1000, Default = 300, Suffix = "st", Flag = "Combat/Ping/Distance" })
		Section:Slider({ Name = "Interval", Min = 1, Max = 15, Default = 4, Suffix = "s", Flag = "Combat/Ping/Interval" })
	end

	--@ privacy
	do
		local Section = Tab:Section({ Name = "Privacy", Icon = "user", Side = 1 })

		local Hide = Section:Toggle({
			Name = "Hide Name",
			Default = false,
			Tooltip = "Swaps your name in the game's and Roblox's menus, chat and player list. Only on your screen: everyone else still sees the real one.",
			Flag = "Misc/Privacy",
		})
		Hide:Settings():Toggle({
			Name = "Hide Avatar",
			Default = true,
			Tooltip = "Blanks your profile picture in the menus too. Your character looks the same.",
			Flag = "Misc/Privacy/Avatar",
		})
		Section:Textbox({
			Name = "Shown As",
			Placeholder = "Player",
			Default = "Player",
			Tooltip = "The name shown in place of yours.",
			Flag = "Misc/Privacy/Name",
		})

		local Others = Section:Toggle({
			Name = "Hide Other Names",
			Default = false,
			Tooltip = "Everyone else shows as Player 1, Player 2 and so on, on your screen only. ESP and this menu too.",
			Flag = "Misc/Privacy/Others",
		})
		Others:Settings():Toggle({
			Name = "Hide Their Avatars",
			Default = true,
			Tooltip = "Blanks their profile pictures in the menus too.",
			Flag = "Misc/Privacy/Faces",
		})
		Section:Toggle({
			Name = "Hide Server Name",
			Default = false,
			Tooltip = "Hides this server's name, ID and location on your screen, so a video or stream does not give it away.",
			Flag = "Misc/Privacy/Server",
		})
		Section:Toggle({
			Name = "Invite Blocker",
			Default = false,
			Tooltip = "Declines squad invites as they arrive: no invite card, no sound, and the squad list stays closed.",
			Needs = "Upvalues", Flag = "Misc/InviteBlocker",
		})
	end

	--@ staff
	do
		local Section = Tab:Section({ Name = "Staff", Icon = "user", Side = 1 })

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

	--@ spectate
	do
		local Section = Tab:Section({ Name = "Spectate", Icon = "user", Side = 2, Needs = "Hooks" })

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

		Section:Toggle({ Name = "Info Panel", Default = true, Tooltip = "Everything the server sends about them, on screen while you watch. Their inventory is not asked for.", Flag = "Misc/Spectate/Info" })

		Base.SpectateCard = Base.Window:Card({
			Title = "Spectating",
			Icon = "user",
			Width = 260,
			Rows = 48,
			LabelWidth = 104,
			Top = 0.08,
			Empty = "Not spectating anyone",
			Shown = function()
				return Base.Flags["Misc/Spectate/Info"].Value == true
			end,
		})

		-- the list's own buttons only work with someone selected, this one always does
		Section:Button({
			Name = "Stop Spectating",
			Callback = function()
				Game.SpectateTarget = nil
			end,
		})
	end
end
