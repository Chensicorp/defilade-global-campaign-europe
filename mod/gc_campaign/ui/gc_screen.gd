extends Control
## The campaign screen: territory map + side panel with turn controls.
## Shared by the DefiladeSE mod (main.gd, over the game's menu) and the standalone launch
## in stock Godot (ui/gc_standalone.gd). Knows nothing about Defilade.
##
## Battles: when `tactical` is false (default) every battle is auto-resolved by the core.
## When true, the player's battles wait and FIGHT THE BATTLE emits fight_requested.

signal fight_requested(battle: Dictionary)
signal close_requested
signal film_requested(looks: Array)  # the player wants the strikes filmed on his computer (main.gd, ui/gc_film.gd)
signal changed                       # after every turn / battle / new campaign (owner may save)

const Tx := preload("../core/gc_text.gd")
const Lang := preload("../core/gc_lang.gd")
const Retell := preload("../core/gc_retell.gd")
const MapView := preload("gc_map_view.gd")
const Look := preload("gc_style.gd")
const Say := preload("gc_say.gd")
const Faces := preload("gc_faces.gd")
const Cabinet := preload("gc_cabinet.gd")
const Start := preload("gc_start.gd")
const Difficulty := preload("../core/gc_difficulty.gd")
const Saves := preload("../core/gc_saves.gd")
const Guide := preload("gc_guide.gd")
const Thanks := preload("gc_thanks.gd")
const CrashNote := preload("gc_crash_note.gd")
const ArmyBar := preload("gc_army_bar.gd")
const CommandDesk := preload("gc_command_desk.gd")
## Inks of the side panel (bbcode).
static var RED: String:
	get: return Look.hex("RED", "#a01c14")
static var GREEN: String:
	get: return Look.hex("GREEN", "#1f5a24")
static var BROWN: String:
	get: return Look.hex("HEAD", "#572b12")
static var GREY: String:
	get: return Look.hex("FAINT", "#5c4f3d")
static var PEN: String:
	get: return Look.hex("PEN", "#1a3d80")

var campaign = null                  # core/gc_campaign.gd
var data_dir := ""                   # for NEW CAMPAIGN
var player := "WEST"
var tactical := false
var scenario := "world2026/scenario_crisis2027.json"   # under data_dir
var show_close := true
var orders: Array:                   # recruits for the end of the week; they live in the campaign and are saved with it (gc_campaign.queue)
	get:
		return campaign.queue() if campaign != null else []
	set(v):
		if campaign != null:
			campaign.queue().assign(v.duplicate())
var hand := []                       # ids of the armies the player has picked; their orders are in core/gc_command.gd
var last_battle := {}
var _said := ""                      # the answer to the last button of the side panel, until the week or the choice changes
var turn_news := []                  # log entries of the last turn (the panel's "this turn" block)

var _map = null
var _info: RichTextLabel = null
var _lit := ""      # the region an event or a strike showed by itself: nobody chose it, so the heading stays ours and no army moves from it
var _portrait: Control = null    # leader of the selected region's owner (or the player's), when a photo exists
var _title: Label = null
var _photo_cache := {}
var _hover: Label = null
var _bar = null                      # the armies in hand (gc_army_bar.gd)
var _guide = null                    # the notes of the first weeks (gc_guide.gd)
var _crash = null                    # after a session that broke off: the file for the author (gc_crash_note.gd)
var _thanks = null                   # the request for an opinion of the mod, once after the first won battle (gc_thanks.gd)
var can_film := false                # the map runs inside Defilade: the clips of the strikes can be filmed
var start_due := false               # nobody has chosen a campaign yet: the first screen opens before anything else
var _buttons := {}
var _folder: Panel = null
var _side: Control = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var cf := ConfigFile.new()
	if cf.load(Tx.cfg) == OK:
		news_mode = str(cf.get_value("ui", "news", news_mode))
		if not news_mode in NEWS_MODES:
			news_mode = "all"
		strike_clips = bool(cf.get_value("ui", "strike_clips", strike_clips))
	if not (get_parent() is Control):
		# Under a Window or CanvasLayer anchors have nothing to follow: track the viewport.
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		_fit()
		get_viewport().size_changed.connect(_fit)
	Look.set_night(bool(Tx.kept("night", false)))
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.06, 0.07)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	_map = MapView.new()
	_map.anchor_right = 1.0
	_map.anchor_bottom = 1.0
	_map.offset_right = -360
	_map.region_clicked.connect(_on_region)
	_map.region_hovered.connect(_on_hover)
	_map.army_clicked.connect(_on_army)
	_map.region_ordered.connect(order_to)
	_map.legend_moved.connect(func(): refresh())
	add_child(_map)
	_bar = ArmyBar.new()
	_bar.anchor_top = 1.0
	_bar.anchor_bottom = 1.0
	_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bar.offset_left = 8
	_bar.offset_top = -38
	_bar.offset_bottom = -38
	_bar.texture = func(path): return _texture(path)
	_bar.picked.connect(_on_army)
	_bar.asked.connect(_on_bar)
	_bar.front_chosen.connect(_on_front)
	_bar.resized.connect(func(): _place_guide.call_deferred())
	add_child(_bar)
	_hover = Label.new()
	_hover.position = Vector2(12, 8)
	_hover.add_theme_color_override("font_color", Color(1, 1, 1, 0.9))
	_hover.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	_hover.add_theme_constant_override("outline_size", 5)
	add_child(_hover)
	_guide = Guide.new()
	_guide.anchor_top = 1.0
	_guide.anchor_bottom = 1.0
	_guide.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_guide.offset_left = 12
	_guide.offset_top = -44
	_guide.offset_bottom = -44
	_guide.moved.connect(func():
		changed.emit()
		refresh())
	add_child(_guide)
	_thanks = Thanks.new()
	_thanks.anchor_top = 1.0
	_thanks.anchor_bottom = 1.0
	_thanks.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_thanks.offset_left = 12
	add_child(_thanks)
	_crash = CrashNote.new()
	_crash.anchor_top = 1.0
	_crash.anchor_bottom = 1.0
	_crash.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_crash.offset_left = 12
	_crash.closed.connect(refresh)
	add_child(_crash)
	var folder := Panel.new()            # the player's notebook beside the map
	_folder = folder
	folder.anchor_left = 1.0
	folder.anchor_right = 1.0
	folder.anchor_bottom = 1.0
	folder.offset_left = -360
	add_child(folder)
	var side := VBoxContainer.new()
	_side = side
	side.anchor_left = 1.0
	side.anchor_right = 1.0
	side.anchor_bottom = 1.0
	side.offset_left = -350
	side.offset_right = -10
	side.offset_top = 10
	side.offset_bottom = -10
	folder.add_child(side)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	side.add_child(top)
	_portrait = Look.photo(top, null, 118.0, -2.5)
	_portrait.clip = true
	_title = Label.new()
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD
	_title.add_theme_font_override("font", Look.font("head"))
	_title.add_theme_font_size_override("font_size", 17)
	top.add_child(_title)
	_info = RichTextLabel.new()
	_info.bbcode_enabled = true
	_info.meta_clicked.connect(func(m): _follow(str(m)))
	_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_info.scroll_following = false
	_info.add_theme_font_size_override("normal_font_size", 14)
	_info.add_theme_font_size_override("bold_font_size", 14)
	side.add_child(_info)
	# Turn controls full width, everything else in two compact columns.
	for spec in [["fight", "FIGHT THE BATTLE", func(): open_battle()],
			["resolve", "AUTO-RESOLVE BATTLES", resolve_pending], ["turn", "END TURN", end_turn]]:
		_add_button(side, spec)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	side.add_child(grid)
	for spec in [["advisor", "AUTO ORDERS (AI ADVISOR)", advisor], ["diplomacy", "DIPLOMACY & AGENTS", open_diplomacy],
			["armies", "ARMIES AND FRONTS", open_fronts],
			["offensive", "MILITARY OPERATIONS", open_offensives], ["strike", "STRIKES", open_strikes], ["supply", "SUPPLY", open_supply],
			["forces", "MEN AND MACHINES", open_forces], ["politics", "POLITICS", open_politics], ["staff", "GENERAL STAFF", open_staff], ["europe", "COMMON STAFF", open_europe],
			["posture", "ECONOMY", open_economy], ["focus", "PROGRAMME", open_focus],
			["recruit", "RECRUIT IN SELECTED", recruit], ["build", "CONSTRUCTION", open_works],
			["aid", "AID", cycle_aid], ["clear", "CLEAR ORDERS", clear_orders],
			["new", "NEW CAMPAIGN", choose_country], ["saves", "SAVED GAMES", open_saves], ["credits", "CREDITS", show_credits],
			["night", "DARK THEME", toggle_night],
			["lang", "English", toggle_lang], ["news", "NEWS", cycle_news],
			["close", "BACK TO DEFILADE", func(): close_requested.emit()]]:
		_add_button(grid, spec)
	_buttons["lang"].text = Tx.LANGS[Tx.next_lang()]
	_dress()
	refresh()

func _add_button(parent: Control, spec: Array) -> void:
	var b := Button.new()
	b.set_meta("key", spec[1])
	b.text = Tx.t(spec[1])
	b.clip_text = true
	b.add_theme_font_size_override("font_size", 13)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 28)
	b.pressed.connect(spec[2])
	parent.add_child(b)
	_buttons[spec[0]] = b

func toggle_night() -> void:
	## Dark paper and light ink for every window, or back; the choice is kept.
	Look.set_night(not Look.night)
	Tx.keep("night", Look.night)
	_dress()
	refresh()

func _dress() -> void:
	## The clothes of the parts that stay on the screen; windows dress themselves when they open.
	_folder.add_theme_stylebox_override("panel", Look.paper("folder", Look.EDGE, 0, 10))
	_side.theme = Look.theme()
	_title.add_theme_color_override("font_color", Look.HEAD)
	_info.add_theme_stylebox_override("normal", Look.paper("sheet", Look.EDGE, 10, 3))
	_bar.dress()
	_guide.dress()
	_thanks.dress()
	_crash.dress()
	if _supply != null:
		_supply.dress()              # the only desk that leaves the button of the theme free
	_buttons["night"].set_meta("key", "LIGHT THEME" if Look.night else "DARK THEME")
	_buttons["night"].text = Tx.t(str(_buttons["night"].get_meta("key")))

func toggle_lang() -> void:
	set_lang(Tx.next_lang())

func set_lang(to: String) -> void:
	## Another language: labels, the log from now on, region and country names.
	Tx.lang = to
	Tx.keep("lang", to)
	for k in _buttons:
		_buttons[k].text = Tx.t(str(_buttons[k].get_meta("key")))
	_buttons["lang"].text = Tx.LANGS[Tx.next_lang()]
	if campaign != null:
		campaign.relabel()
	_map.queue_redraw()
	refresh()

func _fit() -> void:
	position = Vector2.ZERO
	size = get_viewport().get_visible_rect().size

