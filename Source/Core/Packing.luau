-- Works out where everything should sit in a set of inventory grids, and the order to move it there so that no move
-- lands on something still in the way. It knows nothing of the game: cells are counted from 1.
--
-- A container: { Id, Width, Height }
-- An item: { Id, Name, Group, Width, Height, Rotated, CanTurn, Fixed, Container, X, Y }, sizes as it lies now.
-- A Fixed item is never moved, only worked around.
local Packing = {}

-- which item is where: Board[container id][cell number] = item id
local function NewBoard(Containers)
	local Board = {}
	for _, Container in Containers do
		Board[Container.Id] = {}
	end
	return Board
end

local function IsFree(Board, Container, X, Y, Width, Height, Self)
	if X < 1 or Y < 1 or X + Width - 1 > Container.Width or Y + Height - 1 > Container.Height then
		return false
	end

	local Cells = Board[Container.Id]
	for Row = Y, Y + Height - 1 do
		for Column = X, X + Width - 1 do
			local Held = Cells[(Row - 1) * Container.Width + Column]
			if Held and Held ~= Self then
				return false
			end
		end
	end

	return true
end

local function Fill(Board, Container, Spot, Value)
	local Cells = Board[Container.Id]
	for Row = Spot.Y, Spot.Y + Spot.Height - 1 do
		for Column = Spot.X, Spot.X + Spot.Width - 1 do
			Cells[(Row - 1) * Container.Width + Column] = Value
		end
	end
end

-- the ways an item can lie, the wider than tall one first so rows come out level
local function Turns(Item)
	local Current = { Width = Item.Width, Height = Item.Height, Rotated = Item.Rotated }
	if not Item.CanTurn or Item.Width == Item.Height then
		return { Current }
	end

	local Turned = { Width = Item.Height, Height = Item.Width, Rotated = not Item.Rotated }
	return if Current.Width > Current.Height then { Current, Turned } else { Turned, Current }
end

local function FindSpot(Board, Containers, Item, Allowed)
	local Ways = Turns(Item)

	for _, Container in Containers do
		for Y = 1, Container.Height do
			for X = 1, Container.Width do
				for _, Turn in Ways do
					if IsFree(Board, Container, X, Y, Turn.Width, Turn.Height, Item.Id) then
						local Spot = { Container = Container.Id, X = X, Y = Y, Width = Turn.Width, Height = Turn.Height, Rotated = Turn.Rotated }
						if not Allowed or Allowed(Spot) then
							return Spot, Container
						end
					end
				end
			end
		end
	end

	return nil
end

-- the biggest empty rectangle left anywhere, what decides how good a layout is
local function LargestFree(Board, Containers)
	local Best = 0

	for _, Container in Containers do
		local Cells = Board[Container.Id]
		-- how many empty cells run upward from each column, row by row
		local Heights = {}

		for Row = 1, Container.Height do
			for Column = 1, Container.Width do
				Heights[Column] = if Cells[(Row - 1) * Container.Width + Column] then 0 else (Heights[Column] or 0) + 1
			end

			for Left = 1, Container.Width do
				local Lowest = math.huge
				for Right = Left, Container.Width do
					Lowest = math.min(Lowest, Heights[Right])
					Best = math.max(Best, Lowest * (Right - Left + 1))
				end
			end
		end
	end

	return Best
end

local Keys = {
	function(Item)
		return Item.Width * Item.Height
	end,
	function(Item)
		return math.max(Item.Width, Item.Height) * 100 + math.min(Item.Width, Item.Height)
	end,
	function(Item)
		return math.min(Item.Width, Item.Height) * 100 + math.max(Item.Width, Item.Height)
	end,
}

-- one layout: every movable item placed, biggest first by Key, like things next to each other. Nil when one does not fit
local function Lay(Containers, Items, Key)
	local Board = NewBoard(Containers)
	local ById = {}
	for _, Container in Containers do
		ById[Container.Id] = Container
	end

	local Movable = {}
	for _, Item in Items do
		if Item.Fixed then
			Fill(Board, ById[Item.Container], Item, Item.Id)
		else
			table.insert(Movable, Item)
		end
	end

	table.sort(Movable, function(A, B)
		local First, Second = Key(A), Key(B)
		if First ~= Second then
			return First > Second
		end
		if A.Group ~= B.Group then
			return A.Group < B.Group
		end
		if A.Name ~= B.Name then
			return A.Name < B.Name
		end
		return A.Id < B.Id
	end)

	local Placed = {}
	for _, Item in Movable do
		local Spot, Container = FindSpot(Board, Containers, Item)
		if not Spot then
			return nil
		end

		Fill(Board, Container, Spot, Item.Id)
		Placed[Item.Id] = Spot
	end

	return Placed, LargestFree(Board, Containers)
end

local function Overlaps(A, B)
	return A.Container == B.Container
		and A.X < B.X + B.Width and B.X < A.X + A.Width
		and A.Y < B.Y + B.Height and B.Y < A.Y + A.Height
end

