local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local Base = require("@core/Base")
local Support = require("@core/Support")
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

	-- puts the game's own values back on its camera
	local function Restore()
		if Saved then
			local Camera = Saved.Camera
			Camera.CFrame, Camera.Focus, Camera.FieldOfView = Saved.CFrame, Saved.Focus, Saved.FieldOfView
			Saved = nil
			Game.RealView = nil
		end
	end

	-- The head and what is worn on it are hidden in first person so they do not block the view: the hair is in the "Hair"
	-- folder, hats and face gear are items in "Equipment" with their slot as an attribute, and 3D clothing has a part per
	-- limb, a hood under "Head" (Abstracts/Animators/Character.lua setTransparency). The game shows them all again when
	-- the gear changes, so this looks again a few times a second.
	local HideEvery = 0.25
	local HiddenOf, HiddenAt = nil, 0

	local function Unhide()
		for Part in Hidden do
			Part.LocalTransparencyModifier = 0
		end
		table.clear(Hidden)
		HiddenOf = nil
	end

	local function HidePart(Part)
		if Part:IsA("BasePart") or Part:IsA("Decal") or Part:IsA("ParticleEmitter") then
			Hidden[Part] = true
			if Part.LocalTransparencyModifier ~= 1 then
				Part.LocalTransparencyModifier = 1
			end
		end
	end

	local function HideAll(Object)
		HidePart(Object)
		for _, Part in Object:GetDescendants() do
			HidePart(Part)
		end
	end

	local function Hide(Character, Head)
		local Now = os.clock()
		if HiddenOf == Character and Now - HiddenAt < HideEvery then
			return
		end
		HiddenOf, HiddenAt = Character, Now

		HidePart(Head)
		local Face = Head:FindFirstChild("Face")
		if Face then
			HidePart(Face)
		end

		local Hair, Equipment = Character:FindFirstChild("Hair"), Character:FindFirstChild("Equipment")
		if Hair then
			HideAll(Hair)
		end

		for _, Item in if Equipment then Equipment:GetChildren() else {} do
			local Slot = Item:GetAttribute("EquipSlot")

			if Slot == "Hat" or Slot == "Accessory" then
				HideAll(Item)
			elseif Item:GetAttribute("Is3DClothing") then
				local Hood = Item:FindFirstChild("Head")
				if Hood then
					HideAll(Hood)
				end
			end
		end
	end

	--// Free cam
	-- The same borrowed camera, flown around on its own. The character stays: its walk speed and jump are held at zero
	-- (Features/Misc/Actions.luau, Game.FreeCamActive), and the game's camera is told not to turn with the mouse, so you
	-- keep facing the way you were.
	local Position, Velocity = nil, Vector3.zero
	local BlockAdded, BlockName = false, "Citadelle Free Cam"

	Game.FreeCamActive = false

	local function EndFreeCam()
		Position, Velocity = nil, Vector3.zero
		Game.FreeCamActive = false
		Restore()
		Game.SpectatePosition = nil

		local Real = GameCamera()
		if Real then
			pcall(Game.Libraries.World.Set, Game.Libraries.World, Real.CFrame.Position, "Camera", 1)
		end
	end

	local function FlyCam(Camera, Delta)
		if not BlockAdded then
			local CharacterCamera = Game.Libraries.Cameras:GetCamera("Character")
			if CharacterCamera and CharacterCamera.AddPanningBlockCase then
				BlockAdded = true
				-- true means the camera may turn
				CharacterCamera:AddPanningBlockCase(function()
					return not Game.FreeCamActive
				end, BlockName)
			end
		end

		if not Position then
			local From = Camera.CFrame
			local X, Y = From:ToOrientation()
			Position, Pitch, Yaw = From.Position, X, Y
		end

		Game.FreeCamActive = true

		local Rotation = CFrame.fromOrientation(Pitch, Yaw, 0)
		local Move = Vector3.zero

		if not UserInputService:GetFocusedTextBox() then
			local function Axis(Positive, Negative)
				return (if UserInputService:IsKeyDown(Positive) then 1 else 0)
					- (if UserInputService:IsKeyDown(Negative) then 1 else 0)
			end

			Move = Rotation.LookVector * Axis(Enum.KeyCode.W, Enum.KeyCode.S)
				+ Rotation.RightVector * Axis(Enum.KeyCode.D, Enum.KeyCode.A)
				+ Vector3.yAxis * Axis(Enum.KeyCode.Space, Enum.KeyCode.LeftControl)

			if Move.Magnitude > 0 then
				Move = Move.Unit * States["Misc/FreeCam/Speed"].Value
				if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then
					Move *= States["Misc/FreeCam/Boost"].Value
				end
			end
		end

		local Smoothing = States["Misc/FreeCam/Smoothing"].Value
		Velocity = if Smoothing > 0 then Velocity:Lerp(Move, 1 - math.exp(-Delta / (Smoothing * 0.3))) else Move
		Position += Velocity * Delta

		if not Saved then
			Saved = { Camera = Camera, CFrame = Camera.CFrame, Focus = Camera.Focus, FieldOfView = Camera.FieldOfView }
			Game.RealView = Saved
		end

		-- the game loads the map around here (the World.Set hook)
		Game.SpectatePosition = Position
		Camera.CFrame = Rotation + Position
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
		if Input.UserInputType ~= Enum.UserInputType.MouseMovement or not (Watching or Position) then
			return
		end

		Yaw -= Input.Delta.X * Sensitivity
		Pitch = math.clamp(Pitch - Input.Delta.Y * Sensitivity, -1.4, 1.4)
	end))

	-- before the game steps its camera: give it back what it wrote last frame
	RunService:BindToRenderStep("Citadelle Spectate Restore", Enum.RenderPriority.First.Value, Restore)

	-- after everything: write the view over the game's camera for this frame to render
	RunService:BindToRenderStep("Citadelle Spectate", Enum.RenderPriority.Last.Value, function(Delta)
		local Player = Game.SpectateTarget
		if not Player and not Watching and not Position and not States["Misc/FreeCam/Enabled"].Value then
			return
		end

		local Camera = GameCamera()
		if Player and Player.Parent ~= Players then
			-- they left: kept, the aim features and zoom would stay off with no sign why
			Player, Game.SpectateTarget = nil, nil
		end

		-- spectating someone comes first
		if States["Misc/FreeCam/Enabled"].Value and not Player and Camera then
			if Watching then
				Release()
			end
			FlyCam(Camera, Delta)
			return
		end
		if Position then
			EndFreeCam()
		end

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
			Hide(Character, Head)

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

	--// Info panel
	-- Everything the server sends this client about whoever is being watched, drawn on the card the Utility tab makes.
	-- Their inventory is left out: the server only sends it when asked, and it tells them who asked.
	local Pinged = { Root = nil } -- what "Replication Update" last said about the watched character
	local Shots = {} -- character -> { Count, At, Weapon }, from "Replicate Shot"
	local Inspecting = {} -- player -> true while they are inspecting you, from "Inspect Watch Changed"

	do
		local Handlers

		for _, Value in Support.GetUpvalues(Game.Libraries.Network.Add) do
			if type(Value) == "table" and rawget(Value, "Replication Update") then
				Handlers = Value
				break
			end
		end

		-- listens in on a message of the game's: its own handler runs first, untouched
		local function Listen(Name, After)
			local Original = Handlers and Handlers[Name]
			if type(Original) ~= "function" then
				warn(`[Citadelle] spectate panel: no handler for "{Name}"`)
				return
			end

			local function Wrapped(...)
				local Results = table.pack(Original(...))
				pcall(After, ...)
				return table.unpack(Results, 1, Results.n)
			end

			Handlers[Name] = Wrapped

			Base.OnCleanup(function()
				if Handlers[Name] == Wrapped then
					Handlers[Name] = Original
				end
			end)
		end

		Listen("Replication Update", function(Root, _, CFrameSent, VelocitySent, Ping)
			if Root == Pinged.Root then
				Pinged.CFrame, Pinged.Velocity, Pinged.Ping = CFrameSent, VelocitySent, Ping
			end
		end)

		Listen("Replicate Shot", function(Shooter, Weapon)
			local Character = Shooter and Shooter.Character
			if Character then
				local Entry = Shots[Character]
				Shots[Character] = { Count = (Entry and Entry.Count or 0) + 1, At = os.clock(), Weapon = Weapon }
			end
		end)

		Listen("Inspect Watch Changed", function(Player, Watching)
			Inspecting[Player] = Watching == true or nil
		end)
	end

	local Names = {
		EquippedItem = "Item", AtEase = "At Ease", FirstPerson = "First Person", ShoulderSwap = "Shoulder Swap",
		InventorySearch = "Searching", CleanGun = "Gun Cleaning Kit", Ninja = "Padded Soles", LookDirection = "Looking",
		GroundMaterial = "Standing On", GroundSoundLoop = "Ground Sound", GroundVelocity = "Ground Speed",
		MoveState = "Move State", UserId = "User ID",
	}

	-- the order they are listed in, anything the server adds later follows by name
	local Order = {
		"MoveState", "LookDirection", "AtEase", "FirstPerson", "ShoulderSwap", "Zooming", "Binoculars", "Light",
		"InventorySearch", "CleanGun", "Ninja", "GroundMaterial", "GroundSoundLoop", "GroundVelocity",
	}

	local Compass = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }

	local function Label(Name)
		return Names[Name] or (string.gsub(tostring(Name), "(%l)(%u)", "%1 %2"))
	end

	-- an item's name as the game shows it, anything that is not an item stays as it is
	local function Item(Name)
		local Data = Game.Configs.ItemData[Name]
		return if type(Data) == "table" and Data.DisplayName then Data.DisplayName else Name
	end

	local function Text(Value)
		local Kind = typeof(Value)

		if Value == nil or Value == "" or Value == "__NIL," then
			return "None"
		elseif Kind == "boolean" then
			return if Value then "Yes" else "No"
		elseif Kind == "number" then
			return tostring(math.round(Value * 100) / 100)
		elseif Kind == "string" then
			return Item(Value)
		elseif Kind == "Vector3" then
			return `{math.round(Value.X)}, {math.round(Value.Y)}, {math.round(Value.Z)}`
		elseif Kind == "CFrame" then
			return Text(Value.Position)
		elseif Kind == "table" then
			local Parts = {}
			for Key, Inner in Value do
				table.insert(Parts, `{Key}: {Text(Inner)}`)
			end
			table.sort(Parts)
			return if #Parts > 0 then table.concat(Parts, ", ") else "None"
		end

		return tostring(Value)
	end

	-- the same bearing the game's compass shows, and how far up or down
	local function Heading(Look)
		local Bearing = math.deg(math.atan2(Look.X, -Look.Z)) % 360
		local Pitch = math.round(math.deg(math.asin(math.clamp(Look.Unit.Y, -1, 1))))
		local Tilt = if Pitch > 0 then `{Pitch} up` elseif Pitch < 0 then `{-Pitch} down` else "level"

		return `{Compass[math.floor((Bearing + 22.5) / 45) % 8 + 1]} {math.round(Bearing)}, {Tilt}`
	end

	-- the states the server writes into the character's Animator folder
	local function ReadStates(Character)
		local Found = {}
		local Folder = Character:FindFirstChild("Animator")

		for _, Value in if Folder then Folder:GetChildren() else {} do
			local Ok, Read = pcall(function()
				if Value:GetAttribute("IsTable") then
					return if Value.Value == "__NIL," then nil else HttpService:JSONDecode(Value.Value)
				end
				return Value.Value
			end)

			if Ok then
				Found[Value.Name] = if Read == nil then "" else Read
			end
		end

		return Found
	end

	local function SquadMember(Player)
		local Read = Game.Interface.PlayerList and Game.Interface.PlayerList.IsSquadCharacter
		if typeof(Read) ~= "function" then
			return nil
		end

		local Ok, Squad = pcall(debug.getupvalue, Read, 1)
		return if Ok and type(Squad) == "table" then Squad[Player.UserId] else nil
	end

	local function Attributes(Rows, Object)
		local Set = Object:GetAttributes()
		local Keys = {}
		for Key in Set do
			table.insert(Keys, Key)
		end
		table.sort(Keys)

		for _, Key in Keys do
			table.insert(Rows, { Label(Key), Text(Set[Key]) })
		end
	end

	local function Describe(Player, Character, Root)
		local Sent = ReadStates(Character)
		local Rows = {}

		local function AddTitle(Name)
			table.insert(Rows, { Name })
		end
		local function Row(Name, Value, Color)
			table.insert(Rows, { Name, Value, Color })
		end

		local Held = Sent.EquippedItem
		Sent.EquippedItem = nil

		AddTitle("Holding")
		if type(Held) == "table" and Held.ItemName and Held.ItemName ~= "" then
			Row("Item", Item(Held.ItemName))

			local Keys = {}
			for Key in Held do
				if Key ~= "ItemName" then
					table.insert(Keys, Key)
				end
			end
			table.sort(Keys)

			for _, Key in Keys do
				local Value = Held[Key]

				if Key == "Attachments" and type(Value) == "table" then
					for Slot, Fitted in Value do
						if Fitted ~= "" then
							Row(Label(Slot), Text(Fitted))
						end
					end
				else
					Row(Label(Key), Text(Value))
				end
			end
		else
			Row("Item", "Nothing")
		end

		AddTitle("State")
		local function State(Name)
			local Value = Sent[Name]
			if Value == nil then
				return
			end
			Sent[Name] = nil

			if Name == "LookDirection" and typeof(Value) == "Vector3" then
				Row(Label(Name), Heading(Value))
			elseif Name == "GroundVelocity" and typeof(Value) == "Vector3" then
				Row(Label(Name), `{math.round(Value.Magnitude)} st/s`)
			else
				Row(Label(Name), Text(Value))
			end
		end

		for _, Name in Order do
			State(Name)
		end

		local Others = {}
		for Name in Sent do
			table.insert(Others, Name)
		end
		table.sort(Others)
		for _, Name in Others do
			State(Name)
		end

		AddTitle("Movement")
		if Pinged.Ping then
			Row("Ping", `{math.round(Pinged.Ping * 1000)} ms`)
		end
		Row("Speed", `{math.round((Pinged.Velocity or Root.AssemblyLinearVelocity).Magnitude)} st/s`)
		Row("Position", Text(if Pinged.CFrame then Pinged.CFrame.Position else Root.Position))

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if Mine then
			Row("Distance", `{math.round((Root.Position - Mine.Position).Magnitude)} st`)
		end

		AddTitle("Player")
		local Member = SquadMember(Player)
		if Member and type(Member.Health) == "table" then
			local Health, Bonus = Member.Health[1], Member.Health[2]
			Row("Health", if Member.Dead then "Dead" else `{math.round(Health or 0)}`)
			Row("Bonus Health", `{math.round(Bonus or 0)}`)
			Row("Squad Leader", Text(Member.Leader == true))
		else
			-- the server only sends health to their squad
			Row("Health", "Squad only")
		end

		local Shot = Shots[Character]
		Row("Shots Seen", tostring(Shot and Shot.Count or 0))
		if Shot then
			Row("Last Shot", `{math.floor(os.clock() - Shot.At)}s ago`)
			Row("Shot With", Text(Shot.Weapon))
		end

		Row("Inspecting You", Text(Inspecting[Player] == true), if Inspecting[Player] then Color3.fromRGB(255, 110, 110) else nil)
		Row("Account Age", `{Player.AccountAge} days`)
		Row("User ID", tostring(Player.UserId))
		Attributes(Rows, Player)
		Attributes(Rows, Character)

		return {
			UserId = Player.UserId,
			Name = Player.DisplayName,
			Sub = `@{Player.Name}`,
			Tag = if Member then "SQUAD" else "",
			Rows = Rows,
		}
	end

	Tracker.NewThread(function()
		local Told = false

		while true do
			local Card = Base.SpectateCard
			local Player = Game.SpectateTarget
			local Character = Player and Player.Parent == Players and Player.Character
			local Root = Character and Character:FindFirstChild("HumanoidRootPart")

			if Pinged.Root ~= Root then
				table.clear(Pinged)
				Pinged.Root = Root
			end

			for Model in Shots do
				if not Model.Parent then
					Shots[Model] = nil
				end
			end

			for Who in Inspecting do
				if Who.Parent ~= Players then
					Inspecting[Who] = nil
				end
			end

			if Card then
				local Data = nil

				if Root and States["Misc/Spectate/Info"].Value then
					local Ok, Result = pcall(Describe, Player, Character, Root)
					if Ok then
						Data = Result
					elseif not Told then
						Told = true
						warn("[Citadelle] spectate panel:", Result)
					end
				end

				Card:Set(Data)
			end

			task.wait(0.2)
		end
	end)

	Base.OnCleanup(function()
		RunService:UnbindFromRenderStep("Citadelle Spectate")
		RunService:UnbindFromRenderStep("Citadelle Spectate Restore")
		Game.FreeCamActive = false
		Release()

		if BlockAdded then
			Game.Libraries.Cameras:GetCamera("Character"):RemovePanningBlockCase(BlockName)
		end
	end)
end
