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
	## Stands its ground, turns its back to a car that comes too close and swings its tail.
	GUARD,
}

@export var model: PackedScene
@export_range(0.05, 2, 0.01) var model_scale := 0.5
## Something the animal always has with it, such as the unicorn's glow.
@export var extra: PackedScene
@export var reaction := Reaction.FLEE
## Distance at which the animal reacts to a car at town speed. A faster car or a
## siren is noticed from further away, a standing one only close by.
@export_range(2, 80, 1, "suffix:m") var reaction_distance := 20.0
## Slowest car that it runs after, for the reaction CHASE. It only looks at slower ones.
@export_range(0.5, 15, 0.5, "suffix:m/s") var chase_from := 2.0
@export_range(0.2, 5, 0.1, "suffix:m/s") var walk_speed := 1.2
@export_range(2, 25, 0.5, "suffix:m/s") var run_speed := 10.0
## Whether it grazes between walks. Otherwise it stands and looks around, for less
## time, so that it wanders more.
@export var grazes := true
## Seen from this far away; more for the giants.
@export_range(50, 600, 10, "suffix:m") var visible_distance := 260.0
## Takes off instead of running away (`FlyingAnimal`). Needs the animations "Fly", "Fly fast" and "Glide".
@export var flies := false
@export_range(2, 30, 0.5, "suffix:m/s") var fly_speed := 9.0
## It gallops before it takes off, keeps up with a car beside it first, circles above the car and lands
## running (with `flies`). Such as the winged horse.
@export var running_start := false
## Lives in the water and only comes onto the low shore, such as crocodiles.
@export var swims := false
## How deep its feet are below the surface when it swims.
@export_range(0, 3, 0.05, "suffix:m") var swim_depth := 0.4
## Lying down and sleeping, made by tools/make_sleep_animations.gd. Animals that have it
## sleep at night. Leave empty for those that are active then, such as foxes.
@export var sleep: AnimationLibrary
## Sleeps by day and is awake at night instead, such as lions.
@export var sleeps_by_day := false

## Steepest ground it walks on, as height per distance (0.6 is 31 degrees, 1.2 is 50). More for
## climbers, which lean fully with the slope and are slower on it.
@export_range(0.2, 2, 0.05) var max_slope := 0.6

@export_group("Album")
## Name in the animal album (German). Without one it cannot be photographed.
@export var display_name := ""
## Where or how to find it; shown in the album until it has been photographed.
@export var hint := ""
## Something to learn about it; shown with its photo.
@export_multiline var fact := ""

@export_group("Big and strong")
## Cars neither frighten nor throw it: they bounce off.
@export var fearless := false
## How close its middle gets to the car's side.
@export_range(0.2, 5, 0.05, "suffix:m") var body_radius := 0.45
## Length of its trunk, for animals much longer than wide: cars bounce off all along it.
@export_range(0, 12, 0.5, "suffix:m") var body_length := 0.0
## Where the middle of that trunk is, in front of the model's origin.
@export_range(-3, 3, 0.1, "suffix:m") var body_middle := 0.0
## For giants that cars can drive under: only the feet touch the car, each this thick. 0 = the whole trunk.
@export_range(0, 2, 0.05, "suffix:m") var leg_radius := 0.0
## How far its tail reaches behind the origin when it guards itself.
@export_range(0, 10, 0.1, "suffix:m") var tail_reach := 0.0
## How long it charges before it gives up.
@export_range(2, 60, 1, "suffix:s") var charge_time := 8.0
## Speed that its charge or its tail gives the car, away from it.
@export_range(0, 10, 0.1, "suffix:m/s") var charge_push := 1.6
## It first comes up beside the car, this far away, and attacks from there, so that it does
## not run into the camera behind the car. 0 = straight at the car.
@export_range(0, 12, 0.5, "suffix:m") var charge_beside := 0.0
## Its surface vanishes this close to the camera, or one would see it from the inside. 0 = never.
@export_range(0, 6, 0.1, "suffix:m") var fade_near := 0.0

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
@export_range(0.5, 15, 0.1, "suffix:m/s") var walk_stride := 2.6
@export_range(2, 30, 0.1, "suffix:m/s") var run_stride := 13.0
