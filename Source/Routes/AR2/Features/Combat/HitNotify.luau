local Players = game:GetService("Players")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local Stats = game:GetService("Stats")

local DefaultMax = 100 -- the game's health bar is a Stats object, 0 to 100
local ForgetAfter = 30 -- seconds without a hit before a player is counted as healed
local MaxDistance = 10 -- how close a player has to be to the hit position to be the one who was hit

-- When one of your bullets hurts something, the server sends "Bullet Damage" with where it happened and how much. The
-- game keeps its handlers for network events in a table (an upvalue of Network.Add) and calls them by name, so the
-- entry is wrapped here instead of hooking any function: the game's own handler still runs first.
return function(self)
	local Handlers

	for _, Value in debug.getupvalues(Game.Libraries.Network.Add) do
		if type(Value) == "table" and rawget(Value, "Bullet Damage") then
			Handlers = Value
			break
		end
	end

	if not Handlers then
		warn("[Citadelle] hit notifications: could not find the network handlers")
		return
	end

	local Totals = {}

	-- the player a hit position belongs to, nothing for zombies and everything else
	local function Victim(Position)
		local Closest, Best = nil, MaxDistance

		for _, Player in Players:GetPlayers() do
			local Root = Player ~= LocalPlayer and Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")

			if Root then
				local Distance = (Root.Position - Position).Magnitude

				if Distance < Best then
					Closest, Best = Player, Distance
				end
			end
		end

		return Closest
	end

	-- the most health a character can have, from your own character
	local function MaxHealth()
		local Current = Game.Classes.Players.get()
		local Health = Current and Current.Character and Current.Character.Health
		return Health and Health.Max or DefaultMax
	end

	-- the damage you have done to Player lately, started again after a quiet spell (they have likely healed) or
	-- once they have a new character (they died and spawned again)
	local function Recent(Player)
		local Total = Totals[Player]
		if Total and (os.clock() - Total.Time > ForgetAfter or Total.Character ~= Player.Character) then
			Totals[Player] = nil
			return nil
		end
		return Total
	end

	-- Estimated health of another player, as a share of full, for the ESP. The server only sends health for your own
	-- squad, so this is the maximum minus what your bullets did: other people's damage, bleeding and healing are not seen.
	Game.EstimateHealth = function(Player)
		local Total = Recent(Player)
		return math.clamp(1 - (if Total then Total.Damage else 0) / MaxHealth(), 0, 1)
	end

	local function Report(Position, Damage)
		if type(Damage) ~= "number" or Damage <= 0 then
			return
		end

		local Player = Victim(Position)
		if not Player then
			return
		end

		-- counted whether or not notifications are on, the ESP health bar reads it too
		local Total = Recent(Player)
		if not Total then
			Total = { Damage = 0, Time = os.clock(), Character = Player.Character }
			Totals[Player] = Total
		end

		Total.Damage += Damage
		Total.Time = os.clock()

		if not States["Combat/Visuals/HitNotify"].Value then
			return
		end

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Theirs = Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
		local Distance = Mine and Theirs and (Mine.Position - Theirs.Position).Magnitude or 0

		Base.Notify({
			Text = string.format(
				"Hit %s for %d  |  %d left  |  %d studs",
				Player.Name,
				math.round(Damage),
				math.max(math.round(MaxHealth() - Total.Damage), 0),
				math.round(Distance)
			),
			Icon = "target",
		})
	end

	--// Rejected shots
	-- Every impact the game reports is sent to the server, which works out whether it was a real hit and, if it was,
	-- answers with "Bullet Damage" for the shooter. A rejection has no message of its own: the answer just never comes.
	-- So each impact on a player is kept here until a damage answer lands near it, and one that is still unanswered after
	-- the ping and a second or so is reported as rejected. It cannot tell a rejected hit from one that did no damage (a
	-- squad mate, someone already down), so those two read the same.
	local Pending = {}
	local Rejected = {} -- Player = { Count, Distance }
	local NextRejectNotice = {}
	local AnswerReach = 15 -- the damage answer is sent for where the hit landed; this far from the shot still counts
	local PlayerReach = 7 -- an impact this close to a player's body was a shot at them
	local NoticeEvery = 2 -- seconds between notices about the same player, the count in them adds up meanwhile

	Game.ShotSent = function(Position)
		if typeof(Position) ~= "Vector3" or not States["Combat/Visuals/RejectNotify"].Value then
			return
		end

		local Target, Best = nil, PlayerReach

		for _, Player in Players:GetPlayers() do
			local Root = Player ~= LocalPlayer and Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
			local Distance = Root and (Root.Position - Position).Magnitude

			if Distance and Distance < Best then
				Target, Best = Player, Distance
			end
		end

		if not Target then
			return
		end

		local Squad = false
		pcall(function()
			Squad = Game.Interface.PlayerList:IsSquadCharacter(Target.Character)
		end)

		if Squad then
			return
		end

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		table.insert(Pending, {
			Time = os.clock(),
			Position = Position,
			Player = Target,
			Distance = Mine and (Mine.Position - Position).Magnitude or 0,
		})

		if #Pending > 60 then
			table.remove(Pending, 1)
		end
	end

	-- a damage answer: the shot it belongs to is the nearest unanswered one
	local function Answered(Position)
		local Nearest, Best = nil, AnswerReach

		for Index, Entry in Pending do
			local Distance = (Entry.Position - Position).Magnitude

			if Distance < Best then
				Nearest, Best = Index, Distance
			end
		end

		if Nearest then
			table.remove(Pending, Nearest)
		end
	end

	Tracker.NewThread(function()
		while true do
			task.wait(0.25)

			local Ok, Ping = pcall(function()
				return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
			end)
			local Wait = 1 + (Ok and Ping or 100) * 2 / 1000
			local Now = os.clock()

			for Index = #Pending, 1, -1 do
				local Entry = Pending[Index]

				if Now - Entry.Time > Wait then
					table.remove(Pending, Index)

					local Total = Rejected[Entry.Player]
					if not Total then
						Total = { Count = 0, Distance = 0 }
						Rejected[Entry.Player] = Total
					end

					Total.Count += 1
					Total.Distance = Entry.Distance
				end
			end

			for Player, Total in Rejected do
				if not Player.Parent then
					Rejected[Player] = nil
				elseif Now >= (NextRejectNotice[Player] or 0) then
					NextRejectNotice[Player] = Now + NoticeEvery
					Rejected[Player] = nil

					if States["Combat/Visuals/RejectNotify"].Value then
						Base.Notify({
							Text = string.format(
								"Server rejected %s on %s  |  %d studs",
								if Total.Count > 1 then `{Total.Count} hits` else "your hit",
								Player.Name,
								math.round(Total.Distance)
							),
							Icon = "bullet",
						})
					end
				end
			end
		end
	end)

	local Original = Handlers["Bullet Damage"]

	local function Wrapped(Key, Position, Damage, Color)
		-- the game's own handler first, a failure here must never get in its way
		local Results = table.pack(Original(Key, Position, Damage, Color))
		if typeof(Position) == "Vector3" then
			pcall(Answered, Position)
		end
		pcall(Report, Position, Damage)

		return table.unpack(Results, 1, Results.n)
	end

	Handlers["Bullet Damage"] = Wrapped

	Tracker.Connection(Players.PlayerRemoving:Connect(function(Player)
		Totals[Player] = nil
	end))

	Base.OnCleanup(function()
		Game.ShotSent = nil
		Game.EstimateHealth = nil
		if Handlers["Bullet Damage"] == Wrapped then
			Handlers["Bullet Damage"] = Original
		end
	end)
end
