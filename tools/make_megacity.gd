extends SceneTree
## Builds world/megacity/megacity.tscn from the Downtown City MegaKit: a grid of
## streets with a ring road, blocks of buildings, a park and a wall of buildings
## around it all. Run once; afterwards the scene is edited in the editor.
##
##   $G --headless --path . -s tools/make_megacity.gd
##
## Overwrites the scene: only run it again on purpose.

const KIT := "res://world/megacity/kit/"
const OUT := "res://world/megacity/megacity.tscn"
## Blocks along each side.
const BLOCKS := 5
## Distance between the middle lines of neighbouring streets: a junction (24 m)
## and seven pieces of street (6 m each).
const PITCH := 66.0
## Half the width of a street with its pavements.
const STREET := 9.0
## Half the size of a junction.
const JUNCTION := 12.0
const SEED := 7
## Depth of the buildings outside the ring road.
const OUTER_DEPTH := 16.0
## Footprints of the kit's finished buildings.
const MODEL_WIDTHS := {CityBuilding.Style.LARGE_MODEL: 20.7, CityBuilding.Style.MEDIUM_MODEL: 15.1, CityBuilding.Style.SMALL_MODEL: 12.5}
const MODEL_DEPTHS := {CityBuilding.Style.LARGE_MODEL: 16.7, CityBuilding.Style.MEDIUM_MODEL: 13.1, CityBuilding.Style.SMALL_MODEL: 14.6}

var random := RandomNumberGenerator.new()
var city: Level
var streets: Node3D
var markings: Node3D
var buildings: Node3D
var props: Node3D


func _initialize() -> void:
	random.seed = SEED
	city = Level.new()
	city.name = "MegaCity"
	city.display_name = "Großstadt"
	_add_environment()
	var solid := MeshGround.new()
	solid.name = "Solid"
	solid.grounds = {"grass": WheelGround.Ground.GRASS}
	solid.merge_meshes = true
	solid.merged_shadows = false
	_add(city, solid)
	streets = _group(solid, "Streets")
	var marking_ground := MeshGround.new()
	marking_ground.name = "Markings"
	marking_ground.solid = false
	marking_ground.merge_meshes = true
	marking_ground.merged_shadows = false
	_add(city, marking_ground)
	markings = marking_ground
	var plots := _group(solid, "Plots")
	buildings = _group(city, "Buildings")
	props = _group(city, "Props")
	_build_streets()
	for i in BLOCKS:
		for j in BLOCKS:
			var corner := Vector2(_line(i) + STREET, _line(j) + STREET)
			var size := PITCH - 2.0 * STREET
			var park := i == BLOCKS / 2 and j == BLOCKS / 2
			_add_plane(plots, corner + Vector2(size, size) / 2.0, Vector2(size, size), "grass" if park else "plot")
			if park:
				_build_park(corner, size)
			else:
				_build_block(corner, size, i, j)
	_build_outer_ring()
	# Ground under everything, seen only in the corners behind the curves.
	var reach := _line(BLOCKS) + STREET + OUTER_DEPTH
	_add_plane(plots, Vector2.ZERO, Vector2(reach, reach) * 2.0, "plot", -0.2)
	_add_bounds()
	var start := Marker3D.new()
	start.name = "Start"
	# On the right lane of a street, facing +X.
	start.transform = Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(_line(1) + 20.0, 0.2, _line(2) + 4.5))
	_add(city, start)
	var scene := PackedScene.new()
	var error := scene.pack(city)
	if error == OK:
		error = ResourceSaver.save(scene, OUT)
	print("saved %s: %s" % [OUT, error_string(error)])
	city.free()
	quit()


## Position of the middle line of street i, counted from the west or north.
func _line(i: int) -> float:
	return (i - BLOCKS / 2.0) * PITCH


func _build_streets() -> void:
	var last := BLOCKS
	for i in last + 1:
		for j in last + 1:
			var at := Vector3(_line(i), 0.0, _line(j))
			var on_edge_x := i == 0 or i == last
			var on_edge_z := j == 0 or j == last
			if on_edge_x and on_edge_z:
				# A curve; its middle lies inwards from the corner.
				var inward := Vector3(1.0 if i == 0 else -1.0, 0.0, 1.0 if j == 0 else -1.0)
				var turn := {Vector2(1, 1): PI, Vector2(-1, 1): PI / 2.0, Vector2(1, -1): -PI / 2.0, Vector2(-1, -1): 0.0}
				var angle: float = turn[Vector2(inward.x, inward.z)]
				_put(streets, "Street_Curve_4LaneShort", at + inward * STREET, angle)
				_put(markings, "Decal_Curve_4LaneShort_DoubleYellow", at + inward * STREET, angle)
			elif on_edge_x or on_edge_z:
				# A T junction; its stem points into the city.
				var angle := 0.0
				if j == 0:
					angle = PI
				elif i == 0:
					angle = -PI / 2.0
				elif i == last:
					angle = PI / 2.0
				_put(streets, "Street_TIntersection", at, angle)
			else:
				_put(streets, "Street_4WayIntersection", at)
	# Straight streets between them, west-east and north-south.
	for i in last:
		for j in last + 1:
			var corner_start := (i == 0) and (j == 0 or j == last)
			var corner_end := (i == last - 1) and (j == 0 or j == last)
			_build_street(_line(i), _line(i + 1), _line(j), corner_start, corner_end, false)
			_build_street(_line(i), _line(i + 1), _line(j), corner_start, corner_end, true)


