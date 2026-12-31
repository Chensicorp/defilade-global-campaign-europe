extends "gc_offensive_menu.gd"
## The desk of a ruler in the game of its own (core/gc_power.gd). Three pages:
##   country   money of the week, taxes, the footing of the economy, the system of government, energy, the way to victory
##   land      every region of ours: order, income, what stands there, what can be built; captured land
##   world     the other countries: how they feel about us and why, treaties, war and peace, secret operations, letters
## Every figure and every reason comes from gc_estate, gc_pacts and gc_power; before a treaty is offered the desk shows what the answer will be.

const Estate := preload("../core/gc_estate.gd")
const Pacts := preload("../core/gc_pacts.gd")
const Power := preload("../core/gc_power.gd")
const Works := preload("../core/gc_works.gd")

const LIT := Color(0.99, 0.94, 0.80)

var region := ""                 # chosen on the page of the regions
var other := ""                  # the country chosen on the page of the world
var _open := ""                  # the offer whose reasons are shown
var _give := ""                  # the region offered in exchange

func start(page: String, at := "") -> void:
	tab = page
	var o: String = campaign.world.regions[at]["owner"] if campaign.world.regions.has(at) else ""
	region = at if o == player else ""
	other = o if o != player else ""
	resized.connect(_build)
	_build()

func _e():
	return campaign.sim.estate

func _p():
	return campaign.sim.pacts

func _fd(f := player) -> Dictionary:
	return campaign.world.factions[f]

