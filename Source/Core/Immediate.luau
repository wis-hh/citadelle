--[[
	The executor's immediate drawing (DrawingImmediate), or for an executor without it the same calls done with drawing
	objects (Drawing.new). Nil when the executor can draw neither way.

	The stand-in keeps its objects between frames: each call of a frame takes the next one of its kind, only what differs
	from last time is written, and the ones left over are hidden. Paint callbacks run by layer, a higher one drawn over
	a lower one, after everything else the frame's RenderStepped had to say.
]]

local Support = require("@core/Support")

if Support.Immediate then
	return DrawingImmediate
end

if not Support.Drawing then
	return nil
end

local RunService = game:GetService("RunService")
local Base = require("@core/Base")

local Immediate = { Fonts = Drawing.Fonts }

local Layers = {} -- layer -> { Work = { paint callbacks }, Pools = { kind -> drawing objects }, Used = { kind -> count } }
local Order = {} -- the layers, lowest first
local Current, Sequence = nil, 0

local function LayerOf(Number)
	local Layer = Layers[Number]
	if not Layer then
		Layer = { Number = Number, Work = {}, Pools = {}, Used = {} }
		Layers[Number] = Layer
		table.insert(Order, Layer)
		table.sort(Order, function(A, B)
			return A.Number < B.Number
		end)
	end
	return Layer
end

local function Put(Entry, Key, Value)
	if Entry.Last[Key] ~= Value then
		Entry.Last[Key] = Value
		Entry.Object[Key] = Value
	end
end

-- the next object of a kind in the layer being painted, drawn over everything painted before it
local function Take(Kind)
	local Pool = Current.Pools[Kind]
	if not Pool then
		Pool = {}
		Current.Pools[Kind] = Pool
	end

	local Index = (Current.Used[Kind] or 0) + 1
	Current.Used[Kind] = Index

	local Entry = Pool[Index]
	if not Entry then
		Entry = { Object = Drawing.new(Kind), Last = {} }
		Pool[Index] = Entry
	end

	Sequence += 1
	Put(Entry, "ZIndex", Current.Number * 100000 + Sequence)
	return Entry
end

local function Finish(Entry, Color, Opacity)
	Put(Entry, "Color", Color)
	Put(Entry, "Transparency", Opacity)
	Put(Entry, "Visible", true)
end

function Immediate.Line(From, To, Color, Opacity, Thickness)
	local Entry = Take("Line")
	Put(Entry, "From", From)
	Put(Entry, "To", To)
	Put(Entry, "Thickness", Thickness)
	Finish(Entry, Color, Opacity)
end

local function Circle(Center, Radius, Color, Opacity, Sides, Thickness, Filled)
	local Entry = Take("Circle")
	Put(Entry, "Position", Center)
	Put(Entry, "Radius", Radius)
	Put(Entry, "NumSides", Sides)
	Put(Entry, "Filled", Filled)
	Put(Entry, "Thickness", Thickness)
	Finish(Entry, Color, Opacity)
end

function Immediate.Circle(Center, Radius, Color, Opacity, Sides, Thickness)
	Circle(Center, Radius, Color, Opacity, Sides, Thickness, false)
end

function Immediate.FilledCircle(Center, Radius, Color, Opacity, Sides)
	Circle(Center, Radius, Color, Opacity, Sides, 1, true)
end

local function Triangle(A, B, C, Color, Opacity, Thickness, Filled)
	local Entry = Take("Triangle")
	Put(Entry, "PointA", A)
	Put(Entry, "PointB", B)
	Put(Entry, "PointC", C)
	Put(Entry, "Filled", Filled)
	Put(Entry, "Thickness", Thickness)
	Finish(Entry, Color, Opacity)
end

function Immediate.Triangle(A, B, C, Color, Opacity, Thickness)
	Triangle(A, B, C, Color, Opacity, Thickness, false)
end

function Immediate.FilledTriangle(A, B, C, Color, Opacity)
	Triangle(A, B, C, Color, Opacity, 1, true)
end

local function Square(Position, Size, Color, Opacity, Thickness, Filled)
	local Entry = Take("Square")
	Put(Entry, "Position", Position)
	Put(Entry, "Size", Size)
	Put(Entry, "Filled", Filled)
	Put(Entry, "Thickness", Thickness)
	Finish(Entry, Color, Opacity)
end

-- drawing objects have no rounded corners, nothing here asks for them
function Immediate.Rectangle(Position, Size, Color, Opacity, _, Thickness)
	Square(Position, Size, Color, Opacity, Thickness, false)
end

function Immediate.FilledRectangle(Position, Size, Color, Opacity)
	Square(Position, Size, Color, Opacity, 1, true)
end

local function Text(Position, Font, Size, Color, Opacity, String, Center, Outline, OutlineColor)
	local Entry = Take("Text")
	Put(Entry, "Position", Position)
	Put(Entry, "Font", Font)
	Put(Entry, "Size", Size)
	Put(Entry, "Text", String)
	Put(Entry, "Center", Center == true)
	Put(Entry, "Outline", Outline)
	if Outline then
		Put(Entry, "OutlineColor", OutlineColor)
	end
	Finish(Entry, Color, Opacity)
end

function Immediate.Text(Position, Font, Size, Color, Opacity, String, Center)
	Text(Position, Font, Size, Color, Opacity, String, Center, false)
end

-- a drawing object's outline fades with its text, there is no opacity of its own for it
function Immediate.OutlinedText(Position, Font, Size, Color, Opacity, OutlineColor, _, String, Center)
	Text(Position, Font, Size, Color, Opacity, String, Center, true, OutlineColor)
end

function Immediate.GetPaint(Number)
	local Layer = LayerOf(Number)

	return {
		Connect = function(_, Work)
			table.insert(Layer.Work, Work)

			return {
				Disconnect = function()
					local At = table.find(Layer.Work, Work)
					if At then
						table.remove(Layer.Work, At)
					end
				end,
			}
		end,
	}
end

local function Paint()
	for _, Layer in Order do
		Current, Sequence = Layer, 0
		table.clear(Layer.Used)

		for _, Work in Layer.Work do
			local Ok, Problem = pcall(Work)
			if not Ok then
				warn("[Citadelle] drawing:", Problem)
			end
		end

		for Kind, Pool in Layer.Pools do
			for Index = (Layer.Used[Kind] or 0) + 1, #Pool do
				Put(Pool[Index], "Visible", false)
			end
		end
	end

	Current = nil
end

-- painted once everything has said what it wants drawn this frame: deferred from RenderStepped, which is still before
-- the frame is drawn
local Unloaded = false
local Connection = RunService.RenderStepped:Connect(function()
	task.defer(function()
		if not Unloaded then
			Paint()
		end
	end)
end)

Base.OnCleanup(function()
	Unloaded = true
	Connection:Disconnect()

	for _, Layer in Order do
		for _, Pool in Layer.Pools do
			for _, Entry in Pool do
				pcall(function()
					Entry.Object:Remove()
				end)
			end
			table.clear(Pool)
		end
	end
end)

return Immediate
