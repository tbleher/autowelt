extends SceneTree
## Draws the minimap pictures of levels from their own data: the terrain's height and
## ground types, water, trees, tunnels, waterfalls and car washes, and the models below MeshGround nodes. In a
## level with neither, all meshes and CSG shapes, with the grid of grid.gdshader.
## Run it after changing the landscape, with the editor closed, then --import:
##   $G --headless --path . -s tools/make_minimap.gd -- hills_world town circuit test_world savanna
## A level needs `map_area`; its picture goes to world/minimaps/ and into `map_picture`.

const LEVELS := {
	"hills_world": "res://world/hills_world.tscn",
	"town": "res://world/town/town.tscn",
	"circuit": "res://world/circuit/circuit.tscn",
	"test_world": "res://world/test_world.tscn",
	"savanna": "res://world/savanna/savanna.tscn",
}
const FOLDER := "res://world/minimaps"
## Pixels along the longer side of a picture.
const SIZE := 1024
## Models are drawn larger by this factor and scaled down, for smooth edges.
const OVERSAMPLING := 2
## Kenney's models have one material whose texture is a palette: each triangle has its own colour.
const PALETTE := "colormap"
## Dark palette surfaces up to this height are roads and driveways.
const PALETTE_ROAD_HEIGHT := 0.2
## Too thin or small for the map: lamps and signs would lie across the roads.
const LEFT_OUT: Array[String] = ["StreetFurniture", "Junctions", "ParkedCars"]
const GROUND_SINK := 0.05
## Beyond the area; the outermost pixels have it too, because they get repeated.
const OUTSIDE := Color(0.2, 0.24, 0.22)
const BORDER := 4

## Same colours in all levels, strong enough to tell apart on a small map.
const GROUND_COLORS: Dictionary[WheelGround.Ground, Color] = {
	WheelGround.Ground.ROCK: Color(0.56, 0.54, 0.5),
	WheelGround.Ground.GRASS: Color(0.5, 0.66, 0.36),
	WheelGround.Ground.DIRT: Color(0.8, 0.63, 0.4),
	WheelGround.Ground.SAND: Color(0.9, 0.83, 0.6),
	WheelGround.Ground.GRAVEL: Color(0.84, 0.76, 0.6),
	WheelGround.Ground.MUD: Color(0.48, 0.37, 0.26),
	WheelGround.Ground.FOREST: Color(0.38, 0.52, 0.28),
	WheelGround.Ground.SNOW: Color(0.93, 0.95, 0.98),
	WheelGround.Ground.COBBLESTONE: Color(0.66, 0.62, 0.58),
	WheelGround.Ground.ASPHALT: Color(0.25, 0.26, 0.29),
	WheelGround.Ground.ICE: Color(0.5, 0.78, 0.92),
}
## Where a level's grounds look different.
const OWN_COLORS: Dictionary[String, Dictionary] = {
	"savanna": {
		WheelGround.Ground.ROCK: Color(0.66, 0.44, 0.33),
		WheelGround.Ground.GRASS: Color(0.86, 0.72, 0.42),
		WheelGround.Ground.DIRT: Color(0.55, 0.38, 0.29),
		WheelGround.Ground.GRAVEL: Color(0.36, 0.33, 0.33),
		WheelGround.Ground.FOREST: Color(0.47, 0.62, 0.3),
		WheelGround.Ground.COBBLESTONE: Color(0.93, 0.83, 0.68),
	},
}
const LAVA := Color(1.0, 0.45, 0.12)
const PLANKS := Color(0.45, 0.3, 0.2)
## Plants and rocks that are smaller or of another colour than trees: their radius and colour.
const OTHER_PLANTS: Dictionary[String, Array] = {
	"fern": [0.0, TREE], "bush": [0.9, Color(0.5, 0.52, 0.28)], "lava_boulder": [1.0, Color(0.2, 0.19, 0.2)],
	"boulder": [1.1, Color(0.5, 0.36, 0.28)], "termite_mound": [0.0, TREE],
}
const SHALLOW := Color(0.36, 0.64, 0.84)
const DEEP := Color(0.2, 0.44, 0.7)
const TREE := Color(0.22, 0.4, 0.2)
const TREE_RADIUS := 2.6
## Light from the north-west, as usual on maps, and how strong the hills show.
const LIGHT := Vector3(-0.5, 0.7, -0.5)
const SHADING := 0.75
## Lines of the test area's ground, wider than in the game to be seen.
const GRID_SIZE := 10.0
const GRID_WIDTH := 0.5
const GRID_COLOR := Color(0.6, 0.74, 0.48)

