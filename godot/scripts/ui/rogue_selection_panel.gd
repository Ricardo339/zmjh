## 战后肉鸽抽卡面板（宋瓷月白金边风格 + 原版 801..822 / 851..872 卡牌立绘）。
## 支持鼠标悬停/点击与键盘左右/回车操作；无头模式下由静态入口自动选首张，不阻塞自动测试。
class_name RogueSelectionPanel
extends Control

const RogueSystemScript := preload("res://scripts/data/rogue_system.gd")

signal card_selected(card_id: int)

var _choices: Array[int] = []
var _base: Dictionary = {}
var _header_title: String = ""
var _focus_idx: int = 0
var _card_widgets: Array[Dictionary] = []
var _picked := false

func setup(choices: Array[int], base: Dictionary, header_title: String = "") -> void:
	_choices = choices.duplicate()
	_base = base.duplicate(true)
	_header_title = header_title

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.make_sw_theme()
	_build_ui()
	_apply_focus(0)

static func choose_card(choices: Array[int], base: Dictionary, header_title: String = "") -> int:
	if choices.is_empty():
		return 0
	if DisplayServer.get_name() == "headless":
		return int(choices[0])
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return int(choices[0])
	var layer := CanvasLayer.new()
	layer.name = "RogueSelectionLayer"
	layer.layer = 112
	tree.root.add_child(layer)
	var panel_script: GDScript = load("res://scripts/ui/rogue_selection_panel.gd") as GDScript
	var panel: Control = panel_script.new()
	panel.name = "RogueSelectionPanel"
	panel.call("setup", choices, base, header_title)
	layer.add_child(panel)
	var picked_id: int = await panel.card_selected
	if is_instance_valid(layer):
		layer.queue_free()
	return picked_id

