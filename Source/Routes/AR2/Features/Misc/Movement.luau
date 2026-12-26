local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Support = require("@core/Support")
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

	for _, Value in Support.GetUpvalues(Game.Libraries.Network.Add) do
		if type(Value) == "table" and rawget(Value, "Teleport Sequence") then
			Handlers = Value
			break
		end
	end

	local Teleport = Handlers and Handlers["Teleport Sequence"]
	local Teleporting = 0 -- the game's teleport is running: fly stands aside until it is done

	-- the game's own teleport, which yields while the map loads at the far end
	local function RunTeleport(...)
		Teleporting += 1
		local Results = table.pack(pcall(Teleport, ...))
		Teleporting -= 1

		if not Results[1] then
			error(Results[2], 0)
		end
		return table.unpack(Results, 2, Results.n)
	end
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

			local Results = table.pack(RunTeleport(Origin, ...))

			if Game.FlyResync then
				Game.FlyResync()
			end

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

				-- While flying the game is not told: it would put away whatever you hold and lock your hands. Fly is put
				-- back nowhere by this, it keeps its own position.
				if Game.Flying and Game.Flying() then
					return nil
				end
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
		local Ok, Error = pcall(RunTeleport, Point, true, true)

		Moving = false

		-- fly carries on from where the game put you
		if Game.FlyResync then
			Game.FlyResync()
		end

		if not Ok then
			warn("[Citadelle] teleport:", Error)
		end
	end

	--// Fly
	-- The root part is placed where you are going each step, while the humanoid is held falling. Nothing that moves it is
	-- added to the character, as the game reports body movers it finds there. The server can still put you back: in the
	-- fly test, moving the root part was refused both falling and ragdolled, at 24 and up and for a jump of 100 studs.
	-- What it did accept was hovering while it was told you had vaulted, so that is said over and over (SayVaulted).
	-- A rubberband never slows you or lowers you.
	-- Taking off from the ground too high or too fast gets you put back from the air by the server, and that fall kills (it
	-- cost 9 health from about 60 st up, 50 from about 70 and a life from 400). Once you are up in the air and have been
	-- falling there for a moment the server accepts where you are. Safe Takeoff (below) does that for you.
	local LandSpeed = 24 -- how fast you are set down when fly is turned off in the air
	local StandHeight = 3.2 -- the root's height above the floor when standing

	local Flying, Landing = false, false
	-- Where fly has taken you. The server puts the root part back when it refuses a move, and fly used to carry on from
	-- there, which showed as a jump back. Now every step starts from this point instead, and the root part is put on it
	-- again before the camera and the character are drawn, so a correction is never seen. The server still has you where
	-- it put you: what it sees (shots, who can hit you) is its own idea of your position, not this one.
	local Virtual, VirtualRoot = nil, nil
	local Killing = false -- a force kill is running (below): it needs the fall, so fly stands aside
	local Sprinting = false

	--// safe takeoff
	-- Switched on while you stand on the ground, fly takes off with a vault, and until you have been TakeoffAt studs up,
	-- falling, for Takeoff Wait seconds, it goes no faster than Takeoff Speed; from then on it is full speed. Switched on
	-- in the air there is no takeoff. A fall of FallFor seconds starts flight by itself.
	local FallFor = 2
	local TakeoffAt = 50
	local AdriftSince = nil
	local Carry = 0 -- the fall you were in when flight took over, braked rather than stopped dead
	local MayStart = true -- false from turning fly off until you have been on your feet again
	local Up = false -- the takeoff is over
	local HeldSince = nil -- since when you have been falling up there
	local Counted = false -- the takeoff has been announced

	local function Adrift(Character)
		local State = Character.Humanoid:GetState()
		return State == Enum.HumanoidStateType.Freefall or State == Enum.HumanoidStateType.Ragdoll
			or State == Enum.HumanoidStateType.FallingDown
	end

	-- studs from the ground under your root part and the point there, huge and nil when there is none
	local function Below(Character, From)
		local Params = RaycastParams.new()
		Params.FilterType = Enum.RaycastFilterType.Exclude
		Params.FilterDescendantsInstances = {
			Character.Instance,
			workspace:FindFirstChild("Effects"),
			workspace:FindFirstChild("Characters"),
			workspace:FindFirstChild("Zombies"),
		}
		Params.RespectCanCollide = true

		local Position = From or Character.RootPart.Position
		local Hit = workspace:Raycast(Position, Vector3.new(0, -1000, 0), Params)

		if not Hit then
			return math.huge, nil
		end

		return Position.Y - Hit.Position.Y, Hit.Position
	end

	local TerrainParams = RaycastParams.new()
	TerrainParams.FilterType = Enum.RaycastFilterType.Include
	TerrainParams.FilterDescendantsInstances = { workspace.Terrain }

	-- a step into a hill ends on top of it, not inside it
	local function OverTerrain(Position)
		local Hit = workspace:Raycast(Position + Vector3.new(0, 40, 0), Vector3.new(0, -40 - StandHeight, 0), TerrainParams)

		if Hit then
			return Vector3.new(Position.X, Hit.Position.Y + StandHeight, Position.Z)
		end

		return Position
	end

	local function Down(Name)
		local Key = Game.Configs.Keybinds.Character[Name].Key
		if typeof(Key) ~= "EnumItem" then
			return false
		end

		if Key.EnumType == Enum.UserInputType then
			return UserInputService:IsMouseButtonPressed(Key)
		end

		return UserInputService:IsKeyDown(Key)
	end

	-- the humanoid switches itself to landed or running during a physics step near the ground, after it was told to fall:
	-- while flying every other state is off, so it can only be falling or ragdolled
	local Locked, LockedState, Before = nil, nil, {} -- the humanoid, the state it is held in, and what its states were

	local function Unlock()
		if not Locked then
			return
		end

		for State, Enabled in Before do
			pcall(Locked.SetStateEnabled, Locked, State, Enabled)
		end
		Locked, LockedState, Before = nil, nil, {}
	end

	local function Lock(Humanoid, Held)
		if Locked == Humanoid and LockedState == Held then
			return
		end
		Unlock()
		Locked, LockedState = Humanoid, Held

		local Kept = {
			[Held] = true,
			[Enum.HumanoidStateType.Dead] = true,
			[Enum.HumanoidStateType.None] = true,
		}
		-- falling or ragdolled: both stay possible, as the two the server takes while you are flying
		if Held == Enum.HumanoidStateType.Freefall or Held == Enum.HumanoidStateType.Ragdoll then
			Kept[Enum.HumanoidStateType.Freefall] = true
			Kept[Enum.HumanoidStateType.Ragdoll] = true
		end

		for _, State in Enum.HumanoidStateType:GetEnumItems() do
			-- the held state is switched on even where the game had it off (climbing, swimming)
			local Wanted = Kept[State] == true
			if not Wanted or State == Held then
				Before[State] = Humanoid:GetStateEnabled(State)
				Humanoid:SetStateEnabled(State, Wanted)
			end
		end
	end

	-- puts your root part at Position and holds the humanoid in State, for one step
	local function Place(Character, Position, State, Delta)
		local Humanoid, Root = Character.Humanoid, Character.RootPart

		Lock(Humanoid, State)
		if Humanoid:GetState() ~= State then
			Humanoid:ChangeState(State)
		end

		local Frame = CFrame.new(Position) * Root.CFrame.Rotation
		Root.CFrame = Frame
		-- the game writes this back over the root part each frame (its "Character Reset" step)
		Character.RenderCFrame = Frame
		-- gravity takes this much back during the step
		Root.AssemblyLinearVelocity = Vector3.new(0, workspace.Gravity * Delta, 0)
		-- the game's own note of where a fall began: kept with you, so landing does not play a fall
		Character.FallingStarted = Position.Y
	end

	-- the message the game sends when you vault: the server does not check your height for a moment after it
	local VaultEvery = 0.8
	local VaultedAt = 0

	local function SendVault(Character, Start, HighGrab)
		local Ok, Problem = pcall(function()
			local Packet = { Start = Start, HighGrab = HighGrab }
			Game.Libraries.Network:Send("Character Vault", Game.Libraries.Packets:Encode("Vault", Packet, Character.PacketKey))
		end)
		if not Ok then
			warn("[Citadelle] fly:", Problem)
		end
	end

	local function SayVaulted(Character)
		if os.clock() - VaultedAt < VaultEvery then
			return
		end
		VaultedAt = os.clock()

		SendVault(Character, Character.RootPart.CFrame, 0)
	end

	-- leaving the ground is done as the game does a low vault: its animation, and its message with you upright
	local function VaultOff(Character)
		local Root = Character.RootPart
		local Look = Root.CFrame.LookVector * Vector3.new(1, 0, 1)
		local Start = if Look.Magnitude > 0.01 then CFrame.lookAt(Root.Position, Root.Position + Look) else Root.CFrame

		pcall(function()
			Character.Animator:RunAction("Vault", false, 1)
		end)

		VaultedAt = os.clock()
		SendVault(Character, Start, 0)
	end

	-- The humanoid is held falling, but the game works its own move state out from a ray to the ground: close to a floor
	-- it still calls you walking or running. While flying it is told there is no ground, so it says falling at any height.
	-- The speed that goes with the state (the second value it returns) is left as the game has it.
	local Config = Game.Configs.Character
	local Solve = Config and Config.moveStateSolve

	if Solve then
		local function Solved(Running, Crouching, Climbing, Sitting, Vaulting, Ground)
			if Flying or Landing then
				Ground = nil
			end

			return Solve(Running, Crouching, Climbing, Sitting, Vaulting, Ground)
		end

		if pcall(function() Config.moveStateSolve = Solved end) then
			Base.OnCleanup(function()
				if Config.moveStateSolve == Solved then
					Config.moveStateSolve = Solve
				end
			end)
		else
			warn("[Citadelle] fly: the move state rule could not be replaced")
		end
	end

	local function Fly(Delta)
		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Root = Character and Character.RootPart
		local Wanted = States["Misc/Fly/Enabled"].Value

		if Teleporting > 0 then
			Virtual, AdriftSince = nil, nil
			return
		end

		if Killing or not Root or not Root.Parent or Character.Health:Get() <= 0
			or Character.Sitting or Character.Vehicle or Character.Climbing
		then
			Flying, Landing = false, false
			Virtual = nil
			AdriftSince, HeldSince, Carry, MayStart, Up = nil, nil, 0, true, false
			if Sprinting then
				-- fly had you reported as running, and nothing else would take that back once fly is off
				Sprinting = false
				if Character then
					Character.RunningInput = false
				end
			end
			Unlock()
			return
		end

		local Safe = States["Misc/Fly/SafeTakeoff"].Value
		if not Adrift(Character) then
			AdriftSince = nil
			if not Flying and not Landing then
				MayStart = true
			end
		elseif Character.Humanoid:GetState() == Enum.HumanoidStateType.Freefall and Root.AssemblyLinearVelocity.Y > 1 then
			-- in the falling state but going up (Spider climbing, a jump) is not falling
			AdriftSince = nil
		else
			AdriftSince = AdriftSince or os.clock()
		end
		local Fallen = AdriftSince ~= nil and os.clock() - AdriftSince >= FallFor

		-- falling long enough with fly off: it starts by itself
		if Safe and Fallen and MayStart and not Wanted and not Flying and not Landing then
			Carry = math.min(Root.AssemblyLinearVelocity.Y, 0)
			States["Misc/Fly/Enabled"]:Set(true)
			Wanted = true
			Base.Notify("Safe takeoff: you were falling, so flight has started.", "info")
		end

		if Wanted then
			if not Flying then
				Up, HeldSince, Counted = false, nil, false
			end
			Flying, Landing = true, false
		elseif Flying then
			Flying, Landing, MayStart = false, true, false
			Carry = 0
		end

		if not Flying and not Landing then
			Virtual = nil
			Unlock()
			return
		end

		-- from where you are when fly starts, and again after a teleport the game made (Game.FlyResync) or a new character
		if not Virtual or VirtualRoot ~= Root then
			Virtual, VirtualRoot = Root.Position, Root
		end

		-- only looked for when something depends on it: once the takeoff is over, flying does not
		local Height = if Landing or (Safe and not Up) or Carry < 0 then Below(Character, Virtual) else math.huge

		-- with Walk On Water on you are set down on the water, not on the floor under it. From below its surface it is the
		-- floor as always, Walk On Water brings you up from there
		if Landing and Game.WaterFloor then
			local Water = Game.WaterFloor(Virtual)
			if Water and Virtual.Y - Water > 2 then
				Height = Virtual.Y - Water
			end
		end

		if Landing and Height <= StandHeight + 1 then
			Landing = false
			if Sprinting then
				Sprinting, Character.RunningInput = false, false
			end
			Root.CFrame = CFrame.new(Virtual) * Root.CFrame.Rotation
			Root.AssemblyLinearVelocity = Vector3.zero
			Virtual = nil
			Unlock()
			Character.Humanoid:ChangeState(Enum.HumanoidStateType.Running)
			return
		end

		local Speed = States["Misc/Fly/Speed"].Value
		local Move = Vector3.zero
		local Typing = UserInputService:GetFocusedTextBox() ~= nil

		if not Typing and not Game.FreeCamActive then
			local Input = Character.MoveVector
			if Input.Magnitude > 0.01 then
				Move = workspace.CurrentCamera.CFrame:VectorToWorldSpace(Input.Unit)
			end

			if Flying then
				if Down("Jump") then
					Move += Vector3.yAxis
				end
				if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
					Move -= Vector3.yAxis
				end
				if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then
					Speed *= States["Misc/Fly/Boost"].Value
				end
			end
		end

		if Move.Magnitude > 0.01 then
			Move = Move.Unit * Speed
		end

		if Flying and Safe and not Up and not Counted then
			Counted = true

			-- there is only something to take off from on your feet: switched on in the air (off and on again in flight,
			-- or by a fall) it is full speed at once
			-- on Walk On Water's floor you are on your feet, though the ground Height measures to is under the water
			local Feet = Height <= StandHeight + 3 or (Game.OnWater ~= nil and Game.OnWater())

			if not Feet or Adrift(Character) then
				Up = true
			else
				Base.Notify("Safe takeoff: speed is limited until you are up.", "info")
				VaultOff(Character)
			end
		end

		if Flying and Safe and not Up then
			local Limit = States["Misc/Fly/TakeoffSpeed"].Value
			if Move.Magnitude > Limit then
				Move = Move.Unit * Limit
			end

			-- only time spent falling up there counts
			if Height < TakeoffAt - 0.5 or not Adrift(Character) then
				HeldSince = nil
			else
				HeldSince = HeldSince or os.clock()

				if os.clock() - HeldSince >= States["Misc/Fly/TakeoffWait"].Value then
					Up = true
					Base.Notify("Safe takeoff done: full speed.", "check")
				end
			end
		end

		-- the fall flight took over from is braked, not stopped dead
		if Flying and Carry < 0 then
			Carry = if Height <= StandHeight + 3 then 0 else math.min(Carry * (1 - math.min(Delta * 3, 1)), 0)
			Carry = if Carry > -1 then 0 else Carry
			-- no further in one step than the floor, however long the frame was
			if Delta > 0 then
				Carry = math.max(Carry, -math.max(Height - StandHeight, 0) / Delta)
			end
			Move += Vector3.yAxis * Carry
		end

		if Landing then
			Move = Vector3.new(Move.X, -LandSpeed, Move.Z)
		end

		-- moving faster than a walk is reported as sprinting (the report is read from this field)
		local Fast = Vector3.new(Move.X, 0, Move.Z).Magnitude > 16
		if Fast then
			Character.RunningInput = true
		elseif Sprinting then
			Character.RunningInput = false
		end
		Sprinting = Fast

		local Position = Virtual + Move * Delta
		if Move.X ~= 0 or Move.Z ~= 0 then
			Position = OverTerrain(Position)
		end

		Virtual = Position
		SayVaulted(Character)
		Place(Character, Position, Enum.HumanoidStateType.Freefall, Delta)
	end

	-- before the camera and the game's character step read the root part (they are at 10 and 20): if the server moved it
	-- since fly last did, it is put back on the fly position
	RunService:BindToRenderStep("Citadelle Fly Pin", 1, function()
		-- not while a force kill has you, nor the game is moving you somewhere
		if Killing or Teleporting > 0 or not Virtual or not (Flying or Landing) then
			return
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Root = Character and Character.RootPart

		if Root and Root == VirtualRoot and Root.Parent then
			local Frame = CFrame.new(Virtual) * Root.CFrame.Rotation
			Root.CFrame = Frame
			Character.RenderCFrame = Frame
		end
	end)

	Game.FlyResync = function()
		Virtual = nil
	end

	Tracker.Connection(RunService.Stepped:Connect(function(_, Delta)
		Fly(Delta)
	end))

	-- whether fly is holding you off the ground (Actions.luau: that fall must not cancel what you are using)
	Game.Flying = function()
		return Flying or Landing
	end

	Base.OnCleanup(function()
		if Sprinting then
			-- fly had you reported as running
			local Current = Game.Classes.Players.get()
			if Current and Current.Character then
				Current.Character.RunningInput = false
			end
		end
		Flying, Landing = false, false
		Unlock()
		pcall(RunService.UnbindFromRenderStep, RunService, "Citadelle Fly Pin")
		Game.Flying, Game.FlyResync = nil, nil
		end)

	--// Force kill
	-- Health is the server's. The game can ask it to reset your character (Roblox's Reset button), which is not used here,
	-- on purpose. What the client can do is a long fall, which the server judges the way it judges any fall (the game's own fall handling
	-- in Classes/Characters.lua only plays an animation). So the character is moved straight up and let go with a push
	-- down, with the start of the fall set at the new height as the game does when you leave the ground.
	-- The server does not always take it: it may rubberband the move, or the landing is not counted. So a try is watched
	-- until it ends one of three ways: you die, the server rubberbands you, or you land unhurt (given a moment for the
	-- damage to arrive). Anything but death is followed by another try, up to MaxTries.
	-- To be quick: the push down is a speed you choose (Fall Speed), and it is held while you are in the air, so the fall
	-- never slows to gravity's own pace from the start. The wait for damage after landing and the pause between tries are
	-- short. A faster landing also makes a fall that counts more likely, so fewer tries are needed.
	local MaxTries = 10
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
		local Push = States["Misc/Kill/Speed"].Value
		local Landed

		Root.CFrame = Root.CFrame + Vector3.new(0, States["Misc/Kill/Height"].Value, 0)
		Root.AssemblyLinearVelocity = Vector3.new(0, -Push, 0)
		Character.FallingStarted = Root.Position.Y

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

			if Root.Position.Y < Ground.Y + 25 and os.clock() - Started > 0.2 then
				Landed = Landed or os.clock()

				if os.clock() - Landed > 0.9 then
					return false
				end
			else
				-- still falling: kept at the push speed or faster
				local Velocity = Root.AssemblyLinearVelocity
				if Velocity.Y > -Push then
					Root.AssemblyLinearVelocity = Vector3.new(Velocity.X, -Push, Velocity.Z)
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

			task.wait(0.15)
		end

		Killing = false

		if not Died then
			Frozen = false
			Base.Notify("Force kill did not work.", "info")
		end

		return Died
	end

	-- Where to stand for a vehicle: above its driver's seat, over the roof. The teleport waits for ground under the point
	-- and lets go, so you land on the vehicle next to its seat, within reach of the prompt. That ground is the map's and
	-- has to be within 10 studs (Classes/Characters.lua waitForGround), or you are held for 30 seconds: so no higher
	-- than 9 over the vehicle's lowest point, which is where it stands. The map around it may not be loaded yet, so the
	-- ground itself cannot be looked for here.
	function VehicleSpot(Model)
		if typeof(Model) ~= "Instance" or not Model.Parent then
			return nil
		end

		local Seats = Model:FindFirstChild("Seats")
		local Seat = Seats and Seats:FindFirstChild("Driver")
		local Part = if Seat and Seat:IsA("BasePart") then Seat else Model.PrimaryPart

		if not Part then
			return nil
		end

		local Frame, Size = Model:GetBoundingBox()
		local Half = (math.abs(Frame.RightVector.Y) * Size.X + math.abs(Frame.UpVector.Y) * Size.Y
			+ math.abs(Frame.LookVector.Y) * Size.Z) / 2
		local Position = Part.Position

		return Vector3.new(Position.X, math.clamp(Frame.Position.Y - Half + 9, Position.Y + 3, Position.Y + 8), Position.Z)
	end

	-- Every vehicle in the world, each with a label of its own that stays with it (Humvee 1, Humvee 2, ...), so a choice
	-- made in the menu is still the same vehicle when the list is read again. Sorted by label.
	local Labels = {} -- not weak, or a number is handed to another vehicle; the gone ones are dropped below

	local function VehicleList()
		local Folder = workspace:FindFirstChild("Vehicles")
		local List, Taken, Models = {}, {}, {}

		if not Folder then
			return List
		end

		for Model in Labels do
			if not Model.Parent then
				Labels[Model] = nil
			end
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

	Game.Teleport = {
		Vehicles = VehicleList,
		-- tracked threads: an unload in the middle of it stops the tries
		Kill = function()
			Tracker.NewThread(KillLoop)
		end,
		-- to another player: die, and go to where they are once you have spawned. A jump made right after a spawn is the
		-- one the server has not been fighting.
		Visit = function(Target)
			if not Target or Target.Parent ~= Players then
				Base.Notify("That player is not here anymore.", "info")
				return
			end

			Visit = {
				Name = Game.ShownName(Target, true),
				Gone = "They are not in the server anymore.",
				Where = function()
					local Root = Target.Parent == Players and Target.Character and Target.Character:FindFirstChild("HumanoidRootPart")
					return Root and Root.Position + Vector3.new(0, 3, 0)
				end,
			}

			Tracker.NewThread(function()
				if KillLoop() == false then
					Visit = nil
				end
			end)
		end,
		-- the same for a vehicle (its model): die, and be spawned there
		VisitVehicle = function(Model)
			if not VehicleSpot(Model) then
				Base.Notify("That vehicle is gone.", "info")
				return
			end

			Visit = {
				Name = `the {Model.Name}`,
				Gone = "That vehicle is gone.",
				Where = function()
					return VehicleSpot(Model)
				end,
			}

			Tracker.NewThread(function()
				if KillLoop() == false then
					Visit = nil
				end
			end)
		end,
		-- the same for a spot picked on the map (MapTeleport.luau), a point 3 studs over its floor
		VisitPoint = function(Point, Name)
			Visit = {
				Name = Name,
				Where = function()
					return Point
				end,
			}

			Tracker.NewThread(function()
				if KillLoop() == false then
					Visit = nil
				end
			end)
		end,
		-- fly stands aside, as it does for the game's own teleport, while something else has the character held. Every
		-- Hold(true) is matched by a Hold(false).
		Hold = function(On)
			Teleporting += if On then 1 else -1

			if not On and Game.FlyResync then
				Game.FlyResync()
			end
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

	-- A new character is let go only once there is floor within 10 studs under it: the game waits for one
	-- (Classes/Characters.lua waitForGround, the same cast as here), for 30 seconds, and lets go wherever it is. A death in
	-- the air, flying, is no such place: going back to it left you waiting there, then falling to your death, and going
	-- back to that. So such a death counts on the floor under it, and one with no floor to be found is not gone back to.
	local function OnFloor(Point)
		local Map = workspace:FindFirstChild("Map")
		local Ok, Hit, Floor = pcall(function()
			local Down = Ray.new(Point, Vector3.new(0, -5000, 0))
			return Game.Libraries.Raycasting:CastWithWhiteList(Down, { Map.Elements, Map.Terrain })
		end)

		if not Ok or not Hit then
			return nil
		end

		-- close to it already (standing, sitting, a jump): left as it is
		return if Point.Y - Floor.Y <= 8 then Point else Floor + Vector3.new(0, 3, 0)
	end

	Tracker.Connection(Player.CharacterRemoving:Connect(function(Character)
		-- removed with no health left is a death, anything else (leaving the game, going to the menu) is not
		if LastPoint and Character.Health and Character.Health:Get() <= 0 then
			DeathPoint = OnFloor(LastPoint)
			Pending = DeathPoint ~= nil

			-- where the next spawn should land, given to the game's own spawn (the "Spawn" case of World.Set in
			-- Hooks.luau) so it never stands at the server's spawn first. Looked up when it is used, a player moves.
			local Goal, Back = Visit, DeathPoint
			Game.SpawnMoved = false

			if Goal then
				Game.SpawnDestination = Goal.Where
			elseif States["Misc/Respawn/Enabled"].Value and Back then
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

	--// Spin bot
	-- The game turns the character itself and nothing about the root's turn is ever sent: the state report carries the
	-- root's position and velocity, and its LookDirection (the goal of the character's look spring), and everyone else,
	-- the server included, takes the character's facing from that (Classes/Characters.lua syncOut). Turning the root part
	-- would only be undone by the character's render step (it points the root along the spring every frame, then puts
	-- the result back at priority Last), and no one else would see it.
	-- So two things are done. The look direction in each state report is turned by an angle (Game.SpinReport, used by
	-- the Encode hook in Hooks.luau), which is what others and the server see. And on your own screen the root is turned
	-- after the game's last write of the frame and put back as soon as the frame is drawn, so the model visibly spins
	-- while the game and the camera never see it turned. PreAnimation is the first thing after drawing. Waiting for the
	-- next frame was too late: auto vault and ladders look along the root on Stepped, in between (Classes/Characters.lua
	-- parkourActionsPhysicsStep).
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

	-- the frame is drawn, the game steps next: give it back its own facing
	Tracker.Connection(RunService.PreAnimation:Connect(Unspin))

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
