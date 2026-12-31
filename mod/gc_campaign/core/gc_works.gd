extends RefCounted
## Construction in the districts (docs/design/20-buildings.md): what stands there, what is being built, what it costs.
## The only owner of a district's fortifications: programmes, events, errands and the player's builders all come through here.
##   1-3  earthworks: trenches, wire, the second line (gc_battlefield._works). The map of the campaign begins with many of them
##   4-5  strongpoints: machine-gun nests with mines, then bunkers. Only builders make them, and they are lost when the district falls
## What the troops dig for themselves is dug_t (gc_sim.entrench) and never becomes a nest or a bunker.
##
## Saved in the world: region.fort, region.build {kind, step, until, paid, by}. A save of an older version has no `build`: nothing is under way.
## Another kind of building is a new entry of KINDS and its case in level() and _done(); the desk shows whatever KINDS has.

const Words := preload("gc_staff_words.gd")
const EARTH := 3                  # as far as anybody gets with spades
const FORT_MAX := 5
const NESTS := 4                  # what the fourth step puts on the field
const BUNKERS := 3                # ... and the fifth
const KINDS := {
	"fort": [{"supply": 120.0, "weeks": 2}, {"supply": 120.0, "weeks": 2}, {"supply": 120.0, "weeks": 2}, {"supply": 250.0, "weeks": 3}, {"supply": 400.0, "weeks": 4}],
}
const SITE_EVERY := 10            # one site for so many districts of the country
const SITES := 3                  # ... and no more than this at once
const BACK := 0.5                 # what comes back of the price when the work is called off
const AI_KEEPS := 1500.0          # AI countries build only when this much stays in their depots
const AI_STEP := 4                # ... and no bunkers

var w = null
var sim = null

func _init(world, simulation) -> void:
	w = world
	sim = simulation

# ------------------------------------------------------------------ what stands there

func level(region: String, kind := "fort") -> int:
	return int(w.regions[region].get("fort", 0)) if kind == "fort" else sim.estate.level(region, kind)

func strongpoints(region: String) -> int:
	## 0 none, 1 machine-gun nests and mines, 2 bunkers as well.
	return clampi(level(region) - EARTH, 0, FORT_MAX - EARTH)

func set_fort(region: String, n: int) -> void:
	w.regions[region]["fort"] = float(clampi(n, 0, FORT_MAX))

func raise_fort(region: String, n: int, limit := EARTH) -> void:
	## n steps up or down by an event, a programme or an errand. Never above the limit, and what stands above it already stays.
	var now := level(region)
	set_fort(region, now + n if n < 0 else maxi(now, mini(limit, now + n)))

func on_capture(region: String) -> void:
	## Whoever takes a fortress takes its ruins: the earth is still dug, the nests and bunkers are blown up.
	if level(region) > EARTH:
		set_fort(region, EARTH)

# ------------------------------------------------------------------ building

func project(region: String) -> Dictionary:
	return w.regions[region].get("build", {})

func weeks_left(region: String) -> int:
	return maxi(1, int(project(region).get("until", w.turn)) - int(w.turn))

func sites(f: String) -> Array:
	return w.regions_of(f).filter(func(id): return not project(id).is_empty())

func sites_max(f: String) -> int:
	if sim.power.on():
		return sim.estate.crews(f)
	return clampi(w.regions_of(f).size() / SITE_EVERY, 1, SITES)

func next_step(region: String, kind := "fort") -> Dictionary:
	## {step, supply, weeks} of the next step, {} when everything stands.
	if kind != "fort":
		return sim.estate.next_step(region, kind)
	var n := level(region, kind)
	if n >= KINDS[kind].size():
		return {}
	var s: Dictionary = KINDS[kind][n].duplicate()
	s["step"] = n + 1
	return s

func can_build(f: String, region: String, kind := "fort") -> Dictionary:
	if not w.regions.has(region) or w.regions[region]["owner"] != f:
		return _no("Стройте в своём районе", "Build in a district of your own")
	if not project(region).is_empty():
		return _no("Здесь уже идёт стройка", "Something is being built here already")
	var s := next_step(region, kind)
	if s.is_empty():
		return _no("Здесь построено всё, что можно", "Everything that can be built here has been built")
	var no: String = sim.estate.refuses(region, kind) if kind != "fort" else ""
	if no != "":
		return {"ok": false, "text": no}
	var r: Dictionary = w.regions[region]
	if r.has("siege") or w.hostile_power_in(region, f) > 0.0:
		return _no("В районе идут бои", "There is fighting in the district")
	if not r["supplied"]:
		return _no("Район отрезан от снабжения", "The district is cut off from supplies")
	if sites(f).size() >= sites_max(f):
		return _no("Все строители заняты", "All the builders are busy")
	if float(w.factions[f]["stock"]["supply"]) < float(s["supply"]):
		return {"ok": false, "text": Words.pick("Нужно припасов: %d", "Supplies needed: %d") % int(s["supply"])}
	return {"ok": true, "text": ""}

