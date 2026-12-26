local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local Base = require("@core/Base")
local Support = require("@core/Support")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Ballistics = require("@core/Ballistics")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local Black = Color3.new(0, 0, 0)
local MaxPitch = math.rad(80) -- the game clamps its pitch to this
local AimPriority = 9 -- the game's camera steps at render priority 10, the angles are changed just before it

local Immediate = require("@core/Immediate")
local PaintLayer = 3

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

			for _, Value in Support.GetUpvalues(Step) do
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
		-- the same parts as silent aim; "Mixed" is a roll per shot, so the camera takes the head
		local HitPart = Game.HitParts[States["Combat/Silent/Part"].Value] or Game.HitParts.Head
		local Zombies = workspace:FindFirstChild("Zombies")

		return Targeting.GetClosest({
			Radius = States["Combat/Selection/Distance"].Value,
			Filters = Targeting.BuildFilters(Game.Checks, Enabled),
			FOV = FOV or States["Combat/Aim/FOV"].Value,
			Extra = if Enabled["Include Zombies"] and Zombies then Zombies:GetChildren() else nil,
			Mode = if Priority == "Near Crosshair" then "Mouse" elseif Priority == "Nearest" then "Player" else "Both",
			Score = Game.PriorityScore(Priority),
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
		local Speed = Game.MuzzleSpeed(Item)
		local Instant = Game.InstantHitActive and Game.InstantHitActive()
		local Lead = if Predict and not Instant then Game.GetLead(Target, Character.Instance) else nil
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
	local PressAfter = 0 -- not pressed again before this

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
			table.insert(List, Targeting.Vehicle)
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

		if Targeting.IsSpared(Player, Model) then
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
			elseif not Character.UsingItem or not Character.UseItemInput then
				-- the game's fire loop is over (your own click, a shove, a fall), or never began (a menu open)
				Release(Character)
				PressAfter = os.clock() + 0.15
			end
			return
		end

		-- the player is already firing, or the gun is not ready for the next shot
		if Character.UseItemInput or os.clock() < PressAfter or workspace:GetServerTimeNow() < (Item.NextShotValid or 0) then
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

	local Arity = { Line = 5, Circle = 6, FilledCircle = 5, OutlinedText = 9 }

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
		warn("[Citadelle] aim: this executor cannot draw, the target indicators will not show")
	end

	local function DrawBox(Camera, Target, Color, Opacity)
		local Boxes = {} -- { CFrame, half size }
		local Real = Game.HitboxRealSizes

		if Real and next(Real) then
			-- the hitbox expander is on: the body's own parts at their real size, not the model with what was added
			for _, Name in Game.HitParts.Closest.Parts do
				local Part = Target:FindFirstChild(Name)
				if Part then
					table.insert(Boxes, { Part.CFrame, (Real[Part] or Part.Size) / 2 })
				end
			end
		else
			local Frame, Size = Target:GetBoundingBox()
			table.insert(Boxes, { Frame, Size / 2 })
		end

		local MinX, MinY, MaxX, MaxY = math.huge, math.huge, -math.huge, -math.huge

		for _, Box in Boxes do
			for X = -1, 1, 2 do
				for Y = -1, 1, 2 do
					for Z = -1, 1, 2 do
						local Point = Camera:WorldToViewportPoint(Box[1] * (Box[2] * Vector3.new(X, Y, Z)))
						if Point.Z <= 0 then
							return
						end
						MinX, MinY = math.min(MinX, Point.X), math.min(MinY, Point.Y)
						MaxX, MaxY = math.max(MaxX, Point.X), math.max(MaxY, Point.Y)
					end
				end
			end
		end

		-- a lock: four corners that close in on the body and ease out again
		local Out = 1.5 + math.sin(os.clock() * 5)
		local Left, Top = MinX - Out, MinY - Out
		local Right, Bottom = MaxX + Out, MaxY + Out
		local Length = math.clamp(math.min(Right - Left, Bottom - Top) * 0.28, 4, 40)

		-- the glow, then the black edge, then the color, each over the one before
		for Pass = 1, 3 do
			local Under, Share, Thickness = Color, 0.3, 5
			if Pass == 2 then
				Under, Share, Thickness = Black, 0.8, 4
			elseif Pass == 3 then
				Under, Share, Thickness = Color, 1, 2
			end

			for Index = 1, 4 do
				local X, Across = Left, Length
				local Y, Down = Top, Length
				if Index % 2 == 0 then X, Across = Right, -Length end
				if Index > 2 then Y, Down = Bottom, -Length end

				local Corner = Vector2.new(X, Y)
				Push("Line", Corner, Vector2.new(X + Across, Y), Under, Opacity * Share, Thickness)
				Push("Line", Corner, Vector2.new(X, Y + Down), Under, Opacity * Share, Thickness)
			end
		end
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		StepTrigger()
	end))

	RunService:BindToRenderStep("Citadelle Aim Draw", Enum.RenderPriority.Last.Value, function()
		Count = 0

		local Highlight = States["Combat/Aim/Highlight"]
		local Prediction = States["Combat/Aim/PredictionPoint"]

		if not Highlight.Value and not Prediction.Value then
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
				-- a diamond, as the loot marks are, with a glow that beats
				Push("FilledCircle", Center, 9 + math.sin(os.clock() * 5) * 2, Prediction.Color.Value, Opacity * 0.2, 4)
				Push("FilledCircle", Center, 6, Black, Opacity * 0.8, 4)
				Push("FilledCircle", Center, 4, Prediction.Color.Value, Opacity, 4)
			end
		end

	end)

	Base.OnCleanup(function()
		pcall(RunService.UnbindFromRenderStep, RunService, "Citadelle Aim Draw")
	end)
	--// Target card
	-- Who the aim features have, with what this client knows about them: the ragebot's target, the one camera aim holds,
	-- or else the one silent aim would shoot. What someone holds comes from the game's animator for them, what they wear
	-- from their character's Equipment folder. Their health is not sent to us, so it is what your own hits leave of full.
	do
		local Animators, ItemData
		pcall(function()
			Animators, ItemData = Game.Classes.Animators, Game.Configs.ItemData
		end)

		local Fitted = { "Sight", "Barrel", "Underbarrel" }
		local Worn = { "Hat", "Accessory", "Vest", "Backpack", "Belt", "Top", "Bottom" }
		local Hold = 1.5 -- seconds a lost target stays on the card, so that passing over it does not blank it
		local Kept, SeenAt = nil, 0

		local function DisplayName(Name)
			local Data = ItemData and ItemData[Name]
			return if type(Data) == "table" and Data.DisplayName then Data.DisplayName else Name
		end

		local function Pick()
			if States["Combat/Rage/Enabled"].Value and Game.Rage then
				return (Game.Rage.Select())
			end

			if Locked and Locked.Parent then
				return Locked
			end

			return (Game.GetTarget())
		end

		local function AddHeld(Model, Rows)
			local Ok, Animator = pcall(function()
				return Animators.find(Model)
			end)
			local Equipped = Ok and Animator and Animator.States and Animator.States.EquippedItem
			local Name = type(Equipped) == "table" and Equipped.ItemName or nil

			if not Name or Name == "" then
				local Folder = Model:FindFirstChild("Equipped")
				local Item = Folder and Folder:FindFirstChildWhichIsA("Model")
				Name = Item and Item.Name
			end

			table.insert(Rows, { "Holding", if Name then DisplayName(Name) else "Nothing" })

			local Attachments = Name and type(Equipped) == "table" and Equipped.Attachments
			if type(Attachments) == "table" then
				for _, Slot in Fitted do
					local Attachment = Attachments[Slot]
					if type(Attachment) == "string" and Attachment ~= "" then
						table.insert(Rows, { Slot, DisplayName(Attachment) })
					end
				end
			end
		end

		local function AddWorn(Model, Rows)
			local Folder = Model:FindFirstChild("Equipment")
			if not Folder then
				return
			end

			local Found = {}
			for _, Item in Folder:GetChildren() do
				local Slot = Item:GetAttribute("EquipSlot")
				if type(Slot) == "string" then
					table.insert(Found, { Slot, DisplayName(Item:GetAttribute("ItemName") or Item.Name), table.find(Worn, Slot) or #Worn + 1 })
				end
			end

			table.sort(Found, function(A, B)
				if A[3] ~= B[3] then
					return A[3] < B[3]
				end
				return A[1] < B[1]
			end)

			for _, Entry in Found do
				table.insert(Rows, { Entry[1], Entry[2] })
			end
		end

		local function Describe(Model)
			local Root = Model:FindFirstChild("HumanoidRootPart")
			local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
			local Away = if Root and Mine then `{math.round((Root.Position - Mine.Position).Magnitude)} st` else "?"

			local Player = Players:GetPlayerFromCharacter(Model)
			if not Player then
				return { Name = Model.Name, Sub = "Zombie", Rows = { { "Distance", Away } } }
			end

			local Rows = { { "Distance", Away } }

			local Health = Game.EstimateHealth and Game.EstimateHealth(Player)
			if Health and Health < 1 then
				table.insert(Rows, { "Health", `about {math.round(Health * 100)}%` })
			end

			AddHeld(Model, Rows)
			AddWorn(Model, Rows)

			local Marked = Targeting.IsPreferred(Player)
			return {
				UserId = Player.UserId,
				Name = Player.DisplayName,
				Sub = "@" .. Player.Name,
				Tag = if Marked then "Target" else nil,
				TagColor = if Marked then Color3.fromRGB(230, 88, 88) else nil,
				Rows = Rows,
			}
		end

		Tracker.NewThread(function()
			while true do
				task.wait(0.15)

				if not States["Combat/Card/Enabled"].Value or not Base.TargetCard then
					Kept = nil
					continue
				end

				local Ok, Problem = pcall(function()
					local Now = os.clock()
					local Target = Pick()

					if Target then
						Kept, SeenAt = Target, Now
					elseif Kept and (Now - SeenAt > Hold or not Kept.Parent) then
						Kept = nil
					end

					Base.TargetCard:Set(if Kept then Describe(Kept) else nil)
				end)

				if not Ok then
					warn("[Citadelle] target card: " .. tostring(Problem))
					task.wait(5)
				end
			end
		end)
	end
end
