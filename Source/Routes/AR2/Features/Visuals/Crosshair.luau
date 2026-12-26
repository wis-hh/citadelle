local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local Black = Color3.new(0, 0, 0)

-- the same immediate drawing as the player ESP (see Features/Visuals/Players.luau), on a layer above it
local Immediate = require("@core/Immediate")
local PaintLayer = 4

-- where each style puts its rays, in degrees clockwise from straight up
local Rays = {
	Cross = { 0, 90, 180, 270 },
	Star = { 0, 45, 90, 135, 180, 225, 270, 315 },
	Triangle = { 0, 120, 240 },
	Circle = {},
}

return function(self)
	local Bullets = Game.Libraries.Bullets
	local Raycasting = Game.Libraries.Raycasting

	--// Draw queue
	-- Filled in RenderStepped, replayed by the paint callback, the outlines pushed before what they wrap
	local Queue, Count = {}, 0

	local function Push(Kind, A, B, C, D, E, F)
		Count += 1
		local Command = Queue[Count]
		if not Command then
			Command = {}
			Queue[Count] = Command
		end

		Command[1], Command[2], Command[3], Command[4], Command[5], Command[6], Command[7] = Kind, A, B, C, D, E, F
	end

	local Arity = { Line = 5, Circle = 6, FilledCircle = 5 }

	if Immediate then
		local Paint = Immediate.GetPaint(PaintLayer):Connect(function()
			for Index = 1, Count do
				local Command = Queue[Index]
				local Kind = Command[1]
				Immediate[Kind](table.unpack(Command, 2, Arity[Kind] + 1))
			end
		end)

		Base.OnCleanup(function()
			Count = 0
			pcall(function()
				Paint:Disconnect()
			end)
		end)
	else
		warn("[Citadelle] crosshair: this executor cannot draw")
	end

	-- every bullet that lands tells the crosshair whether it hit someone
	local HitTime = -math.huge

	Tracker.Connection(Bullets.LocalHit:Connect(function(Part)
		if Raycasting:IsHitCharacter(Part) or Raycasting:IsHitZombie(Part) then
			HitTime = os.clock()
		end
	end))

	local Angle = 0
	local Kick = 0
	local Spread = 0

	-- the gun's own spread as a size on the screen: the cone's angle, scaled by how big the screen is at that field of view
	local function GunSpread(Camera)
		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local View = Game.Libraries.Cameras:GetCamera("Character")

		if not Character or not View then
			return 0
		end

		local Radians = Bullets:GetSpreadAngle(Character, View)
		local Half = math.tan(math.rad(Camera.FieldOfView) / 2)

		return math.tan(Radians) / Half * (Camera.ViewportSize.Y / 2)
	end

	Tracker.Connection(RunService.RenderStepped:Connect(function(Delta)
		local Toggle = States["Visuals/Crosshair/Enabled"]

		-- the queue is rebuilt from nothing every frame
		Count = 0

		local Camera = workspace.CurrentCamera
		-- the hit marker is drawn with or without a crosshair
		local Drawn = Toggle.Value
		if not (Drawn or States["Visuals/Crosshair/HitMarker"].Value) or not Camera then
			return
		end

		-- on its own the marker only has something to draw for a moment after a hit
		local Now = os.clock()
		if not Drawn and Now - HitTime >= math.max(States["Visuals/Crosshair/HitTime"].Value, 0.05) then
			Kick, Spread = 0, 0
			return
		end

		local Length = States["Visuals/Crosshair/Length"].Value
		local Thickness = States["Visuals/Crosshair/Thickness"].Value
		local Style = States["Visuals/Crosshair/Style"].Value
		local Outlined = States["Visuals/Crosshair/Outline"].Value
		local Gap = States["Visuals/Crosshair/Gap"].Value

		local Center = if States["Visuals/Crosshair/Position"].Value == "Mouse"
			then UserInputService:GetMouseLocation()
			else Camera.ViewportSize / 2

		--// Dynamic gap
		local Smooth = 1 - math.exp(-Delta * 14)

		local SpreadNow = 0
		if Drawn and States["Visuals/Crosshair/Spread"].Value then
			local Ok, Value = pcall(GunSpread, Camera)
			SpreadNow = if Ok and type(Value) == "number" then Value else 0
		end
		Spread += (SpreadNow - Spread) * Smooth

		-- holding the fire button with a gun out
		local Firing = false
		if States["Visuals/Crosshair/Kick"].Value or States["Visuals/Crosshair/Rotation"].Value == "On Shoot" then
			local Current = Game.Classes.Players.get()
			local Equipped = Current and Current.Character and Current.Character.EquippedItem
			Firing = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) and Equipped ~= nil and Equipped.Type == "Firearm"
		end
		Kick = if Firing then 1 else math.max(Kick - Delta * 5, 0)

		local KickGap = if States["Visuals/Crosshair/Kick"].Value then Kick * 5 else 0
		local Breath = if States["Visuals/Crosshair/Pulse"].Value then math.sin(Now * 5) * 2.5 else 0

		Gap = math.max(Gap + Spread + KickGap + Breath, 0)

		--// Rotation
		local Mode = States["Visuals/Crosshair/Rotation"].Value
		local Speed = States["Visuals/Crosshair/Speed"].Value

		if Mode == "Constant" then
			Angle = (Angle + Speed * Delta) % 360
		elseif Mode == "On Shoot" then
			Angle = (Angle + Speed * Delta * Kick) % 360
		elseif Mode == "Swing" then
			Angle = math.sin(Now * 2) * Speed / 6
		else
			Angle = 0
		end

		--// Color
		local Color = Toggle.Color.Value
		local Opacity = 1 - Toggle.Color.Alpha

		if States["Visuals/Crosshair/Rainbow"].Value then
			Color = Color3.fromHSV((Now * 0.25) % 1, 1, 1)
		end

		local Marker = States["Visuals/Crosshair/HitMarker"]
		local Duration = math.max(States["Visuals/Crosshair/HitTime"].Value, 0.05)
		local Age = (Now - HitTime) / Duration

		if Marker.Value and States["Visuals/Crosshair/Flash"].Value and Age < 1 then
			Color = Marker.Color.Value:Lerp(Color, math.clamp(Age, 0, 1))
		end

		if Drawn then
			--// Rays
			local Set = Rays[Style] or Rays.Cross
			local Outlines = {}
			local Colored = {}

			for _, Degrees in Set do
				if Style == "Cross" and Degrees == 0 and States["Visuals/Crosshair/TStyle"].Value then
					continue
				end

				local Radians = math.rad(Degrees + Angle)
				local Direction = Vector2.new(math.sin(Radians), -math.cos(Radians))
				local From, To = Center + Direction * Gap, Center + Direction * (Gap + Length)

				table.insert(Colored, { From, To })
				-- a little longer at both ends so the border wraps the tips too
				table.insert(Outlines, { From - Direction, To + Direction })
			end

			-- the dark border first, under the colored lines
			if Outlined then
				for _, Pair in Outlines do
					Push("Line", Pair[1], Pair[2], Black, Opacity * 0.8, Thickness + 2)
				end
			end

			for _, Pair in Colored do
				Push("Line", Pair[1], Pair[2], Color, Opacity, Thickness)
			end

			--// Ring
			if Style == "Circle" then
				local Radius = Gap + Length / 2

				if Outlined then
					Push("Circle", Center, Radius, Black, Opacity * 0.8, 48, Thickness + 2)
				end
				Push("Circle", Center, Radius, Color, Opacity, 48, Thickness)
			end

			--// Dot
			if States["Visuals/Crosshair/Dot"].Value then
				if Outlined then
					Push("FilledCircle", Center, Thickness + 1, Black, Opacity * 0.8, 16)
				end
				Push("FilledCircle", Center, Thickness, Color, Opacity, 16)
			end
		end

		--// Hit marker: four diagonal marks that snap outward, shorten and fade
		if Marker.Value and Age < 1 then
			local Life = math.clamp(Age, 0, 1)
			local Fade = 1 - Life * Life
			local Out = Gap + 4 + (1 - (1 - Life) ^ 3) * 9
			local Reach = 10 - Life * 4
			local Color = Marker.Color.Value

			-- the glow under all four, then the dark edges, then the marks
			for Pass = 1, 3 do
				local Under, Share, Wide = Color, 0.25, Thickness + 4
				if Pass == 2 then
					Under, Share, Wide = Black, 0.85, Thickness + 2
				elseif Pass == 3 then
					Under, Share, Wide = Color, 1, Thickness
				end

				for Index = 1, 4 do
					local Radians = math.rad(45 + (Index - 1) * 90)
					local Direction = Vector2.new(math.sin(Radians), -math.cos(Radians))

					Push("Line", Center + Direction * Out, Center + Direction * (Out + Reach), Under, Fade * Share, Wide)
				end
			end
		end
	end))
end
