local Players = game:GetService("Players")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local NaturalReach = 5 -- studs from your root part, about where a normal swing's hitbox ends
local ShoveReach = 4.5 -- the shove block cast goes 4 studs out from you (Characters.lua attemptShove)
local ShoveEvery = 0.9 -- seconds between aura shoves
local BodyParts = { "UpperTorso", "Head", "HumanoidRootPart" }

-- How a melee swing works (Abstracts/ItemInitializers/Melee.lua):
-- OnUse picks the combo step, sends "Melee Swing" { AttackId = server time, WeaponId, ComboIndex } and plays the
-- swing animation. While the animation's "Swing" marker is between "Begin" and "End", every Stepped it casts a ray
-- along each "Hitbox" part of the weapon, and the first character, zombie or vehicle it touches is sent as
-- "Melee Hit Register" { WeaponId, AttackId, RayOrigin, RayDirection, Position } plus the part that was hit.
-- So a hit is only a ray and a point the client reports. Here the swing is the game's own steps in the same order,
-- and the hit is sent at the same marker for a target picked by distance, with the ray placed in front of it.
--
-- Packets go out through pcall: Network.Send and Packets.Encode note the script that called them
-- (debug.info(2, "s"), Libraries/Telemetry.lua auditCaller) and a C function there counts as the game's own.

local function Send(Remote, Layout, Data, Key, ...)
	local Packets, Network = Game.Libraries.Packets, Game.Libraries.Network
	local Ok, Packet = pcall(Packets.Encode, Packets, Layout, Data, Key)

	if Ok and Packet then
		pcall(Network.Send, Network, Remote, Packet, ...)
	end
end

local function GetCharacter()
	local Current = Game.Classes.Players.get()
	return Current and Current.Character
end

local function IsAlive(Model)
	local Humanoid = Model:FindFirstChildOfClass("Humanoid")
	return Humanoid == nil or Humanoid.Health > 0
end

-- every player and (with Include Zombies) zombie whose body is within Range of you, nearest first.
-- The Combat > Selection checks apply, the same ones silent aim uses.
local function FindTargets(Character, Range)
	local Root = Character.RootPart
	if not Root then
		return {}
	end

	local Enabled = States["Combat/Selection/Checks"].Value
	local Filters = Targeting.BuildFilters(Game.Checks, Enabled)
	local Found = {}

	local function Consider(Player, Model)
		if not Model or Model == Character.Instance or not IsAlive(Model) then
			return
		end

		local Part
		for _, Name in BodyParts do
			Part = Model:FindFirstChild(Name)
			if Part and Part:IsA("BasePart") then
				break
			end
			Part = nil
		end

		if not Part then
			return
		end

		local Distance = (Part.Position - Root.Position).Magnitude
		if Distance > Range then
			return
		end

		for _, Filter in Filters do
			if not Filter(Player, Model, Part) then
				return
			end
		end

		table.insert(Found, { Model = Model, Part = Part, Distance = Distance })
	end

	for _, Player in Players:GetPlayers() do
		if Player ~= LocalPlayer then
			Consider(Player, Player.Character)
		end
	end

	if Enabled["Include Zombies"] then
		local Folder = workspace:FindFirstChild("Zombies")
		for _, Model in (Folder and Folder:GetChildren() or {}) do
			Consider(nil, Model)
		end
	end

	table.sort(Found, function(A, B)
		return A.Distance < B.Distance
	end)

	return Found
end

-- the point on the side of Part that faces From
local function SurfacePoint(Part, From)
	local Offset = Part.Position - From
	if Offset.Magnitude < 1e-3 then
		return Part.Position
	end

	local Direction = Offset.Unit
	local Params = RaycastParams.new()
	Params.FilterType = Enum.RaycastFilterType.Include
	Params.FilterDescendantsInstances = { Part }

	local Start = Part.Position - Direction * (Part.Size.Magnitude + 1)
	local Result = workspace:Raycast(Start, Direction * (Part.Size.Magnitude + 2), Params)

	return if Result then Result.Position else Part.Position
end

local function AnimationLength(Name, Speed)
	local Found = Game.Libraries.Resources:Search("ReplicatedStorage.Assets.Animations." .. Name)
	local Length = Found and Found:GetAttribute("Length")

	return if Length then Length / (Speed or 1) else 0
end

