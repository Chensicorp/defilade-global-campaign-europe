extends "res://tests/gc_test.gd"
## What stands behind the player in a battle, and what of it leaves the map.

const Campaign := preload("res://core/gc_campaign.gd")
const Purse := preload("res://core/gc_purse.gd")
const Mission := preload("res://core/gc_mission.gd")
const State := preload("res://core/gc_battle_state.gd")
const Machines := preload("res://core/gc_machines.gd")

func _battle() -> Array:
	var c = Campaign.new()
	c.new_game("res://data", "scenario_europe.json", 5, "WEST")
	c.tactical_battles = true
	c.every_skirmish = true
	var a: Dictionary = c.world.armies_in("pomerania", "WEST")[0]
	a["units"] = {"rifles": 40, "mg": 6, "at": 6}
	a["strength"] = 1.0
	a.erase("people")
	Machines.put(a, "tank", 60)
	Machines.put(a, "ifv", 60)
	c.world.factions["EAST"]["ai"] = false
	c.world.factions["WEST"]["stock"]["supply"] = 4000.0
	c.step([{"kind": "move", "army": a["id"], "to": "poland_n"}])
	return [c, c.world.pending_battles[0], a]

func test_the_purse_is_what_the_map_has() -> void:
	var x := _battle()
	var c = x[0]
	var p := Purse.of(c.world, x[1], "WEST")
	eq(p["supply"], Purse.MOST, "a full store fills the purse")
	eq(p["strikes"], 3, "two middle strikes and a deep one")
	var have := State.available(c.world, x[1]["attackers"])
	var sent: Dictionary = x[1]["order"]["force"]["player"]
	for k in have:
		eq(int(p["behind"].get(k, 0)) + int(sent.get(k, 0)), int(have[k]), "nobody is counted twice: " + k)
	c.world.factions["WEST"]["stock"]["supply"] = 60.0
	p = Purse.of(c.world, x[1], "WEST")
	eq(p["strikes"], 1, "one strike is all the stores can pay")
	eq(p["supply"], 300.0, "and ten supplies are left")

func test_only_what_is_there_can_be_called() -> void:
	var behind := {"rifles": 2, "tank": 1, "ifv": 3}
	var rest := Purse.left(behind, ["ifv", "tanks"])
	eq(rest, {"rifles": 1, "tank": 0, "ifv": 2}, "the riders are ours too")
	check(Purse.can(rest, "ifv") and not Purse.can(rest, "tanks") and not Purse.can(rest, "mg"), "the panel follows")
	check(Purse.can({}, "digger") and not Purse.can(behind, "heli"), "a digger is no arm, a gunship nobody has")

func test_a_big_attack_leaves_room_for_the_reserve() -> void:
	eq(Purse.room(120, 75), 200, "the biggest army of Defilade's own lobby")
	eq(Purse.room(30, 20), 200, "a small battle has it too")
	eq(Purse.room(180, 100), 240, "and always some squads more than what came")
	eq(Purse.room(190, 240), 210, "but both sides together no more than the game allows on a map")
	eq(Purse.room(260, 240), 260, "an army is never bigger than its limit")

func test_a_battle_with_a_rear_has_the_economy() -> void:
	var x := _battle()
	var order: Dictionary = x[1]["order"]
	check(Mission.from_order(order)["rules"]["leave_out"].has("economy"), "no purse, no economy")
	order["purse"] = Purse.of(x[0].world, x[1], "WEST")
	var out: Array = Mission.from_order(order)["rules"]["leave_out"]
	check(not out.has("economy") and not out.has("reserve") and out.has("air"), "economy and reserve on")

func test_the_called_and_the_spent_leave_the_map() -> void:
	var x := _battle()
	var c = x[0]
	var b: Dictionary = x[1]
	var order: Dictionary = b["order"]
	var tanks := int(Machines.of(x[2])["tank"])
	var men := int(order["men"]["player"])
	var sent := int(order["battle"]["player"].get("tank", 0))
	var field := int(order["force"]["player"].get("tank", 0))
	c.submit_result("poland_n", {"outcome": "won", "men_left": {"BLUE": men, "RED": 0}, "men_start": {"BLUE": men + 10, "RED": 5},
		"gear": {"BLUE": {"tank": [field + 2, field]}, "RED": {}}, "called": ["rifles", "rifles", "tanks", "tanks"], "points": 3500.0, "strikes": 3})
	eq(int(order["men"]["player"]), men + 10, "two squads more in the battle")
	eq(int(order["battle"]["player"]["tank"]), mini(tanks, sent + 6), "two tanks of the field are six of the map")
	eq(b["spent"], {"supply": 117 + 150, "strikes": 3}, "points and strikes in supplies")
	eq(int(b["attacker_machines_lost"]["tank"]), 6, "both burnt")
	eq(int(b["attacker_people_lost"]), 100, "ten men of the field")
	check(float(c.world.factions["WEST"]["strikes"]["mid"]) < 2.0, "the strikes are gone")

func test_who_digs_and_where() -> void:
	const Officers := preload("res://ui/gc_officers.gd")
	eq(Officers.who_digs("hold", true, false), [], "the player digs himself")
	eq(Officers.who_digs("hold", false, false), [["ours", 0, 0]], "his officers do it for him")
	eq(Officers.who_digs("take", true, true), [["theirs", 1, 0]], "the enemy digs in where he stands")
	eq(Officers.who_digs("take", false, true).size(), 2, "and we dig in on what we took")
	eq(Officers.who_digs("delay", false, false), [], "nobody digs who is leaving")
	var north := Officers.line(0)
	var south := Officers.line(2)
	check(north[2].y < 1640 - 1400 and south[2].y > 1640 - 1400, "before the place, towards the enemy")
	check(Officers.front(0).is_equal_approx(Vector2(0, -1)) and Officers.front(1).is_equal_approx(Vector2(1, 0)), "it looks at him")

func test_the_reserve_of_the_country_comes_too() -> void:
	var x := _battle()
	var c = x[0]
	var w = c.world
	var a: Dictionary = x[2]
	w.factions["WEST"]["stock"]["manpower"] = 1000.0
	var p := Purse.of(w, x[1], "WEST")
	eq(p["behind"]["fresh"], Purse.FRESH, "men of the reserve, but not all of them")
	eq(Purse.of(w, x[1], "WEST", func(_a): return 0.0)["behind"].get("fresh", 0), 0, "nobody passes a cut road")
	var order: Dictionary = x[1]["order"]
	order["force"]["player"] = State.available(w, [a["id"]])        # everybody is in already
	var before := Machines.men_of(a)
	Purse.spend(w, x[1], "WEST", {"called": ["rifles"], "points": 100.0, "strikes": 0})
	eq(Machines.men_of(a) - before, 1000 - int(w.factions["WEST"]["stock"]["manpower"]), "whoever leaves the reserve is in the army")
	check(Machines.men_of(a) > before, "and somebody did")

func test_a_line_to_a_lost_cursor_is_not_drawn() -> void:
	var Rear = load(get_script().resource_path.get_base_dir() + "/../ui/gc_rear.gd")
	var near := [Vector3(-451.0, 0.0, 901.0), Vector3(20.0, 0.0, 240.0), "1 VEHICLE", false, 1]
	var lost := [Vector3(-451.0, 0.0, 901.0), Vector3(-59470172.0, 0.0, 59470812.0), "1 VEHICLE GETS OUT HERE", true, 1]
	var endless := [Vector3(INF, 0.0, INF), Vector3(20.0, 0.0, 240.0), "", false, 0]
	eq(Rear.near_lines([near, lost, endless]), [near], "only the line on the field is left")