func _build() -> void:
	if campaign == null or size.y < 100.0:
		return
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_plate = _panel(self, PLATE, EDGE, 16)
	var s := (size - Vector2(40, 40)).min(Vector2(1320, 820)).max(Vector2(640, 420))
	_plate.size = s
	_plate.custom_minimum_size = s
	_plate.position = ((size - s) * 0.5).floor()
	var box := _v(_plate, 8)
	var head := _h(box, 8)
	_text(head, _country(player), 22, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(head, Say.pick("В казне: %d. За неделю: %s", "In the treasury: %d. A week brings: %s") % [int(_fd()["stock"]["supply"]), _plus(campaign.sim.week_balance(player))], 14, PALE).autowrap_mode = TextServer.AUTOWRAP_OFF
	_button(head, "✕", _close)
	var tabs := _h(box, 6)
	for t in [["country", Say.pick("Страна", "The country")], ["land", Say.pick("Области и стройки", "Regions and construction")], ["world", Say.pick("Другие страны", "Other countries") + _mail()]]:
		var b := _button(tabs, t[1], func():
			tab = t[0]
			_says = ""
			_build())
		b.toggle_mode = true
		b.set_pressed_no_signal(tab == t[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 34
	if _says != "":
		_text(box, _says, 14, BLUE)
	var cols := _h(box, 14)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	match tab:
		"land":
			_regions(_column(cols, 0.75, "list"))
			_region(_column(cols, 1.0, "one"))
		"world":
			_countries(_column(cols, 0.62, "list"))
			_neighbour(_column(cols, 1.0, "one"))
		_:
			_ruler(_column(cols, 1.0, "left"))
			_money(_column(cols, 1.0, "right"))

func _column(cols: Control, share: float, name: String) -> Control:
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.size_flags_stretch_ratio = share
	cols.add_child(_body)
	var page := tab
	tab = "%s_%s" % [page, name]         # _list keeps the place of the scroll by this name
	var list := _list()
	tab = page
	return list

func _mail() -> String:
	var n: int = _p().letters(player).size()
	return "" if n == 0 else Say.pick(" · писем: %d", " · letters: %d") % n

func _do(r: Dictionary) -> void:
	_says = str(r["text"])
	if r["ok"]:
		campaign.sim.roads_changed()
		changed.emit()
	_build()

static func _plus(x: float) -> String:
	return "%s%d" % ["+" if roundi(x) > 0 else ("−" if roundi(x) < 0 else ""), absi(roundi(x))]

func _why(box: Control, list: Array) -> void:
	## Reasons with their weight, the heaviest first.
	var ws := list.duplicate()
	ws.sort_custom(func(x, y): return absf(float(x[1])) > absf(float(y[1])))
	for x in ws:
		var h := _h(box, 6)
		_text(h, str(x[0]), 13, PALE).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text(h, _plus(x[1]), 13, GOOD if float(x[1]) > 0.0 else BAD)

func _choice(box: Control, items: Array, now, act: Callable, chk := Callable()) -> void:
	## A row of buttons of which one is pressed: [[value, name, tooltip], ...].
	var row := _h(box, 6)
	for x in items:
		var b := _button(row, x[1], func(): act.call(x[0]))
		b.toggle_mode = true
		b.set_pressed_no_signal(x[0] == now)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 13)
		b.tooltip_text = "%s. %s" % [x[1], x[2]]
		if chk.is_valid() and x[0] != now:
			var c: Dictionary = chk.call(x[0])
			b.disabled = not c["ok"]
			if not c["ok"]:
				b.tooltip_text += "\n" + str(c["text"])

func _head(list: Control, title: String) -> VBoxContainer:
	var v := _v(_panel(list, CARD, EDGE, 10), 4)
	_text(v, title, 16, GOLD)
	return v

# ------------------------------------------------------------------ the country

func _ruler(list: Control) -> void:
	var w = campaign.world
	var fd := _fd()
	var top := _h(_v(_panel(list, CARD, EDGE, 10), 4), 12)
	Look.photo(top, _picture(player), 120.0, -2.0).clip = true
	var v := _v(top, 3)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(v, _gname(fd["leader"]), 20, GOLD)
	_text(v, Power.mind_name(campaign.sim.power.mind(player)), 14, PALE)
	_text(v, Power.mind_text(campaign.sim.power.mind(player)), 13, DIM)
	v = _head(list, Say.pick("Путь к победе", "The way to victory"))
	var share: float = campaign.sim.power.share(player)
	var goal: float = campaign.sim.power.goal()
	_bar(v, Say.pick("Доля экономики", "Share of the economy"), share / goal, Say.pick("%.1f%% из %d%%", "%.1f%% of %d%%") % [100.0 * share, roundi(100.0 * goal)], GOOD)
	_text(v, Say.pick("Свои земли и земли вассалов считаются целиком, земли союзников наполовину. Срока нет. Поражение наступает, если потеряна вся страна.",
		"Your own land and that of your vassals counts in full, that of your allies by half. There is no deadline. You lose when the whole country is lost."), 13, DIM)
	v = _head(list, Say.pick("Государственный строй", "System of government"))
	_choice(v, STATES.map(func(s): return [s, Pacts.state_name(s), Pacts.state_text(s)]), _p().state(player), func(s): _do(_p().reform(player, s)), func(s): return _p().can_reform(player, s))
	_text(v, Pacts.state_text(_p().state(player)), 13, DIM)
	var r: Dictionary = fd.get("reform", {})
	_text(v, Say.pick("Реформа: %s. Осталось: %s", "The reform: %s. Time left: %s") % [Pacts.state_name(r["to"]), Say.weeks(maxi(1, int(r["until"]) - int(w.turn)))] if not r.is_empty()
		else Say.pick("Смена строя занимает %s и стоит %d. Устойчивость страны при этом снизится.", "A change of system takes %s and costs %d. The country becomes less stable.") % [Say.weeks(Pacts.REFORM_WEEKS), int(Pacts.REFORM_PRICE)], 13, BLUE if not r.is_empty() else DIM)
	v = _head(list, Say.pick("Состояние страны", "State of the country"))
	_bar(v, Say.pick("Страна", "The country"), float(fd["stability"]) / 100.0, Say.steady(float(fd["stability"])), GOOD if float(fd["stability"]) >= 50.0 else (GOLD if float(fd["stability"]) >= 35.0 else BAD))
	_bar(v, Say.pick("Готовность воевать", "Will to fight"), float(fd["war_support"]) / 100.0, "%d%%" % roundi(float(fd["war_support"])), GOLD)
	_text(v, Say.pick("Если устойчивость упадёт ниже 25, правительство сменится.", "If stability falls below 25, the government changes."), 13, DIM)

const STATES := ["democracy", "president", "junta"]

func _money(list: Control) -> void:
	var b: Dictionary = _e().books(player)
	var v := _head(list, Say.pick("Деньги за неделю", "Money in a week"))
	var rows := [[Say.pick("Области", "Regions"), b["regions"]], [Say.pick("Торговля", "Trade"), b["trade"]], [Say.pick("Энергия", "Energy"), b["energy"]], [Say.pick("Дань", "Tribute"), b["tribute"]],
		[Say.pick("Помощь союзников", "Allied aid"), float(_fd().get("aid_last", 0.0))], [Say.pick("Содержание армии и захваченных земель", "Pay of the army and of captured land"), -campaign.sim.upkeep(player)]]
	var sum := 0.0
	for x in rows:
		if absf(float(x[1])) >= 0.5:
			sum += float(x[1])
			var h := _h(v, 6)
			_text(h, x[0], 14, PALE).size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_text(h, _plus(x[1]), 14, GOOD if float(x[1]) > 0.0 else BAD)
	var h := _h(v, 6)
	_text(h, Say.pick("Итого", "Total"), 15, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(h, _plus(sum), 15, GOOD if sum >= 0.0 else BAD)
	_text(v, Say.pick("Призывников за неделю: %d", "Recruits in a week: %d") % roundi(float(b["men"])), 13, DIM)
	v = _head(list, Say.pick("Налоги", "Taxes"))
	_choice(v, [-1, 0, 1].map(func(n): return [n, Estate.tax_name(n), Say.pick("Доход областей: %d%%, порядок: %s", "Income of the regions: %d%%, order: %s") % [roundi(100.0 * Estate.TAX[n]["money"]), _plus(Estate.TAX[n]["order"])]]),
		_e().tax(player), func(n):
			_e().set_tax(player, n)
			_do({"ok": true, "text": ""}))
	_text(v, Say.pick("Высокие налоги приносят на четверть больше, но порядок в областях хуже. Низкие налоги приносят меньше и успокаивают людей.",
		"High taxes bring in a quarter more, but order in the regions gets worse. Low taxes bring in less and calm people down."), 13, DIM)
	v = _head(list, Say.pick("Экономика", "Economy"))
	var nat = campaign.sim.nation
	var kinds := [["peace", Say.pick("Мирная", "Peacetime"), Say.pick("Страна живёт спокойно, устойчивость растёт.", "The country lives in peace, stability grows.")],
		["mobilised", Say.pick("Мобилизованная", "Mobilised"), Say.pick("Доход в полтора раза больше, призывников вдвое больше.", "Income is half as large again, recruits are doubled.")],
		["war", Say.pick("Военная", "Wartime"), Say.pick("Доход вдвое больше, призывников втрое больше. Устойчивость падает каждую неделю.", "Income is doubled, recruits are tripled. Stability falls every week.")]]
	_choice(v, kinds, str(_fd()["posture"]), func(p): _do({"ok": nat.set_posture(player, p), "text": ""}),
		func(_x): return {"ok": nat.can_change_posture(player), "text": Say.pick("Экономику перестраивали недавно. Подождите: %s", "The economy was changed recently. Wait: %s") % Say.weeks(maxi(1, int(_fd()["posture_since"]) + nat.POSTURE_LOCK - int(campaign.world.turn)))})
	_text(v, kinds.filter(func(k): return k[0] == str(_fd()["posture"]))[0][2], 13, DIM)
	v = _head(list, Say.pick("Энергия и заводы", "Energy and factories"))
	var n: int = _e().energy(player)
	_text(v, Say.pick("Свободной энергии: %d", "Energy to spare: %d") % n if n >= 0 else Say.pick("Не хватает энергии: %d. Промышленные зоны и военные заводы работают вполсилы.", "Energy lacking: %d. Industrial zones and arms factories work at half strength.") % -n, 14, GOOD if n >= 0 else BAD)
	var made: Dictionary = _e().machines(player)
	_text(v, Say.pick("Заводы делают за четыре недели: танков %d, БМП %d, орудий %d", "In four weeks the factories make: tanks %d, IFVs %d, guns %d") % [roundi(4.0 * made["tank"]), roundi(4.0 * made["ifv"]), roundi(4.0 * made["artillery"])], 14, PALE)
	_text(v, Say.pick("Энергию дают электростанции и месторождения. Её можно купить у другой страны.", "Energy comes from power stations and natural deposits. It can be bought from another country."), 13, DIM)

func _picture(f: String) -> Texture2D:
	var l = _fd(f).get("leader")
	var path: String = campaign.photo_path(Faces.leader(l, f)) if l is Dictionary else ""
	return texture.call(path) if texture.is_valid() and path != "" else null

# ------------------------------------------------------------------ the regions

func _regions(list: Control) -> void:
	var mine: Array = campaign.world.regions_of(player)
	if not region in mine:
		region = str(_fd()["capital"])
	mine.sort_custom(func(a, b): return [_e().stage(a), -campaign.sim.power.worth(a), a] < [_e().stage(b), -campaign.sim.power.worth(b), b])
	_text(list, Say.pick("Идёт строек: %d", "Building sites now: %d") % campaign.sim.works.sites(player).size(), 14, GOLD)
	for id in mine:
		var y: Dictionary = _e().yields(id)
		var b := _button(list, "", func():
			region = id
			_says = ""
			_build())
		b.toggle_mode = true
		b.set_pressed_no_signal(region == id)
		b.custom_minimum_size.y = 42
		var h := HBoxContainer.new()
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 10
		h.offset_right = -10
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(h)
		var lit: bool = region == id           # the pressed button is dark
		var n := _text(h, _name(id), 14, LIT if lit else (GOLD if _e().stage(id) == 2 else BLUE))
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.clip_text = true
		var p: Dictionary = campaign.sim.works.project(id)
		_text(h, "" if p.is_empty() else Say.pick("стройка, %s", "building, %s") % Say.weeks(campaign.sim.works.weeks_left(id)), 13, LIT if lit else BLUE)
		_text(h, Say.pick("доход %d", "income %d") % roundi(float(y["money"]) + float(y["trade"])), 13, LIT if lit else PALE).custom_minimum_size.x = 84
		_text(h, Say.pick("порядок %d", "order %d") % roundi(_e().order(id)), 13, LIT if lit else GOOD if _e().order(id) >= Estate.CALM_FROM else BAD).custom_minimum_size.x = 92
		for c in h.get_children():
			c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			c.size_flags_vertical = Control.SIZE_FILL
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _region(list: Control) -> void:
	var e = _e()
	var r: Dictionary = campaign.world.regions[region]
	var v := _head(list, _name(region))
	_text(v, Estate.stage_name(e.stage(region)) + ("" if e.stage(region) == 2 else Say.pick(". Раньше принадлежала стране: %s", ". Used to belong to: %s") % _country(str(r["core"]))), 14, PALE)
	if e.stage(region) == 0:
		_text(v, Say.pick("Область даёт четверть дохода и не даёт призывников. Держите здесь гарнизон и постройте администрацию, когда порядок поднимется до %d.", "The region gives a quarter of its income and no recruits. Keep a garrison here and build an administration once order has risen to %d.") % int(Estate.CALM_FROM), 13, BLUE)
	elif e.stage(region) == 1:
		_text(v, Say.pick("Ещё %s спокойной жизни, и область станет частью страны.", "Another %s of quiet life, and the region will become a part of the country.") % Say.weeks(e.calm_left(region)), 13, BLUE)
	var g: Dictionary = e.order_goal(region)
	_bar(v, Say.pick("Порядок", "Order"), e.order(region) / 100.0, "%d → %d" % [roundi(e.order(region)), roundi(g["sum"])], GOOD if e.order(region) >= Estate.CALM_FROM else BAD)
	if e.order(region) < Estate.STRIKES:
		_text(v, Say.pick("Забастовки: область работает вполсилы.", "Strikes: the region works at half strength."), 13, BAD)
	_why(v, g["why"])
	if e.stage(region) < 2:
		var old := str(r.get("country", ""))
		if campaign.world.factions.has(old) and not campaign.world.factions[old]["alive"]:
			_button(_flow(v), Say.pick("Вернуть на карту вассала: %s", "Bring back as a vassal: %s") % _country(old), func(): _do(_p().free_vassal(player, old)))
	var p: Dictionary = campaign.sim.works.project(region)
	if not p.is_empty():
		v = _head(list, Say.pick("Идёт стройка", "Under construction"))
		_text(v, "%s, %s" % [_site(p["kind"], int(p["step"])), Say.weeks(campaign.sim.works.weeks_left(region))], 14, BLUE)
		_button(_flow(v), Say.pick("Остановить, вернётся половина денег", "Call it off, half of the money comes back"), func(): _do(campaign.sim.works.call_off(player, region)))
	v = _head(list, Say.pick("Постройки", "Buildings") if e.stage(region) == 0 else Say.pick("Постройки. Занято мест: %d из %d", "Buildings. Plots taken: %d of %d") % [e.used(region), maxi(e.used(region), e.slots(region))])
	for kind in Estate.KINDS:
		_offer_site(v, kind)
	_offer_site(v, "fort")
	var nat = campaign.sim.nation
	_row(v, Say.pick("Дороги и рельсы", "Roads and rails"), Say.up(Say.roads(int(r.get("infra", 3)))), nat.infra_cost(region), 0, nat.can_build(player, region), func(): _do(campaign.build_infra(player, region)))

func _site(kind: String, n: int) -> String:
	return Works.step_name(n) if kind == "fort" else Estate.kind_name(kind, n)

func _offer_site(v: Control, kind: String) -> void:
	var W = campaign.sim.works
	var n: int = W.level(region, kind)
	var s: Dictionary = W.next_step(region, kind)
	var most: int = int(Estate.KINDS[kind]["max"]) if kind != "fort" else W.FORT_MAX
	var name := _site(kind, n) if n > 0 else (Estate.kind_name(kind) if kind != "admin" else Estate.kind_name("admin", 1))
	var text := Estate.kind_text(kind) if kind != "fort" else Say.up(Works.step_text(mini(most, n + 1))) + "."
	_row(v, "%s · %d/%d" % [name, n, most], text, float(s.get("supply", 0.0)), int(s.get("weeks", 0)), W.can_build(player, region, kind), func(): _do(campaign.build(player, region, kind)), s.is_empty())
	if kind == "plant" and n > 0:
		_choice(v, [["tank", Say.pick("Танки", "Tanks"), Say.pick("Один танк за две недели на каждый уровень.", "One tank in two weeks for every level.")],
			["ifv", Say.pick("БМП", "IFVs"), Say.pick("Одна БМП в неделю на каждый уровень.", "One IFV a week for every level.")], ["artillery", Say.pick("Орудия", "Guns"), Say.pick("Одно орудие в неделю на каждый уровень.", "One gun a week for every level.")]],
			_e().making(region), func(x):
				_e().set_making(player, region, x)
				_do({"ok": true, "text": ""}))

func _row(v: Control, title: String, text: String, price: float, weeks: int, chk: Dictionary, f: Callable, done := false) -> void:
	var h := _h(v, 8)
	var t := _v(h, 0)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(t, title, 15, PALE)
	_text(t, text, 13, DIM)
	if done:
		_text(h, Say.pick("построено всё", "all built"), 13, GOOD)
		return
	var b := _button(h, "%d%s" % [int(price), ", " + Say.weeks(weeks) if weeks > 0 else ""], f)
	b.disabled = not chk["ok"]
	b.custom_minimum_size = Vector2(130, 30)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.tooltip_text = Say.pick("Построить", "Build") if chk["ok"] else str(chk["text"])

# ------------------------------------------------------------------ the other countries

func _countries(list: Control) -> void:
	for l in _p().letters(player):
		var v := _head(list, Say.pick("Письмо: %s", "A letter: %s") % _country(l["from"]))
		_text(v, _letter(l), 14, PALE)
		var f := _flow(v)
		_button(f, Say.pick("Принять", "Accept"), func(): _do(_p().answer(l, true)), GOOD)
		_button(f, Say.pick("Отказать", "Refuse"), func(): _do(_p().answer(l, false)), BAD)
	var near: Array = campaign.sim.diplomacy.neighbours(player)
	var all: Array = campaign.world.factions.keys().filter(func(f): return f != player and campaign.world.factions[f]["alive"])
	all.sort_custom(func(a, b): return [not campaign.world.at_war(player, a), not a in near, -campaign.sim.power.share(a), a] < [not campaign.world.at_war(player, b), not b in near, -campaign.sim.power.share(b), b])
	if other == "" or not other in all:
		other = _p().letters(player)[0]["from"] if not _p().letters(player).is_empty() else (all[0] if not all.is_empty() else "")
	var part := ""
	for f in all:
		var here := Say.pick("Воюем", "At war") if campaign.world.at_war(player, f) else (Say.pick("Соседи", "Neighbours") if f in near else Say.pick("Остальные страны", "Other countries"))
		if here != part:
			part = here
			_text(list, here, 15, GOLD)
		var x: float = _p().feeling(f, player)
		var b := _button(list, "%s: %s" % [_country(f), _tie(f, x)], func():
			other = f
			_open = ""
			_says = ""
			_build(), BAD if x < -20.0 else (GOOD if x >= 50.0 else PALE))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.toggle_mode = true
		b.set_pressed_no_signal(f == other)
		b.clip_text = true
		b.tooltip_text = b.text

func _tie(f: String, x: float) -> String:
	if campaign.world.at_war(player, f):
		return Say.pick("война", "war")
	if _p().overlord(f) == player:
		return Say.pick("наш вассал", "our vassal")
	if _p().overlord(player) == f:
		return Say.pick("мы её вассал", "we are its vassal")
	return Say.pick("союзник", "ally") if campaign.world.allied(player, f) else Pacts.feeling_name(x)

func _letter(l: Dictionary) -> String:
	var o: Dictionary = l["offer"]
	match o["kind"]:
		"peace":
			return Say.pick("Предлагают мир. %s.", "They offer peace. %s.") % {"line": Say.pick("Каждый остаётся на своих позициях", "Everyone keeps what they hold"), "back": Say.pick("Захваченные земли возвращаются", "The captured land is returned"),
				"they_pay": Say.pick("Мы платим им дань два года", "We pay them tribute for two years"), "we_pay": Say.pick("Они платят нам дань два года", "They pay us tribute for two years"), "obey": Say.pick("Мы становимся их вассалом", "We become their vassal")}[o["terms"]]
		"trade": return Say.pick("Предлагают торговый договор.", "They offer a trade treaty.")
		"calm": return Say.pick("Предлагают год не нападать друг на друга.", "They offer not to attack each other for a year.")
		"union": return Say.pick("Предлагают союз. Если нападут на одного, воевать будут все.", "They offer a union. If one is attacked, all of them fight.")
		"energy": return Say.pick("Просят продать энергию: %d за %d в неделю.", "They ask us to sell energy: %d for %d a week.") % [int(o.get("n", 1)), int(Pacts.ENERGY_PRICE) * int(o.get("n", 1))]
	return Say.pick("Предлагают договор.", "They offer a treaty.")

func _neighbour(list: Control) -> void:
	if other == "":
		return
	var w = campaign.world
	var f := other
	var top := _h(_v(_panel(list, CARD, EDGE, 10), 4), 12)
	Look.photo(top, _picture(f), 104.0, 2.0).clip = true
	var v := _v(top, 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(v, _country(f), 20, GOLD)
	_text(v, "%s, %s" % [_gname(_fd(f)["leader"]), Power.mind_name(campaign.sim.power.mind(f)).to_lower()], 14, PALE)
	_text(v, "%s. %s" % [Pacts.state_name(_p().state(f)), Say.pick("Доля экономики карты: %.1f%%", "Share of the map's economy: %.1f%%") % (100.0 * campaign.sim.power.share(f))], 13, DIM)
	_text(v, Say.pick("Их армия против нашей: %s", "Their army against ours: %s") % Say.strength(_p().force(f), _p().force(player)), 13, DIM)
	if w.alliance_of(f) != "":
		_text(v, Say.pick("Союз: %s", "Union: %s") % _p().union_name(f), 13, DIM)
	var feels: Dictionary = _p().feels(f, player)
	v = _head(list, Say.pick("Как к нам относятся: %s (%s)", "How they feel about us: %s (%s)") % [Pacts.feeling_name(feels["sum"]), _plus(feels["sum"])])
	_why(v, feels["why"])
	var deals: Array = _p().deals_of(player).filter(func(d): return _p().other(d, player) == f)
	if not deals.is_empty():
		v = _head(list, Say.pick("Договоры", "Treaties"))
		for d in deals:
			var h := _h(v, 6)
			_text(h, _deal(d), 14, PALE).size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if not (d["kind"] in ["vassal", "tribute"] and d["b"] != player and d["kind"] == "tribute"):
				_button(h, Say.pick("Расторгнуть", "Break off"), func():
					_p().break_deal(player, d)
					_do({"ok": true, "text": Say.pick("Договор расторгнут", "The treaty has been broken off")})).tooltip_text = Say.pick("Отношения станут хуже. Нарушенное обещание помнят год.", "Relations will get worse. A broken promise is remembered for a year.")
	if w.at_war(player, f):
		v = _head(list, Say.pick("Мир", "Peace"))
		for t in Pacts.TERMS:
			_offer_to(v, f, {"kind": "peace", "terms": t}, Pacts.terms_name(t))
	else:
		v = _head(list, Say.pick("Предложить договор", "Offer a treaty"))
		for x in [["trade", Say.pick("Торговый договор", "A trade treaty")], ["calm", Say.pick("Договор о ненападении на год", "A non-aggression treaty for a year")], ["union", Say.pick("Союз", "A union")],
				["vassal", Say.pick("Стать нашим вассалом", "Become our vassal")], ["join", Say.pick("Объединиться в одну страну", "Become one country")]]:
			if not (x[0] == "calm" and w.allied(player, f)) and not (x[0] == "union" and w.allied(player, f)) and not (x[0] == "join" and not w.allied(player, f)):
				_offer_to(v, f, {"kind": x[0]}, x[1])
		if _e().energy(f) > 0:
			_offer_to(v, f, {"kind": "energy", "n": mini(3, _e().energy(f))}, Say.pick("Купить энергию: %d за %d в неделю", "Buy energy: %d for %d a week") % [mini(3, _e().energy(f)), mini(3, _e().energy(f)) * int(Pacts.ENERGY_PRICE)])
		if _e().energy(player) > 0:
			_offer_to(v, f, {"kind": "energy", "n": 1, "sell": true}, Say.pick("Продать энергию: 1 за %d в неделю", "Sell energy: 1 for %d a week") % int(Pacts.ENERGY_PRICE))
		_gifts(v, f)
		_land_deals(list, f)
		_war(list, f)
	_agents(list, f)

func _deal(d: Dictionary) -> String:
	var left := "" if int(d["until"]) < 0 else ", " + Say.weeks(maxi(1, int(d["until"]) - int(campaign.world.turn)))
	match d["kind"]:
		"trade": return Say.pick("Торговля: +%d в неделю каждому", "Trade: +%d a week for both") % roundi(float(d["sum"]))
		"calm": return Say.pick("Ненападение", "Non-aggression") + left
		"energy": return (Say.pick("Продаём энергию: %d за %d в неделю", "We sell energy: %d for %d a week") if d["a"] == player else Say.pick("Покупаем энергию: %d за %d в неделю", "We buy energy: %d for %d a week")) % [int(d["n"]), roundi(float(d["sum"]))] + left
		"vassal": return (Say.pick("Наш вассал, платит %d в неделю", "Our vassal, pays %d a week") if d["a"] == player else Say.pick("Мы вассал, платим %d в неделю", "We are a vassal and pay %d a week")) % roundi(float(d["sum"]))
		"tribute": return (Say.pick("Платят нам дань: %d в неделю", "They pay us tribute: %d a week") if d["a"] == player else Say.pick("Платим дань: %d в неделю", "We pay tribute: %d a week")) % roundi(float(d["sum"])) + left
	return ""

func _offer_to(v: Control, f: String, o: Dictionary, title: String) -> void:
	## One offer: what they would say, the reasons on request, and the button.
	var c: Dictionary = _p().weigh(player, f, o)
	var key := JSON.stringify(o)
	var h := _h(v, 6)
	var t := _text(h, title, 14, PALE)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.autowrap_mode = TextServer.AUTOWRAP_WORD
	if str(c["no"]) != "":
		var n := _text(h, str(c["no"]), 13, DIM)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n.autowrap_mode = TextServer.AUTOWRAP_WORD
		return
	var b := _button(h, (Say.pick("согласятся", "they will agree") if c["ok"] else Say.pick("откажут", "they will refuse")) + " (%s)" % _plus(c["sum"]), func():
		_open = "" if _open == key else key
		_build(), GOOD if c["ok"] else BAD)
	b.tooltip_text = Say.pick("Показать причины", "Show the reasons")
	_button(h, Say.pick("Предложить", "Offer"), func(): _do(_p().offer(player, f, o))).disabled = not c["ok"]
	if _open == key:
		_why(_v(_panel(v, CARD, BLUE, 8), 2), c["why"])

func _gifts(v: Control, f: String) -> void:
	var h := _h(v, 6)
	_text(h, Say.pick("Подарок", "A gift"), 14, PALE).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sum in [50, 200, 600]:
		var b := _button(h, str(sum), func(): _do(_p().offer(player, f, {"kind": "gift", "sum": sum})))
		b.disabled = float(_fd()["stock"]["supply"]) < sum
		b.tooltip_text = Say.pick("Отношения улучшатся на %d", "Relations will improve by %d") % roundi(_p().gift_worth(f, sum))

func _land_deals(list: Control, f: String) -> void:
	## Their regions next to ours, for money or for one of our own.
	var w = campaign.world
	var theirs: Array = w.regions_of(f).filter(func(id): return id != str(_fd(f)["capital"]) and w.regions[id]["neighbors"].any(func(n): return w.regions[n]["owner"] == player))
	if theirs.is_empty():
		return
	var v := _head(list, Say.pick("Купить или обменять земли", "Buy or exchange land"))
	var mine: Array = w.regions_of(player).filter(func(id): return id != str(_fd()["capital"]) and w.regions[id]["neighbors"].any(func(n): return w.regions[n]["owner"] == f))
	if not _give in mine:
		_give = mine[0] if not mine.is_empty() else ""
	if _give != "":
		_text(v, Say.pick("Взамен можем отдать", "We can give in return"), 13, DIM)
		var row := _flow(v)
		for id in mine.slice(0, 6):
			var b := _button(row, _name(id), func():
				_give = id
				_build())
			b.toggle_mode = true
			b.set_pressed_no_signal(id == _give)
	for id in theirs.slice(0, 6):
		var fair: float = _p().land_price(id)
		_offer_to(v, f, {"kind": "land", "region": id, "sum": roundf(fair * 1.5)}, Say.pick("%s за %d", "%s for %d") % [_name(id), roundi(fair * 1.5)])
		if _give != "":
			_offer_to(v, f, {"kind": "swap", "region": id, "give": _give}, Say.pick("%s в обмен на %s", "%s in exchange for %s") % [_name(id), _name(_give)])

func _war(list: Control, f: String) -> void:
	var v := _head(list, Say.pick("Война", "War"))
	var c: Dictionary = _p().can_declare(player, f)
	var good: bool = _p().has_claim(player, f)
	_text(v, Say.pick("У нас есть повод для войны.", "We have a reason for war.") if good and c["ok"] else (str(c["text"]) if str(c["text"]) != "" else ""), 13, GOOD if good and c["ok"] else DIM)
	if good and str(c["text"]) != "":
		_text(v, str(c["text"]), 13, DIM)
	var row := _flow(v)
	var k: Dictionary = _p().can_claim(player, f)
	var b := _button(row, Say.pick("Подготовить повод: %d, %s", "Prepare a reason: %d, %s") % [int(Pacts.CLAIM_PRICE), Say.weeks(Pacts.CLAIM_WEEKS)], func(): _do(_p().claim(player, f)))
	b.disabled = not k["ok"]
	b.tooltip_text = str(k["text"])
	b = _button(row, Say.pick("Объявить войну", "Declare war"), func(): _do(_p().declare(player, f)), BAD)
	b.disabled = not c["ok"]
	b.tooltip_text = str(c["text"])

func _agents(list: Control, f: String) -> void:
	var v := _head(list, Say.pick("Тайные операции", "Secret operations"))
	var row := _flow(v)
	for op in ["sabotage", "cyber", "disinfo"]:
		var o: Dictionary = campaign.sim.ops.OPS[op]
		var c: Dictionary = campaign.sim.ops.can_run(player, op, f)
		var b := _button(row, "%s: %d" % [Tx.t(o["name"]), campaign.sim.ops.price(player, op)], func():
			var r: Dictionary = campaign.sim.ops.run(player, op, f)
			if r.get("exposed", false):
				_p().mood(player, f, -15.0)
			_do({"ok": r["ok"], "text": Say.up(str(r["text"]))}))
		b.disabled = not c["ok"]
		b.tooltip_text = str(c["text"])