-- the length of the weapon's longest hitbox ray, the game casts along Hitbox.Size.Z
local function HitboxLength(Model)
	local Longest = 0

	for _, Part in Model:GetDescendants() do
		if Part.Name == "Hitbox" and Part:IsA("BasePart") then
			Longest = math.max(Longest, Part.Size.Z)
		end
	end

	return if Longest > 0 then Longest else 2
end

local function EquipModel(Character, Item)
	local Folder = Character.Instance and Character.Instance:FindFirstChild("Equipped")
	return Folder and Folder:FindFirstChild(Item.Name)
end

-- how far you can hit from, and how far from the target the hit ray starts in the packet
local function GetReach(Length)
	if States["Combat/Melee/Reach"].Value then
		return States["Combat/Melee/ReachStuds"].Value, States["Combat/Melee/ReportedGap"].Value
	end

	return NaturalReach, Length
end

local function SendHit(Character, Item, AttackId, Target, Length)
	local Root = Character.RootPart
	local Point = SurfacePoint(Target.Part, Root.Position)
	local Offset = Point - Root.Position

	if Offset.Magnitude < 1e-3 then
		return
	end

	local Direction = Offset.Unit
	local _, Gap = GetReach(Length)
	Gap = math.min(Gap, Offset.Magnitude)

	-- the ray starts Gap studs in front of the hit and runs through it, at least as long as the real hitbox ray
	local Origin = Point - Direction * Gap

	Send("Melee Hit Register", "MeleeHit", {
		WeaponId = Item.Id,
		AttackId = AttackId,
		RayOrigin = Origin,
		RayDirection = Direction * math.max(Length, Gap + 0.5),
		Position = Point,
	}, Character.PacketKey, Target.Part)
end

-- one swing, the same steps as the game's OnUse and playMeleeAnimation. Returns false when the weapon is not ready.
local function Swing(Character, Item)
	local Model = EquipModel(Character, Item)
	local Configs = Item.AttackConfig

	if not Model or type(Configs) ~= "table" or #Configs == 0 or not Character.Animator or not Character.RootPart then
		return false
	end

	if os.clock() < (Character.MeleeEndsAt or 0) then
		return false
	end

	-- combo step, as attackComboLogic
	local Now = os.clock()

	if Item.ComboAfter <= Now and Now <= Item.ComboLimit then
		Item.ComboIndex += 1

		if Item.ComboIndex > #Configs then
			Item.ComboIndex = 1
		end
	elseif Item.ComboAfter < Now then
		Item.ComboIndex = 1
	else
		return false
	end

	local Index = Item.ComboIndex
	local Config = Configs[Index]
	local Length = AnimationLength(Config.Animation, Config.PlaybackSpeedMod)
	local AttackId = workspace:GetServerTimeNow()
	local Reach = HitboxLength(Model)

	Item.Animating = true
	Item.ComboAfter = Now + Length - 1
	Item.ComboLimit = Now + Length + 0.4
	Character.MeleeEndsAt = Now + Length

	Send("Melee Swing", "MeleeSwing", { AttackId = AttackId, WeaponId = Item.Id, ComboIndex = Index }, Character.PacketKey)

	local Cancelled, Finished, Struck = false, false, false
	local Connections = {}

	table.insert(Connections, Character.EquipmentChanged:Connect(function()
		if Character.EquippedItem == nil or Character.EquippedItem.Id ~= Item.Id then
			Cancelled = true
			pcall(Character.Animator.RunAction, Character.Animator, "Cancel Melee Animation", Item.Name)
		end
	end))

	local Ended, Track = Character.Animator:RunAction("Play Melee Animation", Item.Name, Index)

	if Ended then
		table.insert(Connections, Ended:Connect(function()
			Finished = true
		end))
	end

	if Track then
		table.insert(Connections, Track:GetMarkerReachedSignal("Swing"):Connect(function(Phase)
			if Phase ~= "Begin" or Struck or Cancelled then
				return
			end

			Struck = true

			-- the lunge some swings have
			if Character.MoveImpulses and Config.MoveImpulse and Character.RootPart then
				local Vector, Duration = unpack(Config.MoveImpulse)
				table.insert(Character.MoveImpulses, {
					Direction = Character.RootPart.CFrame:VectorToWorldSpace(Vector),
					Durration = Duration,
				})
			end

			local Range = GetReach(Reach)
			local Targets = FindTargets(Character, Range)
			local Count = if Config.CanHitMultipleTargets then #Targets else math.min(#Targets, 1)

			for Number = 1, Count do
				SendHit(Character, Item, AttackId, Targets[Number], Reach)
			end
		end))
	end

	local Deadline = os.clock() + Length + 1
	while not Finished and not Cancelled and os.clock() < Deadline do
		task.wait()
	end

	for _, Connection in Connections do
		pcall(function()
			Connection:Disconnect()
		end)
	end

	Item.Animating = false
	return true
