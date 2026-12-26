local Base = require("@core/Base")
local Support = require("@core/Support")
local Hooks = { Live = {} }
Hooks.__index = Hooks

function Hooks.new(function_to_hook, hook)
	assert(typeof(function_to_hook) == "function", "function_to_hook must be a function.")
	assert(typeof(hook) == "function", "hook must be a function.")

	local self = setmetatable({
		Function = function_to_hook,
		Hook = hook,
		Reference = nil,
	}, Hooks)

	-- without hookfunction nothing is replaced, and the game's function is the only one there is
	if not Support.Hooks then
		self.Reference = function_to_hook
		return self
	end

	self:Enable()
	return self
end

function Hooks:IsActive()
	return Hooks.Live[self.Function] == self
end

function Hooks:Enable()
	if self:IsActive() or not Support.Hooks then
		return
	end

	if typeof(isfunctionhooked) == "function" and isfunctionhooked(self.Function) then
		restorefunction(self.Function)
	end

	self.Reference = hookfunction(self.Function, self.Hook)
	Hooks.Live[self.Function] = self
end

function Hooks:Disable()
	if not self:IsActive() then
		return
	end

	Hooks.Live[self.Function] = nil

	if typeof(restorefunction) == "function" then
		restorefunction(self.Function)
	else
		hookfunction(self.Function, self.Reference)
	end
end

function Hooks.Cleanup()
	local active = {}
	for _, hook in pairs(Hooks.Live) do
		table.insert(active, hook)
	end

	local restored, failed = 0, {}
	for _, hook in ipairs(active) do
		local ok, err = pcall(hook.Disable, hook)
		if ok then
			restored += 1
		else
			table.insert(failed, string.format("%s: %s", tostring(hook.Function), tostring(err)))
		end
	end

	if #failed > 0 then
		warn(string.format("Hooks.Cleanup: %d hook(s) failed to restore:\n%s", #failed, table.concat(failed, "\n")))
	end

	return restored, failed
end

--@ finds the index of an upvalue that is a function with the given name
function Hooks.FetchUpvalue(func, name)
	if not Support.Upvalues then
		return nil
	end

	for Index, Value in debug.getupvalues(func) do
		if typeof(Value) == "function" and debug.getinfo(Value).name == name then
			return Index
		end
	end

	return nil
end

Base.OnCleanup(function()
	Hooks.Cleanup()
end)

return Hooks
