local Base = require("@core/Base")
local Modules = require("./Modules")
local LoadHooks = require("./Hooks")
local Window = Base.Window

-- what the sidebar calls each folder of Interface
local Titles = { Combat = "Aimbot", Visuals = "Visuals", Misc = "Miscellaneous" }

return function(self)
	local Category

	for _, Module in Modules.Interface do
		if Module.Category ~= Category then
			Category = Module.Category
			Window:Category(Titles[Category] or Category)
		end
		-- one menu part that fails must not take the Settings tab, Unload and every feature with it
		local Ok, Error = pcall(Module.Load, self)
		if not Ok then
			warn(`[Citadelle] menu {Module.Category}: {Error}`)
			Base.Notify("Part of the menu failed to load, see the console (F9).", "info")
		end
	end

	Base.AddSettings()

	local HookThread = task.spawn(LoadHooks, self)
	Base.OnCleanup(function()
		task.cancel(HookThread)
	end)

	for _, Module in Modules.Features do
		local Thread = task.spawn(Module.Load, self)
		Base.OnCleanup(function()
			task.cancel(Thread)
		end)
	end
end