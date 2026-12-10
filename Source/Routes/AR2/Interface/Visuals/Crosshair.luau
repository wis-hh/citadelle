local Base = require("@core/Base")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Crosshair",
		Icon = "target",
	})

	local Main = Tab:Section({ Name = "Crosshair", Side = 1 })

	local Enabled = Main:Toggle({
		Name = "Enabled",
		Default = false,
		Color = Color3.fromRGB(255, 255, 255),
		Description = "Draws your own crosshair on the screen.",
		Flag = "Visuals/Crosshair/Enabled",
	})

	local Style = Main:Segmented({
		Name = "Style",
		Options = { "Cross", "Star", "Triangle", "Circle" },
		Default = "Cross",
		Flag = "Visuals/Crosshair/Style",
		DependsOn = Enabled,
	})

	Main:Segmented({
		Name = "Position",
		Options = { "Center", "Mouse" },
		Default = "Center",
		Flag = "Visuals/Crosshair/Position",
		DependsOn = Enabled,
	})

	Main:Divider({ Text = "Shape", DependsOn = Enabled })

	local Row = Main:Row()
	Row:Slider({ Name = "Length", Min = 2, Max = 40, Default = 8, Suffix = "px", Flag = "Visuals/Crosshair/Length", DependsOn = Enabled })
	Row:Slider({ Name = "Gap", Min = 0, Max = 40, Default = 4, Suffix = "px", Flag = "Visuals/Crosshair/Gap", DependsOn = Enabled })
	Main:Slider({ Name = "Thickness", Min = 1, Max = 6, Default = 2, Suffix = "px", Flag = "Visuals/Crosshair/Thickness", DependsOn = Enabled })

	Main:Toggle({ Name = "Center Dot", Default = true, Flag = "Visuals/Crosshair/Dot", DependsOn = Enabled })
	Main:Toggle({ Name = "Outline", Default = true, Description = "A dark border so it stays visible on any background.", Flag = "Visuals/Crosshair/Outline", DependsOn = Enabled })
	Main:Toggle({ Name = "T Style", Default = false, Description = "Leaves out the top line.", Flag = "Visuals/Crosshair/TStyle", DependsOn = Style, DependsValue = "Cross" })
	Main:Toggle({ Name = "Rainbow", Default = false, Description = "Cycles through colors instead of the color above.", Flag = "Visuals/Crosshair/Rainbow", DependsOn = Enabled })

	local Motion = Tab:Section({ Name = "Motion", Side = 2 })

	local Rotation = Motion:Dropdown({
		Name = "Rotation",
		Options = { "Off", "Constant", "On Shoot", "Swing" },
		Default = "Off",
		Multi = false,
		Flag = "Visuals/Crosshair/Rotation",
		DependsOn = Enabled,
	})
	Motion:Slider({ Name = "Rotation Speed", Min = 10, Max = 720, Default = 120, Suffix = "deg/s", Flag = "Visuals/Crosshair/Speed", DependsOn = Enabled })
	Motion:Toggle({ Name = "Pulse", Default = false, Description = "The gap breathes in and out.", Flag = "Visuals/Crosshair/Pulse", DependsOn = Enabled })

	Motion:Divider({ Text = "Dynamic", DependsOn = Enabled })
	Motion:Toggle({ Name = "Follow Spread", Default = true, Description = "The gap grows with the real spread of your gun.", Flag = "Visuals/Crosshair/Spread", DependsOn = Enabled })
	Motion:Toggle({ Name = "Expand When Moving", Default = false, Flag = "Visuals/Crosshair/Moving", DependsOn = Enabled })
	Motion:Toggle({ Name = "Kick When Firing", Default = true, Description = "Opens up for a moment while you shoot.", Flag = "Visuals/Crosshair/Kick", DependsOn = Enabled })

	local Hit = Tab:Section({ Name = "Hit Effects", Side = 2 })
	local Marker = Hit:Toggle({
		Name = "Hit Marker",
		Default = true,
		Color = Color3.fromRGB(255, 70, 70),
		Description = "Four small marks fly out when a bullet hits someone.",
		Flag = "Visuals/Crosshair/HitMarker",
		DependsOn = Enabled,
	})
	Hit:Toggle({ Name = "Flash On Hit", Default = true, Description = "The crosshair takes the hit color for a moment.", Flag = "Visuals/Crosshair/Flash", DependsOn = Marker })
	Hit:Slider({ Name = "Duration", Min = 0.1, Max = 1, Default = 0.35, Decimals = 2, Suffix = "s", Flag = "Visuals/Crosshair/HitTime", DependsOn = Marker })
end
