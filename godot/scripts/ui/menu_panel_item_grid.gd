## 物品选择网格 —— 还原原版 SelectThing(thing, thingnum, flag) 的 10 列 × 4 行选择界面
## （Lua dream_v2_zh.lua:13250 SelectThing，10×4 常量见 L58530-58538；MenuDSJ L7006 / UseThingMenu L7077
##  前置类别菜单后同样落到本网格）。
##
## 原版语义（详见 docs/notes-menus.md）：
##   · thing 必须是 **0 基** 序列（thing[0..n-1]），遇 -1 结束；返回值是物品 id（不是下标）。
##   · ESC / 右键 取消，返回 -1（cur_thing=-1）。
##   · 原版另有 F1/C/中键 详细说明、IsViewingKungfuScrolls 时 S/L/数字/点击 切换 1..8 标签
##     （"1:全部","2:拳法","3:指法","4:剑法","5:刀法","6:奇门","7:内轻","8:杂学"）；
##     本组件只做选择部分，标签筛选留给调用方（MenuPanelActions 负责按类别/类型过滤）。
##
## 回调协议：
##   choose_from_items(ids, counts, title := "选择物品", allow_cancel := true,
##                     names := {}, infos := {}, icons := {}) -> Dictionary
##     返回 {"cancelled": bool, "index": int（0 基，指向传入 ids 的下标）, "thing_id": int, "count": int}
##     取消：{"cancelled": true, "index": -1, "thing_id": -1, "count": 0}
##   open_items(...) 为同步版本；select_index(i) / confirm() / cancel() / press(KEY_*) 可驱动测试。
class_name MenuPanelItemGrid
extends "res://scripts/ui/menu_panel_base.gd"

const COLS := 10
const ROWS := 4
const PAGE_SIZE := COLS * ROWS
const SLOT_SIZE := Vector2(118, 68)

var _ids: Array[int] = []
var _counts: Array[int] = []
var _names: Dictionary = {}
var _infos: Dictionary = {}
var _icons: Dictionary = {}
var _title := "选择物品"
var _allow_cancel := true
var _index := 0
var _page := 0
var _grid: GridContainer
var _detail: Label
var _pager_label: Label
var _prev_btn: Button
var _next_btn: Button
var _hint: Label

func choose_from_items(ids: Array, counts: Array, title: String = "选择物品",
		allow_cancel: bool = true, names: Dictionary = {}, infos: Dictionary = {},
		icons: Dictionary = {}) -> Dictionary:
	open_items(ids, counts, title, allow_cancel, names, infos, icons)
	var result: Dictionary = await closed
	return result