func set_campaign(c) -> void:
	if _supply != null:
		_supply._close()
	if c != campaign:                 # nothing on the desk belongs to the campaign before
		turn_news = []
		news_queue = []
		strike_queue = []
		report_queue = []
		_reported = {}
		_battle_seen = ""
		_lit = ""
		_said = ""
		if _map != null:
			_map.selected = ""
	campaign = c
	hand = []
	if is_inside_tree():
		refresh()

# ------------------------------------------------------------------ actions

func country_choices() -> Array:
	## [id, name, colour] of every country of the scenario, by name (for the NEW CAMPAIGN picker).
	var out := []
	var Campaign = load(get_script().resource_path.get_base_dir().path_join("../core/gc_campaign.gd"))
	var d = Campaign.read_scenario(data_dir, scenario) if data_dir != "" else null
	if d is Dictionary:
		for f in d.get("factions", {}):
			var fd: Dictionary = d["factions"][f]
			var known: Dictionary = campaign.world.factions.get(f, {}) if campaign != null else {}
			out.append([f, str(known.get("name", fd.get("name", f))), Color(str(fd.get("color", "#ffffff")))])
	out.sort_custom(func(a, b): return a[1] < b[1])
	return out

func choose_country() -> void:
	## Pick the country to play, then start a new campaign with it.
	if _event_dlg != null or data_dir == "":
		return
	var win = Start.new()
	_event_dlg = win
	add_child(win)
	win.setup(campaign, player, _map._geo, func(path): return _texture(path))
	win.closed.connect(func():
		if start_due and under_way() and not win.to_saves:      # the player goes on with the campaign he had
			start_due = false
			Tx.keep("started", true)
		_card_closed())
	win.saves_wanted.connect(open_saves)
	win.language.connect(func(l):
		set_lang(l)
		win.choices = country_choices())
	win.power_chosen.connect(func(id, ruler, goal, seed):
		start_due = false
		Tx.keep("started", true)
		player = id
		new_power(seed, ruler, goal))
	win.data_dir = data_dir
	win.chosen.connect(func(id, book):
		start_due = false
		Tx.keep("started", true)
		player = id
		new_campaign(int(Time.get_unix_time_from_system()) % 100000, book))
	win.begin(country_choices(), under_way())

func show_land() -> void:
	_map.campaign = campaign
	_map.show_land(player)

func under_way() -> bool:
	## A campaign there is a point in going back to.
	return campaign != null and (int(campaign.world.turn) > 1 or campaign.world.factions.get(player, {}).get("aim", {}).has("told"))

func _cabinet():
	## A small window over the map (gc_cabinet.gd).
	var win = Cabinet.new()
	add_child(win)
	win.setup(campaign, player, _map._geo, func(path): return _texture(path))
	win.changed.connect(func():
		changed.emit()
		refresh())
	win.strike_launched.connect(_on_strike)
	if _event_dlg == null:
		_event_dlg = win
		win.closed.connect(_card_closed)
	return win

func new_campaign(seed: int, book := "") -> void:
	## The campaign before stays in the list of the saves.
	var Campaign = load(get_script().resource_path.get_base_dir().path_join("../core/gc_campaign.gd"))
	var c = Campaign.new()
	c.new_game(data_dir, scenario, seed, player, "", book)
	_switch(c)
	open_intro()

func new_power(seed: int, ruler: int, goal: String) -> void:
	## The game of its own (core/gc_power.gd): the ruler is one of the three the first screen has shown.
	var Campaign = load(get_script().resource_path.get_base_dir().path_join("../core/gc_campaign.gd"))
	var c = Campaign.new()
	c.new_power(data_dir, seed, player, ruler, goal)
	_switch(c)
	_next_card()

func open_saves() -> void:
	## Every campaign and every save: load, save under a name, delete (gc_cabinet.gd).
	if _event_dlg != null or campaign == null:
		return
	var win = _cabinet()
	win.open_saves(not start_due)
	win.load_wanted.connect(load_saved)

func load_saved(path: String) -> void:
	var Campaign = load(get_script().resource_path.get_base_dir().path_join("../core/gc_campaign.gd"))
	var c = Campaign.new()
	if not Saves.open(c, path, data_dir):
		refresh()          # Saves.note tells why
		return
	start_due = false
	Tx.keep("started", true)
	player = c.player
	_switch(c)

func _switch(c) -> void:
	if campaign != null and campaign.slot != "":
		Saves.keep(campaign)
	c.tactical_battles = tactical
	set_campaign(c)
	last_battle = {}
	_map.show_land(player)
	changed.emit()

func _is_side_movement(f: String) -> bool:
	return str(campaign.world.factions.get(f, {}).get("movement", "")) != ""

func open_intro() -> void:
	## The story so far (prologue.json and the American line), shown when a campaign starts.
	if campaign == null or campaign.sim.events.intro().is_empty():
		return
	if _event_dlg != null:
		_event_dlg.queue_free()
	_battle_window().open_story(campaign.sim.events.intro())

func end_turn() -> Dictionary:
	if campaign == null or campaign.phase != campaign.Phase.ORDERS:
		return {}
	campaign.tactical_battles = tactical
	var log_from: int = campaign.world.log.size()
	var week: Array = orders.duplicate()
	orders = []
	var rep: Dictionary = campaign.step(week)
	_bar.says = ""
	_said = ""
	_bar.sending = false
	if not tactical and campaign.phase == campaign.Phase.BATTLES:
		campaign.auto_resolve_pending()
	turn_news = campaign.world.log.slice(log_from)
	queue_news(turn_news)
	queue_strikes(turn_news)
	queue_reports()
	changed.emit()
	refresh()
	return rep

func resolve_pending() -> void:
	campaign.auto_resolve_pending()
	changed.emit()
	refresh()

func advisor() -> void:
	var before: int = orders.size() + campaign.sim.command.ordered(player)
	campaign.advise()
	var more: int = orders.size() + campaign.sim.command.ordered(player) - before
	_said = Say.pick("Штаб отдал приказов: %d. Их можно изменить до конца хода.", "The staff has given orders: %d. You can change them until the end of the turn.") % more if more > 0 else Say.pick("Штабу нечего добавить: у всех армий есть приказы или им лучше стоять на месте.", "The staff has nothing to add: every army has its orders or does better to stay where it is.")
	changed.emit()
	refresh()

func recruit() -> void:
	if _map.selected == "" or not campaign.can_queue_recruits(_map.selected)["ok"]:
		return
	orders.append({"kind": "recruit", "faction": player, "region": _map.selected, "units": campaign.recruit_package(_map.selected), "into": _recruits_go()})
	_said = Say.pick("Набор назначен: %s. Новобранцы придут в конце недели.", "Recruiting ordered: %s. The recruits will come at the end of the week.") % campaign.world.regions[_map.selected]["name"]
	changed.emit()
	refresh()

func _recruits_go() -> String:
	## Into the army in hand when it stands in the chosen region, otherwise they are an army of their own.
	for id in hand:
		if campaign.world.armies[id]["region"] == _map.selected:
			return id
	return "new"

func clear_orders() -> void:
	## This week's recruits, marches and attacks off the march. Operations under preparation are called off at the headquarters.
	orders = []
	campaign.sim.command.clear(player)
	_bar.says = ""
	_said = Say.pick("Приказы этой недели отменены.", "This week's orders are cancelled.")
	changed.emit()
	refresh()

func select(id: String) -> void:
	_lit = ""
	_said = ""
	_map.selected = id
	var here: Array = campaign.world.armies_in(id, player) if id != "" else []
	hand = [here[0]["id"]] if here.size() == 1 else []
	_bar.says = ""
	_bar.sending = false
	refresh()

func _on_region(id: String) -> void:
	if _bar.sending and _supply == null:
		order_to(id)
	else:
		select(id)          # with the supply desk open a click only shows the region

func _on_army(id: String, more: bool) -> void:
	## A counter on the map or a card in the bar.
	if _supply != null:
		select(campaign.world.armies[id]["region"])
		return
	if more and id in hand and hand.size() > 1:
		hand = hand.filter(func(x): return x != id)
	elif more:
		hand = hand.filter(func(x): return x != id) + [id]
	else:
		hand = [id]
	_lit = ""
	_map.selected = campaign.world.armies[id]["region"]
	_bar.says = ""
	_bar.sending = false
	refresh()

func order_to(id: String) -> void:
	## The armies in hand go there: a march through our land, or the choice of how to attack.
	_bar.sending = false
	_map.preview = {}
	if _supply != null or _event_dlg != null or campaign.phase != campaign.Phase.ORDERS:
		return
	if hand.is_empty():
		_hover.text = Say.pick("Сначала выберите армию: щёлкните её фишку на карте", "First choose an army: click its counter on the map")
		return
	var K = campaign.sim.command
	var ways := {}
	for a in hand:
		ways[a] = K.way_to(campaign.world.armies[a], id)["kind"]
	if ways.values().any(func(x): return x in ["attack", "land", "plan"]):
		_command_window().open_attack(hand.duplicate(), id)
		return
	var said := []
	for a in hand:
		if campaign.world.armies[a]["region"] != id:
			var r: Dictionary = K.march(a, id)
			said.append(str(r["text"]) if r["ok"] else "%s: %s" % [K.title_of(a), str(r["text"])])
	_bar.says = Say.pick("Войска уже здесь", "The troops are already here") if said.is_empty() else "; ".join(said.slice(0, 3))
	changed.emit()
	refresh()

func _on_bar(what: String) -> void:
	var K = campaign.sim.command
	match what:
		"send":
			_bar.sending = not _bar.sending
			_bar.says = ""
		"stop":
			for id in hand:
				_bar.says = K.halt(id)["text"]
			if hand.size() > 1:
				_bar.says = Say.pick("Войска остаются на месте", "The troops stay where they are")
			changed.emit()
		"split":
			if _event_dlg == null:
				var win = _command_window()
				win.split_made.connect(func(id):
					hand = [id]
					_bar.says = Say.pick("Создана новая армия: %s", "A new army has been formed: the %s") % K.title_of(id))
				win.open_split(hand[0])
			return
		"join":
			var r: Dictionary = K.join(hand)
			_bar.says = r["text"]
			if r["ok"]:
				hand = [r["id"]]
			changed.emit()
		"plan":
			_plan_with(_map.selected, hand.duplicate())
			return
		"close":
			hand = []
			_map.selected = ""
	refresh()

func _on_front(key: String) -> void:
	_bar.says = campaign.sim.command.assign(hand, key)["text"]
	changed.emit()
	refresh()

func _refresh_bar() -> void:
	## The armies in hand: cards, routes and the front they belong to.
	var w = campaign.world
	hand = hand.filter(func(id): return w.armies.has(id) and w.armies[id]["faction"] == player)
	var here := []
	if campaign.phase == campaign.Phase.ORDERS and _supply == null and w.factions.has(player):
		var sel: String = _map.selected if _map.selected != _lit else ""
		here = w.armies_of(player).filter(func(a): return a["region"] == sel or a["id"] in hand)
		here.sort_custom(func(a, b): return campaign.sim.command.number(a) < campaign.sim.command.number(b))
	if here.is_empty():
		hand = []
	_map.picked = hand
	_map.front = []
	if not hand.is_empty() and str(w.armies[hand[0]].get("front", "")) != "":
		for f in campaign.sim.command.fronts(player):
			if f["key"] == w.armies[hand[0]]["front"]:
				_map.front = f["districts"]
	_bar.campaign = campaign
	_bar.player = player
	_bar.room = maxf(400.0, _map.size.x - 36.0)
	_bar.show_armies(here, hand)
	_place_guide.call_deferred()

