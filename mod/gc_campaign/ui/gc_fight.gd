extends Node
## Runs a battle of the campaign as a real Skirmish of Defilade (core/gc_match.gd says what it is made of).
## Starts the match, puts both armies on the field, keeps both sides to their stores, counts who is left.
## No unit gets an order from here: the enemy is led by the game's commander (logistics/rts_commander.gd), ours by the player or, if he only watches, by the same commander.

const Match := preload("../core/gc_match.gd")
const Fort := preload("../core/gc_fort.gd")
const VEHICLE := "res://scripts/vehicles/vehicle.gd"
const SEAT := "res://scripts/logistics/rts_seat.gd"
const ROSTER := "res://scripts/logistics/general_roster.gd"
const OPPONENT := "res://scripts/logistics/rts_opponent.gd"
const SEATS := ["w1", "e1"]
const PARTNER := {16: 17, 7: 8, 14: 15}      # sniper and spotter, mortar and rocket crews
const EACH_FRAME := 12           # men put on the field in one frame: a hundred at once is a hitch of a second

signal said(text: String)
signal refused             # our side ordered what the armies here do not have

var plan := {}
var up := false                  # both armies stand on the field
var time := 0.0                  # seconds of the match
var over := ""                   # "won" | "lost" once the game has its winner
var why := ""
var _api = null
var _g = null
var _todo := []
var _flown := [0, 0]
var _strikes := [0, 0]           # bought and not flown yet
var _earned := {}
var _free := false                # the player has handed the squads over to the officers
var _led := false                 # ... and Defilade is told that no person leads our side (_appoint)
var _own = null                   # the general our side had while the player led it
var _net = null                   # the tests put a session of their own here
var _stood := [0, 0]             # men of each side at the start
var _store := [0.0, 0.0]         # points of the army on the map that the match has not been given yet
var _seen := [{}, {}]            # soldier's instance id -> true, by side
var _first := [{}, {}]           # machines of every arm at the start
var _hulls := [{}, {}]           # hull's instance id -> arm of the map

func _init(api, p: Dictionary) -> void:
	_api = api
	plan = p
	_g = api.get_game()
	set_physics_process(false)

func start(watch := false) -> bool:
	## Past the game's menu, with the config that menu would have made: the district's field and the countries are in it.
	## watch: the commander of Skirmish leads our side too, and the player looks on as in the game's own matches of two commanders: without
	## the fog, the list of buildings and the cards of the squads. In a battle of his own the player keeps all that and can hand the side to the
	## same commander at any moment, and take it back (lead).
	var cfg = _g.get("cfg")
	if not cfg is Object or not _g.has_method("_start_match") or not "seat_bots" in cfg or not "mapgen" in cfg:
		return false
	for k in plan["cfg"]:
		if k in cfg:
			cfg.set(k, plan["cfg"][k])
	cfg.set("seat_bots", {SEATS[0]: Match.GENERAL, SEATS[1]: Match.GENERAL})
	cfg.set("spectator", watch)
	_todo = [_stock, _points, _works, _land]
	var menu = _g.get("tester_menu")          # its START button frees it; while it is there the game shows no panels of a match
	if menu is Node:
		_g.set("tester_menu", null)
		menu.queue_free()
	_g.call("_start_match", cfg)
	set_physics_process(true)
	return true

func net():
	var n = _g.get("supply")
	return n if n is Object and is_instance_valid(n) and n.has_method("balance") else null

func conquest():
	var n = net()
	var q = n.get("rts_conquest") if n != null else null
	return q if q is Object else null

func _ready_to_land() -> bool:
	return conquest() != null and _g.get("rts_commander") is Object and _home(0) != null and _home(1) != null and not men(0).is_empty() and not men(1).is_empty()

func _physics_process(delta: float) -> void:
	if not up:
		if _todo.is_empty():
			up = true
			var panels = _g.get("hud")
			if panels is Object and "ui_on" in panels:          # the menu's own start turns them on after its loading screen
				panels.set("ui_on", true)
			count()
			for t in 2:
				_stood[t] = _seen[t].size()
				for arm in ["tank", "ifv", "artillery"]:
					_first[t][arm] = _hulls[t].values().count(arm)
			said.emit("both armies stand: %d and %d men, %d and %d machines" % [men(0).size(), men(1).size(), hulls(0).size(), hulls(1).size()])
		elif _ready_to_land():
			if _todo[0].call():
				_todo.pop_front()
			count()
		return
	if get_tree().paused:
		return
	time += delta
	_from_the_army()
	_only_ours()
	if _free:
		_let_go(true)          # the squads that have come since
	if _led and _g.get("match_over") == true:
		_appoint(false)        # the screen of the end and the count are the player's
	if over == "" and _g.get("match_over") == true:
		over = "won" if int(_g.get("winner")) == 0 else "lost"
		why = str(_g.call("rts_defeat_reason", 1 if over == "won" else 0)) if _g.has_method("rts_defeat_reason") else ""

