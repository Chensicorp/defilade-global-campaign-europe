extends RefCounted
## The campaign "Europe" (docs/design/19-europe-campaign.md): one book for every European country of NATO.
## The player's country leads the common staff. A hotbed at home, first strikes, the invasion, the turning point; the front in
## Ukraine goes on fighting and stays where it is (gc_world.frozen).
## Switched on only by begin_new(), at the start of a new campaign: a sandbox save or another campaign never gets it.
##   words       europe_words.json: names and people of every country in every form; type, hot_region, gate_region, ally
##   events      europe_events.json: ordinary events of gc_events with THIS / HOT / GATE / CAPITAL / ALLY in place of names
##   blows       every few weeks a new Russian force comes to the player's gate or to an ally, by land, by sea or by air
##   council     0..100, how far the allies follow the common staff: how many of their armies march where it says, how many they lend
##   drive       what the invasion still has; blows beaten off and battles of the player eat it up
## State, saved with the world: factions[player].europe = {act, began, east, deeds, swell, council, hot, risen, drive, crews, main, n,
##   blow, blows, next, asked, ending}; armies[id].lent = the country it belongs to, armies[id].common = it follows the staff.

const Tx := preload("gc_text.gd")
const Lang := preload("gc_lang.gd")
const Names := preload("gc_names.gd")
const Words := preload("gc_staff_words.gd")
const Difficulty := preload("gc_difficulty.gd")
const FOE := "RUS"
const HELPER := "BLR"
const GREY := "grey"               # the men without insignia of the first strikes
const RISING := "eu_rising"
const PACT := "NATO"
const PACTS := ["NATO", "SHIELD"]
const EXTRA := ["LUX"]             # in the alliance, though the scenario gives it no pact
const FROZEN := ["RUS|UKR", "BLR|UKR"]
const ACTS := [1, 12, 24, 52]      # the first week of every act
const RISE_WEEK := 6
const LEAD := 3                    # weeks ahead the intelligence sees a blow
const EVERY := {2: 6, 3: 4, 4: 5}
const PATTERN := {"border": "HAHHA", "sea": "HAAHA", "rear": "HAHAA"}      # where the blows fall: at home or on an ally
const POWER := {2: 6.0, 3: 18.0, 4: 28.0}
const POWER_GROWS := 0.25          # a week of the invasion
const AT_HOME := 0.3               # a blow at home against the player's army: the mean of what he had and what he has
const HOME_LEAST := 8.0
const BLOW_LEAST := 8.0            # ... and no blow at home is weaker than this: with less, five men came ashore against a hundred
const ARMS := 0.3                  # how much an ally arms itself beyond its army of peace, by act and by the trust in the staff
## The seas shut in behind straits; every other coast is open to the ocean. A fleet that has no harbour on a sea does not come from it.
const BALTIC := ["rus_petersburg", "rus_kaliningrad", "pol_pomerania", "ltu_lithuania", "lva_latvia", "est_estonia", "fin_helsinki", "fin_central",
	"swe_skane", "swe_stockholm", "swe_central", "swe_north"]
const BLACK := ["rus_krasnodar", "rus_rostov", "rus_taganrog", "bgr_varna", "rou_dobruja", "tur_istanbul"]
const FOOT := ["rifles", "mg", "rifles", "at", "mortar", "rifles"]     # from the sea and the air, and one unit of carriers that swim and drop: on foot alone nobody reached a trench (Luxembourg, 23 men against 21: we lost nobody)
const HEAVY := ["tank", "rifles", "ifv", "rifles", "mg", "rifles", "at", "artillery"]
const FORCE := [[0.0, 1.9], [15.0, 1.7], [35.0, 1.25], [60.0, 1.0], [80.0, 0.75], [100.0, 0.55]]
const TIDE := 1.5
const SWELL := 0.015
const SWELL_MAX := 0.5
const BEATEN := 10.0
const THROUGH := 4.0
const GRADES := {"victory": 0.5, "covered": 0.5, "decisive": 2.0, "heroic": 4.0, "rout": -1.0, "defeat": -0.5}
const FLOW := 2.5
const HELD := 0.03                 # share of the alliance's land in foreign hands that does not spoil a victory: the invaders leave it with the peace
const BROKEN := 1.0                # the invasion is spent at the end when it has less than this
const STANDS := 0.85               # share of the alliance's land that is still free: Europe stood
const TORN := 0.5                  # share of the country in rebel hands ...
const TORN_WEEKS := 14             # ... for so many weeks on end: it has fallen apart. With the capital gone it is over at once
const RISEN_MOST := [6.0, 1.2]      # the rising stops gathering men at the least of power, or at this share of the army the country began with
const TOWN := ["ea_hot", "ea_talks", "ea_guard", "ea_ring", "ea_ring_end", "ea_storm"]
const PUT_OUT := 30.0              # a hotbed under this never becomes a rising
const HOPE_WEEKS := 6              # a small country with its land taken has so long to win it back
const GUARD := 1.3                 # the staff wants so much more than the blow it waits for
const SMALL := 3                   # regions of a small country
const RISEN_POWER := 25.0          # the rising is at full size in a country with such an army
const OCCUPIED := 4                # weeks in foreign hands before the stories of an occupied town begin
const LEND := {"every": 6, "council": -6.0, "least": 30.0, "keep": 1}
const CREW := 0.04
const TEAM := ["chief", "field", "minister", "diplomat", "interior", "spy"]      # who takes an errand from the player
const AROUND := ["rival", "reporter", "captain", "rebel"]
const ERRAND_EVERY := 4
const FOILED := 0.8                # the next blow after the intelligence has spoilt its loading
const FORT_MAX := 5.0
const CREWS_MAX := 5
const KEEPS_WEEKS := 6.0

var w = null
var sim = null
var words := {}
var rng := RandomNumberGenerator.new()
var _me := ""

func _init(world, simulation) -> void:
	w = world
	sim = simulation

# ------------------------------------------------------------------ who and where

func me() -> String:
	## The player's country when this campaign is played, else "".
	if _me == "" or not w.factions.get(_me, {}).has("europe"):
		_me = ""
		for f in w.factions:
			if w.factions[f].has("europe") and not w.factions[f].get("ai", true):
				_me = f
	return _me

func on() -> bool:
	return me() != ""

func of() -> Dictionary:
	return w.factions.get(me(), {}).get("europe", {})

func _read() -> void:
	if words.is_empty() and w.events_dir != "":
		var d = sim.events._read(sim.events.folder().path_join("europe_words.json"))
		if d is Dictionary:
			words = d.get("countries", {})

func countries() -> Array:
	## Whom the campaign can be played for: every European country of the alliance.
	_read()
	return words.keys().filter(func(f): return w.factions.has(f) and sim.nation.active(f) and (w.alliance_of(f) in PACTS or f in EXTRA))

func book(f := "") -> Dictionary:
	return words.get(me() if f == "" else f, {})

func surnames(f: String) -> Dictionary:
	## For the invented generals of the alliance; the people around the player keep their names to themselves.
	if f == RISING:
		f = me()          # they are people of the same country
	if not _is_member(f):
		return {}
	var out: Dictionary = Names.surnames(f)
	var words_: Dictionary = book(f).get("words", {})
	for who in TEAM + AROUND:
		var full := str(words_.get(who, {}).get("en", {}).get("nom", ""))
		for n in out.keys():
			if full.ends_with(" " + n):
				out.erase(n)
	return out

func _is_member(f: String) -> bool:
	return w.alliance_of(f) == PACT

func type() -> String:
	return str(book().get("type", "sea"))

func place(spec: String) -> String:
	match spec:
		"HOT": return str(book().get("hot_region", ""))
		"GATE": return str(book().get("gate_region", ""))
		"ALLY": return str(book(str(book().get("ally", ""))).get("gate_region", ""))
		"CAPITAL": return str(w.factions[me()]["capital"])
	return spec

func members() -> Array:
	return w.factions.keys().filter(func(f): return w.alliance_of(f) == PACT and w.factions[f]["alive"])

func foes() -> Array:
	return [FOE, HELPER, GREY]

