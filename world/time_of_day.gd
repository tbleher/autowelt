class_name TimeOfDay
extends Node
## Sets the light of the running level for a time of day: the sun's height and colour,
## the sky, the ambient light, and at night moonlight and stars. Each level's own sun and
## sky count as noon, so a level is set up in the editor as it looks at midday.
## The time is the player's choice in the menu, kept between visits.

signal changed

## The times that can be chosen in the menu: name shown, hour.
const CHOICES: Array[Array] = [["Morgen", 7.5], ["Mittag", 13.0], ["Abend", 19.0], ["Nacht", 23.0]]
const NOON := 13.0
## Unshaded particles would glow at night; their shared materials are dimmed instead.
const UNSHADED_PARTICLES: Array[String] = [
	"res://car/dust_particles.tscn",
	"res://car/splash_particles.tscn",
	"res://car/marks/landing_burst.tscn",
]

## The look at each hour; in between it is blended. Colours are sRGB, as in the Inspector.
## sun: height of the light in degrees, below 0 the moon shines instead.
## light: colour of sun or moon, times the level's own; energy: times the level's own.
## top, horizon: sky; ground: the sky below the horizon; ambient: light from the sky.
## stars: how much of the stars shows. bright: how bright things that light themselves are.
const KEYS: Array[Dictionary] = [
	{"hour": 0.0, "sun": -30.0, "light": Color(0.55, 0.66, 1.0), "energy": 0.3,
		"top": Color(0.012, 0.02, 0.05), "horizon": Color(0.05, 0.07, 0.13),
		"ground": Color(0.02, 0.025, 0.035), "ambient": 2.4, "stars": 1.0, "bright": 0.28},
	{"hour": 5.0, "sun": -12.0, "light": Color(0.55, 0.66, 1.0), "energy": 0.28,
		"top": Color(0.015, 0.025, 0.06), "horizon": Color(0.07, 0.09, 0.16),
		"ground": Color(0.02, 0.025, 0.035), "ambient": 2.4, "stars": 1.0, "bright": 0.28},
	{"hour": 6.0, "sun": -1.0, "light": Color(1.0, 0.55, 0.4), "energy": 0.08,
		"top": Color(0.1, 0.14, 0.32), "horizon": Color(0.85, 0.52, 0.42),
		"ground": Color(0.12, 0.12, 0.15), "ambient": 1.3, "stars": 0.25, "bright": 0.45},
	{"hour": 7.5, "sun": 17.0, "light": Color(1.0, 0.86, 0.68), "energy": 0.8,
		"top": Color(0.3, 0.5, 0.8), "horizon": Color(0.95, 0.85, 0.7),
		"ground": Color(0.28, 0.3, 0.3), "ambient": 1.0, "stars": 0.0, "bright": 0.8},
	{"hour": 9.5, "sun": 30.0, "light": Color(1.0, 0.95, 0.88), "energy": 0.95,
		"top": Color(0.25, 0.45, 0.75), "horizon": Color(0.72, 0.78, 0.84),
		"ground": Color(0.3, 0.35, 0.3), "ambient": 1.0, "stars": 0.0, "bright": 0.95},
	{"hour": NOON, "noon": true},
	{"hour": 16.5, "sun": 30.0, "light": Color(1.0, 0.95, 0.88), "energy": 0.95,
		"top": Color(0.25, 0.45, 0.75), "horizon": Color(0.72, 0.78, 0.84),
		"ground": Color(0.3, 0.35, 0.3), "ambient": 1.0, "stars": 0.0, "bright": 0.95},
	{"hour": 19.0, "sun": 13.0, "light": Color(1.0, 0.66, 0.42), "energy": 0.7,
		"top": Color(0.24, 0.36, 0.64), "horizon": Color(1.0, 0.66, 0.46),
		"ground": Color(0.26, 0.26, 0.27), "ambient": 1.0, "stars": 0.0, "bright": 0.8},
	{"hour": 20.3, "sun": -1.0, "light": Color(1.0, 0.5, 0.36), "energy": 0.08,
		"top": Color(0.09, 0.11, 0.28), "horizon": Color(0.78, 0.42, 0.38),
		"ground": Color(0.1, 0.1, 0.13), "ambient": 1.3, "stars": 0.25, "bright": 0.45},
	{"hour": 21.5, "sun": -15.0, "light": Color(0.55, 0.66, 1.0), "energy": 0.28,
		"top": Color(0.015, 0.025, 0.06), "horizon": Color(0.07, 0.09, 0.16),
		"ground": Color(0.02, 0.025, 0.035), "ambient": 2.4, "stars": 1.0, "bright": 0.28},
	{"hour": 24.0, "sun": -30.0, "light": Color(0.55, 0.66, 1.0), "energy": 0.3,
		"top": Color(0.012, 0.02, 0.05), "horizon": Color(0.05, 0.07, 0.13),
		"ground": Color(0.02, 0.025, 0.035), "ambient": 2.4, "stars": 1.0, "bright": 0.28},
]
## Height of the moon in degrees, opposite the noon sun.
const MOON_HEIGHT := 40.0

