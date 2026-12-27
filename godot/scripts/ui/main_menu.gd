## 主菜单：标题 + 开始新游戏 / 继续 / 播放 OP / 设置 / 退出；宋瓷天青月白晨岚半透左栏 + 朱砂印章 + 鎏金细线 + 思源宋体。
## 布局全部走容器与锚点，保留右侧山水画卷呼吸感。
class_name MainMenu
extends Control

const SaveLoadPanelScript := preload("res://scripts/ui/save_load_panel.gd")
const AchievementPanelScript := preload("res://scripts/ui/achievement_panel.gd")
const ReplayPanelScript := preload("res://scripts/ui/replay_panel.gd")
const BossRushPanelScript := preload("res://scripts/ui/boss_rush_panel.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const APP_VERSION := "v1.2.1"

var settings_panel: Control
var save_load_panel: Control
var achievement_panel: Control
var replay_panel: Control
var boss_rush_panel: Control
var _video_player: VideoStreamPlayer

func _ready() -> void:
	DialogueBox.clear_history()
	theme = UITheme.make_sw_theme()
	_build_background()
	_build_menu()
	AudioManager.play_main_menu_bgm()
	# 入场淡入
	var m: Color = self.modulate
	m.a = 0.0
	self.modulate = m
	var tw: Tween = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.5)

func _build_background() -> void:
	var bg: Texture2D = AssetLoader.load_first(PackedStringArray(["ui/pic/bg_title.png", "ui/pic/title.png"]))
	if bg:
		var bg_rect := TextureRect.new()
		bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_rect.texture = bg
		bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg_rect)
	else:
		var bg_rect := ColorRect.new()
		bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg_rect.color = UITheme.SW_IVORY
		bg_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg_rect)

	# 古旧茶宣晨岚渐隐薄纱：左侧柔和衬底，右侧渐隐留出山水意境
	var grad := Gradient.new()
	grad.set_color(0, Color(UITheme.SW_IVORY, 0.86))
	grad.add_point(0.36, Color(UITheme.SW_IVORY, 0.62))
	grad.add_point(0.62, Color(UITheme.SW_IVORY, 0.22))
	grad.set_color(1, Color(UITheme.SW_IVORY, 0.04))
	var grad_tex := GradientTexture2D.new()
	grad_tex.gradient = grad
	grad_tex.fill_from = Vector2(0.0, 0.5)
	grad_tex.fill_to = Vector2(1.0, 0.5)

	var veil := TextureRect.new()
	if MobileUI.active:
		# 横屏拉伸时让遮罩平滑过渡，保留地图本身的像素纹理设置。
		veil.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		grad_tex.width = 512
		grad.set_color(1, Color(UITheme.SW_IVORY, 0.62))
		grad.set_color(3, Color(UITheme.SW_IVORY, 0.04))
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	veil.stretch_mode = TextureRect.STRETCH_SCALE
	veil.texture = grad_tex
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)

