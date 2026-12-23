extends RefCounted
## UseThing_Type0（剧情物品）（src: dream_v2_zh.lua:26772-27196）
##
## 原版结构（反编译 Lua 带 goto / 重复块，已按语义重建）：
##   1. id == 326（存档道具，L26774-26801）：模式 > 1 → 一梦==1 走云存档（SaveRecord(11) + CC.SyncString 回执），
##      否则走 RogueRestore()（roguelike 模式）；两路都依赖未接线能力，返回 ok=false。
##      模式 <= 1 时落回通用分支（原版 L26974-26999 的通用块，与 L27172-27196 同义）。
##   2. id == 182（罗盘，L27000-27171）：在队 683 号人物且（标准>0 且 625 号人物声望==50，或 畅想==588/683）时
##      占卜：对白 → 5 选 1 菜单 → 写「个人觉醒」（畅想==683 写人物 0，否则写人物 683）→ 对白。
##      占卜后不返回，仍继续走通用分支。
##   3. 通用分支（L27172-27196）：子地图里对朝向相邻格用物品 → d_num = GetS(SubScene, x, y, 3)；
##      d_num >= 0 时 JY.CurrentThing = id、EventExecute(d_num, 2)（CallCEvent(GetD(SubScene, d_num, 3))）并返回 1，
##      否则返回 0。主地图（JY.Status == GAME_MMAP=2）同理用 Base["人X"/"人Y"] + GetS(-1, x, y, 3)；都不满足时返回 nil。
##      反编译里 L26802-26973 的 182 块位于 id==326 分支内（id 为 326 时永不成立），是 L27000-27171 的重复死代码。
##
## 事件槽数据说明（godot/scripts/events/event_context.gd:420-450）：
##   EventContext 的 GetS/GetD 运行期表默认全空：get_s 未写入时返回 0（原版空格 GetS 是 -1），故不能直接用 0 <= get_s 判定。
##   场景事件槽真实数据在 events_real.json（槽记录含 x/y/index/event1/event2/event3），这里以槽记录的 event2
##   作为 GetD(场景, d_num, 3) 的等价物；ctx.get_s 读到 >0 视为运行期 SetS 覆盖、<0 视为被清空。

## 原版 JY.Status 常量（src: dream_v2_zh.lua:55853-55856）
const STATUS_MMAP := 2
const STATUS_SMAP := 4
const STATUS_WMAP := 5

## CC.DirectX / CC.DirectY（src: dream_v2_zh.lua:56639-56640），按 人方向 0..3 取
const DIR_X: Array[int] = [0, 1, -1, 0]
const DIR_Y: Array[int] = [-1, 0, 0, 1]

const EVENTS_JSON := "res://assets/content/events_real.json"
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const FangyuanStoryScript := preload("res://scripts/events/fangyuan_story.gd")
const COMPASS_PID := 683
const COMPASS_ASK := "ｎ哥哥，这罗盘似乎还可以占卜吉凶，倘若是你的话，你认为什么最重要呢？"
const COMPASS_ASK_SELF := "到底什么最重要呢？"
const COMPASS_DONE := "嘻嘻，那我以后多多为你祈福！"

## events_real.json 的「场景 block -> 槽列表」缓存（仅在 ContentDB 取不到时使用）
static var _events_by_block: Dictionary = {}
static var _events_loaded: bool = false

var ut: Variant

func setup(host: Variant) -> void:
	ut = host

func run(id: int) -> Dictionary:
	if id == FangyuanSystemScript.ITEM_CICADA:
		return await _item_347_cicada()
	if FangyuanSystemScript.is_mortal_gu(id):
		return await _item_mortal_gu(id)
	if id == 326 and ut.base_get("模式", 0) > 1:
		return await _item_326_mode_gt1()
	var prefix: String = ""
	if id == 182:
		var compass: Dictionary = await _compass_divine()
		if not bool(compass.get("ok", false)):
			return {"ok": false, "value": null, "note": String(compass.get("note", ""))}
		prefix = String(compass.get("note", ""))
	var out: Dictionary = await _front_slot(id)
	if prefix != "":
		var tail: String = String(out.get("note", ""))
		out["note"] = prefix if tail == "" else prefix + "；" + tail
	return out

# ------------------------------------------------------------------ id == 347（春秋蝉）& 332..346（凡蛊）

