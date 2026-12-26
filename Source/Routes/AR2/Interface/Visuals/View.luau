local Base = require("@core/Base")

-- What your camera shows and how you look to yourself: camera options, screen effects taken away, free cam, and your
-- body, costume and weapon colours. Read by Features/Visuals/World.luau, Cosmetics.luau and Features/Misc/Movement.luau.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "View",
		Icon = "cube",
	})

	local Materials = {
		"SmoothPlastic", "Plastic", "Neon", "ForceField", "Glass", "Metal", "DiamondPlate", "Foil", "Ice", "Marble",
		"Granite", "Slate", "Pebble", "Wood", "Concrete", "Brick",
	}

	--@ camera
	do
		local Section = Tab:Section({ Name = "Camera", Icon = "target", Side = 1 })

		local Fov = Section:Toggle({ Name = "Field of View", Default = false, Tooltip = "Replaces the game's FoV setting, aiming still zooms from it.", Flag = "World/FOV/Enabled" })
		Section:Slider({ Name = "FoV", Min = 60, Max = 120, Default = 90, Suffix = "°", Tooltip = "Your field of view when not aiming.", Flag = "World/FOV/Amount" })
		Section:Toggle({
			Name = "Zoom",
			Default = false,
			KeybindMode = "Hold",
			KeybindName = "Zoom",
			Tooltip = "Zooms the view in. Click the box beside it to give it a key: it zooms while you hold the key. Right click the box to make the key switch it on and off instead.",
			Needs = "Hooks", Flag = "World/Zoom/Enabled",
		})
		Section:Slider({ Name = "Zoom Level", Min = 1.5, Max = 10, Default = 3, Decimals = 1, Suffix = "x", Tooltip = "How much closer things look. 3x shows a third as much of the view.", Needs = "Hooks", Flag = "World/Zoom/Amount" })

		Section:Segmented({ Name = "Zoom Transition", Options = { "Smooth", "Instant" }, Default = "Smooth", Tooltip = "Smooth eases in and out over about half a second. Instant jumps straight there.", Needs = "Hooks", Flag = "World/Zoom/Transition" })
		Section:Toggle({
			Name = "Third Person Lock",
			Default = false,
			KeybindName = "Third Person",
			Tooltip = "Keeps the camera out of first person, aiming included. Scopes still zoom in. The game still reports that you are out of first person, which Hardcore servers may notice.",
			Needs = "Upvalues", Flag = "Misc/ThirdPerson",
		})
	end

	--@ removals
	do
		local Section = Tab:Section({ Name = "Removals", Icon = "layout", Side = 1 })

		Section:Toggle({ Name = "No Camera Shake", Default = false, Tooltip = "Removes the flinch from nearby shots and the jump and landing bob.", Needs = "Upvalues", Flag = "World/NoShake" })

		Section:Toggle({ Name = "No Flinch", Default = false, Tooltip = "Your view and arms no longer jolt from hits and nearby shots.", Needs = "Hooks", Flag = "Misc/Actions/NoFlinch" })

		Section:Toggle({ Name = "No Blur", Default = false, Tooltip = "Removes the damage, menu and radial menu blur.", Flag = "World/NoBlur" })
		Section:Toggle({ Name = "No Bloom", Default = false, Tooltip = "Removes the glow around bright lights.", Flag = "World/NoBloom" })
		Section:Toggle({ Name = "No Sun Rays", Default = false, Tooltip = "Removes the rays from the sun.", Flag = "World/NoSunRays" })
		Section:Toggle({ Name = "No Damage Flash", Default = false, Tooltip = "Removes the washed out colour and blur when you are hit.", Flag = "World/NoDamageFlash" })
		Section:Toggle({ Name = "No Water Blur", Default = false, Tooltip = "Removes the blur and tint when your camera is under water.", Flag = "World/NoWater" })
	
	end

	--@ free cam
	do
		local Section = Tab:Section({ Name = "Free Cam", Icon = "globe", Side = 1 })

		Section:Toggle({ Name = "Free Cam", Default = false, KeybindName = "Free Cam", Tooltip = "Fly the camera with W A S D, Space and Left Control while your character stays where it is. Shift is faster.", Flag = "Misc/FreeCam/Enabled" })

		Section:Slider({ Name = "Speed", Min = 10, Max = 200, Default = 50, Suffix = "st/s", Flag = "Misc/FreeCam/Speed" })

		Section:Slider({ Name = "Shift Multiplier", Min = 1.5, Max = 20, Default = 3, Decimals = 1, Suffix = "x", Flag = "Misc/FreeCam/Boost" })

		Section:Slider({ Name = "Smoothing", Min = 0, Max = 1, Default = 0.3, Decimals = 2, Flag = "Misc/FreeCam/Smoothing" })
	end

	--@ body
	do
		local Section = Tab:Section({ Name = "Character", Icon = "smile", Side = 2 })

		local Body = Section:Toggle({
			Name = "Recolor Body",
			Default = false,
			Color = Color3.fromRGB(255, 120, 200),
			Tooltip = "Paints your character one color. A costume takes over from this.",
			Flag = "Cosmetics/Body/Enabled",
		})
		Section:Toggle({
			Name = "Rainbow",
			Default = false,
			Tooltip = "Cycles the color through the rainbow.",
			Flag = "Cosmetics/Body/Rainbow",
		})
		Section:Toggle({
			Name = "Clothes And Hair",
			Default = true,
			Tooltip = "Paints your clothes, gear and hair too, not only the skin.",
			Flag = "Cosmetics/Body/Clothes",
		})
		Section:Dropdown({
			Name = "Material",
			Options = Materials,
			Default = "SmoothPlastic",
			Multi = false,
			MaxRows = 8,
			Tooltip = "Neon glows, ForceField shimmers, Glass is see-through.",
			Flag = "Cosmetics/Body/Material",
		})
		Section:Slider({
			Name = "Transparency",
			Min = 0,
			Max = 0.95,
			Default = 0,
			Decimals = 2,
			Tooltip = "How see-through your body is.",
			Flag = "Cosmetics/Body/Transparency",
		})
	end

	--@ costume
	do
		local Section = Tab:Section({ Name = "Costume", Icon = "smile", Side = 2 })

		local Steve = Section:Toggle({
			Name = "Steve",
			Default = false,
			Tooltip = "Hides your body and puts a Steve model over it. Your hitbox and what other players see do not change.",
			Flag = "Cosmetics/Steve",
		})
		Section:Slider({
			Name = "Size",
			Min = 0.5,
			Max = 2,
			Default = 1,
			Decimals = 2,
			Suffix = "x",
			Tooltip = "The model is fitted to your height first. This is on top of that.",
			Flag = "Cosmetics/Steve/Size",
		})
		Section:Slider({
			Name = "Height",
			Min = -3,
			Max = 3,
			Default = 0,
			Decimals = 1,
			Suffix = " st",
			Tooltip = "Moves the model up or down.",
			Flag = "Cosmetics/Steve/Height",
		})
	end

	--@ gun
	do
		local Section = Tab:Section({ Name = "Weapon", Icon = "target", Side = 2 })

		local Gun = Section:Toggle({
			Name = "Recolor Weapon",
			Default = false,
			Color = Color3.fromRGB(80, 200, 255),
			Tooltip = "Paints the weapon you are holding, guns and melee alike.",
			Flag = "Cosmetics/Gun/Enabled",
		})
		Section:Toggle({
			Name = "Rainbow",
			Default = false,
			Tooltip = "Cycles the color through the rainbow.",
			Flag = "Cosmetics/Gun/Rainbow",
		})
		Section:Toggle({
			Name = "Plain Color",
			Default = true,
			Tooltip = "Takes the weapon's textures off while this is on, so the color is the only thing you see. With it off the color only tints the textures.",
			Flag = "Cosmetics/Gun/Plain",
		})
		Section:Dropdown({
			Name = "Material",
			Options = Materials,
			Default = "Neon",
			Multi = false,
			MaxRows = 8,
			Tooltip = "Neon glows, ForceField shimmers, Glass is see-through.",
			Flag = "Cosmetics/Gun/Material",
		})
		Section:Slider({
			Name = "Transparency",
			Min = 0,
			Max = 0.95,
			Default = 0,
			Decimals = 2,
			Tooltip = "How see-through the weapon is.",
			Flag = "Cosmetics/Gun/Transparency",
		})
	end
end
