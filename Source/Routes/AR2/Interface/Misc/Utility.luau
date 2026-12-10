local Base = require("@core/Base")

-- read by Features/Misc/Utility.luau
-- The menu's own watermark and hotkey list are switched in Settings > Menu, so they are not repeated here.
-- Rejoin and server hop are left out: AR2 servers are reserved servers, which a client cannot teleport into, and the
-- game's own "Return To Lobby" request is checked for who called it.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Utility",
		Icon = "wrench",
	})

	local General = Tab:Section({ Name = "General", Side = 1 })
	General:Toggle({ Name = "Anti AFK", Default = false, Description = "Stops Roblox kicking you after 20 minutes idle.", Flag = "Misc/AntiAFK" })

	local Server = Tab:Section({ Name = "Server", Side = 2 })
	Server:Toggle({ Name = "Player Join Alerts", Default = false, Description = "Shows a notification when someone joins or leaves.", Flag = "Misc/JoinAlerts" })

	local Interface = Tab:Section({ Name = "Interface", Side = 1 })
	Interface:Toggle({ Name = "Frame Rate", Default = false, Flag = "Misc/FrameRate" })
	Interface:Toggle({ Name = "Ping", Default = false, Flag = "Misc/Ping" })
	Interface:Segmented({ Name = "Position", Options = { "Top Left", "Top Right", "Bottom Left" }, Default = "Top Left", Flag = "Misc/InfoPosition" })

	local Chat = Tab:Section({ Name = "Chat", Side = 2 })
	Chat:Toggle({ Name = "Keep Chat Open", Default = false, Description = "Stops the chat closing when you aim or close it.", Flag = "Misc/ChatHistory" })
	Chat:Toggle({ Name = "Mute Spam", Default = false, Description = "Mutes anyone who repeats a message 3 times in 30 seconds or sends 6 in 10.", Flag = "Misc/MuteSpam" })
	Chat:Toggle({ Name = "Chat Notifications", Default = false, Description = "Shows other players' messages as notifications.", Flag = "Misc/ChatNotify" })
end
