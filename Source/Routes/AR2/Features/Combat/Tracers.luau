local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local NearPlane = 0.1
local MaxTracers = 40
local MaxObjects = 600 -- lines and circles on screen at once, the oldest tracers go first when it is passed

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

-- The picture styles are 3D beams too. Their pictures are 64x256 and run bottom (gun) to top (target). The white ones
-- take the tracer color, the ones marked Colored have their own.
local PictureStuds = 0.7 -- how wide a picture beam is for each pixel of Thickness
local Pictures = {
	{ Style = "Plasma", Icon = "TracerPlasma", Scroll = 1.5, Flicker = 0.25 },
	{ Style = "DNA", Icon = "TracerDNA", Scroll = 1 },
	{ Style = "Chain", Icon = "TracerChain", Scroll = 0.6 },
	{ Style = "Arrow Stream", Icon = "TracerArrows", Scroll = 1.5 },
	{ Style = "Hearts", Icon = "TracerHearts", Scroll = 0.8 },
	{ Style = "Stars", Icon = "TracerStars", Scroll = 0.8, Flicker = 0.15 },
	{ Style = "Skulls", Icon = "TracerSkulls", Scroll = 0.8 },
	{ Style = "Frost", Icon = "TracerFrost", Scroll = 0.5 },
	{ Style = "Matrix", Icon = "TracerMatrix", Scroll = 1.5 },
	{ Style = "Equalizer", Icon = "TracerEqualizer", Scroll = 1, Flicker = 0.45 },
	{ Style = "Flame", Icon = "TracerFlame", Scroll = 2, Flicker = 0.3, Colored = true },
	{ Style = "Galaxy", Icon = "TracerGalaxy", Scroll = 0.4, Colored = true },
}

-- the styles drawn as 3D beams between two points in the world
local BeamStyles = { Beam = true, Rainbow = true, Pulse = true }

local White = Color3.new(1, 1, 1)

-- styles that were taken out for looking like another one: a config that still names one gets the one it looked like
local Replaced = {
	Laser = "Beam", Neon = "Beam", Glitch = "Lightning", Zigzag = "Lightning", Wave = "Helix", ["Double Helix"] = "Helix",
	Dotted = "Dashed", Chevrons = "Arrow Stream", Ladder = "DNA", Twin = "Solid",
}