func _guide_left() -> float:
	## Beside the supply desk, not on it.
	return 12.0 if _supply == null else 8.0 + SupplyDesk.WIDE + 8.0

func _place_guide() -> void:
	## The bar stands on the lower edge of the map, the note of the first weeks above it.
	_bar.position.y = size.y - 38.0 - _bar.size.y
	var up: float = -44.0 - (_bar.size.y + 8.0 if _bar.visible else 0.0)
	_guide.offset_bottom = up
	_guide.offset_top = up
	if _map.legend_open:             # the open legend stands in the same corner: the note waits
		_guide.visible = false
	var left := _guide_left()
	_guide.offset_right += left - _guide.offset_left
	_guide.offset_left = left
	_thanks.offset_bottom = up
	_thanks.offset_top = up
	_crash.offset_left = left
	_crash.offset_bottom = up
	_crash.offset_top = up
	_crash.sync(campaign != null and not start_due and _supply == null and not _map.legend_open)
	if _crash.visible:               # the note of the first weeks comes back when this one is closed
		_guide.visible = false
	_thanks.sync(_corner_free() and not _crash.visible)

func tell_broken(file: String) -> void:
	_crash.report = file

func _corner_free() -> bool:
	## The request waits while the note, the legend, a desk or a battle of the week needs the player.
	return campaign != null and not start_due and _supply == null and not _map.legend_open and not _guide.visible \
		and campaign.phase == campaign.Phase.ORDERS and campaign.world.winner == ""

func _on_hover(id: String) -> void:
	_map.preview = {}
	if id == "" or campaign == null:
		_hover.text = ""
		return
	var r: Dictionary = campaign.world.regions[id]
	_hover.text = "%s  ·  %s  ·  %s%s%s" % [r["name"], _owner_name(str(r["owner"])), Tx.t(str(r["terrain"])),
		"" if r.get("supplied", true) else "  ·  " + Tx.t("CUT OFF"),
		("  ·  " + Say.pick("беспорядки", "riots")) if int(r.get("unrest", 0)) > 0 else ""]
	if hand.is_empty() or _supply != null or not campaign.world.armies.has(hand[0]) or campaign.world.armies[hand[0]]["region"] == id:
		return
	# Where the army in hand would go from here, and how long it would take.
	var a: Dictionary = campaign.world.armies[hand[0]]
	var way: Dictionary = campaign.sim.command.way_to(a, id)
	_hover.text += "\n%s: %s" % [campaign.sim.command.title(a), way["text"]]
	if way["kind"] != "":
		_map.preview = {"to": id, "path": campaign.sim.command.route(a, id)["path"] if way["kind"] == "march" and int(way["weeks"]) > 0 and campaign.world.allied(player, r["owner"]) else [a["region"], id],
			"attack": way["kind"] in ["attack", "land", "plan"], "text": way["text"]}

func _owner_name(f: String) -> String:
	return Tx.t("neutral") if f == "" else str(campaign.world.factions.get(f, {}).get("name", f))

const LOG_LINES := 8
const SHOWN_SIDES := 4
## Log kinds the player does not need (bookkeeping of the opening and the AI's routine).
const QUIET_LOG := ["recruit"]

# ------------------------------------------------------------------ panel

func refresh() -> void:
	if _info == null or campaign == null:
		return
	Tx.Coin.open = campaign.sim.power.on()
	_map.campaign = campaign
	if (not campaign.world.player_events.is_empty() or not news_queue.is_empty() or not strike_queue.is_empty() \
			or not report_queue.is_empty() or not _asking().is_empty() or not _debriefing().is_empty() or _battle_due() or _staff_due() or _aim_due() != "" or start_due or _film_due() or Saves.note != "") and _event_dlg == null and is_visible_in_tree():
		_next_card.call_deferred()
	_refresh_bar()
	_map.queue_redraw()
	var s: Dictionary = campaign.summary()
	var w = campaign.world
	var t := _aim_line()
	var season: String = ("%s, %s de %d" if Tx.lang == "es" else "%s, %s %d") % [Say.pick("Неделя %d", "Week %d") % int(s["turn"]), _month(int(s["month"])), int(s.get("year", 2026))]
	if _said != "":
		t += "[color=%s]%s[/color]\n" % [GREEN, _said]
	t += _battles_block()
	t += _region_block(_map.selected)
	t += _desk_block()
	var given: int = orders.size() + campaign.sim.command.ordered(player)
	if given > 0:
		t += "  " + Tx.t("Orders queued: %d") % given + "\n"
	t += _turn_block()
	t += "\n"
	if not w.flags.is_empty() and not campaign.sim.power.on() and not campaign.sim.staff.on(player):
		# The latest world news first (flags keep the order they were raised in), the rest counted.
		var fl: Array = w.flags.keys().filter(func(x): return Tx.flag(str(x)) != "")      # what has no words (mem_*, the memory of the stories) is not for the player
		fl.reverse()
		t += "[color=%s]%s%s[/color]\n" % [GREY, Say.up("; ".join(fl.slice(0, 4).map(func(x): return Tx.flag(str(x))))),
			(Tx.t(" · and %d more") % (fl.size() - 4)) if fl.size() > 4 else ""]
	if s["winner"] != "":
		t += "[color=%s]%s[/color]\n" % [GREEN, Tx.t("%s has won the war") % _owner_name(str(s["winner"]))]
	var shown := []
	if w.factions.size() <= 4:
		shown = s["factions"].keys()
	else:
		# Many countries: the player's, the states it fights (risings only counted), and the selected region's owner.
		if w.factions.has(player):
			shown.append(player)
		for e in w.enemies_of(player) if player != "" else []:
			if not _is_side_movement(e) and shown.size() < SHOWN_SIDES:
				shown.append(e)
		if _map.selected != "" and w.factions.has(w.regions[_map.selected]["owner"]) and not (w.regions[_map.selected]["owner"] in shown):
			shown.append(w.regions[_map.selected]["owner"])
		var states := []
		var risings := 0
		for k in w.wars:
			var p: PackedStringArray = k.split("|")
			if _is_side_movement(p[0]) or _is_side_movement(p[1]):
				risings += 1
			else:
				states.append(_owner_name(p[0]) + Tx.t(" vs ") + _owner_name(p[1]))
		if states.size() > 3:
			states = states.slice(0, 3) + [Tx.t("%d more") % (states.size() - 3)]
		t += Tx.t("Wars: %s%s") % [", ".join(states) if not states.is_empty() else Tx.t("none between states"),
			(Tx.t(" · %d risings") % risings) if risings > 0 and not campaign.sim.staff.on(player) else ""] + "\n"
	for f in shown:
		var fs: Dictionary = s["factions"][f]
		var fd: Dictionary = w.factions[f]
		t += "\n[color=%s]■[/color] [b]%s[/b]%s%s%s\n" % [fd.get("color", "#ffffff"), fd.get("name", f), Tx.t(" (you)") if f == player else "",
			_union(f), "" if fs["alive"] else Tx.t(" — defeated")]
		t += Say.pick("  регионов %d, армий %d", "  regions %d, armies %d") % [fs["regions"], fs["armies"]]
		if f == player:
			t += "\n" + Say.pick("  на складах припасов %.0f, людей в запасе %.0f", "  supplies in the depots %.0f, men in reserve %.0f") % [float(fs["stock"]["supply"]), float(fs["stock"]["manpower"])]
			var week: String = ForcesDesk.brief(campaign, f)
			if week != "":
				t += "\n  " + Say.pick("за неделю: ", "last week: ") + week
		elif w.factions.has(player):
			t += "\n  " + Say.pick("Войска: %s", "Forces: %s") % Say.strength(float(fs["power"]), float(s["factions"][player]["power"]))
		t += "\n"
	if w.factions.has(player) and campaign.sim.nation.active(player):
		t += "\n[b]%s[/b]\n" % Tx.t("Your country") + _country_card(player, false)
	var sel: String = _map.selected
	t += "\n"
	var lines := []
	for i in range(w.log.size() - 1, -1, -1):
		var e: Dictionary = w.log[i]
		if str(e.get("kind", "")) in QUIET_LOG or int(e["turn"]) <= 0:
			continue
		if str(e.get("kind", "")) == "strike" and not _our_strike(e):
			continue
		if str(e.get("kind", "")) == "offensive" and not (OffensiveMenu.sees(e, player)):
			continue
		lines.push_front("[color=%s]%s[/color]" % [GREY, Retell.say(str(e["text"]), w)])
		if lines.size() >= LOG_LINES:
			break
	t += "\n".join(lines)
	_info.text = t
	_heading(w.regions[sel]["owner"] if sel not in ["", _lit] else player, season)
	_refresh_buttons(sel)
	_refresh_guide(sel)
	if _supply != null:
		_supply.sync(sel)

func _battles_block() -> String:
	## The battles that wait for the player's word.
	var t := ""
	var pending: Array = campaign.pending_orders()
	if not pending.is_empty():
		t += "\n[color=%s]%s[/color]\n" % [RED, Tx.t("Battles waiting: %d") % pending.size()]
		for o in pending:
			t += Say.pick("  %s (людей %d против %d)", "  %s (%d against %d men)") % [o["title"], _sent(o, "player"), _sent(o, "enemy")] + "\n"
			for line in o.get("state", []):     # what supply takes from the troops on the field
				t += "    [color=%s]· %s[/color]\n" % [BROWN, line]
	return t