var _image: Image
var _colors: Dictionary[WheelGround.Ground, Color] = {}
var _palettes: Dictionary[Texture2D, Image] = {}
var _area: Rect2
## Pixels per metre.
var _scale: float


func _initialize() -> void:
	_run()


func _run() -> void:
	var names := OS.get_cmdline_user_args()
	if names.is_empty():
		names = PackedStringArray(LEVELS.keys())
	DirAccess.make_dir_recursive_absolute(FOLDER)
	for level_name in names:
		if level_name not in LEVELS:
			push_error("Unknown level %s; known: %s" % [level_name, LEVELS.keys()])
			quit(1)
			return
		var level := (load(LEVELS[level_name]) as PackedScene).instantiate() as Level
		# The single models are needed, to leave some out.
		for ground in level.find_children("*", "Node3D", true, false):
			if ground is MeshGround:
				ground.merge_meshes = false
		root.add_child(level)
		await create_timer(0.5).timeout
		_area = level.map_area
		_colors = GROUND_COLORS.duplicate()
		_colors.merge(OWN_COLORS.get(level_name, {}), true)
		if not _area.has_area():
			push_error(level_name + " has no map_area")
			quit(1)
			return
		_draw_level(level)
		level.free()
		var path := FOLDER.path_join(level_name + ".png")
		_image.save_png(path)
		print("Saved %s, %d x %d, %.2f px/m" % [path, _image.get_width(), _image.get_height(), _scale])
	quit()


func _draw_level(level: Level) -> void:
	var terrains := level.find_children("*", "Terrain3D", true, false)
	var oversampling := 1 if terrains else OVERSAMPLING
	_scale = SIZE * oversampling / maxf(_area.size.x, _area.size.y)
	var pixels := Vector2i((_area.size * _scale).round())
	_image = Image.create_empty(pixels.x, pixels.y, false, Image.FORMAT_RGB8)
	_image.fill(OUTSIDE)
	for terrain: Terrain3D in terrains:
		_draw_terrain(terrain.data, level.find_children("*", "Area3D", true, false))
	var grounds := level.find_children("*", "Node3D", true, false).filter(
			func(node: Node) -> bool: return node is MeshGround)
	for ground: MeshGround in grounds:
		_draw_models(ground)
	if terrains.is_empty() and grounds.is_empty():
		_draw_shapes(level)
	_draw_trees(level)
	for body in level.find_children("*", "StaticBody3D", true, false):
		if body is Tunnel:
			_draw_tunnel(body)
		elif body is Waterfall:
			_draw_waterfall(body)
		elif body is CarWash:
			_draw_car_wash(body)
	for node in level.find_children("*", "Node3D", true, false):
		if node is Volcano:
			_draw_dot(node.global_position, node.lava_radius, LAVA, 1.0)
		elif node is WoodBridge:
			_draw_strip(node, node.width / 2.0, node.length / 2.0, PLANKS, 0.0)
		elif node is Ferry:
			_draw_strip(node, 1.0, node.width / 2.0, Color.WHITE, 6.0)
	if oversampling > 1:
		_image.resize(pixels.x / oversampling, pixels.y / oversampling, Image.INTERPOLATE_LANCZOS)
		_scale /= oversampling
	var full := _image.get_size()
	for strip: Rect2i in [Rect2i(0, 0, full.x, BORDER), Rect2i(0, full.y - BORDER, full.x, BORDER),
			Rect2i(0, 0, BORDER, full.y), Rect2i(full.x - BORDER, 0, BORDER, full.y)]:
		_image.fill_rect(strip, OUTSIDE)


