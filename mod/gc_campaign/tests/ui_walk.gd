extends SceneTree
## The first hour of a new player, walked by a machine through the real windows: the first screen, the story, the aim,
## the notes of the chief of staff, a plan, then weeks of turns with every card answered.
##   godot --headless --path mod/gc_campaign --script res://tests/ui_walk.gd -- PLAYER LANG WxH WEEKS
## Fails when a window does not fit the screen, a label is cut off, the walk gets stuck or an English or a Spanish screen has a text in another language on it.
## tools/run_core_tests.py runs it for both campaigns and every language.

const Campaign := preload("res://core/gc_campaign.gd")
const Tx := preload("res://core/gc_text.gd")
const Look := preload("res://ui/gc_style.gd")
const Saves := preload("res://core/gc_saves.gd")

var screen = null
var who := "UKR"
var lang := "ru"
var weeks := 6
var bad := {}
var seen := {}
var russian := {}
var _window: SubViewport = null
var europe := false
var power := false
var _quoted := RegEx.create_from_string("[«“]([^»”]+)[»”]")
var _cyr := RegEx.create_from_string("[А-Яа-яЁё]{3,}")
var _ru := RegEx.create_from_string("[ЫыЭэЁёЪъ]|(?<!\\p{L})(и|что|из|или|если|нет|бы)(?![\\p{L}-])|(?!Defilade|Nexus)\\b[A-Za-z]{4,}")          # what has no place on a Ukrainian screen

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	who = a[0] if a.size() > 0 else who
	europe = who.ends_with("+europe")          # POL+europe: the campaign of the common staff
	power = who.ends_with("+power")            # EGY+power: the game of its own
	who = who.trim_suffix("+europe").trim_suffix("+power")
	lang = a[1] if a.size() > 1 else lang
	var wh: PackedStringArray = (a[2] if a.size() > 2 else "1280x720").split("x")
	weeks = int(a[3]) if a.size() > 3 else weeks
	Tx.cfg = "user://ui_walk_%s_%s_%s.cfg" % [who, lang, "europe" if europe else ("power" if power else "")]          # never the player's own settings
	DirAccess.remove_absolute(Tx.cfg)
	Saves.root = Tx.cfg.trim_suffix(".cfg") + "_saves"
	_forget_saves()
	Tx.lang = lang
	Tx.unknown = {}
	_window = SubViewport.new()           # a headless root window has no size of its own
	_window.size = Vector2i(int(wh[0]), int(wh[1]))
	root.add_child(_window)
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, "UKR")
	screen = load("res://ui/gc_screen.gd").new()
	screen.data_dir = "res://data"
	screen.player = "UKR"
	screen.tactical = true
	screen.campaign = c
	screen.start_due = true
	screen.fight_requested.connect(func(_b):          # the game would play it; here the staff does
		screen.campaign.auto_resolve_pending()
		screen.refresh())
	screen.changed.connect(func():          # as main.gd does
		if screen.campaign.slot != "" or not screen.start_due:
			Saves.keep(screen.campaign))
	_window.add_child(screen)
	process_frame.connect(_walk, CONNECT_ONE_SHOT)

func _wait(n := 4) -> void:
	for i in n:
		await process_frame

