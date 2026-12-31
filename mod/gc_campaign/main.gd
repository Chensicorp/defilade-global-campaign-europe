extends Node
## Global Campaign: Europe. DefiladeSE mod entry.
## Runs the strategic core (core/*.gd) inside Defilade, draws the map over the main menu,
## sends the player's battles to the game as generated missions and takes their results back.
##
## Files in user://gc_campaign/:
##   saves/         the campaigns of the player, a folder each (core/gc_saves.gd); saves_test/ in our own runs (GC_TEST), which never touch his
##   status.json    what the mod is doing now (phase, summary, last battle), for tools and tests
##   auto.json      automation of our test runs, read only with GC_TEST in the environment: {"open": true, "turns": n, "fight": true, "shots": false, "speed": 1, "officers": true}
##   journal/*.txt  one text file for every session (core/gc_journal.gd), the last 30 stay
##   crash/*.txt    after a session that broke off: one file for the player to send (core/gc_crash.gd), the last 5 stay
##   packs/*.zip    generated missions, mounted with api.mount_pack()
##   strikes/*.reel clips of the strikes filmed on this computer (ui/gc_film.gd)

var MOD_DIR := "user://mods/gc_campaign/"   # the real folder comes from DefiladeSE in _mod_init
const OUT := "user://gc_campaign"
const OLD_SAVE := OUT + "/campaign.json"          # the only save there was before the list; it moves into saves/
const FRONTS := ["user://campaigns/mission.json", "user://campaigns/front.json"]      # Defilade's own file of the match: missions have had their own since 0.1.274
var PLAYER := "UKR"                       # settings.json "player"
var SCENARIO := "world2026/scenario_crisis2027.json"  # settings.json "scenario" (scenario_europe.json = two blocs)
const BATTLE_TIMEOUT := 2700.0      # game seconds; then the match is scored from its objectives
# A match config left by the menu's backdrop scene (see _fight_next): the values of an ordinary match.
const MATCH_CFG := {"backdrop": false, "spectator": false, "layout": 0, "scale_index": 0, "squads_per_team": 1, "units_per_squad": 5}

var _api = null
var _broken := ""              # the file about the last session, if that broke off
var _journal = null            # core/gc_journal.gd: what happened in this session, for whoever looks for a fault
var Campaign = null
var Saves = null
var Mission = null
var Ground = null
var Prep = null
var FieldSky = null
var Veil = null
var _veil: CanvasLayer = null
var _curtain = null             # ui/gc_curtain.gd: hides Defilade's menu on the way to a battle and back
var Screen = null
var campaign = null

var _layer: CanvasLayer = null
var _root: Control = null
var _toggle: Button = null
var _lead: Button = null       # who leads our squads: the player from the first second, or his officers when he hands them over
var _ready_for: Button = null  # before a defence: the works are done, let the time run until they come
var _hint: Label = null        # why an order of the player does not go through
var _hint_until := 0
var _news: Label = null        # how the battle stands: reinforcements on their way, they surrender
var _task: Button = null       # shows and hides the task card
var _quit: Button = null       # leaves a battle the player gives up: Defilade itself has no such button in a mission
var _matches := true                # our attacks and defences are real Skirmish matches (ui/gc_fight.gd); settings.json {"matches": false} plays the missions of before
var _fight = null                  # the running match
var _tactical := true                # the player's battles wait: AUTO-RESOLVE (default) or FIGHT in Defilade; settings.json {"tactical": false} auto-resolves them silently
var _phase := "menu"                # menu | battle | leaving | film
var _film = null                     # ui/gc_film.gd while it films the strikes
var _film_looks := []                # seasons still to film after this one
var _battle := {}                   # {region, order, men_start, ended_at, result}
var _last := {}
var _auto := {}
var _shot_n := 0
var _in_match := false
var _looked := false
var _look_override := {}
var _standing := [0, 0]            # men on their feet, ours and theirs (the war file of the game keeps the dead until the battle is over)
var _bodies := []                   # men and machines on the field, found once a second (_wounded_men)

func _mod_init(api) -> void:
	_api = api
	if "mod_dir" in api and str(api.mod_dir) != "":
		MOD_DIR = str(api.mod_dir).trim_suffix("/") + "/"
	DirAccess.make_dir_recursive_absolute(OUT + "/packs")
	Campaign = load(MOD_DIR + "core/gc_campaign.gd")
	Saves = load(MOD_DIR + "core/gc_saves.gd")
	Mission = load(MOD_DIR + "core/gc_mission.gd")
	Ground = load(MOD_DIR + "core/gc_ground.gd")
	Prep = load(MOD_DIR + "core/gc_prep.gd")
	FieldSky = load(MOD_DIR + "core/gc_sky.gd")
	Veil = load(MOD_DIR + "ui/gc_veil.gd")
	Screen = load(MOD_DIR + "ui/gc_screen.gd")
	var tx = load(MOD_DIR + "core/gc_text.gd")
	if tx != null:
		tx.start_lang()
	var Journal = load(MOD_DIR + "core/gc_journal.gd")
	if Journal != null:
		_journal = Journal.new()
		_journal.open(OUT + "/journal", "build of %s" % Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(MOD_DIR + "main.gd")))
		if _journal.broken != "":
			_broken = load(MOD_DIR + "core/gc_crash.gd").write(_journal.broken, "user://logs", "user://sentry/reports", OUT + "/crash")
	if Campaign == null or Saves == null or Mission == null or Screen == null:
		_api.log_warn("gc_campaign: core scripts missing under " + ProjectSettings.globalize_path(MOD_DIR))
		return
	_drop_old_packs()
	_load_or_new()
	_api.on("match_started", func(_g): _in_match = true)
	_api.on("match_ended", func(_g): _in_match = false)
	var t := Timer.new()
	t.wait_time = 1.0
	t.autostart = true
	t.timeout.connect(_tick)
	add_child(t)
	_later(4.0, _build_ui)
	_api.log_info("gc_campaign: ready, turn %d" % campaign.world.turn)

func _exit_tree() -> void:
	if _journal != null:
		_journal.close()
		_journal = null

func _mod_unload() -> void:
	if is_instance_valid(_curtain):
		_curtain.queue_free()
	if _layer:
		_layer.queue_free()

func _later(sec: float, cb: Callable) -> void:
	get_tree().create_timer(sec).timeout.connect(cb)

# ------------------------------------------------------------------ campaign

func _load_or_new() -> void:
	var st_path := OUT + "/settings.json"
	if FileAccess.file_exists(st_path):
		var st = JSON.parse_string(FileAccess.get_file_as_string(st_path))
		if st is Dictionary:
			_tactical = bool(st.get("tactical", true))
			_matches = bool(st.get("matches", true))
			PLAYER = str(st.get("player", PLAYER))
			SCENARIO = str(st.get("scenario", SCENARIO))
			if st.get("look") is Dictionary:
				_look_override = st["look"]
	load(MOD_DIR + "core/gc_match.gd").on = _matches
	campaign = Campaign.new()
	if OS.has_environment("GC_TEST"):
		Saves.root = OUT + "/saves_test"
	else:
		Saves.root = OUT + "/saves"
		Saves.take_over(OLD_SAVE, _started())
	# The campaign played last goes on. The save remembers which country the player chose; settings.json gives the default.
	var last: String = Saves.last()
	if last != "" and Saves.open(campaign, last, MOD_DIR + "data"):
		PLAYER = campaign.player
		_api.log_info("gc_campaign: loaded " + last)
	else:
		_new_campaign(int(Time.get_unix_time_from_system()) % 100000)
	campaign.tactical_battles = _tactical

func _started() -> bool:
	return load(MOD_DIR + "core/gc_text.gd").kept("started", false)

func _new_campaign(seed: int) -> void:
	## Something to draw the first screen over. It gets a save once the player has chosen a country (or an automated run has played a week).
	campaign = Campaign.new()
	campaign.new_game(MOD_DIR + "data", SCENARIO, seed, PLAYER)
	campaign.tactical_battles = _tactical
	_api.log_info("gc_campaign: new campaign, seed %d" % seed)

func _drop_old_packs() -> void:
	## Generated missions of earlier sessions: nothing needs them once their battle is over.
	for f in DirAccess.get_files_at(OUT + "/packs"):
		if f.begins_with("gc_t") and f.ends_with(".zip"):
			DirAccess.remove_absolute(OUT + "/packs/" + f)

func _save() -> void:
	if campaign.slot == "" and _root != null and _root.start_due:
		return
	Saves.keep(campaign)

