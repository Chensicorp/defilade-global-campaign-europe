extends RefCounted
## Defilade's own menu of a match (Esc, MENU) in a battle of the campaign: volume, graphics, keys and the way out are the game's. What would
## carry the player out of his campaign without telling it is taken off: a save of the game knows nothing of the map.

const Tx := preload("../core/gc_text.gd")
const OFF := ["SAVE GAME", "LOAD GAME", "TUTORIAL"]
const OUT := "QUIT TO MAIN MENU"

static func dress(menu: Node) -> int:
	## How many of the lines were found.
	var off := []
	var out := []
	for b in menu.find_children("*", "Button", true, false):
		if b.text in OFF:
			off.append(b)
		elif b.text == OUT:
			out.append(b)
	var again := func():
		for b in off:
			if is_instance_valid(b):
				b.visible = false
		for b in out:
			if is_instance_valid(b) and b.text == OUT:
				b.text = Tx.t("Withdraw the troops").to_upper()          # the words of our own button: it is the same way out
	again.call()
	if menu.has_signal("opened"):          # the game sets its lines anew every time it opens the menu
		menu.connect("opened", func():
			again.call()
			again.call_deferred())
	return off.size() + out.size()

static func is_open(game: Object) -> bool:
	var p = game.get("pause_menu") if game != null and "pause_menu" in game else null
	return is_instance_valid(p) and p.get("is_open") == true
