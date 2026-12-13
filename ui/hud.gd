extends CanvasLayer

## How long the name of a new level stays visible.
const TITLE_TIME := 2.5

@export var car: Car
@export var game: Game

var _title_tween: Tween

@onready var _speed: Label = $Speed
@onready var _vehicle: Label = $Vehicle
@onready var _title: Label = $Title


func _ready() -> void:
	_title.hide()
	if game:
		game.level_loading.connect(_show_title.bind("Lädt …", false))
		game.level_changed.connect(_on_level_changed)


func _on_level_changed(level: Level) -> void:
	_show_title(level.display_name if level else "", true)


func _show_title(text: String, fade: bool) -> void:
	if _title_tween:
		_title_tween.kill()
	_title.text = text
	_title.modulate.a = 1.0
	_title.show()
	if fade:
		_title_tween = create_tween()
		_title_tween.tween_interval(TITLE_TIME)
		_title_tween.tween_property(_title, "modulate:a", 0.0, 0.6)
		_title_tween.tween_callback(_title.hide)


func _process(_delta: float) -> void:
	if car:
		_speed.text = "%d km/h" % roundi(car.get_speed_kmh())
		_vehicle.text = car.spec.display_name
