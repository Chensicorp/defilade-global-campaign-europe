extends "res://tests/gc_test.gd"
## A battle as a match of Defilade: both sides bring and pay what their armies have.

const Match := preload("res://core/gc_match.gd")
const Purse := preload("res://core/gc_purse.gd")
const State := preload("res://core/gc_battle_state.gd")
const Machines := preload("res://core/gc_machines.gd")
const Campaign := preload("res://core/gc_campaign.gd")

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
	var b: Dictionary = c.world.pending_battles[0]
	c.world.factions["EAST"]["stock"]["supply"] = 200.0
	b["defender"] = "EAST"          # the country has none of its own here
	for id in b["defenders"]:
		c.world.armies[id]["faction"] = "EAST"
	return [c, b]

func _side(who: Dictionary, came: int, left: int, supply: float) -> Dictionary:
	var gear := {}
	for k in ["tank", "ifv", "artillery"]:
		if int(who.get(k, 0)) > 0:
			gear[k] = [int(who[k]), int(who[k])]
	return {"came": came, "left": left, "wounded": 0, "caught": 0, "hulls": gear, "supply": supply}

func test_a_third_stands_there_and_the_rest_waits() -> void:
	var x := _battle()
	var order: Dictionary = x[1]["order"]
	var p := Match.plan(x[0].world, x[1], order, [0, 1])
	for i in 2:
		var who: Dictionary = order["force"][["player", "enemy"][i]]
		var first: int = p["sides"][i]["men"].values().reduce(func(a, b): return a + b, 0)
		check(first * 3 >= State.men_in(who) and first <= State.men_in(who), "a vanguard: %d of %d" % [first, State.men_in(who)])
		check(first + int(p["sides"][i]["pool"]) >= State.men_in(who), "nobody of the order is lost on the way")
		check(first + int(p["sides"][i]["pool"]) >= State.men_in(who) and int(p["sides"][i]["behind"]["tank"]) >= int(who.get("tank", 0)) - ceili(int(who.get("tank", 0)) / 3.0), "nor a tank")
	eq(p["holder"], 1, "in our attack they hold the towns")
	eq(p["sides"][1]["supply"], 200.0 * Purse.POINTS, "they live on their own stores")
	check(p["sides"][1]["supply"] < p["sides"][0]["supply"], "and those are smaller here")
	eq(p["sides"][0]["supply"], floorf(x[0].world.factions["WEST"]["stock"]["supply"] * Purse.POINTS), "all our stores, no limit of ours")

func test_a_home_guard_has_no_stores_but_something_to_build_with() -> void:
	var x := _battle()
	x[1]["defender"] = ""
	eq(Match.plan(x[0].world, x[1], x[1]["order"], [0, 1])["sides"][1]["supply"], Match.GUARD, "a town that stands for itself")

func test_a_district_is_always_the_same_field() -> void:
	var w = _battle()[0].world
	eq(Match.code(w, "poland_n"), Match.code(w, "poland_n"), "twice the same")
	check(Match.code(w, "poland_n") != Match.code(w, "pomerania"), "another district, another field")
	var r := RegEx.create_from_string("^(A2-[0-2]C[0-8]T-R[0-2]L[0-2]|[WD]2-[0-2]C[0-8]T-R[0-2])H[0-2]W[0-2]-F-[0-9A-Z]{5}$")
	for id in w.regions:
		check(r.search(Match.code(w, id)) != null, "a code of the generator: " + Match.code(w, id))

func test_every_side_of_an_attack_has_its_field() -> void:
	var x := _battle()
	var w = x[0].world
	var fields := {}
	for side in 4:
		var o: Dictionary = x[1]["order"].duplicate(true)
		o["side"] = side
		var p := Match.plan(w, x[1], o, [0, 1])
		eq(p["cfg"]["mapgen"], Match.code(w, x[1]["region"], side))
		fields[p["cfg"]["mapgen"]] = p["cfg"]["map_seed"]
		eq(p["cfg"]["mapgen"].split("-")[1], Match.code(w, x[1]["region"]).split("-")[1], "as many towns from every side")
	eq(fields.size(), 4, "four sides, four fields")

func test_the_weather_and_the_hour_of_the_map_reach_the_match() -> void:
	var x := _battle()
	var o: Dictionary = x[1]["order"].duplicate(true)
	o["field"] = {"weather": "fog", "hour": 19.0}
	var p := Match.plan(x[0].world, x[1], o, [0, 1])
	eq([p["sky"], p["hour"]], ["fog", 19.0])
	o["field"] = {}
	p = Match.plan(x[0].world, x[1], o, [0, 1])
	eq([p["sky"], p["hour"]], ["clear", 12.0], "a battle of an older save")
	var weather = x[0].sim.weather
	var seen := {}
	for id in x[0].world.regions:
		eq(weather.hour(id), weather.hour(id), "twice the same")
	for t in 200:
		x[0].world.turn = t
		seen[weather.hour("poland_n")] = int(seen.get(weather.hour("poland_n"), 0)) + 1
	eq(seen.size(), 3, "morning, day and evening")
	check(seen[12.0] > 110 and seen[12.0] < 170, "by day mostly: %d of 200" % seen[12.0])

