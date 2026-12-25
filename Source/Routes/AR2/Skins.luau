--// Skins: the game's weapon skins, put on any gun, and its clothing and gear, worn on your character
-- A skin is a module under ReplicatedStorage.WeaponSkins holding, per pattern, a texture and a tint for two channels.
-- The game paints a gun by the SkinId the server keeps on the item (Libraries/GunBuilder.lua applyFirearmSkin). The
-- same painting is done here to the model in your hands, so any skin shows on your screen. For a skin your account
-- owns the game is also asked to paint the item, which is what everyone else then sees.
local Base = require("@core/Base")
local Game = require("./Game")

local Window = Base.Window
local Flag = "Skins/Choices"
local TextureName = "Skin Texture" -- the game's name for them, so its own cleanup takes these off too

local Skins = {
	List = {}, -- { Id, Name, Data, Color, Chance, Packs }, by name
	ById = {},
	Packs = {}, -- the names of the shop's packs that have skins, by name
	Weapons = {}, -- { Name, Label, Template }, by label
	ByName = {},
	Bared = {}, -- SpecialMesh -> the texture Plain Color took off it (Features/Visuals/Cosmetics.luau)
}

-- Calls into the game are made on a thread of their own: one that has run the game's code can come back with the game's
-- lower permissions, and those cannot make the menu's objects. None of these calls yield.
local function Aside(Callback)
	local Results
	task.spawn(function()
		Results = table.pack(pcall(Callback))
	end)

	if Results and Results[1] then
		return table.unpack(Results, 2, Results.n)
	end
	return nil
end

--// Your choices, a skin per weapon, kept with your configs
local Listeners = {}
local Choices = { Value = {}, ResetTo = { Value = {} } } -- ResetTo: what a shared config leaves out

function Choices:Set(Value)
	self.Value = if type(Value) == "table" then table.clone(Value) else {}
	for _, Listener in Listeners do
		task.spawn(Listener)
	end
end

Window.Flags[Flag] = Choices
if Window.UnclaimedValues and Window.UnclaimedValues[Flag] ~= nil then
	Choices:Set(Window.UnclaimedValues[Flag])
	Window.UnclaimedValues[Flag] = nil
end

--// Character skins: an item of the game's worn on your own screen over what you really wear, a choice per slot
-- Shirts and trousers that are only a texture are kept on the server, so of those slots only the 3D ones can be shown.
Skins.Slots = { "Hat", "Accessory", "Vest", "Backpack", "Belt", "Top", "Bottom" }

local OutfitFlag = "Skins/Outfit"
local OutfitListeners = {}
local Outfit = { Value = {}, ResetTo = { Value = {} } } -- slot -> item name

function Outfit:Set(Value)
	self.Value = if type(Value) == "table" then table.clone(Value) else {}
	for _, Listener in OutfitListeners do
		task.spawn(Listener)
	end
end

Window.Flags[OutfitFlag] = Outfit
if Window.UnclaimedValues and Window.UnclaimedValues[OutfitFlag] ~= nil then
	Outfit:Set(Window.UnclaimedValues[OutfitFlag])
	Window.UnclaimedValues[OutfitFlag] = nil
end

function Skins.Outfit(): { [string]: string }
	return Outfit.Value
end

function Skins.Wear(Slot: string, Name: string?)
	local New = table.clone(Outfit.Value)
	New[Slot] = Name
	Outfit:Set(New)
end

function Skins.Undress()
	Outfit:Set({})
end

function Skins.OnOutfit(Listener)
	table.insert(OutfitListeners, Listener)
end

-- slot -> { { Name, Model, Label, Template, Clothing } } by label, once the game's data is read. Hides: item name -> what
-- it hides of you besides limbs, which are marked on the models
local Worn = nil

function Skins.Wearables()
	if Worn then
		return Worn
	end

	local Items, ItemData = Aside(function()
		return Game.Libraries.Resources:Find("ReplicatedStorage.Assets.Items"), Game.Configs.ItemData
	end)
	if not (Items and ItemData) then
		return nil
	end

	local Found, Taken, Hides = {}, {}, {}
	for _, Slot in Skins.Slots do
		Found[Slot] = {}
	end

	for Name, Config in ItemData do
		if Config.HidesHair or Config.HidesFaceDecal then
			Hides[Name] = { Hair = Config.HidesHair and true, Face = Config.HidesFaceDecal and true }
		end

		local Slot = Config.EquipSlot
		local List = Slot and Found[Slot]
		if not List or ((Slot == "Top" or Slot == "Bottom") and not Config.Is3DClothing) then
			continue
		end

		local Model = Config.RealName or Config.DisplayName
		local Template = (Model and Items:FindFirstChild(Model)) or Items:FindFirstChild(Name)
		if Template then
			local Label = Config.DisplayName or Name
			if Taken[Label] then
				Label = `{Label} ({Name})`
			end
			Taken[Label] = true
			table.insert(List, { Name = Name, Model = Model, Label = Label, Template = Template, Clothing = Config.Is3DClothing == true })
		end
	end

	for _, List in Found do
		table.sort(List, function(A, B)
			return A.Label < B.Label
		end)
	end

	Found.Hides = Hides
	Worn = Found
	return Worn
