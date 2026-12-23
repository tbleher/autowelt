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
## Something the animal always has with it, such as the unicorn's glow.
@export var extra: PackedScene
@export var reaction := Reaction.FLEE
## Distance at which the animal reacts to a car at town speed. A faster car or a
## siren is noticed from further away, a standing one only close by.
@export_range(2, 80, 1, "suffix:m") var reaction_distance := 20.0
@export_range(0.2, 5, 0.1, "suffix:m/s") var walk_speed := 1.2
@export_range(2, 25, 0.5, "suffix:m/s") var run_speed := 10.0
## Whether it grazes between walks. Otherwise it stands and looks around, for less
## time, so that it wanders more.
@export var grazes := true
## Lying down and sleeping, made by tools/make_sleep_animations.gd. Animals that have it
## sleep at night. Leave empty for those that are active then, such as foxes.
@export var sleep: AnimationLibrary

@export_group("Voice")
## One is chosen at random for every call. Leave empty for silent animals.
@export var calls: Array[AudioStream] = []
@export_range(0.4, 2, 0.01) var voice_pitch := 1.0
@export_range(-40, 12, 0.5, "suffix:dB") var voice_volume_db := 0.0
## Average time between the calls of a whole herd while nothing happens. 0 = never.
@export_range(0, 120, 1, "suffix:s") var calm_pause := 20.0
## Average time between the calls of one animal while it chases or charges.
## 0 = never.
@export_range(0, 10, 0.1, "suffix:s") var excited_pause := 0.0
## Share of the animals that call when they take fright.
@export_range(0, 1, 0.05) var fright_calls := 0.0

@export_group("Animation")
## Speed at which the feet do not slide when the animation plays normally,
## for the model at its original size.
@export_range(0.5, 10, 0.1, "suffix:m/s") var walk_stride := 2.6
@export_range(2, 30, 0.1, "suffix:m/s") var run_stride := 13.0
