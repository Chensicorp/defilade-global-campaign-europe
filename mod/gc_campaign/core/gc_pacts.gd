extends RefCounted
## Between countries in the game of its own (gc_power.gd): how they feel about each other, treaties, wars of choice, peace with terms, vassals,
## unions, regions bought and exchanged, and what the other rulers want. A treaty is offered by offer(); weigh() tells beforehand what the other
## side will say and why, for the player and for the AI alike.
##
## State in w.power: rel {"A|B": what has happened between them lately}, deals [{kind, a, b, t, until, n, sum}], letters [offers to the player].
##   trade    both earn                  calm    no attack until a week     energy   a sells n units to b
##   vassal   b obeys a and pays         tribute b pays a until a week
## A union is the alliance of the world (factions[f].alliance), its name begins with UNION. factions[f]: broken = the week it broke its word,
## claim {on, from}, reform {to, until}.

const Words := preload("gc_staff_words.gd")

const UNION := "union:"
const STATE_OF := {"full_democracy": "democracy", "flawed_democracy": "democracy", "hybrid": "president", "authoritarian": "junta"}
const REGIME_OF := {"democracy": "flawed_democracy", "president": "hybrid", "junta": "authoritarian"}
const FADE := 0.5                 # what has happened is forgotten by so much a week
const TRADE_SHARE := 0.03         # of the smaller economy, to both
const PARTNERS := 3               # trade partners without a single trade hub
const ENERGY_PRICE := 4.0
const VASSAL_PAYS := 0.2
const TRIBUTE := 0.15
const TRIBUTE_WEEKS := 104
const CALM_WEEKS := 52
const REPUTATION := 52            # so many weeks a broken word is remembered
const CLAIM_WEEKS := 8
const CLAIM_PRICE := 100.0
const CLAIM_GOOD := 78            # a prepared claim is a reason for war so long
const REFORM_WEEKS := 6
const REFORM_PRICE := 150.0
const JOIN_AFTER := 26            # weeks in one union before two countries may become one
const LAND_YEARS := 104.0         # a region costs what it earns in two years ...
const LAND_LEAST := 100.0
const LETTER_WEEKS := 4
const SHOCK := {"democracy": 15.0, "president": 8.0, "junta": 0.0}      # stability a war without a reason costs at home

const AI_EVERY := 4
const WAR_CHANCE := 0.05
const WAR_STATE := {"democracy": 0.3, "president": 0.9, "junta": 1.3}
const WAR_EDGE := 1.7             # an AI ruler attacks only with so much more than everybody who would answer
const WAR_REST := 26
const UNION_MOST := 5             # AI rulers do not gather more members than this
const UNION_AFTER := 8
const UNION_CHANCE := 0.25

var w = null
var sim = null
var _nature := {}
var _force := {}                  # only while the week is being thought over (_measure)
var _near := {}

func _init(world, simulation) -> void:
	w = world
	sim = simulation

func on() -> bool:
	return not w.power.is_empty()

func begin_new() -> void:
	## The states of the European Union go on helping Ukraine; nobody else gets convoys.
	for f in w.factions:
		w.factions[f]["aid_from"] = ["EU"] if f == "UKR" else []
	_count_wars()

# ------------------------------------------------------------------ states

func regime(f: String) -> String:
	return str(w.factions[f].get("info", {}).get("government", {}).get("regime", ""))

func state(f: String) -> String:
	return STATE_OF.get(regime(f), "president")

static func state_name(s: String) -> String:
	return {"democracy": Words.pick("Демократия", "Democracy"), "president": Words.pick("Сильный президент", "Strong president"), "junta": Words.pick("Военная хунта", "Military junta")}.get(s, "")

static func state_text(s: String) -> String:
	return {"democracy": Words.pick("Порядок и торговля лучше. Война без повода вызывает протесты, на выборах можно потерять власть.", "Order and trade are better. A war without a reason brings protests, and power can be lost at an election."),
		"president": Words.pick("Ни сильных сторон, ни слабых. Война без повода вызывает недовольство.", "No strong sides and no weak ones. A war without a reason causes discontent."),
		"junta": Words.pick("Армия обходится на 20% дешевле, повод для войны не нужен. Торговля хуже, захваченные земли чаще бунтуют, демократии держатся подальше.", "The army costs 20% less and a war needs no reason. Trade is worse, captured land revolts more often, democracies keep their distance.")}.get(s, "")

func can_reform(f: String, to: String) -> Dictionary:
	if state(f) == to:
		return _no(Words.pick("Этот строй уже действует", "This system is already in place"))
	if w.factions[f].has("reform"):
		return _no(Words.pick("Реформа уже идёт", "A reform is already under way"))
	if float(w.factions[f]["stock"]["supply"]) < REFORM_PRICE:
		return _no(Words.pick("Нужно припасов: %d", "Supplies needed: %d") % int(REFORM_PRICE))
	return _yes("")

func reform(f: String, to: String) -> Dictionary:
	var c := can_reform(f, to)
	if c["ok"]:
		_pay(f, REFORM_PRICE)
		w.factions[f]["reform"] = {"to": to, "until": int(w.turn) + REFORM_WEEKS}
		return _yes(Words.pick("Реформа началась. Новый строй вступит в силу через %s.", "The reform has begun. The new system comes into force in %s.") % Words.over(REFORM_WEEKS))
	return c

func _reforms() -> void:
	for f in w.factions:
		var r: Dictionary = w.factions[f].get("reform", {})
		if not r.is_empty() and w.turn + 1 >= int(r["until"]):
			w.factions[f].erase("reform")
			w.factions[f]["info"]["government"]["regime"] = REGIME_OF[r["to"]]
			w.factions[f]["stability"] = maxf(0.0, float(w.factions[f]["stability"]) - 10.0)
			w.note("government", Words.pick("%s: сменился государственный строй. Теперь это %s", "%s: the system of government has changed. It is now a %s") % [w._fname(f), state_name(r["to"]).to_lower()], {"faction": f})

# ------------------------------------------------------------------ feelings

