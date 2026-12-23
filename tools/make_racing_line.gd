extends SceneTree
## Works out the racing line of a level from the middle of the road in routes.json:
##   $G --headless --path . -s tools/make_racing_line.gd -- circuit res://world/circuit/circuit.tscn
## Measures the asphalt beside the route and moves the line within it so that the bends get as
## wide as possible. Saved as racing_line.tres beside the level. Run it again after changing the track.

## The middle of a car keeps this far from the edge of the asphalt.
const EDGE := 1.7
## Asphalt further away is another part of the track, such as the pit lane.
const MAX_ROOM := 7.0
const ROUNDS := 6000


func _initialize() -> void:
	_run()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var level := (load(args[1]) as PackedScene).instantiate() as Node3D
	root.add_child(level)
	for i in 5:
		await physics_frame
	var folder: String = (get_script() as Script).resource_path.get_base_dir()
	var route: Array = JSON.parse_string(FileAccess.get_file_as_string(folder + "/routes.json"))[args[0]]
	var line := RacingLine.new()
	for p: Array in route:
		line.points.append(Vector3(p[0], p[1], p[2]))
	var count := line.size()
	var middle := line.points.duplicate()
	var sides: PackedVector3Array = []
	var rooms: Array[PackedFloat32Array] = [[], []]
	var space := root.get_world_3d().direct_space_state
	for i in count:
		var side := line.leftwards(i)
		sides.append(side)
		for k in 2:
			var room := 0.0
			while room < MAX_ROOM + EDGE:
				var at := middle[i] + side * (room + 0.25) * (1.0 if k == 0 else -1.0)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.5, at + Vector3.DOWN * 4.0, 1))
				if not _is_road(hit, space) or absf(hit.position.y - middle[i].y) > 1.0:
					break
				room += 0.25
			rooms[k].append(maxf(room - EDGE, 0.0))
	# No sudden changes of the room, such as at the pit lane's entrance.
	for k in 2:
		for i in count * 2:
			rooms[k][i % count] = minf(rooms[k][i % count], rooms[k][posmod(i - 1, count)] + 0.3)
		for i in range(count * 2, 0, -1):
			rooms[k][i % count] = minf(rooms[k][i % count], rooms[k][(i + 1) % count] + 0.3)

	# Each point moves sideways to where the line bends least.
	var offsets: PackedFloat32Array = []
	offsets.resize(count)
	for round in ROUNDS:
		for i in count:
			var wanted := (4.0 * (line.point(i - 1) + line.point(i + 1)) - line.point(i - 2) - line.point(i + 2)) / 6.0
			offsets[i] = clampf((wanted - middle[i]).dot(sides[i]), -rooms[1][i], rooms[0][i])
			line.points[i] = middle[i] + sides[i] * offsets[i]
	var narrowest := INF
	for i in count:
		line.left.append(rooms[0][i] - offsets[i])
		line.right.append(rooms[1][i] + offsets[i])
		narrowest = minf(narrowest, rooms[0][i] + rooms[1][i])
		var from := line.points[i] + Vector3.UP * 1.5
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 4.0, 1))
		if hit:
			line.points[i].y = hit.position.y
	var tightest := INF
	var before := INF
	var plain := RacingLine.new()
	plain.points = middle
	for i in count:
		tightest = minf(tightest, line.radius(i))
		before = minf(before, plain.radius(i))
	var path := args[1].get_base_dir().path_join("racing_line.tres")
	print("%s: %s, %d points, %.0f m, road at least %.1f m wide, tightest bend %.1f m (middle of the road %.1f m)" % [
		path, error_string(ResourceSaver.save(line, path)), count, line.get_length(), narrowest + 2.0 * EDGE, tightest, before])
	quit()


## Asphalt, or asphalt just below: in one bend of the circuit's model grass covers the road by 2 cm.
func _is_road(hit: Dictionary, space: PhysicsDirectSpaceState3D) -> bool:
	if hit.is_empty() or not hit.collider is GroundBody or hit.normal.y < 0.9:
		return false
	if hit.collider.ground == WheelGround.Ground.ASPHALT:
		return true
	var from: Vector3 = hit.position + Vector3.UP * 0.5
	var below := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 0.58, 1, [hit.rid]))
	return not below.is_empty() and below.collider is GroundBody and below.collider.ground == WheelGround.Ground.ASPHALT
