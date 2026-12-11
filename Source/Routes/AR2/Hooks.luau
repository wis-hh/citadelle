local Base = require("@core/Base")
local Hooks = require("@core/Hooks")
local Ballistics = require("@core/Ballistics")
local Motion = require("@core/Motion")
local Tracker = require("@core/Tracker")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Game = require("./Game")
local States = Base.Flags

-- every hook on the game's own functions, set up once when the script starts
return function(self)
	--// Detection guard
	-- Libraries/Telemetry.lua is the game's tamper check. At load it fingerprints every function of Network, Packets,
	-- Bullets, Raycasting, Cameras, CombatSync and Telemetry (fingerprint = debug.info source:line:name:args), then every
	-- few seconds it re-fingerprints them and compares. Three of the functions we hook are watched: Bullets.Fire,
	-- Raycasting.CastWithWhiteList and Packets.Encode. The executor's hookfunction patches a closure in place, so the
	-- table entry still points to the same object (the owner/frozen checks pass), but debug.info on it now reports our
	-- hook, so each of those fingerprints changes once we hook it.
	-- The game turns a changed fingerprint into two things the server sees:
	--   1. a "note": Packets:Note(code) records a code (10 = fingerprint changed, 13 = a foreign script called
	--      Encode, 14 = owner/frozen mismatch, 12 = config changed, 15 = executor env, 1/2/3 = movers/speed, 11 = the
	--      note list itself changed). Every note path in the game funnels through Packets:Note. The codes are not sent
	--      as their own packet: each state report folds one note from the list into its checksum, cycling through, and
	--      the server reads them back out. The list starts with just the canary (16), the "I am a clean client" code.
	--   2. the Digest: Telemetry:Digest() hashes all the live fingerprints together, and it is sent raw in every state
	--      report, so the server can compare it against the one value a clean build of this version produces.
	-- So the guard is two hooks, installed before any other, plus a wipe of anything recorded before we loaded:
	--   * Packets.Note is made a no-op. The list stays exactly {16}, so the server only ever reads the canary and never
	--     a tamper code, no matter what we hook afterwards. This also covers note 13 from our own Encode hook.
	--   * Telemetry.Digest is pinned to the clean value captured here, before a single watched function is hooked, so
	--     every report carries the digest a clean client of this build sends.
	-- Hooking Note and Digest changes their own fingerprints too, but Note drops the resulting note and Digest ignores
	-- live fingerprints, so the guard covers itself. Nothing here helps if a feature spawns a real BodyMover or changes
	-- walk speed: the mover check sends its own "Character Movestate Sync" packet as well, outside the note channel. Our
	-- movement features set velocities instead, so they never trip it. The clean digest also assumes this client was
	-- honest when the script loaded; we wait for the first spawn, well after the game's own load, so it should be.
	do
		local Packets = Game.Libraries.Packets
		local Telemetry = Game.Libraries.Telemetry

		-- captured clean: no watched function has been hooked yet at this point in the file
		local CleanDigest = 0
		pcall(function()
			CleanDigest = Telemetry:Digest()
		end)

		-- wipe any code recorded before we loaded (e.g. an executor env note), back to just the canary. tbl3 (the code
		-- list) and num1 (its running checksum) are upvalues of Note, shared with Encode; read them before hooking Note,
		-- since hooking swaps which upvalues Packets.Note exposes.
		pcall(function()
			local Canary = Packets.CanaryCode or 16

			for Index, Value in debug.getupvalues(Packets.Note) do
				if type(Value) == "table" then
					local OnlyNumbers = #Value > 0
					for _, Item in Value do
						if type(Item) ~= "number" then
							OnlyNumbers = false
							break
						end
					end

					-- the code list is the number list that holds the canary; the other table is a string ignore list
					if OnlyNumbers and table.find(Value, Canary) then
						table.clear(Value)
						table.insert(Value, Canary)
					end
				elseif type(Value) == "number" then
					-- num1 is Note's only number upvalue: noteCheckOf({16}) == 16 * 7 + 1
					debug.setupvalue(Packets.Note, Index, Canary * 7 + 1)
				end
			end
		end)

		Hooks.new(Packets.Note, function() end)
		Hooks.new(Telemetry.Digest, function()
			return CleanDigest
		end)
	end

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

	--// Instant hit
	-- castLocalBullet (a local of Bullets.Fire) moves the bullet in steps of 1/60s of flight. Each frame it waits on
	-- RunService.Heartbeat:Wait() and then runs as many steps as the frame was long. Its own copy of RunService is
	-- swapped for a stand-in whose Heartbeat:Wait() still waits one real frame, then says InstantSlice seconds went by:
	-- the bullet runs that many steps in a frame (24 at 0.4) instead of one, with the same drop, the same raycasts and
	-- the same hit packet as normal. Anything within a few hundred studs still lands on the next frame. A whole minute
	-- at once was tried first and made every shot that missed run its entire 3000 studs, hundreds of steps, in one
	-- frame: a hitch for each shot. The wait of one frame keeps the order the server expects: Bullets.Fire sends "Bullet Fired"
	-- right after starting the bullet, so the hit cannot go out before it.
	-- This is set up before the Fire hook, for the same reason as no spread.
	local InstantHit = false
	local InstantSlice = 0.4 -- seconds of flight run per frame
	do
		local CastIndex = Hooks.FetchUpvalue(Bullets.Fire, "castLocalBullet") or 6
		local CastLocalBullet = debug.getupvalue(Bullets.Fire, CastIndex)
		local ServiceIndex

		if typeof(CastLocalBullet) == "function" then
			for Index, Value in debug.getupvalues(CastLocalBullet) do
				if rawequal(Value, RunService) then
					ServiceIndex = Index
					break
				end
			end
		end

		if ServiceIndex then
			local Heartbeat = RunService.Heartbeat
			local StandIn = setmetatable({
				Heartbeat = {
					Wait = function()
						local Delta = Heartbeat:Wait()
						-- read when the bullet's frame ends, so turning it off mid-flight lets that bullet finish normally
						return if States["Combat/Guns/InstantHit"].Value then math.max(Delta, InstantSlice) else Delta
					end,
				},
			}, {
				__index = function(_, Key)
					return RunService[Key]
				end,
			})

			debug.setupvalue(CastLocalBullet, ServiceIndex, StandIn)
			Base.OnCleanup(function()
				pcall(debug.setupvalue, CastLocalBullet, ServiceIndex, RunService)
			end)
			InstantHit = true
		else
			warn("[Citadelle] instant hit: could not find castLocalBullet's RunService in Bullets.Fire")
		end
	end

	--// Wallbang
	-- The game's bullet cast (Raycasting.BulletCastLight) passes through every part tagged "Bullets Penetrate", which
	-- is how bullets go through glass and foliage. Before a shot, its path is traced the way castLocalBullet moves it
	-- (1/60s steps, with drop). When that path reaches a player or zombie, every wall on the way gets the tag until the
	-- bullet has landed, so the game's own cast flies through them and sends its normal hit. A path that reaches nobody
	-- tags nothing, so missed shots still hit walls. Tags added here are not sent to the server. Terrain is never tagged:
	-- the game would then skip all of the terrain for that bullet.
	local Raycasting = Game.Libraries.Raycasting
	local PenetrateTag = "Bullets Penetrate"
	local TagCount = {}

	local function Release(Parts)
		for _, Part in Parts do
			TagCount[Part] -= 1

			if TagCount[Part] <= 0 then
				TagCount[Part] = nil
				pcall(CollectionService.RemoveTag, CollectionService, Part, PenetrateTag)
			end
		end
	end

	Base.OnCleanup(function()
		for Part in TagCount do
			pcall(CollectionService.RemoveTag, CollectionService, Part, PenetrateTag)
		end
		table.clear(TagCount)
	end)

	-- Tracing the path costs a raycast for every 1/60s of flight, up to the end of the range, so it is only done when a
	-- player or zombie is actually near the path, and only as far as the farthest of them. Where the bullet is at time T
	-- is the same as in castLocalBullet: Origin + Velocity * T + Gravity * T^2. For each body the time is found where the
	-- path comes closest (a few rounds of homing in, since the path is a curve), and it counts when it passes within
	-- Reach studs of the root part. Returns that time for the farthest one, or nil when nobody is near.
	local Reach = 8
	local Folders = { "Characters", "Zombies" }

	local function FarthestTarget(Class, Origin, Velocity, Gravity)
		local Farthest
		local Speed2 = Velocity:Dot(Velocity)

		for _, Name in Folders do
			local Folder = workspace:FindFirstChild(Name)

			if Folder then
				for _, Model in Folder:GetChildren() do
					local Root = Model ~= Class.Instance and Model:FindFirstChild("HumanoidRootPart")

					if Root then
						local Position = Root.Position
						local Time = math.max((Position - Origin):Dot(Velocity) / Speed2, 0)

						for _ = 1, 3 do
							local Tangent = Velocity + 2 * Gravity * Time
							local Here = Origin + Velocity * Time + Gravity * Time ^ 2
							Time = math.max(Time + (Position - Here):Dot(Tangent) / math.max(Tangent:Dot(Tangent), 1), 0)
						end

						local Here = Origin + Velocity * Time + Gravity * Time ^ 2
						if (Position - Here).Magnitude < Reach and (not Farthest or Time > Farthest) then
							Farthest = Time
						end
					end
				end
			end
		end

		return Farthest
	end

	local function Wallbang(Class, Gun, Origin, Direction)
		local Globals = Game.Configs.Globals
		local Velocity = Direction.Unit * Gun.FireConfig.MuzzleVelocity * Globals.MuzzleVelocityMod
		local Gravity = Vector3.new(0, Globals.ProjectileGravity, 0)
		local MaxDistance = Globals.ShotMaxDistance or 3000
		local MaxWalls = States["Combat/Guns/Wallbang/Max"].Value

		local Near = FarthestTarget(Class, Origin, Velocity, Gravity)
		if not Near then
			return
		end

		-- a little past the last body, the range at most
		local LastTime = math.min(Near + 0.25, MaxDistance / math.max(Velocity.Magnitude, 1))

		local Params = RaycastParams.new()
		Params.FilterType = Enum.RaycastFilterType.Exclude
		Params.FilterDescendantsInstances = { Class.Instance, workspace:FindFirstChild("Effects") }
		if typeof(Class.Vehicle) == "Instance" then
			Params:AddToFilter(Class.Vehicle)
		end

		local Walls = {}
		local Reached = false
		local From, Time = Origin, 0

		while not Reached and Time < LastTime do
			Time += 1 / 60
			local To = Origin + Velocity * Time + Gravity * Time ^ 2

			-- every part on this step, nearest first, until a character or something that cannot be shot through
			for _ = 1, 32 do
				local Result = workspace:Raycast(From, To - From, Params)
				if not Result then
					break
				end

				local Part = Result.Instance

				if Raycasting:IsHitCharacter(Part) or Raycasting:IsHitZombie(Part) then
					Reached = true
					break
				end

				if Part == workspace.Terrain then
					return
				end

				-- parts the bullet already passes through are left as they are
				if not Raycasting.bulletCastLightFilter(Part, true) then
					if #Walls >= MaxWalls then
						return
					end
					table.insert(Walls, Part)
				end

				Params:AddToFilter(Part)
			end

			From = To
		end

		if not Reached or #Walls == 0 then
			return
		end

		for _, Part in Walls do
			TagCount[Part] = (TagCount[Part] or 0) + 1
			if TagCount[Part] == 1 then
				CollectionService:AddTag(Part, PenetrateTag)
			end
		end

		-- the bullet lands after its flight time, or on the next frame with instant hit
		task.delay(Time + 0.5, Release, Walls)
	end

	--// Shooting from a vehicle
	-- The bullet cast skips only your own character, so a gun used from a seat hits the vehicle you sit in. For each
	-- shot fired from a seat, the vehicle's parts get the same "Bullets Penetrate" tag until the bullet can no longer be
	-- in flight, so it leaves from the real muzzle and passes through your own vehicle. The shot's origin is left alone:
	-- it is sent to the server in "Bullet Fired", and one moved outside the car would no longer match your gun.
	local VehicleFor, VehicleAt, VehicleParts = nil, 0, {}

	local function PassThroughVehicle(Class, Gun)
		local Vehicle = Class.Vehicle
		if typeof(Vehicle) ~= "Instance" or not Vehicle.Parent then
			return
		end

		-- the list of parts is kept for a few seconds, a vehicle has hundreds and it is asked for on every shot. A new
		-- table is made each time, never changed, as the delayed release of an earlier shot still holds the old one.
		if VehicleFor ~= Vehicle or os.clock() - VehicleAt > 5 then
			local Found = {}
			for _, Part in Vehicle:GetDescendants() do
				if Part:IsA("BasePart") and not Raycasting.bulletCastLightFilter(Part, true) then
					table.insert(Found, Part)
				end
			end

			VehicleFor, VehicleAt, VehicleParts = Vehicle, os.clock(), Found
		end

		local Parts = VehicleParts
		if #Parts == 0 then
			return
		end

		for _, Part in Parts do
			TagCount[Part] = (TagCount[Part] or 0) + 1
			if TagCount[Part] == 1 then
				CollectionService:AddTag(Part, PenetrateTag)
			end
		end

		-- the longest a bullet can fly: to the end of its range, capped so a slow projectile does not keep it for long
		local Globals = Game.Configs.Globals
		local Speed = Gun.FireConfig.MuzzleVelocity * Globals.MuzzleVelocityMod
		local Lifetime = math.min((Globals.ShotMaxDistance or 3000) / math.max(Speed, 1), 5) + 0.5
		task.delay(Lifetime, Release, Parts)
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

		local Target, Part = Game.GetTarget(true)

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
			-- with instant hit the bullet lands on the next frame, so the target has no time to move
			local Instant = InstantHit and States["Combat/Guns/InstantHit"].Value
			local Lead = if Predict and not Instant then GetLead(Target, Arguments[1]) else nil
			local Gravity = if Drop then Vector3.new(0, Globals.ProjectileGravity, 0) else Vector3.zero

			Direction = Ballistics.Solve(Origin, Goal, Lead, Speed, Gravity) or Direction
		end

		Arguments[5] = Direction
	end

	do --@ target motion, measured every frame so a target's speed is already known when a shot is fired
		local Folders = { "Characters", "Zombies" }

		-- Only while something reads it (silent aim, aim assist, grenade aim), and zombies only when they can be targets:
		-- there can be hundreds of them, and this runs every frame.
		Tracker.Connection(RunService.Heartbeat:Connect(function()
			if not (States["Combat/Silent/Enabled"].Value or States["Combat/Aim/Enabled"].Value
				or States["Combat/Grenades/ThrowAim"].Value)
			then
				return
			end

			local Checks = States["Combat/Selection/Checks"].Value
			local Zombies = type(Checks) == "table" and Checks["Include Zombies"]

			for _, Name in Folders do
				if Name == "Zombies" and not Zombies then
					continue
				end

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
			local Penetrate = States["Combat/Guns/Wallbang"].Value
			local Class = ...
			local Seated = type(Class) == "table" and typeof(rawget(Class, "Vehicle")) == "Instance"

			if not Silent and not Suppress and not Penetrate and not Seated then
				return Fire(self, ...)
			end

			local Arguments = table.pack(...)

			if Seated and type(Arguments[3]) == "table" then
				local Ok, Error = pcall(PassThroughVehicle, Arguments[1], Arguments[3])
				if not Ok then
					warn("[Citadelle] vehicle shot:", Error)
				end
			end

			if Silent then
				Redirect(Arguments)
			end

			-- after silent aim, so the path traced is the one the bullet will take
			if Penetrate and type(Arguments[1]) == "table" and type(Arguments[3]) == "table"
				and typeof(Arguments[4]) == "Vector3" and typeof(Arguments[5]) == "Vector3"
			then
				local Ok, Error = pcall(Wallbang, Arguments[1], Arguments[3], Arguments[4], Arguments[5])
				if not Ok then
					warn("[Citadelle] wallbang:", Error)
				end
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

			-- A respawn that is meant to land somewhere (Features/Misc/Movement.luau: back to where you died, or next to
			-- a player). Characters.new asks for the map around the new character with the source "Spawn", while the
			-- server still holds it anchored at its own spawn, and only then asks the server to let go. So this is the
			-- moment to move it: before it ever stands at the spawn, with the map loaded and the ground waited for at
			-- the new place, by the game's own code. The character is found by its root part being where the game says.
			if Source == "Spawn" and Game.SpawnDestination and typeof(Position) == "Vector3" then
				local Where = Game.SpawnDestination
				Game.SpawnDestination = nil

				local Point = Where()
				local Folder = workspace:FindFirstChild("Characters")

				if Point and Folder then
					local Best, Nearest = nil, 1

					for _, Model in Folder:GetChildren() do
						local Root = Model:FindFirstChild("HumanoidRootPart")
						local Away = Root and (Root.Position - Position).Magnitude

						if Away and Away < Nearest then
							Best, Nearest = Root, Away
						end
					end

					if Best then
						Best.CFrame = CFrame.new(Point) * Best.CFrame.Rotation
						Position = Best.Position
						Game.SpawnMoved = true
					end
				end
			end

			return Set(self, Position, Source, ...)
		end).Reference
	end

	do --@ hide the game's crosshair while the custom one is on
		-- Interface/Reticle.lua reads the "Crosshair Behavior" setting every frame, and its "Hidden" value fades every
		-- part of the game's crosshair out and then hides it, the same as choosing Hidden in the game's own settings. So
		-- while the custom crosshair is drawn, that one setting reads "Hidden". The saved setting is not touched, it is
		-- only what the game is told, so turning the custom crosshair off gives the game's crosshair back as it was.
		-- The no ammo and interact icons next to the crosshair belong to a different part of the reticle and stay.
		local UserSettings = Game.Libraries.UserSettings
		local GetSetting
		GetSetting = Hooks.new(UserSettings.GetSetting, function(self, Name, ...)
			if Name == "Crosshair Behavior"
				and States["Visuals/Crosshair/Enabled"].Value
				and States["Visuals/Crosshair/HideGame"].Value
			then
				return "Hidden"
			end

			return GetSetting(self, Name, ...)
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

				-- Spin Bot: the look direction is what the server and other players take the facing from (see Movement.luau)
				local Spin = Game.SpinReport and Game.SpinReport()
				local Look = Arguments.LookDirection
				if Spin and typeof(Look) == "Vector3" then
					local Cos, Sin = math.cos(Spin), math.sin(Spin)
					Arguments.LookDirection = Vector3.new(Look.X * Cos + Look.Z * Sin, Look.Y, Look.Z * Cos - Look.X * Sin)
				end

				-- while spectating the view is drawn over the game's camera, so report what the game had there
				local Real = Game.RealView
				if Real then
					Arguments.Camera = Real.CFrame
					Arguments.FieldOfView = Real.FieldOfView
				elseif Game.ZoomReal then
					-- the zoom narrows the field of view while the frame is drawn, the game's own is what it had
					Arguments.FieldOfView = Game.ZoomReal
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

			-- the shot watcher (Features/Combat/HitNotify.luau) keeps each impact on a player until the server answers
			if Name == "BulletImpact" and type(Arguments) == "table" and Game.ShotSent then
				pcall(Game.ShotSent, Arguments.Position)
			end

			return Encode(self, Name, Arguments, Other)
		end).Reference
	end
end
