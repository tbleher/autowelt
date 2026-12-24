class_name ScreenColors
## Models whose vertex colours are stored as screen colours (sRGB) instead of linear ones, so that they look
## the same in the browser's renderer, which does not convert. Their materials have this name; glTF
## files cannot say it otherwise.

const MATERIAL_NAME := "ScreenColors"


static func apply(model: Node) -> void:
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(i) as BaseMaterial3D
			if material and material.resource_name == MATERIAL_NAME:
				material.vertex_color_is_srgb = true
