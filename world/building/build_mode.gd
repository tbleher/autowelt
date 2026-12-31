class_name BuildMode
extends CanvasLayer
## Build mode: the player builds a Bauwerk from basic shapes in the level's `Building`.
## The game is paused meanwhile; a camera of its own looks down at the place in front of
## the car. Part of the HUD, built in code like the menu. Works with touch, mouse and keys:
## one finger or the left mouse button drags the view, objects and handles; two fingers
## zoom and turn the view (mouse: wheel and right button; keys: WASD, Q/E, +/-).

signal entered
signal left

enum State { IDLE, SELECTED }
enum Drag { NONE, PENDING, PAN, MOVE, HANDLE, PINCH }
enum Handle { SIZE, LIFT, TURN }
## Small pictures on buttons. The web build has only the game's own font, which lacks
## arrow characters such as ▾ and ↶: they showed as boxes in browsers.
enum Icon { MENU, TURN_LEFT, TURN_RIGHT }

const ACTION := &"build"
## Moving the finger further than this turns a tap into a drag.
const TAP_DISTANCE := 14.0
## Below this width (in units of the layout) the top row moves its message to a line below.
const NARROW_WIDTH := 1000.0
## Two fingers are never closer than this; a second touch nearer to the first is not a pinch.
const PINCH_MIN_DISTANCE := 40.0
## How long after a real finger touches made from mouse events are ignored.
const MOUSE_AFTER_FINGER_MS := 1000
const HANDLE_RADIUS := 17.0
const PICK_RADIUS := 34.0
const MIN_DISTANCE := 5.0
const MAX_DISTANCE := 300.0
const MIN_PITCH := 15.0
const MAX_PITCH := 85.0
const TURN_STEP := 15.0
const TILT_STEP := 5.0
const MAX_TILT := 90.0
const MAX_LIFT := 20.0
## Handles stand this far out from the faces.
const HANDLE_GAP := 0.35
## And at least this far on the screen.
const MIN_HANDLE_PIXELS := 34.0
const HANDLE_COLOR := Color(1.0, 0.85, 0.2)
const RING_COLOR := Color(1.0, 1.0, 1.0, 0.7)
const BAD_COLOR := Color(1.0, 0.45, 0.4)
## Room around buttons that belong together.
const GROUP_MARGIN := 3.0
## How each shape starts.
const START_SIZES: Array[Vector3] = [Vector3(2, 1, 2), Vector3(4, 1.5, 6), Vector3(4, 1, 4), Vector3(1.5, 1.5, 1.5),
		Vector3(1, 1, 4), Vector3(4, 0.5, 5)]

@export var car: Car
## Height of the buttons.
@export_range(30.0, 120.0, 1.0, "suffix:px") var button_height := 54.0
@export_range(10, 40, 1, "suffix:px") var font_size := 19
@export_range(0.0, 100.0, 1.0, "suffix:px") var margin := 14.0
## How quickly the keys move the view, in screen heights per second.
@export_range(0.1, 5.0, 0.1) var key_speed := 1.0

var active := false

var _building: Building
var _camera := Camera3D.new()
var _old_camera: Camera3D
var _focus := Vector3.ZERO
var _yaw := 0.0
var _pitch := 45.0
## The pitch the camera really has: steeper than _pitch where a hill is in the way.
var _shown_pitch := 45.0
var _distance := 25.0

var _state := State.IDLE
var _selected: BuiltObject
var _last_stuff := BuiltObject.Stuff.WOOD
var _last_color := 1
## Where the object being edited stands: xz, yaw, tilt, size and height above the ground.
var _edit := {}
var _valid_edit := {}
var _edit_problem := ""
var _was_emulating := false
## Whether physics runs while building, so that movable objects settle as they would.
var _gravity := true
var _car_frozen := false
var _car_velocity := Vector3.ZERO
var _car_spin := Vector3.ZERO

var _touches := {}
## When a real finger last touched or moved, in ms.
var _finger_ticks := -MOUSE_AFTER_FINGER_MS
var _drag := Drag.NONE
var _drag_from := Vector2.ZERO
var _drag_handle := {}
var _drag_start := {}
var _grab_offset := Vector2.ZERO
var _pinch_length := 1.0
var _pinch_angle := 0.0
var _pinch_middle := Vector2.ZERO
var _pinch_start := {}
var _orbiting := false

var _root: Control
var _overlay: Control
var _message: Label
var _count: Label
var _undo_button: Button
var _gravity_button: Button
var _shape_row: HFlowContainer
var _top: HBoxContainer
## Holds message and part count below the top row on a narrow screen, where they did not fit
## beside the buttons.
var _message_line: HBoxContainer
## Keeps the last buttons of the top row on the right while the message is below it.
var _top_spacer: Control
var _object_box: VBoxContainer
var _stuff_buttons: Array[Button] = []
var _fixed_button: Button
var _turbo_button: Button
var _stand_button: Button
var _reset_one_button: Button
var _color_row: HFlowContainer
var _name_button: Button
## Lists this level's Bauwerke and what can be done with them and with all objects.
var _panel: PanelContainer
var _panel_box: VBoxContainer
var _text_callback: JavaScriptObject


func _ready() -> void:
	layer = 3
	process_mode = Node.PROCESS_MODE_ALWAYS
	_add_action()
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_build_ui()
	_root.resized.connect(_fit_width)
	_fit_width()
	hide()


