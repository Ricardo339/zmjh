## M4 畅想主角开局：ClonePerson(0, pid, 1, ClearData.sp) + CC.ROLEVAULE + NewGame 专属分支。
## 对照 dream_v2_zh.lua:2110-3200（畅想选择/克隆/分阶/专属选择）与 38995-39146 ClonePerson、
## 61967-62057 ROLEVAULE。只读 roles.json，不写回任何只读数据。
extends RefCounted

const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const MARTIAL := ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器"]

## CC.ROLEVAULE（src: dream_v2_zh.lua:61967-62057），值为 [拳,指,剑,刀,特,起始清空武功格]；
## -1 表示 Lua nil；重复键取首次（Lua 命中后即 break）。
const ROLE_OVERRIDES := {
	1: [50, -1, -1, 60, -1, -1],
	5: [80, 50, 80, 50, 50, -1],
	6: [60, -1, 70, -1, -1, -1],
	9: [50, 40, 50, 20, 30, 1],
	10: [60, 50, 50, 40, 40, -1],
	11: [60, 70, 50, 30, 30, -1],
	14: [60, 50, 20, 20, 20, -1],
	15: [20, 20, 40, 20, 70, -1],
	66: [40, 20, 20, 20, 50, -1],
	19: [-1, -1, 70, -1, -1, -1],
	22: [60, 50, 70, -1, -1, -1],
	25: [30, 30, 30, 30, 60, -1],
	26: [70, 50, 60, 30, 30, -1],
	27: [70, 40, 40, 40, 80, -1],
	28: [-1, 60, -1, -1, -1, -1],
	29: [20, 30, 20, 56, 20, -1],
	32: [20, 20, 20, 20, 60, -1],
	33: [20, 50, 20, 20, 60, -1],
	34: [20, 20, 40, 20, 70, -1],
	35: [30, 20, 52, 20, 20, -1],
	38: [40, 40, 20, 55, 20, -1],
	39: [50, 50, 60, 60, 50, -1],
	40: [50, 50, 60, 60, 50, -1],
	43: [20, 20, 70, -1, -1, -1],
	45: [50, -1, -1, -1, -1, -1],
	48: [60, -1, -1, -1, -1, -1],
	50: [80, 50, 20, 30, 50, -1],
	51: [30, 50, 54, 30, 30, -1],
	53: [20, -1, -1, -1, -1, 1],
	54: [60, 40, 60, 30, 30, 2],
	56: [50, 50, 50, 30, 60, -1],
	57: [60, 70, 60, 30, 60, -1],
	58: [60, 50, 60, 20, 40, -1],
	59: [50, 50, 60, 20, 50, -1],
	60: [70, 50, 50, 50, 70, -1],
	61: [50, 50, 20, 20, 40, -1],
	63: [52, 40, 56, 30, 20, -1],
	65: [70, 80, 50, 50, 50, -1],
	67: [70, 60, 20, 20, 20, -1],
	69: [-1, -1, 50, 50, -1, -1],
	74: [20, 20, 46, 20, 20, -1],
	75: [102, 100, 100, 100, 100, -1],
	76: [30, 30, 30, 30, 30, -1],
	78: [50, 62, 10, 10, 50, -1],
	79: [20, 20, 50, 20, 20, -1],
	80: [-1, -1, 60, -1, -1, -1],
	81: [-1, 55, -1, -1, -1, -1],
	85: [60, -1, -1, -1, -1, -1],
	99: [-1, 60, -1, -1, -1, -1],
	98: [60, 70, -1, -1, -1, -1],
	100: [-1, -1, -1, -1, 60, -1],
	112: [70, 70, 50, 50, 70, 1],
	116: [70, 60, 60, 60, 70, -1],
	123: [-1, -1, 60, -1, -1, -1],
	124: [-1, -1, 60, -1, -1, -1],
	125: [-1, -1, 60, -1, -1, -1],
	126: [-1, -1, 60, -1, -1, -1],
	127: [-1, -1, 60, -1, -1, -1],
	128: [-1, -1, 60, -1, -1, -1],
	138: [-1, 70, -1, -1, -1, -1],
	140: [50, 50, 85, 50, 50, -1],
	142: [20, 20, 70, 20, 20, -1],
	151: [70, -1, -1, -1, -1, -1],
	152: [-1, 40, 70, -1, -1, -1],
	153: [70, -1, -1, -1, -1, -1],
	161: [60, 30, 30, 30, 40, -1],
	182: [30, 30, 30, 30, 30, 1],
	185: [-1, -1, -1, -1, -1, 2],
	189: [60, 30, 50, 50, 50, -1],
	556: [-1, -1, -1, -1, 80, -1],
	565: [-1, -1, 44, 45, -1, -1],
	588: [20, 20, 20, 20, 20, -1],
	590: [40, 40, 20, 20, 50, -1],
	592: [80, 50, 20, 20, 60, -1],
	595: [-1, -1, 70, -1, -1, -1],
	596: [60, 50, 90, 40, 40, -1],
	597: [60, 50, 70, 20, 20, 2],
	600: [70, 50, -1, -1, -1, -1],
	607: [50, 50, 70, 30, 70, 1],
	616: [50, 20, 60, 60, 60, -1],
	624: [70, 60, 100, 60, 70, -1],
	625: [-1, -1, 60, -1, -1, -1],
	629: [-1, -1, 56, -1, -1, -1],
	638: [50, 60, 20, 30, 30, -1],
	646: [40, 50, 40, 30, 30, 1],
	682: [30, 20, 50, 30, 20, -1],
	683: [30, 45, 40, 30, 20, -1],
}

