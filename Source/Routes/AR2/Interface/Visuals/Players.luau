local Base = require("@core/Base")

-- Read by Features/Visuals/Players.luau. The Text section is also used by the zombie and loot ESP.
-- No armor bar: the client is never sent other players' armor.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Players",
		Icon = "user",
	})

	--@ esp
	do
		local Section = Tab:Section({ Name = "Player ESP", Icon = "user", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Player ESP",
			Description = "Draws information over other players.",
			Flag = "Visuals/Players/Enabled",
		})

		local Boxes = Section:Toggle({
			Name = "Boxes",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "A box fitted to the body from every angle.",
			Flag = "Visuals/Players/Boxes",
			DependsOn = Enabled,
		})
		Boxes:Settings():Segmented({
			Name = "Box Style",
			Options = { "Full", "Corners" },
			Default = "Full",
			Tooltip = "The whole box or its corners.",
			Flag = "Visuals/Players/BoxStyle",
		})

		local Names = Section:Toggle({
			Name = "Names",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "The player's name above the box.",
			Flag = "Visuals/Players/Names",
			DependsOn = Enabled,
		})
		Names:Settings():Segmented({
			Name = "Name Source",
			Options = { "Username", "Display Name" },
			Default = "Username",
			Tooltip = "Which name is shown.",
			Flag = "Visuals/Players/NameSource",
		})

		Section:Toggle({
			Name = "Skeleton",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "Lines through the joints, following every animation.",
			Flag = "Visuals/Players/Skeleton",
			DependsOn = Enabled,
		})

		Section:Divider({ Text = "Info", DependsOn = Enabled })
		Section:Chips({
			Name = "Info Lines",
			Options = { "Distance", "Held Item", "Health Bar" },
			Default = {},
			Multi = true,
			Flag = "Visuals/Players/Info",
			DependsOn = Enabled,
			Tooltip = "Health Bar is exact for your squad. Others are estimated from the damage you dealt, as the server sends only squad health.",
		})

		Section:Divider({ Text = "Markers", DependsOn = Enabled })
		Section:Toggle({
			Name = "Head Dot",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "A circle on each head.",
			Flag = "Visuals/Players/HeadDot",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "View Direction",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Description = "A line where each player is looking.",
			Flag = "Visuals/Players/Look",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Off-screen Arrows",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Description = "Arrows around the screen centre pointing at players you can't see.",
			Flag = "Visuals/Players/Arrows",
			DependsOn = Enabled,
		})
	end

	--@ filters
	do
		local Section = Tab:Section({ Name = "Filters", Icon = "search", Side = 2, Description = "Who the ESP and chams show" })

		Section:Chips({
			Name = "Show",
			Options = { "Squad Members", "Enemies", "Dead Players" },
			Default = { "Enemies" },
			Multi = true,
			Flag = "Visuals/Players/Show",
			Tooltip = "Dead Players marks every corpse.",
		})
		Section:Slider({
			Name = "Max Distance",
			Min = 100,
			Max = 3000,
			Default = 1000,
			Suffix = "st",
			Tooltip = "Players further away are not drawn.",
			Flag = "Visuals/Players/MaxDistance",
		})
		Section:Colorpicker({
			Name = "Squad Color",
			Default = Color3.fromRGB(96, 200, 120),
			Description = "Replaces every color for squad members.",
			Flag = "Visuals/Players/SquadColor",
		})
	end

	--@ chams
	do
		local Section = Tab:Section({ Name = "Chams", Icon = "smile", Side = 2 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Player Chams",
			Color = Color3.fromRGB(255, 80, 80),
			Description = "Colors every limb, with no limit on how many players.",
			Flag = "Visuals/Chams/Enabled",
		})
		Section:Toggle({
			Name = "Through Walls",
			Default = true,
			Tooltip = "Drawn on top of everything.",
			Flag = "Visuals/Chams/Walls",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "Fill",
			Min = 0,
			Max = 1,
			Default = 0.5,
			Decimals = 2,
			Tooltip = "How solid the color is.",
			Flag = "Visuals/Chams/Fill",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Visible Color",
			Default = false,
			Color = Color3.fromRGB(90, 220, 120),
			Description = "Players you have line of sight to use this color.",
			Flag = "Visuals/Chams/Visible",
			DependsOn = Enabled,
		})
		Section:Segmented({
			Name = "Effect",
			Options = { "None", "Pulse", "Rainbow" },
			Default = "None",
			Tooltip = "Pulse breathes the fill, Rainbow cycles the colors.",
			Flag = "Visuals/Chams/Effect",
			DependsOn = Enabled,
		})
	end

	--@ text, shared with the zombie and loot ESP
	do
		local Section = Tab:Section({ Name = "Text", Icon = "file", Side = 1, Collapsible = true, Description = "Also used by zombie and loot ESP" })

		Section:Segmented({
			Name = "Font Size",
			Options = { "Small", "Medium", "Large" },
			Default = "Medium",
			Tooltip = "Size of every ESP label.",
			Flag = "Visuals/Players/TextSize",
		})
		Section:Toggle({ Name = "Outline", Default = true, Tooltip = "A dark edge so text reads on any background.", Flag = "Visuals/Players/TextOutline" })
	end
end
