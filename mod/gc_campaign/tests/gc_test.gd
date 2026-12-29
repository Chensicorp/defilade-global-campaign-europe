extends RefCounted
## Base for core tests: tiny assertion helpers that report to the runner.

var runner = null
var kept := []          # campaigns a test holds only by a part of them (_new().sim.staff): a dropped campaign takes its simulation apart

func check(cond: bool, msg := "check failed") -> void:
	if not cond:
		runner.fail(msg)

func eq(a, b, msg := "") -> void:
	if a != b:
		runner.fail("%s expected %s, got %s" % [msg, str(b), str(a)])
