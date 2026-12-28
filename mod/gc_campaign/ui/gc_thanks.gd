extends PanelContainer
## One small request in the corner of the map: after the first battle won in Defilade the player is asked what they think of the campaign.
## The rules of Nexus forbid asking for endorsements or donations: the words must never do that.
## It is asked once: whichever button closes it, it never comes back. That is kept with the settings of the interface (gc_text.gd),
## not in the save, so a new campaign does not ask again. The mod itself never goes online: only a click opens the browser.

const Look := preload("gc_style.gd")
const Say := preload("gc_say.gd")
const Tx := preload("../core/gc_text.gd")
const PAGE := "https://www.nexusmods.com/defilade/mods/315"
const KEY := "nexus"             # setting: nothing yet, "due" after the won battle, "done" when the card was closed

static var browser := func(url: String):          # tests put a function of their own here
	if DisplayServer.get_name() != "headless":
		OS.shell_open(url)

var _words: Label = null
var _go: Button = null
var _off: Button = null

static func open_page() -> void:
	browser.call(PAGE)

static func fought(won: bool) -> void:
	## A battle played in Defilade is over.
	if won and str(Tx.kept(KEY, "")) == "":
		Tx.keep(KEY, "due")

static func due() -> bool:
	return str(Tx.kept(KEY, "")) == "due"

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
	_go.pressed.connect(func():
		_done()
		open_page())
	h.add_child(_go)
	_off = Button.new()
	_off.pressed.connect(_done)
	h.add_child(_off)
	dress()

func sync(free: bool) -> void:
	## After every refresh of the screen; free = nothing else stands in this corner.
	visible = free and due()
	if visible:
		_words.text = Say.pick("Нравится кампания? Напишите на странице мода, что вы о ней думаете. Там же можно сообщить об ошибке.",
			"Enjoying the campaign? Tell us what you think on the mod page. You can also report a bug there.")
		_go.text = page_name()
		_off.text = Say.pick("Закрыть", "Close")

static func page_name() -> String:
	return Say.pick("Страница мода на Nexus", "Mod page on Nexus")

func _done() -> void:
	Tx.keep(KEY, "done")
	visible = false

func dress() -> void:
	theme = Look.theme()
	add_theme_stylebox_override("panel", Look.paper("sheet", Look.EDGE, 12, 8))
	_words.add_theme_color_override("font_color", Look.INK)
