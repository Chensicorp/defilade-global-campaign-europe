extends RefCounted
## Puts the map's work on the Defilade battlefield: the order's "field" (gc_showdown.dress) becomes trenches, wire,
## guns, reserves, ambushes and the drawings of the briefing. Only fields the game's own missions use
## (m00_line, m01_long_morning): works, map_edits, arrive, FIRE MISSION, reinforce, briefing.
## The geometry is a plan with the objective at (1417, 1640) and the way to it from the north; gc_layout.gd puts it on the map.

const FieldSky := preload("gc_sky.gd")
const Pits := preload("gc_pits.gd")
const Drones := preload("gc_drones.gd")
const Site := preload("gc_site.gd")
const Strong := preload("gc_strongpoint.gd")
const CRATERS := [[1395, 1585], [1452, 1578], [1420, 1610], [1372, 1606], [1478, 1612]]
const NORTH_GUNS := [1417, 910]
const SOUTH_GUNS := [1590, 1790]        # aside: straight behind the place lies the city or a town
const EAST := [1800, 1420]
const WAY_ROUND := [1137, 1520]         # 300 m from the place, on the other side than their counterattack
const OPEN_GROUND := [1417, 1480]       # where an attack on a trench lies down

static func dress(m: Dictionary, order: Dictionary) -> Dictionary:
	var d: Dictionary = order.get("field", {})
	if d.is_empty():
		return m
	m["works"] = m.get("works", [])
	m["map_edits"] = m.get("map_edits", [])
	m["briefing"] = m.get("briefing", [])
	Drones.post(m, order.get("type", "hold") == "take")
	if order.get("type", "hold") == "take":
		_take(m, d, Site.plan(order.get("site", {})))
	else:
		_hold(m, d, Site.plan(order.get("site", {})))
	FieldSky.dress(m, str(d.get("weather", "clear")), order.get("type", "hold") == "take")
	if order.get("type", "hold") != "take":
		_wave_armour(m)
	return m

static func _works(m: Dictionary, side: String, facing: String, level: int, plan: Dictionary) -> void:
	## The trenches of the plan (gc_site.gd) for a dug-in region, then wire, then a second line where they dug for long.
	for x in [[1, "THE TRENCH", "trench", "first"], [2, "THE WIRE", "wire", "wire"], [3, "THE SECOND TRENCH", "trench", "second"]]:
		if level < x[0]:
			continue
		for i in plan[x[3]].size():
			m["works"].append({"name": x[1] if i == 0 else "%s %d" % [x[1], i + 1], "kind": x[2], "side": side, "facing": facing, "points": plan[x[3]][i].duplicate(true)})

static func _group(m: Dictionary, name: String) -> Dictionary:
	for g in m["groups"]:
		if g["name"] == name:
			return g
	return {}

static func _split(units: Array, share: float) -> Array:
	## [stay, go]: about `share` of the units goes, at least one stays.
	var n := clampi(int(round(units.size() * share)), 0, maxi(0, units.size() - 1))
	# Evenly out of the whole list: men and machines both stay and go.
	var stay := []
	var go := []
	for i in units.size():
		(go if (i + 1) * n / units.size() > i * n / units.size() else stay).append(units[i])
	return [stay, go]

const ECHELON_AT := "0:40"    # 140 m behind the first. At 2:00, which was half of the shorter way, it was 400 m behind: the first met the whole garrison alone (Volnovakha, 21 men against 24 in the trench)
const FLANK_AT := "3:00"      # the foot of the attack is about to reach the trench then; a garrison without machines: sent after the trench had fallen, its counterattack met 53 of 57 of ours and nobody of its own (Silesia). Only where the staff has doubts: with 97% on the card it cost Volnovakha 35 of 55 and the battle

