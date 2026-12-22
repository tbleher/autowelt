extends SceneTree
## Makes nature/animals/models/sheep.glb from the sheep of Quaternius' "LowPoly Animated
## Animals" (CC0, https://quaternius.itch.io/lowpoly-animated-animals):
##   $G --headless --path . -s tools/make_sheep.gd -- <folder of the pack>/FBX/Sheep.fbx
## Then --import. The model comes with "Idle" and "Jump" only; the walk, the gallop and the
## grazing are added here by turning the bones, and the materials become matt.
## The hooves hang on bones of their own (targets for Blender's IK), which follow the legs.

const OUT := "res://nature/animals/models/sheep.glb"
const FPS := 30.0
const LEGS: PackedStringArray = ["FrontLeg.L", "FrontLeg.R", "BackLeg.L", "BackLeg.R"]

## Seconds per step cycle, how far the upper legs swing forwards and back, the share
## of the cycle a hoof is on the ground, how far the knees bend while a leg swings, the
## body's bobbing, its pitching (gallop) and when each leg starts (left hind leg first).
const GAITS := {
	"Walk": {"time": 1.0, "swing": 17.0, "stance": 0.65, "knee": 38.0, "bob": 0.05, "pitch": 0.0,
			"start": {"BackLeg.L": 0.0, "FrontLeg.L": 0.25, "BackLeg.R": 0.5, "FrontLeg.R": 0.75}},
	"Gallop": {"time": 0.45, "swing": 30.0, "stance": 0.38, "knee": 60.0, "bob": 0.12, "pitch": 6.0,
			"start": {"BackLeg.L": 0.0, "BackLeg.R": 0.08, "FrontLeg.L": 0.48, "FrontLeg.R": 0.56}},
}

var _skeleton: Skeleton3D
## From the skeleton's space to the model's (the Armature node scales it 100 times).
var _to_model: Transform3D
var _track_prefix := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("Give the path of Sheep.fbx")
		quit(1)
		return
	var document := FBXDocument.new()
	var state := FBXState.new()
	if document.append_from_file(args[0], state) != OK:
		push_error("Cannot read " + args[0])
		quit(1)
		return
	var scene := document.generate_scene(state)
	root.add_child(scene)
	_skeleton = scene.find_children("*", "Skeleton3D", true, false)[0]
	var node: Node3D = _skeleton
	while node != scene:
		_to_model = node.transform * _to_model
		node = node.get_parent()
	var player: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
	_track_prefix = str(player.get_node(player.root_node).get_path_to(_skeleton)) + ":"
	var library := player.get_animation_library(&"")
	for old in library.get_animation_list():
		var animation := library.get_animation(old)
		library.remove_animation(old)
		# "Armature|Idle" -> "Idle"; the jump is not used.
		if String(old).ends_with("Idle"):
			library.add_animation(&"Idle", animation)
	for gait: String in GAITS:
		library.add_animation(gait, _make_gait(GAITS[gait]))
		print("%s: the hooves move at %.2f m/s (walk_stride / run_stride)" % [gait, _stride(GAITS[gait])])
	library.add_animation(&"Eating", _make_eating())

	for mesh: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(surface) as BaseMaterial3D
			if material:
				material.metallic = 0.0
				material.roughness = 1.0
	_skeleton.reset_bone_poses()
	var gltf := GLTFDocument.new()
	var out_state := GLTFState.new()
	if gltf.append_from_scene(scene, out_state) != OK or gltf.write_to_filesystem(out_state, OUT) != OK:
		push_error("Cannot write " + OUT)
		quit(1)
		return
	print("Saved ", OUT)
	quit()


