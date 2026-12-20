@tool
class_name LapGate
extends Marker3D
## A line across the track for `LapTimer`. Its +Z (blue arrow) points the way
## the cars drive; the line is its local X axis.

enum State { AHEAD, PASSED, MISSED }

## How far the line reaches to each side of the marker. Wide enough for
## run-off areas, but short of other parts of the track.
@export_range(2, 60, 1, "suffix:m") var half_width := 15.0
## How far above and below the marker a car still counts.
@export_range(1, 20, 0.5, "suffix:m") var half_height := 5.0


## Where between `from` and `to` (0 to 1) the car crossed the line forwards,
## or -1 if it did not.
func crossing(from: Vector3, to: Vector3) -> float:
	return _crossing(from, to, half_width)


## The same for the line as far as a car counts as having gone past the gate.
func passing(from: Vector3, to: Vector3) -> float:
	return _crossing(from, to, get_reach())


func get_reach() -> float:
	return half_width


## Shows whether the player has passed it; an invisible line shows nothing.
func show_state(_state: State) -> void:
	pass


func _crossing(from: Vector3, to: Vector3, width: float) -> float:
	var inverse := global_transform.affine_inverse()
	var a := inverse * from
	var b := inverse * to
	if not (a.z < 0.0 and b.z >= 0.0):
		return -1.0
	var t := a.z / (a.z - b.z)
	var hit := a.lerp(b, t)
	if absf(hit.x) > width or absf(hit.y) > half_height:
		return -1.0
	return t