func _draw_terrain(data: Terrain3DData, areas: Array[Node]) -> void:
	var lakes: Array[Water] = []
	for node in areas:
		if node is Water:
			lakes.append(node)
	var light := LIGHT.normalized()
	for y in _image.get_height():
		for x in _image.get_width():
			var place := _to_world(Vector2(x + 0.5, y + 0.5)).floor()
			var at := Vector3(place.x, 0, place.y)
			if not data.has_region(data.get_region_location(at)):
				continue
			var height := _height(data, at)
			var normal := Vector3(_height(data, at + Vector3.LEFT) - _height(data, at + Vector3.RIGHT), 2.0,
					_height(data, at + Vector3.FORWARD) - _height(data, at + Vector3.BACK)).normalized()
			var color: Color
			if data.get_control_auto(at):
				# Grass that turns into rock where it is steep, like the autoshader.
				var rock := smoothstep(WheelGround.ROCK_NORMAL_Y + 0.08, WheelGround.ROCK_NORMAL_Y - 0.08, normal.y)
				color = _colors[WheelGround.Ground.GRASS].lerp(_colors[WheelGround.Ground.ROCK], rock)
			else:
				color = _ground_color(data.get_control_base_id(at)).lerp(
						_ground_color(data.get_control_overlay_id(at)), data.get_control_blend(at))
			# Level ground keeps its colour.
			color *= clampf(1.0 + (normal.dot(light) - light.y) * SHADING, 0.45, 1.3)
			for lake in lakes:
				var middle := Vector2(lake.global_position.x, lake.global_position.z)
				var depth := lake.global_position.y - height
				if depth > 0.0 and Rect2(middle - lake.size / 2.0, lake.size).has_point(place):
					color = SHALLOW.lerp(DEEP, clampf(depth / 4.0, 0.0, 1.0))
					if lake.muddy:
						color = lake.shallow_color.lerp(lake.deep_color, 0.5)
			_image.set_pixel(x, y, Color(color, 1.0).clamp())


## Also works in the holes at the tunnel, where get_height() has no number.
func _height(data: Terrain3DData, at: Vector3) -> float:
	var height := data.get_pixel(Terrain3DRegion.TYPE_HEIGHT, at).r
	return 0.0 if is_nan(height) else height


func _ground_color(id: int) -> Color:
	return _colors.get(id, _colors[WheelGround.Ground.GRASS])


## Draws all triangles from above; the highest one wins.
func _draw_models(ground: MeshGround) -> void:
	var heights := PackedFloat32Array()
	var width := _image.get_width()
	heights.resize(width * _image.get_height())
	heights.fill(-INF)
	# The game's own merged meshes are the same triangles again, all in one place.
	for node: MeshInstance3D in ground.find_children("*", "MeshInstance3D", true, false):
		if node.mesh == null or _is_left_out(node, ground):
			continue
		for surface in node.mesh.get_surface_count():
			var material := node.get_active_material(surface) as BaseMaterial3D
			var color := _material_color(material, ground)
			if color.a < 0.5:
				continue
			var arrays := node.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = node.global_transform * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			if material and ground.grounds.has(material.resource_name):
				# Grass that reaches a few millimetres above the road must not hide it.
				points = Transform3D(Basis(), Vector3.DOWN * GROUND_SINK) * points
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] else PackedInt32Array(range(points.size()))
			if material and material.resource_name == PALETTE:
				_draw_palette_model(points, arrays[Mesh.ARRAY_TEX_UV], indices, material, heights)
				continue
			for i in range(0, indices.size(), 3):
				_draw_triangle(points[indices[i]], points[indices[i + 1]], points[indices[i + 2]], color, heights)


