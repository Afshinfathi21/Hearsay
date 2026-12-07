class_name Spring
extends RefCounted
## Critically damped smoothing (the "SmoothDamp" family): moves a value towards a target without overshooting, easing in and
## out, whatever the frame rate. Much cleaner than a plain exponential blend, which starts abruptly and never quite arrives.


## One step for a float. Returns Vector2(new_value, new_velocity).
static func damp(current: float, target: float, velocity: float, smooth_time: float, delta: float) -> Vector2:
	delta = clampf(delta, 0.0, 0.05)
	if delta <= 0.0:
		return Vector2(current, velocity)
	smooth_time = maxf(smooth_time, 0.0001)
	var omega := 2.0 / smooth_time
	var x := omega * delta
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var change := current - target
	var temp := (velocity + omega * change) * delta
	var new_velocity := (velocity - omega * temp) * e
	var out := target + (change + temp) * e
	if (target - current > 0.0) == (out > target):       # never overshoot the target
		out = target
		new_velocity = (out - target) / delta
	return Vector2(out, new_velocity)


## One step for a Vector3, with an optional top speed (metres or degrees per second; INF = none).
## Returns [new_value, new_velocity].
static func damp_vector(current: Vector3, target: Vector3, velocity: Vector3, smooth_time: float, delta: float, max_speed: float = INF) -> Array:
	delta = clampf(delta, 0.0, 0.05)
	if delta <= 0.0:
		return [current, velocity]
	smooth_time = maxf(smooth_time, 0.0001)
	var omega := 2.0 / smooth_time
	var x := omega * delta
	var e := 1.0 / (1.0 + x + 0.48 * x * x + 0.235 * x * x * x)
	var original_to := target
	var change := current - target
	var max_change := max_speed * smooth_time
	if change.length() > max_change:                       # far away: aim at a point at most max_change away
		change = change.normalized() * max_change
	target = current - change
	var temp := (velocity + change * omega) * delta
	var new_velocity := (velocity - temp * omega) * e
	var out := target + (change + temp) * e
	if (original_to - current).dot(out - original_to) > 0.0:         # never overshoot the real target
		out = original_to
		new_velocity = (out - original_to) / delta
	return [out, new_velocity]
