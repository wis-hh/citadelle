local Base = require("@core/Base")

-- Read by Features/Visuals/Loot.luau. Rarity and category come from the game's item data (RareItem, SpecialItem,
-- LegacyItem and EventItem marks, and the item Type). Containers are left out of the filters: the game only learns
-- what is inside one when it is opened, so they cannot be filtered or hidden when empty. Items have no worth in the
-- game's data, so there is no value option.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Loot",
		Icon = "search",
	})

	--@ loot esp
	do
		local Section = Tab:Section({ Name = "Loot ESP", Icon = "search", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Loot ESP",
			Description = "Marks lootable containers and items.",
			Flag = "World/Loot/Enabled",
		})
		Section:Toggle({ Name = "Containers", Default = true, Color = Color3.fromRGB(255, 220, 90), Tooltip = "Furniture you can search.", Flag = "World/Loot/Containers", DependsOn = Enabled })
		Section:Toggle({ Name = "Items", Default = true, Color = Color3.fromRGB(120, 200, 255), Tooltip = "Items lying in the world.", Flag = "World/Loot/Items", DependsOn = Enabled })
		Section:Toggle({ Name = "Show Names", Default = true, Tooltip = "Off: loot shows as a dot only.", Flag = "World/Loot/Names", DependsOn = Enabled })
		Section:Slider({
			Name = "Max Distance",
			Min = 25,
			Max = 1000,
			Default = 250,
			Suffix = "st",
			Tooltip = "Loot and deployables further away are not marked.",
			Flag = "World/Loot/MaxDistance",
		})
	end

	--@ item filters, for item marks and the alert
	do
		local Section = Tab:Section({ Name = "Item Filters", Icon = "layout", Side = 2, Collapsible = true, Description = "Applies to items and the item alert" })

		Section:Chips({
			Name = "Rarity",
			Options = { "Normal", "Rare", "Special", "Legacy", "Event" },
			Default = { "Normal", "Rare", "Special", "Legacy", "Event" },
			Multi = true,
			Flag = "World/Loot/Rarity",
			Tooltip = "The rarity marks the game gives items.",
		})
		Section:Chips({
			Name = "Category",
			Options = { "Weapons", "Ammo", "Attachments", "Medical", "Food", "Clothing", "Other" },
			Default = { "Weapons", "Ammo", "Attachments", "Medical", "Food", "Clothing", "Other" },
			Multi = true,
			Flag = "World/Loot/Category",
			Tooltip = "The kind of item, from its type in the game's item data.",
		})
	end

	--@ world objects
	do
		local Section = Tab:Section({ Name = "World Objects", Icon = "cube", Side = 1 })

		Section:Toggle({ Name = "Deployables", Default = false, Color = Color3.fromRGB(255, 140, 90), Description = "Tents, traps, barricades and storage.", Flag = "World/Deployables" })
	end

	--@ alert
	do
		local Section = Tab:Section({ Name = "Alerts", Icon = "bomb", Side = 2 })

		local Alert = Section:Toggle({
			Name = "Item Alert",
			Default = false,
			Description = "Notifies you once when an item that passes the filters comes in range. Works without the ESP.",
			Flag = "World/Loot/Alert",
		})
		Section:Slider({
			Name = "Alert Range",
			Min = 25,
			Max = 500,
			Default = 100,
			Suffix = "st",
			Tooltip = "How close an item must be to notify you.",
			Flag = "World/Loot/AlertRange",
			DependsOn = Alert,
		})
	end
end
