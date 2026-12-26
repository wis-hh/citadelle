--[[
	The ESP drawn with interface objects instead of drawing calls, for the ScreenGui ESP option. It takes the same calls
	as the kit in Core/Esp and follows the CS:GO cheats' own ESP (Neverlose, gamesense): sharp one pixel boxes between two
	black edges, a thin health bar in the color of the health, a small outlined name, and tiny capitals for the weapon,
	distance and flags. Because it keeps the objects of each body from frame to frame, it can add what
	drawing cannot: glows (UIShadow), gradients, a light that runs round each box, a health bar that drains, the damage
	rising off someone you hit, a white flash, a fade in.

	It costs more frame rate than drawing: every body is a few dozen objects. What keeps that down is that a property is
	only written when it changes, the objects are reused, and a body that is not on screen is one hidden frame.

	A feature says whose drawing follows with Body(Key). Anything drawn before it does that, or after Body(), belongs to
	nobody in particular and is matched up by the order it is drawn in.
]]

local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Base = require("@core/Base")

local White, Black = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local Red = Color3.fromRGB(255, 40, 40)
local Yellow = Color3.fromRGB(255, 220, 40)
local Green = Color3.fromRGB(60, 255, 60)

-- the font setting's faces: names in the plain one, the small capitals in the bold one
local FontNames = { Plex = "Arial", UI = "SourceSans", System = "Arial", Mono = "RobotoMono" }
local BoldNames = { Plex = "ArialBold", UI = "SourceSansBold", System = "ArialBold", Mono = "RobotoMono" }

local Intro = 0.2 -- seconds someone new takes to fade in
local ForgetIntro = 1.5 -- gone for less than this, they come back without fading in again
local Destroy = 15 -- seconds unseen after which a body's objects are destroyed
local SweepSpeed = 70 -- degrees a second of the light that runs round a box
local DamageTime = 0.8 -- seconds the damage number rises for

local HasShadow = pcall(function()
	Instance.new("UIShadow"):Destroy()
end)

local function HealthColor(Fraction)
	return if Fraction > 0.5 then Yellow:Lerp(Green, Fraction * 2 - 1) else Red:Lerp(Yellow, Fraction * 2)
end

--// Objects. What was last written is kept beside each one, so that only a change reaches the engine
local function Make(Class, Parent, Properties)
	local Object = Instance.new(Class)

	if Object:IsA("GuiObject") then
		Object.BorderSizePixel = 0
	end
	if Properties then
		for Key, Value in Properties do
			Object[Key] = Value
		end
	end
	Object.Parent = Parent

	return { Object = Object, Last = {} }
end

local function Put(Node, Key, Value)
	if Node.Last[Key] ~= Value then
		Node.Last[Key] = Value
		Node.Object[Key] = Value
	end
end

local function Place(Node, X, Y)
	if Node.X ~= X or Node.Y ~= Y then
		Node.X, Node.Y = X, Y
		Node.Object.Position = UDim2.fromOffset(X, Y)
	end
end

local function Size(Node, Width, Height)
	if Node.Width ~= Width or Node.Height ~= Height then
		Node.Width, Node.Height = Width, Height
		Node.Object.Size = UDim2.fromOffset(Width, Height)
	end
end

-- a see-through amount in steps of a fiftieth, so that a slow fade is not written every frame
local function Clear(Opacity)
	return math.floor((1 - math.clamp(Opacity, 0, 1)) * 50 + 0.5) / 50
end

local function Frame(Parent, ZIndex, Properties)
	local Node = Make("Frame", Parent, Properties)
	Node.Object.ZIndex = ZIndex
	return Node
end

local function Round(Node)
	Make("UICorner", Node.Object, { CornerRadius = UDim.new(0.5, 0) })
end

-- mitred, so that a line round a box keeps sharp corners
local function Stroke(Node, Color, Thickness)
	return Make("UIStroke", Node.Object, { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Miter, Color = Color, Thickness = Thickness })
end