func test_both_pay_for_what_they_called() -> void:
	var x := _battle()
	var w = x[0].world
	var b: Dictionary = x[1]
	var order: Dictionary = b["order"]
	var p := Match.plan(w, b, order, [0, 1])
	var ours: Dictionary = order["force"]["player"].duplicate()
	var theirs: Dictionary = order["force"]["enemy"].duplicate()
	var t := {"BLUE": _side(ours, State.men_in(ours) + 10, 20, p["sides"][0]["supply"] - 600.0), "RED": _side(theirs, State.men_in(theirs), 5, p["sides"][1]["supply"] - 300.0)}
	var had := [float(w.factions["WEST"]["stock"]["supply"]), float(w.factions["EAST"]["stock"]["supply"])]
	var out := Match.result(p, order, t, {"outcome": "won", "why": "tickets", "seconds": 700.0})
	x[0].bridge.apply_result(b, out)
	eq(w.factions["WEST"]["stock"]["supply"], had[0] - 20.0, "600 points are 20 supplies")
	eq(w.factions["EAST"]["stock"]["supply"], had[1] - 10.0, "they pay as well")
	eq(int(order["men"]["player"]), State.men_in(ours) + 10, "ten men called are ten men")
	eq(b["winner"], "WEST", "won")
	check(int(b["attacker_people_lost"]) > 0 and int(b["defender_people_lost"]) > 0, "both have lost men")

func test_what_an_order_takes() -> void:
	eq(Match.arm(12), "tank", "a T-90")
	eq(Match.arm(Match.MECH), "ifv", "a carrier with its riders")
	eq(Match.arm(24), "", "a digger belongs to no arm of the map")
	eq(Match.arm(200), "strike", "an air strike")
	eq(Match.arm(201), "none", "and nothing nuclear")

class Man extends Node:
	var order_at := Vector3(1, 0, 1)

class Squad extends Node:
	var team := 0
	var player := true
	var members := []

class General extends RefCounted:
	var name := ""
	func copy(): var x = General.new(); x.name = name; return x

class Commander extends Node:
	var generals := {}

class Session extends Node:
	var human_sides := [true, false]

class Field extends Node:
	var squads := []
	var vehicles := []
	var rts_commander = null
	var match_over := false

class Door extends RefCounted:
	var field
	func get_game(): return field

func test_the_officers_think_all_battle_and_the_whole_squad_goes() -> void:
	var door := Door.new()
	door.field = Field.new()
	var q := Squad.new()
	var man := Man.new()
	q.members = [man]
	door.field.squads = [q]
	var f = load("res://ui/gc_fight.gd").new(door, {})
	f._let_go(true)
	eq(q.player, false, "the squad is the officers'")
	eq(man.order_at, Vector3.INF, "nobody keeps an order of his own to stay behind")
	man.order_at = Vector3(2, 0, 2)
	f._let_go(true)
	eq(man.order_at, Vector3(2, 0, 2), "what the officers have told him since is left alone")
	for x in [f, q, man, door.field]: x.free()

func test_the_officers_get_the_commander_of_the_enemy_and_give_him_back() -> void:
	var door := Door.new()
	door.field = Field.new()
	var c := Commander.new()
	var mine := General.new()
	mine.name = "creative"
	var his := General.new()
	his.name = "gambit"
	c.generals = {0: mine, 1: his}
	door.field.rts_commander = c
	var q := Squad.new()
	door.field.squads = [q]
	var ses := Session.new()
	var f = load("res://ui/gc_fight.gd").new(door, {})
	f._net = ses
	f.lead(false)
	eq(ses.human_sides, [false, false], "Defilade hears that no person leads our side")
	eq(c.generals[0].name, "gambit", "and the enemy's general plays it")
	eq(q.player, false, "the squads are his")
	f.lead(true)
	eq(ses.human_sides, [true, false], "the player has the side again")
	check(c.generals[0] == mine, "with the general he had")
	eq(q.player, true, "and the squads")
	f.lead(false)
	door.field.match_over = true
	f._appoint(false)          # what _process does when the match is over
	eq(ses.human_sides, [true, false], "the end of the battle is the player's")
	f.lead(false)
	f._exit_tree()
	eq(ses.human_sides, [true, false], "and so is any way out of it")
	ses.human_sides = []
	f.lead(false)
	eq([f._led, q.player], [false, false], "another Defilade: nothing is touched, the officers lead the squads as before")
	f._net = null
	f.lead(true)
	f.lead(false)
	eq([f._led, q.player], [false, false], "no session at all: the same")
	for x in [f, c, q, ses, door.field]: x.free()

func test_the_tickets_follow_the_whole_armies() -> void:
	eq(Match.tickets([100.0, 100.0]), [100.0, 100.0], "even")
	eq(Match.tickets([150.0, 100.0]), [150.0, 100.0], "half as strong again")
	eq(Match.tickets([90.0, 900.0]), [100.0, 200.0], "never more than twice")
	var x := _battle()
	var w = x[0].world
	var b: Dictionary = x[1]
	var has: Array = Match.armies(w, b, "WEST")
	var back: Array = Match.armies(w, b, "EAST")
	eq(has, [back[1], back[0]], "both staffs count alike")
	var p := Match.plan(w, b, b["order"], [0, 1])
	eq([p["sides"][0]["tickets"], p["sides"][1]["tickets"]], Match.tickets(has), "the match gets them")
	check(p["sides"][0]["tickets"] != p["sides"][1]["tickets"], "these two are not even")
