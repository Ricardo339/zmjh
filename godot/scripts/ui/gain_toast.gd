## 物品/武功/属性获得提示条（周天星盘 · 宋瓷天青月白风格）。
## 居中顶部浮现，展示朱砂印章徽记、可选物品图标与主提示文案；支持点击或按 Space/Enter 快跳过。
class_name GainToast
extends Control

signal dismissed

var _banner: PanelContainer
var _seal_panel: PanelContainer
var _seal_label: Label
var _icon_rect: TextureRect
var _title_label: Label
var _showing: bool = false
var _dismiss_requested: bool = false
var _tween: Tween = null
var _summary_panel: PanelContainer = null
var _summary_list: VBoxContainer = null
var _summary_scroll: ScrollContainer = null
var _summary_hint: Label = null
var _summary_showing: bool = false
var _summary_dismiss_requested: bool = false
var _summary_tween: Tween = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UITheme.make_sw_theme()
	_build()
	visible = false
	set_process_input(true)

func _build() -> void:
	_banner = PanelContainer.new()
	_banner.anchor_left = 0.5
	_banner.anchor_right = 0.5
	_banner.anchor_top = 0.0
	_banner.anchor_bottom = 0.0
	_banner.offset_left = -230.0
	_banner.offset_right = 230.0
	_banner.offset_top = 64.0
	_banner.offset_bottom = 140.0
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.custom_minimum_size = Vector2(440.0, 92.0) if MobileUI.active else Vector2(360.0, 76.0)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_theme_stylebox_override("panel", _banner_style(UITheme.SW_BRASS))
	add_child(_banner)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(row)

	_seal_panel = _make_seal_badge("物", Vector2(46.0, 46.0) if MobileUI.active else Vector2(38.0, 38.0), MobileUI.size_for(23, 20) if MobileUI.active else 18, 8, 6, 4)
	_seal_label = _seal_panel.get_child(0) as Label
	row.add_child(_seal_panel)

	_icon_rect = TextureRect.new()
	_icon_rect.custom_minimum_size = Vector2(44.0, 44.0)
	_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_rect.visible = false
	row.add_child(_icon_rect)

	_title_label = Label.new()
	_title_label.text = ""
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title_label.add_theme_font_size_override("font_size", MobileUI.size_for(26, 22) if MobileUI.active else 20)
	_title_label.add_theme_color_override("font_color", UITheme.SW_INK)
	_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_title_label)

	_summary_panel = PanelContainer.new()
	_summary_panel.anchor_left = 0.5
	_summary_panel.anchor_right = 0.5
	_summary_panel.anchor_top = 0.0
	_summary_panel.anchor_bottom = 0.0
	_summary_panel.offset_left = -240.0
	_summary_panel.offset_right = 240.0
	_summary_panel.offset_top = 58.0
	_summary_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_summary_panel.custom_minimum_size = Vector2(float(MobileUI.size_for(680, 580)) if MobileUI.active else 480.0, 0.0)
	_summary_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary_panel.visible = false
	_summary_panel.add_theme_stylebox_override("panel", _banner_style(UITheme.SW_BRASS))
	add_child(_summary_panel)

	var summary_vbox: VBoxContainer = VBoxContainer.new()
	summary_vbox.add_theme_constant_override("separation", 8)
	summary_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary_panel.add_child(summary_vbox)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary_vbox.add_child(header)

	var header_seal: PanelContainer = _make_seal_badge("获", Vector2(26.0, 26.0), 14, 6, 4, 2)
	header.add_child(header_seal)

	var header_title: Label = Label.new()
	header_title.text = "跳过期间变动"
	header_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header_title.add_theme_font_size_override("font_size", MobileUI.size_for(26, 22) if MobileUI.active else 20)
	header_title.add_theme_color_override("font_color", UITheme.SW_INK)
	header_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(header_title)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(spacer)

	_summary_hint = Label.new()
	_summary_hint.text = "轻触关闭" if MobileUI.active else "空格 / 点击关闭"
	_summary_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_summary_hint.add_theme_font_size_override("font_size", MobileUI.size_for(20, 17) if MobileUI.active else 13)
	_summary_hint.add_theme_color_override("font_color", Color(UITheme.SW_INK.r, UITheme.SW_INK.g, UITheme.SW_INK.b, 0.65))
	_summary_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(_summary_hint)

	var divider: ColorRect = ColorRect.new()
	divider.custom_minimum_size = Vector2(0.0, 1.0)
	divider.color = Color(UITheme.SW_BRASS.r, UITheme.SW_BRASS.g, UITheme.SW_BRASS.b, 0.6)
	divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	summary_vbox.add_child(divider)

	_summary_scroll = ScrollContainer.new()
	_summary_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_summary_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_summary_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if MobileUI.active:
		MobileUI.touch_scroll(_summary_scroll)
	summary_vbox.add_child(_summary_scroll)
	_summary_list = VBoxContainer.new()
	_summary_list.add_theme_constant_override("separation", 6)
	_summary_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_scroll.add_child(_summary_list)
	_summary_list.minimum_size_changed.connect(func() -> void: _resize_summary.call_deferred())
	resized.connect(func() -> void: _resize_summary.call_deferred())

