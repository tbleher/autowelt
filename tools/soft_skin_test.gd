extends SceneTree
## Tests SoftSkin, the way animated models are drawn where Godot's own fails: for every kind
## of animal and several poses, each vertex must be where Godot puts it.
## Needs a real graphics chip (see CLAUDE.md), as Godot cannot give the poses without one.

const FOLDER := "res://nature/animals/species/"
const ANIMATIONS: Array[String] = ["Idle", "Gallop", "Walk"]


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var failed := false
	var time := 0
	var updates := 0
	for file in DirAccess.get_files_at(FOLDER):
		if not file.ends_with(".tres"):
			continue
		var spec: AnimalSpec = load(FOLDER + file)
		var model := spec.model.instantiate() as Node3D
		root.add_child(model)
		var player: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var worst := 0.0
		var converted := {}
		var poses: Array[Dictionary] = []
		for round_number in 2:
			for i in ANIMATIONS.size():
				player.play(ANIMATIONS[i])
				player.seek(0.3, true)
				await process_frame
				await process_frame
				if round_number == 0:
					poses.append(_get_baked(model))
					continue
				for soft: SoftSkin in converted:
					var begin := Time.get_ticks_usec()
					soft._update_bones()
					time += Time.get_ticks_usec() - begin
					updates += 1
					worst = maxf(worst, _compare(soft, poses[i][soft._instance]))
			if round_number == 0:
				SoftSkin.convert_model(model)
				for soft: SoftSkin in model.find_children("*", "SoftSkin", true, false):
					converted[soft] = true
		var good := worst < 0.01 and not converted.is_empty()
		failed = failed or not good
		print("%s %s: at most %.4f of its size off" % ["ok  " if good else "FAIL", file.get_basename(), worst])
		model.queue_free()
	print("%.0f us per update" % (float(time) / updates))
	print("FAIL soft skin" if failed else "PASS soft skin")
	quit(1 if failed else 0)


func _get_baked(model: Node3D) -> Dictionary:
	var result := {}
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin:
			var places: PackedVector3Array = []
			var baked := mesh.bake_mesh_from_current_skeleton_pose()
			for surface in baked.get_surface_count():
				places.append_array(baked.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX])
			result[mesh] = places
	return result


## The same sums as in soft_skin.gdshader. Returns the largest distance, as a share of the size.
func _compare(soft: SoftSkin, wanted: PackedVector3Array) -> float:
	var arrays := soft._instance.mesh.surface_get_arrays(0)
	var places: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if places.size() != wanted.size():
		return INF
	var rows: PackedVector4Array = soft._material.get_shader_parameter("bones")
	var box := AABB(wanted[0], Vector3.ZERO)
	var worst := 0.0
	for i in range(0, places.size(), 7):
		var place := Vector4(places[i].x, places[i].y, places[i].z, 1.0)
		var result := Vector3.ZERO
		for j in 4:
			var row := int(arrays[Mesh.ARRAY_CUSTOM0][i * 4 + j]) * 3
			var weight: float = arrays[Mesh.ARRAY_CUSTOM1][i * 4 + j]
			result += Vector3(rows[row].dot(place), rows[row + 1].dot(place), rows[row + 2].dot(place)) * weight
		worst = maxf(worst, result.distance_to(wanted[i]))
		box = box.expand(wanted[i])
	if not soft._instance.custom_aabb.encloses(box):
		print("     leaves its box: %s, %s" % [soft._instance.custom_aabb, box])
		return INF
	return worst / box.get_longest_axis_size()