func _walk() -> void:
	await _wait()
	_need(screen._event_dlg != null and screen._event_dlg.has_signal("language"), "the first screen opens by itself")
	_look("start")
	if europe:
		screen._event_dlg._eu = who
		screen._event_dlg._pick("EUROPE")
		await _wait()
		_look("common staff")
		screen._event_dlg._go(who)
	elif power:
		screen._event_dlg._open_power()
		await _wait()
		_look("a power of your own")
		screen._event_dlg._land = who
		screen._event_dlg._ruler = 1
		screen._event_dlg._build()
		await _wait()
		_look("a power of your own, " + who)
		_press(screen._event_dlg, 0, true)
	elif who in ["UKR", "RUS"]:
		_press(screen._event_dlg, 0 if who == "UKR" else 1, true)
	else:
		screen._event_dlg._sandbox = true
		screen._event_dlg._build()
		await _wait()
		_look("sandbox")
		screen._event_dlg._go(who)
	await _wait()
	_need(screen.player == who, "the chosen country is the player's")
	_need(screen._event_dlg != null, "the story of the campaign is told")
	await _cards("before the first week")
	_need(screen._guide.visible, "the chief of staff's first note is on the map")
	_look("map")
	await _desks()
	if power:
		await _reign()
	for i in weeks:
		if screen.campaign.world.winner != "":
			break
		var t: int = screen.campaign.world.turn
		screen.advisor()
		screen.end_turn()
		await _cards("week %d" % t)
		if screen.campaign.phase == screen.campaign.Phase.BATTLES:
			screen.resolve_pending()
			await _cards("battles of week %d" % t)
		if screen.campaign.world.winner == "" and screen.campaign.world.turn == t:
			_note("the week %d does not end" % t)
			break
		_look("map")
	var played: int = screen.campaign.world.turn - 1
	await _again()
	_forget_saves()
	DirAccess.remove_absolute(Tx.cfg)
	for k in Tx.unknown:
		_note("no %s: %s" % [lang, k])
	for k in bad:
		print("FAIL ui_walk %s %s: %s" % [who, lang, k])
	if lang != "ru" and not russian.is_empty():
		print("FAIL ui_walk %s %s: %d Russian texts on the screens, first of them:" % [who, lang, russian.size()])
		for k in russian.keys().slice(0, 12):
			print("    %s: %s" % [russian[k], k.left(110)])
	if bad.is_empty() and (lang == "ru" or russian.is_empty()):
		print("ok   ui_walk %s %s: %d windows, %d weeks" % [who, lang, seen.size(), played])
	quit(0 if bad.is_empty() and russian.is_empty() else 1)

func _need(ok: bool, what: String) -> void:
	if not ok:
		_note("not so: " + what)

func _note(what: String) -> void:
	bad[what] = true

func _cards(when: String) -> void:
	## Answers whatever is on the desk until the map is free.
	var same := 0
	var last = null
	for i in 60:
		await _wait(3)
		var d = screen._event_dlg
		if d == null or not is_instance_valid(d) or d.is_queued_for_deletion():
			await _wait(3)
			if screen._event_dlg == null:
				return
			continue
		_look(when)
		same = same + 1 if d == last else 0
		last = d
		if same > 5 or not _press(d, i, false):       # a desk, not a card: it is left by its cross
			d._close() if d.has_method("_close") else d.queue_free()
	_note("cards without end, " + when)

func _press(d: Node, n: int, big: bool) -> bool:
	## An answer of the card: the n-th of its live buttons (a different one each time, so that the walk sees more).
	var live := d.find_children("*", "Button", true, false).filter(func(b): return not b.disabled and b.is_visible_in_tree() \
		and not (b is CheckBox) and not (b is OptionButton) and b.text != "✕" and (not big or b.custom_minimum_size.y == 40))
	if live.is_empty():
		return false
	(live[n % live.size()] as Button).pressed.emit()
	return true

func _desks() -> void:
	for x in [["open_offensives", ["new"]], ["open_forces", ["forces"]], ["open_forces", ["week"]], ["open_politics", []], ["open_staff", []], ["open_europe", ["staff"]], ["open_europe", ["people"]], ["open_diplomacy", []],
			["open_focus", []], ["open_strikes", []], ["choose_country", []]]:
		screen.callv(x[0], x[1])
		await _wait()
		if screen._event_dlg != null:
			_look(x[0])
			screen._event_dlg._close()
			await _cards(x[0])
	await _armies()
	await _hints()
	await _saves()
	_need(screen._guide.visible, "the chief of staff still has something to say when the supply desk opens")
	screen.open_supply()
	await _wait()
	_look("open_supply")
	for i in 2:            # the theme changes while the desk is open, there and back
		screen.toggle_night()
		await _wait()
		var paper: Color = Look.theme().get_stylebox("normal", "Button").bg_color
		for b in screen._supply.find_children("*", "Button", true, false):
			if b.get_theme_stylebox("normal").bg_color != paper:
				_note("the supply desk keeps the buttons of the other theme: " + b.text)
	_need(not screen._guide.visible or not screen._guide.get_global_rect().intersects(screen._supply._plate.get_global_rect()), "the chief of staff's note lies on the supply desk")
	_need(not screen._guide.visible or screen._map.get_global_rect().grow(1.0).encloses(screen._guide.get_global_rect()), "the note leaves the map")
	screen.open_supply()
	await _wait()

