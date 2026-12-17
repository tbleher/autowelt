extends SceneTree
## Builds world/tokyo/tokyo.tscn from the PLATEAU models in world/tokyo/model/
## (made by tools/citygml_to_gltf.py, see world/tokyo/README.md). Run once:
##   godot --headless --path . -s tools/make_tokyo.gd
## Afterwards the scene is the source; do not run this over the user's edits.

const MODEL := "res://world/tokyo/model/"
const OUT := "res://world/tokyo/tokyo.tscn"
## Extent of the terrain (dem.glb), in metres around the origin.
const HALF_SIZE := Vector2(565, 462)
const SEA_LEVEL := 0.0
const WALL_HEIGHT := 40.0
## Start on the road along the east side of Takeshiba, heading south-east.
const START := Vector3(15.36, 3.0, -65.65)
const START_TOWARDS := Vector3(19.18, 3.0, -61.03)


func _initialize() -> void:
	if FileAccess.file_exists(OUT) and not OS.get_cmdline_user_args().has("overwrite"):
		push_error("%s exists; add -- overwrite to replace it" % OUT)
		quit(1)
		return
	var root := Node3D.new()
	root.name = "Tokyo"
	root.set_script(load("res://world/level.gd"))
	root.set("display_name", "Tokio")

	var city := (load("res://world/megacity/megacity.tscn") as PackedScene).instantiate()
	for name: String in ["WorldEnvironment", "Sun"]:
		var node := city.get_node(name).duplicate()
		if node is WorldEnvironment:
			node.environment = node.environment.duplicate(true)
		_add(root, node)
	city.free()
	var sun := root.get_node("Sun") as DirectionalLight3D
	sun.position = Vector3(0, 100, 0)

	# Roads and terrain: solid, merged per area, without shadows.
	var ground := _mesh_ground("Ground", {
		"AuxiliaryTrafficArea_5000": WheelGround.Ground.GRASS,  # planting strips
		"Seabed": WheelGround.Ground.SAND,
	}, true, false)
	_add(root, ground)
	for model in ["dem", "tran", "rwy"]:
		_add(ground, _model(model))
	# Buildings and bridges: solid, with shadows.
	var buildings := _mesh_ground("Buildings", {}, true, true)
	_add(root, buildings)
	for model in ["bldg", "brid"]:
		_add(buildings, _model(model))
	# Street furniture and trees: only drawn; poles and trunks would catch the car.
	var decor := _mesh_ground("Decor", {}, false, true)
	_add(root, decor)
	for model in ["frn", "veg"]:
		_add(decor, _model(model))

	var water := (load("res://world/lake/water.tscn") as PackedScene).instantiate()
	water.name = "Sea"
	water.position.y = SEA_LEVEL
	water.set("size", HALF_SIZE * 2.0)
	_add(root, water)

	var walls := Node3D.new()
	walls.name = "Walls"
	_add(root, walls)
	for side in 4:
		var along_x := side < 2
		var sign := 1.0 if side % 2 == 0 else -1.0
		var shape := BoxShape3D.new()
		shape.size = Vector3(HALF_SIZE.x * 2.0 + 2.0, WALL_HEIGHT, 1.0) if along_x \
				else Vector3(1.0, WALL_HEIGHT, HALF_SIZE.y * 2.0 + 2.0)
		var body := StaticBody3D.new()
		body.name = "Wall%d" % side
		body.position = Vector3(0, WALL_HEIGHT / 2.0 - 5.0, sign * (HALF_SIZE.y + 0.5)) if along_x \
				else Vector3(sign * (HALF_SIZE.x + 0.5), WALL_HEIGHT / 2.0 - 5.0, 0)
		var collision := CollisionShape3D.new()
		collision.name = "Shape"
		collision.shape = shape
		_add(walls, body)
		_add(body, collision)

	var start := Marker3D.new()
	start.name = "Start"
	# The car faces the marker's +Z, so -Z points away from the way ahead.
	start.transform = Transform3D(Basis.looking_at(START - START_TOWARDS), START)
	_add(root, start)

	var scene := PackedScene.new()
	var error := scene.pack(root)
	if error == OK:
		error = ResourceSaver.save(scene, OUT)
	print("saved %s: %s" % [OUT, error_string(error)])
	root.free()
	quit(0 if error == OK else 1)


func _mesh_ground(name: String, grounds: Dictionary, solid: bool, shadows: bool) -> Node3D:
	var node := Node3D.new()
	node.name = name
	node.set_script(load("res://world/mesh_ground.gd"))
	var typed: Dictionary[String, WheelGround.Ground] = {}
	typed.assign(grounds)
	node.set("grounds", typed)
	node.set("solid", solid)
	node.set("merge_meshes", true)
	node.set("merged_shadows", shadows)
	return node


func _model(name: String) -> Node3D:
	var node := (load(MODEL + name + ".glb") as PackedScene).instantiate()
	node.name = name.to_pascal_case()
	return node


func _add(parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = parent.owner if parent.owner else parent