func natural(a: String, b: String) -> float:
	## What there was between them before the game.
	if _nature.is_empty():
		for x in sim.power.book().get("relations", []):
			_nature[w.war_key(x[0], x[1])] = float(x[2])
	var k: String = w.war_key(a, b)
	if _nature.has(k):
		return _nature[k]
	var n := 0.0
	if state(a) == "democracy" and state(b) == "democracy":
		n += 20.0
	elif "junta" in [state(a), state(b)] and "democracy" in [state(a), state(b)]:
		n -= 15.0
	if not w.factions[a].get("blocs", []).is_empty() and not w.factions[b].get("blocs", []).is_empty():
		n += 15.0
	return n

func mood(a: String, b: String, d := 0.0) -> float:
	## What has happened lately; d adds to it.
	var k: String = w.war_key(a, b)
	if d != 0.0:
		w.power["rel"][k] = clampf(float(w.power["rel"].get(k, 0.0)) + d, -100.0, 100.0)
	return float(w.power["rel"].get(k, 0.0))

func growth(f: String) -> float:
	## Part of the map's economy the country has taken since the beginning, as it was at the end of the last week.
	return float(w.power.get("grown", {}).get(f, 0.0))

func _measure() -> void:
	## Who has grown, and what the week's thinking needs over and over: the strength of every army and who borders on whom.
	var all := 0.0
	var now := {}
	for id in w.regions:
		var x: float = sim.power.worth(id)
		all += x
		now[w.regions[id]["owner"]] = float(now.get(w.regions[id]["owner"], 0.0)) + x
	var grown := {}
	_force = {}
	_near = {}
	for f in w.factions:
		var x := (float(now.get(f, 0.0)) - float(w.factions[f].get("base_supply", 0.0))) / maxf(1.0, all)
		if x > 0.001 and w.factions[f]["alive"]:
			grown[f] = x
		_force[f] = maxf(1.0, sim.diplomacy.power(f))
		_near[f] = sim.diplomacy.neighbours(f)
	w.power["grown"] = grown

func _start_share(f: String) -> float:
	var all := 0.0
	for x in w.factions:
		all += float(w.factions[x].get("base_supply", 0.0))
	return float(w.factions[f].get("base_supply", 0.0)) / maxf(1.0, all)

func broken(f: String) -> bool:
	return w.turn - int(w.factions[f].get("broken", -9999)) <= REPUTATION

func feels(who: String, about: String) -> Dictionary:
	## How the country `who` feels about `about`: {sum -100..100, why [[text, points]]}.
	var why := []
	var add := func(text: String, n: float) -> void:
		if absf(n) >= 0.5:
			why.append([text, roundf(n)])
	add.call(Words.pick("Давние отношения", "Old relations"), natural(who, about))
	add.call(Words.pick("Недавние события", "Recent events"), mood(who, about))
	if w.at_war(who, about):
		add.call(Words.pick("Идёт война", "At war"), -60.0)
	elif w.allied(who, about):
		add.call(Words.pick("Мы в одном союзе", "Members of one union"), 25.0)
	add.call(Words.pick("Торговля", "Trade"), 8.0 if not deal("trade", who, about).is_empty() else 0.0)
	add.call(Words.pick("Договор о ненападении", "Non-aggression treaty"), 5.0 if not deal("calm", who, about).is_empty() else 0.0)
	add.call(Words.pick("Характер лидера", "The leader's character"), sim.power.gift(about, "charm", 0.0))
	add.call(Words.pick("Нарушенные договоры", "Broken treaties"), -25.0 if broken(about) else 0.0)
	if not w.allied(who, about):
		add.call(Words.pick("Захватывает чужие земли", "Seizes foreign land"), -minf(40.0, 400.0 * growth(about)))
	var sum := 0.0
	for x in why:
		sum += float(x[1])
	return {"sum": clampf(sum, -100.0, 100.0), "why": why}

func least_liked(f: String) -> String:
	## Of the neighbours.
	var best := ""
	var least := 0.0
	for t in sim.diplomacy.neighbours(f):
		var x := feeling(f, t)
		if not w.allied(f, t) and (x < least or (x == least and t < best)):
			least = x
			best = t
	return best

func feeling(who: String, about: String) -> float:
	return float(feels(who, about)["sum"])

static func feeling_name(n: float) -> String:
	for x in [[-60.0, Words.pick("ненависть", "hatred")], [-20.0, Words.pick("вражда", "hostility")], [20.0, Words.pick("равнодушие", "indifference")], [50.0, Words.pick("уважение", "respect")], [75.0, Words.pick("дружба", "friendship")]]:
		if n < float(x[0]):
			return x[1]
	return Words.pick("доверие", "trust")

# ------------------------------------------------------------------ treaties

func deals_of(f: String, kind := "") -> Array:
	return w.power.get("deals", []).filter(func(d): return (d["a"] == f or d["b"] == f) and (kind == "" or d["kind"] == kind))

func deal(kind: String, a: String, b: String) -> Dictionary:
	for d in w.power.get("deals", []):
		if d["kind"] == kind and ((d["a"] == a and d["b"] == b) or (d["a"] == b and d["b"] == a)):
			return d
	return {}

static func other(d: Dictionary, f: String) -> String:
	return d["b"] if d["a"] == f else d["a"]

func _sign(kind: String, a: String, b: String, more := {}) -> void:
	var d := {"kind": kind, "a": a, "b": b, "t": int(w.turn), "until": -1, "sum": 0.0}
	d.merge(more, true)
	w.power["deals"].append(d)
	_price(d)

func _price(d: Dictionary) -> void:
	## What a treaty is worth this week. Counted once a week, so that the turn and every window say the same.
	match d["kind"]:
		"trade":
			d["sum"] = TRADE_SHARE * minf(sim.estate.home_income(d["a"]), sim.estate.home_income(d["b"]))
		"vassal":
			d["sum"] = VASSAL_PAYS * sim.estate.home_income(d["b"])
		"tribute":
			d["sum"] = TRIBUTE * sim.estate.home_income(d["b"])
		"energy":
			d["sum"] = ENERGY_PRICE * int(d["n"])

func drop(d: Dictionary) -> void:
	w.power["deals"].erase(d)

func trade(f: String) -> float:
	var n := 0.0
	for d in deals_of(f, "trade"):
		n += float(d["sum"])
	return n

func partners_max(f: String) -> int:
	var n := PARTNERS
	for id in w.regions_of(f):
		n += sim.estate.level(id, "trade")
	return n

