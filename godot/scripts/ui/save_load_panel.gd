## 独立「留卷存档」/「启卷读档」界面（周天星盘 · 十枚玉璧旋轮风格，Demo UI #1）：
## 上半区：大画幅宽屏实景缩略图预览 + 三栏侠客根骨/江湖历练/驻足之地元数据 + 主操作按钮；
## 下半区：沿弧线排布的 10 枚青瓷玉璧档位盘（壹..玖 + 自），支持点击任意玉璧或左右拨转切换焦点。
## 严格保留公开契约：open(p_mode, notice) / set_pending_thumb(img) / save_provider / saved / loaded / closed / PLAYER_SLOT_IDS。
class_name SaveLoadPanel
extends Control

signal saved(slot: int)
signal loaded(slot: int)
signal closed

const SLOT_ROMANS := ["壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖", "自"]

## 护眼深水墨半透明全屏遮罩 + 下半区弧形星轨
class StarwheelSaveBackdrop:
	extends Control
	var is_save_mode: bool = true

	func _draw() -> void:
		var w := size.x
		var h := size.y
		draw_rect(Rect2(0, 0, w, h), Color(0.05, 0.08, 0.09, 0.62), true)
		draw_circle(Vector2(w * 0.5, h * 0.34), minf(w, h) * 0.45, Color(UITheme.SW_CELADON, 0.08))
		# 弧形玉璧轨道线（下半区）
		var arc_y := h - 74.0
		var pts := PackedVector2Array()
		var pts2 := PackedVector2Array()
		for i in range(41):
			var t := float(i) / 40.0
			var x := lerpf(40.0, w - 40.0, t)
			var u := (t - 0.5) * 2.0
			var y := (h - 210.0) + u * u * 136.0
			pts.append(Vector2(x, y))
			pts2.append(Vector2(x, y + 18.0))
		draw_polyline(pts, Color(UITheme.SW_BRASS, 0.58), 1.4, true)
		draw_polyline(pts2, Color(UITheme.SW_CELADON_DEEP, 0.55), 1.0, true)
		# 中央焦点指针三角
		var ptr_y := h - 224.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(w * 0.5, ptr_y + 12), Vector2(w * 0.5 - 8, ptr_y), Vector2(w * 0.5 + 8, ptr_y)
		]), UITheme.SW_CINNABAR if is_save_mode else UITheme.SW_BRASS_LIGHT)
		var _unused := arc_y

var mode: String = "save"
var load_only: bool = false
var save_provider: Callable = Callable()
var _pending_thumb: Image = null

var _backdrop: StarwheelSaveBackdrop
var _seal_label: Label
var _heading_label: Label
var _subheading_label: Label
var _mode_save_btn: Button
var _mode_load_btn: Button
var _notice_label: Label

var _preview_tex: TextureRect
var _preview_empty_lbl: Label
var _slot_seal_lbl: Label
var _slot_ribbon_lbl: Label
var _time_lbl: Label
var _chapter_lbl: Label
var _meta_col1: Label
var _meta_col2: Label
var _meta_col3: Label
var _action_btn: Button
var _delete_btn: Button
var _wheel_zone: Control

var _focus_idx: int = 0
var _pending_overwrite_slot: int = -1
var _pending_delete_slot: int = -1
var _built := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.make_sw_theme()
	_build()
	_built = true
	refresh()

func set_pending_thumb(img: Image) -> void:
	_pending_thumb = img

