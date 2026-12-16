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

Game.Checks = {
	["Visible Only"] = function(Player, Character, Part)
		return Targeting.IsVisible(Player, Character, Part)
	end,

	-- there are no teams in AR2, so this skips the people in your squad
	["Team Check"] = function(Player, Character)
		return not Game.Interface.PlayerList:IsSquadCharacter(Character)
	end,
}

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
}

--// Manipulation
-- A shot that cannot get through from where it would start is started from beside, above or below your head instead.
-- The bullet's path is traced with its drop, the way the game flies it. The new point must be reachable in a straight
-- line from your head, so a shot never starts inside or behind whatever you are next to. The server is told that
-- origin; how far from you it accepts one is its own rule.
local function Clear(From: Vector3, To: Vector3): boolean
	local Ignore = {
		workspace:FindFirstChild("Characters"),
		workspace:FindFirstChild("Zombies"),
		workspace:FindFirstChild("Effects"),
	}
	local Params = RaycastParams.new()
	Params.FilterType = Enum.RaycastFilterType.Exclude

	-- glass, leaves and the other things bullets go through do not count
	for _ = 1, 16 do
		Params.FilterDescendantsInstances = Ignore
		local Hit = workspace:Raycast(From, To - From, Params)

		if not Hit then
			return true
		end
		if not Game.Libraries.Raycasting.bulletCastLightFilter(Hit.Instance, true) then
			return false
		end
		table.insert(Ignore, Hit.Instance)
	end

	return false
end

-- whether a bullet fired from Origin gets to Goal (moved on by Lead during the flight), following its curve
local function Arrives(Origin: Vector3, Goal: Vector3, Lead: ((number) -> Vector3)?, Speed: number): boolean
	local Gravity = Vector3.new(0, Game.Configs.Globals.ProjectileGravity, 0)
	local Direction, Time = Ballistics.Solve(Origin, Goal, Lead, Speed, Gravity)
	if not Direction then
		return false
	end

	-- a few straight pieces follow the curve closely
	local Steps = math.clamp(math.ceil((Goal - Origin).Magnitude / 60), 1, 6)
	local From = Origin

	for Step = 1, Steps do
		local To = Ballistics.Position(Origin, Direction, Speed, Gravity, Time * Step / Steps)
		if not Clear(From, To) then
			return false
		end
		From = To
	end

	return true
end

-- how far to the right of the line to the target, and how far up, each place tried is
local Sides = {
	{ 1, 0 }, { -1, 0 }, { 0, 1 },
	{ 0.7, 0.7 }, { -0.7, 0.7 },
	{ 0.7, -0.7 }, { -0.7, -0.7 }, { 0, -1 },
}

-- Where a shot at Goal should start from: Origin when that already gets there, else the nearest place around Head that
-- does, else nil. Speed is the gun's muzzle velocity in studs a second.
function Game.Manipulate(Origin: Vector3, Head: Vector3, Goal: Vector3, Lead: ((number) -> Vector3)?, Speed: number): Vector3?
	if Arrives(Origin, Goal, Lead, Speed) then
		return Origin
	end

	-- the head itself next: with the muzzle poked into cover, the head may still see past it
	if Arrives(Head, Goal, Lead, Speed) then
		return Head
	end

	local Flat = (Goal - Head) * Vector3.new(1, 0, 1)
	if Flat.Magnitude < 1e-3 then
		return nil
	end

	local Right = Flat.Unit:Cross(Vector3.new(0, 1, 0))
	local Most = States["Combat/Guns/ManipulationRange"].Value
	local Distance = 0

	local function Works(Point)
		return Clear(Head, Point) and Arrives(Point, Goal, Lead, Speed)
	end

	-- nearest first: the closer to you, the likelier the server takes it
	repeat
		Distance = math.min(Distance + 1, Most)

		for _, Side in Sides do
			local Way = Right * Side[1] + Vector3.new(0, Side[2], 0)
			local Point = Head + Way * Distance

			if Works(Point) then
				-- a little further out when that works too, so spread does not clip the corner
				local Further = Head + Way * math.min(Distance + 0.5, Most)
				return if Works(Further) then Further else Point
			end
		end
	until Distance >= Most

	return nil
