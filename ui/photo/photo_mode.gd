class_name PhotoMode
extends CanvasLayer
## Photographing animals. While driving it looks for an animal that would make a good picture
## and offers the camera (`offer`); the touch controls or a label then show the button. One
## press looks through the camera, already aimed at the animal, a second takes the picture.
## The world goes on meanwhile; only the car brakes. The accelerator leads back to driving.

signal entered
signal left
## A picture was taken: the kind of animal and the picture.
signal taken(kind: String, picture: Image)

enum Offer { NONE, QUIET, LOUD }

const ACTION := &"photo"
const LOOK_TIME := 0.2
## So long an animal must be there before the offer appears, and be gone before it leaves.
const APPEAR_TIME := 0.4
const LEAVE_TIME := 1.0
## An offer that was seen for this long without being used counts as ignored; after so many
## the button no longer calls attention to itself.
const SEEN_TIME := 2.0
const PATIENCE := 5
## An animal can be photographed from this many times its own size away, within these limits.
const RANGE_PER_SIZE := 9.0
const RANGE := Vector2(18.0, 42.0)
## Share of the picture's width or height that an animal must fill.
## Nearer than this share of its own length, or this many metres, an animal fills the picture
## with skin: the T. rex biting the car once gave a photo of the inside of its mouth.
const TOO_NEAR_SHARE := 0.3
const TOO_NEAR := 1.0
const LEAST_SHARE := 0.2
## What it fills when the camera is raised.
const FIRST_SHARE := 0.5
const FOV := Vector2(8.0, 65.0)
## Ground and trees hide animals.
const HIDING := 1 | 2
## Mobile browsers also send mouse events for a finger; see BuildMode.
const MOUSE_AFTER_FINGER_MS := 1000
const GOOD := Color(0.45, 1.0, 0.45)
const GREEN := Color(0.12, 0.5, 0.25)
## Render layer of the player's car while photographing: the viewfinder leaves it out, or its
## roof would hide an animal beside it. Shadow and headlights stay.
const OWN_CAR_LAYER := 1 << 17
const FLASH_TIME := 0.4

## Faster cars get no offer.
@export_range(5, 150, 5, "suffix:km/h") var top_speed := 40.0

## Set by the HUD.
var car: Car
## Set by the HUD: something else is going on, such as a timed run.
var blocked := false
## Whether the current level has a page in the album; set by the HUD.
var available := false
## Set by the HUD: whether to explain keys and mouse instead of fingers.
var show_key := true
var offer := Offer.NONE
var active := false

## The animal the offer is about, and later the one in the viewfinder.
var _animal: Animal
var _camera := Camera3D.new()
var _old_camera: Camera3D
var _yaw := 0.0
var _pitch := 0.0
## Field of view of the picture's height, in degrees; the screen may show more.
var _zoom := 30.0
## The camera follows the animal by itself until the player aims.
var _follows := true
var _wait := 0.0
var _seen := 0.0
var _gone := 0.0
var _shown_time := 0.0
var _busy := false
## The car's meshes and the layers they were on.
var _car_layers: Dictionary[GeometryInstance3D, int] = {}
## The accelerator leads back only when it is pressed anew.
var _gas_free := false
var _was_emulating := false
var _finger_ticks := -MOUSE_AFTER_FINGER_MS
var _touches: Dictionary[int, Vector2] = {}
## What the viewfinder says: the animal's name, or what is wrong.
var _verdict := ""
var _good := false
var _frame := Rect2()
## Shakes the message after a press that could not take a picture, 1 to 0.
var _nudge := 0.0
var _flash := 0.0
## How many offers were ignored so far.
var _ignored := 0

var _view := Control.new()
var _flash_rect := ColorRect.new()
var _click := AudioStreamPlayer.new()


func _ready() -> void:
	layer = 2
	_ignored = int(Settings.read("photo", "ignored", 0))
	_add_action()
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.draw.connect(_draw_view)
	_view.hide()
	add_child(_view)
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.hide()
	add_child(_flash_rect)
	_click.stream = preload("shutter.wav")
	_click.volume_db = -6.0
	add_child(_click)


