local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

return function(self)
	-- A drawing object redraws on every property write, even one that changes nothing, so each is only written when
	-- the value differs from what was written before.
	local function Write(Object, Cache, Property, Value)
		if Cache[Property] ~= Value then
			Cache[Property] = Value
			Object[Property] = Value
		end
	end

	do --@ target line
		local Line = Tracker.Drawing("Line", {
			Visible = false,
			Thickness = 1,
			Color = States["Combat/Silent/Line/Visible"].Color.Value,
			Transparency = 1 - States["Combat/Silent/Line/Visible"].Color.Alpha,
		})
		local Cache = { Visible = false }

		Tracker.Connection(RunService.RenderStepped:Connect(function()
			local Toggle = States["Combat/Silent/Line/Visible"]
			local Target, Part
			if Toggle.Value and States["Combat/Silent/Enabled"].Value then
				Target, Part = Game.GetTarget()
			end

			if not Part then
				Write(Line, Cache, "Visible", false)
				return
			end

			local Camera = workspace.CurrentCamera
			local Size = Camera.ViewportSize
			local Origin = States["Combat/Silent/Line/Origin"].Value
			local From = if Origin == "Mouse"
				then UserInputService:GetMouseLocation()
				elseif Origin == "Center" then Size / 2
				else Vector2.new(Size.X / 2, Size.Y)

			local Point, OnScreen = Camera:WorldToViewportPoint(Part.Position)

			Line.From = From
			Line.To = Vector2.new(Point.X, Point.Y)
			Write(Line, Cache, "Color", Toggle.Color.Value)
			Write(Line, Cache, "Transparency", 1 - Toggle.Color.Alpha)
			Write(Line, Cache, "Visible", OnScreen)
		end))
	end

	do --@ fov circle
		local Circle = Tracker.Drawing("Circle", {
			Visible = States["Combat/Silent/FOV/Visible"].Value and States["Combat/Silent/FOV/Enabled"].Value,
			Radius = States["Combat/Silent/FOV/Radius"].Value,
			Thickness = 1,
			NumSides = 64,
			Color = States["Combat/Silent/FOV/Visible"].Color.Value,
			Transparency = 1 - States["Combat/Silent/FOV/Visible"].Color.Alpha,
			Filled = false,
		}) :: DrawingCircle
		local Cache = {}

		Tracker.Connection(RunService.RenderStepped:Connect(function()
			-- the circle only means something while the FOV limit is on
			local Visible = States["Combat/Silent/FOV/Visible"].Value and States["Combat/Silent/FOV/Enabled"].Value
			Write(Circle, Cache, "Visible", Visible)

			-- nothing about a hidden circle is kept up to date
			if not Visible then
				return
			end

			Circle.Position = UserInputService:GetMouseLocation()
			Write(Circle, Cache, "Radius", States["Combat/Silent/FOV/Radius"].Value)
			Write(Circle, Cache, "Color", States["Combat/Silent/FOV/Visible"].Color.Value)
			Write(Circle, Cache, "Transparency", 1 - States["Combat/Silent/FOV/Visible"].Color.Alpha)
		end))
	end
end
