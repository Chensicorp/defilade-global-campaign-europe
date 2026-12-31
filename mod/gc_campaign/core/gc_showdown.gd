extends RefCounted
## The battle played in Defilade decides, the map only prepares it.
##   worth_fighting(battle)      small or hopelessly one-sided clashes resolve themselves
##   view(battle)                both sides, the odds and what is at stake, for the card before the battle
##   dress(battle)               the operation, reconnaissance, guns and trenches go into the order (gc_battlefield.gd builds them)
##   judge / after               what a battle fought by hand decides on the map beyond losses and retreat
##   withdraw(battle)            give the ground up without a battle
## An auto-resolved battle never gets the bonuses of judge(): the commander does an average job.

const Tx := preload("gc_text.gd")
const State := preload("gc_battle_state.gd")
const FieldSky := preload("gc_sky.gd")
const Ground := preload("gc_ground.gd")
const Prep := preload("gc_prep.gd")
const Words := preload("gc_staff_words.gd")
const Match := preload("gc_match.gd")
const SMALL := 4.0            # power of the weaker side below which a clash is a skirmish
const ONE_SIDED := 4.0        # ... or our superiority that leaves nothing to decide
const WITHDRAW_LOSS := 0.04
const TIRED := 0.25           # organisation spent on storming a region in one go
const GRADES := {
	"heroic": {"name": "HEROIC VICTORY", "text": "Our troops defeated an enemy with a great advantage.", "good": true},
	"decisive": {"name": "DECISIVE VICTORY", "text": "The enemy is defeated and retreating.", "good": true},
	"victory": {"name": "VICTORY", "text": "The field is ours.", "good": true},
	"costly": {"name": "COSTLY VICTORY", "text": "The position is ours, but our losses are very heavy.", "good": true},
	"orderly": {"name": "ORDERLY RETREAT", "text": "The battle is lost, the troops are saved.", "good": false},
	"defeat": {"name": "DEFEAT", "text": "The field is theirs.", "good": false},
	"rout": {"name": "ROUT", "text": "Most of the force was killed or captured.", "good": false},
	"covered": {"name": "FIGHTING WITHDRAWAL", "text": "The positions have been given up, but the army is intact. The enemy suffered losses as he advanced.", "good": true},
	"sortie": {"name": "THE PARTY IS BACK", "text": "The group carried out its task and returned.", "good": true},
	"sortie_burnt": {"name": "THE CONVOY IS BURNT", "text": "The group burnt the whole convoy but could not hold the road.", "good": true},
	"sortie_lost": {"name": "THE SORTIE FAILED", "text": "The enemy spotted the group, and the task was not carried out.", "good": false},
	"withdrawal": {"name": "WITHDRAWAL", "text": "The ground is given up without a battle.", "good": false},
}

var w = null
var sim = null
var last := {}                # the last battle fought by hand, for the card after it (not saved)
var fallen := {}              # army id -> {title, men, away}: armies dissolved since the last bill (gc_sim.dissolve), for the same card

func _init(world, simulation) -> void:
	w = world
	sim = simulation

# ------------------------------------------------------------------ before the battle

func powers(b: Dictionary) -> Array:
	## [attacker, defender] as the automatic battle would count them.
	return [sim.side_power(b["attackers"], true) * float(b.get("factor", 1.0)) * sim.season_factor(b["season"]),
		sim.side_power(b["defenders"]) * sim.defence_factor(b) * float(b.get("def_mult", 1.0))]

func ratio(b: Dictionary, f: String) -> float:
	## f's superiority in the battle.
	var p := powers(b)
	return float(p[0]) / maxf(0.1, float(p[1])) if b["attacker"] == f else float(p[1]) / maxf(0.1, float(p[0]))

func worth_fighting(b: Dictionary, f: String) -> bool:
	var p := powers(b)
	return minf(float(p[0]), float(p[1])) >= SMALL and ratio(b, f) < ONE_SIDED

func odds(b: Dictionary, f: String) -> float:
	return chance(ratio(b, f))

const MATCH_PULL := 0.25      # a match is less sure than the map: twice the army won about two of three (docs/research/10), and beyond twice the tickets do not grow

