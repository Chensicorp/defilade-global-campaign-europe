extends Node
## Takes shots with broken numbers out of the air. Played in Defilade (Bakhmut, six battles): a blast whose place is not a number has no
## distance to anything, so game.gd apply_blast destroys every machine of both sides at once and leaves the men alone. Tried on purpose:
## one such call, nine machines of nine. Goes with the match, being a child of it.

const WEAPONS := "res://scripts/weapons/"

var flying := []
var taken := 0
var tell := Callable()

func watch(game: Node, say: Callable) -> void:
	tell = say
	process_physics_priority = -1000          # before the shots move and burst
	process_mode = Node.PROCESS_MODE_PAUSABLE
	game.child_entered_tree.connect(_somebody_came)
	game.add_child(self)

func _somebody_came(n: Node) -> void:
	var s = n.get_script()
	if n is Node3D and s is Script and s.resource_path.begins_with(WEAPONS):
		flying.append(n)

func _physics_process(_delta: float) -> void:
	for i in range(flying.size() - 1, -1, -1):
		var x = flying[i]
		if not is_instance_valid(x) or x.is_queued_for_deletion():
			flying.remove_at(i)
		elif broken(x):
			flying.remove_at(i)
			taken += 1
			if tell.is_valid():
				tell.call(_about(x))
			x.set_physics_process(false)          # it is freed only at the end of the frame and would still burst
			x.queue_free()

static func broken(x: Node3D) -> bool:
	if not x.position.is_finite():
		return true
	for k in ["_vel", "_dir"]:
		var v = x.get(k)
		if v is Vector3 and not v.is_finite():
			return true
	return false

func _about(x: Node3D) -> String:
	var by = x.get("shooter")
	var who := "nobody"
	if is_instance_valid(by) and by is Node3D:
		who = "kind %s at %s, dead %s, in a pit %s" % [by.get("kind"), by.position, by.get("dead"), by.get("pit") != null]
	return "a shot with broken numbers is gone: %s at %s, flies %s, ricochet %s, fired by %s" % [
		x.get_script().resource_path.get_file(), x.position, x.get("_vel"), x.get("_bounced"), who]
