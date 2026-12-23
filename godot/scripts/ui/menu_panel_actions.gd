## 原版菜单/物品使用类函数的纯数据语义层（不依赖 EventRunner / EventContext / 场景树）。
## 供 EventRunner 接线时把事件数据整理成面板参数或"动作描述"，从而让 UI 组件保持纯显示+回调。
## 所有语义来源均标注 Lua dream_v2_zh.lua 行号（与 dream_v2.lua 行号一致）。
##
## 重要结论（详见 docs/notes-menus.md）：
##   · MenuDSJ / UseThingMenu 本质 = 背包按类型过滤 + 10×4 物品网格（SelectThing）选择，
##     选中后返回物品 id；UseThingMenu 再把 id 交给 UseThing(id)（L26752，ItemEffect 分派器，不属 UI 层）。
##   · ShopMenu / CookingMenu / MedicineMenu 本质 = 对话/提示 + UniversalTradeMenu 交易面板；
##     确认交易只是 instruct_32 增减物品 + 改商店库存，运行时应以动作描述/ops 交给指令层执行。
##   · ChallengeMenu 是纯面板（8 列 × 16 行），返回菜单 value；事件侧再决定是否开战。
##   · SelectTeamMenu 是纯面板（15 槽），返回 1 基队伍槽号。
##   · InputNum 是纯面板，返回 int 或 nil。
##   · SelectWindow / SelectThing 在原版 Lua 中并无 SelectWindow 函数；SelectThing 由 SelectThing 网格组件覆盖。
class_name MenuPanelActions
extends RefCounted

const ChallengePanel := preload("res://scripts/ui/menu_panel_challenge.gd")
const TradePanel := preload("res://scripts/ui/menu_panel_trade.gd")

## MenuDSJ 类别菜单（L7006）：1 基类别。
const MENU_DSJ_CATEGORIES: Array[String] = [
	"全部物品", "剧情物品", "神兵宝甲", "武功秘笈", "灵丹妙药", "伤人暗器",
]
## JY.Thing[..]["类型"] 标签（MenuDSJ 的 2..6 对应类型 0..4）。
const TYPE_LABELS: Dictionary = {
	0: "剧情物品", 1: "神兵宝甲", 2: "武功秘笈", 3: "灵丹妙药", 4: "伤人暗器",
}
## SelectThing 在 IsViewingKungfuScrolls>0 时的 8 个视角标签（L13329-13331）。
const KUNGFU_VIEW_TABS: Array[String] = [
	"1:全部", "2:拳法", "3:指法", "4:剑法", "5:刀法", "6:奇门", "7:内轻", "8:杂学",
]
## 货币物品 id：银两 / 食材 / 药材。
const CURRENCY_IDS: Dictionary = {"shop": 174, "cooking": 210, "medicine": 209}
## 起始对白（ShopMenu L34099-34103）：商店下标 5 为冯铁匠。
const SHOP_NPC_TALK: Dictionary = {
	5: {"text": "本铁匠最近打造了些兵器，不知道公子有没有兴趣。", "pid": 236, "name": "冯铁匠"},
	-1: {"text": "这位小哥，看看有什么需要的，小店卖的东西价钱绝对公道。", "pid": 609, "name": "商家"},
}
## 原版食材/药材配方（L34020 / L34066 附近）与工坊名。
const COOKING_RECIPES: Dictionary = {
	1: {"title": "酿酒工坊", "items": [[22, 5], [23, 10], [24, 15], [25, 25]]},
	2: {"title": "烹饪工坊", "items": [[18, 5], [19, 10], [20, 15], [21, 25]]},
}
const MEDICINE_RECIPES: Array = [[2, 15], [6, 15]]
const MEDICINE_RECIPES_EXTRA: Array = [[13, 15]]
const COOKING_HEADERS: Array[String] = ["物品", "需食材", "数量", "持有"]
const MEDICINE_HEADERS: Array[String] = ["物品", "需药材", "数量", "持有"]
const COOKING_NO_TIANSHU_TEXT := "这玩意你现在还不会用，去江湖上阅历一番再说吧"
const COOKING_SOLD_TEXT := "酒方菜谱都卖了，还用这玩意儿干啥。"
const COOKING_NO_FOOD_TEXT := "食材不足，无法继续！"
const MEDICINE_NO_BOOKS_TEXT := "炼药需要相应的两本医书，我似乎还没准备好。"
const MEDICINE_NO_DRUG_TEXT := "我还没有准备好足够的药材。"
const COOKING_MODE_BODY := "你想用寻梦阁灶台做什么？"
const COOKING_MODE_OPTIONS: Array[String] = ["酿酒", "烹饪", "路过"]

