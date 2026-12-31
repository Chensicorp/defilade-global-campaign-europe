extends RefCounted
## Men, tanks, IFVs and guns one by one: whoever goes to a battle stands on the field of Defilade, whoever falls there is written off here.
##   army["people"]    foot soldiers, whole. army["strength"] follows from it: people / establishment(army). Crews belong to their machines.
##   army["machines"]  {tank | ifv | artillery: whole machines}. army["units"][kind] follows from it (platoons, rounded up).
##   people(ids), write_off_people(ids, n, wounded)    count(ids, kind), write_off(ids, kind, n, field_ours)
##   transfer(f, from, to, what, n)       the player's hand: "" = the country's reserve and depot, else an army
##   forecast(f, weeks)                   what machines come in the next weeks and from where: the same sum that arrive() does
## The lost leave the map at once. Some of the wounded and of the knocked-out machines come back weeks later, on a line of their own.
## Every week (gc_sim.run_turn): arrive() -> the depot, call-up (economy), issue() to the armies at the front.
## Sources of machines: works (industry, stability, politics; a struck factory stands still), allies (with their weekly aid),
## stores (old reserves, they run out), repair (knocked out, dragged home).
## State: factions[f].stock.manpower = men in reserve, factions[f].park = {depot, reserve, repair [{kind, n, due}], part {fractions carried over},
## favour (what the works make more of), by_hand (the player hands machines out), now {ledger of this week}, weeks [ledgers]}.
## Only countries with an economy (gc_nation) have a park. Others buy platoons as before.

const Tx := preload("gc_text.gd")
const Words := preload("gc_staff_words.gd")
const SQUAD := {"rifles": 5, "mg": 3, "at": 3, "mortar": 4, "recon": 4}     # men in a squad of Defilade
const TEAM := 4                  # such squads in one infantry unit of the map: an army of the start is 100 to 200 men, one side of an ordinary Skirmish
const SQUAD_ANY := 4
const SQUAD_MEAN := 4.4 * TEAM   # men in an infantry unit on average
const HEALED := 0.3              # of those lost in a battle settled by the staff: wounded who will return
const HEAL_WEEKS := 5
const MAN_NEW := 2.0             # supplies to arm a man of a new squad ...
const MAN_FILL := 1.0            # ... and one who fills a gap
const FAVOUR := 0.4              # share of the works the player can turn to one kind
const KINDS := ["tank", "ifv", "artillery"]
const PER := {"tank": 10, "ifv": 10, "artillery": 6}       # machines in one unit of the map
const SIDE := 200                 # the most one side puts on the field: the largest army of Defilade's own lobby (logistics/army_cap.gd, SIZES). The one limit of a
                                  # battle, played or not; fewer come only when the armies have fewer or lack stores (gc_battle_state.gd)
const THROUGH := 2 * SIDE         # ... and as many again are called up behind them before it is over: so many of a side a battle settled by the staff reaches
const WEIGHS := {"tank": 5, "ifv": 5, "artillery": 4}       # what a machine takes of it, in men: three carriers with their riders were 15 in the game's own count
const FULL := {"tank": 20, "ifv": 20, "artillery": 12}      # an army gets no more than this from the depot
const ISSUE := {"tank": 12.0, "ifv": 8.0, "artillery": 12.0}    # supplies to put one into service
const KEEP := 200.0              # supplies that are not spent on it
const PER_SUPPLY := 1.0 / 350.0  # machines a week for one supply of the country's income
const PER_AID := 1.0 / 250.0     # ... and for one supply of allied aid
const PEACE := 0.2               # at peace the works are slow and stop with PEACE_DEPOT of a kind in the depot
const PEACE_DEPOT := 10
const FIXED := [0.15, 0.4]       # share of the lost that can be repaired: the field is theirs, the field is ours
const REPAIR_WEEKS := 4
const SAVED := 0.5               # machines that leave a destroyed army
const STRUCK := 3                # weeks a factory region stands still after a deep strike
const KEPT_WEEKS := 12

