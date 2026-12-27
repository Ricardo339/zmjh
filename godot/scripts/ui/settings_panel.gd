## 设置界面：音量 / 地图倍率 S / 全屏 / 贴图精度 / 喊招与操作；修改即时生效并写入 user://settings.json。
class_name SettingsPanel
extends Control

signal closed

## 设置页和地图共用动态提示。
static func exploration_keys() -> Array:
	return [
		["移动", "方向键"], ["互动", "空格 / Enter"],
		["回寻梦阁", Game.settings.shortcut_label("return_home")], ["星盘", "Esc"],
		["存档", Game.settings.shortcut_label("quick_save")], ["读档", Game.settings.shortcut_label("quick_load")],
	]

static func optional_keys() -> Array:
	var keys: Array = []
	for action: String in SettingsSystem.EXPLORATION_SHORTCUTS:
		if SettingsSystem.EXPLORATION_SHORTCUTS[action][1] == KEY_NONE and Game.settings.shortcut_code(action) != KEY_NONE:
			keys.append([SettingsSystem.EXPLORATION_SHORTCUTS[action][0], Game.settings.shortcut_label(action)])
	return keys

var _key_buttons: Dictionary = {}
var _capturing_action := ""
var _shortcut_message: Label

var _master_slider: HSlider
var _music_slider: HSlider
var _sfx_slider: HSlider
var _zoom_slider: HSlider
var _fullscreen_check: CheckButton
var _precision_option: OptionButton
var _shoutlang_option: OptionButton
var _shouting_option: OptionButton
var _walk_option: OptionButton
var _touch_mode_option: OptionButton
var _minimap_check: CheckButton
var _minimap_slider: HSlider
var _follow_main_slider: HSlider
var _follow_sub_slider: HSlider
var _frame_slider: HSlider
var _battle_delay_slider: HSlider

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.make_sw_theme()
	_build()
	_load_to_ui()

