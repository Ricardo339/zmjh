## 挑战/演武菜单 —— 还原原版 ChallengeMenu(menu, color, selectColor)
## （Lua dream_v2_zh.lua:48318-48557 ChallengeMenu；调用实例：事件 9902）。
##
## 原版语义：
##   · menu[i] = {text, flag, value, col}：flag==1 灰显不可选、flag==0 可选；col ∈ 1..8 指定列
##     （P_inf 按 col 分 8 列装填，col 越界的项被丢弃；每列最多画 16 行）。
##   · 列头固定（L48390-48391）：雪连白鹿 / 天龙八部 / 射雕英雄 / 神雕侠侣 / 倚天屠龙 / 笑傲江湖 /
##     侠书碧鸳 / 武林传奇（对应 8 部"天书"世界）。
##   · 初始光标：第 1 列起向右找第一个非空列，行 = 1。
##   · ↑ / ↓：在本列行内 **循环**（1→末行、末行→1）；← / →：相邻列循环走，跳过空列，
##     若新列行数小于当前行则行回 1。
##   · Enter 或鼠标左键点击：仅当该格 flag == 0 时返回其 value（原版 returnValue 初值 -1）。
##     flag == 1 时 Enter/点击无效果；鼠标点击不可选格只移动光标。
##   · ESC / 右键：返回 -1。
##   · 返回的 value 是 menu[i][3]（事件 9902 里即人榜 warp[i] 的 1 基下标，随后事件侧用
##     eid = warp[r][5] 进战斗；战争流程不在本面板职责内）。
##
## 回调协议：
##   choose_challenge(menu, headers := DEFAULT_HEADERS) -> int
##     menu 元素可为 Dictionary {"text","flag","value","col"} 或 Array [text, flag, value, col]。
##     返回选中项 value，取消 -1。open_challenge(...) 同步版；cursor_col()/cursor_row() 供测试。
class_name MenuPanelChallenge
extends "res://scripts/ui/menu_panel_base.gd"

const DEFAULT_HEADERS: Array[String] = [
	"雪连白鹿", "天龙八部", "射雕英雄", "神雕侠侣", "倚天屠龙", "笑傲江湖", "侠书碧鸳", "武林传奇",
]
const COLS := 8
const ROWS_PER_COL := 16

var _cols: Array = []          # 8 个 Array[Dictionary{text, flag, value}]（每列已截断至 16 行）
var _headers: Array = DEFAULT_HEADERS
var _cx := 1                   # 0 基列
var _cy := 0                   # 0 基行
var _buttons: Array[Button] = []   # 下标 = cx * ROWS_PER_COL + cy
var _empty := true

func choose_challenge(menu: Array, headers: Array = DEFAULT_HEADERS) -> int:
	open_challenge(menu, headers)
	var result: int = await closed
	return result

func _parse_entry(e: Variant) -> Dictionary:
	if e is Dictionary:
		return {
			"text": str(e.get("text", "")),
			"flag": int(e.get("flag", 0)),
			"value": int(e.get("value", 0)),
			"col": int(e.get("col", 0)),
		}
	if e is Array:
		return {
			"text": str(e[0]) if e.size() > 0 else "",
			"flag": int(e[1]) if e.size() > 1 else 0,
			"value": int(e[2]) if e.size() > 2 else 0,
			"col": int(e[3]) if e.size() > 3 else 0,
		}
	return {"text": "", "flag": 1, "value": 0, "col": 0}

