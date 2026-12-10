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

	local function Report(Position, Damage)
		if not States["Combat/Visuals/HitNotify"].Value or type(Damage) ~= "number" or Damage <= 0 then
			return
		end

		local Player = Victim(Position)
		if not Player then
			return
		end

		-- the most health a character can have, from your own character
		local Current = Game.Classes.Players.get()
		local Max = Current and Current.Character and Current.Character.Health and Current.Character.Health.Max or DefaultMax

		-- health left is the maximum minus everything you have done to them lately
		local Now = os.clock()
		local Total = Totals[Player]

		if not Total or Now - Total.Time > ForgetAfter then
			Total = { Damage = 0, Time = Now }
			Totals[Player] = Total
		end

		Total.Damage += Damage
		Total.Time = Now

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Theirs = Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
		local Distance = Mine and Theirs and (Mine.Position - Theirs.Position).Magnitude or 0

		Base.Notify({
			Text = string.format(
				"Hit %s for %d  |  %d left  |  %d studs",
				Player.Name,
				math.round(Damage),
				math.max(math.round(Max - Total.Damage), 0),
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
		if Handlers["Bullet Damage"] == Wrapped then
			Handlers["Bullet Damage"] = Original
		end
	end)
end
