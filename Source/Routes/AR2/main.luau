local Base = require("@routes/Base")
local Modules = require("./Modules")
local Window = Base.Window

return function(self)
	local Category

	for _, Module in Modules.Interface do
		if Module.Category ~= Category then
			Category = Module.Category
			Window:Category(Category)
		end
		Module.Load(self)
	end

	Base.AddSettings()

	for _, Module in Modules.Features do
		local Thread = task.spawn(Module.Load, self)
		Base.OnCleanup(function()
			task.cancel(Thread)
		end)
	end
end