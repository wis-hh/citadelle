local Base = require("@core/Base")

-- Spread Compensation and Match Moving Spread were removed:
--  * the spread of a shot comes from Random.new(ShotSeed * 10000) where ShotSeed is workspace:GetServerTimeNow() read
--    inside Bullets.Fire, so the spread is not known before the shot is aimed. No Spread already gives the narrowest cone.
--  * Bullets.Fire works the spread out from the same MoveBloom byte it reports in BulletFired, so the reported and
--    real moving spread always match already.

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Guns",
		Icon = "bullet",
	})

	local Mods = Tab:Section({ Name = "Gun Modifications", Side = 1 })

	Mods:Toggle({
		Name = "No Recoil",
		Default = false,
		Description = "Removes the kick your gun and camera get when you fire.",
		Flag = "Combat/Guns/NoRecoil",
	})
	Mods:Slider({
		Name = "Recoil Reduction",
		Min = 0,
		Max = 100,
		Default = 0,
		Suffix = "%",
		Description = "Cuts the kick by this share. No Recoil removes all of it.",
		Flag = "Combat/Guns/RecoilReduction",
	})
	Mods:Toggle({
		Name = "No Spread",
		Default = false,
		Description = "Narrows the bullet spread to the tightest the game allows, as if you were aiming down sights.",
		Flag = "Combat/Guns/NoSpread",
	})
	Mods:Toggle({
		Name = "All Fire Modes",
		Default = false,
		Description = "Lets every gun switch between semi, burst and automatic. The server may not agree with modes a gun does not have.",
		Flag = "Combat/Guns/AllFireModes",
	})
	Mods:Toggle({
		Name = "Always Suppressed",
		Default = false,
		Description = "Your shots are treated as suppressed on your screen: no tracer, quieter sound.",
		Flag = "Combat/Guns/Suppressed",
	})
	Mods:Toggle({
		Name = "Vehicle Equip",
		Default = false,
		Description = "Lets you take out a gun while seated in a vehicle (sitting down still puts it away, equip it again). Only the game's own check is lifted, the server may still refuse.",
		Flag = "Combat/Guns/VehicleEquip",
	})

	local Ballistics = Tab:Section({ Name = "Ballistics", Side = 2 })

	Ballistics:Toggle({
		Name = "Always Head",
		Default = false,
		Description = "Any shot that hits a player or zombie counts as a headshot, even if it landed on the body or only grazed them.",
		Flag = "Combat/Guns/AlwaysHead",
	})

	local Ammo = Tab:Section({ Name = "Ammo", Side = 1 })

	Ammo:Toggle({
		Name = "Instant Reload",
		Default = false,
		Description = "Finishes a reload straight away.",
		Flag = "Combat/Guns/InstantReload",
	})
	Ammo:Toggle({
		Name = "Auto Reload",
		Default = false,
		Description = "Reloads by itself when your gun runs empty.",
		Flag = "Combat/Guns/AutoReload",
	})
	local Fill = Ammo:Toggle({
		Name = "Auto Fill Mags",
		Default = false,
		Description = "Fills your empty magazines from the ammo you carry.",
		Flag = "Combat/Guns/AutoFillMags",
	})
	Ammo:Slider({
		Name = "Minimum Rounds",
		Min = 1,
		Max = 60,
		Default = 10,
		Suffix = "rounds",
		Description = "A magazine is only filled when at least this many rounds would go into it.",
		Flag = "Combat/Guns/MinFillRounds",
		DependsOn = Fill,
	})
	Ammo:Toggle({
		Name = "Grab Ground Ammo",
		Default = false,
		Description = "Picks up ammo lying on the ground within reach, one item at a time, when your inventory has room for it.",
		Flag = "Combat/Guns/GrabAmmo",
	})

	local Melee = Tab:Section({ Name = "Melee", Side = 2 })

	Melee:Toggle({
		Name = "Melee Aura",
		Default = false,
		Description = "Swings your equipped melee weapon by itself whenever a target is within reach (Combat > Selection checks apply, zombies with Include Zombies).",
		Flag = "Combat/Melee/Aura",
	})
	local Reach = Melee:Toggle({
		Name = "Long Reach (spoof origin)",
		Default = false,
		Description = "Your swings hit the nearest target within Reach Studs, and the hit is reported as a ray that starts Reported Gap studs in front of it. The server may check the distance.",
		Flag = "Combat/Melee/Reach",
	})
	Melee:Slider({
		Name = "Reach Studs",
		Min = 4,
		Max = 30,
		Default = 12,
		Suffix = "studs",
		Description = "How far from you a target can be hit.",
		Flag = "Combat/Melee/ReachStuds",
		DependsOn = Reach,
	})
	Melee:Slider({
		Name = "Reported Gap",
		Min = 0,
		Max = 10,
		Default = 3,
		Suffix = "studs",
		Description = "How far in front of the target the reported hit ray starts.",
		Flag = "Combat/Melee/ReportedGap",
		DependsOn = Reach,
	})
	Melee:Toggle({
		Name = "Shove Aura",
		Default = false,
		Description = "Shoves the nearest target within shoving range (about 4 studs) for you, turned towards it.",
		Flag = "Combat/Melee/ShoveAura",
	})

	local Grenades = Tab:Section({ Name = "Grenades", Side = 1 })

	local Throw = Grenades:Toggle({
		Name = "Throw Aim",
		Default = false,
		Description = "Throws grenades onto the target picked by Combat > Selection, leading it while it runs. The view on screen does not move.",
		Flag = "Combat/Grenades/ThrowAim",
	})
	Grenades:Slider({
		Name = "Aim Hold Tail",
		Min = 0,
		Max = 1,
		Default = 0.4,
		Suffix = "s",
		Description = "How long the aim is kept after you let go, the throw direction is read when the throw animation releases.",
		Flag = "Combat/Grenades/HoldTail",
		DependsOn = Throw,
	})
	Grenades:Slider({
		Name = "Target Range",
		Min = 10,
		Max = 150,
		Default = 60,
		Suffix = "studs",
		Description = "Only targets this close are aimed at.",
		Flag = "Combat/Grenades/Range",
		DependsOn = Throw,
	})
	Grenades:Slider({
		Name = "Landing Tolerance",
		Min = 1,
		Max = 10,
		Default = 2,
		Suffix = "studs",
		Description = "The throw is only aimed when the simulated landing is this close to the target. Out of range or blocked throws are left alone.",
		Flag = "Combat/Grenades/Tolerance",
		DependsOn = Throw,
	})
end
