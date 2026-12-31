extends RefCounted
## Facade of the strategic core: builds the world from data, runs turns with AI factions,
## hands chosen battles to the tactical layer and takes their results back.

const Tx := preload("gc_text.gd")
const Lang := preload("gc_lang.gd")
const World := preload("gc_world.gd")
const Sim := preload("gc_sim.gd")
const AI := preload("gc_ai.gd")
const Bridge := preload("gc_bridge.gd")
const Nation := preload("gc_nation.gd")
const Difficulty := preload("gc_difficulty.gd")
const Saves := preload("gc_saves.gd")

var world = null
var sim = null
var ai = null
var bridge = null
var player := ""                # human faction id; "" = all factions are AI
var slot := ""                  # the folder this campaign is saved in (gc_saves.gd); "" = not saved yet
var every_skirmish := false     # also the small and one-sided clashes go to Defilade (gc_showdown.worth_fighting)
var tactical_battles := false   # send the player's battles to Defilade instead of auto-resolving

## Campaign flow as an explicit state machine (enum + guarded transitions):
##   ORDERS  --step()-->  ORDERS (turn done) | BATTLES (player battles wait for the tactical layer) | OVER
##   BATTLES --submit_result()/auto_resolve_pending()-->  BATTLES (more left) | ORDERS | OVER
##   OVER    terminal; new_game()/load_game() start again.
## Calls that are not allowed in the current phase do nothing and return false/{}.
enum Phase { ORDERS, BATTLES, OVER }
signal phase_changed(from: int, to: int)
var phase: int = Phase.ORDERS

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and sim != null:
		sim.release()

func phase_name() -> String:
	return Phase.keys()[phase]

func _sync_phase() -> void:
	## The phase follows from the world: a winner ends it, waiting battles hold the turn open.
	var next: int = Phase.ORDERS
	if world.winner != "":
		next = Phase.OVER
	elif not world.pending_battles.is_empty():
		next = Phase.BATTLES
	if next != phase:
		var from := phase
		phase = next
		phase_changed.emit(from, next)

func new_game(data_dir: String, scenario_file: String, world_seed: int, player_faction := "", regions_file := "", book := "") -> void:
	## book: "europe" = the campaign of the common staff (gc_europe), "power" = the game of its own (gc_power, with its scenario), "" = what the country has.
	## scenario_file and regions_file are relative to data_dir; regions default to the scenario's folder.
	world = World.new()
	var units = World.read_json(data_dir.path_join("units.json"))
	if regions_file == "":
		regions_file = scenario_file.get_base_dir().path_join("regions.json") if scenario_file.get_base_dir() != "" else "regions.json"
	var regions = World.read_json(data_dir.path_join(regions_file))
	var scenario = read_scenario(data_dir, scenario_file)
	world.setup(units, regions, scenario, world_seed)
	world.difficulty = Difficulty.chosen
	merge_country_info(data_dir.path_join(scenario_file.get_base_dir()))
	world.events_dir = str(scenario.get("events_dir", ""))
	_wire(player_faction)
	sim.events.apply_setup()
	if book == "europe":
		sim.europe.begin_new(player)
	elif book == Sim.Power.BOOK:
		sim.power.begin_new()
	sim.outcome.begin(player)

func new_power(data_dir: String, world_seed: int, who: String, ruler := 0, goal := "full") -> void:
	## The game of its own for any country: its ruler is one of gc_power.candidates(who, ..., world_seed).
	new_game(data_dir, "world2026/" + Sim.Power.SCENARIO, world_seed, who, "", Sim.Power.BOOK)
	sim.power.choose(who, ruler, world_seed, goal)

static func read_scenario(data_dir: String, scenario_file: String) -> Dictionary:
	## A scenario may build on another: {"base": "scenario.json", ...overrides}, base relative to its folder.
	var sc = World.read_json(data_dir.path_join(scenario_file))
	if not (sc is Dictionary):
		return {}
	if sc.has("base"):
		var base := read_scenario(data_dir, scenario_file.get_base_dir().path_join(str(sc["base"])))
		for k in sc:
			if k != "base":
				base[k] = sc[k]
		return base
	return sc

func merge_country_info(dir: String) -> int:
	## Country data (leaders, economy, politics, commanders) from world2026.json in the scenario folder,
	## when present. A newer file drops in without code changes: unknown fields are kept in factions[id].info.
	var path := dir.path_join("world2026.json")
	if not FileAccess.file_exists(path):
		return 0
	var data = World.read_json(path)
	if not (data is Dictionary):
		return 0
	if not data.has("countries"):
		data = {"countries": data}
	var n: int = Nation.new(world).load_data(data)
	# Wars listed in the data between countries on the map (e.g. Israel and Hamas/Palestine).
	for war in data.get("wars", []):
		var sides: Array = war.get("sides", [])
		if sides.size() == 2:
			for a in sides[0]:
				for b in sides[1]:
					if world.factions.has(a) and world.factions.has(b):
						world.open_war(a, b)
	world.data_dir = dir
	return n