func _is_left_out(node: Node, ground: MeshGround) -> bool:
	while node != ground:
		if node.name in LEFT_OUT:
			return true
		node = node.get_parent()
	return false


## Each triangle in its colour from the palette, shaded, so that roofs show their shape.
func _draw_palette_model(points: PackedVector3Array, uvs: PackedVector2Array, indices: PackedInt32Array,
		material: BaseMaterial3D, heights: PackedFloat32Array) -> void:
	var texture := material.albedo_texture
	if not _palettes.has(texture):
		var image := texture.get_image()
		if image.is_compressed():
			image.decompress()
		_palettes[texture] = image
	var palette: Image = _palettes[texture]
	var light := LIGHT.normalized()
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var b := points[indices[i + 1]]
		var c := points[indices[i + 2]]
		var normal := (c - a).cross(b - a).normalized()
		if normal.y < 0.01:
			continue  # walls and undersides
		var uv := (uvs[indices[i]] + uvs[indices[i + 1]] + uvs[indices[i + 2]]) / 3.0
		var color := palette.get_pixelv(Vector2i(uv.posmod(1.0) * Vector2(palette.get_size())))
		if maxf(a.y, maxf(b.y, c.y)) < PALETTE_ROAD_HEIGHT and color.get_luminance() < 0.5:
			color = GROUND_COLORS[WheelGround.Ground.ASPHALT]
		color *= clampf(1.0 + (normal.dot(light) - light.y) * SHADING, 0.45, 1.3)
		_draw_triangle(a, b, c, Color(color, 1.0).clamp(), heights)


## Draws a level made of plain shapes, shaded, so that ramps and pipes show.
func _draw_shapes(level: Level) -> void:
	var heights := PackedFloat32Array()
	heights.resize(_image.get_width() * _image.get_height())
	heights.fill(-INF)
	var shapes: Array = []  # [place, mesh, material override]
	for node: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false):
		# Waterfalls are drawn on their own.
		if node.mesh and not node.get_parent() is Waterfall:
			shapes.append([node.global_transform, node.mesh, node.material_override])
	for node: CSGShape3D in level.find_children("*", "CSGShape3D", true, false):
		if node.is_root_shape():
			shapes.append([node.global_transform, node.get_meshes()[1], node.material_override])
	var light := LIGHT.normalized()
	# The ground first, with its lines, and everything else on top.
	for on_ground: bool in [true, false]:
		for shape in shapes:
			var mesh: Mesh = shape[1]
			for surface in mesh.get_surface_count():
				var material: Material = shape[2] if shape[2] else mesh.surface_get_material(surface)
				if material is ShaderMaterial != on_ground:
					continue
				var color: Color = GROUND_COLORS[WheelGround.Ground.GRASS]
				if material is BaseMaterial3D:
					color = material.albedo_color
				var arrays := mesh.surface_get_arrays(surface)
				var points: PackedVector3Array = shape[0] * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] else PackedInt32Array(range(points.size()))
				for i in range(0, indices.size(), 3):
					var a := points[indices[i]]
					var b := points[indices[i + 1]]
					var c := points[indices[i + 2]]
					var normal := (c - a).cross(b - a).normalized()
					if normal.y < 0.0:
						normal = -normal
					var shade := clampf(1.0 + (normal.dot(light) - light.y) * SHADING, 0.45, 1.3)
					_draw_triangle(a, b, c, Color(color * shade, 1.0).clamp(), heights)
		if on_ground:
			_draw_grid(heights)


func _draw_grid(heights: PackedFloat32Array) -> void:
	var width := _image.get_width()
	for y in _image.get_height():
		for x in width:
			var place := _to_world(Vector2(x + 0.5, y + 0.5))
			var away := (place - place.snappedf(GRID_SIZE)).abs()
			if minf(away.x, away.y) < GRID_WIDTH / 2.0 and heights[y * width + x] > -INF:
				_image.set_pixel(x, y, GRID_COLOR)