func _region_block(sel: String) -> String:
	## The chosen district: whose it is and who stands there.
	var w = campaign.world
	var t := ""
	if sel != "":
		var r: Dictionary = w.regions[sel]
		t += "\n[b]%s[/b] · %s · %s\n" % [r["name"], Tx.t(str(r["terrain"])), _owner_name(str(r["owner"]))]
		t += "  " + Say.land(r, campaign.sim.militia_power(sel)) + "\n"
		var walls: int = campaign.sim.works.level(sel)
		if walls > 0:
			t += "  " + Say.pick("Укрепления: %s", "Fortifications: %s") % campaign.sim.works.step_name(walls).to_lower() + "\n"
		if r["owner"] == player and not campaign.sim.works.project(sel).is_empty():
			t += "  [color=%s]%s[/color]\n" % [PEN, Say.pick("Идёт стройка, осталось: %s", "Building in progress, time left: %s") % Say.weeks(campaign.sim.works.weeks_left(sel))]
		var hs: Dictionary = campaign.sim.events.hotspot_at(sel)
		if not hs.is_empty():
			t += "  [color=%s]%s[/color]\n  [color=%s]%s[/color]\n" % [RED, Lang.of(hs["title"], "start"), GREY, Lang.of(hs["text"], "start")]
		var own: Dictionary = w.factions.get(r["owner"], {})
		if str(own.get("movement", "")) != "" and str(own.get("text", "")) != "":
			t += "  [color=%s]%s[/color]\n" % [GREY, Lang.of(own["text"], "movements")]
		if r["owner"] != player:
			t += _country_card(r["owner"], true)
		if r.get("core", "") != "" and r["core"] != r["owner"]:
			t += "  [color=%s]%s[/color]\n" % [RED, Say.pick("под оккупацией, это земля: %s", "occupied, this is the land of: %s") % _owner_name(str(r["core"]))]
		for a in w.armies_in(sel):
			var g = campaign.sim.nation.general_of(a)
			var whose: String = campaign.sim.command.title(a) if a["faction"] == player else _owner_name(str(a["faction"]))
			t += "\n  [b]%s[/b]%s%s\n  %s\n" % [whose, (", " + g_name(g)) if g != null else "",
				Say.pick(", закалённые в боях", ", battle-hardened") if float(a["xp"]) >= 0.8 else (Say.pick(", обстрелянные", ", seasoned") if float(a["xp"]) >= 0.5 else ""), _units_text(a)]
			t += "  " + Say.up("%s, %s" % [Say.force(float(a["strength"])), Say.order(float(a["org"]))]) + "\n"
			if a["faction"] == player and float(a.get("sup", 1.0)) < 0.95:
				t += "  [color=%s]%s[/color]\n" % [RED if float(a["sup"]) < 0.6 else GREY, Say.pick("припасы: %s", "supplies: %s") % Say.stores(float(a["sup"]))]
	return t

func _level() -> String:
	## How hard this campaign is, for the heading (core/gc_difficulty.gd).
	var id := Difficulty.of(campaign.world)
	return "" if id == Difficulty.NORMAL else "\n" + Difficulty.name_of(id)

func _month(m: int) -> String:
	var name := Lang.month(m)
	return name.to_lower() if Tx.lang != "en" else name

func _refresh_guide(sel: String) -> void:
	## The note of the first weeks and the red frame around the button it speaks of.
	if start_due or player == "" or not campaign.world.factions.has(player) or campaign.phase != campaign.Phase.ORDERS or not campaign.sim.nation.active(player):
		_guide.visible = false
	else:
		if _guide.campaign != campaign or _guide.player != player:
			_guide.campaign = campaign
			_guide.player = player
			_guide.build(_texture(campaign.photo_path(Faces.advisor(player))))
		_guide.sync("" if sel == _lit else sel)
		if _supply != null and _guide_left() + _guide.get_combined_minimum_size().x > _map.size.x:
			_guide.visible = false          # a narrow window: the note waits until the desk is closed
	for k in _buttons:
		var on: bool = _guide.visible and _guide.button == k
		if on:
			_buttons[k].add_theme_stylebox_override("normal", Look.box(Look.SHEET, Look.RED, 5, 4))
		else:
			_buttons[k].remove_theme_stylebox_override("normal")

const NEWS_KINDS := ["capture", "battle", "war", "peace", "rising", "landing", "capitulation", "capital", "defeat", "riot",
	"operation", "decision", "destroyed", "surrender", "siege", "government", "mutiny", "breakthrough", "election", "alliance", "strike", "offensive", "blow"]
const WORLD_KINDS := ["war", "peace", "capitulation", "rising", "landing", "defeat"]

func _turn_block() -> String:
	## What changed for the player last turn and the big news elsewhere.
	var w = campaign.world
	var me := _owner_name(player)
	var mine := []
	var world := []
	for e in turn_news:
		var kind := str(e.get("kind", ""))
		var tx := Retell.say(str(e.get("text", "")), w)
		if kind == "decision" and str(e.get("faction", "")) == player:
			continue   # the player's own answers
		if kind == "offensive" and not OffensiveMenu.sees(e, player):
			continue   # preparations nobody has told us about
		if player != "" and ((me in tx and kind in NEWS_KINDS) or (kind == "army" and str(e.get("faction", "")) == player)):
			if not (tx in mine):
				mine.append(tx)
		elif kind in WORLD_KINDS and not (tx in world) and not _about_movement(e):
			world.append(tx)
	var t := ""
	if not mine.is_empty() or not world.is_empty():
		t += "\n[b]%s[/b]\n" % Tx.t("Last turn")
		for x in mine.slice(0, 5):
			t += "  • %s\n" % x
		if mine.size() > 5:
			t += "  " + Tx.t("%d more") % (mine.size() - 5) + "\n"
		for x in world.slice(0, 3):
			t += "  [color=%s]• %s[/color]\n" % [GREY, x]
	return t

func _desk_block() -> String:
	## What to do next, at most three things.
	var t := ""
	var tips := advice()
	if not tips.is_empty():
		t += "\n[b][color=%s]%s[/color][/b]\n" % [PEN, Say.pick("На столе", "On the desk")]
		for x in tips.slice(0, 3):
			t += "  [color=%s]• %s[/color]\n" % [PEN, x]
	return t

static func _link(to: String, text: String) -> String:
	return "[url=%s]%s[/url]" % [to, text]

func _follow(to: String) -> void:
	## A hint of the desk leads to what it speaks of: "forces", "offensive", "supply", "focus", "region:ID", "order:ID".
	if campaign == null or campaign.phase != campaign.Phase.ORDERS or _event_dlg != null:
		return
	var at := to.get_slice(":", 1) if ":" in to else ""
	if at != "" and campaign.world.regions.has(at):
		select(at)
		_map.look_at_region(at)
	match to.get_slice(":", 0):
		"forces":
			open_forces()
		"offensive":
			open_offensives()
		"supply":
			if _supply == null:
				open_supply()
		"focus":
			open_focus()
		"country", "land", "world":
			open_power(to.get_slice(":", 0))
		"order":
			open_diplomacy()

func _name_of(k: String) -> String:
	## What stands on a button of the side panel now. The hints quote it, so that the player finds the very words they read.
	if k == "offensive":
		var ready: int = campaign.sim.offensives.prepared_of(player).size()
		return Tx.t("OPERATIONS HEADQUARTERS") if ready == 0 else Say.pick("Операции: %d", "Operations: %d") % ready
	if k == "supply":
		var dry: int = campaign.world.armies_of(player).filter(func(a): return float(a.get("sup", 1.0)) < campaign.sim.logistics.HUNGRY).size()
		return Tx.t("Supply: hungry %d") % dry if dry > 0 else Tx.t("Supply: all fed")
	return Tx.t(str(_buttons[k].get_meta("key")))

func advice() -> Array:
	## A few plain hints for the player's next turn, most urgent first.
	var w = campaign.world
	var out := []
	if player == "" or not w.factions.has(player) or not w.factions[player]["alive"]:
		return out
	var fd: Dictionary = w.factions[player]
	if not w.player_events.is_empty():
		out.append(Tx.t("Answer the event in the window"))
	var cap := str(fd.get("capital", ""))
	if w.regions.has(cap):
		for n in w.regions[cap]["neighbors"]:
			if w.hostile_power_in(n, player) > 0.0 and w.regions[n]["owner"] != player:
				out.append(_link("region:" + cap, Tx.t("Enemy troops next to your capital: move armies to %s") % w.regions[cap]["name"]))
				break
	var bare: Array = campaign.sim.outcome.empty_front(player)
	if not bare.is_empty():
		out.append(_link("region:" + str(bare[0]), Tx.t("Nobody holds %s, and the enemy is next door: move an army there") % w.regions[bare[0]]["name"]))
	for v in campaign.sim.offensives.known(player):
		if not v["assault"]:
			out.append(_link("offensive", Say.pick("%s готовит наступление: ударьте по войскам и складам через «%s»", "%s prepares an attack: strike its troops and depots from “%s”") % [_owner_name(v["faction"]), _name_of("offensive")]))
			break
	if not w.enemies_of(player).is_empty() and campaign.sim.offensives.prepared_of(player).is_empty() and not campaign.sim.offensives.targets(player).is_empty():
		out.append(_link("offensive", Say.pick("Операций нет: откройте «%s» и подготовьте наступление", "No operation is planned: open “%s” and prepare an attack") % _name_of("offensive")))
	for a in w.armies_of(player):
		if float(a.get("sup", 1.0)) < campaign.sim.logistics.HUNGRY:
			out.append(_link("supply", Say.pick("У войск кончаются запасы (%s): откройте «%s»", "Troops in %s are running dry: open “%s”") % [w.regions[a["region"]]["name"], _name_of("supply")]))
			break
	for id in w.regions_of(player):
		if int(w.regions[id].get("unrest", 0)) > 0 and not campaign.sim.power.on():
			out.append(_link("order:" + str(id), Say.pick("Беспорядки (%s): откройте «%s» и наведите порядок", "Unrest in %s: open “%s” and restore order") % [w.regions[id]["name"], _name_of("diplomacy")]))
			break
	var short: bool = campaign.sim.nation.active(player) and campaign.sim.week_balance(player) < 0.0
	if short:
		out.append(_link("forces", Say.pick("Войска расходуют больше припасов, чем приходит: сократите армии в окне «Люди и техника»", "The troops use more supplies than arrive: cut the armies in MEN AND MACHINES")))
	elif float(fd["stock"]["supply"]) >= 0.97 * campaign.sim.store_cap(player):
		out.append(Say.pick("Склады полны, новые припасы хранить негде: потратьте их на операции, удары, технику или союзников", "The depots are full and new supplies have nowhere to go: spend them on operations, strikes, machines or allies"))
	elif not w.enemies_of(player).is_empty() and float(fd["stock"]["supply"]) > 1200.0:
		out.append(Tx.t("The depots are well stocked: choose a region near the front and recruit troops"))
	if not w.enemies_of(player).is_empty() and campaign.sim.command.ordered(player) == 0 and w.turn <= 4:
		out.append(Say.pick("Щёлкните фишку армии, затем правой кнопкой район, куда ей идти", "Click an army's counter, then right-click the district it should go to"))
	if campaign.sim.power.on():
		return _power_advice() + out
	if campaign.sim.nation.active(player) and campaign.sim.focus.current(player).is_empty():
		out.append(_link("focus", Tx.t("No state programme has been chosen")))
	if w.enemies_of(player).is_empty() and str(fd.get("posture", "")) == "peace" and w.turn <= 2:
		out.append(Tx.t("There is no war: you can build roads and choose a state programme"))
	return out

