class_name GlassRoomModifier
extends RefCounted
## Round modifiers (DESIGN.md section 11): a handicap that makes the performer's job harder and the round funnier.
##
## The host rolls one per round with its OWN random generator (never the one that picks secrets), so a modifier can
## neither depend on the secret nor change which secrets a seed produces. The id travels in the public `round_state`
## message, so everybody knows the handicap; only the performer's machine enforces it:
##
##   ONE_HANDED_LEFT / RIGHT   that arm cannot be raised (it hangs down all round)
##   SLOW_MOTION               hands, head and body can only move slowly (the limit applies to what is sent, too)
##   LIMITED_MOVEMENT          the performer cannot leave a small circle (gestures and jumping still work)
##
## "Frozen Face", "Reverse", "Two Concepts", "Shadow" and "Objects Only" from the design need a face system, new
## content or new rendering and are not part of this set.

const NONE := ""
const ONE_HANDED_LEFT := "one_handed_left"
const ONE_HANDED_RIGHT := "one_handed_right"
const SLOW_MOTION := "slow_motion"
const LIMITED_MOVEMENT := "limited_movement"

const ALL: Array[String] = [ONE_HANDED_LEFT, ONE_HANDED_RIGHT, SLOW_MOTION, LIMITED_MOVEMENT]

const LABELS := {
	ONE_HANDED_LEFT: "LEFT ARM TIED",
	ONE_HANDED_RIGHT: "RIGHT ARM TIED",
	SLOW_MOTION: "SLOW MOTION",
	LIMITED_MOVEMENT: "STAY ON THE SPOT",
}
const DESCRIPTIONS := {
	ONE_HANDED_LEFT: "The performer cannot use their left arm.",
	ONE_HANDED_RIGHT: "The performer cannot use their right arm.",
	SLOW_MOTION: "The performer can only move slowly.",
	LIMITED_MOVEMENT: "The performer cannot walk around.",
}

## How far from the spawn point the performer may walk under LIMITED_MOVEMENT (metres).
const MOVEMENT_RADIUS := 0.6


## Which modifier does this round get? `allowed` empty means all of them. Always consumes the same number of random
## numbers, so the sequence of rolls does not depend on the chance setting.
static func roll(rng: RandomNumberGenerator, chance: float, allowed: Array[String] = []) -> String:
	var pool: Array[String] = []
	for id in ALL:
		if allowed.is_empty() or allowed.has(id):
			pool.append(id)
	var hit := rng.randf()
	var pick := rng.randi_range(0, maxi(0, pool.size() - 1))
	if pool.is_empty() or hit >= chance:
		return NONE
	return pool[pick]


static func is_valid(id: String) -> bool:
	return id == NONE or ALL.has(id)


static func label(id: String) -> String:
	return str(LABELS.get(id, ""))


static func description(id: String) -> String:
	return str(DESCRIPTIONS.get(id, ""))


## Put the restriction on the performer's gesture input (or lift every restriction with NONE).
static func apply(input: GestureInput, id: String) -> void:
	if input == null:
		return
	input.set_arm_locked(GesturePose.LEFT, id == ONE_HANDED_LEFT)
	input.set_arm_locked(GesturePose.RIGHT, id == ONE_HANDED_RIGHT)
	input.set_slow_motion(id == SLOW_MOTION)


## Where the performer is allowed to stand: the point `anchor` itself, or the closest point inside the circle.
static func clamp_position(id: String, anchor: Vector3, pos: Vector3) -> Vector3:
	if id != LIMITED_MOVEMENT:
		return pos
	var flat := Vector2(pos.x - anchor.x, pos.z - anchor.z)
	if flat.length() <= MOVEMENT_RADIUS:
		return pos
	flat = flat.normalized() * MOVEMENT_RADIUS
	return Vector3(anchor.x + flat.x, pos.y, anchor.z + flat.y)