func energy_bought(f: String) -> int:
	var n := 0
	for d in deals_of(f, "energy"):
		n += int(d["n"]) * (1 if d["b"] == f else -1)
	return n

func energy_money(f: String) -> float:
	var n := 0.0
	for d in deals_of(f, "energy"):
		n += float(d["sum"]) * (1.0 if d["a"] == f else -1.0)
	return n

func tributes(f: String) -> Array:
	## [[country, money a week], ...], less than nothing when we pay.
	var out := []
	for d in deals_of(f, "vassal") + deals_of(f, "tribute"):
		out.append([other(d, f), float(d["sum"]) * (1.0 if d["a"] == f else -1.0)])
	return out

func overlord(f: String) -> String:
	for d in w.power.get("deals", []):
		if d["kind"] == "vassal" and d["b"] == f:
			return d["a"]
	return ""

func vassals(f: String) -> Array:
	return deals_of(f, "vassal").filter(func(d): return d["a"] == f).map(func(d): return d["b"])

func union_of(f: String) -> Array:
	## Everybody in the union of f, f itself as well.
	var al: String = w.alliance_of(f)
	return [f] if al == "" else w.factions.keys().filter(func(x): return w.factions[x]["alive"] and w.alliance_of(x) == al)

func union_name(f: String) -> String:
	return ", ".join(union_of(f).map(func(x): return w._fname(x)))

func _unite(a: String, b: String) -> void:
	var al: String = w.alliance_of(a)
	if al == "":
		al = UNION + a
		w.factions[a]["alliance"] = al
	w.factions[b]["alliance"] = al
	w.factions[b]["union_t"] = int(w.turn)
	w.factions[a].get_or_add("union_t", int(w.turn))

func leave(f: String) -> Dictionary:
	if w.alliance_of(f) == "":
		return _no(Words.pick("Страна не состоит в союзе", "The country is in no union"))
	if overlord(f) != "":
		return _no(Words.pick("Вассал не может выйти из союза", "A vassal cannot leave the union"))
	var were: Array = union_of(f)
	for x in were:
		if x != f:
			mood(f, x, -20.0)
	if were.filter(func(x): return x != f and overlord(x) != f).size() <= 1:      # nobody is left to be in a union with
		for x in were:
			if overlord(x) == "" and vassals(x).is_empty():
				w.factions[x]["alliance"] = ""
				w.factions[x].erase("union_t")
	w.factions[f]["alliance"] = "" if vassals(f).is_empty() else UNION + f
	w.factions[f].erase("union_t")
	for v in vassals(f):
		w.factions[v]["alliance"] = w.factions[f]["alliance"]
	return _yes(Words.pick("%s выходит из союза", "%s leaves the union") % w._fname(f))

# ------------------------------------------------------------------ offers

func force(f: String) -> float:
	return float(_force[f]) if _force.has(f) else maxf(1.0, sim.diplomacy.power(f))

func near(f: String) -> Array:
	return _near[f] if _near.has(f) else sim.diplomacy.neighbours(f)

func _edge(f: String, t: String) -> float:
	## How many times f is stronger than t, in doublings.
	return log(force(f) / force(t)) / log(2.0)

func land_price(id: String) -> float:
	return roundf(maxf(LAND_LEAST, LAND_YEARS * sim.power.worth(id)))

func claims_land(f: String, t: String) -> bool:
	return w.regions_of(t).any(func(id): return str(w.regions[id].get("country", "")) == f)

func has_claim(f: String, t: String) -> bool:
	var c: Dictionary = w.factions[f].get("claim", {})
	return claims_land(f, t) or (str(c.get("on", "")) == t and w.turn >= int(c["from"]) and w.turn < int(c["from"]) + CLAIM_GOOD)

func threat_to(f: String) -> String:
	## The neighbour it has most to fear from.
	var best := ""
	var most := 1.5
	for n in near(f):
		if w.allied(f, n) or feeling(f, n) > 25.0:
			continue
		var k := force(n) / force(f) * (1.5 if growth(n) > 0.01 else 1.0)
		if k > most:
			most = k
			best = n
	return best

func impossible(f: String, t: String, o: Dictionary) -> String:
	## "" or why there is nothing to talk about, whatever they feel.
	if not w.factions.has(t) or t == f or not w.factions[t]["alive"]:
		return Words.pick("Такой страны нет", "There is no such country")
	var war: bool = w.at_war(f, t)
	if (o["kind"] == "peace") != war:
		return Words.pick("Сначала нужен мир", "Peace has to come first") if war else Words.pick("Войны между нами нет", "We are not at war")
	if overlord(f) != "" and o["kind"] in ["union", "vassal", "join"]:
		return Words.pick("Вассал не решает такие дела сам", "A vassal does not decide such things alone")
	match o["kind"]:
		"trade":
			if not deal("trade", f, t).is_empty():
				return Words.pick("Торговый договор уже действует", "A trade treaty is already in force")
			for x in [f, t]:
				if deals_of(x, "trade").size() >= partners_max(x):
					return Words.pick("%s: больше торговых партнёров не обслужить, нужны торговые узлы", "%s cannot serve more trade partners, trade hubs are needed") % w._fname(x)
		"calm":
			if not deal("calm", f, t).is_empty() or w.allied(f, t):
				return Words.pick("Мы уже обещали не нападать друг на друга", "We have already promised not to attack each other")
		"energy":
			var seller: String = f if o.get("sell", false) else t
			if sim.estate.energy(seller) < int(o.get("n", 1)):
				return Words.pick("%s: лишней энергии нет", "%s has no energy to spare") % w._fname(seller)
		"gift":
			if float(w.factions[f]["stock"]["supply"]) < float(o["sum"]):
				return Words.pick("Нужно припасов: %d", "Supplies needed: %d") % int(o["sum"])
		"union":
			if w.allied(f, t):
				return Words.pick("Мы уже в одном союзе", "We are already in one union")
			if w.alliance_of(t) != "":
				return Words.pick("%s состоит в другом союзе", "%s is a member of another union") % w._fname(t)
			if not w.enemies_of(t).is_empty() and not w.enemies_of(t).all(func(e): return w.at_war(f, e)):
				return Words.pick("%s ведёт войну. Союз втянул бы в неё и нас", "%s is at war. A union would draw us in as well") % w._fname(t)
		"vassal":
			if overlord(t) != "":
				return Words.pick("%s уже подчиняется другой стране", "%s already obeys another country") % w._fname(t)
			if not vassals(t).is_empty():
				return Words.pick("У этой страны есть свои вассалы", "This country has vassals of its own")
		"join":
			if not w.allied(f, t) or w.turn - maxi(int(w.factions[t].get("union_t", w.turn)), int(w.factions[f].get("union_t", w.turn))) < JOIN_AFTER:
				return Words.pick("Нужно прожить в одном союзе не меньше %s", "At least %s in one union are needed") % Words.weeks(JOIN_AFTER)
			if not vassals(t).is_empty():
				return Words.pick("У этой страны есть свои вассалы", "This country has vassals of its own")
		"land", "swap":
			var id := str(o["region"])
			if w.regions[id]["owner"] != t or id == str(w.factions[t]["capital"]):
				return Words.pick("Столицу не продают", "A capital is not for sale")
			if w.hostile_power_in(id, t) > 0.0:
				return Words.pick("В районе идут бои", "There is fighting in the district")
			if o["kind"] == "swap" and (w.regions[o["give"]]["owner"] != f or o["give"] == str(w.factions[f]["capital"])):
				return Words.pick("Отдать можно только свою область, но не столицу", "Only a region of our own can be given, and not the capital")
			if o["kind"] == "land" and float(w.factions[f]["stock"]["supply"]) < float(o["sum"]):
				return Words.pick("Нужно припасов: %d", "Supplies needed: %d") % int(o["sum"])
	return ""