func _ours(id: String) -> bool:
	## Land of the alliance, whoever holds it.
	return w.alliance_of(str(w.regions[id].get("core", ""))) == PACT

func taken() -> Array:
	## Land of the alliance in the hands of Russia, Belarus or the men without insignia.
	return w.regions.keys().filter(func(id): return w.regions[id]["owner"] in foes() and _ours(id))

func week() -> int:
	return int(w.turn) - int(of().get("began", w.turn)) + 1

func act() -> int:
	return int(of().get("act", 0))

# ------------------------------------------------------------------ the start

func begin_new(f: String) -> bool:
	## Once, from gc_campaign.new_game().
	if not f in countries():
		return false
	w.factions[f]["europe"] = {"act": 1, "began": int(w.turn), "east": 35.0, "deeds": 0.0, "swell": 0.0, "council": 50.0, "hot": 45.0, "risen": false,
		"drive": 100.0, "crews": 0, "main": "", "n": 0, "blow": {}, "blows": [], "next": w.turn + ACTS[1], "asked": -99, "ending": "", "armies": {}, "errand": -99, "errands": {}, "foiled": false, "gone": {}, "last": [], "torn": 0, "fell": 0}
	for c in countries():
		w.factions[c]["alliance"] = PACT
		w.factions[f]["europe"]["armies"][c] = snappedf(sim.diplomacy.power(c), 0.1)
	w.frozen = FROZEN.duplicate()
	for m in w.factions.keys():
		# One rising at home, and it has a name of its own.
		if str(w.factions[m].get("movement", "")) != "" and w.at_war(m, f) and m != GREY:
			_settle(m, f)
	for id in w.regions_of(GREY):         # nobody has come to the alliance yet: the first strike is still ahead
		if _ours(id):
			w.hotspots = w.hotspots.filter(func(h): return str(h["region"]) != id)
			_settle(GREY, str(w.regions[id]["core"]))
	begin()
	return true

func _settle(m: String, f: String) -> void:
	for id in w.regions_of(m):
		if str(w.regions[id].get("core", "")) == f:
			for a in w.armies_in(id, m):
				sim.dissolve(a)
			w.set_owner(id, f)
			w.regions[id]["fort"] = 0.0
	w.factions[m].erase("losses")          # they went home, nobody fell
	if w.regions_of(m).is_empty():
		w.make_peace(m, f)
		w.factions[m]["alive"] = false
		w.factions[m]["lives"] = 0

func begin() -> void:
	## At every start and after loading: the events of the book take the names of the player's country.
	_me = ""
	sim.nation.surnames = surnames if on() else Callable()
	if not on():
		return
	_read()
	var f := me()
	var name: Dictionary = book().get("words", {}).get("rising", {})
	sim.events.movements[RISING] = {"name_ru": str(name.get("ru", {}).get("nom", "Вольные округа")), "name": str(name.get("en", {}).get("nom", "Free Districts")),
		"color": "#7a4b2a", "type": "separatist", "sponsor": FOE, "stock": {"supply": 300.0, "manpower": 400.0},
		"claims": w.regions.keys().filter(func(id): return str(w.regions[id].get("core", "")) == f)}
	w.unborn = {RISING: [sim.events.movements[RISING]["name_ru"], sim.events.movements[RISING]["name"]]}
	var d = sim.events._read(sim.events.folder().path_join("europe_events.json"))
	for e in (d.get("events", []) if d is Dictionary else []):
		var x: Dictionary = e.duplicate(true)
		x["country"] = f
		x["book"] = true
		if str(x.get("region", "ANY")) == "ANY":
			x.erase("region")
		else:
			x["region"] = place(str(x["region"]))
		sim.events.events[str(x["id"])] = x

func muted(e: Dictionary) -> bool:
	## The common events of the world that would end the war in Ukraine, begin the great one before its time or break up the alliance.
	if not on() or e.get("book", false):
		return false
	if e.has("_eu"):
		return e["_eu"]
	var bad := false
	for o in e.get("options", []):
		var all: Array = o.get("effects", []).duplicate()
		for x in o.get("outcomes", []):
			all.append_array(x.get("effects", []))
		for ef in all:
			var pair := [str(ef.get("a", "")), str(ef.get("b", ""))]
			match str(ef.get("do", "")):
				"peace", "war":
					bad = bad or (FOE in pair and pair.any(func(p): return p == "UKR" or p in members() or p == "THIS")) or (HELPER in pair and "UKR" in pair)
				"alliance":
					bad = bad or str(e.get("country", "")) in members()
				"landing":
					bad = bad or str(ef.get("region", "")).begins_with("ukr_")
	e["_eu"] = bad
	return bad

# ------------------------------------------------------------------ the words

func word(name: String, form: String, f := "") -> String:
	var x: Dictionary = book(f).get("words", {}).get(name, {})
	if form == "full":
		return str(x.get("full", {}).get(Tx.lang, ""))
	var forms: Dictionary = x.get(Tx.lang, {})
	return str(forms.get("nom" if form == "" else form, forms.get("nom", "")))

func shown(e: Dictionary) -> Dictionary:
	return _fill(Lang.all(e))

func _fill(x):
	if x is String:
		return sim.events.radiant.fill(x, {"book": true})
	if x is Array:
		return x.map(_fill)
	if x is Dictionary:
		var out := {}
		for k in x:
			out[k] = _fill(x[k]) if k in ["title", "text", "after", "hint", "epilogue", "options", "outcomes"] else x[k]
		return out
	return x

func new_a_week() -> int:
	return 2 if week() >= ACTS[2] and week() <= ACTS[2] + 7 else 1

func answered(id: String, option: int) -> void:
	if id.begins_with("ge_"):
		of()["last"] = [id, option]

func epilogue() -> String:
	## What became of everybody, by the last answer of the player; in the language of the interface.
	var last: Array = of().get("last", [])
	if last.is_empty():
		return ""
	var o: Array = sim.events.card(last[0]).get("options", [])
	return str(o[int(last[1])].get("epilogue", "")) if int(last[1]) < o.size() else ""

func condition(c: Dictionary) -> bool:
	if not on():
		return false
	if c.has("week"):
		return week() >= int(c["week"][0]) and week() <= int(c["week"][1])
	if c.has("type"):
		var kinds: Array = c["type"] if c["type"] is Array else [c["type"]]
		return type() in kinds or me() in kinds      # "border", "sea", "rear" or the code of a country
	if c.has("held") or c.has("lost"):
		var r := place(str(c.get("held", c.get("lost"))))
		if not w.regions.has(r):
			return false
		var ours: bool = str(w.regions[r]["owner"]) == str(w.regions[r].get("core", ""))
		return ours if c.has("held") else (not ours and w.turn - int(of()["gone"].get(r, w.turn)) >= OCCUPIED)
	if c.has("council") or c.has("hotbed"):
		return sim.events._compare(float(of()["council" if c.has("council") else "hot"]), c)
	var x := float(of()["east"])
	return str(c["east"]) == ("low" if x < 30.0 else ("high" if x >= 60.0 else "mid"))

func effect(ef: Dictionary) -> void:
	if not on():
		return
	var s := of()
	var add := float(ef.get("add", 0))
	match str(ef["do"]):
		"east": s["deeds"] = clampf(float(s["deeds"]) + add, -30.0, 30.0)
		"council": trust(add)
		"hotbed":
			s["hot"] = clampf(float(s["hot"]) + add, 0.0, 100.0)
			if s["risen"] and add > 0.0:
				_pay(add * 10.0)
		"crews": s["crews"] = clampi(int(s["crews"]) + int(add), 0, CREWS_MAX)
		"send": _send(int(ef.get("brigades", 1)))

func describe(ef: Dictionary) -> String:
	## A line for the window of an event; "" where the player finds out for himself.
	var add := float(ef.get("add", 0))
	match str(ef["do"]):
		"council":
			return Words.pick("союзники больше доверяют вашему штабу", "the allies trust your staff more") if add > 0.0 else Words.pick("союзники меньше доверяют вашему штабу", "the allies trust your staff less")
		"hotbed":
			return Words.pick("мятежники получают поддержку", "the rebels gain support") if add > 0.0 else Words.pick("мятежники теряют поддержку", "the rebels lose support")
		"crews":
			return Words.pick("в страну приедут расчёты дронов", "drone crews come to the country") if add > 0.0 else Words.pick("расчёты дронов уедут", "drone crews leave")
		"send":
			var n := int(ef.get("brigades", 1))
			return Words.pick("наши войска отправятся к союзнику", "our troops go to an ally") if n > 0 else Words.pick("наши войска вернутся домой", "our troops come home")
	return ""

