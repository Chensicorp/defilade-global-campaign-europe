extends RefCounted
## What a battle in Defilade costs, for the reports that play a campaign without the game (staff_report.gd, player_report.gd).
## An estimate, not a measurement: a handful of real battles, 24.12.2026. Measured so far, men (dead and wounded) and machines:
##   defence won:  winner 11%, 12%, 19%, 21%, machines 35% and 75%;  a beaten wave on foot 40% and 87%
##   attack won by the player:  winner 56%, 58%, 65%, 90%, machines 53%, 55%, 60%, 78%;  loser 77%, 83%, 71%, 67%, machines 100%, 79%, 94%, 73%
##   attack won by the enemy:   winner 68%, machines 36%
##   losers in all: 40-100%, machines 39-100%
## New battles: change only the numbers below.
const MEN := {"defence won": [0.10, 0.30], "attack won": [0.45, 0.80], "attack lost": [0.40, 1.00], "defence lost": [0.65, 1.00]}
const MACHINES := {"defence won": [0.30, 0.75], "attack won": [0.35, 0.80], "attack lost": [0.40, 1.00], "defence lost": [0.70, 1.00]}
const WOUNDED := 0.35            # of the men lost: wounded; measured 34-42% for winners (once 67%), about a third for losers
const KINDS := ["tank", "ifv", "artillery"]

static func result(b: Dictionary, player: String, won: bool, rng: RandomNumberGenerator) -> Dictionary:
	## A BattleResult for submit_result(): those who were sent (the battle's order) and what became of them.
	var r := {"outcome": "won" if won else "lost", "men_start": {}, "men_left": {}, "wounded": {}, "units_left": {}, "gear": {}}
	for side in ["BLUE", "RED"]:
		var key := "player" if side == "BLUE" else "enemy"
		var attacks: bool = (b["attacker"] == player) == (side == "BLUE")
		var how := "%s %s" % ["attack" if attacks else "defence", "won" if won == (side == "BLUE") else "lost"]
		var men := maxi(1, int(b.get("order", {}).get("men", {}).get(key, 60)))
		var lost := clampi(roundi(men * rng.randf_range(MEN[how][0], MEN[how][1])), 0, men)
		r["men_start"][side] = men
		r["wounded"][side] = roundi(lost * WOUNDED)
		r["men_left"][side] = men - lost + int(r["wounded"][side])       # the wounded are alive
		r["gear"][side] = {}
		for k in KINDS:
			var n := int(b.get("order", {}).get("force", {}).get(key, {}).get(k, 0))
			if n > 0:
				r["gear"][side][k] = [n, n - clampi(roundi(n * rng.randf_range(MACHINES[how][0], MACHINES[how][1])), 0, n)]
	return r
