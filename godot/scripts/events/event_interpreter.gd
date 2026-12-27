## 事件指令解释器：按指令编号（0..67）分发，在 EventContext 上求值并产出效果记录。
## 每条效果形如：
##   {"op": 3, "kind": "event_change", "ok": true, "detail": "...", "todo": "", "src": 31482}
## ok=false 表示该条本版本无法真正执行，todo 写明缺什么（绝不静默吞掉）。
## 有返回值的指令（instruct_4/16/18/20/28/29/31/36/42/43/50/55/60/61 等）额外带 "value" 键，
## 供 event_program@2 的表达式语境取用；无返回值 / 需引擎的指令不带该键，表达式层会显式判「无法求值」。
## @2 的语句节点由 EventRunner 执行（控制流在那一层），本类只提供逐条指令语义 call_op()。
## 语义来源逐条标注行号，只翻译逻辑、不复制原文：
##   文中所有 `## src: NNNN` 均等价于 `# src: dream_v2.lua:NNNN`。
## TODO_USER: 本层无法真正执行的指令，会在效果里带 todo_user = "TODO_USER" 并写明缺口；
##            需要补哪些条目用 EventOpcodes.blocked_ids() 取，不静默空跑、不编造剧情。
class_name EventInterpreter
extends RefCounted

## 缺口条目的显式标记。凡本版本无法真正执行的指令，效果记录里都会带上它，
## 便于用一次全文检索列出所有待补项（不做静默空跑）。
const TODO_USER := "TODO_USER"

## 本轮执行中无法完成的条数（供 UI 汇总）
var todo_count: int = 0

## JY.Status 55851–55859：2 为大地图、4 为子地图，战斗中才停用 instruct_16 的畅想映射。
const GAME_DEAD := 6
const GAME_WMAP := 5
## CC.COUPLEID（58383–58387）及 CC.AllPersonExit（58215–58290）。
## 后者第一列为人物编号。核对 74 个 PersonExit 归位事件均写场景 70，合并共享槽和双槽。
const CC_COUPLEID := {143: [144, 145, 146, 147, 148], 155: [615], 585: [586, 587], 592: [615]}
const EXIT_SLOTS := [
	1, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22,
	23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41,
	42, 43, 44, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 58, 59, 66, 67, 68, 69,
	70, 72, 73, 74, 75, 76, 80, 83, 84, 86, 87, 90, 91, 92, 93, 94, 95, 96, 99,
]
## 银两的 Thing key。原版 CC.MoneyID 常量未取得，但工程内有两处独立证据指向 174：
##   · save_state.json#inventory 里 name=银两 的条目 id=174（EventContext.MONEY_THING_ID）；
##   · 新档开场事件 691 的 instruct_2(174, 3000)（开局发 3000 两）。
## 用 -999 哨兵会让 instruct_2 / instruct_32 加减银两后 JY.GOLD 不同步（op 31 金钱判定与商店读到旧值）。
const MONEY_ID := 174
## 子地图数量（来源：events_real.json layout.submap_count = 131）
const SCENE_NUM := 131
## 需要 JY.Restart 守卫的指令（重开局流程中直接返回）
const RESTART_GUARDED := [3, 13, 14, 15, 25, 27, 30]

## 顺序执行整个程序，返回效果序列
func run(program: EventProgram, ctx: EventContext) -> Array[Dictionary]:
	todo_count = 0
	var effects: Array[Dictionary] = []
	for ins in program.instructions:
		var op := int(ins.get("op", -1))
		var args: Array = ins.get("args", [])
		var eff := _exec(op, args, ctx)
		if not bool(eff.get("ok", false)):
			todo_count += 1
		effects.append(eff)
	return effects

## 单条指令求值入口（@2 的 call 节点、以及表达式里的 instruct_N 都走这里）
func call_op(op: int, args: Array, ctx: EventContext) -> Dictionary:
	return _exec(op, args, ctx)

func _exec(op: int, args: Array, ctx: EventContext) -> Dictionary:
	if RESTART_GUARDED.has(op) and ctx.restart == 1:
		return _eff(op, "skipped", true, "重开局流程中跳过（JY.Restart == 1）")
	match op:
		0: return _op0(args, ctx)
		1: return _op1(args, ctx)
		2: return _op2(args, ctx)
		3: return _op3(args, ctx)
		4: return _op4(args, ctx)
		5: return _op5(args, ctx)
		6: return _op6(args, ctx)
		7: return _op7(args, ctx)
		8: return _op8(args, ctx)
		9: return _op9(args, ctx)
		10: return _op10(args, ctx)
		11: return _op11(args, ctx)
		12: return _op12(args, ctx)
		13: return _op13(args, ctx)
		14: return _op14(args, ctx)
		15: return _op15(args, ctx)
		16: return _op16(args, ctx)
		17: return _op17(args, ctx)
		18: return _op18(args, ctx)
		19: return _op19(args, ctx)
		20: return _op20(args, ctx)
		21: return _op21(args, ctx)
		22: return _op22(args, ctx)
		23: return _op23(args, ctx)
		24: return _op24(args, ctx)
		25: return _op25(args, ctx)
		26: return _op26(args, ctx)
		27: return _op27(args, ctx)
		28: return _op28(args, ctx)
		29: return _op29(args, ctx)
		30: return _op30(args, ctx)
		31: return _op31(args, ctx)
		32: return _op32(args, ctx)
		33: return _op33(args, ctx)
		34: return _op34(args, ctx)
		35: return _op35(args, ctx)
		36: return _op36(args, ctx)
		37: return _op37(args, ctx)
		38: return _op38(args, ctx)
		39: return _op39(args, ctx)
		40: return _op40(args, ctx)
		41: return _op41(args, ctx)
		42: return _op42(args, ctx)
		43: return _op43(args, ctx)
		44: return _op44(args, ctx)
		45: return _op45(args, ctx)
		46: return _op46(args, ctx)
		47: return _op47(args, ctx)
		48: return _op48(args, ctx)
		49: return _op49(args, ctx)
		50: return _op50(args, ctx)
		51: return _op51(args, ctx)
		52: return _op52(args, ctx)
		53: return _op53(args, ctx)
		54: return _op54(args, ctx)
		55: return _op55(args, ctx)
		56: return _op56(args, ctx)
		57: return _op57(args, ctx)
		58: return _op58(args, ctx)
		59: return _op59(args, ctx)
		60: return _op60(args, ctx)
		61: return _op61(args, ctx)
		62: return _op62(args, ctx)
		63: return _op63(args, ctx)
		64: return _op64(args, ctx)
		65: return _op65(args, ctx)
		66: return _op66(args, ctx)
		67: return _op67(args, ctx)
		_:
			return _eff(op, "error", false, "未知指令号 %d" % op)