func _power_advice() -> Array:
	## What the ruler of the game of its own should look at: letters, strikes, energy, idle builders.
	var e = campaign.sim.estate
	var out := []
	for l in campaign.sim.pacts.letters(player):
		out.append(_link("world", Say.pick("Письмо ждёт ответа: %s", "A letter waits for an answer: %s") % _owner_name(str(l["from"]))))
	var worst := ""
	for id in campaign.world.regions_of(player):
		if e.order(id) < e.STRIKES and (worst == "" or e.order(id) < e.order(worst)):
			worst = id
	if worst != "":
		out.append(_link("land:" + worst, Say.pick("%s: забастовки, порядок %d из 100", "%s: strikes, order %d of 100") % [campaign.world.regions[worst]["name"], roundi(e.order(worst))]))
	if e.energy(player) < 0:
		out.append(_link("country", Say.pick("Не хватает энергии: %d. Заводы работают вполсилы", "Energy lacking: %d. The factories work at half strength") % -e.energy(player)))
	if campaign.sim.works.sites(player).is_empty() and float(campaign.world.factions[player]["stock"]["supply"]) >= 200.0:
		out.append(_link("land", Say.pick("Ничего не строится: выберите область и начните стройку", "Nothing is being built: choose a region and start a building")))
	return out

func _refresh_buttons(sel: String) -> void:
	var waiting: bool = campaign.phase == campaign.Phase.BATTLES
	_buttons["fight"].visible = tactical and waiting
	_buttons["resolve"].visible = waiting
	_tips()
	_buttons["turn"].disabled = campaign.phase != campaign.Phase.ORDERS
	_buttons["news"].text = Tx.t("News: %s") % Tx.t("news:" + news_mode)
	_buttons["news"].tooltip_text = Say.pick("Какие новости показывать", "Which news to show")
	_buttons["advisor"].disabled = waiting
	_buttons["strike"].visible = player != "" and campaign.sim.strikes.armed(player) and not campaign.world.enemies_of(player).is_empty()
	_buttons["strike"].disabled = waiting
	if _buttons["strike"].visible:
		var ch: Dictionary = campaign.sim.strikes.charges(player)
		_buttons["strike"].text = Say.pick("Удары: %d", "Strikes: %d") % (int(ch["mid"]) + int(ch["deep"]))
		_buttons["strike"].tooltip_text = Tx.t("Middle and deep strikes ready; select an enemy region or pick from the best targets")
	_buttons["offensive"].visible = player != "" and campaign.world.factions.has(player) and campaign.sim.nation.active(player)       # at peace too: the window says why nothing can be prepared
	_buttons["offensive"].disabled = waiting
	if _buttons["offensive"].visible:
		_buttons["offensive"].text = _name_of("offensive")
		_buttons["offensive"].tooltip_text = Tx.t("Plan attacks, watch them ripen, read what reconnaissance knows about the enemy's plans")
	_buttons["armies"].visible = player != "" and campaign.sim.nation.active(player)
	_buttons["armies"].disabled = waiting
	_buttons["armies"].tooltip_text = Say.pick("Все ваши армии: где стоят, что делают, какому фронту принадлежат", "All your armies: where they stand, what they are doing, which front they belong to")
	_buttons["forces"].visible = player != "" and campaign.sim.nation.active(player)
	_buttons["forces"].disabled = waiting
	_buttons["forces"].tooltip_text = Say.pick("Сколько людей и машин в каждой армии и на складе, что пришло и что потеряно", "How many men and machines each army and the depot have, what came and what was lost")
	_buttons["politics"].visible = player != "" and campaign.sim.nation.active(player)
	_buttons["politics"].disabled = waiting
	_buttons["politics"].tooltip_text = Tx.t("What the government decides changes the army on the map and the troops in your battles.")
	_buttons["staff"].visible = campaign.sim.staff.on(player)
	_buttons["staff"].disabled = waiting
	_buttons["europe"].visible = player != "" and campaign.sim.europe.me() == player
	_buttons["europe"].disabled = waiting
	_buttons["europe"].tooltip_text = Say.pick("Союзники, главное направление и люди вокруг вас", "The allies, the main direction and the people around you")
	_buttons["supply"].visible = player != "" and campaign.sim.nation.active(player)
	_buttons["supply"].disabled = waiting
	if _buttons["supply"].visible:
		_buttons["supply"].text = _name_of("supply")
		_buttons["supply"].tooltip_text = Tx.t("Where supplies come from, where the way breaks, and what to do about it")
	var ours: bool = sel != "" and campaign.world.regions[sel]["owner"] == player
	var may: Dictionary = campaign.can_queue_recruits(sel) if ours else {"ok": false, "text": Tx.t("Select your region")}
	_buttons["recruit"].disabled = not may["ok"] or waiting
	_buttons["recruit"].tooltip_text = may["text"]
	if may["ok"]:
		var bill: Dictionary = campaign.sim.price_of(player, campaign.recruit_package(sel))
		_buttons["recruit"].tooltip_text = Say.pick("Из запаса уйдёт людей %d, со складов припасов %d", "Men from the reserve %d, supplies from the depots %d") % [int(bill["manpower"]), int(bill["supply"])] + "\n" + (Say.pick("Из новобранцев будет создана новая армия", "The recruits will form a new army") if _recruits_go() == "new" else Say.pick("Новобранцы пополнят: %s", "The recruits will join the %s") % campaign.sim.command.title_of(_recruits_go()))
	var nat = campaign.sim.nation
	var active: bool = nat.active(player)
	for k in ["posture", "focus", "build", "diplomacy"]:
		_buttons[k].visible = active
	if active:
		_buttons["posture"].text = Tx.t("Economy: %s") % Tx.t(str(campaign.world.factions[player]["posture"]))
		_buttons["posture"].tooltip_text = Say.pick("Сколько промышленность работает на армию и чего это стоит стране", "How much of the industry works for the army, and what it costs the country")
		_buttons["posture"].disabled = waiting
		var cur: Dictionary = campaign.sim.focus.current(player)
		_buttons["focus"].text = (Say.pick("Программа: %d нед.", "Programme: %d wk") % int(cur["left"])) if not cur.is_empty() else Tx.t("Programme: none")
		_buttons["focus"].tooltip_text = (Tx.t("Focus: %s (%d)") % [Tx.t(campaign.sim.focus.FOCUSES[cur["id"]]["name"]), int(cur["left"])]) if not cur.is_empty() else Say.pick("Большая работа правительства на много недель: заводы, дороги, призыв. Одновременно идёт одна программа.", "A long work of the government: factories, roads, conscription. One programme runs at a time.")
		_buttons["focus"].disabled = waiting
		var sites: int = campaign.sim.works.sites(player).size()
		_buttons["build"].disabled = waiting
		_buttons["build"].tooltip_text = Say.pick("Укрепления и дороги в выбранном районе", "Fortifications and roads in the selected district")
		_buttons["build"].text = Tx.t("CONSTRUCTION") if sites == 0 else Say.pick("Стройка: %d", "Construction: %d") % sites
		_buttons["diplomacy"].disabled = waiting
	if active and campaign.sim.power.on():
		_buttons["posture"].text = Tx.t("COUNTRY AND ECONOMY")
		_buttons["posture"].tooltip_text = Say.pick("Казна, налоги, строй, энергия и путь к победе", "The treasury, taxes, system of government, energy and the way to victory")
		_buttons["build"].tooltip_text = Say.pick("Области страны: порядок, заводы, администрации, военные базы", "The regions of the country: order, factories, administrations, military bases")
		_buttons["build"].text = Tx.t("CONSTRUCTION")
		_buttons["diplomacy"].text = Tx.t("OTHER COUNTRIES")
		_buttons["diplomacy"].tooltip_text = Say.pick("Договоры, союзы, вассалы, война и мир, тайные операции", "Treaties, unions, vassals, war and peace, secret operations")
		_buttons["focus"].visible = false
	elif active:
		_buttons["diplomacy"].text = Tx.t("DIPLOMACY & AGENTS")
	var targets: Array = nat.aid_targets(player) if active and not campaign.sim.power.on() else []
	_buttons["aid"].visible = not targets.is_empty()
	if not targets.is_empty():
		_buttons["aid"].text = Say.pick("Помощь: %s", "Aid: %s") % (Say.pick("никакой", "none") if nat.aid_share(player) < 0.01 else (Say.pick("немного", "a little") if nat.aid_share(player) < 0.1 else (Say.pick("много", "much") if nat.aid_share(player) < 0.17 else Say.pick("очень много", "very much"))))
		_buttons["aid"].tooltip_text = Tx.t("Share of supply sent to %s; click to change") % ", ".join(targets.map(func(x): return _owner_name(x)))
		_buttons["aid"].disabled = waiting
	_buttons["close"].visible = show_close
	_buttons["new"].disabled = data_dir == ""
	_buttons["saves"].tooltip_text = Say.pick("Все ваши кампании: сохранить, загрузить, удалить", "All your campaigns: save, load, delete")

func _tips() -> void:
	## What the buttons do whose words never change.
	for x in [["fight", Say.pick("Командовать ближайшим боем самому", "Command the next battle yourself")],
			["resolve", Say.pick("Все бои этой недели проведут местные командиры", "The local commanders will fight all the battles of this week")],
			["turn", Say.pick("Пройдёт неделя: войска выполнят приказы, придут припасы и новости", "A week will pass: the troops carry out their orders, supplies and news arrive")],
			["advisor", Say.pick("Штаб сам отдаст приказы армиям, которые их ждут, и назначит набор. Ваши приказы не изменятся.", "The staff gives orders to the armies that have none and calls up recruits. Your own orders do not change.")],
			["diplomacy", Say.pick("Война и мир, союзы, тайные операции, порядок в стране. Страну или район сначала выберите на карте.", "War and peace, alliances, secret operations, order at home. First choose a country or a district on the map.")],
			["staff", Say.pick("Задания Кремля, генералы, деньги и доклады", "The Kremlin's tasks, the generals, the money and the reports")],
			["clear", Say.pick("Отменить марши, атаки с ходу и набор этой недели. Операции, которые уже готовятся, останутся.", "Cancel this week's marches, attacks off the march and recruits. Operations under preparation stay.")],
			["new", Say.pick("Выбрать другую страну или другую сложность и начать заново", "Choose another country or another difficulty and begin again")],
			["credits", Say.pick("Откуда взяты карта, данные о странах и фотографии", "Where the map, the country data and the photographs come from")],
			["night", Say.pick("Цвет бумаги во всех окнах", "The colour of the paper in every window")],
			["close", Say.pick("Кампания сохраняется сама, к ней можно вернуться в любой момент", "The campaign saves itself; you can come back to it at any time")]]:
		_buttons[x[0]].tooltip_text = x[1]

func _union(f: String) -> String:
	if str(campaign.world.factions[f].get("alliance", "")) == "":
		return ""
	return " · " + (campaign.sim.pacts.union_name(f) if campaign.sim.power.on() else Tx.t(str(campaign.world.factions[f]["alliance"])))

