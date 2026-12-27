## 结构化事件程序（schema event_program@2）的节点执行器。
##
## 职责：在 EventContext 上按语句节点执行，产出三种可核对的东西：
##   · trace       逐节点执行轨迹（含对白原文、分支走向、循环轮数）
##   · effects     指令 / 函数的执行记录（复用 EventInterpreter 的 68 条语义）
##   · unevaluable 无法求值的位置与原因（**绝不静默当 0 / false**）
##
## 控制流：if / for / forin / while / repeat / break / local / assign / return / call / talk / callfn / unsupported。
## 作用域：块级，链式查找（内层读外层，写入命中最近一层）。
## 循环保护：单次事件执行共享一份迭代预算（max_iterations），超限即停并写明原因。
##
## 本文件不引用任何 autoload（Game / ContentDB），便于 --check-only 自检；
## 真实数据由 EventContext 负责接线。
class_name EventRunner
extends RefCounted

## 单次事件执行的循环迭代上限（可用 max_iterations 覆盖；防死循环）
const MAX_ITERATIONS := 20000
## 控制流嵌套上限
const MAX_DEPTH := 24
## 执行轨迹条数上限（防病态程序吃光内存）
const MAX_TRACE := 2000

## callfn 的三类结论
## 表达式求值器（用 preload 而不是 class_name 引用：新加的 class_name 未进全局类缓存前也能跑）
const Expr := preload("res://scripts/events/event_expr.gd")
const RawScript := preload("res://scripts/events/event_raw.gd")
## 事件 FX 覆盖层（黑幕淡入淡出 / FillColor / DrawStringV / FloatText）；懒创建，见 _fx_layer()
const FxLayerScript := preload("res://scripts/fx/fx_layer.gd")
## 战斗桥接（WarMain / TryBattle / ReBattle / instruct_6）；用 preload 避免类缓存未刷新
const EventBattleBridgeScript := preload("res://scripts/events/event_battle_bridge.gd")
## 菜单物品选择 / 队伍 / 数字输入 / 挑战表 / 交易语义层（用 preload 避免新 class_name 未进类缓存）
const MenuPanelActionsScript := preload("res://scripts/ui/menu_panel_actions.gd")
## 物品效果分派器（UseThing → UseThing_Type0..4，src: dream_v2_zh.lua:26752）
const UseThingScript := preload("res://scripts/items/use_thing.gd")
## 成就本地持久化系统（Round 8；src: dream_v2_zh.lua:227826 / 228239）
const AchievementsScript := preload("res://scripts/data/achievements_system.gd")
const XiangxiangUnlockScript := preload("res://scripts/data/xiangxiang_unlock.gd")

## 原版 CC.CLDY（src: dream_v2_zh.lua:58363）与 CC.COUPLEID（58383-58387）
const CC_CLDY := [[607, 129], [592, 593], [155, 156], [556, 556]]
const CC_COUPLEID := EventInterpreter.CC_COUPLEID
const XiangxiangStart := preload("res://scripts/data/xiangxiang_start.gd")
## 事件库（event_programs.json）出现过的全部具名函数清单（Round 8 静态探针用；
## 导出包内脚本源码不可读，故在运行时保留此清单并与 _call_fn 的 match 分支同步维护）。
const KNOWN_CALL_FNS := ["Achievements.Flush", "Achievements.PreUnlock", "Achievements.Unlock", "AddPersonAttrib",
	"Add_Attrib", "AskNo", "BaiShi", "ChallengeMenu", "ChangeShape", "ChooseNS", "ClonePerson", "Cls", "CookingMenu",
	"DrawSMap", "DrawStrBox", "DrawStrBoxWaitKey", "DrawStrBoxYesNo", "DrawStrBoxYesNo1", "DrawStringV", "ExistKf",
	"FloatText", "GameOver", "GetD", "GetForge", "GetItem", "GetKfNum", "GetLocalForgeData", "GetS", "GetSXB", "GetTeamNum", "Go_SubScene", "InArray",
	"Init_SMap", "InputNum", "JYMsgBox", "JoinTeam", "KongFuPosLV", "LeaveTeam", "LianGong", "MedicineMenu", "MenuDSJ",
	"MenuTJQH", "Menu_HYZB",
	"PlayMIDI", "PlayWavAtk", "QZXS", "ReBattle", "SelectTeamMenu", "SelectThing", "SetD", "SetForge", "SetHuBo",
	"SetKFLV", "SetNight", "SetPersonKF", "SetS", "SetTianNei", "SetTianQing", "SetTianWai", "ShowMenu", "ShowScreen",
	"ShowSlow", "StartNetClient", "StartNetServer", "Talk", "TalkEx", "TeamFull", "TrueWGM", "TurnDark", "TurnLight",
	"UseThingMenu", "WaitKey", "WarMain", "War_PersonTrainBook", "War_PersonTrainDrug", "awakening", "checkline", "direction", "fightaction",
	"inbag", "inteam", "ipairs", "kungfu_knowledge", "lib.Delay", "lib.FillColor", "lib.ShowSlow", "limitX", "match_BZ",
	"match_ID", "math.random", "math.randomseed", "os.time", "position", "say", "stands", "string.format", "stringsub",
	"tonumber"]

## 原版 JY.Status 常量（dream_v2_zh.lua:55855-55856）
const GAME_SMAP := 4
const GAME_WMAP := 5
const GAME_DEAD := 6
## 原版 CC.ShopScene + CC.ShopName 映射（dream_v2_zh.lua:56584-56622）
const SHOP_SCENES := {
	1: {"shop_id": 0, "name": "悦来商店"},
	3: {"shop_id": 1, "name": "沧州商店"},
	40: {"shop_id": 2, "name": "洛阳商店"},
	60: {"shop_id": 3, "name": "龙门商店"},
	61: {"shop_id": 4, "name": "高升商店"},
	70: {"shop_id": 5, "name": "锻造工坊"},
	124: {"shop_id": 6, "name": "襄阳商店"},
}
## items.json 的 kind 字符串 → 原版 JY.Thing[id]["类型"]（0 剧情 / 1 装备 / 2 秘籍 / 3 丹药 / 4 暗器）
const ITEM_KIND_TO_TYPE := {"杂物": 0, "装备": 1, "秘籍": 2, "丹药": 3, "暗器": 4}

## 原版颜色常量（dream_v2_zh.lua: RGB(r,g,b)=r*65536+g*256+b，defs 见 Lua 55782 起 C_* / M_*）：
## 仅收录已在 Lua 源码核对过 RGB 取值、且在事件程序中实际出现的名字。
const FX_COLORS := {
	"C_RED": 0xD81418, "C_RED1": 0xFF3232, "C_WHITE": 0xECECEC, "C_ORANGE": 0xFC9410,
	"C_GOLD": 0xECC828, "C_BLACK": 0x000000, "C_GREEN": 0x008000, "C_BLUE": 0x3399FF,
	"C_YELLOW": 0xECC828, "C_PINK": 0xFFE5E5, "LimeGreen": 0x64C85A,
	"M_DeepSkyBlue": 0x00BFFF, "M_LightBlue": 0xADD8E6,
}

const PLANE_LOGIC := "logic"
const PLANE_ENGINE := "engine"
const PLANE_UNWIRED := "unwired"

var max_iterations: int = MAX_ITERATIONS
var max_depth: int = MAX_DEPTH

## 逐节点执行轨迹
var trace: Array[Dictionary] = []
## 指令 / 函数执行记录
var effects: Array[Dictionary] = []
## 无法求值的位置（{why, node}）
var unevaluable: Array[Dictionary] = []
## 转写期已标注 unsupported 的原始行
var unsupported: Array[String] = []
## 对白原文（talk / say）；渲染未接线也必须保留文本
var talk_lines: Array[Dictionary] = []
## 非空表示因保护或错误提前停止，内容为原因
var stopped: String = ""
var iterations: int = 0
var node_count: int = 0
var has_returned: bool = false
var return_value: Variant = null

## 事件执行中请求的地图跳转（阶段二）：非空 = 事件结束后由探索层真正切换子地图。
## 只记「目标场景 + 触发来源」；落点 / 朝向在 summary() 时从 _ctx.base 末态取，
## 与 Lua 原版一致（脚本常先写 SubScene，再写人X1/人Y1/人方向）。
var jump_requested: Dictionary = {}

## 供 callfn "CallCEvent" 嵌套执行；为 null 时显式标记未接线
var store: EventProgramStore = null

var interpreter: EventInterpreter

## 交互 UI 宿主（EventGameplay）：挂上后对白逐句等待，菜单 / 消息框 / 按键等待真正挂起。
## 为 null 时保持旧行为：对白只累积在 talk_lines，交互函数显式标记未接线。
var ui: Variant = null

## DrawStrBox 暂存的文字（随后的 WaitKey / DrawStrBoxWaitKey 显示）
var _pending_box_text: String = ""

var _ctx: EventContext = null
## 作用域栈（栈顶为当前块）
var _scopes: Array[Dictionary] = []
var _depth: int = 0
var _event_id: int = -1
var _halt: bool = false
var terminal: String = ""
## 内层循环 break 标记（由最近一层循环消费后清除）
var _break: bool = false
## 多返回值记录：{首个局部变量名: [返回值0, 返回值1, …]}（供 callret 表达式取第 N 个返回值）
var _call_returns: Dictionary = {}
## 原版 CC.SkipSay：LeaveTeam 调离队归位事件时置 1，say() 直接返回（src: dream_v2_zh.lua:34702）
var _skip_say: int = 0

## 事件 FX 覆盖层（挂在 SceneTree.root 的 CanvasLayer；无 SceneTree 时为 null）
var _fx: Variant = null
## FX 时间缩放：1.0 = 原版节奏（30ms/帧、lib.Delay 按 ms）；0.0 = 不等待（无头自测用）
var fx_speed: float = 1.0
## 局部随机源：math.randomseed(seed) 后启用；未设种子时保持全局 randi_range
var _rng := RandomNumberGenerator.new()
var _rng_seeded: bool = false

func _init() -> void:
	interpreter = EventInterpreter.new()

## 执行一个事件程序（@2 结构化优先；@1 扁平序列照旧走解释器语义）
## 自阶段二起为可等待协程：调用方必须 await（菜单 / 按键等待会真的挂起）。
func run(program: EventProgram, ctx: EventContext) -> Dictionary:
	_reset()
	_ctx = ctx
	if program == null:
		stopped = "没有事件程序"
		return summary()
	_event_id = program.event_id
	if ctx != null:
		ctx.battle_stick_stock.clear()
	if program.is_structured():
		_scopes.append({})
		_depth = 1
		await _exec_block(program.nodes, 1)
		_scopes.pop_back()
		_depth = 0
	else:
		await _run_flat(program.instructions)
	if ctx != null:
		ctx.battle_stick_stock.clear()
	return summary()

## 单次执行的汇总，供面板 / 自测直接使用
func summary() -> Dictionary:
	var ok_n := 0
	for e in effects:
		if bool(e.get("ok", false)):
			ok_n += 1
	return {
		"event_id": _event_id,
		"trace": trace,
		"effects": effects,
		"talk_lines": talk_lines,
		"unevaluable": unevaluable,
		"unsupported": unsupported,
		"stopped": stopped,
		"iterations": iterations,
		"nodes": node_count,
		"effects_ok": ok_n,
		"effects_todo": effects.size() - ok_n,
		"has_returned": has_returned,
		"return_value": return_value,
		"terminal": terminal,
		"jump": _jump_info(),
	}

func _reset() -> void:
	trace.clear()
	effects.clear()
	unevaluable.clear()
	unsupported.clear()
	talk_lines.clear()
	stopped = ""
	iterations = 0
	node_count = 0
	has_returned = false
	return_value = null
	jump_requested = {}
	_scopes.clear()
	_depth = 0
	_event_id = -1
	_halt = false
	terminal = ""
	_break = false
	_call_returns.clear()
	_skip_say = 0

## 请求在事件体执行完后切换到 _ctx.cur_scene（后续写入的坐标 / 朝向以末态为准）
func _request_jump(via: String) -> void:
	if _ctx == null or _ctx.cur_scene < 0:
		return
	jump_requested = {"scene": _ctx.cur_scene, "via": via}

## 汇总里的跳转信息：{scene, x, y, dir, via}；无请求时为空字典。
func _jump_info() -> Dictionary:
	if not terminal.is_empty() or jump_requested.is_empty() or _ctx == null:
		return {}
	return {
		"scene": int(jump_requested.get("scene", -1)),
		"x": int(_ctx.base.get("人X1", 0)),
		"y": int(_ctx.base.get("人Y1", 0)),
		"dir": int(_ctx.base.get("人方向", 0)),
		"via": String(jump_requested.get("via", "")),
	}

# ------------------------------------------------------------------ 表达式宿主协议

## 纯同步指令直通（供内部同步逻辑与不涉及 UI / FX / 战斗协程的指令调用）
func _call_op_sync(op: int, args: Array) -> Dictionary:
	if _ctx == null:
		return {"op": op, "kind": "error", "ok": false, "detail": "事件上下文未初始化", "todo": "", "src": 0}
	return interpreter.call_op(op, args, _ctx)

func _wrap_op_result(op: int, kind: String, res: Dictionary, require_ok_for_value: bool = false, default_plane: String = "") -> Dictionary:
	var ok: bool = bool(res.get("ok", false))
	var plane: String = default_plane if not default_plane.is_empty() else String(res.get("plane", PLANE_ENGINE))
	var eff: Dictionary = {
		"op": op,
		"kind": kind,
		"ok": ok,
		"detail": String(res.get("detail", "")),
		"todo": "" if ok else String(res.get("note", "")),
		"todo_user": "",
		"src": int(EventOpcodes.spec(op).get("src", 0)),
		"plane": plane,
	}
	if (not require_ok_for_value or ok) and res.get("value") != null:
		eff["value"] = res.get("value")
	return eff

func _eff_custom(op: int, kind: String, ok: bool, detail: String, todo: String = "", value: Variant = null) -> Dictionary:
	var out: Dictionary = {
		"op": op,
		"kind": kind,
		"ok": ok,
		"detail": detail,
		"todo": todo,
		"todo_user": EventInterpreter.TODO_USER if not todo.is_empty() else "",
		"src": int(EventOpcodes.spec(op).get("src", 0)),
		"plane": PLANE_ENGINE,
	}
	if value != null:
		out["value"] = value
	return out

## instruct_N 的执行入口（可等待协程）；EventExpr 取返回值也走这里，语义与语句完全一致
func call_op(op: int, args: Array) -> Dictionary:
	if _ctx == null:
		return {"op": op, "kind": "error", "ok": false, "detail": "事件上下文未初始化", "todo": "", "src": 0}
	match op:
		2:
			var r2: Dictionary = interpreter.call_op(2, args, _ctx)
			if bool(r2.get("ok", false)) and ui != null and ui.has_method("ui_gain_toast"):
				var tid: int = _arg(args, 0, -1)
				var num: int = _arg(args, 1, 0)
				if _ctx.things.has(tid) and num != 0:
					var info2: Dictionary = _format_item_change(tid, num)
					await ui.ui_gain_toast(String(info2.get("text", "")), String(info2.get("icon_rel", "")), "物")
			return r2
		3:
			var r3: Dictionary = interpreter.call_op(3, args, _ctx)
			if ui != null and ui.has_method("ui_cutscene_refresh_slots"):
				ui.ui_cutscene_refresh_slots()
			return r3
		5:
			var r5: Dictionary = await _fn_ask("AskYes", ["是否与之过招(Y/N)?"])
			return _wrap_op_result(5, "ask", r5, true)
		9:
			var r9: Dictionary = await _fn_ask("AskYes", ["是否要求加入(Y/N)?"])
			return _wrap_op_result(9, "ask", r9, true)
		11:
			var r11: Dictionary = await _fn_ask("AskYes", ["是否(Y/N)?"])
			return _wrap_op_result(11, "ask", r11, true)
		6:
			# instruct_6(warid, tmp, tmp1, isexp) 内部是 WarMain(warid, isexp)（src: dream_v2_zh.lua:31591）
			await _flush_skip_before_battle()
			var bres: Dictionary = await EventBattleBridgeScript.handle(self, "instruct_6", args)
			return _wrap_op_result(6, "battle", bres, false)
		10:
			var r10: Dictionary = interpreter.call_op(10, args, _ctx)
			if bool(r10.get("ok", false)) and ui != null and ui.has_method("ui_gain_toast"):
				var pid10: int = _arg(args, 0, -1)
				var detail10: String = String(r10.get("detail", ""))
				var added10: bool = bool(r10.get("added", pid10 >= 0 and not detail10.contains("未载入") and not detail10.contains("未入队")))
				if pid10 >= 0 and added10:
					var pname10: String = _ctx.person_name(pid10)
					await ui.ui_gain_toast("%s 加入队伍" % pname10, "", "队")
				# 原版 instruct_10 (L31640-31653)：无论队伍是否已满，转入背包的携带物品均逐项调用 instruct_2 提示
				var moved10_v: Variant = r10.get("moved_items", [])
				if moved10_v is Array:
					for mv_v in (moved10_v as Array):
						if not (mv_v is Dictionary):
							continue
						var mv: Dictionary = mv_v as Dictionary
						var mtid: int = int(mv.get("id", -1))
						var mnum: int = int(mv.get("num", 0))
						if mtid >= 0 and mnum > 0:
							var minfo: Dictionary = _format_item_change(mtid, mnum)
							await ui.ui_gain_toast(String(minfo.get("text", "")), String(minfo.get("icon_rel", "")), "物")
			return r10
		13:
			if _fx_layer() == null:
				return interpreter.call_op(13, args, _ctx)
			var r13: Dictionary = await _fn_turn_light(args)
			return _wrap_op_result(13, "fx", r13, false, PLANE_ENGINE)
		14:
			if _fx_layer() == null:
				return interpreter.call_op(14, args, _ctx)
			var r14: Dictionary = await _fn_turn_dark(args)
			return _wrap_op_result(14, "fx", r14, false, PLANE_ENGINE)
		15:
			if _ctx.restart == 1:
				return _eff_custom(15, "player_dead", true, "重启过程中忽略死亡指令")
			_ctx.status = GAME_DEAD
			terminal = "dead"
			_halt = true
			jump_requested.clear()
			if ui != null and ui.has_method("ui_player_dead"):
				ui.ui_player_dead()
			return _eff_custom(15, "player_dead", true, "进入死亡画面")
		17:
			var r17: Dictionary = interpreter.call_op(17, args, _ctx)
			if bool(r17.get("ok", false)) and ui != null and ui.has_method("ui_cutscene_set_grid"):
				ui.ui_cutscene_set_grid(_arg(args, 0, -2), _arg(args, 2, 0), _arg(args, 3, 0), _arg(args, 1, 0), _arg(args, 4, 0))
			return r17
		19:
			var r19: Dictionary = interpreter.call_op(19, args, _ctx)
			if bool(r19.get("ok", false)) and ui != null and ui.has_method("ui_cutscene_teleport"):
				ui.ui_cutscene_teleport(_arg(args, 0, 0), _arg(args, 1, 0))
			return r19
		21:
			var r21: Dictionary = interpreter.call_op(21, args, _ctx)
			if bool(r21.get("ok", false)) and ui != null and ui.has_method("ui_gain_toast"):
				var pid21: int = _arg(args, 0, -1)
				var detail21: String = String(r21.get("detail", ""))
				if pid21 >= 0 and not detail21.contains("不在队伍"):
					var pname21: String = _ctx.person_name(pid21)
					await ui.ui_gain_toast("%s 离开队伍" % pname21, "", "队")
			return r21
		25:
			if _ctx.restart == 1:
				return interpreter.call_op(25, args, _ctx)
			var x1_25: int = _arg(args, 0, 0)
			var y1_25: int = _arg(args, 1, 0)
			var x2_25: int = _arg(args, 2, 0)
			var y2_25: int = _arg(args, 3, 0)
			_ctx.scene_x += (x2_25 - x1_25)
			_ctx.scene_y += (y2_25 - y1_25)
			if ui != null and ui.has_method("ui_cutscene_pan"):
				await ui.ui_cutscene_pan(x1_25, y1_25, x2_25, y2_25)
			return _eff_custom(25, "pan", true, "视口/镜头移动自 (%d,%d) 到 (%d,%d)" % [x1_25, y1_25, x2_25, y2_25])
		27:
			if _ctx.restart == 1:
				return interpreter.call_op(27, args, _ctx)
			var s1_27: int = _arg(args, 0, -1)
			var p1s_27: int = _arg(args, 1, 0)
			var p1e_27: int = _arg(args, 2, 0)
			if ui != null and ui.has_method("ui_cutscene_animate"):
				await ui.ui_cutscene_animate(s1_27, p1s_27, p1e_27, -1, 0, 0)
			return _eff_custom(27, "animate", true, "%s 帧动画 %d..%d" % [
				"主角" if s1_27 == -1 else "事件 #%d" % s1_27, p1s_27, p1e_27])
		30:
			if _ctx.restart == 1:
				return interpreter.call_op(30, args, _ctx)
			var x1_30: int = _arg(args, 0, 0)
			var y1_30: int = _arg(args, 1, 0)
			var x2_30: int = _arg(args, 2, 0)
			var y2_30: int = _arg(args, 3, 0)
			if ui != null and ui.has_method("ui_cutscene_walk"):
				await ui.ui_cutscene_walk(x1_30, y1_30, x2_30, y2_30)
			else:
				_ctx.base["人X1"] = int(_ctx.base.get("人X1", 0)) + x2_30 - x1_30
				_ctx.base["人Y1"] = int(_ctx.base.get("人Y1", 0)) + y2_30 - y1_30
			return _eff_custom(30, "walk", true, "主角按相对位移 (%d,%d) 行走" % [x2_30 - x1_30, y2_30 - y1_30])
		32:
			var r32: Dictionary = interpreter.call_op(32, args, _ctx)
			if _is_skipping_fx() and bool(r32.get("ok", false)) and ui != null and ui.has_method("record_skip_gain"):
				var tid32: int = _arg(args, 0, -1)
				var num32: int = _arg(args, 1, 0)
				if num32 != 0:
					var info32: Dictionary = _format_item_change(tid32, num32)
					ui.record_skip_gain(String(info32.get("text", "")), String(info32.get("icon_rel", "")), "物")
			return r32
		33:
			var r33: Dictionary = interpreter.call_op(33, args, _ctx)
			if bool(r33.get("ok", false)) and _arg(args, 2, 0) == 0:
				var pid33: int = _ctx.map_person(_arg(args, 0, 0))
				var pname33: String = _ctx.person_name(pid33)
				var wg_id: int = _arg(args, 1, 0)
				var wg_rec: Dictionary = _ctx.wugong(wg_id)
				var sname: String = str(wg_rec.get("名称", ""))
				if sname.is_empty():
					sname = "武功#%d" % wg_id
				if ui != null and ui.has_method("ui_gain_toast"):
					await ui.ui_gain_toast("%s 领悟武功【%s】" % [pname33, sname], "", "武")
			return r33
		34:
			var r34: Dictionary = interpreter.call_op(34, args, _ctx)
			var val34: int = _arg(args, 1, 0)
			if bool(r34.get("ok", false)) and val34 != 0 and ui != null and ui.has_method("ui_gain_toast"):
				var pid34: int = _ctx.map_person(_arg(args, 0, 0))
				var pname34: String = _ctx.person_name(pid34)
				await ui.ui_gain_toast("%s 资质 %+d" % [pname34, val34], "", "悟")
			return r34
		37:
			var r37: Dictionary = interpreter.call_op(37, args, _ctx)
			var val37: int = _arg(args, 0, 0)
			if bool(r37.get("ok", false)) and val37 != 0 and ui != null and ui.has_method("ui_gain_toast"):
				await ui.ui_gain_toast("品德 %+d" % val37, "", "德")
			return r37
		40:
			var r40: Dictionary = interpreter.call_op(40, args, _ctx)
			if bool(r40.get("ok", false)):
				var direction: int = int(_ctx.base.get("人方向", 0))
				# 原版 instruct_40(-1) → stands() 的 MyPic 为负，供合体装饰帧隐藏独立主角。
				_ctx.my_pic = float(direction * 7)
				if ui != null:
					if ui.has_method("ui_cutscene_face"):
						ui.ui_cutscene_face(direction)
					if ui.has_method("ui_clear_follow"):
						ui.ui_clear_follow()
			return r40
		44:
			var s1_44: int = _arg(args, 0, -1)
			var p1s_44: int = _arg(args, 1, 0)
			var p1e_44: int = _arg(args, 2, 0)
			var s2_44: int = _arg(args, 3, -1)
			var p2s_44: int = _arg(args, 4, 0)
			var p2e_44: int = _arg(args, 5, p2s_44 + (p1e_44 - p1s_44))
			if ui != null and ui.has_method("ui_cutscene_animate"):
				await ui.ui_cutscene_animate(s1_44, p1s_44, p1e_44, s2_44, p2s_44, p2e_44)
			return _eff_custom(44, "animate", true, "双对象动画：%s %d..%d 与 %s %d..%d" % [
				"主角" if s1_44 == -1 else "事件 #%d" % s1_44, p1s_44, p1e_44,
				"主角" if s2_44 == -1 else "事件 #%d" % s2_44, p2s_44, p2e_44])
		52:
			# src: 33169-33175：提示品德指数（云上传分支未接线，仅提示框）。
			var r52: Dictionary = interpreter.call_op(52, args, _ctx)
			if ui != null and ui.has_method("ui_wait"):
				await _fn_wait_key("DrawStrBoxWaitKey", ["你现在的品德指数为: %d" % _ctx.attrib(0, "品德")])
			return _wrap_op_result(52, "text", r52, false, PLANE_ENGINE)
		53:
			# src: 33176-33178：提示声望指数。
			var r53: Dictionary = interpreter.call_op(53, args, _ctx)
			if ui != null and ui.has_method("ui_wait"):
				await _fn_wait_key("DrawStrBoxWaitKey", ["你现在的声望指数为: %d" % _ctx.attrib(0, "声望")])
			return _wrap_op_result(53, "text", r53, false, PLANE_ENGINE)
		66:
			var r66_audio: Dictionary = _fn_play_midi(args)
			return _wrap_op_result(66, "music", r66_audio, false, PLANE_ENGINE)
		67:
			var r67_audio: Dictionary = _fn_play_wav_atk(args)
			return _wrap_op_result(67, "sfx", r67_audio, false, PLANE_ENGINE)
		49:
			var r49: Dictionary = interpreter.call_op(49, args, _ctx)
			# src: 33064 / 33078 / 33094 / 33117 / 33133：拒绝分支原版用 QZXS 给出红字提示。
			var d49 := String(r49.get("detail", ""))
			if d49.contains("易北组合"):
				await _ui_notice("易北组合无法转换内属")
			elif d49.contains("20 资以下强混沌状态"):
				await _ui_notice("20资以下强混沌状态无法转换内属")
			return _wrap_op_result(49, "attrib_change", r49, false, PLANE_LOGIC)
		64:
			var r64: Dictionary = await _fn_shop_menu()
			return _wrap_op_result(64, "open_shop", r64, false, String(r64.get("plane", PLANE_LOGIC)))
		62:
			# src: 33413 通关结算：验证 15 天书 + checkline(14)，呈现结局面板并返回标题
			return await _fn_ending(args)
		_:
			return interpreter.call_op(op, args, _ctx)

