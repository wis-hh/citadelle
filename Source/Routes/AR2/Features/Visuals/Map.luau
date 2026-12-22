local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

return function()
	local Revealed = false

	-- the map has its own switch for this, which the game never uses. It runs on a thread of its own, since a thread
	-- that has run the game's code can lose the access the menu needs.
	local function Reveal(Value)
		task.spawn(function()
			local Ok, Error = pcall(function()
				Game.Interface.Map:SetRevealed(Value)
			end)

			if not Ok then
				warn(`[Citadelle] reveal map: {Error}`)
			end
		end)
	end

	Base.OnCleanup(function()
		if Revealed then
			Revealed = false
			Reveal(false)
		end
	end)

	Tracker.NewThread(function()
		while true do
			local Value = States["World/RevealMap"].Value == true

			if Value ~= Revealed then
				Revealed = Value
				Reveal(Value)
			end

			task.wait(0.25)
		end
	end)
end