func _write(name: String, data) -> void:
	var f := FileAccess.open(OUT.path_join(name), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()

func _status() -> void:
	var s: Dictionary = campaign.summary()
	s["phase"] = _phase
	s["pending"] = campaign.pending_orders()
	s["last_battle"] = _last
	s["queued_orders"] = campaign.queue()
	s["overlay"] = _root.visible if _root else false
	var events := []
	for e in campaign.world.log.slice(maxi(0, campaign.world.log.size() - 12)):
		events.append("T%d %s" % [e["turn"], e["text"]])
	s["recent"] = events
	_write("status.json", s)

# ------------------------------------------------------------------ UI

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 90
	add_child(_layer)
	_toggle = Button.new()
	_toggle.text = load(MOD_DIR + "core/gc_text.gd").t("GLOBAL CAMPAIGN: EUROPE")
	_toggle.position = Vector2(20, 52)      # under the button of the mod loader
	_toggle.pressed.connect(func(): _open(true))
	_layer.add_child(_toggle)
	_door()
	_quit = Button.new()
	_quit.position = Vector2(384, 11)
	_quit.focus_mode = Control.FOCUS_NONE      # the space bar pauses the battle, it must not press this
	_quit.add_theme_font_size_override("font_size", 12)
	_quit.pressed.connect(_give_up)
	_quit.visible = false
	_layer.add_child(_quit)
	_lead = Button.new()
	_lead.position = Vector2(520, 11)
	_lead.focus_mode = Control.FOCUS_NONE
	_lead.add_theme_font_size_override("font_size", 16)
	_lead.pressed.connect(func(): _take_command(not _battle.get("mine", false)))
	_lead.visible = false
	_layer.add_child(_lead)
	_ready_for = Button.new()
	_ready_for.position = Vector2(800, 73)
	_ready_for.focus_mode = Control.FOCUS_NONE
	_ready_for.add_theme_font_size_override("font_size", 16)
	_ready_for.pressed.connect(func(): _hurry(not _battle.get("hurry", false)))
	_ready_for.visible = false
	_layer.add_child(_ready_for)
	for one in [_lead, _ready_for]:
		one.add_theme_color_override("font_color", Color("ffe08a"))
		one.add_theme_color_override("font_hover_color", Color.WHITE)
		for x in [["normal", Color("2f3a24f2")], ["hover", Color("4a5a36f2")], ["pressed", Color("1f2718f2")]]:
			one.add_theme_stylebox_override(x[0], _plate(x[1]))
	_task = Button.new()
	_task.focus_mode = Control.FOCUS_NONE
	_task.add_theme_font_size_override("font_size", 12)
	_task.pressed.connect(func(): _battle["card_until"] = 0 if _card_open() else Time.get_ticks_msec() + CARD_AGAIN)
	_task.visible = false
	_layer.add_child(_task)
	_hint = _line(52)
	_news = _line(74)
	_root = Screen.new()
	_root.data_dir = MOD_DIR + "data"
	_root.player = PLAYER
	_root.scenario = SCENARIO
	_root.tactical = _tactical
	_root.campaign = campaign
	_root.visible = false
	_root.start_due = (campaign.slot == "" or not _started()) and _auto.is_empty()
	_root.fight_requested.connect(func(_b): _fight_next())
	_root.can_film = true
	if _journal != null:
		_journal.surroundings(_journal.game_version("user://logs/godot.log"), _api.get_se() if _api.has_method("get_se") else null)
	_root.film_requested.connect(func(looks): _film_strikes(looks))
	_root.close_requested.connect(func(): _open(false))
	_root.changed.connect(func(): campaign = _root.campaign; _save())
	_layer.add_child(_root)
	_root.tell_broken(_broken)
	_curtain = load(MOD_DIR + "ui/gc_curtain.gd").new()
	get_tree().root.add_child(_curtain)
	_curtain.stuck.connect(_lost)
	get_tree().node_added.connect(_on_node)

func _on_node(n: Node) -> void:
	## Defilade has built its menu while a battle of ours was on: the player pressed a button of the game's own. The curtain falls before the menu is drawn.
	if _phase in ["battle", "match"] and _battle.has("looked") and not _curtain.up:
		var s = n.get_script()
		if s is Script and s.resource_path.ends_with("ui/tester_menu.gd"):
			_curtain.back(_battle.get("title", ""))

func _lost() -> void:
	## The curtain hung for minutes and nobody took it down. The map is where the player can go on from; the battle, if nobody booked it, waits there.
	_api.log_warn("gc_campaign: the way between the map and the battle was lost in phase %s" % _phase)
	_sure(false, "the curtain is taken down by whoever hung it")
	if _phase == "film" and _film != null:
		_film_looks = []
		_film_done()
		return
	_drop_match()
	_battle = {}
	_layer.visible = true
	_phase = "menu"
	_open(true)

func _title_of(b: Dictionary) -> String:
	## The heading of the card the player has just pressed.
	var tx = load(MOD_DIR + "core/gc_text.gd")
	var place := str(campaign.world.regions.get(b["region"], {}).get("name", b["region"]))
	if b.has("sortie"):
		return tx.t(campaign.sim.sortie.KINDS[b.get("as", b["sortie"])]["title"]) % place
	return tx.t("Battle for %s: we attack" if _countries(b)[0] == b["attacker"] else "Battle for %s: we hold") % place

func _menu_up() -> bool:
	## Defilade's own menu is on the screen: in an ordinary battle our button would lie over its MENU and TIPS.
	var g = _api.get_game()
	if g == null or not "tester_menu" in g:
		return true
	var t = g.get("tester_menu")       # null during a match
	return is_instance_valid(t) and bool(t.get("visible"))

func _door() -> void:
	## The way into the campaign: a line of Defilade's menu, or the button in the corner if that menu has changed.
	var there: bool = _phase == "menu" and (_root == null or not _root.visible) and _menu_up()
	var row := false
	if there:
		for n in _menu_nodes():
			if n.visible:
				row = load(MOD_DIR + "ui/gc_door.gd").put(n, load(MOD_DIR + "core/gc_text.gd").t("GLOBAL CAMPAIGN: EUROPE"), func(): _open(true)) or row
	_toggle.visible = there and not row

func _menu_nodes() -> Array:
	var out := []
	for n in get_tree().root.find_children("*", "", true, false):
		var ns = n.get_script()
		if ns and ns.resource_path.ends_with("ui/tester_menu.gd") and "visible" in n:
			out.append(n)
	return out

func _drop_old_menus() -> void:
	## Every return from a match builds a new main menu; the one before it is freed by its own START button, which
	## our battles do not press. Keeps the newest and whatever the game still points at.
	var g = _api.get_game()
	var menus := _menu_nodes()
	if not (g is Node) or menus.size() < 2:
		return
	var tops := []
	for n in menus:
		var top: Node = n
		while top.get_parent() != null and top.get_parent() != g:
			top = top.get_parent()
		if top.get_parent() == g and not (top in tops):
			tops.append(top)
	tops.sort_custom(func(a, b): return a.get_index() < b.get_index())
	var used := []
	for p in g.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v = g.get(p["name"])
			if typeof(v) == TYPE_OBJECT and is_instance_valid(v) and v is Node:
				used.append(v)
	for top in tops.slice(0, -1):
		if not used.any(func(v): return v == top or top.is_ancestor_of(v)):
			top.queue_free()

func _open(on: bool) -> void:
	if _root == null:
		return
	_root.visible = on
	if on and not _looked:                 # the first look of the session: the player's own front, not the whole continent
		_looked = true
		_root.show_land()
	_toggle.text = load(MOD_DIR + "core/gc_text.gd").t("GLOBAL CAMPAIGN: EUROPE")
	for n in _menu_nodes():
		n.visible = not on
	_door()
	_refresh()

func _refresh() -> void:
	if _root:
		_root.campaign = campaign
		_root.last_battle = _last
		_root.refresh()

func _end_turn() -> void:
	_root.end_turn()

func _resolve_pending() -> void:
	_root.resolve_pending()

# ------------------------------------------------------------------ battles

func _fight_next() -> void:
	var pending: Array = campaign.world.pending_battles
	if pending.is_empty() or _phase != "menu" or _curtain.up:
		return
	var b: Dictionary = pending[0]
	var title := _title_of(b)
	_curtain.going(title, " — ".join(_countries(b).map(func(f): return campaign.world._fname(f))))
	await get_tree().process_frame          # Defilade stops for seconds while it builds the field: the curtain is drawn first
	await get_tree().process_frame
	_begin_battle(b)
	if _phase == "menu":
		_curtain.no_battle(title)
		_open(true)
	else:
		_battle["title"] = title

func _begin_battle(b: Dictionary) -> void:
	var order: Dictionary = b["order"]
	order["kits"] = load(MOD_DIR + "core/gc_kit.gd").factions(_countries(b)[0], _countries(b)[1])
	var ours := str(b.get("player", campaign.player))
	order["purse"] = load(MOD_DIR + "core/gc_purse.gd").of(campaign.world, b, ours, campaign.sim.logistics.army_level)
	if _journal != null:
		_journal.battle_start(order)
	if _matches and _play_match(b, order):
		return
	_mark("the mission is written")
	var mission: Dictionary = Mission.from_order(order)
	_sure(not mission.get("groups", []).is_empty() and not mission.get("objectives", []).is_empty(), "the mission has groups and objectives")
	var zip_path: String = OUT + "/packs/%s.zip" % order["name"]
	var z := ZIPPacker.new()
	if z.open(zip_path) != OK:
		_api.log_warn("gc_campaign: cannot write " + zip_path)
		_sure(false, "the pack can be written: " + zip_path)
		return
	z.start_file(Mission.zip_path_in_pack(order["name"]))
	z.write_file(JSON.stringify(mission, "\t").to_utf8_buffer())
	z.close_file()
	z.close()
	_mark("the pack is mounted")
	var mounted: bool = _api.mount_pack(zip_path, true)
	_api.log_info("gc_campaign: battle %s, pack mounted=%s" % [order["name"], mounted])
	_sure(mounted and FileAccess.file_exists("res://" + Mission.zip_path_in_pack(order["name"])), "Defilade sees the mission of the pack")
	var g = _api.get_game()
	var cfg = g.get("cfg") if g else null
	if not _sure(cfg != null, "Defilade has a match config"):
		return
	_mark("the match config is filled in, graphics %s" % str(cfg.get("graphics")))
	_plain_cfg(g, cfg)
	var look: Dictionary = order.get("look", {}).duplicate()
	look.merge(_look_override, true)       # settings.json "look": test the map switches by hand
	for k in look:
		if k in cfg:
			cfg.set(k, look[k])
	cfg.set("mapgen", load(MOD_DIR + "core/gc_site.gd").MAPGEN)
	cfg.set("campaign_seed", int(look.get("map_seed", 0)))
	_dump_cfg(cfg)
	cfg.set("mission", order["name"])
	cfg.set("mode", 10)
	if "factions" in cfg:       # tanks, weapons and uniforms by country, not by who plays
		cfg.set("factions", order["kits"])
	cfg.set("campaign_continue", false)
	cfg.set("campaign_start", "onemap")
	_sure(str(cfg.get("mission")) == str(order["name"]) and str(cfg.get("mode")) == "10" and str(cfg.get("campaign_start")) == "onemap", "the match config took mission, mode and start")
	_mark("the battle is prepared")
	_battle = {"region": b["region"], "order": order, "men_start": {}, "roster": {}, "captives": {"BLUE": {}, "RED": {}}, "ended_at": -1.0, "started_ms": Time.get_ticks_msec(), "goals": Mission.goals(mission),
		"tasks": load(MOD_DIR + "core/gc_text_field.gd").tasks(mission), "sides": _countries(b),
		"plan": load(MOD_DIR + "core/gc_lead.gd").plan(mission),
		"mission": mission, "finish": {}, "holes": Ground.holes(mission, order), "sky": str(order.get("field", {}).get("weather", campaign.sim.weather.at(b["region"])))}
	_battle["hidden"] = load(MOD_DIR + "ui/gc_rear.gd").hide(order, mission)
	_battle["room"] = load(MOD_DIR + "ui/gc_rear.gd").room_now()
	_mark("the map and the menu are hidden")
	_phase = "battle"
	_open(false)
	_toggle.visible = false
	for n in _menu_nodes():
		n.visible = false
	if float(_auto.get("speed", 1.0)) > 1.0:
		Engine.time_scale = float(_auto["speed"])
	if _journal != null:
		_mark("Defilade builds the field, %s" % _journal.memory())
		_journal.listen(true)
	g.call("_start_match", cfg)
	_mark("Defilade took the match")

func _mark(what: String) -> void:
	if _journal != null:
		_journal.step(what)

func _sure(ok: bool, what: String) -> bool:
	return _journal.check(ok, what) if _journal != null else ok

func _play_match(b: Dictionary, order: Dictionary) -> bool:
	## An attack or a defence as a match of Defilade itself (core/gc_match.gd). false: this battle is a mission.
	var Match = load(MOD_DIR + "core/gc_match.gd")
	if Match == null or not Match.fits(order):
		return false
	var plan: Dictionary = Match.plan(campaign.world, b, order, order["kits"], campaign.sim.logistics.army_level)
	_mark("a match: field %s, %s" % [plan["cfg"]["mapgen"], JSON.stringify(plan["sides"])])
	_fight = load(MOD_DIR + "ui/gc_fight.gd").new(_api, plan)
	add_child(_fight)
	_fight.said.connect(_mark)
	_fight.refused.connect(func():
		_hint.position = Vector2(700, 186)
		_hint.text = load(MOD_DIR + "core/gc_text.gd").t("Your armies here have none of these left.")
		_hint.visible = true
		_hint_until = Time.get_ticks_msec() + 4000)
	var watch := bool(_auto.get("officers", not _auto.is_empty() or b.get("watch", false)))          # chosen on the card before the battle; an automated run has nobody to command
	var g = _api.get_game()
	if "_menu_backdrop" in g:
		g.set("_menu_backdrop", false)
	_battle = {"region": b["region"], "order": order, "plan": plan, "match": true, "sides": _countries(b), "started_ms": Time.get_ticks_msec(), "ended_at": -1.0, "mine": not watch, "captives": {"BLUE": {}, "RED": {}}}
	if not _sure(_fight.start(watch), "Defilade starts a match of ours"):
		_api.log_warn("gc_campaign: no Skirmish in this version of Defilade, the battle is a mission")
		_drop_match()
		_battle = {}
		return false
	_phase = "match"
	_open(false)
	_toggle.visible = false
	for n in _menu_nodes():
		n.visible = false
	if float(_auto.get("speed", 1.0)) > 1.0:
		Engine.time_scale = float(_auto["speed"])
	_mark("Defilade took the match")
	return true

func _drop_match() -> void:
	if _fight != null:
		_fight.queue_free()
		_fight = null

func _watch_match() -> void:
	var tx = load(MOD_DIR + "core/gc_text.gd")
	if not _fight.up:
		if Time.get_ticks_msec() - int(_battle["started_ms"]) > 180000:
			_api.log_warn("gc_campaign: the match did not come up in 3 min, falling back to auto-resolve")
			_sure(false, "the armies stand on the field 3 minutes after the start")
			_curtain.no_field(_battle.get("title", ""))
			_leave_match()
		return
	if not _battle.has("looked"):
		_battle["looked"] = true
		var sky = load(MOD_DIR + "ui/gc_match_sky.gd")
		var plan: Dictionary = _battle["plan"]
		_veil_of(str(plan.get("sky", "clear")))
		sky.snow(_api.get_game(), str(plan.get("sky", "clear")))
		_battle["dark"] = sky.light(_api.get_game(), float(plan.get("hour", 12.0)))
		_quit.text = tx.t("Withdraw the troops")
		_lead.position = Vector2(700, 150)         # under the plate with the tickets and the news of the match
		_lead.visible = _battle["mine"]            # whoever only watches cannot take over
		if _battle["mine"]:
			_lead_match(true)
		_quit.visible = true
		_news.position = Vector2(700, 186)
		_pause_menu()
		_curtain.lift()
	var wide := (_lead.size.x + 8.0 if _lead.visible else 0.0) + _quit.size.x          # in the middle, under the plate with the tickets: a long text stays clear of the map in the corner
	_lead.position.x = roundf((get_viewport().get_visible_rect().size.x - wide) * 0.5)
	_quit.position = Vector2(_lead.position.x + wide - _quit.size.x, _lead.position.y)
	_news.position.x = _lead.position.x
	var left: bool = _menu_up() or _fight.net() == null          # the player went out by the game's own menu
	if not left and float(_battle["ended_at"]) < 0.0:
		_battle["tally"] = _fight.tally()
		_bodies = _api.get_soldiers() + _api.get_game().get("vehicles")
		_name_men()
		if int(_fight.time) / 60 != int(_battle.get("minute", -1)):
			_battle["minute"] = int(_fight.time) / 60
			_mark("%d min of the match: %s, %s" % [_battle["minute"], JSON.stringify(_battle["tally"]), JSON.stringify(_fight.score())])
	var how := {}
	if _fight.over != "":
		how = {"outcome": _fight.over, "why": _fight.why}
	elif _battle.get("given_up", false) or left:
		how = {"outcome": "lost", "why": "called off by the player"}
	if how.is_empty():
		return
	if float(_battle["ended_at"]) < 0.0:
		_battle["ended_at"] = Time.get_ticks_msec()
		_orders_over()
		how["seconds"] = _fight.time
		_battle["result"] = load(MOD_DIR + "core/gc_match.gd").result(_battle["plan"], _battle["order"], _battle["tally"], how)
		_write("last_result.json", _battle["result"])
		_book_battle(_battle["result"])
		_api.log_info("gc_campaign: match over: %s (%s)" % [how["outcome"], how["why"]])
	elif left or _seen_enough():
		_leave_match()

func _pause_menu() -> void:
	## Esc and the MENU button of the game: the main menu makes them after its loading screen, a battle of ours starts past it.
	var g = _api.get_game()
	if "pause_menu" in g and g.get("pause_menu") == null and g.has_method("_open_pause_menu"):
		g.call("_open_pause_menu")
	var p = g.get("pause_menu") if "pause_menu" in g else null
	if _sure(p is Node, "the battle has the game's own menu"):
		_sure(load(MOD_DIR + "ui/gc_pause.gd").dress(p) == 4, "the menu of the match has the lines the campaign changes")

func _seen_enough() -> bool:
	## The battle is decided and booked. On Defilade's screen of the result the player stays as long as he likes; its button leads to the map.
	var g = _api.get_game()
	var there: bool = load(MOD_DIR + "ui/gc_verdict.gd").dress(g.get("hud"))
	if there and g.get("match_over") == true and _auto.is_empty():
		return false
	if _battle.has("match") and _fight.over != "" and g.get("match_over") != true:          # somebody has begun it anew
		return true
	# The film comes before the screen, four to five seconds of it. A battle that our own rules ended (a party that came home, a withdrawal) has neither.
	var wait := 15000 if g.get("match_over") == true and _auto.is_empty() else 5000
	return Time.get_ticks_msec() - int(_battle["ended_at"]) > wait

func _orders_over() -> void:
	## The battle is decided: Defilade shows its film and its verdict, and there is nobody left to command.
	for x in [_lead, _quit, _ready_for, _hint, _task]:
		x.visible = false
	_battle["card_until"] = 0
	_fold_card()

func _lead_match(mine: bool) -> void:
	_battle["mine"] = mine
	_fight.lead(mine)
	_lead.text = load(MOD_DIR + "core/gc_text.gd").t("You are in command. Hand the squads over to the officers" if mine else "The officers are in command, you may still buy. Take over")
	_lead.reset_size()

func _plain_cfg(g: Object, cfg: Object) -> void:
	## After a battle the game's current cfg describes the menu's backdrop scene, not a match.
	for k in MATCH_CFG:
		if k in cfg:
			cfg.set(k, MATCH_CFG[k])
	if "_menu_backdrop" in g:
		g.set("_menu_backdrop", false)     # else the menu's slow camera pan goes on during the battle

func _film_strikes(looks: Array) -> void:
	## The clips of the strikes are filmed here, on the player's computer: a match for every season, then back to the map.
	var g = _api.get_game()
	var cfg = g.get("cfg") if g else null
	if _phase != "menu" or cfg == null or looks.is_empty():
		return
	_film_looks = looks.slice(1)
	_phase = "film"
	_curtain.filming(true)
	await get_tree().process_frame
	await get_tree().process_frame
	_plain_cfg(g, cfg)
	_open(false)
	_toggle.visible = false
	for n in _menu_nodes():
		n.visible = false
	_film = load(MOD_DIR + "ui/gc_film.gd").new(_api, looks[0])
	add_child(_film)
	_film.over.connect(_film_over)
	_film.rolling.connect(_curtain.lift)
	if not _film.start(cfg, OUT + "/packs"):
		_api.log_warn("gc_campaign: the strikes cannot be filmed")
		_film_looks = []
		_film_done()
		_curtain.lift()

func _film_over(_filmed: int) -> void:
	if _film.stopped():
		_film_looks = []
	_curtain.filming(false)
	_to_menu(_film_done)

func _film_done() -> void:
	_film.show_again()
	_film.queue_free()
	_film = null
	_phase = "menu"
	_drop_old_menus()
	if _film_looks.is_empty():
		_open(true)
	else:
		_film_strikes(_film_looks)

func _dump_cfg(cfg: Object) -> void:
	## Research aid: the match config's fields (names, types, values) in user://gc_campaign/cfg_props.json.
	var out := {}
	for p in cfg.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p["name"]] = var_to_str(cfg.get(p["name"])).left(200)
	var f := FileAccess.open(OUT + "/cfg_props.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(out, "\t"))

func _mission_system() -> Variant:
	var g = _api.get_game()
	var c = g.get("campaign") if g else null
	if not (c is Object) or not is_instance_valid(c):
		return null
	var w = c.get("war")
	if not (w is Object):
		return null
	for sy in w.get("systems"):
		var ss = sy.get_script() if sy is Object else null
		if ss and ss.resource_path.ends_with("mission/mission_system.gd"):
			return [w, sy]
	return null

func _raw_state(w, sy) -> Dictionary:
	var mf = sy.get("mf")
	var objectives := []
	if mf is Object:
		for o in mf.call("objectives"):
			objectives.append({"name": o.get("name"), "optional": o.get("optional", false),
				"state": str(sy.call("objective_state", o.get("name")))})
	var groups := {}
	var grps = sy.get("grps")
	if grps is Dictionary:
		for gname in grps:
			groups[str(gname)] = {"alive": int(sy.call("alive", gname))}
	var hurt := _wounded_men()
	var caught: Dictionary = _battle["captives"]
	var units := []
	for u in w.get("units"):
		var men = u.get("men")
		if men is Array:        # a captive fights no more
			men = men.filter(func(x): return not (x is Dictionary and x.has("id") and (caught["BLUE"].has(int(x["id"])) or caught["RED"].has(int(x["id"])))))
		var hulls = u.get("hulls")
		units.append({"id": int(u.get("id")), "side": int(u.get("side")), "kind": int(u.get("kind")), "men": men.size() if men is Array else 0,
			"who": men.filter(func(x): return x is Dictionary and x.has("id")).map(func(x): return int(x["id"])) if men is Array else [],
			"hulls": hulls.filter(func(h): return not (h is Dictionary) or float(h.get("hp", 1.0)) > 0.0).size() if hulls is Array else 0})
	return {"mission": mf.call("mission_name") if mf is Object else "", "t": float(sy.get("t")),
		"started": sy.get("started"), "ended": str(sy.get("ended")) if sy.get("ended") != null else "",
		"why": str(sy.get("why")) if sy.get("why") != null else "", "objectives": objectives, "groups": groups, "units": units, "wounded": hurt,
		"captured": {"BLUE": caught["BLUE"].size(), "RED": caught["RED"].size()}}

func _wounded_men() -> Dictionary:
	## Everybody on the field, once a second: who stands, who has surrendered, who is hurt.
	_bodies = _api.get_game().find_children("*", "", true, false).filter(func(n): return "team" in n)
	_standing = [0, 0]
	for n in _bodies:
		if "down_count" in n and n.get("dead") != true and n.get("downed") != true and n.get("surrendered") != true and int(n.get("team")) in [0, 1]:
			_standing[int(n.get("team"))] += 1
	Mission.captives(_battle["captives"], _bodies)
	return Mission.wounded(_bodies)

func _watch_battle() -> void:
	if _battle.has("looked") and _menu_up():          # the player went out by the game's own menu
		if float(_battle["ended_at"]) < 0.0:
			var last: Dictionary = _battle["raw"]
			last["ended"] = "lost"
			last["why"] = "called off by the player"
			_judge_battle(last, true)
		_leave_match()
		return
	var ws = _mission_system()
	if ws == null:
		if Time.get_ticks_msec() - int(_battle["started_ms"]) > 120000:
			_api.log_warn("gc_campaign: no mission system after 2 min, falling back to auto-resolve")
			_sure(false, "Defilade has a mission system 2 minutes after the start")
			_curtain.no_field(_battle.get("title", ""))
			_leave_match()
		return
	var raw := _raw_state(ws[0], ws[1])
	if str(raw["mission"]) != str(_battle["order"]["name"]):
		return    # still the previous match's systems, or the menu
	if raw["started"] and float(raw["t"]) > 0.5:
		if not _battle.has("looked"):
			_battle["looked"] = true
			_mark("the field stands: units of ours %d, theirs %d" % [raw["units"].filter(func(u): return int(u["side"]) == 0).size(), raw["units"].filter(func(u): return int(u["side"]) == 1).size()])
			_sure(raw["units"].any(func(u): return int(u["side"]) == 0), "we have units on the field")
			_sure(not raw["objectives"].is_empty(), "the mission has objectives")
			_battle["captives"] = {"BLUE": {}, "RED": {}}       # the captives of the match before are none of ours
			Mission.not_ours(_bodies)
			_look_at_troops()
			_lead.visible = true
			_take_command(not bool(_auto.get("officers", not _auto.is_empty())))       # an automated run has nobody to command
			if _battle["mine"]:
				_hint.text = load(MOD_DIR + "core/gc_text.gd").t("You are in command: pick your squads and give orders. The button above hands them to the officers.")
				_hint.visible = true
				_hint_until = Time.get_ticks_msec() + 15000
			_mark("panels, goals and the task card")
			_show_panels()
			_mark_goals()
			_task_card()
			_quit.text = load(MOD_DIR + "core/gc_text.gd").t("End the battle")
			_quit.visible = true
			_mark("craters")
			_dig_holes()
			_mark("weather")
			_weather(ws[0])
			_mark("officers and reserve")
			load(MOD_DIR + "ui/gc_duds.gd").new().watch(_api.get_game(), func(x): _api.log_info("gc_campaign: " + x))
			_battle["officers"] = load(MOD_DIR + "ui/gc_officers.gd").new()
			_battle["scouts"] = load(MOD_DIR + "ui/gc_scouts.gd").new()
			_battle["rear"] = load(MOD_DIR + "ui/gc_rear.gd").start(_api.get_game(), ws[0], _battle["order"])
			if _battle["rear"] == null and not _battle["order"]["purse"].is_empty():
				_api.log_warn("gc_campaign: no economy or reserve in this version of Defilade, nobody can be called")
			_mark("tank pits")
			var pits: Dictionary = load(MOD_DIR + "core/gc_pits.gd").dig(_api.get_game(), _battle["mission"])
			if pits["dug"] + pits["left"] > 0:
				_api.log_info("gc_campaign: tank pits %s" % JSON.stringify(pits))
			_mark("bunkers")
			var bunkers: Dictionary = load(MOD_DIR + "core/gc_strongpoint.gd").raise(_api.get_game(), _battle["mission"])
			if bunkers["asked"] > 0:
				_api.log_info("gc_campaign: bunkers %s" % JSON.stringify(bunkers))
			_pause_menu()
			_mark("the battle is running")
			_curtain.lift()
			if _journal != null:
				_journal.listen(false)
		if not _battle.get("lines", false):
			_battle["lines"] = load(MOD_DIR + "ui/gc_rear.gd").mend_lines(_api.get_game(), MOD_DIR)
		if not _battle.get("mine", false):
			for s in load(MOD_DIR + "core/gc_lead.gd").due(_battle["plan"], float(raw["t"]), _alive.bind(ws), _foot_away(ws[0]), float(_battle["finish"].get("since", 0.0)), _near_the_shells(ws[0])):      # a wounded guard is no reason to stay
				if not s.get("abreast", false) or not _side_by_side(s["group"]):
					ws[1].call("give", s["group"], s["order"])
					_battle.get_or_add("abreast", {}).erase(s["group"])
			_bring_abreast(ws, float(raw["t"]))
			_search_the_place(ws, float(raw["t"]))
		_battle["t"] = float(raw["t"])
		_battle["raw"] = raw
		if _battle.get("rear") != null:
			_battle["spent"] = _spent(_battle["rear"])
		_wait_for_them()
		_press_on(ws, float(raw["t"]))
		_officers_work(raw)
		# Everybody who ever stood on the field: the waves come one after another, a count of one moment would miss the dead of the first.
		Mission.enlist(_battle["roster"], raw["units"])
		_battle["men_start"] = Mission.fielded(_battle["roster"])
		_name_men()
		var card = _battle.get("card")
		if is_instance_valid(card):
			card.show_states(raw["objectives"])
		if _journal != null:
			var hud = _api.get_game().get("hud")
			_journal.battle_tick(raw, _standing, hud.get("ui_on") if hud is Object else "none")
	var ended: String = raw["ended"]
	if float(_battle["ended_at"]) >= 0.0:
		ended = str(_battle["result"]["outcome"])
	if ended == "" and float(raw["t"]) > BATTLE_TIMEOUT:
		var done := true
		for o in raw["objectives"]:
			if not o["optional"] and o["state"] != "done":
				done = false
		ended = "won" if done else "lost"
		raw["ended"] = ended
		raw["why"] = "time out"
	if (ended == "" or ended == "<null>") and _battle.get("given_up", false):
		ended = "lost"
		raw["ended"] = ended
		raw["why"] = "called off by the player"
	var rear = _battle.get("rear")
	if (ended == "" or ended == "<null>") and Mission.nobody_left(raw, Mission.last_comers(_battle["mission"])) and not (rear != null and rear.waiting()):
		# An empty gun of ours keeps the game waiting for its own time limit over a field where nobody of us is alive.
		_battle["empty"] = int(_battle.get("empty", 0)) + 1
		if int(_battle["empty"]) >= 15:
			ended = "lost"
			raw["ended"] = ended
			raw["why"] = "your men are gone"
	else:
		_battle["empty"] = 0
	if (ended == "" or ended == "<null>") and raw["started"] and _battle.has("looked"):
		if _battle["goals"].has("HOME"):
			_battle["finish"]["home"] = load(MOD_DIR + "core/gc_lead.gd").share_at(ws[0].get("units"), _battle["goals"]["HOME"], 90.0)
		var f: Dictionary = load(MOD_DIR + "core/gc_finish.gd").judge(_battle["finish"], _battle["mission"], raw["units"], float(raw["t"]),
			func(g): return ws[1].call("alive", g), not _battle.get("mine", true))
		if f["hands_up"] and f["end"] == "":
			_hands_up()
		_tell_the_end(f)
		if f["end"] != "":
			ended = f["end"]
			raw["ended"] = ended
			raw["why"] = f["why"]
	if ended != "" and ended != "<null>":
		if float(_battle["ended_at"]) < 0.0:
			_judge_battle(raw)
		elif _seen_enough():
			_leave_match()

func _spent(rear) -> Dictionary:
	return {"called": rear.on_field(), "points": rear.points(), "strikes": rear.flown}

func _judge_battle(raw: Dictionary, gone := false) -> void:
	## gone: the field is no longer there to be asked, what was seen last counts.
	var rear = _battle.get("rear")
	_battle["ended_at"] = Time.get_ticks_msec()
	_orders_over()
	_battle["result"] = Mission.battle_result(raw, _battle["men_start"], _battle["roster"])
	if rear != null:
		if not gone:
			rear.pulse()
			_battle["spent"] = _spent(rear)
		_battle["result"].merge(_battle.get("spent", {}))
		_battle.erase("rear")
	_write("last_result.json", _battle["result"])
	if not gone:
		_save_front()
	_book_battle(_battle["result"])
	_api.log_info("gc_campaign: battle over: %s (%s), surrendered: %s" % [raw["ended"], raw["why"], raw["captured"]])

func _hands_up() -> void:
	## Defilade's own surrender (units/soldier.gd): they drop their weapons, raise their hands and are led off.
	var n := 0
	for s in _bodies:
		if is_instance_valid(s) and s.has_method("surrender_now") and int(s.get("team")) == 1 and s.get("dead") != true and s.get("downed") != true and s.get("surrendered") != true:
			s.call("surrender_now")
			n += 1
	_api.log_info("gc_campaign: %d of them raise their hands" % n)

func _tell_the_end(f: Dictionary) -> void:
	## The line under the buttons: why an empty field is no victory yet, or that they give up.
	var tx = load(MOD_DIR + "core/gc_text.gd")
	var text := ""
	if f["end"] == "won":
		text = tx.t("The enemy is beaten. The battle is over.")
	elif f["end"] == "lost":
		text = tx.t("Too few are left. The officers call off the attack.")
	elif f["hands_up"] or _battle["finish"].has("hands_up"):
		text = tx.t("The last of them surrender.")
	elif f.has("coming"):
		text = tx.t("The enemy is close." if f["first"] else "The enemy has a reserve and will counterattack.") if int(f["coming"]) < 0 \
			else tx.t("The enemy arrives in %s." if f["first"] else "Enemy reinforcements arrive in %s.") % ("%d:%02d" % [int(f["coming"]) / 60, int(f["coming"]) % 60])
	if _battle["order"].get("type") == "raid" and int(_standing[1]) == 0 and int(_standing[0]) > 0 and int(_battle.get("men_start", {}).get("RED", 0)) > 0:
		_battle["camp_down"] = true
		_battle["finish"]["razed"] = true
	if _battle["finish"].has("razed"):
		_battle["camp_down"] = true
	if _battle.has("camp_down") and f["end"] == "":
		text = tx.t("The camp is destroyed. Bring the men back to HOME.") + ("  " + text if text != "" else "")
	_news.text = text
	_news.visible = text != ""

func _save_front() -> void:
	## Defilade writes the shell holes and the wrecks of the match into its own front file; _ground() reads them from there.
	var g = _api.get_game()
	var c = g.get("campaign") if g else null
	if c is Object and c.has_method("save"):
		c.call("save")

func _ground() -> Dictionary:
	var out := {}
	for path in FRONTS:
		var d = JSON.parse_string(FileAccess.get_file_as_string(path)) if out.is_empty() and FileAccess.file_exists(path) else null
		if d is Dictionary:
			out = Ground.read(d, str(_battle["order"]["name"]))
	_api.log_info("gc_campaign: the field keeps %d craters, %d wrecks" % [out.get("craters", []).size(), out.get("wrecks", []).size()])
	return out

func _dig_holes() -> void:
	## The shell holes of the battles before, in the game's own crater field (world/crater_field.gd); the scene counts metres from the middle of the map.
	var arena = _api.get_game().get("arena")
	var field = arena.get("craters") if arena is Object else null
	if not (field is Object) or not field.has_method("queue_stamp"):
		return
	for c in _battle["holes"]:
		field.call("queue_stamp", Vector3(float(c[0]) - Ground.CENTRE, 0.0, float(c[1]) - Ground.CENTRE), float(c[2]), 0.0)

func _weather(war) -> void:
	var kind := str(_battle["sky"])
	for sy in war.get("systems"):
		if sy is Object and str(sy.get_script().resource_path).ends_with("campaign_weather.gd"):
			var d = sy.call("save")
			if d is Dictionary and d.has("sky"):
				d = d.duplicate()
				d["sky"] = int(FieldSky.SKIES.get(kind, 0))
				d["left"] = 3600.0
				sy.call("restore", d)
	_veil_of(kind)

func _veil_of(kind: String) -> void:
	if FieldSky.VEIL.has(kind) and Veil != null and _veil == null:
		var v: Array = FieldSky.VEIL[kind].duplicate()
		if _api.get_game().get("snowfall") != null:
			v[4] = 0.0          # a winter field: the game lets it snow
		_veil = Veil.new(v)
		add_child(_veil)

func _look_at_troops() -> void:
	## The camera starts over the player's own men: in a mission it hangs over the middle of the map, a field away from them.
	var g = _api.get_game()
	var c = g.get("campaign") if g else null
	var ws = _mission_system()
	if ws == null or not (c is Object) or not c.has_method("camera_front") or not g.has_method("look_at_ground") or not g.has_method("camera_focus"):
		return
	var sum := Vector2.ZERO
	var n := 0
	for u in ws[0].get("units"):
		if int(u.get("side")) == 0 and u.get("pos") is Vector2:
			sum += u.get("pos")
			n += 1
	if n == 0:
		return
	# The front's metres to the scene's: both name the same spot under the camera now.
	var here: Vector2 = c.call("camera_front")
	var focus: Vector3 = g.call("camera_focus")
	var at := sum / n - here
	g.call("look_at_ground", Vector3(focus.x + at.x, focus.y, focus.z + at.y))
	if "_zoom_to" in g:
		g.set("_zoom_to", minf(float(g.get("_zoom_to")), 90.0))

const BUILD_PANEL := Vector2(310, 290)      # Defilade's panel of trenches and wire: so far from the right edge, so far from the top (below the small map)

func _line(y: float) -> Label:
	var l := Label.new()
	l.position = Vector2(520, y)
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color("f3d27a"))
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.visible = false
	_layer.add_child(l)
	return l