var w = null
var sim = null
var book := {}

func _init(world, simulation) -> void:
	w = world
	sim = simulation

# ------------------------------------------------------------------ armies

static func of(a: Dictionary) -> Dictionary:
	## The machines of an army. Units changed by hand (an event, an old save) set them anew.
	if not a.has("machines"):
		a["machines"] = {}
	var m: Dictionary = a["machines"]
	for k in KINDS:
		var u := int(a["units"].get(k, 0))
		var n := int(m.get(k, 0))
		if platoons(k, n) != u:
			m[k] = u * int(PER[k])
	return m

static func platoons(kind: String, n: int) -> int:
	return ceili(float(n) / float(PER[kind]))

static func units(a: Dictionary, kind: String) -> float:
	## How many units of the map an army has of this kind: platoons short of machines count for what they have.
	return float(of(a).get(kind, 0)) / float(PER[kind]) if PER.has(kind) else float(int(a["units"].get(kind, 0)))

static func put(a: Dictionary, kind: String, n: int) -> void:
	var m := of(a)
	m[kind] = maxi(0, n)
	if m[kind] > 0:
		a["units"][kind] = platoons(kind, m[kind])
	else:
		a["units"].erase(kind)

static func add(a: Dictionary, kind: String, n: int) -> void:
	put(a, kind, int(of(a).get(kind, 0)) + n)

static func men_in(kind: String) -> int:
	## Men of the map in one infantry unit.
	return int(SQUAD.get(kind, SQUAD_ANY)) * TEAM

static func part(men: int, cars: Dictionary) -> float:
	## Which part of so many men and machines a battle settled by the staff reaches (THROUGH).
	var n := float(men)
	for k in WEIGHS:
		n += float(cars.get(k, 0)) * float(WEIGHS[k])
	return minf(1.0, float(THROUGH) / maxf(1.0, n))

static func establishment(a: Dictionary) -> int:
	## Men in the army's infantry when every squad is full.
	var n := 0
	for k in a["units"]:
		if not PER.has(k):
			n += int(a["units"][k]) * men_in(k)
	return n

static func men_of(a: Dictionary) -> int:
	## Strength or squads changed by hand (an event, an old save) set the number anew.
	var full := establishment(a)
	if full <= 0:
		a["people"] = 0
		return 0
	if not a.has("people") or absf(float(a["strength"]) - float(a["people"]) / full) > 0.0001:
		set_men(a, roundi(full * float(a["strength"])))
	return int(a["people"])

static func set_men(a: Dictionary, n: int) -> void:
	var full := establishment(a)
	a["people"] = clampi(n, 0, full)
	if full > 0:
		a["strength"] = float(a["people"]) / full

static func spent(a: Dictionary) -> bool:
	## Not an army any more.
	if establishment(a) > 0:
		return men_of(a) < 0.15 * establishment(a)
	return KINDS.all(func(k): return int(of(a).get(k, 0)) <= 0)

func people(ids: Array) -> int:
	var n := 0
	for id in ids:
		if w.armies.has(id):
			n += men_of(w.armies[id])
	return n

func write_off_people(ids: Array, n: int, wounded := 0) -> int:
	## Every army of the side pays in proportion to its men. Returns how many were really there.
	var there: Array = ids.filter(func(id): return w.armies.has(id))
	var all := people(there)
	n = clampi(n, 0, all)
	var left := n
	var gone := {}
	for i in there.size():
		var a: Dictionary = w.armies[there[i]]
		var has := men_of(a)
		var x := left if i == there.size() - 1 else mini(left, roundi(float(n) * has / maxf(1.0, all)))
		x = mini(x, has)
		set_men(a, has - x)
		left -= x
		gone[a["faction"]] = int(gone.get(a["faction"], 0)) + x
	for id in there:      # what the rounding left over
		var x := mini(left, men_of(w.armies[id]))
		if x > 0:
			set_men(w.armies[id], men_of(w.armies[id]) - x)
			left -= x
			gone[w.armies[id]["faction"]] = int(gone.get(w.armies[id]["faction"], 0)) + x
	for f in gone:
		_lost_men(f, gone[f], roundi(float(wounded) * gone[f] / maxf(1.0, n)))
	return n

