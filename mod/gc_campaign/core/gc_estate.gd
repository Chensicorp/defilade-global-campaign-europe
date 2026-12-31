extends RefCounted
## The household of a country in the game of its own (gc_power.gd): what the regions give, taxes, energy, buildings, captured land and order.
## Buildings are raised by the builders of gc_works (one site in a region at a time); this file knows what each of them costs and does.
##
## Captured land passes three stages:
##   0  under a commandant   the administration of the old owner is gone: a quarter of the income, no recruits, trouble without a garrison
##   1  own administration   the building «Administration» of the new owner stands: more income, some recruits
##   2  own land             CALM quiet weeks later the region becomes a part of the country (region.core), its people are called up like all others
##
## State: region.sites {kind: level}, region.order 0..100, region.calm weeks, region.energy, region.make; factions[f].tax -1..1.
## A region that changes hands loses calm (gc_world.set_owner) and a level of every building (on_capture).

const Words := preload("gc_staff_words.gd")
const Politics := preload("gc_politics.gd")
const Difficulty := preload("gc_difficulty.gd")

const LAND := [{"money": 0.25, "men": 0.0}, {"money": 0.6, "men": 0.5}, {"money": 1.0, "men": 1.0}]
const CALM := 26
const CALM_FROM := 40.0           # order a region needs for the week to count as quiet, and for an administration to be set up
const OFFICE_WEEKS := 8           # an administration in captured land takes longer than at home

## price and weeks of one level, how many levels, whether it takes a slot. "land": the price goes by the size of the region.
const KINDS := {
	"admin": {"price": 200.0, "weeks": 4, "max": 4, "land": true, "free": true},
	"industry": {"price": 0.0, "weeks": 6, "max": 3},      # price: PAYS_BACK weeks of the region's income
	"plant": {"price": 400.0, "weeks": 6, "max": 3},
	"station": {"price": 300.0, "weeks": 6, "max": 3},
	"trade": {"price": 250.0, "weeks": 4, "max": 3},
	"base": {"price": 250.0, "weeks": 4, "max": 3},
	"social": {"price": 200.0, "weeks": 4, "max": 3, "land": true},
}
const PAYS_BACK := 5.0
const INDUSTRY_LEAST := 40.0
const INDUSTRY := 0.2             # income of the region for one level
const STATION := 3                # energy of one level; a level of industry or of a plant uses one
const TRADE := 8.0                # income a week for one level, whatever the region is
const PORT := 1.5
const MAKES := {"tank": 0.5, "ifv": 1.0, "artillery": 1.0}      # machines a week from one level of a plant
const SHORT := 0.5                # what industry and plants give when the energy does not reach
const TIERS := {"rifles": 1, "mg": 1, "at": 1, "recon": 1, "mortar": 2, "ifv": 2, "tank": 3, "artillery": 3}     # level of the base that raises them

const TAX := {-1: {"money": 0.8, "order": 10.0, "stability": 0.3}, 0: {"money": 1.0, "order": 0.0, "stability": 0.0}, 1: {"money": 1.25, "order": -15.0, "stability": -0.3}}
const CALL_UP := {"peace": 1.0, "mobilised": 2.0, "war": 3.0}       # recruits by the footing of the economy
const STATES := {                 # what the system of government changes
	"democracy": {"trade": 1.15, "order": 5.0, "army": 1.0, "captured": 0.0},
	"president": {"trade": 1.0, "order": 0.0, "army": 1.0, "captured": 0.0},
	"junta": {"trade": 0.85, "order": 0.0, "army": 0.8, "captured": -5.0},
}

const ORDER_STEP := 3.0           # how far order moves in a week
const STRIKES := 30.0             # below: strikes, half the income
const REVOLT := 15.0              # below: captured land rises
const REVOLT_CHANCE := 0.1
const REBELS := {"rifles": 3, "mg": 1, "at": 1}

var w = null
var sim = null

func _init(world, simulation) -> void:
	w = world
	sim = simulation

func on() -> bool:
	return not w.power.is_empty()

# ------------------------------------------------------------------ the start

