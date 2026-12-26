--@ works out how fast things are moving by watching where they are every frame
--@ replicated characters are moved by setting their position, so their physics velocity can't be trusted
local Motion = {}

local Samples = setmetatable({}, { __mode = "k" })

local TeleportSpeed = 150 -- studs per second, anything faster is a teleport and not movement
local Window = 0.16 -- seconds of positions the speed is worked out from
local MaxSamples = 24
local MaxAge = 0.25 -- seconds without an update before a sample is dropped

-- call once per frame for each thing that should be tracked. Longer is a window to use in place of the usual one: a
-- shot that flies for seconds magnifies every bit of jitter in the speed, so far things are measured over more of it
--
-- The positions of the last Window seconds are kept and the speed is the slope of a straight line fitted through them
-- (least squares, against the time each was seen). A body that is only moved when the network delivers an update sits
-- still for some frames and then jumps, so the speed between two frames swings between zero and double the real one;
-- the fit over several updates does not, and it has no lag to add on top of the window itself.
function Motion.Record(Key: Instance, Position: Vector3, Longer: number?)
	local Span = Longer or Window
	local Most = if Longer then math.ceil(Longer * 240) else MaxSamples

	local Now = os.clock()
	local Track = Samples[Key]

	if not Track then
		Samples[Key] = { Points = { { Time = Now, Position = Position } }, Velocity = Vector3.zero, Time = Now }
		return
	end

	local Points = Track.Points
	local Last = Points[#Points]
	local Delta = Now - Last.Time

	if Delta <= 0 then
		return
	end

	-- a jump no body could run: what was measured before it says nothing about after it
	if (Position - Last.Position).Magnitude / Delta > TeleportSpeed then
		Track.Points = { { Time = Now, Position = Position } }
		Track.Velocity = Vector3.zero
		Track.Time = Now
		return
	end

	-- the point that dropped out last time is filled again: a new table for every body every frame is what costs here
	local Point = Track.Spare
	if Point then
		Track.Spare = nil
		Point.Time, Point.Position = Now, Position
	else
		Point = { Time = Now, Position = Position }
	end

	table.insert(Points, Point)

	while #Points > Most or (#Points > 2 and Now - Points[1].Time > Span) do
		Track.Spare = table.remove(Points, 1)
	end

	-- the line is fitted when the speed is asked for: every body is recorded every frame, but only targets are read
	Track.Velocity = nil
	Track.Time = Now
end

local function Fit(Points): Vector3
	local Count = #Points
	local MeanTime, MeanPosition = 0, Vector3.zero

	for _, Point in Points do
		MeanTime += Point.Time
		MeanPosition += Point.Position
	end

	MeanTime /= Count
	MeanPosition /= Count

	local Spread, Cross = 0, Vector3.zero

	for _, Point in Points do
		local Offset = Point.Time - MeanTime
		Spread += Offset * Offset
		Cross += (Point.Position - MeanPosition) * Offset
	end

	return if Spread > 1e-6 then Cross / Spread else Vector3.zero
end

-- velocity in studs per second, zero when it is not being tracked
function Motion.GetVelocity(Key: Instance): Vector3
	local Track = Samples[Key]
	if not Track or os.clock() - Track.Time > MaxAge then
		return Vector3.zero
	end

	if not Track.Velocity then
		Track.Velocity = Fit(Track.Points)
	end

	return Track.Velocity
end

return Motion
