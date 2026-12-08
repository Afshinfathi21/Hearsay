class_name GlassSecretLibrary
extends RefCounted
## The deck of secrets: loading, validation and selection. Host-side only; observers never call `pick`.
## The library ships with the game and is public (DESIGN.md 6.4); only the current pick is secret.

const DEFAULT_PATH := "res://Levels/Glass Room/Data/secrets.json"

var secrets: Array[GlassSecret] = []
var errors: PackedStringArray = []


static func load_default(config: GlassRoomConfig = null) -> GlassSecretLibrary:
	var lib := GlassSecretLibrary.new()
	lib.load_file(DEFAULT_PATH)
	if config != null and config.custom_library_path != "":
		lib.load_file(config.custom_library_path)
	return lib


## Adds the secrets of a JSON file. Invalid entries are skipped and reported in `errors`. Returns how many were added.
func load_file(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		errors.append("%s: cannot open" % path)
		return 0
	return load_json_text(f.get_as_text(), path)


func load_json_text(json_text: String, source := "json") -> int:
	var json := JSON.new()
	if json.parse(json_text) != OK:
		errors.append("%s: line %d: %s" % [source, json.get_error_line(), json.get_error_message()])
		return 0
	var data = json.data
	var entries: Array = data.get("secrets", []) if data is Dictionary else (data if data is Array else [])
	var added := 0
	for e in entries:
		if not e is Dictionary:
			errors.append("%s: entry is not an object" % source)
			continue
		var s := GlassSecret.from_dict(e)
		var errs := s.validate()
		if find(s.id) != null:
			errs.append("%s: duplicate id" % s.id)
		if not errs.is_empty():
			errors.append_array(errs)
			continue
		secrets.append(s)
		added += 1
	return added


func find(secret_id: String) -> GlassSecret:
	for s in secrets:
		if s.id == secret_id:
			return s
	return null


## Secrets allowed by the config's category and difficulty filters.
func candidates(config: GlassRoomConfig) -> Array[GlassSecret]:
	var out: Array[GlassSecret] = []
	for s in secrets:
		if config != null:
			if not config.categories.is_empty() and not config.categories.has(s.category):
				continue
			if s.difficulty < config.min_difficulty or s.difficulty > config.max_difficulty:
				continue
		out.append(s)
	return out


## A random secret not in `used_ids` (no repeats within a match). When every candidate is used, repeats are allowed
## again rather than failing. Prefers a category different from `last_category` when possible. Null if none exists.
func pick(rng: RandomNumberGenerator, config: GlassRoomConfig, used_ids: PackedStringArray = [], last_category := "") -> GlassSecret:
	var pool := candidates(config)
	if pool.is_empty():
		return null
	var fresh := pool.filter(func(s: GlassSecret) -> bool: return not used_ids.has(s.id))
	if fresh.is_empty():
		fresh = pool
	var varied := fresh.filter(func(s: GlassSecret) -> bool: return s.category != last_category)
	if not varied.is_empty():
		fresh = varied
	return fresh[rng.randi_range(0, fresh.size() - 1)]
