local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local NearPlane = 0.1 -- studs in front of the camera, anything closer cannot be projected
local CullRadius = 6 -- studs around the root that always hold the whole body, even lying down
local RetryDelay = 1 -- seconds between new looks at a character that is still loading
local LookLength = 6 -- studs, how long the view direction line is
local ArrowSize = 12 -- pixels from the tip of an off-screen arrow to its base

local Black = Color3.new(0, 0, 0)
local Red, Green = Color3.fromRGB(230, 60, 60), Color3.fromRGB(90, 220, 90)

local FontSizes = { Small = 13, Medium = 15, Large = 18 }

-- Everything is drawn with Volt's immediate drawing (https://volt.rs/docs/drawing/immediate): nothing is kept between
-- frames, a paint callback draws the frame and is done. Its draw functions only work inside that callback.
local Immediate = DrawingImmediate
local Fonts = (Immediate and Immediate.Fonts) or (Drawing and Drawing.Fonts) or {}
local TextFont = Fonts.Plex or Fonts.UI or 2
local PaintLayer = 2

local ChamsInflate = 1.04 -- adornments a little bigger than the limb, so they never sink into it
local VisibleEvery = 0.12 -- seconds between line of sight checks for one character

-- The R15 limbs the box is fitted to. The root part is left out: it is an invisible block around the hips that does
-- not follow the pose, and it would make the box wider than the body.
local BodyNames = {
	"Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
}

-- The skeleton runs through the joints. A joint is the Motor6D inside the part it moves (the game's animator uses
-- the same names), and its world position is where that part's C1 sits. "Head" and the hands and feet use the part's
-- centre, so the lines reach the end of each limb.
local Joints = {
	Neck = { "Head", "Neck" },
	Waist = { "UpperTorso", "Waist" },
	LeftShoulder = { "LeftUpperArm", "LeftShoulder" },
	LeftElbow = { "LeftLowerArm", "LeftElbow" },
	LeftWrist = { "LeftHand", "LeftWrist" },
	RightShoulder = { "RightUpperArm", "RightShoulder" },
	RightElbow = { "RightLowerArm", "RightElbow" },
	RightWrist = { "RightHand", "RightWrist" },
	LeftHip = { "LeftUpperLeg", "LeftHip" },
	LeftKnee = { "LeftLowerLeg", "LeftKnee" },
	LeftAnkle = { "LeftFoot", "LeftAnkle" },
	RightHip = { "RightUpperLeg", "RightHip" },
	RightKnee = { "RightLowerLeg", "RightKnee" },
	RightAnkle = { "RightFoot", "RightAnkle" },
}

local Bones = {
	{ "Head", "Neck" }, { "Neck", "Waist" },
	{ "Neck", "LeftShoulder" }, { "LeftShoulder", "LeftElbow" }, { "LeftElbow", "LeftWrist" }, { "LeftWrist", "LeftHand" },
	{ "Neck", "RightShoulder" }, { "RightShoulder", "RightElbow" }, { "RightElbow", "RightWrist" }, { "RightWrist", "RightHand" },
	{ "Waist", "LeftHip" }, { "LeftHip", "LeftKnee" }, { "LeftKnee", "LeftAnkle" }, { "LeftAnkle", "LeftFoot" },
	{ "Waist", "RightHip" }, { "RightHip", "RightKnee" }, { "RightKnee", "RightAnkle" }, { "RightAnkle", "RightFoot" },
}

-- the ends of the limbs, drawn to the part's centre
local Ends = { Head = "Head", LeftHand = "LeftHand", RightHand = "RightHand", LeftFoot = "LeftFoot", RightFoot = "RightFoot" }

