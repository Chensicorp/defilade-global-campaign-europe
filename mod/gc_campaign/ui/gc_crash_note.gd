extends PanelContainer
## In the corner of the map after a session that broke off: where the file for the author lies. The mod sends nothing itself.

const Look := preload("gc_style.gd")
const Say := preload("gc_say.gd")

signal closed
static var show_file := func(path: String):          # tests put a function of their own here
	if DisplayServer.get_name() != "headless":
		OS.shell_show_in_file_manager(ProjectSettings.globalize_path(path))

var report := ""                 # the file of core/gc_crash.gd, "" = nothing to tell
var _words: Label = null
var _go: Button = null
var _off: Button = null

func _init() -> void:
	visible = false
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 400
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	_words = Label.new()
	_words.autowrap_mode = TextServer.AUTOWRAP_WORD
	_words.add_theme_font_size_override("font_size", 15)
	v.add_child(_words)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	_go = Button.new()
	_go.pressed.connect(func(): show_file.call(report))
	h.add_child(_go)
	_off = Button.new()
	_off.pressed.connect(func():
		report = ""
		visible = false
		closed.emit())
	h.add_child(_off)
	dress()

func sync(free: bool) -> void:
	visible = free and report != ""
	if visible:
		_words.text = Say.pick("Прошлый раз Defilade закрылась неожиданно. Мод записал, что происходило перед этим. Пришлите этот файл на страницу мода, если хотите помочь найти причину. Сам мод ничего не отправляет.",
			"Defilade closed unexpectedly last time. The mod wrote down what happened before that. Send this file to the mod page if you want to help find the cause. The mod itself sends nothing.")
		_go.text = Say.pick("Показать файл", "Show the file")
		_off.text = Say.pick("Закрыть", "Close")

func dress() -> void:
	theme = Look.theme()
	add_theme_stylebox_override("panel", Look.paper("sheet", Look.EDGE, 12, 8))
	_words.add_theme_color_override("font_color", Look.INK)
