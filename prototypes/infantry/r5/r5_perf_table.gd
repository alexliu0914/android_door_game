extends PanelContainer
## A performance report as one full screen made for a single screenshot: one row per case, what
## was asked for, and whether it was reached, in colour and in words.

signal closed

const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const Cases := preload("res://prototypes/infantry/r5/r5_perf_cases.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_perf_stats.gd")
const HEADS: Array[String] = [
	"平均\nFPS", "最低\nFPS", "P50\nms", "P95\nms", "P99\nms", "程式\nms", "draw\ncalls", "三角面\n（萬）"
]
const GOOD := Color(0.45, 0.95, 0.5)
const BAD := Color(1.0, 0.42, 0.36)
const CELL_FONT := 27
const NAME_WIDTH := 296.0

var _column: VBoxContainer
var _grid: GridContainer


func _init() -> void:
	theme = Kit.theme()
	add_theme_stylebox_override("panel", Kit.box(Color(0.04, 0.06, 0.09, 1.0), 0.0, 24.0))
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 14)
	add_child(_column)


## `top`: pixels taken by the camera hole.
func show_report(report: Dictionary, saved_to: String, top: float) -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	var space := Control.new()
	space.custom_minimum_size.y = top
	_column.add_child(space)
	_column.add_child(Kit.label("%s結果" % report["title"], 44))
	_column.add_child(Kit.note(_facts(report)))
	_fill_grid(report["rows"])
	_column.add_child(Kit.note(verdict(report)))
	_column.add_child(Kit.note(_reading(report)))
	var where := saved_to if not saved_to.is_empty() else "（寫檔失敗，請截圖）"
	_column.add_child(Kit.note("紀錄檔：%s" % where))
	var close := Kit.button("關閉")
	close.pressed.connect(func() -> void: closed.emit())
	_column.add_child(close)


## One sentence for the whole report.
static func verdict(report: Dictionary) -> String:
	var measured := 0
	var passed := 0
	for row: Dictionary in report["rows"]:
		if not row["missing"]:
			measured += 1
			passed += int(row["pass"])
	return "達標 %d / %d 項" % [passed, measured]


func _facts(report: Dictionary) -> String:
	var hz: float = report["refresh_hz"]
	var screen: Array = report["screen"]
	var msaa: String = ["關", "2×", "4×", "8×"][report["msaa"]]
	var build := "除錯版（較慢）" if report["debug_build"] else "正式版"
	return (
		(
			"%s　%s　%s\n%d×%d　螢幕 %s Hz　反鋸齒 %s　%s\n"
			% [
				report["at"],
				report["device"],
				report["gpu"],
				screen[0],
				screen[1],
				"%.0f" % hz if hz > 0.0 else "—",
				msaa,
				build,
			]
		)
		+ (
			"目標：平均 ≥ %d、最低 ≥ %d FPS、P95 ≤ %d ms。沒有限制 FPS（垂直同步開，最高為螢幕更新率）。"
			% [Stats.TARGET_MEAN, Stats.TARGET_LOWEST, Stats.TARGET_P95]
		)
	)


## What the two special tests are for.
func _reading(report: Dictionary) -> String:
	match report["kind"]:
		Cases.Kind.COMPARE:
			return "若各列都貼近螢幕更新率，代表手機還有餘力，看不出動畫或環境的成本。"
		Cases.Kind.SOAK:
			return "每列 30 秒。越往下越慢，就是手機發熱降速。最低 FPS＝最差的那一秒。"
	return "最低 FPS＝最差的那一秒；單次卡頓看 P99。程式＝GDScript 每幀耗時。draw calls 與三角面不含介面，取最高值。"


func _fill_grid(rows: Array) -> void:
	_grid = GridContainer.new()
	_grid.columns = HEADS.size() + 2
	_grid.add_theme_constant_override("h_separation", 6)
	_grid.add_theme_constant_override("v_separation", 20)
	_column.add_child(_grid)
	_cell("項目", Kit.DIM_INK, true)
	for head in HEADS:
		_cell(head, Kit.DIM_INK)
	_cell("結果", Kit.DIM_INK)
	for row: Dictionary in rows:
		_cell(row["name"], Kit.INK, true)
		if row["missing"]:
			for k in HEADS.size():
				_cell("—", Kit.DIM_INK)
			_cell("缺模型", BAD)
			continue
		_cell("%.0f" % row["mean"], _tone(row["mean"] >= Stats.TARGET_MEAN))
		_cell("%.0f" % row["lowest"], _tone(row["lowest"] >= Stats.TARGET_LOWEST))
		_cell("%.1f" % row["p50"], Kit.INK)
		_cell("%.1f" % row["p95"], _tone(row["p95"] <= Stats.TARGET_P95))
		_cell("%.1f" % row["p99"], Kit.INK)
		_cell("%.1f" % row["script_ms"], Kit.INK)
		_cell("%d" % row["draws"], Kit.INK)
		_cell("%.1f" % (row["primitives"] / 10000.0), Kit.INK)
		_cell("達標" if row["pass"] else "未達", _tone(row["pass"]))


func _tone(good: bool) -> Color:
	return GOOD if good else BAD


func _cell(text: String, color: Color, is_name: bool = false) -> void:
	var out := Kit.label(text, CELL_FONT if not is_name else Kit.SMALL_FONT_SIZE)
	out.add_theme_color_override("font_color", color)
	out.add_theme_constant_override("line_spacing", 0)
	out.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if is_name:
		out.custom_minimum_size.x = NAME_WIDTH
		out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else:
		out.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_child(out)
