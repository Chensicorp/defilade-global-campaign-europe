extends "res://tests/gc_test.gd"
## The field of a battle: its place on the map, the distances, the time to prepare, and saves from before all that.

const Site := preload("res://core/gc_site.gd")
const Prep := preload("res://core/gc_prep.gd")
const Mission := preload("res://core/gc_mission.gd")
const Ground := preload("res://core/gc_ground.gd")
const Officers := preload("res://ui/gc_officers.gd")
const Lead := preload("res://core/gc_lead.gd")

const FOOT := ["rifles", "mg", "at", "rifles", "rifles", "mg", "rifles", "rifles"]

func _order(type: String, side: int, site := {}, sky := "clear", dug := 3) -> Dictionary:
	var o := {"name": "x", "type": type, "side": side, "player": FOOT + ["tanks", "ifv", "mortar"], "enemy": FOOT + ["tanks", "mortar"], "defenders": FOOT + ["tanks", "ifv", "mortar"],
		"attackers": [["rifles", "rifles", "mortar", "mortar"], ["tanks", "rifles"], ["rifles"]], "cover": ["mortar"], "late": ["rifles"],
		"field": {"dug": dug, "recon": 0.0, "barrage": true, "heavy": true, "reserve": true, "their_guns": true, "weather": sky}}
	if not site.is_empty():
		o["site"] = site
	return o

func _points(m: Dictionary) -> Array:
	var out := []
	for n in m["names"].values():
		out.append(n.get("zone", n.get("point")))
	for g in m["groups"]:
		if g["at"] is Array:
			out.append(g["at"])
	for x in m.get("works", []):
		out.append_array(x["points"])
	return out

func _all_sites() -> Array:
	## [side, site] of everything that can be chosen.
	var out := []
	for side in 4:
		for id in Site.FROM[side]:
			for flip in [false, true]:
				if Site.fit(Site.PLACES[id], side, flip):
					out.append([side, {"id": id, "at": Site.PLACES[id], "flip": flip, "plan": Site.PLANS.keys()[out.size() % Site.PLANS.size()]}])
	return out

func test_every_field_lies_on_the_map() -> void:
	var all := _all_sites()
	check(all.size() >= 34, "enough of them: %d" % all.size())
	for x in all:
		for type in ["take", "hold", "delay", "raid"]:
			for p in _points(Mission.from_order(_order(type, x[0], x[1]))):
				if p[0] < 290 or p[0] > 2510 or p[1] < 290 or p[1] > 2510:
					check(false, "%s %s: %s is off the map" % [type, x, p])

func test_there_is_room_to_manoeuvre() -> void:
	for x in _all_sites():
		for plan in Site.PLANS:
			var site: Dictionary = x[1].duplicate()
			site["plan"] = plan
			for sky in ["clear", "fog"]:
				for type in ["take", "hold", "delay"]:
					var m: Dictionary = Mission.from_order(_order(type, x[0], site, sky))
					var from: Array = m["names"]["START" if type == "take" else "APPROACH"]["point"]
					var least := INF
					for w in m["works"]:
						for p in w["points"]:
							least = minf(least, Vector2(p[0], p[1]).distance_to(Vector2(from[0], from[1])))
					check(least >= (560.0 if sky == "clear" else 410.0), "%s in the %s, %s: %.0f m" % [type, sky, plan, least])

func test_battles_are_fought_at_many_places() -> void:
	var seen := {}
	var plans := {}
	for i in 300:
		var s := Site.choose("district_%d" % i, 7, i % 4, 0)
		check(s["id"] in Site.FROM[i % 4], "a place for this side")
		seen["%d %s %s" % [i % 4, s["id"], s["flip"]]] = true
		plans[s["plan"]] = true
	check(seen.size() >= 28, "different fields: %d" % seen.size())
	eq(plans.size(), Site.PLANS.size(), "all kinds of trenches")
	eq(Site.choose("a", 7, 1, 0), Site.choose("a", 7, 1, 1), "two battles in a row share the field")
	var moved := {}
	for n in 20:
		moved[str(Site.choose("a", 7, 1, n))] = true
	check(moved.size() >= 5, "a district fought over for long shows other fields: %d" % moved.size())

