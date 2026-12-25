local Base = require("@core/Base")
local Skins = require("../../Skins")

local States = Base.Flags

local RarityColors = {
	["Very Rare"] = Color3.fromRGB(235, 75, 75),
	["Rare"] = Color3.fromRGB(170, 85, 240),
	["Uncommon"] = Color3.fromRGB(75, 140, 255),
	["Common"] = Color3.fromRGB(150, 165, 185),
	["No Drop Chance"] = Color3.fromRGB(230, 185, 60),
}

-- 0.025 -> "2.5%"
local function Percent(Chance)
	local Number = Chance * 100
	return if Number >= 10 then `{math.round(Number)}%` else `{math.round(Number * 10) / 10}%`
end

-- true when A goes before B. Ties, and the plain name sort, go by name
local function ByName(A, B)
	return A.Name < B.Name
end

local function ByChance(A, B, RarestFirst)
	-- skins with no chance go last either way: there is nothing to rank them by
	if (A.Chance == nil) ~= (B.Chance == nil) then
		return A.Chance ~= nil
	end
	if A.Chance ~= B.Chance then
		if RarestFirst then
			return A.Chance < B.Chance
		end
		return A.Chance > B.Chance
	end
	return ByName(A, B)
end

local Sorts = {
	["Rarest First"] = function(A, B)
		return ByChance(A, B, true)
	end,
	["Most Common First"] = function(A, B)
		return ByChance(A, B, false)
	end,
	["Name A to Z"] = ByName,
	["Name Z to A"] = function(A, B)
		return ByName(B, A)
	end,
	["Color"] = function(A, B)
		local HueA, SaturationA = A.Color:ToHSV()
		local HueB, SaturationB = B.Color:ToHSV()
		-- greys have no real hue, they go after the colors
		local GreyA, GreyB = SaturationA < 0.15, SaturationB < 0.15
		if GreyA ~= GreyB then
			return GreyB
		end
		if not GreyA and HueA ~= HueB then
			return HueA < HueB
		end
		return ByName(A, B)
	end,
	["Owned First"] = function(A, B)
		if A.Owned ~= B.Owned then
			return A.Owned
		end
		return ByName(A, B)
	end,
}