func weigh(f: String, t: String, o: Dictionary) -> Dictionary:
	## What t would say to the offer of f and why: {ok, sum, why [[text, points]], no}. It agrees from nothing upwards.
	var no := impossible(f, t, o)
	if no != "":
		return {"ok": false, "sum": -100.0, "why": [], "no": no}
	var why := []
	var add := func(text: String, n: float) -> void:
		if absf(n) >= 0.5:
			why.append([text, roundf(n)])
	var rel := feeling(t, f)
	var word := Words.pick("Отношение к нам", "How they feel about us")
	var mind: String = sim.power.mind(t)
	match o["kind"]:
		"trade":
			add.call(word, rel)
			add.call(Words.pick("Торговля выгодна обоим", "Trade pays for both"), 20.0)
			add.call(Words.pick("Характер лидера", "The leader's character"), 15.0 if mind == "trader" else 0.0)
		"calm":
			add.call(word, rel)
			add.call(Words.pick("Хотят спокойной границы", "They want a quiet border"), 10.0)
			add.call(Words.pick("Наша армия сильнее", "Our army is stronger") if _edge(f, t) > 0.0 else Words.pick("Наша армия слабее", "Our army is weaker"), clampf(12.0 * _edge(f, t), -25.0, 25.0))
			add.call(Words.pick("Сами хотят наших земель", "They want our land themselves"), -35.0 if _wants(t, f) else 0.0)
		"energy":
			add.call(word, rel)
			add.call(Words.pick("Хорошая цена", "A good price"), 25.0)
		"gift":
			add.call(Words.pick("От подарков не отказываются", "Nobody refuses a gift"), 10.0)
		"union":
			add.call(word, rel)
			add.call(Words.pick("Союз обязывает воевать за других", "A union means fighting for others"), -55.0)
			var foe := threat_to(t)
			add.call(Words.pick("Боятся соседа: %s", "They fear a neighbour: %s") % w._fname(foe) if foe != "" else "", 30.0 if foe != "" and foe != f and not w.allied(f, foe) else 0.0)
			add.call(Words.pick("Характер лидера", "The leader's character"), 10.0 if mind == "diplomat" else 0.0)
			add.call(Words.pick("Мы ведём войну", "We are at war"), -30.0 if not w.enemies_of(f).is_empty() else 0.0)
		"vassal":
			add.call(word, rel * 0.5)
			add.call(Words.pick("Никто не хочет терять независимость", "Nobody wants to lose independence"), -90.0)
			add.call(Words.pick("Наша армия сильнее", "Our army is stronger"), clampf(25.0 * _edge(f, t), 0.0, 90.0))
			add.call(Words.pick("Боятся соседа: %s", "They fear a neighbour: %s") % w._fname(threat_to(t)) if threat_to(t) != "" else "", 15.0 if threat_to(t) not in ["", f] else 0.0)
		"join":
			add.call(word, rel)
			add.call(Words.pick("Никто не хочет терять независимость", "Nobody wants to lose independence"), -110.0)
			add.call(Words.pick("Наша экономика больше", "Our economy is larger"), clampf(12.0 * log(sim.estate.home_income(f) / maxf(1.0, sim.estate.home_income(t))) / log(2.0), 0.0, 40.0))
		"land":
			var fair := land_price(o["region"])
			add.call(word, rel * 0.5)
			add.call(Words.pick("Землю продают неохотно", "Land is sold with reluctance"), -35.0)
			add.call(Words.pick("Цена", "The price"), clampf(60.0 * (float(o["sum"]) / fair - 1.0), -80.0, 80.0))
			_soil(add, t, f, o["region"])
		"swap":
			var ours: float = sim.power.worth(o["give"])
			var theirs: float = sim.power.worth(o["region"])
			add.call(word, rel * 0.5)
			add.call(Words.pick("Землю отдают неохотно", "Land is given up with reluctance"), -20.0)
			add.call(Words.pick("Разница в ценности земель", "The difference in the value of the land"), clampf(80.0 * (ours - theirs) / maxf(1.0, maxf(ours, theirs)), -80.0, 80.0))
			_soil(add, t, f, o["region"])
			add.call(Words.pick("Возвращают свою землю", "They get their own land back"), 40.0 if str(w.regions[o["give"]].get("country", "")) == t else 0.0)
		"peace":
			_peace_wish(add, t, f, str(o.get("terms", "line")))
	var sum := 0.0
	for x in why:
		sum += float(x[1])
	return {"ok": sum >= 0.0, "sum": sum, "why": why, "no": ""}

