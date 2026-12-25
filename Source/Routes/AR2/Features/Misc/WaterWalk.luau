local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local Width = 8 -- of the floor that goes under your feet
local Snap = 0.6 -- how far under it your feet may be and still step up onto it
local HeadRoom = 5 -- the height of a character: the room it takes to come up out of the water
local SettleTime = 0.6 -- standing in the water this long before you are brought up
local PutBackWithin = 4 -- seconds: a put-back this soon after walking on water is put down to it
local ListEvery = 0.25 -- seconds between looks at what the rays are to see: every water part there is, and the folders

-- Water is something you go through (tag "Water Part", Workspace.Map.Water) with a floor under it tagged "Swim
-- Surface": swimming is nothing but standing on that floor (Configs/Character moveStateSolve). Walking on water is a
-- floor of our own under your feet at the surface. The game's ground cast finds it, so you walk, sprint, jump and shoot
-- as on land. Only you have it, and it sits in Workspace.Effects, which the game's bullet, camera, interact and throw
-- casts all leave out while the ground cast does not (Libraries/Raycasting). The server does not have it: it gets your
-- real position, that much above its own floor, and may put you back for it.
return function(self)
	local Floor = nil -- the part, parented only while it is under you
	local Links = {} -- vehicle part -> the constraint that keeps it from colliding with the floor
	local Owner = nil -- the character the three below are about
	local Since = nil -- since when you have been standing under the surface
	local WalkedAt = -math.huge -- when you last stood on the water
	local Over = nil -- and how far above the floor under it that was
	local Blocked = false -- the server put you back: off until you have been on land

	local function Remove()
		if not Floor or not Floor.Parent then
			return
		end
		Floor.Parent = nil

		for _, Link in Links do
			Link:Destroy()
		end
		table.clear(Links)
	end

	local WaterParams = RaycastParams.new()
	WaterParams.FilterType = Enum.RaycastFilterType.Include

	local SolidParams = RaycastParams.new()
	SolidParams.FilterType = Enum.RaycastFilterType.Exclude
	SolidParams.RespectCanCollide = true
	SolidParams.IgnoreWater = true

	local BoatParams = OverlapParams.new()
	BoatParams.FilterType = Enum.RaycastFilterType.Include

	local ListedFor, ListedAt = nil, 0

	local function List(Character)
		if ListedFor == Character and os.clock() - ListedAt < ListEvery then
			return
		end
		ListedFor, ListedAt = Character, os.clock()

		local Include = CollectionService:GetTagged("Water Part")
		local Exclude = table.clone(Include)

		-- terrain water counts too, as in the game's own water test (Placed Explosive isWaterHit)
		table.insert(Include, workspace.Terrain)

		local Map = workspace:FindFirstChild("Map")
		local Water = Map and Map:FindFirstChild("Water")
		if Water then
			table.insert(Include, Water)
		end
		WaterParams.FilterDescendantsInstances = Include

		table.insert(Exclude, Character.Instance)
		for _, Name in { "Effects", "Characters", "Zombies", "Corpses" } do
			local Folder = workspace:FindFirstChild(Name)
			if Folder then
				table.insert(Exclude, Folder)
			end
		end
		SolidParams.FilterDescendantsInstances = Exclude
	end

	-- the height of the water's surface at Position, nil when there is none under it
	local function WaterTop(Position)
		local From = Position + Vector3.new(0, 8, 0)

		-- the water folder holds other parts than water, they are passed through (as Libraries/Throwables does)
		for _ = 1, 4 do
			local Hit = workspace:Raycast(From, Vector3.new(0, -500, 0), WaterParams)
			if not Hit then
				return nil
			end

			if Hit.Material == Enum.Material.Water or Hit.Instance:HasTag("Water Part") or Hit.Instance.Name == "Water" then
				return Hit.Position.Y
			end

			if Hit.Instance == workspace.Terrain then
				return nil
			end

			From = Vector3.new(From.X, Hit.Position.Y - 0.05, From.Z)
		end

		return nil
	end

	-- a ray that sees what a character can stand on or bump into, water and our own floor left out
	local function Solid(From, Direction)
		return workspace:Raycast(From, Direction, SolidParams)
	end

	-- where the floor goes: Sink under the surface, but never into the ground under it
	local function FloorTop(Surface, GroundY)
		local Top = Surface - States["Misc/WaterWalk/Sink"].Value
		return if GroundY then math.max(Top, GroundY + 0.1) else Top
	end

	-- the floor is not to shove a boat whose hull it passes through
	local function Unhook()
		local Vehicles = workspace:FindFirstChild("Vehicles")
		if not Vehicles then
			return
		end

		BoatParams.FilterDescendantsInstances = { Vehicles }

		for _, Part in workspace:GetPartBoundsInBox(Floor.CFrame, Floor.Size + Vector3.new(4, 4, 4), BoatParams) do
			if not Links[Part] then
				local Link = Instance.new("NoCollisionConstraint")
				Link.Part0 = Floor
				Link.Part1 = Part
				Link.Parent = Floor
				Links[Part] = Link
			end
		end
	end

	local function Place(Position, Top, Ground)
		local Effects = workspace:FindFirstChild("Effects")
		if not Effects then
			return Remove()
		end

		if not Floor then
			Floor = Instance.new("Part")
			Floor.Name = "Water" -- the game takes the footstep sound from the name (Libraries/Raycasting)
			Floor.Size = Vector3.new(Width, 1, Width)
			Floor.Anchored = true
			Floor.CanCollide = true
			Floor.CanTouch = false
			Floor.CastShadow = false
			Floor.Transparency = 1
		end

		-- the group of the floor under the water, which your character is known to collide with
		local Group = if Ground then Ground.CollisionGroup else "Default"
		if Floor.CollisionGroup ~= Group then
			Floor.CollisionGroup = Group
		end
		Floor.CFrame = CFrame.new(Position.X, Top - 0.5, Position.Z)
		Floor.Parent = Effects
		Unhook()
	end

	local function Step()
		if not States["Misc/WaterWalk/Enabled"].Value then
			Since, Blocked = nil, false
			return Remove()
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Root = Character and Character.RootPart

		if Character ~= Owner then
			Owner, Since, WalkedAt, Blocked = Character, nil, -math.huge, false
		end

		if not Root or not Root.Parent or Character.Health:Get() <= 0 then
			Since = nil
			return Remove()
		end

		if Character.Rubberbanding then
			if not Blocked and os.clock() - WalkedAt < PutBackWithin then
				Blocked = true
				local Height = if Over then string.format(" You were %.1f studs above the floor under the water.", Over) else ""
				Base.Notify(`Walk On Water: the server put you back.{Height} A higher Sink may pass. It starts again once you have stood on land.`, "info")
			end

			Since = nil
			return Remove()
		end

		-- something else has you: the game's teleport or spawn, a seat, a ladder, a vault, or fly
		if Root.Anchored or Character.Sitting or Character.Vehicle or Character.Climbing or Character.Mounting
			or Character.Dismounting or Character.Vaulting or (Game.Flying and Game.Flying())
		then
			Since, WalkedAt = nil, -math.huge
			return Remove()
		end

		-- how high the root part of a standing character is above the floor
		local Stand = Character.Humanoid.HipHeight + Root.Size.Y / 2
		local Position = Root.Position
		local Feet = Position.Y - Stand

		List(Character)
		local Hit = Solid(Position, Vector3.new(0, -500, 0))
		local Ground = Hit and Hit.Instance
		local GroundY = Hit and Hit.Position.Y
		local Grounded = GroundY ~= nil and Feet - GroundY < 0.5

		local Vehicles = workspace:FindFirstChild("Vehicles")
		if Ground and Vehicles and Ground:IsDescendantOf(Vehicles) then
			-- standing on a boat is left alone, one passing under you is not a floor
			if Grounded then
				Since = nil
				return Remove()
			end
			Ground, GroundY = nil, nil
		end

		local Surface = WaterTop(Position)

		-- dry land, or no water
		if not Surface or (GroundY and GroundY >= Surface - 0.1) then
			if Grounded then
				Blocked = false
			end
			Since = nil
			return Remove()
		end

		if Blocked then
			return Remove()
		end

		local Top = FloorTop(Surface, GroundY)

		-- a long fall ends in the water as it always does: the game plays no hard landing in water, and on a floor it would
		local Limit = Game.Configs.Globals.FallDamageStart
		if Limit and Character.MoveState == "Falling" and Character.FallingStarted - (Top + Stand) > Limit then
			Since = nil
			return Remove()
		end

		local Under = Floor ~= nil and Floor.Parent ~= nil

		if Feet < Top - 0.05 and not (Under and Feet >= Top - Snap) then
			-- under a pier, or inside something that reaches below the water: nothing is put into you
			local Rise = Top + HeadRoom - Position.Y
			if Rise > 0 and Solid(Position, Vector3.new(0, Rise, 0)) then
				Since = nil
				return Remove()
			end

			if Feet < Top - Snap then
				-- in the water: brought up once you have stood there a moment, not in the middle of a jump or a fall
				if not Grounded then
					Since = nil
					return Remove()
				end

				Since = Since or os.clock()
				if os.clock() - Since < SettleTime then
					return Remove()
				end

				local Frame = Root.CFrame + Vector3.new(0, Top + Stand + 0.05 - Position.Y, 0)
				Root.CFrame = Frame
				Character.RenderCFrame = Frame
				Root.AssemblyLinearVelocity *= Vector3.new(1, 0, 1)
				Character.FallingStarted = Frame.Position.Y
				Position, Feet = Frame.Position, Top + 0.05
			end
		end

		Since = nil

		if math.abs(Feet - Top) < Snap then
			WalkedAt, Over = os.clock(), GroundY and Top - GroundY
		end

		Place(Position, Top, Ground)
	end

	Tracker.Connection(RunService.Heartbeat:Connect(Step))

	-- whether this floor had you on the water a moment ago (Fly: that is a takeoff from your feet)
	Game.OnWater = function()
		return os.clock() - WalkedAt < 0.25
	end

	-- the height this floor would have you standing at below Position, nil where there would be none (Fly: what to set you
	-- down on)
	Game.WaterFloor = function(Position)
		if not States["Misc/WaterWalk/Enabled"].Value or Blocked or not Owner then
			return nil
		end

		List(Owner)
		local Surface = WaterTop(Position)
		local Hit = Surface and Solid(Position, Vector3.new(0, -500, 0))
		local GroundY = Hit and Hit.Position.Y

		if not Surface or (GroundY and GroundY >= Surface - 0.1) then
			return nil
		end

		return FloorTop(Surface, GroundY)
	end

	Base.OnCleanup(function()
		Game.OnWater, Game.WaterFloor = nil, nil
		Remove()
		if Floor then
			Floor:Destroy()
			Floor = nil
		end
	end)
end
