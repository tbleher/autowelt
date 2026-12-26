class_name Volcano
extends Node3D
## The life of the volcano: a lake of lava in its crater, smoke, and now and then a harmless
## eruption with glowing stones and a rumble. The node stands in the middle of the crater, at
## the height of the lava. Cars that touch the lava are put back onto the road.

## Cars are taken out when their wheels are this close to the lava, in metres.
const TOUCH := 0.35

@export_range(5, 60, 0.5, "suffix:m") var lava_radius := 26.0
@export var smoke_color := Color(0.36, 0.34, 0.34, 0.5)
## How strongly the lava lights up its crater; it shows at night.
@export_range(0, 40, 0.5) var glow := 14.0
## Time between two eruptions, at least and at most.
@export var pause := Vector2(60, 130)
@export var rumble: AudioStream

var _stones: GPUParticles3D
var _light: OmniLight3D
var _sound: AudioStreamPlayer3D
var _next := 0.0
var _strength := 0.0


func _ready() -> void:
	add_to_group(AutoSteer.HAZARDS)
	_next = randf_range(15.0, pause.x)
	var lake := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = lava_radius
	disc.bottom_radius = lava_radius
	disc.height = 0.1
	disc.cap_bottom = false
	disc.radial_segments = 32
	disc.rings = 0
	lake.mesh = disc
	var lava := ShaderMaterial.new()
	lava.shader = preload("lava.gdshader")
	lake.material_override = lava
	add_child(lake)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.42, 0.14)
	_light.omni_range = 60.0
	_light.omni_attenuation = 0.7
	_light.position.y = 7.0
	add_child(_light)
	add_child(_make_smoke())
	_stones = _make_stones()
	add_child(_stones)
	_sound = AudioStreamPlayer3D.new()
	_sound.stream = rumble
	_sound.unit_size = 90.0
	_sound.max_distance = 900.0
	add_child(_sound)


func _process(delta: float) -> void:
	_strength = move_toward(_strength, 0.0, delta * 0.25)
	_light.light_energy = glow * (1.0 + 0.12 * sin(Time.get_ticks_msec() * 0.002) + 0.8 * _strength)
	_next -= delta
	if _next <= 0.0:
		erupt()


func erupt() -> void:
	_next = randf_range(pause.x, pause.y)
	_strength = 1.0
	_stones.restart()
	if rumble:
		_sound.play()


func _physics_process(_delta: float) -> void:
	for car: Car in get_tree().get_nodes_in_group(&"player"):
		var at := to_local(car.global_position)
		if at.y < TOUCH and at.y > -6.0 and Vector2(at.x, at.z).length() < lava_radius:
			car.rescue_from("lava")


## Asked by AutoSteer, which keeps out of the lava.
func is_dangerous(place: Vector3) -> bool:
	var at := to_local(place)
	return at.y < 1.0 and at.y > -20.0 and Vector2(at.x, at.z).length() < lava_radius + 2.0


func _make_smoke() -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 9.0
	process.direction = Vector3.UP
	process.spread = 9.0
	process.initial_velocity_min = 5.0
	process.initial_velocity_max = 7.5
	# The wind takes it away.
	process.gravity = Vector3(-0.32, 0.05, 0.12)
	process.angle_min = -180.0
	process.angle_max = 180.0
	process.angular_velocity_min = -6.0
	process.angular_velocity_max = 6.0
	process.scale_min = 0.8
	process.scale_max = 1.25
	var growing := Curve.new()
	growing.add_point(Vector2(0, 0.3))
	growing.add_point(Vector2(1, 1.0))
	var growing_texture := CurveTexture.new()
	growing_texture.curve = growing
	process.scale_curve = growing_texture
	var fading := Gradient.new()
	fading.offsets = PackedFloat32Array([0.0, 0.12, 0.55, 1.0])
	fading.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	var fading_texture := GradientTexture1D.new()
	fading_texture.gradient = fading
	process.color_ramp = fading_texture
	var puff := Gradient.new()
	puff.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	puff.colors = PackedColorArray([Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
	var round_texture := GradientTexture2D.new()
	round_texture.gradient = puff
	round_texture.fill = GradientTexture2D.FILL_RADIAL
	round_texture.fill_from = Vector2(0.5, 0.5)
	round_texture.fill_to = Vector2(1.0, 0.5)
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	material.vertex_color_use_as_albedo = true
	material.albedo_color = smoke_color
	material.albedo_texture = round_texture
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	var quad := QuadMesh.new()
	quad.size = Vector2(44, 44)
	quad.material = material
	var smoke := GPUParticles3D.new()
	smoke.amount = 26
	smoke.lifetime = 17.0
	smoke.preprocess = 17.0
	smoke.process_material = process
	smoke.draw_pass_1 = quad
	smoke.position.y = 4.0
	smoke.visibility_aabb = AABB(Vector3(-120, -20, -90), Vector3(200, 200, 180))
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return smoke


func _make_stones() -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 7.0
	process.direction = Vector3.UP
	process.spread = 24.0
	process.initial_velocity_min = 22.0
	process.initial_velocity_max = 38.0
	process.gravity = Vector3(0, -11, 0)
	process.scale_min = 0.4
	process.scale_max = 1.3
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.5, 0.14)
	var stone := BoxMesh.new()
	stone.size = Vector3.ONE * 0.9
	stone.material = material
	var stones := GPUParticles3D.new()
	stones.amount = 70
	stones.lifetime = 6.0
	stones.one_shot = true
	stones.explosiveness = 0.7
	stones.emitting = false
	stones.process_material = process
	stones.draw_pass_1 = stone
	stones.visibility_aabb = AABB(Vector3(-90, -40, -90), Vector3(180, 130, 180))
	stones.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return stones
