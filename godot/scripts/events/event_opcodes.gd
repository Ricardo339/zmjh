## 事件指令元数据表（68 条：instruct_0 … instruct_67）。
## 语义来自原版反编译逻辑的只读参考，逐条标注来源行号，不复制原文：
##   SPEC 里每条的 src 均为 `# src: dream_v2.lua:<src>` 的行号。
## TODO_USER: st 为 data / engine 的条目需要用户补数据或补引擎，见 blocked_ids()。
## 状态字段 st：
##   logic  —— 语义已在本层实现，可对 EventContext 求值
##   data   —— 语义已知，但所需数据表在工程内缺失（对白表 TDX/TRP、商店表、战场表等）
##   engine —— 依赖战斗引擎 / 地图渲染 / 菜单 / 音频，不属于指令层职责
## todo 非空表示该条在本版本中不可完全执行的原因；空串表示无缺口。
class_name EventOpcodes
extends RefCounted

const TOTAL := 68

## opcode -> {n: 函数名, sig: 参数签名, src: 参考行号, sem: 语义, st: 状态, todo: 缺口}
const SPEC := {
	0: {"n": "instruct_0", "sig": "()", "src": 31427, "st": "logic", "todo": "",
		"sem": "清屏：清掉当前画面并重绘场景底图（Cls）"},
	1: {"n": "instruct_1", "sig": "(talkid, headid, flag)", "src": 31451, "st": "data",
		"todo": "对白正文不在参考 Lua 中（ReadTalk 读 CC.TDX / CC.TRP），工程内无该数据表",
		"sem": "按 talkid 取对白文本，以 headid 头像显示；TalkEx 对 244..248/259 头像号归一为 0"},
	2: {"n": "instruct_2", "sig": "(thingid, num)", "src": 31458, "st": "logic", "todo": "",
		"sem": "增减背包物品（走 instruct_32），并给出得到 / 失去物品与数量的提示"},
	3: {"n": "instruct_3", "sig": "(sceneid, id, v0..v10)", "src": 31482, "st": "logic", "todo": "",
		"sem": "改写事件槽 D 表 0..10 字段；任一参数为 -2 表示「保持原值」，sceneid/id 为 -2 表示当前场景/当前事件；v9/v10 同时维护 SetS(层3) 的事件号索引表"},
	4: {"n": "instruct_4", "sig": "(thingid)", "src": 31582, "st": "logic", "todo": "",
		"sem": "当前正在使用的物品是否为 thingid（JY.CurrentThing == thingid）"},
	5: {"n": "instruct_5", "sig": "()", "src": 31588, "st": "engine",
		"todo": "返回值来自是非框交互，需 UI 对话框；本层只发出 ask 效果",
		"sem": "弹出是否同意的是非框，返回 1/0"},
	6: {"n": "instruct_6", "sig": "(warid, tmp, tmp1, flag)", "src": 31591, "st": "engine",
		"todo": "WarMain 战斗引擎不在本层；本层发出 battle 效果记录 warid/flag",
		"sem": "以 warid 进入战斗（flag 传参），返回胜负真假"},
	7: {"n": "instruct_7", "sig": "()", "src": 31616, "st": "logic", "todo": "",
		"sem": "原版即测试桩：弹一句测试提示后等待按键"},
	8: {"n": "instruct_8", "sig": "(musicid)", "src": 31619, "st": "logic", "todo": "",
		"sem": "设置待播放的大地图背景音乐号（JY.MmapMusic = musicid）"},
	9: {"n": "instruct_9", "sig": "()", "src": 31622, "st": "engine",
		"todo": "返回值来自是非框交互，需 UI 对话框；本层只发出 ask 效果",
		"sem": "弹出是否加钱的是非框，返回 1/0"},
	10: {"n": "instruct_10", "sig": "(personid)", "src": 31625, "st": "logic", "todo": "",
		"sem": "角色加入队伍：从 2 号位起找 队伍i < 0 的空位写入；同时把该角色 4 格携带物品转入背包并清空；主角本人不入队"},
	11: {"n": "instruct_11", "sig": "()", "src": 31846, "st": "engine",
		"todo": "返回值来自是非框交互，需 UI 对话框；本层只发出 ask 效果",
		"sem": "弹出通用是 / 否确认框，返回 1/0"},
	12: {"n": "instruct_12", "sig": "(flag)", "src": 31849, "st": "logic", "todo": "",
		"sem": "全队恢复：受伤程度=0、中毒程度=0，体力/生命/内力 补满（AddPersonAttrib 用 math.huge）"},
	13: {"n": "instruct_13", "sig": "()", "src": 31872, "st": "engine",
		"todo": "ShowSlow 淡入由渲染层实现；本层只置 Darkness=0 并发 fade 效果",
		"sem": "画面转亮：Cls + JY.Darkness=0 + ShowSlow(20,0) + 等键"},
	14: {"n": "instruct_14", "sig": "()", "src": 31891, "st": "engine",
		"todo": "ShowSlow 淡出由渲染层实现；本层只置 Darkness=1 并发 fade 效果",
		"sem": "画面转暗：ShowSlow(20,1) + JY.Darkness=1"},
	15: {"n": "instruct_15", "sig": "()", "src": 31910, "st": "engine",
		"todo": "含死亡画面、读档菜单与 Game_Over 流程，需存档系统与菜单；本层发出 player_dead 效果",
		"sem": "主角死亡：JY.Status=GAME_DEAD，弹「读取存档 / 回庭院看看」菜单，读档或 Game_Over"},
	16: {"n": "instruct_16", "sig": "(personid)", "src": 32051, "st": "logic", "todo": "",
		"sem": "角色是否在队伍中；615 号（天外）恒为真；personid 为主角且非战斗态时按 0 号比对"},
	17: {"n": "instruct_17", "sig": "(sceneid, level, x, y, v)", "src": 32084, "st": "logic", "todo": "",
		"sem": "写场景格层数据 SetS(sceneid, x, y, level, v)；sceneid=-2 表示当前场景（仅该函数内归一，SetD 不归一）"},
	18: {"n": "instruct_18", "sig": "(thingid)", "src": 32090, "st": "logic", "todo": "",
		"sem": "背包是否持有 thingid（1..MyThingNum 扫 物品i）"},
	19: {"n": "instruct_19", "sig": "(x, y)", "src": 32114, "st": "logic", "todo": "",
		"sem": "主角瞬移到场景内 (x,y)，并把 SubSceneX/SubSceneY 视口偏移清零"},
	20: {"n": "instruct_20", "sig": "()", "src": 32120, "st": "logic", "todo": "",
		"sem": "队伍是否已满：队伍[TeamNum] >= 0"},
	21: {"n": "instruct_21", "sig": "(personid)", "src": 32129, "st": "logic", "todo": "",
		"sem": "角色离队：定位其 队伍i 后整体左移补位，末位置 -1"},
	22: {"n": "instruct_22", "sig": "()", "src": 32169, "st": "logic", "todo": "",
		"sem": "全队内力清零（内力=0）"},
	23: {"n": "instruct_23", "sig": "(personid, value)", "src": 32176, "st": "logic", "todo": "",
		"sem": "设置人物用毒能力 = value 并按属性上限重算"},
	24: {"n": "instruct_24", "sig": "()", "src": 32180, "st": "logic", "todo": "",
		"sem": "原版即测试桩：弹一句测试提示"},
	25: {"n": "instruct_25", "sig": "(x1, y1, x2, y2)", "src": 32183, "st": "engine",
		"todo": "逐格推进需要地图重绘与帧限速；本层只计算路径并发出 move_camera 效果",
		"sem": "场景内逐格移动主角（先纵后横），每格 DrawSMap + 夜间叠加 + 帧限速"},
	26: {"n": "instruct_26", "sig": "(sceneid, id, v1, v2, v3)", "src": 32223, "st": "logic", "todo": "",
		"sem": "事件槽字段 2/3/4 分别自增 v1/v2/v3（即 event1/event2/event3 事件号的相对偏移）"},
	27: {"n": "instruct_27", "sig": "(id, startpic, endpic)", "src": 32234, "st": "engine",
		"todo": "逐帧改图需要渲染循环；本层只算出帧序列并发 animate 效果",
		"sem": "事件槽 5/6/7 图帧按 startpic..endpic 步进 2 循环（id=-1 改主角 MyPic），结束后还原原图帧"},
	28: {"n": "instruct_28", "sig": "(personid, vmin, vmax)", "src": 32267, "st": "logic", "todo": "",
		"sem": "人物品德是否落在 [vmin, vmax]（字段：品德）"},
	29: {"n": "instruct_29", "sig": "(personid, vmin, vmax)", "src": 32277, "st": "logic", "todo": "",
		"sem": "人物攻击力是否落在 [vmin, vmax]（字段：攻击力）；personid 为主角时按 0 号取"},
	30: {"n": "instruct_30", "sig": "(x1, y1, x2, y2)", "src": 32289, "st": "engine",
		"todo": "逐格行走依赖 instruct_30_sub1 的通行判定与重绘；本层只发出 walk 效果",
		"sem": "主角从当前位置走到 (x2,y2)：先按 x1<x2 右走、x1>x2 左走，再按 y1<y2 下走、y1>y2 上走，每格调 instruct_30_sub1"},
	31: {"n": "instruct_31", "sig": "(num)", "src": 32480, "st": "logic", "todo": "",
		"sem": "金钱是否足够：JY.GOLD >= num"},
	32: {"n": "instruct_32", "sig": "(thingid, num)", "src": 32487, "st": "logic", "todo": "",
		"sem": "背包底层增删：已有则叠加数量，否则占首个空位（物品i=-1）；数量 <=0 则整条左移移除；thingid 为钱时同步 JY.GOLD；秘籍（BookStart..+BookNum）首次入手加资质/声望/天书数量，天书数到 2/4/6..14/15 时触发额外奖励；num=-1 且该物品本质为装备时触发 NoEquipinteam 卸下"},
	33: {"n": "instruct_33", "sig": "(personid, wugongid, flag)", "src": 32774, "st": "logic", "todo": "",
		"sem": "学会武功：写入首个 武功i==0 的格子（等级 0），满格则写 武功12；flag==0 时给出学会武功的提示"},
	34: {"n": "instruct_34", "sig": "(id, value)", "src": 32806, "st": "logic", "todo": "",
		"sem": "资质 += value（AddPersonAttrib），随后 ResetNeili 夹紧内力上限，并提示属性变化文本"},
	35: {"n": "instruct_35", "sig": "(personid, id, wugongid, wugonglevel)", "src": 32813, "st": "logic", "todo": "",
		"sem": "按格号覆盖武功：第 id+1 格写 武功/武功等级；若原格武功等于 优先使用/主运内功/主运轻功 则先清零该标记；随后 ResetNeili"},
	36: {"n": "instruct_36", "sig": "(sex)", "src": 32829, "st": "logic", "todo": "",
		"sem": "主角性别是否等于 sex（字段：性别）"},
	37: {"n": "instruct_37", "sig": "(v)", "src": 32835, "st": "logic", "todo": "",
		"sem": "品德 += v，并滚动提示道德指数的升降幅度（提示本身需渲染）"},
	38: {"n": "instruct_38", "sig": "(sceneid, level, oldpic, newpic)", "src": 32893, "st": "logic", "todo": "",
		"sem": "全场景批量换图：把 sceneid 场景 level 层中值等于 oldpic 的格子改成 newpic"},
	39: {"n": "instruct_39", "sig": "(sceneid)", "src": 32905, "st": "logic", "todo": "",
		"sem": "清掉该场景进入条件（JY.Scene[id] 的「进入条件」字段 = 0）"},
	40: {"n": "instruct_40", "sig": "(flag)", "src": 32908, "st": "logic", "todo": "",
		"sem": "设置主角朝向：a/左=2、d/右=1、s/下=3、w/上=0；朝向改变时 ClearFollow 清跟随队列，并重取站立图"},
	41: {"n": "instruct_41", "sig": "(personid, thingid, num)", "src": 32949, "st": "logic", "todo": "",
		"sem": "人物携带物品增减：命中 携带物品i 则数量 += num（<=0 置 -1），未命中则写入首个空位"},
	42: {"n": "instruct_42", "sig": "()", "src": 32973, "st": "logic", "todo": "",
		"sem": "队伍里是否有女性（队伍i 有效且该人物 性别 == 1）"},
	43: {"n": "instruct_43", "sig": "(thingid)", "src": 32984, "st": "logic", "todo": "",
		"sem": "等价于 instruct_18：背包是否持有该物品"},
	44: {"n": "instruct_44", "sig": "(id1, startpic1, endpic1, id2, startpic2, endpic2)", "src": 32987, "st": "engine",
		"todo": "双对象逐帧动画需渲染循环；本层只算帧对应关系并发 animate 效果",
		"sem": "两个事件槽同步逐帧动画（id=-1 表示主角），第二个对象帧号按 i-startpic1+startpic2 偏移，结束后双方还原原图帧"},
	45: {"n": "instruct_45", "sig": "(id, value)", "src": 33026, "st": "logic", "todo": "",
		"sem": "轻功 += value"},
	46: {"n": "instruct_46", "sig": "(id, value)", "src": 33031, "st": "logic", "todo": "",
		"sem": "内力最大值 += value，并 AddPersonAttrib(内力, 0) 触发内力重算"},
	47: {"n": "instruct_47", "sig": "(id, value)", "src": 33037, "st": "logic", "todo": "",
		"sem": "攻击力 += value"},
	48: {"n": "instruct_48", "sig": "(id, value)", "src": 33053, "st": "logic", "todo": "",
		"sem": "生命最大值 += value，生命 += value"},
	49: {"n": "instruct_49", "sig": "(personid, value)", "src": 33059, "st": "logic", "todo": "",
		"sem": "设置内力性质 = value，含前置限制：有 108 号武功时若同时有 85 号则拒绝（归为易北组合冲突）；有 88+101 或 修炼物品==79 时资质<21 且天赋内功!=101 则拒绝（归为 20 资以下强混沌）"},
	50: {"n": "instruct_50", "sig": "(id1..id5)", "src": 33144, "st": "logic", "todo": "",
		"sem": "背包是否同时持有全部 5 件物品（instruct_18 计数 == 5）"},
	51: {"n": "instruct_51", "sig": "()", "src": 33166, "st": "data", "todo": "对白正文缺 TDX/TRP", "sem": "随机寒暄：instruct_1(2547 + Rnd(18), 114, 0)"},
	52: {"n": "instruct_52", "sig": "()", "src": 33169, "st": "logic", "todo": "云存档上传（RunCloudUpfile）不复刻",
		"sem": "给出当前品德数值提示；原版顺带触发一次云存档上传"},
	53: {"n": "instruct_53", "sig": "()", "src": 33176, "st": "logic", "todo": "",
		"sem": "给出当前声望数值提示（字段：声望）"},
	54: {"n": "instruct_54", "sig": "()", "src": 33179, "st": "logic", "todo": "",
		"sem": "重置全部场景进入条件为 0，再把 2/38 号设 2、75/80 号设 1"},
	55: {"n": "instruct_55", "sig": "(id, num)", "src": 33188, "st": "logic", "todo": "",
		"sem": "事件槽 event1 号（D 表字段 2）是否等于 num"},
	56: {"n": "instruct_56", "sig": "(v)", "src": 33194, "st": "logic", "todo": "",
		"sem": "原版即为空函数（占位指令，无任何行为）"},
	57: {"n": "instruct_57", "sig": "()", "src": 33246, "st": "engine",
		"todo": "需要战斗动画与贴图加载；本层只发出 animate 效果",
		"sem": "主角出招动画（LoadFight 81）同时把 2/3/4 号事件槽按 7690/7748/7806 基址逐帧推进 0..56"},
	58: {"n": "instruct_58", "sig": "()", "src": 33300, "st": "engine",
		"todo": "需连续战斗引擎与对白；本层记录赛制参数并发 battle_series 效果",
		"sem": "武林大会赛制：5 组 × 每组 3 场随机不重复战斗（warid 从 102 起），组间补血补内力，最后清 24..72 号事件槽并给 143 号物品"},
	59: {"n": "instruct_59", "sig": "()", "src": 33368, "st": "logic", "todo": "",
		"sem": "保留主角与畅想绑定伙伴（607 个人觉醒为 1 时保留第二位），其余按 instruct_21 离队；场景 104 另保留 92 号，清空离队归位事件槽"},
	60: {"n": "instruct_60", "sig": "(sceneid, id, num)", "src": 33393, "st": "logic", "todo": "",
		"sem": "事件槽当前图帧（D 表字段 5）是否等于 num"},
	61: {"n": "instruct_61", "sig": "()", "src": 33405, "st": "logic", "todo": "",
		"sem": "11..24 号事件槽的图帧是否全为 4664"},
	62: {"n": "instruct_62", "sig": "(id1, startnum1, endnum1, id2, startnum2, endnum2)", "src": 33413, "st": "engine",
		"todo": "通关需 ED 视频 / 周目菜单 / 云同步；原版内嵌的作弊判定与强制退出不复刻",
		"sem": "通关结算：天书数量==15 时放映 ED、写周目记录并进入 Menu_Restart；否则走异常退出"},
	63: {"n": "instruct_63", "sig": "(personid, sex)", "src": 33474, "st": "logic", "todo": "",
		"sem": "改写人物性别（字段：性别）"},
	64: {"n": "instruct_64", "sig": "()", "src": 34141, "st": "engine",
		"todo": "ShopMenu 商店界面不在本层；本层发出 open_shop 效果",
		"sem": "打开通用商店菜单"},
	65: {"n": "instruct_65", "sig": "()", "src": 34144, "st": "data",
		"todo": "依赖 CC.ShopScene 商店场景表（工程内无该表）",
		"sem": "按当前场景轮换商店事件槽：关掉当前场景 d_shop 与 d_leave 槽，开启下一个场景的商店槽"},
	66: {"n": "instruct_66", "sig": "(id)", "src": 34166, "st": "engine",
		"todo": "音频播放由 AudioManager 负责；本层发出 music 效果",
		"sem": "播放 MIDI 音乐 id（PlayMIDI）"},
	67: {"n": "instruct_67", "sig": "(id)", "src": 34167, "st": "engine",
		"todo": "音频播放由 AudioManager 负责；本层发出 sfx 效果",
		"sem": "播放攻击音效 id（PlayWavAtk）"},
}

