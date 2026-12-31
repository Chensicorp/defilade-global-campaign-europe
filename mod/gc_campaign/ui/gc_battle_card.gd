extends "gc_offensive_menu.gd"
## The cards around a battle played in Defilade: the forces, the odds and the stakes before it, what it decided after it.

signal fight(region: String)


func open_battle(b: Dictionary, waiting: int) -> void:
	if b.has("sortie"):
		_open_sortie(b)
		return
	var sd = campaign.sim.showdown
	var v: Dictionary = sd.view(b, player)
	var region: String = b["region"]
	var box := _card()
	_plate.custom_minimum_size.x = 820
	_text(box, (Tx.t("Battle for %s: we attack") if v["attack"] else Tx.t("Battle for %s: we hold")) % _name(region), 24, GOLD, true)
	var under: Array = []
	if not v["op"].is_empty() and v["attack"]:
		under.append(Tx.t("Operation “%s”") % Tx.t(v["op"]["name"]))
	under.append(Tx.t(str(campaign.world.regions[region]["terrain"])))
	under.append(Tx.t(str(campaign.sim.weather.KINDS.get(v["weather"], {}).get("name", v["weather"]))))
	var hour := float(v["field"].get("hour", 12.0))
	if Match.on and Match.fits(b["order"]) and hour != 12.0:
		under.append(Say.pick("раннее утро", "early morning") if hour < 12.0 else Say.pick("вечерние сумерки", "nightfall"))
	if waiting > 1:
		under.append(Tx.t("battles this week: %d") % waiting)
	_text(box, " · ".join(under), 14, DIM, true)
	var clock: Array = sd.clock_lines(b)
	if not clock.is_empty():
		_text(box, ", ".join(clock), 15, GOLD, true)
	var row := _h(box, 16)
	_side(row, player, v["ours"], v["have"][0], GOOD)
	v["theirs"]["guard"] = b.has("guard")
	v["theirs"]["more"] = Match.on and Match.fits(b["order"]) and not b.has("guard")
	_side(row, v["enemy"], v["theirs"], v["have"][1], BAD, v["force"].get("enemy", {}))
	_pick(box, b, v)
	_bar(box, Tx.t("Chances of success"), v["odds"], Say.odds(float(v["odds"])), GOOD if float(v["odds"]) >= 0.55 else (GOLD if float(v["odds"]) >= 0.4 else BAD))
	_text(box, Say.pick("Если поручить бой командиру: %s", "If you leave it to the commander: %s") % Say.odds(campaign.sim.commander_odds(b, player)), 13, DIM, true)
	var st: Dictionary = campaign.world.factions[player]["stock"]
	_text(box, Say.pick("Припасы на месте: %s. В тылу в запасе людей %d, припасов %d.", "Supplies on the spot: %s. In reserve: men %d, supplies %d.") % [Say.stores(float(v["have"][0]["sup"])), int(st["manpower"]), int(st["supply"])], 13, BLUE, true)
	var cols := _h(box, 16)
	var a := _v(cols, 2)
	a.custom_minimum_size.x = 392
	_text(a, Tx.t("What waits on the field"), 14, GOLD)
	for x in sd.field_lines(b, player):          # some of the lines are kept with the battle, in the language it began in
		_text(a, ("+  " if x[0] > 0 else ("−  " if x[0] < 0 else "·  ")) + Retell.say(str(x[1]), campaign.world), 13, GOOD if x[0] > 0 else (BAD if x[0] < 0 else DIM))
	var s := _v(cols, 2)
	s.custom_minimum_size.x = 376
	_text(s, Tx.t("What is at stake"), 14, GOLD)
	for x in v["stakes"]:
		_text(s, "·  " + str(x), 13, PALE)
	var real: bool = Match.on and Match.fits(b["order"])
	if real:
		b.erase("delay")          # pressed before battles were matches, in an old save: a match that is won holds the ground
	_wide(_foot, Say.pick("Командовать боем самому.", "Command the battle yourself.") if real else Say.pick("Командовать боем самому. Решительную победу можно одержать только так.", "Command the battle yourself. A decisive victory is possible only this way."), func():
		b.erase("watch")
		fight.emit(region)
		_close(), GOLD)
	if real:
		_wide(_foot, Say.pick("Наблюдать за боем: командуют офицеры. Взять команду по ходу боя нельзя.", "Watch the battle: the officers are in command. You cannot take over once it has begun."), func():
			b["watch"] = true
			fight.emit(region)
			_close())
	if not v["attack"] and not real:          # a match has no clock to hold out for: won or lost, the ground would be given up
		_wide(_foot, Say.pick("Прикрыть отход: задержать противника, пока армия отступает", "Cover the withdrawal: hold the enemy while the army pulls back"), func():
			b.erase("watch")
			campaign.order_delay(region)
			fight.emit(region)
			_close())
	_wide(_foot, Say.pick("Поручить бой командиру на месте.", "Leave the battle to the commander on the spot."), func(): _settle(region, "commander"))
	_wide(_foot, (Say.pick("Отменить атаку. Бригада останется в своих траншеях, потерь не будет.", "Call off the attack. The brigade will stay in its trenches, and there will be no losses.") if v["attack"] and b.get("local", false) else Say.pick("Отменить атаку. Небольшие потери всё равно будут, позиция останется у противника.", "Call off the attack. There will still be some losses, and the enemy will keep the position.") if v["attack"] else Say.pick("Отойти на вторую линию. Почти все солдаты уцелеют, противник займёт передовые траншеи.", "Fall back to the second line. Almost all the soldiers will survive, and the enemy will take the forward trenches.") if b.get("local", false) else Say.pick("Отступить. Почти все солдаты уцелеют, регион займёт противник.", "Withdraw. Almost all the soldiers will survive, and the enemy will occupy the region.")),
		func(): _settle(region, "withdraw"))
	_wide(_foot, Tx.t("Look at the map first"), _close, DIM)

