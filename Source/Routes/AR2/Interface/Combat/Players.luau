local Base = require("@routes/Base")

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
			Flag = "Silent/Enabled",
		})

		local Settings = Toggle:Settings()
		Settings:Slider({
			Name = "FOV Radius",
			Min = 10,
			Max = 800,
			Default = 150,
			Suffix = "px",
			Flag = "Silent/FOV/Radius",
		})

		Settings:Toggle({
			Name = "Use FOV",
			Default = true,
			Flag = "Silent/FOV/Enabled",
		})

		Settings:Toggle({
			Name = "Show FOV",
			Default = true,
			Color = Color3.fromRGB(255, 255, 255),
			ColorAlpha = 0,
			Flag = "Silent/FOV/Visible",
		})

		Settings:Segmented({
			Name = "Hit Part",
			Options = { "Head", "Torso", "Closest" },
			Default = "Head",
			Flag = "Silent/Part",
		})
		Section:Divider({ Text = "Selection" })

		Section:Chips({
			Name = "Checks",
			Options = { "Visible Only", "Team Check", "Include Zombies" },
			Default = { "Visible Only", "Team Check" },
			Multi = true,
			Flag = "Selection/Checks",
		})

		Section:Dropdown({
			Name = "Priority",
			Options = { "Hit Chance", "Highest Damage", "Near Crosshair" },
			Default = "Hit Chance",
			Multi = false,
			Flag = "Selection/Target",
			Tooltip = "How the target is picked when several players are in range.",
		})

		-- Only shown while Priority is "Hit Chance"
		Section:RangeSlider({
			Name = "Hit Chance",
			Min = 0,
			Max = 100,
			Default = { 20, 80 },
			Suffix = "",
			Flag = "Selection/Chance",
			DependsOn = "Selection/Target",
			DependsValue = "Hit Chance",
		})

		Section:Slider({
			Name = "Distance",
			Min = 50,
			Max = 2000,
			Default = 800,
			Suffix = "m",
			Flag = "Selection/Distance",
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
			Flag = "Tracers/Enabled",
		})

		local Extra = Enabled:Settings()
		Extra:Slider({ Name = "Thickness", Min = 1, Max = 5, Default = 2, Suffix = "s" })
		Extra:Dropdown({ Name = "Style", Options = { "Solid", "Beam", "Lightning" }, Default = "Beam" })

		Tracers:Divider({ Text = "Style", DependsOn = Enabled })

		local Row = Tracers:Row()
		Row:Slider({ Name = "Lifetime", Min = 0.1, Max = 5, Default = 1.5, Suffix = "s", DependsOn = Enabled })
		Row:Slider({ Name = "Fade", Min = 0, Max = 2, Default = 0.5, Suffix = "s", DependsOn = Enabled })
		Tracers:Segmented({ Name = "Origin", Options = { "Gun", "Camera" }, Default = "Gun", DependsOn = Enabled })
		Tracers:Toggle({ Name = "Hit Only", Tooltip = "Only draw shots that hit someone.", DependsOn = Enabled })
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
			Flag = "Hitbox/Enabled",
		})

		local Visuals = Toggle:Settings()
		Visuals:Toggle({ Name = "Visualize", Default = true, Flag = "Hitbox/Visualize" })
		Visuals:Segmented({
			Name = "Material",
			Options = { "Neon", "Glass", "Flat" },
			Default = "Glass",
			Flag = "Hitbox/Material",
		})

		Section:Slider({
			Name = "Size Multiplier",
			Min = 0,
			Max = 100,
			Default = 0,
			Suffix = "st",
			Flag = "Hitbox/Multiplier",
			DependsOn = Toggle,
		})

		Section:Divider({ Text = "Targets", DependsOn = Toggle })

		Section:Chips({
			Name = "Apply To",
			Options = { "Players", "Zombies", "Teammates" },
			Default = { "Players" },
			Multi = true,
			Flag = "Hitbox/Targets",
			DependsOn = Toggle,
		})

		local Row = Section:Row()
		Row:Slider({
			Name = "Range",
			Min = 50,
			Max = 2000,
			Default = 500,
			Suffix = "m",
			Flag = "Hitbox/Range",
			DependsOn = Toggle,
		})
		Row:Slider({
			Name = "Update",
			Min = 0,
			Max = 1000,
			Default = 100,
			Suffix = "ms",
			Flag = "Hitbox/Rate",
			DependsOn = Toggle,
			Tooltip = "How often hitboxes are resized. Higher is lighter on FPS.",
		})
	end
end