func _lost_men(f: String, n: int, wounded: int) -> void:
	if not w.factions.has(f) or n <= 0:
		return
	var p := park(f)
	var l: Dictionary = w.factions[f].get_or_add("losses", {})
	l["infantry"] = float(l.get("infantry", 0.0)) + n
	if p.is_empty():
		return
	enter(f, "men_lost", n)
	if wounded > 0:
		enter(f, "men_shop", wounded)
		_later(p, "people", wounded, w.turn + HEAL_WEEKS)

static func _later(p: Dictionary, kind: String, n: int, due: int) -> void:
	for r in p["repair"]:
		if r["kind"] == kind and int(r["due"]) == due:
			r["n"] = int(r["n"]) + n
			return
	p["repair"].append({"kind": kind, "n": n, "due": due})

func count(ids: Array, kind: String) -> int:
	var n := 0
	for id in ids:
		if w.armies.has(id):
			n += int(of(w.armies[id]).get(kind, 0))
	return n

func write_off(ids: Array, kind: String, n: int, field_ours := false) -> int:
	## One by one from the army that has the most. Returns how many were really there.
	var gone := {}
	var done := 0
	while done < n:
		var best := {}
		for id in ids:
			if w.armies.has(id) and int(of(w.armies[id]).get(kind, 0)) > int(of(best).get(kind, 0) if not best.is_empty() else 0):
				best = w.armies[id]
		if best.is_empty():
			break
		add(best, kind, -1)
		gone[best["faction"]] = int(gone.get(best["faction"], 0)) + 1
		done += 1
	for f in gone:
		_lost(f, kind, gone[f], float(FIXED[1 if field_ours else 0]))
	return done

func _lost(f: String, kind: String, n: int, fixed: float) -> void:
	if not w.factions.has(f) or n <= 0:
		return
	var p := park(f)      # first: it brings an old save to the count by machines
	var l: Dictionary = w.factions[f].get_or_add("losses", {})
	l[kind] = float(l.get(kind, 0.0)) + n
	if p.is_empty():
		return
	enter(f, kind + "_lost", n)
	var back := _carry(p, "fix:" + kind, n * fixed)
	if back > 0:
		enter(f, kind + "_shop", back)
		_later(p, kind, back, w.turn + REPAIR_WEEKS)

func wear(f: String, kind: String, x: float) -> int:
	## Part of a machine is carried over to the next loss.
	return _carry(w.factions[f].get_or_add("wear", {}), kind, x) if w.factions.has(f) else roundi(x)

static func _carry(box: Dictionary, key: String, x: float) -> int:
	var parts: Dictionary = box.get_or_add("part", {})
	var v := float(parts.get(key, 0.0)) + x
	parts[key] = v - floorf(v + 0.0001)
	return int(floorf(v + 0.0001))

func battle(b: Dictionary, side: String, share: float, machines_too := true) -> void:
	## A battle's losses. Counted on the field of Defilade (b[side + "_machines_lost"], whole machines), or a share of those that could come.
	var ids: Array = b[side + "s"]
	var held: bool = b["winner"] == b[side]
	var men = b.get(side + "_people_lost")
	var cars := {}
	for k in KINDS:
		cars[k] = count(ids, k) if machines_too else 0       # those who stayed behind take no room
	var room := part(people(ids), cars)
	if men != null:
		write_off_people(ids, int(men), int(b.get(side + "_people_wounded", 0)))
	else:
		var lost := wear(str(b[side]), "people", people(ids) * room * share)
		write_off_people(ids, lost, roundi(lost * HEALED))
	var known = b.get(side + "_machines_lost")
	for k in KINDS if machines_too else []:
		if known != null:
			write_off(ids, k, int(known.get(k, 0)), held)
			continue
		var came := int(cars[k]) * room
		if came > 0.0:
			write_off(ids, k, wear(str(b[side]), k, came * share), held)

