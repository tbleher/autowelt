class_name PhotoAlbum
## The animals that players have photographed: one picture for each kind, their own.
## Tests and tools (a script running the game) have an album of their own.

## The pages: which kinds live in which level, in the order of the album. A kind is the file
## name of its AnimalSpec. The menu must not load a level just to ask; tools/photo_test.gd
## checks that they match.
const PAGES: Dictionary[String, Array] = {
	"res://world/hills_world.tscn": ["horse", "white_horse", "husky", "shiba_inu", "cow", "bull", "alpaca", "deer",
			"stag", "donkey", "fox", "sheep", "pig", "wolf", "polar_bear", "ibex"],
	"res://world/savanna/savanna.tscn": ["elephant", "giraffe", "zebra", "buffalo", "lion", "crocodile", "t_rex", "apatosaurus",
			"stegosaurus", "brachiosaurus", "ankylosaurus", "parasaurolophus", "triceratops", "velociraptor", "pteranodon"],
}
## Nothing mentions these until one has been photographed.
const SECRET: Array[String] = ["purple_cow", "unicorn", "dragon", "winged_horse"]
const SPECIES := "res://nature/animals/species/%s.tres"
const SIZE := Vector2i(480, 300)
const QUALITY := 0.85

## Where tests and tools keep theirs; tests that run at once need different ones.
static var tools_folder := "user://tieralbum_tools"
static var _pictures: Dictionary[String, ImageTexture] = {}
## Whether there is a photo of each kind that was asked for; asked several times a second.
static var _known: Dictionary[String, bool] = {}


static func get_kind(spec: AnimalSpec) -> String:
	return spec.resource_path.get_file().get_basename()


static func get_spec(kind: String) -> AnimalSpec:
	return load(SPECIES % kind) as AnimalSpec


static func has(kind: String) -> bool:
	if not _known.has(kind):
		# A file without a picture in it counts as missing, so that the animal can be photographed again.
		var file := FileAccess.open(_path(kind), FileAccess.READ)
		_known[kind] = file != null and PictureFile.get_format(file.get_buffer(PictureFile.LEAST_BYTES)) != ""
	return _known[kind]


static func count(kinds: Array) -> int:
	return kinds.filter(has).size()


static func is_empty() -> bool:
	for page: Array in PAGES.values():
		if count(page) > 0:
			return false
	return count(SECRET) == 0


static func save(kind: String, picture: Image) -> Error:
	# Before the old photo is overwritten.
	var data := PictureFile.encode(picture, QUALITY, ["webp", "jpg", "png"])
	if data.is_empty():
		return ERR_CANT_CREATE
	DirAccess.make_dir_recursive_absolute(get_folder())
	var file := FileAccess.open(_path(kind), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	if not file.store_buffer(data):
		return ERR_FILE_CANT_WRITE
	file.close()
	_pictures.erase(kind)
	_known[kind] = true
	return OK


## The player's photo, or null if there is none.
static func get_picture(kind: String) -> ImageTexture:
	if not _pictures.has(kind):
		var data := FileAccess.get_file_as_bytes(_path(kind)) if has(kind) else PackedByteArray()
		var picture := PictureFile.decode(data)
		if picture == null:
			return null
		_pictures[kind] = ImageTexture.create_from_image(picture)
	return _pictures[kind]


## Deletes all photos for good. Returns whether none is left.
static func clear() -> bool:
	if DirAccess.dir_exists_absolute(get_folder()):
		for file in DirAccess.get_files_at(get_folder()):
			if file.get_extension() == "jpg":
				DirAccess.remove_absolute(get_folder().path_join(file))
	forget()
	return is_empty()


## The number of photos on all pages.
static func count_all() -> int:
	var sum := count(SECRET)
	for page: Array in PAGES.values():
		sum += count(page)
	return sum


## Reads everything from the files again.
static func forget() -> void:
	_pictures.clear()
	_known.clear()


static func get_folder() -> String:
	return tools_folder if Settings._is_script_running() else "user://tieralbum"


## The name says .jpg, but newer photos are WebP; the content decides.
static func _path(kind: String) -> String:
	return get_folder().path_join(kind + ".jpg")
