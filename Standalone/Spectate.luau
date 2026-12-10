--[[
	Standalone AR2 spectate, taken from Citadelle's Spectate feature.

	Set Name below and run it. It starts spectating that player straight away.
	getgenv().StopSpectate() stops, puts your camera back and removes everything the script added.

	How it works:
	  * The game's cameras each own a Camera instance, write its CFrame every frame and shut down if something else
	    moved it between their steps. So the camera is lent out: after the game steps, the spectate view is written over
	    it for rendering, and before the next step (RenderPriority First) the game's own values are put back.
	  * The state report sent to the server carries the camera, so Packets.Encode is hooked to report the real view.
	  * The map is loaded in chunks around the game's camera through World:Set(position, "Camera", ...). That is hooked
	    to load around the spectated player instead.
]]

local Name = "PlayerName" -- (part of) the name or display name of the player to spectate
local Distance = 12
local Sensitivity = 0.004

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
local Framework = require(game:GetService("ReplicatedFirst").Framework)
local Cameras = Framework.require("Libraries", "Cameras")
local World = Framework.require("Libraries", "World")
local Packets = Framework.require("Libraries", "Packets")

-- a previous run is stopped first so two never fight over the camera
if getgenv().StopSpectate then
	getgenv().StopSpectate()
end

local function Find(Text)
	Text = string.lower(Text)

	for _, Player in Players:GetPlayers() do
		if Player ~= LocalPlayer
			and (string.find(string.lower(Player.Name), Text, 1, true) or string.find(string.lower(Player.DisplayName), Text, 1, true))
		then
			return Player
		end
	end
end

local Target = Find(Name)

if not Target then
	warn("Spectate: no player matching", Name)
	return
end

local Saved = nil -- the game's own camera values while the view is lent out
local Yaw, Pitch = 0, -0.25
local Hooked = {}

local Root = Target.Character and Target.Character:FindFirstChild("HumanoidRootPart")
if Root then
	-- start behind them, looking where they look
	local _, Heading = Root.CFrame:ToOrientation()
	Yaw = Heading
end

local function GameCamera()
	local Current = Cameras:GetCurrent()
	return Current and Current.Instance
end

local function Restore()
	if Saved then
		local Camera = Saved.Camera
		Camera.CFrame, Camera.Focus, Camera.FieldOfView = Saved.CFrame, Saved.Focus, Saved.FieldOfView
		Saved = nil
	end
end

--@ hooks
local function Hook(Function, Replacement)
	local Old = hookfunction(Function, Replacement)
	table.insert(Hooked, Function)
	return Old
end

-- the server is told what the game's camera really shows, not the spectate view
local Encode
Encode = Hook(Packets.Encode, function(self, PacketName, Arguments, ...)
	if PacketName == "StateReport" and Saved and type(Arguments) == "table" then
		Arguments.Camera = Saved.CFrame
		Arguments.FieldOfView = Saved.FieldOfView
	end

	return Encode(self, PacketName, Arguments, ...)
end)

-- the map loads around the spectated player instead of your camera
local Set
Set = Hook(World.Set, function(self, Position, Source, ...)
	local Part = Target and Target.Character and Target.Character:FindFirstChild("HumanoidRootPart")

	if Source == "Camera" and Part then
		Position = Part.Position
	end

	return Set(self, Position, Source, ...)
end)

--@ camera
RunService:BindToRenderStep("Spectate Restore", Enum.RenderPriority.First.Value, Restore)

RunService:BindToRenderStep("Spectate", Enum.RenderPriority.Last.Value, function()
	local Camera = GameCamera()
	local Character = Target and Target.Parent == Players and Target.Character
	local Part = Character and Character:FindFirstChild("HumanoidRootPart")

	if not Camera or not Part then
		return
	end

	local Focus = Part.Position + Vector3.new(0, 1.5, 0)
	local Rotation = CFrame.fromOrientation(Pitch, Yaw, 0)
	local Length = Distance

	-- keep the camera in front of walls
	local Params = RaycastParams.new()
	Params.FilterType = Enum.RaycastFilterType.Exclude
	Params.FilterDescendantsInstances = { Character, LocalPlayer.Character, workspace:FindFirstChild("Effects") }

	local Hit = workspace:Raycast(Focus, Rotation.LookVector * -Length, Params)
	if Hit then
		Length = math.max(1, (Hit.Position - Focus).Magnitude - 0.5)
	end

	-- still saved means Restore did not run since, so the camera does not hold the game's values
	if not Saved then
		Saved = { Camera = Camera, CFrame = Camera.CFrame, Focus = Camera.Focus, FieldOfView = Camera.FieldOfView }
	end

	Camera.CFrame = CFrame.new(Focus) * Rotation * CFrame.new(0, 0, Length)
	Camera.FieldOfView = 70
end)

-- turning the mouse turns the view around them
local Mouse = UserInputService.InputChanged:Connect(function(Input)
	if Input.UserInputType == Enum.UserInputType.MouseMovement then
		Yaw -= Input.Delta.X * Sensitivity
		Pitch = math.clamp(Pitch - Input.Delta.Y * Sensitivity, -1.4, 1.4)
	end
end)

getgenv().StopSpectate = function()
	getgenv().StopSpectate = nil

	RunService:UnbindFromRenderStep("Spectate")
	RunService:UnbindFromRenderStep("Spectate Restore")
	Mouse:Disconnect()
	Restore()
	Target = nil

	for _, Function in Hooked do
		restorefunction(Function)
	end

	-- load the map around your own camera again straight away, the game would do it within a second anyway
	local Real = GameCamera()
	if Real then
		pcall(World.Set, World, Real.CFrame.Position, "Camera", 1)
	end
end