func _build() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0.05, 0.08, 0.09, 0.62)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(veil)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 44)
	margin.add_theme_constant_override("margin_right", 44)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 16)
	margin.add_child(root_col)

	# 顶部栏
	var topbar := PanelContainer.new()
	topbar.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.97),
		UITheme.SW_BRASS, 2, 24, 14, 18, 6))
	root_col.add_child(topbar)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 14)
	topbar.add_child(top_row)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(40, 40)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 1, 4, 4))
	top_row.add_child(seal)
	var seal_lbl := Label.new()
	seal_lbl.text = "设"
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_size_override("font_size", 18)
	seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_lbl)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 1)
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(title_box)

	var title := Label.new()
	title.text = "江湖设置"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "画质倍率 · 音律丝竹 · 喊招与操持键位（即时生效并保存）"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	title_box.add_child(subtitle)

	var save_close := Button.new()
	save_close.text = "保存并返回"
	save_close.custom_minimum_size = Vector2(126, 38)
	save_close.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(save_close, "ink", 16, 8)
	save_close.pressed.connect(func():
		Game.settings.save()
		_close())
	top_row.add_child(save_close)

	var back := Button.new()
	back.text = "返回 (Esc)"
	back.custom_minimum_size = Vector2(114, 38)
	back.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(back, "normal", 16, 8)
	back.pressed.connect(_close)
	top_row.add_child(back)

	# 双栏主体卡
	var grid := HBoxContainer.new()
	grid.add_theme_constant_override("separation", 20)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_col.add_child(grid)

	# 左卡：显示与音律
	var card_l := PanelContainer.new()
	card_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_l.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.96),
		UITheme.SW_BRASS, 1, 24, 20, 22, 6))
	grid.add_child(card_l)

	var scroll_l := ScrollContainer.new()
	scroll_l.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card_l.add_child(scroll_l)

	var col_l := VBoxContainer.new()
	col_l.add_theme_constant_override("separation", 14)
	col_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_l.add_child(col_l)
	col_l.add_child(_section("显示与画幅"))

	_fullscreen_check = CheckButton.new()
	_fullscreen_check.text = "全屏显示"
	_fullscreen_check.add_theme_font_size_override("font_size", 15)
	_fullscreen_check.toggled.connect(_on_fullscreen_toggled)
	col_l.add_child(_fullscreen_check)

	_zoom_slider = _slider_row(col_l, "地图倍率 S", "1 ~ 5", 1, 5, 1, Game.settings.zoom)

	var prec_row := HBoxContainer.new()
	prec_row.add_theme_constant_override("separation", 16)
	col_l.add_child(prec_row)
	var prec_l := Label.new()
	prec_l.text = "贴图精度"
	prec_l.custom_minimum_size = Vector2(148, 0)
	prec_l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	prec_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prec_row.add_child(prec_l)
	_precision_option = OptionButton.new()
	_precision_option.custom_minimum_size = Vector2(210, 36)
	_precision_option.add_item("高清 4×", 0)
	_precision_option.add_item("原始 1×", 1)
	_precision_option.item_selected.connect(_on_precision_selected)
	prec_row.add_child(_precision_option)

	col_l.add_child(_hairline())
	col_l.add_child(_section("丝竹音律"))

	_master_slider = _slider_row(col_l, "主音量", "0 ~ 100", 0, 100, 1, Game.settings.master_volume)
	_music_slider = _slider_row(col_l, "音乐音量", "0 ~ 100", 0, 100, 1, Game.settings.music_volume)
	_sfx_slider = _slider_row(col_l, "音效音量", "0 ~ 100", 0, 100, 1, Game.settings.sfx_volume)

	col_l.add_child(_hairline())
	if MobileUI.active:
		_fullscreen_check.hide()
		subtitle.text = "画面与音效 · 修改后自动保存"
		back.text = "返回"
	else:
		_build_shortcut_editor(col_l)

	# 右卡：战斗、跟随
	var card_r := PanelContainer.new()
	card_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_r.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.96),
		UITheme.SW_BRASS, 1, 24, 20, 22, 6))
	grid.add_child(card_r)

	var scroll_r := ScrollContainer.new()
	scroll_r.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card_r.add_child(scroll_r)

	var col_r := VBoxContainer.new()
	col_r.add_theme_constant_override("separation", 12)
	col_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_r.add_child(col_r)
	col_r.add_child(_section("战斗与操作"))

	# 喊招语音包（Sys.Shoutlang）：1 国语 / 2 粤语 / 3 台湾腔 / 4 四川话 / 5 东北话
	_shoutlang_option = _option_row(col_r, "喊招语音包", ["国语", "粤语", "台湾腔", "四川话", "东北话"],
		Game.settings.shoutlang - 1)
	_shoutlang_option.item_selected.connect(func(idx: int):
		Game.settings.shoutlang = idx + 1
		Game.settings.save()
		_emit_changed())

	# 喊招模式（Sys.Shouting）：0 不喊 / 1 全部 / 2 天外+威力>1000 / 3 只天外
	_shouting_option = _option_row(col_r, "喊招模式", ["不喊", "全部", "天外+威力>1000", "只天外"],
		Game.settings.shouting)
	_shouting_option.item_selected.connect(func(idx: int):
		Game.settings.shouting = idx
		Game.settings.save()
		_emit_changed())

	# 走路方式（Sys.WalkKind）：0 连续 / 1 逐键
	_walk_option = _option_row(col_r, "走路方式", ["连续", "逐键（原版）"], Game.settings.walk_kind)
	_walk_option.item_selected.connect(func(idx: int):
		Game.settings.walk_kind = idx
		Game.settings.save()
		_emit_changed())

	if MobileUI.active:
		_touch_mode_option = _option_row(col_r, "触控方式", ["虚拟摇杆（防误触）", "点击寻路（隐藏摇杆）", "双模共存（分区防误触）"],
			clampi(Game.settings.touch_move_mode, 0, 2))
		_touch_mode_option.item_selected.connect(func(idx: int):
			Game.settings.touch_move_mode = clampi(idx, 0, 2)
			Game.settings.save()
			_emit_changed())

	_minimap_check = CheckButton.new()
	_minimap_check.text = "显示小地图"
	_minimap_check.add_theme_font_size_override("font_size", 15)
	_minimap_check.button_pressed = Game.settings.show_minimap
	_minimap_check.toggled.connect(func(on: bool):
		Game.settings.show_minimap = on
		Game.settings.save()
		_emit_changed())
	col_r.add_child(_minimap_check)

	_minimap_slider = _slider_row(col_r, "小地图大小", "10 ~ 60", 10, 60, 1, Game.settings.minimap_size)
	_follow_main_slider = _slider_row(col_r, "跟随人数·大地图", "0 ~ 12", 0, 12, 1, Game.settings.follow_main)
	_follow_sub_slider = _slider_row(col_r, "跟随人数·场景内", "0 ~ 4", 0, 4, 1, Game.settings.follow_sub)
	_frame_slider = _slider_row(col_r, "主循环帧延迟(ms)", "10 ~ 100", 10, 100, 1, Game.settings.frame_ms)
	_battle_delay_slider = _slider_row(col_r, "战斗节拍延迟(ms)", "10 ~ 200", 10, 200, 1, Game.settings.battle_delay_ms)
	if MobileUI.active:
		MobileUI.protect_edges(margin)
		MobileUI.readable(margin, MobileUI.size_for(24, 20), MobileUI.size_for(60, 48))

