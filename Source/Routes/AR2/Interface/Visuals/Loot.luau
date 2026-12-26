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
		local Section = Tab:Section({ Name = "Loot ESP", Icon = "search", Side = 1, Needs = "Draws" })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Loot ESP",
			Tooltip = "Marks lootable containers and items.",
			Flag = "World/Loot/Enabled",
		})
		Section:Toggle({ Name = "Containers", Default = true, Color = Color3.fromRGB(255, 220, 90), Tooltip = "Furniture you can search.", Flag = "World/Loot/Containers" })
		Section:Toggle({ Name = "Items", Default = true, Color = Color3.fromRGB(120, 200, 255), Tooltip = "Items lying in the world.", Flag = "World/Loot/Items" })
		Section:Toggle({ Name = "Category Colors", Default = true, Tooltip = "Items take a color from their kind, and rare ones their own. Off: every item uses the Items color.", Flag = "World/Loot/CategoryColors" })
		Section:Toggle({ Name = "Show Names", Default = true, Tooltip = "Off: loot shows as a dot only.", Flag = "World/Loot/Names" })
		Section:Slider({
			Name = "Max Distance",
			Min = 25,
			Max = 1000,
			Default = 250,
			Suffix = "st",
			Tooltip = "Loot, corpses and deployables further away are not marked.",
			Flag = "World/Loot/MaxDistance",
		})
		Section:Textbox({
			Name = "Watchlist",
			Placeholder = "Watch for: m4a1, medkit",
			Default = "",
			Tooltip = "Item names or parts of names, split by commas. Matching items get their own color, show whatever the filters say, and head their list.",
			Flag = "World/Loot/Watchlist",
		})
		Section:Colorpicker({ Name = "Watchlist Color", Default = Color3.fromRGB(255, 60, 220), Flag = "World/Loot/WatchColor" })
	end

	--@ item filters, for item marks and the alert
	do
		local Section = Tab:Section({ Name = "Item Filters", Icon = "layout", Side = 2 })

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

	--@ alert
	do
		local Section = Tab:Section({ Name = "Item Alert", Icon = "bomb", Side = 2 })

		local Alert = Section:Toggle({
			Name = "Item Alert",
			Default = false,
			Tooltip = "Notifies you once when an item that passes the filters comes in range. Works without the ESP.",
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
		})
	end
end
