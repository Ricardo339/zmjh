## 对白框：上下交替双卡布局 + 全员 1:1 正方形头像 + 说完即清 + 逐句按键/点击推进。
##
## 纯显示层：每句的 text / speaker / head / hero_head / flag / pid 由 EventGameplay 按原版 say()
## 的取名与立绘规则解析好后传入（src: dream_v2_zh.lua:34698-34832）。flag == 2 是原版旁白式排版：
## 不显示名牌、不画头像。
##
## 版式：
## - 上卡（y = 40..272）左头像右正文；下卡（vp.y-272..vp.y-40）左正文右头像；
## - 中央约 356px（1600x900）像素舞台完全留空透出地图与角色站位；
## - 同一时刻最多只显示当前说话的一张卡片，切换/旁白/结束立即隐藏另一张并清空头像纹理；
## - 头像优先加载 1:1 统一规格的 portraits/head/%s.png，缺失时以中心裁切模式兜底 body 图，
##   保证所有角色在 176x176 宋瓷铜金框内视觉大小 100% 一致。
class_name DialogueBox
extends Control

const DialogueTextParser := preload("res://scripts/ui/dialogue_text_parser.gd")

signal finished
signal skip_requested

const CARD_MAX_WIDTH: float = 1040.0
const CARD_HEIGHT: float = 232.0
const CARD_MARGIN_X: float = 160.0
const TOP_CARD_X: float = 64.0
const TOP_CARD_Y: float = 42.0
const BOTTOM_CARD_MARGIN_X: float = 64.0
const BOTTOM_CARD_MARGIN: float = 42.0
const NARRATION_MAX_WIDTH: float = 1100.0
const NARRATION_MARGIN_X: float = 140.0
const NARRATION_HEIGHT: float = 192.0
const PORTRAIT_SIZE: float = 176.0
const HISTORY_MAX: int = 150

static var _session_history: Array[Dictionary] = []

static func clear_history() -> void:
	_session_history.clear()

static func get_history() -> Array[Dictionary]:
	return _session_history.duplicate(true)

var _top_card: PanelContainer
var _bottom_card: PanelContainer
var _narration_card: PanelContainer
var _top_refs: Dictionary = {}
var _bottom_refs: Dictionary = {}
var _narration_refs: Dictionary = {}
var _narration_tween: Tween = null

## 指向当前激活卡片的控件引用（兼容外部查询 _panel / _text 等字段）
var _panel: PanelContainer
var _name_plate: PanelContainer
var _speaker: Label
var _text: RichTextLabel
var _hint: Label
var _history_btn: Button
var _skip_btn: Button

var _history_overlay: Control
var _history_scroll: ScrollContainer
var _history_list: VBoxContainer
var _history_count_label: Label
var _history_open: bool = false

var _lines: Array = []
var _index: int = 0
var _open: bool = false

## 上下交替状态机：记录上一位说话人标识、位置与 flag，切换即清另一张卡。
var _active_pos: String = ""
var _last_speaker_key: String = ""
var _last_speaker_pos: String = ""
var _last_speaker_flag: int = -1

## 当前句按 `Ｐ` 切分后的分页结果与安全打字机状态
var _pages: Array[Dictionary] = []
var _page_idx: int = 0
var _typing: bool = false
var _char_idx: int = 0
var _char_timer: float = 0.0
var _cur_delays: PackedFloat32Array = PackedFloat32Array()

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.make_sw_theme()
	_build()
	resized.connect(_relayout)
	visible = false

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.09, 0.10, 0.20)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	_top_refs = _create_card(true)
	_top_card = _top_refs["panel"] as PanelContainer
	_top_card.name = "TopDialogueCard"
	add_child(_top_card)

	_bottom_refs = _create_card(false)
	_bottom_card = _bottom_refs["panel"] as PanelContainer
	_bottom_card.name = "BottomDialogueCard"
	add_child(_bottom_card)

	_narration_refs = _create_narration_card()
	_narration_card = _narration_refs["panel"] as PanelContainer
	_narration_card.name = "NarrationDialogueCard"
	add_child(_narration_card)

	_bind_active_refs(_bottom_refs)
	_clear_card(_top_refs)
	_clear_card(_bottom_refs)
	_clear_narration_card()
	_build_history_overlay()
	if MobileUI.active:
		MobileUI.protect_edges(self)
		for refs: Dictionary in [_top_refs, _bottom_refs, _narration_refs]:
			MobileUI.readable(refs.panel, MobileUI.size_for(20, 18), MobileUI.size_for(52, 44))
			refs.history_btn.text = "历史"
			for key in ["normal_font_size", "bold_font_size"]:
				refs.text.add_theme_font_size_override(key, MobileUI.size_for(36, 28))

