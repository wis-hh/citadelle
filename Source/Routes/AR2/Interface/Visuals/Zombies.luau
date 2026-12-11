local Base = require("@core/Base")

-- Read by Features/Visuals/Zombies.luau. Text size and outline come from the Players tab's Text section.
-- No health bar: zombies have no Humanoid (they animate through an AnimationController) and the game sends no zombie
-- health to clients.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Zombies",
		Icon = "smile",
	})

	--@ esp
	do
		local Section = Tab:Section({ Name = "Zombie ESP", Icon = "smile", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Zombie ESP",
			Description = "Draws information over zombies.",
			Flag = "Visuals/Zombies/Enabled",
		})

		local Boxes = Section:Toggle({
			Name = "Boxes",
			Default = false,
			Color = Color3.fromRGB(255, 170, 60),
			Tooltip = "A box fitted to the body from every angle.",
			Flag = "Visuals/Zombies/Boxes",
			DependsOn = Enabled,
		})
		Boxes:Settings():Segmented({
			Name = "Box Style",
			Options = { "Full", "Corners" },
			Default = "Full",
			Tooltip = "The whole box or its corners.",
			Flag = "Visuals/Zombies/BoxStyle",
		})

		Section:Toggle({
			Name = "Names",
			Default = false,
			Color = Color3.fromRGB(255, 170, 60),
			Tooltip = "The name you learn by inspecting a zombie, \"Infected\" before that.",
			Flag = "Visuals/Zombies/Names",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Skeleton",
			Default = false,
			Color = Color3.fromRGB(255, 170, 60),
			Tooltip = "Lines through the joints.",
			Flag = "Visuals/Zombies/Skeleton",
			DependsOn = Enabled,
		})
		Section:Toggle({ Name = "Distance", Default = false, Tooltip = "Studs from you, under the box.", Flag = "Visuals/Zombies/Distance", DependsOn = Enabled })
		Section:Toggle({
			Name = "Type",
			Default = false,
			Description = "What kind of zombie it is, its Rare, Special, Legacy or Event tag, and whether it is buried.",
			Flag = "Visuals/Zombies/Type",
			DependsOn = Enabled,
		})
	end

	--@ chams
	do
		local Section = Tab:Section({ Name = "Chams", Icon = "cube", Side = 1 })
		Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Zombie Chams",
			Color = Color3.fromRGB(255, 170, 60),
			Description = "Colors zombies through walls.",
			Flag = "Visuals/Zombies/Highlight",
		})
	end

	--@ limits, for the ESP, chams and alerts
	do
		local Section = Tab:Section({ Name = "Limits", Icon = "layout", Side = 2, Description = "For the ESP, chams and alerts" })
		Section:Slider({
			Name = "Max Distance",
			Min = 50,
			Max = 1500,
			Default = 300,
			Suffix = "st",
			Tooltip = "Zombies further away are ignored.",
			Flag = "Visuals/Zombies/MaxDistance",
		})
		Section:Slider({
			Name = "Max Drawn",
			Min = 5,
			Max = 100,
			Default = 30,
			Tooltip = "Only the nearest ones are drawn and highlighted.",
			Flag = "Visuals/Zombies/MaxCount",
		})
	end

	--@ alerts
	do
		local Section = Tab:Section({ Name = "Alerts", Icon = "bomb", Side = 2 })

		local Horde = Section:Toggle({
			Name = "Horde Warning",
			Default = false,
			Description = "Labels groups of zombies and notifies you when one appears.",
			Flag = "Visuals/Zombies/Horde",
		})
		Horde:Settings():Slider({
			Name = "Horde Size",
			Min = 3,
			Max = 30,
			Default = 8,
			Tooltip = "How many zombies close together count as a horde.",
			Flag = "Visuals/Zombies/HordeSize",
		})
		Section:Toggle({
			Name = "Special Zombie Alert",
			Default = false,
			Description = "Notifies you when a Rare, Special, Legacy or Event zombie comes within Max Distance.",
			Flag = "Visuals/Zombies/Special",
		})
	end
end