func _country_card(f: String, short: bool) -> String:
	## Leader, economy, politics and alliances of a country. short: for a foreign country in the region panel.
	var w = campaign.world
	if not w.factions.has(f):
		return ""
	var fd: Dictionary = w.factions[f]
	var t := ""
	if short:                        # the player's own name and alliance stand a few lines above
		t = "  [color=%s]■[/color] [b]%s[/b]%s\n" % [fd.get("color", "#fff"), fd.get("name", f), _union(f)]
	var leader: Dictionary = fd.get("leader", {}) if fd.get("leader") is Dictionary else {}
	var lname := Lang.person(leader)
	if lname != "":
		t += "    %s%s\n" % [lname, (" (%s)" % Tx.t(str(leader["title"]))) if str(leader.get("title", "")) not in ["", "<null>"] else ""]
		if campaign.sim.power.on():
			t += "    " + Say.pick("Характер: %s. Доля экономики карты: %.1f%%", "Character: %s. Share of the map's economy: %.1f%%") % [campaign.sim.power.mind_name(campaign.sim.power.mind(f)).to_lower(), 100.0 * campaign.sim.power.share(f)] + "\n"
	if fd.has("posture"):
		var inc: Dictionary = campaign.sim.week_income(f)
		if not short:
			t += Say.pick("    экономика: %s. За неделю приходит припасов %.0f, людей %.0f.", "    economy: %s. A week brings supplies %.0f, men %.0f.") % [Tx.t(str(fd["posture"])), inc["supply"], inc["manpower"]] + "\n"
		t += "    " + Say.pick("Страна %s. Настроение в армии и тылу: %s. Казна %s.", "The country is %s. Mood in the army and at home: %s. The treasury %s.") % [Say.steady(float(fd["stability"])), Say.will(float(fd["war_support"])), Say.debt(float(fd.get("debt", 0)))] + "\n"
		var aid := float(fd.get("aid_last", 0.0))
		if aid > 0.5:
			t += "    [color=%s]%s[/color]" % [GREEN, Say.pick("союзники прислали припасов %.0f", "the allies sent supplies %.0f") % aid] + "\n"
		elif aid < -0.5 and not short:
			t += Say.pick("    отправлено союзникам припасов %.0f (%s)", "    sent to allies: supplies %.0f (%s)") % [-aid, ", ".join(campaign.sim.nation.aid_targets(f).map(func(x): return _owner_name(x)))] + "\n"
	var cf: Dictionary = fd.get("focus", {}) if fd.get("focus") is Dictionary else {}
	if not cf.is_empty() and not short:
		t += "    %s, %s" % [Tx.t(campaign.sim.focus.FOCUSES[cf["id"]]["name"]), Say.pick("осталось: %s", "%s left") % Say.weeks(int(cf["left"]))] + "\n"
	var L: Dictionary = fd.get("losses", {})
	if not L.is_empty() and not short:
		var parts := [Tx.t("%.0f infantry") % float(L.get("infantry", 0.0))]
		for k in ["tank", "ifv", "artillery"]:
			if float(L.get(k, 0)) >= 1.0:
				parts.append("%s %d" % [Tx.t(k), int(L[k])] if Tx.lang in ["ru", "uk"] else "%d %s" % [int(L[k]), Tx.t(k)])
		t += Tx.t("    losses so far: %s") % ", ".join(parts) + "\n"
	var foes: Array = w.enemies_of(f)
	if not foes.is_empty():
		var names: Array = foes.slice(0, 4).map(func(e): return w.factions[e].get("name", e))
		t += "    [color=%s]%s[/color]" % [RED, Say.pick("воюет: %s", "at war with %s") % (", ".join(names) + (Say.pick(" и ещё %d", " and %d more") % (foes.size() - 4) if foes.size() > 4 else ""))] + "\n"
	return t

static func g_name(g: Dictionary) -> String:
	return Lang.person(g)

func _texture(path: String) -> Texture2D:
	## Raw jpg/png from the data folder (works in the mod's user:// folder, no import step).
	if path == "":
		return null
	if not _photo_cache.has(path):
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		_photo_cache[path] = ImageTexture.create_from_image(img) if img != null and not img.is_empty() else null
	return _photo_cache[path]

func _heading(f: String, season: String) -> void:
	## The photograph and the name at the top: whose land is selected, or the player's own.
	var fd: Dictionary = campaign.world.factions.get(f, {})
	var l: Dictionary = fd["leader"] if fd.get("leader") is Dictionary else {}
	_portrait.tex = _texture(campaign.photo_path(Faces.leader(l, f)))
	_portrait.queue_redraw()
	_title.text = "%s\n%s%s" % [_owner_name(f), season, _level()]

func credits_text() -> String:
	## Map data, country data sources and portrait authors/licences (data/world2026/photos/credits.json).
	var t := "[b]%s[/b]\n" % Say.pick("Карта", "Map")
	t += Say.pick("Границы, берега и озёра: Natural Earth 1:10m, общественное достояние (naturalearthdata.com).", "Borders, coasts and lakes: Natural Earth 1:10m, public domain (naturalearthdata.com).") + "\n"
	t += Say.pick("Дороги, железные дороги и порты: Natural Earth 1:10m, общественное достояние (naturalearthdata.com).", "Roads, railways and ports: Natural Earth 1:10m, public domain (naturalearthdata.com).") + "\n"
	t += Say.pick("Рельеф: Natural Earth I with shaded relief, water and drainages, 1:10m, общественное достояние (naturalearthdata.com).", "Terrain: Natural Earth I with shaded relief, water and drainages, 1:10m, public domain (naturalearthdata.com).") + "\n"
	var w = campaign.world if campaign != null else null
	if w == null or w.data_dir == "":
		return t
	var data_path: String = w.data_dir.path_join("world2026.json")
	if FileAccess.file_exists(data_path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(data_path))
		if d is Dictionary and d.get("sources") is Dictionary:
			t += "\n[b]%s[/b]\n" % Say.pick("Источники данных о странах", "World 2026 data sources")
			for k in d["sources"]:
				var src = d["sources"][k]
				if src is Dictionary:
					t += "%s %s\n" % [Lang.of(src.get("title", k), "sources"), str(src.get("url", ""))]
	var folder: String = campaign.sim.events.folder() if campaign.sim != null and campaign.sim.get("events") != null else ""
	var pics: Dictionary = EventCard.all_credits(folder)
	if not pics.is_empty():
		t += "\n[b]%s[/b]\n" % Tx.t("Event photos")
		for k in pics:
			var c = pics[k]
			if c is Dictionary:
				var parts := [Lang.of(c.get("shows", k), "captions")]
				for key in ["author", "license", "license_url", "changes", "source"]:
					if str(c.get(key, "")) != "":
						parts.append(Lang.of(c[key]))
				t += " · ".join(parts) + "\n"
	t += "\n[b]%s[/b]\n%s\n" % [Say.pick("Портреты вымышленных людей", "Portraits of invented people"), Say.pick("Нарисованы для этого мода с помощью Google Gemini по описаниям. Настоящих людей на них нет, любое сходство случайно.", "Made for this mod with Google Gemini from written descriptions. They depict no real person, any likeness is accidental.")]
	var cred_path: String = w.data_dir.path_join("photos/credits.json")
	if FileAccess.file_exists(cred_path):
		var c = JSON.parse_string(FileAccess.get_file_as_string(cred_path))
		var entries := []
		if c is Dictionary:
			var inner = c.get("photos", c.get("credits", c))
			if inner is Dictionary:
				for k in inner:
					var e = inner[k]
					if e is Dictionary:
						e = e.duplicate()
						e["file"] = e.get("file", k)
					entries.append(e)
			elif inner is Array:
				entries = inner
		elif c is Array:
			entries = c
		if not entries.is_empty():
			t += "\n[b]%s[/b]\n" % Say.pick("Портреты", "Portraits")
			for e in entries:
				if e is Dictionary:
					var parts := []
					for key in ["name_en", "name", "author", "attribution", "license", "license_url", "changes", "source"]:
						if e.has(key) and e[key] != null and str(e[key]) != "":
							parts.append(Lang.of(e[key]))
					t += " · ".join(parts) + "\n"
				else:
					t += str(e) + "\n"
	return t

func show_credits() -> void:
	_cabinet().open_papers(Tx.t("Credits"), credits_text())

var _event_dlg: Control = null
var news_queue := []                 # world news ids waiting for their card
const EventCard := preload("gc_event_card.gd")

func open_event(id: String) -> void:
	## A decision for the player: the event card with its picture, text and options.
	if _event_dlg != null or campaign == null:
		return
	var ev = campaign.sim.events
	if ev.events.get(id, {}).is_empty():
		return
	var card := EventCard.new()
	_event_dlg = card
	var e: Dictionary = ev.events[id]
	var at := str(ev.waiting(id).get("region", e.get("region", "")))
	if campaign.world.regions.has(at):
		_lit = at
		_map.selected = _lit
	add_child(card)
	card.open_country(ev, id, player, campaign.world)
	card.answered.connect(func(): changed.emit())
	card.closed.connect(func():
		if _lit != "" and _map.selected == _lit:      # the card is read: the place it spoke of is let go, nobody chose it
			_map.selected = ""
			_lit = ""
		_card_closed())

func open_news(id: String) -> void:
	## A world news item as a newspaper clipping (applied already; the card only tells about it).
	if _event_dlg != null or campaign == null:
		return
	var card := EventCard.new()
	_event_dlg = card
	add_child(card)
	card.open_news(campaign.sim.events, id, campaign.world, campaign.world.turn)
	card.closed.connect(_card_closed)

func _card_closed() -> void:
	_event_dlg = null
	_next_card.call_deferred()

func _next_card() -> void:
	## One card at a time: the player's own decisions first, then the news.
	if _event_dlg != null or campaign == null or not is_visible_in_tree():
		return
	if Saves.note != "":
		var what: String = Saves.note
		Saves.note = ""
		_cabinet().open_papers(Say.pick("О сохранении", "About the saved game"), what)
		return
	if start_due:
		choose_country()
		return
	if _film_due():
		Tx.keep("film_asked", true)
		var win = _cabinet()
		win.open_film()
		win.film_wanted.connect(func(n): film_requested.emit(film_looks().slice(0, n)))
		return
	if not strike_queue.is_empty():
		_play_strike(strike_queue.pop_front())
	elif not campaign.sim.showdown.last.is_empty():
		var d: Dictionary = campaign.sim.showdown.last
		campaign.sim.showdown.last = {}
		_battle_window().open_result(d)
	elif _aim_due() != "":
		var aim: Dictionary = campaign.sim.outcome.aim(player)
		if campaign.sim.staff.choice_due(player):
			_staff_window().open_choice()
		elif _aim_due() == "aim":
			aim["told"] = true
			_battle_window().open_aim()
		else:
			var d: Dictionary = aim["card"]
			aim["card"] = {}
			if campaign.sim.staff.on(player):
				_staff_window().open_verdict(d, choose_country)
			else:
				_battle_window().open_verdict(d, choose_country)
	elif _battle_due():
		open_battle()
	elif _staff_due():
		_staff_window().open_ask()
	elif not _asking().is_empty():
		var op := _asking()
		if str(op["ask"]) == "incident":
			_offensive_window().open_incident(op)
		else:
			_offensive_window().open_decision(op)
	elif not _debriefing().is_empty():
		_offensive_window().open_debrief(_debriefing())
	elif not report_queue.is_empty():
		var win = _offensive_window()
		if not win.open_report(str(report_queue.pop_front())):
			win._close()
	elif not campaign.world.player_events.is_empty():
		open_event(str(campaign.world.player_events[0]["id"]))
	elif not news_queue.is_empty():
		open_news(str(news_queue.pop_front()))
	else:
		refresh()

