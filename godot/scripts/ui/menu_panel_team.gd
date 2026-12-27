## 队伍成员菜单 —— 还原原版 SelectTeamMenu(x, y) 的 15 槽队伍选择界面
## （Lua dream_v2_zh.lua:7720 SelectTeamMenu；内部调用 ShowMenu(menu, 15, 0, x, y, 0, 0, 1, 1, ...)）。
##
## 原版语义：
##   · 遍历 i = 1..CC.TeamNum(15)：id = Base["队伍"..i]；
##     id >= 0 且 Person[id]["生命"] >= 0 才作为可见菜单项（原版 ShowMenu 过滤 [3] > 0）。
##   · numShow = 1 → 默认光标在第一项（不是最后一个 [3]==2 的项）。
##   · 返回 **1 基队伍槽号**（ShowMenu 返回原始下标）；ESC/右键取消返回 0。
##   · 调用实例：事件 690（4 处"谁要修炼秘籍"）、事件 993（4 处）：r >= 1 → Base["队伍"..r]。
##
## 回调协议：
##   choose_team(entries, title := "选择队员", allow_cancel := true) -> int
##     entries: Array，元素为 Dictionary {"name": String, "enabled": bool(默认 true), "slot": int(默认 原下标+1)}
##              或直接 String（空串视为不可选）。
##     返回 1 基 slot；取消返回 0。
##   choose_team_multi(entries, title) -> Array[int]：多选扩展（原版无此交互，供新功能使用），返回选中 slot 数组，取消为空。
class_name MenuPanelTeam
extends "res://scripts/ui/menu_panel_base.gd"

var _entries: Array[Dictionary] = []
var _title := "选择队员"
var _allow_cancel := true
var _cursor := 0
var _multi := false
var _checked: Dictionary = {}
var _list: VBoxContainer
var _buttons: Array[Button] = []

func choose_team(entries: Array, title: String = "选择队员", allow_cancel: bool = true) -> int:
	_multi = false
	open_team(entries, title, allow_cancel)
	var result: int = await closed
	return result

func choose_team_multi(entries: Array, title: String = "选择队员") -> Array:
	_multi = true
	open_team(entries, title, true, true)
	var result: Array = await closed
	return result

