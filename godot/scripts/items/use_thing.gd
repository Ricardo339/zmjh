## 物品效果分派器（src: dream_v2_zh.lua:26752 UseThing → DefaultUseThing → UseThing_Type0..4）
##
## 宿主：EventRunner（call_fn 复用既有具名函数实现与 UI 宿主；call_op 走 instruct_N）
##      + EventContext（JY.Person / JY.Thing / JY.Base 的真实数据，字段为原版中文键）。
##
## 诚实性约定：未移植的分支必须返回 {"ok": false, "note": "原因"}，绝不伪造效果；
## 上层把 ok=false 如实写进 effect 的 note，不改任何状态。
class_name UseThing
extends RefCounted

const TYPE_MODULES := {
	0: preload("res://scripts/items/use_thing_type0.gd"),
	1: preload("res://scripts/items/use_thing_type1.gd"),
	2: preload("res://scripts/items/use_thing_type2.gd"),
	3: preload("res://scripts/items/use_thing_type3.gd"),
	4: preload("res://scripts/items/use_thing_type4.gd"),
}
const CanUseScript := preload("res://scripts/items/use_thing_can_use.gd")

## items.json 的中文 kind → 原版 JY.Thing[id]["类型"]（无 jy 字段时的兜底）
const KIND_TO_TYPE := {"杂物": 0, "装备": 1, "秘籍": 2, "丹药": 3, "暗器": 4}
## 原版 JY.Status：GAME_SMAP=4 / GAME_WMAP=5
const GAME_WMAP := 5

var ctx: EventContext
var runner: Variant
## 战斗资格判定使用当前人物数值，装备持久写入仍使用事件上下文。
var person_views: Dictionary = {}
## 最近一次 UI / 引擎函数调用失败的原因（供上层如实呈现）
var last_error: String = ""
## 确定性随机队列（探针用）：非空时 random1(n) 弹出 1..n 的值，空时退回 randi_range
var rng_queue: Array = []

## Lua math.random(n)：返回 1..n（n<=1 时恒为 1）；仅供需要原版随机口径的物品分支使用
func random1(n: int) -> int:
	if n <= 1:
		return 1
	if not rng_queue.is_empty():
		var v: Variant = rng_queue.pop_front()
		return clampi(int(v), 1, n)
	return randi_range(1, n)

func _init(ctx_: EventContext, runner_: Variant) -> void:
	ctx = ctx_
	runner = runner_

## UseThing(id)：按 JY.Thing[id]["类型"] 分派到 UseThing_Type0..4。
## 返回 {"ok", "value", "note", "type", "thing_id"}；ok=false 表示该分支未移植或无法执行。
func use(id: int) -> Dictionary:
	last_error = ""
	if ctx == null:
		# 宿主没绑定事件上下文时如实失败，不去碰 null（否则整条链路是脚本错误）。
		return {"ok": false, "value": null, "type": -1, "thing_id": id,
			"note": "物品效果分派器没有绑定事件上下文（ctx 为空），未执行"}
	var t := thing_type(id)
	if not TYPE_MODULES.has(t):
		return {"ok": false, "value": null, "type": t, "thing_id": id,
			"note": "物品 %d「%s」的类型 %s 不在原版分派范围（0..4）" % [id, thing_name(id), str(t)]}
	var mod: RefCounted = (TYPE_MODULES[t] as GDScript).new()
	mod.setup(self)
	var res: Variant = await mod.run(id)
	if not (res is Dictionary):
		res = {"ok": false, "value": null, "note": "类型 %d 的模块没有返回结果" % t}
	var out: Dictionary = res
	out["type"] = t
	out["thing_id"] = id
	return out

# ------------------------------------------------------------------ 数据访问

func thing(id: int) -> Dictionary:
	if not ctx.things.has(id):
		ctx.things[id] = {}
	return ctx.things[id]

func thing_name(id: int) -> String:
	return ctx.thing_name(id)

func thing_int(id: int, key: String, fallback: int = 0) -> int:
	var v: Variant = thing(id).get(key, null)
	if v is int or v is float:
		return int(v)
	if v is String and str(v).is_valid_int():
		return int(str(v))
	return fallback

func set_thing_int(id: int, key: String, value: int) -> void:
	thing(id)[key] = value

func thing_type(id: int) -> int:
	var v: Variant = thing(id).get("类型", null)
	if v is int or v is float:
		return int(v)
	if v is String:
		if str(v).is_valid_int():
			return int(str(v))
		return int(KIND_TO_TYPE.get(str(v), -1))
	return -1

func person(pid: int) -> Dictionary:
	if person_views.has(pid):
		return person_views[pid]
	return ctx.person(pid)

## 武功记录字段（JY.Wugong[id][key]）；表里没有该键时返回 fallback
func wugong_int(wugongid: int, key: String, fallback: int = 0) -> int:
	var rec: Dictionary = ctx.wugong(wugongid)
	if not rec.has(key):
		return fallback
	var v: Variant = rec[key]
	if v is int or v is float:
		return int(v)
	if v is String and str(v).is_valid_int():
		return int(str(v))
	return fallback

