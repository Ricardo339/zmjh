## 全局单例（autoload 名 Game）：设置、角色状态、BGM、场景切换与淡入淡出。
extends Node

var controls := preload("res://scripts/ui/controller_input.gd").new()

const XiangxiangStart := preload("res://scripts/data/xiangxiang_start.gd")
const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const FangyuanStoryScript := preload("res://scripts/events/fangyuan_story.gd")
const CheatSystemScript := preload("res://scripts/data/cheat_system.gd")
const CheatPanelScript := preload("res://scripts/ui/cheat_panel.gd")

signal settings_changed
signal scene_transition_finished

var settings: SettingsSystem
var state: GameState
## 当前进入的子地图场景 id；空串 = 大地图主地图。
var current_submap_id: String = ""
## 从子地图返回主地图时的落点坐标（-1,-1 表示无，用主地图 data.start）。
var pending_main_pos: Vector2i = Vector2i(-1, -1)
## 进入子地图前的大地图坐标与来源场景 id；用于 H 键 / 场景出口可靠返回入口附近，
## 与原版出口落点解耦（马车传送或跨场景事件跳转时清空，避免串场景）。
var return_main_pos: Vector2i = Vector2i(-1, -1)
var return_main_scene_id: String = ""
var return_main_label: String = ""
## 进入子地图时的落点覆盖（-1,-1 表示无，用子地图 entrance）；跳转落点经此传递。
var pending_submap_pos: Vector2i = Vector2i(-1, -1)
## 进入子地图时的主角朝向覆盖（0 上 / 1 右 / 2 左 / 3 下；-1 表示不改，延续人物基表 / 原朝向）。
## 事件里的 Go_SubScene(direct) / JY.Base["人方向"] 经此传到新场景。
var pending_submap_dir: int = -1
## 事件程序库（只读数据，跨场景复用；Explore 用它创建 EventGameplay）。
var event_store: EventProgramStore = null
## 事件运行时上下文：事件写入的人物/背包/场景变量跨场景保留；由 EventGameplay 使用。
## 开新档时清空重建（见 apply_new_game）。
var event_ctx: EventContext = null
## 新档待执行的开场事件号（0 = 无）。由 Explore._ready 取走并执行一次。
## src: dream_v2_zh.lua:1313-1360 StartMenu（标准主角 CallCEvent(691)）
var pending_opening_event: int = 0
## 本次进入探索场景是否是新档首进（Explore 据此清空背包 / 银两后再跑开场事件）。
var pending_new_game: bool = false
## 进子地图后是否由 Explore._ready 触发一次当前格经过事件（event3）。
var pending_enter_trigger: bool = false
var _transition_layer: CanvasLayer = null
var _transition_veil: ColorRect = null
var _transition_tween: Tween = null
var _transition_phase: int = 0  # 0=idle, 1=fading_out, 2=fading_in
var _cheat_layer: CanvasLayer = null
var _cheat_panel: Control = null
var _cheat_float_layer: CanvasLayer = null
var _cheat_float_btn: Button = null

func is_scene_transitioning() -> bool:
	return _transition_phase != 0
## 当前探索场景的事件接入层（由 Explore 注册；状态面板「使用」经它调已移植的 UseThing）。
var event_gameplay: Variant = null
## 当前活动战斗场景（BattleScene._ready 注册，_exit_tree 清理）。
## UseThing_Type4 战斗态暗器（War_UseAnqi）经此把暗器交给活动战斗进入选格流程。
var active_battle_scene: Node = null

## 本次「开局 · 创建人物」的选项快照（new_game_panel.gd 组装），随存档保存。
## 只记录玩家选了什么；数值效果另存 new_game_derived。
var new_game_config: Dictionary = {}
## 选项的数值效果快照：初始属性 / 血量倍率 / 内力上限 / 修炼经验倍率 / 模式规则。
## 由 derive_new_game_effects 从 new_game_config 派生；不写进 new_game_config（存档键集合不变）。
var new_game_derived: Dictionary = {}
## 江湖累计游玩时间（秒），随存档持久化，供大地图左上概况卡显示「X时Y分」。
var play_time_sec: float = 0.0

## 创建人物选项集，顺序即原版菜单顺序。
## src: dream_v2.lua:3200 GAME_START1（m[1] 模式 / m[2] 内力性质 / m[4] 难度）
const MODES := ["普通", "单通", "娱乐", "娱单"]
const MP_TYPES := ["阴性", "阳性", "调和"]
const STANDARD_TEMPLATES := [
	"盖世神拳", "灵犀一指", "剑神一笑", "傲世狂刀", "奇门无双",
	"绝世天罡", "仁者无敌", "回天圣手", "毒手药王", "飒沓流星",
]
const TALENT_AGILITY_SKILLS := ["神行百变", "凌波微步", "飞天神行", "天罗地网", "瞬息千里", "梯云纵横"]
const DIFFICULTIES := ["入门", "少侠", "大侠", "掌门", "宗师", "传说", "神话"]

## 开局面板「性别」选项 → 存档 hero 的写法。
## 数值语义 src: dream_v2.lua:3200 GAME_START1（0 男 / 1 女 / 2 太监 / 3 动物）
const SEX_LABEL := {"男性": "男", "女性": "女", "太监": "太监", "动物": "动物"}
const SEX_VALUE := {"男性": 0, "女性": 1, "太监": 2, "动物": 3}

## 全新档初始值（标准主角）。
## src: dream_v2.lua:2057 NewGame（生命最大值 50 / 内力最大值 100 = 生命内力 / 攻防轻 30 + 通关次数，次数上限 2）
const START_HP := 50
const START_MP := 100
const START_STAMINA := 100
const START_COMBAT := 30
const CLEAR_BONUS_CAP := 2

