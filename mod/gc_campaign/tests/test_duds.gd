extends "res://tests/gc_test.gd"
## Shots with broken numbers (ui/gc_duds.gd).

class Shot extends Node3D:
	var _vel := Vector3(0, 0, 165)
	var shooter: Object = null

func test_only_a_broken_shot_is_taken_away() -> void:
	var o = load("res://ui/gc_duds.gd").new()
	var said := []
	o.tell = func(x): said.append(x)
	var good := Shot.new()
	var nowhere := Shot.new()
	nowhere.position = Vector3(NAN, 1, 2)
	var mad := Shot.new()
	mad._vel = Vector3(0, INF, 0)
	o.flying = [good, nowhere, mad]
	o._physics_process(0.03)
	eq([o.taken, said.size(), o.flying], [2, 2, [good]])
	eq([good.is_queued_for_deletion(), nowhere.is_queued_for_deletion(), mad.is_queued_for_deletion()], [false, true, true])
	good.free()
	o._physics_process(0.03)
	eq(o.flying, [], "whatever has burst is forgotten")
	o.free()
