local Base = require("@core/Base")

-- What your shots look like after they are fired: tracers and hit notifications.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Shots",
		Icon = "bullet",
	})

	--@ tracers
	do
		local Section = Tab:Section({ Name = "Bullet Tracers", Icon = "bullet", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			KeybindName = "Bullet Tracers",
			Description = "A beam from your gun to where each bullet lands.",
			Flag = "Combat/Tracers/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Segmented({ Name = "Origin", Options = { "Gun", "Camera" }, Default = "Gun", Tooltip = "Where the tracer starts.", Flag = "Combat/Tracers/Origin" })
		Settings:Toggle({ Name = "Hit Only", Default = false, Tooltip = "Only shots that hit someone.", Flag = "Combat/Tracers/HitOnly" })
		Settings:Toggle({ Name = "Hit Color", Default = false, Color = Color3.fromRGB(255, 70, 70), Tooltip = "Hits use this color instead.", Flag = "Combat/Tracers/HitColor" })

		local Style = Section:Dropdown({
			Name = "Style",
			Options = { "Solid", "Beam", "Lightning", "Dashed", "Comet" },
			Default = "Beam",
			Multi = false,
			Tooltip = "Solid line, glowing beam, crackling lightning, marching dashes or a flying comet.",
			Flag = "Combat/Tracers/Style",
			DependsOn = Enabled,
		})
		Section:Toggle({ Name = "Taper", Default = true, Tooltip = "The beam gets thinner toward the gun.", Flag = "Combat/Tracers/Taper", DependsOn = Style, DependsValue = "Beam" })
		Section:Slider({
			Name = "Comet Speed",
			Min = 50,
			Max = 1500,
			Default = 500,
			Suffix = " st/s",
			Tooltip = "How fast the comet flies.",
			Flag = "Combat/Tracers/Speed",
			DependsOn = Style,
			DependsValue = "Comet",
		})
		Section:Slider({
			Name = "Dash Speed",
			Min = 50,
			Max = 1500,
			Default = 500,
			Suffix = " st/s",
			Tooltip = "How fast the dashes march.",
			Flag = "Combat/Tracers/DashSpeed",
			DependsOn = Style,
			DependsValue = "Dashed",
		})
		Section:Slider({ Name = "Thickness", Min = 1, Max = 5, Default = 2, Suffix = "px", Tooltip = "How thick the tracer is.", Flag = "Combat/Tracers/Thickness", DependsOn = Enabled })
		Section:Slider({
			Name = "Lifetime",
			Min = 0.1,
			Max = 5,
			Default = 1.5,
			Decimals = 1,
			Suffix = "s",
			Tooltip = "How long a tracer stays.",
			Flag = "Combat/Tracers/Lifetime",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "Fade",
			Min = 0,
			Max = 2,
			Default = 0.5,
			Decimals = 1,
			Suffix = "s",
			Tooltip = "How long it takes to fade out at the end.",
			Flag = "Combat/Tracers/Fade",
			DependsOn = Enabled,
		})

		local Impact = Section:Toggle({ Name = "Impact Marker", Default = false, Tooltip = "Marks the spot where the bullet landed.", Flag = "Combat/Tracers/Impact", DependsOn = Enabled })
		Section:Slider({ Name = "Marker Size", Min = 2, Max = 20, Default = 6, Suffix = "px", Tooltip = "Size of the impact mark.", Flag = "Combat/Tracers/ImpactSize", DependsOn = Impact })
	end

	--@ hit notifications
	do
		local Section = Tab:Section({ Name = "Notifications", Icon = "check", Side = 2 })
		Section:Toggle({
			Name = "Hit Notifications",
			Default = false,
			Description = "Who you hit, the damage, their estimated health left and the distance.",
			Flag = "Combat/Visuals/HitNotify",
		})
		Section:Toggle({
			Name = "Rejected Shots",
			Default = true,
			Description = "Tells you when a hit on a player got no answer from the server, so you know it did not count.",
			Flag = "Combat/Visuals/RejectNotify",
		})
	end
end