## 新档落点：寻梦阁（场景 70）、坐标 (16,31)，以及随后立刻执行的开场事件 691。
## src: dream_v2_zh.lua:58445-58447（CC.NewGameSceneID=70 / NewGameSceneX=16 / NewGameSceneY=31）、
##     dream_v2_zh.lua:1313-1360（StartMenu：JY.SubScene / 人X1 / 人Y1 写入后 CallCEvent(691)）
const NEW_GAME_SCENE_ID := "70"
const NEW_GAME_POS := Vector2i(16, 31)
const NEW_GAME_EVENT_ID := 691

## 难度 → 觉醒血量倍率 [生命倍率, 生命平加值]。
## src: dream_v2.lua:183230-183560 Health_in_Battle（dif_factor / normal_factor）
const AWAKEN_BY_DIFFICULTY := {
	1: [2, 201], 2: [2, 201], 3: [3, 301], 4: [3, 301],
	5: [3, 501], 6: [4, 501], 7: [5, 801],
}

## 内力最大值上限：资质上限 → 基础上限（未持内功时的 base_cap）。
## src: dream_v2.lua:22348 Get_Attrib_Max_Limit
const INNER_CAP_BY_IQ := [[15, 5499], [30, 5000], [45, 4500], [50, 4000], [60, 3300], [75, 2700], [90, 2100]]
const INNER_CAP_UNMATCHED := 1500
const INNER_CAP_FLOOR := 2999
const INNER_CAP_CEIL := 9999

## 选项集只读副本：面板按钮与派生逻辑共用同一份标签表，避免两处硬编码漂移。
func mode_options() -> Array:
	return MODES.duplicate()

func mp_type_options() -> Array:
	return MP_TYPES.duplicate()

func difficulty_options() -> Array:
	return DIFFICULTIES.duplicate()

func standard_template_options() -> Array:
	return STANDARD_TEMPLATES.duplicate()

func talent_agility_options() -> Array:
	return TALENT_AGILITY_SKILLS.duplicate()

## 从选项快照推导开局数值效果。面板用它做实时预览，apply_new_game 用它落地，两者同源。
func derive_new_game_effects(cfg: Dictionary) -> Dictionary:
	var iq := clampi(int(cfg.get("iq", 1)), 1, 100)
	var diff_no := _option_index(DIFFICULTIES, str(cfg.get("difficulty", DIFFICULTIES[0])), 0) + 1
	var mp_no := _option_index(MP_TYPES, str(cfg.get("mp_type", MP_TYPES[0])), 0)
	var mode_no := _option_index(MODES, str(cfg.get("mode", MODES[0])), 0)
	var clears := clampi(int(cfg.get("clear_count", 0)), 0, CLEAR_BONUS_CAP)
	if str(cfg.get("hero_kind", "标准")) == "畅想":
		return _derive_xiangxiang_effects(cfg, iq, diff_no, mp_no, mode_no, clears)
	var template_id := clampi(int(cfg.get("template", 1)), 1, STANDARD_TEMPLATES.size())
	var template_effects := _standard_template_effects(
		template_id, clears, int(cfg.get("talent_agility_skill", 138)))
	# 标准主角 6 号模板（绝世天罡）：GAME_START1 返回后按所选内力性质决定天赋内功，
	# 随后强制改为调和（内力性质=2）（src: dream_v2_zh.lua:2946-2956）。
	if template_id == 6:
		var inner_talent := 107
		if mp_no == 0:
			inner_talent = 107
		elif mp_no == 1:
			inner_talent = 106
		else:
			inner_talent = 108
		template_effects["天赋内功"] = inner_talent
		template_effects["内力性质"] = 2
		mp_no = 2
	var starting_mp := START_MP
	var starting_mp_max := START_MP
	if template_effects.has("内力"):
		starting_mp = int(template_effects["内力"])
	if template_effects.has("内力最大值"):
		starting_mp_max = int(template_effects["内力最大值"])
	var atk := START_COMBAT + clears
	var defense := START_COMBAT + clears
	var agility := START_COMBAT + clears
	if template_effects.has("攻击力"):
		atk = int(template_effects["攻击力"])
	if template_effects.has("防御力"):
		defense = int(template_effects["防御力"])
	if template_effects.has("轻功"):
		agility = int(template_effects["轻功"])
	var awaken: Array = AWAKEN_BY_DIFFICULTY.get(diff_no, AWAKEN_BY_DIFFICULTY[1])
	# 模式：普通 / 娱乐 = 队友可参战（上场上限六人）；单通 / 娱单 = 只主角参战。
	# 娱乐 / 娱单 = 叠加肉鸽（战斗后三选一，十次重置，只有重置时可存档）。
	# src: dream_v2.lua:3200 GAME_START1 的 sm 说明文案
	var solo := mode_no == 1 or mode_no == 3
	var roguelike := mode_no == 2 or mode_no == 3
	# 娱乐 / 娱单 且难度 > 入门+1：开局补发道具 326 × (难度 - 2)。
	# src: dream_v2.lua:1372-1376（StartMenu 的开局道具分支）
	var penalty_count := maxi(0, diff_no - 2) if roguelike else 0
	return {
		"level": 1,
		"exp": 0,
		"hp": START_HP, "hp_max": START_HP,
		"mp": starting_mp, "mp_max": starting_mp_max,
		"stamina": START_STAMINA,
		"atk": atk,
		"def": defense,
		"agi": agility,
		"iq": iq,
		"mp_type": mp_no,
		"difficulty_no": diff_no,
		"hp_factor": int(awaken[0]),
		"hp_bonus_flat": int(awaken[1]),
		"awaken_label": awaken_label_for_difficulty(diff_no),
		"special_skill": special_skill_for_iq(iq),
		"inner_cap": inner_cap_for_iq(iq),
		"train_exp_mul": train_exp_mul_for_iq(iq),
		"solo_battle": solo,
		"roguelike": roguelike,
		"team_limit": 1 if solo else 6,
		# 原版模式存 Base["模式"]：标准开局与畅想一样必须落到 EventContext，
		# 否则单通/娱单的强制参战、战前准备和结局判定全部读回 0（普通）。
		"mode_no": mode_no,
		"penalty_item_id": 326,
		"penalty_item_count": penalty_count,
		"template": template_id,
		"template_name": STANDARD_TEMPLATES[template_id - 1],
		"template_effects": template_effects,
	}

