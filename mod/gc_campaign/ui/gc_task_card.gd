extends Control
## The task card of a battle in Russian, Spanish or Ukrainian. Defilade writes the sentences of its own card (mission/mission_card.gd) only in English,
## so ours lies on top of it as its child: it comes and goes with the game's card and has its place, size and paper.
## The marker pen of the game's titles has no Cyrillic, so the title is in the hand of the tasks, only heavier.

const Tx := preload("../core/gc_text.gd")
const Look := preload("gc_style.gd")
const PAPER := Color(0.906, 0.878, 0.835)
const INK := Color(0.13, 0.12, 0.11)
const HAND := "res://Assets/UI/fonts/Caveat.ttf"
const LETTERS := {"es": "áéíóúñü¿¡ÁÉÍÓÚÑ", "uk": "абвгґдеєжзиіїйклмнопрстуфхцчшщьюяАБВГҐДЕЄЖЗИІЇЙКЛМНОПРСТУФХЦЧШЩЬЮЯ",
	"ru": "абвгдеёжзийклмнопрстуфхцчшщъыьэюяАБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ"}
const HEAD_SIZE := 24
const TASK_SIZE := 19
const LEAST := 9
const EDGE := 14.0
const WIDER := 1.5           # so much wider than the card of the game when a line needs it

var title := ""
var tasks := []            # gc_text_field.gd tasks()
var states := {}           # objective name -> Defilade's state of it
var _head: Font
var _hand: Font

static func lay(card: Control, title_: String, tasks_: Array) -> Control:
	var c = new()
	c.title = title_
	c.tasks = tasks_
	card.self_modulate = Color(1, 1, 1, 0)
	card.add_child(c)
	return c

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_hand = load(HAND) if ResourceLoader.exists(HAND) else null
	if not writes(_hand, Tx.lang):
		_hand = Look.font("hand")          # the handwriting of the computer: title and tasks change together
	_head = heavy(_hand)

static func writes(f: Font, lang: String) -> bool:
	## Has every letter of the language; one that is missing would come from another font in the middle of a word.
	if f == null:
		return false
	for c in str(LETTERS.get(lang, "")):
		if not f.has_char(c.unicode_at(0)):
			return false
	return true

static func heavy(f: Font) -> Font:
	var v := FontVariation.new()
	v.base_font = f
	var weight := TextServerManager.get_primary_interface().name_to_tag("weight")
	var axes: Dictionary = f.get_supported_variation_list()
	if axes.has(weight):
		v.variation_opentype = {weight: minf(700.0, float(axes[weight].y))}
	else:
		v.variation_embolden = 0.6
	return v

static func fit(f: Font, text: String, size_: int, room: float) -> int:
	## The size at which the line has room; a long name is written smaller, never cut off.
	while size_ > LEAST and f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_).x > room:
		size_ -= 1
	return size_

func wide(base: float) -> float:
	## The game's own width, or more for a long name.
	var need := _head.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, HEAD_SIZE).x
	for x in tasks:
		need = maxf(need, _hand.get_string_size(str(x["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, TASK_SIZE).x)
	return clampf(need + 2.0 * EDGE, base, base * WIDER)

func show_states(objectives: Array) -> void:
	for o in objectives:
		states[str(o["name"])] = str(o["state"])
	queue_redraw()

func _draw() -> void:
	var base: float = maxf(360.0, get_parent().size.x)
	var w := wide(base)
	draw_set_transform(Vector2((base - w) * 0.5, 0))          # it grows to both sides
	var room := w - 2.0 * EDGE
	draw_rect(Rect2(2, 3, w, 42.0 + 21.0 * tasks.size()), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(0, 0, w, 42.0 + 21.0 * tasks.size()), PAPER)
	draw_string(_head, Vector2(EDGE, 25), title, HORIZONTAL_ALIGNMENT_LEFT, -1, fit(_head, title, HEAD_SIZE, room), INK)
	var now := true            # the first task that is not done is the one in hand
	for i in tasks.size():
		var state := str(states.get(tasks[i]["name"], ""))
		var over := state in ["done", "failed"]
		var y := 47.0 + 21.0 * i
		var ink := Color(INK, 0.95 if now and not over else 0.5)
		var text := str(tasks[i]["text"])
		var big := fit(_hand, text, TASK_SIZE, room)
		draw_string(_hand, Vector2(EDGE, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, big, ink)
		if over:
			var end := _hand.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, big).x
			draw_line(Vector2(EDGE, y - 5.0), Vector2(EDGE + end, y - 5.0), Color(INK, 0.6), 1.5)
		else:
			now = false
