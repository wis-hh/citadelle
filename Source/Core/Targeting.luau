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
local SightVehicle = nil

--@ public
-- What the menu's player list has marked, by UserId: { Whitelist = true } people are never picked as a target, and
-- { Target = true } people are picked over everyone else who passes the same checks. The list's own table.
Targeting.Marks = {} :: { [number]: { [string]: boolean } }

local function MarksOf(Player: Player?, Character: Model?)
	-- nobody marked is the usual case, and then there is no need to ask whose character each zombie is, every pass
	if next(Targeting.Marks) == nil then
		return nil
	end

	Player = Player or Character and Players:GetPlayerFromCharacter(Character)
	return Player and Targeting.Marks[Player.UserId]
end

function Targeting.IsSpared(Player: Player?, Character: Model?): boolean
	local Marked = MarksOf(Player, Character)
	return Marked ~= nil and Marked.Whitelist == true
end

function Targeting.IsPreferred(Player: Player?, Character: Model?): boolean
	local Marked = MarksOf(Player, Character)
	return Marked ~= nil and Marked.Target == true and Marked.Whitelist ~= true
end

function Targeting.Allowed(Player: Player?, Character: Model): boolean
	return not Targeting.IsSpared(Player, Character)
end

-- Targeting.Vehicle is what you are sitting in, set by the game's route: it is never in the way of your own sight
function Targeting.IsVisible(Player: Player?, Character: Model, Part: BasePart): boolean
	local Origin = workspace.CurrentCamera.CFrame.Position

	local Mine = LocalPlayer.Character
	if Mine ~= SightIgnoring or Targeting.Vehicle ~= SightVehicle then
		SightIgnoring, SightVehicle = Mine, Targeting.Vehicle
		SightParams.FilterDescendantsInstances = { Mine, Targeting.Vehicle }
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
	Score: ((Player?, Model, number, number) -> number)?, -- used instead of Mode: (player, model, mouse, studs), lowest wins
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
	local BestRank = 0 -- 1 for a marked target, which beats anyone unmarked whatever the scores

	local MouseScale = FOV or Camera.ViewportSize.Magnitude / 2
	local PlayerScale = Radius or DefaultRange

	local LocalCharacter = LocalPlayer.Character
	local LocalRoot = LocalCharacter and LocalCharacter:FindFirstChild("HumanoidRootPart")
	if not LocalRoot then return nil, nil, nil end

	-- read once for the pass: every part is measured before any filter runs, nothing here can move us in between
	local From = LocalRoot.Position

	-- where one part is relative to the mouse and to us, nil when it is off screen, too far or outside the FOV
	local function Evaluate(Part: BasePart)
		local Position = Part.Position
		local WorldDistance = (Position - From).Magnitude
		if Radius and WorldDistance > Radius then return nil end

		local ScreenPosition, OnScreen = Camera:WorldToViewportPoint(Position)
		if not OnScreen then return nil end

		local MouseDistance = (MousePosition - Vector2.new(ScreenPosition.X, ScreenPosition.Y)).Magnitude
		if FOV and MouseDistance >= FOV then return nil end

		return { Part = Part, Mouse = MouseDistance, World = WorldDistance }
	end

	-- the usable aim parts of a character, closest to the mouse first
	-- without ClosestPart only the first part that exists is judged
	-- nil when no part is usable: most of a crowd is out of range or outside the circle, and costs no table then
	local function Measure(Character: Model)
		local Found = nil

		for _, Name in Names do
			local Part = Character:FindFirstChild(Name)
			if Part and Part:IsA("BasePart") then
				local Entry = Evaluate(Part)
				if Entry then
					if Found then
						table.insert(Found, Entry)
					else
						Found = { Entry }
					end
				end

				if not Options.ClosestPart then break end
			end
		end

		if Found and #Found > 1 then
			table.sort(Found, function(A, B) return A.Mouse < B.Mouse end)
		end
		return Found
	end

	-- who there is to choose from, with what each of their parts would score
	local Candidates = {}

	local function Consider(Player: Player?, Character: Model?)
		if not Character then return end

		local Entries = Measure(Character)
		if not Entries then return end

		local Least = math.huge
		for _, Entry in Entries do
			if Options.Score then
				Entry.Score = Options.Score(Player, Character, Entry.Mouse, Entry.World)
			elseif Options.Mode == "Mouse" then
				Entry.Score = Entry.Mouse
			elseif Options.Mode == "Player" then
				Entry.Score = Entry.World
			else
				Entry.Score = Entry.Mouse / MouseScale + Entry.World / PlayerScale
			end
			Least = math.min(Least, Entry.Score)
		end

		table.insert(Candidates, {
			Player = Player,
			Character = Character,
			Entries = Entries,
			Least = Least,
			Rank = if Targeting.IsPreferred(Player, Character) then 1 else 0,
		})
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

	-- best first: the filters cast rays (and search, for Manipulation), so they are only run until nobody left could win
	table.sort(Candidates, function(A, B)
		if A.Rank ~= B.Rank then return A.Rank > B.Rank end
		return A.Least < B.Least
	end)

	for _, Candidate in Candidates do
		if Candidate.Rank < BestRank or (Candidate.Rank == BestRank and Candidate.Least >= BestScore) then
			break
		end

		local Player, Character = Candidate.Player, Candidate.Character

		for _, Entry in Candidate.Entries do
			if not Filters or PassesAll(Filters, Player, Character, Entry.Part) then
				if Candidate.Rank > BestRank or Entry.Score < BestScore then
					BestCharacter, BestPart, BestScore, BestRank = Character, Entry.Part, Entry.Score, Candidate.Rank
				end

				-- parts are sorted by mouse distance, the first one that passes is the closest
				break
			end
		end
	end

	return BestCharacter, BestPart, if BestCharacter then BestScore else nil
end

-- keeps only the checks whose name is switched on, e.g. Enabled = { ["Team Check"] = true }
function Targeting.BuildFilters(Checks: { [string]: Filter }, Enabled: { [string]: boolean }): { Filter }
	-- the whitelist applies whatever checks are on
	local Filters = { Targeting.Allowed }
	for Name, Check in Checks do
		if Enabled[Name] then
			table.insert(Filters, Check)
		end
	end
	return Filters
end

return Targeting
