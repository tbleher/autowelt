class_name AnimalHerd
extends Marker3D
## Creates a group of animals around this place when the game starts. They roam
## around it and come back after running away. Only the position on the map
## matters; the height is found automatically.

@export var species: AnimalSpec
@export_range(1, 30, 1) var count := 4
## How far the animals walk away from here.
@export_range(2, 100, 1, "suffix:m") var roam_radius := 18.0

## Only for those that fly: they circle this high above the ground here and never land.
## 0 = they live on the ground and take off when a car comes close.
@export_range(0, 100, 1, "suffix:m") var flight_height := 0.0

## They are only there while it is dark, as for the vehicles' lights.
@export var only_at_night := false
## They are only there while it is not dark, so they need no `AnimalSpec.sleep`.
@export var only_by_day := false

## A Marker3D with this name below the herd is where its animals run to when they take fright, such
## as a ledge that no car can reach. They wait there for a while.
const REFUGE := ^"Refuge"

var _members: Array[Animal] = []
var _next_call := 0.0
var _terrain: Terrain3D


func _ready() -> void:
	if species == null:
		push_warning("Herd %s has no species" % name)
		return
	var level := owner if owner else get_parent()
	for found in level.find_children("*", "Terrain3D", true, false):
		_terrain = found
	_next_call = species.calm_pause * randf_range(0.2, 1.0)
	if _is_their_time():
		_appear()


func _is_their_time() -> bool:
	return not (only_by_day if TimeOfDay.brightness < Animal.DARK else only_at_night)


func _appear() -> void:
	for i in count:
		var animal := FlyingAnimal.new() if species.flies else Animal.new()
		if species.flies:
			animal.flight_height = flight_height
		animal.spec = species
		animal.terrain = _terrain
		animal.home = global_position
		animal.roam_radius = roam_radius
		if has_node(REFUGE):
			# Each has a place of its own there.
			animal.refuge = (get_node(REFUGE) as Marker3D).global_position \
					+ Vector3(cos(TAU * i / count), 0.0, sin(TAU * i / count)) * (4.5 if count > 1 else 0.0)
		# Evenly around the centre, with some disorder.
		var angle := TAU * (i + randf() * 0.6) / count
		var distance := roam_radius * randf_range(0.25, 0.7)
		animal.position = Vector3(cos(angle), 0.0, sin(angle)) * distance
		animal.startled.connect(_on_startled)
		_members.append(animal)
		add_child(animal)


func _vanish() -> void:
	for animal in _members:
		animal.queue_free()
	_members.clear()


## Lets one animal after the other call, so that a big herd is not louder.
func _process(delta: float) -> void:
	if species == null:
		return
	if _is_their_time() == _members.is_empty():
		if _members:
			_vanish()
		else:
			_appear()
	if species.calm_pause <= 0.0 or species.calls.is_empty():
		return
	_next_call -= delta
	if _next_call <= 0.0:
		_next_call = species.calm_pause * randf_range(0.5, 1.5)
		var calm := _members.filter(func(animal: Animal) -> bool: return animal.is_calm())
		if calm:
			calm.pick_random().call_out()


func get_members() -> Array[Animal]:
	return _members


## One frightened animal takes the others with it.
func _on_startled(by: Animal) -> void:
	for member in _members:
		if member != by and member.global_position.distance_to(by.global_position) < 18.0:
			member.follow_alarm(by.get_threat())