const ROLE_ALIAS := {592: "玄冥二老", 143: "桃谷六仙", 585: "三渡", 155: "黑白无常"}
const COPY_COMMON_INT := ["代号", "头像代号", "生命增长", "无用", "性别", "天赋内功", "天赋轻功", "畅想分阶", "特色指令"]

static func cint(cfg: Dictionary, key: String, fallback: int) -> int:
	var v: Variant = cfg.get(key, fallback)
	if v == null:
		return fallback
	if v is int or v is float:
		return int(v)
	var s := str(v)
	return int(s) if s.is_valid_int() else fallback

static func role_to_jy(row: Dictionary) -> Dictionary:
	var jy_v: Variant = row.get("jy", {})
	var out: Dictionary = (jy_v as Dictionary).duplicate(true) if jy_v is Dictionary else {}
	# jy 缺字段时从 roles 的数组映射补齐（与 ContentDB._person_from_row 同口径）
	var attrs_v: Variant = row.get("attrs", {})
	if attrs_v is Dictionary:
		var a: Dictionary = attrs_v
		var g: Variant = a.get("攻防轻", [])
		if g is Array and (g as Array).size() >= 3:
			if not out.has("攻击力"):
				out["攻击力"] = int((g as Array)[0])
			if not out.has("防御力"):
				out["防御力"] = int((g as Array)[1])
			if not out.has("轻功"):
				out["轻功"] = int((g as Array)[2])
	return out

