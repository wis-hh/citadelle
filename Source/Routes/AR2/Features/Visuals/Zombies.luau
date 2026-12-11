local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local NearPlane = 0.1 -- studs in front of the camera, anything closer cannot be projected
local CullRadius = 6 -- studs around the root that always hold the whole body
local RetryDelay = 1 -- seconds between new looks at a zombie that is still loading
local ChamsInflate = 1.04 -- adornments a little bigger than the limb, so they never sink into it
local HordeEvery = 0.5 -- seconds between horde searches
local HordeLink = 20 -- studs, zombies this close to each other belong to the same horde
local HordeCooldown = 30 -- seconds between two horde notifications

local Black = Color3.new(0, 0, 0)
local White = Color3.new(1, 1, 1)
local HordeColor = Color3.fromRGB(255, 90, 60)

local FontSizes = { Small = 13, Medium = 15, Large = 18 }

-- the same immediate drawing as the player ESP, see Features/Visuals/Players.luau
local Immediate = DrawingImmediate
local Fonts = (Immediate and Immediate.Fonts) or (Drawing and Drawing.Fonts) or {}
local TextFont = Fonts.Plex or Fonts.UI or 2
local PaintLayer = 2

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

	--// Draw queue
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
		warn("[Citadelle] zombie ESP: this executor has no DrawingImmediate, only the highlight and alerts will work")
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
	local function KnownName(Model)
		if Inspect and Inspect.GetKnownName then
			local Ok, Name = pcall(Inspect.GetKnownName, Inspect, Model)
			if Ok and type(Name) == "string" then
				return Name
			end
		end
		return "Infected"
	end

	-- the animator states are replicated as values in the model's Animator folder, Buried among them
	local function IsBuried(Entry)
		local Folder = Entry.StateFolder
		if not Folder or not Folder.Parent then
			Folder = Entry.Model:FindFirstChild("Animator")
			Entry.StateFolder = Folder
		end
		local Value = Folder and Folder:FindFirstChild("Buried")
		return Value ~= nil and Value:IsA("ValueBase") and (Value :: any).Value == true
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
	end

	local function UpdateChams(Entry, Settings)
		if Entry.ChamsFor ~= Entry.Parts then
			DestroyChams(Entry)
			Entry.ChamsFor = Entry.Parts

			for _, Part in Entry.Parts do
				local Adornment = Instance.new("BoxHandleAdornment")
				Adornment.Adornee = Part
				Adornment.ZIndex = 5
				Adornment.AlwaysOnTop = true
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

		local Recolor = State.Color ~= Color
		local Fade = State.Transparency == nil or math.abs(State.Transparency - Transparency) > 0.004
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

	local function MaybeVisible(Relative)
		local Depth = -Relative.Z

		if Depth < -CullRadius then
			return false
		end

		return math.abs(Relative.X) <= Depth * TanX + CullRadius * SecX
			and math.abs(Relative.Y) <= Depth * TanY + CullRadius * SecY
	end

	local function FitBox(Parts)
		local MinX, MinY, MaxX, MaxY = math.huge, math.huge, -math.huge, -math.huge

		for _, Part in Parts do
			local Relative = Inverse * Part.CFrame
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

	--// Pieces
	local function ToggleColor(Flag)
		local Toggle = States[Flag]
		return Toggle.Color.Value, 1 - Toggle.Color.Alpha
	end

	local function DrawText(Text, Position, Color, Opacity, Settings, Size)
		Size = Size or Settings.TextSize
		if Settings.Outline then
			Push("OutlinedText", Position, TextFont, Size, Color, Opacity, Black, Opacity, Text, true)
		else
			Push("Text", Position, TextFont, Size, Color, Opacity, Text, true)
		end
	end

	local function Line(From, To, Color, Opacity, Thickness)
		Push("Line", From, To, Color, Opacity, Thickness)
	end

	-- the direction each corner's two lines run in, made once
	local CornerAcross = { Vector2.new(1, 0), Vector2.new(-1, 0), Vector2.new(1, 0), Vector2.new(-1, 0) }
	local CornerDown = { Vector2.new(0, 1), Vector2.new(0, 1), Vector2.new(0, -1), Vector2.new(0, -1) }

	local function DrawBox(Left, Top, Right, Bottom, Color, Opacity, Style)
		local Width, Height = Right - Left, Bottom - Top

		if Style == "Corners" then
			local Length = math.max(math.floor(math.min(Width, Height) * 0.25), 3)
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

	local function JointPoint(Entry, Key)
		local Ending = Ends[Key]
		if Ending then
			local Part = Entry.Named[Ending]
			return Part and Part.Position
		end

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

	--// One zombie
	local function Draw(Entry, Settings)
		local Relative = Inverse * Entry.Root.Position
		if not MaybeVisible(Relative) then
			return
		end

		local Left, Top, Right, Bottom = FitBox(Entry.Parts)
		if not Left or Right < 0 or Left > HalfW * 2 or Bottom < 0 or Top > HalfH * 2 then
			return
		end

		Left, Top = math.floor(Left) - 1, math.floor(Top) - 1
		Right, Bottom = math.ceil(Right) + 1, math.ceil(Bottom) + 1
		local Middle = (Left + Right) / 2

		if Settings.Boxes then
			DrawBox(Left, Top, Right, Bottom, Settings.BoxColor, Settings.BoxOpacity, Settings.BoxStyle)
		end

		if Settings.Skeleton then
			DrawSkeleton(Entry, Settings.SkeletonColor, Settings.SkeletonOpacity)
		end

		local TextSize = Settings.TextSize

		if Settings.Names then
			DrawText(KnownName(Entry.Model), Vector2.new(Middle, Top - TextSize - 2), Settings.NameColor, Settings.NameOpacity, Settings)
		end

		local Below = Bottom + 2

		if Settings.Type then
			local Text = Entry.Type.Label
			if IsBuried(Entry) then
				Text ..= " (buried)"
			end
			DrawText(Text, Vector2.new(Middle, Below), White, 1, Settings)
			Below += TextSize
		end

		if Settings.Distance then
			DrawText(string.format("%d studs", math.round(Entry.Distance)), Vector2.new(Middle, Below), White, 1, Settings)
		end
	end

	--// Hordes
	-- Zombies are linked when they stand within HordeLink studs of each other, and a group of linked zombies is a
	-- horde once it has HordeSize members. Searched a couple of times a second, the label follows the members every frame.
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

		local Positions = table.create(Total)
		for Index, Entry in Candidates do
			Positions[Index] = Entry.Root.Position
		end

		local LinkSquared = HordeLink * HordeLink
		for A = 1, Total - 1 do
			local PositionA = Positions[A]
			for B = A + 1, Total do
				local Offset = Positions[B] - PositionA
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

				local Relative = Inverse * (Centre + Vector3.new(0, 4, 0))
				if -Relative.Z > NearPlane then
					local Point = ToScreen(Relative)
					local Text = string.format("HORDE  %d  |  %d studs", Alive, math.round(Distance))
					DrawText(Text, Point, HordeColor, 1, Settings, Settings.TextSize + 2)
				end
			end
		end

		return Closest, ClosestSize
	end

	--// Every frame
	local Settings = {}
	local Candidates = {}
	local Hidden = false

	local function ByDistance(A, B)
		return A.Distance < B.Distance
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Enabled = States["Visuals/Zombies/Enabled"].Value
		local Highlight = States["Visuals/Zombies/Highlight"].Value
		local Horde = States["Visuals/Zombies/Horde"].Value
		local Special = States["Visuals/Zombies/Special"].Value

		Count = 0

		if not Enabled and not Highlight and not Horde and not Special then
			if not Hidden then
				for _, Entry in Entries do
					HideChams(Entry)
				end
				-- forgotten, so switching the warning back on can alert again
				table.clear(Hordes)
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
		Settings.Names = States["Visuals/Zombies/Names"].Value
		Settings.NameColor, Settings.NameOpacity = ToggleColor("Visuals/Zombies/Names")
		Settings.Skeleton = States["Visuals/Zombies/Skeleton"].Value
		Settings.SkeletonColor, Settings.SkeletonOpacity = ToggleColor("Visuals/Zombies/Skeleton")
		Settings.HighlightColor, Settings.HighlightOpacity = ToggleColor("Visuals/Zombies/Highlight")
		Settings.Type = States["Visuals/Zombies/Type"].Value
		Settings.Distance = States["Visuals/Zombies/Distance"].Value

		-- the text matches the player ESP
		Settings.TextSize = FontSizes[States["Visuals/Players/TextSize"].Value] or FontSizes.Medium
		Settings.Outline = States["Visuals/Players/TextOutline"].Value

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Mine then Mine.Position else Camera.CFrame.Position
		local Now = os.clock()

		-- every zombie in range, the rest is never projected
		table.clear(Candidates)

		for Model in Models do
			if not Model.Parent then
				continue
			end

			local Entry = GetEntry(Model)
			if Entry.Dirty and Now >= Entry.NextRebuild then
				Rebuild(Entry)
			end

			local Root = Entry.Root
			if Root and Root.Parent and #Entry.Parts > 0 then
				Entry.Distance = (Root.Position - Origin).Magnitude
				if Entry.Distance <= Settings.MaxDistance then
					table.insert(Candidates, Entry)
					continue
				end
			end

			HideChams(Entry)
		end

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

			DrawHordes(Settings, Origin)
		elseif #Hordes > 0 then
			table.clear(Hordes)
		end

		-- only the nearest MaxCount are drawn and highlighted
		table.sort(Candidates, ByDistance)

		for Index, Entry in Candidates do
			if Index > Settings.MaxCount then
				HideChams(Entry)
				continue
			end

			if Highlight then
				UpdateChams(Entry, Settings)
			else
				HideChams(Entry)
			end

			if Enabled then
				Draw(Entry, Settings)
			end
		end
	end))

	Base.OnCleanup(function()
		for _, Entry in Entries do
			Remove(Entry)
		end
		table.clear(Entries)
		table.clear(Models)
		table.clear(Hordes)
	end)
end
