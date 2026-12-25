local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Hooks = require("@core/Hooks")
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
--    vehicle either. Upright sets a spin on a part this client already simulates. Fly gives the vehicle no speed at
--    all: before each physics step its assemblies are moved by their CFrames, and after it they are put where they
--    were placed with their velocities at zero, so the game only ever sees a vehicle that is standing still.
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

-- the turn toward Goal that fits in one step, as a CFrame that rotates about the seat. Rate is how fast the gap closes
-- (per second), Limit the most it may turn in a second.
local function TurnAbout(Seat, Goal, Rate, Delta, Limit)
	local Axis, Angle = (Goal.Rotation * Seat.CFrame.Rotation:Inverse()):ToAxisAngle()
	if Angle ~= Angle or Axis.Magnitude < 1e-3 then
		return CFrame.identity
	end

	local Step = Angle * (1 - math.exp(-Rate * Delta))
	if Limit then
		Step = math.min(Step, Limit * Delta)
	end

	local Centre = Seat.Position
	return CFrame.new(Centre) * CFrame.fromAxisAngle(Axis.Unit, Step) * CFrame.new(-Centre)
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

	--// Placing
	-- Fly moves the vehicle by its CFrames, never by a velocity. Every assembly is moved (turned about the seat, then
	-- shifted) with its velocities at zero, and where each one was put is kept. After the physics step, which drifts it
	-- (gravity, the springs) and gives it speed, each is put back there and the velocities are zero again, so the vehicle
	-- has no momentum before the step or after it, and nothing the game or the server reads says it moves.
	local Placed = {}

	local function Place(Controller, Offset, Turn)
		table.clear(Placed)
		local Transform = CFrame.new(Offset) * Turn

		for _, Root in GetRoots(Controller) do
			Root.AssemblyLinearVelocity = Vector3.zero
			Root.AssemblyAngularVelocity = Vector3.zero
			Root.CFrame = Transform * Root.CFrame
			Placed[Root] = Root.CFrame
		end
	end

	Tracker.Connection(RunService.PostSimulation:Connect(function()
		if next(Placed) == nil then
			return
		end

		for Root, At in Placed do
			if Root.Parent then
				Root.CFrame = At
				Root.AssemblyLinearVelocity = Vector3.zero
				Root.AssemblyAngularVelocity = Vector3.zero
			end
		end
		table.clear(Placed)
	end))

	--// Handling
	-- Each change is worked out from the value the vehicle came with, kept the first time it is changed, so moving a
	-- slider or turning a mod off puts back exactly what the game had.
	-- not weak: an Instance's handle can be collected while it lives, and the changed value would be taken as its own
	local Originals = {} -- table or instance -> { key = original }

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

		-- the game multiplies the wheel's friction by the ground's, and Roblox takes no more than 2 of it: beyond that the
		-- game's own code warns every frame (VehicleControler) and clamps it. So the wheel's friction is held at what the
		-- best ground it can meet allows, the same grip with no warnings.
		if type(Physics.Wheels) == "table" then
			local Worst = 1
			if type(Grips) == "table" then
				for _, Entry in Grips do
					if type(Entry) == "table" and type(Entry.Friction) == "number" then
						Worst = math.max(Worst, Entry.Friction)
					end
				end
			end

			for _, Wheel in Physics.Wheels do
				if type(Wheel) == "table" and type(Wheel.Friction) == "number" and Wheel.Friction * Worst > 2 then
					Set(Wheel, "Friction", 2 / Worst)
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
		-- with free cam on the keys fly the camera, not the vehicle
		return not Game.FreeCamActive and UserInputService:IsKeyDown(Key) and UserInputService:GetFocusedTextBox() == nil
	end

	-- the game never writes any of these, so they only have to follow the menu and the vehicle: ten times a second
	local AppliedTo, AppliedAt = nil, 0

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Controller = GetDriven()
		if not Controller then
			AppliedTo = nil
			return
		end

		-- the server's answer to the throttle report: false stops the throttle (most likely no fuel or a broken
		-- engine). Set every frame, as the next report overwrites it.
		if States["Misc/Vehicle/AlwaysDrivable"].Value then
			Controller.Drivable = true
		end

		local Now = os.clock()
		if AppliedTo ~= Controller or Now - AppliedAt >= 0.1 then
			AppliedTo, AppliedAt = Controller, Now
			pcall(ApplyHandling, Controller)
		end
	end))

	--// Safe flight
	-- The server decides whether a vehicle is hurt (its Health is an attribute it sets, the client never reports
	-- damage), and it cannot be read from here, so this only keeps flight from doing the things that wreck a vehicle in
	-- any physics game: changing speed in a single step, being pushed into a wall or the ground every step, spinning
	-- hard, and dropping from the sky at full speed when fly is turned off.
	--  * The speed asked for is approached over Ramp Time, instead of being set outright. This holds in both modes: the
	--    server's damage to the engine came at a sudden stop from a very high speed (609 st/s to 0), and it can only see
	--    positions, so how fast they change is what it judges.
	--  * Each step a box the size of the vehicle is cast ahead along its movement. The closer an obstacle is, the more
	--    of the speed into it is taken away, so it slows to a stop in front of it and slides along it.
	--  * Turning is limited to MaxSpin radians a second.
	--  * Turning fly off keeps the vehicle held and lowers it at LandSpeed until the ground is within a few studs.
	local MinRate = 60 -- studs per second, each second: the slowest the speed is changed, whatever the ramp time says

	-- one step from the speed the vehicle has to the one asked for: the whole top speed takes Ramp Time seconds
	local function Approach(Current, Goal, Delta)
		local Rate = math.max(MinRate, States["Misc/Vehicle/Fly/Speed"].Value / States["Misc/Vehicle/Fly/Ramp"].Value)
		local Difference = Goal - Current
		local Limit = Rate * Delta

		return if Difference.Magnitude <= Limit then Goal else Current + Difference.Unit * Limit
	end
	local LandSpeed, MaxSpin = 10, 2.5
	local Flight, WasFlying, Landing, LandingSince = Vector3.zero, false, false, 0

	local CastParams = RaycastParams.new()
	CastParams.FilterType = Enum.RaycastFilterType.Exclude

	local BoxOf, BoxUntil, BoxSize, BoxOffset = nil, 0, Vector3.zero, CFrame.identity

	-- a box the size of the vehicle moved by Direction, the first thing it would hit
	local function Cast(Controller, Direction)
		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character

		CastParams.FilterDescendantsInstances = { Controller.Instance, Character and Character.Instance or nil }
		CastParams.CollisionGroup = Controller.DriverSeat.CollisionGroup

		-- the box is measured every couple of seconds (it walks every part) and carried along by the model's pivot
		local Model = Controller.Instance
		local Pivot = Model:GetPivot()
		local Now = os.clock()

		if BoxOf ~= Model or Now > BoxUntil then
			local Frame, Size = Model:GetBoundingBox()
			BoxOf, BoxUntil, BoxSize, BoxOffset = Model, Now + 2, Size, Pivot:ToObjectSpace(Frame)
		end

		local Ok, Result = pcall(workspace.Blockcast, workspace, Pivot * BoxOffset, BoxSize, Direction, CastParams)

		return if Ok then Result else nil
	end

	-- whether the ground is at or above the bottom of the vehicle. The shapecast does not see what it already overlaps,
	-- so a vehicle set down into the floor would otherwise keep going down
	local function Grounded(Controller)
		local Pivot = Controller.Instance:GetPivot()
		local Middle = (Pivot * BoxOffset).Position

		return workspace:Raycast(Middle, Vector3.new(0, -(BoxSize.Y / 2 + 3), 0), CastParams) ~= nil
	end

	-- The height limit: how far above the ground the vehicle may be taken. The ground is the first thing below the seat
	-- (looked for ten times a second, a vehicle has no need for more). Up is taken away as the limit comes near, and
	-- above it the vehicle is brought gently back down. Nothing in the game's client limits height, so whether the server
	-- minds is only a guess, and this is how to find out.
	local GroundY, GroundAt, GroundOf = nil, 0, nil
	local GroundParams = RaycastParams.new()
	GroundParams.FilterType = Enum.RaycastFilterType.Exclude

	local function LimitHeight(Controller, Move)
		local Toggle = States["Misc/Vehicle/Fly/Limit"]
		if not Toggle or not Toggle.Value then
			return Move
		end

		local Seat = Controller.DriverSeat
		local Now = os.clock()

		if GroundOf ~= Controller.Instance or Now - GroundAt > 0.1 then
			local Current = Game.Classes.Players.get()
			local Character = Current and Current.Character

			GroundParams.FilterDescendantsInstances = { Controller.Instance, Character and Character.Instance or nil }
			local Hit = workspace:Raycast(Seat.Position, Vector3.new(0, -3000, 0), GroundParams)
			GroundY, GroundAt, GroundOf = if Hit then Hit.Position.Y else nil, Now, Controller.Instance
		end

		if not GroundY then
			return Move
		end

		local Limit = States["Misc/Vehicle/Fly/Height"].Value
		local Height = Seat.Position.Y - GroundY
		local Over = Height - Limit

		if Over > 2 then
			return Vector3.new(Move.X, math.min(Move.Y, -math.min(Over, LandSpeed)), Move.Z)
		elseif Move.Y > 0 then
			return Vector3.new(Move.X, Move.Y * math.clamp(-Over / 5, 0, 1), Move.Z)
		end

		return Move
	end

	-- the keys pressed as a velocity, and where the camera looks. With free cam or spectate on, the camera carries their
	-- view at this point of the frame (Spectate.luau), and your own is kept in RealView: the vehicle does not turn with theirs
	local function Wanted(Cap)
		local View = (Game.RealView or workspace.CurrentCamera).CFrame
		local Look, Right = View.LookVector, View.RightVector
		local Move = Vector3.zero

		if KeyDown(Enum.KeyCode.W) then Move += Look end
		if KeyDown(Enum.KeyCode.S) then Move -= Look end
		if KeyDown(Enum.KeyCode.D) then Move += Right end
		if KeyDown(Enum.KeyCode.A) then Move -= Right end
		if KeyDown(Enum.KeyCode.Space) then Move += Vector3.yAxis end
		if KeyDown(Enum.KeyCode.LeftControl) then Move -= Vector3.yAxis end

		if Move.Magnitude > 0 then
			local Speed = States["Misc/Vehicle/Fly/Speed"].Value
			Move = Move.Unit * (if Cap then math.min(Speed, Cap) else Speed)
		end

		return Move, Look
	end

	--// What hurts it
	-- The game never reports vehicle damage. Every part that matters (the body, the engine, the fuel tank, each wheel)
	-- carries a Health attribute the server sets, a Vector2 of what is left and the most, and the server decides what
	-- hurts it from what it can see of the vehicle. So each of them is watched, and when one drops while flying (or
	-- landing) what the server could see in the last second is told: which part, how fast it was going by its
	-- position, how sharply that changed, how high above the ground, and what it was inside of.
	local Parts, PartsFor, PartsAt = {}, nil, 0 -- part -> its health when last looked at
	local Trail, TrailAt = {}, 0 -- { time, position } for the last second or so
	local HealthTold = 0

	local function Describe(Part)
		local Parent = Part.Parent
		if Parent and Parent ~= PartsFor and Parent:IsA("Model") then
			return `{Parent.Name}/{Part.Name}`
		end
		return Part.Name
	end

	local function Speeds()
		local Peak, Sharpest, Last, LastTime = 0, 0, nil, nil
		local Previous = 0

		for Index = 2, #Trail do
			local From, To = Trail[Index - 1], Trail[Index]
			local Step = To[1] - From[1]

			if Step > 1e-3 then
				local Speed = (To[2] - From[2]).Magnitude / Step
				Peak = math.max(Peak, Speed)
				if Index > 2 then
					Sharpest = math.max(Sharpest, math.abs(Speed - Previous) / Step)
				end
				Previous = Speed
			end
		end

		return Peak, Sharpest, Previous
	end

	local function Report(Controller, Part, Was, Now)
		local Seat = Controller.DriverSeat
		local Peak, Sharpest, Current = Speeds()

		-- how far the ground is below, and what the vehicle is overlapping
		local Params = RaycastParams.new()
		Params.FilterType = Enum.RaycastFilterType.Exclude
		Params.FilterDescendantsInstances = { Controller.Instance }
		local Ground = workspace:Raycast(Seat.Position, Vector3.new(0, -2000, 0), Params)
		local Height = if Ground then math.round(Seat.Position.Y - Ground.Position.Y) else nil

		local Inside = {}
		if BoxOf == Controller.Instance then
			-- an overlap query takes OverlapParams, not the RaycastParams of the ray above
			local Overlap = OverlapParams.new()
			Overlap.FilterType = Enum.RaycastFilterType.Exclude
			Overlap.FilterDescendantsInstances = { Controller.Instance }
			local Found = workspace:GetPartBoundsInBox(Controller.Instance:GetPivot() * BoxOffset, BoxSize * 0.9, Overlap)
			for _, Other in Found do
				if #Inside < 4 then
					table.insert(Inside, Other.Name)
				end
			end
		end

		local Text = string.format(
			"Vehicle %s lost %d (%d left)  |  %d st/s, %s up, %s, set %d st/s%s",
			Describe(Part), math.round(Was - Now), math.round(Now), math.round(Current),
			if Height then tostring(Height) else "no ground", if #Inside > 0 then "inside " .. table.concat(Inside, ", ") else "clear",
			States["Misc/Vehicle/Fly/Speed"].Value, if States["Misc/Vehicle/Fly/Safe"].Value then ", safe" else ", unsafe"
		)

		warn(`[Citadelle] {Text}  |  peak {math.round(Peak)} st/s, fly {if WasFlying then "on" else "off"}, landing {tostring(Landing)}`)
		Base.Notify({ Text = Text, Icon = "info" })
	end

	-- A hit while flying is the server's sign that something it sees is wrong, and the hits are small and come one after
	-- another, so there is time to act on the first. The height limit is lowered by a third (never under 5 studs, and
	-- no more often than every few seconds) and the vehicle is brought down to it, which finds a height the server
	-- takes, if there is one, without anyone having to guess it.
	local LoweredAt = 0

	local function LowerHeight()
		local Toggle, Slider = States["Misc/Vehicle/Fly/LowerOnHit"], States["Misc/Vehicle/Fly/Height"]
		local Now = os.clock()

		if not Toggle or not Toggle.Value or not States["Misc/Vehicle/Fly/Enabled"].Value or Now - LoweredAt < 4 then
			return
		end

		local Current = Slider.Value
		local Lowered = math.max(5, math.floor(Current * 0.67))

		if Lowered < Current then
			LoweredAt = Now
			States["Misc/Vehicle/Fly/Limit"]:Set(true)
			Slider:Set(Lowered)
			Base.Notify(`Hurt in the air: height limit lowered to {Lowered} st.`, "info")
		end
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local Controller = GetDriven()

		if not Controller or not (WasFlying or Landing or States["Misc/Vehicle/Fly/Enabled"].Value) then
			PartsFor = nil
			table.clear(Parts)
			table.clear(Trail)
			return
		end

		local Now = os.clock()
		local Seat = Controller.DriverSeat

		-- the position as the server sees it, a second of it
		table.insert(Trail, { Now, Seat.Position })
		while #Trail > 2 and Now - Trail[1][1] > 1 do
			table.remove(Trail, 1)
		end

		-- the parts with a health, looked for again now and then (a vehicle has hundreds of parts)
		if PartsFor ~= Controller.Instance or Now - PartsAt > 3 then
			if PartsFor ~= Controller.Instance then
				table.clear(Parts)
			end
			PartsFor, PartsAt = Controller.Instance, Now

			for _, Part in Controller.Instance:GetDescendants() do
				if Part:IsA("BasePart") and typeof(Part:GetAttribute("Health")) == "Vector2" and not Parts[Part] then
					Parts[Part] = Part:GetAttribute("Health").X
				end
			end
		end

		for Part, Was in Parts do
			local Health = Part.Parent and Part:GetAttribute("Health")

			if not Part.Parent then
				Parts[Part] = nil
			elseif typeof(Health) == "Vector2" then
				if Health.X < Was - 0.5 and (WasFlying or Landing) and Now - HealthTold > 0.5 then
					HealthTold = Now
					Report(Controller, Part, Was, Health.X)
					LowerHeight()
				end
				Parts[Part] = Health.X
			end
		end
	end))

	--// Ignore tire damage
	-- The driver's game works the wheels' motors out itself, and slows a driven wheel whose condition (Health.Y) is under
	-- 0.8 (Classes/VehicleControler.lua setWheelSpeeds). That cut is divided back out right after the game applies it.
	-- Anything the server does to a damaged wheel stays.
	do
		local Step = Game.Classes.VehicleControler.Step
		local Index = Step and Hooks.FetchUpvalue(Step, "setWheelSpeeds")

		if Index then
			local SetSpeeds
			SetSpeeds = Hooks.new(debug.getupvalue(Step, Index), function(Controller, ...)
				SetSpeeds(Controller, ...)

				if not States["Misc/Vehicle/NoTireDamage"].Value then
					return
				end

				for _, Wheel in Controller.Wheels:GetChildren() do
					local Part = Wheel.PrimaryPart
					local Motor = Wheel:FindFirstChild("Drive Motor")
					local Info = Controller.Config.Physics.Wheels[Wheel.Name]
					local Health = Part and Part:GetAttribute("Health")

					if Motor and Info and Info.DoesDrive and typeof(Health) == "Vector2" and Health.Y < 0.8
						and Part:FindFirstChild("Attachment")
					then
						Motor.AngularVelocity /= 1 - (1 - Health.Y / 0.8) * 0.7
					end
				end
			end).Reference
		else
			warn("[Citadelle] ignore tire damage: could not find the wheel speed function")
		end
	end

	--// Suppress Step
	-- The game steps every vehicle it simulates on Stepped (Classes/VehicleControler.lua): Controller:Step reads the keys,
	-- moves the throttle and steering solvers, sets the wheels' drive motors and steering and adds the drag force. While flying
	-- that works against the flight: the wheels drive and brake against nothing and the drag drags. The step is looked up on
	-- the controller each time it runs, so a function placed on the controller itself takes its place and removing it puts
	-- the game's back. Everything is stopped first, with one last step with no keys, so the wheels are not left spinning.
	local Stepless = nil -- the controller whose step is replaced

	local function Release()
		if Stepless then
			rawset(Stepless, "Step", nil)
			Stepless = nil
		end
	end

	local function Suppress(Controller)
		if Stepless == Controller then
			return
		end

		Release()

		pcall(function()
			for _, Solver in { Controller.ThrottleSolver, Controller.SteerSolver } do
				Solver.Position, Solver.Velocity, Solver.Target = 0, 0, 0
			end
			Controller:Step(0, Vector3.zero)
		end)

		rawset(Controller, "Step", function() end)
		Stepless = Controller
	end

	Base.OnCleanup(Release)

	Tracker.Connection(RunService.PreSimulation:Connect(function(Delta)
		local Controller = GetDriven()
		if not Controller then
			Release()
			Flight, WasFlying, Landing = Vector3.zero, false, false
			return
		end

		-- kept for as long as the vehicle is flown or brought down, and given back once it is on the ground again
		if States["Misc/Vehicle/Fly/NoStep"].Value and (States["Misc/Vehicle/Fly/Enabled"].Value or WasFlying or Landing) then
			Suppress(Controller)
		else
			Release()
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
			Move = LimitHeight(Controller, Move)
			Delta = Delta or FlyStep

			if not WasFlying then
				Flight = Seat.AssemblyLinearVelocity
			end
			Flight = Approach(Flight, Move, Delta)

			Place(Controller, Flight * Delta, TurnAbout(Seat, SeatGoal(Seat, Look), 8, Delta))
			WasFlying, Landing = true, false
			return
		end

		-- fly was just turned off: hold the vehicle and bring it down
		if WasFlying and not Flying then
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
			else
				Move = LimitHeight(Controller, Move)
			end

			-- towards the speed asked for, never straight to it
			Flight = Approach(Flight, Move, Delta)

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

			Place(Controller, Flight * Delta, TurnAbout(Seat, SeatGoal(Seat, Look), 8, Delta, MaxSpin))

			-- on the way down: let go once the ground is a few studs below, or after a long time with none
			if Landing and (Cast(Controller, Vector3.new(0, -3, 0)) or Grounded(Controller) or os.clock() - LandingSince > 25) then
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
