extends "res://tests/gc_test.gd"
## The works of a district in a real match (core/gc_fort.gd): where they lie on a field nobody knows, and what happens when Defilade refuses.
## The trench net here is a stand-in: names and order of arguments are those of the game, the types are a guess.

const Fort := preload("res://core/gc_fort.gd")
const Works := preload("res://core/gc_works.gd")

class Net extends RefCounted:
	var strokes := {}
	var lines := {}
	var nests := {}
	var mines := {}
	var dug := []
	var kinds := {}
	var houses := []                 # Rect2 the ground refuses
	func cell_of(p: Vector3) -> Vector2i: return Vector2i(roundi(p.x / 3.6), roundi(p.z / 3.6))
	func centre_of(c: Vector2i) -> Vector3: return Vector3(c.x * 3.6, 0, c.y * 3.6)
	func can_place(c: Vector2i) -> bool: return not houses.any(func(h): return h.has_point(Vector2(c) * 3.6))
	func can_place_surface(c: Vector2i, _walls := false, _traps := false, _way := false) -> bool: return can_place(c)
	func can_place_nest(c: Vector2i, _over := false) -> bool: return can_place(c)
	func plan_stroke(line: PackedVector3Array, _kind: int, _front: Vector3, _team: int, _meta := {}) -> int:
		strokes[strokes.size() + 1] = line
		return strokes.size()
	func dig_strokes_now(ids: Array, _terrain := true) -> void: dug.append_array(ids)
	func near_dug(p: Vector3, r: float) -> bool: return dug.any(func(i): return Array(strokes[i]).any(func(q): return q.distance_to(p) < r))
	func lay_line_now(line, job: String, _team: int, _meta := {}) -> int:
		if not line is PackedVector2Array:       # an argument without a type that wants it flat
			return -1
		lines[lines.size() + 1] = line
		kinds[lines.size()] = job
		return lines.size()
	func place_mine(c: Vector2i, team: int) -> void: mines[c] = team

class Field extends RefCounted:
	var trench = Net.new()
	var supply = null
	func build_mg_nest(at: Vector3, team: int, facing: float, _out := Vector3.ZERO) -> void: trench.nests[trench.cell_of(at)] = [team, facing]

func test_every_step_of_the_works_in_a_match() -> void:
	for team in 2:
		for x in [[0, 0], [1, 0], [2, 0], [3, 0], [3, 1], [3, 2]]:
			var g = Field.new()
			var d: Dictionary = Fort.build(g, [Vector2(0, 0), Vector2(60, 300), Vector2(-200, -80)], Vector2(0, 700), team, x[0], x[1])
			eq(d["at"].size(), 0 if x[0] == 0 else 2 if x[0] == 3 else 1, "trenches at %s" % str(x))
			eq(d["trench"] > 80, x[0] > 0, "trench at %s" % str(x))
			eq(d["wire"] > 40, x[0] >= 2, "wire at %s" % str(x))
			eq(d["traps"] > 40, x[1] >= 1)
			eq(d["mines"] > 8, x[1] >= 1)
			eq(d["nests"], Works.NESTS if x[1] >= 1 else 0)
			if x[0] > 0:
				eq([d["at"][0][0], d["at"][0][1]], [60, 300], "before the town nearest to the enemy")
			for n in g.trench.nests.values():
				eq(n[0], team)
				check(absf(angle_difference(n[1], 0.0)) < 0.5, "a nest looks at the enemy: %.2f" % n[1])
			for c in g.trench.nests:
				check((Vector2(c) * 3.6).distance_to(Vector2(0, 0)) < 30.0, "the guns stand by the second town, where whoever holds it is called to them")

func test_the_guns_find_a_place_when_the_second_trench_has_none() -> void:
	var g = Field.new()
	g.trench.houses = [Rect2(-100, -20, 200, 120)]          # the second town is all houses
	var d: Dictionary = Fort.build(g, [Vector2(0, 0), Vector2(60, 300)], Vector2(0, 700), 0, 3, 1)
	eq([d["at"].size(), d["nests"]], [1, Works.NESTS], "then before the first")

func test_the_works_lie_in_order_towards_the_enemy() -> void:
	## Trench, wire, traps, mines: from every side of the world, with a way through in the middle.
	for k in 8:
		for team in 2:
			var foe := Vector2(0, 600).rotated(TAU * k / 8.0)
			var on := foe.normalized()
			var g = Field.new()
			Fort.build(g, [Vector2.ZERO], foe, team, 3, 2)
			var gap: float = Fort.GAP[team]
			var far := func(pts: Array) -> float: return pts.map(func(p): return p.dot(on)).max()
			var trench: float = far.call(Array(g.trench.strokes[1]).map(func(p): return Vector2(p.x, p.z)))
			for i in g.trench.lines:
				var pts := Array(g.trench.lines[i])
				check(far.call(pts) > trench + 5.0, "%s before the trench" % g.trench.kinds[i])
				check(pts.all(func(p): return absf(p.dot(on.orthogonal())) > gap / 2.0 - 2.0), "a lane through the %s" % g.trench.kinds[i])
			for c in g.trench.mines:
				var p := Vector2(c) * 3.6
				check(p.dot(on) > trench + 25.0 and absf(p.dot(on.orthogonal())) > gap / 2.0 - 4.0, "mines ahead, off the lane")
			check(g.trench.strokes.size() == 2 and far.call(Array(g.trench.strokes[2]).map(func(p): return Vector2(p.x, p.z))) < trench - 20.0, "one town: the second trench behind the first")

func test_houses_break_the_line_and_move_it() -> void:
	var g = Field.new()
	g.trench.houses = [Rect2(-8, 20, 14, 20), Rect2(20, 24, 10, 10)]
	var d: Dictionary = Fort.build(g, [Vector2.ZERO], Vector2(0, 600), 0, 3, 2)
	check(d["trench"] > 120, "%d m" % d["trench"])
	for s in g.trench.strokes.values():
		for p in s:
			check(g.trench.can_place(g.trench.cell_of(p)), "no trench through a house")
	g = Field.new()
	g.trench.houses = [Rect2(-900, -900, 1800, 1800)]
	d = Fort.build(g, [Vector2.ZERO], Vector2(0, 600), 0, 3, 2)
	eq([d["trench"], d["nests"], d["mines"]], [0, 0, 0])
	eq(d["no"].size(), 2, "it says so: %s" % str(d["no"]))

func test_another_version_of_the_game_is_no_reason_to_stop() -> void:
	check(Fort.raise(RefCounted.new(), 0, 3, 2).has("why"), "no base")
	eq(Fort.build(RefCounted.new(), [Vector2.ZERO], Vector2(0, 600), 0, 3, 2)["no"].size(), 1)
