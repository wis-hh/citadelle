if not isfolder("Citadelle") then
	makefolder("Citadelle")
end

local Icons = {}

for name, bytes in __ICONS__ do
	local path = `Citadelle/{name}.png`
	writefile(path, bytes)
	Icons[name] = getcustomasset(path)
end

local Interface = require("@shared/Interface")
local Window = Interface.new({
	Title = "Citadelle",
	Script = "Citadelle",
	Build = "Developer",
	Theme = "Slate",
	Logo = Icons.logo,
	TintLogo = true,
})

local Cleanups = {}

local Destroy = Window.Destroy
function Window:Destroy()
	for _, Cleanup in Cleanups do
		pcall(Cleanup)
	end
	table.clear(Cleanups)
	Destroy(self)
end

local Base = {
	Flags = Window.Flags,
	Interface = Interface,
	Window = Window,
	Icons = Icons,

	OnCleanup = function(Callback)
		table.insert(Cleanups, Callback)
	end,
}

function Base.AddSettings()
	Window:Category("Other")
	Window:BuildSettings(Window:Tab({ Name = "Settings", Icon = "gear" }))
end

return Base
