extends "res://tests/gc_test.gd"
## The long stories of the General Staff (gc_staff_stories): the graph is whole, every branch ends, the texts keep the numbers to themselves.

const Campaign := preload("res://core/gc_campaign.gd")
const Politics := preload("res://core/gc_politics.gd")
const PATHS := ["hydra", "reform", "peace", "europe"]
const FX := ["cash", "trust", "knows", "army", "talks", "abroad", "fear", "mod", "mod2", "abroad_share", "loyal", "who_loyal", "dossier", "who_do", "film", "town_out", "supply", "manpower", "stability", "war_support"]
const FACTS := ["making_peace", "town_lied", "town_ours", "doubted", "watched", "liked", "calls", "winning", "winter", "spring", "summer", "autumn", "won", "beaten", "fought", "ordered", "in_power"]
const NUMBERS := ["trust", "knows", "army", "cash", "abroad", "talks", "jailed", "gone", "lost_land", "quiet", "stability", "war_support", "supply", "manpower", "week", "power", "lies", "clients", "land", "wars", "share", "rear", "arms", "build", "staff", "money"]

func _new(path: String):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", 3, "RUS")
	c.sim.staff.choose(path if path == "hydra" else "peace" if path == "reform" else path)
	if path in ["peace", "europe"]:
		c.sim.staff.s()["phase"] = "power"
	kept.append(c)
	return c

func _ways(o: Dictionary) -> Array:
	## Every page an option may lead to; "" is an end.
	var out: Array = o.get("go", []).map(func(g): return g["to"])
	if out.is_empty():
		out.append("")
	if o.has("risk"):
		out.append_array(o["risk"].get("go", []).map(func(g): return g["to"]))
	return out

func test_every_branch_has_an_end() -> void:
	var all_: Dictionary = _new("hydra").sim.staff.stories.book
	var book := {}
	for id in all_:
		if all_[id].has("short"):
			var seen := {}
			_walk(all_[id]["nodes"], all_[id]["first"], [], seen, id)
			eq(seen.size(), all_[id]["nodes"].size(), id + ": every page can be reached")
		else:
			book[id] = all_[id]
	check(book.size() >= 15)
	check(all_.size() - book.size() >= 100, "many short chains")
	var pages := 0
	for id in all_:
		pages += all_[id]["nodes"].size()
	check(pages + _new("hydra").sim.staff.book["cards"].size() >= 350, "hundreds of events: %d" % pages)
	for path in PATHS:
		check(book.values().filter(func(s): return s["path"] == path).size() >= 3, "several stories for " + path)
	for id in book:
		var s: Dictionary = book[id]
		var nodes: Dictionary = s["nodes"]
		var starts := [s["first"]]
		for k in ["gone", "cut"]:
			if s.has(k):
				check(nodes.has(s[k]) and nodes[s[k]].get("without", false), "%s: %s stands without the hero" % [id, k])
				starts.append(s[k])
		check(s.has("hero") == s.has("gone"), id + ": a hero may disappear")
		check((s["path"] == "hydra") != s.has("cut"), id + ": the campaign may change its path")
		# Depth first: no page is met twice on one way, no page is left out, the way is long enough.
		var seen := {}
		var longest := _walk(nodes, s["first"], [], seen, id)
		check(longest >= 3, "%s is a long story: %d" % [id, longest])
		for x in starts:
			_walk(nodes, x, [], seen, id)
		eq(seen.size(), nodes.size(), id + ": every page can be reached")

func _walk(nodes: Dictionary, at: String, way: Array, seen: Dictionary, id: String) -> int:
	if not nodes.has(at) or at in way:
		check(false, "%s: no way through %s" % [id, at])
		return 0
	seen[at] = true
	check(not nodes[at]["options"].is_empty(), "%s/%s has a choice" % [id, at])
	var best := 0
	for o in nodes[at]["options"]:
		for to in _ways(o):
			if to != "":
				best = maxi(best, _walk(nodes, to, way + [at], seen, id))
	return best + 1

