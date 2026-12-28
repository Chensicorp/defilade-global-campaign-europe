extends RefCounted
## Bridge between a strategic battle and a Defilade tactical mission.
##   battle_order(battle, player_faction) -> BattleOrder (JSON shape read by tools/run_battle.py and the mod)
##   apply_result(battle, result)        -> loss shares + winner on the battle, from a BattleResult
## A BattleOrder fields: name, title, type ("hold" | "take"), hold, defenders [unit ids],
## attackers [[unit ids] per wave] (for "hold"), player [unit ids] / enemy [unit ids] (for "take"), map.

const WOUNDED := 0.5             # a wounded man counts half a dead one in the grade of the battle
const State := preload("gc_battle_state.gd")
const Machines := preload("gc_machines.gd")
const Words := preload("gc_staff_words.gd")
const Difficulty := preload("gc_difficulty.gd")
const Ground := preload("gc_ground.gd")
const Layout := preload("gc_layout.gd")
const Purse := preload("gc_purse.gd")
const Site := preload("gc_site.gd")
const Prep := preload("gc_prep.gd")
const Weather := preload("gc_weather.gd")
const MACHINES := ["tanks", "ifv", "artillery"]     # Defilade's squads that are vehicles or guns
const DEFAULT_MAP := "W2-1C4T-R1H1W1-F-4ZK2"

var w = null

func _init(world) -> void:
	w = world

func _list(who: Dictionary) -> Array:
	## {rifles: 6, tank: 4 ...} as Defilade's squads.
	var out := []
	for k in ["rifles", "mg", "at", "recon", "mortar", "tank", "ifv", "artillery"]:
		for i in int(who.get(k, 0)) / int(State.PER_SQUAD.get(k, 1)):
			out.append(w.units.get(k, {}).get("mission", k))
	return out

func _party(ids: Array, cap: int, cond: Dictionary) -> Array:
	## A raiding party or the guards of a camp: at most `cap` squads on foot, the army's own mix.
	var who: Dictionary = State.force(State.available(w, ids), {"men": 5 * cap, "tank": 0, "ifv": 0, "artillery": 0}, null, true)
	return _list(who).slice(0, cap)

func room(b: Dictionary, side: String) -> Dictionary:
	## What one side of a battle has on the spot and the most it can send: {have, most, on_foot}.
	var ids: Array = b[side + "s"]
	var on_foot: bool = side == "attacker" and bool(b.get("waves", false))
	# A well-prepared attack brings its full force, a botched one arrives piecemeal (gc_offensive factor); infantry waves are more men and no armour.
	var share := 1.0
	if side == "attacker":
		share = 1.5 if on_foot else clampf(float(b.get("factor", 1.0)), 0.6, 1.0)
	var out := {"have": State.available(w, ids), "most": State.limits(State.condition(w, ids, b[side]), share), "on_foot": on_foot}
	if b.has("sector") and b[side] == b.get("player", ""):
		out["most"] = _on_sector(out, b["sector"])
	return out

const WIDE := {"storm": 2.5, "stand": 0.7, "foot": 0.6, "hulls": 4}      # how much of our army the sector stood for before the field was made fair: the campaign still pays for that many
const HULL := 5                 # a machine with its crew fights like a squad
const STAND := 0.6              # our defence on the field against the attackers: they choose the place, the rest of our army holds other sectors
const HULLS_OVER := 1          # ... with so many machines more than he brings: ten of them in pits against foot from the sea were no fight
const STAND_FOOT := 0.5         # ... when he comes on foot: a trench stops foot, 63 of ours lost three men to 88
const POOR := 0.55              # ... and only this part of all these with no chance at all in the staff's estimate, the whole from GOOD on:
const GOOD := 0.8               # with 0.44 on the card ninety of ours still took Silesia from 57 without trouble
const PUSH_PART := 0.4          # of the men and machines of a big battle behind those on the field: an attack of our own for a trench
const STORM := 3.0              # their attack against our defenders
const STORM_OURS := 1.8         # ... and ours against theirs
const STORM_ARMOUR := 1.4      # ... when ours bring machines and the garrison has none: a tank, a carrier and two guns opened Silesia for the men behind them
const HULLS_STORM := 2          # ... with so many machines more than the garrison has: nine against 30 men on foot lost nobody (Polohy), four with two pairs of guns killed half of 57 in a minute (Silesia)
const SECTOR_LEAST := 30.0      # nobody goes with fewer than this for want of room
const HOLD_LEAST := 35.0        # so many defenders meet our attack, if the garrison has them at all
const WORTH_LEAST := 20.0       # an enemy weaker than this on the field is no battle
const HOPELESS := 2.0           # ... nor is a defence of fewer than that against so many times more: five men waited for 42 (General Staff, week 91)

