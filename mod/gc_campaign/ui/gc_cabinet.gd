extends "gc_offensive_menu.gd"
## The small windows over the map, in the look of all the others:
##   open_focus       the long work of the government (core/gc_focus.gd)
##   open_economy     peace, mobilised or war economy
##   open_embassy     another country: war, peace, pacts, secret operations (the actions come from gc_screen)
##   open_strikes     missiles and drones against the selected region and the best targets in reach
##   open_papers      long text: sources and authors
##   open_saves       every campaign and every save on the disk (core/gc_saves.gd)

const Saves := preload("../core/gc_saves.gd")

signal load_wanted(path: String)
signal clips_toggled(on: bool)
signal film_wanted(seasons: int)

var _roll: ScrollContainer = null
var _rows: VBoxContainer = null

const BEST := 5
const FOCUS := {
	"industry": ["Построить новые заводы вдали от фронта. Они увеличат поступление припасов.", "Build new factories far from the front. They will increase the flow of supplies."],
	"conscription": ["Обновить списки военнообязанных и работу призывных пунктов. В армию придёт больше людей.", "Update the lists of those liable for service and the work of the recruiting offices. More men will join the army."],
	"fortify": ["Построить укрепления вдоль границы.", "Build fortifications along the border."],
	"propaganda": ["Рассказывать о целях войны на телевидении и встречах с жителями. Готовность продолжать войну вырастет.", "Explain the aims of the war on television and at public meetings. Willingness to continue the war will grow."],
	"unity": ["Провести переговоры правительства, оппозиции и регионов. В стране станет спокойнее.", "Hold talks between the government, the opposition and the regions. The country will become calmer."],
	"debt": ["Договориться с кредиторами об отсрочке платежей. Долги государства сократятся.", "Agree with the creditors to postpone payments. The state's debts will shrink."],
	"army_reform": ["Провести учения и подготовить новых сержантов. Боевая подготовка всех армий улучшится.", "Hold exercises and train new sergeants. The training of all the armies will improve."],
	"roads": ["Отремонтировать шоссе и железные дороги в самых отсталых регионах.", "Repair highways and railways in the least developed regions."],
	"western_weapons": ["Получить бронетехнику от союзников. У столицы появится новая танковая армия.", "Receive armoured vehicles from the allies. A new tank army will be formed near the capital."],
	"mobilisation": ["Призвать несколько тысяч человек сразу. Это вызовет недовольство в стране.", "Call up several thousand men at once. This will cause discontent in the country."],
	"nato_path": ["Провести реформы и переговоры, необходимые для вступления в НАТО.", "Carry out the reforms and talks needed to join NATO."]}

