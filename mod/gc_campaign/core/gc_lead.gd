extends RefCounted
## Who does what in our attack while the player leaves the command to his officers. The orders are Defilade's own mission orders
## (mission_system.give), the squads carry them out by the game's AI. The game gives them even while the player has full control,
## and only then its general does not march idle squads to points a kilometre away.

## Steps marked "march" count their time from the moment the officers take over: the player commands first, and whoever hands over after
## five minutes must not see the machines drive off alone because "their time has come".

const Prep := preload("gc_prep.gd")
const Drones := preload("gc_drones.gd")
const FOOT_AFTER := 5.0
const FOLLOW := 420.0           # metres: half of the foot is so near, now the armour drives to its line; it needs a third of their time
const FOLLOW_AT := 150.0        # ... or so late
const CLOSE := 190.0            # metres: half of the foot has come level with the armour, now all of them go in at once
const TOGETHER_AT := 330.0      # ... or so late, if the foot is pinned down on the way
const FIRE_AFTER := 5.0
const SHELLS := [[450.0, 120.0], [300.0, 200.0]]        # a fire mission is over in 75 s: [the foot is so near, or so late]
const SHELLS_AGAIN := 80.0      # the last one is repeated while the foot lies in front of the trench: two missions left the guns idle for the five minutes that decided it
const LOAD := 3                 # fire missions; after the fourth a mortar is empty and walks off, one ended 1800 m away (Dobruja)
const APART := 120.0            # nobody shells a place his own men have reached
const LIFT := 200.0             # metres: a machine of ours so near, and the guns stop. A fire mission of howitzers does not end by itself: they shelled the place from 2:40 to 7:10, our tanks had stood in it since 4:50, and 6 of our machines in 11 battles were burnt by our own shells
const LIFT_AGAIN := 40.0
const GATHER := 480.0           # metres from the place: out of reach of tanks dug in there (they hit ours at 405 and less)
const ABREAST := 370.0
const APART_BY := 30.0          # metres between two machines
const WIDEST := 360.0           # metres: twenty machines stand closer together, or the last ones would come up beside the field
const GATHERED := 30.0
const GATHER_MOST := 60.0       # seconds: then without the last one
const TOLD_AGAIN := 15.0
const CALLED_NEAR := 60.0       # metres from the line of fire: this one has come up
const CALLED_WAIT := 75.0       # seconds the first one waits for the others: they need about 100 s from the edge, called 5 s apart
const ON_BOARD := 25.0
const FEW := 4                  # so many defenders left: somebody has to go and get them, or the place is never taken
const THERE := 60.0             # metres: half of the foot stands in the place, now the ends of the trench are cleared, however many sit there
const HUNT_FROM := 30.0         # seconds after that
const HUNT_NEXT := 40.0         # seconds before the next group joins the search
const HUNT_AGAIN := 90.0
const HOME_AGAIN := 25.0
const RAID_AFTER := 15.0        # the mortar first: a rush without fire loses everybody. At 45 s, right for a way of 180 m, its last shell fell half a minute before they were there (Moravia, 28 went, 8 came home)
const RAID_APART := 90.0        # they lie down 100 m from the camp; until they are nearer the mortar goes on
const RUSH := 2.0               # so many times as many as the guards: they stop shooting it out from 110 m and go in (Dobruja: 25 lay in front of six for four minutes, until the reserve came)
const RUSH_FROM := 135.0        # metres
const RUSH_AGAIN := 75.0
const HOME_AFTER := 390.0       # their reserve sets out after 5:30 and is there two minutes later (45 s more than from 180 m: that long is the way now)

