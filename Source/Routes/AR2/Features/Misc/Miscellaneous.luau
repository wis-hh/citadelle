local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local MinDistance = 4 -- studs, the closest the third person lock lets the camera come
local StepName = "Citadelle Third Person"

-- The character camera (Abstracts/Cameras/Character) is stepped by Libraries/Cameras at render priority 10. That
-- library reports and kills the camera if its Step function is replaced, so nothing here replaces a function of it:
-- third person is done by changing its state just before it steps, and the shake by changing its springs.
return function(self)
	local Cameras = Game.Libraries.Cameras
	local Camera

	-- the cameras are loaded when the library is first required, this only waits for that
	repeat
		Camera = Cameras:GetCamera("Character")
		if not Camera then
			task.wait(1)
		end
	until Camera

	--// Third person lock
	-- First person is Camera.FirstPerson plus the zoom distance num3, an upvalue shared by the camera's local functions.
	-- setCameraOffsets (upvalue 1 of Step) holds it as upvalue 3, and upvalue 8 is num5, the last third person
	-- distance. Aiming snaps to first person through Character.AimSnapRequested, and the scroll wheel and the toggle
	-- key go through enterFirstPerson; all of them end as FirstPerson = true, which is undone here before every step.
	-- A scope whose ZoomedDistance is 0 sets first person inside the step itself, so scopes still zoom in.
	-- Upvalues are numbered in the order the function first uses them. setCameraOffsets calls itself (the
	-- FirstPersonReturn branch), so it holds itself as upvalue 11: that proves this is the right function and the
	-- numbering matches, which the type checks alone (three numbers look alike) would not.
	-- (in a pcall: asking for an upvalue a function does not have can throw)
	local Offsets = nil
	local Ready = pcall(function()
		Offsets = debug.getupvalue(Camera.Step, 1)
		assert(typeof(Offsets) == "function"
			and typeof(debug.getupvalue(Offsets, 1)) == "function"
			and rawequal(debug.getupvalue(Offsets, 11), Offsets)
			and type(debug.getupvalue(Offsets, 2)) == "boolean"
			and type(debug.getupvalue(Offsets, 3)) == "number"
			and type(debug.getupvalue(Offsets, 8)) == "number")
	end)

	if Ready then
		RunService:BindToRenderStep(StepName, 9, function()
			if not States["Misc/ThirdPerson"].Value or not Camera.Enabled or Camera.VehicleBase then
				return
			end

			local Character = Camera.Character
			if not Character or Character.Destroyed then
				return
			end

			Character.AimSnapRequested = false
			Camera.AimSnapped = false

			local Distance = debug.getupvalue(Offsets, 3)
			if Camera.FirstPerson or Camera.FirstPersonReturn or Distance < MinDistance then
				local Last = debug.getupvalue(Offsets, 8)
				Camera.FirstPerson = false
				Camera.FirstPersonReturn = nil
				debug.setupvalue(Offsets, 3, math.max(Last, MinDistance))
			end
		end)

		Base.OnCleanup(function()
			RunService:UnbindFromRenderStep(StepName)
		end)
	else
		warn("[Citadelle] third person lock: the camera's setCameraOffsets did not match")
	end
end
