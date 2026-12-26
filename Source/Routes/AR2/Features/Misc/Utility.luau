local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local Base = require("@core/Base")
local Support = require("@core/Support")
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

			-- whoever left the server is forgotten
			for _, Store in { Inside, Last } do
				for Player in Store do
					if not Player.Parent then
						Store[Player] = nil
					end
				end
			end
		end
	end)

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

		-- looked at on every pass and not only for a new name, so switching it on with staff already here unloads too
		if States["Misc/Staff/Unload"].Value and next(Ranks) then
			Base.Unload()
		end
	end

	-- The lookup is game code, which can leave the thread that ran it with the game's lower permissions, and neither the
	-- staff list nor a notification can be drawn from one of those. So it runs on a thread of its own, and the answer is
	-- waited for here: that thread never resumes this one.
	local function RankOf(Player)
		local Done, Ok, Rank = false, false, nil

		task.spawn(function()
			Ok, Rank = pcall(Game.Configs.Staff, Player)
			Done = true
		end)

		while not Done do
			task.wait()
		end

		return Ok, Rank
	end

	local function LookAt(Player)
		if Player == LocalPlayer or Resolved[Player] or Looking[Player] or os.clock() - (Failed[Player] or -math.huge) < RetryAfter then
			return
		end

		Looking[Player] = true

		local Ok, Rank = RankOf(Player)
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

	--// Instant respawn
	-- Dying normally puts two things in the way: the corpse camera (Abstracts/Cameras/Corpse, 10 seconds) and then the
	-- death screen (Interface/DeathScreen:Start), whose Respawn button tells the server "Death Sequence Complete" and
	-- runs Classes/Players.playButtonPress, which waits for the world and sends "Spawn In Character".
	-- Here those two steps are taken as soon as the corpse camera starts, so neither wait happens: you look at your body
	-- until the new character is there, which switches the camera away before the death screen is due. The game has a
	-- QuickRespawn setting too, but it ends on the Home menu, where Play still has to be pressed.
	-- When the server lets you spawn is its call. Like the Respawn button this asks once: a second request makes the
	-- server send a second character. The death screen is held back meanwhile (DeathScreen.Start is replaced and put
	-- back, nothing is hooked), and if the server has sent nothing after Timeout seconds it is shown after all.
	local DeathScreen = Game.Interface.DeathScreen
	local OriginalStart = DeathScreen.Start
	local Timeout, BuildLimit = 15, 45
	local Death = nil -- the corpse camera's StartTime for the death being respawned from

	--// One character at a time
	-- The game's "Load Character" (Classes/Players.lua) unloads your character, then builds the new one, which waits for
	-- the map and the floor around it, up to 30 seconds, before you are given it. It cannot run twice at once: a second
	-- one arriving meanwhile has nothing to unload yet, both build, and whichever ends last is the one you hold. When that
	-- is the older one, which the server has replaced, you are left looking and moving at its spawn with nothing to see
	-- and no way to move, while your real character stands somewhere else. So one arriving while another is being built
	-- waits for it, and is then run as usual, which unloads the older one properly.
	local Arrived = nil -- when "Load Character" last came
	local Building, Next = nil, nil -- since when a character is being built, and the one that came meanwhile

	-- Debug builds write each spawn down in Citadelle/spawnlog.txt
	local Lines = {}
	local function Record(Text)
		if _P.cfg == "Debug" then
			table.insert(Lines, `{os.date("%X")}  {Text}`)
			while #Lines > 60 do
				table.remove(Lines, 1)
			end
			pcall(writefile, "Citadelle/spawnlog.txt", table.concat(Lines, "\n"))
		end
	end

	-- what became of a character the server sent, a while later
	local Count = 0
	local function Look(Number, Model)
		local Ok, Text = pcall(function()
			local Current = Game.Classes.Players.get()
			local Held = Current and Current.Character
			local Root = Model:FindFirstChild("HumanoidRootPart")

			return `character {Number}: in the world {Model:IsDescendantOf(workspace)}, `
				.. `anchored {Root and Root.Anchored}, the one you hold {Held ~= nil and Held.Instance == Model}, `
				.. `the one Roblox says is yours {LocalPlayer.Character == Model}`
		end)
		Record(if Ok then Text else `character {Number}: could not look: {Text}`)
	end

	local Handlers
	for _, Value in Support.GetUpvalues(Game.Libraries.Network.Add) do
		if type(Value) == "table" and type(rawget(Value, "Load Character")) == "function" then
			Handlers = Value
			break
		end
	end

	if Handlers then
		local Load = Handlers["Load Character"]

		local function Loaded(Data)
			Arrived = os.clock()

			if Building and os.clock() - Building < BuildLimit then
				Record("another character arrived while one is being built: it waits its turn")
				Next = Data
				-- should the one being built never finish
				task.delay(BuildLimit, function()
					if Next == Data then
						Next, Building = nil, nil
						Loaded(Data)
					end
				end)
				return
			end

			while Data do
				Building, Next = os.clock(), nil
				Count += 1
				local Number, Model = Count, Data.Instance
				Record(`character {Number} arrived`)

				local Ok, Error = pcall(Load, Data)

				-- the game takes its death screen away only from that screen's own button: one left up (shown before the
				-- character came) would cover the live character
				if Ok then
					pcall(function()
						local Interface = Game.Libraries.Interface
						if Interface:IsVisible("DeathScreen") then
							Interface:Hide("DeathScreen")
							Record(`character {Number}: took the death screen away`)
						end
					end)
				end

				Record(if Ok then `character {Number} built` else `character {Number} failed to build: {Error}`)
				task.delay(5, Look, Number, Model)
				task.delay(40, Look, Number, Model)

				Data = Next
				if not Ok then
					warn("[Citadelle] loading your character:", Error)
				end
			end

			Building = nil
		end

		Handlers["Load Character"] = Loaded
		Base.OnCleanup(function()
			if Handlers["Load Character"] == Loaded then
				Handlers["Load Character"] = Load
			end
		end)
	else
		warn("[Citadelle] respawn: the game's load message was not found")
	end

	local function CorpseCamera()
		local Ok, Camera = pcall(Game.Libraries.Cameras.GetCamera, Game.Libraries.Cameras, "Corpse")
		return if Ok then Camera else nil
	end

	local function Alive()
		local Current = Game.Classes.Players.get()
		return Current ~= nil and Current.Character ~= nil
	end

	local function Respawn(This)
		local Began = os.clock()

		-- the game's own steps can wait for as long as the server likes, so they run beside the timer below
		task.spawn(function()
			pcall(function() Game.Interface.DamageCorners:Clear() end)
			pcall(function() Game.Libraries.Network:Fetch("Death Sequence Complete") end)

			if Death == This and not Alive() then
				local Ok, Error = pcall(Game.Classes.Players.playButtonPress)
				if not Ok then
					warn("[Citadelle] instant respawn:", Error)
				end
			end
		end)

		while Death == This and not Alive() do
			-- once the server has sent the character, the game is given the time to build it
			if Arrived and Arrived >= Began then
				if os.clock() - Arrived >= BuildLimit then
					break
				end
			elseif os.clock() - Began >= Timeout then
				break
			end

			task.wait(0.1)
		end

		if Death == This and not Alive() then
			Death = nil
			Record("no character in time: showing the death screen")
			Notify("The server did not respawn you, here is the death screen.", "info")
			OriginalStart(DeathScreen)
		end
	end

	DeathScreen.Start = function(Screen, ...)
		local Camera = CorpseCamera()

		if States["Misc/FastRespawn"].Value and Camera and Death == Camera.StartTime then
			return
		end

		return OriginalStart(Screen, ...)
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		if not States["Misc/FastRespawn"].Value then
			return
		end

		local Camera = CorpseCamera()

		if Camera and Camera.Enabled and Camera.StartTime and Death ~= Camera.StartTime
			and os.clock() - Camera.StartTime >= States["Misc/FastRespawn/Delay"].Value
		then
			Death = Camera.StartTime
			task.spawn(Respawn, Death)
		end
	end))

	Base.OnCleanup(function()
		Death = nil
		DeathScreen.Start = OriginalStart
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

	--// Auto fix loading screen
	-- Watches the game's "Loading character..." cover (Interface/Fade, set by Players.playButtonPress). The game takes it
	-- away itself when the character arrives, and a few seconds after that is all it ever needs. So:
	--   a character is in the world but the cover is still up for ClearAfter seconds: it missed the arrival, the cover is
	--     taken away;
	--   no character after MenuAfter seconds, and none being built: the Play menu is opened (Fix Respawn Screen), so the spawn can be asked for
	--     again by hand. Whether the server then places you is its call.
	local ClearAfter, MenuAfter = 2.5, 14
	local Since, Menued = nil, false

	local function LoadingText()
		local Ok, Text = pcall(function()
			local Cover = Game.Interface.Fade.Gui.Cover
			return if Cover.Visible and Cover.GroupTransparency < 0.9 then Cover.TextCanvas.Label.Text else ""
		end)

		return if Ok then Text else ""
	end

	Tracker.NewThread(function()
		while true do
			task.wait(0.5)

			if not States["Misc/AutoFixLoading"].Value or LoadingText() ~= "LOADING CHARACTER..." then
				Since, Menued = nil, false
				continue
			end

			Since = Since or os.clock()
			local Waited = os.clock() - Since
			local Current = Game.Classes.Players.get()

			if Current and Current.Character then
				if Waited >= ClearAfter then
					Game.FixRespawn()
					Since, Menued = nil, false
				end
			elseif Waited >= MenuAfter and not Menued and not Building then
				Menued = true
				Game.FixRespawn()
			end
		end
	end)

	--// Invite blocker
	-- The game's "Prompt Invite To Squad" handler (Interface/PlayerList) calls queueSquadInvite, which keeps the invite in
	-- a list, draws its card, plays a sound and opens the squad list. A step of the game's own, ten times a second,
	-- declines every invite in that list whose ExpiresAt has passed (they get 60 seconds). So a blocked invite is put in
	-- the list already expired and with no card: the game declines it itself, with its own message from its own script.
	-- What queueSquadInvite would drop without an answer (Disable Invites on, one already waiting, one declined in the
	-- last 30 seconds) is left to the game.
	local Invite = Handlers and Handlers["Prompt Invite To Squad"]
	local Found, Queue = pcall(function()
		local Value = debug.getupvalue(Invite, 1)

		-- the three upvalues read below, in the game's order: when each was last declined, Disable Invites, the list
		assert(type(debug.getupvalue(Value, 1)) == "table")
		assert(type(debug.getupvalue(Value, 2)) == "boolean")
		assert(type(debug.getupvalue(Value, 3)) == "table")
		return Value
	end)

	if Found then
		local Stopped = false

		local function Block(Player)
			local Declined, Disabled = debug.getupvalue(Queue, 1), debug.getupvalue(Queue, 2)
			local Waiting = debug.getupvalue(Queue, 3) -- read every time: the game swaps in a new list when it empties it

			if Disabled or (Declined[Player] and os.clock() - Declined[Player] < 30) then
				return false
			end

			for _, Entry in Waiting do
				if Entry.Player == Player then
					return false
				end
			end

			table.insert(Waiting, { Player = Player, ExpiresAt = 0 })
			return true
		end

		local function Prompted(Player, ...)
			if not Stopped and Player and States["Misc/InviteBlocker"].Value then
				local Ok, Blocked = pcall(Block, Player)
				if Ok and Blocked then
					return
				elseif not Ok then
					warn("[Citadelle] invite blocker:", Blocked)
				end
			end

			return Invite(Player, ...)
		end

		Handlers["Prompt Invite To Squad"] = Prompted
		Base.OnCleanup(function()
			-- something wrapped over this one stays in place, and then this one only passes invites on
			Stopped = true
			if Handlers["Prompt Invite To Squad"] == Prompted then
				Handlers["Prompt Invite To Squad"] = Invite
			end
		end)
	else
		warn("[Citadelle] invite blocker: the game's invite handling was not found")
	end

end