# ------------------------------------------------------------------ the start

func _stock() -> bool:
	var n = net()
	for t in 2:
		# The match opens with its own means, as always; they come out of the army's.
		var has := float(n.call("balance", t, 0))
		_store[t] = float(plan["sides"][t]["supply"]) - has
		if _store[t] < 0.0:
			n.call("spend", t, -_store[t], 0)
			_store[t] = 0.0
		n.get("manpower")[t] = float(plan["sides"][t]["pool"])          # every man of the reserve may be called; supplies set the pace
		_earned[t] = float(n.get("earned").get(t, 0.0))
	return true

func _points() -> bool:
	## Whoever defends the district holds its towns when the attack begins.
	var pts = net().get("points")
	if pts is Object:
		for p in pts.get("points"):
			p.set("holder", int(plan["holder"]))
	var q = conquest()
	for t in 2:
		q.get("tickets")[t] = float(plan["sides"][t]["tickets"])
	q.set("start", maxf(float(plan["sides"][0]["tickets"]), float(plan["sides"][1]["tickets"])))
	return true

func _works() -> bool:
	## What was dug and built in the district on the map stands in front of its towns (core/gc_fort.gd).
	var made: Dictionary = plan.get("works", {})
	if int(made.get("dug", 0)) > 0:
		said.emit("works: " + JSON.stringify(Fort.raise(_g, int(plan["holder"]), int(made["dug"]), int(made.get("built", 0)))))
	return true

func _land() -> bool:
	## Men and machines of both armies, some in every frame. true when everybody is there.
	var left := EACH_FRAME
	for t in 2:
		var side: Dictionary = plan["sides"][t]
		if not side.has("queue"):
			side["queue"] = _line_up(side["men"], men(t))
			side["rank"] = 0
			var kinds: Dictionary = load(VEHICLE).get_script_constant_map()["Kind"]
			var i := 0
			for k in side["hulls"]:
				for j in int(side["hulls"][k]):
					_g.call("spawn_rts_vehicle", t, _spot(t, i % 6, 4 + i / 6, 14.0), int(kinds[k]), null)
					i += 1
		while left > 0 and not side["queue"].is_empty():
			var n := int(side["rank"])
			var c := int(side["queue"].pop_front())
			var before := men(t).size() if PARTNER.has(c) else 0
			_g.call("spawn_rts_infantry", t, _spot(t, n % 12, n / 12, 4.0), c)
			if PARTNER.has(c) and men(t).size() > before + 1:          # the game brings the second man of the pair by itself
				side["queue"].erase(PARTNER[c])
			side["rank"] = n + 1
			left -= 1
	return plan["sides"].all(func(s): return s["queue"].is_empty())

static func _line_up(want: Dictionary, there: Array) -> Array:
	## Whom to add to those the match has put on the field by itself: they are ours too, nobody comes on top of the army.
	var all := []
	var rest := want.duplicate()
	while rest.values().any(func(n): return int(n) > 0):        # squads are made of those who stand together: every class in turn
		for c in rest:
			if int(rest[c]) > 0:
				rest[c] = int(rest[c]) - 1
				all.append(int(c))
	for s in there:
		if all.is_empty():
			break
		var c = s.get("cls")
		var i := all.find(int(c.get("kind"))) if c is Object else -1
		all.remove_at(i if i >= 0 else all.size() - 1)
	return all

func _home(t: int):
	var n = net()
	if n != null:
		for f in n.get("fobs"):
			if is_instance_valid(f) and f is Node3D and int(f.get("team")) == t:
				return f.global_position
	return null

func _spot(t: int, column: int, row: int, step: float) -> Vector3:
	## In front of the side's own base, towards the enemy.
	var home: Vector3 = _home(t)
	var on: Vector3 = _home(1 - t) - home
	on.y = 0.0
	on = on.normalized()
	return home + on * (20.0 + step * row) + on.cross(Vector3.UP) * (step * (column - 5.5))