--@ the points of a lightning bolt drawn with lines: a jagged path that settles back onto the line at both ends
local function JaggedPoints(From, To, Segments, Spread)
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

	Segments = Segments or 8
	Spread = Spread or math.clamp(Length * 0.02, 0.2, 2)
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
local function Project(Camera, Position, Forward, From, To)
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

	-- what each line and circle was last given: most of a tracer is the same from one frame to the next, and every
	-- write to a drawing object costs
	local Shown = {}
	local function Put(Object, Key, Value)
		local Last = Shown[Object]
		if not Last then
			Last = {}
			Shown[Object] = Last
		end
		if Last[Key] ~= Value then
			Last[Key] = Value
			Object[Key] = Value
		end
	end

	-- where the camera is and which way it looks, read once a frame
	local Eye, Ahead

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
			Shown[Object] = nil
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

	-- draws a world space segment with one line, hiding it when it is behind the camera
	local function Place(Camera, Object, From, To, Color, Opacity)
		local A, B = Project(Camera, Eye, Ahead, From, To)

		if A then
			Put(Object, "From", A)
			Put(Object, "To", B)
			Put(Object, "Color", Color)
			Put(Object, "Transparency", Opacity)
			Put(Object, "Visible", true)
		else
			Put(Object, "Visible", false)
		end
	end

	-- one more line for a tracer, kept in order in Lines so a style can walk them
	local function AddLine(Tracer, Thickness)
		local Line = NewLine(Thickness)
		table.insert(Tracer.Objects, Line)
		table.insert(Tracer.Lines, Line)
		return Line
	end

	-- a path of points drawn with the lines of a tracer, starting after the first Skip lines
	local function Path(Camera, Tracer, Skip, Points, Color, Opacity)
		for Index = 1, #Points - 1 do
			local Line = Tracer.Lines[Skip + Index]

			if Line then
				Place(Camera, Line, Points[Index], Points[Index + 1], Color, Opacity)
			end
		end
	end

	-- the way across the tracer that is toward the side of the screen, so shapes always face you
	local function Across(Camera, Tracer)
		local Right = Camera.CFrame.RightVector
		local Flat = Right - Tracer.Direction * Right:Dot(Tracer.Direction)

		if Flat.Magnitude < 0.05 then
			return Tracer.Right
		end

		return Flat.Unit
	end

	local function Hide(Lines, First, Last)
		for Index = First, Last do
			if Lines[Index] then
				Put(Lines[Index], "Visible", false)
			end
		end
	end

	--// Styles
	-- Each one has Build, which makes what it draws with, and Update, which places it every frame. The older styles
	-- (Beam, Lightning, Dashed, Comet, Solid) are written out in Spawn and in the render step below.
	local Styles = {}

	-- the colors run along it and slide toward the target, it ignores the tracer color
	Styles.Rainbow = {
		Build = function(Tracer, Thickness)
			Tracer.Glow = NewBeam(Tracer, Thickness * 0.3, Thickness * 0.3)
			Tracer.Core = NewBeam(Tracer, Thickness * 0.1, Thickness * 0.1)
		end,
		Update = function(Tracer, _, Age, _, Opacity)
			local Keys = {}

			for Index = 0, 8 do
				local Alpha = Index / 8
				table.insert(Keys, ColorSequenceKeypoint.new(Alpha, Color3.fromHSV((Alpha * 0.7 - Age * 0.6) % 1, 0.85, 1)))
			end

			Tracer.Glow.Color = ColorSequence.new(Keys)
			Tracer.Glow.Transparency = NumberSequence.new(1 - Opacity * 0.9)
			Tracer.Core.Color = ColorSequence.new(White)
			Tracer.Core.Transparency = NumberSequence.new(1 - Opacity * 0.7)
		end,
	}

	-- a faint beam with a bright pulse that runs along it again and again
	Styles.Pulse = {
		Build = function(Tracer, Thickness)
			Tracer.Glow = NewBeam(Tracer, Thickness * 0.3, Thickness * 0.3)
			Tracer.Speed = States["Combat/Tracers/DashSpeed"].Value
		end,
		Update = function(Tracer, _, Age, Color, Opacity)
			local Where = 0.06 + ((Age * Tracer.Speed / Tracer.Length) % 1) * 0.88

			Tracer.Glow.Color = ColorSequence.new(Color)
			Tracer.Glow.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1 - Opacity * 0.2),
				NumberSequenceKeypoint.new(Where - 0.05, 1 - Opacity * 0.2),
				NumberSequenceKeypoint.new(Where, 1 - Opacity),
				NumberSequenceKeypoint.new(Where + 0.05, 1 - Opacity * 0.2),
				NumberSequenceKeypoint.new(1, 1 - Opacity * 0.2),
			})
		end,
	}

	-- a strand that spins around the line
	local function Spiral(Strands)
		return {
			Build = function(Tracer, Thickness, Length)
				Tracer.Count = math.clamp(math.floor(Length), 12, if Strands == 1 then 60 else 36)
				-- about six points to every turn, so a long shot does not turn into a zigzag
				Tracer.Pitch = math.max(8, Length / (Tracer.Count / 6))
				Tracer.Radius = 0.35 + Thickness * 0.12
				Tracer.Speed = States["Combat/Tracers/DashSpeed"].Value

				for _ = 1, Tracer.Count * Strands do
					AddLine(Tracer, Thickness)
				end
			end,
			Update = function(Tracer, Camera, Age, Color, Opacity)
				local Count = Tracer.Count

				for Strand = 1, Strands do
					local Points = {}

					for Index = 0, Count do
						local Alpha = Index / Count
						local Angle = Alpha * Tracer.Length / Tracer.Pitch * math.pi * 2 + Age * Tracer.Speed * 0.02 + (Strand - 1) * math.pi
						local Spread = math.sqrt(math.sin(Alpha * math.pi)) * Tracer.Radius

						Points[Index + 1] = Tracer.From
							+ Tracer.Direction * (Tracer.Length * Alpha)
							+ (Tracer.Right * math.cos(Angle) + Tracer.Up * math.sin(Angle)) * Spread
					end

					Path(Camera, Tracer, (Strand - 1) * Count, Points, Color, Opacity)
				end
			end,
		}
	end
	Styles.Helix = Spiral(1)
	
	-- thrown in a curve that rises and comes back down onto the spot
	Styles.Arc = {
		Build = function(Tracer, Thickness, Length)
			local Count = math.clamp(math.floor(Length / 3), 10, 40)
			local Height = math.clamp(Length * 0.1, 1.5, 15)
			Tracer.Points = {}

			for Index = 0, Count do
				local Alpha = Index / Count
				Tracer.Points[Index + 1] = Tracer.From + Tracer.Direction * (Length * Alpha) + Vector3.yAxis * math.sin(Alpha * math.pi) * Height
			end

			for _ = 1, Count do
				AddLine(Tracer, Thickness)
			end
		end,
		Update = function(Tracer, Camera, _, Color, Opacity)
			Path(Camera, Tracer, 0, Tracer.Points, Color, Opacity)
		end,
	}

	-- circles around the line that fly away from the gun
	Styles.Rings = {
		Build = function(Tracer, Thickness, Length)
			Tracer.Sides = 8
			Tracer.Spacing = math.max(6, Length / 9)
			Tracer.Rings = math.min(math.ceil(Length / Tracer.Spacing) + 1, 10)
			Tracer.Radius = 0.9 + Thickness * 0.15
			Tracer.Speed = States["Combat/Tracers/DashSpeed"].Value

			for _ = 1, Tracer.Rings * Tracer.Sides do
				AddLine(Tracer, math.max(Thickness * 0.6, 1))
			end
		end,
		Update = function(Tracer, Camera, Age, Color, Opacity)
			local Sides = Tracer.Sides
			local Phase = (Age * Tracer.Speed) % Tracer.Spacing

			for Ring = 1, Tracer.Rings do
				local Distance = (Ring - 2) * Tracer.Spacing + Phase
				local First = (Ring - 1) * Sides

				if Distance >= 0 and Distance <= Tracer.Length then
					local Center = Tracer.From + Tracer.Direction * Distance
					local Points = {}

					for Side = 0, Sides do
						local Angle = Side / Sides * math.pi * 2
						Points[Side + 1] = Center + (Tracer.Right * math.cos(Angle) + Tracer.Up * math.sin(Angle)) * Tracer.Radius
					end

					Path(Camera, Tracer, First, Points, Color, Opacity)
				else
					Hide(Tracer.Lines, First + 1, First + Sides)
				end
			end
		end,
	}

	-- a picture repeated along a beam, scrolling from the gun to the target
	for _, Picture in Pictures do
		BeamStyles[Picture.Style] = true

		Styles[Picture.Style] = {
			Build = function(Tracer, Thickness)
				local Width = Thickness * PictureStuds
				local Beam = NewBeam(Tracer, Width, Width)
				-- no picture where the executor cannot load one, the beam is then plain
				Beam.Texture = Base.Icons[Picture.Icon] or ""
				Beam.TextureMode = Enum.TextureMode.Wrap
				Beam.TextureLength = Width * TextureAspect
				-- in pictures a second, 2 at the default Motion Speed before the style's own factor
				Beam.TextureSpeed = States["Combat/Tracers/DashSpeed"].Value / 250 * Picture.Scroll
				Tracer.Picture, Tracer.Width = Beam, Width
			end,
			Update = function(Tracer, _, Age, Color, Opacity)
				if Picture.Flicker then
					local Width = Tracer.Width * (1 + math.noise(Age * 14, Tracer.Born) * Picture.Flicker)
					Tracer.Picture.Width0, Tracer.Picture.Width1 = Width, Width
				end

				-- the colored pictures stay as they are unless the shot has its own color (Hit Color)
				local Shown = if Picture.Colored then Tracer.Color or White else Color
				if Tracer.ShownColor ~= Shown then
					Tracer.ShownColor = Shown
					Tracer.Picture.Color = ColorSequence.new(Shown)
				end

				if Tracer.ShownOpacity ~= Opacity then
					Tracer.ShownOpacity = Opacity
					Tracer.Picture.Transparency = NumberSequence.new(1 - Opacity)
				end
			end,
		}
	end

	local function Spawn(From, To, Hit)
		local Style = States["Combat/Tracers/Style"].Value
		Style = Replaced[Style] or Style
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
			Lines = {},
			Instances = {},
			Segments = {},
		}

		-- two directions across the line, for the styles that wind around it
		local Right = Tracer.Direction:Cross(Vector3.yAxis)
		if Right.Magnitude < 0.01 then
			Right = Vector3.xAxis
		end
		Tracer.Right = Right.Unit
		Tracer.Up = Tracer.Right:Cross(Tracer.Direction)

		local HitColor = States["Combat/Tracers/HitColor"]
		if Hit and HitColor.Value then
			Tracer.Color, Tracer.Alpha = HitColor.Color.Value, HitColor.Color.Alpha
		end

		local Custom = Styles[Style]

		if BeamStyles[Style] or (Style == "Lightning" and HasTextures) then
			Tracer.Start, Tracer.End = Instance.new("Attachment"), Instance.new("Attachment")
			Tracer.Start.Parent, Tracer.End.Parent = workspace.Terrain, workspace.Terrain
			Tracer.Start.WorldPosition, Tracer.End.WorldPosition = From, To
			table.insert(Tracer.Instances, Tracer.Start)
			table.insert(Tracer.Instances, Tracer.End)
		end

		if Custom then
			Custom.Build(Tracer, Thickness, Length)
		elseif Style == "Beam" then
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
		local Cost = 0
		for _, Other in Active do
			Cost += #Other.Objects
		end

		while #Active > MaxTracers or (#Active > 1 and Cost > MaxObjects) do
			local Oldest = table.remove(Active, 1)
			Cost -= #Oldest.Objects
			Remove(Oldest)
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

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Camera = workspace.CurrentCamera
		local Toggle = States["Combat/Tracers/Enabled"]
		local Now = os.clock()

		if Active[1] then
			Eye, Ahead = Camera.CFrame.Position, Camera.CFrame.LookVector
		end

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

			local Custom = Styles[Style]

			if Custom then
				Custom.Update(Tracer, Camera, Age, Color, Opacity)
			elseif Style == "Beam" then
				-- it looks the same every frame until it fades
				if Tracer.ShownColor ~= Color then
					Tracer.ShownColor = Color
					Tracer.Glow.Color = ColorSequence.new(Color)
					Tracer.Core.Color = ColorSequence.new(Color:Lerp(White, 0.75))
				end

				if Tracer.ShownOpacity ~= Opacity then
					Tracer.ShownOpacity = Opacity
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
				end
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
							Put(Object, "Visible", false)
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
						Put(Object, "Visible", false)
					end
				end
			else
				Place(Camera, Tracer.Objects[1], Tracer.From, Tracer.To, Color, Opacity)
			end

			if Tracer.Marker then
				local Point = Camera:WorldToViewportPoint(Tracer.To)

				Put(Tracer.Marker, "Visible", Point.Z > 0)
				Put(Tracer.Marker, "Position", Vector2.new(Point.X, Point.Y))
				Put(Tracer.Marker, "Color", Color)
				Put(Tracer.Marker, "Transparency", Opacity)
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