func open_challenge(menu: Array, headers: Array = DEFAULT_HEADERS) -> void:
	_cols = []
	for c in COLS:
		_cols.append([])
	for e in menu:
		var d := _parse_entry(e)
		var col := int(d["col"])
		if col < 1 or col > COLS:
			continue
		if _cols[col - 1].size() < ROWS_PER_COL:
			_cols[col - 1].append({"text": d["text"], "flag": int(d["flag"]), "value": int(d["value"])})
	_headers = headers if headers.size() == COLS else DEFAULT_HEADERS
	_empty = true
	for c in COLS:
		if not _cols[c].is_empty():
			_empty = false
			break
	var mob := MobileUI.active
	_begin(float(MobileUI.size_for(1460, 1340)) if mob else 1160.0)
	_box.add_child(_title_label("选择挑战"))
	if _empty:
		_box.add_child(_make_label("当前没有可挑战的项目。", 18, UITheme.SW_INK_MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		var foot0 := HBoxContainer.new()
		foot0.alignment = BoxContainer.ALIGNMENT_CENTER
		foot0.add_child(_make_button("关闭", func() -> void: cancel(), Vector2(110, 40), "celadon"))
		_box.add_child(foot0)
		return
	# 初始光标：第 1 列起向右找第一个非空列，行 = 1。
	_cx = 0
	for c in COLS:
		if not _cols[c].is_empty():
			_cx = c
			break
	_cy = 0
	var cell_w := 196.0 if mob else 132.0
	var cell_h := 54.0 if mob else 32.0
	var grid := GridContainer.new()
	grid.columns = COLS
	grid.add_theme_constant_override("h_separation", 12 if mob else 10)
	grid.add_theme_constant_override("v_separation", 6 if mob else 2)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_buttons.clear()
	_buttons.resize(COLS * ROWS_PER_COL)
	for c in COLS:
		var hl := _make_label(str(_headers[c]), 16, UITheme.SW_CINNABAR, HORIZONTAL_ALIGNMENT_CENTER)
		hl.custom_minimum_size = Vector2(cell_w, 0)
		grid.add_child(hl)
	for r in ROWS_PER_COL:
		for c in COLS:
			var idx := c * ROWS_PER_COL + r
			if r < _cols[c].size():
				var item: Dictionary = _cols[c][r]
				var b := Button.new()
				b.focus_mode = Control.FOCUS_NONE
				b.custom_minimum_size = Vector2(cell_w, cell_h)
				b.clip_text = true
				b.add_theme_font_size_override("font_size", MobileUI.size_for(21, 18) if mob else 15)
				b.text = str(item["text"])
				b.pressed.connect(_on_cell_pressed.bind(c, r))
				grid.add_child(b)
				_buttons[idx] = b
			else:
				var spacer := Control.new()
				spacer.custom_minimum_size = Vector2(cell_w, cell_h)
				grid.add_child(spacer)
	if mob:
		var cscroll := ScrollContainer.new()
		cscroll.custom_minimum_size = Vector2(float(MobileUI.size_for(1400, 1280)), float(MobileUI.size_for(560, 620)))
		MobileUI.touch_scroll(cscroll)
		cscroll.add_child(grid)
		_box.add_child(cscroll)
		var cfoot := HBoxContainer.new()
		cfoot.alignment = BoxContainer.ALIGNMENT_CENTER
		cfoot.add_child(_make_button("返回", func() -> void: cancel(), Vector2(150, 54), "celadon"))
		_box.add_child(cfoot)
	else:
		_box.add_child(grid)
	_box.add_child(_hint_label("空格确认 · 回车辅助 · 方向键选择 · Esc 返回"))
	_refresh()

func cursor_col() -> int:
	return _cx

func cursor_row() -> int:
	return _cy

func selected_value() -> int:
	if _empty or _cols[_cx].is_empty():
		return -1
	return int(_cols[_cx][_cy]["value"])

func _refresh() -> void:
	if _buttons.is_empty():
		return
	for c in COLS:
		for r in _cols[c].size():
			var b: Button = _buttons[c * ROWS_PER_COL + r]
			if b == null:
				continue
			var item: Dictionary = _cols[c][r]
			var selected: bool = int(c) == _cx and int(r) == _cy
			var disabled_cell := int(item["flag"]) == 1
			var norm_style: StyleBoxFlat
			var hover_style: StyleBoxFlat
			if disabled_cell:
				norm_style = UITheme.sw_card_style(
					Color(0.80, 0.78, 0.72, 0.72),
					UITheme.SW_BRASS if selected else Color(UITheme.SW_INK_MUTED, 0.32),
					2 if selected else 1, 8, 4, 10, 0)
				hover_style = norm_style
			elif selected:
				norm_style = UITheme.sw_card_style(
					Color(UITheme.SW_CELADON, 0.72), UITheme.SW_CINNABAR, 2, 8, 4, 10, 2)
				hover_style = norm_style
			else:
				norm_style = UITheme.sw_card_style(
					Color(UITheme.SW_IVORY, 0.94), Color(UITheme.SW_BRASS, 0.42), 1, 8, 4, 10, 1)
				hover_style = UITheme.sw_card_style(
					Color(UITheme.SW_IVORY_PURE, 0.98), UITheme.SW_BRASS, 2, 8, 4, 10, 2)
			b.add_theme_stylebox_override("normal", norm_style)
			b.add_theme_stylebox_override("hover", hover_style)
			b.add_theme_stylebox_override("pressed", hover_style)
			var color: Color = UITheme.SW_INK_MUTED if disabled_cell else (UITheme.SW_CINNABAR if selected else UITheme.SW_INK)
			b.add_theme_color_override("font_color", color)
			b.add_theme_color_override("font_hover_color", color)
			b.add_theme_color_override("font_pressed_color", color)

func _skip_empty_col(from_col: int, step: int) -> int:
	var c := from_col
	for _i in COLS:
		if not _cols[c].is_empty():
			return c
		c = (c + step + COLS) % COLS
	return from_col

func _on_cell_pressed(c: int, r: int) -> void:
	if _empty:
		return
	_cx = c
	_cy = clampi(r, 0, _cols[c].size() - 1)
	_refresh()
	if int(_cols[c][_cy]["flag"]) == 0:
		confirm()

func confirm() -> void:
	if _empty:
		_finish(-1)
		return
	if int(_cols[_cx][_cy]["flag"]) != 0:
		return
	_finish(int(_cols[_cx][_cy]["value"]))

func cancel() -> void:
	_finish(-1)

func _request_cancel() -> void:
	cancel()

func handle_key(keycode: int) -> bool:
	if _empty:
		if keycode == KEY_ENTER or keycode == KEY_KP_ENTER or keycode == KEY_SPACE:
			_finish(-1)
			return true
		return false
	match keycode:
		KEY_UP:
			var rows: int = _cols[_cx].size()
			_cy = (_cy - 1 + rows) % rows
			_refresh()
			return true
		KEY_DOWN:
			var rows2: int = _cols[_cx].size()
			_cy = (_cy + 1) % rows2
			_refresh()
			return true
		KEY_RIGHT:
			_cx = _skip_empty_col((_cx + 1) % COLS, 1)
			if _cy >= _cols[_cx].size():
				_cy = 0
			_refresh()
			return true
		KEY_LEFT:
			_cx = _skip_empty_col((_cx - 1 + COLS) % COLS, -1)
			if _cy >= _cols[_cx].size():
				_cy = 0
			_refresh()
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			confirm()
			return true
	return false
