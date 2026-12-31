extends Control
## Strategic map. With data/<scenario>/geometry.json (real borders from Natural Earth, tools/map_build.py)
## regions are drawn as their true shapes over a sea, with lakes and the land outside the campaign in grey.
## Without it (old two-bloc scenario) each region is a Voronoi cell around its centre.
## Borders between owners are drawn as the front; armies as counters with their men, every army of the player by itself.
## Left click: a counter (Shift adds another one) or a region. Right click: an order to go there. Right drag and wheel: the view.

signal region_clicked(id: String)
signal region_hovered(id: String)
signal army_clicked(id: String, more: bool)
signal region_ordered(id: String)
signal legend_moved

const Tx := preload("../core/gc_text.gd")
const Say := preload("gc_say.gd")
const LON_SQUASH := 0.66         # cos(~49°): equirectangular map with true proportions mid-Europe
const MAX_ZOOM := 24.0           # a single district fills the map
const CELL_REACH := 4.0          # cell radius in degrees around a centre (keeps coasts round)
const NEUTRAL := Color(0.42, 0.42, 0.38)
const SEA := Color(0.07, 0.10, 0.14)
const BORDER := Color(0.0, 0.0, 0.0, 0.55)

var campaign = null              # gc_campaign.gd
var selected := ""
var hovered := ""
var picked := []                 # ids of the armies in hand
var preview := {}                # where they would go: {from, to, path, attack}, while the mouse is over a region
var front := []                  # districts of the front that is shown in blue
var font: Font = null
var _cells := {}                 # region id -> PackedVector2Array (screen space)
var _cells_size := Vector2.ZERO
var show_links := false          # debug: draw the adjacency graph
var zoom := 1.0                  # 1 = whole map; mouse wheel zooms around the cursor
var center := Vector2.INF        # lon/lat at the middle of the view (INF = middle of the data)
var _bounds := Rect2()           # lon/lat box of all region centres
var _drag_from := Vector2.INF
var _press_at := Vector2.INF       # where the right button went down: a click there is an order, a drag moves the view
var _view_key := ""
var fill_alpha := 0.25           # country colours over the terrain basemap (COLOURS button cycles it)
const FILL_LEVELS := [0.25, 0.45, 0.65, 1.0]
var _basemap: Texture2D = null
var _basemap_bounds := Rect2()     # lon/lat: position = (lon0, lat0), size = (dlon, dlat)
var show_roads := true            # Roads button: railways, highways and ports (data/world2026/infra.json)
var _infra := {}                   # kind -> PackedVector2Array of segment pairs (lon/lat); "ports" -> Array
var legend_open := false        # the legend folds into a small button (bottom left)
var _geo := {}                   # loaded geometry: regions/meshes/edges/coast/outside/lakes (lon/lat)
var _geo_path := ""
const LAND_OUT := Color(0.20, 0.21, 0.20)
const LAKE := Color(0.09, 0.13, 0.18)

func _ready() -> void:
	font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(func(): _cells_size = Vector2.ZERO)

# ------------------------------------------------------------------ geometry

func _data_bounds() -> Rect2:
	if _bounds.size != Vector2.ZERO:
		return _bounds
	if _load_geo():
		var first := true
		for id in _geo["boxes"]:
			_bounds = _geo["boxes"][id] if first else _bounds.merge(_geo["boxes"][id])
			first = false
		_bounds = _bounds.grow(0.5)
		return _bounds
	var first := true
	for id in campaign.world.regions:
		var ll: Array = campaign.world.regions[id].get("lonlat", [0, 50])
		var p := Vector2(float(ll[0]), float(ll[1]))
		if first:
			_bounds = Rect2(p, Vector2.ZERO)
			first = false
		else:
			_bounds = _bounds.expand(p)
	_bounds = _bounds.grow(CELL_REACH * 0.8)
	return _bounds

func _scale() -> float:
	var b := _data_bounds()
	var sx := (size.x - 20.0) / (b.size.x * LON_SQUASH)
	var sy := (size.y - 20.0) / b.size.y
	return minf(sx, sy) * zoom

func _centre() -> Vector2:
	return _data_bounds().get_center() if center == Vector2.INF else center

func pos_of(id: String) -> Vector2:
	var ll: Array = campaign.world.regions[id].get("lonlat", [0, 50])
	return _ll_to_px(float(ll[0]), float(ll[1]))

func _xform() -> Transform2D:
	## lon/lat -> screen, the same mapping as _ll_to_px.
	var k := _scale()
	var c := _centre()
	return Transform2D(Vector2(k * LON_SQUASH, 0), Vector2(0, -k), size * 0.5 + Vector2(-c.x * k * LON_SQUASH, c.y * k))

func _ll_to_px(lon: float, lat: float) -> Vector2:
	var k := _scale()
	var c := _centre()
	return size * 0.5 + Vector2((lon - c.x) * k * LON_SQUASH, (c.y - lat) * k)

func _px_to_ll(p: Vector2) -> Vector2:
	var k := _scale()
	var c := _centre()
	var d := (p - size * 0.5) / k
	return Vector2(c.x + d.x / LON_SQUASH, c.y - d.y)

func show_land(f: String) -> void:
	## The view on the side's armies and capital, so that a new player sees his own land and not the whole continent.
	## At war only the armies of the longest front count: the rear of Russia reaches the Urals.
	reset_view()
	var spots: Array = campaign.world.armies_of(f).map(func(a): return a["region"])
	var by_foe := {}             # enemy -> places of ours beside his land; a rising in the rear is a short front
	for r in spots:
		var foes := {}
		for n in campaign.world.regions[r]["neighbors"]:
			var o := str(campaign.world.regions[n]["owner"])
			if o != "" and campaign.world.at_war(o, f):
				foes[o] = true
		for o in foes:
			by_foe[o] = by_foe.get(o, []) + [r]
	var near := []
	for o in by_foe:
		if by_foe[o].size() > near.size():
			near = by_foe[o]
	if not near.is_empty():
		spots = near
	var cap := str(campaign.world.factions.get(f, {}).get("capital", ""))
	if campaign.world.regions.has(cap):
		spots.append(cap)
	if spots.is_empty():
		return
	var b := Rect2()
	for i in spots.size():
		var ll: Array = campaign.world.regions[spots[i]].get("lonlat", [0, 50])
		var p := Vector2(float(ll[0]), float(ll[1]))
		b = Rect2(p, Vector2.ZERO) if i == 0 else b.expand(p)
	b = b.grow(1.2)
	b = Rect2(b.position - Vector2(0, b.size.y * 0.12), b.size * Vector2(1.0, 1.12))      # the south a little higher: the bar and the notes lie on the lower edge
	zoom = 1.0
	if size.x > 100.0 and size.y > 100.0:          # as close as the whole front allows: the counters of neighbours must not lie on each other
		zoom = clampf(minf(size.x / (b.size.x * LON_SQUASH), size.y / b.size.y) / _scale(), 1.0, 9.0)
	center = b.get_center()

