local Base = require("@core/Base")

-- Read by Features/Visuals/Players.luau. The Style section is also used by the zombie, loot and vehicle ESP (Core/Esp).
-- No armor bar: the client is never sent other players' armor.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Players",
		Icon = "user",
	})

	--@ esp
	do
		local Section = Tab:Section({ Name = "ESP", Icon = "user", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Player ESP",
			Tooltip = "Draws information over other players.",
			Needs = "Draws", Flag = "Visuals/Players/Enabled",
		})

		local Boxes = Section:Toggle({
			Name = "Boxes",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "A box fitted to the body from every angle.",
			Needs = "Draws", Flag = "Visuals/Players/Boxes",
		})
		Boxes:Settings():Segmented({
			Name = "Box Style",
			Options = { "Full", "Corners" },
			Default = "Full",
			Tooltip = "The whole box or its corners.",
			Flag = "Visuals/Players/BoxStyle",
		})
		Boxes:Settings():Toggle({ Name = "Fill", Default = true, Tooltip = "A see-through wash of the box color inside it, deeper towards the feet.", Flag = "Visuals/Players/BoxFill" })

		local Names = Section:Toggle({
			Name = "Names",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "The player's name above the box.",
			Needs = "Draws", Flag = "Visuals/Players/Names",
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
			Needs = "Draws", Flag = "Visuals/Players/Skeleton",
		})
		Section:Toggle({
			Name = "Visible Color",
			Default = false,
			Color = Color3.fromRGB(90, 220, 120),
			Tooltip = "Boxes and skeletons of enemies you have line of sight to use this color.",
			Needs = "Draws", Flag = "Visuals/Players/Visible",
		})
		Section:Chips({
			Name = "Info Lines",
			Options = { "Distance", "Held Item", "Attachments", "Health Bar" },
			Default = {},
			Multi = true,
			Needs = "Draws", Flag = "Visuals/Players/Info",
			Tooltip = "Attachments names the sight, barrel and underbarrel parts on their gun. Health Bar is exact for your squad. Others are estimated from the damage you dealt, as the server sends only squad health.",
		})

		Section:Divider({ Text = "Markers" })
		Section:Toggle({
			Name = "Head Dot",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "A circle on each head.",
			Needs = "Draws", Flag = "Visuals/Players/HeadDot",
		})
		Section:Toggle({
			Name = "View Direction",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "A line where each player is looking.",
			Needs = "Draws", Flag = "Visuals/Players/Look",
		})
		Section:Toggle({
			Name = "Off-screen Arrows",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "Arrows around the screen centre pointing at players you can't see.",
			Needs = "Draws", Flag = "Visuals/Players/Arrows",
		})
		Section:Toggle({
			Name = "Flags",
			Default = false,
			Tooltip = "Words beside the box: reloading, aiming, crouching, running, swimming, climbing, sitting, flashlight, binoculars and inventory (they have it open, looting or not).",
			Needs = "Draws", Flag = "Visuals/Players/Flags",
		})
		Section:Toggle({
			Name = "Aim Warning",
			Default = false,
			Color = Color3.fromRGB(255, 40, 40),
			Tooltip = "Marks an enemy who is zoomed in and looking at you, on their box, skeleton and arrow.",
			Needs = "Draws", Flag = "Visuals/Players/AimWarning",
		})
		Section:Toggle({
			Name = "Snaplines",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			Tooltip = "A line from the bottom of the screen to each player on it.",
			Needs = "Draws", Flag = "Visuals/Players/Snaplines",
		})

		Section:Toggle({ Name = "Mark Killer", Default = false, Color = Color3.fromRGB(255, 80, 80), Tooltip = "Puts YOUR KILLER over whoever killed you last, when they are on your screen.", Needs = { "Upvalues", "Drawing" }, Flag = "Visuals/Players/Killer" })

		Section:Toggle({ Name = "Players On Map", Default = false, Tooltip = "Every player your game has loaded gets a marker with their name on the map. The markers are the game's own.", Flag = "Visuals/Players/Map" })
	end

	--@ chams
	do
		local Section = Tab:Section({ Name = "Chams", Icon = "smile", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Player Chams",
			Color = Color3.fromRGB(255, 80, 80),
			Tooltip = "Colors every limb, with no limit on how many players.",
			Flag = "Visuals/Chams/Enabled",
		})
		Section:Toggle({
			Name = "Through Walls",
			Default = true,
			Tooltip = "Drawn on top of everything.",
			Flag = "Visuals/Chams/Walls",
		})
		Section:Slider({
			Name = "Fill",
			Min = 0,
			Max = 1,
			Default = 0.5,
			Decimals = 2,
			Tooltip = "How solid the color is.",
			Flag = "Visuals/Chams/Fill",
		})
		Section:Toggle({
			Name = "Visible Color",
			Default = false,
			Color = Color3.fromRGB(90, 220, 120),
			Tooltip = "Players you have line of sight to use this color.",
			Flag = "Visuals/Chams/Visible",
		})
		Section:Segmented({
			Name = "Effect",
			Options = { "None", "Pulse", "Rainbow" },
			Default = "None",
			Tooltip = "Pulse breathes the fill, Rainbow cycles the colors.",
			Flag = "Visuals/Chams/Effect",
		})
	end

	--@ the look of every ESP
	do
		local Section = Tab:Section({ Name = "Style", Icon = "file", Side = 1 })

		local Screen = Section:Toggle({
			Name = "ScreenGui ESP",
			Default = false,
			Warning = "ScreenGui ESP can cost a lot more FPS.",
			Tooltip = "Draws every ESP (players, zombies, loot, vehicles) with Roblox interface objects: the CS:GO look with glows, gradients and animations. It is much heavier than the normal ESP, most of all with many players or zombies.",
			Needs = "Draws", Flag = "Visuals/Players/ScreenGui",
		})
		Screen:Settings():Toggle({ Name = "Animations", Default = true, Tooltip = "The light round each box, the draining health bar, the damage numbers, the flash on a hit and the fade in.", Flag = "Visuals/Players/GuiAnimations" })

		Section:Segmented({
			Name = "Font",
			Options = { "UI", "System", "Plex", "Mono" },
			Default = "Plex",
			Tooltip = "The font of every ESP label.",
			Flag = "Visuals/Players/Font",
		})

		Section:Segmented({
			Name = "Font Size",
			Options = { "Small", "Medium", "Large" },
			Default = "Medium",
			Tooltip = "Size of every ESP label.",
			Flag = "Visuals/Players/TextSize",
		})
		Section:Toggle({ Name = "Outline", Default = true, Tooltip = "A dark edge so text, skeletons and head circles read on any background.", Flag = "Visuals/Players/TextOutline" })
		Section:Toggle({ Name = "Glow", Default = true, Tooltip = "A soft halo round boxes, off screen arrows and loot marks. Off costs a little less.", Flag = "Visuals/Players/Glow" })
		Section:Toggle({ Name = "Distance Fade", Default = true, Tooltip = "Things far away are drawn fainter.", Flag = "Visuals/Players/Fade" })
	end

	--@ preview and editor
	do
		local Section = Tab:Section({ Name = "Preview", Icon = "user", Side = 2 })

		local function Part(Name)
			return Base.Flags["Visuals/Players/" .. Name]
		end

		local Preview = Section:EspPreview({
			Flag = "Visuals/Players/Layout",
			Parts = {
				Enabled = Part("Enabled"), Box = Part("Boxes"), BoxStyle = Part("BoxStyle"), BoxFill = Part("BoxFill"),
				Name = Part("Names"), Info = Part("Info"), Skeleton = Part("Skeleton"), HeadDot = Part("HeadDot"),
				Look = Part("Look"), Snapline = Part("Snaplines"), Arrow = Part("Arrows"), Flags = Part("Flags"),
				Warning = Part("AimWarning"), Visible = Part("Visible"), SquadColor = Part("SquadColor"),
				Font = Part("Font"), TextSize = Part("TextSize"), Outline = Part("TextOutline"), Glow = Part("Glow"),
			},
		})

		Section:Chips({
			Name = "Preview As",
			Options = { "Enemy", "Visible", "Aiming", "Squad" },
			Default = "Enemy",
			Multi = false,
			NoSave = true,
			Callback = function(Value)
				Preview:SetAs(Value)
			end,
		})

		-- quick switches for the same settings as the Player ESP section, in the order they are listed here
		local Names = { "Box", "Name", "Skeleton", "Health", "Distance", "Item", "Attachments", "Head Dot", "View", "Snapline", "Arrow", "Flags" }
		local Toggles = { Box = "Boxes", Name = "Names", Skeleton = "Skeleton", ["Head Dot"] = "HeadDot", View = "Look", Snapline = "Snaplines", Arrow = "Arrows", Flags = "Flags" }
		local Lines = { Health = "Health Bar", Distance = "Distance", Item = "Held Item", Attachments = "Attachments" }

		local Elements = Section:Chips({
			Name = "Elements",
			Options = Names,
			Default = {},
			Multi = true,
			NoSave = true,
			Callback = function(Value)
				local Info = {}
				for _, Name in Names do
					if Toggles[Name] then
						Part(Toggles[Name]):Set(Value[Name] == true)
					elseif Value[Name] then
						table.insert(Info, Lines[Name])
					end
				end
				Part("Info"):Set(Info)
			end,
		})

		Preview.OnDraw = function()
			local Info = Part("Info").Value or {}
			local On, Same = {}, true

			for _, Name in Names do
				local Value = if Toggles[Name] then Part(Toggles[Name]).Value == true else Info[Lines[Name]] == true
				if Value then
					table.insert(On, Name)
				end
				Same = Same and (Elements.Value[Name] == true) == Value
			end

			if not Same then
				Elements:Set(On, true)
			end
		end

		Section:Button({
			Name = "Reset Layout",
			Callback = function()
				Preview:Set(nil)
			end,
		})
	end

	--@ filters
	do
		local Section = Tab:Section({ Name = "Filters", Icon = "search", Side = 2 })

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
			Max = 10000,
			Default = 1000,
			Suffix = "st",
			Tooltip = "Players further away are not drawn.",
			Flag = "Visuals/Players/MaxDistance",
		})
		Section:Colorpicker({
			Name = "Squad Color",
			Default = Color3.fromRGB(96, 200, 120),
			Tooltip = "Replaces every color for squad members.",
			Flag = "Visuals/Players/SquadColor",
		})
	end
end
