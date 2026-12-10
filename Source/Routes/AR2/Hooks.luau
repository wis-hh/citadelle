local Base = require("@core/Base")
local Hooks = require("@core/Hooks")
local Ballistics = require("@core/Ballistics")
local Motion = require("@core/Motion")
local Tracker = require("@core/Tracker")
local RunService = game:GetService("RunService")
local Game = require("./Game")
local States = Base.Flags

-- every hook on the game's own functions, set up once when the script starts
return function(self)
	local Bullets = Game.Libraries.Bullets

	--// No spread
	-- The width of the spread cone comes from getSpredAngle, a local function of Bullets.Fire. It reads two things: whether
	-- the camera is in first person and whether the character is zoomed in. First person and zoomed in is the narrowest
	-- cone there is. The server works the spread out the same way, from the flags of the last state report, so both
	-- places are changed: the shot here, and the state report at the bottom, so that the server agrees on the cone.
	-- This is set up before the Fire hook: once Bullets.Fire is hooked its upvalues are the hook's, not the game's.
	local SpreadIndex = Hooks.FetchUpvalue(Bullets.Fire, "getSpredAngle") or 3
	local GetSpreadAngle = debug.getupvalue(Bullets.Fire, SpreadIndex)

	if typeof(GetSpreadAngle) == "function" then
		local Original
		Original = Hooks.new(GetSpreadAngle, function(Class, Camera, Gun, Bloom)
			if not States["Combat/Guns/NoSpread"].Value or not Class or not Camera then
				return Original(Class, Camera, Gun, Bloom)
			end

			-- the game reads Zooming and FirstPerson off these, everything else comes through from the real ones
			local Zoomed = setmetatable({ Zooming = true }, { __index = Class })
			local FirstPerson = setmetatable({ FirstPerson = true }, { __index = Camera })

			return Original(Zoomed, FirstPerson, Gun, Bloom)
		end).Reference
	else
		warn("[Citadelle] no spread: could not find getSpredAngle in Bullets.Fire")
	end

	--// Prediction
	-- how far the target will have moved after T seconds. Running is a straight line at the measured speed. Up and down
	-- is not: a jumping target is pulled back by gravity and stops when it lands, and one standing on the ground is
	-- not moving up or down at all (stairs and slopes only make the measured speed jitter), so extending the measured
	-- vertical speed in a straight line is what overshoots people who run and jump.
	local function GetLead(Target, Class)
		local Velocity = Motion.GetVelocity(Target)
		local Root = Target:FindFirstChild("HumanoidRootPart")
		local Flat = Vector3.new(Velocity.X, 0, Velocity.Z)

		if not Root then
			return function(Time)
				return Velocity * Time
			end
		end

		local Params = RaycastParams.new()
		Params.FilterType = Enum.RaycastFilterType.Exclude
		Params.FilterDescendantsInstances = {
			Target,
			Class.Instance,
			workspace:FindFirstChild("Effects"),
			workspace:FindFirstChild("Characters"),
			workspace:FindFirstChild("Zombies"),
		}

		local Ground = workspace:Raycast(Root.Position, Vector3.new(0, -300, 0), Params)
		local Height = if Ground then Root.Position.Y - Ground.Position.Y else math.huge

		-- a standing root part is about 3 studs above the floor
		if Height < 4.5 and Velocity.Y < 20 then
			return function(Time)
				return Flat * Time
			end
		end

		local Pull = workspace.Gravity
		local Floor = if Ground then -(Height - 3) else -math.huge

		return function(Time)
			local Rise = Velocity.Y * Time - 0.5 * Pull * Time ^ 2
			return Flat * Time + Vector3.new(0, math.max(Rise, Floor), 0)
		end
	end

	-- silent aim: moves Arguments[5] (the aim direction) onto the target
	local function Redirect(Arguments)
		-- Arguments[1] is your Character: Zooming is the scope, AimingInput the aim button (Cameras/Character.lua)
		local Character = Arguments[1]
		if States["Combat/Shots/AimOnly"].Value
			and not (type(Character) == "table" and (Character.Zooming == true or Character.AimingInput == true))
		then
			return
		end

		if States["Combat/Selection/Target"].Value == "Hit Chance" then
			local Range = States["Combat/Selection/Chance"].Value
			local Chance = Range[1] + math.random() * (Range[2] - Range[1])

			if math.random() * 100 >= Chance then
				return
			end
		end

		local Target, Part = Game.GetTarget()

		if not Target then
			return
		end

		local Origin = Arguments[4]
		local Goal = Part.Position

		-- closer than Minimum Range the shot is left where you aimed it
		if (Goal - Origin).Magnitude < States["Combat/Shots/MinRange"].Value then
			return
		end
		local Direction = (Goal - Origin).Unit

		-- the bullet is not instant: it takes time to arrive, drops under gravity and the target keeps moving,
		-- so aim where the target will be and above it by how far the bullet will have dropped
		local Predict = States["Combat/Silent/Prediction"].Value
		local Drop = States["Combat/Silent/Drop"].Value
		local Globals = Game.Configs.Globals
		local Speed = Arguments[3].FireConfig.MuzzleVelocity * Globals.MuzzleVelocityMod

		if Predict or Drop then
			local Lead = if Predict then GetLead(Target, Arguments[1]) else nil
			local Gravity = if Drop then Vector3.new(0, Globals.ProjectileGravity, 0) else Vector3.zero

			Direction = Ballistics.Solve(Origin, Goal, Lead, Speed, Gravity) or Direction
		end

		Arguments[5] = Direction
	end

	do --@ target motion, measured every frame so a target's speed is already known when a shot is fired
		local Folders = { "Characters", "Zombies" }

		Tracker.Connection(RunService.Heartbeat:Connect(function()
			for _, Name in Folders do
				local Folder = workspace:FindFirstChild(Name)

				if Folder then
					for _, Model in Folder:GetChildren() do
						local Root = Model:FindFirstChild("HumanoidRootPart")
						if Root then
							Motion.Record(Model, Root.Position)
						end
					end
				end
			end
		end))
	end

	do --@ silent aim and always suppressed, both change what the game is given for one shot
		local Fire
		Fire = Hooks.new(Bullets.Fire, function(self, ...)
			local Silent = States["Combat/Silent/Enabled"].Value
			local Suppress = States["Combat/Guns/Suppressed"].Value

			if not Silent and not Suppress then
				return Fire(self, ...)
			end

			local Arguments = table.pack(...)

			if Silent then
				Redirect(Arguments)
			end

			-- the gun is suppressed for this shot only, so it has no tracer and a quiet sound on this side
			local Gun, Previous = Arguments[3], nil

			if Suppress and type(Gun) == "table" then
				Previous = Gun.SuppressedByDefault
				pcall(function()
					Gun.SuppressedByDefault = true
				end)
			end

			local Results = table.pack(pcall(Fire, self, table.unpack(Arguments, 1, Arguments.n)))

			if Suppress and type(Gun) == "table" then
				pcall(function()
					Gun.SuppressedByDefault = Previous
				end)
			end

			if not Results[1] then
				error(Results[2], 0)
			end

			return table.unpack(Results, 2, Results.n)
		end).Reference
	end

	do --@ always head
		-- Once a bullet has hit a character, the game casts the same ray again against only the head, upper torso and
		-- lower torso (Raycasting.CastWithWhiteList, head first) and uses that result when one of them is hit. Arms and
		-- legs, or a ray that slips past those three, fall back to whatever was hit first. With this on that second cast
		-- always says the head was hit, at a point inside the head along the same ray.
		local Raycasting = Game.Libraries.Raycasting
		local Cast
		Cast = Hooks.new(Raycasting.CastWithWhiteList, function(self, Ray, Whitelist)
			if States["Combat/Guns/AlwaysHead"].Value and type(Whitelist) == "table" then
				local Head = Whitelist[1]

				if typeof(Head) == "Instance" and Head.Name == "Head" and Head:IsA("BasePart") then
					local Part, Position, Normal, Material = Cast(self, Ray, Whitelist)

					if Part == Head then
						return Part, Position, Normal, Material
					end

					-- the point of the ray closest to the head, pulled to a spot inside it
					local Direction = Ray.Direction
					local Along = math.clamp((Head.Position - Ray.Origin):Dot(Direction) / Direction:Dot(Direction), 0, 1)
					local Closest = Ray.Origin + Direction * Along
					local Offset = Closest - Head.Position
					local Reach = Head.Size.Y / 2.5

					if Offset.Magnitude > Reach then
						Offset = Offset.Unit * Reach
					end

					return Head, Head.Position + Offset, -Direction.Unit, Material or Enum.Material.Plastic
				end
			end

			return Cast(self, Ray, Whitelist)
		end).Reference
	end

	do --@ map loading while spectating
		-- the game loads the map in chunks around its own camera, once a second, asking World:Set with the source
		-- "Camera". While spectating that is the spectated player's position instead of the game camera's.
		local World = Game.Libraries.World
		local Set
		Set = Hooks.new(World.Set, function(self, Position, Source, ...)
			if Source == "Camera" and Game.SpectatePosition then
				Position = Game.SpectatePosition
			end

			return Set(self, Position, Source, ...)
		end).Reference
	end

	local Animators = Game.Classes.Animators

	do --@ no recoil
		local RunAction
		RunAction = Hooks.new(Animators.RunAction, function(self, Action, ...)
			if Action == "FireImpulse" then
				if States["Combat/Guns/NoRecoil"].Value then
					return RunAction(self, Action, Vector2.zero, 0, 0, 0, 0)
				end

				-- every part of the kick (sideways, up, roll) is cut by the same share
				local Reduction = States["Combat/Guns/RecoilReduction"].Value

				if Reduction > 0 then
					local Scale = 1 - Reduction / 100
					local Arguments = table.pack(...)

					for Index = 1, Arguments.n do
						local Value = Arguments[Index]
						local Kind = typeof(Value)

						if Kind == "number" or Kind == "Vector2" or Kind == "Vector3" then
							Arguments[Index] = Value * Scale
						end
					end

					return RunAction(self, Action, table.unpack(Arguments, 1, Arguments.n))
				end
			end

			-- the reload animation tells the game when each round goes in ("Commit" "Load") and when it is done
			-- ("Commit" "End", then "Stopped"). With Instant Reload those are all reported at once and the animation
			-- never plays. The server is still sent the same Initiated, Committed and Clear messages the game sends.
			if Action == "Play Firearm Reload" and States["Combat/Guns/InstantReload"].Value then
				local Info, Callback = select(2, ...)

				if type(Callback) == "function" then
					for _ = 1, (type(Info) == "table" and Info.LoopCount or 0) + 1 do
						Callback("Commit", "Load")
					end

					Callback("Commit", "End")
					Callback("Stopped", "Natrually")

					return
				end
			end

			return RunAction(self, Action, ...)
		end).Reference
	end

	--// Interactables
	local Interactables = Game.Classes.Interactables

	do --@ instant use
		local InputPrompt
		InputPrompt = Hooks.new(Interactables.inputPrompt, function(...)
			local Result = InputPrompt(...)

			if States["Misc/InstantUse"].Value then
				Result.Time = 0
			end

			return Result
		end).Reference
	end

	local Packets = Game.Libraries.Packets

	do --@ state report filter
		local Encode
		Encode = Hooks.new(Packets.Encode, function(self, Name, Arguments, Other)
			-- report first person and zoomed in so that the server works the spread out the same way the shot did
			if Name == "StateReport" and type(Arguments) == "table" then
				if States["Combat/Guns/NoSpread"].Value then
					Arguments.FirstPerson = true
					Arguments.Zooming = true
				end

				-- while spectating the view is drawn over the game's camera, so report what the game had there
				local Real = Game.RealView
				if Real then
					Arguments.Camera = Real.CFrame
					Arguments.FieldOfView = Real.FieldOfView
				end
			end

			-- A shot on a head the hitbox expander enlarged is reported relative to that head, so the point it lands on can
			-- be well outside the real head. The head it hit is the enlarged one whose box holds Position. The impact is
			-- pulled into the real head's size and the direction re-aimed from the reported origin to that point, so the
			-- packet reads as an ordinary shot that hit the real head.
			if Name == "BulletImpact" and type(Arguments) == "table" and Game.HitboxRealSizes then
				local Impact, Position = Arguments.RelativeImpact, Arguments.Position

				if typeof(Impact) == "Vector3" and typeof(Position) == "Vector3" then
					for Head, Real in Game.HitboxRealSizes do
						local Local = Head.CFrame:PointToObjectSpace(Position)
						local Half = Head.Size / 2

						if (Local - Impact).Magnitude < 0.05 and math.abs(Local.X) <= Half.X + 0.05
							and math.abs(Local.Y) <= Half.Y + 0.05 and math.abs(Local.Z) <= Half.Z + 0.05
						then
							local Inner = Real / 2 * 0.9
							local Clamped = Vector3.new(
								math.clamp(Impact.X, -Inner.X, Inner.X),
								math.clamp(Impact.Y, -Inner.Y, Inner.Y),
								math.clamp(Impact.Z, -Inner.Z, Inner.Z)
							)

							Arguments.RelativeImpact = Clamped
							Arguments.Position = Head.CFrame:PointToWorldSpace(Clamped)

							local Origin, Direction = Arguments.RelativeOrigin, Arguments.RelativeDirection
							if typeof(Origin) == "Vector3" and typeof(Direction) == "Vector3" and (Clamped - Origin).Magnitude > 0 then
								Arguments.RelativeDirection = (Clamped - Origin).Unit * Direction.Magnitude
							end

							break
						end
					end
				end
			end

			return Encode(self, Name, Arguments, Other)
		end).Reference
	end
end
