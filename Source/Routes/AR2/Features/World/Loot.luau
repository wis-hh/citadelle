local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local ScanEvery = 0.25 -- seconds between looks at the world, the frames in between only draw what was found
local MaxDraw = 250 -- marks drawn at most, the nearest ones win
local MaxAlerts = 3 -- notifications at once, the rest are folded into one line
local DotRadius = 3

local Black = Color3.new(0, 0, 0)
local FontSizes = { Small = 13, Medium = 15, Large = 18 }

local Immediate = DrawingImmediate
local Fonts = (Immediate and Immediate.Fonts) or (Drawing and Drawing.Fonts) or {}
local TextFont = Fonts.Plex or Fonts.UI or 2
local PaintLayer = 2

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

return function(self)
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

	--// Index
	-- Tagged instances are kept in sets as they come and go, so a scan never walks the whole map. Only the ones in
	-- workspace count: the map's stored copies carry the same tags.
	local Tagged = { [NodeTag] = {}, [GroupTag] = {}, [DeployableTag] = {} }

	for Tag, Set in Tagged do
		local function Add(Instance)
			if Instance:IsDescendantOf(workspace) then
				Set[Instance] = true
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

	-- vehicle names come from the vehicle's own Config module, the same way the game's mouse-over text gets them
	local VehicleNames = setmetatable({}, { __mode = "k" })
	local function VehicleName(Model)
		local Name = VehicleNames[Model]
		if not Name then
			local Ok, Result = pcall(function()
				return Game.Interface.Vehicle:GetDisplayName(Model)
			end)
			Name = if Ok and type(Result) == "string" then Result else Model.Name
			VehicleNames[Model] = Name
		end
		return Name
	end

	--// Scan
	-- Builds the list of marks to draw: { Part, Label, Color, Opacity, Distance, Loot }. Mark tables are reused.
	local Marks, MarkCount = {}, 0
	local Alerted = {}

	local function AddMark(Part, Label, Color, Opacity, Distance, Loot)
		MarkCount += 1
		local Mark = Marks[MarkCount]
		if not Mark then
			Mark = {}
			Marks[MarkCount] = Mark
		end
		Mark.Part, Mark.Label, Mark.Color, Mark.Opacity, Mark.Distance, Mark.Loot = Part, Label, Color, Opacity, Distance, Loot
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
		local ShowVehicles = States["World/Vehicles"].Value
		local ShowDeployables = States["World/Deployables"].Value
		local Alert = States["World/Loot/Alert"].Value

		if not (ShowContainers or ShowItems or ShowVehicles or ShowDeployables or Alert) then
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
			local NewAlerts, Extra = {}, 0

			for Node in Tagged[NodeTag] do
				if not Node:IsA("BasePart") or (Node.Position - Origin).Magnitude > Reach + 10 then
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

					if not PassesFilters(Data, Rarities, Categories) then
						continue
					end

					if ShowItems and Distance <= MaxDistance then
						AddMark(Part, if Item.BagEmpty == true then Name .. " (empty)" else Name, ItemColor, ItemOpacity, Distance, true)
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

		-- vehicles are few and the server keeps them all in workspace.Vehicles, so they have no distance limit
		local Folder = ShowVehicles and workspace:FindFirstChild("Vehicles")
		if Folder then
			local Color, Opacity = ToggleColor("World/Vehicles")

			for _, Vehicle in Folder:GetChildren() do
				local Part = Vehicle:IsA("Model") and PartOf(Vehicle)
				if Part then
					AddMark(Part, VehicleName(Vehicle), Color, Opacity, (Part.Position - Origin).Magnitude)
				end
			end
		end

		-- nearest first, so the draw cap drops the far ones
		for Index = MarkCount + 1, #Marks do
			Marks[Index].Part = nil
		end
		if MarkCount > MaxDraw then
			local Sorted = table.move(Marks, 1, MarkCount, 1, {})
			table.sort(Sorted, function(A, B)
				return A.Distance < B.Distance
			end)
			table.move(Sorted, 1, MarkCount, 1, Marks)
		end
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
	-- Same immediate drawing as the player ESP: the queue is filled in RenderStepped and replayed in the paint callback.
	local Queue, Count = {}, 0

	local function Push(Kind, A, B, C, D, E, F, G, H, I)
		Count += 1
		local Command = Queue[Count]
		if not Command then
			Command = {}
			Queue[Count] = Command
		end

		Command[1], Command[2], Command[3], Command[4], Command[5] = Kind, A, B, C, D
		Command[6], Command[7], Command[8], Command[9], Command[10] = E, F, G, H, I
	end

	local Arity = { FilledCircle = 5, Circle = 6, Text = 7, OutlinedText = 9 }

	if not Immediate then
		warn("[Citadelle] loot ESP: this executor has no DrawingImmediate, nothing will be drawn")
		return
	end

	local Paint = Immediate.GetPaint(PaintLayer):Connect(function()
		for Index = 1, Count do
			local Command = Queue[Index]
			local Kind = Command[1]
			Immediate[Kind](table.unpack(Command, 2, Arity[Kind] + 1))
		end
	end)

	Base.OnCleanup(function()
		Count = 0
		MarkCount = 0
		table.clear(Marks)
		pcall(function()
			Paint:Disconnect()
		end)
	end)

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		Count = 0

		local Camera = workspace.CurrentCamera
		if MarkCount == 0 or not Camera then
			return
		end

		local LootNames = States["World/Loot/Names"].Value
		local TextSize = FontSizes[States["Visuals/Players/TextSize"].Value] or FontSizes.Medium
		local Outline = States["Visuals/Players/TextOutline"].Value

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Origin = if Mine then Mine.Position else Camera.CFrame.Position

		for Index = 1, math.min(MarkCount, MaxDraw) do
			local Mark = Marks[Index]
			local Part = Mark.Part
			-- an item being picked up has its model unparented, the part keeps its parent
			if not Part or not Part:IsDescendantOf(workspace) then
				continue
			end

			local Position = Part.Position
			local Screen, OnScreen = Camera:WorldToViewportPoint(Position)
			if not OnScreen then
				continue
			end

			local Point = Vector2.new(Screen.X, Screen.Y)
			Push("FilledCircle", Point, DotRadius + 1, Black, Mark.Opacity, 12)
			Push("FilledCircle", Point, DotRadius, Mark.Color, Mark.Opacity, 12)

			-- Show Name only covers loot, vehicles and deployables always carry their name
			if LootNames or not Mark.Loot then
				local Text = `{Mark.Label} [{math.floor((Position - Origin).Magnitude)}]`
				local At = Vector2.new(Screen.X, Screen.Y - DotRadius - TextSize - 1)
				if Outline then
					Push("OutlinedText", At, TextFont, TextSize, Mark.Color, Mark.Opacity, Black, Mark.Opacity, Text, true)
				else
					Push("Text", At, TextFont, TextSize, Mark.Color, Mark.Opacity, Text, true)
				end
			end
		end
	end))
end
