local Base = require("@core/Base")

-- Guns, ammo, melee and grenades. Targets for melee and grenades come from Aim > Selection.
-- Spread Compensation and Match Moving Spread were removed:
--  * the spread of a shot comes from Random.new(ShotSeed * 10000) where ShotSeed is workspace:GetServerTimeNow() read
--    inside Bullets.Fire, so the spread is not known before the shot is aimed. No Spread already gives the narrowest cone.
--  * Bullets.Fire works the spread out from the same MoveBloom byte it reports in BulletFired, so the reported and
--    real moving spread always match already.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Weapons",
		Icon = "bullet",
	})

	--@ guns
	do
		local Section = Tab:Section({ Name = "Gun Mods", Icon = "bullet", Side = 1 })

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
			Description = "The tightest spread the game allows, as if aiming down sights.",
			Flag = "Combat/Guns/NoSpread",
		})
		Section:Toggle({
			Name = "Always Head",
			Default = false,
			Description = "Shots on a player or zombie count as headshots.",
			Flag = "Combat/Guns/AlwaysHead",
		})
		Section:Toggle({
			Name = "Instant Hit",
			Default = false,
			Description = "Bullets land on the next frame instead of flying, with the same drop. The server may notice hits that arrive too fast.",
			Flag = "Combat/Guns/InstantHit",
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
		Section:Toggle({
			Name = "Vehicle Equip",
			Default = false,
			Description = "Take out a gun while seated. Sitting down still puts it away, equip it again once seated.",
			Flag = "Combat/Guns/VehicleEquip",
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

	--@ melee
	do
		local Section = Tab:Section({ Name = "Melee", Icon = "wrench", Side = 2, Collapsible = true })

		Section:Toggle({
			Name = "Melee Aura",
			Default = false,
			Description = "Swings your melee weapon whenever a target is within reach.",
			Flag = "Combat/Melee/Aura",
		})
		Section:Toggle({
			Name = "Shove Aura",
			Default = false,
			Description = "Shoves the nearest target within about 4 studs.",
			Flag = "Combat/Melee/ShoveAura",
		})

		local Reach = Section:Toggle({
			Name = "Long Reach",
			Default = false,
			Description = "Hits targets further away. The server may check the distance.",
			Flag = "Combat/Melee/Reach",
		})
		Section:Number({
			Name = "Reach",
			Min = 4,
			Max = 30,
			Step = 1,
			Default = 12,
			Suffix = " st",
			Tooltip = "How far from you a target can be hit.",
			Flag = "Combat/Melee/ReachStuds",
			DependsOn = Reach,
		})
		Section:Number({
			Name = "Reported Gap",
			Min = 0,
			Max = 10,
			Step = 0.5,
			Default = 3,
			Suffix = " st",
			Tooltip = "How far in front of the target the reported hit starts.",
			Flag = "Combat/Melee/ReportedGap",
			DependsOn = Reach,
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
