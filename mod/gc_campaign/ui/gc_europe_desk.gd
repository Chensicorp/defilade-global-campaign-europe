extends "gc_politics_desk.gd"
## The desk of the common staff (core/gc_europe.gd), for the campaign "Europe".
##   staff    the state of the war, where the allies gather, whom to ask for troops
##   people   the ten people around the player and the errands of six of them

const BattleCard := preload("gc_battle_card.gd")
const Words := preload("../core/gc_staff_words.gd")

var page := "staff"

func _e():
	return campaign.sim.europe

static func acts(a: int) -> String:
	return [Words.pick("Мятеж в своей стране", "A rising at home"), Words.pick("Первые удары", "The first attacks"), Words.pick("Вторжение", "The invasion"), Words.pick("Перелом", "The turning point")][clampi(a, 1, 4) - 1]

static func line(c) -> String:
	## Over the map, in the place of the aim.
	var e = c.sim.europe
	var s: Dictionary = e.of()
	if str(s["ending"]) != "":
		return "[b]%s[/b]\n" % Tx.t(BattleCard.EUROPE[s["ending"]][0])
	var out := "[b]%s[/b]\n%s\n" % [acts(int(s["act"])), invasion(e)]
	if not s["blow"].is_empty():
		out += Words.pick("Разведка ждёт удара: %s.", "Intelligence expects an attack: %s.") % c.world.regions[s["blow"]["region"]]["name"] + "\n"
	return out

static func invasion(e) -> String:
	if e.act() < 3:
		return Words.pick("Россия собирает войска у границ Альянса.", "Russia is gathering troops at the borders of the Alliance.")
	var d := float(e.of()["drive"])
	if d >= 100.0:
		return Words.pick("Противник наступает и получает подкрепления.", "The enemy is advancing and receiving reinforcements.")
	if d >= 60.0:
		return Words.pick("Противник понёс потери, но продолжает наступать.", "The enemy has suffered losses but goes on attacking.")
	if d >= 25.0:
		return Words.pick("Наступление противника слабеет.", "The enemy's offensive is weakening.")
	return Words.pick("У противника почти не осталось сил для наступления.", "The enemy has almost no strength left to attack.")

static func trusted(x: float) -> String:
	if x < 30.0:
		return Words.pick("союзники вам не доверяют", "the allies do not trust you")
	if x < 55.0:
		return Words.pick("союзники ждут, что вы сделаете", "the allies are waiting to see what you do")
	if x < 80.0:
		return Words.pick("союзники выполняют ваши планы", "the allies follow your plans")
	return Words.pick("союзники готовы идти за вами", "the allies are ready to follow you")

func _title() -> String:
	return Tx.t("THE COMMON STAFF")