func _build_ui() -> void:
	var font := UITheme.load_font()
	var veil := ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.035, 0.055, 0.068, 0.80)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(veil)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 18)
	root_col.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(root_col)

	# 顶部标题与当前肉鸽状态卡
	var header_card := PanelContainer.new()
	header_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	header_card.custom_minimum_size = Vector2(960, 0)
	header_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE, 0.96), UITheme.SW_BRASS, 2, 26, 14, 14, 6))
	root_col.add_child(header_card)

	var hcol := VBoxContainer.new()
	hcol.add_theme_constant_override("separation", 8)
	header_card.add_child(hcol)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hcol.add_child(top_row)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(34, 34)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 4, 2))
	top_row.add_child(seal)
	var seal_lbl := Label.new()
	seal_lbl.text = "抉"
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_override("font", font)
	seal_lbl.add_theme_font_size_override("font_size", 17)
	seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_lbl)

	var title_lbl := Label.new()
	var is_br := int(_base.get("BossRush", 0)) != 0
	var choice_desc := "三选一" if _choices.size() == 3 else ("二选一" if _choices.size() == 2 else "天命单卡")
	title_lbl.text = _header_title if not _header_title.is_empty() else ("%s · 战后%s" % ["黄粱惊梦" if is_br else "肉鸽抉择", choice_desc])
	title_lbl.add_theme_font_override("font", font)
	title_lbl.add_theme_font_size_override("font_size", 24)
	title_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
	top_row.add_child(title_lbl)

	# 槽位与存档状态行
	var limit: int = RogueSystemScript.slot_limit(_base)
	var active: Array[int] = RogueSystemScript.active_effects(_base)
	var rem_save: int = RogueSystemScript.picks_until_save(_base)
	var info_row := HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 14)
	info_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hcol.add_child(info_row)

	var slot_lbl := Label.new()
	var save_txt := ""
	if is_br:
		save_txt = "连战词条带入下一战"
	elif rem_save <= 1:
		save_txt = "本次选卡后可立即重置卡池并解锁存档" if rem_save == 1 else "当前处于可存档窗口（选卡后进入新一轮 10 战周期）"
	else:
		save_txt = "距下次可存档还需 %d 战" % rem_save
	slot_lbl.text = "生效槽位：%d / %d  ·  %s" % [active.size(), limit, save_txt]
	slot_lbl.add_theme_font_override("font", font)
	slot_lbl.add_theme_font_size_override("font_size", 14)
	slot_lbl.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	info_row.add_child(slot_lbl)

	var w_id := int(_base.get("RogueWeather", -1))
	if w_id >= 0:
		var w_pill := PanelContainer.new()
		w_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(Color(UITheme.SW_CELADON, 0.25), UITheme.SW_CELADON_DEEP, 1, 10, 2))
		var w_lbl := Label.new()
		w_lbl.text = "天候：%s" % RogueSystemScript.weather_name(w_id)
		w_lbl.add_theme_font_override("font", font)
		w_lbl.add_theme_font_size_override("font_size", 13)
		w_lbl.add_theme_color_override("font_color", UITheme.SW_INK)
		w_pill.add_child(w_lbl)
		info_row.add_child(w_pill)

	if not active.is_empty():
		var cur_row := HBoxContainer.new()
		cur_row.add_theme_constant_override("separation", 8)
		cur_row.alignment = BoxContainer.ALIGNMENT_CENTER
		hcol.add_child(cur_row)
		var cur_head := Label.new()
		cur_head.text = "当前持有："
		cur_head.add_theme_font_override("font", font)
		cur_head.add_theme_font_size_override("font_size", 13)
		cur_head.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		cur_row.add_child(cur_head)
		for cid in active:
			var chip := PanelContainer.new()
			var c_tier := String(RogueSystemScript.card_info(cid).get("tier", "normal"))
			var chip_bg := Color(0.95, 0.88, 0.68, 0.90) if c_tier == "gold" else (Color(0.96, 0.85, 0.84, 0.90) if c_tier == "curse" else Color(0.86, 0.92, 0.90, 0.90))
			var chip_bd := UITheme.SW_BRASS if c_tier == "gold" else (UITheme.SW_CINNABAR if c_tier == "curse" else UITheme.SW_CELADON_DEEP)
			chip.add_theme_stylebox_override("panel", UITheme.sw_pill_style(chip_bg, chip_bd, 1, 10, 2))
			chip.tooltip_text = RogueSystemScript.card_tooltip(cid)
			var cl := Label.new()
			cl.text = RogueSystemScript.card_name(cid)
			cl.add_theme_font_override("font", font)
			cl.add_theme_font_size_override("font_size", 13)
			cl.add_theme_color_override("font_color", UITheme.SW_INK)
			chip.add_child(cl)
			cur_row.add_child(chip)

	# 中央卡牌陈列行
	var card_row := HBoxContainer.new()
	card_row.add_theme_constant_override("separation", 26)
	card_row.alignment = BoxContainer.ALIGNMENT_CENTER
	root_col.add_child(card_row)

	_card_widgets.clear()
	for idx in _choices.size():
		var cid: int = int(_choices[idx])
		var card_info: Dictionary = RogueSystemScript.card_info(cid)
		var tier: String = String(card_info.get("tier", "normal"))
		var tex_norm: Texture2D = AssetLoader.load_first(PackedStringArray([RogueSystemScript.card_art_rel(cid, false)]))
		var tex_sel: Texture2D = AssetLoader.load_first(PackedStringArray([RogueSystemScript.card_art_rel(cid, true), RogueSystemScript.card_art_rel(cid, false)]))

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(MobileUI.size_for(410, 356), 492) if MobileUI.active else Vector2(316, 488)
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card_row.add_child(card)

		var cbox := VBoxContainer.new()
		cbox.add_theme_constant_override("separation", 10)
		cbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(cbox)

		# 顶部名称与品阶
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		name_row.alignment = BoxContainer.ALIGNMENT_CENTER
		name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cbox.add_child(name_row)

		var badge := PanelContainer.new()
		var badge_col := UITheme.SW_BRASS if tier == "gold" else (UITheme.SW_CINNABAR if tier == "curse" else UITheme.SW_CELADON_DEEP)
		badge.add_theme_stylebox_override("panel", UITheme.sw_pill_style(badge_col, UITheme.SW_BRASS_LIGHT, 1, 8, 2))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var badge_lbl := Label.new()
		badge_lbl.text = "绝品" if tier == "gold" else ("厄运" if tier == "curse" else "奇策")
		badge_lbl.add_theme_font_override("font", font)
		badge_lbl.add_theme_font_size_override("font_size", 12)
		badge_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		badge.add_child(badge_lbl)
		name_row.add_child(badge)

		var cname := Label.new()
		cname.text = String(card_info.get("name", "词条#%d" % cid))
		cname.add_theme_font_override("font", font)
		cname.add_theme_font_size_override("font_size", 22)
		cname.add_theme_color_override("font_color", UITheme.SW_INK)
		cname.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_row.add_child(cname)

		# 原版 240×343 卡牌立绘（等比缩放到 186×266，零畸变）
		var art_wrap := CenterContainer.new()
		art_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cbox.add_child(art_wrap)

		var art_frame := PanelContainer.new()
		art_frame.custom_minimum_size = Vector2(150, 214) if MobileUI.active else Vector2(192, 272)
		art_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_frame.add_theme_stylebox_override("panel", UITheme.sw_card_style(Color(0.06, 0.09, 0.10, 0.96), UITheme.SW_BRASS, 2, 3, 3, 6, 3))
		art_wrap.add_child(art_frame)

		var art_rect := TextureRect.new()
		art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art_rect.texture = tex_norm
		art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_frame.add_child(art_rect)

		# 词条正负效果说明
		var desc_box := VBoxContainer.new()
		desc_box.add_theme_constant_override("separation", 4)
		desc_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		desc_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cbox.add_child(desc_box)

		for p_txt in card_info.get("pros", []):
			var pl := Label.new()
			pl.text = "＋ " + String(p_txt)
			pl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			pl.add_theme_font_override("font", font)
			pl.add_theme_font_size_override("font_size", 13)
			pl.add_theme_color_override("font_color", Color(0.10, 0.44, 0.25))
			pl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			desc_box.add_child(pl)
		for c_txt in card_info.get("cons", []):
			var cl2 := Label.new()
			cl2.text = "－ " + String(c_txt)
			cl2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cl2.add_theme_font_override("font", font)
			cl2.add_theme_font_size_override("font_size", 13)
			cl2.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
			cl2.mouse_filter = Control.MOUSE_FILTER_IGNORE
			desc_box.add_child(cl2)

		var pick_btn := Button.new()
		pick_btn.text = "选定此策"
		pick_btn.custom_minimum_size = Vector2(0, 34)
		pick_btn.focus_mode = Control.FOCUS_NONE
		pick_btn.add_theme_font_size_override("font_size", 14)
		UITheme.style_sw_button(pick_btn, "cinnabar" if idx == 0 else "normal", 16, 4)
		pick_btn.pressed.connect(_confirm_pick.bind(idx))
		cbox.add_child(pick_btn)

		card.mouse_entered.connect(_apply_focus.bind(idx))
		card.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (ev as InputEventMouseButton).pressed:
				_confirm_pick(idx))

		_card_widgets.append({
			"panel": card,
			"art": art_rect,
			"tex_norm": tex_norm,
			"tex_sel": tex_sel,
			"btn": pick_btn,
			"tier": tier,
		})

	# 底部键位提示
	var hint := Label.new()
	hint.text = "← / → 切换卡牌 · Enter / 鼠标点击确认（不可跳过）"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_override("font", font)
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(UITheme.SW_IVORY_PURE, 0.86))
	root_col.add_child(hint)
	if MobileUI.active:
		hint.text = "轻触卡牌选定一策"
		MobileUI.readable(root_col, MobileUI.size_for(23, 19), 58)