const NEWS_MODES := ["all", "main", "off"]
static var news_mode := "all"        # which world news open as a card: all, main (the story) or off (log only)

func queue_news(entries: Array) -> void:
	## Picks world news out of a turn's log: "event" entries with no country whose event is a news item.
	var ev = campaign.sim.events
	for e in entries:
		if str(e.get("kind", "")) != "event" or str(e.get("faction", "")) != "":
			continue
		var id := str(e.get("event", ""))
		var d: Dictionary = ev.card(id)
		if d.is_empty() or EventCard.style_of(d) != "news" or id in news_queue:
			continue
		if news_mode == "off" or (news_mode == "main" and str(d.get("kind", "")) != "main"):
			continue
		news_queue.append(id)

func cycle_news() -> void:
	news_mode = NEWS_MODES[(NEWS_MODES.find(news_mode) + 1) % NEWS_MODES.size()]
	var cf := ConfigFile.new()
	cf.load(Tx.cfg)
	cf.set_value("ui", "news", news_mode)
	cf.save(Tx.cfg)
	if news_mode == "off":
		news_queue.clear()
	refresh()

# ------------------------------------------------------------------ strikes

const StrikePlayer := preload("gc_strike_player.gd")
const Film := preload("gc_film.gd")
const CLIPS_A_TURN := 2              # clips of the turn's strikes that play by themselves, the heaviest ones
static var strike_clips := true
var strike_queue := []               # strike log entries waiting for their clip

func _our_strike(e: Dictionary) -> bool:
	return player != "" and player in [str(e.get("faction", "")), str(e.get("target", ""))]

func queue_strikes(entries: Array) -> void:
	## The enemy's strikes on us (and our own queued ones) out of a turn's log.
	if not strike_clips:
		return
	var hits := entries.filter(func(e): return str(e.get("kind", "")) == "strike" and not e.get("stopped", false) and _our_strike(e))
	hits.sort_custom(func(a, b): return float(a["loss"]) > float(b["loss"]))
	strike_queue.append_array(hits.slice(0, CLIPS_A_TURN))

func open_strikes() -> void:
	if campaign == null or campaign.phase != campaign.Phase.ORDERS or not campaign.sim.strikes.armed(player):
		return
	if _event_dlg != null:
		return
	var win = _cabinet()
	win.open_strikes(_map.selected, strike_clips, StrikePlayer.any_clip(data_dir), not film_looks().is_empty())
	win.film_wanted.connect(func(n): film_requested.emit(film_looks().slice(0, n)))
	win.clips_toggled.connect(func(on):
		strike_clips = on
		var cf := ConfigFile.new()
		cf.load(Tx.cfg)
		cf.set_value("ui", "strike_clips", on)
		cf.save(Tx.cfg))

func film_looks() -> Array:
	## The seasons that still lack clips, the present one first; nothing when the mod came with its own footage.
	if not can_film or StrikePlayer.shipped(data_dir):
		return []
	var out := ["summer", "winter"].filter(func(l): return not Film.missing(l).is_empty())
	if campaign != null and campaign.world.season() == "winter":
		out.reverse()
	return out

func _film_due() -> bool:
	## The offer to film the clips comes once, before the first week.
	return can_film and not start_due and not Tx.kept("film_asked", false) and not film_looks().is_empty()

func _on_strike(e: Dictionary) -> void:
	_lit = str(e["region"])
	_map.selected = _lit
	turn_news = turn_news + [e]
	if strike_clips and not e["stopped"]:
		strike_queue.push_front(e)
	changed.emit()
	refresh()

func _play_strike(e: Dictionary) -> void:
	var path: String = StrikePlayer.find_clip(data_dir, e)
	if path == "":
		_next_card.call_deferred()
		return
	var p := StrikePlayer.new()
	_event_dlg = p
	add_child(p)
	p.closed.connect(_card_closed)
	p.open(path, e)

# ------------------------------------------------------------------ military operations

const OffensiveMenu := preload("gc_offensive_menu.gd")
var report_queue := []               # enemy operations reconnaissance has just seen through
var _reported := {}                  # ... each reported once

func _asking() -> Dictionary:
	## The player's operation that waits for a decision, {} when none does.
	if campaign == null or player == "" or campaign.phase != campaign.Phase.ORDERS:
		return {}
	for op in campaign.sim.offensives.ops_of(player):
		if str(op["ask"]) != "":
			return op
	return {}

func _debriefing() -> Dictionary:
	## The player's operation that has just ended, {} when there is nothing to talk over.
	if campaign == null or player == "" or campaign.phase != campaign.Phase.ORDERS:
		return {}
	return campaign.sim.field.debriefing(player)

func queue_reports() -> void:
	if player == "" or not campaign.world.factions.has(player):
		return
	for v in campaign.sim.offensives.known(player):
		if v["target"] != "" and not v["assault"] and not _reported.has(v["id"]):
			_reported[v["id"]] = true
			report_queue.append(v["id"])

func _offensive_window():
	var win = OffensiveMenu.new()
	_event_dlg = win
	add_child(win)
	win.setup(campaign, player, _map._geo, func(path): return _texture(path))
	win.changed.connect(func():
		changed.emit()
		refresh())
	win.strike_launched.connect(_on_strike)
	win.closed.connect(_card_closed)
	return win

# ------------------------------------------------------------------ battles

const BattleCard := preload("gc_battle_card.gd")
var _battle_seen := ""               # the battle whose card opened by itself; FIGHT THE BATTLE opens it again

func _battle_key() -> String:
	if campaign == null or not tactical or campaign.phase != campaign.Phase.BATTLES or campaign.world.pending_battles.is_empty():
		return ""
	return "%d|%s|%s" % [campaign.world.turn, campaign.world.pending_battles[0]["region"], campaign.world.pending_battles[0].get("sortie", "")]

func _battle_due() -> bool:
	return campaign != null and (not campaign.sim.showdown.last.is_empty() or (_battle_key() != "" and _battle_key() != _battle_seen))

func _aim_due() -> String:
	## "aim": the player has not been told what the war is for; "end": the campaign has its verdict.
	if campaign == null or player == "":
		return ""
	var a: Dictionary = campaign.sim.outcome.aim(player)
	if a.is_empty():
		return ""
	return "end" if not a["card"].is_empty() else ("aim" if not a.has("told") and not campaign.sim.staff.on(player) else "")

func _aim_line() -> String:
	var a: Dictionary = campaign.sim.outcome.aim(player) if player != "" else {}
	if a.is_empty():
		return ""
	if campaign.sim.power.on():
		var got: float = campaign.sim.power.share(player)
		return "[b][color=%s]%s[/color][/b]\n" % [BROWN, Say.pick("Доля экономики карты: %.1f%%, для победы нужно %d%%", "Share of the map's economy: %.1f%%, victory takes %d%%") % [100.0 * got, roundi(100.0 * campaign.sim.power.goal())]]
	if campaign.sim.staff.on(player):
		return StaffDesk.line(campaign)
	if campaign.sim.staff.choice_due(player):
		return ""
	if campaign.sim.europe.me() == player:
		return EuropeDesk.line(campaign)
	if str(a["verdict"]) != "":
		return "[b][color=%s]%s[/color][/b]\n" % [BROWN, Tx.t("The campaign is over: %s") % Tx.t(BattleCard.VERDICTS[a["verdict"]][0])]
	var t: String = "[b][color=%s]%s[/color][/b]\n%s\n" % [BROWN, Tx.t(BattleCard.AIMS[BattleCard.aim_key(a)][0]),
		Say.pick("Ключевых городов у нас %d из %d.", "Key towns in our hands: %d of %d.") % [campaign.sim.outcome.have(player), int(a["need"])] + (Say.pick(" Впереди %s.", " Ahead: %s.") % Say.weeks(campaign.sim.outcome.weeks_left(player)) if campaign.sim.outcome.weeks_left(player) <= StaffDesk.SOON else "")]
	if int(a.get("hold", 0)) > 0:
		var h: Dictionary = campaign.sim.home.of(player)
		t += "[color=%s]%s[/color]\n" % [GREEN if campaign.sim.outcome.stable(player) else RED, Say.pick("Страна %s и %s. В парламенте %s.", "The country is %s and %s. In parliament %s.") % [
			Say.steady(float(campaign.world.factions[player]["stability"])), Say.weary(float(h["weary"])), Say.house(float(h["majority"]))]]
	return t

func _battle_window():
	var win = BattleCard.new()
	_event_dlg = win
	add_child(win)
	win.setup(campaign, player, _map._geo, func(path): return _texture(path))
	win.changed.connect(func():
		changed.emit()
		refresh())
	win.closed.connect(_card_closed)
	win.fight.connect(func(_region): fight_requested.emit.call_deferred(campaign.world.pending_battles[0]))
	return win

func open_battle() -> void:
	if _battle_key() == "" or _event_dlg != null:
		return
	_battle_seen = _battle_key()
	_battle_window().open_battle(campaign.world.pending_battles[0], campaign.world.pending_battles.size())

func open_offensives(start := "") -> void:
	if campaign == null or campaign.phase != campaign.Phase.ORDERS or _event_dlg != null or not campaign.sim.nation.active(player):
		return
	_offensive_window().open(start, _map.selected)

# ------------------------------------------------------------------ politics

const PoliticsDesk := preload("gc_politics_desk.gd")
const StateDesk := preload("gc_state_desk.gd")      # with allies, parliament and elections: countries with a campaign book

const ForcesDesk := preload("gc_forces_desk.gd")
const PowerDesk := preload("gc_power_desk.gd")

func open_forces(page := "forces") -> void:
	if _event_dlg != null or campaign == null or not campaign.sim.nation.active(player):
		return
	var desk = ForcesDesk.new()
	_event_dlg = desk
	add_child(desk)
	desk.setup(campaign, player, _map._geo, func(path): return _texture(path))
	desk.changed.connect(func():
		changed.emit()
		refresh())
	desk.closed.connect(_card_closed)
	desk.start(page, _map.selected)
	_guide.opened("forces")

func _command_window():
	var win = CommandDesk.new()
	_event_dlg = win
	add_child(win)
	win.setup(campaign, player, _map._geo, func(path): return _texture(path))
	win.changed.connect(func():
		changed.emit()
		refresh())
	win.plan_asked.connect(_plan_with)
	win.show_asked.connect(func(region, army):
		select(region)
		if army != "":
			_on_army(army, false)
		_map.look_at_region(region))
	win.closed.connect(_card_closed)
	return win

func open_fronts() -> void:
	if _event_dlg != null or campaign == null or campaign.phase != campaign.Phase.ORDERS or not campaign.sim.nation.active(player):
		return
	_command_window().open_fronts()

func _plan_with(target: String, armies: Array) -> void:
	## The planning desk with these troops already chosen.
	if _event_dlg != null or campaign.phase != campaign.Phase.ORDERS:
		return
	var win = _offensive_window()
	win.troops = armies
	win.open("new", target)