func _build_menu() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 72)
	margin.add_theme_constant_override("margin_top", 56)
	margin.add_theme_constant_override("margin_right", 72)
	margin.add_theme_constant_override("margin_bottom", 40)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	if MobileUI.active:
		MobileUI.protect_edges(margin)
		margin.add_theme_constant_override("margin_top", 18)
		margin.add_theme_constant_override("margin_bottom", 16)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 12)
	root_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(root_col)

	var left_wrap := HBoxContainer.new()
	left_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_col.add_child(left_wrap)

	# 左侧半透天青月白磨砂卷轴卡，右侧留白呼吸
	var left_card := PanelContainer.new()
	left_card.custom_minimum_size = Vector2(590, 0)
	left_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE, 0.90),
		Color(UITheme.SW_BRASS, 0.52),
		1, 36, 24, 24, 8))
	left_wrap.add_child(left_card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_card.add_child(col)

	# 标题行：朱砂印章 + 墨青主标题
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 16)
	title_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(title_row)

	var seal := PanelContainer.new()
	seal.custom_minimum_size = Vector2(58, 58)
	seal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seal.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		UITheme.SW_CINNABAR, UITheme.SW_BRASS_LIGHT, 2, 6, 6))
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(seal)

	var seal_lbl := Label.new()
	seal_lbl.text = "梦"
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_size_override("font_size", 28)
	seal_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	seal_lbl.add_theme_font_override("font", UITheme.load_font())
	seal_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal.add_child(seal_lbl)

	var title_stack := VBoxContainer.new()
	title_stack.add_theme_constant_override("separation", 2)
	title_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title_stack)

	var title := Label.new()
	title.text = "逐梦江湖行"
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title.add_theme_font_override("font", UITheme.load_font())
	title_stack.add_child(title)

	if not MobileUI.active:
		col.add_child(_spacer(10))

	# 黄铜细线分隔
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(460, 2)
	rule.color = UITheme.SW_BRASS
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(rule)

	if not MobileUI.active:
		col.add_child(_spacer(14))

	_add_menu_button(col, "开始新游戏", "", _on_new_game, true)
	if FangyuanSystemScript.has_exit_suspend():
		_add_menu_button(col, "续行 · 古月方源", "铁人休眠暂存（读取后销毁）", _on_resume_fangyuan, false)
	_add_menu_button(col, "继续游戏", _continue_hint(), _on_continue, false)
	_add_menu_button(col, "黄粱惊梦", "单人肉鸽八连战", _on_boss_rush, false)
	_add_menu_button(col, "开场动画", "", _on_play_op, false)
	_add_menu_button(col, "江湖浮生", "", _on_achievements, false)
	_add_menu_button(col, "战斗录像", "", _on_replays, false)
	_add_menu_button(col, "系统设置", "", _on_settings, false)
	_add_menu_button(col, "退出游戏", "", _on_quit, false)

	# 底部栏：半透晨岚条
	var bottom_pill := PanelContainer.new()
	bottom_pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY, 0.88),
		Color(UITheme.SW_BRASS, 0.36),
		1, 20, 8))
	bottom_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_col.add_child(bottom_pill)

	var bottom := HBoxContainer.new()
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_pill.add_child(bottom)
	var foot := Label.new()
	foot.text = "↑↓ 选择 · Enter 确认 · Esc 返回"
	foot.add_theme_font_size_override("font_size", 13)
	foot.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	foot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(foot)
	var ver := Label.new()
	ver.name = "VersionLabel"
	ver.text = APP_VERSION
	if OS.has_feature("controller_test"):
		ver.text = "v" + String(ProjectSettings.get_setting("application/config/version")) + "  手柄测试"
	ver.add_theme_font_size_override("font_size", 14)
	ver.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bottom.add_child(ver)
	if MobileUI.active:
		foot.text = "轻触选择　·　系统返回键返回上一级"
		ver.text = "Android  " + String(ProjectSettings.get_setting("application/config/version"))
		MobileUI.readable(bottom, MobileUI.size_for(21, 18))

func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

func _continue_hint() -> String:
	var latest: int = SaveSystem.latest_player_slot()
	if latest < 0:
		return ""
	var meta: Dictionary = SaveSystem.get_slot_summary(latest)
	return "%s · %s Lv.%d · %s" % [
		SaveSystem.slot_title(latest),
		String(meta.get("hero_name", "陆离")),
		int(meta.get("level", 1)),
		String(meta.get("scene_name", "大地图")),
	]

func _add_menu_button(parent: VBoxContainer, label: String, sub: String, cb: Callable, is_primary: bool = false) -> void:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(516, 50)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var base_kind: String = "cinnabar" if is_primary else "normal"
	UITheme.style_sw_button(btn, base_kind, 22, 8)
	btn.pressed.connect(func():
		AudioManager.play_sfx("Atk00")
		cb.call())
	parent.add_child(btn)

	var pad := MarginContainer.new()
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_theme_constant_override("margin_right", 24)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(row)

	var mark := Label.new()
	mark.text = "◆" if is_primary else "◇"
	mark.add_theme_font_size_override("font_size", 14)
	mark.add_theme_color_override("font_color", UITheme.SW_BRASS_LIGHT if is_primary else UITheme.SW_CINNABAR)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(mark)

	var l := Label.new()
	l.text = label
	l.add_theme_font_size_override("font_size", 22)
	l.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE if is_primary else UITheme.SW_INK)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)

	var e := Label.new()
	e.text = sub
	e.add_theme_font_size_override("font_size", 14)
	e.add_theme_color_override("font_color", Color(UITheme.SW_IVORY_PURE, 0.92) if is_primary else UITheme.SW_INK_MUTED)
	e.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	e.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(e)
	if MobileUI.active:
		btn.custom_minimum_size = Vector2(644, 62 if FangyuanSystemScript.has_exit_suspend() else 69)
		l.add_theme_font_size_override("font_size", MobileUI.size_for(35, 27))
		e.add_theme_font_size_override("font_size", MobileUI.size_for(24, 18))
		e.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	var apply_highlight := func(active: bool):
		if is_primary:
			mark.add_theme_color_override("font_color", UITheme.SW_BRASS_LIGHT)
			l.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
			e.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE if active else Color(UITheme.SW_IVORY_PURE, 0.90))
		else:
			UITheme.style_sw_button(btn, "ink" if active else "normal", 22, 10)
			mark.text = "◆" if active else "◇"
			mark.add_theme_color_override("font_color", UITheme.SW_BRASS_LIGHT if active else UITheme.SW_CINNABAR)
			l.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE if active else UITheme.SW_INK)
			e.add_theme_color_override("font_color", UITheme.SW_CELADON if active else UITheme.SW_INK_MUTED)

	btn.mouse_entered.connect(func(): apply_highlight.call(true))
	btn.mouse_exited.connect(func():
		if not btn.has_focus():
			apply_highlight.call(false))
	btn.focus_entered.connect(func(): apply_highlight.call(true))
	btn.focus_exited.connect(func(): apply_highlight.call(false))

