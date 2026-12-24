extends SceneTree
## Makes the animals lie down: "LieDown" (backwards for getting up) and "Sleep" (breathing) for
## every kind in ANIMALS, from its model, by turning the bones. Saved as animation libraries in
## nature/animals/sleep/, which the species refer to; the models stay as they are.
##   $G --headless --path . -s tools/make_sleep_animations.gd -- [name ...]
## Everything is worked out from the mesh: the body goes down until the belly is on the ground,
## the legs fold so that their joints lie on it, the neck bends until the head rests on its
## chin, and the tail falls to the ground and lies there.
## Lengths are in metres of the unscaled model; the animal's front is +Z.

const MODELS := "res://nature/animals/models/"
const FOLDER := "res://nature/animals/sleep/"
const FPS := 15.0
const LIE_DOWN_TIME := 2.4
const BREATH_TIME := 4.0
## How far the snout points down when the head rests, in degrees.
const SNOUT_DOWN := 8.0
## Share of the neck's bend per bone from the shoulders on: mostly there, or the neck rolls up.
const BEND: Array[float] = [0.65, 0.35, 0.0]

## paws: the front legs lie stretched forwards, as dogs do; otherwise the knees fold under.
## curl: how far the neck turns to the side, in degrees. limb: half the thickness of a leg.
## neck: the most it bends down, for animals whose head then rests on the paws or the chest.
## snout: how far the snout points down, instead of SNOUT_DOWN.
## tail: false for a stub that stays as it is.
const ANIMALS := {
	"alpaca": {"paws": false, "curl": 35.0, "limb": 0.16},
	"bull": {"paws": false, "curl": 45.0, "limb": 0.26},
	"cow": {"paws": false, "curl": 45.0, "limb": 0.26},
	"donkey": {"paws": false, "curl": 40.0, "limb": 0.17},
	"horse": {"paws": false, "curl": 40.0, "limb": 0.17},
	"white_horse": {"paws": false, "curl": 40.0, "limb": 0.17},
	"husky": {"paws": true, "curl": 25.0, "limb": 0.12, "neck": 50.0, "snout": 38.0},
	"shiba_inu": {"paws": true, "curl": 25.0, "limb": 0.12, "neck": 50.0, "snout": 38.0},
	"polar_bear": {"paws": true, "curl": 15.0, "limb": 0.2, "neck": 40.0, "snout": 28.0, "tail": false},
	"sheep": {"paws": false, "curl": 30.0, "limb": 0.25, "neck": 45.0},
	"pig": {"paws": false, "curl": 0.0, "limb": 0.3},
	"zebra": {"paws": false, "curl": 40.0, "limb": 0.08},
	"buffalo": {"paws": false, "curl": 40.0, "limb": 0.11},
	"ibex": {"paws": false, "curl": 0.0, "limb": 0.07, "neck": 50.0},
	"dragon": {"paws": true, "curl": 30.0, "limb": 0.035, "neck": 60.0, "snout": 20.0},
	"lion": {"paws": true, "curl": 20.0, "limb": 0.09, "neck": 60.0, "snout": 25.0},
}

## Joints of each leg from the top, without the side: the upper ones hang on the body, the
## foot is a bone of its own (a target for Blender's IK) that has to be carried along.
const LEGS := [
	{"front": ["FrontUpperLeg", "FrontLowerLeg", "IKFrontLeg"], "back": ["BackLeg", "BackUpperLeg", "BackLowerLeg", "IKBackLeg"]},
	{"front": ["FrontUpLeg", "FrontLowLeg", "FrontFoot"], "back": ["BackUpLeg", "BackLowLeg", "BackFoot"]},
	{"front": ["FrontUpLeg", "FrontElbow", "FrontLeg", "FrontFoot"], "back": ["HindUpLeg", "HindLeg", "HindHock", "HindFoot"]},
]
const NECK: PackedStringArray = ["Neck1", "Neck2", "Neck3", "Neck"]

