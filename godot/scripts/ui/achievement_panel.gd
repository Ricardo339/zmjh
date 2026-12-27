## 成就图鉴 / 解锁进度面板（Round 80 / M3）。
## 数据：ContentDB achievements.json（Achievements.Config/order）+ AchievementsSystem 本地解锁态。
## 入口：主菜单「江湖浮生」。
class_name AchievementPanel
extends Control

signal closed

const AchScript := preload("res://scripts/data/achievements_system.gd")

var _backdrop: ColorRect
var _card: PanelContainer
var _count_label: Label
var _list_box: VBoxContainer
var _detail_title: Label
var _detail_desc: Label
var _detail_state: Label
var _empty_label: Label
var _scroll: ScrollContainer
var _entries: Array = []
var _selected_idx: int = -1
var _built: bool = false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UITheme.make_sw_theme()
	_build()
	_built = true
	refresh()

func _db() -> Node:
	return get_node_or_null("/root/ContentDB")

## 供探针/界面使用的成就条目：按 order 排序，附带解锁态。
func get_entries() -> Array:
	var db := _db()
	if db == null:
		return []
	var meta_v: Variant = db.call("get_all_achievements") if db.has_method("get_all_achievements") else {}
	var order_v: Variant = db.call("get_achievement_order") if db.has_method("get_achievement_order") else []
	var meta: Dictionary = meta_v if meta_v is Dictionary else {}
	var order: Array = order_v if order_v is Array else []
	var ids: Array = []
	for k in order:
		var sid := String(k)
		if meta.has(sid) and not ids.has(sid):
			ids.append(sid)
	for k in meta.keys():
		var sid2 := String(k)
		if not ids.has(sid2):
			ids.append(sid2)
	ids.sort_custom(func(a, b):
		var ra: Dictionary = meta.get(a, {}) if meta.get(a, null) is Dictionary else {}
		var rb: Dictionary = meta.get(b, {}) if meta.get(b, null) is Dictionary else {}
		var oa := int(ra.get("order", 999999))
		var ob := int(rb.get("order", 999999))
		if oa != ob:
			return oa < ob
		return String(a) < String(b))
	var out: Array = []
	for sid_v in ids:
		var sid := String(sid_v)
		var rec: Dictionary = meta.get(sid, {}) if meta.get(sid, null) is Dictionary else {}
		var unlocked: bool = AchScript.is_unlocked(sid)
		var lv: int = AchScript.get_unlocked_level(sid) if unlocked else 0
		var nm: String = AchScript.get_display_name(sid) if unlocked else String(rec.get("name", sid))
		out.append({
			"id": sid,
			"name": nm,
			"base_name": String(rec.get("name", sid)),
			"desc": String(rec.get("desc", "")),
			"order": int(rec.get("order", 999999)),
			"unlocked": unlocked,
			"level": lv,
		})
	return out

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
	_backdrop.color = Color(0.04, 0.07, 0.08, 0.66)
	add_child(_backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 32 if MobileUI.active else 90)
	margin.add_theme_constant_override("margin_right", 32 if MobileUI.active else 90)
	margin.add_theme_constant_override("margin_top", 20 if MobileUI.active else 54)
	margin.add_theme_constant_override("margin_bottom", 20 if MobileUI.active else 46)
	add_child(margin)
	if MobileUI.active:
		MobileUI.protect_edges(margin)

	_card = PanelContainer.new()
	_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY_PURE, 0.96), UITheme.SW_BRASS, 2, 44, 36, 26, 10))
	margin.add_child(_card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_card.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	col.add_child(head)
	var title := Label.new()
	title.text = "江湖浮生 · 成就图鉴"
	title.add_theme_font_override("font", UITheme.load_font())
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", UITheme.SW_INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_count_label = Label.new()
	_count_label.add_theme_font_size_override("font_size", 18)
	_count_label.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	_count_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_count_label)
	var close_btn := Button.new()
	close_btn.text = "返回" if MobileUI.active else "关闭 (Esc)"
	UITheme.style_sw_button(close_btn, "normal", 16, 8)
	close_btn.pressed.connect(_close)
	head.add_child(close_btn)

	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = UITheme.SW_BRASS
	col.add_child(rule)

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size = Vector2(520, 420)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 6)
	_scroll.add_child(_list_box)
	_empty_label = Label.new()
	_empty_label.text = "未找到成就配置（achievements.json）。"
	_empty_label.visible = false
	_empty_label.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_list_box.add_child(_empty_label)

	var detail_card := PanelContainer.new()
	detail_card.custom_minimum_size = Vector2(MobileUI.size_for(540, 460) if MobileUI.active else 430, 0)
	detail_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.86), Color(UITheme.SW_BRASS, 0.45), 1, 22, 20, 18, 8))
	body.add_child(detail_card)
	var detail_scroll := ScrollContainer.new()
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	detail_card.add_child(detail_scroll)
	var dcol := VBoxContainer.new()
	dcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dcol.add_theme_constant_override("separation", 12)
	detail_scroll.add_child(dcol)
	_detail_title = Label.new()
	_detail_title.text = "选择一项成就"
	_detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_title.add_theme_font_override("font", UITheme.load_font())
	_detail_title.add_theme_font_size_override("font_size", MobileUI.size_for(30, 25) if MobileUI.active else 24)
	_detail_title.add_theme_color_override("font_color", UITheme.SW_INK)
	dcol.add_child(_detail_title)
	_detail_state = Label.new()
	_detail_state.add_theme_font_size_override("font_size", MobileUI.size_for(24, 20) if MobileUI.active else 17)
	_detail_state.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	dcol.add_child(_detail_state)
	_detail_desc = Label.new()
	_detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_desc.add_theme_font_size_override("font_size", MobileUI.size_for(24, 20) if MobileUI.active else 18)
	_detail_desc.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	dcol.add_child(_detail_desc)
	if MobileUI.active:
		_scroll.custom_minimum_size = Vector2.ZERO
		MobileUI.touch_scroll(_scroll)
		MobileUI.touch_scroll(detail_scroll)
		MobileUI.readable(_card, MobileUI.size_for(24, 20), MobileUI.size_for(60, 50))

