class_name GlassRoomAudio
extends RefCounted
## The Glass Room's audio buses (DESIGN.md 1.4).
##
##   GlassObservation  -> Master   observation-room sounds and observer voice
##   GlassPerformer    -> Master   performer-room sounds as the performer hears them
##   GlassThroughGlass -> GlassObservation   performer-room sounds as observers hear them: low-passed, quieter
##
## There is deliberately no route from the observation room to the performer: the performer hears nothing of the
## observers. Buses are created at runtime and only once, so the shared project bus layout is not changed.

const OBSERVATION := &"GlassObservation"
const PERFORMER := &"GlassPerformer"
const THROUGH_GLASS := &"GlassThroughGlass"

const GLASS_CUTOFF_HZ := 600.0
const GLASS_ATTENUATION_DB := -10.0


static func ensure_buses() -> void:
	_ensure_bus(OBSERVATION, &"Master")
	_ensure_bus(PERFORMER, &"Master")
	var created := _ensure_bus(THROUGH_GLASS, OBSERVATION)
	if created:
		var idx := AudioServer.get_bus_index(THROUGH_GLASS)
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = GLASS_CUTOFF_HZ
		AudioServer.add_bus_effect(idx, lp)
		AudioServer.set_bus_volume_db(idx, GLASS_ATTENUATION_DB)


## The bus a performer-room sound should play on for the local listener.
static func performer_room_bus(local_is_performer: bool) -> StringName:
	return PERFORMER if local_is_performer else THROUGH_GLASS


## The bus an observation-room sound should play on; null bus (empty) means the local listener must not hear it.
static func observation_room_bus(local_is_performer: bool) -> StringName:
	return &"" if local_is_performer else OBSERVATION


static func _ensure_bus(bus_name: StringName, send: StringName) -> bool:
	if AudioServer.get_bus_index(bus_name) != -1:
		return false
	AudioServer.add_bus()
	var idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, send)
	return true