func _resize_summary() -> void:
	if not _summary_showing or _summary_scroll == null or not is_inside_tree():
		return
	var content_height: float = _summary_list.get_combined_minimum_size().y
	var max_height: float = maxf(28.0, minf(420.0, size.y - 165.0))
	_summary_scroll.custom_minimum_size.y = minf(content_height, max_height)
	if MobileUI.active:
		_summary_hint.text = "滑动查看 · 轻触关闭" if content_height > max_height else "轻触关闭"
	else:
		_summary_hint.text = "滚动查看 · 空格关闭" if content_height > max_height else "空格 / 点击关闭"
	_summary_panel.reset_size()
	_summary_panel.pivot_offset = _summary_panel.size * 0.5

func _summary_needs_scroll() -> bool:
	return _summary_list.get_combined_minimum_size().y > _summary_scroll.custom_minimum_size.y + 1.0

func _make_seal_badge(seal_text: String, box_size: Vector2, font_sz: int, corner_r: int, pad_x: int = 4, pad_y: int = 2) -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = box_size
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ssb: StyleBoxFlat = StyleBoxFlat.new()
	ssb.bg_color = UITheme.SW_CINNABAR
	ssb.border_color = UITheme.SW_BRASS_LIGHT
	ssb.set_border_width_all(1)
	ssb.set_corner_radius_all(corner_r)
	ssb.content_margin_left = pad_x
	ssb.content_margin_right = pad_x
	ssb.content_margin_top = pad_y
	ssb.content_margin_bottom = pad_y
	panel.add_theme_stylebox_override("panel", ssb)

	var lbl: Label = Label.new()
	lbl.text = seal_text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", font_sz)
	lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lbl)
	return panel

func _populate_summary(entries: Array) -> void:
	if _summary_list == null:
		return
	while _summary_list.get_child_count() > 0:
		var old_child: Node = _summary_list.get_child(0)
		_summary_list.remove_child(old_child)
		old_child.queue_free()

	for raw_entry: Variant in entries:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry
		var text: String = String(entry.get("text", ""))
		var icon_rel: String = String(entry.get("icon_rel", ""))
		var seal_text: String = String(entry.get("seal", "物"))
		if seal_text.is_empty():
			seal_text = "物"

		var row_box: HBoxContainer = HBoxContainer.new()
		row_box.add_theme_constant_override("separation", 10)
		row_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_summary_list.add_child(row_box)

		var badge: PanelContainer = _make_seal_badge(seal_text, Vector2(34.0, 34.0) if MobileUI.active else Vector2(26.0, 26.0), MobileUI.size_for(19, 16) if MobileUI.active else 14, 6, 4, 2)
		row_box.add_child(badge)

		if not icon_rel.is_empty():
			var icon_tex: Texture2D = AssetLoader.load_texture(icon_rel)
			if icon_tex != null:
				var icon_rect: TextureRect = TextureRect.new()
				icon_rect.custom_minimum_size = Vector2(26.0, 26.0)
				icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				icon_rect.texture = icon_tex
				icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
				row_box.add_child(icon_rect)

		var item_lbl: Label = Label.new()
		item_lbl.text = text
		item_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		item_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		item_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item_lbl.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19) if MobileUI.active else 18)
		item_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
		item_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row_box.add_child(item_lbl)

static func _banner_style(accent: Color) -> StyleBoxFlat:
	var bg: Color = Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.97)
	return UITheme.sw_card_style(bg, accent, 2, 22, 14, 18, 6)

func is_open() -> bool:
	return _showing