func _officers_lead() -> bool:
	return _phase == "battle" and _battle.has("looked") and not _battle.get("mine", true)

func _input(e: InputEvent) -> void:
	## Building needs nobody picked, so under the officers a click on that panel must not arrive at all.
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and _officers_lead() \
			and e.position.x > get_viewport().get_visible_rect().size.x - BUILD_PANEL.x and e.position.y > BUILD_PANEL.y:
		get_viewport().set_input_as_handled()
		if e.pressed:
			_say_who_leads()

func _press_on(ws: Array, t: float) -> void:
	## An attack on us goes on, whatever Defilade's general thinks of it (gc_lead.press).
	if not str(_battle["order"].get("type", "")) in ["hold", "delay"] or _battle["goals"].is_empty() or not ws[1].get("grps") is Dictionary:
		return
	var groups := {}
	var grps: Dictionary = ws[1].get("grps")
	for g in grps:
		groups[g] = grps[g].get("ids", []).map(func(x): return int(x))
	var place: String = _battle["mission"]["objectives"][0]["place"]
	for g in load(MOD_DIR + "core/gc_lead.gd").bring_up(_battle.get_or_add("armour", {}), groups, ws[0].get("units"), _battle["goals"].get(place, _battle["goals"].values()[0]), t):
		ws[1].call("give", g, Mission.storm(place))
		_api.log_info("gc_campaign: %s goes in with its foot" % g)
	for g in load(MOD_DIR + "core/gc_lead.gd").press(_battle.get_or_add("press", {}), groups, ws[0].get("units"), _battle["goals"].get(place, _battle["goals"].values()[0]), t):
		ws[1].call("give", g, Mission.storm(place))
		_api.log_info("gc_campaign: %s stood still and is told to attack" % g)

