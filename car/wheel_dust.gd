class_name WheelDust
extends Node3D
## Dust behind the rear wheels on dirt, sand and gravel, thicker when fast or sliding.
## Sliding throws up a little on any ground, in the colour of that ground.

## Speeds between which the rolling dust builds up.
@export_range(0, 100, 5, "suffix:km/h") var start_speed_kmh := 10.0
@export_range(10, 200, 5, "suffix:km/h") var full_speed_kmh := 65.0
## Amount of dust at full speed without sliding.
@export_range(0, 1, 0.05) var rolling_amount := 0.6
## Amount of dust when sliding on other ground; rolling there makes none.
@export_range(0, 1, 0.05) var other_slide_amount := 0.2

## Ground that is not listed has the colour set in dust_particles.tscn.
@export var colors: Dictionary[WheelGround.Ground, Color] = {
	WheelGround.Ground.ROCK: Color(0.66, 0.65, 0.63),
	WheelGround.Ground.GRASS: Color(0.6, 0.54, 0.36),
	WheelGround.Ground.SAND: Color(0.87, 0.78, 0.6),
	WheelGround.Ground.GRAVEL: Color(0.68, 0.65, 0.6),
	WheelGround.Ground.MUD: Color(0.46, 0.37, 0.27),
	WheelGround.Ground.FOREST: Color(0.54, 0.44, 0.32),
	WheelGround.Ground.SNOW: Color(0.93, 0.96, 1.0),
	WheelGround.Ground.COBBLESTONE: Color(0.7, 0.7, 0.7),
	WheelGround.Ground.ASPHALT: Color(0.78, 0.78, 0.78),
	WheelGround.Ground.ICE: Color(0.93, 0.96, 1.0),
}

## Emitter of each rear wheel, and its copies for other colours by ground. A
## change of colour would also affect the dust that is already in the air.
var _emitters := {}
var _copies := {}
var _active := {}
var _level_colors: Dictionary[WheelGround.Ground, Color] = {}

@onready var _car: Car = get_parent()
@onready var _ground: WheelGround = $"../WheelGround"


func _ready() -> void:
	_emitters = {
		$"../WheelRearLeft": $Left,
		$"../WheelRearRight": $Right,
	}


## Levels can have earth of their own colour.
func enter_world(world: Node3D) -> void:
	_level_colors = (world as Level).dust_colors if world is Level else {} as Dictionary[WheelGround.Ground, Color]


func _physics_process(_delta: float) -> void:
	var speed := _car.linear_velocity.length() * 3.6
	var pace := smoothstep(start_speed_kmh, full_speed_kmh, speed)
	for wheel in _ground.wheels:
		if not _emitters.has(wheel.node):
			continue
		var emitter := _get_emitter(wheel.node, wheel.ground)
		var previous: GPUParticles3D = _active.get(wheel.node)
		if previous and previous != emitter:
			previous.emitting = false
		_active[wheel.node] = emitter
		var amount := 0.0
		if wheel.touching:
			emitter.global_position = wheel.contact_point + Vector3.UP * 0.15
			if wheel.dusty:
				amount = maxf(pace * rolling_amount, wheel.slide)
			else:
				amount = wheel.slide * other_slide_amount
			if wheel.water_depth > 0.0:
				amount = 0.0
		emitter.amount_ratio = clampf(amount, 0.0, 1.0)
		emitter.emitting = amount > 0.02


func _get_emitter(wheel: VehicleWheel3D, ground: int) -> GPUParticles3D:
	var original: GPUParticles3D = _emitters[wheel]
	if not colors.has(ground) and not _level_colors.has(ground):
		return original
	var color: Color = _level_colors.get(ground, colors.get(ground))
	var key := [wheel, color]
	if not _copies.has(key):
		var copy := original.duplicate() as GPUParticles3D
		copy.process_material = original.process_material.duplicate()
		(copy.process_material as ParticleProcessMaterial).color = color
		copy.emitting = false
		add_child(copy)
		_copies[key] = copy
	return _copies[key]