## ClonePerson flag=1（src: dream_v2_zh.lua:38995-39097）：公共字段 + 一级模板数值。
## base_jy 是目标 Person[0] 进入 ClonePerson 前的值（未列出的字段保持目标原值）。
static func clone_jy(base_jy: Dictionary, src_jy: Dictionary, add: int) -> Dictionary:
	var jy: Dictionary = base_jy.duplicate(true)
	for k in COPY_COMMON_INT:
		jy[k] = int(src_jy.get(k, 0))
	for k in ["姓名", "外号"]:
		jy[k] = str(src_jy.get(k, ""))
	for i in range(1, 6):
		for k in ["出招动画帧数", "出招动画延迟", "武功音效延迟"]:
			var kk := "%s%d" % [k, i]
			jy[kk] = int(src_jy.get(kk, 0))
	for i in range(1, 13):
		jy["武功%d" % i] = int(src_jy.get("武功%d" % i, 0))
		jy["武功等级%d" % i] = int(src_jy.get("武功等级%d" % i, 0))
	for i in range(1, 5):
		jy["携带物品%d" % i] = int(src_jy.get("携带物品%d" % i, -1))
		jy["携带物品数量%d" % i] = int(src_jy.get("携带物品数量%d" % i, 0))
		jy["天赋外功%d" % i] = int(src_jy.get("天赋外功%d" % i, 0))
	jy["等级"] = 1
	jy["生命最大值"] = 50
	jy["内力最大值"] = 100
	jy["生命"] = 50
	jy["内力"] = 100
	for k in ["攻击力", "防御力", "轻功"]:
		var base_v := clampf(float(src_jy.get(k, 30)) / 4.0, 25.0, 100.0) + float(add)
		jy[k] = int(base_v)
	for k in ["医疗能力", "用毒能力", "解毒能力", "暗器技巧"]:
		jy[k] = maxi(int(src_jy.get(k, 0)), 30)
	for k in ["抗毒能力", "拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器",
			"武学常识", "攻击带毒", "左右互搏", "斗转逆转"]:
		jy[k] = int(src_jy.get(k, 0))
	for k in ["武器", "副手", "防具", "辅助装备"]:
		jy[k] = int(src_jy.get(k, -1))
	var sum_v := 0
	for k in MARTIAL:
		var v := int(jy.get(k, 0))
		if v > 50:
			v = 50 + int((v - 50) / 5)
		jy[k] = v
		sum_v += v
	var floor_v := 10 if sum_v >= 120 else 20
	for k in MARTIAL:
		var v2 := int(jy.get(k, 0))
		jy[k] = clampi(maxi(v2, floor_v), floor_v, 100)
	return jy

static func apply_role_overrides(jy: Dictionary, pid: int) -> void:
	if not ROLE_OVERRIDES.has(pid):
		return
	var row: Array = ROLE_OVERRIDES[pid]
	for i in range(5):
		var v := int(row[i])
		if v >= 0:
			jy[MARTIAL[i]] = v
	var clear_from := int(row[5])
	if clear_from >= 1:
		for j in range(clear_from, 13):
			jy["武功%d" % j] = 0
			jy["武功等级%d" % j] = 0

static func _set_skill(jy: Dictionary, slot: int, id: int, lv: int = -1) -> void:
	jy["武功%d" % slot] = id
	if lv >= 0:
		jy["武功等级%d" % slot] = lv

static func _clear_skill(jy: Dictionary, slot: int) -> void:
	jy["武功%d" % slot] = 0
	jy["武功等级%d" % slot] = 0

