-- The warning shown before anything else loads: no menu, no hooks, no features exist yet, so this is built from plain
-- instances instead of the menu library. Colors and font match the menu's Slate theme.
local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local TweenService = game:GetService("TweenService")

local Colors = {
	Dim = Color3.new(0, 0, 0),
	Card = Color3.fromRGB(28, 29, 31),
	Outline = Color3.fromRGB(52, 54, 58),
	Text = Color3.fromRGB(236, 237, 240),
	Inactive = Color3.fromRGB(150, 152, 158),
	Element = Color3.fromRGB(35, 36, 39),
	Hovered = Color3.fromRGB(58, 60, 64),
	Danger = Color3.fromRGB(214, 92, 84),
	Accent = Color3.fromRGB(104, 150, 222),
}

local InterFont = "rbxassetid://12187365364" -- the menu's Inter
local Fast = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local Warning = {}

-- Waits until the player's character is in the world for the first time: in AR2 that is after the first spawn, when the
-- game has built its own character object and camera around it.
function Warning.WaitForCharacter()
	local LocalPlayer = Players.LocalPlayer

	while true do
		local Character = LocalPlayer.Character
		local Root = Character and Character:FindFirstChild("HumanoidRootPart")

		if Root and Character:IsDescendantOf(workspace) then
			return Character
		end

		if Character then
			Character:WaitForChild("HumanoidRootPart", 5)
			-- it may have a root already and not be in the world yet, and the wait above then returns at once
			task.wait(0.1)
		else
			LocalPlayer.CharacterAdded:Wait()
		end
	end
end

local function New(Class, Properties, Parent)
	local Object = Instance.new(Class)
	for Key, Value in Properties do
		Object[Key] = Value
	end
	Object.Parent = Parent
	return Object
end

local function Round(Parent, Radius)
	New("UICorner", { CornerRadius = UDim.new(0, Radius) }, Parent)
end

