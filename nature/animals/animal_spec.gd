class_name AnimalSpec
extends Resource
## A kind of animal: its model, its size and how it reacts to the car.

enum Reaction {
	## Runs away early.
	FLEE,
	## Looks at the car and only steps aside when it must.
	CALM,
	## Runs after a car that drives past.
	CHASE,
	## Attacks a car that comes too close.
	CHARGE,
}

@export var model: PackedScene
@export_range(0.05, 2, 0.01) var model_scale := 0.5
@export var reaction := Reaction.FLEE
## Distance at which the animal reacts to a car at town speed. A faster car or a
## siren is noticed from further away, a standing one only close by.
@export_range(2, 80, 1, "suffix:m") var reaction_distance := 20.0
@export_range(0.2, 5, 0.1, "suffix:m/s") var walk_speed := 1.2
@export_range(2, 25, 0.5, "suffix:m/s") var run_speed := 10.0

@export_group("Animation")
## Speed at which the feet do not slide when the animation plays normally,
## for the model at its original size.
@export_range(0.5, 10, 0.1, "suffix:m/s") var walk_stride := 2.6
@export_range(2, 30, 0.1, "suffix:m/s") var run_stride := 13.0