func open(p_mode: String = "save", notice: String = "") -> void:
	mode = "load" if load_only or p_mode == "load" else "save"
	_pending_overwrite_slot = -1
	_pending_delete_slot = -1
	if not _built:
		_build()
		_built = true
	# 读档模式若当前焦点为空槽，自动拨转至最近一个已有存档槽
	if mode == "load":
		var latest := SaveSystem.latest_player_slot()
		if latest > 0:
			var idx := SaveSystem.PLAYER_SLOT_IDS.find(latest)
			if idx >= 0:
				_focus_idx = idx
	refresh(notice)
	show()
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		hide()
		closed.emit()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_left"):
		_rotate_wheel(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		_rotate_wheel(1)
		get_viewport().set_input_as_handled()

# ---------------- 布局 ----------------

func _build() -> void:
	_backdrop = StarwheelSaveBackdrop.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	# 顶部栏（古宣胶囊底板，与深水墨遮罩区隔清晰）
	var top_bar_card := PanelContainer.new()
	top_bar_card.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar_card.offset_left = 36
	top_bar_card.offset_right = -36
	top_bar_card.offset_top = 14
	top_bar_card.offset_bottom = 72
	top_bar_card.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY_PURE, 0.94), UITheme.SW_BRASS, 1, 18, 6))
	add_child(top_bar_card)

	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 14)
	top_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	top_bar_card.add_child(top_bar)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(40, 40)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 4, 4))
	top_bar.add_child(seal)
	_seal_label = Label.new()
	_seal_label.text = "存"
	_seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_seal_label.add_theme_font_size_override("font_size", 18)
	_seal_label.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(_seal_label)

	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 1)
	top_bar.add_child(title_col)
	_heading_label = Label.new()
	_heading_label.text = "留卷存档"
	_heading_label.add_theme_font_size_override("font_size", 22)
	_heading_label.add_theme_color_override("font_color", UITheme.SW_INK)
	title_col.add_child(_heading_label)
	_subheading_label = Label.new()
	_subheading_label.text = "拨转十枚玉璧，择一卷落印留存当下江湖"
	_subheading_label.add_theme_font_size_override("font_size", 12)
	_subheading_label.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	title_col.add_child(_subheading_label)

	_notice_label = Label.new()
	_notice_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_label.add_theme_font_size_override("font_size", 14)
	_notice_label.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	_notice_label.visible = false
	top_bar.add_child(_notice_label)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(sp)

	var mode_pill := PanelContainer.new()
	mode_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY, 0.92), Color(UITheme.SW_BRASS, 0.50), 1, 6, 4))
	top_bar.add_child(mode_pill)
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 4)
	mode_pill.add_child(mode_row)
	_mode_save_btn = Button.new()
	_mode_save_btn.text = "留卷存档"
	_mode_save_btn.custom_minimum_size = Vector2(96, 32)
	_mode_save_btn.add_theme_font_size_override("font_size", 13)
	_mode_save_btn.pressed.connect(func():
		if load_only:
			return
		mode = "save"
		_pending_overwrite_slot = -1
		_pending_delete_slot = -1
		refresh())
	mode_row.add_child(_mode_save_btn)
	_mode_save_btn.visible = not load_only
	_mode_load_btn = Button.new()
	_mode_load_btn.text = "启卷读档"
	_mode_load_btn.custom_minimum_size = Vector2(96, 32)
	_mode_load_btn.add_theme_font_size_override("font_size", 13)
	_mode_load_btn.pressed.connect(func():
		mode = "load"
		_pending_overwrite_slot = -1
		_pending_delete_slot = -1
		refresh())
	mode_row.add_child(_mode_load_btn)

	var back_btn := Button.new()
	back_btn.text = "合卷返回 ✕"
	back_btn.custom_minimum_size = Vector2(114, 38)
	back_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(back_btn, "normal", 14, 6)
	back_btn.pressed.connect(func():
		hide()
		closed.emit())
	top_bar.add_child(back_btn)

	# 上半区：宋瓷双栏书卷卡（左栏固定 16:9 实景缩略图画框；右栏宽敞垂直元数据与操作按钮）
	var preview_card := PanelContainer.new()
	preview_card.set_anchors_preset(Control.PRESET_TOP_WIDE)
	preview_card.offset_left = 68
	preview_card.offset_right = -68
	preview_card.offset_top = 82
	preview_card.offset_bottom = -280
	preview_card.anchor_bottom = 1.0
	preview_card.clip_contents = true
	preview_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE, 0.96), Color(UITheme.SW_BRASS, 0.56), 1, 22, 18, 24, 6))
	add_child(preview_card)

	var card_hbox := HBoxContainer.new()
	card_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_hbox.add_theme_constant_override("separation", 24)
	card_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	preview_card.add_child(card_hbox)

	# 左栏：16:9 铜金边实景画框（580×326 固定比例视口，避免低分辨率缩略图被过度拉伸）
	var img_frame_wrap := CenterContainer.new()
	img_frame_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_hbox.add_child(img_frame_wrap)

	var img_frame := PanelContainer.new()
	img_frame.custom_minimum_size = Vector2(588, 334)
	img_frame.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(0.76, 0.82, 0.79, 1.0), UITheme.SW_BRASS, 2, 4, 4, 14, 3))
	img_frame_wrap.add_child(img_frame)

	var img_stage := Control.new()
	img_stage.custom_minimum_size = Vector2(580, 326)
	img_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	img_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	img_stage.clip_contents = true
	img_frame.add_child(img_stage)

	var bg_tint := ColorRect.new()
	bg_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_tint.color = Color(0.76, 0.82, 0.79, 1.0)
	img_stage.add_child(bg_tint)

	_preview_tex = TextureRect.new()
	_preview_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img_stage.add_child(_preview_tex)

	_preview_empty_lbl = Label.new()
	_preview_empty_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_preview_empty_lbl.text = "素卷未印 · 留白待书"
	_preview_empty_lbl.add_theme_font_size_override("font_size", 22)
	_preview_empty_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	img_stage.add_child(_preview_empty_lbl)

	# 右栏：宽敞垂直元数据栈 + 主操作按钮
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 12)
	card_hbox.add_child(right_col)

	# 顶部：朱砂档位印章 + 槽位标题 + 落印时间
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 12)
	head_row.alignment = BoxContainer.ALIGNMENT_CENTER
	right_col.add_child(head_row)

	var slot_seal := PanelContainer.new()
	slot_seal.custom_minimum_size = Vector2(44, 44)
	slot_seal.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 4, 4, 10, 2))
	head_row.add_child(slot_seal)
	_slot_seal_lbl = Label.new()
	_slot_seal_lbl.text = "壹"
	_slot_seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_slot_seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_slot_seal_lbl.add_theme_font_size_override("font_size", 20)
	_slot_seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	slot_seal.add_child(_slot_seal_lbl)

	var title_stack := VBoxContainer.new()
	title_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_stack.add_theme_constant_override("separation", 2)
	head_row.add_child(title_stack)

	_slot_ribbon_lbl = Label.new()
	_slot_ribbon_lbl.add_theme_font_size_override("font_size", 22)
	_slot_ribbon_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
	title_stack.add_child(_slot_ribbon_lbl)

	_time_lbl = Label.new()
	_time_lbl.add_theme_font_size_override("font_size", 13)
	_time_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	title_stack.add_child(_time_lbl)

	var ch_pill := PanelContainer.new()
	ch_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		UITheme.SW_CELADON_MIST, Color(0.769, 0.604, 0.322, 0.55), 1, 14, 6))
	head_row.add_child(ch_pill)
	_chapter_lbl = Label.new()
	_chapter_lbl.add_theme_font_size_override("font_size", 13)
	_chapter_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
	ch_pill.add_child(_chapter_lbl)

	# 中部：三块垂直信息卡（侠客根骨 / 江湖历练 / 财帛行踪）
	var meta_stack := VBoxContainer.new()
	meta_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	meta_stack.add_theme_constant_override("separation", 10)
	right_col.add_child(meta_stack)

	_meta_col1 = _make_meta_card(meta_stack, "侠客根骨 · 等级与资质")
	_meta_col2 = _make_meta_card(meta_stack, "江湖历练 · 难度与天书")
	_meta_col3 = _make_meta_card(meta_stack, "驻足之地 · 银两与品德")

	# 底部：刻卷保存 / 启卷载入 / 删卷按钮行
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	right_col.add_child(btn_row)

	_delete_btn = Button.new()
	_delete_btn.text = "删卷"
	_delete_btn.custom_minimum_size = Vector2(96, 44)
	_delete_btn.add_theme_font_size_override("font_size", 14)
	_delete_btn.pressed.connect(_on_delete_focused)
	btn_row.add_child(_delete_btn)

	_action_btn = Button.new()
	_action_btn.text = "刻卷保存"
	_action_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_action_btn.custom_minimum_size = Vector2(210, 46)
	_action_btn.add_theme_font_size_override("font_size", 16)
	_action_btn.pressed.connect(_on_execute_focused)
	btn_row.add_child(_action_btn)

	# 下半区：十玉盘弧线滚轮区
	var wheel_host := Control.new()
	wheel_host.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	wheel_host.offset_top = -268
	wheel_host.offset_bottom = 0
	add_child(wheel_host)

	var prev_btn := Button.new()
	prev_btn.text = "‹"
	prev_btn.position = Vector2(28, 108)
	prev_btn.custom_minimum_size = Vector2(44, 44)
	prev_btn.add_theme_font_size_override("font_size", 22)
	UITheme.style_sw_button(prev_btn, "normal", 8, 2)
	prev_btn.pressed.connect(func(): _rotate_wheel(-1))
	wheel_host.add_child(prev_btn)

	var next_btn := Button.new()
	next_btn.text = "›"
	next_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	next_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	next_btn.offset_right = -28
	next_btn.offset_top = 108
	next_btn.custom_minimum_size = Vector2(44, 44)
	next_btn.add_theme_font_size_override("font_size", 22)
	UITheme.style_sw_button(next_btn, "normal", 8, 2)
	next_btn.pressed.connect(func(): _rotate_wheel(1))
	wheel_host.add_child(next_btn)

	_wheel_zone = HBoxContainer.new()
	(_wheel_zone as HBoxContainer).set_anchors_preset(Control.PRESET_FULL_RECT)
	(_wheel_zone as HBoxContainer).offset_left = 86
	(_wheel_zone as HBoxContainer).offset_right = -86
	(_wheel_zone as HBoxContainer).offset_top = 26
	(_wheel_zone as HBoxContainer).offset_bottom = -14
	(_wheel_zone as HBoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER
	(_wheel_zone as HBoxContainer).add_theme_constant_override("separation", 14)
	wheel_host.add_child(_wheel_zone)
	if MobileUI.active:
		MobileUI.protect_edges(self)
		_subheading_label.hide()
		MobileUI.readable(top_bar, MobileUI.size_for(23, 19), 54)
		MobileUI.readable(right_col, MobileUI.size_for(23, 19), 64)
		_action_btn.add_theme_font_size_override("font_size", MobileUI.size_for(25, 22))
		top_bar_card.offset_bottom = 90
		preview_card.offset_top = 104
		preview_card.offset_bottom = -240
		wheel_host.offset_top = -232
		prev_btn.custom_minimum_size = Vector2(64, 64)
		next_btn.custom_minimum_size = Vector2(64, 64)

func _make_meta_card(parent: VBoxContainer, cap_txt: String) -> Label:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.90), Color(UITheme.SW_BRASS, 0.36), 1, 14, 10, 12, 1))
	parent.add_child(card)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 3)
	card.add_child(vb)
	var cap := Label.new()
	cap.text = cap_txt
	cap.add_theme_font_size_override("font_size", 12)
	cap.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	vb.add_child(cap)
	var val := Label.new()
	val.clip_text = true
	val.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	val.add_theme_font_size_override("font_size", 15)
	val.add_theme_color_override("font_color", UITheme.SW_INK)
	vb.add_child(val)
	return val