return function(self)
	local Animators = Game.Classes.Animators
	local PlayerList = Game.Interface.PlayerList

	local ItemData
	pcall(function()
		ItemData = Game.Configs.ItemData
	end)

	-- chams adornments only render while they are in the game, so they go in the executor's hidden folder when there is one
	local ChamsParent = CoreGui
	if typeof(gethui) == "function" then
		pcall(function()
			ChamsParent = gethui()
		end)
	end

	-- one entry per character or corpse model, holding its cached parts and its chams
	local Entries = {}
	local Corpses = {}

	--// Draw queue
	-- The game state is read in RenderStepped, where the characters are, and every shape for the frame is written into
	-- this queue as the draw function's name and its arguments, in the order they are drawn (an outline before the
	-- line it wraps). The paint callback below replays the queue. The command tables are reused frame to frame.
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

	local Arity = {
		Line = 5, Circle = 6, FilledCircle = 5, Triangle = 6, FilledTriangle = 5,
		Rectangle = 6, FilledRectangle = 5, Text = 7, OutlinedText = 9,
	}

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
		warn("[Citadelle] player ESP: this executor has no DrawingImmediate, only chams will show")
	end

	--// Chams
	-- One BoxHandleAdornment per limb instead of a Highlight. Roblox only draws 31 Highlights at a time, adornments have
	-- no such limit, they follow the limb they are on with no work from us, and each one can be colored on its own. With
	-- Through Walls they draw on top of everything. Each character is also checked for line of sight now and then, so
	-- someone you can see and someone behind a wall can have different colors.
	local function HideChams(Entry)
		if Entry.ChamsShown then
			for _, Adornment in Entry.Chams do
				Adornment.Visible = false
			end
			Entry.ChamsShown = false
		end
	end

	local function DestroyChams(Entry)
		for _, Adornment in Entry.Chams do
			pcall(function()
				Adornment:Destroy()
			end)
		end
		table.clear(Entry.Chams)
		Entry.ChamsShown = false
		Entry.ChamState = nil
	end

	local function Remove(Entry)
		for _, Connection in Entry.Connections do
			Connection:Disconnect()
		end

		DestroyChams(Entry)
		Entries[Entry.Model] = nil
	end

	--// Parts
	-- The parts, joints and humanoid are looked up once and kept. A model that gains or loses a child is looked at
	-- again, and one that is still loading its limbs is retried every RetryDelay seconds.
	local function Rebuild(Entry)
		local Model = Entry.Model
		local Parts, Named = {}, {}

		for _, Name in BodyNames do
			local Part = Model:FindFirstChild(Name)
			if Part and Part:IsA("BasePart") then
				table.insert(Parts, Part)
				Named[Name] = Part
			end
		end

		-- not an R15 body: every part directly in the model except the root
		if #Parts == 0 then
			for _, Child in Model:GetChildren() do
				if Child:IsA("BasePart") and Child.Name ~= "HumanoidRootPart" then
					table.insert(Parts, Child)
				end
			end
		end

		local Motors = {}
		for Key, Joint in Joints do
			local Part = Named[Joint[1]]
			local Motor = Part and Part:FindFirstChild(Joint[2])
			if Motor and Motor:IsA("Motor6D") then
				Motors[Key] = Motor
			end
		end

		-- the same limbs as before keep the same table, so the chams are not rebuilt for nothing
		local Old = Entry.Parts
		local Same = Old ~= nil and #Old == #Parts
		if Same then
			for Index, Part in Parts do
				if Old[Index] ~= Part then
					Same = false
					break
				end
			end
		end

		Entry.Parts = if Same then Old else Parts
		Entry.Named = Named
		Entry.Motors = Motors
		Entry.Root = Model:FindFirstChild("HumanoidRootPart") or Model.PrimaryPart or Parts[1]
		Entry.Humanoid = Model:FindFirstChildOfClass("Humanoid")
		Entry.Dirty = #Parts < #BodyNames
		Entry.NextRebuild = os.clock() + RetryDelay
	end

	local function GetEntry(Model, Player, Dead)
		local Entry = Entries[Model]
		if Entry then
			Entry.Player = Player
			return Entry
		end

		Entry = {
			Model = Model,
			Player = Player,
			Dead = Dead,
			Chams = {},
			ChamsShown = false,
			Connections = {},
			Dirty = true,
			NextRebuild = 0,
		}

		local function MarkDirty()
			Entry.Dirty = true
			Entry.NextRebuild = 0
		end

		table.insert(Entry.Connections, Model.ChildAdded:Connect(MarkDirty))
		table.insert(Entry.Connections, Model.ChildRemoved:Connect(MarkDirty))

		Entries[Model] = Entry
		return Entry
	end

	--// Corpses
	-- dead players are left in workspace.Corpses as a copy of their body, the folder is watched instead of read every frame
	local function WatchCorpses(Folder)
		for _, Child in Folder:GetChildren() do
			if Child:IsA("Model") then
				Corpses[Child] = true
			end
		end

		Tracker.Connection(Folder.ChildAdded:Connect(function(Child)
			if Child:IsA("Model") then
				Corpses[Child] = true
			end
		end))

		Tracker.Connection(Folder.ChildRemoved:Connect(function(Child)
			Corpses[Child] = nil
		end))
	end

	Tracker.NewThread(function()
		local Folder = workspace:WaitForChild("Corpses", 30)
		if Folder then
			WatchCorpses(Folder)
		end
	end)

	--// Game state
	-- The game's animator for a character holds what other clients sent about it: States.EquippedItem (with the
	-- item's ItemName) and States.LookDirection. Animators.find only returns one that already exists. A destroyed
	-- animator is emptied with table.clear (Destroyed included), so a kept one is only trusted while it has States.
	local function GetAnimator(Entry, Now)
		local Kept = Entry.Animator
		if Kept and Kept.States and not Kept.Destroyed then
			return Kept
		end

		if Now < (Entry.NextAnimator or 0) then
			return nil
		end

		Entry.NextAnimator = Now + RetryDelay

		local Ok, Animator = pcall(Animators.find, Entry.Model)
		Entry.Animator = if Ok then Animator else nil
		return Entry.Animator
	end

	local function HeldItem(Entry, Now)
		local Animator = GetAnimator(Entry, Now)
		local Equipped = Animator and Animator.States and Animator.States.EquippedItem
		local Name = type(Equipped) == "table" and Equipped.ItemName or nil

		-- the item's model is put in the character's Equipped folder under the item's name
		if not Name then
			local Folder = Entry.Model:FindFirstChild("Equipped")
			local Item = Folder and Folder:FindFirstChildWhichIsA("Model")
			Name = Item and Item.Name
		end

		if not Name then
			return nil
		end

		local Data = ItemData and ItemData[Name]
		return if type(Data) == "table" and Data.DisplayName then Data.DisplayName else Name
	end

	local function LookDirection(Entry, Now, Head)
		local Animator = GetAnimator(Entry, Now)
		local Look = Animator and Animator.States and Animator.States.LookDirection

		if typeof(Look) == "Vector3" and Look.Magnitude > 0.01 then
			return Look.Unit
		end

		return Head.CFrame.LookVector
	end

	-- who is in your squad changes now and then, not every frame, so each character is asked about twice a second
	local function IsSquad(Entry, Now)
		if Now < (Entry.NextSquad or 0) then
			return Entry.Squad == true
		end

		Entry.NextSquad = Now + 0.5

		local Ok, Result = pcall(PlayerList.IsSquadCharacter, PlayerList, Entry.Model)
		Entry.Squad = Ok and Result == true
		return Entry.Squad
	end

	--// Projection
	-- Points are moved into the camera's space once (Inverse * point) and projected by hand, the same maths as
	-- Camera:WorldToViewportPoint: x and y divided by the depth, scaled by the vertical field of view. Doing it here
	-- saves a call into the engine for each of the 120 corners a character has.
	local Inverse = CFrame.identity
	local HalfW, HalfH, Scale = 0, 0, 1
	local TanX, TanY, SecX, SecY = 1, 1, 1, 1

	local function ToScreen(Relative)
		local Depth = -Relative.Z
		return Vector2.new(HalfW + Relative.X / Depth * Scale, HalfH - Relative.Y / Depth * Scale)
	end

	-- a world segment on screen, cut at the near plane so one end behind the camera does not flip across the screen
	local function Segment(From, To)
		local A, B = Inverse * From, Inverse * To
		local DepthA, DepthB = -A.Z, -B.Z

		if DepthA <= NearPlane and DepthB <= NearPlane then
			return nil, nil
		end

		if DepthA <= NearPlane then
			A = A:Lerp(B, (NearPlane - DepthA) / (DepthB - DepthA))
		elseif DepthB <= NearPlane then
			B = B:Lerp(A, (NearPlane - DepthB) / (DepthA - DepthB))
		end

		return ToScreen(A), ToScreen(B)
	end

	-- A sphere of CullRadius around the root against the sides of the view. It is cheap and only rules out characters
	-- that are surely off screen, the fitted box decides the rest.
	local function MaybeVisible(Relative)
		local Depth = -Relative.Z

		if Depth < -CullRadius then
			return false
		end

		return math.abs(Relative.X) <= Depth * TanX + CullRadius * SecX
			and math.abs(Relative.Y) <= Depth * TanY + CullRadius * SecY
	end

	-- The fitted box. Every limb is a box of its own, turned with the limb (Part.CFrame) and as big as Part.Size. Its
	-- 8 corners are projected and the box on screen is the smallest rectangle around all of them. Because the corners
	-- turn with the limbs, a body seen from the side gives a narrow rectangle, from the front a wide one, and a
	-- crouching or prone body a short or long one. Returns nil when a corner is behind the near plane: the camera is
	-- inside or touching the character and no honest rectangle exists.
	local function FitBox(Parts)
		local MinX, MinY, MaxX, MaxY = math.huge, math.huge, -math.huge, -math.huge

		for _, Part in Parts do
			local Relative = Inverse * Part.CFrame
			-- an enlarged head (Hitbox Expander) still draws at its real size
			local Real = Game.HitboxRealSizes and Game.HitboxRealSizes[Part]
			local Half = (Real or Part.Size) * 0.5
			local Centre = Relative.Position
			local X = Relative.XVector * Half.X
			local Y = Relative.YVector * Half.Y
			local Z = Relative.ZVector * Half.Z

			for Corner = 0, 7 do
				local Point = Centre
					+ (if Corner % 2 == 0 then X else -X)
					+ (if Corner % 4 < 2 then Y else -Y)
					+ (if Corner < 4 then Z else -Z)

				local Depth = -Point.Z
				if Depth <= NearPlane then
					return nil
				end

				local ScreenX = HalfW + Point.X / Depth * Scale
				local ScreenY = HalfH - Point.Y / Depth * Scale

				if ScreenX < MinX then MinX = ScreenX end
				if ScreenX > MaxX then MaxX = ScreenX end
				if ScreenY < MinY then MinY = ScreenY end
				if ScreenY > MaxY then MaxY = ScreenY end
			end
		end

		if MinX == math.huge then
			return nil
		end

		return MinX, MinY, MaxX, MaxY
	end

	--// Settings for one frame
	local function ToggleColor(Flag)
		local Toggle = States[Flag]
		return Toggle.Color.Value, 1 - Toggle.Color.Alpha
	end

	-- squad members are drawn in the squad color, keeping the see-through amount of the element's own color
	local function Pick(Squad, Settings, Color, Opacity)
		return if Squad then Settings.SquadColor else Color, Opacity
	end

	local function DrawText(Text, Position, Color, Opacity, Settings)
		if Settings.Outline then
			Push("OutlinedText", Position, TextFont, Settings.TextSize, Color, Opacity, Black, Opacity, Text, true)
		else
			Push("Text", Position, TextFont, Settings.TextSize, Color, Opacity, Text, true)
		end
	end

	local function Line(From, To, Color, Opacity, Thickness)
		Push("Line", From, To, Color, Opacity, Thickness)
	end

	--// Pieces
	-- the direction each corner's two lines run in, made once
	local CornerAcross = { Vector2.new(1, 0), Vector2.new(-1, 0), Vector2.new(1, 0), Vector2.new(-1, 0) }
	local CornerDown = { Vector2.new(0, 1), Vector2.new(0, 1), Vector2.new(0, -1), Vector2.new(0, -1) }

	local function DrawBox(Left, Top, Right, Bottom, Color, Opacity, Style)
		local Width, Height = Right - Left, Bottom - Top

		if Style == "Corners" then
			local Length = math.max(math.floor(math.min(Width, Height) * 0.25), 3)
			-- the dark borders first, so the colored lines are drawn over them
			for Index = 1, 4 do
				local Point = Vector2.new(if Index % 2 == 0 then Right else Left, if Index > 2 then Bottom else Top)
				local Across, Down = CornerAcross[Index], CornerDown[Index]
				Line(Point - Across, Point + Across * (Length + 1), Black, Opacity * 0.8, 3)
				Line(Point - Down, Point + Down * (Length + 1), Black, Opacity * 0.8, 3)
			end

			for Index = 1, 4 do
				local Point = Vector2.new(if Index % 2 == 0 then Right else Left, if Index > 2 then Bottom else Top)
				local Across, Down = CornerAcross[Index], CornerDown[Index]
				Line(Point, Point + Across * Length, Color, Opacity, 1)
				Line(Point, Point + Down * Length, Color, Opacity, 1)
			end
		else
			local Position, Size = Vector2.new(Left, Top), Vector2.new(Width, Height)
			Push("Rectangle", Position, Size, Black, Opacity * 0.8, 0, 3)
			Push("Rectangle", Position, Size, Color, Opacity, 0, 1)
		end
	end

	-- Real health, as a share of full. The server keeps each player's health in AR2's own stat, not in the Humanoid, so
	-- Humanoid.Health stays at full. The only health it sends this client is that of your squad, in "Squad Data Update":
	-- PlayerList keeps it in a table ({ [UserId] = { Character, Health = { Health, Bonus, ... }, Dead } }) that is the
	-- only upvalue of PlayerList.IsSquadCharacter, found once a frame by the frame loop, and only while the health bar
	-- is on. Anyone else is estimated from the damage you dealt them.
	local SquadData = nil

	local function GetHealth(Entry, Model)
		local Squad = SquadData

		if Squad then
			for _, Member in Squad do
				if type(Member) == "table" and Member.Character == Model and type(Member.Health) == "table" then
					local Health = Member.Health[1]
					if type(Health) == "number" then
						return math.clamp(Health / 100, 0, 1)
					end
				end
			end
		end

		-- in case the server ever moves a Humanoid: only trusted once it is not full, as a full one says nothing
		local Humanoid = Entry.Humanoid
		if Humanoid and Humanoid.Parent and Humanoid.MaxHealth > 0 and Humanoid.Health < Humanoid.MaxHealth then
			return math.clamp(Humanoid.Health / Humanoid.MaxHealth, 0, 1)
		end

		-- everyone else: full minus the damage your own bullets did (Features/Combat/HitNotify keeps the count)
		if Entry.Player and Game.EstimateHealth then
			return Game.EstimateHealth(Entry.Player)
		end

		return nil
	end

	-- a bar on the left of the box, filled from the bottom, green when full and red when empty
	local function DrawHealth(Left, Top, Bottom, Fraction)
		local Height = Bottom - Top
		local Fill = math.floor(Height * Fraction + 0.5)

		Push("FilledRectangle", Vector2.new(Left - 6, Top - 1), Vector2.new(4, Height + 2), Black, 0.8, 0)
		Push("FilledRectangle", Vector2.new(Left - 5, Bottom - Fill), Vector2.new(2, Fill), Red:Lerp(Green, Fraction), 1, 0)
	end

	local function JointPoint(Entry, Key)
		local Ending = Ends[Key]
		if Ending then
			local Part = Entry.Named[Ending]
			return Part and Part.Position
		end

		-- where the moving part's C1 sits is the joint, it follows every animation
		local Motor = Entry.Motors[Key]
		local Part = Motor and Motor.Part1
		if Part then
			return Part.CFrame * Motor.C1.Position
		end

		local Fallback = Entry.Named[Joints[Key][1]]
		return Fallback and Fallback.Position
	end

	local function DrawSkeleton(Entry, Color, Opacity)
		local Points = {}

		for _, Bone in Bones do
			local From = Points[Bone[1]] or JointPoint(Entry, Bone[1])
			local To = Points[Bone[2]] or JointPoint(Entry, Bone[2])
			Points[Bone[1]], Points[Bone[2]] = From, To

			if From and To then
				local A, B = Segment(From, To)
				if A then
					Line(A, B, Color, Opacity, 1)
				end
			end
		end
	end

	local function DrawArrow(Relative, Color, Opacity)
		-- camera space x and y point the right way on screen even for someone behind you
		local Direction = Vector2.new(Relative.X, -Relative.Y)
		Direction = if Direction.Magnitude > 0.001 then Direction.Unit else Vector2.new(0, 1)

		local Side = Vector2.new(-Direction.Y, Direction.X)
		local Radius = math.min(HalfW, HalfH) * 0.8
		local Centre = Vector2.new(HalfW, HalfH) + Direction * Radius

		local Tip = Centre + Direction * ArrowSize
		local Left = Centre + Side * ArrowSize * 0.6
		local Right = Centre - Side * ArrowSize * 0.6

		Push("FilledTriangle", Tip, Left, Right, Color, Opacity)
		Push("Triangle", Tip, Left, Right, Black, Opacity * 0.8, 1)
	end

	-- whether the head (or root) can be seen from the camera, nothing but the world in between
	local SightParams = RaycastParams.new()
	SightParams.FilterType = Enum.RaycastFilterType.Exclude
	SightParams.IgnoreWater = true

	local function CanSee(Entry, Camera, Now)
		if Now < (Entry.NextSight or 0) then
			return Entry.Seen
		end
		Entry.NextSight = Now + VisibleEvery

		local Target = Entry.Named.Head or Entry.Root
		local From = Camera.CFrame.Position
		local Ignore = { Entry.Model, Camera }
		if LocalPlayer.Character then
			table.insert(Ignore, LocalPlayer.Character)
		end
		local Characters = workspace:FindFirstChild("Characters")
		if Characters then
			table.insert(Ignore, Characters)
		end
		SightParams.FilterDescendantsInstances = Ignore

		Entry.Seen = workspace:Raycast(From, Target.Position - From, SightParams) == nil
		return Entry.Seen
	end

	local function UpdateChams(Entry, Show, Settings, Squad, Camera, Now)
		if not Show or not Settings.Chams then
			HideChams(Entry)
			return
		end

		-- the limbs changed (still loading, or rebuilt): new adornments for the new set
		if Entry.ChamsFor ~= Entry.Parts then
			DestroyChams(Entry)
			Entry.ChamsFor = Entry.Parts

			for _, Part in Entry.Parts do
				local Adornment = Instance.new("BoxHandleAdornment")
				Adornment.Adornee = Part
				Adornment.ZIndex = 5
				Adornment.Visible = false
				Adornment.Parent = ChamsParent
				Entry.Chams[Part] = Adornment
			end
		end

		local Color
		if Squad then
			Color = Settings.SquadColor
		elseif Settings.Rainbow then
			Color = Settings.RainbowColor
		elseif Settings.VisibleCheck and CanSee(Entry, Camera, Now) then
			Color = Settings.VisibleColor
		else
			Color = Settings.ChamsColor
		end

		local Transparency = 1 - Settings.Fill * Settings.ChamsOpacity * Settings.Pulse

		-- What was written is kept and compared with, instead of reading each property back: a read is a call into the
		-- engine, and a character has 15 adornments. Sizes are looked at a few times a second, a limb changes size
		-- only when the hitbox expander or the game resizes it.
		local State = Entry.ChamState
		if not State then
			State = { Sizes = {}, NextSize = 0 }
			Entry.ChamState = State
		end

		local Resize = Now >= State.NextSize
		if Resize then
			State.NextSize = Now + 0.25
		end

		local Recolor = State.Color ~= Color
		local Fade = State.Transparency == nil or math.abs(State.Transparency - Transparency) > 0.004
		local Walls = State.Walls ~= Settings.Walls
		local Show = not Entry.ChamsShown
		local Real = Game.HitboxRealSizes

		for Part, Adornment in Entry.Chams do
			if Resize then
				local Size = ((Real and Real[Part]) or Part.Size) * ChamsInflate

				if State.Sizes[Part] ~= Size then
					State.Sizes[Part] = Size
					Adornment.Size = Size
				end
			end

			if Recolor then
				Adornment.Color3 = Color
			end
			if Walls then
				Adornment.AlwaysOnTop = Settings.Walls
			end
			if Fade then
				Adornment.Transparency = Transparency
			end
			if Show then
				Adornment.Visible = true
			end
		end

		State.Color, State.Walls = Color, Settings.Walls
		if Fade then
			State.Transparency = Transparency
		end

		Entry.ChamsShown = true
	end

	--// One character
	local function Update(Entry, Settings, Origin, Now, Camera)
		local Model = Entry.Model

		if Entry.Dirty and Now >= Entry.NextRebuild then
			Rebuild(Entry)
		end

		local Root = Entry.Root
		if not Root or not Root.Parent or #Entry.Parts == 0 then
			HideChams(Entry)
			return
		end

		local Dead = Entry.Dead
		local Squad = not Dead and IsSquad(Entry, Now)
		local Show = if Dead then Settings.Show["Dead Players"] elseif Squad then Settings.Show["Squad Members"] else Settings.Show.Enemies
		local Distance = (Root.Position - Origin).Magnitude

		Show = Show == true and Distance <= Settings.MaxDistance
		UpdateChams(Entry, Show, Settings, Squad, Camera, Now)

		if not Show or not Settings.Enabled then
			return
		end

		local Relative = Inverse * Root.Position
		local Left, Top, Right, Bottom
		local OffScreen = not MaybeVisible(Relative)

		if not OffScreen then
			Left, Top, Right, Bottom = FitBox(Entry.Parts)

			-- fitted, but the whole box is past an edge of the screen
			if Left and (Right < 0 or Left > HalfW * 2 or Bottom < 0 or Top > HalfH * 2) then
				Left, OffScreen = nil, true
			end
		end

		if not Left then
			-- Off screen gets an arrow. Otherwise the camera is inside or touching the body: nothing is drawn for
			-- that moment rather than a box stretched across the screen.
			if OffScreen and Settings.Arrows then
				local Color, Opacity = Pick(Squad, Settings, Settings.ArrowColor, Settings.ArrowOpacity)
				DrawArrow(Relative, Color, Opacity)
			end

			return
		end

		-- one pixel around the limbs so the line sits just outside the body instead of on it
		Left, Top = math.floor(Left) - 1, math.floor(Top) - 1
		Right, Bottom = math.ceil(Right) + 1, math.ceil(Bottom) + 1
		local Middle = (Left + Right) / 2

		if Settings.Boxes then
			local Color, Opacity = Pick(Squad, Settings, Settings.BoxColor, Settings.BoxOpacity)
			DrawBox(Left, Top, Right, Bottom, Color, Opacity, Settings.BoxStyle)
		end

		if Settings.Skeleton then
			local Color, Opacity = Pick(Squad, Settings, Settings.SkeletonColor, Settings.SkeletonOpacity)
			DrawSkeleton(Entry, Color, Opacity)
		end

		local Head = Entry.Named.Head

		if Settings.HeadDot and Head then
			local Point = Inverse * Head.Position
			local Depth = -Point.Z

			if Depth > NearPlane then
				local Color, Opacity = Pick(Squad, Settings, Settings.HeadDotColor, Settings.HeadDotOpacity)
				local Radius = math.clamp(((Game.HitboxRealSizes and Game.HitboxRealSizes[Head]) or Head.Size).Y * 0.5 / Depth * Scale, 2, 60)
				Push("Circle", ToScreen(Point), Radius, Color, Opacity, 20, 1)
			end
		end

		if Settings.Look and Head and not Dead then
			local From, To = Segment(Head.Position, Head.Position + LookDirection(Entry, Now, Head) * LookLength)
			if From then
				local Color, Opacity = Pick(Squad, Settings, Settings.LookColor, Settings.LookOpacity)
				Line(From, To, Color, Opacity, 1)
			end
		end

		if Settings.Health and not Dead then
			-- no bar at all when the health is not known, rather than a full one that never moves
			local Fraction = GetHealth(Entry, Model)
			if Fraction then
				DrawHealth(Left, Top, Bottom, Fraction)
			end
		end

		local TextSize = Settings.TextSize

		if Settings.Names then
			local Name = if Dead then "Corpse"
				elseif Entry.Player then (if Settings.DisplayName then Entry.Player.DisplayName else Entry.Player.Name)
				else Model.Name

			local Color, Opacity = Pick(Squad, Settings, Settings.NameColor, Settings.NameOpacity)
			DrawText(Name, Vector2.new(Middle, Top - TextSize - 2), Color, Opacity, Settings)
		end

		-- the lines under the box stack downwards
		local Below = Bottom + 2

		if Settings.Distance then
			local Text = string.format("%d studs", math.round(Distance))
			DrawText(Text, Vector2.new(Middle, Below), Settings.TextColor, 1, Settings)
			Below += TextSize
		end

		if Settings.Item and not Dead then
			local Item = HeldItem(Entry, Now)
			if Item then
				DrawText(Item, Vector2.new(Middle, Below), Settings.TextColor, 1, Settings)
			end
		end
	end

	--// Every frame
	local Settings = {}
	local Seen = {}
	local Hidden = false

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Enabled = States["Visuals/Players/Enabled"].Value
		local Chams = States["Visuals/Chams/Enabled"].Value

		-- the queue is rebuilt from nothing every frame
		Count = 0

		if not Enabled and not Chams then
			-- everything off: hide the chams once, then do nothing until something is switched back on
			if not Hidden then
				for _, Entry in Entries do
					HideChams(Entry)
				end
				Hidden = true
			end
			return
		end
		Hidden = false

		local Camera = workspace.CurrentCamera
		if not Camera then
			return
		end

		local Viewport = Camera.ViewportSize
		Inverse = Camera.CFrame:Inverse()
		HalfW, HalfH = Viewport.X / 2, Viewport.Y / 2
		TanY = math.tan(math.rad(Camera.FieldOfView) / 2)
		TanX = TanY * Viewport.X / math.max(Viewport.Y, 1)
		SecX, SecY = math.sqrt(1 + TanX * TanX), math.sqrt(1 + TanY * TanY)
		Scale = HalfH / TanY

		Settings.Enabled = Enabled
		Settings.Show = States["Visuals/Players/Show"].Value or {}
		Settings.MaxDistance = States["Visuals/Players/MaxDistance"].Value
		Settings.SquadColor = States["Visuals/Players/SquadColor"].Value

		Settings.Boxes = States["Visuals/Players/Boxes"].Value
		Settings.BoxColor, Settings.BoxOpacity = ToggleColor("Visuals/Players/Boxes")
		Settings.BoxStyle = States["Visuals/Players/BoxStyle"].Value
		Settings.Names = States["Visuals/Players/Names"].Value
		Settings.NameColor, Settings.NameOpacity = ToggleColor("Visuals/Players/Names")
		-- the Info chips: { Distance = true, ["Held Item"] = true, ["Health Bar"] = true }
		local Info = States["Visuals/Players/Info"].Value or {}
		Settings.Health = Info["Health Bar"] == true
		Settings.Distance = Info.Distance == true
		Settings.Item = Info["Held Item"] == true
		Settings.Skeleton = States["Visuals/Players/Skeleton"].Value
		Settings.SkeletonColor, Settings.SkeletonOpacity = ToggleColor("Visuals/Players/Skeleton")
		Settings.Arrows = States["Visuals/Players/Arrows"].Value
		Settings.ArrowColor, Settings.ArrowOpacity = ToggleColor("Visuals/Players/Arrows")
		Settings.HeadDot = States["Visuals/Players/HeadDot"].Value
		Settings.HeadDotColor, Settings.HeadDotOpacity = ToggleColor("Visuals/Players/HeadDot")
		Settings.Look = States["Visuals/Players/Look"].Value
		Settings.LookColor, Settings.LookOpacity = ToggleColor("Visuals/Players/Look")

		SquadData = nil
		if Settings.Health then
			local Read = PlayerList and PlayerList.IsSquadCharacter
			if typeof(Read) == "function" then
				local Ok, Value = pcall(debug.getupvalue, Read, 1)
				if Ok and type(Value) == "table" then
					SquadData = Value
				end
			end
		end

		Settings.TextSize = FontSizes[States["Visuals/Players/TextSize"].Value] or FontSizes.Medium
		Settings.Outline = States["Visuals/Players/TextOutline"].Value
		Settings.DisplayName = States["Visuals/Players/NameSource"].Value == "Display Name"
		Settings.TextColor = Color3.new(1, 1, 1)

		Settings.Chams = Chams
		Settings.ChamsColor, Settings.ChamsOpacity = ToggleColor("Visuals/Chams/Enabled")
		Settings.Walls = States["Visuals/Chams/Walls"].Value
		Settings.Fill = States["Visuals/Chams/Fill"].Value
		Settings.VisibleCheck = States["Visuals/Chams/Visible"].Value
		Settings.VisibleColor = States["Visuals/Chams/Visible"].Color.Value

		-- Pulse breathes the fill between about half and full, Rainbow walks the hue around once every four seconds
		local Effect = States["Visuals/Chams/Effect"].Value
		Settings.Pulse = if Effect == "Pulse" then 0.55 + 0.45 * math.sin(os.clock() * 4) else 1
		Settings.Rainbow = Effect == "Rainbow"
		Settings.RainbowColor = Color3.fromHSV((os.clock() * 0.25) % 1, 0.75, 1)

		-- distances are from your character, or from the camera while you have none
		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Mine then Mine.Position else Camera.CFrame.Position
		local Now = os.clock()

		table.clear(Seen)

		for _, Player in Players:GetPlayers() do
			local Character = Player ~= LocalPlayer and Player.Character
			if Character and Character.Parent then
				Seen[Character] = true
				Update(GetEntry(Character, Player, false), Settings, Origin, Now, Camera)
			end
		end

		if Settings.Show["Dead Players"] then
			for Corpse in Corpses do
				if Corpse.Parent then
					Seen[Corpse] = true
					Update(GetEntry(Corpse, nil, true), Settings, Origin, Now, Camera)
				end
			end
		end

		-- characters that are gone (player left, respawned, corpse cleaned up or no longer shown) lose their drawings
		for Model, Entry in Entries do
			if not Seen[Model] then
				Remove(Entry)
			end
		end
	end))

	Base.OnCleanup(function()
		for _, Entry in Entries do
			Remove(Entry)
		end
		table.clear(Entries)
		table.clear(Corpses)
	end)
end
