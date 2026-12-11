local Base = require("@core/Base")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Crosshair",
		Icon = "target",
	})

	local Enabled

	--@ shape
	do
		local Section = Tab:Section({ Name = "Crosshair", Icon = "target", Side = 1 })

		Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			KeybindName = "Crosshair",
			Description = "Draws your own crosshair on the screen.",
			Flag = "Visuals/Crosshair/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Segmented({
			Name = "Position",
			Options = { "Center", "Mouse" },
			Default = "Center",
			Tooltip = "Screen centre or your mouse.",
			Flag = "Visuals/Crosshair/Position",
		})
		Settings:Toggle({ Name = "Hide Game Crosshair", Default = true, Tooltip = "Hides the game's own crosshair while yours is on.", Flag = "Visuals/Crosshair/HideGame" })
		Settings:Toggle({ Name = "Outline", Default = true, Tooltip = "A dark border for any background.", Flag = "Visuals/Crosshair/Outline" })
		Settings:Toggle({ Name = "Rainbow", Default = false, Tooltip = "Cycles colors instead of the swatch.", Flag = "Visuals/Crosshair/Rainbow" })

		local Style = Section:Segmented({
			Name = "Style",
			Options = { "Cross", "Star", "Triangle", "Circle" },
			Default = "Cross",
			Tooltip = "The shape of the crosshair.",
			Flag = "Visuals/Crosshair/Style",
			DependsOn = Enabled,
		})
		Section:Slider({ Name = "Length", Min = 2, Max = 40, Default = 8, Suffix = "px", Tooltip = "How long each line is.", Flag = "Visuals/Crosshair/Length", DependsOn = Enabled })
		Section:Slider({ Name = "Gap", Min = 0, Max = 40, Default = 4, Suffix = "px", Tooltip = "Space between the centre and the lines.", Flag = "Visuals/Crosshair/Gap", DependsOn = Enabled })
		Section:Slider({ Name = "Thickness", Min = 1, Max = 6, Default = 2, Suffix = "px", Tooltip = "How thick the lines are.", Flag = "Visuals/Crosshair/Thickness", DependsOn = Enabled })
		Section:Toggle({ Name = "Center Dot", Default = true, Tooltip = "A dot in the middle.", Flag = "Visuals/Crosshair/Dot", DependsOn = Enabled })
		Section:Toggle({ Name = "T Style", Default = false, Tooltip = "Leaves out the top line.", Flag = "Visuals/Crosshair/TStyle", DependsOn = Style, DependsValue = "Cross" })
	end

	--@ motion
	do
		local Section = Tab:Section({ Name = "Motion", Icon = "reset", Side = 2, Collapsible = true })

		local Rotation = Section:Dropdown({
			Name = "Rotation",
			Options = { "Off", "Constant", "On Shoot", "Swing" },
			Default = "Off",
			Multi = false,
			Tooltip = "Spins all the time, while you shoot, or swings back and forth.",
			Flag = "Visuals/Crosshair/Rotation",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "Rotation Speed",
			Min = 10,
			Max = 720,
			Default = 120,
			Suffix = "°/s",
			Tooltip = "How fast it turns.",
			Flag = "Visuals/Crosshair/Speed",
			DependsOn = Rotation,
			DependsValue = { "Constant", "On Shoot", "Swing" },
		})
		Section:Toggle({ Name = "Pulse", Default = false, Tooltip = "The gap breathes in and out.", Flag = "Visuals/Crosshair/Pulse", DependsOn = Enabled })

		Section:Divider({ Text = "Dynamic", DependsOn = Enabled })
		Section:Toggle({ Name = "Follow Spread", Default = true, Description = "The gap grows with your gun's real spread.", Flag = "Visuals/Crosshair/Spread", DependsOn = Enabled })
		Section:Toggle({ Name = "Expand When Moving", Default = false, Tooltip = "The gap opens while you walk or run.", Flag = "Visuals/Crosshair/Moving", DependsOn = Enabled })
		Section:Toggle({ Name = "Kick When Firing", Default = true, Tooltip = "Opens up for a moment while you shoot.", Flag = "Visuals/Crosshair/Kick", DependsOn = Enabled })
	end

	--@ hit effects
	do
		local Section = Tab:Section({ Name = "Hit Effects", Icon = "check", Side = 2, Collapsible = true })

		local Marker = Section:Toggle({
			Name = "Hit Marker",
			Default = true,
			Color = Color3.fromRGB(255, 70, 70),
			Description = "Four small marks fly out when a bullet hits someone.",
			Flag = "Visuals/Crosshair/HitMarker",
			DependsOn = Enabled,
		})
		Section:Toggle({ Name = "Flash On Hit", Default = true, Tooltip = "The crosshair takes the hit color for a moment.", Flag = "Visuals/Crosshair/Flash", DependsOn = Marker })
		Section:Slider({
			Name = "Duration",
			Min = 0.1,
			Max = 1,
			Default = 0.35,
			Decimals = 2,
			Suffix = "s",
			Tooltip = "How long the hit effects last.",
			Flag = "Visuals/Crosshair/HitTime",
			DependsOn = Marker,
		})
	end
end
