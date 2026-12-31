extends RefCounted
## Defilade's own last screen of a match (VICTORY, DEFEAT) in a battle of the campaign. The player leaves it when he wants, and it says where to.

const Tx := preload("../core/gc_text.gd")
const GOLD := Color(0.93, 0.76, 0.42)

static func dress(hud) -> bool:
	## false: the screen is not there (yet), or this version of Defilade has another one.
	if not hud is Node:
		return false
	var result = hud.find_child("Result", true, false)
	var row = result.find_child("Choices", true, false) if result != null else null
	var out = row.find_child("MainMenu", true, false) if row != null else null
	if not out is Button:
		return false
	var again = row.find_child("Restart", true, false)      # the battle is booked, there is no other one
	if again is Control:
		again.visible = false
	var text := Tx.pick("Вернуться на карту кампании", "Return to the campaign map").to_upper()
	if out.text != text:
		out.text = text
		out.add_theme_color_override("font_color", GOLD)
	return true