static func worth(who: Dictionary) -> float:
	## Men and machines of the field in men.
	return State.men_in(who) + float(HULL * _hulls(who))

static func _hulls(who: Dictionary) -> int:
	return int(who.get("tank", 0)) + int(who.get("ifv", 0))

static func _on_sector(x: Dictionary, sector: Dictionary) -> Dictionary:
	## Before this a whole army of 100 men with guns stood in the trench against 18 (Hamburg, Albania), and nothing happened for eight minutes.
	var most := float(sector["worth"])
	x["most"] = x["most"].duplicate()
	_cut_hulls(x, int(sector["hulls"]))
	if sector.has("guns"):
		x["most"]["artillery"] = mini(int(x["most"].get("artillery", 0)), int(sector["guns"]))
	var all: Dictionary = State.force(x["have"], x["most"], null, x["on_foot"])
	var n := worth(all)
	if n <= most:
		return x["most"]
	var out: Dictionary = State.part_of(x["have"], x["most"], most / n)
	if int(all.get("artillery", 0)) > 0:
		out["artillery"] = maxi(int(State.PER_SQUAD["artillery"]), int(out["artillery"]))
	return out

static func _beside(x: Dictionary, narrow: Dictionary, wide: Dictionary) -> float:
	## Fewer of ours on the field for a fair fight must not make the war cheaper: the whole battle beside it stays as big as it was.
	## Without this a weak player of the General Staff won three campaigns out of six.
	var n := func(s: Dictionary) -> float: return worth(State.force(x["have"], _on_sector(x.duplicate(), s), null, x["on_foot"]))
	return clampf(n.call(wide) / maxf(1.0, n.call(narrow)), 1.0, 3.0)

func is_battle(b: Dictionary) -> bool:
	## Whether enough of them, and in a defence enough of ours, come to the field to make a battle of it. Nobody loses his capital without being asked.
	var ours := worth(b["order"]["force"]["player"])
	var theirs := worth(b["order"]["force"]["enemy"])
	var home: bool = str(b.get("region", "")) == str(w.factions[b["player"]]["capital"])
	return theirs >= WORTH_LEAST and (home or b["attacker"] == b["player"] or ours >= WORTH_LEAST or theirs < HOPELESS * ours)