var _skeleton: Skeleton3D
var _to_model: Transform3D
## The standing pose: the first frame of "Idle", in the model's space.
var _stand: Array[Transform3D] = []
var _names: Dictionary[String, int] = {}
## Each: joints (bone numbers), standing directions and lengths of the parts, lying directions.
var _legs: Array[Dictionary] = []
var _neck: Array[int] = []
var _head := -1
## Turns the head so that it is level on its chin, in degrees.
var _level := 0.0
var _tail: Array[int] = []
## Points of the mesh by what they belong to: [bones, weights, places in the bones' spaces].
var _belly: Array = []
var _head_points: Array = []
var _drop := 0.0
var _front_z := 0.0
var _back_z := 0.0
var _limb := 0.0
var _curl := 0.0
var _neck_pitch := 0.0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var names := OS.get_cmdline_user_args()
	for animal: String in (names if names else PackedStringArray(ANIMALS.keys())):
		await _make(animal, ANIMALS[animal])
	quit()


func _make(animal: String, settings: Dictionary) -> void:
	var model := (load(MODELS + animal + ".glb") as PackedScene).instantiate() as Node3D
	root.add_child(model)
	await process_frame
	_skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	_to_model = _skeleton.global_transform
	var player: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	player.play("Idle")
	player.advance(0.0)
	_stand.clear()
	_names.clear()
	for bone in _skeleton.get_bone_count():
		_names[_common_name(_skeleton.get_bone_name(bone))] = bone
		_stand.append(_to_model * _skeleton.get_bone_global_pose(bone))
	var polyfork := _names.has("Hips") and not _names.has("Body")
	if polyfork:
		_names["Body"] = _names["Hips"]
	_limb = settings.limb
	_curl = settings.curl
	_neck.clear()
	for name in NECK:
		if _names.has(name):
			_neck.append(_names[name])
	_head = _names["Head"]
	# The head's bone points along the snout.
	var snout := _stand[_head].basis.y if polyfork == false else _to_nose(model)
	_level = rad_to_deg(atan2(-snout.y, snout.z)) - (settings.get("snout", SNOUT_DOWN) as float)
	_tail.clear()
	if polyfork:
		for part: String in ["Tail", "TailMid", "TailTip"]:
			if _names.has(part):
				_tail.append(_names[part])
	while settings.get("tail", true) and _names.has("Tail%d" % (_tail.size() + 1)):
		_tail.append(_names["Tail%d" % (_tail.size() + 1)])
	_find_legs()
	_collect_points(model)

	# Down until the belly touches the ground (a little into it, as grass gives way).
	_neck_pitch = 0.0
	_drop = 0.0
	_drop = _lowest(_belly, _stand) + 0.04
	for leg in _legs:
		_fold(leg, settings.paws)
	# The neck down until the head rests.
	var low := 0.0
	var high: float = settings.get("neck", 120.0)
	for i in 12:
		_neck_pitch = (low + high) / 2.0
		if _lowest(_head_points, _pose(1.0, 1.0)) > 0.0:
			low = _neck_pitch
		else:
			high = _neck_pitch

	var prefix := str(player.get_node(player.root_node).get_path_to(_skeleton)) + ":"
	var library := AnimationLibrary.new()
	library.add_animation(&"LieDown", _make_lie_down(prefix))
	library.add_animation(&"Sleep", _make_sleep(prefix))
	var path := FOLDER + animal + ".res"
	var saved := ResourceSaver.save(library, path, ResourceSaver.FLAG_COMPRESS)
	print("%s: %s, body down %.2f m, neck bent %.0f°" % [path, error_string(saved), _drop, _neck_pitch])
	model.free()


## Polyfork's "LeftFrontLeg" is called "FrontLeg.L" here.
func _common_name(bone: String) -> String:
	for side: String in ["Left", "Right"]:
		if bone.begins_with(side):
			return bone.trim_prefix(side) + "." + side[0]
	return bone.replace("_", ".")