func _item_mortal_gu(id: int) -> Dictionary:
	var def: Dictionary = FangyuanSystemScript.GU_DEFS.get(id, {})
	var gname: String = String(def.get("name", ut.thing_name(id)))
	var rank: int = int(def.get("rank", 1))
	var sid: int = int(def.get("skill_id", 0))
	var desc: String = String(ut.thing(id).get("物品说明", ""))
	if FangyuanSystemScript.is_fangyuan_ctx(ut.ctx):
		FangyuanSystemScript.sync_fangyuan_state(ut.ctx)
		var sk_txt := "战斗中可凭空窍真元直接催动对应蛊术" if sid > 0 else "已常驻温养于空窍中，持续提供被动增益"
		await ut.draw_box("【%d转凡蛊 · %s】\n%s\n当前空窍：%s（%s）" % [
			rank, gname, desc, FangyuanSystemScript.rank_name(FangyuanSystemScript.current_rank(ut.ctx.base)), sk_txt])
		return {"ok": true, "value": 1, "note": "检视凡蛊「%s」并同步空窍蛊术" % gname}
	await ut.draw_box("奇虫「%s」散发着异界灵气，寻常武林中人无从催动。" % gname)
	return {"ok": true, "value": 0, "note": "非方源无法催动蛊虫「%s」" % gname}