func open_team(entries: Array, title: String = "选择队员", allow_cancel: bool = true,
		multi: bool = false) -> void:
	_multi = multi
	_entries.clear()
	_checked.clear()
	for i in entries.size():
		var e: Variant = entries[i]
		var d: Dictionary
		if e is Dictionary:
			d = e
		else:
			d = {"name": str(e), "enabled": not str(e).is_empty(), "slot": i + 1}
		var nm := str(d.get("name", ""))
		var enabled := bool(d.get("enabled", not nm.is_empty()))
		if not enabled or nm.is_empty():
			continue
		var label := str(d.get("label", nm))
		if label.is_empty():
			label = nm
		_entries.append({"name": nm, "label": label, "slot": int(d.get("slot", i + 1)), "enabled": true})
	_title = title
	_allow_cancel = allow_cancel
	_cursor = 0
	_begin(float(MobileUI.size_for(860, 720)) if MobileUI.active else 560.0)
	_box.add_child(_title_label(title if not title.is_empty() else "选择队员"))
	if _entries.is_empty():
		_box.add_child(_make_label("没有可选择的队员。", 18, UITheme.SW_INK_MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		var foot0 := HBoxContainer.new()
		foot0.alignment = BoxContainer.ALIGNMENT_CENTER
		foot0.add_child(_make_button("关闭", func() -> void: _finish([] if _multi else 0), Vector2(110, 40), "celadon"))
		_box.add_child(foot0)
		return
	var scroll := ScrollContainer.new()
	var s_w: float = float(MobileUI.size_for(800, 660)) if MobileUI.active else 520.0
	var row_h: float = float(MobileUI.size_for(76, 64)) if MobileUI.active else 52.0
	scroll.custom_minimum_size = Vector2(s_w, minf(520.0 if MobileUI.active else 440.0, float(_entries.size()) * row_h + 10.0))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if MobileUI.active:
		MobileUI.touch_scroll(scroll)
	_box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	_box.add_child(_hint_label("空格确认 · 回车辅助 · 方向键选择 · Esc 返回" if _allow_cancel else "空格确认 · 回车辅助 · 方向键选择"))
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 14)
	if _multi:
		foot.add_child(_make_button("确定", func() -> void: confirm(), Vector2(110, 42), "cinnabar"))
	if _allow_cancel:
		foot.add_child(_make_button("取消", func() -> void: cancel(), Vector2(110, 42), "celadon"))
	_box.add_child(foot)
	_refresh()

func _refresh() -> void:
	if _list == null:
		return
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_buttons.clear()
	for i in _entries.size():
		var e := _entries[i]
		var slot := int(e["slot"])
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(float(MobileUI.size_for(760, 620)), float(MobileUI.size_for(68, 56))) if MobileUI.active else Vector2(500, 44)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", MobileUI.size_for(25, 21) if MobileUI.active else 18)
		var text := str(e.get("label", e["name"]))
		if _multi:
			text = ("【✓】" if _checked.has(slot) else "【　】") + text
		b.text = text
		var selected := i == _cursor
		var sb_norm: StyleBoxFlat = UITheme.sw_card_style(
			Color(UITheme.SW_CELADON, 0.72) if selected else Color(UITheme.SW_IVORY, 0.94),
			UITheme.SW_CINNABAR if selected else Color(UITheme.SW_BRASS, 0.48),
			2 if selected else 1, 14, 6, 14, 2)
		var sb_hover: StyleBoxFlat = UITheme.sw_card_style(
			Color(UITheme.SW_IVORY_PURE, 0.98),
			UITheme.SW_CINNABAR if selected else UITheme.SW_BRASS,
			2, 14, 6, 14, 3)
		b.add_theme_stylebox_override("normal", sb_norm)
		b.add_theme_stylebox_override("hover", sb_hover)
		b.add_theme_stylebox_override("pressed", sb_hover)
		var fg_col: Color = UITheme.SW_CINNABAR if selected else UITheme.SW_INK
		b.add_theme_color_override("font_color", fg_col)
		b.add_theme_color_override("font_hover_color", fg_col)
		b.add_theme_color_override("font_pressed_color", UITheme.SW_CINNABAR)
		b.pressed.connect(_on_entry_pressed.bind(i))
		_list.add_child(b)
		_buttons.append(b)

func _on_entry_pressed(i: int) -> void:
	_cursor = i
	if _multi:
		var slot := int(_entries[i]["slot"])
		if _checked.has(slot):
			_checked.erase(slot)
		else:
			_checked[slot] = true
		_refresh()
		return
	confirm()

func select_index(i: int) -> void:
	if _entries.is_empty():
		return
	_cursor = clampi(i, 0, _entries.size() - 1)
	_refresh()

func current_slot() -> int:
	if _entries.is_empty() or _cursor < 0 or _cursor >= _entries.size():
		return 0
	return int(_entries[_cursor]["slot"])

## 确认：单选返回 1 基槽号；多选返回槽号数组（按槽号升序）。
func confirm() -> void:
	if _entries.is_empty():
		_finish([] if _multi else 0)
		return
	if _multi:
		var arr: Array[int] = []
		for s in _checked.keys():
			arr.append(int(s))
		arr.sort()
		_finish(arr)
		return
	_finish(current_slot())

func cancel() -> void:
	if _entries.is_empty() or _allow_cancel:
		_finish([] if _multi else 0)

func _request_cancel() -> void:
	cancel()

func handle_key(keycode: int) -> bool:
	if _entries.is_empty():
		if keycode == KEY_ENTER or keycode == KEY_KP_ENTER or keycode == KEY_SPACE:
			_finish([] if _multi else 0)
			return true
		return false
	match keycode:
		KEY_UP:
			select_index((_cursor - 1 + _entries.size()) % _entries.size())
			return true
		KEY_DOWN:
			select_index((_cursor + 1) % _entries.size())
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if _multi:
				# 多选：空格/Enter 切换勾选
				var slot := int(_entries[_cursor]["slot"])
				if _checked.has(slot):
					_checked.erase(slot)
				else:
					_checked[slot] = true
				_refresh()
			else:
				confirm()
			return true
	return false
