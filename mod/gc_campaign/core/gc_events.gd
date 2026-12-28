extends RefCounted
## Events with decisions, world flags, chained events, movements (risings), landings, the opening situation
## and scenario operations. Data format: crisis2027/FORMAT.md (version 2). Files in the scenario's events
## folder (world.events_dir under world.data_dir):
##   start.json       the world in July 2027: country stats, alliances, peace, hotspots, rules
##   events.json      {"events": [...]}; main_ally.json adds the story of the unnamed main ally: events, flags, start effects
##   movements.json   {"movements": {id: {name_ru, color, type, stock, claims}}}
##   operations.json  {"operations": [...]} (run by gc_ops)
##   prologue.json    the story so far, for the intro
## The AI answers its own events at once (weighted by "ai"); the player's wait in world.player_events
## until answered, or until the next turn starts (then the option with the highest "ai" is taken).

const Tx := preload("gc_text.gd")
const Lang := preload("gc_lang.gd")
const Radiant := preload("gc_radiant.gd")
const MAX_PER_COUNTRY := 1        # new events a country gets in one turn (generic ANY events not counted)
const MAX_WITH_CHAINS := 2        # steps of running stories always come; with this many a new event waits
const PLAYER_SHARE := 0.35        # how often a generic event picks the player's country when it fits
const REPEAT_DEFAULT := 16
const REPEAT_PLAYER := 72          # the player reads the page itself: the same words come to his country once in a campaign
const RERISE_CHANCE := 0.08       # a crushed movement goes underground and rises again in its old land
const RERISE_LIVES := 3
const RERISE_HOME := 1            # ... in the player's own country: beaten twice, it is over
const HOME_BAND := 30.0           # the power at which such a band has all the men it will find
const HOME_GUARD := 0.5           # ... and the part of the townsfolk who stand up for it
const RERISE_AFTER := 6           # turns underground at least
const RISE_FORT := 2.0            # a rising digs in at once
const MOVEMENT_DEFAULT := {"color": "#6b6b6b", "type": "rebels",
	"stock": {"supply": 200.0, "manpower": 300.0}}

var w = null
var sim = null
var radiant = null                # the repeated events (gc_radiant)
var events := {}                  # id -> event
var movements := {}               # id -> movement definition
var operations := []              # scenario operations (gc_ops runs them)
var start := {}                   # start.json
var main_ally := {}               # main_ally.json: the ally that left
var prologue := []                # [{month, title, text}]

func _init(world, simulation) -> void:
	w = world
	sim = simulation
	radiant = Radiant.new(w, sim, self)
	load_files()

func folder() -> String:
	if w.events_dir == "":
		return ""
	return w.data_dir.path_join(w.events_dir)

func load_files() -> void:
	events = {}
	movements = {}
	operations = []
	start = {}
	main_ally = {}
	prologue = []
	var dir := folder()
	if dir == "":
		return
	for file in ["events.json", "main_ally.json"]:
		var ev = _read(dir.path_join(file))
		if ev is Dictionary:
			for e in ev.get("events", []):
				if e is Dictionary and e.has("id"):
					events[str(e["id"])] = e
			if file != "events.json":
				main_ally = ev
	radiant.load_files(dir)
	var mv = _read(dir.path_join("movements.json"))
	if mv is Dictionary:
		var list = mv.get("movements", {})
		if list is Array:
			for m in list:
				if m is Dictionary and m.has("id"):
					movements[str(m["id"])] = m
		elif list is Dictionary:
			for id in list:
				movements[str(id)] = list[id]
	var op = _read(dir.path_join("operations.json"))
	if op is Dictionary:
		operations = op.get("operations", [])
	var st = _read(dir.path_join("start.json"))
	if st is Dictionary:
		start = st
	var pr = _read(dir.path_join("prologue.json"))
	if pr is Dictionary:
		prologue = pr.get("entries", [])

static func _read(path: String):
	if not FileAccess.file_exists(path):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func intro() -> Array:
	## [{month, title, text}] of the story so far: the main ally first, then the rest, by month.
	var out := []
	for e in main_ally.get("prologue", []):
		out.append(e)
	for e in prologue:
		out.append(e)
	out.sort_custom(func(a, b): return str(a.get("month", "")) < str(b.get("month", "")))
	return Lang.all(out)

# ------------------------------------------------------------------ start

func apply_setup() -> void:
	## The opening situation, once after new_game(): start.json and the story of the main ally.
	if start.is_empty():
		return
	var log_from: int = w.log.size()
	_setup_body()
	w.log.resize(log_from)   # the opening is told by the intro and the map: no bookkeeping in the log