func _alive(g: String, ws: Array) -> int:
	## In a raid only those on their feet count, on both sides: a wounded guard is no reason to stay outside, nor to stay in the camp.
	if not g in ["GUARDS", "OUR RAIDERS"] or not ws[1].get("grps") is Dictionary or not ws[1].get("grps").has(g):
		return ws[1].call("alive", g)
	if g == "GUARDS" and _battle.has("camp_down"):
		return 0
	var ids: Array = ws[1].get("grps")[g].get("ids", []).map(func(x): return int(x))
	var Lead = load(MOD_DIR + "core/gc_lead.gd")
	return ws[0].get("units").filter(func(u): return int(u.get("id")) in ids).reduce(func(n, u): return n + Lead.on_feet(u), 0)

func _near_the_shells(sim) -> bool:
	return str(_battle["order"].get("type", "")) == "take" and not _battle["goals"].is_empty() \
			and load(MOD_DIR + "core/gc_lead.gd").near_the_shells(sim.get("units"), _battle["goals"].values()[0])

func _side_by_side(group: String) -> bool:
	## From now on _bring_abreast leads this group, until the plan has another order for it.
	var c = _api.get_game().get("campaign")
	if _battle.get("row", {}).get("stage", "") == "there" or not (c is Object) or not c.has_method("order") or _battle["goals"].is_empty() or not _battle["mission"].get("names", {}).get("FIRE LINE", {}).has("zone"):
		return false
	_battle.get_or_add("abreast", {})[group] = true
	return true

