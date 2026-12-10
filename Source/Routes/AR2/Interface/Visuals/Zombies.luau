local Base = require("@core/Base")

-- read by Features/Visuals/Zombies.luau. Text size and outline come from the player ESP's Text section.
-- There is no health bar: zombies have no Humanoid (they animate through an AnimationController) and the game
-- sends no zombie health to clients.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Zombies",
		Icon = "smile",
	})

	local Esp = Tab:Section({ Name = "Zombie ESP", Side = 1 })
	local Enabled = Esp:Toggle({ Name = "Enabled", Default = false, Description = "Draws information over zombies.", Flag = "Visuals/Zombies/Enabled" })

	local Boxes = Esp:Toggle({ Name = "Boxes", Default = false, Color = Color3.fromRGB(255, 170, 60), Description = "Fitted to the body from every angle.", Flag = "Visuals/Zombies/Boxes", DependsOn = Enabled })
	Esp:Segmented({ Name = "Box Style", Options = { "Full", "Corners" }, Default = "Full", Flag = "Visuals/Zombies/BoxStyle", DependsOn = Boxes })
	Esp:Toggle({ Name = "Names", Default = false, Color = Color3.fromRGB(255, 170, 60), Flag = "Visuals/Zombies/Names", DependsOn = Enabled, Tooltip = "The name the game gives a zombie once you inspect it, \"Infected\" before that." })
	Esp:Toggle({ Name = "Skeleton", Default = false, Color = Color3.fromRGB(255, 170, 60), Flag = "Visuals/Zombies/Skeleton", DependsOn = Enabled })
	Esp:Toggle({ Name = "Distance", Default = false, Flag = "Visuals/Zombies/Distance", DependsOn = Enabled })
	Esp:Toggle({ Name = "Type", Default = false, Description = "Shows what kind of zombie it is.", Flag = "Visuals/Zombies/Type", DependsOn = Enabled, Tooltip = "The zombie's config name, with its Rare, Special, Legacy or Event tag and whether it is buried." })

	local Limits = Tab:Section({ Name = "Limits", Side = 2 })
	Limits:Slider({ Name = "Max Distance", Min = 50, Max = 1500, Default = 300, Suffix = "studs", Flag = "Visuals/Zombies/MaxDistance" })
	Limits:Slider({ Name = "Max Drawn", Min = 5, Max = 100, Default = 30, Flag = "Visuals/Zombies/MaxCount", Tooltip = "Only the nearest ones are drawn and highlighted." })

	local Chams = Tab:Section({ Name = "Chams", Side = 1 })
	Chams:Toggle({ Name = "Highlight", Default = false, Color = Color3.fromRGB(255, 170, 60), Description = "Colors zombies through walls.", Flag = "Visuals/Zombies/Highlight" })

	local Alerts = Tab:Section({ Name = "Alerts", Side = 2 })
	local Horde = Alerts:Toggle({ Name = "Horde Warning", Default = false, Description = "Warns when many zombies are close together.", Flag = "Visuals/Zombies/Horde", Tooltip = "Labels each group in range and notifies you when one appears." })
	Alerts:Slider({ Name = "Horde Size", Min = 3, Max = 30, Default = 8, Flag = "Visuals/Zombies/HordeSize", DependsOn = Horde })
	Alerts:Toggle({ Name = "Special Zombie Alert", Default = false, Description = "Notifies you when an unusual zombie is nearby.", Flag = "Visuals/Zombies/Special", Tooltip = "Zombies the game tags Rare, Special, Legacy or Event, once each when they come within Max Distance." })
end