end

-- Whether a manipulated shot could reach a part that cannot be seen, for choosing a target. A search is many rays and
-- some callers ask every frame, so each answer is kept a moment.
local Reached, ReachedCount = {}, 0
local ReachFor = 0.2

function Game.Reachable(Part: BasePart): boolean
	if not States["Combat/Guns/Manipulation"].Value then
		return false
	end

	local Now = os.clock()
	local Kept = Reached[Part]
	if Kept and Now - Kept.At < ReachFor then
		return Kept.Value
	end

	local Current = Game.Classes.Players.get()
	local Character = Current and Current.Character
	local Item = Character and Character.EquippedItem
	local Head = Character and Character.Instance and Character.Instance:FindFirstChild("Head")

	if not Head or not Item or not Item.FireConfig then
		return false
	end

	local Speed = Game.MuzzleSpeed(Item)
	local Value = Game.Manipulate(Head.Position, Head.Position, Part.Position, nil, Speed) ~= nil

	if ReachedCount > 100 then
		table.clear(Reached)
		ReachedCount = 0
	end
	if not Reached[Part] then
		ReachedCount += 1
	end
	Reached[Part] = { At = Now, Value = Value }

	return Value
end

-- The target silent aim would pick right now and the part of it to aim at, shared by the hook and the target line.
-- Looking is a pass over every player with the selection checks (a ray each, for Visible Only), so the answer is kept
-- for a few frames for the things that ask every frame. A shot asks with Fresh and always gets a new one.
local Kept, KeptAt = nil, -math.huge
local KeepFor = 0.04

function Game.GetTarget(Fresh)
	local Now = os.clock()
	if not Fresh and Kept and Now - KeptAt < KeepFor then
		return Kept[1], Kept[2]
	end

	local Field = States["Combat/Silent/FOV/Enabled"].Value and States["Combat/Silent/FOV/Radius"].Value or nil
	local Enabled = States["Combat/Selection/Checks"].Value
	local Filters = Targeting.BuildFilters(Game.Checks, Enabled)
	local Extra = Enabled["Include Zombies"] and GetZombies() or nil

	-- Priority picks how the winner is chosen: Near Crosshair = closest to the mouse, Nearest = closest to you,
	-- Hit Chance (and anything unknown) = a mix of both
	local Priority = States["Combat/Selection/Target"].Value
	local Mode = if Priority == "Near Crosshair" then "Mouse" elseif Priority == "Nearest" then "Player" else "Both"

	local HitPart = HitParts[States["Combat/Silent/Part"].Value] or HitParts.Head

	local Options = {
		Radius = States["Combat/Selection/Distance"].Value,
		Filters = Filters,
		FOV = Field,
		Extra = Extra,
		Mode = Mode,
		Parts = HitPart.Parts,
		ClosestPart = HitPart.ClosestPart,
	}
	local Target, Part = Targeting.GetClosest(Options)

	-- With Manipulation on, someone you cannot see may still be shot from another place. When nobody passes as things
	-- are, they are looked at too: only the first aim part of each, as every one is a search
	if not Target and Enabled["Visible Only"] and States["Combat/Guns/Manipulation"].Value
		and States["Combat/Silent/Enabled"].Value
	then
		local Loose = table.clone(Enabled)
		Loose["Visible Only"] = nil

		Options.Filters = Targeting.BuildFilters(Game.Checks, Loose)
		Options.ClosestPart = false
		table.insert(Options.Filters, function(_, _, Aim)
			return Game.Reachable(Aim)
		end)

		Target, Part = Targeting.GetClosest(Options)
	end

	Kept, KeptAt = { Target, Part }, Now
	return Target, Part
end

return (Game :: any) :: Game