func battle_order(b: Dictionary, player: String) -> Dictionary:
	var r: Dictionary = w.regions[b["region"]]
	var player_attacks: bool = b["attacker"] == player
	var att_state: Dictionary = State.condition(w, b["attackers"], b["attacker"])
	var def_state: Dictionary = State.condition(w, b["defenders"], b["defender"])
	# Real men and machines: whoever goes to the field is missing from the army if he does not come back.
	var who := {}
	var beside := 1.0
	b["player"] = player
	b.erase("sector")
	# The enemy first: how many of ours find room on the sector depends on him.
	for side in ["defender", "attacker"] if player_attacks else ["attacker", "defender"]:
		var x := room(b, side)
		if b[side] != player:
			var share := Difficulty.foe_on_field(w)      # an easier campaign: the others stay in their army
			if player_attacks and not b.has("guard"):       # a home guard is all in its own town
				share *= State.thin(float(b.get("factor", 1.0)))
			if player_attacks:       # a small garrison does not spread out over the district: it sits where we strike
				share = clampf(HOLD_LEAST / maxf(1.0, worth(State.force(x["have"], x["most"]))), share, 1.0)
			x["most"] = State.part_of(x["have"], x["most"], share)
			var own := room(b, "attacker" if player_attacks else "defender")
			_spare(x, State.force(own["have"], own["most"], null, own["on_foot"]), Difficulty.armour_over(w))
			_escort(x, ALONE * 2 if player_attacks else ALONE)
			if not player_attacks:       # the same measure as for our attack: 148 of them against the 21 who were left of a brigade was no battle
				var held := worth(State.force(own["have"], own["most"], null, own["on_foot"]))
				var come := worth(State.force(x["have"], x["most"], null, x["on_foot"]))
				if come > maxf(SECTOR_LEAST, STORM * held):
					x["most"] = State.part_of(x["have"], x["most"], maxf(SECTOR_LEAST, STORM * held) / come)
		who[side] = State.force(x["have"], x["most"], b.get("pick") if b[side] == player else null, x["on_foot"])
		if b[side] != player and not player_attacks:
			_mortar(who[side], _has_guns(b["attackers"]) and float(att_state["guns"]) >= 0.4)       # the same measure as gc_showdown._guns
		if who[side].is_empty():
			who[side] = {"rifles": 1}
		if b[side] != player:
			# Full companies of a mobilised country are more men on the same sector: the card says so, the field shows it.
			var full: float = 1.0 + float((att_state if player_attacks else def_state)["politics"]["b_squads"])
			var his := _hulls(who[side])
			b.erase("sector")
			var ready := room(b, "attacker" if player_attacks else "defender")
			var storm := STORM_ARMOUR if his == 0 and _hulls(State.force(ready["have"], ready["most"], null, ready["on_foot"])) > 0 else STORM_OURS
			b["sector"] = {"worth": maxf(SECTOR_LEAST, worth(who[side]) * (storm if player_attacks else STAND if his > 0 else STAND_FOOT) * lerpf(POOR, 1.0, clampf(float(b.get("chance", 1.0)) / GOOD, 0.0, 1.0)) * full),
				"hulls": HULLS_STORM + his if player_attacks else HULLS_OVER + his if his > 0 else 0}
			if player_attacks:
				b["sector"]["guns"] = int(State.PER_SQUAD["artillery"])
			beside = _beside(ready, b["sector"], {"worth": maxf(SECTOR_LEAST, worth(who[side]) * float(WIDE["storm"] if player_attacks else WIDE["stand"] if his > 0 else WIDE["foot"]) * full),
				"hulls": int(WIDE["hulls"]) + his if player_attacks else b["sector"]["hulls"]})
	var ours: Dictionary = who["attacker" if player_attacks else "defender"]
	var foes: Dictionary = who["defender" if player_attacks else "attacker"]
	if player_attacks and _hulls(ours) > 0:
		_rockets(foes)
	var mine := _list(ours)
	var theirs := _list(foes)
	var name := "gc_t%d_%s" % [int(b["turn"]), b["region"]]
	var order := {"name": name, "map": r.get("mapgen", DEFAULT_MAP),
		"region": b["region"], "place": str(r["name"]), "turn": b["turn"], "beside": beside,
		"sent": {"player": mine.size(), "enemy": theirs.size()},
		"force": {"player": ours, "enemy": foes}, "men": {"player": State.men_in(ours), "enemy": State.men_in(foes)},
		"battle": {"player": State.in_battle(w, b["attackers" if player_attacks else "defenders"], ours, beside), "enemy": State.in_battle(w, b["defenders" if player_attacks else "attackers"], foes)}}
	if player_attacks and b.get("local", false):       # one brigade for a trench: fewer fight beside it than in a battle for a district
		for side in order["battle"]:
			for k in order["battle"][side]:
				order["battle"][side][k] = int(ceil(int(order["battle"][side][k]) * PUSH_PART))
	if player_attacks:
		order["type"] = "take"
		order["title"] = (Words.pick("ВЗЯТЬ ТРАНШЕИ: %s", "TAKE THE TRENCHES: %s") if b.get("local", false) else Words.pick("ВЗЯТЬ: %s", "TAKE %s")) % str(r["name"]).to_upper()
		order["player"] = mine
		order["enemy"] = theirs
	else:
		order["type"] = "hold"
		order["title"] = Words.pick("УДЕРЖАТЬ: %s", "HOLD %s") % str(r["name"]).to_upper()
		order["hold"] = stand(str(b.get("hold", "8:00")), mine, theirs)     # the stand the player ordered (gc_field.STANDS)
		order["defenders"] = mine
		order["attackers"] = waves_of(theirs, b.get("waves", false), _hulls(foes) <= _hulls(ours))
		if b.get("delay", false):
			order["type"] = "delay"
			order["name"] = name + "_delay"
			order["title"] = Words.pick("ЗАДЕРЖАТЬ ВРАГА: %s", "DELAY THEM AT %s") % str(r["name"]).to_upper()
	order["dug"] = def_state["dug"]
	order["state"] = State.lines(att_state if player_attacks else def_state, true) + State.lines(def_state if player_attacks else att_state, false)
	order["look"] = battle_look(b["region"])
	order["map"] = map_code(b["region"])
	order["ground"] = r.get("ground", {}).duplicate(true)
	order["side"] = side_of(b)
	order["site"] = Site.choose(b["region"], w.seed, int(order["side"]), int(order["ground"].get("battles", 0)))
	if not player_attacks:       # time to dig before they come, less of it in a fighting withdrawal
		order["prep"] = Prep.DELAY if order["type"] == "delay" else Prep.HOLD
	b["order"] = order
	b["player"] = player
	return order

