--[[
	What this executor can do, found out once when the script starts by trying each thing on functions and objects of
	our own. A function that exists but does not work counts as missing.

	Menu elements name what they need (Needs = "Hooks", or { "Hooks", "Upvalues" }) and are not shown without it (see
	Libraries/Interface.luau), and the code behind them leaves alone what it cannot do.
]]

local function Try(Test): boolean
	local Ok, Result = pcall(Test)
	return Ok and Result == true
end

local Support = {}

-- replacing a function of the game, and putting it back
Support.Hooks = Try(function()
	local function Target()
		return 1
	end

	local Original = hookfunction(Target, function()
		return 2
	end)

	-- through pcall, so the compiler cannot put the function's body here in place of the call
	local _, Hooked = pcall(Target)

	if typeof(restorefunction) == "function" then
		restorefunction(Target)
	else
		hookfunction(Target, Original)
	end

	return Hooked == 2 and type(Original) == "function"
end)

-- reading and writing what a function of the game holds on to
Support.Upvalues = Try(function()
	local Held = { 1 }
	local function Read()
		return Held[1]
	end

	if debug.getupvalue(Read, 1) ~= Held or debug.getupvalues(Read)[1] ~= Held or type(debug.getinfo(Read)) ~= "table" then
		return false
	end

	debug.setupvalue(Read, 1, { 2 })

	local _, Value = pcall(Read)
	return Value == 2
end)

-- writing to the game's frozen tables
Support.Readonly = Try(function()
	local Table = table.freeze({})
	setreadonly(Table, false)
	Table[1] = true
	return Table[1] == true
end)

-- the game's loaded modules
Support.Modules = Try(function()
	return type(getloadedmodules) == "function"
end)

Support.Immediate = Try(function()
	return type(DrawingImmediate.GetPaint) == "function"
end)

Support.Drawing = Try(function()
	Drawing.new("Line"):Remove()
	return true
end)

-- anything drawn through Core/Immediate.luau: without immediate drawing it is done with kept drawing objects
Support.Draws = Support.Immediate or Support.Drawing

Support.Files = Try(function()
	return type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
		and type(isfolder) == "function" and type(makefolder) == "function"
end)

-- pictures of our own (the logo and the tracer textures)
Support.Assets = Support.Files and Try(function()
	return type(getcustomasset) == "function"
end)

-- debug.getupvalues, or nothing where the executor has none: looking for something in it then just finds nothing
function Support.GetUpvalues(Function)
	return if Support.Upvalues then debug.getupvalues(Function) else {}
end

return Support
