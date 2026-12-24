@tool
extends EditorExportPlugin
## In builds with the feature tag "lite" (the web export), replaces the terrain
## textures by ones that download faster. The project's own files stay as they are.
##
## Each texture is scaled down if it is larger than MAX_SIZE, gets new mipmaps
## and is stored as Basis Universal, which every browser turns into a format its
## GPU can use. So one copy serves desktops and phones, instead of one per GPU
## family.
## Terrain3D needs all its textures in the same size and format; scaling all of
## them alike keeps it so.

## Folders whose textures are replaced.
const FOLDERS: PackedStringArray = ["res://world/textures/", "res://world/tunnel/textures/",
		"res://world/savanna/textures/"]
## Largest width and height of a replaced texture.
const MAX_SIZE := 512
## Basis Universal: small to download and stays compressed on the GPU. Lossy
## WebP was as small but takes four times the video memory.
const MODE := PortableCompressedTexture2D.COMPRESSION_MODE_BASIS_UNIVERSAL

var _active := false


func _get_name() -> String:
	return "LiteTextures"


func _begin_customize_resources(_platform: EditorExportPlatform, features: PackedStringArray) -> bool:
	_active = features.has("lite")
	return _active


func _get_customization_configuration_hash() -> int:
	# Change this when the result changes, or Godot exports cached textures.
	return hash([FOLDERS, MAX_SIZE, MODE, 2])


func _customize_resource(resource: Resource, path: String) -> Resource:
	if not _active or path.is_empty() or not resource is CompressedTexture2D:
		return null
	if not Array(FOLDERS).any(func(folder: String) -> bool: return path.begins_with(folder)):
		return null
	var image := (resource as CompressedTexture2D).get_image()
	if image == null:
		return null
	if image.is_compressed():
		image.decompress()
	image.clear_mipmaps()
	var scale := float(MAX_SIZE) / maxi(image.get_width(), image.get_height())
	if scale < 1.0:
		image.resize(roundi(image.get_width() * scale), roundi(image.get_height() * scale),
				Image.INTERPOLATE_LANCZOS)
	image.generate_mipmaps()
	var texture := PortableCompressedTexture2D.new()
	texture.create_from_image(image, MODE)
	return texture