func test_pages_are_sound() -> void:
	var S = _new("hydra").sim.staff
	var book: Dictionary = S.stories.book
	var set_by := {}
	var asked := {}
	for id in book:
		for n in book[id]["nodes"].values():
			for o in n["options"]:
				for d in o.get("set", []) + o.get("risk", {}).get("set", []):
					set_by[d] = book[id]["path"]
	var known: Array = FACTS + S.facts().keys()
	var limits := RegEx.create_from_string("^(loyal:[a-z_0-9]+|[a-z_]+)[<>][0-9]+$")
	for id in book:
		var s: Dictionary = book[id]
		var lists := [s.get("need", [])]
		for at in s["nodes"]:
			var n: Dictionary = s["nodes"][at]
			var here := "%s/%s" % [id, at]
			check(FileAccess.file_exists("res://data/world2026/crisis2027/images/%s.jpg" % S.stories.picture(n["image"])), here + ": a picture")
			for p in n["text"]:
				if not p is String:
					lists.append(p["if"])
			for o in n["options"]:
				lists.append(o.get("need", []))
				var last: bool = not o.has("go")
				check(not o.has("say") and o.get("after", "") != "", here + ": what came of it")
				check(o.has("end") == last or s.has("short"), here + ": an end has an epilogue")
				check(last or o.get("past", "") != "", here + ": the next page reminds of the choice")
				for part in [o, o.get("risk", {"fx": {}})]:
					for k in part["fx"]:
						check(k in FX, "%s: effect %s" % [here, k])
						if k.begins_with("mod"):
							check(Politics.KEYS.has(part["fx"][k][0]), here)
						if k in ["who_do", "who_loyal", "dossier"]:
							check(s.has("hero"), here + ": needs a hero")
						if k == "town_out":
							check(not s.has("short"), here)
					if part.has("go"):
						check(not part["go"][-1].has("if"), here + ": the last way is always open")
						for g in part["go"]:
							lists.append(g.get("if", []))
							check(int(g["in"][0]) >= 1 and int(g["in"][1]) >= int(g["in"][0]), here)
							if part["fx"].has("who_do") and not s.has("short"):
								check(s["nodes"][g["to"]].get("without", false), "%s: %s goes on without him" % [here, g["to"]])
				check(S.can_answer({"fx": {}}))
			check(n["options"].any(func(o): return float(o["fx"].get("cash", 0.0)) >= 0.0 and not o.has("need")), here + ": one answer costs nothing")
		for l in lists:
			for c in l:
				var k := str(c).trim_prefix("!")
				asked[k] = true
				var m = limits.search(k)
				check(k in known or k.begins_with("in:") or k.begins_with("month:") or set_by.has(k) or (m != null and (m.get_string(1) in NUMBERS or m.get_string(1).begins_with("loyal:"))), "%s asks for %s" % [id, k])
				S.stories.fact(k)      # and the engine understands it
	# The decisions are not forgotten: most of what is set is met again.
	var met := set_by.keys().filter(func(d): return asked.has(d)).size()
	check(met >= set_by.size() * 0.6, "%d of %d decisions come back" % [met, set_by.size()])

func test_no_numbers_for_the_player() -> void:
	var S = _new("hydra").sim.staff
	var bad := RegEx.create_from_string("[0-9][ ]*%|[+−-][0-9]|\\b(доверие|верность|стабильность|поддержка) [+−-]|[A-Za-z]{3,}|→|[{}]")
	var texts := []
	for s in S.stories.book.values():
		for n in s["nodes"].values():
			texts.append(n["title"])
			texts.append_array(n["text"].map(func(p): return p if p is String else p["say"]))
			for o in n["options"]:
				for k in ["text", "past", "after", "end"]:
					texts.append(o.get(k, ""))
				texts.append(o.get("risk", {}).get("text", ""))
	for c in S.book["cards"]:
		check(FileAccess.file_exists("res://data/world2026/crisis2027/images/%s.jpg" % S.card(c["id"])["image"]), c["id"] + ": a picture")
		for o in c["options"]:
			texts.append_array([o["text"], o.get("after", "")])
	for t in texts:
		var m = bad.search(t.replace("{town}", "").replace("{place}", "").replace("{who}", ""))
		check(m == null, "a number or a stray sign: " + str(t))

