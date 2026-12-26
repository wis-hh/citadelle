local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local Base = require("@core/Base")
local Support = require("@core/Support")
local Tracker = require("@core/Tracker")
local Esp = require("@core/Esp")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local ScanEvery = 0.25 -- seconds between looks at the world, the frames in between only draw what was found
local MaxDraw = 250 -- marks drawn at most, the nearest ones win
local MaxAlerts = 3 -- notifications at once, the rest are folded into one line
local ListLines = 5 -- names in one list before the rest are counted
local ListReach = 80 -- pixels, marks this close sideways share a list

local ItemCategoryColors = {
	Weapons = Color3.fromRGB(255, 100, 100),
	Ammo = Color3.fromRGB(255, 205, 80),
	Attachments = Color3.fromRGB(90, 210, 255),
	Medical = Color3.fromRGB(90, 235, 140),
	Food = Color3.fromRGB(255, 150, 70),
	Clothing = Color3.fromRGB(185, 140, 255),
	Other = Color3.fromRGB(200, 210, 225),
}

local RarityColors = {
	Rare = Color3.fromRGB(255, 225, 90),
	Special = Color3.fromRGB(255, 95, 200),
	Legacy = Color3.fromRGB(255, 120, 40),
	Event = Color3.fromRGB(70, 235, 215),
}

-- The game registers every loot spot, searchable piece of furniture and placed deployable as an entity on a tagged
-- instance (Libraries/World, one tag per entity class). The entity holds the state the server syncs to us.
local NodeTag, GroupTag, DeployableTag = "Entity Loot Node", "Entity Loot Group", "Entity Deployable"

