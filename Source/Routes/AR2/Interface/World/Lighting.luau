local Base = require("@core/Base")

return function(self)
	local Tab = Base.Window:Tab({
		Name = "Lighting",
		Icon = "globe",
	})

	local Sky = Tab:Section({ Name = "Environment", Side = 1 })
	Sky:Toggle({ Name = "Fullbright", Default = false, Description = "Removes darkness from the world.", Flag = "World/Fullbright" })
	Sky:Toggle({ Name = "No Fog", Default = false, Description = "Clears the atmosphere haze and distance fog.", Flag = "World/NoFog" })
	Sky:Toggle({ Name = "No Shadows", Default = false, Flag = "World/NoShadows" })
	Sky:Toggle({ Name = "No Clouds", Default = false, Flag = "World/NoClouds" })
	local Time = Sky:Toggle({ Name = "Custom Time", Default = false, Description = "Lights the world as it would be at this hour.", Flag = "World/CustomTime" })
	Sky:Slider({ Name = "Time of Day", Min = 0, Max = 24, Default = 12, Decimals = 1, Suffix = "h", Flag = "World/TimeOfDay", DependsOn = Time })

	local Camera = Tab:Section({ Name = "Camera", Side = 2 })
	local Fov = Camera:Toggle({ Name = "Field of View", Default = false, Description = "Replaces the game's FoV setting, aiming still zooms from it.", Flag = "World/FOV/Enabled" })
	Camera:Slider({ Name = "Amount", Min = 60, Max = 120, Default = 90, Flag = "World/FOV/Amount", DependsOn = Fov })
	Camera:Toggle({ Name = "No Camera Shake", Default = false, Description = "Removes the flinch from nearby shots and the jump and landing bob.", Flag = "World/NoShake" })

	local Tone = Tab:Section({ Name = "Color", Side = 1 })
	Tone:Toggle({ Name = "Sky Tint", Default = false, Color = Color3.fromRGB(120, 170, 255), Description = "Tints the sky and haze. Needs fog, so it does nothing with No Fog.", Flag = "World/SkyColor" })
	Tone:Slider({ Name = "Saturation", Min = -1, Max = 1, Default = 0, Decimals = 2, Flag = "World/Saturation" })

	local Effects = Tab:Section({ Name = "Effects", Side = 1 })
	Effects:Toggle({ Name = "No Blur", Default = false, Description = "Removes the damage, menu and radial menu blur.", Flag = "World/NoBlur" })
	Effects:Toggle({ Name = "No Bloom", Default = false, Flag = "World/NoBloom" })
	Effects:Toggle({ Name = "No Sun Rays", Default = false, Flag = "World/NoSunRays" })

	local Terrain = Tab:Section({ Name = "Water", Side = 2 })
	Terrain:Toggle({ Name = "No Water Distortion", Default = false, Description = "Removes the blur and tint when your camera is under water.", Flag = "World/NoWater" })
end
