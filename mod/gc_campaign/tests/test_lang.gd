extends "res://tests/gc_test.gd"
## The English and the Spanish of the data files (core/gc_lang.gd): nothing is left untranslated, nothing is broken on the way, the language switches at once.

const Campaign := preload("res://core/gc_campaign.gd")
const Lang := preload("res://core/gc_lang.gd")
const Tx := preload("res://core/gc_text.gd")
const DATA := "res://data/world2026/"
## Every file whose Russian the player reads -> the keys that are not for the player or have their English next to them.
const FILES := {"campaign_ukr.json": [], "politics.json": [], "staff_stories.json": [], "staff_events.json": [],
	"general_staff.json": ["name_ru", "post_ru", "spare", "honest"],
	"crisis2027/events.json": [], "crisis2027/main_ally.json": [], "crisis2027/movements.json": [], "crisis2027/operations.json": [],
	"crisis2027/prologue.json": [], "crisis2027/start.json": [], "crisis2027/radiant_rus.json": [], "crisis2027/radiant.json": [],
	"crisis2027/images/credits.json": ["title", "author", "source"], "photos/credits.json": ["title", "author", "source"]}
const OTHERS := ["en", "es"]          # every language that has dictionaries
const NOTES := ["note", "_note", "theme"]
const NOT_READ := ["crisis2027/facts.json", "crisis2027/radiant_words_rus.json", "crisis2027/radiant_words.json"]   # sources of the authors; names with both languages inside

var _cyr := RegEx.create_from_string("[А-Яа-яЁёІіЇїЄє]")
var _slots := RegEx.create_from_string("\\{[a-z.]+\\}|%(\\+?d|s|%)")

func _texts(x, skip: Array, out: Dictionary, key := "") -> void:
	if x is String:
		if _cyr.search(x) != null:
			out[x] = key
	elif x is Array:
		for y in x:
			_texts(y, skip, out, key)
	elif x is Dictionary:
		for k in x:
			if not (k in skip or k in NOTES):
				_texts(x[k], skip, out, k)

func _json(path: String):
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _dictionaries(lang := "en") -> Dictionary:
	## {file: {Russian: translation}}. The Spanish of the names goes by the English name and is looked at apart.
	var out := {}
	for f in DirAccess.get_files_at(DATA + "lang/" + lang):
		if f.ends_with(".json") and f != "names.json":
			out[f] = _json(DATA + "lang/%s/%s" % [lang, f])
	return out

func test_no_text_is_left_in_russian() -> void:
	for lang in OTHERS:
		var words := {}
		for d in _dictionaries(lang).values():
			words.merge(d)
		check(words.size() > 6000, "the dictionaries are here: %d" % words.size())
		for f in FILES:
			var found := {}
			_texts(_json(DATA + f), FILES[f], found)
			check(not found.is_empty(), f + " is read")
			var missing := found.keys().filter(func(s): return not words.has(s))
			check(missing.is_empty(), "%s: %d texts without a translation (%s), the first one (%s): %s" % [f, missing.size(), lang, found.get(missing[0]) if not missing.is_empty() else "", str(missing[0]).left(90) if not missing.is_empty() else ""])
	for f in DirAccess.get_files_at(DATA + "crisis2027"):
		check(not f.ends_with(".json") or FILES.has("crisis2027/" + f) or ("crisis2027/" + f) in NOT_READ, "a new file has to be translated too: " + f)

func test_the_spanish_has_every_file_of_the_english() -> void:
	var en := _dictionaries("en")
	var es := _dictionaries("es")
	for f in en:
		check(es.has(f), "no Spanish file: " + f)
		var missing: Array = en[f].keys().filter(func(ru): return not es.get(f, {}).has(ru))
		check(missing.is_empty(), "%s: %d texts have English and no Spanish: %s" % [f, missing.size(), str(missing).left(120)])
	# what may happen to an operation has both languages in the file itself
	var pairs := []
	_pairs(_json(DATA + "operation_incidents.json"), pairs)
	check(pairs.size() > 100, "incidents: %d" % pairs.size())
	for p in pairs:
		check(es["operation_incidents.json"].has(p["ru"]), "an incident without Spanish: " + str(p["ru"]).left(80))

func _pairs(x, out: Array) -> void:
	if x is Dictionary and x.get("ru") is String and x.has("en"):
		out.append(x)
	elif x is Dictionary or x is Array:
		for y in (x.values() if x is Dictionary else x):
			_pairs(y, out)

