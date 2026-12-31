extends "res://tests/gc_test.gd"
## The curtain between the map and a battle (ui/gc_curtain.gd): it hangs until it is told, it can be read, it never hangs for good.

const Curtain := preload("res://ui/gc_curtain.gd")
const Tx := preload("res://core/gc_text.gd")

func _wait(c, sec: float) -> void:
	for i in int(sec * 10.0):
		c.pass_time(0.1)

func test_it_hangs_until_the_field_stands() -> void:
	var c = Curtain.new()
	check(not c.visible and not c.up, "nothing at first")
	c.going("Battle for Kakhovka: we hold", "Ukraine — Russia")
	check(c.visible and c.up, "it falls at once")
	_wait(c, 30.0)
	check(c.up, "it hangs while the field loads")
	var calm: String = c._more.text
	_wait(c, 40.0)
	check(c._more.text != calm, "after a minute it says that it takes longer")
	c.lift()
	_wait(c, 1.0)
	check(not c.visible and not c.up, "and goes away")
	c.back("Battle for Kakhovka: we hold")
	check(c.up and c._page.modulate.a == 1.0, "the next one is whole again")
	c.free()

func test_a_failure_can_be_read_and_nothing_hangs_for_good() -> void:
	var c = Curtain.new()
	c.no_battle("Raid on Kakhovka")
	_wait(c, 3.0)
	check(c.up, "a failure stays long enough to be read")
	_wait(c, 4.0)
	check(not c.visible, "then it goes by itself")
	var lost := [0]
	c.stuck.connect(func(): lost[0] += 1)
	for hang in [func(): c.going("x", ""), func(): c.back("x"), func(): c.no_field("x"), func(): c.filming(true), func(): c.filming(false)]:
		lost[0] = 0
		hang.call()
		_wait(c, Curtain.LIMIT + 2.0)
		check(lost[0] == 1 and not c.visible, "a curtain nobody takes down calls for help once and goes")
	c.free()

func test_every_word_of_it_is_translated() -> void:
	var was: String = Tx.lang
	var seen := {}
	for lang in ["ru", "en", "es", "uk"]:
		Tx.lang = lang
		var c = Curtain.new()
		var all := []
		for hang in [func(): c.going("", ""), func(): c.back(""), func(): c.no_field(""), func(): c.no_battle(""), func(): c.filming(true), func(): c.filming(false)]:
			hang.call()
			all += [c._line.text, c._more.text, c._slow]
		seen[lang] = all
		c.free()
	Tx.lang = was
	for lang in ["ru", "es", "uk"]:
		for i in seen["en"].size():
			check(seen["en"][i] == "" or seen[lang][i] != seen["en"][i], "%s: %s" % [lang, seen["en"][i]])

func test_the_menu_of_the_game_is_never_bare() -> void:
	## main.gd runs only inside Defilade: here it is read.
	var src := FileAccess.get_file_as_string("res://main.gd")
	var body := func(f: String) -> String: return src.get_slice("func " + f, 1).get_slice("\nfunc ", 0)
	var go: String = body.call("_fight_next")
	check(go.find("_curtain.going") > 0 and go.find("_curtain.going") < go.find("await") and go.find("await") < go.find("_begin_battle"), "drawn before Defilade stops to build the field")
	check(go.contains("no_battle"), "a battle that did not start is told")
	var leave: String = body.call("_leave_match")
	check(leave.find("_curtain.back") > 0 and leave.find("_curtain.back") < leave.find("_to_menu"), "drawn before the field goes")
	eq(src.count("_leave_match()"), 6, "every end of a battle goes this way: its definition, two of a match, three of a mission")
	check(body.call("_watch_match").contains("_curtain.lift()") and body.call("_watch_battle").contains("_curtain.lift()"), "off when the field stands")

