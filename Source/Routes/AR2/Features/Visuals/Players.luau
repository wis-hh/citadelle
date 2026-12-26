local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Esp = require("@core/Esp")
local Game = require("@routes/AR2/Game")
local Targeting = require("@core/Targeting")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local NearPlane = 0.1 -- studs in front of the camera, anything closer cannot be projected
local CullRadius = 6 -- studs around the root that always hold the whole body, even lying down
local RetryDelay = 1 -- seconds between new looks at a character that is still loading
local LookLength = 6 -- studs, how long the view direction line is
local ArrowSize = 12 -- pixels from the middle of an off-screen arrow to its tip

local White = Color3.new(1, 1, 1)
local ItemColor = Color3.fromRGB(210, 210, 210) -- the held item line under a box

local ChamsInflate = 1.04 -- adornments a little bigger than the limb, so they never sink into it
local VisibleEvery = 0.12 -- seconds between line of sight checks for one character

-- how close someone's aim has to pass by you, in studs, growing with the distance, for the aim warning
local AimMiss = 4
local AimSpread = 0.07

-- what the flags column says for the way someone moves (the MoveState their client reports)
local Stances = {
	Crouching = "CROUCH", Running = "RUN", Swimming = "SWIM", SprintSwimming = "SWIM",
	Climbing = "CLIMB", Sitting = "SIT",
}

local AimFlag = Color3.fromRGB(255, 90, 90)
local LightFlag = Color3.fromRGB(255, 220, 90)
local BinocularFlag = Color3.fromRGB(110, 215, 255)
local ReloadFlag = Color3.fromRGB(255, 160, 60)
local InventoryFlag = Color3.fromRGB(190, 140, 255)