static func _spare(foe: Dictionary, ours: Dictionary, over: int) -> void:
	## Foot soldiers of a beginner against seven tanks learn nothing: on the easy level the enemy's machines beyond ours plus a few
	## stay in their army. Counted by what we can send, not by what the player picks.
	var room_for := int(ours.get("tank", 0)) + int(ours.get("ifv", 0)) + over
	_cut_hulls(foe, room_for)

static func _cut_hulls(foe: Dictionary, room_for: int) -> void:
	for k in ["tank", "ifv"]:
		foe["most"][k] = mini(int(foe["most"].get(k, 0)), int(foe["have"].get(k, 0)))
	while int(foe["most"]["tank"]) + int(foe["most"]["ifv"]) > maxi(0, room_for):
		var k := "tank" if int(foe["most"]["tank"]) >= int(foe["most"]["ifv"]) else "ifv"
		foe["most"][k] -= 1

const ALONE := 2          # machines that attack without a single man on foot
const MEN_A_HULL := 4     # ... and men on the field for every one more

static func _escort(foe: Dictionary, alone := ALONE) -> void:
	## Tanks do not climb into a trench line alone. An attack that has lost its infantry is weak on the map, and the staff says so; on the
	## field its last machines all came at once: 12 of them against 37 men killed everybody in a battle called "very likely" to be won.
	## A garrison without men is the same: eight machines alone in Petersburg were a tank shoot, not a town to be taken.
	var room_for := alone + State.men_in(State.force(foe["have"], foe["most"], null, true)) / MEN_A_HULL
	_cut_hulls(foe, room_for)

func _has_guns(ids: Array) -> bool:
	for id in ids:
		if w.armies.has(id) and int(w.armies[id]["units"].get("artillery", 0)) + int(w.armies[id]["units"].get("mortar", 0)) > 0:
			return true
	return false

static func _mortar(foe: Dictionary, shells := false) -> void:
	## An attack on foot with nothing that fires over the trench lay down 150 m short of it for six minutes: one of its squads serves a mortar.
	## shells: their army has guns and something to fire, so the battle is told of shelling (field "barrage"). Fewer than six guns are
	## less than the pair Defilade has in a squad (3 of the map are 1 there) and stay behind: 67 men with a tank and a carrier shelled nobody and killed none of our 32 (Lithuania). Machines or not, a
	## squad serves a mortar then, of eight or more two.
	var rifles := int(foe.get("rifles", 0))
	if int(foe.get("mortar", 0)) + int(foe.get("artillery", 0)) > 0 or rifles < 4 or (_hulls(foe) > 0 and not shells):
		return
	var n := 2 if shells and rifles >= 8 else 1
	foe["rifles"] = rifles - n
	foe["mortar"] = n