## Hour of the day, 0 to 24.
var hour := NOON:
	set(value):
		hour = fposmod(value, 24.0)
		_apply()
		changed.emit()

var _level: Node
var _sun: DirectionalLight3D
var _environment: Environment
var _sky: ProceduralSkyMaterial
## The level's own look, which counts as noon.
var _noon := {}
static var _stars: Texture2D
## How bright it is now compared to noon; vehicle lights switch on when it is dark.
static var brightness := 1.0
var _compatibility := RenderingServer.get_current_rendering_method() == "gl_compatibility"


func _ready() -> void:
	# Tests and tools always drive at noon (Settings gives them the default).
	hour = Settings.read("world", "hour", NOON)


## Sets the time and keeps it for the next visit.
func choose(value: float) -> void:
	hour = value
	Settings.write("world", "hour", hour)


## Name of the chosen time for the menu and error reports, such as "Nacht".
func get_name_shown() -> String:
	for choice in CHOICES:
		if is_equal_approx(choice[1], hour):
			return choice[0]
	return "%d:%02d Uhr" % [int(hour), int(fmod(hour, 1.0) * 60.0)]


## How bright it is compared to noon, for things that light themselves.
func get_brightness() -> float:
	var look := _look_at(hour)
	return 1.0 if look.has("noon") else look.bright


## Takes the level's own sun and sky as noon and gives it the chosen time.
func enter_level(level: Node) -> void:
	_level = level
	_sun = null
	_environment = null
	_sky = null
	for node in level.find_children("*", "DirectionalLight3D", true, false):
		if (node as DirectionalLight3D).shadow_enabled:
			_sun = node
			break
	var environments := level.find_children("*", "WorldEnvironment", true, false)
	if not environments.is_empty() and (environments[0] as WorldEnvironment).environment:
		# Copies: the scene's own resources stay as they are for the next visit.
		var holder := environments[0] as WorldEnvironment
		_environment = holder.environment.duplicate()
		if _environment.sky:
			_environment.sky = _environment.sky.duplicate()
			if _environment.sky.sky_material is ProceduralSkyMaterial:
				_sky = _environment.sky.sky_material.duplicate()
				_environment.sky.sky_material = _sky
		holder.environment = _environment
	_noon.clear()
	if _sun:
		_noon.basis = _sun.global_basis
		_noon.color = _sun.light_color
		_noon.energy = _sun.light_energy
		_noon.sky_mode = _sun.sky_mode
	if _environment:
		_noon.ambient = _environment.ambient_light_energy
		_noon.background = _environment.background_energy_multiplier
	if _sky:
		_noon.top = _sky.sky_top_color
		_noon.horizon = _sky.sky_horizon_color
		_noon.ground_horizon = _sky.ground_horizon_color
		_noon.ground = _sky.ground_bottom_color
		_noon.cover = _sky.sky_cover
		_noon.cover_modulate = _sky.sky_cover_modulate
	_apply()