static func _take(m: Dictionary, d: Dictionary, plan: Dictionary) -> void:
	_works(m, "ENEMY", "START", int(d.get("dug", 0)), plan)
	Strong.dress(m, "ENEMY", "START", int(d.get("built", 0)), plan)
	m["names"]["EAST ENTRY"] = {"point": EAST}
	var ours := _group(m, "OUR ASSAULT")
	var foe := _group(m, "ENEMY HOLDING FORCE")
	ours["units"] = ours["units"].duplicate()
	foe["units"] = _missiles(foe["units"])
	var our_guns := _pull([ours])
	var their_guns := _pull([foe])
	m["triggers"].append({"name": "THE ORDER", "when": {"after": "0:05"}, "then": [{"radio": _word(d)}]})
	if bool(d.get("surprise", false)):
		# They did not expect us: a third of them is still asleep in the rear.
		var s := _split(foe["units"], 0.35)
		foe["units"] = s[0]
		if not s[1].is_empty():
			_late(m, "THEIR LATE RESERVE", "ENEMY", s[1], {"after": "4:30"}, "Their reserve is awake and coming from the east.")
	elif float(d.get("recon", 0.0)) < 0.5:
		# Nobody mapped the place: part of them counterattacks from where we do not look.
		var early: bool = bool(d.get("doubt", false)) and not foe["units"].any(func(u): return u in CARS)
		var s := _split(foe["units"], 0.3)
		foe["units"] = s[0]
		if not s[1].is_empty():
			_late(m, "THEIR COUNTERATTACK", "ENEMY", s[1], {"done": "TAKE THE OBJECTIVE"} if not early else {"any": [{"done": "TAKE THE OBJECTIVE"}, {"after": FLANK_AT}]}, "Counterattack! They come from the east.")
	if bool(d.get("reserve", false)):
		var s := _split(ours["units"], 0.3)
		ours["units"] = s[0]
		var come := []
		for part in [["OUR SECOND ECHELON", s[1].filter(func(u): return not u in CARS)], ["OUR SECOND ARMOUR", s[1].filter(func(u): return u in CARS)]]:
			if not part[1].is_empty():
				m["groups"].append({"name": part[0], "side": "PLAYER", "units": part[1], "at": "START", "arrive": {"from": "START"}})
				come.append({"reinforce": part[0]})
		come.append({"radio": "The second echelon is with you. The preparation pays off."})
		m["triggers"].append({"name": "OUR SECOND ECHELON", "when": {"after": ECHELON_AT},
			"then": come})
	var seen: int = foe["units"].size()
	_garrison(m, foe, int(d.get("dug", 0)), plan)
	_line_up(m, ours)
	for g in m["groups"]:
		if g["side"] == "PLAYER" and g["name"] != Drones.OURS:       # they go in by themselves until the player takes command (gc_lead.gd)
			g["auto"] = {"do": "ATTACK", "place": "OBJECTIVE"}
	var shelling: bool = bool(d.get("barrage", false)) and not our_guns.is_empty()
	_guns(m, "OUR GUNS", "PLAYER", our_guns, NORTH_GUNS, {"after": "0:15"} if shelling else {}, "The guns wait for your order: put their fire on the trenches, then go in behind the shells.")
	if shelling:
		for c in CRATERS:
			m["map_edits"].append({"crater": c})
	_guns(m, "THEIR MORTARS", "ENEMY", their_guns, SOUTH_GUNS, {"done": "TAKE THE OBJECTIVE"} if bool(d.get("their_guns", false)) else {}, "Incoming! Their mortars have the place.")
	var b: Array = m["briefing"]
	b.append({"from": "START", "draw": "arrow", "to": "OBJECTIVE", "ink": "blue"})
	b.append({"draw": "hatch", "on": "OBJECTIVE", "ink": "red"})
	if float(d.get("recon", 0.0)) >= 0.3:
		b.append({"note": "Drones have mapped it: %d squads, %d trench lines." % [seen, mini(2, int(d.get("dug", 0)))], "on": "OBJECTIVE", "ink": "black",
			"objective": "TAKE THE OBJECTIVE"})
		if not their_guns.is_empty():
			b.append({"draw": "circle", "on": "THEIR MORTARS PIT", "ink": "red"})
			b.append({"note": "Their mortars.", "on": "THEIR MORTARS PIT", "ink": "red"})
	else:
		b.append({"note": "Nobody has seen what is in there.", "on": "OBJECTIVE", "ink": "black", "objective": "TAKE THE OBJECTIVE"})