func _sheet(title: String, wide := 720.0) -> VBoxContainer:
	## A folder with a heading, a cross to close it and a list that scrolls when it is long.
	var box := _card()
	_plate.custom_minimum_size.x = wide
	var head := _h(box, 8)
	_text(head, title, 24, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(head, "✕", _close)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(sc)
	var list := _v(sc, 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roll = sc
	_rows = list
	list.minimum_size_changed.connect(func(): _fit_list.call_deferred())
	_fit_list.call_deferred()
	return list

func _fit_list() -> void:
	if is_instance_valid(_roll) and is_instance_valid(_rows):
		_roll.custom_minimum_size.y = minf(_rows.get_combined_minimum_size().y, maxf(200.0, size.y - 130.0))

func _wipe() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()

func _done() -> void:
	changed.emit()
	_close()

func open_focus() -> void:
	var fo = campaign.sim.focus
	var list := _sheet(Say.pick("Государственная программа", "State programme"))
	var cur: Dictionary = fo.current(player)
	if not cur.is_empty():
		var v := _v(_panel(list, CARD, BAD, 12), 6)
		_text(v, Tx.t(fo.FOCUSES[cur["id"]]["name"]), 18, GOLD)
		_text(v, _focus(cur["id"]), 14, PALE)
		var whole := float(fo.FOCUSES[cur["id"]]["turns"])
		_bar(v, Say.pick("Осталось", "Left"), 1.0 - float(cur["left"]) / maxf(1.0, whole), Say.weeks(int(cur["left"])), GOOD)
		_button(v, Say.pick("Прекратить программу", "Stop the programme"), func():
			fo.cancel(player)
			_done(), BAD)
		return
	for id in fo.available(player):
		var v := _v(_panel(list, CARD, EDGE, 10), 4)
		var h := _h(v, 10)
		_text(h, Tx.t(fo.FOCUSES[id]["name"]), 16, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text(h, Say.weeks(int(fo.FOCUSES[id]["turns"])), 14, DIM)
		_button(h, Say.pick("Начать программу", "Start the programme"), func():
			fo.start(player, id)
			_done())
		_text(v, _focus(id), 14, PALE)
	var done: Array = campaign.world.factions[player].get("focus_done", [])
	if not done.is_empty():
		_text(list, Say.pick("Уже сделано: ", "Done already: ") + ", ".join(done.map(func(x): return Tx.t(fo.FOCUSES[x]["name"]))), 13, DIM)

func open_economy() -> void:
	## How much of the industry works for the army. The change holds for weeks, so everything is said before it.
	var nat = campaign.sim.nation
	var fd: Dictionary = campaign.world.factions[player]
	var now := str(fd["posture"])
	var left: int = nat.POSTURE_LOCK - (int(campaign.world.turn) - int(fd["posture_since"]))
	var list := _sheet(Say.pick("Экономика", "The economy"))
	_text(list, Say.pick("Следующая перемена возможна через %s.", "The next change is possible in %s.") % Say.over(left) if left > 0 else Say.pick("После перемены новый порядок останется надолго: раньше чем через %s его не изменить.", "A change holds for long: it cannot be altered again sooner than in %s.") % Say.over(nat.POSTURE_LOCK), 14, BAD if left > 0 else PALE)
	var week: float = campaign.sim.week_income(player)["supply"]
	for x in [["peace", Say.pick("Мирная экономика", "Peacetime economy"), Say.pick("Заводы выпускают мирные товары. В стране постепенно становится спокойнее, долги понемногу уменьшаются.", "The factories make goods for civilian life. The country gradually grows calmer and the debts slowly shrink.")],
			["mobilised", Say.pick("Мобилизация", "Mobilisation"), Say.pick("Часть заводов работает на армию. Долги медленно растут.", "Some of the factories work for the army. The debts grow slowly.")],
			["war", Say.pick("Военная экономика", "War economy"), Say.pick("Вся промышленность работает на армию. Товаров не хватает, недовольство усиливается, долги растут быстро.", "All the industry works for the army. Goods are scarce, discontent grows, and the debts rise fast.")]]:
		var v := _v(_panel(list, CARD, GOLD if x[0] == now else EDGE, 10), 4)
		var h := _h(v, 10)
		_text(h, x[1], 17, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if x[0] == now:
			_text(h, Say.pick("Сейчас", "Now"), 14, GOOD).autowrap_mode = TextServer.AUTOWRAP_OFF
		else:
			var b := _button(h, Say.pick("Перейти", "Switch to this"), func():
				campaign.set_posture(player, x[0])
				_done())
			b.disabled = left > 0
		_text(v, x[2], 14, PALE)
		_text(v, Say.pick("Припасов за неделю: %d", "Supplies a week: %d") % roundi(week * float(nat.POSTURE[x[0]]["supply"]) / float(nat.POSTURE[now]["supply"])), 14, BLUE)

func _focus(id: String) -> String:
	return Say.pick(FOCUS[id][0], FOCUS[id][1]) if FOCUS.has(id) else ""

func open_embassy(target: String, actions: Callable, says := "") -> void:
	## actions(target) -> [[label, callable, enabled, hint], ...]
	var foreign: bool = target != "" and target != player
	var list := _sheet(_country(target) if foreign else Say.pick("Дипломатия и агенты", "Diplomacy and agents"))
	if foreign:
		var fd: Dictionary = campaign.world.factions[target]
		var l: Dictionary = fd["leader"] if fd.get("leader") is Dictionary else {}
		var row := _h(_panel(list, CARD, EDGE, 10), 14)
		var file: String = Faces.leader(l, target)
		Look.photo(row, texture.call(campaign.photo_path(file)) if texture.is_valid() and file != "" else null, 130.0, -2.0).clip = true
		var v := _v(row, 4)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if str(l.get("name", "")) not in ["", "<null>"]:
			_text(v, _gname(l), 18, GOLD)
		if str(l.get("title", "")) not in ["", "<null>"]:
			_text(v, Tx.t(str(l["title"])), 13, DIM)
		_text(v, Tx.t("at war") if campaign.world.at_war(player, target) else Tx.t("at peace"), 14, BAD if campaign.world.at_war(player, target) else GOOD)
		if fd.has("stability"):
			_text(v, Say.pick("Страна %s. Настроение в армии и тылу: %s.", "The country is %s. Mood in the army and at home: %s.") % [Say.steady(float(fd["stability"])), Say.will(float(fd["war_support"]))], 14, PALE)
	else:
		_text(list, Say.pick("Чтобы говорить с другой страной, выберите её на карте.", "To talk to another country, choose it on the map."), 14, DIM)
	if says != "":
		_text(list, says, 15, BLUE)
	var all: Array = actions.call(target)
	var shut := false
	for act in all.filter(func(x): return x[2]) + all.filter(func(x): return not x[2]):
		if not act[2] and not shut:
			shut = true
			_text(list, Say.pick("Пока недоступно", "Not available yet"), 16, GOLD)
		var b := _wide(list, act[0], func():
			var r: Dictionary = act[1].call()
			changed.emit()
			_wipe()
			open_embassy(target, actions, str(r["text"])))
		b.disabled = not act[2]
		if str(act[3]) != "":
			_text(list, "      " + str(act[3]), 13, DIM)

func open_strikes(region: String, clips_on: bool, has_clips: bool, can_film := false) -> void:
	var st = campaign.sim.strikes
	var w = campaign.world
	var list := _sheet(Say.pick("Дальние удары", "Long-range strikes"), 760.0)
	var ch: Dictionary = st.charges(player)
	_text(list, Say.pick("На пусковых: ближних ударов %d, дальних %d.", "On the launchers: middle strikes %d, deep strikes %d.") % [int(ch["mid"]), int(ch["deep"])], 15, PALE)
	var any := false
	if region != "" and st.victim_of(player, region) != "":
		_text(list, str(w.regions[region]["name"]), 17, GOLD)
		for k in st.WEAPONS:
			_shot(list, Tx.t(str(st.WEAPONS[k]["name"])), k, region)
		any = true
	var best := []
	for tier in ["mid", "deep"]:
		var seen := {}
		for o in st.options(player, tier):
			if not seen.has(o[1]) and seen.size() < BEST:
				seen[o[1]] = true
				best.append(o)
	if not best.is_empty():
		_text(list, Say.pick("Цели, предложенные разведкой", "Targets proposed by intelligence"), 17, GOLD)
		for o in best:
			var army: bool = not st.enemy_armies(player, o[1]).is_empty()
			_shot(list, "%s: %s. %s" % [w.regions[o[1]]["name"], Say.pick("войска", "troops") if army else Say.pick("склады", "depots"), Tx.t(str(st.WEAPONS[o[0]]["name"]))], o[0], o[1])
		any = true
	if not any:
		_text(list, Tx.t("No targets in reach now"), 14, DIM)
	if can_film:
		_text(list, Say.pick("Ролики ударов можно снять на этом компьютере: Defilade сама разыграет удары на полигоне.", "Clips of the strikes can be filmed on this computer: Defilade will stage them on a training ground."), 14, DIM)
		_button(list, Say.pick("Доснять ролики", "Film the rest") if has_clips else Say.pick("Снять ролики", "Film the clips"), _film.bind(2))
	if not has_clips:
		return
	var cb := CheckBox.new()
	cb.text = Tx.t("Show strike clips")
	cb.button_pressed = clips_on
	cb.toggled.connect(func(on): clips_toggled.emit(on))
	list.add_child(cb)

func _film(seasons: int) -> void:
	film_wanted.emit(seasons)
	_close()

func open_film() -> void:
	var list := _sheet(Say.pick("Съёмка ударов", "Filming the strikes"))
	_text(list, Say.pick("Ракеты, бомбы и дроны можно увидеть в деле: после удара на карте пойдёт короткий ролик.", "Missiles, bombs and drones can be seen at work: a short clip follows a strike on the map."), 16, PALE)
	_text(list, Say.pick("Ролики снимаются один раз, на вашем компьютере: Defilade разыграет удары на полигоне. На одно время года уходит около пяти минут и сто мегабайт на диске. Съёмку можно прервать клавишей Esc и продолжить позже в окне «Дальние удары».", "The clips are filmed once, on your computer: Defilade stages the strikes on a training ground. One season takes about five minutes and a hundred megabytes on the disk. Esc stops the filming, and it can be continued later from the window \"Long-range strikes\"."), 15, PALE)
	_text(list, Say.pick("Без роликов удары действуют так же.", "The strikes work just the same without the clips."), 14, DIM)
	var h := _h(list, 10)
	_button(h, Say.pick("Снять лето", "Film the summer") if campaign.world.season() != "winter" else Say.pick("Снять зиму", "Film the winter"), _film.bind(1))
	_button(h, Say.pick("Снять лето и зиму", "Film summer and winter"), _film.bind(2))
	_button(h, Say.pick("Не сейчас", "Not now"), _close)

func _shot(list: Control, label: String, weapon: String, target: String) -> void:
	var st = campaign.sim.strikes
	var chk: Dictionary = st.can_strike(player, weapon, target)
	var b := _wide(list, "%s (%s)" % [label, chk["text"]], func():
		var r: Dictionary = st.strike(player, weapon, target)
		if r["ok"]:
			strike_launched.emit(r["entry"])
		_close())
	b.disabled = not chk["ok"]

func open_papers(title: String, text: String) -> void:
	var list := _sheet(title, 860.0)
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.selection_enabled = true
	rt.text = text
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(rt)

# ------------------------------------------------------------------ the saves

const BOOKS := {"power": ["Своя держава", "A Power of Your Own"], "home": ["Оборона страны", "The Defence of the Country"], "staff": ["Генеральный штаб", "The General Staff"], "europe": ["Общий штаб Альянса", "The Common Staff of the Alliance"], "": ["Свободная игра", "Free play"]}

var _can_save := false
var _open_game := ""             # the campaign whose saves are all on the page
var _sure := ""                  # what waits for a second click before it is deleted
var _title := ""                 # the name being typed

func open_saves(can_save: bool) -> void:
	## can_save: false before the player has chosen a country, there is nothing of his to save yet.
	_can_save = can_save
	_open_game = campaign.slot
	_draw_saves()

func _draw_saves() -> void:
	var was: int = _roll.scroll_vertical if is_instance_valid(_roll) else 0
	_wipe()
	var list := _sheet(Say.pick("Сохранения", "Saved games"), 860.0)
	if _can_save:
		var v := _v(_panel(list, CARD, GOLD, 12), 6)
		_text(v, Say.pick("Сохранить игру: %s", "Save the game: %s") % _stand({"player": player, "turn": campaign.world.turn, "month": campaign.world.month, "year": campaign.world.year}), 16, GOLD)
		var h := _h(v, 8)
		var le := LineEdit.new()
		le.placeholder_text = Say.pick("Название, если нужно", "A name, if you want one")
		le.text = _title
		le.max_length = 60
		le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		le.text_changed.connect(func(t): _title = t)
		le.text_submitted.connect(func(_t): _save_now.call_deferred())
		h.add_child(le)
		_button(h, Say.pick("Сохранить", "Save"), _save_now, GOLD)
		_text(v, Say.pick("Игра сохраняется и сама после каждого хода. Каждая кампания хранится отдельно, новая не стирает прежних.", "The game also saves itself after every turn. Each campaign is kept apart, a new one does not erase the others."), 13, DIM)
	var games := Saves.games()
	if games.is_empty():
		_text(list, Say.pick("Сохранённых игр пока нет.", "There are no saved games yet."), 14, PALE)
	for g in games:
		_game_row(list, g)
	(func(): if is_instance_valid(_roll): _roll.scroll_vertical = was).call_deferred()

func _save_now() -> void:
	if Saves.keep_as(campaign, _title):
		_title = ""
		_open_game = campaign.slot
	_draw_saves()

func _game_row(list: Control, g: Dictionary) -> void:
	var now: Dictionary = g["saves"][0]
	var ours: bool = g["slot"] == campaign.slot and _can_save
	var v := _v(_panel(list, CARD, GOLD if ours else EDGE, 10), 4)
	var h := _h(v, 8)
	var about := _v(h, 0)
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(about, _stand(now), 16, GOLD)
	_text(about, "%s. %s" % [Say.pick(BOOKS[now["book"]][0], BOOKS[now["book"]][1]), _when(now)] if not now.has("broken") else _when(now), 13, DIM)
	if ours:
		_text(h, Say.pick("Идёт сейчас", "Being played"), 14, GOOD)
	else:
		_load_button(h, now)
		_drop_button(h, g["slot"], Say.pick("Удалить", "Delete"), Say.pick("Удалить всю игру?", "Delete the whole game?"), func(): Saves.drop_game(g["slot"]))
	var more: Array = g["saves"].slice(1)
	if more.is_empty():
		return
	if _open_game != g["slot"]:
		_button(v, Say.pick("Другие сохранения этой игры: %d", "Other saves of this game: %d") % more.size(), func():
			_open_game = g["slot"]
			_draw_saves())
		return
	for s in more:
		var r := _h(v, 8)
		var line := _v(r, 0)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text(line, "%s (%s)" % [s["title"], _low(_week(s))] if s["title"] != "" else _week(s), 14, Look.INK if s["kind"] == "save" else PALE)
		_text(line, (Say.pick("Ваше сохранение", "Your save") if s["kind"] == "save" else Say.pick("Автосохранение", "Autosave")) + ". " + _when(s), 13, DIM)
		_load_button(r, s)
		_drop_button(r, s["path"], "✕", Say.pick("Удалить?", "Delete?"), func(): Saves.drop(s["path"]))

func _load_button(h: Control, s: Dictionary) -> void:
	_button(h, Say.pick("Загрузить", "Load"), func():
		_close()               # first: the screen forgets this window, then shows the other campaign
		load_wanted.emit(s["path"]), GOLD).disabled = s.has("broken")

func _drop_button(h: Control, id: String, label: String, ask: String, f: Callable) -> void:
	var asked := _sure == id
	_button(h, ask if asked else label, func():
		if asked:
			f.call()
		_sure = "" if asked else id
		_draw_saves(), BAD if asked else DIM)

func _stand(s: Dictionary) -> String:
	return Say.pick("Файл повреждён", "The file is damaged") if s.has("broken") else "%s, %s" % [_country(s["player"]), _low(_week(s))]

func _low(s: String) -> String:
	return s.left(1).to_lower() + s.substr(1)

func _week(s: Dictionary) -> String:
	var when := Lang.date(s)
	return "%s, %s" % [Say.pick("Неделя %d", "Week %d") % int(s["turn"]), when if Tx.lang == "en" else when.to_lower()]

func _when(s: Dictionary) -> String:
	## The player's own clock.
	var t := Time.get_datetime_dict_from_unix_time(int(s["saved"]) + int(Time.get_time_zone_from_system()["bias"]) * 60)
	return Say.pick("Сохранено %s", "Saved %s") % ("%02d.%02d.%d, %02d:%02d" % [t["day"], t["month"], t["year"], t["hour"], t["minute"]])
