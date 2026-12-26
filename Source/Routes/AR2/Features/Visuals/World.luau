local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Base = require("@core/Base")
local Support = require("@core/Support")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local White = Color3.new(1, 1, 1)

-- The game's Lighting library writes Lighting, its ColorCorrection, SunRays, Bloom, Atmosphere and the terrain Clouds
-- from a Heartbeat stepper (every frame on Ultra, down to every 10s on Low). The water check writes WaterBlur and
-- UnderWater on Stepped. Both run before rendering, so every value here is written again right before the frame is
-- drawn (render step priority Last), and the game's own value is kept to put back.
return function(self)
	local LightingLib = Game.Libraries.Lighting
	local Cameras = Game.Libraries.Cameras
	local UserSettings = Game.Libraries.UserSettings

	-- [Object][Property] = { Original, Written, Asked, Frame }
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

		-- floats come back rounded, so what is there is read back once and what was asked for is kept beside it: comparing
		-- the two would write the same value again every frame
		if Current ~= Entry.Written or Value ~= Entry.Asked then
			if Current ~= Value then
				Object[Property] = Value
				Current = Object[Property]
			end
			Entry.Written, Entry.Asked = Current, Value
		end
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
	local function Disable(Effect)
		Set(Effect, "Enabled", false)
	end

	-- the post effects the toggles turn off, found in one pass over Lighting and the camera instead of one pass each
	local EffectFlags = {
		BlurEffect = "World/NoBlur",
		DepthOfFieldEffect = "World/NoBlur",
		BloomEffect = "World/NoBloom",
		SunRaysEffect = "World/NoSunRays",
	}
	local WaterEffects = { "WaterBlur", "UnderWater" }
	local FieldNames = { "FP Camera FoV", "TP Camera FoV" }
	local Holders = {}

	local function DisableEffects()
		Holders[1], Holders[2] = Lighting, workspace.CurrentCamera

		for Index = 1, 2 do
			local Holder = Holders[Index]
			if Holder then
				for _, Child in Holder:GetChildren() do
					local Flag = EffectFlags[Child.ClassName]
					if Flag and States[Flag].Value then
						Disable(Child)
					end
				end
			end
		end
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
		-- No Flinch (Movement tab) holds only the flinch spring, No Camera Shake both
		local Shake, Flinched = States["World/NoShake"].Value, States["Misc/Actions/NoFlinch"].Value
		if not Shake and not Flinched then
			return
		end

		if not Bob or not FlinchSpring then
			Bob, FlinchSpring = ShakeSprings()
		end

		if Bob and Shake then
			Bob:SnapTo()
		end

		if FlinchSpring then
			FlinchSpring.p = Vector3.zero
			FlinchSpring.v = Vector3.zero
		end
	end)

	--@ players on the map
	-- the map has a view of its own for staff that marks every character (Interface/Map.lua EnableGodview), switched on
	-- and off here
	local Godview = false

	Tracker.NewThread(function()
		while true do
			local Wanted = States["Visuals/Players/Map"].Value

			if Wanted ~= Godview then
				local Ok, Problem = pcall(function()
					local Map = Game.Interface.Map
					if Wanted then
						Map:EnableGodview()
					else
						Map:DisableGodview()
					end
				end)

				if Ok then
					Godview = Wanted
				else
					warn("[Citadelle] players on map: " .. tostring(Problem))
					task.wait(5)
				end
			end

			task.wait(0.5)
		end
	end)

	Base.OnCleanup(function()
		if Godview then
			pcall(function()
				Game.Interface.Map:DisableGodview()
			end)
		end
	end)

	--@ everything written over the game
	local Switches = {
		"World/Fullbright", "World/NoShadows", "World/CustomTime", "World/NoFog", "World/Fog/Custom", "World/SkyColor",
		"World/NoClouds", "World/Clouds/Custom", "World/NoSunMoon", "World/ColorTint", "World/NoBlur", "World/NoBloom",
		"World/NoSunRays", "World/NoWater", "World/NoDamageFlash", "World/FOV/Enabled",
	}
	-- sliders that do something on their own, 0 leaves the game's value alone
	local Amounts = { "World/Exposure", "World/Brightness", "World/Contrast", "World/Saturation" }

	local function AnythingOn()
		for _, Flag in Switches do
			if States[Flag].Value then
				return true
			end
		end
		for _, Flag in Amounts do
			if States[Flag].Value ~= 0 then
				return true
			end
		end
		return false
	end

	-- A property is set once a frame, so everything that touches one is folded into its single write: Fullbright
	-- first (by its strength), then the slider on top. These work out one property each from the game's own value and the
	-- settings of this frame, which Light reads
	local Strength, Exposure, Brightness, Contrast, Saturation = 0, 0, 0, 0, 0
	local LightColor, Tint = White, nil

	local function LitColor(Original)
		return Original:Lerp(LightColor, Strength)
	end
	local function LitBrightness(Original)
		return math.max(Original, 2 * Strength)
	end
	local function LitExposure(Original)
		return Original + (math.max(Original, 0) - Original) * Strength + Exposure
	end
	local function GradeBrightness(Original)
		return Original + (math.max(Original, 0) - Original) * Strength + Brightness
	end
	local function GradeContrast(Original)
		return Original + (math.min(Original, 0) - Original) * Strength + Contrast
	end
	local function GradeTint(Original)
		return if Tint.Value then Tint.Color.Value else Original:Lerp(White, Strength)
	end
	local function GradeSaturation(Original)
		return math.clamp(Original + Saturation, -1, 1)
	end

	local function Light(Correction)
		local Full = States["World/Fullbright"]
		Strength = if Full.Value then States["World/Fullbright/Strength"].Value / 100 else 0
		Exposure = States["World/Exposure"].Value

		if Full.Value then
			LightColor = Full.Color.Value
			Set(Lighting, "Ambient", LitColor)
			Set(Lighting, "OutdoorAmbient", LitColor)
			Set(Lighting, "Brightness", LitBrightness)
		end

		if Full.Value or Exposure ~= 0 then
			Set(Lighting, "ExposureCompensation", LitExposure)
		end

		if not Correction then
			return
		end

		Brightness = States["World/Brightness"].Value
		Contrast = States["World/Contrast"].Value
		Saturation = States["World/Saturation"].Value
		Tint = States["World/ColorTint"]

		-- a dark grade darkens the night as much as the light does, so Fullbright lifts it too
		if Full.Value or Brightness ~= 0 then
			Set(Correction, "Brightness", GradeBrightness)
		end

		if Full.Value or Contrast ~= 0 then
			Set(Correction, "Contrast", GradeContrast)
		end

		if Full.Value or Tint.Value then
			Set(Correction, "TintColor", GradeTint)
		end

		if Saturation ~= 0 then
			Set(Correction, "Saturation", GradeSaturation)
		end
	end

	local function Sky()
		local Atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
		local NoFog = States["World/NoFog"].Value

		if NoFog then
			Set(Lighting, "FogEnd", 1e6)
			Set(Lighting, "FogStart", 1e6)
		end

		if Atmosphere then
			if NoFog then
				Set(Atmosphere, "Density", 0)
				Set(Atmosphere, "Haze", 0)
			elseif States["World/Fog/Custom"].Value then
				Set(Atmosphere, "Density", States["World/Fog/Density"].Value / 100)
				Set(Atmosphere, "Haze", States["World/Fog/Haze"].Value)
			end

			local Tint = States["World/SkyColor"]
			if Tint.Value then
				Set(Atmosphere, "Color", Tint.Color.Value)
				Set(Atmosphere, "Decay", Tint.Color.Value)
			end
		end

		local Clouds = workspace.Terrain:FindFirstChildOfClass("Clouds")
		if Clouds then
			local Custom = States["World/Clouds/Custom"]
			if States["World/NoClouds"].Value then
				Set(Clouds, "Enabled", false)
			elseif Custom.Value then
				Set(Clouds, "Enabled", true)
				Set(Clouds, "Cover", States["World/Clouds/Cover"].Value / 100)
				Set(Clouds, "Density", States["World/Clouds/Density"].Value / 100)
				Set(Clouds, "Color", Custom.Color.Value)
			end
		end

		-- the game swaps the sky with the area, the one left behind is put back by ReleaseStale
		if States["World/NoSunMoon"].Value then
			local Box = Lighting:FindFirstChildOfClass("Sky")
			if Box then
				Set(Box, "CelestialBodiesShown", false)
			end
		end
	end

	-- Being hit adds a grade and a blur of its own that fade out (Classes/Characters.lua damageEffect). Neither is
	-- named, so they carry the class's default name, which for the grade is also the name of the game's own one
	local DamageNames = {
		ColorCorrectionEffect = { ColorCorrection = true, ColorCorrectionEffect = true },
		BlurEffect = { Blur = true, BlurEffect = true },
	}

	local function DisableDamageFlash(Correction)
		for _, Child in Lighting:GetChildren() do
			local Names = DamageNames[Child.ClassName]
			if Names and Names[Child.Name] and Child ~= Correction then
				Disable(Child)
			end
		end
	end

	RunService:BindToRenderStep("Citadelle Lighting", Enum.RenderPriority.Last.Value, function()
		-- nothing on and nothing written by an earlier frame: the common case costs a few reads
		if next(Overrides) == nil and not PinnedTime and not AnythingOn() then
			return
		end

		Frame += 1

		-- the pinned time is only read from the game when it matters: it is wanted, or it was pinned by this
		if PinnedTime or States["World/CustomTime"].Value then
			pcall(UpdateTime)
		end

		-- the game's own grade is the first of that name, anything added later comes after it
		local Correction = Lighting:FindFirstChild("ColorCorrection")

		Light(Correction)
		Sky()

		if States["World/NoShadows"].Value then
			Set(Lighting, "GlobalShadows", false)
		end

		-- the game pins its own time, this only covers the static configs that ignore it
		if States["World/CustomTime"].Value and PinnedTime then
			Set(Lighting, "ClockTime", PinnedTime / 60)
		end

		if States["World/NoBlur"].Value or States["World/NoBloom"].Value or States["World/NoSunRays"].Value then
			DisableEffects()
		end

		if States["World/NoDamageFlash"].Value then
			DisableDamageFlash(Correction)
		end

		if States["World/NoWater"].Value then
			for _, Name in WaterEffects do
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

			for _, Name in FieldNames do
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

	-- Mouse sensitivity while zoomed. The game lowers it when you aim down sights (Abstracts/Cameras/Character.lua,
	-- getSensitivityModifier): "Camera Aim Sensitivity" times the narrowed field of view over the setting's, and only
	-- while Character.Zooming (or binoculars) is on. The mouse turns the camera's Yaw and Pitch (the table Step holds as
	-- an upvalue) from an input event, which runs between the end of one frame and the start of the next. So the angles
	-- are noted when the frame is done, and at the start of the next the turn made in between is scaled down by the
	-- same amount. When the game is already aiming it has scaled by the narrowed field of view itself, which includes
	-- this zoom, so nothing more is done then.
	local Angles, AnglesOf = nil, nil
	local Noted = nil -- { Angles, Yaw, Pitch, Scale }

	local function GetAngles()
		local Camera = Cameras:GetCamera("Character")
		if not Camera or Cameras:GetCurrent() ~= Camera then
			return nil
		end

		if Camera.Step ~= AnglesOf then
			AnglesOf, Angles = Camera.Step, nil

			for _, Value in Support.GetUpvalues(Camera.Step) do
				if type(Value) == "table" and type(rawget(Value, "Pitch")) == "number" and type(rawget(Value, "Yaw")) == "number" then
					Angles = Value
					break
				end
			end
		end

		return Angles, Camera
	end

	local function ZoomedSensitivity(Camera, Zoomed)
		local Ok, Scale = pcall(function()
			local Aim = (UserSettings:GetSetting("Camera Aim Sensitivity") or 75) / 100
			local Setting = if Camera.FirstPerson then UserSettings:GetSetting("FP Camera FoV") or 75 else UserSettings:GetSetting("TP Camera FoV") or 70
			local Ratio = math.clamp(math.tan(math.rad(Zoomed) / 2) / math.tan(math.rad(Setting) / 2), 0, 1)

			-- the aim setting is a flat cut, so it is eased in with the zoom: at full strength it would cut the
			-- sensitivity by a quarter the moment the zoom starts to open or while it is almost closed
			local Blend = math.clamp((Factor - 1) * 2, 0, 1)

			return (1 - (1 - Aim) * Blend) * Ratio
		end)

		return if Ok then Scale else 1 / Factor
	end

	RunService:BindToRenderStep("Citadelle Zoom Restore", Enum.RenderPriority.First.Value, function()
		if Noted then
			local Note = Noted
			Noted = nil

			local Table = GetAngles()
			if Table == Note[1] then
				local Yaw, Pitch = Table.Yaw - Note[2], Table.Pitch - Note[3]

				-- a snap (the game or another feature setting the angles) is not a mouse move, and is left alone
				if (Yaw ~= 0 or Pitch ~= 0) and math.abs(Yaw) < 1 and math.abs(Pitch) < 1 then
					Table.Yaw = Note[2] + Yaw * Note[4]
					Table.Pitch = Note[3] + Pitch * Note[4]
				end
			end
		end

		if Lent then
			Lent.Camera.FieldOfView = Lent.FieldOfView
			Lent = nil
			Game.ZoomReal = nil
		end
	end)

	RunService:BindToRenderStep("Citadelle Zoom", Enum.RenderPriority.Last.Value, function(Delta)
		local Goal = if States["World/Zoom/Enabled"].Value and not Game.SpectateTarget then States["World/Zoom/Amount"].Value else 1
		Factor += (Goal - Factor) * (1 - math.exp(-14 * Delta))

		if States["World/Zoom/Transition"].Value == "Instant" or math.abs(Goal - Factor) < 0.005 then
			Factor = Goal
		end

		-- the lens eases out over about half a second, but the mouse does not: sensitivity is only lowered while the zoom
		-- is on or opening, and is back to normal the moment it is switched off
		local Holding = Goal > 1

		local Camera = workspace.CurrentCamera
		if Factor > 1.001 and Camera then
			Lent = { Camera = Camera, FieldOfView = Camera.FieldOfView }
			Game.ZoomReal = Camera.FieldOfView
			Camera.FieldOfView = math.deg(2 * math.atan(math.tan(math.rad(Camera.FieldOfView) / 2) / Factor))

			-- note the angles for the next frame's mouse turn, unless the game is aiming and scales it itself
			local Current = Game.Classes.Players.get()
			local Character = Current and Current.Character
			local Aiming = Character and (Character.Zooming or (Character.BinocularsEnabled or "") ~= "")

			if Holding and not Aiming then
				local Table, View = GetAngles()
				if Table then
					Noted = { Table, Table.Yaw, Table.Pitch, ZoomedSensitivity(View, Camera.FieldOfView) }
				end
			end
		end
	end)

	Base.OnCleanup(function()
		RunService:UnbindFromRenderStep("Citadelle Zoom Restore")
		RunService:UnbindFromRenderStep("Citadelle Zoom")

		if Lent then
			Lent.Camera.FieldOfView = Lent.FieldOfView
			Lent = nil
		end
		Noted = nil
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
