extends "gc_offensive_menu.gd"
## The first screen of the campaign: the language, whose war to lead, how hard it will be.
## The campaign "Europe" is one for every European country of the alliance (core/gc_europe.gd).
## Ukraine and Russia have a story and an end of their own; every other country is a sandbox.
## The levels come from core/gc_difficulty.gd.

signal chosen(id: String, book: String)
signal language(lang: String)

const ASLEEP := ["IRN", "IRQ", "KAZ", "KWT", "SAU", "ISL"]     # no data for an economy, or no army: nothing to play with
const Difficulty := preload("../core/gc_difficulty.gd")
const EuropeDesk := preload("gc_europe_desk.gd")
const Thanks := preload("gc_thanks.gd")

var choices := []                # [[id, name, colour], ...]
var running := false             # a campaign is under way: it can be continued, and a new one replaces it
var _sure := ""                  # the country whose start waits for a second click
var _sandbox := false
var _europe := false             # the page of the campaign "Europe"
var _eu := ""                    # ... and the country picked on it

func begin(countries: Array, under_way: bool) -> void:
	choices = countries
	running = under_way
	resized.connect(_build)
	_build()

func _build() -> void:
	if campaign == null or size.y < 100.0:
		return
	for c in get_children():
		remove_child(c)
		c.queue_free()
	if _sandbox:
		_countries()
	elif _europe:
		_common_staff()
	else:
		_front_page()

func _go(id: String) -> void:
	## A new campaign erases the one under way: that takes a second click.
	if running and _sure != id:
		_sure = id
		_build()
		return
	_close()          # first: the screen forgets this window, then opens the story of the new campaign
	chosen.emit(id, "europe" if _europe else "")

func _go_text(id: String, label: String) -> String:
	return Say.pick("Текущая кампания будет удалена. Начать новую?", "The current campaign will be deleted. Start a new one?") if _sure == id else label