func _setup_body() -> void:
	for f in start.get("countries", {}):
		if not w.factions.has(f):
			continue
		var s: Dictionary = start["countries"][f]
		var fd: Dictionary = w.factions[f]
		if s.has("stability"):
			fd["stability"] = float(s["stability"])
		if s.has("war_support"):
			fd["war_support"] = float(s["war_support"])
			fd["war_support0"] = fd["war_support"]
		fd["debt"] = float(fd.get("debt", 50.0)) + float(s.get("debt_add", 0))
		if s.has("alliance"):
			fd["alliance"] = str(s["alliance"])
		fd["stock"]["supply"] = maxf(0.0, float(fd["stock"]["supply"]) + float(s.get("supply_add", 0)))
		if s.has("aid"):
			fd["aid"] = s["aid"]
		if s.has("leader"):
			fd["leader"] = s["leader"]
	for fl in start.get("flags", []):
		w.flags[str(fl)] = true
	for fl in main_ally.get("flags", []):
		w.flags[str(fl)] = true
	for x in main_ally.get("start_effects", []):
		for f in x.get("who", []):
			_stat(f, "stability", float(x.get("stability", 0)))
			_stat(f, "supply", float(x.get("supply", 0)))
	for p in start.get("peace", []):
		w.make_peace(str(p[0]), str(p[1]))
	w.hotspots = []
	for h in start.get("hotspots", []):
		apply_effects(h.get("effects", []), str(h.get("country", "")), str(h.get("region", "")))
		w.hotspots.append({"region": h.get("region", ""), "country": h.get("country", ""), "type": h.get("type", ""),
			"level": int(h.get("level", 1)), "title": h.get("title", ""), "text": h.get("text", ""), "movement": h.get("movement", "")})

func hotspot_at(region: String) -> Dictionary:
	for h in w.hotspots:
		if str(h["region"]) == region:
			return h
	return {}

# ------------------------------------------------------------------ turn

func end_turn() -> void:
	var drift := float(start.get("rules", {}).get("stability_drift", 0.0))
	if drift != 0.0:
		for f in start.get("countries", {}):
			_stat(f, "stability", drift)
	var dk: String = w.date_key()
	var got := {}
	var steps := {}
	# Chained events that are due (their conditions are checked now; if they fail, the chain ends).
	var keep := []
	for s in w.scheduled:
		if int(s["turn"]) > w.turn:
			keep.append(s)
			continue
		var e: Dictionary = events.get(str(s["id"]), {})
		if e.is_empty() or w.events_done.has(e["id"]) or sim.giant.muted(str(e["id"])) or sim.europe.muted(e):
			continue
		if e.has("season") and not e["season"].any(func(m): return int(m) == int(w.month)):      # nobody ploughs in January: the step waits for its months
			keep.append(s)
			continue
		if s.has("cast"):
			if radiant.step(s, e):
				steps[str(s["cast"]["country"])] = int(steps.get(str(s["cast"]["country"]), 0)) + 1
			continue
		var c := _country(e)
		var h := _region(e)
		if _alive(c) and conditions(e.get("when", []), c, h):
			fire(e, c, h)
			steps[c] = int(steps.get(c, 0)) + 1
		elif e.has("else"):           # the map has overtaken the story: straight to its last page, if that one still holds
			var x: Dictionary = events.get(str(e["else"]), {})
			if not x.is_empty() and not w.events_done.has(x["id"]) and _alive(_country(x)) and conditions(x.get("when", []), _country(x), _region(x)):
				fire(x, _country(x), _region(x))
				steps[_country(x)] = int(steps.get(_country(x), 0)) + 1
	w.scheduled = keep
	_underground()
	_spread()
	# Only those that come by themselves: a card made in the course of the game must not move the dice (a loaded save has not made it yet).
	var ids: Array = events.keys().filter(func(x): return not events[x].get("chain_only", false) and not events[x].get("radiant", false))
	ids.sort()
	for i in range(ids.size() - 1, 0, -1):       # a new order every week: no group of events takes all the places
		var j: int = w.rng.randi() % (i + 1)
		var x = ids[i]
		ids[i] = ids[j]
		ids[j] = x
	ids = ids.filter(func(x): return _main(x)) + ids.filter(func(x): return not _main(x))      # the main line first
	if sim.europe.on():
		ids = ids.filter(_last_call) + ids.filter(func(x): return not _last_call(x))
	for id in ids:
		var e: Dictionary = events[id]
		if str(e.get("from", "0000-00")) > dk or str(e.get("to", "9999-99")) < dk:
			continue
		if str(e.get("country", "")) == "ANY":
			if w.rng.randf() < float(e.get("chance", 0.1)):
				_generic(e)
			continue
		if w.events_done.has(id) or sim.giant.muted(id) or sim.europe.muted(e):
			continue
		var c := _country(e)
		if int(got.get(c, 0)) >= (sim.europe.new_a_week() if e.get("book", false) else MAX_PER_COUNTRY) or int(steps.get(c, 0)) >= MAX_WITH_CHAINS or not _alive(c):
			continue
		if not conditions(e.get("when", []), c, _region(e)) or (not e.get("spine", false) and photo_again(e, c)):
			continue
		if w.rng.randf() >= float(e.get("chance", 0.1)):
			continue
		fire(e, c, _region(e))
		got[c] = int(got.get(c, 0)) + 1
	radiant.end_turn(_player())

const PHOTO_AGAIN := 5            # weeks before the player of the campaign "Europe" sees the same photograph again

func photo_again(e: Dictionary, c: String) -> bool:
	## The photograph of this event was in the player's news a few weeks ago: the event can wait.
	if not sim.europe.on() or c != _player():
		return false
	var seen := {}
	for id in w.events_done:
		seen[id] = int(w.events_done[id])
	for id in w.radiant.get("last", {}):
		seen[id] = int(w.radiant["last"][id])
	for k in w.event_last:
		if str(k).ends_with("|" + c):
			seen[str(k).get_slice("|", 0)] = int(w.event_last[k])
	var cards: Dictionary = w.factions[c].get("pol_seen", {})      # the cards of politics: all of them the player's own
	seen.merge(cards, true)
	return seen.keys().any(func(id): return id != e["id"] and w.turn - int(seen[id]) < PHOTO_AGAIN \
		and str(events.get(id, {}).get("image", "")) == str(e.get("image", "-")) \
		and (cards.has(id) or str(events[id].get("country", "")) in ["ANY", c]))