func _soil(add: Callable, t: String, f: String, id: String) -> void:
	var r: Dictionary = w.regions[id]
	add.call(Words.pick("Это их собственная земля", "It is their own land"), -30.0 if str(r.get("country", "")) == t else 0.0)
	add.call(Words.pick("Раньше эта земля была нашей", "The land used to be ours"), 15.0 if str(r.get("country", "")) == f else 0.0)

## The terms of a peace, seen by the side that offers: the front stays, everybody goes home, they pay, we pay, they obey.
const TERMS := ["line", "back", "they_pay", "we_pay", "obey"]

static func terms_name(x: String) -> String:
	return {"line": Words.pick("Каждый остаётся на своих позициях", "Everyone keeps what they hold"), "back": Words.pick("Вернуть друг другу захваченные земли", "Return the captured land to each other"),
		"they_pay": Words.pick("Они платят нам дань два года", "They pay us tribute for two years"), "we_pay": Words.pick("Мы платим им дань два года", "We pay them tribute for two years"),
		"obey": Words.pick("Они становятся нашим вассалом", "They become our vassal")}.get(x, "")

func held(f: String, t: String) -> Array:
	## Regions of t in the hands of f.
	return w.regions_of(f).filter(func(id): return str(w.regions[id].get("core", "")) == t)

func _part(ids: Array, t: String) -> float:
	var n := 0.0
	for id in ids:
		n += sim.power.worth(id)
	return n / maxf(1.0, float(w.factions[t].get("base_supply", 1.0)))

func _peace_wish(add: Callable, t: String, f: String, terms: String) -> void:
	## How much t wants the peace f offers.
	var fd: Dictionary = w.factions[t]
	var lost := _part(held(f, t), t)
	var won := _part(held(t, f), t)
	add.call(Words.pick("Люди устали от войны", "People are tired of the war") if float(fd["war_support"]) < 50.0 else Words.pick("Люди верят в победу", "People believe in victory"), (50.0 - float(fd["war_support"])) * 0.9)
	add.call(Words.pick("Наша армия сильнее", "Our army is stronger") if _edge(f, t) > 0.0 else Words.pick("Наша армия слабее", "Our army is weaker"), clampf(22.0 * _edge(f, t), -50.0, 60.0))
	add.call(Words.pick("Потеряли много земли", "They have lost much land"), minf(50.0, 70.0 * lost))
	add.call(Words.pick("Воюют и с другими странами", "They fight other countries too"), minf(20.0, 10.0 * (w.enemies_of(t).size() - 1)))
	add.call(Words.pick("Война идёт давно", "The war has lasted long"), minf(25.0, 0.4 * (w.turn - int(fd.get("war_t", {}).get(f, w.turn)))))
	add.call(Words.pick("Столица потеряна", "Their capital is lost"), 20.0 if int(fd.get("capitals_lost", 0)) > 0 else 0.0)
	match terms:
		"line":
			add.call(Words.pick("Их земля остаётся у нас", "We keep their land"), -minf(40.0, 15.0 + 40.0 * lost) if lost > 0.0 else 0.0)
			add.call(Words.pick("Наша земля остаётся у них", "They keep our land"), minf(25.0, 10.0 + 30.0 * won) if won > 0.0 else 0.0)
		"back":
			add.call(Words.pick("Получат назад свою землю", "They get their land back"), minf(30.0, 15.0 + 30.0 * lost) if lost > 0.0 else 0.0)
			add.call(Words.pick("Должны отдать захваченное", "They have to return what they have taken"), -minf(50.0, 20.0 + 60.0 * won) if won > 0.0 else 0.0)
		"they_pay":
			add.call(Words.pick("Дань", "Tribute"), -30.0)
		"we_pay":
			add.call(Words.pick("Дань", "Tribute"), 30.0)
		"obey":
			add.call(Words.pick("Никто не хочет терять независимость", "Nobody wants to lose independence"), -80.0)

func offer(f: String, t: String, o: Dictionary) -> Dictionary:
	## The offer is made. An AI country answers at once, the player gets a letter. {ok, text}
	var c := weigh(f, t, o)
	if str(c["no"]) != "":
		return _no(c["no"])
	if not w.factions[t].get("ai", true):
		_write(f, t, o)
		return _yes("")
	if not c["ok"]:
		if not w.factions[f].get("ai", true):
			w.factions[f].get_or_add("asked", {})[t] = int(w.turn)
		return _no(Words.pick("%s отвечает отказом", "%s refuses") % w._fname(t))
	return _yes(conclude(f, t, o))

func _pay(f: String, sum: float) -> void:
	w.factions[f]["stock"]["supply"] = float(w.factions[f]["stock"]["supply"]) - sum

func conclude(f: String, t: String, o: Dictionary) -> String:
	## Both have agreed. Returns what the news say.
	var said := ""
	match o["kind"]:
		"trade":
			_sign("trade", f, t)
			said = Words.pick("%s и %s подписали торговый договор", "%s and %s have signed a trade treaty")
		"calm":
			_sign("calm", f, t, {"until": int(w.turn) + CALM_WEEKS})
			said = Words.pick("%s и %s договорились год не нападать друг на друга", "%s and %s have agreed not to attack each other for a year")
		"energy":
			var a: String = f if o.get("sell", false) else t
			_sign("energy", a, t if a == f else f, {"n": int(o.get("n", 1)), "until": int(w.turn) + CALM_WEEKS})
			said = Words.pick("%s и %s договорились о поставках энергии", "%s and %s have agreed on energy supplies")
		"gift":
			_pay(f, float(o["sum"]))
			_pay(t, -float(o["sum"]))
			mood(f, t, gift_worth(t, float(o["sum"])))
			said = Words.pick("%s отправляет подарок стране %s", "%s sends a gift to %s")
		"union":
			_unite(f, t)
			for e in w.enemies_of(f):
				w.open_war(t, e)
			said = Words.pick("%s и %s заключили союз", "%s and %s have formed a union")
		"vassal":
			_bow(f, t)
			said = Words.pick("%s принимает под свою власть вассала: %s", "%s takes a vassal under its rule: %s")
		"join":
			_absorb(f, t)
			said = Words.pick("%s и %s объединились в одну страну", "%s and %s have become one country")
		"land":
			_pay(f, float(o["sum"]))
			_pay(t, -float(o["sum"]))
			_hand(o["region"], f)
			said = Words.pick("%s покупает землю у страны %s", "%s buys land from %s")
		"swap":
			_hand(o["region"], f)
			_hand(o["give"], t)
			said = Words.pick("%s и %s обменялись землями", "%s and %s have exchanged land")
		"peace":
			return _settle(f, t, str(o.get("terms", "line")))
	var line: String = said % [w._fname(f), w._fname(t)]
	w.note("treaty", line, {"faction": f, "with": t, "treaty": o["kind"]})
	return line