# ------------------------------------------------------------------ 工具

## value 为指令的返回值（供 event_program@2 的表达式语境取用）；null 表示该指令不产生返回值
func _eff(op: int, kind: String, ok: bool, detail: String, todo: String = "",
		value: Variant = null) -> Dictionary:
	var out := {
		"op": op,
		"kind": kind,
		"ok": ok,
		"detail": detail,
		"todo": todo,
		"todo_user": TODO_USER if not todo.is_empty() else "",
		"src": int(EventOpcodes.spec(op).get("src", 0)),
	}
	if value != null:
		out["value"] = value
	return out

func _a(args: Array, i: int, fallback: int = 0) -> int:
	if i < args.size() and args[i] != null:
		return int(args[i])
	return fallback

## 武功是否已习得（src: ExistKf 口径，扫 武功1..KfNum）
func _has_kf(ctx: EventContext, personid: int, kfid: int) -> bool:
	var target := ctx.map_person(personid)
	for i in range(1, EventContext.KF_NUM + 1):
		if ctx.attrib(target, "武功%d" % i) == kfid:
			return true
	return false

# ------------------------------------------------------------------ 指令实现

## src: 31427 清屏
func _op0(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(0, "clear", true, "清屏并重绘场景底图")

## src: 31451 对白（ReadTalk → TalkEx）
func _op1(args: Array, _ctx: EventContext) -> Dictionary:
	var talkid := _a(args, 0)
	var headid := _a(args, 1)
	return _eff(1, "text", false,
		"对白请求：talkid=%d 头像=%d" % [talkid, headid],
		"对白正文取自 CC.TDX / CC.TRP，工程内无该数据表；参考 Lua 也不含对白正文")

## src: 31458 增减物品并提示
func _op2(args: Array, ctx: EventContext) -> Dictionary:
	var thingid := _a(args, 0)
	var num := _a(args, 1)
	# src: 31459-31461：JY.Thing[thingid] == nil 时原版直接返回。
	if not ctx.things.has(thingid):
		return _eff(2, "item_change", true, "物品 #%d 不在 JY.Thing 中，原版直接返回" % thingid)
	var sub := _op32([thingid, num], ctx)
	if not bool(sub.get("ok", false)):
		return _eff(2, "item_change", false, "物品增减：%s ×%d" % [ctx.thing_name(thingid), num], String(sub.get("todo", "")))
	var verb := "得到物品" if num > 0 else "失去物品"
	return _eff(2, "item_change", true,
		"%s %s ×%d" % [verb, ctx.thing_name(thingid), abs(num)])

## src: 31482 改写事件槽 D 表 0..10
func _op3(args: Array, ctx: EventContext) -> Dictionary:
	var sceneid := _a(args, 0, -2)
	var id := _a(args, 1, -2)
	var eff_scene := ctx.cur_scene if sceneid == -2 else sceneid
	var eff_event := ctx.cur_event if id == -2 else id
	var changed: Array[String] = []
	for field in range(0, 11):
		var v := _a(args, field + 2, -2)
		# src: 31519-31530：坐标字段 9/10 必须同时给出且都 > 0 才整对写入并搬迁事件槽；
		# 任一为 -2 或 <= 0 时两者都不写。
		if field == 9:
			var v10 := _a(args, 12, -2)
			if v10 != -2 and v > 0 and v10 > 0:
				var old_x := ctx.get_d(eff_scene, eff_event, 9)
				var old_y := ctx.get_d(eff_scene, eff_event, 10)
				ctx.set_s(eff_scene, old_x, old_y, 3, -1)
				ctx.set_d(eff_scene, eff_event, 9, v)
				ctx.set_d(eff_scene, eff_event, 10, v10)
				ctx.set_s(eff_scene, v, v10, 3, eff_event)
				changed.append("字段9=%d、字段10=%d" % [v, v10])
			continue
		if field == 10:
			continue
		if v == -2:
			continue
		ctx.set_d(eff_scene, eff_event, field, v)
		changed.append("字段%d=%d" % [field, v])
	if changed.is_empty():
		return _eff(3, "event_change", true, "事件 #%d 无字段变更（全部为 -2）" % eff_event)
	return _eff(3, "event_change", true, "事件 #%d：%s" % [eff_event, "、".join(changed)])

## src: 31582 当前使用物品是否为 thingid
func _op4(args: Array, ctx: EventContext) -> Dictionary:
	var thingid := _a(args, 0)
	var hit := ctx.current_thing == thingid
	return _eff(4, "flag", true, "当前使用物品是否为 %s：%s" % [
		ctx.thing_name(thingid), "是" if hit else "否"
	], "", hit)

## src: 31588 是非框（同意这段）
func _op5(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(5, "ask", false, "弹出是否同意的是非框，返回 1/0",
		"返回值来自 UI 交互，指令层只发出询问，不代答")

## src: 31591 进入战斗
func _op6(args: Array, _ctx: EventContext) -> Dictionary:
	var warid := _a(args, 0)
	var flag := _a(args, 3)
	return _eff(6, "battle", false, "进入战斗 warid=%d flag=%d，返回胜负" % [warid, flag],
		"WarMain 战斗引擎不在指令层")

## src: 31616 测试桩
func _op7(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(7, "stub", true, "原版即测试桩：弹提示后等待按键")

## src: 31619 设置大地图音乐
func _op8(args: Array, ctx: EventContext) -> Dictionary:
	var musicid := _a(args, 0)
	ctx.mmap_music = musicid
	return _eff(8, "state", true, "大地图待播音乐 = %d" % musicid)

## src: 31622 是非框（加钱）
func _op9(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(9, "ask", false, "弹出是否加钱的是非框，返回 1/0",
		"返回值来自 UI 交互，指令层只发出询问，不代答")

## src: 31625 角色入队 + 携带物品转入背包
func _op10(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	if not ctx.persons.has(personid):
		return _eff(10, "team_change", false, "人物 #%d 数据未载入" % personid,
			"人物表（JY.Person）未接入存档，无法判定入队后的属性与携带物品")
	var added := false
	if personid != int(ctx.base.get("畅想", -1)):
		for i in range(2, EventContext.TEAM_NUM + 1):
			if ctx.party_at(i) < 0:
				ctx.set_party_at(i, personid)
				added = true
				break
	var moved: Array[String] = []
	var moved_items: Array[Dictionary] = []
	for i in range(1, 5):
		var tid := ctx.attrib(personid, "携带物品%d" % i)
		var n := ctx.attrib(personid, "携带物品数量%d" % i)
		if n < 0:
			n = 0
		if tid >= 0 and n > 0:
			_op32([tid, n], ctx)
			ctx.set_attrib(personid, "携带物品%d" % i, -1)
			ctx.set_attrib(personid, "携带物品数量%d" % i, 0)
			moved.append("%s×%d" % [ctx.thing_name(tid), n])
			moved_items.append({"id": tid, "num": n})
	var tail := "" if moved.is_empty() else "，转入背包：" + "、".join(moved)
	var out: Dictionary
	if not added:
		out = _eff(10, "team_change", true, "人物 #%d 未入队（队伍无空位或为主角本人）%s" % [personid, tail])
	else:
		out = _eff(10, "team_change", true, "人物 #%d 加入队伍%s" % [personid, tail])
	out["added"] = added
	out["moved_items"] = moved_items
	return out

## src: 31846 是非框（通用）
func _op11(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(11, "ask", false, "弹出是否的是非框，返回 1/0",
		"返回值来自 UI 交互，指令层只发出询问，不代答")

## src: 31849 全队恢复
func _op12(_args: Array, ctx: EventContext) -> Dictionary:
	var n := 0
	for i in range(1, EventContext.TEAM_NUM + 1):
		var pid := ctx.party_at(i)
		if pid < 0:
			continue
		ctx.restore_party_member(pid)
		n += 1
	return _eff(12, "attrib_change", true, "%d 名队员已恢复生命、内力和体力，清除受伤与中毒" % n)

## src: 31872 转亮
func _op13(_args: Array, ctx: EventContext) -> Dictionary:
	ctx.darkness = 0
	return _eff(13, "fade", false, "置 Darkness=0 并请求淡入", "ShowSlow 淡入属于渲染层")

## src: 31891 转暗
func _op14(_args: Array, ctx: EventContext) -> Dictionary:
	ctx.darkness = 1
	return _eff(14, "fade", false, "置 Darkness=1 并请求淡出", "ShowSlow 淡出属于渲染层")

## src: 31910 主角死亡流程
func _op15(_args: Array, ctx: EventContext) -> Dictionary:
	ctx.status = GAME_DEAD
	return _eff(15, "player_dead", false, "主角进入死亡态，需读档或重新开始",
		"死亡菜单 / LoadRecord / Game_Over 流程属于存档与菜单层")

## src: 32051 是否在队伍
func _op16(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var found := ctx.in_team(personid)
	return _eff(16, "flag", true, "人物 #%d 是否在队伍：%s" % [personid, "是" if found else "否"], "", found)

## src: 32084 写场景格层
func _op17(args: Array, ctx: EventContext) -> Dictionary:
	var sceneid := _a(args, 0, -2)
	var level := _a(args, 1)
	var x := _a(args, 2)
	var y := _a(args, 3)
	var v := _a(args, 4)
	ctx.set_s(sceneid, x, y, level, v)
	return _eff(17, "map_change", true, "场景格 (%d,%d) 层%d = %d" % [x, y, level, v])

## src: 32090 背包是否持有
func _op18(args: Array, ctx: EventContext) -> Dictionary:
	var thingid := _a(args, 0)
	var hit := ctx.has_item(thingid)
	return _eff(18, "flag", true, "背包是否持有 %s：%s" % [
		ctx.thing_name(thingid), "是" if hit else "否"
	], "", hit)

## src: 32114 主角瞬移
func _op19(args: Array, ctx: EventContext) -> Dictionary:
	var x := _a(args, 0)
	var y := _a(args, 1)
	ctx.base["人X1"] = x
	ctx.base["人Y1"] = y
	ctx.scene_x = 0
	ctx.scene_y = 0
	return _eff(19, "move", true, "主角瞬移到场景内 (%d,%d)" % [x, y])

## src: 32120 队伍是否已满
func _op20(_args: Array, ctx: EventContext) -> Dictionary:
	var full := ctx.party_at(EventContext.TEAM_NUM) >= 0
	return _eff(20, "flag", true, "队伍是否已满：%s" % ("是" if full else "否"), "", full)

## src: 32129 角色离队（左移补位）
func _op21(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	# src: 32130 人物不存在时原版直接返回，不创建空记录
	if not ctx.persons.has(personid):
		return _eff(21, "team_change", true, "人物 #%d 不存在，无需离队" % personid)
	var idx := 0
	for i in range(1, EventContext.TEAM_NUM + 1):
		if ctx.party_at(i) == personid:
			idx = i
	if idx == 0:
		return _eff(21, "team_change", true, "人物 #%d 不在队伍，无需移除" % personid)
	for i in range(idx + 1, EventContext.TEAM_NUM + 1):
		ctx.set_party_at(i - 1, ctx.party_at(i))
	ctx.set_party_at(EventContext.TEAM_NUM, -1)
	# src: 32146-32166 离队时释放已装备的武器/副手/防具/辅助装备/修炼物品，
	# 清空物品「使用人」与人物「物品修炼点数」。
	var released := 0
	for key in ["武器", "副手", "防具", "辅助装备", "修炼物品"]:
		var thing_id := ctx.attrib(personid, key)
		if thing_id >= 0:
			if ctx.things.has(thing_id) and ctx.things[thing_id] is Dictionary:
				ctx.things[thing_id]["使用人"] = -1
			ctx.set_attrib(personid, key, -1)
			released += 1
	ctx.set_attrib(personid, "物品修炼点数", 0)
	return _eff(21, "team_change", true,
		"人物 #%d 离队（第 %d 位后整体左移；释放装备 %d 件，修炼点数清零）" % [personid, idx, released],
		"LoadWalk 属地图层" if personid == int(ctx.base.get("畅想", -1)) else "")

## src: 32169 全队体力清零
func _op22(_args: Array, ctx: EventContext) -> Dictionary:
	var n := 0
	for i in range(1, EventContext.TEAM_NUM + 1):
		var pid := ctx.party_at(i)
		if pid >= 0:
			ctx.set_attrib(pid, "内力", 0)
			n += 1
	return _eff(22, "attrib_change", true, "%d 名队员内力清零" % n)

## src: 32176 设置用毒能力并按原版上限夹取
func _op23(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var value := _a(args, 1)
	ctx.set_attrib(personid, "用毒能力", value)
	ctx.add_person_attrib(personid, "用毒能力", 0)
	return _eff(23, "attrib_change", true, "人物 #%d 用毒能力 = %d" % [personid, ctx.attrib(personid, "用毒能力")])

## src: 32180 测试桩
func _op24(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(24, "stub", true, "原版即测试桩")

## src: 32183 场景内逐格移动视口
func _op25(args: Array, ctx: EventContext) -> Dictionary:
	var x1 := _a(args, 0)
	var y1 := _a(args, 1)
	var x2 := _a(args, 2)
	var y2 := _a(args, 3)
	var steps := 0
	var ys := signi(y2 - y1)
	var y := y1 + ys
	while ys != 0 and (ys > 0 and y <= y2 or ys < 0 and y >= y2):
		ctx.scene_y += ys
		steps += 1
		y += ys
	var xs := signi(x2 - x1)
	var x := x1 + xs
	while xs != 0 and (xs > 0 and x <= x2 or xs < 0 and x >= x2):
		ctx.scene_x += xs
		steps += 1
		x += xs
	return _eff(25, "move_camera", false, "视口逐格移动 %d 步（先纵后横）" % steps,
		"每格需 DrawSMap 重绘与帧限速，属于地图渲染层")

## src: 32223 事件槽 2/3/4 字段自增
func _op26(args: Array, ctx: EventContext) -> Dictionary:
	var sceneid := _a(args, 0, -2)
	var id := _a(args, 1, -2)
	var d1 := _a(args, 2)
	var d2 := _a(args, 3)
	var d3 := _a(args, 4)
	var eff_scene := ctx.cur_scene if sceneid == -2 else sceneid
	var eff_event := ctx.cur_event if id == -2 else id
	for pair in [[2, d1], [3, d2], [4, d3]]:
		var field := int(pair[0])
		var delta := int(pair[1])
		ctx.set_d(eff_scene, eff_event, field, ctx.get_d(eff_scene, eff_event, field) + delta)
	return _eff(26, "event_change", true, "事件 #%d 字段 2/3/4 偏移 %+d/%+d/%+d" % [eff_event, d1, d2, d3])

## src: 32234 事件槽帧动画
func _op27(args: Array, ctx: EventContext) -> Dictionary:
	var id := _a(args, 0, -1)
	var startpic := _a(args, 1)
	var endpic := _a(args, 2)
	var frames := 0
	var i := startpic
	while i <= endpic:
		frames += 1
		i += 2
	var target := "主角" if id == -1 else "事件 #%d" % id
	return _eff(27, "animate", false, "%s 帧动画 %d..%d 共 %d 帧（结束后还原）" % [target, startpic, endpic, frames],
		"逐帧改图需要渲染循环")

## src: 32267 品德区间判定
func _op28(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var vmin := _a(args, 1)
	var vmax := _a(args, 2)
	var v := ctx.attrib(personid, "品德")
	var in_range := v >= vmin and v <= vmax
	return _eff(28, "flag", true, "人物 #%d 品德 %d 是否在 [%d, %d]：%s" % [
		personid, v, vmin, vmax, "是" if in_range else "否"
	], "", in_range)

## src: 32277 攻击力区间判定
func _op29(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var vmin := _a(args, 1)
	var vmax := _a(args, 2)
	var target := ctx.map_person(personid)
	var v := ctx.attrib(target, "攻击力")
	var in_range := v >= vmin and v <= vmax
	return _eff(29, "flag", true, "人物 #%d 攻击力 %d 是否在 [%d, %d]：%s" % [
		personid, v, vmin, vmax, "是" if in_range else "否"
	], "", in_range)

## src: 32289 主角逐格行走
func _op30(args: Array, _ctx: EventContext) -> Dictionary:
	var x1 := _a(args, 0)
	var y1 := _a(args, 1)
	var x2 := _a(args, 2)
	var y2 := _a(args, 3)
	var steps := absi(x2 - x1) + absi(y2 - y1)
	return _eff(30, "walk", false, "主角自 (%d,%d) 走到 (%d,%d)，共 %d 步" % [x1, y1, x2, y2, steps],
		"每步需 instruct_30_sub1 的通行判定与重绘，属于地图层")

## src: 32480 金钱是否足够
func _op31(args: Array, ctx: EventContext) -> Dictionary:
	var num := _a(args, 0)
	var enough := ctx.gold >= num
	return _eff(31, "flag", true, "金钱 %d 是否 >= %d：%s" % [
		ctx.gold, num, "是" if enough else "否"
	], "", enough)

## src: 32487 背包底层增删
func _op32(args: Array, ctx: EventContext) -> Dictionary:
	var thingid := _a(args, 0)
	var num := _a(args, 1)
	var slot := ctx.bag_slot_of(thingid)
	var book := 0
	if slot > 0:
		ctx.set_bag_at(slot, thingid, ctx.bag_count_at(slot) + num)
	else:
		for i in range(1, EventContext.MY_THING_NUM + 1):
			if ctx.bag_id_at(i) == -1:
				ctx.set_bag_at(i, thingid, num)
				slot = i
				book = 1
				break
	if slot < 0:
		return _eff(32, "item_change", false, "背包无空位，%s 未记入" % ctx.thing_name(thingid),
			"背包容量上限按 CC.MyThingNum = %d" % EventContext.MY_THING_NUM)
	if thingid == MONEY_ID:
		ctx.gold = ctx.bag_count_at(slot)
	if ctx.bag_count_at(slot) <= 0:
		for i in range(slot + 1, EventContext.MY_THING_NUM + 1):
			ctx.set_bag_at(i - 1, ctx.bag_id_at(i), ctx.bag_count_at(i))
		ctx.set_bag_at(EventContext.MY_THING_NUM, -1, 0)
	var notes: Array[String] = []
	if book == 1 and num > 0:
		# Round 70：首次入手秘籍/天书（CC.BookStart=144, CC.BookNum=14 → 144..157；另有 205）
		# src: 32508-32588：天书数量<15 时 参悟点 +5（147/148/151/153/155 再 +3）、声望 +15、天书数量 +1
		var is_book: bool = (thingid >= 144 and thingid < 158) or thingid == 205
		if is_book:
			var books_before := int(ctx.base.get("天书数量", 0))
			if books_before < 15:
				var cp_add := 5
				if thingid in [147, 148, 151, 153, 155]:
					cp_add += 3
				var p0 := ctx.person(0)
				p0["参悟点"] = int(p0.get("参悟点", 0)) + cp_add
				p0["声望"] = int(p0.get("声望", 0)) + 15
				var bn := clampi(books_before + 1, 0, 15)
				ctx.base["天书数量"] = bn
				notes.append("秘籍/天书首次入手：参悟点 +%d、声望 +15、天书数量 %d→%d" % [cp_add, books_before, bn])
				# src: 32520-32535 / 32545-32560 / 32571-32586：模式 > 1 时按天书数量
				# 回补存档道具 326（rmg 计数 -1）并调整 Rogue.Count。
				var mode := int(ctx.base.get("模式", 0))
				if mode > 1:
					if bn in [2, 4, 6, 8, 10, 12, 14, 15]:
						ctx.set_s(88, 7, 27, 2, ctx.get_s(88, 7, 27, 2) - 1)
						_op32([326, 1], ctx)
						notes.append("模式 %d 天书数量 %d：存档道具 326 +1、rmg 计数 -1" % [mode, bn])
					if int(ctx.base.get("一梦", 0)) == 1:
						if bn == 15:
							ctx.base["RogueCount"] = 3
							notes.append("一梦天书 15：Rogue.Count = 3")
						elif bn == 10:
							ctx.base["RogueCount"] = 2
							notes.append("一梦天书 10：Rogue.Count = 2")
					elif bn == 14:
						ctx.base["RogueCount"] = 2
						notes.append("天书 14：Rogue.Count = 2")
			else:
				notes.append("秘籍/天书首次入手：天书数量已满 15，不再加成")
	if num == -1:
		notes.append("若该物品本质为装备，原版会触发 NoEquipinteam 卸下；物品本质表未接入")
	return _eff(32, "item_change", true, "背包 %s 数量 %+d（格 %d）" % [
		ctx.thing_name(thingid), num, slot
	], "" if notes.is_empty() else "；".join(notes))

## src: 32774 学会武功
func _op33(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var wugongid := _a(args, 1)
	var flag := _a(args, 2)
	var target := ctx.map_person(personid)
	for i in range(1, EventContext.KF_NUM + 1):
		if ctx.attrib(target, "武功%d" % i) == 0:
			ctx.set_attrib(target, "武功%d" % i, wugongid)
			ctx.set_attrib(target, "武功等级%d" % i, 0)
			if flag == 0:
				return _eff(33, "attrib_change", true, "人物 #%d 学会武功 #%d（格 %d）" % [personid, wugongid, i])
			return _eff(33, "attrib_change", true, "人物 #%d 写入武功 #%d（格 %d）" % [personid, wugongid, i])
	ctx.set_attrib(target, "武功12", wugongid)
	ctx.set_attrib(target, "武功等级12", 0)
	return _eff(33, "attrib_change", true, "人物 #%d 武功格已满，覆盖第 12 格为 #%d" % [personid, wugongid])

## src: 32806 资质增减
func _op34(args: Array, ctx: EventContext) -> Dictionary:
	var id := _a(args, 0)
	var value := _a(args, 1)
	var target := ctx.map_person(id)
	var delta := ctx.add_person_attrib(target, "资质", value)
	ctx.reset_neili(id)
	return _eff(34, "attrib_change", true, "人物 #%d 资质 %+d" % [id, delta])

## src: 32813 按格覆盖武功
func _op35(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var id := _a(args, 1)
	var wugongid := _a(args, 2)
	var wugonglevel := _a(args, 3)
	var target := ctx.map_person(personid)
	var slot := id + 1
	var key := "武功%d" % slot
	var old := ctx.attrib(target, key)
	if old > 0:
		if old == ctx.attrib(target, "优先使用"):
			ctx.set_attrib(target, "优先使用", 0)
		elif old == ctx.attrib(target, "主运内功"):
			ctx.set_attrib(target, "主运内功", 0)
		elif old == ctx.attrib(target, "主运轻功"):
			ctx.set_attrib(target, "主运轻功", 0)
	ctx.set_attrib(target, key, wugongid)
	ctx.set_attrib(target, "武功等级%d" % slot, wugonglevel)
	ctx.reset_neili(personid)
	return _eff(35, "attrib_change", true, "人物 #%d 第 %d 格（原 #%d）改为武功 #%d 等级 %d" % [
		personid, slot, old, wugongid, wugonglevel
	])

## src: 32829 性别判定
func _op36(args: Array, ctx: EventContext) -> Dictionary:
	var sex := _a(args, 0)
	var v := ctx.attrib(0, "性别")
	var same := v == sex
	return _eff(36, "flag", true, "主角性别 %d 是否等于 %d：%s" % [v, sex, "是" if same else "否"], "", same)

## src: 32835 品德增减
func _op37(args: Array, ctx: EventContext) -> Dictionary:
	var v := _a(args, 0)
	ctx.add_person_attrib(0, "品德", v)
	return _eff(37, "attrib_change", true, "主角品德 %+d（现为 %d）" % [v, ctx.attrib(0, "品德")],
		"滚动提示「道德指数变化」需要渲染")

## src: 32893 全场景批量换图
func _op38(args: Array, ctx: EventContext) -> Dictionary:
	var sceneid := _a(args, 0, -2)
	var level := _a(args, 1)
	var oldpic := _a(args, 2)
	var newpic := _a(args, 3)
	var eff_scene := ctx.cur_scene if sceneid == -2 else sceneid
	var hit := 0
	for x in range(0, EventContext.S_WIDTH):
		for y in range(1, EventContext.S_HEIGHT):
			if ctx.get_s(eff_scene, x, y, level) == oldpic:
				ctx.set_s(eff_scene, x, y, level, newpic)
				hit += 1
	return _eff(38, "map_change", true, "场景 #%d 层%d：%d 格由 %d 改为 %d" % [
		eff_scene, level, hit, oldpic, newpic
	])

## src: 32905 清场景进入条件
func _op39(args: Array, ctx: EventContext) -> Dictionary:
	var sceneid := _a(args, 0)
	ctx.set_scene_enter_cond(sceneid, 0)
	return _eff(39, "state", true, "场景 #%d 进入条件 = 0" % sceneid)

## src: 32908 设置主角朝向
func _op40(args: Array, ctx: EventContext) -> Dictionary:
	var raw: Variant = args[0] if not args.is_empty() else 0
	var v := 0
	var label := "上"
	if raw is String:
		match String(raw):
			"a", "左":
				v = 2
				label = "左"
			"d", "右":
				v = 1
				label = "右"
			"s", "下":
				v = 3
				label = "下"
			_:
				v = 0
				label = "上"
	else:
		v = int(raw)
		label = ["上", "右", "左", "下"][v] if v >= 0 and v <= 3 else "未知"
	var changed := int(ctx.base.get("人方向", 0)) != v
	ctx.base["人方向"] = v
	if changed:
		return _eff(40, "state", true, "主角转向 %s（%d），需清跟随队列并重取站立图" % [label, v],
			"ClearFollow 与 GetMyPic 属于地图 / 贴图层")
	return _eff(40, "state", true, "主角朝向不变（%s）" % label)

## src: 32949 人物携带物品增减
func _op41(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var thingid := _a(args, 1)
	var num := _a(args, 2)
	var hit := 0
	for i in range(1, 5):
		if ctx.attrib(personid, "携带物品%d" % i) == thingid:
			ctx.set_attrib(personid, "携带物品数量%d" % i,
				ctx.attrib(personid, "携带物品数量%d" % i) + num)
			hit = i
			break
	if hit > 0:
		if ctx.attrib(personid, "携带物品数量%d" % hit) <= 0:
			ctx.set_attrib(personid, "携带物品%d" % hit, -1)
		return _eff(41, "item_change", true, "人物 #%d 携带 %s %+d" % [personid, ctx.thing_name(thingid), num])
	for i in range(1, 5):
		if ctx.attrib(personid, "携带物品%d" % i) == -1:
			ctx.set_attrib(personid, "携带物品%d" % i, thingid)
			ctx.set_attrib(personid, "携带物品数量%d" % i, num)
			return _eff(41, "item_change", true, "人物 #%d 新携 %s ×%d（第 %d 格）" % [
				personid, ctx.thing_name(thingid), num, i
			])
	return _eff(41, "item_change", true, "人物 #%d 携带栏已满，未记入" % personid)

## src: 32973 队伍是否有女性
func _op42(_args: Array, ctx: EventContext) -> Dictionary:
	var found := false
	for i in range(1, EventContext.TEAM_NUM + 1):
		var pid := ctx.party_at(i)
		if pid >= 0 and ctx.attrib(pid, "性别") == 1:
			found = true
	return _eff(42, "flag", true, "队伍中是否有女性：%s" % ("是" if found else "否"), "", found)

## src: 32984 等价于 instruct_18
func _op43(args: Array, ctx: EventContext) -> Dictionary:
	var thingid := _a(args, 0)
	var hit := ctx.has_item(thingid)
	return _eff(43, "flag", true, "背包是否持有 %s：%s" % [
		ctx.thing_name(thingid), "是" if hit else "否"
	], "", hit)

## src: 32987 双对象同步帧动画
func _op44(args: Array, _ctx: EventContext) -> Dictionary:
	var id1 := _a(args, 0, -1)
	var s1 := _a(args, 1)
	var e1 := _a(args, 2)
	var id2 := _a(args, 3, -1)
	var s2 := _a(args, 4)
	var frames := 0
	var i := s1
	while i <= e1:
		frames += 1
		i += 2
	return _eff(44, "animate", false,
		"双对象动画：%s 帧 %d..%d 与 %s 帧 %d..（共 %d 帧，结束后还原）" % [
			"主角" if id1 == -1 else "事件 #%d" % id1, s1, e1,
			"主角" if id2 == -1 else "事件 #%d" % id2, s2, frames
		],
		"逐帧改图需要渲染循环")

## src: 33026 轻功增减
func _op45(args: Array, ctx: EventContext) -> Dictionary:
	var id := _a(args, 0)
	var value := _a(args, 1)
	var target := ctx.map_person(id)
	var delta := ctx.add_person_attrib(target, "轻功", value)
	return _eff(45, "attrib_change", true, "人物 #%d 轻功 %+d" % [id, delta])

## src: 33031 内力最大值增减
func _op46(args: Array, ctx: EventContext) -> Dictionary:
	var id := _a(args, 0)
	var value := _a(args, 1)
	var target := ctx.map_person(id)
	var delta := ctx.add_person_attrib(target, "内力最大值", value)
	ctx.add_person_attrib(target, "内力", 0)
	return _eff(46, "attrib_change", true, "人物 #%d 内力最大值 %+d" % [id, delta])

## src: 33037 攻击力增减
func _op47(args: Array, ctx: EventContext) -> Dictionary:
	var id := _a(args, 0)
	var value := _a(args, 1)
	var target := ctx.map_person(id)
	var delta := ctx.add_person_attrib(target, "攻击力", value)
	return _eff(47, "attrib_change", true, "人物 #%d 攻击力 %+d" % [id, delta])

## src: 33053 生命上限与当前生命增减
func _op48(args: Array, ctx: EventContext) -> Dictionary:
	var id := _a(args, 0)
	var value := _a(args, 1)
	var target := ctx.map_person(id)
	var max_delta := ctx.add_person_attrib(target, "生命最大值", value)
	var life_delta := ctx.add_person_attrib(target, "生命", value)
	return _eff(48, "attrib_change", true, "人物 #%d 生命最大值 %+d、生命 %+d" % [id, max_delta, life_delta])

## src: 33059 设置内力性质（含易北 / 强混沌前置限制）
func _op49(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var value := _a(args, 1)
	var target := ctx.map_person(personid)
	# src: 33062-33105 仅 108+85 组合直接拒绝；是否持有 108 不影响其余 88 分支
	if _has_kf(ctx, personid, 108) and _has_kf(ctx, personid, 85):
		return _eff(49, "attrib_change", true, "按原版规则拒绝转换内属：易北组合（108 + 85）")
	if _has_kf(ctx, personid, 88):
		var gated := _has_kf(ctx, personid, 101) or ctx.attrib(personid, "修炼物品") == 79
		if gated:
			if ctx.attrib(personid, "天赋内功") == 101:
				ctx.set_attrib(target, "内力性质", value)
				return _eff(49, "attrib_change", true, "人物 #%d 内力性质 = %d（天赋内功豁免）" % [personid, value])
			if ctx.attrib(personid, "资质") < 21:
				return _eff(49, "attrib_change", true, "按原版规则拒绝转换内属：20 资以下强混沌状态")
	ctx.set_attrib(target, "内力性质", value)
	return _eff(49, "attrib_change", true, "人物 #%d 内力性质 = %d" % [personid, value])

## src: 33144 是否同时持有 5 件物品
func _op50(args: Array, ctx: EventContext) -> Dictionary:
	var ids: Array[int] = []
	for i in range(0, 5):
		ids.append(_a(args, i))
	var n := 0
	for tid in ids:
		if ctx.has_item(tid):
			n += 1
	return _eff(50, "flag", true, "5 件物品齐备情况 %d/5：%s" % [n, "是" if n == 5 else "否"], "", n == 5)

## src: 33166 随机寒暄
func _op51(_args: Array, _ctx: EventContext) -> Dictionary:
	# src: 22344-22347 Rnd(i) = math.random(i) - 1 → 2547 + Rnd(18) = 2547..2564。
	var talkid := 2547 + randi_range(0, 17)
	return _eff(51, "text", false, "随机寒暄对白 talkid=%d 头像=114" % talkid,
		"对白正文缺 CC.TDX / CC.TRP；Rnd(n) 取 0..n-1（src: 22344）")

## src: 33169 提示品德
func _op52(_args: Array, ctx: EventContext) -> Dictionary:
	return _eff(52, "text", true, "提示当前品德 = %d" % ctx.attrib(0, "品德"),
		"原版顺带触发一次云存档上传，本版本不复刻")

## src: 33176 提示声望
func _op53(_args: Array, ctx: EventContext) -> Dictionary:
	return _eff(53, "text", true, "提示当前声望 = %d" % ctx.attrib(0, "声望"))

## src: 33179 重置全部场景进入条件
func _op54(_args: Array, ctx: EventContext) -> Dictionary:
	for i in range(0, SCENE_NUM):
		ctx.set_scene_enter_cond(i, 0)
	ctx.set_scene_enter_cond(2, 2)
	ctx.set_scene_enter_cond(38, 2)
	ctx.set_scene_enter_cond(75, 1)
	ctx.set_scene_enter_cond(80, 1)
	return _eff(54, "state", true, "全部场景进入条件清零，2/38 = 2，75/80 = 1")

## src: 33188 事件槽 event1 号比对
func _op55(args: Array, ctx: EventContext) -> Dictionary:
	var id := _a(args, 0)
	var num := _a(args, 1)
	var v := ctx.get_d(ctx.cur_scene, id, 2)
	var same := v == num
	return _eff(55, "flag", true, "事件 #%d 的 event1 = %d 是否等于 %d：%s" % [
		id, v, num, "是" if same else "否"
	], "", same)

## src: 33194 原版空实现
func _op56(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(56, "stub", true, "原版即为空函数，无行为")

## src: 33246 主角出招动画
func _op57(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(57, "animate", false, "主角出招动画，同时推进 2/3/4 号事件槽帧",
		"需要 LoadFight / 贴图与渲染循环")

## src: 33300 武林大会赛制
func _op58(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(58, "battle_series", false, "武林大会：5 组 × 每组 3 场随机不重复战斗，warid 起 102",
		"需连续战斗引擎与对白文本")

## src: 33368 队伍收缩
func _op59(_args: Array, ctx: EventContext) -> Dictionary:
	var cx := int(ctx.base.get("畅想", -1))
	var keep := 1 + int(CC_COUPLEID.get(cx, []).size())
	if cx == 607 and ctx.attrib(0, "个人觉醒") == 1:
		keep = 2
	var removed: Array[int] = []
	# Lua 的 team 是首个离队槽号（含），场景 104 的 92 号随 instruct_21 自动左移。
	for i in range(EventContext.TEAM_NUM, keep, -1):
		var pid := ctx.party_at(i)
		if ctx.cur_scene == 104 and pid == 92:
			continue
		if pid >= 0:
			removed.append(pid)
			_op21([pid], ctx)
	for slot in EXIT_SLOTS:
		_op3([70, slot, 0, 0, -1, -1, -1, -1, -1, -1, 0, -2, -2], ctx)
	var tail := "" if removed.is_empty() else "，离队：" + str(removed)
	return _eff(59, "team_change", true, "保留主角、绑定伙伴及指定剧情人物%s" % tail)

## src: 33393 事件槽图帧比对
func _op60(args: Array, ctx: EventContext) -> Dictionary:
	var sceneid := _a(args, 0, -2)
	var id := _a(args, 1, -2)
	var num := _a(args, 2)
	var eff_scene := ctx.cur_scene if sceneid == -2 else sceneid
	var eff_event := ctx.cur_event if id == -2 else id
	var v := ctx.get_d(eff_scene, eff_event, 5)
	var same := v == num
	return _eff(60, "flag", true, "事件 #%d 当前帧 %d 是否等于 %d：%s" % [
		eff_event, v, num, "是" if same else "否"
	], "", same)

## src: 33405 11..24 号事件槽帧是否全为 4664
func _op61(_args: Array, ctx: EventContext) -> Dictionary:
	var all_match := true
	for i in range(11, 25):
		if ctx.get_d(ctx.cur_scene, i, 5) != 4664:
			all_match = false
			break
	return _eff(61, "flag", true, "11..24 号事件槽帧是否全为 4664：%s" % ("是" if all_match else "否"), "", all_match)

## src: 33413 通关结算
func _op62(_args: Array, ctx: EventContext) -> Dictionary:
	var books := int(ctx.base.get("天书数量", 0))
	if books == 15:
		return _eff(62, "ending", false, "通关：天书集满，放映 ED 并写周目记录",
			"ED 视频 / 周目菜单 / 云同步属引擎层；原版内嵌的异常判定与强制退出不复刻")
	return _eff(62, "ending", false, "通关条件未满足（天书数量 %d，需 15）" % books,
		"原版在条件不满足时走异常退出路径，该路径属保护逻辑，本版本不复刻；这里只记录状态")

## src: 33474 改写性别
func _op63(args: Array, ctx: EventContext) -> Dictionary:
	var personid := _a(args, 0)
	var sex := _a(args, 1)
	ctx.set_attrib(personid, "性别", sex)
	return _eff(63, "attrib_change", true, "人物 #%d 性别 = %d" % [personid, sex])

## src: 34141 打开商店
func _op64(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(64, "open_shop", false, "打开通用商店菜单", "商店界面不在指令层")

## src: 34144 轮换商店事件槽
func _op65(_args: Array, _ctx: EventContext) -> Dictionary:
	return _eff(65, "state", false, "按当前场景轮换商店事件槽",
		"依赖 CC.ShopScene 商店场景表，工程内无该表")

## src: 34166 播放 MIDI
func _op66(args: Array, _ctx: EventContext) -> Dictionary:
	var id := _a(args, 0)
	return _eff(66, "music", false, "播放 MIDI %d" % id, "音频播放由 AudioManager 负责")

## src: 34167 播放攻击音效
func _op67(args: Array, _ctx: EventContext) -> Dictionary:
	var id := _a(args, 0)
	return _eff(67, "sfx", false, "播放攻击音效 %d" % id, "音频播放由 AudioManager 负责")
