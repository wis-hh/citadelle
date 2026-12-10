local Base = require("@core/Base")

-- Read by Features/Combat/Aim.luau. Targets are picked with the Selection settings of the Players tab (checks, priority,
-- distance, hit part) and led with its Predict Movement and Bullet Drop settings.
-- Not offered: AR2 has no downed state and no safe zones, and the client is never sent other players' health, so there
-- is nothing honest to read for "Ignore Downed", "Ignore Safe Zones", "Prefer Low Health" or a health readout.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Aim",
		Icon = "target",
	})

	local Camera = Tab:Section({ Name = "Camera Aim", Side = 1 })
	local Enabled = Camera:Toggle({
		Name = "Enabled",
		Default = false,
		Keybind = Enum.UserInputType.MouseButton2,
		KeybindMode = "Hold",
		Description = "Turns your own camera toward the selected target while held. Uses the Selection settings of the Players tab.",
		Flag = "Combat/Aim/Enabled",
	})
	Camera:Slider({ Name = "Smoothness", Min = 1, Max = 100, Default = 20, Suffix = "%", Flag = "Combat/Aim/Smoothness", DependsOn = Enabled })
	Camera:Slider({ Name = "FOV Radius", Min = 10, Max = 800, Default = 120, Suffix = "px", Flag = "Combat/Aim/FOV", DependsOn = Enabled })
	Camera:Toggle({ Name = "Sticky Target", Default = false, Description = "Keeps the same target until the key is released or it is no longer valid.", Flag = "Combat/Aim/Sticky", DependsOn = Enabled })

	local Trigger = Tab:Section({ Name = "Trigger Bot", Side = 2 })
	local Auto = Trigger:Toggle({ Name = "Enabled", Default = false, Description = "Fires when a target is under your crosshair.", Flag = "Combat/Trigger/Enabled" })
	Trigger:Slider({ Name = "Delay", Min = 0, Max = 500, Default = 60, Suffix = "ms", Flag = "Combat/Trigger/Delay", DependsOn = Auto })
	Trigger:Toggle({ Name = "Visible Only", Default = true, Description = "Off: also fires when the target is behind a wall.", Flag = "Combat/Trigger/Visible", DependsOn = Auto })

	local Info = Tab:Section({ Name = "Target Info", Side = 2 })
	local Show = Info:Toggle({ Name = "Show Target Info", Default = false, Description = "The name and distance of the current target, under the crosshair.", Flag = "Combat/Info/Enabled" })
	Info:Toggle({ Name = "Distance", Default = true, Flag = "Combat/Info/Distance", DependsOn = Show })

	local Indicators = Tab:Section({ Name = "Indicators", Side = 1 })
	Indicators:Toggle({ Name = "Highlight Target", Default = false, Color = Color3.fromRGB(255, 80, 80), Description = "Outlines the selected target.", Flag = "Combat/Aim/Highlight" })
	Indicators:Toggle({ Name = "Show Prediction Point", Default = false, Color = Color3.fromRGB(80, 200, 255), Description = "Marks where shots are aimed after prediction.", Flag = "Combat/Aim/PredictionPoint" })
end
