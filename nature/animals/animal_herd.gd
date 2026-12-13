class_name AnimalHerd
extends Marker3D
## Creates a group of animals around this place when the game starts. They roam
## around it and come back after running away. Only the position on the map
## matters; the height is found automatically.

@export var species: AnimalSpec
@export_range(1, 30, 1) var count := 4
## How far the animals walk away from here.
@export_range(2, 100, 1, "suffix:m") var roam_radius := 18.0

var _members: Array[Animal] = []


func _ready() -> void:
	if species == null:
		push_warning("Herd %s has no species" % name)
		return
	var terrain: Terrain3D = null
	var level := owner if owner else get_parent()
	for found in level.find_children("*", "Terrain3D", true, false):
		terrain = found
	for i in count:
		var animal := Animal.new()
		animal.spec = species
		animal.terrain = terrain
		animal.home = global_position
		animal.roam_radius = roam_radius
		# Evenly around the centre, with some disorder.
		var angle := TAU * (i + randf() * 0.6) / count
		var distance := roam_radius * randf_range(0.25, 0.7)
		animal.position = Vector3(cos(angle), 0.0, sin(angle)) * distance
		animal.startled.connect(_on_startled)
		_members.append(animal)
		add_child(animal)


func get_members() -> Array[Animal]:
	return _members


## One frightened animal takes the others with it.
func _on_startled(by: Animal) -> void:
	for member in _members:
		if member != by and member.global_position.distance_to(by.global_position) < 18.0:
			member.follow_alarm()