func card(id: String) -> Dictionary:
	## An event as it is shown, in the language of the interface.
	var e: Dictionary = events.get(id, {})
	if e.get("book", false):
		return sim.europe.shown(e)
	return radiant.shown(e) if e.get("radiant", false) else Lang.all(e)

func _last_call(id: String) -> bool:
	## A page of the campaign "Europe" that can come this week or never: in Luxembourg three others took its places, and the rising at home,
	## the story everything else speaks of, never began.
	return events[id].get("book", false) and events[id].get("when", []).any(func(c): return c.has("week") and int(c["week"][1]) == sim.europe.week())

func _main(id: String) -> bool:
	return events[id].get("spine", false) or events[id].get("book", false)

func _country(e: Dictionary) -> String:
	var c = e.get("country", null)
	return "" if c == null else str(c)

func _region(e: Dictionary) -> String:
	var r = e.get("region", null)
	if str(r) == "FREED":       # a region of its own the player's country lost before the campaign and holds again
		var back: Array = w.factions.get(_country(e), {}).get("aim", {}).get("lost", []).filter(func(id): return w.regions[id]["owner"] == _country(e))
		return "" if back.is_empty() else str(back[0])
	return "" if r == null else str(r)

func _alive(c: String) -> bool:
	return c == "" or (w.factions.has(c) and w.factions[c]["alive"])

func _generic(e: Dictionary) -> void:
	## A generic event: one country that fits, picked at random (the player's more often), in a region of it.
	var pool := []
	var from: Array = e.get("pool", start.get("countries", w.factions).keys())
	var every := int(e.get("repeat", REPEAT_DEFAULT))
	var player := _player()
	for f in from:
		f = str(f)
		var k := "%s|%s" % [e["id"], f]
		if _alive(f) and w.factions.has(f) and w.factions[f].has("base_supply") \
				and w.turn - int(w.event_last.get(k, -9999)) >= (maxi(every, REPEAT_PLAYER) if f == player else every) \
				and conditions(e.get("when", []), f, "") and not photo_again(e, f) \
				and (_region(e) != "RANDOM_PORT" or w.regions_of(f).any(w.seaside)):
			pool.append(f)
	if pool.is_empty():
		return
	pool.sort()
	var who: String = pool[w.rng.randi() % pool.size()]
	if player in pool and w.rng.randf() < PLAYER_SHARE:
		who = player
	var region := ""
	var spec := _region(e)
	if spec == "CAPITAL":
		region = str(w.factions[who]["capital"])
	elif spec == "RANDOM" or spec == "RANDOM_PORT":
		var rs: Array = w.regions_of(who).filter(func(r): return spec == "RANDOM" or w.seaside(r))
		if rs.is_empty():
			return
		region = rs[w.rng.randi() % rs.size()]
	else:
		region = spec
	w.event_last["%s|%s" % [e["id"], who]] = w.turn
	fire(e, who, region)

func _player() -> String:
	for f in w.factions:
		if not w.factions[f].get("ai", true):
			return f
	return ""

func fire(e: Dictionary, who: String, region: String) -> void:
	if str(e.get("country", "")) != "ANY" and not e.get("radiant", false):
		w.events_done[e["id"]] = w.turn
	w.note("event", "%s: %s" % [w._fname(who) if who != "" else Tx.pick("Мир", "World"), str(card(str(e["id"])).get("title", e["id"]))],
		{"event": e["id"], "faction": who, "region": region})
	if who != "" and w.factions.has(who) and not w.factions[who].get("ai", true):
		w.player_events.append({"id": e["id"], "turn": w.turn, "country": who, "region": region})
		return
	choose(e["id"], ai_option(e), who, region)

func ai_option(e: Dictionary) -> int:
	var opts: Array = e.get("options", [])
	var total := 0.0
	for o in opts:
		total += maxf(0.0, float(o.get("ai", 1)))
	if total <= 0.0:
		return 0
	var r: float = w.rng.randf() * total
	for i in opts.size():
		r -= maxf(0.0, float(opts[i].get("ai", 1)))
		if r <= 0.0:
			return i
	return opts.size() - 1

func best_option(e: Dictionary) -> int:
	var opts: Array = e.get("options", [])
	var best := 0
	for i in opts.size():
		if float(opts[i].get("ai", 1)) > float(opts[best].get("ai", 1)):
			best = i
	return best

func waiting(id: String) -> Dictionary:
	for p in w.player_events:
		if str(p["id"]) == id:
			return p
	return {}

var _answered := ""               # the event being answered: the second step takes over its cast
var told := {}                    # what the last answer led to: {"text", "effects"}; the event window tells it

