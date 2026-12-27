class_name EventBattleBridge
extends RefCounted
## 事件指令 → 真实战斗 的桥接层。
## 覆盖 WarMain / TryBattle / instruct_6（指令层 op 6）/ ReBattle（原版 dream_v2_zh.lua:31591-31615 的转调关系）。
##
## 设计要点：
## 1) 战斗是「叠加层」：挂到当前场景（通常是 Explore）下，不调用 Game.change_scene()，
##    这样事件执行协程（Explore → EventGameplay.run_slot → await EventRunner.run）保持存活。
##    战斗进行期间 Explore 的移动/输入已被 EventGameplay.is_busy() 拦截；本层额外隐藏 Explore.UILayer、
##    接管 Camera2D，结束后原样恢复。
## 2) 战斗场景 scripts/battle/battle_scene.gd 新增 configure(request) 与 battle_finished(result) 信号；
##    独立启动（battle.tscn 直接切场景）仍走旧的 replay 样例行为，不受事件影响。
## 3) 原版规则来源（只读明文 G:\Daily\zmjh\plain\dream_v2_zh.lua）：
##    - CC.WarData_S 表结构 58482-58498；war.data.plain 行号=warid（WarLoad 169405 起）。
##    - WarLoad 169405-169810：322/226/128 的 BattleField 映射、warid>2000 的谜之对手/坐标覆盖、
##      以及大量依赖 CC.WarArg1 / 声望 / 模式的条件特例（未移植，见 docs/notes-battle.md TODO_USER）。
##    - WarSelectTeam_Enhance 186008 起：自动参战（按队伍成员展开，坐标 我方Xk/Yk）或手动选人预选名单。
##    - WarSelectEnemy 115611 起：敌人N>0 按 敌方Xk/Yk 加入。
##    - War_isEnd：1 胜（敌方全灭）/ 2 败（我方全灭）/ 3 平（双方全灭，除非 ZDDH==237）。
##    - WarMain 返回 true（胜）或 false（败/平），事件里的表达式 `WarMain(w,0) == false` 依赖真实布尔。
##    - ReBattle 31611-31615：先 WarMain(warid, flag)；败则要求有生生造化丹（物品 96），
##      经是非框确认后扣 1 个、instruct_12 回满、再 WarMain(warid)（不传 flag），返回第二次胜负。