## Key B; the touch controls and the menu send the same action.
func _add_action() -> void:
	if InputMap.has_action(ACTION):
		return
	InputMap.add_action(ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_B
	InputMap.action_add_event(ACTION, key)


## Whether the current level can be built in.
func is_available() -> bool:
	return _find_building() != null and is_instance_valid(car)


func _find_building() -> Building:
	var node := get_tree().get_first_node_in_group(Building.GROUP)
	return node as Building if is_instance_valid(node) else null


func enter() -> void:
	if active or not is_available() or get_tree().paused:
		return
	if _building != _find_building():
		_building = _find_building()
		_building.object_replaced.connect(_on_object_replaced)
		_building.exchanging.connect(_on_exchanging)
	active = true
	_building.editing = true
	_orbiting = false
	get_tree().paused = true
	_old_camera = get_viewport().get_camera_3d()
	if _old_camera:
		_camera.fov = _old_camera.fov
		_camera.far = _old_camera.far
		_camera.near = _old_camera.near
	var forward := car.global_basis.z
	forward.y = 0.0
	forward = forward.normalized() if forward.length() > 0.1 else Vector3.FORWARD
	_yaw = rad_to_deg(atan2(-forward.x, -forward.z))
	_pitch = 42.0
	_distance = 18.0
	_focus = car.global_position + forward * 9.0
	_focus.y = _ground_height(_focus, car.global_position.y)
	_camera.make_current()
	_update_camera(0.0)
	# The car is held still, as its own scripts do not run while the game is paused.
	_car_frozen = car.freeze
	_car_velocity = car.linear_velocity
	_car_spin = car.angular_velocity
	car.freeze = true
	_apply_gravity()
	_was_emulating = Input.emulate_touch_from_mouse
	# Mouse and fingers then arrive the same way.
	Input.emulate_touch_from_mouse = true
	_touches.clear()
	_drag = Drag.NONE
	_set_state(State.IDLE)
	show()
	entered.emit()


## Pausing the game stops physics; it is started again while building if wanted.
## Also for the others' cars, which go on driving meanwhile.
func _apply_gravity() -> void:
	PhysicsServer3D.set_active(_gravity or _building.shared)
	_gravity_button.visible = not _building.shared
	if _gravity:
		_building.wake_all()
	_mark(_gravity_button, _gravity)


func _toggle_gravity() -> void:
	_gravity = not _gravity
	_apply_gravity()
	_flash("Teile fallen und kippen wie beim Fahren" if _gravity else "Alles bleibt stehen, bis du losfährst", false)


func leave() -> void:
	if not active:
		return
	_cancel_drag()
	_deselect()
	_building.save()
	_building.editing = false
	active = false
	hide()
	Input.emulate_touch_from_mouse = _was_emulating
	if is_instance_valid(_old_camera):
		_old_camera.make_current()
	car.freeze = _car_frozen
	car.linear_velocity = _car_velocity
	car.angular_velocity = _car_spin
	get_tree().paused = false
	left.emit()


## Another player has changed or removed a part of the common Bauwerk: the later change counts.
func _on_object_replaced(object: BuiltObject, removed: bool) -> void:
	if not active or object != _selected:
		return
	_drag = Drag.NONE
	if removed:
		_deselect()
		_flash("Dieses Teil hat gerade jemand entfernt")
	else:
		_select(object)


## Another Bauwerk comes into the world: playing together begins or ends.
func _on_exchanging() -> void:
	if not active:
		return
	_cancel_drag()
	_deselect()
	_panel.hide()
	_flash("Jetzt baut ihr zusammen" if not _building.shared else "Du baust wieder allein", false)
	_apply_gravity.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if not active and event.is_action_pressed(ACTION) and not get_tree().paused:
		enter()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not active:
		return
	if _is_mouse_beside_finger(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		# The browser may lose the release of the right button (an error report: every mouse
		# move had it down, even while driving), and then the view turned with every edit.
		# Whoever presses the left button or a finger is not turning the view.
		if event.pressed:
			_orbiting = false
		_on_touch(event)
	elif event is InputEventScreenDrag:
		_on_touch_drag(event)
	elif event is InputEventMouseButton:
		_on_mouse_button(event)
	elif event is InputEventMouseMotion and _orbiting:
		_turn_view(event.relative)
		get_viewport().set_input_as_handled()
	elif _is_typing():
		return
	elif event is InputEventKey or event is InputEventAction or event is InputEventJoypadButton:
		_on_key(event)


func _on_key(event: InputEvent) -> void:
	if event.is_action_pressed(ACTION):
		leave()
	elif event.is_action_pressed("menu"):
		if _panel.visible:
			_panel.hide()
		elif _state == State.SELECTED:
			_deselect()
		else:
			leave()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_DELETE, KEY_BACKSPACE:
				if _state == State.SELECTED:
					_remove_selected()
			KEY_Z:
				if event.ctrl_pressed or event.meta_pressed:
					_undo()
			_:
				return
	else:
		return
	get_viewport().set_input_as_handled()


func _on_mouse_button(event: InputEventMouseButton) -> void:
	if not event.pressed and (event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE):
		_orbiting = false
		return
	if _over_ui(event.position):
		return
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			_distance = clampf(_distance * 0.9, MIN_DISTANCE, MAX_DISTANCE)
		MOUSE_BUTTON_WHEEL_DOWN:
			_distance = clampf(_distance * 1.1, MIN_DISTANCE, MAX_DISTANCE)
		MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
			_orbiting = event.pressed
		_:
			return
	get_viewport().set_input_as_handled()


func _turn_view(relative: Vector2) -> void:
	_yaw -= relative.x * 0.3
	_pitch = clampf(_pitch + relative.y * 0.25, MIN_PITCH, MAX_PITCH)


# --- Fingers and the left mouse button ---

## Mobile Firefox also sends mouse events for a finger that stays down. Made into touches,
## they were a second finger right beside the first, and that "pinch" spun the view wildly.
## Touches that Godot makes from the mouse have the emulation device; real fingers do not.
func _is_mouse_beside_finger(event: InputEvent) -> bool:
	var touch := event is InputEventScreenTouch or event is InputEventScreenDrag
	var mouse := event is InputEventMouseButton or event is InputEventMouseMotion
	if touch and event.device != InputEvent.DEVICE_ID_EMULATION:
		_finger_ticks = Time.get_ticks_msec()
		return false
	if not (mouse or touch):
		return false
	# Mouse events that Godot makes from fingers are not looked at here anyway.
	if mouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return false
	return Time.get_ticks_msec() - _finger_ticks < MOUSE_AFTER_FINGER_MS

func _on_touch(event: InputEventScreenTouch) -> void:
	if event.pressed:
		if _over_ui(event.position):
			return
		get_viewport().set_input_as_handled()
		if _touches.size() == 1 and not _touches.has(event.index) \
				and _touches.values()[0].distance_to(event.position) < PINCH_MIN_DISTANCE:
			return
		_touches[event.index] = event.position
		if _touches.size() == 2:
			_start_pinch()
		elif _touches.size() == 1:
			_start_drag(event.position)
		return
	if not _touches.has(event.index):
		return
	_touches.erase(event.index)
	get_viewport().set_input_as_handled()
	if _drag == Drag.PINCH:
		# The finger left behind does nothing until all are lifted.
		if _touches.is_empty():
			_drag = Drag.NONE
		return
	if _touches.is_empty():
		_end_drag(event.position)


func _on_touch_drag(event: InputEventScreenDrag) -> void:
	if not _touches.has(event.index):
		return
	_touches[event.index] = event.position
	get_viewport().set_input_as_handled()
	match _drag:
		Drag.PINCH:
			_update_pinch()
		Drag.PENDING:
			if event.position.distance_to(_drag_from) > TAP_DISTANCE:
				_drag = Drag.PAN
				_pan(_drag_from, event.position)
		Drag.PAN:
			_pan(event.position - event.relative, event.position)
		Drag.MOVE:
			_drag_move(event.position)
		Drag.HANDLE:
			_drag_handle_to(event.position)


func _start_drag(at: Vector2) -> void:
	_drag_from = at
	_drag = Drag.PENDING
	if _state != State.SELECTED or not is_instance_valid(_selected):
		return
	var handle := _handle_at(at)
	var on_object := _pick(at) == _selected
	# Right on a handle, or near one and not on the object.
	if not handle.is_empty() and (not on_object or handle.distance < HANDLE_RADIUS + 6.0):
		_drag = Drag.HANDLE
		_drag_handle = handle
		_begin_edit()
		return
	if on_object:
		var hit := _ray_hit(at, [_selected.get_rid()])
		if not hit.is_empty():
			_drag = Drag.MOVE
			var point: Vector3 = hit.position
			_grab_offset = _edit.xz - Vector2(point.x, point.z)
			_begin_edit()


func _end_drag(at: Vector2) -> void:
	match _drag:
		Drag.PENDING:
			_tap(at)
		Drag.MOVE, Drag.HANDLE:
			_finish_edit()
	_drag = Drag.NONE


func _cancel_drag() -> void:
	if _drag == Drag.MOVE or _drag == Drag.HANDLE:
		_finish_edit()
	_drag = Drag.NONE
	_touches.clear()
	_orbiting = false


func _tap(at: Vector2) -> void:
	var object := _pick(at)
	if object:
		_select(object)
	elif _state == State.SELECTED:
		_deselect()


func _start_pinch() -> void:
	if _drag == Drag.MOVE or _drag == Drag.HANDLE:
		_finish_edit()
	_drag = Drag.PINCH
	var points: Array = _touches.values()
	var a: Vector2 = points[0]
	var b: Vector2 = points[1]
	_pinch_length = maxf(a.distance_to(b), 1.0)
	_pinch_angle = (b - a).angle()
	_pinch_middle = (a + b) / 2.0
	_pinch_start = {"distance": _distance, "yaw": _yaw, "pitch": _pitch}


func _update_pinch() -> void:
	var points: Array = _touches.values()
	if points.size() < 2:
		return
	var a: Vector2 = points[0]
	var b: Vector2 = points[1]
	_distance = clampf(_pinch_start.distance * _pinch_length / maxf(a.distance_to(b), 1.0),
			MIN_DISTANCE, MAX_DISTANCE)
	_yaw = _pinch_start.yaw + rad_to_deg(angle_difference(_pinch_angle, (b - a).angle()))
	# Both fingers up or down tilt the view.
	var middle := (a + b) / 2.0
	_pitch = clampf(_pinch_start.pitch + (middle.y - _pinch_middle.y) * 0.25, MIN_PITCH, MAX_PITCH)


## Moves the view so that the ground under the finger stays under it.
func _pan(from: Vector2, to: Vector2) -> void:
	var a: Variant = _plane_point(from, _focus.y)
	var b: Variant = _plane_point(to, _focus.y)
	if a == null or b == null:
		return
	var step: Vector3 = a - b
	step.y = 0.0
	_focus += step.limit_length(_distance)


# --- Camera ---

func _process(delta: float) -> void:
	if not active:
		return
	_move_with_keys(delta)
	_update_camera(delta)
	_update_labels()
	_overlay.queue_redraw()


func _move_with_keys(delta: float) -> void:
	if _drag == Drag.MOVE or _drag == Drag.HANDLE or _is_typing():
		return
	var move := Input.get_vector("steer_left", "steer_right", "brake_reverse", "accelerate")
	if move != Vector2.ZERO:
		var turn := Basis(Vector3.UP, deg_to_rad(_yaw))
		var step := turn * Vector3(move.x, 0.0, -move.y) * _distance * key_speed * delta
		_focus += step
	var spin := float(Input.is_physical_key_pressed(KEY_Q)) - float(Input.is_physical_key_pressed(KEY_E))
	_yaw += spin * 90.0 * delta
	var zoom := float(Input.is_physical_key_pressed(KEY_MINUS) or Input.is_physical_key_pressed(KEY_KP_SUBTRACT)) \
			- float(Input.is_physical_key_pressed(KEY_EQUAL) or Input.is_physical_key_pressed(KEY_KP_ADD))
	_distance = clampf(_distance * exp(zoom * 1.5 * delta), MIN_DISTANCE, MAX_DISTANCE)


func _update_camera(delta: float) -> void:
	var level := _building.get_parent() as Level
	if level and level.map_area.has_area():
		var area := level.map_area
		_focus.x = clampf(_focus.x, area.position.x, area.end.x)
		_focus.z = clampf(_focus.z, area.position.y, area.end.y)
	var ground := _ground_height(_focus, _focus.y)
	# Follow the ground smoothly, but never stay below it: from inside a hill the ray
	# below would hit the hill at once and pull the camera right up to the focus.
	_focus.y = ground if delta <= 0.0 else maxf(lerpf(_focus.y, ground, 1.0 - exp(-6.0 * delta)), ground)
	# When a hill or a drop hides the focus, look down more steeply over it; pulling the
	# camera in towards the focus filled the screen with whatever stood there.
	var needed := _pitch
	var hit := _camera_blocked(needed)
	while not hit.is_empty() and needed < MAX_PITCH:
		needed = minf(needed + 5.0, MAX_PITCH)
		hit = _camera_blocked(needed)
	if delta <= 0.0 or needed >= _shown_pitch:
		_shown_pitch = needed
	else:
		_shown_pitch = lerpf(_shown_pitch, needed, 1.0 - exp(-3.0 * delta))
		hit = _camera_blocked(_shown_pitch)
	var wanted := _camera_place(_shown_pitch)
	# Only if even that is blocked, come closer.
	if not hit.is_empty():
		wanted = hit.position + (_focus - wanted).normalized() * 0.5
	wanted.y = maxf(wanted.y, _ground_height(wanted, wanted.y) + 1.0)
	_camera.global_transform = Transform3D(Basis(), wanted).looking_at(_focus, Vector3.UP)


func _camera_place(pitch: float) -> Vector3:
	var turn := Basis(Vector3.UP, deg_to_rad(_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(-pitch))
	return _focus + turn * Vector3(0.0, 0.0, _distance)


## What stands between the focus and the camera at this pitch; empty if nothing.
func _camera_blocked(pitch: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(_focus + Vector3.UP * 0.5, _camera_place(pitch), 1)
	if is_instance_valid(car):
		query.exclude = [car.get_rid()]
	return _space().intersect_ray(query)


## Height of the ground (terrain or built objects) below a point.
func _ground_height(at: Vector3, otherwise: float, exclude: Array[RID] = []) -> float:
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 200.0, at + Vector3.DOWN * 400.0, 1)
	var skipped := exclude.duplicate()
	if is_instance_valid(car):
		skipped.append(car.get_rid())
	query.exclude = skipped
	var hit := _space().intersect_ray(query)
	return hit.position.y if not hit.is_empty() else otherwise


func _space() -> PhysicsDirectSpaceState3D:
	return _camera.get_world_3d().direct_space_state


func _ray_hit(at: Vector2, exclude: Array[RID] = []) -> Dictionary:
	var from := _camera.project_ray_origin(at)
	var query := PhysicsRayQueryParameters3D.create(from, from + _camera.project_ray_normal(at) * 2000.0, 1)
	query.exclude = exclude
	return _space().intersect_ray(query)


## Where the ray through a point of the screen meets a level plane, or null.
func _plane_point(at: Vector2, height: float) -> Variant:
	return Plane(Vector3.UP, height).intersects_ray(_camera.project_ray_origin(at),
			_camera.project_ray_normal(at))


func _pick(at: Vector2) -> BuiltObject:
	var hit := _ray_hit(at)
	var object := hit.get("collider") as BuiltObject
	return object if object and object.get_parent() == _building else null


func _screen_radius(object: BuiltObject) -> float:
	var center := object.global_position
	var side := _camera.global_basis.x * object.size.length() / 2.0
	return _camera.unproject_position(center).distance_to(_camera.unproject_position(center + side))


# --- Placing and editing ---

## Puts a new object of this kind in the middle of the view, or as close to it as it may
## stand, and selects it: from there it is moved and changed like any other.
func _choose_shape(kind: BuiltObject.Shape) -> void:
	if _building.is_full():
		_flash("Kein Platz mehr: höchstens %d Teile" % _building.max_objects)
		return
	_deselect()
	var object := BuiltObject.new()
	object.shape = kind
	object.size = START_SIZES[kind]
	object.stuff = BuiltObject.Stuff.RUBBER if kind == BuiltObject.Shape.SPHERE else _last_stuff
	object.fixed = kind != BuiltObject.Shape.SPHERE or _building.shared
	object.color = _last_color
	object.held = true
	object.rebuild()
	var middle := _focus
	var skipped: Array[RID] = []
	if is_instance_valid(car):
		skipped.append(car.get_rid())
	var hit := _ray_hit(_root.size / 2.0, skipped)
	if not hit.is_empty():
		middle = hit.position
	# The low end of a wedge towards the camera.
	var yaw := wrapf(snappedf(_yaw + 180.0, TURN_STEP), -180.0, 180.0)
	var edit := {"xz": Vector2(middle.x, middle.z), "yaw": yaw, "tilt": 0.0, "size": object.size, "lift": 0.0}
	object.position = middle
	_building.remember()
	_building.add_object(object)
	var first_problem := ""
	for spot in _free_spots():
		var tried := edit.duplicate()
		tried.xz += spot
		if _apply_edit(object, tried):
			_building.save()
			_select(object)
			return
		if first_problem == "":
			first_problem = _edit_problem
	_building.remove_object(object)
	_building.forget_last()
	_edit_problem = ""
	_flash(first_problem)


## Where to try a new object, nearest to the middle of the view first.
static func _free_spots() -> Array[Vector2]:
	var spots: Array[Vector2] = [Vector2.ZERO]
	for ring in range(1, 6):
		for i in ring * 6:
			spots.append(Vector2.from_angle(TAU * i / (ring * 6)) * ring * 2.0)
	return spots


func _select(object: BuiltObject) -> void:
	if is_instance_valid(_selected) and _selected != object:
		_selected.set_look(BuiltObject.Look.NORMAL)
		_selected.held = false
	_selected = object
	# Held still while edited, so that it does not move away under the finger.
	object.held = true
	_edit = _edit_of(object)
	_valid_edit = _edit.duplicate()
	_edit_problem = ""
	object.set_look(BuiltObject.Look.SELECTED)
	_set_state(State.SELECTED)


func _deselect() -> void:
	if is_instance_valid(_selected):
		_selected.set_look(BuiltObject.Look.NORMAL)
		_selected.held = false
		_building.wake_all()
	_selected = null
	_edit_problem = ""
	if _state == State.SELECTED:
		_set_state(State.IDLE)


## The place of an object as it was built.
func _edit_of(object: BuiltObject) -> Dictionary:
	var edit := {"xz": Vector2(object.home_position.x, object.home_position.z), "yaw": object.home_yaw,
			"tilt": object.home_tilt, "size": object.size, "lift": 0.0}
	var place := _place_for(object, edit)
	edit.lift = clampf(snappedf(object.home_position.y - place.origin.y, BuiltObject.STEP), 0.0, MAX_LIFT)
	return edit


func _begin_edit() -> void:
	_building.remember()
	_drag_start = _edit.duplicate()
	_valid_edit = _edit.duplicate()


## Keeps a valid change, or takes the object back to the last place where it could stand.
func _finish_edit() -> void:
	if not is_instance_valid(_selected):
		return
	if _edit_problem != "":
		_edit = _valid_edit.duplicate()
		_apply_edit(_selected, _edit)
	if _edit == _drag_start:
		_building.forget_last()
	else:
		_building.save()
	_selected.set_look(BuiltObject.Look.SELECTED)


## Applies a change made with the buttons at once.
func _change(edit: Dictionary) -> void:
	if not is_instance_valid(_selected):
		return
	var old := _edit.duplicate()
	_building.remember()
	if _apply_edit(_selected, edit):
		_edit = edit
		_building.save()
	else:
		_building.forget_last()
		_edit = old
		_apply_edit(_selected, old)
		_flash(_edit_problem)
	_selected.set_look(BuiltObject.Look.SELECTED)


## Puts the object where the edit says; returns whether it may stand there.
func _apply_edit(object: BuiltObject, edit: Dictionary) -> bool:
	if object.size != edit.size:
		object.size = edit.size
		object.rebuild()
	var place := _place_for(object, edit)
	place.origin.y += edit.lift
	object.home_position = place.origin
	object.home_yaw = edit.yaw
	object.home_tilt = edit.tilt
	object.go_home()
	_building.wake_all()
	_edit_problem = _building.check_place(object, place)
	if _edit_problem == "":
		_valid_edit = edit.duplicate()
	object.set_look(BuiltObject.Look.SELECTED if _edit_problem == "" else BuiltObject.Look.BAD)
	return _edit_problem == ""


## Where an object stands on the ground at the edit's place, without its lift.
## Fixed objects may reach into the ground and stand on its lowest point below them;
## movable ones stand on its highest point, so that they settle without overlapping.
func _place_for(object: BuiltObject, edit: Dictionary) -> Transform3D:
	var basis := BuiltObject.make_basis(edit.yaw, edit.tilt)
	var size: Vector3 = edit.size
	var half := size / 2.0
	# Half sizes along the world's X and Z, for snapping the edges to the grid.
	var reach_x := absf(basis.x.x) * half.x + absf(basis.y.x) * half.y + absf(basis.z.x) * half.z
	var reach_z := absf(basis.x.z) * half.x + absf(basis.y.z) * half.y + absf(basis.z.z) * half.z
	var xz: Vector2 = edit.xz
	if is_zero_approx(fmod(absf(edit.yaw), 90.0)):
		xz.x = snappedf(xz.x - reach_x, BuiltObject.STEP) + reach_x
		xz.y = snappedf(xz.y - reach_z, BuiltObject.STEP) + reach_z
	else:
		xz = xz.snapped(Vector2.ONE * BuiltObject.STEP)
	var center := Vector3(xz.x, 0.0, xz.y)
	# The ground without objects; objects are stood on afterwards.
	var exclude: Array[RID] = [object.get_rid()]
	for other in _building.get_objects():
		exclude.append(other.get_rid())
	var middle := _ground_height(center, 0.0, exclude)
	var heights: Array[float] = [middle]
	var flat_x := Vector3(basis.x.x, 0.0, basis.x.z) * half.x * 0.9
	var flat_z := Vector3(basis.z.x, 0.0, basis.z.z) * half.z * 0.9
	if object.shape == BuiltObject.Shape.SPHERE:
		flat_x = Vector3(half.x * 0.6, 0.0, 0.0)
		flat_z = Vector3(0.0, 0.0, half.x * 0.6)
	for corner: Vector3 in [flat_x + flat_z, flat_x - flat_z, -flat_x + flat_z, -flat_x - flat_z]:
		heights.append(_ground_height(center + corner, middle, exclude))
	var bottom: float = heights.min() if object.fixed else heights.max() + 0.02
	center.y = bottom + object.get_half_height(basis)
	# On top of every object that it would reach into, wherever that is below it.
	return _building.stack_on_objects(object, Transform3D(basis, center))


func _drag_move(at: Vector2) -> void:
	var hit := _ray_hit(at, [_selected.get_rid()])
	if hit.is_empty():
		return
	var edit := _edit.duplicate()
	edit.xz = Vector2(hit.position.x, hit.position.z) + _grab_offset
	_edit = edit
	_apply_edit(_selected, edit)


## The handles of the selected object: where they are and what they change.
func _handles() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	if not is_instance_valid(_selected):
		return list
	var place := _selected.global_transform
	var half := _selected.size / 2.0
	var kind := _selected.shape
	# Far enough out on the screen, so that small objects can still be grabbed between them.
	var gap := maxf(HANDLE_GAP, MIN_HANDLE_PIXELS / _pixels_per_metre(place.origin))
	var round_shape := kind == BuiltObject.Shape.SPHERE or kind == BuiltObject.Shape.CYLINDER
	# The top changes the height, or the diameter of round shapes. On a part that stands
	# upright it points sideways: then on the side away from the ring's knob.
	var up_sign := 1.0
	var knob := _ring_point(deg_to_rad(_edit.yaw)) - place.origin
	if absf(place.basis.y.y) < 0.7 and place.basis.y.dot(knob) > 0.0:
		up_sign = -1.0
	list.append({"kind": Handle.SIZE, "axis": 1, "sign": up_sign,
			"at": place * Vector3(0.0, up_sign * (half.y + gap), 0.0)})
	if not round_shape:
		for side in [-1.0, 1.0]:
			list.append({"kind": Handle.SIZE, "axis": 0, "sign": side,
					"at": place * Vector3(side * (half.x + gap), 0.0, 0.0)})
	if kind != BuiltObject.Shape.SPHERE:
		for side in [-1.0, 1.0]:
			# Not under a part that stands upright: it would be in the ground.
			if (place.basis.z * side).normalized().y > -0.7:
				list.append({"kind": Handle.SIZE, "axis": 2, "sign": side,
						"at": place * Vector3(0.0, 0.0, side * (half.z + gap))})
	var top := place.origin.y + _selected.get_half_height(place.basis)
	# To the left of the top, so that it does not cover the handle there.
	var left := -_camera.global_basis.x
	left.y = 0.0
	list.append({"kind": Handle.LIFT, "at": Vector3(place.origin.x, top + gap, place.origin.z)
			+ left.normalized() * _ring_radius()})
	var offset := _knob_offset(list)
	list.append({"kind": Handle.TURN, "offset": offset, "at": _ring_point(deg_to_rad(_edit.yaw + offset))})
	return list


## How far along the ring the turn knob moves away from the part's front, in degrees: there
## the handle of a long part's far end covered it. Kept while the knob is dragged.
func _knob_offset(others: Array[Dictionary]) -> float:
	if _drag == Drag.HANDLE and _drag_handle.get("kind") == Handle.TURN:
		return _drag_handle.get("offset", 0.0)
	var taken: Array[Vector2] = []
	for handle in others:
		if not _camera.is_position_behind(handle.at):
			taken.append(_camera.unproject_position(handle.at))
	for offset: float in [0.0, 45.0, -45.0, 90.0, -90.0, 135.0, -135.0, 180.0]:
		var point := _ring_point(deg_to_rad(_edit.yaw + offset))
		if _camera.is_position_behind(point):
			continue
		var at := _camera.unproject_position(point)
		if taken.all(func(other: Vector2) -> bool: return at.distance_to(other) > HANDLE_RADIUS * 2.5):
			return offset
	return 0.0


func _ring_radius() -> float:
	var gap := maxf(0.8, MIN_HANDLE_PIXELS / _pixels_per_metre(_selected.global_position))
	return Vector2(_selected.size.x, _selected.size.z).length() / 2.0 + gap


## How big a metre looks on the screen at this place.
func _pixels_per_metre(at: Vector3) -> float:
	var distance := maxf(_camera.global_position.distance_to(at), 0.1)
	return _root.size.y / (2.0 * distance * tan(deg_to_rad(_camera.fov) / 2.0))


func _ring_height() -> float:
	return _selected.global_position.y - _selected.get_half_height(_selected.global_basis) + 0.05


func _ring_point(angle: float) -> Vector3:
	var middle := _selected.global_position
	return Vector3(middle.x + sin(angle) * _ring_radius(), _ring_height(), middle.z + cos(angle) * _ring_radius())


func _handle_at(at: Vector2) -> Dictionary:
	var best := {}
	var best_distance := PICK_RADIUS
	for handle in _handles():
		if _camera.is_position_behind(handle.at):
			continue
		var distance := at.distance_to(_camera.unproject_position(handle.at))
		if distance < best_distance:
			best = handle
			best["distance"] = distance
			best_distance = distance
	return best


func _drag_handle_to(at: Vector2) -> void:
	var edit := _drag_start.duplicate()
	var handle := _drag_handle
	match handle.kind as Handle:
		Handle.TURN:
			var point: Variant = _plane_point(at, _ring_height())
			if point == null:
				return
			var offset: Vector3 = point - _selected.global_position
			var knob: float = handle.get("offset", 0.0)
			edit.yaw = wrapf(snappedf(rad_to_deg(atan2(offset.x, offset.z)) - knob, TURN_STEP), -180.0, 180.0)
		Handle.LIFT:
			var metres := _metres_along(handle.at, Vector3.UP, at)
			edit.lift = clampf(snappedf(_drag_start.lift + metres, BuiltObject.STEP), 0.0, MAX_LIFT)
		Handle.SIZE:
			var axis: int = handle.axis
			var sign: float = handle.sign
			var basis := BuiltObject.make_basis(_drag_start.yaw, _drag_start.tilt)
			var direction := basis[axis] * sign
			var metres := _metres_along(handle.at, direction, at)
			var start_size: Vector3 = _drag_start.size
			var wanted := start_size
			if axis == 1 and (_selected.shape == BuiltObject.Shape.SPHERE
					or _selected.shape == BuiltObject.Shape.CYLINDER):
				wanted.x = start_size.y + metres
			else:
				wanted[axis] = start_size[axis] + metres
			var size := BuiltObject.clamp_size(_selected.shape, wanted)
			edit.size = size
			# The opposite face stays where it is.
			if axis != 1:
				var grow := (size[axis] - start_size[axis]) / 2.0
				var flat := Vector2(direction.x, direction.z)
				edit.xz = _drag_start.xz + flat * grow
	if edit != _edit:
		_edit = edit
		_apply_edit(_selected, edit)


## How far the pointer has moved along a direction in the world, in metres.
func _metres_along(from: Vector3, direction: Vector3, at: Vector2) -> float:
	var a := _camera.unproject_position(from)
	var b := _camera.unproject_position(from + direction)
	var per_metre := b - a
	if per_metre.length() < 2.0:
		return 0.0
	return (at - _drag_from).dot(per_metre) / per_metre.length_squared()


# --- Buttons ---

func _set_stuff(kind: BuiltObject.Stuff) -> void:
	if not is_instance_valid(_selected) or _selected.stuff == kind:
		return
	_building.remember()
	_selected.stuff = kind
	_last_stuff = kind
	_selected.rebuild()
	_after_property_change()


func _set_color(index: int) -> void:
	_last_color = index
	_color_row.hide()
	if not is_instance_valid(_selected) or _selected.color == index:
		return
	_building.remember()
	_selected.color = index
	_selected.rebuild()
	_after_property_change()


func _toggle_fixed() -> void:
	if not is_instance_valid(_selected):
		return
	_building.remember()
	_selected.fixed = not _selected.fixed
	_selected.rebuild()
	_after_property_change()


## None, +10, +20, +40 km/h, and none again.
func _next_turbo() -> void:
	if not is_instance_valid(_selected):
		return
	_building.remember()
	var turbos := BuiltObject.TURBOS
	_selected.turbo = turbos[(turbos.find(_selected.turbo) + 1) % turbos.size()]
	_selected.rebuild()
	_after_property_change()
	_flash("Turbo: Autos werden hier %d km/h schneller" % _selected.turbo if _selected.turbo else "Turbo aus", false)


## A movable object must stand clear of the ground: it is put back on its place again.
func _after_property_change() -> void:
	_selected.go_home()
	if not _apply_edit(_selected, _edit):
		_flash(_edit_problem)
		_undo_and_reselect()
		return
	_selected.set_look(BuiltObject.Look.SELECTED)
	_building.save()
	_update_buttons()


func _tilt(step: float) -> void:
	var edit := _edit.duplicate()
	edit.tilt = clampf(edit.tilt + step, -MAX_TILT, MAX_TILT)
	_change(edit)
	_update_buttons()


## Cylinders stand upright or lie down at one tap; tilting goes in small steps.
func _stand_up() -> void:
	var edit := _edit.duplicate()
	edit.tilt = 0.0 if _is_upright() else MAX_TILT
	_change(edit)
	_update_buttons()


func _is_upright() -> bool:
	return not _edit.is_empty() and absf(_edit.tilt) >= 45.0


func _copy_selected() -> void:
	if not is_instance_valid(_selected):
		return
	if _building.is_full():
		_flash("Kein Platz mehr: höchstens %d Teile" % _building.max_objects)
		return
	var copy := BuiltObject.from_data(_selected.to_data())
	copy.fixed = _selected.fixed
	copy.rebuild()
	_building.remember()
	_building.add_object(copy)
	var basis := BuiltObject.make_basis(_edit.yaw, 0.0)
	for direction: Vector3 in [basis.x, -basis.x, basis.z, -basis.z]:
		var edit := _edit.duplicate()
		var gap := (_selected.size.x if absf(direction.dot(basis.x)) > 0.5 else _selected.size.z) + 0.5
		edit.xz += Vector2(direction.x, direction.z) * gap
		if _apply_edit(copy, edit):
			_building.save()
			_select(copy)
			return
	_undo_and_reselect()
	_flash("Hier ist kein Platz für eine Kopie")


func _remove_selected() -> void:
	if not is_instance_valid(_selected):
		return
	_building.remember()
	var object := _selected
	_deselect()
	_building.remove_object(object)
	_building.save()


func _reset_selected() -> void:
	if is_instance_valid(_selected):
		_building.remember()
		_selected.go_home()
		_building.save()


func _undo() -> void:
	if not _building.can_undo():
		return
	_cancel_drag()
	_undo_and_reselect()


## Undo builds all objects anew; selects the new object at the place of the selected one.
func _undo_and_reselect() -> void:
	var before := _building.get_objects()
	var index := before.find(_selected) if is_instance_valid(_selected) else -1
	var part := _selected.part if index >= 0 else ""
	_building.undo()
	_selected = null
	_edit_problem = ""
	if _state == State.SELECTED:
		_set_state(State.IDLE)
	var after := _building.get_objects()
	if _building.shared:
		for object in after:
			object.set_look(BuiltObject.Look.NORMAL)
			object.held = false
			if object.part == part and part:
				_select(object)
		return
	# Objects keep their order, unless the step added or removed one.
	if index >= 0 and after.size() == before.size():
		_select(after[index])


func _reset_all() -> void:
	_panel.hide()
	_building.remember()
	_building.reset_all()
	_building.save()


func _clear_all() -> void:
	_panel.hide()
	_deselect()
	_building.remember()
	_building.clear_all()
	_building.save()
	_flash("%s abgerissen – „Rückgängig“ holt es zurück" % ("Deine Teile" if _building.shared else "Alles"), false)


# --- Bauwerke ---

## The list of this level's Bauwerke with what can be done with them.
func _show_panel() -> void:
	_deselect()
	_clear_panel()
	if _building.shared:
		_fill_shared_panel()
		_panel.show()
		return
	var flow := HFlowContainer.new()
	flow.custom_minimum_size.x = minf(720.0, _root.size.x - margin * 4.0)
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 10)
	for entry in _building.list_bauwerke():
		var button := _make_button("%s (%d)" % [entry.name, entry.count], _switch_to.bind(entry.id))
		_mark(button, entry.id == _building.bauwerk_id)
		flow.add_child(button)
	_panel_box.add_child(flow)
	var row := _make_row(_panel_box)
	row.add_child(_make_button("Neu", _add_bauwerk.bind(false)))
	if _building.has_example():
		row.add_child(_make_button(Building.EXAMPLE_NAME, _add_example))
	row.add_child(_make_button("Kopieren", _add_bauwerk.bind(true)))
	row.add_child(_make_button("Umbenennen", _ask_name))
	row.add_child(_make_button("Löschen", _ask_first.bind(
			"„%s“ löschen? Das kann man nicht rückgängig machen." % _building.bauwerk_name,
			"Ja, löschen", _delete_bauwerk)))
	row = _make_row(_panel_box)
	row.add_child(_make_button("Alles zurückstellen", _reset_all))
	row.add_child(_make_button("Alles abreißen", _ask_first.bind(
			"Wirklich alles abreißen?", "Ja, abreißen", _clear_all)))
	_panel.show()


## Playing together there is only one Bauwerk; copies of the player's own ones can be added.
func _fill_shared_panel() -> void:
	var text := _make_label("Ihr baut alle an demselben Bauwerk. Wenn ihr aufhört, bleibt es in deiner Liste, "
			+ "und deine eigenen Bauwerke sind wieder da.\nEines von deinen dazustellen (bewegliche Teile stehen dann fest):")
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = minf(720.0, _root.size.x - margin * 4.0)
	_panel_box.add_child(text)
	var flow := HFlowContainer.new()
	flow.custom_minimum_size.x = text.custom_minimum_size.x
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 10)
	for entry in _building.list_own():
		flow.add_child(_make_button("%s (%d)" % [entry.name, entry.count], _add_own.bind(entry.id, entry.name)))
	if _building.has_example():
		flow.add_child(_make_button(Building.EXAMPLE_NAME, _add_own.bind("", Building.EXAMPLE_NAME)))
	_panel_box.add_child(flow)
	var row := _make_row(_panel_box)
	row.add_child(_make_button("Meine Teile abreißen", _ask_first.bind(
			"Alle Teile abreißen, die du dazugestellt hast?", "Ja, abreißen", _clear_all)))


func _add_own(id: String, own_name: String) -> void:
	var problem := _building.add_own(id)
	_flash(problem if problem else "„%s“ steht jetzt für alle da" % own_name, problem != "")
	if problem.is_empty():
		_panel.hide()


func _clear_panel() -> void:
	for child in _panel_box.get_children():
		_panel_box.remove_child(child)
		child.queue_free()
	# Shrinks again to what it holds.
	_panel.reset_size()


func _ask_first(question: String, yes_text: String, action: Callable) -> void:
	_clear_panel()
	_panel_box.add_child(_make_label(question))
	var row := _make_row(_panel_box)
	var yes := _make_button(yes_text, action)
	yes.add_theme_stylebox_override("normal", _make_box(Color(0.6, 0.18, 0.15)))
	row.add_child(yes)
	row.add_child(_make_button("Nein", _show_panel))


func _switch_to(id: String) -> void:
	_cancel_drag()
	_deselect()
	_building.switch_to(id)
	_flash("„%s“ ist jetzt in der Welt" % _building.bauwerk_name, false)
	_show_panel()


func _add_bauwerk(copy: bool) -> void:
	_cancel_drag()
	_deselect()
	if _building.add_bauwerk(copy):
		_flash("„%s“ ist jetzt in der Welt" % _building.bauwerk_name, false)
		_show_panel()
	else:
		_flash("Höchstens %d Bauwerke hier" % Building.MAX_BAUWERKE)


func _add_example() -> void:
	_cancel_drag()
	_deselect()
	if _building.add_example():
		_flash("Das Beispiel ist jetzt in der Welt: ändere es, wie du willst", false)
		_show_panel()
	else:
		_flash("Höchstens %d Bauwerke hier" % Building.MAX_BAUWERKE)


func _delete_bauwerk() -> void:
	var old_name := _building.bauwerk_name
	_building.delete_current()
	_flash("„%s“ gelöscht" % old_name, false)
	_show_panel()


## Phones write better in a field of the web page than in one of Godot.
func _ask_name() -> void:
	var page := BuildInfo.get_page()
	if page:
		_text_callback = JavaScriptBridge.create_callback(func(args: Array) -> void:
			if args[1]:
				_building.rename(str(args[0]))
			_show_panel())
		page.askText("Name des Bauwerks", "", _building.bauwerk_name, _text_callback,
				"Fertig", Building.MAX_NAME_LENGTH)
		return
	_clear_panel()
	_panel_box.add_child(_make_label("Name des Bauwerks"))
	var row := _make_row(_panel_box)
	var field := LineEdit.new()
	field.text = _building.bauwerk_name
	field.max_length = Building.MAX_NAME_LENGTH
	field.custom_minimum_size = Vector2(320.0, button_height)
	var done := func(_text := "") -> void:
		_building.rename(field.text)
		_show_panel()
	field.text_submitted.connect(done)
	row.add_child(field)
	row.add_child(_make_button("Fertig", done))
	row.add_child(_make_button("Abbrechen", _show_panel))
	field.grab_focus.call_deferred()
	field.select_all.call_deferred()


## Keys then belong to the name field.
func _is_typing() -> bool:
	return get_viewport().gui_get_focus_owner() is LineEdit


func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	return label


func _set_state(state: State) -> void:
	_state = state
	_color_row.hide()
	_panel.hide()
	_update_buttons()


func _update_buttons() -> void:
	_shape_row.visible = _state != State.SELECTED
	_object_box.visible = _state == State.SELECTED
	if _state == State.SELECTED and is_instance_valid(_selected):
		for i in _stuff_buttons.size():
			_mark(_stuff_buttons[i], _selected.stuff == i)
		_mark(_fixed_button, _selected.fixed)
		_fixed_button.visible = not _building.shared
		_turbo_button.visible = _selected.can_have_turbo()
		_turbo_button.text = "Turbo: +%d" % _selected.turbo if _selected.turbo else "Turbo: Aus"
		_mark(_turbo_button, _selected.has_turbo())
		_stand_button.visible = _selected.shape == BuiltObject.Shape.CYLINDER
		_stand_button.text = "Hinlegen" if _is_upright() else "Aufstellen"


var _flash_tween: Tween
var _flash_text := ""
var _flash_bad := true


## A message for a moment: why something did not work, or, not bad, what happened.
func _flash(text: String, bad := true) -> void:
	_flash_text = text
	_flash_bad = bad
	if _flash_tween:
		_flash_tween.kill()
	_flash_tween = create_tween()
	_flash_tween.tween_interval(2.5)
	_flash_tween.tween_callback(func() -> void: _flash_text = "")


func _update_labels() -> void:
	var count := _building.get_objects().size()
	_count.text = "%d / %d Teile" % [count, _building.max_objects]
	_undo_button.disabled = not _building.can_undo()
	_name_button.text = _building.bauwerk_name
	var text := _flash_text
	var bad := (text != "" and _flash_bad) or (text == "" and _edit_problem != "")
	if text == "":
		text = _edit_problem
	if text == "":
		match _state:
			State.IDLE:
				text = "Wähle unten eine Form – oder tippe ein Teil an, um es zu ändern"
				if _building.shared:
					text = "Ihr baut zusammen: Wähle unten eine Form"
			State.SELECTED:
				text = "Ziehe das Teil oder die gelben Punkte"
	_message.text = text
	_message.add_theme_color_override("font_color", BAD_COLOR if bad else Color.WHITE)
	if _state == State.SELECTED and is_instance_valid(_selected):
		_reset_one_button.visible = not _selected.fixed and _selected.is_moved()


func _over_ui(at: Vector2) -> bool:
	if _panel.visible and _panel.get_global_rect().has_point(at):
		return true
	for node in _root.find_children("*", "Button", true, false):
		var button := node as Button
		if button.is_visible_in_tree() and button.get_global_rect().has_point(at):
			return true
	return false


# --- Drawing the handles ---

func _draw_overlay() -> void:
	if _state != State.SELECTED or not is_instance_valid(_selected):
		return
	var ring := PackedVector2Array()
	for i in 49:
		var point := _ring_point(TAU * i / 48.0)
		if _camera.is_position_behind(point):
			ring.clear()
			break
		ring.append(_camera.unproject_position(point))
	if ring.size() > 1:
		_overlay.draw_polyline(ring, RING_COLOR, 2.0, true)
	var center := _camera.unproject_position(_selected.global_position)
	for handle in _handles():
		if _camera.is_position_behind(handle.at):
			continue
		var at := _camera.unproject_position(handle.at)
		var active_handle: bool = _drag == Drag.HANDLE and handle.kind == _drag_handle.kind \
				and handle.get("axis", -1) == _drag_handle.get("axis", -1) \
				and handle.get("sign", 0.0) == _drag_handle.get("sign", 0.0)
		var fill := Color.WHITE if active_handle else HANDLE_COLOR
		match handle.kind as Handle:
			Handle.SIZE:
				_overlay.draw_line(center, at, Color(1, 1, 1, 0.35), 1.5, true)
				_overlay.draw_circle(at, HANDLE_RADIUS, fill)
				_overlay.draw_circle(at, HANDLE_RADIUS, Color(0, 0, 0, 0.7), false, 2.0, true)
				var away := (at - center).normalized() * 8.0
				_draw_arrow(at + away, away, Color.BLACK)
				_draw_arrow(at - away, -away, Color.BLACK)
			Handle.LIFT:
				_overlay.draw_circle(at, HANDLE_RADIUS, fill)
				_overlay.draw_circle(at, HANDLE_RADIUS, Color(0, 0, 0, 0.7), false, 2.0, true)
				_draw_arrow(at + Vector2(0, -7), Vector2(0, -8), Color.BLACK)
				_draw_arrow(at + Vector2(0, 7), Vector2(0, 8), Color.BLACK)
				_overlay.draw_line(at, _camera.unproject_position(Vector3(handle.at.x, _ring_height(),
						handle.at.z)), Color(1, 1, 1, 0.35), 1.5, true)
			Handle.TURN:
				_overlay.draw_circle(at, HANDLE_RADIUS, fill)
				_overlay.draw_circle(at, HANDLE_RADIUS, Color(0, 0, 0, 0.7), false, 2.0, true)
				_overlay.draw_arc(at, 8.0, -PI * 0.9, PI * 0.5, 12, Color.BLACK, 2.5, true)
				_draw_arrow(at + Vector2(0.0, 8.0), Vector2(-1.0, 0.0), Color.BLACK)


func _draw_arrow(tip: Vector2, direction: Vector2, color: Color) -> void:
	var d := direction.normalized() * 6.0
	var side := Vector2(-d.y, d.x)
	_overlay.draw_colored_polygon(PackedVector2Array([tip + d, tip - side * 0.8, tip + side * 0.8]), color)


# --- Building the buttons ---

func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _make_theme()
	add_child(_root)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_root.add_child(_overlay)

	var top := HBoxContainer.new()
	_top = top
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = margin
	top.offset_right = -margin
	top.offset_top = margin
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 10)
	_root.add_child(top)
	_undo_button = _make_button("Rückgängig", _undo)
	top.add_child(_undo_button)
	_name_button = _make_button(Building.FIRST_NAME, func() -> void:
		if _panel.visible:
			_panel.hide()
		else:
			_show_panel())
	_name_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_button.icon = _make_icon(Icon.MENU)
	_name_button.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_name_button.custom_minimum_size.x = 220.0
	top.add_child(_name_button)
	_gravity_button = _make_button("Schwerkraft", _toggle_gravity)
	top.add_child(_gravity_button)
	_message = Label.new()
	_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_constant_override("outline_size", 6)
	_message.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	top.add_child(_message)
	_top_spacer = Control.new()
	_top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_spacer.hide()
	top.add_child(_top_spacer)
	_message_line = HBoxContainer.new()
	_message_line.add_theme_constant_override("separation", 10)
	_message_line.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_message_line.offset_left = margin
	_message_line.offset_right = -margin
	_message_line.offset_top = margin + button_height + 6.0
	_message_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_message_line)
	_count = Label.new()
	_count.add_theme_constant_override("outline_size", 6)
	_count.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	top.add_child(_count)
	var go := _make_button("Losfahren", leave)
	go.add_theme_stylebox_override("normal", _make_box(Color(0.12, 0.5, 0.25)))
	go.add_theme_stylebox_override("hover", _make_box(Color(0.16, 0.58, 0.3)))
	top.add_child(go)

	var under_top := VBoxContainer.new()
	under_top.set_anchors_preset(Control.PRESET_TOP_LEFT)
	under_top.position = Vector2(margin, margin + button_height + 10.0)
	under_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(under_top)
	_panel = PanelContainer.new()
	var back := _make_box(Color(0.08, 0.1, 0.13, 0.92))
	back.set_content_margin_all(12.0)
	_panel.add_theme_stylebox_override("panel", back)
	_panel.hide()
	under_top.add_child(_panel)
	_panel_box = VBoxContainer.new()
	_panel_box.add_theme_constant_override("separation", 10)
	_panel.add_child(_panel_box)

	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = margin
	bottom.offset_right = -margin
	bottom.offset_bottom = -margin
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom.add_theme_constant_override("separation", 10)
	_root.add_child(bottom)

	_shape_row = _make_flow(bottom)
	for i in BuiltObject.SHAPE_NAMES.size():
		var button := _make_button("", _choose_shape.bind(i))
		button.custom_minimum_size = Vector2(118.0, button_height * 1.7)
		var picture := ShapePicture.new()
		picture.shape = i
		picture.set_anchors_preset(Control.PRESET_FULL_RECT)
		picture.offset_bottom = -font_size * 1.4
		picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(picture)
		var label := Label.new()
		label.text = BuiltObject.SHAPE_NAMES[i]
		label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.offset_top = -font_size * 1.6
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(label)
		_shape_row.add_child(button)

	_object_box = VBoxContainer.new()
	_object_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_object_box.add_theme_constant_override("separation", 10)
	bottom.add_child(_object_box)
	_color_row = _make_flow(_object_box)
	for i in BuiltObject.COLORS.size():
		var swatch := _make_button("", _set_color.bind(i))
		swatch.custom_minimum_size = Vector2(button_height, button_height)
		swatch.add_theme_stylebox_override("normal", _make_box(BuiltObject.COLORS[i]))
		swatch.add_theme_stylebox_override("hover", _make_box(BuiltObject.COLORS[i].lightened(0.2)))
		swatch.add_theme_stylebox_override("pressed", _make_box(BuiltObject.COLORS[i].darkened(0.2)))
		_color_row.add_child(swatch)
	var properties := _make_flow(_object_box)
	# The materials together, as one choice, apart from the rest.
	var materials := _make_group(properties)
	for i in BuiltObject.STUFF_NAMES.size():
		var button := _make_button(BuiltObject.STUFF_NAMES[i], _set_stuff.bind(i))
		_stuff_buttons.append(button)
		materials.add_child(button)
	properties.add_child(_make_gap())
	properties.add_child(_make_button("Farbe", func() -> void: _color_row.visible = not _color_row.visible))
	_fixed_button = _make_button("Fest", _toggle_fixed)
	properties.add_child(_fixed_button)
	_turbo_button = _make_button("Turbo: Aus", _next_turbo)
	# So that nothing moves when it changes.
	_turbo_button.custom_minimum_size.x = font_size * 6.5
	properties.add_child(_turbo_button)
	var actions := _make_flow(_object_box)
	var tilting := _make_group(actions)
	var tilt_back := _make_button("Kippen", _tilt.bind(-TILT_STEP))
	tilt_back.icon = _make_icon(Icon.TURN_LEFT)
	tilting.add_child(tilt_back)
	var tilt_forward := _make_button("Kippen", _tilt.bind(TILT_STEP))
	tilt_forward.icon = _make_icon(Icon.TURN_RIGHT)
	tilt_forward.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tilting.add_child(tilt_forward)
	actions.add_child(_make_gap())
	_stand_button = _make_button("Aufstellen", _stand_up)
	actions.add_child(_stand_button)
	actions.add_child(_make_button("Kopieren", _copy_selected))
	_reset_one_button = _make_button("Zurückstellen", _reset_selected)
	actions.add_child(_reset_one_button)
	actions.add_child(_make_button("Entfernen", _remove_selected))
	actions.add_child(_make_button("Fertig", _deselect))