func photo_path(file) -> String:
	## Portrait path for a leader or general, or "" when there is none yet (photos/ arrives later).
	if file == null or str(file) == "" or world.data_dir == "":
		return ""
	var p: String = world.data_dir.path_join(str(file) if str(file).contains("/") else "photos/" + str(file))
	return p if FileAccess.file_exists(p) else ""

func build_infra(f: String, region: String) -> Dictionary:
	return sim.nation.build_infra(f, region)

func build(f: String, region: String, kind := "fort") -> Dictionary:
	return sim.works.build(f, region, kind)

func set_posture(f: String, p: String) -> bool:
	return sim.nation.set_posture(f, p)

func load_game(path: String, player_faction := "", data_root := "") -> bool:
	## data_root: the data folder of the mod as it is installed now; the save remembers the one it was made with.
	world = World.new()
	if not world.load_json(path):
		return false
	if data_root != "" and world.data_dir != "":
		world.data_dir = data_root.path_join(str(world.data_dir).get_file())
	if player_faction == "auto":
		player_faction = Saves.player_of(world.factions)
	_wire(player_faction)
	sim.europe.begin()
	sim.outcome.begin(player)
	# A battle that waits in a save of 1.1.0 was drawn up for the old field: no place, no time to dig in. In one of 1.2 a man stood for ten
	# ("battle"), and whom the player picked was counted in those squads.
	var old: Array = world.pending_battles.filter(func(b): return b.has("order") and (b["order"].has("battle") or (b["order"].get("type", "") != "ambush" and not b["order"].has("site"))))
	for b in old:
		if b["order"].has("battle"):
			b.erase("pick")
	if not old.is_empty():
		relabel()
	return true

func localise() -> void:
	## Russian names (names_ru.json next to the scenario) where the data has none, then the interface language.
	var path: String = str(world.data_dir).path_join("names_ru.json")
	if world.data_dir != "" and FileAccess.file_exists(path):
		var d = World.read_json(path)
		if d is Dictionary:
			for group in [["regions", world.regions], ["factions", world.factions]]:
				var names: Dictionary = d.get(group[0], {})
				for id in names:
					if group[1].has(id) and str(group[1][id].get("name_ru", "")) in ["", "<null>"]:
						group[1][id]["name_ru"] = names[id]
	Lang.folder = str(world.data_dir).path_join("lang") if world.data_dir != "" else ""
	for f in world.factions:     # invented generals of older saves
		for g in world.factions[f].get("generals", []):
			if g.get("fictional", false) and str(g.get("name_ru", "")) == "":
				g["name"] = str(g["name"]).trim_prefix("Gen. ")
				g["name_ru"] = Sim.Nation.FICTIONAL.get(g["name"], g["name"])
	for f in world.factions:     # movements of older saves, which knew one name
		var fd: Dictionary = world.factions[f]
		if str(fd.get("movement", "")) != "" and str(fd.get("name_ru", "")) != "" and str(fd.get("name_en", fd["name_ru"])) == str(fd["name_ru"]):
			Lang.names(fd, str(fd["name_ru"]))
	world.apply_lang(Tx.lang)

func _wire(player_faction: String) -> void:
	player = player_faction
	localise()
	if sim != null:
		sim.release()
	sim = Sim.new(world)
	ai = AI.new(world, sim)
	bridge = Bridge.new(world)
	sim.tactical = Callable(self, "_is_tactical")
	if player != "" and world.factions.has(player):
		world.factions[player]["ai"] = false
	phase = Phase.ORDERS
	_sync_phase()

const BATTLES := 2               # the most battles a week the player is asked to lead
var _main := {}                  # {turn, regions}

func _main_battles() -> Array:
	## The regions where the week is decided: our operations and key points first, then the biggest clashes.
	if int(_main.get("turn", -1)) == world.turn:
		return _main["regions"]
	var out := []
	for id in sim.contested_regions():
		var ours: float = world.power_in(id, player)
		var theirs: float = world.hostile_power_in(id, player)
		if ours <= 0.0 or theirs <= 0.0:
			continue
		var worth := minf(ours, theirs) * (1.5 if world.hub(id) else 1.0)
		if not sim.offensives.op_on(player, id).is_empty():
			worth *= 2.0
		if str(world.factions[player]["capital"]) == id:
			worth *= 3.0
		out.append([worth, id])
	out.sort_custom(func(x, y): return x[0] > y[0] if x[0] != y[0] else x[1] < y[1])
	_main = {"turn": world.turn, "regions": out.slice(0, BATTLES).map(func(x): return x[1])}
	return _main["regions"]

