extends RefCounted
## A battle of the campaign as a real Skirmish of Defilade: the game's own match, rules and commander. The map gives who fights, what they
## have behind them, the place and who holds it; the match gives back who won and who is left. Nobody here gives an order.
##   plan(world, battle, order)      what the match is made of, {cfg, sides [{men {class: n}, hulls {kind: n}, pool, supply, behind}], tickets, holder}
##   result(plan, tally, how)        the same shape as gc_mission.battle_result, for gc_bridge.apply_result
## Raids and ambushes stay missions (gc_mission.gd): a dozen men against a camp are no match.

const State := preload("gc_battle_state.gd")
const Purse := preload("gc_purse.gd")
const Weather := preload("gc_weather.gd")

## Soldiers of Defilade (units/soldier_class.gd, Kind) in every squad of ours; the match takes men one by one and its commander makes squads of them.
const RIFLEMAN := 0
const LMG := 1
const MARKSMAN := 2
const MEDIC := 3
const SUPPORT := 4
const ROCKET := 5
const DRONE := 6
const SNIPER := 16
const SPOTTER := 17
const ENGINEER := 10
const CLASSES := {"rifles": [RIFLEMAN, LMG, RIFLEMAN, ROCKET, MEDIC], "mg": [LMG, LMG, SUPPORT], "at": [ROCKET, ROCKET, RIFLEMAN], "recon": [DRONE, MARKSMAN, RIFLEMAN, RIFLEMAN],
	"mortar": [7, 8, 7, 8]}
const PAIRS := [SNIPER, SPOTTER, SNIPER, SPOTTER]          # every second recon squad: two pairs with a drone that only looks

## vehicles/vehicle.gd, Kind: which machine of the map a hull is. Lorries, diggers and light cars belong to nobody's army.
const ARM_OF := {0: "tank", 7: "tank", 12: "tank", 27: "tank", 29: "tank", 30: "tank", 1: "ifv", 8: "ifv", 9: "ifv", 19: "ifv", 20: "ifv",
	3: "artillery", 5: "artillery", 18: "artillery", 28: "artillery"}
const MECH := 210          # logistics/supply_net.gd: a carrier with its riders, ordered as one
const STRIKES := [200, 202, 203, 204, 205, 26]       # what flies in once it is paid for: one strike of the map each
const NEVER := [201]       # the map has no nuclear war
const HULLS := [{"tank": "LEOPARD", "ifv": "BRADLEY", "artillery": "ARTILLERY"}, {"tank": "T90", "ifv": "BMP", "artillery": "GRAD"}]       # by set (gc_kit.gd)

const GUARD := 600.0       # points of a home guard, which belongs to nobody's stores: what the enemy had for works in a mission
const VANGUARD := 1.0 / 3.0      # of the battle's force stands on the field at the start; the rest is called by the game's own rules, as in any Skirmish
const CLOCK := 100.0       # tickets of the weaker army: a side without points loses five a minute and marches ten to the first of them
const MOST := 2.0          # ... and the stronger one has as many times more as it is stronger, up to this
const HULL := 4.0          # a machine in men
const BIOME := {"winter": "W", "desert": "D"}
const HILLS := {"mountains": 2, "hills": 2, "forest": 1}
const WOODS := {"forest": 2, "marsh": 1, "hills": 1, "mountains": 1, "plains": 1}

## The match config of a Skirmish with tickets, as Defilade's own menu fills it in (v0.1.281, read from a running match). core/match_config.gd has the names.
const FIELDS := {"mode": 4, "mission": "", "backdrop": false, "auto_battle": false, "spectator": false, "versus": false, "tutorial": false, "infantry": false, "front_defend": false,
	"front_infantry": false, "city_assault": false, "supply_lines": false, "third_side": false, "teams": 2, "side_seats": 1, "seat_fill": true, "layout": 4, "scale_index": 0,
	"squads_per_team": 1, "units_per_squad": 8, "vehicles_per_team": 0, "sandbox_ground": 8, "rts_rules": 1, "rts_tickets": 0, "rts_fog": true, "rts_supply": 840, "rts_squads": 1,
	"rts_squad_size": 8, "rts_spacing": 0.6, "rts_delivery": 18.0, "rts_ally_general": 1, "rts_enemy_general": 1, "ai_supply": 100, "army_cap": 0, "army_each": 0, "drones": true,
	"soviet_city": false, "industrial_town": false, "capital": false, "real_east": false, "desert_river": false, "campaign_continue": false, "campaign_start": "front",
	"farm_size": 0, "village_size": 1, "villages_size": 0, "country_size": 0, "siege_town": 0}