func begin_new() -> void:
	for f in w.factions:
		w.factions[f]["tax"] = 0
		var cap := str(w.factions[f]["capital"])
		var own: Array = home_towns(f)
		for id in w.regions_of(f):
			_stand(id, "admin", 3 if id == cap else (2 if id in own else 1) if w.regions[id]["core"] == f else 1)
		_stand(cap, "base", 3)
		_stand(cap, "industry", 1)
		for i in own.size():
			if own[i] != cap:
				_stand(own[i], "industry", 1)
				if i % 4 == 3:
					_stand(own[i], "base", 2)
		var yards: Array = own.filter(func(id): return level(id, "base") < 2) + own
		for i in int(sim.power.about(f).get("plants", 0)):
			var id: String = yards[i % yards.size()]
			_stand(id, "plant", mini(3, level(id, "plant") + 1))
			w.regions[id]["make"] = ["tank", "ifv", "artillery", "tank"][i % 4]
		# Energy: what the land gives covers what stands at the start, more or less (power.json).
		var need := use(f) + int(sim.power.about(f).get("energy", 0))
		var n := 0
		while need > 0:
			var r: Dictionary = w.regions[own[n % own.size()]]
			r["energy"] = int(r.get("energy", 0)) + 1
			need -= 1
			n += 1
	for id in w.regions:
		w.regions[id]["order"] = roundf(order_goal(id)["sum"])

func home_towns(f: String) -> Array:
	## The capital and the towns that carry the economy, the biggest first.
	var cap := str(w.factions[f]["capital"])
	var out: Array = w.regions_of(f).filter(func(id): return id == cap or (w.regions[id]["core"] == f and w.hub(id) and w.whole(id, "industry") >= 4.0))
	out.sort_custom(func(a, b): return [a == cap, sim.power.worth(a), a] > [b == cap, sim.power.worth(b), b])
	return out

func _stand(id: String, kind: String, n: int) -> void:
	var s: Dictionary = w.regions[id].get_or_add("sites", {})
	if n > 0:
		s[kind] = n
	else:
		s.erase(kind)

# ------------------------------------------------------------------ the land

func level(id: String, kind: String) -> int:
	return int(w.regions[id].get("sites", {}).get(kind, 0))

func stage(id: String) -> int:
	## 0 under a commandant, 1 own administration, 2 own land.
	var r: Dictionary = w.regions[id]
	return 2 if str(r.get("core", "")) == r["owner"] else (1 if level(id, "admin") > 0 else 0)

func calm_left(id: String) -> int:
	return maxi(0, CALM - int(w.regions[id].get("calm", 0)))

func slots(id: String) -> int:
	return mini(level(id, "admin"), 4 if w.size(id) >= 0.9 else (2 if w.hub(id) else 1))

func used(id: String) -> int:
	return w.regions[id].get("sites", {}).keys().filter(func(k): return not KINDS[k].get("free", false)).size()

func order(id: String) -> float:
	return float(w.regions[id].get("order", 50.0))

func order_goal(id: String) -> Dictionary:
	## Where order in the region is heading and why: {sum, why: [[text, points], ...]}.
	var f: String = w.regions[id]["owner"]
	if not w.factions.has(f):
		return {"sum": 50.0, "why": []}
	var fd: Dictionary = w.factions[f]
	var st: Dictionary = STATES[sim.pacts.state(f)]
	var why := [[Words.pick("Положение в стране", "State of the country"), 20.0 + 0.6 * float(fd["stability"])]]
	var add := func(text: String, n: float) -> void:
		if absf(n) >= 0.5:
			why.append([text, n])
	add.call(Words.pick("Социальные учреждения", "Social services"), 10.0 * level(id, "social"))
	add.call(Words.pick("Гарнизон", "Garrison"), 15.0 if not w.armies_in(id, f).is_empty() else 0.0)
	add.call(Words.pick("Налоги", "Taxes"), float(TAX[tax(f)]["order"]))
	add.call(Words.pick("Государственный строй", "System of government"), float(st["order"]))
	if stage(id) < 2:
		add.call(Words.pick("Захваченная земля", "Captured land"), (-25.0 if stage(id) == 0 else -10.0) + float(st["captured"]))
	add.call(Words.pick("Люди устали от войны", "People are tired of the war"), -10.0 if float(fd["war_support"]) < 30.0 and not w.enemies_of(f).is_empty() else 0.0)
	var sum := 0.0
	for x in why:
		sum += float(x[1])
	return {"sum": clampf(sum, 0.0, 100.0), "why": why}