const WarTable := preload("res://scripts/battle/war_table.gd")
const SpecialRules := preload("res://scripts/battle/battle_special_rules.gd")
const RogueSystemScript := preload("res://scripts/data/rogue_system.gd")
const RogueSelectionPanelScript := preload("res://scripts/ui/rogue_selection_panel.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const BATTLE_SCENE := "res://scenes/battle.tscn"
const ITEM_REVIVE_PILL := 96          # 生生造化丹（ReBattle 失败后再战消耗，src: 31611-31615）
const TEAM_NUM := 15                  # CC.TeamNum
const MANUAL_SLOTS := 6               # 手动选人最多 6 人（WarSelectTeam_Enhance）
const MAX_PARTICIPANTS := 30          # 表内 1..30 槽
const WAR_MAP_MAX := 33               # maps/war/<0..33>.bin
const PLANE_LOGIC := "logic"
const PLANE_ENGINE := "engine"

## 事件层唯一入口：`return await EventBattleBridge.handle(self, fname, args)`。
## 返回事件解释器约定的字典 {ok, plane, value, detail, note}；value 为 bool（胜=true）。
static func handle(runner: Object, fname: String, args: Array) -> Dictionary:
	match fname:
		"WarMain", "TryBattle":
			return await _war_main(runner, fname, _int_at(args, 0, -1), _int_at(args, 1, 0))
		"instruct_6":
			# instruct_6(warid, tmp, tmp1, flag)：flag 即 WarMain 的 isexp 参数（src: 31591）
			return await _war_main(runner, fname, _int_at(args, 0, -1), _int_at(args, 3, 0))
		"ReBattle":
			return await _rebattle(runner, _int_at(args, 0, -1), _int_at(args, 1, 0))
	return _fail(fname, "EventBattleBridge 不认识战斗指令 %s" % fname)

## 供事件层在调用前判断是否属于战斗指令（event_runner 接线用）。
static func is_battle_fn(fname: String) -> bool:
	return fname in ["WarMain", "TryBattle", "instruct_6", "ReBattle"]

# ---------------- WarMain / TryBattle / instruct_6 ----------------

static func _war_main(runner: Object, fname: String, warid: int, isexp: int) -> Dictionary:
	var label := "%s(%d, %d)" % [fname, warid, isexp]
	var ctx := _ctx_of(runner)
	if ctx == null:
		return _fail(label, "事件上下文（runner._ctx）不可用，无法组装战斗")
	if not WarTable.has_war(warid) and warid <= 2000 and warid != 902:
		return _fail(label, "warid=%d 不在原版 WAR 表内（合法 0..%d、902 论剑，或 >2000 的谜之对手规则）" % [
			warid, WarTable.count() - 1])
	var built := _build_request(ctx, warid, isexp)
	# 156775、162293。请求已独立保存模式与战斗参数，失败、退出也不应污染下一战。
	if warid == 246:
		ctx.melee_mode = 0
		if int(ctx.cc_vars.get("WarArg1", 0)) == 99:
			ctx.cc_vars["WarArg1"] = 0
	if not bool(built.get("ok", false)):
		return _fail(label, String(built.get("reason", "无法组装战斗请求")))
	var request: Dictionary = built.get("request", {})
	var outcome := await _run_battle(runner, request)
	# src: dream_v2_zh.lua:162293：WarMain 结束后 CC.WarArg1 归零，避免污染下一场未显式设置它的战斗。
	ctx.cc_vars["WarArg1"] = 0
	if not bool(outcome.get("ok", false)):
		return _fail(label, String(outcome.get("reason", "战斗未能完成")))
	await _run_post_war_rogue(ctx, warid, outcome)
	_apply_post_war_autosave(ctx, warid, outcome)
	var win := bool(outcome.get("win", false))
	if FangyuanSystemScript.is_fangyuan(ctx.base):
		FangyuanSystemScript.on_battle_finished(ctx, win)
	var notes: String = String(built.get("note", ""))
	var detail := "%s → %s（%s）" % [
		label, "胜利" if win else ("平局" if int(outcome.get("outcome", 0)) == 3 else "失败"),
		String(outcome.get("reason", ""))]
	if notes != "":
		detail += "；" + notes
	return {"ok": true, "plane": PLANE_LOGIC, "value": win, "detail": detail, "note": notes}

# ---------------- ReBattle ----------------

static func _rebattle(runner: Object, warid: int, isexp: int) -> Dictionary:
	var label := "ReBattle(%d, %d)" % [warid, isexp]
	var ctx := _ctx_of(runner)
	if ctx == null:
		return _fail(label, "事件上下文（runner._ctx）不可用，无法组装战斗")
	if not WarTable.has_war(warid) and warid <= 2000 and warid != 902:
		return _fail(label, "warid=%d 不在原版 WAR 表内（0..%d、902 论剑，或 >2000）" % [
			warid, WarTable.count() - 1])
	# 首次挑战等价 WarMain(warid, isexp)；原版 ReBattle 先保存 CC.WarArg1（Lua 31598）。
	var warflag := int(ctx.cc_vars.get("WarArg1", 0))
	var first := await _war_main(runner, "ReBattle", warid, isexp)
	if not bool(first.get("ok", false)):
		return first
	if bool(first.get("value", false)):
		return {"ok": true, "plane": PLANE_LOGIC, "value": true,
			"detail": label + " 首战胜利", "note": String(first.get("note", ""))}
	# 首次失败：需要生生造化丹（物品 96）
	var slot := int(ctx.bag_slot_of(ITEM_REVIVE_PILL))
	var count := int(ctx.bag_count_at(slot)) if slot > 0 else 0
	if count <= 0:
		return {"ok": true, "plane": PLANE_LOGIC, "value": false,
			"detail": label + " 首战失败且无生生造化丹（物品 96），不再战",
			"note": String(first.get("note", ""))}
	var answer := await _ask_yes_no(runner, "是否消耗生生造化丹再次挑战？")
	if not bool(answer.get("ok", false)):
		return _fail(label, String(answer.get("reason", "是非框不可用")))
	if not bool(answer.get("yes", false)):
		return {"ok": true, "plane": PLANE_LOGIC, "value": false,
			"detail": label + " 首战失败，玩家放弃消耗生生造化丹",
			"note": String(first.get("note", ""))}
	# instruct_2(96,-1)：扣 1 个（数量归零时整格移除并前移，src: 32592-32597）；instruct_12()：全队回满。
	ctx.set_bag_at(slot, ITEM_REVIVE_PILL, count - 1)
	if count - 1 <= 0:
		for si in range(slot + 1, EventContext.MY_THING_NUM + 1):
			ctx.set_bag_at(si - 1, ctx.bag_id_at(si), ctx.bag_count_at(si))
		ctx.set_bag_at(EventContext.MY_THING_NUM, -1, 0)
	_restore_party(ctx)
	# src: 31606：再次挑战前恢复首次挑战保存的 WarArg1。
	ctx.cc_vars["WarArg1"] = warflag
	var built := _build_request(ctx, warid, 0)
	if not bool(built.get("ok", false)):
		return _fail(label, String(built.get("reason", "无法组装再战请求")))
	var outcome := await _run_battle(runner, built.get("request", {}))
	# src: 31607 → WarMain(warid)：再战结束后同样要清 CC.WarArg1 并按胜负更新 AutoSave 旗标。
	ctx.cc_vars["WarArg1"] = 0
	if not bool(outcome.get("ok", false)):
		return _fail(label, String(outcome.get("reason", "再战未能完成")))
	await _run_post_war_rogue(ctx, warid, outcome)
	_apply_post_war_autosave(ctx, warid, outcome)
	var win := bool(outcome.get("win", false))
	if FangyuanSystemScript.is_fangyuan(ctx.base):
		FangyuanSystemScript.on_battle_finished(ctx, win)
	var note := String(first.get("note", ""))
	return {"ok": true, "plane": PLANE_LOGIC, "value": win,
		"detail": "%s → 消耗生生造化丹（物品 96）再战 %s" % [label, "胜利" if win else "失败"],
		"note": note}

## 原版战后肉鸽抽卡流程（dream_v2_zh.lua:162845-162868）：
## 娱乐/娱单模式（非 226/238、非 BossRush 托管循环）胜利后触发 3/2/1 选卡，落盘词条、卡池与下一战天气。
static func _run_post_war_rogue(ctx: EventContext, warid: int, outcome: Dictionary) -> Dictionary:
	if ctx == null or warid == 226 or warid == 238:
		return {}
	if not (bool(outcome.get("win", false)) or int(outcome.get("outcome", 0)) == 1):
		return {}
	if not RogueSystemScript.is_rogue_mode(ctx.base):
		return {}
	if int(ctx.base.get("BossRush", 0)) != 0:
		return {}
	RogueSystemScript.ensure_initialized(ctx)
	var choices: Array[int] = RogueSystemScript.draw_choices(ctx.base)
	if choices.is_empty():
		return {}
	var picked: int = await RogueSelectionPanelScript.choose_card(choices, ctx.base)
	if picked <= 0:
		return {}
	return RogueSystemScript.apply_pick(ctx, picked)

## 原版 WarMain 结算后的 JY.AutoSave 规则（src: dream_v2_zh.lua:162294-162332 / 162763-162766）：
## 论剑 238 与平局不改；败北（outcome==2）显式清 0；胜利（win 且非 226/238）置 1。
static func _apply_post_war_autosave(ctx: EventContext, warid: int, outcome: Dictionary) -> void:
	if warid == 238:
		return
	var result_code := int(outcome.get("outcome", 0))
	if bool(outcome.get("win", false)) or result_code == 1:
		if warid != 226:
			ctx.auto_save_flag = 1
	elif result_code == 2:
		ctx.auto_save_flag = 0

## 是非框：复用事件层交互 UI（EventGameplay / FakeUI 的 ui_choice）。返回 0=确定/是，1=取消/否。
static func _ask_yes_no(runner: Object, text: String) -> Dictionary:
	var ui: Variant = runner.get("ui") if runner != null else null
	if ui == null or not (ui is Object) or not (ui as Object).has_method("ui_choice"):
		return {"ok": false, "reason": "生生造化丹重战需要是非框（runner.ui.ui_choice），当前无交互 UI 宿主"}
	var picked: Variant = await (ui as Object).call("ui_choice", {
		"mode": "menu", "body": text, "items": ["确定/是", "取消/否"],
		"default_index": 0, "allow_cancel": false,
	})
	return {"ok": true, "yes": int(picked) == 0}

## instruct_12：对队伍成员 受伤程度/中毒程度=0，体力=100，生命=生命最大值，内力=内力最大值。
## 事件层队伍槽位未写入时按当前战斗实际出战的队伍（与 _select_allies 同口径的回退）恢复。
static func _restore_party(ctx: EventContext) -> void:
	var party: Array = _party_ids(ctx)
	if party.is_empty():
		party = [0]
	for pid in party:
		ctx.restore_party_member(int(pid))

# ---------------- 战斗请求组装 ----------------

static func _build_request(ctx: EventContext, warid: int, isexp: int) -> Dictionary:
	var notes: Array = []
	var war := _war_load(warid, ctx, notes)
	if war.is_empty():
		return {"ok": false, "reason": "无法读取 warid=%d 的 WAR 数据" % warid}
	# 原版 WarSelectEnemy 开头会调用 PNLBD[WAR.ZDDH]()（战前人物数值调整）；须在组装我方/敌方前执行
	_apply_pnlbd(warid, ctx, notes)
	var allies := _select_allies(ctx, war, notes)
	if allies.is_empty():
		return {"ok": false, "reason": "warid=%d 无法确定我方参战者（无自动/手动参战且主角数据缺失）" % warid}
	var enemies := _select_enemies(ctx, war, notes)
	if enemies.is_empty():
		return {"ok": false, "reason": "warid=%d 的 WAR 表敌人1..30 全部 <=0，原版 WarSelectEnemy 不会加入任何敌人" % warid}
	if RogueSystemScript.is_rogue_mode(ctx.base):
		RogueSystemScript.ensure_initialized(ctx)
	var sub_id_str := String(war.get("submap_id", ""))
	var bf_id := int(sub_id_str) if sub_id_str.is_valid_int() else int(ctx.cur_scene)
	var weather_id: int = RogueSystemScript.active_weather(ctx.base, 5, bf_id)
	var notes_text := "；".join(PackedStringArray(notes))
	var request := {
		"source": "event_battle_bridge",
		"warid": warid,
		"war_arg1": int(ctx.cc_vars.get("WarArg1", 0)),
		"melee_mode": int(war.get("melee_mode", 0)),
		"title": String(war.get("name", "")),
		"difficulty": _resolve_difficulty(ctx),
		"weather": weather_id,
		"map_id": clampi(int(war.get("map", 0)), 0, WAR_MAP_MAX),
		"submap_id": String(war.get("submap_id", "")),
		"s_overrides": _collect_s_overrides(ctx, String(war.get("submap_id", ""))),
		"scene_id": int(ctx.cur_scene),
		"isexp": isexp,
		"exp": int(war.get("exp", 0)),
		"music": int(war.get("music", -1)),
		"allies": allies,
		"enemies": enemies,
		"prep": _build_prep_data(ctx, war, allies),
		"inventory": _collect_inventory(ctx),
		"notes": notes_text,
	}
	return {"ok": true, "request": request, "note": notes_text}

static func _resolve_difficulty(ctx: EventContext) -> int:
	var d: int = int(ctx.base.get("难度", 0)) if (ctx != null and ctx.base is Dictionary) else 0
	if d <= 0:
		var tree := Engine.get_main_loop() as SceneTree
		var game: Node = tree.root.get_node_or_null("Game") if tree != null and tree.root != null else null
		if game != null:
			var derived: Variant = game.get("new_game_derived")
			if derived is Dictionary:
				d = int((derived as Dictionary).get("difficulty_no", 0))
	if d <= 0:
		d = 1
	return clampi(d, 1, 7)

static func _collect_s_overrides(ctx: EventContext, submap_id: String) -> Dictionary:
	if ctx == null or not submap_id.is_valid_int():
		return {}
	var raw: Variant = ctx._grids.get(int(submap_id), null)
	if not (raw is Dictionary):
		return {}
	var out: Dictionary = {}
	var src: Dictionary = raw as Dictionary
	for k in src.keys():
		out[String(k)] = int(src[k])
	return out

static func _repeat(value: int, count: int) -> Array:
	var arr: Array = []
	for i in count:
		arr.append(value)
	return arr

## 全 0 合成 WAR 行（原版 warid 超出表范围时 LoadFile 得到全 0 内存，随后按特例覆盖）。
static func _zero_war(warid: int) -> Dictionary:
	return {
		"id": warid, "code": 0, "name": "", "map": 0, "exp": 0, "music": -1,
		"manual": _repeat(-1, MAX_PARTICIPANTS), "auto": _repeat(-1, MAX_PARTICIPANTS),
		"ally_x": _repeat(-1, MAX_PARTICIPANTS), "ally_y": _repeat(-1, MAX_PARTICIPANTS),
		"enemies": _repeat(-1, MAX_PARTICIPANTS), "enemy_x": _repeat(-1, MAX_PARTICIPANTS),
		"enemy_y": _repeat(-1, MAX_PARTICIPANTS), "_synth": true,
	}

## WarLoad（dream_v2_zh.lua:169405 起）+ WarSelectTeam_Enhance 单机规则：
## 表行 / warid>2000 谜之对手 / warid 902 论剑合成 / 20 场单机剧情战条件覆盖 / 单通模式覆盖。
static func _war_load(warid: int, ctx: EventContext, notes: Array) -> Dictionary:
	var war: Dictionary = {}
	var teammate := 0
	if WarTable.has_war(warid):
		war = WarTable.get_war(warid)
	elif warid > 2000:
		war = _zero_war(warid)
		teammate = int(ctx.cc_vars.get("Teammate", 0))
	elif warid == 902:
		# 原版越界读取得全 0 行；`500 < WAR.ZDDH` 清理把 2..30 槽置 -1；map/exp/music 保持 0。
		war = _zero_war(warid)
		war["music"] = 0
		for i in range(1, MAX_PARTICIPANTS):
			for key in ["auto", "ally_x", "ally_y", "enemies", "enemy_x", "enemy_y"]:
				(war[key] as Array)[i] = -1
	else:
		return {}
	# —— BattleField 映射（322→115 / 226→70 / 128→80）——
	if warid == 322:
		war["submap_id"] = "115"
	elif warid == 226:
		war["submap_id"] = "70"
	elif warid == 128:
		war["submap_id"] = "80"

	# —— 战斗名覆盖（WarLoad 的 CC.WarArg1 分支）——
	var wararg := int(ctx.cc_vars.get("WarArg1", 0))
	# 87091–87119、156854、170025–170108。仅单人武林至尊使用五角擂台。
	if warid == 246 and (ctx.melee_mode == 1 or wararg == 99):
		war = war.duplicate(true)
		war["melee_mode"] = 1
		war["auto"] = _repeat(-1, MAX_PARTICIPANTS)
		_war_auto(war, 1, 0)
		_war_ally(war, 1, 27, 23)
		# 圆心 (27,30)，半径 7，起角 -90°，每次旋转 72° 并四舍五入。
		var points := [Vector2i(34,28),Vector2i(31,36),Vector2i(23,36),Vector2i(20,28)]
		for i in points.size():
			_war_enemy_xy(war, i+1, points[i].x, points[i].y)
	var war_name := String(war.get("name", ""))
	if warid > 2000:
		war_name = "谜：%s战%s" % [String(ctx.person_name(teammate)), String(ctx.person_name(warid - 2000))]
	if warid == 314 and wararg == 1:
		war_name = "杨过四连新模式"
	elif warid == 190 and wararg == 1:
		war_name = "战太岳四侠"
	elif warid == 149 and wararg == 1:
		war_name = "救玄苦"
	elif warid == 331:
		if wararg == 1:
			war_name = "双战胡一刀"
		elif wararg == 2 or wararg == 3:
			war_name = "闯王山洞"
	elif warid == 902:
		match wararg:
			1: war_name = "论剑第一战"
			2: war_name = "论剑第二战"
			3: war_name = "论剑第三战"
			4: war_name = "论剑第四战"
			5: war_name = "论剑第五战"
	war["name"] = war_name
	if ctx != null:
		ctx.cc_vars["WarName"] = war_name

	# —— warid 80：5 个角色改名（直接改写 JY.Person 姓名）——
	if warid == 80:
		_set_person_name(ctx, 149, "玄澄")
		_set_person_name(ctx, 674, "玄寂")
		_set_person_name(ctx, 169, "玄悲")
		_set_person_name(ctx, 170, "玄惭")
		_set_person_name(ctx, 673, "玄渡")

	# —— warid > 2000：谜之对手站位/自动参战覆盖 ——
	if warid > 2000:
		var target_id := warid - 2000
		_war_enemy(war, 1, target_id)
		_war_enemy_xy(war, 1, 46, 31)
		_war_auto(war, 1, teammate)
		_war_ally(war, 1, 52, 31)
		for i in range(2, 7):
			_war_ally(war, i, 52, 32 - i)
		war["map"] = clampi(int(ctx.cur_scene), 0, WAR_MAP_MAX)
		if int(ctx.cur_scene) >= 0 and int(ctx.cur_scene) <= 130:
			war["submap_id"] = str(int(ctx.cur_scene))
		notes.append("warid>2000：敌人1=%d，Teammate=%d" % [target_id, teammate])

	# —— 单机剧情战条件覆盖（逐条对照 WarLoad 169468-169690）——
	var cx := int(ctx.base.get("畅想", -1))
	if warid == 2 and ctx.attrib(402, "声望") == 1:
		_war_auto(war, 3, 564)
	if warid == 310 and wararg == 1:
		_war_auto(war, 2, 77)
	if warid == 331:
		if wararg == 1:
			_war_auto(war, 2, 72)
		elif wararg == 2:
			_war_enemy(war, 1, 72)
			_war_enemy(war, 2, 4)
		elif wararg == 3:
			_war_enemy(war, 1, 72)
			_war_enemy(war, 2, 4)
			_war_enemy(war, 3, 570)
			_war_auto(war, 1, 0)
			_war_auto(war, 2, 1)
			_war_auto(war, 3, 564)
	if warid == 228 and wararg == 1:
		_war_enemy(war, 13, -1)
	if warid == 334 and wararg == 1:
		_war_enemy(war, 3, -1)
	if warid == 149 and wararg == 1:
		_war_enemy(war, 1, 112)
	if warid == 81 and ctx.get_d(35, 0, 5) == 6362:
		_war_enemy(war, 11, 46)
	if warid == 333 and ctx.attrib(401, "声望") == 2:
		_war_enemy(war, 3, 1)
	if warid == 133 and ctx.attrib(410, "声望") == 2:
		_war_enemy(war, 16, 645)
	if warid == 300:
		if ctx.attrib(401, "声望") == 2:
			_war_enemy(war, 2, 1)
			_war_enemy(war, 3, 2)
		if ctx.attrib(409, "声望") == 2:
			_war_enemy(war, 1, 75)
		if ctx.attrib(413, "声望") == 2:
			_war_enemy(war, 4, 54)
	if warid == 301:
		if ctx.attrib(404, "声望") == 2:
			_war_enemy(war, 11, 49)
			_war_enemy(war, 12, 53)
		if ctx.attrib(408, "声望") == 2:
			_war_enemy(war, 16, 35)
		if ctx.attrib(411, "声望") == 2:
			_war_enemy(war, 14, 38)
	if warid == 302:
		if ctx.attrib(405, "声望") == 2:
			_war_enemy(war, 11, 55)
		if cx == 58 or cx == 59:
			_war_enemy(war, 2, 161)
		elif ctx.attrib(410, "声望") == 2:
			_war_enemy(war, 1, 58)
			_war_enemy(war, 2, 59)
		if ctx.attrib(412, "声望") == 2:
			_war_enemy(war, 10, 9)
	# 畅想主角专属（标准主角 cx=-1 时不触发）
	if cx == 585:
		if warid == 227 or warid == 322:
			_war_enemy(war, 2, -1)
			_war_enemy(war, 3, -1)
		elif warid == 287:
			_war_enemy(war, 2, -1)
			_war_enemy(war, 3, -1)
			_war_auto(war, 2, -1)
			_war_auto(war, 3, -1)
	if warid == 287:
		if cx == 9:
			_war_auto(war, 2, -1)
		elif cx == 629:
			_war_auto(war, 3, -1)
	if warid == 150 and wararg == 1:
		_war_auto(war, 1, 0)

	# —— warid 902：论剑五连战（WarLoad 169890-170160）——
	if warid == 902:
		_war_ally(war, 3, 42, 18)
		_war_ally(war, 4, 38, 24)
		_war_ally(war, 5, 38, 15)
		_war_ally(war, 6, 38, 18)
		_war_ally(war, 7, 42, 17)
		_war_enemy_xy(war, 1, 32, 15)
		_war_enemy_xy(war, 2, 32, 24)
		_war_ally(war, 1, 42, 24)
		_war_ally(war, 2, 42, 15)
		match wararg:
			1:
				var picked := _get_random_array([5, 27, 114, 679], 1, 3)
				_thing_set_unknown7(ctx, 204, int(picked[0]))
				_war_enemy(war, 1, int(picked[1]))
				_war_enemy(war, 2, int(picked[2]))
				_war_auto(war, 1, 0)
				_war_auto(war, 2, int(picked[0]))
			2:
				_war_enemy(war, 1, _thing_unknown7(ctx, 204))
				_war_enemy(war, 2, -1)
				_war_auto(war, 1, 0)
				_war_auto(war, 2, -1)
			3:
				var prev := _thing_unknown7(ctx, 204)
				var picked2 := _get_random_array([27, 114, 679, 5], 1, 3)
				if int(picked2[0]) == prev:
					picked2[0] = picked2[1]
					picked2[1] = prev
				_thing_set_unknown7(ctx, 205, int(picked2[0]))
				_war_enemy(war, 1, int(picked2[1]))
				_war_enemy(war, 2, int(picked2[2]))
				_war_auto(war, 1, 0)
				_war_auto(war, 2, int(picked2[0]))
			4:
				_war_enemy(war, 1, _thing_unknown7(ctx, 205))
				_war_enemy(war, 2, -1)
				_war_auto(war, 1, 0)
				_war_auto(war, 2, -1)
			5:
				_war_enemy(war, 1, 114)
				_war_enemy(war, 2, -1)
				_war_auto(war, 1, 0)
				_war_auto(war, 2, -1)
		notes.append("warid 902（论剑第%d战）：敌人/站位按 WarLoad 特例生成" % wararg)

	# —— WarSelectTeam_Enhance：单通模式强制仅主角（CC.DTLW={902} 除外）——
	var game_mode := int(ctx.base.get("模式", 0))
	if (game_mode == 1 or game_mode == 3) and warid != 902:
		war["auto"][0] = 0
		for i in range(1, MAX_PARTICIPANTS):
			war["auto"][i] = -1

	# WarSelectTeam_Enhance 187021–187158，单通覆盖后再补连体主角。
	if int(war["auto"][0]) == 0 and not (warid == 150 and wararg == 1):
		_add_linked_allies(war["auto"], cx, warid)

	# —— 战场子图回退 ——
	if int(war.get("map", 0)) == 21:
		# 武道大会 / 黄粱惊梦 / 战萧半和专用演武场（war/21.bin 30/30 全清洁）
		war["submap_id"] = ""
	elif String(war.get("submap_id", "")) == "" and int(ctx.cur_scene) >= 0 and int(ctx.cur_scene) <= 130:
		war["submap_id"] = str(int(ctx.cur_scene))
	return war

static func _add_linked_allies(slots: Array, cx: int, warid: int) -> void:
	if cx in [592, 155]:
		var free := slots.find(-1, 1)
		if free >= 0:
			slots[free] = 615
	elif cx == 585 and warid not in [287, 322]:
		var pid := 586
		for i in range(2 if warid == 902 else 1, 4 if warid == 902 else slots.size()):
			if int(slots[i]) == -1:
				slots[i] = pid
				pid += 1
				if pid > 587:
					break
	elif cx == 143:
		var first := 2 if warid == 902 else 1
		for i in range(first, slots.size()):
			if i >= first + 5:
				slots[i] = -1
			elif int(slots[i]) == -1:
				slots[i] = 144 + i - first

static func _war_enemy(war: Dictionary, slot: int, pid: int) -> void:
	var arr: Array = war.get("enemies", [])
	if slot >= 1 and slot <= arr.size():
		arr[slot - 1] = pid

static func _war_auto(war: Dictionary, slot: int, pid: int) -> void:
	var arr: Array = war.get("auto", [])
	if slot >= 1 and slot <= arr.size():
		arr[slot - 1] = pid

static func _war_ally(war: Dictionary, slot: int, x: int, y: int) -> void:
	var ax: Array = war.get("ally_x", [])
	var ay: Array = war.get("ally_y", [])
	if slot >= 1 and slot <= ax.size():
		ax[slot - 1] = x
	if slot >= 1 and slot <= ay.size():
		ay[slot - 1] = y

static func _war_enemy_xy(war: Dictionary, slot: int, x: int, y: int) -> void:
	var ex: Array = war.get("enemy_x", [])
	var ey: Array = war.get("enemy_y", [])
	if slot >= 1 and slot <= ex.size():
		ex[slot - 1] = x
	if slot >= 1 and slot <= ey.size():
		ey[slot - 1] = y

static func _set_person_name(ctx: EventContext, pid: int, nm: String) -> void:
	ctx.person(pid)["姓名"] = nm

## 原版 get_random_array(getarray, startIndex, endIndex)（L36598）：从表中不重复抽取
## count=end-start+1 个元素；下标 1 基，返回数组第 1..count 项有效。
static func _get_random_array(src: Array, start_i: int, end_i: int) -> Array:
	var array: Array = src.duplicate()
	var length := end_i - start_i + 1
	var out: Array = []
	out.resize(length)
	var n := length
	for k in range(1, length + 1):
		var idx_f := floorf(float(start_i) + float(length - k) * randf() + 0.5)
		var idx := clampi(int(idx_f), 1, array.size())
		out[n - 1] = array[idx - 1]
		array[idx - 1] = array[n - 1]
		n -= 1
	return out

static func _thing_unknown7(ctx: EventContext, tid: int) -> int:
	var rec: Variant = ctx.things.get(tid, null)
	if rec is Dictionary:
		return int((rec as Dictionary).get("未知7", 0))
	return 0

static func _thing_set_unknown7(ctx: EventContext, tid: int, val: int) -> void:
	if not ctx.things.has(tid) or not (ctx.things[tid] is Dictionary):
		ctx.things[tid] = {}
	(ctx.things[tid] as Dictionary)["未知7"] = val

# WarSelectEnemy 115612–115613 在组装单位前执行 42 个战号的人物改动。
const WarChanges := preload("res://scripts/events/war_person_changes.gd")

static func _apply_pnlbd(warid: int, ctx: EventContext, _notes: Array) -> void:
	match warid:
		2:
			# instruct_22 32169–32175
			for pid in _party_ids(ctx):
				ctx.set_attrib(int(pid), "内力", 0)
		76:
			if int(ctx.base.get("畅想", -1)) == 55:
				_set_person_attrs(ctx, 0, WarChanges.GUO_JING)
		165:
			if ctx.attrib(91, "攻击力") < 110:
				_set_person_attrs(ctx, 91, WarChanges.QING_QING)
		321:
			if int(ctx.base.get("畅想", -1)) == 629: return
		300:
			if ctx.attrib(401, "声望") != 2: return
		301:
			if ctx.attrib(408, "声望") != 2: return
		302:
			if ctx.attrib(410, "声望") != 1: return
		331:
			if int(ctx.cc_vars.get("WarArg1", 0)) == 3:
				ctx.set_attrib(570, "生命", int(float(ctx.attrib(570, "生命最大值")) * 0.65))
				ctx.set_attrib(570, "内力", ctx.attrib(570, "内力最大值"))
				ctx.set_attrib(4, "生命", int(float(ctx.attrib(4, "生命最大值")) * 0.8))
				ctx.set_attrib(4, "内力", ctx.attrib(4, "内力最大值"))
				ctx.set_attrib(4, "中毒程度", 100)
				ctx.set_attrib(72, "内力", int(float(ctx.attrib(72, "内力最大值")) * 0.8))
				ctx.set_attrib(72, "中毒程度", 100)
	var updates: Dictionary = WarChanges.CHANGES.get(warid, {})
	for pid in updates:
		_set_person_attrs(ctx, pid, updates[pid])

static func _set_person_attrs(ctx: EventContext, pid: int, attrs: Dictionary) -> void:
	for k in attrs.keys():
		ctx.set_attrib(pid, String(k), int(attrs[k]))

static func _pick_offset(warid: int) -> int:
	# WarSelectTeam_Enhance L186377/186380：这两战预占 MCRS（67 +4 / 266 +3），
	# 故可选队员上限 = 6 - offset。
	if warid == 67:
		return 4
	if warid == 266:
		return 3
	return 0

static func _party_ids(ctx: EventContext) -> Array:
	var party: Array = []
	for i in range(1, TEAM_NUM + 1):
		var pid: int = int(ctx.party_at(i))
		if pid < 0:
			break
		party.append(pid)
	return party

static func _select_allies(ctx: EventContext, war: Dictionary, notes: Array) -> Array:
	var auto_list: Array = war.get("auto", [])
	var manual_list: Array = war.get("manual", [])
	var ally_x: Array = war.get("ally_x", [])
	var ally_y: Array = war.get("ally_y", [])
	var fantasy: int = int(ctx.base.get("畅想", -1))
	var has_auto := false
	for k in range(MAX_PARTICIPANTS):
		if k < auto_list.size() and int(auto_list[k]) >= 0 and int(ally_x[k]) >= 0 and int(ally_y[k]) >= 0:
			has_auto = true
			break
	var party: Array = _party_ids(ctx)
	var party_known := not party.is_empty()
	var out: Array = []
	if has_auto:
		if not party_known:
			notes.append("队伍槽位为空，自动参战按单主角(0)展开（TODO_USER）")
		var seen_pids: Dictionary = {}
		for k in range(MAX_PARTICIPANTS):
			var raw: int = int(auto_list[k]) if k < auto_list.size() else -1
			if raw < 0:
				continue
			var pid: int = 0 if raw == fantasy else raw
			if seen_pids.has(pid):
				continue
			var x: int = int(ally_x[k]) if k < ally_x.size() else -1
			var y: int = int(ally_y[k]) if k < ally_y.size() else -1
			if x < 0 or y < 0:
				continue
			seen_pids[pid] = true
			out.append(_ally_spec(ctx, pid, x, y, k + 1, "auto", party.has(pid) if party_known else (pid == 0)))
		return out
	# 无自动参战：原版打开 WarSelectTeam_Enhance 选人界面（手动参战1..6 为强制预选）；
	# 战斗场景的战前准备面板（prep.show_prep）承载实际勾选，这里给出默认出战名单。
	var max_picks := maxi(1, MANUAL_SLOTS - _pick_offset(int(war.get("id", -1))))
	var preferred: Array = []
	for k in range(MANUAL_SLOTS):
		var raw2: int = int(manual_list[k]) if k < manual_list.size() else -1
		if raw2 < 0:
			continue
		if party_known:
			if party.has(raw2):
				preferred.append(raw2)
		else:
			preferred.append(0 if raw2 == fantasy else raw2)
	if preferred.is_empty():
		if party_known:
			preferred = party.duplicate()
			notes.append("手动参战预选名单与队伍无交集，默认按队伍顺序取前 %d 人（可在战前准备面板调整）" % max_picks)
		else:
			preferred = [0]
			notes.append("无手动/自动参战数据，回退为主角(0)（TODO_USER）")
	for seq in range(mini(preferred.size(), max_picks)):
		var pid2: int = int(preferred[seq])
		var x2: int = int(ally_x[seq]) if seq < ally_x.size() else -1
		var y2: int = int(ally_y[seq]) if seq < ally_y.size() else -1
		out.append(_ally_spec(ctx, pid2, x2, y2, seq + 1, "manual", party.has(pid2) if party_known else (pid2 == 0)))
	return out

static func _ally_spec(ctx: EventContext, pid: int, x: int, y: int, slot: int, mode: String, is_party: bool = true) -> Dictionary:
	return {"person_id": pid, "props": _person_props(ctx, pid), "x": x, "y": y, "slot": slot, "mode": mode, "is_party": is_party}

## 战前准备名册：汇总本场可用出战格位、最大出战人数、必出（auto / 手动参战预选）与全队可选成员
static func _build_prep_data(ctx: EventContext, war: Dictionary, default_allies: Array) -> Dictionary:
	var ally_x: Array = war.get("ally_x", [])
	var ally_y: Array = war.get("ally_y", [])
	var positions: Array = []
	for k in range(mini(ally_x.size(), ally_y.size())):
		var px := int(ally_x[k])
		var py := int(ally_y[k])
		if px >= 0 and py >= 0:
			positions.append({"x": px, "y": py})
	var warid := int(war.get("id", -1))
	var max_picks := maxi(1, MANUAL_SLOTS - _pick_offset(warid))
	var max_allies := clampi(positions.size(), 1, MANUAL_SLOTS)
	max_allies = mini(max_allies, max_picks)

	var party: Array = _party_ids(ctx)
	var party_known := not party.is_empty()
	if party.is_empty():
		party = [0]

	# 原版 WarSelectTeam_Enhance：手动参战1..6 命中的队员 is_forced=true，不可取消勾选
	var manual_ids: Dictionary = {}
	var manual_list: Array = war.get("manual", [])
	for k in range(mini(MANUAL_SLOTS, manual_list.size())):
		var mid := int(manual_list[k])
		if mid >= 0:
			manual_ids[mid] = true

	var default_selected: Dictionary = {}
	var required_ids: Dictionary = {}
	for a in default_allies:
		if a is Dictionary:
			var ad: Dictionary = a
			var pid := int(ad.get("person_id", -1))
			if pid >= 0:
				default_selected[pid] = true
				var in_party := bool(ad.get("is_party", party.has(pid) if party_known else (pid == 0)))
				if String(ad.get("mode", "")) == "auto" or not in_party or manual_ids.has(pid):
					required_ids[pid] = true

	var auto_list: Array = war.get("auto", [])
	var has_auto_lock: bool = false
	for k in range(mini(MAX_PARTICIPANTS, auto_list.size())):
		var ax_v: int = int(ally_x[k]) if k < ally_x.size() else -1
		var ay_v: int = int(ally_y[k]) if k < ally_y.size() else -1
		if int(auto_list[k]) >= 0 and ax_v >= 0 and ay_v >= 0:
			has_auto_lock = true
			break
	var game_mode: int = int(ctx.base.get("模式", 0)) if ctx != null else 0
	var is_solo_mode: bool = (game_mode == 1 or game_mode == 3)
	var free_pick_prep: bool = (not has_auto_lock) and (not is_solo_mode)

	var roster: Array = []
	var seen: Dictionary = {}
	# 先加入默认必出/已选角色，再补全当前队伍里的其余候补队友。
	# 自由选人模式下所有可选队员默认待命（selected=false），仅必出/助战角色预锁出战。
	for a in default_allies:
		if not (a is Dictionary):
			continue
		var ad: Dictionary = a
		var pid := int(ad.get("person_id", -1))
		if pid < 0 or seen.has(pid):
			continue
		seen[pid] = true
		var in_party := bool(ad.get("is_party", party.has(pid) if party_known else (pid == 0)))
		var is_req := required_ids.has(pid)
		roster.append({
			"person_id": pid,
			"props": ad.get("props", _person_props(ctx, pid)),
			"required": is_req,
			"selected": is_req if free_pick_prep else true,
			"is_party": in_party,
		})
	for pid_v in party:
		var pid := int(pid_v)
		if pid < 0 or seen.has(pid):
			continue
		seen[pid] = true
		var forced := manual_ids.has(pid)
		if forced:
			required_ids[pid] = true
		roster.append({
			"person_id": pid,
			"props": _person_props(ctx, pid),
			"required": forced,
			"selected": forced,
			"is_party": true,
		})
	var selectable_party: int = 0
	for rec_v in roster:
		if rec_v is Dictionary:
			var rec_d: Dictionary = rec_v as Dictionary
			if bool(rec_d.get("is_party", false)) and not bool(rec_d.get("required", false)):
				selectable_party += 1
	var show_prep: bool = free_pick_prep and (selectable_party >= 1)
	if not show_prep:
		for rec_v in roster:
			if rec_v is Dictionary:
				var rec_d: Dictionary = rec_v as Dictionary
				if default_selected.has(int(rec_d.get("person_id", -1))):
					rec_d["selected"] = true
	return {
		"max_allies": max_allies,
		"max_picks": max_picks,
		"positions": positions,
		"roster": roster,
		"is_auto_only": not required_ids.is_empty() and required_ids.size() >= max_allies,
		"show_prep": show_prep,
	}

static func _select_enemies(ctx: EventContext, war: Dictionary, notes: Array) -> Array:
	var en: Array = war.get("enemies", [])
	var ex: Array = war.get("enemy_x", [])
	var ey: Array = war.get("enemy_y", [])
	var out: Array = []
	for k in range(MAX_PARTICIPANTS):
		var pid := int(en[k]) if k < en.size() else -1
		if pid <= 0:
			continue
		out.append({"person_id": pid, "props": _person_props(ctx, pid),
			"x": int(ex[k]) if k < ex.size() else -1, "y": int(ey[k]) if k < ey.size() else -1,
			"slot": k + 1, "mode": "enemy"})
	return out

## 人物属性按 EventContext 的平面中文字段口径（JY.Person）；未绑定时从 ContentDB 角色表构造。
static func _person_props(ctx: EventContext, pid: int) -> Dictionary:
	var p: Dictionary = ctx.person(pid)
	if not p.is_empty() and (p.has("姓名") or int(p.get("生命最大值", 0)) > 0):
		return p.duplicate(true)
	var db := _content_db()
	if db != null and db.has_method("get_role") and ctx.has_method("_person_from_row"):
		var role: Dictionary = db.call("get_role", str(pid))
		if not role.is_empty():
			var row: Dictionary = ctx.call("_person_from_row", role)
			if row is Dictionary and not row.is_empty():
				return row
	return p

## 背包：按事件上下文 Base 物品1..400/物品数量1..400 口径收集（与战斗内物品菜单共用）。
static func _collect_inventory(ctx: EventContext) -> Array:
	var out: Array = []
	for i in range(1, 401):
		var tid: int = int(ctx.bag_id_at(i))
		if tid < 0:
			continue
		out.append({"id": str(tid), "count": int(ctx.bag_count_at(i))})
	return out

## 战斗结束后把背包差异写回事件上下文（战斗内用掉/获得的物品持久化到 Base）。
static func _apply_inventory(ctx: EventContext, before: Array, after: Variant) -> void:
	if not (after is Array):
		return
	var counts: Dictionary = {}
	for e in after:
		if e is Dictionary:
			counts[str(e.get("id", ""))] = int(e.get("count", 0))
	for e in before:
		if not (e is Dictionary):
			continue
		var id_text := str(e.get("id", ""))
		if not counts.has(id_text):
			continue
		var old_count := int(e.get("count", 0))
		var new_count := int(counts[id_text])
		if new_count == old_count:
			continue
		if not id_text.is_valid_int():
			continue
		var slot: int = int(ctx.bag_slot_of(int(id_text)))
		if slot > 0:
			ctx.set_bag_at(slot, int(id_text), new_count)

# ---------------- 叠加战斗层与恢复 ----------------

static func _create_battle_intro_layer(tree: SceneTree, _request: Dictionary = {}) -> Dictionary:
	if DisplayServer.get_name() == "headless":
		return {}
	return _build_black_curtain_layer(tree)

static func _build_black_curtain_layer(tree: SceneTree) -> Dictionary:
	if tree == null or tree.root == null:
		return {}

	var layer := CanvasLayer.new()
	layer.name = "BattleIntroTransitionLayer"
	layer.layer = 120
	tree.root.add_child(layer)

	var ink_veil := ColorRect.new()
	ink_veil.name = "BlackCurtain"
	ink_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ink_veil.color = Color(0.0, 0.0, 0.0, 0.0)
	ink_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(ink_veil)

	return {
		"layer": layer,
		"ink_veil": ink_veil,
	}

static func _play_battle_intro_stage1(intro: Dictionary) -> void:
	if intro.is_empty():
		return
	var layer: CanvasLayer = intro.get("layer", null) as CanvasLayer
	var ink_veil: ColorRect = intro.get("ink_veil", null) as ColorRect
	if layer == null or not is_instance_valid(layer) or ink_veil == null or not is_instance_valid(ink_veil):
		return
	var tw: Tween = layer.create_tween()
	tw.tween_property(ink_veil, "color:a", 1.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tw.finished

static func _play_battle_intro_stage2_reveal(intro: Dictionary) -> void:
	if intro.is_empty():
		return
	var layer: CanvasLayer = intro.get("layer", null) as CanvasLayer
	var ink_veil: ColorRect = intro.get("ink_veil", null) as ColorRect
	if layer == null or not is_instance_valid(layer) or ink_veil == null or not is_instance_valid(ink_veil):
		_cleanup_intro_layer(intro)
		return
	ink_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tw: Tween = layer.create_tween()
	tw.tween_property(ink_veil, "color:a", 0.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw.finished
	_cleanup_intro_layer(intro)

static func _cleanup_intro_layer(intro: Dictionary) -> void:
	if intro.is_empty():
		return
	var layer_v: Variant = intro.get("layer", null)
	if layer_v is CanvasLayer:
		var layer: CanvasLayer = layer_v as CanvasLayer
		if is_instance_valid(layer):
			layer.queue_free()
	intro.clear()

static func _run_battle(runner: Object, request: Dictionary) -> Dictionary:
	if not ResourceLoader.exists(BATTLE_SCENE):
		return {"ok": false, "reason": "缺少战斗场景 %s" % BATTLE_SCENE}
	var packed: Variant = load(BATTLE_SCENE)
	if not (packed is PackedScene):
		return {"ok": false, "reason": "无法加载战斗场景 %s" % BATTLE_SCENE}
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return {"ok": false, "reason": "SceneTree 不可用"}

	# 阶段 1：全屏黑幕平滑压暗（headless 下跳过等待）
	var intro: Dictionary = _create_battle_intro_layer(tree, request)
	await _play_battle_intro_stage1(intro)

	var host: Node = tree.current_scene
	if host == null or not is_instance_valid(host):
		host = tree.root
	var battle: Node = (packed as PackedScene).instantiate()
	if battle == null:
		_cleanup_intro_layer(intro)
		return {"ok": false, "reason": "战斗场景实例化失败"}
	if not battle.has_method("configure") or not battle.has_signal("battle_finished"):
		battle.free()
		_cleanup_intro_layer(intro)
		return {"ok": false, "reason": "battle_scene.gd 未提供 configure()/battle_finished 信号（版本不匹配）"}

	# 阶段 2：在墨幕完整遮挡下配置战场、隐藏探索层、播放战场 BGM、挂载 BattleScene 并等首帧就绪后揭幕淡出
	var warid: int = int(request.get("warid", -1))
	var fixed_bgm: String = SpecialRules.fixed_bgm_for(warid)
	var battle_req: Dictionary = request.duplicate(true)
	var am: Node = tree.root.get_node_or_null("AudioManager")
	if am != null and am.has_method("play_battle_bgm"):
		am.call("play_battle_bgm", fixed_bgm)
		battle_req["_bgm_started"] = true
	battle.call("configure", battle_req)

	# 战斗态：JY.Status = GAME_WMAP(5)，战斗结束后恢复（物品 / 暗器 / 菜单的地图态判定依赖它）
	var ctx := _ctx_of(runner)
	var prev_status: int = int(ctx.status) if ctx != null else 0
	if ctx != null:
		ctx.status = 5

	# 保存相机与需要隐藏的探索 UI 层
	var prev_cam: Camera2D = null
	var vp := tree.root.get_viewport()
	if vp != null:
		prev_cam = vp.get_camera_2d()
	var hidden: Array = []
	for n in _find_named(host, "UILayer"):
		if n is CanvasLayer and (n as CanvasLayer).visible:
			(n as CanvasLayer).visible = false
			hidden.append(n)
	var map_view: Node = host.get_node_or_null("MapView")
	if map_view is CanvasItem and (map_view as CanvasItem).visible:
		(map_view as CanvasItem).visible = false
		hidden.append(map_view)

	var box := {"done": false, "result": {}}
	battle.connect("battle_finished", func(r: Variant) -> void:
		box["done"] = true
		box["result"] = r if r is Dictionary else {}
	)
	host.add_child(battle)
	if not intro.is_empty():
		await tree.process_frame
		if not is_instance_valid(battle) or battle.is_queued_for_deletion():
			_cleanup_intro_layer(intro)
			_restore_host(tree, hidden, prev_cam)
			_restore_battle_bgm(tree)
			if ctx != null:
				ctx.status = prev_status
			return {"ok": false, "reason": "战斗层在揭幕前被销毁"}
		await _play_battle_intro_stage2_reveal(intro)
	_cleanup_intro_layer(intro)

	# 防挂死：若战斗层被外力销毁（场景切换/宿主释放），立即恢复并报错；正常结束由信号置 done。
	while not bool(box["done"]):
		if not is_instance_valid(battle) or battle.is_queued_for_deletion():
			_cleanup_intro_layer(intro)
			_restore_host(tree, hidden, prev_cam)
			_restore_battle_bgm(tree)
			if bool(box["done"]):
				break
			if ctx != null:
				ctx.status = prev_status
			return {"ok": false, "reason": "战斗层在发出 battle_finished 之前被销毁（宿主场景是否被切换？）"}
		await tree.process_frame

	_cleanup_intro_layer(intro)
	_restore_host(tree, hidden, prev_cam)
	_restore_battle_bgm(tree)
	if is_instance_valid(battle):
		battle.queue_free()
	if ctx != null:
		ctx.status = prev_status
	var result: Dictionary = box["result"]
	if result.is_empty():
		return {"ok": false, "reason": "battle_scene 发出的 battle_finished 结果为空"}
	# 背包差异回写
	if ctx != null:
		_apply_inventory(ctx, request.get("inventory", []), result.get("inventory", []))
	result["ok"] = true
	result["win"] = bool(result.get("win", false))
	result["warid"] = int(request.get("warid", result.get("warid", -1)))
	result["title"] = String(request.get("title", result.get("title", "")))
	return result

static func _restore_host(tree: SceneTree, hidden: Array, prev_cam: Camera2D) -> void:
	for n in hidden:
		if not is_instance_valid(n):
			continue
		if n is CanvasLayer:
			(n as CanvasLayer).visible = true
		elif n is CanvasItem:
			(n as CanvasItem).visible = true
	if prev_cam != null and is_instance_valid(prev_cam):
		prev_cam.make_current()
	elif tree != null and tree.current_scene != null and is_instance_valid(tree.current_scene):
		# 没有可恢复的相机时至少不要留战斗相机（随战斗层释放）
		pass

static func _restore_battle_bgm(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var am: Node = tree.root.get_node_or_null("AudioManager")
	if am != null and am.has_method("restore_pre_battle_bgm"):
		am.call("restore_pre_battle_bgm")

static func _find_named(node: Node, target_name: String) -> Array:
	var out: Array = []
	if node == null:
		return out
	if node.name == target_name:
		out.append(node)
		return out
	for c in node.get_children():
		out.append_array(_find_named(c, target_name))
	return out

# ---------------- 小工具 ----------------

static func _int_at(args: Array, index: int, fallback: int) -> int:
	if index < 0 or index >= args.size():
		return fallback
	var v: Variant = args[index]
	if v is bool:
		return 1 if bool(v) else 0
	if v is int:
		return int(v)
	if v is float:
		return int(round(float(v)))
	if v is String and String(v).strip_edges().is_valid_int():
		return int(String(v).strip_edges())
	return fallback

static func _ctx_of(runner: Object) -> EventContext:
	if runner == null:
		return null
	var c: Variant = runner.get("_ctx")
	if c is EventContext:
		return c as EventContext
	return null

static func _content_db() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("ContentDB")

static func _fail(label: String, reason: String) -> Dictionary:
	return {"ok": false, "plane": PLANE_ENGINE, "value": null,
		"detail": "%s 失败：%s" % [label, reason], "note": reason}
