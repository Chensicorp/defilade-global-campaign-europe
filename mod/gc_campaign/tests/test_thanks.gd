extends "res://tests/gc_test.gd"
## The request for an opinion of the mod (ui/gc_thanks.gd): once, after a battle won in Defilade, and the browser opens only by a click.

const Thanks := preload("res://ui/gc_thanks.gd")
const Tx := preload("res://core/gc_text.gd")

func test_the_request_comes_once_after_a_won_battle() -> void:
	var cfg: String = Tx.cfg
	var browser: Callable = Thanks.browser
	Tx.cfg = "user://test_thanks.cfg"
	var opened := []
	Thanks.browser = func(url): opened.append(url)
	for how in ["_go", "_off"]:
		DirAccess.remove_absolute(Tx.cfg)
		var card = Thanks.new()
		card.sync(true)
		check(not card.visible, "nothing is won yet")
		Thanks.fought(false)
		card.sync(true)
		check(not card.visible, "a lost battle asks for nothing")
		Thanks.fought(true)
		card.sync(false)
		check(not card.visible, "the corner is taken: it waits")
		card.sync(true)
		check(card.visible, "after the first won battle")
		check(opened.is_empty(), "nothing opens by itself")
		card.get(how).pressed.emit()
		check(not card.visible, "closed")
		eq(opened, [Thanks.PAGE] if how == "_go" else [], how)
		opened.clear()
		card.free()
		Thanks.fought(true)            # another battle, another start of the game: the setting is read from the file
		card = Thanks.new()
		card.sync(true)
		check(not card.visible, "never again")
		card.free()
	DirAccess.remove_absolute(Tx.cfg)
	Tx.cfg = cfg
	Thanks.browser = browser

func test_nobody_is_asked_for_an_endorsement() -> void:
	## The rules of Nexus forbid it (help.nexusmods.com/article/28-file-submission-guidelines).
	var was: String = Tx.lang
	var cfg: String = Tx.cfg
	Tx.cfg = "user://test_thanks.cfg"
	Tx.keep(Thanks.KEY, "due")
	for l in Tx.LANGS:
		Tx.lang = l
		var card = Thanks.new()
		card.sync(true)
		var said: String = card._words.text + card._go.text
		check(card._words.text != "" and RegEx.create_from_string("(?i)endors|donat|лайк|вподоб|apoy|донат").search(said) == null, said)
		card.free()
	DirAccess.remove_absolute(Tx.cfg)
	Tx.cfg = cfg
	Tx.lang = was

func test_the_game_tells_of_a_battle_won_by_hand() -> void:
	## Only a result from the field counts: battles left to the staff go another way (auto_resolve_pending).
	var src := FileAccess.get_file_as_string("res://main.gd")
	var book := src.get_slice("func _book_battle", 1).get_slice("\nfunc ", 0)
	check(book.contains("gc_thanks.gd") and book.find("auto_resolve_pending") < book.find("gc_thanks.gd"), "main.gd tells the request")