func test_a_choice_comes_back() -> void:
	var S = _new("reform").sim.staff
	S.stories.start("captain")
	S.stories._open("captain")
	var c: Dictionary = S.card(S.s()["ask"]["card"])
	check(not "назад вы" in c["text"], "nothing to remember yet")
	S.answer(0)
	check(S.s()["ask"].is_empty() and S.s()["deeds"].has("klimov_saved"))
	var t: Dictionary = S.stories.tales()["captain"]
	eq(t["node"], "map")
	check(int(t["due"]) >= S.w.turn + 3, "weeks later")
	S.w.turn = int(t["due"])
	check(S.stories.week())
	check("назад вы не подписали приговор капитану Климову" in S.card(S.s()["ask"]["card"])["text"], S.card(S.s()["ask"]["card"])["text"])
	# The same page tells another thing to those who chose otherwise.
	t["node"] = "letter"
	S.s()["deeds"] = {"klimov_known": 1}
	var a: String = S.stories.card("@captain/letter")["text"]
	S.s()["deeds"] = {"klimov_radio": 1}
	check(a != S.stories.card("@captain/letter")["text"])

func test_hero_leaves_and_power_changes() -> void:
	var S = _new("hydra").sim.staff
	S.stories.start("son")
	S._remove(S.person("build_1"), "jail")
	S.stories._open("son")
	eq(S.s()["ask"]["card"], "@son/son_alone")
	S = _new("reform").sim.staff
	S.stories.start("captain")
	S.stories.start("wagon")
	S.s()["phase"] = "power"
	check(S.stories.week())
	check(S.s()["ask"]["card"] in ["@captain/corridor", "@wagon/last_station"], str(S.s()["ask"]))
	S.answer(0)
	S.w.turn += 2
	check(S.stories.week(), "the other one waits for its week")
	S.answer(0)
	eq(S.stories.ends().size(), 2)

func test_whole_campaigns_of_stories() -> void:
	## Every way of answering: stories begin, end and never hang; the state lives through a save.
	for path in PATHS:
		for seed_ in 3:
			var c = _new(path)
			var S = c.sim.staff
			var st: Dictionary = S.s()
			c.world.seed = seed_ + 10
			var pages := 0
			for i in 110:
				c.world.turn += 1
				for k in ["trust", "army"]:
					st[k] = 60.0
				st["cash"] = 500.0
				st["abroad"] = 500.0
				if st["ask"].is_empty() and S.stories.week():
					pages += 1
					var n: int = S.card(st["ask"]["card"])["options"].size()
					S.answer((i + seed_) % n)
				check(st["ask"].is_empty())
			var tales: Dictionary = S.stories.tales()
			check(tales.keys().all(func(id): return tales[id]["done"] and tales[id]["end"] != "" or S.stories.book[id].has("short") or c.world.turn - int(tales[id]["at"]) < 12), path + ": nothing hangs")
			var short: Array = tales.keys().filter(func(id): return S.stories.book[id].has("short"))
			check(tales.size() - short.size() >= 3, "%s: %d long stories told" % [path, tales.size() - short.size()])
			check(short.size() >= (12 if path in ["hydra", "reform"] else 6), "%s: %d short chains" % [path, short.size()])
			check(pages <= 110 * 0.8, "%s: %d pages in 110 weeks leave room to breathe" % [path, pages])
			var back = JSON.parse_string(JSON.stringify(st))
			eq(back["tales"].size(), tales.size())
			eq(back["deeds"].size(), st["deeds"].size())

