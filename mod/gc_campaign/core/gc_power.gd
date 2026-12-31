extends RefCounted
## A game of its own for any country, without the story of the crisis (docs/design/22-own-power.md): the real forces and economies of 2027 to one
## scale, invented rulers, conquest, building and treaties. The land and what is built on it: gc_estate.gd. Between countries: gc_pacts.gd.
## The battles, the armies and the supply roads are those of the campaigns. Every rule of this mode asks on() first: the campaigns do not know it.
##
## State: w.power = {goal, rel, deals, letters, begun} ({} = a campaign), saved with the world; w.factions[f].leader = {name, name_ru, name_uk, mind, face, since}.

const Tx := preload("gc_text.gd")
const Words := preload("gc_staff_words.gd")
const Names := preload("gc_names.gd")
const Machines := preload("gc_machines.gd")
const Lang := preload("gc_lang.gd")

const BOOK := "power"             # what the campaign is called in new_game() and in the saves
const SCENARIO := "scenario_power.json"
const MEN_SCALE := 400.0          # real soldiers to one of the map
const CAR_SCALE := 40.0           # real tanks, IFVs and guns to one of the map
const LEAST_MEN := 40
const LEAST_INCOME := 15.0
const PER_BN := 0.1               # income a week for one billion dollars of the economy at the country's own prices
const CHEAP := [[10000.0, 2.5], [20000.0, 2.0], [35000.0, 1.5]]     # GDP per head below -> prices are so much lower
const CALL := 0.12                # men a week for a million people, at peace
const ARMY := 160                 # men in an army of the start ...
const ARMY_LEAST := 60            # ... and no fewer than this
const STOCK_WEEKS := 4.0
const STOCK_LEAST := 300.0
const PAY_SHARE := 0.55           # of its income a country gives at most for the army it begins with: soldiers of a poor country are paid less
const SQUADS := ["rifles", "rifles", "mg", "rifles", "at", "rifles", "rifles", "mortar", "mg"]     # how an army grows, over and over
const GOALS := {"short": 0.25, "full": 0.5}      # share of the map's economy

## The six characters. war: how readily an AI ruler of this kind goes to war. The rest are the strong sides, 1.0 = like everybody.
const MINDS := {
	"conqueror": {"war": 3.0, "recruit": 0.85},
	"general": {"war": 1.6, "skill": 1.08},
	"industrialist": {"war": 0.6, "build": 0.8},
	"trader": {"war": 0.4, "trade": 1.3},
	"diplomat": {"war": 0.5, "charm": 12.0},
	"schemer": {"war": 1.2, "ops": 0.6},
}
const LIKELY := {"authoritarian": [3, 3, 2, 1, 1, 3], "hybrid": [2, 2, 2, 2, 1, 2]}      # weights in the order of MINDS
const LIKELY_FREE := [1, 1, 3, 3, 3, 1]
const REAL := ["Abbas"]            # surnames of our lists that a real leader of the same country has
const FACES := 6                  # civilians of a sheet of portraits an invented ruler may have
const ELECTION := 104             # weeks between two elections
const LOSES := 45.0               # a democracy sends its government home below this stability

var w = null
var sim = null
var _data := {}

func _init(world, simulation) -> void:
	w = world
	sim = simulation

func on() -> bool:
	return not w.power.is_empty()

func book() -> Dictionary:
	if _data.is_empty() and w.data_dir != "":
		_data = w.read_json(str(w.data_dir).path_join("power.json"))
	return _data

func about(f: String) -> Dictionary:
	return book().get("countries", {}).get(f, {})

# ------------------------------------------------------------------ the start

func begin_new() -> void:
	## After the data of the world is read and before the player's aim is set.
	w.power = {"goal": float(GOALS["full"]), "rel": {}, "deals": [], "letters": [], "begun": int(w.turn)}
	var places := {}
	for id in w.armies:
		places.get_or_add(w.armies[id]["faction"], []).append(w.armies[id]["region"])
	w.armies = {}
	w.next_army = 1
	_peace()
	for f in w.factions:
		_economy(f)
	sim.nation._spread_income()
	for f in w.factions:
		_forces(f, places.get(f, []))
	sim.estate.begin_new()
	for f in w.factions:
		var fd: Dictionary = w.factions[f]
		fd["pay"] = minf(1.0, PAY_SHARE * float(sim.estate.books(f)["in"]) / maxf(1.0, sim.upkeep(f)))
		fd["stock"]["supply"] = roundf(maxf(STOCK_LEAST, STOCK_WEEKS * sim.week_supply(f)))
		fd["leader"] = _elect(f)
		sim.nation.assign_generals(f)
	sim.pacts.begin_new()
	w.log.clear()

func _peace() -> void:
	## The big alliance is no more, nobody owes anybody a war. Of the wars only the one between Russia and Ukraine goes on.
	for f in w.factions:
		w.factions[f]["alliance"] = ""
	for k in w.wars.duplicate():
		var p: PackedStringArray = str(k).split("|")
		if k != w.war_key("RUS", "UKR"):
			w.make_peace(p[0], p[1])