-- the moves that turn what is there into the layout, each into cells that are empty by then. Nil when items block each
-- other with nowhere to stand aside.
local function Order(Containers, Items, Layout)
	local Board = NewBoard(Containers)
	local ById = {}
	for _, Container in Containers do
		ById[Container.Id] = Container
	end

	local Now = {} -- item id -> where it is as the moves go
	local Pending = {}

	for _, Item in Items do
		local Spot = { Container = Item.Container, X = Item.X, Y = Item.Y, Width = Item.Width, Height = Item.Height, Rotated = Item.Rotated }
		Now[Item.Id] = Spot
		Fill(Board, ById[Spot.Container], Spot, Item.Id)

		local Want = Layout[Item.Id]
		if Want and not (Want.Container == Spot.Container and Want.X == Spot.X and Want.Y == Spot.Y and Want.Width == Spot.Width and Want.Height == Spot.Height) then
			table.insert(Pending, Item)
		end
	end

	local Moves = {}

	local function Move(Item, Spot)
		Fill(Board, ById[Now[Item.Id].Container], Now[Item.Id], nil)
		Fill(Board, ById[Spot.Container], Spot, Item.Id)
		Now[Item.Id] = Spot
		table.insert(Moves, { Id = Item.Id, Container = Spot.Container, X = Spot.X, Y = Spot.Y, Rotated = Spot.Rotated })
	end

	local Aside = 0

	while #Pending > 0 do
		local Moved = false

		for Index = #Pending, 1, -1 do
			local Item = Pending[Index]
			local Want = Layout[Item.Id]

			if IsFree(Board, ById[Want.Container], Want.X, Want.Y, Want.Width, Want.Height, Item.Id) then
				Move(Item, Want)
				table.remove(Pending, Index)
				Moved = true
			end
		end

		if Moved then
			continue
		end

		-- everything left is in something's way: one of them stands aside, where it blocks nothing if there is such a place
		Aside += 1
		if Aside > #Items then
			return nil
		end

		local Stepped = false

		for _, Clear in { true, false } do
			for _, Item in Pending do
				local Blocking = false
				for _, Other in Pending do
					if Other ~= Item and Overlaps(Now[Item.Id], Layout[Other.Id]) then
						Blocking = true
						break
					end
				end

				if not Blocking then
					continue
				end

				local Spot = FindSpot(Board, Containers, Item, function(Candidate)
					if Overlaps(Candidate, Now[Item.Id]) then
						return false
					end
					if Clear then
						for _, Other in Pending do
							if Other ~= Item and Overlaps(Candidate, Layout[Other.Id]) then
								return false
							end
						end
					end
					return true
				end)

				if Spot then
					Move(Item, Spot)
					Stepped = true
					break
				end
			end

			if Stepped then
				break
			end
		end

		if not Stepped then
			return nil
		end
	end

	return Moves
end

-- When everything cannot be laid out afresh (a nearly full inventory), each item on its own moves up into any earlier
-- gap it fits, biggest first, until nothing more does. Every such move is good by itself.
local function Compact(Containers, Items)
	local Board = NewBoard(Containers)
	local ById, Place = {}, {}
	for Index, Container in Containers do
		ById[Container.Id] = Container
		Place[Container.Id] = Index
	end

	local Copies = {}
	for _, Item in Items do
		local Copy = table.clone(Item)
		Fill(Board, ById[Copy.Container], Copy, Copy.Id)
		table.insert(Copies, Copy)
	end

	table.sort(Copies, function(A, B)
		local First, Second = A.Width * A.Height, B.Width * B.Height
		return if First ~= Second then First > Second else A.Id < B.Id
	end)

	local Moves = {}

	for _ = 1, 10 do
		local Moved = false

		for _, Item in Copies do
			if Item.Fixed then
				continue
			end

			local Spot = FindSpot(Board, Containers, Item)
			local Sooner = Spot
				and (
					Place[Spot.Container] < Place[Item.Container]
					or (Spot.Container == Item.Container and (Spot.Y < Item.Y or (Spot.Y == Item.Y and Spot.X < Item.X)))
				)

			if Sooner then
				Fill(Board, ById[Item.Container], Item, nil)
				Item.Container, Item.X, Item.Y = Spot.Container, Spot.X, Spot.Y
				Item.Width, Item.Height, Item.Rotated = Spot.Width, Spot.Height, Spot.Rotated
				Fill(Board, ById[Item.Container], Item, Item.Id)
				table.insert(Moves, { Id = Item.Id, Container = Item.Container, X = Item.X, Y = Item.Y, Rotated = Item.Rotated })
				Moved = true
			end
		end

		if not Moved then
			break
		end
	end

	return Moves
end

-- The moves for the best layout that can be reached. An empty list means it is already laid out that way. The second
-- value is true when the whole could not be rearranged and only gaps are being closed up.
function Packing.Plan(Containers, Items)
	-- the biggest grids first, so large things settle there and the small ones keep the small grids
	local Ordered = table.clone(Containers)
	table.sort(Ordered, function(A, B)
		local First, Second = A.Width * A.Height, B.Width * B.Height
		return if First ~= Second then First > Second else A.Id < B.Id
	end)
	local Reversed = {}
	for Index = #Ordered, 1, -1 do
		table.insert(Reversed, Ordered[Index])
	end

	local Layouts = {}
	for _, Grids in { Ordered, Reversed } do
		for _, Key in Keys do
			local Layout, Room = Lay(Grids, Items, Key)
			if Layout then
				table.insert(Layouts, { Layout = Layout, Room = Room, Rank = #Layouts })
			end
		end
	end

	table.sort(Layouts, function(A, B)
		return if A.Room ~= B.Room then A.Room > B.Room else A.Rank < B.Rank
	end)

	for _, Entry in Layouts do
		local Moves = Order(Ordered, Items, Entry.Layout)
		if Moves then
			return Moves
		end
	end

	return Compact(Ordered, Items), true
end

return Packing