## From the head's bone to the foremost point of the head, for bones that do not point there.
func _to_nose(model: Node3D) -> Vector3:
	_collect_points(model)
	var nose := Vector3(0, 0, -INF)
	for parts: Array in _head_points:
		var at := Vector3.ZERO
		for part: Array in parts:
			at += _stand[part[0]] * (part[2] as Vector3) * part[1]
		if at.z > nose.z:
			nose = at
	return (nose - _stand[_head].origin).normalized()


func _find_legs() -> void:
	_legs.clear()
	for kind: Dictionary in LEGS:
		for part: String in kind:
			for side: String in [".L", ".R"]:
				var joints: Array[int] = []
				for name: String in kind[part]:
					if _names.has(name + side):
						joints.append(_names[name + side])
				if joints.size() < (kind[part] as Array).size():
					continue
				var leg := {"front": part == "front", "joints": joints, "stand": [], "length": [], "lie": []}
				for i in joints.size() - 1:
					var way := _stand[joints[i + 1]].origin - _stand[joints[i]].origin
					leg.stand.append(way.normalized())
					leg.length.append(way.length())
				leg.top = _stand[joints[0]].origin
				leg.foot = _stand[joints[-1]].origin.y
				_legs.append(leg)
				if leg.front:
					_front_z = leg.top.z
				else:
					_back_z = leg.top.z
	assert(_legs.size() == 4)


## Directions of the leg's parts when lying: zigzag, each joint on the ground.
func _fold(leg: Dictionary, paws: bool) -> void:
	var parts: int = leg.length.size()
	# Hooves fold back under the chest; paws and hind feet point forwards.
	var forwards := 1.0
	if leg.front and (paws or parts == 3) or not leg.front and parts == 2:
		forwards = -1.0
	var out := signf(leg.top.x)
	var height: float = leg.top.y - _drop
	for i in parts:
		var length: float = leg.length[i]
		var goal := _limb
		if not leg.front and parts == 3 and i == 0:
			goal = maxf(_limb, height * 0.5)  # the thigh stays beside the belly
		var down := clampf(height - goal, -length * 0.95, length * 0.95)
		# The first part spreads a little, so that the leg lies beside the body.
		var aside := 0.3 * length * out if i == 0 else 0.0
		var along := sqrt(maxf(length * length - down * down - aside * aside, 0.0))
		leg.lie.append(Vector3(aside, -down, along * forwards).normalized())
		height -= down
		forwards = 1.0 if leg.front and paws else -forwards


## Directions of a leg folded by this share.
func _directions(leg: Dictionary, folded: float) -> Array[Vector3]:
	var result: Array[Vector3] = []
	for i in leg.length.size():
		var from: Vector3 = leg.stand[i]
		var to: Vector3 = leg.lie[i]
		if folded >= 1.0:
			result.append(to)
			continue
		# Turn within the animal's length, through straight down, never through the body.
		var a := atan2(from.z, -from.y)
		var b := atan2(to.z, -to.y)
		var turn := lerpf(a, b, folded)
		var side := lerpf(from.x, to.x, folded)
		result.append(Vector3(side, -cos(turn) * sqrt(1.0 - side * side), sin(turn) * sqrt(1.0 - side * side)))
	return result


## Folds a leg just as far as its hip's height needs, so that nothing goes into the ground.
func _fold_for(leg: Dictionary, height: float, share: float) -> Array[Vector3]:
	if share >= 1.0:
		return _directions(leg, 1.0)
	if share <= 0.0:
		return _directions(leg, 0.0)
	for step in 41:
		var directions := _directions(leg, step / 40.0)
		var y := height
		var free := true
		for i in directions.size():
			y += directions[i].y * leg.length[i]
			var least: float = lerpf(leg.foot, minf(_limb, leg.foot), share) if i == directions.size() - 1 else _limb
			free = free and y >= least - 0.02
		if free:
			return directions
	return _directions(leg, 1.0)