## 畅想主角开局派生预览：ClonePerson flag=1 + ROLEVAULE + NewGame 专属分支。
func _derive_xiangxiang_effects(cfg: Dictionary, iq: int, diff_no: int, mp_no: int,
		mode_no: int, clears: int) -> Dictionary:
	var pc := cfg.duplicate(true)
	pc["iq"] = iq
	pc["mp_type_no"] = mp_no
	pc["mode_no"] = mode_no
	pc["clear_count"] = clears
	pc["clone_tier"] = clampi(int(cfg.get("clone_tier", 1)), 1, 10)
	var st: Dictionary = XiangxiangStart.preview_stats(pc)
	# 桃谷六仙 3109–3115、武三通 3210–3212 强制单通。预览和进入剧情使用相同模式。
	if int(st.get("mode_override", -1)) >= 0:
		mode_no = int(st.mode_override)
	var solo := mode_no == 1 or mode_no == 3
	var roguelike := mode_no == 2 or mode_no == 3
	var penalty_count := maxi(0, diff_no - 2) if roguelike else 0
	var iq_eff := int(st.get("iq", iq))
	var xx_pid := int(st.get("pid", 1))
	var xx_tier := int(pc.get("clone_tier", 1))
	var xawk: Array = _xx_awaken(xx_pid, diff_no, xx_tier)
	return {
		"level": 1,
		"exp": 0,
		"hp": int(st.get("hp", START_HP)), "hp_max": int(st.get("hp_max", START_HP)),
		"mp": int(st.get("mp", START_MP)), "mp_max": int(st.get("mp_max", START_MP)),
		"stamina": int(st.get("stamina", START_STAMINA)),
		"atk": int(st.get("atk", START_COMBAT)),
		"def": int(st.get("def", START_COMBAT)),
		"agi": int(st.get("agi", START_COMBAT)),
		"iq": iq_eff,
		"mp_type": int(st.get("mp_type", mp_no)),
		"difficulty_no": diff_no,
		"hp_factor": int(xawk[1]),
		"hp_bonus_flat": int(xawk[2]),
		"awaken_label": str(xawk[0]),
		"special_skill": special_skill_for_iq(iq_eff, xx_pid),
		"inner_cap": inner_cap_for_iq(iq_eff),
		"train_exp_mul": train_exp_mul_for_iq(iq_eff),
		"solo_battle": solo,
		"roguelike": roguelike,
		"team_limit": 1 if solo else 6,
		"penalty_item_id": 326,
		"penalty_item_count": penalty_count,
		"template": 1,
		"template_name": str(st.get("name", "畅想")),
		"template_effects": {},
		"is_xiangxiang": true,
		"mode_no": mode_no,
		"clone_pid": int(st.get("pid", 1)),
		"hero_name": str(st.get("name", "")),
		"head_id": str(int(st.get("head_id", 0))),
		"sex_label": "女" if int(st.get("sex", 0)) == 1 else ("太监" if int(st.get("sex", 0)) == 2 else ("动物" if int(st.get("sex", 0)) == 3 else "男")),
		"martial": st.get("martial", [0, 0, 0, 0, 0]),
	}

## 标准主角 ChooseBZ() 的确定分支（src: dream_v2_zh.lua:3796-3944）。
## 武功格来源尚未确认，保持新档现有清空规则。
func _standard_template_effects(template_id: int, clears: int, talent_skill_id: int) -> Dictionary:
	var effects: Dictionary = {}
	match template_id:
		1: effects["拳掌功夫"] = 50
		2: effects["指法技巧"] = 50
		3: effects["御剑能力"] = 50
		4: effects["耍刀技巧"] = 50
		5: effects["特殊兵器"] = 50
		6:
			effects["内力最大值"] = 500
			effects["内力"] = 500
		7:
			effects["品德"] = 100
			for key in ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器"]:
				effects[key] = 40
			effects["天赋内功"] = 85
		8:
			for key in ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器"]:
				effects[key] = 40
			effects["医疗能力"] = 200
			effects["用毒能力"] = 200
			effects["解毒能力"] = 200
			effects["天赋内功"] = 88
		9:
			for key in ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器"]:
				effects[key] = 40
			effects["用毒能力"] = 300
			effects["解毒能力"] = 300
			effects["攻击带毒"] = 100
			effects["天赋内功"] = 87
		10:
			effects["轻功"] = 80 + clears
			effects["天赋轻功"] = clampi(talent_skill_id, 138, 143)
	return effects

## 难度 → 觉醒血量标签（标准主角分支，不含畅想与 CONFIG.HPTYPE 特例）。
## src: dream_v2.lua:3360 GAME_START1 的 JXHXL
func awaken_label_for_difficulty(diff_no: int) -> String:
	if diff_no < 3:
		return "加201"
	if diff_no < 5:
		return "加301"
	if diff_no < 7:
		return "加501"
	return "双倍"

## 畅想 XNHY 名单（src: dream_v2_zh.lua:15777 / 58323）：心念合一替代左右互搏太玄/左右互搏。
const XNHY_IDS := [58, 152, 645]