func trust(add: float) -> void:
	of()["council"] = clampf(float(of()["council"]) + add, 0.0, 100.0)

func _send(n: int) -> void:
	## By rail within the week, the strongest of those who are free.
	var f := me()
	var to := place("ALLY") if n > 0 else str(w.factions[f]["capital"])
	if not w.regions.has(to) or not w.allied(f, w.regions[to]["owner"]):
		return
	var free: Array = w.armies_of(f).filter(func(a): return not a.has("lent") and (str(w.regions[a["region"]]["owner"]) == f) == (n > 0) and w.hostile_power_in(a["region"], f) <= 0.0 and sim.offensives.op_of_army(a["id"]).is_empty())
	free.sort_custom(func(a, b): return [-w.army_power(a), str(a["id"])] < [-w.army_power(b), str(b["id"])])
	for a in free.slice(0, mini(absi(n), maxi(0, free.size() - 1) if n > 0 else free.size())):
		a["region"] = to
		a["move_to"] = ""
		a.erase("goal")

# ------------------------------------------------------------------ the week

func _roll(tag: String) -> float:
	rng.seed = hash("%d|%d|europe|%s" % [w.seed, w.turn, tag])
	return rng.randf()

func force() -> float:
	var x := float(of()["east"])
	var k := float(FORCE[-1][1])
	for i in range(1, FORCE.size()):
		if x <= float(FORCE[i][0]):
			var a: Array = FORCE[i - 1]
			var b: Array = FORCE[i]
			k = lerpf(a[1], b[1], (x - a[0]) / (b[0] - a[0]))
			break
	return k + float(of()["swell"])

func end_turn() -> void:
	if not on() or str(of()["ending"]) != "":
		return
	var s := of()
	var aim: float = 10.0 + 70.0 * sim.nation.aid_share(me()) / sim.nation.AID_MAX + float(s["deeds"])
	s["east"] = clampf(move_toward(float(s["east"]), aim, TIDE), 0.0, 100.0)
	s["swell"] = clampf(float(s["swell"]) + (35.0 - float(s["east"])) / 35.0 * SWELL, 0.0, SWELL_MAX)
	var a := 1
	for i in ACTS.size():
		if week() + 1 >= int(ACTS[i]):
			a = i + 1
	if a > act():
		s["act"] = a
		_act(a)
	_hotbed()
	var land: Array = sim.outcome.home(me())
	s["torn"] = int(s["torn"]) + 1 if w.land_in(land.filter(func(id): return w.regions[id]["owner"] == RISING)) > TORN * w.land_in(land) else 0
	if not sim.outcome.overrun(me()):
		s["fell"] = 0
	elif not land.any(func(id): return w.at_war(me(), w.regions[id]["owner"])):
		pass                         # a truce: nobody can win anything back, so the weeks do not count
	else:
		s["fell"] = int(s["fell"]) + 1
		if int(s["fell"]) == 1 and holds_on(me()):
			w.note("blow", Words.pick("Противник занял нашу столицу: %s. Ваши войска и союзники ещё могут её отбить", "The enemy has taken our capital: %s. Your troops and the allies can still win it back") % w.regions[place("CAPITAL")]["name"], {"region": place("CAPITAL"), "faction": me()})
	_standing_front()
	_count_blows()
	_blows()
	for r in [place("HOT"), place("GATE"), place("ALLY")]:
		if w.regions.has(r) and str(w.regions[r]["owner"]) != str(w.regions[r].get("core", "")):
			if not s["gone"].has(r):
				s["gone"][r] = w.turn
		else:
			s["gone"].erase(r)
	_council()
	if act() >= 3:
		s["drive"] = clampf(float(s["drive"]) + (force() - 1.0) * FLOW, 0.0, 130.0)

func _tell(id: String, region: String) -> void:
	var e: Dictionary = sim.events.events.get(id, {})
	if not e.is_empty() and not w.events_done.has(id):
		sim.events.fire(e, me(), region)

func _act(a: int) -> void:
	if a == 3:
		_war()
		_tell("eu_war", place("ALLY"))
	elif a == 4:
		_tell("eu_turn", place("CAPITAL"))

func _war() -> void:
	## Russia opens the great war, Belarus lets its troops through and is in it from the first day.
	var first := str(book().get("ally", ""))
	w.declare_war(FOE, first if first in members() else me())
	for f in members():
		w.open_war(FOE, f)
		w.mark_aggressor(FOE, f)
		w.open_war(HELPER, f)
		w.mark_aggressor(HELPER, f)
		if f != me() and sim.outcome.home(me()).size() <= SMALL and w.factions.has(RISING) and w.factions[RISING]["alive"]:
			w.open_war(RISING, f)        # a small country does not have to put it down alone any more
	of()["next"] = w.turn

func _pay(supply: float) -> void:
	if w.factions.has(RISING) and w.factions[RISING]["alive"]:
		var st: Dictionary = w.factions[RISING]["stock"]
		st["supply"] = float(st["supply"]) + supply
		st["manpower"] = float(st["manpower"]) + supply

func may_rise(region: String) -> bool:
	## A small country loses one town to a revolt; the others have to be taken in battle.
	if not on() or str(w.regions[region].get("core", "")) != me():
		return true
	var land: Array = sim.outcome.home(me())
	return land.size() > SMALL or not land.any(func(id): return w.regions[id]["owner"] != me())

func size_of_rising() -> float:
	## A small country has a small rising.
	return clampf(float(of()["armies"].get(me(), RISEN_POWER)) / RISEN_POWER, 0.4, 1.2)

func _talking() -> bool:
	## The story of the town is still going on: talks, an agreement or a siege. It does not rise in the middle of it.
	return w.scheduled.any(func(x): return str(x["id"]) in TOWN) or w.player_events.any(func(x): return str(x["id"]) in TOWN)

func _hotbed() -> void:
	var s := of()
	var r := place("HOT")
	if not s["risen"]:
		if week() < RISE_WEEK or _talking() or not w.regions.has(r) or w.regions[r]["owner"] != me():
			return
		s["risen"] = true
		if float(s["hot"]) < PUT_OUT:
			return                    # it was put out before it broke into flames
		var n := clampi(roundi((3.0 + float(s["hot"]) / 25.0) * size_of_rising()), 2, 8)
		if r != str(w.factions[me()]["capital"]) and sim.events.rise(RISING, r, {"rifles": n, "mg": 1, "at": 1, "mortar": 1}):
			if size_of_rising() < 0.8:      # few hands to dig with
				w.regions[r]["fort"] = minf(1.0, float(w.regions[r].get("fort", 0)))
			_tell("eu_rising", r)
		else:
			w.regions[r]["unrest"] = maxi(int(w.regions[r].get("unrest", 0)), 6)
		return
	_pay(float(s["hot"]) * 0.4 * force() * size_of_rising())

# ------------------------------------------------------------------ round-ups

const HUNT_WEEK := 5
const HUNT_QUIET := 4              # weeks without a battle before the staff proposes one
const HUNT_EVERY := 7              # weeks between two of them
const HUNT_WAR := 5                # ... in the great war: a small country in the rear waited 12 to 16 weeks from one attack at home to the next. With 4 the reasons ran out by week 60
const HUNT_BLOW := 8               # weeks after an attack its stragglers may still be found
const HUNT_ORDER := 0.2            # order the enemy troops on the spot lose to a raid for an ally
const HUNT_SUPPLY := 0.25          # ... and the supplies to an ambush
## Reasons 6 to 12 belong to the great war: scouts at the gate, stragglers of a beaten attack, requests of an ally. The camp and who comes to help it.
const HUNT_CAMP := {6: ["rifles", "mg", "rifles", "at"], 7: ["rifles", "rifles", "mg", "rifles"], 8: ["rifles", "mg", "rifles", "rifles"], 9: ["rifles", "at", "mg", "rifles"],
	10: ["rifles", "mg", "rifles", "at", "rifles"], 11: ["mortar", "mortar", "rifles", "mg", "rifles"]}