const STYLE := {"D": 1, "A": 2, "W": 3}       # match_config.gd Style: DESERT, GRASS, SNOW
const GENERAL := "experimental_gambit"       # the commander Skirmish itself offers

static func arm(unit: int) -> String:
	## What an order in a factory or on an airfield takes from the army: a machine, a strike, nothing ("", supplies only) or what no army has ("none").
	if unit in NEVER:
		return "none"
	if unit in STRIKES:
		return "strike"
	return "ifv" if unit == MECH else str(ARM_OF.get(unit, ""))

static var on := false       # main.gd: the player's attacks and defences are matches; the card before the battle says so

static func fits(order: Dictionary) -> bool:
	return str(order.get("type", "")) in ["take", "hold", "delay"]

static func vanguard(who: Dictionary) -> Dictionary:
	var out := {}
	for k in who:
		if int(who[k]) > 0:
			out[k] = ceili(int(who[k]) * VANGUARD)
	return out

static func classes(who: Dictionary) -> Dictionary:
	var out := {}
	for k in CLASSES:
		for i in int(who.get(k, 0)):
			for c in PAIRS if k == "recon" and i % 2 == 1 else CLASSES[k]:
				out[c] = int(out.get(c, 0)) + 1
	# One man in twelve can build: the commander of Defilade has no bases without them.
	var n := mini(int(out.get(RIFLEMAN, 0)) / 2, ceili(State.men_in(who) / 12.0))
	if n > 0:
		out[RIFLEMAN] -= n
		out[ENGINEER] = n
	return out

static func hulls(who: Dictionary, kit: int) -> Dictionary:
	var out := {}
	for k in HULLS[clampi(kit, 0, 1)]:
		if int(who.get(k, 0)) > 0:
			out[HULLS[clampi(kit, 0, 1)][k]] = int(who[k])
	return out

static func strength(who: Dictionary) -> float:
	return State.men_in(who) + HULL * (int(who.get("tank", 0)) + int(who.get("ifv", 0)) + int(who.get("artillery", 0)))

static func armies(w, b: Dictionary, f: String) -> Array:
	## [strength of f, strength of the other]: the whole armies that meet, not only who is drawn up. A home guard has no army: then the force on the field.
	var att: bool = b["attacker"] == f
	var out := []
	for x in [["attackers" if att else "defenders", "player"], ["defenders" if att else "attackers", "enemy"]]:
		var all := strength(State.available(w, b[x[0]]))
		out.append(maxf(1.0, all if all > 0.0 else strength(b.get("order", {}).get("force", {}).get(x[1], {}))))
	return out

static func tickets(has: Array) -> Array:
	return [0, 1].map(func(i): return roundf(CLOCK * clampf(has[i] / has[1 - i], 1.0, MOST)))

static func place(w, region: String, side := 0) -> String:
	## What the dice of a field are thrown for. An attack from another side meets the district at another end of it: Defilade itself always starts
	## the armies of a match at the same two edges. From the north it is the field a district had before it had sides.
	return "%s|%d" % [region, w.seed] if posmod(side, 4) == 0 else "%s|%d|%d" % [region, w.seed, posmod(side, 4)]

static func code(w, region: String, side := 0) -> String:
	## The field for Defilade's own map generator (world/map_gen.gd): always the same one for a district and a side of the attack, its colours by the season.
	## Biome, size - cities, towns - rivers, lowlands (in autumn only: with them a winter or desert code is no code), hills, woods - starts facing each other - seed.
	var r: Dictionary = w.regions[region]
	var t := str(r.get("terrain", "plains"))
	var dice: int = absi(hash(place(w, region, side)))
	var biome: String = "D" if t == "desert" else str(BIOME.get(Weather.new(w).ground(region), "A"))
	var towns := 5 if t == "urban" else 4 if t == "plains" else 3
	var letters := "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	var s := ""
	for i in 5:
		s += letters[(dice / int(pow(36, i))) % 36]
	return "%s2-%dC%dT-R%d%sH%dW%d-F-%s" % [biome, 1 if bool(r.get("city", false)) or t == "urban" else 0, towns, 1 if t == "marsh" or dice % 3 == 0 else 0, "L2" if biome == "A" else "",
		int(HILLS.get(t, 0)), int(WOODS.get(t, 0)), s]