## 资质 → 特殊武功。标准主角按资质区间取值；畅想 XNHY 名单按原版 zjwz 分支。
## src: dream_v2_zh.lua:3313-3353 GAME_START1 的 zjwz 推导
func special_skill_for_iq(iq: int, pid: int = 0) -> String:
	if pid in XNHY_IDS:
		if iq <= 30:
			return "心念合一、太玄神功"
		if iq <= 50:
			return "心念合一"
	if iq <= 30:
		return "左右互搏、太玄神功"
	if iq <= 50:
		return "左右互搏"
	if iq <= 79:
		return "逆转乾坤"
	return "斗转星移"

## 畅想主角觉醒血量显示/倍率（GAME_START1 L3357-3397，仅用于面板展示与倍率预览）。
func _xx_awaken(pid: int, diff_no: int, tier: int) -> Array:
	if pid == FangyuanSystemScript.PID:
		return ["双倍", 2, 201]
	if pid == 143:
		return ["加201", 2, 201]
	if pid in [5, 15, 27, 57, 66, 85, 114, 155, 592, 596, 624, 679, 680, 585]:
		return ["双倍", 2, 201]
	if diff_no < 3:
		return ["双倍", 2, 201]
	if diff_no == 6:
		if tier > 4:
			return ["双倍", 2, 201]
		if tier > 2:
			return ["三倍", 3, 301]
		return ["四倍", 4, 501]
	if diff_no > 6:
		return ["双倍", 2, 201]
	return ["三倍", 3, 301]

## 资质 → 内力最大值上限（无内功时的 base_cap，再按 2999..9999 夹取）。
## src: dream_v2.lua:22348 Get_Attrib_Max_Limit
func inner_cap_for_iq(iq: int) -> int:
	var base := INNER_CAP_UNMATCHED
	for pair: Array in INNER_CAP_BY_IQ:
		if iq <= int(pair[0]):
			base = int(pair[1])
			break
	return clampi(base, INNER_CAP_FLOOR, INNER_CAP_CEIL)

## 创建人物面板的「内力上限」按原版 Get_Attrib_Max_Limit 完整计算（身份/复制身份、内功数、
## 天赋内功、品德、标准模板 6 等），与真正开局时的人物字典保持一致；不写任何运行时数据。
func preview_inner_cap(cfg: Dictionary, d: Dictionary) -> int:
	var base := {"标准": 0, "畅想": -1}
	var person := {}
	if str(cfg.get("hero_kind", "标准")) == "畅想":
		var pc := cfg.duplicate(true)
		pc["iq"] = int(d.get("iq", 50))
		pc["mp_type_no"] = int(d.get("mp_type", 0))
		pc["mode_no"] = int(d.get("mode_no", 0))
		pc["clear_count"] = clampi(int(cfg.get("clear_count", 0)), 0, CLEAR_BONUS_CAP)
		pc["clone_tier"] = clampi(int(cfg.get("clone_tier", 1)), 1, 10)
		var base0: Dictionary = XiangxiangStart.role_to_jy(ContentDB.get_role("0"))
		var built: Dictionary = XiangxiangStart.build_hero(pc, ContentDB.get_hero(), base0)
		var jy: Variant = built.get("jy", {})
		person = jy if jy is Dictionary else {}
		base = {"标准": 0, "畅想": int(built.get("pid", 1)),
			"层数": int(pc.get("clone_tier", 1))}
	else:
		var sex := int(SEX_VALUE.get(str(cfg.get("sex", "男性")), 0))
		person = _fresh_start_jy(d, str(cfg.get("name", "陆离")), sex)
		base = {"标准": int(d.get("template", 1)), "畅想": -1}
	return BattleRules.get_attrib_max_limit(person, "内力最大值", 0, 0, base)

## 预览与战后修炼共用 TrainNeedExp 的资质系数，尚未乘秘籍基础经验与等级。
func train_exp_mul_for_iq(iq: int) -> float:
	return preload("res://scripts/battle/battle_rules.gd").train_exp_percent(iq) / 100.0