## Pieces of street from one junction to the next; along Z when turned.
func _build_street(from: float, to: float, line: float, curve_start: bool, curve_end: bool, turned: bool) -> void:
	var start := from + (STREET if curve_start else JUNCTION)
	var end := to - (STREET if curve_end else JUNCTION)
	var angle := -PI / 2.0 if turned else 0.0
	var position := start
	while position < end - 0.01:
		var length := minf(6.0, end - position)
		var middle := position + length / 2.0
		var at := Vector3(line, 0.0, middle) if turned else Vector3(middle, 0.0, line)
		var scale := Vector3(length / 6.0, 1.0, 1.0)
		_put(streets, "Street_4Lane", at, angle, scale)
		_put(markings, "Decal_DoubleYellow_Straight", at, angle, scale)
		for side in [-3.0, 3.0]:
			var offset := Vector3(side, 0.0, 0.0) if turned else Vector3(0.0, 0.0, side)
			_put(markings, "Decal_BrokenLine_Straight", at + offset, angle, scale)
		position += length


## Buildings along the four sides of a block, fronts to the street.
func _build_block(corner: Vector2, size: float, i: int, j: int) -> void:
	# Taller towards the middle of the city.
	var centrality := 1.0 - Vector2(i - (BLOCKS - 1) / 2.0, j - (BLOCKS - 1) / 2.0).length() / BLOCKS
	var tallest := int(lerpf(8.0, 24.0, centrality))
	var depth_north := random.randi_range(6, 8) * 2.0
	var depth_south := random.randi_range(6, 8) * 2.0
	var depth_side := random.randi_range(6, 7) * 2.0
	var x0 := corner.x
	var z0 := corner.y
	# North and south rows span the whole block, their ends are corner houses.
	_build_row(Vector3(x0, 0, z0), Vector3.RIGHT, size, depth_north, PI, tallest)
	_build_row(Vector3(x0 + size, 0, z0 + size), Vector3.LEFT, size, depth_south, 0.0, tallest)
	var between := size - depth_north - depth_south
	_build_row(Vector3(x0, 0, z0 + size - depth_south), Vector3.FORWARD, between, depth_side, -PI / 2.0, tallest, false)
	_build_row(Vector3(x0 + size, 0, z0 + depth_north), Vector3.BACK, between, depth_side, PI / 2.0, tallest, false)


## A row of buildings starting at a point along the street, the street on its
## left. Turn is the rotation that makes a building's front face the street.
func _build_row(start: Vector3, along: Vector3, length: float, depth: float, turn: float, tallest: int, corners := true) -> void:
	var inward := along.rotated(Vector3.UP, -PI / 2.0)
	var position := 0.0
	var slots := []
	# Widths in parts of 2 m; finished models only away from the corners.
	while length - position >= 8.0:
		var left := length - position
		var width := 0.0
		var style := random.randi_range(0, 2)
		# Their sides are blank walls, so they never stand at a corner.
		var model_style := random.randi_range(CityBuilding.Style.LARGE_MODEL, CityBuilding.Style.SMALL_MODEL)
		var model_width: float = MODEL_WIDTHS[model_style]
		if not (corners and slots.is_empty()) and left - model_width >= 10.0 and random.randf() < 0.25:
			style = model_style
			width = model_width
		else:
			var parts := random.randi_range(5, 10)
			if left - parts * 2.0 < 8.0:
				parts = int(left / 2.0)
			width = parts * 2.0
		slots.append([style, width])
		position += width
	# The gap left over is shared out between the buildings.
	var gap := (length - position) / maxf(slots.size() - 1, 1)
	position = 0.0
	for slot: Array in slots:
		var building := CityBuilding.new()
		building.style = slot[0]
		var width: float = slot[1]
		var building_depth := depth
		if building.style < CityBuilding.Style.LARGE_MODEL:
			building.width = int(width / 2.0)
			building.depth = int(depth / 2.0)
			building.floors = random.randi_range(maxi(3, tallest / 3), tallest)
			building.variant = random.randi_range(0, 3)
		else:
			# Models keep their own depth, so their front stays at the street.
			building_depth = MODEL_DEPTHS[building.style]
		var centre := start + along * (position + width / 2.0) + inward * (building_depth / 2.0)
		building.transform = Transform3D(Basis(Vector3.UP, turn), centre)
		building.name = "Building"
		_add(buildings, building)
		position += width + gap


