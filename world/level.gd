class_name Level
extends Node3D
## Root of a world that can be chosen in the game. Needs a Marker3D named
## "Start"; the car begins there, facing the marker's +Z axis (blue arrow).
## Add new levels to the list of the Main node in root.tscn.

## Shown in the game, so in German.
@export var display_name := "Strecke"

## The Compatibility renderer (web build) adds a sun with shadows to colours that
## are already gamma corrected, which is far too bright. There its energy and
## colour are multiplied by these, found by comparing with the desktop picture.
@export_group("Compatibility renderer")
@export_range(0.0, 1.0, 0.01) var sun_energy_factor := 0.5
## Warm, because the light of the blue sky counts for more there.
@export var sun_tint := Color(1.0, 0.82, 0.68)


func _ready() -> void:
	if RenderingServer.get_current_rendering_method() != "gl_compatibility":
		return
	for node in find_children("*", "DirectionalLight3D", true, false):
		var sun := node as DirectionalLight3D
		if sun.shadow_enabled:
			sun.light_energy *= sun_energy_factor
			sun.light_color *= sun_tint


func get_start() -> Transform3D:
	return ($Start as Marker3D).global_transform
