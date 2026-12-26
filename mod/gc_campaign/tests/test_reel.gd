extends "res://tests/gc_test.gd"
## Clips filmed on the player's computer: the file, the picture for a moment, the sound, which clips are still missing.

const Reel := preload("res://core/gc_reel.gd")
const Film := preload("res://ui/gc_film.gd")
const Player := preload("res://ui/gc_strike_player.gd")
const Strikes := preload("res://core/gc_strikes.gd")

func _pcm(seconds: float, rate: int, stereo: bool) -> PackedByteArray:
	var out := PackedByteArray()
	var ch := 2 if stereo else 1
	out.resize(int(seconds * rate) * 2 * ch)
	for i in int(seconds * rate):
		for c in ch:
			out.encode_s16((i * ch + c) * 2, 1000 if i < rate else -1000)       # the first second is 1000, the rest -1000
	return out

func test_a_reel_comes_back_as_it_was() -> void:
	var img := Image.create(1600, 900, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.8, 0.2, 0.1))
	var can := Reel.shrink(img, Film.frame_of(img.get_size(), 900.0))
	var path := "user://test_clip.reel"
	check(Reel.write(path, {"times": PackedFloat32Array([0.0, 0.05]), "frames": [can, can], "length": 0.1, "rate": Reel.RATE, "sound": PackedByteArray()}))
	check(not FileAccess.file_exists(path + ".part"), "nothing half written stays")
	var d := Reel.read(path)
	eq(d["frames"].size(), 2)
	var back := Image.new()
	eq(back.load_webp_from_buffer(d["frames"][1]), OK)
	eq(back.get_size(), Reel.SIZE)
	check(absf(back.get_pixel(400, 200).r - 0.8) < 0.05, "the colour stays")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("not a clip at all")
	f.close()
	check(Reel.read(path).is_empty(), "a foreign file is no clip")
	DirAccess.remove_absolute(path)
	check(Reel.read(path).is_empty(), "no file, no clip")

func test_the_picture_of_a_moment() -> void:
	var times := PackedFloat32Array([0.02, 0.07, 0.6])
	for x in [[0.0, 0], [0.03, 0], [0.08, 1], [0.5, 1], [0.6, 2], [9.0, 2]]:
		eq(Reel.frame_at(times, x[0]), x[1], "at %.2f" % x[0])

func test_the_sound_is_cut_with_the_picture() -> void:
	for stereo in [true, false]:
		var s := Reel.sound(_pcm(2.0, 48000, stereo), 48000, stereo, 0.5, 2.5)
		eq(s.size(), 2 * 2 * Reel.RATE, "two seconds")
		eq(s.decode_s16(1000), 1000)
		eq(s.decode_s16(2 * Reel.RATE + 1000), -1000)
		eq(s.decode_s16(s.size() - 100), 0, "silence after the end of the tape")

func test_the_frame_leaves_the_line_out() -> void:
	for x in [[Vector2i(1600, 900), 900.0], [Vector2i(3840, 2160), 900.0], [Vector2i(2560, 1080), 900.0], [Vector2i(1280, 1024), 900.0]]:
		var r := Film.frame_of(x[0], x[1])
		check(Rect2i(Vector2i.ZERO, x[0]).encloses(r), "inside %s" % x[0])
		check(r.end.y <= x[0].y - int(Film.STRIP * x[0].y / x[1]), "above the line %s" % x[0])
		check(absf(float(r.size.x) / r.size.y - 16.0 / 9.0) < 0.02, "16:9 %s" % x[0])

func test_every_clip_a_strike_asks_for_can_be_filmed() -> void:
	for look in Film.LOOKS:
		var ids := Film.ids(look)
		eq(ids.size(), 16)
		for w in Strikes.WEAPONS:
			for scene in ["column", "village"]:
				for side in ["red", "blue"]:
					check(Strikes.clip_ids({"weapon": w, "scene": scene, "side": side, "look": look})[0] in ids, "%s %s %s" % [w, scene, side])

func test_a_filmed_clip_is_found_and_no_longer_missing() -> void:
	var id := "winter_shahed_village_blue"
	var had := FileAccess.file_exists(Reel.path_of(id))
	if had:
		return
	check(id in Film.missing("winter"))
	Reel.write(Reel.path_of(id), {"times": PackedFloat32Array([0.0]), "frames": [PackedByteArray([1])], "length": 0.1})
	check(not (id in Film.missing("winter")))
	eq(Player.find_clip("res://nowhere", {"weapon": "shahed", "scene": "village", "side": "blue", "look": "winter"}), Reel.path_of(id))
	check(Player.any_clip("res://nowhere"))
	DirAccess.remove_absolute(Reel.path_of(id))
	eq(Player.find_clip("res://nowhere", {"weapon": "shahed", "scene": "village", "side": "blue", "look": "winter"}), "")