func _create_card(is_top: bool) -> Dictionary:
	var card := PanelContainer.new()
	card.anchor_left = 0.0
	card.anchor_right = 0.0
	card.anchor_top = 0.0
	card.anchor_bottom = 0.0
	card.grow_horizontal = Control.GROW_DIRECTION_END
	card.grow_vertical = Control.GROW_DIRECTION_END
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.visible = false
	var panel_bg: Color = Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.96)
	var sb: StyleBoxFlat = UITheme.sw_card_style(panel_bg, UITheme.SW_BRASS, 2, 20, 10, 18, 8)
	card.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 20)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(hbox)

	# 头像 + 姓名条容器（176x176 宋瓷铜金框 + 28px 姓名条 = 208px，严丝合缝放入 232px 卡片内）
	var portrait_wrap := VBoxContainer.new()
	portrait_wrap.add_theme_constant_override("separation", 4)
	portrait_wrap.alignment = BoxContainer.ALIGNMENT_CENTER
	portrait_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var portrait_frame := PanelContainer.new()
	portrait_frame.custom_minimum_size = Vector2(PORTRAIT_SIZE, PORTRAIT_SIZE)
	portrait_frame.clip_contents = true
	portrait_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	portrait_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pframe_sb: StyleBoxFlat = UITheme.sw_card_style(
		Color(UITheme.SW_IVORY.r, UITheme.SW_IVORY.g, UITheme.SW_IVORY.b, 0.95), UITheme.SW_BRASS, 2, 3, 3, 12, 3
	)
	portrait_frame.add_theme_stylebox_override("panel", pframe_sb)
	portrait_wrap.add_child(portrait_frame)

	var portrait_rect := TextureRect.new()
	portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	portrait_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	portrait_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_frame.add_child(portrait_rect)

	var name_plate := PanelContainer.new()
	name_plate.custom_minimum_size = Vector2(PORTRAIT_SIZE, 28)
	name_plate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	name_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_wrap.add_child(name_plate)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_plate.add_child(name_row)

	var speaker_lbl := Label.new()
	speaker_lbl.add_theme_font_size_override("font_size", 15)
	speaker_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	speaker_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(speaker_lbl)

	var role_sub_lbl := Label.new()
	role_sub_lbl.add_theme_font_size_override("font_size", 11)
	role_sub_lbl.add_theme_color_override("font_color", Color(0.98, 0.93, 0.78, 0.92))
	role_sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(role_sub_lbl)

	# 对白正文 + 底栏工具条容器
	var text_col := VBoxContainer.new()
	text_col.add_theme_constant_override("separation", 8)
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.scroll_active = true
	rtl.scroll_following = true
	rtl.fit_content = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rtl.mouse_filter = Control.MOUSE_FILTER_PASS
	rtl.add_theme_font_size_override("normal_font_size", 23)
	rtl.add_theme_font_size_override("bold_font_size", 23)
	rtl.add_theme_constant_override("line_separation", 5)
	rtl.add_theme_color_override("default_color", UITheme.SW_INK)
	rtl.gui_input.connect(_on_text_gui_input)
	_style_text_scrollbar_for(rtl)
	text_col.add_child(rtl)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(footer)

	var hist_btn := Button.new()
	hist_btn.text = "历史(L)"
	hist_btn.focus_mode = Control.FOCUS_NONE
	hist_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	hist_btn.add_theme_font_size_override("font_size", 12)
	UITheme.style_sw_button(hist_btn, "normal", 10, 4)
	hist_btn.pressed.connect(toggle_history)
	footer.add_child(hist_btn)

	var skip_btn := Button.new()
	skip_btn.text = "跳过演出 ▶▶"
	skip_btn.focus_mode = Control.FOCUS_NONE
	skip_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	skip_btn.add_theme_font_size_override("font_size", 12)
	UITheme.style_sw_button(skip_btn, "celadon", 10, 4)
	skip_btn.pressed.connect(_on_skip_pressed)
	footer.add_child(skip_btn)

	var hint_lbl := Label.new()
	hint_lbl.text = "空格 / 点击继续"
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_lbl.add_theme_font_size_override("font_size", 12)
	hint_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(hint_lbl)

	if is_top:
		hbox.add_child(portrait_wrap)
		hbox.add_child(text_col)
	else:
		hbox.add_child(text_col)
		hbox.add_child(portrait_wrap)

	return {
		"panel": card,
		"portrait_wrap": portrait_wrap,
		"portrait_frame": portrait_frame,
		"portrait": portrait_rect,
		"name_plate": name_plate,
		"speaker": speaker_lbl,
		"role_sub": role_sub_lbl,
		"text": rtl,
		"hint": hint_lbl,
		"history_btn": hist_btn,
		"skip_btn": skip_btn,
	}

