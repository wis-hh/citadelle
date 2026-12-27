local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Game = require("@routes/AR2/Game")
local ZombieKinds = require("@routes/AR2/ZombieKinds")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local GatherEvery = 0.1 -- seconds between new looks at who and what is there
local SquadEvery = 1 -- seconds a squad answer is kept
local HoverReach = 8 -- pixels from the pointer within which a map dot gives its name
local SquadColor = Color3.fromRGB(96, 200, 120)
local Black = Color3.new(0, 0, 0)
local White = Color3.new(1, 1, 1)

-- What is around you, in two places: dots on the game's own map for vehicles and zombies (players are on it with the
-- game's own markers, Visuals > Players > Players On Map), and a radar of your own. Both are drawn in the menu's
-- ScreenGui, never in the game's interface.
return function()
	local Panel, Layer = Base.RadarPanel, Base.MapLayer
	if not Panel or not Layer then
		return
	end

	local function New(Class, Properties, Parent)
		local Object = Instance.new(Class)
		for Key, Value in Properties do
			Object[Key] = Value
		end
		Object.Parent = Parent
		return Object
	end

	--// dots, kept and reused: only what differs from last time is written
	local function Pool(Parent)
		local Dots, Used = {}, 0
		local Kept = {}

		function Kept.Begin()
			Used = 0
		end

		function Kept.Put(X, Y, Size, Color, Transparency, Round)
			Used += 1
			local Dot = Dots[Used]

			if not Dot then
				local Frame = New("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0, ZIndex = 3 }, Parent)
				Dot = {
					Frame = Frame,
					Corner = New("UICorner", { CornerRadius = UDim.new(0, 0) }, Frame),
					Stroke = New("UIStroke", { Color = Black, Thickness = 1 }, Frame),
				}
				Dots[Used] = Dot
			end

			X, Y = math.round(X), math.round(Y)

			if Dot.X ~= X or Dot.Y ~= Y then
				Dot.X, Dot.Y = X, Y
				Dot.Frame.Position = UDim2.fromOffset(X, Y)
			end
			if Dot.Size ~= Size then
				Dot.Size = Size
				Dot.Frame.Size = UDim2.fromOffset(Size, Size)
			end
			if Dot.Color ~= Color then
				Dot.Color = Color
				Dot.Frame.BackgroundColor3 = Color
			end
			if Dot.Transparency ~= Transparency then
				Dot.Transparency = Transparency
				Dot.Frame.BackgroundTransparency = Transparency
				Dot.Stroke.Transparency = Transparency
			end
			if Dot.Round ~= Round then
				Dot.Round = Round
				Dot.Corner.CornerRadius = UDim.new(if Round then 1 else 0, 0)
			end
			if not Dot.Shown then
				Dot.Shown = true
				Dot.Frame.Visible = true
			end
		end

		-- the ones this time had no use for
		function Kept.End()
			for Index = Used + 1, #Dots do
				local Dot = Dots[Index]
				if Dot.Shown then
					Dot.Shown = false
					Dot.Frame.Visible = false
				end
			end
		end

		return Kept
	end

	--// the radar's face, placed by scale so that it follows the size
	local Face = New("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(14, 14, 16), BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
	}, Panel)
	New("UICorner", { CornerRadius = UDim.new(1, 0) }, Face)
	New("UIStroke", { Color = Black, Thickness = 2 }, Face)

	local Ring = New("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.5, 0.5),
		BackgroundTransparency = 1, BorderSizePixel = 0,
	}, Panel)
	New("UICorner", { CornerRadius = UDim.new(1, 0) }, Ring)
	New("UIStroke", { Color = White, Transparency = 0.85, Thickness = 1 }, Ring)

	for _, Line in {
		{ UDim2.fromScale(0.5, 0.03), UDim2.new(0, 1, 0.94, 0) },
		{ UDim2.fromScale(0.03, 0.5), UDim2.new(0.94, 0, 0, 1) },
	} do
		New("Frame", { Position = Line[1], Size = Line[2], BackgroundColor3 = White, BackgroundTransparency = 0.85, BorderSizePixel = 0 }, Panel)
	end

	-- you, in the middle, with a tick the way you look (which is always up)
	New("Frame", {
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(2, 10),
		BackgroundColor3 = White, BorderSizePixel = 0, ZIndex = 4,
	}, Panel)
	local Me = New("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = White, BorderSizePixel = 0, ZIndex = 4,
	}, Panel)
	New("UICorner", { CornerRadius = UDim.new(1, 0) }, Me)
	New("UIStroke", { Color = Black, Thickness = 1 }, Me)

	local RadarDots = Pool(Panel)

	--// the map's marks: a window over the game's map window, which cuts off what is outside it
	local Window = New("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0, ClipsDescendants = true }, Layer)
	local MapDots = Pool(Window)
	local Tip = New("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(200, 16), BackgroundTransparency = 1,
		BorderSizePixel = 0, TextColor3 = White, TextStrokeColor3 = Black, TextStrokeTransparency = 0,
		Font = Enum.Font.GothamMedium, TextSize = 13, Visible = false, ZIndex = 5,
	}, Window)

	--// who and what is there
	-- Read on a thread of its own, since it calls into the game and a thread that has can lose the access the menu needs.
	local Things = {}
	local Squad = {} -- character -> { answer, when to ask again }
	local Names = {} -- vehicle -> its name
	local Map = nil -- { Gui, Clip, Drag, Origin, East, South }

	local function IsSquad(Character, Now)
		local Known = Squad[Character]

		if not Known or Now >= Known[2] then
			local Ok, Result = pcall(function()
				return Game.Interface.PlayerList:IsSquadCharacter(Character)
			end)
			Known = { Ok and Result == true, Now + SquadEvery }
			Squad[Character] = Known
		end

		return Known[1]
	end

	local function VehicleName(Model)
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

	-- the map places a world point by a straight rule (Interface/Map.lua getMapPos), so three points give all of it
	local function FindMap()
		local Module = Game.Interface.Map
		local Clip = Module.Gui:FindFirstChild("ClipBin")
		local Drag = Clip and Clip:FindFirstChild("DragBin")

		if not Drag then
			return
		end

		local Origin = Module.getMapPos(Vector3.zero)
		Map = {
			Gui = Module.Gui, Clip = Clip, Drag = Drag, Origin = Origin,
			East = (Module.getMapPos(Vector3.new(1000, 0, 0)) - Origin) / 1000,
			South = (Module.getMapPos(Vector3.new(0, 0, 1000)) - Origin) / 1000,
		}
	end

	local function Gather(Wanted)
		local Found = {}
		local Now = os.clock()

		if Wanted.Players then
			for _, Player in Players:GetPlayers() do
				local Character = Player ~= LocalPlayer and Player.Character
				local Root = Character and Character:FindFirstChild("HumanoidRootPart")

				if Root then
					table.insert(Found, { Kind = "Players", Part = Root, Color = IsSquad(Character, Now) and SquadColor or nil })
				end
			end

			for Character in Squad do
				if not Character.Parent then
					Squad[Character] = nil
				end
			end
		end

		if Wanted.Zombies then
			local Folder = workspace:FindFirstChild("Zombies")

			for _, Model in if Folder then Folder:GetChildren() else {} do
				local Root = Model:IsA("Model") and (Model:FindFirstChild("HumanoidRootPart") or Model.PrimaryPart)

				if Root then
					local Kind = ZombieKinds.Of(Model.Name)

					if ZombieKinds.Passes(Kind) then
						table.insert(Found, { Kind = "Zombies", Part = Root, Name = Kind.Label, Unusual = next(Kind.Is) ~= nil })
					end
				end
			end
		end

		if Wanted.Vehicles then
			local Folder = workspace:FindFirstChild("Vehicles")

			for _, Model in if Folder then Folder:GetChildren() else {} do
				if Model:IsA("Model") and Model ~= Targeting.Vehicle then
					local Part = Model.PrimaryPart

					table.insert(Found, {
						Kind = "Vehicles", Part = Part, Model = Model,
						Position = if Part then nil else Model:GetPivot().Position,
						Name = VehicleName(Model),
					})
				end
			end

			for Model in Names do
				if not Model.Parent then
					Names[Model] = nil
				end
			end
		end

		Things = Found
	end

	local function Where(Thing)
		local Part = Thing.Part

		if Part then
			return if Part.Parent then Part.Position else nil
		end

		return if Thing.Model.Parent then Thing.Position else nil
	end

	local function ColorOf(Flag)
		local Toggle = States[Flag]
		return Toggle.Color.Value, 1 - Toggle.Color.Alpha
	end

	--// radar
	local ShownSize = nil

	local function DrawRadar()
		local Size = States["Visuals/Radar/Size"].Value
		if Size ~= ShownSize then
			ShownSize = Size
			Panel.Size = UDim2.fromOffset(Size, Size)
		end

		local Camera = workspace.CurrentCamera
		if not Camera then
			return
		end

		local Root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Root then Root.Position else Camera.CFrame.Position

		-- up on the radar is the way the camera faces; its right vector stays level even when it looks straight down
		local Right = Camera.CFrame.RightVector * Vector3.new(1, 0, 1)
		if Right.Magnitude < 1e-3 then
			return
		end
		Right = Right.Unit
		local Forward = Vector3.new(Right.Z, 0, -Right.X)

		local Half = Size / 2
		local Reach = Half - 5
		local Scale = Reach / States["Visuals/Radar/Range"].Value

		local Looks = {}
		for Kind, Flag in { Players = "Visuals/Radar/Players", Zombies = "Visuals/Radar/Zombies", Vehicles = "Visuals/Radar/Vehicles" } do
			if States[Flag].Value then
				local Color, Transparency = ColorOf(Flag)
				Looks[Kind] = { Color = Color, Transparency = Transparency }
			end
		end

		RadarDots.Begin()

		for _, Thing in Things do
			local Look = Looks[Thing.Kind]
			local Position = Look and Where(Thing)

			if Position then
				local Offset = Position - Origin
				local X, Y = Offset:Dot(Right) * Scale, -Offset:Dot(Forward) * Scale

				if X * X + Y * Y <= Reach * Reach then
					local Width = if Thing.Kind == "Zombies" then (if Thing.Unusual then 7 else 4) else 6
					RadarDots.Put(Half + X, Half + Y, Width, Thing.Color or Look.Color, Look.Transparency, Thing.Kind ~= "Vehicles")
				end
			end
		end

		RadarDots.End()
	end

	--// map
	local function DrawMap(Zombies, Vehicles)
		local Corner, Size = Map.Clip.AbsolutePosition, Map.Clip.AbsoluteSize
		local Inside = Corner - Layer.AbsolutePosition
		Window.Position = UDim2.fromOffset(Inside.X, Inside.Y)
		Window.Size = UDim2.fromOffset(Size.X, Size.Y)

		-- the map itself, which is moved and zoomed inside that window
		local Start, Span = Map.Drag.AbsolutePosition - Corner, Map.Drag.AbsoluteSize
		local Mouse = UserInputService:GetMouseLocation() - GuiService:GetGuiInset() - Corner

		local Looks = {}
		if Zombies then
			local Color, Transparency = ColorOf("Visuals/Zombies/Map")
			Looks.Zombies = { Color = Color, Transparency = Transparency }
		end
		if Vehicles then
			local Color, Transparency = ColorOf("Visuals/Vehicles/Map")
			Looks.Vehicles = { Color = Color, Transparency = Transparency }
		end

		local Near, NearAt, NearDistance = nil, nil, HoverReach

		MapDots.Begin()

		for _, Thing in Things do
			local Look = Looks[Thing.Kind]
			local Position = Look and Where(Thing)

			if Position then
				local At = Map.Origin + Map.East * Position.X + Map.South * Position.Z
				local X, Y = Start.X + At.X * Span.X, Start.Y + At.Y * Span.Y

				if X >= 0 and Y >= 0 and X <= Size.X and Y <= Size.Y then
					local Vehicle = Thing.Kind == "Vehicles"
					local Width = if Vehicle then 8 elseif Thing.Unusual then 8 else 5
					MapDots.Put(X, Y, Width, Look.Color, Look.Transparency, not Vehicle)

					local Distance = (Vector2.new(X, Y) - Mouse).Magnitude
					if Distance <= NearDistance then
						Near, NearAt, NearDistance = Thing, Vector2.new(X, Y), Distance
					end
				end
			end
		end

		MapDots.End()

		if Near then
			Tip.Text = Near.Name
			Tip.Position = UDim2.fromOffset(math.round(NearAt.X), math.round(NearAt.Y) - 6)
		end
		Tip.Visible = Near ~= nil
	end

	local NextGather = 0

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Radar = States["Visuals/Radar/Enabled"].Value
		local ZombieMap = States["Visuals/Zombies/Map"].Value
		local VehicleMap = States["Visuals/Vehicles/Map"].Value
		local OnMap = Map ~= nil and (ZombieMap or VehicleMap) and Map.Gui.Enabled

		Panel.Visible = Radar
		Layer.Visible = OnMap

		if not Radar and not ZombieMap and not VehicleMap then
			return
		end

		local Now = os.clock()
		if Now >= NextGather then
			NextGather = Now + GatherEvery

			if not Map and (ZombieMap or VehicleMap) then
				task.spawn(pcall, FindMap)
			end

			-- nothing is read while there is nothing to draw it on
			if Radar or OnMap then
				task.spawn(Gather, {
					Players = Radar and States["Visuals/Radar/Players"].Value,
					Zombies = (Radar and States["Visuals/Radar/Zombies"].Value) or (OnMap and ZombieMap),
					Vehicles = (Radar and States["Visuals/Radar/Vehicles"].Value) or (OnMap and VehicleMap),
				})
			end
		end

		if Radar then
			DrawRadar()
		end

		if OnMap then
			DrawMap(ZombieMap, VehicleMap)
		end
	end))

	Base.OnCleanup(function()
		Panel.Visible = false
		Layer.Visible = false
	end)
end
