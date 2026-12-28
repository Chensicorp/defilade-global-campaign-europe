extends "res://tests/gc_test.gd"
## The repeated events (gc_radiant.gd) and the rules of the districts around them.

const Campaign := preload("res://core/gc_campaign.gd")
const Tx := preload("res://core/gc_text.gd")
const Lang := preload("res://core/gc_lang.gd")

func _new(f := "UKR", s := 1):
	var c = Campaign.new()
	c.new_game("res://data", "world2026/scenario_crisis2027.json", s, f)
	Lang.folder = "res://data/world2026/lang"
	return c

func _texts(x) -> Array:
	if x is String:
		return [x]
	var out := []
	for y in (x.values() if x is Dictionary else (x if x is Array else [])):
		out.append_array(_texts(y))
	return out

func test_every_template_reads_well_everywhere() -> void:
	var was: String = Tx.lang
	for f in ["UKR", "RUS"]:
		var c = _new(f)
		var R = c.sim.events.radiant
		check(R.needs.size() > 80, "the templates are loaded")
		for id in R.needs:
			var e: Dictionary = c.sim.events.events[id]
			if str(e["country"]) != f and not (str(e["country"]) == "ANY" and f == "UKR"):
				continue
			var places: Array = c.world.regions.keys().filter(func(r): return R.words["places"].has(r) and (str(c.world.regions[r]["core"]) == f) and (not e.has("regions") or r in e["regions"]))
			check(not places.is_empty(), id)
			for i in range(0, places.size(), 7):
				for v in e["variants"].size():
					R._book()["cast"][id] = {"country": f, "here": places[i], "near": places[(i + 3) % places.size()], "rear": places[(i + 5) % places.size()], "officer": i % 5, "unit": i % 5, "variant": v}
					for lang in Tx.LANGS:
						Tx.lang = lang
						var shown: Dictionary = c.sim.events.card(id)
						for t in [shown["title"], shown["text"]] + _texts(shown["options"]):
							if "{" in t or "}" in t or "  " in t or (lang == "es" and (" de el " in t or " a el " in t or t == shown["title"] and t.left(1) != t.left(1).to_upper())):
								check(false, "%s at %s: %s" % [id, places[i], t.left(120)])
	Tx.lang = was

func test_the_words_begin_with_a_capital_where_a_sentence_does() -> void:
	var c = _new()
	var was: String = Tx.lang
	Tx.lang = "ru"
	var cast := {"country": "UKR", "here": "ukr_pokrovsk", "near": "ukr_bakhmut", "rear": "ukr_dnipro", "officer": 0, "unit": 0, "variant": 0}
	var place := "%s" % c.sim.events.radiant.words["places"]["ukr_pokrovsk"]["city"]["ru"]["in"]
	var big := place.left(1).to_upper() + place.substr(1)
	eq(c.sim.events.radiant.fill("{city.in} тихо. {city.in} ждут. Он сказал: «{city.in} тихо», и {city.in} стало тихо.\n\n{city.in}.", cast),
		"%s тихо. %s ждут. Он сказал: «%s тихо», и %s стало тихо.\n\n%s." % [big, big, big, place, big])
	Tx.lang = was

func test_they_come_and_do_not_repeat_too_soon() -> void:
	var c = _new("UKR", 3)
	var R = c.sim.events.radiant
	var last := {}
	var n := 0
	for t in 60:
		c.world.player_events = []
		R.end_turn("UKR")
		for p in c.world.player_events:
			n += 1
			var e: Dictionary = c.sim.events.events[p["id"]]
			check(not last.has(p["id"]) or t - last[p["id"]] >= int(e["cooldown"]), "%s rests" % p["id"])
			last[p["id"]] = t
			eq(c.world.regions[p["region"]]["owner"], "UKR")
			check(not c.world.events_done.has(p["id"]), "it may come again")
			c.sim.events.choose(p["id"], 0)
		c.world.turn += 1
	check(n > 20 and n < 45, "about every second week: %d" % n)
	check(last.size() > 15, "different ones: %d" % last.size())