func _create_narration_card() -> Dictionary:
	var card := PanelContainer.new()
	card.anchor_left = 0.0
	card.anchor_right = 0.0
	card.anchor_top = 0.0
	card.anchor_bottom = 0.0
	card.grow_horizontal = Control.GROW_DIRECTION_END
	card.grow_vertical = Control.GROW_DIRECTION_END
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.065, 0.095, 0.115, 0.88)
	sb.border_color = UITheme.SW_BRASS
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.border_width_left = 0
	sb.border_width_right = 0
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 36
	sb.content_margin_right = 36
	sb.content_margin_top = 18
	sb.content_margin_bottom = 12
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.44)
	sb.shadow_offset = Vector2(0, 6)
	sb.shadow_size = 10
	card.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(col)

	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.scroll_active = true
	rtl.scroll_following = true
	rtl.fit_content = false
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rtl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rtl.mouse_filter = Control.MOUSE_FILTER_PASS
	rtl.add_theme_font_size_override("normal_font_size", 24)
	rtl.add_theme_font_size_override("bold_font_size", 24)
	rtl.add_theme_constant_override("line_separation", 6)
	rtl.add_theme_color_override("default_color", Color(0.95, 0.90, 0.74))
	rtl.gui_input.connect(_on_text_gui_input)
	_style_text_scrollbar_for(rtl)
	col.add_child(rtl)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(footer)

	var hist_btn := Button.new()
	hist_btn.text = "历史(L)"
	hist_btn.focus_mode = Control.FOCUS_NONE
	hist_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	hist_btn.add_theme_font_size_override("font_size", 12)
	UITheme.style_sw_button(hist_btn, "normal", 10, 4)
	hist_btn.pressed.connect(toggle_history)
	footer.add_child(hist_btn)

	var skip_btn := Button.new()
	skip_btn.text = "跳过演出 ▶▶"
	skip_btn.focus_mode = Control.FOCUS_NONE
	skip_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	skip_btn.add_theme_font_size_override("font_size", 12)
	UITheme.style_sw_button(skip_btn, "celadon", 10, 4)
	skip_btn.pressed.connect(_on_skip_pressed)
	footer.add_child(skip_btn)

	var hint_lbl := Label.new()
	hint_lbl.text = "空格 / 点击继续"
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint_lbl.add_theme_font_size_override("font_size", 12)
	hint_lbl.add_theme_color_override("font_color", Color(0.86, 0.80, 0.64, 0.88))
	hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(hint_lbl)

	return {
		"panel": card,
		"text": rtl,
		"hint": hint_lbl,
		"history_btn": hist_btn,
		"skip_btn": skip_btn,
	}

func _clear_narration_card() -> void:
	if _narration_tween != null and is_instance_valid(_narration_tween):
		_narration_tween.kill()
		_narration_tween = null
	if _narration_card != null:
		_narration_card.visible = false
		_narration_card.modulate.a = 1.0
		_narration_card.scale = Vector2.ONE

func _bind_active_refs(refs: Dictionary) -> void:
	_panel = refs.get("panel", null) as PanelContainer
	_name_plate = refs.get("name_plate", null) as PanelContainer
	_speaker = refs.get("speaker", null) as Label
	_text = refs.get("text", null) as RichTextLabel
	_hint = refs.get("hint", null) as Label
	_history_btn = refs.get("history_btn", null) as Button
	_skip_btn = refs.get("skip_btn", null) as Button

func _clear_card(refs: Dictionary) -> void:
	if refs.is_empty():
		return
	var card: PanelContainer = refs.get("panel", null) as PanelContainer
	if card != null:
		card.visible = false
	var pwrap: Control = refs.get("portrait_wrap", null) as Control
	if pwrap != null:
		pwrap.visible = false
	var pframe: PanelContainer = refs.get("portrait_frame", null) as PanelContainer
	if pframe != null:
		pframe.visible = false
	var portrait: TextureRect = refs.get("portrait", null) as TextureRect
	if portrait != null:
		portrait.texture = null
	var nplate: PanelContainer = refs.get("name_plate", null) as PanelContainer
	if nplate != null:
		nplate.visible = false
	var spk: Label = refs.get("speaker", null) as Label
	if spk != null:
		spk.text = ""
	var rsub: Label = refs.get("role_sub", null) as Label
	if rsub != null:
		rsub.text = ""
		rsub.visible = false