# ------------------------------------------------------------------ while it runs

func _from_the_army() -> void:
	## Lorries and towns bring supplies as in any Skirmish, but out of the stores of the army on the map: once those are empty nothing comes
	## any more. Its men are all there from the start, nobody is born in battle. What comes back for a cancelled order was theirs already.
	var n = net()
	if n == null:
		return
	for t in 2:
		var got := float(n.get("earned").get(t, 0.0))
		if got > float(_earned.get(t, 0.0)):
			_store[t] -= got - float(_earned.get(t, 0.0))
			if _store[t] < 0.0:
				n.call("spend", t, minf(-_store[t], float(n.call("balance", t, 0))), 0)
				_store[t] = 0.0
			_earned[t] = got
		var pool: Array = n.get("manpower")
		pool[t] = minf(float(pool[t]), float(plan["sides"][t]["pool"]) - maxi(0, _seen[t].size() - _stood[t]))

func _only_ours() -> void:
	## A factory makes no tank that the army does not have behind it: such an order is called off and paid back, on both sides.
	var n = net()
	if n == null:
		return
	for t in 2:
		var ready := 0
		for s in ["strikes_ready", "jets_ready", "jdams_ready", "mines_ready", "napalms_ready"]:
			ready += int(n.call(s, t))
		_flown[t] += maxi(0, ready - int(_strikes[t]))
		_strikes[t] = ready
		var rest: Dictionary = plan["sides"][t]["behind"].duplicate()
		rest["strike"] = int(rest["strike"]) - int(_flown[t])
		for f in n.get("facilities"):
			if not is_instance_valid(f) or int(f.get("team")) != t or not f.get("queue") is Array:
				continue
			var i := 0
			while i < f.get("queue").size():
				var arm := Match.arm(int(f.get("queue")[i])) if int(f.get("kind")) != 0 else ""
				if arm == "":
					i += 1
					continue
				if rest.has(arm) and _brought(t, arm) + 1 <= int(rest[arm]):
					rest[arm] = int(rest[arm]) - 1
					i += 1
					continue
				var had := float(n.call("balance", t, 0))
				var paid: float = f.get("queue_paid")[i].x if i < f.get("queue_paid").size() else 0.0
				f.call("cancel_at", i)
				n.call("credit", t, maxf(0.0, had + paid - float(n.call("balance", t, 0))), 0)
				if t == 0:
					refused.emit()
				break          # one in a frame: the queue is another one now

func _brought(t: int, arm: String) -> int:
	## Machines that came after the start.
	if arm == "strike" or not up:
		return 0
	var came: int = _hulls[t].values().count(arm)
	return maxi(0, came - int(_first[t].get(arm, 0)))

func men(t: int) -> Array:
	return _api.get_soldiers().filter(func(s): return is_instance_valid(s) and int(s.get("team")) == t and s.get("dead") != true)

func hulls(t: int) -> Array:
	return (_g.get("vehicles") as Array).filter(func(v): return is_instance_valid(v) and int(v.get("team")) == t and v.get("dead") != true and Match.ARM_OF.has(int(v.get("kind"))))

func count() -> void:
	## Remembers everybody who ever stood on the field.
	for t in 2:
		for s in men(t):
			_seen[t][s.get_instance_id()] = true
		for v in hulls(t):
			_hulls[t][v.get_instance_id()] = Match.ARM_OF[int(v.get("kind"))]

func tally() -> Dictionary:
	count()
	var out := {}
	var n = net()
	for t in 2:
		var alive := men(t)
		var caught: Array = alive.filter(func(s): return s.get("surrendered") == true)
		var hurt: Array = alive.filter(func(s): return s.get("surrendered") != true and (s.get("downed") == true or int(s.get("down_count")) > 0))
		var gear := {}
		for id in _hulls[t]:
			gear.get_or_add(_hulls[t][id], [0, 0])[0] += 1
		for v in hulls(t):
			gear[Match.ARM_OF[int(v.get("kind"))]][1] += 1
		out[["BLUE", "RED"][t]] = {"came": _seen[t].size(), "left": alive.size(), "wounded": hurt.size(), "caught": caught.size(), "hulls": gear, "strikes": _flown[t],
			"supply": _store[t] + (float(n.call("balance", t, 0)) if n != null else 0.0)}
	return out