# ---------------------------------------------------------------- 通用

static func _lookup(dict: Dictionary, key: int, default_value: Variant = null) -> Variant:
	if dict.has(key):
		return dict[key]
	if dict.has(str(key)):
		return dict[str(key)]
	return default_value

## 原版"物品"是 400 个槽位：Base["物品"..i]。MenuDSJ(L7019-7036) 与 UseThingMenu(L7085-7097)
## 都扫描全部槽位并跳过 id<0 的空槽（不是遇 -1 就停）；返回 0 基、已过滤的
## {"ids": Array[int], "counts": Array[int]}。type_filter >= 0 时只保留 JY.Thing[id]["类型"] == type_filter 的项。
static func filter_bag(bag_ids: Array, bag_counts: Array, thing_types: Dictionary,
		type_filter: int = -1) -> Dictionary:
	var ids: Array[int] = []
	var counts: Array[int] = []
	for i in bag_ids.size():
		var tid := int(bag_ids[i])
		if tid < 0:
			continue
		if type_filter >= 0:
			var t: Variant = _lookup(thing_types, tid, -1)
			if t == null or int(t) != type_filter:
				continue
		ids.append(tid)
		counts.append(int(bag_counts[i]) if i < bag_counts.size() else 0)
	return {"ids": ids, "counts": counts}

static func bag_count(bag_ids: Array, bag_counts: Array, thing_id: int) -> int:
	for i in bag_ids.size():
		var tid := int(bag_ids[i])
		if tid == thing_id:
			return int(bag_counts[i]) if i < bag_counts.size() else 0
	return 0

static func has_item(bag_ids: Array, bag_counts: Array, thing_id: int) -> bool:
	for i in bag_ids.size():
		if int(bag_ids[i]) == thing_id:
			return true
	return false

# ---------------------------------------------------------------- MenuDSJ / UseThingMenu

## MenuDSJ(flag)（L7006）：
##   flag == nil → 先弹类别菜单：L7007 的 menu 6 行第三字段为 0,0,1,1,1,1，
##   ShowMenu（L24191-24195）只显示第三字段 > 0 的行，且返回"原始行号"（L24479 [4]），
##   所以默认类别菜单只显示 4 项：神兵宝甲(3)/武功秘笈(4)/灵丹妙药(5)/伤人暗器(6)（isEsc=1，取消为 0）；
##   "全部物品"(1) / "剧情物品"(2) 只能由调用方直接传 flag=1/2 进入（事件里 MenuDSJ(1) 等）。
##   再按类别过滤：类别 1 全部；类别 2..6 → 类型 == 类别-2；类别 4 置 IsViewingKungfuScrolls=1。
##   随后 SelectThing(thing, thingnum, 711)，选中返回物品 id（原版还返回类别作为第二返回值）。
##   本函数只生成"类别 → 选择网格"的载荷；类别菜单可用 ChoicePanel(mode="menu", items=...,
##   allow_cancel=true) 或自建 ShowMenu 得到 1..6 / 0。
static func menu_dsj_payload(bag_ids: Array, bag_counts: Array, thing_types: Dictionary,
		category: int) -> Dictionary:
	var type_filter := -1
	if category >= 2 and category <= 6:
		type_filter = category - 2
	var filtered := filter_bag(bag_ids, bag_counts, thing_types, type_filter)
	return {
		"action": "select_thing",
		"source": "MenuDSJ",
		"flag": 711,
		"category": category,
		"view_kungfu": category == 4,
		"ids": filtered["ids"],
		"counts": filtered["counts"],
		"post": "选中返回物品 id；调用方应保留 category（原版第二返回值）供快捷卖出循环复用",
	}

