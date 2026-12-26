--[[
	The drawing kit shared by the player, zombie, loot and vehicle ESP, in the classic shooter style: one pixel lines
	with a black edge and plain outlined text, nothing behind it. Boxes, arrows and loot marks have a soft glow, the box
	fill deepens towards the feet and the health bar runs from red to green along its length.

	Everything is drawn with immediate drawing (https://volt.rs/docs/drawing/immediate, Core/Immediate.luau where an
	executor has none): nothing is kept between frames. A feature calls Begin, then the pieces below, which write draw
	commands into a queue that the paint callback replays. With ScreenGui ESP on, the same calls go to Core/EspGui
	instead, which draws with interface objects; Body says whose drawing follows, which only that one needs.

	Nothing is required here, the flags and the cleanup are handed in. Layer is the paint layer: a higher one is drawn
	over a lower one. The ESP uses 0 to 2 (players on top), aim indicators and the crosshair are above at 3 and 4.
]]

local Black = Color3.new(0, 0, 0)
local Red = Color3.fromRGB(255, 40, 40)
local Yellow = Color3.fromRGB(255, 220, 40)
local Green = Color3.fromRGB(60, 255, 60)

local FadeStart = 0.35 -- share of the range past which things fade
local FadeFloor = 0.45 -- opacity left at the far end of the range
local FillTop, FillBottom = 0.02, 0.4 -- of the box color, at the top of a filled box and at its foot
local FillBand, FillBands = 8, 10 -- the fill is painted in bands: at least this tall, and no more than this many
local GlowFrom = 24 -- boxes shorter than this get no glow, it would swallow them
local HealthBand, HealthBands = 4, 12 -- the health bar's colors, in steps at least this long and no more than this many
local SnapParts = 6 -- the pieces a snapline fades in over
local White = Color3.new(1, 1, 1)

local FontSizes = { Small = 13, Medium = 15, Large = 18 }
local FontNames = { UI = "UI", System = "System", Plex = "Plex", Mono = "Monospace" }

-- how many arguments each draw function takes
local Arity = {
	Line = 5, Circle = 6, FilledCircle = 5, Triangle = 6, FilledTriangle = 5,
	Rectangle = 6, FilledRectangle = 5, Text = 7, OutlinedText = 9,
}

