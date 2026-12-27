## 战斗录像回放面板（Round 80 / M3，Menu_RePlay / ShowMenuReplay 单机版）。
## 列表来源 ReplaySystem.list_records（胜/败/全部），选中后按关键帧逐步展示战场与行动文字。
class_name ReplayPanel
extends Control

signal closed

const ReplaySystemScript := preload("res://scripts/data/replay_system.gd")

## 简易战场回放画布：按 64×? 网格比例画出单位圆点 + 生命条 + 姓名。
class ReplayCanvas:
	extends Control
	var step: Dictionary = {}

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.92, 0.90, 0.84, 0.96), true)
		draw_rect(Rect2(4, 4, size.x - 8, size.y - 8), Color(UITheme.SW_BRASS, 0.55), false, 1.5)
		var units: Variant = step.get("units", [])
		if not (units is Array) or (units as Array).is_empty():
			draw_string(UITheme.load_font(), Vector2(18, 34), "（无关键帧数据）", HORIZONTAL_ALIGNMENT_LEFT, -1, MobileUI.size_for(22, 18) if MobileUI.active else 16, UITheme.SW_INK_MUTED)
			return
		var min_x := 999
		var min_y := 999
		var max_x := 0
		var max_y := 0
		for uv in (units as Array):
			if not (uv is Dictionary):
				continue
			var u: Dictionary = uv as Dictionary
			min_x = mini(min_x, int(u.get("x", 0)))
			min_y = mini(min_y, int(u.get("y", 0)))
			max_x = maxi(max_x, int(u.get("x", 0)))
			max_y = maxi(max_y, int(u.get("y", 0)))
		var span_x := maxf(1.0, float(max_x - min_x))
		var span_y := maxf(1.0, float(max_y - min_y))
		var pad := 52.0
		var w := maxf(1.0, size.x - pad * 2.0)
		var h := maxf(1.0, size.y - pad * 2.0)
		var scale := minf(w / span_x, h / span_y)
		var font := UITheme.load_font()
		for uv in (units as Array):
			if not (uv is Dictionary):
				continue
			var u: Dictionary = uv as Dictionary
			var ux := pad + (float(int(u.get("x", 0)) - min_x)) * scale
			var uy := pad + (float(int(u.get("y", 0)) - min_y)) * scale
			var pos := Vector2(ux, uy)
			var alive := bool(u.get("alive", false))
			var team := String(u.get("team", ""))
			var col := Color(0.14, 0.46, 0.42) if team == "ally" else UITheme.SW_CINNABAR
			if not alive:
				col = Color(0.62, 0.60, 0.56, 0.65)
			draw_circle(pos, 12.0 if alive else 8.0, col)
			draw_arc(pos, 12.0, 0.0, TAU, 18, Color(UITheme.SW_IVORY_PURE, 0.90), 1.4)
			var hp := int(u.get("hp", 0))
			var mhp := maxi(1, int(u.get("max_hp", 1)))
			var bar_w := 44.0
			var bar := Rect2(pos.x - bar_w * 0.5, pos.y + 15, bar_w, 5)
			draw_rect(bar, Color(0.76, 0.72, 0.65, 0.85), true)
			var frac := clampf(float(hp) / float(mhp), 0.0, 1.0)
			draw_rect(Rect2(bar.position, Vector2(bar_w * frac, 5)), Color(0.18, 0.58, 0.42) if alive else Color(0.48, 0.46, 0.42), true)
			var nm := String(u.get("name", ""))
			if nm.length() > 7:
				nm = nm.substr(0, 7)
			draw_string(font, pos + Vector2(-26, -17), "%s %d/%d" % [nm, hp, mhp], HORIZONTAL_ALIGNMENT_LEFT, -1, MobileUI.size_for(17, 14) if MobileUI.active else 11, UITheme.SW_INK)

var _backdrop: ColorRect
var _card: PanelContainer
var _filter_label: Label
var _list_box: VBoxContainer
var _viewer_title: Label
var _viewer_info: Label
var _canvas: ReplayCanvas
var _step_label: Label
var _action_label: Label
var _log_label: Label
var _play_btn: Button
var _step_btn: Button
var _live_btn: Button
var _live_battle: Node = null
var _live_host_hidden: CanvasItem = null

var _filter: int = 0
var _records: Array = []
var _current_file: String = ""
var _record: Dictionary = {}
var _step_idx: int = 0
var _playing: bool = false
var _play_acc: float = 0.0
var _built: bool = false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.make_sw_theme()
	_build()
	_built = true
	refresh()