## 应用开局配置：状态重置为全新档，把选项的数值效果写进运行时主角（ContentDB 的 save_state.hero）。
func apply_new_game(cfg: Dictionary) -> void:
	new_game_config = cfg.duplicate(true)
	new_game_derived = derive_new_game_effects(new_game_config)
	var d := new_game_derived
	var nm := str(cfg.get("name", "")).strip_edges()
	if nm == "":
		nm = "陆离"
	var sex_name := str(cfg.get("sex", "男性"))
	if str(cfg.get("hero_kind", "标准")) == "畅想":
		var pc := new_game_config.duplicate(true)
		pc["iq"] = int(d["iq"])
		pc["mp_type_no"] = int(d["mp_type"])
		pc["mode_no"] = int(d.mode_no)
		new_game_config["mode"] = MODES[pc.mode_no]
		pc["clear_count"] = clampi(int(cfg.get("clear_count", 0)), 0, CLEAR_BONUS_CAP)
		pc["clone_tier"] = clampi(int(cfg.get("clone_tier", 1)), 1, 10)
		var base0: Dictionary = XiangxiangStart.role_to_jy(ContentDB.get_role("0"))
		var built: Dictionary = XiangxiangStart.build_hero(pc, ContentDB.get_hero(), base0)
		var patch: Dictionary = built.get("patch", {})
		ContentDB.patch_hero(patch)
		new_game_derived["xx_extra"] = built.get("extra", {})
		new_game_derived["clone_pid"] = int(built.get("pid", 1))
		new_game_derived["hero_name"] = str(built.get("name", nm))
		var jy: Dictionary = built.get("jy", {})
		state = GameState.load_default()
		state.name = str(jy.get("姓名", nm))
		state.sex_label = str(built.get("sex_label", "男"))
		state.level = int(jy.get("等级", 1))
		state.exp = int(jy.get("经验", 0))
		state.exp_max = 0
		state.hp = int(jy.get("生命", 50))
		state.hp_max = int(jy.get("生命最大值", 50))
		state.mp = int(jy.get("内力", 100))
		state.mp_max = int(jy.get("内力最大值", 100))
		state.attack = int(jy.get("攻击力", 30))
		state.defense = int(jy.get("防御力", 30))
		state.agility = int(jy.get("轻功", 30))
		state.inner = int(jy.get("内力", 100))
		state.skills = (patch.get("skills", []) as Array).duplicate(true)
		state.attrs["资质"] = int(jy.get("资质", 50))
		state.attrs["攻击"] = int(jy.get("攻击力", 30))
		state.attrs["防御"] = int(jy.get("防御力", 30))
		state.attrs["轻功"] = int(jy.get("轻功", 30))
		state.attrs["内力"] = int(jy.get("内力", 100))
		state.attrs["内力性质"] = int(jy.get("内力性质", 0))
		state.attrs["品德"] = int(jy.get("品德", 50))
		state.attrs["体力"] = int(jy.get("体力", 100))
		state.attrs["生命"] = int(jy.get("生命", 50))
		state.attrs["生命最大值"] = int(jy.get("生命最大值", 50))
		state.attrs["内力最大值"] = int(jy.get("内力最大值", 100))
	else:
		var sex_label := str(SEX_LABEL.get(sex_name, "男"))
		var sex := int(SEX_VALUE.get(sex_name, 0))
		ContentDB.patch_hero({
			"name": nm,
			"sex": sex,
			"sex_label": sex_label,
			"head_id": str((500 if sex == 1 else 280) + int(d["template"])),
			"level": int(d["level"]),
			"attrs": _fresh_start_attrs(d),
			"skills": [],
			"jy": _fresh_start_jy(d, nm, sex),
			# 标准新档必须清除上一个畅想人物留下的复制身份标记，否则标准女主会被
			# _build_unit 误判成畅想而错用 fight000。
			"clone_role_id": "",
		})
		state = GameState.load_default()
		state.name = nm
		state.sex_label = sex_label
		state.level = int(d["level"])
		state.exp = int(d["exp"])
		# 升级经验曲线依赖原版 TrainNeedExp 的「修炼物品·需经验」表，重制版无修炼系统，留 0 不编造。
		state.exp_max = 0
		state.hp = int(d["hp"])
		state.hp_max = int(d["hp_max"])
		state.mp = int(d["mp"])
		state.mp_max = int(d["mp_max"])
		state.attack = int(d["atk"])
		state.defense = int(d["def"])
		state.agility = int(d["agi"])
		state.inner = int(d["mp"])
		state.skills = []
		state.attrs["资质"] = int(d["iq"])
		state.attrs["攻击"] = int(d["atk"])
		state.attrs["防御"] = int(d["def"])
		state.attrs["轻功"] = int(d["agi"])
		state.attrs["内力"] = int(d["mp"])
		for key in d["template_effects"]:
			state.attrs[String(key)] = d["template_effects"][key]
	# 新开局落点：原版 StartMenu 写 JY.SubScene = CC.NewGameSceneID（70 寻梦阁）、
	# 人X1 = CC.NewGameSceneX（16）、人Y1 = CC.NewGameSceneY（31），随后立刻 CallCEvent(691)。
	# 落点不是场景 entrance（寻梦阁 entrance 为 (40,31)），按原版坐标直接站过去。
	current_submap_id = NEW_GAME_SCENE_ID
	pending_main_pos = Vector2i(-1, -1)
	return_main_pos = Vector2i(-1, -1)
	return_main_scene_id = ""
	return_main_label = ""
	pending_submap_pos = NEW_GAME_POS
	pending_submap_dir = -1
	pending_opening_event = FangyuanStoryScript.OPENING_EVENT_ID if (str(cfg.get("hero_kind", "标准")) == "畅想" and int(new_game_derived.get("clone_pid", 0)) == FangyuanSystemScript.PID) else NEW_GAME_EVENT_ID
	pending_new_game = true
	pending_enter_trigger = false
	# 新档：事件运行时状态与江湖时间从头开始
	event_ctx = null
	play_time_sec = 0.0

## 全新档主角 attrs：以人物基表 Person[0] 为模板（技巧 / 阈值 / 生命增长 沿用），
## 再用 NewGame 的初始值覆盖。攻防轻三项在该开局下同值，数组顺序不影响显示。
func _fresh_start_attrs(d: Dictionary) -> Dictionary:
	var base: Dictionary = ContentDB.get_role("0").get("attrs", {})
	var attrs := base.duplicate(true)
	attrs["生命"] = int(d["hp"])
	attrs["生命最大值"] = int(d["hp_max"])
	attrs["内力"] = int(d["mp"])
	attrs["内力最大值"] = int(d["mp_max"])
	attrs["体力"] = int(d["stamina"])
	attrs["资质"] = int(d["iq"])
	attrs["内力性质"] = int(d["mp_type"])
	attrs["经验"] = int(d["exp"])
	# 血量翻倍：新角色六如觉醒 = 0，Health_in_Battle 会把它压回 1，觉醒后才吃难度倍率。
	attrs["血量翻倍"] = 1
	attrs["攻防轻"] = [int(d["atk"]), int(d["def"]), int(d["agi"])]
	for key in d["template_effects"]:
		attrs[String(key)] = d["template_effects"][key]
	return attrs