func on_capture(id: String) -> void:
	## Taken by force: the old administration is gone, every other building has lost a level. Called before the owner changes.
	if not on():
		return
	var s: Dictionary = w.regions[id].get("sites", {})
	for k in s.keys():
		_stand(id, k, 0 if k == "admin" else int(s[k]) - 1)
	w.regions[id]["order"] = minf(order(id), 35.0)

func stir(f: String, points: float) -> void:
	## Agents of another country at work.
	if on():
		for id in w.regions_of(f):
			w.regions[id]["order"] = maxf(0.0, order(id) - points)

# ------------------------------------------------------------------ energy

func use(f: String) -> int:
	var n := 0
	for id in w.regions_of(f):
		n += level(id, "industry") + level(id, "plant") - STATION * level(id, "station")
	return n

func natural(f: String) -> int:
	var n := 0
	for id in w.regions_of(f):
		n += int(w.regions[id].get("energy", 0))
	return n

func energy(f: String) -> int:
	## What is left over, less than nothing: short.
	return natural(f) - use(f) + int(sim.pacts.energy_bought(f))

func powered(f: String) -> float:
	return 1.0 if energy(f) >= 0 else SHORT

# ------------------------------------------------------------------ income

func tax(f: String) -> int:
	return clampi(int(w.factions[f].get("tax", 0)), -1, 1)

func set_tax(f: String, n: int) -> void:
	w.factions[f]["tax"] = clampi(n, -1, 1)

func yields(id: String) -> Dictionary:
	## What one region gives in a week before the country's own multipliers: {money, trade, men, k = how much of its strength works}.
	var r: Dictionary = w.regions[id]
	var f: String = r["owner"]
	var k := 1.0 if r["supplied"] else float(sim.nation.CUT_OFF_YIELD)
	if order(id) < STRIKES or int(r.get("unrest", 0)) > 0:
		k *= 0.5
	var land: Dictionary = LAND[stage(id)]
	var built := 1.0 + INDUSTRY * level(id, "industry") * powered(f)
	return {"money": float(r.get("base_supply", 0.0)) * built * k * float(land["money"]) * sim.nation.infra_mult(r),
		"trade": TRADE * level(id, "trade") * k * (PORT if str(r.get("port", "")) != "" else 1.0),
		"men": float(r.get("base_manpower", 0.0)) * k * float(land["men"]) * (1.0 + 0.1 * level(id, "social")), "k": k}

func books(f: String) -> Dictionary:
	## The country's week, line by line. The turn, the windows and the AI all read it here.
	var fd: Dictionary = w.factions[f]
	var land := 0.0
	var hubs := 0.0
	var men := 0.0
	for id in w.regions_of(f):
		var y := yields(id)
		land += y["money"]
		hubs += y["trade"]
		men += y["men"]
	var st: Dictionary = STATES[sim.pacts.state(f)]
	var k: float = sim.nation.stability_mult(f) * sim.nation.debt_mult(f) * Difficulty.income(w, f)
	var regions: float = land * k * float(TAX[tax(f)]["money"]) * sim.nation.posture_mult(f) * Politics.mult(fd, "works")
	var trade: float = (hubs + sim.pacts.trade(f)) * k * float(st["trade"]) * sim.power.gift(f, "trade")
	var out := {"regions": regions, "trade": trade, "energy": sim.pacts.energy_money(f), "tribute": 0.0}
	for x in sim.pacts.tributes(f):
		out["tribute"] += float(x[1])
	out["in"] = regions + trade + maxf(0.0, out["energy"]) + maxf(0.0, out["tribute"])
	out["out"] = maxf(0.0, -out["energy"]) + maxf(0.0, -out["tribute"])
	out["men"] = men * float(CALL_UP[str(fd["posture"])]) * Politics.mult(fd, "men") * Difficulty.income(w, f)
	return out