## MenuDSJ(flag==nil) 的类别菜单实际可见项（按 ShowMenu 第三字段 >0 过滤）；
## 每项含 original_index（1..6，原版 ShowMenu 的返回值）。默认菜单可用 ui_choice(mode="menu") 呈现。
static func menu_dsj_visible_categories() -> Array:
	var rows: Array = []
	for i in MENU_DSJ_CATEGORIES.size():
		var original := i + 1
		if original >= 3:
			rows.append({"index": original, "label": MENU_DSJ_CATEGORIES[i]})
	return rows

## 供 ShowMenu 形参表直接使用的 6 行（text/flag/value，flag 为原版第三字段；0 表示不显示）。
static func menu_dsj_showmenu_rows() -> Array:
	var rows: Array = []
	var flags := [0, 0, 1, 1, 1, 1]
	for i in MENU_DSJ_CATEGORIES.size():
		rows.append({"text": MENU_DSJ_CATEGORIES[i], "flag": flags[i], "value": i + 1})
	return rows

## UseThingMenu(flag)（L7077）：flag == nil → 全部物品；否则只保留 类型 == flag 的物品。
## 随后 SelectThing(thing, thingnum)（flag=nil，无 711 银两显示）；选中 → UseThing(id) 并返回 1。
## 事件 9970 传 3（丹药），事件 9971 传 1（装备）。UseThing(id) 定义在 L26752，按类型分派到
## UseThing_Type0..4（物品效果器，含存档道具 326、罗盘 182 等专用逻辑），不属于 UI 层。
static func use_thing_menu_payload(bag_ids: Array, bag_counts: Array, thing_types: Dictionary,
		flag: int = -1) -> Dictionary:
	var filtered := filter_bag(bag_ids, bag_counts, thing_types, flag)
	return {
		"action": "select_thing",
		"source": "UseThingMenu",
		"flag": flag,
		"ids": filtered["ids"],
		"counts": filtered["counts"],
		"post": "选中后由运行时执行 UseThing(thing_id)（L26752 → DefaultUseThing → UseThing_Type0..4）",
	}

# ---------------------------------------------------------------- SelectTeamMenu

## SelectTeamMenu(x, y)（L7720）：遍历 i=1..15，id = Base["队伍"..i]，
## 仅 id >= 0 且 JY.Person[id]["生命"] >= 0 的槽可见（原版 ShowMenu 过滤 [3]>0）。
## 返回 1 基队伍槽号；取消 0。person_life 缺省时视为存活。
static func team_entries(team_ids: Array, person_names: Dictionary, person_life: Dictionary = {},
		team_size: int = 15) -> Array:
	var out: Array = []
	for i in team_size:
		var tid := int(team_ids[i]) if i < team_ids.size() else -1
		if tid < 0:
			continue
		if not person_life.is_empty():
			var life: Variant = _lookup(person_life, tid, null)
			if life != null and int(life) < 0:
				continue
		var nm: Variant = _lookup(person_names, tid, null)
		var name := str(nm) if nm != null else ("队友#%d" % tid)
		if name.is_empty():
			continue
		out.append({"name": name, "enabled": true, "slot": i + 1})
	return out

# ---------------------------------------------------------------- ChallengeMenu

static func challenge_headers() -> Array:
	return ChallengePanel.DEFAULT_HEADERS.duplicate()

## 事件 9902 的 menu[i] = {warperson[i][1], 0, i, warperson[i][6]}（1 基 i）。
## warperson 行形态（Lua 表）：{名称(1), nil(2), 2(3), 3(4), 战斗eid(5), 列1..8(6)}。
## 这里只负责把 warperson 转成挑战面板条目；哪些行可战由事件自身逻辑（canwar）决定，
## 可传入 enabled 数组（与 warperson 同序的 bool，缺省全部可选），不可选行 flag=1。
static func challenge_entries_from_warp(warperson: Array, enabled: Array = [],
		one_based: bool = true) -> Array:
	var out: Array = []
	for i in warperson.size():
		var w: Variant = warperson[i]
		var text := ""
		var col := 0
		var name_idx := 1 if one_based else 0
		var col_idx := 6 if one_based else 5
		if w is Array:
			text = str(w[name_idx]) if w.size() > name_idx and w[name_idx] != null else ""
			col = int(w[col_idx]) if w.size() > col_idx and w[col_idx] != null else 0
		elif w is Dictionary:
			text = str(w.get("1", w.get("name", "")))
			col = int(w.get("6", w.get("col", 0)))
		var flag := 0
		if not enabled.is_empty():
			flag = 0 if (i < enabled.size() and bool(enabled[i])) else 1
		if text.is_empty():
			flag = 1
		out.append({"text": text, "flag": flag, "value": i + 1, "col": col})
	return out