func test_pictures_fit_russia() -> void:
	## Photographs that plainly show another country, its army or police, or people in real distress.
	var foreign := ["reservists", "maidan_crowd", "lviv_protest", "rada", "kherson", "kyiv", "police_night", "broken_glass", "bank_queue", "sea_rescue", "school_bus", "tank_column", "shells", "ammo_boxes", "landing", "exchange", "fog_soldiers"]
	var S = _new("hydra").sim.staff
	for s in S.stories.book.values():
		for at in s["nodes"]:
			check(not S.stories.picture(s["nodes"][at]["image"]) in foreign, "%s/%s: %s" % [s["id"], at, s["nodes"][at]["image"]])
	for c in S.book["cards"]:
		check(not c["image"] in foreign, "%s: %s" % [c["id"], c["image"]])

func test_the_war_calls_the_events() -> void:
	## The same week, another state of the war: other events may come.
	var S = _new("reform").sim.staff
	var st: Dictionary = S.s()
	var may := func(id): return S.stories._may_begin(id, S.stories.path())
	S.w.factions["RUS"]["stability"] = 80.0
	S.w.turn += 1
	check(not may.call("strike") and not may.call("won_letters") and not may.call("beaten_day"))
	S.w.factions["RUS"]["stability"] = 30.0
	check(may.call("strike"), "the country is restless")
	S.on_battle({"grade": "heroic"})
	check(may.call("won_letters") and not may.call("beaten_day"), "a battle is won")
	st["fight"]["good"] = false
	check(may.call("beaten_day") and not may.call("won_letters"), "a battle is lost")
	S.w.turn += 9
	check(not may.call("beaten_day"), "it is forgotten")
	S.w.month = 1
	check(may.call("snow") and not may.call("heat"))
	S.w.month = 7
	check(may.call("heat") and not may.call("snow"))
	check(not may.call("fuel") and not may.call("menu"), "other roads have their own events")

func test_answers_that_have_to_be_earned() -> void:
	var S = _new("reform").sim.staff
	S.stories.start("bridge_one")
	S.stories.tales()["bridge_one"]["node"] = "hit"
	S.stories._open("bridge_one")
	eq(S.card(S.s()["ask"]["card"])["options"].size(), 2)
	S.s()["ask"] = {}
	S.s()["deeds"] = {"bridge_wedding": 1}
	S.stories._open("bridge_one")
	var c: Dictionary = S.card(S.s()["ask"]["card"])
	eq(c["options"].size(), 3)
	S.s()["deeds"] = {}
	eq(S.card(S.s()["ask"]["card"])["options"].size(), 3, "the page does not change on the desk")
	S.answer(0)
	check("местного инженера" in S.s()["log"][-1]["text"], "the answer is the one that was pressed")

func test_closed_answers_say_why() -> void:
	var S = _new("hydra").sim.staff
	var fd: Dictionary = S.w.factions["RUS"]
	# A measure of the day: the answer is on the desk, closed, and says what is missing in the page's own voice.
	S.stories.start("bridge_one")
	S.stories.tales()["bridge_one"]["node"] = "span"
	fd["stock"]["supply"] = 10.0
	S.stories._open("bridge_one")
	var c: Dictionary = S.card(S.s()["ask"]["card"])
	eq(c["closed"].size(), 1)
	check("понтон" in c["closed"][0]["text"] and "припасов" in c["closed"][0]["why"], str(c["closed"]))
	check(not c["options"].any(func(o): return "понтон" in o["text"]), "it cannot be pressed")
	S.s()["ask"] = {}
	fd["stock"]["supply"] = 900.0
	S.stories._open("bridge_one")
	c = S.card(S.s()["ask"]["card"])
	check(c["closed"].is_empty() and c["options"].any(func(o): return "понтон" in o["text"]), "with full depots it is open")
	# Another past is not told: nobody promises the player what he has not lived.
	S.s()["ask"] = {}
	S.stories.tales()["bridge_one"]["node"] = "hit"
	S.stories._open("bridge_one")
	eq(S.card(S.s()["ask"]["card"])["closed"].size(), 0)
	# Money is told plainly.
	S.s()["cash"] = 5.0
	eq(S.why_closed({"fx": {}}), "")
	eq(S.why_closed({"fx": {"cash": -15.0}}), "Не хватает денег: нужно 15 млн $, в сейфе 5 млн $.")
	# Every condition with a number has words of its own.
	for id in S.stories.book:
		for at in S.stories.book[id]["nodes"]:
			for o in S.stories.book[id]["nodes"][at]["options"]:
				for n in o.get("need", []):
					check(not "<" in str(n), "%s/%s: no words for %s" % [id, at, n])
					if ">" in str(n):
						check(S.stories.why(str(n).get_slice(">", 0)) != S.stories.why("?"), "%s/%s: no words for %s" % [id, at, n])

