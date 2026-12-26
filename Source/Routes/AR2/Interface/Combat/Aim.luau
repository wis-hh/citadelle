local HttpService = game:GetService("HttpService")
local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")
local Targeting = require("@core/Targeting")
local Support = require("@core/Support")

-- the player list's marks are kept on their own, so that loading a config never changes who is on the list
local Marked = "Citadelle/players.json"

-- The Aimbot tabs: Ragebot and Legitbot (only what belongs to that way of aiming), Weapons (the gun and its shots,
-- whoever aims them) and Targets (what the aim features and grenades share). Every row stays on screen; only options that belong to one mode of a dropdown hide.
-- Not offered: AR2 has no downed state and no safe zones, and the client is never sent other players' health.
return function(self)
	local RageTab = Base.Window:Tab({
		Name = "Ragebot",
		Icon = "robot",
	})
	local LegitTab = Base.Window:Tab({
		Name = "Legitbot",
		Icon = "target",
	})
	local WeaponsTab = Base.Window:Tab({
		Name = "Weapons",
		Icon = "bullet",
	})
	local TargetsTab = Base.Window:Tab({
		Name = "Targets",
		Icon = "user",
	})

	--@ main
	do
		local Section = RageTab:Section({ Name = "Main", Icon = "robot", Side = 1, Needs = "Hooks" })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Ragebot",
			Tooltip = "Targets anyone in range, on screen or not, and only bones a shot gets to with nothing in the way. Range, team check and zombies come from the Targets tab.",
			Flag = "Combat/Rage/Enabled",
		})

		Section:Toggle({
			Name = "Auto Fire",
			Default = true,
			Tooltip = "Fires by itself while there is a target. Off: shots still go to the target when you fire.",
			Flag = "Combat/Rage/Fire",
		})

		Section:Slider({
			Name = "Hit Chance",
			Min = 0,
			Max = 100,
			Default = 30,
			Suffix = "%",
			Tooltip = "Holds auto fire until your spread gives at least this chance of hitting the bone. Lower it to shoot sooner, 0 fires at anything showing.",
			Flag = "Combat/Rage/HitChance",
		})

		Section:Toggle({
			Name = "Force Head Hits",
			Default = false,
			Tooltip = "A ragebot hit on the body counts as a headshot. Weapons > Always Head does it for every shot.",
			Flag = "Combat/Rage/Head",
		})

		Section:Toggle({
			Name = "Auto Reload",
			Default = true,
			Tooltip = "Reloads by itself when the gun is empty, without turning on Auto Reload.",
			Flag = "Combat/Rage/Reload",
		})

		Section:Toggle({
			Name = "Best Gun",
			Default = false,
			Tooltip = "While it shoots from your inventory, uses whichever carried gun does the most to the target from here: a shotgun up close, a rifle far off.",
			Flag = "Combat/Rage/BestGun",
		})

		Section:Toggle({
			Name = "Status Panel",
			Default = false,
			Tooltip = "A panel of the target, the bone, your chance of hitting it and why it is not firing. Drag it while the menu is open.",
			Flag = "Combat/Rage/Panel",
		})

		-- made here, on the menu's own thread; Features/Combat/Ragebot.luau only fills it in
		Base.RageCard = Base.Window:Card({
			Title = "Ragebot",
			Icon = "robot",
			Rows = 7,
			Top = 0.25,
			Empty = "Waiting",
			Shown = function()
				return Base.Flags["Combat/Rage/Panel"].Value == true
			end,
		})
	end

	--@ gun mods
	do
		local Section = WeaponsTab:Section({ Name = "Gun Mods", Icon = "bullet", Side = 1 })

		local NoRecoil = Section:Toggle({
			Name = "No Recoil",
			Default = false,
			Tooltip = "Removes the kick your gun and camera get when you fire.",
			Needs = "Hooks", Flag = "Combat/Guns/NoRecoil",
		})

		-- a partial cut, only meaningful while No Recoil is off
		Section:Slider({
			Name = "Recoil Reduction",
			Min = 0,
			Max = 100,
			Default = 0,
			Suffix = "%",
			Tooltip = "Cuts the kick by this share instead of removing it.",
			Needs = "Hooks", Flag = "Combat/Guns/RecoilReduction",
		})

		Section:Toggle({
			Name = "No Spread",
			Default = false,
			Tooltip = "Bullets go where you aim, moving or not. Shotgun pellets still fan out.",
			Needs = { "Hooks", "Upvalues" }, Flag = "Combat/Guns/NoSpread",
		})

		Section:Toggle({ Name = "No Sway", Default = false, Tooltip = "Holds the gun still: no bob from walking, no lag behind your mouse, no dip on crouching. This is where a scoped shot points. Recoil is its own option.", Flag = "Combat/Guns/NoSway" })

		Section:Toggle({
			Name = "All Fire Modes",
			Default = false,
			Tooltip = "Every gun can switch between semi, burst and automatic. The server may not agree with modes a gun does not have.",
			Flag = "Combat/Guns/AllFireModes",
		})

		Section:Toggle({
			Name = "Always Suppressed",
			Default = false,
			Tooltip = "No tracer and a quieter sound on your screen.",
			Needs = "Hooks", Flag = "Combat/Guns/Suppressed",
		})
	end

	--@ bullet mods
	do
		local Section = WeaponsTab:Section({ Name = "Bullet Mods", Icon = "bomb", Side = 1 })

		local Wallbang = Section:Toggle({
			Name = "Wallbang",
			Default = false,
			Tooltip = "Shots go through walls when a player or zombie is behind them. Missed shots still hit walls. The server may reject hits through walls.",
			Needs = "Hooks", Flag = "Combat/Guns/Wallbang",
		})

		Wallbang:Settings():Slider({
			Name = "Max Walls",
			Min = 1,
			Max = 20,
			Default = 8,
			Tooltip = "The most walls one shot goes through. A path with more is left as a normal shot.",
			Needs = "Hooks", Flag = "Combat/Guns/Wallbang/Max",
		})

		local Manipulation = Section:Toggle({
			Name = "Manipulation",
			Default = false,
			Tooltip = "When a shot is blocked, aims at a part or edge of the target that is not, and if need be starts it from around your head where the way is clear. Targets it can reach behind cover are picked too. The server may refuse it.",
			Needs = "Hooks", Flag = "Combat/Guns/Manipulation",
		})

		Section:Slider({ Name = "Shift Distance", Min = 1.5, Max = 10.5, Default = 4.5, Decimals = 1, Suffix = "st", Needs = "Hooks", Flag = "Combat/Guns/ManipulationRange" })

		local LoadTargets = Section:Toggle({
			Name = "Load Far Targets",
			Default = false,
			Tooltip = "Shooting at someone far away builds the map around them and draws their character as if near, for a while. How often the server updates where they are is up to it.",
			Needs = { "Hooks", "Upvalues" }, Flag = "Combat/Guns/LoadTargets",
		})

		LoadTargets:Settings():Slider({
			Name = "Keep Loaded",
			Min = 5,
			Max = 60,
			Default = 15,
			Suffix = " s",
			Tooltip = "How long after your last shot at them.",
			Needs = { "Hooks", "Upvalues" }, Flag = "Combat/Guns/LoadTargets/Time",
		})

		Section:Toggle({
			Name = "Shoot From Inventory",
			Default = false,
			KeybindName = "Shoot From Inventory",
			Tooltip = "Shoot a gun you carry without taking it out, while your hands hold no gun. The ragebot does it too, and Auto Reload reloads it where it is.",
			Warning = true,
			Needs = "Hooks", Flag = "Combat/Guns/FromInventory",
		})

		Section:Toggle({
			Name = "Always Head",
			Default = false,
			Tooltip = "Shots on a player or zombie count as headshots.",
			Needs = "Hooks", Flag = "Combat/Guns/AlwaysHead",
		})

		local Instant = Section:Toggle({
			Name = "Instant Hit",
			Default = false,
			Tooltip = "Bullets land the moment you fire. The server is told about the hit after, see Match Travel Time.",
			Needs = "Upvalues", Flag = "Combat/Guns/InstantHit",
		})

		local Match = Section:Toggle({
			Name = "Match Travel Time",
			Default = true,
			Tooltip = "Holds the hit back from the server until the bullet would really have got there, so it does not arrive too fast. Damage numbers and the kill come that much later, the impact on your screen does not.",
			Needs = { "Hooks", "Upvalues" }, Flag = "Combat/Guns/InstantDelay",
		})

		Section:Slider({
			Name = "Travel Time",
			Min = 10,
			Max = 100,
			Default = 100,
			Suffix = "%",
			Tooltip = "How much of the flight the hit is held for. The server may refuse a hit with too little.",
			Needs = { "Hooks", "Upvalues" }, Flag = "Combat/Guns/InstantDelay/Share",
		})
	end

	--@ reloading and ammo
	do
		local Section = WeaponsTab:Section({ Name = "Reloading and Ammo", Icon = "cube", Side = 2 })

		Section:Toggle({ Name = "Instant Reload", Default = false, Tooltip = "Finishes a reload straight away.", Needs = "Hooks", Flag = "Combat/Guns/InstantReload" })

		Section:Toggle({ Name = "Switch When Empty", Default = false, Tooltip = "When your gun runs dry, takes out your other primary or secondary that still has rounds, instead of reloading.", Flag = "Combat/Guns/AutoSwitch" })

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
			Tooltip = "Fills empty magazines from the ammo you carry.",
			Flag = "Combat/Guns/AutoFillMags",
		})

		Section:Slider({
			Name = "Minimum Rounds",
			Min = 1,
			Max = 60,
			Default = 10,
			Tooltip = "A magazine is only filled when at least this many rounds would go into it.",
			Flag = "Combat/Guns/MinFillRounds",
		})

		Section:Toggle({
			Name = "Grab Ground Ammo",
			Default = false,
			Tooltip = "Picks up ammo within reach when you have room for it.",
			Needs = "Upvalues", Flag = "Combat/Guns/GrabAmmo",
		})
	end

	--@ hitbox expander
	do
		local Section = WeaponsTab:Section({ Name = "Hitbox Expander", Icon = "cube", Side = 2, Needs = "Hooks" })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.KeyCode.H,
			KeybindName = "Hitbox Expander",
			Color = Color3.fromRGB(255, 90, 90),
			ColorAlpha = 0.6,
			Tooltip = "Makes enemy heads bigger so shots land more easily.",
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
			Tooltip = "Edge length of the enlarged head. Anything smaller than the real head leaves it alone.",
			Flag = "Combat/Hitbox/Multiplier",
		})
		Section:Chips({
			Name = "Apply To",
			Options = { "Players", "Zombies", "Teammates" },
			Default = { "Players" },
			Multi = true,
			Flag = "Combat/Hitbox/Targets",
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
		})
	end

	--@ grenades
	do
		local Section = WeaponsTab:Section({ Name = "Grenades", Icon = "bomb", Side = 2 })

		local Throw = Section:Toggle({
			Name = "Grenade Aim",
			Default = false,
			Tooltip = "Lands grenades on the selected target, leading it while it runs. With Silent Aim's Use FOV on, only targets inside that circle.",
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
		})
		Section:Slider({
			Name = "Tolerance",
			Min = 1,
			Max = 10,
			Default = 2,
			Suffix = "st",
			Tooltip = "Only aimed when the simulated landing is this close to the target.",
			Flag = "Combat/Grenades/Tolerance",
		})
	end

	--@ selection
	do
		local Section = RageTab:Section({ Name = "Selection", Icon = "search", Side = 2, Needs = "Hooks" })

		Section:Chips({
			Name = "Hitboxes",
			Options = { "Head", "Torso", "Arms", "Legs" },
			Default = { "Head", "Torso", "Arms", "Legs" },
			Multi = true,
			Tooltip = "The bones it may shoot. Each is checked on its own, head first, then body, then limbs, and only one with nothing in the way is taken.",
			Flag = "Combat/Rage/Bones",
		})
		Section:Slider({ Name = "Multipoint", Min = 0, Max = 100, Default = 75, Suffix = "%", Tooltip = "How far out from the middle of the head and torso it looks for a way in. Higher finds more, lower hits more surely. 0 is the middle only.", Flag = "Combat/Rage/Multipoint" })
		Section:Segmented({ Name = "Body First", Options = { "Off", "When Hurt", "Always" }, Default = "Off", Tooltip = "Takes the torso before the head: always, or once you have them under half health.", Flag = "Combat/Rage/BodyFirst" })
		Section:Toggle({ Name = "Force Body", Default = false, KeybindName = "Force Body", Tooltip = "Never goes for the head while on. Give it a key to use it for one fight.", Flag = "Combat/Rage/ForceBody" })

		Section:Dropdown({
			Name = "Priority",
			Options = { "Nearest", "Crosshair", "Threat", "Most Hurt", "Retaliate" },
			Default = "Nearest",
			Multi = false,
			Tooltip = "Nearest to you or to where you look. Threat: who aims at you, then who holds a gun. Most Hurt: who you have damaged most. Retaliate: who shot at you last.",
			Flag = "Combat/Rage/Priority",
		})
		Section:Toggle({ Name = "Reloading First", Default = false, Tooltip = "Takes a player who is reloading before anyone else, whatever Priority says, if a bone of theirs is showing. Marked players still come first.", Needs = "Upvalues", Flag = "Combat/Rage/ReloadingFirst" })

		Section:Slider({ Name = "Field Of View", Min = 10, Max = 360, Default = 360, Suffix = "°", Tooltip = "Only targets inside this angle of where you look. 360 is everyone around you.", Flag = "Combat/Rage/FOV" })
	end

	--@ where a shot goes and how a moving target is led, silent aim's settings that camera aim goes by too. They are on
	-- silent aim's cog, or on camera aim's where the executor cannot do silent aim
	local function HitPart(Panel)
		Panel:Dropdown({
			Name = "Hit Part",
			Options = { "Head", "Torso", "Legs", "Closest", "Mixed" },
			Default = "Head",
			Multi = false,
			Tooltip = "Closest takes the part nearest your mouse. Mixed rolls head or torso for each shot.",
			Flag = "Combat/Silent/Part",
		})
		Panel:Slider({ Name = "Head Chance", Min = 0, Max = 100, Default = 40, Suffix = "%", Tooltip = "How often a shot goes to the head.", Flag = "Combat/Silent/HeadChance", DependsOn = "Combat/Silent/Part", DependsValue = "Mixed" })
	end

	local function Leading(Panel)
		Panel:Toggle({ Name = "Predict Movement", Default = true, Tooltip = "Leads moving targets.", Flag = "Combat/Silent/Prediction" })
		Panel:Toggle({ Name = "Bullet Drop", Default = true, Tooltip = "Aims above for gravity.", Flag = "Combat/Silent/Drop" })
	end

	--@ silent aim
	do
		local Section = LegitTab:Section({ Name = "Silent Aim", Icon = "target", Side = 1, Needs = "Hooks" })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.UserInputType.MouseButton2,
			KeybindMode = "Hold",
			KeybindName = "Silent Aim",
			Tooltip = "Redirects your shots to the selected target while held.",
			Flag = "Combat/Silent/Enabled",
		})

		local Settings = Enabled:Settings()
		if Support.Hooks then
			HitPart(Settings)
		end
		Settings:Toggle({ Name = "Stick To Target", Default = false, Tooltip = "Keeps the same target for as long as it passes the checks and stays in the circle.", Flag = "Combat/Silent/Sticky" })
		if Support.Hooks then
			Leading(Settings)
		end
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
		})

		local Line = Section:Toggle({
			Name = "Target Line",
			Default = false,
			Color = Color3.fromRGB(255, 255, 255),
			ColorAlpha = 0,
			Tooltip = "Draws a line to the target while silent aim is held.",
			Flag = "Combat/Silent/Line/Visible",
		})
		Section:Segmented({
			Name = "Line From",
			Options = { "Bottom", "Center", "Mouse" },
			Default = "Bottom",
			Tooltip = "Where on screen the line starts.",
			Flag = "Combat/Silent/Line/Origin",
		})
	end

	--@ camera aim
	do
		local Section = LegitTab:Section({ Name = "Camera Aim", Icon = "robot", Side = 1, Needs = "Upvalues" })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			Keybind = Enum.UserInputType.MouseButton2,
			KeybindMode = "Hold",
			KeybindName = "Camera Aim",
			Tooltip = "Turns your camera toward the selected target while held.",
			Flag = "Combat/Aim/Enabled",
		})
		if not Support.Hooks then
			local Settings = Enabled:Settings()
			HitPart(Settings)
			Leading(Settings)
		end
		Section:Slider({
			Name = "Smoothness",
			Min = 1,
			Max = 100,
			Default = 20,
			Suffix = "%",
			Tooltip = "Higher turns slower and looks more natural, 1% snaps.",
			Flag = "Combat/Aim/Smoothness",
		})
		Section:Slider({
			Name = "FOV",
			Min = 10,
			Max = 800,
			Default = 120,
			Suffix = "px",
			Tooltip = "Only targets this close to your mouse are picked.",
			Flag = "Combat/Aim/FOV",
		})
		Section:Toggle({
			Name = "Sticky Target",
			Default = false,
			Tooltip = "Keeps one target until you let go or it is no longer valid.",
			Flag = "Combat/Aim/Sticky",
		})
	end

	--@ trigger bot
	do
		local Section = LegitTab:Section({ Name = "Trigger Bot", Icon = "bullet", Side = 2 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Trigger Bot",
			Tooltip = "Fires when a target is under your crosshair.",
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
		})
		Section:Toggle({
			Name = "Visible Only",
			Default = true,
			Tooltip = "Off: also fires when the target is behind a wall.",
			Flag = "Combat/Trigger/Visible",
		})
	end

	--@ autoshoot
	do
		local Section = LegitTab:Section({ Name = "Auto Shoot", Icon = "bullet", Side = 2 })

		local Enabled = Section:Toggle({
			Name = "Enabled",
			Default = false,
			KeybindName = "Autoshoot",
			Tooltip = "Fires by itself whenever a target is inside the circle, even if your crosshair is off it.",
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
		})
		Section:Slider({
			Name = "Circle Size",
			Min = 10,
			Max = 600,
			Default = 150,
			Suffix = "px",
			Tooltip = "Only targets this close to your mouse count. Range, checks and priority come from the Targets tab.",
			Flag = "Combat/Auto/FOV",
		})
		Section:Toggle({
			Name = "Needs Aim",
			Default = true,
			Tooltip = "Only fires while silent aim or camera aim is active (their keys held). Off: fires wherever you are looking.",
			Flag = "Combat/Auto/NeedsAim",
		})
	end

	--@ selection
	do
		local Section = TargetsTab:Section({ Name = "Selection", Icon = "search", Side = 1 })

		Section:Chips({
			Name = "Checks",
			Options = { "Visible Only", "Team Check", "Include Zombies", "Armed Only", "Aiming At Me" },
			Default = { "Visible Only", "Team Check" },
			Multi = true,
			Flag = "Combat/Selection/Checks",
			Tooltip = "Visible Only skips targets behind walls, Team Check skips your squad, Include Zombies also targets zombies, Armed Only skips players without a gun out, Aiming At Me takes only players scoped in on you.",
		})

		local Priority = Section:Dropdown({
			Name = "Priority",
			Options = { "Hit Chance", "Near Crosshair", "Nearest", "Threat", "Most Hurt", "Retaliate" },
			Default = "Hit Chance",
			Multi = false,
			Tooltip = "Hit Chance mixes near crosshair and near you with a chance roll. Near Crosshair is closest to your mouse, Nearest is closest to you. Threat: who aims at you, then who holds a gun. Most Hurt: who you have damaged most. Retaliate: who shot at you last.",
			Flag = "Combat/Selection/Target",
		})

		Section:RangeSlider({
			Name = "Hit Chance",
			Min = 0,
			Max = 100,
			Default = { 20, 80 },
			Suffix = "%",
			Tooltip = "Each shot's chance to be redirected is picked between these two.",
			Needs = "Hooks", Flag = "Combat/Selection/Chance",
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
		Section:Slider({
			Name = "Prediction Strength",
			Min = 0,
			Max = 150,
			Default = 100,
			Suffix = "%",
			Tooltip = "How far moving targets are led, by silent aim, the ragebot and camera aim alike. Lower it if you overshoot them, raise it if you trail them.",
			Flag = "Combat/Silent/Strength",
		})
	end

	--@ indicators
	do
		local Section = TargetsTab:Section({ Name = "Indicators", Icon = "layout", Side = 1 })

		Section:Toggle({
			Name = "Highlight Target",
			Default = false,
			Color = Color3.fromRGB(255, 80, 80),
			Tooltip = "Locks four glowing corners onto the selected target.",
			Flag = "Combat/Aim/Highlight",
		})
		Section:Toggle({
			Name = "Prediction Point",
			Default = false,
			Color = Color3.fromRGB(80, 200, 255),
			Tooltip = "Marks where shots are aimed after prediction.",
			Needs = "Draws", Flag = "Combat/Aim/PredictionPoint",
		})

		Section:Toggle({
			Name = "Target Card",
			Default = false,
			Tooltip = "A panel on the current target: distance, what they hold and wear. Drag it while the menu is open.",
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

	--@ players
	do
		local Section = TargetsTab:Section({ Name = "Players", Icon = "user", Side = 2 })

		local List
		local function Keep()
			pcall(function()
				writefile(Marked, HttpService:JSONEncode(List.Value))
			end)
		end

		List = Section:PlayerList({
			Name = "Players",
			Tooltip = "Whitelisted players are never targeted. Targets are picked first.",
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
end