func gift_worth(t: String, sum: float) -> float:
	return clampf(5.0 * sum / maxf(20.0, sim.estate.home_income(t)), 1.0, 25.0)

func _hand(id: String, to: String) -> void:
	## Without a shot: the administration stays at work.
	for a in w.armies_in(id, w.regions[id]["owner"]):
		a["region"] = _refuge(a["faction"], id)
	w.set_owner(id, to)
	if str(w.regions[id].get("country", "")) == to:
		w.regions[id]["core"] = to

func _refuge(f: String, id: String) -> String:
	for n in w.regions[id]["neighbors"]:
		if w.regions[n]["owner"] == f:
			return n
	return w.factions[f]["capital"]

func _bow(f: String, t: String) -> void:
	for d in deals_of(t, "tribute") + deals_of(t, "calm"):
		if other(d, t) == f:
			drop(d)
	_sign("vassal", f, t)
	for e in w.enemies_of(t):       # their quarrels end, the master's become theirs
		if not w.at_war(f, e):
			w.make_peace(t, e)
	if w.alliance_of(f) == "":
		w.factions[f]["alliance"] = UNION + f
	w.factions[t]["alliance"] = w.factions[f]["alliance"]
	for e in w.enemies_of(f):
		w.open_war(t, e)

func _absorb(f: String, t: String) -> void:
	for a in w.armies_of(t):
		a["faction"] = f
		a.erase("general")
	for id in w.regions_of(t):
		w.set_owner(id, f)
	for k in ["supply", "manpower"]:
		w.factions[f]["stock"][k] = float(w.factions[f]["stock"][k]) + maxf(0.0, float(w.factions[t]["stock"][k]))
	var from: Dictionary = sim.machines.park(t)["depot"]
	var to: Dictionary = sim.machines.park(f)["depot"]
	for k in from:
		to[k] = int(to.get(k, 0)) + int(from[k])
		from[k] = 0
	sim.nation.assign_generals(f)

func break_deal(f: String, d: Dictionary) -> void:
	## f walks out of a treaty before its time.
	var t := other(d, f)
	drop(d)
	mood(f, t, -15.0)
	if d["kind"] in ["calm", "vassal", "tribute"]:
		w.factions[f]["broken"] = int(w.turn)
	if d["kind"] == "vassal":
		w.factions[d["b"]]["alliance"] = ""

func free_vassal(f: String, old: String) -> Dictionary:
	## A country that was conquered lives again under its conqueror, on the land he still holds.
	var land: Array = w.regions_of(f).filter(func(id): return str(w.regions[id].get("country", "")) == old)
	if old == f or not w.factions.has(old) or w.factions[old]["alive"] or land.is_empty():
		return _no(Words.pick("Такой страны нет", "There is no such country"))
	land.sort_custom(func(a, b): return [sim.power.worth(a), a] > [sim.power.worth(b), b])
	reborn(old, land[0])
	for id in land:
		_hand(id, old)
	sim.machines.gift(w.add_army(old, land[0], sim.estate.REBELS))
	_bow(f, old)
	mood(f, old, 30.0)
	return _yes(Words.pick("%s снова на карте как наш вассал", "%s is on the map again as our vassal") % w._fname(old))

func reborn(f: String, capital: String) -> void:
	var fd: Dictionary = w.factions[f]
	fd["alive"] = true
	fd["capital"] = capital
	fd["alliance"] = ""
	fd["stock"] = {"supply": 300.0, "manpower": 40.0}
	fd["stability"] = 55.0
	fd["war_support"] = 60.0
	fd["regions0"] = w.size(capital)
	for k in ["capitals_lost", "capitulated", "broken"]:
		fd.erase(k)
	fd["leader"] = sim.power._elect(f)

# ------------------------------------------------------------------ war and peace

func can_claim(f: String, t: String) -> Dictionary:
	if has_claim(f, t):
		return _no(Words.pick("Повод для войны уже есть", "There is a reason for war already"))
	if w.factions[f].has("claim") and w.turn < int(w.factions[f]["claim"]["from"]):
		return _no(Words.pick("Мы уже готовим повод против другой страны", "We are already preparing a reason against another country"))
	if float(w.factions[f]["stock"]["supply"]) < CLAIM_PRICE:
		return _no(Words.pick("Нужно припасов: %d", "Supplies needed: %d") % int(CLAIM_PRICE))
	return _yes("")

func claim(f: String, t: String) -> Dictionary:
	var c := can_claim(f, t)
	if c["ok"]:
		_pay(f, CLAIM_PRICE)
		w.factions[f]["claim"] = {"on": t, "from": int(w.turn) + CLAIM_WEEKS}
		mood(f, t, -10.0)
		return _yes(Words.pick("Историки и юристы готовят повод для войны. Он будет готов через %s.", "Historians and lawyers are preparing a reason for war. It will be ready in %s.") % Words.over(CLAIM_WEEKS))
	return c

