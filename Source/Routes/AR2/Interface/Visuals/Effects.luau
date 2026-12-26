local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")

-- What is drawn around your shots: the crosshair and hit marker, bullet tracers, hit messages and hit sounds. Read by
-- Features/Visuals/Crosshair.luau and Features/Combat/Tracers.luau and HitNotify.luau.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Effects",
		Icon = "bullet",
	})

	local Enabled -- the crosshair's

	--@ tracers
	do
		local Section = Tab:Section({ Name = "Bullet Tracers", Icon = "bullet", Side = 2, Needs = "Drawing" })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			KeybindName = "Bullet Tracers",
			Tooltip = "A beam from your gun to where each bullet lands.",
			Flag = "Combat/Tracers/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Segmented({ Name = "Origin", Options = { "Gun", "Camera" }, Default = "Gun", Tooltip = "Where the tracer starts.", Flag = "Combat/Tracers/Origin" })
		Settings:Toggle({ Name = "Hit Only", Default = false, Tooltip = "Only shots that hit someone.", Flag = "Combat/Tracers/HitOnly" })
		Settings:Toggle({ Name = "Hit Color", Default = false, Color = Color3.fromRGB(255, 70, 70), Tooltip = "Hits use this color instead.", Flag = "Combat/Tracers/HitColor" })

		local Style = Section:Dropdown({
			Name = "Style",
			Options = {
				"Plasma", "DNA", "Chain", "Arrow Stream", "Hearts", "Stars", "Skulls", "Frost", "Matrix", "Equalizer", "Flame",
				"Galaxy", "Solid", "Beam", "Rainbow", "Pulse", "Lightning", "Dashed", "Comet", "Helix", "Arc", "Rings",
			},
			Default = "Beam",
			Multi = false,
			MaxRows = 10,
			Tooltip = "Plasma through Galaxy are pictures that scroll toward the target (Flame and Galaxy keep their own colors). Solid is a plain line seen through walls. Beam, Rainbow and Pulse are glowing beams, Lightning crackles, Helix and Arc bend, Dashed and Rings march, Comet flies.",
			Flag = "Combat/Tracers/Style",
		})
		-- these only show for the styles they change
		local function WithTracers(Option, Wanted)
			return function()
				if Wanted then
					return table.find(Wanted, Option.Value) ~= nil
				end
				return Option.Value == true
			end
		end

		Section:Toggle({ Name = "Taper", Default = true, Tooltip = "The beam gets thinner toward the gun.", Flag = "Combat/Tracers/Taper", DependsOn = WithTracers(Style, { "Beam" }) })
		Section:Slider({
			Name = "Comet Speed",
			Min = 50,
			Max = 1500,
			Default = 500,
			Suffix = " st/s",
			Tooltip = "How fast the comet flies.",
			Flag = "Combat/Tracers/Speed",
			DependsOn = WithTracers(Style, { "Comet" }),
		})
		Section:Slider({
			Name = "Motion Speed",
			Min = 50,
			Max = 1500,
			Default = 500,
			Suffix = " st/s",
			Tooltip = "How fast the pattern moves or spins.",
			Flag = "Combat/Tracers/DashSpeed",
			DependsOn = WithTracers(Style, { "Plasma", "DNA", "Chain", "Arrow Stream", "Hearts", "Stars", "Skulls", "Frost", "Matrix", "Equalizer", "Flame", "Galaxy", "Dashed", "Pulse", "Helix", "Rings" }),
		})
		Section:Slider({ Name = "Thickness", Min = 1, Max = 5, Default = 2, Suffix = "px", Tooltip = "How thick the tracer is.", Flag = "Combat/Tracers/Thickness" })
		Section:Slider({
			Name = "Lifetime",
			Min = 0.1,
			Max = 5,
			Default = 1.5,
			Decimals = 1,
			Suffix = "s",
			Tooltip = "How long a tracer stays.",
			Flag = "Combat/Tracers/Lifetime",
		})
		Section:Slider({
			Name = "Fade",
			Min = 0,
			Max = 2,
			Default = 0.5,
			Decimals = 1,
			Suffix = "s",
			Tooltip = "How long it takes to fade out at the end.",
			Flag = "Combat/Tracers/Fade",
		})

		local Impact = Section:Toggle({ Name = "Impact Marker", Default = false, Tooltip = "Marks the spot where the bullet landed.", Flag = "Combat/Tracers/Impact" })
		Section:Slider({ Name = "Marker Size", Min = 2, Max = 20, Default = 6, Suffix = "px", Tooltip = "Size of the impact mark.", Flag = "Combat/Tracers/ImpactSize" })
	end

	--@ kill feed preview
	do
		local Section = Tab:Section({ Name = "Kill Feed Preview", Icon = "target", Side = 1 })

		local Name

		-- picking someone fills the name in
		Section:PlayerList({
			Name = "Players",
			Actions = {},
			Height = 4 * 30 + 4,
			Empty = "No one else is here",
			NoSave = true,
			OnSelect = function(Player)
				if Player then
					Name:Set(Game.ShownName(Player))
				end
			end,
		})

		Name = Section:Textbox({ Name = "Name", Placeholder = "Player", Tooltip = "The other player in the line.", Flag = "Visuals/KillFeed/Name" })
		local Distance = Section:Textbox({ Name = "Distance", Placeholder = "100", Tooltip = "In studs. Left blank or not a number, it is 100.", Flag = "Visuals/KillFeed/Distance" })
		Section:Segmented({ Name = "Line", Options = { "You Killed", "Killed You" }, Default = "You Killed", Tooltip = "Whether you got them or they got you.", Flag = "Visuals/KillFeed/Line" })

		-- Features/Visuals/KillFeed.luau writes the line. The boxes are read as they are, typed in or not yet confirmed.
		Section:Button({
			Name = "Show Kill",
			Callback = function()
				if Game.ShowFakeKill then
					Game.ShowFakeKill(Name.Instance.Text, Distance.Instance.Text)
				end
			end,
		})
	end

	--@ hit notifications
	do
		local Section = Tab:Section({ Name = "Hits", Icon = "check", Side = 2 })
		Section:Toggle({
			Name = "Hit Notifications",
			Default = false,
			Tooltip = "Who you hit, the damage, their estimated health left and the distance.",
			Needs = "Upvalues", Flag = "Combat/Visuals/HitNotify",
		})
		Section:Toggle({
			Name = "Rejected Shots",
			Default = true,
			Tooltip = "Tells you when a hit on a player got no answer from the server, so you know it did not count.",
			Needs = { "Hooks", "Upvalues" }, Flag = "Combat/Visuals/RejectNotify",
		})
		Section:Toggle({
			Name = "Shot Log",
			Default = false,
			Tooltip = "A panel of your last hits and rejected shots. Drag it while the menu is open.",
			Needs = "Upvalues", Flag = "Combat/Visuals/ShotLog",
		})
		-- made here, on the menu's own thread; Features/Combat/HitNotify.luau only adds to it
		Base.ShotFeed = Base.Window:Feed({
			Title = "Shot Log",
			Icon = "target",
			Empty = "No shots yet",
			Shown = function()
				return Base.Flags["Combat/Visuals/ShotLog"].Value == true
			end,
		})
	end

	--@ hit sounds
	do
		local Section = Tab:Section({ Name = "Hit Sounds", Icon = "target", Side = 2 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Hit Sounds",
			Tooltip = "A sound whenever one of your bullets hits a player or a zombie.",
			Flag = "Combat/HitSound/Enabled",
		})
		Section:Toggle({
			Name = "Instant",
			Default = true,
			Tooltip = "Plays the moment your bullet lands, as soon as the game's own hit sound would. Off waits for the server to confirm the hit, which is later by your ping, but a hit the server rejects stays silent.",
			Needs = "Upvalues", Flag = "Combat/HitSound/Instant",
		})
		Section:Toggle({
			Name = "Replace Game Sound",
			Default = true,
			Tooltip = "Silences the game's own hit sound so only yours plays.",
			Needs = "Hooks", Flag = "Combat/HitSound/Replace",
		})

		local Names = { table.unpack(Game.HitSounds.Names) }
		table.insert(Names, "Custom")

		local Others = { "Same As Body", table.unpack(Names) }

		Section:Dropdown({
			Name = "Sound",
			Options = Names,
			Default = "Neverlose",
			Multi = false,
			MaxRows = 10,
			Tooltip = "The sound for a normal hit. Custom plays the asset id below.",
			Flag = "Combat/HitSound/Body",
		})
		Section:Dropdown({
			Name = "Head Sound",
			Options = Others,
			Default = "Same As Body",
			Multi = false,
			MaxRows = 10,
			Tooltip = "A different sound for headshots.",
			Flag = "Combat/HitSound/Head",
		})
		Section:Dropdown({
			Name = "Limb Sound",
			Options = Others,
			Default = "Same As Body",
			Multi = false,
			MaxRows = 10,
			Tooltip = "A different sound for hits on arms and legs.",
			Flag = "Combat/HitSound/Limb",
		})
		Section:Textbox({
			Name = "Custom Asset",
			Placeholder = "Roblox sound asset id",
			Default = "",
			Tooltip = "Used by every slot set to Custom.",
			Flag = "Combat/HitSound/Custom",
		})
		Section:Slider({
			Name = "Volume",
			Min = 0.1,
			Max = 5,
			Default = 1,
			Decimals = 1,
			Tooltip = "How loud it is.",
			Flag = "Combat/HitSound/Volume",
		})
		Section:Slider({
			Name = "Pitch",
			Min = 0.5,
			Max = 2,
			Default = 1,
			Decimals = 2,
			Suffix = "x",
			Tooltip = "Speeds the sound up or slows it down.",
			Flag = "Combat/HitSound/Pitch",
		})
		Section:Button({
			Name = "Preview",
			Tooltip = "Plays the body sound once.",
			Callback = function()
				if Game.HitSoundPreview then
					Game.HitSoundPreview("Body")
				end
			end,
		})
	end

	--@ shape
	do
		local Section = Tab:Section({ Name = "Crosshair", Icon = "target", Side = 1, Needs = "Draws" })

		Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			KeybindName = "Crosshair",
			Tooltip = "Draws your own crosshair on the screen.",
			Flag = "Visuals/Crosshair/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Segmented({
			Name = "Position",
			Options = { "Center", "Mouse" },
			Default = "Center",
			Tooltip = "Screen centre or your mouse.",
			Flag = "Visuals/Crosshair/Position",
		})
		Settings:Toggle({ Name = "Hide Game Crosshair", Default = true, Tooltip = "Hides the game's own crosshair while yours is on.", Needs = "Hooks", Flag = "Visuals/Crosshair/HideGame" })
		Settings:Toggle({ Name = "Outline", Default = true, Tooltip = "A dark border for any background.", Flag = "Visuals/Crosshair/Outline" })
		Settings:Toggle({ Name = "Rainbow", Default = false, Tooltip = "Cycles colors instead of the swatch.", Flag = "Visuals/Crosshair/Rainbow" })

		local Style = Section:Segmented({
			Name = "Style",
			Options = { "Cross", "Star", "Triangle", "Circle" },
			Default = "Cross",
			Tooltip = "The shape of the crosshair.",
			Flag = "Visuals/Crosshair/Style",
		})
		Section:Slider({ Name = "Length", Min = 2, Max = 40, Default = 8, Suffix = "px", Tooltip = "How long each line is.", Flag = "Visuals/Crosshair/Length" })
		Section:Slider({ Name = "Gap", Min = 0, Max = 40, Default = 4, Suffix = "px", Tooltip = "Space between the centre and the lines.", Flag = "Visuals/Crosshair/Gap" })
		Section:Slider({ Name = "Thickness", Min = 1, Max = 6, Default = 2, Suffix = "px", Tooltip = "How thick the lines are.", Flag = "Visuals/Crosshair/Thickness" })
		Section:Toggle({ Name = "Center Dot", Default = true, Tooltip = "A dot in the middle.", Flag = "Visuals/Crosshair/Dot" })
		Section:Toggle({ Name = "T Style", Default = false, Tooltip = "Leaves out the top line.", Flag = "Visuals/Crosshair/TStyle", DependsOn = Style, DependsValue = "Cross" })
	end

	--@ motion
	do
		local Section = Tab:Section({ Name = "Crosshair Motion", Icon = "reset", Side = 1, Needs = "Draws" })

		local Rotation = Section:Dropdown({
			Name = "Rotation",
			Options = { "Off", "Constant", "On Shoot", "Swing" },
			Default = "Off",
			Multi = false,
			Tooltip = "Spins all the time, while you shoot, or swings back and forth.",
			Flag = "Visuals/Crosshair/Rotation",
		})
		Section:Slider({
			Name = "Rotation Speed",
			Min = 10,
			Max = 720,
			Default = 120,
			Suffix = "°/s",
			Tooltip = "How fast it turns.",
			Flag = "Visuals/Crosshair/Speed",
			DependsOn = Rotation,
			DependsValue = { "Constant", "On Shoot", "Swing" },
		})
		Section:Toggle({ Name = "Pulse", Default = false, Tooltip = "The gap breathes in and out.", Flag = "Visuals/Crosshair/Pulse" })

		Section:Divider({ Text = "Dynamic" })
		Section:Toggle({ Name = "Follow Spread", Default = true, Tooltip = "The gap grows with your gun's real spread.", Flag = "Visuals/Crosshair/Spread" })
		Section:Toggle({ Name = "Kick When Firing", Default = true, Tooltip = "Opens up for a moment while you shoot.", Flag = "Visuals/Crosshair/Kick" })
	end

	--@ hit effects
	do
		local Section = Tab:Section({ Name = "Hit Marker", Icon = "check", Side = 1, Needs = "Draws" })

		local Marker = Section:Toggle({
			Name = "Hit Marker",
			Default = true,
			Color = Color3.fromRGB(255, 70, 70),
			Tooltip = "Four glowing marks snap out when a bullet hits someone.",
			Flag = "Visuals/Crosshair/HitMarker",
		})
		Section:Toggle({ Name = "Flash On Hit", Default = true, Tooltip = "The crosshair takes the hit color for a moment.", Flag = "Visuals/Crosshair/Flash" })
		Section:Slider({
			Name = "Duration",
			Min = 0.1,
			Max = 1,
			Default = 0.35,
			Decimals = 2,
			Suffix = "s",
			Tooltip = "How long the hit effects last.",
			Flag = "Visuals/Crosshair/HitTime",
		})
	end
end