func income(f: String) -> Dictionary:
	var b := books(f)
	return {"supply": float(b["in"]) - float(b["out"]), "manpower": b["men"]}

func home_income(f: String) -> float:
	## Of its own land only: tribute, trade and the weight of a country in a deal go by this.
	var s := 0.0
	for id in w.regions_of(f):
		s += float(yields(id)["money"])
	return s

func army_mult(f: String) -> float:
	return float(STATES[sim.pacts.state(f)]["army"])

func machines(f: String) -> Dictionary:
	## What the plants make in a week.
	var out := {"tank": 0.0, "ifv": 0.0, "artillery": 0.0}
	for id in w.regions_of(f):
		var n := level(id, "plant")
		if n > 0 and stage(id) > 0 and w.regions[id]["supplied"] and int(w.regions[id].get("works_stop", 0)) <= w.turn:
			var what := making(id)
			out[what] += n * float(MAKES[what]) * powered(f) * (0.5 if order(id) < STRIKES else 1.0)
	return out

func making(id: String) -> String:
	return str(w.regions[id].get("make", "tank"))

func set_making(f: String, id: String, what: String) -> bool:
	if w.regions[id]["owner"] != f or not MAKES.has(what):
		return false
	w.regions[id]["make"] = what
	return true

# ------------------------------------------------------------------ recruits

func musters(id: String, units := {}) -> bool:
	## New units are raised only at a military base of the right level. Outside this mode everywhere.
	if not on():
		return true
	var n := level(id, "base")
	return n > 0 and stage(id) > 0 and units.keys().all(func(k): return n >= int(TIERS.get(k, 1)))

# ------------------------------------------------------------------ building (for gc_works)

func crews(f: String) -> int:
	## Every region builds one thing at a time.
	return w.regions_of(f).size()

func next_step(id: String, kind: String) -> Dictionary:
	## {step, supply, weeks} or {} when the last level stands.
	var n := level(id, kind)
	var d: Dictionary = KINDS[kind]
	if n >= int(d["max"]):
		return {}
	var price := float(d["price"])
	if kind == "industry":
		price = maxf(INDUSTRY_LEAST, PAYS_BACK * float(w.regions[id].get("base_supply", 0.0)))
	elif d.get("land", false):
		price *= clampf(w.size(id), 0.15, 1.0)
	var office: bool = kind == "admin" and stage(id) == 0
	return {"step": n + 1, "supply": roundf(price * (n + 1) * sim.power.gift(w.regions[id]["owner"], "build")), "weeks": OFFICE_WEEKS if office else int(d["weeks"])}

func refuses(id: String, kind: String) -> String:
	## "" or why this cannot be built here. What holds for every building site is in gc_works.can_build.
	if kind == "admin":
		return Words.pick("Сначала наведите порядок: сейчас %d из 100, нужно %d", "Restore order first: it is %d of 100 now, %d is needed") % [roundi(order(id)), int(CALM_FROM)] if stage(id) == 0 and order(id) < CALM_FROM else ""
	if stage(id) == 0:
		return Words.pick("Сначала создайте здесь свою администрацию", "Set up an administration of your own here first")
	if level(id, kind) == 0 and used(id) >= slots(id):
		return Words.pick("Нет свободного места. Каждый уровень администрации открывает одно место для стройки", "There is no free plot. Every level of the administration opens one") if level(id, "admin") < int(KINDS["admin"]["max"]) and slots(id) == level(id, "admin") \
			else Words.pick("Все места для построек заняты", "All the building plots are taken")
	return ""

func built(id: String, kind: String) -> void:
	_stand(id, kind, mini(int(KINDS[kind]["max"]), level(id, kind) + 1))
	if kind == "admin":
		w.regions[id]["order"] = maxf(order(id), 45.0)

# ------------------------------------------------------------------ the week