static func _rockets(foe: Dictionary) -> void:
	## Four squads of rifles against two tanks and two carriers (Valencia): one of them brings rockets, of eight or more two.
	if _hulls(foe) == 0 and int(foe.get("at", 0)) == 0 and int(foe.get("rifles", 0)) >= 2:
		var n := 2 if int(foe["rifles"]) >= 8 else 1
		foe["rifles"] = int(foe["rifles"]) - n
		foe["at"] = n * int(State.PER_SQUAD.get("at", 1))

static func stand(time: String, mine: Array, theirs: Array) -> String:
	## Foot without armour against armour is relieved a minute and a half earlier (never under five minutes): left alone in a
	## trench it held 6 to 7 minutes in six battles out of six, so eight could not be won.
	var hulls := func(units: Array) -> bool: return units.has("tanks") or units.has("ifv")
	if hulls.call(mine) or not hulls.call(theirs):
		return time
	var s := maxi(300, int(time.get_slice(":", 0)) * 60 + int(time.get_slice(":", 1)) - 90)
	return "%d:%02d" % [s / 60, s % 60]

static func waves_of(units: Array, infantry := false, together := false) -> Array:
	## Two thirds of the men first, all the armour with the second wave, as in Defilade's own "defend the line": tanks in the first
	## wave pin the trench down and nobody in it shoots. Infantry waves come three times. Carriers without tanks go with their men, half
	## of them with each wave: sent after them they found everybody dead and drove about 200 m from the trench (Luxembourg).
	## `together`: we have as many machines as they. Foot sent ahead of two of theirs lay 150 m from our three and was shot there (Vasylivka, 17 of 17 of ours lived).
	var foot: Array = units.filter(func(u): return not u in MACHINES)
	var out := []
	for share in ([0.34, 0.5, 1.0] if infantry else [0.67, 1.0]):
		var n := int(ceil(foot.size() * share))
		out.append(foot.slice(0, n))
		foot = foot.slice(n)
	var late: Array = units.filter(func(u): return u in MACHINES)
	if not infantry and not "tanks" in late:
		for i in int(ceil(late.count("ifv") / 2.0)):
			late.erase("ifv")
			out[0].append("ifv")
	out[0 if together and not infantry else 1].append_array(late)
	return out.filter(func(x): return not x.is_empty())