static func plan(mission: Dictionary) -> Array:
	## [{group, at (seconds), order}] for the groups with an `auto` order and for the guns behind them.
	var out := []
	var goal := ""
	for g in mission.get("groups", []):
		if g["name"] == "OUR RAIDERS":
			var mortar: bool = mission["groups"].any(func(x): return x["name"] == "OUR MORTAR")
			if mortar:
				out.append({"group": "OUR MORTAR", "at": FIRE_AFTER, "march": true, "apart": RAID_APART, "again": SHELLS_AGAIN, "times": LOAD, "order": {"do": "FIRE MISSION", "place": "CAMP"}})
			out.append({"group": g["name"], "at": RAID_AFTER if mortar else 0.0, "march": true, "order": g["auto"].duplicate()})
			# Two guards in a hole kept a raid open for nine minutes: the last ones have to be found.
			out.append({"group": g["name"], "few": "GUARDS", "until": HOME_AFTER, "odds": RUSH, "again": RUSH_AGAIN, "order": {"do": "PURSUE", "target": "GUARDS"}})      # the trench assault of an attack brought them no nearer than this (Moravia, 12 of 28 came home)
			# Donetsk: two squads went home, the others lay down in front of the reserve and shot back until the time was up. Sudzha: told once,
			# they stayed four minutes in the empty camp. So the word is repeated, from the moment the camp is empty.
			out.append({"group": g["name"], "at": HOME_AFTER, "or_dead": "GUARDS", "again": HOME_AGAIN, "order": {"do": "WITHDRAW", "place": "HOME"}})
			return out
	for g in mission.get("groups", []):
		if g["side"] != "PLAYER" or g.get("auto", {}).get("do", "") != "ATTACK":
			continue
		goal = str(g["auto"]["place"])
		if g["units"].all(func(u): return u in ["tanks", "ifv"]) and mission.get("names", {}).has("FIRE LINE"):
			# Sent in alone they burn first (Kharkiv, 79 against 51: 7 and 14 of 16 machines); kept back until the defence is worn down, the foot
			# pays for it (53 of 79 men). All together from a line 180 m away they broke 33 defenders in half a minute.
			# The place of SUPPORT BY FIRE is where they stand, not what they shoot at.
			# From 680 m they would stand there alone for two minutes, so they set off when the foot has covered a part of its way.
			out.append({"group": g["name"], "at": FOLLOW_AT, "close": FOLLOW, "march": true, "order": {"do": "SUPPORT BY FIRE", "place": "FIRE LINE"}})
			out.append({"group": g["name"], "at": TOGETHER_AT, "close": CLOSE, "march": true, "order": g["auto"].duplicate()})
		elif g["name"] == "OUR RIGHT" and mission.get("names", {}).has("THE WAY ROUND"):
			# One section goes round, out of reach of their rifles, and comes in from the side together with the others.
			out.append({"group": g["name"], "at": FOOT_AFTER, "march": true, "order": {"do": "MOVE", "place": "THE WAY ROUND"}})
			out.append({"group": g["name"], "at": TOGETHER_AT, "close": CLOSE, "march": true, "order": g["auto"].duplicate()})
		else:
			out.append({"group": g["name"], "at": FOOT_AFTER, "march": true, "order": g["auto"].duplicate()})
	if out.is_empty():
		return _defence(mission)
	if not out.any(func(s): return s.has("close")):
		for s in out:
			s["at"] = 0.0          # nobody to wait for
	var hunters := []
	for s in out.filter(func(x): return x["order"]["do"] == "ATTACK"):
		if not s["group"] in hunters:
			hunters.append(s["group"])
	var garrison: Array = mission.get("groups", []).map(func(g): return g["name"]).filter(func(x): return str(x).begins_with("ENEMY HOLDING FORCE"))
	for i in hunters.size():
		# One group told once lay down in front of the last tank until its cartridges were gone (Donetsk): the others follow, and the word is repeated.
		out.append({"group": hunters[i], "few": "ENEMY HOLDING FORCE", "all": garrison, "wait": HUNT_NEXT * i, "again": HUNT_AGAIN, "order": {"do": "PURSUE", "target": "ENEMY HOLDING FORCE"}})
	for g in mission.get("groups", []):
		if g["name"] == Drones.OURS:
			out.append({"group": g["name"], "at": 0.0, "march": true, "order": g["auto"].duplicate()})
		if goal != "" and g["name"] == "OUR GUNS":
			for x in SHELLS:
				out.append({"group": g["name"], "at": x[1], "close": x[0], "apart": APART, "march": true, "order": {"do": "FIRE MISSION", "place": goal}})
			out[-1]["again"] = SHELLS_AGAIN
			if against_tanks(mission) and mission.get("names", {}).has("OUR GUNS PIT"):
				out.append({"group": g["name"], "lift": true, "again": LIFT_AGAIN, "order": {"do": "HOLD", "place": "OUR GUNS PIT"}})
	if against_tanks(mission):
		for s in out:
			if s["order"]["do"] == "SUPPORT BY FIRE":
				s["abreast"] = true
	return out