func _bring_abreast(ws: Array, t: float) -> void:
	var groups: Dictionary = _battle.get("abreast", {})
	var grps = ws[1].get("grps")
	if groups.is_empty() or not grps is Dictionary:
		return
	var ids := []
	for g in groups:
		ids.append_array(grps.get(g, {}).get("ids", []).map(func(x): return int(x)))
	var line: Array = _battle["mission"]["names"]["FIRE LINE"]["zone"]
	var c = _api.get_game().get("campaign")
	for x in load(MOD_DIR + "core/gc_lead.gd").abreast(_battle.get_or_add("row", {}), ws[0].get("units"), ids, _battle["goals"].values()[0], Vector2(line[0], line[1]), t):
		c.call("order", x[0], x[1], true, false)
		_api.log_info("gc_campaign: machine %d side by side to %s" % x)

func _search_the_place(ws: Array, t: float) -> void:
	## The officers send our squads at the trench where the last of them sit (gc_lead.search).
	var Lead = load(MOD_DIR + "core/gc_lead.gd")
	var type := str(_battle["order"].get("type", ""))
	var c = _api.get_game().get("campaign")
	if not type in ["raid", "take"] or type == "raid" and (t >= Lead.HOME_AFTER or _battle.has("camp_down")) or _battle["goals"].is_empty() \
			or not ws[1].get("grps") is Dictionary or not (c is Object) or not c.has_method("order"):
		return
	var ours := []
	var theirs := []
	var grps: Dictionary = ws[1].get("grps")
	for g in grps:
		if str(g).begins_with("OUR "):
			ours.append_array(grps[g].get("ids", []).map(func(x): return int(x)))
		elif str(g) == "GUARDS" or str(g).begins_with("ENEMY HOLDING FORCE"):
			theirs.append_array(grps[g].get("ids", []).map(func(x): return int(x)))
	for x in Lead.search(_battle.get_or_add("search", {}), ws[0].get("units"), ours, theirs, _battle["goals"].values()[0], t):
		_api.log_info("gc_campaign: %d goes for the trench at %s: %s" % [x[0], x[1], c.call("order", x[0], x[1], true, false)])