## 变量解析：由内到外扫作用域，未命中再试 JY.* 全局
func get_var_value(name: String) -> Dictionary:
	for i in range(_scopes.size() - 1, -1, -1):
		var sc: Dictionary = _scopes[i]
		if sc.has(name):
			return Expr.ok(sc[name])
	return get_global_value(name)

## JY.* 全局解析；未接线的名字显式失败，不回落 0
func get_global_value(name: String) -> Dictionary:
	if _ctx == null:
		return Expr.fail("事件上下文未初始化，无法解析 %s" % name)
	match name:
		"JY.Person": return Expr.ok(_ctx.persons)
		"JY.PersonNum": return Expr.ok(_ctx.persons.size())
		"JY.Wugong": return Expr.ok(_ctx.wugongs)
		"JY.Base": return Expr.ok(_ctx.base)
		"JY.Thing": return Expr.ok(_ctx.things)
		"JY.Scene": return Expr.ok(_ctx.scenes)
		"JY.SubScene": return Expr.ok(_ctx.cur_scene)
		"JY.SubSceneX": return Expr.ok(_ctx.scene_x)
		"JY.SubSceneY": return Expr.ok(_ctx.scene_y)
		"JY.GOLD": return Expr.ok(_ctx.gold)
		"JY.Status": return Expr.ok(_ctx.status)
		"JY.Darkness": return Expr.ok(_ctx.darkness)
		"JY.CurrentThing": return Expr.ok(_ctx.current_thing)
		"JY.MmapMusic": return Expr.ok(_ctx.mmap_music)
		"JY.Restart": return Expr.ok(_ctx.restart)
		"JY.SceneID": return Expr.ok(_ctx.cur_scene)
		"JY.EventID": return Expr.ok(_ctx.cur_event)
		"JY.MyPic": return Expr.ok(_ctx.my_pic)
		"JY.MeleeMode": return Expr.ok(_ctx.melee_mode)
		"GAME_MMAP": return Expr.ok(2)
		"GAME_SMAP": return Expr.ok(GAME_SMAP)
		"GAME_WMAP": return Expr.ok(GAME_WMAP)
		"GAME_END": return Expr.ok(7)
		"JY":
			# 命名空间对象：表是引用（JY.Person[3][\"品德\"] 这类写入会落回上下文），
			# 标量是取值快照（读 JY.GOLD 拿当前值；写 JY.GOLD 不会回写上下文）
			return Expr.ok({
				"Person": _ctx.persons,
				"PersonNum": _ctx.persons.size(),
				"MeleeMode": _ctx.melee_mode,
				"Wugong": _ctx.wugongs,
				"Base": _ctx.base,
				"Thing": _ctx.things,
				"Shop": _shop_quantities() if _event_id == 847 else {},
				"Scene": _ctx.scenes,
				"SubScene": _ctx.cur_scene,
				"GOLD": _ctx.gold,
				"Status": _ctx.status,
				"Darkness": _ctx.darkness,
				"CurrentThing": _ctx.current_thing,
				"MmapMusic": _ctx.mmap_music,
				"Restart": _ctx.restart,
				"SceneID": _ctx.cur_scene,
				"EventID": _ctx.cur_event,
				"MyPic": _ctx.my_pic,
			})
		"CC":
			# 原版 CC 常量表（Dream.ini 展开值）；缺键由表达式层显式判失败
			return Expr.ok(_cc_table())
		"STORY":
			# 原版 STORY 全局表：剧情旁白/对白字符串（dream_v2_zh.lua:61458-61783）
			return Expr.ok(_story_table())
	if FX_COLORS.has(name):
		return Expr.ok(FX_COLORS[name])
	return Expr.fail("变量 %s 未定义（未接线）" % name)

# ------------------------------------------------------------------ 块 / 节点

func _exec_block(nodes: Variant, depth: int) -> void:
	if not (nodes is Array):
		_note_unevaluable("语句块不是数组（%s）" % type_string(typeof(nodes)), {"t": "block"})
		return
	for node in nodes:
		if _halt or not stopped.is_empty() or _break:
			return
		if not (node is Dictionary):
			_note_unevaluable("语句不是对象（%s）" % type_string(typeof(node)), {"t": "?"})
			continue
		await _exec_node(node, depth)

func _exec_node(node: Dictionary, depth: int) -> void:
	node_count += 1
	if node_count > max_iterations * 4 + 10000:
		_halt_with("节点执行数超过安全上限（%d），疑似死循环" % node_count)
		return
	var kind := String(node.get("t", ""))
	match kind:
		"call": await _node_call(node)
		"talk": await _node_talk(node)
		"callfn": await _node_callfn(node)
		"if": await _node_if(node, depth)
		"for": await _node_for(node, depth)
		"forin": await _node_forin(node, depth)
		"while": await _node_while(node, depth)
		"repeat": await _node_repeat(node, depth)
		"break": _node_break()
		"local": await _node_local(node)
		"assign": await _node_assign(node)
		"return": await _node_return(node)
		"unsupported": _node_unsupported(node)
		_:
			_note_unevaluable("未实现的语句节点类型 \"%s\"" % kind, node)

## instruct_N(...) 语句：参数任一无法求值则整条不执行（不拿 0 顶上）
func _node_call(node: Dictionary) -> void:
	var op := int(node.get("op", -1))
	var name := "instruct_%d" % op
	var ar: Dictionary = await _eval_args(node.get("args", []), name)
	if not bool(ar.get("ok", false)):
		_note_unevaluable(String(ar.get("why", "")), node)
		return
	var eff: Dictionary = await call_op(op, ar.get("args", []))
	effects.append(eff)
	_add_trace("call", name, bool(eff.get("ok", false)),
		String(eff.get("detail", "")), String(eff.get("todo", "")))

## 内联对白：文本必须留痕（渲染未接就标需引擎，绝不丢文本）
func _node_talk(node: Dictionary) -> void:
	var text := String(node.get("text", ""))
	if _skip_say == 1:
		_add_trace("talk", "say", true, "SkipSay=1，跳过对白：%s" % text, "")
		return
	var notes: Array[String] = []
	var pid: int = await _opt_int(node.get("pid"), 0, "pid", notes)
	if node.get("fn") == "TalkEx" and (pid in [244, 245, 246, 247, 248, 259]):
		pid = 0
	var flag: int = await _opt_int(node.get("flag"), -1, "flag", notes)
	var ishead: int = await _opt_int(node.get("ishead"), 0, "ishead", notes)
	var speaker := ""
	# name_explicit：事件是否显式传了名字（原版 say 的 name 参数为 nil 时才走缺省名牌规则）。
	var name_explicit := false
	if node.has("name") and node.get("name") != null:
		name_explicit = true
		var nr: Dictionary = await _eval(node.get("name"))
		if bool(nr.get("ok", false)) and nr.get("value") != null:
			speaker = str(nr.get("value"))
		else:
			notes.append("name 无法求值：%s" % String(nr.get("why", "")))
			name_explicit = false
	if not name_explicit and pid > 0:
		speaker = _ctx.person_name(pid)
	if flag < 0:
		flag = 1 if pid == 0 else 0
	text = _story_address(text, pid, flag)
	talk_lines.append({
		"text": text, "pid": pid, "flag": flag, "name": speaker,
		"name_explicit": name_explicit, "fn": String(node.get("fn", "say")),
		"ishead": ishead, "notes": notes,
	})
	await _ui_talk(talk_lines[talk_lines.size() - 1])
	var detail := "对白：%s" % text
	if not speaker.is_empty():
		detail = "%s：%s" % [speaker, text]
	if not notes.is_empty():
		detail += "（%s）" % "；".join(notes)
	_add_trace("talk", "say", true, detail, "对白渲染（对白框 / 头像）需引擎层；文本已取得")
	effects.append({
		"op": 1, "kind": "talk", "ok": false, "detail": detail,
		"todo": "对白渲染需引擎层（文本已取得）", "todo_user": EventInterpreter.TODO_USER,
		"src": int(EventOpcodes.spec(1).get("src", 0)), "text": text, "plane": PLANE_ENGINE,
	})

## 具名函数调用：已知函数映射到现有能力，未知函数名显式标记
func _node_callfn(node: Dictionary) -> void:
	var fname := String(node.get("name", ""))
	var ar: Dictionary = await _eval_args(node.get("args", []), fname)
	if not bool(ar.get("ok", false)):
		_note_unevaluable(String(ar.get("why", "")), node)
		return
	await call_fn(fname, ar.get("args", []))

## 具名函数调用入口：语句（callfn 节点）与表达式（{"e":"call","name":"WarMain"}）共用
## 同一张映射表、同一份执行记录，避免两条路径行为漂移。
func call_fn(fname: String, args: Array) -> Dictionary:
	var res: Dictionary = await _call_fn(fname, args)
	var ok := bool(res.get("ok", false))
	var plane := String(res.get("plane", PLANE_UNWIRED))
	var note := String(res.get("note", ""))
	var detail := String(res.get("detail", ""))
	if not note.is_empty():
		detail += "〔%s〕%s" % [_plane_label(plane), note]
	_add_trace("callfn", fname, ok, detail, "" if ok else note)
	effects.append({
		"op": -1, "kind": "callfn", "ok": ok, "detail": "%s → %s" % [fname, detail],
		"todo": "" if ok else note, "todo_user": "" if ok else EventInterpreter.TODO_USER,
		"src": 0, "plane": plane, "returned": res.get("value"),
	})
	return res

func _node_if(node: Dictionary, depth: int) -> void:
	var label := "if %s" % Expr.to_text(node.get("cond"))
	var cond: Dictionary = await _eval(node.get("cond"))
	if not bool(cond.get("ok", false)):
		_note_unevaluable("if 条件无法求值，两个分支都未执行：%s" % String(cond.get("why", "")), node)
		_add_trace("if", label, false, "条件无法求值，两个分支都未执行", String(cond.get("why", "")))
		return
	var enter_then := Expr.truthy(cond.get("value"))
	var branch := "then" if enter_then else "else"
	var body: Variant = node.get("then" if enter_then else "else", [])
	_add_trace("if", label, true, "条件为%s，进入 %s 分支" % ["真" if enter_then else "假", branch])
	if depth >= max_depth:
		_halt_with("控制流嵌套超过 %d 层" % max_depth)
		return
	_scopes.append({})
	await _exec_block(body, depth + 1)
	_scopes.pop_back()

func _node_for(node: Dictionary, depth: int) -> void:
	var var_name := String(node.get("var", "i"))
	var label := "for %s = %s to %s step %s" % [
		var_name, Expr.to_text(node.get("from")),
		Expr.to_text(node.get("to")), Expr.to_text(node.get("step")),
	]
	var from_r: Dictionary = await _eval(node.get("from"))
	var to_r: Dictionary = await _eval(node.get("to"))
	if not bool(from_r.get("ok", false)) or not bool(to_r.get("ok", false)):
		var why := String(from_r.get("why", "")) if not bool(from_r.get("ok", false)) else String(to_r.get("why", ""))
		_note_unevaluable("for 边界无法求值，循环未执行：%s" % why, node)
		_add_trace("for", label, false, "边界无法求值，循环未执行", why)
		return
	var step_v := 1
	if node.has("step") and node.get("step") != null:
		var step_r: Dictionary = await _eval(node.get("step"))
		if not bool(step_r.get("ok", false)) or not Expr.is_number(step_r.get("value")):
			var why2 := String(step_r.get("why", "")) if not bool(step_r.get("ok", false)) else "步长不是数字"
			_note_unevaluable("for 步长无法求值，循环未执行：%s" % why2, node)
			_add_trace("for", label, false, "步长无法求值，循环未执行", why2)
			return
		step_v = int(step_r.get("value"))
	if step_v == 0:
		_halt_with("for 步长为 0（%s）" % label)
		return
	var from_v := int(from_r.get("value"))
	var to_v := int(to_r.get("value"))
	if depth >= max_depth:
		_halt_with("控制流嵌套超过 %d 层" % max_depth)
		return
	var loop_scope: Dictionary = {}
	_scopes.append(loop_scope)
	var i := from_v
	var guard := 0
	while (step_v > 0 and i <= to_v) or (step_v < 0 and i >= to_v):
		if _halt or not stopped.is_empty():
			_scopes.pop_back()
			return
		loop_scope[var_name] = i
		iterations += 1
		guard += 1
		if guard > max_iterations:
			_scopes.pop_back()
			_halt_with("for 循环超过迭代上限 %d（%s）" % [max_iterations, label])
			return
		_scopes.append({})
		await _exec_block(node.get("body", []), depth + 1)
		_scopes.pop_back()
		if _break:
			_break = false
			break
		i += step_v
	_scopes.pop_back()
	_add_trace("for", label, true, "循环 %d 轮" % guard)

func _node_forin(node: Dictionary, depth: int) -> void:
	var names: Array[String] = []
	var raw_vars: Variant = node.get("vars", [])
	if raw_vars is Array:
		for v in raw_vars:
			names.append(str(v))
	var label := "forin %s in %s" % [", ".join(names), Expr.to_text(node.get("iter"))]
	var iter_r: Dictionary = await _eval(node.get("iter"))
	if not bool(iter_r.get("ok", false)):
		var why := String(iter_r.get("why", ""))
		_note_unevaluable("forin 迭代对象无法求值，循环未执行：%s" % why, node)
		_add_trace("forin", label, false, "迭代对象无法求值，循环未执行", why)
		return
	var iter_v: Variant = iter_r.get("value")
	if not (iter_v is Dictionary) and not (iter_v is Array):
		_note_unevaluable("forin 迭代对象不是表（%s），循环未执行" % type_string(typeof(iter_v)), node)
		_add_trace("forin", label, false, "迭代对象不是表")
		return
	if depth >= max_depth:
		_halt_with("控制流嵌套超过 %d 层" % max_depth)
		return
	var loop_scope: Dictionary = {}
	_scopes.append(loop_scope)
	var guard := 0
	if iter_v is Dictionary:
		var d: Dictionary = iter_v
		for k in d.keys():
			if _halt or not stopped.is_empty():
				break
			guard = await _forin_step(node, depth, names, k, d[k], loop_scope, guard, label)
			if _break:
				_break = false
				break
	else:
		var arr: Array = iter_v
		for idx in arr.size():
			if _halt or not stopped.is_empty():
				break
			# 数组走 ipairs 口径：下标从 1 起
			guard = await _forin_step(node, depth, names, idx + 1, arr[idx], loop_scope, guard, label)
			if _break:
				_break = false
				break
	_scopes.pop_back()
	_add_trace("forin", label, stopped.is_empty(), "迭代 %d 项" % guard)

## forin 单步：写控制变量 + 执行 body，返回累计次数（超限时置 stopped）
func _forin_step(node: Dictionary, depth: int, names: Array[String], key: Variant,
		value: Variant, loop_scope: Dictionary, guard: int, label: String) -> int:
	if names.size() > 0:
		loop_scope[names[0]] = key
	if names.size() > 1:
		loop_scope[names[1]] = value
	iterations += 1
	guard += 1
	if guard > max_iterations:
		_halt_with("forin 超过迭代上限 %d（%s）" % [max_iterations, label])
		return guard
	_scopes.append({})
	await _exec_block(node.get("body", []), depth + 1)
	_scopes.pop_back()
	return guard

func _node_while(node: Dictionary, depth: int) -> void:
	var label := "while %s" % Expr.to_text(node.get("cond"))
	if depth >= max_depth:
		_halt_with("控制流嵌套超过 %d 层" % max_depth)
		return
	var guard := 0
	while true:
		if _halt or not stopped.is_empty():
			return
		var cond: Dictionary = await _eval(node.get("cond"))
		if not bool(cond.get("ok", false)):
			var why := String(cond.get("why", ""))
			_note_unevaluable("while 条件无法求值，循环停止：%s" % why, node)
			_halt_with("while 条件无法求值（%s），无法判定终止条件" % why)
			return
		if not Expr.truthy(cond.get("value")):
			break
		iterations += 1
		guard += 1
		if guard > max_iterations:
			_halt_with("while 循环超过迭代上限 %d（%s）" % [max_iterations, label])
			return
		_scopes.append({})
		await _exec_block(node.get("body", []), depth + 1)
		_scopes.pop_back()
		if _break:
			_break = false
			break
	_add_trace("while", label, true, "循环 %d 轮" % guard)

## repeat ... until cond：先执行体，再判条件；条件为真退出（Lua 语义）
func _node_repeat(node: Dictionary, depth: int) -> void:
	var label := "repeat ... until %s" % Expr.to_text(node.get("cond"))
	if depth >= max_depth:
		_halt_with("控制流嵌套超过 %d 层" % max_depth)
		return
	var guard := 0
	while true:
		if _halt or not stopped.is_empty():
			return
		iterations += 1
		guard += 1
		if guard > max_iterations:
			_halt_with("repeat 循环超过迭代上限 %d（%s）" % [max_iterations, label])
			return
		_scopes.append({})
		await _exec_block(node.get("body", []), depth + 1)
		if _halt or not stopped.is_empty():
			_scopes.pop_back()
			return
		if _break:
			_break = false
			_scopes.pop_back()
			break
		# Lua 的 until 条件在循环体作用域内求值（local 变量可见）；先判条件再弹作用域。
		var cond: Dictionary = await _eval(node.get("cond"))
		_scopes.pop_back()
		if not bool(cond.get("ok", false)):
			var why := String(cond.get("why", ""))
			_note_unevaluable("repeat 终止条件无法求值，循环停止：%s" % why, node)
			_halt_with("repeat 条件无法求值（%s），无法判定终止条件" % why)
			return
		if Expr.truthy(cond.get("value")):
			break
	_add_trace("repeat", label, true, "循环 %d 轮" % guard)

func _node_break() -> void:
	_break = true
	_add_trace("break", "break", true, "跳出当前循环")

func _node_local(node: Dictionary) -> void:
	var name := String(node.get("name", ""))
	var value_expr: Variant = node.get("value")
	# 多返回值：{"e":"callret","of":"<首个局部变量>","index":N}（转写器对 local a, b = f() 的建模）
	if value_expr is Dictionary and String((value_expr as Dictionary).get("e", "")) == "callret":
		var cr: Dictionary = value_expr
		var of := String(cr.get("of", ""))
		var idx := int(cr.get("index", 1))
		var vals: Variant = _call_returns.get(of, null)
		if vals == null:
			_note_unevaluable("local %s 取 %s 的第 %d 个返回值，但该调用没有多返回值记录" % [name, of, idx + 1], node)
		if _scopes.is_empty():
			_note_unevaluable("local %s 没有可写作用域" % name, node)
			return
		var picked: Variant = null
		if vals is Array and idx < (vals as Array).size():
			picked = (vals as Array)[idx]
		_scopes[_scopes.size() - 1][name] = picked
		_add_trace("local", "local %s" % name, true,
			"= %s（%s 的第 %d 个返回值）" % [_value_text(picked), of, idx + 1])
		return
	# 具名函数调用：直接走 call_fn，保留多返回值（values）供 callret 取用
	if value_expr is Dictionary and String((value_expr as Dictionary).get("e", "")) == "call":
		var cn: Dictionary = value_expr
		var fname := String(cn.get("name", ""))
		if not fname.begins_with("instruct_"):
			var ar: Dictionary = await _eval_args(cn.get("args", []), fname)
			if not bool(ar.get("ok", false)):
				_note_unevaluable("local %s 的值无法求值，变量未定义：%s" % [name, String(ar.get("why", ""))], node)
				return
			var cres: Dictionary = await call_fn(fname, ar.get("args", []))
			if not bool(cres.get("ok", false)):
				_note_unevaluable("local %s 的值无法求值，变量未定义：%s" % [
					name, String(cres.get("note", cres.get("detail", "")))], node)
				return
			if _scopes.is_empty():
				_note_unevaluable("local %s 没有可写作用域" % name, node)
				return
			_scopes[_scopes.size() - 1][name] = cres.get("value")
			var multi: Variant = cres.get("values", null)
			if multi is Array:
				_call_returns[name] = multi
			_add_trace("local", "local %s" % name, true, "= %s" % _value_text(cres.get("value")))
			return
	var r: Dictionary = await _eval_opt(value_expr)
	if not bool(r.get("ok", false)):
		_note_unevaluable("local %s 的值无法求值，变量未定义：%s" % [name, String(r.get("why", ""))], node)
		return
	if _scopes.is_empty():
		_note_unevaluable("local %s 没有可写作用域" % name, node)
		return
	_scopes[_scopes.size() - 1][name] = r.get("value")
	_add_trace("local", "local %s" % name, true, "= %s" % _value_text(r.get("value")))

func _node_assign(node: Dictionary) -> void:
	var target: Variant = node.get("target")
	var label := "assign %s = %s" % [Expr.to_text(target), Expr.to_text(node.get("value"))]
	var val: Dictionary = await _eval_opt(node.get("value"))
	if not bool(val.get("ok", false)):
		_note_unevaluable("assign 右值无法求值：%s" % String(val.get("why", "")), node)
		return
	if not (target is Dictionary):
		_note_unevaluable("assign 目标不是表达式（%s）" % type_string(typeof(target)), node)
		_add_trace("assign", label, false, "目标不是表达式")
		return
	var t: Dictionary = target
	var tag := String(t.get("e", ""))
	var why := ""
	var to: Variant = val.get("value")
	if tag == "var":
		why = _assign_var(String(t.get("name", "")), to)
	elif tag == "index":
		var base_r: Dictionary = await _eval(t.get("base"))
		var key_r: Dictionary = await _eval(t.get("key"))
		if not bool(base_r.get("ok", false)) or not bool(key_r.get("ok", false)):
			why = "assign 目标的基对象 / 键无法求值"
		else:
			why = _assign_place(base_r.get("value"), key_r.get("value"), to)
	elif tag == "field":
		var base_r2: Dictionary = await _eval(t.get("base"))
		if not bool(base_r2.get("ok", false)):
			why = "assign 目标的基对象无法求值"
		else:
			# JY.X 标量：JY 求值给的是取值快照，写入必须回落到 _ctx 的真实字段
			var base_expr: Variant = t.get("base")
			if base_expr is Dictionary and String((base_expr as Dictionary).get("e", "")) == "var" \
					and String((base_expr as Dictionary).get("name", "")) == "JY":
				why = _assign_global_scalar(String(t.get("name", "")), to)
			else:
				why = _assign_place(base_r2.get("value"), String(t.get("name", "")), to)
	else:
		why = "assign 目标类型 \"%s\" 不可写" % tag
	if why.is_empty():
		_add_trace("assign", label, true, "已写入 %s" % _value_text(to))
	else:
		_note_unevaluable(why, node)
		_add_trace("assign", label, false, why)

## 变量写入：命中最近一层就写该层；都没有则写栈顶（对应 Lua 的全局赋值）
func _assign_var(name: String, value: Variant) -> String:
	if name.is_empty():
		return "assign 变量名为空"
	for i in range(_scopes.size() - 1, -1, -1):
		var sc: Dictionary = _scopes[i]
		if sc.has(name):
			sc[name] = value
			return ""
	if _scopes.is_empty():
		return "当前没有作用域，无法写入 %s" % name
	_scopes[_scopes.size() - 1][name] = value
	return ""

## 表 / 数组元素写入；不可写时返回原因
func _assign_place(base: Variant, key: Variant, value: Variant) -> String:
	if base is Dictionary:
		var d: Dictionary = base
		d[key] = value
		# 剧情 Lua 的 JY.Person[0] 直接赋值同样需要同步主角状态。
		# 保留原始表值，只同步已支持的数值属性，不对 Lua 的直接赋值夹取。
		if key is String and Expr.is_number(value) and _ctx != null and is_same(d, _ctx.person(0)):
			_ctx._mirror_to_game_state(String(key), int(value))
		return ""
	if base is Array:
		if not Expr.is_number(key):
			return "数组下标不是数字（%s）" % type_string(typeof(key))
		var idx := int(key)
		var arr: Array = base
		if idx < 0 or idx >= arr.size():
			return "数组下标 %d 越界（长度 %d）" % [idx, arr.size()]
		arr[idx] = value
		return ""
	return "目标 %s 不可写" % type_string(typeof(base))

## JY.<标量> 赋值：回写 EventContext 真实字段。JY.SubScene 写入即请求跳转（原版立刻 Init_SMap，
## 重制版延后到事件体执行完，由探索层切图）。JY.Base/Person/Thing/Scene 是表引用，不走这里。
func _assign_global_scalar(name: String, value: Variant) -> String:
	match name:
		"SubScene":
			if not Expr.is_number(value):
				return "JY.SubScene 赋值不是数字（%s）" % type_string(typeof(value))
			_ctx.cur_scene = int(value)
			if _ctx.cur_scene >= 0:
				_request_jump("JY.SubScene")
			return ""
		"MeleeMode":
			_ctx.melee_mode = _arg_int_value(value)
			return ""
		"SubSceneX":
			_ctx.scene_x = _arg_int_value(value)
			return ""
		"SubSceneY":
			_ctx.scene_y = _arg_int_value(value)
			return ""
		"GOLD":
			_ctx.gold = _arg_int_value(value)
			return ""
		"Status":
			_ctx.status = _arg_int_value(value)
			return ""
		"Darkness":
			_ctx.darkness = _arg_int_value(value)
			return ""
		"CurrentThing":
			_ctx.current_thing = _arg_int_value(value)
			return ""
		"MmapMusic":
			_ctx.mmap_music = _arg_int_value(value)
			return ""
		"Restart":
			_ctx.restart = _arg_int_value(value)
			return ""
		"SceneID":
			_ctx.cur_scene = _arg_int_value(value)
			return ""
		"EventID":
			_ctx.cur_event = _arg_int_value(value)
			return ""
		"MyPic":
			_ctx.my_pic = float(_arg_int_value(value))
			if ui != null and ui.has_method("ui_cutscene_player_visible"):
				ui.ui_cutscene_player_visible(_ctx.my_pic >= 0.0)
			return ""
	return "JY.%s 标量写入未接线" % name

func _arg_int_value(v: Variant) -> int:
	if v is bool:
		return 1 if v else 0
	if v is int or v is float:
		return int(v)
	return 0

## return 终止整个事件体（不只是当前块）
func _node_return(node: Dictionary) -> void:
	has_returned = true
	if node.has("value") and node.get("value") != null:
		var r: Dictionary = await _eval(node.get("value"))
		if bool(r.get("ok", false)):
			return_value = r.get("value")
			_add_trace("return", "return", true, "返回 %s" % _value_text(return_value))
		else:
			_note_unevaluable("return 表达式无法求值：%s" % String(r.get("why", "")), node)
			_add_trace("return", "return", false, "返回值无法求值，按无返回值处理")
	else:
		_add_trace("return", "return", true, "无返回值")
	_halt = true

