extends "gc_offensive_menu.gd"
## Construction in a district: the player's side of core/gc_works.gd and of the roads (gc_nation.build_infra).
## On the left what stands there, as a picture and in words, and where else there is work; on the right what can be built, for how much and for what.

const Works := preload("../core/gc_works.gd")
const WATCH := 5                  # districts of the front offered in the list

var region := ""

func start(at := "") -> void:
	region = at if _is_ours(at) else _first()
	resized.connect(_build)
	_build()

func _k():
	return campaign.sim.works

func _is_ours(id: String) -> bool:
	return campaign.world.regions.has(id) and campaign.world.regions[id]["owner"] == player

func _first() -> String:
	var busy: Array = _k().sites(player)
	if not busy.is_empty():
		return busy[0]
	var front := _front()
	return front[0] if not front.is_empty() else str(campaign.world.factions[player]["capital"])

func _front() -> Array:
	## Our districts next to the enemy, the most threatened first.
	var w = campaign.world
	var out: Array = w.regions_of(player).filter(func(id): return w.threat_at(id, player) > 0.0)
	out.sort_custom(func(a, b): return _gap(a) > _gap(b) if _gap(a) != _gap(b) else a < b)
	return out.slice(0, WATCH)

func _gap(id: String) -> float:
	return campaign.world.threat_at(id, player) - campaign.world.power_in(id, player)

func _build() -> void:
	if campaign == null or size.y < 100.0:
		return
	for c in get_children():
		remove_child(c)
		c.queue_free()
	if not _is_ours(region):            # lost, and nothing left to build in
		_close.call_deferred()
		return
	var w = campaign.world
	_plate = _panel(self, PLATE, EDGE, 16)
	var s := (size - Vector2(40, 40)).min(Vector2(1180, 720)).max(Vector2(640, 420))
	_plate.size = s
	_plate.custom_minimum_size = s
	_plate.position = ((size - s) * 0.5).floor()
	var box := _v(_plate, 8)
	var head := _h(box, 8)
	_text(head, Say.pick("СТРОЙКА: %s", "CONSTRUCTION: %s") % _name(region), 22, GOLD).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(head, Say.pick("Припасов на складах: %d. Строек: %d из %d", "Supplies in the depots: %d. Building sites: %d of %d") % [int(w.factions[player]["stock"]["supply"]), _k().sites(player).size(), _k().sites_max(player)], 14, DIM)
	_button(head, "✕", _close)
	if _says != "":
		_text(box, _says, 14, BLUE)
	var cols := _h(box, 14)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in 2:
		_body = VBoxContainer.new()
		_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_body.size_flags_stretch_ratio = 0.8 if side == 0 else 1.0
		cols.add_child(_body)
		tab = "works%d" % side
		if side == 0:
			_stands(_list())
		else:
			_offers(_list())

func _stands(list: Control) -> void:
	_text(list, Say.pick("Что здесь стоит", "What stands here"), 16, GOLD)
	var pic := Picture.new()
	pic.level = _k().level(region)
	pic.town = campaign.world.hub(region)
	pic.building = not _k().project(region).is_empty()
	pic.custom_minimum_size = Vector2(300, 150)
	list.add_child(pic)
	var v := _v(_panel(list, CARD, EDGE, 10), 3)
	var n: int = _k().level(region)
	_text(v, Say.pick("Оборона", "Defences"), 16, GOLD)
	if n == 0:
		_text(v, Works.step_name(0), 14, DIM)
	for i in n:
		_text(v, "✓ " + Say.up(Works.step_text(i + 1)), 14, PALE)
	if n > 0:
		_text(v, Say.pick("Всё это ждёт врага в каждом бою за район.", "All this waits for the enemy in every battle for the district."), 13, GOOD)
	v = _v(_panel(list, CARD, EDGE, 10), 3)
	_text(v, Say.pick("Дороги", "Roads"), 16, GOLD)
	_text(v, Say.up(Say.roads(int(campaign.world.regions[region].get("infra", 3)))), 14, PALE)
	var others := []
	for id in _k().sites(player) + _front():
		if id != region and not id in others:
			others.append(id)
	if others.is_empty():
		return
	_text(list, Say.pick("Стройки и опасные районы", "Building sites and threatened districts"), 16, GOLD)
	var f := _flow(list)
	for id in others:
		var p: Dictionary = _k().project(id)
		_button(f, _name(id) + ("" if p.is_empty() else ", " + Say.weeks(_k().weeks_left(id))), func(): _show_other(id))

func _show_other(id: String) -> void:
	region = id
	_says = ""
	_build()

func _offers(list: Control) -> void:
	for kind in Works.KINDS:
		_text(list, Say.pick("Укрепить оборону", "Strengthen the defences"), 16, GOLD)
		var p: Dictionary = _k().project(region)
		if not p.is_empty():
			var v := _v(_panel(list, CARD, BLUE, 10), 5)
			_text(v, Works.step_name(int(p["step"])), 16, PALE)
			_text(v, Say.pick("Строится, осталось: %s", "Under construction, time left: %s") % Say.weeks(_k().weeks_left(region)), 14, BLUE)
			_text(v, Say.pick("Пока в районе идут бои или он отрезан, работа стоит.", "The work stops while there is fighting in the district or it is cut off."), 13, DIM)
			_button(_flow(v), Say.pick("Остановить, вернётся половина припасов", "Call it off, half of the supplies come back"), func(): _do(_k().call_off(player, region)))
		var at: int = _k().level(region, kind) + (0 if p.is_empty() else 1)
		var steps: Array = Works.KINDS[kind]
		if at >= steps.size() and p.is_empty():
			_text(list, Say.pick("Здесь построено всё, что можно.", "Everything that can be built here has been built."), 14, GOOD)
		for i in range(at, steps.size()):
			var next: bool = i == at and p.is_empty()
			_offer(list, Works.step_name(i + 1), Works.step_text(i + 1), Say.pick("врагу труднее взять район и без вас", "the district is harder to take, with you or without you"),
				float(steps[i]["supply"]), Say.weeks(int(steps[i]["weeks"])), _k().can_build(player, region, kind) if next else {"ok": false, "text": Say.pick("Сначала предыдущая ступень", "The step before it comes first")},
				(func(): _do(campaign.build(player, region, kind))) if next else Callable())
	_text(list, Say.pick("Дороги", "Roads"), 16, GOLD)
	var nat = campaign.sim.nation
	_offer(list, Say.pick("Дороги и рельсы", "Roads and rails"), "", Say.pick("больше войск получит припасы, промышленность даст больше", "the roads feed more troops, and industry brings more"), nat.infra_cost(region), "",
		nat.can_build(player, region), func(): _do(campaign.build_infra(player, region)))
	_text(list, Say.pick("Если враг возьмёт район, гнёзда и бункеры будут взорваны, окопы останутся.", "If the enemy takes the district, the nests and bunkers will be blown up; the trenches remain."), 13, DIM)

