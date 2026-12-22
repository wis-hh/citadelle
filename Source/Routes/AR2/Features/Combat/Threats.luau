local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local Near = 10 -- studs from your head a shot has to pass to count as at you
local Remember = 10 -- seconds a shooter is remembered for the Retaliate priority
local ArrowTime = 2.5 -- seconds the arrow towards them stays
local TellEvery = 5 -- seconds between two notices about the same shooter

-- Two things the game already tells your client, so nothing more is asked of or sent to the server:
--   "Replicate Shot" (shooter, weapon, where from, which way, ...): every shot someone else fires, which is how their
--     tracers and sounds are drawn. A shot whose path passes close to your head is one at you: Shot At Warning and the
--     Retaliate priority.
--   "Killed By Player" (who, ...): what the death screen shows. Mark Killer.
return function(self)
	local Handlers

	for _, Value in debug.getupvalues(Game.Libraries.Network.Add) do
		if type(Value) == "table" and rawget(Value, "Replicate Shot") then
			Handlers = Value
			break
		end
	end

	if not Handlers then
		warn("[Citadelle] shot warning: could not find the network handlers")
		return
	end

	-- the spectate feature listens to shots too: whichever of us is on top at unload, ours does nothing from then on
	local Unloaded = false

	-- the game's own handler first, with everything it was given: a failure of ours must never get in its way
	local function Listen(Name, React)
		local Original = Handlers[Name]
		if not Original then
			warn("[Citadelle] no network handler " .. Name)
			return
		end

		local function Wrapped(...)
			local Results = table.pack(Original(...))
			local Ok, Problem = true, nil
			if not Unloaded then
				Ok, Problem = pcall(React, ...)
			end
			if not Ok then
				warn(`[Citadelle] {Name}:`, Problem)
			end
			return table.unpack(Results, 1, Results.n)
		end

		Handlers[Name] = Wrapped
		Base.OnCleanup(function()
			if Handlers[Name] == Wrapped then
				Handlers[Name] = Original
			end
		end)
	end

	--// Shots at you
	local ShotAt = {} -- player -> os.clock() of their last shot past you
	local Told = {} -- player -> os.clock() of the last notice about them
	local Arrows = {} -- player -> { Drawing, From, Until }

	-- when this player last shot at you, nil when not lately (Game.PriorityScore "Retaliate")
	Game.ShotAtBy = function(Player)
		local At = ShotAt[Player]
		return if At and os.clock() - At < Remember then At else nil
	end

	local function MyHead()
		local Model = LocalPlayer.Character
		return Model and (Model:FindFirstChild("Head") or Model:FindFirstChild("HumanoidRootPart"))
	end

	-- how close a shot from Origin along Direction comes to Point, falling as it goes; nil when it goes the other way
	local function Misses(Origin, Direction, Point, Weapon)
		local Way = Direction.Unit
		local Along = (Point - Origin):Dot(Way)
		if Along <= 0 then
			return nil
		end

		local Path = Origin + Way * Along
		local Data = Game.Configs.ItemData[Weapon]
		local Speed = type(Data) == "table" and Data.FireConfig and (Data.FireConfig.MuzzleVelocity or 0)
		if Speed and Speed > 0 then
			local Time = Along / (Speed * Game.Configs.Globals.MuzzleVelocityMod)
			Path += Vector3.new(0, Game.Configs.Globals.ProjectileGravity * Time * Time, 0)
		end

		return (Path - Point).Magnitude
	end

	local function Friend(Player)
		local Model = Player.Character
		if Targeting.IsSpared(Player, Model) then
			return true
		end
		local Ok, Squad = pcall(Game.Interface.PlayerList.IsSquadCharacter, Game.Interface.PlayerList, Model)
		return Ok and Squad == true
	end

	local function Warn(Player, Origin, Studs)
		local Arrow = Arrows[Player]
		if not Arrow then
			local Triangle = Drawing.new("Triangle")
			Triangle.Filled = true
			Triangle.Visible = false
			Arrow = { Drawing = Triangle }
			Arrows[Player] = Arrow
		end
		Arrow.From, Arrow.Until = Origin, os.clock() + ArrowTime

		if os.clock() - (Told[Player] or -math.huge) >= TellEvery then
			Told[Player] = os.clock()
			Base.Notify(`{Player.Name} is shooting at you, {math.round(Studs)} studs`, "info")
		end
	end

	Listen("Replicate Shot", function(Shooter, Weapon, Origin, Direction)
		if typeof(Shooter) ~= "Instance" or Shooter == LocalPlayer or typeof(Origin) ~= "Vector3" or typeof(Direction) ~= "Vector3" then
			return
		end

		local Head = MyHead()
		local Miss = Head and Misses(Origin, Direction, Head.Position, Weapon)
		if not Miss or Miss > Near or Friend(Shooter) then
			return
		end

		ShotAt[Shooter] = os.clock()

		if States["Misc/ShotWarning"].Value then
			Warn(Shooter, Origin, (Origin - Head.Position).Magnitude)
		end
	end)

	--// Your killer
	local Killer = nil
	local Label = nil

	local function HideLabel()
		if Label then
			Label.Visible = false
		end
	end

	Listen("Killed By Player", function(Player)
		if typeof(Player) ~= "Instance" or Player == LocalPlayer then
			return
		end

		Killer = Player
		if States["Visuals/Players/Killer"].Value then
			Base.Notify(`Killed by {Player.Name}: they are marked.`, "info")
		end
	end)

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Camera = workspace.CurrentCamera

		if next(Arrows) then
			local Middle = Camera.ViewportSize / 2
			local Color = States["Misc/ShotWarning"].Color.Value

			for Player, Arrow in Arrows do
				if os.clock() > Arrow.Until or not States["Misc/ShotWarning"].Value then
					Arrow.Drawing:Remove()
					Arrows[Player] = nil
					continue
				end

				-- which way round the screen: ahead is up, their right is right
				local Offset = Camera.CFrame:VectorToObjectSpace(Arrow.From - Camera.CFrame.Position)
				local Angle = math.atan2(Offset.X, -Offset.Z)
				local Way = Vector2.new(math.sin(Angle), -math.cos(Angle))
				local Across = Vector2.new(-Way.Y, Way.X)

				Arrow.Drawing.PointA = Middle + Way * 150
				Arrow.Drawing.PointB = Middle + Way * 128 + Across * 10
				Arrow.Drawing.PointC = Middle + Way * 128 - Across * 10
				Arrow.Drawing.Color = Color
				Arrow.Drawing.Visible = true
			end
		end

		if not Killer or not States["Visuals/Players/Killer"].Value then
			HideLabel()
			return
		end

		local Model = Killer.Character
		local Head = Model and (Model:FindFirstChild("Head") or Model:FindFirstChild("HumanoidRootPart"))
		if not Head then
			HideLabel()
			return
		end

		local Screen, OnScreen = Camera:WorldToViewportPoint(Head.Position + Vector3.new(0, 2.5, 0))
		if not OnScreen then
			HideLabel()
			return
		end

		if not Label then
			Label = Drawing.new("Text")
			Label.Center = true
			Label.Outline = true
			Label.Size = 14
		end
		Label.Text = `YOUR KILLER [{math.round((Head.Position - Camera.CFrame.Position).Magnitude)}]`
		Label.Color = States["Visuals/Players/Killer"].Color.Value
		Label.Position = Vector2.new(Screen.X, Screen.Y - 14)
		Label.Visible = true
	end))

	Tracker.Connection(Players.PlayerRemoving:Connect(function(Player)
		ShotAt[Player], Told[Player] = nil, nil
		if Player == Killer then
			Killer = nil
		end
	end))

	Base.OnCleanup(function()
		Unloaded = true
		for _, Arrow in Arrows do
			Arrow.Drawing:Remove()
		end
		table.clear(Arrows)
		if Label then
			Label:Remove()
			Label = nil
		end
		Game.ShotAtBy = nil
	end)
end