func _node_unsupported(node: Dictionary) -> void:
	var code := String(node.get("code", ""))
	var reason := String(node.get("reason", ""))
	unsupported.append("%s ← %s" % [code, reason])
	_add_trace("unsupported", "unsupported", false, code, reason)
	effects.append({
		"op": -1, "kind": "unsupported", "ok": false, "detail": code,
		"todo": reason, "todo_user": EventInterpreter.TODO_USER, "src": 0, "plane": PLANE_UNWIRED,
	})

# ------------------------------------------------------------------ callfn 映射

## 具名函数：能接的接上（D/S 取写、背包查询、嵌套事件、对白），接不上的写明缺口
func _call_fn(fname: String, args: Array) -> Dictionary:
	match fname:
		"GetD":
			var sc := _arg(args, 0, -2)
			var eid := _arg(args, 1, -2)
			var fld := _arg(args, 2, 0)
			var v := _ctx.get_d(sc, eid, fld)
			return _fn_ok("GetD(%d,%d,%d) = %d" % [sc, eid, fld, v], v)
		"SetD":
			var sc2 := _arg(args, 0, -2)
			var eid2 := _arg(args, 1, -2)
			var fld2 := _arg(args, 2, 0)
			var v2 := _arg(args, 3, 0)
			_ctx.set_d(sc2, eid2, fld2, v2)
			return _fn_ok("SetD(%d,%d,%d, %d)" % [sc2, eid2, fld2, v2], null)
		"GetS":
			var sc3 := _arg(args, 0, -2)
			var gx := _arg(args, 1, 0)
			var gy := _arg(args, 2, 0)
			var lv := _arg(args, 3, 0)
			var gv := _ctx.get_s(sc3, gx, gy, lv)
			return _fn_ok("GetS(%d,%d,%d,%d) = %d" % [sc3, gx, gy, lv, gv], gv)
		"SetS":
			var sc4 := _arg(args, 0, -2)
			var gx2 := _arg(args, 1, 0)
			var gy2 := _arg(args, 2, 0)
			var lv2 := _arg(args, 3, 0)
			var gv2 := _arg(args, 4, 0)
			_ctx.set_s(sc4, gx2, gy2, lv2, gv2)
			if ui != null and ui.has_method("ui_cutscene_set_grid"):
				ui.ui_cutscene_set_grid(sc4, gx2, gy2, lv2, gv2)
			return _fn_ok("SetS(%d,%d,%d,%d, %d)" % [sc4, gx2, gy2, lv2, gv2], null)
		"GetItemNum":
			var tid := _arg(args, 0, -1)
			var slot := _ctx.bag_slot_of(tid)
			var n := _ctx.bag_count_at(slot) if slot > 0 else 0
			return _fn_ok("GetItemNum(%d) = %d" % [tid, n], n)
		"ExistItem", "HasItem":
			var tid2 := _arg(args, 0, -1)
			var has := _ctx.has_item(tid2)
			return _fn_ok("%s(%d) = %s" % [fname, tid2, "true" if has else "false"], has)
		"say", "Talk", "TalkEx":
			return await _fn_say(args, fname)
		"Cls":
			# src: dream_v2_zh.lua:31326 Cls(x1,y1,x2,y2)
			return _fn_cls(args)
		"CallCEvent":
			return await _fn_call_event(_arg(args, 0, -1))
		"WarMain", "TryBattle":
			await _flush_skip_before_battle()
			return await EventBattleBridgeScript.handle(self, fname, args)
		"LianGong":
			var lx := _arg(args, 0, 0)
			if not _ctx.persons.has(608):
				return _fn_fail(PLANE_LOGIC, "LianGong(%d)" % lx, "练功木桩人物 #608 数据缺失")
			await _flush_skip_before_battle()
			_ctx.set_attrib(608, "内力性质", lx)
			var battle: Dictionary = await EventBattleBridgeScript.handle(self, "instruct_6", [226, 8, 0, 1])
			_ctx.set_attrib(608, "内力性质", 0)
			await _fn_turn_light([])
			if not bool(battle.get("ok", false)):
				return battle
			return _fn_ok("LianGong(%d)：木桩战斗完成" % lx, battle.get("value"), PLANE_LOGIC, String(battle.get("note", "")))
		"ShowMenu":
			return await _fn_show_menu(args)
		"ShopMenu":
			return await _fn_shop_menu()
		"SelectWindow":
			# 原版 Lua 全库没有 SelectWindow 函数（事件程序 0 次调用）
			return _fn_fail(PLANE_UNWIRED, "SelectWindow", "原版 Lua 无此函数（全库未定义）")
		"UseThing":
			# src: dream_v2_zh.lua:26752 UseThing(id) → DefaultUseThing → UseThing_Type0..4
			var ut_id := _arg(args, 0, -1)
			var ut_mod := UseThingScript.new(_ctx, self)
			var ut_r: Dictionary = await ut_mod.use(ut_id)
			if bool(ut_r.get("ok", false)):
				return _fn_ok("UseThing(%d) → %s" % [ut_id, str(ut_r.get("value"))], ut_r.get("value"),
					PLANE_LOGIC, String(ut_r.get("note", "")))
			return _fn_fail(PLANE_UNWIRED, "UseThing(%d)" % ut_id, String(ut_r.get("note", "")))
		"ShowSlow":
			# src: dream_v2_zh.lua:48105 ShowSlow(a,b) → lib.ShowSlow(a,b)
			return await _fn_show_slow(args)
		"DrawSMap", "LoadSMap", "LoadFight", "LoadWalk":
			return _fn_fail(PLANE_ENGINE, fname, "地图 / 贴图层未接线")
		"PlayMIDI":
			# src: dream_v2_zh.lua:23844
			return _fn_play_midi(args)
		"PlayWavAtk":
			# src: dream_v2_zh.lua:23865
			return _fn_play_wav_atk(args)
		"PlayWav":
			# 原版 Lua 源码里没有 PlayWav 函数（只有 PlayWavAtk / PlayWavWugong / PlayWavE），无法确认语义
			return _fn_fail(PLANE_UNWIRED, "PlayWav(%s)" % _value_text(args[0] if not args.is_empty() else null),
				"原版 Lua 无 PlayWav（只有 PlayWavAtk / PlayWavWugong / PlayWavE），语义未确认")
		"ClearFollow":
			if ui != null and ui.has_method("ui_clear_follow"):
				ui.ui_clear_follow()
			return _fn_ok("ClearFollow", null, PLANE_ENGINE)
		"AllPersonExit", "LoadRecord", "SaveRecord", "Menu_Restart":
			return _fn_fail(PLANE_UNWIRED, fname, "存档 / 菜单 / 跟随队列未接线")
		"stands":
			# src: dream_v2_zh.lua:48101：JY.MyCurrentPic = 0；JY.MyPic = 人方向 * 7 + MyCurrentPic
			_ctx.my_pic = float(int(_ctx.base.get("人方向", 0)) * 7)
			if ui != null and ui.has_method("ui_cutscene_player_visible"):
				ui.ui_cutscene_player_visible(true)
			return _fn_ok("stands()：MyPic = %d（人方向 %d）" % [int(_ctx.my_pic), int(_ctx.base.get("人方向", 0))],
				null, PLANE_ENGINE, "站立图帧号；地图层据此重绘主角")
		# —— 真实验据里出现的具名函数：能接的接上 ——
		"inbag":
			var ib_t := _arg(args, 0, -1)
			var ib_v := bool(_instruct_value(18, [ib_t]))
			return _fn_ok("inbag(%d) = %s" % [ib_t, "true" if ib_v else "false"], ib_v)
		"inteam":
			var it_p := _arg(args, 0, -1)
			var it_v := bool(_instruct_value(16, [it_p]))
			return _fn_ok("inteam(%d) = %s" % [it_p, "true" if it_v else "false"], it_v)
		"ExistKf":
			var ek_pid := _ctx.map_person(_arg(args, 0, -1))
			var ek_wg := _arg(args, 1, -1)
			var ek_pos := _arg(args, 2, -1)
			var ek_from := 1
			var ek_to := EventContext.KF_NUM
			if ek_pos > 0:
				ek_from = ek_pos
				ek_to = ek_pos
			var ek_found := false
			for ek_i in range(ek_from, ek_to + 1):
				if _ctx.attrib(ek_pid, "武功%d" % ek_i) == ek_wg:
					ek_found = true
					break
			return _fn_ok("ExistKf(%d,%d,%d) = %s" % [ek_pid, ek_wg, ek_pos, "true" if ek_found else "false"], ek_found)
		"InArray":
			var ia_v: Variant = args[0] if args.size() > 0 else null
			var ia_t: Variant = args[1] if args.size() > 1 else null
			if ia_t is Array:
				var ia_hit := false
				var ia_arr: Array = ia_t
				for ia_one in ia_arr:
					if Expr.equal_to(ia_one, ia_v):
						ia_hit = true
						break
				return _fn_ok("InArray(…，数组[%d]) = %s" % [ia_arr.size(), "true" if ia_hit else "false"], ia_hit)
			if ia_t is Dictionary:
				# src: 36460-36466：InArray 遍历的是 pairs 的 value，而非 table 的 key。
				var ia_has := false
				for ia_val in (ia_t as Dictionary).values():
					if Expr.equal_to(ia_val, ia_v):
						ia_has = true
						break
				return _fn_ok("InArray(…) = %s" % ("true" if ia_has else "false"), ia_has)
			return _fn_fail(PLANE_UNWIRED, "InArray", "第二个参数不是表，未接线")
		# SetPersonKF / AddPersonAttrib：剧情授技与属性写入。
		"SetPersonKF":
			return await _fn_set_person_kf(args)
		"AddPersonAttrib", "Add_Attrib", "add_deffense":
			var aa_pid := _arg(args, 0, -1)
			var aa_key := "防御力" if fname == "add_deffense" else _arg_text(args, 1)
			var aa_val := _arg(args, 1 if fname == "add_deffense" else 2, 0)
			if aa_key.is_empty():
				return _fn_fail(PLANE_UNWIRED, "%s(%d, ?, %d)" % [fname, aa_pid, aa_val], "属性名缺失")
			# AddPersonAttrib 使用实际人物号；另外两个原版包装函数才映射畅想。
			var aa_target := aa_pid if fname == "AddPersonAttrib" else _ctx.map_person(aa_pid)
			var aa_delta := _ctx.add_person_attrib(aa_target, aa_key, aa_val)
			return _fn_ok("%s(%d, %s, %+d) → 现为 %d" % [
				fname, aa_pid, aa_key, aa_delta, _ctx.attrib(aa_target, aa_key)], aa_delta, PLANE_LOGIC)
		"SetTianNei":
			var st_pid := _ctx.map_person(_arg(args, 0, -1))
			var st_kf := _arg(args, 1, 0)
			_ctx.set_attrib(st_pid, "天赋内功", st_kf)
			return _fn_ok("SetTianNei(%d, %d)：人物 #%d 天赋内功 = %d" % [_arg(args, 0, -1), st_kf, st_pid, st_kf], null, PLANE_LOGIC,
				"派生属性重算未接线")
		# —— 语义已对照原版 Lua 的具名函数（各条注明 src 行号）——
		"JoinTeam":
			# src: dream_v2_zh.lua:31658 → instruct_10（入队 + 携带物品转入背包，走完整 UI/跳过提示通道）
			var jt_pid := _arg(args, 0, -1)
			var jt_eff: Dictionary = await call_op(10, [jt_pid])
			return _fn_ok("JoinTeam(%d) → instruct_10：%s" % [jt_pid, String(jt_eff.get("detail", ""))], null,
				PLANE_LOGIC, String(jt_eff.get("todo", "")))
		"TurnLight":
			# src: dream_v2_zh.lua:31881：Restart==1 返回；delay=flag or 20; Cls; Darkness=0; ShowSlow(delay,0); GetKey
			return await _fn_turn_light(args)
		"TurnDark":
			# src: dream_v2_zh.lua:31898：Restart==1 返回；delay=flag or 20; ShowSlow(delay,1); Darkness=1
			return await _fn_turn_dark(args)
		"SetKFLV":
			# src: dream_v2_zh.lua:182931：遍历 0..PersonNum-1、i=1..KfNum；武功i==kf 且等级为 990/900 时 += lv
			var kv_kf := _arg(args, 0, 0)
			var kv_lv := _arg(args, 1, 0)
			var kv_hits := 0
			for kv_id in _ctx.persons.keys():
				for kv_i in range(1, EventContext.KF_NUM + 1):
					if _ctx.attrib(int(kv_id), "武功%d" % kv_i) == kv_kf:
						var kv_cur := _ctx.attrib(int(kv_id), "武功等级%d" % kv_i)
						if kv_cur == 990 or kv_cur == 900:
							_ctx.set_attrib(int(kv_id), "武功等级%d" % kv_i, kv_cur + kv_lv)
							kv_hits += 1
			return _fn_ok("SetKFLV(%d, %d)：调整 %d 个 900/990 级武功等级" % [kv_kf, kv_lv, kv_hits], null,
				PLANE_LOGIC, "只遍历已载入 JY.Person 的人物")
		"kungfu_knowledge":
			# src: dream_v2_zh.lua:48630：id==畅想 时落到 0 号；武学常识 += value
			var kk_pid := _ctx.map_person(_arg(args, 0, -1))
			var kk_val := _arg(args, 1, 0)
			var kk_now := _ctx.attrib(kk_pid, "武学常识") + kk_val
			_ctx.set_attrib(kk_pid, "武学常识", kk_now)
			return _fn_ok("kungfu_knowledge(%d, %+d)：人物 #%d 武学常识 = %d" % [_arg(args, 0, -1), kk_val, kk_pid, kk_now], null)
		"SetTianWai":
			# src: dream_v2_zh.lua:51319：天赋外功{x} = wugongid
			var tw_pid := _ctx.map_person(_arg(args, 0, -1))
			var tw_x := _arg(args, 1, 0)
			var tw_kf := _arg(args, 2, 0)
			_ctx.set_attrib(tw_pid, "天赋外功%d" % tw_x, tw_kf)
			return _fn_ok("SetTianWai(%d, %d, %d)：人物 #%d 天赋外功%d = %d" % [
				_arg(args, 0, -1), tw_x, tw_kf, tw_pid, tw_x, tw_kf], null)
		"SetTianQing":
			# src: dream_v2_zh.lua:51329：天赋轻功 = wugongid
			var tq_pid := _ctx.map_person(_arg(args, 0, -1))
			var tq_kf := _arg(args, 1, 0)
			_ctx.set_attrib(tq_pid, "天赋轻功", tq_kf)
			return _fn_ok("SetTianQing(%d, %d)：人物 #%d 天赋轻功 = %d" % [_arg(args, 0, -1), tq_kf, tq_pid, tq_kf], null)
		"SetHuBo":
			# src: dream_v2_zh.lua:51334：左右互搏 = 1
			var hb_pid := _ctx.map_person(_arg(args, 0, -1))
			_ctx.set_attrib(hb_pid, "左右互搏", 1)
			return _fn_ok("SetHuBo(%d)：人物 #%d 左右互搏 = 1" % [_arg(args, 0, -1), hb_pid], null)
		"position":
			# src: dream_v2_zh.lua:32937：人X1=x、人Y1=y、视口归零；flag 非空时 instruct_40(flag)
			var po_x := _arg(args, 0, 0)
			var po_y := _arg(args, 1, 0)
			_ctx.base["人X1"] = po_x
			_ctx.base["人Y1"] = po_y
			_ctx.scene_x = 0
			_ctx.scene_y = 0
			if ui != null and ui.has_method("ui_cutscene_teleport"):
				ui.ui_cutscene_teleport(po_x, po_y)
			var po_tail := ""
			if args.size() >= 3 and args[2] != null:
				var po_eff: Dictionary = await call_op(40, [args[2]])
				po_tail = "；朝向 → %s" % String(po_eff.get("detail", ""))
			return _fn_ok("position(%d, %d)：人X1/人Y1 已置，视口归零%s" % [po_x, po_y, po_tail], null,
				PLANE_ENGINE, "角色与视口绘制需地图渲染层")
		"direction":
			# src: dream_v2_zh.lua:32946：instruct_40(flag)
			var dr_flag: Variant = args[0] if not args.is_empty() else 0
			var dr_eff: Dictionary = await call_op(40, [dr_flag])
			return _fn_ok("direction(%s) → instruct_40：%s" % [str(dr_flag), String(dr_eff.get("detail", ""))],
				null, PLANE_LOGIC, String(dr_eff.get("todo", "")))
		"SetForge":
			# src: dream_v2_zh.lua:35619：flag 1..4 时 SetS(88, 51, flag, 2, thingid)
			var sf_tid := _arg(args, 0, 0)
			var sf_flag := _arg(args, 1, 0)
			if sf_flag >= 1 and sf_flag <= 4:
				_ctx.set_s(88, 51, sf_flag, 2, sf_tid)
				return _fn_ok("SetForge(%d, %d) → SetS(88, 51, %d, 2, %d)" % [sf_tid, sf_flag, sf_flag, sf_tid], null)
			return _fn_ok("SetForge(%d, %d)：flag 不在 1..4，原版不写" % [sf_tid, sf_flag], null)
		"GetForge":
			# src: dream_v2_zh.lua:35627：1..4 返回 GetS(88,51,flag,2)，否则 0
			var gf_flag := _arg(args, 0, 0)
			var gf_v: int = 0
			if gf_flag >= 1 and gf_flag <= 4:
				gf_v = _ctx.get_s(88, 51, gf_flag, 2)
			return _fn_ok("GetForge(%d) = %d" % [gf_flag, gf_v], gf_v)
		"GetLocalForgeData":
			# src: dream_v2_zh.lua:35638：{GetForge(1..4)}
			var gfl: Array = _ctx.forge_list()
			return _fn_ok("GetLocalForgeData() = %s" % str(gfl), gfl, PLANE_LOGIC)
		"SetNight":
			# src: dream_v2_zh.lua:35614：SetS(88, 50, 50, 5, flag)
			var sn_flag := _arg(args, 0, 0)
			_ctx.set_s(88, 50, 50, 5, sn_flag)
			return _fn_ok("SetNight(%d) → SetS(88, 50, 50, 5, %d)" % [sn_flag, sn_flag], null)
		"Go_SubScene":
			# src: dream_v2_zh.lua:35341：切子场景；x/y=-1 用场景入口；direct>=0 设朝向
			var gs_id := _arg(args, 0, -1)
			var gs_x := _arg(args, 1, -1)
			var gs_y := _arg(args, 2, -1)
			_ctx.cur_scene = gs_id
			var gs_rec: Dictionary = _ctx.scenes.get(gs_id, {})
			if gs_x == -1 and gs_y == -1:
				_ctx.base["人X1"] = int(gs_rec.get("入口X", 0))
				_ctx.base["人Y1"] = int(gs_rec.get("入口Y", 0))
			else:
				_ctx.base["人X1"] = gs_x
				_ctx.base["人Y1"] = gs_y
			var gs_dir := _arg(args, 3, -1)
			if args.size() >= 4 and args[3] != null and gs_dir > -1:
				_ctx.base["人方向"] = gs_dir
			_ctx.status = 1
			_request_jump("Go_SubScene")
			return _fn_ok("Go_SubScene(%d, %d, %d)：目标场景 → %d，人X1=%d、人Y1=%d" % [
				gs_id, gs_x, gs_y, gs_id, int(_ctx.base.get("人X1", 0)), int(_ctx.base.get("人Y1", 0))], null,
				PLANE_ENGINE, "切图由探索层在事件结束后执行；CleanMemory/UnloadMMap/ShowSlow/外景入口属地图层")
		"GetItem":
			# src: dream_v2_zh.lua:31470：instruct_32(thingid, num) 后 DrawStrBoxWaitKey 提示
			return await _fn_get_item(args)
		"DrawStringV":
			# src: dream_v2_zh.lua:35864
			return await _fn_draw_string_v(args)
		"FloatText":
			# src: dream_v2_zh.lua:35801
			return await _fn_float_text(args)
		"ShowScreen":
			# src: dream_v2_zh.lua:23923
			return _fn_show_screen(args)
		"lib.ShowSlow":
			# src: dream_v2_zh.lua:48105 ShowSlow(a,b) 的底层调用；同样处理 Restart==1
			return await _fn_show_slow(args)
		"lib.Delay":
			# 原版 lib.Delay(ms) 是引擎原生阻塞等待（单位毫秒；见 29158-29205 等）
			return await _fn_delay(args)
		"lib.FillColor":
			# 原版 lib.FillColor(x1,y1,x2,y2,color[,alpha]) 往绘制缓冲填矩形
			return _fn_fill_color(args)
		"Init_SMap":
			# src: dream_v2_zh.lua:34672：按当前 JY.SubScene + 人X1/人Y1 载入子地图；flag=1 显示场景名
			var im_flag := _arg(args, 0, 0)
			if _ctx.cur_scene >= 0:
				_request_jump("Init_SMap")
				_ctx.scene_x = 0
				_ctx.scene_y = 0
				if ui != null and ui.has_method("ui_cutscene_init_scene"):
					var moved: bool = await ui.ui_cutscene_init_scene(_ctx.cur_scene, int(_ctx.base.get("人X1", 0)), int(_ctx.base.get("人Y1", 0)), int(_ctx.base.get("人方向", 0)), im_flag)
					if moved:
						jump_requested.clear()
						return _fn_ok("Init_SMap(%d)：已载入场景 %d，剧情继续" % [im_flag, _ctx.cur_scene], null, PLANE_ENGINE)
			return _fn_ok("Init_SMap(%d)：请求载入场景 %d（人X1=%d、人Y1=%d）" % [
				im_flag, _ctx.cur_scene, int(_ctx.base.get("人X1", 0)), int(_ctx.base.get("人Y1", 0))], null,
				PLANE_ENGINE, "图片/音乐/场景名提示属地图层；切图延后到事件结束后由探索层执行")
		"ChangeShape":
			# src: dream_v2_zh.lua:51557：按 Shape[id][flag] 改写姓名 / 头像代号 / 出招动画 5 组参数
			return _fn_change_shape(args)
		"WaitKey":
			return await _fn_wait_key(fname, args)
		"UseThingMenu":
			# src: dream_v2_zh.lua:7077：SelectThing 后 UseThing(id) → 1；取消 -1（选中后真正执行 UseThing，见 _fn_menu_use_thing）
			return await _fn_menu_use_thing(args)
		"CookingMenu":
			# src: dream_v2_zh.lua:33997
			return await _fn_menu_cooking()
		"MedicineMenu":
			# src: dream_v2_zh.lua:34047
			return await _fn_menu_medicine()
		"ClonePerson":
			# src: dream_v2_zh.lua:38995
			return _fn_clone_person(args)
		"LeaveTeam":
			# src: dream_v2_zh.lua:31661：按 CC.PersonExit 查归位事件 → SkipSay → CallCEvent
			return await _fn_leave_team(args)
		"GetSXB":
			# src: dream_v2_zh.lua:51580：胡家四象步法剧情检查与传授
			return await _fn_get_sxb(args)
		"SetSXB":
			return _fn_fail(PLANE_UNWIRED, "SetSXB(…)", "语义未确认（原版 Lua 无 SetSXB，疑似 GetSXB 的近名笔误）")
		"GameOver":
			# src: dream_v2_zh.lua:89804：15 天书通关校验、成就预解锁与结局演出
			return await _fn_game_over_main()
		"Game_Over":
			# src: dream_v2_zh.lua:1178：强制退出 / 回标题
			return _fn_game_over_quit()
		"Dead":
			return _wrap_op_result(15, "player_dead", await call_op(15, []), false)
		"StartNetServer", "StartNetClient":
			# 单机版裁剪：原版联网对战入口；显式安全跳过，不再触发 PLANE_UNWIRED
			return _fn_ok("%s()：单机版已禁用联机对战，安全跳过" % fname, null, PLANE_LOGIC, "单机版裁剪（不移植 NetBattle）")
		"Achievements.PreUnlock":
			return _fn_ach_pre_unlock(args)
		"Achievements.Flush":
			return await _fn_ach_flush()
		"AchievementsUnlock":
			return await _fn_ach_unlock(args)
		# —— 表达式里出现的辅助函数 ——
		"GetTeamNum":
			# src: dream_v2_zh.lua:7750：从 1 起数到第一个 <0 的槽位前
			var gt_n := EventContext.TEAM_NUM
			for gt_i in range(1, EventContext.TEAM_NUM + 1):
				if _ctx.party_at(gt_i) < 0:
					gt_n = gt_i - 1
					break
			return _fn_ok("GetTeamNum() = %d" % gt_n, gt_n)
		"TeamFull":
			# src: dream_v2_zh.lua:32126 → instruct_20
			var tf_v := bool(_instruct_value(20, []))
			return _fn_ok("TeamFull() = %s" % ("true" if tf_v else "false"), tf_v)
		"limitX":
			# src: dream_v2_zh.lua:21016：夹在 [minv, maxv]（maxv 可空）
			var lx_x := _arg(args, 0, 0)
			var lx_min := _arg(args, 1, 0)
			var lx_v := lx_x
			if lx_v < lx_min:
				lx_v = lx_min
			if args.size() >= 3 and args[2] != null:
				var lx_max := _arg(args, 2, 0)
				if lx_max < lx_v:
					lx_v = lx_max
			return _fn_ok("limitX(%d, %d, …) = %d" % [lx_x, lx_min, lx_v], lx_v)
		"KongFuPosLV":
			# src: dream_v2_zh.lua:36811：lv <= 武功等级pos（pid==畅想→0）
			var kp_pid := _ctx.map_person(_arg(args, 0, -1))
			var kp_pos := _arg(args, 1, 0)
			var kp_lv := _arg(args, 2, 0)
			var kp_cur := _ctx.attrib(kp_pid, "武功等级%d" % kp_pos)
			var kp_r := kp_lv <= kp_cur
			return _fn_ok("KongFuPosLV(%d, %d, %d) = %s（现状等级 %d）" % [
				_arg(args, 0, -1), kp_pos, kp_lv, "true" if kp_r else "false", kp_cur], kp_r)
		"GetKfNum":
			# src: dream_v2_zh.lua:36737：数到第一个 武功i==0，返回 i-1
			var kf_pid := _ctx.map_person(_arg(args, 0, -1))
			var kf_n := EventContext.KF_NUM
			for kf_i in range(1, EventContext.KF_NUM + 1):
				if _ctx.attrib(kf_pid, "武功%d" % kf_i) == 0:
					kf_n = kf_i - 1
					break
			return _fn_ok("GetKfNum(%d) = %d" % [_arg(args, 0, -1), kf_n], kf_n)
		"tonumber":
			# Lua tonumber：数字原样；字符串按十进制解析，失败返回 nil
			var tn_v: Variant = args[0] if not args.is_empty() else null
			if tn_v is int or tn_v is float:
				return _fn_ok("tonumber(%s)" % str(tn_v), tn_v)
			if tn_v is String:
				var tn_s := String(tn_v).strip_edges()
				if tn_s.is_valid_int():
					var tn_i := int(tn_s)
					return _fn_ok("tonumber(%s) = %d" % [tn_s, tn_i], tn_i)
				if tn_s.is_valid_float():
					var tn_f := float(tn_s)
					return _fn_ok("tonumber(%s) = %s" % [tn_s, str(tn_f)], tn_f)
			return _fn_ok("tonumber(%s) = nil" % str(tn_v), null)
		"stringsub":
			# src: dream_v2_zh.lua:31257-31261：UTF-8 下走 lib.Utf8StringSub（显示列口径，
			# 见 35038-35043：stringlen(stringsub(s,1,1)) 取单字显示宽度用于前移）。
			var ss_s := _arg_text(args, 0)
			var ss_i := _arg(args, 1, 1)
			var ss_j := _arg(args, 2, -1)
			var ss_out: String = RawScript.utf8_display_sub(ss_s, ss_i, ss_j)
			return _fn_ok("stringsub(%d..%d) = %s" % [ss_i, ss_j, ss_out], ss_out,
				PLANE_LOGIC, "lib.Utf8StringSub 按显示列（ASCII 1 / 汉字·全角 2）截取")
		"os.time":
			var ot_now := int(Time.get_unix_time_from_system())
			return _fn_ok("os.time() = %d" % ot_now, ot_now, PLANE_LOGIC, "系统时钟，每次执行不同")
		"math.randomseed":
			# Lua 全局随机种子：本实现作用于本执行器的随机源（_rng），后续 math.random 走该 RNG。
			var rs_seed := _arg(args, 0, 0)
			_rng.seed = rs_seed
			_rng_seeded = true
			return _fn_ok("math.randomseed(%d)：随机源已重置" % rs_seed, null, PLANE_LOGIC,
				"只影响本执行器的 math.random；GDScript RandomNumberGenerator 的序列与 Lua 5.1 的 C rand 不同")
		"AskNo", "AskYes":
			return await _fn_ask(fname, args)
		"SelectThing":
			return await _fn_select_thing(args)
		"ChallengeMenu":
			# src: dream_v2_zh.lua:48318：返回选中项 value，取消 -1
			return await _fn_challenge_menu(args)
		"ReBattle":
			await _flush_skip_before_battle()
			return await EventBattleBridgeScript.handle(self, fname, args)
		"checkline":
			# src: dream_v2_zh.lua:32768：num <= justice() + evil() + onlook()
			return _fn_checkline(args)
		"math.random", "Random":
			return _fn_random(fname, args)
		# —— 需引擎：绘制 / 提示 / 是非框（返回值来自 UI） ——
		"QZXS":
			# src: dream_v2_zh.lua:35773 清屏居中文字提示框（Restart==1 直接返回；Cls + DrawStrBox + WaitKey）
			return await _fn_qzxs(args)
		"JYMsgBox":
			return await _fn_msg_box(args)
		"DrawStrBox":
			return _fn_draw_box(args)
		"DrawStrBoxYesNo", "DrawStrBoxYesNo1":
			return await _fn_ask(fname, args)
		"DrawStrBoxWaitKey":
			return await _fn_wait_key(fname, args)
		"ChooseNS":
			return await _fn_choose_ns(args)
		# —— 输入 / 选人 / 菜单（已接菜单面板） ——
		"InputNum":
			# src: dream_v2_zh.lua:40652：返回 int；仅 isEsc~=nil 时可取消返回 nil
			return await _fn_input_num(args)
		"SelectTeamMenu":
			# src: dream_v2_zh.lua:7720：返回 1 基队伍槽号；取消 0
			return await _fn_select_team_menu(args)
		"MenuDSJ":
			# src: dream_v2_zh.lua:7006：类别菜单 + 物品网格；返回物品 id（取消 -1）
			return await _fn_menu_dsj(args)
		"MenuTJQH":
			# src: dream_v2_zh.lua:7106：过滤 类型==1 装备 → SelectThing；返回物品 id / -1
			return await _fn_menu_tjqh()
		"Menu_HYZB":
			# src: dream_v2_zh.lua:7130：回到寻梦阁（场景 70 / 8,28）
			return _fn_menu_hyzb()
		"match_ID":
			# src: dream_v2_zh.lua:48635（CC.NetBattle == 0 单机分支）
			var mid_pid := _arg(args, 0, -1)
			var mid_id := _arg(args, 1, -1)
			var mid_v := _match_id(mid_pid, mid_id)
			return _fn_ok("match_ID(%d, %d) = %s" % [mid_pid, mid_id, "true" if mid_v else "false"], mid_v)
		"match_BZ":
			# src: dream_v2_zh.lua:48734（CC.NetBattle == 0 单机分支；flag=nil 等价于 0 哨兵）
			var mbz_pid := _arg(args, 0, -1)
			var mbz_present := args.size() > 1 and args[1] != null
			var mbz_flag := _arg(args, 1, 0)
			var mbz_v := _match_bz(mbz_pid, mbz_flag, mbz_present)
			return _fn_ok("match_BZ(%d, %s) = %s" % [mbz_pid, str(mbz_flag) if mbz_present else "nil",
				"true" if mbz_v else "false"], mbz_v)
		"TrueWGM":
			# src: dream_v2_zh.lua:49709：按武功 id + 人物特例返回实际显示武功名
			var wg_id := _arg(args, 0, -1)
			var wg_pid := _arg(args, 1, 0)
			var wg_name := _true_wgm(wg_id, wg_pid)
			return _fn_ok("TrueWGM(%d, %d) = \"%s\"" % [wg_id, wg_pid, wg_name], wg_name)
		"awakening":
			# src: dream_v2_zh.lua:48625：个人觉醒 += value（id==畅想 落到 0 号）
			var awk_raw_id := _arg(args, 0, -1)
			var awk_val := _arg(args, 1, 0)
			var awk_pid := _ctx.map_person(awk_raw_id)
			var awk_now := _ctx.attrib(awk_pid, "个人觉醒") + awk_val
			_ctx.set_attrib(awk_pid, "个人觉醒", awk_now)
			return _fn_ok("awakening(%d, %+d)：人物 #%d 个人觉醒 = %d" % [awk_raw_id, awk_val, awk_pid, awk_now], null)
		"BaiShi":
			# src: dream_v2_zh.lua:5054：重置各场景进入条件（EventContext.apply_bai_shi）
			_ctx.apply_bai_shi()
			return _fn_ok("BaiShi()：已重置场景进入条件（0..83 / 92..107 置 0，11 个场景置 1，8 个场景置 0）", null, PLANE_LOGIC)
		"fightaction":
			# src: dream_v2_zh.lua:33196：过场中主角原地出招动作演出
			return await _fn_fightaction(args)
		"ipairs":
			# Lua ipairs：对 Array / 1 基 Dictionary 返回可迭代表本身（供 forin 迭代）
			var ip_t: Variant = args[0] if args.size() > 0 else null
			if ip_t is Array or ip_t is Dictionary:
				return _fn_ok("ipairs(表)：按 1 基序列迭代（%d 项）" % ((ip_t as Array).size() if ip_t is Array else (ip_t as Dictionary).size()), ip_t)
			return _fn_fail(PLANE_LOGIC, "ipairs(%s)" % _value_text(ip_t), "参数不是表")
		"War_PersonTrainBook":
			return await _fn_train_book(args)
		"War_PersonTrainDrug":
			return await _fn_train_drug(args)
		"Achievements.Unlock":
			return await _fn_ach_unlock(args)
		"string.format":
			return _fn_string_format(args)
		_:
			var shown: Array[String] = []
			for a in args:
				shown.append(_value_text(a))
			return _fn_fail(PLANE_UNWIRED, "%s(%s)" % [fname, ", ".join(shown)],
				"未知函数名：未接线，需补映射")