func _rotate_wheel(step: int) -> void:
	var total := SaveSystem.PLAYER_SLOT_IDS.size()
	if total <= 0:
		return
	_focus_idx = ((_focus_idx + step) % total + total) % total
	_pending_overwrite_slot = -1
	_pending_delete_slot = -1
	refresh()

func refresh(notice: String = "") -> void:
	if _wheel_zone == null:
		return
	var is_save := mode == "save"
	if _backdrop != null:
		_backdrop.is_save_mode = is_save
		_backdrop.queue_redraw()
	_seal_label.text = "存" if is_save else "读"
	_heading_label.text = "留卷存档" if is_save else "启卷读档"
	_subheading_label.text = "拨转十枚玉璧，择一卷落印留存当下江湖" if is_save else "拨转十枚玉璧，启封过往江湖卷轴"
	UITheme.style_sw_button(_mode_save_btn, "cinnabar" if is_save else "normal", 14, 5)
	UITheme.style_sw_button(_mode_load_btn, "ink" if not is_save else "normal", 14, 5)

	if not notice.is_empty():
		_notice_label.text = notice
		_notice_label.visible = true
	else:
		_notice_label.visible = false

	_focus_idx = clampi(_focus_idx, 0, SaveSystem.PLAYER_SLOT_IDS.size() - 1)
	var focused_slot: int = int(SaveSystem.PLAYER_SLOT_IDS[_focus_idx])
	var meta: Dictionary = SaveSystem.get_slot_summary(focused_slot)
	var exists: bool = bool(meta.get("exists", false))
	var title_txt: String = String(meta.get("slot_title", SaveSystem.slot_title(focused_slot)))
	var roman: String = String(SLOT_ROMANS[_focus_idx]) if _focus_idx < SLOT_ROMANS.size() else str(_focus_idx + 1)
	if _slot_seal_lbl != null:
		_slot_seal_lbl.text = roman

	if exists:
		var thumb: Texture2D = SaveSystem.load_slot_thumb(focused_slot)
		if thumb != null:
			_preview_tex.texture = thumb
			_preview_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if thumb.get_width() < 400 else TextureRect.STRETCH_KEEP_ASPECT_COVERED
			_preview_empty_lbl.visible = false
		else:
			var hid: String = String(meta.get("head_id", ""))
			var htex: Texture2D = AssetLoader.load_first(PackedStringArray(["portraits/head/%s.png" % hid])) if hid != "" else null
			_preview_tex.texture = htex
			_preview_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			_preview_empty_lbl.visible = htex == null
		_slot_ribbon_lbl.text = "%s · %s" % [roman, title_txt]
		_time_lbl.text = "落印时间：%s" % String(meta.get("time_text", "—"))
		_chapter_lbl.text = "%s (%d,%d)" % [String(meta.get("scene_name", "大地图")), int(meta.get("x", 0)), int(meta.get("y", 0))]
		_meta_col1.text = "主角 %s  Lv.%d  ·  资质 %d  ·  %s" % [
			String(meta.get("hero_name", "陆离")), int(meta.get("level", 1)),
			int(meta.get("iq", 50)), String(meta.get("mp_type_label", "调和"))]
		_meta_col2.text = "%s / %s  ·  天书 %d 部  ·  队伍 %d 人" % [
			String(meta.get("difficulty", "入门")), String(meta.get("mode", "普通")),
			int(meta.get("tianshu", 0)), int(meta.get("party_count", 1))]
		_meta_col3.text = "%s  ·  银两 %d  ·  正邪 %d" % [
			String(meta.get("scene_name", "大地图")), int(meta.get("gold", 0)), int(meta.get("morality", 50))]
	else:
		_preview_tex.texture = null
		_preview_empty_lbl.visible = true
		_slot_ribbon_lbl.text = "%s · %s（空卷）" % [roman, title_txt]
		_time_lbl.text = "尚无落印记录"
		_chapter_lbl.text = "未落印"
		_meta_col1.text = "尚无侠客记录"
		_meta_col2.text = "可选择此玉璧写入新档" if is_save else "此玉璧暂无存档"
		_meta_col3.text = "—"

	var is_overwriting: bool = is_save and _pending_overwrite_slot == focused_slot
	var is_deleting: bool = _pending_delete_slot == focused_slot
	if is_save:
		_action_btn.disabled = false
		_action_btn.text = "确认覆盖 %s" % title_txt if is_overwriting else "刻卷保存 · %s" % title_txt
		UITheme.style_sw_button(_action_btn, "cinnabar", 18, 8)
	else:
		_action_btn.disabled = not exists
		_action_btn.text = "启卷载入 · %s" % title_txt if exists else "空卷不可读"
		UITheme.style_sw_button(_action_btn, "ink" if exists else "normal", 18, 8)

	_delete_btn.visible = exists and not load_only
	_delete_btn.text = "确认删除?" if is_deleting else "删卷"
	UITheme.style_sw_button(_delete_btn, "cinnabar" if is_deleting else "normal", 12, 6)

	for c in _wheel_zone.get_children():
		c.queue_free()

	for i in SaveSystem.PLAYER_SLOT_IDS.size():
		var slot := int(SaveSystem.PLAYER_SLOT_IDS[i])
		_add_jade_disc(i, slot)