func _make_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	return row


## Buttons that belong together: close to each other on a darker background.
## A centred row of the bars at the bottom, which goes on in a second line where it does not fit.
func _make_flow(parent: Control) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 10)
	parent.add_child(row)
	return row


## Narrow screens (a phone held upright): the message gets a line of its own, the name button
## gets narrower, and the shape buttons share the width.
func _fit_width() -> void:
	var width := _root.size.x
	var narrow := width < NARROW_WIDTH
	var holder: Control = _message_line if narrow else _top
	if _message.get_parent() != holder:
		for label: Label in [_message, _count]:
			label.get_parent().remove_child(label)
			holder.add_child(label)
		if not narrow:
			_top.move_child(_message, _top_spacer.get_index())
			_top.move_child(_count, _top_spacer.get_index() + 1)
	_top_spacer.visible = narrow
	_name_button.custom_minimum_size.x = 190.0 if narrow else 220.0
	var count := _shape_row.get_child_count()
	var each := (width - margin * 2.0 - 8.0 * (count - 1)) / count
	for button: Control in _shape_row.get_children():
		button.custom_minimum_size.x = clampf(floorf(each), 84.0, 118.0)


func _make_group(row: Container) -> HBoxContainer:
	var panel := PanelContainer.new()
	var back := _make_box(Color(0.03, 0.04, 0.06, 0.8))
	back.set_content_margin_all(GROUP_MARGIN)
	back.set_corner_radius_all(11)
	panel.add_theme_stylebox_override("panel", back)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(panel)
	var group := HBoxContainer.new()
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	group.add_theme_constant_override("separation", 3)
	# As high as other buttons together with the background around them.
	group.child_entered_tree.connect(func(child: Node) -> void:
		(child as Control).custom_minimum_size.y = button_height - GROUP_MARGIN * 2.0)
	panel.add_child(group)
	return group