func can_declare(f: String, t: String) -> Dictionary:
	if not w.factions.has(t) or t == f or not w.factions[t]["alive"]:
		return _no(Words.pick("Такой страны нет", "There is no such country"))
	if w.at_war(f, t):
		return _no(Words.pick("Война уже идёт", "We are at war already"))
	if overlord(f) != "":
		return _no(Words.pick("Вассал не решает такие дела сам", "A vassal does not decide such things alone"))
	if w.allied(f, t):
		return _no(Words.pick("Нельзя напасть на союзника. Сначала выйдите из союза", "An ally cannot be attacked. Leave the union first"))
	if w.in_truce(f, t):
		return _no(Words.pick("Ещё действует перемирие. До его конца %s", "The truce still holds. It ends in %s") % Words.weeks(int(w.factions[f]["truce"][t]) - int(w.turn)))
	var out := []
	var shock: float = SHOCK[state(f)]
	if not has_claim(f, t):
		out.append(Words.pick("Повода для войны нет: о нас станут думать хуже во всех странах", "There is no reason for war: every country will think worse of us")
			+ (Words.pick(", а люди выйдут на протесты", ", and people will protest") if shock > 0.0 else "") + ".")
	if not deal("calm", f, t).is_empty():
		out.append(Words.pick("Мы нарушим договор о ненападении, и нам год никто не будет доверять.", "We would break the non-aggression treaty, and nobody would trust us for a year."))
	var also: Array = sim.diplomacy.coalition(t, f).filter(func(x): return x != t)
	if not also.is_empty():
		out.append(Words.pick("Вместе с этой страной против нас вступят: %s.", "These will join the war against us: %s.") % ", ".join(also.map(func(x): return w._fname(x))))
	return _yes(" ".join(out))

func declare(f: String, t: String) -> Dictionary:
	var c := can_declare(f, t)
	if not c["ok"]:
		return c
	var just := has_claim(f, t)
	var pact := deal("calm", f, t)
	if not pact.is_empty():
		drop(pact)
		w.factions[f]["broken"] = int(w.turn)
	if not just:
		w.factions[f]["stability"] = maxf(0.0, float(w.factions[f]["stability"]) - float(SHOCK[state(f)]))
	for x in w.factions:
		if x != f and x != t and w.factions[x]["alive"]:
			mood(f, x, (-4.0 if just else -12.0) - (12.0 if feeling(x, t) >= 40.0 else 0.0) + (10.0 if feeling(x, t) <= -40.0 else 0.0))
	mood(f, t, -40.0)
	w.declare_war(f, t, "claims" if just else "")
	for v in vassals(f):
		for e in w.enemies_of(f):
			w.open_war(v, e)
	w.factions[f]["aggression_turn"] = int(w.turn)
	_count_wars()
	return _yes(Words.pick("%s объявляет войну стране %s", "%s declares war on %s") % [w._fname(f), w._fname(t)])

func _count_wars() -> void:
	## Since when every war has been going on, and no trade with an enemy.
	for f in w.factions:
		var now := {}
		for e in w.enemies_of(f):
			now[e] = int(w.factions[f].get("war_t", {}).get(e, w.turn))
			for d in deals_of(f):
				if other(d, f) == e:
					drop(d)
		w.factions[f]["war_t"] = now

func _settle(f: String, t: String, terms: String) -> String:
	## Peace between the two and everybody who fights on their sides.
	if terms == "back":
		for pair in [[f, t], [t, f]]:
			for id in held(pair[0], pair[1]):
				_hand(id, pair[1])
	for a in union_of(f):
		for b in union_of(t):
			if w.at_war(a, b):
				w.make_peace(a, b)
				mood(a, b, 15.0)
	if terms == "they_pay":
		_sign("tribute", f, t, {"until": int(w.turn) + TRIBUTE_WEEKS})
	elif terms == "we_pay":
		_sign("tribute", t, f, {"until": int(w.turn) + TRIBUTE_WEEKS})
	elif terms == "obey":
		for id in held(f, t):         # a vassal rules its own land again
			_hand(id, t)
		_bow(f, t)
	_count_wars()
	var line: String = Words.pick("%s и %s заключили мир. %s", "%s and %s have made peace. %s") % [w._fname(f), w._fname(t),
		{"line": Words.pick("Граница прошла по линии фронта", "The front line has become the border"), "back": Words.pick("Захваченные земли возвращены", "The captured land has been returned"),
			"they_pay": Words.pick("Проигравшая сторона платит дань", "The losing side pays tribute"), "we_pay": Words.pick("Мир куплен данью", "The peace has been bought with tribute"),
			"obey": Words.pick("Проигравшая сторона стала вассалом", "The losing side has become a vassal")}[terms]]
	w.note("treaty", line, {"faction": f, "with": t, "treaty": "peace"})
	return line

# ------------------------------------------------------------------ letters to the player

func _write(f: String, t: String, o: Dictionary) -> void:
	for l in w.power["letters"]:
		if l["from"] == f and l["offer"]["kind"] == o["kind"]:
			return
	w.power["letters"].append({"from": f, "to": t, "offer": o, "until": int(w.turn) + LETTER_WEEKS})

func letters(f: String) -> Array:
	return w.power.get("letters", []).filter(func(l): return l["to"] == f)

func answer(l: Dictionary, yes: bool) -> Dictionary:
	w.power["letters"].erase(l)
	var f: String = l["from"]
	var t: String = l["to"]
	if not yes:
		mood(f, t, -2.0)
		return _yes(Words.pick("%s получает отказ", "%s has been refused") % w._fname(f))
	var no := impossible(f, t, l["offer"])
	return _no(no) if no != "" else _yes(conclude(f, t, l["offer"]))

# ------------------------------------------------------------------ the week

func end_turn() -> void:
	if not on():
		return
	_count_wars()
	for d in w.power["deals"].duplicate():
		if not w.factions[d["a"]]["alive"] or not w.factions[d["b"]]["alive"] or (int(d["until"]) >= 0 and w.turn + 1 >= int(d["until"])):
			drop(d)
	for d in w.power["deals"].duplicate():
		if d["kind"] == "energy" and sim.estate.energy(d["a"]) < 0:
			drop(d)
		else:
			_price(d)
	for k in w.power["rel"].keys():
		var x := move_toward(float(w.power["rel"][k]), 0.0, FADE)
		if x == 0.0:
			w.power["rel"].erase(k)
		else:
			w.power["rel"][k] = x
	w.power["letters"] = w.power["letters"].filter(func(l): return w.turn + 1 < int(l["until"]) and w.factions[l["from"]]["alive"] and w.at_war(l["from"], l["to"]) == (l["offer"]["kind"] == "peace"))
	_reforms()
	_measure()
	var ids: Array = w.factions.keys()
	ids.sort()
	for f in ids:
		if w.factions[f]["alive"] and w.factions[f].get("ai", true) and (w.turn + absi(hash(f))) % AI_EVERY == 0:
			_rule(f)
	_force = {}
	_near = {}

# ------------------------------------------------------------------ the other rulers