static func against_tanks(mission: Dictionary) -> bool:
	## Only then the machines come up side by side and the guns stop for them. Without tanks there silent guns brought nothing in six battles,
	## so that attack is the one of 1.2.0, order for order.
	return mission.get("groups", []).any(func(g): return str(g["name"]).begins_with("ENEMY HOLDING FORCE") and g["units"].has("tanks"))

static func near_the_shells(units: Array, goal: Vector2) -> bool:
	return units.any(func(u): return int(u.get("side")) == 0 and int(u.get("kind")) in [5, 6] and u.get("pos") is Vector2 and u.get("hulls") is Array and not u.get("hulls").is_empty() \
		and goal.distance_to(u.get("pos")) < LIFT)

static func abreast(memory: Dictionary, units: Array, ids: Array, goal: Vector2, line: Vector2, t: float) -> Array:
	## [[unit id, place]]: against dug-in tanks our machines gather out of their reach and then come up to the line side by side. Sent as a group they drive
	## one behind the other, 20 m apart, on the same track, and three tanks shoot at the first one (Svatove: 13 of 18 tanks lost, most of them there).
	var out := []
	var cars := units.filter(func(u): return int(u.get("id")) in ids and u.get("pos") is Vector2 and u.get("hulls") is Array and not u.get("hulls").is_empty())
	if cars.is_empty() or goal.distance_to(line) < 1.0 or memory.get("stage", "") == "there":
		return out
	var back := (line - goal).normalized()
	var aside := back.orthogonal()
	if not memory.has("stage"):
		memory["stage"] = "gather"
		memory["since"] = t
		memory["told"] = {}
		memory["slots"] = {}
	for u in cars:
		if not memory["slots"].has(int(u.get("id"))):          # from one side to the other, so that no two cross
			var row := cars.duplicate()
			row.sort_custom(func(a, b): return (a.get("pos") - goal).dot(aside) < (b.get("pos") - goal).dot(aside))
			for i in row.size():
				memory["slots"][int(row[i].get("id"))] = (i - (row.size() - 1) / 2.0) * minf(APART_BY, WIDEST / row.size())
			break
	var place := func(u, far): return goal + back * far + aside * float(memory["slots"][int(u.get("id"))])
	if memory["stage"] == "gather":
		var late := cars.filter(func(u): return u.get("pos").distance_to(place.call(u, GATHER)) > GATHERED)
		var past := cars.any(func(u): return (u.get("pos") - goal).dot(back) < GATHER - 2.0 * GATHERED)          # the officers took over late: nobody drives back
		if late.is_empty() or past or t - float(memory["since"]) >= GATHER_MOST:
			memory["stage"] = "there"
			return cars.map(func(u): return [int(u.get("id")), place.call(u, ABREAST)])
		for u in late:
			var id := int(u.get("id"))
			if t - float(memory["told"].get(id, -INF)) >= TOLD_AGAIN:
				memory["told"][id] = t
				out.append([id, place.call(u, GATHER)])
	return out