func open_items(ids: Array, counts: Array, title: String = "选择物品",
		allow_cancel: bool = true, names: Dictionary = {}, infos: Dictionary = {},
		icons: Dictionary = {}) -> void:
	_ids.clear()
	_counts.clear()
	# 原版 getnum 遇 -1 结束；这里同样把负数当终止符。
	for i in ids.size():
		var tid := int(ids[i])
		if tid < 0:
			break
		_ids.append(tid)
		_counts.append(int(counts[i]) if i < counts.size() else 0)
	_title = title
	_allow_cancel = allow_cancel
	_names = names
	_infos = infos
	_icons = icons
	_index = 0
	_page = 0
	_begin(float(MobileUI.size_for(1420, 1320)) if MobileUI.active else 1300.0)
	_box.add_child(_title_label(title if not title.is_empty() else "选择物品"))
	if _ids.is_empty():
		var empty := _make_label("没有可选择的物品。", 18, UITheme.SW_INK_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		_box.add_child(empty)
		var foot := HBoxContainer.new()
		foot.alignment = BoxContainer.ALIGNMENT_CENTER
		foot.add_child(_make_button("关闭", func() -> void: _finish(_cancelled_result()), Vector2(110, 40), "celadon"))
		_box.add_child(foot)
		return
	_grid = GridContainer.new()
	_grid.columns = 5 if MobileUI.active else COLS
	_grid.add_theme_constant_override("h_separation", 10 if MobileUI.active else 4)
	_grid.add_theme_constant_override("v_separation", 8 if MobileUI.active else 4)
	if MobileUI.active:
		_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var gscroll := ScrollContainer.new()
		gscroll.custom_minimum_size = Vector2(float(MobileUI.size_for(1360, 1260)), float(MobileUI.size_for(390, 440)))
		gscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		MobileUI.touch_scroll(gscroll)
		gscroll.add_child(_grid)
		_box.add_child(gscroll)
	else:
		_box.add_child(_grid)
	var pager := HBoxContainer.new()
	pager.alignment = BoxContainer.ALIGNMENT_CENTER
	pager.add_theme_constant_override("separation", 12)
	_prev_btn = _make_button("‹ 上一页", func() -> void: _turn_page(-1), Vector2(96, 32))
	pager.add_child(_prev_btn)
	_pager_label = _make_label("", 14, UITheme.SW_INK_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_pager_label.custom_minimum_size = Vector2(160 if MobileUI.active else 120, 0)
	pager.add_child(_pager_label)
	_next_btn = _make_button("下一页 ›", func() -> void: _turn_page(1), Vector2(96, 32))
	pager.add_child(_next_btn)
	_box.add_child(pager)
	var detail_panel := PanelContainer.new()
	detail_panel.custom_minimum_size = Vector2(float(MobileUI.size_for(1360, 1260)) if MobileUI.active else 1240.0, 88.0 if MobileUI.active else 70.0)
	var dsb: StyleBoxFlat = UITheme.sw_card_style(
		Color(UITheme.SW_IVORY, 0.94), Color(UITheme.SW_BRASS, 0.48), 1, 14, 10, 14, 2)
	detail_panel.add_theme_stylebox_override("panel", dsb)
	_detail = _make_label("", 16, UITheme.SW_INK, HORIZONTAL_ALIGNMENT_LEFT)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_panel.add_child(_detail)
	_box.add_child(detail_panel)
	_hint = _hint_label("空格确认 · 回车辅助 · 方向键选择 · Esc 返回" if _allow_cancel else "空格确认 · 回车辅助 · 方向键选择")
	_box.add_child(_hint)
	var foot2 := HBoxContainer.new()
	foot2.alignment = BoxContainer.ALIGNMENT_CENTER
	foot2.add_theme_constant_override("separation", 14)
	foot2.add_child(_make_button("确定", func() -> void: confirm(), Vector2(110, 42), "cinnabar"))
	if _allow_cancel:
		foot2.add_child(_make_button("取消", func() -> void: cancel(), Vector2(110, 42), "celadon"))
	_box.add_child(foot2)
	_refresh()

func _finish(result: Variant) -> void:
	super._finish(result)
	if _detail != null:
		_detail.text = ""

func _cancelled_result() -> Dictionary:
	return {"cancelled": true, "index": -1, "thing_id": -1, "count": 0}

func _page_count() -> int:
	return maxi(1, int(ceil(float(_ids.size()) / float(PAGE_SIZE))))

func _turn_page(delta: int) -> void:
	var p := clampi(_page + delta, 0, _page_count() - 1)
	if p == _page:
		return
	_page = p
	_index = _page * PAGE_SIZE
	_refresh()

func _slot_text(tid: int, count: int) -> String:
	var nm := str(_lookup(_names, tid, ""))
	if nm.is_empty():
		nm = "物品#%d" % tid
	return "%s\n×%d" % [nm, count]

func _refresh() -> void:
	if _grid == null:
		return
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	_page = clampi(floori(float(_index) / float(PAGE_SIZE)), 0, _page_count() - 1)
	var start := _page * PAGE_SIZE
	var cell_sz := Vector2(246, 86) if MobileUI.active else SLOT_SIZE
	for k in PAGE_SIZE:
		var gi := start + k
		if gi >= _ids.size():
			var spacer := Control.new()
			spacer.custom_minimum_size = cell_sz
			_grid.add_child(spacer)
			continue
		var tid := _ids[gi]
		var count := _counts[gi]
		var b := Button.new()
		b.custom_minimum_size = cell_sz
		if MobileUI.active:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.clip_text = true
		b.focus_mode = Control.FOCUS_NONE
		b.text = _slot_text(tid, count)
		b.add_theme_font_size_override("font_size", MobileUI.size_for(22, 18) if MobileUI.active else 13)
		var selected := gi == _index
		b.add_theme_stylebox_override("normal", UITheme.sw_disc_style(selected, false, true))
		b.add_theme_stylebox_override("hover", UITheme.sw_disc_style(selected, true, true))
		b.add_theme_stylebox_override("pressed", UITheme.sw_disc_style(true, true, true))
		var fg_col: Color = UITheme.SW_CINNABAR if selected else UITheme.SW_INK
		b.add_theme_color_override("font_color", fg_col)
		b.add_theme_color_override("font_hover_color", fg_col)
		b.add_theme_color_override("font_pressed_color", UITheme.SW_CINNABAR)
		if _icons.has(tid) or _icons.has(str(tid)):
			var icon: Variant = _lookup(_icons, tid, null)
			if icon is Texture2D:
				b.icon = icon
				b.expand_icon = false
				b.add_theme_constant_override("icon_max_width", 28)
		b.pressed.connect(_on_slot_pressed.bind(gi))
		_grid.add_child(b)
	_pager_label.text = "第 %d / %d 页" % [_page + 1, _page_count()]
	_prev_btn.disabled = _page <= 0
	_next_btn.disabled = _page >= _page_count() - 1
	_update_detail()

func _on_slot_pressed(gi: int) -> void:
	select_index(gi)
	confirm()

func _update_detail() -> void:
	if _ids.is_empty() or _index < 0 or _index >= _ids.size():
		_detail.text = ""
		return
	var tid := _ids[_index]
	var nm := str(_lookup(_names, tid, ""))
	if nm.is_empty():
		nm = "物品#%d" % tid
	var txt := "%s × %d" % [nm, _counts[_index]]
	var info: Variant = _lookup(_infos, tid, null)
	if info == null:
		info = _lookup(_infos, _index, null)
	if info != null and not str(info).is_empty():
		txt += "\n" + str(info)
	_detail.text = txt

func select_index(i: int) -> void:
	if _ids.is_empty():
		return
	_index = clampi(i, 0, _ids.size() - 1)
	_page = floori(float(_index) / float(PAGE_SIZE))
	_refresh()

## 当前 0 基下标（指向传入 ids）。
func current_index() -> int:
	return _index

## 确认：返回 {"cancelled": false, "index": 0 基, "thing_id": 物品 id, "count": 数量}。
func confirm() -> void:
	if _ids.is_empty():
		_finish(_cancelled_result())
		return
	if _index < 0 or _index >= _ids.size():
		return
	_finish({
		"cancelled": false,
		"index": _index,
		"thing_id": _ids[_index],
		"count": _counts[_index],
	})

func cancel() -> void:
	if _ids.is_empty() or _allow_cancel:
		_finish(_cancelled_result())

func _request_cancel() -> void:
	cancel()

func handle_key(keycode: int) -> bool:
	if _ids.is_empty():
		if keycode == KEY_ENTER or keycode == KEY_KP_ENTER or keycode == KEY_SPACE:
			_finish(_cancelled_result())
			return true
		return false
	match keycode:
		KEY_LEFT:
			select_index(_index - 1)
			return true
		KEY_RIGHT:
			select_index(_index + 1)
			return true
		KEY_UP:
			select_index(_index - COLS)
			return true
		KEY_DOWN:
			select_index(_index + COLS)
			return true
		KEY_PAGEUP:
			_turn_page(-1)
			return true
		KEY_PAGEDOWN:
			_turn_page(1)
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			confirm()
			return true
	return false