## 畅想专属开局分支（src: dream_v2_zh.lua:2531-2942 / 2956-3197）。
static func apply_specials(jy: Dictionary, pid: int, cfg: Dictionary, hero_name: String) -> Dictionary:
	var extra: Dictionary = {"party": {}, "extra_persons": {}, "world_patches": [],
		"special_commands": {}, "mode_override": -1}
	var c1 := clampi(cint(cfg, "xx_choice", 1), 1, 5)
	var c2 := clampi(cint(cfg, "xx_choice2", 1), 1, 5)
	# 兵器值补偿（Lua 2531-2553）
	if pid != 76 and pid != FangyuanSystemScript.PID:
		var mx := 0
		var total := 0
		for k in MARTIAL:
			mx = maxi(mx, int(jy.get(k, 0)))
			total += int(jy.get(k, 0))
		if mx < 31 and total < 150:
			var comp := clampi(cint(cfg, "weapon_comp", 1), 1, 5)
			var mk: String = MARTIAL[comp - 1]
			jy[mk] = int(jy.get(mk, 0)) + 10
	jy["畅想分阶"] = cint(cfg, "clone_tier", int(jy.get("畅想分阶", 1)))
	if pid == 77:
		jy["特色指令"] = 0
	elif pid == 19:
		jy["品德"] = 65
	elif pid == 6:
		_set_skill(jy, 1, 170 if c1 == 1 else 41, 990)
		jy["武学常识"] = 10
		_set_skill(jy, 2, 162, 900)
		_clear_skill(jy, 3)
	elif pid == 624:
		jy["武学常识"] = 10
	elif pid == 5:
		jy["武学常识"] = 100
		for s in range(1, 5):
			_clear_skill(jy, s)
		jy["天赋内功"] = 99
	elif pid == 44:
		jy["特殊兵器"] = 70
		jy["武功等级1"] = 990
	elif pid == 105:
		jy["天赋外功2"] = [72, 84, 81][clampi(c1, 1, 3) - 1]
	elif pid == 49:
		_clear_skill(jy, 1)
	elif pid == 680:
		_clear_skill(jy, 1)
		_clear_skill(jy, 2)
		extra["world_patches"].append({"scene": 102, "slot": 13, "fields": {0: 1, 1: 0, 2: 1017, 3: 0, 4: 0}})
	elif pid == 116:
		_clear_skill(jy, 3)
	elif pid == 114:
		_clear_skill(jy, 2)
	elif pid == 672:
		jy["武功等级3"] = 0
	elif pid == 604:
		_set_skill(jy, 1, 134, 990)
		_set_skill(jy, 2, 133, 900)
		_clear_skill(jy, 3)
		jy["攻击力"] = 50
		jy["防御力"] = 50
		jy["拳掌功夫"] = 60
		jy["指法技巧"] = 50
	elif pid == 82:
		_set_skill(jy, 2, 161, 100)
		jy["拳掌功夫"] = 60
		jy["天赋轻功"] = 143
	elif pid == 71:
		_clear_skill(jy, 2)
	elif pid == 129:
		jy["拳掌功夫"] = 70
		jy["指法技巧"] = 70
		jy["御剑能力"] = 70
		jy["耍刀技巧"] = 50
		jy["特殊兵器"] = 50
		var picks := [39, 17, 158]
		var first: int = int(picks[clampi(c1, 1, 3) - 1])
		_set_skill(jy, 1, first, 990)
		jy["天赋外功1"] = first
		var rest: Array = []
		for x in picks:
			if int(x) != first:
				rest.append(int(x))
		var second: int = rest[clampi(c2, 1, 2) - 1]
		_set_skill(jy, 2, second, 990)
		jy["天赋外功2"] = second
		if first == 158 or second == 158:
			jy["拳掌功夫"] = 80
		if first == 17 or second == 17:
			jy["指法技巧"] = 80
		if first == 39 or second == 39:
			jy["御剑能力"] = 80
	elif pid == 607:
		if c1 == 2:
			_set_skill(jy, 1, 79, 990)
			_set_skill(jy, 2, 132, 990)
			_set_skill(jy, 3, 141, 990)
			jy["特殊兵器"] = 100
		else:
			_set_skill(jy, 1, 42, 990)
			_set_skill(jy, 2, 132, 990)
			_set_skill(jy, 3, 141, 990)
			jy["御剑能力"] = 100
	elif pid == 33:
		if c1 == 2:
			_set_skill(jy, 1, 121, 990)
			jy["特殊兵器"] = 50
			jy["指法技巧"] = 60
		else:
			_set_skill(jy, 1, 72, 990)
			jy["特殊兵器"] = 60
			jy["指法技巧"] = 50
	elif pid == 57:
		_set_skill(jy, 1, 18 if c1 == 1 else 12, 990)
	elif pid == 679:
		var all3 := [11, 164, 165]
		var first3: int = int(all3[clampi(c1, 1, 3) - 1])
		_set_skill(jy, 2, first3, 990)
		jy["天赋外功1"] = first3
		var rest3: Array = []
		for x in all3:
			if int(x) != first3:
				rest3.append(int(x))
		var second3: int = int(rest3[clampi(c2, 1, 2) - 1])
		var third3: int = int(rest3[1]) if second3 == int(rest3[0]) else int(rest3[0])
		_set_skill(jy, 3, second3, 990)
		jy["天赋外功2"] = second3
		jy["天赋外功3"] = third3
		for sid in [first3, second3]:
			if sid == 165:
				jy["拳掌功夫"] = 80
			elif sid == 11:
				jy["指法技巧"] = 80
			elif sid == 164:
				jy["特殊兵器"] = 80
	elif pid == 186:
		_clear_skill(jy, 1)
		jy["天赋外功1"] = 0
	elif pid == 597:
		if bool(cfg.get("xx_rename", false)):
			jy["姓名"] = hero_name
	elif pid == 117:
		if bool(cfg.get("xx_confirm1", true)):
			jy["姓名"] = "巫行云"
			_clear_skill(jy, 2)
		else:
			_set_skill(jy, 2, 85, 0)
	elif pid == 140:
		if c1 == 2:
			_set_skill(jy, 2, 90, 990)
			jy["天赋内功"] = 90
		else:
			_set_skill(jy, 2, 89, 990)
			jy["天赋内功"] = 89
	elif pid == 185:
		if c1 == 2:
			_set_skill(jy, 1, 13, -1)
			jy["拳掌功夫"] = 70
			jy["御剑能力"] = 60
		else:
			_set_skill(jy, 1, 154, -1)
	elif pid == 18:
		jy["天赋内功"] = 90 if c1 == 2 else 160
	elif pid == 175:
		if c1 == 2:
			_set_skill(jy, 1, 151, -1)
			jy["耍刀技巧"] = 70
			jy["特殊兵器"] = 50
		else:
			_set_skill(jy, 1, 93, -1)
	elif pid == 645:
		jy["轻功"] = 0
	elif pid == 75:
		jy["武功等级1"] = 990
	elif pid == 585:
		for s in [2, 3, 4]:
			_clear_skill(jy, s)
	elif pid == 556:
		jy["专用1"] = 100
		jy["专用2"] = 399
	elif pid == FangyuanSystemScript.PID:
		# 古月方源：破界坠落，满身蛊虫尽失，一转青铜空窍真元（无内属冲突、禁武侠秘籍）
		jy["姓名"] = "古月方源"
		jy["外号"] = "天外之魔"
		jy["生命"] = 60
		jy["生命最大值"] = 60
		jy["内力"] = 120
		jy["内力最大值"] = 120
		jy["攻击力"] = 36
		jy["防御力"] = 34
		jy["轻功"] = 36
		jy["品德"] = 35
		jy["内力性质"] = 2
		jy["指法技巧"] = 65
		jy["特色指令"] = 1
		jy["畅想分阶"] = 1
		for s_fy in range(1, 13):
			_clear_skill(jy, s_fy)
	if pid == 26:
		jy["内力性质"] = 3
	if pid == 683:
		jy["特色指令"] = 1
	if pid == 53:
		extra["special_commands"]["681"] = {"特色指令": 1}
	if pid == 588:
		extra["special_commands"]["683"] = {"特色指令": 1}
	if pid == 121:
		# GAME_START1 3515–3518、3602–3605，保留是否单通。
		extra["mode_override"] = 2 + (cint(cfg, "mode_no", 0) & 1)
	elif pid == 143:
		extra["mode_override"] = 1 if cint(cfg, "mode_no", 0) < 2 else 3
	extra["tier"] = int(jy.get("畅想分阶", 1))
	# GAME_START1 的 cook=3 分支（L3177-3183）：场景 60 槽 30 写入客栈事件 1008。
	extra["world_patches"].append({"scene": 60, "slot": 30,
		"fields": {0: 1, 1: 0, 2: 1008, 3: 0, 4: 0, 5: 7024, 6: 7024, 7: 7024}})
	# 伙伴 / 绑定角色（Lua 2959-3107 在 ClonePerson 之后执行，基于主角最终技能）
	var clears := clampi(cint(cfg, "clone_clears", 0), 0, 2)
	var comp_mp := clampi(cint(cfg, "xx_comp_mp", 1), 1, 3) - 1
	var comp_iq := clampi(cint(cfg, "xx_comp_iq", 50), 1, 100)
	if pid == 592 or pid == 155:
		var src_id := 593 if pid == 592 else 156
		var src_row: Dictionary = {}
		var db := _content_db()
		if db != null and db.has_method("get_role"):
			var rv: Variant = db.call("get_role", str(src_id))
			if rv is Dictionary:
				src_row = rv
		var src_jy := role_to_jy(src_row)
		var comp_jy := clone_jy(src_jy, src_jy, clears)
		for k in ["生命", "生命最大值", "内力", "内力最大值", "拳掌功夫", "指法技巧",
				"御剑能力", "耍刀技巧", "特殊兵器", "武学常识", "医疗能力", "用毒能力",
				"解毒能力", "暗器技巧", "攻击带毒"]:
			comp_jy[k] = int(jy.get(k, 0))
		comp_jy["内力性质"] = comp_mp
		comp_jy["资质"] = comp_iq
		extra["extra_persons"]["615"] = comp_jy
		extra["party"]["2"] = 615
	elif pid == 143:
		for cid in range(144, 149):
			var p: Dictionary = {
				"等级": int(jy.get("等级", 1)),
				"生命": 50, "生命最大值": 50, "内力": 100, "内力最大值": 100, "体力": 100,
				"攻击力": int(jy.get("攻击力", 30)), "防御力": int(jy.get("防御力", 30)),
				"轻功": int(jy.get("轻功", 30)),
			}
			for k in ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器", "武学常识",
					"医疗能力", "用毒能力", "解毒能力", "暗器技巧", "攻击带毒"]:
				p[k] = int(jy.get(k, 0))
			p["内力性质"] = comp_mp
			p["资质"] = comp_iq
			extra["extra_persons"][str(cid)] = p
			extra["party"][str(cid - 142)] = cid
	elif pid == 585:
		for cid in [586, 587]:
			var p2: Dictionary = {
				"等级": int(jy.get("等级", 1)),
				"生命": 50, "生命最大值": 50, "内力": 100, "内力最大值": 100, "体力": 100,
				"攻击力": int(jy.get("攻击力", 30)), "防御力": int(jy.get("防御力", 30)),
				"轻功": int(jy.get("轻功", 30)),
			}
			for s in range(2, 5):
				p2["武功%d" % s] = int(jy.get("武功%d" % s, 0))
				p2["武功等级%d" % s] = int(jy.get("武功等级%d" % s, 0))
			for k in ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器", "武学常识",
					"医疗能力", "用毒能力", "解毒能力", "暗器技巧", "攻击带毒"]:
				p2[k] = int(jy.get(k, 0))
			p2["内力性质"] = comp_mp
			p2["资质"] = comp_iq
			extra["extra_persons"][str(cid)] = p2
			extra["party"][str(cid - 584)] = cid
	return extra