func _front_page() -> void:
	var low := size.y < 860.0
	var box := _card()
	_plate.custom_minimum_size.x = minf(1360.0, size.x - 40.0)
	var head := _h(box, 8)
	_text(head, Say.pick("Европа, июль 2027", "Europe, July 2027"), 28, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for l in Tx.LANGS:
		var b := _button(head, Tx.LANGS[l], func():
			language.emit(l)
			_build())
		b.toggle_mode = true
		b.set_pressed_no_signal(Tx.lang == l)
	if running:
		_button(head, "✕", _close)
	_text(box, Say.pick("Идёт шестой год войны. Главный союзник Украины прекратил помощь, старые договоры в Европе больше не действуют, и соседние страны готовятся к худшему. Вы управляете страной и её армиями на карте Европы, а важнейшими боями командуете сами на поле боя Defilade.",
		"The war is in its sixth year. Ukraine's main ally has stopped its aid, the old treaties of Europe no longer hold, and the neighbouring countries are preparing for the worst. You run a country and its armies on the map of Europe, and command the most important battles yourself on the battlefield of Defilade."), 15, PALE)
	if running:
		var go := _wide(box, Say.pick("Продолжить кампанию: %s, неделя %d", "Continue the campaign: %s, week %d") % [_country(player), int(campaign.world.turn)], _close, GOLD)
		go.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_levels(box)
	var row := _h(box, 14)
	for x in [["UKR", _leader("UKR"), Say.pick("Украина", "Ukraine"), Say.pick("Оборона страны", "The Defence of the Country"),
				Say.pick("Российские войска занимают часть страны и продолжают наступать. Помощи от главного союзника больше нет, снаряды приходится искать у соседей и делать самим. В парламенте у правительства перевес всего в три голоса.",
					"Russian troops hold part of the country and are still attacking. There is no more aid from the main ally; shells have to be found among the neighbours or made at home. In parliament the government has a majority of only three votes."),
				Say.pick("Вы возглавляете страну. Нужно удержать фронт, сохранить поддержку людей и найти новых союзников.", "You lead the country. You must hold the front, keep the support of the people and find new allies."),
				Say.pick("Возглавить Украину", "Lead Ukraine")],
			["RUS", "valery_gerasimov.jpg", Say.pick("Россия", "Russia"), Say.pick("Генеральный штаб", "The General Staff"),
				Say.pick("Война, которую обещали закончить за несколько дней, продолжается шестой год. Кремль требует новых успехов, командующие фронтами просят людей и снаряды, а деньги на снабжение пропадают по дороге к войскам.",
					"The war that was promised to end within days is in its sixth year. The Kremlin demands new successes, the front commanders ask for men and shells, and the money for supplies disappears on its way to the troops."),
				Say.pick("Вы возглавляете Генеральный штаб: подбираете генералов, распределяете деньги и отвечаете перед Кремлём. Это политическая сатира, все события вымышлены.", "You head the General Staff: you choose the generals, share out the money and answer to the Kremlin. This is a political satire; all events are fictional."),
				Say.pick("Возглавить Генштаб", "Head the General Staff")],
			["EUROPE", "portraits/team_01.jpg", Say.pick("Европа", "Europe"), Say.pick("Общий штаб Альянса", "The Common Staff of the Alliance"),
				Say.pick("Главный союзник ушёл, и страны Альянса создают свой общий штаб. Дома готовится мятеж, у границ собираются российские войска, а война в Украине продолжается.",
					"The main ally has left, and the countries of the Alliance are setting up a common staff of their own. A rising is brewing at home, Russian troops are gathering at the borders, and the war in Ukraine goes on."),
				Say.pick("Вы выбираете страну и возглавляете её вместе с общим штабом. Нужно решить, сколько сил оставить дома и сколько отдать союзникам.", "You choose a country and lead it together with the common staff. You decide how much strength to keep at home and how much to give the allies."),
				Say.pick("Выбрать страну", "Choose a country")]]:
		var v := _v(_panel(row, CARD, EDGE, 12), 6)
		v.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var h := _h(v, 12)
		Look.photo(h, _picture(x[1]), 104.0 if low else 140.0, -2.0).clip = true
		var hv := _v(h, 2)
		hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hv.alignment = BoxContainer.ALIGNMENT_CENTER
		_text(hv, x[2], 24, GOLD)
		_text(hv, x[3], 16, PALE)
		_text(v, x[4], 14, PALE)
		_text(v, x[5], 14, GOOD).size_flags_vertical = Control.SIZE_EXPAND_FILL
		var b := _wide(v, _go_text(x[0], x[6]), _pick.bind(x[0]), BAD if _sure == x[0] else GOLD)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size.y = 40
	var last := _h(_foot, 8)
	var free := _wide(last, Say.pick("Свободная игра за другую страну, без сюжета", "Free play for another country, without a story"), func():
		_sandbox = true
		_sure = ""
		_build())
	free.alignment = HORIZONTAL_ALIGNMENT_CENTER
	free.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wide(last, Thanks.page_name(), Thanks.open_page, DIM).tooltip_text = Thanks.PAGE

func _pick(id: String) -> void:
	if id != "EUROPE":
		_go(id)
		return
	_europe = true
	_sure = ""
	_build()

func _common_staff() -> void:
	## Whose staff to lead: the countries by what threatens them, and the people of the one that is picked.
	var e = campaign.sim.europe
	e._read()
	var box := _card()
	_plate.custom_minimum_size.x = minf(1240.0, size.x - 40.0)
	var head := _h(box, 8)
	_text(head, Say.pick("Какая страна возглавит общий штаб?", "Which country will lead the common staff?"), 24, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(head, Say.pick("Назад", "Back"), func():
		_europe = false
		_sure = ""
		_build())
	var cols := _h(box, 14)
	var left := _v(cols, 6)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t in [["border", Say.pick("У границы с Россией", "On the border with Russia"), Say.pick("Первые удары придут по суше. Союзники рядом.", "The first attacks will come by land. The allies are near.")],
			["sea", Say.pick("У моря", "By the sea"), Say.pick("Противник будет высаживаться в портах.", "The enemy will land in the ports.")],
			["rear", Say.pick("В глубине континента", "Deep in the continent"), Say.pick("До фронта далеко, но от вас ждут войск для союзников.", "The front is far away, but you are expected to send troops to the allies.")]]:
		_text(left, t[1], 16, GOLD)
		_text(left, t[2], 13, DIM)
		var grid := GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 4)
		left.add_child(grid)
		for c in choices:
			if str(e.words.get(c[0], {}).get("type", "")) != t[0]:
				continue
			if _eu == "":
				_eu = c[0]
			var b := _button(grid, str(c[1]), func():
				_eu = c[0]
				_sure = ""
				_build())
			b.toggle_mode = true
			b.set_pressed_no_signal(_eu == c[0])
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size = Vector2(130, 30)
			b.clip_text = true
			b.tooltip_text = str(c[1])
	var v := _v(_panel(cols, CARD, EDGE, 12), 8)
	v.custom_minimum_size.x = 430
	_text(v, e.word("country", "nom", _eu), 24, GOLD)
	_text(v, Say.pick("Неспокойный город: %s. Удара ждут здесь: %s.", "The restless city: %s. An attack is expected here: %s.") % [e.word("hot", "nom", _eu), e.word("gate", "nom", _eu)], 14, PALE)
	var pairs := GridContainer.new()
	pairs.columns = 2
	pairs.add_theme_constant_override("h_separation", 10)
	pairs.add_theme_constant_override("v_separation", 8)
	v.add_child(pairs)
	for role in ["chief", "field", "diplomat", "interior"]:
		var h := _h(pairs, 8)
		Look.photo(h, _picture(Faces.team(role)), 84.0, float(absi(hash(role)) % 5 - 2)).clip = true
		var hv := _v(h, 1)
		hv.custom_minimum_size.x = 112
		_text(hv, e.word(role, "full", _eu), 14, GOLD)
		_text(hv, EuropeDesk.post(role), 12, DIM)
	var go := _wide(v, _go_text(_eu, Say.pick("Возглавить общий штаб", "Lead the common staff")), _go.bind(_eu), BAD if _sure == _eu else GOLD)
	go.alignment = HORIZONTAL_ALIGNMENT_CENTER
	go.custom_minimum_size.y = 40

func _levels(box: Control) -> void:
	var row := _h(box, 6)
	_text(row, Say.pick("Сложность", "Difficulty"), 15, GOLD).autowrap_mode = TextServer.AUTOWRAP_OFF
	for id in Difficulty.LEVELS:
		var b := _button(row, Difficulty.name_of(id), func():
			Difficulty.chosen = id
			_build())
		b.toggle_mode = true
		b.set_pressed_no_signal(Difficulty.chosen == id)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(box, Difficulty.about(Difficulty.chosen), 14, DIM, true)

func _countries() -> void:
	var box := _card()
	_plate.custom_minimum_size.x = minf(1000.0, size.x - 40.0)
	var head := _h(box, 8)
	_text(head, Say.pick("Выберите страну", "Choose a Country"), 24, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(head, Say.pick("Назад", "Back"), func():
		_sandbox = false
		_sure = ""
		_build())
	_text(box, Say.pick("За эти страны можно играть свободно, без отдельного сюжета. Вы управляете армией, хозяйством и отношениями с соседями, а события в Европе развиваются своим чередом. Большинство этих стран в начале кампании ни с кем не воюет. У стран Альянса есть и своя история: кампания «Европа» на первой странице.",
		"These countries can be played freely, without a story of their own. You run the army, the economy and relations with the neighbours, while events in Europe take their course. Most of these countries begin the campaign at peace. The countries of the Alliance also have a story of their own: the campaign “Europe” on the first page."), 14, PALE)
	var grid := GridContainer.new()
	grid.columns = 5 if size.x >= 1100.0 else 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	for c in choices:
		if c[0] in ["UKR", "RUS"] or c[0] in ASLEEP:
			continue
		var b := _button(grid, Say.pick("Начать новую?", "Start a new one?") if _sure == c[0] else str(c[1]), _go.bind(c[0]), BAD if _sure == c[0] else PALE)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(150, 30)
		b.clip_text = true
		b.tooltip_text = str(c[1])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
		img.fill(c[2])
		b.icon = ImageTexture.create_from_image(img)
	if running:
		_text(box, Say.pick("Текущая кампания при этом будет удалена.", "The current campaign will be deleted."), 13, BAD)

func _leader(f: String) -> String:
	var l = campaign.world.factions.get(f, {}).get("leader")
	return Faces.leader(l, f) if l is Dictionary else ""

func _picture(file: String) -> Texture2D:
	var path: String = campaign.photo_path(file)
	return texture.call(path) if texture.is_valid() and path != "" else null

func _unhandled_key_input(event: InputEvent) -> void:
	## Escape leaves only when there is a campaign to go back to.
	if running:
		super(event)
