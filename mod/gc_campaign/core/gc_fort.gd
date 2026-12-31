extends RefCounted
## The works of a district (gc_works.gd) in a real Skirmish match: trenches, wire, nests, mines, tank traps and bunkers about the towns of a map
## nobody has seen before. gc_strongpoint.gd does the same for a mission, where every place is known.
##   raise(game, team, dug, built)      call it once, when the points have their holders and before the armies land; returns what stands
## The first trench is dug before the held town nearest to the enemy, with the wire, traps and mines; the second before the next one, with the guns. Houses and water break a line: only what the
## ground takes is laid, and whatever Defilade refuses is counted and left out. A battle never waits for a bunker.
## Plane: Vector2(x, z) of the world. Distances of wire, traps and mines are those of the game's own defence line (world/defence_line.gd).

const Works := preload("gc_works.gd")
const BUNKER := "res://scripts/world/bunker.gd"
const FIRE := 0                   # world/front_works.gd Kind.FIRE
const STEP := 3.6                 # a cell of the game's trench
const SHORTEST := 12.0            # a trench or a wire shorter than this is no line
const HALF := 45.0
const LINE := [[-45.0, -8.0], [-22.0, -1.0], [0.0, 0.0], [22.0, -1.0], [45.0, -8.0]]       # aside, towards the enemy
const AHEAD := [28.0, 36.0, 20.0, 46.0, 58.0]        # of the point; the flag itself is taken within 14 m
const TURNS := [0.0, 0.3, -0.3, 0.6, -0.6]
const WIRE := 16.0
const TRAPS := 30.0
const MINES := [42.0, 48.0]       # two rows
const MINE_EVERY := 6.0
const BEHIND := 40.0              # the second trench when one town is all there is
const GAP := {0: 16.0, 1: 40.0}   # the lane in the middle, by the side that defends: our own machines and foot have nobody to clear mines
const NEST_AT := [0.3, 0.42, 0.58, 0.7]          # shares of the trench that has the guns: the second one, the first town falls before anybody mans it (docs/research/10)
const BUNKER_AT := [0.12, 0.5, 0.88]
const CLOSE := 20.0               # metres before the town for the trench with the guns: Defilade sends a man to an empty nest only from 28 m (world mg nest, RECRUIT_R)
const SLIDE := [0.0, 0.03, -0.03, 0.06, -0.06, 0.1, -0.1, 0.14, -0.14]

static func raise(game: Object, team: int, dug: int, built: int) -> Dictionary:
	var home = home_of(game, 1 - team)
	if home == null:
		return {"why": "the enemy has no base to face"}
	return build(game, held(game, team), home, team, dug, built)

static func held(game: Object, team: int) -> Array:
	var net = game.get("supply")
	var pts = net.get("points") if net is Object else null
	if not pts is Object:
		return []
	return pts.get("points").filter(func(p): return int(p.get("holder")) == team).map(func(p): return flat(p.get("at")))

static func home_of(game: Object, team: int) -> Variant:
	var net = game.get("supply")
	for f in net.get("fobs") if net is Object else []:
		if is_instance_valid(f) and f is Node3D and int(f.get("team")) == team:
			return flat(f.global_position)
	return null

static func flat(p) -> Vector2:
	return Vector2(p.x, p.z) if p is Vector3 else p

# ------------------------------------------------------------------ where, without the game

static func sites(points: Array, foe: Vector2, dug: int) -> Array:
	## [{at, on}] of the trenches: places and the way to the enemy, the most threatened first.
	if points.is_empty() or dug < 1:
		return []
	var near := points.duplicate()
	near.sort_custom(func(a, b): return a.distance_squared_to(foe) < b.distance_squared_to(foe))
	var out := [{"at": near[0], "on": near[0].direction_to(foe)}]
	if dug >= 3:
		out.append({"at": near[1], "on": near[1].direction_to(foe)} if near.size() > 1 else {"at": near[0] - out[0]["on"] * BEHIND, "on": out[0]["on"]})
	return out

static func line(site: Dictionary, ahead: float, turn := 0.0) -> PackedVector2Array:
	## The trench of a site moved `ahead` metres towards the enemy, a point every STEP metres.
	var on: Vector2 = site["on"].rotated(turn)
	var aside := on.orthogonal()
	var rough := LINE.map(func(p): return site["at"] + on * (ahead + p[1]) + aside * p[0])
	var out := PackedVector2Array()
	for i in range(1, rough.size()):
		var n := ceili(rough[i - 1].distance_to(rough[i]) / STEP)
		for k in n:
			out.append(rough[i - 1].lerp(rough[i], float(k) / n))
	out.append(rough[-1])
	return out

static func runs(l: PackedVector2Array, ok: Callable, gap := 0.0) -> Array:
	## The pieces of a line that the ground takes, without the lane of `gap` metres in the middle.
	var out := []
	var one := PackedVector2Array()
	var middle: Vector2 = l[l.size() / 2]
	for i in l.size() + 1:
		if i < l.size() and l[i].distance_to(middle) >= gap / 2.0 and ok.call(l[i]):
			one.append(l[i])
			continue
		if length(one) >= SHORTEST:
			out.append(one)
		one = PackedVector2Array()
	return out

