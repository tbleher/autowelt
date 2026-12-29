class_name Game
extends Node3D
## Main scene: switches between levels. Only one level is loaded at a time.

signal level_loading(level_name: String)
signal level_changed(level: Level)

## The levels in the order of the level key. The node "World" is the first one
## to be driven; it may be any of them, or another scene for testing.
@export_file("*.tscn") var levels: Array[String] = []
## The levels of a small build (feature tag "lite", set by the web export).
## Its export preset must leave out the files of all other levels.
@export_file("*.tscn") var lite_levels: Array[String] = [
	"res://world/hills_world.tscn",
	"res://world/town/town.tscn",
	"res://world/circuit/circuit.tscn",
	"res://world/savanna/savanna.tscn",
	"res://world/test_world.tscn",
]

## Names for the menu, which must not load a level just to ask for its name.
## The same as the level's display_name.
@export var level_names: Dictionary[String, String] = {
	"res://world/hills_world.tscn": "Hügelland",
	"res://world/race_track/race_track.tscn": "Rennstrecke",
	"res://world/town/town.tscn": "Kleinstadt",
	"res://world/megacity/megacity.tscn": "Großstadt",
	"res://world/tokyo/tokyo.tscn": "Tokio",
	"res://world/circuit/circuit.tscn": "Grand-Prix-Kurs",
	"res://world/savanna/savanna.tscn": "Dino-Savanne",
	"res://world/test_world.tscn": "Testgelände",
}

## On touch screens the interface is never smaller than this many points (CSS pixels on the
## web) per unit of its 1152 x 648 layout: about what a phone held sideways gets. Upright, the
## layout would otherwise be fitted to the narrow width, and the handles were 2 mm across.
@export_range(0.3, 1.5, 0.05, "suffix:pt/unit") var min_ui_points := 0.6

## Whether a finger is the main way to point: decides whether the interface may grow.
var _finger_screen := false
var _busy := false
var _resolution := AdaptiveResolution.new()
## The light of the levels: morning, noon, evening or night, as the player chose.
var time_of_day := TimeOfDay.new()
## Driving with a player on another device.
var together := Together.new()

@onready var _world: Node3D = $World
@onready var _car: Car = $Car
@onready var _camera: FollowCamera = $FollowCamera


func _ready() -> void:
	if OS.has_feature("lite"):
		levels = lite_levels
	add_child(_resolution)
	add_child(time_of_day)
	add_child(together)
	together.setup(self, _car)
	# Not DisplayServer.is_touchscreen_available(): it is also true while the mouse is turned
	# into touches (touch controls, build mode), even on a desktop.
	if OS.has_feature("web"):
		SoftSkin.watch_page(get_tree())
		var window: JavaScriptObject = JavaScriptBridge.get_interface("window")
		_finger_screen = window.matchMedia("(pointer: coarse)").matches == true
	else:
		_finger_screen = OS.has_feature("mobile")
	get_tree().root.size_changed.connect(_fit_ui)
	_fit_ui()
	_enter_world()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("next_level") and not levels.is_empty():
		change_level(wrapi(get_level_index() + 1, 0, levels.size()))


## Makes the interface bigger on small touch screens, by the screen's pixel ratio.
func _fit_ui() -> void:
	var window := get_tree().root
	if not _finger_screen:
		return
	var layout := Vector2(ProjectSettings.get_setting("display/window/size/viewport_width"),
			ProjectSettings.get_setting("display/window/size/viewport_height"))
	var fitted := minf(window.size.x / layout.x, window.size.y / layout.y)
	var points := fitted / maxf(DisplayServer.screen_get_scale(), 1.0)
	window.content_scale_factor = maxf(1.0, min_ui_points / points)


## Index of the current level in the list, or -1.
func get_level_index() -> int:
	return levels.find(_get_path(_world))


## The scene of the current level.
func get_level_path() -> String:
	return _world.scene_file_path


func get_level() -> Node3D:
	return _world


func get_level_name(index: int) -> String:
	var path := _to_path(levels[index])
	return level_names.get(path, path.get_file().get_basename().capitalize())


## Time per frame at each 3D resolution that was tried; empty on the desktop.
func get_resolution_history() -> String:
	return _resolution.get_history()


func change_level(index: int) -> void:
	if _busy:
		return
	_busy = true
	level_loading.emit(get_level_name(index))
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
	_resolution.restart()
	time_of_day.enter_level(_world)
	var index := get_level_index()
	if level and index >= 0 and get_level_name(index) != level.display_name:
		push_warning("Game.level_names does not match the display_name of " + levels[index])
	level_changed.emit(level)


func _get_path(world: Node3D) -> String:
	for path in levels:
		if _to_path(path) == world.scene_file_path:
			return path
	return ""


## The editor may store the paths as uid://.
func _to_path(path: String) -> String:
	return ResourceUID.uid_to_path(path) if path.begins_with("uid://") else path
