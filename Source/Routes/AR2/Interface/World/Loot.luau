local Base = require("@core/Base")

-- Read by Features/World/Loot.luau. Rarity and category come from the game's item data (RareItem, SpecialItem,
-- LegacyItem and EventItem marks, and the item Type). Containers are left out of the filters: the game only learns
-- what is inside one when it is opened, so they cannot be filtered or hidden when empty. Items have no worth in the
-- game's data, so there is no value option.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Loot",
		Icon = "search",
	})

	local Loot = Tab:Section({ Name = "Loot ESP", Side = 1 })
	local Enabled = Loot:Toggle({ Name = "Enabled", Default = false, Description = "Marks lootable containers and items.", Flag = "World/Loot/Enabled" })
	Loot:Toggle({ Name = "Containers", Default = true, Color = Color3.fromRGB(255, 220, 90), Description = "Cabinets, crates and other furniture you can search.", Flag = "World/Loot/Containers", DependsOn = Enabled })
	Loot:Toggle({ Name = "Items", Default = true, Color = Color3.fromRGB(120, 200, 255), Description = "Items lying in the world, spawned or dropped.", Flag = "World/Loot/Items", DependsOn = Enabled })
	Loot:Toggle({ Name = "Show Name", Default = true, Flag = "World/Loot/Names", DependsOn = Enabled })
	Loot:Slider({ Name = "Max Distance", Min = 25, Max = 1000, Default = 250, Suffix = "studs", Flag = "World/Loot/MaxDistance" })

	local Other = Tab:Section({ Name = "Other", Side = 2 })
	Other:Toggle({ Name = "Vehicles", Default = false, Color = Color3.fromRGB(180, 140, 255), Flag = "World/Vehicles", Description = "Marks vehicles at any distance." })
	Other:Toggle({ Name = "Deployables", Default = false, Color = Color3.fromRGB(255, 140, 90), Flag = "World/Deployables", Description = "Marks placed tents, traps, barricades and storage, up to Max Distance." })

	local Filter = Tab:Section({ Name = "Item Filters", Side = 1 })
	Filter:Chips({ Name = "Rarity", Options = { "Normal", "Rare", "Special", "Legacy", "Event" }, Default = { "Normal", "Rare", "Special", "Legacy", "Event" }, Multi = true, Flag = "World/Loot/Rarity" })
	Filter:Chips({ Name = "Category", Options = { "Weapons", "Ammo", "Attachments", "Medical", "Food", "Clothing", "Other" }, Default = { "Weapons", "Ammo", "Attachments", "Medical", "Food", "Clothing", "Other" }, Multi = true, Flag = "World/Loot/Category" })

	local Alerts = Tab:Section({ Name = "Alerts", Side = 2 })
	Alerts:Toggle({ Name = "Item Alert", Default = false, Description = "Notifies you once when an item that passes the filters comes in range.", Flag = "World/Loot/Alert" })
	Alerts:Slider({ Name = "Alert Range", Min = 25, Max = 500, Default = 100, Suffix = "studs", Flag = "World/Loot/AlertRange" })
end