static func prices(gdp: float, people: float) -> float:
	var head := gdp * 1.0e9 / maxf(1.0, people)
	for c in CHEAP:
		if head < float(c[0]):
			return float(c[1])
	return 1.0

func _fact(f: String, key: String, group: String, field: String) -> Variant:
	var d := about(f)
	if d.has(key):
		return d[key]
	var g = w.factions[f].get("info", {}).get(group, {})
	return g.get(field) if g is Dictionary else null

func _economy(f: String) -> void:
	var fd: Dictionary = w.factions[f]
	var gdp := float(_fact(f, "gdp", "economy", "gdp_usd_bn_2026"))
	var people := float(_fact(f, "population", "economy", "population"))
	var regime := str(_fact(f, "regime", "government", "regime"))
	var at_war: bool = not w.enemies_of(f).is_empty()
	fd["base_supply"] = maxf(LEAST_INCOME, PER_BN * gdp * prices(gdp, people))
	fd["base_manpower"] = maxf(1.5, CALL * people / 1.0e6)
	fd["soldiers"] = maxi(LEAST_MEN, roundi(float(_fact(f, "active", "military", "active")) / MEN_SCALE))
	fd["posture0"] = "peace"
	fd["posture"] = "war" if at_war else "peace"
	fd["posture_since"] = -99
	fd["stability"] = float(fd.get("stability", 55.0))
	fd["war_support"] = 60.0 if at_war else 35.0
	fd["war_support0"] = fd["war_support"]
	fd["debt"] = float(fd.get("debt", 50.0))
	fd["blocs"] = ["EU"] if "EU" in fd.get("blocs", []) else []
	fd["generals"] = []
	fd["info"] = {"government": {"regime": regime}, "economy": {"gdp_usd_bn_2026": gdp, "population": people}}      # and no real names
	for k in ["manpower_rate", "aid", "focus"]:
		fd.erase(k)

func _forces(f: String, places: Array) -> void:
	## The army of the real country to scale: so many men in armies of about ARMY, its machines shared out among them, the rest in the depot.
	var d := about(f)
	var men := int(w.factions[f]["soldiers"])
	w.factions[f].erase("soldiers")
	w.factions[f]["stock"]["manpower"] = float(roundi(men * 0.1))
	var n := maxi(1, roundi(men / float(ARMY)))
	if places.size() > n and men / places.size() >= ARMY_LEAST:
		n = places.size()
	var home: Array = w.regions_of(f).filter(func(id): return not id in places)
	var cap := str(w.factions[f]["capital"])
	home.sort_custom(func(a, b): return [a == cap, float(w.regions[a]["industry"]), a] > [b == cap, float(w.regions[b]["industry"]), b])
	places = places + home
	var ids := []
	for i in n:
		var part := men / n + (1 if i < men % n else 0)
		var units := {}
		var full := 0
		var k := 0
		while full < part:
			var kind: String = SQUADS[k % SQUADS.size()]
			units[kind] = int(units.get(kind, 0)) + 1
			full += Machines.men_in(kind)
			k += 1
		var id: String = w.add_army(f, places[i % places.size()], units)
		Machines.set_men(w.armies[id], part)
		ids.append(id)
	var left := {}
	for kind in Machines.KINDS:
		var all := roundi(float(d.get(kind, 0)) / CAR_SCALE)
		for i in n:
			var one := mini(all / n + (1 if i < all % n else 0), int(Machines.FULL[kind]))
			Machines.put(w.armies[ids[i]], kind, one)
			left[kind] = int(left.get(kind, all)) - one
	sim.machines.park(f)["depot"] = left

# ------------------------------------------------------------------ rulers

static func candidates(f: String, regime: String, seed: int) -> Array:
	## The three the player chooses from on the first screen. The same campaign number offers the same three.
	var dice := RandomNumberGenerator.new()
	dice.seed = hash("%s|%d|ruler" % [f, seed])
	var minds: Array = MINDS.keys()
	var out := []
	for i in 3:
		var l := Names.invent(f, dice, REAL + out.map(func(x): return str(x["name"]).get_slice(" ", 1)))
		l["mind"] = _mind(regime, dice, minds)
		minds.erase(l["mind"])
		l["face"] = (dice.randi() if i == 0 else int(out[0]["face"]) + i) % FACES
		l.merge({"title": "", "photo": "", "since": 0})
		out.append(l)
	return out

static func _mind(regime: String, dice: RandomNumberGenerator, among: Array) -> String:
	var weights: Array = LIKELY.get(regime, LIKELY_FREE)
	var all := 0.0
	for m in among:
		all += float(weights[MINDS.keys().find(m)])
	var x := dice.randf() * all
	for m in among:
		x -= float(weights[MINDS.keys().find(m)])
		if x < 0.0:
			return m
	return among[-1]

