--!nocheck
--[[
	Blossom UI Library (single file)

	local Blossom = loadstring(readfile("Blossom.luau"))()      -- executor
	local Blossom = require(path.to.Blossom)                    -- Studio

	local Window = Blossom.new({ Title = "Blossom", Script = "blossom.lua", Build = "operation one" })
	Window:Category("Combat")
	local Rage = Window:Tab({ Name = "Rage", Icon = "target" })
	local Main = Rage:Section({ Name = "Main", Icon = "robot", Side = 1 })
	Main:Toggle({ Name = "Enabled", Default = true, Keybind = Enum.KeyCode.C, Callback = print })

	Elements: Toggle, Slider, RangeSlider, Number, Dropdown, Colorpicker, Keybind, Button,
	          Textbox, Label, Divider, Listbox.
	Toggle and Label also accept Keybind = and Color = for inline controls.
	Every toggle can have a key: right-click its row. The chip shows once a key is set (NoBind = true
	leaves a toggle without one). Binding a key that is already in use asks first.
	Instant (on by default, also a toggle on the settings page) opens and closes things without a
	fade and drags them without smoothing, which is much lighter on a big menu.
	Warning = true (or a string) marks an element as risky: a badge by its name, the reason on hover,
	and on a toggle an amber switch while it is on. The first one turned on also says so once.
	Every element returns an object with .Value and :Set(value, silent).

	Options for Blossom.new: Title, Script, Build, Theme, MenuKey, Font (a font family string),
	Logo (a built-in icon name, "rbxassetid://123" or 123), TintLogo (colour an image logo with the accent),
	Size and MinSize (Vector2), Resizable (default true). Window:SetSize(width, height) resizes from code.
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local INTER = "rbxassetid://12187365364"
local Vec2, Dim2 = Vector2.new, UDim2.new
local Offset = UDim2.fromOffset
local RGB = Color3.fromRGB
local floor, round = math.floor, math.round
local FULL = 99

-- Spacing rule: Pad around every surface, Gap between stacked items. Sizes are even so centring stays on whole pixels.
local Metrics = {
	Pad = 10, Gap = 6, SectionGap = 10,
	Radius = 3, SmallRadius = 2, CardRadius = 4, PillRadius = 5, PopupRadius = 5, FloatRadius = 6, WindowRadius = 6,
	WindowW = 586, WindowH = 466, MinWindowW = 520, MinWindowH = 380, SidebarW = 141, ContentX = 142, ColumnW = 207,
	TabW = 121, TabH = 28, TabPitch = 32, CategoryToTab = 25, TabToCategory = 25, FirstCategory = 56, SearchH = 28,
	Row = 16, HeaderH = 24, HeaderDescH = 40,
	DividerH = 9, SliderH = 33, DropdownH = 47, InputH = 26, ButtonH = 28, ListRowH = 24,
	ToggleW = 28, ToggleH = 16, ToggleKnob = 10, Knob = 11, PickerKnob = 8, TrackH = 9, TrackY = 24, TrackInset = 5,
	ChipH = 16, ValueChipH = 17, Swatch = 14, ChipGap = 2,
}

local Themes = {
	Blossom = {
		Background = RGB(42, 44, 52), Tab = RGB(48, 50, 58), Outline = RGB(65, 68, 80), Inline = RGB(56, 58, 68),
		Text = RGB(232, 234, 245), InactiveText = RGB(126, 130, 148), Accent = RGB(113, 159, 226), Element = RGB(54, 57, 68),
		Gradient = RGB(172, 187, 209), Shadow = RGB(0, 0, 0), HoveredElement = RGB(72, 77, 90),
	},
	Afterglow = {
		Background = RGB(34, 28, 25), Tab = RGB(30, 23, 20), Outline = RGB(60, 46, 38), Inline = RGB(42, 33, 29),
		Text = RGB(240, 232, 226), InactiveText = RGB(140, 122, 110), Accent = RGB(255, 145, 60), Element = RGB(49, 34, 27),
		Gradient = RGB(172, 167, 163), Shadow = RGB(0, 0, 0), HoveredElement = RGB(70, 51, 42),
	},
	Frostbite = {
		Background = RGB(22, 30, 38), Tab = RGB(16, 25, 32), Outline = RGB(42, 58, 72), Inline = RGB(27, 38, 47),
		Text = RGB(228, 240, 248), InactiveText = RGB(114, 136, 152), Accent = RGB(86, 219, 255), Element = RGB(28, 39, 52),
		Gradient = RGB(164, 172, 178), Shadow = RGB(0, 0, 0), HoveredElement = RGB(44, 60, 74),
	},
	Volt = {
		Background = RGB(24, 24, 20), Tab = RGB(18, 18, 14), Outline = RGB(54, 54, 40), Inline = RGB(32, 32, 26),
		Text = RGB(242, 242, 226), InactiveText = RGB(134, 134, 112), Accent = RGB(255, 250, 76), Element = RGB(32, 32, 26),
		Gradient = RGB(170, 170, 158), Shadow = RGB(0, 0, 0), HoveredElement = RGB(58, 58, 44),
	},
	Obsidian = {
		Background = RGB(16, 16, 18), Tab = RGB(12, 11, 14), Outline = RGB(44, 42, 52), Inline = RGB(24, 24, 29),
		Text = RGB(234, 232, 244), InactiveText = RGB(118, 114, 134), Accent = RGB(159, 109, 255), Element = RGB(24, 23, 31),
		Gradient = RGB(166, 164, 175), Shadow = RGB(0, 0, 0), HoveredElement = RGB(236, 240, 248),
	},
	["Sakura Drift"] = {
		Background = RGB(38, 28, 34), Tab = RGB(32, 23, 29), Outline = RGB(70, 50, 62), Inline = RGB(48, 35, 43),
		Text = RGB(248, 234, 242), InactiveText = RGB(150, 122, 138), Accent = RGB(255, 155, 205), Element = RGB(44, 46, 48),
		Gradient = RGB(176, 166, 172), Shadow = RGB(0, 0, 0), HoveredElement = RGB(77, 53, 67),
	},
	["Neon Mirage"] = {
		Background = RGB(22, 16, 34), Tab = RGB(17, 12, 28), Outline = RGB(54, 40, 82), Inline = RGB(32, 23, 48),
		Text = RGB(238, 232, 252), InactiveText = RGB(128, 114, 160), Accent = RGB(255, 86, 255), Element = RGB(30, 21, 46),
		Gradient = RGB(144, 163, 182), Shadow = RGB(0, 0, 0), HoveredElement = RGB(56, 39, 84),
	},
	["Copper Dust"] = {
		Background = RGB(39, 30, 25), Tab = RGB(34, 25, 20), Outline = RGB(72, 54, 42), Inline = RGB(49, 36, 28),
		Text = RGB(244, 232, 220), InactiveText = RGB(148, 124, 104), Accent = RGB(243, 152, 86), Element = RGB(51, 34, 22),
		Gradient = RGB(173, 164, 155), Shadow = RGB(0, 0, 0), HoveredElement = RGB(77, 56, 42),
	},
	Abyss = {
		Background = RGB(12, 20, 28), Tab = RGB(8, 15, 22), Outline = RGB(30, 48, 62), Inline = RGB(18, 30, 40),
		Text = RGB(222, 236, 246), InactiveText = RGB(100, 128, 148), Accent = RGB(52, 176, 238), Element = RGB(16, 28, 38),
		Gradient = RGB(158, 169, 176), Shadow = RGB(0, 0, 0), HoveredElement = RGB(32, 51, 67),
	},
	Porcelain = {
		Background = RGB(250, 248, 244), Tab = RGB(236, 234, 230), Outline = RGB(214, 212, 208), Inline = RGB(255, 255, 255),
		Text = RGB(44, 46, 54), InactiveText = RGB(140, 142, 150), Accent = RGB(133, 176, 255), Element = RGB(255, 255, 255),
		Gradient = RGB(214, 218, 226), Shadow = RGB(120, 120, 120), HoveredElement = RGB(255, 255, 255),
	},
	Graphite = {
		Background = RGB(32, 30, 30), Tab = RGB(40, 40, 40), Outline = RGB(58, 60, 62), Inline = RGB(42, 45, 46),
		Text = RGB(236, 236, 250), InactiveText = RGB(128, 128, 134), Accent = RGB(105, 159, 237), Element = RGB(44, 46, 46),
		Gradient = RGB(190, 190, 190), Shadow = RGB(0, 0, 0), HoveredElement = RGB(67, 70, 72),
	},
	Evergreen = {
		Background = RGB(22, 32, 27), Tab = RGB(17, 26, 21), Outline = RGB(44, 64, 53), Inline = RGB(29, 42, 35),
		Text = RGB(228, 242, 234), InactiveText = RGB(112, 138, 124), Accent = RGB(92, 214, 142), Element = RGB(28, 41, 34),
		Gradient = RGB(162, 174, 167), Shadow = RGB(0, 0, 0), HoveredElement = RGB(46, 68, 56),
	},
	Crimson = {
		Background = RGB(30, 20, 22), Tab = RGB(24, 15, 17), Outline = RGB(64, 40, 44), Inline = RGB(40, 27, 30),
		Text = RGB(246, 232, 234), InactiveText = RGB(146, 116, 122), Accent = RGB(240, 74, 92), Element = RGB(40, 26, 29),
		Gradient = RGB(174, 162, 164), Shadow = RGB(0, 0, 0), HoveredElement = RGB(70, 44, 49),
	},
	["Lavender Haze"] = {
		Background = RGB(36, 33, 48), Tab = RGB(30, 27, 41), Outline = RGB(64, 58, 84), Inline = RGB(45, 41, 60),
		Text = RGB(240, 236, 252), InactiveText = RGB(138, 130, 164), Accent = RGB(180, 152, 255), Element = RGB(44, 40, 59),
		Gradient = RGB(170, 166, 182), Shadow = RGB(0, 0, 0), HoveredElement = RGB(68, 61, 90),
	},
	Lagoon = {
		Background = RGB(18, 32, 34), Tab = RGB(13, 26, 28), Outline = RGB(36, 64, 66), Inline = RGB(24, 42, 44),
		Text = RGB(224, 244, 242), InactiveText = RGB(104, 140, 140), Accent = RGB(46, 214, 190), Element = RGB(23, 41, 43),
		Gradient = RGB(160, 174, 172), Shadow = RGB(0, 0, 0), HoveredElement = RGB(38, 68, 70),
	},
	Twilight = {
		Background = RGB(24, 26, 44), Tab = RGB(19, 20, 36), Outline = RGB(48, 52, 86), Inline = RGB(32, 34, 58),
		Text = RGB(232, 234, 252), InactiveText = RGB(120, 124, 166), Accent = RGB(122, 140, 255), Element = RGB(31, 33, 56),
		Gradient = RGB(164, 166, 184), Shadow = RGB(0, 0, 0), HoveredElement = RGB(50, 54, 92),
	},
	Honey = {
		Background = RGB(28, 24, 18), Tab = RGB(22, 19, 13), Outline = RGB(60, 51, 36), Inline = RGB(37, 32, 24),
		Text = RGB(246, 240, 226), InactiveText = RGB(146, 134, 110), Accent = RGB(240, 182, 64), Element = RGB(36, 31, 23),
		Gradient = RGB(176, 170, 158), Shadow = RGB(0, 0, 0), HoveredElement = RGB(64, 54, 38),
	},
	Matcha = {
		Background = RGB(32, 34, 26), Tab = RGB(26, 28, 20), Outline = RGB(60, 64, 46), Inline = RGB(41, 44, 33),
		Text = RGB(238, 242, 226), InactiveText = RGB(134, 140, 112), Accent = RGB(172, 212, 98), Element = RGB(40, 43, 32),
		Gradient = RGB(170, 174, 160), Shadow = RGB(0, 0, 0), HoveredElement = RGB(64, 68, 49),
	},
	Slate = {
		Background = RGB(28, 29, 31), Tab = RGB(22, 23, 25), Outline = RGB(52, 54, 58), Inline = RGB(36, 37, 40),
		Text = RGB(236, 237, 240), InactiveText = RGB(128, 130, 136), Accent = RGB(132, 142, 160), Element = RGB(35, 36, 39),
		Gradient = RGB(180, 180, 184), Shadow = RGB(0, 0, 0), HoveredElement = RGB(58, 60, 64),
	},
	Glacier = {
		Background = RGB(240, 244, 248), Tab = RGB(226, 232, 239), Outline = RGB(204, 212, 222), Inline = RGB(250, 252, 255),
		Text = RGB(34, 42, 54), InactiveText = RGB(128, 138, 152), Accent = RGB(62, 138, 232), Element = RGB(250, 252, 255),
		Gradient = RGB(208, 216, 228), Shadow = RGB(110, 120, 135), HoveredElement = RGB(255, 255, 255),
	},
	Sandstone = {
		Background = RGB(246, 240, 230), Tab = RGB(234, 226, 213), Outline = RGB(214, 203, 186), Inline = RGB(252, 248, 241),
		Text = RGB(58, 46, 36), InactiveText = RGB(148, 132, 116), Accent = RGB(212, 120, 62), Element = RGB(252, 248, 241),
		Gradient = RGB(222, 212, 198), Shadow = RGB(130, 115, 100), HoveredElement = RGB(255, 252, 246),
	},
}
local ThemeOrder = {
	"Blossom", "Afterglow", "Frostbite", "Volt", "Obsidian", "Sakura Drift", "Neon Mirage", "Copper Dust", "Abyss", "Porcelain", "Graphite",
	"Evergreen", "Crimson", "Lavender Haze", "Lagoon", "Twilight", "Honey", "Matcha", "Slate", "Glacier", "Sandstone",
}
local ThemeKeys = {
	{ "Background", "Background" }, { "Tab", "Tab" }, { "Outline", "Outline" }, { "Inline", "Inline" },
	{ "Text", "Text" }, { "Inactive Text", "InactiveText" }, { "Accent", "Accent" }, { "Element", "Element" },
	{ "Gradient", "Gradient" }, { "Shadow", "Shadow" }, { "Hovered Element", "HoveredElement" },
}
local Casings = { "Normal", "Lower Case", "Upper Case", "Bold Case" }
local Fonts = {
	Inter = INTER,
	["Builder Sans"] = "rbxasset://fonts/families/BuilderSans.json",
	Roboto = "rbxasset://fonts/families/Roboto.json",
	Montserrat = "rbxasset://fonts/families/Montserrat.json",
	["Source Sans Pro"] = "rbxasset://fonts/families/SourceSansPro.json",
	Ubuntu = "rbxasset://fonts/families/Ubuntu.json",
	Nunito = "rbxasset://fonts/families/Nunito.json",
	Arimo = "rbxasset://fonts/families/Arimo.json",
}
local FontOrder = { "Inter", "Builder Sans", "Roboto", "Montserrat", "Source Sans Pro", "Ubuntu", "Nunito", "Arimo" }
local WeightOrder = { "Regular", "Medium", "SemiBold", "Bold" }

local Current = table.clone(Themes.Blossom)
local Casing = "Normal"
local FontFamily = INTER
local BodyWeight = Enum.FontWeight.SemiBold

-------------------------------------------------------------------------------
-- Animator: one render-step loop driving springs. Retargeting keeps velocity,
-- so interrupted motion stays continuous, and it costs far less than TweenService.
-------------------------------------------------------------------------------

local Presets = {
	Fast = { W = 42, Z = 1 },      -- hover and colour feedback
	Knob = { W = 44, Z = 0.86 },   -- toggles and slider knobs
	Follow = { W = 34, Z = 1 },    -- things attached to the pointer
	Smooth = { W = 26, Z = 1 },    -- layout and popups
	Soft = { W = 19, Z = 1 },      -- page transitions, theme morphs
	Settle = { W = 24, Z = 0.8 },  -- small overshoot for reflow
}

local Active, Tracks, Jobs = {}, {}, {}
local EPS = { number = 0.0015, Color3 = 0.003, UDim2 = 0.4, Vector2 = 0.4 }

local function encode(v)
	local kind = typeof(v)
	if kind == "number" then return { v } end
	if kind == "Color3" then return { v.R, v.G, v.B } end
	if kind == "UDim2" then return { v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset } end
	if kind == "Vector2" then return { v.X, v.Y } end
	error("cannot animate " .. kind)
end

local function decode(kind, x)
	if kind == "number" then return x[1] end
	if kind == "Color3" then return Color3.new(math.clamp(x[1], 0, 1), math.clamp(x[2], 0, 1), math.clamp(x[3], 0, 1)) end
	if kind == "UDim2" then return Dim2(x[1], round(x[2]), x[3], round(x[4])) end
	return Vec2(round(x[1]), round(x[2]))
end

local function untrack(entry)
	entry.Dead = true
	local map = Tracks[entry.Target]
	if map and map[entry.Prop] == entry then
		map[entry.Prop] = nil
		if next(map) == nil then Tracks[entry.Target] = nil end
	end
end

local function animate(target, prop, goal, preset, opts)
	local map = Tracks[target]
	local entry = map and map[prop]
	if not entry then
		local now = target[prop]
		if now == goal and not opts then return end -- already there and still: loading a config asks this of every slider
		if not map then map = {}; Tracks[target] = map end
		local from = encode(now)
		local vel = {}
		for i = 1, #from do vel[i] = 0 end
		entry = { Target = target, Prop = prop, Kind = typeof(goal), X = from, V = vel }
		map[prop] = entry
		table.insert(Active, entry)
	end
	entry.G, entry.Goal = encode(goal), goal
	entry.P = Presets[preset or "Smooth"]
	entry.Done = opts and opts.Done or nil
	entry.Step = opts and opts.Step or nil
end

local function snap(target, prop, value)
	local map = Tracks[target]
	local entry = map and map[prop]
	if entry then untrack(entry) end
	target[prop] = value
end

local function place(target, prop, value, animated, preset)
	if animated then animate(target, prop, value, preset) else snap(target, prop, value) end
end

-- Spring step coefficients for one preset and frame time, written into the preset's own array.
-- They depend only on dt, so they're reused across entries and across frames with the same dt.
local function coefficients(preset, dt)
	local c = preset.C
	if c and preset.Dt == dt then return c end
	if not c then
		c = {}
		preset.C = c
	end
	preset.Dt = dt
	local w, z = preset.W, preset.Z
	if z >= 1 then
		local k = math.exp(-w * dt)
		c[1], c[2], c[3], c[4] = k * (1 + w * dt), k * dt, -k * w * w * dt, k * (1 - w * dt)
	else
		local wd = w * math.sqrt(1 - z * z)
		local k, co, si = math.exp(-z * w * dt), math.cos(wd * dt), math.sin(wd * dt)
		c[1], c[2], c[3], c[4] = k * (co + z * w * si / wd), k * si / wd, -k * w * w * si / wd, k * (co - z * w * si / wd)
	end
	return c
end

local function stepAnimator(dt)
	dt = math.min(dt, 1 / 20)
	local i = 1
	while i <= #Active do
		local e = Active[i]
		if e.Dead then
			Active[i] = Active[#Active]
			Active[#Active] = nil
		else
			local c = coefficients(e.P, dt)
			local x, v, g = e.X, e.V, e.G
			local eps, settled = EPS[e.Kind], true
			local velEps = eps * e.P.W
			for n = 1, #x do
				local d = x[n] - g[n]
				local nv = c[3] * d + c[4] * v[n]
				local nd = c[1] * d + c[2] * v[n]
				x[n], v[n] = g[n] + nd, nv
				local channelEps = (e.Kind == "UDim2" and n % 2 == 1) and 0.0005 or eps
				if math.abs(nd) > channelEps or math.abs(nv) > velEps then settled = false end
			end
			if settled then
				e.Target[e.Prop] = e.Goal
				if e.Step then e.Step(e.Goal) end
				local done = e.Done
				untrack(e)
				Active[i] = Active[#Active]
				Active[#Active] = nil
				if done then task.spawn(done) end
			else
				local value = decode(e.Kind, x)
				if value ~= e.Last then
					e.Last = value
					e.Target[e.Prop] = value
					if e.Step then e.Step(value) end
				end
				i += 1
			end
		end
	end
end

local FrameConnection
local sweepHover
local LoopTime, LoopFrames = 0, 0 -- time spent in the frame loop, read by Blossom.Stats
-- Frame times split by what the user is doing, so a drop can be pinned on Blossom's dragging or on
-- something else that runs while the left button is held. Each entry: { frame time, Blossom time, frames }.
local FrameSplit = { Idle = { 0, 0, 0 }, Held = { 0, 0, 0 }, Drag = { 0, 0, 0 } }
-- How many drags are running (window, section, slider, picker...). Read with Window:IsDragging().
local DragDepth = 0
-- No fades and no smoothing while dragging. Set with Window:SetInstant.
local Instant = true
local StatsWanted = false -- set by the first Blossom.Stats call
local JobBuffer = {}
local function ensureLoop()
	if FrameConnection then return end
	FrameConnection = RunService.RenderStepped:Connect(function(dt)
		local started = os.clock()
		stepAnimator(dt)
		-- Adding a key to a table while iterating it is undefined, and jobs often start other jobs
		-- (a drag that opens something, a callback that notifies). New jobs start next frame.
		table.clear(JobBuffer)
		for job in Jobs do table.insert(JobBuffer, job) end
		for _, job in JobBuffer do
			if Jobs[job] then job(dt) end
		end
		sweepHover()
		local spent = os.clock() - started
		LoopTime += spent
		LoopFrames += 1
		-- the split is only kept while Blossom.Stats is being read: it costs a protected call into the engine per frame
		if StatsWanted then
			local bucket = FrameSplit.Idle
			if DragDepth > 0 then
				bucket = FrameSplit.Drag
			elseif select(2, pcall(UserInputService.IsMouseButtonPressed, UserInputService, Enum.UserInputType.MouseButton1)) == true then
				bucket = FrameSplit.Held
			end
			bucket[1] += dt
			bucket[2] += spent
			bucket[3] += 1
		end
	end)
end

-------------------------------------------------------------------------------
-- Theme, casing and font registries
-------------------------------------------------------------------------------

local Bound, ByKey, Dynamic, Cased, NoFade, Watched = {}, {}, {}, {}, {}, {}

local function resolve(source)
	if type(source) == "function" then return source() end
	return Current[source]
end

local function forget(inst)
	local bindings = Bound[inst]
	if bindings then
		for prop, source in bindings do
			if type(source) == "string" then
				local set = ByKey[source]
				if set then set[inst] = nil end
			end
		end
	end
	-- Animations on a destroyed object would otherwise keep writing to it until they settle.
	local map = Tracks[inst]
	if map then
		for _, entry in map do entry.Dead = true end
	end
	Bound[inst], Dynamic[inst], Cased[inst], Tracks[inst], NoFade[inst], Watched[inst] = nil, nil, nil, nil, nil, nil
end

-- Every registry entry is dropped when its object is destroyed; one listener per object.
local function watch(inst)
	if Watched[inst] then return end
	Watched[inst] = true
	inst.Destroying:Once(function() forget(inst) end)
end

local function bind(inst, prop, source)
	local bindings = Bound[inst]
	if not bindings then
		bindings = {}
		Bound[inst] = bindings
		watch(inst)
	end
	bindings[prop] = source
	if type(source) == "string" then
		local set = ByKey[source]
		if not set then set = {}; ByKey[source] = set end
		set[inst] = prop
	else
		Dynamic[inst] = true
	end
	inst[prop] = resolve(source)
end

local function refresh(inst, preset)
	local bindings = Bound[inst]
	if not bindings then return end
	local tracks = Tracks[inst]
	for prop, source in bindings do
		local value = resolve(source)
		if not (tracks and tracks[prop]) and inst[prop] == value then
			continue -- already showing it, and nothing is animating it elsewhere
		end
		if preset == false or typeof(value) == "ColorSequence" then
			snap(inst, prop, value)
		else
			animate(inst, prop, value, preset or "Fast")
		end
	end
end

local function applyCase(text)
	if Casing == "Lower Case" then return string.lower(text) end
	if Casing == "Upper Case" or Casing == "Bold Case" then return string.upper(text) end
	return text
end

local function fontOf(weight)
	if Casing == "Bold Case" then weight = Enum.FontWeight.Bold end
	return Font.new(FontFamily, weight or BodyWeight, Enum.FontStyle.Normal)
end

local function setText(inst, text, prop)
	prop = prop or "Text"
	local entry = Cased[inst]
	if not entry then entry = {}; Cased[inst] = entry end
	if entry[prop] == text then return end -- shown already; a change of casing writes every text again itself
	entry[prop] = text
	inst[prop] = applyCase(text)
end

local function applyTextSettings()
	for inst, entry in Cased do
		for prop, raw in entry do
			if prop == "Text" or prop == "PlaceholderText" then inst[prop] = applyCase(raw) end
		end
		inst.FontFace = fontOf(entry.Weight)
	end
end

local TEXT_CLASSES = { TextLabel = true, TextButton = true, TextBox = true }

local function new(class, props, parent)
	local inst = Instance.new(class)
	if inst:IsA("GuiObject") then
		inst.BorderSizePixel = 0
		inst.BackgroundTransparency = 1
	end
	if class == "ScrollingFrame" then
		-- Hidden unless a frame asks for one. A zero-thickness bar can still be drawn as a thin
		-- line while its frame sits inside a fading CanvasGroup.
		inst.ScrollBarThickness = 0
		inst.ScrollBarImageTransparency = 1
	end
	if class == "TextButton" then
		inst.AutoButtonColor = false
		inst.Text = ""
	end
	if TEXT_CLASSES[class] then
		if class ~= "TextButton" then
			Cased[inst] = {}
			watch(inst)
		end
		inst.FontFace = fontOf(nil)
		inst.TextSize = 13
		inst.TextXAlignment = Enum.TextXAlignment.Left
		inst.TextYAlignment = Enum.TextYAlignment.Top
	end
	local bg, fg, radius, border
	if props then
		for key, value in props do
			if key == "Bg" then bg = value
			elseif key == "Fg" then fg = value
			elseif key == "Radius" then radius = value
			elseif key == "Border" then border = value
			elseif key == "Weight" then
				Cased[inst].Weight = value
				inst.FontFace = fontOf(value)
			elseif (key == "Text" and class ~= "TextBox" or key == "PlaceholderText") and TEXT_CLASSES[class] then
				setText(inst, value, key)
			else
				inst[key] = value
			end
		end
	end
	if bg then
		if not (props and props.BackgroundTransparency) then inst.BackgroundTransparency = 0 end
		bind(inst, "BackgroundColor3", bg)
	end
	if fg then bind(inst, "TextColor3", fg) end
	if radius then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = radius >= FULL and UDim.new(0.5, 0) or UDim.new(0, radius)
		corner.Parent = inst
	end
	if border then
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 1
		bind(stroke, "Color", border)
		stroke.Parent = inst
	end
	if parent then inst.Parent = parent end
	return inst
end

-- Top-aligned text at a computed whole-pixel offset. Roblox blurs glyphs that land on half pixels,
-- which is what centred alignment produces when the free space is odd.
local function capOffset(rowH, size)
	local capHeight = round(size * 0.7)
	return math.ceil((rowH - capHeight) / 2 - round(size * 0.16))
end

local function label(parent, o)
	local size, rowH = o.TextSize or 12, o.RowH or Metrics.Row
	local x = o.X or 0
	return new("TextLabel", {
		Fg = o.Fg or "Text", Text = o.Text or "", TextSize = size, Weight = o.Weight, TextTruncate = o.Truncate,
		TextTransparency = o.TextTransparency, ZIndex = o.ZIndex,
		Position = Offset(x, (o.Y or 0) + capOffset(rowH, size)),
		Size = o.W and Offset(o.W, rowH) or Dim2(1, -x - (o.Right or 0), 0, rowH),
	}, parent)
end

-- Centres text inside a fixed width using its measured bounds, floored to a whole pixel.
local function centeredLabel(parent, width, o)
	o.Truncate = Enum.TextTruncate.AtEnd
	local text = label(parent, o)
	local y, rowH = text.Position.Y.Offset, o.RowH or Metrics.Row
	local function fit()
		-- The box keeps the full available width. Sizing a truncating label from its own
		-- bounds shrinks it further each time, because truncated text measures narrower.
		text.Size = Offset(width - 12, rowH)
		text.Position = Offset(floor((width - math.min(math.ceil(text.TextBounds.X), width - 12)) / 2), y)
	end
	text:GetPropertyChangedSignal("TextBounds"):Connect(fit)
	fit()
	return text, function(newWidth)
		width = newWidth
		fit()
	end
end

-- The TextBox whose focus a fade is carrying across a reparent (see newGroupFader).
local Refocusing = nil

-- True when a FocusLost should be ignored: the fade is moving the box (signals fired at once),
-- or focus is already back by the time a deferred FocusLost arrives.
local function stillFocused(box)
	return Refocusing == box or box:IsFocused()
end

local function charsOf(text)
	local out = {}
	for _, code in utf8.codes(text) do table.insert(out, utf8.char(code)) end
	return out
end

local LONG_TEXT = 120 -- bytes, above this a field stops animating its letters

-- A text field whose letters animate: typed ones rise and fade in, deleted ones fade out,
-- and a caret glides to the cursor. The real TextBox sits on top with invisible text to take input.
local function animatedInput(parent, o)
	local size, rowH = o.TextSize or 13, o.RowH
	local textY = capOffset(rowH, size)
	local clip = new("Frame", { Name = "Field", Position = o.Position, Size = o.Size, ClipsDescendants = true }, parent)
	local holder = new("Frame", { Size = Dim2(1, 0, 1, 0) }, clip)
	local selection = new("Frame", { Bg = "Accent", BackgroundTransparency = 1, Position = Offset(0, textY - 2), Size = Offset(0, size + 4), Radius = Metrics.SmallRadius }, holder)
	local placeholder = label(holder, { Fg = "InactiveText", Text = o.Placeholder or "", TextSize = size, RowH = rowH })
	local caret = new("Frame", { Name = "Caret", Bg = "Text", BackgroundTransparency = 1, Position = Offset(0, textY - 1), Size = Offset(1, size + 3), ZIndex = 2 }, holder)
	local box = new("TextBox", {
		Fg = "Text", Text = o.Default or "", TextSize = size, TextTransparency = 1, ClearTextOnFocus = false,
		TextYAlignment = Enum.TextYAlignment.Center, Size = Dim2(1, 0, 1, 0), ZIndex = 3,
	}, clip)
	local input = { Box = box, Clip = clip, Placeholder = placeholder, Glyphs = {}, Labels = {} }
	local glyphs, labels = input.Glyphs, input.Labels
	local scroll, focused, blink = 0, false, 0
	local sync

	-- Each letter is its own label, so the text is laid out as the sum of each letter's own width.
	-- A letter is measured once, by a hidden label that only ever shows that letter. Its TextBounds
	-- is therefore never stale for some other text: if Roblox lays it out late (or the font loads or
	-- changes), its TextBounds signal arrives and the field re-lays itself out. Whitespace is measured
	-- between two letters, because TextBounds leaves out trailing spaces.
	local meters, advances, meterWidths = {}, {}, {}
	-- edges[n] is the width of the first n letters. A prefix that didn't change keeps its width.
	local edges = {}
	local relayoutQueued = false

	local function relayout()
		relayoutQueued = false
		table.clear(advances)
		table.clear(edges)
		sync(false)
	end

	local function meter(text)
		local m = meters[text]
		if not m then
			m = new("TextLabel", { TextSize = size, TextTransparency = 1, Position = Offset(0, rowH + 40), Size = Offset(10, rowH) }, clip)
			-- as is: the drawn letters are not put through the casing either
			m.Text = text
			meters[text] = m
			meterWidths[m] = m.TextBounds.X
			m:GetPropertyChangedSignal("TextBounds"):Connect(function()
				local width = m.TextBounds.X
				if width == meterWidths[m] then return end
				meterWidths[m] = width
				if not relayoutQueued then
					relayoutQueued = true
					task.defer(relayout)
				end
			end)
		end
		return meterWidths[m]
	end

	local function advanceOf(char)
		local width = advances[char]
		if width then return width end
		if string.find(char, "^%s$") then
			width = meter("x" .. char .. "x") - meter("xx")
		else
			width = meter(char)
		end
		width = math.max(width, 0)
		advances[char] = width
		return width
	end

	local function widthOf(count)
		if count <= 0 then return 0 end
		local cached = edges[count]
		if cached then return cached end
		local x = 0
		for index = 1, count do
			x += advanceOf(glyphs[index])
			if not edges[index] then edges[index] = round(x) end
		end
		return edges[count]
	end

	local function cursorIndex()
		local cursor, text = box.CursorPosition, box.Text
		if cursor < 1 then return #glyphs end
		return math.clamp(utf8.len(text, 1, math.min(cursor - 1, #text)) or #glyphs, 0, #glyphs)
	end

	local function refreshCaret()
		if #box.Text > LONG_TEXT then
			snap(caret, "BackgroundTransparency", 1)
			return
		end
		local x, total, room = widthOf(cursorIndex()), widthOf(#glyphs), clip.AbsoluteSize.X
		-- Scroll only when the text is wider than the field, keeping the caret in view.
		if room > 0 then
			if total <= room - 2 then
				scroll = 0
			elseif x - scroll > room - 2 then
				scroll = x - room + 2
			elseif x < scroll then
				scroll = x
			end
		end
		animate(holder, "Position", Offset(-scroll, 0), "Smooth")
		animate(caret, "Position", Offset(x, textY - 1), "Follow")
		blink = 0
		if focused then snap(caret, "BackgroundTransparency", 0) end
		local start, cursor = box.SelectionStart, box.CursorPosition
		if focused and start ~= -1 and cursor ~= -1 and start ~= cursor then
			local text = box.Text
			local a = utf8.len(text, 1, math.min(math.min(start, cursor) - 1, #text)) or 0
			local b = utf8.len(text, 1, math.min(math.max(start, cursor) - 1, #text)) or 0
			local x1, x2 = widthOf(a), widthOf(b)
			selection.Position, selection.Size = Offset(x1, textY - 2), Offset(x2 - x1, size + 4)
			animate(selection, "BackgroundTransparency", 0.7, "Fast")
		else
			animate(selection, "BackgroundTransparency", 1, "Fast")
		end
	end

	-- A label and two animations per letter cost too much for a pasted config, so long text is shown by the box itself
	local plain = false

	local function setPlain(on)
		if plain == on then return end
		plain = on
		box.TextTransparency = on and 0 or 1
		if on then
			for _, glyph in labels do glyph:Destroy() end
			table.clear(labels)
			table.clear(glyphs)
			table.clear(edges)
			snap(placeholder, "TextTransparency", 1)
			snap(caret, "BackgroundTransparency", 1)
			snap(selection, "BackgroundTransparency", 1)
		end
	end

	function sync(animated)
		setPlain(#box.Text > LONG_TEXT)
		if plain then return end
		local nextGlyphs = charsOf(box.Text)
		-- Only the changed middle is replaced, so unchanged letters stay put and never flicker.
		local head = 0
		while head < #glyphs and head < #nextGlyphs and glyphs[head + 1] == nextGlyphs[head + 1] do head += 1 end
		local tail = 0
		while tail < #glyphs - head and tail < #nextGlyphs - head and glyphs[#glyphs - tail] == nextGlyphs[#nextGlyphs - tail] do tail += 1 end
		for count in edges do
			if count > head then edges[count] = nil end
		end
		for index = #glyphs - tail, head + 1, -1 do
			local gone = table.remove(labels, index)
			table.remove(glyphs, index)
			if animated then
				animate(gone, "Position", Offset(gone.Position.X.Offset, textY - 3), "Fast")
				animate(gone, "TextTransparency", 1, "Fast", { Done = function() gone:Destroy() end })
			else
				gone:Destroy()
			end
		end
		local fresh = {}
		for index = head + 1, #nextGlyphs - tail do
			local glyph = new("TextLabel", { Fg = "Text", TextSize = size, TextTransparency = animated and 1 or 0, Size = Offset(size, rowH) }, holder)
			glyph.Text = nextGlyphs[index]
			table.insert(labels, index, glyph)
			table.insert(glyphs, index, nextGlyphs[index])
			fresh[glyph] = true
		end
		local x = 0
		for index, glyph in labels do
			local nextX = widthOf(index)
			glyph.Size = Offset(math.max(nextX - x, 1), rowH)
			if fresh[glyph] and animated then
				glyph.Position = Offset(x, textY + 5)
				animate(glyph, "Position", Offset(x, textY), "Settle")
				animate(glyph, "TextTransparency", 0, "Fast")
			else
				place(glyph, "Position", Offset(x, textY), animated and not fresh[glyph], "Smooth")
			end
			x = nextX
		end
		if #glyphs == 0 then
			place(placeholder, "TextTransparency", 0, animated, "Fast")
		else
			snap(placeholder, "TextTransparency", 1)
		end
		refreshCaret()
	end

	-- Types the placeholder out one letter at a time; a newer call cancels an older one.
	function input.TypePlaceholder(text)
		local token = {}
		input.TypeToken = token
		local letters = charsOf(text or o.Placeholder or "")
		setText(placeholder, "")
		-- Driven by the render-step clock like every other animation, so its speed is the same everywhere.
		local elapsed, shown = 0, 0
		local function job(dt)
			if input.TypeToken ~= token then
				Jobs[job] = nil
				return
			end
			elapsed += dt
			local count = math.min(#letters, math.floor(elapsed / 0.018) + 1)
			if count ~= shown then
				shown = count
				setText(placeholder, table.concat(letters, "", 1, count))
			end
			if shown >= #letters then Jobs[job] = nil end
		end
		Jobs[job] = true
	end

	function input.Relayout() sync(false) end

	box:GetPropertyChangedSignal("Text"):Connect(function() sync(true) end)
	box:GetPropertyChangedSignal("CursorPosition"):Connect(refreshCaret)
	box:GetPropertyChangedSignal("SelectionStart"):Connect(refreshCaret)
	local blinkJob = function(dt)
		blink += dt
		local transparency = (plain or blink % 1.06 >= 0.6) and 1 or 0
		if caret.BackgroundTransparency ~= transparency then caret.BackgroundTransparency = transparency end
	end
	box.Focused:Connect(function()
		focused = true
		Jobs[blinkJob] = true
		refreshCaret()
	end)
	box.FocusLost:Connect(function()
		if stillFocused(box) then return end
		focused = false
		Jobs[blinkJob] = nil
		animate(caret, "BackgroundTransparency", 1, "Fast")
		refreshCaret()
	end)
	sync(false)
	return input
end

local function addGradient(inst)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	bind(gradient, "Color", function() return ColorSequence.new(Color3.new(1, 1, 1), Current.Gradient) end)
	gradient.Parent = inst
	return gradient
end

-- Native UIShadow styles, fitted to the original: a CSS-like blur (2 sigma) with Spread split across both sides.
local Shadows = {
	Large = { Blur = 10, Spread = 0, Transparency = 0.3 },    -- window and popup windows
	PickerKnob = { Blur = 6, Spread = 6, Transparency = 0.5 }, -- colour picker knobs only
}

-- Every shadow and the object it belongs to, so Window:SetShadows can take them off and put them back.
local ShadowParents = setmetatable({}, { __mode = "k" })

-- UIShadow is still rolling out, so clients without it simply draw no shadow.
local ShadowsAvailable = pcall(function() Instance.new("UIShadow"):Destroy() end)

local function addShadow(inst, style)
	if not ShadowsAvailable then return nil end
	local preset = Shadows[style]
	local shadow = Instance.new("UIShadow")
	shadow.BlurRadius = UDim.new(0, preset.Blur)
	shadow.Spread = Offset(preset.Spread, preset.Spread)
	shadow.Transparency = preset.Transparency
	bind(shadow, "Color", "Shadow")
	shadow.Parent = inst
	ShadowParents[shadow] = inst
	return shadow
end

local function fire(callback, ...)
	if callback then task.spawn(callback, ...) end
end

-- Change listeners (Element:OnChanged). Every value element keeps a list; changed() runs the
-- Callback and each listener with the same arguments, so listeners sit alongside the Callback.
local function currentArgs(object)
	if object.Swatch then return object.Value, object.Alpha end
	if object.Chip ~= nil then return object.Key, object.Mode end
	return object.Value
end

local function dropListener(conn)
	if not conn.Connected then return end
	conn.Connected = false
	local list = conn.List
	local at = list and table.find(list, conn)
	if at then table.remove(list, at) end
end

local function newListener(list, fn, fireNow)
	local conn = { Fn = fn, Connected = true, List = list, FireNow = fireNow == true, Disconnect = dropListener }
	table.insert(list, conn)
	return conn
end

local function addListeners(object)
	object.Listeners = {}
	function object:OnChanged(fn, fireNow)
		local conn = newListener(object.Listeners, fn, fireNow)
		if fireNow then fire(fn, currentArgs(object)) end
		return conn
	end
end

local function changed(object, ...)
	fire(object.Callback, ...)
	-- Cloned: a listener that disconnects itself shouldn't skip the next one. Inner controls that are never
	-- registered (the colour picker's Animations dropdown) have no listeners.
	if not object.Listeners then return end
	for _, conn in table.clone(object.Listeners) do fire(conn.Fn, ...) end
end

-- Hands listeners queued by Window:OnFlag to an element that has just taken their flag.
local function claimFlag(win, flag, object)
	local queued = win.PendingFlags and win.PendingFlags[flag]
	if not queued then return end
	win.PendingFlags[flag] = nil
	for _, conn in queued do
		if conn.Connected then
			conn.List = object.Listeners
			table.insert(object.Listeners, conn)
			if conn.FireNow then fire(conn.Fn, currentArgs(object)) end
		end
	end
end

local function clamp01(n) return math.clamp(n, 0, 1) end

local function isClick(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

-- AbsolutePosition and GetMouseLocation use different origins whenever a top bar inset exists.
-- Offsetting by the ScreenGui's own AbsolutePosition puts the pointer in AbsolutePosition space.
local ScreenRef

local function mousePos()
	local location = UserInputService:GetMouseLocation()
	if ScreenRef then return location + ScreenRef.AbsolutePosition end
	return location
end

local function toLayer(point)
	return ScreenRef and point - ScreenRef.AbsolutePosition or point
end

local function inside(frame, point, margin)
	margin = margin or 0
	local p, s = frame.AbsolutePosition, frame.AbsoluteSize
	return point.X >= p.X - margin and point.X <= p.X + s.X + margin and point.Y >= p.Y - margin and point.Y <= p.Y + s.Y + margin
end

-- Polls once per rendered frame, so dragging costs one update per frame however fast the mouse reports.
local function beginDrag(onMove, onEnd, onFrame)
	DragDepth += 1
	local last
	local function job(dt)
		local point = mousePos()
		if not last or point ~= last then
			last = point
			if onMove then onMove(point) end
		end
		if onFrame then onFrame(point, dt) end
	end
	Jobs[job] = true
	local ended
	ended = UserInputService.InputEnded:Connect(function(input)
		if isClick(input) then
			ended:Disconnect()
			Jobs[job] = nil
			DragDepth = math.max(0, DragDepth - 1)
			local point = mousePos()
			if onMove and point ~= last then onMove(point) end
			if onEnd then onEnd(point) end
		end
	end)
end

-- Roblox skips MouseLeave on fast movement and fires MouseEnter for covered objects, so hover
-- is confirmed against the pointer every frame instead of trusting those events alone.
local Focus
local HoverSet = {}

local function isShown(inst)
	local node = inst
	while node and node:IsA("GuiObject") do
		if not node.Visible then return false end
		node = node.Parent
	end
	return true
end

local function covered(inst, point)
	local win = Focus
	if not win then return false end
	local dropdown = win.OpenDropdown
	if dropdown then
		if inst:IsDescendantOf(dropdown.Panel) then return false end
		if inside(dropdown.Panel, point) then return true end
	end
	local popup = win.ActivePopup
	if popup and inside(popup.Frame, point) then
		if not inst:IsDescendantOf(popup.Frame) then return true end
	else
		local shown = win.ShownPanel
		if shown and inside(shown.Frame, point) and not inst:IsDescendantOf(shown.Frame) then return true end
	end
	if win.Search and win.Search.Open and not inst:IsDescendantOf(win.Search.Overlay) then return true end
	return false
end

local function hoverable(inst, onEnter, onLeave)
	local entered = false
	local function leave()
		if not entered then return end
		entered = false
		HoverSet[inst] = nil
		onLeave()
	end
	inst.MouseEnter:Connect(function()
		if entered or covered(inst, mousePos()) then return end
		entered = true
		HoverSet[inst] = leave
		onEnter()
	end)
	inst.MouseLeave:Connect(leave)
	inst.Destroying:Once(function() HoverSet[inst] = nil end)
end

function sweepHover()
	if next(HoverSet) == nil then return end
	local point = mousePos()
	for inst, leave in HoverSet do
		if not inside(inst, point) or not isShown(inst) or covered(inst, point) then leave() end
	end
end

-------------------------------------------------------------------------------
-- Fader: one animated alpha drives every transparency beneath a root
-------------------------------------------------------------------------------

local Fader = {}
Fader.__index = Fader

local function newFader(root)
	return setmetatable({ Root = root, Alpha = 1, Entries = nil }, Fader)
end

local function captureFade(root)
	local entries = {}
	local function add(inst, prop)
		-- A value that's still animating would be restored stale when the fade ends.
		if NoFade[inst] or (Tracks[inst] and Tracks[inst][prop]) then return end
		local base = inst[prop]
		if base < 1 then table.insert(entries, { inst, prop, base }) end
	end
	local function visit(inst)
		if inst:IsA("GuiObject") then
			if inst ~= root and not inst.Visible then return end
			add(inst, "BackgroundTransparency")
			if TEXT_CLASSES[inst.ClassName] then add(inst, "TextTransparency") end
			if inst:IsA("ImageLabel") or inst:IsA("ViewportFrame") then add(inst, "ImageTransparency") end
		elseif inst:IsA("UIStroke") or inst.ClassName == "UIShadow" then
			add(inst, "Transparency")
		end
		for _, child in inst:GetChildren() do visit(child) end
	end
	visit(root)
	return entries
end

function Fader:_apply(alpha)
	local entries = self.Entries
	if not entries then return end
	for _, e in entries do
		e[1][e[2]] = 1 - (1 - e[3]) * alpha
	end
end

-- Instant mode: where a fade ends up, with no frames in between.
function Fader:_Jump(Visible, OnDone)
	local Map = Tracks[self]
	if Map and Map.Alpha then untrack(Map.Alpha) end
	if self.Entries then
		self:_apply(1)
		self.Entries = nil
	end
	self.Alpha = Visible and 1 or 0
	self.Root.Visible = Visible
	if OnDone then task.defer(OnDone) end
end

function Fader:Show(onDone, preset)
	if Instant then return self:_Jump(true, onDone) end
	if not self.Entries then
		self.Entries = captureFade(self.Root)
		self.Alpha = 0
		self:_apply(0)
	end
	self.Root.Visible = true
	animate(self, "Alpha", 1, preset or "Smooth", {
		Step = function(value) self:_apply(value) end,
		Done = function()
			self.Entries = nil
			if onDone then onDone() end
		end,
	})
end

function Fader:Hide(onDone, preset)
	if Instant then return self:_Jump(false, onDone) end
	if not self.Entries then
		self.Entries = captureFade(self.Root)
		self.Alpha = 1
	end
	animate(self, "Alpha", 0, preset or "Fast", {
		Step = function(value) self:_apply(value) end,
		Done = function()
			self.Root.Visible = false
			self:_apply(1)
			self.Entries = nil
			if onDone then onDone() end
		end,
	})
end

-- Fades a whole subtree as one image. Fading objects one by one lets the background show through
-- wherever they overlap or meet, which draws bright seams mid-fade. The content moves into a
-- CanvasGroup only for the length of the fade and back out afterwards, so text stays sharp at rest.
local function newGroupFader(host, content, margin)
	local group = new("CanvasGroup", {
		Name = "FadeGroup", BackgroundTransparency = 1, GroupTransparency = 1, Visible = false,
		Position = Offset(-margin, -margin), Size = Dim2(1, margin * 2, 1, margin * 2),
	}, host)
	local fader = { Group = group, Content = content, Host = host }
	local restPosition, restSize = content.Position, content.Size

	-- Roblox drops TextBox focus when an ancestor is reparented, which would end typing in the
	-- search box the moment its fade-in finished. Focus, caret and selection are put back.
	local function move(parent)
		local box = UserInputService:GetFocusedTextBox()
		if not (box and box:IsDescendantOf(content)) then
			content.Parent = parent
			return
		end
		local cursor, selection = box.CursorPosition, box.SelectionStart
		Refocusing = box
		content.Parent = parent
		if not box:IsFocused() then
			box:CaptureFocus()
			box.CursorPosition, box.SelectionStart = cursor, selection
		end
		Refocusing = nil
	end

	local function enter()
		if content.Parent ~= group then
			-- The group is larger than the host by the shadow margin on every side.
			content.Position = Offset(margin, margin)
			content.Size = Dim2(1, -margin * 2, 1, -margin * 2)
			move(group)
		end
		group.Visible = true
	end

	local fading = false

	local function leave()
		if fading then return end
		if content.Parent ~= host then move(host) end
		content.Position, content.Size = restPosition, restSize
		group.Visible = false
	end

	-- Instant mode never moves the content into the group: reparenting a big menu is the slow part.
	local function Jump(Visible, OnDone)
		local Map = Tracks[group]
		if Map and Map.GroupTransparency then untrack(Map.GroupTransparency) end
		fading = false
		leave()
		group.GroupTransparency = 1
		host.Visible = Visible
		if OnDone then task.defer(OnDone) end
	end

	function fader:Show(onDone, preset)
		if Instant then return Jump(true, onDone) end
		host.Visible = true
		enter()
		fading = true
		animate(group, "GroupTransparency", 0, preset or "Smooth", {
			Done = function()
				fading = false
				leave()
				if onDone then onDone() end
			end,
		})
	end

	function fader:Hide(onDone, preset)
		if Instant then return Jump(false, onDone) end
		enter()
		fading = true
		animate(group, "GroupTransparency", 1, preset or "Fast", {
			Done = function()
				fading = false
				host.Visible = false
				leave()
				if onDone then onDone() end
			end,
		})
	end

	return fader
end

-------------------------------------------------------------------------------
-- Icons: drawn from frames on a 16x16 grid, so no decals have to be uploaded
-- { kind, x, y, w, h, radius, rotation }   kind: f = fill, h = hole, r = ring
-------------------------------------------------------------------------------

local Icons = {
	target = { { "f", 0.5, 0.5, 15, 15, FULL }, { "h", 3, 3, 10, 10, FULL }, { "f", 4.8, 4.8, 6.4, 6.4, FULL } },
	bullet = { { "f", 1, 4, 3, 8, 1 }, { "f", 5, 4, 6, 8, 1 }, { "f", 8.2, 5.2, 5.6, 5.6, 1, 45 } },
	smile = {
		{ "f", 1, 1, 14, 14, FULL }, { "h", 4.4, 5, 2.6, 2.6, FULL }, { "h", 9, 5, 2.6, 2.6, FULL },
		{ "h", 4.6, 9.8, 6.8, 2, FULL },
	},
	globe = {
		{ "f", 1, 1, 14, 14, FULL }, { "h", 3, 3.2, 4.4, 3, FULL, -20 }, { "h", 8.2, 8, 4.6, 3.8, FULL, 20 },
		{ "h", 9.8, 2.8, 2.6, 2, FULL }, { "h", 3.4, 9.6, 2.6, 2.6, FULL },
	},
	bomb = { { "f", 1, 4, 11, 11, FULL }, { "f", 9.2, 2.8, 4, 3, 0.5, 45 }, { "f", 12.8, 0.8, 2.4, 2.4, FULL } },
	file = {
		{ "f", 3, 1, 10, 14, 1.5 }, { "h", 10.6, -0.8, 4.2, 4.2, 0, 45 }, { "h", 5.5, 7.5, 5, 1.1, 0 },
		{ "h", 5.5, 10.3, 5, 1.1, 0 },
	},
	gear = {
		{ "f", 6.5, 0.8, 3, 14.4, 0.6, 0 }, { "f", 6.5, 0.8, 3, 14.4, 0.6, 45 }, { "f", 6.5, 0.8, 3, 14.4, 0.6, 90 },
		{ "f", 6.5, 0.8, 3, 14.4, 0.6, 135 }, { "f", 2.6, 2.6, 10.8, 10.8, FULL }, { "h", 5.6, 5.6, 4.8, 4.8, FULL },
	},
	robot = {
		{ "f", 7.2, 2, 1.6, 3.5, 0 }, { "f", 6.4, 0.5, 3.2, 3.2, FULL }, { "f", 2.2, 5, 11.6, 9.4, 2 },
		{ "f", 0.2, 8, 1.4, 4, 0.5 }, { "f", 14.4, 8, 1.4, 4, 0.5 }, { "h", 4.6, 7.6, 2.5, 2.5, FULL },
		{ "h", 8.9, 7.6, 2.5, 2.5, FULL }, { "h", 5.4, 11.4, 5.2, 1.1, 0 },
	},
	wrench = {
		{ "f", 5.6, 4.2, 3.8, 12.6, 1.4, 45 }, { "f", 8.8, 0.8, 6.6, 6.6, FULL },
		{ "h", 11.4, -1.2, 3.2, 5.8, 0, 45 },
	},
	cube = {
		{ "f", 4, 1.1, 8, 13.8, 0, 0 }, { "f", 4, 1.1, 8, 13.8, 0, 60 }, { "f", 4, 1.1, 8, 13.8, 0, 120 },
		{ "h", 7.5, 8, 1, 6.6, 0, 0 }, { "h", 4.6, 2.6, 1, 6.8, 0, 120 }, { "h", 10.4, 2.6, 1, 6.8, 0, 60 },
	},
	search = { { "r", 2, 2, 9, 9, FULL, 0, 1.7 }, { "f", 9.6, 11.2, 5.6, 2, FULL, 45 } },
	user = { { "f", 5, 1, 6, 6, FULL }, { "f", 2.5, 8.5, 11, 6.5, 3 } },
	key = {
		{ "f", 1, 8.5, 7, 7, FULL }, { "f", 6.2, 5, 9, 2.2, 0.6, -45 }, { "f", 11.2, 4.6, 3.4, 2, 0.4, 45 },
		{ "h", 3.1, 10.6, 2.8, 2.8, FULL },
	},
	grip = { { "f", 5.5, 11.3, 11, 1.5, FULL, -45 }, { "f", 10.2, 12.7, 5.6, 1.5, FULL, -45 } },
	check = { { "f", 2, 8.4, 6.2, 2, FULL, 45 }, { "f", 5.2, 6.8, 10, 2, FULL, -45 } },
	chevron = { { "f", 1.7, 7.2, 7.6, 2, FULL, 45 }, { "f", 6.7, 7.2, 7.6, 2, FULL, -45 } },
	info = { { "f", 0.5, 0.5, 15, 15, FULL }, { "h", 7, 6.8, 2, 5.6, FULL }, { "h", 7, 3.6, 2, 2, FULL } },
	layout = { { "f", 0.5, 1, 15, 4.5, 1 }, { "f", 0.5, 6.5, 7, 8.5, 1 }, { "f", 8.5, 6.5, 7, 8.5, 1 } },
	reset = { { "r", 2.6, 2.6, 10.8, 10.8, FULL, 0, 1.8 }, { "h", 9.5, 0.5, 6, 5.5, 0 }, { "f", 9.2, 1.2, 4.6, 4.6, 0.5, 45 } },
	logo = (function()
		local parts = { { "f", 0.6, 0.6, 14.8, 14.8, FULL } }
		for arm = 0, 2 do
			for step = 0, 3 do
				local degrees = arm * 120 + step * 42
				local angle, radius = math.rad(degrees), 6.3 - step * 1.45
				local cx, cy = 8 + math.cos(angle) * radius, 8 + math.sin(angle) * radius
				table.insert(parts, { "h", cx - 2, cy - 0.6, 4, 1.2, FULL, degrees + 118 })
			end
		end
		table.insert(parts, { "h", 7, 7, 2, 2, FULL })
		return parts
	end)(),
}

local function makeIcon(parent, name, size, color, hole, props)
	props = props or {}
	local root = new("Frame", { Name = "Icon", Size = Offset(size, size), Position = props.Position, AnchorPoint = props.AnchorPoint, ZIndex = props.ZIndex }, parent)
	local icon = { Root = root, Parts = {} }
	if type(name) == "string" and string.match(name, "^rbx%a+://") then
		local image = new("ImageLabel", { Size = Dim2(1, 0, 1, 0), Image = name, ScaleType = Enum.ScaleType.Fit }, root)
		bind(image, "ImageColor3", color)
		table.insert(icon.Parts, image)
	else
		local scale = size / 16
		for _, part in Icons[name] or Icons.cube do
			local kind, x, y, w, h, radius, rotation, thickness = table.unpack(part, 1, 8)
			local frame = new("Frame", {
				Position = UDim2.fromScale(x / 16, y / 16), Size = UDim2.fromScale(w / 16, h / 16),
				Rotation = rotation or 0, Radius = radius and radius > 0 and (radius >= FULL and FULL or math.max(1, round(radius * scale))) or nil,
			}, root)
			if kind == "r" then
				local stroke = new("UIStroke", { Thickness = (thickness or 1.5) * scale }, frame)
				bind(stroke, "Color", color)
				table.insert(icon.Parts, stroke)
			else
				frame.BackgroundTransparency = 0
				bind(frame, "BackgroundColor3", kind == "h" and hole or color)
				table.insert(icon.Parts, frame)
			end
		end
	end
	function icon.Update(preset)
		for _, part in icon.Parts do refresh(part, preset) end
	end
	return icon
end

-- The window logo: a built-in icon name, an image ("rbxassetid://123") or a bare asset id (123).
local WHITE = Color3.new(1, 1, 1)
local function logoSource(logo)
	if type(logo) == "number" or (type(logo) == "string" and string.match(logo, "^%d+$")) then
		return "rbxassetid://" .. logo
	end
	return logo or "logo"
end

local function makeLogo(win, parent, size, position)
	local source = logoSource(win.Logo)
	local isImage = string.match(source, "^rbx%a+://") ~= nil
	if not isImage and not Icons[source] then
		if win.WarnedLogo ~= source then
			win.WarnedLogo = source
			warn(('Blossom: unknown logo "%s", using "logo".'):format(tostring(source)))
		end
		source = "logo"
	end
	-- Built-in icons take the accent colour. Images keep their own colours unless TintLogo is set.
	local color = (isImage and not win.TintLogo) and function() return WHITE end or "Accent"
	return makeIcon(parent, source, size, color, "Background", { Position = position })
end

-- Hover and press colours resolved through the theme, so a theme change can't strand a stale colour.
local function interactive(target, base, hover, press, handle)
	local state = { Hover = false, Press = false }
	local source = handle or target
	bind(target, "BackgroundColor3", function()
		if state.Press and press then return Current[press] end
		if state.Hover then return Current[hover or "HoveredElement"] end
		return Current[base]
	end)
	hoverable(source, function() state.Hover = true; refresh(target) end, function() state.Hover, state.Press = false, false; refresh(target) end)
	if source:IsA("GuiButton") then
		source.MouseButton1Down:Connect(function() state.Press = true; refresh(target) end)
		source.MouseButton1Up:Connect(function() state.Press = false; refresh(target) end)
	end
	return state
end

-------------------------------------------------------------------------------
-- Classes
-------------------------------------------------------------------------------

local Window, Tab, Section, Column = {}, {}, {}, {}
Window.__index, Tab.__index, Section.__index, Column.__index = Window, Tab, Section, Column

local function formatNumber(value, decimals)
	if decimals and decimals > 0 then return string.format("%." .. decimals .. "f", value) end
	return tostring(floor(value + 0.5))
end

local ShortKeyNames = {
	LeftShift = "LS", RightShift = "RS", LeftControl = "LC", RightControl = "RC", LeftAlt = "LA", RightAlt = "RA",
	MouseButton1 = "M1", MouseButton2 = "M2", MouseButton3 = "M3", Return = "Ent", Backspace = "Bk",
	One = "1", Two = "2", Three = "3", Four = "4", Five = "5", Six = "6", Seven = "7", Eight = "8", Nine = "9", Zero = "0",
}

local function keyName(key)
	if key == nil then return "-" end
	return ShortKeyNames[key.Name] or key.Name
end

local function makeChip(parent, text, anchorRight, outerHeight)
	local height = (outerHeight or Metrics.ChipH) - 2
	local chip = new("Frame", {
		Bg = "Element", Radius = Metrics.Radius, Border = "Outline", Size = Offset(16, height),
		AnchorPoint = anchorRight and Vec2(1, 0) or nil,
	}, parent)
	addGradient(chip)
	local caption = label(chip, { Fg = "InactiveText", Text = text, TextSize = 11, X = 4, RowH = height })
	return chip, caption
end

-- Sizes a chip around its text. Widths given to onFit are outer widths, borders included.
local function fitChip(chip, text, minimum, onFit)
	local height = chip.Size.Y.Offset
	local function apply(bounds)
		local width = math.max((minimum or 2) - 2, bounds + 8)
		chip.Size = Offset(width, height)
		text.Position = Offset(floor((width - bounds) / 2), text.Position.Y.Offset)
		if onFit then onFit(width + 2) end
		return width
	end
	local function fit() apply(math.ceil(text.TextBounds.X)) end
	text:GetPropertyChangedSignal("TextBounds"):Connect(fit)
	fit()
	return apply, fit
end

-- Click a slider amount to type a value; Enter or clicking away commits, anything non-numeric reverts.
local function makeEditable(chip, text, read, write, apply, fit)
	local height = chip.Size.Y.Offset
	local hit = new("TextButton", { Size = Dim2(1, 0, 1, 0), ZIndex = 2 }, chip)
	interactive(chip, "Element", nil, nil, hit)
	local editing = false
	local stroke = chip:FindFirstChildOfClass("UIStroke")
	bind(stroke, "Color", function() return editing and Current.Accent or Current.Outline end)
	local box = new("TextBox", {
		Fg = "Text", TextSize = 11, Visible = false, ZIndex = 3, ClearTextOnFocus = false,
		Position = Offset(4, capOffset(height, 11)), Size = Dim2(1, -8, 0, height),
	}, chip)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		if editing then apply(math.ceil(box.TextBounds.X)) end
	end)
	hit.MouseButton1Click:Connect(function()
		editing = true
		refresh(stroke)
		box.Text = read()
		text.Visible, box.Visible = false, true
		box:CaptureFocus()
		box.CursorPosition = #box.Text + 1
		box.SelectionStart = 1
	end)
	box.FocusLost:Connect(function()
		if not editing or stillFocused(box) then return end
		editing = false
		refresh(stroke)
		local number = tonumber(string.match(box.Text, "%-?%d*%.?%d+") or "")
		box.Visible, text.Visible = false, true
		if number then write(number) end
		fit()
	end)
end

-------------------------------------------------------------------------------
-- Column
-------------------------------------------------------------------------------

function Column:Layout(animated)
	local y = 0
	for _, section in self.Sections do
		section.Y = y
		-- PlacedY: where it was last put without an animation. Every element added lays the whole column out again.
		if not section.Dragging and not section.Dropping and section.PlacedY ~= y then
			section.PlacedY = not animated and y or nil
			place(section.Root, "Position", Offset(0, y), animated, "Settle")
		end
		y += section.TotalH + Metrics.SectionGap
	end
	self.ContentH = math.max(0, y - Metrics.SectionGap)
	self.Scroll.CanvasSize = Offset(0, self.ContentH)
	self:ClampScroll()
end

function Column:ClampScroll()
	-- Uses the window's own height so it's right on the same frame as a resize.
	self.Target = math.clamp(self.Target, 0, math.max(0, self.ContentH - (self.Tab.Window.Height - Metrics.Pad * 2)))
end

function Column:ScrollTo(y)
	self.Target = y
	self:ClampScroll()
	animate(self.Scroll, "CanvasPosition", Vec2(0, self.Target), "Soft")
end

-------------------------------------------------------------------------------
-- Section
-------------------------------------------------------------------------------

function Section:Layout(animated)
	local y, any = Metrics.Pad, false
	for _, item in self.Items do
		if item.Visible then
			item.Y, any = y, true
			if item.PlacedY ~= y then
				item.PlacedY = not animated and y or nil
				place(item.Frame, "Position", Offset(0, y), animated)
			end
			y += item.Height + Metrics.Gap
		end
	end
	if any then y -= Metrics.Gap end
	self.CardH = y + Metrics.Pad
	-- A section whose elements are all hidden (DependsOn) shows just its header, like a folded one,
	-- rather than an empty card. It only does so once it has had elements, so building one is quiet.
	if self.Collapsed or (not any and #self.Items > 0) then
		-- Folded: only the header is left. The card shrinks inside its own clip, then hides.
		self.TotalH = self.HeaderH - 8
		local card = self.Card
		self.PlacedCard = nil
		if animated then
			animate(card, "Size", Dim2(1, -2, 0, 0), "Smooth", { Done = function() if self.TotalH == self.HeaderH - 8 then card.Visible = false end end })
		else
			snap(card, "Size", Dim2(1, -2, 0, 0))
			card.Visible = false
		end
	else
		self.TotalH = self.HeaderH + self.CardH
		self.Card.Visible = true
		if self.PlacedCard ~= self.CardH then
			self.PlacedCard = not animated and self.CardH or nil
			place(self.Card, "Size", Dim2(1, -2, 0, self.CardH - 2), animated)
		end
	end
	if not self.Dragging and self.PlacedH ~= self.TotalH then
		self.PlacedH = not animated and self.TotalH or nil
		place(self.Root, "Size", Dim2(1, 0, 0, self.TotalH), animated)
	end
	if self.Column then self.Column:Layout(animated) end
end

-- Turns the chevron by turning each stroke about the icon's centre, so the result never depends on
-- a parent's Rotation carrying over to its children.
local function turnChevron(icon, degrees)
	local angle = math.rad(degrees)
	local cos, sin = math.cos(angle), math.sin(angle)
	for index, part in icon.Parts do
		local spec = Icons.chevron[index]
		local w, h = spec[4], spec[5]
		local dx, dy = spec[2] + w / 2 - 8, spec[3] + h / 2 - 8
		local cx, cy = 8 + dx * cos - dy * sin, 8 + dx * sin + dy * cos
		part.Position = UDim2.fromScale((cx - w / 2) / 16, (cy - h / 2) / 16)
		part.Rotation = spec[7] + degrees
	end
end

-- Folds or unfolds a section made with Collapsible = true.
function Section:SetCollapsed(collapsed, animated)
	collapsed = collapsed == true
	if collapsed == (self.Collapsed == true) then return end
	self.Collapsed = collapsed
	if self.CollapseFlag then self.CollapseFlag.Value = collapsed end
	if collapsed then self.Window:CloseFloating() end
	local chevron = self.Chevron
	if chevron then
		-- Pointing down when open, right when folded.
		self.ChevronAngle = self.ChevronAngle or 0
		local goal = collapsed and -90 or 0
		if animated == false then
			snap(self, "ChevronAngle", goal)
			turnChevron(chevron, goal)
		else
			animate(self, "ChevronAngle", goal, "Smooth", { Step = function(value) turnChevron(chevron, value) end })
		end
	end
	self:Layout(animated ~= false)
end

function Section:_item(height, kind, name, indexed)
	local frame = new("Frame", { Size = Dim2(1, 0, 0, height) }, self.Body)
	local item = { Frame = frame, Height = height, Kind = kind, Name = name, Section = self, Slots = {}, Visible = true, Y = 0 }
	table.insert(self.Items, item)
	if name and indexed ~= false then table.insert(self.Window.Index, item) end
	self:Layout(false)
	return item
end

local function layoutSlots(item)
	local x = 0
	for _, slot in item.Slots do
		if slot.Hidden then continue end
		x += slot.Gap
		slot.Frame.Position = Dim2(1, -x - 1, 0, floor((Metrics.Row - slot.Height) / 2) + 1)
		x += slot.Width
	end
	if item.Label then item.Label.Size = Dim2(1, -(x + Metrics.Gap + (item.Warned and 17 or 0)), 0, Metrics.Row) end
end

local function addSlot(item, frame, width, height, gap)
	local slot = { Frame = frame, Width = width, Height = height, Gap = #item.Slots == 0 and 0 or gap }
	frame.AnchorPoint = Vec2(1, 0)
	table.insert(item.Slots, slot)
	layoutSlots(item)
	return slot
end

local function attachKeybind(section, item, options)
	local win = section.Window
	local object = {
		Owner = item, Key = options.Key, Mode = options.Mode or "Toggle", Listening = false,
		OnPress = options.OnPress, OnRelease = options.OnRelease, Name = options.Name,
	}
	addListeners(object)
	-- An Auto chip (the one every toggle gets) takes no room until it has a key or is waiting for one, and is not
	-- made until then: few of the toggles ever get a key. Its place among the row's controls is kept from the start.
	local chip, text, FitText
	local slot = { Width = 18, Height = Metrics.ChipH, Gap = #item.Slots == 0 and 0 or Metrics.Gap, Hidden = true }
	table.insert(item.Slots, slot)
	object.Chip = false -- still says that this is a keybind
	local function Build()
		chip, text = makeChip(item.Frame, keyName(object.Key), true)
		slot.Frame, slot.Hidden = chip, false
		local button = new("TextButton", { Size = Dim2(1, 0, 1, 0), ZIndex = 2 }, chip)
		FitText = select(2, fitChip(chip, text, 18, function(width)
			slot.Width = width
			layoutSlots(item)
		end))
		interactive(chip, "Element", nil, nil, button)
		bind(text, "TextColor3", function()
			if object.Listening then return Current.Accent end
			return Current.InactiveText
		end)
		button.MouseButton1Click:Connect(function() win:_Listen(object) end)
		button.MouseButton2Click:Connect(function() win:OpenKeybindMenu(chip, object) end)
		object.Chip, object.Label = chip, text
	end
	local function Fold()
		local Hidden = options.Auto == true and object.Key == nil and not object.Listening
		if not chip then
			if not Hidden then Build() end
		elseif slot.Hidden ~= Hidden then
			slot.Hidden = Hidden
			chip.Visible = not Hidden
			if not Hidden then FitText() end
			layoutSlots(item)
		end
	end
	function object.Refresh()
		Fold()
		if chip then
			setText(text, object.Listening and "..." or keyName(object.Key))
			refresh(text)
		end
		if object.OnKeyChanged then object.OnKeyChanged() end
	end
	function object:Set(key, silent)
		object.Key = key
		object.Refresh()
		-- Keybind listeners hear about key and mode changes with (Key, Mode); the press is OnPress.
		if not silent then changed(object, object.Key, object.Mode) end
	end
	Fold()
	table.insert(win.Binds, object)
	return object
end

local function attachColor(section, item, options)
	local win = section.Window
	local color = {
		Value = options.Default or Color3.new(1, 1, 1), Alpha = options.Alpha or 0, Animation = "None",
		Callback = options.Callback, Flag = options.Flag,
	}
	addListeners(color)
	local swatch = new("TextButton", {
		Size = Offset(Metrics.Swatch - 2, Metrics.Swatch - 2), Radius = Metrics.Radius, BackgroundTransparency = 0,
		BackgroundColor3 = color.Value, Border = "Outline",
	}, item.Frame)
	addSlot(item, swatch, Metrics.Swatch, Metrics.Swatch, Metrics.Gap)
	color.Swatch = swatch
	function color:Set(value, alpha, silent)
		color.Value = value
		if alpha ~= nil then color.Alpha = alpha end
		swatch.BackgroundColor3 = value
		if win.Picker.Target == color and win.ActivePopup == win.Picker and not win.Picker.Dragging then win.Picker.Sync() end
		if not silent then changed(color, value, color.Alpha) end
	end
	swatch.MouseButton1Click:Connect(function() win:OpenPicker(swatch, color) end)
	table.insert(win.Colors, color)
	return color
end

local function addInlineControls(section, item, options, name, auto)
	local keybind, color
	if options.Color then
		color = attachColor(section, item, { Default = options.Color, Alpha = options.ColorAlpha, Callback = options.ColorCallback })
	end
	-- Every toggle (auto) has a keybind; on a Label, Keybind = false gives an empty box for a key the user picks.
	if (auto and not options.NoBind) or (not auto and options.Keybind ~= nil) then
		keybind = attachKeybind(section, item, { Key = options.Keybind or nil, Mode = options.KeybindMode, Name = options.KeybindName or name, Auto = auto })
	end
	return keybind, color
end

-- Every element joins configs automatically under Tab/Section/Name unless NoSave is set.
local function register(section, object, options, item)
	local win = section.Window
	win.FlagOwners[item] = object
	if not object.Listeners then addListeners(object) end
	if options.NoSave then return nil end
	-- Elements in a settings panel save under their owner's flag: "Tab/Section/Glow/Glow Size".
	local prefix = section.FlagPrefix or (section.Tab.Name .. "/" .. section.Name)
	local base = options.Flag or (prefix .. "/" .. tostring(options.Name or item.Kind))
	local flag, count = base, 1
	while win.Flags[flag] do
		count += 1
		flag = base .. "#" .. count
	end
	win.Flags[flag] = object
	object.Flag = flag
	claimFlag(win, flag, object)
	return flag
end

-- Description = "...": a smaller line under the element (toggles, labels, keybinds, colour pickers, sliders, range
-- sliders, numbers, dropdowns and segmented bars). It wraps when it's long and the
-- element grows to fit, measured from its own TextBounds like a paragraph. Not a search result.
local DESC_SIZE, DESC_GAP = 11, 3

-- Wrapped text is measured by an invisible copy that is the same width but far taller. A live client
-- only reports the lines that fit inside a label, so a label sized from its own TextBounds would
-- never grow past the height it started at. The copy's Text is kept in step by setWrapped.
local function wrapMeter(body)
	local meter = new("TextLabel", {
		TextSize = body.TextSize, TextWrapped = true, TextTransparency = 1, Text = "",
		Position = body.Position, Size = Dim2(1, 0, 0, 2000),
	}, body.Parent)
	meter.FontFace = body.FontFace
	NoFade[meter] = true
	local entry = Cased[body]
	setText(meter, entry and entry.Text or body.Text)
	if entry and entry.Weight then Cased[meter].Weight = entry.Weight end
	return meter
end

local function setWrapped(body, meter, text)
	setText(body, text)
	setText(meter, text)
end

local function addDescription(section, item, object, text)
	if text == nil or text == "" then return end
	local rowH = item.Height
	local body = new("TextLabel", {
		Fg = "InactiveText", TextSize = DESC_SIZE, TextWrapped = true, Text = text,
		Position = Offset(0, rowH + DESC_GAP), Size = Dim2(1, 0, 0, DESC_SIZE + 2),
	}, item.Frame)
	local meter = wrapMeter(body)
	local function fit()
		local textH = math.max(math.ceil(meter.TextBounds.Y), DESC_SIZE + 2)
		body.Size = Dim2(1, 0, 0, textH)
		local height = rowH + DESC_GAP + textH
		if height ~= item.Height then
			item.Height = height
			item.Frame.Size = Dim2(1, 0, 0, height)
			section:Layout(false)
		end
	end
	meter:GetPropertyChangedSignal("TextBounds"):Connect(fit)
	-- A narrower column wraps onto more lines.
	table.insert(section.Window.ResizeJobs, fit)
	fit()
	object.Description = body
	function object:SetDescription(value)
		setWrapped(body, meter, value)
		fit()
	end
end


-- Element settings: a cog on an element's row opens a floating panel of its own elements, for
-- options that only matter to that element (a glow's size and style, say). The panel is a section
-- without a header, so everything in it builds, saves, searches and animates as it does in a card.
local PANEL_WIDTH = 220 -- default widest a settings panel gets; Settings({ Width = n }) changes it

local function elementPanel(section, owner, item, name, settings)
	if owner.Panel then return owner.Panel end
	if section.IsPanel then error("Blossom: settings panels can't hold settings panels of their own", 3) end
	local win = section.Window
	local hovering = false
	local panel
	-- Never wider than a column, so it still fits a small window.
	local maxWidth = type(settings) == "table" and settings.Width or PANEL_WIDTH
	local function panelWidth() return floor(math.min(win.ColumnW, maxWidth)) end
	local cog = new("TextButton", { Name = "Settings", Size = Offset(14, 14), ZIndex = 2 }, item.Frame)
	local icon = makeIcon(cog, "gear", 14, function()
		if panel and win.ShownPanel == panel then return Current.Accent end
		return hovering and Current.Text or Current.InactiveText
	end, "Inline", { ZIndex = 2 })
	-- The other controls draw a border 1px outside their box and the gear doesn't fill its own, so
	-- the cog sits 2px closer to look as far from its neighbour as they are from each other.
	addSlot(item, cog, 14, 14, Metrics.Gap - 2)

	-- The wrapper is what fades and moves; the card inside it is sized by Section:Layout.
	local wrapper = new("Frame", { Name = "ElementSettings", Size = Offset(panelWidth(), 10), Visible = false, Active = true }, win.Panels)
	local content = new("Frame", { Size = Dim2(1, 0, 1, 0) }, wrapper)
	-- A button, so nothing beneath the panel can take the click.
	local card = new("TextButton", { Bg = "Background", Position = Offset(1, 1), Size = Dim2(1, -2, 0, 0), Radius = Metrics.PopupRadius, Border = "Outline" }, content)
	addShadow(card, "Large")
	local body = new("Frame", { Position = Offset(Metrics.Pad - 1, -1), Size = Dim2(1, -(Metrics.Pad - 1) * 2, 1, 2) }, card)
	-- Section:Layout sizes a section's Root; here the wrapper follows TotalH instead (see Column below).
	local spare = new("Frame", { Name = "Spare", Visible = false }, wrapper)

	panel = setmetatable({
		Window = win, Tab = section.Tab, Name = section.Name, Root = spare, Card = card, Body = body,
		Items = {}, HeaderH = 0, TotalH = 0, CardH = 0, Y = 0, Dragging = false, Dropping = false,
		Absent = item.Absent, IsPanel = true, Owner = owner, OwnerItem = item, OwnerSection = section, Frame = wrapper, Cog = cog, Slide = 0,
		FlagPrefix = owner.Flag or (section.Tab.Name .. "/" .. section.Name .. "/" .. tostring(name)),
	}, Section)
	panel.Column = { Layout = function() wrapper.Size = Offset(panelWidth(), panel.TotalH) end }
	panel.Fader = newGroupFader(wrapper, content, 16)
	-- Search shows "Tab / Section / Glow" for everything in the panel.
	function panel:_item(...)
		local entry = Section._item(self, ...)
		entry.Group = name
		-- Elements size themselves to the panel, not the column (see trackWidth).
		entry.CellWidth = panelWidth() - Metrics.Pad * 2
		return entry
	end

	-- Hangs below the cog, or above it when there's no room underneath, and moves with it.
	function panel.Follow()
		local p, s = cog.AbsolutePosition, cog.AbsoluteSize
		local viewport, size = win.Screen.AbsoluteSize, wrapper.AbsoluteSize
		local below = toLayer(Vec2(p.X - 8, p.Y + s.Y + Metrics.Pad))
		local y = below.Y
		if y + size.Y > viewport.Y - 8 then
			local above = toLayer(Vec2(p.X, p.Y - Metrics.Pad)).Y - size.Y
			if above >= 8 then y = above end
		end
		local x = math.clamp(floor(below.X), 8, math.max(8, viewport.X - size.X - 8))
		y = math.clamp(floor(y), 8, math.max(8, viewport.Y - size.Y - 8))
		local goal = Offset(x, y + round(panel.Slide))
		if wrapper.Position ~= goal then wrapper.Position = goal end
	end

	-- Shut once its cog scrolls out of the column, is folded away or is hidden.
	function panel.InView()
		if not isShown(cog) then return false end
		local column = section.Column
		local scroll = column and column.Scroll
		if not scroll then return true end
		local y, top = cog.AbsolutePosition.Y, scroll.AbsolutePosition.Y
		return y + cog.AbsoluteSize.Y > top and y < top + scroll.AbsoluteSize.Y
	end

	function panel.Paint() icon.Update("Fast") end

	hoverable(cog, function() hovering = true; panel.Paint() end, function() hovering = false; panel.Paint() end)
	cog.MouseButton1Click:Connect(function()
		if win.ShownPanel == panel then win:CloseSettings() else win:OpenSettings(panel) end
	end)
	-- Runs before the resize jobs of the panel's own elements, which were added after it.
	table.insert(win.ResizeJobs, function()
		wrapper.Size = Offset(panelWidth(), panel.TotalH)
		for _, entry in panel.Items do entry.CellWidth = panelWidth() - Metrics.Pad * 2 end
	end)
	panel:Layout(false)
	owner.Panel = panel
	-- the panel is outside the tab's page, so the tab keeps a list of them for when it is removed
	section.Tab.Panels = section.Tab.Panels or {}
	table.insert(section.Tab.Panels, panel)
	return panel
end

function Section:Toggle(options)
	local win, name, section = self.Window, options.Name, self
	local item = self:_item(Metrics.Row, "Toggle", name)
	local toggle = { Value = options.Default == true, Item = item, Callback = options.Callback }
	local hit = new("TextButton", { Position = Offset(0, -3), Size = Dim2(1, 0, 1, 6) }, item.Frame)
	local hovering = false
	local text = label(item.Frame, {
		Text = name, Truncate = Enum.TextTruncate.AtEnd,
		Fg = function()
			if toggle.Value then return Current.Text end
			return hovering and Current.InactiveText:Lerp(Current.Text, 0.45) or Current.InactiveText
		end,
	})
	item.Label = text
	local track = new("Frame", {
		Bg = function()
			if not toggle.Value then return Current.Element end
			return options.Warning and Color3.fromRGB(236, 170, 72) or Current.Accent
		end,
		Size = Offset(Metrics.ToggleW - 2, Metrics.ToggleH - 2), Radius = FULL, Border = "Outline",
	}, item.Frame)
	addGradient(track)
	local knob = new("Frame", {
		Bg = function() return toggle.Value and Current.Text or Current.InactiveText end,
		Size = Offset(Metrics.ToggleKnob, Metrics.ToggleKnob), Radius = FULL,
	}, track)
	addSlot(item, track, Metrics.ToggleW, Metrics.ToggleH, 0)

	local function render(animated)
		local x = toggle.Value and Metrics.ToggleW - 2 - Metrics.ToggleKnob - 2 or 2
		place(knob, "Position", Offset(x, 2), animated, "Knob")
		local preset = animated and "Fast" or false
		refresh(track, preset); refresh(knob, preset); refresh(text, preset)
	end
	local function syncHotkey()
		if toggle.Keybind then win:SetHotkeyActive(toggle.Keybind, toggle.Value) end
	end

	function toggle:Set(value, silent)
		value = value == true
		if value == toggle.Value then return end
		toggle.Value = value
		render(true)
		syncHotkey()
		-- a warning with words of its own says them; the others share one notice, shown once
		if value and type(options.Warning) == "string" then
			win:Notify({ Text = options.Warning, Icon = "info", Color = Color3.fromRGB(236, 170, 72) })
		elseif value and options.Warning and not win.WarningShown then
			win.WarningShown = true
			win:Notify({ Text = "Amber features can be detected or rubberband you.", Icon = "info", Color = Color3.fromRGB(236, 170, 72) })
		end
		if not silent then changed(toggle, value) end
	end

	hoverable(hit, function()
		hovering = true
		refresh(text)
	end, function()
		hovering = false
		refresh(text)
	end)
	hit.MouseButton1Click:Connect(function() toggle:Set(not toggle.Value) end)

	local hotkeyName = options.KeybindName or (name == "Enabled" and self.Name) or name
	options.KeybindName = hotkeyName
	toggle.Keybind, toggle.Color = addInlineControls(self, item, options, hotkeyName, true)
	if toggle.Keybind then
		toggle.Keybind.OnPress = function()
			if toggle.Keybind.Mode == "Hold" then toggle:Set(true) else toggle:Set(not toggle.Value) end
		end
		toggle.Keybind.OnRelease = function()
			if toggle.Keybind.Mode == "Hold" then toggle:Set(false) end
		end
		toggle.Keybind.OnKeyChanged = syncHotkey
	end
	render(false)
	syncHotkey()
	addDescription(self, item, toggle, options.Description)
	local flag = register(self, toggle, options, item)
	if flag and toggle.Keybind then
		win.Flags[flag .. "/Key"] = toggle.Keybind
		claimFlag(win, flag .. "/Key", toggle.Keybind)
	end
	if flag and toggle.Color then
		win.Flags[flag .. "/Color"] = toggle.Color
		claimFlag(win, flag .. "/Color", toggle.Color)
	end
	-- Settings: a cog that opens a panel of extra elements. Settings = function(panel) ... end works too.
	function toggle:Settings(settings) return elementPanel(section, toggle, item, name, settings) end
	if type(options.Settings) == "function" then options.Settings(toggle:Settings()) end
	return toggle
end

function Section:Label(options)
	local name = options.Name or options.Text
	local item = self:_item(Metrics.Row, "Label", name, false)
	local text = label(item.Frame, { Text = name, Truncate = Enum.TextTruncate.AtEnd })
	item.Label = text
	local object = { Item = item, Instance = text }
	function object:Set(value) setText(text, value) end
	object.Keybind, object.Color = addInlineControls(self, item, options, name)
	addDescription(self, item, object, options.Description)
	local section = self
	function object:Settings(settings) return elementPanel(section, object, item, name, settings) end
	if type(options.Settings) == "function" then options.Settings(object:Settings()) end
	return object
end

-- A plain bar, or with text ("Notifications") a heading whose bar runs from the text to the edge.
function Section:Divider(options)
	if type(options) == "string" then options = { Text = options } end
	local caption = options and (options.Text or options.Name)
	if caption == "" then caption = nil end
	local height = caption and Metrics.Row or Metrics.DividerH
	local item = self:_item(height, "Divider", nil, false)
	local barY = floor((height - Metrics.DividerH) / 2)
	local bar = new("Frame", { Bg = "Element", Position = Offset(1, barY + 1), Size = Dim2(1, -2, 0, Metrics.DividerH - 2), Radius = FULL, Border = "Outline" }, item.Frame)
	local object = { Item = item, Bar = bar }
	if caption then
		local text = label(item.Frame, { Text = caption, Fg = "InactiveText", Weight = Enum.FontWeight.SemiBold })
		object.Instance = text
		-- The bar starts a gap after the text, measured from its own bounds so a late layout or a
		-- font change moves it too.
		local function fit()
			local left = math.ceil(text.TextBounds.X) + Metrics.Gap + 2
			text.Size = Offset(left, Metrics.Row)
			bar.Position = Offset(left + 1, barY + 1)
			bar.Size = Dim2(1, -left - 2, 0, Metrics.DividerH - 2)
		end
		text:GetPropertyChangedSignal("TextBounds"):Connect(fit)
		fit()
		function object:Set(value)
			setText(text, value)
			fit()
		end
	end
	return object
end

function Section:Keybind(options)
	local item = self:_item(Metrics.Row, "Keybind", options.Name)
	item.Label = label(item.Frame, { Text = options.Name, Truncate = Enum.TextTruncate.AtEnd })
	local object = attachKeybind(self, item, { Key = options.Default, Mode = options.Mode, Name = options.Name, OnPress = options.Callback })
	object.Item = item
	addDescription(self, item, object, options.Description)
	register(self, object, options, item)
	return object
end

function Section:Colorpicker(options)
	local item = self:_item(Metrics.Row, "Colorpicker", options.Name, options.Indexed)
	item.Label = label(item.Frame, { Text = options.Name, Truncate = Enum.TextTruncate.AtEnd })
	local object = attachColor(self, item, options)
	object.Item = item
	addDescription(self, item, object, options.Description)
	register(self, object, options, item)
	return object
end

-- The width an element has to draw in: the column's, or its cell's when it sits in a Row.
local function trackWidth(win, item)
	if item and item.CellWidth then return item.CellWidth - 2 end
	local tab = item and item.Section and item.Section.Tab
	local width = tab and tab.Wide and win.ColumnW * 2 + Metrics.Pad or win.ColumnW
	return width - Metrics.Pad * 2 - 2
end

local function makeTrack(parent)
	local track = new("Frame", {
		Bg = "Element", Position = Offset(1, Metrics.TrackY + 1), Size = Dim2(1, -2, 0, Metrics.TrackH - 2),
		Radius = FULL, Border = "Outline",
	}, parent)
	addGradient(track)
	local fill = new("Frame", { Name = "Fill", Bg = "Accent", Radius = FULL, Size = Dim2(0, 0, 1, 0) }, track)
	addGradient(fill)
	local hit = new("TextButton", { Position = Offset(-4, Metrics.Row), Size = Dim2(1, 8, 0, Metrics.Row + 1), ZIndex = 4 }, parent)
	return track, fill, hit
end

local function makeKnob(track)
	return new("Frame", { Name = "Knob", Bg = "Text", Size = Offset(Metrics.Knob, Metrics.Knob), Radius = FULL, ZIndex = 3 }, track)
end

local function knobPixels(alpha, width)
	return round(Metrics.TrackInset + alpha * (width - Metrics.TrackInset * 2))
end

-- Pixel positions keep the knob centred exactly: the same overhang above and below the track.
local function placeKnob(knob, pixels, animated)
	place(knob, "Position", Offset(pixels - floor(Metrics.Knob / 2), floor((Metrics.TrackH - 2 - Metrics.Knob) / 2)), animated, "Follow")
end

local function alphaAt(track, point)
	local inset = Metrics.TrackInset
	return clamp01((point.X - track.AbsolutePosition.X - inset) / (track.AbsoluteSize.X - inset * 2))
end

function Section:Slider(options)
	local item = self:_item(Metrics.SliderH, "Slider", options.Name)
	local caption = label(item.Frame, { Text = options.Name, Truncate = Enum.TextTruncate.AtEnd })
	item.Caption = caption -- its width follows the value box, not the inline slots
	local minimum, maximum = options.Min or 0, options.Max or 100
	local decimals, suffix = options.Decimals or 0, options.Suffix or ""
	local slider = { Value = minimum, Item = item, Callback = options.Callback }
	function slider.Display() return formatNumber(slider.Value, decimals) .. suffix end
	local chip, chipText = makeChip(item.Frame, "", true, Metrics.ValueChipH)
	chip.Position = Dim2(1, -1, 0, 0)
	local apply, fit = fitChip(chip, chipText, 24, function(width) caption.Size = Dim2(1, -(width + Metrics.Gap), 0, Metrics.Row) end)
	local track, fill, hit = makeTrack(item.Frame)
	local knob = makeKnob(track)

	local function render(animated)
		local alpha = maximum == minimum and 0 or (slider.Value - minimum) / (maximum - minimum)
		local pixels = knobPixels(alpha, trackWidth(self.Window, item))
		placeKnob(knob, pixels, animated)
		place(fill, "Size", Dim2(0, pixels, 1, 0), animated, "Follow")
	end

	function slider:Set(value, silent, animated)
		local step = 10 ^ -decimals
		value = math.clamp(floor(value / step + 0.5) * step, minimum, maximum)
		local moved = value ~= slider.Value
		slider.Value = value
		setText(chipText, formatNumber(value, decimals) .. suffix)
		render(animated ~= false)
		if moved and not silent then changed(slider, value) end
	end

	makeEditable(chip, chipText, function() return formatNumber(slider.Value, decimals) end, function(number) slider:Set(number) end, apply, fit)

	local function fromMouse(point)
		slider:Set(minimum + (maximum - minimum) * alphaAt(track, point))
	end
	hit.InputBegan:Connect(function(input)
		if not isClick(input) then return end
		fromMouse(mousePos())
		beginDrag(fromMouse)
	end)

	table.insert(self.Window.ResizeJobs, function() render(false) end)
	slider:Set(options.Default or minimum, true, false)
	addDescription(self, item, slider, options.Description)
	register(self, slider, options, item)
	return slider
end

function Section:RangeSlider(options)
	local item = self:_item(Metrics.SliderH, "Range Slider", options.Name)
	local caption = label(item.Frame, { Text = options.Name, Truncate = Enum.TextTruncate.AtEnd })
	item.Caption = caption -- its width follows the value box, not the inline slots
	local minimum, maximum = options.Min or 0, options.Max or 100
	local decimals, suffix = options.Decimals or 0, options.Suffix or ""
	local default = options.Default or { minimum, maximum }
	local range = { Value = { default[1], default[2] }, Item = item, Callback = options.Callback }
	function range.Display() return formatNumber(range.Value[1], decimals) .. " - " .. formatNumber(range.Value[2], decimals) .. suffix end
	local highChip, highText = makeChip(item.Frame, "", true, Metrics.ValueChipH)
	local lowChip, lowText = makeChip(item.Frame, "", true, Metrics.ValueChipH)
	highChip.Position = Dim2(1, -1, 0, 0)
	local highWidth, lowWidth = 24, 24
	local function layoutChips()
		lowChip.Position = Dim2(1, -(highWidth + Metrics.ChipGap + 1), 0, 0)
		caption.Size = Dim2(1, -(highWidth + lowWidth + Metrics.ChipGap + Metrics.Gap), 0, Metrics.Row)
	end
	local applyHigh, fitHigh = fitChip(highChip, highText, 24, function(width) highWidth = width; layoutChips() end)
	local applyLow, fitLow = fitChip(lowChip, lowText, 24, function(width) lowWidth = width; layoutChips() end)
	local track, fill, hit = makeTrack(item.Frame)
	local lowKnob, highKnob = makeKnob(track), makeKnob(track)

	local function alphaOf(value)
		if maximum == minimum then return 0 end
		return (value - minimum) / (maximum - minimum)
	end

	local function render(animated)
		local width = trackWidth(self.Window, item)
		local low, high = knobPixels(alphaOf(range.Value[1]), width), knobPixels(alphaOf(range.Value[2]), width)
		placeKnob(lowKnob, low, animated)
		placeKnob(highKnob, high, animated)
		place(fill, "Position", Dim2(0, low, 0, 0), animated, "Follow")
		place(fill, "Size", Dim2(0, high - low, 1, 0), animated, "Follow")
	end

	local function snapped(value)
		local step = 10 ^ -decimals
		return math.clamp(floor(value / step + 0.5) * step, minimum, maximum)
	end

	function range:Set(value, silent, animated)
		local first, second = snapped(value[1]), snapped(value[2])
		range.Value = { math.min(first, second), math.max(first, second) }
		setText(lowText, formatNumber(range.Value[1], decimals) .. suffix)
		setText(highText, formatNumber(range.Value[2], decimals) .. suffix)
		render(animated ~= false)
		if not silent then changed(range, range.Value) end
	end


	makeEditable(lowChip, lowText, function() return formatNumber(range.Value[1], decimals) end, function(number)
		range:Set({ math.min(snapped(number), range.Value[2]), range.Value[2] })
	end, applyLow, fitLow)
	makeEditable(highChip, highText, function() return formatNumber(range.Value[2], decimals) end, function(number)
		range:Set({ range.Value[1], math.max(snapped(number), range.Value[1]) })
	end, applyHigh, fitHigh)

	local active = 1
	local function valueAt(point)
		return snapped(minimum + (maximum - minimum) * alphaAt(track, point))
	end
	local function fromMouse(point)
		local value, nextValue = valueAt(point), { range.Value[1], range.Value[2] }
		if active == 1 then
			nextValue[1] = math.min(value, nextValue[2])
		else
			nextValue[2] = math.max(value, nextValue[1])
		end
		-- Every frame of a drag lands here; the callback should only hear about real changes.
		if nextValue[1] == range.Value[1] and nextValue[2] == range.Value[2] then return end
		range:Set(nextValue)
	end
	hit.InputBegan:Connect(function(input)
		if not isClick(input) then return end
		local point = mousePos()
		local value = valueAt(point)
		active = math.abs(value - range.Value[1]) <= math.abs(value - range.Value[2]) and 1 or 2
		fromMouse(point)
		beginDrag(fromMouse)
	end)

	table.insert(self.Window.ResizeJobs, function() render(false) end)
	range:Set(range.Value, true, false)
	addDescription(self, item, range, options.Description)
	register(self, range, options, item)
	return range
end

-- Number: a stepper, [-] value [+]. Holding a button repeats after a delay and speeds up the longer it's
-- held. Click the value to type one; the wheel over the stepper steps too (see Window.WheelTargets).
local HOLD_DELAY, HOLD_SLOW, HOLD_FAST, HOLD_RAMP = 0.4, 0.12, 0.03, 1.6

-- Decimal places a step needs: 1 -> 0, 0.25 -> 2.
local function decimalsOf(step)
	local text = string.format("%.6f", step)
	text = string.gsub(text, "0+$", "")
	local dot = string.find(text, ".", 1, true)
	return dot and #text - dot or 0
end

function Section:Number(options)
	local win = self.Window
	local item = self:_item(Metrics.Row, "Number", options.Name)
	item.Label = label(item.Frame, { Text = options.Name, Truncate = Enum.TextTruncate.AtEnd })
	local minimum, maximum = options.Min or -math.huge, options.Max or math.huge
	local stepSize = options.Step or 1
	local decimals, suffix = options.Decimals or decimalsOf(stepSize), options.Suffix or ""
	local number = { Value = 0, Item = item, Callback = options.Callback }
	function number.Display() return formatNumber(number.Value, decimals) .. suffix end

	local button = Metrics.ChipH - 2
	local group = new("Frame", { Size = Offset(60, button) }, item.Frame)
	local slot = addSlot(item, group, 60, Metrics.ChipH, Metrics.Gap)
	local minusChip, minusText = makeChip(group, "-")
	local valueChip, valueText = makeChip(group, "")
	local plusChip, plusText = makeChip(group, "+")

	local function layout(valueOuter)
		local valueX = button + 2 + Metrics.ChipGap
		local plusX = valueX + valueOuter + Metrics.ChipGap
		minusChip.Position = Offset(0, 0)
		valueChip.Position = Offset(valueX, 0)
		plusChip.Position = Offset(plusX, 0)
		group.Size = Offset(plusX + button, button)
		slot.Width = plusX + button + 2
		layoutSlots(item)
	end

	local function stepButton(chip, text)
		chip.Size = Offset(button, button)
		local function center()
			text.Position = Offset(floor((button - math.ceil(text.TextBounds.X)) / 2), text.Position.Y.Offset)
		end
		text:GetPropertyChangedSignal("TextBounds"):Connect(center)
		center()
		local hit = new("TextButton", { Size = Dim2(1, 0, 1, 0), ZIndex = 2 }, chip)
		interactive(chip, "Element", nil, nil, hit)
		return hit
	end
	local minusHit, plusHit = stepButton(minusChip, minusText), stepButton(plusChip, plusText)

	local apply, fit = fitChip(valueChip, valueText, 32, layout)

	function number:Set(value, silent)
		value = tonumber(value)
		if not value or value ~= value then return end
		local scale = 10 ^ decimals
		value = math.clamp(floor(value * scale + 0.5) / scale, minimum, maximum)
		local moved = value ~= number.Value
		number.Value = value
		setText(valueText, number.Display())
		if moved and not silent then changed(number, value) end
	end

	local function stepBy(direction)
		number:Set(number.Value + direction * stepSize)
	end

	makeEditable(valueChip, valueText, function() return formatNumber(number.Value, decimals) end, function(typed) number:Set(typed) end, apply, fit)

	-- One step on press, then repeats until the button is released.
	local function press(direction)
		stepBy(direction)
		local held, nextAt = 0, HOLD_DELAY
		beginDrag(nil, nil, function(_, dt)
			held += dt
			while held >= nextAt do
				stepBy(direction)
				nextAt += HOLD_SLOW + (HOLD_FAST - HOLD_SLOW) * clamp01((held - HOLD_DELAY) / HOLD_RAMP)
			end
		end)
	end
	minusHit.InputBegan:Connect(function(input) if isClick(input) then press(-1) end end)
	plusHit.InputBegan:Connect(function(input) if isClick(input) then press(1) end end)

	-- The window offers the wheel to these first, so it steps the number instead of scrolling the column.
	win:_onWheel(item, function(point, direction)
		if not item.Visible or self.Collapsed == true or self.Tab ~= win.CurrentTab or not inside(group, point, 1) then return false end
		stepBy(direction > 0 and 1 or -1)
		return true
	end)

	number:Set(options.Default or 0, true)
	addDescription(self, item, number, options.Description)
	register(self, number, options, item)
	return number
end

-- A dropdown value in any shape people pass: "A", { "A", "B" } or { A = true, B = true }.
local function optionList(value)
	if value == nil then return {} end
	if type(value) ~= "table" then return { value } end
	local list = {}
	for key, item in value do
		if type(key) == "number" then
			table.insert(list, item)
		elseif item == true then
			table.insert(list, key)
		end
	end
	return list
end

-- The option list is its own floating panel above the UI, so opening it never moves the section.
local function buildDropdown(win, parent, options)
	local dropdown = {
		Options = options.Options or {}, Multi = options.Multi == true, Open = false,
		Value = nil, Callback = options.Callback,
	}
	if dropdown.Multi then
		dropdown.Value = {}
		for _, value in optionList(options.Default) do dropdown.Value[value] = true end
	else
		dropdown.Value = optionList(options.Default)[1]
	end

	local input = new("TextButton", {
		Position = Offset(1, (options.Y or 0) + 1), Size = Dim2(1, -2, 0, Metrics.InputH - 2), Radius = Metrics.Radius, BackgroundTransparency = 0,
	}, parent)
	interactive(input, "Element")
	addGradient(input)
	local stroke = new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1 }, input)
	bind(stroke, "Color", function() return dropdown.Open and Current.Accent or Current.Outline end)
	local value = label(input, { Fg = "InactiveText", TextSize = 13, X = 7, RowH = Metrics.InputH - 2, Right = 28, Truncate = Enum.TextTruncate.AtEnd })
	makeIcon(input, "layout", 14, "InactiveText", "Element", { AnchorPoint = Vec2(1, 0), Position = Dim2(1, -5, 0, 5) })

	local panel = new("TextButton", { Bg = "Background", BackgroundTransparency = 1, Radius = Metrics.Radius, Visible = false, Size = Offset(10, 0) }, win.Dropdowns)
	local panelStroke = new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1, Transparency = 1 }, panel)
	bind(panelStroke, "Color", "Outline")
	local list = new("ScrollingFrame", { Size = Dim2(1, 0, 1, 0), ScrollBarThickness = 0, CanvasSize = Offset(0, 0) }, panel)
	local rows, panelH, flipped = {}, 0, false
	local stale = false -- the options have changed since the rows were made
	local emptyText = label(panel, { Fg = "InactiveText", Text = options.Empty or "No options", TextSize = 13, X = 9, RowH = Metrics.ListRowH, Right = 8, TextTransparency = 1 })
	dropdown.Reveal = 0

	local function isSelected(option)
		if dropdown.Multi then return dropdown.Value[option] == true end
		return dropdown.Value == option
	end

	local function caption()
		if not dropdown.Multi then return dropdown.Value and tostring(dropdown.Value) or "None" end
		local names = {}
		for _, option in dropdown.Options do
			if dropdown.Value[option] then table.insert(names, tostring(option)) end
		end
		return #names > 0 and table.concat(names, ", ") or "None"
	end

	-- Selection, hover and the panel's reveal are separate numbers combined on every write.
	-- Nothing stores a transparency to restore later, so interrupted animations can't leave stale rows.
	local function applyRow(row)
		local reveal = dropdown.Reveal
		row.Button.BackgroundTransparency = 1 - math.max(row.Sel, row.Hov) * reveal
		row.Bar.BackgroundTransparency = 1 - row.Sel * reveal
		row.Text.TextTransparency = 1 - reveal
	end

	local function applyReveal()
		local reveal = dropdown.Reveal
		panel.BackgroundTransparency = 1 - reveal
		panelStroke.Transparency = 1 - reveal
		emptyText.TextTransparency = 1 - reveal
		for _, row in rows do applyRow(row) end
	end

	local function paint(animated)
		local preset = animated and "Fast" or false
		for _, row in rows do
			local selected = isSelected(row.Option)
			if animated then
				animate(row, "Sel", selected and 1 or 0, "Fast", { Step = function() applyRow(row) end })
			else
				snap(row, "Sel", selected and 1 or 0)
				applyRow(row)
			end
			place(row.Text, "Position", Offset(selected and 17 or 8, row.TextY), animated, "Smooth")
			refresh(row.Text, preset)
			refresh(row.Button, preset)
		end
		setText(value, caption())
	end

	-- The rows of a closed list wait until it is opened: most lists never are, and one that follows the players in the
	-- server changes far more often than it is looked at.
	local function rebuild()
		for _, row in rows do row.Button:Destroy() end
		rows = {}
		local count = #dropdown.Options
		list.CanvasSize = Offset(0, count * Metrics.ListRowH)
		emptyText.Visible = count == 0
		stale = not panel.Visible
		if stale then
			setText(value, caption())
			return
		end
		for index, option in dropdown.Options do
			local row = { Option = option, Sel = 0, Hov = 0, Hovering = false }
			row.Button = new("TextButton", {
				Bg = function() return row.Hovering and Current.Inline or Current.Tab end,
				BackgroundTransparency = 1, Position = Offset(0, (index - 1) * Metrics.ListRowH), Size = Dim2(1, 0, 0, Metrics.ListRowH),
				Radius = (index == 1 or index == count) and Metrics.Radius or nil,
			}, list)
			row.Bar = new("Frame", { Bg = "Accent", BackgroundTransparency = 1, Position = Offset(7, 6), Size = Offset(2, 12) }, row.Button)
			row.Text = label(row.Button, {
				Text = tostring(option), X = 8, TextSize = 13, RowH = Metrics.ListRowH, Right = 18, Truncate = Enum.TextTruncate.AtEnd, TextTransparency = 1,
				Fg = function() return isSelected(option) and Current.Text or Current.InactiveText end,
			})
			row.TextY = row.Text.Position.Y.Offset
			local function step() applyRow(row) end
			hoverable(row.Button, function()
				row.Hovering = true
				refresh(row.Button)
				animate(row, "Hov", 1, "Fast", { Step = step })
			end, function()
				row.Hovering = false
				refresh(row.Button)
				animate(row, "Hov", 0, "Fast", { Step = step })
			end)
			row.Button.MouseButton1Click:Connect(function()
				if dropdown.Multi then
					dropdown.Value[option] = not dropdown.Value[option] or nil
					paint(true)
					changed(dropdown, dropdown.Value)
				else
					dropdown:Set(option)
					dropdown:Toggle(false)
				end
			end)
			table.insert(rows, row)
		end
		paint(false)
	end

	local function measure()
		panelH = math.clamp(#dropdown.Options, 1, options.MaxRows or 10) * Metrics.ListRowH
	end

	-- Called each frame while open, so the panel stays attached while the page scrolls or the window moves.
	local function follow()
		local p, s = input.AbsolutePosition, input.AbsoluteSize
		local screen = win.Screen.AbsolutePosition.Y + win.Screen.AbsoluteSize.Y
		flipped = p.Y + s.Y + 6 + panelH > screen - 8 and p.Y - 6 - panelH > win.Screen.AbsolutePosition.Y + 8
		local goal = toLayer(Vec2(p.X, flipped and p.Y - 6 or p.Y + s.Y + 6))
		panel.AnchorPoint = flipped and Vec2(0, 1) or Vec2(0, 0)
		panel.Position = Offset(goal.X, goal.Y)
	end
	dropdown.Follow = follow

	dropdown.Display = caption

	function dropdown:Toggle(open)
		if open == nil then open = not dropdown.Open end
		if open == dropdown.Open then return end
		dropdown.Open = open
		refresh(stroke)
		local width = input.AbsoluteSize.X
		if open then
			if win.OpenDropdown and win.OpenDropdown ~= dropdown then win.OpenDropdown:Toggle(false) end
			win.OpenDropdown = dropdown
			measure()
			follow()
			panel.Visible = true
			if stale then rebuild() end
			panel.Size = Offset(width, panelH)
			animate(dropdown, "Reveal", 1, "Fast", { Step = applyReveal })
			local selectedIndex = not dropdown.Multi and table.find(dropdown.Options, dropdown.Value)
			local furthest = math.max(0, #dropdown.Options * Metrics.ListRowH - panelH)
			list.CanvasPosition = Vec2(0, selectedIndex and math.clamp(floor((selectedIndex - 1) * Metrics.ListRowH - (panelH - Metrics.ListRowH) / 2), 0, furthest) or 0)
			for index, row in rows do
				local y = (index - 1) * Metrics.ListRowH
				row.Button.Position = Offset(0, y + 6)
				task.delay(math.min(index, 10) * 0.012, function()
					if row.Button.Parent then place(row.Button, "Position", Offset(0, y), dropdown.Open, "Smooth") end
				end)
			end
		else
			if win.OpenDropdown == dropdown then win.OpenDropdown = nil end
			animate(dropdown, "Reveal", 0, "Fast", {
				Step = applyReveal,
				Done = function() panel.Visible = false end,
			})
		end
	end

	function dropdown:Set(newValue, silent)
		if dropdown.Multi then
			dropdown.Value = {}
			for _, option in optionList(newValue) do dropdown.Value[option] = true end
		else
			dropdown.Value = optionList(newValue)[1]
		end
		paint(true)
		if not silent then changed(dropdown, dropdown.Value) end
	end

	function dropdown:SetOptions(newOptions)
		dropdown.Options = newOptions
		rebuild()
		if dropdown.Open then
			measure()
			panel.Size = Offset(input.AbsoluteSize.X, panelH)
		end
	end

	dropdown.Input, dropdown.Panel = input, panel
	-- the list is outside the element's row, so it is taken away with it
	input.Destroying:Once(function()
		forget(dropdown)
		panel:Destroy()
	end)
	input.MouseButton1Click:Connect(function()
		-- The press that closes an open list must not reopen it on release.
		if win.DropdownClosedBy == input and os.clock() - win.DropdownClosedAt < 0.25 then return end
		dropdown:Toggle()
	end)
	rebuild()
	return dropdown
end

function Section:Dropdown(options)
	local item = self:_item(Metrics.DropdownH, "Dropdown", options.Name)
	label(item.Frame, { Text = options.Name, Truncate = Enum.TextTruncate.AtEnd })
	options.Y = Metrics.DropdownH - Metrics.InputH
	local dropdown = buildDropdown(self.Window, item.Frame, options)
	dropdown.Item = item
	addDescription(self, item, dropdown, options.Description)
	register(self, dropdown, options, item)
	return dropdown
end

-- A titled group of pill buttons that wrap onto as many rows as they need. Several can be on at
-- once (Multi, the default) or just one. Each pill is also its own search result.
function Section:Chips(options)
	local win, section, name = self.Window, self, options.Name
	local item = self:_item(Metrics.Row, "Chips", name)
	local multi = options.Multi ~= false
	local stretch = options.Stretch ~= false
	local object = { Item = item, Multi = multi, Options = options.Options or {}, Callback = options.Callback, Pills = {} }
	local pad, pillH, gap = 7, 22, 4
	local top = name and pad + 16 + 5 or pad
	local box = new("Frame", { Bg = "Inline", Position = Offset(1, 1), Size = Dim2(1, -2, 1, -2), Radius = Metrics.Radius, Border = "Outline" }, item.Frame)
	if name then
		label(box, { Text = name, X = pad, Y = pad - 1, RowH = 16, Right = pad, Truncate = Enum.TextTruncate.AtEnd })
	end

	if multi then
		object.Value = {}
		for _, option in optionList(options.Default) do object.Value[option] = true end
	else
		object.Value = optionList(options.Default)[1]
	end

	function object:IsSelected(option)
		if multi then return object.Value[option] == true end
		return object.Value == option
	end

	function object.Display()
		local names = {}
		for _, option in object.Options do
			if object:IsSelected(option) then table.insert(names, tostring(option)) end
		end
		return #names > 0 and table.concat(names, ", ") or "None"
	end

	local function paintPill(pill, preset)
		refresh(pill.Button, preset)
		refresh(pill.Stroke, preset)
		refresh(pill.Text, preset)
	end

	local function paint(animated)
		for _, pill in object.Pills do paintPill(pill, animated and "Fast" or false) end
	end

	-- Pills are sized from their own label's TextBounds. Roblox can lay text out a frame late; the
	-- label's TextBounds signal then arrives and the pills are placed again.
	local layout
	local layoutQueued = false
	local function queueLayout()
		if layoutQueued then return end
		layoutQueued = true
		task.defer(function()
			layoutQueued = false
			if box.Parent then layout(false) end
		end)
	end

	function layout(animated)
		local room = trackWidth(win, item) - pad * 2
		-- Pills wrap onto rows by their natural width. With Stretch (the default) every row is then
		-- widened to fill the group, the spare room shared evenly and each label centred, so rows end
		-- flush instead of ragged and a pill left alone on a row doesn't sit in empty space.
		local rows, current, used = {}, nil, 0
		for _, pill in object.Pills do
			local natural = math.ceil(pill.Text.TextBounds.X) + 14
			pill.Natural = natural
			local width = math.min(natural, room)
			if not current or (used > 0 and used + gap + width > room) then
				current, used = {}, 0
				table.insert(rows, current)
			end
			used += (used > 0 and gap or 0) + width
			table.insert(current, pill)
		end
		local y = top
		for index, list in rows do
			local widths, total = {}, 0
			for i, pill in list do
				widths[i] = math.min(pill.Natural, room)
				total += widths[i]
			end
			local spare = stretch and math.max(0, room - total - gap * (#list - 1)) or 0
			local each, extra = floor(spare / #list), spare % #list
			local x = 0
			for i, pill in list do
				-- Whole pixels: the leftover pixels go to the last pills so the row ends flush.
				local width = widths[i] + each + ((i > #list - extra) and 1 or 0)
				pill.Y = y
				pill.Button.ClipsDescendants = pill.Natural > room
				pill.Button.Size = Offset(width - 2, pillH - 2)
				local textW = pill.Natural - 14
				local textX = pill.Natural > room and 6 or floor((width - 2 - textW) / 2)
				pill.Text.Position = Offset(textX, pill.Text.Position.Y.Offset)
				place(pill.Button, "Position", Offset(pad + x + 1, y + 1), animated, "Smooth")
				x += width + gap
			end
			if index < #rows then y += pillH + gap end
		end
		local inner = #object.Pills > 0 and y + pillH or top - (name and 5 or 0)
		local height = inner + pad + 2
		if height ~= item.Height then
			item.Height = height
			item.Frame.Size = Dim2(1, 0, 0, height)
			section:Layout(animated)
		end
	end

	local function makePill(option)
		local pill = { Option = option, Hover = false, Y = 0 }
		pill.Button = new("TextButton", {
			Bg = function()
				local base = object:IsSelected(option) and Current.Element:Lerp(Current.Accent, 0.14) or Current.Element
				return pill.Hover and base:Lerp(Current.HoveredElement, 0.5) or base
			end,
			Border = function()
				if object:IsSelected(option) then return Current.Accent end
				return pill.Hover and Current.Outline:Lerp(Current.InactiveText, 0.35) or Current.Outline
			end,
			BackgroundTransparency = 0, Radius = Metrics.Radius, Size = Offset(20, pillH - 2), Position = Offset(pad + 1, top + 1),
		}, box)
		pill.Stroke = pill.Button:FindFirstChildOfClass("UIStroke")
		addGradient(pill.Button) -- the same shading as sliders, dropdowns and buttons
		pill.Text = label(pill.Button, {
			-- Not truncated: a truncating label measures its cut-down text, so the pill would shrink
			-- around the ellipsis. A pill wider than the group clips its text instead.
			-- The label is far wider than the pill and never resized with it: a live client can report
			-- TextBounds no wider than the label itself, and a label sized from its own bounds then
			-- stays stuck at whatever width it was first measured at.
			Text = tostring(option), TextSize = 12, X = 6, W = 1000, RowH = pillH - 2,
			Fg = function()
				if object:IsSelected(option) then return Current.Text end
				return pill.Hover and Current.InactiveText:Lerp(Current.Text, 0.45) or Current.InactiveText
			end,
		})
		pill.Text:GetPropertyChangedSignal("TextBounds"):Connect(queueLayout)
		hoverable(pill.Button, function()
			pill.Hover = true
			paintPill(pill, "Fast")
		end, function()
			pill.Hover = false
			paintPill(pill, "Fast")
		end)
		pill.Button.MouseButton1Click:Connect(function()
			if multi then
				object.Value[option] = not object.Value[option] or nil
			elseif object.Value == option then
				return
			else
				object.Value = option
			end
			paint(true)
			changed(object, object.Value)
		end)
		-- The pill's own search entry. Its Y is read when a result is chosen, so it's never stale.
		pill.Entry = setmetatable({ Name = tostring(option), Kind = "Option", Group = name, Section = section, Frame = pill.Button, Option = option }, {
			__index = function(_, key)
				if key == "Y" then return item.Y + 1 + pill.Y end
				if key == "Visible" then return item.Visible end -- hidden with its group
				return nil
			end,
		})
		table.insert(win.Index, pill.Entry)
		win.FlagOwners[pill.Entry] = object
		return pill
	end

	local function build()
		for _, pill in object.Pills do
			local at = table.find(win.Index, pill.Entry)
			if at then table.remove(win.Index, at) end
			win.FlagOwners[pill.Entry] = nil
			pill.Button:Destroy()
		end
		object.Pills = {}
		for _, option in object.Options do table.insert(object.Pills, makePill(option)) end
		paint(false)
	end

	function object:Set(value, silent)
		if multi then
			object.Value = {}
			for _, option in optionList(value) do object.Value[option] = true end
		else
			object.Value = optionList(value)[1]
		end
		paint(true)
		if not silent then changed(object, object.Value) end
	end

	function object:SetOptions(newOptions)
		object.Options = newOptions or {}
		build()
		layout(true)
	end

	build()
	layout(false)
	table.insert(win.ResizeJobs, function() layout(false) end)
	register(self, object, options, item)
	return object
end

function Section:Button(options)
	local item = self:_item(Metrics.ButtonH, "Button", options.Name)
	local win = self.Window
	local button = new("TextButton", { Position = Offset(1, 1), Size = Dim2(1, -2, 0, Metrics.ButtonH - 2), Radius = Metrics.Radius, Border = "Outline", BackgroundTransparency = 0 }, item.Frame)
	interactive(button, "Element", "HoveredElement", "Inline")
	addGradient(button)
	local object = { Item = item, Instance = button, Callback = options.Callback, Armed = false }
	local text, setWidth = centeredLabel(button, trackWidth(win, item), {
		Text = options.Name, TextSize = 13, RowH = Metrics.ButtonH - 2,
		Fg = function() return object.Armed and Current.Accent or Current.Text end,
	})

	-- Confirm = true (or a custom prompt): the first click asks, a second click within
	-- ConfirmTime seconds runs it, and otherwise it quietly resets. While armed the button counts
	-- down: "Confirm? (2.5s)".
	local prompt = options.Confirm == true and "Confirm?" or options.Confirm
	local confirmTime = options.ConfirmTime or 3
	local stroke = button:FindFirstChildOfClass("UIStroke")
	bind(stroke, "Color", function() return object.Armed and Current.Accent or Current.Outline end)

	-- The countdown is its own label, centred from a twin whose digits are all "0". Digits differ in
	-- width, so centring on the live text would nudge it sideways every tenth of a second.
	local countdown, meter
	local width = trackWidth(win, item)
	local function placeCountdown()
		if not countdown then return end
		local inner = width - 12
		countdown.Size = Offset(inner, Metrics.ButtonH - 2)
		meter.Size = countdown.Size
		local shown = math.min(math.ceil(meter.TextBounds.X), inner)
		countdown.Position = Offset(floor((width - shown) / 2), countdown.Position.Y.Offset)
	end
	local function showCountdown(caption)
		if not countdown then
			countdown = label(button, { Text = "", TextSize = 13, RowH = Metrics.ButtonH - 2, Fg = "Accent" })
			meter = label(button, { Text = "", TextSize = 13, RowH = Metrics.ButtonH - 2, TextTransparency = 1 })
			NoFade[meter] = true
			meter:GetPropertyChangedSignal("TextBounds"):Connect(placeCountdown)
		end
		setText(countdown, caption)
		setText(meter, (string.gsub(caption, "%d", "0")))
		placeCountdown()
	end

	table.insert(win.ResizeJobs, function()
		width = trackWidth(win, item)
		setWidth(width)
		placeCountdown()
	end)

	local tick
	local function arm(armed)
		if object.Armed == armed then return end
		object.Armed = armed
		if tick then Jobs[tick] = nil; tick = nil end
		text.Visible = not armed
		if countdown then countdown.Visible = armed end
		refresh(stroke, "Fast")
		refresh(text, "Fast")
		if not armed then return end
		local left, caption = confirmTime, nil
		local function update()
			-- Rounded up to a tenth, so it reads "3.0s" when armed and "0.1s" just before it resets.
			local nextCaption = ("%s (%.1fs)"):format(prompt, math.ceil(math.max(left, 0) * 10 - 1e-6) / 10)
			if nextCaption ~= caption then
				caption = nextCaption
				showCountdown(caption)
			end
		end
		update()
		tick = function(dt)
			left -= dt
			if left <= 0 then arm(false) else update() end
		end
		Jobs[tick] = true
		ensureLoop()
	end
	object.Disarm = function() arm(false) end
	button.Destroying:Once(function()
		if tick then Jobs[tick] = nil; tick = nil end
	end)

	button.MouseButton1Click:Connect(function()
		if prompt and not object.Armed then
			arm(true)
			return
		end
		arm(false)
		fire(object.Callback)
	end)
	return object
end

function Section:Textbox(options)
	local item = self:_item(Metrics.InputH, "Textbox", options.Name or options.Placeholder)
	local frame = new("Frame", { Bg = "Element", Position = Offset(1, 1), Size = Dim2(1, -2, 0, Metrics.InputH - 2), Radius = Metrics.Radius, Border = "Outline" }, item.Frame)
	addGradient(frame)
	local field = animatedInput(frame, {
		Position = Offset(7, 0), Size = Dim2(1, -14, 1, 0), RowH = Metrics.InputH - 2, TextSize = 13,
		Placeholder = options.Placeholder or options.Name or "", Default = options.Default,
	})
	local box = field.Box
	local object = { Item = item, Instance = box, Field = field, Value = box.Text, Callback = options.Callback }
	function object:Set(text, silent)
		box.Text = text
		object.Value = text
		if not silent then changed(object, text) end
	end
	local stroke = frame:FindFirstChildOfClass("UIStroke")
	local focused = false
	bind(stroke, "Color", function() return focused and Current.Accent or Current.Outline end)
	box.Focused:Connect(function() focused = true; refresh(stroke) end)
	box.FocusLost:Connect(function()
		if stillFocused(box) then return end
		focused = false
		refresh(stroke)
		object:Set(box.Text)
	end)
	register(self, object, options, item)
	return object
end

function Section:Listbox(options)
	local height = options.Height or 177
	local item = self:_item(height, "Listbox", options.Name, false)
	local frame = new("ScrollingFrame", {
		Bg = "Inline", Position = Offset(1, 1), Size = Dim2(1, -2, 0, height - 2), Radius = Metrics.Radius, Border = "Outline",
		ScrollBarThickness = 0, CanvasSize = Offset(0, 0),
	}, item.Frame)
	local listbox = { Options = {}, Value = nil, Item = item, Callback = options.Callback }
	addListeners(listbox)
	local rows = {}
	local emptyText = label(frame, { Fg = "InactiveText", Text = options.Empty or "Nothing here yet", TextSize = 13, X = 10, Y = 2, RowH = Metrics.ListRowH, Right = 8 })

	local function paint(animated)
		local preset = animated and "Fast" or false
		for _, row in rows do
			local selected = listbox.Value == row.Option
			refresh(row.Text, preset)
			place(row.Text, "Position", Offset(selected and 17 or 8, row.TextY), animated, "Smooth")
			place(row.Bar, "BackgroundTransparency", selected and 0 or 1, animated, "Fast")
		end
	end

	function listbox:Set(value, silent)
		listbox.Value = value
		paint(true)
		if not silent then changed(listbox, value) end
	end

	function listbox:SetOptions(optionsList)
		for _, row in rows do row.Button:Destroy() end
		rows, listbox.Options = {}, optionsList
		for index, option in optionsList do
			local row = { Option = option }
			row.Button = new("TextButton", {
				Bg = "HoveredElement", BackgroundTransparency = 1, Position = Offset(2, 2 + (index - 1) * Metrics.ListRowH),
				Size = Dim2(1, -4, 0, Metrics.ListRowH), Radius = Metrics.SmallRadius,
			}, frame)
			NoFade[row.Button] = true
			row.Bar = new("Frame", { Bg = "Accent", BackgroundTransparency = 1, Position = Offset(6, 6), Size = Offset(2, 12) }, row.Button)
			row.Text = label(row.Button, {
				Text = option, X = 8, TextSize = 13, RowH = Metrics.ListRowH, Right = 18, Truncate = Enum.TextTruncate.AtEnd,
				Fg = function() return listbox.Value == option and Current.Text or Current.InactiveText end,
			})
			row.TextY = row.Text.Position.Y.Offset
			hoverable(row.Button, function() animate(row.Button, "BackgroundTransparency", 0, "Fast") end, function() animate(row.Button, "BackgroundTransparency", 1, "Fast") end)
			row.Button.MouseButton1Click:Connect(function() listbox:Set(option) end)
			table.insert(rows, row)
		end
		frame.CanvasSize = Offset(0, 4 + #optionsList * Metrics.ListRowH)
		emptyText.Visible = #optionsList == 0
		paint(false)
	end

	listbox:SetOptions(options.Options or {})
	return listbox
end

-- A scrolling grid of cards, each with a picture drawn into its own ViewportFrame.
-- Items are { Key, Name, Color?, Tag?, Note?, Draw?(viewport) }. There are only as many cards as fit in view and a
-- little over: they are moved along as you scroll, so a long list costs no more than a short one.
function Section:Gallery(options)
	local win = self.Window
	local columns, cellH, gap = options.Columns or 4, options.CellHeight or 84, Metrics.Gap
	local height = options.Height or (3 * cellH + 2 * gap)
	local pitch = cellH + gap
	local count = (math.ceil(height / pitch) + 1) * columns
	local item = self:_item(height, "Gallery", options.Name, false)
	local object = { Item = item, Items = {}, Value = nil, Callback = options.Callback }
	addListeners(object)

	local scroll = new("ScrollingFrame", {
		Size = Dim2(1, 0, 1, 0), CanvasSize = Offset(0, 0), ClipsDescendants = true,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, item.Frame)
	scroll.ScrollBarThickness, scroll.ScrollBarImageTransparency = 3, 0
	bind(scroll, "ScrollBarImageColor3", "Accent")
	-- in from the edges so the outlines are not clipped, and clear of the scroll bar
	local grid = new("Frame", { Position = Offset(1, 1), Size = Dim2(1, -8, 0, 0) }, scroll)
	local empty = label(item.Frame, { Fg = "InactiveText", Text = options.Empty or "Nothing here yet", TextSize = 13, X = 10, Y = 8, Right = 8 })

	local cards = {}

	local function paint()
		for _, card in cards do
			refresh(card.Button)
			refresh(card.Stroke)
			refresh(card.Name)
		end
	end

	for index = 1, count do
		local card = { Entry = nil, Hover = false }
		local function chosen() return card.Entry ~= nil and card.Entry.Key == object.Value end

		card.Button = new("TextButton", {
			Bg = function() return card.Hover and Current.HoveredElement or Current.Element end,
			Size = Dim2(1 / columns, -math.ceil(gap * (columns - 1) / columns), 0, cellH),
			Radius = Metrics.CardRadius, Visible = false,
		}, grid)
		card.Stroke = new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1 }, card.Button)
		bind(card.Stroke, "Color", function() return chosen() and Current.Accent or Current.Outline end)
		card.View = new("ViewportFrame", { Position = Offset(4, 9), Size = Dim2(1, -8, 1, -31) }, card.Button)
		card.Name = label(card.Button, {
			X = 8, Y = cellH - 23, TextSize = 11, RowH = 16, Right = 6, Truncate = Enum.TextTruncate.AtEnd,
			Fg = function() return chosen() and Current.Text or Current.InactiveText end,
		})
		card.Tag = label(card.Button, { Fg = "Accent", X = 6, Y = 3, TextSize = 9, RowH = 10, W = 50, Weight = Enum.FontWeight.Bold, ZIndex = 2 })
		card.Note = label(card.Button, { Fg = "InactiveText", X = 6, Y = 3, TextSize = 9, RowH = 10, Right = 6, ZIndex = 2 })
		card.Note.TextXAlignment = Enum.TextXAlignment.Right
		-- the item's own color along the bottom
		card.Bar = new("Frame", { BackgroundTransparency = 0, Position = Dim2(0, 8, 1, -4), Size = Dim2(1, -16, 0, 2), Radius = FULL }, card.Button)

		hoverable(card.Button, function() card.Hover = true; refresh(card.Button) end, function() card.Hover = false; refresh(card.Button) end)
		card.Button.MouseButton1Click:Connect(function()
			if card.Entry then object:Set(card.Entry.Key) end
		end)
		cards[index] = card
	end

	local function fill(card, entry)
		card.Entry = entry
		card.Button.Visible = entry ~= nil
		for _, child in card.View:GetChildren() do child:Destroy() end
		if not entry then return end

		setText(card.Name, entry.Name or "")
		setText(card.Tag, entry.Tag or "")
		setText(card.Note, entry.Note or "")
		card.Bar.Visible = entry.Color ~= nil
		if entry.Color then card.Bar.BackgroundColor3 = entry.Color end
		if entry.Draw then
			local ok, problem = pcall(entry.Draw, card.View)
			if not ok then warn("gallery:", problem) end
		end
		refresh(card.Stroke, false)
		refresh(card.Name, false)
	end

	-- the cards for the rows in view. An item always goes to the same card, so scrolling a row redraws only that row
	local function arrange()
		local first = math.max(0, math.floor(scroll.CanvasPosition.Y / pitch)) * columns
		for index = first + 1, first + count do
			local card = cards[(index - 1) % count + 1]
			local entry = object.Items[index]
			if card.Entry ~= entry then fill(card, entry) end

			if entry then
				local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
				card.Button.Position = Dim2(column / columns, math.ceil(column * gap / columns), 0, row * pitch)
			end
		end
	end
	scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(arrange)

	-- while the pointer is over a grid with more rows than fit, the grid has the wheel and the page stays put
	win:_onWheel(item, function(point)
		if not item.Visible or self.Collapsed == true or self.Tab ~= win.CurrentTab then return false end
		if not inside(scroll, point) or not inside(self.Column.Scroll, point) then return false end
		return scroll.CanvasSize.Y.Offset > height
	end)

	-- a new list starts at the top
	function object:SetItems(items)
		object.Items = items
		for _, card in cards do fill(card, nil) end
		local rows = math.ceil(#items / columns)
		local canvas = math.max(0, rows * pitch - gap + 2)
		grid.Size = Dim2(1, -8, 0, canvas)
		scroll.CanvasSize = Offset(0, canvas)
		scroll.CanvasPosition = Vec2(0, 0)
		empty.Visible = #items == 0
		arrange()
	end

	function object:SetSelected(key)
		object.Value = key
		paint()
	end

	function object:Set(key, silent)
		object:SetSelected(key)
		if not silent then changed(object, key) end
	end

	object:SetItems({})
	return object
end

-- Text that wraps onto as many lines as it needs, with an optional title. Its height follows the
-- text's own TextBounds, so a late layout, a new font or a resize just measures it again.
function Section:Paragraph(options)
	if type(options) == "string" then options = { Text = options } end
	local section, title = self, options.Title
	local item = self:_item(Metrics.Row, "Paragraph", title, false)
	local top = title and Metrics.Row + 3 or 0
	if title then label(item.Frame, { Text = title, Truncate = Enum.TextTruncate.AtEnd }) end
	local body = new("TextLabel", {
		Fg = options.Color and function() return options.Color end or "InactiveText", TextSize = 12, TextWrapped = true,
		Text = options.Text or "", Position = Offset(0, top), Size = Dim2(1, 0, 0, 14),
	}, item.Frame)
	local meter = wrapMeter(body)
	local object = { Item = item, Instance = body }

	local function fit()
		local textH = math.ceil(meter.TextBounds.Y)
		local height = math.max(top + textH, Metrics.Row)
		body.Size = Dim2(1, 0, 0, math.max(textH, 14))
		if height ~= item.Height then
			item.Height = height
			item.Frame.Size = Dim2(1, 0, 0, height)
			section:Layout(false)
		end
	end
	meter:GetPropertyChangedSignal("TextBounds"):Connect(fit)
	-- A narrower column wraps onto more lines; measure again whenever the window is resized too.
	table.insert(self.Window.ResizeJobs, fit)
	fit()

	function object:Set(text)
		setWrapped(body, meter, text)
		fit()
	end
	return object
end

-- Two to five choices side by side in one bar; the selected one carries a highlight that slides.
function Section:Segmented(options)
	local win, name = self.Window, options.Name
	local height = name and Metrics.DropdownH or Metrics.InputH
	local item = self:_item(height, "Segmented", name)
	if name then item.Label = label(item.Frame, { Text = name, Truncate = Enum.TextTruncate.AtEnd }) end
	local barY = height - Metrics.InputH
	local barH = Metrics.InputH - 2
	local bar = new("Frame", { Bg = "Element", Position = Offset(1, barY + 1), Size = Dim2(1, -2, 0, barH), Radius = Metrics.Radius, Border = "Outline" }, item.Frame)
	addGradient(bar)
	local highlight = new("Frame", {
		Bg = function() return Current.Element:Lerp(Current.Accent, 0.22) end, Border = "Accent",
		Radius = Metrics.SmallRadius, Position = Offset(3, 3), Size = Offset(10, barH - 6), Visible = false,
	}, bar)
	local object = { Item = item, Options = options.Options or {}, Value = optionList(options.Default)[1], Callback = options.Callback, Segments = {} }

	-- Segments share the bar equally while every label fits. When some don't, short labels keep just
	-- the room they need and the long ones split what's left, so as little text as possible is cut.
	-- Text is measured by hidden labels that are never resized, because a live client can cap
	-- TextBounds at a label's own width. Edges are whole pixels, so every label lands on the grid.
	local function shares()
		local width, count = trackWidth(win, item), math.max(#object.Options, 1)
		local natural, fixed = {}, {}
		for i = 1, count do
			local segment = object.Segments[i]
			natural[i] = (segment and math.ceil(segment.Meter.TextBounds.X) or 0) + 16
		end
		local room, left = width, count
		local changed = true
		while changed and left > 0 do
			changed = false
			local share = room / left
			for i = 1, count do
				if not fixed[i] and natural[i] <= share then
					fixed[i], room, left, changed = natural[i], room - natural[i], left - 1, true
				end
			end
		end
		local list = {}
		for i = 1, count do list[i] = fixed[i] or room / math.max(left, 1) end
		-- Everything fits: equal widths if the widest label allows it, otherwise each label's own
		-- width plus an even part of the spare room, rather than leaving the spare at the end.
		if left == 0 then
			local widest = 0
			for i = 1, count do widest = math.max(widest, natural[i]) end
			for i = 1, count do list[i] = widest * count <= width and width / count or natural[i] + room / count end
		end
		return list
	end
	local function edges(list, index)
		local before = 0
		for i = 1, index - 1 do before += list[i] end
		return floor(before), floor(before + list[index])
	end

	local function render(animated)
		local list = shares()
		for index, segment in object.Segments do
			local left, right = edges(list, index)
			segment.Button.Position = Offset(left, 0)
			segment.Button.Size = Offset(right - left, barH)
			segment.SetWidth(right - left)
			refresh(segment.Text, animated and "Fast" or false)
		end
		local selected = table.find(object.Options, object.Value)
		if selected then
			local left, right = edges(list, selected)
			local wasHidden = not highlight.Visible
			highlight.Visible = true
			place(highlight, "Position", Offset(left + 3, 3), animated and not wasHidden, "Smooth")
			place(highlight, "Size", Offset(right - left - 6, barH - 6), animated and not wasHidden, "Smooth")
		else
			highlight.Visible = false
		end
	end

	for index, option in object.Options do
		local segment = { Option = option, Hover = false }
		segment.Button = new("TextButton", { Size = Offset(10, barH), ZIndex = 2 }, bar)
		segment.Text, segment.SetWidth = centeredLabel(segment.Button, 10, {
			Text = tostring(option), TextSize = 12, RowH = barH, ZIndex = 2,
			Fg = function()
				if object.Value == option then return Current.Text end
				return segment.Hover and Current.InactiveText:Lerp(Current.Text, 0.45) or Current.InactiveText
			end,
		})
		segment.Meter = label(bar, { Text = tostring(option), TextSize = 12, W = 1000, RowH = barH, TextTransparency = 1 })
		segment.Meter:GetPropertyChangedSignal("TextBounds"):Connect(function() render(false) end)
		hoverable(segment.Button, function() segment.Hover = true; refresh(segment.Text) end, function() segment.Hover = false; refresh(segment.Text) end)
		segment.Button.MouseButton1Click:Connect(function()
			if object.Value == option then return end
			object:Set(option)
		end)
		object.Segments[index] = segment
	end

	function object:Set(value, silent)
		object.Value = optionList(value)[1]
		render(true)
		if not silent then changed(object, object.Value) end
	end

	function object.Display() return object.Value ~= nil and tostring(object.Value) or "None" end

	render(false)
	table.insert(win.ResizeJobs, function() render(false) end)
	addDescription(self, item, object, options.Description)
	register(self, object, options, item)
	return object
end

-- A dropdown of the players in the server that keeps itself up to date. Values are player names,
-- so they save in configs; :GetPlayer() turns the choice back into a Player.
function Section:PlayerDropdown(options)
	local win = self.Window
	local localPlayer = Players.LocalPlayer
	local function names(leaving)
		local list = {}
		for _, player in Players:GetPlayers() do
			if player ~= leaving and not (options.ExcludeSelf and player == localPlayer) then
				table.insert(list, player.Name)
			end
		end
		table.sort(list, function(a, b) return string.lower(a) < string.lower(b) end)
		return list
	end

	local settings = table.clone(options)
	settings.Options = names()
	settings.Empty = options.Empty or "No players"
	-- These are applied once, to the player dropdown itself.
	settings.DependsOn, settings.Tooltip = nil, nil
	local dropdown = self:Dropdown(settings)

	local function update(leaving)
		local list = names(leaving)
		dropdown:SetOptions(list)
		-- Someone who left is dropped from the selection.
		if dropdown.Multi then
			local kept, changed = {}, false
			for name in dropdown.Value do
				if table.find(list, name) then table.insert(kept, name) else changed = true end
			end
			if changed then dropdown:Set(kept) end
		elseif dropdown.Value ~= nil and leaving and dropdown.Value == leaving.Name then
			dropdown:Set(nil)
		end
	end
	table.insert(win.Connections, Players.PlayerAdded:Connect(function() update() end))
	table.insert(win.Connections, Players.PlayerRemoving:Connect(function(player) update(player) end))

	local function playerNamed(name)
		for _, player in Players:GetPlayers() do
			if player.Name == name then return player end
		end
		return nil
	end

	function dropdown:GetPlayer()
		if dropdown.Multi then
			local players = {}
			for name in dropdown.Value do
				local player = playerNamed(name)
				if player then table.insert(players, player) end
			end
			return players
		end
		return dropdown.Value and playerNamed(dropdown.Value) or nil
	end
	return dropdown
end

-- A scrolling list of the players in the server, with a search box and buttons that act on the
-- selected player. Whitelist and Target (or any name in Actions) toggle a tag on that player, shown on
-- their row; names in Momentary (Spectate) only fire the callback. Tags are kept by UserId, so they
-- survive a player leaving and rejoining, and they save in configs as { [UserId] = { Tag = true } }.
-- Filter(player) -> boolean limits which players are listed (call :Refresh() when its answer changes), Empty is the
-- text shown when the list has nobody in it, and Actions = {} leaves out the buttons for a list that only displays.
local PlayerTagStyles = {
	Whitelist = { Text = "Whitelisted", Color = Color3.fromRGB(96, 200, 120) },
	Target = { Text = "Target", Color = Color3.fromRGB(230, 88, 88) },
}
local PLAYER_ROW_H, PLAYER_AVATAR = 30, 20

function Section:PlayerList(options)
	local win, localPlayer = self.Window, Players.LocalPlayer
	local actions = options.Actions or { "Whitelist", "Target", "Spectate" }
	local momentary = {}
	for _, name in options.Momentary or { "Spectate" } do momentary[name] = true end
	local searchable = options.Search ~= false
	local rowH, gap = PLAYER_ROW_H, 4
	local listH = options.Height or 6 * rowH + 4
	local searchH = searchable and Metrics.InputH + gap or 0
	local actionsTop = searchH + listH + gap
	-- The list's visible height: listH, less a line when the action buttons need two.
	local listView = listH
	local item = self:_item(searchH + listH + (#actions > 0 and gap + Metrics.ButtonH or 0), "PlayerList", options.Name, false)
	local object = { Item = item, Selected = nil, Tags = {}, Value = {}, Callback = options.Callback }
	local rows, ordered, buttons = {}, {}, {}
	local query = ""
	local textX = 8 + PLAYER_AVATAR + 8

	local function tagStyle(tag)
		local style = PlayerTagStyles[tag] or {}
		local colors = options.TagColors
		return style.Text or tag, colors and colors[tag] or style.Color
	end

	-- Search box
	if searchable then
		local bar = new("Frame", { Bg = "Element", Position = Offset(1, 1), Size = Dim2(1, -2, 0, Metrics.InputH - 2), Radius = Metrics.Radius, Border = "Outline" }, item.Frame)
		addGradient(bar)
		local field = animatedInput(bar, {
			Position = Offset(7, 0), Size = Dim2(1, -14, 1, 0), RowH = Metrics.InputH - 2, TextSize = 13,
			Placeholder = options.Placeholder or "Search players",
		})
		local stroke, focused = bar:FindFirstChildOfClass("UIStroke"), false
		bind(stroke, "Color", function() return focused and Current.Accent or Current.Outline end)
		field.Box.Focused:Connect(function() focused = true; refresh(stroke) end)
		field.Box.FocusLost:Connect(function()
			if stillFocused(field.Box) then return end
			focused = false
			refresh(stroke)
		end)
		object.SearchBox = field.Box
		field.Box:GetPropertyChangedSignal("Text"):Connect(function()
			query = string.lower(field.Box.Text)
			object:_arrange()
		end)
	end

	local frame = new("ScrollingFrame", {
		Bg = "Inline", Position = Offset(1, searchH + 1), Size = Dim2(1, -2, 0, listH - 2), Radius = Metrics.Radius, Border = "Outline",
		ScrollBarThickness = 0, CanvasSize = Offset(0, 0),
	}, item.Frame)
	local emptyText = label(frame, { Fg = "InactiveText", Text = options.Empty or "No players", TextSize = 13, X = 10, Y = 2, RowH = Metrics.ListRowH, Right = 8 })

	-- The list scrolls itself with the wheel. The column behind it is scrolled by the window's own wheel handler, so
	-- without this both moved at once. While the pointer is over a list that has more rows than fit, the list has the
	-- wheel and the column stays put; a list that fits scrolls nothing, so the wheel goes to the column as usual.
	win:_onWheel(item, function(point)
		if not item.Visible or self.Collapsed == true or self.Tab ~= win.CurrentTab or not inside(frame, point) then return false end
		return frame.AbsoluteCanvasSize.Y > frame.AbsoluteWindowSize.Y + 1
	end)

	local function tagsOf(player)
		return object.Tags[player.UserId]
	end

	local function isOn(tag)
		local player = object.Selected
		local tags = player and tagsOf(player)
		return tags ~= nil and tags[tag] == true
	end

	local function paintActions()
		for _, entry in buttons do
			refresh(entry.Text, "Fast")
			refresh(entry.Stroke, "Fast")
		end
	end

	-- Widths for one line of buttons: each gets its text's natural width plus padding, and the
	-- spare room is shared evenly. Nil when the text can't fit even with tight padding.
	local function lineWidths(line, room)
		for _, pad in { 16, 14 } do
			local need = gap * (#line - 1)
			for _, entry in line do need += entry.Natural + pad end
			if need <= room then
				local spare = room - need
				local each, extra = floor(spare / #line), spare % #line
				local widths = {}
				for index, entry in line do
					widths[index] = entry.Natural + pad + each + ((index > #line - extra) and 1 or 0)
				end
				return widths
			end
		end
		return nil
	end

	local function layoutActions()
		local total, count = trackWidth(win, item), #buttons
		if count == 0 then return end
		for _, entry in buttons do entry.Natural = math.ceil(entry.Meter.TextBounds.X) end
		-- Lines filled greedily, like chips. Extra lines take their height from the list, so the
		-- element (and whatever sits under it) keeps its size.
		local lines, line, used = {}, {}, 0
		for _, entry in buttons do
			local width = entry.Natural + 14
			if #line > 0 and used + gap + width > total then
				table.insert(lines, line)
				line, used = {}, 0
			end
			used += (#line > 0 and gap or 0) + width
			table.insert(line, entry)
		end
		table.insert(lines, line)
		local extraH = (#lines - 1) * (Metrics.ButtonH + gap)
		listView = listH - extraH
		frame.Size = Dim2(1, -2, 0, listView - 2)
		for lineIndex, line in lines do
			local widths = lineWidths(line, total)
			local y = actionsTop - extraH + (lineIndex - 1) * (Metrics.ButtonH + gap)
			local left = 0
			for index, entry in line do
				-- Still too long on its own line: equal shares, and the label truncates.
				local width = widths and widths[index] or (floor(index * (total + gap) / #line) - gap - floor((index - 1) * (total + gap) / #line))
				entry.Button.Position = Offset(1 + left, y + 1)
				entry.Button.Size = Offset(width - 2, Metrics.ButtonH - 2)
				entry.SetWidth(width - 2)
				left += width + gap
			end
		end
	end

	-- The first tag a player has (in Actions order) names the status shown on their row.
	local function tagLine(player)
		local tags = tagsOf(player)
		if not tags then return nil end
		local names = {}
		for _, name in actions do
			if tags[name] then table.insert(names, name) end
		end
		for name in tags do
			if not table.find(names, name) then table.insert(names, name) end
		end
		if #names == 0 then return nil end
		local text, color = tagStyle(names[1])
		return #names > 1 and text .. " +" .. (#names - 1) or text, color or Current.Accent, names[1]
	end

	local function layoutRow(row)
		local width = trackWidth(win, item) - 4
		row.Button.Size = Offset(width, rowH)
		local tagW = row.TagText and math.ceil(row.TagMeter.TextBounds.X) or 0
		local reserve = tagW > 0 and tagW + 16 or 8
		row.Tag.Position = Offset(width - 8 - tagW, row.TagY)
		row.Tag.Size = Offset(tagW, rowH)
		local nameW = math.min(math.ceil(row.NameMeter.TextBounds.X), math.max(width - textX - reserve, 0))
		row.Name.Size = Offset(nameW, rowH)
		local handleX = textX + nameW + 6
		row.Handle.Position = Offset(handleX, row.HandleY)
		row.Handle.Size = Offset(math.max(width - reserve - handleX, 0), rowH)
		row.Handle.Visible = width - reserve - handleX >= 40
	end

	local function paintRow(row, animated)
		local selected = object.Selected == row.Player
		refresh(row.Button, animated and "Fast" or false)
		place(row.Button, "BackgroundTransparency", (selected or row.Hover) and 0 or 1, animated, "Fast")
		place(row.Bar, "BackgroundTransparency", selected and 0 or 1, animated, "Fast")
	end

	local function paintTag(row)
		local text, color = tagLine(row.Player)
		row.TagText, row.TagColor = text, color
		setText(row.Tag, text or "")
		setText(row.TagMeter, text or "")
		refresh(row.Tag)
		layoutRow(row)
	end

	local function matches(player)
		if query == "" then return true end
		return string.find(string.lower(player.DisplayName), query, 1, true) ~= nil or string.find(string.lower(player.Name), query, 1, true) ~= nil
	end

	function object:_arrange()
		local y, count = 2, 0
		for _, row in ordered do
			local show = matches(row.Player)
			row.Button.Visible = show
			if show then
				row.Button.Position = Offset(2, y)
				y += rowH
				count += 1
			end
			layoutRow(row)
		end
		frame.CanvasSize = Offset(0, y + 2)
		emptyText.Visible = count == 0
		setText(emptyText, #ordered > 0 and "No matches" or (options.Empty or "No players"))
	end

	local function buildRow(player)
		local row = { Player = player, Hover = false }
		row.Button = new("TextButton", {
			Bg = function() return object.Selected == player and Current.HoveredElement:Lerp(Current.Accent, 0.18) or Current.HoveredElement end,
			BackgroundTransparency = 1, Size = Offset(10, rowH), Radius = Metrics.SmallRadius,
		}, frame)
		NoFade[row.Button] = true
		row.Bar = new("Frame", { Bg = "Accent", BackgroundTransparency = 1, Position = Offset(2, floor((rowH - 14) / 2)), Size = Offset(2, 14) }, row.Button)
		row.Avatar = new("ImageLabel", {
			Bg = "Element", Position = Offset(8, floor((rowH - PLAYER_AVATAR) / 2)), Size = Offset(PLAYER_AVATAR, PLAYER_AVATAR), Radius = FULL,
			Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48"):format(player.UserId),
		}, row.Button)
		row.Name = label(row.Button, { Text = player.DisplayName, X = textX, TextSize = 13, RowH = rowH, Truncate = Enum.TextTruncate.AtEnd })
		row.Handle = label(row.Button, { Text = "@" .. player.Name, X = textX, TextSize = 12, RowH = rowH, Fg = "InactiveText", Truncate = Enum.TextTruncate.AtEnd })
		row.Tag = label(row.Button, { Text = "", X = 0, TextSize = 12, RowH = rowH, W = 10, Fg = function() return row.TagColor or Current.InactiveText end })
		-- Text is measured by labels that are never resized, because a live client can cap TextBounds
		-- at a label's own width.
		row.NameMeter = label(row.Button, { Text = player.DisplayName, TextSize = 13, W = 1000, RowH = rowH, TextTransparency = 1 })
		row.TagMeter = label(row.Button, { Text = "", TextSize = 12, W = 1000, RowH = rowH, TextTransparency = 1 })
		NoFade[row.NameMeter], NoFade[row.TagMeter] = true, true
		row.HandleY, row.TagY = row.Handle.Position.Y.Offset, row.Tag.Position.Y.Offset
		row.NameMeter:GetPropertyChangedSignal("TextBounds"):Connect(function() layoutRow(row) end)
		row.TagMeter:GetPropertyChangedSignal("TextBounds"):Connect(function() layoutRow(row) end)
		hoverable(row.Button, function() row.Hover = true; paintRow(row, true) end, function() row.Hover = false; paintRow(row, true) end)
		row.Button.MouseButton1Click:Connect(function()
			object:Select(object.Selected ~= player and player or nil)
		end)
		paintTag(row)
		paintRow(row, false)
		return row
	end

	-- Rows follow the server: one per player, sorted by display name. force rebuilds them all.
	local function sync(leaving, force)
		local present = {}
		for _, player in Players:GetPlayers() do
			if player ~= leaving and not (options.ExcludeLocal ~= false and player == localPlayer)
				and (options.Filter == nil or options.Filter(player)) then present[player] = true end
		end
		for player, row in rows do
			if force or not present[player] then
				row.Button:Destroy()
				rows[player] = nil
			end
		end
		for player in present do
			if not rows[player] then rows[player] = buildRow(player) end
		end
		table.clear(ordered)
		for _, row in rows do table.insert(ordered, row) end
		table.sort(ordered, function(a, b)
			local x, y = string.lower(a.Player.DisplayName), string.lower(b.Player.DisplayName)
			if x ~= y then return x < y end
			return a.Player.UserId < b.Player.UserId
		end)
		if object.Selected and not rows[object.Selected] then
			object.Selected = nil
			paintActions()
		end
		for _, row in ordered do paintRow(row, false) end
		object:_arrange()
	end

	local function playerFor(id)
		for _, player in Players:GetPlayers() do
			if player.UserId == id then return player end
		end
		return nil
	end

	local function syncValue()
		local value = {}
		for id, tags in object.Tags do value[tostring(id)] = table.clone(tags) end
		object.Value = value
	end

	-- Turns a tag on or off without a callback. Returns whether anything changed.
	local function applyTag(id, tag, state)
		local tags = object.Tags[id]
		if state then
			if tags and tags[tag] then return false end
			if not tags then
				tags = {}
				object.Tags[id] = tags
			end
			tags[tag] = true
		else
			if not (tags and tags[tag]) then return false end
			tags[tag] = nil
			if next(tags) == nil then object.Tags[id] = nil end
		end
		syncValue()
		for _, row in ordered do
			if row.Player.UserId == id then paintTag(row) end
		end
		paintActions()
		return true
	end

	-- player is a Player or a UserId. The callback fires only for players in the server.
	function object:SetTag(player, tag, state, silent)
		local id = type(player) == "number" and player or player.UserId
		if state == nil then state = true end
		state = state and true or false
		if not applyTag(id, tag, state) then return false end
		if not silent then
			local who = type(player) == "table" and player or playerFor(id)
			if who then changed(object, who, tag, state) end
		end
		return true
	end

	function object:GetTagged(tag)
		local list = {}
		for _, row in ordered do
			local tags = tagsOf(row.Player)
			if tags and tags[tag] then table.insert(list, row.Player) end
		end
		return list
	end

	function object:Select(player)
		local row = player and rows[player]
		object.Selected = row and player or nil
		for _, other in ordered do paintRow(other, true) end
		paintActions()
		if row and row.Button.Visible then
			local top, view = row.Button.Position.Y.Offset, listView - 2
			local at = frame.CanvasPosition.Y
			if top < at then
				frame.CanvasPosition = Vec2(0, math.max(top - 2, 0))
			elseif top + rowH > at + view then
				frame.CanvasPosition = Vec2(0, top + rowH - view + 2)
			end
		end
		fire(options.OnSelect, object.Selected)
	end

	function object:Refresh() sync(nil, true) end

	-- Loads { [UserId] = { Tag = true } }, as saved in a config; tags missing from it are cleared.
	function object:Set(value, silent)
		local wanted = {}
		if type(value) == "table" then
			for key, tags in value do
				local id = tonumber(key)
				if id and type(tags) == "table" then
					for tag, on in tags do
						if on == true then
							wanted[id] = wanted[id] or {}
							wanted[id][tag] = true
						end
					end
				end
			end
		end
		local changes = {}
		for id, tags in object.Tags do
			for tag in tags do
				if not (wanted[id] and wanted[id][tag]) then table.insert(changes, { id, tag, false }) end
			end
		end
		for id, tags in wanted do
			for tag in tags do
				if not (object.Tags[id] and object.Tags[id][tag]) then table.insert(changes, { id, tag, true }) end
			end
		end
		for _, change in changes do object:SetTag(change[1], change[2], change[3], silent) end
	end

	function object.Display()
		local count = 0
		for _, tags in object.Tags do
			for _ in tags do count += 1 end
		end
		return count .. " tagged"
	end

	-- Buttons for the selected player
	for index, name in actions do
		local entry = { Name = name }
		entry.Button = new("TextButton", { Radius = Metrics.Radius, Border = "Outline", BackgroundTransparency = 0 }, item.Frame)
		interactive(entry.Button, "Element", "HoveredElement", "Inline")
		addGradient(entry.Button)
		entry.Stroke = entry.Button:FindFirstChildOfClass("UIStroke")
		bind(entry.Stroke, "Color", function() return not momentary[name] and isOn(name) and Current.Accent or Current.Outline end)
		entry.Text, entry.SetWidth = centeredLabel(entry.Button, 10, {
			Text = name, TextSize = 12, RowH = Metrics.ButtonH - 2,
			Fg = function()
				if not object.Selected then return Current.InactiveText end
				return not momentary[name] and isOn(name) and Current.Accent or Current.Text
			end,
		})
		entry.Meter = label(entry.Button, { Text = name, TextSize = 12, W = 1000, RowH = Metrics.ButtonH - 2, TextTransparency = 1 })
		NoFade[entry.Meter] = true
		entry.Meter:GetPropertyChangedSignal("TextBounds"):Connect(function() layoutActions() end)
		entry.Button.MouseButton1Click:Connect(function()
			local player = object.Selected
			if not player then return end
			if momentary[name] then
				changed(object, player, name, true)
			else
				object:SetTag(player, name, not isOn(name))
			end
		end)
		buttons[index] = entry
	end

	table.insert(win.Connections, Players.PlayerAdded:Connect(function() sync() end))
	table.insert(win.Connections, Players.PlayerRemoving:Connect(function(player) sync(player) end))
	table.insert(win.ResizeJobs, function()
		layoutActions()
		for _, row in ordered do layoutRow(row) end
	end)
	layoutActions()
	sync()
	addDescription(self, item, object, options.Description)
	register(self, object, options, item)
	return object
end

-- Elements side by side: `local row = Section:Row()`, then `row:Slider{...}; row:Slider{...}`.
-- Each element gets a cell of its own; the cells share the row's width, so a hidden one gives its
-- room to the others. Inside a cell, an element works as it does in a section: it's sized from its
-- cell (see trackWidth), it joins search, configs, DependsOn and tooltips under the section's name.
function Section:Row(options)
	options = options or {}
	local section, win = self, self.Window
	local item = self:_item(Metrics.Row, "Row", nil, false)
	local row = { Item = item, Cells = {}, Gap = options.Gap or Metrics.Gap + 2 }

	-- Gives every shown cell its share of the width and the row the tallest cell's height. Cells
	-- whose width changed are drawn again with their own resize jobs.
	local function arrange(animated)
		local shown = {}
		for _, cell in row.Cells do
			if cell.Item and cell.Item.Visible then table.insert(shown, cell) end
		end
		local column = section.Tab and section.Tab.Wide and win.ColumnW * 2 + Metrics.Pad or win.ColumnW
		local total, gap = item.CellWidth or column - Metrics.Pad * 2, row.Gap
		local share = (total - gap * math.max(#shown - 1, 0)) / math.max(#shown, 1)
		local height = 0
		for _, cell in shown do height = math.max(height, cell.Item.Height) end
		for index, cell in shown do
			local left = floor((index - 1) * (share + gap))
			local right = index == #shown and total or floor((index - 1) * (share + gap) + share)
			local width = right - left
			local resized = cell.Item.CellWidth ~= width
			cell.Item.CellWidth = width
			cell.Holder.Size = Offset(width, cell.Item.Height)
			-- Shorter cells sit at the bottom, so a textbox lines up with a dropdown's box beside it.
			place(cell.Holder, "Position", Offset(left, height - cell.Item.Height), animated and not resized)
			if resized then
				for _, job in cell.Jobs do job() end
			end
		end
		local visible = #shown > 0
		local changed = visible ~= item.Visible or (visible and height ~= item.Height)
		item.Visible = visible
		if visible then
			item.Height = height
			item.Frame.Size = Dim2(1, 0, 0, height)
		end
		return changed
	end

	function row:Layout(animated)
		arrange(animated)
		section:Layout(animated)
	end

	local function newCell()
		local cell = { Jobs = {} }
		cell.Holder = new("Frame", { Size = Offset(0, 0) }, item.Frame)
		-- The element sees a section whose fields and methods are the real section's, except that
		-- its item goes in this cell and a change of size lays out the row first.
		cell.Proxy = setmetatable({
			_item = function(_, height, kind, name, indexed)
				local frame = new("Frame", { Size = Dim2(1, 0, 0, height) }, cell.Holder)
				local cellItem = setmetatable({
					Frame = frame, Height = height, Kind = kind, Name = name, Section = cell.Proxy, Slots = {}, Visible = true, Row = row,
				}, { __index = function(_, key) if key == "Y" then return item.Y + cell.Holder.Position.Y.Offset end return nil end })
				cell.Item = cellItem
				if name and indexed ~= false then table.insert(win.Index, cellItem) end
				row:Layout(false)
				return cellItem
			end,
			Layout = function(_, animated) row:Layout(animated) end,
		}, { __index = section, __newindex = section })
		table.insert(row.Cells, cell)
		return cell
	end

	-- row:Slider{...}, row:Toggle{...} and the rest: any element a section can make.
	setmetatable(row, {
		__index = function(_, key)
			local method = Section[key]
			if type(method) ~= "function" or string.sub(key, 1, 1) == "_" then return nil end
			return function(_, ...)
				local cell = newCell()
				local before = #win.ResizeJobs
				local object = method(cell.Proxy, ...)
				for index = before + 1, #win.ResizeJobs do table.insert(cell.Jobs, win.ResizeJobs[index]) end
				if not cell.Item then cell.Holder:Destroy() table.remove(row.Cells, table.find(row.Cells, cell)) end
				row:Layout(false)
				return object
			end
		end,
	})

	-- Registered before any cell's own jobs, so a resize spreads the new width over the cells first.
	table.insert(win.ResizeJobs, function() arrange(false) end)
	item.Visible = false
	section:Layout(false)
	return row
end

-- DependsOn: an element shows only while another one is on. Checked once a frame by the window,
-- which costs a few table reads per dependent element.
local function valueIsOn(value)
	if type(value) == "table" then return next(value) ~= nil end
	return value ~= nil and value ~= false
end

-- missing: the answer while the source element doesn't exist yet.
local function conditionCheck(win, source, wanted, missing)
	if type(source) == "function" then return source end
	local options = optionList(wanted)
	return function()
		local object = type(source) == "string" and win.Flags[source] or source
		if type(object) ~= "table" then return missing end -- not created yet
		local value = object.Value
		if wanted == nil then return valueIsOn(value) end
		for _, option in options do
			if type(value) == "table" then
				if value[option] then return true end
			elseif value == option then
				return true
			end
		end
		return false
	end
end

local function dependsCheck(win, options)
	return conditionCheck(win, options.DependsOn, options.DependsValue, true) -- shown until it exists
end

-- skipLayout: the caller lays the section out itself, after changing several items at once.
local function setItemShown(item, shown, animated, skipLayout)
	if item.Visible == shown then return end
	item.Visible = shown
	item.Fader = item.Fader or newFader(item.Frame)
	if shown then
		item.Frame.Visible = true
		if animated then item.Fader:Show(nil, "Fast") end
	elseif animated then
		item.Fader:Hide(function() if not item.Visible then item.Frame.Visible = false end end, "Fast")
	else
		item.Frame.Visible = false
	end
	local win = item.Section.Window
	if shown then
		win:ClosePopup()
	else
		win:CloseFloating(true)
	end
	if not skipLayout then item.Section:Layout(animated) end
end

local function attachDepends(section, item, options)
	local win = section.Window
	local entry = { Item = item, Check = dependsCheck(win, options) }
	-- A condition that errors leaves the element shown rather than breaking the frame loop.
	function entry:Evaluate()
		local ok, shown = pcall(self.Check)
		return not ok or (shown and true or false)
	end
	function entry:Update(skipLayout)
		setItemShown(self.Item, self:Evaluate(), true, skipLayout)
	end
	table.insert(win.Dependents, entry)
	setItemShown(item, entry:Evaluate(), false)
end

-- Tooltip: a short hint shown after hovering an element for a moment.
local function attachTooltip(win, item, text)
	hoverable(item.Frame, function() if not item.Locked then win:_showTip(item, text) end end, function() win:_hideTip(item) end)
end

-- Locked: a dimmed overlay over the row eats every click, drag and hover, and shows the reason as a
-- tooltip. The lock is on while SetLocked / Locked says so or the LockedWhen condition is true.
local LOCK_DIM = 0.55

local function applyLock(win, item)
	local on = (item.LockManual or item.LockCond) and true or false
	local overlay = item.LockOverlay
	if on == (item.Locked == true) and (overlay or not on) then return end
	local first = not item.LockReady
	item.Locked = on
	if item.Object then item.Object.Locked = on end
	if on then
		win:CloseFloating(true)
		win:_hideTip()
		if not overlay then
			overlay = new("TextButton", { Name = "Locked", Bg = "Background", Size = Dim2(1, 0, 1, 0), ZIndex = 40, Active = true, BackgroundTransparency = 1 }, item.Frame)
			item.LockOverlay = overlay
			hoverable(overlay, function()
				if item.LockedReason and item.LockedReason ~= "" then win:_showTip(item, item.LockedReason) end
			end, function() win:_hideTip(item) end)
		end
		overlay.Visible = true
		place(overlay, "BackgroundTransparency", LOCK_DIM, not first)
	elseif overlay then
		win:_hideTip(item)
		animate(overlay, "BackgroundTransparency", 1, "Fast", { Done = function() if not item.Locked then overlay.Visible = false end end })
	end
end

local function attachLocked(section, item, object, options)
	local win = section.Window
	item.Object = object
	item.LockedReason = options.LockedReason
	item.LockManual = options.Locked == true
	function object:SetLocked(locked, reason)
		if reason ~= nil then item.LockedReason = reason end
		item.LockManual = locked and true or false
		applyLock(win, item)
	end
	if options.LockedWhen ~= nil then
		local entry = { Item = item, Check = conditionCheck(win, options.LockedWhen, options.LockedValue, false) }
		function entry:Evaluate()
			local ok, locked = pcall(self.Check)
			return ok and locked and true or false
		end
		win.Lockers = win.Lockers or {}
		table.insert(win.Lockers, entry)
		item.LockCond = entry:Evaluate()
	end
	object.Locked = false
	applyLock(win, item)
	item.LockReady = true
end

-- Warning: an element that could get the user noticed. Not a dialog: a mark that stays on the row.
local WarningColor = Color3.fromRGB(236, 170, 72)
local WarningText = "This could be detected, and might cause rubberbanding."

local function AttachWarning(Item)
	Item.Warned = true
	local Caption = Item.Label or Item.Caption
	if not Caption then return end
	local Badge = new("Frame", {
		Name = "Warning", BackgroundTransparency = 0, BackgroundColor3 = WarningColor, Size = Offset(12, 12), Radius = FULL,
	}, Item.Frame)
	new("TextLabel", {
		Fg = function() return Color3.fromRGB(30, 22, 10) end, TextSize = 10, Text = "!", Weight = Enum.FontWeight.Bold,
		TextXAlignment = Enum.TextXAlignment.Center, Size = Dim2(1, 0, 1, 0),
	}, Badge)
	-- A live client can go without ever reporting a name's TextBounds, leaving them at 0: the badge then lay on the
	-- name. TextService measures without the label having been drawn, and until either has answered the badge waits.
	local Measured = 0
	local function Follow()
		local Width = Caption.TextBounds.X
		if Width <= 0 then
			local Box = Caption.AbsoluteSize.X
			Width = if Box > 0 then math.min(Measured, Box) else Measured
		end
		Badge.Visible = Width > 0
		Badge.Position = Offset(math.ceil(Width) + 5, floor((Metrics.Row - 12) / 2))
	end
	local function Measure()
		task.spawn(function()
			local Ok, Bounds = pcall(function()
				local Params = Instance.new("GetTextBoundsParams")
				Params.Text, Params.Font, Params.Size, Params.Width = Caption.Text, Caption.FontFace, Caption.TextSize, 1000
				return game:GetService("TextService"):GetTextBoundsAsync(Params)
			end)
			if Ok then
				Measured = Bounds.X
				Follow()
			end
		end)
	end
	Caption:GetPropertyChangedSignal("TextBounds"):Connect(Follow)
	Caption:GetPropertyChangedSignal("Text"):Connect(Measure)
	Caption:GetPropertyChangedSignal("FontFace"):Connect(Measure)
	Follow()
	Measure()
	if Item.Label then layoutSlots(Item) end
end

-- Needs: what the executor has to be able to do for an element to work, a name or a list of names looked up in the
-- window's Supports. One that cannot work is still built, so that what reads its flag finds it, and is then taken off
-- the menu for good: off if it is a toggle, whatever a config says, and not found by search or favourites.
function Window:_unmet(needs)
	if needs == nil or not self.Supports then return false end
	for _, name in if type(needs) == "table" then needs else { needs } do
		if not self.Supports[name] then return true end
	end
	return false
end

function Window:_takeAway(item, object)
	item.Absent, object.Absent = true, true
	if type(object.Value) == "boolean" and object.Set then
		object:Set(false, true)
		function object:Set() end
	end
	item.Visible = false
	item.Frame.Visible = false
	item.Section:Layout(false)
end

-- once the menu is built: a section with nothing left in it goes, and a tab with no section left
function Window:Prune()
	local emptied = {}
	for index = #self.Sections, 1, -1 do
		local section = self.Sections[index]
		local gone = #section.Items > 0
		for _, item in section.Items do
			if not item.Absent then gone = false break end
		end
		if gone then
			table.remove(self.Sections, index)
			section.Root.Visible = false
			local column = section.Column
			table.remove(column.Sections, table.find(column.Sections, section))
			column:Layout(false)
			emptied[section.Tab] = true
		end
	end

	for tab in emptied do
		local left = 0
		for _, column in tab.Columns do left += #column.Sections end
		if left > 0 then continue end

		tab.Button.Visible = false
		table.remove(self.Tabs, table.find(self.Tabs, tab))
		for _, category in self.CategoryList do
			local index = table.find(category.Tabs, tab)
			if index then
				table.remove(category.Tabs, index)
				if #category.Tabs == 0 then
					category.Label.Visible = false
					table.remove(self.CategoryList, table.find(self.CategoryList, category))
				end
				break
			end
		end
		local index = table.find(self.RootTabs, tab)
		if index then table.remove(self.RootTabs, index) end

		if self.CurrentTab == tab then
			tab.Page.Visible = false
			tab.Page.Parent = self.Park
			self.CurrentTab = nil
			if self.Tabs[1] then self:SelectTab(self.Tabs[1], true) end
		end
	end

	if next(emptied) then self:Relayout() end
end

-- Every element accepts DependsOn, Tooltip and Warning, applied after it's built.
for _, method in { "Toggle", "Label", "Keybind", "Colorpicker", "Slider", "RangeSlider", "Number", "Dropdown", "Chips", "Button", "Textbox", "Listbox", "Paragraph", "Segmented", "PlayerDropdown", "PlayerList", "Divider" } do
	local build = Section[method]
	Section[method] = function(section, options, ...)
		local object = build(section, options, ...)
		local item = type(options) == "table" and type(object) == "table" and object.Item
		if item and (section.Absent or section.Window:_unmet(options.Needs)) then
			section.Window:_takeAway(item, object)
		elseif item then
			local Tip = options.Tooltip
			if options.Warning then
				local Reason = type(options.Warning) == "string" and options.Warning or WarningText
				Tip = Tip and (Tip .. "\n\n" .. Reason) or Reason
				AttachWarning(item)
			end
			if Tip then attachTooltip(section.Window, item, Tip) end
			section.Window:_track(method, section, options, object)
			if options.DependsOn ~= nil then attachDepends(section, item, options) end
			attachLocked(section, item, object, options)
		end
		return object
	end
end

function Section:_beginDrag()
	if self.Dropping then return end
	local win, start = self.Window, mousePos()
	local grab = start - self.Root.AbsolutePosition
	local stroke = self.Card:FindFirstChildOfClass("UIStroke")
	local lifted, ghost, ghostFader = false, nil, nil

	local function slotPosition(column)
		return column.Scroll.AbsolutePosition + Vec2(0, self.Y - column.Scroll.CanvasPosition.Y)
	end

	local function targetFor(point)
		local page = self.Tab
		local left, right = page.Columns[1], page.Columns[2]
		local column = left
		if right and point.X >= (left.Scroll.AbsolutePosition.X + left.Scroll.AbsoluteSize.X + right.Scroll.AbsolutePosition.X) / 2 then
			column = right
		end
		local current = table.find(column.Sections, self)
		local index = 1
		for position, other in column.Sections do
			if other ~= self then
				local middle = column.Scroll.AbsolutePosition.Y - column.Scroll.CanvasPosition.Y + other.Y + other.TotalH / 2
				-- A dead zone either side of each midpoint stops sections trading places repeatedly.
				local bias = (current and position < current) and -14 or 14
				if point.Y > middle + bias then index += 1 end
			end
		end
		return column, index
	end

	local function lift()
		lifted = true
		self.Dragging, self.PlacedY, self.PlacedH = true, nil, nil
		win:CloseFloating()
		local absolute, size = self.Root.AbsolutePosition, self.Root.AbsoluteSize
		local layer = toLayer(absolute)
		self.Root.Parent = win.DragLayer
		self.Root.Size = Offset(size.X, self.TotalH)
		self.Root.Position = Offset(layer.X, layer.Y)
		refresh(stroke)
		ghost = new("Frame", {
			Bg = "Accent", BackgroundTransparency = 0.92, Radius = Metrics.CardRadius, Border = "Accent",
			Position = Offset(layer.X, layer.Y), Size = Offset(size.X, self.TotalH), ZIndex = -1,
		}, win.DragLayer)
		ghostFader = newFader(ghost)
		ghost.Visible = false
		ghostFader:Show(nil, "Fast")
	end

	local function move(point)
		if not lifted then
			if (point - start).Magnitude < 5 then return end
			lift()
		end
		local goal = toLayer(point - grab)
		place(self.Root, "Position", Offset(goal.X, goal.Y), not Instant, "Follow")
		local column, index = targetFor(point)
		local current = table.find(column.Sections, self)
		if column ~= self.Column or current ~= index then
			local previous = self.Column
			table.remove(previous.Sections, table.find(previous.Sections, self))
			table.insert(column.Sections, math.min(index, #column.Sections + 1), self)
			self.Column = column
			if previous ~= column then previous:Layout(true) end
			column:Layout(true)
		end
	end

	local function frame(point)
		if not lifted then return end
		-- Scroll the column while the pointer rests near its top or bottom edge.
		local column = self.Column
		local scroll = column.Scroll
		local top, bottom = scroll.AbsolutePosition.Y, scroll.AbsolutePosition.Y + scroll.AbsoluteSize.Y
		if point.X >= scroll.AbsolutePosition.X and point.X <= scroll.AbsolutePosition.X + scroll.AbsoluteSize.X then
			if point.Y < top + 36 then column:ScrollTo(column.Target - 8)
			elseif point.Y > bottom - 36 then column:ScrollTo(column.Target + 8) end
		end
		local slot = toLayer(slotPosition(column))
		animate(ghost, "Position", Offset(slot.X, slot.Y), "Smooth")
	end

	beginDrag(move, function()
		if not lifted then
			-- A press that never moved is a click: it folds a collapsible section.
			if self.Collapsible then self:SetCollapsed(not self.Collapsed) end
			return
		end
		local column = self.Column
		column:Layout(true)
		self.Dragging = false
		self.Dropping = true
		refresh(stroke)
		local goal = toLayer(slotPosition(column))
		local doomed = ghost
		ghostFader:Hide(function() doomed:Destroy() end)
		animate(self.Root, "Position", Offset(goal.X, goal.Y), "Smooth", {
			Done = function()
				self.Dropping = false
				self.Root.Parent = column.Scroll
				self.Root.Size = Dim2(1, 0, 0, self.TotalH)
				self.Root.Position = Offset(0, self.Y)
			end,
		})
	end, frame)
end

-------------------------------------------------------------------------------
-- Tab
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- ESP preview
-------------------------------------------------------------------------------

-- The character drawn in the preview: a copy of your own, stood straight, or a plain blocky one when there is none.
-- A rig is { Model, Limbs = { Name = { CFrame, Size } }, Joints = { Name = Vector3 } }, around a root at the origin
-- that faces -Z.
local PreviewRig = {}

-- each R15 limb: the limb it hangs from, the rig attachment the two share, and what the skeleton calls that joint
PreviewRig.Chain = {
	{ "LowerTorso", "HumanoidRootPart", "RootRigAttachment" },
	{ "UpperTorso", "LowerTorso", "WaistRigAttachment", "Waist" },
	{ "Head", "UpperTorso", "NeckRigAttachment", "Neck" },
	{ "LeftUpperArm", "UpperTorso", "LeftShoulderRigAttachment", "LeftShoulder" },
	{ "LeftLowerArm", "LeftUpperArm", "LeftElbowRigAttachment", "LeftElbow" },
	{ "LeftHand", "LeftLowerArm", "LeftWristRigAttachment", "LeftWrist" },
	{ "RightUpperArm", "UpperTorso", "RightShoulderRigAttachment", "RightShoulder" },
	{ "RightLowerArm", "RightUpperArm", "RightElbowRigAttachment", "RightElbow" },
	{ "RightHand", "RightLowerArm", "RightWristRigAttachment", "RightWrist" },
	{ "LeftUpperLeg", "LowerTorso", "LeftHipRigAttachment", "LeftHip" },
	{ "LeftLowerLeg", "LeftUpperLeg", "LeftKneeRigAttachment", "LeftKnee" },
	{ "LeftFoot", "LeftLowerLeg", "LeftAnkleRigAttachment", "LeftAnkle" },
	{ "RightUpperLeg", "LowerTorso", "RightHipRigAttachment", "RightHip" },
	{ "RightLowerLeg", "RightUpperLeg", "RightKneeRigAttachment", "RightKnee" },
	{ "RightFoot", "RightLowerLeg", "RightAnkleRigAttachment", "RightAnkle" },
}

-- what a copied part is not taken with
PreviewRig.Strip = {
	"BasePart", "JointInstance", "WeldConstraint", "LuaSourceContainer", "Sound", "ParticleEmitter", "Beam", "Trail",
	"LayerCollector", "Light", "ProximityPrompt",
}

-- A still copy of one part, put where the preview wants it. The original is only read.
function PreviewRig.Copy(part, cframe)
	local ok, copy = pcall(part.Clone, part)
	if not ok or not copy then return nil end
	for _, child in copy:GetDescendants() do
		for _, class in PreviewRig.Strip do
			if child:IsA(class) then
				child:Destroy()
				break
			end
		end
	end
	-- the game finds things by their tags, a copy must not turn up as one of its own
	pcall(function()
		local tags = game:GetService("CollectionService")
		local all = copy:GetDescendants()
		table.insert(all, copy)
		for _, inst in all do
			for _, tag in tags:GetTags(inst) do tags:RemoveTag(inst, tag) end
		end
	end)
	copy.Anchored = true
	copy.CFrame = cframe
	return copy
end

-- Your character with its clothes and gear. The limbs are stood straight from the rig attachments, as the game's
-- animations move the joints themselves, and what is worn stays where it is on the limb it is fixed to. What is held
-- is left out. Returns nil for a character that is not whole.
function PreviewRig.FromCharacter(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then return nil end

	local real, posed, joints = { HumanoidRootPart = root }, { HumanoidRootPart = CFrame.new() }, {}
	for _, link in PreviewRig.Chain do
		local name, parentName, attachment, joint = link[1], link[2], link[3], link[4]
		local part, parent = character:FindFirstChild(name), real[parentName]
		if not (part and part:IsA("BasePart") and parent) then return nil end

		local from, to = parent:FindFirstChild(attachment), part:FindFirstChild(attachment)
		local own, there
		if from and to then
			own, there = to.CFrame, from.CFrame
		else
			local motor = part:FindFirstChildOfClass("Motor6D")
			if not motor then return nil end
			own, there = motor.C1, motor.C0
		end
		posed[name] = posed[parentName] * there * own:Inverse()
		real[name] = part
		if joint then joints[joint] = (posed[name] * own).Position end
	end

	-- which limb every other part is fixed to, followed through the welds from the limbs outwards
	local links = {}
	local others = {}
	local equipped = character:FindFirstChild("Equipped")
	for _, inst in character:GetDescendants() do
		if inst:IsA("JointInstance") or inst:IsA("WeldConstraint") then
			local a, b = inst.Part0, inst.Part1
			if a and b then
				links[a], links[b] = links[a] or {}, links[b] or {}
				table.insert(links[a], b)
				table.insert(links[b], a)
			end
		elseif inst:IsA("BasePart") and not (equipped and inst:IsDescendantOf(equipped)) then
			table.insert(others, inst)
		end
	end

	local owner, queue = {}, {}
	for name, part in real do
		owner[part] = name
		table.insert(queue, part)
	end
	local head = 1
	while queue[head] do
		local part = queue[head]
		head += 1
		for _, other in links[part] or {} do
			if not owner[other] then
				owner[other] = owner[part]
				table.insert(queue, other)
			end
		end
	end

	local model = Instance.new("Model")
	for name, part in real do
		if name ~= "HumanoidRootPart" then
			local copy = PreviewRig.Copy(part, posed[name])
			if not copy then
				model:Destroy()
				return nil
			end
			copy.Parent = model
		end
	end
	for _, part in others do
		local name = owner[part]
		if part == real[name] or part.Transparency >= 1 then continue end
		if not name then
			-- not welded in any way we can follow: it goes with the nearest limb
			local nearest = math.huge
			for limb, limbPart in real do
				local distance = (limbPart.Position - part.Position).Magnitude
				if distance < nearest then name, nearest = limb, distance end
			end
		end
		local copy = PreviewRig.Copy(part, posed[name] * real[name].CFrame:ToObjectSpace(part.CFrame))
		if copy then copy.Parent = model end
	end

	-- clothes are only drawn on a model with a Humanoid
	for _, child in character:GetChildren() do
		if child:IsA("Clothing") or child:IsA("ShirtGraphic") or child:IsA("BodyColors") then
			child:Clone().Parent = model
		end
	end
	Instance.new("Humanoid").Parent = model

	local limbs = {}
	for name, part in real do
		if name ~= "HumanoidRootPart" then limbs[name] = { CFrame = posed[name], Size = part.Size } end
	end
	return { Model = model, Limbs = limbs, Joints = joints }
end

function PreviewRig.Dummy()
	local model = Instance.new("Model")
	local limbs, joints = {}, {}
	for _, shape in {
		{ "Head", 0, 1.5, 1.2, 1.2 }, { "UpperTorso", 0, 0.1, 2, 1.6 }, { "LowerTorso", 0, -0.9, 2, 0.4 },
		{ "LeftUpperArm", -1.5, 0.3, 1, 1.2 }, { "LeftLowerArm", -1.5, -0.8, 1, 1 }, { "LeftHand", -1.5, -1.5, 1, 0.4 },
		{ "RightUpperArm", 1.5, 0.3, 1, 1.2 }, { "RightLowerArm", 1.5, -0.8, 1, 1 }, { "RightHand", 1.5, -1.5, 1, 0.4 },
		{ "LeftUpperLeg", -0.5, -1.7, 1, 1.2 }, { "LeftLowerLeg", -0.5, -2.85, 1, 1.1 }, { "LeftFoot", -0.5, -3.55, 1, 0.3 },
		{ "RightUpperLeg", 0.5, -1.7, 1, 1.2 }, { "RightLowerLeg", 0.5, -2.85, 1, 1.1 }, { "RightFoot", 0.5, -3.55, 1, 0.3 },
	} do
		local part = Instance.new("Part")
		part.Name = shape[1]
		part.Size = Vector3.new(shape[4], shape[5], shape[1] == "Head" and 1.2 or 1)
		part.CFrame = CFrame.new(shape[2], shape[3], 0)
		part.Anchored = true
		part.Color = Color3.fromRGB(163, 162, 165)
		if shape[1] == "Head" then
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Head
			mesh.Scale = Vector3.new(1.25, 1.25, 1.25)
			mesh.Parent = part
		end
		part.Parent = model
		limbs[shape[1]] = { CFrame = part.CFrame, Size = part.Size }
	end
	for name, at in {
		Neck = Vector3.new(0, 0.9, 0), Waist = Vector3.new(0, -0.7, 0),
		LeftShoulder = Vector3.new(-1.2, 0.6, 0), LeftElbow = Vector3.new(-1.5, -0.3, 0), LeftWrist = Vector3.new(-1.5, -1.3, 0),
		RightShoulder = Vector3.new(1.2, 0.6, 0), RightElbow = Vector3.new(1.5, -0.3, 0), RightWrist = Vector3.new(1.5, -1.3, 0),
		LeftHip = Vector3.new(-0.5, -1.1, 0), LeftKnee = Vector3.new(-0.5, -2.3, 0), LeftAnkle = Vector3.new(-0.5, -3.4, 0),
		RightHip = Vector3.new(0.5, -1.1, 0), RightKnee = Vector3.new(0.5, -2.3, 0), RightAnkle = Vector3.new(0.5, -3.4, 0),
	} do
		joints[name] = at
	end
	return { Model = model, Limbs = limbs, Joints = joints }
end

-- changes when the character is another one, or wears or holds something else
function PreviewRig.Mark(character)
	if not character then return "" end
	local parts, clothes = 0, ""
	for _, inst in character:GetDescendants() do
		if inst:IsA("BasePart") then
			parts += 1
		elseif inst:IsA("Shirt") then
			clothes ..= inst.ShirtTemplate
		elseif inst:IsA("Pants") then
			clothes ..= inst.PantsTemplate
		end
	end
	return `{parts}{clothes}`
end

-- A camera in front of the rig, turned a little to the side, that draws the body this many pixels tall with its
-- middle at this height in a view this big. Gives back the camera's CFrame and where everything lands on screen.
-- yaw and pitch (degrees) turn the camera further round and up or down about the body's middle, zoom brings it closer.
function PreviewRig.Frame(rig, width, height, tall, middle, fov, yaw, pitch, zoom)
	local bottom, top = math.huge, -math.huge
	local function corners(limb, visit)
		local half = limb.Size / 2
		for index = 0, 7 do
			visit(limb.CFrame * Vector3.new(
				index % 2 == 0 and half.X or -half.X,
				index % 4 < 2 and half.Y or -half.Y,
				index < 4 and half.Z or -half.Z
			))
		end
	end
	for _, limb in rig.Limbs do
		corners(limb, function(point)
			bottom, top = math.min(bottom, point.Y), math.max(top, point.Y)
		end)
	end

	local focal = (height / 2) / math.tan(math.rad(fov / 2))
	local distance = focal * (top - bottom) / tall / (zoom or 1)
	local turn = math.rad(15 + (yaw or 0))
	-- looking back at the front: half a turn from the default, less the turn to the side, then tipped up or down
	local facing = CFrame.Angles(0, math.pi - turn, 0) * CFrame.Angles(math.rad(pitch or 0), 0, 0)
	-- the eye is as far back as that says, and raised or lowered in its own view to keep the body's middle in place
	local eye = CFrame.new(0, (top + bottom) / 2, 0) * facing * Vector3.new(0, (middle - height / 2) * distance / focal, distance)
	local camera = CFrame.new(eye) * facing

	local function screen(point)
		local seen = camera:PointToObjectSpace(point)
		local depth = math.max(-seen.Z, 0.1)
		return width / 2 + seen.X * focal / depth, height / 2 - seen.Y * focal / depth, focal / depth
	end

	local left, high, right, low = math.huge, math.huge, -math.huge, -math.huge
	for _, limb in rig.Limbs do
		corners(limb, function(point)
			local x, y = screen(point)
			left, right = math.min(left, x), math.max(right, x)
			high, low = math.min(high, y), math.max(low, y)
		end)
	end

	local points = {}
	for name, at in rig.Joints do
		local x, y = screen(at)
		points[name] = { x, y }
	end
	-- the ends of the limbs are their middles
	for _, name in { "Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot" } do
		local x, y = screen(rig.Limbs[name].CFrame.Position)
		points[name] = { x, y }
	end

	local headX, headY, scale = screen(rig.Limbs.Head.CFrame.Position)
	return camera, {
		Left = math.floor(left) - 1, Top = math.floor(high) - 1, Right = math.ceil(right) + 1, Bottom = math.ceil(low) + 1,
		Points = points, HeadX = headX, HeadY = headY, HeadRadius = rig.Limbs.Head.Size.Y / 2 * scale,
	}
end

-- A live picture of a player ESP box: what is switched on, in its colors, and where each part sits around the box.
-- The text and the health bar are dragged to another side of the box, and a click on a colored line opens its color.
-- Dragging anywhere else turns the body and the wheel over it zooms; Set(nil) puts the view back with the layout.
--   options: Parts = { Enabled, Box, BoxStyle, BoxFill, Name, Info, Skeleton, HeadDot, Look, Snapline, Arrow, Flags,
--            Warning, Visible, SquadColor, Font, TextSize, Outline, Glow } (the elements that hold those settings)
--   The value is the layout, { Name = "Top", Health = "Left", ... }, saved under the element's flag.
--   object:SetAs("Enemy" | "Visible" | "Aiming" | "Squad") previews the colors of that case.
--   object.OnDraw is called after each redraw.
function Section:EspPreview(options)
	local win, parts = self.Window, options.Parts
	-- the preview's height, how tall the body is drawn in it, and where its middle sits
	local height, tall, middle, fov = 268, 112, 137, 20
	local item = self:_item(height, "EspPreview", options.Name or "ESP Preview")

	local defaults = { Name = "Top", Distance = "Bottom", Item = "Bottom", Health = "Left", Flags = "Right" }
	local sides = { Top = true, Bottom = true, Left = true, Right = true }
	local object = { Item = item, Value = table.clone(defaults), Callback = options.Callback, As = "Enemy", Yaw = 0, Pitch = 0, Zoom = 1 }

	local canvas = new("Frame", {
		Bg = "Background", Position = Offset(1, 1), Size = Dim2(1, -2, 1, -2), Radius = Metrics.CardRadius,
		Border = "Outline", ClipsDescendants = true,
	}, item.Frame)
	local hit = new("TextButton", { Size = Dim2(1, 0, 1, 0) }, canvas)
	local note = label(canvas, { Fg = "InactiveText", Text = "ESP is off", TextSize = 11, X = 8, Y = 4, RowH = 14, W = 120 })
	label(canvas, { Fg = "InactiveText", Text = "Drag to turn, scroll to zoom", TextSize = 10, X = 8, Y = height - 20, RowH = 14, W = 180, ZIndex = 9 })

	local function plain(class, z)
		local inst = Instance.new(class)
		inst.BorderSizePixel = 0
		inst.ZIndex = z
		inst.Parent = canvas
		return inst
	end
	local function edge(inst, color)
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = color or Color3.new(0, 0, 0)
		stroke.Thickness = 1
		stroke.Parent = inst
		return stroke
	end
	local function round(n) return math.floor(n + 0.5) end
	local function put(inst, x, y, w, h)
		inst.Position = Offset(round(x), round(y))
		inst.Size = Offset(round(w), round(h))
	end
	local function join(inst, ax, ay, bx, by)
		local dx, dy = bx - ax, by - ay
		inst.AnchorPoint = Vec2(0.5, 0.5)
		put(inst, (ax + bx) / 2, (ay + by) / 2, math.sqrt(dx * dx + dy * dy), 1)
		inst.Rotation = math.deg(math.atan2(dy, dx))
	end

	-- the body the parts are drawn over, in a viewport under them
	local viewport = plain("ViewportFrame", 1)
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(175, 175, 175)
	viewport.LightColor = Color3.new(1, 1, 1)
	viewport.LightDirection = Vector3.new(0.4, -0.6, 1)
	local camera = Instance.new("Camera")
	camera.FieldOfView = fov
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local world = Instance.new("WorldModel")
	world.Parent = viewport

	local rig, mark = nil, nil
	local dirty = true -- set when the next look has to draw again
	-- where the box, the joints and the head land, for the view's current width
	local shape, shapeWidth = nil, 0

	-- the box's wash deepens towards the feet, and a snapline fades in towards the body
	local function fade(inst, from, to, rotation)
		local gradient = Instance.new("UIGradient")
		gradient.Transparency = NumberSequence.new(from, to)
		gradient.Rotation = rotation
		gradient.Parent = inst
	end
	local fill = plain("Frame", 2)
	fade(fill, 0.98, 0.66, 90)
	local snap = plain("Frame", 3)
	fade(snap, 0.85, 0, 0)
	local box, halo = {}, {}
	for index = 1, 8 do
		box[index] = plain("Frame", 5)
		edge(box[index])
		halo[index] = plain("Frame", 4)
		halo[index].BackgroundTransparency = 0.78
	end

	local bones = {}
	for _, pair in {
		{ "Head", "Neck" }, { "Neck", "Waist" },
		{ "Neck", "LeftShoulder" }, { "LeftShoulder", "LeftElbow" }, { "LeftElbow", "LeftWrist" }, { "LeftWrist", "LeftHand" },
		{ "Neck", "RightShoulder" }, { "RightShoulder", "RightElbow" }, { "RightElbow", "RightWrist" }, { "RightWrist", "RightHand" },
		{ "Waist", "LeftHip" }, { "LeftHip", "LeftKnee" }, { "LeftKnee", "LeftAnkle" }, { "LeftAnkle", "LeftFoot" },
		{ "Waist", "RightHip" }, { "RightHip", "RightKnee" }, { "RightKnee", "RightAnkle" }, { "RightAnkle", "RightFoot" },
	} do
		local under = plain("Frame", 3)
		under.BackgroundColor3 = Color3.new(0, 0, 0)
		table.insert(bones, { From = pair[1], To = pair[2], Frame = plain("Frame", 4), Under = under })
	end

	-- copies your character again when it has changed
	local function refreshRig()
		-- Subject = function() returns the model to copy instead of your own character, the dummy when it gives none
		local character
		if options.Subject then character = options.Subject() else character = Players.LocalPlayer.Character end
		local now = PreviewRig.Mark(character)
		if rig and rig.Character == character and now == mark then return end
		mark = now

		local ok, built = false, nil
		if character then ok, built = pcall(PreviewRig.FromCharacter, character) end
		built = (ok and built) or PreviewRig.Dummy()
		built.Character = character

		if rig then rig.Model:Destroy() end
		rig = built
		rig.Model.Parent = world
		shape = nil
		dirty = true
	end

	local headDot = plain("Frame", 6)
	headDot.BackgroundTransparency = 1
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, headDot)
	local headRing = edge(headDot)
	local look = plain("Frame", 6)

	local arrow = plain("TextLabel", 6)
	arrow.BackgroundTransparency = 1
	arrow.Text, arrow.TextSize = utf8.char(9664), 14
	put(arrow, 6, height / 2 - 8, 16, 16)

	local healthBack = plain("Frame", 6)
	healthBack.BackgroundColor3 = Color3.new(0, 0, 0)
	local healthFill = plain("Frame", 7)
	healthFill.BackgroundColor3 = Color3.new(1, 1, 1)
	-- the game's red to green bar, as far as the example player's 65 goes
	local healthColors = Instance.new("UIGradient")
	healthColors.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 40, 40)),
		ColorSequenceKeypoint.new(0.5 / 0.65, Color3.fromRGB(255, 220, 40)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(197, 230, 46)),
	})
	healthColors.Parent = healthFill
	local healthText = plain("TextLabel", 8)
	healthText.BackgroundTransparency = 1
	healthText.Text = "65"

	-- what can be dragged, the health bar by a wider strip than it is
	local function handle(z)
		local button = plain("TextButton", z)
		button.BackgroundTransparency = 1
		button.AutoButtonColor = false
		button.Text = ""
		return button
	end
	local texts = { Name = handle(8), Distance = handle(8), Item = handle(8), Flags = handle(8), Health = handle(9) }
	local order = { "Name", "Distance", "Item", "Flags" }

	-- the layout being dragged, shown before it is let go
	local held = nil
	local width = 0
	local segments = {} -- this draw's colored lines, for clicks: { Object, ax, ay, bx, by }

	local function on(part) return part ~= nil and part.Value == true end

	local function draw()
		width = trackWidth(win, item)
		if not shape or shapeWidth ~= width then
			local view
			view, shape = PreviewRig.Frame(rig, width, height - 2, tall, middle, fov, object.Yaw, object.Pitch, object.Zoom)
			camera.CFrame = view
			viewport.Size = Offset(width, height - 2)
			shapeWidth = width
		end
		local cx = math.floor(width / 2)
		local left, right, boxTop, boxBottom = shape.Left, shape.Right, shape.Top, shape.Bottom
		local headX, headY = shape.HeadX, shape.HeadY
		local layout = held or object.Value
		table.clear(segments)

		local info = (parts.Info and parts.Info.Value) or {}
		local squad, aiming = object.As == "Squad", object.As == "Aiming" and on(parts.Warning)
		local override = nil
		if aiming then
			override = parts.Warning.Color.Value
		elseif object.As == "Visible" and on(parts.Visible) then
			override = parts.Visible.Color.Value
		end
		local function colorOf(part, ignoreOverride)
			if squad and parts.SquadColor then return parts.SquadColor.Value end
			if override and not ignoreOverride then return override end
			return part.Color.Value
		end
		local function part(which, shown, ax, ay, bx, by)
			if shown then table.insert(segments, { which, ax, ay, bx, by }) end
		end

		note.Visible = not on(parts.Enabled)

		-- snapline
		local shown = on(parts.Snapline)
		snap.Visible = shown
		if shown then
			snap.BackgroundColor3 = colorOf(parts.Snapline)
			join(snap, cx, height, cx, boxBottom)
			part(parts.Snapline, true, cx, height, cx, boxBottom)
		end

		-- box
		shown = on(parts.Box)
		local glow = parts.Glow == nil or parts.Glow.Value == true
		local outline = parts.Outline == nil or parts.Outline.Value == true
		fill.Visible = shown and parts.BoxFill ~= nil and parts.BoxFill.Value == true
		local corners = parts.BoxStyle ~= nil and parts.BoxStyle.Value == "Corners"
		for index, segment in box do
			segment.Visible = shown and (corners or index <= 4)
			halo[index].Visible = segment.Visible and glow
		end
		if shown then
			local color = colorOf(parts.Box)
			fill.BackgroundColor3, fill.BackgroundTransparency = color, 0
			put(fill, left, boxTop, right - left, boxBottom - boxTop)
			for _, segment in box do segment.BackgroundColor3 = color end
			if corners then
				local length = math.floor(math.min(right - left, boxBottom - boxTop) * 0.25)
				put(box[1], left, boxTop, length, 1); put(box[2], left, boxTop, 1, length)
				put(box[3], right - length, boxTop, length, 1); put(box[4], right, boxTop, 1, length)
				put(box[5], left, boxBottom, length, 1); put(box[6], left, boxBottom - length, 1, length)
				put(box[7], right - length, boxBottom, length + 1, 1); put(box[8], right, boxBottom - length, 1, length)
			else
				put(box[1], left, boxTop, right - left, 1); put(box[2], left, boxBottom, right - left + 1, 1)
				put(box[3], left, boxTop, 1, boxBottom - boxTop); put(box[4], right, boxTop, 1, boxBottom - boxTop)
			end
			for index, segment in box do
				local at, size = segment.Position, segment.Size
				halo[index].BackgroundColor3 = color
				put(halo[index], at.X.Offset - 2, at.Y.Offset - 2, size.X.Offset + 4, size.Y.Offset + 4)
			end
			part(parts.Box, true, left, boxTop, right, boxTop)
			part(parts.Box, true, left, boxBottom, right, boxBottom)
			part(parts.Box, true, left, boxTop, left, boxBottom)
			part(parts.Box, true, right, boxTop, right, boxBottom)
		end

		-- skeleton
		shown = on(parts.Skeleton)
		for _, bone in bones do
			bone.Frame.Visible = shown
			bone.Under.Visible = shown and outline
			if shown then
				local from, to = shape.Points[bone.From], shape.Points[bone.To]
				local ax, ay, bx, by = from[1], from[2], to[1], to[2]
				bone.Frame.BackgroundColor3 = colorOf(parts.Skeleton)
				join(bone.Frame, ax, ay, bx, by)
				join(bone.Under, ax, ay, bx, by)
				bone.Under.Size = bone.Under.Size + Offset(0, 2)
				part(parts.Skeleton, true, ax, ay, bx, by)
			end
		end

		-- head dot and view direction
		shown = on(parts.HeadDot)
		headDot.Visible = shown
		if shown then
			headRing.Color = colorOf(parts.HeadDot, true)
			local radius = shape.HeadRadius
			put(headDot, headX - radius, headY - radius, radius * 2, radius * 2)
			part(parts.HeadDot, true, headX - radius, headY, headX + radius, headY)
		end
		shown = on(parts.Look)
		look.Visible = shown
		if shown then
			look.BackgroundColor3 = colorOf(parts.Look, true)
			join(look, headX, headY, headX + 36, headY + 8)
			part(parts.Look, true, headX, headY, headX + 36, headY + 8)
		end

		shown = on(parts.Arrow)
		arrow.Visible = shown
		if shown then
			arrow.TextColor3 = colorOf(parts.Arrow, not aiming)
			part(parts.Arrow, true, 8, height / 2, 20, height / 2)
		end

		-- text
		local size = ({ Small = 11, Medium = 12, Large = 14 })[parts.TextSize and parts.TextSize.Value or "Medium"] or 12
		local fontName = parts.Font and parts.Font.Value or "Plex"
		-- the closest built in Roblox fonts to the drawing fonts
		local family = if fontName == "UI" then "SourceSansPro" elseif fontName == "System" then "Arial" else "Inconsolata"
		local font = Font.new(`rbxasset://fonts/families/{family}.json`)
		local function style(inst, text, color, textSize)
			inst.FontFace = font
			inst.TextSize = textSize
			inst.Text = text
			inst.TextColor3 = color
			inst.TextStrokeColor3 = Color3.new(0, 0, 0)
			inst.TextStrokeTransparency = outline and 0.2 or 1
		end

		-- health
		local healthShown = info["Health Bar"] == true
		local healthSide = layout.Health
		local upright = healthSide == "Left" or healthSide == "Right"
		for _, inst in { healthBack, healthFill, healthText, texts.Health } do inst.Visible = healthShown end
		local clear = { Top = 0, Bottom = 0, Left = 0, Right = 0 }
		if healthShown then
			style(healthText, "65", Color3.new(1, 1, 1), size - 1)
			local tall, wide = boxBottom - boxTop, right - left
			healthText.TextXAlignment = Enum.TextXAlignment.Center
			if upright then
				clear[healthSide] = 25
				local x = if healthSide == "Left" then left - 7 else right + 3
				put(healthBack, x, boxTop - 1, 4, tall + 2)
				local filled = round(tall * 0.65)
				put(healthFill, x + 1, boxBottom - filled, 2, filled)
				healthColors.Rotation = -90
				put(healthText, if healthSide == "Left" then x - 17 else x + 5, boxBottom - filled - size / 2, 16, size)
				put(texts.Health, if healthSide == "Left" then x - 18 else x - 4, boxTop - 1, 26, tall + 2)
			else
				clear[healthSide] = 7
				local y = if healthSide == "Top" then boxTop - 7 else boxBottom + 3
				put(healthBack, left - 1, y, wide + 2, 4)
				put(healthFill, left, y + 1, round(wide * 0.65), 2)
				healthColors.Rotation = 0
				put(healthText, right + 3, y - size / 2 + 2, 16, size)
				put(texts.Health, left - 1, y - 4, wide + 2, 12)
			end
		end

		-- Words = { Name, Item, Flags } shows these in place of the example player's
		local say = options.Words or {}
		local words = {
			Name = { on(parts.Name), say.Name or "PlayerName", on(parts.Name) and colorOf(parts.Name, true) or nil, size },
			Distance = { info.Distance == true, "128 studs", Color3.new(1, 1, 1), size },
			Item = {
				info["Held Item"] == true or info.Attachments == true,
				say.Item or (info.Attachments and "M4A1 [ACOG]" or "M4A1"), Color3.fromRGB(210, 210, 210), size,
			},
			Flags = { on(parts.Flags) or aiming, "", Color3.new(1, 1, 1), size - 2 },
		}
		local flagLines = {}
		if aiming then table.insert(flagLines, "AIMING") end
		if on(parts.Flags) and say.Flags then
			table.insert(flagLines, say.Flags)
		elseif on(parts.Flags) then
			table.insert(flagLines, "RELOAD")
			table.insert(flagLines, "AIM")
			table.insert(flagLines, "CROUCH")
			table.insert(flagLines, "LIGHT")
			table.insert(flagLines, "INVENTORY")
		end
		words.Flags[2] = table.concat(flagLines, "\n")
		if aiming and not on(parts.Flags) then words.Flags[3] = parts.Warning.Color.Value end

		-- each side is filled from the box outwards in the same order the game draws it
		local columns = { Top = {}, Bottom = {}, Left = {}, Right = {} }
		for _, key in order do
			local word = words[key]
			local inst = texts[key]
			inst.Visible = word[1] == true
			if word[1] then
				local count, longest = 0, 0
				for line in string.gmatch(word[2], "[^\n]+") do
					count += 1
					longest = math.max(longest, #line)
				end
				style(inst, word[2], word[3], word[4])
				table.insert(columns[layout[key]], { Inst = inst, W = math.ceil(longest * word[4] * 0.65) + 6, H = count * word[4] })
			end
		end

		for side, column in columns do
			local total = 0
			for _, entry in column do total += entry.H end
			local y = if side == "Top" then boxTop - 3 - clear.Top - total
				elseif side == "Bottom" then boxBottom + 2 + clear.Bottom
				else boxTop - 2
			for _, entry in column do
				local x, align = cx - entry.W / 2, Enum.TextXAlignment.Center
				if side == "Left" then
					x, align = left - 4 - clear.Left - entry.W, Enum.TextXAlignment.Right
				elseif side == "Right" then
					x, align = right + 4 + clear.Right, Enum.TextXAlignment.Left
				end
				entry.Inst.TextXAlignment = align
				entry.Inst.TextYAlignment = Enum.TextYAlignment.Top
				-- a little taller than the text, as lines that don't fit a label are not drawn
				put(entry.Inst, x, y, entry.W, entry.H + 4)
				y += entry.H
			end
		end

		if object.OnDraw then fire(object.OnDraw) end
	end

	function object:Set(value, silent)
		local layout = table.clone(defaults)
		if type(value) == "table" then
			for key, side in value do
				if defaults[key] and sides[side] then layout[key] = side end
			end
		end
		object.Value = layout
		if value == nil then
			object:SetView(0, 0, 1)
		end
		dirty = true
		if not silent then changed(object, layout) end
	end

	-- where the body is looked at from: degrees round, degrees up or down, and how close
	function object:SetView(yaw, pitch, zoom)
		object.Yaw, object.Pitch, object.Zoom = yaw % 360, math.clamp(pitch, -60, 60), math.clamp(zoom, 0.5, 3)
		shape = nil
		dirty = true
	end

	function object:SetAs(mode)
		object.As = mode
		dirty = true
	end

	-- the part a click landed nearest to, within a few pixels
	local function partAt(x, y)
		local best, nearest = nil, 6
		for _, segment in segments do
			local which, ax, ay, bx, by = table.unpack(segment)
			local dx, dy = bx - ax, by - ay
			local along = math.clamp(((x - ax) * dx + (y - ay) * dy) / math.max(dx * dx + dy * dy, 1), 0, 1)
			local distance = math.sqrt((x - ax - dx * along) ^ 2 + (y - ay - dy * along) ^ 2)
			if distance < nearest then best, nearest = which, distance end
		end
		return best
	end

	local function openColor(which)
		if which and which.Color then win:OpenPicker(canvas, which.Color) end
	end

	-- a press that moves turns the body, one that does not is a click on whatever line is there
	hit.InputBegan:Connect(function(input)
		if not isClick(input) then return end
		local start, moved = mousePos(), false
		local yaw, pitch = object.Yaw, object.Pitch
		beginDrag(function(point)
			moved = moved or (point - start).Magnitude > 4
			if moved then
				object:SetView(yaw + (point.X - start.X) * 0.8, pitch - (point.Y - start.Y) * 0.5, object.Zoom)
			end
		end, function()
			if not moved then
				local point = start - canvas.AbsolutePosition
				openColor(partAt(point.X, point.Y))
			end
		end)
	end)

	-- the wheel over the picture zooms it instead of scrolling the page
	win:_onWheel(item, function(point, direction)
		if not item.Visible or self.Collapsed == true or self.Tab ~= win.CurrentTab then return false end
		if not inside(canvas, point) or not inside(self.Column.Scroll, point) then return false end
		object:SetView(object.Yaw, object.Pitch, object.Zoom * (if direction > 0 then 1.15 else 1 / 1.15))
		return true
	end)

	for key, inst in texts do
		inst.InputBegan:Connect(function(input)
			if not isClick(input) then return end
			local start, moved = mousePos(), false
			local function sideAt(point)
				local x = point.X - canvas.AbsolutePosition.X - (shape.Left + shape.Right) / 2
				local y = point.Y - canvas.AbsolutePosition.Y - (shape.Top + shape.Bottom) / 2
				x, y = x / ((shape.Right - shape.Left) / 2), y / ((shape.Bottom - shape.Top) / 2)
				if math.abs(x) > math.abs(y) then return x < 0 and "Left" or "Right" end
				return y < 0 and "Top" or "Bottom"
			end
			beginDrag(function(point)
				moved = moved or (point - start).Magnitude > 4
				if not moved then return end
				local side = sideAt(point)
				if not held or held[key] ~= side then
					held = table.clone(object.Value)
					held[key] = side
					dirty = true
				end
			end, function()
				if held then
					local layout = held
					held = nil
					object:Set(layout)
				elseif not moved and key == "Name" then
					openColor(parts.Name)
				end
			end)
		end)
	end

	-- redrawn only when something it shows has changed, and only while it can be seen
	local last, wait, since = "", 0, math.huge
	local watched = {}
	for _, key in { "Enabled", "Box", "BoxStyle", "BoxFill", "Name", "Info", "Skeleton", "HeadDot", "Look", "Snapline", "Arrow", "Flags", "Warning", "Visible", "SquadColor", "Font", "TextSize", "Outline", "Glow" } do
		if parts[key] then table.insert(watched, parts[key]) end
	end
	local function signature()
		local out = { tostring(trackWidth(win, item)) }
		for _, element in watched do
			local value = element.Value
			if type(value) == "table" then
				for _, option in element.Options do table.insert(out, value[option] and "1" or "0") end
			else
				table.insert(out, tostring(value))
			end
			if element.Color then table.insert(out, tostring(element.Color.Value)) end
		end
		return table.concat(out, ",")
	end
	local function update(dt)
		wait -= dt
		since += dt
		if not dirty and wait > 0 then return end
		wait = 1 / 20
		if not win.Visible or item.Section.Tab.Page.Parent ~= win.Pages then
			-- looked at again as soon as it is back on screen
			since = math.huge
			return
		end
		if since >= 1 then
			since = 0
			refreshRig()
		end
		local now = signature()
		if dirty or now ~= last then
			dirty, last = false, now
			draw()
		end
	end
	-- it runs before the first frame that shows the tab, so nothing is copied or drawn until then
	Jobs[update] = true
	item.Frame.Destroying:Once(function() Jobs[update] = nil end)

	register(self, object, options, item)
	return object
end

function Tab:Section(options)
	local win = self.Window
	local column = self.Columns[options.Side or 1]
	local headerH = options.Description and Metrics.HeaderDescH or Metrics.HeaderH
	local root = new("Frame", { Name = options.Name, Size = Dim2(1, 0, 0, headerH) }, column.Scroll)
	local header = new("TextButton", { Size = Dim2(1, 0, 0, headerH - 8) }, root)
	local hovering = false
	local titleColor = function() return hovering and Current.Text or Current.InactiveText end
	local icon = makeIcon(header, options.Icon or "cube", 16, titleColor, "Tab")
	local title = label(header, { Text = options.Name, X = 27, Right = options.Collapsible and 20 or 0, Fg = titleColor, Truncate = Enum.TextTruncate.AtEnd })
	local chevron = options.Collapsible and makeIcon(header, "chevron", 12, titleColor, "Tab", {
		AnchorPoint = Vec2(1, 0), Position = Dim2(1, -3, 0, 2),
	}) or nil
	-- wraps onto as many lines as it needs, the header grows with it (see below)
	local about = nil
	if options.Description then
		about = new("TextLabel", {
			Fg = "InactiveText", Text = options.Description, TextSize = 11, TextWrapped = true,
			Position = Offset(0, 18), Size = Dim2(1, 0, 0, 14),
		}, header)
	end
	local section
	local card = new("Frame", {
		Bg = "Inline", Active = true, Position = Offset(1, headerH + 1), Size = Dim2(1, -2, 0, 0),
		Radius = Metrics.CardRadius,
	}, root)
	local stroke = new("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Thickness = 1 }, card)
	bind(stroke, "Color", function() return section and section.Dragging and Current.Accent or Current.Outline end)
	local body = new("Frame", { Position = Offset(Metrics.Pad - 1, -1), Size = Dim2(1, -(Metrics.Pad - 1) * 2, 1, 2) }, card)
	section = setmetatable({
		Window = win, Tab = self, Column = column, Name = options.Name, Root = root, Card = card, Body = body,
		Absent = win:_unmet(options.Needs), -- everything in it is then left out
		Items = {}, HeaderH = headerH, TotalH = headerH, CardH = 0, Y = 0, Dragging = false, Dropping = false, Title = title,
		Collapsible = options.Collapsible == true, Collapsed = false, Chevron = chevron,
	}, Section)
	table.insert(column.Sections, section)
	table.insert(win.Sections, section)
	local function paintHeader()
		icon.Update()
		refresh(title)
		if chevron then chevron.Update() end
	end
	hoverable(header, function() hovering = true; paintHeader() end, function() hovering = false; paintHeader() end)
	header.MouseButton1Down:Connect(function() section:_beginDrag() end)
	if section.Collapsible then
		-- Items are clipped while the card folds, so nothing shows past its edge mid-animation.
		card.ClipsDescendants = true
		if options.NoSave ~= true then
			-- Configs remember whether it's folded.
			local flag = self.Name .. "/" .. tostring(options.Name) .. "/Collapsed"
			section.CollapseFlag = { Root = root, Value = false, Set = function(_, value) section:SetCollapsed(value == true) end }
			win.Flags[flag] = section.CollapseFlag
		end
	end
	section:Layout(false)
	if options.Collapsed then section:SetCollapsed(true, false) end
	if about then
		local meter = wrapMeter(about)
		local function fit()
			local textH = math.max(math.ceil(meter.TextBounds.Y), 14)
			about.Size = Dim2(1, 0, 0, textH)
			local height = Metrics.HeaderDescH + textH - 14
			if height ~= section.HeaderH then
				section.HeaderH = height
				header.Size = Dim2(1, 0, 0, height - 8)
				card.Position = Offset(1, height + 1)
				section:Layout(false)
			end
		end
		meter:GetPropertyChangedSignal("TextBounds"):Connect(fit)
		table.insert(win.ResizeJobs, fit)
		fit()
	end
	return section
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

local function guiParent(screen)
	local ok = false
	if typeof(gethui) == "function" then
		ok = pcall(function() screen.Parent = gethui() end)
	end
	if not ok then
		ok = pcall(function() screen.Parent = game:GetService("CoreGui") end)
	end
	if not ok or not screen.Parent then
		screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	end
end

local function shift(gui, dy)
	if dy ~= 0 then
		gui.Position = gui.Position + UDim2.fromOffset(0, dy)
	end
end

local function ensure(self)
	self.SidebarStart = self.SidebarStart or self.SidebarY
	self.RootTabs = self.RootTabs or {}     -- tabs with no category
	self.CategoryList = self.CategoryList or {}
end

-- fn(point, direction) is offered the mouse wheel before the page scrolls, for as long as the element exists.
function Window:_onWheel(item, fn)
	self.WheelTargets = self.WheelTargets or {}
	local targets = self.WheelTargets
	table.insert(targets, fn)
	item.Frame.Destroying:Once(function()
		local at = table.find(targets, fn)
		if at then table.remove(targets, at) end
	end)
end

-- Recomputes every header/tab position from scratch, in category order.
function Window:Relayout()
	ensure(self)
	local y = self.SidebarStart
	local hasTabs, afterCategory = false, false

	local function layoutTab(tab)
		y += afterCategory and Metrics.CategoryToTab or Metrics.TabPitch
		afterCategory, hasTabs = false, true
		local top = y - Metrics.TabH / 2
		shift(tab.Button, top - tab.Y)
		tab.Y = top
	end

	for _, tab in self.RootTabs do
		layoutTab(tab)
	end

	for _, category in self.CategoryList do
		local cy = y + (hasTabs and Metrics.TabToCategory or 0)
		shift(category.Label, cy - category.Y)
		category.Y = cy
		y = cy
		afterCategory = true

		for _, tab in category.Tabs do
			layoutTab(tab)
		end
	end

	-- keep the old fields in sync in case anything else reads them
	self.SidebarY, self.SidebarHasTabs, self.SidebarAfterCategory = y, hasTabs, afterCategory

	if self.CurrentTab and self.Indicator then
		place(self.Indicator, "Position", Offset(Metrics.Pad + 1, self.CurrentTab.Y + 1), false, "Soft")
	end

	-- Tabs added after the window was sized (plugins load last) mustn't run under the search box:
	-- grow to the same minimum a resize enforces.
	if self.Holder and self.Height and self.Height < self:_minHeight() then
		if self.Moved[self.Holder] then
			self:SetSize(self.Width, self:_minHeight())
		else
			self:_applySize(self.Width, self:_minHeight())
		end
	end
end

function Window:Category(name)
	ensure(self)

	for _, existing in self.CategoryList do
		if existing.Name == name then
			self.LastCategory = existing
			return existing
		end
	end

	-- created at y = 0; Relayout moves it into place
	local category = {
		Name = name,
		Y = 0,
		Tabs = {},
		Label = label(self.Sidebar, { Fg = "InactiveText", Text = name, TextSize = 11, Weight = Enum.FontWeight.Medium, X = Metrics.Pad + 1, RowH = 14, Y = -7, W = 120 }),
	}
	table.insert(self.CategoryList, category)
	self.LastCategory = category
	self:Relayout()
	return category
end

function Window:Tab(options)
	ensure(self)

	local category = options.Category and self:Category(options.Category) or self.LastCategory

	local tab = setmetatable({ Window = self, Name = options.Name, Category = category and category.Name or nil, Y = 0 }, Tab)
	-- Wide = true: one column across the page, for content that needs the room (Section:Gallery)
	tab.Wide = options.Wide == true
	local columnW = tab.Wide and self.ColumnW * 2 + Metrics.Pad or self.ColumnW
	local button = new("TextButton", { Position = Offset(Metrics.Pad, tab.Y), Size = Offset(Metrics.TabW, Metrics.TabH), ZIndex = 2 }, self.Sidebar)
	tab.Button = button
	local hovering = false
	local isActive = function() return self.CurrentTab == tab end
	local color = function() return (isActive() or hovering) and Current.Text or Current.InactiveText end
	local hole = function() return isActive() and Current.Inline or Current.Background end
	tab.Icon = makeIcon(button, options.Icon or "cube", 16, color, hole, { Position = Offset(6, 6) })
	tab.Label = label(button, { Text = options.Name, X = 33, TextSize = 13, RowH = Metrics.TabH, Fg = color, Right = 6, Truncate = Enum.TextTruncate.AtEnd })
	tab.LabelY = tab.Label.Position.Y.Offset

	-- built in the park, SelectTab brings it into the window (see where Park is made)
	tab.Page = new("Frame", { Name = options.Name, Size = Dim2(1, 0, 1, 0), Visible = false }, self.Park)
	tab.Columns = {}
	for index = 1, tab.Wide and 1 or 2 do
		local scroll = new("ScrollingFrame", {
			Position = Offset(Metrics.Pad + (index - 1) * (self.ColumnW + Metrics.Pad), 0),
			Size = Dim2(0, columnW, 1, 0), ScrollBarThickness = 0, CanvasSize = Offset(0, 0),
			ScrollingEnabled = not UserInputService.MouseEnabled, ClipsDescendants = true,
		}, tab.Page)
		local column = setmetatable({ Scroll = scroll, Sections = {}, Target = 0, ContentH = 0, Tab = tab, ShowTop = false, ShowBottom = false }, Column)
		local function edge(position, rotation)
			local frame = new("Frame", { Bg = "Tab", BackgroundTransparency = 1, Position = position, Size = Offset(columnW, 14), ZIndex = 4 }, tab.Page)
			new("UIGradient", { Rotation = rotation, Transparency = NumberSequence.new(1, 0) }, frame)
			return frame
		end
		local edgeX = Metrics.Pad + (index - 1) * (self.ColumnW + Metrics.Pad)
		column.FadeTop, column.FadeBottom = edge(Offset(edgeX, 0), 270), edge(Dim2(0, edgeX, 1, -14), 90)
		table.insert(self.Columns, column)
		tab.Columns[index] = column
	end

	local function paint()
		tab.Icon.Update()
		refresh(tab.Label)
		animate(tab.Label, "Position", Offset(hovering and not isActive() and 35 or 33, tab.LabelY), "Smooth")
	end
	tab.Paint = paint
	hoverable(button, function() hovering = true; paint() end, function() hovering = false; paint() end)
	button.MouseButton1Click:Connect(function() self:SelectTab(tab) end)
	table.insert(self.Tabs, tab)

	table.insert(category and category.Tabs or self.RootTabs, tab)
	self:Relayout() -- positions the button, and moves any tabs below it down

	if not self.CurrentTab then self:SelectTab(tab, true) end
	return tab
end

function Window:SelectTab(tab, instant)
	if self.CurrentTab == tab then return end
	local previous = self.CurrentTab
	self.CurrentTab = tab
	self:CloseFloating()
	if previous then
		previous.Page.Visible = false
		previous.Page.Parent = self.Park
		previous.Paint()
	end
	tab.Page.Parent = self.Pages
	tab.Page.Visible = true
	tab.Paint()
	self.Indicator.Visible = true
	place(self.Indicator, "Position", Offset(Metrics.Pad + 1, tab.Y + 1), not instant, "Soft")
	if not instant then
		self.Veil.BackgroundTransparency = 0
		animate(self.Veil, "BackgroundTransparency", 1, "Soft")
		tab.Page.Position = Offset(0, 10)
		animate(tab.Page, "Position", Offset(0, 0), "Soft")
	end
end

function Window:SetHotkeyActive(object, active)
	local entry = self.HotkeyEntries[object]
	local shouldShow = active and object.Key ~= nil
	if shouldShow and not entry then
		local frame = new("Frame", { Bg = "Background", Size = Offset(40, 24), Radius = Metrics.FloatRadius, Border = "Outline", Visible = false }, self.Hotkeys)
		new("Frame", { Bg = "Accent", Position = Offset(1, 5), Size = Offset(2, 14), Radius = Metrics.SmallRadius }, frame)
		-- Wider than any key name: the frame is sized from this label's bounds, so the label is not.
		local text = label(frame, { TextSize = 12, X = Metrics.Pad, W = 1000, RowH = 24, Weight = Enum.FontWeight.SemiBold })
		entry = { Frame = frame, Label = text, Fader = newFader(frame) }
		self.HotkeyEntries[object] = entry
		table.insert(self.HotkeyOrder, object)
		text:GetPropertyChangedSignal("TextBounds"):Connect(function()
			frame.Size = Offset(math.ceil(text.TextBounds.X) + Metrics.Pad * 2, 24)
		end)
		setText(text, (object.Name or "Key") .. " - " .. keyName(object.Key))
		frame.Size = Offset(math.ceil(text.TextBounds.X) + Metrics.Pad * 2, 24)
		frame.Position = Offset(-14, 33 * #self.HotkeyOrder + 1)
		entry.Fader:Show()
	elseif entry and shouldShow then
		setText(entry.Label, (object.Name or "Key") .. " - " .. keyName(object.Key))
		return
	elseif entry then
		self.HotkeyEntries[object] = nil
		table.remove(self.HotkeyOrder, table.find(self.HotkeyOrder, object))
		animate(entry.Frame, "Position", Offset(-14, entry.Frame.Position.Y.Offset), "Smooth")
		entry.Fader:Hide(function() entry.Frame:Destroy() end)
	else
		return
	end
	for index, key in self.HotkeyOrder do
		animate(self.HotkeyEntries[key].Frame, "Position", Offset(1, 33 * index + 1), "Settle")
	end
end

function Window:Notify(options)
	if type(options) == "string" then options = { Text = options } end
	-- One that has gone is kept and shown again: building one is a dozen objects and a shotgun asks for nine at once.
	-- Kept by icon; one with a colour of its own is built for the occasion.
	local kind = not options.Color and (options.Icon or "check")
	self.NotifySpare = self.NotifySpare or {}
	local spare = kind and self.NotifySpare[kind]
	local card = spare and table.remove(spare)
	if card then
		setText(card.Label, options.Text or "")
		-- its slide out may still be settling, and would carry on from there
		local map = Tracks[card.Frame]
		if map and map.Position then untrack(map.Position) end
	else
		local frame = new("Frame", { Bg = "Background", Size = Offset(60, 28), Radius = Metrics.FloatRadius, Border = "Outline", Visible = false }, self.Notifications)
		makeIcon(frame, options.Icon or "check", 14, function() return options.Color or RGB(112, 205, 132) end, "Background", { Position = Offset(8, 7) })
		local text = label(frame, { Text = options.Text, TextSize = 12, X = 28, RowH = 28, W = 340, Truncate = Enum.TextTruncate.AtEnd })
		card = { Frame = frame, Label = text, Fader = newFader(frame) }
		text:GetPropertyChangedSignal("TextBounds"):Connect(function() if card.Fit then card.Fit() end end)
	end
	local frame, text = card.Frame, card.Label
	local entry = { Frame = frame, Fader = card.Fader }
	table.insert(self.NotifyStack, 1, entry)
	local function fit()
		frame.Size = Offset(math.min(math.ceil(text.TextBounds.X), 340) + 38, 28)
		-- Re-centred as the text is measured (a font can finish loading after it appears).
		if entry.Placed and not entry.Gone then self:_stackNotifications() end
	end
	card.Fit = fit
	fit()
	function entry.Dismiss()
		if entry.Gone then return end
		entry.Gone = true
		table.remove(self.NotifyStack, table.find(self.NotifyStack, entry))
		local position = frame.Position
		animate(frame, "Position", Offset(position.X.Offset, position.Y.Offset + 12), "Smooth")
		entry.Fader:Hide(function()
			local list = kind and (self.NotifySpare[kind] or {})
			if list and #list < 12 then
				self.NotifySpare[kind] = list
				table.insert(list, card)
			else
				frame:Destroy()
			end
		end)
		self:_stackNotifications()
	end
	self:_stackNotifications()
	entry.Fader:Show()
	-- Rapid actions shouldn't bury the screen.
	if #self.NotifyStack > 6 then self.NotifyStack[#self.NotifyStack].Dismiss() end
	task.delay(options.Duration or 3, entry.Dismiss)
end

-- Where the newest notification sits: the lower middle of the screen, just above the watermark's spot. A script can
-- set Window.NotifyLimit to a function returning the height (in screen pixels from the top) they have to stay above,
-- for a bar of its own along the bottom of the screen; nothing, or a failing call, leaves the default.
function Window:_notifyBottom()
	local bottom = self.Screen.AbsoluteSize.Y - 44 - 8 - 28
	local limit = self.NotifyLimit
	if limit then
		local ok, y = pcall(limit)
		if ok and type(y) == "number" then bottom = math.min(bottom, floor(y) - 8 - 28) end
	end
	return bottom
end

-- Notifications stack in the lower middle of the screen: the newest at the bottom, older ones pushed up. Each is
-- centred on whole pixels.
function Window:_stackNotifications()
	local size = self.Screen.AbsoluteSize
	if size.X <= 0 then return end
	local bottom = self:_notifyBottom()
	self.NotifyBottom = bottom
	for index, item in self.NotifyStack do
		local frame = item.Frame
		local x = floor((size.X - frame.Size.X.Offset) / 2)
		local y = bottom - (index - 1) * 36
		if not item.Placed then
			item.Placed = true
			frame.Position = Offset(x, y + 12)
		end
		animate(frame, "Position", Offset(x, y), "Settle")
	end
end

-------------------------------------------------------------------------------
-- Tooltips: one shared hint box, shown once the pointer rests on an element
-------------------------------------------------------------------------------

local TIP_WIDTH, TIP_DELAY = 220, 0.45

function Window:_tip()
	if self.Tip then return self.Tip end
	local frame = new("Frame", { Name = "Tooltip", Bg = "Background", Radius = Metrics.Radius, Border = "Outline", Visible = false, Size = Offset(40, 24), ZIndex = 60 }, self.Screen)
	local text = new("TextLabel", { Fg = "Text", TextSize = 12, TextWrapped = true, Position = Offset(8, 6), Size = Offset(TIP_WIDTH, 200), ZIndex = 61 }, frame)
	local tip = { Frame = frame, Text = text, Fader = newFader(frame) }
	function tip.Fit()
		local bounds = text.TextBounds
		frame.Size = Offset(math.ceil(math.min(bounds.X, TIP_WIDTH)) + 16, math.ceil(bounds.Y) + 12)
	end
	text:GetPropertyChangedSignal("TextBounds"):Connect(tip.Fit)
	self.Tip = tip
	return tip
end

function Window:_showTip(item, text)
	local tip = self:_tip()
	local token = {}
	tip.Token, tip.Owner = token, item
	task.delay(TIP_DELAY, function()
		if tip.Token ~= token or not self.Visible or not item.Frame.Visible then return end
		setText(tip.Text, text)
		tip.Fit()
		-- Below the element, or above it when there's no room; always inside the screen.
		local p, s, screen = item.Frame.AbsolutePosition, item.Frame.AbsoluteSize, self.Screen.AbsoluteSize
		local size = tip.Frame.Size
		local below = toLayer(Vec2(p.X, p.Y + s.Y + 6))
		local x = math.clamp(below.X, 4, math.max(4, screen.X - size.X.Offset - 4))
		local y = below.Y
		if y + size.Y.Offset > screen.Y - 4 then y = toLayer(p).Y - size.Y.Offset - 6 end
		x, y = round(x), round(y)
		tip.Frame.Position = Offset(x, y + 4)
		animate(tip.Frame, "Position", Offset(x, y), "Smooth")
		tip.Fader:Show(nil, "Fast")
	end)
end

function Window:_hideTip(item)
	local tip = self.Tip
	if not tip or (item and tip.Owner ~= item) then return end
	tip.Token, tip.Owner = nil, nil
	if tip.Frame.Visible then tip.Fader:Hide(nil, "Fast") end
end

-------------------------------------------------------------------------------
-- Dialogs: a title, wrapped text and a row of buttons over a dimmed window
-------------------------------------------------------------------------------

-- The shorthand form: Confirm / Cancel labels and one Callback(accepted).
local function dialogButtons(options)
	if options.Buttons then return options.Buttons end
	local callback = options.Callback
	local list = {}
	if options.Cancel ~= false then
		table.insert(list, { Text = options.Cancel or "Cancel", Cancel = true, Callback = function() fire(callback, false) end })
	end
	table.insert(list, { Text = options.Confirm or "Confirm", Primary = true, Delay = options.Delay, Callback = function() fire(callback, true) end })
	return list
end

function Window:Dialog(options)
	options = options or {}
	local handle = { Options = options, Closed = false }
	function handle.Close()
		if handle.Closed then return end
		handle.Closed = true
		local queued = table.find(self.DialogQueue, handle)
		if queued then table.remove(self.DialogQueue, queued) end
		if handle.Shut then handle.Shut() end
	end
	if self.ActiveDialog then
		table.insert(self.DialogQueue, handle)
	else
		self:_openDialog(handle)
	end
	return handle
end

function Window:_openDialog(handle)
	local options, pad = handle.Options, Metrics.Pad
	local width = options.Width or 320
	self.ActiveDialog = handle
	self:CloseSearch()
	self:CloseFloating()
	self:_hideTip()

	local host = new("Frame", { Name = "DialogHost", Size = Dim2(1, 0, 1, 0), Visible = false, ZIndex = 25 }, self.Root)
	local overlay = new("TextButton", {
		BackgroundTransparency = 0.45, BackgroundColor3 = Color3.new(0, 0, 0), Size = Dim2(1, 0, 1, 0), Radius = Metrics.WindowRadius,
	}, host)
	local modal = new("TextButton", { Bg = "Background", Size = Offset(width, 120), Radius = Metrics.WindowRadius, Border = "Outline" }, overlay)
	label(modal, { Text = options.Title or "", TextSize = 14, Weight = Enum.FontWeight.SemiBold, X = pad * 2, Y = pad + 2, RowH = 20, W = width - pad * 4, Truncate = Enum.TextTruncate.AtEnd })
	local body = new("TextLabel", {
		Fg = "InactiveText", TextSize = 13, TextWrapped = true, Text = options.Text or "",
		Position = Offset(pad * 2, 42), Size = Offset(width - pad * 4, 200),
	}, modal)
	local fader = newGroupFader(host, overlay, 0)
	local buttons, height = {}, 120

	local function spot(offsetY)
		return Offset(floor((self.Width - width) / 2), floor((self.Height - height) / 2) + offsetY)
	end

	-- Buttons sit right-aligned on the last row; everything is placed from measured text.
	local function layout()
		local textH = (options.Text and options.Text ~= "") and math.ceil(body.TextBounds.Y) or 0
		local rowY = 42 + textH + (textH > 0 and 18 or 4)
		height = rowY + 28 + pad * 2
		modal.Size = Offset(width, height)
		local x = width - pad * 2
		for index = #buttons, 1, -1 do
			local b = buttons[index]
			b.Width = math.max(b.Width or 0, 76, math.ceil(b.Text.TextBounds.X) + 28)
			x -= b.Width
			b.Button.Position = Offset(x + 1, rowY + 1)
			b.Button.Size = Offset(b.Width - 2, 26)
			b.Text.Position = Offset(floor((b.Width - 2 - math.ceil(b.Text.TextBounds.X)) / 2), b.TextY)
			x -= 6
		end
		if handle.Shown then place(modal, "Position", spot(0), not Instant, "Smooth") end
	end
	handle.Place = function() modal.Position = spot(0) end

	local function press(b)
		if not b.Enabled or handle.Closed then return end
		handle.Close()
		fire(b.Spec.Callback)
	end
	handle.Accept = function()
		local chosen = nil
		for _, b in buttons do if b.Spec.Primary then chosen = b end end
		press(chosen or buttons[#buttons])
	end
	handle.Dismiss = function()
		if options.Dismissable == false then return end
		for _, b in buttons do
			if b.Spec.Cancel then press(b); return end
		end
		handle.Close()
	end

	for index, spec in dialogButtons(options) do
		local b = { Spec = spec, Enabled = true, Hover = false }
		local primary = spec.Primary == true
		b.Button = new("TextButton", {
			Bg = function()
				local base = (primary and b.Enabled) and Current.Element:Lerp(Current.Accent, 0.25) or Current.Element
				return (b.Hover and b.Enabled) and base:Lerp(Current.HoveredElement, 0.5) or base
			end,
			Border = function() return (primary and b.Enabled) and Current.Accent or Current.Outline end,
			BackgroundTransparency = 0, Radius = Metrics.Radius, Size = Offset(74, 26),
		}, modal)
		addGradient(b.Button)
		b.Stroke = b.Button:FindFirstChildOfClass("UIStroke")
		b.Fill = new("Frame", { Bg = "Accent", BackgroundTransparency = 0.75, Size = Dim2(0, 0, 1, 0), Radius = Metrics.Radius, Visible = false }, b.Button)
		b.Text = label(b.Button, {
			Text = spec.Text or "OK", TextSize = 13, RowH = 26,
			Fg = function() return b.Enabled and Current.Text or Current.InactiveText end,
		})
		b.TextY = b.Text.Position.Y.Offset
		b.Text:GetPropertyChangedSignal("TextBounds"):Connect(layout)
		local function paint()
			refresh(b.Button, "Fast")
			refresh(b.Stroke, "Fast")
			refresh(b.Text, "Fast")
		end
		hoverable(b.Button, function() b.Hover = true; paint() end, function() b.Hover = false; paint() end)
		b.Button.MouseButton1Click:Connect(function() press(b) end)

		-- Delay: the button counts down, filling as it goes, before it can be pressed.
		local delay = tonumber(spec.Delay)
		if delay and delay > 0 then
			b.Enabled, b.Remaining = false, delay
			b.Fill.Visible = true
			setText(b.Text, ("%s (%d)"):format(spec.Text or "OK", math.ceil(delay)))
			local shown = math.ceil(delay)
			local function tick(dt)
				if handle.Closed then Jobs[tick] = nil; return end
				b.Remaining -= dt
				b.Fill.Size = Dim2(math.clamp(1 - b.Remaining / delay, 0, 1), 0, 1, 0)
				if b.Remaining <= 0 then
					Jobs[tick] = nil
					b.Enabled = true
					setText(b.Text, spec.Text or "OK")
					animate(b.Fill, "BackgroundTransparency", 1, "Fast")
					paint()
				elseif math.ceil(b.Remaining) ~= shown then
					shown = math.ceil(b.Remaining)
					setText(b.Text, ("%s (%d)"):format(spec.Text or "OK", shown))
				end
			end
			Jobs[tick] = true
		end
		buttons[index] = b
	end
	handle.Buttons = buttons
	body:GetPropertyChangedSignal("TextBounds"):Connect(layout)
	layout()

	overlay.MouseButton1Click:Connect(function() handle.Dismiss() end)

	handle.Shut = function()
		if self.ActiveDialog == handle then self.ActiveDialog = nil end
		place(modal, "Position", spot(7), not Instant, "Fast")
		fader:Hide(function()
			host:Destroy()
			local nextDialog = table.remove(self.DialogQueue, 1)
			if nextDialog and not self.ActiveDialog then self:_openDialog(nextDialog) end
		end)
	end

	handle.Shown = true
	modal.Position = spot(10)
	place(modal, "Position", spot(0), not Instant, "Smooth")
	fader:Show()
end

function Window:ApplyTheme(name, silent)
	local theme = Themes[name]
	if not theme then return end
	for key, value in theme do Current[key] = value end
	self.ThemeName = name
	-- Off-screen pages take the new colours immediately, so only what's visible animates.
	local hidden = {}
	for _, tab in self.Tabs do
		if tab ~= self.CurrentTab then
			for _, inst in tab.Page:GetDescendants() do hidden[inst] = true end
		end
	end
	for inst in Bound do refresh(inst, not hidden[inst] and "Soft" or false) end
	for _, row in self.ThemeRows do row.Color:Set(Current[row.Key], 0, true) end
	if not silent then self:Notify(('Applied "%s" theme.'):format(name)) end
end

-- Dragging a theme colour would otherwise repaint hundreds of instances per mouse movement.
function Window:SetThemeColor(key, color)
	Current[key] = color
	self.PendingThemeKeys[key] = true
end

function Window:_flushThemeColors(dt)
	self.ThemeClock += dt
	if next(self.PendingThemeKeys) == nil or self.ThemeClock < 1 / 30 then return end
	self.ThemeClock = 0
	for key in self.PendingThemeKeys do
		local set = ByKey[key]
		if set then
			for inst, prop in set do snap(inst, prop, Current[key]) end
		end
		self.PendingThemeKeys[key] = nil
	end
	for inst in Dynamic do refresh(inst, false) end
end

-- Text measured while its font was still downloading comes back too narrow, and a live client
-- doesn't lay that text out again when the font arrives. Two defences:
--   preloadFont: Blossom.new waits (at most a few seconds) for every weight of the font first, so
--     text is measured with the real font from the start;
--   Window:_remeasureSoon: afterwards the window is nudged 1px wider for a frame and back, a real
--     resize that makes Roblox lay every label out again, as dragging the resize handle would.
local PRELOAD_TIMEOUT = 3
local function preloadFont(family)
	local ok, provider = pcall(function() return game:GetService("ContentProvider") end)
	if not ok or not provider then return end
	local labels = {}
	for _, weight in { Enum.FontWeight.Regular, Enum.FontWeight.Medium, Enum.FontWeight.SemiBold, Enum.FontWeight.Bold } do
		local probe = Instance.new("TextLabel")
		probe.Text = "Blossom"
		probe.FontFace = Font.new(family, weight, Enum.FontStyle.Normal)
		table.insert(labels, probe)
	end
	local done = false
	task.spawn(function()
		pcall(provider.PreloadAsync, provider, labels)
		-- Asking for bounds also waits until the face itself has downloaded.
		pcall(function()
			local params = Instance.new("GetTextBoundsParams")
			params.Text, params.Size, params.Width = "Blossom", 13, 1000
			params.Font = Font.new(family, BodyWeight, Enum.FontStyle.Normal)
			game:GetService("TextService"):GetTextBoundsAsync(params)
		end)
		done = true
	end)
	local started = os.clock()
	while not done and os.clock() - started < PRELOAD_TIMEOUT do task.wait() end
	for _, probe in labels do probe:Destroy() end
end

local NUDGE_PASSES = { 0.1, 0.5, 1.5, 3 }
function Window:_remeasureSoon()
	self.MeasureToken = {}
	local token = self.MeasureToken
	task.spawn(function()
		local started = os.clock()
		for _, at in NUDGE_PASSES do
			local wait = at - (os.clock() - started)
			if wait > 0 then task.wait(wait) end
			if self.MeasureToken ~= token or not self.Screen or not self.Screen.Parent then return end
			-- Left alone while the user is resizing; their own resize lays everything out anyway.
			if not self.Resizing then
				local width, height = self.Width, self.Height
				self:_applySize(width + 1, height)
				task.wait()
				if self.Width == width + 1 and self.Height == height then self:_applySize(width, height) end
			end
		end
	end)
end

function Window:SetCasing(name, silent)
	Casing = name
	applyTextSettings()
	self:_remeasureSoon()
	if not silent then self:Notify(('Set casing to "%s".'):format(name)) end
end

function Window:SetFont(name)
	FontFamily = Fonts[name] or name
	applyTextSettings()
	self:_remeasureSoon()
end

function Window:SetTextWeight(name)
	BodyWeight = Enum.FontWeight[name]
	applyTextSettings()
	self:_remeasureSoon()
end

-- keepSettings leaves an element's settings panel open: it follows its cog, so a layout change
-- doesn't strand it.
function Window:CloseFloating(keepSettings)
	if self.OpenDropdown then self.OpenDropdown:Toggle(false) end
	self:ClosePopup()
	if not keepSettings then self:CloseSettings() end
end

function Window:OpenSettings(panel)
	if self.ShownPanel == panel then return end
	self:CloseFloating()
	self.ShownPanel = panel
	panel.OpenedAt = os.clock()
	panel.Slide = -6
	panel.Follow()
	panel.Fader:Show()
	animate(panel, "Slide", 0, "Settle", { Step = panel.Follow })
	panel.Paint()
end

function Window:CloseSettings()
	local panel = self.ShownPanel
	if not panel then return end
	self.ShownPanel = nil
	-- A list or colour picker opened from inside the panel goes with it.
	local dropdown = self.OpenDropdown
	if dropdown and dropdown.Input:IsDescendantOf(panel.Frame) then dropdown:Toggle(false) end
	local popup = self.ActivePopup
	if popup and popup.Anchor and popup.Anchor:IsDescendantOf(panel.Frame) then self:ClosePopup() end
	if self.Listening and self.Listening.Chip and self.Listening.Chip:IsDescendantOf(panel.Frame) then
		local listening = self.Listening
		self.Listening, listening.Listening = nil, false
		listening.Refresh()
	end
	animate(panel, "Slide", -4, "Fast", { Step = panel.Follow })
	panel.Fader:Hide()
	panel.Paint()
end

function Window:ClosePopup()
	local popup = self.ActivePopup
	if not popup then return end
	self.ActivePopup = nil
	self.LastPopupAnchor, self.LastPopupTime = popup.Anchor, os.clock()
	if popup.OnClose then popup.OnClose() end
	local position = popup.Frame.Position
	place(popup.Frame, "Position", Offset(position.X.Offset, position.Y.Offset - 4), not Instant, "Fast")
	popup.Fader:Hide()
end

function Window:_openPopup(popup, anchor, absolute)
	if self.LastPopupAnchor == anchor and os.clock() - self.LastPopupTime < 0.2 then return false end
	self:ClosePopup()
	local point = toLayer(absolute)
	local viewport, size = self.Screen.AbsoluteSize, popup.Frame.Size
	local x = math.clamp(floor(point.X), 8, math.max(8, viewport.X - size.X.Offset - 8))
	local y = math.clamp(floor(point.Y), 8, math.max(8, viewport.Y - size.Y.Offset - 8))
	popup.Anchor = anchor
	popup.Frame.Position = Offset(x, y - 6)
	place(popup.Frame, "Position", Offset(x, y), not Instant, "Settle")
	popup.Fader:Show()
	self.ActivePopup = popup
	return true
end

-- One keybind at a time waits for a key; the one that was waiting gives up.
function Window:_Listen(Object)
	local Previous = self.Listening
	if Previous and Previous ~= Object then
		Previous.Listening = false
		Previous.Refresh()
	end
	self.Listening = Object
	Object.Listening = true
	Object.Refresh()
end

local function BindTitle(Bind)
	local BindSection = Bind.Owner and Bind.Owner.Section
	local BindTab = BindSection and BindSection.Tab
	local BindName = Bind.Name or "Keybind"
	if BindTab and BindSection.Name and BindTab.Name then return BindName .. " (" .. BindTab.Name .. " > " .. BindSection.Name .. ")" end
	return BindName
end

-- Gives a keybind the key the user picked. When something else already has it, asks first: share it,
-- take it away from the others, or leave things as they were.
function Window:_Bind(Object, Key)
	local Own = Object.MirrorOf or Object
	-- the key that opens the menu has to stay a key: cleared, or on a mouse button, the menu could not be closed
	if Own.KeepsKey and not (Key and Key.EnumType == Enum.KeyCode) then
		Object.Refresh()
		return
	end
	local Others, Names, KeepsMenu = {}, {}, false
	if Key and Key ~= Object.Key then
		-- the menu key counts whether or not a settings page with its own keybind was built
		if Key == self.MenuKey and Object ~= self.MenuBind then
			KeepsMenu = true
			table.insert(Names, "Menu Key (opens this menu)")
		end
		for _, Bind in self.Binds do
			if Bind.Key == Key and Bind ~= Object and Bind ~= Own and Bind ~= self.MenuBind and not Bind.MirrorOf then
				table.insert(Others, Bind)
				table.insert(Names, BindTitle(Bind))
			end
		end
	end
	if #Names == 0 then
		Object:Set(Key)
		return
	end
	Object.Refresh()

	local Lines = {}
	for Index, BindName in Names do
		if Index > 4 then
			table.insert(Lines, "and " .. (#Names - 4) .. " more")
			break
		end
		table.insert(Lines, BindName)
	end
	local Buttons = {
		{ Text = "Cancel", Cancel = true },
		{ Text = "Use Both", Primary = KeepsMenu, Callback = function() Object:Set(Key) end },
	}
	-- the menu key is never taken away: without it the menu could not be opened again
	if not KeepsMenu then
		table.insert(Buttons, { Text = "Replace", Primary = true, Callback = function()
			for _, Bind in Others do Bind:Set(nil) end
			Object:Set(Key)
		end })
	end
	self:Dialog({
		Title = keyName(Key) .. " is already bound",
		Text = "It is used by:\n" .. table.concat(Lines, "\n") .. "\n\nBind it to " .. (Own.Name or "this") .. " as well" .. (KeepsMenu and "?" or ", or move it here?"),
		Width = 340,
		Buttons = Buttons,
	})
end

function Window:OpenKeybindMenu(chip, object)
	local menu = self.KeybindMenu
	menu.Target = object
	menu.Paint(false)
	local p, s = chip.AbsolutePosition, chip.AbsoluteSize
	self:_openPopup(menu, chip, Vec2(p.X, p.Y + s.Y + Metrics.Gap))
end

function Window:OpenPicker(swatch, color)
	local picker = self.Picker
	if self.LastPopupAnchor == swatch and os.clock() - self.LastPopupTime < 0.2 then return end
	local p, s = swatch.AbsolutePosition, swatch.AbsoluteSize
	picker.Target = color
	picker.Sync()
	self:_openPopup(picker, swatch, Vec2(p.X - 8, p.Y + s.Y + Metrics.Pad))
end

function Window:_clamped(target, x, y)
	local screen, size, anchor = self.Screen.AbsoluteSize, target.AbsoluteSize, target.AnchorPoint
	local keep = math.min(60, size.X)
	local left = math.clamp(x - anchor.X * size.X, keep - size.X, math.max(keep - size.X, screen.X - keep))
	local top = math.clamp(y - anchor.Y * size.Y, 0, math.max(0, screen.Y - 30))
	return Offset(round(left + anchor.X * size.X), round(top + anchor.Y * size.Y))
end

function Window:_modalPosition(offsetY)
	return Offset(floor((self.Width - 420) / 2), floor((self.Height - 340) / 2) + offsetY)
end

-- Sizes stay even so a centre anchor still lands on whole pixels.
local function evenClamp(value, minimum, maximum)
	local clamped = math.clamp(floor(value), minimum, math.max(minimum, maximum))
	return clamped - clamped % 2
end

-- The tab list and search box must both fit, however many tabs were added.
function Window:_minHeight()
	local needed = math.ceil(self.SidebarY + Metrics.TabH / 2 + Metrics.Gap + Metrics.SearchH + Metrics.Pad)
	return evenClamp(math.max(self.MinSize.Y, needed + needed % 2), 0, math.huge)
end

function Window:_applySize(width, height)
	self.Width, self.Height = width, height
	self.ColumnW = (width - Metrics.ContentX - Metrics.Pad * 3) / 2
	self.Holder.Size = Offset(width, height)
	self.Park.Size = Offset(width - Metrics.ContentX, height - Metrics.Pad * 2)
	for _, tab in self.Tabs do
		local columnW = tab.Wide and self.ColumnW * 2 + Metrics.Pad or self.ColumnW
		for index, column in tab.Columns do
			local x = Metrics.Pad + (index - 1) * (self.ColumnW + Metrics.Pad)
			column.Scroll.Position = Offset(x, 0)
			column.Scroll.Size = Dim2(0, columnW, 1, 0)
			column.FadeTop.Position, column.FadeTop.Size = Offset(x, 0), Offset(columnW, 14)
			column.FadeBottom.Position, column.FadeBottom.Size = Dim2(0, x, 1, -14), Offset(columnW, 14)
			column:ClampScroll()
			if column.Scroll.CanvasPosition.Y > column.Target then
				snap(column.Scroll, "CanvasPosition", Vec2(0, column.Target))
			end
		end
	end
	for _, job in self.ResizeJobs do job() end
	if self.Search and not self.Search.Open then self.Search.Modal.Position = self:_modalPosition(0) end
end

-- Resizes from code, keeping the window's top-left corner where it is.
function Window:SetSize(width, height)
	width = evenClamp(width, self.MinSize.X, math.huge)
	height = evenClamp(height, self:_minHeight(), math.huge)
	local position = self.Holder.Position
	snap(self.Holder, "Position", Offset(position.X.Offset + (width - self.Width) / 2, position.Y.Offset + (height - self.Height) / 2))
	self.Moved[self.Holder] = true
	self:_applySize(width, height)
	if self.Places.Window then
		self:_notePlace(self.Holder)
		self:_savePlaces()
	end
end

function Window:_beginResize(axisX, axisY, onEnd)
	if self.Search.Open then return end
	self:CloseFloating()
	local start, startW, startH = mousePos(), self.Width, self.Height
	local minHeight = self:_minHeight()
	local position = self.Holder.Position
	local left, top = position.X.Offset - startW / 2, position.Y.Offset - startH / 2
	beginDrag(function(point)
		local delta, screen = point - start, self.Screen.AbsoluteSize
		local width = axisX == 1 and evenClamp(startW + delta.X, self.MinSize.X, screen.X - left - 4) or startW
		local height = axisY == 1 and evenClamp(startH + delta.Y, minHeight, screen.Y - top - 4) or startH
		if width == self.Width and height == self.Height then return end
		self.Moved[self.Holder] = true
		snap(self.Holder, "Position", Offset(left + width / 2, top + height / 2))
		self:_applySize(width, height)
		self:_notePlace(self.Holder)
	end, function()
		self:_savePlaces()
		if onEnd then onEnd() end
	end)
end

function Window:_buildResize()
	local hovering, resizing = 0, false
	local color = function() return (hovering > 0 or resizing) and Current.InactiveText or Current.Outline end
	local grip = makeIcon(self.Root, "grip", 12, color, "Tab", { AnchorPoint = Vec2(1, 1), Position = Dim2(1, -2, 1, -2), ZIndex = 15 })
	local function handle(name, position, size, anchor, axisX, axisY)
		local button = new("TextButton", { Name = name, AnchorPoint = anchor, Position = position, Size = size, ZIndex = 16 }, self.Root)
		hoverable(button, function() hovering += 1; grip.Update() end, function() hovering -= 1; grip.Update() end)
		button.MouseButton1Down:Connect(function()
			resizing, self.Resizing = true, true
			grip.Update()
			self:_beginResize(axisX, axisY, function()
				resizing, self.Resizing = false, false
				grip.Update()
			end)
		end)
		table.insert(self.ResizeHandles, button)
	end
	handle("ResizeRight", Dim2(1, 3, 0, 12), Dim2(0, 6, 1, -30), Vec2(1, 0), 1, 0)
	handle("ResizeBottom", Dim2(0, 12, 1, 3), Dim2(1, -30, 0, 6), Vec2(0, 1), 0, 1)
	handle("ResizeCorner", Dim2(1, 3, 1, 3), Offset(18, 18), Vec2(1, 1), 1, 1)
end

function Window:IsDragging()
	return DragDepth > 0
end

-- Turns the window and popup shadows off or on. UIShadow is new, and its blur can cost a lot to draw
-- on some machines; this is also a quick way to see whether it's behind a frame-rate drop.
function Window:SetShadows(enabled)
	self.ShadowsOff = not enabled
	for shadow, parent in ShadowParents do
		shadow.Parent = enabled and parent or nil
	end
end

function Window:SetInstant(Enabled)
	Instant = Enabled == true
end

function Window:_makeDraggable(handle, target, allowed)
	handle.InputBegan:Connect(function(input)
		if not isClick(input) then return end
		local start, origin = mousePos(), target.Position
		if allowed and not allowed(start) then return end
		beginDrag(function(point)
			local delta = point - start
			if delta.Magnitude < 1 and not self.Moved[target] then return end
			self.Moved[target] = true
			local goal = self:_clamped(target, origin.X.Offset + delta.X, origin.Y.Offset + delta.Y)
			self:_notePlace(target, goal)
			place(target, "Position", goal, not Instant, "Follow")
		end, function()
			if self.Moved[target] then self:_savePlaces() end
		end)
	end)
end

-- Input can reach the window background through anything above it, so check the pointer directly.
function Window:_overControl(point)
	if self.Search.Open then return true end
	if self.OpenDropdown and inside(self.OpenDropdown.Panel, point) then return true end
	if self.ActivePopup and inside(self.ActivePopup.Frame, point) then return true end
	if self.ShownPanel and inside(self.ShownPanel.Frame, point) then return true end
	if inside(self.SearchButton, point) then return true end
	for _, handle in self.ResizeHandles do
		if inside(handle, point) then return true end
	end
	for _, tab in self.Tabs do
		if inside(tab.Button, point) then return true end
	end
	if self.CurrentTab then
		for _, column in self.CurrentTab.Columns do
			if inside(column.Scroll, point) then
				for _, section in column.Sections do
					if inside(section.Root, point) then return true end
				end
			end
		end
	end
	return false
end

function Window:_popupFrame(width, height)
	local wrapper = new("Frame", { Size = Offset(width, height), Visible = false, Active = true }, self.Popups)
	-- A button, so nothing beneath the popup can take the click.
	local body = new("TextButton", { Bg = "Background", Size = Dim2(1, 0, 1, 0), Radius = Metrics.PopupRadius, Border = "Outline" }, wrapper)
	addShadow(body, "Large")
	local controls = {}
	self:_makeDraggable(body, wrapper, function(point)
		for _, control in controls do
			if inside(control, point, 6) then return false end
		end
		return true
	end)
	return wrapper, body, controls
end

function Window:_buildKeybindMenu()
	local pad, gap, rowH = Metrics.Pad, Metrics.Gap, Metrics.InputH
	local width = 202
	local inner = width - pad * 2
	local half = (inner - gap) / 2
	local frame, body, controls = self:_popupFrame(width, pad * 2 + rowH * 2 + gap)
	local menu = { Frame = frame, Fader = newGroupFader(frame, body, 16), Target = nil }
	local pill = new("Frame", { Bg = "Accent", Size = Offset(half - 2, rowH - 2), Position = Offset(pad + half + gap + 1, pad + 1), Radius = Metrics.Radius, Border = "Outline" }, body)
	addGradient(pill)
	local onToggle = new("TextButton", { Position = Offset(pad, pad), Size = Offset(half, rowH), ZIndex = 2 }, body)
	centeredLabel(onToggle, half, { Text = "On Toggle", RowH = rowH })
	local onHold = new("TextButton", { Position = Offset(pad + half + gap, pad), Size = Offset(half, rowH), ZIndex = 2 }, body)
	centeredLabel(onHold, half, { Text = "On Hold", RowH = rowH })
	local reset = new("TextButton", { Position = Offset(pad + 1, pad + rowH + gap + 1), Size = Offset(inner - 2, rowH - 2), Radius = Metrics.Radius, Border = "Outline", BackgroundTransparency = 0 }, body)
	interactive(reset, "Element")
	addGradient(reset)
	table.insert(controls, onToggle)
	table.insert(controls, onHold)
	table.insert(controls, reset)
	local center = floor(inner / 2)
	makeIcon(reset, "reset", 14, "Text", "Element", { Position = Offset(center - 32, 5) })
	label(reset, { Text = "Reset", X = center - 12, RowH = rowH - 2, W = 50 })

	function menu.Paint(animated)
		local target = menu.Target
		if not target then return end
		local x = target.Mode == "Hold" and pad + half + gap or pad
		place(pill, "Position", Offset(x + 1, pad + 1), animated, "Knob")
	end
	onToggle.MouseButton1Click:Connect(function()
		if menu.Target then menu.Target.Mode = "Toggle"; menu.Paint(true); changed(menu.Target, menu.Target.Key, menu.Target.Mode) end
	end)
	onHold.MouseButton1Click:Connect(function()
		if menu.Target then menu.Target.Mode = "Hold"; menu.Paint(true); changed(menu.Target, menu.Target.Key, menu.Target.Mode) end
	end)
	reset.MouseButton1Click:Connect(function()
		local target = menu.Target
		if target and not (target.MirrorOf or target).KeepsKey then target:Set(nil) end
		self:ClosePopup()
	end)
	self.KeybindMenu = menu
end

function Window:_buildPicker()
	local pad, gap = Metrics.Pad, Metrics.Gap
	local width = 216
	local svW, svH, barW = width - pad * 3 - 12, 168, 12
	local alphaY = pad + svH + pad
	local labelY = alphaY + barW + pad
	local inputY = labelY + Metrics.Row + gap
	local frame, body, controls = self:_popupFrame(width, inputY + Metrics.InputH + pad)
	local picker = { Frame = frame, Fader = newGroupFader(frame, body, 16), Target = nil, H = 0, S = 0, V = 1, Alpha = 0, Dragging = false }

	local sv = new("Frame", { BackgroundTransparency = 0, Position = Offset(pad + 1, pad + 1), Size = Offset(svW - 2, svH - 2), Radius = Metrics.Radius, Border = "Outline" }, body)
	local white = new("Frame", { BackgroundTransparency = 0, BackgroundColor3 = Color3.new(1, 1, 1), Size = Dim2(1, 0, 1, 0), Radius = Metrics.Radius }, sv)
	new("UIGradient", { Transparency = NumberSequence.new(0, 1) }, white)
	local black = new("Frame", { BackgroundTransparency = 0, BackgroundColor3 = Color3.new(0, 0, 0), Size = Dim2(1, 0, 1, 0), Radius = Metrics.Radius }, sv)
	new("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(1, 0) }, black)

	local function ringKnob(parent)
		local size = Metrics.PickerKnob
		local knob = new("Frame", { Name = "Knob", BackgroundTransparency = 0, AnchorPoint = Vec2(0.5, 0.5), Size = Offset(size, size), Radius = FULL, ZIndex = 3 }, parent)
		local ring = new("UIStroke", { Thickness = 2 }, knob)
		bind(ring, "Color", "Text")
		addShadow(knob, "PickerKnob")
		return knob
	end
	local svKnob = ringKnob(sv)
	picker.SVKnob = svKnob
	-- The knob's centre travels 6px inside each edge, matching the original.
	local INSET = (Metrics.PickerKnob + 4) / 2 - 1
	local function along(scale) return round(INSET - INSET * 2 * scale) end
	local function fromPointer(position, origin, length)
		return clamp01((position - origin - INSET) / (length - INSET * 2))
	end

	local hue = new("Frame", { BackgroundTransparency = 0, BackgroundColor3 = Color3.new(1, 1, 1), Position = Offset(pad * 2 + svW + 1, pad + 1), Size = Offset(barW - 2, svH - 2), Radius = Metrics.Radius, Border = "Outline" }, body)
	local keys = {}
	for index = 0, 6 do
		table.insert(keys, ColorSequenceKeypoint.new(index / 6, Color3.fromHSV((index / 6) % 1, 1, 1)))
	end
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(keys) }, hue)
	local hueKnob = ringKnob(hue)

	local alphaBar = new("Frame", { Bg = "Background", Position = Offset(pad + 1, alphaY + 1), Size = Offset(width - pad * 2 - 2, barW - 2), Radius = Metrics.Radius, Border = "Outline" }, body)
	-- A CanvasGroup is the only container whose UICorner clips its children, so the square
	-- checker cells stay inside the rounded ends.
	local alphaClip = new("CanvasGroup", { Name = "AlphaClip", BackgroundTransparency = 0, BackgroundColor3 = Color3.new(1, 1, 1), Size = Dim2(1, 0, 1, 0), Radius = Metrics.Radius }, alphaBar)
	for column = 0, 48 do
		for row = 0, 2 do
			if (column + row) % 2 == 1 then
				new("Frame", { BackgroundTransparency = 0, BackgroundColor3 = RGB(190, 190, 190), Position = Offset(column * 4, row * 4), Size = Offset(4, 4) }, alphaClip)
			end
		end
	end
	local alphaFill = new("Frame", { BackgroundTransparency = 0, Size = Dim2(1, 0, 1, 0) }, alphaClip)
	new("UIGradient", { Transparency = NumberSequence.new(0, 1) }, alphaFill)
	local alphaKnob = ringKnob(alphaBar)

	label(body, { Text = "Animations", X = pad, Y = labelY })
	local holder = new("Frame", { Position = Offset(pad, inputY), Size = Offset(width - pad * 2, Metrics.InputH) }, body)
	for _, control in { sv, hue, alphaBar, holder } do table.insert(controls, control) end

	local function paint()
		local color = Color3.fromHSV(picker.H, picker.S, picker.V)
		local pure = Color3.fromHSV(picker.H, 1, 1)
		sv.BackgroundColor3 = pure
		svKnob.BackgroundColor3 = color
		svKnob.Position = Dim2(picker.S, along(picker.S), 1 - picker.V, along(1 - picker.V))
		hueKnob.Position = Dim2(0.5, 0, picker.H, along(picker.H))
		hueKnob.BackgroundColor3 = pure
		alphaFill.BackgroundColor3 = color
		alphaKnob.Position = Dim2(picker.Alpha, along(picker.Alpha), 0.5, 0)
		alphaKnob.BackgroundColor3 = color
	end

	local function commit()
		paint()
		if picker.Target then picker.Target:Set(Color3.fromHSV(picker.H, picker.S, picker.V), picker.Alpha) end
	end

	function picker.Sync()
		local target = picker.Target
		if not target then return end
		local h, s, v = target.Value:ToHSV()
		if s > 0 and v > 0 then picker.H = h end
		picker.S, picker.V, picker.Alpha = s, v, target.Alpha or 0
		paint()
		if picker.Animation then picker.Animation:Set(target.Animation or "None", true) end
	end

	-- Each hit area overhangs its control so knobs resting on an edge can still be grabbed.
	local function dragArea(area, knob, update)
		local hit = new("TextButton", { Position = Offset(-6, -6), Size = Dim2(1, 12, 1, 12), ZIndex = 5 }, area)
		hit.InputBegan:Connect(function(input)
			if not isClick(input) then return end
			picker.Dragging = true
			update(mousePos())
			beginDrag(update, function() picker.Dragging = false end)
		end)
	end
	dragArea(sv, svKnob, function(point)
		picker.S = fromPointer(point.X, sv.AbsolutePosition.X, sv.AbsoluteSize.X)
		picker.V = 1 - fromPointer(point.Y, sv.AbsolutePosition.Y, sv.AbsoluteSize.Y)
		commit()
	end)
	dragArea(hue, hueKnob, function(point)
		picker.H = math.min(fromPointer(point.Y, hue.AbsolutePosition.Y, hue.AbsoluteSize.Y), 0.9999)
		commit()
	end)
	dragArea(alphaBar, alphaKnob, function(point)
		picker.Alpha = fromPointer(point.X, alphaBar.AbsolutePosition.X, alphaBar.AbsoluteSize.X)
		commit()
	end)

	self.Picker = picker
	picker.Animation = buildDropdown(self, holder, {
		Options = { "None", "Rainbow", "Pulse" }, Default = "None", MaxRows = 3,
		Callback = function(value)
			local target = picker.Target
			if not target then return end
			target.Animation = value
			-- an element and its copy in Favourites go together
			local twin = target.MirrorOf or target.Mirror
			if twin then twin.Animation = value end
		end,
	})
	picker.OnClose = function() picker.Animation:Toggle(false) end
end

-- Scores how well `needle` matches `text`: exact, then prefix, then the start of a word, then anywhere,
-- then the letters in order with gaps ("fvsz" finds "FOV Size"). Returns the score and the matched byte ranges.
local function matchScore(text, needle, exactOnly)
	local haystack = string.lower(text)
	local first, last = string.find(haystack, needle, 1, true)
	if exactOnly and not first then return nil end
	if first then
		local wordStart = first == 1 or string.find(string.sub(haystack, first - 1, first - 1), "[%s%p]") ~= nil
		local score = (haystack == needle and 1000) or (first == 1 and 800) or (wordStart and 600) or (400 - first)
		return score, { { first, last } }
	end
	local ranges, score, from, previous = {}, 100, 1, -2
	for index = 1, #needle do
		local at = string.find(haystack, string.sub(needle, index, index), from, true)
		if not at then return nil end
		local wordStart = at == 1 or string.find(string.sub(haystack, at - 1, at - 1), "[%s%p]") ~= nil
		score += (at == previous + 1 and 12 or 0) + (wordStart and 10 or 0) - math.min(at - from, 6)
		local last_ = ranges[#ranges]
		if last_ and last_[2] == at - 1 then last_[2] = at else table.insert(ranges, { at, at }) end
		previous, from = at, at + 1
	end
	return score, ranges
end

function Window:_buildSearch()
	local width, height, pad = 420, 340, Metrics.Pad
	local rowPitch = 48
	local MAX_ROWS = 40 -- rows built at once; the count still reports every match
	local host = new("Frame", { Name = "SearchHost", Size = Dim2(1, 0, 1, 0), Visible = false, ZIndex = 20 }, self.Root)
	local overlay = new("TextButton", {
		BackgroundTransparency = 0.45, BackgroundColor3 = Color3.new(0, 0, 0), Size = Dim2(1, 0, 1, 0), Radius = Metrics.WindowRadius,
	}, host)
	local modal = new("TextButton", {
		Bg = "Background", Position = self:_modalPosition(0), Size = Offset(width, height), Radius = Metrics.WindowRadius, Border = "Outline",
	}, overlay)
	label(modal, { Text = "Search", TextSize = 14, Weight = Enum.FontWeight.SemiBold, X = pad * 2, Y = pad + 2, RowH = 20, W = 200 })
	-- Right-aligned by measurement, so the count sits on a whole pixel.
	local count = label(modal, { Fg = "InactiveText", TextSize = 11, X = width - pad * 2 - 120, Y = pad + 2, RowH = 20, W = 120 })
	local countY = count.Position.Y.Offset
	count:GetPropertyChangedSignal("TextBounds"):Connect(function()
		count.Position = Offset(width - pad * 2 - math.ceil(count.TextBounds.X), countY)
	end)
	local field = new("Frame", { Bg = "Inline", Position = Offset(pad * 2 + 1, 43), Size = Offset(width - pad * 4 - 2, 34), Radius = Metrics.PillRadius, Border = "Outline" }, modal)
	makeIcon(field, "search", 14, "InactiveText", "Inline", { Position = Offset(10, 10) })
	local input = animatedInput(field, { Position = Offset(34, 0), Size = Dim2(1, -44, 1, 0), RowH = 34, TextSize = 13, Placeholder = "Type to search..." })
	local box = input.Box
	local resultsH = height - 88 - pad - 24
	local results = new("ScrollingFrame", {
		Position = Offset(pad * 2, 88), Size = Offset(width - pad * 4 + 6, resultsH), CanvasSize = Offset(0, 0),
		ScrollBarThickness = 2, ScrollBarImageTransparency = 0,
	}, modal)
	bind(results, "ScrollBarImageColor3", "Accent")
	label(modal, { Fg = "InactiveText", Text = "\u{2191} \u{2193}  choose      Enter  open      Esc  close", TextSize = 11, X = pad * 2, Y = height - pad - 18, RowH = 16, W = width - pad * 4 })
	local hint = centeredLabel(modal, width, { Fg = "InactiveText", Text = "Find any tab, section or setting", Y = 160 })

	local search = {
		Overlay = overlay, Modal = modal, Fader = newGroupFader(host, overlay, 0), Open = false, Rows = {}, Dirty = false,
		Box = box, Input = input, Order = {}, Selected = 1, CountLabel = count,
	}

	local function goTo(entry)
		self:CloseSearch()
		if entry.Page then
			self:SelectTab(entry)
			return
		end
		-- An element in a settings panel: go to the element with the cog, then open its panel.
		local panel = entry.Section and entry.Section.IsPanel and entry.Section or nil
		local flashed = entry
		if panel then entry = panel.OwnerItem end
		local section = entry.Section or entry
		self:SelectTab(section.Tab)
		if entry.Section and section.Collapsed then section:SetCollapsed(false) end
		section.Column:ScrollTo(section.Y + (entry.Section and section.HeaderH + entry.Y or 0) - 40)
		if panel then self:OpenSettings(panel) end
		local target = flashed.Frame or flashed.Card
		if target then
			local flash = new("Frame", {
				Name = "SearchFlash",
				Bg = "Accent", BackgroundTransparency = 0.7, Position = Offset(-6, -3), Size = Dim2(1, 12, 1, 6), Radius = Metrics.Radius, ZIndex = 0,
			}, target)
			task.delay(0.2, function()
				animate(flash, "BackgroundTransparency", 1, "Soft", { Done = function() flash:Destroy() end })
			end)
		end
	end

	-- Each measured prefix gets a hidden label of its own that keeps that text. Roblox can lay text out
	-- after it is set, so one shared label read straight after a change can report the previous text's
	-- width. Here a late width arrives as a TextBounds signal and the highlights are placed again.
	local meters, meterCount, remarkQueued = {}, 0, false
	local remark

	local function widthOf(text)
		if text == "" then return 0 end
		text = applyCase(text)
		local meter = meters[text]
		if not meter then
			meter = { Label = new("TextLabel", { Text = text, TextSize = 13, TextTransparency = 1, Position = Offset(0, height + 40), Size = Offset(10, 18) }, modal) }
			meter.Width = meter.Label.TextBounds.X
			meters[text], meterCount = meter, meterCount + 1
			meter.Label:GetPropertyChangedSignal("TextBounds"):Connect(function()
				local width = meter.Label.TextBounds.X
				if width == meter.Width then return end
				meter.Width = width
				if not remarkQueued then
					remarkQueued = true
					task.defer(remark)
				end
			end)
		end
		return round(meter.Width)
	end

	-- Measured prefixes are kept while their rows are shown, and dropped between searches.
	local function clearMeters()
		for _, meter in meters do meter.Label:Destroy() end
		table.clear(meters)
		meterCount = 0
	end

	-- Soft highlights behind the matched letters of a result's name.
	local function mark(row, name, ranges)
		row.MarkName, row.MarkRanges = name, ranges
		local hidden = not row.Revealed
		for _, old in row.Marks do old:Destroy() end
		row.Marks = {}
		local limit = width - pad * 4 - 14 - 90
		for _, range in ranges do
			local x1, x2 = widthOf(string.sub(name, 1, range[1] - 1)), widthOf(string.sub(name, 1, range[2]))
			if x1 < limit then
				table.insert(row.Marks, new("Frame", {
					Bg = "Accent", BackgroundTransparency = hidden and 1 or 0.72, Position = Offset(13 + x1, 5), Size = Offset(math.min(x2, limit) - x1 + 2, 18),
					Radius = Metrics.SmallRadius, ZIndex = 1,
				}, row.Frame))
			end
		end
	end

	function remark()
		remarkQueued = false
		for _, row in search.Rows do
			if not row.Retired and row.MarkName then mark(row, row.MarkName, row.MarkRanges) end
		end
	end

	local function paintSelection(animated)
		for _, row in search.Rows do
			local selected = row.Index == search.Selected
			place(row.Frame, "BackgroundTransparency", selected and 0.35 or 1, animated, "Fast")
		end
	end

	local function select(index, fromKeyboard)
		local total = #search.Order
		if total == 0 then return end
		search.Selected = math.clamp(index, 1, total)
		paintSelection(true)
		if fromKeyboard then
			-- Keep the chosen row in view.
			local top = (search.Selected - 1) * rowPitch
			local view = results.CanvasPosition.Y
			if top < view then
				animate(results, "CanvasPosition", Vec2(0, top), "Smooth")
			elseif top + rowPitch > view + resultsH then
				animate(results, "CanvasPosition", Vec2(0, top + rowPitch - resultsH), "Smooth")
			end
		end
	end
	search.Select = select

	local function valueOf(entry)
		local owner = self.FlagOwners[entry]
		if not owner then return "" end
		if entry.Kind == "Toggle" then return owner.Value and "On" or "Off" end
		if entry.Kind == "Option" then return owner:IsSelected(entry.Option) and "On" or "Off" end
		if owner.Display then return owner.Display() end
		if entry.Kind == "Colorpicker" then return "#" .. owner.Value:ToHex() end
		if entry.Kind == "Keybind" then return keyName(owner.Key) end
		if entry.Kind == "Textbox" then return owner.Value end
		return ""
	end

	local function makeRow(entry, data, y)
		local frame = new("TextButton", {
			Bg = "HoveredElement", BackgroundTransparency = 1, Position = Offset(10, y), Size = Offset(width - pad * 4, 44), Radius = Metrics.Radius,
		}, results)
		NoFade[frame] = true
		local row = { Frame = frame, Y = y, Retired = false, Marks = {}, Entry = entry }
		row.Bar = new("Frame", { Bg = "Accent", BackgroundTransparency = 1, Position = Offset(4, 8), Size = Offset(3, 28), Radius = Metrics.SmallRadius }, frame)
		row.Name = label(frame, { Text = data.Name, TextSize = 13, X = 14, Y = 5, RowH = 18, TextTransparency = 1, Right = 96, Truncate = Enum.TextTruncate.AtEnd, ZIndex = 2 })
		row.Sub = label(frame, { Fg = "InactiveText", Text = data.Sub, TextSize = 11, X = 14, Y = 22, RowH = 16, TextTransparency = 1, Right = 10, Truncate = Enum.TextTruncate.AtEnd, ZIndex = 2 })
		row.Value = label(frame, { Fg = "InactiveText", TextSize = 11, X = width - pad * 4 - 90, Y = 6, RowH = 16, W = 80, TextTransparency = 1, Truncate = Enum.TextTruncate.AtEnd, ZIndex = 2 })
		hoverable(frame, function()
			if row.Index then select(row.Index) end
		end, function() end)
		frame.MouseButton1Click:Connect(function() goTo(entry) end)
		return row
	end

	local function sync()
		if meterCount > 300 then clearMeters() end
		local text = box.Text
		local tokens = {}
		for token in string.gmatch(string.lower(text), "%S+") do table.insert(tokens, token) end
		local found, matched = {}, 0
		if #tokens > 0 then
			-- A word that appears somewhere as typed only matches that way; letters-in-order matching
			-- is the fallback for words that match nothing directly, so it can't flood good results.
			local direct = {}
			local function names()
				local list = {}
				for _, tab in self.Tabs do table.insert(list, tab.Name) end
				for _, section in self.Sections do table.insert(list, section.Name) end
				for _, item in self.Index do if item.Name then table.insert(list, item.Name) end end
				return list
			end
			local allNames = names()
			for _, token in tokens do
				for _, name in allNames do
					if string.find(string.lower(name), token, 1, true) then direct[token] = true break end
				end
			end
			local position = 0
			local function consider(entry, name, parts, kind, bonus)
				position += 1
				if not name then return end
				local total, ranges, path = 0, {}, nil
				for _, token in tokens do
					local score, hits = matchScore(name, token, direct[token])
					if score then
						total += score
						for _, range in hits do table.insert(ranges, range) end
					else
						-- A word can also match where the entry lives, such as its tab or section.
						path = path or table.concat(parts, " ")
						local pathScore = matchScore(path, token, true)
						if not pathScore then return end
						total += pathScore * 0.3
					end
				end
				table.insert(found, { Entry = entry, Name = name, Parts = parts, Kind = kind, Score = total + bonus, Ranges = ranges, Position = position })
			end
			-- Where an entry lives, from its sidebar category down: "Combat / Rage / Ragebot".
			local function trail(...)
				local parts = {}
				for _, part in { ... } do
					if part and part ~= "" then table.insert(parts, part) end
				end
				return parts
			end
			local function described(parts, kind)
				if #parts == 0 then return kind end
				return table.concat(parts, " / ") .. "  \u{00B7}  " .. kind
			end
			for _, tab in self.Tabs do
				local parts = trail(tab.Category)
				consider(tab, tab.Name, parts, "Tab", 40)
			end
			for _, section in self.Sections do
				local parts = trail(section.Tab.Category, section.Tab.Name)
				consider(section, section.Name, parts, "Section", 20)
			end
			for _, item in self.Index do
				-- Elements hidden by DependsOn aren't offered; there'd be nothing to scroll to.
				if item.Visible ~= false then
					local parts = trail(item.Section.Tab.Category, item.Section.Tab.Name, item.Section.Name, item.Group)
					consider(item, item.Name, parts, item.Kind, 0)
				end
			end
			table.sort(found, function(a, b)
				if a.Score ~= b.Score then return a.Score > b.Score end
				return a.Position < b.Position
			end)
			matched = #found
			while #found > MAX_ROWS do table.remove(found) end
			for _, data in found do data.Sub = described(data.Parts, data.Kind) end
		end

		local wanted = {}
		for _, data in found do wanted[data.Entry] = true end
		for entry, row in search.Rows do
			if not wanted[entry] then
				search.Rows[entry] = nil
				row.Retired = true
				row.Frame:Destroy()
			end
		end
		local fresh = 0
		search.Order = {}
		for index, data in found do
			local entry, y = data.Entry, (index - 1) * rowPitch
			table.insert(search.Order, { entry, data.Name, data.Sub })
			local row = search.Rows[entry]
			if row then
				row.Y = y
				animate(row.Frame, "Position", Offset(0, y), "Smooth")
			else
				row = makeRow(entry, data, y)
				search.Rows[entry] = row
				fresh += 1
				task.delay(math.min(fresh, 8) * 0.025, function()
					if row.Retired then return end
					animate(row.Frame, "Position", Offset(0, row.Y), "Smooth")
					animate(row.Bar, "BackgroundTransparency", 0, "Smooth")
					animate(row.Name, "TextTransparency", 0, "Smooth")
					animate(row.Sub, "TextTransparency", 0, "Smooth")
					animate(row.Value, "TextTransparency", 0, "Smooth")
					row.Revealed = true
					for _, highlight in row.Marks do animate(highlight, "BackgroundTransparency", 0.72, "Smooth") end
				end)
			end
			row.Index = index
			setText(row.Value, valueOf(entry))
			mark(row, data.Name, data.Ranges)
		end
		results.CanvasSize = Offset(0, #found * rowPitch)
		search.Selected = 1
		if results.CanvasPosition.Y > 0 then animate(results, "CanvasPosition", Vec2(0, 0), "Smooth") end
		paintSelection(false)
		if #tokens == 0 then
			setText(count, "")
		elseif matched > #found then
			setText(count, ("%d of %d results"):format(#found, matched))
		else
			setText(count, matched == 1 and "1 result" or matched .. " results")
		end
		setText(hint, #tokens == 0 and "Find any tab, section or setting" or "No results")
		hint.Visible = #found == 0
	end

	function search.Choose()
		if search.Dirty then
			search.Dirty = false
			sync()
		end
		local chosen = search.Order[search.Selected]
		if chosen then goTo(chosen[1]) end
	end

	box:GetPropertyChangedSignal("Text"):Connect(function() search.Dirty = true end)
	box.FocusLost:Connect(function(enterPressed)
		if not search.Open or stillFocused(box) then return end
		if UserInputService:IsKeyDown(Enum.KeyCode.Escape) then
			self:CloseSearch()
		elseif enterPressed then
			search.Choose()
		end
	end)
	overlay.MouseButton1Click:Connect(function() self:CloseSearch() end)
	search.Sync = sync
	self.Search = search
end

function Window:OpenSearch()
	local search = self.Search
	if search.Open or self.ActiveDialog then return end
	search.Open = true
	self:CloseFloating()
	search.Modal.Position = self:_modalPosition(10)
	place(search.Modal, "Position", self:_modalPosition(0), not Instant, "Smooth")
	search.Fader:Show()
	search.Box:CaptureFocus()
	local text = search.Box.Text
	if text == "" then
		search.Input.TypePlaceholder()
	else
		-- Reopening keeps the last search, selected so typing replaces it, and re-runs it so values
		-- and anything added since are current.
		search.Box.CursorPosition = #text + 1
		search.Box.SelectionStart = 1
		search.Dirty = true
	end
end

function Window:CloseSearch()
	local search = self.Search
	if not search.Open then return end
	search.Open = false
	search.Box:ReleaseFocus()
	place(search.Modal, "Position", self:_modalPosition(7), not Instant, "Fast")
	search.Fader:Hide()
end

function Window:SetVisible(visible)
	if self.Visible == visible then return end
	self.Visible = visible
	self:CloseFloating()
	self:_hideTip()
	if not visible then self:CloseSearch() end
	self.ModalButton.Visible = visible
	-- Only the opacity animates. Scaling the window would resize every piece of text with it.
	if visible then
		self.Fader:Show()
	else
		self.Fader:Hide()
	end
end

-- Swaps the logo beside the title and in the watermark. See the Logo and TintLogo options.
function Window:SetLogo(logo, tint)
	self.Logo, self.TintLogo = logo, tint == true
	for _, spot in self.LogoSpots do
		local old = spot.Icon
		spot.Icon = makeLogo(self, spot.Parent, spot.Size, spot.Position)
		old.Root:Destroy()
	end
end

-- Whether an open menu frees the cursor. Off, the mouse stays as the game has it: locked to the
-- centre in first person or shift lock, so the menu can only be clicked from third person.
function Window:SetUnlockMouse(enabled)
	self.UnlockMouse = enabled == true
	self.ModalButton.Modal = self.UnlockMouse
	if self.UnlockMouseToggle then self.UnlockMouseToggle:Set(self.UnlockMouse, true) end
end

function Window:Toggle()
	self:SetVisible(not self.Visible)
end

local ConfigMemory = {}
-- Where everything the menu saves is kept: Blossom.new's Folder moves it all, ConfigFolder the configs alone.
local DataFolder, ConfigFolder = "Blossom", "Blossom"
local function configPath(name) return ConfigFolder .. "/" .. name .. ".json" end
local function dataPath(name) return DataFolder .. "/" .. name end

-- makes a folder, and the ones above it
local function ensureFolder(path)
	if typeof(isfolder) ~= "function" or typeof(makefolder) ~= "function" then return end
	local made
	for part in string.gmatch(path, "[^/]+") do
		made = made and made .. "/" .. part or part
		if not isfolder(made) then makefolder(made) end
	end
end

-- An element's value in the form configs store it.
local function encodeValue(object)
	local value = object.Value
	if object.Swatch then
		value = { Color = object.Value:ToHex(), Alpha = object.Alpha, Animation = if object.Animation ~= "None" then object.Animation else nil }
	elseif object.Chip ~= nil then
		value = { Key = object.Key and object.Key.Name or false, Mode = object.Mode }
	elseif object.Multi then
		local list = {}
		for option, enabled in object.Value do
			if enabled then table.insert(list, option) end
		end
		value = list
	end
	return value
end

-- One bad entry (an old format, a removed key name) shouldn't stop the rest from loading.
local function decodeInto(object, value)
	pcall(function()
		if object.Swatch then
			-- a color saved with no animation stops the one it has
			object.Animation = if value.Animation == "Rainbow" or value.Animation == "Pulse" then value.Animation else "None"
			object:Set(Color3.fromHex(value.Color), value.Alpha)
		elseif object.Chip ~= nil then
			-- a config cannot leave the menu without a key to open it
			if object.KeepsKey and not (value.Key and not string.find(value.Key, "MouseButton", 1, true)) then return end
			object.Mode = value.Mode or object.Mode
			local key = nil
			if value.Key then
				key = string.find(value.Key, "MouseButton", 1, true) and Enum.UserInputType[value.Key] or Enum.KeyCode[value.Key]
			end
			object:Set(key)
		else
			object:Set(value)
		end
	end)
end

-- Sets every element there is from values by flag, the rest are put in Missing. The theme goes first: choosing one
-- sets every color, which the saved colors then change.
local function applyValues(flags, values, missing)
	for pass = 1, 2 do
		for flag, value in values do
			local object = flags[flag]
			if object then
				if (object.Early == true) == (pass == 1) then decodeInto(object, value) end
			elseif pass == 2 then
				missing[flag] = value
			end
		end
	end
end

function Window:_serialize()
	local data = {}
	-- Values for elements that aren't built right now (a plugin that's off) stay in the config.
	for flag, value in self.UnclaimedValues do data[flag] = value end
	for flag, object in self.Flags do
		local value = encodeValue(object)
		if value ~= nil then data[flag] = value end
	end
	return HttpService:JSONEncode(data)
end

function Window:_deserialize(json)
	local ok, data = pcall(HttpService.JSONDecode, HttpService, json)
	if not ok or type(data) ~= "table" then return false end
	-- values with no element yet are kept for one that appears later, such as one in a plugin that's off for now
	applyValues(self.Flags, data, self.UnclaimedValues)
	return true
end

-- The element registered under a flag, or nil.
function Window:GetFlag(flag)
	return self.Flags[flag]
end

-- Like element:OnChanged, by flag name. If nothing owns the flag yet the listener is queued and
-- attached by register/claimFlag when it appears, so load order between files doesn't matter.
function Window:OnFlag(flag, fn, fireNow)
	local object = self.Flags[flag]
	if object and object.OnChanged then return object:OnChanged(fn, fireNow) end
	self.PendingFlags = self.PendingFlags or {}
	local queue = self.PendingFlags[flag]
	if not queue then
		queue = {}
		self.PendingFlags[flag] = queue
	end
	return newListener(queue, fn, fireNow)
end

function Window:ListConfigs()
	local names = {}
	if typeof(listfiles) == "function" and typeof(isfolder) == "function" and isfolder(ConfigFolder) then
		local shared = ConfigFolder == DataFolder -- the menu's own files are not configs
		for _, path in listfiles(ConfigFolder) do
			local name = string.match(path, "([^/\\]+)%.json$")
			if name and not (shared and (name == "favourites" or name == "plugins" or name == "layout")) then table.insert(names, name) end
		end
	else
		for name in ConfigMemory do table.insert(names, name) end
	end
	table.sort(names)
	return names
end

local function writeConfig(name, json)
	if typeof(writefile) == "function" then
		ensureFolder(ConfigFolder)
		writefile(configPath(name), json)
	else
		ConfigMemory[name] = json
	end
end

function Window:SaveConfig(name)
	writeConfig(name, self:_serialize())
end

-- A config's text as it is stored, or nil.
function Window:ReadConfig(name)
	if typeof(readfile) == "function" and typeof(isfile) == "function" and isfile(configPath(name)) then
		return readfile(configPath(name))
	end
	return ConfigMemory[name]
end

function Window:LoadConfig(name)
	local json = self:ReadConfig(name)
	if json then return self:_deserialize(json) end
	return false
end

function Window:DeleteConfig(name)
	if typeof(delfile) == "function" and typeof(isfile) == "function" and isfile(configPath(name)) then
		delfile(configPath(name))
	end
	ConfigMemory[name] = nil
end

local AutoloadMemory

local function readAutoload()
	if typeof(readfile) == "function" and typeof(isfile) == "function" then
		local path = dataPath("autoload.txt")
		return isfile(path) and readfile(path) or nil
	end
	return AutoloadMemory
end

local function writeAutoload(name)
	if typeof(writefile) ~= "function" then
		AutoloadMemory = name
	elseif name then
		ensureFolder(DataFolder)
		writefile(dataPath("autoload.txt"), name)
	elseif typeof(delfile) == "function" and typeof(isfile) == "function" and isfile(dataPath("autoload.txt")) then
		delfile(dataPath("autoload.txt"))
	end
end

-------------------------------------------------------------------------------
-- Element menu: right-click any element for Reset, Favourite and Copy Flag. A favourite shows a
-- mirror of the element in the Favourites tab, linked to it in both directions.
-------------------------------------------------------------------------------

-- Where the window and the panels on screen were put, kept between runs on its own, not as part of a config:
-- { Window = { x, y, width, height }, Watermark = { x, y }, ... }
local LayoutStore = { Path = "Blossom/layout.json", Memory = {} }

function LayoutStore.read()
	local data = LayoutStore.Memory
	if typeof(readfile) == "function" and typeof(isfile) == "function" and isfile(LayoutStore.Path) then
		local ok, decoded = pcall(function() return HttpService:JSONDecode(readfile(LayoutStore.Path)) end)
		data = ok and type(decoded) == "table" and decoded or {}
	end
	local places = {}
	for name, at in data do
		if type(at) == "table" and type(at[1]) == "number" and type(at[2]) == "number" then places[name] = table.clone(at) end
	end
	return places
end

function LayoutStore.write(places)
	if typeof(writefile) ~= "function" then
		LayoutStore.Memory = table.clone(places)
		return
	end
	pcall(function()
		ensureFolder(DataFolder)
		writefile(LayoutStore.Path, HttpService:JSONEncode(places))
	end)
end

-- Notes where something with a place name has been put; _savePlaces writes it down.
function Window:_notePlace(target, position)
	local name = self.PlaceNames[target]
	if not name then return end
	position = position or target.Position
	local at = { position.X.Offset, position.Y.Offset }
	if target == self.Holder then at[3], at[4] = self.Width, self.Height end
	self.Places[name] = at
end

function Window:_savePlaces()
	LayoutStore.write(self.Places)
end

local FavouritesStore = { Path = "Blossom/favourites.json", Memory = {} }

function FavouritesStore.read()
	if typeof(readfile) == "function" and typeof(isfile) == "function" then
		if not isfile(FavouritesStore.Path) then return {} end
		local ok, data = pcall(function() return HttpService:JSONDecode(readfile(FavouritesStore.Path)) end)
		local list = {}
		if ok and type(data) == "table" then
			for _, flag in data do
				if type(flag) == "string" then table.insert(list, flag) end
			end
		end
		return list
	end
	return table.clone(FavouritesStore.Memory)
end

function FavouritesStore.write(list)
	if typeof(writefile) ~= "function" then
		FavouritesStore.Memory = table.clone(list)
		return
	end
	ensureFolder(DataFolder)
	writefile(FavouritesStore.Path, HttpService:JSONEncode(list))
end

-- Values are flat lists and maps, so a shallow copy is a full one.
local function copyValue(value)
	if type(value) == "table" then return table.clone(value) end
	return value
end

local function snapshotOf(object)
	if object.Swatch then return { Value = object.Value, Alpha = object.Alpha, Animation = object.Animation } end
	if object.Chip ~= nil then return { Key = object.Key, Mode = object.Mode } end
	return { Value = copyValue(object.Value) }
end

local function restoreFrom(object, snapshot, silent)
	if object.Swatch then
		object.Animation = snapshot.Animation
		object:Set(snapshot.Value, snapshot.Alpha, silent)
	elseif object.Chip ~= nil then
		object.Mode = snapshot.Mode
		object:Set(snapshot.Key)
	else
		object:Set(copyValue(snapshot.Value), silent)
	end
end

-- Shared configs hold only what differs from how the menu starts: the whole of it is too long to paste into a text box.
-- the value a config would store for an element nobody has touched
local function encodeDefault(object)
	local snapshot = object.ResetTo
	if object.Swatch then return { Color = snapshot.Value:ToHex(), Alpha = snapshot.Alpha } end
	if object.Chip ~= nil then return { Key = snapshot.Key and snapshot.Key.Name or false, Mode = snapshot.Mode } end
	if object.Multi then
		local list = {}
		for option, enabled in snapshot.Value do
			if enabled then table.insert(list, option) end
		end
		return list
	end
	return snapshot.Value
end

local function sameValue(a, b)
	if type(a) ~= "table" or type(b) ~= "table" then return a == b end
	if #a > 0 or #b > 0 then
		-- the options of a multi select come in no particular order
		a, b = table.clone(a), table.clone(b)
		table.sort(a, function(x, y) return tostring(x) < tostring(y) end)
		table.sort(b, function(x, y) return tostring(x) < tostring(y) end)
	end
	for key, value in a do
		if not sameValue(value, b[key]) then return false end
	end
	for key in b do
		if a[key] == nil then return false end
	end
	return true
end

-- A shared config is a short code, CT2:<toggles on>:<toggles off>:<the other values as JSON>. Only what differs
-- from how the menu starts is in it, and each setting is named by four characters worked out from its flag.
local SHARE_PREFIX = "CT2:"
local SHARE_DIGITS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

local function shortName(flag)
	local hash = 7
	for index = 1, #flag do
		hash = (hash * 131 + string.byte(flag, index)) % 16777213
	end

	local out = ""
	for _ = 1, 4 do
		local digit = hash % 64
		out ..= string.sub(SHARE_DIGITS, digit + 1, digit + 1)
		hash = math.floor(hash / 64)
	end
	return out
end

-- four characters -> the flag, false when two flags come to the same ones: those are written out in full
local function shortNames(flags)
	local map = {}
	for flag in flags do
		local short = shortName(flag)
		if map[short] == nil then map[short] = flag else map[short] = false end
	end
	return map
end

-- how a value is written in the code: colors and keys as one string
local function packValue(object, value)
	if object.Swatch then
		if value.Animation then return `{value.Color}:{value.Alpha or 0}:{value.Animation}` end
		return if (value.Alpha or 0) == 0 then value.Color else `{value.Color}:{value.Alpha}`
	end
	if object.Chip ~= nil then
		return `{value.Key or ""}:{value.Mode or ""}`
	end
	if type(value) == "number" then
		return math.round(value * 10000) / 10000
	end
	return value
end

local function unpackValue(object, value)
	if object.Swatch then
		local color, alpha, animation = string.match(value, "^(%x+):?([^:]*):?(.*)$")
		return { Color = color, Alpha = tonumber(alpha) or 0, Animation = animation }
	end
	if object.Chip ~= nil then
		local key, mode = string.match(value, "^([^:]*):(.*)$")
		return { Key = key ~= "" and key or false, Mode = mode ~= "" and mode or nil }
	end
	return value
end

-- The code to share for a config, or for the settings as they are when no name is given.
function Window:ExportConfig(name)
	local json = name and self:ReadConfig(name) or self:_serialize()
	local ok, data = pcall(HttpService.JSONDecode, HttpService, json)
	if not ok or type(data) ~= "table" then return nil end

	local names = shortNames(self.Flags)
	local on, off, rest = {}, {}, {}

	for flag, value in data do
		-- which sections are folded is how your menu looks, not a setting
		if string.find(flag, "/Collapsed$") then continue end

		-- a config keeps the values of settings this menu no longer has, the code leaves those behind
		local object = self.Flags[flag]
		if not object then continue end
		if object.ThemeKey then
			-- a color is left out when it is the one the config's theme gives
			local drop = self.ThemeDropdown
			local theme = Themes[drop and data[drop.Flag] or self.ThemeName]
			local given = theme and theme[object.ThemeKey]
			if given and (value.Alpha or 0) == 0 and not value.Animation and value.Color == given:ToHex() then continue end
		elseif object.ResetTo then
			if sameValue(value, encodeDefault(object)) then continue end
		elseif type(value) == "table" and next(value) == nil then
			continue
		end

		local short = shortName(flag)
		local key = if names[short] == flag then short else "=" .. flag
		if type(value) == "boolean" and key == short then
			table.insert(value and on or off, key)
		else
			rest[key] = packValue(object, value)
		end
	end

	table.sort(on)
	table.sort(off)
	local tail = next(rest) and HttpService:JSONEncode(rest) or ""
	return `{SHARE_PREFIX}{table.concat(on)}:{table.concat(off)}:{tail}`
end

-- the values in a code, by flag, or nil when it is not one
local function readCode(flags, text)
	local on, off, tail = string.match(text, "CT2:([%w%-_]*):([%w%-_]*):(.*)")
	if not on or #on % 4 ~= 0 or #off % 4 ~= 0 then return nil end

	-- anything typed or quoted around a pasted code is left out
	local rest = {}
	local open = string.find(tail, "^%s*{")
	if open then
		local body = string.match(tail, "^%s*(%b{})")
		if not body then return nil end
		local ok, data = pcall(HttpService.JSONDecode, HttpService, body)
		if not ok or type(data) ~= "table" then return nil end
		rest = data
	elseif tail ~= "" and not string.find(tail, "^[%s`\"']") then
		-- not the end of a code, and not something said after one
		return nil
	end

	local names = shortNames(flags)
	local values = {}
	local named = on ~= "" or off ~= "" or next(rest) ~= nil
	for short in string.gmatch(on, "....") do
		if names[short] then values[names[short]] = true end
	end
	for short in string.gmatch(off, "....") do
		if names[short] then values[names[short]] = false end
	end
	for key, value in rest do
		if string.sub(key, 1, 1) == "=" then
			local flag = string.sub(key, 2)
			local object = flags[flag]
			values[flag] = if object and type(value) == "string" then unpackValue(object, value) else value
		elseif names[key] then
			local object = flags[names[key]]
			local ok, unpacked = pcall(unpackValue, object, value)
			if ok then values[names[key]] = unpacked end
		end
	end
	-- an empty code means "all at default"; one full of names none of which are known here is not for this menu
	if named and next(values) == nil then return nil end
	return values
end

-- Loads text from somewhere else and saves it as a config: a code, an older export, or a whole config file. Returns
-- the name it was given, or nil when the text is none of these. A config that is already there is never written over.
function Window:ImportConfig(name, text)
	if type(text) ~= "string" then return nil end

	-- older: an export made before the menu's own settings were saved, which says nothing about them
	local changes, values, older
	if string.find(text, SHARE_PREFIX, 1, true) then
		changes, values = true, readCode(self.Flags, text)
	else
		local ok, data = pcall(HttpService.JSONDecode, HttpService, text)
		if not ok or type(data) ~= "table" then return nil end
		changes = data.Format == "Changes"
		older = true
		values = data
		if changes then values = data.Values end
	end
	if type(values) ~= "table" then return nil end

	local known = false
	for flag in values do
		if self.Flags[flag] then known = true break end
	end
	-- an export with nothing changed is still one
	if not known and not (changes and next(values) == nil) then return nil end

	-- it becomes a file name, so nothing that means something in a path
	name = string.gsub(name or "", '[\\/:*?"<>|%.%c]', "")
	name = string.match(name, "^%s*(.-)%s*$")
	if name == "" then name = "Imported" end

	local taken = {}
	for _, other in self:ListConfigs() do taken[string.lower(other)] = true end
	local free, n = name, 1
	while taken[string.lower(free)] do
		n += 1
		free = name .. " " .. n
	end

	-- what an export leaves out was at its default there, so it goes back to it here
	if changes then
		local drop = self.ThemeDropdown
		if drop and not older then
			-- every color goes to the theme's, the code then changes the ones it names
			local theme = values[drop.Flag] or drop.ResetTo.Value
			self:ApplyTheme(theme, true)
			drop:Set(theme, true)
			for _, object in self.Flags do
				if object.ThemeKey then object.Animation = "None" end
			end
		end

		for flag, object in self.Flags do
			if values[flag] ~= nil or not object.ResetTo or object.ThemeKey or object == drop then continue end
			if older and object.Menu then continue end
			pcall(restoreFrom, object, object.ResetTo)
		end
		table.clear(self.UnclaimedValues)
	end
	applyValues(self.Flags, values, self.UnclaimedValues)

	self:SaveConfig(free)
	return free
end

local MenuKinds = {
	Toggle = true, Keybind = true, Colorpicker = true, Slider = true, RangeSlider = true, Dropdown = true,
	PlayerDropdown = true, Chips = true, Button = true, Textbox = true, Listbox = true, Segmented = true,
	Number = true, PlayerList = true,
}

function Section:_removeItem(item)
	local win = self.Window
	local at = table.find(self.Items, item)
	if at then table.remove(self.Items, at) end
	at = table.find(win.Index, item)
	if at then table.remove(win.Index, at) end
	win.FlagOwners[item], win.MenuOwners[item] = nil, nil
	item.Frame:Destroy()
	self:Layout(false)
end

function Section:_destroy()
	local win, column = self.Window, self.Column
	local at = table.find(column.Sections, self)
	if at then table.remove(column.Sections, at) end
	at = table.find(win.Sections, self)
	if at then table.remove(win.Sections, at) end
	self.Root:Destroy()
	column:Layout(true)
end

-- Called for every element as it is built (see the wrapper around the Section methods).
function Window:_track(method, section, options, object)
	if not MenuKinds[method] then return end
	local item = object.Item
	self.MenuOwners[item] = object
	object.MenuSpec = { Method = method, Section = section, Options = options }
	if type(object.Set) ~= "function" then return end
	object.ResetTo = snapshotOf(object)
	if object.Color then object.Color.ResetTo = snapshotOf(object.Color) end
	if object.Keybind then object.Keybind.ResetTo = snapshotOf(object.Keybind) end
	-- Back to the value it was made with, silently for nothing: the callback fires like any change.
	function object:Reset()
		restoreFrom(object, object.ResetTo)
		if object.Color then restoreFrom(object.Color, object.Color.ResetTo) end
		if object.Keybind then restoreFrom(object.Keybind, object.Keybind.ResetTo) end
	end
	local flag = object.Flag
	if flag and self.FavouritesOn and not self.FavMirrors[flag] and table.find(self.Favourites, flag) then
		table.insert(self.FavQueue, object)
		-- Restored once the script that builds the menu has finished, so the tab comes last.
		if #self.FavQueue == 1 then
			task.defer(function()
				local queue = self.FavQueue
				self.FavQueue = {}
				if self.Screen.Parent == nil then return end
				table.sort(queue, function(a, b) return table.find(self.Favourites, a.Flag) < table.find(self.Favourites, b.Flag) end)
				for _, queued in queue do
					local ok, err = pcall(self._mirror, self, queued)
					if not ok then warn("Blossom: could not restore favourite " .. tostring(queued.Flag) .. ": " .. tostring(err)) end
				end
			end)
		end
	end
end

-- Builds the Favourites copy of an element and links the two.
function Window:_mirror(object)
	local spec, flag = object.MenuSpec, object.Flag
	if not (spec and flag and self.FavouritesOn) or self.FavMirrors[flag] then return end
	local source = spec.Section
	local title = source.Tab.Name .. " / " .. source.Name
	local tab = self.FavTab
	if not tab then
		tab = self:Tab({ Name = "Favourites", Icon = "layout" })
		self.FavTab = tab
	end
	local group = self.FavGroups[title]
	if not group then
		local side = #tab.Columns[1].Sections <= #tab.Columns[2].Sections and 1 or 2
		group = { Section = tab:Section({ Name = title, Side = side, NoSave = true }), Count = 0, Title = title }
		self.FavGroups[title] = group
	end

	local busy = false
	local mirror
	local function push()
		if busy or not mirror then return end
		busy = true
		local ok, err = pcall(function() restoreFrom(mirror, snapshotOf(object), true) end)
		busy = false
		if not ok then warn("Blossom: favourite sync failed: " .. tostring(err)) end
	end
	local function pull()
		if busy or not mirror then return end
		busy = true
		local ok, err = pcall(function() restoreFrom(object, snapshotOf(mirror)) end)
		busy = false
		if not ok then warn("Blossom: favourite sync failed: " .. tostring(err)) end
	end

	local settings = table.clone(spec.Options)
	settings.NoSave, settings.Flag, settings.DependsOn, settings.DependsValue = true, nil, nil, nil
	settings.Settings, settings.Color, settings.ColorCallback, settings.Keybind, settings.Callback = nil, nil, nil, nil, pull
	settings.NoBind = true -- right-clicking the copy works on the original's key
	if type(settings.Options) == "table" then settings.Options = table.clone(object.Options or settings.Options) end
	if spec.Method == "Keybind" then settings.Callback = nil end
	-- A player list is kept up to date by the original; the copy just follows its options.
	local method = spec.Method == "PlayerDropdown" and "Dropdown" or spec.Method
	local before = #self.ResizeJobs
	mirror = group.Section[method](group.Section, settings)
	local jobs = {}
	for index = before + 1, #self.ResizeJobs do table.insert(jobs, self.ResizeJobs[index]) end
	for index = #self.Index, 1, -1 do
		if self.Index[index].Section == group.Section then table.remove(self.Index, index) end
	end
	group.Count += 1
	mirror.MirrorOf = object
	function mirror:Reset() object:Reset() end
	if mirror.Chip ~= nil then mirror.OnKeyChanged = pull end

	local previous = { Set = rawget(object, "Set"), Callback = object.Callback, OnKeyChanged = object.OnKeyChanged, SetOptions = rawget(object, "SetOptions") }
	object.Set = function(self, ...)
		local result = previous.Set(self, ...)
		push()
		return result
	end
	object.Callback = function(...)
		push()
		if previous.Callback then previous.Callback(...) end
	end
	if object.Chip ~= nil then
		object.OnKeyChanged = function()
			if previous.OnKeyChanged then previous.OnKeyChanged() end
			push()
		end
	end
	if previous.SetOptions and mirror.SetOptions then
		object.SetOptions = function(self, list)
			previous.SetOptions(self, list)
			mirror:SetOptions(table.clone(list or {}))
			push()
		end
	end
	object.Mirror = mirror
	self.FavMirrors[flag] = { Object = object, Mirror = mirror, Group = group, Previous = previous, Jobs = jobs }
	push()
end

function Window:_unmirror(flag)
	local record = self.FavMirrors[flag]
	if not record then return end
	self.FavMirrors[flag] = nil
	local object, mirror, group, previous = record.Object, record.Mirror, record.Group, record.Previous
	object.Set, object.Callback, object.OnKeyChanged, object.SetOptions = previous.Set, previous.Callback, previous.OnKeyChanged, previous.SetOptions
	object.Mirror = nil
	local item = mirror.Item
	if self.OpenDropdown == mirror then mirror:Toggle(false) end
	local popup = self.ActivePopup
	if popup and popup.Anchor and popup.Anchor:IsDescendantOf(item.Frame) then self:ClosePopup() end
	if self.Listening == mirror then self.Listening = nil end
	for _, list in { self.Binds, self.Colors } do
		local at = table.find(list, mirror)
		if at then table.remove(list, at) end
	end
	for _, pill in mirror.Pills or {} do self.FlagOwners[pill.Entry] = nil end
	if typeof(mirror.Panel) == "Instance" then mirror.Panel:Destroy() end
	for _, job in record.Jobs do
		local at = table.find(self.ResizeJobs, job)
		if at then table.remove(self.ResizeJobs, at) end
	end
	for index = #(self.Lockers or {}), 1, -1 do
		if self.Lockers[index].Item == item then table.remove(self.Lockers, index) end
	end
	group.Section:_removeItem(item)
	group.Count -= 1
	if group.Count <= 0 then
		group.Section:_destroy()
		self.FavGroups[group.Title] = nil
	end
end

-- Window:Favourite(element, true/false) adds or removes it; with no state it flips. Returns the new state.
function Window:Favourite(element, state)
	if type(element) == "string" then element = self.Flags[element] end
	if type(element) ~= "table" then return false end
	element = element.MirrorOf or element
	local flag = element.Flag
	if not flag or not self.FavouritesOn or not element.MenuSpec or element.MenuSpec.Method == "PlayerList" then return false end
	local at = table.find(self.Favourites, flag)
	if state == nil then state = at == nil end
	if state and not at then
		table.insert(self.Favourites, flag)
		self:_mirror(element)
		FavouritesStore.write(self.Favourites)
	elseif not state and at then
		table.remove(self.Favourites, at)
		self:_unmirror(flag)
		FavouritesStore.write(self.Favourites)
	end
	return state == true
end

function Window:IsFavourite(element)
	if type(element) == "string" then element = self.Flags[element] end
	element = type(element) == "table" and (element.MirrorOf or element) or nil
	return element ~= nil and element.Flag ~= nil and table.find(self.Favourites, element.Flag) ~= nil
end

function Window:_buildElementMenu()
	local pad, gap, rowH = Metrics.Pad, Metrics.Gap, Metrics.InputH
	local width = 172
	local inner = width - pad * 2
	local frame, body, controls = self:_popupFrame(width, pad * 2 + rowH)
	local menu = { Frame = frame, Fader = newGroupFader(frame, body, 16), Target = nil, Rows = {}, Width = width }
	local function addRow(id, icon, text, run)
		local button = new("TextButton", { Size = Offset(inner - 2, rowH - 2), Radius = Metrics.Radius, Border = "Outline", BackgroundTransparency = 0, Visible = false }, body)
		interactive(button, "Element")
		addGradient(button)
		table.insert(controls, button)
		makeIcon(button, icon, 14, "Text", "Element", { Position = Offset(8, 5) })
		local caption = label(button, { Text = text, X = 28, RowH = rowH - 2, Right = 6, Truncate = Enum.TextTruncate.AtEnd })
		button.MouseButton1Click:Connect(function()
			local target = menu.Target
			self:ClosePopup()
			if target then run(target) end
		end)
		menu.Rows[id] = { Button = button, Caption = caption }
	end
	local function BindOf(Target) return (Target.MirrorOf or Target).Keybind end
	addRow("Bind", "key", "Set Keybind", function(Target)
		local Bind = BindOf(Target)
		self:_Listen(Bind)
		-- a Favourites copy has no chip of its own to show that it is waiting
		if Target.MirrorOf then self:Notify({ Title = "Keybind", Text = "Press a key for " .. (Bind.Name or "it") .. ". Escape clears it." }) end
	end)
	addRow("Mode", "gear", "Mode: Toggle", function(Target)
		local Bind = BindOf(Target)
		Bind.Mode = Bind.Mode == "Hold" and "Toggle" or "Hold"
		changed(Bind, Bind.Key, Bind.Mode)
	end)
	addRow("Unbind", "reset", "Clear Keybind", function(Target) BindOf(Target):Set(nil) end)
	addRow("Reset", "reset", "Reset", function(target) target:Reset() end)
	addRow("Favourite", "check", "Favourite", function(target) self:Favourite(target) end)
	addRow("Copy", "file", "Copy Flag", function(target)
		local owner = target.MirrorOf or target
		if owner.Flag and typeof(setclipboard) == "function" then setclipboard(owner.Flag) end
	end)
	self.ElementMenu = menu
end

function Window:OpenElementMenu(object, point)
	local menu = self.ElementMenu
	local owner = object.MirrorOf or object
	local entries = {}
	local Bind = owner.Keybind
	if Bind then
		table.insert(entries, "Bind")
		setText(menu.Rows.Bind.Caption, Bind.Key and ("Key: " .. keyName(Bind.Key)) or "Set Keybind")
		if Bind.Key then
			table.insert(entries, "Mode")
			table.insert(entries, "Unbind")
			setText(menu.Rows.Mode.Caption, "Mode: " .. Bind.Mode)
		end
	end
	if object.Reset then table.insert(entries, "Reset") end
	-- A player list keeps its own player tracking, so it isn't copied into Favourites.
	if self.FavouritesOn and owner.Flag and owner.MenuSpec and owner.MenuSpec.Method ~= "PlayerList" then table.insert(entries, "Favourite") end
	if owner.Flag and typeof(setclipboard) == "function" then table.insert(entries, "Copy") end
	if #entries == 0 then return false end
	local pad, gap, rowH = Metrics.Pad, Metrics.Gap, Metrics.InputH
	menu.Target = object
	for _, row in menu.Rows do row.Button.Visible = false end
	for index, id in entries do
		local row = menu.Rows[id]
		row.Button.Position = Offset(pad + 1, pad + 1 + (index - 1) * (rowH + gap))
		row.Button.Visible = true
	end
	setText(menu.Rows.Favourite.Caption, self:IsFavourite(owner) and "Unfavourite" or "Favourite")
	menu.Frame.Size = Offset(menu.Width, pad * 2 + #entries * rowH + (#entries - 1) * gap)
	return self:_openPopup(menu, object.Item.Frame, point + Vec2(2, 2))
end

-- The element row under a right-click, if there is one. Rows are skipped when something sits on top
-- (a dialog, search, a popup, an open list) and the keybind chips keep their own menu.
function Window:_elementMenuAt(point)
	if not self.Visible or self.ActiveDialog or self.Search.Open or self.Listening or not self.CurrentTab then return false end
	if self.ActivePopup and inside(self.ActivePopup.Frame, point, 6) then return false end
	local dropdown = self.OpenDropdown
	if dropdown and inside(dropdown.Panel, point) then return false end
	local panel = self.ShownPanel
	local inPanel = panel and inside(panel.Frame, point)
	local found, area = nil, math.huge
	for item, object in self.MenuOwners do
		local frame = item.Frame
		if item.Visible and not item.Locked and frame.Parent and inside(frame, point) and isShown(frame) then
			local usable
			if inPanel then
				usable = frame:IsDescendantOf(panel.Frame)
			else
				usable = frame:IsDescendantOf(self.CurrentTab.Page) and not (panel and frame:IsDescendantOf(panel.Frame))
				-- Not the part of a row that has scrolled out of its column.
				local node = frame.Parent
				while usable and node and node ~= self.CurrentTab.Page do
					if node:IsA("ScrollingFrame") and not inside(node, point) then usable = false end
					node = node.Parent
				end
			end
			if usable then
				local chip = object.Chip or (object.Keybind and object.Keybind.Chip)
				if chip and chip.Visible and inside(chip, point) then return false end
				local size = frame.AbsoluteSize
				if size.X * size.Y < area then found, area = object, size.X * size.Y end
			end
		end
	end
	if not found then return false end
	if dropdown then dropdown:Toggle(false) end
	self:_hideTip()
	return self:OpenElementMenu(found, point)
end


-------------------------------------------------------------------------------
-- Plugins: every .lua file in the Plugins folder runs once the menu is built, with a Plugin object
-- as its argument. Each plugin may make one tab, which goes under a "Plugins" category; the
-- category only exists while some plugin has a tab. Plugins can be turned off on the Settings
-- page, which removes their tab and everything they connected through the Plugin object.
-------------------------------------------------------------------------------

local PLUGIN_FOLDER = "Blossom/Plugins"
local PLUGIN_CATEGORY = "Plugins"
-- The names of plugins the user turned off, saved so they stay off.
local PluginStore = { Path = "Blossom/plugins.json", Memory = {} }

function PluginStore.read()
	if typeof(readfile) == "function" and typeof(isfile) == "function" then
		if not isfile(PluginStore.Path) then return {} end
		local ok, data = pcall(function() return HttpService:JSONDecode(readfile(PluginStore.Path)) end)
		local off = {}
		if ok and type(data) == "table" and type(data.Disabled) == "table" then
			for _, name in data.Disabled do
				if type(name) == "string" then off[name] = true end
			end
		end
		return off
	end
	return table.clone(PluginStore.Memory)
end

function PluginStore.write(off)
	if typeof(writefile) ~= "function" then
		PluginStore.Memory = table.clone(off)
		return
	end
	local list = {}
	for name in off do table.insert(list, name) end
	table.sort(list)
	ensureFolder(DataFolder)
	writefile(PluginStore.Path, HttpService:JSONEncode({ Disabled = list }))
end

-- What Plugin.Window offers: enough to talk to the rest of the menu, but not to build tabs.
local PluginWindowMethods = {
	Notify = true, Dialog = true, GetFlag = true, OnFlag = true, SelectTab = true, SetVisible = true,
	SaveConfig = true, LoadConfig = true, ListConfigs = true,
}

local function pluginNameOf(path)
	return string.match(path, "([^/\\]+)%.luau?$")
end

-- Finds plugins: those passed to Blossom.new({ Plugins = { Name = function(Plugin) end } }), then
-- the files in the Plugins folder. Keeps the entries of plugins already known.
function Window:_scanPlugins()
	local found, seen = {}, {}
	local function add(name, fields)
		if seen[name] then return end
		seen[name] = true
		local plugin = self.PluginByName[name] or { Name = name, Loaded = false, Cleanup = {} }
		plugin.Source, plugin.Path = fields.Source, fields.Path
		self.PluginByName[name] = plugin
		table.insert(found, plugin)
	end
	for name, source in self.PluginSources do
		if type(name) == "string" then add(name, { Source = source }) end
	end
	if self.PluginFolderOn and typeof(listfiles) == "function" and typeof(isfolder) == "function" then
		if not isfolder(PLUGIN_FOLDER) and typeof(makefolder) == "function" then
			-- Made up front so users can find where scripts go.
			pcall(ensureFolder, PLUGIN_FOLDER)
		end
		local ok, paths = pcall(listfiles, PLUGIN_FOLDER)
		if ok and type(paths) == "table" then
			for _, path in paths do
				local name = pluginNameOf(path)
				if name then add(name, { Path = path }) end
			end
		end
	end
	table.sort(found, function(a, b) return string.lower(a.Name) < string.lower(b.Name) end)
	-- Plugins whose file is gone are unloaded and forgotten.
	for name, plugin in self.PluginByName do
		if not seen[name] then
			self:UnloadPlugin(name)
			self.PluginByName[name] = nil
		end
	end
	self.Plugins = found
end

local function runCleanup(plugin)
	local jobs = plugin.Cleanup
	plugin.Cleanup = {}
	for index = #jobs, 1, -1 do
		local job = jobs[index]
		local ok, err = pcall(function()
			if type(job) == "function" then
				job()
			elseif type(job) == "thread" then
				task.cancel(job)
			else
				job:Disconnect()
			end
		end)
		if not ok then warn(("Blossom: plugin %s cleanup failed: %s"):format(plugin.Name, tostring(err))) end
	end
end

-- The object a plugin script receives as `...` (or as the argument of a function it returns).
function Window:_pluginContext(plugin)
	local win = self
	local context = { Name = plugin.Name, Path = plugin.Path }
	context.Window = setmetatable({}, {
		__index = function(_, key)
			if key == "Flags" then return win.Flags end
			if PluginWindowMethods[key] then
				return function(_, ...) return win[key](win, ...) end
			end
			return nil
		end,
		__newindex = function() error("Plugin.Window is read-only", 2) end,
	})
	-- The plugin's one tab, under the Plugins category. Asking again returns the same tab.
	function context:Tab(options)
		if plugin.Tab then
			warn(("Blossom: plugin %s already has a tab; each plugin gets one"):format(plugin.Name))
			return plugin.Tab
		end
		options = table.clone(options or {})
		options.Name = options.Name or plugin.Name
		options.Category = PLUGIN_CATEGORY
		-- Tabs the menu script adds later shouldn't fall into the Plugins category.
		local last = win.LastCategory
		local tab = win:Tab(options)
		win.LastCategory = last
		tab.Plugin = plugin
		plugin.Tab = tab
		return tab
	end
	-- Connections, threads and functions handed over here are undone when the plugin unloads.
	function context:Connect(signal, fn)
		local connection = signal:Connect(fn)
		table.insert(plugin.Cleanup, connection)
		return connection
	end
	function context:Spawn(fn, ...)
		local thread = task.spawn(fn, ...)
		table.insert(plugin.Cleanup, thread)
		return thread
	end
	function context:OnUnload(fn)
		table.insert(plugin.Cleanup, fn)
	end
	function context:IsLoaded()
		return plugin.Loaded and plugin.Context == context
	end
	return context
end

function Window:_pluginStatus(plugin)
	local row = self.PluginRows and self.PluginRows[plugin.Name]
	if not row then return end
	local text
	if plugin.Error then
		text = "Error: " .. plugin.Error
	elseif plugin.Loaded then
		text = plugin.Tab and ("Loaded, in the %s tab"):format(plugin.Tab.Name) or "Loaded, no tab"
	else
		text = "Off"
	end
	row.Toggle:Set(plugin.Loaded or (plugin.Error ~= nil and not self.PluginsOff[plugin.Name]), true)
	row.Toggle:SetDescription(text)
end

-- Runs a plugin. Returns true if it loaded, or false and the error.
function Window:LoadPlugin(name)
	local plugin = self.PluginByName[name]
	if not plugin then return false, "no plugin named " .. tostring(name) end
	if plugin.Loaded then return true end
	local chunk, err = nil, nil
	if type(plugin.Source) == "function" then
		chunk = plugin.Source
	else
		local text = plugin.Source
		if plugin.Path then
			local ok, result = pcall(readfile, plugin.Path)
			if ok then text = result else err = tostring(result) end
		end
		if text and not err then
			if typeof(loadstring) ~= "function" then
				err = "this executor has no loadstring"
			else
				chunk, err = loadstring(text, "=" .. name)
			end
		end
	end
	if chunk then
		local context = self:_pluginContext(plugin)
		plugin.Loaded, plugin.Context, plugin.Error = true, context, nil
		local resizeMark, connectionMark = #self.ResizeJobs, #self.Connections
		local ok, result = pcall(chunk, context)
		if ok and type(result) == "function" then ok, result = pcall(result, context) end
		-- What the plugin's elements registered while it ran, removed again when it unloads.
		plugin.ResizeJobs = table.move(self.ResizeJobs, resizeMark + 1, #self.ResizeJobs, 1, {})
		plugin.Connections = table.move(self.Connections, connectionMark + 1, #self.Connections, 1, {})
		if ok then
			-- Values from a config loaded before the plugin was, or from before it was turned off.
			for flag, object in self.Flags do
				local value = self.UnclaimedValues[flag]
				if value ~= nil and plugin.Tab and self:_ownedByTab(object, plugin.Tab) then
					self.UnclaimedValues[flag] = nil
					decodeInto(object, value)
				end
			end
			self:_pluginStatus(plugin)
			return true
		end
		err = result
		self:UnloadPlugin(name)
	end
	plugin.Error = tostring(err)
	warn(("Blossom: plugin %s failed: %s"):format(name, plugin.Error))
	self:Notify({ Text = ('Plugin "%s" failed to load.'):format(name), Icon = "cube" })
	self:_pluginStatus(plugin)
	return false, plugin.Error
end

-- Stops a plugin: runs its OnUnload functions, disconnects what it connected through the Plugin
-- object and removes its tab. Its settings are kept and come back when it loads again.
function Window:UnloadPlugin(name)
	local plugin = self.PluginByName[name]
	if not plugin or not plugin.Loaded then return end
	plugin.Loaded, plugin.Context = false, nil
	runCleanup(plugin)
	for _, connection in plugin.Connections or {} do
		pcall(function() connection:Disconnect() end)
		local at = table.find(self.Connections, connection)
		if at then table.remove(self.Connections, at) end
	end
	for _, job in plugin.ResizeJobs or {} do
		local at = table.find(self.ResizeJobs, job)
		if at then table.remove(self.ResizeJobs, at) end
	end
	plugin.Connections, plugin.ResizeJobs = nil, nil
	if plugin.Tab then
		self:_removeTab(plugin.Tab)
		plugin.Tab = nil
	end
	self:_pluginStatus(plugin)
end

-- Turns a plugin on or off and remembers the choice.
function Window:SetPluginEnabled(name, enabled)
	if not self.PluginByName[name] then return false end
	self.PluginsOff[name] = (not enabled) or nil
	PluginStore.write(self.PluginsOff)
	if enabled then
		return self:LoadPlugin(name)
	end
	self.PluginByName[name].Error = nil
	self:UnloadPlugin(name)
	return true
end

-- Looks for new or removed files, then runs every plugin that's on (already running ones restart).
function Window:ReloadPlugins()
	for _, plugin in self.Plugins do self:UnloadPlugin(plugin.Name) end
	self:_scanPlugins()
	self:_syncPluginRows()
	for _, plugin in self.Plugins do
		plugin.Error = nil
		if not self.PluginsOff[plugin.Name] then self:LoadPlugin(plugin.Name) end
	end
	for _, plugin in self.Plugins do self:_pluginStatus(plugin) end
end

-- True when an element (or a section, column or entry) lives inside the tab's page or a settings panel of the tab.
function Window:_ownedByTab(value, tab)
	if type(value) ~= "table" then return false end
	local page = tab.Page
	for _, key in { "Frame", "Swatch", "Chip", "Root", "Scroll" } do
		local inst = rawget(value, key)
		if typeof(inst) == "Instance" then
			if inst:IsDescendantOf(page) then return true end
			for _, panel in tab.Panels or {} do
				if inst:IsDescendantOf(panel.Frame) then return true end
			end
		end
	end
	-- a keybind with no key may have no chip, so its row is what says where it belongs
	local item = rawget(value, "Item") or rawget(value, "Owner")
	return type(item) == "table" and item ~= value and self:_ownedByTab(item, tab)
end

-- Takes a tab out of the window with everything the window tracked for its elements.
function Window:_removeTab(tab)
	local function owned(value) return self:_ownedByTab(value, tab) end
	local function prune(list)
		if not list then return end
		for index = #list, 1, -1 do
			if owned(list[index]) then table.remove(list, index) end
		end
	end
	self:CloseFloating()
	if self.Search and self.Search.Open then self:CloseSearch() end
	if self.Listening and owned(self.Listening) then self.Listening = nil end

	for flag, record in self.FavMirrors do
		if owned(record.Object) then self:_unmirror(flag) end
	end
	prune(self.FavQueue)
	for flag, object in self.Flags do
		if owned(object) then
			-- Its value waits for the element to come back; outside listeners wait for its flag.
			local value = encodeValue(object)
			if value ~= nil then self.UnclaimedValues[flag] = value end
			if object.Listeners then
				for _, conn in object.Listeners do
					if conn.Connected then
						self.PendingFlags = self.PendingFlags or {}
						self.PendingFlags[flag] = self.PendingFlags[flag] or {}
						conn.List = self.PendingFlags[flag]
						table.insert(conn.List, conn)
					end
				end
			end
			self.Flags[flag] = nil
		end
	end
	for _, bind in table.clone(self.Binds) do
		if owned(bind) and self.HotkeyEntries[bind] then self:SetHotkeyActive(bind, false) end
	end
	prune(self.Binds)
	prune(self.Colors)
	prune(self.Index)
	prune(self.Dependents)
	prune(self.Lockers)
	prune(self.Sections)
	prune(self.Columns)
	for _, map in { self.FlagOwners, self.MenuOwners } do
		for key in map do
			if owned(key) then map[key] = nil end
		end
	end

	local at = table.find(self.Tabs, tab)
	if at then table.remove(self.Tabs, at) end
	for _, category in self.CategoryList do
		local index = table.find(category.Tabs, tab)
		if index then
			table.remove(category.Tabs, index)
			-- An empty category goes too, so "Plugins" only shows while a plugin has a tab.
			if #category.Tabs == 0 then
				category.Label:Destroy()
				table.remove(self.CategoryList, table.find(self.CategoryList, category))
				if self.LastCategory == category then self.LastCategory = self.CategoryList[#self.CategoryList] end
			end
			break
		end
	end
	at = table.find(self.RootTabs, tab)
	if at then table.remove(self.RootTabs, at) end

	if self.CurrentTab == tab then
		self.CurrentTab = nil
		local fallback = self.Tabs[1]
		if fallback then
			self:SelectTab(fallback, true)
		else
			self.Indicator.Visible = false
		end
	end
	tab.Button:Destroy()
	tab.Page:Destroy()
	for _, panel in tab.Panels or {} do
		-- a fade still running would put the content back into a frame that is gone
		forget(panel)
		forget(panel.Fader.Group)
		panel.Frame:Destroy()
	end
	self:Relayout()
end

-- The Plugins section on the Settings page: a toggle per plugin, with its status underneath.
function Window:_syncPluginRows()
	local section = self.PluginSection
	if not section then return end
	self.PluginRows = self.PluginRows or {}
	for name, row in self.PluginRows do
		if not self.PluginByName[name] then
			section:_removeItem(row.Toggle.Item)
			self.PluginRows[name] = nil
		end
	end
	for _, plugin in self.Plugins do
		if not self.PluginRows[plugin.Name] then
			local name = plugin.Name
			local toggle = section:Toggle({
				Name = name, Default = not self.PluginsOff[name], NoSave = true, Description = "Off",
				Callback = function(value) self:SetPluginEnabled(name, value) end,
			})
			self.PluginRows[name] = { Toggle = toggle }
			self:_pluginStatus(plugin)
		end
	end
	local empty = self.PluginEmpty and self.PluginEmpty.Item
	if empty and empty.Visible ~= (#self.Plugins == 0) then setItemShown(empty, #self.Plugins == 0, true) end
end

function Window:_buildPluginSection(tab)
	local section = tab:Section({ Name = "Plugins", Icon = "cube", Side = 2 })
	self.PluginSection = section
	section:Button({ Name = "Reload Plugins", Callback = function() self:ReloadPlugins() end })
	self.PluginEmpty = section:Paragraph({ Text = "No plugins yet. Put .lua files in " .. PLUGIN_FOLDER .. " and press Reload." })
	self:_syncPluginRows()
end

function Window:BuildSettings(tab)
	local selected
	local saved = readAutoload()
	local autoloadOn, autoloadName = saved ~= nil, saved
	local autoloadList
	local profiles = tab:Section({ Name = "Profiles", Icon = "cube", Side = 1 })
	profiles:Label({ Name = "Configs" })
	local listbox = profiles:Listbox({ Height = 177, Empty = "No configs yet", Options = self:ListConfigs(), Callback = function(value) selected = value end })
	local nameBox = profiles:Textbox({ Placeholder = "Config name", NoSave = true })
	local function refreshList()
		local names = self:ListConfigs()
		listbox:SetOptions(names)
		autoloadList:SetOptions(names)
	end
	profiles:Button({ Name = "Create", Callback = function()
		local name = nameBox.Instance.Text
		if name == "" then self:Notify({ Text = "Enter a config name first." }); return end
		if table.find(self:ListConfigs(), name) then self:Notify(('"%s" exists, use Overwrite.'):format(name)); return end
		self:SaveConfig(name)
		refreshList()
		self:Notify(('Created "%s".'):format(name))
	end })
	profiles:Button({ Name = "Load", Callback = function()
		if selected and self:LoadConfig(selected) then self:Notify(('Loaded "%s".'):format(selected)) end
	end })
	profiles:Button({ Name = "Delete", Callback = function()
		if selected then
			self:DeleteConfig(selected)
			self:Notify(('Deleted "%s".'):format(selected))
			selected = nil
			listbox:Set(nil, true)
			refreshList()
		end
	end })
	profiles:Button({ Name = "Overwrite", Callback = function()
		if selected then
			self:SaveConfig(selected)
			self:Notify(('Overwrote "%s".'):format(selected))
		end
	end })

	-- configs as text, to share them or move them to another computer
	profiles:Divider()
	local importBox = profiles:Textbox({ Placeholder = "Copy a config, press Import", NoSave = true })
	profiles:Button({ Name = "Import", Callback = function()
		-- what is in the box, else the clipboard where it can be read
		local text = importBox.Instance.Text
		if text == "" and typeof(getclipboard) == "function" then
			local ok, clip = pcall(getclipboard)
			if ok and type(clip) == "string" then text = clip end
		end
		local name = self:ImportConfig(nameBox.Instance.Text, text)
		if not name then
			self:Notify({ Text = text == "" and "Paste a config into the box first." or "That text is not a config for this menu." })
			return
		end
		importBox:Set("", true)
		refreshList()
		self:Notify(('Imported "%s" and loaded it.'):format(name))
	end })
	profiles:Button({ Name = "Export", Callback = function()
		-- the selected config, or with none selected the settings as they are now
		local json = self:ExportConfig(selected)
		if not json then return end
		local what = selected and ('"%s"'):format(selected) or "your current settings"
		if typeof(setclipboard) == "function" and pcall(setclipboard, json) then
			self:Notify(("Copied %s to the clipboard."):format(what))
		else
			importBox:Set(json, true)
			self:Notify({ Text = "No clipboard here. Copy it from the box." })
		end
	end })

	local function storeAutoload() writeAutoload(autoloadOn and autoloadName or nil) end
	local autoload = tab:Section({ Name = "Autoload", Icon = "cube", Side = 1 })
	autoload:Toggle({ Name = "Load on start", Default = autoloadOn, NoSave = true, Callback = function(value)
		autoloadOn = value
		storeAutoload()
	end })
	autoloadList = autoload:Dropdown({ Name = "Config", Options = self:ListConfigs(), Default = saved, Empty = "No configs yet", NoSave = true, Callback = function(value)
		autoloadName = value
		storeAutoload()
	end })

	local theming = tab:Section({ Name = "Theming", Icon = "cube", Side = 2 })
	-- Each callback acts only on a change, so loading a config that says what is already so does nothing.
	local themeDrop = theming:Dropdown({ Name = "Theme", Options = ThemeOrder, Default = self.ThemeName, MaxRows = 11, Callback = function(value)
		if value ~= self.ThemeName then self:ApplyTheme(value) end
	end })
	themeDrop.Early, themeDrop.Menu = true, true
	self.ThemeDropdown = themeDrop
	theming:Dropdown({ Name = "Casing", Options = Casings, Default = "Normal", Callback = function(value)
		if value ~= Casing then self:SetCasing(value) end
	end }).Menu = true
	theming:Divider()
	for _, pair in ThemeKeys do
		local key = pair[2]
		local color = theming:Colorpicker({ Name = pair[1], Default = Current[key], Callback = function(value) self:SetThemeColor(key, value) end })
		color.ThemeKey, color.Menu = key, true
		table.insert(self.ThemeRows, { Key = key, Color = color })
	end

	local menu = tab:Section({ Name = "Menu", Icon = "cube", Side = 2 })
	local menuBind = menu:Keybind({ Name = "Menu Key", Default = self.MenuKey })
	menuBind.OnKeyChanged = function() self.MenuKey = menuBind.Key end
	menuBind.KeepsKey, menuBind.Menu = true, true
	self.MenuBind = menuBind
	menu:Toggle({ Name = "Watermark", Default = true, Callback = function(value) self.Watermark.Visible = value end }).Menu = true
	menu:Toggle({ Name = "Hotkey List", Default = true, Callback = function(value) self.Hotkeys.Visible = value end }).Menu = true
	self.UnlockMouseToggle = menu:Toggle({
		Name = "Unlock Mouse", Default = self.UnlockMouse,
		Tooltip = "Frees the cursor while the menu is open, even in first person.",
		Callback = function(value) self:SetUnlockMouse(value) end,
	})
	self.UnlockMouseToggle.Menu = true
	menu:Toggle({
		Name = "Instant Menu", Default = Instant,
		Tooltip = "Opens and closes without a fade and drags without smoothing. Lighter on your frame rate; turn off for the animations.",
		Callback = function(Value) self:SetInstant(Value) end,
	})
	if self.Version then menu:Paragraph({ Title = "Version", Text = self.Version }) end
	menu:Dropdown({ Name = "Font", Options = FontOrder, Default = "Inter", Callback = function(value)
		if (Fonts[value] or value) ~= FontFamily then self:SetFont(value) end
	end }).Menu = true
	menu:Dropdown({ Name = "Text Weight", Options = WeightOrder, Default = BodyWeight.Name, Callback = function(value)
		if value ~= BodyWeight.Name then self:SetTextWeight(value) end
	end }).Menu = true

	if self.PluginsOn then self:_buildPluginSection(tab) end

	if saved then
		task.defer(function()
			if self:LoadConfig(saved) then self:Notify(('Autoloaded "%s".'):format(saved)) end
		end)
	end
end

function Window:_buildWatermark(options)
	local player = Players.LocalPlayer
	local frame = new("Frame", { Bg = "Background", Size = Offset(298, 28), Radius = Metrics.FloatRadius, Border = "Outline", Active = true }, self.Screen)
	table.insert(self.LogoSpots, { Parent = frame, Size = 16, Position = Offset(8, 6), Icon = makeLogo(self, frame, 16, Offset(8, 6)) })
	local function text(value, size, weight)
		-- Never resized from their own bounds, which a live client can cap at the label's width.
		return label(frame, { Text = value, TextSize = size, Weight = weight, RowH = 28, W = 1000 })
	end
	local function sep()
		return new("Frame", { Bg = "Outline", Position = Offset(0, 7), Size = Offset(1, 14) }, frame)
	end
	local first, firstSep = text(options.Script or "blossom.lua", 12, Enum.FontWeight.Medium), sep()
	local second, secondSep = text(options.Build or "release", 12, Enum.FontWeight.SemiBold), sep()
	local userIcon = makeIcon(frame, "user", 13, "Text", "Background")
	local third = text(("%s (@%s)"):format(player.DisplayName, player.Name), 11, Enum.FontWeight.SemiBold)
	-- A last segment for live numbers (frame rate, ping), empty and hidden until Window:SetWatermarkStats gives it text.
	local fourthSep = sep()
	local fourth = text("", 11, Enum.FontWeight.SemiBold)
	fourthSep.Visible, fourth.Visible = false, false
	local function layout()
		local x = 31
		for _, entry in { { first, firstSep }, { second, secondSep } } do
			local width = math.ceil(entry[1].TextBounds.X)
			entry[1].Position = Offset(x, entry[1].Position.Y.Offset)
			x += width + 8
			entry[2].Position = Offset(x, 7)
			x += 9
		end
		userIcon.Root.Position = Offset(x, 7)
		x += 20
		local width = math.ceil(third.TextBounds.X)
		third.Position = Offset(x, third.Position.Y.Offset)
		x += width
		local hasStats = fourth.Text ~= ""
		fourthSep.Visible, fourth.Visible = hasStats, hasStats
		if hasStats then
			fourthSep.Position = Offset(x + 8, 7)
			fourth.Position = Offset(x + 17, fourth.Position.Y.Offset)
			x += 17 + math.ceil(fourth.TextBounds.X)
		end
		frame.Size = Offset(x + Metrics.Pad, 28)
		self:_placeOverlays()
	end
	for _, entry in { first, second, third, fourth } do
		entry:GetPropertyChangedSignal("TextBounds"):Connect(layout)
	end
	self.Watermark = frame
	self.PlaceNames[frame] = "Watermark"
	self.WatermarkLayout = layout
	self.WatermarkStats = fourth
	self:_makeDraggable(frame, frame)
end

-- Live numbers shown at the end of the watermark, like "144 fps | 38 ms". An empty string takes the segment away.
function Window:SetWatermarkStats(value)
	local label = self.WatermarkStats
	if not label or label.Text == (value or "") then return end
	label.Text = value or ""
	self.WatermarkLayout()
end

function Window:_buildHotkeys()
	local holder = new("Frame", { Size = Offset(200, 300) }, self.Screen)
	local head = new("Frame", { Bg = "Background", Position = Offset(1, 1), Size = Offset(88, 25), Radius = Metrics.FloatRadius, Border = "Outline", Active = true }, holder)
	makeIcon(head, "key", 14, "Accent", "Background", { Position = Offset(9, 5) })
	local text = label(head, { Text = "Hotkeys", TextSize = 12, Weight = Enum.FontWeight.SemiBold, X = 31, W = 1000, RowH = 25 })
	local function fit() head.Size = Offset(math.ceil(text.TextBounds.X) + 41, 25) end
	text:GetPropertyChangedSignal("TextBounds"):Connect(fit)
	fit()
	self.Hotkeys = holder
	self.PlaceNames[holder] = "Hotkeys"
	self:_makeDraggable(head, holder)
end

-- A panel on the screen listing the latest events, a shot log for one. It is separate from the window, so it stays up
-- with the menu closed, and it can be dragged while the menu is open.
--   options: Title, Icon, Rows, Lifetime (seconds), Width, Empty, Shown (a function: whether the panel is on),
--   feed:Add({ Tag = "HIT", Color = Color3, Text = "...", Detail = "..." }) only stores the entry and may be called
--   from any thread. The panel is drawn by the menu's own frame loop.
function Window:Feed(options)
	local win = self
	local width, count, lifetime = options.Width or 320, options.Rows or 8, options.Lifetime or 12
	local headH, rowH = 26, 22

	local holder = new("Frame", { Name = "Feed", Size = Offset(width, headH), Visible = false }, self.Screen)
	local card = new("Frame", {
		Bg = "Background", Size = Dim2(1, 0, 1, 0), Radius = Metrics.FloatRadius, Border = "Outline", ClipsDescendants = true,
	}, holder)
	makeIcon(card, options.Icon or "target", 14, "Accent", "Background", { Position = Offset(9, 6) })
	label(card, { Text = options.Title or "Log", TextSize = 12, Weight = Enum.FontWeight.SemiBold, X = 31, RowH = headH })
	new("Frame", { Bg = "Outline", Position = Offset(0, headH), Size = Dim2(1, 0, 0, 1) }, card)
	local empty = label(card, { Fg = "InactiveText", Text = options.Empty or "Nothing yet", TextSize = 12, X = 10, Y = headH + 3, RowH = rowH })

	-- every row is made now, so that adding an entry later makes no objects
	local rows = {}
	for index = 1, count do
		local frame = new("Frame", { Position = Offset(0, headH + 3 + (index - 1) * rowH), Size = Dim2(1, 0, 0, rowH), Visible = false }, card)
		local row = { Frame = frame }
		row.Bar = new("Frame", { BackgroundTransparency = 0, Position = Offset(1, 4), Size = Offset(2, rowH - 8), Radius = Metrics.SmallRadius }, frame)
		row.Clock = label(frame, { Fg = "InactiveText", TextSize = 11, X = 10, W = 52, RowH = rowH })
		row.Tag = new("TextLabel", {
			TextSize = 11, Weight = Enum.FontWeight.SemiBold, Position = Offset(64, capOffset(rowH, 11)), Size = Offset(48, rowH),
		}, frame)
		row.Text = label(frame, { TextSize = 12, X = 114, Right = 62, RowH = rowH, Truncate = Enum.TextTruncate.AtEnd })
		row.Detail = label(frame, { Fg = "InactiveText", TextSize = 11, X = width - 60, W = 50, RowH = rowH })
		row.Detail.TextXAlignment = Enum.TextXAlignment.Right
		rows[index] = row
	end

	local entries, dirty = {}, true
	local up = false -- whether the panel is on the screen
	local feed = { Holder = holder }

	function feed:Add(entry)
		table.insert(entries, {
			At = os.clock(), Clock = os.date("%H:%M:%S"),
			Tag = entry.Tag or "", Color = entry.Color, Text = entry.Text or "", Detail = entry.Detail or "",
		})
		if #entries > count then table.remove(entries, 1) end
		dirty = true
	end

	function feed:Clear()
		table.clear(entries)
		dirty = true
	end

	Jobs[function()
		local on = options.Shown == nil or options.Shown() == true
		if not on then
			if #entries > 0 then feed:Clear() end
			if up then
				up = false
				holder.Visible = false
			end
			return
		end

		while entries[1] and os.clock() - entries[1].At > lifetime do
			table.remove(entries, 1)
			dirty = true
		end

		-- nothing to read and no menu to drag it by: no empty box on the screen
		local shown = win.Visible or #entries > 0
		if shown ~= up then
			up = shown
			holder.Visible = shown
		end
		if not shown then return end

		if dirty then
			dirty = false
			for index, row in rows do
				local entry = entries[index]
				row.Frame.Visible = entry ~= nil
				if entry then
					local color = entry.Color or Current.Accent
					row.Bar.BackgroundColor3 = color
					row.Tag.TextColor3 = color
					setText(row.Tag, entry.Tag)
					setText(row.Clock, entry.Clock)
					setText(row.Text, entry.Text)
					setText(row.Detail, entry.Detail)
				end
			end
			empty.Visible = #entries == 0
			holder.Size = Offset(width, headH + 6 + math.max(#entries, 1) * rowH)
		end
	end] = true

	self.Feeds = self.Feeds or {}
	table.insert(self.Feeds, holder)
	self.PlaceNames[holder] = "Feed " .. (options.Title or "Log")
	self:_makeDraggable(card, holder, function() return win.Visible end)
	self:_placeOverlays()
	return feed
end

-- An empty square on the screen, outside the menu, for the caller to fill. Dragged while the menu is open, and its
-- place is kept like the window's. options: Name, Size, X, Y (where it starts, in pixels from the top left)
function Window:Panel(options)
	local win = self
	local holder = new("Frame", { Name = options.Name, Size = Offset(options.Size, options.Size), Visible = false, ZIndex = 0 }, self.Screen)

	self.Squares = self.Squares or {}
	table.insert(self.Squares, { Holder = holder, X = options.X, Y = options.Y })
	self.PlaceNames[holder] = "Panel " .. options.Name
	self:_makeDraggable(holder, holder, function() return win.Visible end)
	self:_placeOverlays()
	return holder
end

-- A frame over the whole screen and under everything of the menu's, for the caller to draw marks in. It takes no input.
function Window:Layer(name)
	return new("Frame", { Name = name, Size = Dim2(1, 0, 1, 0), ZIndex = 0, Visible = false }, self.Screen)
end

-- A small panel on the screen, outside the menu, showing how one thing stands right now: a heading, who it is about
-- (picture, name, the line under it and a tag) if anyone, and rows of label and value. It is up while it has something
-- to say, or while the menu is open so it can be dragged into place, and its place is kept like the window's.
--   card:Set({ UserId =, Name =, Sub =, Tag =, TagColor =, Rows = { { Label, Value, Color? } } })   card:Set(nil)
-- A row with no value is a heading.
-- options: Title, Icon, Width = 232, Rows = 8 (most shown), LabelWidth = 72, ValueWidth (values right aligned in that
--          width and the labels take the rest), Empty, Shown(), Top (share of the screen height it starts at, on the right)
function Window:Card(options)
	local win = self
	local width, count = options.Width or 232, options.Rows or 8
	local labelW, valueW = options.LabelWidth or 72, options.ValueWidth
	local headH, rowH, whoH = 26, 18, 44

	local holder = new("Frame", { Name = "Card", Size = Offset(width, headH), Visible = false }, self.Screen)
	local panel = new("Frame", {
		Bg = "Background", Size = Dim2(1, 0, 1, 0), Radius = Metrics.FloatRadius, Border = "Outline", ClipsDescendants = true,
	}, holder)
	makeIcon(panel, options.Icon or "target", 14, "Accent", "Background", { Position = Offset(9, 6) })
	label(panel, { Text = options.Title or "Info", TextSize = 12, Weight = Enum.FontWeight.SemiBold, X = 31, RowH = headH })
	new("Frame", { Bg = "Outline", Position = Offset(0, headH), Size = Dim2(1, 0, 0, 1) }, panel)
	local empty = label(panel, { Fg = "InactiveText", Text = options.Empty or "Nothing yet", TextSize = 12, X = 10, Y = headH + 4, RowH = rowH })

	-- everything is made now, so that showing something new makes no objects
	local who = new("Frame", { Position = Offset(0, headH + 1), Size = Dim2(1, 0, 0, whoH), Visible = false }, panel)
	local picture = new("ImageLabel", { Bg = "Element", Position = Offset(10, 7), Size = Offset(30, 30), Radius = FULL }, who)
	local name = label(who, { Text = "", TextSize = 13, Weight = Enum.FontWeight.SemiBold, X = 48, Y = 6, Right = 10, RowH = 16, Truncate = Enum.TextTruncate.AtEnd })
	local sub = label(who, { Fg = "InactiveText", Text = "", TextSize = 11, X = 48, Y = 22, Right = 72, RowH = 14, Truncate = Enum.TextTruncate.AtEnd })
	local tag = new("TextLabel", {
		Text = "", TextSize = 11, Weight = Enum.FontWeight.SemiBold, Position = Offset(width - 78, 22 + capOffset(14, 11)),
		Size = Offset(68, 14), TextXAlignment = Enum.TextXAlignment.Right,
	}, who)

	local rows = {}
	for index = 1, count do
		local frame = new("Frame", { Size = Dim2(1, 0, 0, rowH), Visible = false }, panel)
		local row = { Frame = frame, Shown = false }
		row.Label = label(frame, {
			Fg = function() return if row.Heading then Current.Accent elseif valueW then Current.Text else Current.InactiveText end, Text = "", TextSize = 12, X = 10, RowH = rowH,
			W = not valueW and labelW or nil, Right = valueW and valueW + 14 or nil, Truncate = Enum.TextTruncate.AtEnd,
		})
		row.Value = new("TextLabel", {
			Fg = function() return row.Color or Current.Text end, Text = "", TextSize = 12, TextTruncate = Enum.TextTruncate.AtEnd,
			Position = valueW and Offset(width - valueW - 10, capOffset(rowH, 12)) or Offset(14 + labelW, capOffset(rowH, 12)),
			Size = valueW and Offset(valueW, rowH) or Offset(width - labelW - 24, rowH),
			TextXAlignment = valueW and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left,
		}, frame)
		rows[index] = row
	end

	local data, dirty = nil, true
	local up, faceOf = false, nil -- whether the card is on the screen, and whose picture it has
	bind(tag, "TextColor3", function() return data and data.TagColor or Current.Accent end)
	local card = { Holder = holder }

	function card:Set(value)
		data = value
		dirty = true
	end

	Jobs[function()
		local on = options.Shown == nil or options.Shown() == true
		local shown = on and (win.Visible or data ~= nil)
		if shown ~= up then
			up = shown
			holder.Visible = shown
		end
		if not shown then return end

		-- some cards are set ten times a second with the same rows, so only what differs is written
		if dirty then
			dirty = false
			local y = headH + 1
			local person = data ~= nil and data.Name ~= nil
			who.Visible = person
			if person then
				setText(name, data.Name)
				setText(sub, data.Sub or "")
				setText(tag, data.Tag or "")
				picture.Visible = data.UserId ~= nil
				if data.UserId and data.UserId ~= faceOf then
					faceOf = data.UserId
					picture.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=48&h=48"):format(data.UserId)
				end
				name.Position = Offset(data.UserId and 48 or 10, name.Position.Y.Offset)
				sub.Position = Offset(data.UserId and 48 or 10, sub.Position.Y.Offset)
				y += whoH
			end
			y += 4
			local listed = data and data.Rows or {}
			for index, row in rows do
				local entry = listed[index]
				if row.Shown ~= (entry ~= nil) then
					row.Shown = entry ~= nil
					row.Frame.Visible = row.Shown
				end
				if entry then
					-- room above a heading that follows other rows
					if entry[2] == nil and index > 1 then y += 7 end
					if row.Y ~= y then
						row.Y = y
						row.Frame.Position = Offset(0, y)
					end
					setText(row.Label, entry[1])
					setText(row.Value, entry[2] or "")
					row.Heading, row.Color = entry[2] == nil, entry[3]
					refresh(row.Label, false)
					refresh(row.Value, false)
					y += rowH
				end
			end
			empty.Visible = data == nil
			if data == nil then y += rowH end
			holder.Size = Offset(width, y + 5)
			refresh(tag, false)
		end
	end] = true

	self.Cards = self.Cards or {}
	table.insert(self.Cards, { Holder = holder, Top = options.Top or 0.3, Width = width })
	self.PlaceNames[holder] = "Card " .. (options.Title or "Info")
	self:_makeDraggable(panel, holder, function() return win.Visible end)
	self:_placeOverlays()
	return card
end

-- Everything anchored to the screen is placed at whole pixels, the main defence against blurry text.
function Window:_placeOverlays()
	local size = self.Screen.AbsoluteSize
	if size.X <= 0 then return end
	-- what was put somewhere before goes back there, the rest to its own spot
	for target, name in self.PlaceNames do
		local at = self.Places[name]
		if at then
			self.Moved[target] = true
			target.Position = self:_clamped(target, at[1], at[2])
		end
	end
	if not self.Moved[self.Holder] then self.Holder.Position = Offset(floor(size.X / 2), floor(size.Y / 2)) end
	if self.Watermark and not self.Moved[self.Watermark] then
		self.Watermark.Position = Offset(floor((size.X - self.Watermark.Size.X.Offset) / 2), size.Y - 44)
	end
	if self.Hotkeys and not self.Moved[self.Hotkeys] then self.Hotkeys.Position = Offset(14, floor((size.Y - 300) / 2)) end
	for _, feed in self.Feeds or {} do
		if not self.Moved[feed] then feed.Position = Offset(14, math.max(70, floor(size.Y * 0.12))) end
	end
	for _, card in self.Cards or {} do
		if not self.Moved[card.Holder] then card.Holder.Position = Offset(size.X - card.Width - 14, math.max(70, floor(size.Y * card.Top))) end
	end
	for _, square in self.Squares or {} do
		if not self.Moved[square.Holder] then square.Holder.Position = Offset(square.X, square.Y) end
	end
	if self.NotifyStack and #self.NotifyStack > 0 then self:_stackNotifications() end
end

local LastWindow

function Window:Destroy()
	DragDepth = 0
	for _, plugin in self.Plugins or {} do
		if plugin.Loaded then
			plugin.Loaded = false
			runCleanup(plugin)
		end
	end
	for _, connection in self.Connections do connection:Disconnect() end
	table.clear(Jobs)
	table.clear(JobBuffer)
	table.clear(HoverSet)
	for _, entry in Active do entry.Dead = true end
	table.clear(Active)
	table.clear(Tracks)
	if FrameConnection then
		FrameConnection:Disconnect()
		FrameConnection = nil
	end
	if Focus == self then Focus = nil end
	if ScreenRef == self.Screen then ScreenRef = nil end
	self.Screen:Destroy()
	-- held on to, the closed window would stay in memory until the next one is made
	if LastWindow == self then LastWindow = nil end
	local globalEnv = typeof(getgenv) == "function" and getgenv() or nil
	if globalEnv and globalEnv.__BlossomWindow == self then globalEnv.__BlossomWindow = nil end
end

local Blossom = { Themes = Themes, ThemeOrder = ThemeOrder, Metrics = Metrics, Fonts = Fonts }

-- Diagnostics: how big the library's own bookkeeping is and what its frame loop costs. Numbers that
-- keep climbing while nothing is being added to the UI point at a leak.
local function countKeys(map)
	local n = 0
	for _ in map do n += 1 end
	return n
end

function Blossom.Stats(win)
	StatsWanted = true
	local stats = {
		Animations = #Active, Jobs = countKeys(Jobs), Tracked = countKeys(Tracks), Bound = countKeys(Bound),
		Dynamic = countKeys(Dynamic), Cased = countKeys(Cased), Hovered = countKeys(HoverSet),
		LoopMs = LoopFrames > 0 and LoopTime / LoopFrames * 1000 or 0,
	}
	LoopTime, LoopFrames = 0, 0
	-- Fps and Blossom's own ms per frame: idle, left button held outside any Blossom drag, dragging.
	for name, bucket in FrameSplit do
		if bucket[3] > 0 then
			stats[name .. "Fps"] = math.floor(bucket[3] / bucket[1] + 0.5)
			stats[name .. "BlossomMs"] = bucket[2] / bucket[3] * 1000
		end
		bucket[1], bucket[2], bucket[3] = 0, 0, 0
	end
	if win then
		stats.ResizeJobs, stats.Index, stats.Dependents = #win.ResizeJobs, #win.Index, #win.Dependents
		stats.Connections = #win.Connections
		local all = win.Screen and win.Screen:GetDescendants() or {}
		stats.Instances, stats.CanvasGroups = #all, 0
		for _, inst in all do
			if inst.ClassName == "CanvasGroup" then stats.CanvasGroups += 1 end
		end
	end
	return stats
end

-- Prints Blossom.Stats every few seconds: Blossom.Profile(Window) to start, Blossom.Profile() to stop.
local ProfileThread
function Blossom.Profile(win, every)
	if ProfileThread then task.cancel(ProfileThread); ProfileThread = nil end
	if not win then return end
	ProfileThread = task.spawn(function()
		while true do
			task.wait(every or 5)
			local stats, parts = Blossom.Stats(win), {}
			for key, value in stats do
				local text = (key == "LoopMs" or string.find(key, "BlossomMs", 1, true)) and ("%.3f"):format(value) or tostring(value)
				table.insert(parts, ("%s=%s"):format(key, text))
			end
			table.sort(parts)
			print("[Blossom] " .. table.concat(parts, " "))
		end
	end)
end

-- True while any Blossom drag is running: the window, a section, a slider, the colour picker.
-- Scripts that act while the left mouse button is held can skip their work then.
function Blossom.IsDragging()
	return DragDepth > 0
end

function Blossom.new(options)
	options = options or {}
	DataFolder = options.Folder or "Blossom"
	ConfigFolder = options.ConfigFolder or DataFolder
	LayoutStore.Path, FavouritesStore.Path = dataPath("layout.json"), dataPath("favourites.json")
	PluginStore.Path, PLUGIN_FOLDER = dataPath("plugins.json"), dataPath("Plugins")
	local globalEnv = typeof(getgenv) == "function" and getgenv() or nil
	local previous = LastWindow or (globalEnv and globalEnv.__BlossomWindow)
	if previous then pcall(previous.Destroy, previous) end
	if options.Theme and Themes[options.Theme] then
		for key, value in Themes[options.Theme] do Current[key] = value end
	end
	if options.Font then FontFamily = Fonts[options.Font] or options.Font end
	preloadFont(FontFamily)
	local minSize = options.MinSize or Vec2(Metrics.MinWindowW, Metrics.MinWindowH)
	minSize = Vec2(minSize.X - minSize.X % 2, minSize.Y - minSize.Y % 2)
	local startSize = options.Size or Vec2(Metrics.WindowW, Metrics.WindowH)
	local startW, startH = evenClamp(startSize.X, minSize.X, math.huge), evenClamp(startSize.Y, minSize.Y, math.huge)
	local win = setmetatable({
		Width = startW, Height = startH, MinSize = minSize, ColumnW = (startW - Metrics.ContentX - Metrics.Pad * 3) / 2,
		ResizeJobs = {}, ResizeHandles = {},
		Version = options.Version,
		Supports = options.Supports,
		Title = options.Title or "Blossom", Logo = options.Logo, TintLogo = options.TintLogo == true, Tabs = {}, Sections = {}, Columns = {}, Index = {}, Binds = {}, Colors = {}, Flags = {},
		ThemeRows = {}, HotkeyEntries = {}, HotkeyOrder = {}, NotifyStack = {}, Connections = {}, Jobs = {}, Moved = {}, PendingThemeKeys = {}, FlagOwners = {},
		ThemeClock = 0, SidebarY = Metrics.FirstCategory, SidebarHasTabs = false, SidebarAfterCategory = false,
		Visible = true, ThemeName = options.Theme or "Blossom", MenuKey = options.MenuKey or Enum.KeyCode.RightShift,
		LastPopupTime = 0, DropdownClosedAt = 0, Dependents = {}, DialogQueue = {},
		Places = LayoutStore.read(), PlaceNames = {},
	}, Window)
	win.FavouritesOn = options.Favourites ~= false
	win.Favourites, win.FavMirrors, win.FavGroups, win.FavQueue, win.MenuOwners = win.FavouritesOn and FavouritesStore.read() or {}, {}, {}, {}, {}
	-- Plugins = false turns them off; a table adds plugins written in the menu script itself.
	win.PluginsOn = options.Plugins ~= false
	win.PluginSources = type(options.Plugins) == "table" and options.Plugins or {}
	win.PluginFolderOn = win.PluginsOn
	win.Plugins, win.PluginByName, win.PluginsOff, win.UnclaimedValues = {}, {}, PluginStore.read(), {}
	ensureLoop()
	LastWindow, Focus = win, win
	if globalEnv then globalEnv.__BlossomWindow = win end

	local screen = new("ScreenGui", { Name = "Blossom", ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 100 })
	guiParent(screen)
	win.Screen = screen
	ScreenRef = screen

	-- the size it was left at, as far as this screen has room for it
	local left = win.Places.Window
	if left and type(left[3]) == "number" and type(left[4]) == "number" then
		local room = screen.AbsoluteSize
		win.Width = evenClamp(math.min(left[3], room.X > 0 and room.X - 8 or left[3]), minSize.X, math.huge)
		win.Height = evenClamp(math.min(left[4], room.Y > 0 and room.Y - 8 or left[4]), minSize.Y, math.huge)
		win.ColumnW = (win.Width - Metrics.ContentX - Metrics.Pad * 3) / 2
		startW, startH = win.Width, win.Height
	end

	local holder = new("Frame", {
		Name = "Window", AnchorPoint = Vec2(0.5, 0.5), Size = Offset(win.Width, win.Height), ZIndex = 10,
	}, screen)
	win.Holder = holder
	win.PlaceNames[holder] = "Window"
	local root = new("Frame", { Bg = "Background", Active = true, Size = Dim2(1, 0, 1, 0), Radius = Metrics.WindowRadius, Border = "Outline" }, holder)
	addShadow(root, "Large")
	win.Root = root
	win.Fader = newGroupFader(holder, root, 24)
	-- A Modal button frees the cursor from first-person camera lock while the menu is open.
	-- UnlockMouse = false leaves the cursor as the game has it (locked in first person).
	win.UnlockMouse = options.UnlockMouse ~= false
	Instant = options.Instant ~= false
	win.ModalButton = new("TextButton", { Modal = win.UnlockMouse, Size = Offset(1, 1) }, holder)

	local sidebar = new("Frame", { Size = Dim2(0, Metrics.SidebarW, 1, 0) }, root)
	win.Sidebar = sidebar
	win.LogoSpots = {}
	table.insert(win.LogoSpots, { Parent = sidebar, Size = 20, Position = Offset(Metrics.Pad * 2, 15), Icon = makeLogo(win, sidebar, 20, Offset(Metrics.Pad * 2, 15)) })
	label(sidebar, { Text = win.Title, TextSize = 16, Weight = Enum.FontWeight.Bold, X = 51, Y = 11, RowH = 28, W = 85 })
	win.Indicator = new("Frame", { Bg = "Inline", Size = Offset(Metrics.TabW - 2, Metrics.TabH - 2), Radius = Metrics.PillRadius, Border = "Outline", Visible = false }, sidebar)
	local searchButton = new("TextButton", {
		Position = Dim2(0, Metrics.Pad + 1, 1, -(Metrics.Pad + Metrics.SearchH) + 1), Size = Offset(Metrics.TabW - 2, Metrics.SearchH - 2), Radius = Metrics.PillRadius, Border = "Outline", BackgroundTransparency = 0,
	}, sidebar)
	interactive(searchButton, "Inline")
	win.SearchButton = searchButton
	makeIcon(searchButton, "search", 14, "InactiveText", "Inline", { Position = Offset(6, 6) })
	win.SearchLabel = label(searchButton, { Fg = "InactiveText", Text = "Search...", X = 30, RowH = Metrics.SearchH - 2, Right = 6 })
	searchButton.MouseButton1Click:Connect(function() win:OpenSearch() end)

	new("Frame", { Bg = "Outline", Position = Offset(Metrics.SidebarW, 0), Size = Dim2(0, 1, 1, 0) }, root)
	local content = new("Frame", { Bg = "Tab", Position = Offset(Metrics.ContentX, 0), Size = Dim2(1, -Metrics.ContentX, 1, 0), Radius = Metrics.WindowRadius }, root)
	new("Frame", { Name = "CornerPatch", Bg = "Tab", Size = Dim2(0, 12, 1, 0) }, content)
	win.Pages = new("Frame", {
		Name = "Pages", Position = Offset(0, Metrics.Pad), Size = Dim2(1, 0, 1, -Metrics.Pad * 2), ClipsDescendants = true,
	}, content)
	win.Veil = new("Frame", { Bg = "Tab", BackgroundTransparency = 1, Size = Dim2(1, 0, 1, 0), ZIndex = 5 }, win.Pages)

	-- Where the tabs that aren't open wait. Roblox repositions every descendant of the window when it moves and walks
	-- them all when it is shown, and with every tab inside that was thousands of objects a frame while dragging. The
	-- park never moves or shows, and is the size of the page area so that parked pages measure the same.
	win.Park = new("Frame", {
		Name = "Park", Visible = false, Size = Offset(startW - Metrics.ContentX, startH - Metrics.Pad * 2),
	}, screen)

	win.DragLayer = new("Frame", { Name = "Drag", Size = Dim2(1, 0, 1, 0), ZIndex = 30 }, screen)
	-- Settings panels sit under popups and dropdown lists, which can open from inside them.
	win.Panels = new("Frame", { Name = "Panels", Size = Dim2(1, 0, 1, 0), ZIndex = 38 }, screen)
	win.Popups = new("Frame", { Name = "Popups", Size = Dim2(1, 0, 1, 0), ZIndex = 40 }, screen)
	win.Dropdowns = new("Frame", { Name = "Dropdowns", Size = Dim2(1, 0, 1, 0), ZIndex = 45 }, screen)
	win.Notifications = new("Frame", { Name = "Notifications", Size = Dim2(1, 0, 1, 0), ZIndex = 50 }, screen)

	win:_buildWatermark(options)
	win:_buildHotkeys()
	win:_buildKeybindMenu()
	win:_buildElementMenu()
	win:_buildPicker()
	win:_buildSearch()
	table.insert(win.ResizeJobs, function()
		if win.ActiveDialog and win.ActiveDialog.Place then win.ActiveDialog.Place() end
	end)
	if options.Resizable ~= false then win:_buildResize() end
	win:_placeOverlays()
	win.WatermarkLayout()
	table.insert(win.Connections, screen:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() win:_placeOverlays() end))

	win:_makeDraggable(root, holder, function(point) return not win:_overControl(point) end)

	table.insert(win.Connections, UserInputService.InputBegan:Connect(function(input, processed)
		if isClick(input) then
			local point = mousePos()
			local dropdown = win.OpenDropdown
			local overDropdown = dropdown and inside(dropdown.Panel, point)
			if dropdown and not overDropdown then
				if inside(dropdown.Input, point) then
					win.DropdownClosedBy, win.DropdownClosedAt = dropdown.Input, os.clock()
				end
				dropdown:Toggle(false)
			end
			local overPopup = win.ActivePopup and inside(win.ActivePopup.Frame, point, 6)
			if win.ActivePopup and not overDropdown and not overPopup then
				win:ClosePopup()
			end
			local panel = win.ShownPanel
			if panel and not overDropdown and not overPopup and not inside(panel.Frame, point, 6) and not inside(panel.Cog, point, 3) then
				win:CloseSettings()
			end
			win:_hideTip()
		end
		-- An open dialog takes Enter (its main button) and Escape (cancel) before anything else.
		local dialog = win.ActiveDialog
		if dialog and win.Visible and input.UserInputType == Enum.UserInputType.Keyboard then
			if input.KeyCode == Enum.KeyCode.Escape then
				dialog.Dismiss()
				return
			elseif (input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.KeypadEnter)
				and not processed and not UserInputService:GetFocusedTextBox()
			then
				dialog.Accept()
				return
			end
		end
		local search = win.Search
		if search.Open and input.UserInputType == Enum.UserInputType.Keyboard then
			if input.KeyCode == Enum.KeyCode.Down or input.KeyCode == Enum.KeyCode.Up then
				search.Select(search.Selected + (input.KeyCode == Enum.KeyCode.Down and 1 or -1), true)
				return
			elseif input.KeyCode == Enum.KeyCode.Escape then
				win:CloseSearch()
				return
			elseif input.KeyCode == Enum.KeyCode.Return and not search.Box:IsFocused() then
				search.Choose()
				return
			end
		end
		if input.KeyCode == Enum.KeyCode.F and win.Visible and not search.Open
			and (UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)) then
			win:OpenSearch()
			return
		end
		local listening = win.Listening
		if listening then
			local isKey = input.UserInputType == Enum.UserInputType.Keyboard
			local isMouse = input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.MouseButton3
			if isKey or isMouse then
				win.Listening = nil
				listening.Listening = false
				local Key = nil
				if not (isKey and input.KeyCode == Enum.KeyCode.Escape) then
					Key = isKey and input.KeyCode or input.UserInputType
				end
				win:_Bind(listening, Key)
			elseif isClick(input) then
				win.Listening = nil
				listening.Listening = false
				listening.Refresh()
			end
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and win.OpenDropdown then
			win.OpenDropdown:Toggle(false)
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape and win.ShownPanel then
			win:CloseSettings()
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton2 and win:_elementMenuAt(mousePos()) then return end
		if processed then return end
		if input.KeyCode == win.MenuKey then win:Toggle() end
		for _, object in win.Binds do
			if object.Key and not object.Owner.Locked and (object.Key == input.KeyCode or object.Key == input.UserInputType) then
				fire(object.OnPress)
			end
		end
	end))

	table.insert(win.Connections, UserInputService.InputEnded:Connect(function(input)
		for _, object in win.Binds do
			if object.Key and (object.Key == input.KeyCode or object.Key == input.UserInputType) then
				fire(object.OnRelease)
			end
		end
	end))

	table.insert(win.Connections, UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseWheel or not win.Visible or win.Search.Open or not win.CurrentTab then return end
		local point = mousePos()
		local dropdown = win.OpenDropdown
		if dropdown then
			if inside(dropdown.Panel, point) then return end
			dropdown:Toggle(false)
		end
		for _, target in win.WheelTargets or {} do
			if target(point, input.Position.Z) then return end
		end
		local panel, popup = win.ShownPanel, win.ActivePopup
		if win.ActiveDialog or (panel and inside(panel.Frame, point)) or (popup and inside(popup.Frame, point)) then return end
		for _, column in win.CurrentTab.Columns do
			if inside(column.Scroll, point) then
				column:ScrollTo(column.Target - input.Position.Z * 60)
			end
		end
	end))

	local clock, colorClock = 0, 0
	local function perFrame(dt)
		clock += dt
		colorClock += dt
		win:_flushThemeColors(dt)
		-- the bar they stay above can move (an item equipped makes it taller)
		if win.NotifyLimit and #win.NotifyStack > 0 and win:_notifyBottom() ~= win.NotifyBottom then
			win:_stackNotifications()
		end
		-- With the menu closed nothing of it is seen, so the passes over its elements wait for it to open again
		local shown = win.Visible
		if win.OpenDropdown then win.OpenDropdown.Follow() end
		if shown and win.CurrentTab then
			for _, column in win.CurrentTab.Columns do
				local y = column.Scroll.CanvasPosition.Y
				local showTop, showBottom = y > 1, y < column.ContentH - column.Scroll.AbsoluteSize.Y - 1
				if showTop ~= column.ShowTop then
					column.ShowTop = showTop
					animate(column.FadeTop, "BackgroundTransparency", showTop and 0 or 1, "Fast")
				end
				if showBottom ~= column.ShowBottom then
					column.ShowBottom = showBottom
					animate(column.FadeBottom, "BackgroundTransparency", showBottom and 0 or 1, "Fast")
				end
			end
		end
		if win.Search.Dirty then
			win.Search.Dirty = false
			win.Search.Sync()
		end
		local panel = win.ShownPanel
		if panel then
			-- A moment's grace on opening: search opens a panel while its column is still scrolling to it.
			if os.clock() - panel.OpenedAt > 0.6 and not panel.InView() then
				win:CloseSettings()
			else
				panel.Follow()
			end
		end
		-- Every element whose condition changed is shown or hidden first, then each section is laid
		-- out once. One at a time, a row whose cells all hide together would stretch the last cell
		-- across the row for a moment, as if its neighbours were gone while they're still fading.
		local sections
		if shown then
			for _, entry in win.Dependents do
				if entry:Evaluate() ~= entry.Item.Visible then
					entry:Update(true)
					sections = sections or {}
					sections[entry.Item.Section] = true
				end
			end
		end
		if sections then
			for section in sections do section:Layout(true) end
		end
		if win.Lockers then
			for _, entry in win.Lockers do
				local locked = entry:Evaluate()
				if locked ~= entry.Item.LockCond then
					entry.Item.LockCond = locked
					applyLock(win, entry.Item)
				end
			end
		end
		if colorClock >= 1 / 30 then
			colorClock = 0
			for _, color in win.Colors do
				if color.MirrorOf then continue end -- a copy in Favourites follows its element
				if color.Animation == "Rainbow" then
					local _, s, v = color.Value:ToHSV()
					color:Set(Color3.fromHSV((clock * 0.25) % 1, math.max(s, 0.5), math.max(v, 0.6)))
				elseif color.Animation == "Pulse" then
					local h, s = color.Value:ToHSV()
					color:Set(Color3.fromHSV(h, s, 0.65 + math.sin(clock * 4) * 0.35))
				end
			end
		end
	end
	Jobs[perFrame] = true
	table.insert(win.Jobs, perFrame)

	-- Elements are added after this returns; the passes measure them once the font is in.
	win:_remeasureSoon()
	holder.Visible, win.Visible = false, false
	win.Watermark.Visible, win.Hotkeys.Visible = false, false
	if win.PluginsOn then win:_scanPlugins() end
	-- Plugins run once the menu script has built its own tabs, so their category comes last.
	task.defer(function()
		if win.Screen.Parent == nil or not win.PluginsOn then return end
		for _, plugin in win.Plugins do
			if not win.PluginsOff[plugin.Name] then win:LoadPlugin(plugin.Name) end
		end
	end)
	task.defer(function()
		if win.Screen.Parent == nil then return end
		win:SetVisible(true)
		newFader(win.Watermark):Show()
		newFader(win.Hotkeys):Show()
	end)

	return win
end

return Blossom
