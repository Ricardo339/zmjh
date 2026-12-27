## 马车驿传：固定站点、原版八类及实时场景进入条件。
class_name TransportPanel
extends Control

signal picked(scene_id: String, one_way_confirmed: bool)

# dream_v2_zh.lua:84374–84585 (My_ChuangSong_List), 48111–48315 (TeleportMenu).
# 固定站点顺序已经排除隐藏内景、废弃地图及未开放的剧情直达点。
const STATIONS := [
	92, 128, 0, 1, 2, 53, 67, 99, 100, 112, 85, 7, 9, 10, 11, 12,
	62, 16, 18, 19, 26, 51, 93, 43, 27, 29, 57, 58, 31, 33, 34, 68,
	35, 36, 37, 96, 39, 60, 61, 40, 41, 45, 47, 48, 50, 102, 23, 24,
	30, 64, 55, 6, 21, 20, 22, 44, 52, 49, 130, 54, 59, 63, 120, 66,
	69, 71, 76, 72, 73, 74, 75, 77, 78, 79, 94, 95, 97, 98, 101, 4,
	84, 46, 65, 103, 106, 8, 56, 15, 38, 80, 25, 3, 107, 110, 118,
	121, 124, 32, 105, 17, 70, 104, 129,
]
const ONE_WAY_STATION := 104
const CATEGORIES: Array[String] = ["全部", "客栈城镇", "名门正派", "奇教帮会", "人物居所", "私人领地", "山谷洞穴", "海外岛屿", "杂类场所"]

## CC.SaveSchema 场景第 23 字段（63298 场景类型），已保留在 scenes.json fields["22"]。
static func station_category(scene_id: int) -> int:
	var scene := ContentDB.get_scene(str(scene_id))
	return int(scene.get("fields", {}).get("22", -1))

static func is_station(scene_id: int) -> bool:
	return scene_id in STATIONS and station_category(scene_id) in range(1, 9)

static func station_unlocked(scene_id: int) -> bool:
	if not is_station(scene_id) or Game.event_ctx == null:
		return false
	# TeleportMenu 只接受 0；条件 2 也不可选。
	var row: Dictionary = Game.event_ctx.scenes.get(scene_id, {})
	if not row.has("进入条件"):
		return int(ContentDB.get_scene(str(scene_id)).get("entrance_condition", 1)) == 0
	return Game.event_ctx.scene_enter_cond(scene_id) == 0

var _grid: GridContainer
var _search_edit: LineEdit
var _count_label: Label
var _tab_buttons: Array = []
var _active_category: int = 0
var _confirm_row: HBoxContainer
var _confirming: bool = false

func _ready() -> void:
	# 本面板由 explore.gd 用 .new() 直接挂到 CanvasLayer 下，自身没有任何尺寸；
	# 不铺满视口的话，子节点的 FULL_RECT 锚点会得到 0×0，底板就变成「透明」。
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.make_sw_theme()
	_build()
	_populate()

func _build() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0.05, 0.08, 0.09, 0.62)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(veil)

	var host: Control
	var card := PanelContainer.new()
	if MobileUI.active:
		var margin := MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", MobileUI.size_for(28, 36))
		margin.add_theme_constant_override("margin_right", MobileUI.size_for(28, 36))
		margin.add_theme_constant_override("margin_top", MobileUI.size_for(18, 26))
		margin.add_theme_constant_override("margin_bottom", MobileUI.size_for(18, 26))
		add_child(margin)
		MobileUI.protect_edges(margin)
		host = margin
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
			Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.97),
			UITheme.SW_BRASS, 2, 22, 16, 20, 8))
	else:
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(center)
		host = center
		card.custom_minimum_size = Vector2(960, 650)
		card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
			Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.97),
			UITheme.SW_BRASS, 2, 24, 18, 22, 8))
	host.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	card.add_child(col)

	# 顶部栏
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 14)
	col.add_child(top_row)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(46, 46) if MobileUI.active else Vector2(40, 40)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 4, 4))
	top_row.add_child(seal)
	var seal_lbl := Label.new()
	seal_lbl.text = "行"
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_size_override("font_size", 24 if MobileUI.active else 18)
	seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_lbl)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 1)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(title_box)

	var title := Label.new()
	title.text = "马车 · 千里驿传"
	title.add_theme_font_size_override("font_size", MobileUI.size_for(32, 26) if MobileUI.active else 24)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title_box.add_child(title)

	var hint := Label.new()
	hint.text = "大地图驿传 · 灰色站点尚未开放 · 选择开放站点后抵达场景入口"
	hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	hint.add_theme_font_size_override("font_size", MobileUI.size_for(21, 18) if MobileUI.active else 12)
	if MobileUI.active:
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_box.add_child(hint)

	var back := Button.new()
	back.text = "返回" if MobileUI.active else "返回 (Esc)"
	back.custom_minimum_size = Vector2(148, MobileUI.size_for(58, 48)) if MobileUI.active else Vector2(118, 38)
	back.add_theme_font_size_override("font_size", MobileUI.size_for(26, 21) if MobileUI.active else 14)
	UITheme.style_sw_button(back, "normal", 16, 8)
	back.pressed.connect(_cancel_or_hide)
	top_row.add_child(back)

	# 分类页签 + 搜索栏
	var filter_row: Container
	if MobileUI.active:
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 10)
		flow.add_theme_constant_override("v_separation", 8)
		filter_row = flow
	else:
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		filter_row = hbox
	col.add_child(filter_row)

	_tab_buttons.clear()
	for i in CATEGORIES.size():
		var tb := Button.new()
		tb.text = CATEGORIES[i]
		tb.custom_minimum_size = Vector2(MobileUI.size_for(148, 128), MobileUI.size_for(52, 44)) if MobileUI.active else Vector2(90, 32)
		tb.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19) if MobileUI.active else 13)
		var idx: int = i
		tb.pressed.connect(func():
			_active_category = idx
			_refresh_tab_styles()
			_populate())
		filter_row.add_child(tb)
		_tab_buttons.append(tb)
	_refresh_tab_styles()

	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 12)
	col.add_child(search_row)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_row.add_child(spacer)

	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "搜索场景名称或编号…"
	_search_edit.custom_minimum_size = Vector2(MobileUI.size_for(420, 320), MobileUI.size_for(54, 46)) if MobileUI.active else Vector2(230, 34)
	if MobileUI.active:
		_search_edit.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19))
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(func(_t): _populate())
	_search_edit.gui_input.connect(_on_search_gui_input)
	search_row.add_child(_search_edit)
	visibility_changed.connect(_on_visibility_changed)

	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19) if MobileUI.active else 13)
	_count_label.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	search_row.add_child(_count_label)

	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(0, 1)
	div.color = Color(0.769, 0.604, 0.322, 0.42)
	col.add_child(div)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2.ZERO if MobileUI.active else Vector2(900, 386)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if MobileUI.active:
		MobileUI.touch_scroll(scroll)
	col.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = (2 if MobileUI.phone else 3) if MobileUI.active else 3
	_grid.add_theme_constant_override("h_separation", 14 if MobileUI.active else 10)
	_grid.add_theme_constant_override("v_separation", 12 if MobileUI.active else 8)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_grid)

	_confirm_row = HBoxContainer.new()
	_confirm_row.add_theme_constant_override("separation", 12)
	col.add_child(_confirm_row)
	var warning := Label.new()
	warning.text = "进入东海仙灵岛将无法返回，是否确认？"
	warning.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	warning.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if MobileUI.active:
		warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warning.add_theme_font_size_override("font_size", MobileUI.size_for(24, 20))
	_confirm_row.add_child(warning)
	var confirm := Button.new()
	confirm.text = "确认启程"
	UITheme.style_sw_button(confirm, "cinnabar", 14, 7)
	confirm.pressed.connect(_confirm_one_way)
	_confirm_row.add_child(confirm)
	var cancel := Button.new()
	cancel.text = "取消"
	UITheme.style_sw_button(cancel, "normal", 14, 7)
	cancel.pressed.connect(_cancel_or_hide)
	_confirm_row.add_child(cancel)
	if MobileUI.active:
		MobileUI.readable(_confirm_row, MobileUI.size_for(24, 20), MobileUI.size_for(58, 48))
	_confirm_row.hide()

