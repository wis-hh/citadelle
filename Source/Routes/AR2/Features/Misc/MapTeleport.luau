local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

-- a right click is the one button neither the map (Interface/Map.lua: left drags, the wheel zooms) nor the character
-- does anything with while the map is open (aiming is refused there, Classes/Characters.lua setAimInput)
local Button = Enum.UserInputType.MouseButton2
local Slack, Longest = 6, 0.5 -- pixels and seconds: more than this is not a click
local Stand = 3 -- the root's height above the floor, well inside the 10 studs the game's spawn looks for ground in
local Sky = 5000 -- above anything on the map
local Source, Weight = "Citadelle Map Teleport", 100 -- our request to the game's map loader, weighed as its teleport's
local LoadWait = 15

return function()
	local Stopped, Busy = false, false
	local Press, Pending, Held

	-- calls into the game are made on a thread of their own, as a thread that has run the game's code can lose the
	-- access the menu needs
	local function InGame(Callback, ...)
		local Results

		task.spawn(function(...)
			Results = table.pack(pcall(Callback, ...))
		end, ...)

		if not Results then
			return nil
		end

		if not Results[1] then
			warn(`[Citadelle] map teleport: {Results[2]}`)
			return nil
		end

		return table.unpack(Results, 2, Results.n)
	end

	local function Current()
		local Player = Game.Classes.Players.get()
		return Player and Player.Character
	end

	local function Alive(Character)
		return Current() == Character and Character.Health:Get() > 0
	end

	--// what was clicked
	local function Inside(Object, Point)
		local Corner, Size = Object.AbsolutePosition, Object.AbsoluteSize
		return Point.X >= Corner.X and Point.Y >= Corner.Y and Point.X <= Corner.X + Size.X and Point.Y <= Corner.Y + Size.Y
	end

	-- The world point under the pointer, asked of the map as a ping asks it (GetWorldPointAt), and nil off the map. On
	-- an event's marker it is the event's own place and name: the marker sits at getMapPos of it ("Add Map Marker").
	local function Picked(Mouse)
		return InGame(function()
			local Map = Game.Interface.Map
			local Point = Map:GetWorldPointAt(Mouse)

			if not Point then
				return nil
			end

			local Pointer = Mouse - GuiService:GetGuiInset()
			local DragBin = Map.Gui:FindFirstChild("DragBin", true)
			local Marker, Text, Nearest = nil, nil, math.huge

			for _, Child in (if DragBin then DragBin:GetChildren() else {}) do
				-- only the event markers have a text with a bright copy of it
				local Label = Child:FindFirstChild("TextLabel")

				if Label and Label:FindFirstChild("Bright") and Child.Visible
					and (Inside(Child, Pointer) or Inside(Label, Pointer))
				then
					local Away = (Child.AbsolutePosition + Child.AbsoluteSize * Child.AnchorPoint - Pointer).Magnitude

					if Away < Nearest then
						Marker, Text, Nearest = Child, Label.Text, Away
					end
				end
			end

			if not Marker then
				return Point, nil
			end

			-- the game's projection is a straight line each way, so two points of it give it backwards
			local Zero, Far = Map.getMapPos(Vector3.zero), Map.getMapPos(Vector3.new(10000, 0, 10000))
			local At = Marker.Position
			local Event = Vector3.new(
				(At.X.Scale - Zero.X) / (Far.X - Zero.X) * 10000,
				0,
				(At.Y.Scale - Zero.Y) / (Far.Y - Zero.Y) * 10000
			)

			Text = string.gsub(string.gsub(Text, "<[^>]->", ""), "%s+", " ")
			return Event, string.match(Text, "^%s*(.-)%s*$")
		end)
	end

	--// where you would stand there
	-- the ground is Map.Elements and Map.Terrain, what the game's own spawn and teleport wait for
	local function GroundAt(Spot)
		local Map = workspace.Map
		local Params = RaycastParams.new()
		Params.FilterType = Enum.RaycastFilterType.Include
		Params.FilterDescendantsInstances = { Map.Elements, Map.Terrain }
		Params.RespectCanCollide = true

		local From, Down = Vector3.new(Spot.X, Sky, Spot.Z), Vector3.new(0, -2 * Sky, 0)
		local Floor = workspace:Raycast(From, Down, Params)

		if not Floor then
			return nil, "There is no ground there."
		end

		local Water = Map:FindFirstChild("Water")

		if Water then
			local Wet = RaycastParams.new()
			Wet.FilterType = Enum.RaycastFilterType.Include
			Wet.FilterDescendantsInstances = { Water }

			local Surface = workspace:Raycast(From, Down, Wet)

			if Surface and Surface.Position.Y > Floor.Position.Y + Stand then
				return nil, "That spot is water."
			end
		end

		if Floor.Normal.Y < 0.6 then
			return nil, "That spot is too steep to stand on."
		end

		return Floor.Position + Vector3.new(0, Stand, 0)
	end

	-- Asks the game's map loader (World:Set, what its teleport asks) for the area around a point. Callback runs the
	-- moment it is there, before anything else can load another, or with false when it did not come. Returns a wait.
	local function Load(Point, Callback)
		local Finished = false

		local function Finish(Loaded)
			if Finished then
				return
			end
			Finished = true

			local Ok, Error = pcall(Callback, Loaded)
			if not Ok then
				warn(`[Citadelle] map teleport: {Error}`)
			end
		end

		local Asked = InGame(function()
			Game.Libraries.World:Set(Point, Source, Weight, true):Connect(function()
				Finish(true)
			end)
			return true
		end)

		if Asked then
			task.delay(LoadWait, Finish, false)
		else
			Finish(false)
		end

		return function()
			while not Finished do
				task.wait()
			end
		end
	end

	-- puts your own surroundings back and only then lets go of you
	local function Release()
		local Hold = Held
		if not Hold then
			return nil
		end
		Held = nil

		local function Free()
			if Hold.Root.Parent then
				Hold.Root.Anchored = Hold.Anchored
			end
			Hold.Teleport.Hold(false)
		end

		-- dead, the spawn loads its own area, which this must not replace
		if not Alive(Hold.Character) then
			Free()
			return nil
		end

		return Load(Hold.Root.Position, Free)
	end

	--// go
	-- The spot is looked at before you are killed: its area is loaded and the floor found, and with no floor nothing is
	-- done. Loading it unloads the buildings around you, so you are held in place until they are back.
	local function Go(Spot, Name, Asked)
		local Character, Teleport = Current(), Game.Teleport

		if Busy or Stopped or not States["Misc/MapTeleport"].Value then
			return
		end

		if not Teleport then
			Base.Notify("The teleport is not ready yet.", "info")
			return
		elseif not Character or not Character.RootPart or Character.Health:Get() <= 0 then
			Base.Notify("Spawn in first.", "info")
			return
		elseif Character ~= Asked then
			-- the question was about the life you had then, and what you carried in it
			Base.Notify("You died since you asked, pick the spot again.", "info")
			return
		elseif Character.Sitting or Character.Vehicle then
			Base.Notify("Get out of the vehicle first.", "info")
			return
		end

		Busy = true
		Base.Notify("Looking at that spot. Nothing is lost yet.", "info")

		local Root = Character.RootPart
		Held = { Character = Character, Teleport = Teleport, Root = Root, Anchored = Root.Anchored }
		Teleport.Hold(true)
		Root.Anchored = true
		Root.AssemblyLinearVelocity = Vector3.zero

		local Loaded, Point, Problem = false, nil, nil

		Load(Spot, function(Arrived)
			Loaded = Arrived
			if Arrived then
				Point, Problem = GroundAt(Spot)
			end
		end)()

		local Wait = Release()
		if Wait then
			Wait()
		end
		Busy = false

		if Stopped or not States["Misc/MapTeleport"].Value then
			return
		end

		if not Alive(Character) then
			Base.Notify("You died first, the teleport is off.", "info")
		elseif not Loaded then
			Base.Notify("The map there did not load, nothing was done.", "info")
		elseif not Point then
			Base.Notify(`{Problem or "That spot could not be read."} Nothing was done.`, "info")
		else
			Teleport.VisitPoint(Point, if Name then `the {Name}` else "that spot")
		end
	end

	--// ask
	-- the game's own map toggle. Opening it puts away the inventory and binoculars, so with either out it is left shut.
	local function SetMap(Character, Open)
		InGame(function()
			if Open and (Game.Libraries.Interface:IsVisible("MainMenu") or (Character.BinocularsEnabled or "") ~= "") then
				return
			end

			Character:RunInputActionIf("MapToggle", true, Open)
		end)
	end

	-- The map is closed for the question: its cursor is drawn under the menu. Cancel brings it back.
	local function Confirm(Spot, Name)
		local Character = Current()

		if Stopped or not Character or not Character.RootPart then
			return
		end

		if Pending then
			Pending.Close()
			Pending = nil
		end

		local Away = (Spot - Character.RootPart.Position) * Vector3.new(1, 0, 1)

		SetMap(Character, false)
		Base.Window:SetVisible(true)

		Pending = Base.Window:Dialog({
			Title = if Name then "Teleport To Event" else "Teleport To Map Spot",
			Text = (if Name then `{Name}, ` else "The spot you clicked, ")
				.. `{math.floor(Away.Magnitude + 0.5)} studs away.\n\n`
				.. "This kills you first (it keeps trying until the fall counts), and you lose what you carry. "
				.. "Once you have respawned you are taken there, on top of whatever is there, a roof included. "
				.. "Respawn yourself if you are not on Instant Respawn.",
			Confirm = "Kill And Teleport",
			Cancel = "Cancel",
			Callback = function(Accepted)
				Pending = nil
				Base.Window:SetVisible(false)

				if Accepted then
					task.spawn(Go, Spot, Name, Character)
				elseif Alive(Character) then
					SetMap(Character, true)
				end
			end,
		})
	end

	--// the click
	local function Listening()
		if not States["Misc/MapTeleport"].Value or Busy or Base.Window.Visible or GuiService.MenuIsOpen
			or (Base.Window.ActiveDialog and Base.Window.ActiveDialog ~= Pending)
			or UserInputService:GetFocusedTextBox()
			or UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) -- dragging the map
		then
			return false
		end

		return InGame(function()
			-- someone whose ping key is this button pings with it, and teleports with Left Ctrl held
			local Ping = Game.Configs.Keybinds.Character.Ping
			if Ping and Ping.Key == Button and not UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
				return false
			end

			return Game.Libraries.Interface:IsVisible("Map") and not Game.Interface.RadialMenu:IsBusy()
		end) == true
	end

	Tracker.Connection(UserInputService.InputBegan:Connect(function(Input)
		if Input.UserInputType == Button then
			Press = if Listening() then { At = UserInputService:GetMouseLocation(), Time = os.clock() } else nil
		end
	end))

	Tracker.Connection(UserInputService.InputEnded:Connect(function(Input)
		local Began = Press

		if Input.UserInputType ~= Button or not Began then
			return
		end
		Press = nil

		local Mouse = UserInputService:GetMouseLocation()

		if (Mouse - Began.At).Magnitude > Slack or os.clock() - Began.Time > Longest or not Listening() then
			return
		end

		local Spot, Name = Picked(Mouse)

		if Spot then
			-- after the game has had the button's release too
			task.defer(Confirm, Spot, Name)
		end
	end))

	Base.OnCleanup(function()
		Stopped, Press = true, nil

		-- you are let go first, whatever becomes of the dialog
		Release()

		if Pending then
			Pending.Close()
			Pending = nil
		end
	end)
end