func broken_army(a: Dictionary, surrendered := false) -> void:
	## An army ceases to exist: its last men and some of its machines get away, the rest is gone. Those who surrender are lost.
	var p := park(a["faction"])
	var men := men_of(a)
	if surrendered or p.is_empty():
		_lost_men(a["faction"], men, 0)
	else:
		w.factions[a["faction"]]["stock"]["manpower"] = float(w.factions[a["faction"]]["stock"]["manpower"]) + men
		enter(a["faction"], "men_away", men)
	for k in KINDS:
		var n := int(of(a).get(k, 0))
		var saved := 0 if surrendered or p.is_empty() else int(n * SAVED)
		if saved > 0:
			p["depot"][k] = int(p["depot"].get(k, 0)) + saved
		_lost(a["faction"], k, n - saved, 0.0)

# ------------------------------------------------------------------ the country's park

func _data() -> Dictionary:
	if book.is_empty():
		var path: String = str(w.data_dir).path_join("machines.json")
		var d = w.read_json(path) if w.data_dir != "" and FileAccess.file_exists(path) else null
		book = d if d is Dictionary else {"mix": {"tank": 0.3, "ifv": 0.4, "artillery": 0.3}}
	return book

func park(f: String) -> Dictionary:
	if not sim.nation.active(f):
		return {}
	var fd: Dictionary = w.factions[f]
	if not fd.has("park"):
		var d: Dictionary = _data().get("countries", {}).get(f, {})
		var l: Dictionary = fd.get("losses", {})
		for k in KINDS:
			if l.has(k):
				l[k] = float(l[k]) * float(PER[k])       # an old save counted platoons and squads
		if l.has("infantry"):
			l["infantry"] = roundf(float(l["infantry"]) * SQUAD_MEAN)
		fd["park"] = {"depot": _whole(d.get("depot", {})), "reserve": _whole(d.get("reserve", {})), "repair": [], "part": {}, "now": {}, "weeks": []}
		_open(f)
	return fd["park"]

static func _whole(d: Dictionary) -> Dictionary:
	var out := {}
	for k in KINDS:
		out[k] = int(d.get(k, 0))
	return out

func flow(f: String) -> Dictionary:
	## Machines a week by source, before rounding: {works: {kind: x}, allies: {...}, stores: {...}}.
	var d := _data()
	var own: Dictionary = d.get("countries", {}).get(f, {})
	var war: bool = not w.enemies_of(f).is_empty()
	var out := {"works": {}, "allies": {}, "stores": {}}
	var mix: Dictionary = own.get("mix", d["mix"])
	var favour := str(w.factions[f]["park"].get("favour", ""))
	var made: float = float(sim.nation.income(f)["supply"]) * PER_SUPPLY * running(f) * (1.0 if war else PEACE)
	var plants: Dictionary = sim.estate.machines(f) if sim.power.on() else {}
	var aid: float = maxf(0.0, float(w.factions[f].get("aid_last", 0.0))) * PER_AID
	for k in KINDS:
		out["works"][k] = made * (float(mix.get(k, 0.0)) if favour == "" else float(mix.get(k, 0.0)) * (1.0 - FAVOUR) + (FAVOUR if k == favour else 0.0)) if plants.is_empty() else float(plants[k])
		out["allies"][k] = aid * float(d.get("allies_mix", d["mix"]).get(k, 0.0))
		out["stores"][k] = float(own.get("per_week", {}).get(k, 0.0)) if war else 0.0
	return out

func running(f: String) -> float:
	## Share of the country's industry that works: struck factories stand still.
	var all := 0.0
	var on := 0.0
	for id in w.regions_of(f):
		var r: Dictionary = w.regions[id]
		var x := float(r.get("base_supply", 0.0))
		all += x
		if int(r.get("works_stop", 0)) <= w.turn:
			on += x
	return on / all if all > 0.0 else 0.0