func open_politics() -> void:
	if _event_dlg != null or campaign == null or not campaign.sim.nation.active(player):
		return
	var desk = PoliticsDesk.new() if campaign.sim.home.of(player).is_empty() else StateDesk.new()
	_event_dlg = desk
	add_child(desk)
	desk.setup(campaign, player, _map._geo, func(path): return _texture(path))
	desk.changed.connect(func():
		changed.emit()
		refresh())
	desk.closed.connect(_card_closed)
	desk.start()

# ------------------------------------------------------------------ the common staff (the campaign "Europe")

const EuropeDesk := preload("gc_europe_desk.gd")

func open_europe(page := "staff") -> void:
	if _event_dlg != null or campaign == null or campaign.phase != campaign.Phase.ORDERS or campaign.sim.europe.me() != player:
		return
	var desk = EuropeDesk.new()
	_event_dlg = desk
	add_child(desk)
	desk.setup(campaign, player, _map._geo, func(path): return _texture(path))
	desk.page = page
	desk.changed.connect(func():
		changed.emit()
		refresh())
	desk.closed.connect(_card_closed)
	desk.start()

# ------------------------------------------------------------------ the General Staff (Russia)

const StaffDesk := preload("gc_staff_desk.gd")

func _staff_due() -> bool:
	return campaign != null and campaign.phase == campaign.Phase.ORDERS and campaign.sim.staff.on(player) and not campaign.sim.staff.over() and not campaign.sim.staff.s()["ask"].is_empty()

func _staff_window():
	var win = StaffDesk.new()
	_event_dlg = win
	add_child(win)
	win.setup(campaign, player, _map._geo, func(path): return _texture(path))
	win.changed.connect(func():
		changed.emit()
		refresh())
	win.closed.connect(_card_closed)
	win.desk_wanted.connect(open_staff)
	return win

func open_staff(page := "") -> void:
	if campaign != null and _event_dlg == null and campaign.phase == campaign.Phase.ORDERS and campaign.sim.staff.on(player):
		_staff_window().start(page)

# ------------------------------------------------------------------ supply

const SupplyDesk := preload("gc_supply_desk.gd")
const SupplyOverlay := preload("gc_supply_overlay.gd")
var _supply = null                   # the supply desk; it stays open beside the map, turns go on under it
var _supply_map = null               # ... and the flows it draws over the map

func open_supply(page := "troops") -> void:
	## Opens the supply desk, or closes it when it is open.
	if _supply != null:
		_supply._close()
		return
	if campaign == null or not campaign.sim.nation.active(player):
		return
	if _map.zoom < 2.0:              # the whole of Europe: the rings around the troops would lie on top of each other
		show_land()
		_map.center.x -= 225.0 / (_map._scale() * _map.LON_SQUASH)      # the desk covers the left of the map
	_supply_map = SupplyOverlay.new()
	_supply_map.map = _map
	_supply_map.campaign = campaign
	_supply_map.country = player
	_map.add_child(_supply_map)
	_supply = SupplyDesk.new()
	_map.add_child(_supply)
	_supply.setup(campaign, player, _map._geo, func(path): return _texture(path))
	_supply.picked.connect(select)
	_supply.forces_wanted.connect(open_forces)
	_supply.showing.connect(func(f): _supply_map.country = f)
	_supply.changed.connect(func():
		changed.emit()
		refresh())
	_supply.strike_launched.connect(_on_strike)
	_supply.closed.connect(func():
		_supply = null
		_supply_map.queue_free()
		_supply_map = null
		_place_guide()
		refresh())
	_supply.start(_map.selected, page)
	_place_guide()
	refresh()

func open_focus() -> void:
	if campaign == null or not campaign.sim.nation.active(player):
		return
	if _event_dlg == null:
		_cabinet().open_focus()

const WorksDesk := preload("gc_works_desk.gd")

func open_works() -> void:
	## Construction in the selected district, or where it is needed most.
	if _event_dlg != null or campaign == null or not campaign.sim.nation.active(player):
		return
	if campaign.sim.power.on():
		open_power("land")
		return
	var desk = WorksDesk.new()
	_event_dlg = desk
	add_child(desk)
	desk.setup(campaign, player, _map._geo, func(path): return _texture(path))
	desk.changed.connect(func():
		changed.emit()
		refresh())
	desk.closed.connect(_card_closed)
	desk.start(_map.selected)

func diplomacy_actions(target: String) -> Array:
	## [label, callable, enabled, hint] for the player's dialog: target is the country of the selected region.
	var d = campaign.sim.diplomacy
	var w = campaign.world
	var out := []
	if target != "" and target != player and w.factions.has(target):
		var tn: String = w.factions[target].get("name", target)
		if w.at_war(player, target):
			out.append([Tx.t("Offer peace to %s") % tn, func(): return d.offer_peace(player, target), true, ""])
		else:
			var c: Dictionary = d.can_declare(player, target)
			out.append([Tx.t("Declare war on %s") % tn, func(): return d.declare(player, target), c["ok"], c["text"]])
		var al: String = w.alliance_of(target)
		if al in d.PACTS:
			var j: Dictionary = d.can_join(player, al)
			out.append([Tx.t("Join %s") % Tx.t(al), func(): return d.join(player, al), j["ok"], j["text"]])
	if w.alliance_of(player) != "":
		out.append([Tx.t("Leave %s") % Tx.t(w.alliance_of(player)), func(): return d.leave(player), w.enemies_of(player).is_empty(), "" if w.enemies_of(player).is_empty() else Tx.t("Cannot leave an alliance during a war")])
	# Special operations against the selected country, and restoring order at home.
	var ops = campaign.sim.ops
	if not ops.data_ops().is_empty():
		# Scenario operations (operations.json): each acts on a region; the selected one when it fits.
		var sel: String = _map.selected
		for op in ops.data_ops():
			var targets: Array = ops.data_targets(op, player)
			var id := str(op["id"])
			var cost := ", ".join(op.get("cost", {}).keys().map(func(k): return "%s %d" % [Say.pick("припасов" if k == "supply" else "людей", "supplies" if k == "supply" else "men"), int(op["cost"][k])]))
			var label := "%s (%s)" % [Lang.of(op.get("name", id)), cost]
			if sel != "" and sel in targets:
				out.append([label + " · " + str(w.regions[sel]["name"]), func(): return ops.run_data(id, player, sel), true, Lang.of(op.get("text", ""))])
			else:
				var why: String = Lang.of(op.get("text", ""))
				if ops.data_cooldown(op, player) > 0:
					why = Tx.one(Tx.t("Ready in %d turns") % ops.data_cooldown(op, player))
				elif not ops.data_can_afford(op, player):
					why = Say.short_of(op.get("cost", {}), func(k): return ops.sim.events.stat(player, k))
				elif targets.is_empty():
					why = Say.needs(str(op.get("target", "")))
				else:
					why = Tx.t("Select a fitting region: ") + ", ".join(targets.slice(0, 4).map(func(r): return str(w.regions[r]["name"])))
				out.append([label, func(): return {"text": why}, false, why])
	elif target != "" and target != player and w.factions.has(target):
		for op in ops.OPS:
			if ops.OPS[op].get("own", false):
				continue
			var chk: Dictionary = ops.can_run(player, op, target)
			var opname: String = op
			out.append([Tx.t(ops.OPS[op]["name"]),
				func(): return ops.run(player, opname, target), chk["ok"], chk["text"]])
	var sup: Dictionary = ops.can_run(player, "suppress", player)
	if ops.data_ops().is_empty():
		out.append([Say.pick("Навести порядок дома", "Restore order at home"), func(): return ops.run(player, "suppress", player), sup["ok"], sup["text"]])
	out.append([Say.pick("Поддержать дух страны", "Raise the country's spirits"), func(): return d.propaganda(player), true, Say.pick("По стране пройдут концерты и встречи с военными. Потребуется припасов: %d.", "Concerts and meetings with soldiers will be held across the country. Supplies needed: %d.") % int(d.PROPAGANDA["supply"])])
	out.append([Say.pick("Увеличить выплаты и починить транспорт", "Raise payments and repair public transport"), func(): return d.reforms(player), true, Say.pick("Деньги пойдут на пенсии и городской транспорт, это снизит недовольство. Потребуется припасов: %d.", "The money will go to pensions and public transport, which will reduce discontent. Supplies needed: %d.") % int(d.REFORMS["supply"])])
	return out

func open_power(page: String) -> void:
	## The desk of the ruler in the game of its own.
	if _event_dlg != null or campaign == null or campaign.phase != campaign.Phase.ORDERS or not campaign.sim.nation.active(player):
		return
	var desk = PowerDesk.new()
	_event_dlg = desk
	add_child(desk)
	desk.setup(campaign, player, _map._geo, func(path): return _texture(path))
	desk.changed.connect(func():
		changed.emit()
		refresh())
	desk.closed.connect(_card_closed)
	desk.start(page, _map.selected)
	_guide.opened({"land": "build", "world": "diplomacy"}.get(page, ""))

func open_diplomacy() -> void:
	if campaign == null or not campaign.sim.nation.active(player):
		return
	if campaign.sim.power.on():
		open_power("world")
		return
	var target: String = campaign.world.regions[_map.selected]["owner"] if _map.selected != "" else ""
	if _event_dlg == null:
		_cabinet().open_embassy(target, diplomacy_actions)

func cycle_aid() -> void:
	## The player's aid to the countries at war it backs: 0 -> 6 -> 12 -> 20% of supply.
	if campaign == null or campaign.sim.nation.aid_targets(player).is_empty():
		return
	campaign.sim.nation.cycle_aid(player)
	changed.emit()
	refresh()

func open_economy() -> void:
	## Peace, mobilised or war: a change holds for weeks, so it is chosen in a window that says what comes of it.
	if campaign != null and campaign.sim.power.on():
		open_power("country")
	elif campaign != null and campaign.phase == campaign.Phase.ORDERS and campaign.sim.nation.active(player) and _event_dlg == null:
		_cabinet().open_economy()

func _units_text(a: Dictionary) -> String:
	## An army in heads and machines.
	var parts := []
	for k in ForcesDesk.ALL:
		var n: int = ForcesDesk.Machines.men_of(a) if k == "people" else int(ForcesDesk.Machines.of(a).get(k, 0))
		if n > 0:
			parts.append("%s %s" % [ForcesDesk.kind_name(k).to_lower() if k != "ifv" else ForcesDesk.kind_name(k), ForcesDesk.num(n)])
	return ", ".join(parts)

func _about_movement(e: Dictionary) -> bool:
	## World news about risings stay in the log; the summary keeps state-level news (and new risings).
	if str(e.get("kind", "")) == "rising":
		return false
	for k in ["faction", "with", "a", "b"]:
		if e.has(k) and _is_side_movement(str(e[k])):
			return true
	return false

func _sent(o: Dictionary, side: String) -> int:
	## Men who go to the battle; a raid is one party and counts its squads as they are on the field.
	if o.has("men"):
		return int(o["men"][side])
	return campaign.bridge.State.SQUAD["rifles"] * int(o["sent"][side])