func test_the_code_speaks_spanish() -> void:
	## Every phrase the code picks by its Russian and English, and every label of the dictionaries.
	const Es := preload("res://core/gc_text_es.gd")
	for lists in [[Tx, "RU"], [Tx.War, "RU"], [Tx.Supply, "RU"], [Tx.Politics, "RU"], [Tx.Home, "RU"], [Tx.Staff, "RU"]]:
		for en in lists[0].get_script_constant_map()[lists[1]]:
			if RegEx.create_from_string("[A-Za-z]{2}").search(en) != null:
				check(Es.ES.has(en), "a label without Spanish: " + en)
	var said := RegEx.create_from_string("\\bpick\\(\"((?:[^\"\\\\]|\\\\.)*)\",\\s*\"((?:[^\"\\\\]|\\\\.)*)\"\\)")
	var n := 0
	for dir in ["res://core/", "res://ui/"]:
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".gd"):
				for m in said.search_all(FileAccess.get_file_as_string(dir + f)):
					n += 1
					var en := m.get_string(2).c_unescape()
					if RegEx.create_from_string("[A-Za-z]{2}").search(en) != null:
						check(Es.ES.has(en), "%s: a phrase without Spanish: %s" % [f, en.left(100)])
	check(n > 500, "phrases of the code: %d" % n)
	for en in Es.ES:
		var es: String = Es.ES[en]
		check(_cyr.search(es) == null and es.strip_edges() != "", "Spanish of the code: " + en.left(80))
		check(es.count("%s") == en.count("%s") and es.count("%d") == en.count("%d") and es.count("%+d") == en.count("%+d"), "gaps: " + en.left(80))
		var a := _slots.search_all(en).map(func(m): return m.get_string()).filter(func(s): return s.begins_with("%"))
		eq(_slots.search_all(es).map(func(m): return m.get_string()).filter(func(s): return s.begins_with("%")), a, "the gaps are filled in this order: " + en.left(80))

func test_names_have_their_spanish() -> void:
	var names: Dictionary = _json(DATA + "lang/es/names.json")
	var w: Dictionary = _json(DATA + "world2026.json")
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "UKR")
	check(w.size() > 0 and names.size() > 700, "names: %d" % names.size())
	for id in c.world.regions:
		var en := str(c.world.regions[id].get("name_en", c.world.regions[id]["name"]))
		check(names.has(en) or RegEx.create_from_string("[A-Za-z]").search(en) == null, "a district without a Spanish name: " + en)
	for n in names:
		check(_cyr.search(names[n]) == null and str(names[n]).strip_edges() != "", "the Spanish of " + n)

func test_the_translation_is_whole() -> void:
	for lang in OTHERS:
		_whole(lang)

func _whole(lang: String) -> void:
	var ally := RegEx.create_from_string("(?i)\\bam[eé]rica|\\bunited states\\b|\\bestados unidos\\b|\\bee\\. ?uu|\\bestadounidense|\\bwashington\\b|\\bpent[aá]gono?n?\\b|\\bwhite house\\b|\\bcasa blanca\\b")
	var english := RegEx.create_from_string("(?<![\\w{.áéíóúñ])(the|and|with|from|was|were|have|you|your|their)(?![\\wáéíóúñ])")
	var all_ := _dictionaries(lang)
	for f in all_:
		for ru in all_[f]:
			var en = all_[f][ru]
			var where := "%s %s: %s" % [lang, f, str(ru).left(60)]
			if not (en is String) or en.strip_edges() == "":
				check(false, where + ": empty")
				continue
			check(_cyr.search(en) == null, where + ": Russian letters in the translation")
			check(lang == "en" or f == "sources.json" or english.search(en) == null, where + ": English words in the text")
			if lang == "es":
				check(en.count("¿") == en.count("?") and en.count("¡") == en.count("!") and en.count("«") == en.count("»"), where + ": signs come in pairs")
			check(ally.search(en) == null, where + ": the main ally is never named")
			eq(en.count("\n\n"), str(ru).count("\n\n"), where + ": paragraphs")
			var a := _slots.search_all(ru).map(func(m): return m.get_string())
			var b := _slots.search_all(en).map(func(m): return m.get_string())
			if f.begins_with("radiant"):       # places and people in their forms: English has none, so only the names have to agree
				a = a.map(func(s): return s.get_slice(".", 0).trim_suffix("}"))
				b = b.map(func(s): return s.get_slice(".", 0).trim_suffix("}"))
				for s in b:                 # the town may stand for its district, and the other way round
					check(s in a or s in ["{city", "{raion"], where + ": " + s)
				continue
			for s in a + b:
				check(s in a and s in b, where + ": " + s)

func test_a_page_switches_with_the_interface() -> void:
	var was: String = Tx.lang
	for lang in OTHERS:
		_pages(lang)
	Tx.lang = was