func strike_works(region: String, weeks := STRUCK) -> bool:
	## A deep strike on a region that makes something: its factories stop for some weeks.
	var r: Dictionary = w.regions[region]
	if float(r.get("base_supply", 0.0)) <= 0.0 or not sim.nation.active(r["owner"]):
		return false
	r["works_stop"] = maxi(int(r.get("works_stop", 0)), w.turn + weeks)
	return true

func _week(f: String, p: Dictionary, turn: int, rate: Dictionary) -> Dictionary:
	## What one week brings: changes p (the park or a copy of it). {source: {kind: n}}
	var out := {}
	var peace: bool = w.enemies_of(f).is_empty()
	for s in rate:
		out[s] = {}
		for k in KINDS:
			if peace and int(p["depot"].get(k, 0)) >= PEACE_DEPOT and not sim.power.on():
				continue
			if float(rate[s][k]) <= 0.0:
				continue
			var n := _carry(p, s + ":" + k, float(rate[s][k]))
			if s == "stores":
				n = mini(n, int(p["reserve"].get(k, 0)))
				p["reserve"][k] = int(p["reserve"].get(k, 0)) - n
			if n > 0:
				out[s][k] = n
	out["repair"] = {}
	for r in p["repair"]:
		if int(r["due"]) <= turn:
			out["repair"][r["kind"]] = int(out["repair"].get(r["kind"], 0)) + int(r["n"])
	p["repair"] = p["repair"].filter(func(r): return int(r["due"]) > turn)
	for s in out:
		for k in out[s]:
			if k == "people":
				continue
			p["depot"][k] = int(p["depot"].get(k, 0)) + int(out[s][k])
	return out

func forecast(f: String, weeks := 4) -> Array:
	## [{source: {kind: n}} for the next week, the one after ...], if nothing changes.
	var p := park(f)
	if p.is_empty():
		return []
	var copy: Dictionary = {"depot": p["depot"].duplicate(), "reserve": p["reserve"].duplicate(), "repair": p["repair"].duplicate(true), "part": p["part"].duplicate()}
	var rate := flow(f)
	var out := []
	for i in weeks:
		out.append(_week(f, copy, w.turn + i, rate))
	return out

func arrive() -> void:
	## Beginning of the week.
	for f in w.factions:
		if not w.factions[f]["alive"] or park(f).is_empty():
			continue
		var came := _week(f, park(f), w.turn, flow(f))
		for s in came:
			for k in came[s]:
				if k == "people":
					w.factions[f]["stock"]["manpower"] = float(w.factions[f]["stock"]["manpower"]) + int(came[s][k])
					enter(f, "men_healed", int(came[s][k]))
				else:
					enter(f, "%s_%s" % [k, s], int(came[s][k]))

func gift(id: String, line := "gift") -> void:
	## A whole formation that did not come out of the reserve: an event, a government programme; line "lent": an ally's, under our orders for a time.
	var a: Dictionary = w.armies[id]
	enter(a["faction"], "men_" + line, men_of(a))
	for k in KINDS:
		enter(a["faction"], "%s_%s" % [k, line], int(of(a).get(k, 0)))

func issue_all() -> void:
	## After the economy: the week's supplies are in.
	for f in w.factions:
		if w.factions[f]["alive"] and not park(f).is_empty() and (sim.power.on() or not w.enemies_of(f).is_empty()) and not park(f).get("by_hand", false):
			issue(f)

func recruits(f: String, called: float, box = null) -> Dictionary:
	## Men of one week: {call, aid}. aid = the fixed help of the scenario and the volunteers who come with the allies' convoys.
	var fd: Dictionary = w.factions[f]
	var from_abroad := maxf(0.0, float(fd.get("aid_last", 0.0))) / float(sim.nation.AID_MANPOWER)
	if not w.enemies_of(f).is_empty():
		from_abroad += float(fd.get("aid", {}).get("manpower", 0.0))
	var b: Dictionary = fd.get_or_add("wear", {}) if box == null else box
	return {"call": _carry(b, "call", called), "aid": _carry(b, "volunteers", from_abroad)}

