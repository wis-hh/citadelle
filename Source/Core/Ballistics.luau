--@ bullet flight maths, game agnostic
local Ballistics = {}

local Iterations = 16
local Epsilon = 1e-4

-- Aim direction that makes a bullet meet a moving target.
--
-- A bullet fired along Direction flies as  Origin + Direction * Speed * T + Gravity * T^2
-- (this is how the AR2 client steps its bullets, Gravity is the already scaled acceleration vector).
-- Lead(T) is how far the target has moved from Target after T seconds, for a target at constant speed that is
-- Velocity * T, but it can be any curve (a jump, a stop).
-- Setting both equal gives  Direction * Speed * T = (Target - Origin) + Lead(T) - Gravity * T^2,
-- which is solved for the flight time T by repeating  T = length(right hand side) / Speed  until it settles.
--
-- Returns the unit direction, the flight time and the point the bullet is aimed at,
-- or nil when there is nothing sensible to aim at.
function Ballistics.Solve(
	Origin: Vector3,
	Target: Vector3,
	Lead: ((number) -> Vector3)?,
	Speed: number,
	Gravity: Vector3,
	MaxTime: number?
): (Vector3?, number?, Vector3?)
	if Speed <= 0 then
		return nil, nil, nil
	end

	local Limit = MaxTime or 5
	local Offset = Target - Origin
	local Time = Offset.Magnitude / Speed

	for _ = 1, Iterations do
		local Aim = Offset + (if Lead then Lead(Time) else Vector3.zero) - Gravity * Time ^ 2
		local Next = math.min(Aim.Magnitude / Speed, Limit)
		local Settled = math.abs(Next - Time) < Epsilon
		Time = Next

		if Settled then
			break
		end
	end

	local Aim = Offset + (if Lead then Lead(Time) else Vector3.zero) - Gravity * Time ^ 2
	if Aim.Magnitude < 1e-3 then
		return nil, nil, nil
	end

	return Aim.Unit, Time, Origin + Aim
end

-- where a bullet is after Time seconds, the same formula the Solve above inverts
function Ballistics.Position(Origin: Vector3, Direction: Vector3, Speed: number, Gravity: Vector3, Time: number): Vector3
	return Origin + Direction * Speed * Time + Gravity * Time ^ 2
end

return Ballistics
