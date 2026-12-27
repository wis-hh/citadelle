local Base = require("@core/Base")
local ZombieKinds = require("@routes/AR2/ZombieKinds")

-- Read by Features/Visuals/Zombies.luau. The text settings come from the Players tab's Style section.
-- No health bar: zombies have no Humanoid (they animate through an AnimationController) and the game sends no zombie
-- health to clients.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Zombies",
		Icon = "smile",
	})

	--@ esp
	do
		local Section = Tab:Section({ Name = "ESP", Icon = "smile", Side = 1 })

		Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Zombie ESP",
			Tooltip = "Draws information over zombies.",
			Needs = "Draws", Flag = "Visuals/Zombies/Enabled",
		})

		local Boxes = Section:Toggle({
			Name = "Boxes",
			Default = false,
			Color = Color3.fromRGB(255, 170, 60),
			Tooltip = "A box fitted to the body from every angle.",
			Needs = "Draws", Flag = "Visuals/Zombies/Boxes",
		})
		Boxes:Settings():Segmented({
			Name = "Box Style",
			Options = { "Full", "Corners" },
			Default = "Full",
			Tooltip = "The whole box or its corners.",
			Flag = "Visuals/Zombies/BoxStyle",
		})
		Boxes:Settings():Toggle({ Name = "Fill", Default = true, Tooltip = "A see-through wash of the box color inside it, deeper towards the feet.", Flag = "Visuals/Zombies/BoxFill" })

		Section:Toggle({
			Name = "Names",
			Default = false,
			Color = Color3.fromRGB(255, 170, 60),
			Tooltip = "The name you learn by inspecting a zombie, \"Infected\" before that.",
			Needs = "Draws", Flag = "Visuals/Zombies/Names",
		})
		Section:Toggle({
			Name = "Skeleton",
			Default = false,
			Color = Color3.fromRGB(255, 170, 60),
			Tooltip = "Lines through the joints.",
			Needs = "Draws", Flag = "Visuals/Zombies/Skeleton",
		})

		Section:Toggle({
			Name = "On Map",
			Default = false,
			Color = Color3.fromRGB(255, 170, 60),
			Tooltip = "A dot on the game's map for every zombie your game has loaded. Rest the pointer on one for its name.",
			Flag = "Visuals/Zombies/Map",
		})

		Section:Divider({ Text = "Info" })
		Section:Toggle({ Name = "Distance", Default = false, Tooltip = "Studs from you.", Needs = "Draws", Flag = "Visuals/Zombies/Distance" })
		Section:Toggle({
			Name = "Type",
			Default = false,
			Tooltip = "What kind of zombie it is, its Rare, Special, Legacy or Event tag, and whether it is buried.",
			Needs = "Draws", Flag = "Visuals/Zombies/Type",
		})
		Section:Toggle({
			Name = "Chase Flag",
			Default = false,
			Tooltip = "CHASING beside a zombie that is attacking, ALERT beside one that is investigating.",
			Needs = "Draws", Flag = "Visuals/Zombies/Chase",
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
			Tooltip = "Colors every limb of a zombie.",
			Flag = "Visuals/Zombies/Highlight",
		})
		Section:Toggle({ Name = "Through Walls", Default = true, Tooltip = "Drawn on top of everything. Off: hidden where a wall is in the way.", Flag = "Visuals/Zombies/ChamsWalls" })
	end

	--@ range, for the ESP, chams and alerts
	do
		local Section = Tab:Section({ Name = "Range", Icon = "layout", Side = 1 })

		Section:Dropdown({
			Name = "Show Only",
			Options = ZombieKinds.Options,
			Default = {},
			Multi = true,
			MaxRows = 8,
			Tooltip = "Shows only zombies of the kinds picked here, on the ESP, chams, map and radar. Nothing picked shows every zombie. The boss ranks are the ones the game's journal uses.",
			Flag = "Visuals/Zombies/Only",
		})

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

	--@ preview and editor
	do
		local Section = Tab:Section({ Name = "Preview", Icon = "user", Side = 2 })

		local function Part(Name)
			return Base.Flags["Visuals/Zombies/" .. Name]
		end
		local function Style(Name)
			return Base.Flags["Visuals/Players/" .. Name]
		end

		-- the preview reads the lines under and beside the box as one list; here each is a toggle of its own
		local Info = setmetatable({ Options = { "Distance", "Held Item" } }, {
			__index = function(_, Key)
				if Key == "Value" then
					return { Distance = Part("Distance").Value == true, ["Held Item"] = Part("Type").Value == true }
				end
				return nil
			end,
		})

		-- one zombie near you is shown, the same one while it is there
		local Shown = nil

		local Preview = Section:EspPreview({
			Flag = "Visuals/Zombies/Layout",
			Subject = function()
				if Shown and Shown.Parent then
					return Shown
				end

				local Folder = workspace:FindFirstChild("Zombies")
				for _, Model in if Folder then Folder:GetChildren() else {} do
					if Model:FindFirstChild("HumanoidRootPart") then
						Shown = Model
						return Model
					end
				end

				return nil
			end,
			Words = { Name = "Infected", Item = "Special Infected", Flags = "CHASING" },
			Parts = {
				Enabled = Part("Enabled"), Box = Part("Boxes"), BoxStyle = Part("BoxStyle"), BoxFill = Part("BoxFill"),
				Name = Part("Names"), Skeleton = Part("Skeleton"), Flags = Part("Chase"), Info = Info,
				Font = Style("Font"), TextSize = Style("TextSize"), Outline = Style("TextOutline"),
			},
		})

		-- quick switches for the same settings as the ESP section
		local Names = { "Box", "Name", "Skeleton", "Distance", "Type", "Chase" }
		local Toggles = { Box = "Boxes", Name = "Names", Skeleton = "Skeleton", Distance = "Distance", Type = "Type", Chase = "Chase" }

		local Elements = Section:Chips({
			Name = "Elements",
			Options = Names,
			Default = {},
			Multi = true,
			NoSave = true,
			Callback = function(Value)
				for _, Name in Names do
					Part(Toggles[Name]):Set(Value[Name] == true)
				end
			end,
		})

		Preview.OnDraw = function()
			local On, Same = {}, true

			for _, Name in Names do
				local Value = Part(Toggles[Name]).Value == true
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
			Tooltip = "Text can be dragged to any side of the box in the preview. This puts it back.",
			Callback = function()
				Preview:Set(nil)
			end,
		})
	end

	--@ alerts
	do
		local Section = Tab:Section({ Name = "Alerts", Icon = "bomb", Side = 2 })

		local Horde = Section:Toggle({
			Name = "Horde Warning",
			Default = false,
			Tooltip = "Labels groups of zombies and notifies you when one appears.",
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
			Tooltip = "Notifies you when a Rare, Special, Legacy or Event zombie comes within Max Distance.",
			Flag = "Visuals/Zombies/Special",
		})
	end
end
