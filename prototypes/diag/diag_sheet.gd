extends CanvasLayer
## The comparison sheet: one crop of the screen per setting, at the phone's own pixels, all on one
## page so that a single screenshot reports the whole test.

signal closed

const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const COLUMNS := 3
const ROWS := 4
const MARGIN := 12.0
const LABEL_HEIGHT := 40.0
const TOP := 300.0
## The clear colour of scenes/battle.tscn: where it shows among the soldiers, not even the road
## was drawn.
const SKY := Color(0.55, 0.74, 0.9)
const SKY_TOLERANCE := 0.024

## Sky coloured pixels of each crop, in the order taken.
var holes: PackedInt32Array = []
var names: PackedStringArray = []
var pictures: Array[Image] = []

var _heading: PackedStringArray = []


func _init() -> void:
	layer = 50
	visible = false


func start(heading: PackedStringArray) -> void:
	_heading = heading
	holes.clear()
	names.clear()
	pictures.clear()


## `at` is the middle of the crop as a share of the picture.
func add(title: String, picture: Image, at: Vector2) -> void:
	var screen := get_viewport().get_visible_rect().size
	var pixel := float(picture.get_width()) / screen.x
	var cell := Vector2i(_cell(screen) * pixel)
	var full := picture.get_size()
	var corner := (Vector2i(at * Vector2(full)) - cell / 2).clamp(Vector2i.ZERO, full - cell)
	var crop := picture.get_region(Rect2i(corner, cell))
	names.append(title)
	pictures.append(crop)
	holes.append(sky_pixels(crop))


static func sky_pixels(picture: Image) -> int:
	var found := 0
	for y in picture.get_height():
		for x in picture.get_width():
			var c := picture.get_pixel(x, y)
			var off := maxf(absf(c.r - SKY.r), maxf(absf(c.g - SKY.g), absf(c.b - SKY.b)))
			found += int(off < SKY_TOLERANCE)
	return found


func show_all() -> void:
	for child in get_children():
		child.queue_free()
	var back := ColorRect.new()
	back.color = Color(0.05, 0.06, 0.09)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.gui_input.connect(_on_input)
	add_child(back)
	var heading := Kit.label("\n".join(_heading) + "\n截圖後點一下關閉", 26)
	heading.position = Vector2(MARGIN, 90.0)
	back.add_child(heading)
	var cell := _cell(get_viewport().get_visible_rect().size)
	for i in pictures.size():
		var at := (
			Vector2(i % COLUMNS, i / COLUMNS) * (cell + Vector2(MARGIN, MARGIN + LABEL_HEIGHT))
		)
		at += Vector2(MARGIN, TOP)
		var label := Kit.label("%s  洞 %d" % [names[i], holes[i]], 24)
		label.position = at
		back.add_child(label)
		var rect := TextureRect.new()
		rect.texture = ImageTexture.create_from_image(pictures[i])
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.position = at + Vector2(0.0, LABEL_HEIGHT)
		rect.size = cell
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		back.add_child(rect)
	visible = true


func _on_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		if event.is_pressed():
			visible = false
			closed.emit()


static func _cell(screen: Vector2) -> Vector2:
	var width := (screen.x - MARGIN * (COLUMNS + 1)) / COLUMNS
	var height := (screen.y - TOP - 60.0) / ROWS - MARGIN - LABEL_HEIGHT
	return Vector2(floorf(width), floorf(height))
