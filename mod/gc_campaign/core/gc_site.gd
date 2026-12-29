extends RefCounted
## Where on the map of a region a battle is fought, and what the trenches there look like.
##
## Defilade lays out every battle map alike: a city of 176 m radius in the middle and four places for towns 560 m from it (measured in
## the game's own logs of 29 battles). One objective for all battles meant one field for all of them. So there are ten places, five plans of
## trenches and a mirror image; the region, the campaign and the side of the attack choose, and two battles in a row share a field.
##
## site = {"id", "at": [x, y] the objective on the map, "flip": the plan mirrored, "plan": name in PLANS}. A battle of an older save has
## none: the classical place at (1417, 1640) with the straight line.
## The plans are written as gc_battlefield.gd writes everything: about CENTRE, the enemy in the north.

const CENTRE := [1417, 1640]
## No generator code for Defilade (the match config's "mapgen"), whatever an order of an older save says. Without one it lays the field these
## places were measured on, 2.2 km wide. A code it understands gives another one: "W2-1C3T-..." was 1.5 km (674 to 2126), its towns anywhere,
## and an attack from the north started at y 420. Only winter and desert regions with a city had such codes; the others it did not
## understand, so they always got the right field.
const MAPGEN := ""
const CITY := [1400, 1400]
const CITY_CLEAR := 178.0        # metres from the middle of the city: nobody starts or stands ready in its streets
const LOW := 300.0               # the played field is 282 to 2518
const HIGH := 2500.0

const PLACES := {"N": [1400, 1100], "S": [1400, 1700], "E": [1700, 1400], "W": [1100, 1400], "EF": [1960, 1400], "WF": [840, 1400],
	"NW": [1120, 840], "NE": [1680, 840], "SW": [1120, 1960], "SE": [1680, 1960]}
## By the side of the attack (gc_layout.gd): the ways to these places do not lead through the city.
const FROM := [["N", "EF", "WF", "SW", "SE"], ["E", "NW", "NE", "SW", "SE"], ["S", "EF", "WF", "NW", "NE"], ["W", "NW", "NE", "SW", "SE"]]

## first: the trenches, second: the line behind them where they dug for long, wire: in front.
const PLANS := {
	"line": {"first": [[[1345, 1632], [1385, 1628], [1425, 1634], [1465, 1629], [1500, 1633]]],
		"second": [[[1360, 1662], [1400, 1659], [1440, 1663], [1480, 1660]]],
		"wire": [[[1350, 1598], [1420, 1596], [1490, 1600]]]},
	"arc": {"first": [[[1332, 1668], [1354, 1641], [1390, 1623], [1430, 1618], [1470, 1625], [1500, 1645], [1514, 1672]]],
		"second": [[[1385, 1666], [1420, 1660], [1460, 1666]]],
		"wire": [[[1335, 1608], [1388, 1588], [1440, 1584], [1500, 1598]]]},
	"posts": {"first": [[[1325, 1629], [1360, 1618], [1394, 1630]], [[1440, 1632], [1476, 1620], [1512, 1630]]],
		"second": [[[1380, 1664], [1420, 1660], [1460, 1665]]],
		"wire": [[[1325, 1594], [1395, 1590]], [[1440, 1592], [1510, 1594]]]},
	"outpost": {"first": [[[1395, 1591], [1425, 1584], [1457, 1591]], [[1345, 1642], [1385, 1638], [1425, 1644], [1465, 1639], [1500, 1642]]],
		"second": [[[1360, 1674], [1400, 1671], [1440, 1675], [1480, 1672]]],
		"wire": [[[1382, 1556], [1425, 1550], [1470, 1556]]]},
	"slant": {"first": [[[1338, 1604], [1380, 1617], [1420, 1634], [1460, 1652], [1496, 1672]]],
		"second": [[[1346, 1644], [1390, 1660], [1430, 1678]]],
		"wire": [[[1345, 1570], [1420, 1596], [1500, 1634]]]}}

const EDGE := [[0, -680], [0, -730], [383, -220], [-280, -120], [173, 150], [0, 200], [-150, -685], [150, -685]]      # from the objective: the start, the guns behind it, the side entry, the way round, the guns of the defence, the rear

