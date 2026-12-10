local Base = require("@core/Base")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Players",
		Icon = "target",
	})

	--@ silent aim
	do
		local Section = Tab:Section({ Name = "Silent Aim", Side = 1, Collapsible = true })

		local Toggle = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.UserInputType.MouseButton2,
			KeybindMode = "Hold",
			Description = "Redirects your shots to the selected target while held.",
			Flag = "Combat/Silent/Enabled",
		})

		local Settings = Toggle:Settings()
		Settings:Slider({
			Name = "FOV Radius",
			Min = 10,
			Max = 800,
			Default = 150,
			Suffix = "px",
			Flag = "Combat/Silent/FOV/Radius",
		})

		Settings:Toggle({
			Name = "Use FOV",
			Default = true,
			Flag = "Combat/Silent/FOV/Enabled",
		})

		Settings:Toggle({
			Name = "Show FOV",
			Default = true,
			Color = Color3.fromRGB(255, 255, 255),
			ColorAlpha = 0,
			Flag = "Combat/Silent/FOV/Visible",
		})

		Settings:Toggle({
			Name = "Target Line",
			Default = false,
			Description = "Draws a line to the selected target while silent aim is held.",
			Color = Color3.fromRGB(255, 255, 255),
			ColorAlpha = 0,
			Flag = "Combat/Silent/Line/Visible",
		})

		Settings:Segmented({
			Name = "Line From",
			Options = { "Bottom", "Center", "Mouse" },
			Default = "Bottom",
			Flag = "Combat/Silent/Line/Origin",
		})

		Settings:Segmented({
			Name = "Hit Part",
			Options = { "Head", "Torso", "Closest" },
			Default = "Head",
			Flag = "Combat/Silent/Part",
		})

		Settings:Toggle({
			Name = "Predict Movement",
			Default = true,
			Description = "Leads moving targets by how far they move while the bullet is in the air.",
			Flag = "Combat/Silent/Prediction",
		})

		Settings:Toggle({
			Name = "Bullet Drop",
			Default = true,
			Description = "Aims above the target to make up for gravity pulling the bullet down.",
			Flag = "Combat/Silent/Drop",
		})
		Section:Divider({ Text = "Selection" })

		Section:Chips({
			Name = "Checks",
			Options = { "Visible Only", "Team Check", "Include Zombies" },
			Default = { "Visible Only", "Team Check" },
			Multi = true,
			Flag = "Combat/Selection/Checks",
		})

		Section:Dropdown({
			Name = "Priority",
			Options = { "Hit Chance", "Near Crosshair", "Nearest" },
			Default = "Hit Chance",
			Multi = false,
			Flag = "Combat/Selection/Target",
			Tooltip = "How the target is picked when several are in range. Hit Chance: mix of near crosshair and near you, with the hit chance roll. Near Crosshair: closest to your mouse. Nearest: closest to you.",
		})

		-- Only shown while Priority is "Hit Chance"
		Section:RangeSlider({
			Name = "Hit Chance",
			Min = 0,
			Max = 100,
			Default = { 20, 80 },
			Suffix = "",
			Flag = "Combat/Selection/Chance",
			DependsOn = "Combat/Selection/Target",
			DependsValue = "Hit Chance",
		})

		Section:Slider({
			Name = "Distance",
			Min = 50,
			Max = 2000,
			Default = 800,
			Suffix = "m",
			Flag = "Combat/Selection/Distance",
		})
	end

	--@ aimbot
	-- do
	--     local Section = Tab:Section({
	--         Name = "Aimbot",
	--         Side = 2,
	--     })
	-- end

	--@ tracers
	do
		local Tracers = Tab:Section({
			Name = "Bullet Tracers",
			Side = 1,
			Collapsible = true,
		})

		local Enabled = Tracers:Toggle({
			Name = "Enabled",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Description = "Creates a beam from your gun to where each bullet lands.",
			Flag = "Combat/Tracers/Enabled",
		})

		local Extra = Enabled:Settings()
		Extra:Slider({ Name = "Thickness", Min = 1, Max = 5, Default = 2, Suffix = "px", Flag = "Combat/Tracers/Thickness" })
		Extra:Toggle({
			Name = "Hit Color",
			Default = false,
			Color = Color3.fromRGB(255, 70, 70),
			Description = "Shots that hit someone use this color instead.",
			Flag = "Combat/Tracers/HitColor",
		})
		Extra:Toggle({
			Name = "Impact Marker",
			Default = false,
			Description = "Marks the spot where the bullet landed.",
			Flag = "Combat/Tracers/Impact",
		})
		Extra:Slider({ Name = "Marker Size", Min = 2, Max = 20, Default = 6, Suffix = "px", Flag = "Combat/Tracers/ImpactSize" })

		Tracers:Divider({ Text = "Style", DependsOn = Enabled })

		-- Solid: one plain line. Beam: a glowing streak that fades toward the gun. Lightning: a crackling picture.
		-- Dashed: a line of dashes that march forward. Comet: a bright head that flies to where the bullet landed.
		local Style = Tracers:Dropdown({
			Name = "Style",
			Options = { "Solid", "Beam", "Lightning", "Dashed", "Comet" },
			Default = "Beam",
			Multi = false,
			Flag = "Combat/Tracers/Style",
			DependsOn = Enabled,
		})

		Tracers:Slider({
			Name = "Speed",
			Min = 50,
			Max = 1500,
			Default = 500,
			Suffix = "studs/s",
			Description = "How fast the comet flies and the dashes march.",
			Flag = "Combat/Tracers/Speed",
			DependsOn = Style,
			DependsValue = "Comet",
		})
		Tracers:Slider({
			Name = "Speed",
			Min = 50,
			Max = 1500,
			Default = 500,
			Suffix = "studs/s",
			Flag = "Combat/Tracers/DashSpeed",
			DependsOn = Style,
			DependsValue = "Dashed",
		})
		Tracers:Toggle({
			Name = "Taper",
			Default = true,
			Description = "The beam gets thinner toward the gun.",
			Flag = "Combat/Tracers/Taper",
			DependsOn = Style,
			DependsValue = "Beam",
		})

		local Row = Tracers:Row()
		Row:Slider({
			Name = "Lifetime",
			Min = 0.1,
			Max = 5,
			Default = 1.5,
			Suffix = "s",
			Flag = "Combat/Tracers/Lifetime",
			DependsOn = Enabled,
		})
		Row:Slider({
			Name = "Fade",
			Min = 0,
			Max = 2,
			Default = 0.5,
			Suffix = "s",
			Flag = "Combat/Tracers/Fade",
			DependsOn = Enabled,
		})
		Tracers:Segmented({
			Name = "Origin",
			Options = { "Gun", "Camera" },
			Default = "Gun",
			Flag = "Combat/Tracers/Origin",
			DependsOn = Enabled,
		})
		Tracers:Toggle({
			Name = "Hit Only",
			Tooltip = "Only draw shots that hit someone.",
			Default = false,
			Flag = "Combat/Tracers/HitOnly",
			DependsOn = Enabled,
		})
	end

	--@ hitbox expander
	do
		local Section = Tab:Section({
			Name = "Hitbox Expander",
			Side = 2,
			Collapsible = true,
		})

		local Toggle = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.KeyCode.H,
			Color = Color3.fromRGB(255, 90, 90),
			ColorAlpha = 0.6,
			Description = "Makes enemy hitboxes bigger so shots land more easily.",
			Flag = "Combat/Hitbox/Enabled",
		})

		local Visuals = Toggle:Settings()
		Visuals:Toggle({ Name = "Visualize", Default = true, Flag = "Combat/Hitbox/Visualize" })
		Visuals:Segmented({
			Name = "Material",
			Options = { "Neon", "Glass", "Flat" },
			Default = "Glass",
			Flag = "Combat/Hitbox/Material",
		})

		Section:Slider({
			Name = "Size Multiplier",
			Min = 0,
			Max = 100,
			Default = 0,
			Suffix = "st",
			Flag = "Combat/Hitbox/Multiplier",
			DependsOn = Toggle,
			Tooltip = "Edge length of the enlarged head in studs. Anything smaller than the real head leaves it alone.",
		})

		Section:Divider({ Text = "Targets", DependsOn = Toggle })

		Section:Chips({
			Name = "Apply To",
			Options = { "Players", "Zombies", "Teammates" },
			Default = { "Players" },
			Multi = true,
			Flag = "Combat/Hitbox/Targets",
			DependsOn = Toggle,
		})

		local Row = Section:Row()
		Row:Slider({
			Name = "Range",
			Min = 50,
			Max = 2000,
			Default = 500,
			Suffix = "m",
			Flag = "Combat/Hitbox/Range",
			DependsOn = Toggle,
		})
		Row:Slider({
			Name = "Update",
			Min = 0,
			Max = 1000,
			Default = 100,
			Suffix = "ms",
			Flag = "Combat/Hitbox/Rate",
			DependsOn = Toggle,
			Tooltip = "How often hitboxes are resized. Higher is lighter on FPS.",
		})
	end

	--@ extra aim options
	do
		local Section = Tab:Section({ Name = "Shot Options", Side = 1, Collapsible = true })
		Section:Toggle({ Name = "Only While Aiming", Default = false, Description = "Silent aim only works while you are zoomed in.", Flag = "Combat/Shots/AimOnly" })
		Section:Slider({ Name = "Minimum Range", Min = 0, Max = 100, Default = 0, Suffix = "studs", Flag = "Combat/Shots/MinRange" })
	end

	--@ visuals of the aim
	do
		local Section = Tab:Section({ Name = "Aim Visuals", Side = 2, Collapsible = true })
		Section:Toggle({ Name = "Hit Notifications", Default = false, Description = "Shows who you hit, the damage, the health they have left out of the maximum and how far away they are.", Flag = "Combat/Visuals/HitNotify" })
	end
end
