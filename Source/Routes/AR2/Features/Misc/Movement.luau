local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local MinDistance = 4 -- studs, the closest the third person lock lets the camera come
local StepName = "Citadelle Third Person"

-- The character camera (Abstracts/Cameras/Character) is stepped by Libraries/Cameras at render priority 10. That
-- library reports and kills the camera if its Step function is replaced, so nothing here replaces a function of it:
-- third person is done by changing its state just before it steps, and the shake by changing its springs.
return function(self)
	--// Teleport
	-- Dying puts you back at a spawn far from where you died. This remembers where you died and, once you have
	-- respawned, moves you back there. Where you are is read every frame while you are alive. When the character is
	-- removed at zero health (Classes/Players.lua "Character Dead" sets the health to 0 and then unloads it), the last of
	-- those positions is the place of death.
	-- The move itself is the game's own: its "Teleport Sequence" network handler (Classes/Players.lua), the one the
	-- server runs to teleport you. That handler fades the screen, anchors the character, puts it at the position, asks
	-- the world to load the map there (weight 100, and waits for it), waits until there is ground under it, and only then
	-- lets go. The same call moves you to another player. Like the other network handlers it sits in a table that is an
	-- upvalue of Network.Add.
	-- The server may still rubberband a position it does not accept (the "Rubberbanding" event in Classes/Players.lua),
	-- and there is no way to see from the client how far it allows a move.
	local Handlers

	for _, Value in debug.getupvalues(Game.Libraries.Network.Add) do
		if type(Value) == "table" and rawget(Value, "Teleport Sequence") then
			Handlers = Value
			break
		end
	end

	local Teleport = Handlers and Handlers["Teleport Sequence"]
	local KillPush = 150 -- studs a second down at the start of the fall
	local LastPoint, DeathPoint, Pending, Moving = nil, nil, false, false
	-- while a force kill is falling, where you are is not where you died, so the last position stops being updated
	local Frozen = false
	local VehicleSpot

	-- After a spawn the server places the character itself with this same handler. Sending a second teleport of our
	-- own after that gets us rubberbanded, so the handler is wrapped instead: when we are going somewhere after a spawn
	-- (back to the death point, or to a player), the position the server sends is swapped for ours. It is the server's
	-- own teleport, at the moment it expects one, only to another place. Our own calls go to the original and are not
	-- counted. If the server sends none within FallbackWait seconds, we send ours once it has been quiet for SettleTime.
	local SettleTime, FallbackWait = 1.5, 6
	local Armed, Settled = false, 0
	local Destination -- gives the point the next teleport from the server should go to, or nil when there is none
	local Redirected = false

	if Handlers then
		Handlers["Teleport Sequence"] = function(Origin, ...)
			if Destination and typeof(Origin) == "Vector3" then
				local Point = Destination()
				Destination = nil

				if Point then
					Origin, Redirected = Point, true
				end
			end

			local Results = table.pack(Teleport(Origin, ...))

			if Armed then
				Settled = os.clock() + SettleTime
			end

			return table.unpack(Results, 1, Results.n)
		end

		Base.OnCleanup(function()
			Handlers["Teleport Sequence"] = Teleport
		end)
	end

	-- The server answers a position it does not accept with the "Rubberbanding" event (Classes/Players.lua), which makes
	-- the game drop whatever you hold and put you back. A force kill watches for it, to know a try was undone at once.
	local Rubberbanded = 0
	local Rubber = Handlers and Handlers["Rubberbanding"]

	if Rubber then
		Handlers["Rubberbanding"] = function(Value, ...)
			if Value then
				Rubberbanded = os.clock()
			end

			return Rubber(Value, ...)
		end

		Base.OnCleanup(function()
			Handlers["Rubberbanding"] = Rubber
		end)
	end

	local function GoTo(Point)
		if Moving then
			return
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character

		if not Character or not Character.RootPart then
			Base.Notify("Spawn in first.", "info")
			return
		end

		if not Teleport then
			Base.Notify("The game's teleport was not found.", "info")
			return
		end

		Moving = true

		-- origin, fast map loading, fade the screen: the same three things the server sends
		local Ok, Error = pcall(Teleport, Point, true, true)

		Moving = false

		if not Ok then
			warn("[Citadelle] teleport:", Error)
		end
	end

	--// Force kill
	-- The client has no request to die: health is the server's, and nothing in the game's client asks for a death. What
	-- the client can do is a long fall, which the server judges the way it judges any fall (the game's own fall handling
	-- in Classes/Characters.lua only plays an animation). So the character is moved straight up and let go with a push
	-- down, with the start of the fall set at the new height as the game does when you leave the ground.
	-- The server does not always take it: it may rubberband the move, or the landing is not counted. So a try is watched
	-- until it ends one of three ways: you die, the server rubberbands you, or you land unhurt (given a moment for the
	-- damage to arrive). Anything but death is followed by another try, up to MaxTries.
	local MaxTries = 10
	local Killing = false
	-- where to go after the next spawn, when the kill was made for that: { Name, Where, Gone }. Where gives the point
	-- when it is used (a player or a vehicle moves while you wait) and nothing once the place is gone.
	local Visit

	local function IsDead(Character)
		local Current = Game.Classes.Players.get()
		return Current.Character ~= Character or Character.Health:Get() <= 0
	end

	-- one throw, true when it ended in a death
	local function Throw(Character, Root)
		local Ground = Root.Position
		local Started = os.clock()
		local Landed

		if States["Misc/Kill/Method"].Value == "Void" then
			-- under the map: parts that fall below this height are destroyed by the engine
			Root.CFrame = CFrame.new(Ground.X, workspace.FallenPartsDestroyHeight - 100, Ground.Z)
			Root.AssemblyLinearVelocity = Vector3.zero
		else
			Root.CFrame = Root.CFrame + Vector3.new(0, States["Misc/Kill/Height"].Value, 0)
			Root.AssemblyLinearVelocity = Vector3.new(0, -KillPush, 0)
			Character.FallingStarted = Root.Position.Y
		end

		while os.clock() - Started < 9 do
			task.wait()

			if IsDead(Character) then
				return true
			end

			-- the body is gone: a death only once the server says so
			if not Root.Parent then
				local Gone = os.clock()
				while os.clock() - Gone < 4 do
					if IsDead(Character) then
						return true
					end
					task.wait(0.1)
				end

				return false
			end

			if Rubberbanded >= Started then
				return false
			end

			if Root.Position.Y < Ground.Y + 25 and os.clock() - Started > 0.5 then
				Landed = Landed or os.clock()

				if os.clock() - Landed > 1.5 then
					return false
				end
			end
		end

		return false
	end

	-- true when you died, false when it did not work, nil when one is already running
	local function KillLoop()
		if Killing then
			return nil
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Root = Character and Character.RootPart

		if not Root then
			Base.Notify("Spawn in first.", "info")
			return false
		elseif Character.Sitting then
			Base.Notify("Get out of the vehicle first.", "info")
			return false
		elseif States["Misc/Float/Enabled"].Value then
			Base.Notify("Turn Float off first.", "info")
			return false
		end

		Killing = true

		-- where you stood is where you died, for Respawn Teleport
		LastPoint, Frozen = Root.Position, true
		task.delay(150, function()
			Frozen = false
		end)

		local Died = false

		for Try = 1, MaxTries do
			Root = Character.RootPart

			if IsDead(Character) then
				Died = true
				break
			end

			if not Root or not Root.Parent then
				break
			end

			if Try > 1 then
				Base.Notify(`Force kill: try {Try} of {MaxTries}`, "info")
			end

			if Throw(Character, Root) then
				Died = true
				break
			end

			-- the game holds you while it rubberbands you: wait for it to let go, then go again
			local Waited = os.clock()
			while Character.Rubberbanding and os.clock() - Waited < 5 and not IsDead(Character) do
				task.wait(0.1)
			end

			if IsDead(Character) then
				Died = true
				break
			end

			task.wait(0.5)
		end

		Killing = false

		if not Died then
			Frozen = false
			Base.Notify("Force kill did not work.", "info")
		end

		return Died
	end

	-- Where to stand for a vehicle: above its driver's seat, over the roof. The teleport waits for ground under the point
	-- and lets go, so you land on the vehicle next to its seat, within reach of the prompt.
	function VehicleSpot(Model)
		if typeof(Model) ~= "Instance" or not Model.Parent then
			return nil
		end

		local Seats = Model:FindFirstChild("Seats")
		local Seat = Seats and Seats:FindFirstChild("Driver")
		local Part = if Seat and Seat:IsA("BasePart") then Seat else Model.PrimaryPart

		return Part and Part.Position + Vector3.new(0, 8, 0)
	end

	-- Every vehicle in the world, each with a label of its own that stays with it (Humvee 1, Humvee 2, ...), so a choice
	-- made in the menu is still the same vehicle when the list is read again. Sorted by label.
	local Labels = setmetatable({}, { __mode = "k" })

	local function VehicleList()
		local Folder = workspace:FindFirstChild("Vehicles")
		local List, Taken, Models = {}, {}, {}

		if not Folder then
			return List
		end

		for _, Model in Folder:GetChildren() do
			if Model:IsA("Model") then
				table.insert(Models, Model)
				if Labels[Model] then
					Taken[Labels[Model]] = true
				end
			end
		end

		for _, Model in Models do
			local Label = Labels[Model]

			if not Label then
				local Number = 1
				while Taken[`{Model.Name} {Number}`] do
					Number += 1
				end

				Label = `{Model.Name} {Number}`
				Labels[Model], Taken[Label] = Label, true
			end

			table.insert(List, { Label = Label, Model = Model })
		end

		table.sort(List, function(A, B)
			return A.Label < B.Label
		end)

		return List
	end

	-- the vehicle closest to you
	local function NearestVehicle()
		local Current = Game.Classes.Players.get()
		local Root = Current and Current.Character and Current.Character.RootPart
		local Origin = if Root then Root.Position else workspace.CurrentCamera.CFrame.Position

		local Best, Distance = nil, math.huge
		for _, Entry in VehicleList() do
			local Spot = VehicleSpot(Entry.Model)
			if Spot and (Spot - Origin).Magnitude < Distance then
				Best, Distance = Entry.Model, (Spot - Origin).Magnitude
			end
		end

		return Best, Distance
	end

	Game.Teleport = {
		Vehicles = VehicleList,
		NearestVehicle = NearestVehicle,
		-- back to the last place of death, any time
		Death = function()
			if DeathPoint then
				task.spawn(GoTo, DeathPoint + Vector3.new(0, 1, 0))
			else
				Base.Notify("You have not died yet.", "info")
			end
		end,
		Kill = function()
			task.spawn(KillLoop)
		end,
		-- to another player: die, and go to where they are once you have spawned. A jump made right after a spawn is the
		-- one the server has not been fighting.
		Visit = function(Target)
			if not Target or Target.Parent ~= Players then
				Base.Notify("That player is not here anymore.", "info")
				return
			end

			Visit = {
				Name = Target.DisplayName,
				Gone = "They are not in the server anymore.",
				Where = function()
					local Root = Target.Parent == Players and Target.Character and Target.Character:FindFirstChild("HumanoidRootPart")
					return Root and Root.Position + Vector3.new(0, 3, 0)
				end,
			}

			task.spawn(function()
				if KillLoop() == false then
					Visit = nil
				end
			end)
		end,
		-- the same for a vehicle (its model), by dying and being spawned there, or straight away with Direct
		VisitVehicle = function(Model, Direct)
			if not VehicleSpot(Model) then
				Base.Notify("That vehicle is gone.", "info")
				return
			end

			if Direct then
				Base.Notify(`Teleporting to the {Model.Name}.`, "info")
				task.spawn(GoTo, VehicleSpot(Model))
				return
			end

			Visit = {
				Name = `the {Model.Name}`,
				Gone = "That vehicle is gone.",
				Where = function()
					return VehicleSpot(Model)
				end,
			}

			task.spawn(function()
				if KillLoop() == false then
					Visit = nil
				end
			end)
		end,
	}
	Base.OnCleanup(function()
		Game.Teleport = nil
		Game.SpawnDestination, Game.SpawnMoved = nil, nil
	end)

	-- the menu's vehicle list is kept up to date while the menu is open
	Tracker.NewThread(function()
		local Shown = nil

		while true do
			task.wait(1)

			local Dropdown = Game.VehicleDropdown
			if Dropdown and Base.Window.Visible then
				local Names = {}
				for _, Entry in VehicleList() do
					table.insert(Names, Entry.Label)
				end

				local Key = table.concat(Names, "|")
				if Key ~= Shown then
					Shown = Key
					Dropdown:SetOptions(Names)
				end
			end
		end
	end)

	local Player = Game.Classes.Players.get()

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local Character = Player.Character
		local Root = Character and Character.RootPart

		if not Frozen and Root and Root.Parent and Character.Health:Get() > 0 then
			LastPoint = Root.Position
		end
	end))

	Tracker.Connection(Player.CharacterRemoving:Connect(function(Character)
		-- removed with no health left is a death, anything else (leaving the game, going to the menu) is not
		if LastPoint and Character.Health and Character.Health:Get() <= 0 then
			DeathPoint, Pending = LastPoint, true

			-- where the next spawn should land, given to the game's own spawn (the "Spawn" case of World.Set in
			-- Hooks.luau) so it never stands at the server's spawn first. Looked up when it is used, a player moves.
			local Goal, Back = Visit, DeathPoint
			Game.SpawnMoved = false

			if Goal then
				Game.SpawnDestination = Goal.Where
			elseif States["Misc/Respawn/Enabled"].Value then
				Game.SpawnDestination = function()
					return Back + Vector3.new(0, 1, 0)
				end
			end
		end
	end))

	Tracker.Connection(Player.CharacterAdded:Connect(function(Character)
		Frozen = false

		-- the spawn was moved while the game still held the character (Hooks.luau): there is nothing left to do. A
		-- destination that was never used is dropped, and the teleport below is the way left.
		Game.SpawnDestination = nil

		if Game.SpawnMoved then
			Game.SpawnMoved = false

			local Moved = Visit
			Visit, Pending = nil, false

			Base.Notify(if Moved then `Spawned next to {Moved.Name}.` else "Spawned where you died.", "info")
			return
		end

		-- where to go after this spawn: the player a kill was made for, or else back to the death point when Respawn
		-- Teleport is on. Looked up when it is time, a player moves while you wait.
		local Target = Visit
		Visit = nil

		local Where
		if Target then
			Where = Target.Where
		elseif Pending and States["Misc/Respawn/Enabled"].Value and DeathPoint then
			Where = function()
				return DeathPoint + Vector3.new(0, 1, 0)
			end
		end
		Pending = false

		if not Where then
			return
		end

		local Started = os.clock()
		Armed, Settled, Redirected, Destination = true, Started + SettleTime, false, Where

		Tracker.NewThread(function()
			-- the server's own placement is redirected in the wrapper above; wait for it, or for it not to come
			while not Redirected and (os.clock() - Started < FallbackWait or os.clock() < Settled) do
				task.wait(0.1)
			end

			Armed, Destination = false, nil

			local Name = if Target then Target.Name else nil

			if Redirected then
				Base.Notify(if Name then `Sent to {Name}.` else "Sent back to where you died.", "info")
				return
			end

			-- died again, or left, while waiting, or Respawn Teleport was turned off
			if Player.Character ~= Character or (not Target and not States["Misc/Respawn/Enabled"].Value) then
				return
			end

			local Point = Where()
			if not Point then
				Base.Notify(if Target then Target.Gone else "They are not in the server anymore.", "info")
				return
			end

			-- the server never placed you, so there is nothing to swap: this one is ours
			Base.Notify(if Name then `Teleporting to {Name}.` else "Teleporting back to where you died.", "info")
			GoTo(Point)
		end)
	end))

	--// Float
	-- Classes/Characters.lua checks the character every 0.1s for BodyMovers, VectorForce, LineForce, Torque and
	-- Align* constraints and reports any it finds, so nothing is added to the character. Instead the root's upward
	-- velocity is set before every physics step, gravity included: the humanoid falls into Freefall and you rise at Rise
	-- Speed, still steering with the normal air control.
	-- Landing: the game plays the fall impact (and the server most likely deals damage) when you land more than
	-- FallDamageStart below Character.FallingStarted, the height a fall began. While floating, and while a slowed fall is
	-- running, FallingStarted is kept at your current height, so a gentle landing is not counted as a long drop.
	-- Slow Fall only covers the way down after a float, until you land, so normal falls are untouched
	-- No Fall Damage covers every fall. The game's client only plays an animation on landing; the damage is the server's,
	-- worked out from the position and velocity that each state report carries. The character is the client's to move,
	-- so what is done is real and the reports stay true: the fall is never faster than a limit that shrinks as the ground
	-- gets closer (2.5 a second for every stud, down to Landing Speed), so it ends in a walking-pace landing, and
	-- FallingStarted is kept at the current height. If the server counts the height of the drop and not the speed it
	-- lands at, this will not stop it, and there is no way to see which it is from here.
	local Descending = false
	local FallParams = RaycastParams.new()
	FallParams.FilterType = Enum.RaycastFilterType.Exclude

	Tracker.Connection(RunService.PreSimulation:Connect(function()
		local Floating = States["Misc/Float/Enabled"].Value
		local NoFall = States["Misc/NoFall/Enabled"].Value
		if not Floating and not Descending and not NoFall then
			return
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Root = Character and Character.RootPart
		if not Root or Character.Destroyed or Character.Sitting or Character.Climbing then
			Descending = false
			return
		end

		local Velocity = Root.AssemblyLinearVelocity

		if Floating then
			Root.AssemblyLinearVelocity = Vector3.new(Velocity.X, States["Misc/Float/Speed"].Value, Velocity.Z)
			Character.FallingStarted = Root.Position.Y
			Descending = States["Misc/Float/SlowFall"].Value
		elseif Character.MoveState ~= "Falling" then
			-- landed (or swimming, climbing): the descent is over
			Descending = false
		else
			local Limit = -math.huge

			if Descending then
				Limit = -States["Misc/Float/FallSpeed"].Value
			end

			if NoFall then
				FallParams.FilterDescendantsInstances = { Character.Instance }
				local Hit = workspace:Raycast(Root.Position, Vector3.new(0, -400, 0), FallParams)

				-- no ground below at all (the map is not loaded there yet): left alone
				if Hit then
					local Safe = -math.clamp((Root.Position.Y - Hit.Position.Y) * 2.5, States["Misc/NoFall/Landing"].Value, 90)
					Limit = math.max(Limit, Safe)
				end
			end

			if Velocity.Y < Limit then
				Root.AssemblyLinearVelocity = Vector3.new(Velocity.X, Limit, Velocity.Z)
			end
			Character.FallingStarted = Root.Position.Y
		end
	end))

	--// Infinite jump
	-- The game's own jump (attemptJump in Classes/Characters.lua) is refused while the humanoid is in Freefall, which is
	-- the whole of a jump's air time. So a press of Space in the air sets the upward speed to the jump's own speed (the
	-- Jump.JumpPower of Configs/Character, what the game gives a jump) and nothing else: the game's "Character Jumped"
	-- event is not sent, since that is where the server counts jumps. The reports that follow show you going up, which
	-- the server may find odd for a body in the air.
	local Jumped = 0

	Tracker.Connection(UserInputService.InputBegan:Connect(function(Input, Processed)
		if Processed or Input.KeyCode ~= Enum.KeyCode.Space or not States["Misc/InfiniteJump/Enabled"].Value then
			return
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Root = Character and Character.RootPart

		if not Root or Character.Destroyed or Character.Sitting or Character.Climbing or Character.Vehicle
			or Character.MoveState ~= "Falling" or States["Misc/Float/Enabled"].Value
		then
			return
		end

		-- once for each press
		local Now = os.clock()
		if Now - Jumped < 0.1 then
			return
		end
		Jumped = Now

		local Ok, Power = pcall(function()
			return Game.Configs.Character.Jump.JumpPower
		end)

		if not Ok or type(Power) ~= "number" then
			Power = Character.Humanoid.JumpPower
		end

		local Velocity = Root.AssemblyLinearVelocity
		Root.AssemblyLinearVelocity = Vector3.new(Velocity.X, Power, Velocity.Z)
		Character.FallingStarted = Root.Position.Y
	end))

	--// Spin bot
	-- The game turns the character itself and nothing about the root's turn is ever sent: the state report carries the
	-- root's position and velocity, and its LookDirection (the goal of the character's look spring), and everyone else,
	-- the server included, takes the character's facing from that (Classes/Characters.lua syncOut). Turning the root part
	-- would only be undone by the character's render step (it points the root along the spring every frame, then puts
	-- the result back at priority Last), and no one else would see it.
	-- So two things are done. The look direction in each state report is turned by an angle (Game.SpinReport, used by
	-- the Encode hook in Hooks.luau), which is what others and the server see. And on your own screen the root is turned
	-- after the game's last write of the frame and put back before the game's first read of the next, so the model
	-- visibly spins while the game and the camera never see it turned.
	-- A report is a snapshot, a few every second, so a steady turning rate can land on the same facing each time (720
	-- degrees a second sampled every half second is always the same direction). Each report is turned by the speed
	-- times the time since the last one, moved off a whole turn when it comes close to one.
	local SpunRoot, Spun, SpinAngle = nil, 0, 0
	local ReportAngle, LastReport = 0, os.clock()

	local function Unspin()
		if SpunRoot then
			if SpunRoot.Parent then
				SpunRoot.CFrame = SpunRoot.CFrame * CFrame.Angles(0, -Spun, 0)
			end
			SpunRoot, Spun = nil, 0
		end
	end

	Game.SpinReport = function()
		if not States["Misc/Spin/Enabled"].Value then
			LastReport = os.clock()
			return nil
		end

		local Now = os.clock()
		local Step = (math.rad(States["Misc/Spin/Speed"].Value) * (Now - LastReport)) % (math.pi * 2)
		LastReport = Now

		-- within 30 degrees of a whole turn, or of standing still: pushed a third of a turn on
		if Step < math.rad(30) or Step > math.rad(330) then
			Step += math.pi * 2 / 3
		end

		ReportAngle = (ReportAngle + Step) % (math.pi * 2)
		return ReportAngle
	end

	-- before the game steps: give it back its own facing
	RunService:BindToRenderStep("Citadelle Spin Restore", Enum.RenderPriority.First.Value, Unspin)

	-- after the game's last write (its own reset is at priority Last): turn the model for this frame to be drawn
	RunService:BindToRenderStep("Citadelle Spin", Enum.RenderPriority.Last.Value + 1, function(Delta)
		Unspin()

		if not States["Misc/Spin/Enabled"].Value then
			return
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Root = Character and Character.RootPart
		if not Root or not Root.Parent or Character.Destroyed or Character.Sitting or Character.Climbing or Character.Vehicle then
			return
		end

		SpinAngle = (SpinAngle + math.rad(States["Misc/Spin/Speed"].Value) * Delta) % (math.pi * 2)
		Root.CFrame = Root.CFrame * CFrame.Angles(0, SpinAngle, 0)
		SpunRoot, Spun = Root, SpinAngle
	end)

	Base.OnCleanup(function()
		pcall(RunService.UnbindFromRenderStep, RunService, "Citadelle Spin Restore")
		pcall(RunService.UnbindFromRenderStep, RunService, "Citadelle Spin")
		Unspin()
		Game.SpinReport = nil
	end)

	local Cameras = Game.Libraries.Cameras
	local Camera

	-- the cameras are loaded when the library is first required, this only waits for that
	repeat
		Camera = Cameras:GetCamera("Character")
		if not Camera then
			task.wait(1)
		end
	until Camera

	--// Third person lock
	-- First person is Camera.FirstPerson plus the zoom distance num3, an upvalue shared by the camera's local functions.
	-- setCameraOffsets (upvalue 1 of Step) holds it as upvalue 3, and upvalue 8 is num5, the last third person
	-- distance. Aiming snaps to first person through Character.AimSnapRequested, and the scroll wheel and the toggle
	-- key go through enterFirstPerson; all of them end as FirstPerson = true, which is undone here before every step.
	-- A scope whose ZoomedDistance is 0 sets first person inside the step itself, so scopes still zoom in.
	-- Upvalues are numbered in the order the function first uses them. setCameraOffsets calls itself (the
	-- FirstPersonReturn branch), so it holds itself as upvalue 11: that proves this is the right function and the
	-- numbering matches, which the type checks alone (three numbers look alike) would not.
	-- (in a pcall: asking for an upvalue a function does not have can throw)
	local Offsets = nil
	local Ready = pcall(function()
		Offsets = debug.getupvalue(Camera.Step, 1)
		assert(typeof(Offsets) == "function"
			and typeof(debug.getupvalue(Offsets, 1)) == "function"
			and rawequal(debug.getupvalue(Offsets, 11), Offsets)
			and type(debug.getupvalue(Offsets, 2)) == "boolean"
			and type(debug.getupvalue(Offsets, 3)) == "number"
			and type(debug.getupvalue(Offsets, 8)) == "number")
	end)

	if Ready then
		RunService:BindToRenderStep(StepName, 9, function()
			if not States["Misc/ThirdPerson"].Value or not Camera.Enabled or Camera.VehicleBase then
				return
			end

			local Character = Camera.Character
			if not Character or Character.Destroyed then
				return
			end

			Character.AimSnapRequested = false
			Camera.AimSnapped = false

			local Distance = debug.getupvalue(Offsets, 3)
			if Camera.FirstPerson or Camera.FirstPersonReturn or Distance < MinDistance then
				local Last = debug.getupvalue(Offsets, 8)
				Camera.FirstPerson = false
				Camera.FirstPersonReturn = nil
				debug.setupvalue(Offsets, 3, math.max(Last, MinDistance))
			end
		end)

		Base.OnCleanup(function()
			RunService:UnbindFromRenderStep(StepName)
		end)
	else
		warn("[Citadelle] third person lock: the camera's setCameraOffsets did not match")
	end
end
