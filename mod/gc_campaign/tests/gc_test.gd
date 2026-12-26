extends RefCounted
## Base for core tests: tiny assertion helpers that report to the runner.

var runner = null

func check(cond: bool, msg := "check failed") -> void:
	if not cond:
		runner.fail(msg)

func eq(a, b, msg := "") -> void:
	if a != b:
		runner.fail("%s expected %s, got %s" % [msg, str(b), str(a)])
