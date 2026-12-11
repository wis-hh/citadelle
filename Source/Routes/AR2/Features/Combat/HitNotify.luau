local Players = game:GetService("Players")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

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

	local Original = Handlers["Bullet Damage"]

	local function Wrapped(Key, Position, Damage, Color)
		-- the game's own handler first, a failure here must never get in its way
		local Results = table.pack(Original(Key, Position, Damage, Color))
		pcall(Report, Position, Damage)

		return table.unpack(Results, 1, Results.n)
	end

	Handlers["Bullet Damage"] = Wrapped

	Tracker.Connection(Players.PlayerRemoving:Connect(function(Player)
		Totals[Player] = nil
	end))

	Base.OnCleanup(function()
		Game.EstimateHealth = nil
		if Handlers["Bullet Damage"] == Wrapped then
			Handlers["Bullet Damage"] = Original
		end
	end)
end
