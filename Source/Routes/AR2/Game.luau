local Base = require("@core/Base")
local Targeting = require("@core/Targeting")
local Motion = require("@core/Motion")
local Ballistics = require("@core/Ballistics")

local States = Base.Flags
local Framework = require(game:GetService("ReplicatedFirst").Framework)

local Bins = { "Abstracts", "Classes", "Configs", "Entities", "Interface", "Libraries" }

local function NewBin(Bin)
	return setmetatable({}, {
		__index = function(self, Name)
			local Value = Framework.require(Bin, Name)
			rawset(self, Name, Value)
			return Value
		end,
	})
end

-- SpectateTarget: the player the Spectate list picked. SpectatePosition: where the map should be loaded while
-- spectating. RealView: the game camera's own values while the spectate view is drawn over it. All set by the spectate feature
local Game = { Framework = Framework, SpectateTarget = nil, SpectatePosition = nil, RealView = nil }

for _, Bin in Bins do
	Game[Bin] = NewBin(Bin)
end

-- how fast your bullets leave a gun, as the game works it out. Everything that works out where your shot goes uses this
function Game.MuzzleSpeed(Gun): number
	return (Gun.FireConfig.MuzzleVelocity or 0) * Game.Configs.Globals.MuzzleVelocityMod
end

-- what to call a player on screen. Features/Misc/Privacy.luau swaps this while other names are hidden.
function Game.ShownName(Player, Display: boolean?): string
	return if Display then Player.DisplayName else Player.Name
end

-- the gun a shot would come from: the one in your hands, or with free hands the one Shoot From Inventory would fire
function Game.ActiveGun(Character)
	local Item = Character and Character.EquippedItem
	if Item and Item.Type == "Firearm" then
		return Item
	end

	if Character and (not Item or Item.Type == "Melee") and Game.Holster then
		return Game.Holster.Gun(Character)
	end

	return nil
end

Game.Checks = {
	["Visible Only"] = function(Player, Character, Part)
		return Targeting.IsVisible(Player, Character, Part)
	end,

	-- there are no teams in AR2, so this skips the people in your squad
	["Team Check"] = function(Player, Character)
		return not Game.Interface.PlayerList:IsSquadCharacter(Character)
	end,
}

--// What can be told about someone else
-- The game's animator of a character holds what their client sent about them: the item in their hands, whether they
-- are zoomed in and where they look. Animators.find only returns one that already exists, so far off it may be unknown.
local function Shown(Model)
	local Ok, Animator = pcall(Game.Classes.Animators.find, Model)
	return if Ok and Animator then Animator.States else nil
end

function Game.HoldsGun(Model): boolean
	local Known = Shown(Model)
	local Equipped = Known and Known.EquippedItem
	local Name = type(Equipped) == "table" and Equipped.ItemName or nil

	-- the item's model is put in the character's Equipped folder under the item's name
	if not Name or Name == "" then
		local Folder = Model:FindFirstChild("Equipped")
		local Item = Folder and Folder:FindFirstChildWhichIsA("Model")
		Name = Item and Item.Name
	end

	local Data = Name and Game.Configs.ItemData[Name]
	return type(Data) == "table" and Data.Type == "Firearm"
end

