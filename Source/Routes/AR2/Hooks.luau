local Base = require("@core/Base")
local Support = require("@core/Support")
local Targeting = require("@core/Targeting")
local Hooks = require("@core/Hooks")
local Ballistics = require("@core/Ballistics")
local Motion = require("@core/Motion")
local Tracker = require("@core/Tracker")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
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
	-- Bullets.Fire picks a shot's spread from Random.new(ShotSeed * 10000): every pellet is the aim direction turned by two
	-- numbers from it (getSpreadVector), inside the cone getSpredAngle gives. The server is told the direction and the seed,
	-- so it can work out the same turn. The turn is therefore cancelled, not shrunk: before the first pellet the numbers
	-- are read off a copy of the generator, and a direction is solved which the turn carries back onto the aim. The pellets
	-- fly from that direction and BulletFired reports it (see the Encode hook at the bottom), so the bullet goes where
	-- aimed and still matches the seed. Nothing about aiming or moving is faked. With several pellets, the one nearest the
	-- middle is put on the aim and the rest keep their places around it.
	-- These are set up before the Fire hook: once Bullets.Fire is hooked its upvalues are the hook's, not the game's.
	local NoSpreadShot = nil -- only while a shot is being fired with No Spread on: { Pellets, Direction once solved }

	if Support.Upvalues then
		local AngleIndex = Hooks.FetchUpvalue(Bullets.Fire, "getSpredAngle") or 3
		local VectorIndex = Hooks.FetchUpvalue(Bullets.Fire, "getSpreadVector") or 5
		local GetSpreadAngle = debug.getupvalue(Bullets.Fire, AngleIndex)
		local GetSpreadVector = debug.getupvalue(Bullets.Fire, VectorIndex)

		-- The direction whose own turn (Offset, as seen from the direction) lands on Aim. The game turns Offset by a pitch
		-- and then a yaw, never a roll: the height of the result depends on the pitch alone, which gives the pitch, and the
		-- yaw follows. There is none within a cone's width of straight up or down, the shot is then left as it was.
		local function Solve(Aim, Offset)
			local Reach = math.sqrt(Offset.Y ^ 2 + Offset.Z ^ 2)
			if math.abs(Aim.Y) > Reach then
				return Aim
			end

			local Lean = math.atan2(Offset.Z, Offset.Y)
			local Swing = math.acos(math.clamp(Aim.Y / Reach, -1, 1))
			local Wanted = math.asin(math.clamp(Aim.Y, -1, 1))
			local Pitch = nil

			for _, Candidate in { Swing - Lean, -Swing - Lean } do
				Candidate = math.atan2(math.sin(Candidate), math.cos(Candidate))

				if math.cos(Candidate) > 0 and (not Pitch or math.abs(Candidate - Wanted) < math.abs(Pitch - Wanted)) then
					Pitch = Candidate
				end
			end

			if not Pitch then
				return Aim
			end

			local Forward = Offset.Y * math.sin(Pitch) + Offset.Z * math.cos(Pitch)
			local Yaw = math.atan2(Aim.X, Aim.Z) - math.atan2(Offset.X, Forward)

			return Vector3.new(-math.cos(Pitch) * math.sin(Yaw), math.sin(Pitch), -math.cos(Pitch) * math.cos(Yaw))
		end

		if typeof(GetSpreadVector) == "function" then
			-- swapped into Bullets.Fire alone: the other callers (other players' shots, ricochets) keep the game's own
			debug.setupvalue(Bullets.Fire, VectorIndex, function(Generator, Aim, Angle)
				local Shot = NoSpreadShot
				if not Shot then
					return GetSpreadVector(Generator, Aim, Angle)
				end

				if not Shot.Direction then
					local Copy = Generator:Clone()
					local Nearest, Offset = math.huge, nil

					for _ = 1, Shot.Pellets do
						local Turn = Copy:NextNumber(0, Angle)
						local Roll = Copy:NextNumber(-math.pi, math.pi)

						if Turn < Nearest then
							Nearest = Turn
							Offset = (CFrame.Angles(0, 0, Roll) * CFrame.Angles(Turn, 0, 0)).LookVector
						end
					end

					Shot.Direction = Solve(Aim.Unit, Offset) * Aim.Magnitude
				end

				return GetSpreadVector(Generator, Shot.Direction, Angle)
			end)
			-- runs after the hooks are taken off (Core/Hooks registered its cleanup first), so this is the game's Fire again
			Base.OnCleanup(function()
				pcall(debug.setupvalue, Bullets.Fire, VectorIndex, GetSpreadVector)
			end)
		else
			warn("[Citadelle] no spread: could not find getSpreadVector in Bullets.Fire")
		end

		-- the cone of a gun that need not be in your hands, for the ragebot's hit chance
		if typeof(GetSpreadAngle) == "function" then
			Game.Spread = function(Character, Gun)
				return GetSpreadAngle(Character, Game.Libraries.Cameras:GetCamera("Character"), Gun)
			end
			Base.OnCleanup(function()
				Game.Spread = nil
			end)
		end

		-- outside a shot it is the crosshair asking for the cone's size: it closes up, since the shot has no spread to show
		if typeof(GetSpreadAngle) == "function" then
			local Original
			Original = Hooks.new(GetSpreadAngle, function(Class, Camera, Gun, Bloom)
				if not NoSpreadShot and States["Combat/Guns/NoSpread"].Value
					and Gun and Gun.FireConfig and (Gun.FireConfig.PelletCount or 1) <= 1
				then
					return 0
				end

				return Original(Class, Camera, Gun, Bloom)
			end).Reference
		end
	end

	--// Instant hit
	-- castLocalBullet (a local of Bullets.Fire) moves the bullet in steps of 1/60s of flight. It waits on
	-- RunService.Heartbeat:Wait() and then runs as many steps as the time that wait reports, and it waits once more after
	-- the hit before doing anything with it. Its own copy of RunService is swapped for a stand-in whose Heartbeat:Wait()
	-- does not wait for a frame: it resumes the bullet as soon as Bullets.Fire is done, and says InstantSlice seconds went
	-- by. So the whole flight is run, and the hit handled, in the frame you fired in, at any range, with the same drop, the
	-- same raycasts and the same hit packet as normal. A bullet ends at its range, so the big slice costs no more than the
	-- flight is long. Resuming only after Bullets.Fire keeps the order the server expects: Fire sends "Bullet Fired" right
	-- after starting the bullet, so the hit cannot go out before it.
	-- This is set up before the Fire hook, for the same reason as no spread.
	-- Match Travel Time: run that fast, the hit packet would reach the server long before the bullet could have got there.
	-- Everything on this side is instant (the impact, the sound, the flinch), but the packet is held back until the time
	-- the bullet would really have flown. castLocalBullet builds it with Packets:Encode right before sending it, so its
	-- own copy of Packets is swapped for a stand-in whose Encode waits first (a wait before Encode, not after, so the
	-- packet's nonce is made when it is sent, in step with the others). How long: the shot's server time is its seed
	-- (workspace:GetServerTimeNow() when it was fired), the flight time is solved from where the shot started (noted by the
	-- Fire hook), where it landed, the muzzle velocity and the drop: |Landing - Origin - Gravity * T^2| = Speed * T.
	local InstantHit = false
	local InstantSlice = 10 -- seconds of flight run at once

	-- whether your bullets land the moment you fire
	local function AtOnce(): boolean
		return InstantHit and States["Combat/Guns/InstantHit"].Value
	end

	local InstantShots = {} -- ShotSeed = { Origin, Gun, Time }
	local FlightGlobals = nil

	local function NoteShot(Seed, Gun, Origin)
		if not InstantHit or type(Seed) ~= "number" or type(Gun) ~= "table" or typeof(Origin) ~= "Vector3" then
			return
		end

		local Now = os.clock()
		for Key, Shot in InstantShots do
			if Now - Shot.Time > 15 then
				InstantShots[Key] = nil
			end
		end

		InstantShots[Seed] = { Origin = Origin, Gun = Gun, Time = Now }
	end

	-- seconds the bullet of this impact would have been flying, nil when the shot is not known
	local function FlightTime(Arguments)
		local Shot = InstantShots[Arguments.ShotSeed]
		local Position = Arguments.Position

		if not Shot or not FlightGlobals or typeof(Position) ~= "Vector3" then
			return nil
		end

		local Speed = Shot.Gun.FireConfig.MuzzleVelocity * FlightGlobals.MuzzleVelocityMod
		if type(Speed) ~= "number" or Speed <= 0 then
			return nil
		end

		local Time = (Position - Shot.Origin).Magnitude / Speed
		for _ = 1, 6 do
			Time = (Position - Shot.Origin - Vector3.new(0, FlightGlobals.ProjectileGravity * Time * Time, 0)).Magnitude / Speed
		end

		return Time
	end

	--// Hitbox Expander: a hit on the enlarged box is moved onto the real head before the server is told. Done when the
	-- bullet lands, while the head is still as it was, or a few studs on when it moved in the frame since.
	local function ClampToRealHead(Arguments)
		if type(Arguments) ~= "table" or not Game.HitboxRealSizes then
			return
		end

		local Impact, Position = Arguments.RelativeImpact, Arguments.Position
		if typeof(Impact) ~= "Vector3" or typeof(Position) ~= "Vector3" then
			return
		end

		for Head, Real in Game.HitboxRealSizes do
			local Local = Head.CFrame:PointToObjectSpace(Position)

			-- the point first: this runs over every enlarged head for every pellet, and only the one it was taken on needs
			-- its size looked up
			if (Local - Impact).Magnitude >= 0.05 then
				continue
			end

			local Half = Head.Size / 2

			if math.abs(Local.X) <= Half.X + 3 and math.abs(Local.Y) <= Half.Y + 3 and math.abs(Local.Z) <= Half.Z + 3 then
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
				return
			end
		end
	end

	if Support.Upvalues then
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
						-- read on each wait, so turning it off mid-flight lets that bullet finish normally
						if not AtOnce() then
							return Heartbeat:Wait()
						end

						task.defer(coroutine.running())
						coroutine.yield()

						return InstantSlice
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

			-- the whole flight runs inside one frame, so the game's bullet streak is made and removed without ever being drawn:
			-- making it (two beams and four attachments for every pellet), moving it along every step and destroying it again
			-- is work for nothing. It is not left out, though: castLocalBullet only lets a bullet that has a streak ricochet,
			-- so it is handed this empty stand-in, which the other two then leave alone
			local NoStreak = table.freeze({})

			-- swaps one of castLocalBullet's own functions (only its copy changes) for Make(the game's)
			local function Replace(Name, Make): boolean
				local Index = Hooks.FetchUpvalue(CastLocalBullet, Name)
				if not Index then
					return false
				end

				local Original = debug.getupvalue(CastLocalBullet, Index)
				debug.setupvalue(CastLocalBullet, Index, Make(Original))
				Base.OnCleanup(function()
					pcall(debug.setupvalue, CastLocalBullet, Index, Original)
				end)
				return true
			end

			local Moves = Replace("updateTracer", function(UpdateTracer)
				return function(Tracer, ...)
					if Tracer ~= NoStreak and not AtOnce() then
						return UpdateTracer(Tracer, ...)
					end
				end
			end)

			-- the stand-in is only handed out once both of those that would be given it know it
			local Removes = Moves and Replace("destroyTracer", function(DestroyTracer)
				return function(Tracer)
					if Tracer ~= NoStreak then
						return DestroyTracer(Tracer)
					end
				end
			end)

			if Removes then
				Replace("getTracer", function(GetTracer)
					return function(...)
						if AtOnce() then
							return NoStreak
						end

						return GetTracer(...)
					end
				end)
			end

			local RealPackets = Game.Libraries.Packets
			local PacketsIndex

			for Index, Value in debug.getupvalues(CastLocalBullet) do
				if rawequal(Value, RealPackets) then
					PacketsIndex = Index
				elseif type(Value) == "table" and FlightGlobals == nil then
					local Ok, Has = pcall(function()
						return Value.MuzzleVelocityMod ~= nil and Value.ProjectileGravity ~= nil
					end)

					if Ok and Has then
						FlightGlobals = Value
					end
				end
			end

			if PacketsIndex and FlightGlobals then
				local PacketStandIn = setmetatable({
					Encode = function(_, Name, Arguments, ...)
						-- before the wait: by the time it is over the head has moved on
						if Name == "BulletImpact" then
							ClampToRealHead(Arguments)
						end

						if Name == "BulletImpact" and type(Arguments) == "table"
							and States["Combat/Guns/InstantHit"].Value and States["Combat/Guns/InstantDelay"].Value
						then
							local Ok, Flight = pcall(FlightTime, Arguments)
							local Seed = Arguments.ShotSeed

							if Ok and Flight and type(Seed) == "number" then
								-- capped, a shot at the far end of a long range is several seconds
								local Share = States["Combat/Guns/InstantDelay/Share"].Value / 100
								local Wait = math.min(Flight * Share - (workspace:GetServerTimeNow() - Seed), 12)
								if Wait > 0.005 then
									task.wait(Wait)
								end
							end
						end

						return RealPackets:Encode(Name, Arguments, ...)
					end,
				}, {
					__index = RealPackets,
				})

				debug.setupvalue(CastLocalBullet, PacketsIndex, PacketStandIn)
				Base.OnCleanup(function()
					pcall(debug.setupvalue, CastLocalBullet, PacketsIndex, RealPackets)
				end)
			else
				warn("[Citadelle] instant hit: could not hold back hits to match travel time (Packets or Globals not found in castLocalBullet)")
			end
		else
			warn("[Citadelle] instant hit: could not find castLocalBullet's RunService in Bullets.Fire")
		end

	end

	-- camera aim leads its target the same way silent aim does, and lands the same: with instant hit the bullet is there
	-- at once, so neither leads
	Game.InstantHitActive = AtOnce

	Base.OnCleanup(function()
		Game.InstantHitActive = nil
	end)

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
	local Walled = {} -- walls of shots still in flight: they carry the tag, and still count as walls for the next shot
	Game.Walled = Walled

	local function Release(Parts)
		for _, Part in Parts do
			if not TagCount[Part] then
				continue -- unloaded meanwhile
			end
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

	local function ReleaseWalls(Parts)
		for _, Part in Parts do
			if Walled[Part] then
				Walled[Part] -= 1
				if Walled[Part] <= 0 then
					Walled[Part] = nil
				end
			end
		end
		Release(Parts)
	end

	-- Aimed, when given, is where silent aim sends the shot: ahead of a moving target, where nobody stands yet
	local function Wallbang(Class, Gun, Origin, Direction, Aimed)
		local Globals = Game.Configs.Globals
		local Velocity = Direction.Unit * Game.MuzzleSpeed(Gun)
		local Gravity = Vector3.new(0, Globals.ProjectileGravity, 0)
		local MaxDistance = Globals.ShotMaxDistance or 3000
		local MaxWalls = States["Combat/Guns/Wallbang/Max"].Value

		local Near = FarthestTarget(Class, Origin, Velocity, Gravity)
		if Aimed then
			Near = math.max(Near or 0, (Aimed - Origin).Magnitude / math.max(Velocity.Magnitude, 1))
		end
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

			-- the step that passes the aimed point ends there: walls past it are none of this shot's business
			local Arrives = false
			local Along = To - From
			if Aimed and Along.Magnitude > 0 then
				local Part = math.clamp((Aimed - From):Dot(Along) / Along:Dot(Along), 0, 1)
				local Closest = From + Along * Part
				if Part < 1 and (Aimed - Closest).Magnitude < 3 then
					To, Arrives = Closest, true
				end
			end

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

				-- parts the bullet already passes through are left as they are, and it breaks windows by itself
				if Walled[Part] or (not Raycasting.bulletCastLightFilter(Part, true) and not Game.IsWindow(Part)) then
					if #Walls >= MaxWalls then
						return
					end
					table.insert(Walls, Part)
				end

				Params:AddToFilter(Part)
			end

			From = To
			Reached = Reached or Arrives
		end

		if not Reached or #Walls == 0 then
			return
		end

		for _, Part in Walls do
			Walled[Part] = (Walled[Part] or 0) + 1
			TagCount[Part] = (TagCount[Part] or 0) + 1
			if TagCount[Part] == 1 then
				CollectionService:AddTag(Part, PenetrateTag)
			end
		end

		-- the bullet lands after its flight time, or at once with instant hit
		task.delay(Time + 0.5, ReleaseWalls, Walls)
	end

	--// Shooting from a vehicle
	-- The game's casts skip only your own character, so from a seat your own vehicle is in the way of all of them: the
	-- aim (Reticle.GetWorldCastInfo, a camera behind the car looks straight at it), the start of the shot, which is
	-- pulled in to the first thing between your head and the muzzle, and the bullet itself. The aim and start are worked
	-- out before the shot is fired, so this cannot wait for one: for as long as you sit, the vehicle's parts carry the
	-- "Bullets Penetrate" tag. The tag is not sent to the server. Our own sight checks are told to skip it too.
	local Seat, SeatParts, SeatCheckedAt = nil, {}, 0

	local function Sitting(): Instance?
		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Vehicle = Character and Character.Vehicle

		return if typeof(Vehicle) == "Instance" and Vehicle.Parent then Vehicle else nil
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local Vehicle = Sitting()

		if Vehicle ~= Seat then
			Release(SeatParts)
			Seat, SeatParts, SeatCheckedAt = Vehicle, {}, -math.huge
			Targeting.Vehicle = Vehicle
		end

		-- looked over again now and then for parts that arrived late. Tagged ones count as passed through already, so
		-- only new ones are taken
		if not Vehicle or os.clock() - SeatCheckedAt < 1 then
			return
		end
		SeatCheckedAt = os.clock()

		for _, Part in Vehicle:GetDescendants() do
			-- counted means it carries the tag already, which spares asking the engine about every part each second
			if not TagCount[Part] and Part:IsA("BasePart") and not Raycasting.bulletCastLightFilter(Part, true) then
				table.insert(SeatParts, Part)
				TagCount[Part] = (TagCount[Part] or 0) + 1
				CollectionService:AddTag(Part, PenetrateTag)
			end
		end
	end))

	Base.OnCleanup(function()
		Targeting.Vehicle = nil
	end)

	-- silent aim: moves Arguments[5] (the aim direction) onto the target
	local Hopeless, HopelessAt = nil, 0 -- the target the last search found no way to, and when
	local HopelessFor = 0.3 -- seconds it is not searched again, a search that finds nothing is the dearest one

	local function Redirect(Arguments)
		-- Arguments[1] is your Character: Zooming is the scope, AimingInput the aim button (Cameras/Character.lua)
		local Character = Arguments[1]

		-- the ragebot picks its own target (Features/Combat/Ragebot.luau) and every shot goes to it: no aim key, no chance
		-- roll, no minimum range
		local Rage = States["Combat/Rage/Enabled"].Value and Game.Rage

		if not Rage then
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
		end

		-- Spot: the point on the part the ragebot found open, the middle of the part for silent aim
		local Target, Part, Spot
		if Rage then
			-- the answer the fire loop has just asked for will do: searching again in the same frame made shots hitch
			Target, Part, Spot = Rage.Select()
		else
			Target, Part = Game.GetTarget(true)
		end

		if not Target or not Part then
			return
		end

		local Origin = Arguments[4]
		local Goal = Spot or Part.Position

		-- closer than Minimum Range the shot is left where you aimed it
		if not Rage and (Goal - Origin).Magnitude < States["Combat/Shots/MinRange"].Value then
			return
		end
		-- the bullet is not instant: it takes time to arrive, drops under gravity and the target keeps moving,
		-- so aim where the target will be and above it by how far the bullet will have dropped
		-- the ragebot always does both, whatever silent aim is set to
		local Predict = Rage or States["Combat/Silent/Prediction"].Value
		local Drop = Rage or States["Combat/Silent/Drop"].Value
		local Globals = Game.Configs.Globals
		local Speed = Game.MuzzleSpeed(Arguments[3])

		-- with instant hit the bullet lands as it is fired, so the target has no time to move
		local Instant = AtOnce()
		local Lead = if Predict and not Instant then Game.GetLead(Target, type(Arguments[1]) == "table" and Arguments[1].Instance or nil) else nil

		-- Manipulation (Game.Manipulate): when the shot cannot get through from here, it is aimed at a point it can get to,
		-- and started from another place when it has to be
		-- The ragebot's choice was made from your head. When the muzzle is behind something your head sees past, the shot
		-- starts at your head: it never goes through anything.
		local Open = false
		if Rage and type(Character) == "table" and Character.Instance then
			local Head = Character.Instance:FindFirstChild("Head")
			if Game.Arrives(Origin, Goal, Lead, Speed, 0) then
				Open = true
			elseif Head and Game.Arrives(Head.Position, Goal, Lead, Speed, 0) then
				Origin, Arguments[4] = Head.Position, Head.Position
				Open = true
			end
		end

		if not Open and States["Combat/Guns/Manipulation"].Value and type(Character) == "table" and Character.Instance
			and not (Hopeless == Target and os.clock() - HopelessAt < HopelessFor)
		then
			local Ok, From, Aim = pcall(function()
				local Head = Character.Instance:FindFirstChild("Head")
				if not Head then
					return nil
				end

				local Names = if Rage then Rage.Names() else Game.AimNames
				-- the ragebot never goes through anything, whatever Wallbang is set to
				local Walls = if States["Combat/Guns/Wallbang"].Value and not Rage then States["Combat/Guns/Wallbang/Max"].Value else 0

				return Game.ManipulateShot(Origin, Head.Position, Game.PartsOf(Target, Part, Names), Lead, Speed, Walls)
			end)

			if not Ok then
				warn("[Citadelle] manipulation:", From)
			elseif From then
				Origin, Arguments[4] = From, From
				Goal = Aim
			else
				Hopeless, HopelessAt = Target, os.clock()
			end
		end

		local Direction = (Goal - Origin).Unit
		local Aimed = Goal

		if Predict or Drop then
			local Gravity = if Drop then Vector3.new(0, Globals.ProjectileGravity, 0) else Vector3.zero

			local Solved, Time, Point = Ballistics.Solve(Origin, Goal, Lead, Speed, Gravity)
			if Solved then
				-- Point is where the barrel points, held above the target by what the bullet will drop on the way
				Direction, Aimed = Solved, Point + Gravity * Time ^ 2
			end
		end

		Arguments[5] = Direction
		return Aimed
	end

	do --@ target motion, measured every frame so a target's speed is already known when a shot is fired
		local Folders = { "Characters", "Zombies" }

		-- Only while something reads it (silent aim, aim assist, grenade aim), and zombies only when they can be targets:
		-- there can be hundreds of them, and this runs every frame.
		Tracker.Connection(RunService.Heartbeat:Connect(function()
			local Bind = States["Combat/Silent/Enabled"].Keybind

			if not (States["Combat/Silent/Enabled"].Value or (Bind and Bind.Key) or States["Combat/Aim/Enabled"].Value
				or States["Combat/Aim/PredictionPoint"].Value
				or States["Combat/Grenades/ThrowAim"].Value or States["Combat/Rage/Enabled"].Value)
			then
				return
			end

			local Checks = States["Combat/Selection/Checks"].Value
			local Zombies = type(Checks) == "table" and Checks["Include Zombies"]
			-- hundreds of zombies: the ones past targeting range are never aimed at
			local Range = States["Combat/Selection/Distance"].Value + 50
			local Eye = workspace.CurrentCamera.CFrame.Position

			for _, Name in Folders do
				if Name == "Zombies" and not Zombies then
					continue
				end

				local Folder = workspace:FindFirstChild(Name)

				if Folder then
					for _, Model in Folder:GetChildren() do
						local Root = Model:FindFirstChild("HumanoidRootPart")
						local Position = Root and Root.Position
						local Away = Position and (Position - Eye).Magnitude
						if Away and (Name ~= "Zombies" or Away < Range) then
							Motion.Record(Model, Position, if Away > 500 then 0.5 else nil)
						end
					end
				end
			end
		end))
	end

	--// Loading who you shoot at
	-- The game builds the map only around its camera (Libraries/World, in chunks of 250 studs), and past its detail range
	-- a character is hidden and its animation put to sleep, so its body does not even take the pose others see. For a
	-- while after you shoot at someone far off, the chunks around them are kept along with the ones around you, and their
	-- character is drawn and animated as if it were near. Both are the game's own loading and nothing is sent: how often
	-- the server tells you where they are is its own rule.
	local NoteVictim
	do
		local World = Game.Libraries.World
		local Kept = {} -- character model -> os.clock() until which it is kept
		local Most = 3 -- at once: every one is another piece of the map to build
		local AimedWithin = math.rad(3)
		local Folders = { "Characters", "Zombies" }

		-- who a shot along Direction is meant for: the far body nearest to it, seen from above. Height is let through more
		-- widely, as the shot is aimed above a far target to make up for the drop
		local function Victim(Class, Origin, Direction)
			local Heading = Vector3.new(Direction.X, 0, Direction.Z)
			if Heading.Magnitude < 1e-3 then
				return nil
			end
			Heading = Heading.Unit

			local Far = World:GetDistance("ElementDetail")
			local Best, BestAngle = nil, AimedWithin

			for _, Name in Folders do
				local Folder = workspace:FindFirstChild(Name)

				for _, Model in (if Folder then Folder:GetChildren() else {}) do
					local Root = Model ~= Class.Instance and Model:FindFirstChild("HumanoidRootPart")
					if not Root then
						continue
					end

					local Offset = Root.Position - Origin
					local Flat = Vector3.new(Offset.X, 0, Offset.Z)
					-- someone near standing in the way is who the shot is for, not whoever is far behind them
					if Offset.Magnitude < Far then
						local Along = Offset:Dot(Direction.Unit)
						if Along > 0 and (Offset - Direction.Unit * Along).Magnitude < 4 then
							return nil
						end
						continue
					end
					if Flat.Magnitude < 1e-3 then
						continue
					end

					local Angle = math.acos(math.clamp(Heading:Dot(Flat.Unit), -1, 1))
					local Height = math.abs(math.asin(math.clamp(Offset.Unit.Y, -1, 1)) - math.asin(math.clamp(Direction.Unit.Y, -1, 1)))

					if Angle < BestAngle and Height < math.rad(10) then
						Best, BestAngle = Model, Angle
					end
				end
			end

			return Best
		end

		-- the game asks for the map once a second, this is just sooner
		local function Refresh()
			pcall(World.Set, World, workspace.CurrentCamera.CFrame.Position, "Camera", 1)
		end

		local function Keep(Class, Gun, Origin, Direction)
			if not States["Combat/Guns/LoadTargets"].Value or type(Class) ~= "table"
				or typeof(Origin) ~= "Vector3" or typeof(Direction) ~= "Vector3"
			then
				return
			end

			local Model = Victim(Class, Origin, Direction)
			if not Model then
				return
			end

			local Fresh = Kept[Model] == nil
			Kept[Model] = os.clock() + States["Combat/Guns/LoadTargets/Time"].Value

			if not Fresh then
				return
			end

			local Count, Oldest = 0, nil
			for Other, Until in Kept do
				Count += 1
				if not Oldest or Until < Kept[Oldest] then
					Oldest = Other
				end
			end
			if Count > Most then
				Kept[Oldest] = nil
			end

			Refresh()
		end

		-- called for every shot: a failure here must not get in the shot's way
		NoteVictim = function(...)
			local Ok, Error = pcall(Keep, ...)
			if not Ok then
				warn("[Citadelle] load far target:", Error)
			end
		end

		Tracker.Connection(RunService.Heartbeat:Connect(function()
			for Model, Until in Kept do
				if os.clock() > Until or not Model.Parent or not States["Combat/Guns/LoadTargets"].Value then
					Kept[Model] = nil
				end
			end
		end))

		-- the loader takes the chunks it keeps from this one function (getChunkNames), asked with a radius around its
		-- centre. The chunks around each kept body are added to the answer, so nothing around you is dropped for them
		if Support.Upvalues and Support.Hooks then
			local Index = Hooks.FetchUpvalue(World.GetNearChunkNames, "getChunkNames") or 1
			local Chunks

			Chunks = Hooks.new(debug.getupvalue(World.GetNearChunkNames, Index), function(Position, Radius, Size)
				local Names = Chunks(Position, Radius, Size)

				if Size ~= nil or type(Names) ~= "table" or next(Kept) == nil then
					return Names
				end

				local Have = {}
				for _, Name in Names do
					Have[Name] = true
				end

				for Model in Kept do
					local Root = Model:FindFirstChild("HumanoidRootPart")

					for _, Name in (if Root then Chunks(Root.Position, 1) else {}) do
						if not Have[Name] then
							Have[Name] = true
							table.insert(Names, Name)
						end
					end
				end

				return Names
			end).Reference
		end

		-- the animators ask this whether a body is too far to be worth drawing and moving
		local Settings = Game.Configs.Animators
		local CanSleep = Settings.canSleep

		local function SetCanSleep(Value)
			local Frozen = table.isfrozen(Settings)
			if Frozen and not Support.Readonly then
				return
			end
			if Frozen then
				setreadonly(Settings, false)
			end
			Settings.canSleep = Value
			if Frozen then
				setreadonly(Settings, true)
			end
		end

		SetCanSleep(function(Type, Model, ...)
			if Kept[Model] then
				return false, 0, true
			end

			return CanSleep(Type, Model, ...)
		end)

		Base.OnCleanup(function()
			table.clear(Kept)
			SetCanSleep(CanSleep)
		end)
	end

	do --@ silent aim and always suppressed, both change what the game is given for one shot
		local Fire

		Fire = Hooks.new(Bullets.Fire, function(self, ...)
			local Rage = States["Combat/Rage/Enabled"].Value
			local Silent = States["Combat/Silent/Enabled"].Value or Rage
			local Suppress = States["Combat/Guns/Suppressed"].Value
			local Penetrate = States["Combat/Guns/Wallbang"].Value
			local _, _, Gun = ...

			NoSpreadShot = if States["Combat/Guns/NoSpread"].Value and type(Gun) == "table" and Gun.FireConfig
				then { Pellets = math.max(Gun.FireConfig.PelletCount or 1, 1) }
				else nil

			if not Silent and not Suppress and not Penetrate then
				local Seed = Fire(self, ...)
				NoSpreadShot = nil

				local Class, _, _, Origin, Direction = ...
				NoteShot(Seed, Gun, Origin)
				NoteVictim(Class, Gun, Origin, Direction)

				return Seed
			end

			local Arguments = table.pack(...)

			local Aimed = nil
			if Silent then
				Aimed = Redirect(Arguments)
			end

			-- after silent aim, so the path traced is the one the bullet will take
			if Penetrate and type(Arguments[1]) == "table" and type(Arguments[3]) == "table"
				and typeof(Arguments[4]) == "Vector3" and typeof(Arguments[5]) == "Vector3"
			then
				local Ok, Error = pcall(Wallbang, Arguments[1], Arguments[3], Arguments[4], Arguments[5], Aimed)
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
			NoSpreadShot = nil

			if Results[1] then
				NoteShot(Results[2], Arguments[3], Arguments[4])
				NoteVictim(Arguments[1], Arguments[3], Arguments[4], Arguments[5])
			end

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
			if (States["Combat/Guns/AlwaysHead"].Value or (States["Combat/Rage/Enabled"].Value and States["Combat/Rage/Head"].Value))
				and type(Whitelist) == "table"
			then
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
		-- these actions are only touched on your own character's animator, everyone else's play as the game has them
		local function IsOwn(Animator)
			local Current = Game.Classes.Players.get()
			local Character = Current and Current.Character
			return Character ~= nil and Character.Animator == Animator
		end

		-- action name -> the flag that stops it. Stagger and Fall Impact are what the game reads back (it looks for the
		-- animation playing) to zero your speed and refuse jumping and shooting, so not playing them is not being
		-- stunned. Flinch is the jolt of your body and arms when you are hit.
		local Blocked = {
			Stagger = "Misc/Actions/NoStagger",
			["Fall Impact"] = "Misc/Actions/NoFallStun",
			Flinch = "Misc/Actions/NoFlinch",
		}

		RunAction = Hooks.new(Animators.RunAction, function(self, Action, ...)
			local Flag = Blocked[Action]
			if Flag and States[Flag].Value and IsOwn(self) then
				return
			end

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

			-- a reload of a gun that stays in your inventory (Features/Combat/Guns.luau): nothing is animated, the callback
			-- is followed up there
			if Action == "Play Firearm Reload" and Game.CaptureReload then
				local Info, Callback = select(2, ...)

				if type(Callback) == "function" then
					Game.CaptureReload(Info, Callback)
					return
				end
			end

			if Action == "Stop Firearm Reload" and Game.StopSilentReload and IsOwn(self) then
				Game.StopSilentReload()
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
			if Name == "StateReport" and type(Arguments) == "table" then
				-- Spin Bot: the look direction is what the server and other players take the facing from (see Movement.luau)
				local Spin = Game.SpinReport and Game.SpinReport()
				local Look = Arguments.LookDirection
				if Spin and typeof(Look) == "Vector3" then
					local Cos, Sin = math.cos(Spin), math.sin(Spin)
					Arguments.LookDirection = Vector3.new(Look.X * Cos + Look.Z * Sin, Look.Y, Look.Z * Cos - Look.X * Sin)
				end

				-- Aim While Sprinting keeps RunningInput off so the zoom stays, the speed is still a sprint's
				if Game.SprintReport and Game.SprintReport() then
					Arguments.RunningInput = true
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

			-- No Spread: report the direction the pellets were flown from, not the one aimed along (see the top of the file)
			if Name == "BulletFired" and type(Arguments) == "table" and NoSpreadShot and NoSpreadShot.Direction then
				Arguments.Direction = NoSpreadShot.Direction
			end

			-- A shot on a head the hitbox expander enlarged is reported relative to that head, so the point it lands on can
			-- be well outside the real head. The head it hit is the enlarged one whose box holds Position. The impact is
			-- pulled into the real head's size and the direction re-aimed from the reported origin to that point, so the
			-- packet reads as an ordinary shot that hit the real head.
			if Name == "BulletImpact" then
				ClampToRealHead(Arguments)
			end

			-- the shot watcher (Features/Combat/HitNotify.luau) keeps each impact on a player until the server answers
			if Name == "BulletImpact" and type(Arguments) == "table" and Game.ShotSent then
				pcall(Game.ShotSent, Arguments.Position)
			end

			return Encode(self, Name, Arguments, Other)
		end).Reference
	end
end