func set_wugong_int(wugongid: int, key: String, value: int) -> void:
	ctx.wugong(wugongid)[key] = value

## 武功表里是否有该键（未接入的字段用它如实判定，不猜值）
func wugong_has(wugongid: int, key: String) -> bool:
	return ctx.wugong(wugongid).has(key)

## 人物字段读取；键不存在时返回 fallback（装备槽等运行期字段缺省必须是 -1 而不是 0）
func pget(pid: int, key: String, fallback: int = 0) -> int:
	var rec: Dictionary = ctx.person(pid)
	if not rec.has(key):
		return fallback
	var v: Variant = rec[key]
	if v is int or v is float:
		return int(v)
	if v is String and str(v).is_valid_int():
		return int(str(v))
	return fallback

func pset(pid: int, key: String, value: int) -> void:
	ctx.set_attrib(pid, key, value)

func base_get(key: String, fallback: int = 0) -> int:
	var v: Variant = ctx.base.get(key, null)
	if v is int or v is float:
		return int(v)
	if v is String and str(v).is_valid_int():
		return int(str(v))
	return fallback

func base_set(key: String, value: int) -> void:
	ctx.base[key] = value

func bag_count(id: int) -> int:
	var slot := ctx.bag_slot_of(id)
	return ctx.bag_count_at(slot) if slot > 0 else 0

func has_item(id: int) -> bool:
	return ctx.has_item(id)

## 队伍中是否有此人（等价 inteam → instruct_16 的扫描口径）
func in_team(pid: int) -> bool:
	return ctx.in_team(pid) # 32034–32050。非战斗场景下，畅想角色映射到0号。

## instruct_N：与事件体走同一套语义（EventInterpreter）
func instruct(op: int, args: Array) -> Dictionary:
	if runner == null:
		last_error = "instruct_%d：没有事件执行器宿主" % op
		return {"ok": false, "detail": last_error}
	return runner.call_op(op, args)

# ------------------------------------------------------------------ 原版函数（经 runner.call_fn）

func _call(fname: String, args: Array) -> Dictionary:
	last_error = ""
	if runner == null:
		last_error = "%s：没有事件执行器宿主" % fname
		return {"ok": false, "value": null}
	var res: Dictionary = await runner.call_fn(fname, args)
	if not bool(res.get("ok", false)):
		last_error = "%s 未执行：%s" % [fname, String(res.get("note", res.get("detail", "")))]
	return res

func _value_of(res: Dictionary) -> Variant:
	return res.get("value") if bool(res.get("ok", false)) else null

## say(s, pid, flag)：flag 缺省时按原版规则（pid==0 → 1，否则 0）
func say(text: String, pid: int = 0, flag: int = -1) -> void:
	await _call("say", [text, pid, flag])

## 旁白式提示（原版 QZXS / 无名提示的等价呈现：flag=2，无名牌无立绘）
func notice(text: String) -> void:
	await _call("say", [text, 0, 2])

## JYMsgBox(title, str, button, num, headid, isEsc) → 1 基按钮序号；Esc（isEsc==1）返回 -2；失败返回 null
func msgbox(title: String, body: String, options: Array, num: int = 0, headid: int = 0, is_esc: int = 0) -> Variant:
	return _value_of(await _call("JYMsgBox", [title, body, options, num, headid, is_esc]))

## ShowMenu(menuItem, numItem, numShow, x1, y1, x2, y2, isBox, isEsc, …) → 原序号；取消 0；失败 null
## rows 为 1 基行表 {text, callback, flag}（flag>0 才显示）
func show_menu(rows: Array, num_item: int = -1, num_show: int = 0, is_esc: int = 0) -> Variant:
	if num_item < 0:
		num_item = rows.size()
	return _value_of(await _call("ShowMenu", [rows, num_item, num_show, 0, 0, 0, 0, 0, is_esc]))

## DrawStrBoxYesNo(x, y, str, color, size) → bool；失败 null
func ask_yes_no(text: String) -> Variant:
	return _value_of(await _call("DrawStrBoxYesNo", [-1, -1, text, 0xECECEC, 0]))

## DrawStrBoxWaitKey(s, color, size)：显示文本并等待按键
func wait_key(text: String) -> void:
	await _call("DrawStrBoxWaitKey", [text, 0xECECEC, 0])

## DrawStrBox(x, y, str, color, size)：非阻塞文字框
func draw_box(text: String) -> void:
	await _call("DrawStrBox", [-1, -1, text, 0xECECEC, 0])

## SelectTeamMenu(x, y) → 1 基队伍槽号；取消 0；失败 null
func select_team_menu() -> Variant:
	return _value_of(await _call("SelectTeamMenu", [0, 0]))

