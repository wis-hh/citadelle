local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

-- How AR2 vehicles work (Classes/VehicleControler.lua):
--  * The server hands the driver network ownership ("Take Vehicle Ownership"), and VehicleControler.new makes a
--    controller for it. From then on this client simulates the vehicle's physics, and the server only hears the
--    throttle and steering, every 0.1s ("Vehicle Report Input"). Its answer is stored in Controller.Drivable.
--  * Driving spins the "Drive Motor" hinge of each wheel at Config.Physics.DriveSpeed (ReverseSpeed backwards),
--    scaled by the grip of the ground under it (Config.Physics.MaterialGrip). Steering turns the steering wheels by
--    SteerAngle, less and less between FullSteeringUntil and NoSteeringAfter. Config is the vehicle's own module, so
--    changing it changes only that vehicle, on this client.
--  * The client's mover check (Classes/Characters.lua) only looks inside your character, but nothing is added to the
--    vehicle either: fly and upright set velocities on parts this client already simulates.
-- Everything here needs you in the driver's seat with the controller made, because without ownership the server
-- simulates the vehicle and changes here would do nothing.

local FlyStep = 1 / 60

-- the controller of the vehicle you are driving, or nil
local function GetDriven()
	local Current = Game.Classes.Players.get()
	local Character = Current and Current.Character

	if not Character or not Character.Sitting or not Character.IsVehicleDriver or not Character.Vehicle then
		return nil
	end

	local Controller = Game.Classes.VehicleControler.get(Character.Vehicle)
	if Controller and not Controller.Destroyed and Controller.DriverSeat and Controller.Config then
		return Controller
	end

	return nil
end

-- the seat is upright with the driver and faces where the vehicle drives, whichever way the model was built
local function SeatGoal(Seat, Forward, Position)
	local Flat = Vector3.new(Forward.X, 0, Forward.Z)
	if Flat.Magnitude < 1e-3 then
		Flat = Vector3.new(Seat.CFrame.LookVector.X, 0, Seat.CFrame.LookVector.Z)
	end
	if Flat.Magnitude < 1e-3 then
		Flat = Vector3.new(0, 0, -1)
	end

	return CFrame.lookAt(Position or Vector3.zero, (Position or Vector3.zero) + Flat.Unit)
end

-- the spin that turns the seat (and with it the whole body, which it is welded to) toward Goal
local function TurnToward(Seat, Goal, Rate)
	local Axis, Angle = (Goal.Rotation * Seat.CFrame.Rotation:Inverse()):ToAxisAngle()
	if Angle ~= Angle or Axis.Magnitude < 1e-3 then
		return Vector3.zero
	end
	return Axis.Unit * Angle * Rate
end

