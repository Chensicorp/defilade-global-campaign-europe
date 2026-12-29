extends RefCounted
## When a battle is over before Defilade says so. Its missions wait for a clock ("hold it for eight minutes") also over an empty field:
## one battle for Bakhmut went on for three minutes after the last enemy was dead, another for five men out of 57. The player asked for an end.
## Nobody left and nobody expected: over. A handful without help against many: they surrender, and it is over.

const Lead := preload("gc_lead.gd")
const GUNS := [3, 8, 9]         # campaign_unit.gd Kind: mortar, artillery, grad; they stand far behind and hold nothing
const HULLS := [5, 6, 14]       # tanks, ifv, apc
const HULL_WORTH := 5           # a machine with its crew fights like a squad
const SURE := 3.0               # seconds the field has to stay empty
const SHAKEN := 15.0            # ... and a handful has to stand against many
const SIEGE := 120.0            # ... and a last machine with a man or two against a whole assault
const CROWD := 5                # so many times as many as they are (Silesia: 76 of ours sat on the place, seven men in the ends of the trench kept it "not taken" until the clock ran out)
const CLEARED := 90.0           # time for the place to be taken after the last men in it gave up
const HANDS_UP := 9.0           # time to see them surrender
const STUCK := 1080.0           # an attack that has got nowhere so long after the officers took it over is over
const HALF := 0.5               # of the men an attack ever had on the field: with no machine left, and none to call, it is lost below that ...
const BEATEN := 45.0            # ... when they are fewer than the enemy for so long
const AT_HOME := 0.7            # so many of the raiders are back
const MANY := 3                 # times as many as they are

static func strength(units: Array, side: int) -> int:
	var n := 0
	for u in units:
		if int(u["side"]) != side or int(u["kind"]) in GUNS:
			continue
		n += int(u["hulls"]) * HULL_WORTH if int(u["kind"]) in HULLS and int(u["hulls"]) > 0 else int(u["men"])
	return n

static func men(units: Array, side: int) -> int:
	return units.filter(func(u): return int(u["side"]) == side and not int(u["kind"]) in GUNS).reduce(func(n, u): return n + int(u["men"]), 0)

static func rolling(units: Array, side: int) -> bool:
	return units.any(func(u): return int(u["side"]) == side and int(u["kind"]) in HULLS and int(u["hulls"]) > 0)

static func few(came: int) -> int:
	## How many of a side are only a handful: an eighth of those who came, three to eight.
	return clampi(int(round(came * 0.125)), 3, 8)

static func expected(memory: Dictionary, mission: Dictionary, side: String, alive: Callable) -> Array:
	## Names of the groups that have still to come. A group that was here once is here or dead.
	var seen: Dictionary = memory.get_or_add("seen", {})
	var out := []
	for g in mission.get("groups", []):
		if g["side"] != side or seen.has(g["name"]):
			continue
		if int(alive.call(g["name"])) > 0:
			seen[g["name"]] = true
		elif g.has("arrive"):
			out.append(g["name"])
	return out

static func seconds_to(mission: Dictionary, group: String, t: float) -> int:
	## By the clock of its trigger; -1 when it may come at any moment.
	for tr in mission.get("triggers", []):
		if not tr["then"].any(func(x): return x.get("send", x.get("reinforce", "")) == group):
			continue
		for w in [tr["when"]] + tr["when"].get("any", []):
			if w.has("after"):
				var p: PackedStringArray = str(w["after"]).split(":")
				var left := int(p[0]) * 60 + int(p[1]) - int(t)
				return left if left > 0 else -1
	return -1

