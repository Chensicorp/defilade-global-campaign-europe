extends "res://tests/gc_test.gd"
## Nothing English in a Russian battle and nothing Russian in an English one, except names of places.

const Mission := preload("res://core/gc_mission.gd")
const Words := preload("res://core/gc_text_field.gd")
const Names := preload("res://core/gc_names.gd")
const Tx := preload("res://core/gc_text.gd")

func _spoken(m: Dictionary) -> Array:
	var out := []
	for t in m["triggers"]:
		for x in t["then"]:
			if x.has("radio"):
				out.append(x["radio"])
	for x in m.get("briefing", []):
		if x.has("note"):
			out.append(x["note"])
	return out

func _orders() -> Array:
	var out := []
	for type in ["take", "hold", "delay"]:
		for plan in ["breakthrough", "fires", "infiltration", "waves", ""]:
			for side in 4:
				for on in [true, false]:
					for sky in ["clear", "mud"]:
						out.append({"name": "x", "type": type, "side": side, "player": ["rifles", "rifles", "tanks", "ifv", "mortar", "mortar", "rifles", "mg"], "enemy": ["rifles", "rifles", "mg", "mortar", "tanks", "rifles"],
							"defenders": ["rifles", "mg", "mortar", "rifles"], "attackers": [["rifles", "rifles", "mortar"], ["tanks", "rifles", "artillery"]],
							"field": {"plan": plan, "dug": 2, "surprise": on, "barrage": on, "reserve": on, "their_guns": on, "heavy": on, "recon": 0.9 if on == (side < 2) else 0.0, "weather": sky}})
	for side in 4:
		out.append({"name": "r", "type": "raid", "side": side, "player": ["rifles"], "enemy": ["rifles"], "cover": ["mortar"], "late": ["rifles"]})
	out.append({"name": "a", "type": "ambush", "player": ["rifles"], "enemy": ["apc", "rifles"]})
	return out

func test_a_battle_speaks_one_language() -> void:
	var was: String = Tx.lang
	var latin := RegEx.create_from_string("[A-Za-z]")
	var cyrillic := RegEx.create_from_string("[А-Яа-яЁё]")
	var russian := RegEx.create_from_string("[ЫыЭэЁёЪъ]|(?<!\\p{L})(и|что|из|или|если|нет|бы)(?![\\p{L}-])")
	var english := RegEx.create_from_string("(?i)\\b(the|and|with|from|they|of|enemy|is|are)\\b(?![áéíóúñ])")
	var seen := {}
	for o in _orders():
		Tx.lang = "ru"
		var m: Dictionary = Mission.from_order(o.duplicate(true))
		for s in _spoken(m):
			seen[s] = true
			if latin.search(s) != null:
				check(false, "English in a Russian battle: %s" % s)
		for t in Words.tasks(m):
			if t["text"] == "" or latin.search(t["text"]) != null:
				check(false, "task without Russian words: %s" % [t])
		Tx.lang = "en"
		for s in _spoken(Mission.from_order(o.duplicate(true))):
			if cyrillic.search(s) != null:
				check(false, "Russian in an English battle: %s" % s)
		Tx.lang = "es"
		Tx.unknown = {}
		var es: Dictionary = Mission.from_order(o.duplicate(true))
		for s in _spoken(es):
			if cyrillic.search(s) != null or english.search(s) != null:
				check(false, "another language in a Spanish battle: %s" % s)
		for t in Words.tasks(es):
			if t["text"] == "" or english.search(t["text"]) != null:
				check(false, "task without Spanish words: %s" % [t])
		check(Tx.unknown.is_empty(), "no Spanish: %s" % [Tx.unknown.keys()])
		Tx.unknown = null
		Tx.lang = "uk"
		Tx.unknown = {}
		var uk: Dictionary = Mission.from_order(o.duplicate(true))
		for s in _spoken(uk) + Words.tasks(uk).map(func(t): return t["text"]):
			if s == "" or latin.search(s) != null or russian.search(s) != null:
				check(false, "another language in a Ukrainian battle: %s" % s)
		check(Tx.unknown.is_empty(), "no Ukrainian: %s" % [Tx.unknown.keys()])
		Tx.unknown = null
	eq(Words.say("Counterattack! They come from the south.").contains("з півдня"), true, "the side of the world in its form")
	Tx.lang = "ru"
	check(seen.size() >= 25, "most of the texts were tried: %d" % seen.size())
	eq(Words.say("Counterattack! They come from the south."), "Контратака! Они идут с юга.")
	eq(Words.say("Drones have mapped it: 7 squads, 2 trench lines."), "Данные с дронов: отрядов 7, линий окопов 2.")
	Tx.lang = was

func test_names_belong_to_the_country() -> void:
	var was: String = Tx.lang
	Tx.lang = "ru"
	eq(Names.of("RUS", 5), Names.of("RUS", 5), "a man keeps his name")
	var many := {}
	for i in 100:
		many[" ".join(Names.of("RUS", i))] = true
	check(many.size() > 80, "hardly two men have one name: %d" % many.size())
	for p in Names.NAMES:
		for list in Names.NAMES[p]:
			for pair in list.split(" "):
				check(pair.count("/") == 1 and RegEx.create_from_string("^[А-Яа-яЁё]+/[A-Za-z]+$").search(pair) != null, "%s: %s" % [p, pair])
	for f in Names.PEOPLE:
		check(Names.NAMES.has(Names.PEOPLE[f]), f)
	for p in Names.NAMES:
		for i in 2:
			eq(Names.Uk.UK[p][i].split(" ").size(), Names.NAMES[p][i].split(" ").size(), "Ukrainian names, " + p)
	for f in Names.OFFICERS:
		eq(Names.Uk.OFFICERS[f].split("|").size(), Names.surnames(f).size(), "Ukrainian surnames, " + f)
	for x in preload("res://core/gc_nation.gd").FICTIONAL.keys() + Names.surnames("POL").keys() + Names.surnames("NLD").keys():
		check(Names.ukrainian(x) != "", "an invented general without a Ukrainian name: " + x)
	eq(Names.ukrainian("De Vries"), "Де Вріс")
	Tx.lang = "uk"
	check(RegEx.create_from_string("^[А-ЯІЇЄҐ’]+$").search(Names.of("UKR", 9)[1]) != null)
	Tx.lang = "en"
	check(RegEx.create_from_string("^[A-Z]+$").search(Names.of("UKR", 9)[1]) != null)
	Tx.lang = was