func _rule(f: String) -> void:
	var war: bool = not w.enemies_of(f).is_empty()
	if war:
		_seek_peace(f)
	var around: Array = near(f)
	around.sort()
	_seek_trade(f)
	if sim.estate.energy(f) < 0:
		_seek_energy(f)
	if overlord(f) != "":
		_seek_freedom(f)
		return
	if not war:
		if _seek_war(f, around):
			return
		_seek_friends(f, around)

func _seek_trade(f: String) -> void:
	if deals_of(f, "trade").size() >= partners_max(f):
		return
	var best := ""
	var most := 0.0
	for t in w.factions:
		if t == f or not w.factions[t]["alive"] or w.at_war(f, t) or feeling(f, t) < -20.0:
			continue
		var x := minf(float(w.factions[t].get("base_supply", 0.0)), float(w.factions[f].get("base_supply", 0.0))) + 0.2 * feeling(f, t)
		if x > most and weigh(f, t, {"kind": "trade"})["ok"]:
			most = x
			best = t
	if best != "":
		offer(f, best, {"kind": "trade"})

func _seek_energy(f: String) -> void:
	var n: int = mini(3, -sim.estate.energy(f))
	for t in w.factions:
		if t != f and w.factions[t]["alive"] and sim.estate.energy(t) >= n and weigh(f, t, {"kind": "energy", "n": n})["ok"]:
			offer(f, t, {"kind": "energy", "n": n})
			return

func _seek_friends(f: String, around: Array) -> void:
	var foe := threat_to(f)
	if foe != "" and sim.power.mind(f) != "conqueror" and weigh(f, foe, {"kind": "calm"})["ok"]:
		offer(f, foe, {"kind": "calm"})
		return
	if (foe == "" and sim.power.mind(f) != "diplomat") or union_of(f).size() >= UNION_MOST or w.turn - int(w.power["begun"]) < UNION_AFTER or w.rng.randf() >= UNION_CHANCE:
		return
	var best := ""
	var most := 40.0
	for t in w.factions:
		if t == f or not w.factions[t]["alive"] or w.allied(f, t):
			continue
		var x := feeling(f, t) + (15.0 if t in around else 0.0) + (15.0 if foe != "" and threat_to(t) == foe else 0.0)
		if x > most and weigh(f, t, {"kind": "union"})["ok"]:
			most = x
			best = t
	if best != "":
		offer(f, best, {"kind": "union"})

func _wants(f: String, t: String) -> bool:
	## Would the ruler of f like to take land from t at all.
	return not w.allied(f, t) and feeling(f, t) < 10.0 and (claims_land(f, t) or sim.power.gift(f, "war") >= 1.0) and state(f) != "democracy" or (feeling(f, t) < -30.0 and claims_land(f, t))

func target(f: String, around := []) -> String:
	## The neighbour an AI ruler would attack now, "" when nobody.
	if around.is_empty():
		around = near(f)
		around.sort()
	var mine := force(f)
	var best := ""
	var most := 0.0
	for t in around:
		if w.at_war(f, t) or w.allied(f, t) or w.in_truce(f, t) or not deal("calm", f, t).is_empty() or feeling(f, t) > (30.0 if has_claim(f, t) else 10.0):
			continue
		var theirs := 0.0
		for d in sim.diplomacy.coalition(t, f):
			theirs += force(d)
		var edge := mine / maxf(1.0, theirs)
		if edge < WAR_EDGE:
			continue
		var x: float = minf(edge, 4.0) * (1.0 + 0.05 * sqrt(sim.estate.home_income(t))) * (1.5 if has_claim(f, t) else 1.0) * (1.0 - 0.01 * feeling(f, t))
		if x > most:
			most = x
			best = t
	return best

func _seek_war(f: String, around: Array) -> bool:
	var fd: Dictionary = w.factions[f]
	if float(fd["stability"]) < 40.0 or w.turn - int(fd.get("aggression_turn", -9999)) < WAR_REST or w.turn - int(w.power["begun"]) < 6:
		return false
	var chance: float = WAR_CHANCE * sim.power.gift(f, "war") * float(WAR_STATE[state(f)])
	var t := target(f, around)
	if t == "" or w.rng.randf() >= chance * (1.5 if has_claim(f, t) else 1.0):
		return false
	fd["war_support"] = maxf(55.0, float(fd["war_support"]))
	return declare(f, t)["ok"]

func _seek_peace(f: String) -> void:
	## Both sides have to want the end. Whoever holds the other by the throat asks for more.
	for e in w.enemies_of(f):
		if overlord(f) != "" or overlord(e) != "" or w.turn - int(w.factions[f].get("war_t", {}).get(e, w.turn)) < 8:
			continue
		var tries := ["line"]
		if _part(held(f, e), e) > 0.3 or int(w.factions[e].get("capitals_lost", 0)) > 0:
			tries = ["obey", "they_pay", "line"]
		elif not held(e, f).is_empty() and _edge(f, e) > 0.5:
			tries = ["back"]
		elif _edge(f, e) < -1.5:
			tries = ["line", "we_pay"]
		for x in tries:
			var o := {"kind": "peace", "terms": x}
			var mine := weigh(e, f, {"kind": "peace", "terms": {"they_pay": "we_pay", "we_pay": "they_pay"}.get(x, x)}) if x != "obey" else {"ok": true}
			if mine["ok"] and (weigh(f, e, o)["ok"] or not w.factions[e].get("ai", true)):
				offer(f, e, o)
				break

func _seek_freedom(f: String) -> void:
	## A vassal that has grown stronger than its master throws off the yoke.
	var master := overlord(f)
	if _edge(f, master) > 0.3 and feeling(f, master) < 30.0:
		break_deal(f, deal("vassal", f, master))
		w.note("treaty", Words.pick("%s больше не подчиняется стране %s", "%s no longer obeys %s") % [w._fname(f), w._fname(master)], {"faction": f, "with": master, "treaty": "free"})

func wants_war(f: String) -> bool:
	## For the economy of an AI country: it gets ready in advance.
	return sim.power.gift(f, "war") >= 1.0 and target(f) != ""

static func _yes(text: String) -> Dictionary:
	return {"ok": true, "text": text}

static func _no(text: String) -> Dictionary:
	return {"ok": false, "text": text}