func open() -> void:
	if not _built:
		_build()
		_built = true
	refresh()
	show()
	modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.16)

func _build() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.04, 0.07, 0.08, 0.68)
	add_child(_backdrop)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28 if MobileUI.active else 74)
	margin.add_theme_constant_override("margin_right", 28 if MobileUI.active else 74)
	margin.add_theme_constant_override("margin_top", 18 if MobileUI.active else 46)
	margin.add_theme_constant_override("margin_bottom", 18 if MobileUI.active else 36)
	add_child(margin)
	if MobileUI.active:
		MobileUI.protect_edges(margin)
	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE, 0.96), UITheme.SW_BRASS, 2, 42, 34, 24, 10))
	margin.add_child(_card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_card.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	var title := Label.new()
	title.text = "战斗录像 · 战报回放"
	title.add_theme_font_override("font", UITheme.load_font())
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_filter_label = Label.new()
	_filter_label.add_theme_font_size_override("font_size", 16)
	_filter_label.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	head.add_child(_filter_label)
	for fdef in [[0, "全部"], [1, "胜场"], [2, "败场"]]:
		var fb := Button.new()
		fb.text = String(fdef[1])
		UITheme.style_sw_button(fb, "normal", 15, 6)
		var fv: int = int(fdef[0])
		fb.pressed.connect(func() -> void:
			_filter = fv
			refresh())
		head.add_child(fb)
	var close_btn := Button.new()
	close_btn.text = "返回" if MobileUI.active else "关闭 (Esc)"
	UITheme.style_sw_button(close_btn, "normal", 15, 6)
	close_btn.pressed.connect(_close)
	head.add_child(close_btn)

	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = UITheme.SW_BRASS
	col.add_child(rule)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)

	var list_scroll := ScrollContainer.new()
	list_scroll.custom_minimum_size = Vector2(MobileUI.size_for(440, 380) if MobileUI.active else 320, 0 if MobileUI.active else 440)
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if MobileUI.active:
		MobileUI.touch_scroll(list_scroll)
	body.add_child(list_scroll)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 5)
	list_scroll.add_child(_list_box)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	body.add_child(right)
	_viewer_title = Label.new()
	_viewer_title.text = "请选择左侧录像"
	_viewer_title.add_theme_font_override("font", UITheme.load_font())
	_viewer_title.add_theme_font_size_override("font_size", 20)
	_viewer_title.add_theme_color_override("font_color", UITheme.SW_INK)
	right.add_child(_viewer_title)
	_viewer_info = Label.new()
	_viewer_info.add_theme_font_size_override("font_size", 14)
	_viewer_info.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	right.add_child(_viewer_info)
	_canvas = ReplayCanvas.new()
	_canvas.custom_minimum_size = Vector2(520, 280)
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_canvas)
	_action_label = Label.new()
	_action_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action_label.add_theme_font_size_override("font_size", 16)
	_action_label.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	right.add_child(_action_label)
	var ctrl := HBoxContainer.new()
	ctrl.add_theme_constant_override("separation", 8)
	right.add_child(ctrl)
	var prev_btn := Button.new()
	prev_btn.text = "◀ 上一帧"
	UITheme.style_sw_button(prev_btn, "normal", 15, 6)
	prev_btn.pressed.connect(prev_step)
	ctrl.add_child(prev_btn)
	_play_btn = Button.new()
	_play_btn.text = "▶ 播放"
	UITheme.style_sw_button(_play_btn, "cinnabar", 15, 6)
	_play_btn.pressed.connect(toggle_play)
	ctrl.add_child(_play_btn)
	_step_btn = Button.new()
	_step_btn.text = "下一帧 ▶"
	UITheme.style_sw_button(_step_btn, "normal", 15, 6)
	_step_btn.pressed.connect(next_step)
	ctrl.add_child(_step_btn)
	_live_btn = Button.new()
	_live_btn.text = "🎬 观看完整战斗"
	UITheme.style_sw_button(_live_btn, "cinnabar", 15, 6)
	_live_btn.pressed.connect(launch_live_replay)
	ctrl.add_child(_live_btn)
	_step_label = Label.new()
	_step_label.add_theme_font_size_override("font_size", 15)
	_step_label.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	_step_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_step_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ctrl.add_child(_step_label)
	var log_scroll := ScrollContainer.new()
	log_scroll.custom_minimum_size = Vector2(0, MobileUI.size_for(110, 92) if MobileUI.active else 92)
	log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if MobileUI.active:
		MobileUI.touch_scroll(log_scroll)
	right.add_child(log_scroll)
	_log_label = Label.new()
	_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_log_label.add_theme_font_size_override("font_size", 13)
	_log_label.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	log_scroll.add_child(_log_label)
	if MobileUI.active:
		_canvas.custom_minimum_size = Vector2(360, 180)
		MobileUI.readable(_card, MobileUI.size_for(22, 19), MobileUI.size_for(54, 46))