func _make_name_plate_style(is_hero_side: bool) -> StyleBoxFlat:
	var nsb := StyleBoxFlat.new()
	nsb.bg_color = UITheme.SW_CINNABAR if is_hero_side else Color(0.176, 0.365, 0.345, 1.0)
	nsb.border_color = UITheme.SW_BRASS_LIGHT
	nsb.set_border_width_all(1)
	nsb.set_corner_radius_all(8)
	nsb.content_margin_left = 10
	nsb.content_margin_right = 10
	nsb.content_margin_top = 2
	nsb.content_margin_bottom = 2
	nsb.shadow_color = Color(0.078, 0.145, 0.157, 0.16)
	nsb.shadow_offset = Vector2(0, 2)
	nsb.shadow_size = 2
	return nsb

func _relayout() -> void:
	var vp: Vector2 = size
	if vp.x <= 0.0 or vp.y <= 0.0:
		return
	var card_w: float = minf(CARD_MAX_WIDTH, maxf(480.0, vp.x - CARD_MARGIN_X))
	var card_h := CARD_HEIGHT
	if MobileUI.active:
		card_w = minf(vp.x - CARD_MARGIN_X, MobileUI.size_for(1460, 1280))
		card_h = MobileUI.size_for(324, 262)
	if _top_card != null:
		_top_card.offset_left = TOP_CARD_X
		_top_card.offset_right = TOP_CARD_X + card_w
		_top_card.offset_top = TOP_CARD_Y
		_top_card.offset_bottom = TOP_CARD_Y + card_h
	if _bottom_card != null:
		_bottom_card.offset_left = vp.x - card_w - BOTTOM_CARD_MARGIN_X
		_bottom_card.offset_right = vp.x - BOTTOM_CARD_MARGIN_X
		_bottom_card.offset_top = vp.y - card_h - BOTTOM_CARD_MARGIN
		_bottom_card.offset_bottom = vp.y - BOTTOM_CARD_MARGIN
	if _narration_card != null:
		var narr_w: float = minf(NARRATION_MAX_WIDTH, maxf(480.0, vp.x - NARRATION_MARGIN_X))
		var narr_h: float = NARRATION_HEIGHT
		if MobileUI.active:
			narr_w = card_w
			narr_h = card_h
		_narration_card.offset_left = (vp.x - narr_w) * 0.5
		_narration_card.offset_right = (vp.x + narr_w) * 0.5
		_narration_card.offset_top = (vp.y - narr_h) * 0.5
		_narration_card.offset_bottom = (vp.y + narr_h) * 0.5
		_narration_card.pivot_offset = Vector2(narr_w * 0.5, narr_h * 0.5)

## 清空上下对话卡、旁白卡、头像与说话人站位记录（新事件/新对话场次开场与散场时调用）。
func reset_stage() -> void:
	_active_pos = ""
	_last_speaker_key = ""
	_last_speaker_pos = ""
	_last_speaker_flag = -1
	_clear_card(_top_refs)
	_clear_card(_bottom_refs)
	_clear_narration_card()

## lines: [{text, speaker, head, hero_head, hero_name, flag, pid}, ...]
func open_lines(lines: Array) -> void:
	if lines.is_empty():
		_close()
		return
	_lines = lines.duplicate(true)
	_index = 0
	_open = true
	visible = true
	_show_current()

func _process(delta: float) -> void:
	if not _open or not _typing:
		return
	if DisplayServer.get_name() == "headless":
		_finish_typing()
		return
	_char_timer += delta
	while _char_idx < _cur_delays.size():
		var need: float = _cur_delays[_char_idx]
		if _char_timer < need:
			break
		_char_timer -= need
		_char_idx += 1
	if _char_idx >= _cur_delays.size():
		_finish_typing()
	elif _text != null:
		_text.visible_characters = _char_idx
		_sync_text_scroll_to_char(maxi(0, _char_idx - 1))