const HUNT_AS := {10: "raid", 11: "raid", 12: "ambush"}      # what it is called when it is no round-up
const HUNT_COOLS := 12.0
const HUNT_HEATS := 6.0
const HUNT_SKY := ["", "dusk", "fog", "overcast", "dusk", "", "dusk", "", "fog", "overcast", "", "dusk", "overcast"]
const GREY_SEEN := ["eb_green", "eb_ships", "eb_rails"]      # the stories in which the country hears of the men without insignia

func hunt() -> Dictionary:
	## A raid at home: most countries had their first battle in week 17 and the next ten weeks later. It needs a reason out of the story: the
	## rebels where the town is already restless, the men without insignia once somebody has seen them. Every reason is used once.
	if not on() or str(of()["ending"]) != "" or week() < HUNT_WEEK or _talking():
		return {}
	var s := of()
	if w.turn - int(s.get("fight_t", -99)) < HUNT_QUIET or w.turn - int(s.get("hunt_t", -99)) < (HUNT_WAR if act() >= 3 else HUNT_EVERY):
		return {}
	var done: Array = s.get("hunts", [])
	var why := []
	if w.events_done.has("ea_hot") and float(s["hot"]) >= PUT_OUT and _quiet_here(place("HOT")):
		why.append_array([0, 2] if w.events_done.has("ea_guard") else [0, 1, 2])       # after an agreement the men with armbands may stand there
	if act() >= 2 and GREY_SEEN.any(func(id): return w.events_done.has(id)) and _quiet_here(place("GATE")):
		why.append_array([3, 4, 5])
	var spots := {}
	if act() >= 3:
		spots = _war_spots()
		why.append_array(spots.keys())
	why = why.filter(func(i): return not i in done)
	if why.is_empty():
		return {}
	var i: int = why[int(_roll("hunt") * why.size()) % why.size()]
	var region := str(spots.get(i, place("HOT" if i < 3 else "GATE")))
	var party: String = sim.sortie.party(me(), region, true)
	if party == "":           # our brigades are abroad: one of them sends its men home
		var all: Array = w.armies_of(me())
		all.sort_custom(func(x, y): return w.army_power(x) > w.army_power(y))
		if all.is_empty():
			return {}
		party = all[0]["id"]
	s["hunts"] = done + [i]
	s["hunt_t"] = w.turn
	var b := {"sortie": "hunt", "why": i, "sky": HUNT_SKY[i], "week": true, "op_id": "", "region": region, "turn": w.turn, "attacker": me(), "defender": RISING if i < 3 else (GREY if i < 6 else FOE),
		"attackers": [party], "defenders": [], "status": "pending", "terrain": w.regions[region]["terrain"], "season": w.season(), "dug": 0, "fort": 0}
	if HUNT_CAMP.has(i):
		b["camp"] = HUNT_CAMP[i].duplicate()
	if HUNT_AS.has(i):
		b["as"] = HUNT_AS[i]
	return b

func _war_spots() -> Dictionary:
	## {reason: region} of the great war. Scouts at our own gate, stragglers where an attack was beaten, and the ally whose land the enemy still stands on.
	var out := {}
	if _quiet_here(place("GATE")):
		out[6] = place("GATE")
		out[7] = place("GATE")
	for b in of()["blows"]:          # the latest one wins
		var id: String = b["region"]
		if not w.regions.has(id):
			continue
		var held: bool = w.regions[id]["owner"] in foes() or foes().any(func(f): return not w.armies_in(id, f).is_empty())
		if held and str(w.regions[id].get("core", "")) != me():
			if foes().any(func(f): return not w.armies_in(id, f).is_empty()):      # an empty district has nobody to bring into disorder
				for i in [10, 11, 12]:
					out[i] = id
		elif not held and b["beaten"] and w.turn - int(b["t"]) <= HUNT_BLOW and w.allied(me(), w.regions[id]["owner"]) and w.hostile_power_in(id, me()) <= 0.0:
			out[8] = id
			out[9] = id
	return out

func _quiet_here(region: String) -> bool:
	return w.regions.has(region) and w.regions[region]["owner"] == me() and w.hostile_power_in(region, me()) <= 0.0

func hunt_text(i: int) -> String:
	return _fill([
		Words.pick("Местный полицейский нашёл {hot.by} склад оружия движения «{rising}». Ящики лежат на старой лесопилке, их охраняют.", "A local policeman has found a weapons cache of the {rising} movement {hot.by}. The crates are in an old sawmill, and they are guarded."),
		Words.pick("Жители деревни {hot.by} пожаловались: по вечерам на ферме собираются люди с белыми повязками и учатся стрелять.", "Villagers {hot.by} have complained: in the evenings men with white armbands meet at a farm and learn to shoot."),
		Words.pick("Полиция узнала, где мятежники {hot.by} держат взрывчатку: в карьере, который закрыли три года назад.", "The police have learnt where the rebels {hot.by} keep their explosives: in a quarry that closed three years ago."),
		Words.pick("Фермер {gate.by} обнаружил в своём сарае чужих. На них новая форма без нашивок, у дверей стоит пулемёт.", "A farmer {gate.by} has found strangers in his barn. They wear new uniforms without insignia, and there is a machine gun at the door."),
		Words.pick("На дороге {gate.by} задержали водителя без документов. Он показал на карте, где ждут его товарищи: на пустой турбазе в лесу.", "A driver without papers has been stopped on a road {gate.by}. He has shown on the map where his comrades are waiting: at an empty holiday camp in the woods."),
		Words.pick("Патруль нашёл {gate.by} палатки под маскировочной сетью и свежие следы машин. Нашивок у людей в лагере нет.", "A patrol {gate.by} has found tents under camouflage nets and fresh tyre tracks. The men in the camp wear no insignia."),
		Words.pick("Ночью {gate.by} заметили российских диверсантов. Они прячутся в лесу рядом с топливным складом и готовят нападение.", "Russian saboteurs were seen {gate.by} at night. They are hiding in the woods next to a fuel depot and preparing an attack."),
		Words.pick("Дорожный рабочий {gate.by} заметил у моста людей с рацией и взрывчаткой. Полиция проследила за ними до старого кирпичного завода.", "A road worker {gate.by} noticed people with a radio and explosives near a bridge. The police followed them to an old brickworks."),
		Words.pick("Удар отбит, но часть российских солдат ушла в лес. Охотники нашли их лагерь и просят прислать военных.", "The attack has been beaten off, but some of the Russian soldiers got away into the woods. Hunters have found their camp and ask for troops."),
		Words.pick("После боя отставшие российские солдаты заняли пустую ферму. Они отбирают у жителей еду и машины, и полиции с ними не справиться.", "After the battle Russian stragglers occupied an empty farm. They take food and cars from the villagers, and the police cannot deal with them."),
		Words.pick("Союзники просят о помощи. Их разведчики нашли лагерь, где российские войска хранят боеприпасы, но послать туда больше некого.", "The allies ask for help. Their scouts have found a camp where the Russian troops keep ammunition, but they have nobody left to send there."),
		Words.pick("Российские миномёты каждую ночь обстреливают позиции союзников. Те узнали, где стоят миномёты, и просят вас послать туда небольшую группу.", "Russian mortars shell the allied positions every night. The allies have learnt where the mortars are and ask you to send a small party there."),
		Words.pick("Союзники узнали, по какой дороге пойдёт российская колонна снабжения, и просят вашу группу её встретить.", "The allies have learnt which road a Russian supply convoy will take, and ask your party to meet it.")][i])

