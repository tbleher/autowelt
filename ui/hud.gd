extends CanvasLayer

@export var car: Car

@onready var _speed: Label = $Speed


func _process(_delta: float) -> void:
	if car:
		_speed.text = "%d km/h" % roundi(car.get_speed_kmh())