func _pick_card_position(is_pure_narration: bool, flag: int, pid: int, speaker: String, head: String) -> String:
	if is_pure_narration:
		return "bottom"
	var speaker_key: String = ("pid:%d" % pid) if pid >= 0 else ("spk:%s|%s" % [speaker, head])
	if not _last_speaker_key.is_empty() and speaker_key == _last_speaker_key \
			and (_last_speaker_pos == "top" or _last_speaker_pos == "bottom"):
		_last_speaker_flag = flag
		return _last_speaker_pos
	var preferred_pos: String = "bottom" if (flag == 1 or flag == 5) else ("top" if (flag == 0 or flag == 4) else "bottom")
	var target_pos: String = preferred_pos
	if not _last_speaker_pos.is_empty() and flag == _last_speaker_flag:
		target_pos = "bottom" if _last_speaker_pos == "top" else "top"
	_last_speaker_key = speaker_key
	_last_speaker_pos = target_pos
	_last_speaker_flag = flag
	return target_pos

func _resolve_role_subtitle(pid: int, is_hero: bool, speaker: String) -> String:
	if speaker.is_empty():
		return ""
	if is_hero or pid == 0:
		return "主角"
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree and pid > 0:
		var game: Node = (ml as SceneTree).root.get_node_or_null("Game")
		if game != null:
			var ctx: Variant = game.get("event_ctx")
			if ctx != null and ctx.has_method("party_at"):
				for slot_i in range(2, 7):
					var member_id: int = int(ctx.call("party_at", slot_i))
					if member_id == pid:
						return "同行"
	return "人物"

func _show_current() -> void:
	if _index < 0 or _index >= _lines.size():
		_close()
		return
	var t: Dictionary = _lines[_index]
	var raw_text: String = str(t.get("text", ""))
	var flag: int = int(t.get("flag", 0))
	var pid: int = int(t.get("pid", -1))
	var narration: bool = flag == 2
	var speaker: String = "" if narration else DialogueTextParser.to_plain(str(t.get("speaker", "")))
	var head: String = "" if narration else _normalize_head_id(t.get("head", ""))
	var starts_with_narration_ctrl: bool = raw_text.begins_with("５") and speaker.is_empty()
	if not narration and not starts_with_narration_ctrl and head.is_empty() and pid == 0 and not t.has("head"):
		head = _normalize_head_id(t.get("hero_head", ""))
		if head.is_empty():
			head = _hero_head()
	var tex: Texture2D = null if (narration or starts_with_narration_ctrl or head.is_empty()) else _portrait_tex(head)
	var is_pure_narration: bool = narration or starts_with_narration_ctrl or (speaker.is_empty() and head.is_empty()) or (tex == null and speaker.is_empty())

	if is_pure_narration:
		_active_pos = "narration"
		_clear_card(_top_refs)
		_clear_card(_bottom_refs)
		_bind_active_refs(_narration_refs)
		_panel.visible = true
		_relayout()
		if DisplayServer.get_name() != "headless":
			if _narration_tween != null and is_instance_valid(_narration_tween):
				_narration_tween.kill()
			_narration_card.modulate.a = 0.0
			_narration_card.scale = Vector2(0.95, 0.92)
			_narration_tween = create_tween()
			_narration_tween.set_trans(Tween.TRANS_CUBIC)
			_narration_tween.set_ease(Tween.EASE_OUT)
			_narration_tween.set_parallel(true)
			_narration_tween.tween_property(_narration_card, "modulate:a", 1.0, 0.18)
			_narration_tween.tween_property(_narration_card, "scale", Vector2.ONE, 0.18)
	else:
		_clear_narration_card()
		var target_pos: String = _pick_card_position(false, flag, pid, speaker, head)
		_active_pos = target_pos
		var active_refs: Dictionary = _top_refs if target_pos == "top" else _bottom_refs
		var other_refs: Dictionary = _bottom_refs if target_pos == "top" else _top_refs

		# 说完即清：立即隐藏另一张卡片并清空其头像纹理
		_clear_card(other_refs)
		_bind_active_refs(active_refs)

		var pwrap: Control = active_refs["portrait_wrap"] as Control
		var pframe: PanelContainer = active_refs["portrait_frame"] as PanelContainer
		var prect: TextureRect = active_refs["portrait"] as TextureRect
		var rsub_lbl: Label = active_refs["role_sub"] as Label
		prect.texture = tex
		pframe.visible = tex != null
		var has_spk: bool = not speaker.is_empty()
		_speaker.text = speaker
		var is_hero: bool = pid == 0 or bool(t.get("is_hero", false))
		var is_hero_style: bool = is_hero or flag == 1 or flag == 5
		_name_plate.add_theme_stylebox_override("panel", _make_name_plate_style(is_hero_style))
		_name_plate.visible = has_spk
		var sub_txt: String = _resolve_role_subtitle(pid, is_hero, speaker)
		rsub_lbl.text = sub_txt
		rsub_lbl.visible = has_spk and not sub_txt.is_empty()
		pwrap.visible = (tex != null) or has_spk

		_panel.visible = true
		_relayout()

	var hero_name: String = str(t.get("hero_name", ""))
	var hist_plain: String = DialogueTextParser.to_plain(raw_text, hero_name, false)
	if not hist_plain.strip_edges().is_empty():
		var hist_bb: String = _recolor_bbcode_for_ivory(DialogueTextParser.to_bbcode(raw_text, hero_name, false))
		_record_history(speaker, hist_bb, is_pure_narration)
	_pages = DialogueTextParser.parse_dialogue(raw_text, hero_name, {
		"paginate": true,
		"star_as_newline": false,
	})
	_page_idx = 0
	_show_page()