func hunt_stake(i: int) -> String:
	if i in [8, 9]:
		return Words.pick("В случае успеха союзники будут больше доверять вашему штабу", "If we succeed, the allies will trust your staff more")
	if i in [10, 11]:
		return Words.pick("В случае успеха в войсках противника здесь начнётся беспорядок", "If we succeed, the enemy troops here will be in disorder")
	if i == 12:
		return Words.pick("В случае успеха российским войскам здесь станет не хватать припасов", "If we succeed, the Russian troops here will run short of supplies")
	return Words.pick("В случае успеха мятежники потеряют поддержку, в случае неудачи к ним придут новые люди", "Success costs the rebels support, failure brings them new men") if i < 3 else \
			Words.pick("В случае успеха следующий удар противника будет слабее", "Success makes the enemy's next attack weaker")

func hunted(b: Dictionary, won: bool, k := 1.0) -> String:
	## What a round-up has changed, as a line for the card after it. k: the commander led it, half the effect.
	var i := int(b["why"])
	if i >= 10:
		if not won:
			return Tx.t("Our ambush failed: the enemy fought our group off") if i == 12 else Tx.t("The enemy was ready for the raid, and our group suffered losses")
		for f in foes():
			for a in w.armies_in(b["region"], f):
				if i == 12:
					a["sup"] = maxf(0.0, float(a.get("sup", 1.0)) - HUNT_SUPPLY * k)
				else:
					a["org"] = maxf(0.05, float(a["org"]) - HUNT_ORDER * k)
		return Words.pick("Колонна сожжена, российским войскам здесь не хватает припасов", "The convoy has been burnt, and the Russian troops here are short of supplies") if i == 12 else \
				Words.pick("Лагерь разгромлен, в войсках противника здесь беспорядок", "The camp has been destroyed, and the enemy troops here are in disorder")
	if i >= 8:
		if won:
			trust(2.0 * k)
			return Words.pick("Лагерь разгромлен, союзники благодарят ваш штаб", "The camp has been destroyed, and the allies thank your staff")
		return Words.pick("Российские солдаты отбились и ушли дальше в лес", "The Russian soldiers fought us off and went deeper into the woods")
	if i >= 3:
		if won:
			of()["foiled"] = k
			return Words.pick("Лагерь разгромлен, следующий удар противника будет слабее", "The camp has been destroyed, and the enemy's next attack will be weaker")
		if i >= 6:
			return Words.pick("Диверсанты ушли и унесли взрывчатку", "The saboteurs got away with their explosives")
		return Words.pick("Люди без знаков различия ушли и забрали снаряжение", "The men without insignia got away with their equipment")
	effect({"do": "hotbed", "add": -HUNT_COOLS * k if won else HUNT_HEATS})
	return Words.pick("Оружие мятежников захвачено, их поддержка в городе слабеет", "The rebels' weapons have been seized, and their support in the town is fading") if won else \
			Words.pick("Мятежники отбились и перевезли оружие, к ним идут новые люди", "The rebels fought us off and moved their weapons, and new men are joining them")

func _standing_front() -> void:
	## The war in Ukraine: attacks and losses every week, the line does not move.
	var line := []
	for id in w.regions:
		if w.regions[id]["owner"] == "UKR" and not w.armies_in(id, "UKR").is_empty():
			for n in w.regions[id]["neighbors"]:
				if w.regions[n]["owner"] == FOE and not w.armies_in(n, FOE).is_empty():
					line.append([id, n])
	if line.is_empty():
		return
	line.sort()
	var before: Dictionary = w.factions[FOE].get("losses", {}).duplicate()
	for i in 2:
		var p: Array = line[int(_roll("line%d" % i) * line.size()) % line.size()]
		sim._apply_loss(w.armies_in(p[0], "UKR").map(func(a): return a["id"]), 0.03)
		sim._apply_loss(w.armies_in(p[1], FOE).map(func(a): return a["id"]), 0.04)
		if i == 0:
			w.note("front", Words.pick("Бои в Украине, %s: линия фронта не изменилась", "Fighting in Ukraine, %s: the front line has not moved") % w.regions[p[0]]["name"], {"region": p[0]})

	var there: Dictionary = of().get_or_add("there", {})
	var now: Dictionary = w.factions[FOE].get("losses", {})
	for k in now:
		there[k] = float(there.get(k, 0.0)) + float(now[k]) - float(before.get(k, 0.0))

func enemy_losses() -> Dictionary:
	## What the war cost everyone who fought the alliance, without what Russia lost in Ukraine.
	var out := {}
	for f in foes() + [RISING]:
		var l: Dictionary = w.factions.get(f, {}).get("losses", {})
		for k in l:
			out[k] = float(out.get(k, 0.0)) + float(l[k]) - (float(of().get("there", {}).get(k, 0.0)) if f == FOE else 0.0)
	return out

func pinned(a: Dictionary) -> bool:
	## Troops of the standing front do not leave it for another war.
	return on() and a["faction"] in [FOE, HELPER] and (str(w.regions[a["region"]].get("core", "")) == "UKR" or w.regions[a["region"]]["neighbors"].any(func(n): return w.regions[n]["owner"] == "UKR"))

# ------------------------------------------------------------------ the blows

func _targets(home: bool) -> Array:
	var f := me()
	var out: Array = []
	for id in w.regions:
		var r: Dictionary = w.regions[id]
		if not _ours(id) or (str(r["core"]) == f) != home or not w.allied(f, r["owner"]) or way_to(id) == "air":
			continue
		out.append(id)
	out.sort()
	return out

func way_to(id: String) -> String:
	for n in w.regions[id]["neighbors"]:
		if w.regions[n]["owner"] in [FOE, HELPER] and str(w.regions[n].get("core", "")) != "UKR":
			return "land"
	return "sea" if reached(id) else "air"

static func sea_of(id: String) -> String:
	return "black" if id in BLACK or id.begins_with("ukr_") else ("baltic" if id in BALTIC else "ocean")

func reached(id: String) -> bool:
	## A coast where Russian ships can land troops: open sea, and a harbour of theirs on the same sea.
	if not w.seaside(id):
		return false
	var sea := sea_of(id)
	return w.regions.keys().any(func(r): return w.regions[r]["owner"] in [FOE, HELPER] and w.seaside(r) and sea_of(r) == sea)

func ships(id: String) -> bool:
	## Ships load and unload here. In the other campaigns every region with a port will do.
	return w.seaside(id) if on() else str(w.regions[id].get("port", "")) == "sea"

func can_come_ashore(f: String, id: String) -> bool:
	return ships(id) and (not on() or not f in [FOE, HELPER] or reached(id))

func _arrival(who: String, id: String, way: String) -> String:
	## How it is told; "" = a landing from the sea by a known country, which has words of its own.
	var place_: String = w.regions[id]["name"]
	if who == GREY:
		if way == "sea":
			return Words.pick("%s: с моря высадились вооружённые люди без знаков различия", "%s: armed men without insignia have landed from the sea") % place_
		return Words.pick("%s: появились вооружённые люди без знаков различия", "%s: armed men without insignia have appeared") % place_
	if way == "land":
		return Words.pick("%s: российские войска перешли границу", "%s: Russian troops have crossed the border") % place_
	return Words.pick("%s: Россия высадила воздушный десант", "%s: Russia has landed airborne troops") % place_ if way == "air" else ""

func _pick(home: bool, n: int) -> String:
	## The gate first; later any other coast or border within reach.
	var gate := place("GATE" if home else "ALLY")
	if n < 3 and w.regions.has(gate) and w.allied(me(), w.regions[gate]["owner"]):
		return gate
	var all := _targets(home)
	if home and all.is_empty():
		all = w.regions_of(me())
	if all.is_empty():
		return gate if w.regions.has(gate) and w.allied(me(), w.regions[gate]["owner"]) else ""
	if not home:             # Russia looks for a way in where it can bring tanks
		var land: Array = all.filter(func(id): return way_to(id) == "land")
		if not land.is_empty() and _roll("land%d" % n) < 0.7:
			all = land
	return all[int(_roll("pick%d" % n) * all.size()) % all.size()]

