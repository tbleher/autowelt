extends SceneTree
## Builds world/circuit/circuit.tscn around vinish.dev's "Race Circuit with Pit
## Lane" (world/circuit/model/circuit.glb). Run once:
##   godot --headless --path . -s tools/make_circuit.gd
## Afterwards the scene is the source; do not run this over the user's edits.
## The race cars on the grid and on the track are skipped in the model's import
## settings: standing still, they would block the lap.

const MODEL := "res://world/circuit/model/circuit.glb"
const OUT := "res://world/circuit/circuit.tscn"
## Extent of the model, in metres around the origin.
const HALF_SIZE := Vector2(130, 100)
const WALL_HEIGHT := 20.0
## Pole position, heading along the start straight (+X).
const START := Vector3(-30.7, 2.6, -45.5)


func _initialize() -> void:
	if FileAccess.file_exists(OUT) and not OS.get_cmdline_user_args().has("overwrite"):
		push_error("%s exists; add -- overwrite to replace it" % OUT)
		quit(1)
		return
	var root := Node3D.new()
	root.name = "Circuit"
	root.set_script(load("res://world/level.gd"))
	root.set("display_name", "Grand-Prix-Kurs")

	var track := (load("res://world/race_track/race_track.tscn") as PackedScene).instantiate()
	for name: String in ["WorldEnvironment", "Sun"]:
		var node := track.get_node(name).duplicate()
		if node is WorldEnvironment:
			node.environment = node.environment.duplicate(true)
		_add(root, node)
	track.free()

	var ground := Node3D.new()
	ground.name = "Ground"
	ground.set_script(load("res://world/mesh_ground.gd"))
	var grounds: Dictionary[String, WheelGround.Ground] = {
		"Grass_Track": WheelGround.Ground.GRASS,
		"Bank_Grass": WheelGround.Ground.GRASS,
		"Gravel_Trap": WheelGround.Ground.GRAVEL,
		"Dirt": WheelGround.Ground.DIRT,
		"Base_Earth": WheelGround.Ground.DIRT,
	}
	ground.set("grounds", grounds)
	# Run-off braking, so that cutting across the grass does not pay.
	var slowing: Dictionary[WheelGround.Ground, float] = {
		WheelGround.Ground.GRASS: 0.2, WheelGround.Ground.DIRT: 0.2, WheelGround.Ground.GRAVEL: 0.32}
	var slow_above: Dictionary[WheelGround.Ground, float] = {
		WheelGround.Ground.GRASS: 20.0, WheelGround.Ground.DIRT: 20.0, WheelGround.Ground.GRAVEL: 10.0}
	ground.set("slowing", slowing)
	ground.set("slow_above", slow_above)
	# Leaves and bushes would stop the car in mid-air; the trunks stay solid.
	var not_solid: Array[String] = ["Tree_Leaf", "Pine_Dark", "Bush_Green", "Flood_Glow"]
	ground.set("not_solid", not_solid)
	ground.set("merge_meshes", true)
	_add(root, ground)
	var model := (load(MODEL) as PackedScene).instantiate()
	model.name = "Model"
	_add(ground, model)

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
		body.position = Vector3(0, WALL_HEIGHT / 2.0, sign * (HALF_SIZE.y + 0.5)) if along_x \
				else Vector3(sign * (HALF_SIZE.x + 0.5), WALL_HEIGHT / 2.0, 0)
		var collision := CollisionShape3D.new()
		collision.name = "Shape"
		collision.shape = shape
		_add(walls, body)
		_add(body, collision)

	# Lap timing: the chequered line, then checkpoints far from other parts
	# of the track. The line reaches over the pit lane, which also counts.
	var laps := Node3D.new()
	laps.name = "LapTimer"
	laps.set_script(load("res://world/lap_timer.gd"))
	_add(root, laps)
	for gate: Array in [
			["Finish", Vector3(-20.0, 2.0, -45.25), Vector2(1.0, 0.0), 25.0],
			["Checkpoint1", Vector3(78.0, 2.0, 26.9), Vector2(-0.96, 0.28), 15.0],
			["Checkpoint2", Vector3(-62.8, 2.0, 65.2), Vector2(-0.89, -0.45), 15.0],
			# In the bends on the left, which a straight line across the grass
			# skips; wide enough for cutting the inside of the bend itself.
			["Checkpoint3", Vector3(-100.7, 2.0, -30.2), Vector2(0.03, -1.0), 22.0]]:
		var marker := Marker3D.new()
		marker.name = gate[0]
		marker.set_script(load("res://world/lap_gate.gd"))
		var heading: Vector2 = gate[2]
		marker.transform = Transform3D(Basis(Vector3.UP, atan2(heading.x, heading.y)), gate[1])
		marker.set("half_width", gate[3])
		_add(laps, marker)

	var start := Marker3D.new()
	start.name = "Start"
	# The car faces the marker's +Z.
	start.transform = Transform3D(Basis(Vector3.UP, PI / 2.0), START)
	_add(root, start)

	var scene := PackedScene.new()
	var error := scene.pack(root)
	if error == OK:
		error = ResourceSaver.save(scene, OUT)
	print("saved %s: %s" % [OUT, error_string(error)])
	root.free()
	quit(0 if error == OK else 1)


func _add(parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = parent.owner if parent.owner else parent