## Global poses of all bones for these turns (around the animal's left-right axis, X)
## and these moves (in metres of the model, before its 100x scale).
func _pose(turns: Dictionary, moves: Dictionary) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	for bone in _skeleton.get_bone_count():
		var parent := _skeleton.get_bone_parent(bone)
		var pose := (poses[parent] if parent >= 0 else Transform3D()) * _skeleton.get_bone_rest(bone)
		var name := _skeleton.get_bone_name(bone)
		pose.basis = Basis(Vector3.RIGHT, deg_to_rad(turns.get(name, 0.0))) * pose.basis
		pose.origin += moves.get(name, Vector3.ZERO)
		poses.append(pose)
	# The hooves are no children of the legs: carry each along with its lower leg.
	for leg in LEGS:
		var side := leg.get_slice(".", 1)
		var lower := _skeleton.find_bone(leg.replace("Leg", "LowLeg"))
		var hoof := _skeleton.find_bone(leg.get_slice("Leg", 0) + "Foot." + side)
		poses[hoof] = poses[lower] * _skeleton.get_bone_global_rest(lower).affine_inverse() \
				* _skeleton.get_bone_global_rest(hoof)
	return poses


## Keys the local poses of all bones at `time`.
func _key(animation: Animation, time: float, poses: Array[Transform3D]) -> void:
	for bone in _skeleton.get_bone_count():
		var parent := _skeleton.get_bone_parent(bone)
		var local := (poses[parent].affine_inverse() if parent >= 0 else Transform3D()) * poses[bone]
		var path := NodePath(_track_prefix + _skeleton.get_bone_name(bone))
		var rotation := animation.find_track(path, Animation.TYPE_ROTATION_3D)
		if rotation < 0:
			rotation = animation.add_track(Animation.TYPE_ROTATION_3D)
			animation.track_set_path(rotation, path)
			var position := animation.add_track(Animation.TYPE_POSITION_3D)
			animation.track_set_path(position, path)
		animation.rotation_track_insert_key(rotation, time, local.basis.get_rotation_quaternion())
		animation.position_track_insert_key(rotation + 1, time, local.origin)


## How far the upper leg is turned forwards (negative) and the knee bent, at `phase`.
func _leg_at(gait: Dictionary, phase: float) -> Vector2:
	var stance: float = gait.stance
	if phase < stance:
		# On the ground: from front to back, at an even pace.
		return Vector2(lerpf(-gait.swing, gait.swing, phase / stance), 0.0)
	var t := (phase - stance) / (1.0 - stance)
	return Vector2(lerpf(gait.swing, -gait.swing, smoothstep(0.0, 1.0, t)), sin(PI * t) * gait.knee)


func _make_gait(gait: Dictionary) -> Animation:
	var animation := Animation.new()
	animation.length = gait.time
	animation.loop_mode = Animation.LOOP_LINEAR
	var frames := roundi(gait.time * FPS)
	for frame in frames + 1:
		var phase := float(frame) / frames
		var turns := {}
		for leg in LEGS:
			var at := _leg_at(gait, fposmod(phase - gait.start[leg], 1.0))
			turns[leg.replace("Leg", "UpLeg")] = at.x
			# Front knees bend the hoof backwards, hind hocks too, but less.
			turns[leg.replace("Leg", "LowLeg")] = at.y * (1.0 if leg.begins_with("Front") else 0.7)
		turns["Body"] = sin(TAU * phase) * gait.pitch
		# Two bobs per step cycle, lowest when the most legs carry.
		var lift: float = (0.5 - 0.5 * cos(TAU * 2.0 * phase)) * gait.bob
		var moves := {"Body": _to_model.basis.inverse() * Vector3.UP * lift}
		_key(animation, phase * gait.time, _pose(turns, moves))
	return animation


func _make_eating() -> Animation:
	var animation := Animation.new()
	animation.length = 2.0
	animation.loop_mode = Animation.LOOP_LINEAR
	for frame in 61:
		var t := frame / 30.0
		var chew := sin(TAU * t * 2.0) * 3.0
		_key(animation, t, _pose({"Shoulders": 40.0, "Neck": 50.0, "Head": -30.0 + chew}, {}))
	return animation


## Speed of a hoof on the ground, in metres of the unscaled model per second.
func _stride(gait: Dictionary) -> float:
	var foot := _skeleton.find_bone("FrontFoot.L")
	var start := _pose({"FrontUpLeg.L": -gait.swing}, {})[foot].origin
	var end := _pose({"FrontUpLeg.L": gait.swing}, {})[foot].origin
	var distance := (_to_model.basis * (end - start)).length()
	return distance / (gait.stance * gait.time)