## 事件 9902：r（1 基）选中后 eid = warperson[r][5]，再进战斗/试炼对白。
static func challenge_eid_for(warperson: Array, r: int, one_based: bool = true) -> int:
	var idx := r - 1
	if idx < 0 or idx >= warperson.size():
		return -1
	var w: Variant = warperson[idx]
	var eid_idx := 5 if one_based else 4
	if w is Array:
		if w.size() > eid_idx and w[eid_idx] != null:
			return int(w[eid_idx])
		return -1
	if w is Dictionary:
		return int(w.get("5", w.get("eid", -1)))
	return -1

## ChallengeMenu 载荷：事件 9902 只需把 warp 表 + 可选性转成 entries 交给 MenuPanelChallenge。
## 返回 {"action":"challenge_menu","entries":[...],"post":"r 为 1 基 warperson 下标，eid = warperson[r][5]"}。
static func challenge_payload(warperson: Array, enabled: Array = [],
		one_based: bool = true) -> Dictionary:
	return {
		"action": "challenge_menu",
		"entries": challenge_entries_from_warp(warperson, enabled, one_based),
		"post": "选中返回 1 基 warperson 下标；事件侧取 eid = warperson[r][5] 进战斗",
	}

# ---------------------------------------------------------------- ShopMenu

## 从 JY.Shop[id] 表解析 6 个商店槽：{"物品1".."物品6", "物品价格1".., "物品数量1"..}。
static func shop_slots_from_table(shop_table: Dictionary) -> Array:
	var out: Array = []
	for i in range(1, 7):
		# 键是字符串 "物品1" 等，直接按字符串取
		var idv: Variant = shop_table.get("物品%d" % i, -1)
		var pricev: Variant = shop_table.get("物品价格%d" % i, 0)
		var totalv: Variant = shop_table.get("物品数量%d" % i, 0)
		var tid := int(idv) if idv != null else -1
		out.append({"index": i, "id": tid, "price": int(pricev), "total": int(totalv)})
	return out

## 商店某槽是否被原版条件隐藏（L34108-34117）：
## 仅 id==0 的商店、物品 68：天书数量 < 6 且 背包没有 156 时隐藏。
static func shop_slot_skipped(shop_id: int, thing_id: int, tianshu_count: int, has_156: bool) -> bool:
	if shop_id != 0 or thing_id != 68:
		return false
	if tianshu_count < 6:
		return not has_156
	return false

## ShopMenu()（L34088）：先按 JY.SubScene 找商店下标（找不到则什么也不做），
## 再按 id==5? 冯铁匠对白 : 商家对白；价格在 畅想==188 时乘 0.7 并截断（math.modf）；
## 随后 UniversalTradeMenu(ShopName[id+1], itemList, {val=GOLD,name="银两"},
##   {"物品","单价","数量","持有","库存"}, 回调)。
## 本函数返回交易面板载荷：
##   {"action":"trade_menu","kind":"shop","title","shop_id","opening_talk":{...},
##    "items":[{index,id,name,price,hold,total,num=0}],"currency":{val,name,id},"headers", "confirm_label":"购买"}
## 确认后的指令序列见 trade_ops("shop", items, cost)（instruct_32(174,-cost) + 逐项 instruct_32 + 库存/持有更新）。
static func shop_payload(shop_id: int, shop_name: String, shop_table: Dictionary,
		thing_names: Dictionary, holds: Dictionary, gold: int, tianshu_count: int = 0,
		has_156: bool = false, xiangxiang: int = 0) -> Dictionary:
	var discount := 0.7 if xiangxiang == 188 else 1.0
	var items: Array = []
	for s in shop_slots_from_table(shop_table):
		var tid := int(s["id"])
		if tid == -1:
			continue
		if shop_slot_skipped(shop_id, tid, tianshu_count, has_156):
			continue
		var nm: Variant = _lookup(thing_names, tid, "")
		var price := int(float(int(s["price"])) * discount)
		items.append({
			"index": int(s["index"]),
			"id": tid,
			"name": str(nm) if nm != null else "",
			"price": price,
			"base_price": int(s["price"]),
			"hold": int(_lookup(holds, tid, 0)),
			"total": int(s["total"]),
			"num": 0,
		})
	var talk: Dictionary = SHOP_NPC_TALK[5] if shop_id == 5 else SHOP_NPC_TALK[-1]
	return {
		"action": "trade_menu",
		"kind": "shop",
		"shop_id": shop_id,
		"title": shop_name,
		"opening_talk": talk,
		"items": items,
		"currency": {"val": gold, "name": "银两", "id": int(CURRENCY_IDS["shop"])},
		"headers": TradePanel.SHOP_HEADERS.duplicate(),
		"confirm_label": TradePanel.confirm_label_for(shop_name),
	}

