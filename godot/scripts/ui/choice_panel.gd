## 交互选择面板：菜单（ShowMenu / SelectThing）、消息框（JYMsgBox / ChooseNS / AskNo）、等待按键（WaitKey）。
## 与 DialogueBox 同类：由 EventGameplay 挂到当前场景的 UILayer 上，用 await 等待玩家选择。
## 纯显示与输入层：选项列表、默认项、是否可取消由 EventRunner 按原版语义算好后传入。
class_name ChoicePanel
extends Control

const DialogueTextParser := preload("res://scripts/ui/dialogue_text_parser.gd")

signal picked(index: int)

var _panel: PanelContainer
var _title: Label
var _body: RichTextLabel
var _scroll: ScrollContainer
var _list: VBoxContainer
var _hint: Label
var _buttons: Array[Button] = []
var _mode := "menu"
var _items: Array = []
var _index := 0
var _allow_cancel := false
var _page_size := 0
var _page := 0
var _done := true

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.make_sw_theme()
	_build()
	visible = false
	set_process_input(true)

func _build() -> void:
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
	_panel.custom_minimum_size = Vector2(700, 0)
	var panel_bg: Color = Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.97)
	var sb: StyleBoxFlat = UITheme.sw_card_style(panel_bg, UITheme.SW_BRASS, 2, 24, 18, 18, 8)
	_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	_panel.add_child(col)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	_title.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_title)

	_body = RichTextLabel.new()
	_body.bbcode_enabled = true
	_body.fit_content = true
	_body.scroll_active = false
	_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(660, 0)
	_body.add_theme_font_size_override("normal_font_size", 19)
	_body.add_theme_font_size_override("bold_font_size", 19)
	_body.add_theme_color_override("default_color", UITheme.SW_INK)
	col.add_child(_body)

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	col.add_child(_scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	_scroll.add_child(_list)

	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 12)
	_hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	col.add_child(_hint)
	if MobileUI.active:
		_body.custom_minimum_size.x = 860
		MobileUI.readable(col, MobileUI.size_for(26, 22))
		_hint.add_theme_font_size_override("font_size", MobileUI.size_for(21, 18))

## 打开并等待结果。spec:
##  mode: "menu"（选项列表）/ "msg"（消息+按钮）/ "wait"（等待任意键）
##  title, body, items: Array[String], default_index, allow_cancel, page_size
## 返回：选中项 0 基下标（wait 恒为 0）；取消为 -1。
func choose(spec: Dictionary) -> int:
	_configure(spec)
	visible = true
	_done = false
	var result: int = await picked
	visible = false
	return result

func is_open() -> bool:
	return not _done and visible

func _configure(spec: Dictionary) -> void:
	_mode = str(spec.get("mode", "menu"))
	_items.clear()
	for it in spec.get("items", []):
		_items.append(DialogueTextParser.to_plain(str(it), "", true))
	var title_text: String = DialogueTextParser.to_plain(str(spec.get("title", "")), "", true)
	var body_raw: String = str(spec.get("body", ""))
	var body_bb: String = _recolor_bbcode_for_ivory(DialogueTextParser.to_bbcode(body_raw, "", true))
	_allow_cancel = bool(spec.get("allow_cancel", false))
	_page_size = 0 if MobileUI.active else int(spec.get("page_size", 0))
	_page = 0
	_index = clampi(int(spec.get("default_index", 0)), 0, maxi(0, _items.size() - 1))
	_title.text = title_text
	_title.visible = not title_text.is_empty()
	_body.text = "[center]" + body_bb + "[/center]" if not body_bb.is_empty() else ""
	_body.visible = not body_bb.is_empty()
	_scroll.visible = _mode != "wait" and not _items.is_empty()
	_hint.text = _hint_text()
	_rebuild()

func _hint_text() -> String:
	if MobileUI.active:
		if _mode == "wait":
			return "轻触继续"
		return "轻触选择 · 返回键取消" if _allow_cancel else "轻触选择"
	if _mode == "wait":
		return "点击 / 按任意键继续"
	if _allow_cancel:
		return "空格确认 · 回车辅助 · ↑↓ 切换 · Esc 取消"
	return "空格确认 · 回车辅助 · ↑↓ 切换"

func _rebuild() -> void:
	for b in _buttons:
		if is_instance_valid(b):
			b.queue_free()
	_buttons.clear()
	_scroll.visible = _mode != "wait" and not _items.is_empty()
	if _items.is_empty():
		return
	var start := 0
	var end := _items.size()
	if _page_size > 0:
		_page = _index / _page_size
		start = _page * _page_size
		end = mini(_items.size(), start + _page_size)
	var rows := end - start
	_scroll.custom_minimum_size = Vector2(660, clampf(rows * 52.0, 52.0, 364.0))
	if MobileUI.active:
		_scroll.custom_minimum_size = Vector2(860, mini(rows, 5) * 78)
	for i in range(start, end):
		var b := Button.new()
		b.text = _items[i]
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_font_size_override("font_size", 19)
		if MobileUI.active:
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.custom_minimum_size.y = 70
			b.add_theme_font_size_override("font_size", MobileUI.size_for(26, 22))
		b.pressed.connect(_on_button_pressed.bind(i))
		_list.add_child(b)
		_buttons.append(b)
	_refresh_selection()

func _refresh_selection() -> void:
	var base: int = _page * _page_size if _page_size > 0 else 0
	for k in range(_buttons.size()):
		var b: Button = _buttons[k]
		var sel: bool = (base + k) == _index
		if sel:
			UITheme.style_sw_button(b, "ink", 16, 10)
			_scroll.call_deferred("ensure_control_visible", b)
		else:
			UITheme.style_sw_button(b, "normal", 16, 10)

static func _recolor_bbcode_for_ivory(bb: String) -> String:
	return bb \
		.replace("#FF5252", "#B8291E") \
		.replace("#F4C652", "#8E6418") \
		.replace("#FC9410", "#B55400") \
		.replace("#4ED880", "#1E7A46") \
		.replace("#5EC4FF", "#1D6896") \
		.replace("#C88CFF", "#7039A8") \
		.replace("#FFE45E", "#996E00") \
		.replace("#FF9EBB", "#AD335C") \
		.replace("#8C8E99", "#526366")

func _on_button_pressed(i: int) -> void:
	if _done:
		return
	_index = i
	_finish(i)

func _input(event: InputEvent) -> void:
	if _done or not visible:
		return
	if _mode == "wait":
		var any := false
		if event is InputEventKey and event.pressed and not event.echo:
			any = true
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			any = true
		if any:
			get_viewport().set_input_as_handled()
			_finish(0)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := int(event.keycode)
		if kc == KEY_UP or kc == KEY_LEFT:
			_move(-1)
			get_viewport().set_input_as_handled()
		elif kc == KEY_DOWN or kc == KEY_RIGHT:
			_move(1)
			get_viewport().set_input_as_handled()
		elif kc == KEY_ENTER or kc == KEY_KP_ENTER or kc == KEY_SPACE:
			get_viewport().set_input_as_handled()
			_finish(_index)
		elif kc == KEY_ESCAPE and _allow_cancel:
			get_viewport().set_input_as_handled()
			_finish(-1)

func _move(delta: int) -> void:
	if _items.is_empty():
		return
	_index = wrapi(_index + delta, 0, _items.size())
	if _page_size > 0 and _index / _page_size != _page:
		_rebuild()
	else:
		_refresh_selection()

func _finish(value: int) -> void:
	if _done:
		return
	_done = true
	picked.emit(value)