const CARS := ["tanks", "ifv"]
const FIRE_LINE := [1417, 1240]       # 400 m short of the place. At 180 m they stood in front of the guided missiles until the foot had come up, and were gone in twenty seconds (Volnovakha, twice); the ones that drove straight in later took the trench
const START_LINE := [[1417, 960], [1267, 955], [1567, 955], [1417, 1005]]        # three sections of foot, the armour in front of them

static func _line_up(m: Dictionary, ours: Dictionary) -> void:
	## A hundred men in one group stand in a ring 150 m wide and half of them start under the guns of the defenders.
	## Three sections side by side and the armour before them start at the same distance.
	var foot: Array = ours["units"].filter(func(u): return not u in CARS)
	var cars: Array = ours["units"].filter(func(u): return u in CARS)
	if m["groups"].any(func(g): return g["side"] == "PLAYER" and g["units"].any(func(u): return u in CARS)) and not foot.is_empty():
		m["names"]["FIRE LINE"] = {"zone": FIRE_LINE, "r": 50}
	if foot.size() >= 6:      # one section of three goes round (gc_lead.gd)
		m["names"]["THE WAY ROUND"] = {"zone": WAY_ROUND, "r": 40}
	if ours["units"].size() <= 6 and (cars.is_empty() or foot.is_empty()):
		return
	var parts := [[], [], []]
	for i in foot.size():
		parts[i % 3 if ours["units"].size() > 6 else 0].append(foot[i])
	parts.append(cars)
	var first := true
	for i in 4:
		if parts[i].is_empty():
			continue
		if first:
			ours["units"] = parts[i]
			ours["at"] = START_LINE[i]
			first = false
		else:
			m["groups"].insert(m["groups"].find(ours) + 1, {"name": ["", "OUR RIGHT", "OUR LEFT", "OUR ARMOUR"][i], "side": "PLAYER", "units": parts[i], "at": START_LINE[i]})