func recruits_ahead(f: String, weeks := 4) -> Array:
	## Men of the next weeks, if nothing changes: the same sum as the economy's.
	var box: Dictionary = w.factions[f].get("wear", {}).duplicate(true)
	var called: float = float(sim.week_income(f)["manpower"])
	return range(weeks).map(func(_i): return recruits(f, called, box))

func issue(f: String) -> void:
	## From the depot to the armies: the front first, whoever has the least first.
	var p := park(f)
	var st: Dictionary = w.factions[f]["stock"]
	var armies: Array = w.armies_of(f).filter(func(a): return sim.logistics.army_level(a) > 0.0)
	var front := armies.filter(func(a): return w.regions[a["region"]]["neighbors"].any(func(n): return w.at_war(f, w.regions[n]["owner"])))
	for k in KINDS:
		for list in [front, armies]:
			while int(p["depot"].get(k, 0)) > 0 and float(st["supply"]) - float(ISSUE[k]) >= KEEP:
				var best := {}
				for a in list:
					var n := int(of(a).get(k, 0))
					if n < int(FULL[k]) and (best.is_empty() or n < int(of(best).get(k, 0))):
						best = a
				if best.is_empty():
					break
				add(best, k, 1)
				p["depot"][k] = int(p["depot"][k]) - 1
				st["supply"] = float(st["supply"]) - float(ISSUE[k])
				enter(f, k + "_issued", 1)

func can_equip(f: String, unit_counts: Dictionary) -> bool:
	## New platoons of a country with a park need machines from the depot.
	var p := park(f)
	return p.is_empty() or KINDS.all(func(k): return int(p["depot"].get(k, 0)) >= int(unit_counts.get(k, 0)) * int(PER[k]))

func equip(f: String, unit_counts: Dictionary) -> void:
	var p := park(f)
	for k in KINDS if not p.is_empty() else []:
		p["depot"][k] = int(p["depot"].get(k, 0)) - int(unit_counts.get(k, 0)) * int(PER[k])

# ------------------------------------------------------------------ the player's hand

func fill(a: Dictionary, n: int, pay := true) -> int:
	## Men from the reserve into the gaps of the army's squads. Returns how many went.
	var st: Dictionary = w.factions[a["faction"]]["stock"]
	n = mini(mini(n, establishment(a) - men_of(a)), int(float(st["manpower"])))
	if pay:
		n = mini(n, int(float(st["supply"]) / MAN_FILL))
	if n <= 0:
		return 0
	set_men(a, men_of(a) + n)
	st["manpower"] = float(st["manpower"]) - n
	if pay:
		st["supply"] = float(st["supply"]) - n * MAN_FILL
	enter(a["faction"], "men_fill", n)
	return n

static func _join(a: Dictionary, n: int) -> int:
	## Men join an army: gaps first, then new rifle squads. Returns how many of them needed new squads.
	var gaps := mini(n, establishment(a) - men_of(a))
	var fresh := n - gaps
	var now := men_of(a) + n
	if fresh > 0:
		a["units"]["rifles"] = int(a["units"].get("rifles", 0)) + ceili(fresh / float(men_in("rifles")))
	set_men(a, now)
	return fresh

static func _part(a: Dictionary, n: int) -> void:
	## Men leave an army for good: its rifle squads get fewer, so nobody is sent in their place.
	var now := men_of(a) - n
	var squads := mini(int(a["units"].get("rifles", 0)), n / men_in("rifles"))
	a["units"]["rifles"] = int(a["units"].get("rifles", 0)) - squads
	if a["units"]["rifles"] <= 0:
		a["units"].erase("rifles")
	set_men(a, now)