func _build_shortcut_editor(parent: VBoxContainer) -> void:
	var header := _section("探索快捷键")
	parent.add_child(header)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var reset := Button.new()
	reset.text = "恢复默认"
	reset.focus_mode = Control.FOCUS_NONE
	reset.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(reset, "normal", 10, 4)
	reset.pressed.connect(func():
		_capturing_action = ""
		Game.settings.reset_shortcuts()
		_refresh_shortcuts("已恢复默认键位")
		_emit_changed())
	header.add_child(reset)

	var fixed := Label.new()
	fixed.text = "方向键移动 · 空格 / Enter 互动 · Esc 星盘 / 返回"
	fixed.add_theme_font_size_override("font_size", 12)
	fixed.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	parent.add_child(fixed)

	var keys := GridContainer.new()
	keys.columns = 2
	keys.add_theme_constant_override("h_separation", 12)
	keys.add_theme_constant_override("v_separation", 4)
	parent.add_child(keys)
	for action: String in SettingsSystem.EXPLORATION_SHORTCUTS:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 4)
		keys.add_child(row)
		var label := Label.new()
		label.text = SettingsSystem.EXPLORATION_SHORTCUTS[action][0]
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var bind := Button.new()
		bind.custom_minimum_size = Vector2(86, 27)
		bind.focus_mode = Control.FOCUS_NONE
		bind.add_theme_font_size_override("font_size", 12)
		UITheme.style_sw_button(bind, "normal", 6, 3)
		bind.pressed.connect(func(): _begin_shortcut_capture(action))
		row.add_child(bind)
		_key_buttons[action] = bind
		var clear := Button.new()
		clear.text = "×"
		clear.tooltip_text = "清除可选快捷键"
		clear.custom_minimum_size = Vector2(25, 27)
		clear.focus_mode = Control.FOCUS_NONE
		clear.add_theme_font_size_override("font_size", 12)
		UITheme.style_sw_button(clear, "normal", 3, 3)
		clear.pressed.connect(func():
			_capturing_action = ""
			Game.settings.set_shortcut(action, KEY_NONE)
			_refresh_shortcuts("已清除快捷键")
			_emit_changed())
		row.add_child(clear)
		clear.visible = SettingsSystem.EXPLORATION_SHORTCUTS[action][1] == KEY_NONE

	_shortcut_message = Label.new()
	_shortcut_message.add_theme_font_size_override("font_size", 12)
	_shortcut_message.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	parent.add_child(_shortcut_message)
	_refresh_shortcuts()
	visibility_changed.connect(func():
		_capturing_action = ""
		_refresh_shortcuts())

func _begin_shortcut_capture(action: String) -> void:
	_capturing_action = action
	_refresh_shortcuts("请按一个新键，Esc 取消")

func _refresh_shortcuts(message: String = "点击键位修改，× 清除可选键。") -> void:
	for action: String in _key_buttons:
		var btn: Button = _key_buttons[action]
		btn.text = "请按键…" if action == _capturing_action else Game.settings.shortcut_label(action)
	if _shortcut_message != null:
		_shortcut_message.text = message

func _input(event: InputEvent) -> void:
	if not visible or _capturing_action.is_empty() or not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	var key: InputEventKey = event
	if not key.pressed or key.echo:
		return
	var code: int = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	if code == KEY_ESCAPE:
		_capturing_action = ""
		_refresh_shortcuts("已取消修改")
		return
	if key.ctrl_pressed or key.alt_pressed or key.shift_pressed or key.meta_pressed:
		_refresh_shortcuts("请输入单键，Esc 取消")
		return
	var error := Game.settings.set_shortcut(_capturing_action, code)
	if not error.is_empty():
		_refresh_shortcuts(error)
		return
	_capturing_action = ""
	_refresh_shortcuts("快捷键已保存")
	_emit_changed()