func _show_page() -> void:
	if _pages.is_empty():
		_pages = [{"bbcode": "", "plain": "", "char_delays": PackedFloat32Array()}]
	_page_idx = clampi(_page_idx, 0, _pages.size() - 1)
	var page: Dictionary = _pages[_page_idx]
	var raw_bb: String = String(page.get("bbcode", ""))
	var bb: String = raw_bb if _active_pos == "narration" else _recolor_bbcode_for_ivory(raw_bb)
	var delays_v: Variant = page.get("char_delays", PackedFloat32Array())
	_cur_delays = delays_v if delays_v is PackedFloat32Array else PackedFloat32Array()
	_text.text = bb
	var sb: VScrollBar = _text.get_v_scroll_bar()
	if sb != null:
		sb.value = 0.0
	if DisplayServer.get_name() == "headless" or _cur_delays.is_empty():
		_finish_typing()
	else:
		_typing = true
		_char_idx = 0
		_char_timer = 0.0
		_text.visible_characters = 0
	_update_hint()

func _finish_typing() -> void:
	_typing = false
	_char_idx = _cur_delays.size()
	_char_timer = 0.0
	if _text != null:
		_text.visible_characters = -1
	call_deferred("_scroll_text_to_bottom")

func _update_hint() -> void:
	if _hint == null:
		return
	if _pages.size() > 1:
		_hint.text = "空格 / 点击继续 (%d/%d · 页 %d/%d)" % [_index + 1, _lines.size(), _page_idx + 1, _pages.size()]
	else:
		_hint.text = "空格 / 点击继续 (%d/%d)" % [_index + 1, _lines.size()]
	if MobileUI.active:
		_hint.text = _hint.text.trim_prefix("空格 / ")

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

static func _normalize_head_id(raw: Variant) -> String:
	if raw == null or raw is bool:
		return ""
	if raw is int:
		var iv: int = int(raw)
		return str(iv) if iv >= 0 else ""
	if raw is float:
		var fv: float = float(raw)
		if is_nan(fv) or is_inf(fv):
			return ""
		var iv: int = int(round(fv))
		return str(iv) if iv >= 0 else ""
	var hs: String = str(raw).strip_edges()
	if hs.is_empty():
		return ""
	if hs.is_valid_int():
		var iv: int = int(hs)
		return str(iv) if iv >= 0 else ""
	if hs.is_valid_float():
		var iv: int = int(round(hs.to_float()))
		return str(iv) if iv >= 0 else ""
	return ""

## 主角头像代号兜底（EventGameplay 正常会直接给 hero_head）。
func _hero_head() -> String:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var game: Node = (ml as SceneTree).root.get_node_or_null("Game")
		if game != null:
			var ctx: Variant = game.get("event_ctx")
			if ctx != null and ctx.has_method("person"):
				var p0: Variant = ctx.call("person", 0)
				if p0 is Dictionary:
					var h0: String = _normalize_head_id((p0 as Dictionary).get("头像代号", null))
					if not h0.is_empty():
						return h0
	var hero_dict: Dictionary = ContentDB.get_hero()
	var hid: String = _normalize_head_id(hero_dict.get("head_id", null))
	if hid.is_empty():
		var role0: Dictionary = ContentDB.get_role("0")
		hid = _normalize_head_id(role0.get("head_id", null))
	return hid

func _on_skip_pressed() -> void:
	if not _open:
		return
	skip_requested.emit()
	_close()