func _blows() -> void:
	var s := of()
	if act() < 2:
		return
	var b: Dictionary = s["blow"]
	if not b.is_empty():
		if not b["seen"] and int(b["due"]) - int(w.turn) <= LEAD:
			b["seen"] = true
			w.note("blow", Words.pick("Разведка ждёт удара: %s", "Intelligence expects an attack: %s") % w.regions[b["region"]]["name"], {"region": b["region"], "faction": me()})
		if w.turn >= int(b["due"]):
			_strike(b)
			s["blow"] = {}
			s["next"] = w.turn + maxi(0, roundi(float(EVERY[act()]) / clampf(force(), 0.6, 1.7)) - LEAD)
		return
	if w.turn < int(s["next"]) or float(s["drive"]) <= 0.0:
		return
	var n := int(s["n"])
	s["n"] = n + 1
	var home: bool = PATTERN[type()][n % 5] == "H"
	var region := _pick(home, n)
	if region != "":
		s["blow"] = {"region": region, "due": w.turn + LEAD, "home": home, "seen": true}
		w.note("blow", Words.pick("Разведка ждёт удара: %s", "Intelligence expects an attack: %s") % w.regions[region]["name"], {"region": region, "faction": me()})

func strength(home: bool) -> float:
	## The power of the next blow.
	var s := of()
	var p := float(POWER[clampi(act(), 2, 4)]) + (POWER_GROWS * maxf(0.0, week() - ACTS[2]) if act() == 3 else 0.0)
	if home:
		var now: float = sim.diplomacy.power(me())
		p *= maxf(HOME_LEAST, AT_HOME * sqrt(maxf(float(s["armies"].get(me(), 10.0)), minf(now, 15.0)) * now)) / float(POWER[3])
		p = maxf(p, BLOW_LEAST) * (1.0 - CREW * int(s["crews"]))
	p *= lerpf(1.0, FOILED, float(s["foiled"]))      # true in an older save
	return p * force() * float(Difficulty.RULES[Difficulty.of(w)]["foe"])

func units_of(power: float, way: String) -> Dictionary:
	var mix: Array = HEAVY if way == "land" else FOOT
	var out := {}
	var p := 0.0
	var i := 0
	while p < power:
		var k: String = mix[i % mix.size()]
		out[k] = int(out.get(k, 0)) + 1
		p += float(w.units[k]["power"])
		i += 1
	if way == "sea" or way == "air" and act() >= 3:      # men without insignia do not drop with armour, airborne troops of an army do
		out["ifv"] = 1
	return out

func _strike(b: Dictionary) -> void:
	var id: String = b["region"]
	if not w.allied(me(), w.regions[id]["owner"]):
		return
	var who := FOE if act() >= 3 else GREY
	if who == GREY:
		sim.events.ensure_movement(GREY)
		for f in members():
			w.open_war(GREY, f)          # nobody declares this war, and Moscow says it knows nothing
	var way := way_to(id)
	var before := {}
	for a in w.armies_in(id):
		before[a["id"]] = true
	var left := strength(b["home"])
	while left > 1.0:
		sim.events.landing(who, id, units_of(minf(left, 12.0), way), _arrival(who, id, way))
		left -= 12.0
	var ids: Array = w.armies_in(id, who).filter(func(a): return not before.has(a["id"])).map(func(a): return a["id"])
	of()["blows"].append({"region": id, "t": w.turn, "home": b["home"], "ids": ids, "power": snappedf(strength(b["home"]), 0.1), "through": false, "beaten": false})
	of()["foiled"] = false
	if b["home"]:
		_tell("eu_strike", id)

func _count_blows() -> void:
	var s := of()
	for b in s["blows"]:
		if b["beaten"]:
			continue
		var id: String = b["region"]
		var free: bool = w.allied(me(), w.regions[id]["owner"]) and w.hostile_power_in(id, me()) <= 0.0
		if free or not b["ids"].any(func(x): return w.armies.has(x)) and free:
			b["beaten"] = true
			s["drive"] = maxf(0.0, float(s["drive"]) - BEATEN) if act() >= 3 else float(s["drive"])
			trust(4.0)
			w.note("blow", Words.pick("Удар отбит: %s", "The attack has been repelled: %s") % w.regions[id]["name"], {"region": id, "faction": me()})
		elif not b["through"] and w.turn - int(b["t"]) >= 3 and w.regions[id]["owner"] in foes():
			b["through"] = true
			s["drive"] = minf(130.0, float(s["drive"]) + THROUGH)
			trust(-5.0 if not b["home"] else -2.0)

func leads(b: Dictionary) -> bool:
	## The first battle of every blow the player's troops stand in the way of is his to lead, however small.
	if not on() or not me() in [b["attacker"], b["defender"]]:
		return false
	for blow in of()["blows"]:
		if not blow["beaten"] and blow["region"] == b["region"] and int(blow.get("led", w.turn)) == int(w.turn) \
				and (b["attackers"] + b["defenders"]).any(func(id): return id in blow["ids"]):
			blow["led"] = w.turn
			return true
	return false

func fought(b: Dictionary, grade: String) -> void:
	## A battle the player has led himself (gc_campaign).
	if on():
		of()["fight_t"] = w.turn
	if on() and act() >= 3 and (b["attacker"] in foes() or b["defender"] in foes()):
		of()["drive"] = clampf(float(of()["drive"]) - float(GRADES.get(grade, 0.0)), 0.0, 130.0)

# ------------------------------------------------------------------ the common staff

func main() -> String:
	## Where the allies gather: the place the player has named, else the one in the greatest danger.
	var s := of()
	if str(s["main"]) != "":
		return s["main"]
	if int(s["fell"]) > 0:         # the country that leads the staff is freed before anything else
		for id in sim.outcome.home(me()):
			if w.regions[id]["owner"] in foes():
				for n in w.regions[id]["neighbors"]:
					if w.allied(me(), w.regions[n]["owner"]) and w.regions[n]["owner"] != me():
						return n
	var b: Dictionary = s["blow"]
	if not b.is_empty() and w.allied(me(), w.regions[b["region"]]["owner"]):
		return b["region"]
	var best := ""
	var worst := 0.0
	for id in taken():            # lost land is freed one place after another, the least guarded first
		var from: Array = w.regions[id]["neighbors"].filter(func(n): return w.allied(me(), w.regions[n]["owner"]))
		var guard: float = w.hostile_power_in(id, me())
		if not from.is_empty() and (best == "" or guard < worst):
			best = from[0]
			worst = guard
	if best != "":
		return best
	for id in w.regions:
		if _ours(id) and w.allied(me(), w.regions[id]["owner"]):
			var t: float = w.threat_at(id, me())
			if t > worst:
				worst = t
				best = id
	return best

func set_main(region: String) -> void:
	of()["main"] = region if region == "" or (w.regions.has(region) and w.allied(me(), w.regions[region]["owner"])) else str(of()["main"])

func _council() -> void:
	var s := of()
	if act() < 2:
		return
	var f := me()
	var abroad: int = w.armies_of(f).filter(func(a): return not a.has("lent") and w.regions[a["region"]]["owner"] != f and w.allied(f, w.regions[a["region"]]["owner"])).size()
	var lost: int = taken().filter(func(id): return str(w.regions[id]["core"]) != f).size()
	trust(minf(1.0, 0.4 * abroad) - minf(1.5, 0.3 * lost) + clampf((50.0 - float(s["council"])) * 0.02, -0.5, 0.5))
	if s["main"] != "" and not w.allied(f, w.regions[s["main"]]["owner"]):
		s["main"] = ""

