local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local NearPlane = 0.1
local MaxTracers = 40

local DashLength, DashGap = 3, 2 -- studs
local DashLimit = 80
local TrailParts = 8
local TrailLength = 45 -- studs of tail behind a comet

-- Lightning is drawn as a 3D beam with a lightning picture on it, the pictures are in Source/Icons and are written
-- to the executor's folder and loaded as assets when the script starts (see Core/Base). It falls back to the drawn
-- jagged line if they could not be loaded.
local Variants = 3
local StudsPerPixel = 0.5 -- how wide the lightning beam is for each pixel of Thickness
local TextureAspect = 4 -- the pictures are four times as long as they are tall

local White = Color3.new(1, 1, 1)

--@ the points of a lightning bolt drawn with lines: a jagged path that settles back onto the line at both ends
local function JaggedPoints(From, To)
	local Direction = To - From
	local Length = Direction.Magnitude

	if Length < 2 then
		return { From, To }
	end

	local Forward = Direction.Unit
	local Right = Forward:Cross(Vector3.yAxis)
	if Right.Magnitude < 0.01 then
		Right = Vector3.xAxis
	end
	Right = Right.Unit
	local Up = Right:Cross(Forward)

	local Segments = 8
	local Spread = math.clamp(Length * 0.02, 0.2, 2)
	local Points = { From }

	for Index = 1, Segments - 1 do
		local Alpha = Index / Segments
		local Taper = math.sin(Alpha * math.pi)
		local Offset = (Right * (math.random() * 2 - 1) + Up * (math.random() * 2 - 1)) * Spread * Taper
		table.insert(Points, From + Direction * Alpha + Offset)
	end

	table.insert(Points, To)
	return Points
end

--@ a world space segment on screen, cut off at the camera so lines behind you do not flip across the screen
local function Project(Camera, From, To)
	local Position, Forward = Camera.CFrame.Position, Camera.CFrame.LookVector
	local DepthFrom = (From - Position):Dot(Forward)
	local DepthTo = (To - Position):Dot(Forward)

	if DepthFrom <= NearPlane and DepthTo <= NearPlane then
		return nil, nil
	end

	if DepthFrom <= NearPlane then
		From = From:Lerp(To, (NearPlane - DepthFrom) / (DepthTo - DepthFrom))
	elseif DepthTo <= NearPlane then
		To = To:Lerp(From, (NearPlane - DepthTo) / (DepthFrom - DepthTo))
	end

	local A = Camera:WorldToViewportPoint(From)
	local B = Camera:WorldToViewportPoint(To)
	return Vector2.new(A.X, A.Y), Vector2.new(B.X, B.Y)
end