## 取单条指令元数据；越界返回空字典（调用方需自行判空，不抛错）
static func spec(opcode: int) -> Dictionary:
	return SPEC.get(opcode, {})

static func has_opcode(opcode: int) -> bool:
	return SPEC.has(opcode)

## 该指令的期望参数个数
static func arity(opcode: int) -> int:
	var s: Dictionary = SPEC.get(opcode, {})
	if s.is_empty():
		return -1
	var sig := String(s.get("sig", "()"))
	if sig == "()":
		return 0
	return sig.count(",") + 1

## 按状态统计条数：{"logic": n, "data": n, "engine": n}
static func status_counts() -> Dictionary:
	var out := {"logic": 0, "data": 0, "engine": 0}
	for k in SPEC:
		var st := String(SPEC[k].get("st", ""))
		if out.has(st):
			out[st] = int(out[st]) + 1
	return out

## 需要用户补数据或补引擎的指令号（st 为 data / engine 的全部条目）。
## 这些条目本版本只做到「记录意图 + 说明缺口」，不会静默空跑。
static func blocked_ids() -> Array[int]:
	var out: Array[int] = []
	for k in SPEC:
		if String(SPEC[k].get("st", "")) != "logic":
			out.append(int(k))
	out.sort()
	return out

## 人类可读的一行状态摘要，供 UI 直接展示
static func status_line() -> String:
	var c := status_counts()
	return "指令语义 %d 条：可求值 %d · 缺数据 %d · 需引擎 %d" % [
		SPEC.size(), int(c["logic"]), int(c["data"]), int(c["engine"])
	]