end

function Skins.OnChanged(Listener)
	table.insert(Listeners, Listener)
end

function Skins.Get(Weapon: string): string?
	return Choices.Value[Weapon]
end

function Skins.Set(Weapon: string, Id: string?)
	local New = table.clone(Choices.Value)
	New[Weapon] = Id
	Choices:Set(New)
end

function Skins.SetAll(Id: string?)
	local New = {}
	if Id then
		for _, Weapon in Skins.Weapons do
			New[Weapon.Name] = Id
		end
	end
	Choices:Set(New)
end

--// What the game has
-- The shop's packs say which skins they hold (Configs/ShopConfig.lua reads the same folders). A rolled pack gives each
-- skin a weight, and its share of the pack's weights is its chance. A skin in several packs keeps its best chance.
local function ReadPacks()
	local Shop = game:GetService("ReplicatedStorage"):FindFirstChild("ShopConfig")
	if not Shop then
		return
	end

	local Seen = {}
	for _, FolderName in { "Skins", "ItemPacks", "Products", "Passes" } do
		local Folder = Shop:FindFirstChild(FolderName)

		for _, Module in if Folder then Folder:GetDescendants() else {} do
			if not Module:IsA("ModuleScript") or string.sub(Module.Name, 1, 1) == "." then
				continue
			end

			local Config = Aside(function()
				return require(Module)
			end)
			if type(Config) ~= "table" then
				continue
			end

			local Pack = Config.DisplayName or Module.Name
			local function Holds(Id)
				local Skin = Skins.ById[Id]
				if Skin then
					Skin.Packs[Pack] = true
					Seen[Pack] = true
				end
				return Skin
			end

			if type(Config.RollsSkins) == "table" then
				local Total = 0
				for _, Weight in Config.RollsSkins do
					Total += Weight
				end

				for Id, Weight in Config.RollsSkins do
					local Skin = Holds(Id)
					local Chance = Total > 0 and Weight / Total
					if Skin and Chance and (not Skin.Chance or Chance > Skin.Chance) then
						Skin.Chance = Chance
					end
				end
			end

			for _, Id in if type(Config.GivesSkins) == "table" then Config.GivesSkins else {} do
				Holds(Id)
			end
		end
	end

	table.clear(Skins.Packs)
	for Pack in Seen do
		table.insert(Skins.Packs, Pack)
	end
	table.sort(Skins.Packs)
end

-- the game's own names for how likely a thing is (Interface/.../Journal/Records.lua), used for a skin's chance
function Skins.Rarity(Chance: number?): string
	if not Chance then
		return "No Drop Chance"
	elseif Chance >= 0.25 then
		return "Common"
	elseif Chance >= 0.1 then
		return "Uncommon"
	elseif Chance >= 0.03 then
		return "Rare"
	end
	return "Very Rare"
end

-- true once the skins and weapons are read, false while the game is not ready for it
function Skins.Load(): boolean
	if #Skins.List > 0 then
		return true
	end

	local SkinFolder, Items, ItemData = Aside(function()
		local Resources = Game.Libraries.Resources
		return Resources:Find("ReplicatedStorage.WeaponSkins"), Resources:Find("ReplicatedStorage.Assets.Items"), Game.Configs.ItemData
	end)

	if not (SkinFolder and Items and ItemData) then
		return false
	end

	local List = {}
	for _, Module in SkinFolder:GetDescendants() do
		if Module:IsA("ModuleScript") then
			local Data = Aside(function()
				return require(Module)
			end)

			local First = type(Data) == "table" and type(Data.Patterns) == "table" and Data.Patterns["1"]
			if First and First.Channel1 and First.Channel2 then
				local Entry = {
					Id = Module.Name,
					Name = Data.DisplayName or Module.Name,
					Data = Data,
					Color = Color3.new(First.Channel1[2], First.Channel1[3], First.Channel1[4]),
					Packs = {},
				}
				table.insert(List, Entry)
				Skins.ById[Entry.Id] = Entry
			end
		end
	end
	table.sort(List, function(A, B)
		return A.Name < B.Name
	end)

	local Weapons = {}
	local Taken = {} -- two items can share a display name, the list is picked from by it
	for Name, Config in ItemData do
		local Template = Config.CanTakeCosmeticSkins and Items:FindFirstChild(Name)
		if Template then
			local Label = Config.DisplayName or Name
			if Taken[Label] then
				Label = `{Label} ({Name})`
			end
			Taken[Label] = true

			local Weapon = { Name = Name, Label = Label, Template = Template }
			table.insert(Weapons, Weapon)
			Skins.ByName[Name] = Weapon
		end
	end
	table.sort(Weapons, function(A, B)
		return A.Label < B.Label
	end)

	ReadPacks()

	Skins.List, Skins.Weapons = List, Weapons
	return #List > 0
