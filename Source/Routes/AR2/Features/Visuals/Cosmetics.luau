local RunService = game:GetService("RunService")
local Base = require("@core/Base")
local Game = require("@routes/AR2/Game")
local Skins = require("../../Skins")
local States = Base.Flags

local StepName = "Citadelle Cosmetics"

-- What hides hair, a face or a texture. As good as 1 to the eye, but not the 1 the game hides those with, so that the game
-- hiding one meanwhile can be told apart and is what is given back
local Unseen = 0.9995

-- the limbs, as the game names them (Libraries/Wardrobe.lua). The character object has no list of them: the animator
-- keeps one, but the model itself is all that is needed.
local LimbNames = {
	"Head", "LowerTorso", "UpperTorso", "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm",
	"LeftHand", "RightUpperLeg", "RightLowerLeg", "RightFoot", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
}

-- All of this is drawn on this client only.
-- The character (Classes/Characters.lua) is a model of R15 limbs, found by name in Character.Instance, with the hair in
-- a "Hair" folder, the clothes and gear in "Equipment" and the weapon in hand in "Equipped" (Abstracts/Animators/
-- Character.lua). The game recolors the skin with a plain Color on the limbs (Libraries/Wardrobe.lua SetSkinColor), so
-- the same is done here, and the game's own writes to a limb's Transparency (hiding a limb under a 3D clothing item)
-- are kept: anything it hides stays hidden.
-- The Steve costume is parts welded to the limbs, drawn over a body that is hidden. Its parts cannot collide, be hit by a ray
-- or be touched, and carry no mass, so nothing about how you move or what is hit changes. They live in the camera,
-- not in the character, so nothing in the character's own model is added to. First person fades them the way the game
-- fades the limb each is welded to.
return function(self)
	-- Part -> what it was before this touched it, for each thing being changed. Not weak tables: the script's handle of a
	-- part can be collected while the part lives on, and its original would be lost with it
	local Groups = {
		Body = {},
		Gun = {},
		Hidden = {},
		Outfit = {}, -- your real gear, out of the way of a character skin
	}

	-- the part's entry, and its transparency as it is now
	local function Entered(Group, Part)
		local Entry = Group[Part]
		local Current = Part.Transparency

		if not Entry then
			-- painted already: what it had before the paint is its own, not what the paint shows now
			local Painted = if Group == Groups.Outfit or Group == Groups.Hidden then Groups.Body[Part] else nil
			Entry = { Transparency = if Painted then Painted.Transparency else Current }

			-- what hides a part only ever changes its transparency. Saving its colour here would save the paint it may be
			-- wearing, and hand that back as its own
			if Group ~= Groups.Hidden and Group ~= Groups.Outfit and Part:IsA("BasePart") then
				Entry.Color, Entry.Material = Part.Color, Part.Material
			end

			Group[Part] = Entry
			Entry.Gone = Part.Destroying:Connect(function()
				Group[Part] = nil
				if Entry.Mesh then
					Skins.Bared[Entry.Mesh] = nil
				end
			end)
		elseif Current ~= Entry.Wrote then
			-- not what was written last: the game changed it (hiding a limb, a magazine). That is the value to give back
			Entry.Transparency = Current
		end

		return Entry, Current
	end

	-- the texture taken off a SpecialMesh, back on it
	local function Retexture(Entry)
		local Mesh = Entry.Mesh
		if Mesh and Skins.Bared[Mesh] then
			Mesh.TextureId = Skins.Bared[Mesh]
			Skins.Bared[Mesh] = nil
		end
		Entry.Mesh = nil
	end

	local function GiveBack(Group, Part, Entry)
		Group[Part] = nil
		Entry.Gone:Disconnect()
		Retexture(Entry)

		if Part.Parent then
			pcall(function()
				-- anything else on it than what was written here is newer, and the game's own
				if Entry.Shown or Part.Transparency == Entry.Wrote then
					Part.Transparency = Entry.Transparency
				end

				if Entry.Color then
					Part.Color, Part.Material = Entry.Color, Entry.Material
				end

				if Entry.TextureID then
					Part.TextureID = Entry.TextureID
				end

				if Entry.Removed then
					for _, Appearance in Entry.Removed do
						Appearance.Parent = Part
					end
				end
			end)
		end
	end

	local function Restore(Group)
		for Part, Entry in Group do
			GiveBack(Group, Part, Entry)
		end
	end

	local function Paint(Group, Part, Color, Material, Transparency, Plain)
		-- gone meanwhile, or out of sight under a character skin
		local Covered = Groups.Outfit[Part]
		if (not Group[Part] and not Part.Parent) or (Covered and not Covered.Shown) then
			return
		end

		local Entry, Current = Entered(Group, Part)

		-- hidden by the game, and so left hidden
		if Entry.Transparency >= 0.99 then
			Entry.Wrote = nil
			return
		end

		if Part.Color ~= Color then
			Part.Color = Color
		end

		if Part.Material ~= Material then
			Part.Material = Material
		end

		local Wanted = math.max(Entry.Transparency, Transparency)
		-- read back, not Wanted: the property holds less precision than a Lua number (0.35 comes back as 0.3499999...), and
		-- comparing with what was asked for would take our own value for the game's and give it back as the original
		if Current ~= Entry.Wrote or Wanted ~= Entry.Asked then
			Part.Transparency = Wanted
			Entry.Wrote, Entry.Asked = Part.Transparency, Wanted
		end

		-- textures come back when Plain is turned off while the paint stays on
		if not Plain and Entry.Plain then
			Entry.Plain = nil
			pcall(function()
				if Entry.TextureID then
					Part.TextureID = Entry.TextureID
				end

				for _, Appearance in Entry.Removed or {} do
					Appearance.Parent = Part
				end

				Retexture(Entry)
			end)
			Entry.TextureID, Entry.Removed = nil, nil
		end

		if Plain and not Entry.Plain and not Part:IsA("MeshPart") then
			-- the older parts are drawn by a SpecialMesh, which has a texture of its own
			Entry.Plain, Entry.Mesh = true, Part:FindFirstChildOfClass("SpecialMesh")
		elseif Plain and not Entry.Plain then
			Entry.Plain, Entry.Removed = true, {}

			if Part.TextureID ~= "" then
				Entry.TextureID = Part.TextureID
				pcall(function()
					Part.TextureID = ""
				end)
			end

			for _, Child in Part:GetChildren() do
				if Child:IsA("SurfaceAppearance") then
					table.insert(Entry.Removed, Child)
					Child.Parent = nil
				end
			end
		end

		-- looked at every frame: a skin put on meanwhile writes its own texture, which is then the one to give back
		local Mesh = Entry.Mesh
		if Mesh and Mesh.TextureId ~= "" then
			-- where the game keeps the first one (Libraries/GunBuilder.lua), or a skin put on now would note an empty one
			if not Mesh:GetAttribute("OriginalTextureId") then
				Mesh:SetAttribute("OriginalTextureId", Mesh.TextureId)
			end

			Skins.Bared[Mesh] = Mesh.TextureId
			Mesh.TextureId = ""
		end
	end

	-- A texture lying on a weapon's part, which is what a skin is made of. How see-through it is, is its own: the part
	-- under it does not change that
	local function PaintTexture(Texture, Transparency, Plain)
		local Known = Groups.Gun[Texture]
		if not Known and not Texture.Parent then
			return
		end

		local Before = Known and Known.Wrote
		local Entry, Current = Entered(Groups.Gun, Texture)

		-- a skin's textures are made as see-through as the part is at that moment, which can be the paint's doing
		if Current ~= Before then
			local Under = Groups.Gun[Texture.Parent]
			if Under and Current == Under.Wrote then
				Entry.Transparency = Under.Transparency
			end
		end

		if Entry.Transparency >= 0.99 then
			Entry.Wrote = nil
			return
		end

		local Wanted = if Plain then Unseen else math.max(Entry.Transparency, Transparency)
		if Current ~= Entry.Wrote or Wanted ~= Entry.Asked then
			Texture.Transparency = Wanted
			Entry.Wrote, Entry.Asked = Texture.Transparency, Wanted
		end
	end

	local function Hide(Part, Group, Value)
		local Entry, Current = Entered(Group or Groups.Hidden, Part)

		if Current ~= Entry.Wrote then
			Part.Transparency = Value or 1
			Entry.Wrote = Part.Transparency
		end
	end

	-- the parts and decals under a folder of the character, and of those the parts and the textures
	local Lists = {}

	local function Forget(Name)
		local List = Lists[Name]
		if List and List.Added then
			List.Added:Disconnect()
			List.Removing:Disconnect()
		end
		Lists[Name] = nil
	end

	-- A list is only made again when something was added or removed under its folder, on the frame it happens: a gun that was
	-- just taken out is painted as it appears. It is a new table each time, so that a change can be told by it.
	local function Listed(Name, Folder)
		local List = Lists[Name]

		if not List or List.Folder ~= Folder or List.Dirty then
			Forget(Name)

			List = { Folder = Folder, Items = {}, Parts = {}, Textures = {}, Dirty = false }
			Lists[Name] = List

			if Folder then
				local function Changed(Item)
					if Item:IsA("BasePart") or Item:IsA("Decal") then
						List.Dirty = true
					end
				end

				for _, Item in Folder:GetDescendants() do
					if Item:IsA("BasePart") then
						table.insert(List.Items, Item)
						table.insert(List.Parts, Item)
					elseif Item:IsA("Decal") then
						table.insert(List.Items, Item)
						if Item:IsA("Texture") then
							table.insert(List.Textures, Item)
						end
					end
				end

				List.Added = Folder.DescendantAdded:Connect(Changed)
				List.Removing = Folder.DescendantRemoving:Connect(Changed)
			end
		end

		return List.Items, List.Parts, List.Textures
	end

	--// Costume
	local Costume = nil -- { For, Folder, Parts = { { Part, Mirror } } }
	local Failed, FailedSign = nil, nil -- the model and settings a costume could not be built for, so it is not tried again every frame

	local function DestroyCostume()
		if Costume then
			Costume.Folder:Destroy()
			Costume = nil
		end
	end

	--// The model
	-- A model someone else uploaded to Roblox, loaded by the client the way it loads any asset (GetObjects). Only the
	-- visible parts and what draws them (their meshes, textures, decals) are kept: every script, constraint and joint in
	-- what comes back is thrown away, and nothing of it is ever parented anywhere until it is a copy made here.
	-- It is fitted to your height. The parts are not welded to one place: a blocky character has a head, a body, arms and
	-- legs as separate parts and has to move when you do, so each part follows the limb of yours it is closest to, in the
	-- pose it is standing in.
	local Asset = 10596556692
	local HeadTurn = 180 -- its head faces the wrong way and it has no face decal to tell that by
	local Templates = {} -- asset id -> { Model, Frame, Size, Count }, or false when it would not load
	local Loading = {}
	local MaxParts = 400

	local function Fetch(Id)
		if Loading[Id] then
			return
		end

		Loading[Id] = true

		task.spawn(function()
			local Ok, Objects = pcall(function()
				return game:GetObjects("rbxassetid://" .. Id)
			end)

			if not Ok or type(Objects) ~= "table" then
				Ok, Objects = pcall(function()
					return { game:GetService("InsertService"):LoadAsset(Id) }
				end)
			end

			local Template = Instance.new("Model")
			local Count = 0

			if Ok and type(Objects) == "table" then
				for _, Object in Objects do
					for _, Item in Object:GetDescendants() do
						if Item:IsA("LuaSourceContainer") then
							Item:Destroy()
						end
					end

					local Items = Object:GetDescendants()
					table.insert(Items, Object)

					for _, Item in Items do
						-- what is seen: not a root part or anything made invisible, and not too many of them
						if Item:IsA("BasePart") and Item.Name ~= "HumanoidRootPart" and Item.Transparency < 0.99 and Count < MaxParts then
							local Clone = Item:Clone()
							Clone:ClearAllChildren()

							for _, Child in Item:GetChildren() do
								if Child:IsA("SpecialMesh") or Child:IsA("SurfaceAppearance") or Child:IsA("Texture") or Child:IsA("Decal") then
									Child:Clone().Parent = Clone
								end
							end

							Clone.Parent = Template
							Count += 1
						end
					end

					pcall(function() Object:Destroy() end)
				end
			end

			if Count == 0 then
				Templates[Id] = false
				warn(`[Citadelle] costume: asset {Id} gave no parts`)
				Template:Destroy()
			else
				local Frame, Size = Template:GetBoundingBox()

				-- which way the head looks: the way its face decal points, found in the frame it will be placed in. Only the
				-- head is turned to face the same way as the body (the body is left as the model has it). One that has no
				-- face decal (a face painted into a texture) cannot be told: Mesh Turn is for that.
				local Facing = nil
				local FacePart = nil
				local Best = 0

				for _, Part in Template:GetChildren() do
					for _, Child in Part:GetChildren() do
						if Child:IsA("Decal") then
							local Name = string.lower(Child.Name)
							local Weight = if Name == "face" then 3 elseif string.lower(Part.Name) == "head" and Child.Face == Enum.NormalId.Front then 2 else 0

							if Weight > Best then
								local Direction = Frame:VectorToObjectSpace(Part.CFrame:VectorToWorldSpace(Vector3.FromNormalId(Child.Face)))
								Direction = Vector3.new(Direction.X, 0, Direction.Z)

								if Direction.Magnitude > 0.5 then
									Best, Facing, FacePart = Weight, Direction.Unit, Part
								end
							end
						end
					end
				end

				-- with no face decal the head is the highest part, and Head Turn (and the turn known for this asset) is all there is
				if not FacePart then
					local Highest = -math.huge

					for _, Part in Template:GetChildren() do
						local Y = Frame:ToObjectSpace(Part.CFrame).Position.Y

						if Part:IsA("BasePart") and Y > Highest then
							Highest, FacePart = Y, Part
						end
					end
				end

				if FacePart then
					FacePart:SetAttribute("CitadelleFace", true)
				end

				Templates[Id] = { Model = Template, Frame = Frame, Size = Size, Count = Count, Id = Id, Facing = Facing }
			end
		end)
	end

	-- the limbs of yours that follow a part: arms and legs follow themselves in first person, the rest follows the head
	local Following = {
		LeftUpperArm = true, LeftLowerArm = true, LeftHand = true, RightUpperArm = true, RightLowerArm = true, RightHand = true,
		LeftUpperLeg = true, LeftLowerLeg = true, LeftFoot = true, RightUpperLeg = true, RightLowerLeg = true, RightFoot = true,
	}

	local function BuildSteve(Model, Body)
		local Template = Templates[Asset]

		if Template == nil then
			Fetch(Asset)
			return nil, "loading", true
		elseif not Template then
			return nil, "the model would not load"
		end

		for _, Limb in { "UpperTorso", "LowerTorso", "Head", "LeftFoot", "RightFoot" } do
			if not Body[Limb] then
				return nil, "the character has no " .. Limb
			end
		end

		local Torso, Lower, Head = Body.UpperTorso, Body.LowerTorso, Body.Head
		local Folder = Instance.new("Folder")
		Folder.Name = "Citadelle Costume"
		local Made = { For = Model, Folder = Folder, Parts = {} }

		local function Local(Point)
			return Torso.CFrame:PointToObjectSpace(Point)
		end

		-- fitted from the soles to the top of the head
		local Soles = math.huge
		for _, Foot in { Body.LeftFoot, Body.RightFoot } do
			Soles = math.min(Soles, Local(Foot.Position - Foot.CFrame.UpVector * (Foot.Size.Y / 2)).Y)
		end

		local Top = Local(Head.Position + Head.CFrame.UpVector * (Head.Size.Y / 2)).Y
		local Fit = (Top - Soles) * States["Cosmetics/Steve/Size"].Value / math.max(Template.Size.Y, 0.01)
		local Centre = CFrame.new(Local(Lower.Position).X, (Top + Soles) / 2 + States["Cosmetics/Steve/Height"].Value, Local(Lower.Position).Z)

		local Copy = Template.Model:Clone()

		-- the head turned about itself so the face looks forward (-Z). The parts inside it (a hat layer) turn with it.
		local Turn, Pivot, Pivoted, PivotHalf = CFrame.identity, nil, nil, nil
		if Template.Facing then
			Turn = CFrame.lookAt(Vector3.zero, Template.Facing):Inverse().Rotation
		end

		Turn *= CFrame.Angles(0, math.rad(if Template.Facing then 0 else HeadTurn), 0)

		for _, Part in Copy:GetChildren() do
			if Part:IsA("BasePart") and Part:GetAttribute("CitadelleFace") then
				Pivoted, Pivot, PivotHalf = Part, Template.Frame:ToObjectSpace(Part.CFrame), Part.Size / 2 * 1.2
			end
		end

		local function InHead(Part)
			if not Pivoted then
				return false
			end

			if Part == Pivoted then
				return true
			end

			local At = Pivot:PointToObjectSpace(Template.Frame:ToObjectSpace(Part.CFrame).Position)
			return math.abs(At.X) <= PivotHalf.X and math.abs(At.Y) <= PivotHalf.Y and math.abs(At.Z) <= PivotHalf.Z
		end

		local Hosts = {}
		for Limb, Part in Body do
			table.insert(Hosts, { Name = Limb, Part = Part, Half = Part.Size / 2 })
		end

		for _, Part in Copy:GetChildren() do
			if Part:IsA("BasePart") then
				local Relative = Template.Frame:ToObjectSpace(Part.CFrame)

				Part.Anchored, Part.CanCollide, Part.CanQuery, Part.CanTouch = false, false, false, false
				Part.Massless, Part.CastShadow = true, false

				if InHead(Part) then
					local Spun = Turn * (Relative.Position - Pivot.Position)
					Relative = CFrame.new(Pivot.Position + Spun) * (Turn * Relative.Rotation)
				end

				Part.Size = Part.Size * Fit
				Part.CFrame = Torso.CFrame * Centre * (CFrame.new(Relative.Position * Fit) * Relative.Rotation)

				-- a mesh drawn by a SpecialMesh is sized by its own scale, not by the part's
				for _, Child in Part:GetChildren() do
					if Child:IsA("SpecialMesh") and Child.MeshType == Enum.MeshType.FileMesh then
						Child.Scale *= Fit
						Child.Offset *= Fit
					end
				end

				-- the limb of yours closest to it: inside a limb is nearest, or else the shortest way to its box
				local Host, Best = Torso, math.huge
				local HostName = "UpperTorso"

				for _, Candidate in Hosts do
					local At = Candidate.Part.CFrame:PointToObjectSpace(Part.Position)
					local Out = Vector3.new(math.max(math.abs(At.X) - Candidate.Half.X, 0), math.max(math.abs(At.Y) - Candidate.Half.Y, 0), math.max(math.abs(At.Z) - Candidate.Half.Z, 0))
					local Distance = Out.Magnitude * 1000 + At.Magnitude

					if Distance < Best then
						Host, Best, HostName = Candidate.Part, Distance, Candidate.Name
					end
				end

				Part.Parent = Folder

				local Weld = Instance.new("WeldConstraint")
				Weld.Part0, Weld.Part1 = Host, Part
				Weld.Parent = Part

				table.insert(Made.Parts, { Part = Part, Mirror = if Following[HostName] then Host else Head })
			end
		end

		Copy:Destroy()
		return Made
	end

	-- everything the costume replaces is hidden (limbs, face, hair, clothes, gear), and what is put back is put back
	local function HideReal(Model, Limbs)
		for Name, Part in Limbs do
			Hide(Part)

			local Face = Name == "Head" and Part:FindFirstChild("Face")
			if Face then
				Hide(Face, nil, Unseen)
			end
		end

		for _, Item in Listed("Hair", Model:FindFirstChild("Hair")) do
			Hide(Item, nil, Unseen)
		end

		for _, Item in Listed("Equipment", Model:FindFirstChild("Equipment")) do
			Hide(Item)
		end
	end

	--// Character skins (Skins.luau: what you chose)
	-- The item's model is welded to your limbs the way the game dresses a character (Libraries/Wardrobe.lua), but it
	-- lives in the camera like the costume: nothing is added to the character, and nothing about it can collide or be hit.
	-- What you really wear in that slot is made see-through while it is on.
	-- { For, Choices, Folder, Parts = { { Part, Mirror } }, Slots, and what it hides: Limbs, Hat, Hair, Face, Hides }
	local Outfit = nil

	-- whether something worn in this slot is taken over by a character skin. The two accessory slots are "Accessory1" and
	-- "Accessory2"
	local function Replaced(Slot)
		return type(Slot) == "string" and Outfit.Slots[(string.gsub(Slot, "%d+$", ""))] == true
	end

	-- What clothes hide of the body under them, by the game's own rules (Libraries/Wardrobe.lua, resolveLimbHiding and
	-- resolveAttributes). For what you really wear, or (Skinned) for what is seen: the same with the character skins in
	-- the place of the gear they replace.
	local function Hiding(Skinned)
		local Model = Outfit.For
		local Limbs = if Skinned then table.clone(Outfit.Limbs) else {}
		local Hat, Hair, Face = Skinned and Outfit.Hat, Skinned and Outfit.Hair, Skinned and Outfit.Face
		local Equipment, Bin = Model:FindFirstChild("Equipment"), Model:FindFirstChild("Hair")

		for _, Item in if Equipment then Equipment:GetChildren() else {} do
			local Slot = Item:GetAttribute("EquipSlot")
			if Skinned and Replaced(Slot) then
				continue
			end

			if Item:IsA("Model") then
				-- 3D clothing is a model per limb
				for _, Piece in if string.find(Item.Name, "3D Clothing", 1, true) then Item:GetChildren() else { Item } do
					if Piece:GetAttribute("HidesLimb") and Piece.PrimaryPart then
						Limbs[Piece.PrimaryPart.Name] = true
					end
				end
			end

			local Rule = Outfit.Hides[Item:GetAttribute("ItemName") or Item.Name]
			Hat = Hat or Slot == "Hat"
			Hair = Hair or (Rule and Rule.Hair)
			Face = Face or (Rule and Rule.Face)
		end

		-- some hair is made to show under a hat, unless the item says otherwise
		local Under = Hat and Bin and Bin:GetAttribute("VisibleUnderHats")
		return { Limbs = Limbs, Hair = (Hair or (Hat and not Under)) == true, Face = Face == true }
	end

	-- Shown by this though the game hides it. What to give back is worked out again: the game showing it meanwhile writes
	-- the same 0 as this, so it cannot be told from the part. The game hides limbs with 0.999 and the rest with 1.
	local function Unshow(Part, Entry, Real)
		local Limb = Part.Parent == Outfit.For
		local Hidden = if Limb then Real.Limbs[Part.Name] elseif Part:IsA("Decal") then Real.Face else Real.Hair
		Entry.Transparency = if not Hidden then 0 elseif Limb then 0.999 else 1

		-- the paint took the 0 for the part's own
		local Painted = Groups.Body[Part]
		if Painted then
			Painted.Transparency, Painted.Wrote = Entry.Transparency, Entry.Transparency
		end
	end

	-- What the character skins hide or show differently from what you really wear: part -> true (hidden) or false (shown).
	-- Only made again when your real gear or hair changes.
	local function Settle(Gear, Hair)
		local Model, Real, Seen = Outfit.For, Hiding(false), Hiding(true)
		local Before, Forced = Outfit.Forced, {}
		Outfit.Gear, Outfit.HairItems, Outfit.Forced, Outfit.Covered = Gear, Hair, Forced, {}

		for _, Set in { Real.Limbs, Seen.Limbs } do
			for Name in Set do
				local Limb = Model:FindFirstChild(Name)
				if Limb and Real.Limbs[Name] ~= Seen.Limbs[Name] then
					Forced[Limb] = Seen.Limbs[Name] == true
				end
			end
		end

		if Real.Hair ~= Seen.Hair then
			for _, Item in Hair do
				if Item:IsA("BasePart") then
					Forced[Item] = Seen.Hair
				end
			end
		end

		local Head = Real.Face ~= Seen.Face and Model:FindFirstChild("Head")
		local Face = Head and Head:FindFirstChild("Face")
		if Face then
			Forced[Face] = Seen.Face
		end

		for Part, Hidden in Before do
			local Entry = Groups.Outfit[Part]
			if Entry and Forced[Part] ~= Hidden then
				if Entry.Shown then
					Unshow(Part, Entry, Real)
				end
				GiveBack(Groups.Outfit, Part, Entry)
			end
		end

		-- your real gear in the slots that are taken over
		local Equipment = Model:FindFirstChild("Equipment")
		for _, Part in Gear do
			local Item = Part
			while Item.Parent and Item.Parent ~= Equipment do
				Item = Item.Parent
			end

			if Replaced(Item:GetAttribute("EquipSlot")) then
				table.insert(Outfit.Covered, Part)
			end
		end
	end

	-- 0 is written over what the game hides it with, but not over what the body paint makes of it
	local function Show(Part)
		local Entry, Current = Entered(Groups.Outfit, Part)
		local Painted = Groups.Body[Part]

		Entry.Shown = true
		if Current ~= Entry.Wrote and not (Painted and Current == Painted.Wrote) then
			Part.Transparency = 0
			Entry.Wrote = 0
		end
	end

	local function Undress()
		if Outfit then
			local Real = Hiding(false)
			for Part, Entry in Groups.Outfit do
				if Entry.Shown then
					Unshow(Part, Entry, Real)
				end
			end

			Outfit.Folder:Destroy()
			Outfit = nil
		end
		Restore(Groups.Outfit)
	end

	-- one piece of a clothing or gear model, whose primary part is named after the limb it goes on
	local function Attach(Model, Piece, Made)
		local Primary = Piece.PrimaryPart
		local Limb = Primary and Model:FindFirstChild(Primary.Name)
		if not Limb then
			Piece:Destroy()
			return
		end

		if Piece:GetAttribute("HidesLimb") then
			Made.Limbs[Limb.Name] = true
		end

		local Parts = {}
		for _, Item in Piece:GetDescendants() do
			if Item:IsA("BasePart") then
				table.insert(Parts, { Part = Item, Offset = Primary.CFrame:ToObjectSpace(Item.CFrame) })
			end
		end
		-- the joints and scripts it came with go first, or they would pull at the welds
		for _, Item in Piece:GetDescendants() do
			if Item:IsA("JointInstance") or Item:IsA("WeldConstraint") or Item:IsA("Constraint") or Item:IsA("LuaSourceContainer") then
				Item:Destroy()
			end
		end

		-- as the game does: the primary part is only the point the rest hangs on
		Primary.Transparency = 1
		local Decal = Primary:FindFirstChildOfClass("Decal")
		if Decal then
			Decal:Destroy()
		end

		local Mirror = if Following[Limb.Name] then Limb else Model:FindFirstChild("Head") or Limb
		for _, Entry in Parts do
			local Part = Entry.Part
			Part.Anchored, Part.CanCollide, Part.CanQuery, Part.CanTouch, Part.Massless = false, false, false, false, true
			Part.CFrame = Limb.CFrame * Entry.Offset

			local Weld = Instance.new("Weld")
			Weld.Part0, Weld.Part1, Weld.C0 = Limb, Part, Entry.Offset
			Weld.Parent = Part

			table.insert(Made.Parts, { Part = Part, Mirror = Mirror })
		end
	end

	local function Dress(Model, Choices)
		local Wearables = Skins.Wearables()
		if not Wearables then
			return nil
		end

		local Folder = Instance.new("Folder")
		Folder.Name = "Citadelle Outfit"
		local Made = {
			For = Model, Choices = Choices, Folder = Folder, Parts = {}, Slots = {}, Limbs = {}, Forced = {},
			Hides = Wearables.Hides or {},
		}

		for Slot, Name in Choices do
			for _, Item in Wearables[Slot] or {} do
				if Item.Name ~= Name then
					continue
				end

				local Copy = Item.Template:Clone()
				Copy.Parent = Folder
				local Before = #Made.Parts
				for _, Piece in if Item.Clothing then Copy:GetChildren() else { Copy } do
					if Piece:IsA("Model") then
						Attach(Model, Piece, Made)
					end
				end
				if #Made.Parts > Before then
					local Rule = Made.Hides[Item.Model]
					Made.Slots[Slot] = true
					Made.Hat = Made.Hat or Slot == "Hat"
					Made.Hair = Made.Hair or (Rule and Rule.Hair)
					Made.Face = Made.Face or (Rule and Rule.Face)
				end
				break
			end
		end

		Folder.Parent = workspace.CurrentCamera
		return Made
	end

	local function DressStep(Model, Costumed)
		local Choices = Skins.Outfit()
		if Costumed or not next(Choices) then
			if Outfit or next(Groups.Outfit) then
				Undress()
			end
			return
		end

		-- choosing makes a new table each time
		if not Outfit or Outfit.For ~= Model or Outfit.Choices ~= Choices or Outfit.Folder.Parent ~= workspace.CurrentCamera then
			Undress()
			Outfit = Dress(Model, Choices)
			if not Outfit then
				return
			end
		end

		local Gear, Hair = Listed("Equipment", Model:FindFirstChild("Equipment")), Listed("Hair", Model:FindFirstChild("Hair"))
		if Outfit.Gear ~= Gear or Outfit.HairItems ~= Hair then
			Settle(Gear, Hair)
		end

		for _, Part in Outfit.Covered do
			Hide(Part, Groups.Outfit)
		end
		for Part, Hidden in Outfit.Forced do
			if Hidden then
				Hide(Part, Groups.Outfit, Unseen)
			else
				Show(Part)
			end
		end

		-- first person fades the limbs, and what hangs on them goes with them
		for _, Entry in Outfit.Parts do
			local Fade = Entry.Mirror.LocalTransparencyModifier
			if Entry.Part.LocalTransparencyModifier ~= Fade then
				Entry.Part.LocalTransparencyModifier = Fade
			end
		end
	end

	local Limbs, Found, FoundAt, Missing = {}, nil, 0, false
	local PaintedFolders = { "Hair", "Equipment" } -- with the skin, when clothes are painted too
	local Told = false -- the notice that the model is loading, said once

	--// Every frame, after the game has written the character for it
	local function Step()
		local Wanted = States["Cosmetics/Steve"].Value
		local Body, Gun = States["Cosmetics/Body/Enabled"], States["Cosmetics/Gun/Enabled"]

		-- the common case: nothing is on, and nothing is left to put back
		if not (Wanted or Body.Value or Gun.Value or Costume or Outfit or next(Skins.Outfit()))
			and not (next(Groups.Body) or next(Groups.Gun) or next(Groups.Hidden) or next(Groups.Outfit)) then
			Failed = nil
			for Name in Lists do
				Forget(Name)
			end
			return
		end

		local Current = Game.Classes.Players.get()
		local Character = Current and Current.Character
		local Model = Character and not Character.Destroyed and Character.Instance
		local Now = os.clock()

		if not Model or not Model.Parent then
			DestroyCostume()
			Undress()
			return
		end

		-- the limbs of this model, found again when the model changes or one is still missing
		if Found ~= Model or (Now - FoundAt > 1 and Missing) then
			Found, FoundAt, Missing = Model, Now, false
			table.clear(Limbs)

			for _, Name in LimbNames do
				local Limb = Model:FindFirstChild(Name)

				if Limb and Limb:IsA("BasePart") then
					Limbs[Name] = Limb
				else
					Missing = true
				end
			end
		end

		--// Costume
		-- what it was built with, so that it is built again when the menu changes it
		local Signed = Wanted and string.format("%.2f|%.2f", States["Cosmetics/Steve/Size"].Value, States["Cosmetics/Steve/Height"].Value)

		if Wanted and not (Failed == Model and FailedSign == Signed) then
			if Costume and (Costume.For ~= Model or Costume.Sign ~= Signed) then
				DestroyCostume()
			end

			if not Costume then
				local Ok, Made, Reason, Pending = pcall(BuildSteve, Model, Limbs)

				if Ok and Made then
					Made.Folder.Parent = workspace.CurrentCamera
					Made.Sign = Signed
					Costume = Made
					Told = false
				elseif Ok and Pending then
					-- the model is still on its way
					if not Told then
						Told = true
						Base.Notify("Loading Steve...", "info")
					end
				else
					Failed, FailedSign = Model, Signed
					warn("[Citadelle] costume:", if Ok then Reason else Made)
					Base.Notify("Steve could not be built: " .. tostring(if Ok then Reason else Made), "info")
				end
			end
		else
			if not Wanted then
				Failed = nil
			end
			DestroyCostume()
		end

		if Costume then
			-- what the body paint changed is put back first, so it is not taken for how the limbs were
			if next(Groups.Body) then
				Restore(Groups.Body)
			end
			if Outfit then
				Undress()
			end

			if Costume.Folder.Parent ~= workspace.CurrentCamera then
				Costume.Folder.Parent = workspace.CurrentCamera
			end

			HideReal(Model, Limbs)

			-- fades like the limb it is welded to: first person hides the head and the body, not the arms. The body is
			-- also hidden whenever the camera is inside it, so it can never close the view in.
			local Head = Limbs.Head
			local Inside = (workspace.CurrentCamera.CFrame.Position - Head.Position).Magnitude < 3

			for _, Entry in Costume.Parts do
				local Fade = if Inside and Entry.Mirror == Head then 1 else Entry.Mirror.LocalTransparencyModifier

				if Entry.Part.LocalTransparencyModifier ~= Fade then
					Entry.Part.LocalTransparencyModifier = Fade
				end
			end
		elseif next(Groups.Hidden) then
			Restore(Groups.Hidden)
		end

		--// Character skins
		DressStep(Model, Costume ~= nil)

		--// Body
		if Body.Value and not Costume then
			local Color = Body.Color.Value

			if States["Cosmetics/Body/Rainbow"].Value then
				Color = Color3.fromHSV((Now * 0.25) % 1, 0.8, 1)
			end

			local Material = Enum.Material[States["Cosmetics/Body/Material"].Value] or Enum.Material.SmoothPlastic
			local Transparency = States["Cosmetics/Body/Transparency"].Value

			for _, Part in Limbs do
				Paint(Groups.Body, Part, Color, Material, Transparency, false)
			end

			if States["Cosmetics/Body/Clothes"].Value then
				for _, Name in PaintedFolders do
					local _, Parts = Listed(Name, Model:FindFirstChild(Name))
					for _, Part in Parts do
						Paint(Groups.Body, Part, Color, Material, Transparency, false)
					end
				end

				for _, Entry in if Outfit then Outfit.Parts else {} do
					Paint(Groups.Body, Entry.Part, Color, Material, Transparency, false)
				end
			end
		elseif next(Groups.Body) then
			Restore(Groups.Body)
		end

		--// Weapon
		if Gun.Value then
			local Color = Gun.Color.Value

			if States["Cosmetics/Gun/Rainbow"].Value then
				Color = Color3.fromHSV((Now * 0.25 + 0.5) % 1, 0.8, 1)
			end

			local Material = Enum.Material[States["Cosmetics/Gun/Material"].Value] or Enum.Material.Neon
			local Transparency = States["Cosmetics/Gun/Transparency"].Value
			local Plain = States["Cosmetics/Gun/Plain"].Value

			local _, Parts, Textures = Listed("Equipped", Model:FindFirstChild("Equipped"))
			for _, Part in Parts do
				Paint(Groups.Gun, Part, Color, Material, Transparency, Plain)
			end
			for _, Texture in Textures do
				PaintTexture(Texture, Transparency, Plain)
			end
		elseif next(Groups.Gun) then
			Restore(Groups.Gun)
		end
	end

	-- after the game's last write of the frame, so what it wrote is what is changed
	-- an error is told once, with where it happened, not left to repeat every frame
	local ToldError = nil

	RunService:BindToRenderStep(StepName, Enum.RenderPriority.Last.Value + 2, function()
		local Ok, Error = xpcall(Step, debug.traceback)

		if not Ok and Error ~= ToldError then
			ToldError = Error
			warn("[Citadelle] cosmetics:", Error)
		end
	end)

	Base.OnCleanup(function()
		pcall(RunService.UnbindFromRenderStep, RunService, StepName)

		for Name in Lists do
			Forget(Name)
		end
		DestroyCostume()
		Undress()

		for _, Group in Groups do
			Restore(Group)
		end
	end)
end
