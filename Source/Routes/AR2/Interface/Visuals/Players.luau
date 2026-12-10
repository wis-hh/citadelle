local Base = require("@core/Base")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Players",
		Icon = "user",
	})

	local Esp = Tab:Section({ Name = "Player ESP", Side = 1 })
	local Enabled = Esp:Toggle({ Name = "Enabled", Default = false, Description = "Draws information over other players.", Flag = "Visuals/Players/Enabled" })

	local Boxes = Esp:Toggle({ Name = "Boxes", Default = false, Color = Color3.fromRGB(255, 255, 255), Description = "Fitted to the body from every angle.", Flag = "Visuals/Players/Boxes", DependsOn = Enabled })
	Esp:Segmented({ Name = "Box Style", Options = { "Full", "Corners" }, Default = "Full", Flag = "Visuals/Players/BoxStyle", DependsOn = Boxes })
	Esp:Toggle({ Name = "Names", Default = false, Color = Color3.fromRGB(255, 255, 255), Flag = "Visuals/Players/Names", DependsOn = Enabled })
	Esp:Toggle({
		Name = "Health Bar",
		Default = false,
		Flag = "Visuals/Players/Health",
		DependsOn = Enabled,
		Tooltip = "Reads the character's Humanoid. The game does not send other players' real health, so it may stay full.",
	})
	Esp:Toggle({ Name = "Distance", Default = false, Flag = "Visuals/Players/Distance", DependsOn = Enabled })
	Esp:Toggle({ Name = "Held Item", Default = false, Flag = "Visuals/Players/Item", DependsOn = Enabled })
	Esp:Toggle({ Name = "Skeleton", Default = false, Color = Color3.fromRGB(255, 255, 255), Flag = "Visuals/Players/Skeleton", DependsOn = Enabled })
	Esp:Toggle({ Name = "Off-screen Arrows", Default = false, Color = Color3.fromRGB(255, 255, 255), Flag = "Visuals/Players/Arrows", DependsOn = Enabled })

	local Filters = Tab:Section({ Name = "Filters", Side = 2 })
	Filters:Chips({
		Name = "Show",
		Options = { "Squad Members", "Enemies", "Dead Players" },
		Default = { "Enemies" },
		Multi = true,
		Flag = "Visuals/Players/Show",
	})
	Filters:Slider({ Name = "Max Distance", Min = 100, Max = 3000, Default = 1000, Suffix = "studs", Flag = "Visuals/Players/MaxDistance" })
	Filters:Colorpicker({ Name = "Squad Color", Default = Color3.fromRGB(96, 200, 120), Flag = "Visuals/Players/SquadColor" })

	local Chams = Tab:Section({ Name = "Chams", Side = 2 })
	local Highlight = Chams:Toggle({ Name = "Highlight", Default = false, Color = Color3.fromRGB(255, 80, 80), Flag = "Visuals/Chams/Enabled" })
	Chams:Toggle({ Name = "Through Walls", Default = true, Flag = "Visuals/Chams/Walls", DependsOn = Highlight })
	Chams:Slider({ Name = "Fill", Min = 0, Max = 1, Default = 0.5, Decimals = 2, Flag = "Visuals/Chams/Fill", DependsOn = Highlight })
	Chams:Toggle({ Name = "Visible Color", Default = false, Color = Color3.fromRGB(90, 220, 120), Flag = "Visuals/Chams/Visible", DependsOn = Highlight, Tooltip = "Players you have line of sight to use this color instead" })
	Chams:Segmented({ Name = "Effect", Options = { "None", "Pulse", "Rainbow" }, Default = "None", Flag = "Visuals/Chams/Effect", DependsOn = Highlight })

	local Text = Tab:Section({ Name = "Text", Side = 1 })
	Text:Segmented({ Name = "Font Size", Options = { "Small", "Medium", "Large" }, Default = "Medium", Flag = "Visuals/Players/TextSize" })
	Text:Toggle({ Name = "Outline", Default = true, Flag = "Visuals/Players/TextOutline" })
	Text:Dropdown({ Name = "Name Source", Options = { "Username", "Display Name" }, Default = "Username", Multi = false, Flag = "Visuals/Players/NameSource" })

	local Extras = Tab:Section({ Name = "Extras", Side = 2 })
	Extras:Toggle({ Name = "Head Dot", Default = false, Color = Color3.fromRGB(255, 255, 255), Flag = "Visuals/Players/HeadDot" })
	Extras:Toggle({ Name = "View Direction", Default = false, Color = Color3.fromRGB(255, 255, 255), Description = "Draws where each player is looking.", Flag = "Visuals/Players/Look" })
end
