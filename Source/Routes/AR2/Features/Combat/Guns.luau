local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local AllModes = { "Semiautomatic", "Burst", "Automatic" }
local ReloadEvery = 1.5 -- seconds between reload attempts, the game answers a failed one with an error message

local function Equipped()
	local Current = Game.Classes.Players.get()
	local Character = Current and Current.Character
	local Item = Character and Character.EquippedItem

	if Item and Item.Type == "Firearm" then
		return Character, Item
	end

	return Character, nil
end

return function(self)
	--@ all fire modes: a gun carries the list of modes the E key cycles through
	-- The original list is kept per gun and put back when this is turned off. The game tells the server about every
	-- change with "Change Firemode", so a mode the gun does not really have is the server's to refuse.
	local Original = setmetatable({}, { __mode = "k" })

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local _, Item = Equipped()

		if not Item then
			return
		end

		if States["Combat/Guns/AllFireModes"].Value then
			if not Original[Item] then
				Original[Item] = { Modes = Item.FireModes }
				Item.FireModes = table.clone(AllModes)
			end
		elseif Original[Item] then
			Item.FireModes = Original[Item].Modes
			Original[Item] = nil
		end
	end))

	--@ auto reload: the same call the reload key makes
	-- A gun is empty when its magazine attachment, or its internal magazine, has nothing left to shoot.
	local function IsEmpty(Item)
		local Magazine = Item.Attachments and Item.Attachments.Ammo

		if Magazine then
			return (Magazine.WorkingAmount or 0) <= 0
		end

		if Item.FireConfig and Item.FireConfig.InternalMag then
			return (Item.WorkingAmount or 0) <= 0
		end

		return false
	end

	local Last = 0

	Tracker.NewThread(function()
		while true do
			task.wait(0.25)

			if States["Combat/Guns/AutoReload"].Value and os.clock() - Last > ReloadEvery then
				local Character, Item = Equipped()

				if Item and not Item.Reloading and Item.OnReload and IsEmpty(Item) then
					Last = os.clock()
					pcall(Item.OnReload, Item, Character)
				end
			end
		end
	end)

	--@ auto fill mags: the same "Fill from box" the inventory menu sends for a magazine
	-- A magazine is filled when at least Minimum Rounds would go into it. Each magazine is only
	-- asked once every few seconds, the server answers asynchronously.
	local Asked = {}

	Tracker.NewThread(function()
		while true do
			task.wait(1)

			if not States["Combat/Guns/AutoFillMags"].Value then
				continue
			end

			local Current = Game.Classes.Players.get()
			local Character = Current and Current.Character
			local Inventory = Character and Character.Inventory

			if not Inventory or not Inventory.Containers then
				continue
			end

			local Loose, Magazines = {}, {}

			for _, Container in Inventory.Containers do
				if Container.IsCarried then
					for _, Item in Container.Occupants do
						if Item.Type == "Ammo" then
							if Item.SubType == "Magazine" then
								if Item.Capacity and Item.Amount < Item.Capacity then
									table.insert(Magazines, Item)
								end
							elseif Item.Amount > 0 then
								Loose[Item.Caliber] = (Loose[Item.Caliber] or 0) + Item.Amount
							end
						end
					end
				end
			end

			for _, Magazine in Magazines do
				-- "Fill from box" moves as many rounds as fit, so that is the smaller of the room and the loose ammo
				local Missing = Magazine.Capacity - Magazine.Amount
				local Available = Loose[Magazine.Caliber] or 0
				local Moved = math.min(Missing, Available)

				if Moved >= States["Combat/Guns/MinFillRounds"].Value and os.clock() - (Asked[Magazine.Id] or 0) > 4 then
					Asked[Magazine.Id] = os.clock()
					Loose[Magazine.Caliber] = Available - Moved
					pcall(Inventory.Request, Inventory, "FillAmmo", Magazine.Id)
					task.wait(0.3)
				end
			end
		end
	end)

	--@ vehicle equip
	-- Character:Equip refuses an item while seated unless the item has CanEquipInVehicles (Classes/Characters.lua),
	-- and that is the only seated check on equipping and firing. The flag is set on the item's inner table
	-- (Classes/Items.lua keeps an item's own fields there, behind a proxy) so the item's Changed signal stays quiet,
	-- and cleared again when this is turned off. Sitting down still unequips (SetSitting), equip again once seated.
	local Granted = setmetatable({}, { __mode = "k" }) -- inner item table -> true

	local function Ungrant()
		for Inner in Granted do
			pcall(rawset, Inner, "CanEquipInVehicles", nil)
		end
		table.clear(Granted)
	end

	local function Grant(Item)
		local Inner = type(Item) == "table" and rawget(Item, "__item")

		if Inner and not Granted[Inner] and Item.Type == "Firearm" and not Item.CanEquipInVehicles then
			rawset(Inner, "CanEquipInVehicles", true)
			Granted[Inner] = true
		end
	end

	Tracker.NewThread(function()
		while true do
			task.wait(0.5)

			if not States["Combat/Guns/VehicleEquip"].Value then
				if next(Granted) then
					Ungrant()
				end
				continue
			end

			local Current = Game.Classes.Players.get()
			local Character = Current and Current.Character
			local Inventory = Character and Character.Inventory

			if not Inventory or type(Inventory.Equipment) ~= "table" then
				continue
			end

			-- an equipment slot holds an item, or a list of items under Items
			for _, Value in Inventory.Equipment do
				if type(Value) ~= "table" then
					continue
				end

				local List = rawget(Value, "Items")

				if type(List) == "table" then
					for _, Item in List do
						Grant(Item)
					end
				else
					Grant(Value)
				end
			end
		end
	end)

	--@ grab ground ammo
	-- Items on the ground are "Loot Node" entities (Entities/Loot Nodes.lua). Each item on a node has an interactable
	-- whose action is what the "Take" prompt runs, and the Interact interface sends its result as "Client Interacted"
	-- { interactable id, false, nil, item id } (Interface/Interact.lua sendInteractUse). Ammo within reach that the
	-- inventory has room for (ItemPickupCheck, the same check the prompt shows "Out of space" from) is taken the same
	-- way, one item at a time.
	local PickupReach = 9 -- studs, the game's default interact distance is 10
	local Taken = {}

	local function GetRegistry()
		for _, Value in debug.getupvalues(Game.Libraries.Entities.Find) do
			if type(Value) == "table" then
				return Value
			end
		end
		return nil
	end

	Tracker.NewThread(function()
		local Registry = nil

		while true do
			task.wait(0.35)

			if not States["Combat/Guns/GrabAmmo"].Value then
				continue
			end

			local Current = Game.Classes.Players.get()
			local Character = Current and Current.Character
			local Inventory = Character and Character.Inventory
			local Root = Character and Character.RootPart

			if not Inventory or not Root or (Character.Health and Character.Health:Get() <= 0) then
				continue
			end

			Registry = Registry or GetRegistry()
			if not Registry then
				continue
			end

			local ItemData = Game.Configs.ItemData
			local Now = os.clock()
			local Pick = nil

			for _, Entity in Registry do
				if type(Entity) ~= "table" or Entity.Type ~= "Loot Node" or type(Entity.Interactables) ~= "table" then
					continue
				end

				if typeof(Entity.Position) == "Vector3" and (Entity.Position - Root.Position).Magnitude > PickupReach + 6 then
					continue
				end

				local Drawn = Entity:GetState("DrawItems")
				if type(Drawn) ~= "table" then
					continue
				end

				for ItemId, Interactable in Entity.Interactables do
					local Data = Drawn[ItemId]
					local Config = Data and ItemData[Data.Name]

					-- BagEmpty is only set on bags, those have their own Open/Transfer prompt
					if not Config or Config.Type ~= "Ammo" or Data.BagEmpty ~= nil or type(Interactable.InteractAction) ~= "function" then
						continue
					end

					if Now - (Taken[Interactable.Id] or 0) < 3 then
						continue
					end

					local Ok, Position = pcall(Interactable.GetPosition, Interactable)
					if not Ok or typeof(Position) ~= "Vector3" or (Position - Root.Position).Magnitude > PickupReach then
						continue
					end

					local Fits, Room = pcall(Inventory.ItemPickupCheck, Inventory, Inventory:FindItem(ItemId) or Config)
					if Fits and Room then
						Pick = Interactable
						break
					end
				end

				if Pick then
					break
				end
			end

			if Pick then
				Taken[Pick.Id] = Now

				-- the prompt's own action first (it hides the model and plays the pickup sound), then what the game
				-- sends with its result. Sent through pcall so the caller the game notes is a C function.
				local Results = table.pack(pcall(Pick.InteractAction, Character, false))

				if Results[1] then
					local Network = Game.Libraries.Network
					pcall(Network.Send, Network, "Client Interacted", Pick.Id, false, nil, table.unpack(Results, 2, Results.n))
				end
			end
		end
	end)

	Base.OnCleanup(function()
		for Item, Saved in Original do
			Item.FireModes = Saved.Modes
		end
		table.clear(Original)
		Ungrant()
	end)
end