func sortie_order(b: Dictionary) -> Dictionary:
	## The order of a raid or an ambush (gc_sortie.gd): a party on foot against a camp or a convoy.
	var r: Dictionary = w.regions[b["region"]]
	var kind := str(b.get("as", b["sortie"]))      # a round-up may be a raid or an ambush for an ally
	var raid: bool = kind != "ambush"
	var hunt: bool = b["sortie"] == "hunt"
	var mine := _party(b["attackers"], 6 if raid else 4, State.condition(w, b["attackers"], b["attacker"])).filter(func(u): return u != "mortar")
	while mine.size() < (5 if raid else 3):
		mine.append("rifles")
	if not "at" in mine:
		mine[mine.size() - 1] = "at"       # somebody has to stop the vehicles
	if not raid and mine.count("at") < 2 and "rifles" in mine:
		mine[mine.rfind("rifles")] = "at"       # a truck and a carrier: one rocket team got only one of them (Bakhmut)
	var theirs := ["apc", "ammo_truck", "ammo_truck", "rifles", "mg", "rifles"]      # two vehicles and five men died in their seats before the escort had walked up: 14 of ours lost nobody (Crete, Stary Oskol)
	var late := ["rifles", "rifles"]
	if raid:
		theirs = _party(b["defenders"], 4, {}).filter(func(u): return u != "mortar") + ["mortar"]
		while theirs.size() < 5:       # 14 men in a camp fell to 25 without hitting one of them, 15 with a mortar to 26 as well (Synelnykove); the five squads of a round-up cost us men (Denmark)
			theirs.append("rifles")
	if b.has("camp"):
		theirs = b["camp"].duplicate()
		late = ["rifles", "rifles"] if int(b["why"]) % 2 == 0 else ["rifles", "mg"]
	elif hunt and raid:           # never the same camp twice (gc_europe.hunt)
		theirs = [["rifles", "mg", "rifles"], ["rifles", "rifles", "rifles"], ["rifles", "at", "rifles", "mg"],
			["rifles", "mg", "rifles", "mg"], ["rifles", "mortar", "mg", "rifles", "mg"], ["rifles", "rifles", "at", "mg"]][int(b["why"])].duplicate()      # 12 men against 30 never hit one of ours (Denmark)
		late = ["rifles", "rifles"] if int(b["why"]) % 2 == 0 else ["rifles", "mg"]
	# In fog one mortar was not enough: the guards kept their heads up and 24 men lay 80 m from the camp until the reserve came (Moravia, five raids of seven).
	var mortars := [] if not raid else (["mortar", "mortar"] if str(b.get("sky", "")) == "fog" else ["mortar"])
	var spot := "%s|%d" % [b["region"], int(b["why"])] if hunt else ("%s|w%d" % [b["region"], int(b["turn"])] if b.get("week", false) else str(b["region"]))
	var order := {"name": "gc_t%d_%s_%s" % [int(b["turn"]), b["region"], b["sortie"]], "region": b["region"], "turn": b["turn"],
		"type": "raid" if raid else "ambush", "title": "%s: %s" % [Words.pick({"raid": "РЕЙД", "ambush": "ЗАСАДА", "hunt": "ОБЛАВА"}.get(kind, ""), "ROUND-UP" if kind == "hunt" else kind.to_upper()), str(r["name"]).to_upper()],
		"player": mine, "cover": mortars, "enemy": theirs, "late": late, "sent": {"player": mine.size() + mortars.size(), "enemy": theirs.size() + late.size()},
		"state": [], "look": battle_look(b["region"], spot), "map": map_code(b["region"], spot), "ground": r.get("ground", {}).duplicate(true),
		"side": (int(b["why"]) + w.seed) % 4 if hunt and raid else (side_of(b) if raid else 0)}      # an ambush waits by the road of the map: it cannot be turned
	order["men"] = {"player": _heads(mine + order["cover"]), "enemy": _heads(theirs + late)}
	if hunt or b.get("week", false):
		order["ground"] = {}          # another field than the one the battles of the district have dug up
		if str(b.get("sky", "")) != "":
			order["field"] = {"weather": b["sky"]}
	if raid:
		order["site"] = Site.choose(spot, w.seed, int(order["side"]), int(order["ground"].get("battles", 0)))
	b["order"] = order
	b["player"] = b["attacker"]
	return order

static func _heads(units: Array) -> int:
	return units.reduce(func(n, u): return n + int(State.SQUAD.get(u, 0)), 0)

func side_of(b: Dictionary) -> int:
	## The side of the field from which the attacker comes: where most of his men started the week.
	var here: Dictionary = w.regions[b["region"]]
	var men := {}
	for id in b["attackers"]:
		if w.armies.has(id):
			var a: Dictionary = w.armies[id]
			var home := str(a.get("from", a["region"]))
			if home != b["region"] and w.regions.has(home):
				men[home] = float(men.get(home, 0.0)) + w.army_power(a)
	var best := ""
	for x in men:
		if best == "" or men[x] > men[best]:
			best = x
	return Layout.side_of(here.get("lonlat", []), w.regions[best].get("lonlat", [])) if best != "" else 0

const SOVIET := ["RUS", "UKR", "BLR", "MDA", "GEO", "ARM", "AZE", "KAZ", "EST", "LVA", "LTU"]
const STYLE := {"winter": 1, "spring": 0, "summer": 0, "autumn": 0}   # Defilade's match "style" (1 = snow)

const STYLE_LETTER := {"winter": "W", "spring": "S", "summer": "S", "autumn": "S", "desert": "D"}

