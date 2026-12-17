local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

-- Movement and action limits of the character (Classes/Characters.lua). Nothing here replaces a function of the game
-- with hookfunction: the game looks these up on the character, its signals, its springs and a library table each time
-- it uses them, so a function placed there takes its place and removing it puts the game's back. The animation side
-- (stagger, fall stun, flinch) is in Hooks.luau, on the RunAction hook that no recoil already uses.
return function(self)
	local function GetCharacter()
		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character

		if Character and not Character.Destroyed then
			return Character
		end

		return nil
	end

	local function IsDown(Key)
		if typeof(Key) ~= "EnumItem" then
			return false
		end

		if Key.EnumType == Enum.KeyCode then
			return UserInputService:IsKeyDown(Key)
		end

		return UserInputService:IsMouseButtonPressed(Key)
	end

	local function MenuOpen()
		return Game.Libraries.Interface:IsVisible("MainMenu") == true
	end

	-- whether the player is asking to sprint, kept apart from the game's RunningInput: aiming and using an item turn
	-- that off themselves
	local SprintWanted = false
	local FiredAt = 0

	-- Some guns push you backwards while you fire (Firearm.lua adds KickbackWalk to MoveImpulses), which takes away from
	-- the speed of a sprint forwards. Those pushes are taken out; the lunge of a melee swing is left alone.
	local function DropKickback(Character)
		local Item = Character.EquippedItem
		local Kick = Item and Item.Type == "Firearm" and Item.KickbackWalk
		local Impulses = Character.MoveImpulses

		if not Kick or not Impulses then
			return
		end

		for Index = #Impulses, 1, -1 do
			if math.abs(Impulses[Index].Direction.Magnitude - Kick.Speed) < 1e-3 then
				table.remove(Impulses, Index)
			end
		end
	end

	-- the game's own sprint rule: some held items only let you run forwards
	local function CanRun(Character)
		local Item = Character.EquippedItem

		return not (Item and Item.CanTurnCharacter and not Character.AtEaseInput and Character.MoveVector.Z > -0.707)
	end

	-- shooting with sprint held: the sprint speed is given to the spring whatever the game made of RunningInput
	local function SprintShooting(Character)
		return States["Misc/Actions/ShootSprint"].Value
			and SprintWanted
			and os.clock() - FiredAt < 0.4
			and not (Character.Zooming or Character.CrouchingInput or Character.Climbing or Character.Sitting)
			and not (Character.Shoving or Character.Staggered or Character.FallImpacting or Character.UsingItem == true
				and Character.EquippedItem and Character.EquippedItem.ConsumeConfig)
			and Character.MoveVector.Magnitude > 0.01
			and CanRun(Character)
	end

	-- The logic step turns the zoom off whenever there is no ground under you (in the air, up a ladder, in some seats),
	-- with the aim button still down. This is what it would be on the ground: the same checks as characterLogicStep
	-- (Classes/Characters.lua).
	local function StillAiming(Character)
		local Item = Character.EquippedItem

		local Airborne = Character.MoveState == "Falling" and States["Misc/Actions/JumpAim"].Value
		local OffGround = (Character.MoveState == "Climbing" or Character.MoveState == "Sitting")
			and States["Misc/Actions/LadderEquip"].Value

		if not ((Airborne or OffGround) and Character.AimingInput and Item and Item.AimFieldOfView) then
			return false
		end

		-- sprinting takes you out of aim on the ground too, unless the gun cannot sprint in this direction
		if Character.RunningInput
			and not (Item.CanTurnCharacter and not Character.AtEaseInput and Character.MoveVector.Z > -0.707)
		then
			return false
		end

		-- guns that leave aim while they work the next round
		if Item.FireRateReloadingDisablesADS then
			local Now = workspace:GetServerTimeNow()

			if (Item.FireRateReloadDisablesADSDelay or 0) < Now - Item.LastShot and Now < Item.NextShotValid then
				return false
			end
		end

		return true
	end

	local HoppedAt = 0 -- os.clock() of the last bunny hop

	--// ladders and seats
	-- Getting on a ladder or into a seat puts your item away, and the game then refuses to take one out (and, in a
	-- seat, to reload). Both are lifted the same way, whatever the item: nothing is put away, so the server is never
	-- told you let go of it, and the calls that refuse are made as if you stood on the ground.

	-- runs Call with Character:Unequip doing nothing
	local function KeepHeld(Character, Call, ...)
		local Unequip = rawget(Character, "Unequip")

		rawset(Character, "Unequip", function() end)
		local Ok, Result = pcall(Call, ...)
		rawset(Character, "Unequip", Unequip)

		if not Ok then
			error(Result, 0)
		end

		return Result
	end

	-- runs Call with the character neither on a ladder nor in a seat
	local function Grounded(Character, Call, ...)
		local Climbing, Mounting = Character.Climbing, Character.Mounting
		local Dismounting, Sitting = Character.Dismounting, Character.Sitting

		Character.Climbing, Character.Mounting, Character.Dismounting, Character.Sitting = false, false, false, false
		local Ok, Result = pcall(Call, ...)
		Character.Climbing, Character.Mounting = Climbing, Mounting
		Character.Dismounting, Character.Sitting = Dismounting, Sitting

		if not Ok then
			error(Result, 0)
		end

		return Result
	end

	local function OffGroundEquip(Character)
		return States["Misc/Actions/LadderEquip"].Value
			and (Character.Climbing or Character.Mounting or Character.Dismounting or Character.Sitting)
	end

	--// per character
	-- MoveSpeedSpring:StepTo is given the walk speed the logic step worked out, right before the physics step writes it
	-- to the humanoid, so that is where the speed is changed. The game's checks allow up to 30, and nothing here goes over
	-- the game's own sprint speed.
	local Wrapped = nil

	local function Unwrap()
		local Old = Wrapped
		if not Old then
			return
		end
		Wrapped = nil

		-- the game empties a character when it destroys it (Characters.lua Destroy clears the table), so the spring and
		-- the signal are the ones kept from when they were wrapped, not read off the character again
		rawset(Old.Spring, "StepTo", nil)
		rawset(Old.Falling, "Fire", nil)
		rawset(Old.Character, "Equip", nil)
		rawset(Old.Character, "TryClimbing", nil)
		rawset(Old.Character, "SetSitting", nil)
		Old.Actions.Reload = Old.Reload
		pcall(function()
			Old.Sprinting:Disconnect()
		end)
	end

	local function Wrap(Character)
		Unwrap()

		local Spring = Character.MoveSpeedSpring
		local Falling = Character.Falling
		local StepTo = Spring.StepTo
		local Fire = Falling.Fire

		rawset(Spring, "StepTo", function(Self, Goal, ...)
			local Speeds = Game.Configs.Character.MoveSpeeds

			-- put back here, between the game turning it off and it telling the camera and animations that it changed
			if StillAiming(Character) then
				Character.Zooming = true
			end

			-- the camera is off flying: the keys move it, not you
			if Game.FreeCamActive then
				Goal = 0
			elseif not Character.Rubberbanding then
				if States["Misc/Actions/InventoryMove"].Value and MenuOpen()
					and not (Character.Shoving or Character.Staggered or Character.FallImpacting)
				then
					local State = if Character.CrouchingInput then "Crouching"
						elseif Character.RunningInput then "Running"
						else "Walking"
					Goal = Speeds[State]
				end

				if States["Misc/Actions/AimSprint"].Value and Character.Zooming and SprintWanted
					and Character.MoveVector.Magnitude > 0.01
				then
					Goal = Speeds.Running
				end

				if SprintShooting(Character) and not MenuOpen() then
					Goal = math.max(Goal, Speeds.Running)
					DropKickback(Character)
				end
			end

			return StepTo(Self, Goal, ...)
		end)

		-- the Falling signal is only listened to by the items: consumables, reloads and emotes stop after 0.7 s of fall
		rawset(Falling, "Fire", function(Signal, ...)
			-- fly keeps you in the fall state, which would cancel every reload and consumable
			if States["Misc/Actions/UseFalling"].Value or (Game.Flying and Game.Flying()) then
				return
			end

			return Fire(Signal, ...)
		end)

		local Equip = Character.Equip

		rawset(Character, "Equip", function(Self, Item, ...)
			if not OffGroundEquip(Self) then
				return Equip(Self, Item, ...)
			end

			local Done = Grounded(Self, Equip, Self, Item, ...)

			-- getting off a ladder puts back what was put away when you got on, which is no longer what you chose
			if Done then
				Self.ClimbingReEquip = nil
			end

			return Done
		end)

		local TryClimbing = Character.TryClimbing

		rawset(Character, "TryClimbing", function(Self, ...)
			if not States["Misc/Actions/LadderEquip"].Value then
				return TryClimbing(Self, ...)
			end

			local Climbed = KeepHeld(Self, TryClimbing, Self, ...)

			-- nothing was put away, so there is nothing to take out again when you get off
			if Climbed then
				Self.ClimbingReEquip = nil
			end

			return Climbed
		end)

		-- the server calls this to seat you and to let you out, and both put your item away
		local SetSitting = Character.SetSitting

		rawset(Character, "SetSitting", function(Self, ...)
			if not States["Misc/Actions/LadderEquip"].Value then
				return SetSitting(Self, ...)
			end

			return KeepHeld(Self, SetSitting, Self, ...)
		end)

		-- a gun refuses to reload in a seat. The reload has decided that before it first waits for anything
		local Actions = Character.Actions
		local Reload = Actions.Reload

		Actions.Reload = function(Self, ...)
			if not OffGroundEquip(Self) then
				return Reload(Self, ...)
			end

			return Grounded(Self, Reload, Self, ...)
		end

		SprintWanted = Character.RunningInput == true
		Wrapped = {
			Character = Character,
			Spring = Spring,
			Falling = Falling,
			Actions = Actions,
			Reload = Reload,
			Sprinting = Character.SprintInputChanged:Connect(function(Value)
				SprintWanted = Value == true
			end),
		}
	end

	--// instant vault
	-- A vault lasts its animation time times the length modifier passed here (Climbing Gear uses it), and the animation
	-- is played at one over it. A smaller modifier makes the whole vault faster.
	local Vaulting = Game.Libraries.Vaulting
	local Sequence = Vaulting.GetVaultSequence

	Vaulting.GetVaultSequence = function(Self, Root, Height, Config, Ledge, High, Length, ...)
		if States["Misc/Actions/InstantVault"].Value then
			Length = (Length or 1) * 0.15
		end

		return Sequence(Self, Root, Height, Config, Ledge, High, Length, ...)
	end

	--// no swim limits
	-- Swimming is nothing more than standing on a part tagged "Swim Surface": that tag is what unequips your item, stops
	-- reloads and consumables and refuses aiming. It is taken off here, on your side only, and put back when turned off.
	local Untagged = {}

	local function Untag(Part)
		if not Untagged[Part] then
			Untagged[Part] = true
			CollectionService:RemoveTag(Part, "Swim Surface")
		end
	end

	local function Retag()
		for Part in Untagged do
			CollectionService:AddTag(Part, "Swim Surface")
		end
		table.clear(Untagged)
	end

	local function ApplySwim()
		if States["Misc/Actions/NoSwim"].Value then
			for _, Part in CollectionService:GetTagged("Swim Surface") do
				Untag(Part)
			end
		elseif next(Untagged) then
			Retag()
		end
	end

	--// instant aim
	-- Aiming takes no time for the game's rules (spread uses the Zooming flag at once). What takes time is what you see:
	-- the springs for the gun's pose (Handling.AimSpeed, Abstracts/Animators/Character) and for the field of view
	-- (Handling.CameraZoom, Abstracts/Cameras/Character). Both are item data, made stiff here and put back.
	local Stiffened = {} -- Handling table -> { AimSpeed, CameraZoom }

	-- item data is frozen (Configs/ItemData): opened for the write and frozen again
	local function Retune(Handling, AimSpeed, CameraZoom)
		local Frozen = table.isfrozen(Handling)
		if Frozen then
			setreadonly(Handling, false)
		end
		Handling.AimSpeed, Handling.CameraZoom = AimSpeed, CameraZoom
		if Frozen then
			setreadonly(Handling, true)
		end
	end

	local function RestoreHandling()
		for Handling, Saved in Stiffened do
			pcall(Retune, Handling, Saved[1], Saved[2])
		end
		table.clear(Stiffened)
	end

	local function ApplyAim(Character)
		if not States["Misc/Actions/InstantAim"].Value then
			if next(Stiffened) then
				RestoreHandling()
			end
			return
		end

		local Item = Character.EquippedItem
		local Handling = Item and Item.Handling

		if not Handling or Stiffened[Handling] or not (Handling.AimSpeed and Handling.CameraZoom) then
			return
		end

		local Saved = { Handling.AimSpeed, Handling.CameraZoom }
		Retune(Handling, { 60, 1 }, { 60, 1 })
		Stiffened[Handling] = Saved

		-- the held item's springs were tuned when it came out: tune them again
		Character.Animator:RunAction("Refresh Tool Data")

		local Camera = Game.Libraries.Cameras:GetCamera("Character")
		if Camera and Camera.FovSpring then
			Camera.FovSpring:Retune(60, 1)
		end
	end

	--// anti aim
	-- Against other cheaters. Everything here changes only what your client tells the server: your own view, shots and
	-- movement are as they were. The facing is the look direction in the state report (see Spin Bot in Movement.luau).
	local ThreatRoot, ThreatAt = nil, 0

	-- the nearest player who is not in your squad, looked up twice a second
	local function Threat(Root)
		if os.clock() - ThreatAt < 0.5 and (not ThreatRoot or ThreatRoot.Parent) then
			return ThreatRoot
		end
		ThreatAt = os.clock()

		local Best, Nearest = nil, 1500
		for _, Player in Players:GetPlayers() do
			local Model = Player ~= Players.LocalPlayer and Player.Character
			local Other = Model and Model:FindFirstChild("HumanoidRootPart")

			if Other and (Other.Position - Root.Position).Magnitude < Nearest then
				local Ok, Squad = pcall(Game.Interface.PlayerList.IsSquadCharacter, Game.Interface.PlayerList, Model)
				if not (Ok and Squad) then
					Best, Nearest = Other, (Other.Position - Root.Position).Magnitude
				end
			end
		end

		ThreatRoot = Best
		return Best
	end

	-- the flat direction from you to that player, nil when there is none
	local function ThreatWay()
		local Character = GetCharacter()
		local Root = Character and Character.RootPart
		local Other = Root and Threat(Root)
		if not Other then
			return nil
		end

		local Way = Vector3.new(Other.Position.X - Root.Position.X, 0, Other.Position.Z - Root.Position.Z)
		return if Way.Magnitude > 1e-3 then Way.Unit else nil
	end

	Game.AntiAim = function(Look)
		if not States["Misc/AntiAim/Enabled"].Value then
			return Look
		end

		local Mode = States["Misc/AntiAim/Yaw"].Value
		local Turn = if Mode == "Backwards" then 180
			elseif Mode == "Left" then 90
			elseif Mode == "Right" then -90
			elseif Mode == "Jitter" then math.random(90, 270)
			elseif Mode == "Random" then math.random(0, 359)
			else 0

		local Turned = CFrame.Angles(0, math.rad(Turn), 0) * Look

		-- facing by where the nearest player is, not by where you look
		if Mode == "Away From Enemy" or Mode == "Sideways To Enemy" then
			local Way = ThreatWay()
			if Way then
				local Facing = -Way
				if Mode == "Sideways To Enemy" then
					Facing = Way:Cross(Vector3.yAxis) * (if math.random() < 0.5 then 1 else -1)
				end
				local Flat = math.sqrt(math.max(1 - Look.Y * Look.Y, 0))
				Turned = Vector3.new(Facing.X * Flat, Look.Y, Facing.Z * Flat)
			end
		end

		local Pitch = States["Misc/AntiAim/Pitch"].Value
		if Pitch == "Jitter" then
			Pitch = if math.random() < 0.5 then "Up" else "Down"
		end
		if Pitch == "Off" then
			return Turned
		end

		local Flat = Vector3.new(Turned.X, 0, Turned.Z)
		if Flat.Magnitude < 1e-3 then
			return Turned
		end

		return (Flat.Unit * 0.34 + Vector3.new(0, if Pitch == "Up" then 0.94 else -0.94, 0)).Unit
	end

	-- Velocity desync. Other clients put your character where the server last had you, then move it on along your velocity
	-- until the next update (Libraries/Replicator.lua), so a false velocity has them draw you, and aim, beside where you are.
	-- It is put on the root part after the physics step (deferred, so the game has read the real one by then) and taken off
	-- before anything moves, and it is what the state report says. Sideways only: a false fall could be taken for one.
	local Fake = nil -- the velocity being told, nil when off
	local Held = nil -- { Root, Velocity } while the false one is on the root part
	local Sign, FlipAt, Aimless = 1, 0, Vector3.xAxis

	local function Desyncing(Character)
		return States["Misc/AntiAim/Enabled"].Value and States["Misc/AntiAim/Desync"].Value
			and Character ~= nil and Character.RootPart ~= nil
			and not (Character.Sitting or Character.Vehicle or Character.Climbing)
			and not (Game.Flying and Game.Flying())
	end

	local function FakeVelocity()
		local Now = os.clock()
		if Now >= FlipAt then
			FlipAt = Now + 0.1 + math.random() * 0.15
			Sign = -Sign
			local Angle = math.random() * math.pi * 2
			Aimless = Vector3.new(math.cos(Angle), 0, math.sin(Angle))
		end

		-- across the line to the nearest player, or across your own view when nobody is near
		local Way = ThreatWay()
		if not Way then
			local Look = workspace.CurrentCamera.CFrame.LookVector
			Way = Vector3.new(Look.X, 0, Look.Z)
			Way = if Way.Magnitude > 1e-3 then Way.Unit else Vector3.zAxis
		end
		local Side = Way:Cross(Vector3.yAxis)

		local Mode = States["Misc/AntiAim/Desync/Mode"].Value
		local Direction = Side * Sign
		if Mode == "Circle" then
			Direction = Side * math.cos(Now * 12) + Way * math.sin(Now * 12)
		elseif Mode == "Random" then
			Direction = Aimless
		end

		return Direction * States["Misc/AntiAim/Desync/Speed"].Value
	end

	local function GiveBack()
		if Held then
			if Held.Root.Parent then
				Held.Root.AssemblyLinearVelocity = Held.Velocity
			end
			Held = nil
		end
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		task.defer(function()
			local Character = GetCharacter()
			if not Desyncing(Character) then
				Fake = nil
				return
			end

			GiveBack()

			local Root = Character.RootPart
			Fake = FakeVelocity()
			Held = { Root = Root, Velocity = Root.AssemblyLinearVelocity }
			Root.AssemblyLinearVelocity = Fake
		end)
	end))

	RunService:BindToRenderStep("Citadelle Desync Restore", Enum.RenderPriority.First.Value, GiveBack)

	Base.OnCleanup(function()
		Fake = nil
		pcall(RunService.UnbindFromRenderStep, RunService, "Citadelle Desync Restore")
		GiveBack()
		Game.DesyncReport = nil
	end)

	-- what else the state report says for anti aim (called from Hooks.luau)
	Game.DesyncReport = function(Arguments)
		local Character = GetCharacter()

		if Fake and Desyncing(Character) then
			Arguments.RootVelocity = Fake
		end

		-- Fake Duck: others see you crouch and stand at random, your head moving with it. Only while you stand still: the
		-- server slows someone it takes for crouching, and moving faster than that would get you put back
		if States["Misc/AntiAim/Enabled"].Value and States["Misc/AntiAim/Duck"].Value and Character
			and Character.MoveVector.Magnitude < 0.1 and not (Game.Flying and Game.Flying())
		then
			Arguments.CrouchingInput = math.random() < 0.5
		end
	end

	--// spider
	-- Walking into a wall goes up it: while you press forwards and a ray from your waist, knees or feet hits something
	-- solid ahead, the root is given upward speed. The feet ray keeps it going until you are over the edge.
	local Heights = { 0, -1.4, -2.6 }

	local function Climb(Character)
		local Root = Character.RootPart
		local Camera = workspace.CurrentCamera

		if Character.MoveVector.Z >= 0 or Character.Climbing or Character.Sitting or Character.Vehicle or Character.Vaulting then
			return
		end

		local Look = Camera.CFrame.LookVector
		local Flat = Vector3.new(Look.X, 0, Look.Z)
		if Flat.Magnitude < 1e-3 then
			return
		end

		local Params = RaycastParams.new()
		Params.FilterType = Enum.RaycastFilterType.Exclude
		Params.FilterDescendantsInstances = { Character.Instance, workspace:FindFirstChild("Effects") }
		Params.RespectCanCollide = true

		for _, Height in Heights do
			if workspace:Raycast(Root.Position + Vector3.new(0, Height, 0), Flat.Unit * 2.5, Params) then
				local Humanoid = Character.Humanoid
				if Humanoid:GetState() == Enum.HumanoidStateType.Running then
					Humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
				end

				local Velocity = Root.AssemblyLinearVelocity
				Root.AssemblyLinearVelocity = Vector3.new(Velocity.X, States["Misc/Spider/Speed"].Value, Velocity.Z)
				return
			end
		end
	end

	Tracker.Connection(RunService.Stepped:Connect(function()
		local Character = GetCharacter()

		if Character and Character.RootPart and States["Misc/Spider/Enabled"].Value then
			Climb(Character)
		end
	end))

	--// fake lag
	-- Roblox sends your character's position from physics. A part marked asleep for the network is not sent, so others
	-- see you stand, then jump ahead. Needs sethiddenproperty.
	local Sleeping = nil

	local function Sleep(Root, Value)
		if sethiddenproperty then
			pcall(sethiddenproperty, Root, "NetworkIsSleeping", Value)
		end
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local Character = GetCharacter()
		local Root = Character and Character.RootPart

		if Root and States["Misc/FakeLag/Enabled"].Value then
			local Held = States["Misc/FakeLag/Time"].Value / 1000
			Sleep(Root, os.clock() % (Held + 0.05) < Held)
			Sleeping = Root
		elseif Sleeping then
			Sleep(Sleeping, false)
			Sleeping = nil
		end
	end))

	--// every frame, after the game's logic step (which runs on Stepped)
	local Boosting = false

	Game.SprintReport = function()
		return Boosting
	end

	local function Step()
		local Character = GetCharacter()
		ApplySwim()

		if not Character then
			Boosting = false
			Unwrap()
			return
		end

		if not Wrapped or Wrapped.Character ~= Character then
			Wrap(Character)
		end

		ApplyAim(Character)

		local Binds = Game.Configs.Keybinds.Character
		local Menu = MenuOpen()
		local Busy = Character.Climbing or Character.Sitting or Character.Vehicle

		--// inventory move
		-- the movement code itself only reads the keys, but with the inventory open the key bindings may not reach it
		-- and the walk speed is zero (handled on the spring above)
		if States["Misc/Actions/InventoryMove"].Value and Menu and not UserInputService:GetFocusedTextBox() then
			local X = (if IsDown(Binds.MoveRight.Key) then 1 else 0) - (if IsDown(Binds.MoveLeft.Key) then 1 else 0)
			local Z = (if IsDown(Binds.MoveBackwards.Key) then 1 else 0) - (if IsDown(Binds.MoveForwards.Key) then 1 else 0)
			Character.MoveVector = Vector3.new(X, 0, Z)

			if Binds.Sprint.Mechanism.Value == "Hold" then
				Character.RunningInput = IsDown(Binds.Sprint.Key)
			end
		end

		--// sprinting
		local Firing, Aiming = Character.UseItemInput, Character.AimingInput
		local Item = Character.EquippedItem

		if Firing and Item and Item.Type == "Firearm" then
			FiredAt = os.clock()
		end

		-- Firing turns RunningInput off without saying so, while the player's own sprint key goes through
		-- SprintInputChanged: that is what is followed, so a quick click does not lose the sprint.
		if Binds.Sprint.Mechanism.Value == "Hold" then
			SprintWanted = IsDown(Binds.Sprint.Key)
		end

		local Always = States["Misc/Actions/AlwaysSprint"].Value
		if Always then
			SprintWanted = not Character.CrouchingInput
		end

		local Moving = Character.MoveVector.Magnitude > 0.01

		if not Busy and not Character.CrouchingInput then
			if Aiming then
				-- the game drops the zoom while sprinting, so while aiming it stays off and the speed is given by the
				-- spring instead
				if States["Misc/Actions/AimSprint"].Value then
					Character.RunningInput = false
				end
			elseif SprintWanted and States["Misc/Actions/ShootSprint"].Value then
				Character.RunningInput = true
			elseif Always and Moving and not Firing then
				Character.RunningInput = true
			end
		end

		if SprintShooting(Character) then
			DropKickback(Character)
		end

		Boosting = SprintShooting(Character)
			or States["Misc/Actions/AimSprint"].Value and Character.Zooming and SprintWanted and Moving

		--// bunny hop
		-- Jump held: the game's own jump is asked for again as soon as you are back on your feet, without the pause it
		-- puts between jumps. Speed is whatever you were walking or sprinting at, which the game keeps through the air.
		-- Seats, ladders and vaults are left alone: there the jump key gets you out, or does nothing.
		if States["Misc/Actions/BunnyHop"].Value and not Game.FreeCamActive and not Busy and not Menu
			and not (Character.Mounting or Character.Vaulting or Character.Rubberbanding)
			and not UserInputService:GetFocusedTextBox() and IsDown(Binds.Jump.Key)
		then
			local State = Character.Humanoid:GetState()
			local Standing = State == Enum.HumanoidStateType.Running
				or State == Enum.HumanoidStateType.RunningNoPhysics
				or State == Enum.HumanoidStateType.Landed

			-- the short wait covers the frames where the humanoid has not left the ground yet
			if Standing and os.clock() - HoppedAt > 0.2 then
				HoppedAt = os.clock()
				Character.JumpDebounce = 0
				Character.JumpCharges = 0

				local Ok, Problem = pcall(Character.Actions.Jump, Character, "Begin")
				if not Ok then
					warn("[Citadelle] bunny hop: " .. tostring(Problem))
				end
			end
		end

		--// jump
		-- the pause between jumps and the longer one after three in a fight
		if Game.FreeCamActive then
			Character.JumpDebounce = 1
		elseif States["Misc/Actions/NoJumpCooldown"].Value then
			Character.JumpDebounce = 0
			Character.JumpCharges = 0
		end
	end

	Tracker.Connection(RunService.Heartbeat:Connect(Step))

	-- the jump action refuses while the inventory is open: for this one call the game is told it is shut
	Tracker.Connection(UserInputService.InputBegan:Connect(function(Input)
		if Input.KeyCode == Enum.KeyCode.Unknown or not States["Misc/Actions/InventoryMove"].Value then
			return
		end

		local Character = GetCharacter()
		if not Character or Input.KeyCode ~= Game.Configs.Keybinds.Character.Jump.Key then
			return
		end

		-- the jump action leaves a vehicle when you are seated, which is not what a key pressed in a menu should do
		if not MenuOpen() or UserInputService:GetFocusedTextBox() or Character.Sitting or Character.Climbing then
			return
		end

		local Interface = Game.Libraries.Interface
		local IsVisible = Interface.IsVisible

		Interface.IsVisible = function(Self, Name, ...)
			if Name == "MainMenu" then
				return false
			end
			return IsVisible(Self, Name, ...)
		end

		local Ok, Problem = pcall(function()
			Character.Actions.Jump(Character, "Begin")
			Character.Actions.Jump(Character, "End")
		end)

		Interface.IsVisible = IsVisible

		if not Ok then
			warn("[Citadelle] inventory jump: " .. tostring(Problem))
		end
	end))

	Base.OnCleanup(function()
		Game.SprintReport = nil
		Game.AntiAim = nil
		if Sleeping then
			Sleep(Sleeping, false)
		end
		Unwrap()
		Vaulting.GetVaultSequence = Sequence
		Retag()
		RestoreHandling()
	end)
end