func test_the_campaign_is_a_line_of_the_menu() -> void:
	const Door := preload("res://ui/gc_door.gd")
	var menu := Node.new()
	check(not Door.put(menu, "x", func(): pass), "another menu: the button in the corner stays")
	var page := Control.new()
	menu.add_child(page)
	var logo := TextureRect.new()
	logo.name = "MenuLogo"
	page.add_child(logo)
	var list := VBoxContainer.new()
	list.custom_minimum_size.x = 400
	page.add_child(list)
	var hit := [0, 0]
	for i in 3:
		var b := Button.new()
		b.text = "SINGLE PLAYER"
		b.pressed.connect(func(): hit[0] += 1)
		list.add_child(b)
	for i in 3:
		check(Door.put(menu, "GLOBAL CAMPAIGN: EUROPE", func(): hit[1] += 1), "in the menu")
	eq(list.get_child_count(), 4, "one line, however often it is looked for")
	eq(list.get_child(0).text, "GLOBAL CAMPAIGN: EUROPE")
	list.get_child(0).pressed.emit()
	eq(hit, [0, 1], "it opens the campaign and does nothing else")
	menu.free()

func test_the_menu_of_a_match_keeps_the_campaign_whole() -> void:
	const Pause := preload("res://ui/gc_pause.gd")
	var menu := Node.new()
	menu.add_user_signal("opened")
	var lines := {}
	for t in ["RESUME", "SAVE GAME", "LOAD GAME", "TUTORIAL", "FORFEIT", "QUIT TO MAIN MENU"]:
		var b := Button.new()
		b.text = t
		menu.add_child(b)
		lines[t] = b
	eq(Pause.dress(menu), 4)
	for i in 2:
		check(not lines["SAVE GAME"].visible and not lines["LOAD GAME"].visible and not lines["TUTORIAL"].visible, "nothing carries him out of the campaign")
		check(lines["RESUME"].visible and lines["FORFEIT"].visible and lines["QUIT TO MAIN MENU"].text != "QUIT TO MAIN MENU", "the way out says where it leads")
		lines["LOAD GAME"].visible = true          # the game shows its lines again
		lines["QUIT TO MAIN MENU"].text = "QUIT TO MAIN MENU"
		menu.emit_signal("opened")
	menu.free()

func test_the_last_screen_leads_to_the_map() -> void:
	const Verdict := preload("res://ui/gc_verdict.gd")
	check(not Verdict.dress(null), "no windows at all")
	var hud := Node.new()
	check(not Verdict.dress(hud), "no screen yet: the battle is left by the clock")
	var up: Node = hud
	for n in ["MatchEnd", "Result", "Choices"]:
		var x := Control.new()
		x.name = n
		up.add_child(x)
		up = x
	for n in ["Restart", "MainMenu", "ViewBattlefield"]:
		var b := Button.new()
		b.name = n
		b.text = n
		up.add_child(b)
	for node in hud.find_children("*", "", true, false):
		node.owner = null
	check(Verdict.dress(hud) and Verdict.dress(hud), "found, as often as it is asked")
	check(not up.get_node("Restart").visible and up.get_node("ViewBattlefield").visible, "no battle anew, the field can be looked at")
	check(up.get_node("MainMenu").text != "MainMenu", "the button says where it leads")
	hud.free()

func test_the_player_commands_unless_he_says_otherwise() -> void:
	## His words, 2026-12-30: in a battle he leads by himself, the officers only when he hands over; handing over by itself is for our test runs.
	var text := FileAccess.get_file_as_string("res://main.gd").replace("\r\n", "\n")
	check(text.contains("if not OS.has_environment(\"GC_TEST\") or not FileAccess.file_exists(p):"), "a file left behind does nothing in a player's game")
	eq(text.count("_auto = "), 2, "nothing else turns the automation on")
	check(text.contains("var watch := bool(_auto.get(\"officers\", not _auto.is_empty() or b.get(\"watch\", false)))"), "a match is watched if the card of this battle said so")
	check(text.contains("_take_command(not bool(_auto.get(\"officers\", not _auto.is_empty())))"), "a raid or an ambush begins under the player")
	var card := FileAccess.get_file_as_string("res://ui/gc_battle_card.gd").replace("\r\n", "\n")
	eq([card.count("b[\"watch\"] = true"), card.count("b.erase(\"watch\")")], [1, 2], "the choice belongs to one battle, and the other buttons take it back")
