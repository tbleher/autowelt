class_name LandingMarks
extends Node3D
## Leaves a crater and throws up earth or snow where the car lands after a long
## jump. The crater is only painted on the ground; it belongs to the level.

const GRID := 10

## Landing speed, measured against the ground, that leaves the smallest and the
## largest crater. Falling from 1.3 m gives 5 m/s, from 5 m gives 10 m/s.
@export_range(1, 20, 0.5, "suffix:m/s") var start_speed := 5.0
@export_range(2, 30, 0.5, "suffix:m/s") var full_speed := 13.0
@export_range(0, 2, 0.05, "suffix:s") var min_air_time := 0.35
@export_range(0.5, 5, 0.1, "suffix:m") var min_radius := 1.3
@export_range(0.5, 8, 0.1, "suffix:m") var max_radius := 2.8
@export_range(1, 100, 1) var max_craters := 30
## Colour below the surface. Ground that is not listed stays whole.
@export var colors: Dictionary[WheelGround.Ground, Color] = {
	WheelGround.Ground.GRASS: Color(0.29, 0.2, 0.11),
	WheelGround.Ground.DIRT: Color(0.33, 0.18, 0.09),
	WheelGround.Ground.SAND: Color(0.6, 0.49, 0.33),
	WheelGround.Ground.GRAVEL: Color(0.3, 0.27, 0.24),
	WheelGround.Ground.MUD: Color(0.18, 0.12, 0.07),
	WheelGround.Ground.FOREST: Color(0.22, 0.14, 0.08),
	WheelGround.Ground.SNOW: Color(0.62, 0.7, 0.82),
}
@export var material: ShaderMaterial

var _holder: Node3D
var _craters: Array[MeshInstance3D] = []
var _air_time := 0.0
var _velocity := Vector3.ZERO

@onready var _car: Car = get_parent()
@onready var _ground: WheelGround = $"../WheelGround"
@onready var _burst: GPUParticles3D = $Burst


func enter_world(world: Node3D) -> void:
	_holder = Node3D.new()
	_holder.name = "LandingMarks"
	_holder.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_holder.top_level = true
	world.add_child(_holder)
	_craters.clear()
	cancel_jump()


## Being put somewhere by the game is not a landing.
func cancel_jump() -> void:
	_air_time = -1.0


func _physics_process(delta: float) -> void:
	var touching := _ground.wheels.filter(func(wheel: WheelGround.WheelInfo) -> bool: return wheel.touching)
	if touching.is_empty():
		_air_time += delta
	else:
		if _air_time > min_air_time and is_instance_valid(_holder):
			_land(touching)
		_air_time = 0.0
	# The wheels take up some of the speed in the step in which they touch.
	_velocity = _car.linear_velocity


func _land(wheels: Array) -> void:
	var wheel: WheelGround.WheelInfo = wheels[0]
	var normal := wheel.node.get_contact_normal()
	var speed := -_velocity.dot(normal)
	if speed < start_speed or wheel.water_depth > 0.0 or not colors.has(wheel.ground):
		return
	var force := clampf(inverse_lerp(start_speed, full_speed, speed), 0.0, 1.0)
	var color: Color = colors[wheel.ground]
	var center := _car.global_position
	var along := _velocity.slide(normal)
	_add_crater(center, along, lerpf(min_radius, max_radius, force), color)
	# In the middle between the wheels, but on the ground.
	_burst.global_position = center - normal * (center - wheel.contact_point).dot(normal)
	_burst.amount_ratio = lerpf(0.35, 1.0, force)
	(_burst.process_material as ParticleProcessMaterial).color = color.lightened(0.25)
	_burst.restart()


## Lays a round net over the ground, so that the crater follows its shape.
func _add_crater(center: Vector3, along: Vector3, radius: float, color: Color) -> void:
	var forward := Vector3(along.x, 0.0, along.z).normalized()
	if forward.is_zero_approx():
		forward = Vector3.BACK
	var side := Vector3.UP.cross(forward)
	var space := get_world_3d().direct_space_state
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var number := Vector2(randf() * 50.0, 0.0)
	for z in GRID + 1:
		for x in GRID + 1:
			var uv := Vector2(x, z) / GRID * 2.0 - Vector2.ONE
			# A little longer in the direction of the jump.
			var point := center + side * uv.x * radius + forward * uv.y * radius * 1.25
			var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 2.5, point + Vector3.DOWN * 4.0, 1, [_car.get_rid()])
			var hit := space.intersect_ray(query)
			# Over an edge there is no ground for the whole crater.
			if hit.is_empty():
				return
			tool.set_uv(uv)
			tool.set_uv2(number)
			tool.set_color(color.srgb_to_linear())
			tool.set_normal(hit.normal)
			tool.set_tangent(Plane(side.slide(hit.normal).normalized(), 1.0))
			tool.add_vertex(hit.position)
	for z in GRID:
		for x in GRID:
			var corner := z * (GRID + 1) + x
			for index: int in [0, 1, GRID + 1, 1, GRID + 2, GRID + 1]:
				tool.add_index(corner + index)
	var crater := MeshInstance3D.new()
	crater.mesh = tool.commit()
	crater.material_override = material
	crater.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	crater.visibility_range_end = 140.0
	_holder.add_child(crater)
	_craters.append(crater)
	if _craters.size() > max_craters:
		_craters.pop_front().queue_free()