return function(States, OnCleanup, Layer)
	local Immediate = require("@core/Immediate")
	local Fonts = (Immediate and Immediate.Fonts) or (Drawing and Drawing.Fonts) or {}

	local Kit = {
		Ready = Immediate ~= nil,
		TextSize = 15,
	}

	local Queue, Count = {}, 0
	local Font = Fonts.Plex or Fonts.UI or 2
	local Outline = true
	local Fading = true
	local Glow = true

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

	Kit.Push = Push

	--// Frame
	if Immediate then
		local Paint = Immediate.GetPaint(Layer):Connect(function()
			for Index = 1, Count do
				local Command = Queue[Index]
				local Kind = Command[1]
				Immediate[Kind](table.unpack(Command, 2, Arity[Kind] + 1))
			end
		end)

		OnCleanup(function()
			Count = 0
			pcall(function()
				Paint:Disconnect()
			end)
		end)
	end

	function Kit.Body() end

	--// Drawing or ScreenGui
	-- the pieces a feature draws with, swapped for Core/EspGui's while ScreenGui ESP is on
	local Pieces = { "Line", "Lines", "Stroke", "Snapline", "Ring", "Text", "Stack", "Box", "Side", "Health", "Dot", "Arrow", "Body" }
	local Drawn = {}
	local Gui, UsingGui = nil, false
	local Style = {}

	local function Choose()
		local Toggle = States["Visuals/Players/ScreenGui"]
		local Want = Toggle ~= nil and Toggle.Value == true
		if Want == UsingGui then
			return
		end
		UsingGui = Want

		if Want then
			Gui = Gui or require("@core/EspGui")(Layer, OnCleanup)
			for _, Name in Pieces do
				Drawn[Name] = Drawn[Name] or Kit[Name]
				Kit[Name] = Gui[Name]
			end
		else
			for _, Name in Pieces do
				Kit[Name] = Drawn[Name]
			end
			Gui.Hide()
		end
	end

	-- nothing this frame
	function Kit.Clear()
		Choose()
		Count = 0
		if UsingGui then
			Gui.Clear()
		end
	end

	-- a new frame: the queue is emptied and the text settings are read from the Players tab's Style section
	function Kit.Begin()
		Choose()
		Count = 0

		Font = Fonts[FontNames[States["Visuals/Players/Font"].Value] or "Plex"] or Fonts.Plex or 2
		Kit.TextSize = FontSizes[States["Visuals/Players/TextSize"].Value] or FontSizes.Medium
		Outline = States["Visuals/Players/TextOutline"].Value
		Fading = States["Visuals/Players/Fade"].Value
		Glow = States["Visuals/Players/Glow"].Value

		if UsingGui then
			Style.Font, Style.TextSize = States["Visuals/Players/Font"].Value, Kit.TextSize
			Style.Outline, Style.Glow = Outline, Glow
			Style.Animate = States["Visuals/Players/GuiAnimations"].Value
			Gui.Begin(Style)
		end
	end

	-- the share of its opacity something keeps at this distance
	function Kit.Fade(Distance, Range)
		if not Fading then
			return 1
		end

		local Far = (Distance / math.max(Range, 1) - FadeStart) / (1 - FadeStart)
		return 1 - math.clamp(Far, 0, 1) * (1 - FadeFloor)
	end

	--// Lines and text
	function Kit.Line(From, To, Color, Opacity)
		Push("Line", From, To, Color, Opacity, 1)
	end

	-- lines given as { From, To, From, To, ... }, the first Count points of it. With Outline on, every black edge is drawn
	-- before any color, so that where two lines meet neither is cut by the other's edge. Bare leaves the edges out: on a
	-- body a few dozen pixels tall they only smear it, and they are half of its lines
	function Kit.Lines(Points, Count, Color, Opacity, Bare)
		if Outline and not Bare then
			for Index = 1, Count, 2 do
				Push("Line", Points[Index], Points[Index + 1], Black, Opacity * 0.75, 3)
			end
		end

		for Index = 1, Count, 2 do
			Push("Line", Points[Index], Points[Index + 1], Color, Opacity, 1)
		end
	end

	local Pair = {}

	function Kit.Stroke(From, To, Color, Opacity)
		Pair[1], Pair[2] = From, To
		Kit.Lines(Pair, 2, Color, Opacity)
	end

	-- a line from the edge of the screen to a body: faint where it starts and full where it arrives
	function Kit.Snapline(From, To, Color, Opacity)
		local Step = (To - From) / SnapParts
		local At = From

		for Index = 1, SnapParts do
			local Next = if Index == SnapParts then To else From + Step * Index
			Push("Line", At, Next, Color, Opacity * (0.15 + 0.85 * Index / SnapParts), 1)
			At = Next
		end
	end

	function Kit.Ring(Center, Radius, Color, Opacity)
		if Outline then
			Push("Circle", Center, Radius, Black, Opacity * 0.75, 20, 3)
		end
		Push("Circle", Center, Radius, Color, Opacity, 20, 1)
	end

	-- Position is the top middle of the text, or its top left when Left is true
	function Kit.Text(Text, Position, Color, Opacity, Size, Left)
		Size = Size or Kit.TextSize

		if Outline then
			Push("OutlinedText", Position, Font, Size, Color, Opacity, Black, Opacity, Text, not Left)
		else
			Push("Text", Position, Font, Size, Color, Opacity, Text, not Left)
		end
	end

	-- A stack of text, { { Text, Color }, ... }, the first Used of them (all of them when Used is left out). Y is the
	-- bottom of the stack when Above is true, its top when it is not.
	function Kit.Stack(Lines, X, Y, Opacity, Above, Used)
		Used = Used or #Lines
		local Step = Kit.TextSize - 1
		local Top = if Above then Y - Used * Step else Y

		for Index = 1, Used do
			Kit.Text(Lines[Index][1], Vector2.new(X, Top + (Index - 1) * Step), Lines[Index][2], Opacity)
		end
	end

	--// Boxes
	-- Style is "Full" or "Corners", Fill washes the inside with the box color, deeper towards the feet
	function Kit.Box(Left, Top, Right, Bottom, Color, Opacity, Style, Fill)
		local Width, Height = Right - Left, Bottom - Top
		local Halo = Glow and Height >= GlowFrom
		local Position, Size

		if Halo or Style ~= "Corners" then
			Position, Size = Vector2.new(Left, Top), Vector2.new(Width, Height)
		end

		if Fill then
			local Bands = math.clamp(Height // FillBand, 1, FillBands)
			local Y = Top

			for Index = 1, Bands do
				local Next = Top + math.floor(Height * Index / Bands + 0.5)
				local Share = FillTop + (FillBottom - FillTop) * (Index - 0.5) / Bands
				Push("FilledRectangle", Vector2.new(Left, Y), Vector2.new(Width, Next - Y), Color, Opacity * Share, 0)
				Y = Next
			end
		end

		if Style == "Corners" then
			local Length = math.max(math.floor(math.min(Width, Height) * 0.25), 3)

			-- the glow and then the black edges first, so that the colored lines are drawn over them
			for Pass = if Halo then 1 else 2, 2 do
				local Under, Share, Thickness = Black, 1, 3
				if Pass == 1 then
					Under, Share, Thickness = Color, 0.45, 5
				end

				for Index = 1, 4 do
					local X, Across = Left, 1
					local Y, Down = Top, 1
					if Index % 2 == 0 then X, Across = Right, -1 end
					if Index > 2 then Y, Down = Bottom, -1 end

					Push("Line", Vector2.new(X - Across, Y), Vector2.new(X + Across * (Length + 1), Y), Under, Opacity * Share, Thickness)
					Push("Line", Vector2.new(X, Y - Down), Vector2.new(X, Y + Down * (Length + 1)), Under, Opacity * Share, Thickness)
				end
			end

			for Index = 1, 4 do
				local X, Across = Left, Length
				local Y, Down = Top, Length
				if Index % 2 == 0 then X, Across = Right, -Length end
				if Index > 2 then Y, Down = Bottom, -Length end

				local Point = Vector2.new(X, Y)
				Push("Line", Point, Vector2.new(X + Across, Y), Color, Opacity, 1)
				Push("Line", Point, Vector2.new(X, Y + Down), Color, Opacity, 1)
			end
		else
			if Halo then
				Push("Rectangle", Position, Size, Color, Opacity * 0.14, 0, 7)
				Push("Rectangle", Position, Size, Color, Opacity * 0.3, 0, 5)
			end
			Push("Rectangle", Position, Size, Black, Opacity, 0, 3)
			Push("Rectangle", Position, Size, Color, Opacity, 0, 1)
		end
	end

	--// Around a box
	-- Text on one side of a box: { { Text, Color, Opacity, Size }, ... }, the first line at the top. Clear is the room
	-- to leave on that side for the health bar.
	function Kit.Side(Side, Lines, Left, Top, Right, Bottom, Clear)
		local Y = Top - 2

		if Side == "Top" then
			Y = Top - 3 - Clear
			for _, Line in Lines do
				Y -= Line[4] - 1
			end
		elseif Side == "Bottom" then
			Y = Bottom + 2 + Clear
		end

		for _, Line in Lines do
			local Text, Size = Line[1], Line[4]

			if Side == "Right" then
				Kit.Text(Text, Vector2.new(Right + 4 + Clear, Y), Line[2], Line[3], Size, true)
			elseif Side == "Left" then
				-- the draw functions have no right alignment, so the width is taken as half the size per letter
				Kit.Text(Text, Vector2.new(Left - 4 - Clear - #Text * Size * 0.25, Y), Line[2], Line[3], Size)
			else
				Kit.Text(Text, Vector2.new((Left + Right) / 2, Y), Line[2], Line[3], Size)
			end

			Y += Size - 1
		end
	end

	--// Health
	-- red when empty, yellow at half, green when full
	local function HealthColor(Fraction)
		return if Fraction > 0.5 then Yellow:Lerp(Green, Fraction * 2 - 1) else Red:Lerp(Yellow, Fraction * 2)
	end

	-- A thin bar along one side of the box, red at its start and green at its end, filled as far as the health goes. It
	-- fills from the bottom when it stands and from the left when it lies. A hurt one says how much. Returns the room it
	-- takes on that side.
	function Kit.Health(Left, Top, Right, Bottom, Fraction, Opacity, Side)
		local Hurt = Fraction < 0.995
		local Text = if Hurt then tostring(math.floor(Fraction * 100 + 0.5)) else ""
		local Size = math.max(Kit.TextSize - 2, 11)
		local Lying = Side == "Top" or Side == "Bottom"
		local Length = if Lying then Right - Left else Bottom - Top
		local Fill = math.floor(Length * Fraction + 0.5)
		local Bands = math.clamp(Length // HealthBand, 1, HealthBands)
		local X, Y, TextX, TextY

		if Lying then
			Y = if Side == "Top" then Top - 7 else Bottom + 3
			Push("FilledRectangle", Vector2.new(Left - 1, Y), Vector2.new(Length + 2, 4), Black, Opacity, 0)
			TextX, TextY = Right + 3 + #Text * Size * 0.25, Y + 2 - Size / 2
		else
			X = if Side == "Right" then Right + 3 else Left - 7
			Push("FilledRectangle", Vector2.new(X, Top - 1), Vector2.new(4, Length + 2), Black, Opacity, 0)
			TextX = if Side == "Right" then X + 6 + #Text * Size * 0.25 else X - 2 - #Text * Size * 0.25
			TextY = Bottom - Fill - Size / 2
		end

		-- each step has the color of its own place on the bar, cut off where the health ends
		local From = 0
		for Index = 1, Bands do
			local To = math.min(math.floor(Length * Index / Bands + 0.5), Fill)
			if To <= From then
				break
			end

			local Color = HealthColor((Index - 0.5) / Bands)
			if Lying then
				Push("FilledRectangle", Vector2.new(Left + From, Y + 1), Vector2.new(To - From, 2), Color, Opacity, 0)
			else
				Push("FilledRectangle", Vector2.new(X + 1, Bottom - To), Vector2.new(2, To - From), Color, Opacity, 0)
			end
			From = To
		end

		if Hurt then
			Kit.Text(Text, Vector2.new(TextX, TextY), White, Opacity, Size)
		end

		if Side == "Top" or Side == "Bottom" then
			return 7
		end
		return if Hurt then 25 else 7
	end

	--// Markers
	-- the small diamond that marks a spot in the world: a circle of four sides
	function Kit.Dot(X, Y, Color, Opacity)
		local Center = Vector2.new(X, Y)

		if Glow then
			Push("FilledCircle", Center, 8, Color, Opacity * 0.2, 4)
		end
		Push("FilledCircle", Center, 5, Black, Opacity, 4)
		Push("FilledCircle", Center, 3.5, Color, Opacity, 4)
	end

	-- a notched arrowhead at Center pointing along Direction, for someone off screen
	function Kit.Arrow(Center, Direction, Color, Opacity, Size)
		local Side = Vector2.new(-Direction.Y, Direction.X)
		local Tip = Center + Direction * Size
		local Back = Center - Direction * Size * 0.2
		local Left = Back + Side * Size * 0.7
		local Right = Back - Side * Size * 0.7
		local Notch = Center + Direction * Size * 0.2

		if Glow then
			Push("Line", Tip, Left, Color, Opacity * 0.22, 6)
			Push("Line", Left, Notch, Color, Opacity * 0.22, 6)
			Push("Line", Notch, Right, Color, Opacity * 0.22, 6)
			Push("Line", Right, Tip, Color, Opacity * 0.22, 6)
		end

		Push("FilledTriangle", Tip, Left, Notch, Color, Opacity)
		Push("FilledTriangle", Tip, Notch, Right, Color, Opacity)
		Push("Line", Tip, Left, Black, Opacity, 1)
		Push("Line", Left, Notch, Black, Opacity, 1)
		Push("Line", Notch, Right, Black, Opacity, 1)
		Push("Line", Right, Tip, Black, Opacity, 1)
	end

	return Kit
end
