class_name Game
extends Node3D
## Main scene: switches between levels. Only one level is loaded at a time.

signal level_loading
signal level_changed(level: Level)

## The levels in the order of the level key. The node "World" is the first one
## to be driven; it may be any of them, or another scene for testing.
@export_file("*.tscn") var levels: Array[String] = []
## The levels of a small build (feature tag "lite", set by the web export).
## Its export preset must leave out the files of all other levels.
@export_file("*.tscn") var lite_levels: Array[String] = [
	"res://world/hills_world.tscn",
	"res://world/circuit/circuit.tscn",
	"res://world/test_world.tscn",
]

var _busy := false

@onready var _world: Node3D = $World
@onready var _car: Car = $Car
@onready var _camera: FollowCamera = $FollowCamera


func _ready() -> void:
	if OS.has_feature("lite"):
		levels = lite_levels
	_enter_world()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("next_level") and not levels.is_empty():
		change_level(wrapi(levels.find(_get_path(_world)) + 1, 0, levels.size()))


func change_level(index: int) -> void:
	if _busy:
		return
	_busy = true
	level_loading.emit()
	# Give the message time to appear, because loading stops the game briefly.
	await get_tree().process_frame
	await get_tree().process_frame
	var scene := load(_to_path(levels[index])) as PackedScene
	if scene:
		remove_child(_world)
		_world.free()
		_world = scene.instantiate()
		_world.name = "World"
		add_child(_world)
		move_child(_world, 0)
	else:
		push_error("Cannot load level " + levels[index])
	_enter_world()
	_busy = false


func _enter_world() -> void:
	var level := _world as Level
	_car.enter_world(_world, level.get_start() if level else _car.global_transform)
	_camera.snap()
	level_changed.emit(level)


func _get_path(world: Node3D) -> String:
	for path in levels:
		if _to_path(path) == world.scene_file_path:
			return path
	return ""


## The editor may store the paths as uid://.
func _to_path(path: String) -> String:
	return ResourceUID.uid_to_path(path) if path.begins_with("uid://") else path
