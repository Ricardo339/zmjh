## 通关结局面板（Round 10）：ED 演出（存在 video/ED.ogv 时）+ 通关结算卡 + 返回标题 / 结束游戏。
## 原版 instruct_62 流程：PlayMPEG("ED.mp4") → TalkEx 恭喜通关 → Cls → Menu_Restart（返回标题 / 结束游戏）。
## 本面板作为事件层 ui_ending() 的前台界面，玩家选择后发出 finished(action)：
##   "title" = 返回标题（主菜单）；"quit" = 结束游戏。
extends Control

signal finished(action: String)

var _data: Dictionary = {}
var _video: VideoStreamPlayer = null
var _card: Control = null
var _summary_label: Label = null
var _achievement_label: Label = null
var _done := false
var action_taken := ""

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UITheme.make_sw_theme()
	_build()
	_start_intro()

func _build() -> void:
	var veil := ColorRect.new()
	veil.name = "EndingVeil"
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.05, 0.08, 0.09, 0.94)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(veil)

	var center := CenterContainer.new()
	center.name = "EndingCenter"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var card := PanelContainer.new()
	card.name = "EndingCard"
	card.custom_minimum_size = Vector2(MobileUI.size_for(1120, 960) if MobileUI.active else 860, 0)
	card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE, 0.97), UITheme.SW_BRASS, 2, 28, 24, 28, 10))
	center.add_child(card)
	_card = card

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	card.add_child(col)

	var seal := PanelContainer.new()
	seal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	seal.custom_minimum_size = Vector2(52, 52)
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 2, 6, 6))
	col.add_child(seal)
	var seal_lbl := Label.new()
	seal_lbl.text = "终"
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_size_override("font_size", 24)
	seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal.add_child(seal_lbl)

	var title := Label.new()
	title.name = "EndingTitle"
	title.text = "逐梦江湖行 · 终章"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title.add_theme_font_override("font", UITheme.load_font())
	col.add_child(title)

	var sub := Label.new()
	sub.text = "十四天书齐聚 · 宿命之战落幕"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	col.add_child(sub)

	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 1)
	rule.color = Color(0.769, 0.604, 0.322, 0.45)
	col.add_child(rule)

	var summary := Label.new()
	summary.name = "EndingSummary"
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_font_size_override("font_size", 17)
	summary.add_theme_color_override("font_color", UITheme.SW_INK)
	col.add_child(summary)
	_summary_label = summary

	var ach_label := Label.new()
	ach_label.name = "EndingAchievements"
	ach_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ach_label.add_theme_font_size_override("font_size", 15)
	ach_label.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	col.add_child(ach_label)
	_achievement_label = ach_label

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	col.add_child(row)

	var btn_title := Button.new()
	btn_title.name = "BackToTitleButton"
	btn_title.text = "返回标题"
	btn_title.custom_minimum_size = Vector2(190, 46)
	btn_title.add_theme_font_size_override("font_size", 18)
	UITheme.style_sw_button(btn_title, "cinnabar", 18, 10)
	btn_title.pressed.connect(func(): _finish("title"))
	row.add_child(btn_title)

	var btn_quit := Button.new()
	btn_quit.name = "QuitGameButton"
	btn_quit.text = "结束游戏"
	btn_quit.custom_minimum_size = Vector2(190, 46)
	btn_quit.add_theme_font_size_override("font_size", 18)
	UITheme.style_sw_button(btn_quit, "normal", 18, 10)
	btn_quit.pressed.connect(func(): _finish("quit"))
	row.add_child(btn_quit)
	if MobileUI.active:
		MobileUI.readable(card, MobileUI.size_for(24, 20), MobileUI.size_for(62, 52))

	_refresh_text()

func _set_text_safe(label: Label, text: String) -> void:
	if label != null and is_instance_valid(label):
		label.text = text

func _refresh_text() -> void:
	var hero_name := String(_data.get("hero_name", "少侠"))
	var tpl_name := String(_data.get("template_name", "通用主角"))
	var std_id := int(_data.get("standard", 0))
	var difficulty := int(_data.get("difficulty", 1))
	var mode := int(_data.get("mode", 0))
	var mode_names := ["普通", "单通", "娱乐", "娱单"]
	var mode_text := String(mode_names[clampi(mode, 0, mode_names.size() - 1)])
	var books := int(_data.get("books", 15))
	var lines: Array = []
	lines.append("主角：%s" % hero_name)
	lines.append("流派：%s%s" % [tpl_name, ("（标准 · %d）" % std_id) if std_id > 0 else ""])
	lines.append("难度：%d    模式：%s    天书：%d / 15" % [difficulty, mode_text, books])
	lines.append("")
	var ending_lines: Array = _data.get("ending_lines", [])
	for l in ending_lines:
		lines.append(str(l))
	_set_text_safe(_summary_label, "\n".join(PackedStringArray(lines)))
	var ach_names: Array = []
	for a in _data.get("achievements", []):
		if a is Dictionary:
			ach_names.append(String((a as Dictionary).get("name", "")))
		elif a != null:
			ach_names.append(str(a))
	var ach_text := "本次通关已解锁成就：%s" % "、".join(PackedStringArray(ach_names)) if not ach_names.is_empty() else "本次通关暂未解锁新成就。"
	_set_text_safe(_achievement_label, ach_text)

func _start_intro() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if DisplayServer.get_name() != "headless":
		if tree != null and tree.root != null:
			var am := tree.root.get_node_or_null("AudioManager")
			if am != null and am.has_method("play_ending_bgm"):
				am.call("play_ending_bgm")
		var vpath := AssetLoader.resolve("video/ED.ogv")
		if ResourceLoader.exists(vpath):
			_video = VideoStreamPlayer.new()
			_video.name = "EndingVideo"
			_video.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_video.expand = true
			_video.stream = load(vpath)
			add_child(_video)
			_video.finished.connect(_on_video_done)
			_video.play()
			if _card != null:
				_card.visible = false
			return
	_show_card()

func _show_card() -> void:
	if _card != null and is_instance_valid(_card):
		_card.visible = true
	_refresh_text()

func _on_video_done() -> void:
	if _video != null and is_instance_valid(_video):
		_video.stop()
		_video.queue_free()
	_video = null
	_show_card()

func _skip_video() -> void:
	if _video != null:
		_on_video_done()

func _input(event: InputEvent) -> void:
	if _done or _video == null:
		return
	var skip := false
	if event is InputEventKey and event.pressed and not event.echo:
		skip = true
	elif event is InputEventMouseButton and event.pressed:
		skip = true
	if skip:
		_skip_video()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()

## 供探针 / 外部程序直接模拟玩家选择；同时发出 finished 信号。
func trigger_action(action: String) -> void:
	_finish(action)

func _finish(action: String) -> void:
	if _done:
		return
	_done = true
	action_taken = action
	finished.emit(action)
