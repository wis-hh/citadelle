local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Esp = require("@core/Esp")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local NearPlane = 0.1 -- studs in front of the camera, anything closer cannot be projected
local CullRadius = 6 -- studs around the root that always hold the whole body
local RetryDelay = 1 -- seconds between new looks at a zombie that is still loading
local ChamsInflate = 1.04 -- adornments a little bigger than the limb, so they never sink into it
local MeasureEvery = 0.25 -- seconds between new looks at the sizes and joints of a body
local StatesEvery = 0.5 -- seconds between new looks for a zombie's state values and its learnt name
local TopSpeed = 60 -- studs a second, more than any zombie runs
local LongestSkip = 60 -- studs of movement after which a zombie out of range is looked at again whatever its distance was
local HordeEvery = 0.5 -- seconds between horde searches
local HordeLink = 20 -- studs, zombies this close to each other belong to the same horde
local HordeCooldown = 30 -- seconds between two horde notifications

local White = Color3.new(1, 1, 1)
local Muted = Color3.fromRGB(210, 210, 210)
local HordeColor = Color3.fromRGB(255, 90, 60)

-- the flag beside the box for what a zombie is doing (its AgroState), nothing for a wandering one
local Behaviors = {
	Attacking = { "CHASING", Color3.fromRGB(255, 70, 70) },
	Investigating = { "ALERT", Color3.fromRGB(255, 215, 70) },
}

-- the values read out of a zombie's Animator folder
local StateNames = { "AgroState", "Buried" }

-- unusual zombies are marked in a color of their own
local TagColors = {
	Rare = Color3.fromRGB(255, 215, 90),
	Special = Color3.fromRGB(255, 95, 200),
	Legacy = Color3.fromRGB(255, 140, 50),
	Event = Color3.fromRGB(70, 235, 215),
}

-- Zombies are R15 rigs with the same limbs and Motor6D names as players (the game's zombie animator waits for
-- exactly these). The root part is left out of the box, it does not follow the pose.
local BodyNames = {
	"Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
}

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

local Ends = { Head = "Head", LeftHand = "LeftHand", RightHand = "RightHand", LeftFoot = "LeftFoot", RightFoot = "RightFoot" }

-- The game's zombie configs mark unusual zombies with these flags (the pointer label reads them the same way,
-- config[Tag .. "Tag"]). The config is picked by the zombie model's name.
local TagNames = { "Rare", "Special", "Legacy", "Event" }