static func _content_db() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var root: Window = (loop as SceneTree).root
		if root != null:
			return root.get_node_or_null("ContentDB")
	return null

## 由 jy 生成 ContentDB.patch_hero 所需的行。
static func hero_row_from_jy(jy: Dictionary, src_row: Dictionary) -> Dictionary:
	var nm := str(jy.get("姓名", ""))
	var sex := int(jy.get("性别", 0))
	var sex_label := "女" if sex == 1 else ("太监" if sex == 2 else ("动物" if sex == 3 else "男"))
	var attrs_v: Variant = src_row.get("attrs", {})
	var attrs: Dictionary = (attrs_v as Dictionary).duplicate(true) if attrs_v is Dictionary else {}
	attrs["生命"] = int(jy.get("生命", 50))
	attrs["生命最大值"] = int(jy.get("生命最大值", 50))
	attrs["内力"] = int(jy.get("内力", 100))
	attrs["内力最大值"] = int(jy.get("内力最大值", 100))
	attrs["体力"] = int(jy.get("体力", 100))
	attrs["资质"] = int(jy.get("资质", 50))
	attrs["内力性质"] = int(jy.get("内力性质", 0))
	attrs["经验"] = int(jy.get("经验", 0))
	attrs["生命增长"] = int(jy.get("生命增长", 6))
	attrs["血量翻倍"] = 1
	attrs["攻防轻"] = [int(jy.get("攻击力", 30)), int(jy.get("防御力", 30)), int(jy.get("轻功", 30))]
	var skills: Array = []
	for i in range(1, 13):
		var sid := int(jy.get("武功%d" % i, 0))
		if sid > 0:
			skills.append({"id": str(sid), "level": int(jy.get("武功等级%d" % i, 0))})
	return {
		"name": nm,
		"sex": sex,
		"sex_label": sex_label,
		"head_id": str(int(jy.get("头像代号", 0))),
		"level": int(jy.get("等级", 1)),
		"attrs": attrs,
		"skills": skills,
		"jy": jy.duplicate(true),
		"clone_role_id": "",
	}