## 新档主角的原版中文键（save_state.hero.jy）。
## EventContext._person_from_row 最后才合并 jy，会盖掉 attrs 推出来的同名值；不同步的话
## 事件层看到的仍是存档模板的 30 级 / 746 血 / 武功1 等旧值。这里只写 apply_new_game 已经
## 确定的同名数值与「空」哨兵（-1 / 0），不编造未取得的新档模板（LoadRecord(0)）。
func _fresh_start_jy(d: Dictionary, nm: String, sex: int) -> Dictionary:
	# 从人物基表 Person[0] 重建，不能从上一档主角 jy 继承（否则品德/医疗/武功等
	# 未被显式重置的字段会把上一局状态带进标准新档）。
	var cur: Variant = ContentDB.get_role("0").get("jy", {})
	var jy: Dictionary = (cur as Dictionary).duplicate(true) if cur is Dictionary else {}
	jy["姓名"] = nm
	jy["性别"] = sex
	jy["等级"] = int(d["level"])
	jy["经验"] = int(d["exp"])
	jy["生命"] = int(d["hp"])
	jy["生命最大值"] = int(d["hp_max"])
	jy["内力"] = int(d["mp"])
	jy["内力最大值"] = int(d["mp_max"])
	jy["体力"] = int(d["stamina"])
	jy["资质"] = int(d["iq"])
	jy["内力性质"] = int(d["mp_type"])
	jy["攻击力"] = int(d["atk"])
	jy["防御力"] = int(d["def"])
	jy["轻功"] = int(d["agi"])
	jy["标准"] = int(d["template"])
	jy["头像代号"] = (500 if sex == 1 else 280) + int(d["template"])
	# 原版把主角武器 / 防具 / 辅助装备归还背包并置 -1；本工程新档背包整体清空，直接置 -1。
	jy["武器"] = -1
	jy["副手"] = -1
	jy["防具"] = -1
	jy["辅助装备"] = -1
	# 武功格（原版 CC.KfNum = 12）：skills 已置空，jy 里的旧武功必须一并清掉。
	for i in range(1, 13):
		jy["武功%d" % i] = 0
		jy["武功等级%d" % i] = 0
	for i in range(1, 5):
		jy["携带物品%d" % i] = -1
		jy["携带物品数量%d" % i] = 0
	# 新角色没有在修炼的秘籍：use_thing_type2 用 -1 表示「未修炼」。
	jy["修炼物品"] = -1
	jy["物品修炼点数"] = 0
	jy["修炼点数"] = 0
	# 先天武学天赋位 / 状态：新角色从零开始，随后只写入模板明确给出的值。
	for k in ["天赋外功1", "天赋外功2", "天赋外功3", "天赋外功4",
			"天赋内功", "天赋轻功", "主运内功", "主运轻功", "六如觉醒"]:
		jy[k] = 0
	# 新档从人物基表 Person[0] 重新取 5 组出招动画：原版男性/太监/动物标准主角沿用基表，
	# 只有女性标准主角额外覆盖为固定女表（dream_v2_zh.lua:3787-3795 / 4829-4846）。
	# 不先复位会把上一次新档的女主动画带到男档。
	var base_jy: Dictionary = ContentDB.get_role("0").get("jy", {})
	for i in range(5):
		for prefix in ["出招动画帧数", "出招动画延迟", "武功音效延迟"]:
			var anim_key := "%s%d" % [prefix, i + 1]
			jy[anim_key] = int(base_jy.get(anim_key, 0))
	if sex == 1:
		var fn := [0, 9, 8, 8, 9]
		var fd := [0, 5, 4, 4, 5]
		var sd := [0, 7, 6, 6, 7]
		for i in range(5):
			jy["出招动画帧数%d" % (i + 1)] = int(fn[i])
			jy["出招动画延迟%d" % (i + 1)] = int(fd[i])
			jy["武功音效延迟%d" % (i + 1)] = int(sd[i])
	for key in d["template_effects"]:
		jy[String(key)] = d["template_effects"][key]
	return jy

## 选项标签 → 序号；未命中返回 fallback。
static func _option_index(options: Array, label: String, fallback: int) -> int:
	var idx := options.find(label)
	return idx if idx >= 0 else fallback

func _ready() -> void:
	MobileUI.configure()
	controls.name = "ControllerInput"
	add_child(controls)
	settings = SettingsSystem.new()
	settings.load()
	settings.apply()
	state = GameState.load_default()
	CheatSystemScript.ensure_loaded()
	if CheatSystemScript.is_unlocked():
		call_deferred("sync_cheat_float_button")

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and MobileUI.active and is_inside_tree():
		MobileUI.back(get_viewport())

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke: InputEventKey = event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if is_cheat_panel_open():
		if ke.keycode == KEY_F9 or ke.keycode == KEY_ESCAPE:
			close_cheat_panel()
			get_viewport().set_input_as_handled()
		return
	if CheatSystemScript.is_unlocked() and ke.keycode == KEY_F9:
		open_cheat_panel()
		get_viewport().set_input_as_handled()

func _ensure_cheat_ui() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	if _cheat_layer == null or not is_instance_valid(_cheat_layer):
		_cheat_layer = CanvasLayer.new()
		_cheat_layer.name = "CheatPanelLayer"
		_cheat_layer.layer = 90
		tree.root.add_child(_cheat_layer)
	if _cheat_panel == null or not is_instance_valid(_cheat_panel):
		_cheat_panel = CheatPanelScript.new()
		_cheat_panel.name = "CheatPanel"
		_cheat_panel.closed.connect(sync_cheat_float_button)
		_cheat_panel.locked_and_hidden.connect(sync_cheat_float_button)
		_cheat_panel.float_button_toggled.connect(func(_v: bool): sync_cheat_float_button())
		_cheat_layer.add_child(_cheat_panel)
	if _cheat_float_layer == null or not is_instance_valid(_cheat_float_layer):
		_cheat_float_layer = CanvasLayer.new()
		_cheat_float_layer.name = "CheatFloatLayer"
		_cheat_float_layer.layer = 89
		tree.root.add_child(_cheat_float_layer)
		var holder := Control.new()
		holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cheat_float_layer.add_child(holder)
		var btn := Button.new()
		btn.name = "CheatFloatBtn"
		btn.text = "改 · 修改器 [F9]"
		btn.focus_mode = Control.FOCUS_NONE
		btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		btn.grow_vertical = Control.GROW_DIRECTION_BEGIN
		btn.offset_right = -20.0
		btn.offset_bottom = -20.0
		btn.custom_minimum_size = Vector2(180, 52) if MobileUI.active else Vector2(132, 34)
		btn.theme = UITheme.make_sw_theme()
		btn.add_theme_font_size_override("font_size", MobileUI.size_for(21, 18) if MobileUI.active else 13)
		UITheme.style_sw_button(btn, "cinnabar", 12, 5)
		btn.pressed.connect(toggle_cheat_panel)
		holder.add_child(btn)
		_cheat_float_btn = btn