func test_campaigns_differ() -> void:
	var told := []
	for seed_ in 4:
		var c = _new("hydra")
		var S = c.sim.staff
		c.world.seed = 100 + seed_
		for i in 80:
			c.world.turn += 1
			S.s()["trust"] = 60.0
			S.s()["cash"] = 500.0
			if S.s()["ask"].is_empty() and S.stories.week():
				S.answer(i % S.card(S.s()["ask"]["card"])["options"].size())
		told.append(S.stories.tales().keys())
	# Two campaigns may happen to be alike, on the whole they are not.
	var same := 0
	var all_ := 0
	for i in 4:
		for j in i:
			same += told[i].filter(func(id): return id in told[j]).size()
			all_ += told[i].size()
	check(same < all_ * 0.7, "%d of %d the same" % [same, all_])

func test_nothing_is_told_before_its_time() -> void:
	## The freeze and the night of the barracks grow out of events: until then neither the desk nor the line on the map knows of them.
	for x in [["hydra", "exit", "secret_lake", "abroad", 900.0], ["reform", "plot", "secret_wire", "army", 45.0]]:
		var c = _new(x[0])
		var S = c.sim.staff
		check(not S.stories.known(x[1]), "nothing is known on the first day")
		for i in 6:
			c.world.turn += 1
			S.s()["ask"] = {}
			S.stories.week()
		check(not S.stories.tales().has(x[2]), "and it does not begin by chance")
		S.s()[x[3]] = x[4]
		for way in [0, 1]:
			S.s()["tales"] = {}
			S.s()["deeds"] = {}
			for i in 12:
				S.s()["ask"] = {}
				c.world.turn += 1
				S.stories.week()
				if str(S.s()["ask"].get("card", "")).begins_with("@" + x[2]):
					S.answer(way)
				elif not S.s()["ask"].is_empty():
					S.answer(0)
			check(S.stories.known(x[1]), "%s is told whatever the player answers" % x[1])


func test_a_repeated_event_takes_its_turn() -> void:
	var c = _new("hydra")
	var S = c.sim.staff
	var T = S.stories
	check(T.open_to("war") and T.open_to("any") and T.open_to("hydra", ["!won"]), "open on the road of the campaign")
	check(not T.open_to("peace") and not T.open_to("war", ["won"]), "closed on another road and without its condition")
	T.came()
	T.week()
	check(S.s()["ask"].is_empty(), "nothing else begins in the same week")
	T.start("mud")
	check(not T.open_to("war"), "a page that is due goes first")