end

--// Painting (as the game does it, without calling its code)
function Skins.Strip(Model: Instance)
	for _, Object in Model:GetDescendants() do
		if Object:IsA("Texture") and Object.Name == TextureName then
			Object:Destroy()
		elseif Object:IsA("SpecialMesh") then
			local Color = Object:GetAttribute("OriginalVertexColor")
			local Texture = Object:GetAttribute("OriginalTextureId")

			if Color then
				Object.VertexColor = Color
			end
			if Texture then
				Object.TextureId = Texture
				Skins.Bared[Object] = nil
			end
		end
	end
end

local function Tint(Channel)
	return Color3.new(Channel[2], Channel[3], Channel[4])
end

local function NewTexture(Part, Image, Color, Layer, Face)
	local Texture = Instance.new("Texture")
	Texture.Name = TextureName
	Texture.Texture = Image
	Texture.Color3 = Color
	Texture.Transparency = Part.Transparency
	Texture.ZIndex = Layer
	if Face then
		Texture.Face = Face
	end
	Texture.Parent = Part
	return Texture
end

-- paints the model and returns what was put on it, to see later whether the game has repainted it
function Skins.Paint(Model: Instance, Data)
	Skins.Strip(Model)

	-- one texture a part is enough to see later whether they were taken off: they all are, or none
	local Record = { Textures = {}, Meshes = {}, Patterned = 0 }

	for _, Part in Model:GetDescendants() do
		local Key = Part:GetAttribute("SkinPattern")
		if Key then
			Record.Patterned += 1
		end
		if Key and not Data.Patterns[Key] then
			Key = Part:GetAttribute("BackupPattern")
		end

		local Pattern = Key and Data.Patterns[Key]
		if not Pattern then
			continue
		end

		local First, Second = Pattern.Channel1, Pattern.Channel2

		if Part:IsA("MeshPart") then
			for _, Face in Enum.NormalId:GetEnumItems() do
				NewTexture(Part, First[1], Tint(First), 1, Face)
				NewTexture(Part, Second[1], Tint(Second), 2, Face)
			end
			table.insert(Record.Textures, Part:FindFirstChild(TextureName))
		else
			local Mesh = Part:FindFirstChildOfClass("SpecialMesh")
			if Mesh then
				if not Mesh:GetAttribute("OriginalVertexColor") then
					Mesh:SetAttribute("OriginalVertexColor", Mesh.VertexColor)
				end
				if not Mesh:GetAttribute("OriginalTextureId") then
					Mesh:SetAttribute("OriginalTextureId", Mesh.TextureId)
				end

				local Color = Tint(First)
				Mesh.VertexColor = Vector3.new(Color.R, Color.G, Color.B)
				Mesh.TextureId = First[1]
				table.insert(Record.Meshes, { Mesh = Mesh, TextureId = Mesh.TextureId })

				local Texture = Part:FindFirstChildOfClass("Texture")
				if Texture then
					Texture.Texture = Second[1]
					Texture.Color3 = Tint(Second)
					Texture.Transparency = Part.Transparency
					table.insert(Record.Textures, Texture)
				else
					table.insert(Record.Textures, NewTexture(Part, Second[1], Tint(Second), 1))
				end
			end
		end
	end

	Record.Count = #Model:GetDescendants()
	return Record
end