func choose(id: String, option: int, who = null, region = null) -> String:
	## Applies an option of an event; returns what came of it in words ("" when the option says nothing).
	## who/region default to the waiting entry of the player, else the event's own country and region.
	told = {"text": "", "effects": []}
	var e: Dictionary = events.get(id, {})
	if e.is_empty():
		return ""
	var p := waiting(id)
	var c: String = str(who) if who != null else str(p.get("country", _country(e)))
	var h: String = str(region) if region != null else str(p.get("region", _region(e)))
	if h in ["RANDOM", "RANDOM_PORT", "CAPITAL"] and w.factions.has(c):
		h = str(w.factions[c]["capital"])   # a generic event answered outside its queue entry
	w.player_events = w.player_events.filter(func(q): return str(q["id"]) != id)
	if e.get("radiant", false) or e.get("book", false):
		e = card(id)
	_answered = id
	var opts: Array = e.get("options", [])
	if opts.is_empty():
		return ""
	var o: Dictionary = opts[clampi(option, 0, opts.size() - 1)]
	var text := resolve(o, c, h, "")
	if text == "":
		text = Lang.of(o.get("after", told["text"]))
	told["text"] = text
	sim.giant.answered(id, o)
	if e.get("book", false):
		sim.europe.answered(id, option)
	sim.roads_changed()
	w.note("decision", "%s: %s%s" % [w._fname(c) if c != "" else Tx.pick("Мир", "World"), Lang.of(o.get("text", "")), (" — " + text) if text != "" else ""],
		{"event": id, "option": option, "faction": c})
	return text

func resolve(o: Dictionary, this: String, here: String, host: String) -> String:
	## Effects that always happen, then one outcome by chance; returns that outcome's text.
	apply_effects(o.get("effects", []), this, here, host)
	told["effects"] = o.get("effects", []).duplicate()
	var outs: Array = o.get("outcomes", [])
	if outs.is_empty():
		return ""
	var r: float = w.rng.randf()
	var pick: Dictionary = outs[outs.size() - 1]
	for out in outs:
		r -= float(out.get("chance", 0))
		if r <= 0.0:
			pick = out
			break
	apply_effects(pick.get("effects", []), this, here, host)
	told["effects"].append_array(pick.get("effects", []))
	return Lang.of(pick.get("text", ""))

func describe(o: Dictionary, this: String, here: String) -> String:
	## What an option does, in one short line each: effects that always happen, then the chances.
	if here in ["RANDOM", "RANDOM_PORT", "CAPITAL"] and w.factions.has(this):
		here = str(w.factions[this]["capital"])
	var parts := describe_effects(o.get("effects", []), this, here)
	var t := ", ".join(parts)
	for out in o.get("outcomes", []):
		var p := describe_effects(out.get("effects", []), this, here)
		t += ("\n" if t != "" else "") + "%d%%: %s" % [int(round(float(out.get("chance", 0)) * 100)), ", ".join(p) if not p.is_empty() else Tx.t("nothing more")]
	return t

func describe_effects(list: Array, this: String, here: String) -> Array:
	var out := []
	for ef in list:
		if not (ef is Dictionary):
			continue
		var r := _where(ef.get("region", "HERE"), here)
		var rn: String = str(w.regions[r]["name"]) if w.regions.has(r) else r
		var s := ""
		match str(ef.get("do", "")):
			"stat":
				var f := who(ef.get("of", "THIS"), this, here)
				var add := float(ef.get("add", 0))
				s = "%s %s%.0f" % [Tx.t("stat:" + str(ef["stat"])), "+" if add >= 0 else "−", absf(add)]
				if f != this:
					s = w._fname(f) + ": " + s
			"unrest":
				s = Tx.one(Tx.t("unrest in %s for %d turns") % [rn, int(ef.get("turns", 4))])
			"unrest_clear":
				s = Tx.t("order in %s") % rn
			"infra":
				s = Tx.t("roads in %s %+d") % [rn, int(ef.get("add", 0))]
			"fort":
				s = Tx.t("forts in %s %+d") % [rn, int(ef.get("add", 0))]
			"army", "reinforce":
				var f2 := who(ef.get("faction", "THIS"), this, here) if str(ef["do"]) == "army" else (str(w.regions[r]["owner"]) if w.regions.has(r) else "")
				var n := 0
				for k in ef.get("units", {}):
					n += int(ef["units"][k])
				s = Tx.t("new army for %s (%d squads)") % [w._fname(f2), n]
			"war":
				s = Tx.t("war: %s against %s") % [w._fname(who(ef["a"], this, here)), w._fname(who(ef["b"], this, here))]
			"peace":
				s = Tx.t("peace: %s and %s") % [w._fname(who(ef["a"], this, here)), w._fname(who(ef["b"], this, here))]
			"posture":
				s = Tx.t("economy of %s: %s") % [w._fname(who(ef.get("of", "THIS"), this, here)), Tx.t(str(ef["to"]))]
			"alliance":
				var to := str(ef.get("to", ""))
				s = (Tx.t("%s joins %s") % [w._fname(who(ef.get("of", "THIS"), this, here)), Tx.t(to)]) if to != "" else Tx.t("%s leaves its alliance") % w._fname(who(ef.get("of", "THIS"), this, here))
			"politics":
				s = sim.politics.describe(ef, who(ef.get("of", "THIS"), this, here))
			"ally":
				s = sim.allies.describe(ef, this)
			"home", "election":
				s = sim.home.describe(ef, this)
			"trust":
				if not sim.allies.of(this).is_empty():
					s = Tx.t("trust of %s %+d") % [Tx.t("all allies") if str(ef["ally"]) == "ALL" else w._fname(str(ef["ally"])), int(ef.get("add", 0))]
			"flag":
				if ef.has("set") and not str(ef["set"]).begins_with("mem_"):      # mem_*: the memory of the stories
					s = Tx.flag(str(ef["set"]))
			"east", "council", "hotbed", "crews", "send":
				s = sim.europe.describe(ef)
			"event":
				pass      # the player finds out when it comes
			"giant":
				s = Tx.t("Russia: discontent grows" if float(ef.get("add", 0)) > 0.0 else "Russia: the government regains its footing")
			"fate":
				pass      # what comes of it is told by its own page
			"rise":
				var m: Dictionary = movements.get(str(ef["movement"]), {})
				s = Tx.t("rising: %s in %s") % [Lang.of(m.get("name_ru", m.get("name", ef["movement"])), "movements"), rn]
			"landing":
				s = Tx.t("landing: %s in %s") % [w._fname(who(ef["faction"], this, here)), rn]
			"aid":
				s = Tx.t("aid to %s: %d supply a turn") % [w._fname(who(ef.get("to", "THIS"), this, here)), int(ef.get("supply", 0))]
		if s != "" and not (s in out):
			out.append(s)
	return out

