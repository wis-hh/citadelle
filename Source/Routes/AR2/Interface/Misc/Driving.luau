local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")

-- Everything here works only from the driver's seat: that is when the game gives you control of the vehicle's physics.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Vehicle",
		Icon = "wrench",
	})

	--@ fly
	do
		local Section = Tab:Section({ Name = "Vehicle Fly", Icon = "globe", Side = 1 })

		local Fly = Section:Toggle({
			Name = "Vehicle Fly",
			Default = false,
			KeybindName = "Vehicle Fly",
			Tooltip = "W and S fly where you look, A and D sideways, Space up, Left Control down. The server may notice a flying vehicle.",
			Warning = true,
			Flag = "Misc/Vehicle/Fly/Enabled",
		})
		Section:Slider({
			Name = "Fly Speed",
			Min = 10,
			Max = 1000,
			Default = 80,
			Suffix = " st/s",
			Tooltip = "How fast the vehicle flies.",
			Flag = "Misc/Vehicle/Fly/Speed",
		})
		Section:Slider({
			Name = "Ramp Time",
			Min = 0.1,
			Max = 5,
			Default = 1.5,
			Decimals = 1,
			Suffix = " s",
			Tooltip = "How long going from standing still to full speed takes, and the same to stop. Applies with Safe Flight off too. The server hurt the engine when the vehicle stopped dead from a very high speed, so a longer time is gentler.",
			Flag = "Misc/Vehicle/Fly/Ramp",
		})

		local Limit = Section:Toggle({
			Name = "Height Limit",
			Default = true,
			Tooltip = "Keeps the vehicle from rising more than this far above the ground, and brings it back down if it is higher. In case the server cannot take a vehicle that high.",
			Flag = "Misc/Vehicle/Fly/Limit",
		})
		Section:Slider({
			Name = "Max Height",
			Min = 5,
			Max = 300,
			Default = 20,
			Suffix = " st",
			Tooltip = "How far above the ground the vehicle may go.",
			Flag = "Misc/Vehicle/Fly/Height",
		})
		Section:Toggle({
			Name = "Lower On Damage",
			Default = true,
			Tooltip = "When the vehicle is hurt while flying, lowers Max Height by a third (down to 5), at most every few seconds, and brings it down to that height. Keeps lowering until the hits stop.",
			Flag = "Misc/Vehicle/Fly/LowerOnHit",
		})
		Section:Toggle({
			Name = "Safe Flight",
			Default = false,
			Tooltip = "Stops in front of walls and the ground instead of hitting them, turns gently and lands softly when you turn fly off. Hard impacts and sudden stops are what wreck a vehicle.",
			Flag = "Misc/Vehicle/Fly/Safe",
		})
		Section:Toggle({
			Name = "Suppress Vehicle Step",
			Default = false,
			Tooltip = "Stops the game's own driving step while you fly. The game moves the wheels, steers and adds drag to your vehicle every frame. Off for the length of the flight, the wheels stand still and nothing drags on it. It is switched back on when you land or leave the seat.",
			Flag = "Misc/Vehicle/Fly/NoStep",
		})
	end

	--@ handling
	do
		local Section = Tab:Section({ Name = "Handling", Icon = "gear", Side = 2 })

		Section:Slider({
			Name = "Top Speed",
			Min = 0.5,
			Max = 5,
			Default = 1,
			Decimals = 1,
			Suffix = "x",
			Tooltip = "Multiplies the top speed, forwards and in reverse. The server may notice speeds the vehicle cannot reach.",
			Warning = true,
			Flag = "Misc/Vehicle/Speed",
		})
		Section:Slider({
			Name = "Acceleration",
			Min = 0.5,
			Max = 5,
			Default = 1,
			Decimals = 1,
			Suffix = "x",
			Tooltip = "Motor strength: how fast it gets up to speed and climbs hills.",
			Warning = true,
			Flag = "Misc/Vehicle/Torque",
		})
		Section:Slider({
			Name = "Grip",
			Min = 0.5,
			Max = 3,
			Default = 1,
			Decimals = 1,
			Suffix = "x",
			Tooltip = "Tyre friction. Higher slides less in turns.",
			Warning = true,
			Flag = "Misc/Vehicle/Grip",
		})
		Section:Toggle({
			Name = "All Terrain",
			Default = false,
			Tooltip = "Sand, mud and grass drive like a road.",
			Warning = true,
			Flag = "Misc/Vehicle/AllTerrain",
		})
		Section:Toggle({
			Name = "Full Steering",
			Default = false,
			Tooltip = "Keeps the full turning angle at high speed.",
			Warning = true,
			Flag = "Misc/Vehicle/FullSteering",
		})
	end

	--@ utility
	do
		local Section = Tab:Section({ Name = "Driving Aids", Icon = "reset", Side = 2 })

		Section:Toggle({
			Name = "Keep Upright",
			Default = false,
			Tooltip = "Turns the vehicle back onto its wheels when it tips over.",
			Warning = true,
			Flag = "Misc/Vehicle/Upright",
		})
		Section:Toggle({
			Name = "Always Drivable",
			Default = false,
			Tooltip = "Keeps the throttle working when the server says the vehicle can't drive, most likely no fuel or a broken engine. The server may notice.",
			Warning = true,
			Flag = "Misc/Vehicle/AlwaysDrivable",
		})
		Section:Toggle({
			Name = "Ignore Tire Damage",
			Default = false,
			Tooltip = "Damaged wheels drive at full speed. Only the slowdown your own game applies is removed.",
			Warning = true,
			Needs = { "Hooks", "Upvalues" }, Flag = "Misc/Vehicle/NoTireDamage",
		})
		Section:Button({
			Name = "Flip Upright",
			Callback = function()
				if Game.Vehicle then
					Game.Vehicle.FlipUpright()
				end
			end,
		})
	end
end