static func choose(region: String, seed: int, side: int, battles := 0) -> Dictionary:
	## Every second battle from the same side moves on to another place.
	var n: int = absi(hash("%s|%d|%d|%d" % [region, seed, posmod(side, 4), battles / 2]))
	var fits := []
	for id in FROM[posmod(side, 4)]:
		for flip in [false, true]:
			if fit(PLACES[id], side, flip):
				fits.append([id, flip])
	var x: Array = fits[n % fits.size()]
	return {"id": x[0], "at": PLACES[x[0]].duplicate(), "flip": x[1], "plan": PLANS.keys()[(n / 97) % PLANS.size()]}

static func fit(at: Array, side: int, flip: bool) -> bool:
	## Whether everything of the battle lies on the map and nobody starts in the streets of the city.
	for p in EDGE:
		var q := spot([CENTRE[0] + p[0], CENTRE[1] + p[1]], side, {"at": at, "flip": flip})
		if q[0] < LOW or q[0] > HIGH or q[1] < LOW or q[1] > HIGH:
			return false
		if p != EDGE[5] and Vector2(q[0], q[1]).distance_to(Vector2(CITY[0], CITY[1])) < CITY_CLEAR:
			return false
	return true

static func spot(p: Array, side: int, site := {}) -> Array:
	## A point of the northern plan as it lies on the map; the map's y grows to the south.
	var v := Vector2(p[0] - CENTRE[0], p[1] - CENTRE[1])
	if site.get("flip", false):
		v.x = -v.x
	for i in posmod(side, 4):
		v = Vector2(-v.y, v.x)
	var at: Array = site.get("at", CENTRE)
	return [at[0] + v.x, at[1] + v.y]

static func gate(order: Dictionary) -> Array:
	## Where whoever we call comes onto the field: behind our own men. Defilade has one gate for each side, wherever the battle lies: an
	## attack from the north got its carriers from the south, one by one through the trenches of the enemy (Volnovakha, four of four burnt).
	var side := int(order.get("side", 0))
	var site: Dictionary = order.get("site", {})
	if str(order.get("type", "hold")) == "take":
		return spot([CENTRE[0], CENTRE[1] - 730], side, site)
	var out := spot([CENTRE[0], CENTRE[1] + 200], side, site)
	for far in [700, 600, 500, 400, 300]:
		var q := spot([CENTRE[0], CENTRE[1] + far], side, site)
		if q[0] >= LOW and q[0] <= HIGH and q[1] >= LOW and q[1] <= HIGH and Vector2(q[0], q[1]).distance_to(Vector2(CITY[0], CITY[1])) >= CITY_CLEAR:
			return q
	return out

static func same(a: Dictionary, b: Dictionary) -> bool:
	## Whether a trench dug at one site lies on the other.
	return str(a.get("id", "")) == str(b.get("id", ""))

static func plan(site: Dictionary) -> Dictionary:
	return PLANS.get(str(site.get("plan", "line")), PLANS["line"])

static func along(lines: Array, share: float) -> Array:
	## The place at `share` of the whole length of the trenches, one after the other.
	var whole := 0.0
	for l in lines:
		for i in range(1, l.size()):
			whole += _v(l[i - 1]).distance_to(_v(l[i]))
	var left := clampf(share, 0.0, 1.0) * whole
	for l in lines:
		for i in range(1, l.size()):
			var d := _v(l[i - 1]).distance_to(_v(l[i]))
			if left <= d:
				var p := _v(l[i - 1]).lerp(_v(l[i]), left / d)
				return [snappedf(p.x, 0.1), snappedf(p.y, 0.1)]
			left -= d
	return lines[-1][-1].duplicate()

static func behind(lines: Array, x: float) -> float:
	## The y of the trench that lies farthest back at this x.
	var y := -INF
	var ends := -INF
	for l in lines:
		for i in range(1, l.size()):
			if x >= l[i - 1][0] and x <= l[i][0]:
				y = maxf(y, lerpf(l[i - 1][1], l[i][1], inverse_lerp(l[i - 1][0], l[i][0], x)))
		ends = maxf(ends, maxf(l[0][1], l[-1][1]))
	return y if y > -INF else ends

static func end(lines: Array) -> Array:
	## The eastern end of the trenches.
	var out: Array = lines[0][-1]
	for l in lines:
		if l[-1][0] > out[0]:
			out = l[-1]
	return out

static func _v(p: Array) -> Vector2:
	return Vector2(p[0], p[1])
