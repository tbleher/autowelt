class_name TrafficLight
extends Node3D
## A traffic light for cars that drive along its local +X axis. The junction it
## belongs to (its parent) tells it what to show.

enum Phase { RED, RED_YELLOW, GREEN, YELLOW }

const OFF_BRIGHTNESS := 0.12

static var _materials: Dictionary[Color, StandardMaterial3D] = {}

@export var red := Color(1.0, 0.16, 0.1)
@export var yellow := Color(1.0, 0.75, 0.1)
@export var green := Color(0.2, 1.0, 0.45)

var _shown := -1


func show_signal(to_show: Phase) -> void:
	if to_show == _shown:
		return
	_shown = to_show
	_set_lamp($Red, red, to_show in [Phase.RED, Phase.RED_YELLOW])
	_set_lamp($Yellow, yellow, to_show in [Phase.YELLOW, Phase.RED_YELLOW])
	_set_lamp($Green, green, to_show == Phase.GREEN)


func _set_lamp(lamp: MeshInstance3D, color: Color, lit: bool) -> void:
	var shown := color if lit else Color(color * OFF_BRIGHTNESS, 1.0)
	if not _materials.has(shown):
		var material := StandardMaterial3D.new()
		# Unshaded, so that the lamps also shine in the shade.
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = shown
		_materials[shown] = material
	lamp.material_override = _materials[shown]
