## 通用交易 / 制作面板 —— 还原原版 UniversalTradeMenu(title, itemList, currency, headers, onConfirm)
## （Lua dream_v2_zh.lua:33477 UniversalTradeMenu；调用者：ShopMenu L34088、CookingMenu L33997、
##  MedicineMenu L34047）。
##
## 原版语义：
##   · itemList 每项 {id, name, price, hold, num(初始 0), total(限购库存, nil = 无), index(商店槽可选)}。
##   · currency = {"val": 当前余额（银两/食材/药材）, "name": "银两"/"食材"/"药材"}。
##   · headers = {"物品","单价","数量","持有"}；商店为 {"物品","单价","数量","持有","库存"}。
##   · 确认键文案由 title 决定（L33477 区）：
##       含 "烹饪" / "酿酒" → "制作"；含 "炼药" → "炼药"；含 "商" 或 "冯铁匠" → "购买"；否则 "交易"。
##     菜单按钮 {"交易/制作/炼药/购买", "重选", "退出"}。
##   · ↑↓ 选物品；←→ 调数量：加号需 price <= m_left（m_left = currency.val - Σ price*num）且
##     (total == nil 或 num < total)；total == 0 显示 "售罄"（不可加）。
##   · 确认（Enter/确认按钮）：调用 onConfirm(cost, itemList)，其中 cost = Σ price*num；
##     随后 currency.val = currency.val - cost，各 item.num 归 0 **且面板保持开启**（可连续多笔）。
##     本组件以信号 confirmed(cost, items) 代替 onConfirm 回调；items 即传入的同一批字典，
##     num 为本次交易数量，回调可原地改 hold/total（与原版 onConfirm 内 instruct_32 + hold/total 一致）。
##   · "重选"：各 item.num 归 0、m_left 还原（不改变 hold/total/currency）。
##   · ESC / "退出"：关闭面板并返回（原版无返回值；本组件返回 {"transactions": [...], "remaining": 余额}）。
##   · 事件侧语义：确认后由调用方执行 instruct_32(currency_id, -cost) 与逐项 instruct_32(id, num)、
##     hold += num（商店再 total -= num 并写回商店库存）。本组件不直接改背包/货币，只负责交易数值与界面。
##
## 回调协议：
##   open_trade(title, items, currency, headers := DEFAULT_HEADERS) -> void（同步打开）
##   choose_trade(title, items, currency, headers := DEFAULT_HEADERS) -> Dictionary（await，返回退出结果）
##     signal confirmed(cost: int, items: Array)
##   同步驱动接口：select_row(i) / adjust(delta) / confirm() / reset_selection() / exit() / press(KEY_*)。
class_name MenuPanelTrade
extends "res://scripts/ui/menu_panel_base.gd"

signal confirmed(cost: int, items: Array)

const DEFAULT_HEADERS: Array[String] = ["物品", "单价", "数量", "持有"]
const SHOP_HEADERS: Array[String] = ["物品", "单价", "数量", "持有", "库存"]

var _title := "交易"
var _items: Array = []
var _currency: Dictionary = {"val": 0, "name": "银两"}
var _headers: Array = DEFAULT_HEADERS
var _row := 0
var _transactions: Array = []
var _list: VBoxContainer
var _rows: Array = []          # 每行 {name: Label, num: Label, plus: Button, minus: Button, box: HBoxContainer}
var _money_label: Label
var _hint: Label
var _confirm_btn: Button
var _confirm_label := "交易"

static func confirm_label_for(title: String) -> String:
	if title.contains("烹饪") or title.contains("酿酒"):
		return "制作"
	if title.contains("炼药"):
		return "炼药"
	if title.contains("商") or title.contains("冯铁匠"):
		return "购买"
	return "交易"

## 原版通用交易面板的确认按钮文案也按 title 推断（"商" 包含于 "商人"/"商店" 等）。
func choose_trade(title: String, items: Array, currency: Dictionary,
		headers: Array = DEFAULT_HEADERS) -> Dictionary:
	open_trade(title, items, currency, headers)
	var result: Dictionary = await closed
	return result