func _open_sortie(b: Dictionary) -> void:
	var k: Dictionary = campaign.sim.sortie.KINDS[b.get("as", b["sortie"])]
	var region: String = b["region"]
	var box := _card()
	_text(box, Tx.t(k["title"]) % _name(region), 24, GOLD, true)
	var hunt: bool = b["sortie"] == "hunt"
	if hunt:
		_text(box, campaign.sim.europe.hunt_text(int(b["why"])), 14, DIM, true)
	if not hunt or b.has("as"):      # what the player has to do
		_text(box, _task(str(b.get("as", b["sortie"]))), 14, DIM, true)
	for x in [["Our party", _party(b["order"]), GOOD], ["The enemy there", b["order"]["enemy"], BAD]]:
		_text(box, Tx.t(x[0]), 15, x[2])
		var kinds := {}
		for u in x[1]:
			kinds[u] = int(kinds.get(u, 0)) + 1
		_text(box, ", ".join(kinds.keys().map(func(u): return Tx.t(u) + (" × %d" % kinds[u] if kinds[u] > 1 else ""))), 14, PALE)
	_text(box, Tx.t("What is at stake"), 15, GOLD)
	_text(box, "·  " + (campaign.sim.europe.hunt_stake(int(b["why"])) if hunt else _stake(b)), 14, PALE)
	_text(box, "·  " + Say.pick("При неудаче потеряем только людей этой группы", "If we fail, we lose only the men of this party"), 14, PALE)
	_wide(_foot, Say.pick("Повести группу самому", "Lead the party yourself"), func():
		fight.emit(region)
		_close(), GOLD)
	_wide(_foot, Say.pick("Поручить командиру: шансы равны, результат будет вдвое меньше", "Leave it to the commander: the chances are even, and the effect will be half as great"), func(): _settle(region, "commander"))
	_wide(_foot, Tx.t("Call it off"), func(): _settle(region, "withdraw"), DIM)

static func _party(order: Dictionary) -> Array:
	## Every squad of ours on the field: the mortar behind a raiding party is one of them.
	return order["player"] + order.get("cover", [])

func _stake(b: Dictionary) -> String:
	## Only a camp where an attack is being prepared has something to delay and stores to burn.
	if b["sortie"] == "raid" and campaign.sim.offensives.find(str(b.get("op_id", ""))).is_empty():
		return Say.pick("В случае успеха в войсках противника здесь начнётся беспорядок", "If we succeed, the enemy troops here will be in disorder")
	return Tx.t(campaign.sim.sortie.KINDS[b["sortie"]]["stake"])