func _on_new_game() -> void:
	Game.change_scene("res://scenes/new_game.tscn")

func _on_continue() -> void:
	if SaveSystem.has_any_player_slot():
		if save_load_panel == null:
			save_load_panel = SaveLoadPanelScript.new()
			add_child(save_load_panel)
		save_load_panel.open("load")
	elif FangyuanSystemScript.has_exit_suspend():
		_on_resume_fangyuan()
	else:
		_flash("暂无存档，请先开始新游戏")

func _on_resume_fangyuan() -> void:
	var payload: Dictionary = FangyuanSystemScript.consume_exit_suspend()
	if payload.is_empty():
		_flash("铁人休眠暂存不存在或已消耗")
		return
	Game.apply_save_payload(payload, true)

func _on_settings() -> void:
	if settings_panel == null:
		settings_panel = preload("res://scenes/settings_panel.tscn").instantiate()
		add_child(settings_panel)
	settings_panel.show()

func _on_quit() -> void:
	Game.request_quit()

## 播放开场 OP（Ogg Theora；mp4 不被 Godot 4.8 导入，已排除出 pck）
func _on_play_op() -> void:
	_play_video("OP")

## Round 80：江湖浮生（成就图鉴面板）
func _on_achievements() -> void:
	if achievement_panel == null:
		achievement_panel = AchievementPanelScript.new()
		add_child(achievement_panel)
	achievement_panel.open()

## Round 80：战斗录像回放面板
func _on_replays() -> void:
	if replay_panel == null:
		replay_panel = ReplayPanelScript.new()
		add_child(replay_panel)
	replay_panel.open()

## v1.1.0：黄粱惊梦（单人肉鸽八连战）
func _on_boss_rush() -> void:
	if boss_rush_panel == null:
		boss_rush_panel = BossRushPanelScript.new()
		add_child(boss_rush_panel)
	boss_rush_panel.open()

## 通关 ED 播放器接口（通关流程尚未实现，先就位）
func play_ending_video() -> void:
	_play_video("ED")

func _play_video(video_id: String) -> void:
	_close_video()
	var path: String = AssetLoader.resolve("video/%s.ogv" % video_id)
	if not ResourceLoader.exists(path):
		_flash("动画资源缺失")
		return
	var vp := VideoStreamPlayer.new()
	vp.set_anchors_preset(Control.PRESET_FULL_RECT)
	vp.expand = true
	vp.stream = load(path)
	vp.finished.connect(_close_video)
	add_child(vp)
	_video_player = vp
	vp.play()

func _close_video() -> void:
	if _video_player and is_instance_valid(_video_player):
		_video_player.stop()
		_video_player.queue_free()
	_video_player = null

func _unhandled_input(event: InputEvent) -> void:
	if _video_player and event.is_action_pressed("ui_cancel"):
		_close_video()

func _flash(text: String) -> void:
	var holder := CenterContainer.new()
	holder.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	holder.offset_top = -140.0
	holder.offset_bottom = -80.0
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)

	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY_PURE, 0.96), UITheme.SW_CINNABAR, 2, 24, 10))
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(pill)

	var hint := Label.new()
	hint.text = text
	hint.add_theme_font_override("font", UITheme.load_font())
	hint.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	hint.add_theme_font_size_override("font_size", 18)
	pill.add_child(hint)

	var tw: Tween = create_tween()
	tw.tween_interval(1.8)
	tw.tween_callback(holder.queue_free)