func _item_347_cicada() -> Dictionary:
	if not FangyuanSystemScript.is_fangyuan_ctx(ut.ctx):
		await ut.draw_box("一只黯淡沉睡的青金奇蝉，似乎只认异界天外之魔为主。")
		return {"ok": true, "value": 0, "note": "非方源无法催动春秋蝉"}
	var rem: int = FangyuanSystemScript.remaining_cicada_inscriptions(ut.ctx.base)
	var has_anc: bool = FangyuanSystemScript.has_active_anchor(ut.ctx.base)
	var curse: int = int(ut.ctx.base.get("黑棺厄运", 0))
	var hw: int = int(ut.ctx.base.get("天意狙击战数", 0))
	var can_break: bool = FangyuanStoryScript.is_break_world_ready(ut.ctx)
	var summary := "【本命奇蛊 · 春秋蝉】*剩余刻录次数：%d / %d　|　当前光阴锚点：%s*黑棺厄运：%d 层　|　天意狙击：余 %d 战*提示：刻录光阴锚点消耗 1 次次数；逆转光阴将销毁当前锚点并触发反噬（双率-5%/层、3战天意狙击、银两折半，绝不永久削减攻防血元）。" % [
		rem, FangyuanSystemScript.MAX_CICADA_USES, "已刻录" if has_anc else "无", curse, hw]
	var opts: Array = [
		"刻录光阴锚点（余%d次）" % rem,
		"催动光阴逆转（回档）" if has_anc else "无锚点可回溯",
		"审视破界推演（凡蛊 / 天书进度）",
	]
	if can_break:
		opts.append("以十四天书撕裂界壁（破界终章）")
	opts.append("暂不动用")
	var close_idx: int = opts.size()
	var pick: Variant = await ut.msgbox("春秋蝉 · 光阴长河", summary, opts, close_idx, 1)
	if pick == null or int(pick) <= 0 or int(pick) == close_idx:
		return {"ok": true, "value": 0, "note": "暂未催动春秋蝉"}
	if int(pick) == 3:
		await ut.draw_box(FangyuanStoryScript.sense_world_progress(ut.ctx))
		return {"ok": true, "value": 1, "note": "审视古月方源破界推演与进度"}
	if can_break and int(pick) == 4:
		var end_pick: Variant = await ut.msgbox(
			"十四天书 · 破开此界胎膜",
			"五转紫晶真元燃起，十四部天书道痕在虚空中撕开一道漆黑裂隙！*裂缝彼端隐约浮现蛊界残影与更遥远的未知诸天——此刻，古月方源当如何抉择？",
			["撕裂界壁 · 重返蛊界", "跨越虚空 · 另寻诸天", "暂留此界 · 炼尽余韵"], 3, 1)
		var ep_i := int(end_pick) if end_pick != null else 3
		if ep_i == 1:
			ut.ctx.base["方源破界结局"] = "重返蛊界"
			await ut.draw_box("【破界终章 · 重返蛊界】\n十四部天书化作漫天金光燃尽，春秋蝉发出最后一声清越长鸣！\n古月方源黑袍猎猎，瞥了一眼身后尘埃落定的江湖，冷然一笑：\n「前世故土已是过往，这方江湖亦不过驿站——唯有永生，值得我一往无前！」\n身影没入裂隙，直指蛊界五域混沌彼端！（结局已铭记，仍可继续游历江湖）")
			return {"ok": true, "value": 1, "note": "达成破界结局：重返蛊界"}
		if ep_i == 2:
			ut.ctx.base["方源破界结局"] = "踏往诸天万界"
			await ut.draw_box("【破界终章 · 踏往诸天万界】\n「既已破过一次蛊界，又借十四天书踏平这方江湖——何妨趁此裂隙，去看看更浩瀚的诸天万界？」\n古月方源纵身跃入未知虚空裂隙，五转紫晶真元在星河乱流中化作一抹决绝寒芒。\n此界江湖从此只留下一段「无内力、驱异蛊、不入正邪」的黑袍天魔传说！（结局已铭记，仍可继续游历江湖）")
			return {"ok": true, "value": 1, "note": "达成破界结局：踏往诸天万界"}
		await ut.draw_box("古月方源缓缓收起天书道痕：「界门既已在掌中，倒不急着离去——这方江湖尚有几处余利未尽，容我再细细收割干净。」")
		return {"ok": true, "value": 0, "note": "暂留此界继续游历"}
	var loop := Engine.get_main_loop()
	var game: Node = (loop as SceneTree).root.get_node_or_null("Game") if loop is SceneTree and (loop as SceneTree).root != null else null
	var gp: Variant = game.get("event_gameplay") if game != null else null
	var dir: Node = gp.get("map_director") if gp != null and gp is Object else null
	if int(pick) == 1:
		if rem <= 0:
			await ut.draw_box("春秋蝉三次光阴残光已尽，再无力刻录光阴锚点！")
			return {"ok": true, "value": 0, "note": "春秋蝉刻录次数已尽"}
		if dir != null and is_instance_valid(dir) and dir.has_method("fangyuan_inscribe_cicada"):
			var res: Dictionary = dir.call("fangyuan_inscribe_cicada")
			if bool(res.get("ok", false)):
				await ut.draw_box("一缕青金蝉光没入光阴长河——光阴锚点已刻录！（春秋蝉剩余次数：%d / %d）" % [
					int(res.get("remaining", 0)), FangyuanSystemScript.MAX_CICADA_USES])
				return {"ok": true, "value": 1, "note": "刻录春秋蝉光阴锚点成功"}
			await ut.draw_box("刻录失败：%s" % String(res.get("reason", "")))
			return {"ok": false, "value": null, "note": String(res.get("reason", ""))}
		return {"ok": false, "value": null, "note": "当前场景不支持刻录春秋蝉光阴锚点"}
	if int(pick) == 2:
		if not has_anc:
			await ut.draw_box("尚未刻录任何光阴锚点，光阴长河无可回溯！")
			return {"ok": true, "value": 0, "note": "无光阴锚点"}
		var confirm: Variant = await ut.msgbox("催动春秋蝉", "确定逆转光阴回到锚点？*将消耗当前光阴锚点，叠 1 层黑棺厄运、触发 3 战天意狙击并折损半数银两。", ["取消", "逆转光阴"], 2, 1)
		if int(confirm) != 2:
			return {"ok": true, "value": 0, "note": "取消光阴逆转"}
		if dir != null and is_instance_valid(dir) and dir.has_method("fangyuan_trigger_cicada_reversal"):
			var rev: Dictionary = dir.call("fangyuan_trigger_cicada_reversal")
			if bool(rev.get("ok", false)):
				return {"ok": true, "value": 1, "note": "已催动春秋蝉逆转光阴"}
			await ut.draw_box("逆转光阴失败：%s" % String(rev.get("reason", "")))
			return {"ok": false, "value": null, "note": String(rev.get("reason", ""))}
		return {"ok": false, "value": null, "note": "当前场景不支持光阴逆转"}
	return {"ok": true, "value": 0, "note": ""}

# ------------------------------------------------------------------ id == 326（存档道具）

