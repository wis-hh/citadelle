local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Ballistics = require("@core/Ballistics")
local Motion = require("@core/Motion")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local Black = Color3.new(0, 0, 0)
local White = Color3.new(1, 1, 1)
local MaxPitch = math.rad(80) -- the game clamps its pitch to this
local AimPriority = 9 -- the game's camera steps at render priority 10, the angles are changed just before it

local Immediate = DrawingImmediate
local Fonts = (Immediate and Immediate.Fonts) or Drawing.Fonts or {}
local TextFont = Fonts.Plex or Fonts.UI or 2
local TextSize = 14
local PaintLayer = 3

-- the body parts each "Hit Part" option of the Players tab aims at, the same as Game.GetTarget
local Body = {
	"Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
}

local HitParts = {
	Head = { Parts = { "Head", "HumanoidRootPart" } },
	Torso = { Parts = { "UpperTorso", "HumanoidRootPart" } },
	Closest = { Parts = Body, ClosestPart = true },
}

-- The game's character camera is a module that writes Camera.CFrame itself every frame, from a table { Pitch, Yaw }
-- (an upvalue of its step function) that mouse, gamepad and its own aim assist all add to. It also watches the CFrame:
-- if anything else turns it between two of its steps, the camera is shut down. So the camera is never touched here,
-- only that table is turned a little before each of its steps, exactly like moving the mouse.
-- Firing goes through the character's own input action (Actions.UseItem "Begin" / "End"), the same call the
-- game's keybind makes for the fire button.
return function(self)
	local Cameras = Game.Libraries.Cameras

	--// The game's camera angles
	local Angles, AnglesOf = nil, nil

	local function GetCamera()
		local Camera = Cameras:GetCamera("Character")
		if not Camera or Cameras:GetCurrent() ~= Camera then
			return nil, nil
		end

		local Step = Camera.Step
		if Step ~= AnglesOf then
			AnglesOf, Angles = Step, nil

			for _, Value in debug.getupvalues(Step) do
				if type(Value) == "table" and type(rawget(Value, "Pitch")) == "number" and type(rawget(Value, "Yaw")) == "number" then
					Angles = Value
					break
				end
			end

			if not Angles then
				warn("[Citadelle] camera aim: could not find the camera angles")
			end
		end

		return Camera, Angles
	end

	local function GetCharacter()
		local Current = Game.Classes.Players.get()
		return Current and Current.Character
	end

	--// Targets
	local function Alive(Model)
		local Humanoid = Model:FindFirstChildOfClass("Humanoid")
		return Model.Parent ~= nil and (not Humanoid or Humanoid.Health > 0)
	end

	-- FOV is the circle around the mouse to pick from, camera aim's own setting unless given. A pass is a look at every
	-- player with the selection checks, and the aim step, its drawing and autoshoot all ask in the same frame, so an
	-- answer is kept for a couple of frames per circle size. The part is read live, so what is aimed at never lags.
	local Looked = {}
	local LookKeep = 0.04
	local Search

	local function Select(FOV)
		local Key = FOV or false
		local Last = Looked[Key]
		local Now = os.clock()

		if Last and Now - Last.At < LookKeep then
			return Last.Target, Last.Part
		end

		local Target, Part = Search(FOV)

		if not Last then
			Last = {}
			Looked[Key] = Last
		end
		Last.At, Last.Target, Last.Part = Now, Target, Part

		return Target, Part
	end

	function Search(FOV)
		local Enabled = States["Combat/Selection/Checks"].Value
		local Priority = States["Combat/Selection/Target"].Value
		local HitPart = HitParts[States["Combat/Silent/Part"].Value] or HitParts.Head
		local Zombies = workspace:FindFirstChild("Zombies")

		return Targeting.GetClosest({
			Radius = States["Combat/Selection/Distance"].Value,
			Filters = Targeting.BuildFilters(Game.Checks, Enabled),
			FOV = FOV or States["Combat/Aim/FOV"].Value,
			Extra = if Enabled["Include Zombies"] and Zombies then Zombies:GetChildren() else nil,
			Mode = if Priority == "Near Crosshair" then "Mouse" elseif Priority == "Nearest" then "Player" else "Both",
			Parts = HitPart.Parts,
			ClosestPart = HitPart.ClosestPart,
		})
	end

	-- a sticky target stays while it is alive, on screen, in range and still passes every selection check
	local function StillValid(Target, Part)
		if not Target or not Part or Part.Parent ~= Target or not Alive(Target) then
			return false
		end

		local Player = Players:GetPlayerFromCharacter(Target)
		if Player and Player.Character ~= Target then
			return false
		end

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if not Mine or (Part.Position - Mine.Position).Magnitude > States["Combat/Selection/Distance"].Value then
			return false
		end

		local _, OnScreen = workspace.CurrentCamera:WorldToViewportPoint(Part.Position)
		if not OnScreen then
			return false
		end

		for _, Filter in Targeting.BuildFilters(Game.Checks, States["Combat/Selection/Checks"].Value) do
			if not Filter(Player, Target, Part) then
				return false
			end
		end

		return true
	end

	--// Prediction, the same as silent aim (see GetLead in Hooks.luau)
	local function GetLead(Target, Own)
		local Velocity = Motion.GetVelocity(Target)
		local Root = Target:FindFirstChild("HumanoidRootPart")
		local Flat = Vector3.new(Velocity.X, 0, Velocity.Z)

		if not Root then
			return function(Time)
				return Velocity * Time
			end
		end

		local Params = RaycastParams.new()
		Params.FilterType = Enum.RaycastFilterType.Exclude
		Params.FilterDescendantsInstances = {
			Target,
			Own,
			workspace:FindFirstChild("Effects"),
			workspace:FindFirstChild("Characters"),
			workspace:FindFirstChild("Zombies"),
		}

		local Ground = workspace:Raycast(Root.Position, Vector3.new(0, -300, 0), Params)
		local Height = if Ground then Root.Position.Y - Ground.Position.Y else math.huge

		if Height < 4.5 and Velocity.Y < 20 then
			return function(Time)
				return Flat * Time
			end
		end

		local Pull = workspace.Gravity
		local Floor = if Ground then -(Height - 3) else -math.huge

		return function(Time)
			local Rise = Velocity.Y * Time - 0.5 * Pull * Time ^ 2
			return Flat * Time + Vector3.new(0, math.max(Rise, Floor), 0)
		end
	end

	-- the point to aim at: the part, or with a gun in hand and prediction on, where the bullet has to be sent so it meets
	-- the target. The shot starts where the game starts it (Reticle.GetFirearmTargetInfo): the camera in first person,
	-- just behind the head otherwise.
	local function AimPoint(Character, Camera, Target, Part)
		local Goal = Part.Position
		local Item = Character and Character.EquippedItem

		if not Item or Item.Type ~= "Firearm" or not Item.FireConfig then
			return Goal
		end

		local Predict = States["Combat/Silent/Prediction"].Value
		local Drop = States["Combat/Silent/Drop"].Value
		if not Predict and not Drop then
			return Goal
		end

		local Origin
		if Camera and Camera.FirstPerson then
			Origin = Camera.Instance.CFrame.Position
		else
			local Head = Character.Animator and Character.Animator.BodyParts and Character.Animator.BodyParts.Head
			if not Head then
				return Goal
			end
			Origin = Head.CFrame * Vector3.new(0, 0, 0.45)
		end

		local Globals = Game.Configs.Globals
		local Speed = (Item.FireConfig.MuzzleVelocity or 0) * Globals.MuzzleVelocityMod
		local Lead = if Predict then GetLead(Target, Character.Instance) else nil
		local Gravity = if Drop then Vector3.new(0, Globals.ProjectileGravity, 0) else Vector3.zero

		local _, _, Point = Ballistics.Solve(Origin, Goal, Lead, Speed, Gravity)
		return Point or Goal
	end

	--// Camera aim
	local Locked, LockedPart = nil, nil

	RunService:BindToRenderStep("Citadelle Aim", AimPriority, function(Delta)
		if not States["Combat/Aim/Enabled"].Value then
			Locked, LockedPart = nil, nil
			return
		end

		local Character = GetCharacter()
		local Camera, Table = GetCamera()

		if not Character or not Camera or not Table or not Camera.Enabled or Game.SpectateTarget or GuiService.MenuIsOpen then
			Locked, LockedPart = nil, nil
			return
		end

		if not (States["Combat/Aim/Sticky"].Value and StillValid(Locked, LockedPart)) then
			Locked, LockedPart = Select()
		end

		if not Locked then
			return
		end

		local View = Camera.Instance.CFrame
		local Direction = AimPoint(Character, Camera, Locked, LockedPart) - View.Position
		if Direction.Magnitude < 0.5 then
			return
		end
		Direction = Direction.Unit

		-- the difference is taken from where the camera really looks (recoil and sway included), not from the table
		local Look = View.LookVector
		local YawError = (math.atan2(-Direction.X, -Direction.Z) - math.atan2(-Look.X, -Look.Z) + math.pi) % (math.pi * 2) - math.pi
		local PitchError = math.asin(math.clamp(Direction.Y, -1, 1)) - math.asin(math.clamp(Look.Y, -1, 1))

		-- Smoothness is the share of the distance left after each 60th of a second: 1% snaps, 100% barely moves
		local Share = math.clamp((1 - States["Combat/Aim/Smoothness"].Value / 100) ^ 2, 0.005, 1)
		local Alpha = 1 - (1 - Share) ^ (math.max(Delta, 0) * 60)

		Table.Yaw += YawError * Alpha
		Table.Pitch = math.clamp(Table.Pitch + PitchError * Alpha, -MaxPitch, MaxPitch)
	end)

	Base.OnCleanup(function()
		pcall(RunService.UnbindFromRenderStep, RunService, "Citadelle Aim")
	end)

	--// Trigger bot and autoshoot
	-- Both press the fire button for you and share the one press, so they cannot fight over it. The trigger bot fires
	-- when a target is under the crosshair. Autoshoot fires when the selection (distance, checks, priority) finds a
	-- target inside its own FOV circle, which is for use with silent aim or camera aim: those put the shot on the target
	-- though the crosshair is off it. By default it only fires while one of them is active, since otherwise the shots
	-- go where you are looking.
	local OnSince, AutoSince = nil, nil
	local Pressed, PressedItem = false, nil

	local function Release(Character)
		if Pressed then
			Pressed = false
			if Character and Character.Actions then
				task.spawn(pcall, Character.Actions.UseItem, Character, "End")
			end
		end
	end

	-- the target model under the crosshair, if it is one that may be shot
	local function UnderCrosshair(Character)
		local View = workspace.CurrentCamera.CFrame
		local Range = States["Combat/Selection/Distance"].Value
		local Enabled = States["Combat/Selection/Checks"].Value
		local Characters = workspace:FindFirstChild("Characters")
		local Zombies = Enabled["Include Zombies"] and workspace:FindFirstChild("Zombies") or nil

		local Params = RaycastParams.new()
		local List = {}
		if States["Combat/Trigger/Visible"].Value then
			Params.FilterType = Enum.RaycastFilterType.Exclude
			table.insert(List, Character.Instance)
			table.insert(List, workspace:FindFirstChild("Effects"))
		else
			-- walls are not in the cast, only characters (and zombies)
			Params.FilterType = Enum.RaycastFilterType.Include
			table.insert(List, Characters)
			table.insert(List, Zombies)
		end
		Params.FilterDescendantsInstances = List

		local Result = workspace:Raycast(View.Position, View.LookVector * Range, Params)
		if not Result then
			return nil
		end

		local Model = Result.Instance
		while Model and Model.Parent ~= Characters and (not Zombies or Model.Parent ~= Zombies) do
			Model = Model.Parent
		end

		if not Model or Model == Character.Instance or not Model:IsA("Model") or not Alive(Model) then
			return nil
		end

		local Player = Players:GetPlayerFromCharacter(Model)
		if Model.Parent == Characters and (not Player or Player == LocalPlayer) then
			return nil
		end

		-- the selection checks apply, except line of sight, which is this tab's own setting
		local Part = Result.Instance
		for Name, Check in Game.Checks do
			if Enabled[Name] and Name ~= "Visible Only" and not Check(Player, Model, Part) then
				return nil
			end
		end

		return Model
	end

	local function StepTrigger()
		local Character = GetCharacter()
		local Item = Character and Character.EquippedItem
		local TriggerOn, AutoOn = States["Combat/Trigger/Enabled"].Value, States["Combat/Auto/Enabled"].Value

		if not (TriggerOn or AutoOn) or not Character or not Character.Actions
			or not Item or Item.Type ~= "Firearm" or Item.Reloading or Game.SpectateTarget or GuiService.MenuIsOpen
		then
			OnSince, AutoSince = nil, nil
			Release(Character)
			return
		end

		if PressedItem ~= Item then
			Release(Character)
			PressedItem = Item
		end

		local Now = os.clock()
		local Want = false

		if TriggerOn and UnderCrosshair(Character) then
			OnSince = OnSince or Now
			Want = Now - OnSince >= States["Combat/Trigger/Delay"].Value / 1000
		else
			OnSince = nil
		end

		if AutoOn and (not States["Combat/Auto/NeedsAim"].Value or States["Combat/Silent/Enabled"].Value or States["Combat/Aim/Enabled"].Value)
			and Select(States["Combat/Auto/FOV"].Value)
		then
			AutoSince = AutoSince or Now
			Want = Want or Now - AutoSince >= States["Combat/Auto/Delay"].Value / 1000
		else
			AutoSince = nil
		end

		if not Want then
			-- a target that is there but not for long enough yet keeps the press it has, one that is gone ends it
			if not OnSince and not AutoSince then
				Release(Character)
			end
			return
		end

		if Pressed then
			-- an automatic gun keeps firing while held, any other mode fires once per press
			if Item.FireMode ~= "Automatic" then
				Release(Character)
			end
			return
		end

		-- the player is already firing, or the gun is not ready for the next shot
		if Character.UseItemInput or workspace:GetServerTimeNow() < (Item.NextShotValid or 0) then
			return
		end

		-- the automatic fire loop waits inside this call until the input ends, so it runs on its own thread
		Pressed = true
		task.spawn(pcall, Character.Actions.UseItem, Character, "Begin")
	end

	Base.OnCleanup(function()
		Release(GetCharacter())
	end)

	--// Drawing: highlight, prediction point and target info, drawn after the camera has stepped
	local Queue, Count = {}, 0

	local function Push(Kind, A, B, C, D, E, F, G, H, I)
		Count += 1
		local Command = Queue[Count]
		if not Command then
			Command = {}
			Queue[Count] = Command
		end

		Command[1], Command[2], Command[3], Command[4], Command[5] = Kind, A, B, C, D
		Command[6], Command[7], Command[8], Command[9], Command[10] = E, F, G, H, I
	end

	local Arity = { Circle = 6, FilledCircle = 5, Rectangle = 6, OutlinedText = 9 }

	if Immediate then
		local Paint = Immediate.GetPaint(PaintLayer):Connect(function()
			for Index = 1, Count do
				local Command = Queue[Index]
				local Kind = Command[1]
				Immediate[Kind](table.unpack(Command, 2, Arity[Kind] + 1))
			end
		end)

		Base.OnCleanup(function()
			Count = 0
			pcall(function()
				Paint:Disconnect()
			end)
		end)
	else
		warn("[Citadelle] aim: this executor has no DrawingImmediate, the target indicators will not show")
	end

	local function DrawBox(Camera, Target, Color, Opacity)
		local Frame, Size = Target:GetBoundingBox()
		local Half = Size / 2
		local MinX, MinY, MaxX, MaxY = math.huge, math.huge, -math.huge, -math.huge

		for X = -1, 1, 2 do
			for Y = -1, 1, 2 do
				for Z = -1, 1, 2 do
					local Point = Camera:WorldToViewportPoint(Frame * (Half * Vector3.new(X, Y, Z)))
					if Point.Z <= 0 then
						return
					end
					MinX, MinY = math.min(MinX, Point.X), math.min(MinY, Point.Y)
					MaxX, MaxY = math.max(MaxX, Point.X), math.max(MaxY, Point.Y)
				end
			end
		end

		local Position, Extent = Vector2.new(MinX, MinY), Vector2.new(MaxX - MinX, MaxY - MinY)
		Push("Rectangle", Position, Extent, Black, Opacity * 0.8, 0, 3)
		Push("Rectangle", Position, Extent, Color, Opacity, 0, 1)
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		StepTrigger()
	end))

	RunService:BindToRenderStep("Citadelle Aim Draw", Enum.RenderPriority.Last.Value, function()
		Count = 0

		local Highlight = States["Combat/Aim/Highlight"]
		local Prediction = States["Combat/Aim/PredictionPoint"]
		local Info = States["Combat/Info/Enabled"].Value

		if not Highlight.Value and not Prediction.Value and not Info then
			return
		end

		local Character = GetCharacter()
		local Camera = GetCamera()
		local View = workspace.CurrentCamera
		if not Character or not View or Game.SpectateTarget then
			return
		end

		-- the target being aimed at, or while the key is not held the one camera aim would pick
		local Target, Part = Locked, LockedPart
		if not Target or not Part or Part.Parent ~= Target then
			Target, Part = Select()
		end

		if not Target or not Part then
			return
		end

		if Highlight.Value then
			DrawBox(View, Target, Highlight.Color.Value, 1 - Highlight.Color.Alpha)
		end

		if Prediction.Value then
			local Point = View:WorldToViewportPoint(AimPoint(Character, Camera, Target, Part))
			if Point.Z > 0 then
				local Center = Vector2.new(Point.X, Point.Y)
				local Opacity = 1 - Prediction.Color.Alpha
				Push("FilledCircle", Center, 3, Prediction.Color.Value, Opacity, 12)
				Push("Circle", Center, 4, Black, Opacity * 0.8, 12, 1)
			end
		end

		if Info then
			local Player = Players:GetPlayerFromCharacter(Target)
			local Below = View.ViewportSize / 2 + Vector2.new(0, 40)

			Push("OutlinedText", Below, TextFont, TextSize, White, 1, Black, 1, if Player then Player.Name else Target.Name, true)

			local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
			if States["Combat/Info/Distance"].Value and Mine then
				local Text = string.format("%d studs", math.round((Part.Position - Mine.Position).Magnitude))
				Push("OutlinedText", Below + Vector2.new(0, TextSize + 2), TextFont, TextSize, White, 1, Black, 1, Text, true)
			end
		end
	end)

	Base.OnCleanup(function()
		pcall(RunService.UnbindFromRenderStep, RunService, "Citadelle Aim Draw")
	end)
end