func _input(event: InputEvent) -> void:
	if (not _showing and not _summary_showing) or not visible:
		return
	var skip: bool = false
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if _summary_showing and _summary_needs_scroll() and _summary_scroll.get_global_rect().has_point(mb.position):
				return
			skip = true
	elif event is InputEventKey:
		var ek: InputEventKey = event
		if ek.pressed and not ek.echo:
			var kc: int = int(ek.keycode)
			if kc == KEY_SPACE or kc == KEY_ENTER or kc == KEY_KP_ENTER:
				skip = true
	if skip:
		if _summary_showing:
			dismiss_summary()
		if _showing:
			_dismiss_requested = true
			dismissed.emit()
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.set_input_as_handled()

func dismiss_summary() -> void:
	if _summary_tween != null and _summary_tween.is_valid():
		_summary_tween.kill()
	_summary_tween = null
	_summary_showing = false
	_summary_dismiss_requested = true
	if _summary_panel != null:
		_summary_panel.visible = false
	visible = _showing

func _finish_summary() -> void:
	if _summary_panel != null:
		_summary_panel.visible = false
	_summary_showing = false
	visible = _showing
	_summary_tween = null

func _prepare_summary_show(entries: Array) -> void:
	if _summary_tween != null and _summary_tween.is_valid():
		_summary_tween.kill()
	_summary_tween = null
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	_showing = false
	if _banner != null:
		_banner.visible = false
	_populate_summary(entries)
	_summary_showing = true
	_summary_dismiss_requested = false
	visible = true
	_summary_panel.visible = true
	_summary_panel.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_summary_panel.scale = Vector2(0.94, 0.94)
	_summary_scroll.scroll_vertical = 0
	_resize_summary()

func show_summary(entries: Array) -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree() or entries.is_empty():
		return
	_prepare_summary_show(entries)
	_summary_tween = create_tween()
	_summary_tween.tween_property(_summary_panel, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_summary_tween.parallel().tween_property(_summary_panel, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_summary_tween.tween_callback(func() -> void:
		if _summary_showing and not _summary_needs_scroll():
			_summary_tween = create_tween()
			_summary_tween.tween_interval(3.8)
			_summary_tween.tween_property(_summary_panel, "modulate:a", 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			_summary_tween.tween_callback(_finish_summary))

func show_summary_and_wait(entries: Array, max_hold: float = 2.2) -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree() or entries.is_empty():
		return
	_prepare_summary_show(entries)
	_summary_tween = create_tween()
	_summary_tween.tween_property(_summary_panel, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_summary_tween.parallel().tween_property(_summary_panel, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var elapsed: float = 0.0
	while not _summary_dismiss_requested and _summary_showing and (elapsed < max_hold or _summary_needs_scroll()) and is_inside_tree():
		await get_tree().process_frame
		elapsed += get_process_delta_time()

	if is_inside_tree() and not _summary_dismiss_requested and _summary_panel.visible:
		_summary_tween = create_tween()
		_summary_tween.tween_property(_summary_panel, "modulate:a", 0.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		var fade_elapsed := 0.0
		while not _summary_dismiss_requested and is_inside_tree() and fade_elapsed < 0.14:
			await get_tree().process_frame
			fade_elapsed += get_process_delta_time()

	_finish_summary()

func show_toast(title: String, icon_rel: String = "", seal: String = "物", accent: Color = UITheme.SW_BRASS) -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	dismiss_summary()
	if _tween != null and _tween.is_valid():
		_tween.kill()
		_tween = null
	_showing = true
	_dismiss_requested = false
	_banner.visible = true
	_title_label.text = title
	_seal_label.text = seal if not seal.is_empty() else "物"
	_banner.add_theme_stylebox_override("panel", _banner_style(accent))
	var tex: Texture2D = null
	if not icon_rel.is_empty():
		tex = AssetLoader.load_texture(icon_rel)
	_icon_rect.texture = tex
	_icon_rect.visible = tex != null

	visible = true
	_banner.modulate = Color(1.0, 1.0, 1.0, 0.0)
	_banner.scale = Vector2(0.94, 0.94)
	_banner.reset_size()
	_banner.pivot_offset = _banner.size * 0.5

	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(_banner, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_banner, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await _tween.finished

	var elapsed: float = 0.0
	var hold_secs: float = 1.05
	while not _dismiss_requested and elapsed < hold_secs and is_inside_tree():
		await get_tree().process_frame
		elapsed += get_process_delta_time()

	if is_inside_tree():
		_tween = create_tween()
		_tween.tween_property(_banner, "modulate:a", 0.0, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await _tween.finished

	_showing = false
	visible = false
	_tween = null
