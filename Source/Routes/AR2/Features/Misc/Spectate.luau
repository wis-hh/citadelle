local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer
local Sensitivity = 0.004

-- The game's cameras are modules that each own a Camera instance and write its CFrame every frame, and it watches
-- that CFrame: if anything else moves it between two of its own steps, the camera is shut down. So the game's camera
-- is lent out, not replaced: after the game has stepped, the view is written over its camera for rendering, and
-- before the next step (priority First) its own values are put back, so the game never sees a difference.
-- The state report would otherwise tell the server the view is somewhere else, so the Encode hook in Hooks.luau writes
-- the saved real view (Game.RealView) into it.
-- The map is not streamed by Roblox here, the game loads chunks itself around its camera. The World.Set hook in
-- Hooks.luau sends that to Game.SpectatePosition while spectating.
return function(self)
	local Yaw, Pitch = 0, -0.25
	local Watching = nil
	local Saved = nil
	local Hidden = {}

	local function GameCamera()
		local Current = Game.Libraries.Cameras:GetCurrent()
		return Current and Current.Instance
	end

	-- the head and its accessories are hidden in first person so they do not block the view
	local function Unhide()
		for Part in Hidden do
			Part.LocalTransparencyModifier = 0
		end
		table.clear(Hidden)
	end

	local function Hide(Character)
		for _, Child in Character:GetChildren() do
			local Part = if Child.Name == "Head" then Child elseif Child:IsA("Accessory") then Child:FindFirstChild("Handle") else nil

			if Part and not Hidden[Part] then
				Hidden[Part] = true
				Part.LocalTransparencyModifier = 1
			end
		end
	end

	-- puts the game's own values back on its camera
	local function Restore()
		if Saved then
			local Camera = Saved.Camera
			Camera.CFrame, Camera.Focus, Camera.FieldOfView = Saved.CFrame, Saved.Focus, Saved.FieldOfView
			Saved = nil
			Game.RealView = nil
		end
	end

	local function Release()
		Unhide()
		Restore()
		Watching = nil
		Game.SpectatePosition = nil

		-- the game asks for the map around its camera once a second, this is just sooner
		local Real = GameCamera()
		if Real then
			pcall(Game.Libraries.World.Set, Game.Libraries.World, Real.CFrame.Position, "Camera", 1)
		end
	end

	-- turning the mouse turns the spectator view
	Tracker.Connection(UserInputService.InputChanged:Connect(function(Input)
		if Input.UserInputType ~= Enum.UserInputType.MouseMovement or not Watching then
			return
		end

		Yaw -= Input.Delta.X * Sensitivity
		Pitch = math.clamp(Pitch - Input.Delta.Y * Sensitivity, -1.4, 1.4)
	end))

	-- before the game steps its camera: give it back what it wrote last frame
	RunService:BindToRenderStep("Citadelle Spectate Restore", Enum.RenderPriority.First.Value, Restore)

	-- after everything: write the view over the game's camera for this frame to render
	RunService:BindToRenderStep("Citadelle Spectate", Enum.RenderPriority.Last.Value, function()
		local Camera = GameCamera()
		local Player = Game.SpectateTarget
		Player = Player and Player.Parent == Players and Player or nil

		local Character = Player and Player ~= LocalPlayer and Player.Character
		local Root = Character and Character:FindFirstChild("HumanoidRootPart")
		local Head = Character and Character:FindFirstChild("Head")

		if not Camera or not Root or not Head then
			if Watching then
				Release()
			end
			return
		end

		-- a new person starts behind them, looking where they look
		if Watching ~= Player then
			Unhide()
			Watching = Player

			local _, Heading = Root.CFrame:ToOrientation()
			Yaw, Pitch = Heading, -0.25
		end

		local View, FieldOfView

		if States["Misc/Spectate/View"].Value == "First Person" then
			Hide(Character)

			-- the head is turned by the animation to where they are looking
			View = Head.CFrame * CFrame.new(0, 0.15, -0.6)
			FieldOfView = 80
		else
			Unhide()

			local Focus = Root.Position + Vector3.new(0, 1.5, 0)
			local Rotation = CFrame.fromOrientation(Pitch, Yaw, 0)
			local Distance = States["Misc/Spectate/Distance"].Value

			-- pull the camera in front of walls instead of putting it inside them
			local Params = RaycastParams.new()
			Params.FilterType = Enum.RaycastFilterType.Exclude
			Params.FilterDescendantsInstances = { Character, LocalPlayer.Character, workspace:FindFirstChild("Effects") }

			local Hit = workspace:Raycast(Focus, Rotation.LookVector * -Distance, Params)

			if Hit then
				Distance = math.max(1, (Hit.Position - Focus).Magnitude - 0.5)
			end

			View = CFrame.new(Focus) * Rotation * CFrame.new(0, 0, Distance)
			FieldOfView = 70
		end

		-- nothing was restored if it is still saved, so these are not the game's values
		if not Saved then
			Saved = { Camera = Camera, CFrame = Camera.CFrame, Focus = Camera.Focus, FieldOfView = Camera.FieldOfView }
			Game.RealView = Saved
		end

		Game.SpectatePosition = Root.Position
		Camera.CFrame = View
		Camera.FieldOfView = FieldOfView
	end)

	Base.OnCleanup(function()
		RunService:UnbindFromRenderStep("Citadelle Spectate")
		RunService:UnbindFromRenderStep("Citadelle Spectate Restore")
		Release()
	end)
end