## say 34754–34812。结构化对白和函数形式共用，旁白 flag=4 不作称呼替换。
func _story_address(text: String, pid: int, flag: int) -> String:
	var cx := int(_ctx.base.get("畅想", -1))
	var hero := pid == _ctx.party_at(1)
	if cx == 597 and hero:
		return "嘎嘎，嘎嘎"
	if flag == 4:
		return text
	if _ctx.attrib(0, "性别") == 1:
		if hero:
			text = text.replace("小弟", "小妹")
		else:
			text = text.replace("少侠", "女侠").replace("小兄弟", "小姑娘").replace("小子", "丫头")
			text = text.replace("老弟", "姑娘").replace("公子", "小姐")
			if cx == 562:
				text = text.replace("大哥哥", "父亲")
			text = text.replace("哥哥", "姐姐")
			if cx == 629:
				text = text.replace("无忌姐姐", "无忌哥哥")
	if cx == 55:
		return text.replace("少侠", "巨侠")
	if cx in [5, 114, 596, 679, 129]:
		return text.replace("少侠", "大侠")
	return text

## say(s, pid, flag, name, ishead)：与原版同名函数同参（src: dream_v2.lua:34698）
func _fn_say(args: Array, fname: String = "say") -> Dictionary:
	var text := _arg_text(args, 0)
	if _skip_say == 1:
		return _fn_ok("SkipSay=1，跳过对白：%s" % text, null, PLANE_ENGINE)
	var pid := _arg(args, 1, 0)
	# TalkEx 把 244..248 / 259 归一为 0（src: dream_v2_zh.lua:31402-31415）
	if fname == "TalkEx" and ((pid >= 244 and pid <= 248) or pid == 259):
		pid = 0
	var flag := _arg(args, 2, -1)
	if flag < 0:
		flag = 1 if pid == 0 else 0
	var name_explicit := args.size() > 3 and args[3] != null
	var speaker := _arg_text(args, 3)
	if not name_explicit and pid > 0:
		speaker = _ctx.person_name(pid)
	# TalkEx 未传 ishead 时补 1（src: dream_v2_zh.lua:31416-31418）；say / Talk 补 0（34724-34726）
	var ishead := _arg(args, 4, 1 if fname == "TalkEx" else 0)
	text = _story_address(text, pid, flag)
	talk_lines.append({
		"text": text, "pid": pid, "flag": flag, "name": speaker,
		"name_explicit": name_explicit, "fn": fname,
		"ishead": ishead, "notes": [],
	})
	await _ui_talk(talk_lines[talk_lines.size() - 1])
	var detail := "对白：%s" % text
	if not speaker.is_empty():
		detail = "%s：%s" % [speaker, text]
	return _fn_ok(detail, null, PLANE_ENGINE, "对白框 / 头像渲染需引擎层；文本已取得")

# ------------------------------------------------------------------ Round 8 单机函数接线

## QZXS(s, color, size, boxcolor)：清屏居中文字提示框（src: dream_v2_zh.lua:35773）
func _fn_qzxs(args: Array) -> Dictionary:
	if _ctx.restart == 1:
		return _fn_ok("QZXS：Restart=1，原版直接返回", null, PLANE_ENGINE)
	var q_text := _arg_text(args, 0)
	var q_color := _fx_color(args[1] if args.size() > 1 else null, 0xECC828)
	var q_size := _arg(args, 2, int(_cc_table().get("DefaultFont", 39.0)))
	if ui != null and ui.has_method("ui_qzxs"):
		await _clear_fx_for_ui()
		await ui.ui_qzxs(q_text, q_color, q_size)
		if _is_skipping_fx():
			return _fn_ok("QZXS(\"%s\")：跳过演出，已记录提示" % q_text, null, PLANE_ENGINE)
		return _fn_ok("QZXS(\"%s\")：居中提示已显示并等待按键" % q_text, null, PLANE_ENGINE)
	return _fn_ok("QZXS(\"%s\")：无 UI 宿主，提示文本已记录" % q_text, null, PLANE_ENGINE, "无头/诊断态不等待按键")

## string.format(fmt, ...)：Lua 5.1 常用格式串（%s %d %i %u %f %.Nf %0Nd %x %X %q %c %%）
func _fn_string_format(args: Array) -> Dictionary:
	if args.is_empty():
		return _fn_fail(PLANE_LOGIC, "string.format()", "缺少格式字符串")
	var fmt := _arg_text(args, 0)
	var out := ""
	var ai := 1
	var i := 0
	while i < fmt.length():
		var ch := fmt.substr(i, 1)
		if ch != "%":
			out += ch
			i += 1
			continue
		var start_i := i
		i += 1
		if i >= fmt.length():
			out += "%"
			break
		if fmt.substr(i, 1) == "%":
			out += "%"
			i += 1
			continue
		var flags := ""
		while i < fmt.length() and "-+ #0".contains(fmt.substr(i, 1)):
			flags += fmt.substr(i, 1)
			i += 1
		var width := 0
		while i < fmt.length() and "0123456789".contains(fmt.substr(i, 1)):
			width = width * 10 + int(fmt.substr(i, 1))
			i += 1
		var prec := -1
		if i < fmt.length() and fmt.substr(i, 1) == ".":
			i += 1
			prec = 0
			while i < fmt.length() and "0123456789".contains(fmt.substr(i, 1)):
				prec = prec * 10 + int(fmt.substr(i, 1))
				i += 1
		if i >= fmt.length():
			out += fmt.substr(start_i)
			break
		var conv := fmt.substr(i, 1)
		i += 1
		var val: Variant = args[ai] if ai < args.size() else null
		ai += 1
		var piece := ""
		match conv:
			"s":
				piece = "nil" if val == null else str(val)
			"d", "i", "u":
				var n := 0
				if val is int or val is float:
					n = int(val)
				elif val is String and String(val).strip_edges().is_valid_int():
					n = int(String(val).strip_edges())
				piece = str(n)
			"x":
				var nx := int(val) if (val is int or val is float) else 0
				piece = "%x" % (nx & 0xFFFFFFFF)
			"X":
				var nX := int(val) if (val is int or val is float) else 0
				piece = "%X" % (nX & 0xFFFFFFFF)
			"f":
				var fv := float(val) if (val is int or val is float) else 0.0
				var p := prec if prec >= 0 else 6
				piece = "%.*f" % [p, fv]
			"q":
				var qs := "" if val == null else str(val)
				qs = qs.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n")
				piece = "\"%s\"" % qs
			"c":
				piece = char(int(val)) if (val is int or val is float) and int(val) >= 0 else ""
			_:
				piece = "%" + flags + (str(width) if width > 0 else "") + conv
		if width > 0 and piece.length() < width:
			var pad := width - piece.length()
			if flags.contains("-"):
				piece = piece + " ".repeat(pad)
			elif flags.contains("0"):
				var neg := piece.begins_with("-")
				piece = ("-" if neg else "") + "0".repeat(pad) + (piece.substr(1) if neg else piece)
			else:
				piece = " ".repeat(pad) + piece
		out += piece
	return _fn_ok("string.format(...) = \"%s\"" % out, out)

## match_ID(personid_2, id)：src: dream_v2_zh.lua:48635（CC.NetBattle == 0 单机分支）
func _match_id(personid: int, id: int) -> bool:
	if personid == id:
		return true
	var cx := int(_ctx.base.get("畅想", -1))
	if personid == 0:
		return cx == id
	if personid == 615:
		for pair in CC_CLDY:
			if cx == int(pair[0]) and id == int(pair[1]):
				return true
		return false
	return false

## match_BZ(personid_2, flag)：src: dream_v2_zh.lua:48734；flag 缺省（nil）时 pid==0 且标准>0 即真
func _match_bz(personid: int, flag: int, flag_present: bool) -> bool:
	var std := int(_ctx.base.get("标准", 0))
	if std <= 0:
		return false
	if personid != 0:
		return false
	if not flag_present:
		return true
	return std == flag

## justice()/evil()/onlook()：src: dream_v2_zh.lua:32614 / 32659 / 32704（单机分支）
## kind: 1=正线（声望==1）/ 2=邪线（声望==2）/ 3=中线（声望==3）
func _line_count(kind: int) -> int:
	var flag := 0
	for i in range(1, 15):
		if _ctx.attrib(400 + i, "声望") == kind:
			if _ctx.has_item(143 + i) or _ctx.get_s(10, 0, 9, 0) == 1:
				flag += 1
	return flag

## checkline(num)：src: dream_v2_zh.lua:32768 → num <= justice() + evil() + onlook()
func _fn_checkline(args: Array) -> Dictionary:
	var num := _arg(args, 0, 0)
	var j := _line_count(1)
	var e := _line_count(2)
	var o := _line_count(3)
	var res := num <= j + e + o
	return _fn_ok("checkline(%d) = %s（正线 %d + 邪线 %d + 中线 %d = %d）" % [
		num, "true" if res else "false", j, e, o, j + e + o], res)

## ChangeShape(id, flag)：src: dream_v2_zh.lua:51557；写姓名/头像代号/出招动画 5 组字段
func _fn_change_shape(args: Array) -> Dictionary:
	var cs_id := _arg(args, 0, -1)
	var cs_flag := _arg(args, 1, 0)
	var shape := _shape_record(cs_id, cs_flag)
	if shape.is_empty():
		return _fn_ok("ChangeShape(%d, %d)：Shape 表无此造型，原版直接返回" % [cs_id, cs_flag], null)
	var desc := _apply_shape_person(cs_id, shape)
	if cs_id == int(_ctx.base.get("畅想", -1)):
		desc += "；畅想主角同步 0 号：" + _apply_shape_person(0, shape)
	return _fn_ok("ChangeShape(%d, %d)：%s" % [cs_id, cs_flag, desc], null, PLANE_ENGINE,
		"LoadWalk 属地图层" if cs_id == int(_ctx.base.get("畅想", -1)) else "")

func _shape_record(pid: int, flag: int) -> Dictionary:
	var db := _autoload_node("ContentDB")
	if db != null and db.has_method("get_shape"):
		var raw: Variant = db.call("get_shape", pid, flag)
		if raw is Dictionary and not (raw as Dictionary).is_empty():
			return raw
	var path: String = AssetLoader.resolve("content/shapes.json")
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return {}
	var shapes_v: Variant = (parsed as Dictionary).get("shapes", {})
	if not (shapes_v is Dictionary):
		return {}
	var by_id: Variant = (shapes_v as Dictionary).get(str(pid), {})
	if not (by_id is Dictionary):
		return {}
	var rec: Variant = (by_id as Dictionary).get(str(flag), {})
	return rec if rec is Dictionary else {}

func _apply_shape_person(pid: int, shape: Dictionary) -> String:
	var p_rec := _ctx.person(pid)
	var nm := String(shape.get("name", ""))
	p_rec["姓名"] = nm
	var num := int(shape.get("num", 0))
	_ctx.set_attrib(pid, "头像代号", num)
	var fn_v: Variant = shape.get("frameNum", [])
	var fd_v: Variant = shape.get("frameDelay", [])
	var sd_v: Variant = shape.get("soundDelay", [])
	for i in range(1, 6):
		var idx := i - 1
		_ctx.set_attrib(pid, "出招动画帧数%d" % i, int((fn_v as Array)[idx]) if fn_v is Array and idx < (fn_v as Array).size() else 0)
		_ctx.set_attrib(pid, "出招动画延迟%d" % i, int((fd_v as Array)[idx]) if fd_v is Array and idx < (fd_v as Array).size() else 0)
		_ctx.set_attrib(pid, "武功音效延迟%d" % i, int((sd_v as Array)[idx]) if sd_v is Array and idx < (sd_v as Array).size() else 0)
	return "人物 #%d 姓名=%s 头像=%d" % [pid, nm, num]

## TrueWGM(wugongid, pid)：src: dream_v2_zh.lua:49709（默认 Wugong.名称 + 常见特例）
func _true_wgm(wugongid: int, pid: int) -> String:
	var wgm := String(_ctx.wugong(wugongid).get("名称", ""))
	if wugongid == 64:
		if _match_bz(pid, 4, true):
			wgm = "无名刀法"
	elif wugongid == 4:
		if _match_id(pid, 109) and _ctx.attrib(pid, "武器") == 276:
			wgm = "鹰蛇生死搏"
	elif wugongid == 101:
		if _ctx.attrib(pid, "八荒") == 1:
			if _ctx.attrib(pid, "内力性质") == 1 or _match_bz(pid, 6, true):
				wgm = "不老长春功"
			elif _ctx.attrib(pid, "内力性质") == 0:
				wgm = "唯我独尊功"
	elif wugongid == 3:
		if _match_id(pid, 2):
			wgm = "五毒神砂掌" if _ctx.attrib(pid, "个人觉醒") == 11111 else "毒砂掌"
	elif wugongid == 32:
		if _match_id(pid, 20) and _wuyue_jf(pid):
			wgm = "衡山五神剑"
	elif wugongid == 91:
		var lq := _ctx.attrib(pid, "六如觉醒")
		wgm = "风林火山功" if lq == 1 else ("六如苍龙诀" if lq == 2 else "炎炎功")
	elif wugongid == 28:
		if _match_id(pid, 680):
			wgm = "青莲剑歌"
	elif wugongid == 78:
		if _match_id(pid, 594):
			wgm = "呼延十八鞭"
	return wgm

## WuyueJF(id)：五岳剑派同修判定（src: dream_v2_zh.lua:49449：30..34 号武功满 990 级者 >= 5）
func _wuyue_jf(pid: int) -> bool:
	var hits := 0
	for i in range(1, EventContext.KF_NUM + 1):
		var kfid := _ctx.attrib(pid, "武功%d" % i)
		if kfid >= 30 and kfid <= 34 and _ctx.attrib(pid, "武功等级%d" % i) >= 990:
			hits += 1
	return hits >= 5

## awakening 等觉醒/拜师函数已在 call_fn 内直接落地。

## SetPersonKF（36848–38993）：固定位置、首空位及交互洗武功。
## 此函数原版直接写武功格，不清 instruct_35 会清的「优先使用/主运」标记。
func _fn_set_person_kf(args: Array) -> Dictionary:
	var pid := _arg(args, 0, -1)
	var pos := _arg(args, 1, 0)
	var skill := _arg(args, 2, 0)
	var level := _arg(args, 3, 0)
	var flag := _arg(args, 4, 0)
	var flag2 := _arg(args, 5, 0)
	var flag3 := _arg(args, 6, 0)
	var target := _ctx.map_person(pid)
	if pos > EventContext.KF_NUM:
		return _fn_fail(PLANE_LOGIC, "SetPersonKF(%d, %d)" % [pid, pos], "武功格越界")
	if pos > 1 and _ctx.attrib(target, "武功%d" % (pos - 1)) == 0:
		pos = -1
	if pos == -1:
		for slot in range(1, EventContext.KF_NUM + 1):
			var old := _ctx.attrib(target, "武功%d" % slot)
			if old == skill or old == 0 or slot == EventContext.KF_NUM:
				pos = slot
				break
	elif pos == -2:
		pos = await _choose_wash_kf_slot(target, skill)
		if pos == -2:
			return _fn_fail(PLANE_ENGINE, "SetPersonKF(%d, -2)" % pid, "洗武功需要选择界面")
		if pos < 1:
			return _fn_ok("SetPersonKF(%d, -2)：放弃洗武功" % pid, null)
	if pos > 0:
		_ctx.set_attrib(target, "武功%d" % pos, skill)
		_ctx.set_attrib(target, "武功等级%d" % pos, level)
		if _arg(args, 1, 0) == -2:
			var skill_name := String(_ctx.wugong(skill).get("名称", "武功#%d" % skill))
			await _fn_qzxs(["%s第%d格武功洗为%s" % [_ctx.person_name(target), pos, skill_name]])
	if flag == 1:
		var talent_result := await _select_wash_talent(target, skill, flag2, flag3 == 0)
		if not bool(talent_result.get("ok", false)):
			_ctx.reset_neili(pid)
			return talent_result
	_ctx.reset_neili(pid)
	return _fn_ok("SetPersonKF(%d, %d)：第%d格武功 #%d 等级 %d" % [pid, _arg(args, 1, 0), pos, skill, level], null)

## 原版 -2（37566–38657）：已学同门自动重练，首格空自动学习；
## 其余列出到第一个空格，六如91不可选，确认框可返回重选或放弃。
func _choose_wash_kf_slot(target: int, skill: int) -> int:
	var slots: Array[int] = []
	var labels: Array[String] = []
	var last_slot := 0
	var existing_slot := 0
	for slot in range(1, EventContext.KF_NUM + 1):
		var old := _ctx.attrib(target, "武功%d" % slot)
		if old == 91:
			continue
		last_slot = slot
		slots.append(slot)
		var old_name := "空武功" if old == 0 else String(_ctx.wugong(old).get("名称", "武功#%d" % old))
		labels.append("武功%d  %s" % [slot, old_name])
		if old == 0:
			break
		if old == skill:
			existing_slot = slot
	if existing_slot > 0:
		return existing_slot
	if last_slot == 1:
		return 1
	if slots.is_empty():
		return 0
	if ui == null or not ui.has_method("ui_choice"):
		return -2
	var skill_name := String(_ctx.wugong(skill).get("名称", "武功#%d" % skill))
	while _ctx.restart != 1:
		var choice: int = await ui.ui_choice({
			"mode": "menu", "title": "洗武功",
			"body": "想用%s替换%s哪项武功" % [skill_name, _ctx.person_name(target)],
			"items": labels, "default_index": 0, "allow_cancel": false,
		})
		if choice < 0 or choice >= slots.size():
			return 0
		var confirm: int = await ui.ui_choice({
			"mode": "msg", "title": "洗武功", "body": "你确定要对该武功进行替换吗？",
			"items": ["我再想想", "我要替换", "不学了"], "default_index": 0, "allow_cancel": false,
		})
		if confirm == 1:
			return slots[choice]
		if confirm != 0:
			return 0
	return 0

## flag2 决定天赋的指定槽或是否询问；flag3 只控制提示显示。
## 原版类型12/13都设置天赋内功，类型11设置天赋轻功，类型<10设置天外。
func _select_wash_talent(target: int, skill: int, flag2: int, show_notice: bool) -> Dictionary:
	var wg := _ctx.wugong(skill)
	if wg.is_empty():
		return _fn_fail(PLANE_LOGIC, "SetPersonKF", "武功 #%d 数据不存在" % skill)
	var kind := int(wg.get("武功类型", 0))
	var skill_name := String(wg.get("名称", "武功#%d" % skill))
	var key := ""
	var title := ""
	var options: Array[String] = []
	if kind == 12 or kind == 13:
		key = "天赋内功"
		title = key
		if flag2 != 1:
			options = ["是", "否"]
	elif kind == 11:
		key = "天赋轻功"
		title = key
		if flag2 != 1:
			options = ["是", "否"]
	elif kind < 10:
		key = "天赋外功1"
		title = "天赋外功"
		if flag2 < 1 or flag2 > 4:
			options = ["天外壹", "天外贰", "不设定"]
	else:
		return _fn_ok("SetPersonKF：武功类型%d无天赋设置" % kind, null)
	if _ctx.attrib(target, key) == skill:
		return _fn_ok("SetPersonKF：已存在该天赋", null)
	var choice_slot := flag2
	if not options.is_empty():
		if ui == null or not ui.has_method("ui_choice"):
			return _fn_fail(PLANE_ENGINE, "SetPersonKF", "天赋选择需要界面")
		var selected: int = await ui.ui_choice({
			"mode": "msg", "title": "天赋选择",
			"body": "是否将%s作为%s的%s？" % [skill_name, _ctx.person_name(target), title],
			"items": options, "default_index": 0, "allow_cancel": false,
		})
		choice_slot = selected + 1
		if selected < 0 or (kind < 10 and choice_slot > 2) or (kind >= 10 and choice_slot != 1):
			return _fn_ok("SetPersonKF：放弃设置天赋", null)
	if kind < 10:
		key = "天赋外功%d" % choice_slot
	_ctx.set_attrib(target, key, skill)
	if show_notice:
		var label := key
		if kind < 10:
			label = ["天赋外功一", "天赋外功二", "隐藏天外一", "隐藏天外二"][choice_slot - 1]
		await _fn_qzxs(["%s%s变为%s" % [_ctx.person_name(target), label, skill_name]])
	return _fn_ok("SetPersonKF：%s变为%s" % [key, skill_name], null)