func _refresh_tab_styles() -> void:
	for i in _tab_buttons.size():
		var tb: Button = _tab_buttons[i] as Button
		if tb != null:
			UITheme.style_sw_button(tb, "ink" if i == _active_category else "normal", 14, 6)

func _populate() -> void:
	if _grid == null:
		return
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()

	var query: String = _search_edit.text.strip_edges().to_lower() if _search_edit != null else ""
	var shown: int = 0
	for sid: int in STATIONS:
		if not is_station(sid):
			continue
		var block := str(sid)
		var scene := ContentDB.get_scene(block)
		var scene_name := str(scene.get("name", block))
		if _active_category != 0 and station_category(sid) != _active_category:
			continue
		if not query.is_empty():
			var code_str: String = "%03d" % int(block)
			if not scene_name.to_lower().contains(query) and not block.contains(query) and not code_str.contains(query):
				continue

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, MobileUI.size_for(72, 58)) if MobileUI.active else Vector2(288, 40)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.add_theme_font_size_override("font_size", MobileUI.size_for(26, 21) if MobileUI.active else 14)
		UITheme.style_sw_button(btn, "normal", 18 if MobileUI.active else 14, 10 if MobileUI.active else 7)
		btn.disabled = not station_unlocked(sid)
		btn.text = "%03d · %s%s" % [sid, scene_name, " · 未开放" if btn.disabled else ""]
		btn.tooltip_text = scene_name
		btn.pressed.connect(func(): _select_station(sid))
		_grid.add_child(btn)
		shown += 1

	if _count_label != null:
		_count_label.text = "%d 处" % shown

func _select_station(sid: int) -> void:
	if _confirming or not station_unlocked(sid) or not Game.current_submap_id.is_empty():
		_populate()
		return
	if sid == ONE_WAY_STATION:
		_confirming = true
		_confirm_row.show()
		for child: Button in _grid.get_children():
			child.disabled = true
		_search_edit.editable = false
		for tab: Button in _tab_buttons:
			tab.disabled = true
		return
	picked.emit(str(sid), false)

func _confirm_one_way() -> void:
	if _confirming and Game.current_submap_id.is_empty() and station_unlocked(ONE_WAY_STATION):
		picked.emit(str(ONE_WAY_STATION), true)
	else:
		_cancel_confirmation()
		_populate()

func _cancel_confirmation() -> void:
	_confirming = false
	_confirm_row.hide()
	_search_edit.editable = true
	for tab: Button in _tab_buttons:
		tab.disabled = false

func _cancel_or_hide() -> void:
	if _confirming:
		_cancel_confirmation()
		_populate()
	else:
		hide()

func _on_visibility_changed() -> void:
	if visible:
		_populate()
	else:
		if _search_edit.has_focus():
			_search_edit.release_focus()
		_cancel_confirmation()

func _on_search_gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_search_edit.release_focus()
		_cancel_or_hide()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_cancel_or_hide()
		get_viewport().set_input_as_handled()