func _elect(f: String) -> Dictionary:
	var l: Dictionary = candidates(f, sim.pacts.regime(f), hash("%d|%d" % [w.seed, w.turn]))[0]
	l["since"] = int(w.turn)
	return l

func choose(f: String, i: int, seed: int, goal: String) -> void:
	## The player has picked one of the three of the first screen, and how much to win.
	w.power["goal"] = float(GOALS[goal])
	var l: Dictionary = candidates(f, sim.pacts.regime(f), seed)[clampi(i, 0, 2)]
	l["since"] = int(w.turn)
	w.factions[f]["leader"] = l

func new_ruler(f: String, why: String) -> void:
	## The old one is gone: a lost election or the fall of the government.
	var was := Lang.person(w.factions[f]["leader"])
	w.factions[f]["leader"] = _elect(f)
	var l: Dictionary = w.factions[f]["leader"]
	var line := {"election": Words.pick("%s: на выборах победил новый лидер, %s. Прежний, %s, уходит.", "%s: the election has been won by a new leader, %s. The old one, %s, steps down."),
		"fall": Words.pick("%s: правительство пало. К власти пришёл новый лидер, %s. Прежний, %s, бежал.", "%s: the government has fallen. A new leader, %s, has come to power. The old one, %s, has fled.")}[why] as String
	w.note("government", line % [w._fname(f), Lang.person(l), was], {"faction": f})

func mind(f: String) -> String:
	var l = w.factions.get(f, {}).get("leader")
	return str(l.get("mind", "")) if l is Dictionary else ""

func gift(f: String, key: String, usual := 1.0) -> float:
	## The strong side of the ruler of a country, 1.0 (or what is usual) outside this mode.
	return float(MINDS.get(mind(f), {}).get(key, usual)) if on() else usual

func pay(f: String) -> float:
	## What a soldier costs in this country, next to the price list.
	return float(w.factions[f].get("pay", 1.0)) * sim.estate.army_mult(f) if on() else 1.0

static func mind_name(m: String) -> String:
	return {"conqueror": Words.pick("Завоеватель", "Conqueror"), "general": Words.pick("Генерал", "General"), "industrialist": Words.pick("Промышленник", "Industrialist"),
		"trader": Words.pick("Торговец", "Trader"), "diplomat": Words.pick("Дипломат", "Diplomat"), "schemer": Words.pick("Интриган", "Schemer")}.get(m, "")

static func mind_text(m: String) -> String:
	## What the ruler is good at, and how he behaves at the head of another country.
	return {"conqueror": Words.pick("Новые части обходятся на 15% дешевле. Нападает на слабых соседей.", "New units cost 15% less. Attacks weak neighbours."),
		"general": Words.pick("Войска сражаются на 8% лучше. Держит большую армию.", "The troops fight 8% better. Keeps a large army."),
		"industrialist": Words.pick("Стройки обходятся на 20% дешевле. Строит заводы.", "Construction costs 20% less. Builds factories."),
		"trader": Words.pick("Торговля приносит на 30% больше. Предпочитает откупиться от войны.", "Trade brings in 30% more. Would rather buy off a war."),
		"diplomat": Words.pick("Другие страны охотнее идут на договоры. Собирает союзы против сильнейшего.", "Other countries sign treaties more willingly. Gathers alliances against the strongest."),
		"schemer": Words.pick("Тайные операции обходятся на 40% дешевле. Готовит мятежи у соседей.", "Secret operations cost 40% less. Stirs up revolts among the neighbours.")}.get(m, "")

# ------------------------------------------------------------------ the week

func end_turn() -> void:
	if not on():
		return
	sim.estate.end_turn()
	sim.pacts.end_turn()
	for f in w.factions:
		if w.factions[f]["alive"] and sim.pacts.state(f) == "democracy" and (w.turn + absi(hash(f))) % ELECTION == 0 and float(w.factions[f]["stability"]) < LOSES:
			new_ruler(f, "election")
			w.factions[f]["stability"] = maxf(55.0, float(w.factions[f]["stability"]))

# ------------------------------------------------------------------ victory

func worth(id: String) -> float:
	## A region's part of the economy of the map: what it gave its country at the start.
	return float(w.regions[id].get("base_supply", 0.0))

func share(f: String) -> float:
	## Own land and that of the vassals counts whole, that of the allies half.
	var all := 0.0
	var mine := 0.0
	for id in w.regions:
		var x := worth(id)
		var o: String = w.regions[id]["owner"]
		all += x
		if o == f or sim.pacts.overlord(o) == f:
			mine += x
		elif w.allied(o, f):
			mine += 0.5 * x
	return mine / maxf(1.0, all)

func goal() -> float:
	return float(w.power.get("goal", 0.5))

func verdict(f: String) -> String:
	if not w.factions[f]["alive"]:
		return "defeat"
	return "victory" if share(f) >= goal() else ""
