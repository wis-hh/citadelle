local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Support = require("@core/Support")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local Targeting = require("@core/Targeting")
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

	do --@ auto ping
		-- A world ping is a position and the type from your ping wheel, sent as the game sends it ("Set World Ping",
		-- Classes/Characters.lua tryWorldPing). Your squad sees it. It goes out through pcall so that the caller the
		-- game's tamper check notes is a C function, like the other packets sent from here.
		local LastPing = 0

		local function Ping()
			local Now = os.clock()
			if Now - LastPing < States["Combat/Ping/Interval"].Value then
				return
			end

			local Current = Game.Classes.Players.get()
			local Character = Current and Current.Character
			if not Character or Character.Destroyed then
				return
			end

			-- silent aim's target: the same field of view, checks and priority
			local Target, Part = Game.GetTarget()
			local Zombies = workspace:FindFirstChild("Zombies")
			if not Part or not Part.Parent or (Zombies and Part:IsDescendantOf(Zombies)) then
				return
			end

			local Model = Part:FindFirstAncestorOfClass("Model")
			local Root = Model and Model:FindFirstChild("HumanoidRootPart")
			if not Root or (Root.Position - Character.RootPart.Position).Magnitude > States["Combat/Ping/Distance"].Value then
				return
			end

			if not Targeting.IsVisible(Target, Model, Part) then
				return
			end

			local Index = Character.LastPingIndex or Character.DefaultPingIndex
			if not Index then
				return
			end

			LastPing = Now
			local Network = Game.Libraries.Network
			pcall(Network.Send, Network, "Set World Ping", Index, Root.Position)
		end

		Tracker.NewThread(function()
			while true do
				task.wait(0.2)

				if States["Combat/Ping/Enabled"].Value then
					local Ok, Problem = pcall(Ping)
					if not Ok then
						warn("[Citadelle] auto ping: " .. tostring(Problem))
						task.wait(5)
					end
				end
			end
		end)
	end

	if Support.Drawing then --@ target line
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

			Write(Line, Cache, "From", From)
			Write(Line, Cache, "To", Vector2.new(Point.X, Point.Y))
			Write(Line, Cache, "Color", Toggle.Color.Value)
			Write(Line, Cache, "Transparency", 1 - Toggle.Color.Alpha)
			Write(Line, Cache, "Visible", OnScreen)
		end))
	end

	if Support.Drawing then --@ fov circle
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

			-- with the mouse locked (first person) it stays where it is, and the circle is left alone
			Write(Circle, Cache, "Position", UserInputService:GetMouseLocation())
			Write(Circle, Cache, "Radius", States["Combat/Silent/FOV/Radius"].Value)
			Write(Circle, Cache, "Color", States["Combat/Silent/FOV/Visible"].Color.Value)
			Write(Circle, Cache, "Transparency", 1 - States["Combat/Silent/FOV/Visible"].Color.Alpha)
		end))
	end
end
