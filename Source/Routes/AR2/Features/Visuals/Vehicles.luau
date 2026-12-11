local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local NearPlane = 0.1 -- studs in front of the camera, anything closer cannot be projected
local MaxHighlights = 25 -- Roblox draws at most 31 highlights at once, the player and zombie chams use none
local Black = Color3.new(0, 0, 0)
local White = Color3.new(1, 1, 1)

local FontSizes = { Small = 13, Medium = 15, Large = 18 }

-- the same immediate drawing as the player ESP, see Features/Visuals/Players.luau
local Immediate = DrawingImmediate
local Fonts = (Immediate and Immediate.Fonts) or (Drawing and Drawing.Fonts) or {}
local TextFont = Fonts.Plex or Fonts.UI or 2
local PaintLayer = 2

-- Every vehicle is a model in workspace.Vehicles (the server keeps them all there, up to Configs/VehicleLimits.MaxVehicles).
-- The box is the model's own bounding box, which turns with the vehicle, so it fits from every angle.
return function(self)
	local ChamsParent = CoreGui
	if typeof(gethui) == "function" then
		pcall(function()
			ChamsParent = gethui()
		end)
	end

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
		warn("[Citadelle] vehicle ESP: this executor has no DrawingImmediate, only the highlight will work")
	end

	--// Names, from the vehicle's own Config module, the same way the game's mouse-over text gets them
	local Names = setmetatable({}, { __mode = "k" })

	local function NameOf(Model)
		local Name = Names[Model]
		if not Name then
			local Ok, Result = pcall(function()
				return Game.Interface.Vehicle:GetDisplayName(Model)
			end)
			Name = if Ok and type(Result) == "string" then Result else Model.Name
			Names[Model] = Name
		end
		return Name
	end

	--// Highlights, one per vehicle in range
	local Highlights = setmetatable({}, { __mode = "k" })

	local function ShowHighlight(Model, Color, Opacity)
		local Highlight = Highlights[Model]

		if not Highlight or not Highlight.Parent then
			Highlight = Instance.new("Highlight")
			Highlight.Name = "CitadelleVehicle"
			Highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			Highlight.OutlineTransparency = 0
			Highlight.Parent = ChamsParent
			Highlights[Model] = Highlight
		end

		Highlight.Adornee = Model
		Highlight.FillColor = Color
		Highlight.OutlineColor = Color
		Highlight.FillTransparency = 1 - Opacity * 0.35
		Highlight.Enabled = true
	end

	local function HideHighlight(Model)
		local Highlight = Highlights[Model]
		if Highlight then
			Highlight.Enabled = false
		end
	end

	--// Projection, the same hand-made projection as the player ESP
	local Inverse = CFrame.identity
	local HalfW, HalfH, Scale = 0, 0, 1

	-- the screen box around an oriented box, or nil when any corner is behind the camera
	local function FitBox(Frame, Size)
		local Relative = Inverse * Frame
		local Half = Size * 0.5
		local Centre = Relative.Position
		local X = Relative.XVector * Half.X
		local Y = Relative.YVector * Half.Y
		local Z = Relative.ZVector * Half.Z

		local MinX, MinY, MaxX, MaxY = math.huge, math.huge, -math.huge, -math.huge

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

		return MinX, MinY, MaxX, MaxY
	end

	-- one point on the screen, nil when it is behind the camera
	local function Project(Position)
		local Point = Inverse * Position
		local Depth = -Point.Z
		if Depth <= NearPlane then
			return nil
		end
		return Vector2.new(HalfW + Point.X / Depth * Scale, HalfH - Point.Y / Depth * Scale)
	end

	--// Pieces
	local function ToggleColor(Flag)
		local Toggle = States[Flag]
		return Toggle.Color.Value, 1 - Toggle.Color.Alpha
	end

	local function DrawText(Text, Position, Color, Opacity, Settings)
		if Settings.Outline then
			Push("OutlinedText", Position, TextFont, Settings.TextSize, Color, Opacity, Black, Opacity, Text, true)
		else
			Push("Text", Position, TextFont, Settings.TextSize, Color, Opacity, Text, true)
		end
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
				Push("Line", Point - Across, Point + Across * (Length + 1), Black, Opacity * 0.8, 3)
				Push("Line", Point - Down, Point + Down * (Length + 1), Black, Opacity * 0.8, 3)
			end

			for Index = 1, 4 do
				local Point = Vector2.new(if Index % 2 == 0 then Right else Left, if Index > 2 then Bottom else Top)
				local Across, Down = CornerAcross[Index], CornerDown[Index]
				Push("Line", Point, Point + Across * Length, Color, Opacity, 1)
				Push("Line", Point, Point + Down * Length, Color, Opacity, 1)
			end
		else
			local Position, Size = Vector2.new(Left, Top), Vector2.new(Width, Height)
			Push("Rectangle", Position, Size, Black, Opacity * 0.8, 0, 3)
			Push("Rectangle", Position, Size, Color, Opacity, 0, 1)
		end
	end

	--// One vehicle
	local function Draw(Model, Frame, Size, Distance, Settings)
		local Left, Top, Right, Bottom = FitBox(Frame, Size)

		if not Left then
			-- the box reaches behind the camera: the name is still shown where the middle of the vehicle is
			local Middle = Project(Frame.Position)
			if Middle and Settings.Names then
				DrawText(NameOf(Model), Middle, Settings.NameColor, Settings.NameOpacity, Settings)
			end
			return
		end

		if Right < 0 or Left > HalfW * 2 or Bottom < 0 or Top > HalfH * 2 then
			return
		end

		Left, Top = math.floor(Left) - 1, math.floor(Top) - 1
		Right, Bottom = math.ceil(Right) + 1, math.ceil(Bottom) + 1
		local Middle = (Left + Right) / 2

		if Settings.Boxes then
			DrawBox(Left, Top, Right, Bottom, Settings.BoxColor, Settings.BoxOpacity, Settings.BoxStyle)
		end

		if Settings.Tracers then
			Push("Line", Vector2.new(HalfW, HalfH * 2), Vector2.new(Middle, Bottom), Settings.TracerColor, Settings.TracerOpacity, 1)
		end

		if Settings.Names then
			DrawText(NameOf(Model), Vector2.new(Middle, Top - Settings.TextSize - 2), Settings.NameColor, Settings.NameOpacity, Settings)
		end

		if Settings.Distance then
			DrawText(string.format("%d studs", math.round(Distance)), Vector2.new(Middle, Bottom + 2), White, 1, Settings)
		end
	end

	-- Model:GetBoundingBox walks every part of the model, and a vehicle has hundreds, so it was the most expensive thing
	-- in the frame. The box is measured once a second and in between it is carried along by the primary part (the
	-- shape of a vehicle does not change, its position does). One without a primary part is measured more often.
	local Boxes = setmetatable({}, { __mode = "k" })

	local function BoxOf(Model, Now)
		local Cached = Boxes[Model]
		local Primary = Model.PrimaryPart

		if Cached and Now < Cached.Until then
			if Cached.Offset and Primary and Primary.Parent then
				return Primary.CFrame * Cached.Offset, Cached.Size
			elseif not Cached.Offset then
				return Cached.Frame, Cached.Size
			end
		end

		local Frame, Size = Model:GetBoundingBox()

		if Cached then
			table.clear(Cached)
		else
			Cached = {}
			Boxes[Model] = Cached
		end

		Cached.Size = Size
		if Primary and Primary.Parent then
			Cached.Offset = Primary.CFrame:ToObjectSpace(Frame)
			Cached.Until = Now + 1
		else
			Cached.Frame = Frame
			Cached.Until = Now + 0.2
		end

		return Frame, Size
	end

	--// Every frame
	local Settings = {}
	local Candidates = {}
	local Hidden = false

	local function ByDistance(A, B)
		return A.Distance < B.Distance
	end

	local function HideAll()
		for Model, Highlight in Highlights do
			Highlight.Enabled = false
		end
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		Count = 0

		if not States["Visuals/Vehicles/Enabled"].Value then
			if not Hidden then
				HideAll()
				Hidden = true
			end
			return
		end
		Hidden = false

		local Camera = workspace.CurrentCamera
		local Folder = workspace:FindFirstChild("Vehicles")
		if not Camera or not Folder then
			return
		end

		local Viewport = Camera.ViewportSize
		Inverse = Camera.CFrame:Inverse()
		HalfW, HalfH = Viewport.X / 2, Viewport.Y / 2
		Scale = HalfH / math.tan(math.rad(Camera.FieldOfView) / 2)

		Settings.Boxes = States["Visuals/Vehicles/Boxes"].Value
		Settings.BoxColor, Settings.BoxOpacity = ToggleColor("Visuals/Vehicles/Boxes")
		Settings.BoxStyle = States["Visuals/Vehicles/BoxStyle"].Value
		Settings.Names = States["Visuals/Vehicles/Names"].Value
		Settings.NameColor, Settings.NameOpacity = ToggleColor("Visuals/Vehicles/Names")
		Settings.Distance = States["Visuals/Vehicles/Distance"].Value
		Settings.Tracers = States["Visuals/Vehicles/Tracers"].Value
		Settings.TracerColor, Settings.TracerOpacity = ToggleColor("Visuals/Vehicles/Tracers")
		local Highlight = States["Visuals/Vehicles/Highlight"].Value
		local HighlightColor, HighlightOpacity = ToggleColor("Visuals/Vehicles/Highlight")
		local MaxDistance = States["Visuals/Vehicles/MaxDistance"].Value

		-- the text matches the player ESP
		Settings.TextSize = FontSizes[States["Visuals/Players/TextSize"].Value] or FontSizes.Medium
		Settings.Outline = States["Visuals/Players/TextOutline"].Value

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Mine then Mine.Position else Camera.CFrame.Position
		local Now = os.clock()

		-- every vehicle in range, the rest is never projected
		table.clear(Candidates)

		for _, Model in Folder:GetChildren() do
			if Model:IsA("Model") then
				local Frame, Size = BoxOf(Model, Now)
				local Distance = (Frame.Position - Origin).Magnitude

				if Distance <= MaxDistance then
					table.insert(Candidates, { Model = Model, Frame = Frame, Size = Size, Distance = Distance })
					continue
				end
			end

			HideHighlight(Model)
		end

		table.sort(Candidates, ByDistance)

		for Index, Candidate in Candidates do
			if Highlight and Index <= MaxHighlights then
				ShowHighlight(Candidate.Model, HighlightColor, HighlightOpacity)
			else
				HideHighlight(Candidate.Model)
			end

			Draw(Candidate.Model, Candidate.Frame, Candidate.Size, Candidate.Distance, Settings)
		end
	end))

	Base.OnCleanup(function()
		for _, Highlight in Highlights do
			pcall(Highlight.Destroy, Highlight)
		end
		table.clear(Highlights)
	end)
end