## GetSXB(flag)：src: dream_v2_zh.lua:51580（胡家四象步法剧情）
func _fn_get_sxb(args: Array) -> Dictionary:
	var flag_present := not args.is_empty() and args[0] != null
	var nzid := -2
	if _ctx.attrib(401, "声望") == 1:
		var p402 := _ctx.attrib(402, "声望")
		if p402 == 1:
			nzid = 2
		elif p402 == 2:
			nzid = 564
		elif p402 == 3:
			nzid = 565
	var in1 := bool(_instruct_value(16, [1]))
	var in_nz := bool(_instruct_value(16, [nzid]))
	var cx := int(_ctx.base.get("畅想", -1))
	var branch := "none"
	if in1 and in_nz:
		branch = "both"
		if not flag_present:
			await _fn_say(["这里居然还有一本秘籍！好像叫做什么步法……", nzid], "say")
			await _fn_say(["这是我家失传的四象步法，没想到竟然能在闯王山洞看到。", 1, 1], "say")
		await _fn_say(["胡大哥，那你赶紧练练。", nzid], "say")
		await _fn_say(["你也一起练练。", 1, 1], "say")
		await _fn_set_person_kf([1, 3, 140, 0, 1, 1])
		if cx != nzid:
			if nzid == 2 or nzid == 565:
				await _fn_set_person_kf([nzid, 2, 140, 0, 1, 1])
			elif nzid == 564:
				await _fn_set_person_kf([nzid, 3, 140, 0, 1, 1])
	elif in1:
		branch = "hu"
		if not flag_present:
			await _fn_say(["这里居然还有一本秘籍！好像叫做什么步法……", 0], "say")
			await _fn_say(["这是我家失传的四象步法，没想到竟然能在闯王山洞看到。", 1], "say")
		await _fn_say(["胡兄，那你赶紧练练。", 0], "say")
		await _fn_say(["好。", 1], "say")
		await _fn_set_person_kf([1, 3, 140, 0, 1, 1])
	elif in_nz:
		branch = "nz"
		if not flag_present:
			await _fn_say(["这里居然还有一本秘籍！好像叫做什么步法……", 0], "say")
		await _fn_say(["这应该是胡大哥先祖飞天狐狸赖以成名的轻功绝学。", nzid], "say")
		if cx != nzid:
			if nzid == 2 or nzid == 565:
				await _fn_set_person_kf([nzid, 2, 140, 0, 1, 1])
			elif nzid == 564:
				await _fn_set_person_kf([nzid, 3, 140, 0, 1, 1])
	if cx in [2, 564, 565]:
		_ctx.add_person_attrib(0, "轻功", 50)
		var learned := await _fn_set_person_kf([0, -2, 140, 0, 1, 1])
		if not bool(learned.get("ok", false)):
			return learned
		await _fn_qzxs(["%s练了一下，感觉身轻如燕。" % _ctx.person_name(0)])
	if cx == 568:
		await _fn_say(["这步法，好熟悉……", 0], "say")
		await _fn_set_person_kf([0, 2, 140, 0])
		await _fn_qzxs(["你对四象步法有了新的领悟，现可重新修炼"])
	if cx in [566, 567]:
		await _fn_say(["我就是我胡家家传的轻功么……", 0], "say")
		var learned := await _fn_set_person_kf([0, -2, 140, 0, 1, 1])
		if not bool(learned.get("ok", false)):
			return learned
	if bool(_instruct_value(16, [78])):
		await _fn_say(["梅超风，你看看这本秘籍，能不能帮得上你。", 0], "Talk")
		await _fn_say(["好，谢谢少侠。", 78], "Talk")
		_ctx.add_person_attrib(78, "轻功", 70)
		await _fn_qzxs(["梅超风轻功提升"])
	_ctx.set_attrib(_ctx.map_person(566), "天赋轻功", 140)
	await _fn_turn_dark([])
	await _fn_turn_light([])
	await call_op(2, [271, 1])
	return _fn_ok("GetSXB(%s)：分支=%s，NZID=%d；已执行四象步法传授与奖励" % [
		"flag" if flag_present else "nil", branch, nzid], null, PLANE_ENGINE)


## LeaveTeam(r, flag)：src: dream_v2_zh.lua:31661（标准主角路径 + CC.PersonExit 归位事件）
func _fn_leave_team(args: Array) -> Dictionary:
	var lt_r := _arg(args, 0, 0)
	var lt_flag_present := args.size() > 1 and args[1] != null
	var lt_flag_truthy := lt_flag_present and _lua_truthy(args[1])
	if not lt_flag_truthy:
		var pid_hint := int(_ctx.base.get("_leave_personid", -1))
		if pid_hint >= 0:
			var ev0 := _person_exit_event(pid_hint)
			if ev0 >= 0:
				var saved0 := _skip_say
				_skip_say = 1
				var c0: Dictionary = await _fn_call_event(ev0)
				_skip_say = saved0
				return _fn_ok("LeaveTeam：按 personid=%d 查 CC.PersonExit → CallCEvent(%d)（SkipSay=1）" % [pid_hint, ev0],
					0, PLANE_LOGIC, String(c0.get("note", "")))
		return _fn_ok("LeaveTeam(%d, nil)：非 flag 分支依赖原版 UI 隐式全局 personid；事件库未出现该形态，安全跳过" % lt_r,
			0, PLANE_LOGIC)
	var cx := int(_ctx.base.get("畅想", -1))
	var sub := _ctx.cur_scene
	if lt_r == 1:
		await _leave_warn("抱歉！没有你游戏进行不下去")
		return _fn_ok("LeaveTeam(%d, flag)：1 号位为主角，不允许离队" % lt_r, 0)
	if lt_r == 2 and cx == 592 and int(_ctx.base.get("队伍2", -1)) == 615:
		await _leave_warn("抱歉！玄冥二老形影不离，没有你游戏进行不下去")
		return _fn_ok("LeaveTeam(%d, flag)：畅想 592 玄冥二老绑定保护" % lt_r, 0)
	if lt_r == 2 and cx == 155 and int(_ctx.base.get("队伍2", -1)) == 615:
		await _leave_warn("抱歉！黑白无常形影不离，没有你游戏进行不下去")
		return _fn_ok("LeaveTeam(%d, flag)：畅想 155 黑白无常绑定保护" % lt_r, 0)
	if lt_r == 2 and cx == 607 and int(_ctx.base.get("队伍2", -1)) == 615:
		await _leave_warn("你敢拆散我跟老王？哪怕你是玩家我也要揍你一顿哦！")
		return _fn_ok("LeaveTeam(%d, flag)：畅想 607 绑定保护" % lt_r, 0)
	if lt_r > 1 and lt_r < 4 and cx == 585:
		await _leave_warn("阿弥陀佛，三渡本为一体")
		return _fn_ok("LeaveTeam(%d, flag)：畅想 585 三渡绑定保护" % lt_r, 0)
	if lt_r > 1 and lt_r < 7 and cx == 143:
		await _leave_warn("你小子看不起我们桃谷六仙么？是不是想被撕开六份！")
		return _fn_ok("LeaveTeam(%d, flag)：畅想 143 桃谷六仙绑定保护" % lt_r, 0)
	if sub == 82:
		return _fn_ok("LeaveTeam(%d, flag)：当前场景 82，原版直接返回" % lt_r, 0)
	if lt_r > 0 and sub == 55 and _ctx.party_at(lt_r) == 35:
		return _fn_ok("LeaveTeam(%d, flag)：场景 55 的 35 号人物不处理" % lt_r, 0)
	if lt_r <= 1:
		return _fn_ok("LeaveTeam(%d, flag)：r<=1，原版不查表" % lt_r, 0)
	var pid := _ctx.party_at(lt_r)
	if pid < 0:
		return _fn_ok("LeaveTeam(%d, flag)：队伍 %d 号位为空" % [lt_r, lt_r], 0, PLANE_LOGIC, "原版此时也无人物可查表")
	if pid == 564:
		if not (_ctx.attrib(402, "声望") == 3 or _ctx.has_item(145) or _ctx.has_item(205)):
			await _leave_warn("这可是你穿越时空的伙伴，任务完成之前不能离队哦！")
			return _fn_ok("LeaveTeam(%d, flag)：564 号受保护，未离队" % lt_r, 0)
	var ev_id := _person_exit_event(pid)
	if ev_id < 0:
		return _fn_ok("LeaveTeam(%d, flag)：队伍 %d 号人物 %d 不在 CC.PersonExit 表" % [lt_r, lt_r, pid], 0)
	var saved := _skip_say
	var skip_flag: Variant = args[1]
	var skip_used := 1 if ((skip_flag is int or skip_flag is float) and int(skip_flag) == 1) or (skip_flag is bool and bool(skip_flag)) else 0
	_skip_say = skip_used
	var cres: Dictionary = await _fn_call_event(ev_id)
	_skip_say = saved
	return _fn_ok("LeaveTeam(%d, flag)：队伍 %d 号人物 %d → CC.PersonExit 事件 #%d（SkipSay=%d）%s" % [
		lt_r, lt_r, pid, ev_id, skip_used,
		String(cres.get("detail", ""))], 0, PLANE_LOGIC, String(cres.get("note", "")))

func _lua_truthy(v: Variant) -> bool:
	if v == null:
		return false
	if v is bool:
		return bool(v)
	return true

func _person_exit_event(pid: int) -> int:
	var db := _autoload_node("ContentDB")
	if db != null and db.has_method("get_person_exit_event"):
		var v: Variant = db.call("get_person_exit_event", pid)
		if (v is int or v is float) and int(v) >= 0:
			return int(v)
	var path: String = AssetLoader.resolve("content/person_exit.json")
	if not FileAccess.file_exists(path):
		return -1
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return -1
	var entries_v: Variant = (parsed as Dictionary).get("entries", [])
	if not (entries_v is Array):
		return -1
	for e in (entries_v as Array):
		if e is Dictionary and int((e as Dictionary).get("person_id", -1)) == pid:
			return int((e as Dictionary).get("event_id", -1))
	return -1

func _leave_warn(text: String) -> void:
	if ui != null and ui.has_method("is_skipping") and bool(ui.is_skipping()):
		if ui.has_method("record_skip_gain"):
			ui.record_skip_gain(text, "", "示")
		return
	if ui != null and ui.has_method("ui_wait"):
		await ui.ui_wait(text)

## fightaction()：src: dream_v2_zh.lua:33196：主角原地出招动作演出
func _fn_fightaction(_args: Array) -> Dictionary:
	if _is_skipping_fx():
		return _fn_ok("fightaction()：跳过演出，立即完成", null, PLANE_ENGINE)
	if ui != null and ui.has_method("ui_fightaction"):
		await ui.ui_fightaction()
		return _fn_ok("fightaction()：主角出招动作演出完成", null, PLANE_ENGINE, "序列帧由地图层播放")
	return _fn_ok("fightaction()：无地图演出宿主，零延迟完成", null, PLANE_ENGINE, "原版 LoadFight + 出招帧序列依赖贴图层")

## 成就桥接（转发 AchievementsSystem）
func _fn_ach_pre_unlock(args: Array) -> Dictionary:
	var ach_id := _arg_text(args, 0)
	var r: Dictionary = AchievementsScript.pre_unlock(ach_id)
	return _fn_ok(String(r.get("detail", "")), null, PLANE_LOGIC, "" if bool(r.get("ok", false)) else String(r.get("detail", "")))

func _fn_ach_unlock(args: Array) -> Dictionary:
	var ach_id := _arg_text(args, 0)
	var r: Dictionary = AchievementsScript.unlock(ach_id, _ctx.base)
	if bool(r.get("newly_unlocked", false)):
		var names: Array = [String(r.get("display_name", ach_id))]
		await _show_ach_toasts(names)
	var ok := bool(r.get("ok", false))
	var note := ""
	if not ok:
		note = "未知成就 id，原版直接返回"
	return _fn_ok(String(r.get("detail", "")), null, PLANE_LOGIC, note)

func _fn_ach_flush() -> Dictionary:
	var r: Dictionary = AchievementsScript.flush(_ctx.base)
	var names: Array = []
	for nm in r.get("unlocked", []):
		names.append(String(nm))
	await _show_ach_toasts(names)
	return _fn_ok(String(r.get("detail", "")), null, PLANE_LOGIC)

func _show_ach_toasts(names: Array) -> void:
	for nm in names:
		var text := "成就解锁：【%s】" % String(nm)
		if ui != null and ui.has_method("ui_gain_toast"):
			await ui.ui_gain_toast(text, "", "成")
		elif ui != null and ui.has_method("record_skip_gain"):
			ui.record_skip_gain(text, "", "成")

## 89824–89852。查询不修改成就记录，只有完整通关校验通过后才预解锁。
func _xiang_ending_achievement() -> String:
	match int(_ctx.base.get("畅想", -1)):
		2: return "五毒俱全" if _ctx.attrib(0, "个人觉醒") >= 11111 else ""
		121: return "通与不通"
		645: return "苦尽甘来"
		143, 155, 585, 592: return "连体万岁"
	return ""

## GameOver()：src: dream_v2_zh.lua:89804（15 天书通关校验 + 成就解锁 + 结局演出）
func _fn_game_over_main() -> Dictionary:
	var books := int(_ctx.base.get("天书数量", 0))
	if books != 15:
		await _fn_say(["检测到你存在作弊情况，游戏将退出。如有疑问请向游戏制作者反馈。"], "say")
		_fn_game_over_quit()
		return _fn_ok("GameOver()：天书数量 %d（未满 15），按原版走退出分支" % books, null, PLANE_ENGINE)
	var j := _line_count(1)
	var e := _line_count(2)
	var o := _line_count(3)
	if not (14 <= j + e + o):
		await _fn_say(["检测到你存在作弊情况，游戏将退出。如有疑问请向游戏制作者反馈。"], "say")
		_fn_game_over_quit()
		return _fn_ok("GameOver()：checkline(14) 未通过（正线 %d + 邪线 %d + 中线 %d），走退出分支" % [j, e, o], null, PLANE_ENGINE)
	var one_meng := int(_ctx.base.get("一梦", 0))
	var mode := int(_ctx.base.get("模式", 0))
	if one_meng == 1:
		AchievementsScript.pre_unlock("一梦无回")
	elif mode < 2:
		AchievementsScript.pre_unlock("逐梦江湖")
	elif mode < 4:
		AchievementsScript.pre_unlock("游戏江湖")
	if j == 14:
		AchievementsScript.pre_unlock("正气凛然")
	elif e == 14:
		AchievementsScript.pre_unlock("恶贯满盈")
	var exclusive := _xiang_ending_achievement()
	if not exclusive.is_empty():
		AchievementsScript.pre_unlock(exclusive)
	var fl: Dictionary = AchievementsScript.flush(_ctx.base)
	var names: Array = []
	for nm in fl.get("unlocked", []):
		names.append(String(nm))
	await _show_ach_toasts(names)
	# 结局演出（对照 L89804 的指令序列；CD 部分按现有 opcode 语义执行）
	await call_op(3, [104, 3, 0, 0, 0, 0, 0, 0, 0, 0, -2, -2, -2])
	_ctx.set_s(-2, 24, 20, 2, 5098)
	_ctx.set_s(-2, 24, 21, 2, 8250)
	await call_op(19, [25, 20])
	await call_op(40, [0])
	await call_op(13, [])
	await call_op(66, [172])
	await _fn_say(["很好，你终于完成了宿命之战，也没有枉费我兄弟二人对你的一番培养。", 255, 0], "TalkEx")
	await _fn_say(["拿全周目奖励了么？拿到本周目的『成就』了么？！", 256, 0], "TalkEx")
	await _fn_say(["师弟，让他先休息一下吧。如果有缘，咱们下周目见。", 255, 0], "TalkEx")
	await _fn_say(["对了，你们曾经说过，我来自龙之国度，这龙之国度到底在哪里呢？", 0, 1], "TalkEx")
	await _fn_say(["看到这面镜子了吗？你在镜子中看到的，就是龙之国度。", 256, 0], "TalkEx")
	await _fn_say(["回去吧，年轻人，回到真正的龙之国度。", 255, 0], "TalkEx")
	await _fn_say(["每一位龙的传人，都应该以国家的富强和民族的兴旺为己任，巨龙正在苏醒，巨龙终将腾飞！我要走了，龙之国度正需要我！", 0, 1], "TalkEx")
	await _fn_say(["恭喜你成功通过*逐梦江湖行*的考验！请休息片刻，新周目已可开启！", 608, 0, "门客"], "TalkEx")
	await call_op(40, [2])
	await call_op(30, [25, 20, 25, 19])
	await call_op(30, [25, 19, 21, 19])
	await call_op(62, [0, 0, 0, 0, 0, 0])
	return _fn_ok("GameOver()：15 天书通关校验通过（正线 %d / 邪线 %d / 中线 %d），成就已解锁 %d 项，结局演出完成" % [
		j, e, o, names.size()], null, PLANE_ENGINE, "ED 视频 / 周目记录 / 云同步属引擎层；结局对白与结局指令已执行")

## Game_Over()：src: dream_v2_zh.lua:1178（原版 error("QUIT") 强制退出；重制版返回主菜单）
func _fn_game_over_quit() -> Dictionary:
	_ctx.set_meta("game_over_requested", true)
	terminal = "title"
	_halt = true
	jump_requested.clear()
	if ui != null and ui.has_method("ui_game_over"):
		ui.ui_game_over()
	return _fn_ok("Game_Over()：游戏结束（单机版请求返回主菜单）", null, PLANE_ENGINE, "原版 error('QUIT') 结束进程")

## instruct_62 / GameOver 尾段通关结算：src: dream_v2_zh.lua:33413
## 校验 15 天书 + checkline(14) → ED 演出 / 结局面板（ui_ending）→ 返回标题 / 结束游戏。
func _fn_ending(_args: Array) -> Dictionary:
	var books := int(_ctx.base.get("天书数量", 0))
	if books != 15:
		await _fn_say(["检测到你存在作弊情况，游戏将退出。如有疑问请向游戏制作者反馈。"], "say")
		_fn_game_over_quit()
		return _fn_ok("instruct_62：天书数量 %d（未满 15），按原版走退出分支" % books, null, PLANE_ENGINE)
	var j := _line_count(1)
	var e := _line_count(2)
	var o := _line_count(3)
	if not (14 <= j + e + o):
		await _fn_say(["检测到你存在作弊情况，游戏将退出。如有疑问请向游戏制作者反馈。"], "say")
		_fn_game_over_quit()
		return _fn_ok("instruct_62：checkline(14) 未通过（正线 %d + 邪线 %d + 中线 %d），走退出分支" % [j, e, o], null, PLANE_ENGINE)
	var data := _build_ending_data()
	var cx_clear := int(_ctx.base.get("畅想", 0))
	if cx_clear > 0:
		XiangxiangUnlockScript.record_clear(cx_clear)
	var action := "title"
	if ui != null and ui.has_method("ui_ending"):
		action = String(await ui.ui_ending(data))
		_ctx.set_meta("ending_action", action)
	elif ui != null and ui.has_method("ui_game_over"):
		ui.ui_game_over()
		_ctx.set_meta("ending_action", "title")
	return _fn_ok("instruct_62：通关结局画面已呈现（选项 %s）" % action, null, PLANE_ENGINE,
		"ED 视频 / 周目记录 / 成就云端同步属引擎层；已解锁成就 %d 项" % (data.get("achievements", []) as Array).size())

## 通关结局展示数据（供 EndingPanel / 无头探针核对）
func _build_ending_data() -> Dictionary:
	var ach_names: Array[String] = []
	for rec in AchievementsScript.get_unlocked_list():
		if rec is Dictionary:
			var nm := String((rec as Dictionary).get("name", ""))
			if not nm.is_empty():
				ach_names.append(nm)
	var std_id := int(_ctx.base.get("标准", 0))
	var tpl_names := ["盖世神拳", "灵犀一指", "剑神一笑", "傲世狂刀", "奇门无双",
		"绝世天罡", "仁者无敌", "回天圣手", "毒手药王", "飒沓流星"]
	var tpl_name := "通用主角"
	var cx := int(_ctx.base.get("畅想", -1))
	if std_id >= 1 and std_id <= tpl_names.size():
		tpl_name = String(tpl_names[std_id - 1])
	elif cx > 0:
		var source_name := String(XiangxiangStart.ROLE_ALIAS.get(cx, _ctx.person_name(cx)))
		tpl_name = "畅想 · %s" % (source_name if not source_name.is_empty() else str(cx))
	return {
		"hero_name": _ctx.person_name(0),
		"standard": std_id,
		"template_name": tpl_name,
		"difficulty": int(_ctx.base.get("难度", 1)),
		"mode": int(_ctx.base.get("模式", 0)),
		"books": int(_ctx.base.get("天书数量", 0)),
		"achievements": ach_names,
		"ending_lines": [
			"十五天书已齐，宿命之战落下帷幕。",
			"南贤与北丑的十六年守护，终换来江湖的新篇。",
			"龙之国度在镜中显现，新的周目已可开启。",
		],
	}

# ------------------------------------------------------------------ 事件特效 / 音频 / 过场（eventfx）

## 原版 STORY 全局表（LDJ*/CC*/EVENT/VOICE/PATH）；静态数据，供 say(STORY.CCx) 动态对白求值。
var _story_table_data: Dictionary = {}

func _story_table() -> Dictionary:
	if not _story_table_data.is_empty():
		return _story_table_data
	var path := "res://assets/content/story_table.json"
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return {}
	var root: Dictionary = parsed
	var s: Variant = root.get("story", {})
	if not (s is Dictionary):
		return {}
	_story_table_data = s
	return _story_table_data

## 原版 CC 常量表：ContentDB 的 config_ini 展开值（键是 "Sys.ScreenW" 这类全名）+ Lua 派生的
## CC.* 常量（dream_v2_zh.lua:55880-56627、58503-58558）。只补齐能从源码核对的项；
## 依赖 CONFIG.Zoom1 的 FontSmall5 等未加，缺键仍由表达式层显式判「无法求值」。
func _cc_table() -> Dictionary:
	var raw: Dictionary = _ctx.config_values() if _ctx != null else {}
	var t: Dictionary = raw.duplicate(false)
	var sw := 1600.0
	var sh := 900.0
	if raw.has("Sys.ScreenW") and str(raw["Sys.ScreenW"]).strip_edges().is_valid_float():
		sw = float(str(raw["Sys.ScreenW"]))
	if raw.has("Sys.ScreenH") and str(raw["Sys.ScreenH"]).strip_edges().is_valid_float():
		sh = float(str(raw["Sys.ScreenH"]))
	var rate := minf(sw / 1600.0, sh / 900.0)   # CC.PICW=1600, CC.PICH=900
	var df := float(int(floor(minf(sw, sh) / 320.0 * 14.0)))
	var frame := 30.0
	if raw.has("Sys.FrameRate") and str(raw["Sys.FrameRate"]).strip_edges().is_valid_float():
		frame = float(str(raw["Sys.FrameRate"]))
	t["ScreenW"] = sw
	t["ScreenH"] = sh
	t["PICW"] = 1600.0
	t["PICH"] = 900.0
	t["RATE"] = rate
	t["Frame"] = frame
	t["DefaultFont"] = df
	t["SmallFont"] = df * 3.0 / 4.0
	t["FontBIG"] = float(int(floor(df * 1.45)))
	t["FontBig"] = float(int(floor(df * 1.3)))
	t["Fontbig"] = float(int(floor(df * 1.15)))
	t["Fontsmall"] = float(int(floor(df * 0.85)))
	t["FontSmall"] = float(int(floor(df * 0.7)))
	t["FontSmall2"] = float(int(floor(df * 0.65)))
	t["FontSmall3"] = float(int(floor(df * 0.635)))
	t["FontSmall4"] = float(int(floor(df * 0.9)))
	t["FontSmall6"] = float(int(floor(df * 0.4)))
	t["FontSmall7"] = float(int(floor(df * 0.6)))
	t["FontSmall8"] = float(int(floor(df * 0.8)))
	t["FontSMALL"] = float(int(floor(df * 0.55)))
	t["StartMenuFontSize"] = df
	t["NewGameFontSize"] = df
	t["RowPixel"] = float(int(floor(minf(sw, sh) / 100.0)))
	t["MenuBorderPixel"] = 8.0 * rate
	t["SingleLineHeight"] = df + 10.0 * rate
	# src: dream_v2_zh.lua:58545-58551 & 63101（双儿事件 690 等菜单事件直接依赖）
	t["MainMenuX"] = 10.0 * rate
	t["MainMenuY"] = 10.0 * rate
	t["MainSubMenuX"] = float(t["MainMenuX"]) + 6.0 * float(t["MenuBorderPixel"]) + df * 2.0
	t["MainSubMenuY"] = float(t["MainMenuY"])
	t["MenuSelectBox"] = 0
	t["TeamNum"] = EventContext.TEAM_NUM
	t["MyThingNum"] = EventContext.MY_THING_NUM
	t["KfNum"] = EventContext.KF_NUM
	# 事件表使用的 CC.EVB*（Lua 57690 起），含坐标键、觉醒功法字段和剧情选项。
	t["EVB1"] = "人X1"
	t["EVB2"] = "人Y1"
	t["EVB25"] = "１你好，偶是来自未来的门客！偶的任务是让在你身体里沉睡的力量觉醒！"
	t["EVB28"] = "是否要观看战斗影像？"
	t["EVB33"] = "１最强人物模拟战斗影像－－－－Ｈ第一场：张三丰对决东方不败"
	t["EVB34"] = "１最强人物模拟战斗影像－－－－Ｈ第二场：张三丰对决扫地神僧"
	t["EVB35"] = "１最强人物模拟战斗影像－－－－Ｈ第三场：张三丰对决黄裳"
	t["EVB36"] = "１最强人物模拟战斗影像－－－－Ｈ第四场：东方不败对决黄裳"
	t["EVB37"] = "１最强人物模拟战斗影像－－－－Ｈ第五场：东方不败对决扫地神僧"
	t["EVB38"] = "１最强人物模拟战斗影像－－－－Ｈ第六场：黄裳对决扫地神僧"
	t["EVB39"] = "１太强了！我好像领悟到什么了.........."
	t["EVB40"] = "武功2"
	t["EVB41"] = "武功等级2"
	t["EVB42"] = "名称"
	t["EVB43"] = "风林火山功"
	t["EVB44"] = "攻击力10"
	t["EVB45"] = "武功动画&音效"
	t["EVB46"] = "你领悟了绝技--风林火山功"
	t["EVB47"] = "主角获得称号--觉醒之苍龙"
	t["EVB48"] = "１其实你的力量还可以进一步觉醒！要想得到最后的能力，就去见那个人吧！偶已经把封印之卷轴交给他了！他会指引你完成最后的试炼！"
	t["EVB50"] = "１很好，偶的任务完成了，再见！"
	t["EVB51"] = "１嗯，好像还不是时候，再去江湖上闯荡一番再来吧！"
	t["EVB66"] = "１是否想直接挑战十五大高手？"
	t["EVB67"] = "要直接挑战吗？"
	t["EVB69"] = "１恭喜你战胜了十五大，那么－－－－"
	t["EVB70"] = "１没关系，再去好好准备一下吧！"
	t["EVB91"] = "无忌，太师父再传你一套Ｒ太极拳剑Ｗ！看好了！"
	t["EVB157"] = "少侠，我们又见面了，看来你的能力已经完全觉醒了！以你现在的实力，可以算得上是江湖中一位绝顶高手了！"
	t["EVB158"] = "当初在这里观看四大高手比武时，是否觉得不能参予其中有点遗憾呢？"
	t["EVB160"] = "嗯，很好，年轻人就该有这样的斗志！那么，现在就来弥补这个缺憾吧！"
	t["EVB161"] = "昔日在这华山之上，曾有过数次论剑，都由当时Ｇ五位绝顶高手Ｗ参予，胜者将获得Ｒ武功天下第一Ｗ之称号！"
	t["EVB162"] = "以当今世上高手来算，五绝当由Ｒ少林的扫地僧，武当的张三丰，日月神教的东方不败，编写万寿道藏的黄裳和后起一辈人物之魁首－－也就是你Ｗ来组成"
	t["EVB163"] = "好，３Ｇ新华山论剑Ｗ９－－－－－－－１开战！！！！！！！"
	t["EVB196"] = "１恭喜你终于获得Ｒ武功天下第一Ｗ的称号！Ｈ凭你现在的修为，要完成你所背负的使命相信也不是什么难事了！偶会在龙之国度等待你的归来，再见......"
	t["EVB205"] = "小子，你终于来了，在这里等你半天了！"
	# Round 8：原版 CC 常量（头像/情侣/装束羁绊表 + 成就系统初始化标记）
	t["CLDY"] = CC_CLDY.duplicate(true)
	t["COUPLEID"] = CC_COUPLEID.duplicate(true)
	t["AchievementsInited"] = 1
	t["AchievementsChanged"] = 0
	t["SkipSay"] = 0
	# 共享持久字典：事件里 CC.WarArg1 / CC.Teammate 等赋值写回 EventContext.cc_vars，
	# 跨事件、跨战斗与存档往返均保留（Round 9）。
	if _ctx != null:
		for k in t.keys():
			if not _ctx.cc_vars.has(k):
				_ctx.cc_vars[k] = t[k]
		# 9903/9904 用 CC.COUPLEID[畅想] 判定绑定；普通角色在这张稀疏表中的结果就是 nil。
		var cx := int(_ctx.base.get("畅想", -1))
		if not CC_COUPLEID.has(cx):
			_ctx.cc_vars["COUPLEID"][cx] = null
		return _ctx.cc_vars
	return t

