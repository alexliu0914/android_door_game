extends RefCounted
## The three textures of an R5 model at full and at half size, and what they cost in memory.
## The half size reads the imported file's own second mipmap, so on a phone it stays in the
## compressed format the importer chose and compares fairly with the full size.

## A Godot 4 .ctex: "GST2", version, width, height, flags, mipmap limit and three unused words,
## then the image: storage kind, size (two 16 bit), mipmap count, format and the raw data.
const CTEX_MAGIC := 0x32545347
const CTEX_IMAGE_AT := 36
const CTEX_RAW := 0
const BYTES_META := &"r5_bytes"


static func half(texture: Texture2D) -> Texture2D:
	if texture == null:
		return null
	var image := _stored_image(texture)
	if image == null:
		image = texture.get_image()
	if image == null or image.get_width() < 2:
		return texture
	if image.has_mipmaps():
		var from := image.get_mipmap_offset(1)
		var size := Vector2i(image.get_width() / 2, image.get_height() / 2)
		image = Image.create_from_data(
			size.x, size.y, true, image.get_format(), image.get_data().slice(from)
		)
	else:
		image.resize(image.get_width() / 2, image.get_height() / 2, Image.INTERPOLATE_LANCZOS)
		image.generate_mipmaps()
	var out := ImageTexture.create_from_image(image)
	# Asking a phone for the picture back gives an uncompressed copy, so note the size here.
	out.set_meta(BYTES_META, image.get_data_size())
	return out


## The texture as a phone gets it: the ETC2 or ASTC file of the same import, which a desktop driver
## unpacks. The desktop's own format turns helmets greenish at army size, where a block of a small
## mipmap spans several parts; pictures meant to show the phone's look need this one. Only in the
## editor's build: an exported game holds the files of its own platform alone.
static func as_on_phone(texture: Texture2D) -> Texture2D:
	var settings := ConfigFile.new()
	if texture == null or settings.load(texture.resource_path + ".import") != OK:
		return texture
	# The second holds textures imported with compress/high_quality.
	var path: String = settings.get_value("remap", "path.etc2", "")
	path = settings.get_value("remap", "path.astc", path)
	var out := CompressedTexture2D.new()
	if path.is_empty() or out.load(path) != OK:
		return texture
	return out


## Bytes of the texture with its mipmaps, as the graphics driver receives it.
static func bytes(texture: Texture2D) -> int:
	if texture == null:
		return 0
	if texture.has_meta(BYTES_META):
		return texture.get_meta(BYTES_META)
	var image := _stored_image(texture)
	if image == null:
		image = texture.get_image()
	return 0 if image == null else image.get_data_size()


## The imported file's image, compressed and with mipmaps. Asking the texture itself gives an
## uncompressed copy without mipmaps on Android. Null for any other kind of texture.
static func _stored_image(texture: Texture2D) -> Image:
	var compressed := texture as CompressedTexture2D
	if compressed == null:
		return null
	var file := FileAccess.open(compressed.load_path, FileAccess.READ)
	if file == null or file.get_32() != CTEX_MAGIC:
		return null
	file.seek(CTEX_IMAGE_AT)
	if file.get_32() != CTEX_RAW:
		return null
	var width := file.get_16()
	var height := file.get_16()
	var mipmaps := file.get_32()
	var format := file.get_32() as Image.Format
	var data := file.get_buffer(file.get_length() - file.get_position())
	return Image.create_from_data(width, height, mipmaps > 0, format, data)
