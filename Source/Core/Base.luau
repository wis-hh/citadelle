if not isfolder("Citadelle") then
	makefolder("Citadelle")
end

local Icons = {}

for name, bytes in __ICONS__ do
	local path = `Citadelle/{name}.png`
	writefile(path, bytes)
	Icons[name] = getcustomasset(path)
end

local Interface = require("@libraries/Interface")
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

-- Notifications are drawn from a thread of our own. A thread that has run some of the game's code can come back with
-- the game's lower permissions, and those cannot make the notification's interface objects.
do
	local Pending = {}
	local Woken = false
	local Notifier = coroutine.create(function()
		while true do
			Woken = false
			local Entry = table.remove(Pending, 1)

			if Entry then
				pcall(Window.Notify, Window, Entry)
			else
				coroutine.yield()
			end
		end
	end)

	-- Text, or the full options table Window:Notify takes
	function Base.Notify(Text, Icon)
		table.insert(Pending, if type(Text) == "table" then Text else { Text = Text, Icon = Icon or "check" })

		-- woken once until it runs: waking a thread that is already queued is an error, and it empties the queue
		if not Woken and coroutine.status(Notifier) == "suspended" then
			Woken = true
			task.defer(Notifier)
		end
	end
end

function Base.AddSettings()
	Window:Category("Other")
	Window:BuildSettings(Window:Tab({ Name = "Settings", Icon = "gear" }))
end

return Base
