local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Support = require("@core/Support")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local Near = 10 -- studs from your head a shot has to pass to count as at you
local Remember = 10 -- seconds a shooter is remembered for the Retaliate priority
local ArrowTime = 2.5 -- seconds the arrow towards them stays
local TellEvery = 5 -- seconds between two notices about the same shooter
local LongestReload = 30 -- seconds, a reload is never flagged for longer whatever the message says
local LongFall = 0.7 -- seconds of falling that end a reload (Abstracts/ItemInitializers/Firearm)

-- What the game already tells your client, so nothing more is asked of or sent to the server:
--   "Replicate Shot" (shooter, weapon, where from, which way, ...): every shot someone else fires, which is how their
--     tracers and sounds are drawn. A shot whose path passes close to your head is one at you: Shot At Warning and the
--     Retaliate priority.
--   "Killed By Player" (who, ...): what the death screen shows. Mark Killer.
--   "Animator Action Run" (model, action, ...): an animation another character is to play. "Play Firearm Reload" (gun,
--     config) is the only way their reload can reach your client, nothing in their replicated states says it.
return function(self)
	local Handlers

	for _, Value in Support.GetUpvalues(Game.Libraries.Network.Add) do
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

	--// Reloading
	-- No message says a reload ran out, so it is timed here the way the animator plays it, and ended early by what ends
	-- one in their game: the animator's "Stop Firearm Reload", a shot, another item in hand, aiming, swimming, a fall.
	local Reloads = {} -- model -> { Gun, Until, Seen, Zooming, Falling }

	-- the third person keyframes' length, plus one more turn of the loop for each extra round of a gun loaded one at a time
	local function ReloadSeconds(Gun, Config): number?
		local Data = Game.Configs.ItemData[Gun]
		local Case = type(Data) == "table" and Data.ReloadData
			and Data.ReloadData[type(Config) == "table" and Config.ReloadCase or "Default"]
		local Frames = Case and Case.ThirdPerson
		if not Frames then
			return nil
		end

		local Length, LoopStart, LoopEnd = 0, nil, nil
		for _, Frame in Frames do
			Length = math.max(Length, Frame.Time)

			for _, Event in Frame.Events or {} do
				if Event.Name == "Loop" and Event.Value == "Start" then
					LoopStart = Frame.Time
				elseif Event.Name == "Loop" and Event.Value == "End" then
					LoopEnd = Frame.Time
				end
			end
		end

		local Loops = type(Config) == "table" and tonumber(Config.LoopCount) or 0
		if LoopStart and LoopEnd then
			Length += math.max(Loops, 0) * math.max(LoopEnd - LoopStart, 0)
		end

		return math.min(Length, LongestReload)
	end

	-- whether this character is reloading now (ESP flag, the ragebot's Reloading First)
	local function IsReloading(Model): boolean
		local Reload = Reloads[Model]
		if not Reload then
			return false
		end

		local Now = os.clock()
		local Over = Now >= Reload.Until or not Model.Parent
		local Ok, Animator = pcall(Game.Classes.Animators.find, Model)
		local Known = Ok and Animator and Animator.States

		if not Over and Known then
			local Equipped = Known.EquippedItem
			local Held = type(Equipped) == "table" and Equipped.ItemName or nil

			-- only once the gun has been seen in their hands: the state may arrive after the message
			if Held == Reload.Gun then
				Reload.Seen = true
			elseif Reload.Seen then
				Over = true
			end

			-- starting to aim ends it, aiming held from before does not
			local Zooming = Known.Zooming == true
			if Zooming and Reload.Zooming == false then
				Over = true
			end
			Reload.Zooming = Zooming

			Reload.Falling = if Known.MoveState == "Falling" then Reload.Falling or Now else nil

			if Reload.Falling and Now - Reload.Falling > LongFall
				or type(Known.MoveState) == "string" and Known.MoveState:find("Swimming")
			then
				Over = true
			end
		end

		if Over then
			Reloads[Model] = nil
		end

		return not Over
	end

	Game.IsReloading = IsReloading

	Listen("Animator Action Run", function(Model, Action, Gun, Config)
		if typeof(Model) ~= "Instance" then
			return
		end

		if Action == "Stop Firearm Reload" then
			Reloads[Model] = nil
		elseif Action == "Play Firearm Reload" then
			local Now = os.clock()

			-- ones nobody asked about since they ran out
			for Other, Reload in Reloads do
				if Now >= Reload.Until then
					Reloads[Other] = nil
				end
			end

			local Seconds = type(Gun) == "string" and ReloadSeconds(Gun, Config)
			Reloads[Model] = if Seconds then { Gun = Gun, Until = Now + Seconds } else nil

			-- notes what they hold and whether they aim as it starts
			IsReloading(Model)
		end
	end)

	Listen("Replicate Shot", function(Shooter, Weapon, Origin, Direction)
		-- firing ends their reload (Abstracts/ItemInitializers/Firearm)
		if typeof(Shooter) == "Instance" and Shooter ~= LocalPlayer and Shooter.Character then
			Reloads[Shooter.Character] = nil
		end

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

	local LabelShown = false
	local LabelStuds = nil

	local function HideLabel()
		if LabelShown then
			LabelShown = false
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
		local Studs = math.round((Head.Position - Camera.CFrame.Position).Magnitude)
		if Studs ~= LabelStuds then
			LabelStuds = Studs
			Label.Text = `YOUR KILLER [{Studs}]`
		end
		Label.Color = States["Visuals/Players/Killer"].Color.Value
		Label.Position = Vector2.new(Screen.X, Screen.Y - 14)
		if not LabelShown then
			LabelShown = true
			Label.Visible = true
		end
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
		table.clear(Reloads)
		Game.IsReloading = nil
		Game.ShotAtBy = nil
	end)
end