func look_at_region(id: String) -> void:
	var ll: Array = campaign.world.regions[id].get("lonlat", [0, 50])
	zoom = maxf(zoom, 4.0)
	center = Vector2(float(ll[0]), float(ll[1]))
	queue_redraw()

func reset_view() -> void:
	_bounds = Rect2()
	zoom = 1.0
	center = Vector2.INF
	_cells_size = Vector2.ZERO
	queue_redraw()

func _disc(c: Vector2, r: float, n := 28) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in n:
		p.append(c + Vector2.from_angle(TAU * i / n) * r)
	return p

func _half_plane(a: Vector2, b: Vector2, big: float) -> PackedVector2Array:
	## Polygon covering the side of the bisector of a-b that contains a.
	var mid := (a + b) * 0.5
	var n := (a - b).normalized()
	var t := Vector2(-n.y, n.x)
	return PackedVector2Array([mid + t * big, mid + t * big + n * big, mid - t * big + n * big, mid - t * big])

func _build_cells() -> void:
	_cells = {}
	_cells_size = size
	var w = campaign.world
	var reach := CELL_REACH * _scale()
	var big := maxf(size.x, size.y) * 4.0
	for id in w.regions:
		var c := pos_of(id)
		var cell := _disc(c, reach)
		for other in w.regions:
			if other == id:
				continue
			var o := pos_of(other)
			if o.distance_to(c) > reach * 2.2:
				continue
			var cut := Geometry2D.intersect_polygons(cell, _half_plane(c, o, big))
			if cut.is_empty():
				cell = PackedVector2Array()
				break
			cell = cut[0]
		_cells[id] = cell

# ------------------------------------------------------------------ drawing

# ------------------------------------------------------------------ real geometry

