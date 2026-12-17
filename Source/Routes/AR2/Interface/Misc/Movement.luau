local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Movement",
		Icon = "globe",
	})

	--@ free cam
	do
		local Section = Tab:Section({ Name = "Free Cam", Icon = "cube", Side = 2 })

		Section:Toggle({ Name = "Enabled", Default = false, KeybindName = "Free Cam", Description = "Fly the camera with W A S D, Space and Left Control while your character stays where it is. Shift is faster.", Flag = "Misc/FreeCam/Enabled" })
		Section:Slider({ Name = "Speed", Min = 10, Max = 200, Default = 50, Suffix = "st/s", Flag = "Misc/FreeCam/Speed" })
		Section:Slider({ Name = "Shift Multiplier", Min = 1.5, Max = 6, Default = 3, Decimals = 1, Suffix = "x", Flag = "Misc/FreeCam/Boost" })
		Section:Slider({ Name = "Smoothing", Min = 0, Max = 1, Default = 0.3, Decimals = 2, Flag = "Misc/FreeCam/Smoothing" })
	end

	--@ sprinting and aiming
	do
		local Section = Tab:Section({ Name = "Sprint And Aim", Icon = "target", Side = 1 })

		Section:Toggle({ Name = "Always Sprint", Default = false, KeybindName = "Always Sprint", Description = "Sprints whenever you move, unless you are crouching or aiming.", Warning = true, Flag = "Misc/Actions/AlwaysSprint" })
		Section:Toggle({ Name = "Shoot While Sprinting", Default = false, Description = "Using a weapon no longer stops your sprint.", Warning = true, Flag = "Misc/Actions/ShootSprint" })
		Section:Toggle({ Name = "Aim While Sprinting", Default = false, Description = "Aiming keeps sprint speed, if you were sprinting or hold the sprint key. The server may check the speed.", Warning = true, Flag = "Misc/Actions/AimSprint" })
		Section:Toggle({ Name = "Aim While Jumping", Default = false, Description = "Jumping and falling no longer take you out of aim. The server may notice aiming in the air.", Warning = true, Flag = "Misc/Actions/JumpAim" })
		Section:Toggle({ Name = "Instant Aim", Default = false, Description = "The gun and the view snap into aim. Applies to a weapon from the moment you hold it with this on.", Flag = "Misc/Actions/InstantAim" })
	end

	--@ limits
	do
		local Section = Tab:Section({ Name = "No Limits", Icon = "gear", Side = 1 })

		Section:Toggle({ Name = "No Stagger", Default = false, Description = "Being staggered no longer stops you.", Warning = true, Flag = "Misc/Actions/NoStagger" })
		Section:Toggle({ Name = "No Flinch", Default = false, Description = "Your view and arms no longer jolt from hits and nearby shots.", Flag = "Misc/Actions/NoFlinch" })
		Section:Toggle({ Name = "No Fall Stun", Default = false, Description = "No landing animation, so no stop after a long drop. Fall damage is unchanged.", Warning = true, Flag = "Misc/Actions/NoFallStun" })
		Section:Toggle({ Name = "Bunny Hop", Default = false, KeybindName = "Bunny Hop", Description = "Hold jump to keep jumping, with no pause between jumps. The server may count them.", Warning = true, Flag = "Misc/Actions/BunnyHop" })
		Section:Toggle({ Name = "No Jump Cooldown", Default = false, Description = "No pause between jumps, also not the longer one in a fight. The server may count them.", Warning = true, Flag = "Misc/Actions/NoJumpCooldown" })
		Section:Toggle({ Name = "Inventory Move", Default = false, Description = "Walk, sprint and jump with the inventory open. The server may notice movement while a menu is up.", Warning = true, Flag = "Misc/Actions/InventoryMove" })
		Section:Toggle({ Name = "Instant Vault",Default = false, Description = "Vaults and ledge climbs finish much faster.", Warning = true, Flag = "Misc/Actions/InstantVault" })
		Section:Toggle({ Name = "Ladder And Seat Equip", Default = false, Description = "Keeps what you hold when you get on a ladder or into a vehicle, and lets you take out, use, aim and reload there. The server may refuse what you take out or reload there; a gun already in your hands is the safest.", Warning = true, Flag = "Misc/Actions/LadderEquip" })
		Section:Toggle({ Name = "Use While Falling", Default = false, Description = "Falling no longer cancels reloads and consumables.", Flag = "Misc/Actions/UseFalling" })
		Section:Toggle({ Name = "No Swim Limits", Default = false, Description = "Water is treated as ground: shoot, aim and use items in it. Others see you walk, and the server may refuse.", Warning = true, Flag = "Misc/Actions/NoSwim" })
	end

	--@ fly
	do
		local Section = Tab:Section({ Name = "Fly", Icon = "globe", Side = 2, Description = "Move where you look. Jump goes up, Left Ctrl goes down, Shift is faster." })

		local Fly = Section:Toggle({ Name = "Fly", Default = false, KeybindName = "Fly", Description = "Do not take off from the ground too high or too fast: the server puts you back from the air and the fall kills you. Stay low for a few seconds after takeoff, and once you have been in the air a little while you can fly anywhere. Turning it off in the air sets you down slowly.", Warning = true, Flag = "Misc/Fly/Enabled" })
		Section:Slider({ Name = "Speed", Min = 10, Max = 2000, Default = 16, Suffix = " st/s", Flag = "Misc/Fly/Speed", DependsOn = Fly })
		Section:Slider({ Name = "Shift Multiplier", Min = 1.5, Max = 6, Default = 3, Decimals = 1, Suffix = "x", Flag = "Misc/Fly/Boost", DependsOn = Fly })
		Section:Slider({ Name = "Max Height", Min = 5, Max = 10000, Default = 40, Suffix = " st", Tooltip = "Studs above the ground below you.", Flag = "Misc/Fly/Height", DependsOn = Fly })
		Section:Toggle({ Name = "Ignore Rubberband", Default = true, Description = "Keeps what you hold and lets you keep moving while the server says you are rubberbanding. It can still move you.", Flag = "Misc/Fly/IgnoreRubberband", DependsOn = Fly })
	end

	--@ more likely to be noticed
	do
		local Section = Tab:Section({ Name = "Risky", Icon = "bomb", Side = 2, Description = "More likely to be noticed by the server than the rest" })

		local Spider = Section:Toggle({ Name = "Spider", Default = false, KeybindName = "Spider", Description = "Hold forwards against a wall to climb it.", Warning = true, Flag = "Misc/Spider/Enabled" })
		Section:Slider({ Name = "Climb Speed", Min = 6, Max = 30, Default = 14, Suffix = "st/s", Flag = "Misc/Spider/Speed", DependsOn = Spider })

		local AntiAim = Section:Toggle({ Name = "Anti Aim", Default = false, KeybindName = "Anti Aim", Description = "Against other cheaters: others see you facing, moving and standing differently than you do. Only what your client reports changes.", Warning = true, Flag = "Misc/AntiAim/Enabled" })
		Section:Dropdown({ Name = "Yaw", Options = { "Off", "Backwards", "Left", "Right", "Jitter", "Random", "Away From Enemy", "Sideways To Enemy" }, Default = "Backwards", Flag = "Misc/AntiAim/Yaw", DependsOn = AntiAim })
		Section:Dropdown({ Name = "Pitch", Options = { "Off", "Up", "Down", "Jitter" }, Default = "Off", Flag = "Misc/AntiAim/Pitch", DependsOn = AntiAim })

		local Desync = Section:Toggle({ Name = "Velocity Desync", Default = false, Description = "Tells a false velocity, so others draw you, and their aimbots aim, beside where you really are. You move as normal. Off while flying or in a vehicle.", Warning = true, Flag = "Misc/AntiAim/Desync", DependsOn = AntiAim })
		Section:Dropdown({ Name = "Desync Mode", Options = { "Side To Side", "Circle", "Random" }, Default = "Side To Side", Tooltip = "Which way they are led off. Side To Side and Circle go by the nearest enemy.", Flag = "Misc/AntiAim/Desync/Mode", DependsOn = Desync })
		Section:Slider({ Name = "Desync Strength", Min = 10, Max = 100, Default = 40, Suffix = " st/s", Tooltip = "Higher leads them further off. The server may dislike high values.", Flag = "Misc/AntiAim/Desync/Speed", DependsOn = Desync })
		Section:Toggle({ Name = "Fake Duck", Default = false, Description = "While you stand still, others see you crouching and standing at random.", Flag = "Misc/AntiAim/Duck", DependsOn = AntiAim })

		local Lag = Section:Toggle({ Name = "Fake Lag", Default = false, KeybindName = "Fake Lag", Description = "Your position is held back and sent in jumps. Needs an executor with sethiddenproperty.", Warning = true, Flag = "Misc/FakeLag/Enabled" })
		Section:Slider({ Name = "Hold Time", Min = 50, Max = 1000, Default = 300, Suffix = "ms", Flag = "Misc/FakeLag/Time", DependsOn = Lag })
	end

	--@ spectate
	do
		local Section = Tab:Section({ Name = "Spectate", Icon = "user", Side = 2 })

		-- spectating is on while Game.SpectateTarget is set: the Spectate button sets it and Stop clears it
		Section:PlayerList({
			Name = "Players",
			Actions = { "Spectate" },
			Momentary = { "Spectate" },
			Callback = function(Player)
				-- already watching someone: switching players needs no new warning
				if Game.SpectateTarget then
					Game.SpectateTarget = Player
					return
				end

				Base.Window:Dialog({
					Title = "Spectate",
					Text = "Spectating loads the map around the other player while your own character stays where it is. "
						.. "This can cause lag, missing or late rendering and brief frame drops, especially when they are far away. "
						.. "Press Stop Spectating to bring your view back.",
					Confirm = "Continue",
					Cancel = "Cancel",
					Callback = function(Accepted)
						if Accepted then
							Game.SpectateTarget = Player
						end
					end,
				})
			end,
		})

		Section:Segmented({ Name = "View", Options = { "Third Person", "First Person" }, Default = "Third Person", Tooltip = "Watch from behind them or through their eyes.", Flag = "Misc/Spectate/View" })
		Section:Slider({ Name = "Distance", Min = 4, Max = 40, Default = 12, Suffix = "st", Tooltip = "How far behind them the camera sits.", Flag = "Misc/Spectate/Distance", DependsOn = "Misc/Spectate/View", DependsValue = "Third Person" })

		Section:Toggle({ Name = "Info Panel", Default = true, Description = "Everything the server sends about them, on screen while you watch. Their inventory is not asked for.", Flag = "Misc/Spectate/Info" })

		Base.SpectateCard = Base.Window:Card({
			Title = "Spectating",
			Icon = "user",
			Width = 260,
			Rows = 48,
			LabelWidth = 104,
			Top = 0.08,
			Empty = "Not spectating anyone",
			Shown = function()
				return Base.Flags["Misc/Spectate/Info"].Value == true
			end,
		})

		-- the list's own buttons only work with someone selected, this one always does
		Section:Button({
			Name = "Stop Spectating",
			Callback = function()
				Game.SpectateTarget = nil
			end,
		})
	end

	--@ spin bot
	do
		local Section = Tab:Section({ Name = "Spin Bot", Icon = "reset", Side = 1 })

		local Spin = Section:Toggle({
			Name = "Spin Bot",
			Default = false,
			KeybindName = "Spin Bot",
			Description = "Spins your character on the spot, and turns the look direction your client reports. Whether the server shows it to others is its call, and it may notice.",
			Warning = true,
			Flag = "Misc/Spin/Enabled",
		})
		Section:Slider({
			Name = "Speed",
			Min = 60,
			Max = 3600,
			Default = 720,
			Suffix = " deg/s",
			Tooltip = "How fast it turns. 360 is one turn a second.",
			Flag = "Misc/Spin/Speed",
			DependsOn = Spin,
		})
	end

	--@ teleport
	do
		local Section = Tab:Section({ Name = "Teleport", Icon = "globe", Side = 2, Description = "Kills you, then takes you to the player" })

		-- the list's own button: kill you, and take you to the selected player once you have respawned, with the game's
		-- own teleport. A jump right after a spawn is the one the server does not fight. Asked about once.
		local Warned = false

		Section:PlayerList({
			Name = "Teleport Players",
			NoSave = true,
			Actions = { "Teleport" },
			Momentary = { "Teleport" },
			Callback = function(Player)
				local function Go()
					if Game.Teleport then
						Game.Teleport.Visit(Player)
					end
				end

				if Warned then
					Go()
					return
				end

				Base.Window:Dialog({
					Title = "Teleport",
					Text = "To get you there, this kills you first (it keeps trying until the fall counts), and you lose what you carry. "
						.. "Once you have respawned you are taken to where the player is. Respawn yourself if you are not on Instant Respawn.",
					Confirm = "Kill And Teleport",
					Cancel = "Cancel",
					Callback = function(Accepted)
						if Accepted then
							Warned = true
							Go()
						end
					end,
				})
			end,
		})
	end

	--@ vehicle teleport
	do
		local Section = Tab:Section({
			Name = "Teleport To Vehicle",
			Icon = "globe",
			Side = 2,
			Description = "Kills you, then takes you to a vehicle, next to its driver's seat",
		})

		local Names = {}
		for _, Entry in (if Game.Teleport then Game.Teleport.Vehicles() else {}) do
			table.insert(Names, Entry.Label)
		end

		local Chosen = Section:Dropdown({
			Name = "Vehicle",
			Options = Names,
			Default = Names[1],
			Empty = "No vehicles found",
			Multi = false,
			NoSave = true,
			MaxRows = 8,
			Tooltip = "Every vehicle in the world. The list refreshes while the menu is open.",
		})
		Game.VehicleDropdown = Chosen

		local function Pick()
			if not Game.Teleport then
				return nil
			end

			for _, Entry in Game.Teleport.Vehicles() do
				if Entry.Label == Chosen.Value then
					return Entry.Model
				end
			end

			Base.Notify("Pick a vehicle first.", "info")
			return nil
		end

		Section:Button({
			Name = "Kill And Teleport To Vehicle",
			Tooltip = "Kills you first, then you spawn at the vehicle. A jump right after a spawn is the one the server does not fight. You lose what you carry.",
			Callback = function()
				local Model = Pick()
				if not Model then
					return
				end

				Base.Window:Dialog({
					Title = "Teleport To Vehicle",
					Text = "This kills you first (it keeps trying until the fall counts), and you lose what you carry. "
						.. "Once you have respawned you are taken to the vehicle.",
					Confirm = "Kill And Teleport",
					Cancel = "Cancel",
					Callback = function(Accepted)
						if Accepted and Game.Teleport then
							Game.Teleport.VisitVehicle(Model)
						end
					end,
				})
			end,
		})

		Base.OnCleanup(function()
			Game.VehicleDropdown = nil
		end)
	end

	--@ respawn
	do
		local Section = Tab:Section({ Name = "Respawn", Icon = "reset", Side = 1 })

		local Fast = Section:Toggle({
			Name = "Instant Respawn",
			Default = false,
			Description = "Replaces the death screen: you respawn as soon as you die, looking at your body until you are back. You do not see who killed you, and how soon you return is up to the server.",
			Flag = "Misc/FastRespawn",
		})
		Fast:Settings():Slider({
			Name = "Death Camera",
			Min = 0,
			Max = 5,
			Default = 0,
			Decimals = 1,
			Suffix = " s",
			Tooltip = "How long you stay on your body before the respawn is asked for. 0 asks the moment you die.",
			Flag = "Misc/FastRespawn/Delay",
		})

		Section:Toggle({
			Name = "Auto Fix Loading Screen",
			Default = true,
			Description = "If the loading screen stays up after you spawn, clears it. With no character for a few seconds it asks the server to spawn you again, then opens the Play menu.",
			Flag = "Misc/AutoFixLoading",
		})
		Section:Button({
			Name = "Fix Respawn Screen",
			Tooltip = "For when you are stuck on the loading screen after dying. Clears it, and if you have no character, opens the Play menu so you can spawn again.",
			Callback = function()
				if Game.FixRespawn then
					Game.FixRespawn()
				end
			end,
		})

		Section:Toggle({
			Name = "Respawn Teleport",
			Default = false,
			Description = "After you die and respawn, moves you back to where you died. The server may refuse a jump that far.",
			Warning = true,
			Flag = "Misc/Respawn/Enabled",
		})
		Section:Slider({
			Name = "Fall Height",
			Min = 100,
			Max = 1500,
			Default = 300,
			Suffix = " st",
			Tooltip = "How high you are thrown. A smaller jump is less likely to be rubberbanded, a bigger fall hurts more.",
			Flag = "Misc/Kill/Height",
		})
		Section:Slider({
			Name = "Fall Speed",
			Min = 100,
			Max = 800,
			Default = 400,
			Suffix = " st/s",
			Tooltip = "How fast you are thrown down, and the least speed you keep until you land. Faster kills sooner and in fewer tries, a speed the server will not accept is rubberbanded.",
			Flag = "Misc/Kill/Speed",
		})
		Section:Button({
			Name = "Force Kill",
			Tooltip = "Throws you far up and lets you fall, trying again when the server puts you back. The game has no way to die on request.",
			Callback = function()
				Base.Window:Dialog({
					Title = "Force Kill",
					Text = "You will be thrown into the air and fall, again and again (up to 10 times) until it counts and you die. "
						.. "You lose what you carry. Get out of any vehicle first.",
					Confirm = "Kill Me",
					Cancel = "Cancel",
					Callback = function(Accepted)
						if Accepted and Game.Teleport then
							Game.Teleport.Kill()
						end
					end,
				})
			end,
		})
	end
end