func _officers_work(raw: Dictionary) -> void:
	## Trenches of both sides, and our reserve while the officers command.
	var o = _battle["officers"]
	var mine: bool = _battle.get("mine", true)
	for line in _battle["scouts"].tick(_api.get_game(), _battle["order"], not mine, float(raw["t"])):
		_api.log_info("gc_campaign: " + line)
	var taken: bool = raw["objectives"].any(func(x): return not x["optional"] and x["state"] == "done")
	for name in o.tick(_api.get_game(), _battle["order"], mine, taken):
		_api.log_info("gc_campaign: a trench is staked: " + name)
	var rear = _battle.get("rear")
	if mine or not _battle.has("men_start"):
		return
	var ours: Array = raw["units"].filter(func(u): return int(u["side"]) == 0 and int(u["men"]) > 0)
	var men: int = ours.reduce(func(n, u): return n + int(u["men"]), 0)
	var type := str(_battle["order"].get("type", ""))
	var cars: bool = raw["units"].any(func(u): return int(u["side"]) == 0 and int(u["kind"]) in [5, 6] and int(u["hulls"]) > 0)
	if cars:
		_battle["had_cars"] = true
	var bare: bool = type == "take" and not taken and not cars and _battle.get("had_cars", false) and (rear == null or rear.held().is_empty())
	_battle["finish"]["spent"] = bare and o.no_cars_to_call(rear)
	if rear == null:
		return
	var id: String = "" if _battle["finish"].has("beaten") else o.call_up(rear, float(raw["t"]), men, int(_battle["men_start"].get("BLUE", 0)), type, bare)
	if id != "":
		_api.log_info("gc_campaign: the officers call " + id)
	_send_the_called(type, float(raw["t"]), taken)
	if not rear.held().is_empty() and not ours.is_empty():
		# To where our men are now.
		var alive := ours.map(func(u): return u["id"])
		var places: Array = _mission_system()[0].get("units").filter(func(u): return int(u.get("id")) in alive and u.get("pos") is Vector2).map(func(u): return u.get("pos"))
		var c = _api.get_game().get("campaign")
		if not places.is_empty() and c is Object and c.has_method("deploy_reserve_at"):
			c.call("deploy_reserve_at", places.reduce(func(a, p): return a + p, Vector2.ZERO) / places.size())