static func length(l: PackedVector2Array) -> float:
	var s := 0.0
	for i in range(1, l.size()):
		s += l[i - 1].distance_to(l[i])
	return s

static func along(pieces: Array, share: float) -> Vector2:
	## A place on the pieces taken as one line.
	var left: float = clampf(share, 0.0, 1.0) * pieces.reduce(func(s, p): return s + length(p), 0.0)
	for p in pieces:
		for i in range(1, p.size()):
			var d: float = p[i - 1].distance_to(p[i])
			if left <= d:
				return p[i - 1].lerp(p[i], left / maxf(d, 0.001))
			left -= d
	return pieces[-1][-1]

static func best(site: Dictionary, ok: Callable, front: bool, close := false) -> Dictionary:
	## How far ahead and at what angle the ground takes the most of the trench, and of what stands before it. {ahead, turn, on, trench}
	var out := {}
	var most := 0.0
	for t in TURNS:
		for a in AHEAD:
			var pieces := runs(line(site, a, t), ok)
			var s: float = pieces.reduce(func(x, p): return x + length(p), 0.0)
			if s < SHORTEST:
				continue
			if front:
				s += 0.3 * runs(line(site, a + WIRE, t), ok).reduce(func(x, p): return x + length(p), 0.0)
			s -= absf(t) * 20.0 + (absf(a - CLOSE) * 2.0 if close else absf(a - AHEAD[0]) * 0.3)
			if s > most:
				most = s
				out = {"ahead": a, "turn": t, "on": site["on"].rotated(t), "trench": pieces}
	return out

# ------------------------------------------------------------------ on the live field

static func build(game: Object, points: Array, foe: Vector2, team: int, dug: int, built: int) -> Dictionary:
	## {trench, wire, traps: metres laid, mines, nests, bunkers: how many stand, no: what was refused and why}
	var out := {"trench": 0, "wire": 0, "traps": 0, "mines": 0, "nests": 0, "bunkers": 0, "at": [], "no": []}
	var tn = game.get("trench")
	if not tn is Object or not tn.has_method("plan_stroke"):
		out["no"].append("no trenches in this version of Defilade")
		return out
	var ok := func(p: Vector2) -> bool: return not tn.has_method("can_place") or tn.call("can_place", tn.call("cell_of", Vector3(p.x, 0.0, p.y))) == true
	var i := -1
	var guns := {}
	for site in sites(points, foe, dug):
		i += 1
		var b := best(site, ok, i == 0, built >= 1 and i == 1)
		if b.is_empty():
			out["no"].append("no room for trench %d" % (i + 1))
			continue
		out["at"].append([roundi(site["at"].x), roundi(site["at"].y), b["ahead"], snappedf(b["turn"], 0.1)])
		if i == 0:                  # the ground is asked before the digging: a trench changes it
			b["wire"] = runs(line(site, b["ahead"] + WIRE, b["turn"]), ok, GAP[team]) if dug >= 2 else []
			b["traps"] = runs(line(site, b["ahead"] + TRAPS, b["turn"]), ok, GAP[team]) if built >= 1 else []
		b["trench"] = b["trench"].filter(func(p): return _dig(tn, p, b["on"], team, out))
		if b["trench"].is_empty():
			continue
		for x in b.get("wire", []):
			_lay(tn, x, "wire", team, out)
		for x in b.get("traps", []):
			_lay(tn, x, "traps", team, out)
		if built >= 1 and i == 0:
			_mines(tn, site, b, team, out)
		guns = b                    # the last trench the ground took
	if not guns.is_empty():
		for s in BUNKER_AT if built >= 2 else []:
			_bunker(game, guns["trench"], s, team, out)
		for s in NEST_AT if built >= 1 else []:
			_nest(game, tn, guns["trench"], s, guns["on"], team, out)
	return out

static func _dig(tn: Object, l: PackedVector2Array, on: Vector2, team: int, out: Dictionary) -> bool:
	var had: Array = tn.get("strokes").keys()
	var fresh := []
	for flat_one in [false, true]:       # an argument without a type may want either
		if fresh.is_empty():
			_call(tn, "plan_stroke", [l, FIRE, on, team, {}], flat_one)
			fresh = tn.get("strokes").keys().filter(func(k): return not k in had)
	if fresh.is_empty():
		_no(out, "plan_stroke", tn)
		return false
	_call(tn, "dig_strokes_now", [fresh, true])
	var m: Vector2 = l[l.size() / 2]
	if tn.has_method("near_dug") and tn.call("near_dug", Vector3(m.x, 0.0, m.y), 4.0) != true:
		_no(out, "dig_strokes_now", tn)
		return false
	out["trench"] += roundi(length(l))
	return true

static func _lay(tn: Object, l: PackedVector2Array, job: String, team: int, out: Dictionary) -> void:
	var had: int = tn.get("lines").size()
	for flat_one in [false, true]:
		if tn.get("lines").size() == had:
			_call(tn, "lay_line_now", [l, job, team, {}], flat_one)
	if tn.get("lines").size() > had:
		out[job] += roundi(length(l))
	else:
		_no(out, "lay_line_now", tn)

