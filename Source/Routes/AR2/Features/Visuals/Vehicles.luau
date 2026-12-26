local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Esp = require("@core/Esp")
local Targeting = require("@core/Targeting")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local NearPlane = 0.1 -- studs in front of the camera, anything closer cannot be projected
local MaxHighlights = 25 -- Roblox draws at most 31 highlights at once, the player and zombie chams use none
local Muted = Color3.fromRGB(210, 210, 210)

-- Every vehicle is a model in workspace.Vehicles (the server keeps them all there, up to Configs/VehicleLimits.MaxVehicles).
-- The box is the model's own bounding box, which turns with the vehicle, so it fits from every angle.
return function(self)
	local ChamsParent = CoreGui
	if typeof(gethui) == "function" then
		pcall(function()
			ChamsParent = gethui()
		end)
	end

	-- the same drawing kit as the player ESP, see Core/Esp
	local Kit = Esp(States, Base.OnCleanup, 0)

	if not Kit.Ready then
		warn("[Citadelle] vehicle ESP: this executor cannot draw, only the highlight will work")
	end

	--// Names, from the vehicle's own Config module, the same way the game's mouse-over text gets them
	local Names = {}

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
	local Highlights = {}
	local Shown = {} -- highlight -> what was last written to it, so that only changes are written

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

		local Last = Shown[Highlight]
		if not Last then
			Last = {}
			Shown[Highlight] = Last
			Highlight.Adornee = Model
		end

		if Last.Color ~= Color then
			Last.Color = Color
			Highlight.FillColor = Color
			Highlight.OutlineColor = Color
		end

		if Last.Opacity ~= Opacity then
			Last.Opacity = Opacity
			Highlight.FillTransparency = 1 - Opacity * 0.35
		end

		if not Last.Enabled then
			Last.Enabled = true
			Highlight.Enabled = true
		end
	end

	local function HideHighlight(Model)
		local Highlight = Highlights[Model]
		local Last = Highlight and Shown[Highlight]
		if Last and Last.Enabled then
			Last.Enabled = false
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

	--// One vehicle
	local function Draw(Model, Frame, Size, Distance, Settings)
		Kit.Body(Model)

		local Left, Top, Right, Bottom = FitBox(Frame, Size)
		local Fade = Kit.Fade(Distance, Settings.MaxDistance)

		if not Left then
			-- the box reaches behind the camera: the name is still shown where the middle of the vehicle is
			local Middle = Project(Frame.Position)
			if Middle and Settings.Names then
				Kit.Text(NameOf(Model), Middle, Settings.NameColor, Settings.NameOpacity * Fade)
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
			Kit.Box(Left, Top, Right, Bottom, Settings.BoxColor, Settings.BoxOpacity * Fade, Settings.BoxStyle, Settings.BoxFill)
		end

		if Settings.Tracers then
			Kit.Snapline(Vector2.new(HalfW, HalfH * 2), Vector2.new(Middle, Bottom), Settings.TracerColor, Settings.TracerOpacity * Fade)
		end

		if Settings.Names then
			Kit.Text(NameOf(Model), Vector2.new(Middle, Top - Kit.TextSize - 2), Settings.NameColor, Settings.NameOpacity * Fade)
		end

		if Settings.Distance then
			Kit.Text(string.format("%d studs", math.round(Distance)), Vector2.new(Middle, Bottom + 2), Muted, Fade)
		end
	end

	-- Model:GetBoundingBox walks every part of the model, and a vehicle has hundreds, so it was the most expensive thing
	-- in the frame. The box is measured once a second and in between it is carried along by the primary part (the
	-- shape of a vehicle does not change, its position does). One without a primary part is measured more often.
	local Boxes = {}

	-- a vehicle that is gone takes its highlight and what was kept about it
	local SweptAt = 0

	local function Sweep(Now)
		if Now - SweptAt < 1 then
			return
		end
		SweptAt = Now

		local Folder = workspace:FindFirstChild("Vehicles")

		for _, Kept in { Names, Highlights, Boxes } do
			for Model, Value in Kept do
				if Model.Parent ~= Folder then
					if Kept == Highlights then
						Shown[Value] = nil
						pcall(Value.Destroy, Value)
					end
					Kept[Model] = nil
				end
			end
		end
	end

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
			Cached.Until = Now + 1 + math.random()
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
		for Model in Highlights do
			HideHighlight(Model)
		end
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		Kit.Begin()
		Sweep(os.clock())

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
		Settings.MaxDistance = MaxDistance
		Settings.BoxFill = States["Visuals/Vehicles/BoxFill"].Value

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Mine then Mine.Position else Camera.CFrame.Position
		local Now = os.clock()

		-- every vehicle in range, the rest is never projected
		table.clear(Candidates)

		for _, Model in Folder:GetChildren() do
			local Primary = Model:IsA("Model") and Model.PrimaryPart
			local Far = Primary and (Primary.Position - Origin).Magnitude > MaxDistance + 100

			if Model:IsA("Model") and Model ~= Targeting.Vehicle and not Far then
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

		end

		-- farthest first, so that nearer ones are drawn over them
		for Index = #Candidates, 1, -1 do
			local Candidate = Candidates[Index]
			Draw(Candidate.Model, Candidate.Frame, Candidate.Size, Candidate.Distance, Settings)
		end
	end))

	Base.OnCleanup(function()
		for _, Highlight in Highlights do
			pcall(Highlight.Destroy, Highlight)
		end
		table.clear(Highlights)
		table.clear(Shown)
	end)
end