-- item Type -> the Category chip it belongs to (Configs/ItemData, the Type field the game's info panels show)
local TypeCategories = {
	Firearm = "Weapons", Melee = "Weapons", Explosive = "Weapons", ["Placed Explosive"] = "Weapons", Detonator = "Weapons",
	Ammo = "Ammo",
	Attachment = "Attachments",
	Medical = "Medical",
	Consumable = "Food",
	Backpack = "Clothing",
}

-- Configs/Globals CosmeticSlots: items worn in these slots are clothing
local ClothingSlots = { Accessory = true, Belt = true, Bottom = true, Hat = true, Top = true, Vest = true }

-- the item data marks the game's hover text turns into the Rare / Special / Legacy / Event labels
local RarityMarks = { Rare = "RareItem", Special = "SpecialItem", Legacy = "LegacyItem", Event = "EventItem" }

-- The game tells you of its events (crashes, convoys, camps and the like) by putting a marker on your map ("Add Map
-- Marker", Interface/Map.lua) and taking it off again ("Remove Map Marker"). Both are heard here by going in front of the
-- game's handlers, which sit in a table that is an upvalue of Network.Add. Which events you are told about is up to the
-- server. Ones announced before this ran are read back off the map: its position there is the world position, flattened.
local function FindEvents()
	local Events = {} -- [id] = { Name, Position, Flat }
	local Kit = Esp(States, Base.OnCleanup, 0)

	local function Clean(Text)
		Text = string.gsub(tostring(Text), "<[^>]->", "")
		Text = string.gsub(Text, "%s+", " ")
		return (string.match(Text, "^%s*(.-)%s*$"))
	end

	local function ReadMap(Add, Remove)
		local Markers, Corner, Span
		for _, Value in debug.getupvalues(Remove) do
			if type(Value) == "table" then
				Markers = Value
			end
		end
		for _, Value in debug.getupvalues(Add) do
			if typeof(Value) == "CFrame" then
				Corner = Value
			elseif typeof(Value) == "Vector3" then
				Span = Value
			end
		end

		if not Markers or not Corner or not Span then
			return
		end

		for Id, Marker in Markers do
			local Label = Marker:FindFirstChild("TextLabel")
			local At = Marker.Position
			local World = Corner:PointToWorldSpace(Vector3.new(At.X.Scale * Span.X, 0, At.Y.Scale * Span.Z))

			if Label and not Events[Id] then
				Events[Id] = { Name = Clean(Label.Text), Position = World, Flat = true }
			end
		end
	end

	Tracker.NewThread(function()
		local Handlers

		-- the event markers are read out of the map script's handlers, which takes upvalues
		if not Support.Upvalues then
			return
		end

		while not Handlers do
			for _, Value in debug.getupvalues(Game.Libraries.Network.Add) do
				if type(Value) == "table" and rawget(Value, "Add Map Marker") and rawget(Value, "Remove Map Marker") then
					Handlers = Value
					break
				end
			end

			if not Handlers then
				task.wait(2) -- the map's script has not loaded yet
			end
		end

		local Add, Remove = Handlers["Add Map Marker"], Handlers["Remove Map Marker"]

		local function Added(Id, Data, ...)
			pcall(function()
				Events[Id] = { Name = Clean(Data.MapText), Position = Data.WorldPosition, Flat = false }
			end)
			return Add(Id, Data, ...)
		end

		local function Removed(Id, ...)
			Events[Id] = nil
			return Remove(Id, ...)
		end

		Handlers["Add Map Marker"], Handlers["Remove Map Marker"] = Added, Removed

		Base.OnCleanup(function()
			if Handlers["Add Map Marker"] == Added then
				Handlers["Add Map Marker"] = Add
			end
			if Handlers["Remove Map Marker"] == Removed then
				Handlers["Remove Map Marker"] = Remove
			end
		end)

		local Ok, Problem = pcall(ReadMap, Add, Remove)
		if not Ok then
			warn("[Citadelle] event finder: could not read the map: " .. tostring(Problem))
		end
	end)

	-- where an event is as seen from here: one read off the map has no height, so it is put level with the camera
	local function Where(Event, Camera)
		local Position = Event.Position
		if Event.Flat then
			Position = Vector3.new(Position.X, Camera.CFrame.Position.Y, Position.Z)
		end

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		return Position, (Position - (if Mine then Mine.Position else Camera.CFrame.Position)).Magnitude
	end

	if Kit.Ready then
		Tracker.Connection(RunService.RenderStepped:Connect(function()
			Kit.Clear()

			local Toggle = States["World/Events/Markers"]
			local Camera = workspace.CurrentCamera
			if not Toggle.Value or not Camera or not next(Events) then
				return
			end

			Kit.Begin()

			local Color, Opacity = Toggle.Color.Value, 1 - Toggle.Color.Alpha
			for _, Event in Events do
				local Position, Distance = Where(Event, Camera)
				local Point = Camera:WorldToViewportPoint(Position)

				if Point.Z > 0 then
					Kit.Stack({ { Event.Name, Color }, { `{math.round(Distance)} st`, Color } }, Point.X, Point.Y, Opacity, true)
				end
			end
		end))
	end

	Tracker.NewThread(function()
		while true do
			task.wait(0.5)

			local Camera = workspace.CurrentCamera
			if not States["World/Events/List"].Value or not Base.EventCard or not Camera then
				continue
			end

			local List = {}
			for _, Event in Events do
				local _, Distance = Where(Event, Camera)
				table.insert(List, { Event.Name, `{math.round(Distance)} st`, nil, Distance })
			end

			table.sort(List, function(A, B)
				return A[4] < B[4]
			end)

			Base.EventCard:Set(if #List > 0 then { Rows = List } else nil)
		end
	end)
end

return function(self)
	FindEvents()

	local Entities = Game.Libraries.Entities

	local ItemData
	pcall(function()
		ItemData = Game.Configs.ItemData
	end)

	local function CategoryOf(Data)
		if not Data then
			return "Other"
		end
		if Data.SubType == "Magazine" then
			return "Ammo"
		end
		if Data.EquipSlot and ClothingSlots[Data.EquipSlot] then
			return "Clothing"
		end
		return TypeCategories[Data.Type] or "Other"
	end

	-- the color for an item: a rare one has its own, the rest go by kind
	local function ColorOf(Data, Fallback, ByCategory)
		if not ByCategory then
			return Fallback
		end

		local Rarity
		if Data then
			for Option, Field in RarityMarks do
				if Data[Field] then
					Rarity = Option
					break
				end
			end
		end

		return (Rarity and RarityColors[Rarity]) or ItemCategoryColors[CategoryOf(Data)] or Fallback
	end

	local function PassesFilters(Data, Rarities, Categories)
		if not Categories[CategoryOf(Data)] then
			return false
		end

		local Marked = false
		if Data then
			for Option, Field in RarityMarks do
				if Data[Field] then
					Marked = true
					if Rarities[Option] then
						return true
					end
				end
			end
		end

		return not Marked and Rarities.Normal == true
	end

	-- the Watchlist box, "m4a1, medkit": each word matches any item whose name has it in
	local function WatchWords()
		local Words = {}
		for Piece in string.gmatch(string.lower(States["World/Loot/Watchlist"].Value or ""), "[^,]+") do
			local Word = string.match(Piece, "^%s*(.-)%s*$")
			if Word ~= "" then
				table.insert(Words, Word)
			end
		end
		return Words
	end

	local function IsWatched(Name, Words)
		-- no watchlist, the usual case: nothing to lower case for every item of every scan
		if not Words[1] then
			return false
		end

		local Lower = string.lower(Name)
		for _, Word in Words do
			if string.find(Lower, Word, 1, true) then
				return true
			end
		end
		return false
	end

	--// Index
	-- Tagged instances are kept in sets as they come and go, so a scan never walks the whole map. Only the ones in
	-- workspace count: the map's stored copies carry the same tags.
	local Tagged = { [NodeTag] = {}, [GroupTag] = {}, [DeployableTag] = {} }

	for Tag, Set in Tagged do
		local function Add(Instance)
			if Instance:IsDescendantOf(workspace) then
				-- what class it is never changes, so it is asked once here and not by every scan
				Set[Instance] = Instance:IsA("BasePart")
			end
		end

		for _, Instance in CollectionService:GetTagged(Tag) do
			Add(Instance)
		end

		Tracker.Connection(CollectionService:GetInstanceAddedSignal(Tag):Connect(Add))
		Tracker.Connection(CollectionService:GetInstanceRemovedSignal(Tag):Connect(function(Instance)
			Set[Instance] = nil
		end))
	end

	-- the live entity for an instance, nil until the server has answered for it or once it is gone
	local function EntityOf(Instance)
		local Entity = Entities:Find(Instance)
		if Entity and not Entity.Destroyed and Entity.GetState then
			return Entity
		end
		return nil
	end

	local function PartOf(Instance)
		if Instance:IsA("BasePart") then
			return Instance
		end
		if Instance:IsA("Model") then
			return Instance.PrimaryPart or Instance:FindFirstChildWhichIsA("BasePart", true)
		end
		return nil
	end

	local function DisplayName(Name)
		local Data = ItemData and ItemData[Name]
		return Data and Data.DisplayName or Name, Data
	end

	-- placed charges are named after the item's DeployableModelName, not the item (ItemInitializers/Placed Explosive)
	local DeployableNames = {}
	pcall(function()
		for _, Data in ItemData do
			if type(Data) == "table" and type(Data.DeployableModelName) == "string" and Data.DisplayName then
				DeployableNames[Data.DeployableModelName] = Data.DisplayName
			end
		end
	end)

	--// Scan
	-- Builds the list of marks to draw, watched items first and then nearest first:
	-- { Part, Label, Color, Opacity, Distance, Loot, Watched }.
	-- Mark tables are reused.
	local Marks, MarkCount = {}, 0
	local Alerted = {}

	local function AddMark(Part, Label, Color, Opacity, Distance, Loot, Watched)
		MarkCount += 1
		local Mark = Marks[MarkCount]
		if not Mark then
			Mark = {}
			Marks[MarkCount] = Mark
		end
		Mark.Part, Mark.Label, Mark.Color, Mark.Opacity, Mark.Distance, Mark.Loot = Part, Label, Color, Opacity, Distance, Loot
		Mark.Watched = Watched == true
	end

	local function ToggleColor(Flag)
		local Toggle = States[Flag]
		return Toggle.Color.Value, 1 - Toggle.Color.Alpha
	end

	local function Scan()
		MarkCount = 0

		local Enabled = States["World/Loot/Enabled"].Value
		local ShowContainers = Enabled and States["World/Loot/Containers"].Value
		local ShowItems = Enabled and States["World/Loot/Items"].Value
		local ShowDeployables = States["World/Deployables"].Value
		local Alert = States["World/Loot/Alert"].Value
		local ShowCorpses = States["World/Corpses"].Value

		if not (ShowContainers or ShowItems or ShowDeployables or ShowCorpses or Alert) then
			return
		end

		local Camera = workspace.CurrentCamera
		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Mine then Mine.Position elseif Camera then Camera.CFrame.Position else nil
		if not Origin then
			return
		end

		local MaxDistance = States["World/Loot/MaxDistance"].Value
		local AlertRange = States["World/Loot/AlertRange"].Value
		local Rarities = States["World/Loot/Rarity"].Value or {}
		local Categories = States["World/Loot/Category"].Value or {}

		-- items: every loot node holds the items on it in its DrawItems state, keyed by item id, each with the item's
		-- Name (and BagEmpty for bags). The node draws each one as a model kept in LootModels under the same id, which
		-- is unparented while it is being picked up.
		if ShowItems or Alert then
			local Reach = math.max(if ShowItems then MaxDistance else 0, if Alert then AlertRange else 0)
			local ItemColor, ItemOpacity = ToggleColor("World/Loot/Items")
			local ByCategory = States["World/Loot/CategoryColors"].Value
			local Words = WatchWords()
			local WatchColor = States["World/Loot/WatchColor"].Value
			local NewAlerts, Extra = {}, 0

			for Node, Solid in Tagged[NodeTag] do
				if not Solid or (Node.Position - Origin).Magnitude > Reach + 10 then
					continue
				end

				local Entity = EntityOf(Node)
				local Items = Entity and Entity:GetState("DrawItems")
				if type(Items) ~= "table" then
					continue
				end

				local Models = Entity.LootModels or {}
				for Key, Item in Items do
					if type(Item) ~= "table" or type(Item.Name) ~= "string" then
						continue
					end

					local Model = Models[Key]
					if Model and not Model.Parent then
						continue
					end

					local Part = Model and Model.PrimaryPart or Node
					local Distance = (Part.Position - Origin).Magnitude
					local Name, Data = DisplayName(Item.Name)

					-- a watched item shows whatever the filters say
					local Watched = IsWatched(Name, Words)
					if not Watched and not PassesFilters(Data, Rarities, Categories) then
						continue
					end

					if ShowItems and Distance <= MaxDistance then
						local Color = if Watched then WatchColor else ColorOf(Data, ItemColor, ByCategory)
						AddMark(Part, if Item.BagEmpty == true then Name .. " (empty)" else Name, Color, ItemOpacity, Distance, true, Watched)
					end

					if Alert and Distance <= AlertRange then
						local Id = tostring(Entity.Id) .. tostring(Key)
						if not Alerted[Id] then
							Alerted[Id] = true
							if #NewAlerts < MaxAlerts then
								table.insert(NewAlerts, `{Name} nearby ({math.floor(Distance)} studs)`)
							else
								Extra += 1
							end
						end
					end
				end
			end

			for _, Text in NewAlerts do
				Base.Notify({ Text = Text, Icon = "search" })
			end
			if Extra > 0 then
				Base.Notify({ Text = `{Extra} more items nearby`, Icon = "search" })
			end
		end

		-- containers: what is inside is only sent when one is opened, so they are all marked
		if ShowContainers then
			local Color, Opacity = ToggleColor("World/Loot/Containers")

			for Group in Tagged[GroupTag] do
				local Part = Group:IsA("Model") and Group.PrimaryPart
				if not Part then
					continue
				end

				local Distance = (Part.Position - Origin).Magnitude
				local Entity = Distance <= MaxDistance and EntityOf(Group)
				if not Entity then
					continue
				end

				local Interactable = Entity.Interactable
				local Label = Interactable and Interactable.VicinityTitle or "Container"
				if Entity:GetState("Locked") == true then
					Label ..= " (locked)"
				end

				AddMark(Part, Label, Color, Opacity, Distance, true)
			end
		end

		if ShowDeployables then
			local Color, Opacity = ToggleColor("World/Deployables")

			for Deployable in Tagged[DeployableTag] do
				local Part = PartOf(Deployable)
				if not Part then
					continue
				end

				local Distance = (Part.Position - Origin).Magnitude
				if Distance <= MaxDistance and EntityOf(Deployable) then
					AddMark(Part, DeployableNames[Deployable.Name] or (DisplayName(Deployable.Name)), Color, Opacity, Distance)
				end
			end
		end

		-- bodies lie in workspace.Corpses (Classes/Players.lua)
		local Corpses = ShowCorpses and workspace:FindFirstChild("Corpses")
		if Corpses then
			local Color, Opacity = ToggleColor("World/Corpses")

			for _, Corpse in Corpses:GetChildren() do
				local Part = PartOf(Corpse)
				if not Part then
					continue
				end

				local Distance = (Part.Position - Origin).Magnitude
				if Distance <= MaxDistance then
					AddMark(Part, if Players:FindFirstChild(Corpse.Name) then `{Corpse.Name}'s body` else "Corpse", Color, Opacity, Distance)
				end
			end
		end

		-- watched first, then nearest first: the draw cap drops the far ones, and a list is headed by what matters
		for Index = MarkCount + 1, #Marks do
			Marks[Index].Part = nil
		end
		local Sorted = table.move(Marks, 1, MarkCount, 1, {})
		table.sort(Sorted, function(A, B)
			if A.Watched ~= B.Watched then
				return A.Watched
			end
			return A.Distance < B.Distance
		end)
		table.move(Sorted, 1, MarkCount, 1, Marks)
	end

	Tracker.NewThread(function()
		while true do
			local Ok, Error = pcall(Scan)
			if not Ok then
				MarkCount = 0
				warn("[Citadelle] loot ESP:", Error)
			end
			task.wait(ScanEvery)
		end
	end)

	--// Draw
	-- The same drawing kit as the player ESP (Core/Esp). Marks that would write over each other share one list: the
	-- loot of a shelf reads top to bottom instead of as a pile of names.
	local Kit = Esp(States, Base.OnCleanup, 0)

	if not Kit.Ready then
		warn("[Citadelle] loot ESP: this executor cannot draw, nothing will be shown")
		return
	end

	Base.OnCleanup(function()
		MarkCount = 0
		table.clear(Marks)
	end)

	local Shown = {} -- { Mark, X, Y, Distance, Opacity } of the marks on screen this frame, nearest first
	local Lists, ListCount = {}, 0

	local function AddLine(List, Text, Color)
		List.Used += 1
		local Line = List.Lines[List.Used]
		if not Line then
			Line = {}
			List.Lines[List.Used] = Line
		end
		Line[1], Line[2] = Text, Color
	end

	-- puts a mark's name in the list near it, or starts one
	local function AddToList(X, Y, Mark, Distance, Color, Opacity, Height)
		local List

		for Index = 1, ListCount do
			local Other = Lists[Index]
			if math.abs(Other.X - X) < ListReach and math.abs(Other.Y - Y) < Height then
				List = Other
				break
			end
		end

		if not List then
			ListCount += 1
			List = Lists[ListCount]
			if not List then
				List = { Lines = {} }
				Lists[ListCount] = List
			end

			List.X, List.Y, List.Used, List.Extra, List.Opacity = X, Y, 0, 0, Opacity
		end

		if List.Used < ListLines then
			-- written out again only when the name or the number of studs is another one
			local Studs = math.floor(Distance)
			if Mark.Studs ~= Studs or Mark.Named ~= Mark.Label then
				Mark.Studs, Mark.Named, Mark.Text = Studs, Mark.Label, `{Mark.Label} [{Studs}]`
			end
			AddLine(List, Mark.Text, Color)
		else
			List.Extra += 1
		end
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		Kit.Clear()

		local Camera = workspace.CurrentCamera
		if MarkCount == 0 or not Camera then
			return
		end

		Kit.Begin()

		local LootNames = States["World/Loot/Names"].Value
		local Range = States["World/Loot/MaxDistance"].Value

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Mine then Mine.Position else Camera.CFrame.Position

		-- projected by hand, the same maths as Camera:WorldToViewportPoint, which is a call into the engine per mark
		local Viewport = Camera.ViewportSize
		local Inverse = Camera.CFrame:Inverse()
		local HalfW, HalfH = Viewport.X / 2, Viewport.Y / 2
		local Scale = HalfH / math.tan(math.rad(Camera.FieldOfView) / 2)

		local Total = 0

		for Index = 1, MarkCount do
			if Total >= MaxDraw then
				break
			end

			local Mark = Marks[Index]
			local Part = Mark.Part
			if not Part then
				continue
			end

			local Position = Part.Position
			local Relative = Inverse * Position
			local Depth = -Relative.Z
			if Depth <= 0.1 then
				continue
			end

			local X, Y = HalfW + Relative.X / Depth * Scale, HalfH - Relative.Y / Depth * Scale
			if X < 0 or X > Viewport.X or Y < 0 or Y > Viewport.Y then
				continue
			end

			-- an item being picked up has its model unparented, the part keeps its parent. Asked last: most marks are
			-- behind or beside you and are never asked
			if not Part:IsDescendantOf(workspace) then
				continue
			end

			Total += 1
			local Entry = Shown[Total]
			if not Entry then
				Entry = {}
				Shown[Total] = Entry
			end

			Entry.Mark, Entry.X, Entry.Y = Mark, X, Y
			Entry.Distance = (Position - Origin).Magnitude
			Entry.Opacity = Mark.Opacity * Kit.Fade(Entry.Distance, Range)
		end

		-- the dots, farthest first
		for Index = Total, 1, -1 do
			local Entry = Shown[Index]
			Kit.Body(Entry.Mark)
			Kit.Dot(Entry.X, Entry.Y, Entry.Mark.Color, Entry.Opacity)
		end

		-- the names, nearest first so that the nearest heads each list
		Kit.Body()
		ListCount = 0

		for Index = 1, Total do
			local Entry = Shown[Index]
			local Mark = Entry.Mark

			-- Show Names only covers loot, deployables and bodies always carry their name
			if LootNames or not Mark.Loot then
				AddToList(Entry.X, Entry.Y, Mark, Entry.Distance, Mark.Color, Entry.Opacity, Kit.TextSize * 2.5)
			end
		end

		for Index = ListCount, 1, -1 do
			local List = Lists[Index]

			if List.Extra > 0 then
				AddLine(List, `+{List.Extra} more`, Color3.fromRGB(210, 210, 210))
			end

			Kit.Stack(List.Lines, List.X, List.Y - 5, List.Opacity, true, List.Used)
		end
	end))
end
