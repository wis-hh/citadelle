local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Stats = game:GetService("Stats")
local TextChatService = game:GetService("TextChatService")
local VirtualUser = game:GetService("VirtualUser")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer
local Notify = Base.Notify

-- info text: drawn with Volt's immediate drawing, as the player ESP is
local Immediate = DrawingImmediate
local Fonts = (Immediate and Immediate.Fonts) or {}
local InfoFont = Fonts.Monospace or 3
local InfoSize = 14
local CharWidth = InfoSize * 0.6 -- the monospace font is about this wide per character, used to right align
local Margin = 14
local TopInset = 64 -- below Roblox's top bar
local White, Black = Color3.new(1, 1, 1), Color3.new(0, 0, 0)

-- mute spam
local RepeatLimit, RepeatWindow = 3, 30 -- the same message this many times in this many seconds
local FloodLimit, FloodWindow = 6, 10 -- or this many messages of any kind

local function PlayerName(Player)
	return if Player.DisplayName ~= Player.Name then `{Player.DisplayName} (@{Player.Name})` else Player.Name
end

return function(self)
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

	--// Frame rate and ping
	local Frames, Elapsed, FrameRate = 0, 0, 0
	local Ping = 0
	local InfoText = nil

	-- Roblox's own round trip to the server, in milliseconds
	local DataPing = Stats.Network.ServerStatsItem:FindFirstChild("Data Ping")

	Tracker.Connection(RunService.RenderStepped:Connect(function(Delta)
		Frames += 1
		Elapsed += Delta

		-- counted over half a second so the number is readable
		if Elapsed >= 0.5 then
			FrameRate = math.round(Frames / Elapsed)
			Frames, Elapsed = 0, 0

			local Ok, Value = pcall(function()
				return if DataPing then DataPing:GetValue() else LocalPlayer:GetNetworkPing() * 2000
			end)
			Ping = if Ok then math.round(Value) else 0
		end

		local Parts = {}
		if States["Misc/FrameRate"].Value then
			table.insert(Parts, `{FrameRate} fps`)
		end
		if States["Misc/Ping"].Value then
			table.insert(Parts, `{Ping} ms`)
		end
		InfoText = if #Parts > 0 then table.concat(Parts, "  |  ") else nil
	end))

	if Immediate then
		local Paint = Immediate.GetPaint(3):Connect(function()
			local Text = InfoText
			local Camera = workspace.CurrentCamera
			if not Text or not Camera then
				return
			end

			local Screen = Camera.ViewportSize
			local Where = States["Misc/InfoPosition"].Value
			local Width = #Text * CharWidth

			local Position = if Where == "Top Right" then Vector2.new(Screen.X - Margin - Width, TopInset)
				elseif Where == "Bottom Left" then Vector2.new(Margin, Screen.Y - Margin - InfoSize)
				else Vector2.new(Margin, TopInset)

			Immediate.OutlinedText(Position, InfoFont, InfoSize, White, 1, Black, 1, Text, false)
		end)

		Base.OnCleanup(function()
			pcall(function()
				Paint:Disconnect()
			end)
		end)
	else
		warn("[Citadelle] frame rate and ping: this executor has no DrawingImmediate")
	end

	--// Keep chat open
	-- Interface/Chat closes the chat window (StarterGui "ChatActive") when you aim, with its "Chat Auto Hide" setting
	-- on "When aiming", and you can close it yourself. It is opened again whenever the game is showing chat at all:
	-- the game turns ChatWindowConfiguration off in the main menu and on the death screen, and that is left alone.
	local ChatWindow = TextChatService:FindFirstChild("ChatWindowConfiguration")

	Tracker.NewThread(function()
		while true do
			task.wait(0.25)

			if States["Misc/ChatHistory"].Value and ChatWindow and ChatWindow.Enabled then
				local Ok, Active = pcall(StarterGui.GetCore, StarterGui, "ChatActive")
				if Ok and Active == false then
					pcall(StarterGui.SetCore, StarterGui, "ChatActive", true)
				end
			end
		end
	end)

	--// Mute spam and chat notifications
	-- Chat is TextChatService. Muting goes through the game's own Chat:SetPlayerMuted, the same call as the mute button
	-- in its player list: the server stops sending you that player's messages, and the player list can unmute them.
	local Chat = Game.Interface.Chat
	local History = {}

	local function IsSpam(Player, Text)
		local Now = os.clock()
		local Entry = History[Player.UserId]
		if not Entry then
			Entry = {}
			History[Player.UserId] = Entry
		end

		table.insert(Entry, { Time = Now, Text = string.lower((string.gsub(Text, "%s+", " "))) })

		-- only what is inside the longer window is kept
		while Entry[1] and Now - Entry[1].Time > math.max(RepeatWindow, FloodWindow) do
			table.remove(Entry, 1)
		end

		local Repeats, Recent = 0, 0
		local Latest = Entry[#Entry].Text

		for _, Message in Entry do
			if Now - Message.Time <= RepeatWindow and Message.Text == Latest then
				Repeats += 1
			end
			if Now - Message.Time <= FloodWindow then
				Recent += 1
			end
		end

		return Repeats >= RepeatLimit or Recent >= FloodLimit
	end

	Tracker.Connection(Players.PlayerRemoving:Connect(function(Player)
		History[Player.UserId] = nil
	end))

	Tracker.Connection(TextChatService.MessageReceived:Connect(function(Message)
		local Source = Message.TextSource
		if not Source or Source.UserId == LocalPlayer.UserId then
			return
		end

		local Player = Players:GetPlayerByUserId(Source.UserId)
		local Text = Message.Text or ""

		if Player and States["Misc/MuteSpam"].Value and IsSpam(Player, Text) then
			if not Chat:IsPlayerMuted(Player) then
				Chat:SetPlayerMuted(Player, true)
				Notify(`Muted {PlayerName(Player)} for spam`, "info")
			end
			return
		end

		if States["Misc/ChatNotify"].Value then
			local Channel = Message.TextChannel and Message.TextChannel.Name
			local Name = if Player then Player.Name else Source.Name
			Notify({ Text = if Channel then `[{Channel}] {Name}: {Text}` else `{Name}: {Text}`, Icon = "info", Duration = 5 })
		end
	end))
end