## 应用 ClonePerson + ROLEVAULE + 专属分支，返回 {patch, jy, extra, sex_label}。
static func build_hero(cfg: Dictionary, base_hero: Dictionary, base_jy: Dictionary) -> Dictionary:
	var pid := clampi(cint(cfg, "clone_pid", 1), 1, 999)
	var db := _content_db()
	var src_row: Dictionary = {}
	if db != null and db.has_method("get_role"):
		var rv: Variant = db.call("get_role", str(pid))
		if rv is Dictionary:
			src_row = rv
	if src_row.is_empty() or str(src_row.get("name", "")) == "占位":
		pid = 1
		if db != null and db.has_method("get_role"):
			var rv2: Variant = db.call("get_role", "1")
			if rv2 is Dictionary:
				src_row = rv2
	var src_jy := role_to_jy(src_row)
	var clears := clampi(cint(cfg, "clear_count", 0), 0, 2)
	var iq := clampi(cint(cfg, "iq", 50), 1, 100)
	var mp_type := clampi(cint(cfg, "mp_type_no", 0), 0, 2)
	var working_base: Dictionary = base_jy.duplicate(true)
	working_base["资质"] = iq
	working_base["内力性质"] = mp_type
	# 新档基础值（NewGame 在 ClonePerson 之前写入 0 号）
	working_base["等级"] = 1
	working_base["经验"] = 0
	working_base["体力"] = int(working_base.get("体力", 100))
	working_base["品德"] = int(working_base.get("品德", 50))
	var jy := clone_jy(working_base, src_jy, clears)
	# ClonePerson 不复制 资质 / 内力性质：使用玩家在创建面板的选择
	jy["资质"] = iq
	jy["内力性质"] = mp_type
	apply_role_overrides(jy, pid)
	var hero_name := str(cfg.get("name", "陆离")).strip_edges()
	if hero_name.is_empty():
		hero_name = "陆离"
	var extra := apply_specials(jy, pid, cfg, hero_name)
	var row := hero_row_from_jy(jy, src_row)
	row["clone_role_id"] = str(pid)
	var sex_label := str(row.get("sex_label", "男"))
	return {"patch": row, "jy": jy, "extra": extra, "pid": pid, "sex_label": sex_label,
		"sex": int(row.get("sex", 0)), "name": str(row.get("name", ""))}