static func called(memory: Dictionary, units: Array, goal: Vector2, line: Vector2, t: float, more: bool) -> Dictionary:
	## unit id -> where whoever was called during an attack goes. Machines wait for each other on the line of fire, where nothing hits them, and drive in together:
	## one by one they burnt one by one, six of six at Volnovakha, and the squads they carried stood alone in front of the trench. `units`: only the called ones;
	## `more`: somebody is still on his way to the field. A squad on board goes where its machine goes, foot that walks goes straight in.
	var out := {}
	var cars := units.filter(func(u): return int(u.get("kind")) in [5, 6] and u.get("hulls") is Array and not u.get("hulls").is_empty())
	if cars.is_empty() or line == Vector2.INF or goal.distance_to(line) < 1.0:
		memory.clear()          # the next ones gather anew
		for u in units:
			out[int(u.get("id"))] = goal
		return out
	var back := (line - goal).normalized()
	var aside := back.orthogonal()
	var there := cars.filter(func(u): return goal.distance_to(u.get("pos")) <= goal.distance_to(line) + CALLED_NEAR)
	if not there.is_empty() and not memory.has("since"):
		memory["since"] = t
	if there.size() == cars.size() and not more or memory.has("since") and t - float(memory["since"]) >= CALLED_WAIT:
		memory["go"] = true
	var places := {}
	for i in cars.size():
		var past: bool = goal.distance_to(cars[i].get("pos")) < goal.distance_to(line) - CALLED_NEAR          # the player had sent him in: nobody drives back
		places[int(cars[i].get("id"))] = goal if memory.has("go") or past else line + aside * (i - (cars.size() - 1) / 2.0) * APART_BY
	for u in units:
		var id := int(u.get("id"))
		out[id] = places.get(id, goal)
		if not places.has(id):
			for c in cars:
				if c.get("pos").distance_to(u.get("pos")) <= ON_BOARD:
					out[id] = places[int(c.get("id"))]
					break
	return out

static func _defence(mission: Dictionary) -> Array:
	## For a player who hands his defence over: everybody stays at his place in the trench, the mortars fire on the way they come.
	var out := []
	var first := Prep.first_wave(mission)
	var go := Prep.word_to_go(mission)
	var rear: bool = mission.get("names", {}).has("THE REAR") and mission.get("objectives", []).size() > 1
	for g in mission.get("groups", []):
		if g["side"] != "PLAYER":
			continue
		if g["name"] == "OUR AMBUSH":
			# They lie in wait; when the convoy has halted next to them, they go for it, and after it when it drives on.
			out.append({"group": g["name"], "at": 0.0, "order": {"do": "HOLD", "place": "HIDE"}})      # not on the halt itself: a carrier that stops among them is too near for a rocket
			out.append({"group": g["name"], "at": 200.0, "order": {"do": "ATTACK", "place": "HALT"}})
			out.append({"group": g["name"], "at": 362.0, "order": {"do": "PURSUE", "target": "THE CONVOY"}})
			out.append({"group": g["name"], "or_dead": "THE CONVOY", "came": false, "order": {"do": "HOLD", "place": "HIDE"}})
			continue
		if g["name"] == "OUR MORTARS":
			# At the start of their way, then where they lie down in front of the trench.
			out.append({"group": g["name"], "at": first + 5.0, "order": {"do": "FIRE MISSION", "place": "APPROACH"}})
			if mission["names"].has("THE OPEN GROUND"):
				out.append({"group": g["name"], "at": first + 170.0, "order": {"do": "FIRE MISSION", "place": "THE OPEN GROUND"}})
		elif g.has("post"):
			out.append({"group": g["name"], "at": 0.0, "order": {"do": "HOLD", "place": g["post"]}})
		elif g["name"] == "OUR SECOND LINE":
			out.append({"group": g["name"], "at": 0.0, "order": {"do": "DEFEND AN AREA", "place": mission["objectives"][0]["place"]}})
		else:
			continue
		if rear:
			# MOVE left the squads in the trench as long as they saw an enemy (Synelnykove: four of six stayed and died there). Said three times.
			for later in [5.0, 45.0, 95.0]:
				out.append({"group": g["name"], "at": go + later, "order": {"do": "WITHDRAW", "place": "THE REAR"}})
	return out

const PRESS_NEAR := 110.0       # metres: whoever is this close is in the fight
const PRESS_AFTER := 40.0       # seconds without coming PRESS_STEP nearer
const PRESS_STEP := 15.0
const PRESS_AGAIN := 75.0