func test_the_trenches_of_every_plan_are_manned() -> void:
	for plan in Site.PLANS:
		var m: Dictionary = Mission.from_order(_order("hold", 0, {"id": "N", "at": Site.CENTRE, "flip": false, "plan": plan}, "clear", 2))
		var lines: Array = m["works"].filter(func(w): return w["kind"] == "trench").map(func(w): return w["points"])
		var manned := {}
		for g in m["groups"].filter(func(g): return str(g["name"]).begins_with("OUR POSITION") and not g.has("pit")):
			var best := INF
			for i in lines.size():
				for j in range(1, lines[i].size()):
					var a := Vector2(lines[i][j - 1][0], lines[i][j - 1][1])
					var b := Vector2(lines[i][j][0], lines[i][j][1])
					var d := Geometry2D.get_closest_point_to_segment(Vector2(g["at"][0], g["at"][1]), a, b).distance_to(Vector2(g["at"][0], g["at"][1]))
					if d < 1.0:
						manned[i] = true
					best = minf(best, d)
			check(best < 1.0, "%s: %s stands in the trench, not %.1f m from it" % [plan, g["name"], best])
		eq(manned.size(), lines.size(), plan + ": no trench stays empty")
		for g in m["groups"].filter(func(g): return g.has("pit")):
			for l in lines:
				for j in range(1, l.size()):
					var near := Geometry2D.get_closest_point_to_segment(Vector2(g["at"][0], g["at"][1]), Vector2(l[j - 1][0], l[j - 1][1]), Vector2(l[j][0], l[j][1]))
					check(near.distance_to(Vector2(g["at"][0], g["at"][1])) >= 14.0, plan + ": room for a pit behind the trench")

func test_the_flank_has_its_right_name() -> void:
	for x in _all_sites():
		var m: Dictionary = Mission.from_order(_order("take", x[0], x[1]))
		var said := ""
		for t in m["triggers"]:
			if t["name"] == "THEIR COUNTERATTACK":
				said = t["then"][1]["radio"]
		var p: Array = m["names"]["EAST ENTRY"]["point"]
		var d := Vector2(p[0] - x[1]["at"][0], p[1] - x[1]["at"][1])
		var word: String = ("the east" if d.x > 0 else "the west") if absf(d.x) > absf(d.y) else ("the south" if d.y > 0 else "the north")
		var was: String = Mission.Words.Tx.lang
		eq(said, Mission.Words.say("Counterattack! They come from %s." % word), "%s in %s" % [x, was])

func test_time_to_prepare_before_a_defence() -> void:
	var o := _order("hold", 0)
	var old: Dictionary = Mission.from_order(o.duplicate(true))
	o["prep"] = Prep.HOLD
	var m: Dictionary = Mission.from_order(o.duplicate(true))
	eq(Prep.first_wave(old), 90.0)
	eq(Prep.first_wave(m), 300.0, "five minutes")
	eq(Prep.of(m["objectives"][0]["for"]) - Prep.of(old["objectives"][0]["for"]), 210, "and the position is held as long after they came as before")
	for t in m["triggers"]:
		for w in [t["when"]] + t["when"].get("any", []):
			check(not w.has("after") or t["name"] == "DIG IN" or Prep.of(w["after"]) >= 210, "nothing falls on those who dig: %s" % t["name"])
	eq(m["triggers"][0]["name"], "DIG IN")
	o["hold"] = "8:00"
	eq(Prep.stand(o), Mission.from_order(o.duplicate(true))["objectives"][0]["for"], "the card and the clock of a defence agree")
	o["type"] = "delay"
	o["prep"] = Prep.DELAY
	m = Mission.from_order(o.duplicate(true))
	var go := Prep.word_to_go(m)
	var home: Array = Lead.plan(m).filter(func(s): return s["order"]["do"] == "WITHDRAW").map(func(s): return s["at"])
	eq(Prep.stand(o), Prep.clock(int(go)), "the card of a withdrawal promises the clock of the battle")
	check(not home.is_empty() and home.min() == go + 5.0, "the officers leave when the word is given")
	check(Prep.of(m["triggers"].filter(func(t): return t["name"] == "WAVE 2")[0]["when"]["after"]) > go, "their armour comes after the word to go")
	check(Mission.last_comers(Mission.from_order(_order("hold", 0))) > 300.0, "the second line is waited for")
	o["type"] = "take"
	check(not JSON.stringify(Mission.from_order(o)).contains("DIG IN"), "an attack has nothing to wait for")