func _task(kind: String) -> String:
	## What the party does and what the player has to do on the field.
	if kind == "ambush":
		return Say.pick("Группа ждёт у дороги колонну снабжения. Не выдавайте себя, пока машины не остановятся рядом, и уничтожьте их прежде, чем они поедут дальше. Затем удерживайте дорогу три минуты, пока с машин снимают груз: за колонной идёт охрана, а следом придёт подкрепление противника.", "The party waits by the road for a supply convoy. Stay hidden until the vehicles halt beside you, and destroy them before they drive on. Then hold the road for three minutes while the load is carried off: the escort walks behind the convoy, and enemy reinforcements will arrive after it.")
	return Say.pick("Группа идёт к лагерю в тылу противника. Уничтожьте лагерь и верните людей туда, откуда они вышли, пока к врагу не подошло подкрепление.", "The party is going for a camp behind the enemy's line. Destroy the camp and bring your men back to where they started before enemy reinforcements arrive.")

func _settle(region: String, how: String) -> void:
	campaign.settle(region, how)
	changed.emit()
	_close()

func _bill(box: Control, x: Dictionary, counted := {}) -> void:
	## Every man and vehicle lost on the field is missing on the map; what it takes to make the losses good.
	_text(box, Tx.t("The bill"), 15, GOLD)
	for s in [["ours", "Lost: %s", BAD], ["theirs", "The enemy lost: %s", GOOD]]:
		if not counted.is_empty():
			break        # the lines above have told it already
		var parts := [Tx.t("%d men") % int(round(float(x[s[0]]["men"])))]
		for k in ["tank", "ifv", "artillery"]:
			if float(x[s[0]][k]) >= 1.0:
				parts.append("%s %d" % [Tx.t(k), int(x[s[0]][k])])
		_text(box, "·  " + Tx.t(s[1]) % ", ".join(parts), 14, s[2])
	if int(counted.get("wounded", 0)) > 0:
		_text(box, "·  " + Tx.one(Say.pick("Раненые вернутся в запас через %d недель: %d", "The wounded are back in the reserve in %d weeks: %d") % [Machines.HEAL_WEEKS, int(counted["wounded"])]), 14, PALE)
	for a in x.get("dissolved", []):
		_text(box, "·  " + Say.pick("Армия разбита и распущена: %s. Уцелевшие вернулись в запас: %d", "The army is broken and disbanded: %s. Survivors back in the reserve: %d") % [str(a["title"]), int(a["away"])], 14, BAD)
	var stands: bool = x.get("dissolved", []).is_empty() or not x["left"].get("armies", {}).is_empty()      # a dissolved army has nothing left to count or to fill
	if stands:
		var left := [Say.pick("людей %d", "men %d") % int(x["left"]["men"])]
		for k in ["tank", "ifv", "artillery"]:
			if float(x["ours"][k]) + float(x["left"][k]) >= 1.0:
				left.append("%s %d" % [Tx.t(k), int(x["left"][k])])
		_text(box, "·  " + Say.pick("В армии осталось: %s", "The army has left: %s") % ", ".join(left), 14, PALE)
		_text(box, "·  " + Say.pick("Припасы армии до боя: %s, сейчас: %s", "The army's supplies: %s before, %s now") % [Say.stores(float(x["sup"][0])), Say.stores(float(x["sup"][1]))], 14, PALE)
	var spent: Dictionary = x.get("spent", {})
	if not spent.is_empty():
		_text(box, "·  " + Say.pick("На подкрепления, укрепления и удары ушло припасов %d", "Reinforcements, field works and strikes took %d supplies") % int(spent["supply"])
			+ (Say.pick(", ударов с воздуха: %d", ", air strikes: %d") % int(spent["strikes"]) if int(spent["strikes"]) > 0 else ""), 14, PALE)
	if stands:
		_text(box, "·  " + Say.pick("Чтобы восполнить потери, нужно людей %d и припасов %d. После боя в тылу было %d и %d.", "To make the losses good: men %d, supplies %d. After the battle the rear had %d and %d.") % [int(ceil(float(x["need"]["manpower"]))), int(ceil(float(x["need"]["supply"]))),
			int(x["pool"]["manpower"]), int(x["pool"]["supply"])], 14, PALE if float(x["pool"]["manpower"]) >= float(x["need"]["manpower"]) else BAD)

const Machines := preload("../core/gc_machines.gd")
const Match := preload("../core/gc_match.gd")

func _cars(x: Dictionary) -> String:
	var out := ""
	for k in ["tank", "ifv", "artillery"]:
		if int(x.get(k, 0)) > 0:
			out += ", %s %d" % [Tx.t(k), int(x[k])]
	return out

func _burnt(x: Dictionary) -> String:
	var cars := _cars(x)
	return Say.pick("; сгорело", "; burnt") + cars.replace(",", "") if cars.count(",") == 1 else (Say.pick("; сгорело: ", "; burnt: ") + cars.substr(2) if cars != "" else "")