func test_repeated_events_are_sound() -> void:
	## The data only: gc_radiant.gd picks and fills them.
	var S = _new("hydra").sim.staff
	var T = S.stories
	var read := func(p): return JSON.parse_string(FileAccess.get_file_as_string("res://data/world2026/" + p))
	var events: Array = read.call("crisis2027/radiant_rus.json")["events"]
	var en: Dictionary = read.call("lang/en/radiant_rus.json")
	var words: Dictionary = read.call("crisis2027/radiant_words_rus.json")
	check(events.size() >= 36)
	var slot := RegEx.create_from_string("\\{([a-z]+)(?:\\.([a-z]+))?\\}")
	var forms: Dictionary = words["places"]["rus_tver"]["raion"]["ru"]
	for e in events:
		check(FileAccess.file_exists("res://data/world2026/crisis2027/images/%s.jpg" % T.picture(e["image"])), e["id"] + ": a picture")
		check(e["options"].size() == 3 and e["variants"].size() >= 1, e["id"])
		for w in e["when"]:
			T.open_to(str(w["path"]), w["staff"])      # the engine understands the conditions
			check(w["path"] in PATHS + T.WAYS.keys(), e["id"])
		var texts := []
		for v in e["variants"]:
			texts.append_array([v["title"], v["text"]])
		for o in e["options"]:
			texts.append_array([o["text"], o["after"]])
			for x in o["effects"]:
				for k in x["fx"]:
					check(k in FX, "%s: effect %s" % [e["id"], k])
		for t in texts:
			check(en.has(t), "English: " + t.left(60))
			for m in slot.search_all(t):
				check(m.get_string(1) in ["raion", "city", "officer", "unit"] and forms.has(m.get_string(2) if m.get_string(2) != "" else "nom"), e["id"] + ": " + m.get_string(0))

func test_every_answer_can_be_met() -> void:
	## An answer or a paragraph that asks for a deed of its own story has a way to it with that deed, and "turn" leads to a page.
	for s in _new("hydra").sim.staff.stories.book.values():
		var nodes: Dictionary = s["nodes"]
		var own := {}
		for n in nodes.values():
			for o in n["options"]:
				for d in o.get("set", []) + o.get("risk", {}).get("set", []):
					own[d] = true
		var may := {}          # node -> {deeds as text: deeds}, every set of deeds the player may bring to the page
		var todo := []
		for x in [s["first"], s.get("gone", ""), s.get("cut", "")]:
			if x != "":
				todo.append([x, []])
		while not todo.is_empty():
			var at: String = todo[-1][0]
			var deeds: Array = todo.pop_back()[1]
			if may.get_or_add(at, {}).has(str(deeds)):
				continue
			may[at][str(deeds)] = deeds
			for g in nodes[at].get("turn", []):
				check(nodes.has(g["to"]), "%s/%s turns to a page" % [s["id"], at])
			for o in nodes[at]["options"]:
				if not _own(o.get("need", []), own, deeds):
					continue
				for part in [o, o.get("risk", {})]:
					var then: Array = deeds.duplicate()
					for d in part.get("set", []):
						if not d in then:
							then.append(d)
					then.sort()
					for g in part.get("go", o.get("go", [])):
						if _own(g.get("if", []), own, then):
							todo.append([g["to"], then])
		var cut: Array = [s.get("gone", ""), s.get("cut", "")]     # these pages may come after any page
		for at in may:
			if at in cut:
				continue
			for o in nodes[at]["options"]:
				check(may[at].values().any(func(d): return _own(o.get("need", []), own, d)), "%s/%s: nobody can answer: %s" % [s["id"], at, o["text"]])
			for p in nodes[at]["text"]:
				check(p is String or may[at].values().any(func(d): return _own(p["if"], own, d)), "%s/%s: nobody reads: %s" % [s["id"], at, p])

func _own(need: Array, own: Dictionary, deeds: Array) -> bool:
	return need.all(func(c): return not own.has(str(c).trim_prefix("!")) or (str(c).trim_prefix("!") in deeds) != str(c).begins_with("!"))

func test_a_page_turns_with_the_world() -> void:
	## The president's visit: while the page was on its way the city has really been taken.
	var S = _new("hydra").sim.staff
	S.stories.start("town")
	var t: Dictionary = S.stories.tales()["town"]
	for held in [false, true]:
		t["town"] = S.w.regions.keys().filter(func(r): return S._held(r) == held)[0]
		for at in ["fog", "flag", "plywood"]:
			t["node"] = at
			S.s()["ask"] = {}
			S.stories._open("town")
			eq(S.s()["ask"]["card"], "@town/" + ("real" if held else at))

