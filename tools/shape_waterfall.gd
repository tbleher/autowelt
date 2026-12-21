extends SceneTree
## Shapes the hills' terrain around every Waterfall in the level: level with the top of
## the rock behind it (flat under its stream), the floor of the bay in front, a pool where
## the water lands, mud on the way in, and back into the old ground around it.
## Changes only these places and saves the regions it changed.
##   $G --headless --path . -s tools/shape_waterfall.gd
## Close the editor first: it would save its own copy of the terrain. It blends into the
## ground it finds, so before running it again, take the changed regions out of git as
## they were before (they also hold any later edits there).

const DIRECTORY := "res://world/terrain_data"
## How far beyond the ends of the bay the ground is changed.
const AROUND := 9.0

var _noise := FastNoiseLite.new()


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://world/hills_world.tscn")
	await create_timer(0.5).timeout
	var data: Terrain3DData = root.find_children("*", "Terrain3D", true, false)[0].data
	_noise.seed = 5
	_noise.frequency = 0.25
	var changed := {}
	for fall: Waterfall in root.find_children("*", "Waterfall", true, false):
		_shape(data, fall, changed)
	data.calc_height_range(true)
	for location: Vector2i in changed:
		data.get_region(location).set_modified(true)
		data.save_region(location, DIRECTORY, false)
		print("Saved region ", location)
	quit()


func _shape(data: Terrain3DData, fall: Waterfall, changed: Dictionary) -> void:
	var inverse := fall.global_transform.affine_inverse()
	var floor_height := fall.global_position.y
	var half := fall.width / 2.0
	var reach := half + AROUND + fall.stream_length + 10.0
	var middle := fall.global_position.round()
	var land := fall.landing()
	# The pool reaches from before the water to the lake, with gentle slopes, so that
	# cars can drive in and out on both sides.
	var pool_middle := land + 2.5
	var pool_size := Vector2(fall.fall_width / 2.0 + 2.0, 5.5)
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var place := middle + Vector3(dx, 0, dz)
			var at := inverse * place
			var x := at.x
			var z := at.z
			var side := absf(x)
			if side > half + AROUND or z > fall.bay_depth + 10.0 or z < -fall.stream_length - 8.0:
				continue
			var old := data.get_height(place)
			if is_nan(old):
				continue
			var face := fall.distance_from_face(x, z)
			# Back to the old ground beyond the ends of the bay.
			var away := smoothstep(half, half + AROUND, side)
			var new: float
			var paint := -1
			var overlay := -1
			var blend := 0.0
			if face < -Waterfall.BEHIND:
				var top := floor_height + fall.rock_height(x)
				# The stream runs in a dip with sloping sides.
				var stream := smoothstep(fall.fall_width / 2.0 + 6.0, fall.fall_width / 2.0 + 1.0, side)
				var under_stream := stream > 0.5
				var back := lerpf(smoothstep(Waterfall.BEHIND + 1.0, Waterfall.BEHIND + 7.0, -face),
						smoothstep(fall.stream_length, fall.stream_length + 6.0, -z), stream)
				new = lerpf(top, old, back)
				# Where the hill is higher than the rock, it rises steeply behind it, instead of
				# being dug away (beside the stream, which needs its level ground).
				var steep := minf(old, top + (-face - Waterfall.BEHIND) * 1.5)
				new = lerpf(maxf(new, steep), new, stream)
				if under_stream and back < 0.5:
					paint = WheelGround.Ground.ROCK
					overlay = WheelGround.Ground.GRAVEL
					blend = clampf(0.5 + _noise.get_noise_2d(place.x, place.z), 0.0, 1.0)
			elif face < -0.2:
				# Hidden behind the foot of the rock.
				new = floor_height
			else:
				var mouth := smoothstep(fall.bay_depth + 1.0, fall.bay_depth + 8.0, z)
				new = lerpf(floor_height, old, mouth)
				# Towards the lake it opens into a channel.
				var pool := Vector2(x / pool_size.x, minf(z - pool_middle, 0.0) / pool_size.y).length()
				var deep := clampf((1.0 - pool) / 0.55, 0.0, 1.0)
				if deep > 0.0:
					new = minf(new, lerpf(floor_height - (fall.pool_depth + 0.35) * deep, old, mouth))
				if deep > 0.3:
					paint = WheelGround.Ground.SAND
				elif z < fall.landing() - 2.0 and side < half - 1.0:
					# Wet pebbles behind the water.
					paint = WheelGround.Ground.GRAVEL
					overlay = WheelGround.Ground.ROCK
					blend = clampf(0.3 + _noise.get_noise_2d(place.x, place.z) * 0.6, 0.0, 1.0)
				elif mouth < 0.7:
					# Muddy puddles on the way in, so that there is something to wash off.
					paint = WheelGround.Ground.DIRT
					overlay = WheelGround.Ground.MUD
					blend = smoothstep(-0.1, 0.25, _noise.get_noise_2d(place.x, place.z))
			new = lerpf(new, old, away)
			if not is_equal_approx(new, old):
				data.set_height(place, new)
				changed[data.get_region_location(place)] = true
			if paint >= 0 and away < 0.6:
				data.set_control_auto(place, false)
				data.set_control_base_id(place, paint)
				data.set_control_overlay_id(place, overlay if overlay >= 0 else paint)
				data.set_control_blend(place, blend)
				changed[data.get_region_location(place)] = true
