extends CanvasLayer
## The sheet between the map and a battle. On that way Defilade passes through its own main menu and builds or takes down a field; the player
## sees neither, only what is going on. While it hangs, no click and no key reaches what is under it. It never hangs for good: see LIMIT.

const Style := preload("gc_style.gd")
const Say := preload("gc_say.gd")
const LIMIT := 240.0        # seconds; a field that did not come up is given up by main.gd long before
const LIMIT_BACK := 60.0
const SLOW := 60.0          # after that it says that it takes longer than usual
const FADE := 0.35

signal stuck                # it hung for its whole limit: whoever hung it lost his way

var up := false
var _page: Control = null
var _title: Label = null
var _under: Label = null
var _line: Label = null
var _more: Label = null
var _bar: Control = null
var _limit := LIMIT
var _age := 0.0
var _hold := 0.0
var _slow := ""
var _fade := 0.0
var _then := 0
var _esc := false           # the film takes Esc itself

func _init() -> void:
	layer = 4000            # over the map, Defilade's windows and the buttons of the mod loader
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false

func _build() -> void:
	## Anew every time: the player may have changed the language or the paper on the map.
	if _page != null:
		_page.free()
	_page = Panel.new()
	_page.theme = Style.theme()
	_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.add_theme_stylebox_override("panel", Style.paper("folder", Style.EDGE, 0.0, 0))
	_page.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_page)
	var mid := CenterContainer.new()
	mid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.add_child(mid)
	var sheet := PanelContainer.new()
	sheet.custom_minimum_size = Vector2(760, 0)
	sheet.add_theme_stylebox_override("panel", Style.paper("sheet", Style.EDGE, 34.0, 8))
	mid.add_child(sheet)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	sheet.add_child(box)
	_title = _text(box, 30, Style.HEAD, "head")
	_under = _text(box, 16, Style.FAINT)
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(0, 6)
	_bar.draw.connect(_draw_bar)
	box.add_child(_bar)
	_line = _text(box, 19, Style.INK)
	_more = _text(box, 15, Style.FAINT)

func _text(box: Control, size: int, ink: Color, kind := "text") -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", Style.font(kind))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", ink)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(l)
	return l

func _hang(title: String, under: String, line: String, more: String, slow: String, limit: float) -> void:
	_build()
	_title.text = title
	_under.text = under
	_under.visible = under != ""
	_line.text = line
	_more.text = more
	_slow = slow
	_limit = limit
	_esc = false
	_age = 0.0
	_hold = 0.0
	_fade = 0.0
	_then = Time.get_ticks_msec()
	up = true
	visible = true
	if is_inside_tree() and get_parent() == get_tree().root:
		get_tree().root.move_child(self, -1)          # the last in the tree is the first to get a click

func going(title: String, under: String) -> void:
	_hang(title, under, Say.pick("Загружается поле боя", "Loading the battlefield"),
		Say.pick("Бой начнётся сам, как только войска займут позиции.", "The battle will start by itself once the troops are in position."),
		Say.pick("Загрузка идёт дольше обычного. Если поле не появится, бой проведёт командир, а вы вернётесь на карту.", "Loading is taking longer than usual. If the field does not appear, the commander will fight the battle and you will return to the map."), LIMIT)

func back(title: String) -> void:
	_hang(title, "", Say.pick("Бой окончен. Возвращаемся на карту кампании", "The battle is over. Returning to the campaign map"),
		Say.pick("Итоги боя уже сохранены.", "The result of the battle is already saved."), "", LIMIT_BACK)

func no_field(title: String) -> void:
	_hang(title, "", Say.pick("Поле боя не загрузилось", "The battlefield did not load"),
		Say.pick("Бой провёл командир на месте. Возвращаемся на карту кампании.", "The commander on the spot fought the battle. Returning to the campaign map."), "", LIMIT_BACK)
	_hold = 4.0

func no_battle(title: String) -> void:
	_hang(title, "", Say.pick("Бой не удалось начать", "The battle could not be started"),
		Say.pick("Он ждёт вас на карте. Попробуйте ещё раз или поручите его командиру.", "It is waiting for you on the map. Try again or leave it to the commander."), "", LIMIT_BACK)
	_hold = 5.0
	lift()

func filming(on: bool) -> void:
	_hang(Say.pick("Съёмка роликов об ударах", "Filming the strikes"), "", Say.pick("Готовим площадку для съёмки…", "Preparing the set…") if on else Say.pick("Возвращаемся на карту кампании", "Returning to the campaign map"), "", "", LIMIT if on else LIMIT_BACK)
	_esc = on

func lift() -> void:
	## Off as soon as the text has hung long enough to be read.
	if up and _fade == 0.0:
		_fade = FADE

func _process(_d: float) -> void:
	if not visible:
		return
	var now := Time.get_ticks_msec()
	pass_time(minf((now - _then) / 1000.0, 1.0))           # not the engine's delta: a battle runs at other speeds; and a long hitch is no waiting
	_then = now

func pass_time(sec: float) -> void:
	_age += sec
	_bar.queue_redraw()
	if _slow != "" and _age > SLOW:
		_more.text = _slow
	if _fade > 0.0 and _age >= _hold:
		up = false
		_fade -= sec
		_page.modulate.a = clampf(_fade / FADE, 0.0, 1.0)
		if _fade <= 0.0:
			_fade = 0.0
			visible = false
	elif up and _age > _limit:
		stuck.emit()
		lift()

func _input(e: InputEvent) -> void:
	if up and not (_esc and e is InputEventKey and e.keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()

func _draw_bar() -> void:
	## It moves, so the player sees that the game has not frozen; it promises no percent, Defilade tells none.
	var w := _bar.size.x
	var part := w * 0.22
	_bar.draw_rect(Rect2(0, 1, w, 4), Style.ink("GROOVE"))
	_bar.draw_rect(Rect2((w - part) * (0.5 - 0.5 * cos(_age * 1.6)), 0, part, 6), Style.HEAD)
