extends SceneTree
## The first hour of a new player, walked by a machine through the real windows: the first screen, the story, the aim,
## the notes of the chief of staff, a plan, then weeks of turns with every card answered.
##   godot --headless --path mod/gc_campaign --script res://tests/ui_walk.gd -- PLAYER LANG WxH WEEKS
## Fails when a window does not fit the screen, a label is cut off, the walk gets stuck or an English or a Spanish screen has a text in another language on it.
## tools/run_core_tests.py runs it for both campaigns and every language.

const Campaign := preload("res://core/gc_campaign.gd")
const Tx := preload("res://core/gc_text.gd")
const Look := preload("res://ui/gc_style.gd")

var screen = null
var who := "UKR"
var lang := "ru"
var weeks := 6
var bad := {}
var seen := {}
var russian := {}
var _window: SubViewport = null
var _cyr := RegEx.create_from_string("[А-Яа-яЁё]{3,}")

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	who = a[0] if a.size() > 0 else who
	lang = a[1] if a.size() > 1 else lang
	var wh: PackedStringArray = (a[2] if a.size() > 2 else "1280x720").split("x")
	weeks = int(a[3]) if a.size() > 3 else weeks
	Tx.cfg = "user://ui_walk_%s_%s.cfg" % [who, lang]          # never the player's own settings
	DirAccess.remove_absolute(Tx.cfg)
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
	_window.add_child(screen)
	process_frame.connect(_walk, CONNECT_ONE_SHOT)

func _wait(n := 4) -> void:
	for i in n:
		await process_frame

func _walk() -> void:
	await _wait()
	_need(screen._event_dlg != null and screen._event_dlg.has_signal("language"), "the first screen opens by itself")
	_look("start")
	if who in ["UKR", "RUS"]:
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
	DirAccess.remove_absolute(Tx.cfg)
	if lang == "es":
		for k in Tx.unknown:
			_note("no Spanish: " + k)
	for k in bad:
		print("FAIL ui_walk %s %s: %s" % [who, lang, k])
	if lang != "ru" and not russian.is_empty():
		print("FAIL ui_walk %s %s: %d Russian texts on the screens, first of them:" % [who, lang, russian.size()])
		for k in russian.keys().slice(0, 12):
			print("    %s: %s" % [russian[k], k.left(110)])
	if bad.is_empty() and (lang == "ru" or russian.is_empty()):
		print("ok   ui_walk %s %s: %d windows, %d weeks" % [who, lang, seen.size(), screen.campaign.world.turn - 1])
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
	for x in [["open_offensives", ["new"]], ["open_forces", ["forces"]], ["open_forces", ["week"]], ["open_politics", []], ["open_staff", []], ["open_diplomacy", []],
			["open_focus", []], ["open_strikes", []], ["choose_country", []]]:
		screen.callv(x[0], x[1])
		await _wait()
		if screen._event_dlg != null:
			_look(x[0])
			screen._event_dlg._close()
			await _cards(x[0])
	await _armies()
	_need(screen._guide.visible, "the chief of staff still has something to say when the supply desk opens")
	screen.open_supply()
	await _wait()
	_look("open_supply")
	_need(not screen._guide.visible or not screen._guide.get_global_rect().intersects(screen._supply._plate.get_global_rect()), "the chief of staff's note lies on the supply desk")
	_need(not screen._guide.visible or screen._map.get_global_rect().grow(1.0).encloses(screen._guide.get_global_rect()), "the note leaves the map")
	screen.open_supply()
	await _wait()

func _armies() -> void:
	## Through the clicks of the map: pick, march, divide, join, give to a front, enter an enemy district.
	var w = screen.campaign.world
	var K = screen.campaign.sim.command
	screen.open_fronts()
	await _wait()
	_look("open_fronts")
	screen._event_dlg._close()
	await _wait()
	var a: Dictionary = w.armies_of(who).filter(func(x): return K.can_split(x)["ok"])[0]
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

func _look(where: String) -> void:
	seen[where] = true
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
		if lang != "ru" and s != "Русский" and _cyr.search(s.get_slice({"ru": "Фото: ", "en": "Photo: ", "es": "Foto: "}[lang], 0)) != null:          # a photographer keeps his name
			russian[_cyr.sub(s, "$0").left(140).replace("\n", " ")] = where
		if x is Button and x.clip_text and not (x is OptionButton):
			var f: Font = x.get_theme_font("font")
			var wide := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, x.get_theme_font_size("font_size")).x
			if wide > x.size.x + 1.0:
				_note("%s: «%s» does not fit its button (%d of %d)" % [where, s, wide, x.size.x])
