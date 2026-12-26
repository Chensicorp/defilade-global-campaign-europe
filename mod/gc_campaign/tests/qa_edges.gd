extends "qa_play.gd"
## The rare corners, looked at the way qa_play looks at a campaign:
##   ... --script res://tests/qa_edges.gd -- PLAYER LANG WxH 0 SEED [hydra|reform] MODE
##   ends      every end of the campaign for this player: the page, the verdict, playing on for three weeks, a reload
##   radiant   every small event at a place where it could happen, its conditions about the week set aside; every wording, every answer
##   edges     a save during battles and with a window open, the language switched on the way, a new campaign over the old, the three levels
##   start     six weeks of every country that can be chosen

const Start := preload("res://ui/gc_start.gd")
const Difficulty := preload("res://core/gc_difficulty.gd")

func _all_cards() -> void:
	if screen._event_dlg != null:
		screen._event_dlg.free()          # the first page of the campaign that is about to be replaced
	match OS.get_cmdline_user_args()[-1]:
		"ends": await _ends()
		"radiant": await _radiant()
		"edges": await _edges()
		"start": await _starts()

func _week() -> void:
	var c = screen.campaign
	var t: int = c.world.turn
	screen.advisor()
	screen.end_turn()
	await _cards("cards")
	for k in 6:
		if screen.campaign.phase != screen.campaign.Phase.BATTLES:
			break
		screen.resolve_pending()
		await _cards("battle")
	if screen.campaign.world.turn == t:
		_note("the week does not end")
	_world()
	_look("map")

func _told(name: String) -> void:
	## The window with the end is on the screen; its text goes to the log for reading.
	var d = screen._event_dlg
	if d == null:
		_note("%s: no window" % name)
		return
	_look(name)
	var words := []
	for x in d.find_children("*", "Control", true, false):
		if (x is Label or x is RichTextLabel or x is Button) and x.is_visible_in_tree():
			var s: String = x.get_parsed_text() if x is RichTextLabel else x.text
			if s.strip_edges() != "":
				words.append(s.strip_edges())
	print("TEXT %s | %s | %s" % [name, _name_of(d), " / ".join(words).replace("\n", " ")])

func _after(name: String) -> void:
	_where = name
	for i in 3:
		await _week()
	await _reload()

func _ends() -> void:
	if who == "RUS":
		for id in screen.campaign.sim.staff.ENDINGS:
			await _fresh()
			var S = screen.campaign.sim.staff
			S.s()["ask"] = {}
			if id in ["europe", "half", "peacemaker", "revanche", "tired"] and path == "reform":
				S.s()["phase"] = "power"
			S._end(id)
			screen._next_card()
			await _wait(3)
			_told("end " + id)
			_shut(screen._event_dlg)
			await _after("after " + id)
		return
	if who == "UKR":
		for id in ["treaty", "civil_war", "palace", "abdication", "accident", "retirement", "strike", "kyiv", "stood"]:
			var n: int = screen.campaign.sim.events.events["gf_" + id].get("options", []).size()
			for i in n:
				await _fresh()
				var c = screen.campaign
				c.world.player_events.clear()
				c.sim.giant._end(id)
				if id == "stood":
					c.sim.outcome.aim(who)["until"] = c.world.turn
				screen._next_card()
				await _wait(3)
				if i == 0:
					_told("page " + id)
				var live := _live(screen._event_dlg) if screen._event_dlg != null else []
				if live.size() <= i:
					_note("%s: no answer %d" % [id, i])
					continue
				live[i].pressed.emit()
				await _wait(3)
				for k in 4:
					if screen._event_dlg != null and _name_of(screen._event_dlg) == "gc_event_card":
						_told("epilogue %s %d" % [id, i])
						_live(screen._event_dlg)[-1].pressed.emit()
						await _wait(4)
				_told("verdict %s %d" % [id, i])
				_shut(screen._event_dlg)
				if i == 0:
					await _after("after " + id)
	for v in ["victory", "stood", "hollow", "peace", "lost", "defeat"]:
		await _fresh()
		var a: Dictionary = screen.campaign.sim.outcome.aim(who)
		a["verdict"] = v
		a["card"] = {"verdict": v, "have": 5, "traded": 0, "turn": 3, "ours": {"infantry": 30500.0}, "theirs": {"infantry": 91000.0, "tank": 21.0}}
		screen._next_card()
		await _wait(3)
		_told("common " + v)
		_shut(screen._event_dlg)