func resolve_waiting() -> void:
	## The player did not answer by the end of the turn: the option with the highest "ai" weight.
	for p in w.player_events.duplicate():
		var e: Dictionary = events.get(str(p["id"]), {})
		if e.is_empty():
			w.player_events.erase(p)
		else:
			choose(e["id"], best_option(e))

# ------------------------------------------------------------------ conditions

func who(x, this: String, here := "", host := "") -> String:
	var s := str(x)
	match s:
		"THIS":
			return this
		"TARGET":
			if host != "":
				return host
			return str(w.regions[here]["owner"]) if w.regions.has(here) else ""
		"HOST":
			return str(w.regions[here].get("core", "")) if w.regions.has(here) else ""
		"MOVEMENT":
			return str(w.regions[here]["owner"]) if w.regions.has(here) else ""
	return s

func _where(x, here: String) -> String:
	var s := str(x)
	return here if s == "HERE" else sim.europe.place(s)

func stat(f: String, name: String) -> float:
	var fd: Dictionary = w.factions.get(f, {})
	if name in ["supply", "manpower"]:
		return float(fd.get("stock", {}).get(name, 0.0))
	if name in ["weariness", "majority"]:
		return float(sim.home.of(f).get("weary" if name == "weariness" else name, 50.0))
	return float(fd.get(name, 50.0))

func _stat(f: String, name: String, add: float) -> void:
	if not w.factions.has(f) or not w.factions[f]["alive"] or add == 0.0:
		return
	var fd: Dictionary = w.factions[f]
	if name in ["supply", "manpower"]:
		fd["stock"][name] = maxf(0.0, float(fd["stock"][name]) + add)
	elif name in ["stability", "war_support"]:
		fd[name] = clampf(float(fd.get(name, 50)) + add, 0.0, 100.0)
	elif name == "weariness":
		sim.home.tire(f, add, "event")
		sim.home.felt(f)
	elif name == "majority":
		sim.home.votes(f, add)
	elif name == "debt":
		fd["debt"] = maxf(0.0, float(fd.get("debt", 0)) + add)

func conditions(list: Array, this: String, here: String, host := "") -> bool:
	for c in list:
		if not condition(c, this, here, host):
			return false
	return true

func condition(c: Dictionary, this: String, here: String, host := "") -> bool:
	if c.has("stat"):
		return _compare(stat(who(c.get("of", "THIS"), this, here, host), str(c["stat"])), c)
	if c.has("trust"):
		return not sim.allies.of(this).is_empty() and _compare(sim.allies.trust(this, str(c["trust"])), c)
	if c.has("voting"):
		return sim.home.voting(this) == bool(c["voting"])
	if c.has("month"):
		return c["month"].any(func(m): return int(m) == int(w.month))
	if c.has("flag"):
		return w.flags.has(str(c["flag"]))
	if c.has("no_flag"):
		return not w.flags.has(str(c["no_flag"]))
	if c.has("owner"):
		var r := _where(c["owner"], here)
		if r.begins_with("area:"):        # an old region cut into districts: most of its land
			return w.holds(who(c.get("is", "THIS"), this, here, host), r)
		return w.regions.has(r) and w.regions[r]["owner"] == who(c.get("is", "THIS"), this, here, host)
	if c.has("war"):
		var p: Array = c["war"]
		return w.at_war(who(p[0], this, here, host), who(p[1], this, here, host))
	if c.has("peace"):
		var q: Array = c["peace"]
		return not w.at_war(who(q[0], this, here, host), who(q[1], this, here, host))
	if c.has("front"):            # ours, and the enemy next to it
		var at := _where(c["front"], here)
		return w.regions.has(at) and w.regions[at]["owner"] == this and w.regions[at]["neighbors"].any(func(n): return w.regions.has(n) and w.regions[n]["owner"] != "" and w.at_war(this, w.regions[n]["owner"]))
	if c.has("apart"):            # stories too much alike: none of the others came in the last weeks
		return c["apart"].all(func(id): return w.turn - _came(str(id), this) >= int(c.get("weeks", 8)))
	if c.has("movement"):
		var m := str(c["movement"])
		var n: int = w.regions_of(m).size() if w.factions.has(m) else 0
		return n >= int(c.get("holds", 1))
	if c.has("alive"):
		var f := who(c["alive"], this, here, host)
		return w.factions.has(f) and w.factions[f]["alive"]
	if c.has("giant") or c.has("fate") or c.has("near"):
		return sim.giant.condition(c)
	if c.has("weather") or c.has("hungry") or c.has("army") or c.has("near_core") or c.has("own_land") or c.has("staff"):
		return radiant.condition(c, this, here)
	if ["week", "type", "held", "lost", "east", "council", "hotbed"].any(func(k): return c.has(k)):
		return sim.europe.condition(c)
	push_warning("gc_events: unknown condition %s" % str(c))
	return false