func match_odds(b: Dictionary, f: String) -> float:
	## What the card says before a match of Defilade: men and machines of the armies that meet, in the measure of its tickets. Ground, works and fatigue
	## belong to the automatic battle, a match hardly knows them (docs/research/10).
	var has := Match.armies(w, b, f)
	return 0.5 + MATCH_PULL * log(clampf(has[0] / has[1], 1.0 / Match.MOST, Match.MOST))

func said(b: Dictionary, f: String) -> float:
	## The estimate for whoever fights it by hand: a match, or a mission on the ground of the map.
	return match_odds(b, f) if Match.on and Match.fits(b.get("order", {})) else odds(b, f)

static func chance(superiority: float) -> float:
	## One scale for the staff's estimate of an operation and for the card before its battle.
	return clampf(0.5 + 0.35 * log(maxf(0.05, superiority)), 0.03, 0.97)

func _op(b: Dictionary) -> Dictionary:
	return sim.offensives.op_on(b["attacker"], b["region"]) if b["attacker"] != "" else {}

func can_storm(b: Dictionary) -> bool:
	## A decisive victory takes the region at once: open ground always, dug-in lines only out of a prepared operation.
	return int(b.get("dug", 0)) == 0 or b.has("op")

func stakes(b: Dictionary, f: String) -> Array:
	## What the battle decides, in plain words.
	var name: String = w.regions[b["region"]]["name"]
	if b["attacker"] == f and b.get("local", false):
		return [Words.pick("Наша бригада атакует передовые траншеи противника, дальше она не пойдёт", "One of our brigades attacks the enemy's forward trenches and will go no further"),
			Words.pick("При победе противник потеряет линию траншей, но район останется у него: %s", "A victory costs the enemy a trench line, but the district stays his: %s") % name,
			Words.pick("При поражении бригада вернётся на свои позиции", "After a defeat the brigade returns to its own positions")]
	if b["attacker"] == f:
		return [Tx.t("A decisive victory takes %s at once, without a siege") % name if can_storm(b) else
				Tx.t("A decisive victory tears two trench lines open; without a prepared operation it cannot take %s") % name,
			Tx.t("A victory breaks a trench line and shortens the siege"),
			Tx.t("A defeat throws our troops back")]
	if b.get("local", false):
		return [Words.pick("Противник атакует силами одной бригады, чтобы захватить передовые траншеи", "The enemy attacks with one brigade to seize the forward trenches") if b["attackers"].size() == 1 else
				Words.pick("Несколько потрёпанных бригад противника вместе атакуют передовые траншеи", "Several worn-out enemy brigades attack the forward trenches together"),
			Words.pick("При поражении мы потеряем линию траншей, но район останется у нас: %s", "A defeat costs us a trench line, but the district stays ours: %s") % name]
	return [Tx.t("A decisive victory wrecks the enemy's offensive for weeks"), Tx.t("A victory holds the line"),
		Tx.t("A defeat gives up the field at %s") % name]

func side(ids: Array) -> Dictionary:
	## Units and generals of one side.
	var units := {}
	var gens := []
	var org := 0.0
	var men := 0.0
	for id in ids:
		if not w.armies.has(id):
			continue
		var a: Dictionary = w.armies[id]
		org += float(a["org"]) * w.army_power(a)
		men += w.army_power(a)
		for u in a["units"]:
			units[u] = int(units.get(u, 0)) + int(a["units"][u])
		var g = sim.nation.general_of(a)
		if g != null:
			gens.append(g)
	gens.sort_custom(func(x, y): return int(x["level"]) > int(y["level"]))
	return {"units": units, "generals": gens, "power": men, "org": org / men if men > 0.0 else 0.0}

func count(ids: Array) -> Dictionary:
	## What the armies are made of right now, in the units of the country's pool: {men, tank, ifv, artillery, sup, armies: {id: strength}}.
	var out := {"men": 0.0, "tank": 0, "ifv": 0, "artillery": 0, "sup": 0.0, "armies": {}, "people": {}}
	for id in ids:
		if not w.armies.has(id):
			continue
		var a: Dictionary = w.armies[id]
		out["sup"] = float(out["sup"]) + float(a.get("sup", 1.0))
		out["armies"][id] = float(a["strength"])
		out["people"][id] = sim.Machines.men_of(a)
	out["men"] = float(sim.machines.people(ids))
	for k in State.PER_SQUAD:
		out[k] = sim.machines.count(ids, k)
	out["sup"] = float(out["sup"]) / maxf(1.0, out["armies"].size())
	return out

