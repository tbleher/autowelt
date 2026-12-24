class_name PictureFile
## Turns pictures into the bytes of a file and makes sure that they really are a picture.
## On iPhone and iPad Godot's JPEG encoder stopped working after a while (December 2026): from
## then on it returned nothing, album photos were empty and the server refused error reports.
## The cause is unknown and it never happened on the desktop, neither in Chrome nor in WebKit.

## Smaller than any real picture.
const LEAST_BYTES := 100

## How often each format worked and failed, for "Geräteinfo".
static var _worked: Dictionary[String, int] = {}
static var _failed: Dictionary[String, int] = {}
## Tests put formats here that shall fail.
static var broken_for_test: Array[String] = []


## The file in the first of these formats ("webp", "jpg", "png") that works, or nothing.
static func encode(picture: Image, quality: float, formats: Array[String]) -> PackedByteArray:
	for format in formats:
		var data := PackedByteArray()
		if format in broken_for_test:
			pass
		elif format == "webp":
			data = picture.save_webp_to_buffer(true, quality)
		elif format == "jpg":
			data = picture.save_jpg_to_buffer(quality)
		else:
			data = picture.save_png_to_buffer()
		var again := decode(data)
		if again and again.get_size() == picture.get_size():
			_worked[format] = _worked.get(format, 0) + 1
			return data
		_failed[format] = _failed.get(format, 0) + 1
		push_warning("A picture could not be encoded as %s (%d bytes)" % [format, data.size()])
	return PackedByteArray()


## The picture in a file's bytes, or null.
static func decode(data: PackedByteArray) -> Image:
	var picture := Image.new()
	var error := FAILED
	match get_format(data):
		"webp":
			error = picture.load_webp_from_buffer(data)
		"jpg":
			error = picture.load_jpg_from_buffer(data)
		"png":
			error = picture.load_png_from_buffer(data)
	return picture if error == OK and not picture.is_empty() else null


## What the first bytes say; empty if it is no picture.
static func get_format(data: PackedByteArray) -> String:
	if data.size() >= LEAST_BYTES:
		if data[0] == 0xff and data[1] == 0xd8:
			return "jpg"
		if data[0] == 0x89 and data[1] == 0x50:
			return "png"
		if data[0] == 0x52 and data[1] == 0x49 and data[8] == 0x57:
			return "webp"
	return ""


static func describe() -> String:
	var parts: PackedStringArray = []
	for format: String in ["webp", "jpg", "png"]:
		if _worked.has(format) or _failed.has(format):
			parts.append("%s %d, fehlgeschlagen %d" % [format, _worked.get(format, 0), _failed.get(format, 0)])
	return "; ".join(parts) if parts else "noch keine"