func _make_gap() -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.x = 18.0
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


func _make_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0.0, button_height)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	return button


## Draws an icon about as high as the text, white, with smooth edges (4 x 4 samples per pixel).
func _make_icon(kind: Icon) -> ImageTexture:
	var side := int(font_size * 1.2)
	var image := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	for y in side:
		for x in side:
			var hits := 0
			for sample in 16:
				var p := Vector2(x + (sample % 4 + 0.5) / 4.0, y + (sample / 4 + 0.5) / 4.0) / side
				if kind == Icon.TURN_RIGHT:
					p.x = 1.0 - p.x
				if _icon_covers(kind, p):
					hits += 1
			image.set_pixel(x, y, Color(1, 1, 1, hits / 16.0))
	return ImageTexture.create_from_image(image)


## Whether a point (0..1 across the icon, y down) is part of it. TURN_RIGHT is mirrored.
static func _icon_covers(kind: Icon, p: Vector2) -> bool:
	if kind == Icon.MENU:
		return Geometry2D.point_is_inside_triangle(p, Vector2(0.2, 0.35), Vector2(0.8, 0.35), Vector2(0.5, 0.7))
	# A bow over the top, with the arrow's head at its left end, pointing down.
	var middle := Vector2(0.58, 0.62)
	var radius := 0.3
	var bow := absf(p.distance_to(middle) - radius) < 0.075 and p.y <= middle.y
	var tip := middle + Vector2(-radius, 0.0)
	var head := Geometry2D.point_is_inside_triangle(p, tip + Vector2(-0.19, -0.02), tip + Vector2(0.19, -0.02),
			tip + Vector2(0.0, 0.26))
	return bow or head


