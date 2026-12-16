local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Inventory",
		Icon = "search",
	})

	--@ interact
	do
		local Section = Tab:Section({ Name = "Interact", Icon = "key", Side = 1 })

		local Instant = Section:Toggle({
			Name = "Instant Interact",
			Default = false,
			Description = "No hold time on interaction prompts. Containers in the inventory's list start searching with a click, with no need to hold, and keep searching if you let go. The server times the search itself, so it can still take a moment.",
			Flag = "Misc/InstantUse",
		})
		Section:Toggle({
			Name = "Auto Search",
			Default = false,
			Description = "Starts searching each container in the inventory's list by itself while the inventory is open, one after another.",
			Flag = "Misc/Interact/AutoSearch",
			DependsOn = Instant,
		})

		Section:Toggle({ Name = "Interact Through Walls", Default = false, Tooltip = "Prompts stay available behind walls.", Flag = "Misc/Interact/Walls" })
		Section:Toggle({ Name = "No Inventory Blur", Default = false, Tooltip = "Keeps the world sharp behind the inventory.", Flag = "Misc/Interact/NoBlur" })
	end

	--@ auto loot
	do
		local Section = Tab:Section({ Name = "Auto Loot", Icon = "cube", Side = 1 })

		Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Auto Loot",
			Description = "Takes what you are short of from the ground and from searched containers in the inventory's list. Turn on Auto Search to have them searched for you. The server decides what you get.",
			Flag = "Misc/Loot/Enabled",
		})
		Section:Toggle({ Name = "Floor Loot", Default = true, Tooltip = "Also takes what lies on the ground nearby.", Flag = "Misc/Loot/Ground" })
		local Upgrade = Section:Toggle({ Name = "Upgrade Weapons", Default = true, Description = "Swaps a held gun for one that scores at least 10% higher.", Flag = "Misc/Loot/Upgrade" })
		Section:Dropdown({ Name = "Rank By", Options = { "Damage Per Second", "Damage Per Shot", "Muzzle Velocity" }, Default = "Damage Per Second", Flag = "Misc/Loot/RankBy", DependsOn = Upgrade })
		Section:Toggle({ Name = "Gear And Clothing", Default = true, Tooltip = "Fills empty clothing and bag slots, and takes perk gear you don't have.", Flag = "Misc/Loot/Gear" })
		Section:Slider({ Name = "Magazines Per Gun", Min = 0, Max = 10, Default = 3, Flag = "Misc/Loot/Mags" })
		Section:Slider({ Name = "Loose Rounds", Min = 0, Max = 500, Default = 90, Flag = "Misc/Loot/Rounds" })
		Section:Slider({ Name = "Medical Items", Min = 0, Max = 20, Default = 3, Flag = "Misc/Loot/Meds" })
		Section:Slider({ Name = "Food", Min = 0, Max = 10, Default = 2, Flag = "Misc/Loot/Food" })
		Section:Slider({ Name = "Drinks", Min = 0, Max = 10, Default = 2, Flag = "Misc/Loot/Drinks" })
		Section:Slider({ Name = "Spare Guns", Min = 0, Max = 5, Default = 0, Tooltip = "Extra guns to carry in your bags, to sell or hand out.", Flag = "Misc/Loot/SpareGuns" })
		Section:Slider({ Name = "Grab Delay", Min = 0.2, Max = 3, Default = 0.6, Decimals = 1, Suffix = "s", Flag = "Misc/Loot/Delay" })
	end

	--@ auto consume
	do
		local Section = Tab:Section({ Name = "Auto Consume", Icon = "check", Side = 2 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Auto Consume",
			Description = "Eats, drinks and heals for you when a bar drops low enough.",
			Flag = "Misc/Consume/Enabled",
		})
		Enabled:Settings():Toggle({ Name = "Notify On Use", Default = true, Tooltip = "A notification each time something is used.", Flag = "Misc/Consume/Notify" })

		Section:Slider({ Name = "Drink Below", Min = 5, Max = 95, Default = 40, Suffix = "%", Tooltip = "Drinks when hydration drops under this.", Flag = "Misc/Consume/Drink", DependsOn = Enabled })
		Section:Slider({ Name = "Eat Below", Min = 5, Max = 95, Default = 40, Suffix = "%", Tooltip = "Eats when energy drops under this.", Flag = "Misc/Consume/Eat", DependsOn = Enabled })
		Section:Slider({ Name = "Heal Below", Min = 5, Max = 95, Default = 50, Suffix = "%", Tooltip = "Heals when health drops under this.", Flag = "Misc/Consume/Heal", DependsOn = Enabled })
		Section:Toggle({
			Name = "Use Medical Too",
			Default = false,
			Description = "Heals with bandages and medical items, not only food and drink.",
			Flag = "Misc/Consume/Medical",
			DependsOn = Enabled,
		})
	end

	--@ inventory actions
	do
		local Section = Tab:Section({ Name = "Actions", Icon = "reset", Side = 2 })
		Section:Button({
			Name = "Drop Everything",
			Confirm = "Drop all items?",
			Callback = function()
				Game.Inventory.DumpAll()
			end,
		})
	end
end