func _caught(x: Dictionary) -> String:
	return Say.pick(", сдались %d", ", surrendered %d") % int(x["caught"]) if int(x.get("caught", 0)) > 0 else ""

func _crew(x: Dictionary) -> String:
	var n: Array = x.get("crew", [0, 0])
	return Say.pick("; ещё в экипажах: погибло %d, ранено %d", "; also in the crews: dead %d, wounded %d") % [int(n[0]), int(n[1])] if int(n[0]) > 0 else ""

static func _convoy(x: Array) -> String:
	## x: [vehicles that came, vehicles left]. They belong to no army, so the map loses none of them.
	return Say.pick("колонна: подбито машин %d из %d", "the convoy: %d of %d vehicles knocked out") % [int(x[0]) - int(x[1]), int(x[0])]

func _whole(x: Dictionary) -> Array:
	return [int(x["came"]), int(x["dead"]), int(x["wounded"]), int(x["came"]) - int(x["dead"]) - int(x["wounded"]) - int(x.get("caught", 0)), _caught(x) + _burnt(x.get("machines", {})) + _crew(x)]

const ARMS := ["rifles", "mg", "at", "recon", "mortar", "tank", "ifv", "artillery"]

func _pick(box: Control, b: Dictionary, v: Dictionary) -> void:
	## The player says who goes: real men and machines out of those who are there. Whoever does not come back is missing from the army.
	var side := "attacker" if v["attack"] else "defender"
	var room: Dictionary = campaign.bridge.room(b, side)
	var have: Dictionary = room["have"]
	var most: Dictionary = room["most"]
	var State = campaign.bridge.State
	var who: Dictionary = b["order"]["force"]["player"].duplicate()
	var head := _text(box, "", 15, GOLD)
	var under := _text(box, "", 13, DIM)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	var show := {}
	var write := func():
		head.text = Say.pick("Кого послать. В бой идёт: людей %d%s", "Whom to send. To the battle: men %d%s") % [State.men_in(who), _cars(who)]
		under.text = Say.pick("Остальные ждут в резерве, их можно вызвать во время боя. На поле помещается до %d человек с каждой стороны, машина занимает место пяти; занято: %d.", "The rest wait in reserve and can be called up during the battle. The field has room for %d men on each side, a machine takes the room of five; taken: %d.") % [int(most["all"]), State.weight(who)]
		if Match.on and Match.fits(b["order"]):
			var first: Dictionary = Match.vanguard(who)
			under.text = Say.pick("Сразу на поле выйдет авангард: людей %d%s. Остальные ждут в резерве, их вызывают во время боя, как в обычном Skirmish.", "The vanguard takes the field at once: men %d%s. The rest wait in reserve and are called up during the battle, as in an ordinary Skirmish.") % [State.men_in(first), _cars(first)]
		for k in show:
			var per: int = int(State.SQUAD.get(k, 1))
			var there: int = int(have.get(k, 0)) * per if State.SQUAD.has(k) else int(v["have"][0][k])
			show[k].text = Say.pick("%d из %d", "%d of %d") % [mini(there, int(who.get(k, 0)) * per), there]
	var change := func(k: String, d: int):
		var wish := who.duplicate()
		wish[k] = maxi(0, int(wish.get(k, 0)) + d * int(State.PER_SQUAD.get(k, 1)))
		if State.men_in(wish) == 0:
			return        # somebody has to hold the ground
		if d > 0 and (State.men_in(wish) > int(most["men"]) or State.weight(wish) > int(most["all"])):
			return
		who.clear()
		who.merge(campaign.set_force(str(b["region"]), wish))
		write.call()
	for k in ARMS:
		if int(have.get(k, 0)) <= 0 or (room["on_foot"] and State.PER_SQUAD.has(k)):
			continue
		var cell := _h(grid, 4)
		var name := _text(cell, Say.up(Tx.t(k)), 13, PALE)
		name.custom_minimum_size.x = 92          # "Ametralladoras"
		name.clip_text = true
		name.tooltip_text = Tx.t(k)
		_button(cell, "−", change.bind(k, -1)).custom_minimum_size.x = 26
		show[k] = _text(cell, "", 13, PALE)
		show[k].custom_minimum_size.x = 82
		show[k].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_button(cell, "+", change.bind(k, 1)).custom_minimum_size.x = 26
	var send := func(wish):
		var gone: Dictionary = campaign.set_force(str(b["region"]), wish)
		who.clear()
		who.merge(gone)
		write.call()
	var both := _h(box, 8)
	_button(both, Say.pick("Послать всех, кто поместится", "Send everybody who fits"), func(): send.call(State.force(have, most, null, room["on_foot"])))
	_button(both, Say.pick("Как советует штаб", "As the staff advises"), func(): send.call(null))
	write.call()

