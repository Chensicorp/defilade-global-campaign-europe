extends RefCounted
## What the builders of the map (gc_works.gd) have put up, on the battlefield: machine-gun nests in the first trench, mines and tank traps before
## the wire, bunkers in both trenches. Nests, mines and traps are works of the mission file ("mg nest", "mines", "teeth"); a bunker is not, so the
## mission only keeps its places among the names, and raise() sets it on the finished trench with the game's own world/bunker.gd.

const Ground := preload("gc_ground.gd")
const Site := preload("gc_site.gd")
const Works := preload("gc_works.gd")
const SCRIPT := "res://scripts/world/bunker.gd"
const NEST_AT := [0.14, 0.38, 0.62, 0.86]       # shares of the first trench
const BUNKER_FIRST := [0.26, 0.74]
const BUNKER_SECOND := [0.5]
const MINES_AHEAD := 14.0
const TEETH_AHEAD := 24.0
const GAP := 16.0                 # metres left open in the middle: machines that find no way at all stand still in front of it
const GAP_ATTACK := 40.0          # ... and more where we attack: our foot has nobody to clear a lane
const TRIES := [0, 1, -1, 2, -2, 3, -3, 5, -5, 8, -8]
const NAME := "BUNKER "

static func layout(built: int, plan: Dictionary, gap: float) -> Dictionary:
	## Where everything stands, in the metres of the plan and without a word about the mission file: a battle of another kind can use it too.
	var out := {"nests": [], "mines": [], "teeth": [], "bunkers": []}
	if built >= 1:
		out["nests"] = NEST_AT.map(func(s): return Site.along(plan["first"], s))
		out["mines"] = halves(ahead(plan["wire"], MINES_AHEAD), gap)
		out["teeth"] = halves(ahead(plan["wire"], TEETH_AHEAD), gap)
	if built >= 2:
		out["bunkers"] = BUNKER_FIRST.map(func(s): return Site.along(plan["first"], s)) + BUNKER_SECOND.map(func(s): return Site.along(plan["second"], s))
	return out

static func dress(m: Dictionary, side: String, facing: String, built: int, plan: Dictionary) -> void:
	## The same as works and names of a mission.
	var l := layout(built, plan, GAP if side == "PLAYER" else GAP_ATTACK)
	for x in [["NEST", "mg nest", l["nests"].map(func(p): return [p])], ["MINES", "mines", l["mines"]], ["TANK TRAPS", "teeth", l["teeth"]]]:
		for i in x[2].size():
			m["works"].append({"name": "%s %d" % [x[0], i + 1], "kind": x[1], "side": side, "facing": facing, "points": x[2][i]})
	for i in l["bunkers"].size():
		m["names"][NAME + str(i + 1)] = {"zone": l["bunkers"][i], "r": 6}

static func ahead(lines: Array, metres: float) -> Array:
	## The same lines nearer to the enemy, who is in the north of every plan.
	return lines.map(func(l): return l.map(func(p): return [p[0], p[1] - metres]))

static func halves(lines: Array, gap: float) -> Array:
	## The lines without the strip of `gap` metres about the middle of the position.
	var from := INF
	var to := -INF
	for l in lines:
		for p in l:
			from = minf(from, p[0])
			to = maxf(to, p[0])
	var a := (from + to - gap) / 2.0
	var out := []
	for l in lines:
		for cut in [[-INF, a], [a + gap, INF]]:
			var part := []
			for i in l.size():
				if i > 0:           # where the line crosses the edge of the strip
					var p: Array = l[i - 1]
					var q: Array = l[i]
					for x in cut:
						if (p[0] - x) * (q[0] - x) < 0.0:
							part.append([snappedf(x, 0.1), snappedf(lerpf(p[1], q[1], inverse_lerp(p[0], q[0], x)), 0.1)])
				if l[i][0] >= cut[0] and l[i][0] <= cut[1]:
					part.append(l[i].duplicate())
			if part.size() > 1:
				out.append(part)
	return out

static func raise(game: Object, mission: Dictionary) -> Dictionary:
	## The bunkers of a mission on the live field.
	var places: Array = mission.get("names", {}).keys().filter(func(n): return str(n).begins_with(NAME)).map(func(n): return mission["names"][n]["zone"])
	var nests: Array = mission.get("works", []).filter(func(x): return x["kind"] == "mg nest")
	return build(game, places, 1 if not nests.is_empty() and nests[0]["side"] == "ENEMY" else 0)

static func build(game: Object, places: Array, team: int) -> Dictionary:
	## {"asked", "stand", "why"}: where the trench does not take a bunker, the battle goes on without it.
	var out := {"asked": places.size(), "stand": 0}
	if places.is_empty() or not game.has_method("build_bunker") or not ResourceLoader.exists(SCRIPT):
		return out
	var bunkers = load(SCRIPT)
	for p in places:
		var fit = _fit(bunkers, game, Vector3(float(p[0]) - Ground.CENTRE, 0.0, float(p[1]) - Ground.CENTRE), team, out)
		if fit == null:
			continue
		var b = game.call("build_bunker", fit, team)
		if not b is Object:
			continue
		if b.get("built") != true and b.has_method("finish_now"):
			b.call("finish_now")
		out["stand"] += 1 if b.get("built") == true else 0
	return out

static func _fit(bunkers, game: Object, at: Vector3, team: int, out: Dictionary) -> Variant:
	for d in TRIES:
		for way in [Vector3(d, 0, 0), Vector3(0, 0, d)]:
			var f = bunkers.fit(game, at + way, team, false)
			if f is Dictionary and f.get("ok", str(f.get("why", "x")) == "") == true:
				return f
			if f is Dictionary:
				out["why"] = str(f.get("why", ""))
	return null