## L26774-26801：模式 > 1。一梦走临时云存档（未接线）；其余模式确认后消耗道具、
## rmg 计数 +1 并 RogueRestore()（无参调用只重置待选列表，不清效果、不改 Count）。
func _item_326_mode_gt1() -> Dictionary:
	var mode: int = ut.base_get("模式", 0)
	var yimeng: int = ut.base_get("一梦", 0)
	if yimeng == 1:
		return {"ok": false, "value": null,
			"note": "存档道具 326（模式=%d、一梦=1）：「是否临时存档？」后依赖云存档 SaveRecord(11) 与 CC.SyncString 回执（src: dream_v2_zh.lua:26775-26790），云存能力未接线，未执行" % mode}
	var z: Variant = await ut.msgbox("请选择", "是否强制开启存档功能？", ["否", "是"], 2, 0)
	if z == null:
		return {"ok": false, "value": null,
			"note": "存档道具 326：「是否强制开启存档功能？」选择框不可用：%s" % ut.last_error}
	if int(z) != 2:
		return {"ok": true, "value": null,
			"note": "存档道具 326（模式=%d）：选择「否」，未消耗道具、未改任何状态" % mode}
	var ins: Dictionary = ut.instruct(32, [326, -1])
	if not bool(ins.get("ok", false)):
		return {"ok": false, "value": null,
			"note": "存档道具 326：instruct_2(326,-1) 未执行：%s" % String(ins.get("detail", ""))}
	ut.ctx.set_s(88, 7, 27, 2, ut.ctx.get_s(88, 7, 27, 2) + 1)
	ut.ctx.rogue_restore()
	return {"ok": true, "value": null,
		"note": "存档道具 326（模式=%d）：确认强制开启存档，消耗 1 个道具，rmg 计数 +1，RogueRestore() 已重置待选列表（效果/计数保持不变）" % mode}

# ------------------------------------------------------------------ id == 182（罗盘）

## L27000-27171：占卜（条件 → 对白 → 菜单 → 写个人觉醒 → 对白）
func _compass_divine() -> Dictionary:
	if not ut.in_team(COMPASS_PID):
		return {"ok": true, "value": null, "note": "罗盘 182：队伍中没有 683 号人物（inteam(683)=false），不触发占卜"}
	var biaozhun: int = ut.base_get("标准", 0)
	var changxiang: int = ut.base_get("畅想", -1)
	var fame: int = ut.pget(625, "声望", 0)
	var can: bool = false
	if biaozhun > 0:
		can = fame == 50 or changxiang == 588 or changxiang == COMPASS_PID
	else:
		can = changxiang == 588 or changxiang == COMPASS_PID
	if not can:
		return {"ok": true, "value": null,
			"note": "罗盘 182：占卜条件未满足（标准=%d、625 号人物声望=%d、畅想=%d），不触发占卜" % [biaozhun, fame, changxiang]}
	if changxiang == COMPASS_PID:
		await ut.say(COMPASS_ASK_SELF, COMPASS_PID)
	else:
		await ut.say(COMPASS_ASK, COMPASS_PID)
	var rows: Array = [
		["力量最重要", null, 1],
		["体格最重要", null, 1],
		["健康最重要", null, 1],
		["生命最重要", null, 1],
		["都不重要", null, 1],
	]
	# src: 27026 / 27059 / 27090：ShowMenu(..., isBox=1, isEsc=0)，Esc 被忽略不可取消。
	var picked: Variant = await ut.show_menu(rows, 5, 0, 0)
	if picked == null:
		return {"ok": false, "value": null,
			"note": "罗盘 182 占卜菜单不可用：%s" % String(ut.last_error)}
	var r: int = int(picked)
	var orig: int = r
	if r == 5:
		r = 0
	var who: int = 0 if changxiang == COMPASS_PID else COMPASS_PID
	ut.pset(who, "个人觉醒", r)
	await ut.say(COMPASS_DONE, COMPASS_PID)
	return {"ok": true, "value": null,
		"note": "罗盘 182 占卜已执行：个人觉醒 = %d（写入人物 %d，ShowMenu 原序号 %d）" % [r, who, orig]}

# ------------------------------------------------------------------ 通用分支（L27172-27196）

