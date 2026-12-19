extends SceneTree
## Opens the hills' terrain at both entrances of every Tunnel in the level: digs the
## way in down to the floor, covers the arch behind the entrance with ground and
## makes the holes. Changes only these places and saves the regions it changed.
##   $G --headless --path . -s tools/cut_tunnel.gd
## Close the editor first: it would save its own copy of the terrain. The ground
## that was there before comes back only from git.

const DIRECTORY := "res://world/terrain_data"


func _initialize() -> void:
	_run()


func _run() -> void:
	change_scene_to_file("res://world/hills_world.tscn")
	await create_timer(0.5).timeout
	var data: Terrain3DData = root.find_children("*", "Terrain3D", true, false)[0].data
	var changed := {}
	for tunnel: Tunnel in root.find_children("*", "Tunnel", true, false):
		for end: float in [-1.0, 1.0]:
			_open(data, tunnel, end, changed)
	data.calc_height_range(true)
	for location: Vector2i in changed:
		data.get_region(location).set_modified(true)
		data.save_region(location, DIRECTORY, false)
		print("Saved region ", location)
	quit()


func _open(data: Terrain3DData, tunnel: Tunnel, end: float, changed: Dictionary) -> void:
	var front := tunnel.global_transform * Vector3(0, 0, end * tunnel.length / 2.0)
	var out := (tunnel.global_basis.z * end).round()
	var side := out.cross(Vector3.UP).round()
	var floor_height := tunnel.global_position.y
	var half := tunnel.width / 2.0
	# The ground in front reaches into the walls beside the way in.
	var way := floori(half + Tunnel.WING_GAP + Tunnel.WING_THICKNESS / 2.0)
	# Level with the roof of the entrance, or cars get stuck in the dip behind it.
	var cover := tunnel.height + Tunnel.BLOCK_TOP - 0.05
	var length := tunnel.wing_length + 4.0
	for s in range(-18, 19):
		for o in range(-30, int(length) + 1):
			var place := (front + out * o + side * s).round()
			var old := data.get_height(place)
			if is_nan(old):
				# A hole from an earlier run.
				old = floor_height
			var new := old
			var beside := absf(s)
			if o >= 0:
				if beside <= way:
					# Flat as far as the walls reach, then into the natural ground.
					new = lerpf(floor_height, old, smoothstep(tunnel.wing_length, length, o))
				else:
					# Let the cover behind the entrance run out, or it ends in a cliff.
					var rest := cover * 0.65 * (1.0 - smoothstep(half + 4.0, half + 12.0, beside))
					new = maxf(old, floor_height + rest * (1.0 - smoothstep(0.0, 6.0, o)))
			else:
				# Enough ground over the arch, falling off to the sides.
				var above := cover * (1.0 - smoothstep(half + 4.0, half + 12.0, beside))
				if o > -24:
					new = maxf(old, floor_height + above)
			if not is_equal_approx(new, old):
				data.set_height(place, new)
				changed[data.get_region_location(place)] = true
			var hole := (o == -1 or o == -2) and beside <= ceilf(half)
			if hole:
				data.set_control_hole(place, true)
				changed[data.get_region_location(place)] = true
			elif o >= 0 and o < length and beside <= way:
				# Dirt on the way in, turning into grass at its sides and end.
				data.set_control_auto(place, false)
				var edge := clampf((beside - half + 1.0) / 3.0, 0.0, 1.0)
				data.set_control_base_id(place, WheelGround.Ground.DIRT)
				data.set_control_overlay_id(place, WheelGround.Ground.GRASS)
				data.set_control_blend(place, clampf(maxf(edge * 0.9, smoothstep(tunnel.wing_length - 4.0, length, o)), 0.0, 1.0))
				changed[data.get_region_location(place)] = true