func _is_tactical(b: Dictionary) -> bool:
	if not tactical_battles or player == "":
		return false
	if b["attacker"] != player and b["defender"] != player:
		return false
	if b.has("sortie"):
		bridge.sortie_order(b)
		return true
	var must: bool = every_skirmish or sim.europe.leads(b)
	if not must and not sim.showdown.worth_fighting(b, player):
		return false     # a skirmish: the commanders on the spot settle it
	if not must and not b.get("local", false) and not b.has("guard") and not b["region"] in _main_battles():
		return false     # the front is long: the player leads the battles that decide the week
	_draw_up(b)
	if not every_skirmish and not bridge.is_battle(b):
		for k in ["order", "player", "sector"]:
			b.erase(k)
		return false     # a handful of them, also of a blow: nothing to lead
	sim.showdown.dress(b, player)
	return true

func step(player_orders := []) -> Dictionary:
	## One turn: AI orders for every AI faction plus the player's orders. Only in ORDERS.
	if phase != Phase.ORDERS:
		return {}
	var orders := []
	var ids: Array = world.factions.keys()
	ids.sort()
	for f in ids:
		if world.factions[f]["alive"] and world.factions[f].get("ai", true):
			orders.append_array(ai.orders_for(f))
	orders.append_array(player_orders)
	var out = sim.run_turn(orders)
	_sync_phase()
	if phase != Phase.BATTLES:
		sim.outcome.check(player)
	return out

func advisor_orders() -> Array:
	## What the AI would do for the player's faction (the "auto orders" button and automated runs).
	if player == "" or not world.factions.has(player):
		return []
	return ai.orders_for(player)

func queue() -> Array:
	## What the player has ordered for the end of the week besides the armies' own orders (gc_command.gd): recruits. Saved with the world.
	return world.factions[player].get_or_add("queue", []) if world.factions.has(player) else []

func advise() -> void:
	## The staff gives orders to the armies that have none; those of the player stay as they are.
	if phase == Phase.ORDERS and player != "" and world.factions.has(player):
		var q := queue()
		for o in sim.command.advise(advisor_orders()):
			if not q.any(func(x): return x["kind"] == o["kind"] and x.get("region", "") == o.get("region", "")):
				q.append(o)

func recruit_package(region: String) -> Dictionary:
	## One doctrine package of the player's faction, for the recruit button.
	return ai.DOCTRINE.get(player, ai.DEFAULT).duplicate()

func can_queue_recruits(region: String) -> Dictionary:
	## One more package for the end of the week, after those already ordered. The week's income comes before the recruits.
	if not world.regions.has(region) or world.regions[region]["owner"] != player:
		return {"ok": false, "text": Tx.t("Select your region")}
	if not world.regions[region]["supplied"]:
		return {"ok": false, "text": Tx.pick("Район отрезан от столицы, новобранцам туда не добраться", "The district is cut off from the capital, recruits cannot reach it")}
	var all: Dictionary = recruit_package(region)
	for o in queue():
		if o["kind"] == "recruit":
			for k in o["units"]:
				all[k] = int(all.get(k, 0)) + int(o["units"][k])
	var bill: Dictionary = sim.price_of(player, all)
	var stock: Dictionary = world.factions[player]["stock"]
	if float(bill["supply"]) > float(stock["supply"]) + maxf(0.0, sim.week_balance(player)):
		return {"ok": false, "text": Tx.pick("Не хватит припасов на складах", "The depots are short of supplies for this")}
	if float(bill["manpower"]) > float(stock["manpower"]) + float(sim.week_income(player)["manpower"]):
		return {"ok": false, "text": Tx.pick("Не хватит людей в запасе", "The reserve is short of men for this")}
	return {"ok": true, "text": ""}

func pending_orders() -> Array:
	var out := []
	for b in world.pending_battles:
		out.append(b["order"])
	return out

func auto_resolve_pending() -> void:
	## The player declined to fight: resolve every waiting battle automatically. Only in BATTLES.
	if phase != Phase.BATTLES:
		return
	for b in world.pending_battles.duplicate():
		if b.has("sortie"):
			sim.sortie.by_commander(b)
		else:
			sim.resolve_auto(b)
			sim.apply_battle(b)
			sim.giant.fought(b)
		_close_battle(b)

func _close_battle(b: Dictionary) -> void:
	## A battle has its result. The last one ends the turn; a sortie the player ordered was fought between turns and does not.
	world.pending_battles.erase(b)
	sim.disband_guard(b)
	if world.pending_battles.is_empty() and (not b.has("sortie") or b.get("week", false)):
		sim.finish_turn()
		sim.outcome.check(player)
	_sync_phase()