func _send_the_called(type: String, t: float, taken: bool) -> void:
	## The mission's orders reach only its own groups; whoever was called stands where he got off. In an attack he goes in after the others (gc_lead.called).
	var ws = _mission_system()
	var c = _api.get_game().get("campaign")
	if type != "take" or ws == null or not ws[1].get("grps") is Dictionary or not (c is Object) or not c.has_method("order") or _battle["goals"].is_empty():
		return
	var known := {}
	for g in ws[1].get("grps").values():
		for id in g.get("ids", []):
			known[int(id)] = true
	var goal: Vector2 = _battle["goals"].values()[0]
	var sent: Dictionary = _battle.get_or_add("sent", {})
	var ours: Array = ws[0].get("units").filter(func(u): return int(u.get("side")) == 0 and not known.has(int(u.get("id"))) and u.get("pos") is Vector2 \
			and not (u.get("men").is_empty() and u.get("hulls").is_empty()))
	var Lead = load(MOD_DIR + "core/gc_lead.gd")
	var line := Vector2.INF
	var zone = _battle["mission"].get("names", {}).get("FIRE LINE", {}).get("zone")
	if zone is Array and not taken:
		line = Vector2(zone[0], zone[1])
		if Lead.against_tanks(_battle["mission"]):          # out of their reach
			line = goal + (line - goal).normalized() * Lead.GATHER
	var to: Dictionary = Lead.called(_battle.get_or_add("called", {}), ours, goal, line, t, not _battle["rear"].held().is_empty())
	for u in ours:
		var id := int(u.get("id"))
		var before: Dictionary = sent.get(id, {})
		var now_in: bool = to[id] == goal and before.has("in") and not before["in"]          # the word to go in does not wait
		if goal.distance_to(u.get("pos")) < 60.0 or not now_in and (int(u.get("order")) != 0 or Time.get_ticks_msec() < int(before.get("again", 0))):
			continue
		if to[id] != goal and u.get("pos").distance_to(to[id]) < 40.0:          # he waits there
			sent[id] = {"in": false}
			continue
		sent[id] = {"again": Time.get_ticks_msec() + 20000, "in": to[id] == goal}
		_api.log_info("gc_campaign: %d of the reserve %s from %d m: %s" % [id, "goes in" if to[id] == goal else "gathers", goal.distance_to(u.get("pos")), c.call("order", id, to[id], true, false)])

func _watch_rear() -> void:
	var rear = _battle.get("rear")
	if rear == null or Time.get_ticks_msec() < int(_battle.get("rear_at", 0)):
		return
	_battle["rear_at"] = Time.get_ticks_msec() + 200
	rear.pulse()
	if rear.refused != "":
		rear.refused = ""
		_hint.text = load(MOD_DIR + "core/gc_text.gd").t("Your armies here have none of these left.")
		_hint.visible = true
		_hint_until = Time.get_ticks_msec() + 4000
	elif _hint.visible and rear.full and not _battle.get("told_full", false):
		return          # one word at a time: who commands comes first
	elif rear.full and not _battle.get("told_full", false) and not _officers_lead():
		_hint.text = load(MOD_DIR + "core/gc_text.gd").t("The field is full. More can be called when losses make room.")
		_hint.visible = true
		_hint_until = Time.get_ticks_msec() + 8000
	_battle["told_full"] = rear.full and not _officers_lead()

func _say_who_leads() -> void:
	_hint.text = load(MOD_DIR + "core/gc_text.gd").t("The officers are in command. To give orders, press the button above.")
	_hint.visible = true
	_hint_until = Time.get_ticks_msec() + 4000

func _process(_delta: float) -> void:
	if _curtain == null:                # the windows are not built yet
		return
	if _phase in ["battle", "match", "leaving"]:          # nothing of ours lies over the game's own menu
		_layer.visible = not load(MOD_DIR + "ui/gc_pause.gd").is_open(_api.get_game())
	if _phase in ["battle", "match"] and _battle.has("looked") and not _curtain.up and _menu_up():
		_curtain.back(_battle.get("title", ""))
	if _phase == "battle":
		_fold_card()
		_watch_rear()
	if _hint.visible and Time.get_ticks_msec() > _hint_until:
		_hint.visible = false
	## While the officers lead, the player only watches: whatever he picks is let go at once, and without anybody picked Defilade takes
	## no order. The camera, the pause and the speed are not touched.
	if not _officers_lead():
		return
	var g = _api.get_game()
	var c = g.get("command") if g else null
	if not (c is Object) or not c.has_method("select_units"):
		return
	if c.get("selected_men").is_empty() and c.get("selected_vehicles").is_empty():
		return
	c.call("select_units", [], [], false)
	_say_who_leads()

func _countries(b: Dictionary) -> Array:
	## [the player's country, the enemy's]
	var ours: String = b.get("player", campaign.player)
	return [ours, b["defender"] if ours == b["attacker"] else b["attacker"]]

func _foot_away(war) -> float:
	for place in _battle["goals"]:
		return load(MOD_DIR + "core/gc_lead.gd").foot_away(war.get("units"), _battle["goals"][place])
	return INF

func _take_command(mine: bool) -> void:
	if _phase == "match":
		_lead_match(mine)
		return
	## Full control in every battle: without it the game's general of our side sends the squads off to points a kilometre away.
	## The player commands from the first second; handed over to the officers (gc_lead.gd), everybody gets his order anew.
	_battle["mine"] = mine
	_battle["finish"]["since"] = float(_battle.get("t", 0.0))
	for s in _battle["plan"]:
		s.erase("given")
	_lead.text = load(MOD_DIR + "core/gc_text.gd").t("You are in command. Hand over to the officers" if mine else "The officers are in command. Take over")
	_hint.visible = false
	var g = _api.get_game()
	var c = g.get("campaign") if g else null
	if c is Object and c.has_method("set_full_control"):
		c.call("set_full_control", true)

