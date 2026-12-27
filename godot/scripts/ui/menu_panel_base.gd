## 交互菜单面板基类（纯 UI + 回调接口，不依赖 EventRunner / EventGameplay / EventContext）。
## 子类：
##   MenuPanelItemGrid  —— SelectThing / MenuDSJ / UseThingMenu 的 10×4 物品选择网格
##   MenuPanelTeam      —— SelectTeamMenu 的 15 槽队伍菜单
##   MenuPanelInputNum  —— InputNum 的数字输入面板
##   MenuPanelChallenge —— ChallengeMenu 的 8 列 × 16 行演武/挑战菜单
##   MenuPanelTrade     —— UniversalTradeMenu 的通用交易/制作面板
## 用法（协程，需宿主已挂在场景树中）：
##   var p := MenuPanelItemGrid.new(); host.add_child(p)
##   var r: Dictionary = await p.choose_from_items(ids, counts, "选择物品", true)
##   p.queue_free()
## 亦可同步驱动：open_xxx(...) 后调用 select_index()/confirm()/cancel()/press(keycode)，
## 结束后读 last_result。closed(result) 在确认或取消时发出。
class_name MenuPanelBase
extends Control

signal closed(result: Variant)

var _built := false
var _is_open := false
var _panel: PanelContainer
var _box: VBoxContainer
var last_result: Variant = null

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_process_input(false)

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	theme = UITheme.make_sw_theme()
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.08, 0.09, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(760, 0)
	var sb: StyleBoxFlat = UITheme.sw_card_style(Color(UITheme.SW_IVORY_PURE, 0.97), UITheme.SW_BRASS, 2, 22, 18, 22, 8)
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 10)
	_panel.add_child(_box)

## 开始一次展示：清空上一轮控件、显示面板。
func _begin(min_width: float = 760.0) -> void:
	_ensure_built()
	_panel.custom_minimum_size = Vector2(min_width, 0.0)
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	last_result = null
	_is_open = true
	visible = true
	set_process_input(true)

## 结束本次展示：隐藏面板、记录结果并发出 closed 信号。
func _finish(result: Variant) -> void:
	if not _is_open:
		return
	_is_open = false
	visible = false
	set_process_input(false)
	last_result = result
	closed.emit(result)

func is_open() -> bool:
	return _is_open

## 子类重写：返回 true 表示已处理该键（用于取消/确认/导航）。
func handle_key(_keycode: int) -> bool:
	return false

## 通用取消入口（ESC/右键等）；子类按各自是否允许取消重写。
func _request_cancel() -> void:
	pass

func _input(event: InputEvent) -> void:
	if not _is_open:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := int(event.keycode)
		if kc == 0:
			kc = int(event.physical_keycode)
		if kc == KEY_ESCAPE:
			_request_cancel()
			get_viewport().set_input_as_handled()
			return
		if handle_key(kc):
			get_viewport().set_input_as_handled()

## 以程序方式模拟按键（测试/自动化用）。
func press(keycode: int) -> bool:
	if not _is_open:
		return false
	if keycode == KEY_ESCAPE:
		_request_cancel()
		return true
	return handle_key(keycode)

func _make_label(text: String, font_size: int = 18, color: Color = UITheme.SW_INK,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	var eff_size := maxi(font_size, MobileUI.size_for(22, 19)) if MobileUI.active else font_size
	l.add_theme_font_size_override("font_size", eff_size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	return l

func _make_button(text: String, cb: Callable, min_size: Vector2 = Vector2(96, 40), kind: String = "normal") -> Button:
	var b := Button.new()
	b.text = text
	if MobileUI.active:
		b.custom_minimum_size = Vector2(maxf(min_size.x, 124.0), maxf(min_size.y, float(MobileUI.size_for(56, 48))))
		b.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19))
	else:
		b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	UITheme.style_sw_button(b, kind, 16 if MobileUI.active else 14, 9 if MobileUI.active else 7)
	b.pressed.connect(cb)
	return b

static func _lookup(dict: Dictionary, key: int, default_value: Variant = null) -> Variant:
	if dict.has(key):
		return dict[key]
	if dict.has(str(key)):
		return dict[str(key)]
	return default_value

func _make_title(text: String) -> Label:
	var l := _make_label(text, MobileUI.size_for(28, 24) if MobileUI.active else 22, UITheme.SW_CINNABAR, HORIZONTAL_ALIGNMENT_CENTER)
	var line_sb := StyleBoxFlat.new()
	line_sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	line_sb.border_color = Color(UITheme.SW_CINNABAR.r, UITheme.SW_CINNABAR.g, UITheme.SW_CINNABAR.b, 0.48)
	line_sb.border_width_bottom = 2
	line_sb.content_margin_bottom = 6
	l.add_theme_stylebox_override("normal", line_sb)
	return l

func _title_label(text: String) -> Label:
	return _make_title(text)

func _make_hint(text: String = "") -> Label:
	var shown := text
	if MobileUI.active and (shown.contains("方向键") or shown.contains("Esc")):
		shown = "轻触选择条目，点击下方按钮确认或返回"
	var l := _make_label(shown, MobileUI.size_for(19, 17) if MobileUI.active else 12, UITheme.SW_INK_MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _hint_label(text: String = "") -> Label:
	return _make_hint(text)
