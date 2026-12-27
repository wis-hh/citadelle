local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

-- What kind of zombie a model is, from its config (picked by the model's name): the tags the game's pointer label shows
-- (config.RareTag and the rest) and the boss rank its journal works out from config.ThreatLevel
-- (Interface/MainMenuClasses/TabClasses/Journal/Records.lua threatName). Read by the zombie ESP, the map and the radar.
local Tags = { "Rare", "Special", "Legacy", "Event" }
local Ranks = { { 9, "Big Boss" }, { 6, "Boss" }, { 4, "Mini-Boss" } }

local ZombieKinds = {}

-- what Show Only offers
ZombieKinds.Options = { "Mini-Boss", "Boss", "Big Boss", "Rare", "Special", "Legacy", "Event" }

local Cache = {}

local function Read(Config, Key)
	local Ok, Value = pcall(function()
		return Config[Key]
	end)
	return if Ok then Value else nil
end

-- { Tags = its tags, Is = a set of its rank and tags, Label = name and tags }, kept per name
function ZombieKinds.Of(Name)
	local Info = Cache[Name]
	if Info then
		return Info
	end

	local Found, Is = {}, {}
	local Ok, Config = pcall(function()
		return Game.Configs.Zombies:Get(Name)
	end)

	if Ok and type(Config) == "table" then
		for _, Tag in Tags do
			if Read(Config, Tag .. "Tag") then
				table.insert(Found, Tag)
				Is[Tag] = true
			end
		end

		local Threat = tonumber(Read(Config, "ThreatLevel"))
		for _, Rank in Ranks do
			if Threat and Threat >= Rank[1] then
				Is[Rank[2]] = true
				break
			end
		end
	end

	Info = { Tags = Found, Is = Is, Label = if #Found > 0 then string.format("%s [%s]", Name, table.concat(Found, ", ")) else Name }
	Cache[Name] = Info
	return Info
end

-- whether Show Only lets this one through: with nothing picked every zombie is shown
function ZombieKinds.Passes(Info)
	local Flag = States["Visuals/Zombies/Only"]
	local Wanted = Flag and Flag.Value

	if type(Wanted) ~= "table" then
		return true
	end

	local Any = false
	for Kind, On in Wanted do
		if On then
			if Info.Is[Kind] then
				return true
			end
			Any = true
		end
	end

	return not Any
end

return ZombieKinds