func bill(b: Dictionary, f: String, before: Array) -> void:
	## What the battle cost, for the card after it: before = [ours, theirs] from count(). Called once the losses are applied.
	if last.is_empty():
		return
	var att: bool = b["attacker"] == f
	var now := [count(b["attackers"] if att else b["defenders"]), count(b["defenders"] if att else b["attackers"])]
	var out := []
	for i in 2:
		var d := {}
		for k in ["men", "tank", "ifv", "artillery"]:
			d[k] = maxf(0.0, float(before[i][k]) - float(now[i][k]))
		for id in before[i]["armies"]:      # the survivors of a dissolved army went back to the reserve: they are not lost
			if fallen.has(id):
				d["men"] = maxf(0.0, float(d["men"]) - float(fallen[id]["away"]))
		out.append(d)
	# What the replacements will really take (gc_machines.fill and issue): the men missing now, not the price of new squads. A dissolved army gets none.
	var need := {"manpower": 0.0, "supply": 0.0}
	for id in now[0]["people"]:
		var gone := maxi(0, int(before[0]["people"].get(id, 0)) - int(now[0]["people"][id]))
		need["manpower"] += gone
		need["supply"] += gone * sim.Machines.MAN_FILL
	for k in State.PER_SQUAD if not now[0]["armies"].is_empty() else []:
		need["supply"] += float(out[0][k]) * float(sim.Machines.ISSUE[k])
	var dissolved: Array = before[0]["armies"].keys().filter(func(id): return fallen.has(id)).map(func(id): return fallen[id])
	fallen = {}
	last["bill"] = {"ours": out[0], "theirs": out[1], "left": now[0], "spent": b.get("spent", {}), "sup": [before[0]["sup"], now[0]["sup"]], "need": need, "dissolved": dissolved,
		"pool": {"manpower": float(w.factions[f]["stock"]["manpower"]), "supply": float(w.factions[f]["stock"]["supply"])}}

func view(b: Dictionary, f: String) -> Dictionary:
	var att: bool = b["attacker"] == f
	return {"attack": att, "ours": side(b["attackers"] if att else b["defenders"]), "theirs": side(b["defenders"] if att else b["attackers"]),
		"have": [count(b["attackers"] if att else b["defenders"]), count(b["defenders"] if att else b["attackers"])], "force": b.get("order", {}).get("force", {}), "men": b.get("order", {}).get("men", {}),
		"enemy": b["defender"] if att else b["attacker"], "odds": said(b, f), "ratio": ratio(b, f), "stakes": stakes(b, f), "op": _op(b) if b.has("op") else {},
		"weather": str(b.get("weather", "clear")), "field": b.get("order", {}).get("field", {})}

func works(b: Dictionary) -> int:
	## Trench lines on the field, 0 to 3: what they have dug there lately or the fortifications of the region, whichever is more. The odds count
	## both; without the second a fortress of the map was open ground in Defilade (Zaporizhzhia, "little hope", taken without a loss).
	var r: Dictionary = w.regions[b["region"]]
	return clampi(maxi(int(b.get("dug", 0)), int(r.get("fort", 0)) if b["defender"] == r["owner"] else 0), 0, 1 if b.get("forward", false) else 3)

func strongpoints(b: Dictionary) -> int:
	## Machine-gun nests and bunkers the builders have put up there (gc_works.gd). The forward trench of a local attack has none.
	return sim.works.strongpoints(b["region"]) if b["defender"] == w.regions[b["region"]]["owner"] and not b.get("forward", false) else 0

func _armour(b: Dictionary, who: String) -> bool:
	var f: Dictionary = b.get("order", {}).get("force", {}).get(who, {})
	return int(f.get("tank", 0)) + int(f.get("ifv", 0)) > 0

func clock_lines(b: Dictionary) -> Array:
	## How long a defence lasts and how much of that is left to dig in. The card has it at the top: in a small window the rest is scrolled for.
	var order: Dictionary = b.get("order", {})
	var out := []
	if Match.on and Match.fits(order):
		return [Words.pick("Обычный бой Defilade: побеждает тот, у кого останутся билеты. Обычно это 15–30 минут", "An ordinary battle of Defilade: whoever still has tickets wins. It usually takes 15 to 30 minutes")
			+ ". " + Words.pick("Убитый стоит 1 билет, потерянная база 25: охраняйте свою и берите чужую", "A man killed costs 1 ticket, a lost base 25: guard yours and go for theirs")]      # rts_conquest.gd: MAN_COST, BASE_COST
	if order.has("hold"):
		out.append(Tx.t("Hold for %s minutes") % Prep.stand(order))
		if Prep.has(order):
			out.append(Tx.t("%d of them to dig in before they come") % (Prep.seconds(order) / 60))
	return out

