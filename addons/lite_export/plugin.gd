@tool
extends EditorPlugin
## Registers LiteTextures, which only acts while exporting.

var _textures: EditorExportPlugin


func _enter_tree() -> void:
	_textures = preload("res://addons/lite_export/lite_textures.gd").new()
	add_export_plugin(_textures)


func _exit_tree() -> void:
	remove_export_plugin(_textures)
