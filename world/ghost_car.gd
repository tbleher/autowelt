class_name GhostCar
extends Node3D
## Drives a recorded lap (LapRecord) again as a see-through car without
## collision, so that the player can race their own best lap. LapTimer creates
## and moves it.

## Shared by all levels, so that it stays off once switched off.
static var enabled := true

@export var color := Color(0.35, 0.6, 1.0)
@export_range(0, 1, 0.05) var opacity := 0.5
## Closer to the player's car than this, the ghost fades out, so that it does
## not hide the own car.
@export_range(0, 20, 0.5, "suffix:m") var fade_distance := 8.0

var record: LapRecord

var _model: CarModel
var _parts: Array[Node3D] = []
var _material: StandardMaterial3D


func _init() -> void:
	_material = StandardMaterial3D.new()
	# The depth pre-pass draws only the front-most surface, so that the inside
	# of the model does not show through.
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	_material.emission_enabled = true
	visible = false


## Takes the look of the vehicle that `model` shows now.
func use_model(model: CarModel) -> void:
	_model = model
	for part in _parts:
		part.queue_free()
	_parts = model.copy_model()
	for part in _parts:
		add_child(part)
		for mesh: MeshInstance3D in part.find_children("*", "MeshInstance3D", true, false) \
				+ ([part] if part is MeshInstance3D else []):
			mesh.material_override = _material
			mesh.material_overlay = null  # no dirt
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Shows the ghost where the record was at `lap_time`, faded near `player`.
func show_at(lap_time: float, player: Node3D) -> void:
	var index := record.find_sample(lap_time) if record and _model else -1
	if index < 0 or index >= record.sample_count() - 1 or not enabled:
		visible = false
		return
	var next := index + 1
	var weight := inverse_lerp(record.sample_time(index), record.sample_time(next), lap_time)
	var from := record.sample_transform(index)
	var to := record.sample_transform(next)
	global_transform = from.interpolate_with(to, weight)
	_model.apply_pose(_parts, record.sample_pose(index), record.sample_pose(next), weight)
	if not visible:
		visible = true
		reset_physics_interpolation()
	var fade := clampf(global_position.distance_to(player.global_position) / fade_distance, 0.0, 1.0)
	_material.albedo_color = Color(color, opacity * fade)
	_material.emission = color * 0.1
	visible = fade > 0.02
