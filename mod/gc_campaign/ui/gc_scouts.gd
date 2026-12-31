extends RefCounted
## The drones in a running battle: units/recon_team.gd (drone_go, drone_up, drone_can_go), weapons/scout_drone.gd (seen) and
## units/drone_operator.gd (ready_to_launch, attack_target). Our scout drones are flown here; the strike drones of both sides are sent here in our attacks.
## Nothing is known here but what a drone in the air sees; who flies where is decided in core/gc_drones.gd.

const Drones := preload("../core/gc_drones.gd")
const Layout := preload("../core/gc_layout.gd")
const Site := preload("../core/gc_site.gd")
const CENTRE := 1400.0           # a mission counts metres from the corner of the map, the scene from its middle
const SIGHT := 100.0             # metres a scout drone sees (weapons/scout_drone.gd SIGHT)
const EVERY := 1.0
const FIND_EVERY := 10.0         # seconds between two looks through the scene for pairs and drones

var known := {}                  # man -> [place, when]
var flown := 0
var struck := [0, 0]             # strike drones sent, ours and theirs
var _memory := {}
var _strikes := {}
var _operators := []
var _teams := []
var _drones := []
var _next := 0.0
var _find := 0.0

static func _is(n, file: String) -> bool:
	var s = n.get_script()
	return s != null and s.resource_path.get_file().get_basename() == file

func _look_for(game) -> void:
	_teams = []
	_drones = []
	_operators = []
	for n in game.get_tree().root.find_children("*", "", true, false):
		if _is(n, "recon_team") and int(n.get("team")) == 0 and n.has_method("drone_go"):
			_teams.append(n)
		elif _is(n, "scout_drone"):
			_drones.append(n)
		elif _is(n, "drone_operator"):
			_operators.append(n)

func tick(game, order: Dictionary, officers: bool, t: float) -> Array:
	## Lines for the log. The drones look whoever commands; the officers fly them only while they lead.
	var out := []
	if t < _next or order.has("sortie") or not game is Node:
		return out
	_next = t + EVERY
	if t >= _find:
		_find = t + FIND_EVERY
		_look_for(game)
	_teams = _teams.filter(func(n): return is_instance_valid(n))
	_drones = _drones.filter(func(n): return is_instance_valid(n))
	_operators = _operators.filter(func(n): return is_instance_valid(n) and is_instance_valid(n.get("body")))
	if officers:
		var pairs := []
		for n in _teams:
			var man = n.get("spotter")
			if not is_instance_valid(man) or not _stands(man):
				continue
			pairs.append({"id": n.get_instance_id(), "pos": _map(man.global_position), "up": n.call("drone_up") == true, "can": n.call("drone_can_go") == true})
		var take: bool = str(order.get("type", "")) == "take"
		var site: Dictionary = order.get("site", {})
		for x in Drones.fly(_memory, pairs, Drones.looks(Site.plan(site), take, int(order.get("side", 0)), site, Layout.at), t):
			if instance_from_id(x[0]).call("drone_go", Vector3(x[1].x - CENTRE, 0.0, x[1].y - CENTRE)) == true:
				flown += 1
				_find = 0.0          # its node is new after the first start
				out.append("the scout drone looks at %s" % x[1])
	if str(order.get("type", "")) == "take":       # in a defence Defilade's general (gc_mission.gd "general") sends the strike drones of both sides himself
		out.append_array(_strike(game, officers, t))
	for n in _drones:
		if int(n.get("team")) != 0:
			continue
		var seen = n.get("seen")
		if not seen is Dictionary:
			continue
		var men := []
		for id in seen:
			var man = seen[id]
			if man is Object and is_instance_valid(man) and man.get("cls") is Object:
				men.append({"id": id, "kind": int(man.get("cls").get("kind")), "pos": _map(man.global_position), "alive": _stands(man)})
		var before := known.size()
		Drones.remember(known, men, t)
		if known.size() > before:
			out.append("the drone has seen %d anti-tank men by now" % known.size())
	return out

func _strike(game, officers: bool, t: float) -> Array:
	var marks := []
	var by_id := {}
	for n in _drones:
		var side := int(n.get("team"))
		var seen = n.get("seen")
		if seen is Dictionary:
			for id in seen:
				var man = seen[id]
				if man is Object and is_instance_valid(man) and man.get("cls") is Object and int(man.get("cls").get("kind")) in Drones.TARGETS \
						and int(man.get("team")) != side and _stands(man) and man.get("seated") != true:
					marks.append({"id": man.get_instance_id(), "side": int(man.get("team")), "pos": _map(man.global_position), "car": false})
					by_id[man.get_instance_id()] = man
		if n.get("airborne") != true or not game.get("vehicles") is Array:
			continue
		for car in game.get("vehicles"):
			if is_instance_valid(car) and car.get("dead") != true and int(car.get("team")) in [0, 1] and int(car.get("team")) != side \
					and _map(car.global_position).distance_to(_map(n.global_position)) <= SIGHT:
				marks.append({"id": car.get_instance_id(), "side": int(car.get("team")), "pos": _map(car.global_position), "car": true})
				by_id[car.get_instance_id()] = car
	var crews := []
	for n in _operators:
		var body = n.get("body")
		var side := int(body.get("team"))
		if (side == 1 or officers) and _stands(body) and n.get("auto_enabled") == true and n.call("ready_to_launch") == true:
			crews.append({"id": n.get_instance_id(), "side": side, "pos": _map(body.global_position)})
	var out := []
	for x in Drones.strike(_strikes, crews, marks, t):
		var n = instance_from_id(x[0])
		var side := int(n.get("body").get("team"))
		var said = n.call("attack_target", by_id[x[1]])
		struck[side] += 1
		out.append("a strike drone of %s goes for %s (%s)" % [["ours", "theirs"][side], by_id[x[1]].get_script().resource_path.get_file(), said])
	return out

static func _stands(man) -> bool:
	return man.get("dead") != true and man.get("downed") != true and man.get("surrendered") != true

func posts(t: float) -> Array:
	return Drones.posts(known, t)

static func _map(p: Vector3) -> Vector2:
	return Vector2(p.x + CENTRE, p.z + CENTRE)