## Key F, or the right stick pressed; the touch controls send the same action.
func _add_action() -> void:
	if InputMap.has_action(ACTION):
		return
	InputMap.add_action(ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F
	InputMap.action_add_event(ACTION, key)
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_RIGHT_STICK
	InputMap.action_add_event(ACTION, pad)


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash = maxf(_flash - delta / FLASH_TIME, 0.0)
		_flash_rect.color = Color(1, 1, 1, _flash)
		_flash_rect.visible = _flash > 0.0
	if active:
		_update_view(delta)
		return
	_wait -= delta
	if _wait <= 0.0:
		_wait = LOOK_TIME
		_look_around(LOOK_TIME)


# --- The offer -----------------------------------------------------------------------------

func _look_around(delta: float) -> void:
	if not available or blocked or not is_instance_valid(car) or car.driver:
		_withdraw()
		return
	var found := _find_animal() if car.get_speed_kmh() < top_speed else null
	if offer == Offer.NONE:
		_seen = _seen + delta if found else 0.0
		if _seen >= APPEAR_TIME:
			_animal = found
			_gone = 0.0
			_shown_time = 0.0
			offer = _get_loudness(found)
		return
	_shown_time += delta
	if found:
		_gone = 0.0
		_animal = found
		offer = _get_loudness(found)
	else:
		_gone += delta
		if _gone >= LEAVE_TIME or not is_instance_valid(_animal):
			if _shown_time > SEEN_TIME + LEAVE_TIME and offer == Offer.LOUD and PhotoAlbum.is_empty():
				_ignored += 1
				Settings.write("photo", "ignored", _ignored)
			_withdraw()


## Someone else plays: the button may call attention to itself again.
func start_afresh() -> void:
	_ignored = 0
	# On the web this also makes the browser store that the photos are gone.
	Settings.write("photo", "ignored", 0)
	_withdraw()


func _withdraw() -> void:
	offer = Offer.NONE
	_seen = 0.0
	_gone = 0.0


## Loud for animals that are missing in the album, unless the player does not want to know.
func _get_loudness(animal: Animal) -> Offer:
	if PhotoAlbum.has(PhotoAlbum.get_kind(animal.spec)):
		return Offer.QUIET
	if _ignored >= PATIENCE and PhotoAlbum.is_empty():
		return Offer.QUIET
	return Offer.LOUD


## The size of the button at a moment: it swells gently while it calls attention to itself.
static func get_pulse(for_offer: Offer, time: float) -> float:
	return 1.0 + 0.045 * (1.0 + sin(time * 4.5)) if for_offer == Offer.LOUD else 1.0


## The nearest animal in view that is not hidden; missing ones first.
func _find_animal() -> Animal:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return null
	var eye := _get_eye()
	var near: Array[Array] = []
	for animal: Animal in get_tree().get_nodes_in_group(Animal.GROUP):
		if animal.spec.display_name.is_empty() or animal.state == Animal.State.THROWN:
			continue
		var middle := get_middle(animal)
		var distance := eye.distance_to(middle)
		if distance > get_range(animal) or is_too_near(eye, animal) or not camera.is_position_in_frustum(middle):
			continue
		if PhotoAlbum.has(PhotoAlbum.get_kind(animal.spec)):
			distance += 100.0
		near.append([distance, animal])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for entry in near.slice(0, 4):
		if is_free(eye, entry[1]):
			return entry[1]
	return null


static func get_range(animal: Animal) -> float:
	var size := animal.get_body().size
	return clampf(maxf(size.x, maxf(size.y, size.z)) * RANGE_PER_SIZE, RANGE.x, RANGE.y)


static func is_too_near(eye: Vector3, animal: Animal) -> bool:
	var size := animal.get_body().size
	return eye.distance_to(animal.get_closest_point(eye)) < maxf(TOO_NEAR, maxf(size.x, size.z) * TOO_NEAR_SHARE)


static func get_middle(animal: Animal) -> Vector3:
	return animal.get_global_transform_interpolated() * animal.get_body().get_center()


## Whether most of the animal can be seen from there: its middle and three of four points around it.
func is_free(eye: Vector3, animal: Animal) -> bool:
	var body := animal.get_body()
	var place := animal.global_transform
	var middle := body.get_center()
	var high := body.position.y + body.size.y * 0.8
	var free := 0
	for point: Vector3 in [middle, Vector3(middle.x, high, body.end.z * 0.8), Vector3(middle.x, middle.y, body.position.z * 0.6),
			Vector3(middle.x, middle.y, body.end.z * 0.45), Vector3(middle.x, high, middle.z)]:
		var query := PhysicsRayQueryParameters3D.create(eye, place * point, HIDING, [car.get_rid()])
		if car.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			free += 1
		elif point == middle:
			return false
	return free >= 4


## Above the roof, as if standing in the car.
func _get_eye() -> Vector3:
	return car.get_global_transform_interpolated().origin + Vector3.UP * car.spec.camera_height * 0.9


# --- The viewfinder ------------------------------------------------------------------------

func enter() -> void:
	if active or offer == Offer.NONE or not is_instance_valid(_animal) or get_tree().paused:
		return
	active = true
	_withdraw()
	_old_camera = get_viewport().get_camera_3d()
	if _old_camera:
		_camera.near = _old_camera.near
		_camera.far = _old_camera.far
		_camera.cull_mask = _old_camera.cull_mask & ~OWN_CAR_LAYER
	_hide_car()
	car.held = true
	_gas_free = not Input.is_action_pressed("accelerate")
	_follows = true
	_nudge = 0.0
	_touches.clear()
	var size := _animal.get_body().size
	var distance := maxf(_get_eye().distance_to(get_middle(_animal)), 1.0)
	var height := maxf(size.y, maxf(size.x, size.z) / 1.6)
	_zoom = clampf(rad_to_deg(2.0 * atan(height / 2.0 / FIRST_SHARE / distance)), FOV.x, FOV.y)
	_aim_at_animal(1.0)
	_camera.make_current()
	_was_emulating = Input.emulate_touch_from_mouse
	# Mouse and fingers then arrive the same way.
	Input.emulate_touch_from_mouse = true
	_view.show()
	_update_view(0.0)
	entered.emit()


func leave() -> void:
	if not active:
		return
	active = false
	car.held = false
	_show_car()
	_view.hide()
	Input.emulate_touch_from_mouse = _was_emulating
	if is_instance_valid(_old_camera):
		_old_camera.make_current()
	left.emit()


func _hide_car() -> void:
	for part: GeometryInstance3D in car.find_children("*", "GeometryInstance3D", true, false):
		_car_layers[part] = part.layers
		part.layers = OWN_CAR_LAYER


func _show_car() -> void:
	for part in _car_layers:
		if is_instance_valid(part):
			part.layers = _car_layers[part]
	_car_layers.clear()


func _update_view(delta: float) -> void:
	if not is_instance_valid(car) or blocked:
		leave()
		return
	var gas := Input.is_action_pressed("accelerate")
	if gas and _gas_free and not _busy:
		leave()
		return
	_gas_free = _gas_free or not gas
	var turn := Input.get_axis("steer_right", "steer_left")
	if turn != 0.0:
		_follows = false
		_yaw += turn * _zoom * delta
	if _follows and is_instance_valid(_animal):
		_aim_at_animal(1.0 - exp(-14.0 * delta))
	_camera.global_position = _get_eye()
	_camera.rotation_degrees = Vector3(_pitch, _yaw, 0.0)
	var screen := _view.get_viewport_rect().size
	var part := get_picture_rect().size.y / screen.y
	_camera.fov = clampf(rad_to_deg(2.0 * atan(tan(deg_to_rad(_zoom / 2.0)) / part)), 1.0, 120.0)
	_judge()
	_nudge = maxf(_nudge - delta * 2.5, 0.0)
	_view.queue_redraw()


func _aim_at_animal(weight: float) -> void:
	var way := get_middle(_animal) - _get_eye()
	_yaw += wrapf(rad_to_deg(atan2(-way.x, -way.z)) - _yaw, -180.0, 180.0) * weight
	_pitch = lerpf(_pitch, rad_to_deg(atan2(way.y, Vector2(way.x, way.z).length())), weight)


## The part of the screen that becomes the picture.
func get_picture_rect() -> Rect2:
	var screen := _view.get_viewport_rect().size
	var ratio := float(PhotoAlbum.SIZE.x) / PhotoAlbum.SIZE.y
	var size := Vector2(minf(screen.x, screen.y * ratio), minf(screen.y, screen.x / ratio))
	return Rect2((screen - size) / 2.0, size)


## Which animal the picture shows, and whether it shows it well.
func _judge() -> void:
	var picture := get_picture_rect()
	var best := INF
	var found: Animal = null
	var too_near := false
	for animal: Animal in get_tree().get_nodes_in_group(Animal.GROUP):
		if animal.spec.display_name.is_empty() or animal.global_position.distance_to(_camera.global_position) > RANGE.y * 1.5:
			continue
		if is_too_near(_camera.global_position, animal):
			var way := get_middle(animal) - _camera.global_position
			too_near = too_near or way.dot(-_camera.global_basis.z) > 0.0
			continue
		var rect := _get_screen_rect(animal)
		if not rect.has_area() or not picture.has_point(rect.get_center()):
			continue
		# The one nearest to the middle, but rather a big one than a small one behind it.
		var score := rect.get_center().distance_to(picture.get_center()) / picture.size.y - _get_share(rect, picture)
		# Stays with the same animal in a group.
		if animal == _animal:
			score -= 0.3
		if score < best:
			best = score
			found = animal
			_frame = rect
	_good = false
	if found == null or too_near:
		_verdict = "Zu nah" if too_near else "Kein Tier im Bild"
		_frame = Rect2()
		return
	_animal = found
	if _get_share(_frame, picture) < LEAST_SHARE:
		_verdict = "Näher ran"
	elif not is_free(_camera.global_position, found):
		_verdict = "Versteckt"
	else:
		_verdict = found.spec.display_name
		_good = true


func _get_share(rect: Rect2, picture: Rect2) -> float:
	var part := rect.intersection(picture).size / picture.size
	return maxf(part.x, part.y)


func _get_screen_rect(animal: Animal) -> Rect2:
	var body := animal.get_body()
	var place := animal.get_global_transform_interpolated()
	var rect := Rect2()
	for i in 8:
		var corner := place * body.get_endpoint(i)
		if _camera.is_position_behind(corner):
			return Rect2()
		var at := _camera.unproject_position(corner)
		rect = Rect2(at, Vector2.ZERO) if i == 0 else rect.expand(at)
	return rect


func is_good() -> bool:
	return active and _good


func shoot() -> void:
	if not active or _busy:
		return
	if not _good:
		_nudge = 1.0
		return
	_busy = true
	var kind := PhotoAlbum.get_kind(_animal.spec)
	# Without the viewfinder's own lines.
	_view.hide()
	var picture: Image
	if DisplayServer.get_name() == "headless":
		# Nothing is ever drawn in tests without a GPU.
		picture = Image.create_empty(PhotoAlbum.SIZE.x, PhotoAlbum.SIZE.y, false, Image.FORMAT_RGB8)
	else:
		await RenderingServer.frame_post_draw
		picture = _take_picture()
	_busy = false
	_click.play()
	_flash = 1.0
	leave()
	taken.emit(kind, picture)


func _take_picture() -> Image:
	var image := get_viewport().get_texture().get_image()
	var scale := Vector2(image.get_size()) / _view.get_viewport_rect().size
	var rect := get_picture_rect()
	image = image.get_region(Rect2i(rect.position * scale, rect.size * scale))
	image.convert(Image.FORMAT_RGB8)
	image.resize(PhotoAlbum.SIZE.x, PhotoAlbum.SIZE.y, Image.INTERPOLATE_LANCZOS)
	return image


# --- Input ---------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not active and event.is_action_pressed(ACTION) and offer != Offer.NONE:
		enter()
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_on_touch(event)
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_change_zoom(0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 0.9)
	elif event.is_action_pressed(ACTION) or event.is_action_pressed("restart_run"):
		shoot()
	elif event.is_action_pressed("menu"):
		leave()
	elif not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventAction):
		return
	# No other key does anything now, such as changing the vehicle or the level.
	get_viewport().set_input_as_handled()


