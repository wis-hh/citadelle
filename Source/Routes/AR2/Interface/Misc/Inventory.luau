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

		Section:Toggle({ Name = "Instant Interact", Default = false, Tooltip = "No hold time on interaction prompts.", Flag = "Misc/InstantUse" })

		local Long = Section:Toggle({
			Name = "Long Interact",
			Default = false,
			Description = "Interact from further away. The server may still refuse a distance it does not allow.",
			Flag = "Misc/Interact/Long",
		})
		Section:Slider({ Name = "Reach", Min = 10, Max = 40, Default = 20, Suffix = "st", Tooltip = "How far away you can interact.", Flag = "Misc/Interact/Reach", DependsOn = Long })

		Section:Toggle({ Name = "Interact Through Walls", Default = false, Tooltip = "Prompts stay available behind walls.", Flag = "Misc/Interact/Walls" })
		Section:Toggle({ Name = "No Inventory Blur", Default = false, Tooltip = "Keeps the world sharp behind the inventory.", Flag = "Misc/Interact/NoBlur" })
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
