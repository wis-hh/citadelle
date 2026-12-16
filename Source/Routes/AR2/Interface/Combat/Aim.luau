local HttpService = game:GetService("HttpService")
local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")
local Targeting = require("@core/Targeting")

-- the player list's marks are kept on their own, so that loading a config never changes who is on the list
local Marked = "Citadelle/players.json"

-- Two tabs. Aimbot holds everything that picks or hits a target, Hit Effects what shows and sounds where your shots went: bullet
-- tracers, hit notifications and hit sounds. Each feature is one toggle and its tuning sits behind the toggle's cog, so
-- a tab reads as a list of features. The Selection section says who gets targeted, for silent aim, camera aim, the
-- trigger bot and grenades, and holds the player list: whitelisted people never are, marked ones come first.
-- Not offered: AR2 has no downed state and no safe zones, and the client is never sent other players' health.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Aimbot",
		Icon = "target",
	})

	--@ ragebot
	do
		local Section = Tab:Section({ Name = "Ragebot", Icon = "robot", Side = 1, Description = "Picks a target on its own, aims every shot at it and fires" })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Ragebot",
			Description = "Targets anyone in range, on screen or not. Range, team check and zombies come from Selection.",
			Flag = "Combat/Rage/Enabled",
		})

		Section:Segmented({
			Name = "Hit Part",
			Options = { "Head", "Torso", "Auto" },
			Default = "Auto",
			Tooltip = "Auto takes the head, then the body, then limbs, whichever can be hit.",
			Flag = "Combat/Rage/Part",
			DependsOn = Enabled,
		})
		Section:Segmented({
			Name = "Priority",
			Options = { "Nearest", "Crosshair" },
			Default = "Nearest",
			Tooltip = "Nearest is closest to you, Crosshair is closest to where you look.",
			Flag = "Combat/Rage/Priority",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Auto Fire",
			Default = true,
			Tooltip = "Fires by itself while there is a target. Off: shots still go to the target when you fire.",
			Flag = "Combat/Rage/Fire",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Visible Only",
			Default = true,
			Tooltip = "Only targets a part that can be seen from your camera. Off: also targets people behind walls, so pair it with Wallbang.",
			Flag = "Combat/Rage/Visible",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Wallbang",
			Default = false,
			Tooltip = "Shots pass through what is in the way of the target.",
			Flag = "Combat/Rage/Wallbang",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Force Head Hits",
			Default = false,
			Tooltip = "A hit on the body counts as a headshot.",
			Flag = "Combat/Rage/Head",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Auto Reload",
			Default = true,
			Tooltip = "Reloads by itself when the gun is empty, without turning on Auto Reload.",
			Flag = "Combat/Rage/Reload",
			DependsOn = Enabled,
		})
	end

	--@ silent aim
	do
		local Section = Tab:Section({ Name = "Silent Aim", Icon = "target", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.UserInputType.MouseButton2,
			KeybindMode = "Hold",
			KeybindName = "Silent Aim",
			Description = "Redirects your shots to the selected target while held.",
			Flag = "Combat/Silent/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Segmented({
			Name = "Hit Part",
			Options = { "Head", "Torso", "Closest" },
			Default = "Head",
			Tooltip = "Which part of the target shots go to.",
			Flag = "Combat/Silent/Part",
		})
		Settings:Toggle({ Name = "Predict Movement", Default = true, Tooltip = "Leads moving targets.", Flag = "Combat/Silent/Prediction" })
		Settings:Slider({
			Name = "Prediction Strength",
			Min = 0,
			Max = 150,
			Default = 100,
			Suffix = "%",
			Tooltip = "How much of the lead is used, for silent aim, the ragebot and camera aim. Lower it if you overshoot targets, raise it if you trail them.",
			Flag = "Combat/Silent/Strength",
		})
		Settings:Toggle({ Name = "Bullet Drop", Default = true, Tooltip = "Aims above for gravity.", Flag = "Combat/Silent/Drop" })
		Settings:Toggle({ Name = "Only While Aiming", Default = false, Tooltip = "Only while you aim or are scoped in.", Flag = "Combat/Shots/AimOnly" })
		Settings:Slider({
			Name = "Minimum Range",
			Min = 0,
			Max = 100,
			Default = 0,
			Suffix = "st",
			Tooltip = "Closer targets are shot where you aim.",
			Flag = "Combat/Shots/MinRange",
		})

		local Fov = Section:Toggle({
			Name = "Use FOV",
			Default = true,
			Tooltip = "Only targets inside a circle around your mouse.",
			Flag = "Combat/Silent/FOV/Enabled",
			DependsOn = Enabled,
		})
		Fov:Settings():Toggle({
			Name = "Show Circle",
			Default = true,
			Color = Color3.fromRGB(255, 255, 255),
			ColorAlpha = 0,
			Tooltip = "Draws the FOV circle.",
			Flag = "Combat/Silent/FOV/Visible",
		})
		Section:Slider({
			Name = "FOV Radius",
			Min = 10,
			Max = 800,
			Default = 150,
			Suffix = "px",
			Tooltip = "Size of the circle on screen.",
			Flag = "Combat/Silent/FOV/Radius",
			DependsOn = Fov,
		})

		local Line = Section:Toggle({
			Name = "Target Line",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			ColorAlpha = 0,
			Description = "Draws a line to the target while silent aim is held.",
			Flag = "Combat/Silent/Line/Visible",
			DependsOn = Enabled,
		})
		Section:Segmented({
			Name = "Line From",
			Options = { "Bottom", "Center", "Mouse" },
			Default = "Bottom",
			Tooltip = "Where on screen the line starts.",
			Flag = "Combat/Silent/Line/Origin",
			DependsOn = Line,
		})
	end

	--@ camera aim
	do
		local Section = Tab:Section({ Name = "Camera Aim", Icon = "robot", Side = 1, Collapsible = true })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.UserInputType.MouseButton2,
			KeybindMode = "Hold",
			KeybindName = "Camera Aim",
			Description = "Turns your camera toward the selected target while held.",
			Flag = "Combat/Aim/Enabled",
		})
		Section:Slider({
			Name = "Smoothness",
			Min = 1,
			Max = 100,
			Default = 20,
			Suffix = "%",
			Tooltip = "Higher turns slower and looks more natural, 1% snaps.",
			Flag = "Combat/Aim/Smoothness",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "FOV",
			Min = 10,
			Max = 800,
			Default = 120,
			Suffix = "px",
			Tooltip = "Only targets this close to your mouse are picked.",
			Flag = "Combat/Aim/FOV",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Sticky Target",
			Default = false,
			Tooltip = "Keeps one target until you let go or it is no longer valid.",
			Flag = "Combat/Aim/Sticky",
			DependsOn = Enabled,
		})
	end

	--@ trigger bot
	do
		local Section = Tab:Section({ Name = "Trigger Bot", Icon = "bullet", Side = 1, Collapsible = true })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Trigger Bot",
			Description = "Fires when a target is under your crosshair.",
			Flag = "Combat/Trigger/Enabled",
		})
		Section:Slider({
			Name = "Delay",
			Min = 0,
			Max = 500,
			Default = 60,
			Suffix = "ms",
			Tooltip = "How long the target must stay under the crosshair first.",
			Flag = "Combat/Trigger/Delay",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Visible Only",
			Default = true,
			Tooltip = "Off: also fires when the target is behind a wall.",
			Flag = "Combat/Trigger/Visible",
			DependsOn = Enabled,
		})
	end

	--@ autoshoot
	do
		local Section = Tab:Section({ Name = "Autoshoot", Icon = "bullet", Side = 1, Collapsible = true })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Autoshoot",
			Description = "Fires by itself whenever a target is inside the circle, even if your crosshair is off it.",
			Flag = "Combat/Auto/Enabled",
		})
		Section:Slider({
			Name = "Delay",
			Min = 0,
			Max = 500,
			Default = 40,
			Suffix = "ms",
			Tooltip = "How long a target must stay in the circle before it fires.",
			Flag = "Combat/Auto/Delay",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "Circle Size",
			Min = 10,
			Max = 600,
			Default = 150,
			Suffix = "px",
			Tooltip = "Only targets this close to your mouse count. Range, checks and priority come from Selection.",
			Flag = "Combat/Auto/FOV",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Needs Aim",
			Default = true,
			Tooltip = "Only fires while silent aim or camera aim is active (their keys held). Off: fires wherever you are looking.",
			Flag = "Combat/Auto/NeedsAim",
			DependsOn = Enabled,
		})
	end

	--@ selection, shared by every aim feature
	do
		local Section = Tab:Section({ Name = "Selection", Icon = "search", Side = 2, Description = "Used by every aim and grenade feature" })

		Section:Chips({
			Name = "Checks",
			Options = { "Visible Only", "Team Check", "Include Zombies" },
			Default = { "Visible Only", "Team Check" },
			Multi = true,
			Flag = "Combat/Selection/Checks",
			Tooltip = "Visible Only skips targets behind walls, Team Check skips your squad, Include Zombies also targets zombies.",
		})

		local Priority = Section:Dropdown({
			Name = "Priority",
			Options = { "Hit Chance", "Near Crosshair", "Nearest" },
			Default = "Hit Chance",
			Multi = false,
			Tooltip = "Hit Chance mixes near crosshair and near you with a chance roll. Near Crosshair is closest to your mouse, Nearest is closest to you.",
			Flag = "Combat/Selection/Target",
		})
		Section:RangeSlider({
			Name = "Hit Chance",
			Min = 0,
			Max = 100,
			Default = { 20, 80 },
			Suffix = "%",
			Tooltip = "Each shot's chance to be redirected is picked between these two.",
			Flag = "Combat/Selection/Chance",
			DependsOn = Priority,
			DependsValue = "Hit Chance",
		})
		Section:Slider({
			Name = "Max Distance",
			Min = 50,
			Max = 10000,
			Default = 800,
			Suffix = "st",
			Tooltip = "Targets further away are ignored.",
			Flag = "Combat/Selection/Distance",
		})

		Section:Paragraph({ Title = "Players", Text = "Whitelisted players are never targeted. Targets are picked first." })

		local List
		local function Keep()
			pcall(function()
				writefile(Marked, HttpService:JSONEncode(List.Value))
			end)
		end

		List = Section:PlayerList({
			Name = "Players",
			Height = 5 * 30 + 4,
			Actions = { "Whitelist", "Target" },
			NoSave = true,
			Callback = function(Player, Action)
				-- one or the other, not both
				local Other = if Action == "Target" then "Whitelist" else "Target"
				local Tags = List.Tags[Player.UserId]
				if Tags and Tags[Action] and Tags[Other] then
					List:SetTag(Player, Other, false, true)
				end
				Keep()
			end,
		})

		Section:Button({
			Name = "Clear All Marks",
			Tooltip = "Removes everyone from the whitelist and the targets, including people who have left.",
			Callback = function()
				List:Set({}, true)
				Keep()
			end,
		})

		pcall(function()
			if isfile(Marked) then
				List:Set(HttpService:JSONDecode(readfile(Marked)), true)
			end
		end)

		-- the aim features and the ESP read the list's own table
		Targeting.Marks = List.Tags
		Base.OnCleanup(function()
			Targeting.Marks = {}
		end)
	end

	--@ hitbox expander
	do
		local Section = Tab:Section({ Name = "Hitbox Expander", Icon = "cube", Side = 1, Collapsible = true })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.KeyCode.H,
			KeybindName = "Hitbox Expander",
			Color = Color3.fromRGB(255, 90, 90),
			ColorAlpha = 0.6,
			Description = "Makes enemy heads bigger so shots land more easily.",
			Flag = "Combat/Hitbox/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Toggle({ Name = "Visualize", Default = true, Tooltip = "Shows the enlarged heads.", Flag = "Combat/Hitbox/Visualize" })
		Settings:Segmented({
			Name = "Material",
			Options = { "Neon", "Glass", "Flat" },
			Default = "Glass",
			Tooltip = "How the shown heads look.",
			Flag = "Combat/Hitbox/Material",
			DependsOn = "Combat/Hitbox/Visualize",
		})
		Settings:Slider({
			Name = "Update Every",
			Min = 0,
			Max = 1000,
			Default = 100,
			Suffix = "ms",
			Tooltip = "Higher is lighter on FPS.",
			Flag = "Combat/Hitbox/Rate",
		})

		Section:Slider({
			Name = "Head Size",
			Min = 0,
			Max = 100,
			Default = 0,
			Suffix = "st",
			Description = "Edge length of the enlarged head. Anything smaller than the real head leaves it alone.",
			Flag = "Combat/Hitbox/Multiplier",
			DependsOn = Enabled,
		})
		Section:Chips({
			Name = "Apply To",
			Options = { "Players", "Zombies", "Teammates" },
			Default = { "Players" },
			Multi = true,
			Flag = "Combat/Hitbox/Targets",
			DependsOn = Enabled,
			Tooltip = "Whose heads are enlarged.",
		})
		Section:Slider({
			Name = "Range",
			Min = 50,
			Max = 2000,
			Default = 500,
			Suffix = "st",
			Tooltip = "Only heads this close are enlarged.",
			Flag = "Combat/Hitbox/Range",
			DependsOn = Enabled,
		})
	end

	--@ indicators
	do
		local Section = Tab:Section({ Name = "Indicators", Icon = "layout", Side = 2, Collapsible = true })

		Section:Toggle({
			Name = "Highlight Target",
			Default = false,
			Color = Color3.fromRGB(255, 80, 80),
			Description = "Outlines the selected target.",
			Flag = "Combat/Aim/Highlight",
		})
		Section:Toggle({
			Name = "Prediction Point",
			Default = false,
			Color = Color3.fromRGB(80, 200, 255),
			Description = "Marks where shots are aimed after prediction.",
			Flag = "Combat/Aim/PredictionPoint",
		})

		Section:Toggle({
			Name = "Target Card",
			Default = false,
			Description = "A panel on the current target: distance, what they hold and wear. Drag it while the menu is open.",
			Flag = "Combat/Card/Enabled",
		})
		-- made here, on the menu's own thread; Features/Combat/Aim.luau only fills it in
		Base.TargetCard = Base.Window:Card({
			Title = "Target",
			Icon = "user",
			Rows = 14,
			Top = 0.45,
			Empty = "No target",
			Shown = function()
				return Base.Flags["Combat/Card/Enabled"].Value == true
			end,
		})
	end

	local Effects = Base.Window:Tab({
		Name = "Hit Effects",
		Icon = "bullet",
	})

	--@ tracers
	do
		local Section = Effects:Section({ Name = "Bullet Tracers", Icon = "bullet", Side = 1 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			KeybindName = "Bullet Tracers",
			Description = "A beam from your gun to where each bullet lands.",
			Flag = "Combat/Tracers/Enabled",
		})

		local Settings = Enabled:Settings()
		Settings:Segmented({ Name = "Origin", Options = { "Gun", "Camera" }, Default = "Gun", Tooltip = "Where the tracer starts.", Flag = "Combat/Tracers/Origin" })
		Settings:Toggle({ Name = "Hit Only", Default = false, Tooltip = "Only shots that hit someone.", Flag = "Combat/Tracers/HitOnly" })
		Settings:Toggle({ Name = "Hit Color", Default = false, Color = Color3.fromRGB(255, 70, 70), Tooltip = "Hits use this color instead.", Flag = "Combat/Tracers/HitColor" })

		local Style = Section:Dropdown({
			Name = "Style",
			Options = {
				"Plasma", "DNA", "Chain", "Arrow Stream", "Hearts", "Stars", "Skulls", "Frost", "Matrix", "Equalizer",
				"Flame", "Galaxy",
				"Solid", "Beam", "Laser", "Neon", "Rainbow", "Pulse", "Lightning", "Glitch", "Dashed", "Dotted", "Comet",
				"Helix", "Double Helix", "Wave", "Zigzag", "Arc", "Rings", "Chevrons", "Ladder", "Twin",
			},
			Default = "Beam",
			Multi = false,
			MaxRows = 10,
			Tooltip = "How the tracer looks. Plasma through Galaxy are pictures that scroll toward the target (Flame and Galaxy keep their own colors). Beam, Laser, Neon, Rainbow and Pulse are glowing beams; Lightning and Glitch crackle; Helix, Wave, Zigzag and Arc bend around the line; Dashed, Dotted, Rings and Chevrons march along it; Comet flies; Ladder and Twin are plain shapes.",
			Flag = "Combat/Tracers/Style",
			DependsOn = Enabled,
		})
		-- these hang off another option, and also go while tracers are off
		local function WithTracers(Option, Wanted)
			return function()
				if Enabled.Value ~= true then
					return false
				elseif Wanted then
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
			DependsOn = WithTracers(Style, { "Plasma", "DNA", "Chain", "Arrow Stream", "Hearts", "Stars", "Skulls", "Frost", "Matrix", "Equalizer", "Flame", "Galaxy", "Dashed", "Dotted", "Pulse", "Helix", "Double Helix", "Wave", "Rings", "Chevrons" }),
		})
		Section:Slider({ Name = "Thickness", Min = 1, Max = 5, Default = 2, Suffix = "px", Tooltip = "How thick the tracer is.", Flag = "Combat/Tracers/Thickness", DependsOn = Enabled })
		Section:Slider({
			Name = "Lifetime",
			Min = 0.1,
			Max = 5,
			Default = 1.5,
			Decimals = 1,
			Suffix = "s",
			Tooltip = "How long a tracer stays.",
			Flag = "Combat/Tracers/Lifetime",
			DependsOn = Enabled,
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
			DependsOn = Enabled,
		})

		local Impact = Section:Toggle({ Name = "Impact Marker", Default = false, Tooltip = "Marks the spot where the bullet landed.", Flag = "Combat/Tracers/Impact", DependsOn = Enabled })
		Section:Slider({ Name = "Marker Size", Min = 2, Max = 20, Default = 6, Suffix = "px", Tooltip = "Size of the impact mark.", Flag = "Combat/Tracers/ImpactSize", DependsOn = WithTracers(Impact) })
	end

	--@ hit notifications
	do
		local Section = Effects:Section({ Name = "Hit Notifications", Icon = "check", Side = 2 })
		Section:Toggle({
			Name = "Hit Notifications",
			Default = false,
			Description = "Who you hit, the damage, their estimated health left and the distance.",
			Flag = "Combat/Visuals/HitNotify",
		})
		Section:Toggle({
			Name = "Rejected Shots",
			Default = true,
			Description = "Tells you when a hit on a player got no answer from the server, so you know it did not count.",
			Flag = "Combat/Visuals/RejectNotify",
		})
		Section:Toggle({
			Name = "Shot Log",
			Default = false,
			Description = "A panel of your last hits and rejected shots. Drag it while the menu is open.",
			Flag = "Combat/Visuals/ShotLog",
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
		local Section = Effects:Section({ Name = "Hit Sounds", Icon = "target", Side = 2 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Hit Sounds",
			Description = "A sound whenever one of your bullets hits a player or a zombie.",
			Flag = "Combat/HitSound/Enabled",
		})
		Section:Toggle({
			Name = "Instant",
			Default = true,
			Description = "Plays the moment your bullet lands, as soon as the game's own hit sound would. Off waits for the server to confirm the hit, which is later by your ping, but a hit the server rejects stays silent.",
			Flag = "Combat/HitSound/Instant",
			DependsOn = Enabled,
		})
		Section:Toggle({
			Name = "Replace Game Sound",
			Default = true,
			Description = "Silences the game's own hit sound so only yours plays.",
			Flag = "Combat/HitSound/Replace",
			DependsOn = Enabled,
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
			DependsOn = Enabled,
		})
		Section:Dropdown({
			Name = "Head Sound",
			Options = Others,
			Default = "Same As Body",
			Multi = false,
			MaxRows = 10,
			Tooltip = "A different sound for headshots.",
			Flag = "Combat/HitSound/Head",
			DependsOn = Enabled,
		})
		Section:Dropdown({
			Name = "Limb Sound",
			Options = Others,
			Default = "Same As Body",
			Multi = false,
			MaxRows = 10,
			Tooltip = "A different sound for hits on arms and legs.",
			Flag = "Combat/HitSound/Limb",
			DependsOn = Enabled,
		})
		Section:Textbox({
			Name = "Custom Asset",
			Placeholder = "Roblox sound asset id",
			Default = "",
			Tooltip = "Used by every slot set to Custom.",
			Flag = "Combat/HitSound/Custom",
			DependsOn = Enabled,
		})
		Section:Slider({
			Name = "Volume",
			Min = 0.1,
			Max = 5,
			Default = 1,
			Decimals = 1,
			Tooltip = "How loud it is.",
			Flag = "Combat/HitSound/Volume",
			DependsOn = Enabled,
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
			DependsOn = Enabled,
		})
		Section:Button({
			Name = "Preview",
			Tooltip = "Plays the body sound once.",
			Callback = function()
				if Game.HitSoundPreview then
					Game.HitSoundPreview("Body")
				end
			end,
			DependsOn = Enabled,
		})
	end
end