static func _flat(a: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(a.size() / 2)
	for i in out.size():
		out[i] = Vector2(float(a[2 * i]), float(a[2 * i + 1]))
	return out

static func _simple_parts(poly: PackedVector2Array) -> Array:
	## A ring that touches itself after simplification cannot be triangulated as is: let Clipper
	## (merge with itself) split it into simple outer rings.
	if not Geometry2D.triangulate_polygon(poly).is_empty():
		return [poly]
	var rev := poly.duplicate()
	rev.reverse()
	if not Geometry2D.triangulate_polygon(rev).is_empty():
		return [rev]
	var out := []
	for part in Geometry2D.merge_polygons(poly, poly):
		if not Geometry2D.is_polygon_clockwise(part) and not Geometry2D.triangulate_polygon(part).is_empty():
			out.append(part)
	if out.is_empty():
		for part in Geometry2D.merge_polygons(rev, rev) + Geometry2D.merge_polygons(poly, poly):
			if not Geometry2D.triangulate_polygon(part).is_empty():
				out.append(part)
	return out if not out.is_empty() else _without_a_corner(poly)

static func _without_a_corner(poly: PackedVector2Array) -> Array:
	## A few districts defeat all of that because of one corner lying on another border line. Without that corner they are painted
	## like the rest; the border itself is drawn from the edges and stays exact.
	for far in [1, 2]:
		for i in poly.size():
			var p := poly.duplicate()
			for k in far:
				p.remove_at(i % p.size())
			if p.size() >= 3 and not Geometry2D.triangulate_polygon(p).is_empty():
				return [p]
	return []

static func _mesh(polys: Array) -> ArrayMesh:
	## One mesh for a list of lon/lat polygons (triangulated once, coloured at draw time).
	var verts := PackedVector2Array()
	var idx := PackedInt32Array()
	for poly in polys:
		for part in _simple_parts(poly):
			var tri := Geometry2D.triangulate_polygon(part)
			var base := verts.size()
			verts.append_array(part)
			for t in tri:
				idx.append(base + t)
	var m := ArrayMesh.new()
	if idx.is_empty():
		return m
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _load_basemap(dir: String) -> void:
	## Natural Earth terrain raster (basemap.json + basemap.jpg), drawn under semi-transparent countries.
	_basemap = null
	var meta_path := dir.path_join("basemap.json")
	if not FileAccess.file_exists(meta_path):
		return
	var m = JSON.parse_string(FileAccess.get_file_as_string(meta_path))
	if not (m is Dictionary):
		return
	var img := Image.load_from_file(ProjectSettings.globalize_path(dir.path_join(str(m.get("file", "basemap.jpg")))))
	if img == null or img.is_empty():
		return
	img.generate_mipmaps()
	_basemap = ImageTexture.create_from_image(img)
	var b: Array = m["bounds"]
	_basemap_bounds = Rect2(float(b[0]), float(b[1]), float(b[2]) - float(b[0]), float(b[3]) - float(b[1]))
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

func _load_infra(dir: String) -> void:
	_infra = {}
	var path := dir.path_join("infra.json")
	if not FileAccess.file_exists(path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (d is Dictionary):
		return
	for kind in ["rail", "roads_major", "roads"]:
		var pairs := PackedVector2Array()
		for line in d.get(kind, []):
			for i in range(0, line.size() - 2, 2):
				pairs.append(Vector2(line[i], line[i + 1]))
				pairs.append(Vector2(line[i + 2], line[i + 3]))
		_infra[kind] = pairs
	_infra["ports"] = d.get("ports", [])

func _draw_infra(t: Transform2D) -> void:
	if not show_roads or _infra.is_empty():
		return
	var k := _scale()
	if k < 14.0:
		return
	# Zooming in adds detail step by step: highways, then railways, then the other roads.
	var fade := clampf((k - 14.0) / 8.0, 0.0, 1.0)
	if k > 24.0:
		draw_multiline(t * _infra["rail"], Color(0.18, 0.16, 0.16, 0.55 * clampf((k - 24.0) / 8.0, 0.0, 1.0)), 1.0)
	if k > 34.0:
		draw_multiline(t * _infra["roads"], Color(0.95, 0.85, 0.55, 0.55 * clampf((k - 34.0) / 10.0, 0.0, 1.0)), 1.0)
	draw_multiline(t * _infra["roads_major"], Color(0.85, 0.45, 0.15, 0.7 * fade), 1.6 if k > 30.0 else 1.1)
	if k > 24.0:
		for p in _infra["ports"]:
			var c := t * Vector2(p[0], p[1])
			if c.x > -5 and c.y > -5 and c.x < size.x + 5 and c.y < size.y + 5:
				draw_circle(c, 3.0, Color(0.1, 0.25, 0.6, 0.9 * fade))
				draw_circle(c, 1.5, Color(1, 1, 1, 0.9 * fade))

func has_basemap() -> bool:
	return _basemap != null

func cycle_fill() -> float:
	var i := FILL_LEVELS.find(fill_alpha)
	fill_alpha = FILL_LEVELS[(i + 1) % FILL_LEVELS.size()]
	queue_redraw()
	return fill_alpha

func _load_geo() -> bool:
	if campaign == null or campaign.world.data_dir == "":
		return false
	var path: String = campaign.world.data_dir.path_join("geometry.json")
	if path == _geo_path:
		return not _geo.is_empty()
	_geo_path = path
	_geo = {}
	_load_basemap(campaign.world.data_dir)
	_load_infra(campaign.world.data_dir)
	if not FileAccess.file_exists(path):
		return false
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (d is Dictionary):
		return false
	var polys := {}
	var meshes := {}
	var boxes := {}
	for id in d["regions"]:
		var list := []
		var box := Rect2()
		for ring in d["regions"][id]:
			var pv := _flat(ring)
			list.append(pv)
			for p in pv:
				box = Rect2(p, Vector2.ZERO) if box.size == Vector2.ZERO and box.position == Vector2.ZERO else box.expand(p)
		polys[id] = list
		boxes[id] = box
		meshes[id] = _mesh(list)
	var edges := {}
	for k in d["edges"]:
		edges[k] = _flat(d["edges"][k])
	var coast := {}
	for k in d["coast"]:
		coast[k] = _flat(d["coast"][k])
	var outside := []
	for ring in d.get("outside", []):
		outside.append(_flat(ring))
	var lakes := []
	for ring in d.get("lakes", []):
		lakes.append(_flat(ring))
	_geo = {"polys": polys, "meshes": meshes, "boxes": boxes, "edges": edges, "coast": coast,
		"outside": _mesh(outside), "lakes": _mesh(lakes)}
	return true

func _draw_geo() -> void:
	var w = campaign.world
	var t := _xform()
	var terrain := _basemap != null
	var view := Rect2(_px_to_ll(Vector2(0, size.y)), Vector2.ZERO).expand(_px_to_ll(Vector2(size.x, 0)))
	if terrain:
		# Terrain and fills live in child layers drawn behind this control: the fills sit in a CanvasGroup,
		# so overlapping rings (enclaves) do not double their transparency.
		_layers(true)
		_bg.queue_redraw()
		_fills.queue_redraw()
		_group.self_modulate = Color(1, 1, 1, fill_alpha)
	else:
		_layers(false)
		draw_rect(Rect2(Vector2.ZERO, size), SEA)
		draw_set_transform_matrix(t)
		draw_mesh(_geo["outside"], null, Transform2D.IDENTITY, LAND_OUT)
		_draw_fill_meshes(self, view)
		draw_mesh(_geo["lakes"], null, Transform2D.IDENTITY, LAKE)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	_draw_infra(t)
	# Coasts, region borders, country borders, fronts (screen space keeps line widths in pixels).
	for id in _geo["coast"]:
		if view.intersects(_geo["boxes"].get(id, Rect2())):
			draw_multiline(t * _geo["coast"][id], Color(0.02, 0.03, 0.05, 0.45 if terrain else 0.9), 1.0)
	var fronts := []
	for k in _geo["edges"]:
		var ab: PackedStringArray = k.split("|")
		var oa: String = w.regions[ab[0]]["owner"]
		var ob: String = w.regions[ab[1]]["owner"]
		var seg: PackedVector2Array = t * _geo["edges"][k]
		if oa != ob and w.at_war(oa, ob):
			fronts.append(seg)
		elif oa != ob:
			draw_multiline(seg, Color(0.02, 0.02, 0.02, 0.95), 2.2)
		elif w.regions[ab[0]].get("country", "") != w.regions[ab[1]].get("country", ""):
			draw_multiline(seg, Color(0.0, 0.0, 0.0, 0.55), 1.2)   # old border inside one owner's land
		elif w.regions[ab[0]].has("area") and w.regions[ab[1]].has("area"):
			# Districts: browner and wider than a railway, the line between two old regions wider still.
			if _scale() > 14.0:
				draw_multiline(seg, Color(0.30, 0.10, 0.03, 0.75), 2.2 if w.regions[ab[0]]["area"] != w.regions[ab[1]]["area"] else 1.5)
		elif _scale() > 14.0:
			draw_multiline(seg, Color(0.0, 0.0, 0.0, 0.35), 1.0)
	for seg in fronts:
		draw_multiline(seg, Color(1.0, 0.3, 0.12), 3.5)
	# Movements (risings, separatists, insurgents): their land is outlined in their colour and named, so a
	# side born mid-game stands out at once at any fill strength.
	for k in _geo["edges"]:
		var ab: PackedStringArray = k.split("|")
		for id in ab:
			if w.regions.has(id) and _is_movement(w.regions[id]["owner"]):
				draw_multiline(t * _geo["edges"][k], colour_of(w.regions[id]["owner"]).lightened(0.25), 2.5)
	for id in _geo["coast"]:
		if w.regions.has(id) and _is_movement(w.regions[id]["owner"]):
			draw_multiline(t * _geo["coast"][id], colour_of(w.regions[id]["owner"]).lightened(0.25), 2.5)
	var font := get_theme_default_font()
	# Smouldering hotspots (underground, riots): a small warning mark in the region.
	if _scale() > 13.0:
		for h in w.hotspots:
			var hr := str(h.get("region", ""))
			if int(h.get("level", 1)) >= 3 or not w.regions.has(hr) or _is_movement(w.regions[hr]["owner"]):
				continue
			var hp := pos_of(hr) + Vector2(18, -18)
			var hc := Color(1.0, 0.55, 0.1) if int(h["level"]) == 2 else Color(1.0, 0.85, 0.3)
			draw_colored_polygon(PackedVector2Array([hp + Vector2(0, -7), hp + Vector2(7, 5), hp + Vector2(-7, 5)]), Color(0, 0, 0, 0.7))
			draw_colored_polygon(PackedVector2Array([hp + Vector2(0, -5), hp + Vector2(5, 4), hp + Vector2(-5, 4)]), hc)
	if not front.is_empty():
		for k in _geo["edges"]:
			var ab: PackedStringArray = k.split("|")
			if (ab[0] in front) != (ab[1] in front):
				draw_multiline(t * _geo["edges"][k], Color(0.35, 0.65, 1.0, 0.9), 3.0)
	if selected != "" and _geo["polys"].has(selected):
		for k in _geo["edges"]:
			if k.begins_with(selected + "|") or k.ends_with("|" + selected):
				draw_multiline(t * _geo["edges"][k], Color.WHITE, 2.5)
		if _geo["coast"].has(selected):
			draw_multiline(t * _geo["coast"][selected], Color.WHITE, 2.5)

func _is_movement(f: String) -> bool:
	var w = campaign.world
	return w.factions.has(f) and str(w.factions[f].get("movement", "")) != ""

func _region_colour(id: String) -> Color:
	var w = campaign.world
	var r: Dictionary = w.regions[id]
	var col := colour_of(r["owner"])
	if not r.get("supplied", true):
		col = col.darkened(0.5)
	if int(r.get("unrest", 0)) > 0:
		col = col.lerp(Color(1, 0.9, 0.5), 0.3)
	if r.get("core", "") != r["owner"] and r.get("core", "") != "":
		col = col.darkened(0.12)  # occupied land
	if id == hovered:
		col = col.lightened(0.18)
	if id in _reach():
		col = col.lightened(0.08)
	return col

var _reach_key := ""
var _reached := []

func _reach() -> Array:
	## Where the armies in hand can be in a week.
	if picked.is_empty() or not campaign.world.armies.has(picked[0]):
		return []
	var at: String = campaign.world.armies[picked[0]]["region"]
	var key := "%s|%d|%s" % [at, campaign.world.turn, campaign.player]
	if key != _reach_key:
		_reach_key = key
		_reached = campaign.world.around(at, campaign.player)
	return _reached

func _draw_fill_meshes(ci: CanvasItem, view: Rect2) -> void:
	for id in _geo["meshes"]:
		if campaign.world.regions.has(id) and view.intersects(_geo["boxes"][id]):
			ci.draw_mesh(_geo["meshes"][id], null, Transform2D.IDENTITY, _region_colour(id))

var _bg: Control = null
var _group: CanvasGroup = null
var _fills: Node2D = null

func _layers(on: bool) -> void:
	if _bg == null:
		_bg = Control.new()
		_bg.show_behind_parent = true
		_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_bg.draw.connect(_draw_bg)
		add_child(_bg)
		_group = CanvasGroup.new()
		_group.show_behind_parent = true
		add_child(_group)
		_fills = Node2D.new()
		_fills.draw.connect(_draw_fills)
		_group.add_child(_fills)
	_bg.visible = on
	_group.visible = on

func _draw_bg() -> void:
	_bg.draw_rect(Rect2(Vector2.ZERO, size), Color(0.42, 0.6, 0.76))   # the raster's ocean beyond its edge
	var b := _basemap_bounds
	var tl := _ll_to_px(b.position.x, b.end.y)
	var br := _ll_to_px(b.end.x, b.position.y)
	_bg.draw_texture_rect(_basemap, Rect2(tl, br - tl), false)
	_bg.draw_set_transform_matrix(_xform())
	_bg.draw_mesh(_geo["outside"], null, Transform2D.IDENTITY, Color(0.1, 0.1, 0.1, 0.5))   # outside the campaign

func _draw_fills() -> void:
	var view := Rect2(_px_to_ll(Vector2(0, size.y)), Vector2.ZERO).expand(_px_to_ll(Vector2(size.x, 0)))
	_fills.draw_set_transform_matrix(_xform())
	_draw_fill_meshes(_fills, view)

func _counter_rects() -> Array:
	## Screen rectangles of army counters and capital stars, so labels can avoid them.
	var w = campaign.world
	var out := []
	var small: bool = not _geo.is_empty() and _scale() < 16.0
	if not small:                    # zoomed out, pips are tiny: labels may cover them
		out = _slots().map(func(s): return s["rect"])
	for id in w.regions:
		var p := pos_of(id)
		if w.factions.has(w.regions[id]["owner"]) and w.factions[w.regions[id]["owner"]]["capital"] == id:
			out.append(Rect2(p + Vector2(-7, -21), Vector2(14, 14)))
	return out

func _labels_geo() -> void:
	## Region names, biggest first.
	var w = campaign.world
	var items := []
	# Movement names first (once per name, at the capital), placed like the other labels so they never overlap.
	var named := {}
	for id in w.regions:
		var o: String = w.regions[id]["owner"]
		if _is_movement(o) and w.factions[o]["capital"] == id and not named.has(str(w.factions[o]["name"])):
			named[str(w.factions[o]["name"])] = true
			items.append([pos_of(id) + Vector2(0, -24), str(w.factions[o]["name"]), 1000.0 + w.regions_of(o).size(), colour_of(o).lightened(0.5)])
	for id in w.regions:
		if named.has(str(w.regions[id]["name"])):
			continue
		items.append([pos_of(id) + Vector2(0, 22), str(w.regions[id]["name"]),
			float(w.regions[id].get("share", 0)) * float(w.regions[id].get("vp", 1)) + float(w.regions[id].get("city", false)) + (0.5 if w.hub(id) else 0.0)])
	_place_labels(items, 11 if _scale() > 30.0 else 10)

func _place_labels(items: Array, fs: int) -> void:
	## items: [position, text, priority]. Higher priority first; a label that would overlap one already
	## placed is skipped.
	items.sort_custom(func(a, b): return a[2] > b[2])
	var taken := _counter_rects()
	taken.append(_legend_rect())
	taken.append(_fill_button())
	taken.append(_roads_button())
	for it in items:
		var p: Vector2 = it[0]
		if p.x < -50 or p.y < -20 or p.x > size.x + 50 or p.y > size.y + 20:
			continue
		var text: String = it[1]
		var wd := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		# Keep the label on screen, then step it down or up if it hits something.
		var x := clampf(p.x - wd * 0.5, 3.0, size.x - wd - 3.0)
		var rect := Rect2(Vector2(x, p.y - fs), Vector2(wd, fs + 2)).grow(1.0)
		for dy in [0.0, 12.0, -30.0]:
			var r2 := rect
			r2.position.y += dy
			var hit := false
			for o in taken:
				if o.intersects(r2):
					hit = true
					break
			if not hit:
				rect = r2
				break
		var clash := false
		for o in taken:
			if o.intersects(rect):
				clash = true
				break
		if clash:
			continue
		taken.append(rect.grow(2.0))
		if it.size() > 3:   # a movement: dark plate in its colour
			draw_rect(rect.grow(2.0), Color(0, 0, 0, 0.7))
			draw_string(font, rect.position + Vector2(1, fs + 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, it[3])
			continue
		draw_string_outline(font, rect.position + Vector2(1, fs + 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 3, Color(0, 0, 0, 0.75))
		draw_string(font, rect.position + Vector2(1, fs + 1), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.92))

func colour_of(owner: String) -> Color:
	if owner == "" or not campaign.world.factions.has(owner):
		return NEUTRAL
	return Color.html(campaign.world.factions[owner].get("color", "#888888"))

func _draw() -> void:
	if campaign == null:
		return
	var w = campaign.world
	if _load_geo():
		_draw_geo()
		_draw_marks(true)
		return
	if _bg != null:
		_layers(false)
	var key := "%s|%s|%s" % [size, zoom, _centre()]
	if _cells_size != size or key != _view_key:
		_view_key = key
		_build_cells()
	draw_rect(Rect2(Vector2.ZERO, size), SEA)
	var neighbours_of_sel: Array = w.regions[selected]["neighbors"] if selected != "" else []
	# Territories
	for id in _cells:
		var cell: PackedVector2Array = _cells[id]
		if cell.size() < 3:
			continue
		var r: Dictionary = w.regions[id]
		var col := colour_of(r["owner"])
		if not r.get("supplied", true):
			col = col.darkened(0.5)
		if id == hovered:
			col = col.lightened(0.15)
		if id in neighbours_of_sel:
			col = col.lightened(0.08)
		draw_colored_polygon(cell, col)
		if int(r.get("unrest", 0)) > 0:
			_stripes(cell, Color(1, 0.9, 0.5, 0.45))
		var outline := cell.duplicate()
		outline.append(cell[0])
		draw_polyline(outline, BORDER, 1.0, true)
	# Fronts: thick line along the shared edge of cells with different owners
	for id in w.regions:
		for n in w.regions[id]["neighbors"]:
			if id < n and w.regions[id]["owner"] != w.regions[n]["owner"]:
				var edge := _shared_edge(id, n)
				if edge.size() == 2:
					var war: bool = w.at_war(w.regions[id]["owner"], w.regions[n]["owner"])
					if war:
						draw_line(edge[0], edge[1], Color(1.0, 0.3, 0.12), 3.5, true)
					else:
						draw_line(edge[0], edge[1], Color(0.05, 0.05, 0.05, 0.9), 2.0, true)
	# Selection outline
	if selected != "" and _cells.has(selected) and _cells[selected].size() >= 3:
		var o: PackedVector2Array = _cells[selected].duplicate()
		o.append(o[0])
		draw_polyline(o, Color.WHITE, 3.0, true)
	_draw_marks(false)

func _draw_marks(geo: bool) -> void:
	## Everything on top of the territories: moves, cities, capitals, sieges, names, counters, legend.
	var w = campaign.world
	if show_links:
		for id in w.regions:
			for n in w.regions[id]["neighbors"]:
				if id < n:
					draw_line(pos_of(id), pos_of(n), Color(1, 1, 1, 0.35), 1.0)
	_draw_routes()
	# Names, cities, sieges
	for id in w.regions:
		var r: Dictionary = w.regions[id]
		var p := pos_of(id)
		if r.get("city", false) or (r.has("area") and w.hub(id) and _scale() > 14.0):
			draw_circle(p + Vector2(0, -14), 3.5, Color(0.95, 0.95, 0.9))
		if w.factions.has(r["owner"]) and w.factions[r["owner"]]["capital"] == id:
			_star(p + Vector2(0, -14), 7.0, Color(1, 0.85, 0.2))
		if r.has("siege"):
			draw_arc(p, 20.0, 0, TAU, 24, Color(1, 0.6, 0.1), 2.0)
		if _scale() > 26.0 and not geo:
			draw_string(font, p + Vector2(-70, 26), str(r["name"]), HORIZONTAL_ALIGNMENT_CENTER, 140, 11, Color(1, 1, 1, 0.85))
	_draw_works()
	_draw_offensives()
	_draw_strikes()
	# Army counters
	for s in _slots():
		_counter(s)
	if geo and _scale() > 18.0:
		_labels_geo()
	elif _scale() <= 26.0:
		if geo:
			# Country names at the capital, largest countries first, without overlaps.
			var items := []
			var seen := {}
			for f in w.factions:
				var cap: String = w.factions[f].get("capital", "")
				var nm := str(w.factions[f].get("name", f))
				if w.regions.has(cap) and w.regions[cap]["owner"] == f and not seen.has(nm):
					seen[nm] = true
					if _is_movement(f):
						items.append([pos_of(cap) + Vector2(0, -24), nm, float(w.regions_of(f).size()) - 0.5, colour_of(f).lightened(0.5)])
					else:
						items.append([pos_of(cap) + Vector2(0, 20), nm, float(w.regions_of(f).size())])
			_place_labels(items, 11)
		else:
			for f in w.factions:
				var cap: String = w.factions[f].get("capital", "")
				if w.regions.has(cap) and w.regions[cap]["owner"] == f:
					draw_string(font, pos_of(cap) + Vector2(-60, 24), str(w.factions[f].get("name", f)), HORIZONTAL_ALIGNMENT_CENTER, 120, 11, Color(1, 1, 1, 0.9))
	_draw_tags()
	_legend()

const WORKS_FROM := 16.0         # scale from which a district has room for the sign of its fortress

func _draw_works() -> void:
	## Nests and bunkers: a fort beside the counter, dark for ours, red for the enemy's next to our land; pale while it is being built.
	if _scale() < WORKS_FROM:
		return
	var w = campaign.world
	var k = campaign.sim.works
	var slots := _slots()
	var beside := {}                 # region -> right edge of its counters
	for s in slots:
		beside[s["at"]] = maxf(float(beside.get(s["at"], 0.0)), s["rect"].end.x - pos_of(s["at"]).x)
	for id in w.regions:
		var ours: bool = w.allied(campaign.player, w.regions[id]["owner"]) if campaign.player != "" else true
		var n: int = k.strongpoints(id)
		var building: bool = w.regions[id]["owner"] == campaign.player and not k.project(id).is_empty()
		if n == 0 and not building:
			continue
		if not ours and not w.regions[id]["neighbors"].any(func(x): return w.allied(campaign.player, w.regions[x]["owner"])):
			continue
		var at := pos_of(id) + Vector2(float(beside.get(id, 6.0)) + 15.0, 1)
		for x in [at, Vector2(2.0 * pos_of(id).x - at.x, at.y)]:       # on the left when the counter of a neighbour stands on the right
			if not slots.any(func(s): return s["rect"].intersects(Rect2(x - Vector2(12, 8), Vector2(24, 16)))):
				at = x
				break
		fort_sign(at, n, building, Color(0.34, 0.17, 0.07) if ours else Color(0.66, 0.10, 0.07))

func fort_sign(c: Vector2, n: int, building: bool, col: Color) -> void:
	## One battlement for the nests, two for the bunkers.
	draw_rect(Rect2(c - Vector2(12, 8), Vector2(24, 16)), Color(0.945, 0.91, 0.82))
	draw_rect(Rect2(c - Vector2(12, 8), Vector2(24, 16)), Color(0.10, 0.24, 0.50) if building else col, false, 1.5)
	if n == 0:
		col = Color(col, 0.35)
	draw_rect(Rect2(c + Vector2(-9, 1), Vector2(18, 4)), col)
	for x in ([-3.0] if n < 2 else [-8.0, 2.0]):
		draw_rect(Rect2(c + Vector2(x, -5), Vector2(6, 6)), col)

func _draw_offensives() -> void:
	## Military operations: our own plans in gold, uncovered enemy ones in red; dashed while they are prepared.
	var ops = campaign.sim.offensives
	var me: String = campaign.player
	if me == "" or not campaign.world.factions.has(me):
		return
	for op in ops.ops_of(me):
		if op["plan"] == ops.HASTY:
			var from := {}
			for id in op["armies"]:
				if campaign.world.armies.has(id) and campaign.world.armies[id]["region"] != op["target"]:
					from[campaign.world.armies[id]["region"]] = true
			for r in from:
				_arrow(pos_of(r), pos_of(op["target"]), Color(1.0, 0.82, 0.3))
			continue
		_plan_arrow(op["staging"], op["target"], op["stage"] == "assault", Color(1.0, 0.82, 0.3), "%s, %s" % [Tx.t(op["name"]), Say.ready(ops.readiness(op))])
	for v in ops.known(me):
		var red := Color(1.0, 0.25, 0.15)
		if v["target"] != "":
			_plan_arrow(v["staging"], v["target"], v["assault"], red, "")
		draw_arc(pos_of(v["staging"]), 17.0, 0, TAU, 24, red, 2.0, true)
		if v["target"] == "":
			draw_string_outline(font, pos_of(v["staging"]) + Vector2(16, 18), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 4, Color.BLACK)
			draw_string(font, pos_of(v["staging"]) + Vector2(16, 18), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, red)
		if v["depot"] != "":
			var d := pos_of(v["depot"]) + Vector2(-20, -10)
			draw_colored_polygon(PackedVector2Array([d + Vector2(-6, 5), d + Vector2(-6, -1), d + Vector2(0, -6), d + Vector2(6, -1), d + Vector2(6, 5)]), red)

func _plan_arrow(from: String, to: String, solid: bool, col: Color, label: String) -> void:
	var a := pos_of(from)
	var b := pos_of(to)
	if solid:
		_arrow(a, b, col)
	else:
		var d := (b - a).normalized()
		var n := Vector2(-d.y, d.x)
		var e := a.lerp(b, 0.8)
		draw_dashed_line(a, e, col, 3.0, 7.0, true, true)
		draw_polyline(PackedVector2Array([e - d * 8 + n * 7, e + d * 3, e - d * 8 - n * 7]), col, 3.0, true)
	if label != "" and _scale() > 18.0:
		draw_string_outline(font, a.lerp(b, 0.4) + Vector2(8, -8), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.8))
		draw_string(font, a.lerp(b, 0.4) + Vector2(8, -8), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)

func _draw_strikes() -> void:
	## Last turn's strikes: a burst where one landed, a ring where air defence stopped it.
	var w = campaign.world
	for i in range(w.log.size() - 1, -1, -1):
		var e: Dictionary = w.log[i]
		if int(e["turn"]) < w.turn - 1:
			break
		if str(e.get("kind", "")) != "strike" or not w.regions.has(str(e.get("region", ""))):
			continue
		var p := pos_of(str(e["region"])) + Vector2(20, -12)
		if e.get("stopped", false):
			draw_arc(p, 5.0, 0, TAU, 16, Color(0.6, 0.85, 1.0, 0.9), 1.5)
			continue
		var pts := PackedVector2Array()
		for k in 16:
			pts.append(p + Vector2.from_angle(TAU * k / 16.0) * (10.0 if k % 2 == 0 else 4.5))
		draw_colored_polygon(pts, Color(1.0, 0.42, 0.08))
		draw_circle(p, 3.0, Color(1.0, 0.9, 0.5))

func _stripes(cell: PackedVector2Array, col: Color) -> void:
	var box := Rect2(cell[0], Vector2.ZERO)
	for p in cell:
		box = box.expand(p)
	var step := 9.0
	var x := box.position.x - box.size.y
	while x < box.end.x:
		var line := PackedVector2Array([Vector2(x, box.end.y), Vector2(x + box.size.y, box.position.y)])
		for seg in Geometry2D.intersect_polyline_with_polygon(line, cell):
			draw_polyline(seg, col, 1.5)
		x += step

func _roads_button() -> Rect2:
	return Rect2(Vector2(210, size.y - 30), Vector2(100, 22))

func _fill_button() -> Rect2:
	return Rect2(Vector2(100, size.y - 30), Vector2(104, 22))

func _legend_width(rows: Array) -> float:
	## Wide enough for the longest row in the current language.
	var wd := 160.0
	for r in rows:
		wd = maxf(wd, font.get_string_size(str(r[2]), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 44.0)
	return wd

func _legend_rect() -> Rect2:
	return Rect2(Vector2(8, size.y - 30), Vector2(86, 22)) if not legend_open else Rect2(Vector2(8, size.y - 30 - 18 * _legend_rows().size() - 8), Vector2(_legend_width(_legend_rows()), 18 * _legend_rows().size() + 38))

func _legend() -> void:
	var btn := Rect2(Vector2(8, size.y - 30), Vector2(86, 22))
	draw_rect(btn, Color(0, 0, 0, 0.6))
	draw_rect(btn, Color(1, 1, 1, 0.35), false, 1.0)
	draw_string(font, btn.position + Vector2(8, 16), (Tx.t("Legend ▾") if legend_open else Tx.t("Legend ▸")), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.9))
	if _basemap != null:
		var fb := _fill_button()
		draw_rect(fb, Color(0, 0, 0, 0.6))
		draw_rect(fb, Color(1, 1, 1, 0.35), false, 1.0)
		draw_string(font, fb.position + Vector2(8, 16), Tx.t("Colours %d%%") % int(round(fill_alpha * 100)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.9))
	if not _infra.is_empty():
		var rb := _roads_button()
		draw_rect(rb, Color(0, 0, 0, 0.6))
		draw_rect(rb, Color(1, 1, 1, 0.35), false, 1.0)
		draw_string(font, rb.position + Vector2(8, 16), Tx.t("Roads ") + (Tx.t("on") if show_roads else Tx.t("off")), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.9))
	if not legend_open:
		return
	var rows := _legend_rows()
	var p := Vector2(14, size.y - 38 - 18 * rows.size())
	draw_rect(Rect2(p - Vector2(6, 6), Vector2(_legend_width(rows), 18 * rows.size() + 4)), Color(0, 0, 0, 0.6))
	_legend_draw(rows, p)

func _legend_rows() -> Array:
	var w = campaign.world
	var rows := []
	if w.factions.size() <= 4:
		for f in w.factions:
			rows.append(["box", colour_of(f), w.factions[f].get("name", f)])
		rows.append(["box", NEUTRAL, Tx.t("Neutral")])
	rows.append(["box", Color(0.6, 0.6, 0.6).darkened(0.5), Tx.t("Cut off from capital")])
	rows.append(["stripes", Color(1, 0.9, 0.5), Tx.t("Unrest after capture")])
	if not _geo.is_empty():
		rows.append(["box", Color(0.6, 0.6, 0.6).darkened(0.12), Tx.t("Occupied (core of another)")])
		rows.append(["box", LAND_OUT, Tx.t("Outside the campaign")])
	rows.append(["line", Color(1.0, 0.3, 0.12), Tx.t("Front line (at war)")])
	rows.append(["line", Color(0.05, 0.05, 0.05), Tx.t("Border")])
	if not _infra.is_empty():
		rows.append(["line", Color(0.85, 0.45, 0.15), Tx.t("Highway (zoom in)")])
		rows.append(["line", Color(0.18, 0.16, 0.16), Tx.t("Railway (zoom in)")])
	rows.append(["line", Color(0.6, 0.85, 0.4), Tx.t("Rising / movement (outlined)")])
	if not campaign.world.hotspots.is_empty():
		rows.append(["hotspot", Color(1.0, 0.55, 0.1), Tx.t("Hotspot: riots or underground")])
	rows.append(["box", Color(1.0, 0.42, 0.08), Tx.t("Strike last turn (ring: shot down)")])
	rows.append(["line", Color(1.0, 0.82, 0.3), Tx.t("Our operation (dashed: being prepared)")])
	rows.append(["line", Color(1.0, 0.25, 0.15), Tx.t("Enemy operation we have uncovered")])
	rows.append(["star", Color(1, 0.85, 0.2), Tx.t("Capital")])
	rows.append(["fort", Color(0.34, 0.17, 0.07), Say.pick("Укреплённый район (синяя рамка: строится)", "Fortified district (blue frame: being built)")])
	rows.append(["counter", Color(0.8, 0.8, 0.8), Say.pick("Армия и число её солдат", "An army and the number of its men")])
	rows.append(["line", Color(1, 0.95, 0.3), Say.pick("Путь нашей армии", "The road of our army")])
	return rows

func _legend_draw(rows: Array, p: Vector2) -> void:
	for row in rows:
		match row[0]:
			"box":
				draw_rect(Rect2(p, Vector2(22, 12)), row[1])
			"stripes":
				draw_rect(Rect2(p, Vector2(22, 12)), NEUTRAL)
				for i in 4:
					draw_line(p + Vector2(i * 6, 12), p + Vector2(i * 6 + 8, 0), row[1], 1.5)
			"line":
				draw_line(p + Vector2(0, 6), p + Vector2(22, 6), row[1], 3.0)
			"fort":
				fort_sign(p + Vector2(11, 6), 1, false, row[1])
			"star":
				_star(p + Vector2(11, 6), 7.0, row[1])
			"hotspot":
				draw_colored_polygon(PackedVector2Array([p + Vector2(11, 0), p + Vector2(17, 12), p + Vector2(5, 12)]), row[1])
			"counter":
				draw_rect(Rect2(p, Vector2(22, 12)), row[1])
				draw_rect(Rect2(p, Vector2(22, 12)), Color.BLACK, false, 1.0)
				draw_line(p, p + Vector2(22, 12), Color(0, 0, 0, 0.4), 1.0)
				draw_line(p + Vector2(0, 12), p + Vector2(22, 0), Color(0, 0, 0, 0.4), 1.0)
		draw_string(font, p + Vector2(30, 11), row[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.85))
		p.y += 18

func _slots() -> Array:
	## The counters on the map: one for every army of the player, one for all the troops of another country in a region.
	## [{rect, faction, men, army: id or "", tanks, guns}]
	var w = campaign.world
	var small: bool = not _geo.is_empty() and _scale() < 16.0
	var M = campaign.sim.machines
	var by := {}                     # region -> {who stands there -> slot}
	for id in w.armies:
		var a: Dictionary = w.armies[id]
		if not w.regions.has(a["region"]):
			continue
		var mine: bool = a["faction"] == campaign.player and not small
		var here: Dictionary = by.get_or_add(a["region"], {})
		var s: Dictionary = here.get_or_add(id if mine else a["faction"], {"faction": a["faction"], "army": id if mine else "", "men": 0, "tanks": 0, "guns": 0})
		s["men"] += M.men_of(a)
		s["tanks"] += int(M.of(a).get("tank", 0))
		s["guns"] += int(M.of(a).get("artillery", 0))
	var box := Vector2(10, 8) if small else Vector2(38, 19)
	var out := []
	for r in by:
		var here: Array = by[r].values()
		var wide := mini(here.size(), 3)
		for i in here.size():        # three in a row, the next row above
			var row := i / 3
			var in_row := mini(wide, here.size() - row * 3)
			here[i]["rect"] = Rect2(pos_of(r) + Vector2((i % 3 - in_row * 0.5) * (box.x + 2), 1 - box.y * 0.5 - row * (box.y + 2)), box)
			here[i]["at"] = r
			out.append(here[i])
	return out

func _counter(s: Dictionary) -> void:
	var rect: Rect2 = s["rect"]
	var col := colour_of(s["faction"]).lightened(0.35)
	draw_rect(rect, col)
	if rect.size.x < 20.0:           # zoomed out: a pip for all the troops of a country
		draw_rect(rect, Color.BLACK, false, 1.0)
		return
	draw_line(rect.position, rect.end, Color(0, 0, 0, 0.22), 1.0)   # infantry cross, NATO-style
	draw_line(Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y), Color(0, 0, 0, 0.22), 1.0)
	if int(s["tanks"]) >= 10:
		draw_arc(rect.get_center(), 7.0, 0, TAU, 20, Color(0, 0, 0, 0.3), 1.0)
	var men := int(s["men"])
	draw_string(font, rect.position + Vector2(0, 14), str(men) if s["army"] != "" else str(Say.about(men)), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 13, Color.BLACK)
	if s["army"] == "":
		draw_rect(rect, Color.BLACK, false, 1.5)
		return
	var d: String = campaign.sim.command.duty(campaign.world.armies[s["army"]])["kind"]
	var strip: Color = {"operation": Color(0.9, 0.65, 0.05), "attack": Color(0.85, 0.15, 0.1), "siege": Color(0.85, 0.15, 0.1), "front": Color(0.2, 0.45, 0.9)}.get(d, Color.TRANSPARENT)
	if strip.a > 0.0:
		draw_rect(Rect2(rect.position + Vector2(1, rect.size.y - 4), Vector2(rect.size.x - 2, 3)), strip)
	draw_rect(rect, Color.BLACK, false, 1.5)
	if s["army"] in picked:
		draw_rect(rect.grow(4.0), Color.WHITE, false, 2.0)
		draw_rect(rect.grow(2.0), Color(0.8, 0.08, 0.05), false, 3.0)