## 把开局派生数据落到 EventContext：Base[畅想]/层数/模式、绑定伙伴、特色指令、事件槽与全人物分阶。
static func apply_to_context(ctx: Variant, der: Dictionary) -> void:
	if ctx == null:
		return
	var xx_v: Variant = der.get("xx_extra", {})
	var ex: Dictionary = xx_v if xx_v is Dictionary else {}
	var pid := int(der.get("clone_pid", 1))
	var tier := maxi(1, int(ex.get("tier", 1)))
	ctx.base["畅想"] = pid
	ctx.base["层数"] = tier
	ctx.base["标准"] = 0
	var mo := int(ex.get("mode_override", -1))
	if mo < 0:
		mo = int(der.get("mode_no", -1))
	if mo >= 0:
		ctx.base["模式"] = mo
	var epv: Variant = ex.get("extra_persons", {})
	if epv is Dictionary:
		for k in (epv as Dictionary).keys():
			var ppid := int(str(k))
			var pv: Variant = (epv as Dictionary)[k]
			if pv is Dictionary:
				var pd: Dictionary = ctx.person(ppid)
				for ak in (pv as Dictionary).keys():
					pd[String(ak)] = (pv as Dictionary)[ak]
	var pty: Variant = ex.get("party", {})
	if pty is Dictionary:
		for sk in (pty as Dictionary).keys():
			ctx.set_party_at(int(str(sk)), int((pty as Dictionary)[sk]))
	var scv: Variant = ex.get("special_commands", {})
	if scv is Dictionary:
		for sk2 in (scv as Dictionary).keys():
			var spid := int(str(sk2))
			var sd: Dictionary = ctx.person(spid)
			var fv: Variant = (scv as Dictionary)[sk2]
			if fv is Dictionary:
				for ak2 in (fv as Dictionary).keys():
					sd[String(ak2)] = int((fv as Dictionary)[ak2])
	var wpv: Variant = ex.get("world_patches", [])
	if wpv is Array:
		for item in (wpv as Array):
			if not (item is Dictionary):
				continue
			var it: Dictionary = item
			var scid := int(it.get("scene", -1))
			var sl := int(it.get("slot", -1))
			var fv2: Variant = it.get("fields", {})
			if scid >= 0 and sl >= 0 and fv2 is Dictionary:
				for fk in (fv2 as Dictionary).keys():
					ctx.set_d(scid, sl, int(str(fk)), int((fv2 as Dictionary)[fk]))
	for kp in ctx.persons.keys():
		var pv3: Variant = ctx.persons[kp]
		if pv3 is Dictionary:
			(pv3 as Dictionary)["畅想分阶"] = tier
	if ctx.persons.has(0):
		(ctx.persons[0] as Dictionary)["畅想分阶"] = tier
	if pid == FangyuanSystemScript.PID:
		FangyuanSystemScript.init_new_run(ctx)
		FangyuanSystemScript.sync_fangyuan_state(ctx)