## 优先加载 1:1 统一规格头像 portraits/head/%s.png，缺失时兜底 body/%s.png（在 176x176 框内中心裁切）。
func _portrait_tex(head_id: String) -> Texture2D:
	if head_id.is_empty():
		return null
	return AssetLoader.load_first(PackedStringArray([
		"portraits/head/%s.png" % head_id,
		"portraits/body/%s.png" % head_id,
	]))

func advance() -> void:
	if not _open:
		return
	if _typing:
		_finish_typing()
		return
	if _page_idx + 1 < _pages.size():
		_page_idx += 1
		_show_page()
		return
	_index += 1
	if _index >= _lines.size():
		_close()
	else:
		_show_current()

func _close() -> void:
	close_history()
	_open = false
	visible = false
	_lines = []
	_index = 0
	_pages = []
	_page_idx = 0
	_typing = false
	_char_idx = 0
	_char_timer = 0.0
	_cur_delays = PackedFloat32Array()
	reset_stage()
	finished.emit()

func is_open() -> bool:
	return _open

func is_history_open() -> bool:
	return _history_open

func toggle_history() -> void:
	if _history_open:
		close_history()
	else:
		open_history()

func open_history() -> void:
	if not _open or _history_overlay == null:
		return
	_history_open = true
	_rebuild_history_list()
	_history_overlay.visible = true
	call_deferred("_scroll_history_bottom")

func close_history() -> void:
	_history_open = false
	if _history_overlay != null:
		_history_overlay.visible = false

func _record_history(speaker: String, bbcode_text: String, narration: bool) -> void:
	_session_history.append({
		"speaker": speaker,
		"bbcode": bbcode_text,
		"narration": narration,
	})
	while _session_history.size() > HISTORY_MAX:
		_session_history.pop_front()

func _style_text_scrollbar_for(rtl: RichTextLabel) -> void:
	if rtl == null:
		return
	var sb: VScrollBar = rtl.get_v_scroll_bar()
	if sb == null:
		return
	sb.custom_minimum_size = Vector2(8, 0)
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.82, 0.85, 0.83, 0.32)
	track.set_corner_radius_all(4)
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(0.55, 0.45, 0.28, 0.55)
	grab.set_corner_radius_all(4)
	var grab_hl := StyleBoxFlat.new()
	grab_hl.bg_color = UITheme.SW_BRASS
	grab_hl.set_corner_radius_all(4)
	sb.add_theme_stylebox_override("scroll", track)
	sb.add_theme_stylebox_override("grabber", grab)
	sb.add_theme_stylebox_override("grabber_highlight", grab_hl)
	sb.add_theme_stylebox_override("grabber_pressed", grab_hl)

func _sync_text_scroll_to_char(char_idx: int) -> void:
	if _text == null or DisplayServer.get_name() == "headless":
		return
	var sb: VScrollBar = _text.get_v_scroll_bar()
	if sb == null or sb.max_value <= _text.size.y:
		return
	var line_cnt: int = _text.get_line_count()
	if line_cnt <= 0:
		return
	var target_line: int = clampi(_text.get_character_line(char_idx), 0, line_cnt - 1)
	var line_y: float = float(_text.get_line_offset(target_line))
	var approx_line_h: float = float(_text.get_content_height()) / float(maxi(1, line_cnt))
	var bottom_needed: float = line_y + approx_line_h + 6.0
	if bottom_needed > sb.value + _text.size.y:
		sb.value = bottom_needed - _text.size.y

func _scroll_text_to_bottom() -> void:
	if _text == null or DisplayServer.get_name() == "headless":
		return
	var sb: VScrollBar = _text.get_v_scroll_bar()
	if sb != null and sb.max_value > _text.size.y:
		sb.value = sb.max_value

