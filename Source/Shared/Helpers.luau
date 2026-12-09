local Helpers = { Threads = {}, Drawings = {}, Connections = {}, }

local Base = require("@routes/Base")
local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()

--@ types
export type Filter = (Player: Player, Character: Model, RootPart: BasePart) -> boolean

--@ private
local function PassesAll(Filters: {Filter}, Player: Player, Character: Model, RootPart: BasePart): boolean
	for _, Filter in Filters do
		if not Filter(Player, Character, RootPart) then
			return false
		end
	end
	return true
end

--@ public
function Helpers.IsVisible(Player: Player, Character: Model, RootPart: BasePart): boolean
	local Origin = workspace.CurrentCamera.CFrame.Position

	local Params = RaycastParams.new()
	Params.FilterType = Enum.RaycastFilterType.Exclude
	Params.FilterDescendantsInstances = { LocalPlayer.Character }

	local Result = workspace:Raycast(Origin, RootPart.Position - Origin, Params)
	return Result == nil or Result.Instance:IsDescendantOf(Character)
end

function Helpers.GetClosestPlayerToMouse(Radius: number?, Filters: {Filter}?, FOV: number?): (Player?, number?)
	local Camera = workspace.CurrentCamera
	local MousePosition = Vector2.new(Mouse.X, Mouse.Y)
	local ClosestPlayer: Player? = nil
	local ClosestDistance = FOV or math.huge

	local LocalCharacter = LocalPlayer.Character
	local LocalRoot = LocalCharacter and LocalCharacter:FindFirstChild("HumanoidRootPart")
	if Radius and not LocalRoot then return nil, nil end

	for _, Player in Players:GetPlayers() do
		if Player == LocalPlayer then continue end

		local Character = Player.Character
		local RootPart = Character and Character:FindFirstChild("HumanoidRootPart")
		if not RootPart then continue end

		if Radius and (RootPart.Position - LocalRoot.Position).Magnitude > Radius then continue end

		local ScreenPosition, OnScreen = Camera:WorldToScreenPoint(RootPart.Position)
		if not OnScreen then continue end

		local Distance = (MousePosition - Vector2.new(ScreenPosition.X, ScreenPosition.Y)).Magnitude
		if Distance >= ClosestDistance then continue end
		if Filters and not PassesAll(Filters, Player, Character, RootPart) then continue end

		ClosestPlayer, ClosestDistance = Player, Distance
	end

	return ClosestPlayer, if ClosestPlayer then ClosestDistance else nil
end

function Helpers.FetchUpvalue(func, name)
	local Found

	for Index, Value in debug.getupvalues(func) do
		if typeof(Value) == "function" then
			Found = debug.getinfo(Value).name == name and Index or nil
		end
	end

	return Found
end

function Helpers.NewThread(Callback, ...)
	local Thread = task.spawn(Callback, ...)
	table.insert(Helpers.Threads, Thread)
	return Thread
end

function Helpers.Drawing(Type: string, Properties: {})
	local Object = Drawing.new(Type)
	for Property, Value in Properties do
		Object[Property] = Value
	end

	table.insert(Helpers.Drawings, Object)
	return Object
end

function Helpers.Connection(Connection)
    table.insert(Helpers.Connections, Connection)
    return Connection
end

function Helpers.Cleanup()
    for _, Thread in Helpers.Threads do
        if coroutine.status(Thread) ~= "dead" then
            task.cancel(Thread)
        end
    end

    for _, Connection in Helpers.Connections do
        Connection:Disconnect()
    end

    for _, Draw in Helpers.Drawings do
        pcall(function()
            Draw:Remove()
        end)
    end

    table.clear(Helpers.Threads)
    table.clear(Helpers.Drawings)
    table.clear(Helpers.Connections)
end

Base.OnCleanup(function()
	Helpers.Cleanup()
end)

return Helpers