func end_turn() -> void:
	var ids: Array = w.regions.keys()
	ids.sort()
	for id in ids:
		var r: Dictionary = w.regions[id]
		var f: String = r["owner"]
		if not w.factions.has(f):
			continue
		var to: float = order_goal(id)["sum"]
		r["order"] = clampf(move_toward(order(id), to, ORDER_STEP), 0.0, 100.0)
		if stage(id) == 1 and order(id) >= CALM_FROM:
			r["calm"] = int(r.get("calm", 0)) + 1
			if calm_left(id) <= 0:
				_own(id, f)
		if stage(id) < 2 and order(id) < REVOLT and w.armies_in(id, f).is_empty() and w.rng.randf() < REVOLT_CHANCE:
			_revolt(id)
	for f in w.factions:
		if w.factions[f]["alive"]:
			w.factions[f]["stability"] = clampf(float(w.factions[f]["stability"]) + float(TAX[tax(f)]["stability"]), 0.0, 100.0)

func _own(id: String, f: String) -> void:
	var r: Dictionary = w.regions[id]
	r["core"] = f
	r.erase("calm")
	w.factions[f]["regions0"] = float(w.factions[f].get("regions0", 0.0)) + w.size(id)
	w.note("own_land", Words.pick("%s стала частью страны: люди служат в армии, область даёт полный доход", "%s has become part of the country: its people serve in the army, and it gives its full income") % r["name"], {"faction": f, "region": id})

func _revolt(id: String) -> void:
	## Nobody guards it: the region goes back to its old country, which may come back to life with it.
	var r: Dictionary = w.regions[id]
	var was: String = r["owner"]
	var old: String = str(r["core"])
	if not w.factions.has(old) or old == was:
		return
	w.set_owner(id, old)
	r["order"] = 60.0
	_stand(id, "admin", 1)
	if not w.factions[old]["alive"]:
		sim.pacts.reborn(old, id)
	sim.machines.gift(w.add_army(old, id, REBELS))
	if not w.at_war(old, was):
		w.open_war(old, was)
	w.note("revolt", Words.pick("%s: восстание. Город и дороги заняли сторонники страны %s", "%s: an uprising. Supporters of %s have taken the city and the roads") % [r["name"], w._fname(old)], {"faction": was, "region": id})

# ------------------------------------------------------------------ the AI countries

static func kind_name(kind: String, n := 1) -> String:
	## A building on the map; the administration and the base have a name for every level.
	match kind:
		"admin":
			return [Words.pick("Комендатура", "Commandant's office"), Words.pick("Администрация", "Administration"), Words.pick("Областная администрация", "Regional administration"),
				Words.pick("Областное правительство", "Regional government"), Words.pick("Столичное управление", "Metropolitan government")][clampi(n, 0, 4)]
		"base":
			return [Words.pick("Военная база", "Military base"), Words.pick("Учебная база", "Training base"), Words.pick("Мотострелковая база", "Mechanised base"), Words.pick("Танковая база", "Armoured base")][clampi(n, 0, 3)]
	return {"industry": Words.pick("Промышленная зона", "Industrial zone"), "plant": Words.pick("Военный завод", "Arms factory"), "station": Words.pick("Электростанция", "Power station"),
		"trade": Words.pick("Торговый узел", "Trade hub"), "social": Words.pick("Больницы и школы", "Hospitals and schools"), "fort": Words.pick("Укрепления", "Fortifications")}.get(kind, kind)

