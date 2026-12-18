@tool
extends EditorPlugin
## Registers LiteTextures and BuildInfo, which only act while exporting.

var _textures: EditorExportPlugin
var _build_info: EditorExportPlugin


func _enter_tree() -> void:
	_textures = preload("res://addons/lite_export/lite_textures.gd").new()
	add_export_plugin(_textures)
	_build_info = preload("res://addons/lite_export/build_info_export.gd").new()
	add_export_plugin(_build_info)


func _exit_tree() -> void:
	remove_export_plugin(_textures)
	remove_export_plugin(_build_info)