static func _mines(tn: Object, site: Dictionary, b: Dictionary, team: int, out: Dictionary) -> void:
	var on: Vector2 = b["on"]
	for row in MINES.size():
		var x := -HALF + (MINE_EVERY / 2.0 if row == 1 else 0.0)
		while x <= HALF:
			if absf(x) >= GAP[team] / 2.0:
				var p: Vector2 = site["at"] + on * (b["ahead"] + MINES[row] - 8.0 * pow(x / HALF, 2.0)) + on.orthogonal() * x
				var c = tn.call("cell_of", Vector3(p.x, 0.0, p.y))
				if not tn.has_method("can_place_surface") or _call(tn, "can_place_surface", [c]) == true:
					_call(tn, "place_mine", [c, team])
					out["mines"] += 1 if tn.get("mines").has(c) else 0
			x += MINE_EVERY
	if out["mines"] == 0:
		_no(out, "place_mine", tn)

static func _nest(game: Object, tn: Object, trench: Array, share: float, on: Vector2, team: int, out: Dictionary) -> void:
	## On the lip of the trench where the game finds one, else as a post of its own right before it.
	var had: int = tn.get("nests").size()
	for d in SLIDE:
		var p := along(trench, share + d)
		var at := Vector3(p.x, 0.0, p.y)
		var lip = _call(tn, "nest_lip", [at, team, on, null])
		if lip is Dictionary and lip.get("at") is Vector3 and lip.get("out") != null:
			_call(game, "build_mg_nest", [lip["at"], team, on, lip["out"]])
		if tn.get("nests").size() == had:
			var c = tn.call("cell_of", at + Vector3(on.x, 0.0, on.y) * 4.0)
			if _call(tn, "can_place_nest", [c]) == true:
				_call(game, "build_mg_nest", [tn.call("centre_of", c), team, on])
		if tn.get("nests").size() > had:
			out["nests"] += 1
			return
	_no(out, "build_mg_nest", game)

static func _bunker(game: Object, trench: Array, share: float, team: int, out: Dictionary) -> void:
	if not game.has_method("build_bunker") or not ResourceLoader.exists(BUNKER):
		out["no"].append("no bunkers in this version of Defilade")
		return
	var B = load(BUNKER)
	var why := ""
	for d in SLIDE:
		var p := along(trench, share + d)
		var fit = B.fit(game, Vector3(p.x, 0.0, p.y), team, false)
		if not fit is Dictionary:
			continue
		why = str(fit.get("why", ""))
		if fit.get("ok", why == "") != true:
			continue
		var b = game.call("build_bunker", fit, team)
		if b is Object:
			if b.get("built") != true and b.has_method("finish_now"):
				b.call("finish_now")
			out["bunkers"] += 1 if b.get("built") == true else 0
			return
	out["no"].append("bunker: " + why)

# ------------------------------------------------------------------ the game's functions

static func _call(o: Object, method: String, args: Array, flat_one := false) -> Variant:
	## Names and order of the arguments are known, their types are asked: a line is given as the function wants it, flat or not, a side as a vector
	## or as an angle. Arguments the function has a value for and we have none are left out.
	for m in o.get_method_list():
		if m["name"] == method:
			var want: Array = m["args"]
			var give := []
			for i in mini(args.size(), want.size()):
				give.append(_as(args[i], int(want[i]["type"]), str(want[i]["name"]), flat_one))
			if give.size() < want.size() - m["default_args"].size():
				return null
			return o.callv(method, give)
	return null

static func _as(v, type: int, name: String, flat_one := false) -> Variant:
	if type == TYPE_NIL and flat_one and (v is PackedVector2Array or v is Vector2):
		return v
	if v is PackedVector2Array and type in [TYPE_PACKED_VECTOR3_ARRAY, TYPE_NIL, TYPE_ARRAY]:
		var a := PackedVector3Array()
		for p in v:
			a.append(Vector3(p.x, 0.0, p.y))
		return Array(a) if type == TYPE_ARRAY else a
	if v is Vector2:
		if type == TYPE_FLOAT or (type == TYPE_NIL and name in ["facing", "yaw"]):
			return atan2(v.x, v.y)       # the front of a nest is its +z
		return v if type == TYPE_VECTOR2 else Vector3(v.x, 0.0, v.y)
	if v is Array and type == TYPE_PACKED_INT32_ARRAY:
		return PackedInt32Array(v)
	if v is Array and type == TYPE_PACKED_INT64_ARRAY:
		return PackedInt64Array(v)
	return v

static func _no(out: Dictionary, method: String, o: Object) -> void:
	## Refused: with the types the function asks for, so that one look into the log says what was wrong.
	for m in o.get_method_list():
		if m["name"] == method:
			out["no"].append("%s(%s)" % [method, ", ".join(m["args"].map(func(a): return "%s: %s" % [a["name"], type_string(int(a["type"]))]))])
			return
	out["no"].append("no " + method)