func _came(id: String, f: String) -> int:
	## The turn an event last came to f: the single ones, the common ones and the repeated ones keep it in different books.
	return maxi(int(w.events_done.get(id, -9999)), maxi(int(w.event_last.get("%s|%s" % [id, f], -9999)), int(w.radiant.get("last", {}).get(id, -9999))))

static func _compare(v: float, c: Dictionary) -> bool:
	var x := float(c.get("value", 0))
	match str(c.get("op", "<")):
		"<": return v < x
		"<=": return v <= x
		">": return v > x
		">=": return v >= x
		"==": return is_equal_approx(v, x)
	return false

# ------------------------------------------------------------------ effects

func apply_effects(list: Array, this: String, here: String, host := "") -> void:
	for ef in list:
		if ef is Dictionary:
			effect(ef, this, here, host)

func effect(ef: Dictionary, this: String, here: String, host := "") -> void:
	var r := _where(ef.get("region", "HERE"), here)
	match str(ef.get("do", "")):
		"stat":
			_stat(who(ef.get("of", "THIS"), this, here, host), str(ef["stat"]), float(ef.get("add", 0)))
		"unrest":
			if w.regions.has(r):
				w.regions[r]["unrest"] = maxi(int(w.regions[r].get("unrest", 0)), int(ef.get("turns", 4)))
		"unrest_clear":
			if w.regions.has(r):
				w.regions[r]["unrest"] = 0
		"infra":
			if w.regions.has(r):
				w.regions[r]["infra"] = clampi(int(w.regions[r].get("infra", 3)) + int(ef.get("add", 0)), 1, 5)
		"fort":
			if w.regions.has(r):
				w.regions[r]["fort"] = clampf(float(w.regions[r].get("fort", 0)) + float(ef.get("add", 0)), 0.0, 3.0)
		"army":
			# Only on land it may stand on; otherwise at its capital.
			var f := who(ef.get("faction", "THIS"), this, here, host)
			if w.factions.has(f) and w.factions[f]["alive"]:
				var at: String = r if w.regions.has(r) and w.may_enter(f, r) else str(w.factions[f]["capital"])
				if w.regions.has(at):
					sim.machines.gift(w.add_army(f, at, _units(ef.get("units", {}))))
		"reinforce":
			if w.regions.has(r) and w.factions.has(w.regions[r]["owner"]):
				sim.machines.gift(w.add_army(w.regions[r]["owner"], r, _units(ef.get("units", {}))))
		"war":
			var a := who(ef["a"], this, here, host)
			var b := who(ef["b"], this, here, host)
			if w.factions.has(a) and w.factions.has(b) and w.factions[a]["alive"] and w.factions[b]["alive"]:
				w.declare_war(a, b, str(ef.get("reason", "")))
		"disarm":
			# The text says they laid down their arms, so the land goes back too. With a region only that one; without, all of it for good.
			_disarm(str(ef["movement"]), who(ef.get("of", "THIS"), this, here, host), _where(ef["region"], here) if ef.has("region") else "")
		"peace":
			w.make_peace(who(ef["a"], this, here, host), who(ef["b"], this, here, host))
		"posture":
			var f3 := who(ef.get("of", "THIS"), this, here, host)
			if w.factions.has(f3):
				w.factions[f3]["posture"] = str(ef["to"])
		"doctrine":
			# A political decision changes how the country wages its operations (gc_offensive.adjust).
			sim.offensives.adjust(who(ef.get("of", "THIS"), this, here, host), str(ef.get("key", "")), float(ef.get("add", 0)))
		"politics":
			# Courses, temporary effects, promises, dismissals (gc_politics).
			sim.politics.effect(ef, who(ef.get("of", "THIS"), this, here, host))
		"ally":
			sim.allies.answer(this, str(ef.get("act", "")))
		"home", "election":
			sim.home.effect(ef, this)
		"trust":
			sim.allies.add(this, str(ef["ally"]), float(ef.get("add", 0)), "event")
		"flag":
			if ef.has("set"):
				w.flags[str(ef["set"])] = true
			if ef.has("clear"):
				w.flags.erase(str(ef["clear"]))
		"event":
			w.scheduled.append({"id": str(ef["id"]), "turn": w.turn + maxi(1, int(ef.get("in", 1)))})
			if events.get(str(ef["id"]), {}).get("radiant", false):
				w.scheduled[-1]["cast"] = radiant.cast_of(_answered)
				w.scheduled[-1]["from"] = _answered
		"east", "council", "hotbed", "crews", "send":
			sim.europe.effect(ef)
		"giant", "fate":
			sim.giant.effect(ef)
		"staff":
			if sim.staff.on():
				sim.staff.apply(ef.get("fx", {}), "")
		"rise":
			rise(str(ef["movement"]), r, _units(ef.get("units", {"rifles": 3})))
		"landing":
			landing(who(ef["faction"], this, here, host), r, _units(ef.get("units", {"rifles": 4})))
		"alliance":
			var f4 := who(ef.get("of", "THIS"), this, here, host)
			if w.factions.has(f4):
				var to := str(ef.get("to", ""))
				var was: String = w.alliance_of(f4)
				w.factions[f4]["alliance"] = to
				w.note("alliance", "%s %s" % [w._fname(f4), (Tx.t("joins ") + Tx.t(to)) if to != "" else (Tx.t("leaves ") + Tx.t(was))], {"faction": f4})
		"aid":
			var f5 := who(ef.get("to", "THIS"), this, here, host)
			if w.factions.has(f5):
				w.factions[f5]["aid"] = {"supply": float(ef.get("supply", 0)), "manpower": float(ef.get("manpower", 0))}
		_:
			push_warning("gc_events: unknown effect %s" % str(ef))