static func press(memory: Dictionary, groups: Dictionary, units: Array, goal: Vector2, t: float) -> Array:
	## The waves against our defence are led by Defilade's general. A weak wave he takes back: 15 men walked from 300 m to 570 m away and stood
	## there until the clock ran out (Hamburg, Albania). A wave that comes no nearer is told to attack. groups: name -> unit ids; units: Defilade's own.
	var out := []
	for name in groups:
		if not str(name).begins_with("ENEMY WAVE") or str(name).ends_with(" ARMOUR"):
			continue
		var d := 0.0
		var n := 0
		for u in units:
			if int(u.get("id")) in groups[name] and int(u.get("side")) == 1 and u.get("pos") is Vector2 and (not u.get("men").is_empty() or not u.get("hulls").is_empty()):
				d += goal.distance_to(u.get("pos"))
				n += 1
		if n == 0:
			continue
		d /= n
		var x: Dictionary = memory.get_or_add(name, {"best": d, "since": t})
		if d <= PRESS_NEAR or d <= float(x["best"]) - PRESS_STEP:
			x["best"] = minf(d, float(x["best"]))
			x["since"] = t
		elif t - float(x["since"]) >= PRESS_AFTER and t - float(x.get("told", -INF)) >= PRESS_AGAIN:
			x["told"] = t
			x["best"] = d
			x["since"] = t
			out.append(name)
	return out

const LEVEL := 230.0            # metres: half of a wave's foot is so near, now its machines leave their line and go in with it
const LEVEL_AT := 150.0         # ... or so long after they came, if the foot is pinned down on the way

static func bring_up(memory: Dictionary, groups: Dictionary, units: Array, goal: Vector2, t: float) -> Array:
	## The machines of a wave (gc_battlefield.gd) that go in now. On the longer way they were with us a minute before their foot and burned alone.
	var out := []
	for name in groups:
		if not str(name).ends_with(" ARMOUR") or not str(name).begins_with("ENEMY WAVE") or memory.has(name):
			continue
		var cars := units.filter(func(u): return int(u.get("id")) in groups[name] and not u.get("hulls").is_empty())
		if cars.is_empty():
			continue
		var came: float = memory.get_or_add("came " + name, t)
		var far := []
		for u in units:
			if int(u.get("id")) in groups.get(str(name).trim_suffix(" ARMOUR"), []) and u.get("pos") is Vector2 and not u.get("men").is_empty():
				far.append(goal.distance_to(u.get("pos")))
		far.sort()
		if far.is_empty() or far[far.size() / 2] <= LEVEL or t - came >= LEVEL_AT:
			memory[name] = t
			out.append(name)
	return out

const SEARCH_NEAR := 90.0      # metres: whoever is this close to a squad of theirs goes for it
const SEARCH_AGAIN := 15.0
const SEARCH_ODDS := 1.5
const STORM_AT := 200.0        # seconds: from now on SEARCH_ODDS is enough for the raiders, before it takes RUSH; their reserve sets out after 5:30

static func search(memory: Dictionary, units: Array, hunters: Array, prey: Array, goal: Vector2, t: float) -> Array:
	## [[unit id, place]]: our squads that stand in the place go for the trench where the rest of them still sit. The mission order PURSUE ends in the
	## middle of the place: 25 of ours stood there for a minute, five guards sat unseen in the fog 33 m away, then the reserve came and 4 went home (Moravia).
	var ours := units.filter(func(u): return int(u.get("side")) == 0 and int(u.get("id")) in hunters and int(u.get("kind")) <= 2 and u.get("pos") is Vector2 and on_feet(u) > 0)
	var left := units.filter(func(u): return int(u.get("side")) == 1 and int(u.get("id")) in prey and u.get("pos") is Vector2 and on_feet(u) > 0)
	var count := func(n, u): return n + on_feet(u)
	if left.is_empty() or foot_away(ours, goal) > THERE or ours.reduce(count, 0) < SEARCH_ODDS * left.reduce(count, 0):
		return []
	var out := []
	for u in ours:
		var near = null
		for e in left:
			if near == null or u.get("pos").distance_to(e.get("pos")) < u.get("pos").distance_to(near.get("pos")):
				near = e
		var id := int(u.get("id"))
		if u.get("pos").distance_to(near.get("pos")) <= SEARCH_NEAR and t - float(memory.get(id, -INF)) >= SEARCH_AGAIN:
			memory[id] = t
			out.append([id, near.get("pos")])
	return out