func start_sortie(kind: String, region: String, op_id := "") -> Dictionary:
	## A raid or an ambush (gc_sortie.gd): waits as a battle for Defilade, then the turn goes on. Only in ORDERS.
	if phase != Phase.ORDERS or player == "":
		return {"ok": false, "text": ""}
	var chk: Dictionary = sim.sortie.can(player, kind, region)
	if chk["ok"]:
		var b: Dictionary = sim.sortie.battle(player, kind, region, op_id)
		bridge.sortie_order(b)
		world.pending_battles.append(b)
		_sync_phase()
	return chk

func _draw_up(b: Dictionary) -> void:
	## The bridge draws up both sides; how many of ours find room follows from the staff's estimate of the map (gc_showdown.odds).
	b["chance"] = sim.showdown.odds(b, player)
	bridge.battle_order(b, player)

func order_delay(region: String) -> void:
	## The waiting defence becomes a fighting withdrawal: hold them up, then bring the troops out.
	for b in world.pending_battles:
		if b["region"] == region and not b.has("sortie") and b["defender"] == player:
			b["delay"] = true
			_draw_up(b)
			sim.showdown.dress(b, player)

func relabel() -> void:
	## The interface speaks another language: names on the map and the orders of the waiting battles.
	world.apply_lang(Tx.lang)
	for b in world.pending_battles:
		if b.has("sortie"):
			bridge.sortie_order(b)
		else:
			_draw_up(b)
			sim.showdown.dress(b, player)

func set_force(region: String, pick) -> Dictionary:
	## The player says who goes to a waiting battle: {rifles: squads ..., tank: machines ...}, null: as the staff advises. Returns who really goes (gc_battle_state.force).
	for b in world.pending_battles:
		if b["region"] == region and not b.has("sortie"):
			b["pick"] = pick
			_draw_up(b)
			sim.showdown.dress(b, player)
			return b["order"]["force"]["player"]
	return {}

func settle(region: String, how: String) -> void:
	## One waiting battle without Defilade: "commander" (automatic) or "withdraw".
	if phase != Phase.BATTLES:
		return
	for b in world.pending_battles.duplicate():
		if b["region"] == region:
			if b.has("sortie"):
				if how == "withdraw":
					sim.sortie.call_off(b)
				else:
					sim.sortie.by_commander(b)
			elif how == "withdraw" and b.get("local", false) and b["attacker"] == player:
				b["status"] = "withdrawn"      # the staff only proposed it: the brigade has not left its trenches
			else:
				if how == "withdraw":
					sim.showdown.withdraw(b, player)
				else:
					sim.resolve_auto(b)
				sim.apply_battle(b)
				sim.giant.fought(b, how == "withdraw")
			_close_battle(b)
			return

func submit_result(region: String, result: Dictionary) -> bool:
	## A tactical BattleResult for the pending battle in `region`. Finishes the turn after the last one.
	if phase != Phase.BATTLES:
		return false
	for b in world.pending_battles:
		if b["region"] == region:
			if not b.has("sortie"):
				b["odds"] = sim.showdown.said(b, player)      # what the staff said before the battle: whoever was called up during it is not in that
			bridge.apply_result(b, result)
			var att: bool = b["attacker"] == player
			var before := [sim.showdown.count(b["attackers"] if att else b["defenders"]), sim.showdown.count(b["defenders"] if att else b["attackers"])]
			if b.has("sortie"):
				sim.showdown.after_sortie(b, sim.sortie.apply(b))
			else:
				sim.showdown.judge(b, player)
				sim.apply_battle(b)
				sim.showdown.after(b)
				sim.giant.fought(b)
			sim.showdown.bill(b, player, before)
			if player == sim.staff.F:
				sim.staff.on_battle(sim.showdown.last)
			sim.outcome.fought(player, str(sim.showdown.last.get("grade", "")))
			sim.europe.fought(b, str(sim.showdown.last.get("grade", "")))
			_close_battle(b)
			return true
	return false

func summary() -> Dictionary:
	var out := {"phase": phase_name(), "turn": world.turn, "month": world.month, "year": world.year, "season": world.season(), "winner": world.winner, "factions": {}}
	for f in world.factions:
		var power := 0.0
		for a in world.armies_of(f):
			power += world.army_power(a)
		out["factions"][f] = {"regions": world.regions_of(f).size(), "armies": world.armies_of(f).size(),
			"power": snappedf(power, 0.1), "vp_share": snappedf(sim.vp_share(f), 0.01),
			"stock": world.factions[f]["stock"], "alive": world.factions[f]["alive"], "capital": world.factions[f]["capital"]}
	return out