return function(self)
	--// Roots
	-- the body and each wheel are separate assemblies held together by constraints, so fly moves every one of them
	local Roots, RootsFor, RootsAt = {}, nil, 0

	local function GetRoots(Controller)
		if RootsFor ~= Controller.Instance or os.clock() - RootsAt > 1 then
			RootsFor, RootsAt = Controller.Instance, os.clock()
			table.clear(Roots)

			local Seen = {}
			for _, Part in Controller.Instance:GetDescendants() do
				if Part:IsA("BasePart") and not Part.Anchored then
					local Root = Part.AssemblyRootPart
					if Root and not Seen[Root] then
						Seen[Root] = true
						table.insert(Roots, Root)
					end
				end
			end
		end

		return Roots
	end

	--// Handling
	-- Each change is worked out from the value the vehicle came with, kept the first time it is changed, so moving a
	-- slider or turning a mod off puts back exactly what the game had.
	local Originals = setmetatable({}, { __mode = "k" }) -- table or instance -> { key = original }

	local function Set(Object, Key, Value)
		local Saved = Originals[Object]
		if not Saved then
			Saved = {}
			Originals[Object] = Saved
		end
		if Saved[Key] == nil then
			Saved[Key] = Object[Key]
		end
		if Object[Key] ~= Value then
			Object[Key] = Value
		end
	end

	local function Original(Object, Key)
		local Saved = Originals[Object]
		if Saved and Saved[Key] ~= nil then
			return Saved[Key]
		end
		return Object[Key]
	end

	local function RestoreAll()
		for Object, Saved in Originals do
			for Key, Value in Saved do
				pcall(function()
					Object[Key] = Value
				end)
			end
		end
		table.clear(Originals)
	end
	Base.OnCleanup(RestoreAll)

	local function ApplyHandling(Controller)
		local Physics = Controller.Config.Physics
		if type(Physics) ~= "table" then
			return
		end

		local Speed = States["Misc/Vehicle/Speed"].Value
		Set(Physics, "DriveSpeed", Original(Physics, "DriveSpeed") * Speed)
		Set(Physics, "ReverseSpeed", Original(Physics, "ReverseSpeed") * Speed)

		-- the steering is cut down between these two speeds, pushing both far out keeps all of it
		local FullSteering = States["Misc/Vehicle/FullSteering"].Value
		Set(Physics, "FullSteeringUntil", if FullSteering then 1e5 else Original(Physics, "FullSteeringUntil"))
		Set(Physics, "NoSteeringAfter", if FullSteering then 1e5 + 1 else Original(Physics, "NoSteeringAfter"))

		local Grip = States["Misc/Vehicle/Grip"].Value
		if type(Physics.Wheels) == "table" then
			for _, Wheel in Physics.Wheels do
				if type(Wheel) == "table" and type(Wheel.Friction) == "number" then
					Set(Wheel, "Friction", Original(Wheel, "Friction") * Grip)
				end
			end
		end

		-- sand, mud and grass slow the wheels and make them slide: every ground drives like the default one
		local AllTerrain = States["Misc/Vehicle/AllTerrain"].Value
		local Grips = Physics.MaterialGrip
		if type(Grips) == "table" and type(Grips.Default) == "table" then
			local Default = Grips.Default
			for Name, Entry in Grips do
				if Name ~= "Default" and type(Entry) == "table" then
					Set(Entry, "Friction", if AllTerrain then Original(Default, "Friction") else Original(Entry, "Friction"))
					Set(Entry, "Speed", if AllTerrain then Original(Default, "Speed") else Original(Entry, "Speed"))
				end
			end
		end

		-- the drive motors' strength, which is how fast the vehicle gets up to speed and climbs hills
		local Torque = States["Misc/Vehicle/Torque"].Value
		for _, Wheel in Controller.Wheels:GetChildren() do
			local Motor = Wheel:FindFirstChild("Drive Motor")
			if Motor and Motor:IsA("HingeConstraint") then
				Set(Motor, "MotorMaxTorque", Original(Motor, "MotorMaxTorque") * Torque)
			end
		end

		-- the server's answer to the throttle report: false stops the throttle (most likely no fuel or a broken
		-- engine). Set every frame, as the next report overwrites it.
		if States["Misc/Vehicle/AlwaysDrivable"].Value then
			Controller.Drivable = true
		end
	end

	--// Flip upright, for the button: lifts the vehicle a little and stands it on its wheels, facing the same way
	local function FlipUpright()
		local Controller = GetDriven()
		if not Controller then
			Base.Notify("Get in the driver's seat first.", "info")
			return
		end

		local Seat = Controller.DriverSeat
		local Goal = SeatGoal(Seat, Seat.CFrame.LookVector, Seat.Position + Vector3.new(0, 4, 0))
		local Model = Controller.Instance

		Model:PivotTo(Goal * Seat.CFrame:ToObjectSpace(Model:GetPivot()))
		for _, Root in GetRoots(Controller) do
			Root.AssemblyLinearVelocity = Vector3.zero
			Root.AssemblyAngularVelocity = Vector3.zero
		end
	end

	Game.Vehicle = { FlipUpright = FlipUpright }

	local function KeyDown(Key)
		return UserInputService:IsKeyDown(Key) and UserInputService:GetFocusedTextBox() == nil
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Controller = GetDriven()
		if Controller then
			pcall(ApplyHandling, Controller)
		end
	end))

	--// Safe flight
	-- The server decides whether a vehicle is hurt (its Health is an attribute it sets, the client never reports
	-- damage), and it cannot be read from here, so this only keeps flight from doing the things that wreck a vehicle in
	-- any physics game: changing speed in a single step, being pushed into a wall or the ground every step, spinning
	-- hard, and dropping from the sky at full speed when fly is turned off.
	--  * The speed asked for is approached at Acceleration, and slowed at Braking, instead of being set outright.
	--  * Each step a box the size of the vehicle is cast ahead along its movement. The closer an obstacle is, the more
	--    of the speed into it is taken away, so it slows to a stop in front of it and slides along it.
	--  * Turning is limited to MaxSpin radians a second.
	--  * Turning fly off keeps the vehicle held and lowers it at LandSpeed until the ground is within a few studs.
	local Acceleration, Braking = 90, 140 -- studs per second, each second
	local LandSpeed, MaxSpin = 10, 2.5
	local Flight, WasFlying, Landing, LandingSince = Vector3.zero, false, false, 0

	local CastParams = RaycastParams.new()
	CastParams.FilterType = Enum.RaycastFilterType.Exclude

	-- a box the size of the vehicle moved by Direction, the first thing it would hit
	local function Cast(Controller, Direction)
		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character

		CastParams.FilterDescendantsInstances = { Controller.Instance, Character and Character.Instance or nil }
		CastParams.CollisionGroup = Controller.DriverSeat.CollisionGroup

		local Frame, Size = Controller.Instance:GetBoundingBox()
		local Ok, Result = pcall(workspace.Blockcast, workspace, Frame, Size, Direction, CastParams)

		return if Ok then Result else nil
	end

	-- the keys pressed as a velocity, and where the camera looks
	local function Wanted()
		local Camera = workspace.CurrentCamera
		local Look, Right = Camera.CFrame.LookVector, Camera.CFrame.RightVector
		local Move = Vector3.zero

		if KeyDown(Enum.KeyCode.W) then Move += Look end
		if KeyDown(Enum.KeyCode.S) then Move -= Look end
		if KeyDown(Enum.KeyCode.D) then Move += Right end
		if KeyDown(Enum.KeyCode.A) then Move -= Right end
		if KeyDown(Enum.KeyCode.Space) then Move += Vector3.yAxis end
		if KeyDown(Enum.KeyCode.LeftControl) then Move -= Vector3.yAxis end

		if Move.Magnitude > 0 then
			Move = Move.Unit * States["Misc/Vehicle/Fly/Speed"].Value
		end

		return Move, Look
	end

	-- the vehicle's own Health attribute (current, most), the server's word for how hurt it is. A drop while flying is
	-- told, with what the vehicle was doing, so what is still hurting it can be seen.
	local HealthOf, HealthWas, HealthTold = nil, nil, 0

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local Controller = GetDriven()
		local Part = Controller and Controller.Instance.PrimaryPart
		local Health = Part and Part:GetAttribute("Health")

		if typeof(Health) ~= "Vector2" then
			HealthOf, HealthWas = nil, nil
			return
		end

		if HealthOf == Part and HealthWas and Health.X < HealthWas - 0.5 and (WasFlying or Landing)
			and os.clock() - HealthTold > 2
		then
			HealthTold = os.clock()
			local Velocity = Part.AssemblyLinearVelocity

			Base.Notify({
				Text = string.format(
					"Vehicle lost %d health (%d left)  |  %d st/s, %d up",
					math.round(HealthWas - Health.X), math.round(Health.X), math.round(Velocity.Magnitude), math.round(Velocity.Y)
				),
				Icon = "info",
			})
		end

		HealthOf, HealthWas = Part, Health.X
	end))

	Tracker.Connection(RunService.PreSimulation:Connect(function(Delta)
		local Controller = GetDriven()
		if not Controller then
			Flight, WasFlying, Landing = Vector3.zero, false, false
			return
		end

		-- again here: the vehicle steps on Stepped, and a report answered since the last frame may have reset it
		if States["Misc/Vehicle/AlwaysDrivable"].Value then
			Controller.Drivable = true
		end

		local Seat = Controller.DriverSeat

		--// Fly
		-- Every part of the vehicle gets the velocity of the keys pressed, before each physics step: W and S along where
		-- the camera looks, A and D sideways, Space up and Left Control down. Gravity for the step is added back so
		-- it hovers still with no keys down. The body is turned to face the way the camera looks and kept level.
		local Flying = States["Misc/Vehicle/Fly/Enabled"].Value
		local Safe = States["Misc/Vehicle/Fly/Safe"].Value

		if Flying and not Safe then
			local Move, Look = Wanted()
			local Velocity = Move + Vector3.new(0, workspace.Gravity * (Delta or FlyStep), 0)

			for _, Root in GetRoots(Controller) do
				Root.AssemblyLinearVelocity = Velocity
			end

			Seat.AssemblyAngularVelocity = TurnToward(Seat, SeatGoal(Seat, Look), 8)
			WasFlying, Landing = true, false
			return
		end

		-- fly was just turned off: hold the vehicle and bring it down
		if WasFlying and not Flying and Safe then
			Landing, LandingSince = true, os.clock()
		end
		-- fly was just turned on: start from the speed it already has, so nothing jumps
		if Flying and not WasFlying then
			Flight = Seat.AssemblyLinearVelocity
		end
		if Flying then
			Landing = false
		end
		WasFlying = Flying

		if Flying or Landing then
			local Move, Look = Wanted()
			if Landing then
				Move = Vector3.new(0, -LandSpeed, 0)
				Look = Seat.CFrame.LookVector
			end

			-- towards the speed asked for, never straight to it
			local Difference = Move - Flight
			local Limit = (if Move.Magnitude < Flight.Magnitude then Braking else Acceleration) * Delta
			Flight = if Difference.Magnitude <= Limit then Move else Flight + Difference.Unit * Limit

			-- the closer something ahead is, the more of the speed into it goes
			local Speed = Flight.Magnitude
			if Speed > 0.5 then
				local Reach = Speed * 0.4 + 2
				local Hit = Cast(Controller, Flight.Unit * Reach)

				if Hit and Hit.Normal.Magnitude > 0.5 then
					local Near = 1 - math.clamp(Hit.Distance / Reach, 0, 1)
					local Into = Flight:Dot(Hit.Normal)

					if Into < 0 then
						Flight -= Hit.Normal * Into * Near
					end
				end
			end

			local Velocity = Flight + Vector3.new(0, workspace.Gravity * Delta, 0)
			for _, Root in GetRoots(Controller) do
				Root.AssemblyLinearVelocity = Velocity
			end

			local Spin = TurnToward(Seat, SeatGoal(Seat, Look), 8)
			Seat.AssemblyAngularVelocity = if Spin.Magnitude > MaxSpin then Spin.Unit * MaxSpin else Spin

			-- on the way down: let go once the ground is a few studs below, or after a long time with none
			if Landing and (Cast(Controller, Vector3.new(0, -3, 0)) or os.clock() - LandingSince > 25) then
				Landing = false
			end

			return
		end

		--// Keep upright
		-- once the vehicle tips past about 60 degrees it is turned back onto its wheels, at the speed it fell over
		if States["Misc/Vehicle/Upright"].Value then
			local Up = Seat.CFrame.UpVector
			if Up.Y < 0.5 then
				Seat.AssemblyAngularVelocity = TurnToward(Seat, SeatGoal(Seat, Seat.CFrame.LookVector), 4)
			end
		end
	end))
end