## 交易确认后的指令/状态更新描述（把 UI 层与原版回调里的 instruct_32/库存写回解耦）。
## kind: "shop" | "cooking" | "medicine"；items 的 num 为本次确认数量。
## 返回 {"ops": [{op:32,args:[thing_id, ±num]}...], "holds": [{id,inc}...], "shop_stock": [{index,dec}...]}。
static func trade_ops(kind: String, items: Array, cost: int) -> Dictionary:
	var currency_id := int(CURRENCY_IDS.get(kind, 174))
	var ops: Array = []
	var holds: Array = []
	var shop_stock: Array = []
	if cost != 0:
		ops.append({"op": 32, "args": [currency_id, -cost]})
	for it in items:
		if not (it is Dictionary):
			continue
		var n := int(it.get("num", 0))
		if n <= 0:
			continue
		var id := int(it.get("id", -1))
		ops.append({"op": 32, "args": [id, n]})
		holds.append({"id": id, "inc": n})
		if kind == "shop":
			shop_stock.append({"index": int(it.get("index", 0)), "dec": n})
	return {"ops": ops, "holds": holds, "shop_stock": shop_stock}

# ---------------------------------------------------------------- CookingMenu

## CookingMenu()（L33997）入口分派：
##   · 天书数量 < 3 → QZXS("这玩意你现在还不会用，去江湖上阅历一番再说吧")（gold 色，32 号）。
##   · 背包有灶台 220：
##       · 也有 221 → JYMsgBox("请选择", "你想用寻梦阁灶台做什么？", {"酿酒","烹饪","路过"}, 3, 261)，
##         返回 3 则直接退出；1/2 进 cooking_plan。
##       · 否则 → say("酒方菜谱都卖了，还用这玩意儿干啥。")
##   · 背包无 220 → say("酒方菜谱都卖了，还用这玩意儿干啥。")
## 返回 {"stage":"say","text":...} 或 {"stage":"msgbox","action":"cooking_mode",...}。
static func cooking_entry(bag_ids: Array, bag_counts: Array, tianshu_count: int,
		has_220: bool, has_221: bool) -> Dictionary:
	if tianshu_count < 3:
		return {"stage": "say", "text": COOKING_NO_TIANSHU_TEXT, "style": "qzx",
			"source": "CookingMenu L33998-34000"}
	if has_220 and has_221:
		return {
			"stage": "msgbox",
			"action": "cooking_mode",
			"title": "请选择",
			"body": COOKING_MODE_BODY,
			"options": COOKING_MODE_OPTIONS.duplicate(),
			"default_index": 0,
			"source": "CookingMenu L34004-34008；JYMsgBox 默认 select_2=1（首项）",
		}
	return {"stage": "say", "text": COOKING_SOLD_TEXT, "style": "say", "source": "CookingMenu L34042/L34045"}