func _on_touch(event: InputEvent) -> void:
	var now := Time.get_ticks_msec()
	if event.device != InputEvent.DEVICE_ID_EMULATION:
		_finger_ticks = now
	elif now - _finger_ticks < MOUSE_AFTER_FINGER_MS:
		return
	if event is InputEventScreenTouch:
		if not event.pressed:
			_touches.erase(event.index)
		elif event.position.distance_to(get_shutter()) < _get_shutter_radius() + 12.0:
			shoot()
		elif get_back_rect().grow(6.0).has_point(event.position):
			leave()
		else:
			_touches[event.index] = event.position
		return
	if not _touches.has(event.index):
		return
	var before := _get_spread()
	_touches[event.index] = event.position
	if _touches.size() > 1:
		if before > 1.0 and _get_spread() > 1.0:
			_change_zoom(before / _get_spread())
		return
	_follows = false
	var degrees := _zoom / get_picture_rect().size.y
	_yaw += event.relative.x * degrees
	_pitch = clampf(_pitch + event.relative.y * degrees, -60.0, 60.0)


## Distance between the first two fingers.
func _get_spread() -> float:
	var places := _touches.values()
	return (places[0] as Vector2).distance_to(places[1]) if places.size() > 1 else 0.0


func _change_zoom(factor: float) -> void:
	_zoom = clampf(_zoom * factor, FOV.x, FOV.y)


