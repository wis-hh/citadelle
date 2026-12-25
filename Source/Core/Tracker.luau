--@ tracks threads, connections and drawings so they are all released on cleanup
local Tracker = { Threads = {}, Drawings = {}, Connections = {} }

local Base = require("@core/Base")

function Tracker.NewThread(Callback, ...)
	local Thread = task.spawn(Callback, ...)
	table.insert(Tracker.Threads, Thread)
	return Thread
end

function Tracker.Drawing(Type: string, Properties: {})
	local Object = Drawing.new(Type)
	for Property, Value in Properties do
		Object[Property] = Value
	end

	table.insert(Tracker.Drawings, Object)
	return Object
end

function Tracker.Connection(Connection)
	table.insert(Tracker.Connections, Connection)
	return Connection
end

function Tracker.Cleanup()
	for _, Thread in Tracker.Threads do
		if coroutine.status(Thread) ~= "dead" then
			-- a thread that cannot be stopped is an error, and everything after it has to be released all the same
			pcall(task.cancel, Thread)
		end
	end

	for _, Connection in Tracker.Connections do
		pcall(Connection.Disconnect, Connection)
	end

	for _, Draw in Tracker.Drawings do
		pcall(function()
			Draw:Remove()
		end)
	end

	table.clear(Tracker.Threads)
	table.clear(Tracker.Drawings)
	table.clear(Tracker.Connections)
end

Base.OnCleanup(function()
	Tracker.Cleanup()
end)

return Tracker
