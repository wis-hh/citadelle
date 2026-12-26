local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Support = require("@core/Support")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local Targeting = require("@core/Targeting")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local Materials = {
	Neon = Enum.Material.Neon,
	Glass = Enum.Material.Glass,
	Flat = Enum.Material.SmoothPlastic,
}

-- How a shot finds what it hit (Libraries/Bullets.lua bulletRaycast and Libraries/Raycasting.lua):
-- 1. Raycasting:BulletCastLight casts each bullet step with the default collision group, ignoring the Effects folder
--    and your own character. It skips any part that is fully transparent (Transparency 1) and not CanCollide, and
--    parts tagged "Bullets Penetrate" or "World Mesh". Everything else in workspace.Characters and workspace.Zombies
--    can be hit.
-- 2. When that part belongs to a character or zombie, the same ray is cast again against only the Head, UpperTorso and
--    LowerTorso of that model, and the first of those three it touches becomes the hit part.
-- 3. The hit is sent as a BulletImpact: the hit part itself, plus the ray origin, direction and impact point in that
--    part's own space (part.CFrame:PointToObjectSpace).
-- So the hit has to be on a real body part of the model, one that the server also knows. A new invisible part would be
-- unknown to the server (it would arrive as nil) and the second cast would not consider it. Instead the real Head is
-- made bigger on this side only: the first cast touches its enlarged box, the second cast (head first) picks it
-- again, and the packet names the real Head with a CFrame that has not moved, because resizing keeps the centre.
--
-- The character animator watches for exactly this (Abstracts/Animators/Character.lua): when it binds a character it
-- stores the Size.Magnitude of every body part in a table, and a once a second stepper compares them. A change sends
-- "Get Binocular State" to the server and marks every later packet (Packets:Note(8)). That table is an upvalue of the
-- stepper's action, and the stepper sits in the animator's maid, so it is found there and the head's stored magnitude
-- is moved together with the size, in the same step, and put back when the head is restored. Zombies have no such check.
return function(self)
	local Animators = Game.Classes.Animators

	local Tracked = {} -- model -> "Player" or "Zombie", kept by the same folder signals the game's animators use
	local Expanded = {} -- model -> what the head looked like before
	local Baselines = setmetatable({}, { __mode = "k" }) -- model -> the animator's table of body part sizes
	local Warned = false

	-- the real size of every enlarged head, for anything else that needs to know where the real head ends
	local RealSizes = setmetatable({}, { __mode = "k" })
	Game.HitboxRealSizes = RealSizes

	-- the size table of a character's animator: nil while the animator is still binding, false if it is not there
	local function FindBaseline(Model, Head)
		local Known = Baselines[Model]
		if Known ~= nil then
			return Known
		end

		local Animator = Animators.find(Model)
		local Maid = Animator and rawget(Animator, "Maid")
		local Items = Maid and rawget(Maid, "Items")

		if type(Items) ~= "table" then
			return nil
		end

		for _, Item in Items do
			local Action = type(Item) == "table" and rawget(Item, "Action")

			if type(Action) == "function" then
				for _, Value in Support.GetUpvalues(Action) do
					if type(Value) == "table" and type(rawget(Value, Head)) == "number" then
						Baselines[Model] = Value
						return Value
					end
				end
			end
		end

		Baselines[Model] = false
		return false
	end

	local function Restore(Model)
		local Record = Expanded[Model]
		if not Record then
			return
		end

		Expanded[Model] = nil

		local Head = Record.Head
		RealSizes[Head] = nil

		if Record.Visual then
			Record.Visual:Destroy()
		end

		pcall(function()
			-- the stored magnitude and the size go back together, so the animator never sees them disagree
			if Record.Baseline then
				Record.Baseline[Head] = Record.BaselineValue
			end

			Head.Size = Record.Size
			Head.CanCollide = Record.CanCollide
			Head.Massless = Record.Massless
			Head.LocalTransparencyModifier = Record.LocalTransparency

			if Record.Mesh then
				Record.Mesh.Scale = Record.MeshScale
			end
		end)
	end

	local function UpdateVisual(Record, Size)
		local Toggle = States["Combat/Hitbox/Enabled"]

		if not States["Combat/Hitbox/Visualize"].Value then
			if Record.Visual then
				Record.Visual:Destroy()
				Record.Visual = nil
			end

			return
		end

		local Box = Record.Visual

		-- a box of its own that follows the head, CanQuery off so that no raycast (bullets included) ever touches it
		if not Box or not Box.Parent then
			Box = Instance.new("Part")
			Box.Name = "Hitbox"
			Box.Anchored = false
			Box.CanCollide = false
			Box.CanQuery = false
			Box.CanTouch = false
			Box.Massless = true
			Box.CastShadow = false
			Box.CFrame = Record.Head.CFrame
			Box.Size = Size

			local Weld = Instance.new("WeldConstraint")
			Weld.Part0 = Box
			Weld.Part1 = Record.Head
			Weld.Parent = Box

			Box.Parent = Record.Head
			Record.Visual = Box
		end

		local Material = Materials[States["Combat/Hitbox/Material"].Value] or Enum.Material.Glass
		local Color, Alpha = Toggle.Color.Value, Toggle.Color.Alpha

		if Box.Size ~= Size then
			Box.Size = Size
		end
		if Box.Material ~= Material then
			Box.Material = Material
		end
		if Box.Color ~= Color then
			Box.Color = Color
		end
		if Box.Transparency ~= Alpha then
			Box.Transparency = Alpha
		end
	end

	local function Expand(Model, Head, Edge, Baseline)
		local Record = Expanded[Model]

		if Record and Record.Head ~= Head then
			Restore(Model)
			Record = nil
		end

		if not Record then
			local Mesh = Head:FindFirstChildOfClass("SpecialMesh")

			Record = {
				Head = Head,
				Size = Head.Size,
				CanCollide = Head.CanCollide,
				Massless = Head.Massless,
				LocalTransparency = Head.LocalTransparencyModifier,
				Mesh = Mesh,
				MeshScale = Mesh and Mesh.Scale,
				Baseline = Baseline or nil,
				BaselineValue = Baseline and Baseline[Head],
			}

			Expanded[Model] = Record
			RealSizes[Head] = Record.Size
		end

		local Real = Record.Size
		local Size = Vector3.new(math.max(Edge, Real.X), math.max(Edge, Real.Y), math.max(Edge, Real.Z))

		if Head.Size ~= Size then
			if Record.Baseline then
				Record.Baseline[Head] = Size.Magnitude
			end

			Head.Size = Size
		end

		-- not CanCollide so that the big box does not push you around, while staying hittable: bullets only skip
		-- parts that are both not CanCollide and fully transparent, and the head's own Transparency is left alone
		if Head.CanCollide then
			Head.CanCollide = false
		end
		if not Head.Massless then
			Head.Massless = true
		end

		-- the head keeps looking like itself. A SpecialMesh of a basic type is drawn at part size times Scale, so its
		-- scale shrinks by as much as the part grew. A file mesh is drawn at its own size whatever the part is. A
		-- MeshPart grows with the part, so it is hidden while it is enlarged.
		if Record.Mesh then
			if Record.Mesh.MeshType ~= Enum.MeshType.FileMesh then
				local Scale = Record.MeshScale * Real / Size
				if Record.Mesh.Scale ~= Scale then
					Record.Mesh.Scale = Scale
				end
			end
		elseif Head:IsA("MeshPart") and Head.LocalTransparencyModifier ~= 1 then
			Head.LocalTransparencyModifier = 1
		end

		UpdateVisual(Record, Size)
	end

	-- the head to enlarge, or nothing when this model should be left alone right now
	local function Wanted(Model, Kind, Targets, Origin, Range, Edge)
		-- a kind that is not a target is not looked into, there can be hundreds of zombies
		if Kind == "Zombie" then
			if not Targets.Zombies then
				return nil
			end
		elseif Model == LocalPlayer.Character then
			return nil
		end

		local Head = Model:FindFirstChild("Head")

		if not Head or not Head:IsA("BasePart") or Head.Transparency >= 1 then
			return nil
		end

		local Real = Expanded[Model] and Expanded[Model].Size or Head.Size
		if Edge <= math.max(Real.X, Real.Y, Real.Z) then
			return nil
		end

		if (Head.Position - Origin).Magnitude > Range then
			return nil
		end

		if Kind == "Zombie" then
			return Targets.Zombies and Head or nil
		end

		if Model == LocalPlayer.Character then
			return nil
		end

		local Humanoid = Model:FindFirstChildOfClass("Humanoid")
		if Humanoid and Humanoid.Health <= 0 then
			return nil
		end

		if Targeting.IsSpared(nil, Model) then
			return nil
		end

		local Ok, Squad = pcall(Game.Interface.PlayerList.IsSquadCharacter, Game.Interface.PlayerList, Model)
		if Ok and Squad then
			return Targets.Teammates and Head or nil
		end

		return Targets.Players and Head or nil
	end

	local function Update()
		local Edge = States["Combat/Hitbox/Multiplier"].Value

		if not States["Combat/Hitbox/Enabled"].Value or Edge <= 0 then
			for Model in Expanded do
				Restore(Model)
			end

			return
		end

		local Targets = States["Combat/Hitbox/Targets"].Value
		local Range = States["Combat/Hitbox/Range"].Value
		local Root = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Root then Root.Position else workspace.CurrentCamera.CFrame.Position

		for Model, Kind in Tracked do
			local Head = Wanted(Model, Kind, Targets, Origin, Range, Edge)
			local Baseline = nil

			-- a player's head is only touched once its animator has bound and its size table was found
			if Head and Kind == "Player" then
				Baseline = FindBaseline(Model, Head)

				if Baseline == false and not Warned then
					Warned = true
					warn("[Citadelle] hitbox expander: could not find the body part size check, players are left alone")
				end

				if not Baseline then
					Head = nil
				end
			end

			if Head then
				Expand(Model, Head, Edge, Baseline)
			elseif Expanded[Model] then
				Restore(Model)
			end
		end
	end

	local function Watch(Folder, Kind)
		local function Add(Model)
			if Model:IsA("Model") then
				Tracked[Model] = Kind
			end
		end

		-- a model leaving the folder has died or despawned (players become a corpse elsewhere), so it is put back at once
		Tracker.Connection(Folder.ChildAdded:Connect(Add))
		Tracker.Connection(Folder.ChildRemoved:Connect(function(Model)
			Tracked[Model] = nil
			Baselines[Model] = nil
			Restore(Model)
		end))

		for _, Model in Folder:GetChildren() do
			Add(Model)
		end
	end

	-- The box is drawn around a head Multiplier studs wide, so with the camera inside it (someone walking into you, spectating
	-- them, the free camera) the whole screen is filled with its color and the world turns one bright color. It is hidden for as
	-- long as the camera is within it, every frame right before drawing (the box is made again with its color by the update).
	Tracker.Connection(RunService.RenderStepped:Connect(function()
		local Camera = workspace.CurrentCamera
		if not Camera then
			return
		end

		local Position = Camera.CFrame.Position
		local Alpha = States["Combat/Hitbox/Enabled"].Color.Alpha

		for _, Record in Expanded do
			local Box = Record.Visual

			if Box and Box.Parent then
				local Local = Box.CFrame:PointToObjectSpace(Position)
				local Half = Box.Size / 2 + Vector3.new(2, 2, 2)
				local Inside = math.abs(Local.X) <= Half.X and math.abs(Local.Y) <= Half.Y and math.abs(Local.Z) <= Half.Z
				local Wanted = if Inside then 1 else Alpha

				if Box.Transparency ~= Wanted then
					Box.Transparency = Wanted
				end
			end
		end
	end))

	Tracker.NewThread(function()
		Watch(workspace:WaitForChild("Characters"), "Player")
		Watch(workspace:WaitForChild("Zombies"), "Zombie")

		while true do
			task.wait(math.max(States["Combat/Hitbox/Rate"].Value, 0) / 1000)

			local Ok, Error = pcall(Update)
			if not Ok then
				warn("[Citadelle] hitbox expander: " .. tostring(Error))
			end
		end
	end)

	Base.OnCleanup(function()
		for Model in Expanded do
			Restore(Model)
		end

		if Game.HitboxRealSizes == RealSizes then
			Game.HitboxRealSizes = nil
		end
	end)
end
