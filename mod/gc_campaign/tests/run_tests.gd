extends SceneTree
## Headless test runner: godot --headless --path mod/gc_campaign --script res://tests/run_tests.gd
## One file only: add  -- test_sim.gd  (tools/run_core_tests.py runs the files side by side).
## Runs every test_* method of every tests/test_*.gd file. Exit code 0 when all pass.

const Tx := preload("res://core/gc_text.gd")

var failures := 0
var passed := 0
var current := ""

func _init() -> void:
	var files := DirAccess.get_files_at("res://tests")
	files.sort()
	var only := OS.get_cmdline_user_args()
	for f in files:
		if not only.is_empty() and not (f in only):
			continue
		if f.begins_with("test_") and f.ends_with(".gd"):
			_run_file("res://tests/" + f)
	print("\n%d passed, %d failed" % [passed, failures])
	quit(1 if failures > 0 else 0)

func _run_file(path: String) -> void:
	var scr = load(path)
	if scr == null:
		failures += 1
		print("FAIL load " + path)
		return
	for m in scr.get_script_method_list():
		var n: String = m["name"]
		if not n.begins_with("test_"):
			continue
		Tx.lang = "ru"       # the tests read the Russian texts unless they switch; the player starts in English (test_lang.gd)
		var t = scr.new()
		t.set("runner", self)
		current = path.get_file() + ":" + n
		var before := failures
		t.call(n)
		if failures == before:
			passed += 1
			print("ok   " + current)

func fail(msg: String) -> void:
	failures += 1
	print("FAIL %s: %s" % [current, msg])