func score() -> Dictionary:
	## For the line on the screen and the journal: tickets and points of both.
	var q = conquest()
	var pts = net().get("points") if net() != null else null
	var held := [0, 0]
	if pts is Object:
		for p in pts.get("points"):
			if int(p.get("holder")) in [0, 1]:
				held[int(p.get("holder"))] += 1
	return {"tickets": q.get("tickets").duplicate() if q != null else [0, 0], "points": held}

# ------------------------------------------------------------------ who commands

func lead(mine: bool) -> void:
	## The player hands his side to the officers in the middle of his own battle, and takes it back. While they have it, Defilade's commander
	## leads the side as he leads the enemy's: the same general, bases, lorries and reserves. The panels, the fog and the purchases stay the
	## player's (docs/research/07).
	var seat = _script(SEAT)
	var bots = seat.get("bots") if seat != null else null
	if bots is Dictionary:
		if mine:
			bots.erase(0)
		else:
			bots[0] = {0: Match.GENERAL}
			_enlist()
	_appoint(not mine)
	_free = not mine
	_let_go(_free)

func _script(path: String):
	var s = load(path) if ResourceLoader.exists(path) else null
	return s if s is Script else null

func _enlist() -> void:
	## The roster of generals deals a character to every side a commander leads when the match is made; ours gets the enemy's, so that the same
	## general plays both. The picture of the enemy and the opponent are made by Defilade for both sides; ours are made here only if they are not.
	var roster = _script(ROSTER)
	for k in ["_deal", "_seated", "_sheet"]:
		var of = roster.get(k) if roster != null else null
		if of is Dictionary and of.has(1) and not of.has(0):
			of[0] = of[1].duplicate(true) if of[1] is Dictionary else of[1]
	var c = _g.get("rts_commander")
	if not c is Object or not c.get("opponents") is Dictionary or c.get("opponents").has(0) or not c.has_method("_make_picture"):
		return
	var pic = c.call("_make_picture", 0)
	if pic is Object and not c.get("pictures").has(0):
		c.get("pictures")[0] = pic
	var foe = load(OPPONENT).new()
	foe.call("setup", _g, net(), 0, c.get("pictures").get(0))
	c.get("opponents")[0] = foe

## Who leads a side is written down when a match is made, in the session of Defilade's network game, which a match on one computer has too:
## core/net.gd, static `session`, `human_sides` by side. Main.human_team(side) reads it, and everything else asks Main: the commander
## (runs), the seats (rts_seat.person), the roster of generals.
const NET := "res://scripts/core/net.gd"

func _session():
	var n = _script(NET)
	var s = _net if _net != null else (n.get("session") if n != null else null)
	if not s is Object or not is_instance_valid(s) or not s.get("human_sides") is Array:
		return null
	var who: Array = s.get("human_sides")
	return s if who.size() > 0 and who[0] is bool else null

func _appoint(on: bool) -> void:
	## While the officers have our side, Defilade hears that no person leads it. The commander thinks between the physics steps, so it hears
	## that all the time and not only in a step. It is the truth again whenever the player takes the side back, the match is over, or this
	## node goes (any way out of a battle frees it). If another version of Defilade keeps the answer elsewhere, nothing is touched and all is as
	## before: the officers lead the squads only.
	var s = _session()
	_led = on and s != null
	if s != null:
		s.get("human_sides")[0] = not _led
	var c = _g.get("rts_commander") if _g != null else null
	var kinds = c.get("generals") if c is Object else null
	if not kinds is Dictionary:
		return
	if _led and kinds.get(1) is Object and kinds[1].has_method("copy"):
		if _own == null:
			_own = kinds.get(0)
		kinds[0] = kinds[1].call("copy")          # the enemy's general, not the one a person's side is given for its advice
	elif not _led and _own != null:
		kinds[0] = _own
		_own = null

func _exit_tree() -> void:
	if _led:
		_appoint(false)

func _let_go(free: bool) -> void:
	for list in [_g.get("squads"), _g.get("vehicles")]:
		for x in list if list is Array else []:
			if is_instance_valid(x) and "player" in x and int(x.get("team")) == 0 and bool(x.get("player")) == free:
				x.set("player", not free)
				if free and x.get("members") is Array:          # everybody a person's side is given keeps an order of his own to stand where he is, and
					for man in x.get("members"):                 # the officers' order to the squad moves only those without one: the rest stayed at the base
						if is_instance_valid(man) and man.get("order_at") is Vector3:
							man.set("order_at", Vector3.INF)