func refresh() -> void:
	if not _built:
		return
	_entries = get_entries()
	for c in _list_box.get_children():
		if c != _empty_label:
			c.queue_free()
	_empty_label.visible = _entries.is_empty()
	var unlocked_n := 0
	for e_v in _entries:
		var e: Dictionary = e_v as Dictionary
		if bool(e.get("unlocked", false)):
			unlocked_n += 1
	_count_label.text = "已解锁 %d / %d" % [unlocked_n, _entries.size()]
	for i in _entries.size():
		var e: Dictionary = _entries[i]
		var btn := Button.new()
		var locked := not bool(e.get("unlocked", false))
		btn.text = "%s %s%s" % [
			"◇" if locked else "◆",
			String(e.get("name", e.get("id", ""))),
			"  · 未解锁" if locked else "  · 已解锁"]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		btn.custom_minimum_size = Vector2(0, MobileUI.size_for(64, 52) if MobileUI.active else 40)
		if MobileUI.active:
			btn.add_theme_font_size_override("font_size", MobileUI.size_for(24, 20))
		UITheme.style_sw_button(btn, "normal", 17, 6)
		if locked:
			btn.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		else:
			btn.add_theme_color_override("font_color", UITheme.SW_INK)
		var idx := i
		btn.pressed.connect(func() -> void: _select_entry(idx))
		_list_box.add_child(btn)
	if _selected_idx < 0 or _selected_idx >= _entries.size():
		_selected_idx = 0 if not _entries.is_empty() else -1
	_select_entry(_selected_idx)

func _select_entry(idx: int) -> void:
	if idx < 0 or idx >= _entries.size():
		_detail_title.text = "选择一项成就"
		_detail_state.text = ""
		_detail_desc.text = "当前没有可显示的成就条目。"
		return
	_selected_idx = idx
	var e: Dictionary = _entries[idx]
	_detail_title.text = String(e.get("name", e.get("id", "")))
	if bool(e.get("unlocked", false)):
		_detail_state.text = "已解锁 · 难度等级 %d" % int(e.get("level", 0))
	else:
		_detail_state.text = "尚未解锁"
	_detail_desc.text = String(e.get("desc", "")) if not String(e.get("desc", "")).is_empty() else "（无描述）"

func _close() -> void:
	hide()
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()