static func plan(w, b: Dictionary, order: Dictionary, kits: Array, road := Callable()) -> Dictionary:
	var ours := str(b["player"])
	var theirs := str(b["defender"] if b["attacker"] == ours else b["attacker"])
	var sides := []
	var share := tickets(armies(w, b, ours))
	for x in [[ours, "player"], [theirs, "enemy"]]:
		var who: Dictionary = order["force"][x[1]]
		var purse: Dictionary = Purse.of(w, b, x[0], road, x[1])
		var behind: Dictionary = purse.get("behind", {})
		var first := vanguard(who)
		var rest := {"strike": int(purse.get("strikes", 0))}
		for k in ["tank", "ifv", "artillery"]:
			rest[k] = int(behind.get(k, 0)) + int(who.get(k, 0)) - int(first.get(k, 0))
		sides.append({"men": classes(first), "hulls": hulls(first, int(kits[sides.size()])), "pool": State.men_in(who) - State.men_in(first) + State.men_in(behind) + int(behind.get("fresh", 0)),
			"supply": Purse.points(w, x[0]) if w.factions.has(x[0]) else GUARD, "behind": rest, "tickets": share[sides.size()]})
	var side := int(order.get("side", 0))
	var field := code(w, str(b["region"]), side)
	var autumn: bool = field[0] == "A" and Weather.new(w).ground(str(b["region"])) == "autumn"       # the same field is green in summer
	var cfg := FIELDS.duplicate(true)
	cfg.merge({"mapgen": field, "map_seed": absi(hash(place(w, str(b["region"]), side))) % 1000000, "factions": kits, "style": STYLE[field[0]], "ai_general": GENERAL,
		"autumn": autumn, "real_autumn": autumn, "desert_map": field.begins_with("D")}, true)
	return {"cfg": cfg, "sides": sides, "holder": 1 if order["type"] == "take" else 0,
		"works": {"dug": int(order.get("field", {}).get("dug", 0)), "built": int(order.get("field", {}).get("built", 0))},
		"sky": str(order.get("field", {}).get("weather", "clear")), "hour": float(order.get("field", {}).get("hour", Weather.NOON))}

static func result(p: Dictionary, order: Dictionary, tally: Dictionary, how: Dictionary) -> Dictionary:
	## tally: {"BLUE": {came, left, wounded, caught, hulls {tank: [came, left]}, strikes (flown), supply (what is left of it)}, "RED": ...};  how: {outcome, why, seconds}
	var out := {"kind": "match", "mission": str(order.get("name", "")), "outcome": str(how.get("outcome", "lost")), "why": str(how.get("why", "")),
		"seconds": snappedf(float(how.get("seconds", 0.0)), 0.1), "objectives": [], "men_left": {}, "men_start": {}, "wounded": {}, "prisoners": {}, "gear": {}, "convoy": [0, 0],
		"units_left": {}, "groups_alive": {}, "required_done": how.get("outcome", "") == "won"}
	var i := 0
	for side in ["BLUE", "RED"]:
		var x: Dictionary = tally[side]
		var key: String = ["player", "enemy"][i]
		var sent: Dictionary = order["force"][key]
		out["men_start"][side] = int(x["came"])
		out["men_left"][side] = int(x["left"])
		out["wounded"][side] = int(x["wounded"])
		out["prisoners"][side] = int(x["caught"])
		out["gear"][side] = x["hulls"].duplicate(true)
		var more := {}
		var men := int(x["came"]) - State.men_in(sent)
		if men > 0:
			more["men"] = men
		for k in x["hulls"]:
			if int(x["hulls"][k][0]) > int(sent.get(k, 0)):
				more[k] = int(x["hulls"][k][0]) - int(sent.get(k, 0))
		var spent := {"more": more, "points": maxf(0.0, float(p["sides"][i]["supply"]) - float(x["supply"])), "strikes": int(x.get("strikes", 0))}
		if side == "BLUE":
			out.merge(spent)
		else:
			out["enemy"] = spent
		i += 1
	return out
