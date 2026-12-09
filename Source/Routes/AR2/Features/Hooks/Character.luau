local Base = require("@routes/Base")
local States = Base.Flags
local Hooks = require("@shared/Hooks")

local Framework = require(game:GetService("ReplicatedFirst").Framework)
local Packets = Framework.require("Libraries", "Packets")

return function(self)
    local Encode; Encode = Hooks.new(Packets.Encode, function(self, Name, Arguments, Other)
        if Name ~= "StateReport" then 
            return Encode(self, Name, Arguments, Other)
        end

        if States["Guns/NoSpread"].Value then
            Arguments["FirstPerson"] = true
            Arguments["Zooming"] = true
            print("spoofed")
        end

        return Encode(self, Name, Arguments, Other)
    end).Reference
end