func _side(row: Control, f: String, s: Dictionary, have: Dictionary, col: Color, sent := {}) -> void:
	var p := _panel(row, CARD, EDGE, 10)
	p.custom_minimum_size.x = 384
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := _v(p, 3)
	_text(v, _country(f), 18, col)
	if not s["generals"].is_empty():
		_general(v, s["generals"][0], f)
	else:
		_text(v, Say.pick("Командует начальник местной обороны", "The head of the local defence is in charge") if s.get("guard", false) else Say.pick("Командует командир бригады", "The brigade commander is in charge"), 13, DIM)
	_text(v, Say.pick("Войска %s. Людей здесь: %d", "The troops are %s. Men here: %d") % [Say.order(float(s["org"])), int(have["men"])], 13, PALE)
	var cars := []
	for k in ["tank", "ifv", "artillery"]:
		if int(have.get(k, 0)) > 0:
			cars.append("%s %d" % [Tx.t(k), int(have[k])])
	_text(v, Say.pick("Техника: %s", "Machines: %s") % (", ".join(cars) if not cars.is_empty() else Say.pick("нет", "none")), 13, PALE)
	if not sent.is_empty():
		_text(v, Say.pick("В бой пойдёт: людей %d%s", "They will send: men %d%s") % [campaign.bridge.State.men_in(sent), _cars(sent)], 13, col)
		if s.get("more", false):
			_text(v, Say.pick("По ходу боя к ним могут подойти резервы", "Reserves may join them during the battle"), 13, col)