## A chosen button is shown blue.
func _mark(button: Button, on: bool) -> void:
	if on:
		button.add_theme_stylebox_override("normal", _make_box(Color(0.16, 0.36, 0.6)))
	else:
		button.remove_theme_stylebox_override("normal")


func _make_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = font_size
	theme.set_stylebox("normal", "Button", _make_box(Color(0.12, 0.15, 0.2, 0.85)))
	theme.set_stylebox("hover", "Button", _make_box(Color(0.22, 0.27, 0.34, 0.9)))
	theme.set_stylebox("pressed", "Button", _make_box(Color(0.42, 0.48, 0.56)))
	theme.set_stylebox("disabled", "Button", _make_box(Color(0.12, 0.15, 0.2, 0.45)))
	return theme


func _make_box(color: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(8)
	box.content_margin_left = 14.0
	box.content_margin_right = 14.0
	return box


## A small picture of a shape for its button.
class ShapePicture extends Control:
	var shape := 0

	func _draw() -> void:
		var c := size / 2.0
		var r := minf(size.x, size.y) * 0.36
		var light := Color(0.95, 0.75, 0.35)
		var mid := light.darkened(0.25)
		var dark := light.darkened(0.45)
		var depth := Vector2(r * 0.55, -r * 0.4)
		match shape:
			BuiltObject.Shape.BOX:
				var a := c + Vector2(-r * 0.8, -r * 0.4)
				var front := PackedVector2Array([a, a + Vector2(r * 1.3, 0), a + Vector2(r * 1.3, r * 1.1), a + Vector2(0, r * 1.1)])
				draw_colored_polygon(PackedVector2Array([front[0], front[0] + depth, front[1] + depth, front[1]]), light)
				draw_colored_polygon(PackedVector2Array([front[1], front[1] + depth, front[2] + depth, front[2]]), dark)
				draw_colored_polygon(front, mid)
			BuiltObject.Shape.WEDGE:
				var a := c + Vector2(-r * 1.1, r * 0.6)
				var b := a + Vector2(r * 1.8, 0)
				var t := b + Vector2(0, -r * 1.1)
				draw_colored_polygon(PackedVector2Array([a, a + depth, t + depth, t]), light)
				draw_colored_polygon(PackedVector2Array([b, b + depth, t + depth, t]), dark)
				draw_colored_polygon(PackedVector2Array([a, b, t]), mid)
			BuiltObject.Shape.RAMP:
				# Its side: the curved slope from the front up to the lip, the back straight down.
				var a := c + Vector2(-r * 1.1, r * 0.6)
				var b := a + Vector2(r * 1.8, 0)
				var side := PackedVector2Array([b])
				var lip_angle := deg_to_rad(40.0)
				for i in 9:
					var angle := lip_angle * i / 8.0
					side.append(a + Vector2(sin(angle), cos(angle) - 1.0) * r * 1.5)
				var last := side[-1]
				side.append(Vector2(b.x, last.y - (b.x - last.x) * tan(lip_angle)))
				for i in range(1, side.size() - 1):
					var top := PackedVector2Array([side[i], side[i] + depth, side[i + 1] + depth, side[i + 1]])
					draw_colored_polygon(top, light)
				draw_colored_polygon(PackedVector2Array([b, b + depth, side[-1] + depth, side[-1]]), dark)
				draw_colored_polygon(side, mid)
			BuiltObject.Shape.SPHERE:
				draw_circle(c, r, mid, true, -1.0, true)
				draw_circle(c + Vector2(-r * 0.3, -r * 0.3), r * 0.35, light, true, -1.0, true)
			BuiltObject.Shape.CYLINDER:
				var h := r * 0.55
				var a := c + Vector2(-r * 0.9, 0)
				var b := c + Vector2(r * 0.6, 0)
				# The far end: its left half shows as the round back of the body.
				draw_set_transform(a, 0.0, Vector2(0.45, 1.0))
				draw_circle(Vector2.ZERO, h, mid, true, -1.0, true)
				draw_set_transform(Vector2.ZERO)
				draw_colored_polygon(PackedVector2Array([a + Vector2(0, -h), b + Vector2(0, -h), b + Vector2(0, h), a + Vector2(0, h)]), mid)
				draw_set_transform(b, 0.0, Vector2(0.45, 1.0))
				draw_circle(Vector2.ZERO, h, light, true, -1.0, true)
				draw_set_transform(Vector2.ZERO)
			BuiltObject.Shape.HILL:
				# A low slice of a circle, seen from the side, with depth.
				var half_width := r * 1.05
				var height := r * 0.6
				var radius := (half_width * half_width + height * height) / (2.0 * height)
				var reach := asin(half_width / radius)
				var base := c + Vector2(-r * 0.2, r * 0.4)
				var points := PackedVector2Array()
				for i in 17:
					var angle := lerpf(-reach, reach, i / 16.0)
					# Up is negative on the screen.
					points.append(base + Vector2(sin(angle), -cos(angle)) * radius + Vector2(0.0, radius - height))
				var back := PackedVector2Array()
				for p in points:
					back.append(p + depth)
				draw_colored_polygon(back, dark)
				for i in points.size() - 1:
					draw_colored_polygon(PackedVector2Array([points[i], points[i + 1], back[i + 1], back[i]]), dark)
				draw_colored_polygon(points, mid)
