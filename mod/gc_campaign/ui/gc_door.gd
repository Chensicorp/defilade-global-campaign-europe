extends RefCounted
## The line of the campaign in Defilade's main menu: over SINGLE PLAYER, in the menu's own letters. It belongs to the menu, so it goes and comes with it.

const ROW := "GlobalCampaign"
const GOLD := Color(0.93, 0.76, 0.42)

static func put(menu: Node, text: String, open: Callable) -> bool:
	## false: this version of Defilade has another menu, the button in the corner stays.
	var logo = menu.find_child("MenuLogo", true, false)
	if logo == null:
		return false
	for list in logo.get_parent().get_children():
		if not list is VBoxContainer or list.get_child_count() == 0:
			continue
		var row = list.get_node_or_null(ROW)
		if row == null:
			var first = list.get_child(0)
			if not first is Button:
				continue
			row = first.duplicate(0)          # its look without what it does
			row.name = ROW
			row.focus_mode = Control.FOCUS_NONE
			for state in ["font_color", "font_hover_color", "font_pressed_color"]:
				row.add_theme_color_override(state, GOLD if state == "font_color" else GOLD.lightened(0.4))
			row.pressed.connect(open)
			list.add_child(row)
			list.move_child(row, 0)
		if row.text != text:
			row.text = text
			_fit(row, first_width(list))
		return true
	return false

static func first_width(list: Control) -> float:
	return maxf(list.size.x, list.custom_minimum_size.x)

static func _fit(row: Button, width: float) -> void:
	## A long name must not make the whole menu wider.
	row.remove_theme_font_size_override("font_size")
	var size := row.get_theme_font_size("font_size")
	var like = row.get_parent().get_child(1) if row.get_parent().get_child_count() > 1 else null
	if like is Button:
		size = like.get_theme_font_size("font_size")
	while true:
		row.add_theme_font_size_override("font_size", size)
		if size <= 12 or width <= 0.0 or row.get_combined_minimum_size().x <= width:
			return
		size -= 1