func _apply() -> void:
	var look := _look_at(hour)
	var noon: bool = look.has("noon")
	if is_instance_valid(_sun) and _noon.has("basis"):
		var basis: Basis = _noon.basis
		if noon:
			_sun.global_basis = basis
			_sun.light_color = _noon.color
			_sun.light_energy = _noon.energy
			_sun.sky_mode = _noon.sky_mode
		else:
			_sun.global_basis = _sun_basis(basis, look.sun)
			_sun.light_color = (_noon.color as Color) * (look.light as Color)
			_sun.light_energy = _noon.energy * look.energy
			# The browser's renderer draws a low sun's disc in the sky as a dark brown blob.
			_sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY if _compatibility else _noon.sky_mode
	if _environment and _noon.has("ambient"):
		var ambient: float = 1.0 if noon else look.ambient
		# The browser's renderer is darker at night; the sun there is dimmed by Level.
		if _compatibility and ambient > 1.0:
			ambient *= 1.3
		_environment.ambient_light_energy = _noon.ambient * ambient
	if _sky and _noon.has("top"):
		if noon:
			_sky.sky_top_color = _noon.top
			_sky.sky_horizon_color = _noon.horizon
			_sky.ground_horizon_color = _noon.ground_horizon
			_sky.ground_bottom_color = _noon.ground
			_sky.sky_cover = _noon.cover
			_sky.sky_cover_modulate = _noon.cover_modulate
		else:
			_sky.sky_top_color = look.top
			_sky.sky_horizon_color = look.horizon
			_sky.ground_horizon_color = look.horizon.lerp(look.ground, 0.3)
			_sky.ground_bottom_color = look.ground
			var stars: float = look.stars
			_sky.sky_cover = _get_stars() if stars > 0.0 else _noon.cover
			_sky.sky_cover_modulate = Color(1, 1, 1, stars) if stars > 0.0 else _noon.cover_modulate
	if is_instance_valid(_level) and is_instance_valid(_sun):
		TerrainShade.update(_level, rad_to_deg(asin(clampf(_sun.global_basis.z.y, -1.0, 1.0))))
	brightness = get_brightness()
	_dim_particles(brightness)
	if is_instance_valid(_level):
		for node in _level.find_children("*", "Node3D", true, false):
			if node is Tunnel:
				(node as Tunnel).set_daylight(get_brightness())


## The look at an hour, blended between the two keys around it. Noon is the level's own;
## between noon and a key beside it, that key's look holds.
func _look_at(at: float) -> Dictionary:
	if absf(at - NOON) < 0.01:
		return KEYS[KEYS.find_custom(func(key: Dictionary) -> bool: return key.has("noon"))]
	for i in KEYS.size() - 1:
		var a: Dictionary = KEYS[i]
		var b: Dictionary = KEYS[i + 1]
		if at < a.hour or at >= b.hour:
			continue
		if a.has("noon"):
			return b
		if b.has("noon"):
			return a
		var t: float = (at - a.hour) / (b.hour - a.hour)
		var look := {}
		for key: String in a:
			var value: Variant = a[key]
			look[key] = lerp(value, b[key], t) if typeof(value) in [TYPE_FLOAT, TYPE_COLOR] else value
		return look
	return KEYS[0]


## The sun at a height in degrees, turned around the sky with the time of day:
## east in the morning, south at noon (north is -Z), west in the evening.
## Below the horizon the moon shines from high in the opposite sky.
func _sun_basis(noon: Basis, height: float) -> Basis:
	# A light shines along its -Z, so its +Z points to the sun.
	var towards := noon.z
	var noon_turn := atan2(towards.x, towards.z)
	var turn := noon_turn - deg_to_rad((hour - NOON) * 15.0)
	var up := deg_to_rad(height)
	if height < 0.0:
		turn = noon_turn + PI
		up = deg_to_rad(MOON_HEIGHT)
	var direction := Vector3(sin(turn) * cos(up), sin(up), cos(turn) * cos(up))
	return Basis.looking_at(-direction, Vector3.UP)


func _dim_particles(brightness: float) -> void:
	for path in UNSHADED_PARTICLES:
		var scene := load(path) as PackedScene
		if not scene:
			continue
		var particles := scene.instantiate()
		var mesh := (particles as GPUParticles3D).draw_pass_1 as PrimitiveMesh if particles is GPUParticles3D else null
		if mesh and mesh.material is StandardMaterial3D:
			(mesh.material as StandardMaterial3D).albedo_color = Color(brightness, brightness, brightness)
		particles.free()


## Stars on a panorama for the sky's cover, drawn once.
static func _get_stars() -> Texture2D:
	if _stars:
		return _stars
	var width := 2048
	var height := 1024
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	var random := RandomNumberGenerator.new()
	random.seed = 7
	for i in 2600:
		# Evenly over the upper half of the sphere: more stars near the horizon in the picture.
		var y := int(acos(random.randf()) / PI * height)
		var x := random.randi() % width
		var light := pow(random.randf(), 3.0)
		var color := Color(0.8 + 0.2 * random.randf(), 0.85, 1.0, 0.35 + 0.65 * light)
		image.set_pixel(x, y, color)
		if light > 0.6:
			for side: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				image.set_pixel(posmod(x + side.x, width), clampi(y + side.y, 0, height - 1),
						Color(color, color.a * 0.35))
	_stars = ImageTexture.create_from_image(image)
	return _stars