func _front_slot(id: int) -> Dictionary:
	var ctx: Variant = ut.ctx
	var sub: int = int(ctx.cur_scene)
	if sub >= 0:
		var dir: int = ut.base_get("人方向", 0)
		if dir < 0 or dir > 3:
			return {"ok": false, "value": null,
				"note": "人方向=%d 越界（原版 CC.DirectX[人方向 + 1] 只覆盖 0..3）" % dir}
		var x: int = ut.base_get("人X1", 0) + DIR_X[dir]
		var y: int = ut.base_get("人Y1", 0) + DIR_Y[dir]
		return await _trigger_cell(id, sub, str(sub), x, y, "子地图 %d" % sub)
	if int(ctx.status) == STATUS_MMAP:
		if not ctx.base.has("人X") or not ctx.base.has("人Y"):
			return {"ok": false, "value": null,
				"note": "主地图（GAME_MMAP=2）分支依赖 Base[\"人X\"]/Base[\"人Y\"] 与 GetS(-1, x, y, 3)（src: dream_v2_zh.lua:27184-27195）：本工程 EventContext 未绑定主地图坐标（Base 无 人X/人Y 键），且主地图 event.002 原版为空表，未移植"}
		var dir2: int = ut.base_get("人方向", 0)
		if dir2 < 0 or dir2 > 3:
			return {"ok": false, "value": null,
				"note": "人方向=%d 越界（原版 CC.DirectX[人方向 + 1] 只覆盖 0..3）" % dir2}
		var mx: int = ut.base_get("人X", 0) + DIR_X[dir2]
		var my: int = ut.base_get("人Y", 0) + DIR_Y[dir2]
		# 主地图事件网格原版全空，只可能来自运行期 SetS 覆盖
		var md: int = int(ctx.get_s(-1, mx, my, 3))
		if md > 0:
			var mev: int = int(ctx.get_d(-1, md, 3))
			if mev > 0:
				return await _run_slot_event(id, "主地图格 (%d,%d) 运行期事件槽 #%d" % [mx, my, md], md, mev)
			return {"ok": true, "value": 1,
				"note": "主地图格 (%d,%d) 运行期事件槽 #%d 的物品触发事件号=%d（<=0）：原版不执行事件，返回 1" % [mx, my, md, mev]}
		return {"ok": true, "value": 0,
			"note": "主地图格 (%d,%d) 无事件槽（原版 event.002 为空表，运行期 GetS=%d），返回 0" % [mx, my, md]}
	return {"ok": true, "value": null,
		"note": "当前不在子地图（SubScene=%d）也不在主地图（Status=%d 非 GAME_MMAP=2）：原版走到函数末尾返回 nil（不触发事件）" % [sub, int(ctx.status)]}

## 子地图朝向格：解析事件槽 → 有槽返回 1 / 无槽返回 0（原版 GetS(scene, x, y, 3) 的 0 <= d_num 判定）
func _trigger_cell(id: int, scene_key: int, block: String, x: int, y: int, where_desc: String) -> Dictionary:
	var ctx: Variant = ut.ctx
	# 槽位号 = events_real.json 该场景 events 数组的下标（记录里的 index 字段不是槽位号）；
	# 运行期 D 表由 EventContext 维护，instruct_3 / SetD 会改写（北丑的物品事件 697 就是
	# 主动事件 695 运行时写进本格字段 3 的）。
	var rt: int = int(ctx.get_s(scene_key, x, y, 3))
	var slot_index: int = rt if rt > 0 else int(ctx.slot_at(scene_key, x, y))
	if slot_index < 0:
		return {"ok": true, "value": 0,
			"note": "%s 朝向格 (%d,%d) 没有事件槽（原版 GetS(level 3) = -1），返回 0" % [where_desc, x, y]}
	var eventnum: int = int(ctx.get_d(scene_key, slot_index, 3))
	if eventnum <= 0:
		return {"ok": true, "value": 1,
			"note": "%s 格 (%d,%d) 事件槽 #%d 的物品触发事件号 event2=%d（<=0）：原版 EventExecute 不调用事件，仍返回 1" % [where_desc, x, y, slot_index, eventnum]}
	return await _run_slot_event(id, "%s 格 (%d,%d) 事件槽 #%d" % [where_desc, x, y, slot_index], slot_index, eventnum)