-- zoomed in, with the line of their view passing close to you (the same measure as the ESP's Aim Warning)
function Game.AimsAtMe(Model): boolean
	local Known = Shown(Model)
	local Look = Known and Known.Zooming == true and Known.LookDirection
	if typeof(Look) ~= "Vector3" or Look.Magnitude < 0.01 then
		return false
	end

	local Mine = game:GetService("Players").LocalPlayer.Character
	local Root = Mine and Mine:FindFirstChild("HumanoidRootPart")
	local Head = Model:FindFirstChild("Head")
	if not Root or not Head then
		return false
	end

	Look = Look.Unit
	local Offset = Root.Position - Head.Position
	local Along = Offset:Dot(Look)

	return Along > 0 and (Offset - Look * Along).Magnitude <= math.max(4, Along * 0.07)
end

-- these two are about players: zombies are let through, Include Zombies is what decides about them
Game.Checks["Armed Only"] = function(Player, Character)
	return Player == nil or Game.HoldsGun(Character)
end

Game.Checks["Aiming At Me"] = function(Player, Character)
	return Player == nil or Game.AimsAtMe(Character)
end

-- The priorities that go by who the target is (the ragebot and the Targets tab offer them). Lowest wins, distance
-- settles a tie. nil for the priorities that only go by distance or the crosshair.
function Game.PriorityScore(Priority)
	if Priority == "Threat" then
		-- whoever is aiming at you, then whoever holds a gun, then the rest
		return function(Player, Character, _, Away)
			local Rank = if not Player then 2
				elseif Game.AimsAtMe(Character) then 0
				elseif Game.HoldsGun(Character) then 1
				else 2
			return Rank * 100000 + Away
		end
	elseif Priority == "Retaliate" then
		-- whoever shot at you last (Features/Combat/Threats.luau), then the nearest
		return function(Player, _, _, Away)
			local At = Player and Game.ShotAtBy and Game.ShotAtBy(Player)
			return if At then os.clock() - At else 100 + Away
		end
	elseif Priority == "Most Hurt" then
		-- by the damage you have done them (HitNotify): the server does not send other players' health
		return function(Player, _, _, Away)
			local Health = if Player and Game.EstimateHealth then Game.EstimateHealth(Player) else 1
			return Health * 100000 + Away
		end
	end

	return nil
end

-- How far the target will have moved after T seconds, for Ballistics.Solve: the one lead silent aim, the ragebot and
-- camera aim all use. Running is a straight line at the measured speed. Up and down is not: a jumping target is pulled
-- back by gravity and stops when it lands, and one standing on the ground is not moving up or down at all (stairs and
-- slopes only make the measured speed jitter), so extending the measured vertical speed in a straight line is what
-- overshoots people who run and jump. Own is your character's model, left out of the ground check. The result is scaled
-- by Prediction Strength.
function Game.GetLead(Target, Own)
	local Strength = (if States["Combat/Silent/Strength"] then States["Combat/Silent/Strength"].Value else 100) / 100
	local Velocity = Motion.GetVelocity(Target)
	local Root = Target:FindFirstChild("HumanoidRootPart")
	local Flat = Vector3.new(Velocity.X, 0, Velocity.Z)

	if not Root then
		return function(Time)
			return Velocity * Time * Strength
		end
	end

	local Params = RaycastParams.new()
	Params.FilterType = Enum.RaycastFilterType.Exclude
	Params.FilterDescendantsInstances = {
		Target,
		Own,
		workspace:FindFirstChild("Effects"),
		workspace:FindFirstChild("Characters"),
		workspace:FindFirstChild("Zombies"),
	}

	local Ground = workspace:Raycast(Root.Position, Vector3.new(0, -300, 0), Params)
	local Height = if Ground then Root.Position.Y - Ground.Position.Y else math.huge

	-- a standing root part is about 3 studs above the floor. Finding nothing at all below is the map not being loaded
	-- out there (a far target), not a long drop: someone really falling is seen moving fast
	if (Height < 4.5 and Velocity.Y < 20) or (not Ground and math.abs(Velocity.Y) < 20) then
		return function(Time)
			return Flat * Time * Strength
		end
	end

	-- on a ladder, in a seat or swimming they are off the ground without falling, and keep the speed they have
	local Known = Shown(Target)
	local Way = Known and Known.MoveState
	if Way == "Climbing" or Way == "Sitting" or Way == "Swimming" or Way == "SprintSwimming" then
		return function(Time)
			return Velocity * Time * Strength
		end
	end

	local Pull = workspace.Gravity
	local Floor = if Ground then -(Height - 3) else -math.huge

	return function(Time)
		local Rise = Velocity.Y * Time - 0.5 * Pull * Time ^ 2
		return (Flat * Time + Vector3.new(0, math.max(Rise, Floor), 0)) * Strength
	end
end

-- Hit sounds: name = asset id. The names are listed in the menu in this order.
local HitSoundIds = {
	["Among-Us"] = 7227567562,
	["ar2 body"] = 2062015952,
	["ar2 head"] = 2062016772,
	["ar2 limb"] = 6659353525,
	["bag"] = 364942410,
	["bambi"] = 8437203821,
	["bamboo"] = 3769434519,
	["bameware"] = 7898991882,
	["bb hit"] = 4645745735,
	["bb kill"] = 2636743632,
	["bell"] = 6534947240,
	["bitchbot"] = 5709456554,
	["bitchbot body"] = 3744371342,
	["Blackout"] = 3748776946,
	["body"] = 3213738472,
	["bonk"] = 3765689841,
	["bop"] = 8829676038,
	["bruh"] = 4275842574,
	["Bubble"] = 85730811347567,
	["button"] = 12221967,
	["carrier kill"] = 7139067012,
	["Chomp"] = 81906463817396,
	["click"] = 8053704437,
	["clink"] = 711751971,
	["clutch kill"] = 7379106527,
	["cod"] = 160432334,
	["crit"] = 296102734,
	["CSGO Headshot"] = 18315629371,
	["Die"] = 98450680047632,
	["Ding"] = 2868331684,
	["double kill"] = 6818527307,
	["doublekill 1"] = 1950547222,
	["doublekill 2"] = 130819307,
	["elevator"] = 8322227967,
	["emptygun"] = 203691822,
	["Exp"] = 80611228518495,
	["explosion"] = 2101148,
	["fart"] = 131314452,
	["fart2"] = 6367774932,
	["fatality"] = 7347423703,
	["fatality mkx"] = 6721975770,
	["fatality original"] = 158012252,
	["fortniteguns"] = 3008769599,
	["Gamesense"] = 4817809188,
	["Gnome"] = 115441166024380,
	["grenade hit"] = 5684745272,
	["HEADSHOT"] = 18362692980,
	["headshot"] = 8418469749,
	["Hitmarker"] = 705502934,
	["hitmarker 2"] = 8543972310,
	["hl crowbar"] = 546410481,
	["hl door"] = 4996094887,
	["hl elevator"] = 237877850,
	["hl med kit"] = 4720445506,
	["hl revolver"] = 1678424590,
	["Mega kill!"] = 92723765069002,
	["Minecraft"] = 6361963422,
	["MW2019 Killsound"] = 7644722553,
	["Neverlose"] = 8726881116,
	["nn dog"] = 5902468562,
	["OOF"] = 79348298352567,
	["Osu!"] = 7151989073,
	["Plush toy"] = 136601315351295,
	["Quake"] = 1455817260,
	["Rust"] = 1255040462,
	["Sans"] = 132322331764933,
	["Snap"] = 93172144688075,
	["TF2"] = 8255306220,
	["Windows XP"] = 9066167010,
}

local HitSoundNames = {}
for Name in HitSoundIds do
	table.insert(HitSoundNames, Name)
end
table.sort(HitSoundNames, function(A, B)
	return A:lower() < B:lower()
end)

Game.HitSounds = { Ids = HitSoundIds, Names = HitSoundNames }

-- extra (non-player) targets, switched on with the "Include Zombies" chip
local function GetZombies()
	local Folder = workspace:FindFirstChild("Zombies")
	return Folder and Folder:GetChildren() or {}
end

-- the body parts each "Hit Part" option can aim at (R15 rig, zombies included)
local Body = {
	"Head", "UpperTorso", "LowerTorso",
	"LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
}

local HitParts = {
	Head = { Parts = { "Head", "HumanoidRootPart" } },
	Torso = { Parts = { "UpperTorso", "HumanoidRootPart" } },
	Closest = { Parts = Body, ClosestPart = true },
	Legs = {
		Parts = { "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot" },
		ClosestPart = true,
	},
}
Game.HitParts = HitParts

--// Manipulation
-- A shot that cannot get through from where it would start is aimed at another point of the target that it can get to,
-- or started from somewhere else around your head: beside, above, below, ahead or behind. The bullet's path is traced
-- with its drop, the way the game flies it. A new start must be reachable in a straight line from your head, so a shot
-- never starts inside or behind whatever you are next to. The server is told that origin; how far from you it accepts
-- one is its own rule.
-- Walls is how many solid parts the shot may go through (Wallbang); the second result is how many it did. Terrain is
-- never gone through.
-- Two sets of parameters, made once: a search casts thousands of rays, and handing over a filter costs too. The first
-- ray of each check always skips the same folders, so its filter is only set again when one of them changes. The second
-- set is for the rays that carry on past something.
local FirstParams, PastParams = nil, nil
local Skipped = {} -- the folders FirstParams was last given

-- the folders every check skips. Looked up once for a whole path, not once for every straight piece of it
local function LookUp()
	local Characters = workspace:FindFirstChild("Characters")
	local Zombies = workspace:FindFirstChild("Zombies")
	local Effects = workspace:FindFirstChild("Effects")

	if not FirstParams then
		FirstParams, PastParams = RaycastParams.new(), RaycastParams.new()
		FirstParams.FilterType = Enum.RaycastFilterType.Exclude
		PastParams.FilterType = Enum.RaycastFilterType.Exclude
	end
	if Characters ~= Skipped.Characters or Zombies ~= Skipped.Zombies or Effects ~= Skipped.Effects then
		Skipped.Characters, Skipped.Zombies, Skipped.Effects = Characters, Zombies, Effects
		FirstParams.FilterDescendantsInstances = { Characters, Zombies, Effects }
	end
end

-- LookedUp: LookUp has just been run, for this path
local function Clear(From: Vector3, To: Vector3, Walls: number?, LookedUp: boolean?): (boolean, number)
	local Left = Walls or 0
	local Used = 0

	if not LookedUp then
		LookUp()
	end
	local Characters, Zombies, Effects = Skipped.Characters, Skipped.Zombies, Skipped.Effects

	local Params = FirstParams
	local Ignore = nil

	-- glass, leaves and the other things bullets go through do not count
	for _ = 1, 32 + Left do
		local Hit = workspace:Raycast(From, To - From, Params)

		if not Hit then
			return true, Used
		end
		-- a wall Wallbang has tagged for a shot still flying passes the game's test but is a wall all the same
		local Walled = Game.Walled and Game.Walled[Hit.Instance]
		if Walled or (not Game.Libraries.Raycasting.bulletCastLightFilter(Hit.Instance, true) and not Game.IsWindow(Hit.Instance)) then
			if Used >= Left or Hit.Instance == workspace.Terrain then
				return false, Used
			end
			Used += 1
		end

		Ignore = Ignore or { Characters, Zombies, Effects }
		table.insert(Ignore, Hit.Instance)
		PastParams.FilterDescendantsInstances = Ignore
		Params = PastParams
	end

	return false, Used
end

-- a window stops nothing: your bullet breaks it and carries on (Libraries/Bullets.lua bulletRaycast)
function Game.IsWindow(Part): boolean
	local Entities = Game.Libraries.Entities
	local Entity = Entities and Entities:Search(Part)
	return Entity ~= nil and Entity.Type == "Window"
end

-- whether a bullet fired from Origin gets to Goal (moved on by Lead during the flight), following its curve
local function Arrives(Origin: Vector3, Goal: Vector3, Lead: ((number) -> Vector3)?, Speed: number, Walls: number?): boolean
	local Gravity = Vector3.new(0, Game.Configs.Globals.ProjectileGravity, 0)
	local Direction, Time = Ballistics.Solve(Origin, Goal, Lead, Speed, Gravity)
	if not Direction then
		return false
	end

	-- a few straight pieces follow the curve closely
	local Steps = math.clamp(math.ceil((Goal - Origin).Magnitude / 60), 1, 6)
	local Left = Walls or 0
	LookUp()

	-- the far end first, where cover usually is, then yours: a blocked path is turned down in a ray or two. The answer is
	-- the same in any order
	for Index = 1, Steps do
		local Step = if Index == 1 then Steps elseif Index == 2 then 1 else Index - 1
		local From = if Step == 1 then Origin else Ballistics.Position(Origin, Direction, Speed, Gravity, Time * (Step - 1) / Steps)
		local To = Ballistics.Position(Origin, Direction, Speed, Gravity, Time * Step / Steps)
		local Open, Used = Clear(From, To, Left, true)
		if not Open then
			return false
		end
		Left -= Used
	end

	return true
end

Game.Arrives = Arrives

-- each place a shot may start from, as how far to the right of the line to the target, how far up and how far towards it
local Places = {
	{ 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 },
	{ 0.7, 0.7, 0 }, { -0.7, 0.7, 0 },
	{ 0.7, 0, 0.7 }, { -0.7, 0, 0.7 }, { 0, 0.7, 0.7 },
	{ 0.7, -0.7, 0 }, { -0.7, -0.7, 0 }, { 0, -1, 0 },
	{ 0.7, 0, -0.7 }, { -0.7, 0, -0.7 },
}

local MostParts = 3 -- of one target: every one is a path traced from every place

-- the points of a part a shot can be aimed at besides its middle: near its top, sides and bottom, well inside it
local function Edges(Part: BasePart, From: Vector3): { Vector3 }
	-- a head the hitbox expander made bigger counts only as far as the real one goes
	local Size = Game.HitboxRealSizes and Game.HitboxRealSizes[Part] or Part.Size
	local Middle = Part.Position
	local Flat = (Middle - From) * Vector3.new(1, 0, 1)
	local Right = if Flat.Magnitude > 1e-3 then Flat.Unit:Cross(Vector3.new(0, 1, 0)) else Vector3.new(1, 0, 0)
	local Up = Vector3.new(0, Size.Y * 0.38, 0)
	local Side = Right * (math.min(Size.X, Size.Z) * 0.38)

	return { Middle + Up, Middle + Side, Middle - Side, Middle - Up }
end

Game.Edges = Edges

-- Part, and after it the other parts of Character named in Names, for a shot to fall back on
function Game.PartsOf(Character: Model, Part: BasePart, Names: { string }?): { BasePart }
	local Parts = { Part }

	for _, Name in Names or {} do
		if #Parts >= MostParts then
			break
		end

		local Other = Character:FindFirstChild(Name)
		if Other and Other ~= Part and Other:IsA("BasePart") then
			table.insert(Parts, Other)
		end
	end

	return Parts
end

-- Where a shot at Parts (the wanted one first) should start from, the point it should be aimed at and the part that point
-- is on, then the walls that search was allowed; nil when nothing gets there. Origin is where the shot would start, Head is where your head is, Speed is the
-- gun's muzzle velocity in studs a second and Walls how many solid parts the shot may go through.
function Game.Manipulate(
	Origin: Vector3,
	Head: Vector3,
	Parts: { BasePart },
	Lead: ((number) -> Vector3)?,
	Speed: number,
	Walls: number?,
	Quick: boolean? -- for choosing a target: the middles only from shifted places, which costs a fraction of the rays
): (Vector3?, Vector3?, BasePart?, number?)
	local Wanted = Parts[1]
	local Around = Edges(Wanted, Head)

	-- from where you are every point is worth a try, as nothing has to move: the wanted part's, then the other parts
	local Direct = { { Wanted.Position, Wanted } }
	for _, Point in Around do
		table.insert(Direct, { Point, Wanted })
	end
	for Index = 2, #Parts do
		table.insert(Direct, { Parts[Index].Position, Parts[Index] })
	end

	local Flat = (Wanted.Position - Head) * Vector3.new(1, 0, 1)
	local Forward = if Flat.Magnitude > 1e-3 then Flat.Unit else Vector3.new(0, 0, -1)
	local Right = Forward:Cross(Vector3.new(0, 1, 0))
	local Most = States["Combat/Guns/ManipulationRange"].Value

	local function Search(Through: number, Edged: boolean): (Vector3?, Vector3?, BasePart?)
		for _, Aim in Direct do
			if Arrives(Origin, Aim[1], Lead, Speed, Through) then
				return Origin, Aim[1], Aim[2]
			end
			-- the head itself next: with the muzzle poked into cover, the head may still see past it
			if Arrives(Head, Aim[1], Lead, Speed, Through) then
				return Head, Aim[1], Aim[2]
			end
		end

		-- then from places around your head, nearest first: the closer to you, the likelier the server takes it
		local Open = {} -- the places you reach in a straight line
		local Shut = {} -- ways with something in them: further along is behind it too
		local Distance = 0

		repeat
			Distance = math.min(Distance + 1, Most)

			for Index, Place in Places do
				if Shut[Index] then
					continue
				end

				local Way = Right * Place[1] + Vector3.new(0, Place[2], 0) + Forward * Place[3]
				local From = Head + Way * Distance
				if not Clear(Head, From) then
					Shut[Index] = true
					continue
				end

				for _, Part in Parts do
					local Goal = Part.Position
					if Arrives(From, Goal, Lead, Speed, Through) then
						-- a little further out when that works too, so spread does not clip the corner
						local Further = Head + Way * math.min(Distance + 0.5, Most)
						if Clear(Head, Further) and Arrives(Further, Goal, Lead, Speed, Through) then
							From = Further
						end
						return From, Goal, Part
					end
				end

				table.insert(Open, From)
			end
		until Distance >= Most

		-- last, a shifted start at the edge of the wanted part
		for _, From in if Edged then Open else {} do
			for _, Goal in Around do
				if Arrives(From, Goal, Lead, Speed, Through) then
					return From, Goal, Wanted
				end
			end
		end

		return nil, nil, nil
	end

	local From, Goal, Part = Search(0, not Quick)
	local Through = 0

	-- with Wallbang, a start that leaves few enough walls in the way is a chance too
	if not From and Walls and Walls > 0 then
		From, Goal, Part = Search(Walls, false)
		Through = Walls
	end

	return From, Goal, Part, Through
end

-- Manipulate for a shot being fired. A search is thousands of rays when the cover is good and an automatic gun asks many
-- times a second, so the way last found to a part is tried first: seeing that it still holds is a handful of rays.
local Ways, WayCount = {}, 0 -- wanted part = { At, Through, Shift (from your head, nil: where the shot starts), On, Offset }
local WayFor = 1 -- seconds before the ways nearer to you are looked at again

function Game.ManipulateShot(
	Origin: Vector3,
	Head: Vector3,
	Parts: { BasePart },
	Lead: ((number) -> Vector3)?,
	Speed: number,
	Walls: number?
): (Vector3?, Vector3?, BasePart?)
	local Wanted = Parts[1]
	local Now = os.clock()
	local Way = Ways[Wanted]

	if Way and Now - Way.At < WayFor and table.find(Parts, Way.On) then
		-- one through walls gives way to a plain shot as soon as there is one
		if Way.Through > 0 and Arrives(Origin, Wanted.Position, Lead, Speed, 0) then
			return Origin, Wanted.Position, Wanted
		end

		local From = if Way.Shift then Head + Way.Shift else Origin
		local Goal = Way.On.Position + Way.Offset

		if (not Way.Shift or Clear(Head, From)) and Arrives(From, Goal, Lead, Speed, math.min(Way.Through, Walls or 0)) then
			return From, Goal, Way.On
		end
	end

	local From, Goal, On, Through = Game.Manipulate(Origin, Head, Parts, Lead, Speed, Walls)

	if not From then
		Ways[Wanted] = nil
		return nil, nil, nil
	end

	if WayCount > 50 then
		table.clear(Ways)
		WayCount = 0
	end
	if not Ways[Wanted] then
		WayCount += 1
	end
	Ways[Wanted] = {
		At = Now,
		Through = Through,
		Shift = if From ~= Origin then From - Head else nil,
		On = On,
		Offset = Goal - On.Position,
	}

	return From, Goal, On
end

-- Which of Parts a manipulated shot could reach when they cannot be hit as things are, for choosing a target. A search is
-- many rays and some callers ask every frame, so each answer is kept a moment and only a few searches are made at once.
local Reached, ReachedCount = {}, 0
local ReachFor = 0.25
local Window, Spent, MostSearches = -math.huge, 0, 2 -- searches in each tenth of a second

function Game.Reachable(Parts: { BasePart }, Walls: number?): BasePart?
	if not States["Combat/Guns/Manipulation"].Value then
		return nil
	end

	local Now = os.clock()
	local Key = Parts[1]
	local Kept = Reached[Key]
	if Kept and Now - Kept.At < ReachFor then
		return Kept.Part
	end

	local Current = Game.Classes.Players.get()
	local Character = Current and Current.Character
	local Item = Game.ActiveGun(Character)
	local Head = Character and Character.Instance and Character.Instance:FindFirstChild("Head")

	if not Head or not Item or not Item.FireConfig then
		return nil
	end

	if Now - Window >= 0.1 then
		Window, Spent = Now, 0
	end
	if Spent >= MostSearches then
		-- its turn comes a moment later: the last answer stands until then
		return if Kept and Now - Kept.At < 1 then Kept.Part else nil
	end
	Spent += 1

	local _, _, Part = Game.Manipulate(Head.Position, Head.Position, Parts, nil, Game.MuzzleSpeed(Item), Walls, true)

	if ReachedCount > 100 then
		table.clear(Reached)
		ReachedCount = 0
	end
	if not Reached[Key] then
		ReachedCount += 1
	end
	Reached[Key] = { At = Now, Part = Part }

	return Part
end

-- The target silent aim would pick right now and the part of it to aim at, shared by the hook and the target line.
-- Looking is a pass over every player with the selection checks (a ray each, for Visible Only), so the answer is kept
-- for a few frames for the things that ask every frame. A shot asks with Fresh and always gets a new one.
local Kept, KeptAt = nil, -math.huge
local KeepFor = 0.04
local MixedHead = true -- Hit Part "Mixed": what the last shot rolled

-- Visible Only for silent aim: whether a shot from your head gets there, the way the bullet flies, through the walls
-- Wallbang goes through. A camera in third person sees over things a shot cannot. Without a gun in hand, the camera.
local function Reaches(Player, Character, Aim)
	local Current = Game.Classes.Players.get()
	local Mine = Current and Current.Character
	local Head = Mine and Mine.Instance and Mine.Instance:FindFirstChild("Head")
	local Item = Game.ActiveGun(Mine)

	if not Head or not Item or not Item.FireConfig then
		return Targeting.IsVisible(Player, Character, Aim)
	end

	local Walls = if States["Combat/Guns/Wallbang"].Value then States["Combat/Guns/Wallbang/Max"].Value else 0
	return Arrives(Head.Position, Aim.Position, nil, Game.MuzzleSpeed(Item), Walls)
end

function Game.GetTarget(Fresh)
	local Now = os.clock()
	if not Fresh and Kept and Now - KeptAt < KeepFor then
		return Kept[1], Kept[2]
	end

	local Field = States["Combat/Silent/FOV/Enabled"].Value and States["Combat/Silent/FOV/Radius"].Value or nil
	local Enabled = States["Combat/Selection/Checks"].Value
	local Cheap = table.clone(Enabled)
	Cheap["Visible Only"] = nil
	local Filters = Targeting.BuildFilters(Game.Checks, Cheap)
	if Enabled["Visible Only"] then
		-- last, as it casts rays
		table.insert(Filters, Reaches)
	end
	local Extra = Enabled["Include Zombies"] and GetZombies() or nil

	-- Priority picks how the winner is chosen: Near Crosshair = closest to the mouse, Nearest = closest to you,
	-- Hit Chance (and anything unknown) = a mix of both
	local Priority = States["Combat/Selection/Target"].Value
	local Mode = if Priority == "Near Crosshair" then "Mouse" elseif Priority == "Nearest" then "Player" else "Both"

	local Wanted = States["Combat/Silent/Part"].Value
	if Wanted == "Mixed" then
		-- each shot rolls; what only looks (the target line) follows the last roll
		if Fresh then
			MixedHead = math.random() * 100 < States["Combat/Silent/HeadChance"].Value
		end
		Wanted = if MixedHead then "Head" else "Torso"
	end
	local HitPart = HitParts[Wanted] or HitParts.Head
	Game.AimNames = HitPart.Parts

	local Options = {
		Radius = States["Combat/Selection/Distance"].Value,
		Filters = Filters,
		FOV = Field,
		Extra = Extra,
		Mode = Mode,
		Score = Game.PriorityScore(Priority),
		Parts = HitPart.Parts,
		ClosestPart = HitPart.ClosestPart,
	}
	local Target, Part = nil, nil

	-- Stick To Target: the last one is kept for as long as it passes, before anyone else is looked at
	local Last = Kept and Kept[1]
	if States["Combat/Silent/Sticky"].Value and Last and Last.Parent then
		local Only = table.clone(Options)
		Only.Filters = table.clone(Filters)
		table.insert(Only.Filters, 1, function(_, Character)
			return Character == Last
		end)
		Target, Part = Targeting.GetClosest(Only)
	end

	if not Target then
		Target, Part = Targeting.GetClosest(Options)
	end

	-- With Manipulation on, someone you cannot see may still be shot from another place. When nobody passes as things
	-- are, they are looked at too, all the parts this Hit Part option can use
	if not Target and Enabled["Visible Only"] and States["Combat/Guns/Manipulation"].Value
		and States["Combat/Silent/Enabled"].Value
	then
		local Loose = table.clone(Enabled)
		Loose["Visible Only"] = nil

		Options.Filters = Targeting.BuildFilters(Game.Checks, Loose)
		Options.ClosestPart = false
		table.insert(Options.Filters, function(_, Character, Aim)
			local Walls = if States["Combat/Guns/Wallbang"].Value then States["Combat/Guns/Wallbang/Max"].Value else 0
			return Game.Reachable(Game.PartsOf(Character, Aim, HitPart.Parts), Walls) ~= nil
		end)

		Target, Part = Targeting.GetClosest(Options)
	end

	Kept, KeptAt = { Target, Part }, Now
	return Target, Part
end

return (Game :: any) :: Game