## 面板实时预览用：返回一级模板数值 + 初始化角色名/头像。
static func preview_stats(cfg: Dictionary) -> Dictionary:
	var pid := clampi(cint(cfg, "clone_pid", 1), 1, 999)
	var db := _content_db()
	var src_row: Dictionary = {}
	if db != null and db.has_method("get_role"):
		var rv: Variant = db.call("get_role", str(pid))
		if rv is Dictionary:
			src_row = rv
	if src_row.is_empty() or str(src_row.get("name", "")) == "占位":
		pid = 1
		if db != null and db.has_method("get_role"):
			var rv2: Variant = db.call("get_role", "1")
			if rv2 is Dictionary:
				src_row = rv2
	var src_jy := role_to_jy(src_row)
	var clears := clampi(cint(cfg, "clear_count", 0), 0, 2)
	var iq := clampi(cint(cfg, "iq", 50), 1, 100)
	var mp_type := clampi(cint(cfg, "mp_type_no", 0), 0, 2)
	var base_jy: Dictionary = {"资质": iq, "内力性质": mp_type, "品德": 50, "体力": 100}
	var jy := clone_jy(base_jy, src_jy, clears)
	jy["资质"] = iq
	jy["内力性质"] = mp_type
	apply_role_overrides(jy, pid)
	var ex := apply_specials(jy, pid, cfg, str(cfg.get("name", "陆离")))
	var nm := str(jy.get("姓名", ""))
	var mvals: Array = []
	for mk in MARTIAL:
		mvals.append(int(jy.get(mk, 0)))
	return {
		"name": nm, "head_id": int(jy.get("头像代号", 0)),
		"mode_override": int(ex.get("mode_override", -1)),
		"sex": int(jy.get("性别", 0)), "pid": pid, "tier": cint(cfg, "clone_tier", 1),
		"hp_max": int(jy.get("生命最大值", 50)), "mp_max": int(jy.get("内力最大值", 100)),
		"hp": int(jy.get("生命", 50)), "mp": int(jy.get("内力", 100)),
		"stamina": int(jy.get("体力", 100)), "atk": int(jy.get("攻击力", 30)),
		"def": int(jy.get("防御力", 30)), "agi": int(jy.get("轻功", 30)),
		"iq": int(jy.get("资质", iq)), "mp_type": int(jy.get("内力性质", mp_type)),
		"martial": mvals,
	}