## InputNum(str, minNum, maxNum, isEsc, default) → int；取消 nil；失败 null
func input_num(title: String, min_num: int, max_num: int, allow_cancel: bool = true,
		default_value: int = -1) -> Variant:
	var args: Array = [title, min_num, max_num]
	if allow_cancel or default_value >= 0:
		args.append(1 if allow_cancel else null)
	if default_value >= 0:
		args.append(default_value)
	return _value_of(await _call("InputNum", args))

## FloatText(str, color, …)
func float_text(text: String, color: int = 0xECC828) -> void:
	await _call("FloatText", [text, color])

# ------------------------------------------------------------------ 装备 / 秘籍适用判定

## 战斗态暗器入口（UseThing_Type4 → War_UseAnqi）：把物品交给活动 BattleScene 进入选格流程。
## 战斗场景由 Game.active_battle_scene 注册；无活动战斗时如实失败，不改任何状态。
func begin_battle_anqi(id: int) -> Dictionary:
	if ctx == null:
		return {"ok": false, "value": 0, "note": "战斗态暗器：事件上下文为空"}
	var tree := Engine.get_main_loop() as SceneTree
	var game: Node = tree.root.get_node_or_null("Game") if tree != null and tree.root != null else null
	var battle_v: Variant = game.get("active_battle_scene") if game != null else null
	var battle: Node = battle_v as Node if battle_v is Node else null
	if battle == null or not is_instance_valid(battle):
		return {"ok": false, "value": 0,
			"note": "战斗态暗器需要活动战斗场景（War_UseAnqi），当前没有挂载中的 BattleScene"}
	if not battle.has_method("begin_anqi_item"):
		return {"ok": false, "value": 0, "note": "当前 BattleScene 未提供 begin_anqi_item()"}
	var res_v: Variant = battle.call("begin_anqi_item", str(id))
	return res_v as Dictionary if res_v is Dictionary else {
		"ok": false, "value": 0, "note": "BattleScene.begin_anqi_item 未返回结果"}

## 战斗态丹药入口（UseThing_Type3 → War_ThingMenu/UseThingEffect 战斗分支）
## 把物品交给活动 BattleScene：内部处理选目标/药罐子/扣物/回合结束，返回 {ok, value, note}。
func begin_battle_pill(id: int) -> Dictionary:
	if ctx == null:
		return {"ok": false, "value": 0, "note": "战斗态丹药：事件上下文为空"}
	var tree := Engine.get_main_loop() as SceneTree
	var game: Node = tree.root.get_node_or_null("Game") if tree != null and tree.root != null else null
	var battle_v: Variant = game.get("active_battle_scene") if game != null else null
	var battle: Node = battle_v as Node if battle_v is Node else null
	if battle == null or not is_instance_valid(battle):
		return {"ok": false, "value": 0,
			"note": "战斗态丹药需要活动战斗场景（WAR.Person/WAR.Drug*），当前没有挂载中的 BattleScene"}
	if not battle.has_method("begin_pill_item"):
		return {"ok": false, "value": 0, "note": "当前 BattleScene 未提供 begin_pill_item()"}
	var res_v: Variant = battle.call("begin_pill_item", str(id))
	return res_v as Dictionary if res_v is Dictionary else {
		"ok": false, "value": 0, "note": "BattleScene.begin_pill_item 未返回结果"}

## UseThingEffect 战斗分支：按人物编号应用药效（由 battle_scene 调 Rules.apply_battle_pill）
func apply_battle_pill_effect(id: int, pid: int, amount: int = 1) -> Dictionary:
	if ctx == null:
		return {"ok": false, "note": "战斗态 UseThingEffect：事件上下文为空"}
	var tree := Engine.get_main_loop() as SceneTree
	var game: Node = tree.root.get_node_or_null("Game") if tree != null and tree.root != null else null
	var battle_v: Variant = game.get("active_battle_scene") if game != null else null
	var battle: Node = battle_v as Node if battle_v is Node else null
	if battle == null or not is_instance_valid(battle):
		return {"ok": false, "note": "战斗态 UseThingEffect 需要活动 BattleScene（WAR.Drug* 等）"}
	if not battle.has_method("apply_pill_effect_by_pid"):
		return {"ok": false, "note": "当前 BattleScene 未提供 apply_pill_effect_by_pid()"}
	var res_v: Variant = battle.call("apply_pill_effect_by_pid", str(id), pid, amount)
	return res_v as Dictionary if res_v is Dictionary else {
		"ok": false, "note": "BattleScene.apply_pill_effect_by_pid 未返回结果"}

## CanUseThing(id, personid)（src: dream_v2_zh.lua:27197）→ {"ok", "value", "why"}
func can_use_thing(id: int, pid: int) -> Dictionary:
	return CanUseScript.can_use_thing(self, id, pid)

## DoubleWeapon(pid)（src: dream_v2_zh.lua:39531）→ {"ok", "value", "why"}
func double_weapon(pid: int) -> Dictionary:
	return CanUseScript.double_weapon(self, pid)