func _apply_focus(idx: int) -> void:
	if _choices.is_empty():
		return
	_focus_idx = clampi(idx, 0, _choices.size() - 1)
	for i in _card_widgets.size():
		var w: Dictionary = _card_widgets[i]
		var active := (i == _focus_idx)
		var card: PanelContainer = w["panel"] as PanelContainer
		var art: TextureRect = w["art"] as TextureRect
		var btn: Button = w["btn"] as Button
		var border := UITheme.SW_CINNABAR if active else Color(UITheme.SW_BRASS, 0.65)
		var bg := Color(UITheme.SW_IVORY_PURE, 0.99) if active else Color(UITheme.SW_IVORY, 0.92)
		card.add_theme_stylebox_override("panel", UITheme.sw_card_style(bg, border, 3 if active else 2, 16, 14, 14, 10 if active else 4))
		art.texture = (w["tex_sel"] if active else w["tex_norm"]) as Texture2D
		UITheme.style_sw_button(btn, "cinnabar" if active else "normal", 16, 4)

func _confirm_pick(idx: int) -> void:
	if _picked or idx < 0 or idx >= _choices.size():
		return
	_picked = true
	AudioManager.play_sfx("Atk00")
	card_selected.emit(int(_choices[idx]))

func _unhandled_input(event: InputEvent) -> void:
	if _picked or _choices.is_empty():
		return
	if event is InputEventKey:
		var kev := event as InputEventKey
		if not kev.pressed or kev.echo:
			return
		if kev.keycode == KEY_LEFT or kev.keycode == KEY_A:
			_apply_focus((_focus_idx - 1 + _choices.size()) % _choices.size())
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_RIGHT or kev.keycode == KEY_D:
			_apply_focus((_focus_idx + 1) % _choices.size())
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_ENTER or kev.keycode == KEY_KP_ENTER or kev.keycode == KEY_SPACE:
			_confirm_pick(_focus_idx)
			get_viewport().set_input_as_handled()