-- the game repainted it, or something was attached to it since
local function Stale(Model, Record): boolean
	local Inside = Model:GetDescendants()
	if #Inside ~= Record.Count then
		-- only a part a skin goes on counts: the game also puts its reload sounds in the gun
		local Patterned = 0
		for _, Object in Inside do
			if Object:GetAttribute("SkinPattern") then
				Patterned += 1
			end
		end

		if Patterned ~= Record.Patterned then
			return true
		end
		Record.Count = #Inside
	end
	for _, Texture in Record.Textures do
		if not Texture.Parent then
			return true
		end
	end
	for _, Entry in Record.Meshes do
		if (Skins.Bared[Entry.Mesh] or Entry.Mesh.TextureId) ~= Entry.TextureId then
			return true
		end
	end
	return false
end

--// Your own guns
local Painted = {} -- model -> what was put on it

local function Character()
	return Aside(function()
		local Current = Game.Classes.Players.get()
		return Current and Current.Character
	end)
end

-- the gun in your hands, as the item's name
function Skins.Held(): string?
	local Own = Character()
	local Item = Own and Own.EquippedItem
	return Item and Item.Name
end

-- the skin the server has on what you hold, put back when yours is taken off
local function RealSkin(Own, Name)
	local Item = Own.EquippedItem
	if Item and Item.Name == Name then
		return Skins.ById[Item.SkinId]
	end

	local Equipment = Own.Inventory and Own.Inventory.Equipment
	for _, Slot in { "Primary", "Secondary" } do
		local Gun = Equipment and Equipment[Slot]
		if Gun and Gun.Name == Name then
			return Skins.ById[Gun.SkinId]
		end
	end

	return nil
end

function Skins.Apply()
	if not next(Choices.Value) and not next(Painted) then
		return
	end

	local Own = Character()
	local Model = Own and Own.Instance
	if not Model then
		return
	end

	for _, FolderName in { "Equipped", "Equipment" } do
		local Folder = Model:FindFirstChild(FolderName)

		for _, Gun in if Folder then Folder:GetChildren() else {} do
			local Skin = Skins.ById[Choices.Value[Gun.Name]]
			local Record = Painted[Gun]

			if Skin then
				if not Record or Record.Id ~= Skin.Id or Stale(Gun, Record) then
					Record = Skins.Paint(Gun, Skin.Data)
					Record.Id = Skin.Id
					Painted[Gun] = Record
				end
			elseif Record then
				Skins.Strip(Gun)
				local Real = RealSkin(Own, Gun.Name)
				if Real then
					Skins.Paint(Gun, Real.Data)
				end
				Painted[Gun] = nil
			end
		end
	end

	for Gun in Painted do
		if not Gun.Parent then
			Painted[Gun] = nil
		end
	end
end

--// The server's side
function Skins.Favorite(Id: string): boolean
	return Aside(function()
		return Game.Libraries.Purchases:IsSkinFavorited(Id)
	end) == true
end

function Skins.Owned(Id: string): boolean
	return Aside(function()
		return Game.Libraries.Purchases:HasSkin(Id)
	end) == true
end

-- asks the game to paint every one of this weapon you carry, as its own Skins page does. Only for a skin you own: the
-- server decides, and everyone sees what it accepts
function Skins.PaintReal(Weapon: string, Id: string): number
	if not Skins.Owned(Id) then
		return 0
	end

	local Own = Character()
	local Inventory = Own and Own.Inventory
	if not Inventory then
		return 0
	end

	local Items = {}
	local function Add(Item)
		if Item and Item.Name == Weapon and Item.SkinId ~= Id then
			table.insert(Items, Item)
		end
	end

	for _, Item in Inventory.Equipment or {} do
		Add(Item)
	end
	for _, Container in Inventory.Containers or {} do
		if Container.IsCarried then
			for _, Item in Container.Occupants do
				Add(Item)
			end
		end
	end

	for _, Item in Items do
		task.spawn(function()
			Inventory:Request("Paint", Item.Id, Id)
		end)
	end
	return #Items
end

--// Keeping them painted
local Running = task.spawn(function()
	local Told = nil

	while true do
		if #Skins.List == 0 then
			if next(Choices.Value) then
				Skins.Load()
			end
		else
			local Ok, Problem = pcall(Skins.Apply)
			if not Ok and Problem ~= Told then
				Told = Problem
				warn("[Citadelle] skins:", Problem)
			end
		end
		task.wait(0.1)
	end
end)

Base.OnCleanup(function()
	task.cancel(Running)

	for Gun in Painted do
		pcall(Skins.Strip, Gun)

		local Own = Character()
		local Real = Own and RealSkin(Own, Gun.Name)
		if Real then
			pcall(Skins.Paint, Gun, Real.Data)
		end
	end
	table.clear(Painted)
end)

return Skins
