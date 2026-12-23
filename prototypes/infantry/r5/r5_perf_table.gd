extends PanelContainer
## A performance report as one full screen made for a single screenshot: one row per case, what
## was asked for, and whether it was reached, in colour and in words.

signal closed

const Kit := preload("res://prototypes/infantry/r5/r5_menu_kit.gd")
const Cases := preload("res://prototypes/infantry/r5/r5_perf_cases.gd")
const Stats := preload("res://prototypes/infantry/r5/r5_perf_stats.gd")
const HEADS: Array[String] = [
	"平均\nFPS",
	"最低\nFPS",
	"P50\nms",
	"P95\nms",
	"P99\nms",
	"最長\nms",
	"程式\nms",
	"draw\ncalls",
	"面數\n（萬）",
]
const GOOD := Color(0.45, 0.95, 0.5)
const BAD := Color(1.0, 0.42, 0.36)
const CELL_FONT := 26
const NAME_FONT := 24
const LONGEST_NOTE := "最低 FPS＝最差的那一整秒的平均。最長＝單獨最慢的那一幀：偶爾卡一下只會讓「最長」變大，" + "持續變慢才會拉低「最低」。"
## A screen at this rate or below leaves no room above the target mean.
const SLOW_SCREEN_HZ := 61.0

var _column: VBoxContainer
var _grid: GridContainer


func _init() -> void:
	theme = Kit.theme()
	add_theme_stylebox_override("panel", Kit.box(Color(0.04, 0.06, 0.09, 1.0), 0.0, 24.0))
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 14)
	add_child(_column)


## `top` and `bottom`: pixels the camera hole and the gesture bar take.
func show_report(report: Dictionary, saved_to: String, top: float, bottom: float) -> void:
	for child in _column.get_children():
		_column.remove_child(child)
		child.queue_free()
	_leave(top)
	_column.add_child(Kit.label("%s結果" % report["title"], 44))
	_column.add_child(Kit.note(_facts(report)))
	_fill_grid(report["rows"])
	_column.add_child(Kit.note(verdict(report)))
	for warning in warnings(report):
		var line := Kit.note(warning)
		line.add_theme_color_override("font_color", BAD)
		_column.add_child(line)
	_column.add_child(Kit.note(memory(report["rows"])))
	_column.add_child(Kit.note(_reading(report)))
	var where := saved_to if not saved_to.is_empty() else "（寫檔失敗，請截圖）"
	_column.add_child(Kit.note("紀錄檔：%s" % where))
	# At the lower edge, where the thumb is.
	_leave(0.0).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var close := Kit.button("關閉")
	close.pressed.connect(func() -> void: closed.emit())
	_column.add_child(close)
	_leave(bottom)


func _leave(pixels: float) -> Control:
	var space := Control.new()
	space.custom_minimum_size.y = pixels
	_column.add_child(space)
	return space


## One sentence for the whole report.
static func verdict(report: Dictionary) -> String:
	var measured := 0
	var passed := 0
	for row: Dictionary in report["rows"]:
		if not row["missing"]:
			measured += 1
			passed += int(row["pass"])
	return "達標 %d / %d 項" % [passed, measured]


## What the reader must know before trusting the numbers.
static func warnings(report: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	if report["stopped"]:
		var done: int = (report["rows"] as Array).size()
		out.append("提早停止：只完成 %d / %d 列。" % [done, report["planned"]])
	var cut := 0
	for row: Dictionary in report["rows"]:
		cut += int(row.get("interrupted", false))
	if cut > 0 and report["kind"] == Cases.Kind.SOAK:
		out.append("標＊的列中途離開過 App，已重新暖機再量。這不是連續五分鐘，發熱的結論不算數，請重做。")
	elif cut > 0:
		out.append("標＊的列中途離開過 App，已從頭重量。")
	if report.get("msaa", Viewport.MSAA_DISABLED) != Viewport.MSAA_DISABLED:
		var level := Stats.MSAA_NAMES[report["msaa"]]
		out.append("反鋸齒 MSAA %s 開著。正式遊戲沒有開，這張表的達標與否不能算數。" % level)
	var hz: float = report["refresh_hz"]
	if hz > 0.0 and hz <= SLOW_SCREEN_HZ:
		out.append("螢幕目前只有 %.0f Hz，平均最高就是這個數字，看不出手機還有多少餘力。" % hz)
	return out


## Free memory over the run, so a leak shows in the screenshot.
static func memory(rows: Array) -> String:
	var free := PackedInt64Array()
	var textures := PackedInt64Array()
	for row: Dictionary in rows:
		if not row["missing"] and row["memory_available"] >= 0:
			free.append(row["memory_available"])
			textures.append(int(row["texture_bytes"]))
	if free.is_empty():
		return "可用記憶體：這台裝置讀不到。"
	var sorted := free.duplicate()
	sorted.sort()
	var last := free.size() - 1
	var values: Array[String] = []
	for n: int in [free[0], free[last], sorted[0], textures[0], textures[last]]:
		values.append(String.humanize_size(n))
	return "可用記憶體（全手機共用）：第一列 %s、最後一列 %s、最低 %s。貼圖 %s → %s。" % values


func _facts(report: Dictionary) -> String:
	var hz: float = report["refresh_hz"]
	var screen: Array = report["screen"]
	var msaa := "關（同正式遊戲）"
	if report["msaa"] != Viewport.MSAA_DISABLED:
		msaa = Stats.MSAA_NAMES[report["msaa"]]
	var build := "除錯版（較慢）" if report["debug_build"] else "正式版"
	return (
		(
			"%s　%s　%s\n%d×%d　螢幕 %s Hz　反鋸齒 MSAA %s　%s\n"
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
			return LONGEST_NOTE + "若各列都貼近螢幕更新率，代表手機還有餘力，看不出動畫或環境的成本。"
		Cases.Kind.SOAK:
			return LONGEST_NOTE + "每列 30 秒，都是最重的場面。越往下越慢，就是手機發熱降速。"
	return (
		LONGEST_NOTE
		+ "程式＝GDScript 每幀耗時。draw calls 與面數不含介面，取最高值。"
		+ "最重＝海島＋300 全數＋陰影＋Boss 預警、機器人與數字門。"
	)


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
		_cell(row["name"] + ("＊" if row.get("interrupted", false) else ""), Kit.INK, true)
		if row["missing"]:
			for k in HEADS.size():
				_cell("—", Kit.DIM_INK)
			_cell("缺模型", BAD)
			continue
		_cell("%.0f" % row["mean"], _tone(Stats.mean_passes(row)))
		_cell("%.0f" % row["lowest"], _tone(Stats.lowest_passes(row)))
		_cell("%.1f" % row["p50"], Kit.INK)
		_cell("%.1f" % row["p95"], _tone(Stats.p95_passes(row)))
		_cell("%.1f" % row["p99"], Kit.INK)
		_cell(("%.1f" if row["longest"] < 100.0 else "%.0f") % row["longest"], Kit.INK)
		_cell("%.1f" % row["script_ms"], Kit.INK)
		_cell("%d" % row["draws"], Kit.INK)
		_cell("%.1f" % (row["primitives"] / 10000.0), Kit.INK)
		_cell("達標" if row["pass"] else "未達", _tone(row["pass"]))


func _tone(good: bool) -> Color:
	return GOOD if good else BAD


func _cell(text: String, color: Color, is_name: bool = false) -> void:
	var out := Kit.label(text, CELL_FONT if not is_name else NAME_FONT)
	out.add_theme_color_override("font_color", color)
	out.add_theme_constant_override("line_spacing", 0)
	out.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not is_name:
		out.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_child(out)