func field_lines(b: Dictionary, f: String) -> Array:
	## The preparation as the player will meet it on the field: [[+1 | 0 | -1, text]].
	var d: Dictionary = b.get("order", {}).get("field", {})
	var att: bool = b["attacker"] == f
	var out := []
	var lines := mini(2, int(d.get("dug", 0)))
	var before := int(b.get("order", {}).get("ground", {}).get("battles", 0))
	if before > 0:
		out.append([0, Tx.t("Battles fought in this district before: %d") % before])
	if Match.on and Match.fits(b.get("order", {})):
		return out + _match_lines(b, att, lines)
	var sky := str(d.get("weather", "clear"))
	if sky in FieldSky.HIDES:
		out.append([1 if att else -1, Tx.t("Nobody sees far: we start closer to them") if att else Tx.t("Nobody sees far: they come up close unseen")])
	elif sky == "mud" and _armour(b, "player" if att else "enemy"):
		out.append([-1 if att else 1, Tx.t("Mud: our armour comes late") if att else Tx.t("Mud: their armour comes late")])
	var old := int(d.get("old_trench", 0))
	out.append([0, Tx.t(["We attack from the north", "We attack from the east", "We attack from the south", "We attack from the west"][int(b.get("order", {}).get("side", 0))] if att
		else ["They come from the north", "They come from the east", "They come from the south", "They come from the west"][int(b.get("order", {}).get("side", 0))])])
	for i in int(d.get("built", 0)):
		out.append([-1 if att else 1, [Words.pick("Пулемётных гнёзд: %d, перед ними мины и ежи", "Machine-gun nests: %d, with mines and tank traps in front") % sim.works.NESTS,
			Words.pick("Бункеров в окопах: %d", "Bunkers in the trenches: %d") % sim.works.BUNKERS][i]])
	if att:
		out.append([-1, Tx.t("They are dug in, trench lines: %d") % lines] if lines > 0 else [1, Tx.t("They have no trenches")] if old == 0 else [-1, Tx.t("They sit in the trench of an earlier battle")])
		if b.has("guard"):
			out.append([1, Words.pick("Армии здесь нет, район обороняет ополчение без бронетехники", "No army stands here: the district is defended by a home guard without armour")])
		elif b.has("op") and State.thin(float(b.get("factor", 1.0))) <= 0.6:
			out.append([1, Tx.t("We strike where they are few")])
		if bool(b.get("waves", false)):
			out.push_front([-1, Tx.t("Frontal infantry assault: our tanks and vehicles stay behind")])
		elif few_hulls(b.get("order", {})):
			out.append([-1, Tx.t("Little armour of our own: such an assault usually fails")])
		if bool(d.get("surprise", false)):
			out.append([1, Tx.t("Surprise: a third of them comes late")])
		elif float(d.get("recon", 0.0)) < 0.5:
			out.append([-1, Tx.t("Poor reconnaissance: expect a counterattack from the side")])
		else:
			out.append([1, Tx.t("Reconnaissance has mapped the position")])
		if bool(d.get("barrage", false)):
			out.append([1, Tx.t("Our guns shell the trenches before the attack")])
		if bool(d.get("reserve", false)):
			out.append([1, Tx.t("Well prepared: a second echelon joins you")])
		if bool(d.get("their_guns", false)):
			out.append([-1, Tx.t("Their mortars answer once you are in")])
	else:
		out.append([1, Tx.t("Our trench lines: %d") % lines] if lines > 0 else [-1, Tx.t("We have no trenches here")] if old == 0 else [1, Tx.t("We sit in the trench of an earlier battle")])
		if str(d.get("plan", "")) == "waves":
			out.append([-1, Tx.t("Infantry waves: more of them, but no armour")])
		if bool(d.get("barrage", false)):
			out.append([-1, Tx.t("They shell us before the attack")])
		if bool(d.get("our_guns", false)):
			out.append([1, Tx.t("Our mortars are in range")])
		if bool(d.get("reserve", false)):
			out.append([1, Tx.t("The second line comes up to help")])
		if float(d.get("recon", 0.0)) >= 0.6:
			out.append([1, Tx.t("We know where they will come from")])
	for x in b.get("order", {}).get("state", []):
		out.append([0, str(x)])
	return out