func can_send(f: String, from: String, to: String, what: String) -> String:
	## "" or why not.
	for id in [from, to]:
		if id != "" and (not w.armies.has(id) or w.armies[id]["faction"] != f):
			return Words.pick("Такой армии нет", "There is no such army")
	if from == to:
		return Words.pick("Выберите, куда передать", "Choose where to send them")
	if from != "" and to != "":
		var a: String = w.armies[from]["region"]
		var b: String = w.armies[to]["region"]
		if a != b and not w.in_march(a, b, f):
			return Words.pick("Армии стоят не рядом", "The armies are not next to each other")
	for id in [from, to]:
		if id != "" and sim.logistics.army_level(w.armies[id]) <= 0.0 and (from == "" or to == ""):
			return Words.pick("Дорога к армии перерезана", "The road to the army is cut")
	if from != "" and what == "people" and men_of(w.armies[from]) - men_in("rifles") < 0.3 * establishment(w.armies[from]):
		return Words.pick("Армия останется без людей", "The army would be left without men")
	return ""

func transfer(f: String, from: String, to: String, what: String, n: int) -> Dictionary:
	## what = "people" or a kind of machine. {ok, n, text}
	var no := can_send(f, from, to, what)
	if no != "":
		return {"ok": false, "n": 0, "text": no}
	var p := park(f)
	if p.is_empty():
		return {"ok": false, "n": 0, "text": ""}
	var st: Dictionary = w.factions[f]["stock"]
	var men_too := what == "people"
	var has := 0
	if from == "":
		has = int(float(st["manpower"])) if men_too else int(p["depot"].get(what, 0))
	else:
		has = men_of(w.armies[from]) - ceili(0.3 * establishment(w.armies[from])) if men_too else int(of(w.armies[from]).get(what, 0))
	n = mini(n, has)
	if from == "":      # out of the reserve: arms and fuel are paid for
		var price := MAN_NEW if men_too else float(ISSUE[what])
		n = mini(n, int(float(st["supply"]) / price))
		if n <= 0 and has > 0:
			return {"ok": false, "n": 0, "text": Words.pick("Не хватает припасов", "Not enough supplies")}
	if n <= 0:
		return {"ok": false, "n": 0, "text": Words.pick("Передавать нечего", "There is nothing to send")}
	if men_too:
		if from == "":
			st["manpower"] = float(st["manpower"]) - n
			enter(f, "men_new", n)
		else:
			_part(w.armies[from], n)
		if to == "":
			st["manpower"] = float(st["manpower"]) + n
			enter(f, "men_new", -n)
		else:
			var fresh := _join(w.armies[to], n)
			if from == "":
				st["supply"] = float(st["supply"]) - fresh * MAN_NEW - (n - fresh) * MAN_FILL
	else:
		if from == "":
			p["depot"][what] = int(p["depot"][what]) - n
			st["supply"] = float(st["supply"]) - n * float(ISSUE[what])
			enter(f, what + "_issued", n)
		else:
			add(w.armies[from], what, -n)
		if to == "":
			p["depot"][what] = int(p["depot"].get(what, 0)) + n
			enter(f, what + "_issued", -n)
		else:
			add(w.armies[to], what, n)
	return {"ok": true, "n": n, "text": ""}

# ------------------------------------------------------------------ the week in numbers

const TRIM := 3          # a third of the squads goes home at a time

static func spare_squads(a: Dictionary) -> Dictionary:
	## What trim() takes: {kind: squads}. The last squad of every kind stays.
	var out := {}
	for k in a["units"]:
		var n := int(a["units"][k])
		if not PER.has(k) and n >= 2:
			out[k] = maxi(1, n / TRIM)
	return out

func trimmed_need(id: String) -> float:
	## Supplies a week that trim() would save.
	return sim.logistics.army_need({"units": spare_squads(w.armies[id])}) if w.armies.has(id) else 0.0

func can_trim(f: String, id: String) -> String:
	## "" or why not.
	if not w.armies.has(id) or w.armies[id]["faction"] != f:
		return Words.pick("Такой армии нет", "There is no such army")
	if sim.logistics.army_level(w.armies[id]) <= 0.0:
		return Words.pick("Дорога к армии перерезана", "The road to the army is cut")
	if spare_squads(w.armies[id]).is_empty():
		return Words.pick("Армия и так мала", "The army is small already")
	return ""

