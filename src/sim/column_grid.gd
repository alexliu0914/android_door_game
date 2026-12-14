class_name ColumnGrid
extends RefCounted
## Bucket grid for hit and contact queries (ARCHITECTURE.md 4.4): lane columns of COLUMN_WIDTH,
## each cut into BAND_DEPTH bands along z. Cell index = column * bands + band, so one column's
## bands are contiguous and a z range inside a column is one slice of items.

const COLUMN_WIDTH := 0.5
const BAND_DEPTH := 1.0

var columns: int
var bands: int
var x_min: float
var z_min: float
## items[cell_start[c] .. cell_start[c + 1]) are the entity indices in cell c.
var cell_start := PackedInt32Array()
var items := PackedInt32Array()

var _cursor := PackedInt32Array()
var _cell_of := PackedInt32Array()


func _init(lane_width: float, z_from: float, z_to: float, capacity: int) -> void:
	columns = maxi(ceili(lane_width / COLUMN_WIDTH), 1)
	bands = maxi(ceili((z_to - z_from) / BAND_DEPTH), 1)
	x_min = -lane_width * 0.5
	z_min = z_from
	cell_start.resize(columns * bands + 1)
	_cursor.resize(columns * bands)
	items.resize(capacity)
	_cell_of.resize(capacity)


func column_of(x: float) -> int:
	return clampi(int(floorf((x - x_min) / COLUMN_WIDTH)), 0, columns - 1)


func band_of(z: float) -> int:
	return clampi(int(floorf((z - z_min) / BAND_DEPTH)), 0, bands - 1)


## Columns either side of a point that a body of the given reach can touch.
func column_span(reach: float) -> int:
	return ceili(reach / COLUMN_WIDTH)


## Counting sort of n entities into cells. No allocation.
func rebuild(px: PackedFloat32Array, pz: PackedFloat32Array, n: int) -> void:
	var start := cell_start
	var cursor := _cursor
	var cell_of := _cell_of
	var out := items
	var cells := columns * bands
	start.fill(0)
	for i in n:
		var col := clampi(int(floorf((px[i] - x_min) / COLUMN_WIDTH)), 0, columns - 1)
		var band := clampi(int(floorf((pz[i] - z_min) / BAND_DEPTH)), 0, bands - 1)
		var cell := col * bands + band
		cell_of[i] = cell
		start[cell + 1] += 1
	for c in cells:
		start[c + 1] += start[c]
		cursor[c] = start[c]
	for i in n:
		var cell := cell_of[i]
		out[cursor[cell]] = i
		cursor[cell] += 1