func _draw_triangle(a: Vector3, b: Vector3, c: Vector3, color: Color, heights: PackedFloat32Array) -> void:
	var p := _to_picture(a)
	var q := _to_picture(b)
	var r := _to_picture(c)
	var double_area := (q - p).cross(r - p)
	if absf(double_area) < 0.0001:
		return
	var width := _image.get_width()
	var low := p.min(q).min(r).floor().max(Vector2.ZERO)
	var high := p.max(q).max(r).ceil().min(Vector2(_image.get_size()))
	for y in range(int(low.y), int(high.y)):
		for x in range(int(low.x), int(high.x)):
			var at := Vector2(x + 0.5, y + 0.5)
			var u := (q - at).cross(r - at) / double_area
			var v := (r - at).cross(p - at) / double_area
			var w := 1.0 - u - v
			if u < 0.0 or v < 0.0 or w < 0.0:
				continue
			var height := a.y * u + b.y * v + c.y * w
			if height > heights[y * width + x]:
				heights[y * width + x] = height
				_image.set_pixel(x, y, color)


## Grounds look like in the other levels, everything else like its material.
func _material_color(material: BaseMaterial3D, ground: MeshGround) -> Color:
	if material == null:
		return GROUND_COLORS[ground.default_ground]
	if ground.grounds.has(material.resource_name):
		return GROUND_COLORS[ground.grounds[material.resource_name]]
	if material.resource_name.containsn("asphalt"):
		return GROUND_COLORS[WheelGround.Ground.ASPHALT]
	var color := material.albedo_color
	if material.albedo_texture:
		# A copy: without a GPU this is the texture's own image, also used by others.
		var image := material.albedo_texture.get_image().duplicate() as Image
		if image.is_compressed():
			image.decompress()
		image.clear_mipmaps()
		image.resize(1, 1, Image.INTERPOLATE_TRILINEAR)
		color *= Color(image.get_pixel(0, 0), 1.0)
	return color


func _draw_trees(level: Level) -> void:
	# The scenes, not the batches: without a GPU a MultiMesh forgets its places.
	for tree: Node3D in level.find_children("*", "StaticBody3D", true, false):
		if tree.scene_file_path not in TreeBatches.KINDS:
			continue
		var size := TREE_RADIUS
		var color := TREE
		for part in OTHER_PLANTS:
			if part in tree.scene_file_path.get_file():
				size = OTHER_PLANTS[part][0]
				color = OTHER_PLANTS[part][1]
				break
		if size == 0.0:
			continue
		var radius := size * tree.global_basis.get_scale().x
		_draw_dot(tree.global_position + Vector3(0.6, 0, 0.6), radius, color.darkened(0.35), 0.5)
		_draw_dot(tree.global_position, radius, color, 0.9)


func _draw_dot(place: Vector3, radius: float, color: Color, strength: float) -> void:
	var middle := _to_picture(place)
	var r := radius * _scale
	var low := (middle - Vector2.ONE * (r + 1.0)).floor().max(Vector2.ZERO)
	var high := (middle + Vector2.ONE * (r + 1.0)).ceil().min(Vector2(_image.get_size()))
	for y in range(int(low.y), int(high.y)):
		for x in range(int(low.x), int(high.x)):
			var cover := clampf(r + 0.5 - middle.distance_to(Vector2(x + 0.5, y + 0.5)), 0.0, 1.0)
			if cover > 0.0:
				_image.set_pixel(x, y, _image.get_pixel(x, y).lerp(color, cover * strength))


