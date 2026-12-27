## 数字输入面板 —— 还原原版 InputNum(str, minNum, maxNum, isEsc, default) 的键盘/按钮输入
## （Lua dream_v2_zh.lua:40652 InputNum）。
##
## 原版语义：
##   · 初始 num = default；default == nil 时取 minNum。标题显示 "str minNum - maxNum"。
##   · 数字键：num = num*10 + digit，超过 maxNum 立即夹到 maxNum；"0" 键同样 num = num*10 (clamp)。
##   · S → minNum；L → maxNum；↑/↓ → ±1；←/→ → ±10；Backspace → floor(num/10)（截断，非回删位数）。
##     所有改动后都夹在 [minNum, maxNum]。
##   · Enter：仅当 minNum <= num <= maxNum 时才确认返回 num（不满足时无动作）。
##   · ESC / 右键(ktype==4)：仅当 isEsc ~= nil（本组件 allow_cancel=true）时取消并返回 nil；
##     isEsc == nil 时忽略 ESC（本组件 allow_cancel=false：ESC 无效且不显示取消）。
##   · 屏幕键盘：确认/最大/最小/删除 四个功能键 + 0..9 数字键（原版 functional_button 顺序
##     {确认, 最大, 最小, 删除, 0,1,...,9}）。
##   · 调用实例：事件 2004 "卖出数量"（min 1, max 持有数, 可取消）；取消返回 nil，否则
##     instruct_32(item, -n) + instruct_32(174, 单价*n)。
##
## 回调协议：
##   choose_input(title, min_num, max_num, allow_cancel := true, default_value := -1) -> Variant
##     返回 int（确认值）或 null（取消）。default_value < 0 表示缺省（取 min_num）。
##   open_input(...) 同步版；press(KEY_*) / type_digit(d) / confirm() / cancel() 可驱动测试。
class_name MenuPanelInputNum
extends "res://scripts/ui/menu_panel_base.gd"

const KEY_BUTTON_ROWS := [[0, 1, 2, 3], [4, 5, 6, 7], [8, 9]]

var _title := ""
var _min_num := 0
var _max_num := 99
var _allow_cancel := true
var _num := 0
var _value_label: Label
var _hint: Label

func choose_input(title: String, min_num: int, max_num: int,
		allow_cancel: bool = true, default_value: int = -1) -> Variant:
	open_input(title, min_num, max_num, allow_cancel, default_value)
	var result: Variant = await closed
	return result

func open_input(title: String, min_num: int, max_num: int,
		allow_cancel: bool = true, default_value: int = -1) -> void:
	_title = title
	_min_num = mini(min_num, max_num)
	_max_num = maxi(min_num, max_num)
	_allow_cancel = allow_cancel
	_num = clampi(default_value if default_value >= 0 else _min_num, _min_num, _max_num)
	var mob := MobileUI.active
	_begin(float(MobileUI.size_for(680, 580)) if mob else 460.0)
	_box.add_child(_title_label("%s  %d - %d" % [title if not title.is_empty() else "请输入数值", _min_num, _max_num]))
	var display := PanelContainer.new()
	display.custom_minimum_size = Vector2(620 if mob else 420, 76 if mob else 64)
	var sb: StyleBoxFlat = UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.96), UITheme.SW_BRASS, 2, 16, 10, 14, 2)
	display.add_theme_stylebox_override("panel", sb)
	_value_label = _make_label("", 42 if mob else 34, UITheme.SW_CINNABAR, HORIZONTAL_ALIGNMENT_CENTER)
	display.add_child(_value_label)
	_box.add_child(display)
	var keys := GridContainer.new()
	keys.columns = 4
	keys.add_theme_constant_override("h_separation", 10 if mob else 6)
	keys.add_theme_constant_override("v_separation", 10 if mob else 6)
	keys.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var ksz := Vector2(142, 62) if mob else Vector2(94, 44)
	keys.add_child(_make_button("确认", func() -> void: confirm(), ksz, "cinnabar"))
	keys.add_child(_make_button("最大", func() -> void: set_num(_max_num), ksz, "celadon"))
	keys.add_child(_make_button("最小", func() -> void: set_num(_min_num), ksz, "celadon"))
	keys.add_child(_make_button("删除", func() -> void: backspace(), ksz, "celadon"))
	for row in KEY_BUTTON_ROWS:
		for d in row:
			var digit := int(d)
			keys.add_child(_make_button(str(digit), add_digit.bind(digit), ksz, "normal"))
	_box.add_child(keys)
	_hint = _hint_label("空格确认 · 回车辅助 · 方向键选择 · Esc 返回" if _allow_cancel else "空格确认 · 回车辅助 · 方向键选择")
	_box.add_child(_hint)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 14)
	foot.add_child(_make_button("确认", func() -> void: confirm(), Vector2(110, 42), "cinnabar"))
	if _allow_cancel:
		foot.add_child(_make_button("取消", func() -> void: cancel(), Vector2(110, 42), "celadon"))
	_box.add_child(foot)
	_refresh()

func _refresh() -> void:
	if _value_label != null:
		_value_label.text = str(_num)

## 当前数值（供测试/预览）。
func current_num() -> int:
	return _num

func set_num(v: int) -> void:
	_num = clampi(v, _min_num, _max_num)
	_refresh()

func add_digit(d: int) -> void:
	if d < 0 or d > 9:
		return
	var v := _num * 10 + d
	if v > _max_num:
		v = _max_num
	set_num(v)

func backspace() -> void:
	_num = floori(float(_num) / 10.0)
	if _num < _min_num:
		_num = _min_num
	_refresh()

func confirm() -> void:
	if _num < _min_num or _num > _max_num:
		if _hint != null:
			_hint.text = "数值需在 %d - %d 之间，当前输入无效" % [_min_num, _max_num]
		return
	_finish(_num)

func cancel() -> void:
	if _allow_cancel:
		_finish(null)

func _request_cancel() -> void:
	cancel()

func handle_key(keycode: int) -> bool:
	if keycode >= KEY_0 and keycode <= KEY_9:
		add_digit(keycode - KEY_0)
		return true
	if keycode >= KEY_KP_0 and keycode <= KEY_KP_9:
		add_digit(keycode - KEY_KP_0)
		return true
	match keycode:
		KEY_UP:
			set_num(_num + 1)
			return true
		KEY_DOWN:
			set_num(_num - 1)
			return true
		KEY_LEFT:
			set_num(_num - 10)
			return true
		KEY_RIGHT:
			set_num(_num + 10)
			return true
		KEY_S:
			set_num(_min_num)
			return true
		KEY_L:
			set_num(_max_num)
			return true
		KEY_BACKSPACE:
			backspace()
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			confirm()
			return true
	return false