static func judge(memory: Dictionary, mission: Dictionary, units: Array, t: float, alive: Callable, officers: bool) -> Dictionary:
	## {"end": "" | "won" | "lost", "why", "hands_up": bool (now is the moment), "coming": seconds | -1 (only when their field is all but empty)}.
	var out := {"end": "", "why": "", "hands_up": false}
	var theirs := strength(units, 1)
	var ours := strength(units, 0)
	var to_come := expected(memory, mission, "ENEMY", alive)
	var help := expected(memory, mission, "PLAYER", alive)
	memory["most"] = maxi(int(memory.get("most", 0)), men(units, 1))
	memory["our_most"] = maxi(int(memory.get("our_most", 0)), men(units, 0))
	if memory.has("hands_up"):
		if t - float(memory["hands_up"]) >= HANDS_UP:
			return {"end": "won", "why": "the last of them surrendered", "hands_up": false}
		return out
	if mission.get("objectives", []).any(func(o): return o["do"] == "RAID"):
		# Dobruja: the camp was empty, all 28 were on their way home, then their reserve came up, and the raid counted as lost: "the camp stands".
		# The wounded still count as men in `units`: main.gd says when nobody of the camp is on his feet ("razed"). With the reserve on the field only the guards matter.
		if int(memory["most"]) > 0 and (theirs == 0 or int(alive.call("GUARDS")) == 0):
			memory["razed"] = true
		if memory.has("razed") and ours > 0 and float(memory.get("home", 0.0)) >= AT_HOME:
			if t - float(memory.get_or_add("done", t)) >= SURE:
				return {"end": "won", "why": "the camp is destroyed, the raiders are home", "hands_up": false}
		else:
			memory.erase("done")
	if int(memory["most"]) == 0 and to_come.is_empty():
		return out          # nobody has been seen yet
	if not to_come.is_empty():
		memory.erase("empty")
		memory.erase("shaken")
		if theirs <= few(int(memory["most"])):
			out["first"] = int(memory["most"]) == 0
			out["coming"] = to_come.map(func(g): return seconds_to(mission, g, t)).min()
		# Volnovakha: 22 of ours sat in the place, three men in the ends of the trench kept it "not taken", and their reserve waits until it is
		# taken. It went on until the clock ran out. They give up; then the reserve comes and the battle goes on.
		if theirs > 0 and theirs <= few(int(memory["most"])) and int(out["coming"]) < 0 and ours >= CROWD * theirs and not rolling(units, 1) \
				and mission.get("objectives", []).any(func(o): return o["do"] == "TAKE"):
			if t - float(memory.get_or_add("shut_in", t)) >= SHAKEN:
				if not memory.has("cleared"):
					memory["cleared"] = t
					out["hands_up"] = true
				elif t - float(memory["cleared"]) >= CLEARED:
					return {"end": "won", "why": "the last of them surrendered", "hands_up": false}
		else:
			memory.erase("shut_in")
	elif theirs == 0 and ours > 0:
		if t - float(memory.get_or_add("empty", t)) >= SURE:
			return {"end": "won", "why": "nobody of them is left", "hands_up": true}
	elif theirs <= few(int(memory["most"])) and ours >= MANY * theirs and not rolling(units, 1):
		memory.erase("empty")
		if t - float(memory.get_or_add("shaken", t)) >= SHAKEN:
			memory["hands_up"] = t
			out["hands_up"] = true
	elif theirs <= few(int(memory["most"])) + HULL_WORTH and ours >= CROWD * theirs:
		# Donetsk: 85 of ours stood fourteen minutes in front of one tank and one man in a trench, and lost by the clock.
		memory.erase("empty")
		memory.erase("shaken")
		if t - float(memory.get_or_add("besieged", t)) >= SIEGE:
			memory["hands_up"] = t
			out["hands_up"] = true
		return out
	else:
		memory.erase("empty")
		memory.erase("shaken")
	memory.erase("besieged")
	# Our own handful in an attack: the officers call it off. The player may go on, and whoever defends holds to the last.
	var attack: bool = mission.get("objectives", []).any(func(o): return o["do"] == "TAKE")
	# The party of a raid is dead, only the mortar behind it lives: nothing can come of it, and the clock ran on for seven minutes (Kupiansk).
	if ours == 0 and int(memory["our_most"]) > 0 and help.is_empty() and mission.get("objectives", []).any(func(o): return o["do"] in ["TAKE", "RAID"]):
		if t - float(memory.get_or_add("ours_gone", t)) >= SHAKEN:
			return {"end": "lost", "why": "only the gunners are left", "hands_up": false}
	else:
		memory.erase("ours_gone")
	# The raiders are home and the camp stands: the mission waited for sixteen minutes to say so (Moravia).
	if officers and not memory.has("razed") and float(memory.get("home", 0.0)) >= AT_HOME and t >= Lead.HOME_AFTER and theirs > 0 and mission.get("objectives", []).any(func(o): return o["do"] == "RAID"):
		if t - float(memory.get_or_add("back", t)) >= SHAKEN:
			return {"end": "lost", "why": "the raiders are home, the camp stands", "hands_up": false}
	else:
		memory.erase("back")
	# Volnovakha: both sides lay 100 m apart for ten minutes until the clock of Defilade ran out. The longest attack that was won took 12:30, from half the distance.
	if officers and attack and to_come.is_empty() and t - float(memory.get("since", 0.0)) >= STUCK and theirs > 0 and ours >= MANY * theirs and not rolling(units, 1):
		memory["hands_up"] = t          # stuck the other way round: they are shut in and nobody comes for them
		out["hands_up"] = true
		return out
	if officers and attack and t - float(memory.get("since", 0.0)) >= STUCK and theirs > few(int(memory["most"])) and ours < MANY * theirs:
		return {"end": "lost", "why": "the attack is stuck, the officers called it off", "hands_up": false}
	# Saxony: every machine was burnt at 6:00 and there were no others. Six squads were sent for after that, one a minute, and died one by one;
	# it was called off at 17:00 with six men left of 98. "spent" comes from main.gd, "beaten" stops the calls (gc_officers.call_up).
	if officers and attack and memory.get("spent", false) and help.is_empty() and ours > 0 and ours <= int(memory["our_most"]) * HALF and ours < theirs:
		if t - float(memory.get_or_add("beaten", t)) >= BEATEN:
			return {"end": "lost", "why": "no machines are left, the officers called it off", "hands_up": false}
	else:
		memory.erase("beaten")
	if officers and attack and help.is_empty() and ours > 0 and ours <= few(int(memory["our_most"])) and theirs >= MANY * ours:
		if t - float(memory.get_or_add("ours_shaken", t)) >= SHAKEN:
			return {"end": "lost", "why": "the officers called it off", "hands_up": false}
	else:
		memory.erase("ours_shaken")
	return out
