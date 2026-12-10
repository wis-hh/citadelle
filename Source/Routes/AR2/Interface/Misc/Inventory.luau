local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Inventory",
		Icon = "search",
	})

	--@ interact
	do
		local Section = Tab:Section({ Name = "Interact", Side = 1 })

		Section:Toggle({
			Name = "Instant Interact",
			Default = false,
			Description = "Removes the hold time on interaction prompts.",
			Flag = "Misc/InstantUse",
		})

		local Long = Section:Toggle({
			Name = "Long Interact",
			Default = false,
			Description = "Things can be interacted with from further away. The server may still refuse a distance it does not allow.",
			Flag = "Misc/Interact/Long",
		})
		Section:Slider({
			Name = "Reach",
			Min = 10,
			Max = 40,
			Default = 20,
			Suffix = "studs",
			Flag = "Misc/Interact/Reach",
			DependsOn = Long,
		})

		Section:Toggle({
			Name = "Interact Through Walls",
			Default = false,
			Description = "Prompts stay available when a wall is between you and them.",
			Flag = "Misc/Interact/Walls",
		})
		Section:Toggle({
			Name = "No Inventory Blur",
			Default = false,
			Description = "Keeps the world sharp behind the inventory.",
			Flag = "Misc/Interact/NoBlur",
		})
	end

	--@ auto consume
	do
		local Section = Tab:Section({ Name = "Auto Consume", Side = 2 })

		local Enabled = Section:Toggle({
			Name = "Auto Consume",
			Default = false,
			Description = "Eats, drinks and heals for you when a bar drops low enough.",
			Flag = "Misc/Consume/Enabled",
		})
		Section:Slider({ Name = "Drink Below", Min = 5, Max = 95, Default = 40, Suffix = "%", Flag = "Misc/Consume/Drink", DependsOn = Enabled })
		Section:Slider({ Name = "Eat Below", Min = 5, Max = 95, Default = 40, Suffix = "%", Flag = "Misc/Consume/Eat", DependsOn = Enabled })
		Section:Toggle({
			Name = "Use Medical Too",
			Default = false,
			Description = "Heals with bandages and medical items, not only food and drink that restore health.",
			Flag = "Misc/Consume/Medical",
			DependsOn = Enabled,
		})
		Section:Slider({ Name = "Heal Below", Min = 5, Max = 95, Default = 50, Suffix = "%", Flag = "Misc/Consume/Heal", DependsOn = Enabled })
		Section:Toggle({ Name = "Notify On Use", Default = true, Flag = "Misc/Consume/Notify", DependsOn = Enabled })
	end

	--@ inventory
	do
		local Section = Tab:Section({ Name = "Inventory", Side = 1 })
		Section:Button({ Name = "Dump All (drop inventory)", Confirm = true, Callback = function() Game.Inventory.DumpAll() end })
	end
end