func _general(box: Control, g: Dictionary, f: String) -> void:
	var row := _h(box, 10)
	Look.photo(row, _face(g, f), 104.0, -2.0)
	var v := _v(row, 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(v, _gname(g), 15, PALE)
	_text(v, Say.up(Say.general(g)) + (Say.pick(". Побед: %d", ". Victories: %d") % int(g["wins"]) if int(g["wins"]) > 0 else ""), 13, DIM)

func open_result(d: Dictionary) -> void:
	var sd = campaign.sim.showdown
	var g: Dictionary = sd.GRADES[d["grade"]]
	var col: Color = GOLD if d["grade"] in ["heroic", "decisive"] else (GOOD if g["good"] else BAD)
	var box := _card()
	_text(box, Tx.t(g["name"]), 30, col, true)
	_text(box, "%s · %s" % [_name(d["region"]), _country(d["enemy"])], 16, PALE, true)
	_text(box, Tx.t(g["text"]), 15, DIM, true)
	_bar(box, Tx.t("Our losses"), d["own_loss"], Say.losses(float(d["own_loss"])), BAD)
	_bar(box, Tx.t("Enemy losses"), d["enemy_loss"], Say.losses(float(d["enemy_loss"])), GOOD)
	var men: Array = d.get("men", [{}, {}])
	for i in 2:
		if men[i].is_empty():
			continue
		var x: Dictionary = men[i]
		_text(box, Say.pick("Наши", "Ours") if i == 0 else Say.pick("Враг", "The enemy"), 15, GOLD)
		_text(box, "·  " + Say.pick("вошло %d, погибло %d, ранено %d, вернулось %d%s", "went in %d, dead %d, wounded %d, came back %d%s") % _whole(x), 14, PALE)
	if d.has("convoy"):
		_text(box, "·  " + _convoy(d["convoy"]), 14, PALE)
	if d.has("bill"):
		_bill(box, d["bill"], men[0])
	_text(box, Say.pick("Перед боем в штабе говорили: %s", "Before the battle the staff said: %s") % Say.odds(float(d["odds"])), 13, DIM)
	if not d["news"].is_empty():
		_text(box, Tx.t("What it changed on the map"), 15, GOLD)
		for x in d["news"]:
			_text(box, "·  " + str(x), 14, PALE)
	_wide(_foot, Tx.t("Back to the map"), _close).alignment = HORIZONTAL_ALIGNMENT_CENTER

# ------------------------------------------------------------------ the aim of the campaign and its end

const AIMS := {
	"liberate": ["Take back all your land", "Part of the country is occupied. Free every key town of your homeland and the war is won. Enemy land you hold at the end is exchanged for your own, town for town."],
	"conquer": ["Keep your own and take more", "Hold your whole homeland and take more of the enemy's key towns."],
	"stand": ["Defend the country", "Russia sends wave after wave of infantry at the Ukrainian lines and does not count its dead. The main ally has stopped its aid. Hold Kyiv, wear the enemy down and take back the occupied land. The harder the blows at the front, the weaker the hand that began this war."],
	"europe": ["Stop the invasion of Europe", "Your country leads the common staff of the Alliance. A rising threatens at home, and Russia is preparing to attack its neighbours. Protect your country, help the allies hold and break the invasion."],
	"endure": ["Come through the crisis", "Your country is at peace, but Europe is burning. Do not lose a single region of your homeland before the end."]}
const VERDICTS := {
	"victory": ["Victory", "The main aim of the war has been achieved. The fighting is over."],
	"stood": ["The country stood", "The country has kept its independence, its government and its army. Not all the occupied territory has been liberated; recovering it remains a task for the years ahead."],
	"hollow": ["The front held", "The army held the front, but the government lost control of the country. The ministries have stopped working, and the railways are at a standstill."],
	"peace": ["An armistice", "The fighting has stopped. The country has kept its territory but not achieved its war aims."],
	"lost": ["A bitter peace", "The fighting has stopped. The country has lost part of its territory."],
	"defeat": ["Defeat", "The country has been defeated, and its government no longer functions. The victors will set the terms of peace."]}

const NO_GOVERNMENT := "The government has fallen for the third time, and nobody could form a new one. The army still holds the front, but there is no one left to lead the war."      # a defeat at home while the front holds
const EUROPE := {      # the ends of the campaign of the common staff (gc_europe)
	"victory": ["The invasion is broken", "Russia has withdrawn its troops from the countries of the Alliance. The allies have voted to keep the common staff, and it will go on working in peacetime."],
	"stood": ["Europe stood", "Most of the Alliance is free, and the fighting along the borders has died down. Peace has not been signed, so the troops are staying in their positions."],
	"alone": ["Our country survived", "The enemy has not broken us, but many of the allies have lost their land. The common staff goes on working, though many of its officers cannot return home."],
	"torn": ["The country is torn apart", "Most of the country is held by the rebels. They have named their own ministers and thanked Moscow for its help."],
	"fallen": ["The country has fallen", "The government has left the capital. The allies have moved the common staff to another city."]}

func open_story(entries: Array) -> void:
	## How it came to this, before the first turn.
	var box := _card()
	_plate.custom_minimum_size.x = 760
	_text(box, Tx.t("Europe, July 2027"), 28, GOLD, true)
	_text(box, Tx.t("The road to war"), 15, DIM, true)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(720, clampf(size.y - 330.0, 300.0, 720.0))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(sc)
	var list := _v(sc, 4)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for e in entries:
		var ym: PackedStringArray = str(e.get("month", "")).split("-")
		var when := Lang.date({"month": int(ym[1]), "year": int(ym[0])}) if ym.size() == 2 else str(e.get("month", ""))
		_text(list, "%s · %s" % [Say.up(when), str(e.get("title", ""))], 15, GOLD)
		_text(list, str(e.get("text", "")), 14, PALE)
	_wide(_foot, Tx.t("Next: the aim of the campaign"), _close, GOLD).alignment = HORIZONTAL_ALIGNMENT_CENTER

func open_aim() -> void:
	var o = campaign.sim.outcome
	var a: Dictionary = o.aim(player)
	var box := _card()
	if str(a["kind"]) == "power":
		_reign(box)
		return
	_text(box, _country(player), 16, PALE, true)
	_text(box, Tx.t(AIMS[aim_key(a)][0]), 28, GOLD, true)
	var war: bool = not campaign.world.enemies_of(player).is_empty()
	_text(box, Tx.t(AIMS[aim_key(a)][1]) if not (war and aim_key(a) == "endure") else Say.pick("В стране уже идут бои, и вся Европа вокруг в огне. До конца кампании нельзя потерять ни одного региона, который принадлежит вам сейчас.", "There is fighting in the country already, and Europe around it is burning. Do not lose a single region you hold today before the end."), 15, PALE, true)
	_bar(box, Say.pick("Ключевые города", "Key towns"), float(o.have(player)) / maxf(1.0, float(a["need"])), Say.pick("у нас %d из %d", "ours %d of %d") % [o.have(player), int(a["need"])], GOLD)
	_hold(box, a)
	if int(a.get("hold", 0)) == 0:
		_text(box, Tx.one(Tx.t("The campaign ends in %d weeks, in %s. If the war ends earlier, the land you hold decides.") % [o.weeks_left(player), _deadline()]), 14, DIM, true)
	var row := _h(box, 14)
	var ph := Look.photo(row, _advisor(), 128.0, -2.0)
	ph.clip = true
	var says := _v(row, 5)
	says.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(says, Say.pick("Доклад начальника штаба", "The chief of staff's report"), 15, GOLD)
	for x in [Say.pick("«Сейчас мы ни с кем не воюем. Это время нужно потратить на заводы, дороги и обучение войск: когда начнётся война, готовиться будет поздно.", "“We are at war with nobody now. This time must go into factories, roads and the training of the troops: once a war begins, it will be too late to prepare.") if not war else Say.pick("«Подготовка наступления занимает несколько недель. Если начнём сегодня, сможем атаковать примерно через месяц. Наши планы нужно скрыть от противника.", "“An offensive takes several weeks to prepare. If we begin today, we can attack in about a month. Our plans must be concealed from the enemy."),
			Say.pick("Без припасов техника не поедет, а артиллерии нечем будет стрелять. Перед атакой нужно проверить склады и дороги.", "Without supplies the vehicles will not move and the artillery will have nothing to fire. The depots and roads must be checked before an attack."),
			Say.pick("Местные командиры способны удержать фронт, но решительную победу принесут только бои под вашим командованием. Потери восполняются медленно, поэтому берегите людей и технику».", "The local commanders can hold the front, but only battles under your command will bring a decisive victory. Losses are replaced slowly, so spare the men and the equipment.”")]:
		_text(says, x, 14, PALE)
	_wide(_foot, Tx.t("To the map"), _close, GOLD).alignment = HORIZONTAL_ALIGNMENT_CENTER

func _reign(box: Control) -> void:
	## The first card of the game of its own: who rules, how large the country is, what to begin with.
	var p = campaign.sim.power
	var l: Dictionary = campaign.world.factions[player]["leader"]
	_text(box, _country(player), 28, GOLD, true)
	var row := _h(box, 14)
	Look.photo(row, texture.call(campaign.photo_path(Faces.leader(l, player))) if texture.is_valid() else null, 140.0, -2.0).clip = true
	var v := _v(row, 5)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text(v, "%s, %s" % [_gname(l), p.mind_name(p.mind(player)).to_lower()], 18, GOLD)
	_text(v, p.mind_text(p.mind(player)), 14, PALE)
	_text(v, Say.pick("Старых союзов больше нет, у каждой страны новый лидер. Россия и Украина воюют, остальные пока живут в мире. Расширять страну можно войной, союзами, деньгами и договорами.",
		"The old alliances are gone, and every country has a new leader. Russia and Ukraine are at war, the others live in peace for now. A country can grow by war, unions, money and treaties."), 14, PALE)
	_bar(box, Say.pick("Доля экономики", "Share of the economy"), p.share(player) / p.goal(), Say.pick("%.1f%% из %d%%", "%.1f%% of %d%%") % [100.0 * p.share(player), roundi(100.0 * p.goal())], GOLD)
	for x in [Say.pick("«Страна»: казна, налоги, государственный строй, энергия.", "THE COUNTRY: the treasury, taxes, system of government, energy."),
			Say.pick("«Стройка»: заводы, администрации, электростанции и военные базы в каждой области. Новые войска можно набирать там, где есть база.", "CONSTRUCTION: factories, administrations, power stations and military bases in every region. New troops can be raised where there is a base."),
			Say.pick("«Другие страны»: договоры, союзы, покупка земель, война и мир. Ответ виден до того, как вы отправите предложение.", "OTHER COUNTRIES: treaties, unions, buying land, war and peace. You see the answer before you send the offer.")]:
		_text(box, x, 14, PALE)
	_wide(_foot, Tx.t("To the map"), _close, GOLD).alignment = HORIZONTAL_ALIGNMENT_CENTER

static func aim_key(a: Dictionary) -> String:
	return "stand" if int(a.get("hold", 0)) > 0 else str(a["kind"])

func _hold(box: Control, a: Dictionary, explain := true) -> void:
	## The second half of the aim, for countries with a campaign book: a country that holds together.
	if int(a.get("hold", 0)) == 0:
		return
	var s := float(campaign.world.factions[player]["stability"])
	_bar(box, Say.pick("Страна", "The country"), s / 100.0, Say.steady(s), GOOD if campaign.sim.outcome.stable(player) else BAD)
	if explain:
		_text(box, Say.pick("Кампания продолжится, даже если правительство сменится. Поражение наступит, если падёт Киев или страна больше не сможет обороняться.", "The campaign goes on even if the government changes. Defeat comes if Kyiv falls or the country can no longer defend itself."), 14, BLUE, true)

func _advisor() -> Texture2D:
	return texture.call(campaign.photo_path(Faces.advisor(player))) if texture.is_valid() else null

func _deadline() -> String:
	return Lang.date(campaign.world.date_at(int(campaign.world.turn) + campaign.sim.outcome.weeks_left(player)))

func open_verdict(d: Dictionary, again: Callable) -> void:
	var a: Dictionary = campaign.sim.outcome.aim(player)
	var v: String = d["verdict"]
	var box := _card()
	var eu: String = str(campaign.sim.europe.of().get("ending", "")) if campaign.sim.europe.me() == player else ""
	_text(box, _country(player), 16, PALE, true)
	_text(box, Tx.t(EUROPE[eu][0] if eu != "" else VERDICTS[v][0]), 34, {"victory": GOLD, "stood": GOOD, "peace": BLUE, "hollow": BLUE}.get(v, BAD), true)
	var tale: String = campaign.sim.giant.epilogue() if player == campaign.sim.giant.hero() else (campaign.sim.europe.epilogue() if eu != "" else "")
	if tale != "":
		_text(box, tale, 15, PALE, true)
	var reign: bool = campaign.sim.power.on()
	if reign:
		_text(box, Say.pick("Ваша страна стала сильнейшей на карте. Можно закончить на этом или играть дальше.", "Your country has become the strongest on the map. You can stop here or play on.") if v == "victory"
			else Say.pick("Вся страна потеряна.", "The whole country is lost."), 15, PALE, true)
	elif tale == "" or v in ["hollow", "lost"]:
		var at_home: bool = v == "defeat" and campaign.sim.outcome.fell_at_home(player)
		_text(box, Tx.t(EUROPE[eu][1] if eu != "" else (NO_GOVERNMENT if at_home else VERDICTS[v][1])), 15, PALE, true)
	if reign:
		_bar(box, Say.pick("Доля экономики", "Share of the economy"), campaign.sim.power.share(player) / campaign.sim.power.goal(), Say.pick("%.1f%% из %d%%", "%.1f%% of %d%%") % [100.0 * campaign.sim.power.share(player), roundi(100.0 * campaign.sim.power.goal())], GOLD)
	else:
		_bar(box, Say.pick("Ключевые города", "Key towns"), float(d["have"]) / maxf(1.0, float(a["need"])), Tx.t("%d of %d, %d at the start") % [int(d["have"]), int(a["need"]), int(a["start"])], GOLD)
	_hold(box, a, false)
	if int(d.get("traded", 0)) > 0:
		_text(box, Tx.t("Exchanged for enemy land you held: %d more") % int(d["traded"]), 14, GOOD)
	var n := 0
	var won := 0
	for g in a["fights"]:
		n += int(a["fights"][g])
		if bool(campaign.sim.showdown.GRADES.get(g, {}).get("good", false)):
			won += int(a["fights"][g])
	_text(box, Say.pick("Боёв под вашим командованием: %d, выиграно: %d", "Battles under your command: %d, won: %d") % [n, won], 15, GOOD if won * 2 >= n else PALE)
	for s in [["ours", "Our losses in the war: %s", BAD], ["theirs", "Enemy losses in the war: %s", GOOD]]:
		var parts := [Tx.t("%.0f infantry") % float(d[s[0]].get("infantry", 0.0))]
		for k in ["tank", "ifv", "artillery"]:
			if float(d[s[0]].get(k, 0.0)) >= 1.0:
				parts.append("%s %d" % [Tx.t(k), int(d[s[0]][k])])
		_text(box, Tx.t(s[1]) % ", ".join(parts), 14, s[2])
	_wide(_foot, Tx.t("Play on from here"), _close).alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wide(_foot, Tx.t("New campaign"), func():
		_close()
		again.call_deferred(), GOLD).alignment = HORIZONTAL_ALIGNMENT_CENTER