-- The skin changer's page. Painting your guns is Skins.luau's work, this only picks.
return function(self)
	local Tab = Base.Window:Tab({
		Name = "Skins",
		Icon = "cube",
		Wide = true,
	})

	-- the weapon and the cards first, so a whole page of them is in view, the rest under
	local Section = Tab:Section({ Name = "Weapon Skins", Icon = "cube" })

	local First = Section:Row()
	local Weapon = First:Dropdown({
		Name = "Weapon",
		Options = {},
		Multi = false,
		MaxRows = 8,
		Tooltip = "The gun the cards below are for.",
		Flag = "Skins/Weapon",
	})
	local Sort = First:Dropdown({
		Name = "Sort By",
		Options = { "Rarest First", "Most Common First", "Name A to Z", "Name Z to A", "Color", "Owned First" },
		Default = "Rarest First",
		Multi = false,
		Flag = "Skins/Sort",
	})
	local Second = Section:Row()
	local Rarity = Second:Dropdown({
		Name = "Rarity",
		Options = { "All", "Very Rare", "Rare", "Uncommon", "Common", "No Drop Chance" },
		Default = "All",
		Multi = false,
		Tooltip = "By the skin's chance in its shop pack. No Drop Chance: not rolled by any pack.",
		Flag = "Skins/Rarity",
	})
	local Pack = Second:Dropdown({
		Name = "Pack",
		Options = { "All Packs" },
		Default = "All Packs",
		Multi = false,
		MaxRows = 8,
		Flag = "Skins/Pack",
	})
	local Third = Section:Row()
	local Show = Third:Dropdown({
		Name = "Show",
		Options = { "Everything", "Owned", "Not Owned", "Favorites" },
		Default = "Everything",
		Multi = false,
		Flag = "Skins/Show",
	})
	local Search = Third:Textbox({ Name = "Search", Placeholder = "Search skins", NoSave = true })

	local Gallery
	local Chosen = nil -- the weapon's item name

	--// Previews
	local Clean = {} -- item name -> a copy of the gun made ready to be looked at

	local function Prepared(Entry)
		local Model = Clean[Entry.Name]
		if Model then
			return Model
		end

		Model = Entry.Template:Clone()

		-- what the game hides when it shows a gun: the handle and the spare magazine its reload moves
		local Animation = Model:FindFirstChild("AmmoAnimation")
		for _, Part in if Animation then Animation:GetDescendants() else {} do
			if Part:IsA("BasePart") then
				Part.Transparency = 1
			end
		end
		if Model.PrimaryPart then
			Model.PrimaryPart.Transparency = 1
		end

		Clean[Entry.Name] = Model
		return Model
	end

	-- the gun side on, filling the card
	local function Frame(Viewport, Model)
		local Box, Size = Model:GetBoundingBox()
		local Side = if Size.X <= Size.Z then Box.RightVector else Box.LookVector
		local Long, Thick = math.max(Size.X, Size.Z), math.min(Size.X, Size.Z)

		local Camera = Instance.new("Camera")
		Camera.FieldOfView = 30
		local Half = math.tan(math.rad(Camera.FieldOfView / 2))
		local Aspect = 1.6 -- the cards are wider than tall
		local Distance = math.max(Long / 2 / (Half * Aspect), Size.Y / 2 / Half) * 1.08 + Thick / 2

		Camera.CFrame = CFrame.lookAt(Box.Position + Side * Distance, Box.Position)
		Camera.Parent = Viewport
		Viewport.CurrentCamera = Camera
	end

	local function Draw(Entry, Skin)
		return function(Viewport)
			local Model = Prepared(Entry):Clone()
			if Skin then
				Skins.Paint(Model, Skin.Data)
			end
			Viewport.Ambient = Color3.fromRGB(200, 200, 200)
			Viewport.LightColor = Color3.fromRGB(255, 255, 255)
			Viewport.LightDirection = Vector3.new(-1, -2, -1)
			Model.Parent = Viewport
			Frame(Viewport, Model)
		end
	end

	--// Cards
	-- every card is a painted 3D model, so a list is only built while the page can be seen (the gun you hold changes
	-- it, menu open or not). One left over is built when the page is next looked at
	local CardsDue, WardrobeDue = false, false

	local function Shown()
		return Base.Window.Visible and Base.Window.CurrentTab == Tab
	end

	local function Cards()
		CardsDue = not Shown()
		if CardsDue then
			return
		end

		local Entry = Chosen and Skins.ByName[Chosen]
		if not Entry then
			Gallery:SetItems({})
			return
		end

		local Filter = string.lower(Search.Value or "")
		local Wanted, Kind, From = Show.Value, Rarity.Value, Pack.Value
		local Found = {}

		for _, Skin in Skins.List do
			local Owned = Skins.Owned(Skin.Id)

			if Filter ~= "" and not string.find(string.lower(Skin.Name), Filter, 1, true) then
				continue
			end
			if Kind ~= "All" and Skins.Rarity(Skin.Chance) ~= Kind then
				continue
			end
			if From ~= "All Packs" and not Skin.Packs[From] then
				continue
			end
			if (Wanted == "Owned" and not Owned) or (Wanted == "Not Owned" and Owned) then
				continue
			end
			if Wanted == "Favorites" and not Skins.Favorite(Skin.Id) then
				continue
			end

			table.insert(Found, { Skin = Skin, Name = Skin.Name, Chance = Skin.Chance, Color = Skin.Color, Owned = Owned })
		end
		table.sort(Found, Sorts[Sort.Value] or Sorts["Rarest First"])

		local Items = {}
		-- Default takes the skin off, it is there whatever is filtered out
		if Filter == "" then
			table.insert(Items, { Key = false, Name = "Default", Draw = Draw(Entry, nil) })
		end

		for _, One in Found do
			local Skin = One.Skin
			table.insert(Items, {
				Key = Skin.Id,
				Name = Skin.Name,
				Color = RarityColors[Skins.Rarity(Skin.Chance)],
				Tag = if One.Owned then "OWNED" else nil,
				Note = Skin.Chance and Percent(Skin.Chance),
				Draw = Draw(Entry, Skin),
			})
		end

		Gallery:SetItems(Items)
		Gallery:SetSelected(Skins.Get(Chosen) or false)
	end

	Gallery = Section:Gallery({
		Name = "Skin Cards",
		Columns = 4,
		CellHeight = 78,
		Height = 246,
		Empty = "Waiting for the game to load its skins",
		Callback = function(Id)
			if not Chosen then
				return
			end

			Skins.Set(Chosen, Id or nil)
			if Id and States["Skins/Real"].Value then
				Skins.PaintReal(Chosen, Id)
			end
		end,
	})

	--@ character skins
	local Character = Tab:Section({ Name = "Character Skins", Icon = "smile" })

	local Top = Character:Row()
	local Slot = Top:Dropdown({
		Name = "Slot",
		Options = table.clone(Skins.Slots),
		Default = "Hat",
		Multi = false,
		MaxRows = 8,
		Tooltip = "Where it is worn. Top and Bottom list the 3D pieces: plain shirts and trousers cannot be shown.",
		Flag = "Skins/Slot",
	})
	local Find = Top:Textbox({ Name = "Search", Placeholder = "Search items", NoSave = true })

	local Outfit
	local Items = nil -- what can be worn, once read

	-- the item seen from the front, filling the card
	local function Wear(Template)
		return function(Viewport)
			local Model = Template:Clone()
			Viewport.Ambient = Color3.fromRGB(200, 200, 200)
			Viewport.LightColor = Color3.fromRGB(255, 255, 255)
			Viewport.LightDirection = Vector3.new(-1, -2, 1)
			Model.Parent = Viewport

			-- the primary parts are only what the rest hangs on, and the game hides them
			for _, Part in Model:GetDescendants() do
				if Part:IsA("BasePart") and Part.Parent:IsA("Model") and Part.Parent.PrimaryPart == Part then
					Part.Transparency = 1
				end
			end

			local Box, Size = Model:GetBoundingBox()
			local Camera = Instance.new("Camera")
			Camera.FieldOfView = 30
			local Half = math.tan(math.rad(Camera.FieldOfView / 2))
			local Distance = math.max(Size.X / 2 / (Half * 1.6), Size.Y / 2 / Half) * 1.15 + Size.Z / 2
			Camera.CFrame = CFrame.lookAt(Box.Position + Vector3.new(0.35, 0.15, -1).Unit * Distance, Box.Position)
			Camera.Parent = Viewport
			Viewport.CurrentCamera = Camera
		end
	end

	local function Wardrobe()
		WardrobeDue = Items ~= nil and not Shown()
		if not Items or WardrobeDue then
			return
		end

		local Wanted = string.lower(Find.Value or "")
		local List = {}
		if Wanted == "" then
			table.insert(List, { Key = false, Name = "Your Own" })
		end
		for _, Item in Items[Slot.Value] or {} do
			if Wanted == "" or string.find(string.lower(Item.Label), Wanted, 1, true) then
				table.insert(List, { Key = Item.Name, Name = Item.Label, Draw = Wear(Item.Template) })
			end
		end

		Outfit:SetItems(List)
		Outfit:SetSelected(Skins.Outfit()[Slot.Value] or false)
	end

	Outfit = Character:Gallery({
		Name = "Outfit Cards",
		Columns = 4,
		CellHeight = 78,
		Height = 246,
		Empty = "Waiting for the game to load its items",
		Callback = function(Name)
			Skins.Wear(Slot.Value, Name or nil)
		end,
	})
	Character:Button({
		Name = "Take Everything Off",
		Tooltip = "Back to what you really wear. Character skins only change what you see.",
		Callback = function()
			Skins.Undress()
		end,
	})

	Slot:OnChanged(Wardrobe)
	Find:OnChanged(Wardrobe)
	Skins.OnOutfit(function()
		Outfit:SetSelected(Skins.Outfit()[Slot.Value] or false)
	end)

	local Loader = task.spawn(function()
		repeat
			Items = Skins.Wearables()
			if not Items then
				task.wait(1)
			end
		until Items
		Wardrobe()
	end)

	--@ options
	local Options = Tab:Section({ Name = "Options", Icon = "gear" })

	Options:Toggle({
		Name = "Follow Held Weapon",
		Default = true,
		Tooltip = "Picks the gun you are holding in the list above.",
		Flag = "Skins/Follow",
	})
	Options:Toggle({
		Name = "Real Skin When Owned",
		Default = true,
		Tooltip = "For skins marked OWNED the game is asked to paint your gun, so everyone sees it. Any other skin shows on your screen only.",
		Flag = "Skins/Real",
	})
	Options:Button({
		Name = "Use This Skin On Every Gun",
		Callback = function()
			local Id = Chosen and Skins.Get(Chosen)
			if not Id then
				Base.Notify({ Text = "Pick a skin first.", Icon = "cube" })
				return
			end
			Skins.SetAll(Id)
		end,
	})
	Options:Button({
		Name = "Clear All Skins",
		Confirm = true,
		Callback = function()
			Skins.SetAll(nil)
		end,
	})

	--// Keeping the page in step
	local NameOf = {} -- label in the list -> item name

	local function Pick(Name)
		if Name == Chosen or not Skins.ByName[Name] then
			return
		end

		Chosen = Name
		Cards()
	end

	Weapon:OnChanged(function(Label)
		if NameOf[Label] then
			Pick(NameOf[Label])
		end
	end)
	for _, Control in { Search, Sort, Rarity, Pack, Show } do
		Control:OnChanged(Cards)
	end
	Skins.OnChanged(function()
		if Chosen then
			Gallery:SetSelected(Skins.Get(Chosen) or false)
		end
	end)

	local Follower = task.spawn(function()
		while not Skins.Load() do
			task.wait(1)
		end

		local Labels = {}
		for _, Entry in Skins.Weapons do
			table.insert(Labels, Entry.Label)
			NameOf[Entry.Label] = Entry.Name
		end
		Weapon:SetOptions(Labels)

		local Packs = table.clone(Skins.Packs)
		table.insert(Packs, 1, "All Packs")
		Pack:SetOptions(Packs)

		local Held = nil
		local First = NameOf[Weapon.Value] or (Skins.Weapons[1] and Skins.Weapons[1].Name)
		if First then
			Pick(First)
			Weapon:Set(Skins.ByName[First].Label)
		end

		while true do
			-- only when what you hold changes, so another gun can be picked from the list while you hold one
			local Now = Skins.Held()
			if States["Skins/Follow"].Value and Now ~= Held and Skins.ByName[Now] then
				Weapon:Set(Skins.ByName[Now].Label)
				Pick(Now)
			end
			Held = Now
			task.wait(0.25)
		end
	end)

	local Builder = task.spawn(function()
		while true do
			task.wait(0.1)

			if (CardsDue or WardrobeDue) and Shown() then
				if CardsDue then
					Cards()
				end
				if WardrobeDue then
					Wardrobe()
				end
			end
		end
	end)

	Base.OnCleanup(function()
		task.cancel(Follower)
		task.cancel(Loader)
		task.cancel(Builder)
	end)
end