## All bones in the model's space, the front and the back lowered by these shares.
func _pose(front: float, back: float, breath := 0.0) -> Array[Transform3D]:
	var down_front := _drop * front
	var down_back := _drop * back
	var tilt := atan2(down_front - down_back, _front_z - _back_z)
	var turn := Basis(Vector3.RIGHT, tilt)
	var pivot := Vector3(0, (_stand[_names["Body"]].origin.y + _drop), _back_z)
	var body := Transform3D(turn, pivot - turn * pivot + Vector3.DOWN * (down_back - breath))
	var poses: Array[Transform3D] = []
	poses.resize(_stand.size())
	var rest := smoothstep(0.3, 1.0, back)
	for bone in _stand.size():
		var parent := _skeleton.get_bone_parent(bone)
		if bone == _names["Body"]:
			poses[bone] = body * _stand[bone]
		elif parent < 0:
			poses[bone] = _stand[bone]
		else:
			poses[bone] = poses[parent] * _stand[parent].affine_inverse() * _stand[bone]
		if bone in _neck:
			var bend := BEND[_neck.find(bone)] if _neck.size() > 1 else 1.0
			_turn(poses, bone, Basis(Vector3.RIGHT, deg_to_rad(_neck_pitch * bend * rest)))
		elif bone == _head:
			# Level, whatever the neck does.
			_turn(poses, bone, Basis(Vector3.RIGHT, deg_to_rad((-_neck_pitch - _level) * rest)))
	_turn_neck_aside(poses, rest)
	_lay_tail(poses, rest)
	for leg in _legs:
		var joints: Array[int] = leg.joints
		var at := poses[joints[0]].origin
		var directions := _fold_for(leg, at.y, front if leg.front else back)
		for i in directions.size():
			var bone := joints[i]
			var turned := Basis(Quaternion(leg.stand[i], directions[i]))
			poses[bone] = Transform3D(turned * _stand[bone].basis, at)
			at += directions[i] * (leg.length[i] as float)
		# The foot goes along with the last part of the leg.
		var last := joints[-2]
		poses[joints[-1]] = poses[last] * _stand[last].affine_inverse() * _stand[joints[-1]]
	# Bones that hang on the feet.
	for bone in _stand.size():
		var parent := _skeleton.get_bone_parent(bone)
		for leg in _legs:
			if parent == leg.joints[-1]:
				poses[bone] = poses[parent] * _stand[parent].affine_inverse() * _stand[bone]
	return poses


## Turns the neck and all that hangs on it to the side, a part of it at each bone.
func _turn_neck_aside(poses: Array[Transform3D], rest: float) -> void:
	for joint in _neck:
		var at := poses[joint].origin
		var by := Basis(Vector3.UP, deg_to_rad(_curl * rest / _neck.size()))
		for bone in _stand.size():
			if _hangs_on(bone, joint):
				poses[bone] = Transform3D(by * poses[bone].basis, at + by * (poses[bone].origin - at))


func _hangs_on(bone: int, on: int) -> bool:
	while bone >= 0 and bone != on:
		bone = _skeleton.get_bone_parent(bone)
	return bone == on


## Lets the tail fall to the ground behind the animal and lie there, curling to the side.
func _lay_tail(poses: Array[Transform3D], rest: float) -> void:
	if _tail.is_empty():
		return
	var at := poses[_tail[0]].origin
	var aside := 0.0
	for i in _tail.size():
		var bone := _tail[i]
		var next := _stand[_tail[i + 1]].origin if i + 1 < _tail.size() else Vector3.INF
		var length := next.distance_to(_stand[bone].origin) if next.is_finite() else 0.0
		var stands := _stand[bone].basis.y.normalized()
		if length > 0.0:
			stands = (next - _stand[bone].origin).normalized()
		elif i > 0 and _names.has("TailTip"):
			stands = (_stand[bone].origin - _stand[_tail[i - 1]].origin).normalized()
		# Down steeply as long as there is height, but never below the ground.
		var down := clampf((at.y - _limb * 0.7) / maxf(length, 0.01), -0.3, 0.9) if length > 0.0 else 0.0
		aside += 0.35 * (1.0 - down)
		var lies := Vector3(sin(aside), 0.0, -cos(aside)) * sqrt(1.0 - down * down) + Vector3.DOWN * down
		var way := stands.lerp(lies, rest).normalized()
		poses[bone] = Transform3D(Basis(Quaternion(stands, way)) * _stand[bone].basis, at)
		at += way * length