func _pages(lang: String) -> void:
	Tx.lang = lang
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "RUS")
	var st = c.sim.staff
	st.choose("hydra")
	var pages := 0
	for id in st.stories.book:
		var b: Dictionary = st.stories.book[id]
		for at in b["nodes"]:
			st.stories.tales()[id] = {"node": at, "due": 0, "at": 0, "past": "", "town": c.world.regions.keys()[0], "place": c.world.regions.keys()[1], "done": false, "end": ""}
			for o in b["nodes"][at]["options"]:
				if o.has("past"):
					st.stories.tales()[id]["past"] = o["past"]
			Tx.lang = lang
			c.world.apply_lang(lang)
			var en: Dictionary = st.stories.card("@%s/%s" % [id, at])
			Tx.lang = "ru"
			c.world.apply_lang("ru")
			var ru: Dictionary = st.stories.card("@%s/%s" % [id, at])
			var seen := [en["title"], en["text"]]
			for o in en["options"]:
				seen.append_array([o["text"], o.get("say", ""), o.get("after", ""), o.get("risk", {}).get("text", "")])
			for s in seen:
				check(_cyr.search(s) == null and not ("{" in s), "%s/%s in %s: %s" % [id, at, lang, str(s).left(80)])
			check(_cyr.search(ru["title"] + ru["text"]) != null, "%s/%s in Russian" % [id, at])
			eq(en["options"].size(), ru["options"].size(), "the same answers")
			pages += 1
	check(pages > 400, "pages: %d" % pages)
	st.s()["tales"] = {}
	for x in st.book["cards"]:
		Tx.lang = lang
		var found := {}
		_texts(st.card(x["id"]), [], found)
		check(found.is_empty(), "card %s in %s: %s" % [x["id"], lang, str(found.keys()).left(120)])
	for p in st.book["people"]:
		if st.original(p["id"]):
			check(st.about(p["id"]) != "" and _cyr.search(st.about(p["id"])) == null, "the file of " + p["id"])

func test_the_save_keeps_the_text_of_the_file() -> void:
	var was: String = Tx.lang
	Tx.lang = "en"
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "RUS")
	var st = c.sim.staff
	st.choose("hydra")
	var told := false
	for id in st.stories.book:
		var b: Dictionary = st.stories.book[id]
		var t := {"node": b["first"], "due": 0, "at": 0, "past": "", "town": "", "done": false, "end": ""}
		st.stories.tales()[id] = t
		for at in b["nodes"]:
			for o in st.stories.card("@%s/%s" % [id, at])["options"]:
				if t["done"] and str(t["end"]) != "":
					told = true
					break
				st.stories.answered("@%s/%s" % [id, at], o, false)
				eq(t["past"], str(b["nodes"][at]["options"][int(o["at"])].get("past", "")), id + ": what is remembered")
	check(told, "a story has ended")
	for s in st.stories.ends():
		check(_cyr.search(s) == null, "the epilogue in English: " + s.left(80))
	Tx.lang = "ru"
	for s in st.stories.ends():
		check(_cyr.search(s) != null, "the epilogue in Russian: " + s.left(80))
	Tx.lang = was

func test_movements_and_events_have_two_names() -> void:
	var was: String = Tx.lang
	Tx.lang = "en"
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "UKR")
	var ev = c.sim.events
	for id in ev.movements:
		ev.ensure_movement(id)
	ev.ensure_movement("nobody_knows_them")
	eq(c.world._fname("nobody_knows_them"), "Rebels")
	for lang in ["en", "ru", "es", "en"]:
		Tx.lang = lang
		c.world.apply_lang(lang)
		for f in c.world.factions:
			if str(c.world.factions[f].get("movement", "")) != "":
				eq(_cyr.search(c.world._fname(f)) == null, lang != "ru", "%s in %s: %s" % [f, lang, c.world._fname(f)])
	# a save of the days when a movement knew only its Russian name
	for f in c.world.factions:
		if str(c.world.factions[f].get("movement", "")) != "":
			c.world.factions[f]["name"] = c.world.factions[f]["name_ru"]
			c.world.factions[f]["name_en"] = c.world.factions[f]["name_ru"]
	c.localise()
	for f in c.world.factions:
		check(_cyr.search(c.world._fname(f)) == null, "an old save: " + c.world._fname(f))
	for lang in OTHERS:
		Tx.lang = lang
		for e in ev.intro():
			check(_cyr.search(e["title"] + e["text"]) == null, "the story so far: " + e["title"])
		for id in ev.events:
			var e: Dictionary = Lang.all(ev.events[id])
			var found := {}
			_texts(e, [], found)
			check(found.is_empty(), "event %s: %s" % [id, str(found.keys()).left(120)])
	Tx.lang = was