func _add_jade_disc(idx: int, slot: int) -> void:
	var meta: Dictionary = SaveSystem.get_slot_summary(slot)
	var exists := bool(meta.get("exists", false))
	var is_focus := idx == _focus_idx
	var r_txt: String = String(SLOT_ROMANS[idx]) if idx < SLOT_ROMANS.size() else str(idx + 1)
	var title_txt := SaveSystem.slot_title(slot)

	# 沿弧线产生轻微高度起伏，贴合十玉盘滚轮效果
	var rel := float(idx - _focus_idx)
	var drop := clampf(absf(rel) * 9.0, 0.0, 38.0)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 5)
	_wheel_zone.add_child(col)

	var pad_top := Control.new()
	pad_top.custom_minimum_size = Vector2(0, drop)
	col.add_child(pad_top)

	var disc_sz := 102.0 if is_focus else 82.0
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(disc_sz, disc_sz)
	btn.add_theme_stylebox_override("normal", UITheme.sw_disc_style(is_focus, false, exists))
	btn.add_theme_stylebox_override("hover", UITheme.sw_disc_style(is_focus, true, exists))
	btn.add_theme_stylebox_override("pressed", UITheme.sw_disc_style(true, true, exists))
	btn.pressed.connect(func():
		_focus_idx = idx
		_pending_overwrite_slot = -1
		_pending_delete_slot = -1
		refresh())
	col.add_child(btn)

	var inner := VBoxContainer.new()
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", 2)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(inner)

	var r_lbl := Label.new()
	r_lbl.text = r_txt
	r_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	r_lbl.add_theme_font_size_override("font_size", (26 if is_focus else 22) if MobileUI.active else (24 if is_focus else 18))
	r_lbl.add_theme_color_override("font_color", UITheme.SW_CINNABAR if is_focus else (UITheme.SW_INK if exists else UITheme.SW_INK_MUTED))
	r_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(r_lbl)

	var nm_lbl := Label.new()
	nm_lbl.text = String(meta.get("hero_name", title_txt)) if exists else title_txt
	nm_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm_lbl.clip_text = true
	nm_lbl.add_theme_font_size_override("font_size", 11)
	nm_lbl.add_theme_color_override("font_color", UITheme.SW_INK_SOFT if exists else UITheme.SW_INK_MUTED)
	nm_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(nm_lbl)
	if MobileUI.active:
		nm_lbl.add_theme_font_size_override("font_size", MobileUI.size_for(21, 18))

	var cap := Label.new()
	cap.text = "Lv.%d" % int(meta.get("level", 1)) if exists else "空"
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_font_size_override("font_size", 11)
	cap.add_theme_color_override("font_color", UITheme.SW_BRASS_LIGHT if is_focus else Color(UITheme.SW_IVORY, 0.86))
	col.add_child(cap)
	if MobileUI.active:
		cap.add_theme_font_size_override("font_size", MobileUI.size_for(20, 17))