## Grass, trees and planters in the middle of the city.
func _build_park(corner: Vector2, size: float) -> void:
	var tree := load("res://nature/leafy_tree.tscn") as PackedScene
	var park := _group(city, "Park")
	for k in 22:
		var spot := Vector3(corner.x + random.randf_range(4.0, size - 4.0), 0.0, corner.y + random.randf_range(4.0, size - 4.0))
		# Keep the middle open.
		if Vector2(spot.x - corner.x - size / 2.0, spot.z - corner.y - size / 2.0).length() < 10.0:
			continue
		var node := tree.instantiate() as Node3D
		node.transform = Transform3D(Basis(Vector3.UP, random.randf() * TAU), spot)
		_add(park, node)
	for k in 4:
		var angle := k * PI / 2.0 + PI / 4.0
		var spot := Vector3(corner.x + size / 2.0, 0.0, corner.y + size / 2.0) + Vector3(cos(angle), 0, sin(angle)) * 6.0
		_put(props, "Prop_Planter_Single", spot, angle)


## Buildings facing the city from outside the ring road; they close it in.
func _build_outer_ring() -> void:
	var edge := _line(BLOCKS) + STREET
	for side in 4:
		var turn := side * PI / 2.0
		var basis := Basis(Vector3.UP, turn)
		# The north row runs west along the outer pavement and reaches outwards.
		_build_row(basis * Vector3(edge, 0.0, -edge), basis * Vector3.LEFT, 2.0 * edge, OUTER_DEPTH, turn, 14)
		# A tower fills the corner behind the curve.
		var corner := CityBuilding.new()
		corner.name = "Building"
		corner.style = random.randi_range(0, 2)
		corner.width = int(OUTER_DEPTH / 2.0)
		corner.depth = int(OUTER_DEPTH / 2.0)
		corner.floors = random.randi_range(10, 16)
		corner.position = basis * Vector3(edge + OUTER_DEPTH / 2.0, 0.0, -edge - OUTER_DEPTH / 2.0)
		corner.rotation.y = turn
		_add(buildings, corner)


## Invisible walls behind the outer buildings.
func _add_bounds() -> void:
	var reach := _line(BLOCKS) + STREET + OUTER_DEPTH
	var body := StaticBody3D.new()
	body.name = "Bounds"
	_add(city, body)
	for side in 4:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(2.0 * reach + 4.0, 40.0, 2.0)
		shape.shape = box
		var basis := Basis(Vector3.UP, side * PI / 2.0)
		shape.transform = Transform3D(basis, basis * Vector3(0.0, 20.0, reach + 1.0))
		_add(body, shape)


func _add_environment() -> void:
	var environment := WorldEnvironment.new()
	environment.name = "WorldEnvironment"
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.25, 0.45, 0.75)
	sky_material.sky_horizon_color = Color(0.68, 0.77, 0.85)
	sky_material.ground_bottom_color = Color(0.3, 0.32, 0.33)
	sky_material.ground_horizon_color = Color(0.68, 0.77, 0.85)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var settings := Environment.new()
	settings.background_mode = Environment.BG_SKY
	settings.sky = sky
	settings.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# Most of the streets lie in the shade; a pure sky light makes them blue.
	settings.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	settings.ambient_light_color = Color(0.8, 0.78, 0.74)
	settings.ambient_light_sky_contribution = 0.5
	# Haze hides where the city ends.
	settings.fog_enabled = true
	settings.fog_light_color = Color(0.68, 0.74, 0.82)
	settings.fog_density = 0.0015
	settings.fog_sky_affect = 0.0
	environment.environment = settings
	_add(city, environment)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	# High, so that the sun reaches into the streets.
	sun.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-62.0), deg_to_rad(-35.0), 0.0)), Vector3(0, 60, 0))
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 90.0
	_add(city, sun)


func _add_plane(parent: Node, centre: Vector2, size: Vector2, kind: String, height := -0.01) -> void:
	var plane := PlaneMesh.new()
	plane.size = size
	var material := StandardMaterial3D.new()
	material.resource_name = kind
	if kind == "grass":
		material.albedo_color = Color(0.36, 0.5, 0.24)
	else:
		material.albedo_texture = load(KIT + "T_Concrete_BaseColor.png")
		material.uv1_scale = Vector3(size.x / 4.0, size.y / 4.0, 1.0)
	plane.material = material
	var node := MeshInstance3D.new()
	node.name = kind.capitalize()
	node.mesh = plane
	# Just below the pavements, which overlap blocks at the junctions.
	node.position = Vector3(centre.x, height, centre.y)
	_add(parent, node)


func _put(parent: Node, part: String, at: Vector3, angle := 0.0, scale := Vector3.ONE) -> Node3D:
	var node := (load(KIT + part + ".gltf") as PackedScene).instantiate() as Node3D
	node.transform = Transform3D(Basis(Vector3.UP, angle).scaled_local(scale), at)
	_add(parent, node)
	return node


func _group(parent: Node, name: String) -> Node3D:
	var node := Node3D.new()
	node.name = name
	_add(parent, node)
	return node


func _add(parent: Node, node: Node) -> void:
	parent.add_child(node, true)
	node.owner = city
