local Players = game:GetService("Players")
local Base = require("@core/Base")
local Support = require("@core/Support")
local Tracker = require("@core/Tracker")
local Hooks = require("@core/Hooks")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local Stats = game:GetService("Stats")
local SoundService = game:GetService("SoundService")

local DefaultMax = 100 -- the game's health bar is a Stats object, 0 to 100
local ForgetAfter = 30 -- seconds without a hit before a player is counted as healed
local MaxDistance = 10 -- how close a player has to be to the hit position to be the one who was hit

-- When one of your bullets hurts something, the server sends "Bullet Damage" with where it happened and how much. The
-- game keeps its handlers for network events in a table (an upvalue of Network.Add) and calls them by name, so the
-- entry is wrapped here instead of hooking any function: the game's own handler still runs first.
return function(self)
	--// Hit sounds
	-- A sound for every hit the server confirms ("Bullet Damage"). That message only says where and how much, so the part
	-- that was hit comes from your own bullets: the impact kept here that landed nearest to it, a head, a limb or the body.
	local Landed = {} -- { Time, Position, Kind }
	local LastSound = 0

	-- on the server's answer takes its handlers, which takes upvalues: without them the sound is always the instant one
	local function AtImpact(): boolean
		return States["Combat/HitSound/Instant"].Value or not Support.Upvalues
	end

	local function KindOf(Part)
		local Name = Part.Name

		if Name == "Head" then
			return "Head"
		elseif Name:find("Arm") or Name:find("Leg") or Name:find("Hand") or Name:find("Foot") then
			return "Limb"
		end

		return "Body"
	end

	local function SoundId(Kind)
		local Name = States["Combat/HitSound/Body"].Value
		if Kind ~= "Body" then
			local Chosen = States["Combat/HitSound/" .. Kind].Value
			if Chosen and Chosen ~= "Same As Body" then
				Name = Chosen
			end
		end

		if Name == "Custom" then
			return tostring(States["Combat/HitSound/Custom"].Value or ""):match("%d+")
		end

		return Game.HitSounds.Ids[Name]
	end

	local function PlaySound(Kind)
		local Id = SoundId(Kind)
		if not Id then
			return
		end

		local Sound = Instance.new("Sound")
		Sound.SoundId = "rbxassetid://" .. Id
		Sound.Volume = States["Combat/HitSound/Volume"].Value
		Sound.PlaybackSpeed = States["Combat/HitSound/Pitch"].Value
		Sound.Parent = SoundService
		Sound.Ended:Connect(function()
			Sound:Destroy()
		end)
		Sound:Play()

		-- one that never loads or never ends is not left behind
		task.delay(10, function()
			Sound:Destroy()
		end)
	end

	Game.HitSoundPreview = function(Kind)
		PlaySound(Kind or "Body")
	end

	-- The game's own hit sound is a clone of a sound under ReplicatedStorage.Assets.Sounds.Impact, made by Resources:Get
	-- in the middle of impactEffects (Bullets.lua), for your bullets and everyone else's alike. Yours is told apart by
	-- LocalHit, which fires right after: what was made just then is muted. The clone is the game's to play.
	local Made = {} -- { Sound, os.clock() }

	local function MuteOwn()
		for _, Entry in Made do
			if os.clock() - Entry[2] < 0.05 then
				Entry[1].Volume = 0
			end
		end
		table.clear(Made)
	end

	do
		local Resources = Game.Libraries.Resources
		local Get
		Get = Hooks.new(Resources.Get, function(Class, Path, ...)
			local Result = Get(Class, Path, ...)

			if type(Path) == "string"
				and Path:find("^ReplicatedStorage%.Assets%.Sounds%.Impact%.")
				and typeof(Result) == "Instance"
				and Result:IsA("Sound")
				and States["Combat/HitSound/Enabled"] and States["Combat/HitSound/Enabled"].Value
				and States["Combat/HitSound/Replace"] and States["Combat/HitSound/Replace"].Value
			then
				if #Made >= 24 then
					table.remove(Made, 1)
				end
				table.insert(Made, { Result, os.clock() })
			end

			return Result
		end).Reference
	end

	-- one sound for a burst, a shotgun lands every pellet in the same frame
	local function Ping(Kind)
		local Now = os.clock()
		if Now - LastSound < 0.04 then
			return
		end

		LastSound = Now
		PlaySound(Kind)
	end

	Tracker.Connection(Game.Libraries.Bullets.LocalHit:Connect(function(Part, _, _, Landing)
		local Raycasting = Game.Libraries.Raycasting
		MuteOwn()

		if typeof(Part) ~= "Instance" or not Part:IsA("BasePart") then
			return
		end

		-- only bullets that hit a player or a zombie
		if not (Raycasting:IsHitCharacter(Part) or Raycasting:IsHitZombie(Part)) then
			return
		end

		local Kind = KindOf(Part)

		-- the game's own sound plays now (a frame later at most), so this does too, without waiting on the server
		if States["Combat/HitSound/Enabled"].Value and AtImpact() then
			Ping(Kind)
		end

		table.insert(Landed, {
			Time = os.clock(),
			Position = if typeof(Landing) == "Vector3" then Landing else Part.Position,
			Kind = Kind,
		})
		if #Landed > 16 then
			table.remove(Landed, 1)
		end
	end))

	local function Hurt(Position, Damage)
		-- Instant has already played it when the bullet landed
		if not States["Combat/HitSound/Enabled"].Value or AtImpact() or type(Damage) ~= "number" or Damage <= 0 then
			return
		end

		local Now = os.clock()
		-- a shotgun answers once per pellet, one sound is enough
		if Now - LastSound < 0.04 then
			return
		end
		LastSound = Now

		local Kind, Best = "Body", 25
		if typeof(Position) == "Vector3" then
			for _, Entry in Landed do
				local Distance = (Entry.Position - Position).Magnitude
				if Now - Entry.Time < 2 and Distance < Best then
					Kind, Best = Entry.Kind, Distance
				end
			end
		end

		PlaySound(Kind)
	end

	local Handlers

	for _, Value in Support.GetUpvalues(Game.Libraries.Network.Add) do
		if type(Value) == "table" and rawget(Value, "Bullet Damage") then
			Handlers = Value
			break
		end
	end

	if not Handlers then
		warn("[Citadelle] hit notifications: could not find the network handlers")
		return
	end

	local Totals = {}

	-- the player a hit position belongs to, nothing for zombies and everything else
	local function Victim(Position)
		local Closest, Best = nil, MaxDistance

		for _, Player in Players:GetPlayers() do
			local Root = Player ~= LocalPlayer and Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")

			if Root then
				local Distance = (Root.Position - Position).Magnitude

				if Distance < Best then
					Closest, Best = Player, Distance
				end
			end
		end

		-- a zombie nearer to it than any player is what was hit
		local Zombies = Closest and workspace:FindFirstChild("Zombies")
		for _, Model in if Zombies then Zombies:GetChildren() else {} do
			local Root = Model:FindFirstChild("HumanoidRootPart")
			if Root and (Root.Position - Position).Magnitude < Best then
				return nil
			end
		end

		return Closest
	end

	-- the most health a character can have, from your own character
	local function MaxHealth()
		local Current = Game.Classes.Players.get()
		local Health = Current and Current.Character and Current.Character.Health
		return Health and Health.Max or DefaultMax
	end

	-- the damage you have done to Player lately, started again after a quiet spell (they have likely healed) or
	-- once they have a new character (they died and spawned again)
	local function Recent(Player)
		local Total = Totals[Player]
		if Total and (os.clock() - Total.Time > ForgetAfter or Total.Character ~= Player.Character) then
			Totals[Player] = nil
			return nil
		end
		return Total
	end

	-- Estimated health of another player, as a share of full, for the ESP. The server only sends health for your own
	-- squad, so this is the maximum minus what your bullets did: other people's damage, bleeding and healing are not seen.
	Game.EstimateHealth = function(Player)
		local Total = Recent(Player)
		return math.clamp(1 - (if Total then Total.Damage else 0) / MaxHealth(), 0, 1)
	end

	local function Report(Position, Damage)
		if type(Damage) ~= "number" or Damage <= 0 then
			return
		end

		local Player = Victim(Position)
		if not Player then
			return
		end

		-- counted whether or not notifications are on, the ESP health bar reads it too
		local Total = Recent(Player)
		if not Total then
			Total = { Damage = 0, Time = os.clock(), Character = Player.Character }
			Totals[Player] = Total
		end

		Total.Damage += Damage
		Total.Time = os.clock()

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		local Theirs = Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
		local Distance = Mine and Theirs and (Mine.Position - Theirs.Position).Magnitude or 0

		Game.ShotLog(Player.Name, Damage, Distance)

		if not States["Combat/Visuals/HitNotify"].Value then
			return
		end

		Base.Notify({
			Text = string.format(
				"Hit %s for %d  |  %d left  |  %d studs",
				Player.Name,
				math.round(Damage),
				math.max(math.round(MaxHealth() - Total.Damage), 0),
				math.round(Distance)
			),
			Icon = "target",
		})
	end

	--// Shot log
	-- The last hits and rejected shots, in the panel the Aim tab makes (Window:Feed)
	local HitColor = Color3.fromRGB(140, 230, 140)
	local RejectColor = Color3.fromRGB(240, 120, 110)

	local function Log(Tag, Color, Text, Distance)
		if Base.ShotFeed and States["Combat/Visuals/ShotLog"].Value then
			Base.ShotFeed:Add({ Tag = Tag, Color = Color, Text = Text, Detail = `{math.round(Distance)} st` })
		end
	end

	Game.ShotLog = function(Name, Damage, Distance)
		Log("HIT", HitColor, `{Name}  {math.round(Damage)} dmg`, Distance)
	end

	--// Rejected shots
	-- Every impact the game reports is sent to the server, which works out whether it was a real hit and, if it was,
	-- answers with "Bullet Damage" for the shooter. A rejection has no message of its own: the answer just never comes.
	-- So each impact on a player is kept here until a damage answer lands near it, and one that is still unanswered after
	-- the ping and a second or so is reported as rejected. It cannot tell a rejected hit from one that did no damage (a
	-- squad mate, someone already down), so those two read the same.
	local Pending = {}
	local Rejected = {} -- Player = { Count, Distance }
	local NextRejectNotice = {}
	local AnswerReach = 15 -- the damage answer is sent for where the hit landed; this far from the shot still counts
	local PlayerReach = 7 -- an impact this close to a player's body was a shot at them
	local NoticeEvery = 2 -- seconds between notices about the same player, the count in them adds up meanwhile

	Game.ShotSent = function(Position)
		if typeof(Position) ~= "Vector3" or not (States["Combat/Visuals/RejectNotify"].Value or States["Combat/Visuals/ShotLog"].Value) then
			return
		end

		local Target, Best = nil, PlayerReach

		for _, Player in Players:GetPlayers() do
			local Root = Player ~= LocalPlayer and Player.Character and Player.Character:FindFirstChild("HumanoidRootPart")
			local Distance = Root and (Root.Position - Position).Magnitude

			if Distance and Distance < Best then
				Target, Best = Player, Distance
			end
		end

		if not Target then
			return
		end

		local Squad = false
		pcall(function()
			Squad = Game.Interface.PlayerList:IsSquadCharacter(Target.Character)
		end)

		if Squad then
			return
		end

		local Mine = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		table.insert(Pending, {
			Time = os.clock(),
			Position = Position,
			Player = Target,
			Distance = Mine and (Mine.Position - Position).Magnitude or 0,
		})

		if #Pending > 60 then
			table.remove(Pending, 1)
		end
	end

	-- a damage answer: the shot it belongs to is the nearest unanswered one
	local function Answered(Position)
		local Nearest, Best = nil, AnswerReach

		for Index, Entry in Pending do
			local Distance = (Entry.Position - Position).Magnitude

			if Distance < Best then
				Nearest, Best = Index, Distance
			end
		end

		if Nearest then
			table.remove(Pending, Nearest)
		end
	end

	Tracker.NewThread(function()
		while true do
			task.wait(0.25)

			local Ok, Ping = pcall(function()
				return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
			end)
			local Wait = 1 + (Ok and Ping or 100) * 2 / 1000
			local Now = os.clock()

			for Index = #Pending, 1, -1 do
				local Entry = Pending[Index]

				if Now - Entry.Time > Wait then
					table.remove(Pending, Index)

					local Total = Rejected[Entry.Player]
					if not Total then
						Total = { Count = 0, Distance = 0 }
						Rejected[Entry.Player] = Total
					end

					Total.Count += 1
					Total.Distance = Entry.Distance
					Log("REJECT", RejectColor, Entry.Player.Name, Entry.Distance)
				end
			end

			for Player, Total in Rejected do
				if not Player.Parent then
					Rejected[Player] = nil
				elseif Now >= (NextRejectNotice[Player] or 0) then
					NextRejectNotice[Player] = Now + NoticeEvery
					Rejected[Player] = nil

					if States["Combat/Visuals/RejectNotify"].Value then
						Base.Notify({
							Text = string.format(
								"Server rejected %s on %s  |  %d studs",
								if Total.Count > 1 then `{Total.Count} hits` else "your hit",
								Player.Name,
								math.round(Total.Distance)
							),
							Icon = "bullet",
						})
					end
				end
			end
		end
	end)

	local Original = Handlers["Bullet Damage"]

	local function Wrapped(Key, Position, Damage, Color)
		-- the game's own handler first, a failure here must never get in its way
		local Results = table.pack(Original(Key, Position, Damage, Color))
		if typeof(Position) == "Vector3" then
			pcall(Answered, Position)
		end
		pcall(Hurt, Position, Damage)
		pcall(Report, Position, Damage)

		return table.unpack(Results, 1, Results.n)
	end

	Handlers["Bullet Damage"] = Wrapped

	Tracker.Connection(Players.PlayerRemoving:Connect(function(Player)
		Totals[Player] = nil
		NextRejectNotice[Player] = nil
	end))

	Base.OnCleanup(function()
		Game.ShotSent = nil
		Game.ShotLog = nil
		Game.EstimateHealth = nil
		Game.HitSoundPreview = nil
		if Handlers["Bullet Damage"] == Wrapped then
			Handlers["Bullet Damage"] = Original
		end
	end)
end