func sync_cheat_float_button() -> void:
	if not CheatSystemScript.is_unlocked():
		if _cheat_float_btn != null and is_instance_valid(_cheat_float_btn):
			_cheat_float_btn.hide()
		return
	_ensure_cheat_ui()
	if _cheat_float_btn != null and is_instance_valid(_cheat_float_btn):
		_cheat_float_btn.visible = CheatSystemScript.show_float_button and not is_cheat_panel_open()

func unlock_and_open_cheat_panel() -> void:
	CheatSystemScript.unlock_by_code(CheatSystemScript.SECRET_CODE)
	open_cheat_panel()

func open_cheat_panel() -> void:
	if not CheatSystemScript.is_unlocked():
		return
	_ensure_cheat_ui()
	if _cheat_panel != null and is_instance_valid(_cheat_panel):
		_cheat_panel.call("open_panel")
		sync_cheat_float_button()

func close_cheat_panel() -> void:
	if _cheat_panel != null and is_instance_valid(_cheat_panel):
		_cheat_panel.call("close_panel")
	sync_cheat_float_button()

func toggle_cheat_panel() -> void:
	if not CheatSystemScript.is_unlocked():
		return
	if is_cheat_panel_open():
		close_cheat_panel()
	else:
		open_cheat_panel()

func is_cheat_panel_open() -> bool:
	return _cheat_panel != null and is_instance_valid(_cheat_panel) and _cheat_panel.visible

func _process(delta: float) -> void:
	play_time_sec += delta

func format_play_time() -> String:
	var total_min := int(floor(play_time_sec / 60.0))
	var h := total_min / 60
	var m := total_min % 60
	return "%d时%02d分" % [h, m]

## 场景切换 + 独立最高层黑幕淡入淡出（layer=100）
func change_scene(scene_path: String) -> void:
	if _transition_phase == 1:
		return
	if _transition_phase == 2 and _transition_tween != null and _transition_tween.is_valid():
		_transition_tween.kill()
		_transition_tween = null
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	if _transition_layer == null or not is_instance_valid(_transition_layer):
		var layer := CanvasLayer.new()
		layer.name = "SceneTransitionLayer"
		layer.layer = 100
		tree.root.add_child(layer)
		_transition_layer = layer
		var veil := ColorRect.new()
		veil.name = "TransitionVeil"
		veil.color = Color(0.0, 0.0, 0.0, 0.0)
		veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
		veil.visible = false
		layer.add_child(veil)
		_transition_veil = veil
	var is_hl := DisplayServer.get_name() == "headless"
	var d_out: float = 0.04 if is_hl else 0.22
	var d_in: float = 0.04 if is_hl else 0.25
	_transition_phase = 1
	_transition_veil.visible = true
	_transition_veil.mouse_filter = Control.MOUSE_FILTER_STOP
	var tw_out: Tween = create_tween()
	_transition_tween = tw_out
	tw_out.tween_property(_transition_veil, "color:a", 1.0, d_out)
	await tw_out.finished
	if not is_inside_tree():
		return
	_transition_tween = null
	var fx_layer: Node = get_tree().root.get_node_or_null("EventFxLayer")
	if fx_layer != null and fx_layer.has_method("reset_veil"):
		fx_layer.call("reset_veil")
	get_tree().change_scene_to_file(scene_path)
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_transition_phase = 2
	if _transition_veil != null and is_instance_valid(_transition_veil):
		var tw_in: Tween = create_tween()
		_transition_tween = tw_in
		tw_in.tween_property(_transition_veil, "color:a", 0.0, d_in)
		await tw_in.finished
		if not is_inside_tree():
			return
		if _transition_phase != 2 or _transition_tween != tw_in:
			return
		_transition_tween = null
		if _transition_veil != null and is_instance_valid(_transition_veil):
			_transition_veil.visible = false
			_transition_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transition_phase = 0
	scene_transition_finished.emit()

func request_quit() -> void:
	get_tree().quit()

