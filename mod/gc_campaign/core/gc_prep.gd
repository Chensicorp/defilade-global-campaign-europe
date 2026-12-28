extends RefCounted
## The time before a defence: they are on their way, the player digs, lays wire and mines on Defilade's own panel and puts his men where he
## wants them. Defilade asks nothing of a mission for this: its panel works in any battle with a purse (gc_purse.gd). So the whole clock of the
## defence starts later, and whoever is ready early lets the time run (main.gd).
## order["prep"]: seconds until the first wave; an order of an older save has none and keeps the short start.

const FIRST := 90                # seconds: the first wave in the plan of gc_mission.gd
const MARCH := 120               # a wave needs so much longer for the longer way; the position is held so much longer
const HOLD := 300                # Defilade's own "defend the line" gives five minutes too
const DELAY := 180               # a fighting withdrawal has less of everything
const GO := 360                  # a fighting withdrawal may leave its trench so long after the start of the plan of gc_mission.gd
const ALLOWANCE := 600.0         # points for works that cost the map nothing; the enemy builds with as many (gc_rear.gd)
const ALERT := 10.0              # so many seconds before they come the clock runs as usual again
const RUN := 3.0                 # how fast the time passes for whoever is ready. At 6 the springs of a machine on the move blew up: its gun
                                 # stood 10^27 m high and its shells killed every machine on the field (Bakhmut; ui/gc_duds.gd)

static func seconds(order: Dictionary) -> int:
	return maxi(FIRST, int(order.get("prep", FIRST)))

static func has(order: Dictionary) -> bool:
	return seconds(order) > FIRST

static func stand(order: Dictionary) -> String:
	## What the clock of the battle shows at its start: the stand with the time to dig in and the way they have to walk. The card promises the same.
	if str(order.get("type", "")) == "delay":       # nobody holds until the relief comes: the word to go is what counts
		return clock(GO + seconds(order) - FIRST)
	return clock(of(str(order["hold"])) + MARCH + seconds(order) - FIRST)

static func of(clock: String) -> int:
	return int(clock.get_slice(":", 0)) * 60 + int(clock.get_slice(":", 1))

static func clock(s: int) -> String:
	return "%d:%02d" % [s / 60, s % 60]

static func put_off(m: Dictionary, order: Dictionary) -> Dictionary:
	## Everything the mission does by the clock happens so much later, and the position is held so much longer.
	var more := seconds(order) - FIRST
	if more <= 0:
		return m
	for t in m["triggers"]:
		for w in [t["when"]] + t["when"].get("any", []):
			if w.has("after"):
				w["after"] = clock(of(w["after"]) + more)
	for o in m["objectives"]:
		if o["do"] in ["DEFEND", "DELAY"]:
			o["for"] = clock(of(o["for"]) + more)
	m["triggers"].push_front({"name": "DIG IN", "when": {"after": "0:05"},
		"then": [{"radio": "%d minutes until they come. Dig trenches, lay wire and mines close to your squads, put your men where you want them." % (seconds(order) / 60)}]})
	return m

static func first_wave(m: Dictionary) -> float:
	for t in m.get("triggers", []):
		if t["when"].has("after") and t["then"].any(func(x): return x.get("send", "") == "ENEMY WAVE 1"):
			return float(of(t["when"]["after"]))
	return float(FIRST)

static func word_to_go(m: Dictionary) -> float:
	## When a fighting withdrawal may leave its trench.
	for o in m.get("objectives", []):
		if o["do"] == "DELAY":
			return float(of(o["for"]))
	return INF