func _radiant() -> void:
	var ids: Array = screen.campaign.sim.events.events.keys().filter(func(id): return bool(screen.campaign.sim.events.events[id].get("radiant", false)))
	for id in ids:
		var e0: Dictionary = screen.campaign.sim.events.events[id]
		var many: int = maxi(e0["variants"].size(), e0.get("options", []).size())
		for i in many:
			if _made % 40 == 0:
				await _fresh()
			_made += 1
			var c = screen.campaign
			var r = c.sim.events.radiant
			var e: Dictionary = c.sim.events.events[id]
			var f := str(e.get("country", who))
			if f in ["ANY", ""]:
				f = who
			c.world.player_events.clear()
			c.world.factions[who]["ai"] = false
			_where = id
			var front: Array = c.world.regions_of(f).filter(func(x): return r.words["places"].has(x) and r._near(x, f, false, false) != "")
			if front.is_empty():
				_note("%s: no front of %s" % [id, f])
				continue
			var here: String = front[rng.randi() % front.size()]
			r.play(e, {"country": f, "here": here, "near": r._near(here, f, false, false), "rear": r._rear(here, f),
				"officer": r._one("officers", f), "unit": r._one("units", f), "variant": i % int(e["variants"].size())})
			if f != who:
				continue
			screen.open_event(id)
			await _wait(3)
			var d = screen._event_dlg
			if d == null:
				_note("%s does not open" % id)
				continue
			_fits(id, d)
			_look("event " + id)
			if i < e["variants"].size() and i == 0:
				_told("radiant " + id)
			var live := _live(d)
			if not live.is_empty():
				live[i % live.size()].pressed.emit()
				await _wait(3)
				_look("event %s after %d" % [id, i])
			_shut(screen._event_dlg)
			await _wait(2)
			screen._event_dlg = null
			_world_dirty()

func _edges() -> void:
	screen.data_dir = "res://data"
	for level in Difficulty.LEVELS:
		Difficulty.chosen = level
		await _fresh()
		if str(screen.campaign.world.difficulty) != level:
			_note("the level %s is not kept: %s" % [level, screen.campaign.world.difficulty])
		var fights := 0
		for i in 14:
			_where = "%s week %d" % [level, i]
			screen.advisor()
			screen.end_turn()
			await _wait(2)
			if i % 3 == 0:                                   # a window is open while the save is read
				await _reload()
			if screen.campaign.phase == screen.campaign.Phase.BATTLES:
				fights += 1
				await _reload()                              # battles are waiting
			if i % 4 == 1:
				_shut(screen._event_dlg)                     # the button of the language lies under the window
				await _cards("before the switch")
				lang = "en" if lang == "ru" else "ru"
				screen.set_lang(lang)
				await _wait(1)
				_look("map in the other language")
			await _cards("edges")
			for k in 6:
				if screen.campaign.phase == screen.campaign.Phase.BATTLES:
					screen.resolve_pending()
					await _cards("battle")
			_world()
			for key in ["diplomacy", "armies", "offensive", "forces", "politics", "staff", "focus"]:
				var b: Button = screen._buttons[key]
				if i % 5 == 2 and b.is_visible_in_tree() and not b.disabled:
					b.pressed.emit()
					await _wait(2)
					_look("%s after the switch" % key)
					_shut(screen._event_dlg)
					await _wait(2)
		print("%s: battles in %d of 14 weeks" % [level, fights])
	Difficulty.chosen = "officer"
	# A new campaign over the old one: nothing of the old may stay.
	for f in ["POL", "RUS", "UKR"]:
		screen.choose_country()
		await _wait(2)
		_look("start")
		var s = screen._event_dlg
		if s == null:
			_note("the first page does not open")
			return
		s._go(f)
		await _wait(1)
		_look("start, a second click")
		s._go(f)
		await _wait(3)
		who = f
		if screen.player != f or screen.campaign.player != f or int(screen.campaign.world.turn) != 1:
			_note("a new campaign of %s: player %s, week %d" % [f, screen.campaign.player, screen.campaign.world.turn])
		if not screen.orders.is_empty() or not screen.hand.is_empty():
			_note("orders of the old campaign are left")
		await _cards("new")
		await _week()
		await _reload()

func _starts() -> void:
	var all: Array = screen.country_choices().map(func(x): return x[0]).filter(func(x): return not x in Start.ASLEEP and not x in ["UKR", "RUS"])
	print("countries: ", all)
	for f in all:
		who = f
		screen.player = f
		var c = Campaign.new()
		c.new_game("res://data", "world2026/scenario_crisis2027.json", 5, f)
		c.tactical_battles = true
		screen._event_dlg = null
		screen.set_campaign(c)
		_where = f
		screen.open_intro()
		await _wait(2)
		if screen._event_dlg != null:
			_look("aim of " + f)
		await _cards("start " + f)
		for key in ["diplomacy", "armies", "offensive", "forces", "politics", "focus"]:
			var b: Button = screen._buttons[key]
			if b.is_visible_in_tree() and not b.disabled:
				b.pressed.emit()
				await _wait(2)
				if screen._event_dlg == null:
					_note("%s: %s does not open" % [f, key])
				_look("%s of %s" % [key, f])
				_shut(screen._event_dlg)
				await _cards(key)
		for i in 6:
			await _week()
		await _reload()
