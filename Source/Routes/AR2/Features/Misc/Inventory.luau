local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Hooks = require("@core/Hooks")
local Packing = require("@core/Packing")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local function GetCharacter()
	local Current = Game.Classes.Players.get()
	return Current and Current.Character
end

local function GetInventory()
	local Character = GetCharacter()
	return Character, Character and Character.Inventory
end

local Notify = Base.Notify

return function(self)
	local Interactables = Game.Classes.Interactables
	-- the buttons in the Inventory tab call these
	local Actions = {}
	Game.Inventory = Actions

	--@ interact through walls
	-- Every interactable is a table made by Interactables.new and its instance carries the "__Interactable" tag, so
	-- they can all be reached through CollectionService and Interactables.find. The game has to see every part in its
	-- SightParts before it can be used. With only your own root part in that list, the line of sight check is from you
	-- to yourself and always passes. It is a plain field on the table, so setting it takes priority over the value the
	-- Interact Config gives, and clearing it puts the game's own value back.
	local Changed = setmetatable({}, { __mode = "k" })
	local Near = 30 -- studs: the game only looks 13 studs around you for things to use

	local function Restore(Interactable)
		local Saved = Changed[Interactable]
		if not Saved then
			return
		end

		Changed[Interactable] = nil
		pcall(function()
			Interactable.SightParts = Saved.Sight
		end)
	end

	local function Apply(Interactable, Root)
		if not Changed[Interactable] then
			Changed[Interactable] = { Sight = rawget(Interactable, "SightParts") }
		end

		Interactable.SightParts = { Root }
	end

	Tracker.NewThread(function()
		while true do
			task.wait(0.5)

			local Walls = States["Misc/Interact/Walls"].Value
			local Character = GetCharacter()
			local Root = Character and Character.RootPart
			Root = Root or (Character and Character.Instance and Character.Instance:FindFirstChild("HumanoidRootPart"))

			if Walls and Root then
				for _, Instance in CollectionService:GetTagged("__Interactable") do
					local Interactable = Interactables.find(Instance)

					-- only the ones near you, the rest are left to the game
					if Interactable then
						local Ok, Position = pcall(Interactable.GetPosition, Interactable)

						if Ok and Position and (Position - Root.Position).Magnitude <= Near then
							pcall(Apply, Interactable, Root)
						else
							Restore(Interactable)
						end
					end
				end
			elseif next(Changed) then
				for Interactable in Changed do
					Restore(Interactable)
				end
			end
		end
	end)

	--@ instant interact in the inventory
	-- Searching a container from the inventory's list is not the prompt: Interface/MainMenuClasses/InventoryClasses/Vicinity
	-- makes a card for it, takes how long to hold from the interactable's first action (read once, when the card is made,
	-- so a card that was already there keeps its old time), sends the "Search" request when the card is pressed, and
	-- cancels it when the button is let go (or the mouse leaves the card) before that time is up. The prompt's hold time
	-- is already zeroed by the inputPrompt hook (Hooks.luau), so here a press starts the search with no time left to
	-- hold, whatever the card was made with, and letting go no longer cancels it. The search itself is run by the server
	-- from the request, this cannot make it shorter. Auto Search presses the cards for you, one at a time.
	-- Vicinity is a module of its own, not one of the Framework's, so it is found among the loaded modules.
	local function FindVicinity()
		local Ok, Modules = pcall(function()
			return getloadedmodules()
		end)

		if Ok and type(Modules) == "table" then
			for _, Module in Modules do
				if Module.Name == "Vicinity" then
					local Loaded, Result = pcall(require, Module)

					if Loaded and type(Result) == "table" and type(rawget(Result, "Hold")) == "function" then
						return Result
					end
				end
			end
		end

		return nil
	end

	local Vicinity = FindVicinity()

	if Vicinity and type(rawget(Vicinity, "LetGo")) == "function" and type(rawget(Vicinity, "Scan")) == "function" then
		local Hold, LetGo, Scan

		Hold = Hooks.new(Vicinity.Hold, function(Class, Searching)
			if States["Misc/InstantUse"].Value and type(Searching) == "table" then
				Searching.Seconds = 0
			end

			return Hold(Class, Searching)
		end).Reference

		LetGo = Hooks.new(Vicinity.LetGo, function(Class, ...)
			local Searching = Class.Searching

			-- a search that is still wanted keeps going, one for a container that has left the list is cancelled as usual
			if States["Misc/InstantUse"].Value and type(Searching) == "table" and Class.Entries[Searching.Id] == Searching then
				return
			end

			return LetGo(Class, ...)
		end).Reference

		Scan = Hooks.new(Vicinity.Scan, function(Class, ...)
			local Results = table.pack(Scan(Class, ...))

			if States["Misc/InstantUse"].Value and States["Misc/Interact/AutoSearch"].Value and not Class.Searching then
				for _, Entry in Class.Entries do
					if Entry.State == "Search" and not Entry.Locked and Entry.Card then
						pcall(Class.Hold, Class, Entry)
						break
					end
				end
			end

			return table.unpack(Results, 1, Results.n)
		end).Reference
	else
		warn("[Citadelle] instant interact: could not find the inventory's search list (getloadedmodules or the Vicinity module)")
	end

	--@ no inventory blur
	-- The inventory is a tab of the main menu. The menu sets this blur's Size once when the client is ready and turns
	-- it on and off with the menu every frame, so the size is saved here and put back when the toggle is turned off.
	local BlurSize = nil

	local function RestoreBlur()
		local Blur = Lighting:FindFirstChild("GameMenuBlur")
		if Blur and BlurSize then
			Blur.Size = BlurSize
		end
		BlurSize = nil
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		if States["Misc/Interact/NoBlur"].Value then
			local Blur = Lighting:FindFirstChild("GameMenuBlur")
			if Blur and Blur.Size ~= 0 then
				BlurSize = Blur.Size
				Blur.Size = 0
			end
		elseif BlurSize then
			RestoreBlur()
		end
	end))

	--@ auto consume
	-- The character keeps Health, Energy (food) and Hydration (drink) as Stats, and :Get(true) is how full each is from 0
	-- to 1. Items say what they give back at once in UseValue.<Stat> (a number, can be negative) and over time in
	-- UseRestore.<Stat>.Amount. Character:EquipOverwriteUseSequence
	-- is the same call the inventory's Consume button makes: it equips the item, plays the use animation, tells the
	-- server, then puts your gun back.
	local LastConsume = 0

	local function FindItem(Inventory, Stat, Medical)
		local Best, BestAmount

		for _, Container in Inventory.Containers do
			if Container.IsCarried then
				for _, Item in Container.Occupants do
					local Value = Item.UseValue and Item.UseValue[Stat]
					local Restore = Item.UseRestore and Item.UseRestore[Stat]

					if Item.ConsumeConfig and (Item.Type == "Consumable" or (Medical and Item.Type == "Medical")) then
						local Amount = (if type(Value) == "number" then Value else 0)
							+ (if type(Restore) == "table" and type(Restore.Amount) == "number" then Restore.Amount else 0)

						-- the smallest one that helps, so a big item is not wasted on a small gap
						if Amount > 0 and (not Best or Amount < BestAmount) then
							Best, BestAmount = Item, Amount
						end
					end
				end
			end
		end

		return Best
	end

	local PayingOut = {} -- stat -> until when what was last used is still filling it

	Tracker.NewThread(function()
		while true do
			task.wait(1)

			if not States["Misc/Consume/Enabled"].Value or os.clock() - LastConsume < 4 then
				continue
			end

			local Character, Inventory = GetInventory()

			if not Character or not Inventory or Character.UsingItem ~= false or Character.Sitting then
				continue
			end

			if not Character.Health or Character.Health:Get() <= 0 then
				continue
			end

			local Medical = States["Misc/Consume/Medical"].Value
			local Wanted = {
				{ Stat = "Hydration", Below = States["Misc/Consume/Drink"].Value, Medical = false },
				{ Stat = "Energy", Below = States["Misc/Consume/Eat"].Value, Medical = false },
				{ Stat = "Health", Below = States["Misc/Consume/Heal"].Value, Medical = Medical },
			}

			for _, Need in Wanted do
				local Bar = Character[Need.Stat]

				if Bar and os.clock() >= (PayingOut[Need.Stat] or 0) and Bar:Get(true) * 100 < Need.Below then
					local Item = FindItem(Inventory, Need.Stat, Need.Medical)

					if Item then
						LastConsume = os.clock()

						local Restore = Item.UseRestore and Item.UseRestore[Need.Stat]
						if type(Restore) == "table" and type(Restore.Time) == "number" then
							PayingOut[Need.Stat] = os.clock() + Restore.Time
						end

						task.spawn(function()
							local Ok, Used = pcall(Character.EquipOverwriteUseSequence, Character, Item)

							if Ok and Used and States["Misc/Consume/Notify"].Value then
								Notify(string.format("Used %s (%s at %d%%)", Item.DisplayName or Item.Name, Need.Stat, math.round(Bar:Get(true) * 100)), "check")
							end
						end)

						break
					end
				end
			end
		end
	end)

	--@ auto loot
	-- Takes things from what the game lists next to your inventory: the ground (Inventory.GroundContainer) and any
	-- container that has been searched (those not carried). It asks for one item at a time with the game's own requests,
	-- the ones the item menu sends (Interface/MainMenuClasses/InventoryClasses/ItemMenu): "Equip" {item} to put it in its
	-- slot, swapping what is there, and "Pickup" {item, where it lies} to take it. The server decides each one. Searching
	-- containers is left to Auto Search.
	local Refused = {} -- item id -> when it may be asked for again

	-- how good a gun is, by the number picked. Damage and fire rate are on the item's FireConfig (rounds a minute)
	local function Score(Gun, By)
		local Config = Gun.FireConfig
		if not Config then
			return 0
		end

		if By == "Muzzle Velocity" then
			return tonumber(Config.MuzzleVelocity) or 0
		end

		local Damage = (tonumber(Config.Damage) or 0) * (tonumber(Config.PelletCount) or 1)
		if By == "Damage Per Shot" then
			return Damage
		end

		local Rate = Config.AutoFireRate or Config.SemiFireRate or Config.BurstFireRate or Config.FireRate
		return Damage * (tonumber(Rate) or 0) / 60
	end

	local function Fits(Gun, Item)
		if not Gun.FireConfig or Item.Caliber ~= Gun.Caliber then
			return false
		end

		if Gun.FireConfig.InternalMag then
			return Item.Type == "Ammo" and Item.SubType ~= "Magazine"
		end

		return Item.SubType == "Magazine" and type(Gun.MagazineTypes) == "table" and table.find(Gun.MagazineTypes, Item.Name) ~= nil
	end

	local function Restores(Item, Stat)
		local Value = Item.UseValue and Item.UseValue[Stat]
		local Restore = Item.UseRestore and Item.UseRestore[Stat]

		return (type(Value) == "number" and Value or 0) + (type(Restore) == "table" and tonumber(Restore.Amount) or 0) > 0
	end

	-- what you have: worn and slotted items, and everything in what you carry
	local function Owned(Inventory)
		local Guns, Stored = {}, {}

		local function Worn(Item)
			if type(Item) == "table" and Item.Type == "Firearm" then
				table.insert(Guns, Item)
			end
		end

		for _, Value in Inventory.Equipment do
			if type(Value) ~= "table" then
				continue
			end

			local List = rawget(Value, "Items")
			if type(List) == "table" then
				for _, Item in List do
					Worn(Item)
				end
			else
				Worn(Value)
			end
		end

		for _, Item in Inventory.Utilities do
			table.insert(Stored, Item)
		end

		for _, Container in Inventory.Containers do
			if Container.IsCarried then
				for _, Item in Container.Occupants do
					table.insert(Stored, Item)
				end
			end
		end

		return Guns, Stored
	end

	local function Count(List, Test)
		local Total = 0
		for _, Item in List do
			if Test(Item) then
				Total += 1
			end
		end
		return Total
	end

	-- the request that takes this item, when it is wanted: "Equip", "Pickup" or nothing
	local function Wanted(Inventory, Item, Guns, Stored)
		if Item.Type == "Firearm" then
			local Slot = Item.EquipSlot
			local Current = Slot and Inventory.Equipment[Slot]

			if Slot and not Inventory:IsEquipped(Slot) then
				return "Equip"
			end

			if States["Misc/Loot/Upgrade"].Value and type(Current) == "table" and not rawget(Current, "Items") then
				local By = States["Misc/Loot/RankBy"].Value
				-- clearly better only, so two near equal guns are not swapped back and forth
				if Score(Item, By) > Score(Current, By) * 1.1 then
					return "Equip"
				end
			end

			if Count(Stored, function(Other) return Other.Type == "Firearm" end) < States["Misc/Loot/SpareGuns"].Value then
				return "Pickup"
			end

			return nil
		end

		for _, Gun in Guns do
			if Fits(Gun, Item) then
				if Gun.FireConfig.InternalMag then
					local Rounds = 0
					for _, Other in Stored do
						if Fits(Gun, Other) then
							Rounds += tonumber(Other.Amount) or 0
						end
					end

					return if Rounds < States["Misc/Loot/Rounds"].Value then "Pickup" else nil
				end

				local Mags = Count(Stored, function(Other) return Fits(Gun, Other) and (tonumber(Other.Amount) or 0) > 0 end)
				return if Mags < States["Misc/Loot/Mags"].Value and (tonumber(Item.Amount) or 0) > 0 then "Pickup" else nil
			end

			-- loose rounds of the caliber, to fill magazines with
			if Item.Type == "Ammo" and Item.SubType ~= "Magazine" and Item.Caliber == Gun.Caliber then
				local Rounds = 0
				for _, Other in Stored do
					if Other.Type == "Ammo" and Other.SubType ~= "Magazine" and Other.Caliber == Gun.Caliber then
						Rounds += tonumber(Other.Amount) or 0
					end
				end

				return if Rounds < States["Misc/Loot/Rounds"].Value then "Pickup" else nil
			end
		end

		if Item.Type == "Ammo" then
			return nil
		end

		if Item.ConsumeConfig then
			local function Under(Flag, Test)
				return if Count(Stored, Test) < States[Flag].Value then "Pickup" else nil
			end

			if Item.Type == "Medical" then
				return Under("Misc/Loot/Meds", function(Other) return Other.Type == "Medical" end)
			end

			for Flag, Stat in { ["Misc/Loot/Food"] = "Energy", ["Misc/Loot/Drinks"] = "Hydration" } do
				if Restores(Item, Stat) then
					return Under(Flag, function(Other) return Other.ConsumeConfig ~= nil and Restores(Other, Stat) end)
				end
			end

			return nil
		end

		if not States["Misc/Loot/Gear"].Value then
			return nil
		end

		-- clothing and bags into empty slots
		if Item.EquipSlot and not Inventory:IsEquipped(Item.EquipSlot) then
			return "Equip"
		end

		-- gear with a perk (flashlight, binoculars, map and the like) into a free utility slot
		if Item.CanSlotAsUtility and not Item.AutoSlottingBlocked
			and Count(Stored, function(Other) return Other.Name == Item.Name end) == 0
			and Inventory:ItemPickupCheck(Item)
		then
			return "Pickup"
		end

		return nil
	end

	local Carried = {} -- ids of what you have carried since Auto Loot went on: dropping one is meant

	local function Remember(Inventory)
		for _, Container in Inventory.Containers do
			if Container.IsCarried then
				for _, Item in Container.Occupants do
					Carried[Item.Id] = true
				end
			end
		end
		for _, Value in Inventory.Equipment or {} do
			if type(Value) == "table" then
				local List = rawget(Value, "Items")
				for _, Item in if type(List) == "table" then List else { Value } do
					if type(Item) == "table" and Item.Id then
						Carried[Item.Id] = true
					end
				end
			end
		end
	end

	local function LootOnce()
		local Character, Inventory = GetInventory()

		if Inventory then
			Remember(Inventory)
		end

		if not Character or not Inventory or Character.UsingItem ~= false
			or not Character.Health or Character.Health:Get() <= 0
		then
			return
		end

		local Guns, Stored = Owned(Inventory)
		local Now = os.clock()

		for _, Container in Inventory.Containers do
			if Container.IsCarried or (Container == Inventory.GroundContainer and not States["Misc/Loot/Ground"].Value) then
				continue
			end

			for _, Item in Container.Occupants do
				if Item.Destroyed or Carried[Item.Id] or Now < (Refused[Item.Id] or 0) then
					continue
				end

				local Verb = Wanted(Inventory, Item, Guns, Stored)
				if not Verb or (Verb == "Pickup" and not Inventory:ItemPickupCheck(Item)) then
					continue
				end

				-- whatever the answer, not asked again for a while: a swap that failed would be asked for forever
				Refused[Item.Id] = Now + 15

				if Verb == "Equip" then
					Inventory:RequestAndWait("Equip", Item.Id)
				else
					Inventory:RequestAndWait("Pickup", Item.Id, Container.Id)
				end

				return true
			end
		end
	end

	Tracker.NewThread(function()
		while true do
			task.wait(0.25)

			if not States["Misc/Loot/Enabled"].Value then
				table.clear(Refused)
				table.clear(Carried)
				continue
			end

			local Ok, Took = pcall(LootOnce)
			if not Ok then
				warn("[Citadelle] auto loot: " .. tostring(Took))
				task.wait(5)
			elseif Took then
				task.wait(States["Misc/Loot/Delay"].Value)
			end
		end
	end)

	--@ drop everything and organize: both send the game's own requests all at once and then wait for the answers
	-- Inventory:Request returns as soon as the request is sent, and the server answers each by number, in the order they
	-- were sent, through RequestFinished
	local Busy = false

	-- how many of these the server agreed to
	local function SendAll(Inventory, Requests)
		local Waiting, Sent, Answered, Agreed = {}, 0, 0, 0
		local Connection = Inventory.RequestFinished:Connect(function(Number, Success)
			if Waiting[Number] then
				Waiting[Number] = nil
				Answered += 1
				if Success then
					Agreed += 1
				end
			end
		end)

		for _, Request in Requests do
			local Ok, Number = pcall(Inventory.Request, Inventory, table.unpack(Request))
			if Ok and Number then
				Waiting[Number] = true
				Sent += 1
			end
		end

		local Until = os.clock() + 5
		while Answered < Sent and os.clock() < Until do
			task.wait(0.05)
		end

		pcall(Connection.Disconnect, Connection)
		return Agreed
	end

	-- one of these at a time, on a thread of its own
	local function Run(Work)
		if Busy then
			return
		end

		local _, Inventory = GetInventory()
		if not Inventory then
			return
		end

		Busy = true
		task.spawn(function()
			local Ok, Error = pcall(Work, Inventory)
			Busy = false

			if not Ok then
				warn(`[Citadelle] inventory: {Error}`)
			end
		end)
	end

	function Actions.DumpAll()
		Run(function(Inventory)
			local Dropped = 0

			-- again for what is left, in case the server turned some away for coming too fast
			for _ = 1, 3 do
				local Requests = {}

				for _, Container in Inventory.Containers do
					if Container.IsCarried then
						for _, Item in Container.Occupants do
							-- worn bags are equipment, not occupants, so they stay on you
							if not Item.Destroyed then
								table.insert(Requests, { "Drop", Item.Id, Item.Rotated })
							end
						end
					end
				end

				if #Requests == 0 then
					break
				end

				local Agreed = SendAll(Inventory, Requests)
				Dropped += Agreed

				if Agreed == 0 then
					break
				end

				task.wait(0.3)
			end

			Notify(Dropped .. " items dropped", "check")
		end)
	end

	-- the carried grids and what is in them, in the shape Core/Packing works with
	local function Snapshot(Inventory)
		local Model = Game.Libraries.InventoryModel
		local Containers, Items = {}, {}

		for _, Container in Inventory.Containers do
			-- the ground and searched containers are not yours, and a bag stored inside another cannot be moved into
			if not Container.IsCarried or Container.IsGround or not Model.isOpen(Container) then
				continue
			end

			table.insert(Containers, { Id = Container.Id, Width = Container.Size[1], Height = Container.Size[2] })

			for _, Item in Container.Occupants do
				if not Item.Destroyed and Item.GridPosition and Item.GridSize then
					table.insert(Items, {
						Id = Item.Id,
						Name = tostring(Item.Name),
						Group = `{Item.Type}/{Item.SubType}`,
						Width = Item.GridSize[1],
						Height = Item.GridSize[2],
						Rotated = Item.Rotated == true,
						CanTurn = Item.IconRotationDirection ~= 0,
						-- the game does not let a bag with things in it, or something carried by hand, be moved
						Fixed = Model.hasContents(Item) == true or Model.isHandCarried(Item) == true,
						Container = Container.Id,
						X = Item.GridPosition[1],
						Y = Item.GridPosition[2],
					})
				end
			end
		end

		return Containers, Items
	end

	-- Part stacks of loose rounds poured together, as dragging one onto another does ("Craft"), fullest first. The
	-- number of stacks emptied.
	local function Stack(Inventory)
		local Kinds = {}

		for _, Container in Inventory.Containers do
			if Container.IsCarried and not Container.IsGround then
				for _, Item in Container.Occupants do
					local Amount, Capacity = tonumber(Item.Amount), tonumber(Item.Capacity)

					if not Item.Destroyed and Item.Type == "Ammo" and Item.SubType ~= "Magazine"
						and Amount and Capacity and Amount > 0 and Amount < Capacity
					then
						Kinds[Item.Name] = Kinds[Item.Name] or {}
						table.insert(Kinds[Item.Name], { Id = Item.Id, Amount = Amount, Capacity = Capacity })
					end
				end
			end
		end

		local Requests, Emptied = {}, 0

		for _, Stacks in Kinds do
			table.sort(Stacks, function(A, B)
				return A.Amount > B.Amount
			end)

			local Into, From = 1, #Stacks
			while Into < From do
				local Base, Other = Stacks[Into], Stacks[From]
				local Poured = math.min(Base.Capacity - Base.Amount, Other.Amount)

				table.insert(Requests, { "Craft", Base.Id, Other.Id })
				Base.Amount += Poured
				Other.Amount -= Poured

				if Other.Amount <= 0 then
					From -= 1
					Emptied += 1
				end
				if Base.Amount >= Base.Capacity then
					Into += 1
				end
			end
		end

		if #Requests > 0 then
			SendAll(Inventory, Requests)
			task.wait(0.2)
		end

		return Emptied
	end

	--@ organize: stacks part boxes of rounds, then lays everything you carry out again, biggest first and like with
	-- like, leaving the largest empty space it can
	function Actions.Organize()
		Run(function(Inventory)
			local Character = GetCharacter()
			if not Character or Character.UsingItem ~= false then
				Notify("Finish using your item first.", "info")
				return
			end

			local Stacked = Stack(Inventory)
			local Total = 0

			-- planned again from what is really there if the server turns a move down
			for _ = 1, 3 do
				local Containers, Items = Snapshot(Inventory)
				local Moves, Full = Packing.Plan(Containers, Items)

				if #Moves == 0 then
					if Full and Total == 0 then
						Notify("Too full to rearrange. Drop something and try again.", "info")
						return
					end
					break
				end

				local Requests = {}
				for _, Move in Moves do
					table.insert(Requests, { "Move", Move.Id, Move.Container, { Move.X, Move.Y }, Move.Rotated })
				end

				local Agreed = SendAll(Inventory, Requests)
				Total += Agreed

				if Agreed == #Requests then
					break
				end

				task.wait(0.3)
			end

			Notify(
				if Total == 0 and Stacked == 0 then "Your inventory is already organized." else "Inventory organized.",
				"check"
			)
		end)
	end

	Base.OnCleanup(function()
		for Interactable in Changed do
			Restore(Interactable)
		end
		RestoreBlur()
	end)
end
