local Base = require("@core/Base")

-- Everything that picks or hits a target, in one tab. Each feature is one toggle and its tuning sits behind the
-- toggle's cog, so the tab reads as a list of features. The Selection section is shared by silent aim, camera aim,
-- the trigger bot, melee and grenades.
-- Not offered: AR2 has no downed state and no safe zones, and the client is never sent other players' health.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Aim",
		Icon = "target",
	})

	--@ silent aim
	do
		local Section = Tab:Section({ Name = "Silent Aim", Icon = "target", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.UserInputType.MouseButton2,
			KeybindMode = "Hold",
			KeybindName = "Silent Aim",
			Description = "Redirects your shots to the selected target while held.",
			Flag = "Combat/Silent/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Segmented({
			Name = "Hit Part",
			Options = { "Head", "Torso", "Closest" },
			Default = "Head",
			Tooltip = "Which part of the target shots go to.",
			Flag = "Combat/Silent/Part",
		})
		Settings:Toggle({ Name = "Predict Movement", Default = true, Tooltip = "Leads moving targets.", Flag = "Combat/Silent/Prediction" })
		Settings:Toggle({ Name = "Bullet Drop", Default = true, Tooltip = "Aims above for gravity.", Flag = "Combat/Silent/Drop" })
		Settings:Toggle({ Name = "Only While Aiming", Default = false, Tooltip = "Only while you aim or are scoped in.", Flag = "Combat/Shots/AimOnly" })
		Settings:Slider({
			Name = "Minimum Range",
			Min = 0,
			Max = 100,
			Default = 0,
			Suffix = "st",
			Tooltip = "Closer targets are shot where you aim.",
			Flag = "Combat/Shots/MinRange",
		})

		local Fov = Section:Toggle({
			Name = "Use FOV",
			Default = true,
			Tooltip = "Only targets inside a circle around your mouse.",
			Flag = "Combat/Silent/FOV/Enabled",
			DependsOn = Enabled,
		})
		Fov:Settings():Toggle({
			Name = "Show Circle",
			Default = true,
			Color = Color3.fromRGB(255, 255, 255),
			ColorAlpha = 0,
			Tooltip = "Draws the FOV circle.",
			Flag = "Combat/Silent/FOV/Visible",
		})
		Section:Slider({
			Name = "FOV Radius",
			Min = 10,
			Max = 800,
			Default = 150,
			Suffix = "px",
			Tooltip = "Size of the circle on screen.",
			Flag = "Combat/Silent/FOV/Radius",
			DependsOn = Fov,
		})

		local Line = Section:Toggle({
			Name = "Target Line",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			ColorAlpha = 0,
			Description = "Draws a line to the target while silent aim is held.",
			Flag = "Combat/Silent/Line/Visible",
			DependsOn = Enabled,
		})
		Section:Segmented({
			Name = "Line From",
			Options = { "Bottom", "Center", "Mouse" },
			Default = "Bottom",
			Tooltip = "Where on screen the line starts.",
			Flag = "Combat/Silent/Line/Origin",
			DependsOn = Line,
		})
	end

	--@ camera aim
	do
		local Section = Tab:Section({ Name = "Camera Aim", Icon = "robot", Side = 1, Collapsible = true })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.UserInputType.MouseButton2,
			KeybindMode = "Hold",
			KeybindName = "Camera Aim",
			Description = "Turns your camera toward the selected target while held.",
			Flag = "Combat/Aim/Enabled",
		})
		Section:Slider({
			Name = "Smoothness",
			Min = 1,
			Max = 100,
			Default = 20,
			Suffix = "%",
			Tooltip = "Higher turns slower and looks more natural, 1% snaps.",
			Flag = "Combat/Aim/Smoothness",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "FOV",
			Min = 10,
			Max = 800,
			Default = 120,
			Suffix = "px",
			Tooltip = "Only targets this close to your mouse are picked.",
			Flag = "Combat/Aim/FOV",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Sticky Target",
			Default = false,
			Tooltip = "Keeps one target until you let go or it is no longer valid.",
			Flag = "Combat/Aim/Sticky",
			DependsOn = Enabled,
		})
	end

	--@ trigger bot
	do
		local Section = Tab:Section({ Name = "Trigger Bot", Icon = "bullet", Side = 1, Collapsible = true })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Trigger Bot",
			Description = "Fires when a target is under your crosshair.",
			Flag = "Combat/Trigger/Enabled",
		})
		Section:Slider({
			Name = "Delay",
			Min = 0,
			Max = 500,
			Default = 60,
			Suffix = "ms",
			Tooltip = "How long the target must stay under the crosshair first.",
			Flag = "Combat/Trigger/Delay",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Visible Only",
			Default = true,
			Tooltip = "Off: also fires when the target is behind a wall.",
			Flag = "Combat/Trigger/Visible",
			DependsOn = Enabled,
		})
	end

	--@ autoshoot
	do
		local Section = Tab:Section({ Name = "Autoshoot", Icon = "bullet", Side = 1, Collapsible = true })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = false,
			KeybindName = "Autoshoot",
			Description = "Fires by itself whenever a target is inside the circle, even if your crosshair is off it.",
			Flag = "Combat/Auto/Enabled",
		})
		Section:Slider({
			Name = "Delay",
			Min = 0,
			Max = 500,
			Default = 40,
			Suffix = "ms",
			Tooltip = "How long a target must stay in the circle before it fires.",
			Flag = "Combat/Auto/Delay",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "Circle Size",
			Min = 10,
			Max = 600,
			Default = 150,
			Suffix = "px",
			Tooltip = "Only targets this close to your mouse count. Range, checks and priority come from Selection.",
			Flag = "Combat/Auto/FOV",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Needs Aim",
			Default = true,
			Tooltip = "Only fires while silent aim or camera aim is active (their keys held). Off: fires wherever you are looking.",
			Flag = "Combat/Auto/NeedsAim",
			DependsOn = Enabled,
		})
	end

	--@ selection, shared by every aim feature
	do
		local Section = Tab:Section({ Name = "Selection", Icon = "search", Side = 2, Description = "Used by every aim, melee and grenade feature" })

		Section:Chips({
			Name = "Checks",
			Options = { "Visible Only", "Team Check", "Include Zombies" },
			Default = { "Visible Only", "Team Check" },
			Multi = true,
			Flag = "Combat/Selection/Checks",
			Tooltip = "Visible Only skips targets behind walls, Team Check skips your squad, Include Zombies also targets zombies.",
		})

		local Priority = Section:Dropdown({
			Name = "Priority",
			Options = { "Hit Chance", "Near Crosshair", "Nearest" },
			Default = "Hit Chance",
			Multi = false,
			Description = "Hit Chance mixes near crosshair and near you with a chance roll. Near Crosshair is closest to your mouse, Nearest is closest to you.",
			Flag = "Combat/Selection/Target",
		})
		Section:RangeSlider({
			Name = "Hit Chance",
			Min = 0,
			Max = 100,
			Default = { 20, 80 },
			Suffix = "%",
			Description = "Each shot's chance to be redirected is picked between these two.",
			Flag = "Combat/Selection/Chance",
			DependsOn = Priority,
			DependsValue = "Hit Chance",
		})
		Section:Slider({
			Name = "Max Distance",
			Min = 50,
			Max = 2000,
			Default = 800,
			Suffix = "st",
			Tooltip = "Targets further away are ignored.",
			Flag = "Combat/Selection/Distance",
		})
	end

	--@ hitbox expander
	do
		local Section = Tab:Section({ Name = "Hitbox Expander", Icon = "cube", Side = 2, Collapsible = true })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.KeyCode.H,
			KeybindName = "Hitbox Expander",
			Color = Color3.fromRGB(255, 90, 90),
			ColorAlpha = 0.6,
			Description = "Makes enemy heads bigger so shots land more easily.",
			Flag = "Combat/Hitbox/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Toggle({ Name = "Visualize", Default = true, Tooltip = "Shows the enlarged heads.", Flag = "Combat/Hitbox/Visualize" })
		Settings:Segmented({
			Name = "Material",
			Options = { "Neon", "Glass", "Flat" },
			Default = "Glass",
			Tooltip = "How the shown heads look.",
			Flag = "Combat/Hitbox/Material",
			DependsOn = "Combat/Hitbox/Visualize",
		})
		Settings:Slider({
			Name = "Update Every",
			Min = 0,
			Max = 1000,
			Default = 100,
			Suffix = "ms",
			Tooltip = "Higher is lighter on FPS.",
			Flag = "Combat/Hitbox/Rate",
		})

		Section:Slider({
			Name = "Head Size",
			Min = 0,
			Max = 100,
			Default = 0,
			Suffix = "st",
			Description = "Edge length of the enlarged head. Anything smaller than the real head leaves it alone.",
			Flag = "Combat/Hitbox/Multiplier",
			DependsOn = Enabled,
		})
		Section:Chips({
			Name = "Apply To",
			Options = { "Players", "Zombies", "Teammates" },
			Default = { "Players" },
			Multi = true,
			Flag = "Combat/Hitbox/Targets",
			DependsOn = Enabled,
			Tooltip = "Whose heads are enlarged.",
		})
		Section:Slider({
			Name = "Range",
			Min = 50,
			Max = 2000,
			Default = 500,
			Suffix = "st",
			Tooltip = "Only heads this close are enlarged.",
			Flag = "Combat/Hitbox/Range",
			DependsOn = Enabled,
		})
	end

	--@ indicators
	do
		local Section = Tab:Section({ Name = "Indicators", Icon = "layout", Side = 2, Collapsible = true })

		Section:Toggle({
			Name = "Highlight Target",
			Default = false,
			Color = Color3.fromRGB(255, 80, 80),
			Description = "Outlines the selected target.",
			Flag = "Combat/Aim/Highlight",
		})
		Section:Toggle({
			Name = "Prediction Point",
			Default = false,
			Color = Color3.fromRGB(80, 200, 255),
			Description = "Marks where shots are aimed after prediction.",
			Flag = "Combat/Aim/PredictionPoint",
		})

		local Info = Section:Toggle({
			Name = "Target Info",
			Default = false,
			Description = "The current target's name under the crosshair.",
			Flag = "Combat/Info/Enabled",
		})
		Info:Settings():Toggle({ Name = "Show Distance", Default = true, Tooltip = "Adds the distance in studs.", Flag = "Combat/Info/Distance" })
	end
end