func trim(f: String, id: String) -> Dictionary:
	## The player sends squads home: the bill of an army goes by its squads, manned or not, and after a war a country could feed them no longer.
	## The empty squads go first, the men without a place return to the reserve. {ok, n = men, text}
	var no := can_trim(f, id)
	if no != "" or park(f).is_empty():
		return {"ok": false, "n": 0, "text": no}
	var a: Dictionary = w.armies[id]
	var men_now := men_of(a)
	var gone := spare_squads(a)
	for k in gone:
		a["units"][k] = int(a["units"][k]) - int(gone[k])
	set_men(a, mini(men_now, establishment(a)))
	var home := men_now - int(a["people"])
	w.factions[f]["stock"]["manpower"] = float(w.factions[f]["stock"]["manpower"]) + home
	enter(f, "men_new", -home)
	return {"ok": true, "n": home, "text": Words.pick("Армия сокращена, в запас вернулось людей: %d", "The army has been cut, men back in the reserve: %d") % home}

func trim_all_plan(f: String) -> Dictionary:
	## What trim_all() would do, before anything is done: {armies: [ids], men, supply = saved a week}.
	var out := {"armies": [], "men": 0, "supply": 0.0}
	for a in w.armies_of(f):
		if can_trim(f, a["id"]) != "":
			continue
		var gone := spare_squads(a)
		out["armies"].append(a["id"])
		out["men"] += maxi(0, men_of(a) - establishment(a) + establishment({"units": gone}))
		out["supply"] += trimmed_need(a["id"])
	return out

func trim_all(f: String) -> int:
	## Every army that can be cut, cut once. Men who went back to the reserve.
	var home := 0
	for id in trim_all_plan(f)["armies"]:
		home += int(trim(f, id)["n"])
	return home

func enter(f: String, key: String, n: float) -> void:
	## One line of the week's ledger: men_call, men_aid, men_new, men_fill, men_gift, men_lost, men_passed (back to an ally), men_lent (an ally's, under our orders), men_guard (townsfolk who fell in the home guard: they are in men_lost, but were in no army); KIND_works, _gift, _allies, _stores, _repair, _lost, _passed, _lent, _shop, _issued.
	if n != 0.0 and w.factions.has(f) and w.factions[f].has("park"):
		var now: Dictionary = w.factions[f]["park"]["now"]
		now[key] = float(now.get(key, 0.0)) + n

func field(f: String, kind: String) -> int:
	return count(w.armies_of(f).map(func(a): return a["id"]), kind)

func men(f: String) -> int:
	## Soldiers in the armies.
	return people(w.armies_of(f).map(func(a): return a["id"]))

func _open(f: String) -> void:
	var p: Dictionary = w.factions[f]["park"]
	p["now"] = {"turn": w.turn, "men_start": float(w.factions[f]["stock"]["manpower"])}

func close_week() -> void:
	## End of the week: the ledger is finished and a new one begins.
	for f in w.factions:
		if not w.factions[f]["alive"] or park(f).is_empty():
			continue
		var p := park(f)
		var n: Dictionary = p["now"]
		n["men_stock"] = float(w.factions[f]["stock"]["manpower"])
		n["men_field"] = men(f)
		# Whatever else changed the reserve: events, deals, special operations.
		n["men_other"] = n["men_stock"] - float(n["men_start"]) - float(n.get("men_call", 0.0)) - float(n.get("men_aid", 0.0)) - float(n.get("men_healed", 0.0)) \
			- float(n.get("men_away", 0.0)) \
			+ float(n.get("men_new", 0.0)) + float(n.get("men_fill", 0.0))
		for k in KINDS:
			n[k + "_field"] = field(f, k)
			n[k + "_depot"] = int(p["depot"].get(k, 0))
		n["running"] = running(f)
		p["weeks"].append(n)
		if p["weeks"].size() > (KEPT_WEEKS if not w.factions[f].get("ai", true) else 1):
			p["weeks"].pop_front()

func open_week() -> void:
	## After w.turn has moved on.
	for f in w.factions:
		if w.factions[f].has("park"):
			_open(f)