func refresh() -> void:
	if not _built:
		return
	_records = ReplaySystemScript.list_records(_filter)
	for c in _list_box.get_children():
		c.queue_free()
	_filter_label.text = ["全部", "胜场", "败场", "和局"][clampi(_filter, 0, 3)]
	if _records.is_empty():
		var lbl := Label.new()
		lbl.text = "暂无符合条件的战斗录像。\n（完成一场战斗后会自动录制）"
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.custom_minimum_size = Vector2(MobileUI.size_for(380, 320) if MobileUI.active else 280, 0)
		lbl.add_theme_font_size_override("font_size", MobileUI.size_for(22, 19) if MobileUI.active else 15)
		lbl.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		_list_box.add_child(lbl)
		return
	for i in _records.size():
		var rec: Dictionary = _records[i]
		var btn := Button.new()
		var live_tag := " · 可完整回放" if bool(rec.get("live", false)) else " · 简报"
		btn.text = "%s\n%d 帧%s · 种子 %d" % [
			String(rec.get("display_name", rec.get("title", ""))),
			int(rec.get("step_count", 0)), live_tag, int(rec.get("seed", 0))]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.custom_minimum_size = Vector2(0, MobileUI.size_for(78, 64) if MobileUI.active else 52)
		if MobileUI.active:
			btn.add_theme_font_size_override("font_size", MobileUI.size_for(22, 18))
		UITheme.style_sw_button(btn, "normal", 14, 5)
		var file: String = String(rec.get("file", ""))
		btn.pressed.connect(func() -> void: _select_file(file))
		_list_box.add_child(btn)
	if _current_file.is_empty() and not _records.is_empty():
		_select_file(String((_records[0] as Dictionary).get("file", "")))

func get_list() -> Array:
	if not _built:
		refresh()
	return _records.duplicate(true)

## 供探针/外部调用：切换胜败筛选并选中指定录像文件。
func set_filter(filter_result: int) -> void:
	_filter = filter_result
	refresh()

func select_file(file: String) -> void:
	_select_file(file)

func _select_file(file: String) -> void:
	_current_file = file
	_record = ReplaySystemScript.load_record(file)
	_step_idx = 0
	_playing = false
	if is_instance_valid(_play_btn):
		_play_btn.text = "▶ 播放"
	_render_step()

func get_current_step() -> Dictionary:
	var steps_v: Variant = _record.get("steps", [])
	if not (steps_v is Array) or (steps_v as Array).is_empty():
		return {}
	var arr: Array = steps_v
	return arr[clampi(_step_idx, 0, arr.size() - 1)] as Dictionary

func get_state() -> Dictionary:
	return {
		"file": _current_file,
		"step": _step_idx,
		"step_count": (_record.get("steps", []) as Array).size() if _record.get("steps", null) is Array else 0,
		"playing": _playing,
		"filter": _filter,
		"records": _records.size(),
	}