func army_at(p: Vector2) -> String:
	var all := _slots()
	all.reverse()                    # the one drawn last lies on top
	for s in all:
		if s["army"] != "" and s["rect"].grow(2.0).has_point(p):
			return s["army"]
	return ""

func _road(path: Array, col: Color, width: float, dashed: bool) -> void:
	var pts := PackedVector2Array()
	for id in path:
		pts.append(pos_of(id))
	for i in range(1, pts.size()):
		var end := pts[i] if i < pts.size() - 1 else pts[i - 1].lerp(pts[i], 0.8)
		if dashed:
			draw_dashed_line(pts[i - 1], end, col, width, 8.0, true, true)
		else:
			draw_line(pts[i - 1], end, col, width, true)
	if pts.size() > 1:
		var d := (pts[-1] - pts[-2]).normalized()
		var n := Vector2(-d.y, d.x)
		var e := pts[-2].lerp(pts[-1], 0.8)
		draw_colored_polygon(PackedVector2Array([e + d * 10, e - d * 4 + n * 8, e - d * 4 - n * 8]), col)

var _tags := []                  # [place, words, colour] of the roads, written over everything else

func _draw_tags() -> void:
	for x in _tags:
		var wide := font.get_string_size(x[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		var box := Rect2(x[0] + Vector2(-wide * 0.5 - 6, -44), Vector2(wide + 12, 20))
		draw_rect(box, Color(0, 0, 0, 0.8))
		draw_string(font, box.position + Vector2(6, 15), x[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(x[2], 1.0))
	_tags.clear()

func _draw_routes() -> void:
	## Where the player's armies are going, and where those in hand would go.
	var K = campaign.sim.command
	for a in campaign.world.armies_of(campaign.player):
		var goal: Dictionary = a.get("goal", {})
		if goal.is_empty() or not campaign.world.regions.has(goal["to"]):
			continue
		var mine: bool = a["id"] in picked
		var col := Color(1, 0.95, 0.3, 1.0 if mine else 0.6)
		var path: Array = [a["region"], goal["to"]] if goal["by"] == "sail" else K.route(a, goal["to"])["path"]
		if path.size() < 2:
			path = [a["region"], goal["to"]]
		_road(path, col, 4.0 if mine else 3.0, goal["by"] == "sail")
		if mine or _scale() > 18.0:
			_tags.append([pos_of(goal["to"]), Say.weeks(maxi(1, int(K.duty(a)["weeks"]))), col])
	if not preview.is_empty():
		var col := Color(1.0, 0.45, 0.3) if preview["attack"] else Color(1, 1, 1, 0.9)
		_road(preview["path"], col, 3.0, true)
		_tags.append([pos_of(preview["to"]), preview["text"], col])

func _star(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		pts.append(c + Vector2.from_angle(-PI / 2 + TAU * i / 10) * (r if i % 2 == 0 else r * 0.45))
	draw_colored_polygon(pts, col)

func _arrow(a: Vector2, b: Vector2, col: Color) -> void:
	var end := a.lerp(b, 0.78)
	draw_line(a, end, col, 4.0, true)
	var d := (end - a).normalized()
	var n := Vector2(-d.y, d.x)
	draw_colored_polygon(PackedVector2Array([end + d * 10, end - d * 4 + n * 8, end - d * 4 - n * 8]), col)

func _shared_edge(a: String, b: String) -> PackedVector2Array:
	## The segment where two cells touch: points of cell a that lie on the bisector with b.
	var ca: PackedVector2Array = _cells.get(a, PackedVector2Array())
	if ca.size() < 3:
		return PackedVector2Array()
	var pa := pos_of(a)
	var pb := pos_of(b)
	var mid := (pa + pb) * 0.5
	var n := (pb - pa).normalized()
	var pts := PackedVector2Array()
	for p in ca:
		if absf((p - mid).dot(n)) < 0.75:
			pts.append(p)
	if pts.size() < 2:
		return PackedVector2Array()
	# Farthest pair along the edge.
	var t := Vector2(-n.y, n.x)
	var lo := pts[0]
	var hi := pts[0]
	for p in pts:
		if (p - mid).dot(t) < (lo - mid).dot(t):
			lo = p
		if (p - mid).dot(t) > (hi - mid).dot(t):
			hi = p
	return PackedVector2Array([lo, hi])

# ------------------------------------------------------------------ input

func region_at(p: Vector2) -> String:
	if _load_geo():
		var ll := _px_to_ll(p)
		for id in _geo["polys"]:
			if _geo["boxes"][id].grow(0.01).has_point(ll):
				for poly in _geo["polys"][id]:
					if Geometry2D.is_point_in_polygon(ll, poly):
						return id
		return ""
	for id in _cells:
		var cell: PackedVector2Array = _cells[id]
		if cell.size() >= 3 and Geometry2D.is_point_in_polygon(p, cell):
			return id
	return ""

func _gui_input(e: InputEvent) -> void:
	if campaign == null:
		return
	if e is InputEventMouseMotion:
		var id := region_at(e.position)
		if id != hovered:
			hovered = id
			region_hovered.emit(id)
			queue_redraw()
		if _drag_from != Vector2.INF:
			var c := _centre()
			var k := _scale()
			var d: Vector2 = (e.position - _drag_from) / k
			center = Vector2(c.x - d.x / LON_SQUASH, c.y + d.y)
			_drag_from = e.position
			queue_redraw()
	elif e is InputEventMouseButton and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN) and e.pressed:
		var before := _px_to_ll(e.position)
		zoom = clampf(zoom * (1.2 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2), 1.0, MAX_ZOOM)
		var after := _px_to_ll(e.position)
		center = _centre() + (before - after)
		queue_redraw()
		accept_event()
	elif e is InputEventMouseButton and (e.button_index == MOUSE_BUTTON_RIGHT or e.button_index == MOUSE_BUTTON_MIDDLE):
		_drag_from = e.position if e.pressed else Vector2.INF
		if e.pressed:
			_press_at = e.position
		elif e.button_index == MOUSE_BUTTON_RIGHT and _press_at.distance_to(e.position) < 6.0:
			var to := region_at(e.position)
			if to != "":
				region_ordered.emit(to)
		accept_event()
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		if Rect2(Vector2(8, size.y - 30), Vector2(86, 22)).has_point(e.position):
			legend_open = not legend_open
			legend_moved.emit()
			queue_redraw()
			accept_event()
			return
		if not _infra.is_empty() and _roads_button().has_point(e.position):
			show_roads = not show_roads
			queue_redraw()
			accept_event()
			return
		if _basemap != null and _fill_button().has_point(e.position):
			cycle_fill()
			accept_event()
			return
		var army := army_at(e.position)
		if army != "":
			army_clicked.emit(army, e.shift_pressed)
			accept_event()
			return
		var id := region_at(e.position)
		if id != "":
			region_clicked.emit(id)
		accept_event()