func test_small_cards_are_not_forgotten() -> void:
	## The pages of the stories and the repeated events may not keep the small cards away for good.
	var c = _new("hydra")
	var S = c.sim.staff
	var st: Dictionary = S.s()
	c.world.seed = 21
	var cards := 0
	for i in 60:
		c.world.turn += 1
		st["trust"] = 60.0
		st["cash"] = 500.0
		if S.stories.open_to("war"):
			S.stories.came()
		S._card_week()
		if not st["ask"].is_empty():
			cards += int(not S.Stories.is_page(st["ask"]["card"]))
			S.answer(i % S.card(st["ask"]["card"])["options"].size())
	check(cards >= 5, "%d small cards in 60 weeks" % cards)
	check(S.stories.tales().size() >= 8, "%d stories in 60 weeks" % S.stories.tales().size())

func test_nobody_above_the_ruler() -> void:
	## Chains that may come after the takeover do not speak of the Kremlin as of somebody who judges the player.
	var S = _new("hydra").sim.staff
	S.s()["phase"] = "power"
	S.s()["goal"] = "peace"
	var above := RegEx.create_from_string("(?i)в Кремле|Кремль|в Кремль|президент")
	for id in S.stories.book:
		if S.stories.book[id]["path"] != "any":
			continue
		S.stories.start(id)
		for at in S.stories.book[id]["nodes"]:
			var n: Dictionary = S.stories.book[id]["nodes"][at]
			if n.has("turn") and n["turn"].any(func(g): return "in_power" in g["if"]):
				continue
			var c: Dictionary = S.stories.card("@%s/%s" % [id, at])
			var said: Array = [c["text"]]
			for i in c["options"].size():
				if not "!in_power" in n["options"][i].get("need", []):
					said.append(str(c["options"][i]["text"]) + " " + str(c["options"][i]["after"]))
			for x in said:
				check(above.search(x) == null, "%s/%s: %s" % [id, at, x.left(90)])

func test_this_winter_means_this_winter() -> void:
	var c = _new("hydra")
	var S = c.sim.staff.stories
	for i in 60:
		if c.world.season() == "winter":
			break
		c.world.next_week()
	eq(c.world.season(), "winter")
	check(not "зим" in S.ago(12) and not "inter" in S.ago(12), "the first week of December: twelve weeks ago it was autumn, " + S.ago(12))

func test_a_card_and_a_story_do_not_tell_the_same_thing() -> void:
	var S = _new("hydra").sim.staff
	S.s()["lies"] = [{"region": S.w.regions.keys()[0], "turn": 0, "film": false}]
	for c in S.book["cards"].filter(func(x): return x.has("twin")):
		check(S.stories.book.has(c["twin"]), "a story by that name: " + c["twin"])
	var ids := func(): return S.fitting().map(func(c): return c["id"])
	check("visit" in ids.call(), "nobody has told it yet")
	check(S.stories._fits("town", "hydra"), "either may begin")
	S.s()["seen"]["visit"] = 1
	check(not S.stories._fits("town", "hydra"), "the card has told it")
	S.s()["seen"].erase("visit")
	S.stories.start("town")
	check(not "visit" in ids.call(), "the story has told it")

func test_no_snow_in_july() -> void:
	## The same page may come in any season: the photograph follows the calendar.
	var c = _new("hydra")
	var T = c.sim.staff.stories
	var dir: String = str(c.sim.events.folder()).path_join("images/%s.jpg")
	for m in [T.SNOW, T.FIELD]:
		for k in m:
			check(FileAccess.file_exists(dir % m[k]), m[k])
	for i in 60:
		if c.world.season() in ["winter", "summer"]:
			eq(T.picture("winter_road"), "winter_road" if c.world.season() == "winter" else "mud_road")
			eq(T.picture("wheat_field"), "winter_road" if c.world.season() == "winter" else "wheat_field")
		c.world.next_week()