func _offer(list: Control, title: String, field: String, land: String, supply: float, time: String, chk: Dictionary, f: Callable) -> void:
	## One thing to build. Without `f` it is only shown: what comes after the next step.
	var v := _v(_panel(list, CARD, EDGE, 8), 2)
	var h := _h(v, 8)
	_text(h, title, 16, PALE if f.is_valid() else DIM).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(h, Say.pick("Припасов: %d", "Supplies: %d") % int(supply) + (", " + time if time != "" else ""), 14, PALE if f.is_valid() else DIM)
	if field != "":
		_text(v, Say.pick("В бою: %s", "In battle: %s") % field, 14, GOOD if f.is_valid() else DIM)
	if not f.is_valid():
		return
	_text(v, Say.pick("На карте: %s", "On the map: %s") % land, 14, BLUE)
	var row := _h(v, 8)
	var why := _text(row, "" if chk["ok"] else str(chk["text"]), 13, BAD)
	why.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	why.autowrap_mode = TextServer.AUTOWRAP_WORD
	var b := _button(row, Say.pick("Строить", "Build"), f)
	b.disabled = not chk["ok"]
	b.custom_minimum_size.x = 120

func _do(r: Dictionary) -> void:
	_says = str(r["text"])
	if r["ok"]:
		changed.emit()
	_build()

class Picture extends Control:
	## The district from the side: the town, the field before it and the works that stand there.
	var level := 0
	var town := false
	var building := false

	func _draw() -> void:
		var s := size
		var ink := Look.INK
		var earth: Color = Look.HEAD
		draw_rect(Rect2(Vector2.ZERO, s), Look.CHART)
		var far := s.y * 0.52
		draw_rect(Rect2(0, far, s.x, s.y - far), Look.CHART.lerp(Look.GREEN, 0.28))
		for i in 8 if town else 3:
			var h: float = [38, 24, 52, 30, 44, 20, 34, 26][i] * (1.0 if town else 0.45)
			draw_rect(Rect2(s.x * 0.08 + i * 30.0, far - h, 24, h), Look.FAINT)
		var front := s.y * 0.72
		if level >= 3:
			_trench(s.y * 0.6, 40.0, earth)
		if level >= 1:
			_trench(front, 14.0, earth)
		if level >= 4:
			for i in 4:
				var x: float = s.x * [0.16, 0.38, 0.62, 0.84][i]
				draw_arc(Vector2(x, front), 9.0, PI, TAU, 12, earth, 5.0)
				draw_line(Vector2(x, front - 5), Vector2(x + 13, front - 10), ink, 2.5)
		if level >= 5:
			for i in 3:
				var at := Vector2(s.x * [0.27, 0.73, 0.5][i], front if i < 2 else s.y * 0.6)
				draw_rect(Rect2(at + Vector2(-17, -13), Vector2(34, 17)), Look.EDGE)
				draw_rect(Rect2(at + Vector2(-17, -13), Vector2(34, 17)), ink, false, 1.5)
				draw_line(at + Vector2(-11, -6), at + Vector2(11, -6), ink, 3.0)
		if level >= 2:
			var y := s.y * 0.83
			for x in range(12, int(s.x) - 12, 12):
				draw_arc(Vector2(x, y), 5.0, 0, TAU, 10, ink, 1.0)
		if level >= 4:
			for x in range(20, int(s.x) - 12, 34):
				var p := Vector2(x, s.y * 0.94)
				if absf(p.x - s.x * 0.5) < 26.0:
					continue
				draw_line(p + Vector2(-6, -5), p + Vector2(6, 5), ink, 2.5)
				draw_line(p + Vector2(-6, 5), p + Vector2(6, -5), ink, 2.5)
				draw_circle(p + Vector2(17, 0), 2.5, Look.RED)
		if building:                 # a crane over the works
			var c := Vector2(s.x * 0.9, front)
			draw_line(c, c - Vector2(0, 62), Look.PEN, 3.0)
			draw_line(c + Vector2(12, -62), c + Vector2(-46, -62), Look.PEN, 3.0)
			draw_line(c + Vector2(-38, -62), c + Vector2(-38, -40), Look.PEN, 1.5)
		draw_rect(Rect2(Vector2.ZERO, s), Look.EDGE, false, 1.0)

	func _trench(y: float, from: float, col: Color) -> void:
		var pts := PackedVector2Array()
		var x := from
		while x <= size.x - from:
			pts.append(Vector2(x, y + (5.0 if pts.size() % 2 == 1 else 0.0)))
			x += 22.0
		draw_polyline(pts, col, 4.0, true)