## The road inside, as dashes, as on road maps.
func _draw_tunnel(tunnel: Tunnel) -> void:
	var inverse := tunnel.global_transform.affine_inverse()
	for y in _image.get_height():
		for x in _image.get_width():
			var place := _to_world(Vector2(x + 0.5, y + 0.5))
			var at := inverse * Vector3(place.x, tunnel.global_position.y, place.y)
			if absf(at.x) > tunnel.width / 2.0 + 1.0 or absf(at.z) > tunnel.length / 2.0:
				continue
			var wall := absf(at.x) > tunnel.width / 2.0 - 1.0
			if wall and fposmod(at.z, 8.0) < 5.0:
				_image.set_pixel(x, y, GROUND_COLORS[WheelGround.Ground.ASPHALT])
			elif not wall:
				_image.set_pixel(x, y, _image.get_pixel(x, y).lerp(GROUND_COLORS[WheelGround.Ground.ASPHALT], 0.45))


## The rock with its overhang, the stream on top and the water falling into the bay.
func _draw_waterfall(fall: Waterfall) -> void:
	var inverse := fall.global_transform.affine_inverse()
	var light := LIGHT.normalized()
	var reach := fall.width / 2.0 + fall.bay_depth + maxf(fall.stream_length, fall.back_depth)
	var low := _to_picture(fall.global_position - Vector3(reach, 0, reach)).floor().max(Vector2.ZERO)
	var high := _to_picture(fall.global_position + Vector3(reach, 0, reach)).ceil().min(Vector2(_image.get_size()))
	for y in range(int(low.y), int(high.y)):
		for x in range(int(low.x), int(high.x)):
			var place := _to_world(Vector2(x + 0.5, y + 0.5))
			var at := inverse * Vector3(place.x, fall.global_position.y, place.y)
			if absf(at.x) > fall.width / 2.0:
				continue
			var lip := fall.lip(at.x)
			var behind := at.z > -fall.back_depth if fall.back_depth > 0.0 else fall.distance_from_face(at.x, at.z) > -3.0
			var stream := absf(at.x) < fall.fall_width / 2.0 and at.z > -fall.stream_length
			if absf(at.x) < fall.fall_width / 2.0 and at.z >= lip and at.z < fall.landing() + 0.5:
				_image.set_pixel(x, y, SHALLOW.lerp(Color.WHITE, 0.55))
			elif at.z < lip and stream:
				_image.set_pixel(x, y, SHALLOW)
			elif at.z < lip and behind:
				var shade := clampf(1.0 + (Vector3(0, 1, 0).dot(light) - light.y) * SHADING, 0.45, 1.3)
				_image.set_pixel(x, y, GROUND_COLORS[WheelGround.Ground.ROCK] * shade)


## A bridge, or with `dash` the line that a ferry takes, along the node's Z.
func _draw_strip(node: Node3D, half_width: float, half_length: float, color: Color, dash: float) -> void:
	var inverse := node.global_transform.affine_inverse()
	for y in _image.get_height():
		for x in _image.get_width():
			var place := _to_world(Vector2(x + 0.5, y + 0.5))
			var at := inverse * Vector3(place.x, node.global_position.y, place.y)
			if absf(at.x) < half_width and absf(at.z) < half_length and (dash == 0.0 or fposmod(at.z, dash) < dash * 0.6):
				_image.set_pixel(x, y, color)


## Its roof, white with a coloured edge.
func _draw_car_wash(wash: CarWash) -> void:
	var inverse := wash.global_transform.affine_inverse()
	for y in _image.get_height():
		for x in _image.get_width():
			var place := _to_world(Vector2(x + 0.5, y + 0.5))
			var at := (inverse * Vector3(place.x, wash.global_position.y, place.y)).abs()
			var edge := minf(wash.width / 2.0 + 0.45 - at.x, wash.length / 2.0 + 0.2 - at.z)
			if edge > 0.0:
				_image.set_pixel(x, y, wash.color if edge < 1.0 else CarWash.WHITE)


func _to_picture(place: Vector3) -> Vector2:
	return (Vector2(place.x, place.z) - _area.position) * _scale


func _to_world(pixel: Vector2) -> Vector2:
	return _area.position + pixel / _scale