func _scene_tree() -> SceneTree:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return loop as SceneTree
	return null

## 取 / 懒创建事件 FX 覆盖层：挂到 SceneTree.root，名字 "EventFxLayer" 复用。
## 不用 autoload 标识符（--check-only / --script 无头自测同样可用）。
func _default_frame_ms() -> float:
	var game_node := _autoload_node("Game")
	if game_node != null:
		var st_v: Variant = game_node.get("settings")
		if st_v != null:
			var fm_v: Variant = st_v.get("frame_ms")
			if fm_v != null:
				return clampf(float(fm_v), 10.0, 100.0)
	return float(_cc_table().get("Frame", 30.0))

func _fx_layer() -> Variant:
	if _fx != null and is_instance_valid(_fx):
		_fx.set("frame_ms", _default_frame_ms())
		return _fx
	var tree := _scene_tree()
	if tree == null or tree.root == null:
		return null
	var node: Node = tree.root.get_node_or_null("EventFxLayer")
	if node == null:
		node = FxLayerScript.new()
		node.name = "EventFxLayer"
		tree.root.add_child(node)
	if not (node is CanvasLayer):
		return null
	var cc := _cc_table()
	node.set("frame_ms", _default_frame_ms())
	node.set("screen_size", Vector2(float(cc.get("ScreenW", 1600.0)), float(cc.get("ScreenH", 900.0))))
	_fx = node
	return _fx

## 取 autoload 节点（AudioManager 等）；不存在返回 null（不直接写 autoload 标识符，便于无头自测）
func _autoload_node(node_name: String) -> Node:
	var tree := _scene_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(node_name)

## 原版 0xRRGGBB 颜色整数 → Godot Color
func _fx_color(v: Variant, fallback: int = 0xECC828) -> Color:
	var n := fallback
	if v is int or v is float:
		n = int(v)
	elif v is String and (v as String).strip_edges().is_valid_hex_number():
		n = (v as String).strip_edges().hex_to_int()
	n = n & 0xFFFFFF
	return Color(float((n >> 16) & 0xFF) / 255.0, float((n >> 8) & 0xFF) / 255.0, float(n & 0xFF) / 255.0, 1.0)

func _is_skipping_fx() -> bool:
	return fx_speed <= 0.0 or (ui != null and ui.has_method("is_skipping") and bool(ui.is_skipping()))

func restore_fx_after_skip() -> void:
	fx_speed = 1.0
	var fx: Variant = _fx_layer()
	if fx != null:
		if fx.has_method("clear_all"):
			fx.call("clear_all")
		if fx.has_method("clear_ephemeral"):
			fx.call("clear_ephemeral")
		if fx.has_method("fade"):
			fx.call("fade", 0.0, false, 0.0)
	if _ctx != null:
		_ctx.darkness = 0

func _format_item_change(tid: int, num: int) -> Dictionary:
	var tname: String = _ctx.thing_name(tid)
	var msg: String = ("得到物品【%s】× %d" % [tname, num]) if num > 0 else ("失去物品【%s】× %d" % [tname, absi(num)])
	var icon_rel: String = ("items/thing/%d.png" % tid) if tid >= 0 else ""
	return {"text": msg, "icon_rel": icon_rel}

func _flush_skip_before_battle() -> void:
	if ui != null and ui.has_method("flush_skip_before_battle"):
		await ui.flush_skip_before_battle()
	else:
		_reset_skip_on_pause()

func _reset_skip_on_pause() -> void:
	if ui != null and ui.has_method("end_skip"):
		ui.call("end_skip")
	elif _is_skipping_fx() and ui != null and ui.has_method("is_skipping") and bool(ui.is_skipping()):
		restore_fx_after_skip()

## 毫秒等待（按 fx_speed 缩放；fx_speed<=0 或跳过演出时不等待）
func _wait_seconds(ms: float) -> float:
	if ms <= 0.0 or _is_skipping_fx():
		return 0.0
	return (ms / 1000.0) / fx_speed

func _wait_ms(ms: float) -> void:
	var secs := _wait_seconds(ms)
	if secs <= 0.0:
		return
	var tree := _scene_tree()
	if tree == null:
		return
	await tree.create_timer(secs, true).timeout

## 原版 stringlen：半角字符宽 1、全角字符宽 2（用于居中与竖排偏移）
func _char_units(ch: String) -> int:
	if ch.is_empty():
		return 0
	var cp := ch.unicode_at(0)
	return 1 if cp < 0x80 else 2

func _display_units(text: String) -> int:
	var units := 0
	for i in text.length():
		units += _char_units(text.substr(i, 1))
	return units

## lib.Delay(ms)：原版引擎原生阻塞延时（dream_v2_zh.lua:29158-29205 等按毫秒使用）
func _fn_delay(args: Array) -> Dictionary:
	var ms := 0.0
	if not args.is_empty() and (args[0] is int or args[0] is float):
		ms = float(args[0])
	if ms <= 0.0 or _is_skipping_fx():
		return _fn_ok("lib.Delay(%s)：参数为 0 或跳过演出，不等待" % _value_text(args[0] if not args.is_empty() else null), null, PLANE_ENGINE)
	await _wait_ms(ms)
	var scaled := "" if is_equal_approx(fx_speed, 1.0) else "（FX 时间缩放 ×%s）" % str(fx_speed)
	return _fn_ok("lib.Delay(%d)：已等待 %d ms%s" % [int(round(ms)), int(round(ms)), scaled], null, PLANE_ENGINE,
		"等待由 SceneTree 计时器实现；原版为引擎阻塞延时")

## Cls(x1,y1,x2,y2)：清绘制层（src: dream_v2_zh.lua:31326）
func _fn_cls(args: Array) -> Dictionary:
	var fx: Variant = _fx_layer()
	if fx == null:
		return _fn_fail(PLANE_ENGINE, "Cls(…)", "FX 层不可用（无 SceneTree / root）")
	if args.is_empty() or args[0] == null:
		fx.clear_all()
		return _fn_ok("Cls()：事件绘制层已清空", null, PLANE_ENGINE,
			"原版 Cls 还会按 JY.Status 重绘场景底图；本实现底图由场景节点保持，只清事件 FX 覆盖层")
	var x1 := _arg(args, 0, 0)
	var y1 := _arg(args, 1, 0)
	var x2 := _arg(args, 2, 0)
	var y2 := _arg(args, 3, 0)
	fx.clear_rect(Rect2(minf(x1, x2), minf(y1, y2), absf(x2 - x1), absf(y2 - y1)))
	return _fn_ok("Cls(%d,%d,%d,%d)：清除该范围内的文字项" % [x1, y1, x2, y2], null, PLANE_ENGINE,
		"局部 Cls 只清文字项；FillColor 矩形不随局部 Cls 清除")

## ShowScreen(flag)：提交绘制缓冲（src: dream_v2_zh.lua:23923）。本实现绘制即时生效。
func _fn_show_screen(args: Array) -> Dictionary:
	var fx: Variant = _fx_layer()
	if fx == null:
		return _fn_fail(PLANE_ENGINE, "ShowScreen(…)", "FX 层不可用（无 SceneTree / root）")
	fx.refresh()
	return _fn_ok("ShowScreen(%s)：绘制层已刷新" % ("无参" if args.is_empty() else _value_text(args[0])), null, PLANE_ENGINE,
		"本重制版每次绘制即时生效，ShowScreen 仅触发重绘；原版先画缓冲再由此提交显示")

## ShowSlow(a,b) / lib.ShowSlow(a,b)：a=帧数，b=1 淡出到黑 / b=0 自黑淡入。
## src: dream_v2_zh.lua:48105 外壳（Restart==1 直接返回）→ lib.ShowSlow（原生函数）。
## lib.ShowSlow 的内部时长单位不在 Lua 源码里；按事件里 15/20/50 的典型帧数用法解释为「帧数×CC.Frame」。
func _fn_show_slow(args: Array) -> Dictionary:
	if _ctx.restart == 1:
		return _fn_ok("ShowSlow(%s)：Restart=1，原版直接返回" % _value_text(args), null, PLANE_ENGINE)
	var frames := 20.0
	if not args.is_empty() and (args[0] is int or args[0] is float):
		frames = float(args[0])
	var dark := _arg(args, 1, 0) == 1
	var fx: Variant = _fx_layer()
	if fx == null:
		return _fn_fail(PLANE_ENGINE, "ShowSlow(%d, %d)" % [int(frames), 1 if dark else 0], "FX 层不可用（无 SceneTree / root）")
	var skipping: bool = _is_skipping_fx()
	var eff_frames: float = 0.0 if skipping else frames
	var eff_speed: float = 0.0 if skipping else fx_speed
	await fx.fade(eff_frames, dark, eff_speed)
	var secs := 0.0
	if eff_frames > 0.0 and eff_speed > 0.0:
		secs = eff_frames * _default_frame_ms() / 1000.0 / eff_speed
	return _fn_ok("ShowSlow(%d, %d)：%s（%.2f 秒）" % [int(frames), 1 if dark else 0, "淡出到黑" if dark else "自黑淡入", secs],
		null, PLANE_ENGINE, "lib.ShowSlow 为原生函数；按「帧数×CC.Frame」换算时长属推断，b=1 淡出、b=0 淡入")

## TurnLight(flag)：src: dream_v2_zh.lua:31881
## Restart==1 返回；delay=flag or 20（Lua 里 0 为真值 → flag=0 时 delay=0）；Cls；Darkness=0；ShowSlow(delay,0)；GetKey
func _fn_turn_light(args: Array) -> Dictionary:
	if _ctx.restart == 1:
		return _fn_ok("TurnLight：Restart=1，原版直接返回", null, PLANE_ENGINE)
	var delay := 20
	if not args.is_empty() and (args[0] is int or args[0] is float):
		delay = int(args[0])
	var fx: Variant = _fx_layer()
	if fx == null:
		return _fn_fail(PLANE_ENGINE, "TurnLight(%d)" % delay, "FX 层不可用（无 SceneTree / root）")
	fx.clear_all()
	_ctx.darkness = 0
	if ui != null and ui.has_method("ui_cutscene_refresh_slots"):
		ui.ui_cutscene_refresh_slots()
	var skipping: bool = _is_skipping_fx()
	await fx.fade(0.0 if skipping else float(delay), false, 0.0 if skipping else fx_speed)
	return _fn_ok("TurnLight(%d)：清绘制层、Darkness=0、淡入 %d 帧" % [delay, delay], null, PLANE_ENGINE,
		"lib.GetKey() 按轮询语义处理（不等待按键）")

## TurnDark(flag)：src: dream_v2_zh.lua:31898
## Restart==1 返回；delay=flag or 20；ShowSlow(delay,1)；Darkness=1
func _fn_turn_dark(args: Array) -> Dictionary:
	if _ctx.restart == 1:
		return _fn_ok("TurnDark：Restart=1，原版直接返回", null, PLANE_ENGINE)
	var delay := 20
	if not args.is_empty() and (args[0] is int or args[0] is float):
		delay = int(args[0])
	var fx: Variant = _fx_layer()
	if fx == null:
		return _fn_fail(PLANE_ENGINE, "TurnDark(%d)" % delay, "FX 层不可用（无 SceneTree / root）")
	var skipping: bool = _is_skipping_fx()
	await fx.fade(0.0 if skipping else float(delay), true, 0.0 if skipping else fx_speed)
	_ctx.darkness = 1
	return _fn_ok("TurnDark(%d)：淡出 %d 帧、Darkness=1" % [delay, delay], null, PLANE_ENGINE,
		"lib.ShowSlow 帧数→秒按 CC.Frame 换算属推断")

## PlayMIDI(id)：src: dream_v2_zh.lua:23844
## JY.CurrentMIDI=id；JY.EnableMusic==0 返回；0 <= id 时 lib.PlayMIDI(string.format(CC.MIDIFile,id))
## CC.MIDIFile = "GAME%02d.opus"（assets/audio/bgm/GAME<NN>.ogg，AudioManager 归一化同口径）。
func _fn_play_midi(args: Array) -> Dictionary:
	var midi_id := _arg(args, 0, -1)
	var cfg := _ctx.config_values()
	if str(cfg.get("Sys.EnableMusic", "1")).strip_edges() == "0":
		return _fn_ok("PlayMIDI(%d)：Sys.EnableMusic=0，原版不播放" % midi_id, null, PLANE_ENGINE, "音乐已在配置中关闭")
	if midi_id < 0:
		return _fn_ok("PlayMIDI(%d)：id<0，原版只记录当前曲目、不调用 lib.PlayMIDI" % midi_id, null, PLANE_ENGINE,
			"JY.CurrentMIDI 字段未在 EventContext 建模")
	var bgm := "GAME%02d" % midi_id
	var am := _autoload_node("AudioManager")
	if am == null or not am.has_method("play_bgm"):
		return _fn_fail(PLANE_ENGINE, "PlayMIDI(%d → %s)" % [midi_id, bgm], "AudioManager 未挂载（无头 / 测试场景）")
	am.call("play_bgm", bgm)
	return _fn_ok("PlayMIDI(%d) → AudioManager.play_bgm(\"%s\")" % [midi_id, bgm], null, PLANE_ENGINE,
		"缺曲由 AudioManager 静默停止；JY.CurrentMIDI 未建模")

## PlayWavAtk(id)：src: dream_v2_zh.lua:23865
## JY.EnableSound==0 返回；0 <= id 时 lib.PlayWAV(string.format(CC.ATKFile,id))；CC.ATKFile="Atk%02d.wav"。
func _fn_play_wav_atk(args: Array) -> Dictionary:
	var atk_id := _arg(args, 0, -1)
	var cfg := _ctx.config_values()
	if str(cfg.get("Sys.EnableSound", "1")).strip_edges() == "0":
		return _fn_ok("PlayWavAtk(%d)：Sys.EnableSound=0，原版不播放" % atk_id, null, PLANE_ENGINE, "音效已在配置中关闭")
	if atk_id < 0:
		return _fn_ok("PlayWavAtk(%d)：id<0，原版不播放" % atk_id, null, PLANE_ENGINE)
	var sfx := "Atk%02d" % atk_id
	var am := _autoload_node("AudioManager")
	if am == null or not am.has_method("play_sfx"):
		return _fn_fail(PLANE_ENGINE, "PlayWavAtk(%d → %s.wav)" % [atk_id, sfx], "AudioManager 未挂载（无头 / 测试场景）")
	am.call("play_sfx", sfx)
	return _fn_ok("PlayWavAtk(%d) → AudioManager.play_sfx(\"%s\")" % [atk_id, sfx], null, PLANE_ENGINE,
		"缺文件由 AudioManager 静默跳过")

## DrawStringV(x,y,str,color,size,offy,delay)：竖排逐字显示（src: dream_v2_zh.lua:35864）
## 每字：DrawStr(x+(2-w)*size/4, y+(size+offy)*i)；ShowScreen；Delay(delay)；GetKey。文字留在绘制层直到 Cls。
func _fn_draw_string_v(args: Array) -> Dictionary:
	if _ctx.restart == 1:
		return _fn_ok("DrawStringV：Restart=1，原版直接返回", null, PLANE_ENGINE)
	var x := _arg(args, 0, 0)
	var y := _arg(args, 1, 0)
	var text := _arg_text(args, 2)
	var color := _fx_color(args[3] if args.size() > 3 else null, 0xECC828)
	var cc := _cc_table()
	var size := _arg(args, 4, int(cc.get("DefaultFont", 39.0)))
	var offy := _arg(args, 5, 5)
	var delay := _arg(args, 6, 0)
	var fx: Variant = _fx_layer()
	if fx == null:
		return _fn_fail(PLANE_ENGINE, "DrawStringV(%d, %d, \"%s\", …)" % [x, y, text], "FX 层不可用（无 SceneTree / root）")
	var chars: Array[String] = []
	for ci in text.length():
		chars.append(text.substr(ci, 1))
	if chars.is_empty():
		return _fn_ok("DrawStringV：空字符串，无绘制", null, PLANE_ENGINE)
	var y0 := float(y)
	if y == -1:
		var total_h := float(size * chars.size() + offy * (chars.size() - 1))
		y0 = (float(cc.get("ScreenH", 900.0)) - total_h) / 2.0
	for i in chars.size():
		var ch := chars[i]
		var w := _char_units(ch)
		var x_off := (2.0 - float(w)) * float(size) / 4.0
		fx.add_text(float(x) + x_off, y0 + float(size + offy) * float(i), ch, color, float(size))
		if delay > 0 and not _is_skipping_fx():
			await _wait_ms(float(delay))
	return _fn_ok("DrawStringV(%d, %d, \"%s\")：竖排逐字显示 %d 字（size=%d，offy=%d，逐字间隔 %d ms）" % [
		x, y, text, chars.size(), size, offy, delay], null, PLANE_ENGINE,
		"半角宽 1 / 全角宽 2 估算字宽；文字留在绘制层直到 Cls；y=-1 时垂直居中；delay 按毫秒")

## FloatText(str,color,size,flag,flag2)：屏幕中央浮动文字（src: dream_v2_zh.lua:35801）
## 25 帧，每帧 y_off=i*2（flag 为真则反向），绘制在 (ScreenW/2 - stringlen*size/4, ScreenH/2-hb-y_off-110)，
## 每帧 WarDelay(flag2)（默认 30ms）；第 25 帧先画再 Cls() → 末帧不可见。
func _fn_float_text(args: Array) -> Dictionary:
	if _ctx.darkness == 1:
		return _fn_ok("FloatText(…)：Darkness=1，原版不显示", null, PLANE_ENGINE)
	var text := _arg_text(args, 0)
	var cc := _cc_table()
	var color := _fx_color(args[1] if args.size() > 1 else null, 0xECC828)
	var size := _arg(args, 2, int(cc.get("DefaultFont", 39.0)))
	var rev := false
	if args.size() > 3 and args[3] != null and not (args[3] is bool and args[3] == false):
		rev = true   # Lua: if flag then（0 也是真值）
	var flag2 := _arg(args, 4, 30)
	var fx: Variant = _fx_layer()
	if fx == null:
		return _fn_fail(PLANE_ENGINE, "FloatText(\"%s\", …)" % text, "FX 层不可用（无 SceneTree / root）")
	var hb := float(_ctx.get_s(_ctx.cur_scene, int(_ctx.base.get("人X1", 0)), int(_ctx.base.get("人Y1", 0)), 4))
	if str(_ctx.config_values().get("Sys.Zoom", "100")).strip_edges() != "1":
		hb *= 2.0
	var x1 := float(cc.get("ScreenW", 1600.0)) / 2.0
	var y1 := float(cc.get("ScreenH", 900.0)) / 2.0 - hb
	var units := _display_units(text)
	var len := 25
	if not _is_skipping_fx():
		for i in range(1, len + 1):
			if i == len:
				fx.clear_all()
			else:
				var y_off := float(i * 2)
				if rev:
					y_off = float(2 * (len - i))
				fx.set_ephemeral_text(text, x1 - float(units) * float(size) / 4.0, y1 - y_off - 110.0, color, float(size))
			if flag2 > 0:
				await _wait_ms(float(flag2))
	fx.clear_ephemeral()
	fx.refresh()
	return _fn_ok("FloatText(\"%s\")：25 帧上浮显示（每帧 %d ms）" % [text, flag2], null, PLANE_ENGINE,
		"位置按 GetS(…,4) 与 Sys.Zoom 估算；以 FX 叠加文字替代原版保存/恢复整屏画面")

## lib.FillColor(x1,y1,x2,y2,color[,alpha])：往绘制层填矩形（alpha 0..255；见 src: dream_v2_zh.lua:29158 alpha=128）
func _fn_fill_color(args: Array) -> Dictionary:
	var fx: Variant = _fx_layer()
	if fx == null:
		return _fn_fail(PLANE_ENGINE, "lib.FillColor(…)", "FX 层不可用（无 SceneTree / root）")
	var x1 := _arg(args, 0, 0)
	var y1 := _arg(args, 1, 0)
	var x2 := _arg(args, 2, 0)
	var y2 := _arg(args, 3, 0)
	var color := _fx_color(args[4] if args.size() > 4 else null, 0x000000)
	var alpha_raw := 255.0
	if args.size() > 5 and (args[5] is int or args[5] is float):
		alpha_raw = float(args[5])
	fx.add_rect(float(x1), float(y1), float(x2), float(y2), color, alpha_raw / 255.0)
	return _fn_ok("lib.FillColor(%d,%d,%d,%d, #%06X, a=%d)：已填充绘制层矩形" % [x1, y1, x2, y2, int(color.r * 255.0) * 65536 + int(color.g * 255.0) * 256 + int(color.b * 255.0), int(alpha_raw)],
		null, PLANE_ENGINE, "alpha 按 0..255 折算；绘制项保留到 Cls / TurnLight")

## GetItem(thingid,num)：src: dream_v2_zh.lua:31470
## JY.Thing[thingid]==nil 直接返回；instruct_32(thingid,num)；与 instruct_2 同通道提示并支持跳过期间摘要。
func _fn_get_item(args: Array) -> Dictionary:
	var gi_tid := _arg(args, 0, -1)
	var gi_num := _arg(args, 1, 0)
	if not _ctx.things.has(gi_tid):
		return _fn_ok("GetItem(%d, %+d)：JY.Thing 中无此物品，原版直接返回" % [gi_tid, gi_num], null)
	var gi_eff: Dictionary = _call_op_sync(32, [gi_tid, gi_num])
	var gi_info: Dictionary = _format_item_change(gi_tid, gi_num)
	var gi_text := String(gi_info.get("text", ""))
	var head := "GetItem(%d, %+d) → instruct_32：%s；提示「%s」" % [gi_tid, gi_num, String(gi_eff.get("detail", "")), gi_text]
	if bool(gi_eff.get("ok", false)) and gi_num != 0 and ui != null and ui.has_method("ui_gain_toast"):
		await ui.ui_gain_toast(gi_text, String(gi_info.get("icon_rel", "")), "物")
		return _fn_ok(head + "，已提示", null, PLANE_ENGINE)
	var cc := _cc_table()
	var font := float(cc.get("DefaultFont", 39.0))
	var px := float(cc.get("ScreenW", 1600.0)) / 2.0 - float(_display_units(gi_text)) * font / 4.0
	var fx: Variant = _fx_layer()
	if ui != null and ui.has_method("ui_wait") and fx != null:
		fx.set_ephemeral_text(gi_text, px, 360.0, _fx_color(0xFC9410), font)
		await ui.ui_wait(gi_text)
		fx.clear_ephemeral()
		fx.refresh()
		return _fn_ok(head + "，已等待按键", null, PLANE_ENGINE, "用 UI 宿主按键等待替代原版 DrawStrBoxWaitKey 提示框")
	if fx != null and not _is_skipping_fx():
		fx.set_ephemeral_text(gi_text, px, 360.0, _fx_color(0xFC9410), font)
		await _wait_ms(1500.0)
		fx.clear_ephemeral()
		fx.refresh()
	return _fn_ok(head, null, PLANE_ENGINE, "无 UI 宿主：提示以 FX 文字短暂显示（1.5 秒），不等待按键")