local function Stroke(Parent, Color)
	New("UIStroke", { Color = Color, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, Parent)
end

local function Inter(Weight)
	return Font.new(InterFont, Weight)
end

-- Shows the warning and yields until it is answered. Returns true for Continue, false for Cancel.
-- Options: Title, Text, Confirm, Cancel, Delay (seconds before Continue can be pressed), Accent (the title and Confirm
-- color, red unless given), Code (a line shown in a box below the text, selectable so it can be copied by hand),
-- Remember (adds a "Remember my answer" box; the second value returned says whether it was ticked).
function Warning.Ask(Options)
	local Parent = CoreGui
	if typeof(gethui) == "function" then
		pcall(function()
			Parent = gethui()
		end)
	end

	local Screen = New("ScreenGui", {
		Name = "CitadelleWarning",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 10000,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, Parent)

	-- Modal frees the mouse in first person so the buttons can be clicked
	local Dim = New("TextButton", {
		Text = "",
		AutoButtonColor = false,
		Modal = true,
		BackgroundColor3 = Colors.Dim,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
	}, Screen)

	-- a CanvasGroup so the whole card fades in and out as one
	local Card = New("CanvasGroup", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 12),
		Size = UDim2.fromOffset(380, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Colors.Card,
		GroupTransparency = 1,
	}, Screen)
	Round(Card, 6)
	Stroke(Card, Colors.Outline)
	New("UIPadding", {
		PaddingTop = UDim.new(0, 18),
		PaddingBottom = UDim.new(0, 16),
		PaddingLeft = UDim.new(0, 18),
		PaddingRight = UDim.new(0, 18),
	}, Card)
	New("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, Card)

	New("TextLabel", {
		LayoutOrder = 1,
		Text = Options.Title or "Warning",
		FontFace = Inter(Enum.FontWeight.Bold),
		TextSize = 17,
		TextColor3 = Options.Accent or Colors.Danger,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 20),
	}, Card)

	New("TextLabel", {
		LayoutOrder = 2,
		Text = Options.Text or "",
		FontFace = Inter(Enum.FontWeight.Medium),
		TextSize = 14,
		TextColor3 = Colors.Text,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, Card)

	if Options.Code then
		local Box = New("TextBox", {
			LayoutOrder = 3,
			Text = Options.Code,
			Font = Enum.Font.RobotoMono,
			TextSize = 12,
			TextColor3 = Colors.Text,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextEditable = false,
			ClearTextOnFocus = false,
			MultiLine = true,
			BackgroundColor3 = Colors.Element,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
		}, Card)
		Round(Box, 4)
		Stroke(Box, Colors.Outline)
		New("UIPadding", {
			PaddingTop = UDim.new(0, 7),
			PaddingBottom = UDim.new(0, 7),
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 8),
		}, Box)
	end

	local Remember = false

	if Options.Remember then
		local Line = New("TextButton", {
			LayoutOrder = 4,
			Text = "",
			AutoButtonColor = false,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 18),
		}, Card)
		local Box = New("Frame", {
			Position = UDim2.fromOffset(1, 2),
			Size = UDim2.fromOffset(14, 14),
			BackgroundColor3 = Colors.Element,
		}, Line)
		Round(Box, 3)
		Stroke(Box, Colors.Outline)
		local Fill = New("Frame", {
			Position = UDim2.fromOffset(3, 3),
			Size = UDim2.fromOffset(8, 8),
			BackgroundColor3 = Options.Accent or Colors.Danger,
			BackgroundTransparency = 1,
		}, Box)
		Round(Fill, 2)
		New("TextLabel", {
			Text = "Remember my answer",
			FontFace = Inter(Enum.FontWeight.Medium),
			TextSize = 13,
			TextColor3 = Colors.Inactive,
			TextXAlignment = Enum.TextXAlignment.Left,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(23, 0),
			Size = UDim2.new(1, -23, 1, 0),
		}, Line)

		Line.MouseButton1Click:Connect(function()
			Remember = not Remember
			TweenService:Create(Fill, Fast, { BackgroundTransparency = if Remember then 0 else 1 }):Play()
		end)
	end

	local Row = New("Frame", {
		LayoutOrder = 5,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 32),
	}, Card)
	New("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, Row)

	local function Button(Text, Order, Background, Border)
		local Object = New("TextButton", {
			LayoutOrder = Order,
			Text = Text,
			FontFace = Inter(Enum.FontWeight.SemiBold),
			TextSize = 14,
			TextColor3 = Colors.Text,
			AutoButtonColor = false,
			BackgroundColor3 = Background,
			Size = UDim2.fromOffset(110, 32),
		}, Row)
		Round(Object, 4)
		Stroke(Object, Border)
		return Object
	end

	local Cancel = Button(Options.Cancel or "Cancel", 1, Colors.Element, Colors.Outline)
	local Confirm = Button(Options.Confirm or "Continue", 2, Options.Accent or Colors.Danger, Options.Accent or Colors.Danger)

	for _, Object in { Cancel, Confirm } do
		local Base = Object.BackgroundColor3
		Object.MouseEnter:Connect(function()
			TweenService:Create(Object, Fast, { BackgroundColor3 = Base:Lerp(Colors.Hovered, 0.35) }):Play()
		end)
		Object.MouseLeave:Connect(function()
			TweenService:Create(Object, Fast, { BackgroundColor3 = Base }):Play()
		end)
	end

	TweenService:Create(Dim, Fast, { BackgroundTransparency = 0.45 }):Play()
	TweenService:Create(Card, TweenInfo.new(0.2, Enum.EasingStyle.Quad), { GroupTransparency = 0, Position = UDim2.fromScale(0.5, 0.5) }):Play()

	-- Continue waits a few seconds so the warning is read, counting down on the button
	local Answer = nil
	local Delay = Options.Delay or 0
	local Label = Confirm.Text

	task.spawn(function()
		for Left = Delay, 1, -1 do
			if Answer ~= nil then
				return
			end
			Confirm.Text = `{Label} ({Left})`
			Confirm.BackgroundTransparency = 0.5
			task.wait(1)
		end
		Confirm.Text = Label
		Confirm.BackgroundTransparency = 0
		Delay = 0
	end)

	local Done = Instance.new("BindableEvent")

	Confirm.MouseButton1Click:Connect(function()
		if Delay > 0 or Answer ~= nil then
			return
		end
		Answer = true
		Done:Fire()
	end)
	Cancel.MouseButton1Click:Connect(function()
		if Answer ~= nil then
			return
		end
		Answer = false
		Done:Fire()
	end)

	if Answer == nil then
		Done.Event:Wait()
	end
	Done:Destroy()

	TweenService:Create(Dim, Fast, { BackgroundTransparency = 1 }):Play()
	local Out = TweenService:Create(Card, Fast, { GroupTransparency = 1 })
	Out:Play()
	Out.Completed:Wait()
	Screen:Destroy()

	return Answer, Remember
end

return Warning