func open_trade(title: String, items: Array, currency: Dictionary,
		headers: Array = DEFAULT_HEADERS) -> void:
	_title = title
	_items = items
	_currency = currency
	_headers = headers if not headers.is_empty() else DEFAULT_HEADERS
	_transactions.clear()
	_row = 0
	for it in _items:
		if not (it is Dictionary):
			continue
		if not it.has("num"):
			it["num"] = 0
		it["num"] = 0
		if not it.has("hold"):
			it["hold"] = 0
		if not it.has("total"):
			it["total"] = null
		if not it.has("price"):
			it["price"] = 0
		if not it.has("name"):
			it["name"] = ""
		if not it.has("id"):
			it["id"] = -1
	_confirm_label = confirm_label_for(title)
	var mob := MobileUI.active
	_begin(float(MobileUI.size_for(1220, 1020)) if mob else 820.0)
	_box.add_child(_title_label(title if not title.is_empty() else "交易"))
	_money_label = _make_label("", MobileUI.size_for(24, 21) if mob else 18, UITheme.SW_CINNABAR, HORIZONTAL_ALIGNMENT_CENTER)
	_box.add_child(_money_label)
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12 if mob else 8)
	var w_name := (340.0 if MobileUI.phone else 290.0) if mob else 210.0
	var w_col := 120.0 if mob else 84.0
	var lbl_name := _make_label(str(_headers[0]) if _headers.size() > 0 else "物品", 14, UITheme.SW_INK_MUTED)
	lbl_name.custom_minimum_size = Vector2(w_name, 0)
	hdr.add_child(lbl_name)
	for h in _headers.size() - 1:
		var hl := _make_label(str(_headers[h + 1]), 14, UITheme.SW_INK_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		hl.custom_minimum_size = Vector2(180.0 if (mob and h == 1) else w_col, 0)
		hdr.add_child(hl)
	_box.add_child(hdr)
	var scroll := ScrollContainer.new()
	var row_h := 72.0 if mob else 52.0
	scroll.custom_minimum_size = Vector2(float(MobileUI.size_for(1160, 960)) if mob else 760.0, minf(440.0 if mob else 340.0, float(maxi(1, _items.size())) * row_h + 10.0))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if mob:
		MobileUI.touch_scroll(scroll)
	_box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)
	_rows.clear()
	if _items.is_empty():
		_list.add_child(_make_label("没有可交易的物品。", 16, UITheme.SW_INK_MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	for i in _items.size():
		if not (_items[i] is Dictionary):
			continue
		var it: Dictionary = _items[i]
		var row_card := PanelContainer.new()
		row_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
			Color(UITheme.SW_IVORY, 0.92), Color(UITheme.SW_BRASS, 0.34), 1, 10, 6, 12, 1))
		var rowbox := HBoxContainer.new()
		rowbox.add_theme_constant_override("separation", 8)
		row_card.add_child(rowbox)
		var nm := _make_label(str(it["name"]), 17, UITheme.SW_INK)
		nm.custom_minimum_size = Vector2(w_name, 0)
		nm.clip_text = true
		rowbox.add_child(nm)
		var price_l := _make_label(str(int(it["price"])), 16, UITheme.SW_INK, HORIZONTAL_ALIGNMENT_CENTER)
		price_l.custom_minimum_size = Vector2(w_col, 0)
		rowbox.add_child(price_l)
		if _headers.size() >= 3:
			var minus_btn := _make_button("−", _adjust_row.bind(i, -1), Vector2(34, 34), "celadon")
			if mob:
				minus_btn.custom_minimum_size = Vector2(58, 52)
			rowbox.add_child(minus_btn)
		var num_l := _make_label("0", 18, UITheme.SW_CINNABAR, HORIZONTAL_ALIGNMENT_CENTER)
		num_l.custom_minimum_size = Vector2(64 if mob else 46, 0)
		rowbox.add_child(num_l)
		if _headers.size() >= 3:
			var plus_btn := _make_button("＋", _adjust_row.bind(i, 1), Vector2(34, 34), "celadon")
			if mob:
				plus_btn.custom_minimum_size = Vector2(58, 52)
			rowbox.add_child(plus_btn)
		var hold_l := _make_label(str(int(it["hold"])), 16, UITheme.SW_INK, HORIZONTAL_ALIGNMENT_CENTER)
		hold_l.custom_minimum_size = Vector2(w_col, 0)
		rowbox.add_child(hold_l)
		var total_l: Label = null
		if _headers.size() >= 5 or (it.get("total", null) != null):
			total_l = _make_label("", 15, UITheme.SW_INK_MUTED, HORIZONTAL_ALIGNMENT_CENTER)
			total_l.custom_minimum_size = Vector2(w_col, 0)
			rowbox.add_child(total_l)
		# 点击行名/行框选择该行
		nm.mouse_filter = Control.MOUSE_FILTER_STOP
		nm.gui_input.connect(_on_row_gui_input.bind(i))
		rowbox.gui_input.connect(_on_row_gui_input.bind(i))
		row_card.gui_input.connect(_on_row_gui_input.bind(i))
		_list.add_child(row_card)
		_rows.append({"card": row_card, "nm": nm, "num": num_l, "hold": hold_l, "total": total_l, "price": price_l})
	_hint = _hint_label("空格确认 · 回车辅助 · 方向键选择 · Esc 返回")
	_box.add_child(_hint)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 14)
	_confirm_btn = _make_button(_confirm_label, func() -> void: confirm(), Vector2(130, 42), "cinnabar")
	foot.add_child(_confirm_btn)
	foot.add_child(_make_button("重选", func() -> void: reset_selection(), Vector2(110, 42), "celadon"))
	foot.add_child(_make_button("退出", func() -> void: exit_trade(), Vector2(110, 42), "normal"))
	_box.add_child(foot)
	_refresh()