## ClonePerson(id, personid_2, flag, add)：src: dream_v2_zh.lua:38995
## 公共字段无条件从源复制；flag==0 复制全部战斗数值（生命/内力=源最大值）；flag==1 生成 1 级模板；
## flag==556 假身分支依赖 SkillT.MaxNum / 参悟学（未导出）→ 保留未接。
func _fn_clone_person(args: Array) -> Dictionary:
	var cp_dst := _arg(args, 0, -1)
	var cp_src := _arg(args, 1, -1)
	var cp_flag := _arg(args, 2, 0)
	var cp_add := _arg(args, 3, 0)
	if cp_dst < 0 or cp_src < 0 or cp_dst == cp_src:
		return _fn_fail(PLANE_UNWIRED, "ClonePerson(%d, %d, %d, %d)" % [cp_dst, cp_src, cp_flag, cp_add], "人物下标非法或源/目标相同")
	if cp_flag != 0 and cp_flag != 1:
		return _fn_fail(PLANE_UNWIRED, "ClonePerson(%d, %d, flag=%d)" % [cp_dst, cp_src, cp_flag],
			"flag=%d 分支未接线（flag=556 假身分支依赖 SkillT.MaxNum 与参悟字段；其它 flag 原版仅复制公共字段）" % cp_flag)
	if not _ctx.persons.has(cp_dst) or not _ctx.persons.has(cp_src):
		return _fn_fail(PLANE_UNWIRED, "ClonePerson(%d, %d, …)" % [cp_dst, cp_src],
			"JY.Person 中缺少目标(%d)或源(%d)记录" % [cp_dst, cp_src])
	var src_rec: Dictionary = _ctx.person(cp_src)
	var dst_rec: Dictionary = _ctx.person(cp_dst)
	var cp_copy := func(k: String) -> void:
		_ctx.set_attrib(cp_dst, k, _ctx.attrib(cp_src, k))
	# —— 公共字段 ——
	for k in ["代号", "头像代号", "生命增长", "无用", "性别"]:
		cp_copy.call(k)
	for k in ["姓名", "外号"]:
		dst_rec[k] = String(src_rec.get(k, ""))
	for k in ["武器", "副手", "防具", "辅助装备"]:
		_ctx.set_attrib(cp_dst, k, -1)
	for i in range(1, 6):
		for k in ["出招动画帧数", "出招动画延迟", "武功音效延迟"]:
			cp_copy.call("%s%d" % [k, i])
	for i in range(1, EventContext.KF_NUM + 1):
		cp_copy.call("武功%d" % i)
		cp_copy.call("武功等级%d" % i)
	for i in range(1, 5):
		cp_copy.call("携带物品%d" % i)
		cp_copy.call("携带物品数量%d" % i)
		cp_copy.call("天赋外功%d" % i)
	for k in ["天赋内功", "天赋轻功", "畅想分阶", "特色指令"]:
		cp_copy.call(k)
	if cp_flag == 0:
		for k in ["等级", "生命最大值", "内力最大值"]:
			cp_copy.call(k)
		_ctx.set_attrib(cp_dst, "生命", _ctx.attrib(cp_src, "生命最大值"))
		_ctx.set_attrib(cp_dst, "内力", _ctx.attrib(cp_src, "内力最大值"))
		for k in ["攻击力", "防御力", "轻功", "医疗能力", "用毒能力", "解毒能力", "拳掌功夫", "指法技巧",
				"御剑能力", "耍刀技巧", "特殊兵器", "暗器技巧", "武学常识", "攻击带毒", "左右互搏"]:
			cp_copy.call(k)
		for k in ["武器", "副手", "防具", "辅助装备"]:
			_ctx.set_attrib(cp_dst, k, -1)
	elif cp_flag == 1:
		_ctx.set_attrib(cp_dst, "等级", 1)
		_ctx.set_attrib(cp_dst, "生命最大值", 50)
		_ctx.set_attrib(cp_dst, "内力最大值", 100)
		_ctx.set_attrib(cp_dst, "生命", 50)
		_ctx.set_attrib(cp_dst, "内力", 100)
		for k in ["攻击力", "防御力", "轻功"]:
			var base_v := float(_ctx.attrib(cp_src, k)) / 4.0
			base_v = clampf(base_v, 25.0, 100.0) + float(cp_add)
			_ctx.set_attrib(cp_dst, k, int(floor(base_v)))
		for k in ["医疗能力", "用毒能力", "解毒能力", "暗器技巧"]:
			_ctx.set_attrib(cp_dst, k, int(floor(maxf(float(_ctx.attrib(cp_src, k)), 30.0))))
		for k in ["抗毒能力", "拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器", "武学常识",
				"攻击带毒", "左右互搏", "斗转逆转"]:
			cp_copy.call(k)
		for k in ["武器", "副手", "防具", "辅助装备"]:
			cp_copy.call(k)
		var martial := ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器"]
		for k in martial:
			var v := _ctx.attrib(cp_dst, k)
			if v > 50:
				_ctx.set_attrib(cp_dst, k, 50 + int(floor(float(v - 50) / 5.0)))
		var sum_v := 0
		for k in martial:
			sum_v += _ctx.attrib(cp_dst, k)
		var zsbqz := 10 if sum_v >= 120 else 20
		for k in martial:
			var v2 := _ctx.attrib(cp_dst, k)
			_ctx.set_attrib(cp_dst, k, mini(maxi(v2, zsbqz), 100))
	return _fn_ok("ClonePerson(%d, %d, flag=%d, add=%d)：已从 #%d 复制到 #%d（%s）" % [
		cp_dst, cp_src, cp_flag, cp_add, cp_src, cp_dst, "flag=0 完整复制" if cp_flag == 0 else "flag=1 一级模板"],
		null, PLANE_LOGIC, "字段按 src: 38995-39000/39060-39148；未重置武器以外的运行期状态，未调用 ResetNeili")

# ------------------------------------------------------------------ 交互 UI（阶段二）

## 原版 say()（dream_v2_zh.lua:34992）与 QZXS()（35778）首帧均调用 Cls() 清屏并重绘当前地图，
## 使 ShowSlow + FillColor + DrawStringV 仅在文字卡阶段覆盖画面，随后对话立即恢复明亮场景。
func _clear_fx_for_ui() -> void:
	var fx: Variant = _fx_layer()
	if fx == null:
		return
	var has_items: bool = int(fx.call("item_count")) > 0
	var veil_a: float = float(fx.call("veil_alpha"))
	if not has_items and veil_a <= 0.001 and (_ctx == null or _ctx.darkness == 0):
		return
	fx.clear_all()
	if _ctx != null:
		_ctx.darkness = 0
	if ui != null and ui.has_method("ui_cutscene_refresh_slots"):
		ui.ui_cutscene_refresh_slots()
	if veil_a > 0.001:
		var skipping: bool = _is_skipping_fx() or DisplayServer.get_name() == "headless"
		await fx.fade(0.0 if skipping else 10.0, false, 0.0 if skipping else fx_speed)

## 有 UI 宿主时把一句对白交给它逐句展示并等待玩家推进；无宿主（诊断/测试）时不动。
func _ui_talk(line: Dictionary) -> void:
	if ui != null and ui.has_method("ui_talk"):
		await _clear_fx_for_ui()
		await ui.ui_talk(line)

## 取 Lua 表（1 基）或 JSON 数组（0 基）的第 i 项（1 基下标），缺项返回 null。
func _seq_get(container: Variant, i: int) -> Variant:
	if container is Dictionary:
		return (container as Dictionary).get(i, null)
	if container is Array:
		var arr: Array = container
		if i >= 1 and i <= arr.size():
			return arr[i - 1]
	return null

## ShowMenu(menuItem, numItem, numShow, x1, y1, x2, y2, isBox, isEsc, size, color, selectColor)
## src: dream_v2_zh.lua:24178：
##   · 只显示 menuItem[i][3] > 0 的项；记录的「原序号」是过滤前 1 基下标；
##   · 没有可显示项返回 0；Esc / 右键且 isEsc == 1 返回 0；
##   · 回调为空时选中即返回原序号（正数）；numShow ~= 0 时默认选第 1 项，
##     否则默认选 [3] == 2 的那项；
##   · 回调非空时原版调用 Lua 函数并可能返回 -原序号（本实现无法执行 Lua 回调，按返回原序号处理并注明）。
func _fn_show_menu(args: Array) -> Dictionary:
	var menu: Variant = args[0] if args.size() > 0 else null
	var num_item := _arg(args, 1, 0)
	var num_show := _arg(args, 2, 0)
	var is_esc := _arg(args, 8, 0)
	var items: Array = []
	var orig: Array = []
	var fields3: Array = []
	var has_callback := false
	for i in range(1, num_item + 1):
		var row: Variant = _seq_get(menu, i)
		if row == null:
			continue
		var f3: Variant = _seq_get(row, 3)
		if not (f3 is int or f3 is float):
			continue
		if float(f3) <= 0.0:
			continue
		var label: Variant = _seq_get(row, 1)
		items.append("" if label == null else str(label))
		orig.append(i)
		fields3.append(int(f3))
		if _seq_get(row, 2) != null:
			has_callback = true
	if items.is_empty():
		return _fn_ok("ShowMenu(…)：没有可显示项，返回 0", 0)
	var def_index := 0
	if num_show == 0:
		# src: 24230-24237：原版循环取最后一个 [3] == 2 的过滤后行作为默认项。
		for k in range(fields3.size()):
			if int(fields3[k]) == 2:
				def_index = k
	if ui == null or not ui.has_method("ui_choice"):
		return _fn_fail(PLANE_UNWIRED, "ShowMenu(%d 项)" % items.size(), "菜单界面未挂接 UI")
	var r: int = await ui.ui_choice({
		"mode": "menu", "items": items, "default_index": def_index,
		"allow_cancel": is_esc == 1,
		"page_size": num_show if num_show > 0 else 0,
	})
	if r < 0:
		return _fn_ok("ShowMenu(…)：取消，返回 0", 0)
	var picked_orig: int = orig[r]
	var note := "菜单回调（Lua 函数）未执行，按 null 回调返回原序号" if has_callback else ""
	return _fn_ok("ShowMenu(…)：选中「%s」（原序号 %d）" % [items[r], picked_orig], picked_orig, PLANE_LOGIC, note)

## AskNo / AskYes / DrawStrBoxYesNo / DrawStrBoxYesNo1：全是"确定/是 vs 取消/否"二选一，
## 仅选第 1 项为真（src: dream_v2_zh.lua:22264-22324）。Restart == 1 时原版不弹框直接返回。
func _fn_ask(fname: String, args: Array) -> Dictionary:
	var text := ""
	if fname == "AskNo" or fname == "AskYes":
		text = _arg_text(args, 0)
	elif fname == "DrawStrBoxYesNo" or fname == "DrawStrBoxYesNo1":
		text = _arg_text(args, 2)
	if _ctx.restart == 1:
		return _fn_ok("%s(…)：Restart=1，未弹框" % fname, null)
	if ui == null or not ui.has_method("ui_choice"):
		return _fn_fail(PLANE_ENGINE, "%s(…)" % fname, "是非框需 UI，返回值不可知")
	var r: int = await ui.ui_choice({
		"mode": "menu", "body": text, "items": ["确定/是", "取消/否"],
		"default_index": 0, "allow_cancel": false,
	})
	var yes := r == 0
	return _fn_ok("%s(…)：%s" % [fname, "是" if yes else "否"], yes)

## JYMsgBox(title, str, button, num, headid, isEsc)（src: dream_v2_zh.lua:34170）：
## 标题 + 文本（"*" 为换行）+ 若干按钮；返回 1 基按钮序号；isEsc == 1 时 Esc 返回 -2。
func _fn_msg_box(args: Array) -> Dictionary:
	var title := _arg_text(args, 0)
	var body := _arg_text(args, 1).replace("*", "\n")
	var button: Variant = args[2] if args.size() > 2 else null
	var num := _arg(args, 3, 0)
	var headid := _arg(args, 4, 0)
	var is_esc := _arg(args, 5, 0)
	if num <= 0:
		num = 0
		if button is Dictionary:
			num = (button as Dictionary).size()
		elif button is Array:
			num = (button as Array).size()
	var items: Array = []
	for i in range(1, num + 1):
		var label: Variant = _seq_get(button, i)
		items.append("确定" if label == null else str(label))
	if items.is_empty():
		items.append("确定")
	if ui == null or not ui.has_method("ui_choice"):
		return _fn_fail(PLANE_ENGINE, "JYMsgBox(…)", "消息框需 UI，返回值不可知")
	var r: int = await ui.ui_choice({
		"mode": "msg", "title": title, "body": body, "items": items,
		"default_index": 0, "allow_cancel": is_esc == 1,
	})
	if r < 0:
		return _fn_ok("JYMsgBox(…)：取消，返回 -2", -2)
	return _fn_ok("JYMsgBox(…)：选择第 %d 项「%s」" % [r + 1, items[r]], r + 1)

## ChooseNS(pid, flag)：JYMsgBox(请选择 / 想要哪种属性的内力 / {阴性,阳性,调和})
## 后 instruct_49(pid, 0/1/2)；flag == 1 时只对 Base[畅想] == pid 生效（src: dream_v2_zh.lua:5027）。
func _fn_choose_ns(args: Array) -> Dictionary:
	var pid := _arg(args, 0, 0)
	var flag := _arg(args, 1, 0)
	if flag == 1 and int(_ctx.base.get("畅想", 0)) != pid:
		return _fn_ok("ChooseNS(%d, %d)：flag=1 且非畅想，原版直接返回" % [pid, flag], null)
	if ui == null or not ui.has_method("ui_choice"):
		return _fn_fail(PLANE_ENGINE, "ChooseNS(%d, %d)" % [pid, flag], "消息框需 UI，返回值不可知")
	var rec: Dictionary = _ctx.person(pid)
	var headid := int(rec.get("头像代号", 0))
	var r: int = await ui.ui_choice({
		"mode": "msg", "title": "请选择", "body": "想要哪种属性的内力",
		"items": ["阴性", "阳性", "调和"], "default_index": 0, "allow_cancel": false,
		"head": str(headid),
	})
	var kind := 0
	if r == 1:
		kind = 1
	elif r == 2 or r < 0:
		kind = 2
	var eff: Dictionary = _call_op_sync(49, [pid, kind])
	return _fn_ok("ChooseNS(%d, %d) → instruct_49(%d, %d)：%s" % [
		pid, flag, pid, kind, String(eff.get("detail", ""))], null)

## WaitKey(flag, times, yield) / DrawStrBoxWaitKey(s, color, size, flag, boxcolor)：
## 等待任意键或点击；有暂存文字（DrawStrBox）时一并显示；跳过剧情期间并入跳过摘要，不中途打断跳过。
func _fn_wait_key(fname: String, args: Array) -> Dictionary:
	var text := ""
	if fname == "DrawStrBoxWaitKey":
		text = _arg_text(args, 0)
	elif not _pending_box_text.is_empty():
		text = _pending_box_text
	_pending_box_text = ""
	if ui != null and ui.has_method("is_skipping") and bool(ui.is_skipping()):
		if not text.is_empty() and ui.has_method("record_skip_gain"):
			ui.record_skip_gain(text, "", "示")
		return _fn_ok("%s(…)：跳过演出，已记录提示" % fname, null, PLANE_ENGINE)
	if ui == null or not ui.has_method("ui_wait"):
		return _fn_fail(PLANE_UNWIRED, "%s(…)" % fname, "按键等待未挂接 UI")
	await ui.ui_wait(text)
	return _fn_ok("%s(…)：等待按键完成" % fname, null, PLANE_ENGINE, "按键等待由 UI 前台执行")

## DrawStrBox(x, y, str, color, size, boxcolor)：非阻塞文字框；文字暂存，随后的 WaitKey 显示。
func _fn_draw_box(args: Array) -> Dictionary:
	var text := _arg_text(args, 2)
	_pending_box_text = text
	return _fn_ok("DrawStrBox(…)：文本已暂存%s" % ("" if text.is_empty() else "「%s」" % text),
		null, PLANE_ENGINE, "非阻塞文字框，由随后的 WaitKey / DrawStrBoxWaitKey 显示")

## War_PersonTrainBook(pid)：结算当前修炼秘籍的修炼点数，提升武功等级与秘籍附加属性（src: dream_v2_zh.lua:140630）
func _fn_train_book(args: Array) -> Dictionary:
	var pid := _arg(args, 0, 0)
	var rules_script := preload("res://scripts/battle/battle_rules.gd")
	var res: Dictionary = rules_script.train_book(_ctx, pid)
	var msgs: Array = res.get("messages", [])
	var combined := "\n".join(msgs)
	if not combined.is_empty() and ui != null:
		if ui.has_method("is_skipping") and bool(ui.is_skipping()):
			if ui.has_method("record_skip_gain"):
				for m_v in msgs:
					var ms: String = String(m_v).strip_edges()
					if not ms.is_empty():
						ui.record_skip_gain(ms, "", "武")
		elif ui.has_method("ui_wait"):
			await ui.ui_wait(combined)
	return _fn_ok("War_PersonTrainBook(%d)：%s" % [pid, combined if not combined.is_empty() else "完成"], null)

## War_PersonTrainDrug(pid)：战后练药（src: dream_v2_zh.lua:96328-96402）
func _fn_train_drug(args: Array) -> Dictionary:
	var pid := _arg(args, 0, 0)
	var rules_script := preload("res://scripts/battle/battle_rules.gd")
	var res: Dictionary = rules_script.train_drug(_ctx, pid)
	var msgs: Array = res.get("messages", [])
	var combined := "\n".join(msgs)
	if not combined.is_empty() and ui != null:
		if ui.has_method("is_skipping") and bool(ui.is_skipping()):
			if ui.has_method("record_skip_gain"):
				for m_v in msgs:
					var ms: String = String(m_v).strip_edges()
					if not ms.is_empty():
						ui.record_skip_gain(ms, "", "物")
		elif ui.has_method("ui_wait"):
			await ui.ui_wait(combined)
	return _fn_ok("War_PersonTrainDrug(%d)：%s" % [pid, combined if not combined.is_empty() else "完成"], null)

# ------------------------------------------------------------------ 菜单接线（menus）

## 背包物品快照：ids/counts 为按槽位升序的实际持有物品（跳过空槽与数量 0），供 MenuPanelActions 使用。
func _bag_lists() -> Dictionary:
	var ids: Array = []
	var counts: Array = []
	for i in range(1, EventContext.MY_THING_NUM + 1):
		var tid := int(_ctx.base.get("物品%d" % i, -1))
		if tid < 0:
			continue
		var cnt := int(_ctx.base.get("物品数量%d" % i, 0))
		if cnt <= 0:
			continue
		ids.append(tid)
		counts.append(cnt)
	return {"ids": ids, "counts": counts}

## JY.Thing[id]["类型"]：items.json 存中文 kind（杂物/装备/秘籍/丹药/暗器）→ 原版 int 0..4。
func _thing_types() -> Dictionary:
	var out: Dictionary = {}
	for tid in _ctx.things.keys():
		var row: Variant = _ctx.things[tid]
		var t := -1
		if row is Dictionary:
			var kind: Variant = (row as Dictionary).get("类型", -1)
			if kind is int or kind is float:
				t = int(kind)
			else:
				t = int(ITEM_KIND_TO_TYPE.get(str(kind), -1))
		out[int(tid)] = t
	return out

## {物品 id: 名称} 映射（给 MenuPanelActions 的 thing_names 形参）。
func _thing_names_map() -> Dictionary:
	var out: Dictionary = {}
	for tid in _ctx.things.keys():
		out[int(tid)] = _ctx.thing_name(int(tid))
	return out

func _num_or(v: Variant, fallback: int) -> int:
	return int(v) if Expr.is_number(v) else fallback

## SelectThing(thing, thingnum, flag)（src: dream_v2_zh.lua:13250）：
## thing 是 1 基物品 id 表（以 -1 结尾），thingnum 是数量表；返回选中的【物品 id】，取消 -1。
## JY.Status == GAME_WMAP 时原版直接返回 -1（14765-14766 / 14780-14781）。
func _fn_select_thing(args: Array) -> Dictionary:
	var thing: Variant = args[0] if args.size() > 0 else null
	var thingnum: Variant = args[1] if args.size() > 1 else null
	var flag := _arg(args, 2, 0)
	if _ctx.status == GAME_WMAP:
		return _fn_ok("SelectThing(…)：地图状态（GAME_WMAP），原版直接返回 -1", -1, PLANE_LOGIC,
			"src: dream_v2_zh.lua:14765-14766 / 14780-14781")
	var ids: Array = []
	var counts: Array = []
	var names: Dictionary = {}
	var infos: Dictionary = {}
	# 原版事件 847/849 用 thing[0..MyThingNum-1] 建表（0 基，见 Lua 90177-90210 / 92071-92101）；
	# 其余 Table 构造器为 1 基。按是否含 key 0 选择起点；Array 沿用 1 基。
	var zero_based: bool = thing is Dictionary and (thing as Dictionary).has(0)
	var start_i := 0 if zero_based else 1
	for k in range(0, EventContext.MY_THING_NUM):
		var i := start_i + k
		var v: Variant = _seq_get(thing, i)
		if v == null:
			break
		var tid := int(v) if Expr.is_number(v) else -1
		if tid < 0:
			break
		ids.append(tid)
		counts.append(_num_or(_seq_get(thingnum, i), 0))
		names[tid] = _ctx.thing_name(tid)
		infos[tid] = "持有：%d" % counts[counts.size() - 1]
	if ids.is_empty():
		return _fn_ok("SelectThing(…)：没有可选物品，返回 -1", -1)
	if ui == null or not ui.has_method("ui_item_grid"):
		return _fn_fail(PLANE_UNWIRED, "SelectThing(%d 项)" % ids.size(), "物品选择界面未挂接 UI")
	var sel: Dictionary = await ui.ui_item_grid(ids, counts, "选择物品", true, names, infos, {})
	if bool(sel.get("cancelled", true)) or int(sel.get("thing_id", -1)) < 0:
		return _fn_ok("SelectThing(…)：取消，返回 -1", -1)
	var sel_tid := int(sel["thing_id"])
	return _fn_ok("SelectThing(…)：选中物品 %d「%s」" % [sel_tid, str(names.get(sel_tid, sel_tid))], sel_tid,
		PLANE_LOGIC, "原版返回物品 id；flag=%d 仅影响原版界面（银两显示 / 武功视角标签）" % flag)

## MenuDSJ(flag)（src: dream_v2_zh.lua:7006）：
##   flag==nil → 先弹类别菜单（可见 4 类：神兵宝甲 3 / 武功秘笈 4 / 灵丹妙药 5 / 伤人暗器 6）；取消返回 -1；
##   否则类别=flag（1 全部 / 2 剧情 / 3..6 类型 1..4）；再 SelectThing(…, 711)，返回物品 id。
## 原版返回 (物品 id, 类别) 两个值；解释器只保留第一个，类别写在 note 里（事件 2004 的快捷卖出循环需自行保留）。
func _fn_menu_dsj(args: Array) -> Dictionary:
	var has_flag := not args.is_empty() and args[0] != null
	var category := _arg(args, 0, 0)
	if not has_flag:
		var rows: Array = MenuPanelActionsScript.menu_dsj_visible_categories()
		var labels: Array = []
		for row in rows:
			labels.append(str(row["label"]))
		if ui == null or not ui.has_method("ui_choice"):
			return _fn_fail(PLANE_UNWIRED, "MenuDSJ(类别菜单)", "类别菜单未挂接 UI")
		var r: int = await ui.ui_choice({
			"mode": "menu", "title": "选择物品", "items": labels,
			"default_index": 0, "allow_cancel": true,
		})
		if r < 0 or r >= rows.size():
			return _fn_ok("MenuDSJ：取消类别选择，返回 -1", -1)
		category = int(rows[r]["index"])
	if _ctx.status == GAME_WMAP:
		return _fn_ok("MenuDSJ(%d)：地图状态（GAME_WMAP），原版返回 -1" % category, -1)
	var bag := _bag_lists()
	var payload: Dictionary = MenuPanelActionsScript.menu_dsj_payload(
		bag["ids"], bag["counts"], _thing_types(), category)
	var ids: Array = payload.get("ids", [])
	var counts: Array = payload.get("counts", [])
	if ids.is_empty():
		return _fn_ok("MenuDSJ(%d)：类别下没有物品，返回 -1" % category, -1)
	if ui == null or not ui.has_method("ui_item_grid"):
		return _fn_fail(PLANE_UNWIRED, "MenuDSJ(%d)" % category, "物品选择界面未挂接 UI")
	var names := _thing_names_map()
	var infos: Dictionary = {}
	for i in ids.size():
		infos[int(ids[i])] = "持有：%d" % int(counts[i])
	var sel: Dictionary = await ui.ui_item_grid(ids, counts, "选择物品", true, names, infos, {})
	if bool(sel.get("cancelled", true)) or int(sel.get("thing_id", -1)) < 0:
		return _fn_ok("MenuDSJ(%d)：取消，返回 -1" % category, -1)
	var tid2 := int(sel["thing_id"])
	var res := _fn_ok("MenuDSJ(%d)：选中物品 %d「%s」" % [category, tid2, str(names.get(tid2, tid2))], tid2,
		PLANE_LOGIC, "原版返回 (物品 id, 类别=%d) 两个值；已按 values 保留" % category)
	# 原版：选中时 return r_3, flag（两个返回值）；取消 / 无物品 / 地图态只 return -1（第二值为 nil）
	res["values"] = [tid2, category]
	return res

## UseThingMenu(flag)（src: dream_v2_zh.lua:7077）：
## SelectThing 后 UseThing(id) 并返回 1；取消 -1。flag==nil 全部物品，否则类型 == flag。
## 选中后真正执行 UseThing(id)（L26752 → UseThing_Type0..4）：已移植分支按原版改状态；
## 未移植分支不改任何状态，并在 note 里如实写明【未执行】与原因（返回值仍按原版给 1）。
func _fn_menu_use_thing(args: Array) -> Dictionary:
	var has_flag := not args.is_empty() and args[0] != null
	var flag := _arg(args, 0, -1) if has_flag else -1
	var bag := _bag_lists()
	var payload: Dictionary = MenuPanelActionsScript.use_thing_menu_payload(
		bag["ids"], bag["counts"], _thing_types(), flag)
	var ids: Array = payload.get("ids", [])
	var counts: Array = payload.get("counts", [])
	var tname := str(flag) if has_flag else "nil"
	if ids.is_empty():
		return _fn_ok("UseThingMenu(%s)：没有可用物品，返回 -1" % tname, -1)
	if ui == null or not ui.has_method("ui_item_grid"):
		return _fn_fail(PLANE_UNWIRED, "UseThingMenu(%s)" % tname, "物品选择界面未挂接 UI")
	var names := _thing_names_map()
	var infos: Dictionary = {}
	for i in ids.size():
		infos[int(ids[i])] = "持有：%d" % int(counts[i])
	var sel: Dictionary = await ui.ui_item_grid(ids, counts, "选择物品", true, names, infos, {})
	if bool(sel.get("cancelled", true)) or int(sel.get("thing_id", -1)) < 0:
		return _fn_ok("UseThingMenu(%s)：取消，返回 -1" % tname, -1)
	var tid2 := int(sel["thing_id"])
	var ut := UseThingScript.new(_ctx, self)
	var ures: Dictionary = await ut.use(tid2)
	if bool(ures.get("ok", false)):
		return _fn_ok("UseThingMenu(%s)：选中「%s」(id=%d) 并执行 UseThing → %s" % [
			tname, str(names.get(tid2, tid2)), tid2, str(ures.get("value"))], 1,
			PLANE_LOGIC, String(ures.get("note", "")))
	return _fn_ok("UseThingMenu(%s)：选中「%s」(id=%d)，按原版返回 1" % [tname, str(names.get(tid2, tid2)), tid2], 1,
		PLANE_LOGIC, "【未执行】UseThing(id=%d)：%s" % [tid2, String(ures.get("note", ""))])

