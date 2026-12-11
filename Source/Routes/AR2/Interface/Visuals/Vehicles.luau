local Base = require("@core/Base")

-- Read by Features/Visuals/Vehicles.luau. Text size and outline come from the Players tab's Text section.
-- No fuel or health: the game only reads those from the server when you inspect a vehicle, other clients are not told.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Vehicles",
		Icon = "cube",
	})

	--@ esp
	do
		local Section = Tab:Section({ Name = "Vehicle ESP", Icon = "cube", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Vehicle ESP",
			Description = "Draws information over every vehicle in range, cars and boats.",
			Flag = "Visuals/Vehicles/Enabled",
		})

		local Boxes = Section:Toggle({
			Name = "Boxes",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Tooltip = "A box that turns with the vehicle.",
			Flag = "Visuals/Vehicles/Boxes",
			DependsOn = Enabled,
		})
		Boxes:Settings():Segmented({
			Name = "Box Style",
			Options = { "Full", "Corners" },
			Default = "Full",
			Tooltip = "The whole box or its corners.",
			Flag = "Visuals/Vehicles/BoxStyle",
		})

		Section:Toggle({
			Name = "Names",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Tooltip = "The vehicle's name, like Humvee or Speed Boat.",
			Flag = "Visuals/Vehicles/Names",
			DependsOn = Enabled,
		})
		Section:Toggle({ Name = "Distance", Default = false, Tooltip = "Studs from you, under the box.", Flag = "Visuals/Vehicles/Distance", DependsOn = Enabled })
		Section:Toggle({
			Name = "Tracers",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Tooltip = "A line from the bottom of the screen to each vehicle.",
			Flag = "Visuals/Vehicles/Tracers",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Highlight",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Description = "Colors the vehicle through walls. Only the nearest 25 are highlighted: the game draws no more at once.",
			Flag = "Visuals/Vehicles/Highlight",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "Max Distance",
			Min = 100,
			Max = 5000,
			Default = 2000,
			Suffix = " studs",
			Tooltip = "Vehicles farther than this are not drawn.",
			Flag = "Visuals/Vehicles/MaxDistance",
			DependsOn = Enabled,
		})
	end
end
