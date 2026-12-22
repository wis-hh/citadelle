local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Ballistics = require("@core/Ballistics")
local Motion = require("@core/Motion")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local BindName = "Citadelle Throw Aim"

-- How a throw works (Abstracts/ItemInitializers/Explosive.lua and Libraries/Throwables.lua):
-- While the use key is held the item's Holding is true. On release the game waits for the throw animation's
-- "Release" marker, then reads workspace.CurrentCamera.CFrame.LookVector and sends it as "Explosive Throw" { ItemId,
-- Direction }. The grenade leaves the throw origin (next to the head) at ThrowConfig.Speed along that direction
-- pitched up by ThrowConfig.UpwardAngle, and falls under workspace.Gravity with no drag until it first lands.
--
-- So the throw is aimed by what the camera looks at when that line runs. The camera is turned onto the solved
-- direction after each frame is drawn (Stepped), and put back before the game's camera step of the next frame
-- (render step priority 0, the game's is 10). The game compares the camera with what it left there last frame
-- (Libraries/Cameras.lua) and breaks the camera on a change, so it must always find its own CFrame back.
-- Everything the game runs between those two points (the hold preview, the throw itself, the state report) sees
-- the aimed camera, the picture on screen does not change.

local function GetCharacter()
	local Current = Game.Classes.Players.get()
	return Current and Current.Character
end

local function PickTarget()
	local Enabled = States["Combat/Selection/Checks"].Value
	local Priority = States["Combat/Selection/Target"].Value
	local Folder = workspace:FindFirstChild("Zombies")

	return Targeting.GetClosest({
		Radius = States["Combat/Grenades/Range"].Value,
		Filters = Targeting.BuildFilters(Game.Checks, Enabled),
		FOV = States["Combat/Silent/FOV/Enabled"].Value and States["Combat/Silent/FOV/Radius"].Value or nil,
		Extra = if Enabled["Include Zombies"] and Folder then Folder:GetChildren() else nil,
		Mode = if Priority == "Near Crosshair" then "Mouse" elseif Priority == "Nearest" then "Player" else "Both",
		Score = Game.PriorityScore(Priority),
		Parts = { "HumanoidRootPart" },
	})
end

-- the ground under the target, raised by the grenade's radius: where its centre is when it lands there
local function GroundPoint(Root)
	local Params = RaycastParams.new()
	Params.FilterType = Enum.RaycastFilterType.Exclude
	Params.FilterDescendantsInstances = {
		workspace:FindFirstChild("Characters"),
		workspace:FindFirstChild("Zombies"),
		workspace:FindFirstChild("Effects"),
		workspace:FindFirstChild("Corpses"),
	}

	local Result = workspace:Raycast(Root.Position, Vector3.new(0, -15, 0), Params)
	local Radius = Game.Libraries.Throwables.Radius or 0.3

	return if Result then Result.Position + Vector3.new(0, Radius, 0) else Root.Position - Vector3.new(0, 3, 0)
end

-- the look direction that throws the grenade onto the target, or nil when it would not land within Landing Tolerance
local function Solve(Character, Config)
	local Throwables = Game.Libraries.Throwables
	local Root = Character.RootPart
	local Target, Part = PickTarget()

	if not Root or not Target or not Part or type(Config.Speed) ~= "number" then
		return nil
	end

	-- the same origin the game throws from
	local Head = Character.Instance and Character.Instance:FindFirstChild("Head")
	local Origin = Throwables:GetThrowOrigin(if Head then Head.Position else Root.Position + Vector3.new(0, 1.5, 0), Root.CFrame)

	-- the target keeps running while the grenade flies, up and down is left out (it lands on the ground anyway)
	local Velocity = Motion.GetVelocity(Target)
	local Flat = Vector3.new(Velocity.X, 0, Velocity.Z)
	local function Lead(Time)
		return Flat * Time
	end

	local Goal = GroundPoint(Part)
	local Gravity = Vector3.new(0, -workspace.Gravity / 2, 0) -- Ballistics takes half the acceleration
	local Launch, Time = Ballistics.Solve(Origin, Goal, Lead, Config.Speed, Gravity, 6)

	if not Launch then
		return nil
	end

	-- the game pitches the look direction up by UpwardAngle, so pitch the launch direction down by as much
	local Look = Launch
	local Angle = math.rad(Config.UpwardAngle or 0)
	local Axis = Launch:Cross(Vector3.yAxis)

	if Angle ~= 0 and Axis.Magnitude > 0.01 then
		Look = CFrame.fromAxisAngle(Axis.Unit, -Angle):VectorToWorldSpace(Launch)
	end

	-- fly it the way the game's preview does, walls and roofs included, and keep it only if it lands on target
	local _, Impact = Throwables:PredictImpact(Origin, Throwables:GetLaunchVelocity(Look, Config), Throwables:BuildParams(), 6, 1 / 30)
	local Expected = Goal + Lead(Time or 0)

	if not Impact or (Impact - Expected).Magnitude > States["Combat/Grenades/Tolerance"].Value then
		return nil
	end

	return Look
end

return function(self)
	local Tracked = nil -- the explosive being thrown
	local LastHold = 0
	local Saved = nil -- the camera CFrame the game left this frame

	-- put the game's camera back before its own step looks at it
	RunService:BindToRenderStep(BindName, Enum.RenderPriority.First.Value, function()
		if Saved then
			local Camera = workspace.CurrentCamera
			if Camera then
				Camera.CFrame = Saved
			end
			Saved = nil
		end
	end)

	Base.OnCleanup(function()
		pcall(RunService.UnbindFromRenderStep, RunService, BindName)

		if Saved and workspace.CurrentCamera then
			workspace.CurrentCamera.CFrame = Saved
			Saved = nil
		end
	end)

	Tracker.Connection(RunService.Stepped:Connect(function()
		-- only once per drawn frame, a second save would keep the aimed CFrame
		if Saved or not States["Combat/Grenades/ThrowAim"].Value then
			return
		end

		-- spectating or flying the camera: what it shows now is not the game's own view, and must not be saved as it
		if Game.RealView or Game.SpectateTarget or Game.FreeCamActive then
			return
		end

		local Character = GetCharacter()
		local Item = Character and Character.EquippedItem

		if Item and Item.Type == "Explosive" and Item.ThrowConfig then
			Tracked = Item
		end

		if not Character or not Tracked or Tracked.Destroyed then
			Tracked = nil
			return
		end

		-- the hold ends when the key is let go, the direction is read a little later at the Release marker.
		-- Aim Hold Tail is how long after the hold the aim is kept for that.
		if Tracked.Holding then
			LastHold = os.clock()
		elseif os.clock() - LastHold > States["Combat/Grenades/HoldTail"].Value then
			return
		end

		local Ok, Look = pcall(Solve, Character, Tracked.ThrowConfig)
		local Camera = workspace.CurrentCamera

		if Ok and Look and Camera then
			Saved = Camera.CFrame
			Camera.CFrame = CFrame.lookAt(Saved.Position, Saved.Position + Look)
		end
	end))
end