## 采集当前完整进度快照（角色状态 + 地图/坐标/朝向 + 完整 EventContext 运行态），供 SaveSystem 写入。
func capture_save_payload(scene_name: String, map_name: String, cell: Vector2i, dir: int) -> Dictionary:
	var hero_name := state.name if state != null else "陆离"
	var hero_level := state.level if state != null else 1
	var head_id := ""
	var iq := int(new_game_config.get("iq", 50))
	var mp_type_i := 2
	var sex_label := state.sex_label if state != null and not state.sex_label.is_empty() else "男"
	var morality := 50
	var tianshu := 0
	var gold := 0
	var party_count := 1
	var hero_row := ContentDB.get_hero()
	if not hero_row.is_empty():
		head_id = str(hero_row.get("head_id", ""))
		var hattrs: Variant = hero_row.get("attrs", {})
		if hattrs is Dictionary:
			iq = int((hattrs as Dictionary).get("资质", iq))
			mp_type_i = int((hattrs as Dictionary).get("内力性质", mp_type_i))
	if event_ctx != null:
		gold = event_ctx.gold
		tianshu = int(event_ctx.base.get("天书数量", 0))
		if event_ctx.persons.has(0):
			var p0: Dictionary = event_ctx.persons[0]
			if not String(p0.get("姓名", "")).is_empty():
				hero_name = String(p0["姓名"])
			hero_level = int(p0.get("等级", hero_level))
			if p0.has("头像代号"):
				head_id = str(int(p0["头像代号"]))
			iq = int(p0.get("资质", iq))
			mp_type_i = int(p0.get("内力性质", mp_type_i))
			morality = int(p0.get("品德", morality))
		var pc := 0
		for i in range(1, EventContext.TEAM_NUM + 1):
			if event_ctx.party_at(i) >= 0:
				pc += 1
		party_count = maxi(1, pc)
	var mp_type_label := "阴性" if mp_type_i == 0 else ("阳性" if mp_type_i == 1 else "调和")
	var payload: Dictionary = {
		"summary": {
			"hero_name": hero_name,
			"level": hero_level,
			"head_id": head_id,
			"iq": iq,
			"mp_type_label": mp_type_label,
			"sex_label": sex_label,
			"difficulty": String(new_game_config.get("difficulty", "入门")),
			"mode": String(new_game_config.get("mode", "普通")),
			"hero_kind": String(new_game_config.get("hero_kind", "标准")),
			"week": int(new_game_config.get("week", 1)),
			"tianshu": tianshu,
			"morality": morality,
			"play_time_sec": play_time_sec,
			"scene_name": scene_name,
			"x": cell.x,
			"y": cell.y,
			"gold": gold,
			"party_count": party_count,
			"has_event_ctx": event_ctx != null,
		},
		"state": state.to_dict() if state != null else {},
		"submap_id": current_submap_id,
		"map": map_name,
		"scene_name": scene_name,
		"position": {"x": cell.x, "y": cell.y},
		"dir": dir,
		"play_time_sec": play_time_sec,
		"return_main_pos": {"x": return_main_pos.x, "y": return_main_pos.y},
		"return_main_scene_id": return_main_scene_id,
		"return_main_label": return_main_label,
		"new_game": new_game_config.duplicate(true),
		"new_game_derived": new_game_derived.duplicate(true),
		"hero_patch": hero_row.duplicate(true),
	}
	if event_ctx != null:
		payload["event_ctx"] = event_ctx.to_save_dict()
	return payload

## 应用存档快照并切换到对应探索场景（完整恢复人物、背包、事件 D/S 表与落点）。
func apply_save_payload(payload: Dictionary, reload_scene: bool = true) -> bool:
	if payload.is_empty():
		return false
	if payload.has("state") and payload["state"] is Dictionary:
		if state == null:
			state = GameState.load_default()
		state.from_dict(payload["state"] as Dictionary)
	if payload.has("new_game") and payload["new_game"] is Dictionary:
		new_game_config = (payload["new_game"] as Dictionary).duplicate(true)
	if payload.has("new_game_derived") and payload["new_game_derived"] is Dictionary:
		new_game_derived = (payload["new_game_derived"] as Dictionary).duplicate(true)
	elif not new_game_config.is_empty():
		new_game_derived = derive_new_game_effects(new_game_config)
	# 旧档的 new_game_derived 可能没有 mode_no：按开局配置补回，避免读档后模式退回普通。
	if not new_game_derived.has("mode_no") and not new_game_config.is_empty():
		new_game_derived["mode_no"] = maxi(0, MODES.find(str(new_game_config.get("mode", MODES[0]))))
	if payload.has("hero_patch") and payload["hero_patch"] is Dictionary and not (payload["hero_patch"] as Dictionary).is_empty():
		ContentDB.patch_hero(payload["hero_patch"] as Dictionary)

	if payload.has("event_ctx") and payload["event_ctx"] is Dictionary:
		event_ctx = EventContext.new()
		event_ctx.from_save_dict(payload["event_ctx"] as Dictionary)
		# 16652–16656、20877–20887。只有普通读档清空畅想胡逸之的连胜，一梦模式保留。
		if int(event_ctx.base.get("畅想", -1)) == 567 and int(event_ctx.base.get("一梦", 0)) == 0:
			event_ctx.set_attrib(0, "个人觉醒", 0)
		if int(event_ctx.base.get("难度", 0)) <= 0:
			event_ctx.base["难度"] = clampi(int(new_game_derived.get("difficulty_no", 1)), 1, 7)
		if int(new_game_derived.get("mode_no", -1)) >= 0:
			event_ctx.base["模式"] = int(new_game_derived.get("mode_no", 0))
		event_ctx.apply_npc_defaults(true)
	else:
		event_ctx = null

	var sub_id := String(payload.get("submap_id", ""))
	if sub_id.is_empty():
		var mname := String(payload.get("map", "main"))
		if mname != "main" and mname.is_valid_int():
			sub_id = mname
	current_submap_id = sub_id

	var pos_v: Variant = payload.get("position", {})
	var pos := Vector2i(-1, -1)
	if pos_v is Dictionary:
		pos = Vector2i(int((pos_v as Dictionary).get("x", -1)), int((pos_v as Dictionary).get("y", -1)))
	if current_submap_id.is_empty():
		pending_main_pos = pos
		pending_submap_pos = Vector2i(-1, -1)
	else:
		pending_submap_pos = pos
		pending_main_pos = Vector2i(-1, -1)

	pending_submap_dir = int(payload.get("dir", -1))
	play_time_sec = float(payload.get("play_time_sec", 0.0))
	var rmp: Variant = payload.get("return_main_pos", {})
	if rmp is Dictionary:
		return_main_pos = Vector2i(int((rmp as Dictionary).get("x", -1)), int((rmp as Dictionary).get("y", -1)))
	else:
		return_main_pos = Vector2i(-1, -1)
	return_main_scene_id = String(payload.get("return_main_scene_id", ""))
	return_main_label = String(payload.get("return_main_label", ""))
	pending_opening_event = 0
	pending_new_game = false
	pending_enter_trigger = false

	if reload_scene:
		change_scene("res://scenes/explore.tscn")
	return true
