local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@routes/Base")
local States = Base.Flags

local Hooks = require("@shared/Hooks")
local Helpers = require("@shared/Helpers")

local Framework = require(game:GetService("ReplicatedFirst").Framework)
local Bullets = Framework.require("Libraries", "Bullets")
local Animators = Framework.require("Classes", "Animators")

local GetSpredAngle = debug.getupvalue(Bullets.Fire, 3)
print(GetSpredAngle)

return function(self)
	do --@ no spread
		Hooks.new(GetSpredAngle, function(...)
			if States["Guns/NoSpread"].Value then
				local Arguments = table.pack(...)

				local RecoilData = Arguments[3].RecoilData
				local SpreadBase = RecoilData.SpreadBase or 0
				local Spread

				Spread = SpreadBase + (RecoilData.SpreadAddFPSZoom or 0)
				print((math.rad(Spread * 1 + 0)))
				return((math.rad(Spread * 1 + 0)))
			end

			return GetSpredAngle(...)
		end)
	end

    do --@ no recoil
        local RunAction; RunAction = Hooks.new(Animators.RunAction, function(self, Action, ...)
            if Action == "FireImpulse" and States["Guns/NoRecoil"].Value then
                return RunAction(self, Action, Vector2.zero, 0,0,0,0)
            end

            return RunAction(self, Action, ...)
        end).Reference
    end
end