static func _hold(m: Dictionary, d: Dictionary, plan: Dictionary) -> void:
	_works(m, "PLAYER", "APPROACH", int(d.get("dug", 0)), plan)
	Strong.dress(m, "PLAYER", "APPROACH", int(d.get("built", 0)), plan)
	if int(d.get("dug", 0)) == 0:
		_group(m, "OUR POSITION")["dug"] = 1       # no time to dig: shallow holes, no trench
	m["names"]["EAST ENTRY"] = {"point": EAST}
	var waves: Array = m["groups"].filter(func(g): return str(g["name"]).begins_with("ENEMY WAVE"))
	if waves.size() > 1:
		waves[1]["arrive"] = {"from": "EAST ENTRY", "walk": "EAST ENTRY"}
		if m["objectives"].size() == 1:
			_share_armour(waves[0], waves[1])
	var post := _group(m, "OUR POSITION")
	post["units"] = _missiles(post["units"], true)
	var our_guns := _pull([post])
	var their_guns := _pull(waves)
	if not their_guns.is_empty() and not bool(d.get("barrage", false)):
		# Left without an order they stayed silent, and the first wave lay 140 m short of the trench until it was shot (Berlin, Vasylivka).
		_guns(m, "THEIR GUNS", "ENEMY", their_guns, NORTH_GUNS, {"after": "4:10"}, "Incoming! Their mortars have the place.")
	elif not their_guns.is_empty():
		var half := their_guns.size() / 2 if bool(d.get("heavy", false)) else 0
		_guns(m, "THEIR GUNS", "ENEMY", their_guns.slice(half), NORTH_GUNS, {"after": "0:10"}, "Incoming! They shell the position before the attack.")
		if half > 0:
			_guns(m, "THEIR SECOND BATTERY", "ENEMY", their_guns.slice(0, half), [1480, 910], {"after": "1:30"}, "A second battery has opened up.")
		for c in CRATERS.slice(0, 5 if bool(d.get("heavy", false)) else 3):
			m["map_edits"].append({"crater": c})
	_guns(m, "OUR MORTARS", "PLAYER", our_guns, SOUTH_GUNS, {}, "")
	if not our_guns.is_empty():
		m["names"]["THE OPEN GROUND"] = {"zone": OPEN_GROUND, "r": 40}
	if bool(d.get("reserve", false)) and post["units"].size() > 1:
		var line := _split(post["units"], 0.3)
		post["units"] = line[0]
		m["groups"].append({"name": "OUR SECOND LINE", "side": "PLAYER", "units": line[1], "at": "OBJECTIVE", "arrive": {"from": "THE REAR"}})
		m["names"]["THE REAR"] = {"point": [1417, 1840]}
		m["triggers"].append({"name": "OUR SECOND LINE", "when": {"after": "5:00"},
			"then": [{"reinforce": "OUR SECOND LINE"}, {"radio": "The second line is coming up to you."}]})
	_man_the_line(m, post, int(d.get("dug", 0)), waves.size() > 1, plan)
	var b: Array = m["briefing"]
	b.append({"from": "APPROACH", "draw": "arrow", "to": "OBJECTIVE", "ink": "red"})
	if waves.size() > 1 and float(d.get("recon", 0.0)) >= 0.6:
		b.append({"from": "EAST ENTRY", "draw": "arrow", "to": "OBJECTIVE", "ink": "red"})
		b.append({"note": "Reconnaissance: the second wave comes from the east.", "on": "EAST ENTRY", "ink": "red"})
	if m["names"].has("THE REAR") and m["objectives"].size() > 1:
		b.append({"from": "OBJECTIVE", "draw": "arrow", "to": "THE REAR", "ink": "blue"})
		b.append({"note": "Hold them up here, then everybody back.", "on": "OBJECTIVE", "ink": "black", "objective": "HOLD THE POSITION"})
		return
	b.append({"note": "Ours. Hold it.", "on": "OBJECTIVE", "ink": "black", "objective": "HOLD THE POSITION"})

static func _share_armour(first: Dictionary, second: Dictionary) -> void:
	## All nine machines came out of the side entry at once, 440 m from the place: within twenty seconds they and our seven were burnt (Bakhmut).
	## Half of the carriers come with the first wave now, on the long way from the north; the tanks stay with the second, in the first they pin the
	## trench down (gc_bridge.waves_of). Not in a delay: there the second wave is timed for the way back.
	var n: int = second["units"].count("ifv")
	if n < 4 or first["units"].any(func(u): return u in CARS):
		return
	first["units"] = first["units"].duplicate()          # the order of a waiting battle stays as it was
	second["units"] = second["units"].duplicate()
	for i in n / 2:
		second["units"].erase("ifv")
		first["units"].append("ifv")

const THEIR_LINES := [[1417, 1300], [1650, 1505]]      # 340 m before the trench on the way from the north, 270 m on the way from the east