-- the attachment slots worth reading off someone else's gun
local AttachmentSlots = { "Sight", "Barrel", "Underbarrel" }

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

	-- The shapes and labels come from Core/Esp: the game state is read in RenderStepped, where the characters are, and
	-- every shape for the frame is queued there for the paint callback.
	local Kit = Esp(States, Base.OnCleanup, 2)

	if not Kit.Ready then
		warn("[Citadelle] player ESP: this executor cannot draw, only chams will show")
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

	local function UnwatchSizes(Entry)
		for _, Connection in Entry.SizeWatch do
			Connection:Disconnect()
		end
		table.clear(Entry.SizeWatch)
		table.clear(Entry.Sizes)
	end

	local function Remove(Entry)
		for _, Connection in Entry.Connections do
			Connection:Disconnect()
		end

		UnwatchSizes(Entry)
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

		-- the box reads every limb's size every frame: it is kept, and read again only after the limb says it changed
		if not Same then
			UnwatchSizes(Entry)
			for Index, Part in Parts do
				table.insert(Entry.SizeWatch, Part:GetPropertyChangedSignal("Size"):Connect(function()
					Entry.Sizes[Index] = nil
				end))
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
			Sizes = {},
			SizeWatch = {},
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
	-- item's ItemName and the names of its Attachments), LookDirection, MoveState, Zooming, Light and Binoculars. Animators.find only returns one that already exists. A destroyed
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

	local function DisplayName(Name)
		local Data = ItemData and ItemData[Name]
		return if type(Data) == "table" and Data.DisplayName then Data.DisplayName else Name
	end

	-- the item in their hands, with what is fitted to it when WithAttachments is on
	local function HeldItem(Entry, Now, WithAttachments)
		local Animator = GetAnimator(Entry, Now)
		local Equipped = Animator and Animator.States and Animator.States.EquippedItem
		local Name = type(Equipped) == "table" and Equipped.ItemName or nil

		-- the item's model is put in the character's Equipped folder under the item's name
		if not Name or Name == "" then
			local Folder = Entry.Model:FindFirstChild("Equipped")
			local Item = Folder and Folder:FindFirstChildWhichIsA("Model")
			Name = Item and Item.Name
		end

		if not Name then
			return nil
		end

		local Attachments = WithAttachments and type(Equipped) == "table" and Equipped.Attachments
		if type(Attachments) ~= "table" then
			return DisplayName(Name)
		end

		-- the text is put together again only when the item or something on it is another one
		local Kept = Entry.Held
		if not Kept then
			Kept = { Fitted = {} }
			Entry.Held = Kept
		end

		local Same = Kept.Name == Name
		for _, Slot in AttachmentSlots do
			local Attachment = Attachments[Slot]
			if Kept.Fitted[Slot] ~= Attachment then
				Kept.Fitted[Slot] = Attachment
				Same = false
			end
		end

		if Same then
			return Kept.Text
		end

		local Fitted = {}
		for _, Slot in AttachmentSlots do
			local Attachment = Attachments[Slot]
			if type(Attachment) == "string" and Attachment ~= "" then
				table.insert(Fitted, DisplayName(Attachment))
			end
		end

		local Text = DisplayName(Name)
		if #Fitted > 0 then
			Text ..= ` [{table.concat(Fitted, ", ")}]`
		end

		Kept.Name, Kept.Text = Name, Text
		return Text
	end

	-- a state that is off as false, nil or an empty string, and on as true or the name of an item
	local function IsOn(Value)
		return Value == true or (type(Value) == "string" and Value ~= "")
	end

	-- InventorySearch is written by the server. Their client only ever says "Inventory Opened" and "Inventory Closed",
	-- and says nothing when the menu is shut with its own X button. Nobody can aim with it open, so someone who starts
	-- aiming while the state is still on has closed it: it is not shown again until the state has gone off. Followed
	-- every frame, off screen and out of range too, so that going off is not missed.
	local function TrackInventory(Entry, Now)
		local Animator = GetAnimator(Entry, Now)
		local Known = Animator and Animator.States
		local Open = Known ~= nil and Known.InventorySearch == true
		local Aiming = Known ~= nil and (Known.Zooming == true or IsOn(Known.Binoculars))

		if not Open then
			Entry.ClosedInventory = nil
		elseif Aiming and Entry.WasAiming == false then
			Entry.ClosedInventory = true
		end

		Entry.WasAiming = Aiming
		Entry.InInventory = Open and not Aiming and not Entry.ClosedInventory
	end

	--// The text around one body, by side
	-- The tables are kept and filled again: making new ones for every body every frame is what costs
	local Sides = { Top = {}, Bottom = {}, Left = {}, Right = {} }
	local Clear = { Top = 0, Bottom = 0, Left = 0, Right = 0 }
	local Lines, LineCount = {}, 0

	local function ClearSides()
		LineCount = 0
		for Side, List in Sides do
			table.clear(List)
			Clear[Side] = 0
		end
	end

	-- Tag is "Name", "Info" or "Flag": ScreenGui ESP writes the last two in small capitals
	local function AddLine(Side, Text, Color, Opacity, Size, Tag)
		LineCount += 1
		local Line = Lines[LineCount]
		if not Line then
			Line = {}
			Lines[LineCount] = Line
		end

		Line[1], Line[2], Line[3], Line[4], Line[5] = Text, Color, Opacity, Size or Kit.TextSize, Tag
		table.insert(Sides[Side], Line)
	end

	local function AddFlags(Entry, Now, Side, Opacity, Size)
		-- heard by Features/Combat/Threats.luau, it needs no animator
		if Game.IsReloading and Game.IsReloading(Entry.Model) then
			AddLine(Side, "RELOAD", ReloadFlag, Opacity, Size, "Flag")
		end

		local Animator = GetAnimator(Entry, Now)
		local Known = Animator and Animator.States
		if not Known then
			return
		end

		if Known.Zooming == true then
			AddLine(Side, "AIM", AimFlag, Opacity, Size, "Flag")
		end

		local Stance = Stances[Known.MoveState]
		if Stance then
			AddLine(Side, Stance, White, Opacity, Size, "Flag")
		end

		if IsOn(Known.Light) then
			AddLine(Side, "LIGHT", LightFlag, Opacity, Size, "Flag")
		end

		if IsOn(Known.Binoculars) then
			AddLine(Side, "BINOCS", BinocularFlag, Opacity, Size, "Flag")
		end

		if Entry.InInventory then
			AddLine(Side, "INVENTORY", InventoryFlag, Opacity, Size, "Flag")
		end
	end

	-- zoomed in, with the line of their view passing through where you stand
	local function IsAimingAt(Entry, Now, Head, Target)
		local Animator = GetAnimator(Entry, Now)
		local Known = Animator and Animator.States
		if not Known or Known.Zooming ~= true then
			return false
		end

		local Look = Known.LookDirection
		if typeof(Look) ~= "Vector3" or Look.Magnitude < 0.01 then
			return false
		end

		Look = Look.Unit
		local Offset = Target - Head.Position
		local Along = Offset:Dot(Look)

		return Along > 0 and (Offset - Look * Along).Magnitude <= math.max(AimMiss, Along * AimSpread)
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

	-- a segment on screen, both ends already in the camera's space, cut at the near plane so one end behind the camera
	-- does not flip across the screen
	local function Segment(A, B)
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
	local function FitBox(Entry)
		local Sizes, Real = Entry.Sizes, Game.HitboxRealSizes
		-- the edges as x and y over the depth, turned into pixels at the end
		local MinX, MinY, MaxX, MaxY = math.huge, math.huge, -math.huge, -math.huge

		for Index, Part in Entry.Parts do
			local Relative = Inverse * Part.CFrame
			-- an enlarged head (Hitbox Expander) still draws at its real size
			local Size = Real and Real[Part]
			if Size then
				-- read again once it is no longer enlarged, whether or not the change has been told yet
				Sizes[Index] = nil
			else
				Size = Sizes[Index]
				if not Size then
					Size = Part.Size
					Sizes[Index] = Size
				end
			end

			local Half = Size * 0.5
			local Centre = Relative.Position
			local Across, Up, Back = Relative.XVector * Half.X, Relative.YVector * Half.Y, Relative.ZVector * Half.Z

			-- the eight corners, two at a time
			for Edge = 1, 4 do
				local Middle = if Edge <= 2 then Centre + Across else Centre - Across
				Middle = if Edge % 2 == 1 then Middle + Up else Middle - Up

				local A, B = Middle + Back, Middle - Back
				local DepthA, DepthB = -A.Z, -B.Z
				if DepthA <= NearPlane or DepthB <= NearPlane then
					return nil
				end

				local LeftX, RightX = A.X / DepthA, B.X / DepthB
				if LeftX > RightX then LeftX, RightX = RightX, LeftX end
				if LeftX < MinX then MinX = LeftX end
				if RightX > MaxX then MaxX = RightX end

				local LowY, HighY = A.Y / DepthA, B.Y / DepthB
				if LowY > HighY then LowY, HighY = HighY, LowY end
				if LowY < MinY then MinY = LowY end
				if HighY > MaxY then MaxY = HighY end
			end
		end

		if MinX == math.huge then
			return nil
		end

		return HalfW + MinX * Scale, HalfH - MaxY * Scale, HalfW + MaxX * Scale, HalfH - MinY * Scale
	end

	--// Settings for one frame
	local function ToggleColor(Flag)
		local Toggle = States[Flag]
		return Toggle.Color.Value, 1 - Toggle.Color.Alpha
	end

	-- squad members are drawn in the squad color, keeping the see-through amount of the element's own color
	-- the colour of whoever is being drawn when the player list marks them, over the squad's and the usual ones
	local MarkColors = { Whitelist = Color3.fromRGB(96, 200, 120), Target = Color3.fromRGB(230, 88, 88) }
	local Marked = nil

	local function MarkOf(Player)
		if Targeting.IsSpared(Player) then
			return MarkColors.Whitelist
		end
		return if Targeting.IsPreferred(Player) then MarkColors.Target else nil
	end

	local function Pick(Squad, Settings, Color, Opacity)
		return Marked or (if Squad then Settings.SquadColor else Color), Opacity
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

	-- the joints of the body being drawn, in the camera's space: most are the end of two or three bones
	local Spots = {}

	local function SpotOf(Entry, Key)
		local Spot = Spots[Key]
		if not Spot then
			local Point = JointPoint(Entry, Key)
			Spot = Point and Inverse * Point
			Spots[Key] = Spot
		end
		return Spot
	end

	local Strokes = {} -- the bones of the body being drawn, as Kit.Lines takes them
	local SmallBody = 60 -- pixels: a skeleton shorter than this is drawn without its black edges

	local function DrawSkeleton(Entry, Color, Opacity, Bare)
		table.clear(Spots)
		local Count = 0

		for _, Bone in Bones do
			local From, To = SpotOf(Entry, Bone[1]), SpotOf(Entry, Bone[2])

			if From and To then
				local A, B = Segment(From, To)
				if A then
					Strokes[Count + 1], Strokes[Count + 2] = A, B
					Count += 2
				end
			end
		end

		Kit.Lines(Strokes, Count, Color, Opacity, Bare)
	end

	local function DrawArrow(Relative, Color, Opacity)
		-- camera space x and y point the right way on screen even for someone behind you
		local Direction = Vector2.new(Relative.X, -Relative.Y)
		Direction = if Direction.Magnitude > 0.001 then Direction.Unit else Vector2.new(0, 1)

		local Center = Vector2.new(HalfW, HalfH) + Direction * (math.min(HalfW, HalfH) * 0.8)
		Kit.Arrow(Center, Direction, Color, Opacity, ArrowSize)
	end

	-- whether the head (or root) can be seen from the camera, nothing but the world in between
	local SightParams = RaycastParams.new()
	SightParams.FilterType = Enum.RaycastFilterType.Exclude
	SightParams.IgnoreWater = true
	SightParams.RespectCanCollide = true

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
		local Effects = workspace:FindFirstChild("Effects")
		if Effects then
			table.insert(Ignore, Effects)
		end
		if Targeting.Vehicle then
			table.insert(Ignore, Targeting.Vehicle)
		end
		SightParams.FilterDescendantsInstances = Ignore

		Entry.Seen = workspace:Raycast(From, Target.Position - From, SightParams) == nil
		return Entry.Seen
	end

	local function UpdateChams(Entry, Show, Settings, Squad, Camera, Now, Relative)
		if not Show or not Settings.Chams then
			HideChams(Entry)
			return
		end

		-- off screen none of the adornments can be seen and they follow the limbs by themselves: color, fade and line of
		-- sight wait until the body is back, and are done in that same frame (the zombie ESP does the same)
		if Entry.ChamsShown and Entry.ChamsFor == Entry.Parts and not Entry.Dead and not MaybeVisible(Relative) then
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
		if Marked then
			Color = Marked
		elseif Squad then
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

		-- most frames nothing changed, and the adornments are not walked at all
		if not (Resize or Recolor or Fade or Walls or Show) then
			return
		end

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
		Marked = Entry.Player and MarkOf(Entry.Player) or nil
		local Show = if Dead then Settings.Show["Dead Players"] elseif Squad then Settings.Show["Squad Members"] else Settings.Show.Enemies
		local Position = Root.Position
		local Distance = (Position - Origin).Magnitude
		local Relative = Inverse * Position

		Show = Show == true and Distance <= Settings.MaxDistance
		UpdateChams(Entry, Show, Settings, Squad, Camera, Now, Relative)

		Entry.Distance = Distance

		if not Dead then
			TrackInventory(Entry, Now)
		end

		if not Show or not Settings.Enabled then
			return
		end

		Kit.Body(Entry)

		local Fade = Kit.Fade(Distance, Settings.MaxDistance)
		local Head = Entry.Named.Head
		local Warned = Settings.Warn and not Dead and not Squad and Head ~= nil and Settings.Mine ~= nil
			and IsAimingAt(Entry, Now, Head, Settings.Mine)
		local Left, Top, Right, Bottom
		local OffScreen = not MaybeVisible(Relative)

		if not OffScreen then
			Left, Top, Right, Bottom = FitBox(Entry)

			-- fitted, but the whole box is past an edge of the screen
			if Left and (Right < 0 or Left > HalfW * 2 or Bottom < 0 or Top > HalfH * 2) then
				Left, OffScreen = nil, true
			elseif not Left and Relative.Z > 0 then
				-- just behind the camera: no box fits, but they are off screen all the same
				OffScreen = true
			end
		end

		if not Left then
			-- Off screen gets an arrow. Otherwise the camera is inside or touching the body: nothing is drawn for
			-- that moment rather than a box stretched across the screen.
			if OffScreen and Settings.Arrows and not Dead then
				local Color, Opacity = Pick(Squad, Settings, Settings.ArrowColor, Settings.ArrowOpacity)
				if Warned then
					Color, Opacity = Settings.WarnColor, Settings.WarnOpacity
				end
				DrawArrow(Relative, Color, Opacity * Fade)
			end

			return
		end

		-- one pixel around the limbs so the line sits just outside the body instead of on it
		Left, Top = math.floor(Left) - 1, math.floor(Top) - 1
		Right, Bottom = math.ceil(Right) + 1, math.ceil(Bottom) + 1
		local Middle = (Left + Right) / 2

		-- boxes and skeletons change color for someone aiming at you, or else for someone you can see
		local Override
		if Warned then
			Override = Settings.WarnColor
		elseif Settings.Sight and not Marked and not Squad and not Dead and CanSee(Entry, Camera, Now) then
			Override = Settings.SightColor
		end

		if Settings.Snaplines and not Dead then
			local Color, Opacity = Pick(Squad, Settings, Settings.SnaplineColor, Settings.SnaplineOpacity)
			Kit.Snapline(Vector2.new(HalfW, HalfH * 2), Vector2.new(Middle, Bottom), Override or Color, Opacity * Fade)
		end

		if Settings.Boxes then
			local Color, Opacity = Pick(Squad, Settings, Settings.BoxColor, Settings.BoxOpacity)
			Color = Override or Color
			Kit.Box(Left, Top, Right, Bottom, Color, Opacity * Fade, Settings.BoxStyle, Settings.BoxFill)
		end

		if Settings.Skeleton then
			local Color, Opacity = Pick(Squad, Settings, Settings.SkeletonColor, Settings.SkeletonOpacity)
			DrawSkeleton(Entry, Override or Color, Opacity * Fade, Bottom - Top < SmallBody)
		end

		if Settings.HeadDot and Head then
			local Point = Inverse * Head.Position
			local Depth = -Point.Z

			if Depth > NearPlane then
				local Color, Opacity = Pick(Squad, Settings, Settings.HeadDotColor, Settings.HeadDotOpacity)
				local Radius = math.clamp(((Game.HitboxRealSizes and Game.HitboxRealSizes[Head]) or Head.Size).Y * 0.5 / Depth * Scale, 2, 60)
				Kit.Ring(ToScreen(Point), Radius, Color, Opacity * Fade)
			end
		end

		if Settings.Look and Head and not Dead then
			local At = Head.Position
			local From, To = Segment(Inverse * At, Inverse * (At + LookDirection(Entry, Now, Head) * LookLength))
			if From then
				local Color, Opacity = Pick(Squad, Settings, Settings.LookColor, Settings.LookOpacity)
				Kit.Stroke(From, To, Color, Opacity * Fade)
			end
		end

		-- the health bar and the text go on the sides picked in the preview on the Players tab
		local Layout = Settings.Layout
		ClearSides()

		if Settings.Health and not Dead then
			-- no bar at all when the health is not known, rather than a full one that never moves
			local Fraction = GetHealth(Entry, Model)
			if Fraction then
				Clear[Layout.Health] = Kit.Health(Left, Top, Right, Bottom, Fraction, Fade, Layout.Health)
			end
		end

		if Settings.Names then
			local Name = if Dead then "Corpse"
				elseif Entry.Player then Game.ShownName(Entry.Player, Settings.DisplayName)
				else Model.Name

			local Color, Opacity = Pick(Squad, Settings, Settings.NameColor, Settings.NameOpacity)
			AddLine(Layout.Name, Name, Color, Opacity * Fade, nil, "Name")
		end

		if Settings.Distance then
			local Studs = math.round(Distance)
			if Entry.Studs ~= Studs then
				Entry.Studs, Entry.StudsText = Studs, string.format("%d studs", Studs)
			end
			AddLine(Layout.Distance, Entry.StudsText, White, Fade, nil, "Info")
		end

		if (Settings.Item or Settings.Attachments) and not Dead then
			local Item = HeldItem(Entry, Now, Settings.Attachments)
			if Item then
				AddLine(Layout.Item, Item, ItemColor, Fade, nil, "Info")
			end
		end

		if not Dead and (Settings.Flags or Warned) then
			local Size = math.max(Kit.TextSize - 3, 11)
			if Warned then
				AddLine(Layout.Flags, "AIMING AT YOU", Settings.WarnColor, Fade, Size, "Flag")
			end
			if Settings.Flags then
				AddFlags(Entry, Now, Layout.Flags, Fade, Size)
			end
		end

		for Side, List in Sides do
			if #List > 0 then
				Kit.Side(Side, List, Left, Top, Right, Bottom, Clear[Side])
			end
		end
	end

	--// Every frame
	local Settings = {}
	local Seen = {}
	local Order = {} -- this frame's entries, farthest first so that nearer ones are drawn over them
	local Hidden = false

	local function Farthest(A, B)
		return (A.Distance or 0) > (B.Distance or 0)
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Enabled = States["Visuals/Players/Enabled"].Value
		local Chams = States["Visuals/Chams/Enabled"].Value

		-- the queue is rebuilt from nothing every frame
		Kit.Begin()

		if not Enabled and not Chams then
			-- everything off: drop every entry once, then do nothing until something is switched back on. Kept, those of
			-- people who leave or respawn meanwhile would keep their connections and adornments
			if not Hidden then
				for _, Entry in Entries do
					Remove(Entry)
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
		Settings.BoxFill = States["Visuals/Players/BoxFill"].Value
		Settings.Names = States["Visuals/Players/Names"].Value
		Settings.NameColor, Settings.NameOpacity = ToggleColor("Visuals/Players/Names")
		-- the Info chips: { Distance = true, ["Held Item"] = true, ["Health Bar"] = true }
		local Info = States["Visuals/Players/Info"].Value or {}
		Settings.Health = Info["Health Bar"] == true
		Settings.Distance = Info.Distance == true
		Settings.Item = Info["Held Item"] == true
		Settings.Attachments = Info.Attachments == true
		Settings.Flags = States["Visuals/Players/Flags"].Value
		Settings.Sight = States["Visuals/Players/Visible"].Value
		Settings.SightColor = States["Visuals/Players/Visible"].Color.Value
		Settings.Warn = States["Visuals/Players/AimWarning"].Value
		Settings.WarnColor, Settings.WarnOpacity = ToggleColor("Visuals/Players/AimWarning")
		Settings.Snaplines = States["Visuals/Players/Snaplines"].Value
		Settings.SnaplineColor, Settings.SnaplineOpacity = ToggleColor("Visuals/Players/Snaplines")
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

		Settings.DisplayName = States["Visuals/Players/NameSource"].Value == "Display Name"
		Settings.Layout = States["Visuals/Players/Layout"].Value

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
		Settings.Mine = Mine and Mine.Position

		table.clear(Seen)
		table.clear(Order)

		for _, Player in Players:GetPlayers() do
			local Character = Player ~= LocalPlayer and Player.Character
			if Character and Character.Parent then
				Seen[Character] = true
				table.insert(Order, GetEntry(Character, Player, false))
			end
		end

		if Settings.Show["Dead Players"] then
			for Corpse in Corpses do
				if Corpse.Parent then
					Seen[Corpse] = true
					table.insert(Order, GetEntry(Corpse, nil, true))
				end
			end
		end

		table.sort(Order, Farthest)

		for _, Entry in Order do
			Update(Entry, Settings, Origin, Now, Camera)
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
