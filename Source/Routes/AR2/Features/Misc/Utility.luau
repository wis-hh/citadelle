local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local GuiService = game:GetService("GuiService")
local VirtualUser = game:GetService("VirtualUser")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer
local Notify = Base.Notify

local function PlayerName(Player)
	return if Player.DisplayName ~= Player.Name then `{Player.DisplayName} (@{Player.Name})` else Player.Name
end

return function(self)
	--// Notification position
	-- The game's hotbar (its slots, with the ammo and combat panel above them when something is equipped) is along the
	-- bottom of the screen, where notifications would otherwise cover it. Hotbar:GetTop is the game's own number for
	-- the top of all that, nothing while the hotbar is hidden. It is in the game's gui space, which starts below the
	-- top bar unless its ScreenGui ignores it, and the menu's screen always starts at the very top.
	-- The menu asks for this every frame while a notification is up, so it is looked up a few times a second here, in a
	-- protected call, and the menu is handed the last answer. A failure is said once and the old answer stands.
	local Top = nil
	local Said = false

	Tracker.NewThread(function()
		while true do
			local Ok, Result = pcall(function()
				local Hotbar = Game.Interface.Hotbar
				local Value = Hotbar:GetTop()

				if not Value then
					return nil
				end

				local Screen = Hotbar.Gui:FindFirstAncestorWhichIsA("ScreenGui")
				return Value + (if Screen and not Screen.IgnoreGuiInset then GuiService:GetGuiInset().Y else 0)
			end)

			if Ok then
				Top = Result
			elseif not Said then
				Said = true
				warn(`[Citadelle] notification position: {Result}`)
			end

			task.wait(0.2)
		end
	end)

	Base.Window.NotifyLimit = function()
		return Top
	end
	Base.OnCleanup(function()
		Base.Window.NotifyLimit = nil
	end)

	--// Low health
	-- Once when health drops under the set share, and again only after it has been back above it
	Tracker.NewThread(function()
		local Warned = false

		while true do
			task.wait(0.25)

			local Ok, Share, Left = pcall(function()
				local Current = Game.Classes.Players.get()
				local Health = Current and Current.Character and Current.Character.Health
				local Value = Health and Health:Get()
				return Value and Value / math.max(Health.Max or 100, 1), Value
			end)

			if Ok and Share and Share > 0 then
				local Threshold = States["Misc/LowHealth/Threshold"].Value / 100

				if Share >= Threshold + 0.1 then
					Warned = false
				elseif Share < Threshold and not Warned and States["Misc/LowHealth"].Value then
					Warned = true
					Notify({ Text = `Low health: {math.round(Left)} left`, Icon = "info" })
				end
			else
				Warned = false
			end
		end
	end)

	--// Nearby players
	-- Said once when someone comes within Range of you, and not again for them until they have left it and a while has
	-- passed. People in your squad are not counted.
	Tracker.NewThread(function()
		local Inside, Last = {}, {}

		while true do
			task.wait(0.5)

			local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
			local Range = States["Misc/NearbyPlayer/Range"].Value
			local Now = os.clock()

			for _, Player in Players:GetPlayers() do
				local Root = Player ~= LocalPlayer and Mine and Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
				local Distance = Root and (Root.Position - Mine.Position).Magnitude

				if Distance and Distance <= Range then
					if not Inside[Player] then
						Inside[Player] = true

						local Squad = false
						pcall(function()
							Squad = Game.Interface.PlayerList:IsSquadCharacter(Player.Character)
						end)

						if States["Misc/NearbyPlayer"].Value and not Squad and Now - (Last[Player] or -math.huge) > 30 then
							Last[Player] = Now
							Notify({ Text = `{PlayerName(Player)} is nearby  |  {math.round(Distance)} studs`, Icon = "user" })
						end
					end
				else
					Inside[Player] = nil
				end
			end
		end
	end)

	--// Anti AFK
	-- The game has no idle kick of its own (nothing in the client watches for it), only Roblox's 20 minute one, which
	-- fires Idled first. Any input from VirtualUser resets that timer.
	Tracker.Connection(LocalPlayer.Idled:Connect(function()
		if States["Misc/AntiAFK"].Value then
			pcall(function()
				VirtualUser:CaptureController()
				VirtualUser:ClickButton2(Vector2.zero)
			end)
		end
	end))

	--// Join alerts
	Tracker.Connection(Players.PlayerAdded:Connect(function(Player)
		if States["Misc/JoinAlerts"].Value then
			Notify(`{PlayerName(Player)} joined`, "user")
		end
	end))

	Tracker.Connection(Players.PlayerRemoving:Connect(function(Player)
		if States["Misc/JoinAlerts"].Value and Player ~= LocalPlayer then
			Notify(`{PlayerName(Player)} left`, "user")
		end
	end))

	--// Staff
	-- Configs/Staff (the module the game's own player list uses) turns a player into a rank: the role they hold in AR2's
	-- staff group (Contractor, Moderator, Senior Moderator, Administrator, Chief Administrator, Developer), "Tester" for
	-- the testers group, or nothing. It asks Roblox for the role, which can take a moment, so each player is looked at on
	-- a thread of its own. Players are looked at when they join and every few seconds after, so a lookup that failed is
	-- tried again. Ranks is shared with the staff list in Utility (Game.StaffRanks), which shows whoever is in it, and the
	-- alert is separate from the lookup: switching it on announces staff who were found earlier too.
	local Ranks, Resolved, Looking, Alerted = {}, {}, {}, {}
	local Failed = {} -- when a lookup last failed, so a failing one is retried every few seconds and not every pass
	local RetryAfter = 4
	Game.StaffRanks = Ranks

	local function Announce()
		if not States["Misc/Staff/Alert"].Value then
			return
		end

		for Player, Rank in Ranks do
			if not Alerted[Player] then
				Alerted[Player] = true
				Notify({ Text = `Staff in the server: {PlayerName(Player)}, {Rank}`, Icon = "user" })

				if States["Misc/Staff/Leave"].Value then
					LocalPlayer:Kick(`Left because a staff member is here: {PlayerName(Player)}, {Rank}`)
				end
			end
		end
	end

	local function LookAt(Player)
		if Player == LocalPlayer or Resolved[Player] or Looking[Player] or os.clock() - (Failed[Player] or -math.huge) < RetryAfter then
			return
		end

		Looking[Player] = true

		local Ok, Rank = pcall(Game.Configs.Staff, Player)
		Looking[Player] = nil

		-- left while the lookup ran, or the lookup failed: a failed one is not final, the next pass tries again
		if not Ok or not Player.Parent then
			Failed[Player] = os.clock()
			return
		end

		Resolved[Player] = true

		if Rank then
			Ranks[Player] = Rank

			local List = Game.StaffList
			if List then
				List:SetTag(Player, Rank, true, true)
				List:Refresh()
			end
		end

		Announce()
	end

	-- Run when the alert is switched on: everyone is looked at again, and the staff already found are announced afresh
	-- (also those announced before it was last switched off), so the alert never depends on the next pass
	Game.StaffCheck = function()
		table.clear(Alerted)

		for _, Player in Players:GetPlayers() do
			task.spawn(LookAt, Player)
		end

		Announce()
	end
	Base.OnCleanup(function()
		Game.StaffCheck = nil
	end)

	Tracker.Connection(Players.PlayerAdded:Connect(function(Player)
		task.spawn(LookAt, Player)
	end))

	Tracker.Connection(Players.PlayerRemoving:Connect(function(Player)
		Resolved[Player], Looking[Player], Ranks[Player], Alerted[Player], Failed[Player] = nil, nil, nil, nil, nil
	end))

	Tracker.NewThread(function()
		while true do
			for _, Player in Players:GetPlayers() do
				-- someone already looked up is not worth a thread; failed ones wait out RetryAfter inside LookAt
				if not Resolved[Player] and Player ~= LocalPlayer then
					task.spawn(LookAt, Player)
				end
			end
			Announce()
			task.wait(1)
		end
	end)

	-- The rank on a row is a tag of the list, set once when the player is looked up, and the list can be reset from
	-- the menu, which clears every tag. Looked-up players are not looked up again, so nothing put the ranks back. This
	-- puts back any that are missing, four times a second: setting a tag that is already there changes nothing and costs
	-- nothing, and the list is only redrawn when something was missing.
	Tracker.NewThread(function()
		while true do
			task.wait(0.25)

			local List = Game.StaffList
			if List then
				local Missing = false

				for Player, Rank in Ranks do
					if Player.Parent and List:SetTag(Player, Rank, true, true) then
						Missing = true
					end
				end

				if Missing then
					List:Refresh()
				end
			end
		end
	end)

	--// Fast respawn
	-- Dying has two waits. First the corpse camera (Abstracts/Cameras/Corpse) plays for 10 seconds, then
	-- Interface/DeathScreen:Start shows the death screen, where the Respawn button ("leave" there) fades to black, tells
	-- the server "Death Sequence Complete" and runs Classes/Players.playButtonPress, which waits for the world and sends
	-- "Spawn In Character". The game has a QuickRespawn setting too, but it only skips the cause of death and then opens
	-- the Home menu, where Play still has to be pressed.
	-- Here the corpse camera is moved ahead so it ends after Death Camera seconds, and DeathScreen.Start, which the game
	-- calls through the table at that moment, does the Respawn button's steps itself. Nothing is hooked: the one field
	-- is replaced and put back.
	-- Whether the server lets you spawn that early is its call. If no character has arrived after Timeout seconds the
	-- normal death screen is shown, so a refusal never leaves you on a black screen.
	local DeathScreen = Game.Interface.DeathScreen
	local OriginalStart = DeathScreen.Start
	local Timeout = 12

	local function Respawn(Screen, ...)
		local Current = Game.Classes.Players.get()
		local Arguments = table.pack(...)

		-- what the death screen clears when it opens
		pcall(function() Game.Interface.DamageCorners:Clear() end)
		pcall(function() Game.Interface.Unlock:ClearQueue() end)

		pcall(function() Game.Interface.Fade:Fade(0, 0.3):Wait() end)
		pcall(function() Game.Libraries.Network:Fetch("Death Sequence Complete") end)

		task.delay(Timeout, function()
			if not Current.Character and DeathScreen.Start ~= OriginalStart then
				Notify("Respawning took too long, here is the death screen.", "info")
				OriginalStart(Screen, table.unpack(Arguments, 1, Arguments.n))
			end
		end)

		Game.Classes.Players.playButtonPress()
	end

	DeathScreen.Start = function(Screen, ...)
		if not States["Misc/FastRespawn"].Value then
			return OriginalStart(Screen, ...)
		end

		task.spawn(Respawn, Screen, ...)
	end

	Base.OnCleanup(function()
		if DeathScreen.Start ~= OriginalStart then
			DeathScreen.Start = OriginalStart
		end
	end)

	--// Fix respawn screen
	-- Classes/Players.playButtonPress covers the screen with the Fade interface ("Loading character...") and then waits,
	-- with no limit, for the character to be added. When the server never answers "Spawn In Character", or the character
	-- model never reaches this client (the "Load Character" handler waits for it just as long), the cover stays up for
	-- good. This takes the cover and its text away. With a character in the world that is all there is to do. Without one
	-- the game's own Home menu is opened, with its Play button pointed at the same spawn, so the spawn can be asked for again.
	-- If the server then still does not place you, nothing on this side can: that is its call.
	Game.FixRespawn = function()
		pcall(function() Game.Interface.Fade:SetText("") end)
		pcall(function() Game.Interface.Fade:Fade(1, 0.3) end)

		local Current = Game.Classes.Players.get()

		if Current and Current.Character then
			pcall(function() Game.Libraries.Cameras:SetCurrent("Character") end)
			Notify("You are in the world. The loading screen is cleared.", "info")
			return
		end

		local Ok, Error = pcall(function()
			Game.Interface.MainMenu:Start("Home", Game.Classes.Players.playButtonPress)
		end)

		if Ok then
			Notify("No character yet. Press Play to spawn again.", "info")
		else
			warn("[Citadelle] fix respawn screen:", Error)
			Notify("The loading screen is cleared, but the menu would not open.", "info")
		end
	end

	Base.OnCleanup(function()
		Game.FixRespawn = nil
	end)

	-- the corpse camera ends once (now - StartTime) / Length reaches 1, Length being 10 seconds, or 1 with QuickRespawn
	Tracker.Connection(RunService.Heartbeat:Connect(function()
		if not States["Misc/FastRespawn"].Value then
			return
		end

		local Ok, Camera = pcall(Game.Libraries.Cameras.GetCamera, Game.Libraries.Cameras, "Corpse")

		if Ok and Camera and Camera.Enabled and Camera.StartTime then
			local Length = Game.Configs.Globals.QuickRespawn and 1 or 10
			local Latest = os.clock() - Length + States["Misc/FastRespawn/Delay"].Value

			if Camera.StartTime > Latest then
				Camera.StartTime = Latest
			end
		end
	end))

	--// Frame rate and ping
	-- Shown in the menu's watermark, as its last segment.
	local Frames, Elapsed = 0, 0

	-- Roblox's own round trip to the server, in milliseconds
	local DataPing = Stats.Network.ServerStatsItem:FindFirstChild("Data Ping")

	Tracker.Connection(RunService.RenderStepped:Connect(function(Delta)
		Frames += 1
		Elapsed += Delta

		-- counted over half a second so the number is readable
		if Elapsed < 0.5 then
			return
		end

		local FrameRate = math.round(Frames / Elapsed)
		Frames, Elapsed = 0, 0

		local Parts = {}
		if States["Misc/FrameRate"].Value then
			table.insert(Parts, `{FrameRate} fps`)
		end
		if States["Misc/Ping"].Value then
			local Ok, Value = pcall(function()
				return if DataPing then DataPing:GetValue() else LocalPlayer:GetNetworkPing() * 2000
			end)
			table.insert(Parts, `{if Ok then math.round(Value) else 0} ms`)
		end

		Base.Window:SetWatermarkStats(table.concat(Parts, "  |  "))
	end))

	Base.OnCleanup(function()
		Base.Window:SetWatermarkStats("")
	end)
end
