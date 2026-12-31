extends RefCounted
## The hour and the snow of a battle in a real match, by Defilade's own means: world/night_light.gd turns its sun, ai/night_sight.gd shortens
## the sight of men and commanders in the dark (at 6:00 and 19:00 to about 80 m of 100). Rain and fog are a veil (gc_veil.gd): a look, nobody sees less.

const LIGHT := "res://scripts/world/night_light.gd"
const SIGHT := "res://scripts/ai/night_sight.gd"
const SNOWS := ["snow", "storm"]

static func light(game: Object, hour: float) -> bool:
	## A battle by day keeps the light Defilade gave it. false: this version has no hours, or it is day.
	var l = load(LIGHT) if ResourceLoader.exists(LIGHT) else null
	if l == null or not l.has_method("dark_of") or not l.has_method("set_hour") or float(l.call("dark_of", hour)) <= 0.0:
		return false
	l.call("set_hour", game, hour)
	return true

static func day_again() -> void:
	## The dark of night_sight.gd belongs to no match: without this the next battle would be seen as badly.
	var s = load(SIGHT) if ResourceLoader.exists(SIGHT) else null
	if s != null and s.has_method("set_dark"):
		s.call("set_dark", 0.0)

static func snow(game: Object, kind: String) -> void:
	## On a winter field Defilade lets it snow whatever the weather of the map is. Nothing is turned on that the player's settings turned off.
	var s = game.get("snowfall")
	if s is Object and is_instance_valid(s) and s.has_method("set_falling") and not kind in SNOWS:
		s.call("set_falling", false)
