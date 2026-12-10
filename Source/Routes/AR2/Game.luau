local Base = require("@core/Base")
local Targeting = require("@core/Targeting")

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

Game.Checks = {
	["Visible Only"] = function(Player, Character, Part)
		return Targeting.IsVisible(Player, Character, Part)
	end,

	-- there are no teams in AR2, so this skips the people in your squad
	["Team Check"] = function(Player, Character)
		return not Game.Interface.PlayerList:IsSquadCharacter(Character)
	end,
}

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

-- the target silent aim would pick right now and the part of it to aim at, shared by the hook and the target line
function Game.GetTarget()
	local Field = States["Combat/Silent/FOV/Enabled"].Value and States["Combat/Silent/FOV/Radius"].Value or nil
	local Enabled = States["Combat/Selection/Checks"].Value
	local Filters = Targeting.BuildFilters(Game.Checks, Enabled)
	local Extra = Enabled["Include Zombies"] and GetZombies() or nil

	-- Priority picks how the winner is chosen: Near Crosshair = closest to the mouse, Nearest = closest to you,
	-- Hit Chance (and anything unknown) = a mix of both
	local Priority = States["Combat/Selection/Target"].Value
	local Mode = if Priority == "Near Crosshair" then "Mouse" elseif Priority == "Nearest" then "Player" else "Both"

	local HitPart = HitParts[States["Combat/Silent/Part"].Value] or HitParts.Head

	local Target, Part = Targeting.GetClosest({
		Radius = States["Combat/Selection/Distance"].Value,
		Filters = Filters,
		FOV = Field,
		Extra = Extra,
		Mode = Mode,
		Parts = HitPart.Parts,
		ClosestPart = HitPart.ClosestPart,
	})

	return Target, Part
end

return (Game :: any) :: Game