func test_a_new_player_starts_in_english() -> void:
	var was: String = Tx.lang
	var cfg: String = Tx.cfg
	Tx.cfg = "user://test_lang.cfg"
	DirAccess.remove_absolute(Tx.cfg)
	Tx.start_lang()
	eq(Tx.lang, "en", "nothing chosen yet")
	Tx.keep("started", true)
	Tx.start_lang()
	eq(Tx.lang, "en", "other settings are not a choice of language")
	for l in ["ru", "es", "en"]:
		Tx.keep("lang", l)
		Tx.start_lang()
		eq(Tx.lang, l, "the choice is kept")
	Tx.keep("lang", "xx")
	Tx.start_lang()
	eq(Tx.lang, "en", "a language this version does not have")
	var round := []
	for i in 3:
		Tx.lang = Tx.next_lang()
		round.append(Tx.lang)
	eq(round, ["es", "ru", "en"], "the button goes round")
	DirAccess.remove_absolute(Tx.cfg)
	Tx.cfg = cfg
	Tx.lang = was

func test_the_credits_are_in_english() -> void:
	## Only the authors of the photographs keep their names, and the addresses of the files.
	for lang in OTHERS:
		var words := _dictionaries(lang)
		for s in _json(DATA + "world2026.json")["sources"].values():
			check(_cyr.search(s["title"]) == null or words["sources.json"].has(s["title"]), "a source without a translation: " + s["title"])
	for p in _json(DATA + "photos/credits.json")["photos"]:
		for k in ["author", "license", "source", "changes"]:
			check(str(p.get(k, "")) != "", "%s: %s" % [p["file"], k])

# ------------------------------------------------------------------ the news written before the language was changed

const Retell := preload("res://core/gc_retell.gd")
const Say := preload("res://ui/gc_say.gd")

func test_old_news_is_told_in_the_new_language() -> void:
	## The same campaign in either language: what the log says in one is told in the other, and back.
	var told := {}
	for pair in [["en", "ru"], ["ru", "en"], ["es", "en"], ["en", "es"], ["ru", "es"], ["es", "ru"]]:
		var from: String = pair[0]
		var to: String = pair[1]
		Tx.lang = from
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", 7, "UKR")
		c.world.apply_lang(from)
		for i in 6:
			c.step([])
			c.auto_resolve_pending()
		var lines: Array = c.world.log.filter(func(e): return e["kind"] != "recruit").map(func(e): return str(e["text"]))
		var before := JSON.stringify(c.world.log)
		Tx.lang = to
		c.world.apply_lang(to)
		var left := []
		var at := Time.get_ticks_msec()
		for s in lines:
			var x: String = Retell.say(s, c.world)
			if (_cyr.search(x) != null) != (to == "ru") or (from != "ru" and to != "ru" and x == s and Retell._tongue(s) == from):
				left.append(s)
		told[from] = float(left.size()) / lines.size()
		print("     %s -> %s: %d of %d lines keep their language, %d ms" % [from, to, left.size(), lines.size(), Time.get_ticks_msec() - at])
		for s in left.slice(0, 25):
			print("       " + s.left(170))
		check(told[from] < 0.1, "%s news in %s: %d of %d lines were not understood" % [from, to, left.size(), lines.size()])
		eq(JSON.stringify(c.world.log), before, "the log itself is not touched:")
	Tx.lang = "en"

func test_old_news_word_for_word() -> void:
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 7, "UKR")
	for p in [["Украина атакует с ходу: Каховка", ""], ["Украина: выборы на Луне", "Украина: выборы на Луне"], ["Turkey", "Турция"]]:
		Tx.lang = "ru" if _cyr.search(p[0]) == null else "en"
		c.world.apply_lang(Tx.lang)
		var x: String = Retell.say(p[0], c.world)
		check(x == p[1] or p[1] == "", "%s -> %s" % [p[0], x])
	for pair in [["ru", "en"], ["en", "ru"], ["es", "en"], ["en", "es"], ["ru", "es"], ["es", "ru"]]:
		var lang: String = pair[0]
		Tx.lang = lang
		c.world.apply_lang(lang)
		var r: String = c.world.regions["ukr_kakhovka"]["name"]
		var line: String = Tx.t("%s takes %s from %s%s") % [c.world._fname("UKR"), r, c.world._fname("RUS"), ""]
		var other: String = pair[1]
		Tx.lang = other
		c.world.apply_lang(other)
		eq(Retell.say(line, c.world), Tx.t("%s takes %s from %s%s") % [c.world._fname("UKR"), c.world.regions["ukr_kakhovka"]["name"], c.world._fname("RUS"), ""])
	Tx.lang = "en"

