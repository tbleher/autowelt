class_name CarModel
extends Node3D
## Attaches the wheels of a car model to the physics wheels, so that they
## steer, spin and follow the suspension. Works with the cars of Kenney's
## Car Kit, whose wheels are separate meshes with these names.

const WHEELS := {
	"wheel-front-left": "WheelFrontLeft",
	"wheel-front-right": "WheelFrontRight",
	"wheel-back-left": "WheelRearLeft",
	"wheel-back-right": "WheelRearRight",
}

## Wheel size relative to the model file. The body is scaled by this node.
@export_range(0.5, 3, 0.05) var wheel_scale := 1.4


func _ready() -> void:
	for mesh_name: String in WHEELS:
		var mesh := find_child(mesh_name, true, false) as Node3D
		var wheel := get_parent().get_node(WHEELS[mesh_name]) as VehicleWheel3D
		if mesh == null:
			push_warning("Car model has no wheel named " + mesh_name)
			continue
		# Keep the model's track width, but roll around the physics axle.
		var side: float = (transform * mesh.position).x - wheel.position.x
		mesh.owner = null
		mesh.reparent(wheel, false)
		mesh.transform = Transform3D(Basis.from_scale(Vector3.ONE * wheel_scale), Vector3(side, 0.0, 0.0))