func map_code(region: String, spot := "") -> String:
	## spot: another place of the same district.
	## Defilade map generator code: <style><size>-<1C city><nI industry><nT towns>-R1H1W1-F-<seed>.
	## Known from the game's kept maps: W2-1C4T-R1H1W1-F-4ZK2 (winter), D2-1C1I2T-R1H1W1-F-4242 (desert).
	var r: Dictionary = w.regions[region]
	if r.has("mapgen"):
		return str(r["mapgen"])
	var t := str(r.get("terrain", "plains"))
	var letter: String = STYLE_LETTER["desert"] if t == "desert" else STYLE_LETTER.get(Weather.new(w).ground(region), "W")
	var towns: int = {"urban": 4, "plains": 3, "hills": 2, "forest": 2, "marsh": 2, "mountains": 1, "desert": 2}.get(t, 2)
	var mid := ("1C" if bool(r.get("city", false)) or t == "urban" else "") + ("1I" if float(r.get("industry", 0)) / float(r.get("size", 1.0)) >= 4.0 else "") + "%dT" % towns
	var n: int = abs(hash("%s|%d" % [spot if spot != "" else region, w.seed])) % 1679616   # 4 base-36 digits
	var seed := ""
	for i in 4:
		seed = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"[n % 36] + seed
		n /= 36
	return "%s2-%s-R1H1W1-F-%s" % [letter, mid, seed]

func battle_look(region: String, spot := "") -> Dictionary:
	## How the battle map looks: the game's own generator switches, picked from the region and the season.
	var r: Dictionary = w.regions[region]
	var t := str(r.get("terrain", "plains"))
	var s: String = Weather.new(w).ground(region)
	var desert := t == "desert"
	return {"style": 0 if desert else int(STYLE.get(s, 0)), "autumn": s != "winter" and not desert, "real_autumn": s == "autumn" and not desert,
		"desert_map": desert, "soviet_city": str(r.get("country", "")) in SOVIET,
		"industrial_town": float(r.get("industry", 0)) / float(r.get("size", 1.0)) >= 4.0, "capital": bool(r.get("city", false)),
		"map_seed": abs(hash("%s|%d" % [spot if spot != "" else region, w.seed])) % 1000000}

const CREW_DEAD := 1            # of the three men in a burnt tank or carrier ...
const CREW_HURT := 1            # ... the third gets out; the infantry gives the new crews

static func _crews(b: Dictionary, who: String) -> void:
	## Defilade counts no men inside machines: six tanks burnt and "nobody killed" (Podlasie).
	var on_field: Dictionary = b.get(who + "_field", {})
	if not b.has(who + "_people_lost") or not on_field.has("came"):
		return
	var hulls := func(d: Dictionary) -> int: return int(d.get("tank", 0)) + int(d.get("ifv", 0))
	if hulls.call(on_field) > 0:        # apart from the foot: thirteen went in, seven machines burnt, and the card buried all thirteen who stood in the trench alive (Bakhmut)
		on_field["crew"] = [CREW_DEAD * hulls.call(on_field), CREW_HURT * hulls.call(on_field)]
	var n: int = hulls.call(b[who + "_machines_lost"])
	var left := maxi(0, int(b[who + "_people_came"]) - int(b[who + "_people_lost"]))
	var dead := mini(n * CREW_DEAD, left)
	var hurt := mini(n * CREW_HURT, left - dead)
	b[who + "_people_lost"] = int(b[who + "_people_lost"]) + dead + hurt
	b[who + "_people_wounded"] = int(b[who + "_people_wounded"]) + hurt