## MenuTJQH()（src: dream_v2_zh.lua:7106）：
## 过滤背包中 JY.Thing[id]["类型"] == 1（神兵宝甲/装备）的物品 → SelectThing；选中返回物品 id，取消 -1。
func _fn_menu_tjqh() -> Dictionary:
	var bag := _bag_lists()
	var payload: Dictionary = MenuPanelActionsScript.use_thing_menu_payload(
		bag["ids"], bag["counts"], _thing_types(), 1)
	var ids: Array = payload.get("ids", [])
	var counts: Array = payload.get("counts", [])
	if ids.is_empty():
		return _fn_ok("MenuTJQH()：没有可强化装备，返回 -1", -1)
	if ui == null or not ui.has_method("ui_item_grid"):
		return _fn_fail(PLANE_UNWIRED, "MenuTJQH()", "物品选择界面未挂接 UI")
	var names := _thing_names_map()
	var infos: Dictionary = {}
	for i in ids.size():
		infos[int(ids[i])] = "持有：%d" % int(counts[i])
	var sel: Dictionary = await ui.ui_item_grid(ids, counts, "选择要强化的装备", true, names, infos, {})
	if bool(sel.get("cancelled", true)) or int(sel.get("thing_id", -1)) < 0:
		return _fn_ok("MenuTJQH()：取消，返回 -1", -1)
	var tid := int(sel["thing_id"])
	return _fn_ok("MenuTJQH()：选中装备 %d「%s」" % [tid, str(names.get(tid, tid))], tid, PLANE_LOGIC,
		"原版 SelectThing 返回物品 id，由事件脚本继续强化/洗炼")

## Menu_HYZB()（src: dream_v2_zh.lua:7130）：
## 若当前不在场景 25：SubScene=70（寻梦阁）、人X1=8、人Y1=28、人X=358、人Y=235。
func _fn_menu_hyzb() -> Dictionary:
	if _ctx.cur_scene != 25:
		_ctx.cur_scene = 70
		_ctx.base["人X1"] = 8
		_ctx.base["人Y1"] = 28
		_ctx.base["人X"] = 358
		_ctx.base["人Y"] = 235
		_ctx.status = 1
		_request_jump("Menu_HYZB")
		return _fn_ok("Menu_HYZB()：传送到寻梦阁（场景 70，8,28）", null, PLANE_ENGINE,
			"切图由探索层在事件结束后执行")
	return _fn_ok("Menu_HYZB()：当前已在场景 25，按原版不移动", null, PLANE_ENGINE)

## SelectTeamMenu(x, y)（src: dream_v2_zh.lua:7720）：
## 遍历 1..15 槽，仅 id>=0 且 生命>=0 的槽可见；返回 1 基队伍槽号；取消返回 0（ShowMenu isEsc=1）。
func _fn_select_team_menu(args: Array) -> Dictionary:
	var team_ids: Array = []
	var names: Dictionary = {}
	var lives: Dictionary = {}
	for i in range(1, EventContext.TEAM_NUM + 1):
		var pid := _ctx.party_at(i)
		team_ids.append(pid)
		if pid >= 0:
			names[pid] = _ctx.person_name(pid)
			lives[pid] = _ctx.attrib(pid, "生命")
	var entries: Array = MenuPanelActionsScript.team_entries(team_ids, names, lives, EventContext.TEAM_NUM)
	if entries.is_empty():
		return _fn_ok("SelectTeamMenu(…)：队伍为空，原版 ShowMenu 无可显示项返回 0", 0)
	if ui == null or not ui.has_method("ui_team"):
		return _fn_fail(PLANE_UNWIRED, "SelectTeamMenu(…)", "选人界面未挂接 UI")
	var r: int = await ui.ui_team(entries, "选择队员", true)
	if r <= 0:
		return _fn_ok("SelectTeamMenu(…)：取消，返回 0", 0)
	return _fn_ok("SelectTeamMenu(…)：选中第 %d 槽（人物 %d「%s」）" % [r, _ctx.party_at(r), _ctx.person_name(_ctx.party_at(r))], r)

## InputNum(str, minNum, maxNum, isEsc, default)（src: dream_v2_zh.lua:40652）：
## 确认返回 int；仅 isEsc ~= nil 时 ESC / 右键取消返回 nil；default==nil 时初始值 = minNum。
func _fn_input_num(args: Array) -> Dictionary:
	var title := _arg_text(args, 0)
	var min_n := _arg(args, 1, 0)
	var max_n := _arg(args, 2, 1)
	if max_n < min_n:
		max_n = min_n
	var allow_cancel := args.size() > 3 and args[3] != null
	var default_v := -1
	if args.size() > 4 and args[4] != null and Expr.is_number(args[4]):
		default_v = int(args[4])
	if ui == null or not ui.has_method("ui_input_num"):
		return _fn_fail(PLANE_UNWIRED, "InputNum(%s)" % title, "数字输入界面未挂接 UI")
	var v: Variant = await ui.ui_input_num(title, min_n, max_n, allow_cancel, default_v)
	if v == null:
		return _fn_ok("InputNum(%s)：取消，返回 nil" % title, null)
	var iv := clampi(int(v), min_n, max_n)
	return _fn_ok("InputNum(%s) = %d（范围 %d..%d）" % [title, iv, min_n, max_n], iv)

## ChallengeMenu(menu, color, selectColor)（src: dream_v2_zh.lua:48318）：
## 纯面板，返回选中项 value，取消 -1。menu 为 1 基表，行 {text, flag, value, col}；
## 事件 9902 构造 `menu[i] = {warperson[i][1], 0, i, warperson[i][6]}`。
func _fn_challenge_menu(args: Array) -> Dictionary:
	var menu: Variant = args[0] if args.size() > 0 else null
	var entries: Array = []
	_append_challenge_entries(menu, entries)
	if entries.is_empty():
		return _fn_ok("ChallengeMenu(…)：菜单为空，返回 -1", -1)
	if ui == null or not ui.has_method("ui_challenge"):
		return _fn_fail(PLANE_UNWIRED, "ChallengeMenu(%d 项)" % entries.size(), "挑战表界面未挂接 UI")
	var r: int = await ui.ui_challenge(entries, MenuPanelActionsScript.challenge_headers())
	if r < 0:
		return _fn_ok("ChallengeMenu(…)：取消，返回 -1", -1)
	return _fn_ok("ChallengeMenu(…)：选中 value=%d" % r, r)

func _append_challenge_entries(menu: Variant, out: Array) -> void:
	if menu is Dictionary:
		var keys: Array = []
		for k in (menu as Dictionary).keys():
			if k is int and int(k) >= 1:
				keys.append(int(k))
		keys.sort()
		for k in keys:
			_append_challenge_one((menu as Dictionary)[k], out)
	elif menu is Array:
		for row in (menu as Array):
			_append_challenge_one(row, out)

func _append_challenge_one(row: Variant, out: Array) -> void:
	if row == null:
		return
	if row is Dictionary and (row as Dictionary).has("text"):
		var d: Dictionary = row
		out.append({"text": str(d.get("text", "")), "flag": int(d.get("flag", 0)),
			"value": int(d.get("value", 0)), "col": int(d.get("col", 0))})
		return
	var text: Variant = _seq_get(row, 1)
	out.append({
		"text": "" if text == null else str(text),
		"flag": _num_or(_seq_get(row, 2), 0),
		"value": _num_or(_seq_get(row, 3), 0),
		"col": _num_or(_seq_get(row, 4), 0),
	})

## 系统提示（原版 say / QZXS）以旁白式对白呈现（flag=2：无名牌无立绘；无 UI 宿主时 _ui_talk 不动作；文本仍写入 detail）。
func _ui_notice(text: String) -> void:
	if text.is_empty():
		return
	await _ui_talk({"text": text, "pid": 0, "flag": 2, "name": "", "ishead": null})

func _bag_count_of(tid: int) -> int:
	if _ctx == null:
		return 0
	var slot: int = _ctx.bag_slot_of(tid)
	return _ctx.bag_count_at(slot) if slot > 0 else 0

## 847 冯铁匠以 JY.Shop[5]["物品数量"..i] 判断出售和锻造菜单。库存与交易面板共用。
func _shop_quantities() -> Dictionary:
	var stock: Dictionary = _ctx.get_meta("_shop_stock", {})
	var result := {}
	for shop in _load_shops_list():
		var sid := int(shop["id"])
		var goods: Array = shop.get("goods", [])
		var row := {}
		for i in goods.size():
			var key := "shop_%d_%d" % [sid, i + 1]
			row["物品数量%d" % (i + 1)] = int(stock.get(key, goods[i].get("stock", 0)))
		result[sid] = row
	return result

func _load_shops_list() -> Array:
	var db: Node = _autoload_node("ContentDB")
	if db != null and db.has_method("get_shops"):
		var raw: Variant = db.call("get_shops")
		if raw is Array:
			return raw as Array
	var path: String = AssetLoader.resolve("content/shops.json")
	if not FileAccess.file_exists(path):
		return []
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var shops_v: Variant = (parsed as Dictionary).get("shops", [])
		if shops_v is Array:
			return shops_v as Array
	return []

## ShopMenu()（src: dream_v2_zh.lua:34088；原版无返回值）：
##   按 _ctx.cur_scene 查 SHOP_SCENES（未命中直接返回 ok=true）；
##   播迎客语（shop_id==5 冯铁匠 236 / 其余商家 609），再开 UniversalTradeMenu（ui.ui_trade）。
##   确认购买走 trade_ops("shop", items, cost) 扣银两(174)、发物品并把剩余库存写回 _ctx meta "_shop_stock"。
func _fn_shop_menu() -> Dictionary:
	if ui == null or not ui.has_method("ui_trade"):
		return _fn_fail(PLANE_UNWIRED, "ShopMenu", "商店交易界面未挂接 UI")
	if _ctx == null:
		return _fn_fail(PLANE_ENGINE, "ShopMenu", "事件上下文未初始化")
	if not SHOP_SCENES.has(_ctx.cur_scene):
		return _fn_ok("ShopMenu：当前场景 %d 无对应商店" % _ctx.cur_scene, 0)
	var shop_info: Dictionary = SHOP_SCENES[_ctx.cur_scene]
	var shop_id: int = int(shop_info.get("shop_id", -1))
	var shop_name: String = str(shop_info.get("name", "商店"))
	if ui.has_method("ui_talk"):
		if shop_id == 5:
			await ui.ui_talk({
				"text": "本铁匠最近打造了些兵器，不知道公子有没有兴趣。",
				"pid": 236, "flag": 0, "name": "冯铁匠", "name_explicit": true, "ishead": 1, "head": "236",
			})
		else:
			await ui.ui_talk({
				"text": "这位小哥，看看有什么需要的，小店卖的东西价钱绝对公道。",
				"pid": 609, "flag": 0, "name": "商家", "name_explicit": true, "ishead": 1, "head": "609",
			})
	var shops: Array = _load_shops_list()
	var goods: Array = []
	for s_v in shops:
		if not (s_v is Dictionary):
			continue
		var s_d: Dictionary = s_v
		var sid_s: String = str(s_d.get("id", "-1"))
		if sid_s.is_valid_int() and int(sid_s) == shop_id:
			var g_v: Variant = s_d.get("goods", [])
			if g_v is Array:
				goods = g_v as Array
			break
	var stock_meta_v: Variant = _ctx.get_meta("_shop_stock", {})
	var stock_meta: Dictionary = stock_meta_v if stock_meta_v is Dictionary else {}
	var tianshu_cnt: int = int(_ctx.base.get("天书数量", 0))
	var has_156: bool = _ctx.has_item(156)
	var discount: float = 0.7 if int(_ctx.base.get("畅想", -1)) == 188 else 1.0
	var item_list: Array = []
	for i in range(goods.size()):
		var g_item_v: Variant = goods[i]
		if not (g_item_v is Dictionary):
			continue
		var g: Dictionary = g_item_v
		var tid_s: String = str(g.get("item_id", "-1"))
		if not tid_s.is_valid_int():
			continue
		var tid: int = int(tid_s)
		if tid < 0:
			continue
		if shop_id == 0 and tid == 68 and tianshu_cnt < 6 and not has_156:
			continue
		var slot_idx: int = i + 1
		var stock_key: String = "shop_%d_%d" % [shop_id, slot_idx]
		var cur_stock: int = int(stock_meta.get(stock_key, int(g.get("stock", 0))))
		var base_price: int = int(g.get("price", 0))
		var final_price: int = int(float(base_price) * discount)
		var item_name: String = str(g.get("name", ""))
		if item_name.is_empty():
			item_name = _ctx.thing_name(tid)
		item_list.append({
			"index": slot_idx,
			"id": tid,
			"name": item_name,
			"price": final_price,
			"hold": _bag_count_of(tid),
			"total": cur_stock,
			"num": 0,
		})
	var payload: Dictionary = {
		"title": shop_name,
		"items": item_list,
		"currency": {"val": _bag_count_of(174), "name": "银两", "id": 174},
		"headers": ["物品", "单价", "数量", "持有", "库存"],
	}
	await ui.ui_trade(payload, func(cost: int, items: Array) -> void:
		var ops: Dictionary = MenuPanelActionsScript.trade_ops("shop", items, cost)
		_apply_trade_ops(ops, payload)
		var stock_ops_v: Variant = ops.get("shop_stock", [])
		if stock_ops_v is Array:
			for st_v in (stock_ops_v as Array):
				if not (st_v is Dictionary):
					continue
				var st_d: Dictionary = st_v
				var idx: int = int(st_d.get("index", -1))
				var dec: int = int(st_d.get("dec", 0))
				if idx < 0 or dec <= 0:
					continue
				var skey: String = "shop_%d_%d" % [shop_id, idx]
				for it2_v in item_list:
					if it2_v is Dictionary and int((it2_v as Dictionary).get("index", -1)) == idx:
						stock_meta[skey] = maxi(0, int((it2_v as Dictionary).get("total", 0)))
						break
		_ctx.set_meta("_shop_stock", stock_meta)
	)
	return _fn_ok("ShopMenu(%s)：结束" % shop_name, null, PLANE_LOGIC, "shop_id=%d" % shop_id)

## CookingMenu()（src: dream_v2_zh.lua:33997；原版无返回值）：
##   天书数量<3 → 提示；有灶台 220 且有 221 → 三选一（酿酒/烹饪/路过，默认路过，取消=路过）；
##   选择 1/2 → cooking_plan（食材不足提示或交易面板）；否则 → 提示。交易确认走 trade_ops("cooking")。
func _fn_menu_cooking() -> Dictionary:
	var bag := _bag_lists()
	var tianshu := int(_ctx.base.get("天书数量", 0))
	var entry: Dictionary = MenuPanelActionsScript.cooking_entry(
		bag["ids"], bag["counts"], tianshu, _ctx.has_item(220), _ctx.has_item(221))
	if entry.get("stage") == "say":
		var txt := str(entry.get("text", ""))
		await _ui_notice(txt)
		return _fn_ok("CookingMenu：%s" % txt, null, PLANE_LOGIC, "提示文本（原版 %s）" % str(entry.get("style", "say")))
	if ui == null or not ui.has_method("ui_choice"):
		return _fn_fail(PLANE_UNWIRED, "CookingMenu", "模式选择未挂接 UI")
	var opts: Array = entry.get("options", [])
	var r: int = await ui.ui_choice({
		"mode": "msg", "title": str(entry.get("title", "请选择")),
		"body": str(entry.get("body", "")), "items": opts,
		"default_index": int(entry.get("default_index", 0)), "allow_cancel": false,
	})
	# ui_choice 返回 0 基：0=酿酒(1) 1=烹饪(2) 2=路过(3) 或取消(-1)
	if r < 0 or r == 2 or r >= opts.size():
		return _fn_ok("CookingMenu：%s" % ("取消" if r < 0 else "路过"), null)
	var plan: Dictionary = MenuPanelActionsScript.cooking_plan(
		r + 1, bag["ids"], bag["counts"], _thing_names_map(), tianshu)
	if not plan.has("action"):
		var txt2 := str(plan.get("text", "结束"))
		if not txt2.is_empty():
			await _ui_notice(txt2)
		return _fn_ok("CookingMenu：%s" % txt2, null, PLANE_LOGIC, "提示文本（原版 QZXS）")
	if ui == null or not ui.has_method("ui_trade"):
		return _fn_fail(PLANE_UNWIRED, "CookingMenu", "交易面板未挂接 UI")
	await ui.ui_trade(plan, func(cost: int, items: Array) -> void:
		_apply_trade_ops(MenuPanelActionsScript.trade_ops("cooking", items, cost), plan)
	)
	return _fn_ok("CookingMenu：结束", null, PLANE_LOGIC, "原版无返回值（nil）")

## MedicineMenu()（src: dream_v2_zh.lua:34047；原版无返回值）：
##   医书（187/188/189）≥2 且 药材 209 ≥15 → 炼药工坊交易面板，否则提示；交易确认走 trade_ops("medicine")。
func _fn_menu_medicine() -> Dictionary:
	var bag := _bag_lists()
	var payload: Dictionary = MenuPanelActionsScript.medicine_payload(
		bag["ids"], bag["counts"], _thing_names_map(), int(_ctx.base.get("天书数量", 0)))
	if not payload.has("action"):
		var txt := str(payload.get("text", ""))
		await _ui_notice(txt)
		return _fn_ok("MedicineMenu：%s" % txt, null, PLANE_LOGIC, "提示文本（原版 say）")
	if ui == null or not ui.has_method("ui_trade"):
		return _fn_fail(PLANE_UNWIRED, "MedicineMenu", "交易面板未挂接 UI")
	await ui.ui_trade(payload, func(cost: int, items: Array) -> void:
		_apply_trade_ops(MenuPanelActionsScript.trade_ops("medicine", items, cost), payload)
	)
	return _fn_ok("MedicineMenu：结束", null, PLANE_LOGIC, "原版无返回值（nil）")

## trade_ops → 实际生效：
##   · ops 走既有 call_op(32, args)（event_interpreter._op32 已写背包：同物品累加/自动找空格/<=0 左移删除/银两 174 同步 gold）；
##     若在 holds 里再写会把新增物品双倍写入，因此这里不再写 holds。
##   · 面板确认后保持打开、读同一批 payload dict 的 items[i].hold 与 currency.val：这里把最新持有/余额/库存回写，供面板刷新。
func _apply_trade_ops(ops: Dictionary, payload: Dictionary = {}) -> void:
	for one in ops.get("ops", []):
		_call_op_sync(int(one["op"]), one["args"])
	if payload.is_empty():
		return
	for it in payload.get("items", []):
		if not (it is Dictionary):
			continue
		var d: Dictionary = it
		var tid := int(d.get("id", -1))
		var slot := _ctx.bag_slot_of(tid)
		d["hold"] = _ctx.bag_count_at(slot) if slot > 0 else 0
	for st in ops.get("shop_stock", []):
		var idx := int(st.get("index", -1))
		var dec := int(st.get("dec", 0))
		if idx < 0 or dec <= 0:
			continue
		var items_arr: Array = payload.get("items", [])
		for it2 in items_arr:
			if it2 is Dictionary and int((it2 as Dictionary).get("index", -1)) == idx:
				var d2: Dictionary = it2
				d2["total"] = maxi(0, int(d2.get("total", 0)) - dec)
	var cur: Variant = payload.get("currency", null)
	if cur is Dictionary:
		var cd: Dictionary = cur
		var cid := int(cd.get("id", -1))
		var cslot := _ctx.bag_slot_of(cid)
		cd["val"] = _ctx.bag_count_at(cslot) if cslot > 0 else 0

## CallCEvent(eventnum)：有仓库且有该事件号时嵌套执行，否则显式标记未接线
func _fn_call_event(eid: int) -> Dictionary:
	if store == null:
		return _fn_fail(PLANE_UNWIRED, "CallCEvent(%d)" % eid, "未挂事件仓库（EventProgramStore），无法嵌套执行")
	if not store.has_program(eid):
		return _fn_fail(PLANE_UNWIRED, "CallCEvent(%d)" % eid, "事件仓库没有该事件号的程序")
	if _depth >= max_depth:
		return _fn_fail(PLANE_ENGINE, "CallCEvent(%d)" % eid, "嵌套深度超过 %d 层" % max_depth)
	var sub := store.get_program(eid)
	var saved_event := _event_id
	var saved_halt := _halt
	var saved_returned := has_returned
	var saved_iter := max_iterations
	_event_id = eid
	_halt = false
	has_returned = false
	_depth += 1
	_scopes.append({})
	if sub.is_structured():
		await _exec_block(sub.nodes, _depth + 1)
	else:
		await _run_flat(sub.instructions)
	_scopes.pop_back()
	_depth -= 1
	_event_id = saved_event
	_halt = saved_halt or not terminal.is_empty()
	has_returned = saved_returned
	max_iterations = saved_iter
	return _fn_ok("嵌套执行事件 #%d（%d 个顶层语句）" % [eid, sub.stmt_count()], null)

# ------------------------------------------------------------------ 工具

func _eval(expr: Variant) -> Dictionary:
	var scope: Dictionary = _scopes[_scopes.size() - 1] if not _scopes.is_empty() else {}
	return await Expr.eval(expr, self, scope)

## 缺省表达式（null）按 Lua 的 nil 处理，不算求值失败
func _eval_opt(expr: Variant) -> Dictionary:
	if expr == null:
		return Expr.ok(null)
	return await _eval(expr)

## 一组参数求值；任一失败即整组失败（调用方不得带 0 继续）
func _eval_args(raw: Variant, owner: String) -> Dictionary:
	var out: Array = []
	if raw == null:
		return {"ok": true, "args": out, "why": ""}
	if not (raw is Array):
		return {"ok": false, "args": out, "why": "%s 的 args 不是数组（%s）" % [owner, type_string(typeof(raw))]}
	var i := 0
	for one in raw:
		var r: Dictionary = await _eval(one)
		if not bool(r.get("ok", false)):
			return {"ok": false, "args": out, "why": "%s 第 %d 个参数无法求值：%s" % [owner, i + 1, String(r.get("why", ""))]}
		out.append(r.get("value"))
		i += 1
	return {"ok": true, "args": out, "why": ""}

## 取整型参数；表达式无法求值时回落 fallback 并写 note
func _opt_int(expr: Variant, fallback: int, label: String, notes: Array[String]) -> int:
	if expr == null:
		return fallback
	var r: Dictionary = await _eval(expr)
	if not bool(r.get("ok", false)):
		notes.append("%s 无法求值：%s" % [label, String(r.get("why", ""))])
		return fallback
	if not Expr.is_number(r.get("value")):
		notes.append("%s 不是数字：%s" % [label, _value_text(r.get("value"))])
		return fallback
	return int(r.get("value"))

func _arg(args: Array, i: int, fallback: int) -> int:
	if i < args.size() and Expr.is_number(args[i]):
		return int(args[i])
	return fallback

func _arg_text(args: Array, i: int) -> String:
	if i < args.size() and args[i] != null:
		return str(args[i])
	return ""

func _value_text(v: Variant) -> String:
	if v == null:
		return "null"
	if v is Dictionary or v is Array:
		var s := JSON.stringify(v)
		return s if s.length() <= 120 else s.substr(0, 120) + "…"
	return str(v)

func _note_unevaluable(why: String, node: Dictionary) -> void:
	unevaluable.append({"why": why, "node": _node_text(node)})

func _node_text(node: Dictionary) -> String:
	var t := String(node.get("t", ""))
	match t:
		"call": return "instruct_%d" % int(node.get("op", -1))
		"callfn": return String(node.get("name", "?"))
		"unsupported": return "unsupported（%s）" % String(node.get("code", ""))
		"": return "?"
		_: return t

func _add_trace(kind: String, label: String, ok: bool, detail: String, todo: String = "") -> void:
	if trace.size() > MAX_TRACE:
		return
	if trace.size() == MAX_TRACE:
		trace.append({"kind": "truncated", "label": "…", "ok": true,
			"detail": "轨迹超过 %d 条，后续未记录" % MAX_TRACE, "todo": "", "depth": _depth})
		return
	trace.append({"kind": kind, "label": label, "ok": ok, "detail": detail, "todo": todo, "depth": _depth})

## 循环 / 深度保护触发：停并写明原因
func _halt_with(reason: String) -> void:
	stopped = reason
	_halt = true
	_add_trace("guard", "保护", false, reason, "已停止执行，避免死循环")

## 复用指令语义取值（inteam / inbag 这类同义函数）
func _instruct_value(op: int, args: Array) -> Variant:
	var eff: Dictionary = _call_op_sync(op, args)
	if eff.has("value"):
		return eff["value"]
	return null

## math.random：Lua 5.1 口径（无参 0..1；一参 1..n；两参 a..b）
func _fn_random(fname: String, args: Array) -> Dictionary:
	if args.is_empty():
		var f: float = _rng.randf() if _rng_seeded else randf()
		return _fn_ok("%s() = %.3f" % [fname, f], f, PLANE_LOGIC, "随机值，每次执行不同")
	var lo := 1
	var hi := _arg(args, 0, 1)
	if args.size() >= 2:
		lo = _arg(args, 0, 1)
		hi = _arg(args, 1, 1)
	if hi < lo:
		var tmp := lo
		lo = hi
		hi = tmp
	var n: int = _rng.randi_range(lo, hi) if _rng_seeded else randi_range(lo, hi)
	return _fn_ok("%s(%d,%d) = %d" % [fname, lo, hi, n], n, PLANE_LOGIC, "随机值，每次执行不同")

func _fn_ok(detail: String, value: Variant, plane: String = PLANE_LOGIC, note: String = "") -> Dictionary:
	return {"ok": true, "plane": plane, "value": value, "detail": detail, "note": note}

func _fn_fail(plane: String, detail: String, note: String) -> Dictionary:
	return {"ok": false, "plane": plane, "value": null, "detail": detail, "note": note}

func _plane_label(plane: String) -> String:
	match plane:
		PLANE_LOGIC: return "已接线"
		PLANE_ENGINE: return "需引擎"
		_: return "未接线"

## @1 扁平指令序列：照旧按指令号分发（与旧版行为一致）
func _run_flat(instructions: Array) -> void:
	for ins in instructions:
		if _halt or not stopped.is_empty():
			return
		node_count += 1
		if not (ins is Dictionary):
			_note_unevaluable("扁平指令不是对象（%s）" % type_string(typeof(ins)), {"t": "?"})
			continue
		var d: Dictionary = ins
		var op := int(d.get("op", -1))
		var raw_args: Variant = d.get("args", [])
		var args: Array = raw_args if raw_args is Array else []
		var eff: Dictionary = await call_op(op, args)
		effects.append(eff)
		_add_trace("call", "instruct_%d" % op, bool(eff.get("ok", false)),
			String(eff.get("detail", "")), String(eff.get("todo", "")))
