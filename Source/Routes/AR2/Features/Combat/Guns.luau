local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Base = require("@core/Base")
local Support = require("@core/Support")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local AllModes = { "Semiautomatic", "Burst", "Automatic" }
local ReloadRefused = 1.5 -- seconds before trying again after the game refused (no ammo, already full): it answers with an error message
local ReloadAgain = 0.15 -- seconds before the next try after one that went through, in case the server has not caught up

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

	-- the list goes back, and so does the selected mode when it is one the gun does not have
	local function GiveModesBack(Item, Saved)
		Item.FireModes = Saved.Modes

		local Modes = Saved.Modes
		if Modes and Modes[1] and not table.find(Modes, Item.FireMode) then
			Item.FireMode = Modes[1]
			pcall(function()
				Game.Libraries.Network:Send("Change Firemode", Item.Id, Item.FireMode)
			end)
		end
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		-- off, with no gun still holding a changed list: nothing to look at
		if not States["Combat/Guns/AllFireModes"].Value and next(Original) == nil then
			return
		end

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
			GiveModesBack(Item, Original[Item])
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

	-- Looked at every frame: the reload starts the frame after the last round is fired, with no wait for a timer.
	local NextTry = 0
	local Refusals, RefusedItem = 0, nil -- how often in a row the game said no, and for which gun
	local Sent = nil -- the reload last asked for: the server takes a moment to fill the gun
	local Lagging = nil -- since when an internal magazine's two counts have disagreed
	local OtherGun -- another gun with rounds in it (set below, with the other inventory helpers)
	-- the gun in your hands a frame ago, and whether it had something to shoot
	local Last, WasLoaded = nil, false

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local Character, Item = Equipped()
		local Loaded = Item ~= nil and not IsEmpty(Item)

		-- Switch When Empty: only for a gun that ran dry in your hands, so an empty gun you take out can still be reloaded
		local RanDry = Item ~= nil and Item == Last and WasLoaded and not Loaded
		Last, WasLoaded = Item, Loaded

		if RanDry and States["Combat/Guns/AutoSwitch"].Value and not Item.Reloading and OtherGun then
			local Other = OtherGun(Character, Item)
			if Other then
				-- the game's own call, as taking it out by its key does
				NextTry = os.clock() + ReloadAgain
				task.spawn(pcall, Character.Equip, Character, Other)
				return
			end
		end

		if os.clock() < NextTry
			or not (States["Combat/Guns/AutoReload"].Value or (States["Combat/Rage/Enabled"].Value and States["Combat/Rage/Reload"].Value))
		then
			return
		end

		if not (Item and not Item.Reloading and Item.OnReload and IsEmpty(Item)) then
			Lagging = nil
			if Item and not IsEmpty(Item) then
				Refusals, Sent = 0, nil
			end
			return
		end

		local Now = os.clock()
		local Magazine = Item.Attachments and Item.Attachments.Ammo

		-- still the same empty magazine right after a reload: the server has not answered yet
		if Sent and Sent.Item == Item and Sent.Magazine == Magazine and Now - Sent.At < 2 then
			return
		end

		-- an internal magazine is loaded by how many the server still counts in it, which lags behind your last shots
		if Item.FireConfig and Item.FireConfig.InternalMag and (Item.Amount or 0) > (Item.WorkingAmount or 0) then
			Lagging = Lagging or Now
			if Now - Lagging < 1 then
				return
			end
		end
		Lagging = nil

		if Item ~= RefusedItem then
			Refusals, RefusedItem = 0, Item
		end

		local Ok, Started = pcall(Item.OnReload, Item, Character)

		if Ok and Started then
			Refusals, Sent = 0, { Item = Item, Magazine = Magazine, At = Now }
			NextTry = Now + ReloadAgain
		else
			-- no ammo, mostly, and every refusal is an error message on screen: asked less and less often
			Refusals += 1
			NextTry = Now + math.min(ReloadRefused * 2 ^ (Refusals - 1), 30)
		end
	end))

	--@ no sway: what moves the gun apart from recoil
	-- A scoped shot goes where the gun model points, and the game's animator moves that model with your walking (the
	-- Wobble and MoveVelocity springs), after your mouse (RotationVelocity) and on a change of stance (StanceBounce). Those
	-- springs are made to read as at rest, on your own animator only. There is no breathing sway in this game.
	local Swaying = { "WobblePos", "WobbleRot", "RotationVelocity", "MoveVelocity", "StanceBounce" }
	local Stilled = nil -- the animator whose springs are held

	local function AtRest()
		return Vector3.zero
	end

	local Own = {} -- spring -> its own GetPosition, which lives on the spring itself and has to be put back as it was

	local function Release()
		for Spring, GetPosition in Own do
			rawset(Spring, "GetPosition", GetPosition)
		end
		table.clear(Own)
		Stilled = nil
	end

	local function Hold(Animator)
		for _, Name in Swaying do
			local Spring = Animator.Springs[Name]
			if Spring then
				Own[Spring] = rawget(Spring, "GetPosition")
				rawset(Spring, "GetPosition", AtRest)
			end
		end
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		if not States["Combat/Guns/NoSway"].Value then
			Release()
			return
		end

		local Current = Game.Classes.Players.get()
		local Animator = Current and Current.Character and Current.Character.Animator

		if Animator ~= Stilled then
			Release()
			if Animator and Animator.Springs then
				Hold(Animator)
				Stilled = Animator
			end
		end
	end))

	Base.OnCleanup(Release)

	--@ keep firing through a reload
	-- Classes/Characters.lua ends a held trigger when a reload starts: reloadAttempt runs the UseItem action with false,
	-- which sets UseItemInput to false, and an automatic gun's firing loop (Firearm OnUse) simply returns when the
	-- magazine runs dry. Nothing starts it again after the reload, so the trigger has to be let go of and pressed anew.
	-- Here the real trigger is read from the keybind the game uses for UseItem. When it is held, the gun is automatic and
	-- it has been firing since it went down, but the game's firing loop is no longer running (UsingItem is false), the
	-- same action a press runs is started again, once the reload is over and there is something to shoot. Letting go of
	-- the trigger stops it, as always.
	local Keybinds = Game.Configs.Keybinds
	local Fired = false -- the trigger has been down and firing since it last went down
	local LastPress = 0

	local function TriggerHeld()
		local Bind = Keybinds.Character and Keybinds.Character.UseItem
		local Key = Bind and Bind.Key

		if not Key or UserInputService:GetFocusedTextBox() ~= nil or GuiService.MenuIsOpen then
			return false
		end

		if Key.EnumType == Enum.KeyCode then
			return UserInputService:IsKeyDown(Key)
		elseif Key.EnumType == Enum.UserInputType then
			return UserInputService:IsMouseButtonPressed(Key)
		end

		return false
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function()
		if not States["Combat/Guns/KeepFiring"].Value then
			Fired = false
			return
		end

		local Character, Item = Equipped()

		if not Item or Item.FireMode ~= "Automatic" or not TriggerHeld() then
			Fired = false
			return
		end

		-- the game's firing loop is running
		if Character.UsingItem then
			Fired = true
			return
		end

		if not Fired or Item.Reloading or IsEmpty(Item) or os.clock() - LastPress < 0.1 then
			return
		end

		local Actions = Character.Actions
		if Actions and Actions.UseItem then
			LastPress = os.clock()

			-- what the gun last fired at, a press that fires nothing (something blocks shooting) is not repeated every
			-- tenth of a second: it runs the whole use-item path each time. The trigger has to go down again.
			local Before = Item.LastShot
			pcall(Actions.UseItem, Character, "Begin")

			if Item.LastShot == Before then
				Fired = false
			end
		end
	end))

	--@ shoot from inventory: the fire button, or the ragebot, shoots a gun you carry while your hands hold no gun
	-- The shot is the game's own (Libraries/Bullets.Fire, so the other gun features apply to it), aimed at the middle
	-- of the screen as a hip shot. The gun stays where it is on your side. The server is told it is in your hands
	-- ("Character Equip Item", the message taking it out sends) before the shot, and what you really hold again once you
	-- stop. Whether the server accepts a shot made like this is its call.
	local FireRateNames = { Semiautomatic = "SemiFireRate", Automatic = "AutoFireRate", Burst = "BurstFireRate" }
	local GiveBackAfter = 1.5 -- seconds without a shot, long enough for the last bullets to land and be reported
	local Borrowed = nil -- { Character, Gun, Held, Until }: the gun the server thinks you hold
	local Shooting = false
	local ShotAt = -math.huge -- when a shot from the inventory was last fired
	local ReloadWaits = 0.5 -- seconds without a shot before a dry gun is reloaded, while another has rounds

	local Reloading = nil -- { Gun, Callback, Frames, Length, Time, Index, Loops, LoopStart, LoopIndex }
	local ReloadedAt = -math.huge
	local Dry = {} -- guns that ran out from the inventory and want reloading
	local Tries = {} -- gun -> reloads asked for since it last had rounds
	local NextReload = 0

	local function Rounds(Gun)
		if Gun.FireConfig.InternalMag and (Gun.WorkingAmount or 0) >= 1 then
			return Gun, Gun.WorkingAmount
		end

		local Magazine = Gun.Attachments and Gun.Attachments.Ammo

		if Magazine and (Magazine.WorkingAmount or 0) >= 1 then
			return Magazine, Magazine.WorkingAmount
		end

		return nil, 0
	end

	--// The fire mode you chose, and the gun you had out last
	-- The game keeps the mode on the gun and only two things of its own write it: making the gun, and your mode key.
	-- Anything else is an update from the server, which can put it back to the gun's default. What you chose is
	-- remembered: shots from the inventory use it, and it is set again when you take the gun out.
	local Chosen = {} -- gun id -> fire mode
	local Holding, LastHeld = nil, nil -- the gun in your hands now, and the id of the last one that was
	local Preferred = nil -- the id of the gun the ragebot's Best Gun wants fired

	-- the modes Gun really has, or any of them with All Fire Modes on
	local function HasMode(Gun, Mode)
		if States["Combat/Guns/AllFireModes"].Value then
			return true
		end

		local Changed = Original and Original[Gun] -- still carrying All Fire Modes' list
		local Modes = if Changed then Changed.Modes else Gun.FireModes
		return Modes == nil or table.find(Modes, Mode) ~= nil
	end

	local function ModeOf(Gun)
		local Mode = Chosen[Gun.Id]
		return if Mode and HasMode(Gun, Mode) then Mode else Gun.FireMode
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Item = Character and Character.EquippedItem

		if not (Item and Item.Type == "Firearm") then
			Holding = nil
			return
		end

		if Item ~= Holding then
			Holding, LastHeld = Item, Item.Id

			-- taken out again: back to what you had it on, said to the server as the mode key says it
			local Mode = Chosen[Item.Id]
			if Mode and Item.FireMode ~= Mode and HasMode(Item, Mode) then
				Item.FireMode = Mode
				Game.Libraries.Network:Send("Change Firemode", Item.Id, Mode)
			end
		end

		-- a mode the gun falls back to with no key pressed is not one you chose
		if Chosen[Item.Id] == nil or Item.FireMode ~= Item.DefaultFireMode then
			Chosen[Item.Id] = Item.FireMode
		end
	end))

	Tracker.Connection(UserInputService.InputBegan:Connect(function(Input, Processed)
		local Bind = Keybinds.Character and Keybinds.Character.FireMode
		local Key = Bind and Bind.Key

		if Processed or not Key or (Input.UserInputType ~= Key and Input.KeyCode ~= Key) then
			return
		end

		-- after the game's own handler has changed it
		task.defer(function()
			if Holding then
				Chosen[Holding.Id] = Holding.FireMode
			end
		end)
	end))

	local function Holdable(Item)
		return Item ~= nil and Item.Type == "Firearm" and Item.CanEquipInHands ~= false and Item.FireConfig ~= nil
	end

	local function Usable(Item)
		return Holdable(Item) and Rounds(Item) ~= nil
	end

	-- every gun in a slot: the primary first, then the secondary, then any other
	local function Guns(Character)
		local List = {}
		local Inventory = Character.Inventory
		if not Inventory then
			return List
		end

		local Equipment = Inventory.Equipment or {}

		for _, Slot in { "Primary", "Secondary" } do
			if Holdable(Equipment[Slot]) then
				table.insert(List, Equipment[Slot])
			end
		end

		for _, Items in { Equipment, Inventory.Utilities or {} } do
			for _, Item in Items do
				if Holdable(Item) and not table.find(List, Item) then
					table.insert(List, Item)
				end
			end
		end

		return List
	end

	-- the one Best Gun wants, then the one you had out last, or else the first in that order with rounds
	local function CarriedGun(Character)
		local List = Guns(Character)

		for _, Id in { Preferred or false, LastHeld or false } do
			for _, Gun in List do
				if Gun.Id == Id and Rounds(Gun) then
					return Gun
				end
			end
		end

		for _, Gun in List do
			if Rounds(Gun) then
				return Gun
			end
		end

		return nil
	end

	-- the primary or secondary that is not Current and can be shot right away
	OtherGun = function(Character, Current)
		local Equipment = Character.Inventory and Character.Inventory.Equipment or {}

		for _, Slot in { "Primary", "Secondary" } do
			local Gun = Equipment[Slot]
			if Gun and Gun ~= Current and Usable(Gun) then
				return Gun
			end
		end

		return nil
	end

	-- your character, when your hands leave a carried gun free to be shot. Auto is the ragebot, which the menu being
	-- open does not stop
	local function HandsFree(Auto)
		if not States["Combat/Guns/FromInventory"].Value or GuiService.MenuIsOpen
			or (not Auto and (Base.Window.Visible or UserInputService:GetFocusedTextBox()))
		then
			return nil
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		if not Character or Character.Destroyed or not (Character.Animator and Character.Animator.BodyParts) then
			return nil
		end

		local Held = Character.EquippedItem
		if Held and Held.Type ~= "Melee" then
			return nil
		end

		if Character.MoveState == "Swimming" or Character.MoveState == "SprintSwimming" then
			return nil
		end

		local Interface = Game.Libraries.Interface
		if Interface:IsVisible("MainMenu") or Interface:IsVisible("Map") then
			return nil
		end

		return Character
	end

	-- the character and gun a press would fire from the inventory, if it would
	local function FromInventory(Auto)
		local Character = HandsFree(Auto)
		if not Character then
			return nil
		end

		local Gun = CarriedGun(Character)
		return if Gun then Character else nil, Gun
	end

	local function GiveBack()
		local Loan = Borrowed
		if not Loan then
			return
		end
		Borrowed = nil

		local Character = Loan.Character
		if Character.Destroyed then
			return
		end

		local Held = Character.EquippedItem

		-- taking something else out has already told the server, putting everything away has not: the game only names
		-- the item it thought you had
		if Held == nil then
			Game.Libraries.Network:Send("Character Unequip Item", Loan.Gun.Id)
		elseif Held == Loan.Held then
			Game.Libraries.Network:Send("Character Equip Item", Held.Id)
		end
	end

	-- the server is told Gun is in your hands, when it does not think so already
	local function Borrow(Character, Gun)
		if not Borrowed or Borrowed.Gun ~= Gun or Borrowed.Character ~= Character or Borrowed.Held ~= Character.EquippedItem then
			Game.Libraries.Network:Send("Character Equip Item", Gun.Id)
		end
		Borrowed = { Character = Character, Gun = Gun, Held = Character.EquippedItem, Until = os.clock() + GiveBackAfter }
	end

	--// Reloading a gun you are shooting from the inventory
	-- The gun stays put. The game's own reload (the gun's OnReload, Abstracts/ItemInitializers/Firearm.lua) only asks
	-- whether the gun is in your hands by looking at Character.EquippedItem, so it is set for the length of that one call
	-- and put straight back. The game then picks the ammunition and sends its own "Initiated". Its animation is not
	-- played (Hooks.luau hands the callback here): the keyframes are followed by the clock and the callback is told of
	-- each, so the game sends "Committed" and "Clear" itself. Instant Reload tells it all of them at once. Started by
	-- Auto Reload, the ragebot's, or your reload key.
	local function ReloadOn()
		return States["Combat/Guns/AutoReload"].Value or (States["Combat/Rage/Enabled"].Value and States["Combat/Rage/Reload"].Value)
	end

	local function Said(Text)
		if _P and _P.cfg == "Debug" then
			print(`[Citadelle] inventory reload: {Text}`)
		end
	end

	-- the magazine or rounds the game would pick (findReloadAmmo): the fullest, then the first in the grid
	local function ReloadAmmo(Character, Gun)
		local Best = nil

		for _, Container in Character.Inventory.Containers do
			if not Container.IsCarried then
				continue
			end

			for _, Item in Container.Occupants do
				local Fits = Item.Caliber == Gun.Caliber and (Item.Amount or 0) > 0
				if Gun.FireConfig.InternalMag then
					Fits = Fits and Item.Type == "Ammo" and Item.SubType ~= "Magazine"
				else
					Fits = Fits and Item.SubType == "Magazine" and table.find(Gun.MagazineTypes or {}, Item.Name) ~= nil
				end

				if Fits and (not Best or Item.Amount > Best.Amount or (Item.Amount == Best.Amount
					and Item.GridPosition[2] + Item.GridPosition[1] / 10 < Best.GridPosition[2] + Best.GridPosition[1] / 10))
				then
					Best = Item
				end
			end
		end

		return Best
	end

	-- ends the reload going on. Finished: it ran its course
	local function StopReload(Finished: boolean?)
		local Current = Reloading
		if not Current then
			return
		end

		Reloading = nil
		ReloadedAt = os.clock()

		-- what the game does when its animation stops: "Clear", and the gun is no longer marked reloading
		pcall(Current.Callback, "Stopped", "Manual")
		Said(`{Current.Gun.Name} {if Finished then "done" else "cancelled"}`)

		if Finished then
			-- longer each time the gun is still empty afterwards
			NextReload = os.clock() + math.min(2 ^ ((Tries[Current.Gun] or 1) - 1), 30)
		else
			Tries[Current.Gun] = nil
			NextReload = os.clock() + 0.2
		end

		if Borrowed then
			Borrowed.Until = os.clock() + GiveBackAfter
		end
	end

	-- true when a reload was begun, false when there is nothing to do it with, nil to ask again in a moment
	local function StartReload(Character, Gun): boolean?
		local Config = Gun.FireConfig
		if Reloading or Gun.Reloading or not Gun.OnReload or Character.Sitting then
			return nil
		end

		-- an internal magazine is loaded by how many the server still counts in it, which lags behind your last shots
		if Config.InternalMag and ((Config.InternalMagSize - (Gun.Amount or 0) <= 0)
			or ((Gun.Amount or 0) > (Gun.WorkingAmount or 0) and os.clock() - ShotAt < 1))
		then
			return nil
		end

		if not ReloadAmmo(Character, Gun) then
			Said(`{Gun.Name} has nothing to load`)
			return false
		end

		-- the server is told the gun is in your hands, as for a shot
		Borrow(Character, Gun)

		local Info, Callback = nil, nil
		Game.CaptureReload = function(Given, Told)
			Info, Callback = Given, Told
		end

		-- For this one call only, and nothing in it waits. A stand-in that reads as the gun rather than the gun itself:
		-- the game still watches the last gun you put away (Characters.lua saves that watch on Maid and Unequip looks
		-- elsewhere), and marking it reloading while it was "in your hands" drew it there.
		local Held = Character.EquippedItem
		Character.EquippedItem = setmetatable({}, { __index = Gun })
		local Ok, Started = pcall(Gun.OnReload, Gun, Character)
		Character.EquippedItem = Held
		Game.CaptureReload = nil

		if not Ok then
			warn("[Citadelle] inventory reload: " .. tostring(Started))
			return false
		end

		if not Started or not Callback then
			Said(`{Gun.Name} refused by the game`)
			return nil
		end

		local Shells = type(Info) == "table" and Info.LoopCount or 0

		if States["Combat/Guns/InstantReload"].Value then
			for _ = 1, Shells + 1 do
				Callback("Commit", "Load")
			end
			Callback("Commit", "End")
			Callback("Stopped", "Natrually")
			ReloadedAt = os.clock()
			NextReload = os.clock() + math.min(2 ^ (Tries[Gun] or 0), 30)
			Said(`{Gun.Name} done at once`)
			return true
		end

		local Data = Game.Configs.ItemData[Gun.Name]
		local Case = Data and Data.ReloadData and Data.ReloadData[type(Info) == "table" and Info.ReloadCase or "Default"]
		local Frames = Case and Case.ThirdPerson

		if not Frames or not Frames[1] then
			pcall(Callback, "Stopped", "Manual")
			Said(`{Gun.Name} has no reload timing`)
			return false
		end

		local Length = 0
		for _, Frame in Frames do
			Length = math.max(Length, Frame.Time)
		end

		Reloading = { Gun = Gun, Callback = Callback, Frames = Frames, Length = Length, Time = 0, Index = 0, Loops = Shells }
		Said(`{Gun.Name} started, {string.format("%.1f", Length)} s`)

		return true
	end

	local function StepReload(Delta)
		local Current = Reloading
		if Borrowed then
			Borrowed.Until = os.clock() + GiveBackAfter
		end
		Current.Time += Delta

		while Reloading == Current do
			local Frame = Current.Frames[Current.Index + 1]
			if not Frame or Frame.Time > Current.Time then
				break
			end
			Current.Index += 1

			for _, Event in Frame.Events or {} do
				if Event.Name == "Commit" then
					Current.Callback("Commit", Event.Value)
				elseif Event.Name == "Loop" and Current.Loops > 0 then
					-- one turn of the loop a shell, for guns loaded one at a time
					if Event.Value == "Start" then
						Current.LoopStart, Current.LoopIndex = Frame.Time, Current.Index
					elseif Event.Value == "End" and Current.LoopStart then
						Current.Loops -= 1
						Current.Time, Current.Index = Current.LoopStart, Current.LoopIndex - 1
					end
				end
			end
		end

		if Reloading == Current and Current.Time >= Current.Length then
			StopReload(true)
		end
	end

	-- the game ends a reload for a long fall, swimming, aiming or another item taken out (Hooks.luau passes it on)
	Game.StopSilentReload = function()
		StopReload()
	end

	-- every gun you carry is out of rounds and something wants to shoot
	local function AllDry(Character)
		for _, Gun in Guns(Character) do
			if not Rounds(Gun) then
				Dry[Gun] = true
			end
		end
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function(Delta)
		if Reloading then
			local Ok, Problem = pcall(StepReload, Delta)
			if not Ok then
				warn("[Citadelle] inventory reload: " .. tostring(Problem))
				StopReload()
			end
			return
		end

		if next(Dry) == nil or os.clock() < NextReload or not ReloadOn() then
			return
		end

		local Character = HandsFree(true)
		if not Character then
			return
		end

		-- while a gun with rounds is being fired, the dry one waits
		if CarriedGun(Character) and (Shooting or os.clock() - ShotAt < ReloadWaits) then
			return
		end

		for _, Gun in Guns(Character) do
			if not Dry[Gun] then
				continue
			end

			if Rounds(Gun) then
				Dry[Gun], Tries[Gun] = nil, nil
				continue
			end

			local Started = StartReload(Character, Gun)
			if Started == false then
				Dry[Gun] = nil -- nothing to load it with
				continue
			end

			if Started then
				Tries[Gun] = (Tries[Gun] or 0) + 1
			else
				NextReload = os.clock() + 0.2
			end
			return
		end
	end))

	-- your reload key with free hands: the gun you have been shooting
	Tracker.Connection(UserInputService.InputBegan:Connect(function(Input, Processed)
		local Bind = Keybinds.Character and Keybinds.Character.Reload
		local Key = Bind and Bind.Key

		if Processed or not Key or (Input.UserInputType ~= Key and Input.KeyCode ~= Key) then
			return
		end

		local Character = HandsFree()
		if not Character then
			return
		end

		local List = Guns(Character)
		local Gun = List[1]
		for _, Other in List do
			if Other.Id == LastHeld then
				Gun = Other
			end
		end

		if Gun then
			StartReload(Character, Gun)
		end
	end))

	local function Shoot(Character, Gun)
		local Source = Rounds(Gun)
		if not Source then
			return
		end

		-- firing ends a reload, as it does with the gun in your hands
		StopReload()
		Borrow(Character, Gun)

		-- where the shot starts: by the shoulder, a little ahead, which is about where a raised gun's muzzle is. The
		-- game's own aim works out the rest from it, walls between it and your head included
		local Head = Character.Animator.BodyParts.Head
		local Point = Head.CFrame:PointToWorldSpace(Vector3.new(0.6, -0.6, -1.5))
		local Model = { Muzzle = { CFrame = CFrame.lookAt(Point, Point + workspace.CurrentCamera.CFrame.LookVector) } }

		local Camera = Game.Libraries.Cameras:GetCamera("Character")
		local Origin, Direction = Game.Interface.Reticle:GetFirearmTargetInfo(Character, Camera, Model)

		-- it had rounds, so whatever was asked for last did its work
		Tries[Gun], NextReload = nil, 0

		Source.WorkingAmount -= 1
		ShotAt = os.clock()
		Gun.LastShot = Game.Libraries.Bullets:Fire(Character, Camera, Gun, Origin, Direction)

		if not Rounds(Gun) then
			Dry[Gun] = true
		end
	end

	-- the game's own time between two shots of this gun in the mode you have it on
	local function ShotDelay(Gun)
		local Config = Gun.FireConfig
		return 60 / (Config[FireRateNames[ModeOf(Gun)]] or Config.FireRate or 100)
	end

	local function Ready(Gun, Delay)
		return workspace:GetServerTimeNow() - (Gun.LastShot or 0) >= Delay
	end

	local function GunReady(Gun)
		local Delay = ShotDelay(Gun)
		return Ready(Gun, if ModeOf(Gun) == "Burst" then Delay * (Gun.FireConfig.BurstCount or 1) else Delay)
	end

	-- one shot, or a whole burst
	local function Volley(Character, Gun, Auto)
		if not GunReady(Gun) then
			return
		end

		if ModeOf(Gun) ~= "Burst" then
			Shoot(Character, Gun)
			return
		end

		local Count = math.min(select(2, Rounds(Gun)), Gun.FireConfig.BurstCount or 1)
		local Spacing = ShotDelay(Gun) * (Gun.FireConfig.BurstFireRateModifier or 0.6)

		for Index = 1, Count do
			Shoot(Character, Gun)

			while Index < Count and not Ready(Gun, Spacing) do
				RunService.RenderStepped:Wait()
			end

			if Index < Count and FromInventory(Auto) ~= Character then
				return
			end
		end
	end

	-- one press: a shot, a burst, or for an automatic as long as the button is down
	local function Trigger()
		local Character, Gun = FromInventory()
		if not Character then
			local Free = HandsFree()
			if Free then
				AllDry(Free)
			end
			return
		end

		if _P and _P.cfg == "Debug" then
			print(`[Citadelle] inventory shot: {Gun.Name}, fires {ModeOf(Gun)}, gun says {Gun.FireMode}, you chose {Chosen[Gun.Id]}`)
		end

		Volley(Character, Gun)

		while ModeOf(Gun) == "Automatic" and TriggerHeld() do
			RunService.RenderStepped:Wait()

			-- an empty gun hands over to the next one you carry
			local Now, Next = FromInventory()
			if not Now then
				local Free = HandsFree()
				if not Free then
					return
				end
				AllDry(Free)

				-- Keep Firing: the button held through the reload carries on once there are rounds
				if not (States["Combat/Guns/KeepFiring"].Value and ReloadOn()
					and (Reloading or next(Dry) ~= nil or os.clock() - ReloadedAt < 1.5))
				then
					return
				end
				continue
			end

			if ModeOf(Next) == "Automatic" and Ready(Next, ShotDelay(Next)) then
				Shoot(Now, Next)
				Gun = Next
			end
		end
	end

	local function Shooter(Work, ...)
		Shooting = true
		local Ok, Problem = pcall(Work, ...)
		Shooting = false

		if not Ok then
			warn("[Citadelle] shoot from inventory: " .. tostring(Problem))
		end
	end

	Tracker.Connection(UserInputService.InputBegan:Connect(function(Input, Processed)
		local Bind = Keybinds.Character and Keybinds.Character.UseItem
		local Key = Bind and Bind.Key

		if Processed or Shooting or not Key or (Input.UserInputType ~= Key and Input.KeyCode ~= Key) then
			return
		end

		Shooter(Trigger)
	end))

	-- what the ragebot (Features/Combat/Ragebot.luau) and the aim features use
	Game.Holster = {
		-- the gun that would be fired from the inventory, nil while your hands hold one or this is off
		Gun = function(Character)
			return if HandsFree(true) == Character then CarriedGun(Character) else nil
		end,

		-- every carried gun that could be fired right away, for Best Gun to choose from, and its choice
		Guns = function(Character)
			local List = {}
			for _, Gun in Guns(Character) do
				if Rounds(Gun) then
					table.insert(List, Gun)
				end
			end
			return List
		end,

		Prefer = function(Id)
			Preferred = Id
		end,

		-- shoots it, when its fire rate allows
		Fire = function(Character, Gun)
			if not Shooting and GunReady(Gun) then
				task.spawn(Shooter, Volley, Character, Gun, true)
			end
		end,

		-- there is someone to shoot and nothing loaded to do it with
		Reload = AllDry,

	}

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		if Borrowed and not Shooting and not Reloading and os.clock() >= Borrowed.Until then
			GiveBack()
		end
	end))

	Base.OnCleanup(function()
		Game.Holster = nil
		Game.StopSilentReload = nil
		pcall(StopReload)
		pcall(GiveBack)
	end)

	--@ auto fill mags: the same "Fill from box" the inventory menu sends for a magazine
	-- A magazine is filled when at least Minimum Rounds would go into it. Each magazine is only
	-- asked once every few seconds, the server answers asynchronously.
	local Asked = {}

	-- A magazine can come out of a gun still reading full when it is not (seen while flying): auto fill then sees no room
	-- in it until it is emptied to a box and filled again. That is done here, once, for a magazine that was in a gun
	-- while you flew, or whose count of usable rounds has fallen behind what it reads.
	local Suspect = {} -- magazine id = true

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

			if Game.Flying and Game.Flying() then
				for _, Item in Inventory.Items or {} do
					local Magazine = Item.Type == "Firearm" and Item.Attachments and Item.Attachments.Ammo
					if Magazine and Magazine.Id then
						Suspect[Magazine.Id] = true
					end
				end
			end

			local Loose, Magazines, Stuck = {}, {}, {}

			for _, Container in Inventory.Containers do
				if Container.IsCarried then
					for _, Item in Container.Occupants do
						if Item.Type == "Ammo" then
							if Item.SubType == "Magazine" then
								if Suspect[Item.Id] or (Item.WorkingAmount and Item.WorkingAmount < Item.Amount) then
									table.insert(Stuck, Item)
								elseif Item.Capacity and Item.Amount < Item.Capacity then
									table.insert(Magazines, Item)
								end
							elseif Item.Amount > 0 then
								Loose[Item.Caliber] = (Loose[Item.Caliber] or 0) + Item.Amount
							end
						end
					end
				end
			end

			-- "Empty to box", then "Fill from box" whatever Minimum Rounds says, so none is left emptier than it was
			for _, Magazine in Stuck do
				if os.clock() - (Asked[Magazine.Id] or 0) > 4 then
					Asked[Magazine.Id] = os.clock()
					Suspect[Magazine.Id] = nil
					pcall(Inventory.RequestAndWait, Inventory, "UnloadAmmo", Magazine.Id)
					pcall(Inventory.Request, Inventory, "FillAmmo", Magazine.Id)
					task.wait(0.3)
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

	--@ grab ground ammo
	-- Items on the ground are "Loot Node" entities (Entities/Loot Nodes.lua). Each item on a node has an interactable
	-- whose action is what the "Take" prompt runs, and the Interact interface sends its result as "Client Interacted"
	-- { interactable id, false, nil, item id } (Interface/Interact.lua sendInteractUse). Ammo within reach that the
	-- inventory has room for (ItemPickupCheck, the same check the prompt shows "Out of space" from) is taken the same
	-- way, one item at a time.
	local PickupReach = 9 -- studs, the game's default interact distance is 10
	local Taken = {}

	local function GetRegistry()
		for _, Value in Support.GetUpvalues(Game.Libraries.Entities.Find) do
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
			GiveModesBack(Item, Saved)
		end
		table.clear(Original)
	end)
end