func apply_result(b: Dictionary, result: Dictionary) -> void:
	## A BattleResult (tools/mission_result.py shape) becomes losses of the armies behind it, man for man and machine for machine:
	##   b["attacker_people_lost"] (dead, wounded and surrendered), b["attacker_people_wounded"], b["attacker_people_came"],
	##   b["attacker_machines_lost"] = {tank: n ...}, the same for the defender; gc_machines.gd writes them off
	##   b["attacker_loss"], b["defender_loss"]: how badly each side was mauled, a share of those who went; for the grade, the stores, the order
	var player: String = b.get("player", "")
	Purse.spend(w, b, player, result)
	var player_attacks: bool = b["attacker"] == player
	var won: bool = result.get("outcome", "") == "won"
	var left: Dictionary = result.get("men_left", {})
	var start: Dictionary = result.get("men_start", {})
	var hurt: Dictionary = result.get("wounded", {})
	var all: Dictionary = b.get("order", {}).get("battle", {})
	for key in all:        # the armies may have fewer by now than when the battle was drawn up
		all[key] = State.at_most(w, b["attackers"] if (key == "player") == player_attacks else b["defenders"], all[key])
	for side in ["BLUE", "RED"]:
		var who := "attacker" if (side == "BLUE") == player_attacks else "defender"
		var came := int(start.get(side, 0))
		if left.is_empty() or came <= 0:
			b[who + "_loss"] = 0.5          # the match broke off, nobody counted
			continue
		var dead := clampi(came - int(left.get(side, 0)), 0, came)
		var caught := clampi(int(result.get("prisoners", {}).get(side, 0)), 0, came - dead)      # they surrendered: gone for their army
		var wounded := clampi(int(hurt.get(side, 0)), 0, came - dead - caught)
		# The field is the main sector: the rest of the battle went the same way (Machines.SCALE). A raid is one party, man for man.
		var order: Dictionary = b.get("order", {})
		var key := "player" if side == "BLUE" else "enemy"
		var sent: Dictionary = order.get("battle", {}).get(key, {})
		var there := maxi(came, int(order.get("men", {}).get(key, 0)))       # a reserve that never came up lost nobody
		b[who + "_field"] = {"came": came, "dead": dead, "wounded": wounded, "caught": caught}
		if sent.is_empty():
			b[who + "_people_came"] = came
			b[who + "_people_lost"] = dead + wounded + caught
			b[who + "_people_caught"] = caught
			b[who + "_people_wounded"] = wounded
		else:
			b[who + "_people_came"] = int(sent["people"])
			b[who + "_people_caught"] = Machines.to_map("people", caught, there, int(sent["people"]))
			b[who + "_people_wounded"] = mini(int(sent["people"]) - int(b[who + "_people_caught"]), Machines.to_map("people", wounded, there, int(sent["people"])))
			b[who + "_people_lost"] = mini(int(sent["people"]), Machines.to_map("people", dead, there, int(sent["people"])) + int(b[who + "_people_wounded"]) + int(b[who + "_people_caught"]))
		b[who + "_loss"] = (dead + caught + WOUNDED * wounded) / came
	# Machines are counted one by one.
	if result.has("gear"):
		for side in ["BLUE", "RED"]:
			var lost := {}
			for k in result["gear"].get(side, {}):
				var g: Array = result["gear"][side][k]
				var key := "player" if side == "BLUE" else "enemy"
				var sent: Dictionary = b.get("order", {}).get("battle", {}).get(key, {})
				var burnt := maxi(0, int(g[0]) - int(g[1]))
				var there := maxi(int(g[0]), int(b.get("order", {}).get("force", {}).get(key, {}).get(k, 0)))
				lost[k] = burnt if sent.is_empty() else Machines.to_map(k, burnt, there, int(sent.get(k, 0)))
				b.get_or_add(("attacker" if (side == "BLUE") == player_attacks else "defender") + "_field", {})[k] = burnt
			var who := "attacker" if (side == "BLUE") == player_attacks else "defender"
			b[who + "_machines_lost"] = lost
			_crews(b, who)
	# The next battle here is fought on the same field, with what this one left on it.
	if w.regions.has(b["region"]):
		Ground.remember(w.regions[b["region"]], result.get("ground", {}), int(b.get("dug", 0)), int(b.get("order", {}).get("side", 0)), b.get("order", {}).get("site", {}))
	result.erase("ground")
	b["winner"] = player if won else (b["defender"] if player_attacks else b["attacker"])
	b["result"] = result
	b["status"] = "result"