func _reign() -> void:
	## The three pages of the ruler's desk: every region, a building, every kind of neighbour, a treaty, a letter, captured land.
	var c = screen.campaign
	var w = c.world
	w.factions[who]["stock"]["supply"] = 5000.0
	screen.open_power("country")
	await _wait()
	_look("the country")
	screen._event_dlg.tab = "land"
	for id in w.regions_of(who).slice(0, 4):
		screen._event_dlg.region = id
		screen._event_dlg._build()
		await _wait()
		_look("a region")
	screen._event_dlg._do(c.build(who, str(w.factions[who]["capital"]), "admin"))
	await _wait()
	_look("a building")
	var near: Array = c.sim.diplomacy.neighbours(who).filter(func(f): return f != who)
	if not near.is_empty():
		var id: String = w.regions_of(near[0])[0]
		var was: String = w.regions[id]["owner"]
		w.set_owner(id, who)
		c.sim.estate.on_capture(id)
		screen._event_dlg.region = id
		screen._event_dlg._build()
		await _wait()
		_look("captured land")
		w.set_owner(id, was)
		c.sim.pacts._write(near[0], who, {"kind": "trade"})
		c.sim.pacts._write(near[-1], who, {"kind": "energy", "n": 1})
	screen._event_dlg.tab = "world"
	for f in near.slice(0, 4) + ["DEU", "RUS"].filter(func(x): return x != who):
		screen._event_dlg.other = f
		screen._event_dlg._build()
		await _wait()
		_look("a country")
		var o := {"kind": "trade"}
		screen._event_dlg._open = JSON.stringify(o)
		screen._event_dlg._do(c.sim.pacts.offer(who, f, o))
		await _wait()
		_look("a treaty")
	if not near.is_empty() and c.sim.pacts.can_declare(who, near[-1])["ok"]:
		screen._event_dlg.other = near[-1]
		screen._event_dlg._do(c.sim.pacts.declare(who, near[-1]))
		await _wait()
		_look("a war")
	screen._event_dlg._close()
	await _cards("the ruler's desk")

func _forget_saves() -> void:
	if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(Saves.root)):
		for g in Saves.games():
			Saves.drop_game(g["slot"])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Saves.root))

func _saves() -> void:
	## A save under a name, another campaign beside it, and back to the first through the list on the first screen.
	var slot: String = screen.campaign.slot
	_need(slot != "" and Saves.games().size() == 1, "the campaign has saved itself")
	screen.open_saves()
	await _wait()
	_look("open_saves")
	screen._event_dlg._title = "Defilade 1"
	screen._event_dlg._save_now()
	await _wait()
	_look("saved")
	_need(Saves.games()[0]["saves"].any(func(s): return s["title"] == "Defilade 1"), "the player's save is in the list")
	screen._event_dlg._close()
	await _cards("open_saves")
	screen.player = "POL" if who != "POL" else "FRA"
	screen.new_campaign(7)
	await _cards("another campaign")
	_need(Saves.games().size() == 2 and screen.campaign.slot != slot, "the new campaign stands beside the first")
	screen.choose_country()
	await _wait()
	_look("start with saves")
	screen._event_dlg._saves()
	await _wait()
	_look("two campaigns")
	screen._event_dlg._sure = slot          # the first click on "delete"
	screen._event_dlg._draw_saves()
	await _wait()
	_look("delete a campaign")
	screen._event_dlg._close()
	screen.load_saved(Saves.games().filter(func(g): return g["slot"] == slot)[0]["saves"][0]["path"])
	await _cards("back to the first campaign")
	_need(screen.player == who and screen.campaign.player == who and screen.campaign.slot == slot, "the first campaign goes on")