func _units(d) -> Dictionary:
	var out := {}
	if d is Dictionary:
		for k in d:
			if w.units.has(k):
				out[k] = int(d[k])
	if out.is_empty():
		out["rifles"] = 3
	return out

# ------------------------------------------------------------------ movements and landings

func ensure_movement(id: String) -> void:
	## A movement becomes a side the first time it rises: no alliance, run by the AI, no national economy.
	if w.factions.has(id):
		if not w.factions[id]["alive"]:
			w.factions[id]["alive"] = true
		return
	var m: Dictionary = MOVEMENT_DEFAULT.duplicate(true)
	m.merge(movements.get(id, {}), true)
	var st: Dictionary = m.get("stock", {})
	var name := str(m.get("name_ru", m.get("name", "Повстанцы")))
	w.factions[id] = {"name": name, "color": str(m.get("color", "#6b6b6b")), "capital": "",
		"stock": {"supply": float(st.get("supply", 200)), "manpower": float(st.get("manpower", 300))},
		"ai": true, "alive": true, "alliance": "", "movement": str(m.get("type", m.get("kind", "rebels"))),
		"sponsor": str(m.get("sponsor", "")), "regions0": 1.0, "text": str(m.get("text", ""))}
	Lang.names(w.factions[id], name, str(m.get("name", "")))
	if m.has("claims"):
		w.factions[id]["claims"] = (m["claims"] as Array).duplicate()
	var aid = m.get("aid", null)
	if aid is Dictionary:
		w.factions[id]["aid"] = {"supply": float(aid.get("supply", 0)), "manpower": float(aid.get("manpower", 0))}

const SPREAD_CHANCE := 0.04     # per turn, a fighting movement sparks a rising in a restless claimed region next to it
const SPREAD_EVERY := 10          # ... at most once in this many turns
const SPREAD_COST := {"supply": 60.0, "manpower": 100.0}

func _spread() -> void:
	## Risings spread: next door, in a region the movement claims, where the state is weak, people riot or a
	## hotspot smoulders. Never a country's last region (rise() refuses it).
	var ids: Array = w.factions.keys()
	ids.sort()
	for f in ids:
		var fd: Dictionary = w.factions[f]
		if str(fd.get("movement", "")) == "" or not fd["alive"] or w.enemies_of(f).is_empty():
			continue
		if w.turn - int(fd.get("spread_turn", -99)) < SPREAD_EVERY:
			continue
		var st: Dictionary = fd["stock"]
		if float(st["supply"]) < SPREAD_COST["supply"] or float(st["manpower"]) < SPREAD_COST["manpower"]:
			continue
		if w.rng.randf() >= SPREAD_CHANCE:
			continue
		var best := ""
		var score := 0.0
		var mine: Array = w.regions_of(f)
		for r in fd.get("claims", []):
			if not w.regions.has(r) or w.regions[r]["owner"] == f:
				continue
			var near := false
			for n in w.regions[r]["neighbors"]:
				if n in mine:
					near = true
					break
			if not near:
				continue
			var o: String = w.regions[r]["owner"]
			var s := 10.0 * int(w.regions[r].get("unrest", 0)) + (15.0 if not hotspot_at(r).is_empty() else 0.0)
			if w.factions.has(o) and w.factions[o].has("stability"):
				s += maxf(0.0, 45.0 - float(w.factions[o]["stability"]))
			s -= 0.5 * w.power_in(r, o)
			if s > score:
				score = s
				best = r
		if best != "" and rise(f, best, {"rifles": 3}):
			fd["spread_turn"] = w.turn
			st["supply"] = float(st["supply"]) - SPREAD_COST["supply"]
			st["manpower"] = float(st["manpower"]) - SPREAD_COST["manpower"]

func _disarm(m: String, f: String, only: String) -> void:
	if not w.factions.has(m) or not w.factions.has(f):
		return
	for id in w.regions_of(m):
		if str(w.regions[id].get("core", "")) == f and only in ["", id]:
			for a in w.armies_in(id, m):
				sim.dissolve(a)
			w.set_owner(id, f)
			w.regions[id]["fort"] = 0.0
	if only == "":
		w.factions[m]["lives"] = 0
	if w.regions_of(m).is_empty():      # no word of a defeat: they went home
		for a in w.armies_of(m):
			sim.dissolve(a)
		w.factions[m]["alive"] = false

func home_rebels(f: String) -> bool:
	## Armed bands in the player's own country (the Iron Watch in Germany, the committees in France): an episode of his war, not a second
	## state. The campaigns with a book of their own (the common staff, Ukraine, the General Staff) weigh their risings themselves.
	if not str(w.factions.get(f, {}).get("movement", "")) in ["rebels", "extremist"] or sim.europe.on():
		return false
	var p := _player()
	return p != "" and not p in ["UKR", "RUS"] and w.factions[f].get("home", w.regions_of(f)).any(func(r): return w.regions.has(r) and str(w.regions[r].get("core", "")) == p)

