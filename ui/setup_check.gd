extends CanvasLayer
## Autoload. A fresh clone has no .godot folder until the editor has imported
## the project. Without it Terrain3D is not loaded and the car falls through the
## world, so stop and explain instead.
## Must not use any class_name of this project: they are unknown at that point.

const MESSAGE := "Dieses Projekt wurde noch nicht importiert.

Öffne es einmal im Godot-Editor oder führe im Projektordner
godot --headless --path . --import
aus. Starte das Spiel danach neu."


func _ready() -> void:
	if ClassDB.class_exists("Terrain3D"):
		queue_free()
		return
	printerr(MESSAGE)
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	var background := ColorRect.new()
	background.color = Color(0.1, 0.12, 0.15)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var label := Label.new()
	label.text = MESSAGE
	label.add_theme_font_size_override("font_size", 24)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(label)
	get_tree().paused = true
