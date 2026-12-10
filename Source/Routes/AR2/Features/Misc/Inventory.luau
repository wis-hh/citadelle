local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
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

	--@ interact: long reach and through walls
	-- Every interactable is a table made by Interactables.new and its instance carries the "__Interactable" tag, so
	-- they can all be reached through CollectionService and Interactables.find. The game reads two things off each one:
	--  * MaxDistance (default 10) for how far away it can be used, and the scan only looks 13 studs around you for
	--    things to check, except for those added with SetRanged, which are checked at any distance up to MaxDistance
	--  * SightParts, a list of parts whose position it must be able to see. With only your own root part in it, the
	--    line of sight check is from you to yourself and always passes.
	-- Both are plain fields on the table, so setting them takes priority over the values the Interact Config gives,
	-- and clearing them puts the game's own value back.
	-- The game makes some ranged itself (inspecting a player, Interface/Inspect), those are left ranged on restore.
	local Changed = setmetatable({}, { __mode = "k" })

	local function IsRanged(Interactable)
		return table.find(Interactables.getRanged(), Interactable) ~= nil
	end

	local function Restore(Interactable)
		local Saved = Changed[Interactable]
		if not Saved then
			return
		end

		Changed[Interactable] = nil
		pcall(function()
			Interactable.MaxDistance = Saved.Distance
			Interactable.SightParts = Saved.Sight
			if Saved.Ranged and not Saved.WasRanged then
				Interactable:SetRanged(false)
			end
		end)
	end

	local function Apply(Interactable, Root, Long, Reach, Walls)
		local Saved = Changed[Interactable]

		if not Saved then
			Saved = {
				Distance = rawget(Interactable, "MaxDistance"),
				-- what the game uses now, its Interact Config included, so the reach is never made shorter
				Default = Interactable.MaxDistance or 10,
				Sight = rawget(Interactable, "SightParts"),
				Ranged = false,
				WasRanged = IsRanged(Interactable),
			}
			Changed[Interactable] = Saved
		end

		if Long then
			Interactable.MaxDistance = math.max(Reach, Saved.Default)
			if not Saved.Ranged then
				Saved.Ranged = true
				Interactable:SetRanged(true)
			end
		else
			Interactable.MaxDistance = Saved.Distance
			if Saved.Ranged then
				Saved.Ranged = false
				if not Saved.WasRanged then
					Interactable:SetRanged(false)
				end
			end
		end

		Interactable.SightParts = if Walls then { Root } else Saved.Sight
	end

	Tracker.NewThread(function()
		while true do
			task.wait(0.5)

			local Long = States["Misc/Interact/Long"].Value
			local Walls = States["Misc/Interact/Walls"].Value
			local Character = GetCharacter()
			local Root = Character and Character.RootPart
			Root = Root or (Character and Character.Instance and Character.Instance:FindFirstChild("HumanoidRootPart"))

			if (Long or Walls) and Root then
				local Reach = States["Misc/Interact/Reach"].Value

				for _, Instance in CollectionService:GetTagged("__Interactable") do
					local Interactable = Interactables.find(Instance)

					-- only the ones within reach of you, the rest are left to the game
					if Interactable then
						local Ok, Position = pcall(Interactable.GetPosition, Interactable)

						if Ok and Position and (Position - Root.Position).Magnitude <= math.max(Reach, 13) + 10 then
							pcall(Apply, Interactable, Root, Long, Reach, Walls)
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

				if Bar and Bar:Get(true) * 100 < Need.Below then
					local Item = FindItem(Inventory, Need.Stat, Need.Medical)

					if Item then
						LastConsume = os.clock()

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

	--@ dump all: drops everything in your carried containers with the game's own "Drop" request, one every 0.2s
	local function Request(Inventory, ...)
		pcall(Inventory.Request, Inventory, ...)
	end

	function Actions.DumpAll()
		local _, Inventory = GetInventory()

		if not Inventory then
			return
		end

		task.spawn(function()
			local Dropped = 0

			for _, Container in table.clone(Inventory.Containers) do
				if Container.IsCarried then
					for _, Item in table.clone(Container.Occupants) do
						-- worn bags are equipment, not occupants, so they stay on you
						if not Item.Destroyed then
							Request(Inventory, "Drop", Item.Id, Item.Rotated)
							Dropped += 1
							task.wait(0.2)
						end
					end
				end
			end

			Notify(Dropped .. " items dropped", "check")
		end)
	end

	Base.OnCleanup(function()
		for Interactable in Changed do
			Restore(Interactable)
		end
		RestoreBlur()
	end)
end