static func kind_text(kind: String) -> String:
	return {"admin": Words.pick("Каждый уровень открывает одно место для стройки. На захваченной земле заменяет комендатуру: область даёт 60% дохода вместо 25% и половину призывников.",
			"Every level opens one plot for construction. On captured land it replaces the commandant: the region gives 60% of its income instead of 25%, and half its recruits."),
		"industry": Words.pick("Доход области больше на 20%. Расходует 1 энергию.", "The income of the region grows by 20%. Uses 1 energy."),
		"plant": Words.pick("Делает танк за две недели, либо БМП или орудие за неделю. Расходует 1 энергию.", "Makes a tank in two weeks, or an IFV or a gun in one. Uses 1 energy."),
		"station": Words.pick("Даёт 3 энергии. Без энергии заводы работают вполсилы.", "Gives 3 energy. Without energy the factories work at half strength."),
		"trade": Words.pick("Приносит 8 в неделю, в порту 12, и позволяет заключить ещё один торговый договор.", "Brings in 8 a week, 12 in a port, and allows one more trade treaty."),
		"base": Words.pick("Здесь набирают новые части. Первый уровень: пехота. Второй: БМП и миномёты. Третий: танки и артиллерия.", "New units are raised here. Level one: infantry. Level two: IFVs and mortars. Level three: tanks and artillery."),
		"social": Words.pick("Порядок выше на 10, призывников больше на 10%.", "Order is higher by 10, recruits by 10%.")}.get(kind, "")

static func stage_name(n: int) -> String:
	return [Words.pick("Под управлением коменданта", "Under a commandant"), Words.pick("Местная администрация", "Local administration"), Words.pick("Своя земля", "Own land")][clampi(n, 0, 2)]

static func tax_name(n: int) -> String:
	return {-1: Words.pick("Низкие", "Low"), 0: Words.pick("Обычные", "Normal"), 1: Words.pick("Высокие", "High")}[n]

const AI_KEEP_WEEKS := 3.0        # an AI country keeps the pay of its army for so long

func ai(f: String) -> void:
	## One building site a week, the most useful first. Rulers have their own taste.
	if not on() or not w.factions[f].get("ai", true):
		return
	var war: bool = not w.enemies_of(f).is_empty()
	var fd: Dictionary = w.factions[f]
	set_tax(f, -1 if float(fd["stability"]) < 40.0 and not war else (1 if war and float(fd["stability"]) > 60.0 else 0))
	if sim.works.sites(f).size() >= crews(f):
		return
	var purse: float = float(fd["stock"]["supply"]) - AI_KEEP_WEEKS * sim.upkeep(f)
	if purse <= 0.0:
		return
	var m: String = sim.power.mind(f)
	var short := energy(f) < 1          # nothing to spare: a station first, then what uses it
	var bases: int = w.regions_of(f).filter(func(id): return level(id, "base") > 0).size()
	var best := []
	for id in w.regions_of(f):
		if not sim.works.project(id).is_empty():
			continue
		for kind in KINDS:
			var s := next_step(id, kind)
			if s.is_empty() or float(s["supply"]) > purse:
				continue
			var x := _worth(f, id, kind, m, short, bases, war) / maxf(1.0, float(s["supply"]))
			if x > 0.0 and (best.is_empty() or x > float(best[0])) and sim.works.can_build(f, id, kind)["ok"]:
				best = [x, id, kind]
	if not best.is_empty():
		sim.works.build(f, best[1], best[2])
		if best[2] == "plant" and level(best[1], "plant") == 0:
			w.regions[best[1]]["make"] = ["tank", "ifv", "artillery"][absi(hash(best[1])) % 3]

func _worth(f: String, id: String, kind: String, m: String, short: bool, bases: int, war: bool) -> float:
	## What a level is worth to the ruler, in money of a year.
	var y := float(w.regions[id].get("base_supply", 0.0))
	var builder := 1.5 if m == "industrialist" else 1.0
	match kind:
		"admin":
			if stage(id) == 0:
				return 60.0 * y + 100.0
			return 60.0 if used(id) >= slots(id) and slots(id) == level(id, "admin") and y > 3.0 else 0.0
		"industry":
			return 0.0 if short else 52.0 * y * INDUSTRY * builder
		"station":
			return 600.0 * builder if short else 0.0
		"plant":
			return 0.0 if short else (500.0 if war or m in ["conqueror", "general"] else 150.0) * builder
		"trade":
			return 52.0 * TRADE * (1.3 if m == "trader" else 0.8)
		"base":
			return 700.0 / (1.0 + bases * 3) if y > 0.0 else 0.0
		"social":
			return maxf(0.0, 45.0 - order_goal(id)["sum"]) * 15.0
	return 0.0