## 取消/退出面板（原版 ESC 或 "退出" 按钮），返回已完成的交易列表与剩余余额。
func exit_trade() -> void:
	_finish({"transactions": _transactions.duplicate(true), "remaining": int(_currency.get("val", 0))})

func _request_cancel() -> void:
	exit_trade()

func _on_row_gui_input(event: InputEvent, i: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		select_row(i)

func select_row(i: int) -> void:
	if _items.is_empty():
		return
	_row = clampi(i, 0, _items.size() - 1)
	_refresh()

func current_row() -> int:
	return _row

func total_cost() -> int:
	var t := 0
	for it in _items:
		if it is Dictionary:
			t += int(it.get("price", 0)) * int(it.get("num", 0))
	return t

func remaining() -> int:
	return int(_currency.get("val", 0)) - total_cost()

## 调整第 i 行数量：delta = +1 加号（受余额和限购库存约束），delta = -1 减号（不低于 0）。
## 返回是否实际改变（便于调用方播放提示音/测试）。
func _adjust_row(i: int, delta: int) -> bool:
	if i < 0 or i >= _items.size():
		return false
	var it: Dictionary = _items[i]
	var num := int(it.get("num", 0))
	if delta > 0:
		var price := int(it.get("price", 0))
		var total: Variant = it.get("total", null)
		if total != null and num >= int(total):
			_show_hint("已售罄" if int(total) == 0 and num == 0 else "库存不足")
			return false
		var left := remaining()
		if price > left:
			_show_hint("余额不足")
			return false
		it["num"] = num + 1
	elif delta < 0:
		if num <= 0:
			return false
		it["num"] = num - 1
	else:
		return false
	_refresh()
	return true

## 调整光标所在行的数量（键盘 ←→ 用）。
func adjust(delta: int) -> bool:
	return _adjust_row(_row, delta)

## 重选：清空所有数量，余额/持有/库存不变。
func reset_selection() -> void:
	for it in _items:
		if it is Dictionary:
			it["num"] = 0
	_refresh()

## 确认当前交易：发出 confirmed(cost, items)；随后扣减 currency.val、各 num 归 0，面板保持开启。
func confirm() -> void:
	var cost := total_cost()
	var left := remaining()
	# 记录交易快照（在 reset 之前）
	var snap: Array = []
	for it in _items:
		if it is Dictionary and int(it.get("num", 0)) > 0:
			snap.append({
				"id": int(it.get("id", -1)),
				"name": str(it.get("name", "")),
				"price": int(it.get("price", 0)),
				"num": int(it.get("num", 0)),
				"index": it.get("index", null),
			})
	if not snap.is_empty():
		_transactions.append({"cost": cost, "items": snap})
	confirmed.emit(cost, _items)
	_currency["val"] = left
	for it in _items:
		if it is Dictionary:
			it["num"] = 0
	if not snap.is_empty():
		_show_hint("已确认，交易完成")
	_refresh()

func _show_hint(text: String) -> void:
	if _hint != null:
		_hint.text = text

func _refresh() -> void:
	if _list == null:
		return
	_row = clampi(_row, 0, maxi(0, _items.size() - 1))
	_money_label.text = "%s：%d" % [str(_currency.get("name", "银两")), int(_currency.get("val", 0))]
	for i in _items.size():
		if i >= _rows.size():
			break
		var it: Dictionary = _items[i]
		var r: Dictionary = _rows[i]
		var sel: bool = i == _row
		var row_card: PanelContainer = r.get("card", null) as PanelContainer
		if row_card != null:
			row_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
				Color(UITheme.SW_CELADON, 0.72) if sel else Color(UITheme.SW_IVORY, 0.92),
				UITheme.SW_CINNABAR if sel else Color(UITheme.SW_BRASS, 0.34),
				2 if sel else 1, 10, 6, 12, 2 if sel else 1))
		(r["num"] as Label).text = str(int(it.get("num", 0)))
		(r["hold"] as Label).text = str(int(it.get("hold", 0)))
		var nm: Label = r["nm"]
		nm.add_theme_color_override("font_color", UITheme.SW_CINNABAR if sel else UITheme.SW_INK)
		var total_l: Label = r["total"]
		if total_l != null:
			var total: Variant = it.get("total", null)
			if total == null:
				total_l.text = "—"
			elif int(total) <= 0:
				total_l.text = "售罄"
				total_l.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
			else:
				total_l.text = str(int(total))
				total_l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	if _confirm_btn != null:
		_confirm_btn.text = _confirm_label

func handle_key(keycode: int) -> bool:
	if _items.is_empty():
		if keycode == KEY_ENTER or keycode == KEY_KP_ENTER or keycode == KEY_SPACE:
			exit_trade()
			return true
		return false
	match keycode:
		KEY_UP:
			select_row((_row - 1 + _items.size()) % _items.size())
			return true
		KEY_DOWN:
			select_row((_row + 1) % _items.size())
			return true
		KEY_LEFT:
			_adjust_row(_row, -1)
			return true
		KEY_RIGHT:
			_adjust_row(_row, 1)
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			confirm()
			return true
	return false
