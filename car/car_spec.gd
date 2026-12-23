class_name CarSpec
extends Resource
## Everything that makes one vehicle different from the others: its model, its
## handling and its sounds. The defaults are the hatchback, which is the
## reference for how the game should feel.

## Shown in the game, so in German.
@export var display_name := "Auto"
@export var model: PackedScene
## The paint in the model's palette texture (16 x 4 fields), the main one first, which opponents
## in a race have in another colour. Not part of the handling: best laps stay valid when it changes.
@export var paint_fields: Array[Vector2i] = [Vector2i(7, 1)]

@export_group("Engine")
@export_range(400, 8000, 50, "suffix:kg") var mass := 1200.0
## Total drive force. Acceleration is this divided by the mass.
@export_range(1000, 40000, 100, "suffix:N") var engine_force := 7000.0
## Engine force fades to zero towards this speed.
@export_range(20, 300, 5, "suffix:km/h") var top_speed_kmh := 130.0
## Drives all four wheels instead of the rear ones, so the tail slides less.
@export var all_wheel_drive := false

@export_group("Brakes and steering")
## Independent of the mass: the same value stops every vehicle equally fast.
@export_range(1, 200, 1) var brake_strength := 40.0
## Maximum steering angle when driving slowly.
@export_range(5, 50, 1, "suffix:°") var steer_angle_slow := 32.0
## How quickly the front wheels turn.
@export_range(10, 300, 5, "suffix:°/s") var steer_speed := 90.0
## Cornering force allowed at speed, in multiples of gravity. The steering angle
## shrinks with speed to stay within it. Higher turns tighter but may spin.
@export_range(0.3, 3.0, 0.05, "suffix:g") var max_cornering := 1.2

@export_group("Tyres and suspension")
## Grip of the tyres on every ground. 1 is the hatchback.
@export_range(0.3, 2.0, 0.05) var grip := 1.0
## How much ground looser than dirt, such as snow or mud, affects this vehicle.
## 0.5 loses only half as much grip and speed there, 1.2 loses more.
@export_range(0, 1.5, 0.05) var loose_ground_loss := 1.0
## Higher is firmer.
@export_range(10, 100, 1) var suspension_stiffness := 40.0
## How far the body leans in corners and dips when braking, per 1 g of force.
## Only for the looks: it does not affect the driving.
@export_range(0, 10, 0.5, "suffix:°") var body_lean := 0.0

@export_group("Camera")
## Height of the camera behind the vehicle. Tall vehicles need more, or their
## rear hides the road.
@export_range(0.5, 10, 0.1, "suffix:m") var camera_height := 2.4
@export_range(2, 20, 0.1, "suffix:m") var camera_distance := 6.5
## Camera position for the bonnet view: just above the bonnet, or in front of
## the windscreen if there is no bonnet. +Z is forward.
@export var bonnet_camera := Vector3(0.0, 1.5, 0.8)

@export_group("Sound")
## Below 1 the engine sounds bigger and deeper, above 1 smaller and higher.
@export_range(0.4, 2.0, 0.05) var engine_pitch := 1.0
## Leave empty for vehicles without a siren.
@export var siren: AudioStream
