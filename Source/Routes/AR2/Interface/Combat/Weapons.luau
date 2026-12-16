local Base = require("@core/Base")

-- Guns, ammo and grenades. Targets for grenades come from Aim > Selection.
-- How No Spread works is written where it is done, in Routes/AR2/Hooks.luau.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Weapons",
		Icon = "bullet",
	})

	--@ guns
	do
		local Section = Tab:Section({ Name = "Gun Mods", Icon = "bullet", Side = 1 })

		Section:Toggle({
			Name = "Shoot From Inventory",
			Default = false,
			KeybindName = "Shoot From Inventory",
			Description = "With no gun in your hands, the fire button shoots a gun you carry without taking it out. A melee weapon still swings. The server may refuse these shots.",
			Warning = true,
			Flag = "Combat/Guns/FromInventory",
		})
		local LoadTargets = Section:Toggle({
			Name = "Load Far Targets",
			Default = false,
			Description = "Shooting at someone far away builds the map around them and draws their character as if near, for a while. How often the server updates where they are is up to it.",
			Flag = "Combat/Guns/LoadTargets",
		})
		LoadTargets:Settings():Slider({
			Name = "Keep Loaded",
			Min = 5,
			Max = 60,
			Default = 15,
			Suffix = " s",
			Tooltip = "How long after your last shot at them.",
			Flag = "Combat/Guns/LoadTargets/Time",
		})
		local NoRecoil = Section:Toggle({
			Name = "No Recoil",
			Default = false,
			Description = "Removes the kick your gun and camera get when you fire.",
			Flag = "Combat/Guns/NoRecoil",
		})
		-- a partial cut, only meaningful while No Recoil is off
		Section:Slider({
			Name = "Recoil Reduction",
			Min = 0,
			Max = 100,
			Default = 0,
			Suffix = "%",
			Tooltip = "Cuts the kick by this share instead of removing it.",
			Flag = "Combat/Guns/RecoilReduction",
			DependsOn = function()
				return not NoRecoil.Value
			end,
		})
		Section:Toggle({
			Name = "No Spread",
			Default = false,
			Description = "Bullets go where you aim, moving or not. Shotgun pellets still fan out.",
			Flag = "Combat/Guns/NoSpread",
		})
		Section:Toggle({
			Name = "Always Head",
			Default = false,
			Description = "Shots on a player or zombie count as headshots.",
			Flag = "Combat/Guns/AlwaysHead",
		})
		local Instant = Section:Toggle({
			Name = "Instant Hit",
			Default = false,
			Description = "Bullets land the moment you fire. The server is told about the hit after, see Match Travel Time.",
			Flag = "Combat/Guns/InstantHit",
		})
		local Match = Section:Toggle({
			Name = "Match Travel Time",
			Default = true,
			Description = "Holds the hit back from the server until the bullet would really have got there, so it does not arrive too fast. Damage numbers and the kill come that much later, the impact on your screen does not.",
			Flag = "Combat/Guns/InstantDelay",
			DependsOn = Instant,
		})
		Section:Slider({
			Name = "Travel Time",
			Min = 10,
			Max = 100,
			Default = 100,
			Suffix = "%",
			Tooltip = "How much of the flight the hit is held for. The server may refuse a hit with too little.",
			Flag = "Combat/Guns/InstantDelay/Share",
			-- a plain DependsOn = Match would leave it up with its toggle hidden
			DependsOn = function()
				return Instant.Value and Match.Value
			end,
		})
		local Wallbang = Section:Toggle({
			Name = "Wallbang",
			Default = false,
			Description = "Shots go through walls when a player or zombie is behind them. Missed shots still hit walls. The server may reject hits through walls.",
			Flag = "Combat/Guns/Wallbang",
		})
		Wallbang:Settings():Slider({
			Name = "Max Walls",
			Min = 1,
			Max = 20,
			Default = 8,
			Tooltip = "The most walls one shot goes through. A path with more is left as a normal shot.",
			Flag = "Combat/Guns/Wallbang/Max",
		})
		local Manipulation = Section:Toggle({
			Name = "Manipulation",
			Default = false,
			Description = "When a silent aim shot is blocked, it starts beside, above or below your head, where the way is clear. Targets behind cover it can reach are picked too. The server may refuse it.",
			Flag = "Combat/Guns/Manipulation",
		})
		Section:Slider({ Name = "Shift", Min = 1.5, Max = 10.5, Default = 4.5, Decimals = 1, Suffix = "st", Flag = "Combat/Guns/ManipulationRange", DependsOn = Manipulation })
		Section:Toggle({
			Name = "All Fire Modes",
			Default = false,
			Description = "Every gun can switch between semi, burst and automatic. The server may not agree with modes a gun does not have.",
			Flag = "Combat/Guns/AllFireModes",
		})
		Section:Toggle({
			Name = "Always Suppressed",
			Default = false,
			Tooltip = "No tracer and a quieter sound on your screen.",
			Flag = "Combat/Guns/Suppressed",
		})
	end

	--@ ammo
	do
		local Section = Tab:Section({ Name = "Ammo", Icon = "cube", Side = 2 })

		Section:Toggle({ Name = "Instant Reload", Default = false, Tooltip = "Finishes a reload straight away.", Flag = "Combat/Guns/InstantReload" })
		Section:Toggle({ Name = "Auto Reload", Default = false, Tooltip = "Reloads by itself when your gun runs empty.", Flag = "Combat/Guns/AutoReload" })
		Section:Toggle({
			Name = "Keep Firing",
			Default = true,
			Tooltip = "Holding the fire button on an automatic gun keeps shooting after a reload, without letting go.",
			Flag = "Combat/Guns/KeepFiring",
		})

		local Fill = Section:Toggle({
			Name = "Auto Fill Mags",
			Default = false,
			Description = "Fills empty magazines from the ammo you carry.",
			Flag = "Combat/Guns/AutoFillMags",
		})
		Section:Slider({
			Name = "Minimum Rounds",
			Min = 1,
			Max = 60,
			Default = 10,
			Description = "A magazine is only filled when at least this many rounds would go into it.",
			Flag = "Combat/Guns/MinFillRounds",
			DependsOn = Fill,
		})
		Section:Toggle({
			Name = "Grab Ground Ammo",
			Default = false,
			Description = "Picks up ammo within reach when you have room for it.",
			Flag = "Combat/Guns/GrabAmmo",
		})
	end

	--@ grenades
	do
		local Section = Tab:Section({ Name = "Grenades", Icon = "bomb", Side = 1, Collapsible = true })

		local Throw = Section:Toggle({
			Name = "Throw Aim",
			Default = false,
			Description = "Lands grenades on the selected target, leading it while it runs.",
			Flag = "Combat/Grenades/ThrowAim",
		})
		Throw:Settings():Slider({
			Name = "Aim Hold Tail",
			Min = 0,
			Max = 1,
			Default = 0.4,
			Decimals = 2,
			Suffix = "s",
			Tooltip = "How long the aim is kept after you let go.",
			Flag = "Combat/Grenades/HoldTail",
		})
		Section:Slider({
			Name = "Range",
			Min = 10,
			Max = 150,
			Default = 60,
			Suffix = "st",
			Tooltip = "Only targets this close are aimed at.",
			Flag = "Combat/Grenades/Range",
			DependsOn = Throw,
		})
		Section:Slider({
			Name = "Tolerance",
			Min = 1,
			Max = 10,
			Default = 2,
			Suffix = "st",
			Tooltip = "Only aimed when the simulated landing is this close to the target.",
			Flag = "Combat/Grenades/Tolerance",
			DependsOn = Throw,
		})
	end
end
