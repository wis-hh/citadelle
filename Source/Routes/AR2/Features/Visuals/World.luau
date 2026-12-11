local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local Bright = Color3.fromRGB(178, 178, 178)

-- The game's Lighting library writes Lighting, its ColorCorrection, SunRays, Bloom, Atmosphere and the terrain Clouds
-- from a Heartbeat stepper (every frame on Ultra, down to every 10s on Low). The water check writes WaterBlur and
-- UnderWater on Stepped. Both run before rendering, so every value here is written again right before the frame is
-- drawn (render step priority Last), and the game's own value is kept to put back.
return function(self)
	local LightingLib = Game.Libraries.Lighting
	local Cameras = Game.Libraries.Cameras
	local UserSettings = Game.Libraries.UserSettings

	-- [Object][Property] = { Original, Written, Frame }
	local Overrides = {}
	local Frame = 0

	-- Value is the value to write, or a function of the game's own value. Whatever differs from what was written last
	-- frame was written by the game, so that becomes the value to restore
	local function Set(Object, Property, Value)
		local Props = Overrides[Object]
		if not Props then
			Props = {}
			Overrides[Object] = Props
		end

		local Current = Object[Property]
		local Entry = Props[Property]

		if not Entry then
			Entry = { Original = Current }
			Props[Property] = Entry
		elseif Current ~= Entry.Written then
			Entry.Original = Current
		end

		if type(Value) == "function" then
			Value = Value(Entry.Original)
		end

		if Current ~= Value then
			Object[Property] = Value
		end

		-- read back, floats come back rounded
		Entry.Written = Object[Property]
		Entry.Frame = Frame
	end

	-- puts back what the game had, unless the game already wrote something new
	local function Release(Object, Property, Entry)
		pcall(function()
			if Object[Property] == Entry.Written then
				Object[Property] = Entry.Original
			end
		end)

		Overrides[Object][Property] = nil
		if next(Overrides[Object]) == nil then
			Overrides[Object] = nil
		end
	end

	-- everything not set again this frame was turned off
	local function ReleaseStale()
		for Object, Props in Overrides do
			for Property, Entry in Props do
				if Entry.Frame ~= Frame then
					Release(Object, Property, Entry)
				end
			end
		end
	end

	local function ReleaseAll()
		for Object, Props in Overrides do
			for Property, Entry in Props do
				Release(Object, Property, Entry)
			end
		end
	end

	-- post effects can sit in Lighting or the camera (the damage blur is made in Lighting and destroyed after)
	local function ForEffects(Class, Callback)
		for _, Holder in { Lighting, workspace.CurrentCamera } do
			if Holder then
				for _, Child in Holder:GetChildren() do
					if Child:IsA(Class) then
						Callback(Child)
					end
				end
			end
		end
	end

	local function Disable(Effect)
		Set(Effect, "Enabled", false)
	end

	--@ custom time
	-- SetMode(Mode, Minutes) pins the time the game lights the world for (the main menu uses it). Its upvalues are the
	-- pinned time, the mode (nil in game, the menu sets its own) and the stepper. Pinning the time makes the game build
	-- the whole profile (sun, colors, fog) for that hour instead of only moving the sun.
	local PinnedTime = nil

	local function ReadMode()
		local Ok, Pinned, Mode = pcall(function()
			return debug.getupvalue(LightingLib.SetMode, 1), debug.getupvalue(LightingLib.SetMode, 2)
		end)

		if Ok and (Pinned == nil or type(Pinned) == "number") and (Mode == nil or type(Mode) == "string") then
			return true, Pinned, Mode
		end

		return false
	end

	local function UpdateTime()
		local Valid, Pinned, Mode = ReadMode()
		local Wanted = States["World/CustomTime"].Value and (States["World/TimeOfDay"].Value * 60) % 1440 or nil

		-- only in game: the menu scenes pin a mode and a time of their own
		if not Valid or Mode ~= nil then
			PinnedTime = nil
			return
		end

		if Wanted and Pinned ~= Wanted then
			LightingLib:SetMode(nil, Wanted)
			PinnedTime = Wanted
		elseif not Wanted and PinnedTime and Pinned == PinnedTime then
			LightingLib:SetMode(nil, nil)
			PinnedTime = nil
		end
	end

	--@ camera shake
	-- The character camera has two springs it adds on top of the view: one pushed by Flinch (bullets passing close,
	-- explosions) and one pushed by jumping, vaulting and landing. Both rest at zero, so they are held there right
	-- before the camera steps (its render step is at priority 10).
	local function ShakeSprings()
		local Camera = Cameras:GetCamera("Character")
		if not Camera then
			return
		end

		local Bob, Flinch

		local Ok, Value = pcall(debug.getupvalue, Camera.GetAnimationSpringValue, 1)
		if Ok and type(Value) == "table" and type(Value.SnapTo) == "function" then
			Bob = Value
		end

		local Found, Upvalues = pcall(debug.getupvalues, Camera.Flinch)
		if Found then
			for _, Upvalue in Upvalues do
				if type(Upvalue) == "table" and typeof(rawget(Upvalue, "p")) == "Vector3" and typeof(rawget(Upvalue, "v")) == "Vector3" then
					Flinch = Upvalue
				end
			end
		end

		return Bob, Flinch
	end

	local Bob, FlinchSpring

	RunService:BindToRenderStep("Citadelle No Shake", 9, function()
		if not States["World/NoShake"].Value then
			return
		end

		if not Bob or not FlinchSpring then
			Bob, FlinchSpring = ShakeSprings()
		end

		if Bob then
			Bob:SnapTo()
		end

		if FlinchSpring then
			FlinchSpring.p = Vector3.zero
			FlinchSpring.v = Vector3.zero
		end
	end)

	--@ everything written over the game
	RunService:BindToRenderStep("Citadelle Lighting", Enum.RenderPriority.Last.Value, function()
		Frame += 1

		pcall(UpdateTime)

		local Atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
		local Correction = Lighting:FindFirstChild("ColorCorrection")

		if States["World/Fullbright"].Value then
			Set(Lighting, "Ambient", Bright)
			Set(Lighting, "OutdoorAmbient", Bright)
			Set(Lighting, "Brightness", function(Original)
				return math.max(Original, 2)
			end)
			Set(Lighting, "ExposureCompensation", function(Original)
				return math.max(Original, 0)
			end)

			if Correction then
				Set(Correction, "Brightness", function(Original)
					return math.max(Original, 0)
				end)
			end
		end

		if States["World/NoFog"].Value then
			Set(Lighting, "FogEnd", 1e6)
			Set(Lighting, "FogStart", 1e6)

			if Atmosphere then
				Set(Atmosphere, "Density", 0)
				Set(Atmosphere, "Haze", 0)
			end
		end

		if States["World/NoShadows"].Value then
			Set(Lighting, "GlobalShadows", false)
		end

		if States["World/NoClouds"].Value then
			local Clouds = workspace.Terrain:FindFirstChildOfClass("Clouds")
			if Clouds then
				Set(Clouds, "Enabled", false)
			end
		end

		-- the game pins its own time, this only covers the static configs that ignore it
		if States["World/CustomTime"].Value and PinnedTime then
			Set(Lighting, "ClockTime", PinnedTime / 60)
		end

		local Tint = States["World/SkyColor"]
		if Tint.Value and Atmosphere then
			Set(Atmosphere, "Color", Tint.Color.Value)
			Set(Atmosphere, "Decay", Tint.Color.Value)
		end

		local Saturation = States["World/Saturation"].Value
		if Saturation ~= 0 and Correction then
			Set(Correction, "Saturation", function(Original)
				return math.clamp(Original + Saturation, -1, 1)
			end)
		end

		if States["World/NoBlur"].Value then
			ForEffects("BlurEffect", Disable)
			ForEffects("DepthOfFieldEffect", Disable)
		end

		if States["World/NoBloom"].Value then
			ForEffects("BloomEffect", Disable)
		end

		if States["World/NoSunRays"].Value then
			ForEffects("SunRaysEffect", Disable)
		end

		if States["World/NoWater"].Value then
			for _, Name in { "WaterBlur", "UnderWater" } do
				local Effect = Lighting:FindFirstChild(Name)
				if Effect and Effect:IsA("PostEffect") then
					Disable(Effect)
				end
			end
		end

		-- The camera reads the FoV settings every frame and zooms from them when aiming, so writing the setting
		-- (locally, the server copy is not touched) moves the base and keeps the aim zoom working
		if States["World/FOV/Enabled"].Value then
			local Amount = States["World/FOV/Amount"].Value

			for _, Name in { "FP Camera FoV", "TP Camera FoV" } do
				local Config = UserSettings:GetSettingConfig(Name)
				if type(Config) == "table" and type(Config.Value) == "number" then
					Set(Config, "Value", Amount)
				end
			end
		end

		ReleaseStale()
	end)

	--// Zoom
	-- Zoom narrows the field of view by a factor while it is on, with the toggle's key held (or switched on). The
	-- game's camera writes its field of view every frame, aim zoom included, so the value is lent: it is put back
	-- before the game steps (priority First) and the zoomed one written after it (priority Last), the same way the
	-- spectate view is, so the game never reads a field of view that is not its own. The factor is eased, so it
	-- opens and closes smoothly, and applied to the half angle's tangent, which is what a lens does: 3x is a third as
	-- wide to the eye, not a third of the degrees. The state report to the server carries the field of view, so the
	-- game's own value is what the Encode hook (Hooks.luau) sends while zoomed (Game.ZoomReal).
	-- Mouse sensitivity is not scaled: it is the game's camera that reads the mouse.
	local Factor = 1
	local Lent = nil

	RunService:BindToRenderStep("Citadelle Zoom Restore", Enum.RenderPriority.First.Value, function()
		if Lent then
			Lent.Camera.FieldOfView = Lent.FieldOfView
			Lent = nil
			Game.ZoomReal = nil
		end
	end)

	RunService:BindToRenderStep("Citadelle Zoom", Enum.RenderPriority.Last.Value, function(Delta)
		local Goal = if States["World/Zoom/Enabled"].Value and not Game.SpectateTarget then States["World/Zoom/Amount"].Value else 1
		Factor += (Goal - Factor) * (1 - math.exp(-14 * Delta))

		if math.abs(Goal - Factor) < 0.005 then
			Factor = Goal
		end

		local Camera = workspace.CurrentCamera
		if Factor > 1.001 and Camera then
			Lent = { Camera = Camera, FieldOfView = Camera.FieldOfView }
			Game.ZoomReal = Camera.FieldOfView
			Camera.FieldOfView = math.deg(2 * math.atan(math.tan(math.rad(Camera.FieldOfView) / 2) / Factor))
		end
	end)

	Base.OnCleanup(function()
		RunService:UnbindFromRenderStep("Citadelle Zoom Restore")
		RunService:UnbindFromRenderStep("Citadelle Zoom")

		if Lent then
			Lent.Camera.FieldOfView = Lent.FieldOfView
			Lent = nil
		end
		Game.ZoomReal = nil
	end)

	Base.OnCleanup(function()
		RunService:UnbindFromRenderStep("Citadelle Lighting")
		RunService:UnbindFromRenderStep("Citadelle No Shake")
		ReleaseAll()

		local Valid, Pinned, Mode = ReadMode()
		if PinnedTime and Valid and Mode == nil and Pinned == PinnedTime then
			pcall(LightingLib.SetMode, LightingLib, nil, nil)
		end
		PinnedTime = nil
	end)
end