func _plate(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.border_color = Color("ffe08a")
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = 12.0
	s.content_margin_right = 12.0
	s.content_margin_top = 4.0
	s.content_margin_bottom = 4.0
	return s

func _wait_for_them() -> void:
	## Before a defence: the button for whoever is ready, until they are near.
	var left: float = Prep.first_wave(_battle["mission"]) - Prep.ALERT - float(_battle.get("t", 0.0))
	var on: bool = Prep.has(_battle["order"]) and left > 0.0
	if _battle.get("hurry", false) and not on:
		_hurry(false)
	_ready_for.visible = on
	if on:
		_ready_for.text = load(MOD_DIR + "core/gc_text.gd").t("Stop, more time is needed" if _battle.get("hurry", false) else "Ready: let them come")

func _hurry(on: bool) -> void:
	## The whole field runs faster, so the spades and the clock of the mission stay together.
	if on == bool(_battle.get("hurry", false)):
		return
	_battle["hurry"] = on
	if on:
		_battle["pace"] = Engine.time_scale        # the player may have set his own
	var pace := maxf(1.0, float(_battle.get("pace", 1.0)))
	Engine.time_scale = maxf(Prep.RUN, pace) if on else pace

func _show_panels() -> void:
	## The START button of Defilade's own menu turns the panels of a battle on; a match started past it keeps them hidden.
	var g = _api.get_game()
	var hud = g.get("hud") if g else null
	if hud is Object and "ui_on" in hud:
		hud.set("ui_on", true)
	else:
		_api.log_warn("gc_campaign: no hud.ui_on in this version of Defilade, the panels of the battle stay hidden")

func _give_up() -> void:
	## Two presses: the first one asks, and the question goes away by itself.
	var tx = load(MOD_DIR + "core/gc_text.gd")
	if _battle.get("asked", false):
		_battle["given_up"] = true
		_quit.visible = false
		return
	_battle["asked"] = true
	_quit.text = tx.t("Leave the field? The battle is lost")
	_later(6.0, func():
		_battle.erase("asked")
		_quit.text = tx.t("Withdraw the troops" if _battle.get("match", false) else "End the battle"))

const CARD_FIRST := 14000       # milliseconds: long enough to read two lines after DefiladeSE takes its own line away (5.5 s over the title)
const CARD_AGAIN := 15000

func _task_card() -> void:
	## Defilade hangs its card with the tasks over the middle of the field for the whole battle. It shows at the start, then a button brings it back.
	var tx = load(MOD_DIR + "core/gc_text.gd")
	for n in _api.get_game().find_children("MissionCard", "", true, false):
		if n is Control:
			_battle["paper"] = n
			_battle["card_until"] = Time.get_ticks_msec() + CARD_FIRST
			_task.text = tx.t("Tasks")
			_task.visible = true
			if tx.lang != "en":
				_battle["card"] = load(MOD_DIR + "ui/gc_task_card.gd").lay(n, str(_battle["order"].get("title", "")), _battle["tasks"])
			return
	_api.log_warn("gc_campaign: Defilade's task card is not there")

func _card_open() -> bool:
	return Time.get_ticks_msec() < int(_battle.get("card_until", 0))

func _fold_card() -> void:
	var paper = _battle.get("paper")
	if is_instance_valid(paper):
		paper.modulate.a = 1.0 if _card_open() else 0.0
		_task.position = Vector2(_lead.position.x + _lead.size.x + 8.0, 11)

func _name_men() -> void:
	## Every man gets a name of the country he fights for, once; new ones come with every wave.
	var Names = load(MOD_DIR + "core/gc_names.gd")
	for n in _bodies:
		var team = n.get("team")
		if not team is int or team < 0 or team > 1:
			continue
		var crew = n.get("crew") if "crew" in n else null       # units/vehicle_crew.gd: the men inside a machine have no body of their own
		var records: Array = crew.get("records") if crew is Object and "records" in crew else []
		if "record" in n:
			records = records + [n.get("record")]
		for rec in records:
			if rec is Object and "first" in rec and "last" in rec and not rec.has_meta("gc_named"):
				var name: Array = Names.of(_battle["sides"][team], int(rec.get("id")))
				rec.set("first", name[0])
				rec.set("last", name[1])
				rec.set_meta("gc_named", true)

func _mark_goals() -> void:
	## The task card says "Take DNIPRO", but the field itself does not show where that is: its name stands over the place.
	var g = _api.get_game()
	var c = g.get("campaign") if g else null
	if not (c is Object) or not c.has_method("camera_front") or not g.has_method("camera_focus"):
		return
	var here: Vector2 = c.call("camera_front")
	var focus: Vector3 = g.call("camera_focus")
	for place in _battle["goals"]:
		var p: Vector2 = _battle["goals"][place] - here
		var l := Label3D.new()
		l.text = "%s\n▼" % load(MOD_DIR + "core/gc_text_field.gd").place(place)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		l.font_size = 64
		l.outline_size = 16
		l.pixel_size = 0.06
		l.modulate = Color(1.0, 0.86, 0.5)
		c.add_child(l)          # goes away with the match
		l.global_position = Vector3(focus.x + p.x, focus.y + 1.0, focus.z + p.y)

func _leave_match() -> void:
	_phase = "leaving"
	if not _curtain.up:
		_curtain.back(_battle.get("title", ""))
		await get_tree().process_frame
		await get_tree().process_frame
	_mark("the field is left")
	_ready_for.visible = false
	_quit.visible = false
	_lead.visible = false
	_task.visible = false
	_news.visible = false
	if _veil != null:
		_veil.queue_free()
		_veil = null
	if _battle.get("dark", false):
		load(MOD_DIR + "ui/gc_match_sky.gd").day_again()
	Engine.time_scale = 1.0
	_to_menu(func(): _finish_battle(_battle.get("result", {})))

func _to_menu(then: Callable) -> void:
	var g = _api.get_game()
	if g and g.has_method("leave_match") and not _menu_up():
		g.call("leave_match")
		_api.log_info("gc_campaign: leave_match called")
	_later(4.0, func():
		var shown := false
		for n in _menu_nodes():
			shown = shown or n.visible
		if not shown and g and g.has_method("_quit_to_tester_menu"):
			g.call("_quit_to_tester_menu")
			_api.log_info("gc_campaign: _quit_to_tester_menu called")
		then.call()
		if _phase == "menu":
			_curtain.lift())

func _book_battle(result: Dictionary) -> void:
	## The outcome goes into the campaign and its save while the field is still on the screen: if Defilade falls on the way out, it stands.
	if _battle.get("booked", false):
		return
	_battle["booked"] = true
	if _journal != null:
		_journal.battle_end(result)
	if result.is_empty():
		campaign.auto_resolve_pending()
	else:
		result["ground"] = {} if _battle.get("match", false) else _ground()       # another field, made by another generator
		if campaign.submit_result(_battle["region"], result):
			var sd = campaign.sim.showdown
			load(MOD_DIR + "ui/gc_thanks.gd").fought(bool(sd.GRADES.get(str(sd.last.get("grade", "")), {}).get("good", false)))
	_last = result
	_save()

func _finish_battle(result: Dictionary) -> void:
	_book_battle(result)
	_drop_match()
	_lead.position = Vector2(520, 11)
	_quit.position = Vector2(384, 11)
	_news.position = Vector2(520, 74)
	_hint.position = Vector2(520, 52)
	load(MOD_DIR + "ui/gc_rear.gd").show_again(_battle.get("hidden", {}))
	load(MOD_DIR + "ui/gc_rear.gd").room_back(int(_battle.get("room", 0)))
	_battle = {}
	_layer.visible = true
	_quit.visible = false
	_lead.visible = false
	_task.visible = false
	_news.visible = false
	_hint.visible = false
	_phase = "menu"
	_save()
	if _journal != null:
		_journal.listen(false)
	_mark("back to the map")
	_drop_old_menus()
	_open(true)
	_api.log_info("gc_campaign: back on the map, turn %d" % campaign.world.turn)

# ------------------------------------------------------------------ tick & automation

func _tick() -> void:
	if campaign == null:
		return
	if _journal != null:
		_journal.tick(Time.get_ticks_msec(), "loading" if _phase in ["battle", "match"] and not _battle.has("looked") else _phase)
		_journal.week(campaign, load(MOD_DIR + "core/gc_text.gd").lang)
	_read_auto()
	if _phase == "battle":
		_watch_battle()
	elif _phase == "match":
		_watch_match()
	elif _phase == "menu" and _root != null:
		_door()
		_automate()
	if bool(_auto.get("shots", false)):
		_shot()
	_status()

func _read_auto() -> void:
	var p := OUT + "/auto.json"
	if not OS.has_environment("GC_TEST") or not FileAccess.file_exists(p):          # our own test runs set it: a file left behind never takes a player's battle from him
		_auto = {}
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	_auto = d if d is Dictionary else {}
	# Automated runs are silent even if the game was started with sound; a normal launch keeps it.
	var bus := AudioServer.get_bus_index("Master")
	if bus >= 0 and AudioServer.is_bus_mute(bus) != (not _auto.is_empty()):
		AudioServer.set_bus_mute(bus, not _auto.is_empty())

func _automate() -> void:
	if _auto.is_empty():
		return
	if bool(_auto.get("open", false)) and not _root.visible:
		_open(true)
		return
	if not campaign.world.pending_battles.is_empty():
		if bool(_auto.get("fight", false)) and _tactical:
			_fight_next()
		else:
			_resolve_pending()
		return
	var turns := int(_auto.get("turns", 0))
	if turns > 0 and campaign.world.winner == "":
		_root.campaign = campaign
		campaign.advise()
		_end_turn()
		_auto["turns"] = turns - 1
		_write("auto.json", _auto)

func _shot() -> void:
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(OUT + "/shots")
	_shot_n += 1
	if _shot_n % 5 != 1:
		return
	img.resize(img.get_width() / 2, img.get_height() / 2)
	img.save_jpg(OUT + "/shots/shot_%03d.jpg" % (_shot_n / 5), 0.8)
