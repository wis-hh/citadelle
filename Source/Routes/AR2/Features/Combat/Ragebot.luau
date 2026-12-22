local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Targeting = require("@core/Targeting")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

-- the parts to try, in order, for each Hit Part option. Auto takes the first one that can be seen (or the first one if
-- walls do not matter), so a target behind cover with only a leg showing is still shot.
local PartLists = {
	Head = { "Head", "UpperTorso", "HumanoidRootPart" },
	Torso = { "UpperTorso", "LowerTorso", "HumanoidRootPart" },
	Legs = { "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "HumanoidRootPart" },
	Auto = {
		"Head", "UpperTorso", "LowerTorso", "HumanoidRootPart", "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg",
		"LeftLowerLeg", "RightLowerLeg",
	},
}

local Keep = 0.03 -- seconds an answer is kept: the fire loop asks every frame and a shot asks again for itself

-- The ragebot: picks its own target from everyone in range, on screen or not, aims every shot at it and fires by itself.
-- The shot itself is changed in Hooks.luau (the silent aim hook, which asks Game.Rage for the target while this is on),
-- and the auto reload in Features/Combat/Guns.luau reads the same switch. Range, the team check and zombies come from
-- the Targets section; reaching the target is this feature's own setting, since a ragebot is meant to shoot what the
-- camera cannot see (with Wallbang on, through the wall).
-- Whether the server accepts a hit on someone who is not where your camera looks is its call: the shot is sent the way
-- the game sends any shot, only aimed elsewhere.
return function(self)
	local function GetCharacter()
		local Current = Game.Classes.Players.get()
		return Current and Current.Character
	end

	local function Alive(Model)
		local Humanoid = Model:FindFirstChildOfClass("Humanoid")
		return Model.Parent ~= nil and (not Humanoid or Humanoid.Health > 0)
	end

	-- A nearer target has to be this much nearer to take over from the one being shot, so shots are not split between two
	-- people at about the same distance. A zombie this close counts as much as a player.
	local Stick = 0.6
	local CloseZombie = 15

	-- can a shot from your head get to this point, the way the bullet flies: with its drop, through glass, leaves and the
	-- like, and through up to Walls solid parts
	local function Hits(From, Part, Speed, Walls)
		return Game.Arrives(From, Part.Position, nil, Speed, Walls)
	end

	local Answer = { At = -math.huge }

	local function Search()
		local Character = GetCharacter()
		local Root = Character and Character.Instance and Character.Instance:FindFirstChild("HumanoidRootPart")
		if not Root then
			return nil, nil
		end

		local Camera = workspace.CurrentCamera
		local Range = States["Combat/Selection/Distance"].Value
		local Checks = States["Combat/Selection/Checks"].Value
		local Wanted = States["Combat/Rage/Visible"].Value
		local Names = PartLists[States["Combat/Rage/Part"].Value] or PartLists.Head
		local Priority = States["Combat/Rage/Priority"].Value
		local Closest = Priority == "Crosshair"
		local Scorer = Game.PriorityScore(Priority)
		local Look = Camera.CFrame.LookVector
		-- half the field of view the ragebot picks in, all around at 360
		local Half = math.rad(States["Combat/Rage/FOV"].Value / 2)

		-- the selection's own checks, except line of sight, which is this feature's setting
		local Filters = { Targeting.Allowed }
		for Name, Check in Game.Checks do
			if Checks[Name] and Name ~= "Visible Only" then
				table.insert(Filters, Check)
			end
		end

		-- shots start at your head, not at the camera, which in third person can see over things the shot cannot
		local Head = Character.Instance:FindFirstChild("Head") or Root
		local Item = Character.EquippedItem
		local Speed = if Item and Item.FireConfig then Game.MuzzleSpeed(Item) else 2000
		local Walls = if States["Combat/Rage/Wallbang"].Value or States["Combat/Guns/Wallbang"].Value
			then States["Combat/Guns/Wallbang/Max"].Value
			else 0

		local Candidates = {}

		local function Consider(Player, Model)
			if not Model or Model == Character.Instance or not Alive(Model) then
				return
			end

			local Body = Model:FindFirstChild("HumanoidRootPart")
			if not Body then
				return
			end

			local Away = (Body.Position - Root.Position).Magnitude
			if Away > Range then
				return
			end

			-- how far off your view it is
			local Angle = math.acos(math.clamp(Look:Dot((Body.Position - Camera.CFrame.Position).Unit), -1, 1))
			if Angle > Half + 1e-3 then
				return
			end

			-- how bad this candidate is: studs from you, the angle, or what the priority says of them
			local Score = if Closest then Angle elseif Scorer then Scorer(Player, Model, 0, Away) else Away

			if not Closest and not Scorer and Model == Answer.Target then
				Score *= Stick
			end

			table.insert(Candidates, {
				Player = Player,
				Model = Model,
				Score = Score,
				Marked = Targeting.IsPreferred(Player, Model),
				-- players, and zombies about to reach you, before the other zombies
				Later = Player == nil and Away > CloseZombie,
			})
		end

		for _, Player in Players:GetPlayers() do
			if Player ~= LocalPlayer then
				Consider(Player, Player.Character)
			end
		end

		if Checks["Include Zombies"] then
			local Folder = workspace:FindFirstChild("Zombies")

			if Folder then
				for _, Model in Folder:GetChildren() do
					Consider(nil, Model)
				end
			end
		end

		table.sort(Candidates, function(A, B)
			if A.Marked ~= B.Marked then
				return A.Marked
			end
			if A.Later ~= B.Later then
				return B.Later
			end
			return A.Score < B.Score
		end)

		-- the best candidate that passes the checks and has a part a shot can reach
		local Tried = 0
		local Hidden, HiddenPart = nil, nil -- the best one nothing reaches, for Visible Only off

		for _, Candidate in Candidates do
			local Model = Candidate.Model
			local Passed = true

			for _, Filter in Filters do
				if not Filter(Candidate.Player, Model, Model:FindFirstChild("HumanoidRootPart")) then
					Passed = false
					break
				end
			end

			if not Passed then
				continue
			end

			-- a pass costs rays for every part tried, so it does not go down a long list
			Tried += 1
			if Tried > 12 then
				break
			end

			local Parts = {}
			for _, Name in Names do
				local Part = Model:FindFirstChild(Name)
				if Part and Part:IsA("BasePart") then
					table.insert(Parts, Part)
				end
			end

			-- any part in the open first: a leg in the open beats a head behind a wall
			for _, Part in Parts do
				if Hits(Head.Position, Part, Speed, 0) then
					return Model, Part
				end
			end

			if Walls > 0 then
				for _, Part in Parts do
					if Hits(Head.Position, Part, Speed, Walls) then
						return Model, Part
					end
				end
			end

			-- Manipulation can go round cover. Asked for the best few only, as each one is a search
			if Tried <= 4 and Parts[1] then
				local Part = Game.Reachable(Game.PartsOf(Model, Parts[1], Names), Walls)
				if Part then
					return Model, Part
				end
			end

			if not Hidden and Parts[1] then
				Hidden, HiddenPart = Model, Parts[1]
			end
		end

		if not Wanted then
			return Hidden, HiddenPart
		end

		return nil, nil
	end

	-- what the silent aim hook asks for: the target and the part to send the shot to
	Game.Rage = {
		-- the parts the Hit Part option can use, for a shot to fall back on
		Names = function()
			return PartLists[States["Combat/Rage/Part"].Value] or PartLists.Head
		end,

		Select = function(Fresh)
			local Now = os.clock()

			if Fresh or Now - Answer.At > Keep then
				Answer.Target, Answer.Part = Search()
				Answer.At = Now
			end

			if Answer.Target and (not Answer.Part or Answer.Part.Parent ~= Answer.Target or not Alive(Answer.Target)) then
				Answer.Target, Answer.Part = Search()
				Answer.At = Now
			end

			return Answer.Target, Answer.Part
		end,
	}

	Base.OnCleanup(function()
		Game.Rage = nil
	end)

	--// Auto fire: the fire button, pressed by the game's own input action (the same call the keybind makes)
	local Pressed, PressedItem = false, nil
	local PressAfter = 0 -- not pressed again before this

	local function Release(Character)
		if Pressed then
			Pressed = false

			if Character and Character.Actions then
				task.spawn(pcall, Character.Actions.UseItem, Character, "End")
			end
		end
	end

	local function IsEmpty(Item)
		local Magazine = Item.Attachments and Item.Attachments.Ammo

		if Magazine then
			return (Magazine.WorkingAmount or 0) <= 0
		end

		if Item.FireConfig and Item.FireConfig.InternalMag then
			return (Item.WorkingAmount or 0) <= 0
		end

		return false
	end

	Tracker.Connection(RunService.Heartbeat:Connect(function()
		if not States["Combat/Rage/Enabled"].Value then
			if Pressed then
				Release(GetCharacter())
			end
			return
		end

		local Character = GetCharacter()
		local Item = Character and Character.EquippedItem

		if not Character or not Character.Actions or not Item or Item.Type ~= "Firearm" or Item.Reloading
			or Game.SpectateTarget or GuiService.MenuIsOpen or not States["Combat/Rage/Fire"].Value
		then
			Release(Character)
			return
		end

		if PressedItem ~= Item then
			Release(Character)
			PressedItem = Item
		end

		local Target = Game.Rage.Select()

		if not Target or IsEmpty(Item) then
			Release(Character)
			return
		end

		if Pressed then
			-- an automatic gun keeps firing while held, any other mode fires once per press
			if Item.FireMode ~= "Automatic" then
				Release(Character)
			elseif not Character.UsingItem or not Character.UseItemInput then
				-- the game's fire loop is over (your own click, a shove, a fall), or never began (a menu open)
				Release(Character)
				PressAfter = os.clock() + 0.15
			end
			return
		end

		-- the player is already firing, or the gun is not ready for the next shot
		if Character.UseItemInput or os.clock() < PressAfter or workspace:GetServerTimeNow() < (Item.NextShotValid or 0) then
			return
		end

		-- the automatic fire loop waits inside this call until the input ends, so it runs on its own thread
		Pressed = true
		task.spawn(pcall, Character.Actions.UseItem, Character, "Begin")
	end))

	Base.OnCleanup(function()
		Release(GetCharacter())
	end)
end