func _build_history_overlay() -> void:
	_history_overlay = Control.new()
	_history_overlay.name = "DialogueHistoryOverlay"
	_history_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_history_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_history_overlay.visible = false
	add_child(_history_overlay)

	var veil := ColorRect.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.06, 0.11, 0.12, 0.56)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (ev as InputEventMouseButton).pressed:
			close_history())
	_history_overlay.add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_history_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(840, 540)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.96),
		UITheme.SW_BRASS, 2, 24, 18, 20, 8))
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	col.add_child(hdr)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(32, 32)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 4, 2))
	hdr.add_child(seal)
	var seal_lbl := Label.new()
	seal_lbl.text = "录"
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_size_override("font_size", 15)
	seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_lbl)

	var title := Label.new()
	title.text = "江湖话录 · 对话历史"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title)

	_history_count_label = Label.new()
	_history_count_label.add_theme_font_size_override("font_size", 13)
	_history_count_label.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_history_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(_history_count_label)

	var close_btn := Button.new()
	close_btn.text = "关闭 (L / Esc)"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(114, 32)
	close_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(close_btn, "normal", 14, 6)
	close_btn.pressed.connect(close_history)
	hdr.add_child(close_btn)

	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(0, 1)
	div.color = Color(0.769, 0.604, 0.322, 0.42)
	col.add_child(div)

	_history_scroll = ScrollContainer.new()
	_history_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_history_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_history_scroll)

	_history_list = VBoxContainer.new()
	_history_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_history_list.add_theme_constant_override("separation", 8)
	_history_scroll.add_child(_history_list)
	if MobileUI.active:
		close_btn.text = "关闭"
		MobileUI.readable(hdr, MobileUI.size_for(24, 19), 58)
		MobileUI.touch_scroll(_history_scroll)

func _rebuild_history_list() -> void:
	if _history_list == null:
		return
	for ch in _history_list.get_children():
		ch.queue_free()
	if _history_count_label != null:
		_history_count_label.text = "共 %d 条（上限 %d）" % [_session_history.size(), HISTORY_MAX]
	if _session_history.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "尚无对话记录。"
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 15)
		empty_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		_history_list.add_child(empty_lbl)
		return
	for entry_v in _session_history:
		var entry: Dictionary = entry_v as Dictionary
		var row_card := PanelContainer.new()
		row_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
			Color(UITheme.SW_IVORY.r, UITheme.SW_IVORY.g, UITheme.SW_IVORY.b, 0.78), Color(0.769, 0.604, 0.322, 0.28), 1, 14, 8, 12, 0))
		_history_list.add_child(row_card)

		var row_box := VBoxContainer.new()
		row_box.add_theme_constant_override("separation", 4)
		row_card.add_child(row_box)

		var is_narr: bool = bool(entry.get("narration", false))
		var spk: String = String(entry.get("speaker", ""))
		var spk_lbl := Label.new()
		if is_narr or spk.is_empty():
			spk_lbl.text = "【旁白】"
			spk_lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		else:
			spk_lbl.text = spk
			spk_lbl.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
		spk_lbl.add_theme_font_size_override("font_size", 14)
		row_box.add_child(spk_lbl)

		var body_rtl := RichTextLabel.new()
		body_rtl.bbcode_enabled = true
		body_rtl.fit_content = true
		body_rtl.scroll_active = false
		body_rtl.selection_enabled = false
		body_rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		body_rtl.add_theme_font_size_override("normal_font_size", 17)
		body_rtl.add_theme_color_override("default_color", UITheme.SW_INK)
		body_rtl.text = String(entry.get("bbcode", ""))
		row_box.add_child(body_rtl)
	if MobileUI.active:
		MobileUI.readable(_history_list, MobileUI.size_for(27, 21))

func _scroll_history_bottom() -> void:
	if _history_scroll == null:
		return
	var sb: VScrollBar = _history_scroll.get_v_scroll_bar()
	if sb != null:
		sb.value = sb.max_value

func _has_text_input_focus() -> bool:
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var fo: Control = vp.gui_get_focus_owner()
	if fo == null:
		return false
	if fo is LineEdit or fo is TextEdit or fo is SpinBox:
		return true
	return fo.get_parent() is SpinBox

func _on_text_gui_input(event: InputEvent) -> void:
	if not _open or _history_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (event as InputEventMouseButton).pressed:
		accept_event()
		advance()

func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	if _has_text_input_focus():
		return
	var is_l_key: bool = event is InputEventKey and (event as InputEventKey).pressed \
		and not (event as InputEventKey).echo and (event as InputEventKey).keycode == KEY_L
	if _history_open:
		if is_l_key or event.is_action_pressed("ui_cancel") or event.is_action_pressed("interact"):
			if is_l_key or event.is_action_pressed("ui_cancel"):
				close_history()
			get_viewport().set_input_as_handled()
		return
	if is_l_key:
		open_history()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey:
		var kev: InputEventKey = event as InputEventKey
		if kev.pressed and not kev.echo and (kev.keycode == KEY_SPACE or kev.keycode == KEY_ENTER or kev.keycode == KEY_KP_ENTER):
			advance()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("interact"):
		advance()
		get_viewport().set_input_as_handled()
		return

func _gui_input(event: InputEvent) -> void:
	if not _open or _history_open:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (event as InputEventMouseButton).pressed:
		accept_event()
		advance()