func _hairline() -> ColorRect:
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(0, 1)
	line.color = Color(0.769, 0.604, 0.322, 0.38)
	return line

func _section(text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(4, 18)
	dot.color = UITheme.SW_CINNABAR
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", UITheme.SW_INK)
	row.add_child(l)
	return row

func _option_row(parent: VBoxContainer, label: String, options: Array, selected: int) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(148, 0)
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var opt := OptionButton.new()
	opt.custom_minimum_size = Vector2(210, 36)
	for i in options.size():
		opt.add_item(String(options[i]), i)
	opt.select(clampi(selected, 0, options.size() - 1))
	row.add_child(opt)
	return opt

func _slider_row(parent: VBoxContainer, label: String, _hint: String,
		minv: float, maxv: float, step: float, value: int) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	parent.add_child(row)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(148, 0)
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)

	var slider := HSlider.new()
	slider.min_value = minv
	slider.max_value = maxv
	slider.step = step
	slider.value = value
	slider.custom_minimum_size = Vector2(220, 26)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)

	var val_pill := PanelContainer.new()
	val_pill.custom_minimum_size = Vector2(56, 28)
	val_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_CELADON, 0.65),
		Color(UITheme.SW_BRASS, 0.42), 1, 10, 3))
	row.add_child(val_pill)

	var v := Label.new()
	v.text = "%d" % value
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_theme_font_size_override("font_size", 13)
	v.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	val_pill.add_child(v)

	slider.value_changed.connect(func(val):
		v.text = "%d" % int(val)
		_on_setting_changed())
	return slider

func _load_to_ui() -> void:
	_fullscreen_check.button_pressed = Game.settings.fullscreen
	_zoom_slider.value = Game.settings.zoom
	_precision_option.select(0 if Game.settings.precision == "hd" else 1)
	_master_slider.value = Game.settings.master_volume
	_music_slider.value = Game.settings.music_volume
	_sfx_slider.value = Game.settings.sfx_volume
	_shoutlang_option.select(clampi(Game.settings.shoutlang - 1, 0, 4))
	_shouting_option.select(clampi(Game.settings.shouting, 0, 3))
	_walk_option.select(clampi(Game.settings.walk_kind, 0, 1))
	if _touch_mode_option != null:
		_touch_mode_option.select(clampi(Game.settings.touch_move_mode, 0, 2))
	_minimap_check.button_pressed = Game.settings.show_minimap
	_minimap_slider.value = Game.settings.minimap_size
	_follow_main_slider.value = Game.settings.follow_main
	_follow_sub_slider.value = Game.settings.follow_sub
	_frame_slider.value = Game.settings.frame_ms
	_battle_delay_slider.value = Game.settings.battle_delay_ms

func _on_fullscreen_toggled(on: bool) -> void:
	Game.settings.fullscreen = on
	Game.settings.apply()
	Game.settings.save()
	_emit_changed()

func _on_precision_selected(idx: int) -> void:
	Game.settings.precision = "hd" if idx == 0 else "1x"
	Game.settings.save()
	_emit_changed()

func _on_setting_changed() -> void:
	Game.settings.zoom = int(_zoom_slider.value)
	Game.settings.master_volume = int(_master_slider.value)
	Game.settings.music_volume = int(_music_slider.value)
	Game.settings.sfx_volume = int(_sfx_slider.value)
	Game.settings.minimap_size = int(_minimap_slider.value)
	Game.settings.follow_main = int(_follow_main_slider.value)
	Game.settings.follow_sub = int(_follow_sub_slider.value)
	Game.settings.frame_ms = int(_frame_slider.value)
	Game.settings.battle_delay_ms = int(_battle_delay_slider.value)
	Game.settings.apply()
	AudioManager.apply_volumes()
	Game.settings.save()
	_emit_changed()

func _emit_changed() -> void:
	if Game.has_signal("settings_changed"):
		Game.settings_changed.emit()

func _close() -> void:
	if visible:
		hide()
		closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