func _render_step() -> void:
	if not _built:
		return
	var steps_v: Variant = _record.get("steps", [])
	var steps: Array = steps_v if steps_v is Array else []
	if _record.is_empty() or steps.is_empty():
		_viewer_title.text = "请选择左侧录像" if _record.is_empty() else "该录像没有关键帧"
		_viewer_info.text = ""
		if is_instance_valid(_live_btn):
			var live_empty_ok := (not _record.is_empty()) and bool(ReplaySystemScript.has_live_replay(_record))
			_live_btn.disabled = not live_empty_ok
			_live_btn.text = "🎬 观看完整战斗" if live_empty_ok else "仅文字简报（旧版）"
		_canvas.step = {}
		_canvas.queue_redraw()
		_action_label.text = ""
		_step_label.text = ""
		_log_label.text = ""
		return
	_step_idx = clampi(_step_idx, 0, steps.size() - 1)
	var step: Dictionary = steps[_step_idx]
	_viewer_title.text = String(_record.get("display_name", _record.get("title", "")))
	var live_ok := bool(ReplaySystemScript.has_live_replay(_record))
	if is_instance_valid(_live_btn):
		_live_btn.disabled = not live_ok
		_live_btn.text = "🎬 观看完整战斗" if live_ok else "仅文字简报（旧版）"
		_live_btn.tooltip_text = "进入真实战斗画面完整重演整场战斗" if live_ok else "该旧版录像未记录战前快照与操作指令，仅支持下方简报浏览"
	_viewer_info.text = "战斗 #%d · 随机种子 %d · 结果：%s · %s" % [
		int(_record.get("warid", -1)), int(_record.get("seed", 0)),
		String(_record.get("result_title", "进行中")),
		"支持真·战场重演（%d 条操作）" % ((_record.get("events", []) as Array).size() if _record.get("events", null) is Array else 0) if live_ok else "旧版关键帧简报"]
	_canvas.step = step
	_canvas.queue_redraw()
	_action_label.text = String(step.get("text", ""))
	_step_label.text = "第 %d / %d 帧" % [_step_idx + 1, steps.size()]
	var lines: Array[String] = []
	for i in steps.size():
		var st: Dictionary = steps[i]
		var prefix := "▶ " if i == _step_idx else "  "
		lines.append("%s%d. %s" % [prefix, i + 1, String(st.get("text", ""))])
	_log_label.text = "\n".join(lines.slice(maxi(0, _step_idx - 4), mini(steps.size(), _step_idx + 6)))

func next_step() -> void:
	var steps_v: Variant = _record.get("steps", [])
	if not (steps_v is Array) or (steps_v as Array).is_empty():
		return
	if _step_idx < (steps_v as Array).size() - 1:
		_step_idx += 1
		_render_step()
	else:
		_playing = false
		if is_instance_valid(_play_btn):
			_play_btn.text = "▶ 播放"

func prev_step() -> void:
	if _step_idx > 0:
		_step_idx -= 1
		_render_step()

func set_step(idx: int) -> void:
	var steps_v: Variant = _record.get("steps", [])
	if not (steps_v is Array) or (steps_v as Array).is_empty():
		return
	_step_idx = clampi(idx, 0, (steps_v as Array).size() - 1)
	_render_step()

func toggle_play() -> void:
	var steps_v: Variant = _record.get("steps", [])
	if not (steps_v is Array) or (steps_v as Array).is_empty():
		return
	_playing = not _playing
	_play_acc = 0.0
	if _playing and _step_idx >= (steps_v as Array).size() - 1:
		_step_idx = 0
		_render_step()
	if is_instance_valid(_play_btn):
		_play_btn.text = "⏸ 暂停" if _playing else "▶ 播放"

func _process(delta: float) -> void:
	if not visible or not _playing:
		return
	_play_acc += delta
	if _play_acc >= 0.7:
		_play_acc = 0.0
		next_step()

func launch_live_replay() -> bool:
	if _record.is_empty() or not ReplaySystemScript.has_live_replay(_record):
		return false
	if is_instance_valid(_live_battle):
		return false
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var req: Dictionary = ReplaySystemScript.build_playback_request(_record)
	if req.is_empty():
		return false
	var battle_scene_res: PackedScene = load("res://scenes/battle.tscn")
	if battle_scene_res == null:
		return false
	var battle := battle_scene_res.instantiate()
	if battle == null or not battle.has_method("configure") or not battle.has_signal("battle_finished"):
		if battle != null:
			battle.queue_free()
		return false
	_playing = false
	if is_instance_valid(_play_btn):
		_play_btn.text = "▶ 播放"
	_live_battle = battle
	var cur := tree.current_scene
	if cur is CanvasItem and cur != self:
		_live_host_hidden = cur as CanvasItem
		_live_host_hidden.hide()
	hide()
	battle.call("configure", req)
	battle.connect("battle_finished", _on_live_replay_finished, CONNECT_ONE_SHOT)
	tree.root.add_child(battle)
	return true

func _on_live_replay_finished(result: Variant) -> void:
	_live_battle = null
	var action := String((result as Dictionary).get("replay_action", "exit")) if result is Dictionary else "exit"
	if action == "restart":
		call_deferred("launch_live_replay")
		return
	if is_instance_valid(_live_host_hidden):
		_live_host_hidden.show()
		_live_host_hidden = null
	if AudioManager != null and AudioManager.has_method("restore_pre_battle_bgm"):
		AudioManager.restore_pre_battle_bgm()
	show()

func _close() -> void:
	_playing = false
	hide()
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_left"):
		prev_step()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		next_step()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept"):
		toggle_play()
		get_viewport().set_input_as_handled()
