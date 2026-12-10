--@ works out how fast things are moving by watching where they are every frame
--@ replicated characters are moved by setting their position, so their physics velocity can't be trusted
local Motion = {}

local Samples = setmetatable({}, { __mode = "k" })

local TeleportSpeed = 150 -- studs per second, anything faster is a teleport and not movement
local Smoothing = 0.08 -- seconds, how long it takes the measured speed to follow a change
local MaxAge = 0.25 -- seconds without an update before a sample is dropped

-- call once per frame for each thing that should be tracked
function Motion.Record(Key: Instance, Position: Vector3)
	local Now = os.clock()
	local Sample = Samples[Key]

	if not Sample then
		Samples[Key] = { Position = Position, Time = Now, Velocity = Vector3.zero }
		return
	end

	local Delta = Now - Sample.Time
	if Delta <= 0 then
		return
	end

	local Instant = (Position - Sample.Position) / Delta
	if Instant.Magnitude > TeleportSpeed then
		Instant = Vector3.zero
		Sample.Velocity = Vector3.zero
	end

	local Blend = 1 - math.exp(-Delta / Smoothing)
	Sample.Velocity = Sample.Velocity:Lerp(Instant, Blend)
	Sample.Position, Sample.Time = Position, Now
end

-- smoothed velocity in studs per second, zero when it is not being tracked
function Motion.GetVelocity(Key: Instance): Vector3
	local Sample = Samples[Key]
	if not Sample or os.clock() - Sample.Time > MaxAge then
		return Vector3.zero
	end

	return Sample.Velocity
end

return Motion