return function(self)
	local ZombieConfigs, Inspect
	pcall(function()
		ZombieConfigs = Game.Configs.Zombies
	end)
	pcall(function()
		Inspect = Game.Interface.Inspect
	end)

	local ChamsParent = CoreGui
	if typeof(gethui) == "function" then
		pcall(function()
			ChamsParent = gethui()
		end)
	end

	local Models = {} -- every model in workspace.Zombies
	local Entries = {}

	-- the same drawing kit as the player ESP, see Core/Esp
	local Kit = Esp(States, Base.OnCleanup, 1)

	if not Kit.Ready then
		warn("[Citadelle] zombie ESP: this executor cannot draw, only the highlight and alerts will work")
	end

	--// Config lookups, cached per zombie name
	local TypeCache = {}

	local function TypeInfo(Name)
		local Info = TypeCache[Name]
		if Info then
			return Info
		end

		local Tags = {}
		if ZombieConfigs then
			local Ok, Config = pcall(ZombieConfigs.Get, ZombieConfigs, Name)
			if Ok and type(Config) == "table" then
				for _, Tag in TagNames do
					local Ok2, Value = pcall(function()
						return Config[Tag .. "Tag"]
					end)
					if Ok2 and Value then
						table.insert(Tags, Tag)
					end
				end
			end
		end

		Info = { Tags = Tags, Label = if #Tags > 0 then string.format("%s [%s]", Name, table.concat(Tags, ", ")) else Name }
		TypeCache[Name] = Info
		return Info
	end

	-- the name the game shows after you inspected this zombie, "Infected" (the game's own word) until then
	local function KnownName(Entry, Now)
		if Now < Entry.NextName then
			return Entry.KnownName
		end
		Entry.NextName = Now + StatesEvery
		Entry.KnownName = "Infected"

		if Inspect and Inspect.GetKnownName then
			local Ok, Name = pcall(Inspect.GetKnownName, Inspect, Entry.Model)
			if Ok and type(Name) == "string" then
				Entry.KnownName = Name
			end
		end
		return Entry.KnownName
	end

	-- the animator states are replicated as values in the model's Animator folder, Buried and AgroState among them. The
	-- value objects are kept and only looked for again now and then, so a state costs one read
	local function StateOf(Entry, Name, Now)
		local States = Entry.States

		if Now >= Entry.NextStates then
			Entry.NextStates = Now + StatesEvery

			local Folder = Entry.Model:FindFirstChild("Animator")
			for _, Key in StateNames do
				local Value = Folder and Folder:FindFirstChild(Key)
				States[Key] = if Value and Value:IsA("ValueBase") then Value else nil
			end
		end

		local Value = States[Name]
		return if Value then (Value :: any).Value else nil
	end

	--// Chams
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
		Entry.ChamsFor = nil
		Entry.ChamState = nil
	end

	local function Remove(Entry)
		for _, Connection in Entry.Connections do
			Connection:Disconnect()
		end

		DestroyChams(Entry)
		Entries[Entry.Model] = nil
		Entry.Gone = true
	end

	local function UpdateChams(Entry, Settings)
		if Entry.ChamsFor ~= Entry.Parts then
			DestroyChams(Entry)
			Entry.ChamsFor = Entry.Parts

			for _, Part in Entry.Parts do
				local Adornment = Instance.new("BoxHandleAdornment")
				Adornment.Adornee = Part
				Adornment.ZIndex = 5
				Adornment.AlwaysOnTop = Settings.ChamsWalls
				Adornment.Visible = false
				Adornment.Parent = ChamsParent
				Entry.Chams[Part] = Adornment
			end
		end

		local Color = Settings.HighlightColor
		-- half see-through at full color opacity, the color's own alpha fades it further
		local Transparency = 1 - Settings.HighlightOpacity * 0.5

		-- what was written is kept and compared with instead of read back, sizes are looked at a few times a second
		local State = Entry.ChamState
		if not State then
			State = { Sizes = {}, NextSize = 0 }
			Entry.ChamState = State
		end

		local Now = os.clock()
		local Resize = Now >= State.NextSize
		if Resize then
			State.NextSize = Now + 0.25
		end

		if State.Walls ~= Settings.ChamsWalls then
			State.Walls = Settings.ChamsWalls
			for _, Adornment in Entry.Chams do
				Adornment.AlwaysOnTop = Settings.ChamsWalls
			end
		end

		local Recolor = State.Color ~= Color
		local Fade = State.Transparency == nil or math.abs(State.Transparency - Transparency) > 0.004
		local Show = not Entry.ChamsShown
		local Real = Game.HitboxRealSizes

		-- most frames nothing changed, and the adornments are not walked at all
		if not (Resize or Recolor or Fade or Show) then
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
			if Fade then
				Adornment.Transparency = Transparency
			end
			if Show then
				Adornment.Visible = true
			end
		end

		State.Color = Color
		if Fade then
			State.Transparency = Transparency
		end

		Entry.ChamsShown = true
	end

	--// Parts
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
		Entry.Dirty = #Parts < #BodyNames
		Entry.NextRebuild = os.clock() + RetryDelay
	end

	local function GetEntry(Model)
		local Entry = Entries[Model]
		if Entry then
			return Entry
		end

		Entry = {
			Model = Model,
			Type = TypeInfo(Model.Name),
			Parts = {},
			Named = {},
			Motors = {},
			Chams = {},
			ChamsShown = false,
			Connections = {},
			Dirty = true,
			NextRebuild = 0,
			Distance = 0,
			Skip = 0,
			States = {},
			NextStates = 0,
			NextName = 0,
			Halves = {},
			Frames = {},
			NextMeasure = 0,
			JointLimbs = {},
			JointOffsets = {},
			NextJoints = 0,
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

	--// The zombies folder is watched instead of read every frame
	local function WatchFolder(Folder)
		for _, Child in Folder:GetChildren() do
			if Child:IsA("Model") then
				Models[Child] = true
			end
		end

		Tracker.Connection(Folder.ChildAdded:Connect(function(Child)
			if Child:IsA("Model") then
				Models[Child] = true
			end
		end))

		Tracker.Connection(Folder.ChildRemoved:Connect(function(Child)
			Models[Child] = nil
			local Entry = Entries[Child]
			if Entry then
				Remove(Entry)
			end
		end))
	end

	Tracker.NewThread(function()
		local Folder = workspace:WaitForChild("Zombies", 30)
		if Folder then
			WatchFolder(Folder)
		end
	end)

	--// Projection, the same hand-made projection as the player ESP
	local Inverse = CFrame.identity
	local HalfW, HalfH, Scale = 0, 0, 1
	local TanX, TanY, SecX, SecY = 1, 1, 1, 1

	local function ToScreen(Relative)
		local Depth = -Relative.Z
		return Vector2.new(HalfW + Relative.X / Depth * Scale, HalfH - Relative.Y / Depth * Scale)
	end

	-- both ends are in the camera's space already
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

	local function MaybeVisible(Relative)
		local Depth = -Relative.Z

		if Depth < -CullRadius then
			return false
		end

		return math.abs(Relative.X) <= Depth * TanX + CullRadius * SecX
			and math.abs(Relative.Y) <= Depth * TanY + CullRadius * SecY
	end

	-- Half the size of every limb. A limb does not change size while it moves, so this is read a few times a second
	-- instead of every frame (at uneven times, so that everyone's do not fall in the same frame).
	local function Measure(Entry, Now)
		local Real = Game.HitboxRealSizes

		for Index, Part in Entry.Parts do
			-- an enlarged head (Hitbox Expander) still draws at its real size
			Entry.Halves[Index] = ((Real and Real[Part]) or Part.Size) * 0.5
		end

		Entry.MeasuredFor = Entry.Parts
		Entry.NextMeasure = Now + MeasureEvery * (0.75 + math.random() * 0.5)
	end

	local function FitBox(Entry, Now)
		if Entry.MeasuredFor ~= Entry.Parts or Now >= Entry.NextMeasure then
			Measure(Entry, Now)
		end

		local Halves, Frames = Entry.Halves, Entry.Frames
		-- the edges as x and y over the depth, turned into pixels at the end
		local MinX, MinY, MaxX, MaxY = math.huge, math.huge, -math.huge, -math.huge

		for Index, Part in Entry.Parts do
			local Relative = Inverse * Part.CFrame
			Frames[Index] = Relative

			local Centre = Relative.Position
			local Half = Halves[Index]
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

	--// Pieces
	local function ToggleColor(Flag)
		local Toggle = States[Flag]
		return Toggle.Color.Value, 1 - Toggle.Color.Alpha
	end

	-- Which limb each joint moves with, and where in that limb it sits: the C1 of the motor, which follows every animation.
	-- The game never changes a C1, so this too is read a few times a second.
	local function FindJoints(Entry, Now)
		local Limbs, Offsets = Entry.JointLimbs, Entry.JointOffsets
		table.clear(Limbs)

		for Key, Joint in Joints do
			local Motor = Entry.Motors[Key]
			local Part = Motor and Motor.Part1
			local Index = Part and table.find(Entry.Parts, Part)

			if Index then
				Limbs[Key], Offsets[Key] = Index, Motor.C1.Position
			else
				Limbs[Key], Offsets[Key] = table.find(Entry.Parts, Entry.Named[Joint[1]]), Vector3.zero
			end
		end

		-- the ends of the limbs are drawn to the part's centre
		for Key, Name in Ends do
			Limbs[Key], Offsets[Key] = table.find(Entry.Parts, Entry.Named[Name]), Vector3.zero
		end

		Entry.JointsFor = Entry.Parts
		Entry.NextJoints = Now + MeasureEvery * (0.75 + math.random() * 0.5)
	end

	-- the joints of the body being drawn, in the camera's space and on the screen
	local Spots, Points = {}, {}

	-- after FitBox, which leaves every limb's place in the camera's space in Entry.Frames
	local Strokes = {} -- the bones of the body being drawn, as Kit.Lines takes them

	local SmallBody = 60 -- pixels: a skeleton shorter than this is drawn without its black edges

	local function DrawSkeleton(Entry, Now, Color, Opacity, Bare)
		if Entry.JointsFor ~= Entry.Parts or Now >= Entry.NextJoints then
			FindJoints(Entry, Now)
		end

		table.clear(Spots)
		table.clear(Points)
		local Count = 0

		for Key, Index in Entry.JointLimbs do
			local Spot = Entry.Frames[Index] * Entry.JointOffsets[Key]
			Spots[Key] = Spot
			if -Spot.Z > NearPlane then
				Points[Key] = ToScreen(Spot)
			end
		end

		for _, Bone in Bones do
			local From, To = Bone[1], Bone[2]
			local A, B = Points[From], Points[To]

			if not (A and B) then
				A = nil
				if Spots[From] and Spots[To] then
					A, B = Segment(Spots[From], Spots[To])
				end
			end

			if A then
				Strokes[Count + 1], Strokes[Count + 2] = A, B
				Count += 2
			end
		end

		Kit.Lines(Strokes, Count, Color, Opacity, Bare)
	end

	--// One zombie
	local DefaultLayout = { Name = "Top", Distance = "Bottom", Item = "Bottom", Flags = "Right" }

	-- The text around one body, by side. The tables are kept: a body has up to a dozen lines and there are many bodies.
	local Sides = { Top = {}, Bottom = {}, Left = {}, Right = {} }
	local Lines, LineCount = {}, 0

	local function ClearSides()
		LineCount = 0
		for _, List in Sides do
			table.clear(List)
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

	-- one line of the text around a body, on the side the layout puts it
	local function Add(Layout, Key, ...)
		AddLine(Layout[Key] or DefaultLayout[Key], ...)
	end

	local function DistanceText(Entry)
		local Studs = math.round(Entry.Distance)
		if Entry.Studs ~= Studs then
			Entry.Studs, Entry.StudsText = Studs, string.format("%d studs", Studs)
		end
		return Entry.StudsText
	end

	local function Draw(Entry, Settings, Now)
		local Left, Top, Right, Bottom = FitBox(Entry, Now)
		if not Left or Right < 0 or Left > HalfW * 2 or Bottom < 0 or Top > HalfH * 2 then
			return
		end

		Left, Top = math.floor(Left) - 1, math.floor(Top) - 1
		Right, Bottom = math.ceil(Right) + 1, math.ceil(Bottom) + 1
		local Middle = (Left + Right) / 2

		Kit.Body(Entry)

		local Unusual = TagColors[Entry.Type.Tags[1]]
		local Fade = Kit.Fade(Entry.Distance, Settings.MaxDistance)

		if Settings.Boxes then
			Kit.Box(Left, Top, Right, Bottom, Settings.BoxColor, Settings.BoxOpacity * Fade, Settings.BoxStyle, Settings.BoxFill)
		end

		if Settings.Skeleton then
			DrawSkeleton(Entry, Now, Settings.SkeletonColor, Settings.SkeletonOpacity * Fade, Bottom - Top < SmallBody)
		end

		-- the text goes on the sides picked in the preview on this tab, in the order the preview stacks it
		local Layout = Settings.Layout
		ClearSides()

		if Settings.Names then
			Add(Layout, "Name", KnownName(Entry, Now), Unusual or Settings.NameColor, Settings.NameOpacity * Fade, nil, "Name")
		end

		if Settings.Distance then
			Add(Layout, "Distance", DistanceText(Entry), Muted, Fade, nil, "Info")
		end

		if Settings.Type then
			local Text = Entry.Type.Label
			if StateOf(Entry, "Buried", Now) == true then
				Text ..= " (buried)"
			end
			Add(Layout, "Item", Text, Unusual or White, Fade, nil, "Info")
		end

		local Behavior = Settings.Chase and Behaviors[StateOf(Entry, "AgroState", Now)]
		if Behavior then
			Add(Layout, "Flags", Behavior[1], Behavior[2], Fade, math.max(Kit.TextSize - 3, 11), "Flag")
		end

		for Side, List in Sides do
			if #List > 0 then
				Kit.Side(Side, List, Left, Top, Right, Bottom, 0)
			end
		end
	end

	--// Hordes
	-- Zombies are linked when they stand within HordeLink studs of each other, and a group of linked zombies is a
	-- horde once it has HordeSize members. Searched a couple of times a second, the label follows the members every frame.
	-- Candidates come nearest first: two that differ by more than HordeLink in how far they are from you cannot be that
	-- close to each other, so each is only compared with the few that follow it.
	local Hordes = {}
	local NextHorde = 0
	local LastHordeAlert = -math.huge

	local function FindHordes(Candidates, Size)
		table.clear(Hordes)

		local Total = #Candidates
		local Parent = table.create(Total, 0)
		for Index = 1, Total do
			Parent[Index] = Index
		end

		local function Find(Index)
			while Parent[Index] ~= Index do
				Parent[Index] = Parent[Parent[Index]]
				Index = Parent[Index]
			end
			return Index
		end

		local LinkSquared = HordeLink * HordeLink
		for A = 1, Total - 1 do
			local First = Candidates[A]
			local PositionA, Furthest = First.Position, First.Distance + HordeLink + 0.01
			for B = A + 1, Total do
				local Second = Candidates[B]
				if Second.Distance > Furthest then
					break
				end

				local Offset = Second.Position - PositionA
				if Offset:Dot(Offset) <= LinkSquared then
					local RootA, RootB = Find(A), Find(B)
					if RootA ~= RootB then
						Parent[RootA] = RootB
					end
				end
			end
		end

		local Groups = {}
		for Index, Entry in Candidates do
			local Root = Find(Index)
			local Group = Groups[Root]
			if not Group then
				Group = {}
				Groups[Root] = Group
			end
			table.insert(Group, Entry)
		end

		for _, Group in Groups do
			if #Group >= Size then
				table.insert(Hordes, Group)
			end
		end
	end

	local function DrawHordes(Settings, Origin)
		Kit.Body()

		local Closest, ClosestSize = math.huge, 0

		for _, Group in Hordes do
			local Sum, Alive = Vector3.zero, 0
			for _, Entry in Group do
				local Root = Entry.Root
				if Root and Root.Parent then
					Sum += Root.Position
					Alive += 1
				end
			end

			if Alive > 0 then
				local Centre = Sum / Alive
				local Distance = (Centre - Origin).Magnitude
				if Distance < Closest then
					Closest, ClosestSize = Distance, Alive
				end

				local Relative = Inverse * (Centre + Vector3.new(0, 8, 0))
				if -Relative.Z > NearPlane then
					local Point = ToScreen(Relative)
					local Text = string.format("HORDE x%d   %d studs", Alive, math.round(Distance))
					Kit.Text(Text, Point, HordeColor, 1, Kit.TextSize + 2)
				end
			end
		end

		return Closest, ClosestSize
	end

	--// Every frame
	local Settings = {}
	local Candidates, Previous = {}, {} -- the zombies in range, nearest first, this frame's and the last one's
	local Hidden = false

	-- How far you and a zombie can have moved towards each other since the start, at most. A zombie that was 100 studs
	-- past the range is left alone until this has grown by 100: most of them are far away and stay there.
	local Travelled = 0
	local LastOrigin, LastTime, LastRange = nil, 0, 0

	local function Look(Entry, Origin, Now)
		Entry.LookedAt = Now

		if Entry.Dirty and Now >= Entry.NextRebuild then
			Rebuild(Entry)
		end

		local Root = Entry.Root
		if Root and #Entry.Parts > 0 then
			local Position = Root.Position
			local Distance = (Position - Origin).Magnitude

			if Distance > Settings.MaxDistance then
				Entry.Skip = Travelled + math.min(Distance - Settings.MaxDistance, LongestSkip)
			elseif Root.Parent and Entry.Model.Parent then
				Entry.Position, Entry.Distance = Position, Distance
				table.insert(Candidates, Entry)
				return
			end
		end

		HideChams(Entry)
	end

	-- Candidates start out in last frame's order, which is nearly right: an insertion sort gets through that in one pass
	local function Arrange()
		for Index = 2, #Candidates do
			local Entry = Candidates[Index]
			local Distance = Entry.Distance
			local At = Index - 1

			while At > 0 and Candidates[At].Distance > Distance do
				Candidates[At + 1] = Candidates[At]
				At -= 1
			end

			if At + 1 ~= Index then
				Candidates[At + 1] = Entry
			end
		end
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Enabled = States["Visuals/Zombies/Enabled"].Value
		local Highlight = States["Visuals/Zombies/Highlight"].Value
		local Horde = States["Visuals/Zombies/Horde"].Value
		local Special = States["Visuals/Zombies/Special"].Value

		Kit.Begin()

		if not Enabled and not Highlight and not Horde and not Special then
			if not Hidden then
				for _, Entry in Entries do
					DestroyChams(Entry)
				end
				-- forgotten, so switching the warning back on can alert again
				table.clear(Hordes)
				table.clear(Candidates)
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

		Settings.MaxDistance = States["Visuals/Zombies/MaxDistance"].Value
		Settings.MaxCount = States["Visuals/Zombies/MaxCount"].Value
		Settings.Boxes = States["Visuals/Zombies/Boxes"].Value
		Settings.BoxColor, Settings.BoxOpacity = ToggleColor("Visuals/Zombies/Boxes")
		Settings.BoxStyle = States["Visuals/Zombies/BoxStyle"].Value
		Settings.BoxFill = States["Visuals/Zombies/BoxFill"].Value
		Settings.Names = States["Visuals/Zombies/Names"].Value
		Settings.NameColor, Settings.NameOpacity = ToggleColor("Visuals/Zombies/Names")
		Settings.Skeleton = States["Visuals/Zombies/Skeleton"].Value
		Settings.SkeletonColor, Settings.SkeletonOpacity = ToggleColor("Visuals/Zombies/Skeleton")
		Settings.HighlightColor, Settings.HighlightOpacity = ToggleColor("Visuals/Zombies/Highlight")
		Settings.Type = States["Visuals/Zombies/Type"].Value
		Settings.Chase = States["Visuals/Zombies/Chase"].Value
		Settings.Distance = States["Visuals/Zombies/Distance"].Value
		Settings.ChamsWalls = States["Visuals/Zombies/ChamsWalls"].Value
		Settings.Layout = States["Visuals/Zombies/Layout"].Value

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Mine then Mine.Position else Camera.CFrame.Position
		local Now = os.clock()

		if LastOrigin then
			Travelled += (Origin - LastOrigin).Magnitude + (Now - LastTime) * TopSpeed + math.max(Settings.MaxDistance - LastRange, 0)
		end
		LastOrigin, LastTime, LastRange = Origin, Now, Settings.MaxDistance

		-- every zombie in range, the rest is never projected. The ones of the last frame go first, in their order
		Candidates, Previous = Previous, Candidates
		table.clear(Candidates)

		for _, Entry in Previous do
			if not Entry.Gone then
				Look(Entry, Origin, Now)
			end
		end

		for Model in Models do
			local Entry = GetEntry(Model)
			if Entry.LookedAt ~= Now and Travelled >= Entry.Skip then
				Look(Entry, Origin, Now)
			end
		end

		Arrange()

		-- an unusual zombie is announced once, when it first comes in range
		if Special then
			for _, Entry in Candidates do
				if not Entry.Announced and #Entry.Type.Tags > 0 then
					Entry.Announced = true
					Base.Notify({
						Text = string.format("%s zombie nearby: %s  |  %d studs", table.concat(Entry.Type.Tags, ", "), Entry.Model.Name, math.round(Entry.Distance)),
						Icon = "info",
					})
				end
			end
		end

		if Horde then
			if Now >= NextHorde then
				NextHorde = Now + HordeEvery
				local HadHorde = #Hordes > 0
				FindHordes(Candidates, States["Visuals/Zombies/HordeSize"].Value)

				if not HadHorde and #Hordes > 0 and Now - LastHordeAlert >= HordeCooldown then
					LastHordeAlert = Now
					local Biggest = 0
					for _, Group in Hordes do
						Biggest = math.max(Biggest, #Group)
					end
					Base.Notify({ Text = string.format("Horde nearby: %d zombies close together", Biggest), Icon = "info" })
				end
			end
		elseif #Hordes > 0 then
			table.clear(Hordes)
		end

		-- only the nearest MaxCount are drawn and highlighted, farthest first, so that nearer ones are drawn over them
		for Index = #Candidates, 1, -1 do
			local Entry = Candidates[Index]

			if Index > Settings.MaxCount then
				HideChams(Entry)
				continue
			end

			local Visible = MaybeVisible(Inverse * Entry.Position)

			-- the adornments follow the limbs by themselves, so those off screen need nothing until they are back on it
			if not Highlight then
				HideChams(Entry)
			elseif Visible then
				UpdateChams(Entry, Settings)
			end

			if Enabled and Visible then
				Draw(Entry, Settings, Now)
			end
		end

		-- last, so that the horde labels are over the zombies they stand for
		if Horde then
			DrawHordes(Settings, Origin)
		end
	end))

	Base.OnCleanup(function()
		for _, Entry in Entries do
			Remove(Entry)
		end
		table.clear(Entries)
		table.clear(Models)
		table.clear(Hordes)
		table.clear(Candidates)
		table.clear(Previous)
	end)
end