func _match_lines(b: Dictionary, att: bool, lines: int) -> Array:
	## A match has its own beginning on both sides: only what the map itself puts on the field is worth a line.
	var good := -1 if att else 1
	var out := [[good, Words.pick("Все точки сначала у противника: их нужно брать", "The enemy holds every point at the start: they have to be taken") if att else Words.pick("Все точки сначала наши: их нужно удержать", "Every point is ours at the start: they have to be held")]]
	if lines > 0:
		out.append([good, Tx.t("They are dug in, trench lines: %d" if att else "Our trench lines: %d") % lines])
	for i in int(b.get("order", {}).get("field", {}).get("built", 0)):
		out.append([good, [Words.pick("Мины и ежи у ближнего к врагу посёлка, пулемётных гнёзд у следующего: %d", "Mines and tank traps before the town nearest to the enemy, machine-gun nests before the next one: %d") % sim.works.NESTS,
			Words.pick("Бункеров там же: %d", "Bunkers in the same place: %d") % sim.works.BUNKERS][i]])
	if att and b.has("guard"):
		out.append([1, Words.pick("Армии здесь нет, район обороняет ополчение без бронетехники", "No army stands here: the district is defended by a home guard without armour")])
	out.append([0, Words.pick("Постройки, подкрепления и машины оплачивает запас армии. Кончится запас, кончатся и закупки", "Buildings, reinforcements and machines are paid for from the army's stores. When the stores run out, so do the purchases")])
	return out

static func few_hulls(order: Dictionary) -> bool:
	## Assaults played against 12 to 14 machines: 12 of ours and more won five of five, 10 and fewer won none.
	var f: Dictionary = order.get("force", {})
	var hulls := func(who: String) -> int: return int(f.get(who, {}).get("tank", 0)) + int(f.get(who, {}).get("ifv", 0))
	return not f.is_empty() and hulls.call("enemy") > 0 and hulls.call("player") < 0.85 * hulls.call("enemy")

func _guns(s: Dictionary, ids: Array, f: String) -> bool:
	## Guns and mortars that have something to fire.
	return int(s["units"].get("artillery", 0)) + int(s["units"].get("mortar", 0)) > 0 and float(State.condition(w, ids, f)["guns"]) >= 0.4

const DOUBT := 0.8               # below this in the staff's estimate a garrison on foot strikes back while the fight for its trench goes on

func dress(b: Dictionary, f: String) -> void:
	## Everything the map knows about this battle, for gc_battlefield.gd.
	var att: bool = b["attacker"] == f
	var op: Dictionary = _op(b) if b.has("op") else {}
	var ours := side(b["attackers"] if att else b["defenders"])
	var theirs := side(b["defenders"] if att else b["attackers"])
	var plan := str(op.get("plan", ""))
	# Nobody has dug here this time, but a trench of an earlier battle is still a trench.
	var lines := works(b)
	var old := mini(1, Ground.trench_at(sim.w.regions[b["region"]].get("ground", {}), b.get("order", {}).get("site", {}))) if lines == 0 else 0
	var d := {"dug": lines, "built": strongpoints(b), "old_trench": old, "plan": plan, "weather": str(b.get("weather", "clear")), "hour": sim.weather.hour(b["region"]),
		"our_guns": _guns(ours, b["attackers"] if att else b["defenders"], f),
		"their_guns": _guns(theirs, b["defenders"] if att else b["attackers"], b["defender"] if att else b["attacker"])}
	if att:
		var recon := float(op.get("recon", 0.0))
		var known: float = sim.offensives.seen_by(op, b["defender"]) if not op.is_empty() and int(op.get("assaults", 0)) == 0 else 100.0
		if op.has("seen0") and int(op.get("assaults", 0)) == 0:
			known = float(op["seen0"])
		d["name"] = str(op.get("name", ""))
		d["recon"] = recon
		d["doubt"] = float(b.get("chance", 1.0)) < DOUBT
		d["surprise"] = not op.is_empty() and int(op.get("assaults", 0)) == 0 and known < 30.0
		d["barrage"] = d["our_guns"] and (plan == "fires" or str(op.get("order", "")) == "barrage") and float(op.get("stores", 0.0)) > 0.0
		d["reserve"] = not op.is_empty() and plan != "waves" and float(op.get("ready0", 0.0)) >= 85.0
	else:
		d["recon"] = clampf(sim.offensives.seen_by(op, f) / 100.0, 0.0, 1.0) if not op.is_empty() else 0.0
		d["barrage"] = d["their_guns"]             # nobody walks into a trench line without shelling it first
		d["heavy"] = d["their_guns"] and plan == "fires"
		d["reserve"] = str(op.get("stand", "")) == "elastic"       # the second line counterattacks
	if b.get("delay", false):
		d["reserve"] = false       # the rear is where everybody falls back to
		d["our_guns"] = false
	b["order"]["field"] = d