static func _wave_armour(m: Dictionary) -> void:
	## Machines are twice as fast as the foot. They wait on a line of their own and go in together with it (gc_lead.bring_up).
	for g in m["groups"].duplicate():
		if not str(g["name"]).begins_with("ENEMY WAVE"):
			continue
		var cars: Array = g["units"].filter(func(u): return u in CARS)
		if cars.is_empty() or cars.size() == g["units"].size():
			continue
		g["units"] = g["units"].filter(func(u): return not u in CARS)
		var line := "THEIR LINE %s" % str(g["name"]).get_slice(" ", 2)
		m["names"][line] = {"zone": THEIR_LINES[1 if g["arrive"]["from"] == "EAST ENTRY" else 0], "r": 40}
		var more: Dictionary = g.duplicate(true)
		more.merge({"name": g["name"] + " ARMOUR", "units": cars, "order": {"do": "SUPPORT BY FIRE", "place": line}}, true)
		m["groups"].insert(m["groups"].find(g) + 1, more)
		for t in m["triggers"]:
			for i in t["then"].size():
				if t["then"][i].get("send", "") == g["name"]:
					t["then"].insert(i + 1, {"send": more["name"]})
					break

static func _missiles(units: Array, always := false) -> Array:
	## Whoever defends without armour of his own, we or they, has guided missiles in every second anti-tank team: Defilade's
	## "atgm", three men like the team it replaces, so the count of the men stays right. In our own defence also beside armour (`always`): Sumy,
	## eight tanks against 30 men, 12 left without the missiles, 21 with them.
	var out := units.duplicate()
	if not always and (out.has("tanks") or out.has("ifv")):
		return out
	var n := 0
	for i in out.size():
		if out[i] == "at":
			if n % 2 == 0:
				out[i] = "atgm"
			n += 1
	return out

const IN_LINE := 20             # squads the trench of 160 m holds, as many as stood there in the biggest battles until now
const BEHIND := [1417, 1705]    # the squads beyond that dig in behind it, in rows of eight, before the rear entry (gc_site.EDGE)

static func _garrison(m: Dictionary, foe: Dictionary, level: int, plan: Dictionary) -> void:
	## Their trench stood empty as ours once did: the whole garrison lay in a ring in the open behind it, and 93 of ours took
	## Silesia from 57 men in three minutes without losing one. Two thirds of their squads stand in the trench now, the rest and the machines stay in the place.
	var foot: Array = foe["units"].filter(func(u): return not u in CARS)
	if level < 1 or foot.size() < 2:
		return
	var cars: bool = foot.size() < foe["units"].size()
	var line: Array = (_split(foot, 0.67)[1] if not cars else foot).slice(0, IN_LINE)      # the rest behind it, in the place
	if line.is_empty():
		return
	for u in line:
		foe["units"].erase(u)
	var at: int = m["groups"].find(foe)
	for i in line.size():
		var post := "THEIR POST %d" % (i + 1)
		var place := Site.along(plan["first"], (i + 0.5) / line.size())
		m["names"][post] = {"zone": place, "r": 15}
		m["groups"].insert(at + 1 + i, {"name": "%s %d" % [foe["name"], i + 2], "side": "ENEMY", "units": [line[i]], "at": place, "dug": 1,
			"order": {"do": "HOLD", "place": post}})

