local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@routes/Base")
local States = Base.Flags

local Hooks = require("@shared/Hooks")
local Helpers = require("@shared/Helpers")

local Framework = require(game:GetService("ReplicatedFirst").Framework)
local Bullets = Framework.require("Libraries", "Bullets")

return function(self)
	do --@ silent aim
		local Fire
		Fire = Hooks.new(Bullets.Fire, function(self, ...)
			local Arguments = table.pack(...)

			-- if math.random(100) <= States["Selection/Chance"] then
			--     return Fire(self, ...)
			-- end

			if not States["Silent/Enabled"].Value then
				return Fire(self, ...)
			end

			local Field = States["Silent/FOV/Enabled"].Value and States["Silent/FOV/Radius"].Value or nil
			local Target =
				Helpers.GetClosestPlayerToMouse(States["Selection/Distance"].Value, {}, Field)

			if not Target then
				return Fire(self, ...)
			end

			local Goal = Target.Character:FindFirstChild("HumanoidRootPart").Position
			local Direction = (Goal - Arguments[4]).Unit
			Arguments[5] = Direction

			print(`shot at {Target} ({Direction})`)

			return Fire(self, table.unpack(Arguments))
		end).Reference
	end

	do --@ fov circle
		local Circle = Helpers.Drawing("Circle", {
			Visible = States["Silent/FOV/Visible"].Value,
			Radius = States["Silent/FOV/Radius"].Value,
			Thickness = 1,
			NumSides = 64,
			Color = States["Silent/FOV/Visible"].Color.Value,
			Transparency = 1 - States["Silent/FOV/Visible"].Color.Alpha,
			Filled = false,
		}) :: DrawingCircle

		Helpers.Connection(RunService.RenderStepped:Connect(function()
			Circle.Position = UserInputService:GetMouseLocation()
			Circle.Visible = States["Silent/FOV/Visible"].Value
			Circle.Radius = States["Silent/FOV/Radius"].Value
			Circle.Color = States["Silent/FOV/Visible"].Color.Value
			Circle.Transparency = 1 - States["Silent/FOV/Visible"].Color.Alpha
		end))
	end
end
