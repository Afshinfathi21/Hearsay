class_name GlassSecret
extends RefCounted
## One secret the performer acts out. Built from a JSON entry of the library (see Data/secrets.json and Data/README.md).
##
## Matching: `answers` are whole accepted phrases (the display text is always one of them). A situation or scenario may
## instead (or as well) define `groups`: each group is a list of alternative words or phrases, and a guess matches when
## at least `groups_required` groups are hit (default: all of them).

const CATEGORIES: Array[String] = ["object", "action", "situation", "abstract", "scenario"]

var id := ""
var text := ""
var category := ""
var difficulty := 1
var answers: PackedStringArray = []
var groups: Array[PackedStringArray] = []
var groups_required := 0


static func from_dict(d: Dictionary) -> GlassSecret:
	var s := GlassSecret.new()
	s.id = str(d.get("id", ""))
	s.text = str(d.get("text", ""))
	s.category = str(d.get("category", ""))
	s.difficulty = int(d.get("difficulty", 1))
	var ans := PackedStringArray()
	if s.text != "":
		ans.append(s.text)
	for a in d.get("answers", []):
		if str(a) != "" and not ans.has(str(a)):
			ans.append(str(a))
	s.answers = ans
	for g in d.get("groups", []):
		var alts := PackedStringArray()
		for a in g:
			alts.append(str(a))
		s.groups.append(alts)
	s.groups_required = int(d.get("groups_required", s.groups.size()))
	return s


## Problems with this entry, empty when it is valid.
func validate() -> PackedStringArray:
	var errs := PackedStringArray()
	if id == "":
		errs.append("missing id")
	if text.strip_edges() == "":
		errs.append("%s: missing text" % id)
	if not CATEGORIES.has(category):
		errs.append("%s: unknown category '%s'" % [id, category])
	if difficulty < 1 or difficulty > 3:
		errs.append("%s: difficulty must be 1 to 3" % id)
	for a in answers:
		if GuessMatcher.normalize(a) == "":
			errs.append("%s: answer '%s' is empty after normalising" % [id, a])
	for g in groups:
		if g.is_empty():
			errs.append("%s: empty group" % id)
		for a in g:
			if GuessMatcher.normalize(a) == "":
				errs.append("%s: group word '%s' is empty after normalising" % [id, a])
	if not groups.is_empty() and (groups_required < 1 or groups_required > groups.size()):
		errs.append("%s: groups_required must be 1 to %d" % [id, groups.size()])
	return errs