static func _man_the_line(m: Dictionary, post: Dictionary, level: int, flank: bool, plan: Dictionary) -> void:
	## One group about a point stands in a ring in the open field, 90 m around it, and the trench stays empty.
	## So every squad gets its own place along the trench, a third of them in the second one. Machines sit in pits behind it, some of them
	## watching the flank (gc_pits.gd), also where there was no time for a trench: in the open they are gone before the tanks reach us.
	var foot: Array = post["units"].filter(func(u): return not u in ["tanks", "ifv", "apc"])
	var hulls: Array = post["units"].filter(func(u): return u in ["tanks", "ifv", "apc"])
	# Machine guns and rockets spread evenly over the whole line, not heaped at one end.
	var line := []
	for kinds in [["mg"], ["at", "atgm"], []]:
		var some: Array = foot.filter(func(u): return u in kinds if not kinds.is_empty() else not u in ["mg", "at", "atgm"])
		for i in some.size():
			line.append([(i + 0.5) / some.size(), some[i]])
	line.sort_custom(func(x, y): return x[0] < y[0])
	var squads: Array = line.map(func(x): return x[1])
	var second := []
	if level >= 3 and squads.size() >= 6:
		var parts := _split(squads, 0.33)
		squads = parts[0]
		second = parts[1]
	var places := []
	var behind: Array = squads.slice(IN_LINE)
	squads = squads.slice(0, IN_LINE)
	for i in behind.size():
		places.append([behind[i], [BEHIND[0] + 24.0 * (i % 8 - 3.5), BEHIND[1] + 22.0 * (i / 8)]])
	places.reverse()
	for i in squads.size():
		places.append([squads[i], Site.along(plan["first"], (i + 0.5) / squads.size())])
	for i in second.size():
		places.append([second[i], Site.along(plan["second"], (i + 0.5) / second.size())])
	var pits := Pits.places(hulls.size(), level, flank, plan)
	for i in hulls.size():
		places.append([hulls[i]] + pits[i])
	var at: int = m["groups"].find(post)
	for i in places.size():
		var g: Dictionary = post if i == 0 else {"name": "OUR POSITION %d" % (i + 1), "side": "PLAYER", "dug": post["dug"]}
		g["units"] = [places[i][0]]
		g["at"] = places[i][1]
		if places[i].size() > 2:
			g["pit"] = places[i][2]
		g["auto"] = {"do": "HOLD", "place": places[i][1]}
		g["post"] = "POST %d" % (i + 1)            # a name the mission order HOLD can speak of (gc_lead.gd)
		m["names"][g["post"]] = {"zone": places[i][1], "r": 15}
		if i > 0:
			m["groups"].insert(at + i, g)

static func _late(m: Dictionary, name: String, side: String, units: Array, when: Dictionary, radio: String) -> void:
	m["groups"].append({"name": name, "side": side, "units": units, "at": "OBJECTIVE", "arrive": {"from": "EAST ENTRY", "walk": "EAST ENTRY"},
		"order": {"do": "COUNTERATTACK", "place": "OBJECTIVE"}})
	m["triggers"].append({"name": name, "when": when, "then": [{"send": name}, {"radio": radio}]})

static func _pull(groups: Array, n := 99) -> Array:
	## Takes the mortars and guns out of the groups: they fire from a pit behind the line, they do not storm.
	var out := []
	for g in groups:
		var stay := []
		for u in g["units"]:
			if u in ["mortar", "artillery"] and out.size() < n:
				out.append(u)
			else:
				stay.append(u)
		if stay.is_empty() and not g["units"].is_empty():
			stay.append(out.pop_back())       # a group without anybody is no group
		g["units"] = stay
	return out

static func _guns(m: Dictionary, name: String, side: String, units: Array, at: Array, when: Dictionary, radio: String) -> void:
	## A gun group behind its side; with `when` it fires at the objective on its own.
	if units.is_empty():
		return
	var pit := name + " PIT"
	m["names"][pit] = {"zone": at, "r": 25}
	var g := {"name": name, "side": side, "units": units, "at": pit}
	if side == "ENEMY":
		g["order"] = {"do": "HOLD", "place": pit}
	m["groups"].append(g)
	if not when.is_empty():
		# Defilade gives no order of a mission to squads the player commands: his guns wait for him, or his officers fire them (gc_lead.gd).
		m["triggers"].append({"name": name + " OPEN UP", "when": when,
			"then": ([{"do": {"do": "FIRE MISSION", "place": "OBJECTIVE"}, "order": name}] if side == "ENEMY" else []) + [{"radio": radio}]})

static func _word(d: Dictionary) -> String:
	var s: String = {"breakthrough": "Armour first, infantry behind it. Do not stop in the open.", "fires": "Wait for the guns, then go.",
		"infiltration": "Small groups, no noise, find the gaps.", "waves": "Forward. There will be no armour."}.get(str(d.get("plan", "")), "Take the position and hold it.")
	if bool(d.get("surprise", false)):
		s += " They do not know we are here."
	return s