# ------------------------------------------------------------------ after the battle

func judge(b: Dictionary, f: String) -> void:
	## A result from Defilade is in the battle already (gc_bridge.apply_result). Grades it by the field;
	## the losses are exactly the men and machines that did not come back.
	var att: bool = b["attacker"] == f
	var own := float(b["attacker_loss" if att else "defender_loss"])
	var foe := float(b["defender_loss" if att else "attacker_loss"])
	var won: bool = b["winner"] == f
	var r := ratio(b, f)
	var g := "defeat"
	if won:
		if r <= 0.7 and own < 0.7:
			g = "heroic"
		elif foe >= 0.6 and own <= 0.4:
			g = "decisive"
		else:
			g = "costly" if own >= 0.65 else "victory"
	elif own >= 0.8:
		g = "rout"
	elif own <= 0.4:
		g = "orderly"
	if b.get("delay", false):
		# The field goes to them either way; a good rearguard saves the army behind it.
		b["winner"] = b["attacker"]
		if won:
			g = "covered"
	b["grade"] = g
	b["fought"] = f
	if not b.has("odds"):
		b["odds"] = said(b, f)

func after(b: Dictionary) -> void:
	## The map moves. Called once the losses and the retreat are done, before the turn is finished.
	var f := str(b.get("fought", ""))
	if f == "":
		return
	var g := str(b["grade"])
	var att: bool = b["attacker"] == f
	var r: Dictionary = w.regions[b["region"]]
	var enemy: String = b["defender"] if att else b["attacker"]
	var big: bool = g in ["heroic", "decisive"]
	var news := []
	var ours: Array = b["attackers"] if att else b["defenders"]
	var theirs: Array = b["defenders"] if att else b["attackers"]
	if att and b.get("local", false):
		if b["winner"] == f:
			_org(theirs, -0.35 if big else -0.2)
			news.append(Words.pick("Передовые траншеи противника взяты, бригада вернулась на свои позиции", "The enemy's forward trenches have been taken, and the brigade has returned to its own positions"))
	elif att and b["winner"] == f:
		if big and can_storm(b):
			r["stormed"] = f
			r.erase("dug_t")
			r["siege_left"] = 0
			_org(ours, -TIRED)
			news.append(Tx.t("%s is taken by storm") % r["name"])
		elif g != "costly":
			var lines := 2 if big else 1
			r["dug_t"] = maxi(0, int(r.get("dug_t", 0)) - lines * sim.DUG_EVERY)
			if str(r.get("siege", "")) == f:
				r["siege_left"] = maxi(0, int(r.get("siege_left", 0)) - lines)
			news.append(Tx.t("Trench lines broken: %d") % lines)
	elif not att and b["winner"] == f and big:
		_org(theirs, -0.35)
		var op := _op(b)
		if not op.is_empty():
			op["failed"] = int(op["failed"]) + 1
			op["stores"] = 0.3 * float(op["stores"])
		news.append(Words.pick("Атака отбита, бригаде противника нужны недели, чтобы восстановиться", "The attack has been beaten off, and the enemy's brigade needs weeks to recover") if b.get("local", false)
			else Tx.t("The enemy's offensive is wrecked: their troops need weeks to recover"))
	elif not att and b["winner"] != f and b.get("local", false):
		news.append(Words.pick("Противник занял передовые траншеи, из боя никто не вернулся", "The enemy has taken the forward trenches, and nobody came back from the battle") if _nobody_back(b, att)
			else Words.pick("Противник занял передовые траншеи, наши войска отошли на вторую линию", "The enemy has taken the forward trenches, and our troops have fallen back to the second line"))
	elif g == "covered":
		_org(ours, 0.1)
		_org(theirs, -0.15)
		var op := _op(b)
		if not op.is_empty():
			op["stores"] = 0.6 * float(op["stores"])
		news.append(Tx.t("The troops are out in good order; the enemy lost time and stores"))
	elif g == "rout":
		_org(ours, -0.2)
		news.append(Words.pick("Из боя никто не вернулся", "Nobody came back from the battle") if _nobody_back(b, att)
			else Tx.t("The troops that got away are not fit to fight for now"))
	if GRADES[g]["good"]:
		sim.nation._support(f, {"heroic": 3.0, "decisive": 2.0, "victory": 0.5}.get(g, 0.0))
		if big:
			sim.nation._support(enemy, -1.5)
			var hero = side(ours)["generals"]
			for id in ours:
				if w.armies.has(id):
					w.armies[id]["xp"] = minf(1.0, float(w.armies[id]["xp"]) + (0.15 if g == "heroic" else 0.1))
					sim.nation._general_win(w.armies[id])      # fame: such a day counts twice
					w.armies[id]["glory"] = int(w.armies[id].get("glory", 0)) + 1
			if not hero.is_empty():
				news.append(Tx.t("The commander has been decorated after the victory: %s") % sim.field.name_of(hero[0]))
	last = {"turn": w.turn, "region": b["region"], "grade": g, "attack": att, "local": b.get("local", false), "enemy": enemy, "news": news, "odds": b.get("odds", 0.5), "men": _men(b, att),
		"own_loss": float(b["attacker_loss" if att else "defender_loss"]), "enemy_loss": float(b["defender_loss" if att else "attacker_loss"])}
	w.note("showdown", Tx.t("%s, %s: %s") % [r["name"], Tx.t(GRADES[g]["name"]).to_lower(), "; ".join(news) if not news.is_empty() else Tx.t(GRADES[g]["text"])],
		{"region": b["region"], "faction": f, "grade": g})