func command(f: String, orders: Array) -> Array:
	## The armies of an ally that follow the staff this week: they leave the orders of their own capital and go where it says.
	if on() and f == RISING and act() < 3 and sim.outcome.home(me()).size() <= SMALL:      # in a small country it sits in its town until the great war
		orders = orders.filter(func(o): return o["kind"] != "offensive" and (not o["kind"] in ["move", "sail"] or w.regions[o["to"]]["owner"] == RISING))
	if on() and f == RISING:
		return _call_up(orders, maxf(float(RISEN_MOST[0]), float(RISEN_MOST[1]) * float(of()["armies"].get(me(), 0.0))) - sim.diplomacy.power(f))
	if on() and f == me():
		return _advice(orders)
	if not on() or w.alliance_of(f) != PACT:
		return orders
	if sim.diplomacy.power(f) > float(of()["armies"].get(f, 0.0)) * (1.0 + ARMS * (act() - 1) * float(of()["council"]) / 50.0):
		orders = orders.filter(func(o): return o["kind"] != "recruit")
	if act() < 2:
		return orders
	var to := main()
	var mine: Array = w.armies_of(f).filter(func(a): return w.hostile_power_in(a["region"], f) <= 0.0 and sim.offensives.op_of_army(a["id"]).is_empty())
	mine.sort_custom(func(a, b): return [-w.army_power(a), str(a["id"])] < [-w.army_power(b), str(b["id"])])
	var share := 0.1 + 0.5 * float(of()["council"]) / 100.0
	if w.is_frontier(str(w.factions[f]["capital"]), f) or w.regions_of(f).any(func(id): return w.is_frontier(id, f)):
		share *= 0.3              # their own house is on fire
	var n := int(mine.size() * share)
	mine.sort_custom(func(a, b): return [not a.get("common", false), str(a["id"])] < [not b.get("common", false), str(b["id"])])
	var out := orders
	for i in mine.size():
		var a: Dictionary = mine[i]
		if i >= n or to == "":
			if a.get("common", false):
				a.erase("common")
			if w.regions[a["region"]]["owner"] != f:      # home again
				out = out.filter(func(o): return str(o.get("army", "")) != str(a["id"]))
				_go(out, a, str(w.factions[f]["capital"]))
			continue
		a["common"] = true
		out = out.filter(func(o): return str(o.get("army", "")) != str(a["id"]) and not str(a["id"]) in o.get("armies", []))
		_go(out, a, to)
	_free_land(f, out)
	return out

func _call_up(orders: Array, room: float) -> Array:
	## The rising calls up no more men than there is room for.
	var out := []
	for o in orders:
		if o["kind"] == "recruit":
			var p := 0.0
			for k in o["units"]:
				p += float(w.units[k]["power"]) * int(o["units"][k])
			if room <= 0.0:
				continue
			if p > room:
				o = o.duplicate(true)
				for k in o["units"].keys():
					o["units"][k] = int(int(o["units"][k]) * room / p)
					if o["units"][k] <= 0:
						o["units"].erase(k)
				if o["units"].is_empty():
					continue
		out.append(o)
	return out

func _advice(orders: Array) -> Array:
	## The player's own staff: nobody leaves a place that waits for a blow or the last town of a small country, and troops abroad are not idle.
	var f := me()
	var out := orders
	var free: Array = w.armies_of(f).filter(func(a): return sim.command.idle(a) and w.hostile_power_in(a["region"], f) <= 0.0 and sim.offensives.op_of_army(a["id"]).is_empty())
	free.sort_custom(func(a, b): return [-w.army_power(a), str(a["id"])] < [-w.army_power(b), str(b["id"])])
	var blow: Dictionary = of()["blow"]
	var post := ""
	var need := 0.0
	if not blow.is_empty() and blow["home"]:
		post = blow["region"]
		need = strength(true) * GUARD
	elif sim.outcome.home(f).size() <= SMALL:
		post = str(w.factions[f]["capital"])
		need = 0.1
	var busy := {}
	if post != "" and w.regions[post]["owner"] == f:
		free.sort_custom(func(a, b): return [a["region"] != post, -w.army_power(a), str(a["id"])] < [b["region"] != post, -w.army_power(b), str(b["id"])])
		var have := 0.0
		for a in free:
			if have >= need:
				break
			var way: Array = []
			_go(way, a, post)
			if a["region"] != post and way.is_empty():
				continue
			have += w.army_power(a)
			busy[a["id"]] = true
			out = _without(out, a["id"])
			out.append_array(way)
	var to := main()
	if to == "":
		return out
	for a in free:
		if not busy.has(a["id"]) and w.regions[a["region"]]["owner"] != f and w.threat_at(a["region"], f) <= 0.0 and not out.any(func(o): return str(o.get("army", "")) == str(a["id"])):
			_go(out, a, to)
	return out

func _without(orders: Array, id: String) -> Array:
	## The orders without this army; an operation goes on with the others.
	var out := []
	for o in orders:
		if str(o.get("army", "")) == id:
			continue
		if o.has("armies") and id in o["armies"]:
			o = o.duplicate(true)
			o["armies"] = o["armies"].filter(func(x): return x != id)
			if o["armies"].is_empty():
				continue
		out.append(o)
	return out

func _go(out: Array, a: Dictionary, to: String) -> void:
	if a["region"] == to:
		return
	var ways: Dictionary = w.roads(a["region"], a["faction"])
	if ways.has(to):
		out.append({"kind": "move", "army": a["id"], "to": w.week_march(a["region"], to, a["faction"], ways)})
		return
	var quay := _quay(ways, to, a["faction"])
	if quay.is_empty():
		return
	if quay[0] == a["region"]:
		if sim.can_sail(a["id"], quay[1])["ok"]:
			out.append({"kind": "sail", "army": a["id"], "to": quay[1]})
	else:
		out.append({"kind": "move", "army": a["id"], "to": w.week_march(a["region"], quay[0], a["faction"], ways)})

func _quay(ways: Dictionary, to: String, f: String) -> Array:
	## [port to leave from, port to land at] when there is no road all the way: the nearest port here and the nearest one there.
	var from := _nearest_port(ways)
	var there := _nearest_port(w.roads(to, f))
	return [] if from == "" or there == "" else [from, there]

func _nearest_port(ways: Dictionary) -> String:
	var best := ""
	for id in ways:
		if ships(id) and (best == "" or [float(ways[id][0]), id] < [float(ways[best][0]), best]):
			best = id
	return best

func staff_keeps(most: float) -> float:
	## What the player's staff leaves in the depots when it calls up men. A small country never had that much: Montenegro raised nobody in
	## the whole war. It keeps some weeks of its income, and nothing at all while there is no army.
	if not on():
		return most
	return 0.0 if w.armies_of(me()).is_empty() else minf(most, KEEPS_WEEKS * sim.week_supply(me()))

func power_of_side(id: String, f: String) -> float:
	## The allies free a town together, not each by itself.
	if not on():
		return w.power_in(id, f)
	var all := 0.0
	for a in w.armies_in(id):
		if a["faction"] == f or (w.allied(a["faction"], f) and w.at_war(a["faction"], w.regions[id]["owner"])):
			all += w.army_power(a)
	return all

func same_siege(who: String, f: String) -> bool:
	## A siege goes on when the strongest of the besiegers is now another ally.
	return who == f or (on() and who != "" and w.allied(who, f))

func _free_land(f: String, out: Array) -> void:
	## Troops of the common force next to lost land of the alliance go in when they are strong enough together.
	for id in taken():
		var near: Array = w.armies_of(f).filter(func(a): return id in w.regions[a["region"]]["neighbors"] and (a.get("common", false) or a["region"] != w.factions[f]["capital"]) and float(a["org"]) >= 0.4)
		var all := 0.0
		for n in w.regions[id]["neighbors"]:
			for a in w.armies_in(n):
				if w.alliance_of(a["faction"]) == PACT and a["faction"] != me() and float(a["org"]) >= 0.4:
					all += w.army_power(a)
		if near.is_empty() or all < (w.hostile_power_in(id, f) * sim.cover_at(id) + sim.guard_at(id)) * 1.2:
			continue
		for a in near:
			for o in out.filter(func(o): return str(o.get("army", "")) == str(a["id"])):
				out.erase(o)
			out.append({"kind": "move", "army": a["id"], "to": id})

func can_ask(f: String) -> Dictionary:
	## May the staff take a brigade of this ally under the player's own orders?
	var left := int(of()["asked"]) + int(LEND["every"]) - int(w.turn)
	if act() < 2:
		return {"ok": false, "text": Words.pick("Союзники не пришлют войска, пока на Европу не напали.", "The allies send no troops until Europe is attacked.")}
	if float(of()["council"]) < float(LEND["least"]):
		return {"ok": false, "text": Words.pick("Союзники не доверяют вашему штабу.", "The allies do not trust your staff.")}
	if left > 0:
		return {"ok": false, "text": Words.pick("Следующую просьбу рассмотрят через %s.", "The next request will be heard in %s.") % Words.weeks(left)}
	if _spare(f).is_empty():
		return {"ok": false, "text": Words.pick("Свободных войск у них нет.", "They have no troops to spare.")}
	return {"ok": true, "text": Words.pick("Армия перейдёт под ваши приказы. Её страна запомнит эту просьбу.", "The army will take your orders. Its country will remember the request.")}