func test_a_trench_is_found_again_only_where_it_was_dug() -> void:
	var here := Site.choose("a", 7, 1, 0)
	var r := {}
	Ground.remember(r, {}, 1, 1, here)
	eq(Ground.trench_at(r["ground"], here), 1)
	eq(Ground.trench_at(r["ground"], {"id": "elsewhere"}), 0)
	var o := _order("hold", 1, here, "clear", 0)
	o["field"]["old_trench"] = 1
	o["ground"] = r["ground"]
	var old: Array = Mission.from_order(o)["works"].filter(func(w): return str(w["name"]).begins_with("THE OLD TRENCH"))
	eq(old.size(), Site.plan(here)["first"].size(), "the whole of it")
	for w in old:
		for p in w["points"]:
			check(Vector2(p[0], p[1]).distance_to(Vector2(here["at"][0], here["at"][1])) < 120.0, "at its place")
	var before: Dictionary = {"craters": [[1400.0, 1600.0, 4.0]], "wrecks": [], "trench": 2, "faces": 1, "battles": 3}       # a save of the released version
	eq(Ground.trench_at(before, {}), 2, "its own battle finds the trench")
	eq(Ground.trench_at(before, here), 0, "a battle elsewhere does not")
	r = {"ground": before}
	Ground.remember(r, {"craters": [[700.0, 2300.0, 4.0]], "wrecks": []}, 0, 0, here)
	eq([r["ground"]["battles"], r["ground"]["trench"], r["ground"]["craters"].size()], [4, 2, 2], "holes all over the map are kept, nothing old is lost")
	check(JSON.parse_string(JSON.stringify(here)) is Dictionary)
	var loaded: Dictionary = JSON.parse_string(JSON.stringify(here))       # a save brings numbers back as floats
	eq(Mission.from_order(_order("take", 1, loaded))["names"]["OBJECTIVE"]["zone"].map(func(v): return int(v)), here["at"])

func test_officers_dig_in_front_of_the_plan() -> void:
	for x in _all_sites():
		var lines: Array = Officers.lines(x[0], x[1])
		eq(lines.size(), Site.plan(x[1])["first"].size())
		var way := Officers.front(x[0])
		var own := Officers.lines(x[0], x[1], 0.0)
		check((lines[0][0] - own[0][0]).dot(way) > 13.0, "towards the enemy")

func test_their_machines_go_in_with_their_foot() -> void:
	for x in _all_sites():
		var m: Dictionary = Mission.from_order(_order("hold", x[0], x[1]))
		var cars: Array = m["groups"].filter(func(g): return g["name"] == "ENEMY WAVE 2 ARMOUR")
		eq(cars.size(), 1)
		eq(cars[0]["units"], ["tanks"])
		check(m["triggers"].any(func(t): return t["then"].any(func(y): return y.get("send", "") == "ENEMY WAVE 2") and t["then"].any(func(y): return y.get("send", "") == "ENEMY WAVE 2 ARMOUR")), "both are sent")
		check(m["names"].has(cars[0]["order"]["place"]), "their line is on the map")
	var goal := Vector2(1400, 1400)
	var groups := {"ENEMY WAVE 1": [1], "ENEMY WAVE 1 ARMOUR": [2]}
	var at := func(foot): return [{"id": 1, "side": 1, "men": [1], "hulls": [], "pos": goal + Vector2(0, foot)}, {"id": 2, "side": 1, "men": [], "hulls": [1], "pos": goal + Vector2(0, 340)}]
	var memory := {}
	eq(Lead.bring_up(memory, groups, at.call(600), goal, 300.0), [], "the foot is far")
	eq(Lead.bring_up(memory, groups, at.call(220), goal, 400.0), ["ENEMY WAVE 1 ARMOUR"], "now together")
	eq(Lead.bring_up(memory, groups, at.call(200), goal, 401.0), [], "said once")
	memory = {}
	Lead.bring_up(memory, groups, at.call(600), goal, 300.0)
	eq(Lead.bring_up(memory, groups, at.call(400), goal, 451.0), ["ENEMY WAVE 1 ARMOUR"], "the foot is pinned down, they go")

