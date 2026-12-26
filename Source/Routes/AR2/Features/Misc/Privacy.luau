local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Base = require("@core/Base")
local Tracker = require("@core/Tracker")
local Game = require("@routes/AR2/Game")
local States = Base.Flags

local LocalPlayer = Players.LocalPlayer

local DefaultName = "Player"
local Hidden = "Hidden"

-- Changes what this client draws and nothing else: the server and every other player keep the real names.
-- Player.Name stays as it is, since the game looks characters and squads up by it.
return function()
	local Username = LocalPlayer.Name
	local DisplayName = LocalPlayer.DisplayName
	local Id = LocalPlayer.UserId

	-- every text and image being watched. Strong keys, dropped when the object is destroyed.
	local Texts = {}
	local Images = {}
	local Roots = {}
	-- the watched ones that hold something hidden right now, checked again before each frame is drawn
	local Named = {}

	-- everyone else seen this session, kept after they leave: kill lines still name them
	local Known = {}
	local Count = 0

	local Want = { Name = false, Avatar = false, Others = false, Faces = false, Server = false }
	local Fake = DefaultName
	local Tokens = {} -- username -> what is shown
	local Displays = {} -- { display name, what is shown }, for the ones that differ from the username
	local Server = {} -- { text, what is shown }
	-- the same with the names in all capitals and all small letters too, which this menu's Casing setting writes
	local MenuTokens = {}
	local MenuDisplays = {}
	local Generation = 0
	local Watched = {} -- the roots themselves, in the order they were taken
	local Stale = false

	-- a whole name only, so a short name is not cut out of the middle of another word
	local function Swap(Text, Real, With)
		-- most texts hold none of them (an ammo count), and this is asked on every change of every watched one
		if not string.find(Text, Real, 1, true) then
			return Text
		end

		local Pieces = {}
		local Kept = 1
		local From = 1

		while true do
			local Start, Stop = string.find(Text, Real, From, true)
			if not Start then
				break
			end

			if not string.find(string.sub(Text, Start - 1, Start - 1), "[%w_]") and not string.find(string.sub(Text, Stop + 1, Stop + 1), "[%w_]") then
				table.insert(Pieces, string.sub(Text, Kept, Start - 1))
				table.insert(Pieces, With)
				Kept = Stop + 1
			end

			From = Stop + 1
		end

		table.insert(Pieces, string.sub(Text, Kept))
		return table.concat(Pieces)
	end

	local function IsAlone(Text, Name)
		local Plain = string.match((string.gsub(Text, "<[^<>]*>", "")), "^%s*(.-)%s*$")
		return Plain == Name or Plain == "@" .. Name
	end

	-- Display names are often ordinary words. The game's interface never writes them, so they are left alone there; in
	-- this menu only where the text is plainly a name; in Roblox's own menus anywhere.
	local function Show(Text, Kind)
		for _, Entry in Server do
			Text = Swap(Text, Entry[1], Entry[2])
		end

		if Kind ~= "Game" then
			for _, Entry in if Kind == "Menu" then MenuDisplays else Displays do
				local Name = Entry[1]
				if string.find(Text, Name, 1, true) and (Kind == "Roblox" or IsAlone(Text, Name) or string.find(Text, Name .. " (@", 1, true)) then
					Text = Swap(Text, Name, Entry[2])
				end
			end
		end

		-- usernames are letters, digits and underscores, so each word is looked up once however many players there are
		return (string.gsub(Text, "[%w_]+", if Kind == "Menu" then MenuTokens else Tokens))
	end

	local function Gather()
		table.clear(Tokens)
		table.clear(Displays)

		local function Add(Name, Display, With)
			Tokens[Name] = With
			if Display ~= Name and Display ~= "" then
				table.insert(Displays, { Display, With })
			end
		end

		if Want.Others then
			for _, Entry in Known do
				Add(Entry.Name, Entry.DisplayName, Entry.Alias)
			end
		end

		if Want.Name then
			Add(Username, DisplayName, Fake)
		end

		table.sort(Displays, function(A, B)
			return #A[1] > #B[1]
		end)

		table.clear(MenuTokens)
		table.clear(MenuDisplays)
		for _, Case in { string.upper, string.lower } do
			for Name, With in Tokens do
				MenuTokens[Case(Name)] = Case(With)
			end
		end
		for Name, With in Tokens do
			MenuTokens[Name] = With
		end
		for _, Entry in Displays do
			table.insert(MenuDisplays, Entry)
			for _, Case in { string.upper, string.lower } do
				if Case(Entry[1]) ~= Entry[1] then
					table.insert(MenuDisplays, { Case(Entry[1]), Case(Entry[2]) })
				end
			end
		end
	end

	local function IsHiddenAvatar(Image)
		local Owner = tonumber(string.match(Image, "[Ii]d=(%d+)"))
		return Owner ~= nil and ((Want.Avatar and Owner == Id) or (Want.Faces and Known[Owner] ~= nil))
	end

	local function Watch(Store, Object, Property, Filter)
		if Store[Object] then
			return
		end

		local Entry = {}
		Store[Object] = Entry

		-- Again: work it out afresh even though nothing new was written here
		function Entry.Look(Again)
			local Value = Object[Property]
			if Value ~= Entry.Shown then
				Entry.Real = Value
			elseif not Again then
				return
			end

			-- noted before writing: the change signal then sees its own value and leaves it
			Entry.Shown = Filter(Entry.Real)
			Named[Entry] = if Entry.Shown ~= Entry.Real then true else nil
			if Value ~= Entry.Shown then
				Object[Property] = Entry.Shown
			end
		end

		-- the signal passes nothing, so Look takes it as it is
		Entry.Changed = Object:GetPropertyChangedSignal(Property):Connect(Entry.Look)
		Entry.Destroying = Object.Destroying:Connect(function()
			Entry.Changed:Disconnect()
			Entry.Destroying:Disconnect()
			Store[Object] = nil
			Named[Entry] = nil
		end)
		Entry.Look()
	end

	local function Reapply()
		Gather()

		for _, Store in { Texts, Images } do
			for _, Entry in Store do
				pcall(Entry.Look, true)
			end
		end
	end

	local function Release(Store, Property)
		for Object, Entry in Store do
			Entry.Changed:Disconnect()
			Entry.Destroying:Disconnect()
			Named[Entry] = nil
			pcall(function()
				if Object[Property] == Entry.Shown and Entry.Shown ~= Entry.Real then
					Object[Property] = Entry.Real
				end
			end)
		end
		table.clear(Store)
	end

	-- one filter for each kind of text and one for pictures, not one made for every object
	local Filters = {}
	for _, Kind in { "Menu", "Roblox", "Game" } do
		Filters[Kind] = function(Text)
			return Show(Text, Kind)
		end
	end

	local function FilterImage(Image)
		return if IsHiddenAvatar(Image) then "" else Image
	end

	local function Sort(Object, Root)
		-- read once: this runs for every object any interface gains, and none of these classes has a subclass
		local Class = Object.ClassName

		-- a box nobody can type in is a label that can be copied from: the home menu writes the server's name in one
		if Class == "TextLabel" or Class == "TextButton" or (Class == "TextBox" and not Object.TextEditable) then
			local Menu = Base.Window.Screen
			local Kind = if Menu and Object:IsDescendantOf(Menu) then "Menu" elseif Root == CoreGui then "Roblox" else "Game"

			Watch(Texts, Object, "Text", Filters[Kind])
		elseif (Want.Avatar or Want.Faces) and (Class == "ImageLabel" or Class == "ImageButton") then
			Watch(Images, Object, "Image", FilterImage)
		end
	end

	local function Consider(Object, Root)
		-- some of Roblox's own objects refuse to be read
		pcall(Sort, Object, Root)
	end

	-- the interface is thousands of objects: a slice a frame, so switching this on does not hitch
	local function Walk(Root, Current)
		for Index, Object in Root:GetDescendants() do
			if Index % 1500 == 0 then
				task.wait()
			end
			if Generation ~= Current then
				return
			end
			Consider(Object, Root)
		end
	end

	local function Stop()
		Generation += 1

		for _, Connection in Roots do
			Connection:Disconnect()
		end
		table.clear(Roots)
		table.clear(Watched)

		Release(Texts, "Text")
		Release(Images, "Image")
	end

	local function Start()
		local Current = Generation
		local Found = { CoreGui, LocalPlayer:FindFirstChildOfClass("PlayerGui") }

		-- the menu's own screen, where the executor keeps it outside CoreGui
		local Menu = Base.Window.Screen
		if Menu and not Menu:IsDescendantOf(CoreGui) then
			table.insert(Found, Menu)
		end

		Gather()

		for _, Root in Found do
			table.insert(Watched, Root)
			table.insert(Roots, Root.DescendantAdded:Connect(function(Object)
				Consider(Object, Root)
			end))
			Walk(Root, Current)
			if Generation ~= Current then
				return
			end
		end
	end

	-- The server's name, id and place, as the game's menu and debug text write them. The game's own code works the name
	-- out, on a thread of its own: a thread that has run it can lose the access the rest of this needs.
	local function ReadServer()
		task.spawn(function()
			local Ok, Error = pcall(function()
				local Names = Game.Libraries.ServerNames
				local Job = game.JobId
				local Found = {}

				if Job ~= "" then
					local Name = Names:ForJob(Job)
					table.insert(Found, { Job, Hidden })
					table.insert(Found, { Name, Hidden })
					table.insert(Found, { string.upper(Name), string.upper(Hidden) })
					table.insert(Found, { Names:ShortId(Job), Hidden })
				end

				local Place = ReplicatedStorage:FindFirstChild("Server Location")
				if Place then
					local Area = Place:GetAttribute("Area")
					local Text = if Area then `{Area} | {Place:GetAttribute("City") or "?"}, {Place:GetAttribute("State") or "?"}, {Place:GetAttribute("CountryCode") or "?"}` else Place.Value
					if type(Text) == "string" and Text ~= "" then
						table.insert(Found, { Text, Hidden })
					end
				end

				table.clear(Server)
				for _, Entry in Found do
					table.insert(Server, Entry)
				end
				Stale = true
			end)

			if not Ok then
				warn(`[Citadelle] hide server name: {Error}`)
			end
		end)
	end

	-- what was typed, without the marks that would break the game's rich text
	local function Cleaned(Text)
		local Name = string.match((string.gsub(Text, "[<>&]", "")), "^%s*(.-)%s*$")
		return if Name == "" then DefaultName else Name
	end

	local function Meet(Player)
		if Player == LocalPlayer or Known[Player.UserId] then
			return
		end

		Count += 1
		Known[Player.UserId] = { Name = Player.Name, DisplayName = Player.DisplayName, Alias = `{DefaultName} {Count}` }
	end

	for _, Player in Players:GetPlayers() do
		Meet(Player)
	end

	Tracker.Connection(Players.PlayerAdded:Connect(function(Player)
		Meet(Player)
		-- the game may have written their name before this heard of them
		if Want.Others then
			Reapply()
		end
	end))

	-- what this menu writes beside players and in its notices
	local PlainName = Game.ShownName
	Game.ShownName = function(Player, Display)
		if Player == LocalPlayer then
			if Want.Name then
				return Fake
			end
		elseif Want.Others then
			-- this can be asked about someone before PlayerAdded has told of them
			Meet(Player)
			return Known[Player.UserId].Alias
		end
		return PlainName(Player, Display)
	end

	-- a write whose change signal is late or never comes would be drawn as it is: look once more before the frame
	Tracker.Connection(RunService.PreRender:Connect(function()
		for Entry in Named do
			pcall(Entry.Look)
		end
	end))

	Base.OnCleanup(function()
		Game.ShownName = PlainName
		Stop()
	end)

	local Applied = ""

	Tracker.NewThread(function()
		while true do
			local Name = States["Misc/Privacy"].Value == true
			local Avatar = Name and States["Misc/Privacy/Avatar"].Value == true
			local Others = States["Misc/Privacy/Others"].Value == true
			local Faces = Others and States["Misc/Privacy/Faces"].Value == true
			local Place = States["Misc/Privacy/Server"].Value == true
			local Typed = Cleaned(tostring(States["Misc/Privacy/Name"].Value or ""))
			local Wanted = `{Name} {Avatar} {Others} {Faces} {Place} {Typed}`

			if Wanted ~= Applied then
				Applied = Wanted
				-- pictures are only watched while one of them is hidden, so these need another walk
				local MorePictures = (Avatar and not Want.Avatar) or (Faces and not Want.Faces)
				local MoreServer = Place and (not Want.Server or #Server == 0)
				Want.Name, Want.Avatar, Want.Others, Want.Faces, Want.Server = Name, Avatar, Others, Faces, Place
				Fake = Typed

				if not Place then
					table.clear(Server)
				elseif MoreServer then
					ReadServer()
				end

				local Ok, Error = pcall(function()
					if not (Name or Others or Place) then
						Stop()
					elseif #Roots == 0 then
						Start()
					else
						-- what is hidden stays hidden: it is worked out again, never put back first
						Reapply()
						if MorePictures then
							for _, Root in table.clone(Watched) do
								Walk(Root, Generation)
							end
						end
					end
				end)
				if not Ok then
					warn(`[Citadelle] hide names: {Error}`)
				end
			elseif Stale then
				Stale = false
				Reapply()
			end

			task.wait(0.2)
		end
	end)
end