# --- Drawing -------------------------------------------------------------------------------

func _get_shutter_radius() -> float:
	return 66.0


## Middle of the shutter button: at the right, or below the picture on an upright phone.
func get_shutter() -> Vector2:
	var screen := _view.get_viewport_rect().size
	if screen.y > screen.x:
		return Vector2(screen.x / 2.0, screen.y - 120.0)
	return Vector2(screen.x - 104.0, screen.y / 2.0)


func get_back_rect() -> Rect2:
	return Rect2(28.0, 28.0, 160.0, 52.0)


func _draw_view() -> void:
	var screen := _view.get_viewport_rect().size
	var picture := get_picture_rect()
	var shade := Color(0, 0, 0, 0.55)
	for bar: Rect2 in [Rect2(0, 0, screen.x, picture.position.y), Rect2(0, picture.end.y, screen.x, screen.y - picture.end.y),
			Rect2(0, picture.position.y, picture.position.x, picture.size.y),
			Rect2(picture.end.x, picture.position.y, screen.x - picture.end.x, picture.size.y)]:
		if bar.has_area():
			_view.draw_rect(bar, shade)
	var color := GOOD if _good else Color(1, 1, 1, 0.9)
	var shake := sin(_nudge * 30.0) * _nudge * 14.0
	var text_at := Vector2(picture.get_center().x + shake, picture.end.y - 70.0)
	if _frame.has_area():
		var frame := _frame.grow(14.0).intersection(picture.grow(-10.0))
		_draw_corners(frame, color)
		text_at = Vector2(clampf(frame.get_center().x, picture.position.x + 130.0, picture.end.x - 130.0) + shake,
				minf(frame.end.y + 30.0, picture.end.y - 24.0))
	_draw_text(_verdict, text_at, 24 if _nudge <= 0.0 else 30, color)
	if not _good and _frame.has_area() and _verdict == "Versteckt":
		_draw_text("Fahr ein Stück weiter", text_at + Vector2(0, 30), 17, Color.WHITE)
	if PhotoAlbum.is_empty():
		_draw_text("Maus ziehen: zielen    Mausrad: zoomen    F: Foto" if show_key else "Ziehen zum Zielen, zwei Finger zum Zoomen",
				Vector2(screen.x / 2.0, screen.y - 18.0), 17, Color.WHITE)
	var back := get_back_rect()
	_view.draw_style_box(_make_box(Color(0, 0, 0, 0.5), 8), back)
	_draw_text("Weiterfahren", Vector2(back.get_center().x, back.get_center().y + 7.0), 18, Color.WHITE)
	var middle := get_shutter()
	var radius := _get_shutter_radius()
	_view.draw_circle(middle, radius, Color(1, 1, 1, 0.25))
	_view.draw_arc(middle, radius, 0.0, TAU, 48, GOOD if _good else Color.WHITE, 4.0, true)
	_view.draw_circle(middle, radius - 13.0, Color(0.95, 0.95, 0.95, 0.95 if _good else 0.45), true, -1.0, true)
	draw_camera(_view, middle, 50.0, Color(0.15, 0.18, 0.22), Color(0.95, 0.95, 0.95))


