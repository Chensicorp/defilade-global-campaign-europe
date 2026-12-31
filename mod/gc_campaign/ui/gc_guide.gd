extends PanelContainer
## The chief of staff's notes for the first weeks: one short note at a time in the corner of the map, and a red frame
## around the button it speaks of. A note goes away when the player has done what it says. Nothing here changes the game.
## How far the player has read is kept in the save: factions[player].guide (the number of notes done, END when finished).

const Look := preload("gc_style.gd")
const Say := preload("gc_say.gd")
const END := 99
const LAST_WEEK := 6             # nobody reads notes after this

signal moved

var campaign = null
var player := ""
var button := ""                 # key of the button in the side panel the note speaks of
var face: Texture2D = null
var _words: Label = null
var _next: Button = null

func _init() -> void:
	visible = false

func build(picture: Texture2D) -> void:
	face = picture
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	Look.photo(row, face, 92.0, -2.0).clip = true
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 380
	row.add_child(v)
	_words = Label.new()
	_words.autowrap_mode = TextServer.AUTOWRAP_WORD
	_words.add_theme_font_size_override("font_size", 15)
	dress()
	_words.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_words)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	v.add_child(h)
	_next = Button.new()
	_next.pressed.connect(func(): _done())
	h.add_child(_next)
	var off := Button.new()
	off.name = "off"
	off.pressed.connect(func(): _mark(END))
	h.add_child(off)

static func notes(c, who: String) -> Array:
	## [id, text, button it speaks of], in order. A country at peace has nobody to attack.
	var war: bool = not c.sim.offensives.targets(who).is_empty()
	var out := [["look", Say.pick("Фишки с числами на карте обозначают армии, число показывает, сколько в них солдат. Щёлкните свою фишку, затем правой кнопкой район, куда ей идти: на карте появятся путь и срок. Внизу можно разделить армию, объединить её с другой или передать фронту.", "The counters on the map are armies, and the number is how many soldiers they have. Click a counter of yours, then right-click the district it should go to: the map will show the road and the time. At the bottom you can divide the army, join it with another or give it to a front."), ""]]
	if war:
		out.append(["plan", Say.pick("Наступление нужно готовить несколько недель. Откройте «Штаб операций»: там уже лежит план, который советует штаб. Его можно утвердить сразу или выбрать другую цель и другие войска.", "An offensive takes several weeks to prepare. Open “Operations”: the staff's own plan is already on the table. You can approve it at once or choose another target and other troops."), "offensive"])
	elif not c.sim.power.on():
		out.append(["focus", Say.pick("Сейчас страна ни с кем не воюет. Это время можно использовать для подготовки: выберите государственную программу, например строительство заводов или дорог.", "The country is not at war at present. Use this time to prepare: choose a state programme, such as building factories or roads."), "focus"])
	if c.sim.power.on():
		out.append(["build", Say.pick("Откройте окно «Стройка» и выберите область. Завод делает машины, промышленная зона увеличивает доход, а там, где есть военная база, можно набирать войска. Стройка длится несколько недель.", "Open “Construction” and choose a region. A factory makes vehicles, an industrial zone raises income, and troops can be raised where there is a military base. Building takes several weeks."), "build"])
		out.append(["diplomacy", Say.pick("В окне «Другие страны» видно, как к нам относятся и почему. Начните с торговых договоров: они приносят деньги обеим сторонам.", "“Other countries” shows how others feel about us and why. Begin with trade treaties: they bring money to both sides."), "diplomacy"])
	out.append(["turn", Say.pick("Один ход длится неделю. Отдайте приказы и нажмите «Конец хода», чтобы войска и правительство их выполнили.", "One turn lasts a week. Give your orders and press “End turn” so that the troops and the government carry them out."), "turn"])
	if war:
		out.append(["forces", Say.pick("В разделе «Люди и техника» показано, каким армиям не хватает солдат и машин. Там же можно отправить им пополнение.", "The “Men and machines” page shows which armies are short of soldiers and vehicles. You can also send them reinforcements there."), "forces"])
		out.append(["battle", Say.pick("Перед крупным боем появится карточка с выбором. Вы можете сами командовать боем в Defilade или поручить его местному командиру. После боя вы вернётесь на карту.", "Before a major battle a card with a choice will appear. You can command the battle yourself in Defilade or leave it to the local commander. After the battle you will return to the map."), ""])
	return out

func at() -> int:
	return int(campaign.world.factions[player].get("guide", 0)) if campaign != null and campaign.world.factions.has(player) else END

func note() -> Array:
	if at() == END:
		return []
	var list := notes(campaign, player)
	return list[at()] if at() < list.size() else []

func sync(selected: String) -> void:
	## After every refresh of the screen: is the note's work done?
	button = ""
	if at() == END or campaign.world.winner != "" or int(campaign.world.turn) > LAST_WEEK:
		visible = false
		return
	var n := note()
	while not n.is_empty() and _is_done(str(n[0]), selected):
		campaign.world.factions[player]["guide"] = at() + 1
		n = note()
	if n.is_empty():
		campaign.world.factions[player]["guide"] = END
		visible = false
		return
	button = str(n[2])
	_words.text = n[1]
	_next.text = Say.pick("Понятно", "Understood")
	find_child("off", true, false).text = Say.pick("Закрыть подсказки", "Close the hints")
	visible = true

func _is_done(id: String, selected: String) -> bool:
	match id:
		"look":
			return int(campaign.world.turn) > 2 or selected != "" and campaign.world.armies_in(selected).any(func(a): return a["faction"] == player)
		"plan":
			return not campaign.sim.offensives.prepared_of(player).is_empty()
		"focus":
			return not campaign.sim.focus.current(player).is_empty()
		"turn":
			return int(campaign.world.turn) > 1
	return false

func opened(what: String) -> void:
	## The player has opened the desk the note speaks of.
	var n := note()
	if not n.is_empty() and str(n[0]) == what:
		_done()

func _done() -> void:
	_mark(at() + 1)

func _mark(n: int) -> void:
	campaign.world.factions[player]["guide"] = n
	moved.emit()

func dress() -> void:
	theme = Look.theme()
	add_theme_stylebox_override("panel", Look.paper("sheet", Look.EDGE, 12, 8))
	if _words != null:
		_words.add_theme_color_override("font_color", Look.INK)
