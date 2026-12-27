local Base = require("@core/Base")

-- Read by Features/Visuals/World.luau (lighting and the field of view) and Features/Misc/Movement.luau (third person).
-- No weather option: the client has no rain, snow or weather code. No foliage option: the map is built from parts and
-- nothing in the client tells bushes apart from loot, ladders and windows.
-- The vehicle ESP (Features/Visuals/Vehicles.luau) takes its text size and outline from the Players tab's Style box, and
-- has no fuel or health: the game only reads those from the server when you inspect a vehicle. Corpses, deployables and
-- events are read by Features/Visuals/Loot.luau.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "World",
		Icon = "globe",
	})

	--@ vehicle esp
	do
		local Section = Tab:Section({ Name = "Vehicle ESP", Icon = "cube", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Vehicle ESP",
			Tooltip = "Draws information over every vehicle in range, cars and boats.",
			Flag = "Visuals/Vehicles/Enabled",
		})

		local Boxes = Section:Toggle({
			Name = "Boxes",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Tooltip = "A box that turns with the vehicle.",
			Needs = "Draws", Flag = "Visuals/Vehicles/Boxes",
		})
		Boxes:Settings():Segmented({
			Name = "Box Style",
			Options = { "Full", "Corners" },
			Default = "Full",
			Tooltip = "The whole box or its corners.",
			Flag = "Visuals/Vehicles/BoxStyle",
		})
		Boxes:Settings():Toggle({ Name = "Fill", Default = true, Tooltip = "A see-through wash of the box color inside it, deeper towards the feet.", Flag = "Visuals/Vehicles/BoxFill" })

		Section:Toggle({
			Name = "Names",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Tooltip = "The vehicle's name, like Humvee or Speed Boat.",
			Needs = "Draws", Flag = "Visuals/Vehicles/Names",
		})
		Section:Toggle({ Name = "Distance", Default = false, Tooltip = "Studs from you, under the box.", Needs = "Draws", Flag = "Visuals/Vehicles/Distance" })
		Section:Toggle({
			Name = "Tracers",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Tooltip = "A line from the bottom of the screen to each vehicle.",
			Needs = "Draws", Flag = "Visuals/Vehicles/Tracers",
		})
		Section:Toggle({
			Name = "Highlight",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Tooltip = "Colors the vehicle through walls. Only the nearest 25 are highlighted: the game draws no more at once.",
			Flag = "Visuals/Vehicles/Highlight",
		})
		Section:Toggle({
			Name = "On Map",
			Default = false,
			Color = Color3.fromRGB(180, 140, 255),
			Tooltip = "A square on the game's map for every vehicle. Rest the pointer on one for its name.",
			Flag = "Visuals/Vehicles/Map",
		})
		Section:Slider({
			Name = "Max Distance",
			Min = 100,
			Max = 5000,
			Default = 2000,
			Suffix = " studs",
			Tooltip = "Vehicles farther than this are not drawn.",
			Flag = "Visuals/Vehicles/MaxDistance",
		})
	end

	--@ radar, filled in by Features/Visuals/Radar.luau
	do
		local Section = Tab:Section({ Name = "Radar", Icon = "target", Side = 1 })

		Section:Toggle({ Name = "Enabled", Default = false, KeybindName = "Radar", Tooltip = "A small radar of what is around you, turning with your view. Drag it while the menu is open.", Flag = "Visuals/Radar/Enabled" })
		Section:Toggle({ Name = "Players", Default = true, Color = Color3.fromRGB(255, 70, 70), Tooltip = "Players your game has loaded. Your squad is green.", Flag = "Visuals/Radar/Players" })
		Section:Toggle({ Name = "Zombies", Default = true, Color = Color3.fromRGB(255, 170, 60), Tooltip = "Zombies your game has loaded. Show Only on the Zombies tab applies.", Flag = "Visuals/Radar/Zombies" })
		Section:Toggle({ Name = "Vehicles", Default = true, Color = Color3.fromRGB(180, 140, 255), Tooltip = "Cars and boats.", Flag = "Visuals/Radar/Vehicles" })
		Section:Slider({ Name = "Range", Min = 50, Max = 1500, Default = 300, Suffix = " st", Tooltip = "How far the edge of the radar is from you.", Flag = "Visuals/Radar/Range" })
		Section:Slider({ Name = "Size", Min = 120, Max = 320, Default = 180, Suffix = " px", Flag = "Visuals/Radar/Size" })

		-- made here, on the menu's own thread, like the event card below
		Base.RadarPanel = Base.Window:Panel({ Name = "Radar", Size = 180, X = 14, Y = 60 })
		Base.MapLayer = Base.Window:Layer("Map Markers")
	end

	--@ world objects
	do
		local Section = Tab:Section({ Name = "World Objects", Icon = "cube", Side = 1 })

		Section:Toggle({ Name = "Deployables", Default = false, Color = Color3.fromRGB(255, 140, 90), Tooltip = "Tents, traps, barricades and storage.", Needs = "Draws", Flag = "World/Deployables" })
		Section:Toggle({ Name = "Corpses", Default = false, Color = Color3.fromRGB(200, 120, 255), Tooltip = "Marks bodies, within Max Distance on the Loot tab.", Needs = "Draws", Flag = "World/Corpses" })
		Section:Toggle({ Name = "Reveal Map", Default = false, Tooltip = "Clears the fog on the map and shows every place name. Only does something on servers where the map has fog.", Flag = "World/RevealMap" })
	end

	--@ event finder
	do
		local Section = Tab:Section({ Name = "Events", Icon = "globe", Side = 1 })

		Section:Toggle({ Name = "Event Markers", Default = false, Color = Color3.fromRGB(255, 205, 80), Tooltip = "Each event's name and distance, where it is.", Needs = "Upvalues", Flag = "World/Events/Markers" })
		Section:Toggle({ Name = "Event List", Default = false, Tooltip = "A panel of the events and how far off they are. Drag it while the menu is open.", Needs = "Upvalues", Flag = "World/Events/List" })

		-- made here, on the menu's own thread; Features/Visuals/Loot.luau only fills it in
		Base.EventCard = Base.Window:Card({
			Title = "Events",
			Icon = "globe",
			Rows = 8,
			ValueWidth = 64,
			Top = 0.12,
			Empty = "No events announced",
			Shown = function()
				return Base.Flags["World/Events/List"].Value == true
			end,
		})
	end

	--@ light
	do
		local Section = Tab:Section({ Name = "Lighting", Icon = "globe", Side = 2 })

		local Full = Section:Toggle({
			Name = "Fullbright",
			Default = false,
			Color = Color3.fromRGB(178, 178, 178),
			Tooltip = "Lights everything, night included. The box beside it picks the colour of the light.",
			Flag = "World/Fullbright",
		})
		Section:Slider({ Name = "Strength", Min = 0, Max = 100, Default = 100, Suffix = "%", Tooltip = "How far from the game's own light toward yours. Lower keeps some of the night.", Flag = "World/Fullbright/Strength" })
		Section:Toggle({ Name = "No Shadows", Default = false, Tooltip = "Turns off shadows everywhere.", Flag = "World/NoShadows" })

		local Time = Section:Toggle({ Name = "Custom Time", Default = false, Tooltip = "Lights the world as it would be at this hour.", Needs = "Upvalues", Flag = "World/CustomTime" })
		Section:Slider({
			Name = "Time of Day",
			Min = 0,
			Max = 24,
			Default = 12,
			Decimals = 1,
			Suffix = "h",
			Tooltip = "0 and 24 are midnight, 12 is noon.",
			Needs = "Upvalues", Flag = "World/TimeOfDay",
		})
	end

	--@ sky
	do
		local Section = Tab:Section({ Name = "Sky and Fog", Icon = "globe", Side = 2 })

		Section:Toggle({ Name = "No Fog", Default = false, Tooltip = "Clears the haze and distance fog.", Flag = "World/NoFog" })

		local Fog = Section:Toggle({ Name = "Custom Fog", Default = false, Tooltip = "Sets how thick the air is yourself.", Flag = "World/Fog/Custom", LockedWhen = "World/NoFog", LockedReason = "Turn off No Fog first" })
		Section:Slider({ Name = "Fog Thickness", Min = 0, Max = 100, Default = 30, Suffix = "%", Tooltip = "Higher hides things sooner.", Flag = "World/Fog/Density", LockedWhen = "World/NoFog", LockedReason = "Turn off No Fog first" })
		Section:Slider({ Name = "Haze", Min = 0, Max = 10, Default = 1, Decimals = 1, Tooltip = "Glow along the horizon.", Flag = "World/Fog/Haze", LockedWhen = "World/NoFog", LockedReason = "Turn off No Fog first" })

		Section:Toggle({
			Name = "Sky Tint",
			Default = false,
			Color = Color3.fromRGB(120, 170, 255),
			Tooltip = "Tints the sky and haze.",
			Flag = "World/SkyColor",
			LockedWhen = "World/NoFog",
			LockedReason = "Needs fog: turn off No Fog first",
		})

		Section:Toggle({ Name = "No Clouds", Default = false, Tooltip = "Removes the clouds from the sky.", Flag = "World/NoClouds" })

		local Clouds = Section:Toggle({ Name = "Custom Clouds", Default = false, Color = Color3.fromRGB(255, 255, 255), Tooltip = "Sets the clouds yourself, in the colour beside it.", Flag = "World/Clouds/Custom", LockedWhen = "World/NoClouds", LockedReason = "Turn off No Clouds first" })
		Section:Slider({ Name = "Cloud Cover", Min = 0, Max = 100, Default = 50, Suffix = "%", Tooltip = "How much of the sky they fill.", Flag = "World/Clouds/Cover", LockedWhen = "World/NoClouds", LockedReason = "Turn off No Clouds first" })
		Section:Slider({ Name = "Cloud Thickness", Min = 0, Max = 100, Default = 50, Suffix = "%", Tooltip = "How solid they look.", Flag = "World/Clouds/Density", LockedWhen = "World/NoClouds", LockedReason = "Turn off No Clouds first" })

		Section:Toggle({ Name = "No Sun or Moon", Default = false, Tooltip = "Hides the sun and the moon.", Flag = "World/NoSunMoon" })
	end

	--@ color
	do
		local Section = Tab:Section({ Name = "Color", Icon = "smile", Side = 2 })

		Section:Toggle({ Name = "Color Tint", Default = false, Color = Color3.fromRGB(255, 224, 196), Tooltip = "Washes the whole screen in the colour beside it.", Flag = "World/ColorTint" })
		Section:Slider({ Name = "Exposure", Min = -2, Max = 2, Default = 0, Decimals = 2, Tooltip = "Brightens or darkens what the camera sees. 0 is the game's own.", Flag = "World/Exposure" })
		Section:Slider({ Name = "Brightness", Min = -0.5, Max = 0.5, Default = 0, Decimals = 2, Tooltip = "Added to the game's own brightness.", Flag = "World/Brightness" })
		Section:Slider({ Name = "Contrast", Min = -1, Max = 1, Default = 0, Decimals = 2, Tooltip = "Added to the game's own contrast. Higher makes people stand out.", Flag = "World/Contrast" })
		Section:Slider({
			Name = "Saturation",
			Min = -1,
			Max = 1,
			Default = 0,
			Decimals = 2,
			Tooltip = "Added to the game's own saturation. -1 is grey, 1 is vivid.",
			Flag = "World/Saturation",
		})
	end
end