end

local function EquippedMelee()
	local Character = GetCharacter()
	local Item = Character and Character.EquippedItem

	if Item and Item.Type == "Melee" then
		return Character, Item
	end

	return Character, nil
end

local function CanAct(Character)
	return Character.RootPart ~= nil
		and not Character.Sitting
		and not Character.Climbing
		and not (Character.Health and Character.Health:Get() <= 0)
end

return function(self)
	local Busy = false

	--@ long reach on your own swings
	-- OnUse is a field of the item's inner table (Classes/Items.lua keeps fields there, behind a proxy), so it is
	-- swapped there to keep the item's Changed signal quiet. With a target within Reach Studs your click swings
	-- through Swing above, otherwise the game's own OnUse runs untouched.
	local Wrapped = setmetatable({}, { __mode = "k" }) -- inner item table -> the game's OnUse

	local function Unwrap()
		for Inner, Original in Wrapped do
			pcall(rawset, Inner, "OnUse", Original)
		end
		table.clear(Wrapped)
	end

	local function Wrap(Item)
		local Inner = rawget(Item, "__item")
		local Original = Inner and rawget(Inner, "OnUse")

		if not Inner or Wrapped[Inner] or type(Original) ~= "function" then
			return
		end

		Wrapped[Inner] = Original

		rawset(Inner, "OnUse", function(Used, Character, ...)
			local Ready = States["Combat/Melee/Reach"].Value
				and not Busy
				and Character
				and Character.EquippedItem == Used
				and #FindTargets(Character, States["Combat/Melee/ReachStuds"].Value) > 0

			if not Ready then
				return Original(Used, Character, ...)
			end

			Busy = true
			pcall(Swing, Character, Used)
			Busy = false

			return false
		end)
	end

	--@ melee aura, shove aura and keeping the reach wrapper on the equipped weapon
	local LastShove = 0

	Tracker.NewThread(function()
		while true do
			task.wait(0.1)

			local Character, Item = EquippedMelee()

			if States["Combat/Melee/Reach"].Value then
				if Item then
					Wrap(Item)
				end
			elseif next(Wrapped) then
				Unwrap()
			end

			if not Character or not CanAct(Character) then
				continue
			end

			if States["Combat/Melee/Aura"].Value and Item and not Busy and not Character.UsingItem then
				local Model = EquipModel(Character, Item)
				local Range = GetReach(Model and HitboxLength(Model) or 2)

				if #FindTargets(Character, Range) > 0 then
					Busy = true
					task.spawn(function()
						pcall(Swing, Character, Item)
						Busy = false
					end)
				end
			end

			--@ shove aura: the game's own shove (Characters.lua attemptShove through Character.Actions.Shove), turned
			-- towards the target. The shove direction comes from Reticle:GetMeleeTargetInfo, a plain field of the
			-- Reticle table, so it is swapped for the length of that one call. attemptShove does not yield.
			if States["Combat/Melee/ShoveAura"].Value and not Character.Shoving and os.clock() - LastShove > ShoveEvery then
				local Target = FindTargets(Character, ShoveReach)[1]
				local Reticle = Game.Framework.Interface.Reticle
				local Shove = Character.Actions and Character.Actions.Shove

				if Target and Reticle and type(Shove) == "function" then
					LastShove = os.clock()

					local Original = Reticle.GetMeleeTargetInfo
					Reticle.GetMeleeTargetInfo = function(Self, Who, Camera, ...)
						local Origin = Original(Self, Who, Camera, ...)
						local Offset = Target.Part.Position - Origin

						if Offset.Magnitude < 1e-3 then
							return Original(Self, Who, Camera, ...)
						end

						return Origin, Offset.Unit
					end

					pcall(Shove, Character, "Begin")
					Reticle.GetMeleeTargetInfo = Original
				end
			end
		end
	end)

	Base.OnCleanup(Unwrap)
end
