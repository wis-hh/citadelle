local Players = game:GetService("Players")
local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local DefaultName = "Player"
local DefaultDistance = 100
local LongestName = 20 -- Roblox's own limit for names
local FarthestDistance = 100000

-- Writes a made-up kill line into the game's own kill feed, on this screen only: GameLogs:Log draws a line and does
-- nothing else. Nothing is sent, and the death screen, which listens for the server's lines, is not told.
return function()
	-- what was typed, without the marks the feed would read as rich text
	local function CleanName(Text)
		local Name = string.match((string.gsub(Text, "[<>&%c]", "")), "^%s*(.-)%s*$")
		if Name == "" or not utf8.len(Name) then
			return DefaultName
		end

		-- cut between characters, never through one
		local Cut = utf8.offset(Name, LongestName + 1)
		return if Cut then string.sub(Name, 1, Cut - 1) else Name
	end

	-- "4,000", "4000" and "4000 studs" all mean the same; anything else is the default
	local function CleanDistance(Text)
		local Plain = string.gsub(string.lower(Text), "[%s,]", "")
		Plain = string.gsub(string.gsub(Plain, "studs?$", ""), "st$", "")

		local Number = tonumber(Plain)
		if not Number or Number ~= Number or Number < 0 or Number == math.huge then
			Number = DefaultDistance
		end

		-- the game writes the number plain, with no comma
		return tostring(math.round(math.min(Number, FarthestDistance)))
	end

	Game.ShowFakeKill = function(TypedName, TypedDistance)
		local Name = CleanName(TypedName)
		local Distance = CleanDistance(TypedDistance)
		local Line = if States["Visuals/KillFeed/Line"].Value == "Killed You"
			then `<b>{Name}</b> killed <b>you</b> at {Distance} studs`
			else `<b>{LocalPlayer.Name}</b> killed <b>{Name}</b> at {Distance} studs`

		-- the game's code runs on a thread of its own, so the menu's keeps its access
		task.spawn(function()
			local Ok, Error = pcall(function()
				if Game.Libraries.UserSettings:GetSetting("Kill Feed") == "Off" then
					Base.Notify("Turn on Kill Feed in the game's settings first.", "info")
					return
				end

				Game.Interface.GameLogs:Log("Death", Line)
			end)

			if not Ok then
				warn(`[Citadelle] kill feed preview: {Error}`)
			end
		end)
	end

	Base.OnCleanup(function()
		Game.ShowFakeKill = nil
	end)
end