func _nobody_back(b: Dictionary, att: bool) -> bool:
	## Of those the player sent; an army may still have men who were not in the battle.
	var x: Dictionary = _men(b, att)[0]
	return not x.is_empty() and int(x["came"]) > 0 and int(x["came"]) <= int(x["dead"]) + int(x["wounded"]) + int(x["caught"])

func _men(b: Dictionary, att: bool) -> Array:
	## [ours, theirs]: {came, dead, wounded, caught} of the foot, crew [dead, wounded] and the burnt machines; empty when nobody counted.
	return ["attacker" if att else "defender", "defender" if att else "attacker"].map(func(x):
		return b[x + "_field"].merged({"machines": b.get(x + "_machines_lost", {})}) if b.has(x + "_people_came") else {})

func after_sortie(b: Dictionary, r: Dictionary) -> void:
	## The card after a raid or an ambush.
	var grade := "sortie_lost"
	if r["won"]:        # the battle was lost and the convoy is burnt all the same (gc_bridge.convoy_burnt)
		grade = "sortie" if b.get("result", {}).get("outcome", "won") == "won" else "sortie_burnt"
	last = {"turn": w.turn, "region": b["region"], "grade": grade, "attack": true, "enemy": b["defender"],
		"news": r["news"], "odds": 0.5, "men": _men(b, true), "own_loss": float(b["attacker_loss"]), "enemy_loss": float(b["defender_loss"])}
	if b.has("convoy"):
		last["convoy"] = b["convoy"]

func _org(ids: Array, d: float) -> void:
	for id in ids:
		if w.armies.has(id):
			w.armies[id]["org"] = clampf(float(w.armies[id]["org"]) + d, 0.05, 1.0)

func withdraw(b: Dictionary, f: String) -> void:
	## Sets the battle's result: we leave, nearly unhurt.
	var att: bool = b["attacker"] == f
	b["attacker_loss"] = WITHDRAW_LOSS if att else 0.0
	b["defender_loss"] = 0.0 if att else WITHDRAW_LOSS
	b["winner"] = b["defender"] if att else b["attacker"]
	b["status"] = "withdrawn"
