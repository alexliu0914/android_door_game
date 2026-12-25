extends CanvasLayer
## The comparison sheet: one crop of the screen per setting, at the phone's own pixels, all on one
## page so that a single screenshot reports the whole test.

signal closed

const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const COLUMNS := 4
const ROWS := 5
const MARGIN := 12.0
const LABEL_HEIGHT := 60.0
const TOP := 268.0
const BOTTOM := 130.0
## The clear colour of scenes/battle.tscn: where it shows among the soldiers, not even the road
## was drawn.
const SKY := Color(0.55, 0.74, 0.9)
const SKY_TOLERANCE := 0.024
## Summed over red, green and blue; below it two pixels count as the same.
const ALIKE := 0.06

## Per crop, in the order taken: sky coloured pixels, and the share of pixels unlike the first crop.
var holes: PackedInt32Array = []
var unlike: PackedFloat32Array = []
var names: PackedStringArray = []
## Milliseconds a frame.
var times: PackedFloat32Array = []
var pictures: Array[Image] = []

var _heading: PackedStringArray = []


func _init() -> void:
	layer = 50
	visible = false


func start(heading: PackedStringArray) -> void:
	_heading = heading
	holes.clear()
	unlike.clear()
	names.clear()
	times.clear()
	pictures.clear()


## A word at the top of the screen, away from the soldiers, while the pictures are taken.
func show_busy() -> void:
	_clear()
	var label := Kit.label("比對中, 請不要碰螢幕", 44)
	label.position = Vector2(MARGIN * 2.0, 420.0)
	add_child(label)
	visible = true


## `at` is the middle of the crop as a share of the picture.
func add(title: String, frame_ms: float, picture: Image, at: Vector2) -> void:
	var screen := get_viewport().get_visible_rect().size
	var pixel := float(picture.get_width()) / screen.x
	var cell := Vector2i(_cell(screen) * pixel)
	var full := picture.get_size()
	var corner := (Vector2i(at * Vector2(full)) - cell / 2).clamp(Vector2i.ZERO, full - cell)
	var crop := picture.get_region(Rect2i(corner, cell))
	crop.convert(Image.FORMAT_RGBA8)
	names.append(title)
	times.append(frame_ms)
	pictures.append(crop)
	holes.append(sky_pixels(crop))
	unlike.append(share_unlike(crop, pictures[0]))


static func sky_pixels(picture: Image) -> int:
	var found := 0
	for y in picture.get_height():
		for x in picture.get_width():
			var c := picture.get_pixel(x, y)
			var off := maxf(absf(c.r - SKY.r), maxf(absf(c.g - SKY.g), absf(c.b - SKY.b)))
			found += int(off < SKY_TOLERANCE)
	return found


static func share_unlike(picture: Image, first: Image) -> float:
	if picture.get_data() == first.get_data():
		return 0.0
	var found := 0
	for y in picture.get_height():
		for x in picture.get_width():
			var a := picture.get_pixel(x, y)
			var b := first.get_pixel(x, y)
			found += int(absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > ALIKE)
	return float(found) / (picture.get_width() * picture.get_height())


func show_all() -> void:
	_clear()
	var back := ColorRect.new()
	back.color = Color(0.05, 0.06, 0.09)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.theme = Kit.theme()
	add_child(back)
	var heading := Kit.label("\n".join(_heading) + "\n異 = 與第一格不同的像素, 洞 = 露出天空色的像素", 24)
	heading.position = Vector2(MARGIN, 76.0)
	back.add_child(heading)
	var cell := _cell(get_viewport().get_visible_rect().size)
	for i in pictures.size():
		var step := cell + Vector2(MARGIN, MARGIN + LABEL_HEIGHT)
		_add_cell(back, i, Vector2(i % COLUMNS, i / COLUMNS) * step + Vector2(MARGIN, TOP), cell)
	# Only this closes it: a swipe across the screen may be the phone's own screenshot gesture.
	var close := Kit.button("截圖後按這裡關閉")
	close.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	close.offset_left = 240.0
	close.offset_right = -240.0
	close.offset_top = -BOTTOM + 14.0
	close.offset_bottom = -34.0
	close.pressed.connect(_close)
	back.add_child(close)
	visible = true


func _add_cell(back: Control, i: int, at: Vector2, cell: Vector2) -> void:
	var text := "%s\n異 %.1f%% 洞 %d %.1fms" % [names[i], unlike[i] * 100.0, holes[i], times[i]]
	var label := Kit.label(text, 19)
	label.position = at
	label.size = Vector2(cell.x, LABEL_HEIGHT)
	label.clip_text = true
	back.add_child(label)
	var rect := TextureRect.new()
	rect.texture = ImageTexture.create_from_image(pictures[i])
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.position = at + Vector2(0.0, LABEL_HEIGHT)
	rect.size = cell
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_child(rect)


func _close() -> void:
	visible = false
	closed.emit()


func _clear() -> void:
	for child in get_children():
		child.queue_free()


static func _cell(screen: Vector2) -> Vector2:
	var width := (screen.x - MARGIN * (COLUMNS + 1)) / COLUMNS
	var height := (screen.y - TOP - BOTTOM) / ROWS - MARGIN - LABEL_HEIGHT
	return Vector2(floorf(width), floorf(height))