func _draw_corners(rect: Rect2, color: Color) -> void:
	var arm := minf(32.0, minf(rect.size.x, rect.size.y) * 0.3)
	for x: float in [0.0, 1.0]:
		for y: float in [0.0, 1.0]:
			var corner := rect.position + rect.size * Vector2(x, y)
			_view.draw_polyline([corner + Vector2(arm * (1.0 - 2.0 * x), 0), corner, corner + Vector2(0, arm * (1.0 - 2.0 * y))], color, 5.0, true)


func _draw_text(text: String, middle: Vector2, size: int, color: Color) -> void:
	var font := _view.get_theme_default_font()
	var at := middle - Vector2(300, 0)
	_view.draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 600, size, 8, Color(0, 0, 0, 0.7))
	_view.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, 600, size, color)


static func _make_box(color: Color, corner: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(corner)
	return box


## A little camera, drawn, as the browser's font has no such symbol.
static func draw_camera(on: CanvasItem, middle: Vector2, size: float, color: Color, lens: Color) -> void:
	var body := Rect2(middle + Vector2(-0.5, -0.28) * size, Vector2(1.0, 0.68) * size)
	on.draw_style_box(_make_box(color, roundi(size * 0.12)), Rect2(middle + Vector2(-0.18, -0.4) * size, Vector2(0.36, 0.25) * size))
	on.draw_style_box(_make_box(color, roundi(size * 0.12)), body)
	on.draw_circle(body.get_center(), size * 0.21, lens, true, -1.0, true)
	on.draw_circle(body.get_center(), size * 0.13, color, true, -1.0, true)
