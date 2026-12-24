class_name Relic
extends Node3D
## Something to discover in the Dino-Savanne, such as a nest or bones: makes the models below
## it solid. On the layer of the trees, so that animals walk around it and the camera ignores it.

const LAYER := 2


func _ready() -> void:
	ScreenColors.apply(self)
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var shape := mesh.mesh.create_trimesh_shape()
		shape.backface_collision = true
		var collision := CollisionShape3D.new()
		collision.shape = shape
		var body := StaticBody3D.new()
		body.collision_layer = LAYER
		body.collision_mask = 0
		body.add_child(collision)
		mesh.add_child(body)