## CookingMenu 第二步：酒 = 1，烹饪 = 2（对应 JYMsgBox 选项 1/2；3=路过 → {"stage":"none"}）。
## 食材 = 背包物品 210 的数量；< 5 → QZXS("食材不足，无法继续！")。
## 否则返回 UniversalTradeMenu 载荷（L34020-34039）：
##   酿酒工坊：食材 22(5)/23(10)/24(15)/25(25)；烹饪工坊：18(5)/19(10)/20(15)/21(25)。
##   currency = {val=foodNum, name="食材", id=210}，headers = {"物品","需食材","数量","持有"}。
static func cooking_plan(mode: int, bag_ids: Array, bag_counts: Array,
		thing_names: Dictionary, tianshu_count: int = 3) -> Dictionary:
	if mode == 3 or mode <= 0:
		return {"stage": "none"}
	if tianshu_count < 3:
		return {"stage": "say", "text": COOKING_NO_TIANSHU_TEXT, "style": "qzx"}
	var key := 1 if mode == 1 else 2
	var recipe: Dictionary = COOKING_RECIPES[key]
	var food := bag_count(bag_ids, bag_counts, 210)
	if food < 5:
		return {"stage": "say", "text": COOKING_NO_FOOD_TEXT, "style": "qzx", "source": "CookingMenu L34016-34019"}
	var items: Array = []
	for r in recipe["items"]:
		var tid := int(r[0])
		var nm: Variant = _lookup(thing_names, tid, "")
		items.append({
			"id": tid,
			"name": str(nm) if nm != null else "",
			"price": int(r[1]),
			"hold": bag_count(bag_ids, bag_counts, tid),
			"total": null,
			"num": 0,
		})
	return {
		"action": "trade_menu",
		"kind": "cooking",
		"title": str(recipe["title"]),
		"items": items,
		"currency": {"val": food, "name": "食材", "id": int(CURRENCY_IDS["cooking"])},
		"headers": COOKING_HEADERS.duplicate(),
		"confirm_label": TradePanel.confirm_label_for(str(recipe["title"])),
		"source": "CookingMenu L34020-34039",
	}

# ---------------------------------------------------------------- MedicineMenu

## MedicineMenu()（L34047）：
##   · 医书 = 187/188/189 中在背包的种数；< 2 → say("炼药需要相应的两本医书，我似乎还没准备好。")。
##   · 药材 = 背包 209 的数量；< 15 → say("我还没有准备好足够的药材。")。
##   · 天书数量 > 5 → 配方 {2,6,13}，否则 {2,6}，每项 price=15（需药材）。
##   · UniversalTradeMenu("炼药工坊", items, {val=drugNum,name="药材",id=209},
##       {"物品","需药材","数量","持有"}，回调 instruct_32(209,-cost)+逐项 instruct_32+hold）。
## 返回 {"stage":"say","text":...} 或 {"action":"trade_menu","kind":"medicine",...}。
static func medicine_payload(bag_ids: Array, bag_counts: Array, thing_names: Dictionary,
		tianshu_count: int = 0) -> Dictionary:
	var books := 0
	for book_id in [187, 188, 189]:
		if has_item(bag_ids, bag_counts, book_id):
			books += 1
	if books < 2:
		return {"stage": "say", "text": MEDICINE_NO_BOOKS_TEXT, "style": "say", "source": "MedicineMenu L34054-34057"}
	var drug := bag_count(bag_ids, bag_counts, 209)
	if drug < 15:
		return {"stage": "say", "text": MEDICINE_NO_DRUG_TEXT, "style": "say", "source": "MedicineMenu L34058-34065"}
	var recipes: Array = MEDICINE_RECIPES.duplicate(true)
	if tianshu_count > 5:
		recipes.append_array(MEDICINE_RECIPES_EXTRA)
	var items: Array = []
	for r in recipes:
		var tid := int(r[0])
		var nm: Variant = _lookup(thing_names, tid, "")
		items.append({
			"id": tid,
			"name": str(nm) if nm != null else "",
			"price": int(r[1]),
			"hold": bag_count(bag_ids, bag_counts, tid),
			"total": null,
			"num": 0,
		})
	return {
		"action": "trade_menu",
		"kind": "medicine",
		"title": "炼药工坊",
		"items": items,
		"currency": {"val": drug, "name": "药材", "id": int(CURRENCY_IDS["medicine"])},
		"headers": MEDICINE_HEADERS.duplicate(),
		"confirm_label": "炼药",
		"source": "MedicineMenu L34047-34140",
	}
