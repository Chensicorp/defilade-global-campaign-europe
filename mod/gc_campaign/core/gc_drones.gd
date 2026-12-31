extends RefCounted
## Drone crews of both sides. No army of the map has them as an arm of its own: a part of its riflemen serves the drones (gc_battle_state.available),
## so the saves, the prices and the balance of the campaign know nothing of them.
##   crews(rifles)            how many squads of the rifles are crews
##   units(n)                 Defilade's squads of n crews: "recon" (an operator with four FPV drones) and "snipers" (a pair with a scout drone) in turn
##   post(mission, take)      a group and a place of their own for them: an operator who storms a trench flies nothing
##   fly(...)                 where the officers send the scout drones of ours. The enemy's AI flies its own by itself, ours does not
##   strike(...)              which operator goes for which target: in our attacks nobody in Defilade sent one for eight minutes
##   remember(), posts()      anti-tank posts our drones have really seen

const ONE_IN := 8                # squads of rifles for one crew ...
const FIRST_TWO := 4             # ... but the first two come sooner: one flies, the other looks
const CREW := ["recon", "snipers"]
const MEN_A_CREW := 16           # men of the field for one crew at the least
const OURS := "OUR DRONES"
const THEIRS := "THEIR DRONES"
const FORWARD := [1290, 1310]    # 350 m from the place, beside the way of the attack: the pair's drone reaches 340 m
const BEHIND := [1530, 1740]     # behind the place, beside the way out
const REACH := 330.0
const LOOK_IN := 60.0            # metres beyond its reach a drone still sees well (it sees 100 m)
const NEXT_LOOK := 30.0          # seconds over one place, then the next one
const TARGETS := [5, 14, 15]     # men who burn machines: rocket, missile gunner, his second number (the game's class numbers)
const FORGET := 120.0            # seconds a post is believed to be where it was seen
const STRIKE_FAR := 600.0        # metres an operator sends a strike drone
const STRIKE_AGAIN := 40.0       # seconds between two drones of one operator
const ONE_TARGET := 60.0         # ... and between two drones for one target
const ONE_POST := 12.0           # metres: men this close are one post

static func crews(rifles: int) -> int:
	return mini(rifles / FIRST_TWO, maxi(2, rifles / ONE_IN))

static func units(n: int) -> Array:
	var out := []
	for i in n:
		out.append_array(["recon"] if i % 2 == 0 else ["snipers", "snipers"])      # a pair is two men, a crew four
	return out

static func _pull(groups: Array) -> Array:
	var out := []
	for g in groups:
		var stay: Array = g["units"].filter(func(u): return not u in CREW)
		if stay.is_empty():
			continue         # a group without anybody is no group
		out.append_array(g["units"].filter(func(u): return u in CREW))
		g["units"] = stay
	return out

static func post(m: Dictionary, take: bool) -> void:
	## In the terms of the plan (gc_battlefield.gd): the attack comes from the north.
	for side in ["PLAYER", "ENEMY"]:
		var mine: bool = side == "PLAYER"
		var attacks: bool = mine == take
		var who := _pull(m["groups"].filter(func(g): return g["side"] == side))
		if who.is_empty():
			continue
		var name := OURS if mine else THEIRS
		var place := name + " POST"
		m["names"][place] = {"zone": (FORWARD if attacks else BEHIND).duplicate(), "r": 25}
		var g := {"name": name, "side": side, "units": who, "at": place}
		if attacks:
			g["at"] = "START" if take else "APPROACH"
			if not take:
				g["arrive"] = {"from": "APPROACH", "walk": "APPROACH"}
				m["triggers"].append({"name": name, "when": {"after": "1:30"}, "then": [{"send": name}]})
		if mine:
			g["auto"] = {"do": "HOLD", "place": place}
			g["post"] = place
		else:
			g["order"] = {"do": "HOLD", "place": place}
		m["groups"].append(g)

static func looks(plan: Dictionary, take: bool, side: int, site: Dictionary, at: Callable) -> Array:
	## What the scout drones look at, metres of the map: the trench of the place in an attack, the way they come in a defence. Places everybody knows of.
	var line := [[1417, 1590], [1340, 1610], [1495, 1610], [1417, 1660]] if take else [[1417, 1480], [1417, 1380], [1520, 1450], [1310, 1450]]
	if take and not plan.get("first", []).is_empty():
		line = []
		for l in plan["first"]:
			line.append_array([l[l.size() / 2], l[0], l[-1]])
	return line.map(func(p):
		var q: Array = at.call(p, side, site)
		return Vector2(q[0], q[1]))

static func fly(memory: Dictionary, pairs: Array, places: Array, t: float) -> Array:
	## pairs: [{id, pos (metres of the map), up, can}]. [[pair id, place]] to be told now.
	var out := []
	if places.is_empty():
		return out
	for p in pairs:
		if not p["can"]:
			memory.erase(p["id"])
			continue
		var x: Dictionary = memory.get(p["id"], {})
		if p["up"] and t - float(x.get("t", -INF)) < NEXT_LOOK:
			continue
		# From the start line of an attack the trench is 600 m away: a battery is not spent on empty fields.
		var near: Array = places.filter(func(q): return q.distance_to(p["pos"]) <= REACH + LOOK_IN)
		if near.is_empty():
			continue
		var n: int = int(memory.get("next", 0))
		memory["next"] = n + 1
		memory[p["id"]] = {"t": t}
		var way: Vector2 = near[n % near.size()] - p["pos"]
		out.append([p["id"], p["pos"] + way.limit_length(REACH)])
	return out

static func strike(memory: Dictionary, crews: Array, marks: Array, t: float) -> Array:
	## crews: [{id, side, pos}] of the operators who are ready; marks: [{id, side, pos, car}] of what the other side's scout drones have in sight now
	## (`side`: whose man or machine it is). [[operator id, mark id]]. Machines first, then the men who burn machines; no drone goes for a rifleman.
	var out := []
	for c in crews:
		if t - float(memory.get(c["id"], -INF)) < STRIKE_AGAIN:
			continue
		var best = null
		for m in marks:
			var far: float = c["pos"].distance_to(m["pos"])
			if m["side"] == c["side"] or far > STRIKE_FAR or t - float(memory.get(m["id"], -INF)) < ONE_TARGET:
				continue
			if best == null or m["car"] and not best["car"] or m["car"] == best["car"] and far < c["pos"].distance_to(best["pos"]):
				best = m
		if best != null:
			memory[c["id"]] = t
			memory[best["id"]] = t
			out.append([c["id"], best["id"]])
	return out

static func remember(memory: Dictionary, seen: Array, t: float) -> void:
	## seen: [{id, kind, pos, alive}] of the men a drone of ours has in sight now. One seen dead is forgotten.
	for s in seen:
		if not int(s["kind"]) in TARGETS:
			continue
		if s["alive"]:
			memory[s["id"]] = [s["pos"], t]
		else:
			memory.erase(s["id"])

static func posts(memory: Dictionary, t: float) -> Array:
	## Places of the map, the latest first; two men side by side are one.
	var all := memory.values().filter(func(x): return t - float(x[1]) <= FORGET)
	all.sort_custom(func(a, b): return a[1] > b[1])
	var out := []
	for x in all:
		if not out.any(func(p): return p.distance_to(x[0]) <= ONE_POST):
			out.append(x[0])
	return out