func _on_execute_focused() -> void:
	var slot := int(SaveSystem.PLAYER_SLOT_IDS[_focus_idx])
	var exists := SaveSystem.has_slot(slot)
	_on_card_clicked(slot, exists)

func _on_delete_focused() -> void:
	var slot := int(SaveSystem.PLAYER_SLOT_IDS[_focus_idx])
	if SaveSystem.has_slot(slot):
		_on_delete(slot)

func _on_card_clicked(slot: int, exists: bool) -> void:
	_pending_delete_slot = -1
	if mode == "save":
		if exists and _pending_overwrite_slot != slot:
			_pending_overwrite_slot = slot
			refresh("再次点击「确认覆盖 %s」将覆写原有卷轴" % SaveSystem.slot_title(slot))
			return
		_pending_overwrite_slot = -1
		if not save_provider.is_valid():
			refresh("当前界面不支持保存进度")
			return
		var payload_v: Variant = save_provider.call()
		if not (payload_v is Dictionary) or (payload_v as Dictionary).is_empty():
			refresh("采集进度失败，未写入存档")
			return
		if SaveSystem.save_slot(slot, payload_v as Dictionary):
			if _pending_thumb != null:
				SaveSystem.save_slot_thumb(slot, _pending_thumb)
			saved.emit(slot)
			refresh("已落印留卷至「%s」！" % SaveSystem.slot_title(slot))
		else:
			refresh("写入「%s」失败" % SaveSystem.slot_title(slot))
	else:
		if not exists:
			return
		var payload := SaveSystem.load_slot(slot)
		if payload.is_empty():
			refresh("「%s」存档为空或已损坏" % SaveSystem.slot_title(slot))
			return
		hide()
		loaded.emit(slot)
		Game.apply_save_payload(payload, true)

func _on_delete(slot: int) -> void:
	if load_only:
		return
	_pending_overwrite_slot = -1
	if _pending_delete_slot != slot:
		_pending_delete_slot = slot
		refresh("再次点击「确认删除?」将永久抹除「%s」" % SaveSystem.slot_title(slot))
		return
	_pending_delete_slot = -1
	if SaveSystem.delete_slot(slot):
		refresh("已抹除「%s」" % SaveSystem.slot_title(slot))
	else:
		refresh("删除「%s」失败" % SaveSystem.slot_title(slot))