func _armies() -> void:
	## Through the clicks of the map: pick, march, divide, join, give to a front, enter an enemy district.
	var w = screen.campaign.world
	var K = screen.campaign.sim.command
	screen.open_fronts()
	await _wait()
	_look("open_fronts")
	screen._event_dlg._close()
	await _wait()
	var large: Array = w.armies_of(who).filter(func(x): return K.can_split(x)["ok"])
	if large.is_empty():            # a country with one small army has nothing to divide
		print("     no army of %s can be divided, the walk skips the orders" % who)
		return
	var a: Dictionary = large[0]
	screen._on_army(a["id"], false)
	await _wait()
	_need(screen._bar.visible and screen.hand == [a["id"]], "the bar shows the army in hand")
	_look("the bar")
	var near: Array = w.around(a["region"], who).filter(func(r): return w.regions[r]["owner"] == who)
	if not near.is_empty():
		screen._on_hover(near[0])
		screen.order_to(near[0])
		_need(K.duty(a)["kind"] == "march", "a right click sends the army")
		screen._on_bar("stop")
		_need(K.idle(a), "and it can be halted")
	screen._on_bar("split")
	await _wait()
	_look("divide")
	screen._event_dlg._foot.get_child(0).pressed.emit()
	await _wait(8)
	_need(w.armies_in(a["region"], who).size() >= 2 and screen.hand[0] != a["id"], "there are two armies now")
	screen._on_army(a["id"], true)
	await _wait()
	_look("two armies")
	screen._on_bar("join")
	_need(screen.hand.size() == 1, "and one again")
	var targets: Array = screen.campaign.sim.offensives.targets(who)
	if not targets.is_empty():
		for x in w.armies_of(who):
			var foe: Array = targets.filter(func(t): return K.can_attack(x["id"], t)["ok"])
			if not foe.is_empty():
				screen._on_army(x["id"], false)
				screen.order_to(foe[0])
				await _wait()
				_need(screen._event_dlg != null, "an enemy district asks how to attack")
				_look("attack")
				screen._event_dlg._close()
				await _wait()
				break
	screen.clear_orders()
	screen._on_bar("close")
	await _wait()

func _hints() -> void:
	## The economy is changed in a window and never by one click; every hint with a link leads somewhere; every button says what it does.
	var fd: Dictionary = screen.campaign.world.factions[who]
	var was := str(fd["posture"])
	screen._buttons["posture"].pressed.emit()
	await _wait()
	_need(screen._event_dlg != null and str(fd["posture"]) == was, "the economy button opens a window and changes nothing")
	_look("open_economy")
	screen._event_dlg._close()
	await _wait()
	for x in screen.advice():
		if not "[url=" in x:
			continue
		var to: String = x.get_slice("[url=", 1).get_slice("]", 0)
		screen._follow(to)
		await _wait()
		_need(screen._event_dlg != null or screen._supply != null or to.begins_with("region:") and screen._map.selected != "", "the hint %s leads somewhere" % to)
		if screen._event_dlg != null:
			_look("hint " + to)
			screen._event_dlg._close()
		if screen._supply != null:
			screen.open_supply()
		await _wait()
	screen.select("")
	await _wait()
	var note: bool = screen._guide.visible
	screen._map.legend_open = true
	screen._map.legend_moved.emit()
	await _wait()
	_need(not screen._guide.visible, "the chief's note does not lie on the open legend")
	screen._map.legend_open = false
	screen._map.legend_moved.emit()
	await _wait()
	_need(screen._guide.visible == note, "the note comes back when the legend is folded")
	await _thanks()
	for k in screen._buttons:
		var b: Button = screen._buttons[k]
		_need(not b.is_visible_in_tree() or b.tooltip_text != "" or k == "lang", "the button %s says what it does" % k)