func test_the_second_step_keeps_the_cast() -> void:
	var c = _new()
	var ev = c.sim.events
	for id in ev.radiant.needs:
		var e: Dictionary = ev.events[id]
		for i in e["options"].size():
			for x in e["options"][i].get("effects", []):
				if str(x["do"]) != "event":
					continue
				ev.radiant._book()["cast"][id] = {"country": "UKR", "here": "ukr_pokrovsk", "near": "ukr_bakhmut", "rear": "ukr_dnipro", "officer": 2, "unit": 3, "variant": 0}
				c.world.scheduled = []
				ev.choose(id, i, "UKR", "ukr_pokrovsk")
				var s: Dictionary = c.world.scheduled[-1]
				c.world.from_dict(JSON.parse_string(JSON.stringify(c.world.to_dict())))
				s = c.world.scheduled[-1]
				check(ev.radiant.step(s, ev.events[s["id"]]), id)
				eq(int(ev.radiant.cast_of(s["id"])["officer"]), 2, "the same officer")
				eq(ev.waiting(s["id"])["region"], "ukr_pokrovsk")

func test_a_surrounded_district_gives_up() -> void:
	var c = _new()
	var w = c.world
	var id := "ukr_pokrovsk"
	for a in w.armies_in(id):
		a["region"] = "ukr_dnipro"
	for n in w.regions[id]["neighbors"]:
		for a in w.armies_in(n, "UKR"):
			a["region"] = "ukr_dnipro"
		w.regions[n]["owner"] = "RUS"
		w.add_army("RUS", n, {"rifles": 6})
	for t in c.sim.POCKET_WEEKS:
		c.sim.logistics.update()
		eq(w.regions[id]["owner"], "UKR", "it holds for some weeks")
		w.regions[id]["supplied"] = false
		c.sim.pockets()
	eq(w.regions[id]["owner"], "RUS", "and surrenders without a storm")
	eq(w.regions[id]["taken_from"], "UKR")

func test_the_player_leads_two_battles_a_week_at_most() -> void:
	var c = _new()
	var w = c.world
	var n := 0
	for id in w.regions_of("UKR"):
		if w.is_frontier(id, "UKR") and n < 6:
			w.add_army("RUS", id, {"rifles": 12, "tank": 4})
			w.add_army("UKR", id, {"rifles": 12, "tank": 4})
			n += 1
	eq(c._main_battles().size(), c.BATTLES)

func test_civilian_life_is_told_of_our_own_towns() -> void:
	## The bakers and mayors of Rylsk and Valuyki do not write to Kyiv.
	var c = _new()
	var ev = c.sim.events
	for r in c.world.regions_of("RUS"):
		if c.world.regions[r]["core"] == "RUS" and c.world.regions[r].has("area") and c.world.regions[r]["neighbors"].any(func(x): return c.world.regions[x]["owner"] == "UKR"):
			c.world.set_owner(r, "UKR")
	check(c.world.regions_of("UKR").any(func(r): return c.world.regions[r]["core"] == "RUS" and ev.radiant.words["places"].has(r)), "there is foreign land in our hands")
	var n := 0
	for id in ["r_bakery", "r_concrete", "r_rumour", "r_school_cellar", "r_dig"]:
		for i in 25:
			ev.radiant._book()["region"].clear()
			ev.radiant._picked = {}
			var cast: Dictionary = ev.radiant._cast(ev.events[id], "UKR")
			if not cast.is_empty():
				n += 1
				eq(c.world.regions[cast["here"]]["core"], "UKR", id)
	check(n > 50, "they still find a place: %d" % n)

func test_stories_too_much_alike_keep_apart() -> void:
	## Three forged recordings in a month are one too many. A single, a common and a repeated event are remembered in different books.
	var c = _new()
	var ev = c.sim.events
	c.world.turn = 20
	check(ev.condition({"apart": ["hs_forged", "g_blackout", "r_power"], "weeks": 6}, "UKR", ""), "nothing came yet")
	c.world.events_done["hs_forged"] = 15
	check(not ev.condition({"apart": ["hs_forged"], "weeks": 6}, "UKR", ""), "a single one")
	check(ev.condition({"apart": ["hs_forged"], "weeks": 5}, "UKR", ""), "long enough ago")
	c.world.event_last["g_blackout|POL"] = 19
	check(ev.condition({"apart": ["g_blackout"], "weeks": 6}, "UKR", ""), "it was in another country")
	c.world.event_last["g_blackout|UKR"] = 19
	check(not ev.condition({"apart": ["g_blackout"], "weeks": 6}, "UKR", ""), "a common one")
	ev.radiant._book()["last"]["r_power"] = 18
	check(not ev.condition({"apart": ["r_power"], "weeks": 6}, "UKR", ""), "a repeated one")
	for e in ev.events.values():
		for x in e.get("when", []):
			for id in x.get("apart", []):
				check(ev.events.has(id), "%s keeps apart from an event that exists: %s" % [e["id"], id])