func test_the_chronicle_of_an_operation_is_told_again() -> void:
	const Field := preload("res://core/gc_field.gd")
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 7, "UKR")
	for x in _json(DATA + "operation_incidents.json")["incidents"]:
		for o in x["options"]:
			for k in ["result", "good", "bad"]:
				if not o.has(k) or not (o[k] is Dictionary) or not o[k].has("ru"):
					continue
				var said := {}
				for lang in Tx.LANGS:
					Tx.lang = lang
					said[lang] = "%s: %s" % [Field.say(x["title"]), Field.say(o[k])]
				for lang in Tx.LANGS:
					Tx.lang = lang
					c.world.apply_lang(lang)
					for other in said:
						eq(Retell.say(said[other], c.world), said[lang], "%s, %s to %s" % [x["id"], other, lang])
	Tx.lang = "en"

func test_money_is_told_again() -> void:
	const Staff := preload("res://core/gc_staff.gd")
	for x in [45.0, 1250.0]:
		var said := {}
		for lang in Tx.LANGS:
			Tx.lang = lang
			said[lang] = Staff.Words.pick("Бой выигран. Вместе с подрядом на ремонт техники вы получили %s", "The battle is won. The contract for repairing equipment has brought you %s") % Staff.money(x)
		for lang in Tx.LANGS:
			Tx.lang = lang
			for other in said:
				eq(Retell.say(said[other], null), said[lang], "%s to %s" % [other, lang])
	Tx.lang = "en"

func test_the_sentences_of_the_log_are_those_of_the_code() -> void:
	var code := ""
	for f in DirAccess.get_files_at("res://core"):
		if f.ends_with(".gd") and f != "gc_retell.gd":
			code += FileAccess.get_file_as_string("res://core/" + f)
	for p in Retell.SAID:
		check(p[0] in code and p[1] in code, "the code no longer says: %s / %s" % p)

func test_one_week() -> void:
	Tx.lang = "ru"
	eq([1, 2, 5, 11, 21].map(func(n): return Say.over(n)), ["1 неделю", "2 недели", "5 недель", "11 недель", "21 неделю"])
	Tx.lang = "en"
	eq([Say.over(1), Say.over(3)], ["1 week", "3 weeks"])
	eq(Tx.one("Possible again in 1 weeks") + Tx.one("Agents busy for 1 more turns") + Tx.one("in 11 weeks, 21 days"), "Possible again in 1 weekAgents busy for 1 more turnin 11 weeks, 21 days")
	Tx.lang = "es"
	eq([Say.over(1), Say.over(3)], ["1 semana", "3 semanas"])
	eq(Tx.one("dentro de 1 meses, 1 semanas más, 21 días, 11 semanas"), "dentro de 1 mes, 1 semana más, 21 días, 11 semanas")
	Tx.lang = "en"

func test_special_operations_say_why_not() -> void:
	## No inner words, and only what is really short.
	for op in _json(DATA + "crisis2027/operations.json")["operations"]:
		check(Say.NEEDS.has(str(op["target"])), "a new kind of target needs its words: " + str(op["target"]))
	Tx.lang = "en"
	eq(Say.short_of({"supply": 180, "manpower": 400}, func(k): return 3900.0 if k == "supply" else 310.0), "Not enough men: 400 needed, 310 available")
	Tx.lang = "ru"
	eq(Say.short_of({"supply": 180, "manpower": 400}, func(_k): return 10.0), "Не хватает припасов: нужно 180, есть 10; не хватает людей: нужно 400, есть 10")
	Tx.lang = "es"
	var es: String = Say.short_of({"supply": 180, "manpower": 400}, func(_k): return 10.0)
	check("180" in es and "400" in es and not "Not" in es and es.left(1) == es.left(1).to_upper(), es)
	Tx.lang = "en"

func test_the_estimate_fits_its_line() -> void:
	## The right column of the planning desk is 340 wide; every answer has to stand beside its label.
	var font: Font = load("res://ui/gc_style.gd").theme().default_font
	for lang in Tx.LANGS:
		Tx.lang = lang
		for i in 101:
			var wide := 0.0
			for x in [Say.seen_label(), Say.seen(float(i))]:
				wide += font.get_string_size(x, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			check(wide + 10.0 <= 336.0, "%s … %s: %d" % [Say.seen_label(), Say.seen(float(i)), wide])
	Tx.lang = "en"