func _turn(poses: Array[Transform3D], bone: int, by: Basis) -> void:
	poses[bone].basis = by * poses[bone].basis


## Sorts the mesh's points: those of the trunk and those of the head.
func _collect_points(model: Node3D) -> void:
	_belly = []
	_head_points = []
	var trunk: Array[int] = []
	for name: String in ["Body", "Back", "Torso", "Torso2", "Torso3", "Hips", "Shoulders", "Spine", "Chest"]:
		if _names.has(name):
			trunk.append(_names[name])
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mesh.skin == null:
			continue
		var binds: Array[Transform3D] = []
		var bones: Array[int] = []
		for i in mesh.skin.get_bind_count():
			var name := mesh.skin.get_bind_name(i)
			bones.append(_skeleton.find_bone(name) if name else mesh.skin.get_bind_bone(i))
			binds.append(mesh.skin.get_bind_pose(i))
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var each := weights.size() / points.size()
			for i in points.size():
				var parts := []
				var on_trunk := 0.0
				var on_head := 0.0
				for j in each:
					var weight := weights[i * each + j]
					if weight <= 0.0:
						continue
					var bind := indices[i * each + j]
					parts.append([bones[bind], weight, binds[bind] * points[i]])
					on_trunk += weight if bones[bind] in trunk else 0.0
					on_head += weight if bones[bind] == _head else 0.0
				if on_trunk > 0.7:
					_belly.append(parts)
				elif on_head > 0.7:
					_head_points.append(parts)


## Height of the lowest of these points in a pose.
func _lowest(points: Array, poses: Array[Transform3D]) -> float:
	var lowest := INF
	for parts: Array in points:
		var y := 0.0
		for part: Array in parts:
			y += (poses[part[0]] * (part[2] as Vector3)).y * part[1]
		lowest = minf(lowest, y)
	return lowest


func _make_lie_down(prefix: String) -> Animation:
	var animation := Animation.new()
	animation.length = LIE_DOWN_TIME
	var frames := roundi(LIE_DOWN_TIME * FPS)
	for frame in frames + 1:
		var t := float(frame) / frames
		# First onto the front knees, then the hindquarters.
		_key(animation, prefix, t * LIE_DOWN_TIME, _pose(smoothstep(0.0, 0.6, t), smoothstep(0.3, 1.0, t)))
	return animation


func _make_sleep(prefix: String) -> Animation:
	var animation := Animation.new()
	animation.length = BREATH_TIME
	animation.loop_mode = Animation.LOOP_LINEAR
	var frames := 12
	for frame in frames + 1:
		var t := float(frame) / frames
		_key(animation, prefix, t * BREATH_TIME, _pose(1.0, 1.0, _limb * 0.2 * (0.5 - 0.5 * cos(TAU * t))))
	return animation


func _key(animation: Animation, prefix: String, time: float, poses: Array[Transform3D]) -> void:
	for bone in _stand.size():
		var parent := _skeleton.get_bone_parent(bone)
		var above := poses[parent] if parent >= 0 else _to_model
		var local := above.affine_inverse() * poses[bone]
		var path := NodePath(prefix + _skeleton.get_bone_name(bone))
		var rotation := animation.find_track(path, Animation.TYPE_ROTATION_3D)
		if rotation < 0:
			rotation = animation.add_track(Animation.TYPE_ROTATION_3D)
			animation.track_set_path(rotation, path)
			animation.track_set_path(animation.add_track(Animation.TYPE_POSITION_3D), path)
		animation.rotation_track_insert_key(rotation, time, local.basis.orthonormalized().get_rotation_quaternion())
		animation.position_track_insert_key(rotation + 1, time, local.origin)