func build(f: String, region: String, kind := "fort") -> Dictionary:
	var c := can_build(f, region, kind)
	if not c["ok"]:
		return c
	var s := next_step(region, kind)
	_pay(f, float(s["supply"]))
	w.regions[region]["build"] = {"kind": kind, "step": s["step"], "until": int(w.turn) + int(s["weeks"]), "paid": s["supply"], "by": f}
	return {"ok": true, "text": Words.pick("Строители приступили к работе. Закончат через %s.", "The builders have started. They will finish in %s.") % Words.weeks(int(s["weeks"]))}

func call_off(f: String, region: String) -> Dictionary:
	var p := project(region)
	if p.is_empty() or p["by"] != f:
		return _no("Здесь ничего не строится", "Nothing is being built here")
	var back := roundf(float(p["paid"]) * BACK)
	_pay(f, -back)
	w.regions[region].erase("build")
	return {"ok": true, "text": Words.pick("Стройка остановлена. На склады вернулось припасов: %d", "The work has been called off. Supplies returned to the depots: %d") % int(back)}

func end_turn() -> void:
	## Before the week is counted on: what is promised for a week stands when that week begins.
	for id in w.regions:
		var p: Dictionary = project(id)
		if p.is_empty():
			continue
		var r: Dictionary = w.regions[id]
		if r.has("siege") or not r["supplied"] or w.hostile_power_in(id, r["owner"]) > 0.0:
			p["until"] = int(p["until"]) + 1       # nobody pours concrete under fire
		elif int(w.turn) + 1 >= int(p["until"]):
			r.erase("build")
			_done(id, p)

func _done(region: String, p: Dictionary) -> void:
	if p["kind"] != "fort":
		sim.estate.built(region, p["kind"])
		if not w.factions[p["by"]].get("ai", true):
			w.note("works", Words.pick("%s: построено «%s»", "%s: %s, finished") % [w.regions[region]["name"], sim.estate.kind_name(p["kind"], level(region, p["kind"]))], {"faction": p["by"], "region": region})
		return
	raise_fort(region, 1, FORT_MAX)
	if not w.factions[p["by"]].get("ai", true):
		w.note("works", Words.pick("%s: построено «%s»", "%s: %s, finished") % [w.regions[region]["name"], step_name(level(region))], {"faction": p["by"], "region": region})

func _pay(f: String, supply: float) -> void:
	var st: Dictionary = w.factions[f]["stock"]
	st["supply"] = float(st["supply"]) - supply

static func _no(ru: String, en: String) -> Dictionary:
	return {"ok": false, "text": Words.pick(ru, en)}

# ------------------------------------------------------------------ the AI countries

func ai_build(f: String) -> void:
	## A country at war strengthens the district where the enemy next door outweighs its troops the most. One site at a time,
	## and never out of the supplies its army lives on.
	if not sim.nation.active(f) or not w.factions[f].get("ai", true) or w.enemies_of(f).is_empty() or not sites(f).is_empty():
		return
	var stock := float(w.factions[f]["stock"]["supply"])
	var best := ""
	var worst := 0.0
	for id in w.regions_of(f):
		if level(id) >= AI_STEP or w.regions[id].get("core", "") != f:
			continue
		var threat: float = w.threat_at(id, f)
		if threat <= 0.0 or stock - float(next_step(id)["supply"]) < AI_KEEPS:
			continue
		var gap: float = threat - w.power_in(id, f)
		if gap > worst and can_build(f, id)["ok"]:
			worst = gap
			best = id
	if best != "":
		build(f, best)

# ------------------------------------------------------------------ words

static func step_name(n: int) -> String:
	return [Words.pick("Укреплений нет", "No fortifications"), Words.pick("Окопы", "Trenches"), Words.pick("Окопы и проволока", "Trenches and wire"),
		Words.pick("Две линии окопов", "Two trench lines"), Words.pick("Пулемётные гнёзда и мины", "Machine-gun nests and mines"), Words.pick("Бункеры", "Bunkers")][clampi(n, 0, FORT_MAX)]

static func step_text(n: int) -> String:
	## What a step puts on the field of a battle.
	return ["", Words.pick("линия окопов", "a trench line"), Words.pick("проволока перед окопами", "wire in front of the trenches"), Words.pick("вторая линия окопов", "a second trench line"),
		Words.pick("пулемётных гнёзд: %d, мины и противотанковые ежи", "machine-gun nests: %d, mines and tank traps") % NESTS, Words.pick("бункеров в окопах: %d", "bunkers in the trenches: %d") % BUNKERS][clampi(n, 0, FORT_MAX)]