static func on_feet(u) -> int:
	## In Defilade's own units a wounded man still counts as a man.
	if not u.get("men") is Array:
		return 0
	return u.get("men").filter(func(m): return not (m is Object) or is_instance_valid(m) and m.get("dead") != true and m.get("downed") != true and m.get("surrendered") != true).size()

static func foot_away(units: Array, goal: Vector2) -> float:
	## How far half of our foot still is from the place; units: Defilade's own (campaign_unit.gd), kinds 0 to 2 are rifles, machine guns, rockets.
	var far := []
	for u in units:
		if int(u.get("side")) == 0 and int(u.get("kind")) <= 2 and u.get("pos") is Vector2 and u.get("men") is Array and not u.get("men").is_empty():
			far.append(goal.distance_to(u.get("pos")))
	far.sort()
	return far[far.size() / 2] if not far.is_empty() else INF

static func share_at(units: Array, place: Vector2, near: float) -> float:
	## Which part of our foot stands there.
	var all := 0
	var there := 0
	for u in units:
		if int(u.get("side")) == 0 and int(u.get("kind")) <= 2 and u.get("pos") is Vector2 and u.get("men") is Array:
			all += u.get("men").size()
			there += u.get("men").size() if place.distance_to(u.get("pos")) <= near else 0
	return float(there) / all if all > 0 else 0.0

static func due(steps: Array, t: float, alive: Callable, foot := INF, since := 0.0, near := false) -> Array:
	## `since`: when the officers took over. The steps to give now; each one is given once, a later one of the same group takes the place of the one before. A group that is still on its way waits for its turn.
	var out := []
	for s in steps:
		var gone: bool = s.has("or_dead") and int(alive.call(s["or_dead"])) == 0
		if s.has("came"):          # a convoy that is not on the field yet is not dead
			s["came"] = s["came"] or not gone
			gone = gone and s["came"]
		if gone and s.has("came"):          # nobody runs after a burnt convoy
			for other in steps:
				if other != s and other["group"] == s["group"]:
					other["given"] = true
		var time: bool = s.has("at") and t - (since if s.get("march", false) else 0.0) >= float(s["at"]) or gone
		if foot <= float(s.get("close", -1.0)):
			time = true
		if foot < float(s.get("apart", -1.0)):
			time = false
		if s.has("lift"):          # our machines are where the shells fall
			time = near and steps.any(func(x): return x["group"] == s["group"] and x.has("told"))
		elif near and s["group"] == "OUR GUNS" and steps.any(func(x): return x.has("lift")):
			time = false
		if s.has("few"):
			var left := 0
			for g in s.get("all", [s["few"]]):          # squad by squad along the trench: the last one alive is the one to find
				var n := int(alive.call(g))
				left += n
				if n > 0 and s.has("all"):
					s["order"]["target"] = g
			if foot > THERE:
				s.erase("there")
			var there: bool = s.has("all") and foot <= THERE and t - float(s.get_or_add("there", t)) >= HUNT_FROM
			var rush: bool = s.has("odds") and foot <= RUSH_FROM and float(alive.call(s["group"])) >= left * (float(s["odds"]) if t < STORM_AT else SEARCH_ODDS)
			time = left > 0 and (left <= FEW or there or rush) and t < float(s.get("until", INF))       # nobody hunts the last guards when the word to go home is out
			if not time:
				s.erase("since")
			else:
				time = t - float(s.get_or_add("since", t)) >= float(s.get("wait", 0.0))
		var told: bool = s.get("given", false) and not (s.has("again") and int(s.get("said", 0)) < int(s.get("times", 1000)) and t - float(s.get("told", t)) >= float(s["again"]))
		if time and not told and int(alive.call(s["group"])) > 0:
			s["given"] = true
			s["told"] = t
			s["said"] = int(s.get("said", 0)) + 1
			out.append(s)
	return out