func _spare(f: String) -> Array:
	var all: Array = w.armies_of(f)
	if all.size() <= int(LEND["keep"]) or w.alliance_of(f) != PACT or f == me():
		return []
	all = all.filter(func(a): return w.hostile_power_in(a["region"], f) <= 0.0 and sim.offensives.op_of_army(a["id"]).is_empty())
	all.sort_custom(func(a, b): return [w.army_power(a), str(a["id"])] > [w.army_power(b), str(b["id"])])
	return all.slice(0, 1)

func lenders() -> Array:
	return members().filter(func(f): return not _spare(f).is_empty())

func ask(f: String) -> Dictionary:
	var c := can_ask(f)
	if c["ok"]:
		var a: Dictionary = _spare(f)[0]
		_pass(a, me(), "lent")
		a["lent"] = f
		of()["asked"] = w.turn
		trust(float(LEND["council"]))
		c["army"] = a["id"]
	return c

func give_back(id: String) -> void:
	var a: Dictionary = w.armies.get(id, {})
	if a.has("lent") and w.factions.get(a["lent"], {}).get("alive", false):
		var f: String = a["lent"]
		_pass(a, f)
		a.erase("lent")
		trust(3.0)

func _pass(a: Dictionary, to: String, line := "gift") -> void:
	## An army under other orders: it leaves the books of one country and is entered in those of the other.
	var m = sim.machines
	m.enter(a["faction"], "men_passed", m.men_of(a))
	for k in m.KINDS:
		m.enter(a["faction"], k + "_passed", int(m.of(a).get(k, 0)))
	for g in w.factions[a["faction"]].get("generals", []):
		if str(g.get("army", "")) == str(a["id"]):
			g["army"] = ""
	a.erase("general")
	a.erase("goal")
	a.erase("common")
	a["move_to"] = ""
	a["faction"] = to
	m.gift(a["id"], line)

# ------------------------------------------------------------------ the people around the player

func can_send(who: String) -> Dictionary:
	## One errand in four weeks, for one of the six.
	var left := int(of()["errand"]) + ERRAND_EVERY - int(w.turn)
	if left > 0:
		return {"ok": false, "text": Words.pick("Следующее поручение можно дать через %s.", "The next assignment can be given in %s.") % Words.weeks(left)}
	if who == "chief" and w.regions[place("GATE")]["owner"] != me():
		return {"ok": false, "text": Words.pick("Этот район занят противником.", "The enemy holds this district.")}
	if who == "chief" and float(w.regions[place("GATE")].get("fort", 0.0)) >= FORT_MAX:
		return {"ok": false, "text": Words.pick("Там уже построено всё, что можно.", "Everything that can be built there has been built.")}
	return {"ok": true, "text": ""}

func send(who: String) -> Dictionary:
	var c := can_send(who)
	if not c["ok"] or not who in TEAM:
		return c
	var s := of()
	var f := me()
	s["errand"] = w.turn
	s["errands"][who] = int(s["errands"].get(who, 0)) + 1
	match who:
		"chief":
			var r: Dictionary = w.regions[place("GATE")]
			r["fort"] = minf(FORT_MAX, float(r.get("fort", 0.0)) + 1.0)
			c["text"] = Words.pick("Сапёры строят укрепления. Начальник штаба просит не забирать оттуда бригады.", "The engineers are building fortifications. The chief of staff asks you not to take brigades away from there.")
		"field":
			for a in w.armies_of(f):
				a["org"] = minf(1.0, float(a["org"]) + 0.15)
			c["text"] = Words.pick("Войска получили неделю на отдых и ремонт. В частях стало больше порядка.", "The troops were given a week for rest and repairs. There is more order in the units.")
		"minister":
			w.factions[f]["stock"]["supply"] = float(w.factions[f]["stock"]["supply"]) + 40.0 + 3.0 * float(w.factions[f].get("base_supply", 20.0))
			w.factions[f]["stability"] = clampf(float(w.factions[f]["stability"]) - 1.0, 0.0, 100.0)
			c["text"] = Words.pick("Заводы работают по ночам, склады пополнились. В парламенте спрашивают, сколько это стоило.", "The factories work at night and the depots are fuller. Parliament asks what it cost.")
		"diplomat":
			trust(6.0)
			c["text"] = Words.pick("За неделю переговоры прошли в пяти столицах. Союзники обещали больше войск.", "In one week there were talks in five capitals. The allies promised more troops.")
		"interior":
			effect({"do": "hotbed", "add": -8})
			for id in w.regions_of(f):
				w.regions[id]["unrest"] = maxi(0, int(w.regions[id].get("unrest", 0)) - 1)
			c["text"] = Words.pick("Полиция провела обыски и закрыла несколько складов с оружием.", "The police searched houses and closed several arms caches.")
		"spy":
			s["foiled"] = true
			c["text"] = Words.pick("Наши люди повредили пути на станции, где противник грузил войска. Следующий удар будет слабее.", "Our people damaged the railway at the station where the enemy was loading its troops. The next attack will be weaker.")
	return c

# ------------------------------------------------------------------ the end

func landless(f: String) -> bool:
	## Lives on without land: the men without insignia come from the sea, and a small country fights for its own.
	return on() and f == GREY or holds_on(f)

func holds_on(f: String) -> bool:
	## A small country is lost in one landing: its army, its government and the allies fight on for some weeks.
	return on() and f == me() and str(of()["ending"]) == "" and int(of()["fell"]) <= HOPE_WEEKS and sim.outcome.home(f).size() <= SMALL \
		and w.factions[f]["alive"] and int(w.factions[f].get("capitulated", 0)) == 0 and sim.outcome.overrun(f)

func verdict() -> String:
	## The verdict of gc_outcome; the way it ended is kept in `ending`.
	var s := of()
	if str(s["ending"]) != "":
		return "" if w.player_events.any(func(p): return str(p["id"]).begins_with("ge_")) else VERDICT[s["ending"]]       # the page first
	var f := me()
	var own: Array = sim.outcome.home(f)
	var land: float = w.land_in(own)
	var risen: float = w.land_in(own.filter(func(id): return w.regions[id]["owner"] == RISING))
	if risen > TORN * land and (int(s["torn"]) >= TORN_WEEKS or w.regions[w.factions[f]["capital"]]["owner"] == RISING):
		return _end("torn")
	if sim.outcome.fallen(f) and not holds_on(f):
		return _end("fallen")
	var lost := taken()
	var whole: float = w.land_in(w.regions.keys().filter(_ours))
	var clear: bool = w.land_in(lost) <= HELD * whole and not lost.any(func(id): return str(w.regions[id]["core"]) == f)
	var gone: bool = sim.outcome.overrun(f)       # Europe may stand, but this country is not in it
	if act() >= 3 and float(s["drive"]) <= 0.0 and clear and not gone:
		return _end("victory")
	if w.turn < int(sim.outcome.aim(f)["until"]):
		return ""
	if gone:
		return _end("torn" if risen > TORN * land else "fallen")
	if float(s["drive"]) < BROKEN and clear:
		return _end("victory")
	if w.land_in(lost) <= (1.0 - STANDS) * whole:
		return _end("stood")
	return _end("alone" if sim.outcome.have(f) >= sim.outcome.stand_at(f) else "fallen")

const VERDICT := {"victory": "victory", "stood": "stood", "alone": "peace", "torn": "defeat", "fallen": "defeat"}

func _end(id: String) -> String:
	of()["ending"] = id
	if id == "victory":
		for r in taken():
			for a in w.armies_in(r):
				if a["faction"] in foes():
					sim.dissolve(a)
			w.set_owner(r, w.regions[r]["core"])
		for f in members():
			w.make_peace(FOE, f)
			w.make_peace(HELPER, f)
	_tell("ge_" + id, place("CAPITAL"))
	return verdict()