func _thanks() -> void:
	## The request for an opinion of the mod: after a won battle, in the corner the chief's note leaves free, and never again once it is closed.
	var card = screen._thanks
	var done: int = screen._guide.at()
	_need(not card.visible, "nobody is asked before a battle is won")
	screen.Thanks.fought(true)
	screen.refresh()
	await _wait()
	_need(not (card.visible and screen._guide.visible), "the request waits for the chief's note")
	screen.campaign.world.factions[screen.player]["guide"] = screen.Guide.END
	screen.refresh()
	await _wait()
	_need(card.visible, "the request is on the map")
	var r: Rect2 = card.get_global_rect()
	_need(screen._map.get_global_rect().grow(1.0).encloses(r), "the request leaves the map: %s" % r)
	_need(not screen._bar.visible or not r.intersects(screen._bar.get_global_rect()), "the request lies on the armies")
	_need(card._go.get_minimum_size().x + card._off.get_minimum_size().x <= r.size.x, "both buttons of the request fit")
	_look("thanks")
	card._off.pressed.emit()
	screen.Thanks.fought(true)
	screen.refresh()
	await _wait()
	_need(not card.visible, "a closed request does not come back")
	screen.campaign.world.factions[screen.player]["guide"] = done
	screen.refresh()
	await _wait()

func _again() -> void:
	## A new campaign keeps nothing of the old one on the screen.
	var there: Array = screen.campaign.world.regions_of("UKR" if who != "UKR" else "RUS")
	screen.select(there[0])
	screen.news_queue = ["x"]
	screen.player = "PRT"
	screen.new_campaign(5)
	await _wait()
	_need(screen._map.selected == "" and screen.hand.is_empty() and screen.news_queue.is_empty() and screen.turn_news.is_empty(), "a new campaign starts with a clean desk")
	_need(screen._title.text.begins_with(screen._owner_name("PRT")), "the heading is the new country's: " + screen._title.text)

func _quotes(where: String) -> void:
	## A hint that names a button names it as the button does now.
	var there: Array = screen._buttons.values().filter(func(b): return b.visible).map(func(b): return b.text.to_upper())
	var said: Array = screen.advice()
	if screen._guide.visible:
		said = said + [screen._guide._words.text]
	for s in said:
		for m in _quoted.search_all(s):
			if not m.get_string(1).to_upper() in there:
				_note("%s: no button is called %s: %s" % [where, m.get_string(), s])

func _look(where: String) -> void:
	seen[where] = true
	if screen._event_dlg == null:
		_quotes(where)
	var frame := Rect2(Vector2.ZERO, Vector2(_window.size)).grow(1.0)
	var top = screen._event_dlg if screen._event_dlg != null else screen
	if top != screen and "_plate" in top and top._plate != null and is_instance_valid(top._plate) and not frame.encloses(top._plate.get_global_rect()):
		_note("%s: the window %s is bigger than the screen %s" % [where, top._plate.get_global_rect(), _window.size])
	for x in top.find_children("*", "Control", true, false):
		if x is Look.Gauge and x.is_visible_in_tree():
			var gf: Font = x.get_theme_default_font()
			var need := gf.get_string_size(x.label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + gf.get_string_size(x.value, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 10.0
			if need > x.size.x + 1.0:
				_note("%s: «%s … %s» does not fit its line (%d of %d)" % [where, x.label, x.value, need, x.size.x])
		if not (x is Label or x is Button or x is RichTextLabel) or not x.is_visible_in_tree():
			continue
		var s: String = x.get_parsed_text() if x is RichTextLabel else x.text
		if s == "":
			continue
		if lang != "ru" and not s in Tx.LANGS.values() and (_ru if lang == "uk" else _cyr).search(s.get_slice({"en": "Photo: ", "es": "Foto: ", "uk": "Фото: "}[lang], 0)) != null:          # a photographer keeps his name
			russian[((_ru.search(s).get_string() + " | ") if lang == "uk" else "") + s.left(140).replace("\n", " ")] = where
		if x is Button and x.clip_text and not (x is OptionButton):
			var f: Font = x.get_theme_font("font")
			var wide := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, x.get_theme_font_size("font_size")).x
			if wide > x.size.x + 1.0:
				_note("%s: «%s» does not fit its button (%d of %d)" % [where, s, wide, x.size.x])