func room_for_men(f: String) -> float:
	## The power such a band can still gather; everybody else has only stores and people to think of.
	if not home_rebels(f):
		return INF
	return HOME_BAND - w.armies_of(f).reduce(func(s, a): return s + w.army_power(a), 0.0)

func will_return(f: String) -> bool:
	## Is there anybody left to rise again? Counted from the returns there have been, so an older save stops as well.
	var left := int(w.factions[f].get("lives", RERISE_LIVES))
	return left > (RERISE_LIVES - RERISE_HOME if home_rebels(f) else 0)

func _underground() -> void:
	## Movements are not wiped out by losing their land: they come back where people are restless or the
	## state is weak, a few times per campaign.
	var ids: Array = w.factions.keys()
	ids.sort()
	for f in ids:
		var fd: Dictionary = w.factions[f]
		if str(fd.get("movement", "")) == "":
			continue
		if fd["alive"]:
			fd["last_seen"] = w.turn
			continue
		if not will_return(f) or w.turn - int(fd.get("last_seen", w.turn)) < RERISE_AFTER:
			continue
		if w.rng.randf() >= RERISE_CHANCE:
			continue
		var best := ""
		var score := -1e9
		for r in fd.get("home", []):
			if not w.regions.has(r):
				continue
			var o: String = w.regions[r]["owner"]
			var s: float = 10.0 * int(w.regions[r].get("unrest", 0)) - w.power_in(r, o)
			if w.factions.has(o) and w.factions[o].has("stability"):
				s += 50.0 - float(w.factions[o]["stability"])
			if s > score:
				score = s
				best = r
		if best != "":
			fd["lives"] = int(fd.get("lives", RERISE_LIVES)) - 1
			rise(f, best, {"rifles": 4})

func rise(movement: String, region: String, units: Dictionary) -> bool:
	## The region goes over to the movement, its army appears there, digs in, and it is at war with the old
	## owner, whose troops fall back to a neighbouring region. The region's core stays: the country takes
	## it back with an ordinary offensive. Never takes a country's last region.
	if not w.regions.has(region):
		return false
	var owner: String = w.regions[region]["owner"]
	if owner == movement:
		w.add_army(movement, region, units)
		return true
	if owner != "" and w.regions_of(owner).size() < 2 or not sim.europe.may_rise(region):
		return false
	ensure_movement(movement)
	var fd: Dictionary = w.factions[movement]
	if not fd.has("home"):
		fd["home"] = []
	if not (region in fd["home"]):
		fd["home"].append(region)
	w.set_owner(region, movement)
	w.regions[region]["unrest"] = 0
	w.regions[region]["fort"] = maxf(RISE_FORT, float(w.regions[region].get("fort", 0)))
	if fd["capital"] == "" or not w.regions.has(fd["capital"]) or w.regions[fd["capital"]]["owner"] != movement:
		fd["capital"] = region
	if owner != "" and w.factions.has(owner):
		if not w.at_war(movement, owner):
			w.open_war(movement, owner)
		var fo: Dictionary = w.factions[owner]
		if fo.has("stability"):
			fo["stability"] = maxf(0.0, float(fo["stability"]) - 3.0)
		# Troops of the old owner fall back instead of fighting in the streets.
		var back := ""
		for n in w.regions[region]["neighbors"]:
			if w.regions[n]["owner"] == owner:
				back = n
				break
		if back == "":
			back = str(fo["capital"])
		for a in w.armies_in(region, owner):
			if w.regions.has(back) and w.regions[back]["owner"] == owner:
				a["region"] = back
		if fo["capital"] == region:
			fo["capital"] = w.regions_of(owner)[0]
	w.add_army(movement, region, units)
	w.note("rising", Tx.t("%s rises in %s") % [fd["name"], w.regions[region]["name"]],
		{"faction": movement, "region": region, "against": owner})
	return true

func landing(faction: String, region: String, units: Dictionary, told_as := "") -> bool:
	## Troops come ashore in a coastal region; with the owner's armies there they fight next battle phase.
	if not w.factions.has(faction) or not w.regions.has(region) or not w.factions[faction]["alive"]:
		return false
	var owner: String = w.regions[region]["owner"]
	if owner == faction or w.is_frozen(faction, owner):
		return false
	if owner != "" and not w.allied(faction, owner) and not w.at_war(faction, owner):
		w.declare_war(faction, owner, "landing")
	if owner != "" and not w.at_war(faction, owner):
		return false
	var id: String = w.add_army(faction, region, units)
	sim.machines.gift(id)
	w.armies[id]["org"] = 0.8
	w.armies[id]["from"] = ""
	if w.armies_in(region).filter(func(a): return a["faction"] != faction and w.at_war(faction, a["faction"])).is_empty():
		var core: String = str(w.regions[region].get("core", ""))      # an undefended shore is simply taken; freed land goes back to its country (as in gc_sim.hand_over)
		var home: bool = core != "" and core != owner and w.factions.has(core) and w.factions[core]["alive"] and w.allied(core, faction) and w.at_war(core, owner)
		w.set_owner(region, core if home else faction)
	w.note("landing", told_as if told_as != "" else Tx.t("%s lands troops in %s") % [w._fname(faction), w.regions[region]["name"]], {"faction": faction, "region": region})
	return true