## EventExecute(d_num, 2) 的等价实现（src: dream_v2_zh.lua:31161-31175）：
##   JY.CurrentThing = id → CallCEvent(GetD(SubScene, d_num, 3)) → JY.CurrentThing = -1。
## 嵌套执行前把 ctx.cur_event 设为槽号（对齐 JY.CurrentD，供 GetD/SetD 的 -2 归一），执行后还原外层值。
func _run_slot_event(id: int, where_desc: String, slot_index: int, eventnum: int) -> Dictionary:
	var ctx: Variant = ut.ctx
	var host_runner: Variant = ut.runner
	if host_runner == null or not (host_runner is Object) or not (host_runner as Object).has_method("call_fn"):
		return {"ok": false, "value": null,
			"note": "触发朝向格物品事件 #%d 依赖 EventRunner（ut.runner 为空或没有 call_fn），未执行" % eventnum}
	var prev_event: int = int(ctx.cur_event)
	ctx.current_thing = id
	if slot_index >= 0:
		ctx.cur_event = slot_index
	var res_v: Variant = await host_runner.call_fn("CallCEvent", [eventnum])
	ctx.current_thing = -1
	ctx.cur_event = prev_event
	var res: Dictionary = res_v if res_v is Dictionary else {}
	if not bool(res.get("ok", false)):
		var why: String = String(res.get("note", ""))
		if why == "":
			why = String(res.get("detail", ""))
		return {"ok": false, "value": null,
			"note": "%s → 物品触发事件 #%d 未执行（CallCEvent）：%s" % [where_desc, eventnum, why]}
	return {"ok": true, "value": 1,
		"note": "%s → EventExecute(%d, 2)：物品触发事件 #%d 已执行（JY.CurrentThing=%d）" % [where_desc, slot_index, eventnum, id]}

# ------------------------------------------------------------------ 事件槽数据（events_real.json）

## 在场景 block 的槽列表里找坐标 (x, y) 的槽记录（同格多条时优先 event2 > 0 的那条）
## 返回 {"ok": bool, "has": bool, "record": Dictionary, "why": String}
func _find_slot(block: String, x: int, y: int) -> Dictionary:
	var load_res: Dictionary = _load_scene_events(block)
	if not bool(load_res.get("ok", false)):
		return {"ok": false, "has": false, "record": {}, "why": String(load_res.get("why", ""))}
	var events_v: Variant = load_res.get("events", [])
	var events: Array = events_v if events_v is Array else []
	var first_hit: Dictionary = {}
	for e in events:
		if not (e is Dictionary):
			continue
		var rec: Dictionary = e
		if int(rec.get("x", -1)) != x or int(rec.get("y", -1)) != y:
			continue
		if first_hit.is_empty():
			first_hit = rec
		if int(rec.get("event2", -1)) > 0:
			return {"ok": true, "has": true, "record": rec, "why": ""}
	if not first_hit.is_empty():
		return {"ok": true, "has": true, "record": first_hit, "why": ""}
	return {"ok": true, "has": false, "record": {}, "why": ""}

## 取场景 block 的事件槽列表：优先 ContentDB.get_events（运行时已加载的真实数据），回退直接解析 events_real.json 并缓存
func _load_scene_events(block: String) -> Dictionary:
	if block.is_empty():
		return {"ok": false, "events": [], "why": "场景 block 为空"}
	var db: Node = _content_db_node()
	if db != null and db.has_method("get_events"):
		var arr_v: Variant = db.call("get_events", block)
		if arr_v is Array and not (arr_v as Array).is_empty():
			return {"ok": true, "events": arr_v, "why": ""}
	_ensure_events_cache()
	if not _events_loaded:
		return {"ok": false, "events": [], "why": "events_real.json 不可用（%s 读取或解析失败）" % EVENTS_JSON}
	return {"ok": true, "events": _events_by_block.get(block, []), "why": ""}

## 取 ContentDB 节点（不直接写 autoload 标识符：--check-only / --script 阶段 autoload 未注册）
func _content_db_node() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("ContentDB")
	return null

func _ensure_events_cache() -> void:
	if _events_loaded:
		return
	if not FileAccess.file_exists(EVENTS_JSON):
		return
	var txt: String = FileAccess.get_file_as_string(EVENTS_JSON)
	if txt.is_empty():
		return
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return
	var scenes_v: Variant = (parsed as Dictionary).get("scenes", null)
	if not (scenes_v is Array):
		return
	for s in (scenes_v as Array):
		if not (s is Dictionary):
			continue
		var row: Dictionary = s
		var key: String = str(row.get("id", ""))
		var evs: Variant = row.get("events", [])
		if key.is_empty() or not (evs is Array):
			continue
		_events_by_block[key] = evs
	_events_loaded = true
