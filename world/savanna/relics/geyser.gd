class_name Geyser
extends Relic
## A geyser: every now and then a column of hot water and steam rises from its cone.
## CPUParticles3D, because GPU particles are missing in Firefox on some phones; there are few.

## Time between two eruptions, at least and at most.
@export var pause := Vector2(18, 40)
@export_range(1, 20, 0.5, "suffix:s") var duration := 6.0
@export_range(2, 20, 0.5, "suffix:m") var height := 9.0
## Height of the vent above the node.
@export_range(0, 5, 0.1, "suffix:m") var vent := 1.1
@export var sound: AudioStream
## Dirt washed off per second from a car standing right beside it while it erupts (see CarDirt).
@export_range(0, 2, 0.01, "suffix:1/s") var wash_rate := 0.08
## Cars whose middle is this close get the full shower; it ends 2 m further out.
@export_range(0, 15, 0.5, "suffix:m") var wash_radius := 5.0

const GRAVITY := 9.8

var _water: CPUParticles3D
var _steam: CPUParticles3D
var _voice: AudioStreamPlayer3D
var _next := 0.0
var _left := 0.0


func _ready() -> void:
	super()
	add_to_group(CarDirt.WASHERS)
	_next = randf_range(3.0, pause.y)
	var speed := sqrt(2.0 * GRAVITY * height)
	_water = _make_particles(110, 2.0 * speed / GRAVITY, 1.7, Color(0.9, 0.97, 1.0, 0.95))
	_water.initial_velocity_min = speed * 0.7
	_water.initial_velocity_max = speed
	_water.gravity = Vector3.DOWN * GRAVITY
	_water.spread = 5.0
	_steam = _make_particles(24, 3.5, 5.0, Color(0.97, 0.98, 1.0, 0.5))
	_steam.initial_velocity_min = height * 0.35
	_steam.initial_velocity_max = height * 0.55
	_steam.gravity = Vector3(-0.7, 0.2, 0.3)
	_steam.spread = 10.0
	_voice = AudioStreamPlayer3D.new()
	_voice.stream = sound
	_voice.pitch_scale = 1.5
	_voice.unit_size = 9.0
	_voice.max_distance = 110.0
	add_child(_voice)


func _process(delta: float) -> void:
	if _left > 0.0:
		_left -= delta
		_voice.volume_db = linear_to_db(clampf(minf(_left, duration - _left) / 0.8, 0.001, 1.0))
		if _left <= 0.0:
			_water.emitting = false
			_steam.emitting = false
			_voice.stop()
		return
	_next -= delta
	if _next <= 0.0:
		erupt()


## How much of a car with its middle at this place stands in the falling water, 0 to 1.
func shower(place: Vector3) -> float:
	if _left <= 0.0 or absf(place.y - global_position.y) > height:
		return 0.0
	var away := Vector2(place.x - global_position.x, place.z - global_position.z).length()
	return clampf((wash_radius + 2.0 - away) / 2.0, 0.0, 1.0)


func erupt() -> void:
	_next = randf_range(pause.x, pause.y)
	_left = duration
	var light := clampf(TimeOfDay.brightness, 0.25, 1.0)
	for particles: CPUParticles3D in [_water, _steam]:
		((particles.mesh as QuadMesh).material as StandardMaterial3D).albedo_color = Color(light, light, light)
	_water.emitting = true
	_steam.emitting = true
	if sound:
		_voice.play()


func _make_particles(amount: int, lifetime: float, size: float, color: Color) -> CPUParticles3D:
	var puff := Gradient.new()
	puff.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	puff.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.gradient = puff
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Shaded, white steam looked grey; erupt() dims it at night instead.
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = texture
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	quad.material = material
	var fading := Gradient.new()
	fading.offsets = PackedFloat32Array([0.0, 0.1, 0.6, 1.0])
	fading.colors = PackedColorArray([Color(color, 0), color, color, Color(color, 0)])
	var growing := Curve.new()
	growing.add_point(Vector2(0, 0.4))
	growing.add_point(Vector2(1, 1.0))
	var particles := CPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.emitting = false
	particles.mesh = quad
	particles.direction = Vector3.UP
	particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	particles.emission_sphere_radius = 0.25
	particles.color_ramp = fading
	particles.scale_amount_curve = growing
	particles.position.y = vent
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(particles)
	return particles