local function Gradient(Node, Rotation, Transparency)
	local Properties = { Rotation = Rotation }
	if Transparency then
		Properties.Transparency = Transparency
	end
	return Make("UIGradient", Node.Object, Properties)
end

-- a gradient built from one color is rebuilt only when that color changes
local function Tint(Node, Color, Build)
	if Node.Tint ~= Color then
		Node.Tint = Color
		Node.Object.Color = Build(Color)
	end
end

local function Solid(...)
	local Keys = {}
	local Colors = { ... }
	for Index, Color in Colors do
		table.insert(Keys, ColorSequenceKeypoint.new((Index - 1) / (#Colors - 1), Color))
	end
	return ColorSequence.new(Keys)
end

local function Sheen(Color)
	return Solid(Color, Color:Lerp(White, 0.4), Color, Color:Lerp(Black, 0.15), Color)
end

-- darker towards the foot of the health bar
local function Shaded(Color)
	return Solid(Color:Lerp(Black, 0.4), Color)
end

local function Shadow(Node, Blur, Spread, Inset, Behind)
	if not HasShadow then
		return nil
	end

	return Make("UIShadow", Node.Object, {
		BlurRadius = UDim.new(0, Blur),
		Spread = UDim2.fromOffset(Spread, Spread),
		Inset = Inset == true,
		ShowBehindParent = Behind == true,
	})
end

local function Glow(Node, Color, Opacity, On)
	if Node then
		Put(Node, "Enabled", On)
		if On then
			Put(Node, "Color", Color)
			Put(Node, "Transparency", Clear(Opacity))
		end
	end
end

local function Fade(Keys)
	local Points = {}
	for _, Key in Keys do
		table.insert(Points, NumberSequenceKeypoint.new(Key[1], Key[2]))
	end
	return NumberSequence.new(Points)
end

local Centered = Vector2.new(0.5, 0.5)

return function(Layer, OnCleanup)
	local Screen = Make("ScreenGui", nil, {
		Name = "CitadelleEsp",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.None,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 10 + Layer, -- under the menu
	}).Object

	local Placed = typeof(gethui) == "function" and pcall(function()
		Screen.Parent = gethui()
	end)
	if not Placed then
		Screen.Parent = game:GetService("CoreGui")
	end

	local Gui = {}
	local Bodies = {}
	local Loose, Current
	local Number, Sequence, Dirty = 0, 0, false
	local Now, Delta = os.clock(), 0
	local Style = { Font = "Plex", TextSize = 15, Outline = true, Glow = true, Animate = true }
	local Widths, Measured = {}, 0

	local function NewBody()
		local Root = Frame(Screen, 1, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
		return { Root = Root, Pools = {}, Used = {}, Seen = 0, Shown = -math.huge, Born = Now, Phase = math.random(), Ease = 1, Flash = 0 }
	end

	-- what follows is this body's
	local function Use(Key)
		local Body
		if Key == nil then
			Loose = Loose or NewBody()
			Body = Loose
		else
			Body = Bodies[Key]
			if not Body then
				Body = NewBody()
				Bodies[Key] = Body
			end
		end
		Current = Body

		if Body.Seen == Number then
			return
		end

		if Now - Body.Shown > ForgetIntro then
			Body.Born = Now
			Body.Health = nil
			Body.FlashAt = nil
		end
		Body.Seen, Body.Shown = Number, Now
		table.clear(Body.Used)

		-- nearer bodies are drawn later, and lie over the farther ones. What is nobody's lies over all of them
		Sequence += 1
		Put(Body.Root, "ZIndex", if Body == Loose then 100000 else Sequence)

		-- how far someone new has faded in
		Body.Ease = if Style.Animate and Body ~= Loose then math.clamp((Now - Body.Born) / Intro, 0, 1) else 1
		Body.Flash = if Style.Animate and Body.FlashAt then math.clamp(1 - (Now - Body.FlashAt) / 0.35, 0, 1) else 0
		Body.Accent = nil
	end

	-- the next object of a kind for the current body, made the first time
	local function Take(Kind, Build)
		local Pool = Current.Pools[Kind]
		if not Pool then
			Pool = {}
			Current.Pools[Kind] = Pool
		end

		local Index = (Current.Used[Kind] or 0) + 1
		Current.Used[Kind] = Index

		local Element = Pool[Index]
		if not Element then
			Element = Build(Current.Root.Object)
			Pool[Index] = Element
		end
		Put(Element.Root, "Visible", true)

		return Element
	end

	--// Frames
	-- a new frame, with the text and effect settings for it
	function Gui.Begin(Given)
		if Given then
			Style.Font, Style.TextSize = Given.Font, Given.TextSize
			Style.Outline, Style.Glow, Style.Animate = Given.Outline, Given.Glow, Given.Animate
		end

		local Time = os.clock()
		Delta = math.min(Time - Now, 0.1)
		Now = Time
		Number += 1
		Sequence, Dirty = 0, true
		Use(nil)
	end

	-- a frame with nothing in it yet
	function Gui.Clear()
		Gui.Begin(nil)
	end

	function Gui.Body(Key)
		Use(Key)
	end

	-- after everything has drawn: what was not used this frame is hidden
	local function Flush()
		if not Dirty then
			return
		end
		Dirty = false

		local function Trim(Body)
			for Kind, Pool in Body.Pools do
				for Index = (Body.Used[Kind] or 0) + 1, #Pool do
					Put(Pool[Index].Root, "Visible", false)
				end
			end
		end

		if Loose then
			Trim(Loose)
		end

		for Key, Body in Bodies do
			if Body.Seen == Number then
				Put(Body.Root, "Visible", true)
				Trim(Body)
			else
				Put(Body.Root, "Visible", false)
				if Now - Body.Shown > Destroy then
					Body.Root.Object:Destroy()
					Bodies[Key] = nil
				end
			end
		end
	end

	local Unloaded = false
	local Connection = RunService.RenderStepped:Connect(function()
		task.defer(function()
			if not Unloaded then
				Flush()
			end
		end)
	end)

	-- back to drawing: everything goes
	function Gui.Hide()
		for Key, Body in Bodies do
			Body.Root.Object:Destroy()
			Bodies[Key] = nil
		end
		if Loose then
			Loose.Root.Object:Destroy()
			Loose = nil
		end
		Dirty = false
	end

	OnCleanup(function()
		Unloaded = true
		Connection:Disconnect()
		Screen:Destroy()
	end)

	--// Boxes
	-- the wash inside a box, deeper towards the feet
	local function BuildFill(Parent)
		local Node = Frame(Parent, 2)
		Gradient(Node, 90, Fade({ { 0, 0.98 }, { 1, 0.78 } }))
		return Node
	end

	local function DrawFill(Node, Left, Top, Width, Height, Color, Opacity, On)
		Put(Node, "Visible", On)
		if On then
			Place(Node, Left, Top)
			Size(Node, Width, Height)
			Put(Node, "BackgroundColor3", Color)
			Put(Node, "BackgroundTransparency", Clear(Opacity))
		end
	end

	local function BuildBox(Parent)
		local Element = { Root = Frame(Parent, 3, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }) }
		local Root = Element.Root.Object

		-- under everything: the glow, outside the box only
		Element.Halo = Frame(Root, 1, { BackgroundTransparency = 1 })
		Element.Glow = Shadow(Element.Halo, 9, 2, false, false)
		Element.Fill = BuildFill(Root)

		-- a black line, the colored one inside it, and a black one inside that
		Element.Outline = Frame(Root, 3, { BackgroundTransparency = 1 })
		Element.OutlineStroke = Stroke(Element.Outline, Black, 1)
		Element.Inline = Frame(Root, 3, { BackgroundTransparency = 1 })
		Element.InlineStroke = Stroke(Element.Inline, Black, 1)
		Element.Rim = Frame(Root, 4, { BackgroundTransparency = 1 })
		Element.Line = Stroke(Element.Rim, White, 1)
		Element.Sweep = Make("UIGradient", Element.Line.Object)

		return Element
	end

	local function BuildCorners(Parent)
		local Element = { Root = Frame(Parent, 3, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }), Bars = {} }
		local Root = Element.Root.Object
		Element.Fill = BuildFill(Root)

		for Index = 1, 8 do
			local Bar = Frame(Root, 4)
			Element.Bars[Index] = { Node = Bar, Edge = Stroke(Bar, Black, 1), Glow = Shadow(Bar, 8, 3, false, true) }
		end

		return Element
	end

	-- how bright the glow is just now: it breathes a little, each body out of step with the others
	local function Breath()
		return if Style.Animate then 0.85 + 0.15 * math.sin(Now * 3 + Current.Phase * 6.3) else 1
	end

	function Gui.Box(Left, Top, Right, Bottom, Color, Opacity, Kind, Fill)
		Current.Accent = Color

		local Width, Height = Right - Left, Bottom - Top
		local Shade = Color:Lerp(White, Current.Flash)
		local Alpha = Opacity * Current.Ease
		local Shine = Style.Glow and Height >= 24

		if Kind == "Corners" then
			local Element = Take("Corners", BuildCorners)
			DrawFill(Element.Fill, Left, Top, Width, Height, Shade, Alpha, Fill == true)

			local Length = math.max(math.floor(math.min(Width, Height) * 0.25), 3)

			for Index, Bar in Element.Bars do
				local Which = math.ceil(Index / 2)
				local Upright = Index % 2 == 0
				local RightSide, Low = Which % 2 == 0, Which > 2
				local X = if RightSide then Right else Left
				local Y = if Low then Bottom else Top

				local BarWidth, BarHeight = Length, 1
				if Upright then
					BarWidth, BarHeight = 1, Length
				end

				Place(Bar.Node, if RightSide then X - BarWidth + 1 else X, if Low then Y - BarHeight + 1 else Y)
				Size(Bar.Node, BarWidth, BarHeight)
				Put(Bar.Node, "BackgroundColor3", Shade)
				Put(Bar.Node, "BackgroundTransparency", Clear(Alpha))
				Put(Bar.Edge, "Transparency", Clear(Alpha))
				Glow(Bar.Glow, Shade, Alpha * Breath(), Shine)
			end
			return
		end

		local Element = Take("Box", BuildBox)
		DrawFill(Element.Fill, Left, Top, Width, Height, Shade, Alpha, Fill == true)

		-- a stroke lies outside its frame: the frames are stepped in a pixel each
		Place(Element.Outline, Left, Top)
		Size(Element.Outline, Width, Height)
		Put(Element.OutlineStroke, "Transparency", Clear(Alpha))
		Place(Element.Rim, Left + 1, Top + 1)
		Size(Element.Rim, Width - 2, Height - 2)
		Put(Element.Line, "Transparency", Clear(Alpha))
		Place(Element.Inline, Left + 2, Top + 2)
		Size(Element.Inline, Width - 4, Height - 4)
		Put(Element.InlineStroke, "Transparency", Clear(Alpha * 0.85))

		Tint(Element.Sweep, Shade, Sheen)
		Put(Element.Sweep, "Rotation", if Style.Animate then math.floor((Now * SweepSpeed + Current.Phase * 360) % 360) else 90)

		Place(Element.Halo, Left, Top)
		Size(Element.Halo, Width, Height)
		Glow(Element.Glow, Shade, Alpha * 0.6 * Breath(), Shine)
	end

	--// Text
	local function Measure(Text, Height, FontName)
		local Key = Height .. FontName
		local Known = Widths[Key]
		if not Known then
			Known = {}
			Widths[Key] = Known
		end

		local Width = Known[Text]
		if not Width then
			local Ok, Bounds = pcall(TextService.GetTextSize, TextService, Text, Height, Enum.Font[FontName], Vector2.new(2000, 2000))
			Width = if Ok then math.ceil(Bounds.X) else math.ceil(#Text * Height * 0.55)
			Known[Text] = Width

			-- distances make new texts all the time: what was measured is thrown away now and then
			Measured += 1
			if Measured > 3000 then
				table.clear(Widths)
				Measured = 0
			end
		end

		return Width
	end

	local function BuildText(Parent)
		local Label = Make("TextLabel", Parent, { ZIndex = 8, BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Center })
		return { Root = Label, Edge = Make("UIStroke", Label.Object, { ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual, Color = Black, Thickness = 1 }) }
	end

	-- the size a line is written at: "Info" (weapon, distance) and "Flag" lines are small capitals
	local function PointsOf(Height, Tag)
		if Tag == "Flag" then
			return math.max(Height - 3, 9)
		elseif Tag == "Info" then
			return math.max(Height - 5, 9)
		end
		return Height - 3
	end

	-- X is where the text starts (Align 0), its middle (0.5) or where it ends (1)
	local function Label(Text, X, Y, Align, Color, Opacity, Height, Tag)
		local Element = Take("Text", BuildText)
		local Small = Tag == "Info" or Tag == "Flag"
		local Name = if Small then BoldNames[Style.Font] or BoldNames.Plex else FontNames[Style.Font] or FontNames.Plex
		local Points = PointsOf(Height, Tag)
		if Small then
			Text = string.upper(Text)
		end
		local Width = Measure(Text, Points, Name) + 4
		Width += Width % 2
		local Alpha = Opacity * Current.Ease

		local Node = Element.Root
		-- held against its own side, so that a word lines up with the box whatever it measures
		Put(Node, "TextXAlignment", if Align == 0 then Enum.TextXAlignment.Left elseif Align == 1 then Enum.TextXAlignment.Right else Enum.TextXAlignment.Center)
		Place(Node, math.floor(X - Width * Align), math.floor(Y))
		Size(Node, Width, Points + 2)
		Put(Node, "Font", Enum.Font[Name])
		Put(Node, "TextSize", Points)
		Put(Node, "Text", Text)
		Put(Node, "TextColor3", Color)
		Put(Node, "TextTransparency", Clear(Alpha))
		Put(Element.Edge, "Transparency", Clear(if Style.Outline then Alpha else 0))
	end

	function Gui.Text(Text, Position, Color, Opacity, Height, Left)
		Label(Text, Position.X, Position.Y, if Left then 0 else 0.5, Color, Opacity, Height or Style.TextSize)
	end

	function Gui.Stack(Lines, X, Y, Opacity, Above, Used)
		Used = Used or #Lines
		local Step = Style.TextSize - 1
		local Top = if Above then Y - Used * Step else Y

		for Index = 1, Used do
			Label(Lines[Index][1], X, Top + (Index - 1) * Step, 0.5, Lines[Index][2], Opacity, Style.TextSize)
		end
	end

	function Gui.Side(Side, Lines, Left, Top, Right, Bottom, Room)
		local Y = Top - 2

		if Side == "Top" then
			Y = Top - 4 - Room
			for _, Line in Lines do
				Y -= PointsOf(Line[4], Line[5]) + 1
			end
		elseif Side == "Bottom" then
			Y = Bottom + 3 + Room
		end

		for _, Line in Lines do
			local X, Align = (Left + Right) / 2, 0.5
			if Side == "Right" then
				X, Align = Right + 4 + Room, 0
			elseif Side == "Left" then
				X, Align = Left - 4 - Room, 1
			end

			Label(Line[1], X, Y, Align, Line[2], Line[3], Line[4], Line[5])
			Y += PointsOf(Line[4], Line[5]) + 1
		end
	end

	--// Health
	local function BuildNumber(Parent)
		local Node = Make("TextLabel", Parent, { ZIndex = 8, BackgroundTransparency = 1, Font = Enum.Font.ArialBold, Size = UDim2.fromOffset(30, 12) })
		return Node, Make("UIStroke", Node.Object, { ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual, Color = Black, Thickness = 1 })
	end

	local function BuildHealth(Parent)
		local Element = { Root = Frame(Parent, 5, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }) }
		local Root = Element.Root.Object

		Element.Track = Frame(Root, 5, { BackgroundColor3 = Color3.fromRGB(20, 20, 20) })
		Element.TrackEdge = Stroke(Element.Track, Black, 1)

		-- what was just lost, white, which drains after it
		Element.Chip = Frame(Root, 6, { BackgroundColor3 = White })
		Element.Under = Frame(Root, 6)
		Element.Glow = Shadow(Element.Under, 8, 3, false, true)

		Element.Colors = Gradient(Element.Under, 0)

		Element.Text, Element.TextEdge = BuildNumber(Root)
		Element.Damage, Element.DamageEdge = BuildNumber(Root)

		return Element
	end

	function Gui.Health(Left, Top, Right, Bottom, Fraction, Opacity, Side)
		local State = Current.Health
		if not State then
			State = { Shown = Fraction, Chip = Fraction, Last = Fraction, HitAt = -math.huge, Damage = 0 }
			Current.Health = State
		end

		if Fraction < State.Last - 0.01 then
			-- hits that follow each other add up, as long as the number is still on screen
			local Still = Now - State.HitAt < DamageTime
			State.Damage = (if Still then State.Damage else 0) + (State.Last - Fraction)
			State.HitAt = Now
			Current.FlashAt = Now
		end
		State.Last = Fraction

		if Style.Animate then
			State.Shown += (Fraction - State.Shown) * math.min(Delta * 16, 1)
			if State.Chip < State.Shown then
				State.Chip = State.Shown
			elseif Now - State.HitAt > 0.4 then
				State.Chip += (State.Shown - State.Chip) * math.min(Delta * 6, 1)
			end
		else
			State.Shown, State.Chip = Fraction, Fraction
		end

		local Element = Take("Health", BuildHealth)
		local Lying = Side == "Top" or Side == "Bottom"
		local Length = if Lying then Right - Left else Bottom - Top
		local Fill = math.floor(Length * State.Shown + 0.5)
		local Lost = math.floor(Length * State.Chip + 0.5)
		local Alpha = Opacity * Current.Ease
		local Color = HealthColor(State.Shown)
		local Hurt = Fraction < 0.995

		local X, Y
		if Lying then
			X, Y = Left, if Side == "Top" then Top - 6 else Bottom + 4
		else
			X, Y = if Side == "Right" then Right + 4 else Left - 6, Top
		end

		local function Lay(Node, From)
			if Lying then
				Place(Node, X, Y)
				Size(Node, From, 2)
			else
				Place(Node, X, Y + Length - From)
				Size(Node, 2, From)
			end
		end

		Lay(Element.Track, Length)
		Put(Element.Track, "BackgroundTransparency", Clear(Alpha * 0.85))
		Put(Element.TrackEdge, "Transparency", Clear(Alpha))
		Lay(Element.Chip, Lost)
		Put(Element.Chip, "Visible", Lost > Fill)
		Put(Element.Chip, "BackgroundTransparency", Clear(Alpha))

		-- the color of the health, in whole hundredths so that the gradient is not rebuilt every frame
		local Tone = math.floor(State.Shown * 100 + 0.5)
		if Element.Tone ~= Tone then
			Element.Tone = Tone
			Element.Colors.Object.Color = Shaded(HealthColor(Tone / 100))
		end
		Lay(Element.Under, Fill)
		Put(Element.Under, "BackgroundColor3", White)
		Put(Element.Under, "BackgroundTransparency", Clear(Alpha))
		Put(Element.Colors, "Rotation", if Lying then 0 else -90)
		-- nearly gone: the glow beats
		local Beat = if Fraction < 0.3 and Style.Animate then 0.3 + 0.7 * math.abs(math.sin(Now * 7)) else 0.55
		Glow(Element.Glow, Color, Alpha * Beat, Style.Glow)

		-- the number rides the top of the bar
		local At, Height
		if Lying then
			At, Height = X + Fill, Y + 1
		else
			At, Height = X + 1, Y + Length - Fill
		end

		Put(Element.Text, "Visible", Hurt)
		if Hurt then
			Place(Element.Text, At - 15, Height - 6)
			Put(Element.Text, "TextSize", math.max(Style.TextSize - 6, 9))
			Put(Element.Text, "Text", tostring(math.floor(State.Shown * 100 + 0.5)))
			Put(Element.Text, "TextColor3", White)
			Put(Element.Text, "TextTransparency", Clear(Alpha))
			Put(Element.TextEdge, "Transparency", Clear(Alpha))
		end

		-- the damage rising off them
		local Age = (Now - State.HitAt) / DamageTime
		local Rising = Style.Animate and Age < 1
		Put(Element.Damage, "Visible", Rising)
		if Rising then
			local Away = if Side == "Right" then 4 else -34
			Place(Element.Damage, At + Away, math.floor(Height - 10 - 18 * (1 - (1 - Age) ^ 2)))
			Put(Element.Damage, "TextSize", math.max(Style.TextSize - 2, 11))
			Put(Element.Damage, "Text", "-" .. math.floor(State.Damage * 100 + 0.5))
			Put(Element.Damage, "TextColor3", White:Lerp(Red, math.min(Age * 2, 1)))
			Put(Element.Damage, "TextTransparency", Clear(Alpha * (1 - Age * Age)))
			Put(Element.DamageEdge, "Transparency", Clear(Alpha * (1 - Age * Age)))
		end

		if Lying then
			return 6
		end
		return if Hurt then 14 else 6
	end

	--// Lines
	local function BuildSegment(Parent)
		local Node = Frame(Parent, 4, { AnchorPoint = Centered })
		return { Root = Node, Edge = Stroke(Node, Black, 1) }
	end

	-- a frame laid from one point to another
	local function Join(Node, From, To)
		local Across, Down = To.X - From.X, To.Y - From.Y
		local Length = math.sqrt(Across * Across + Down * Down)

		Place(Node, math.floor((From.X + To.X) / 2 + 0.5), math.floor((From.Y + To.Y) / 2 + 0.5))
		Size(Node, math.floor(Length + 1), 1)
		Put(Node, "Rotation", math.floor(math.deg(math.atan2(Down, Across)) * 2 + 0.5) / 2)
	end

	local function Segment(From, To, Color, Opacity, Edged)
		local Element = Take("Segment", BuildSegment)
		Join(Element.Root, From, To)
		Put(Element.Root, "BackgroundColor3", Color)
		Put(Element.Root, "BackgroundTransparency", Clear(Opacity * Current.Ease))
		Put(Element.Edge, "Enabled", Edged)
		Put(Element.Edge, "Transparency", Clear(Opacity * Current.Ease * 0.55))
	end

	function Gui.Line(From, To, Color, Opacity)
		Segment(From, To, Color, Opacity, false)
	end

	function Gui.Stroke(From, To, Color, Opacity)
		Segment(From, To, Color, Opacity, Style.Outline)
	end

	function Gui.Lines(Points, Count, Color, Opacity, Bare)
		local Shade = Color:Lerp(White, Current.Flash)
		for Index = 1, Count, 2 do
			Segment(Points[Index], Points[Index + 1], Shade, Opacity, Style.Outline and not Bare)
		end
	end

	--// Markers
	local function BuildRing(Parent)
		local Element = { Root = Frame(Parent, 4, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }) }
		local Root = Element.Root.Object

		Element.Outline = Frame(Root, 3, { AnchorPoint = Centered, BackgroundTransparency = 1 })
		Element.OutlineStroke = Stroke(Element.Outline, Black, 1)
		Element.Glow = Shadow(Element.Outline, 10, 2, false, false)
		Round(Element.Outline)
		Element.Rim = Frame(Root, 4, { AnchorPoint = Centered, BackgroundTransparency = 1 })
		Element.Line = Stroke(Element.Rim, White, 1)
		Round(Element.Rim)
		return Element
	end

	function Gui.Ring(Center, Radius, Color, Opacity)
		local Element = Take("Ring", BuildRing)
		local Across = math.floor(Radius * 2 + 0.5)
		local Shade = Color:Lerp(White, Current.Flash)
		local Alpha = Opacity * Current.Ease
		local X, Y = math.floor(Center.X + 0.5), math.floor(Center.Y + 0.5)

		Place(Element.Rim, X, Y)
		Size(Element.Rim, Across, Across)
		Put(Element.Line, "Color", Shade)
		Put(Element.Line, "Transparency", Clear(Alpha))
		Place(Element.Outline, X, Y)
		Size(Element.Outline, Across + 2, Across + 2)
		Put(Element.OutlineStroke, "Transparency", Clear(if Style.Outline then Alpha else 0))
		Glow(Element.Glow, Shade, Alpha * 0.7, Style.Glow and Across >= 8)
	end

	local function BuildSnap(Parent)
		local Node = Frame(Parent, 0, { AnchorPoint = Centered })
		Gradient(Node, 0, Fade({ { 0, 0.85 }, { 1, 0 } }))
		return { Root = Node }
	end

	function Gui.Snapline(From, To, Color, Opacity)
		local Element = Take("Snap", BuildSnap)
		Join(Element.Root, From, To)
		Put(Element.Root, "BackgroundColor3", Color)
		Put(Element.Root, "BackgroundTransparency", Clear(Opacity * Current.Ease))
	end

	local function BuildDot(Parent)
		local Node = Frame(Parent, 4, { AnchorPoint = Centered, Size = UDim2.fromOffset(4, 4) })
		return { Root = Node, Edge = Stroke(Node, Black, 1), Glow = Shadow(Node, 10, 5, false, true) }
	end

	-- a mark on a spot in the world: a small lit square. Nothing about it moves: there can be hundreds
	function Gui.Dot(X, Y, Color, Opacity)
		local Element = Take("Dot", BuildDot)
		local Alpha = Opacity * Current.Ease

		Place(Element.Root, math.floor(X + 0.5), math.floor(Y + 0.5))
		Put(Element.Root, "BackgroundColor3", Color)
		Put(Element.Root, "BackgroundTransparency", Clear(Alpha))
		Put(Element.Edge, "Transparency", Clear(Alpha))
		Glow(Element.Glow, Color, Alpha * 0.8, Style.Glow)
	end

	local function BuildArrow(Parent)
		local Image = Base.Icons.arrow
		local Node = if Image
			then Make("ImageLabel", Parent, { ZIndex = 9, AnchorPoint = Centered, BackgroundTransparency = 1, Image = Image, Size = UDim2.fromOffset(40, 40) })
			-- an executor that cannot load pictures of our own gets a plain triangle
			else Make("TextLabel", Parent, { ZIndex = 9, AnchorPoint = Centered, BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 22, Text = utf8.char(9654), Size = UDim2.fromOffset(40, 40) })
		return { Root = Node, Picture = Image ~= nil }
	end

	-- at Center, pointing along Direction, for someone off screen: it pulses
	function Gui.Arrow(Center, Direction, Color, Opacity)
		local Element = Take("Arrow", BuildArrow)
		local Pulse = if Style.Animate then 0.75 + 0.25 * math.sin(Now * 5 + Current.Phase * 6.3) else 1
		local Alpha = Opacity * Current.Ease * Pulse

		Place(Element.Root, math.floor(Center.X + 0.5), math.floor(Center.Y + 0.5))
		Put(Element.Root, "Rotation", math.floor(math.deg(math.atan2(Direction.Y, Direction.X)) + 0.5))
		if Element.Picture then
			Put(Element.Root, "ImageColor3", Color)
			Put(Element.Root, "ImageTransparency", Clear(Alpha))
		else
			Put(Element.Root, "TextColor3", Color)
			Put(Element.Root, "TextTransparency", Clear(Alpha))
		end
	end

	return Gui
end