return function(self)
	local Bullets = Game.Libraries.Bullets
	local Raycasting = Game.Libraries.Raycasting

	local Active = {}

	local Textures = {}
	for Index = 1, Variants do
		Textures[Index] = Base.Icons["lightning_" .. Index]
	end
	local HasTextures = #Textures == Variants

	local function NewLine(Thickness)
		local Object = Drawing.new("Line")
		Object.Visible = false
		Object.Thickness = Thickness
		return Object
	end

	-- the two ends of a 3D beam are attachments in the world
	local function NewBeam(Tracer, Width0, Width1)
		local Beam = Instance.new("Beam")
		Beam.Attachment0, Beam.Attachment1 = Tracer.Start, Tracer.End
		Beam.Width0, Beam.Width1 = Width0, Width1
		Beam.Segments = 1
		Beam.FaceCamera = true
		Beam.LightEmission = 1
		Beam.LightInfluence = 0
		Beam.Transparency = NumberSequence.new(1)
		Beam.Parent = workspace.Terrain

		table.insert(Tracer.Instances, Beam)
		return Beam
	end

	local function Remove(Tracer)
		for _, Object in Tracer.Objects do
			pcall(function()
				Object:Remove()
			end)
		end

		for _, Instance in Tracer.Instances do
			pcall(function()
				Instance:Destroy()
			end)
		end

		table.clear(Tracer.Objects)
		table.clear(Tracer.Instances)
	end

	local function Spawn(From, To, Hit)
		local Toggle = States["Combat/Tracers/Enabled"]
		local Style = States["Combat/Tracers/Style"].Value
		local Thickness = States["Combat/Tracers/Thickness"].Value
		local Direction = To - From
		local Length = Direction.Magnitude

		if Length < 0.5 then
			return
		end

		local Tracer = {
			Style = Style,
			Born = os.clock(),
			Lifetime = States["Combat/Tracers/Lifetime"].Value,
			Fade = States["Combat/Tracers/Fade"].Value,
			Thickness = Thickness,
			From = From,
			To = To,
			Direction = Direction.Unit,
			Length = Length,
			Objects = {},
			Instances = {},
			Segments = {},
		}

		local HitColor = States["Combat/Tracers/HitColor"]
		if Hit and HitColor.Value then
			Tracer.Color, Tracer.Alpha = HitColor.Color.Value, HitColor.Color.Alpha
		end

		if Style == "Beam" or (Style == "Lightning" and HasTextures) then
			Tracer.Start, Tracer.End = Instance.new("Attachment"), Instance.new("Attachment")
			Tracer.Start.Parent, Tracer.End.Parent = workspace.Terrain, workspace.Terrain
			Tracer.Start.WorldPosition, Tracer.End.WorldPosition = From, To
			table.insert(Tracer.Instances, Tracer.Start)
			table.insert(Tracer.Instances, Tracer.End)
		end

		if Style == "Beam" then
			-- a colored glow with a bright core, thinner at the gun so it reads as a streak flying away from it
			local Width = Thickness * 0.3
			local Taper = States["Combat/Tracers/Taper"].Value
			Tracer.Glow = NewBeam(Tracer, if Taper then Width * 0.2 else Width * 2.4, Width * 2.4)
			Tracer.Core = NewBeam(Tracer, if Taper then Width * 0.08 else Width * 0.8, Width * 0.8)
		elseif Style == "Lightning" and HasTextures then
			local Width = Thickness * StudsPerPixel
			local Beam = NewBeam(Tracer, Width, Width)
			Beam.Texture = Textures[1]
			Beam.TextureMode = Enum.TextureMode.Wrap
			Beam.TextureLength = Width * TextureAspect
			Tracer.Lightning, Tracer.Width = Beam, Width
		elseif Style == "Lightning" then
			Tracer.Points = JaggedPoints(From, To)
			for _ = 1, #Tracer.Points - 1 do
				table.insert(Tracer.Objects, NewLine(Thickness))
			end
		elseif Style == "Dashed" then
			for _ = 1, math.min(math.ceil(Length / (DashLength + DashGap)) + 1, DashLimit) do
				table.insert(Tracer.Objects, NewLine(Thickness))
			end
			Tracer.Speed = States["Combat/Tracers/DashSpeed"].Value
		elseif Style == "Comet" then
			Tracer.Speed = States["Combat/Tracers/Speed"].Value
			-- it lives for as long as the flight plus a moment for the tail to catch up
			Tracer.Fade = 0.3
			Tracer.Lifetime = Length / Tracer.Speed + 0.3

			for Part = 1, TrailParts do
				table.insert(Tracer.Objects, NewLine(Thickness * (1.6 - Part / TrailParts)))
			end
		else
			-- Solid: one plain line, nothing else
			table.insert(Tracer.Objects, NewLine(Thickness))
		end

		if States["Combat/Tracers/Impact"].Value then
			Tracer.Marker = Drawing.new("Circle")
			Tracer.Marker.Visible = false
			Tracer.Marker.NumSides = 20
			Tracer.Marker.Thickness = 1.5
			Tracer.Marker.Filled = false
			Tracer.Marker.Radius = States["Combat/Tracers/ImpactSize"].Value
			table.insert(Tracer.Objects, Tracer.Marker)
		end

		table.insert(Active, Tracer)

		-- keep the number of tracers on screen bounded when firing quickly
		while #Active > MaxTracers do
			Remove(table.remove(Active, 1))
		end
	end

	--@ every bullet that lands fires LocalHit with the part it hit, the gun, where it was fired from and where it landed
	Tracker.Connection(Bullets.LocalHit:Connect(function(Part, Gun, Origin, Landing)
		if not States["Combat/Tracers/Enabled"].Value then
			return
		end

		local Hit = (Raycasting:IsHitCharacter(Part) or Raycasting:IsHitZombie(Part)) and true or false

		if States["Combat/Tracers/HitOnly"].Value and not Hit then
			return
		end

		local From = Origin
		if States["Combat/Tracers/Origin"].Value == "Camera" then
			-- a little below the view so the line is visible in first person
			From = workspace.CurrentCamera.CFrame:PointToWorldSpace(Vector3.new(0, -1, 0))
		end

		Spawn(From, Landing, Hit)
	end))

	-- draws a world space segment with one line, hiding it when it is behind the camera
	local function Place(Camera, Object, From, To, Color, Opacity)
		local A, B = Project(Camera, From, To)

		if A then
			Object.From, Object.To = A, B
			Object.Color, Object.Transparency, Object.Visible = Color, Opacity, true
		else
			Object.Visible = false
		end
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Camera = workspace.CurrentCamera
		local Toggle = States["Combat/Tracers/Enabled"]
		local Now = os.clock()

		for Index = #Active, 1, -1 do
			local Tracer = Active[Index]
			local Age = Now - Tracer.Born

			if Age >= Tracer.Lifetime then
				Remove(Tracer)
				table.remove(Active, Index)
				continue
			end

			-- full strength until the last Fade seconds, then down to nothing
			local Fade = if Tracer.Fade > 0 then math.clamp((Tracer.Lifetime - Age) / Tracer.Fade, 0, 1) else 1
			-- the color alpha is how see-through the color is, 0 is solid, same as the FOV circle
			local Color = Tracer.Color or Toggle.Color.Value
			local Opacity = (1 - (Tracer.Alpha or Toggle.Color.Alpha)) * Fade

			local Style = Tracer.Style

			if Style == "Beam" then
				Tracer.Glow.Color = ColorSequence.new(Color)
				Tracer.Core.Color = ColorSequence.new(Color:Lerp(White, 0.75))
				Tracer.Glow.Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.3, 1 - Opacity * 0.55),
					NumberSequenceKeypoint.new(1, 1 - Opacity * 0.8),
				})
				Tracer.Core.Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.3, 1 - Opacity * 0.8),
					NumberSequenceKeypoint.new(1, 1 - Opacity),
				})
			elseif Style == "Lightning" and Tracer.Lightning then
				-- a new picture and a slightly different width every few frames so it crackles
				local Frame = math.floor(Age * 18)
				local Width = Tracer.Width * (1 + math.noise(Frame * 1.7, Tracer.Born) * 0.35)

				Tracer.Lightning.Texture = Textures[Frame % Variants + 1]
				Tracer.Lightning.Width0, Tracer.Lightning.Width1 = Width, Width
				Tracer.Lightning.TextureLength = Width * TextureAspect
				Tracer.Lightning.Color = ColorSequence.new(Color)
				Tracer.Lightning.Transparency = NumberSequence.new(1 - Opacity)
			elseif Style == "Lightning" then
				for Segment, Object in Tracer.Objects do
					if Tracer.Points[Segment + 1] then
						Place(Camera, Object, Tracer.Points[Segment], Tracer.Points[Segment + 1], Color, Opacity)
					end
				end
			elseif Style == "Dashed" then
				local Period = DashLength + DashGap
				local Phase = (Age * Tracer.Speed) % Period

				for Dash, Object in Tracer.Objects do
					if Object ~= Tracer.Marker then
						-- the dashes march forward from the gun
						local Start = (Dash - 2) * Period + Phase
						local Finish = Start + DashLength

						if Finish > 0 and Start < Tracer.Length then
							Place(
								Camera,
								Object,
								Tracer.From + Tracer.Direction * math.max(Start, 0),
								Tracer.From + Tracer.Direction * math.min(Finish, Tracer.Length),
								Color,
								Opacity
							)
						else
							Object.Visible = false
						end
					end
				end
			elseif Style == "Comet" then
				local Head = math.min(Age * Tracer.Speed, Tracer.Length)
				local Step = math.min(Head, TrailLength) / TrailParts

				for Part = 1, TrailParts do
					local Object = Tracer.Objects[Part]
					local Back, Front = Head - Part * Step, Head - (Part - 1) * Step

					if Step > 0 then
						Place(
							Camera,
							Object,
							Tracer.From + Tracer.Direction * Back,
							Tracer.From + Tracer.Direction * Front,
							if Part == 1 then Color:Lerp(White, 0.6) else Color,
							Opacity * (1 - (Part - 1) / TrailParts)
						)
					else
						Object.Visible = false
					end
				end
			else
				Place(Camera, Tracer.Objects[1], Tracer.From, Tracer.To, Color, Opacity)
			end

			if Tracer.Marker then
				local Point = Camera:WorldToViewportPoint(Tracer.To)

				Tracer.Marker.Visible = Point.Z > 0
				Tracer.Marker.Position = Vector2.new(Point.X, Point.Y)
				Tracer.Marker.Color = Color
				Tracer.Marker.Transparency = Opacity
			end
		end
	end))

	Base.OnCleanup(function()
		for _, Tracer in Active do
			Remove(Tracer)
		end
		table.clear(Active)
	end)
end
