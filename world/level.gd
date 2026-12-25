class_name Level
extends Node3D
## Root of a world that can be chosen in the game. Needs a Marker3D named
## "Start"; the car begins there, facing the marker's +Z axis (blue arrow).
## Add new levels to the list of the Main node in root.tscn.

## Shown in the game, so in German.
@export var display_name := "Strecke"

## Colours of the dust where they differ from the usual ones, such as on red earth.
@export var dust_colors: Dictionary[WheelGround.Ground, Color] = {}

## Picture of the level from above for the minimap, north (-Z) up, drawn by
## tools/make_minimap.gd. Without one the level has no minimap.
@export_group("Map")
@export var map_picture: Texture2D
## The area the picture shows: X and Z of its north-west corner, and its size.
@export_custom(PROPERTY_HINT_NONE, "suffix:m") var map_area := Rect2()

## The Compatibility renderer (web build) adds a sun with shadows to colours that
## are already gamma corrected, which is far too bright. There its energy and
## colour are multiplied by these, found by comparing with the desktop picture.
@export_group("Compatibility renderer")
@export_range(0.0, 1.0, 0.01) var sun_energy_factor := 0.5
## Warm, because the light of the blue sky counts for more there.
@export var sun_tint := Color(1.0, 0.82, 0.68)
## Such a sun also draws everything in its reach a second time. A shorter reach
## and two shadow maps instead of four save much time on phones and tablets.
@export_range(0, 500, 10, "suffix:m") var shadow_distance := 120.0

## Pixels per side of the sun's shadow map in the Compatibility renderer; Godot's own 4096
## cost the same at every 3D resolution, so AdaptiveResolution could not make it cheaper.
const SHADOW_MAP_SIZE := 2048


func _ready() -> void:
	TreeBatches.add_to(self)
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return
	RenderingServer.directional_shadow_atlas_set_size(SHADOW_MAP_SIZE, true)
	for node in find_children("*", "DirectionalLight3D", true, false):
		var sun := node as DirectionalLight3D
		if sun.shadow_enabled:
			sun.light_energy *= sun_energy_factor
			sun.light_color *= sun_tint
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_max_distance = minf(sun.directional_shadow_max_distance, shadow_distance)
			# The sharper shadow map draws stripes on slanted surfaces otherwise.
			sun.shadow_normal_bias = maxf(sun.shadow_normal_bias, 3.0)
	for terrain in find_children("*", "Terrain3D", true, false):
		_send_maps_as_bytes(terrain)


## Gives the terrain shader its height and control maps as plain bytes. Without
## OES_texture_float_linear (older iPads) Godot turns 32 bit float textures into
## 16 bit ones, and the control data, which is bits and not a number, is lost.
func _send_maps_as_bytes(terrain: Node) -> void:
	_restore_converted_maps(terrain)
	var maps := {
		&"height_bytes": terrain.data.get_height_maps(),
		&"control_bytes": terrain.data.get_control_maps(),
	}
	for parameter: StringName in maps:
		var layers: Array[Image] = []
		for map: Image in maps[parameter]:
			layers.append(Image.create_from_data(map.get_width(), map.get_height(), false,
					Image.FORMAT_RGBA8, map.get_data()))
		if layers.is_empty():
			continue
		var texture := Texture2DArray.new()
		texture.create_from_images(layers)
		terrain.material.set_shader_param(parameter, texture)


## Godot converts the images themselves, so the data the game reads (ground type,
## height, collision) is damaged too. Puts the saved data back.
func _restore_converted_maps(terrain: Node) -> void:
	var restored := false
	for location: Vector2i in terrain.data.region_locations:
		var region: Resource = terrain.data.get_region(location)
		if region.control_map.get_format() == Image.FORMAT_RF \
				and region.height_map.get_format() == Image.FORMAT_RF:
			continue
		var path: String = terrain.data_directory.path_join(
				Terrain3DUtil.location_to_filename(location))
		var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if saved == null:
			push_error("Cannot restore the terrain data from %s" % path)
			continue
		region.height_map.copy_from(saved.height_map)
		region.control_map.copy_from(saved.control_map)
		restored = true
	if restored:
		terrain.collision.build()


func get_start() -> Transform3D:
	return ($Start as Marker3D).global_transform
