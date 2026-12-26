local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

-- the bones each Hitboxes chip stands for
local Groups = {
	Head = { "Head" },
	Torso = { "UpperTorso", "LowerTorso" },
	Arms = { "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand" },
	Legs = { "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot" },
}

-- the order bones are tried in: what a hit there is worth, then how big a mark it is
local Order = {
	"Head", "UpperTorso", "LowerTorso", "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg",
	"LeftLowerArm", "RightLowerArm", "LeftLowerLeg", "RightLowerLeg", "LeftHand", "RightHand", "LeftFoot", "RightFoot",
}

-- bones big enough that an edge of one can show while its middle is covered
local Edged = { Head = true, UpperTorso = true, LowerTorso = true }

local EdgePlace = 76 -- how far from the middle towards the edge Game.Edges puts its points, in percent
local Keep = 0.03 -- seconds an answer is kept: the fire loop asks every frame and a shot asks again for itself
local Budget = 150 -- shot paths traced for one answer; whoever is left over is looked at next time
local Rest = 0.1 -- seconds someone with nothing showing is left out, so the budget goes round everyone
local HurtBelow = 0.5 -- share of health under which Body First: When Hurt goes for the body
local Better = 1.2 -- Best Gun changes gun only for one this much better, so it does not flick between two

-- The ragebot: picks its own target from everyone in range, on screen or not, aims every shot at it and fires by itself.
-- It only ever takes a bone a bullet can fly to from you with nothing to go through: never through a wall, whatever
-- Wallbang is set to. (Manipulation, when you switch it on, may start the shot from beside you to get round cover.)
-- The shot itself is changed in Hooks.luau (the silent aim hook, which asks Game.Rage for the target while this is on),
-- and the auto reload in Features/Combat/Guns.luau reads the same switch. Range, the team check and zombies come from
-- the Targets section.
-- Whether the server accepts a hit on someone who is not where your camera looks is its call: the shot is sent the way
-- the game sends any shot, only aimed elsewhere.
return function(self)
	local function GetCharacter()
		local Current = Game.Classes.Players.get()
		return Current and Current.Character
	end

	local function Alive(Model)
		local Humanoid = Model:FindFirstChildOfClass("Humanoid")
		return Model.Parent ~= nil and (not Humanoid or Humanoid.Health > 0)
	end

	-- A nearer target has to be this much nearer to take over from the one being shot, so shots are not split between two
	-- people at about the same distance. A zombie this close counts as much as a player.
	local Stick = 0.6
	local CloseZombie = 15

	-- the bones the Hitboxes chips allow, best first. None picked means all of them. Force Body leaves the head out
	local function Wanted(): { string }
		local Picked = States["Combat/Rage/Bones"].Value
		local Allowed, Any = {}, false

		for Group, Bones in Groups do
			if type(Picked) == "table" and Picked[Group] then
				Any = true
				for _, Name in Bones do
					Allowed[Name] = true
				end
			end
		end

		local Names = {}
		for _, Name in Order do
			if not Any or Allowed[Name] then
				table.insert(Names, Name)
			end
		end

		if States["Combat/Rage/ForceBody"].Value and #Names > 1 and Names[1] == "Head" then
			table.remove(Names, 1)
		end

		return Names
	end

	-- the same bones with the torso moved to the front, when Body First says so for this player
	local function ForPlayer(Names: { string }, Player): { string }
		local Mode = States["Combat/Rage/BodyFirst"].Value
		local Body = Mode == "Always"
			or Mode == "When Hurt" and Player ~= nil and Game.EstimateHealth ~= nil and Game.EstimateHealth(Player) <= HurtBelow

		if not Body then
			return Names
		end

		local First, Others = {}, {}
		for _, Name in Names do
			table.insert(if Name == "UpperTorso" or Name == "LowerTorso" then First else Others, Name)
		end

		return table.move(Others, 1, #Others, #First + 1, First)
	end

	-- the angle of the cone Gun's next bullet leaves in, as the game works it out (nothing with No Spread on)
	local function Cone(Character, Gun): number
		local Ok, Angle = pcall(function()
			return Game.Spread(Character, Gun)
		end)

		return if Ok and type(Angle) == "number" then Angle else 0
	end

	-- The share of shots that would land. The game turns each bullet off your aim by an angle picked evenly between none
	-- and the cone's (getSpreadVector), so for one bullet it is the bone's own angle against the cone's.
	local function HitChance(From: Vector3, Part, Margin: number, Angle: number, Pellets: number): number
		if Angle <= 0 then
			return 1
		end

		-- a head the hitbox expander made bigger counts only as far as the real one goes
		local Size = Game.HitboxRealSizes and Game.HitboxRealSizes[Part] or Part.Size
		local Radius = math.min(Size.X, Size.Y) / 2 * Margin
		local Distance = math.max((Part.Position - From).Magnitude, 0.1)
		local One = math.min(math.atan(Radius / Distance) / Angle, 1)

		return 1 - (1 - One) ^ Pellets
	end

	-- Game.Arrives looks past every body, so whether one stands in front of the bone is asked here: a squad mate or a
	-- zombie in the way takes the bullet. A straight line is close enough at the range bodies get between you.
	local Bodies = nil

	local function IsBehindSomeone(Shot, Point, Model): boolean
		if not Bodies then
			Bodies = RaycastParams.new()
			Bodies.FilterType = Enum.RaycastFilterType.Include
		end
		-- once for a whole answer, not for every path traced
		if not Shot.Listed then
			Shot.Listed = true
			Bodies.FilterDescendantsInstances = { workspace:FindFirstChild("Characters"), workspace:FindFirstChild("Zombies") }
		end

		local From = Shot.From
		local Direction = (Point - From).Unit

		for _ = 1, 4 do
			local Hit = workspace:Raycast(From, Point - From, Bodies)
			if not Hit or Hit.Instance:IsDescendantOf(Model) then
				return false
			end
			if not Hit.Instance:IsDescendantOf(Shot.Own) then
				return true
			end

			-- your own arm or gun: carry on from past it
			From = Hit.Position + Direction * 0.05
		end

		return false
	end

	-- The bone of Model to shoot and where on it: the first, in the order given, that a bullet gets to with nothing in the
	-- way and that is likely enough to be hit; failing that the likeliest one showing. Nil when nothing shows.
	local function Resolve(Shot, Model, Names): (BasePart?, Vector3?, number?)
		local Best, BestOffset, BestChance = nil, nil, nil
		local Lead = nil

		for _, Name in Names do
			local Part = Model:FindFirstChild(Name)
			if not Part or not Part:IsA("BasePart") then
				continue
			end

			-- the middle first; the edges are only worked out when it is covered
			local Edges = nil
			local Last = 1
			local Index = 0

			while Index < Last do
				Index += 1
				local Point = Part.Position

				if Index == 1 then
					if Edged[Name] and Shot.Multipoint > 0 then
						Last = 2
					end
				else
					if not Edges then
						Edges = Game.Edges(Part, Shot.From)
						Last = #Edges + 1
						if #Edges == 0 then
							break
						end
					end
					Point += (Edges[Index - 1] - Part.Position) * (Shot.Multipoint / EdgePlace)
				end

				if Shot.Traces >= Budget then
					return Best, BestOffset, BestChance
				end
				Shot.Traces += 1

				if not Game.Arrives(Shot.From, Point, nil, Shot.Speed, 0) or IsBehindSomeone(Shot, Point, Model) then
					continue
				end

				-- showing now; where they will be when the bullet gets there has to be open too
				if not Shot.Instant then
					Lead = Lead or Game.GetLead(Model, Shot.Own)
					if not Game.Arrives(Shot.From, Point, Lead, Shot.Speed, 0) then
						continue
					end
				end

				local Margin = if Index == 1 then 1 else math.max(1 - Shot.Multipoint / 100, 0.05)
				local Chance = HitChance(Shot.From, Part, Margin, Shot.Cone, Shot.Pellets)

				if Chance >= Shot.Need then
					return Part, Point - Part.Position, Chance
				end
				if not BestChance or Chance > BestChance then
					Best, BestOffset, BestChance = Part, Point - Part.Position, Chance
				end

				-- the rest of this bone's points are edges, which are no likelier
				break
			end
		end

		return Best, BestOffset, BestChance
	end

	local Answer = { At = -math.huge }
	local Hidden = {} -- model -> when it last showed nothing

	-- the player (nil for a zombie), model, bone, where on the bone as an offset from its middle, and the chance
	local function Search()
		local Character = GetCharacter()
		local Root = Character and Character.Instance and Character.Instance:FindFirstChild("HumanoidRootPart")
		if not Root then
			return nil
		end

		local Camera = workspace.CurrentCamera
		local Range = States["Combat/Selection/Distance"].Value
		local Checks = States["Combat/Selection/Checks"].Value
		local Priority = States["Combat/Rage/Priority"].Value
		local Closest = Priority == "Crosshair"
		local Scorer = Game.PriorityScore(Priority)
		local ReloadFirst = States["Combat/Rage/ReloadingFirst"].Value
		local View = Camera.CFrame.LookVector
		-- half the field of view the ragebot picks in, all around at 360
		local Half = math.rad(States["Combat/Rage/FOV"].Value / 2)

		-- the selection's own checks, except line of sight: that is what resolving a bone does
		local Filters = { Targeting.Allowed }
		for Name, Check in Game.Checks do
			if Checks[Name] and Name ~= "Visible Only" then
				table.insert(Filters, Check)
			end
		end

		-- shots start at your head, not at the camera, which in third person can see over things the shot cannot
		local Head = Character.Instance:FindFirstChild("Head") or Root
		local Item = Game.ActiveGun(Character)
		local Gun = Item and Item.FireConfig

		local Shot = {
			From = Head.Position,
			Own = Character.Instance,
			Speed = if Gun then Game.MuzzleSpeed(Item) else 2000,
			Pellets = math.max(Gun and Gun.PelletCount or 1, 1),
			Cone = if Gun then Cone(Character, Item) else 0,
			Need = States["Combat/Rage/HitChance"].Value / 100,
			Multipoint = States["Combat/Rage/Multipoint"].Value,
			Instant = Game.InstantHitActive ~= nil and Game.InstantHitActive() == true,
			Traces = 0,
		}

		local Names = Wanted()
		local Candidates = {}

		-- read once for every candidate: nothing moves you or the view while they are looked through
		local Stand, Eye = Root.Position, Camera.CFrame.Position
		-- all around (FOV 360) with another priority than the crosshair, the angle decides nothing
		local Angled = Closest or Half + 1e-3 < math.pi

		local function Consider(Player, Model)
			if not Model or Model == Character.Instance then
				return
			end

			local Body = Model:FindFirstChild("HumanoidRootPart")
			if not Body then
				return
			end

			-- range before health: there can be hundreds of zombies and most are far out of it
			local Position = Body.Position
			local Away = (Position - Stand).Magnitude
			if Away > Range or not Alive(Model) then
				return
			end

			-- how far off your view it is
			local Angle = Angled and math.acos(math.clamp(View:Dot((Position - Eye).Unit), -1, 1))
			if Angled and Angle > Half + 1e-3 then
				return
			end

			-- how bad this candidate is: studs from you, the angle, or what the priority says of them
			local Score = if Closest then Angle elseif Scorer then Scorer(Player, Model, 0, Away) else Away

			if not Closest and not Scorer and Model == Answer.Target then
				Score *= Stick
			end

			table.insert(Candidates, {
				Player = Player,
				Model = Model,
				Score = Score,
				Marked = Targeting.IsPreferred(Player, Model),
				Reloading = ReloadFirst and Player ~= nil and Game.IsReloading ~= nil and Game.IsReloading(Model),
				-- players, and zombies about to reach you, before the other zombies
				Later = Player == nil and Away > CloseZombie,
			})
		end

		for _, Player in Players:GetPlayers() do
			if Player ~= LocalPlayer then
				Consider(Player, Player.Character)
			end
		end

		if Checks["Include Zombies"] then
			local Folder = workspace:FindFirstChild("Zombies")

			if Folder then
				for _, Model in Folder:GetChildren() do
					Consider(nil, Model)
				end
			end
		end

		table.sort(Candidates, function(A, B)
			if A.Marked ~= B.Marked then
				return A.Marked
			end
			if A.Reloading ~= B.Reloading then
				return A.Reloading
			end
			if A.Later ~= B.Later then
				return B.Later
			end
			return A.Score < B.Score
		end)

		local Now = os.clock()
		local Rank = 0
		local Unsure = nil -- the best one showing something too unlikely to be hit

		for _, Candidate in Candidates do
			local Model = Candidate.Model

			if Shot.Traces >= Budget then
				break
			end
			if Model ~= Answer.Target and Now - (Hidden[Model] or -math.huge) < Rest then
				continue
			end

			local Passed = true
			for _, Filter in Filters do
				if not Filter(Candidate.Player, Model, Model:FindFirstChild("HumanoidRootPart")) then
					Passed = false
					break
				end
			end

			if not Passed then
				continue
			end

			Rank += 1
			local Bones = ForPlayer(Names, Candidate.Player)
			local Part, Offset, Chance = Resolve(Shot, Model, Bones)

			-- Manipulation can go round cover, still through nothing. Asked for the best few only, each one is a search
			if not Part and Rank <= 4 then
				local First = nil
				for _, Name in Bones do
					First = Model:FindFirstChild(Name)
					if First then
						break
					end
				end

				Part = First and Game.Reachable(Game.PartsOf(Model, First, Bones), 0)
				if Part then
					Offset = Vector3.zero
					Chance = HitChance(Shot.From, Part, 1, Shot.Cone, Shot.Pellets)
				end
			end

			if Part then
				Hidden[Model] = nil
				if Chance >= Shot.Need then
					return Candidate.Player, Model, Part, Offset, Chance
				end
				Unsure = Unsure or { Candidate.Player, Model, Part, Offset, Chance }
			elseif Shot.Traces < Budget then
				Hidden[Model] = Now
			end
		end

		if Unsure then
			return table.unpack(Unsure, 1, 5)
		end

		return nil
	end

	local function Refresh()
		Answer.Player, Answer.Target, Answer.Part, Answer.Offset, Answer.Chance = Search()
		Answer.At = os.clock()

		for Model, At in Hidden do
			if Answer.At - At > 1 then
				Hidden[Model] = nil
			end
		end
	end

	-- what the silent aim hook asks for: the target, the bone, where on it to send the shot and the chance of hitting
	Game.Rage = {
		-- the bones the Hitboxes chips allow, for a shot that has to go round cover
		Names = Wanted,

		Select = function(Fresh)
			if Fresh or os.clock() - Answer.At > Keep then
				Refresh()
			end

			if Answer.Target and (not Answer.Part or Answer.Part.Parent ~= Answer.Target or not Alive(Answer.Target)) then
				Refresh()
			end

			if not Answer.Target then
				return nil
			end

			return Answer.Target, Answer.Part, Answer.Part.Position + Answer.Offset, Answer.Chance
		end,
	}

	Base.OnCleanup(function()
		Game.Rage = nil
		table.clear(Hidden)
	end)

	--// Status panel: what it is doing, and why it is not firing
	local ShownAt = 0

	local function Show(State: string, Character, Gun)
		local Card = Base.RageCard
		if not Card or not States["Combat/Rage/Panel"].Value or os.clock() - ShownAt < 0.1 then
			return
		end
		ShownAt = os.clock()

		local Data = { Rows = { { "State", State } } }

		if Character and Answer.Target then
			local Player = Answer.Player
			Data.Name = if Player then Game.ShownName(Player, true) else "Zombie"
			Data.Sub = if Player then "@" .. Game.ShownName(Player) else ""
			-- no picture while other players' names are hidden
			if Player and Game.ShownName(Player) == Player.Name then
				Data.UserId = Player.UserId
			end

			local Head = Character.Instance:FindFirstChild("Head")
			table.insert(Data.Rows, { "Bone", Answer.Part.Name })
			table.insert(Data.Rows, { "Chance", `{math.floor(Answer.Chance * 100)}% of {States["Combat/Rage/HitChance"].Value}%` })
			if Head then
				table.insert(Data.Rows, { "Distance", `{math.round((Answer.Part.Position - Head.Position).Magnitude)} st` })
			end
		end

		if Gun then
			table.insert(Data.Rows, { "Gun", tostring(Gun.DisplayName or Gun.Name) })
		end

		Card:Set(Data)
	end

	--// Best Gun: from the inventory, the carried gun that does the most to this target from here
	local function Worth(Character, Gun, Head, Part): number
		local Config = Gun.FireConfig
		local Pellets = math.max(Config.PelletCount or 1, 1)
		local Rate = Config.AutoFireRate or Config.SemiFireRate or Config.BurstFireRate or Config.FireRate or 100
		local Chance = HitChance(Head, Part, 1, Cone(Character, Gun), Pellets)

		return Chance * (Config.Damage or 1) * Pellets * Rate / 60
	end

	local function PickGun(Character, Part, Current)
		if not States["Combat/Rage/BestGun"].Value then
			Game.Holster.Prefer(nil)
			return
		end

		local Head = Character.Instance:FindFirstChild("Head")
		if not Head then
			return
		end

		local Best, Score = Current, Current and Worth(Character, Current, Head.Position, Part) * Better or 0

		for _, Gun in Game.Holster.Guns(Character) do
			local Value = Worth(Character, Gun, Head.Position, Part)
			if Value > Score then
				Best, Score = Gun, Value
			end
		end

		if Best then
			Game.Holster.Prefer(Best.Id)
		end
	end

	--// Auto fire: the fire button, pressed by the game's own input action (the same call the keybind makes)
	local Pressed, PressedItem = false, nil
	local PressAfter = 0 -- not pressed again before this
	local HoldAt = 0.8 -- a burst already going carries on down to this share of Hit Chance, so it does not stutter

	local function Release(Character)
		if Pressed then
			Pressed = false

			if Character and Character.Actions then
				task.spawn(pcall, Character.Actions.UseItem, Character, "End")
			end
		end
	end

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

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		local Character = GetCharacter()

		if not States["Combat/Rage/Enabled"].Value then
			Release(Character)
			if Game.Holster then
				Game.Holster.Prefer(nil)
			end
			Show("Ragebot off", nil, nil)
			return
		end

		local Item = Character and Character.EquippedItem
		local Carried = Character ~= nil and Game.Holster ~= nil and States["Combat/Guns/FromInventory"].Value
			and (not Item or Item.Type == "Melee")
		local Firearm = Item ~= nil and Item.Type == "Firearm"

		if not Character or not Character.Actions or not (Carried or Firearm) or Game.SpectateTarget or GuiService.MenuIsOpen then
			Release(Character)
			Show("No gun to shoot", nil, nil)
			return
		end

		if not States["Combat/Rage/Fire"].Value then
			Release(Character)
			Show("Auto Fire is off", Character, Firearm and Item or nil)
			return
		end

		local Need = States["Combat/Rage/HitChance"].Value / 100
		local Target, Part = Game.Rage.Select()

		-- free hands (or a melee) with Shoot From Inventory: a carried gun is fired where it is
		if Carried then
			Release(Character)

			local Gun = Game.Holster.Gun(Character)
			if Target and Gun then
				PickGun(Character, Part, Gun)
				Gun = Game.Holster.Gun(Character)
			end

			if not Target then
				Show("No target", Character, Gun)
				return
			end
			if not Gun then
				Game.Holster.Reload(Character)
				Show("Reloading", Character, nil)
				return
			end

			if Answer.Chance < Need then
				Show("Hit chance too low", Character, Gun)
			else
				Game.Holster.Fire(Character, Gun)
				Show("Firing from inventory", Character, Gun)
			end
			return
		end

		if PressedItem ~= Item then
			Release(Character)
			PressedItem = Item
		end

		if Item.Reloading then
			Release(Character)
			Show("Reloading", Character, Item)
			return
		end

		if not Target then
			Release(Character)
			Show("No target", Character, Item)
			return
		end

		local Waiting = if IsEmpty(Item) then "Empty"
			elseif Answer.Chance < Need * (if Pressed then HoldAt else 1) then "Hit chance too low"
			else nil

		if Waiting then
			Release(Character)
			Show(Waiting, Character, Item)
			return
		end

		Show("Firing", Character, Item)

		if Pressed then
			-- an automatic gun keeps firing while held, any other mode fires once per press
			if Item.FireMode ~= "Automatic" then
				Release(Character)
			elseif not Character.UsingItem or not Character.UseItemInput then
				-- the game's fire loop is over (your own click, a shove, a fall), or never began (a menu open)
				Release(Character)
				PressAfter = os.clock() + 0.15
			end
			return
		end

		-- the player is already firing, or the gun is not ready for the next shot
		if Character.UseItemInput or os.clock() < PressAfter or workspace:GetServerTimeNow() < (Item.NextShotValid or 0) then
			return
		end

		-- the automatic fire loop waits inside this call until the input ends, so it runs on its own thread
		Pressed = true
		task.spawn(pcall, Character.Actions.UseItem, Character, "Begin")
	end))

	Base.OnCleanup(function()
		Release(GetCharacter())
	end)
end