func test_their_carriers_do_not_all_come_from_the_side() -> void:
	## Bakhmut, played in Defilade: nine machines came out of the side entry at once, in twenty seconds they and our seven were burnt.
	var order := _order("hold", 0)
	order["attackers"] = [["rifles", "rifles", "mg"], ["at", "tanks"] + ["ifv", "ifv", "ifv", "ifv", "ifv", "ifv", "ifv", "ifv"]]
	var before := JSON.stringify(order)
	var units := {}
	for g in Mission.from_order(order)["groups"]:
		units[g["name"]] = g["units"]
	eq([units["ENEMY WAVE 1 ARMOUR"].size(), units["ENEMY WAVE 2 ARMOUR"].size()], [4, 5])
	check("tanks" in units["ENEMY WAVE 2 ARMOUR"], "the tank stays with the second wave")
	eq(JSON.stringify(order), before, "the order itself is not changed")

func test_the_officers_go_for_the_last_trench() -> void:
	## Moravia, played in Defilade: 25 of ours stood in the camp, five guards sat 33 m away, nobody was sent.
	var goal := Vector2(1700, 1400)
	var man := func(id, side, pos, n, down := 0): return {"id": id, "side": side, "kind": 0, "pos": pos, "hulls": [],
		"men": range(n).map(func(_i): return 1) + range(down).map(func(_i): return Fallen.new())}
	var units := [man.call(1, 0, Vector2(1700, 1400), 5), man.call(2, 0, Vector2(1702, 1395), 5), man.call(8, 1, Vector2(1708, 1439), 0, 2), man.call(9, 1, Vector2(1675, 1423), 5)]
	var memory := {}
	var ids := func(t): return Lead.search(memory, units, [1, 2], [8, 9], goal, t)
	eq(ids.call(300.0), [[1, Vector2(1675, 1423)], [2, Vector2(1675, 1423)]], "at the squad on its feet, not at the wounded")
	eq(ids.call(305.0), [], "they are on their way")
	eq(ids.call(316.0).size(), 2, "the word is repeated")
	units[3]["men"] = range(8)
	eq(ids.call(400.0), [], "not against so many")
	units[3]["men"] = range(3)
	units[0]["pos"] = Vector2(1900, 1400)
	units[1]["pos"] = Vector2(1900, 1400)
	eq(ids.call(500.0), [], "not from far away")

class Fallen:
	var dead := false
	var downed := true
	var surrendered := false

func test_the_ends_of_the_trench_are_cleared() -> void:
	## Silesia, played in Defilade: 76 of ours stood in the place, seven men and nobody else in the trench beside them, for fifteen minutes.
	var steps: Array = Lead.plan(Mission.from_order(_order("take", 0)))
	var garrison := func(g): return 3 if str(g).begins_with("ENEMY HOLDING") else 5
	Lead.due(steps, 200.0, garrison, 30.0)
	check(not Lead.due(steps, 210.0, garrison, 30.0).any(func(s): return s["order"]["do"] == "PURSUE"), "first they gather")
	var told: Array = Lead.due(steps, 235.0, garrison, 30.0).filter(func(s): return s["order"]["do"] == "PURSUE")
	eq(told.size(), 1, "one section goes and finds them")
	check(str(told[0]["order"]["target"]).begins_with("ENEMY HOLDING FORCE"), str(told[0]["order"]))
	var F = load("res://core/gc_finish.gd")
	var m: Dictionary = Mission.from_order({"name": "h", "type": "take", "player": ["rifles"], "enemy": ["rifles"]})
	var mem := {}
	var u := func(side, men): return {"side": side, "kind": 0, "men": men, "hulls": 0}
	F.judge(mem, m, [u.call(0, 75), u.call(1, 60)], 10.0, func(_g): return 5, true)
	check(F.judge(mem, m, [u.call(0, 60), u.call(1, 19)], F.STUCK + 1.0, func(_g): return 5, true)["hands_up"], "shut in for so long they give up")

func test_the_called_come_from_our_own_side() -> void:
	for x in _all_sites():
		for type in ["take", "hold"]:
			var g: Array = Site.gate({"type": type, "side": x[0], "site": x[1]})
			var enemy := Site.spot([1417, 960] if type == "hold" else [1417, 1790], x[0], x[1])
			var ours := Site.spot([1417, 960] if type == "take" else [1417, 1790], x[0], x[1])
			var at := Vector2(g[0], g[1])
			check(at.distance_to(Vector2(ours[0], ours[1])) + 200.0 < at.distance_to(Vector2(enemy[0], enemy[1])), "%s %s: the gate %s is on the enemy's side" % [type, x, g])
			check(g[0] >= Site.LOW and g[0] <= Site.HIGH and g[1] >= Site.LOW and g[1] <= Site.HIGH, "the gate %s lies off the field" % [g])