func _pages(box: Control) -> void:
	var row := _h(box, 6)
	for p in [["staff", Say.pick("Положение и союзники", "The war and the allies")], ["people", Say.pick("Люди вокруг вас", "The people around you")]]:
		var b := _button(row, p[1], func():
			page = p[0]
			_says = ""
			_build())
		b.toggle_mode = true
		b.set_pressed_no_signal(page == p[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 34

func _content(cols: Control) -> void:
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(_body)
	tab = page
	var list := _list()
	if page == "people":
		_people(list)
		return
	var row := _h(list, 12)
	var left := _v(row, 10)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right := _v(row, 10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_state(_v(_panel(left, CARD, EDGE, 10), 5))
	_direction(_v(_panel(left, CARD, EDGE, 10), 5))
	_lend(_v(_panel(right, CARD, EDGE, 10), 5))

# ------------------------------------------------------------------ the war and the allies

func _state(v: Control) -> void:
	var s: Dictionary = _e().of()
	_text(v, acts(_e().act()), 18, GOLD)
	_text(v, invasion(_e()), 14, PALE)
	var c := float(s["council"])
	_bar(v, Say.pick("Доверие союзников", "The allies' trust"), c / 100.0, trusted(c), GOOD if c >= 55.0 else (GOLD if c >= 30.0 else BAD))
	_text(v, Say.pick("Чем больше доверия, тем больше армий идёт туда, куда укажет общий штаб. Доверие растёт, когда ваши войска защищают союзников.", "The more trust, the more armies go where the common staff sends them. Trust grows when your troops defend the allies."), 13, DIM)
	if not s["blow"].is_empty():
		_text(v, Say.pick("Разведка ждёт удара: %s.", "Intelligence expects an attack: %s.") % _name(s["blow"]["region"]), 14, BAD)
	var lost: Array = _e().taken()
	if not lost.is_empty():
		_text(v, Say.pick("Земли Альянса, занятые противником: %s.", "Land of the Alliance held by the enemy: %s.") % ", ".join(lost.map(_name)), 14, BAD)

func _direction(v: Control) -> void:
	_text(v, Say.pick("Главное направление", "The main direction"), 16, GOLD)
	var s: Dictionary = _e().of()
	var now: String = _e().main()
	_text(v, Say.pick("Союзники собирают войска: %s.", "The allies are gathering their troops: %s.") % _name(now) if now != "" and _e().act() >= 2 else Say.pick("Пока на Европу не напали, союзники держат войска дома.", "Until Europe is attacked, the allies keep their troops at home."), 14, PALE)
	var all := [""]
	for id in campaign.world.regions:
		if _e()._ours(id) and campaign.world.allied(player, campaign.world.regions[id]["owner"]) and (campaign.world.is_frontier(id, player) or id == str(s["main"]) or _e().way_to(id) == "land" or str(campaign.world.regions[id]["owner"]) == player):
			all.append(id)
	var pick_at := OptionButton.new()
	pick_at.fit_to_longest_item = false
	pick_at.clip_text = true
	for i in all.size():
		pick_at.add_item(Say.pick("Пусть решает штаб", "Let the staff decide") if all[i] == "" else "%s · %s" % [_name(all[i]), _country(campaign.world.regions[all[i]]["owner"])])
		if all[i] == str(s["main"]):
			pick_at.select(i)
	pick_at.disabled = _e().act() < 2
	pick_at.item_selected.connect(func(i):
		_e().set_main(all[i])
		_do({"text": ""}))
	v.add_child(pick_at)

func _lend(v: Control) -> void:
	_text(v, Say.pick("Попросить армию у союзника", "Ask an ally for an army"), 16, GOLD)
	var first: String = _e().can_ask("")["text"] if _e().act() < 2 else ""
	var from: Array = _e().lenders()
	if _e().act() < 2:
		from = []
	from.sort_custom(func(a, b): return campaign.sim.diplomacy.power(a) > campaign.sim.diplomacy.power(b))
	for f in from.slice(0, 8):
		var chk: Dictionary = _e().can_ask(f)
		first = chk["text"]
		var b := _wide(v, _country(f), func(): _do(_e().ask(f)))
		b.disabled = not chk["ok"]
	_text(v, first if first != "" else Say.pick("Свободных армий у союзников нет.", "The allies have no armies to spare."), 13, DIM)
	for a in campaign.world.armies_of(player):
		if a.has("lent"):
			var id: String = a["id"]
			_wide(v, Say.pick("Вернуть армию: %s", "Return the army: %s") % _country(a["lent"]), func():
				_e().give_back(id)
				_do({"text": Say.pick("Армия снова подчиняется своей стране.", "The army is under its own country's orders again.")}), GOLD)

# ------------------------------------------------------------------ the people

static func post(role: String) -> String:
	match role:
		"chief": return Words.pick("Начальник Генерального штаба", "Chief of the General Staff")
		"field": return Words.pick("Командующая полевыми войсками", "Commander of the field troops")
		"minister": return Words.pick("Министр обороны", "Defence minister")
		"diplomat": return Words.pick("Министр иностранных дел", "Foreign minister")
		"interior": return Words.pick("Министр внутренних дел", "Interior minister")
		"spy": return Words.pick("Глава разведки", "Head of intelligence")
		"rival": return Words.pick("Лидер оппозиции", "Opposition leader")
		"reporter": return Words.pick("Журналистка", "Reporter")
		"captain": return Words.pick("Командир роты", "Company commander")
	return Words.pick("Вожак мятежа", "Leader of the rising")

static func about(role: String) -> String:
	match role:
		"chief": return Words.pick("Осторожен и бережёт бригады. Считает, что защищать страну нужно на своей границе.", "Cautious and sparing with brigades. Believes the country must be defended on its own border.")
		"field": return Words.pick("Упряма и быстро принимает решения. Хочет встретить противника на земле союзников.", "Stubborn and quick to decide. Wants to meet the enemy on the allies' land.")
		"minister": return Words.pick("Честолюбив и умеет торговаться. Уверен, что с Москвой можно договориться.", "Ambitious and good at bargaining. Sure that a deal with Moscow is possible.")
		"diplomat": return Words.pick("Сорок лет ведёт переговоры. Просит не забывать об Украине.", "Has negotiated for forty years. Asks that Ukraine not be forgotten.")
		"interior": return Words.pick("Бывший полицейский. Любит порядок и не любит долгих споров.", "A former policeman. Likes order and dislikes long arguments.")
		"spy": return Words.pick("Говорит мало и только то, что проверила.", "Says little, and only what she has checked.")
		"rival": return Words.pick("Требует думать сначала о доме. На выборах может стать вашим преемником.", "Demands that home come first. May take your place after an election.")
		"reporter": return Words.pick("Ездит туда, куда не пускают прессу, и задаёт неудобные вопросы.", "Goes where the press is not allowed and asks awkward questions.")
		"captain": return Words.pick("До войны преподавал физику в школе. Помнит имена всех своих солдат.", "Taught physics at school before the war. Remembers the name of every soldier he has.")
	return Words.pick("Бывший подрядчик. Умеет нравиться людям и любит деньги.", "A former contractor. Knows how to please people and loves money.")

static func errand(role: String) -> String:
	match role:
		"chief": return Words.pick("Укрепить границу", "Fortify the border")
		"field": return Words.pick("Дать войскам отдых", "Rest the troops")
		"minister": return Words.pick("Заказать припасы", "Order supplies")
		"diplomat": return Words.pick("Объехать союзников", "Visit the allies")
		"interior": return Words.pick("Искать оружие", "Search for weapons")
	return Words.pick("Сорвать удар", "Disrupt the next attack")

func _people(list: Control) -> void:
	var chk: Dictionary = _e().can_send("spy")
	_text(list, Say.pick("Раз в четыре недели можно дать поручение одному из этих людей.", "Every four weeks you can give one of these people an assignment.") if chk["ok"] else chk["text"], 14, BLUE)
	var grid := GridContainer.new()
	grid.columns = 3 if size.x >= 1100.0 else 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(grid)
	for role in _e().TEAM + _e().AROUND:
		if role == "rebel" and not _e().of()["risen"]:
			continue
		var card := _panel(grid, CARD, EDGE, 10)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var v := _v(card, 5)
		v.custom_minimum_size.x = 250
		var top := _h(v, 10)
		var path: String = campaign.photo_path(Faces.team(role))
		Look.photo(top, texture.call(path) if texture.is_valid() and path != "" else null, 110.0, float(absi(hash(role)) % 5 - 2)).clip = true
		var tv := _v(top, 2)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_text(tv, _e().word(role, "full"), 17, GOLD)
		_text(tv, post(role), 13, DIM)
		_text(tv, about(role), 13, PALE)
		if role in _e().TEAM:
			var gap := Control.new()
			gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
			v.add_child(gap)
			var may: Dictionary = _e().can_send(role)
			var b := _button(v, errand(role), func(): _do(_e().send(role)))
			b.disabled = not may["ok"]
			b.tooltip_text = may["text"]
