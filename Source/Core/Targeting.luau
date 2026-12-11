local Targeting = {}

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer

--@ types
-- Player is nil for extra targets that are not players, like zombies
export type Filter = (Player: Player?, Character: Model, Part: BasePart) -> boolean

--@ private
local function PassesAll(Filters: {Filter}, Player: Player?, Character: Model, Part: BasePart): boolean
	for _, Filter in Filters do
		if not Filter(Player, Character, Part) then
			return false
		end
	end
	return true
end

-- one set of parameters for every line of sight check: making one per candidate per frame is what costs, and the
-- filter only has to be set again when the character changes
local SightParams = RaycastParams.new()
SightParams.FilterType = Enum.RaycastFilterType.Exclude
local SightIgnoring = nil

--@ public
function Targeting.IsVisible(Player: Player?, Character: Model, Part: BasePart): boolean
	local Origin = workspace.CurrentCamera.CFrame.Position

	local Mine = LocalPlayer.Character
	if Mine ~= SightIgnoring then
		SightIgnoring = Mine
		SightParams.FilterDescendantsInstances = { Mine }
	end

	local Result = workspace:Raycast(Origin, Part.Position - Origin, SightParams)
	return Result == nil or Result.Instance:IsDescendantOf(Character)
end

export type Options = {
	Radius: number?,      -- ignore targets farther than this many studs
	Filters: {Filter}?,   -- every filter must accept the aim part
	FOV: number?,         -- ignore aim parts farther than this many pixels from the mouse
	Extra: {Model}?,      -- extra non-player models to consider, like zombies
	Mode: string?,        -- "Mouse", "Player" or "Both", see below
	Parts: {string}?,     -- aim part names to look for, default { "HumanoidRootPart" }
	ClosestPart: boolean?, -- true: use whichever of Parts is closest to the mouse, false: the first one found
}

-- Best target. Every other player is a candidate, and so is each model in Extra. A candidate is judged by its
-- aim part: the part must be on screen, within Radius studs, inside the FOV circle (when FOV is set) and
-- accepted by every filter. With ClosestPart the aim part is the part closest to the mouse that passes, so a
-- target is only dropped when none of its parts qualify.
-- Mode decides the winner among the candidates, the lowest score wins:
--   "Mouse"  closest to the mouse
--   "Player" closest to the local player
--   "Both"   MouseDistance / MouseScale + PlayerDistance / PlayerScale, where MouseScale is the FOV
--            (or half the screen when FOV is nil) and PlayerScale is Radius (or DefaultRange studs)
-- Returns the character model, the aim part and the score.
local DefaultRange = 500
local DefaultParts = { "HumanoidRootPart" }

function Targeting.GetClosest(Options: Options): (Model?, BasePart?, number?)
	local Radius, Filters, FOV = Options.Radius, Options.Filters, Options.FOV
	local Names = Options.Parts or DefaultParts

	local Camera = workspace.CurrentCamera
	-- the mouse and targets are both in viewport space, the same space the FOV circle is drawn in
	local MousePosition = UserInputService:GetMouseLocation()
	local BestCharacter: Model? = nil
	local BestPart: BasePart? = nil
	local BestScore = math.huge

	local MouseScale = FOV or Camera.ViewportSize.Magnitude / 2
	local PlayerScale = Radius or DefaultRange

	local LocalCharacter = LocalPlayer.Character
	local LocalRoot = LocalCharacter and LocalCharacter:FindFirstChild("HumanoidRootPart")
	if not LocalRoot then return nil, nil, nil end

	-- where one part is relative to the mouse and to us, nil when it is off screen, too far or outside the FOV
	local function Evaluate(Part: BasePart)
		local WorldDistance = (Part.Position - LocalRoot.Position).Magnitude
		if Radius and WorldDistance > Radius then return nil end

		local ScreenPosition, OnScreen = Camera:WorldToViewportPoint(Part.Position)
		if not OnScreen then return nil end

		local MouseDistance = (MousePosition - Vector2.new(ScreenPosition.X, ScreenPosition.Y)).Magnitude
		if FOV and MouseDistance >= FOV then return nil end

		return { Part = Part, Mouse = MouseDistance, World = WorldDistance }
	end

	-- the usable aim parts of a character, closest to the mouse first
	-- without ClosestPart only the first part that exists is judged
	local function Measure(Character: Model)
		local Found = {}

		for _, Name in Names do
			local Part = Character:FindFirstChild(Name)
			if Part and Part:IsA("BasePart") then
				local Entry = Evaluate(Part)
				if Entry then
					table.insert(Found, Entry)
				end

				if not Options.ClosestPart then break end
			end
		end

		table.sort(Found, function(A, B) return A.Mouse < B.Mouse end)
		return Found
	end

	local function Consider(Player: Player?, Character: Model?)
		if not Character then return end

		for _, Entry in Measure(Character) do
			if not Filters or PassesAll(Filters, Player, Character, Entry.Part) then
				local Score
				if Options.Mode == "Mouse" then
					Score = Entry.Mouse
				elseif Options.Mode == "Player" then
					Score = Entry.World
				else
					Score = Entry.Mouse / MouseScale + Entry.World / PlayerScale
				end

				if Score < BestScore then
					BestCharacter, BestPart, BestScore = Character, Entry.Part, Score
				end

				-- parts are sorted by mouse distance, the first one that passes is the closest
				break
			end
		end
	end

	for _, Player in Players:GetPlayers() do
		if Player ~= LocalPlayer then
			Consider(Player, Player.Character)
		end
	end

	if Options.Extra then
		for _, Character in Options.Extra do
			Consider(nil, Character)
		end
	end

	return BestCharacter, BestPart, if BestCharacter then BestScore else nil
end

-- keeps only the checks whose name is switched on, e.g. Enabled = { ["Team Check"] = true }
function Targeting.BuildFilters(Checks: { [string]: Filter }, Enabled: { [string]: boolean }): { Filter }
	local Filters = {}
	for Name, Check in Checks do
		if Enabled[Name] then
			table.insert(Filters, Check)
		end
	end
	return Filters
end

return Targeting
