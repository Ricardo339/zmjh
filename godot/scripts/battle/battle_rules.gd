## 战斗数值规则：从原版主逻辑（只读参考 dream_v2.lua）静态抄录的公式与常数。
## 合规：本文件是逻辑翻译，不含原版 Lua 原文；每条规则在注释标来源行号。
## 未静态确定的项保留 TODO_USER 并写明缺什么，不填占位数字。
extends RefCounted

const TalentDefense := preload("res://scripts/battle/battle_talent_defense.gd")
const TalentAttack := preload("res://scripts/battle/battle_talent_attack.gd")

const TalentRates = preload("res://scripts/battle/battle_talent_rates.gd")
const TalentStatus = preload("res://scripts/battle/battle_talent_status.gd")
const CheatSystemScript := preload("res://scripts/data/cheat_system.gd")

## 连续零伤害计数上限：超过后进入"不再闪避"判定（src: dream_v2.lua:105418）
const MAX_MISS := 4

## 武功等级口径：990 以上视作 11 级（src: dream_v2.lua:46146 / 96879）
const LEVEL_CAP := 11

## 距离衰减分界：曼哈顿距离 ≥10 走固定 2/3（src: dream_v2.lua:98368）
const DIST_FAR := 10

## 难度的第二种取值（原版 JY.Base[难度]==1 之外的档位，t 取 2）（src: 98146 / 98163）
const DIFF_EASY := 1

## 升级自由属性点与属性上限（src: dream_v2_zh.lua:121451-121471）
const MAX_ALLOC_STAT := 520
const FREE_POINTS_PER_LEVEL := 4

## 暴怒态（WAR.LQZ == 100）常量（src: dream_v2_zh.lua:102232-102237, 147992-147998）
const RAGE_MAX := 100
const RAGE_SPEED_MULT := 3.0
const RAGE_SPEED_MULT_SHENXING := 3.5

# ---------------- 等级与威力 ----------------

## 武功级数 = 990<=kungfulv ? 11 : 截断(kungfulv/100)+1
## src: dream_v2.lua:46147  wugonglv_2 = 990 <= kungfulv and 11 or math.modf(kungfulv/100)+1
static func skill_level_of(kungfulv: int) -> int:
	if kungfulv >= 990:
		return LEVEL_CAP
	if kungfulv < 0:
		kungfulv = 0
	return (kungfulv / 100) + 1

## 内力不足时自动降级出招：需要 内力 >= 截断((级数+1)/2) * 每级消耗，逐级下探到 1 级为止。
## src: dream_v2.lua:96912-96921（_v0 = math.modf((level_2+1)/2)；_v1 = TrueHN；不足则 level_2 -= 1 重试）
static func affordable_level(kungfulv: int, mp: int, mp_cost: int) -> int:
	var lv := skill_level_of(kungfulv)
	if mp_cost <= 0:
		return lv
	while lv > 1:
		var need: int = ((lv + 1) / 2) * mp_cost
		if mp >= need:
			return lv
		lv -= 1
	return maxi(1, lv)

## 直接按 1..11 级数做内力不足降级（避免把 1..11 级二次除以 100 压成 1 级）
static func affordable_level_from_lv(lv_1_to_11: int, mp: int, mp_cost: int) -> int:
	var lv: int = clampi(lv_1_to_11, 1, LEVEL_CAP)
	if mp_cost <= 0:
		return lv
	while lv > 1:
		var need: int = ((lv + 1) / 2) * mp_cost
		if mp >= need:
			return lv
		lv -= 1
	return maxi(1, lv)

## TrueHN（51263–51273）：降级判定也用专属武功的基础耗内。
static func mp_cost_of(skill: Dictionary, pid: int = -1, base: Dictionary = {}) -> int:
	var cost := int(skill.get("mp_cost", skill_jy_int(skill, "消耗内力点数")))
	var sid := int(skill.get("id", 0))
	if sid == 181 and pid >= 0:
		cost = int(CustomRange.resolve(pid, base).get("mp_cost", cost))
	if sid >= 182 and sid <= 195 and int(base.get("畅想", -1)) == 684:
		const FY := preload("res://scripts/data/fangyuan_system.gd")
		cost = int(round(float(cost) * FY.skill_mp_cost_mul(sid, base)))
	return maxi(0, cost)

## 人物面板（12463–12475）按极境列出基础耗内，不带临场折扣。
static func listed_skill_mp(skill: Dictionary, pid: int, base: Dictionary = {}) -> int:
	var unit_cost := mp_cost_of(skill, pid, base)
	if int(skill.get("id", 0)) == 65 and match_id(pid, 400, base):
		unit_cost *= 2
	return 7 * unit_cost

# IsWofang 35927–35933。246 互斗时无论临时阵营，双方均不享受我方待遇。
# 原版 inteam 另查队伍成员，混战中不能改掉 is_party。
static func is_wofang(u: Dictionary, side: Variant = null) -> bool:
	if int(u.get("melee_mode", 0)) == 1:
		return false
	return bool(side) if side != null else u.get("team", "") == "ally"

## War_Fight_Sub 136536–136692：每段末扣一次。等级取本次出招等级，
## War_WugongHurtLife 为低内力计算的临时等级不回写。折扣依次截断。
static func segment_mp_cost(u: Dictionary, skill: Dictionary, level: int, base: Dictionary = {}) -> int:
	var pid := _unit_pid(u)
	var sid := int(skill.get("id", 0))
	var cost := mp_cost_of(skill, pid, base)
	if cost == 0:
		return 0
	var lv := clampi(level, 1, LEVEL_CAP)
	if not is_wofang(u, u.get("team", "ally") == "ally") or not bool(u.get("is_party", is_in_team(pid, base))):
		return int(float(lv + 1) / 6.0 * cost)
	if sid == 65 and match_id(pid, 400, base):
		cost *= 2
	cost *= (lv + 3) / 2
	if sid > 0 and given_wg(u, sid):
		cost /= 2
	if (sid == 49 and match_id(pid, 53, base)) or (sid == 26 and match_id(pid, 50, base)) \
			or (sid in [23, 49] and match_bz(pid, -1, base)):
		cost /= 2
	if u.has("asgj"):
		cost = int(cost * 0.1 * (10 - int(u.asgj)))
	if passive_curr_ng(u, 107, base) and (passive_true_nl(u, 0, base) or int(_raw_props(u).get("天赋内功", 0)) == 107):
		cost = int(cost * 0.6)
	if passive_curr_ng(u, 99, base) or passive_curr_ng(u, 177, base):
		cost = int(cost * 0.4)
	elif passive_person_kf(u, 99) or passive_person_kf(u, 177):
		cost = int(cost * 0.7)
	if sid == 173 and int(u.get("rysz", -1)) in [0, 2]:
		cost /= 2
	return maxi(0, cost)

## 威力：读武功表「攻击力N」，级数 >10 取「攻击力10」；表缺退回 power
## src: dream_v2.lua:46150-46156（10 < wugonglv_2 时取 攻击力10）
static func skill_power_of(skill: Dictionary, level: int) -> int:
	var table: Array = skill.get("power_by_level", [])
	if not table.is_empty():
		var idx := clampi(level - 1, 0, table.size() - 1)
		return int(table[idx])
	return int(skill.get("power", 0))

## 人物实际武功威力（46141–47389），供战斗、面板和护体共同调用。
static func resolved_skill_power(u: Dictionary, skill: Dictionary, level: int, base: Dictionary = {}, opts: Dictionary = {}) -> int:
	const PowerRules = preload("res://scripts/battle/skill_power_rules.gd")
	return PowerRules.resolve(load("res://scripts/battle/battle_rules.gd"), u, skill, level, base, opts)

## 读取武功表原始 jy 字段（缺键返回 fallback）
static func skill_jy_int(skill: Dictionary, key: String, fallback: int = 0) -> int:
	var jy_v: Variant = skill.get("jy", null)
	if not (jy_v is Dictionary):
		return fallback
	var jy: Dictionary = jy_v as Dictionary
	if not jy.has(key):
		return fallback
	var v: Variant = jy[key]
	if v is int or v is float:
		return int(v)
	if v is String and str(v).is_valid_int():
		return int(str(v))
	return fallback

## 内功攻击判定：伤害类型==1 且 攻击范围∈{0,3} 时走 War_WugongHurtNeili 扣/吸内力链
## src: dream_v2_zh.lua:137553-137606（内功攻击不扣生命，改为内力结算）
static func is_neili_attack_skill(skill: Dictionary) -> bool:
	if skill.is_empty():
		return false
	if skill_jy_int(skill, "伤害类型", 0) != 1:
		return false
	var atk_range: int = skill_jy_int(skill, "攻击范围", -1)
	return atk_range == 0 or atk_range == 3

## 记录攻方天赋触发事件（供 UI 飘字与探针读取）
static func _push_talent_events(u: Dictionary, events: Array) -> void:
	if u.is_empty() or events.is_empty():
		return
	var arr: Array = []
	var prev: Variant = u.get("att_talent_events", [])
	if prev is Array:
		for pe in (prev as Array):
			arr.append(pe)
	for ne in events:
		arr.append(ne)
	u["att_talent_events"] = arr

## 566 HXYD 状态层数对冰封/灼烧施加量的乘数（src: 112506-112516 / 113080-113085）
static func _hxyd_mult(a: Dictionary, base: Dictionary = {}) -> int:
	if a.is_empty() or not match_id(_unit_pid(a), 566, base):
		return 1
	var hx: int = int(a.get("hxyd", _raw_props(a).get("hxyd", 0)))
	return hx if hx > 0 else 1

## 某武功能否作为「攻击」菜单选项（War_FightMenu 禁用规则，src: dream_v2_zh.lua:117929-118050）
##   slot：原版武功格 1..12；base：JY.Base（标准/畅想）
##   轻功(11) 恒禁用；内功(12/13) 默认禁用，仅以下情况启用：
##     - 标准主角 6（绝世天罡）：全部内功可攻击，106/107/108 的限制仅用于运功菜单
##     - 畅想主角（match_ZJ 且非标准主角）第 1 格内功
##     - 特定人物专属：105(36/27)、102(38/680)、96(38)、106(9)、94(37)、43(51)、104(60)、93(66)
##   ID168 需装备311+角色588+背包312 的条件依赖携带物品查询，未接入（保留 false）
static func can_use_skill_as_attack(pid: int, slot: int, skill_id: int, skill_dict: Dictionary, base: Dictionary = {}, unit: Dictionary = {}) -> bool:
	var wt: int = skill_jy_int(skill_dict, "武功类型", 0)
	if skill_id <= 0:
		return false
	if wt == 11:
		return false
	# 168 小宝神枪：需 ID588、武器311、背包312、冷却(枪管)未置（src: 117858-117881）
	if skill_id == 168:
		var rp_u: Dictionary = {}
		if not unit.is_empty():
			var rv_u: Variant = unit.get("raw_props", null)
			rp_u = rv_u as Dictionary if rv_u is Dictionary else unit
		if int(rp_u.get("武器", unit.get("weapon", -1))) != 311:
			return false
		if not match_id(pid, 588, base):
			return false
		if not _base_has_item(base, 312):
			return false
		if int(unit.get("xbhq", 0)) > 0:
			return false
		return true
	if wt == 12 or wt == 13:
		var enabled := false
		if match_bz(pid, 6, base):
			enabled = true
		elif match_zj(pid, base) and not match_bz(pid, -1, base):
			if slot == 1:
				enabled = true
		if skill_id == 105 and (match_id(pid, 36, base) or match_id(pid, 27, base)):
			enabled = true
		if skill_id == 102 and (match_id(pid, 38, base) or match_id(pid, 680, base)):
			enabled = true
		if skill_id == 96 and match_id(pid, 38, base):
			enabled = true
		if skill_id == 106 and match_id(pid, 9, base):
			enabled = true
		if skill_id == 94 and match_id(pid, 37, base):
			enabled = true
		if skill_id == 43 and match_id(pid, 51, base):
			enabled = true
		if skill_id == 104 and match_id(pid, 60, base):
			enabled = true
		if skill_id == 93 and match_id(pid, 66, base):
			enabled = true
		return enabled
	if skill_id == 43:
		return match_id(pid, 51, base)
	return true

## 运功菜单可运行内功门禁（SelectNeiGongMenu，src: dream_v2_zh.lua:140370-140403）
## 武功类型 12/13，排除 152/91；标准主角 6 额外禁用 106/107/108
static func can_run_neigong(pid: int, skill_id: int, skill_dict: Dictionary, base: Dictionary = {}) -> bool:
	var wt: int = skill_jy_int(skill_dict, "武功类型", 0)
	if wt != 12 and wt != 13:
		return false
	if skill_id == 152 or skill_id == 91:
		return false
	if match_bz(pid, 6, base) and skill_id in [106, 107, 108]:
		return false
	return true

## 运功菜单可运行轻功门禁（SelectQingGongMenu，src: dream_v2_zh.lua:140441-140454）
## 武功类型 11；标准主角 10 禁用天赋轻功（tf_qg）
static func can_run_qinggong(pid: int, skill_id: int, skill_dict: Dictionary, tf_qg: int, base: Dictionary = {}) -> bool:
	var wt: int = skill_jy_int(skill_dict, "武功类型", 0)
	if wt != 11:
		return false
	if match_bz(pid, 10, base) and skill_id == tf_qg:
		return false
	return true

## War_WugongHurtNeili（src: dream_v2_zh.lua:115560-115575）
##   加内力 = 武功表「加内力Lv」：>0 时 内力最大值 += Rnd(截断(加内力/2))；内力 += abs(加内力 + Rnd(3)-Rnd(3))
##   杀内力 = 武功表「杀内力Lv」：目标内力 -= abs(杀内力 + Rnd(3)-Rnd(3))，返回实际扣除值
##   同阵营直接返回 ok=false；Lv 上限 10（原版 11 级在此链按 10 级）
##   opts: base(Dictionary), rnd_mp_max_override, rnd3a/b/c/d_override
static func exec_neili_attack(actor: Dictionary, target: Dictionary, skill_dict: Dictionary, level: int, opts: Dictionary = {}) -> Dictionary:
	if actor.is_empty() or target.is_empty():
		return {"ok": false, "reason": "empty", "drained": 0, "gain_mp": 0, "gain_mp_max": 0}
	if String(actor.get("team", "")) == String(target.get("team", "")):
		return {"ok": false, "reason": "同阵营不结算内力", "drained": 0, "gain_mp": 0, "gain_mp_max": 0}
	var lv: int = clampi(level, 1, 10)
	var addvalue: int = skill_jy_int(skill_dict, "加内力%d" % lv, 0)
	var decvalue: int = skill_jy_int(skill_dict, "杀内力%d" % lv, 0)
	var gain_mp := 0
	var gain_mp_max := 0
	if addvalue > 0:
		var half: int = int(float(addvalue) / 2.0)
		if half > 0:
			var mp_max_add: int = int(opts.get("rnd_mp_max_override", rnd(half)))
			var max_before: int = int(actor.get("mp_max", 0))
			# Round 58：AddPersonAttrib 走 Get_Attrib_Max_Limit（src: 115570 / 23500-23528）
			var base_na: Dictionary = opts.get("base", {}) if opts.get("base", null) is Dictionary else {}
			var cap_na: int = get_attrib_max_limit(_unit_person_dict(actor), "内力最大值", _unit_pid(actor), 0, base_na)
			actor["mp_max"] = clampi(max_before + mp_max_add, 0, cap_na)
			gain_mp_max = int(actor["mp_max"]) - max_before
		var r3a: int = int(opts.get("rnd3a_override", rnd(3)))
		var r3b: int = int(opts.get("rnd3b_override", rnd(3)))
		var add_mp: int = absi(addvalue + r3a - r3b)
		var mp_before: int = int(actor.get("mp", 0))
		actor["mp"] = clampi(mp_before + add_mp, 0, int(actor.get("mp_max", 0)))
		gain_mp = int(actor["mp"]) - mp_before
	var r3c: int = int(opts.get("rnd3c_override", rnd(3)))
	var r3d: int = int(opts.get("rnd3d_override", rnd(3)))
	var drain_try: int = absi(decvalue + r3c - r3d)
	var t_before: int = int(target.get("mp", 0))
	target["mp"] = clampi(t_before - drain_try, 0, int(target.get("mp_max", t_before)))
	var drained: int = t_before - int(target["mp"])
	return {
		"ok": true,
		"drained": drained,
		"drain_try": drain_try,
		"gain_mp": gain_mp,
		"gain_mp_max": gain_mp_max,
		"addvalue": addvalue,
		"decvalue": decvalue,
		"actor_mp": int(actor.get("mp", 0)),
		"actor_mp_max": int(actor.get("mp_max", 0)),
		"target_mp": int(target.get("mp", 0)),
	}

static func _moving_cross(dist: int, shape: int, wx: int) -> Dictionary:
	return {"m1":1, "m2":dist, "a1":shape, "a2":dist + wx, "a3":dist + wx}

## refw 178854–179104、180413–180664。手动太极根据所选招式，自动太极走拳路。
static func _apply_charge_range(u: Dictionary, sk: Dictionary, base: Dictionary, opts: Dictionary, lv: int, wx: int, auto: bool) -> void:
	var pid := _unit_pid(u)
	var sid := int(sk.id)
	var ch := int(u.get("tj_charge", 0))
	var style := 0
	if sid == 46 and match_id(pid, 575, base) and ch > 0:
		style = 2
	elif (sid == 16 and lv == 11) or (sid == 179 and auto):
		style = 1
	elif sid == 179 and lv == 11 and match_id(pid, 5, base) and not bool(u.get("tsfj", false)):
		style = int(u.get("tjzs", 0))
	if style == 1 and ch > 0:
		var strong := match_id(pid, 5, base) or match_id(pid, 608, base) or passive_curr_ng(u, 161, base)
		strong = strong or (int(_raw_props(u).get("九阳", 0)) == 2 and passive_curr_ng(u, 106, base))
		if ch > 300 and strong:
			opts.merge({"m1":0, "m2":4, "a1":3, "a2":3 + wx, "a3":3 + wx}, true)
		else:
			var inc := 2 if ch > 150 else 1
			var p := calc_skill_range_profile(sk, lv, {"bonus":wx})
			opts.merge({"a1":p.shape, "a2":p.a + inc, "a3":p.b + inc}, true)
	elif style in [2, 3]:
		if ch > 0:
			opts.merge(_moving_cross(8 if ch > 300 else (6 if ch > 150 else 5), 14 if style == 2 else 15, wx), true)
		else:
			opts.merge({"m1":int(style == 2), "m2":0, "a1":1 if style == 2 else 6, "a2":4 + wx, "a3":4 + wx if style == 2 else 4}, true)

## 如意招式按原编号保留空档，参悟未解锁时不出现在菜单中。
const STICK_MOVES := [
	# 名称、参悟、棍势、选格、距离、形状、臂长
	["轻击", 0, 0, 1, 6, 1, 3], ["劈棍", 1, 0, 1, 6, 14, 6],
	["斩棍", 5, 300, 0, 6, 3, 4], ["立棍", 6, 0, 0, 5, 7, 4],
	["江海翻", 9, -1, 0, 5, 7, 4], ["天地倾", 10, 200, 0, 6, 7, 4],
	["戳棍", 11, 0, 3, 1, 10, 8], ["凤穿花", 15, 200, 3, 1, 10, 14],
]

static func special_range_choices(u: Dictionary, base: Dictionary, wx := 0) -> Array:
	var out := []
	if not bool(u.get("is_party", false)) or bool(u.get("dzxy", false)):
		return out
	var pid := _unit_pid(u)
	var sid := int(u.get("skill_id", 0))
	if sid == 179 and match_id(pid, 5, base) and int(u.get("skill_level", 1)) == 11 and not bool(u.get("tsfj", false)):
		for name_s in ["太极拳", "太极剑", "太极刀"]:
			out.append({"name":name_s, "zs":out.size() + 1, "usable":true, "need":0})
	if sid != 180 or not match_id(pid, 556, base):
		return out
	var rp := _raw_props(u)
	if int(rp.get("参悟1", 0)) + int(rp.get("参悟6", 0)) + int(rp.get("参悟11", 0)) <= 0:
		return out
	for i in STICK_MOVES.size():
		var row: Array = STICK_MOVES[i]
		if i > 0 and int(rp.get("参悟%d" % row[1], 0)) != 1:
			continue
		var need := int(row[2])
		if need > 0:
			if bool(u.get("dssx", false)):
				need = int(need / 2)
			if int(u.get("asfw", 0)) > 0:
				need -= int(need * 0.2 * int(rp.get("参悟32", 0)))
		var shape := int(row[5])
		if shape == 7 and int(rp.get("参悟8", 0)) == 1:
			shape = 16
		var arm := int(row[6]) + (0 if shape in [1, 10] else wx)
		out.append({"name":row[0], "zs":i + 1, "need":need, "usable":int(rp.get("专用2", 0)) >= need,
			"m1":row[3], "m2":int(row[4]) + (wx if i == 0 else 0), "a1":shape, "a2":arm,
			"a3":arm - 1 if shape == 10 else arm, "a4":arm - 2 if shape == 10 else 0})
	return out

## 天地倾记录受击来源和防方已行动次数（96928–96973），同人同轮只记一次。
static func record_tdq(a: Dictionary, d: Dictionary, base: Dictionary, nzqk: int = 0) -> void:
	if not match_id(_unit_pid(d), 556, base) or int(_raw_props(d).get("参悟10", 0)) != 1:
		return
	if a.get("team") == d.get("team") and nzqk == 0 and not bool(a.get("tblj", false)):
		return
	if not d.has("tdqid"):
		d["tdqid"] = {}
	d.tdqid[Vector2i(_unit_pid(a), int(d.get("xdcs", 0)))] = true

## 159540–159570、161916–161923：首次仅初始化；其后移除刚结束轮次的记录。
static func advance_tdq(u: Dictionary, base: Dictionary) -> void:
	if not match_id(_unit_pid(u), 556, base):
		return
	var previous := int(u.get("xdcs", 0))
	u["xdcs"] = previous + 1
	if previous > 0 and u.has("tdqid"):
		for mark: Vector2i in u.tdqid.keys():
			if mark.y == previous:
				u.tdqid.erase(mark)

static func tdq_ids(u: Dictionary) -> Dictionary:
	var ids := {}
	for mark: Vector2i in u.get("tdqid", {}):
		ids[mark.x] = true
	return ids

## 斩棍补目标周围 9×9；天地倾补记录中所有存活敌人的当前格（132688–132816）。
static func mark_stick_aoe(u: Dictionary, target: Vector2i, aoe: Dictionary, units: Array, bounds: int, base: Dictionary) -> void:
	if not match_id(_unit_pid(u), 556, base):
		return
	match int(u.get("ryzs", 0)):
		3:
			for cell in sixiang_mark_cells(target, bounds):
				aoe[cell] = true
		6:
			var ids := tdq_ids(u)
			for foe in units:
				if foe.alive and foe.team != u.team and ids.has(_unit_pid(foe)):
					var cell: Vector2i = foe.cell
					if Rect2i(0, 0, bounds, bounds).has_point(cell):
						aoe[cell] = true

## 130730–130776、136955–137087。聚形散气的场景快照以 jx_owner_pid 保存原版「无用」。
static func stick_clone(u: Dictionary, units: Array, base: Dictionary) -> Dictionary:
	var pid := _unit_pid(u)
	if not match_id(pid, 556, base) or int(_raw_props(u).get("参悟36", 0)) != 1:
		return {}
	for ally in units:
		if _unit_pid(ally) != 615 or not bool(ally.get("alive", false)) or ally.get("team") != u.get("team"):
			continue
		var owner := int(ally.get("jx_owner_pid", ally.get("unused_pid", _raw_props(ally).get("无用", -1))))
		if owner == pid and int(ally.get("jxjs", 0)) > 0:
			return ally
	return {}

static func _stick_capacity(rp: Dictionary) -> int:
	var cap := 100
	for i in range(1, 16):
		if int(rp.get("参悟%d" % i, 0)) > 0:
			cap += 60 if i in [5, 10, 15] else 10
	return cap

## 轻击每段加一次棍势（132818；189454–189494），不会按命中人数累加。
static func gain_light_stick(u: Dictionary, base: Dictionary) -> void:
	if not match_id(_unit_pid(u), 556, base):
		return
	var rp := _raw_props(u)
	var mult := 1.0 + 0.05 * int(rp.get("参悟17", 0))
	if int(u.get("asfw", 0)) > 0:
		mult += 0.1 * int(rp.get("参悟28", 0))
	var gain := int(20 * mult) + (10 if int(rp.get("武器", 0)) == 330 else 0)
	rp["专用2"] = mini(_stick_capacity(rp), int(rp.get("专用2", 0)) + gain)

## 只在实际出招后结算一次，预览、取消及后续目标不扣棍势。
static func finish_range_move(u: Dictionary, base: Dictionary, units: Array = []) -> void:
	var sid := int(u.get("skill_id", 0))
	if sid in [16, 179] or (sid == 46 and match_id(_unit_pid(u), 575, base)):
		u.erase("tj_charge")
	var clone := stick_clone(u, units, base)
	var waive_cost := not clone.is_empty() and int(clone.jxjs) <= 10
	if waive_cost:
		clone["hp"] = 0
		clone["alive"] = false
		clone["death_t"] = 0.0
		clone.erase("jxjs")
	if sid != 180:
		return
	if int(u.get("ryzs", 1)) == 1:
		gain_light_stick(u, base)
		return
	var rp := _raw_props(u)
	for move in special_range_choices(u, base):
		if move.zs != u.ryzs or not move.usable:
			continue
		var stock := int(rp.get("专用2", 0))
		if move.zs == 5:
			rp["专用2"] = 0
		elif not waive_cost and move.need > 0 and not (move.zs == 3 and bool(u.get("qsj", false))):
			rp["专用2"] = maxi(0, stock - int(move.need))
		break
	u.erase("qsj")

## refw 的施招者修正。只读取战斗快照，不改共享武功表。
static func range_options(u: Dictionary, sk: Dictionary, base: Dictionary, auto := false, weather := -1) -> Dictionary:
	var sid := int(sk.get("id", 0))
	var pid := _unit_pid(u)
	var rp := _raw_props(u)
	var wt := skill_jy_int(sk, "武功类型", 0)
	var custom := CustomRange.resolve(pid, base) if sid == 181 else {}
	if sid == 181:
		wt = int(custom.get("wt", 1))
	var wx := int(passive_curr_ng(u, 92, base))
	# src: dream_v2_zh.lua:176296-176298：RogueID(pid, 10) → MiaofaWX + 1。
	if _rogue_id(u, base, 10):
		wx += 1
	var equip := int(rp.get("辅助装备", 0))
	var weapon := int(rp.get("武器", 0))
	var second := int(rp.get("副手", 0))
	if equip == 224 and (sid == 38 or (sid in [12, 150] and _thly_count(u) == 2)):
		wx += 1
	if sid == 2 and match_id(pid, 88, base):
		wx += int(u.get("jsmz", 0))
	if sid == 38 and bool(u.get("qxly", false)):
		wx += 2
	if sid in [28, 63] and match_id(pid, 37, base) and match_zj(pid, base) and passive_curr_ng(u, 94, base):
		wx += 2
	if weapon == 47 and int(u.get("jdwd", 0)) == 1:
		wx += 2 if sid == 59 else int(wt == 4)
	if (sid == 137 and match_id(pid, 131, base)) or (sid == 65 and match_id(pid, 400, base)):
		wx += 1
	elif sid == 137 and tao_talent(u, base):
		wx += 2 # 176371-176378 华山观武
	if match_id(pid, 132, base) and equip == 286:
		wx += 1
	if wt == 1 and match_id(pid, 118, base):
		wx += 1
	# 176395–176452、176548。选格加成在杀伤形状覆盖之前累计。
	if sid == 3 and match_id_awakened(pid, 2, 11111, base, _personal_awakening(u)):
		wx += 2
	if sid == 42 and match_id_awakened(pid, 607, 1, base, _personal_awakening(u)):
		wx += 2
	if sid == 173 and int(u.get("xxnsbj", 0)) == 3 and int(rp.get("内力性质", -1)) != 3:
		if int(u.get("rysz", 0)) in [2,3] or int(rp.get("内力性质", -1)) == 1 or int(u.get("bd_rwx", 0)) == 2:
			wx += 1
	if sid in [1,6,10,15,16,23,109,165] and match_id(pid, 186, base) and int(rp.get("拳掌功夫", u.get("palm", 0))) >= 250:
		wx += 1
	if sid == 23 and _pid_in_list(pid, [8,13,186,600], base) and int(u.get("wlqq", 0)) in [3,4,5,6]:
		wx += 1
	if sid == 19 and match_id(pid, 18, base):
		wx += 1
	if sid == 156 and match_id(pid, 567, base) and int(rp.get("实战", 0)) == 500:
		wx += 1
	if sid == 54 and match_id(pid, 154, base) and weapon in [217, 218] and weapon + second == 435:
		wx += 2
	elif sid == 54 and weapon in [217, 218]:
		wx += 1
	if sid == 130 and weapon in [279, 280] and weapon + second == 559:
		wx += 1
	if (sid == 64 and match_id(pid, 677, base)) or (sid == 67 and match_id(pid, 568, base)):
		wx += 1
	if sid == 67 and match_id(pid, 566, base):
		wx += int(true_sd(u, base) / 100)
	if sid >= 30 and sid <= 34 and wuyue_jf(u):
		wx += 1
	if sid in [48, 166] and (passive_curr_ng(u, 89, base) or (bool(u.get("is_party", false)) and int(rp.get("葵花", 0)) == 1)):
		wx += 6
	if sid == 24 and match_id(pid, 149, base) and int(u.get("qsrl", 0)) > 2:
		wx += 1
	if wt == 5 and match_bz(pid, 5, base):
		var ts := int(rp.get("特殊兵器", u.get("special_weapon", 0))) + 10 * int(passive_person_kf(u, 98))
		if passive_curr_ng(u, 98, base):
			ts += int(ts / 5)
		if int(u.get("jjjp", 0)) == 5:
			ts = int(ts / 2)
		wx += int(ts / 100)
	if _combo_weather(sid, weather) > 0 or (weather in [4,7,9,10] and sid == 181 and match_id(pid, 151, base)):
		wx += 1
	if sid in [136, 175]:
		wx = 0
	var opts: Dictionary = u.get("kfzs_sel", {}).duplicate()
	if sid == 47 and int(u.get("skill_level", 1)) == 11 and int(u.get("jjzs", 0)) > 0:
		for entry in jianzhao_list(u, base, wx):
			if entry.zs == u.jjzs:
				opts = entry.duplicate()
				break
	if sid == 32 and match_id(pid, 20, base) and wuyue_jf(u):
		opts["kind"] = 2
		opts["wt"] = 3
		# 176632–176636、176885–176892、177832–177839。可选目标距离不含妙法加成。
		var reach := skill_jy_int(sk, "移动范围10", 1) - 1
		opts.merge({"m1":1, "m2":reach, "a1":14, "a2":reach + wx, "a3":reach + wx}, true)
	if sid == 77 and bool(u.get("is_party", false)):
		var yj := true_yj(u, base)
		var sd := true_sd(u, base)
		if yj + sd < 200 and not match_id(pid, 616, base) and not match_id(pid, 644, base):
			opts["kind"] = 2
		elif yj != sd:
			opts["kind"] = 1 if yj > sd else 2
			opts["wt"] = 4 if yj > sd else 3
	var lv := int(u.get("skill_level", 1))
	if sid == 181:
		opts.merge(custom, true)
		opts["kind"] = int(custom.get("kind", 0))
		opts["wt"] = wt
		if lv == 11 and opts.kind == 2 and match_id(pid, 625, base):
			opts.merge(_moving_cross(6, 14, wx), true)
	# Lua 176923–176929: only at mastery.
	# Lua 176930–176972：极级两仪剑法仅在正反两仪次回合或本门觉醒后可移。
	if lv == 11 and sid == 37 and (int(u.get("zfly", 0)) == 1 \
			or (_pid_in_list(pid, [7,166], base) and int(rp.get("六如觉醒", 0)) > 0)):
		opts = _moving_cross(maxi(0, skill_jy_int(sk, "移动范围10", 1) - 1), 14, wx)
	if lv == 11 and sid == 45 and match_id(pid,597,base):
		opts = _moving_cross(maxi(0,skill_jy_int(sk,"移动范围10",1)-1),14,wx)
	if lv == 11 and sid in [60, 67]:
		var mobile := false
		if sid == 67:
			var mastered := int(u.get("skill_raw_level", 0)) == 991
			mobile = match_id(pid, 568, base) or (mastered and (match_bz(pid, 4, base) or match_id(pid, 1, base) or match_id(pid, 566, base)))
		else:
			mobile = int(u.get("zfly", 0)) == 1 or ((match_id(pid, 107, base) or match_id(pid, 108, base)) and int(rp.get("六如觉醒", 0)) > 0)
		if mobile:
			opts = _moving_cross(skill_jy_int(sk, "移动范围10", 1), 15, wx)
	if sid in [16, 46, 179] and not bool(u.get("dzxy", false)):
		_apply_charge_range(u, sk, base, opts, lv, wx, auto)
	if sid == 180 and not auto and int(u.get("ryzs", 0)) > 0:
		for move in special_range_choices(u, base, wx):
			if move.zs == u.ryzs and move.usable:
				opts = move
				break
	if sid == 102 and match_id(pid, 680, base) and bool(u.get("lbys", false)):
		opts = {"m1":0, "m2":5, "a1":3, "a2":0, "a3":0}
	if sid == 64 and lv == 11 and match_bz(pid, 4, base):
		var stage := int(_personal_awakening(u) / 100)
		var step := 2 if stage == 12 else (1 if stage > 5 else 0)
		opts = {"m1":0, "m2":4 + step, "a1":3, "a2":step + wx}
	if sid == 28 and lv == 11 and match_id(pid, 680, base):
		var dist := skill_jy_int(sk, "移动范围10", 1)
		for state in ["hj_xb", "hj_hm", "hj_jm", "hj_yl", "hj_lh"]:
			if int(u.get(state, 0)) <= 0:
				continue
			var r := dist + int({"hj_xb":1, "hj_hm":0, "hj_jm":-1, "hj_yl":-1, "hj_lh":1}[state])
			if state == "hj_lh":
				opts = {"m1":3, "m2":1, "a1":10, "a2":r + wx, "a3":r + wx - 1, "a4":r + wx - 2}
			elif state == "hj_yl":
				opts = {"m1":0, "m2":0, "a1":1, "a2":r + wx, "a3":r + wx, "self_ok":true}
			else:
				opts = {"m1":1, "m2":r, "a1":14, "a2":r + wx, "a3":r + wx, "self_ok":true}
			break
	# 178839–178852。无上大力杵只扩展杀伤半径，保持原选格距离。
	if sid == 83 and match_id(pid, 159, base):
		var table_lv := mini(10, lv)
		var radius := skill_jy_int(sk, "杀伤范围%d" % table_lv, 0) + wx + 1
		opts.merge({"m1":0, "m2":skill_jy_int(sk, "移动范围%d" % table_lv, 0) + int(lv == 11), "a1":3, "a2":radius, "a3":radius}, true)
	if sid == 44 and match_id(pid, 3, base):
		opts["extra_lanes"] = wx + int(true_yj(u, base) / 100)
	if sid == 49 and passive_person_kf_max(u, 17) and passive_person_kf_max(u, 49) and (match_zj(pid, base) or match_id(pid, 53, base)):
		opts["extra_lanes"] = wx + 1
	if sid == 30 and passive_person_kf(u, 175):
		opts["extra_width"] = 1
	if sid == 23 and lv == 11 and (match_id(pid, 186, base) or int(u.get("wlqq", 0)) > 2):
		opts["extra_width"] = wx
	opts["bonus"] = wx
	return opts

## refw 176251–182498：选格方式、距离与杀伤形状分开。形状编号沿用 WarDrawAtt。
static func calc_skill_range_profile(skill_dict: Dictionary, skill_lv_1_to_11: int, kfzs: Dictionary = {}) -> Dictionary:
	var lv := clampi(skill_lv_1_to_11, 1, LEVEL_CAP)
	var extreme := lv == 11
	var sid := int(skill_dict.get("id", 0))
	var kind := skill_jy_int(skill_dict, "攻击范围", 0)
	var wt := skill_jy_int(skill_dict, "武功类型", 0)
	if sid in [49, 161, 168]:
		wt = int({49: 3, 161: 5, 168: 4}[sid])
	kind = int(kfzs.get("kind", kind))
	wt = int(kfzs.get("wt", wt))
	var wx := int(kfzs.get("bonus", 0))
	var table_lv := 10 if sid == 168 else mini(10, lv)
	var dist := skill_jy_int(skill_dict, "移动范围%d" % table_lv, 1)
	var radius := skill_jy_int(skill_dict, "杀伤范围%d" % table_lv, 0)
	var move := 0
	if table_lv == 10 and sid == 181:
		dist = int(kfzs.get("dist", dist))
		radius = int(kfzs.get("radius", radius))
	var reach := dist
	var shape := 1
	var a := 0
	var b := 0
	var c := 0
	var d := 0
	match kind:
		0:
			move = 1 if extreme else 0
			reach = dist + wx if extreme else dist
			a = 3 if extreme else int(lv / 5)
			b = 3 if extreme else int(lv / 8)
		1:
			move = 3 if extreme else 2
			reach = 1
			a = dist - 1 + wx
			match wt:
				1, 2:
					shape = 12
				3:
					shape = 10
					a = dist + wx
					b = a - 1 if lv >= 8 else 0
					c = a - 2 if extreme else 0
				5:
					move = 0 if extreme and sid in [144, 148] else 2
					reach = a
					shape = 7 if extreme else 1
					a = 1 + int(lv / 3)
					b = a if extreme else 0
				_:
					shape = 11
		2:
			reach = 0
			a = dist + wx
			if wt == 4:
				shape = 6 if extreme else 8
			elif extreme:
				a = maxi(0, a - 1)
				b = a
				if sid == 47:
					move = 1
					reach = 6
					shape = 14
				elif sid == 81:
					shape = 2
					a = 4 + wx
					b = 0
				elif wt == 1:
					shape = 5
					b = 1 + wx
		3:
			shape = 3
			reach = dist + wx + int(extreme or sid == 168)
			a = maxi(0, radius - int(sid == 168))
			b = a
		-1:
			move = skill_jy_int(skill_dict, "加内力1", 0)
			reach = skill_jy_int(skill_dict, "加内力2", 0)
			shape = skill_jy_int(skill_dict, "未知1", 0)
			a = skill_jy_int(skill_dict, "未知2", 0)
			b = skill_jy_int(skill_dict, "未知3", 0)
			c = skill_jy_int(skill_dict, "未知4", 0)
			d = skill_jy_int(skill_dict, "未知5", 0)
	if kfzs.has("extra_lanes"):
		a += int(kfzs.extra_lanes)
		b = a - 1
		c = a - 2
		d = a - 3 if sid == 49 else 0
	if kfzs.has("extra_width"):
		a += int(kfzs.extra_width)
		b = a
	# KFZS / 九剑可独立覆盖选格或杀伤参数，0 表示自身或单点，不能截成 1。
	if kfzs.get("m1") != null:
		move = int(kfzs.m1)
	if kfzs.get("m2") != null:
		reach = int(kfzs.m2)
	var override := kfzs.get("a1") != null
	if override:
		shape = int(kfzs.a1)
		a = int(kfzs.get("a2") if kfzs.get("a2") != null else 0)
		b = int(kfzs.get("a3") if kfzs.get("a3") != null else (a if shape in [3, 6, 7, 16] else 0))
		c = int(kfzs.get("a4") if kfzs.get("a4") != null else 0)
		d = int(kfzs.get("a5") if kfzs.get("a5") != null else 0)
	var names := {0:"single", 1:"mi", 2:"diamond", 3:"rect", 5:"wide_cross", 6:"double_cross", 7:"grid", 8:"spiral", 10:"sword", 11:"blade", 12:"fan", 14:"nine", 15:"moving_cross", 16:"diagonal_grid"}
	var name_s := String(names.get(shape, "single"))
	if shape == 1 and b == 0:
		name_s = "cross" if a > 0 else "single"
	var directional := shape in [10, 11, 12]
	return {"kind":kind, "level":lv, "move":move, "cast_range":maxi(0, reach),
		"shape":shape, "a":maxi(0, a), "b":maxi(0, b), "c":maxi(0, c), "d":maxi(0, d),
		"directional":directional, "self_ok":not skill_dict.is_empty() and (kind != 1 or wt == 5 or bool(kfzs.get("self_ok", false))) and not directional,
		"aoe_shape":name_s, "aoe_range":maxi(a, b) + int(shape in [11, 12]),
		"orth_arm":a, "diag_arm":b, "kfzs_shape":name_s if override else "", "kfzs_a2":a, "kfzs_a3":b}

## War_KfMove 148225–148265。选格距离和可击中的最远格不是同一个值。
static func can_aim_at(p: Dictionary, delta: Vector2i) -> bool:
	if delta == Vector2i.ZERO:
		return p.self_ok
	var v := delta.abs()
	match int(p.move):
		0: return v.x + v.y <= int(p.cast_range)
		1: return maxi(v.x, v.y) <= int(p.cast_range)
		2: return (v.x == 0 or v.y == 0) and v.x + v.y <= int(p.cast_range)
		3: return maxi(v.x, v.y) == 1
	return false

static func calc_skill_aoe_cells(origin: Vector2i, target_cell: Vector2i, skill_dict: Dictionary, skill_lv_1_to_11: int, max_bounds: int = 64, kfzs: Dictionary = {}) -> Array[Vector2i]:
	var p := calc_skill_range_profile(skill_dict, skill_lv_1_to_11, kfzs)
	return range_cells(origin, target_cell, p, max_bounds)

## WarDrawAtt 149814–155317。先生成相对格，再统一裁边去重，保留插入顺序。
static func range_cells(origin: Vector2i, target: Vector2i, p: Dictionary, bounds: int) -> Array[Vector2i]:
	var a := int(p.a)
	var b := int(p.b)
	var shape := int(p.shape)
	var delta := target - origin
	var f := delta.sign()
	var side := Vector2i(-f.y, f.x)
	var diagonal := f.x != 0 and f.y != 0
	var offsets: Array[Vector2i] = []
	if p.directional and f == Vector2i.ZERO:
		return offsets
	match shape:
		10:
			# 剑法以选中的相邻格为起点，每多一对侧列，列首向后错开一格。
			for lane in 4:
				var length := int([a, b, p.c, p.d][lane])
				for i in length:
					if lane == 0:
						offsets.append(f * i)
					else:
						offsets.append(f * i - (f + side).sign() * lane)
						offsets.append(f * i - (f - side).sign() * lane)
		11, 12:
			if diagonal:
				var n := int(a * (0.7071 if shape == 11 else 1.41421))
				for i in range(n + 1):
					var width := 2 * i + 1 if shape == 11 else n - 2 * i
					if width < 0:
						break
					offsets.append(f * i)
					for j in range(1, width + 1):
						var step := -j if shape == 11 else j
						offsets.append(f * i + (f + side).sign() * step)
						offsets.append(f * i + (f - side).sign() * step)
			else:
				for i in range(a + 1):
					var width := a - i if shape == 11 else i
					for j in range(-width, width + 1):
						offsets.append(f * i + side * j)
		1, 5, 6, 8, 14, 15:
			if shape in [14, 15]:
				if shape == 15:
					shape = 6
				a = maxi(3, a - maxi(absi(delta.x), absi(delta.y)))
				b = a
			if shape != 6:
				offsets.append(Vector2i.ZERO)
			for axis: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
				var perp := Vector2i(-axis.y, axis.x)
				for i in range(1, (1 if shape == 6 else a) + 1):
					offsets.append(axis * i)
					if shape == 8:
						offsets.append(axis * i + perp * a)
				if shape in [1, 14]:
					for i in range(1, b + 1):
						offsets.append((axis + perp) * i)
				elif shape in [5, 6]:
					var length := b if shape == 5 or (axis.y != 0 and b > 0) else a
					for i in range(1, length + 1):
						offsets.append(axis * i + perp)
						offsets.append(axis * i - perp)
		2, 3, 7, 16:
			if shape == 2:
				b = a
			if shape == 3 and absi(delta.x) > absi(delta.y):
				var swap := a
				a = b
				b = swap
			for x in range(-a, a + 1):
				for y in range(-b, b + 1):
					if shape == 2 and absi(x) + absi(y) > a:
						continue
					if shape == 16 and x == 0 and y == 0:
						continue
					if shape == 16 and absi(x) == absi(y):
						offsets.append(Vector2i(x, y))
						continue
					if shape in [7, 16] and x != 0 and y != 0 and absi(x) != a and absi(y) != b:
						continue
					offsets.append(Vector2i(x, y))
		_:
			offsets.append(Vector2i.ZERO)
	var out: Array[Vector2i] = []
	var seen := {}
	for offset in offsets:
		var cell := target + offset
		if cell.x >= 0 and cell.y >= 0 and cell.x < bounds and cell.y < bounds and not seen.has(cell):
			seen[cell] = true
			out.append(cell)
	return out

## 百战百胜按出招段判一次（132420–132455），所有命中共用，预览不掷骰。
static func roll_bzbs(a: Dictionary, skill: Dictionary, base: Dictionary, roll_override: int = -1) -> bool:
	if int(skill.get("id", a.get("skill_id", 0))) != 156 or not match_id(_unit_pid(a), 567, base):
		return false
	var exp567 := int(_raw_props(a).get("实战", a.get("war_exp", 0)))
	return passive_jlsd(a, 0, int(20.0 + float(exp567) / 10.0), base, roll_override)

## GetSpecialFlag 148091–148098、148140，选格按当前臂长预览，不提前掷骰。
static func bzbs_preview_enabled(a: Dictionary, base: Dictionary) -> bool:
	return int(a.get("skill_id", 0)) == 156 and match_id_awakened(_unit_pid(a), 567, 20, base, _personal_awakening(a))

## 已触发百战百胜。原版 132452 按上一级，64656 起实际只有 1..10 档。
## 一级缺少 0 档时兼容采用 1 档，与一级预览、二级实战一致。
static func bzbs_aoe(a: Dictionary, skill: Dictionary, target: Vector2i, aoe: Dictionary, bounds: int) -> Dictionary:
	if _personal_awakening(a) < 20:
		return aoe
	var prev := int(a.get("skill_level", 1)) - 1
	var step := skill_jy_int(skill, "移动范围%d" % prev, skill_jy_int(skill, "移动范围1", -1) if prev == 0 else -1)
	if step < 0:
		return aoe
	var exp567 := int(_raw_props(a).get("实战", a.get("war_exp", 0)))
	return jyfw4(a, target, aoe, bounds, step if exp567 == 500 else step - 1)

## JYFW4（190528–190621）沿选向前推三次 11 形，取并集。
static func jyfw4(a: Dictionary, target: Vector2i, aoe: Dictionary, bounds: int, arm: int) -> Dictionary:
	var profile := {"shape": 11, "directional": true, "a": arm, "b": 0}
	var origin: Vector2i = a.cell
	var f := (target - origin).sign()
	var out := aoe.duplicate()
	for distance in range(1, 4):
		for cell in range_cells(origin, target + f * distance, profile, bounds):
			out[cell] = true
	return out

## 真实内力（原版 getnl）：(内力*2 + 内力最大值)/3
## src: dream_v2.lua:98135-98137
static func getnl(mp: int, mp_max: int) -> float:
	return (float(mp) * 2.0 + float(mp_max)) / 3.0

## 原版 myrnd：x<=1 返回 0，否则返回 [截断(x*0.5), 截断(x)] 的随机整数
## src: dream_v2.lua:98213-98219
static func myrnd(x: float) -> float:
	var r := floorf(x)
	if r <= 1.0:
		return 0.0
	var r1 := floorf(x * 0.5)
	var lo := int(r1)
	var hi := int(r)
	if hi < lo:
		hi = lo
	return float(randi_range(lo, hi))

## Rnd(n)：原版 = math.random(n) - 1，返回 0..n-1（src: dream_v2_zh.lua:22344-22347）
static func rnd(n: int) -> int:
	if n <= 1:
		return 0
	return randi_range(0, n - 1)

## 距离衰减：offset<10 → *(100-(offset-1)*3)/100；否则 *2/3
## src: dream_v2.lua:98362-98378（仅对"队友"攻击者生效，且跳过 585/586/587、隔山打牛、无视距离招式）
static func distance_factor(offset: int) -> float:
	if offset >= DIST_FAR:
		return 2.0 / 3.0
	return (100.0 - float(offset - 1) * 3.0) / 100.0

# ---------------- 生命伤害主链 ----------------

## 按武功类型取对应兵器造诣值（1拳掌/2指法/3剑法/4刀法/5特殊兵器/6暗器）
static func mastery_for_skill(unit: Dictionary, skill_dict: Dictionary) -> int:
	if skill_dict.is_empty():
		return int(unit.get("palm", 0))
	var jy: Variant = skill_dict.get("jy", null)
	if not (jy is Dictionary):
		return int(unit.get("palm", 0))
	var wg_type := int((jy as Dictionary).get("武功类型", 0))
	match wg_type:
		1:
			return int(unit.get("palm", 0))
		2:
			return int(unit.get("finger", 0))
		3:
			return int(unit.get("sword", 0))
		4:
			return int(unit.get("blade", 0))
		5:
			return int(unit.get("special_weapon", 0))
		6:
			return int(unit.get("hidden", 0))
		_:
			return 0

## 战前血量倍率（对齐原版 Health_in_Battle() dream_v2_zh.lua:183230-183373）：
## 608 号恒 1；敌方按难度 1..7 分别取 2/2/3/3/3/4/5；我方主角（0 号）六如觉醒前 1，
## 觉醒后按难度与畅想分阶取 dif_factor：难3-4 畅想≥1→2，难5→3，难6 阶1-2→4 / 阶3-4→3 /
## 阶>4 或标准→2，难7 畅想≥1 或标准→2，否则按难度 3/4/5。
static func calc_battle_hp_mult(difficulty: int, in_team: bool, pid: int = -1, liuru_awaken: int = 0,
		xx_tier: int = 0, match_bz: bool = false) -> int:
	if pid == 608:
		return 1
	if in_team:
		var dif_factor := 2
		if difficulty >= 7:
			dif_factor = 5
			if xx_tier > 0 or match_bz:
				dif_factor = 2
		elif difficulty == 6:
			dif_factor = 4
			if xx_tier > 4 or match_bz:
				dif_factor = 2
			elif xx_tier > 2:
				dif_factor = 3
		elif difficulty == 5:
			dif_factor = 3
		elif difficulty >= 3:
			dif_factor = 3
			if xx_tier > 0:
				dif_factor = 2
		else:
			dif_factor = 2
		if pid == 0:
			return 1 if liuru_awaken <= 0 else dif_factor
		return 2 if liuru_awaken > 0 else 1
	if difficulty < 3:
		return 2
	if difficulty <= 5:
		return 3
	if difficulty == 6:
		return 4
	return 5

# Health_in_Battle 184787–185048。固定加血和倍数互斥，战后按同一组值还原。
static func entry_hp_adjustment(pid: int, p: Dictionary, base: Dictionary, diff: int, party: bool) -> Vector2i:
	var awake := int(p.get("六如觉醒", 0)) > 0
	var hero := match_zj(pid, base)
	var mult := calc_battle_hp_mult(diff, false, pid)
	var bonus := normal_hp_factor(diff)
	if int(base.get("HPTYPE", 0)) == 1:
		bonus = 0
		if party:
			mult = 2 if awake and pid != 608 else 1
		if hero and mult > 1:
			if _pid_in_list(pid, HP_RESET_NOHP, base):
				mult = 1
				bonus = 201
			elif _pid_in_list(pid, HP_RESET_NOHP2, base):
				mult = 1
				bonus = 301
	else:
		if party:
			if pid == 608 or not awake or (not hero and not _pid_in_list(pid, [593, 156, 129, 586, 587], base)):
				mult = 1
			else:
				mult = calc_battle_hp_mult(diff, true, 0, 1, int(p.get("畅想分阶", 0)), match_bz(pid, -1, base))
		if hero and mult > 1:
			if _pid_in_list(pid, [5,15,27,57,66,85,114,155,156,592,593,596,624,679,680,585,586,587], base):
				mult = 2
			elif _pid_in_list(pid, [143,144,145,146,147,148], base):
				mult = 1
				bonus = 201
	return Vector2i(mult, bonus if party and awake and mult == 1 else 0)

## 桃谷六仙。98870-98980 先抓取，102746-102829 同击即可触发撕开。
## 手部减攻判定原文比较 2/3，抓取实际写 1，保留原版数值。
const TAO_GRABS := ["抓住头部", "抓住左手", "抓住右手", "抓住左脚", "抓住右脚", "抓住躯体"]

static func tao_talent(a: Dictionary, base: Dictionary) -> bool:
	return int(_raw_props(a).get("六如觉醒", a.get("liuru_awaken", 0))) > 0 and _pid_in_list(_unit_pid(a), [143, 144, 145, 146, 147, 148], base)

static func tao_skill_power(a: Dictionary, power: int, base: Dictionary, roll := -1) -> int:
	if not tao_talent(a, base):
		return power
	# 46383-46407：六如觉醒后分筋错骨手追加 1..150%，不影响招式气攻。
	var boost := roll if roll >= 1 and roll <= 150 else randi_range(1, 150)
	return int(power * (1.0 + float(boost) / 100.0))

static func tao_on_hit(a: Dictionary, d: Dictionary, sk_id: int, out_hurt: float, ctx: Dictionary, events: Array) -> Dictionary:
	var base: Dictionary = ctx.get("base", {})
	var pid_a := _unit_pid(a)
	var rp_a := _raw_props(a)
	var rp_d := _raw_props(d)
	var speed_changed := false
	for part in TAO_GRABS.size():
		if not match_id(pid_a, 143 + part, base):
			continue
		# Lua 97273 取受击方实战（不是天赋描述中的攻方），保留 JLSD 队内 <=、队外 < 的小数边界。
		var szadd := clampf(float(rp_d.get("实战", d.get("war_exp", 0))) / 20.0, 0.0, 35.0)
		var in_party := bool(a.get("is_party", String(a.get("team", "")) == "ally"))
		var sz_threshold := floori(szadd) if in_party else ceili(szadd)
		if passive_jlsd(a, 0, 10 + sz_threshold + int(base.get("天书数量", 0)), base, int(ctx.get("tglx_roll100", -1))) and is_enemy_hit(a, d, ctx):
			var key := "tglx%d" % (part + 1)
			speed_changed = part in [0, 3, 4] and int(d.get(key, 0)) == 0
			d[key] = 1
			events.append(TAO_GRABS[part])
		break
	# TGLX 伤害修正（102746-102853）：守方 TGLX1 ×1.05 / TGLX6 ×1.1；攻方 TGLX1 ×0.96；
	# 攻方 TGLX2==2 / TGLX3==3 ×0.92；ID143 武功137 对六抓捕齐者伤害 ×Rnd(2..6) 并清空。
	if int(d.get("tglx1", rp_d.get("tglx1", 0))) == 1:
		out_hurt = float(int(out_hurt * 1.05))
	if int(a.get("tglx1", rp_a.get("tglx1", 0))) == 1:
		out_hurt = float(int(out_hurt * 0.96))
	if int(a.get("tglx2", rp_a.get("tglx2", 0))) == 2:
		out_hurt = float(int(out_hurt * 0.92))
	if int(a.get("tglx3", rp_a.get("tglx3", 0))) == 3:
		out_hurt = float(int(out_hurt * 0.92))
	if int(d.get("tglx6", rp_d.get("tglx6", 0))) == 1:
		out_hurt = float(int(out_hurt * 1.1))
	if match_id(pid_a, 143, base) and sk_id == 137:
		var all6: bool = true
		for ti in range(1, 7):
			var tk := "tglx%d" % ti
			if int(d.get(tk, rp_d.get(tk, 0))) != 1:
				all6 = false
				break
		if all6:
			# 原版先独立掷显示片数，再掷伤害倍率（102821–102823）。
			var pieces := clampi(int(ctx.get("tglx_pieces_rand26", ctx.get("tglx_open_rand26", -1))), -1, 6)
			if pieces < 2:
				pieces = randi_range(2, 6)
			var r6: int = clampi(int(ctx.tglx_open_rand26) if ctx.has("tglx_open_rand26") else randi_range(2, 6), 2, 6)
			out_hurt = float(int(out_hurt * r6))
			for ti2 in range(1, 7):
				var tk2 := "tglx%d" % ti2
				d.erase(tk2)
				rp_d.erase(tk2)
			speed_changed = true
			events.append("撕开·%d片" % pieces)
	return {"hurt":out_hurt, "speed_changed":speed_changed}

## 命中后长尾状态产生端与伤害修正（Round 83；src: dream_v2_zh.lua:98435-98868 /
## 105214-105243 / 98635-98637 / 98807-98868 / 134869-135023 等）。
## 覆盖：LSQ（灵蛇拳 ID61+武功9 / 移魂大法）、
## XMSZ→XMQT 寒毒侵体、DLJGZ→DJSG 筋骨折断、HGSS/HGQS/HGMZ 化骨绵掌、DQHS 丹青化实、
## ID10 GMZS/GMYS 伤害叠层。ctx 可传 lsq_roll/lsq_jlsd_roll100/
## dqhs_roll100/dqhs_roll4/hg_roll100/yihun_roll100 以便确定性探针。
static func _apply_late_hit_states(a: Dictionary, d: Dictionary, sk_dict: Dictionary,
		hurt6: float, ctx: Dictionary) -> Dictionary:
	var out_hurt: float = hurt6
	var events: Array = []
	if a.is_empty() or d.is_empty():
		return {"hurt": out_hurt, "events": events}
	var base: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var rp_a: Dictionary = _raw_props(a)
	var rp_d: Dictionary = _raw_props(d)
	var pid_a: int = _unit_pid(a)
	var pid_d: int = _unit_pid(d)
	if String(a.get("team", "")) == String(d.get("team", "")):
		return {"hurt": out_hurt, "events": events}
	var sk_id: int = int(sk_dict.get("id", 0))
	var rp: Dictionary = rp_a
	var szadd: int = clampi(int(float(int(rp.get("实战", a.get("war_exp", 0)))) / 20.0), 0, 35)
	var tianshu: int = int(base.get("天书数量", 0))
	# 108318–108423。七者皆伤与普通七伤在这里互斥；毒和内伤独立掷骰。
	if int(a.get("qsq", 0)) == 1 and not _unit_flag(d, "ZMSZ"):
		var all_seven := int(a.get("wlqq", rp_a.get("wlqq", 0))) == 6
		if all_seven:
			var poison_roll := int(ctx.get("qsq_poison_roll3", ctx.get("qsq_roll3", randi_range(1, 3))))
			var po_q := 14 + poison_roll
			d["poison_deg"] = clampi(int(d.get("poison_deg", 0)) + po_q, 0, 100)
			events.append("七伤·中毒+%d" % po_q)
		if not (_unit_flag(d, "MYNS") or _unit_flag(d, "SXMNS")):
			var v_q := 14 + int(ctx.get("qsq_roll3", randi_range(1, 3)))
			if all_seven:
				d["djsg"] = mini(49, int(d.get("djsg", 0)) + 7)
			elif match_id(pid_a, 13, base) and is_wofang(d, ctx.get("is_wofang")):
				v_q += 7
			d["hurt_deg"] = clampi(int(d.get("hurt_deg", 0)) + v_q, 0, 100)
			events.append("七伤·内伤+%d" % v_q)
			if not all_seven:
				out_hurt += float(int(d.get("hurt_deg", 0)))
				if int(a.get("mp", 0)) < 5000 and not match_id(pid_a, 9, base):
					a["hurt_deg"] = clampi(int(a.get("hurt_deg", 0)) + 7, 0, 100)
	# RJDG 受伤加成（107740-107751）：目标已带 RJDG 且攻方有武器 → 伤害 +30
	var rjdg_before: bool = bool(d.get("rjdg", rp_d.get("rjdg", false)))
	var weapon_a: int = int(rp_a.get("武器", a.get("weapon", -1)))
	if rjdg_before and weapon_a > 0:
		out_hurt = float(int(out_hurt) + 30)
	# ID61 + 武功9 灵蛇拳/真灵蛇拳（98380-98441）：lshurt=2/3/4（按天书）；满怒或 JLSD(0,30)
	# 时 ×lshurt 并给守方 LSQ=20，否则 ×Rnd(1..lshurt)。
	if match_id(pid_a, 61, base) and sk_id == 9:
		var lshurt: int = 4 if tianshu > 5 else (3 if tianshu > 2 else 2)
		var lqz_a: int = int(a.get("lqz", 100 if int(a.get("rage", 0)) >= RAGE_MAX else 0))
		if lqz_a == 100 or passive_jlsd(a, 0, 30, base, int(ctx.get("lsq_jlsd_roll100", -1))):
			out_hurt = float(int(out_hurt * lshurt))
			d["lsq"] = 20
			events.append("真灵蛇拳")
		else:
			var lr: int = clampi(int(ctx.get("lsq_roll", randi_range(1, lshurt))), 1, lshurt)
			out_hurt = float(int(out_hurt * lr))
			if lr > 2:
				events.append("灵蛇拳")
	# 移魂大法（98613-98637）：守方为主角 ID56 且习得 107，JLSD(0,szadd+天书) → 攻方 LSQ += 20（上限40）
	if match_zj(pid_d, base) and match_id(pid_d, 56, base) and passive_person_kf(d, 107) \
			and passive_jlsd(d, 0, szadd + tianshu, base, int(ctx.get("yihun_roll100", -1))):
		a["lsq"] = clampi(int(a.get("lsq", rp_a.get("lsq", 0))) + 20, 0, 40)
		events.append("移魂大法")
	# 105227–105242。仅主运九阳的张无忌免疫寒毒。
	if int(a.get("xmsz", rp_a.get("xmsz", 0))) == 1 \
			and not (passive_curr_ng(d, 106, base) and match_id(pid_d, 9, base)):
		d["xmqt"] = 30
		events.append("寒毒侵体")
	# DLJGZ → DJSG 筋骨折断（105214-105225）：目标受伤 >50
	if bool(a.get("dljgz", rp_a.get("dljgz", false))) \
			and int(d.get("hurt_deg", rp_d.get("受伤程度", 0))) > 50:
		d["djsg"] = 30
		events.append("筋骨折断")
	# 化骨绵掌（98789–98868）：首挂100并立即加速，随后每次命中继续加速。
	if sk_id == 131 and (match_id(pid_a, 71, base) or (true_qz(a, base) >= 200 and
			passive_jlsd(a, 0, 15 + szadd + tianshu, base, int(ctx.get("hg_roll100", -1))))) \
			and int(d.get("hgss", 0)) <= 0:
		var has_71 := match_id(pid_a, 71, base)
		var countdown := int(d.get("hgmz", 100)) - (20 if has_71 else 10)
		if countdown > 0:
			d["hgmz"] = countdown
		else:
			d.erase("hgmz")
			var special := has_71 or TalentStatus.has_person(d, ctx.get("rate_units", []), 71, false, base,
				load("res://scripts/battle/battle_rules.gd"))
			d["hgss" if special else "hgqs"] = 50 if special else 40
			d["poison_deg"] = mini(100, int(d.get("poison_deg", 0)) + 30)
			d["hurt_deg"] = mini(100, int(d.get("hurt_deg", 0)) + 20)
		events.append("化骨绵掌")
	# DQHS 丹青化实（98692-98723）：ID31+武功81+六如觉醒>0，目标无 DQHS，JLSD(0,60,守方)
	var awk_a: int = int(rp_a.get("六如觉醒", a.get("liuru_awake", 0)))
	if match_id(pid_a, 31, base) and sk_id == 81 and awk_a > 0 \
			and d.get("dqhs", null) == null and not rp_d.has("dqhs") \
			and passive_jlsd(d, 0, 60, base, int(ctx.get("dqhs_roll100", -1))):
		var dq_roll: int = clampi(int(ctx.get("dqhs_roll4", randi_range(1, 4))), 1, 4)
		d["dqhs"] = dq_roll
		d["dqsx"] = 70
		events.append(String(["丹青化实·猪", "丹青化实·蛇", "丹青化实·懒", "丹青化实·龟"][dq_roll - 1]))
	# 98724–98755：秃笔翁观武后，以守方 JLSD 判定墨印。
	if match_id(pid_a, 32, base) and sk_id in [71, 84] and awk_a > 0 and not d.has("dqhs") \
			and passive_jlsd(d, 0, 70, base, int(ctx.get("mhsy_roll100", -1))):
		nil_add_set(d, "mhsy", 30, 200)
		events.append("墨痕深印")
	# RJDG 咫只之间·人尽敌国产生端（137945-137982）：武器37 + 剑法（TrueKfKind==3）或武功179+TJZS==2
	# 且 RealJL 距离 <=3（JSYX 开启时为 10）→ 守方 RJDG=1；首次挂上时记事件。
	if weapon_a == 37 and not rjdg_before:
		var kf_kind_rj: int = true_kf_kind(sk_dict, sk_id, pid_a, base)
		var rj_ok: bool = kf_kind_rj == 3 or int(a.get("yydl", -1)) == 0 \
			or match_id_awakened(pid_a, 646, 2, base, _personal_awakening(a)) \
			or (sk_id == 179 and int(a.get("tjzs", 0)) == 2)
		if rj_ok:
			var dist_rj: int = int(ctx.get("offset", 99))
			var max_rj: int = 10 if bool(a.get("jsyx", false)) else 3
			if dist_rj <= max_rj:
				d["rjdg"] = 1
				events.append("咫尺之间·人尽敌国")
	# HZJH 太极/虎爪叠层（104819-104831）：武功181 + ID676 命中重大破绽 → 守方 HZJH +1（上限3）
	if match_id(pid_a, 676, base) and sk_id == 181 and bool(ctx.get("major_weakspot", false)):
		var hz_old: int = int(d.get("hzjh", rp_d.get("hzjh", 0)))
		d["hzjh"] = clampi(hz_old + 1, 0, 3)
	# ID10 鬼谋/鬼算（988?）：攻方 GMZS +1（上限20）伤害 ×(100+GMZS)/100；守方 GMYS +1（上限20）伤害 ×(100-GMYS)/100
	if match_id(pid_a, 10, base):
		var gmzs: int = mini(20, int(a.get("gmzs", rp_a.get("gmzs", 0))) + 1)
		a["gmzs"] = gmzs
		out_hurt = float(int(out_hurt * float(100 + gmzs) / 100.0))
	if match_id(pid_d, 10, base):
		var gmys: int = mini(20, int(d.get("gmys", rp_d.get("gmys", 0))) + 1)
		d["gmys"] = gmys
		out_hurt = float(int(out_hurt * float(100 - gmys) / 100.0))
	return {"hurt": maxf(0.0, out_hurt), "events": events}

## math.random(10) 取值 1..10；override >= 1 时直接使用（探针确定性）
static func _roll10(override: Variant) -> int:
	if (override is int or override is float) and int(override) >= 1:
		return int(override)
	return randi_range(1, 10)

## proaddition(id, p)（src: 183025-183113）：myrandom 概率基数
##   p + 丢失生命(基准)/smtx(100；ID20 五岳极意+辅助224 → 33) + 102 层级（或 32≤资质<50 的 103 层级）
##   + 斗转逆转 10 + ID38/680 +20 + ID49 +10(辅助200 再+5) + 556 参悟43×5 + tmp1000/YYZQ +10~20
##   + 梯云纵横143 +15 + 标准7 +10 + clamp(实战/25,0,28) + (队内 天书数量 / 非队内 60) + clamp(内力/500,0,20)
static func passive_proaddition(u: Dictionary, p: int, opts: Dictionary = {}) -> int:
	var base_pa: Dictionary = opts.get("base", {}) if opts.get("base", null) is Dictionary else {}
	var rp_pa: Dictionary = _unit_person_dict(u)
	var pid_pa: int = _unit_pid(u)
	var smtx: float = 100.0
	if match_id(pid_pa, 20, base_pa) and wuyue_jf(u) and int(rp_pa.get("辅助装备", 0)) == 224:
		smtx = 33.0
	var lost_base := 0.0
	if u.has("max_hp") and u.has("hp"):
		var hp_mult := maxi(1, int(u.get("hp_mult", rp_pa.get("血量翻倍", 1))))
		lost_base = float(maxi(0, int(u.max_hp) - int(u.hp))) / hp_mult
	elif rp_pa.has("生命最大值"):
		lost_base = float(maxi(0, int(rp_pa["生命最大值"]) - int(rp_pa.get("生命", 0))))
	var p2: float = float(p) + floorf(lost_base / smtx + 1.0)
	var apt_pa: int = int(rp_pa.get("资质", u.get("talent", 50)))
	for i_pa in range(1, 13):
		var wg_i: int = int(rp_pa.get("武功%d" % i_pa, -1))
		if wg_i == 102:
			p2 += floorf(float(int(rp_pa.get("武功等级%d" % i_pa, 0))) / 100.0) + 1.0
			break
		if wg_i == 103 and apt_pa >= 32 and apt_pa < 50:
			p2 += floorf(float(int(rp_pa.get("武功等级%d" % i_pa, 0))) / 100.0) + 1.0
			break
	var dz_nz: int = int(rp_pa.get("斗转逆转", u.get("dz_nz", 0)))
	if apt_pa >= 80 and dz_nz > 1:
		p2 += 10.0
	elif apt_pa >= 51 and apt_pa < 80 and dz_nz == 1:
		p2 += 10.0
	if _pid_in_list(pid_pa, [38, 680], base_pa):
		p2 += 20.0
	if match_id(pid_pa, 49, base_pa):
		p2 += 10.0
		if int(rp_pa.get("辅助装备", 0)) == 200:
			p2 += 5.0
	if match_id(pid_pa, 556, base_pa):
		var cw43: int = int(rp_pa.get("参悟43", 0))
		if cw43 > 0:
			p2 += 5.0 * float(cw43)
	if int(u.get("tmp1000", rp_pa.get("tmp1000", 0))) == 1 and not _unit_flag(u, "YYZQ"):
		p2 += 10.0
		if not match_id_awakened(pid_pa, 60, 1, base_pa, _personal_awakening(u)):
			p2 += 10.0
	if passive_curr_qg(u, 143, base_pa):
		p2 += 15.0
	if match_bz(pid_pa, 7, base_pa):
		p2 += 10.0
	p2 += clampf(float(int(rp_pa.get("实战", 0))) / 25.0, 0.0, 28.0)
	var in_team_pa: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
	p2 += float(int(base_pa.get("天书数量", 0))) if in_team_pa else 60.0
	p2 += clampf(floorf(float(u.get("mp", rp_pa.get("内力", 0))) / 500.0), 0.0, 20.0)
	# src: dream_v2_zh.lua:183106-183111：RogueID(id,15) → +10；RogueID(id,20) → -10。
	if _rogue_id(u, base_pa, 15):
		p2 += 10.0
	if _rogue_id(u, base_pa, 20):
		p2 -= 10.0
	return int(p2)

## myrandom(p, id)（src: 182960-183000）：队内 资质(≤70) < random(120)-10 时 2 次机会，否则 1 次；
## 非队内 3 次；每次 random(120)+10 <= proaddition(id,p) 即成功。
## opts.myrandom_roll120：int → 每次都用该值；Array → 按调用序取值（opts._myrandom_idx 计数）。
static func passive_myrandom(u: Dictionary, p: int, opts: Dictionary = {}) -> bool:
	var rp_mr: Dictionary = _unit_person_dict(u)
	var in_team_mr: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
	var times: int = 3
	if in_team_mr:
		var zz: int = mini(70, int(rp_mr.get("资质", u.get("talent", 50))))
		var zz_roll: int = int(opts.get("myrandom_zz_roll120", randi_range(1, 120)))
		times = 2 if zz < zz_roll - 10 else 1
	var p_2: int = passive_proaddition(u, p, opts)
	var roll_o: Variant = opts.get("myrandom_roll120", null)
	if roll_o is Array:
		var arr_mr: Array = roll_o
		var idx_mr: int = int(opts.get("_myrandom_idx", 0))
		opts["_myrandom_idx"] = idx_mr + 1
		roll_o = arr_mr[idx_mr] if idx_mr < arr_mr.size() else -1
	for _t_mr in range(times):
		var roll_mr: int = int(roll_o) if (roll_o is int or roll_o is float) and int(roll_o) >= 1 \
				else randi_range(1, 120)
		if roll_mr + 10 <= p_2:
			return true
	return false

## Round 84：内功护体保底 + 六如真意入口（War_WugongHurtLife 内功循环，src: 97017-97116）
##   守方每个内功（类型12，排除 97/133）：被敌方攻击时 myrandom(10) 成功则把气防抬到至少
##   该内功当前等级威力（WGWL[kfid]=get_skill_power），事件「X护体」；主角守方持内功 91 时
##   myrandom(10) / JLSD(0,30)（标准 7 再加一次 JLSD(0,30)）→ LRHT=91（本次受击可触发六如真意）。
##   WTKM 3/4 不触发。返回 {dng: float, lrht91: bool, events: Array}
static func apply_ng_huti(a: Dictionary, d: Dictionary, dng: float, opts: Dictionary = {}) -> Dictionary:
	var base_nh: Dictionary = opts.get("base", {}) if opts.get("base", null) is Dictionary else {}
	var events_nh: Array = []
	var no_res: Dictionary = {"dng": dng, "lrht91": false, "events": events_nh}
	if not is_enemy_hit(a,d,opts):
		return no_res
	var wtkm_nh: int = int(opts.get("wtkm", 0))
	if wtkm_nh == 3 or wtkm_nh == 4:
		return no_res
	# Rogue #16 厄运缠身：10% 几率内功护体失效（src: dream_v2_zh.lua:97034）
	if _rogue_id(d, base_nh, 16) and _roll10(opts.get("rogue16_huti_roll10", -1)) == 4:
		events_nh.append("厄运缠身")
		return no_res
	var rp_nh: Dictionary = _raw_props(d)
	if not (rp_nh.has("武功1") or rp_nh.has("武功2")):
		return no_res
	var pid_nh: int = _unit_pid(d)
	var is_zj_nh: bool = match_zj(pid_nh, base_nh)
	var out_dng: float = dng
	var chosen_ng := 0
	var lrht91: bool = false
	for i_nh in range(1, 13):
		var kfid_nh: int = int(rp_nh.get("武功%d" % i_nh, 0))
		if kfid_nh <= 0 or kfid_nh == 97 or kfid_nh == 133:
			continue
		if _content_wugong_type(kfid_nh) != 12:
			continue
		var mr_ok: bool = passive_myrandom(d, 10, opts)
		if kfid_nh == 91 and is_zj_nh:
			if mr_ok or passive_jlsd(d, 0, 30, base_nh, int(opts.get("lrht_jlsd_roll100", -1))) \
					or (match_bz(pid_nh, 7, base_nh) \
						and passive_jlsd(d, 0, 30, base_nh, int(opts.get("lrht_jlsd2_roll100", -1)))):
				lrht91 = true
			continue
		if not mr_ok:
			continue
		var sk_nh: Dictionary = ContentDB.get_skill(str(kfid_nh))
		var raw_nh := int(rp_nh.get("武功等级%d" % i_nh, 0))
		var wl_nh: int = resolved_skill_power(d, sk_nh, skill_level_of(raw_nh), base_nh, {"raw_kungfulv": raw_nh})
		if out_dng < float(wl_nh):
			out_dng = float(wl_nh)
			chosen_ng = kfid_nh
			events_nh.append("%s护体" % String(sk_nh.get("name", str(kfid_nh))))
	return {"dng": out_dng, "lrht91": lrht91, "events": events_nh, "nght":chosen_ng}


## 108424–108543。主运、已学和三次返老使用独立判定，北冥护体时免内耗。
static func bahuang_shield(a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary) -> int:
	if hurt <= 30 or hurt >= int(d.get("mp",0)) or not is_enemy_hit(a,d,ctx):
		return 0
	var base: Dictionary = ctx.get("base",{})
	var main := passive_curr_ng(d,101,base)
	var known := passive_person_kf(d,101)
	if not main and not known:
		return 0
	var final_stage := match_id(_unit_pid(d),117,base) and int(d.get("htfl_count",0)) == 6
	var proc := int(ctx.get("nght",0)) == 101
	if not proc and main:
		proc = passive_jlsd(d,30,90,base,int(ctx.get("bahuang_main_roll100",-1))) or final_stage
	if not proc and known:
		proc = passive_jlsd(d,30,55,base,int(ctx.get("bahuang_roll100",-1))) or (final_stage and passive_jlsd(d,30,80,base,int(ctx.get("bahuang_final_roll100",-1))))
	if not proc:
		return 0
	var blocked := int(hurt / (3.0 if main else 4.0))
	if bool(ctx.get("commit_hit",false)) and not bool(ctx.get("bmht",false)):
		d.mp = maxi(0, int(d.mp) - 2 * blocked)
	return blocked

const SZB_NAME := ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]

## Round 84：以身化影（ID55）/ 螺旋九影（ID679）受击叠层（src: 105590-105725）
##   守方习得 107：ID55 50%：YYHQ+1（上限 队内 clamp(天书/2+1,0,7)、非队内 4、战号 185/302 为 7），
##   心念一体（XNHYP==攻方）且连击数>1 时再 +1；满 7 → FLHS5（行动后立即再动）「以身化影·N影」；
##   ID679 90%：LXJQ+1（上限 9；JSYX 且 >4 封顶），同样可再 +1；满 9 → FLHS5「螺旋·N影」
static func apply_shadow_stacks(a: Dictionary, d: Dictionary, ctx: Dictionary) -> Dictionary:
	var base_sh: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var pid_a_sh: int = _unit_pid(a)
	var pid_d_sh: int = _unit_pid(d)
	var events_sh: Array = []
	var in_team_sh: bool = bool(d.get("is_party", ctx.get("defender_in_party", String(d.get("team", "")) == "ally")))
	var zddh_sh: int = int(ctx.get("zddh", 0))
	var cap_sh: int = clampi(int(floorf(float(int(base_sh.get("天书数量", 0))) / 2.0)) + 1, 0, 7)
	if not in_team_sh:
		cap_sh = 7 if zddh_sh in [185, 302] else 4
	var actz_sh: int = int(ctx.get("actz", 1))
	var xn_sh: bool = int(ctx.get("xnhyp_pid", a.get("xnhyp", -1))) == pid_a_sh
	if match_id(pid_d_sh, 55, base_sh) and not d.has("yyhq"):
		d["yyhq"] = 1
	if match_id(pid_d_sh, 679, base_sh) and not d.has("lxjq"):
		d["lxjq"] = 1
	if passive_person_kf(d, 107) and match_id(pid_d_sh, 55, base_sh) and _roll10(ctx.get("yshy_roll10", -1)) < 5:
		var yy_sh: int = int(d.get("yyhq", 1))
		if yy_sh <= cap_sh:
			if yy_sh < cap_sh:
				yy_sh += 1
			if xn_sh and actz_sh > 1 and yy_sh < cap_sh:
				yy_sh += 1
		d["yyhq"] = yy_sh
		if yy_sh == 7:
			d["flhs5"] = 1
			d["ryid"] = pid_d_sh
		events_sh.append("以身化影·%s影" % SZB_NAME[clampi(yy_sh, 0, 9)])
	if match_id(pid_d_sh, 679, base_sh) and _roll10(ctx.get("lxjq_roll10", -1)) < 9:
		var lx_sh: int = int(d.get("lxjq", 1))
		if bool(ctx.get("jsyx", a.get("jsyx", false))) and lx_sh > 4:
			return {"events": events_sh}
		if lx_sh <= 9:
			if lx_sh < 9:
				lx_sh += 1
			if xn_sh and _roll10(ctx.get("lxjq_xn_roll10", -1)) < 6 and actz_sh > 1 and lx_sh < 9:
				lx_sh += 1
		d["lxjq"] = lx_sh
		if lx_sh == 9:
			d["flhs5"] = 1
			d["ryid"] = pid_d_sh
		events_sh.append("螺旋·%s影" % SZB_NAME[clampi(lx_sh, 0, 9)])
	return {"events": events_sh}

const JJCD := [0, 3, 3, 3, 3, 3, 5, 6]
const JJZS_NAME := ["", "总诀式", "破掌式", "破指式", "破剑式", "破刀式", "破枪式", "破气式", "破箭式"]
## 招式 → 克制的武功类型（破掌=拳1 / 破指=指2 / 破剑=剑3 / 破刀=刀4 / 破枪=特5）
const JJZS_KIND := [0, 0, 1, 2, 3, 4, 5, 0, 6]


## Round 91：KFZS 招式选择（src: CC.KFZS 表 58082-58138 / KFZSNEED 188580-188627 / KFZS 188628-188800 /
##   refw 单机可达调用点 182238-182498）
##   表项字段：[1]名称 [2]描述 [3]需求标记(nil/1) [4]气攻 [5]m1 [6]m2 [7]a1 [8]a2 [9]a3 [10]a4 [11]a5
##   原版仅武功 10 / 18 / 40 / 102 有表（KFZSNEED 的 108 分支无表，属死分支）。
##   表中 nil 字段不覆盖 refw 基础值；仅武功 10 两招带范围字段：
##     庖丁解牛 m1=0 m2=6 a1=a2=a3=3（7x7 矩形）、隔山打牛 m1=0 m2=7 a1=a2=a3=0（单格）。
##   招式选择结果写 WAR.TSZS（引擎键 tszs），供太玄 102 / 金蛇 40 / 弹指 18 等既有消费端使用。
const KFZS_TABLE := {
	10: [
		{"zs": 1, "name": "庖丁解牛", "desc": "庖丁解牛 游刃有余", "need": 0, "ang": 1200, "m1": 0, "m2": 6, "a1": 3, "a2": 3, "a3": 3},
		{"zs": 2, "name": "隔山打牛", "desc": "有种你就给我站一排", "need": 0, "ang": 1200, "m1": 0, "m2": 7, "a1": 0, "a2": 0, "a3": 0},
	],
	18: [
		{"zs": 1, "name": "弹指神通", "desc": "两手空空 弹指甲么", "need": 0, "ang": 1200},
		{"zs": 2, "name": "弹指神通·石", "desc": "飞箭如蝗 无影神石", "need": 1, "ang": 1200},
	],
	40: [
		{"zs": 1, "name": "金蛇剑法", "desc": "这把剑好怪", "need": 0, "ang": 1200},
		{"zs": 2, "name": "金蛇剑法·锥", "desc": "剑中藏锥", "need": 1, "ang": 1200},
	],
	102: [
		{"zs": 1, "name": "太玄神功·拳", "desc": "赵客缦胡缨 吴钩霜雪明", "need": 0, "ang": 1200},
		{"zs": 2, "name": "太玄神功·指", "desc": "银鞍照白马 飒沓如流星", "need": 0, "ang": 1200},
		{"zs": 3, "name": "太玄神功·剑", "desc": "三杯吐然诺 五岳倒为轻", "need": 0, "ang": 1200},
		{"zs": 4, "name": "太玄神功·刀", "desc": "纵死侠骨香 不惭世上英", "need": 0, "ang": 1200},
		{"zs": 5, "name": "太玄神功·奇", "desc": "谁能书阁下 白首太玄经", "need": 0, "ang": 1200},
		{"zs": 6, "name": "十步杀一人", "desc": "十步杀一人 千里不留行", "need": 1, "ang": 1200},
	],
}

## 原版 100230–100299。内功按段决定兵器类别，十步一杀取最高系数，同值优先拳。
static func inner_attack_kind(u: Dictionary, sid: int, base: Dictionary, fallback: int, counter := false) -> int:
	if sid == 102:
		var form := 0 if counter else int(u.get("tszs", 0))
		if form >= 1 and form <= 5:
			return form
		if int(u.get("sbys", 0)) == 1:
			var vals := [true_qz(u, base), true_zf(u, base), true_yj(u, base), true_sd(u, base), _ws_true_ts(u, base)]
			return vals.find(vals.max()) + 1
	return clampi(fallback, 1, 5)

## 135051–135253。隔山打牛找正后、左后、右后，逐排沿同一方向延伸。按格去重，避免分叉汇合重复结算。
static func gsdn_rows(origin: Vector2i, center: Vector2i, facing: int, units: Array) -> Dictionary:
	var occupied := {}
	for u in units:
		if bool(u.get("alive", false)) and u.cell != origin:
			occupied[u.cell] = true
	var rows := {}
	if not occupied.has(center):
		return rows
	var step: Vector2i = [Vector2i.UP, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN][facing]
	var side := Vector2i(-step.y, step.x)
	var pending: Array[Vector2i] = [center]
	var depth := 0
	rows[center] = 0
	for cell in pending:
		for delta in [step, step + side, step - side]:
			var next: Vector2i = cell + delta
			if occupied.has(next) and not rows.has(next):
				rows[next] = int(rows[cell]) + 1
				depth = maxi(depth, int(rows[next]))
				pending.append(next)
	if depth == 0:
		return {}
	rows[center] = -depth
	return rows

static func baihua_move(u: Dictionary, base: Dictionary, roll := -1) -> Dictionary:
	var pid := _unit_pid(u)
	if int(u.get("skill_id", 0)) != 10 or not match_id(pid, 75, base):
		return {}
	var fists := 0
	for k in [1, 6, 10, 15, 16, 23, 109, 165]:
		fists += int(passive_person_kf(u, k))
	if int(u.get("tszs", 0)) == 2 and match_zj(pid, base):
		return {"chain":true, "burst":false, "ang":fists * 100}
	# 135089–135101：熟练拳种气攻不依赖极意；触发极意另加1000。
	if int(u.get("rage", 0)) >= RAGE_MAX or passive_jlsd(u, 10, 40 + fists * 5, base, roll):
		return {"chain":false, "burst":true, "ang":fists * 100 + 1000}
	return {"chain":false, "burst":false, "ang":fists * 100}

## 取 KFZS 表项（zs 越界返回空字典）
static func kfzs_entry(sk_id: int, zs: int) -> Dictionary:
	if not KFZS_TABLE.has(sk_id):
		return {}
	var arr_v: Variant = KFZS_TABLE.get(sk_id, [])
	var arr: Array = arr_v as Array if arr_v is Array else []
	for e in arr:
		if int((e as Dictionary).get("zs", 0)) == zs:
			return e as Dictionary
	return {}

## KFZSNEED(id, wugongid, flag)（src: 188580-188627）；flag 为 nil（引擎 0）时恒真
static func kfzs_need(pid: int, sk_id: int, need: int, base: Dictionary = {}) -> bool:
	if need == 0:
		return true
	if sk_id == 18:
		return need == 1 and _base_has_item(base, 28)
	if sk_id == 40:
		return need == 1 and _base_has_item(base, 30) and match_id(pid, 669, base)
	if sk_id == 108:
		return need == 1 and match_zj(pid, base)
	if sk_id == 102:
		return need == 1 and match_zj(pid, base) and (match_id(pid, 38, base) or match_id(pid, 680, base))
	return false

## refw 单机可达门控（src: 182238-182498）：inteam ∧ AutoFight==0 ∧ DZXY==0 ∧ 我方 ∧ inteam1
##   武功 10：match_ID_awakened(pid,75,1) ∧ match_ZJ；武功 102：武功等级 ≥990（level_2==11）∧（ID38 ∨ ID680）
##   武功 18：inbag(28)；武功 40：inbag(30) ∧ ID669
##   引擎口径：inteam/inteam1/我方 → 单位为我方参战单位（is_party）；AutoFight → 场景 AI 控制。
static func kfzs_menu_gate(a: Dictionary, sk_id: int, base: Dictionary = {}, opts: Dictionary = {}) -> bool:
	if a.is_empty() or not KFZS_TABLE.has(sk_id):
		return false
	if not bool(a.get("is_party", String(a.get("team", "")) == "ally")):
		return false
	if int(opts.get("auto_fight", a.get("auto_fight", 0))) != 0:
		return false
	if int(opts.get("dzxy", a.get("dzxy", 0))) != 0:
		return false
	var pid_kf: int = _unit_pid(a)
	if sk_id == 10:
		return match_id_awakened(pid_kf, 75, 1, base, _personal_awakening(a)) and match_zj(pid_kf, base)
	if sk_id == 102:
		if int(a.get("skill_raw_level", 0)) < 990 and int(a.get("skill_level", 1)) < 11:
			return false
		return match_id(pid_kf, 38, base) or match_id(pid_kf, 680, base)
	if sk_id == 18:
		return _base_has_item(base, 28)
	if sk_id == 40:
		return _base_has_item(base, 30) and match_id(pid_kf, 669, base)
	return false

## KFZS 可选招式列表（原版 zs 只收集 KFZSNEED 为真的项；不可用项不显示）
static func kfzs_list(a: Dictionary, sk_id: int, base: Dictionary = {}, opts: Dictionary = {}) -> Array:
	var out_kf: Array = []
	if not kfzs_menu_gate(a, sk_id, base, opts):
		return out_kf
	var pid_kl: int = _unit_pid(a)
	var arr_kl_v: Variant = KFZS_TABLE.get(sk_id, [])
	var arr_kl: Array = arr_kl_v as Array if arr_kl_v is Array else []
	for e_kl in arr_kl:
		var ed_kl: Dictionary = e_kl as Dictionary
		if kfzs_need(pid_kl, sk_id, int(ed_kl.get("need", 0)), base):
			out_kf.append(ed_kl.duplicate())
	return out_kf

## 选定招式：写 a["tszs"] 与 a["kfzs_sel"]；返回 {ok, zs, name, ang, m1, m2, a1..a5, reason}
static func apply_kfzs_select(a: Dictionary, sk_id: int, zs: int, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var lst_ks: Array = kfzs_list(a, sk_id, base, opts)
	if lst_ks.is_empty():
		return {"ok": false, "zs": 0, "name": "", "reason": "无招式可选"}
	for e_ks in lst_ks:
		var ed_ks: Dictionary = e_ks as Dictionary
		if int(ed_ks.get("zs", 0)) == zs:
			a["tszs"] = zs
			a["kfzs_sel"] = ed_ks.duplicate()
			return {
				"ok": true, "zs": zs, "name": String(ed_ks.get("name", "")), "ang": int(ed_ks.get("ang", 0)),
				"m1": ed_ks.get("m1", null), "m2": ed_ks.get("m2", null),
				"a1": ed_ks.get("a1", null), "a2": ed_ks.get("a2", null), "a3": ed_ks.get("a3", null),
				"a4": ed_ks.get("a4", null), "a5": ed_ks.get("a5", null), "reason": "",
			}
	return {"ok": false, "zs": 0, "name": "", "reason": "无此招式"}

## ===================== Round 92：内讧 / 逆转乾坤（NZQK）=====================
## src: dream_v2_zh.lua role_mid 40528-40554 / CheckNZQK 166958-166988 / SetNZQK 166989-168345
##   · role_mid(pid)：单机只有主角 pid==0（CC.NetZJID 为网络席位，单机不可达）；
##     条件 = 「斗转逆转」==1 且 50 < 资质 < 80。
##   · CheckNZQK：遍历 WAR.AttList（目标格范围内全部单位，含同阵营）；
##     条件 = WAR.QKID == -1 ∧ role_mid(eid) ∧ 与攻方不同阵营 ∧ WAR.LDJX == 0；
##     chance = 40 + 天书数量 + 截断(实战×0.02)，至尊==1 +5、match_ID(eid,9) +10、WAR.LQZ[eid]==100 +10；
##     math.random(100) < chance → WAR.QKID = eid 并 break；末尾 WAR.AttList = {}。
##   · SetNZQK 单机分支（CC.NetBattle == 0）：
##     13 个可选格 = 以目标格为中心的 5×5 内 3×3 全开 + 四正各外延 1 格（167009-167024）；
##     AutoFight==0 且 内力 < 100 → NZQK=1、NZFT=QKID（167058-167078）；ESC / 右键 → 同上（167859-167898）；
##     回车确认门控（167899-167925）：选中格落在攻方自身格时，须 攻击范围 ~= 1 或 武功类型 == 5
##       或（ID680+武功28+HJFW==1）才可确认；
##     结算（167639-167672）：选中格 == 原目标格 → NZQK=1、NZFT=QKID；否则 内力-100、NZQK=2、
##       PZID=QKID、QKJQ=QKJQ+1（上限 7，ID9 至少 3）、NZQKX/Y=选中格。
##   · 段重定向（125451-125464）：ACT==1 仍打原目标格；ACT>1 且 NZQK==2 改用 NZQKX/Y。
##   · 内讧（137526-137551）：NZQK > 0 且非 WAR.WGZH 时，攻击范围内的同阵营单位同样结算伤害。
##   · 消费：49115 集气 +9×QKJQ；101591 气攻 ang += 截断(ang×0.05×QKJQ)（非 LDJX/TSFJ）；
##           99989/105782/105910 QKJQ==7 → 4（引擎已有 apply_xxx_qkjq_break）；
##           124890-124897 特效文字「逆转乾坤·挪移」。
##   · 复位：116082-116088（开战）、136784-136787（行动结束，WAR.LDJX==0 时）。
## 未实现（见 docs/notes-unwired-backlog.md）：
##   · SetNZQK 的 elseif inteam1(WAR.QKID) 网络分支（CC.NetBattle ~= 0，单机不可达）；
##   · AutoFight ~= 0 的单机分支：原版 if AutoFight==0 … elseif CC.NetBattle==1 … 两支皆不命中，
##     while true 死循环 —— 引擎按「不触发」处理；
##   · 137540-137542 WAR.WS==0 同阵营分支及其它特殊状态见待办。
const NZQK_NEILI_COST := 100
const NZQK_QKJQ_MAX := 7

## 107231-107524。只结算逆转乾坤留在原格的 NZFT，普通乾坤大挪移不走这里。
## 此时 NZQK=1，IsEnemy 允许同阵营误伤，反弹候选始终是守方对面的存活单位。
static func apply_nzft(a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary) -> Dictionary:
	var pid := _unit_pid(d)
	if pid < 0 or int(ctx.get("nzft", -1)) != pid or int(ctx.get("nzqk", 0)) != 1 \
			or hurt <= 30.0 or bool(ctx.get("is_counter", false)) or not bool(d.get("alive", false)):
		return {}
	var base: Dictionary = ctx.get("base", {})
	var attacker := _unit_pid(a)
	var double := match_id(pid, 9, base)
	if double and match_id(attacker, 629, base):
		return {}
	# 128199-128239：只有正反两仪合击才产生 QKWX，单独使用同一武功仍可反弹。
	if bool(ctx.get("qkwx", false)):
		return {}
	if bool(ctx.get("wgzh", false)):
		var skill: Dictionary = ctx.get("skill_dict", {})
		var sid := int(skill.get("id", 0))
		if (sid == 60 and (match_id(attacker, 107, base) or match_id(attacker, 108, base))) \
				or (sid == 37 and (match_id(attacker, 7, base) or match_id(attacker, 166, base))):
			return {}
	var candidates: Array[Dictionary] = []
	for u in ctx.get("units", []):
		if u is Dictionary and u.get("team") != d.get("team") and bool(u.get("alive", false)) and int(u.get("hp", 0)) > 0:
			candidates.append(u)
	if candidates.is_empty():
		return {}
	var main_ng := passive_curr_ng(d, 97, base)
	var amount := int(hurt * (0.45 if double else (0.4 if main_ng else 0.3)))
	var retained := int(hurt * (0.55 if double else (0.65 if main_ng else 0.75)))
	var war := int(ctx.get("zddh", -1))
	var rolls: Dictionary = ctx.get("nzft_rolls", {})
	if not double and war != 22 and (_pid_in_list(attacker, [5, 27, 50, 114, 596, 679, 680], base) \
			or (war != 324 and match_id(attacker, 624, base))):
		amount = _roll_n(rolls.get("limit"), 9)
	# 原版两次独立抽取，同一对象只扣一次。首个目标加 Rnd(3)，再按难度截断。
	var first := _roll_n(rolls.get("first"), candidates.size()) - 1
	var second := _roll_n(rolls.get("second"), candidates.size()) - 1
	var diff := int(ctx.get("difficulty", base.get("难度", 1)))
	var mult := 0.6 if diff == 7 else (0.7 if diff == 6 else (0.8 if diff in [3, 4, 5] else 1.0))
	var hits: Array[Dictionary] = []
	for n in range(2 if double and first != second else 1):
		var victim := candidates[first if n == 0 else second]
		var damage := int((amount + (_roll_n(rolls.get("bonus"), 3) - 1 if n == 0 else 0)) * mult)
		var old_hp := int(victim["hp"])
		victim["hp"] = maxi(1, old_hp - damage)
		var old_seal := int(victim.get("seal_deg", 0))
		# 107450-107460 / 107492-107499：保命时才加封穴；仅第一目标判逆运免疫。
		if old_hp <= damage and (n == 1 or not passive_curr_ng(victim, 104, base)):
			var seal := (8 if n == 0 else 5) + _roll_n(rolls.get("seal%d" % n), 3) - 1
			victim["seal_deg"] = mini(50, old_seal + seal)
		hits.append({"pid": _unit_pid(victim), "cell": victim.get("cell", Vector2i.ZERO),
			"damage": old_hp - int(victim["hp"]), "seal": int(victim.get("seal_deg", 0)) - old_seal})
	return {"hurt": retained, "hits": hits}

## 107526–107603。乾坤已反弹则不再触发，九阳只反震攻击者，不减免本次伤害。
static func nine_yang_reflect(a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary) -> Dictionary:
	var base: Dictionary = ctx.get("base", {})
	if hurt <= 10 or not match_id(_unit_pid(d), 9, base) or match_id(_unit_pid(a), 629, base):
		return {}
	if not is_enemy_hit(a, d, ctx) or int(a.get("hp", 0)) <= 0 or _roll10(ctx.get("jy_reflect_roll10", -1)) >= 6:
		return {}
	var diff := int(ctx.get("difficulty", base.get("难度", 1)))
	var scale := 0.6 if diff == 7 else (0.7 if diff == 6 else (0.8 if diff in [3,4,5] else 1.0))
	var damage := int(int(hurt * 0.2) * scale)
	var old_hp := int(a.hp)
	var old_seal := int(a.get("seal_deg", 0))
	a.hp = maxi(1, old_hp - damage)
	if old_hp <= damage:
		a.seal_deg = mini(50, old_seal + 7 + _roll_n(ctx.get("jy_reflect_seal"), 3))
	return {"hurt":hurt, "name":"九阳神功反震", "hits":[{"pid":_unit_pid(a), "cell":a.get("cell", Vector2i.ZERO),
			"damage":old_hp - int(a.hp), "seal":int(a.get("seal_deg", 0)) - old_seal}]}

## 乾坤状态字典（对应原版 WAR.QKID / NZQK / NZFT / PZID / NZQKX / NZQKY）
static func nzqk_new_state() -> Dictionary:
	return {"qkid": -1, "nzqk": 0, "nzft": -1, "pzid": -1, "nzqkx": 0, "nzqky": 0}

## 行动结束复位（136784-136787）；开战复位见 116082-116088（等价 nzqk_new_state）
static func nzqk_reset(state: Dictionary) -> void:
	if state.is_empty():
		return
	state["nzqk"] = 0
	state["nzft"] = -1
	state["qkid"] = -1
	state["pzid"] = -1
	# 原版 136784-136787 不清 NZQKX/Y（SetNZQK 166990-166991 入口已清），此处一并归零保持幂等
	state["nzqkx"] = 0
	state["nzqky"] = 0

## role_mid（40528-40554）：单机只有主角 pid==0；「斗转逆转」==1 且 50 < 资质 < 80
static func role_mid(u: Dictionary, base: Dictionary = {}) -> bool:
	if u.is_empty():
		return false
	if _unit_pid(u) != 0:
		return false
	var rp_rm: Dictionary = _raw_props(u)
	if int(rp_rm.get("斗转逆转", u.get("dz_nz", 0))) != 1:
		return false
	var zizhi_rm: int = int(rp_rm.get("资质", u.get("talent", 0)))
	return zizhi_rm > 50 and zizhi_rm < 80

## SetNZQK 可选格（167009-167024）：目标格 5×5 内 3×3 全开 + 四正各外延 1 格 = 13 格；越界丢弃
static func nzqk_cells(target_cell: Vector2i, width: int = 64, height: int = 64) -> Array[Vector2i]:
	var out_nc: Array[Vector2i] = []
	var min_x: int = target_cell.x - 2
	var min_y: int = target_cell.y - 2
	var max_x: int = target_cell.x + 2
	var max_y: int = target_cell.y + 2
	for i_nc in range(min_x + 1, max_x):
		for j_nc in range(min_y + 1, max_y):
			var c_in: Vector2i = Vector2i(i_nc, j_nc)
			if c_in.x >= 0 and c_in.y >= 0 and c_in.x < width and c_in.y < height:
				out_nc.append(c_in)
	var arm_nc: Array[Vector2i] = [Vector2i(min_x, target_cell.y), Vector2i(max_x, target_cell.y), Vector2i(target_cell.x, min_y), Vector2i(target_cell.x, max_y)]
	for c_out in arm_nc:
		if c_out.x >= 0 and c_out.y >= 0 and c_out.x < width and c_out.y < height:
			out_nc.append(c_out)
	return out_nc

## CheckNZQK（166958-166988）：返回命中的乾坤单位（未命中返回 {}）
## opts: ldjx(0/1)、qkid(已有 QKID，缺省 -1)、nzqk_roll100(1..100 确定性覆盖)
static func check_nzqk(att_list: Array, attacker: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	if attacker.is_empty() or att_list.is_empty():
		return {}
	if int(opts.get("ldjx", attacker.get("ldjx", 0))) != 0:
		return {}
	if int(opts.get("qkid", -1)) != -1:
		return {}
	var atk_team_nq: String = String(attacker.get("team", ""))
	for e_v in att_list:
		if not (e_v is Dictionary):
			continue
		var e_nq: Dictionary = e_v as Dictionary
		if not role_mid(e_nq, base):
			continue
		if String(e_nq.get("team", "")) == atk_team_nq:
			continue
		var sz_nq: int = int(_unit_person_dict(e_nq).get("实战", 0))
		var chance_nq: int = 40 + int(base.get("天书数量", 0)) + int(floorf(float(sz_nq) * 0.02))
		if int(base.get("至尊", 0)) == 1:
			chance_nq += 5
		if match_id(_unit_pid(e_nq), 9, base):
			chance_nq += 10
		if int(e_nq.get("lqz", 100 if int(e_nq.get("rage", 0)) >= RAGE_MAX else 0)) == 100:
			chance_nq += 10
		var roll_nq: int = int(opts.get("nzqk_roll100", -1))
		if roll_nq < 1 or roll_nq > 100:
			roll_nq = randi_range(1, 100)
		if roll_nq < chance_nq:
			return e_nq
	return {}

## SetNZQK 入口门控：AutoFight ~= 0 时原版单机分支死循环（167058 / 167957 两支皆不命中）→ 引擎不触发
static func nzqk_menu_gate(qk_unit: Dictionary, opts: Dictionary = {}) -> bool:
	if qk_unit.is_empty():
		return false
	if int(opts.get("auto_fight", 0)) != 0:
		return false
	return bool(qk_unit.get("alive", false))

## 内力 < 100 → 直接 NZQK=1、NZFT=QKID，不挪移不扣内力（167058-167078）
static func nzqk_force_stay(qk_unit: Dictionary) -> bool:
	return int(qk_unit.get("mp", 0)) < NZQK_NEILI_COST

## 回车确认门控（167899-167925）：选中格落在攻方自身格时须满足
##   攻击范围 ~= 1 或 武功类型 == 5 或（ID680 + 武功 28 + HJFW==1）才可确认。
##   ID20 集齐五岳剑法且本次出武功 32 时也允许选中攻方。
static func nzqk_confirm_ok(sel_cell: Vector2i, attacker: Dictionary, skill_dict: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> bool:
	if attacker.is_empty():
		return false
	var a_cell_nc: Variant = attacker.get("cell", null)
	if not (a_cell_nc is Vector2i):
		return true
	if (a_cell_nc as Vector2i) != sel_cell:
		return true
	if skill_jy_int(skill_dict, "攻击范围", 0) != 1:
		return true
	if skill_jy_int(skill_dict, "武功类型", 0) == 5:
		return true
	var hjfw_ok_nc: bool = match_id(_unit_pid(attacker), 680, base) and int(skill_dict.get("id", 0)) == 28 and int(opts.get("hjfw", attacker.get("hjfw", 0))) == 1
	if hjfw_ok_nc or (match_id(_unit_pid(attacker), 20, base) and int(skill_dict.get("id", 0)) == 32 and wuyue_jf(attacker)):
		return true
	return false

## SetNZQK 结算（167639-167672）：返回 {moved, nzqk, cost}
static func apply_nzqk_select(state: Dictionary, qk_unit: Dictionary, target_cell: Vector2i, sel_cell: Vector2i, base: Dictionary = {}) -> Dictionary:
	var qkid_as: int = int(state.get("qkid", -1))
	if qkid_as < 0 or qk_unit.is_empty():
		return {"moved": false, "nzqk": int(state.get("nzqk", 0)), "cost": 0}
	if sel_cell == target_cell:
		state["nzqk"] = 1
		state["nzft"] = qkid_as
		state["nzqkx"] = 0
		state["nzqky"] = 0
		return {"moved": false, "nzqk": 1, "cost": 0}
	state["nzqk"] = 2
	state["pzid"] = qkid_as
	state["nzft"] = -1
	state["nzqkx"] = sel_cell.x
	state["nzqky"] = sel_cell.y
	qk_unit["mp"] = int(qk_unit.get("mp", 0)) - NZQK_NEILI_COST
	nil_add_set(qk_unit, "qkjq", 1, NZQK_QKJQ_MAX)
	if match_id(qkid_as, 9, base) and int(qk_unit.get("qkjq", 0)) < 3:
		qk_unit["qkjq"] = 3
	return {"moved": true, "nzqk": 2, "cost": NZQK_NEILI_COST}

## 123036、123533、123878 等均写 fightnum=2，124470 可升为三段。
## 124632 移星换斗在以上判定结束后再加一次，不与前述二连互相覆盖。
static func followup_count(qk_hits: int, gate: bool, zylj: bool, gold_blade: bool, music: bool, savedz: int) -> int:
	var normal_hits := maxi(qk_hits, 2 if gate or zylj or gold_blade or music else 1)
	return normal_hits - 1 + maxi(0, savedz)


## 122913–122953、124440–124470。普通判定只掷一次。乾坤聚气沿用同一掷值判断第三击资格。
static func qkjq_hits(layers: int, rate: int, first := -1, third := -1, overflow := -1, paired := false) -> int:
	var roll := _roll_n(first, 100)
	if roll > rate:
		return 1
	if layers > 0:
		if rate > 100 and (_roll_n(overflow, 100) <= rate - 100 or paired):
			return 3
		if roll <= rate - 9 * layers and _roll_n(third, 100) < 9 * layers:
			return 3
	return 2


## WeatherKF（51988–52026、57448）。没有天气的普通战役传 -1。
static func _combo_weather(sid: int, weather: int) -> int:
	if weather == 0 and sid in [158,115,39,61,76]:
		return 1
	if weather in [1,5,6,7] and sid in [7,118,36,57,70]:
		return 2
	if weather in [2,5,8,9] and sid in [12,121,35,63,74]:
		return 3
	if weather in [3,6,8,10] and sid in [172,159,34,55,69]:
		return 4
	if weather in [4,7,9,10] and sid in [15,127,129,51,71]:
		return 5
	return 0


## 122955–123145。标准主角本系武功判定失败会继续检查下一档，每档独立 JLSD。
static func _skill_combo(a: Dictionary, skill: Dictionary, base: Dictionary, weather: int) -> bool:
	var sid := int(a.get("skill_id", skill.get("id", 0)))
	var pid := _unit_pid(a)
	var bonus_roll := int(a.get("combo_bonus_roll100_override", -1))
	var frequent := sid in [1,2,7,29,34,37,55,57,70,77,115,119,172]
	var weather_type := _combo_weather(sid, weather)
	if weather_type == 2 and _roll_n(a.get("combo_weather_roll100_override"), 100) <= 20:
		return true
	if weather_type > 0 or (sid == 181 and weather in [4,7,9,10] and match_id(pid,151,base)):
		if passive_jlsd(a,25,45,base,bonus_roll):
			return true
	elif frequent and passive_jlsd(a,25,75,base,bonus_roll):
		return true
	if sid == 169 and match_id(pid,152,base) and passive_jlsd(a,25,75,base,bonus_roll):
		return true
	var kind := skill_jy_int(skill,"武功类型")
	if frequent or not ((kind in [1,2,3,4,5] and match_bz(pid,kind,base)) or (sid == 49 and match_bz(pid,3,base))):
		return false
	var power := resolved_skill_power(a, skill, int(a.get("skill_level",1)), base, {"weather": weather})
	for tier in [[300,80],[500,70],[700,60],[1000,45]]:
		if power <= int(tier[0]) and passive_jlsd(a,30,int(tier[1]),base,bonus_roll):
			return true
	return passive_jlsd(a,30,40,base,bonus_roll)


# 123146–123207。萧峰在非我方出招时内力保底四分之一，预览不执行。
static func prepare_xiaofeng_mp(a: Dictionary, base: Dictionary) -> void:
	if not is_wofang(a) and match_id(_unit_pid(a), 50, base):
		a["mp"] = maxi(int(a.get("mp", 0)), int(int(a.get("mp_max", 0)) / 4.0))

## 122913–124544。一次出招共用段数，基础判定与武功、内外组合、天赋外功均置二连。
static func ordinary_combo_hits(a: Dictionary, units: Array, base: Dictionary = {}, opts: Dictionary = {}) -> int:
	var sid := int(a.get("skill_id", 0))
	if sid <= 0:
		return 1
	var pid := _unit_pid(a)
	var rate := person_lj(a,base) + int(gf_partner_rates(a,units,base).combo)
	var first := int(a.get("combo_roll100_override", a.get("qkjq_first_override",-1)))
	var paired := nwzhwg_ok(a, sid, base, opts)
	var hits := qkjq_hits(int(a.get("qkjq",0)), rate, first, int(a.get("qkjq_third_override",-1)),
		int(a.get("qkjq_overflow_override",-1)), paired)
	var bonus_roll := int(a.get("combo_bonus_roll100_override",-1))
	if hits < 2 and _skill_combo(a, a.get("skill_dict",{}), base, int(opts.get("weather",base.get("天气",-1)))):
		hits = 2
	var rate_rules: GDScript = load("res://scripts/battle/battle_rules.gd")
	hits = TalentRates.special_combo_hits(a, hits, base, opts, rate_rules)
	if hits < 2 and ((sid >= 30 and sid <= 34) or match_id(pid,682,base)) and wuyue_jf(a):
		if passive_jlsd(a,30,50,base,bonus_roll) or (match_zj(pid,base) and passive_jlsd(a,0,12,base,bonus_roll)):
			hits = 2
	if hits < 2 and (paired or (given_wg(a,sid) and _roll_n(a.get("combo_talent_roll3_override"),3) == 1)):
		hits = 2
	hits = TalentRates.late_combo_hits(a, hits, base, opts, rate_rules)
	if sid == 25:
		var dark: Dictionary = opts.get("dark_palm", {})
		if int(dark.get("hits", 0)) > 0: hits = int(dark.hits)
	if int(opts.get("dzxy",0)) == 1 and not match_id(pid,113,base):
		hits = 2 if paired and match_zj(pid,base) and passive_curr_ng(a,98,base) else 1
	if hits < 2 and match_zj(pid,base) and int(base.get("至尊",0)) == 1 and _roll_n(a.get("combo_supreme_roll10_override"),10) < 5:
		hits = 2
	if CheatSystemScript.is_flag("always_crit_combo") and String(a.get("team", "")) == "ally":
		hits = maxi(2, hits)
	return hits


## 124571–124624。心念合一或进趋如风在基础段数上加一，两者互斥。
static func combo_addition(a: Dictionary, base: Dictionary = {}, counter := false) -> String:
	var pid := _unit_pid(a)
	if pid >= 0 and int(a.get("xnhyp",-1)) == pid:
		return "心念合一"
	if not passive_curr_ng(a,132,base):
		return ""
	var chance := int(base.get("天书数量",0))
	if int(a.get("rage",0)) >= RAGE_MAX and match_zj(pid,base):
		chance += clampi(int(_raw_props(a).get("实战",0)) / 20,0,35)
	if _pid_in_list(pid,[58,59,161,607],base):
		chance += 10
	if counter:
		chance = int(chance / 2)
	return "进趋如风" if passive_jlsd(a,0,chance,base,int(a.get("combo_wind_roll100_override",-1))) else ""


## 173403-173506：战斗集气已经使用原版 -500..1000 尺度。只在受击扣集气后判底，
## 不让同寿、慧心等自行设置 -500 的指令触发先天一气。
static func xtls_after_push(a: Dictionary, d: Dictionary, base: Dictionary = {}) -> bool:
	if not bool(d.get("alive", false)) or float(d.get("atb", 0.0)) > -500.0:
		return false
	var pid := _unit_pid(d)
	var wcy := match_id(pid, 129, base)
	if not wcy and not passive_curr_ng(d, 100, base):
		return false
	# SQDD（136002）及 ZYYY（126409-126420）屏蔽反冲。
	if int(a.get("sqdd", 0)) != 0 or int(a.get("zyyy", 0)) != 0 \
			or match_id(_unit_pid(a), 607, base) or passive_curr_ng(a, 132, base):
		return false
	var clear_seal := passive_person_kf(d, 107) and passive_true_nl(d, 0, base)
	d["seal_deg"] = 0 if clear_seal else int(float(d.get("seal_deg", 0)) * 0.5)
	d["hurt_deg"] = 0
	nil_add_set(d, "xtls", 1, 5 if wcy else (4 if match_id(pid, 65, base) else 3))
	d["atb"] = 400.0 + int(d["xtls"]) * 100.0
	return true

## 99086-99122 / 102004-102042：阴内兼修九阴者移到后段计算，两段互斥。
static func xtls_damage(a: Dictionary, d: Dictionary, hurt: float, base: Dictionary, late: bool, commit: bool) -> float:
	var attack := int(a.get("xtls", 0))
	var defense := int(d.get("xtls", 0))
	if attack > 0 and late == (passive_person_kf(a, 107) and passive_true_nl(a, 0, base)):
		hurt += int(hurt * attack / 10.0)
		if commit and not a.has("xtlsql"):
			a["xtlsql"] = 1
	if defense > 0 and late == (passive_person_kf(d, 107) and passive_true_nl(d, 0, base)):
		hurt -= int(hurt * defense / 10.0)
	return hurt

## 五气朝元（124173-124195、125304-125326、136906-136938）。
static func xtls_five(a: Dictionary, base: Dictionary = {}) -> bool:
	return int(a.get("xtls", 0)) == 5 and match_id(_unit_pid(a), 129, base) \
			and int(a.get("skill_id", 0)) in [39, 17, 158]

static func xtls_finish_attack(a: Dictionary, base: Dictionary = {}) -> void:
	if xtls_five(a, base):
		a["xtls"] = 4
		a["xtlsql"] = 2

## 136779-136782：挪移者等自己行动结束才回气、减层；取消或留在原处不消耗。
static func xtls_mark_redirect(state: Dictionary, units: Array) -> void:
	var pid := int(state.get("qkid", -1))
	if pid < 0 or int(state.get("nzqk", 0)) != 2:
		return
	for u in units:
		if _unit_pid(u) == pid and int(u.get("xtls", 0)) > 0:
			u["xtlsql"] = 1
			return

## 160044-160062：同一行动多段、多目标仅回气并扣层一次。五气朝元已在攻击结束时扣层。
# 160190–160196。集气速度的持续扣减只保留至下次行动末。
static func finish_hzjh(u: Dictionary) -> int:
	var n := clampi(int(u.get("hzjh",0)),0,3)
	u.erase("hzjh")
	return n*100

static func xtls_finish_action(u: Dictionary) -> int:
	var mode := int(u.get("xtlsql", 0))
	if mode <= 0:
		return 0
	u.erase("xtlsql")
	var layers := int(u.get("xtls", 0))
	if mode == 1:
		nil_add_set(u, "xtls", -1, 5)
	return layers * 100

## 乾坤聚气集气加成（49114-49118）：+ 9 × QKJQ
static func qkjq_speed_bonus(qkjq: int) -> int:
	return 9 * maxi(0, qkjq)

## 乾坤聚气气攻加成（101579-101591）：ang += 截断(ang × 0.05 × QKJQ)，LDJX==1 或 TSFJ 时不加
static func qkjq_ang_bonus(ang: float, qkjq: int, ldjx: bool = false, tsfj: bool = false) -> float:
	if qkjq <= 0 or ldjx or tsfj:
		return ang
	return ang + float(int(ang * 0.05 * float(qkjq)))

## Round 84：独孤九剑招式（JiuJianZhaoShi，src: 187961-188210）
##   使用者：ID596 / ID35 / 标准3；破箭式仅 ID35（含畅想35）且习得 47 二级（等级 902/992）
##   冷却表 JJLQ 缺省 {0,3,3,3,3,3,5,6}；冷却中的招式不可选。返回 [{zs,name,m1,m2,a1..a4,usable}]
static func jianzhao_cooldowns(a: Dictionary) -> Array:
	var jq_v: Variant = a.get("jjlq", null)
	if jq_v is Array and (jq_v as Array).size() >= 8:
		return jq_v as Array
	var jq: Array = [0, 3, 3, 3, 3, 3, 5, 6]
	a["jjlq"] = jq
	return jq

## 100626–100631、159207–159249、162989–163006：真髓令狐冲在指定战受十次神射后，于下一次本人行动领悟破箭式。
static func record_arrow_stance_hit(unit: Dictionary, skill_id: int, war_id: int, base: Dictionary) -> void:
	if skill_id == 171 and war_id in [284, 296] and _unit_pid(unit) == 0 and int(base.get("畅想", -1)) == 35:
		unit["sscx"] = mini(10, int(unit.get("sscx", 0)) + 1)

static func learn_arrow_stance(unit: Dictionary, ctx: Variant, war_id: int) -> Array[int]:
	var slots: Array[int] = []
	if ctx == null or war_id not in [284, 296] or int(ctx.base.get("畅想", -1)) != 35 \
			or _unit_pid(unit) != 0 or int(unit.get("sscx", 0)) != 10 or not passive_person_kf(unit, 47, 1):
		return slots
	var rp := _raw_props(unit)
	for slot in range(1, 13):
		if int(rp.get("武功%d" % slot, 0)) != 47:
			continue
		var level_key := "武功等级%d" % slot
		rp[level_key] = 992
		ctx.set_attrib(0, level_key, 992)
		slots.append(slot)
	jianzhao_cooldowns(unit)[7] = 0
	if ctx.things.has(116):
		ctx.things[116]["未知7"] = 2
	return slots

## 115035–115077：极级无名刀法每段首次伤敌时增长威力，木桩及友伤不计。
static func advance_unnamed_blade(a: Dictionary, d: Dictionary, skill_id: int, war_id: int, base: Dictionary, segment: Dictionary, ctx: Variant, gain_roll: int = 0) -> bool:
	if skill_id != 64 or not match_bz(_unit_pid(a), 4, base) or war_id in WXZD_WARS \
			or a.get("team") == d.get("team") or bool(segment.get("unnamed_blade_practiced", false)):
		return false
	segment["unnamed_blade_practiced"] = true
	if not passive_person_kf_max(a, 64):
		return false
	var rp := _raw_props(a)
	var cap := mini(1200, int(rp.get("耍刀技巧", 0)) * 10 - 900)
	var step := 10 + (gain_roll if gain_roll in [1, 2, 3] else randi_range(1, 3))
	var value := mini(cap, maxi(0, _personal_awakening(a) + step))
	rp["个人觉醒"] = value
	a["personal_awakening"] = value
	if ctx != null:
		ctx.set_attrib(_unit_pid(a), "个人觉醒", value)
	return true

static func jianzhao_user(a: Dictionary, base: Dictionary = {}) -> bool:
	## Round 94：补齐原版招式菜单门控（src: 179251-179862）：ID596 / ID140 / ID35 / 标准3 / ID624 / TrueYJ>=250
	var pid_jz: int = _unit_pid(a)
	return match_id(pid_jz, 596, base) or match_id(pid_jz, 140, base) or match_id(pid_jz, 35, base) \
			or match_bz(pid_jz, 3, base) or match_id(pid_jz, 624, base) or true_yj(a, base) >= 250

## PersonZS(id)（src: 182732-182780，flag=nil）：必须习得武功 47；
##   标准3 / ID35 / ID624 需 PersonKFJ(47,1)（武功等级 >= 991）或 ID140 / ID596；其余仅 ID140 / ID596。
static func person_zs(u: Dictionary, base: Dictionary = {}) -> bool:
	if u.is_empty() or not passive_person_kf(u, 47):
		return false
	var pid_zs: int = _unit_pid(u)
	if match_bz(pid_zs, 3, base) or match_id(pid_zs, 35, base) or match_id(pid_zs, 624, base):
		return passive_person_kf_max(u, 47, 1) or match_id(pid_zs, 140, base) or match_id(pid_zs, 596, base)
	return match_id(pid_zs, 140, base) or match_id(pid_zs, 596, base)

## PersonZS(id, 1/2)（182781-182929）。识破资格需要每次掷骰，实际反制使用无 flag 的 person_zs。
static func _dugu_recognizes(d: Dictionary, base: Dictionary, ctx: Dictionary) -> bool:
	if not person_zs(d, base):
		return false
	var pid := _unit_pid(d)
	if match_id(pid, 596, base):
		return true
	var exp_d := int(_raw_props(d).get("实战", d.get("war_exp", 0)))
	if match_id(pid, 140, base):
		return passive_jlsd(d, 0, 10 + clampi(int(exp_d / 20), 0, 35), base, int(ctx.get("dugu_roll100", -1)))
	# WAR_JL_TSSZ_25 的 flag 为空（5114-5142），队友的上下界均不同于普通 JLSD。
	var roll := _ws_roll(ctx, "dugu_roll100", 100)
	var ceiling := 30.0 + int(base.get("天书数量", 0)) + float(exp_d) / 50.0
	if bool(d.get("is_party", d.get("team") == "ally")):
		return roll > 15 and roll <= ceiling
	return roll > 5 and roll < ceiling + 10.0

## 99820-99849 / 136006-136033：按原施招者记忆。斗转一般记43，挪移后的友伤记在乾坤使用者的97上。
static func _dugu_identity(a: Dictionary, d: Dictionary, sid: int, ctx: Dictionary, base: Dictionary, discovery: bool) -> Dictionary:
	if bool(ctx.get("dzxy", false)) and not (passive_curr_ng(a, 98, base) and int(ctx.get("dzxylv", 0)) == 110):
		sid = 43
	if int(ctx.get("nzqk", 0)) == 2:
		var is_ally: bool = a.get("team") == d.get("team") and not bool(d.get("tblj", false))
		var first := int(ctx.get("act", 1)) == 1
		if discovery and is_ally and first:
			return {}
		if (is_ally if discovery else not first):
			var pz: Dictionary = ctx.get("pz_unit", {})
			if pz.is_empty():
				return {}
			return {"owner": pz, "skill": 97}
	return {"owner": a, "skill": sid}

static func discover_dugu_flaw(a: Dictionary, d: Dictionary, sid: int, ctx: Dictionary, base: Dictionary) -> int:
	if sid <= 0 or sid == 168 or int(a.get("dfpz", 0)) != 0 or int(a.get("hwpz", 0)) == 1:
		return 0
	if sid == 171 and not (match_id(_unit_pid(d), 35, base) and passive_person_kf(d, 47, 2)):
		return 0
	var identity := _dugu_identity(a, d, sid, ctx, base, true)
	if identity.is_empty():
		return 0
	var owner: Dictionary = identity.owner
	var pid := _unit_pid(owner)
	if int(owner.get("hfxz", 0)) == 1:
		return 0
	var duel := int(ctx.get("NetBattle",base.get("NetBattle",0))) == 1 and int(ctx.get("BossRush",base.get("BossRush",0))) == 0
	if not duel and (bool(a.get("dzmd",false)) or bool(owner.get("tsfj", false)) or bool(owner.get("tjfj", false)) or bool(owner.get("dgfj", false))):
		return 0
	if match_bz(pid, 3, base) and _personal_awakening(owner) >= 1:
		return 0
	if passive_person_kf(owner, 47) and (_pid_in_list(pid, [35, 140, 596], base) or (match_id(pid, 624, base) and passive_person_kf_max(owner, 47, 1))):
		return 0
	var learned: Array = owner.get("ldjxw", [])
	if learned.has(identity.skill) or not _dugu_recognizes(d, base, ctx):
		return 0
	learned.append(identity.skill)
	owner["ldjxw"] = learned
	return int(identity.skill)

## 136034-136075 / 137649-137779。消耗已知招式后，以九剑抢先攻击一格，原出招存活则继续。
static func consume_dugu_flaw(a: Dictionary, d: Dictionary, sid: int, ctx: Dictionary, base: Dictionary) -> Dictionary:
	if sid <= 0 or bool(a.get("ldjx", false)) or int(a.get("hwpz", 0)) == 1 or not bool(d.get("alive", true)):
		return {}
	var act := int(ctx.get("act", 1))
	if d.get("team") == a.get("team"):
		if act != 2 or int(ctx.get("nzqk", 0)) != 2 or is_same(a, d):
			return {}
	elif act != 1:
		return {}
	if bool(d.get("dzmd", false)) or int(d.get("jjjp", 0)) == 4 or not person_zs(d, base):
		return {}
	var identity := _dugu_identity(a, d, sid, ctx, base, false)
	if identity.is_empty():
		return {}
	var owner: Dictionary = identity.owner
	var learned: Array = owner.get("ldjxw", [])
	if not learned.has(identity.skill) or person_zs(owner, base):
		return {}
	var pz: Dictionary = ctx.get("pz_unit", {})
	var target := pz if not pz.is_empty() and not is_same(pz, d) else a
	if not bool(target.get("alive", true)):
		return {}
	learned.erase(identity.skill)
	owner["hfxz"] = 0 if int(ctx.get("zddh", 0)) == 302 and match_id(_unit_pid(d), 596, base) else 1
	return {"target": target, "skill": identity.skill}

static func jianzhao_list(a: Dictionary, base: Dictionary = {}, miaofa_wx: int = 0) -> Array:
	if not jianzhao_user(a, base):
		return []
	var wx: int = miaofa_wx
	var table_jz: Array = [
		{"zs": 1, "name": "总诀式", "m1": 1, "m2": 6, "a1": 14, "a2": 6 + wx, "a3": 6 + wx},
		{"zs": 2, "name": "破掌式", "m1": 0, "m2": 0, "a1": 5, "a2": 6 + wx, "a3": 3 + wx},
		{"zs": 3, "name": "破指式", "m1": 3, "m2": 1, "a1": 12, "a2": 6 + wx},
		{"zs": 4, "name": "破剑式", "m1": 3, "m2": 1, "a1": 10, "a2": 8 + wx, "a3": 7 + wx, "a4": 6 + wx},
		{"zs": 5, "name": "破刀式", "m1": 3, "m2": 1, "a1": 11, "a2": 6 + wx},
		{"zs": 6, "name": "破枪式", "m1": 0, "m2": 5, "a1": 7, "a2": 4 + wx},
		{"zs": 7, "name": "破气式", "m1": 0, "m2": 6, "a1": 3, "a2": 3 + wx, "a3": 3 + wx},
	]
	var pid_jz: int = _unit_pid(a)
	if match_id(pid_jz, 35, base) and match_zj(pid_jz, base) and passive_person_kf(a, 47, 2):
		table_jz.append({"zs": 8, "name": "破箭式", "m1": 1, "m2": 6, "a1": 14, "a2": 6 + wx, "a3": 6 + wx})
	var jq_jz: Array = jianzhao_cooldowns(a)
	for e_jz in table_jz:
		var zs_i: int = int((e_jz as Dictionary).get("zs", 0))
		(e_jz as Dictionary)["usable"] = zs_i >= jq_jz.size() or int(jq_jz[zs_i]) <= 0
	return table_jz

## 选定招式：写 JJZS；主角（match_ZJ）且本次 47 等级 ≥991 → 进入冷却 JJCD[zs]（src: 122468-122490）
static func apply_jianzhao_select(a: Dictionary, zs: int, base: Dictionary = {}) -> Dictionary:
	var lst_jz: Array = jianzhao_list(a, base)
	if lst_jz.is_empty():
		return {"ok": false, "zs": 0, "name": "", "reason": "不识独孤九剑"}
	var found_jz: Dictionary = {}
	for e_jz in lst_jz:
		if int((e_jz as Dictionary).get("zs", 0)) == zs:
			found_jz = e_jz
	if found_jz.is_empty():
		return {"ok": false, "zs": 0, "name": "", "reason": "无此招式"}
	if not bool(found_jz.get("usable", true)):
		return {"ok": false, "zs": 0, "name": String(found_jz.get("name", "")), "reason": "冷却中"}
	a["jjzs"] = zs
	if match_zj(_unit_pid(a), base) and int(a.get("skill_raw_level", 0)) >= 991 and zs >= 1 and zs < JJCD.size():
		var jq_sel: Array = jianzhao_cooldowns(a)
		jq_sel[zs] = JJCD[zs]
	return {"ok": true, "zs": zs, "name": JJZS_NAME[clampi(zs, 0, 8)], "reason": ""}

## 行动结束：冷却表 1..8 各 -1（最低 0）（src: 160756-161900）
static func tick_jianzhao_cooldowns(a: Dictionary) -> void:
	var jq_v: Variant = a.get("jjlq", null)
	if not (jq_v is Array):
		return
	for i_tj in range(1, (jq_v as Array).size()):
		(jq_v as Array)[i_tj] = maxi(0, int((jq_v as Array)[i_tj]) - 1)

## 受击重置冷却（src: 102897-102976）：被敌方武功171+ID35+习得47二级 → 破箭式[8]；
##   武功类型>10 → 破气式[7]；类型 6 → 破箭式；武功种类 1/2/3/4/5 → 破掌/指/剑/刀/枪式 [2]/[3]/[4]/[5]/[6]。
##   返回招式名（守方不识九剑时返回空串）
static func apply_jianzhao_reset_on_hit(d: Dictionary, sk_dict: Dictionary, pid_a: int, base: Dictionary,
		is_enemy: bool, opts: Dictionary = {}) -> String:
	## Round 94：补齐原版门控（src: 102885-102896）：守方须 PersonZS(eid) 或（PersonKF(eid,47,1) 且 TrueYJ(eid)>=250），
	##   且 IsEnemy()；冷却重置在门控通过后即生效，文本另需 PersonZS(eid) 且 JLSD(0,70,eid)（102978-102988）才写「特效文字3」。
	if not is_enemy:
		return ""
	var zs_rh: bool = person_zs(d, base)
	if not zs_rh and not (passive_person_kf(d, 47, 1) and true_yj(d, base) >= 250):
		return ""
	var jq_rh: Array = jianzhao_cooldowns(d)
	var sid_rh: int = int(sk_dict.get("id", 0))
	var kf_type_rh: int = skill_jy_int(sk_dict, "武功类型", _content_wugong_type(sid_rh))
	var txt_rh: String = ""
	if sid_rh == 171 and match_id(_unit_pid(d), 35, base) and passive_person_kf(d, 47, 2):
		txt_rh = "独孤九剑·破箭式"
		jq_rh[8] = 0
	elif kf_type_rh > 10:
		txt_rh = "独孤九剑·破气式"
		jq_rh[7] = 0
	elif kf_type_rh == 6:
		txt_rh = "独孤九剑·破箭式"
	else:
		# 100260 / 102931–102946：破式按本段 NGXS（原版 WGLX = WAR.NGAtkKind，102 可由招式/十步一杀覆盖）选择，
		# 不是按武功类型。旧单测未传 ngxs 时保留 true_kf_kind 兼容。
		var kind_rh: int = int(opts["ngxs"]) if opts.has("ngxs") else true_kf_kind(sk_dict, sid_rh, pid_a, base)
		if kind_rh >= 1 and kind_rh <= 5:
			txt_rh = "独孤九剑·" + JJZS_NAME[kind_rh + 1]
			jq_rh[kind_rh + 1] = 0
	if txt_rh.is_empty() or not zs_rh:
		return ""
	if not passive_jlsd(d, 0, 70, base, int(opts.get("jlsd_roll100", -1))):
		return ""
	return txt_rh

## ===================== Round 94：出招动画按武功类型选套 =====================
## src: dream_v2_zh.lua War_ShowFight 170341-170360（武功类型 → 套号）/ 170418-170449（选套与回退）/
##      170465-170468（起始帧 = 4 × 前置各套帧数之和）/ WarCalPersonPic 115673-115678（站立取首组非零套）
##   武功类型 1 拳 / 2 指 → 套 2；3 剑 → 套 3；4 刀 → 套 4；5 奇门 → 套 5；
##   6 暗器、12 内功、13 轻功 → 先取本段 WAR.NGXS，再按拳指共用一套的规则映射。
##   目标套「出招动画延迟」或「出招动画帧数」为 0 时，回退到最后一个非零套（原版循环不 break）。
static func fight_anim_wugong_type(wugong_type: int, ngxs: int = 0) -> int:
	var t_fa: int = wugong_type
	if t_fa == 12 or t_fa == 13:
		t_fa = 6
	if t_fa == 6:
		t_fa = ngxs
	if t_fa == 2:
		t_fa = 1
	elif t_fa > 2 and t_fa < 6:
		t_fa = t_fa - 1
	return t_fa

## 选出招动画套：返回 {style(1..5), frames, delay, start}；无任何非零套时 style=0
static func fight_anim_pick(frames: Array, delays: Array, wugong_type: int, ngxs: int = 0) -> Dictionary:
	var n_fa: int = mini(frames.size(), 5)
	var wt_fa: int = fight_anim_wugong_type(wugong_type, ngxs)
	var idx_fa: int = wt_fa + 1
	var frame_fa: int = 0
	var delay_fa: int = 0
	if idx_fa >= 1 and idx_fa <= n_fa:
		frame_fa = int(frames[idx_fa - 1])
		delay_fa = int(delays[idx_fa - 1]) if delays.size() >= idx_fa else 0
	if delay_fa == 0 or frame_fa == 0:
		var last_fa: int = 0
		for i_fa in range(1, n_fa + 1):
			if int(frames[i_fa - 1]) != 0:
				last_fa = i_fa
				frame_fa = int(frames[i_fa - 1])
				delay_fa = int(delays[i_fa - 1]) if delays.size() >= i_fa else 0
		idx_fa = last_fa
	if idx_fa <= 0 or frame_fa <= 0:
		return {"style": 0, "frames": 0, "delay": 0, "start": 0}
	var start_fa: int = 0
	for k_fa in range(1, idx_fa):
		start_fa += 4 * int(frames[k_fa - 1])
	return {"style": idx_fa, "frames": frame_fa, "delay": delay_fa, "start": start_fa}

## 独立图集实际分段与人物表不同。139、381 的第二方向分别只有 10 帧；
## 161 和 058 是其他角色复用的单套图集，不能按复用者的第二套偏移取图。
static func fight_strip(atlas: String, direction: int, start: int, frames: int) -> Vector2i:
	var dir := clampi(direction, 0, 3)
	if atlas == "fight139" and start == 0 and frames == 12:
		return Vector2i([0, 12, 22, 33][dir], [12, 10, 11, 11][dir])
	if atlas == "fight381" and start == 0 and frames == 11:
		return Vector2i([0, 11, 21, 32][dir], [11, 10, 11, 11][dir])
	if atlas == "fight161" and frames == 16:
		return Vector2i(dir * 9, 9)
	if atlas == "fight058" and ((start == 0 and frames == 13) or (start == 52 and frames == 12)):
		return Vector2i(dir * 14, 14)
	return Vector2i(start + dir * frames, frames)

## 动作从起手推进到原表的出手帧，再单向收招。每段只走一次，不取模。
static func fight_timing(frames: int, delay: int, windup: float, atlas: String = "", start: int = 0) -> Dictionary:
	var n := maxi(1, frames)
	# fight000 剑法每方向 12 帧，0..8 为首剑，9..11 已是另一剑。
	# 只改本次播放长度，图集方向步长仍为 12，不影响其它套或人物。
	if atlas == "fight000" and start == 88 and frames == 12:
		n = 9
	var strike := clampi(delay if delay > 0 else int(n * 0.6), 0, n - 1)
	var before := maxf(0.01, windup)
	# 最后一帧起手多停 40 ms。出手仍与该格特效起点对齐，收招独立加快。
	var motion := before - minf(0.04, before * 0.2)
	var tail := clampf(0.9 * motion * (n - strike) / maxi(1, strike), 0.105, 0.37)
	return {"frames":n, "strike":strike, "before":before, "motion":motion, "duration":before + tail}

static func fight_frame_at(timing: Dictionary, elapsed: float) -> int:
	var strike := int(timing.strike)
	var n := int(timing.frames)
	if elapsed < timing.before:
		return clampi(int(elapsed * strike / float(timing.get("motion", timing.before))), 0, maxi(0, strike - 1))
	var t := (elapsed - float(timing.before)) / (float(timing.duration) - float(timing.before))
	return mini(n - 1, strike + int(t * (n - strike)))

## 站立/待机套（原版 WarCalPersonPic）：首组非零套；返回 {style, frames, start}
static func fight_anim_idle(frames: Array) -> Dictionary:
	var n_id: int = mini(frames.size(), 5)
	for i_id in range(1, n_id + 1):
		var f_id: int = int(frames[i_id - 1])
		if f_id > 0:
			var start_id: int = 0
			for k_id in range(1, i_id):
				start_id += 4 * int(frames[k_id - 1])
			return {"style": i_id, "frames": f_id, "start": start_id}
	return {"style": 0, "frames": 0, "start": 0}

## Round 85：扩展特色指令（GRTS["625-1"]，与基础指令同寿二选一）：仅 raw_props 特色指令==1 的 625 可用
static func tgrts_alt_command(u: Dictionary, base: Dictionary = {}) -> Dictionary:
	var out_ta: Dictionary = {"id": 0, "name": "", "mode": ""}
	if u.is_empty():
		return out_ta
	var rp_ta: Dictionary = _raw_props(u)
	if int(rp_ta.get("特色指令", u.get("特色指令", 0))) != 1:
		return out_ta
	if can_haoling(u, base):
		out_ta["id"] = 625
		out_ta["name"] = "号令"
		out_ta["mode"] = "haoling"
	return out_ta

# Lua 139506–139522、142517–142552。队员同寿，主角持相应物品才能号令。
static func can_haoling(a: Dictionary, base: Dictionary) -> bool:
	var pid := _unit_pid(a)
	return match_id(pid, 625, base) and match_zj(pid, base) and not a.has("zlxd") \
		and _personal_awakening(a) < 15 and (_base_has_item(base,43) or (_base_has_item(base,37) and _base_has_item(base,283)))

## 号令天下（142517–142592、146664–146705）
##   150 时序内：8 格内友方（含自身）集气 ×1.2、伤害 ×1.1（hltx_wf）；8 格内敌方集气 ×0.8、伤害 ×0.9（hltx_df）；
##   全部友军参与行动后回气，距离只限制攻防和速度效果。
static func apply_haoling(a: Dictionary, unit_list: Array, base: Dictionary = {}) -> Dictionary:
	var out_hl: Dictionary = {"ok": false, "ally": 0, "enemy": 0, "reason": ""}
	if not can_haoling(a, base):
		out_hl["reason"] = "主角须持屠龙刀或集齐所需物品，每战一次，累计上限十五次"
		return out_hl
	var a_cell_v: Variant = a.get("cell", null)
	for u_v in unit_list:
		if not (u_v is Dictionary) or not bool((u_v as Dictionary).get("alive", false)):
			continue
		var u_hl: Dictionary = u_v
		var dist_hl: int = 999
		var c_v: Variant = u_hl.get("cell", null)
		if (a_cell_v is Vector2i) and (c_v is Vector2i):
			dist_hl = absi((c_v as Vector2i).x - (a_cell_v as Vector2i).x) \
					+ absi((c_v as Vector2i).y - (a_cell_v as Vector2i).y)
		elif u_hl == a:
			dist_hl = 0
		if u_hl.get("team") == a.get("team"):
			u_hl["hltx_sx"] = 150
			u_hl["hltx"] = _unit_pid(a)
		if dist_hl <= 8:
			if String(u_hl.get("team", "")) == String(a.get("team", "")):
				u_hl["hltx_wf"] = 150
				out_hl["ally"] = int(out_hl["ally"]) + 1
			else:
				u_hl["hltx_df"] = 150
				out_hl["enemy"] = int(out_hl["enemy"]) + 1
	a["zlxd"] = 1
	a["haoling_used"] = true
	_raw_props(a)["个人觉醒"] = _personal_awakening(a) + 1
	out_hl["ok"] = true
	return out_hl

# 159976–160020、161903–161915。主阵行动随机前进一名友军，其他人行动使主阵回气。
static func haoling_end_turn(actor: Dictionary, units: Array) -> void:
	if int(actor.get("hltx_sx", 0)) <= 0: return
	var source := int(actor.get("hltx", -1))
	if source < 0: return
	var allies := []
	for u in units:
		if not u.get("alive", false) or u.get("team") != actor.get("team"): continue
		if _unit_pid(actor) != source:
			if _unit_pid(u) == source:
				u["atb"] = float(u.get("atb", 0)) + 80.0
				return
		else:
			allies.append(u)
	if not allies.is_empty():
		var target: Dictionary = allies[randi_range(0, allies.size() - 1)]
		target["atb"] = float(target.get("atb", 0)) + 200.0

## TrueTS（49604-49632）。原版特殊兵器和刀法都检查 JJJP==5。
static func _ws_true_ts(u: Dictionary, base: Dictionary) -> int:
	var rp := _raw_props(u)
	var ts := int(rp.get("特殊兵器", u.get("special_weapon", 0)))
	if match_id(_unit_pid(u), 69, base):
		ts += int(float(int(rp.get("拳掌功夫", u.get("palm", 0))) + ts) * 0.15)
	if passive_person_kf(u, 98):
		ts += 10
	if match_id(_unit_pid(u), 556, base):
		for key in ["参悟5", "参悟10", "参悟15"]:
			if int(rp.get(key, 0)) == 1:
				ts += 20
	if passive_curr_ng(u, 98, base):
		ts += int(float(ts) * 0.2)
	return int(float(ts) * 0.5) if int(u.get("jjjp", rp.get("jjjp", 0))) == 5 else ts

## 下标 1..5 与 WGLX 一致。TrueQZ/ZF/YJ 在战斗中另受五意尽失减半（49532-49588）。
static func _ws_masteries(u: Dictionary, base: Dictionary) -> Array[int]:
	var vals: Array[int] = [0, true_qz(u, base), true_zf(u, base), true_yj(u, base), true_sd(u, base), _ws_true_ts(u, base)]
	var jp := int(u.get("jjjp", _raw_props(u).get("jjjp", 0)))
	if jp >= 2 and jp <= 3:
		vals[jp - 1] = int(float(vals[jp - 1]) * 0.5)
	return vals

## 四象刀阵（100740-100820 / 115333-115349）：同场存活成员的刀系系数总和，守方优先。
static func _ws_blade_formation(a: Dictionary, d: Dictionary, opts: Dictionary, base: Dictionary) -> Dictionary:
	if int(opts.get("zddh", 0)) not in [104, 333]:
		return {}
	if a.get("team") == d.get("team") and int(opts.get("nzqk", 0)) <= 0 and not bool(d.get("tblj", false)):
		return {}
	var members := [1 if int(opts.get("reputation_401", 0)) == 2 else 3, 566, 567, 568]
	var defending := _unit_pid(d) in members
	if not defending and _unit_pid(a) not in members:
		return {}
	var count := 0
	var total := 0
	for u in opts.get("formation_units", []):
		if u is Dictionary and _unit_pid(u) in members and bool(u.get("alive", true)):
			count += 1
			total += true_sd(u, base)
	if count < 2:
		return {}
	return {"extra": count - 1, "total": total, "defending": defending}

## War_WugongHurtLife 100231-100940；在写入本次五意尽失前计算一次，供破绽和伤害复用。
static func _ws_mastery(a: Dictionary, d: Dictionary, opts: Dictionary, skill: Dictionary, base: Dictionary,
		sid: int, ldjx: bool, tldw: bool, wjsyj: bool) -> Dictionary:
	var av := _ws_masteries(a, base)
	var dv := _ws_masteries(d, base)
	var pid := _unit_pid(a)
	var eid := _unit_pid(d)
	var kind := true_kf_kind(skill, sid, pid, base)
	if kind > 10:
		kind = int(opts.get("ngxs", 0))
	if sid == 47 and kind == 0:
		kind = 3
	var idx := 5 if kind == 6 else kind
	var atk := av[idx] if idx >= 1 and idx <= 5 else 0
	var def := dv[idx] if idx >= 1 and idx <= 5 else 0
	if kind >= 1 and kind <= 5 and int(a.get("jjjp", 0)) == kind + 1:
		atk = int(float(atk) * 0.5)
	if sid == 170:
		atk = int(av.max())
		def = dv[1 + _ws_roll(opts, "ws_170_roll4", 4)]
	if sid == 179:
		atk = maxi(av[1], maxi(av[3], av[4]))
		var tj := int(opts.get("tjzs", a.get("tjzs", 0)))
		if tj >= 1 and tj <= 3:
			def = dv[tj + 1]
			kind = 1 if tj == 1 else tj + 1
	if sid == 40 and int(_raw_props(a).get("武器", a.get("weapon", -1))) == 40:
		atk += int(float(av[5]) * 0.2)
	if match_id(pid, 69, base) and sid in [26, 80]:
		atk = maxi(av[1], av[5])
		def = mini(dv[1], dv[5])
	if kind in [1, 5] and match_id(eid, 69, base):
		def = maxi(dv[1], dv[5])
	if kind in [3, 4] and match_id(pid, 3, base):
		atk = maxi(av[3], av[4])
	if kind in [3, 4] and match_id(eid, 566, base):
		def = maxi(dv[3], dv[4])
	if passive_curr_ng(a, 98, base):
		atk = int(av.max())
	if kind != 3 and (match_id(pid, 140, base) or match_id(pid, 596, base)):
		atk = av[3]
	var zs := int(opts.get("jjzs", a.get("jjzs", 0)))
	if sid == 47 and zs >= 2 and zs <= 6:
		def = dv[zs - 1]
		if int(d.get("jjjp", 0)) == zs:
			def = int(float(def) * 0.5)
	if match_id(eid, 596, base) and not tldw:
		def = dv[3]
	var qmws := match_bz(eid, 5, base) and _ws_roll(opts, "ws_qmws_roll100", 100) <= 8 * clampi(get_kfj_num(d, 5, base), 0, 7)
	if qmws:
		def = dv[5]
	if sid == 77:
		atk = maxi(av[3], maxi(av[4], av[5]))
	if sid == 168 or (sid == 102 and int(a.get("sbys", 0)) == 1) or (sid in [90, 177] and match_id(pid, 189, base)):
		atk = int(av.max())
		def = dv[1 + _ws_roll(opts, "ws_random_kind_roll5", 5) % 5]
	var top := int(dv.max())
	if sid == 47 and ldjx:
		def = int(float(top) * (0.7 if passive_curr_ng(d, 98, base) else 0.5))
	var formation := _ws_blade_formation(a, d, opts, base)
	if not formation.is_empty():
		if formation.defending:
			def = int(formation.total)
		else:
			atk = int(formation.total)
	if not is_wofang(d, opts.get("defender_in_team")):
		def = maxi(def, 100 if top > 200 else (75 if top > 150 else (50 if top > 100 else 30)))
	if wjsyj:
		atk = int(float(atk) * 1.2)
	var gap := atk - def
	if passive_curr_ng(a, 98, base) or bool(opts.get("ajstg", a.get("ajstg", false))):
		gap = maxi(0, gap)
	if sid == 49:
		gap = maxi(30, gap)
	gap = int(opts.get("ws_564", gap))
	var late := (gap > 0 and match_bz(pid, 5, base)) or (gap < 0 and match_bz(eid, 5, base))
	var ratio := clampf(1.0 + float(gap) / 400.0, 0.4, 1.6)
	if bool(opts.get("apply_mastery", false)) or opts.has("mastery_roll5"):
		# 预览采用1..5的中值，不因悬停而改变下一次实际判定。
		ratio += 0.03 if bool(opts.get("mastery_preview", false)) else float(_ws_roll(opts, "mastery_roll5", 5)) / 100.0
	return {"gap": gap, "ratio": ratio, "late": late, "formation": formation, "atk": atk, "def": def, "qmws":qmws}

static func _ws_fwdf(u: Dictionary, base: Dictionary) -> int:
	return clampi(int(u.get("fwdf", 0)), 0, 3) if match_id(_unit_pid(u), 674, base) else 0

## 未抽到招式时场景传入 ang=0，法无定法和杀气结算共用同一个基础气攻。
static func _fallback_attack_qi(a: Dictionary, ctx: Dictionary, sk_dict: Dictionary) -> float:
	# 124777：实战没出招式时气攻从零起算，面板近似只供独立估算。
	if bool(ctx.get("combat_qi", false)):
		return 0.0
	var power: float = float(int(ctx.get("power", 0)))
	var a_atk: float = float(int(a.get("atk", a.get("攻击力", 0)))) + float(int(a.get("atk_jc", 0)))
	var a_mp: int = int(a.get("mp", a.get("内力", 0)))
	var a_mp_max: int = int(a.get("mp_max", a.get("内力最大值", 0)))
	var a_mastery: float = float(mastery_for_skill(a, sk_dict))
	var my_wuxue: float = float(int(ctx.get("my_wuxue", a.get("wuxue", 0))))
	return power + a_atk * 2.0 + getnl(a_mp, a_mp_max) * 0.15 + a_mastery * 3.0 + my_wuxue * 6.0

## Round 90：破绽链入口判定（War_WugongHurtLife 104222-104880）
##   原版入口 = _t0[480]（集气带/强制破绽）且 _t0[484]（未被闪避·减伤·天罗地网·免疫阻断）且 IsEnemy()；
##   WAR.LDJX 只参与「重大破绽」判定与一条强制条件，**不是整段门控**（Round 85 记录有误）。
##   返回 {enter, tier(0/1/2), hit, major, text, events(攻方飘字), def_events(守方飘字),
##         hurt_mults/ang_mults(按原版顺序逐次 math.modf), flags{t485,t486,t487}, band, block}
##   opts: base, skill_id, def_time(守方时序), jjzs, ldjx, ws_564, weather4, dyjf/tldw/yxtk/pzfw, nzqk,
##         以及各 roll 覆盖键（ws_*_roll100 / ws_116_roll20 / ldjx_roll10 / ws_rolls 顺序序列）。
##   RogueID(pid,13) 强制条件与 RogueID(eid,5) 固若金汤见 104542-104549 / 104703-104760。
static func weakspot_judge(a: Dictionary, d: Dictionary, opts: Dictionary, sk_dict: Dictionary) -> Dictionary:
	var events_ws: Array = []
	var def_events_ws: Array = []
	var hurt_mults: Array = []
	var ang_mults: Array = []
	var out_ws: Dictionary = {
		"enter": false, "tier": 0, "hit": false, "major": false, "text": "",
		"events": events_ws, "def_events": def_events_ws,
		"hurt_mults": hurt_mults, "ang_mults": ang_mults,
		"flags": {"t485": false, "t486": false, "t487": false},
		"band": 200, "block": "",
	}
	if a.is_empty() or d.is_empty():
		return out_ws
	var base_ws: Dictionary = opts.get("base", {}) if opts.get("base", null) is Dictionary else {}
	var pid_a_ws: int = _unit_pid(a)
	var pid_d_ws: int = _unit_pid(d)
	var sk_id_ws: int = int(sk_dict.get("id", opts.get("skill_id", 0)))
	var rp_a_ws: Dictionary = _unit_person_dict(a)
	var rp_d_ws: Dictionary = _unit_person_dict(d)
	var szadd_ws: int = clampi(int(float(int(rp_d_ws.get("实战", 0))) / 20.0), 0, 35)
	var in_team_a_ws: bool = bool(a.get("is_party", String(a.get("team", "")) == "ally"))
	var in_team_d_ws: bool = bool(d.get("is_party", String(d.get("team", "")) == "ally"))
	var ldjx_ws: bool = bool(a.get("ldjx", false)) or bool(opts.get("ldjx", false))
	var ws_564: int = int(opts.get("ws_564", 0))
	var wjsyj_ws: bool = int(opts.get("wjsyj", a.get("wjsyj", 0))) == 1
	var tldw_ws: bool = bool(opts.get("tldw", false)) or bool(a.get("tldw", false))
	var attack_flags: Dictionary = opts.get("att_special_pre", {}) if opts.get("att_special_pre") is Dictionary else {}
	var dyjf := bool(opts.get("dyjf", attack_flags.get("dyjf", false))) or bool(a.get("dyjf", false))
	var yxtk := bool(opts.get("yxtk", attack_flags.get("yxtk", false))) or bool(a.get("yxtk", false))
	var pzfw := bool(opts.get("pzfw", attack_flags.get("pzfw", false))) or bool(a.get("pzfw", false))
	var apply_mastery := bool(opts.get("apply_mastery", false)) or opts.has("mastery_roll5")
	if apply_mastery or (wjsyj_ws and not opts.has("ws_564")):
		var coefficients := _ws_mastery(a, d, opts, sk_dict, base_ws, sk_id_ws, ldjx_ws, tldw_ws, wjsyj_ws)
		ws_564 = int(coefficients.gap)
		if apply_mastery:
			out_ws["mastery"] = coefficients
			if coefficients.qmws: def_events_ws.append("奇门无双")
	out_ws["dyjf"] = dyjf and sk_id_ws == 31
	out_ws["ws_564"] = ws_564
	# 原版 102201-102222 先结算旧层数，再于 104843 / 104878 清空或加层。
	out_ws["fwdf_a"] = _ws_fwdf(a, base_ws)
	out_ws["fwdf_d"] = _ws_fwdf(d, base_ws)
	# 破绽带宽度 _t0[489]（104222-104257）
	var band_ws: int = 200
	if int(d.get("burn_deg", 0)) > 0             and not match_id_awakened(pid_d_ws, 48, 1, base_ws, _personal_awakening(d)):
		band_ws += 150
	if dyjf:
		band_ws += 150
	if tldw_ws:
		band_ws += 150
	if wjsyj_ws and ws_564 > 80:
		band_ws += 200
	out_ws["band"] = band_ws
	# _t0[488]（104259-104265）：标准 10 → 拳掌极武功数 *6（0..18）
	var t488_ws: int = 0
	if match_bz(pid_a_ws, 10, base_ws):
		t488_ws = clampi(get_kfj_num(a, 11, base_ws) * 6, 0, 18)
	# _t0[483]（104271-104282）：攻方主运 104 且在队内 → 30
	var t483_ws: int = 0
	if passive_curr_ng(a, 104, base_ws) and in_team_a_ws:
		t483_ws = 30
	# 闪避/减伤标志（104284-104361）：任一命中即 _t0[484]=false（整条破绽链被阻断）
	var t485_ws: bool = false
	var t486_ws: bool = false
	var t487_ws: bool = false
	var can_enter_ws: bool = true
	var block_ws: String = ""
	var has_139_ws: bool = passive_curr_qg(d, 139, base_ws)
	var has_116_ws: bool = match_id(pid_d_ws, 116, base_ws)
	var tz_dy_ws: bool = int(d.get("tz_dy", 0)) == 1
	if has_139_ws or has_116_ws or tz_dy_ws:
		var t482_ws: int = 6 if _unit_aux_id(d) == 200 else 5
		if has_139_ws:
			var t481_ws: int = 5 if bool(opts.get("weather4", false)) else 0
			if _ws_jlsd(d, 0, 15 + t481_ws, base_ws, opts, "ws_lb_dodge_roll100"):
				t486_ws = true
				can_enter_ws = false
				block_ws = "凌波微步"
			elif _ws_jlsd(d, 0, 20 + t481_ws, base_ws, opts, "ws_lb_reduce_roll100"):
				t485_ws = true
				can_enter_ws = false
				block_ws = "凌波微步减伤"
		if has_116_ws:
			if _ws_roll(opts, "ws_116_roll20", 20) < t482_ws:
				t487_ws = true
				t485_ws = true
				can_enter_ws = false
				block_ws = "ID116"
		if match_id(pid_d_ws, 53, base_ws) and tz_dy_ws:
			if _ws_jlsd(d, 0, 60, base_ws, opts, "ws_53_roll100"):
				t486_ws = true
				can_enter_ws = false
				block_ws = "特色指令53·凌波"
	# 天罗地网 141（104363-104375）
	if passive_curr_qg(d, 141, base_ws):
		if _ws_jlsd(d, 0, 35 + szadd_ws, base_ws, opts, "ws_tlw_roll100"):
			can_enter_ws = false
			block_ws = "天罗地网"
			def_events_ws.append("天罗地网，滴水不漏")
	# 免疫（104376-104405）
	var ws_v: Variant = d.get("weakspot", null)
	var immune_ws: bool = false
	if ws_v != null and int(ws_v) >= 3:
		immune_ws = true
	if bool(d.get("defending", false)) or int(d.get("defup", 0)) == 1:
		immune_ws = true
	if d.get("dfpz", null) != null and int(d.get("dfpz", 0)) != 0:
		immune_ws = true
	if bool(d.get("dzmd", false)) or bool(d.get("ws_dzmd", false)):
		immune_ws = true
	if int(d.get("jslj", 0)) > 0:
		immune_ws = true
	if int(d.get("cxtj", 0)) > 0 and not ldjx_ws:
		immune_ws = true
	if immune_ws:
		can_enter_ws = false
		block_ws = "免疫"
	out_ws["flags"] = {"t485": t485_ws, "t486": t486_ws, "t487": t487_ws}
	# 破绽带（104406-104483）：WAR.Weakspot 为 nil 时整段跳过
	if ws_v == null:
		out_ws["block"] = block_ws if not block_ws.is_empty() else "无破绽计数"
		return out_ws
	var def_time_ws: float = float(opts.get("def_time", d.get("atb", 0.0)))
	var a_xzmd_ws: bool = _pid_in_list(pid_a_ws, [13, 78, 130, 600], base_ws)
	var t480_ws: bool = false
	if absf(def_time_ws) < 100.0 and not a_xzmd_ws:
		t480_ws = true
	elif sk_id_ws == 40 and passive_person_kf(a, 176) and absf(def_time_ws) < 200.0:
		t480_ws = true
	elif absf(def_time_ws) < float(band_ws):
		if not a_xzmd_ws or band_ws != 200:
			if _ws_jlsd(a, 0, 50 + t483_ws, base_ws, opts, "ws_band_roll100") or _pid_in_list(pid_a_ws, [173, 174, 175], base_ws) or pzfw:
				t480_ws = true
	# 强制条件（104484-104635）：按原版顺序逐条求值，命中即跳到段末
	if not t480_ws:
		if ldjx_ws:
			t480_ws = true
		elif sk_id_ws == 93 and _given_wg(a, 93)                 and _ws_jlsd(a, 20, 50 + t483_ws, base_ws, opts, "ws_93_roll100"):
			t480_ws = true
		elif yxtk:
			t480_ws = true
		elif sk_id_ws == 47 and int(rp_a_ws.get("武器", a.get("weapon", -1))) == 324                 and _ws_jlsd(a, 20, 40 + t483_ws, base_ws, opts, "ws_47_roll100"):
			t480_ws = true
		elif match_bz(pid_a_ws, 10, base_ws)                 and _ws_jlsd(a, 0, t488_ws + t483_ws, base_ws, opts, "ws_bz10_roll100"):
			t480_ws = true
		elif passive_curr_qg(a, 138, base_ws) and int(a.get("bbhx", 0)) > 0                 and _ws_jlsd(a, 0, int(a.get("bbhx", 0)) + t483_ws, base_ws, opts, "ws_bbhx_roll100"):
			t480_ws = true
		elif _rogue_id(a, base_ws, 13) and _ws_jlsd(a, 10, 20, base_ws, opts, "ws_rogue13_roll100"):
			t480_ws = true
		elif match_id(pid_a_ws, 87, base_ws) and int(d.get("mrszbj", 0)) != 0:
			t480_ws = true
		elif sk_id_ws == 40                 and match_id_awakened(pid_a_ws, 54, 1, base_ws, _personal_awakening(a))                 and _ws_jlsd(a, 20, 70, base_ws, opts, "ws_40_roll100"):
			t480_ws = true
		elif passive_curr_ng(a, 104, base_ws)                 and _war_jl_tssz_25(25, 25, a, base_ws, opts, "ws_tssz_roll100"):
			t480_ws = true
		elif sk_id_ws == 67 and int(a.get("hxyd", _raw_props(a).get("hxyd", 0))) == 6                 and _ws_jlsd(a, 20, 50 + t483_ws, base_ws, opts, "ws_67_roll100"):
			t480_ws = true
		elif int(d.get("yflw", 0)) > 0:
			t480_ws = true
	if not t480_ws or not can_enter_ws:
		out_ws["block"] = block_ws if not block_ws.is_empty() else "未进破绽带"
		return out_ws
	# IsEnemy()（96884-96895）：同阵营时仅内讧（NZQK>0）或 TBLJ 视为敌方
	if String(a.get("team", "")) == String(d.get("team", "")):
		if not (int(opts.get("nzqk", 0)) > 0 or bool(d.get("tblj", false))):
			out_ws["block"] = "同阵营"
			return out_ws
	out_ws["enter"] = true
	# ID674 法无定法（104652-104660 / 104875-104879）：命中即结束破绽链（tier 0）
	if match_id(pid_d_ws, 674, base_ws) and _ws_jlsd(d, 0, 50, base_ws, opts, "ws_674_roll100"):
		def_events_ws.append("法无定法")
		nil_add_set(d, "fwdf", 1, 3)
		out_ws["block"] = "法无定法"
		return out_ws
	# 梯云纵横·纵横无极（104661-104683 / 104856-104874）
	if passive_curr_qg(d, 143, base_ws):
		var zwj_ws: bool = false
		var r1_ws: bool = _ws_jlsd(d, 0, 25 + szadd_ws, base_ws, opts, "ws_ty_roll100")
		if r1_ws and in_team_d_ws:
			zwj_ws = true
		else:
			var r2_ws: bool = _ws_jlsd(d, 0, 50, base_ws, opts, "ws_ty2_roll100")
			if r2_ws and not in_team_d_ws:
				zwj_ws = true
		if zwj_ws:
			def_events_ws.append("纵横无极")
			d["weakspot"] = int(ws_v) + 1
			if not (wjsyj_ws and ws_564 > 80                     and _ws_jlsd(a, 0, 30, base_ws, opts, "ws_wjs_roll100")):
				d["weakspot"] = int(d["weakspot"]) + 1
			out_ws["block"] = "纵横无极"
			return out_ws
	# 命中链（104684-104854）
	var jjzs_ws: int = int(opts.get("jjzs", a.get("jjzs", 0)))
	if sk_id_ws == 47 and jjzs_ws > 1 and jjzs_ws < 8:
		d["jjjp"] = jjzs_ws
	var rogue5_ws: bool = _rogue_id(d, base_ws, 5)
	if not rogue5_ws:
		out_ws["tier"] = 1
	var ws_n: int = int(d.get("weakspot", ws_v))
	var txt_ws: String = "固若金汤"
	if not rogue5_ws:
		txt_ws = "击中破绽"
		if ws_n == 1:
			txt_ws = "再中破绽"
		elif ws_n == 2:
			txt_ws = "三中破绽"
		# 破绽次数 +1（104722-104739）：九剑招式命中（JJJP 已置）与 WJSYJ 分支均不叠层
		var no_inc_ws: bool = false
		if wjsyj_ws and ws_564 >= 80 and _ws_jlsd(a, 0, 30, base_ws, opts, "ws_wjs2_roll100"):
			no_inc_ws = true
		elif d.get("jjjp", null) != null:
			no_inc_ws = true
		if not no_inc_ws:
			d["weakspot"] = ws_n + 1
		if sk_id_ws == 47:
			hurt_mults.append(1.1)
			ang_mults.append(1.1)
		if match_bz(pid_a_ws, 10, base_ws):
			hurt_mults.append(1.3)
			ang_mults.append(1.3)
		else:
			hurt_mults.append(1.2)
			ang_mults.append(1.2)
	# 重大破绽（104762-104831）
	var major_ws: bool = false
	if ldjx_ws:
		major_ws = _ws_roll(opts, "ldjx_roll10", 10) < 3
	else:
		major_ws = _ws_jlsd(a, 0, 30, base_ws, opts, "ws_major_roll100")
	if not major_ws and int(a.get("hzjhs", 0)) == 1:
		major_ws = int(rp_d_ws.get("性别", 1)) != 2 or sk_id_ws == 180
	if major_ws and not passive_curr_qg(d, 143, base_ws) and not bool(d.get("tttb", false)):
		out_ws["tier"] = 2
		out_ws["major"] = true
		# 104801–104817。RogueID 查守方归属，先合并倍率再各截断一次。
		var major_mult := 1.5
		if in_team_d_ws and (int(base_ws.get("模式", 0)) >= 2 or int(base_ws.get("BossRush", 0)) != 0) and 5 in base_ws.get("Rogue效果", []):
			major_mult *= 1.55 if match_bz(pid_a_ws, 10, base_ws) else 1.44
		hurt_mults.append(major_mult)
		ang_mults.append(major_mult)
		txt_ws += "·重大破绽"
	out_ws["text"] = txt_ws
	out_ws["hit"] = not rogue5_ws or bool(out_ws["major"])
	if match_id(pid_d_ws, 674, base_ws):
		d.erase("fwdf")
	if rogue5_ws:
		# 原版 104845 Add_TXWZ_H(enemyid, 0, text)：写守方特效文字。
		def_events_ws.append(txt_ws)
	else:
		events_ws.append(txt_ws)
	return out_ws

## RogueID(id, num)（src: dream_v2_zh.lua:53897-53970）：挑战模式或 BossRush 中
## 队伍成员拥有对应 Rogue 效果。weakspot_judge 的调用省略 flag，即要求 inteam。
static func _rogue_id(u: Dictionary, base: Dictionary, num: int) -> bool:
	var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
	if not in_team:
		return false
	if int(base.get("模式", 0)) < 2 and int(base.get("BossRush", 0)) == 0:
		return false
	var effects_v: Variant = base.get("Rogue效果", [])
	return effects_v is Array and num in (effects_v as Array)

## Round 90：破绽链随机取值（1..n）；命名覆盖键优先，其次 opts["ws_rolls"] 顺序序列，否则随机
static func _ws_roll(opts: Dictionary, key: String, n: int) -> int:
	var ov: Variant = opts.get(key, null)
	if (ov is int or ov is float) and int(ov) >= 1:
		return mini(int(ov), n)
	var seq_v: Variant = opts.get("ws_rolls", null)
	if seq_v is Array:
		var seq: Array = seq_v as Array
		if not seq.is_empty():
			var v: int = int(seq.pop_front())
			opts["ws_rolls"] = seq
			return clampi(v, 1, n)
	return randi_range(1, n)

static func _ws_jlsd(u: Dictionary, s1: int, s2: int, base: Dictionary, opts: Dictionary, key: String) -> bool:
	return passive_jlsd(u, s1, s2, base, _ws_roll(opts, key, 100))

## Given_WG(personid, WGid)（src: 48084-48093）：天赋外功 1..4 任一等于 WGid
static func _given_wg(u: Dictionary, wg: int) -> bool:
	var rp: Dictionary = _raw_props(u)
	for i in range(1, 5):
		if int(rp.get("天赋外功%d" % i, 0)) == wg:
			return true
	return false

## WAR_JL_TSSZ_25(s1, s2, dw, flag=1)（src: 5114-5142）：本调用点固定 flag=1，队内/非队内同式
static func _war_jl_tssz_25(s1: int, s2: int, u: Dictionary, base: Dictionary, opts: Dictionary, key: String, flagged := true) -> bool:
	var s: int = _ws_roll(opts, key, 100)
	var s2_2: float = float(s2) + float(int(base.get("天书数量", 0)))             + float(int(_unit_person_dict(u).get("实战", 0))) / 50.0
	# Lua 5114：无 flag 的我方成员不扩展上下限，上界含等号。
	if not flagged and bool(u.get("is_party", u.get("team") == "ally")):
		return s1 < s and s <= s2_2
	return float(s1 - 10) < float(s) and float(s) < s2_2 + 10.0

## NilAdd(x, add, maxv)（src: 36431-36447）写入单位字典；结果 <1 时删除键（等价原版 nil）
static func nil_add_set(u: Dictionary, key: String, add: int, maxv: int) -> void:
	var x: Variant = u.get(key, null)
	var v: int = add if x == null else int(x) + add
	if v > maxv:
		v = maxv
	if v < 1:
		u.erase(key)
	else:
		u[key] = v

## 仅当前行动者（158970 / 159008）重置自身破绽次数，递减 JSMZ 和 CXTJ（160754 / 160030 / 160085）。
static func reset_weakspot_states(units: Array) -> void:
	for u_v in units:
		if not (u_v is Dictionary):
			continue
		var u: Dictionary = u_v
		u["weakspot"] = 0
		if u.has("jsmz"):
			nil_add_set(u, "jsmz", -1, 5)
		if u.has("cxtj"):
			nil_add_set(u, "cxtj", -1, 2)

## Round 85 兼容入口：等价「判定 + 按原版顺序逐次 math.modf 乘区」，供旧探针/直调使用
static func apply_weakspot_hit(a: Dictionary, d: Dictionary, ctx: Dictionary, sk_dict: Dictionary,
		hurt: float) -> Dictionary:
	var j_ws: Dictionary = weakspot_judge(a, d, ctx, sk_dict)
	var h_ws: float = hurt
	var hm_v: Variant = j_ws.get("hurt_mults", [])
	if hm_v is Array:
		for m_ws in (hm_v as Array):
			h_ws = float(int(h_ws * float(m_ws)))
	var events_ws: Array = []
	var ev_v: Variant = j_ws.get("events", [])
	if ev_v is Array:
		for e_ws in (ev_v as Array):
			events_ws.append(String(e_ws))
	var de_v: Variant = j_ws.get("def_events", [])
	if de_v is Array:
		for e2_ws in (de_v as Array):
			events_ws.append(String(e2_ws))
	if bool(j_ws.get("major", false)):
		ctx["major_weakspot"] = true
	ctx["ws_tier"] = int(j_ws.get("tier", 0))
	return {"hurt": h_ws, "events": events_ws, "hit": bool(j_ws.get("hit", false)),
		"major": bool(j_ws.get("major", false)), "tier": int(j_ws.get("tier", 0))}

## Round 84：六如真意（War_WugongHurtLife WAR.LRHT==91 块，src: 106747-107155）
##   守方主角（match_ZJ）六如觉醒>0 且本次受击 LRHT==91：
##   · 模式 rand(4)；标准主角且觉醒1 → 1..2，否则 1/5 几率改 1..2
##   · 其徐如林（模式3 且天书≥8）：FLHS2 += 步进（至尊 资质≥31: 4+Rnd(2) 否则 7；非至尊 资质<31: 3+Rnd(2) 否则 2+Rnd(2)），
##     上限 20/至尊 30；梯云纵横140 → FTSX +1（上限 3/至尊 5）
##   · 不动如山（模式2 且天书≥10）：FLHS4=1 → 伤害封顶 30、本次命中视为化解
##   · 难知如阴（模式1/4：持143 时 模式1 或 50%；否则 60%；需觉醒==2）：FLHS5=1/RYID → 行动结束后立即再行动
##   · 标准 7 专属：其徐如林/不动如山/难知如阴 走 FLHSYL 文本，另有 林满如阴
##   返回 {hurt, events, flhs4, flhs5, mode}
static func apply_liuru_true_meaning(a: Dictionary, d: Dictionary, ctx: Dictionary, hurt: float) -> Dictionary:
	var base_lr: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var events_lr: Array = []
	var out_lr: Dictionary = {"hurt": hurt, "events": events_lr, "flhs4": false, "flhs5": false, "mode": 0}
	if String(a.get("team", "")) == String(d.get("team", "")):
		return out_lr
	var pid_lr: int = _unit_pid(d)
	if not bool(d.get("lrht91", false)) or not match_zj(pid_lr, base_lr):
		return out_lr
	var rp_lr: Dictionary = _unit_person_dict(d)
	var awk_lr: int = int(rp_lr.get("六如觉醒", 0))
	if awk_lr <= 0:
		return out_lr
	var supreme: bool = int(base_lr.get("至尊", 0)) == 1
	var apt: int = int(rp_lr.get("资质", d.get("talent", 50)))
	var tianshu: int = int(base_lr.get("天书数量", 0))
	var has143: bool = passive_curr_qg(d, 143, base_lr)
	var has140: bool = passive_curr_qg(d, 140, base_lr)
	var is_bz7: bool = match_bz(pid_lr, 7, base_lr)
	var is_bz: bool = is_bz7 or match_bz(pid_lr, -1, base_lr)
	var cap_n: int = 5 if supreme else 3
	var cap_v: int = 30 if supreme else 20
	var step: int = 0
	if supreme:
		step = 4 + randi_range(1, 2) if apt >= 31 else 7
	else:
		step = 3 + randi_range(1, 2) if apt < 31 else 2 + randi_range(1, 2)
	var flhs2: int = int(d.get("flhs2", rp_lr.get("flhs2", 0)))
	var ftsx: int = int(d.get("ftsx", rp_lr.get("ftsx", 0)))
	var mode: int = int(ctx.get("lrht_mode_roll4", randi_range(1, 4)))
	var m2_v: Variant = ctx.get("lrht_mode2_roll2", null)
	var mode2_roll: int = clampi(int(m2_v), 1, 2) if m2_v != null else randi_range(1, 2)
	if is_bz and awk_lr == 1:
		mode = mode2_roll
	elif _roll_n(ctx.get("lrht_mode5_roll10", -1), 5) == 1:
		mode = mode2_roll
	var ng_name: String = String(ContentDB.get_skill("91").get("name", "六如"))
	var flhs4: bool = false
	var flhs5: bool = false
	if not is_bz7:
		var show_lr: bool = true
		if mode == 3 and flhs2 >= cap_v:
			show_lr = false
			if has143 and awk_lr == 2:
				mode = 1
				events_lr.append("林满如阴")
				if has140:
					ftsx = mini(ftsx + 1, cap_n)
		if mode == 3 and tianshu >= 8:
			flhs2 = mini(flhs2 + step, cap_v)
			if has140:
				ftsx = mini(ftsx + 1, cap_n)
			if show_lr:
				events_lr.append(ng_name + ("之真·其徐如林" if supreme else "之其徐如林"))
		elif mode == 2 and tianshu >= 10:
			events_lr.append(ng_name + "之不动如山")
			flhs4 = true
		elif mode != 2 and mode != 3:
			var go_lr: bool = (mode == 1 or _roll10(ctx.get("lrht_r1_roll10", -1)) < 5) if has143 \
					else _roll10(ctx.get("lrht_r1_roll10", -1)) < 6
			if go_lr and awk_lr == 2:
				events_lr.append(ng_name + "之难知如阴")
				flhs5 = true
	else:
		if _roll10(ctx.get("lrht_b7_roll10", -1)) < 5:
			mode = 3
		if mode == 3 and flhs2 >= cap_v:
			mode = 5
		if mode == 3 and tianshu >= 8:
			flhs2 = mini(flhs2 + step, cap_v)
			if has140:
				ftsx = mini(ftsx + 1, cap_n)
			events_lr.append("真·其徐如林" if supreme else "其徐如林")
		if (_roll10(ctx.get("lrht_b7_r4_roll10", -1)) < 4 or mode == 2) and tianshu >= 10:
			events_lr.append("不动如山")
			flhs4 = true
		var go_b7: bool = _roll10(ctx.get("lrht_b7_r3_roll10", -1)) < 3 or mode == 1 or mode == 5
		if not go_b7 and has143:
			go_b7 = _roll10(ctx.get("lrht_b7_r3b_roll10", -1)) < 3
		if go_b7 and awk_lr == 2:
			if mode == 5:
				events_lr.append("林满如阴")
			events_lr.append("难知如阴")
			flhs5 = true
	d["flhs2"] = flhs2
	d["ftsx"] = ftsx
	if flhs4:
		d["flhs4"] = 1
		if float(out_lr["hurt"]) > 30.0 and (supreme or (not bool(ctx.get("major_weakspot2", false)) \
			and int(ctx.get("ws_tier", 0)) != 2)):
			out_lr["hurt"] = 30.0
	if flhs5:
		a["_attack_interrupted"] = true
		if not bool(ctx.get("dzxy", false)) and not bool(ctx.get("ldjx", a.get("ldjx", false))) and int(ctx.get("zddh", ctx.get("warid", -1))) != 128:
			a["_yin_stop_zyhb"] = true
		d["flhs5"] = 1
		d["ryid"] = pid_lr
	out_lr["flhs4"] = flhs4
	out_lr["flhs5"] = flhs5
	out_lr["mode"] = mode
	return out_lr

## Round 84：命中化解标志（War_WugongHurtLife _t0[291]，src: 109255-109533）
##   气攻≤气防 → 化解值 = 气防-气攻（ID64 再扣 空明 hapo KMHT）；下列情况置 1：
##   ID37+DYSZ / 太极真义·四两拨千斤 / 556 参悟44 / 刀体禅心·盖世无双（26+80 或 26+(49|128)+(66|163)）/
##   九阳金身（主运106+九阳境界+真阴+九阳2）/ 易筋真谛（ID114 或 主运108+…）/ ID679 九影>7 / 受伤≤30 /
##   主角不动如山；傲世狂刀 BPQF / YYBJ>10 / XYHQ==2 / ID679 九影==9 / XLQB==4 / 临时气攻>2000(非主运95) 清 0；
##   至尊+主角不动如山 再置 1。返回 {neutral: int, events: Array}
static func calc_hit_neutralized(a: Dictionary, d: Dictionary, ctx: Dictionary, hurt: float) -> Dictionary:
	var base_ne: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var pid_a: int = _unit_pid(a)
	var pid_d: int = _unit_pid(d)
	var events_ne: Array = []
	var ang_ne: float = float(int(ctx.get("ang", 0)))
	var dng_ne: float = float(int(ctx.get("dng", 0)))
	var excess: float = ang_ne - dng_ne
	if match_id(pid_d, 64, base_ne):
		excess -= float(int(d.get("kmht", 0)))
	var neutral: int = 0 if excess > 0.0 else int(-excess)
	# [2311] ID37 + DYSZ
	if match_id(pid_d, 37, base_ne) and int(ctx.get("dysz", 0)) == 1:
		neutral = 1
		ctx["dysz"] = 0
	# [2314] 太极真义 / 铜头铁骨
	if int(d.get("taiji_ao", 0)) == 1 or bool(d.get("tttb", false)):
		neutral = 1
	# [2316] 刀体禅心 / 盖世无双
	var rp_ne: Dictionary = _unit_person_dict(d)
	var apt_ne: int = int(rp_ne.get("资质", d.get("talent", 50)))
	if passive_person_kf(d, 26):
		if passive_person_kf(d, 80):
			var apt_g: int = 100 if match_id(pid_d, 69, base_ne) else apt_ne
			if passive_jlsd(d, 0, 25 + int(floorf(float(apt_g) / 4.0)), base_ne,
					int(ctx.get("gsws_roll100", -1))):
				neutral = 1
				events_ne.append("盖世无双")
		elif (passive_person_kf(d, 49) or passive_person_kf(d, 128)) \
				and (passive_person_kf(d, 66) or passive_person_kf(d, 163)):
			if passive_jlsd(d, 0, 25 + int(floorf(float(101 - apt_ne) / 4.0)), base_ne,
					int(ctx.get("dtcx_roll100", -1))):
				neutral = 1
				events_ne.append("刀体禅心")
	# [2328] 九阳金身
	if passive_curr_ng(d, 106, base_ne) and bool(d.get("jyfxbh", _raw_props(d).get("jyfxbh", false))) \
			and passive_true_nl(d, 1, base_ne) and int(rp_ne.get("九阳", 0)) == 2:
		neutral = 1
	# [2333] 易筋真谛
	var yjzd: bool = false
	if match_id(pid_d, 114, base_ne):
		yjzd = true
	elif passive_curr_ng(d, 108, base_ne):
		if passive_jlsd(d, 0, 30, base_ne, int(ctx.get("yjzd_roll100", -1))):
			yjzd = true
		elif match_id(pid_d, 149, base_ne) \
				and passive_jlsd(d, 0, 10, base_ne, int(ctx.get("yjzd_roll100b", -1))):
			yjzd = true
		elif passive_true_nl(d, 2, base_ne) and passive_person_kf(d, 85) \
				and passive_jlsd(d, 45, 60, base_ne, int(ctx.get("yjzd_roll100c", -1))):
			yjzd = true
	if yjzd:
		neutral = 1
		events_ne.append("易筋真谛")
	# [2343] 守方 ID679 螺旋九影 >7
	if match_id(pid_d, 679, base_ne) and int(d.get("lxjq", 0)) > 7:
		neutral = 1
	# [2348] 受伤 ≤30
	if hurt <= 30.0:
		neutral = 1
	# [2352] 主角不动如山
	var is_zj_d: bool = match_zj(pid_d, base_ne)
	var flhs4_d: bool = int(d.get("flhs4", 0)) > 0
	if is_zj_d and flhs4_d:
		neutral = 1
	# [2357] 破化解
	var tmp200: int = int(a.get("tmp200", 0))
	var break_ne: bool = int(a.get("bpqf", 0)) == 1 or int(ctx.get("yybj", a.get("yybj", 0))) > 10 \
			or int(a.get("xyhq", 0)) == 2 or int(a.get("lxjq", 0)) == 9 \
			or int(ctx.get("xlqb", 0)) == 4 or (tmp200 > 2000 and not passive_curr_ng(a, 95, base_ne))
	if break_ne:
		neutral = 0
	# [2358] 至尊 + 主角不动如山
	if is_zj_d and flhs4_d and int(base_ne.get("至尊", 0)) == 1:
		neutral = 1
	return {"neutral": neutral, "events": events_ne}

## Round 84：化解门控的命中后链（src: 109534-110040）
##   · ID188 九出十三归/九九归一/精打细算：伤害%9==0 → floor(伤害/9*13)；个位 9 → 守方 NQBZ；
##     六如觉醒1 时 +1 再尝试；三连且目标未记录 → NQBZ、LQZ=0、化解清 0
##   · 受击集气延迟（化解==0 且受伤>0、敌方、守方无 Buff_AZYR）：
##     extra = 队内守方且难度>3：伤害×0.6；+ 攻方556参悟2(棒类)：×0.3；守方习得101 → 0；
##     + 攻方主运103：×0.6 / 习得103：×0.3；+ 攻方170：×0.4；主运103+觉醒62：×1.5；守方主运101 或 九阳境界 → 0；
##     val = floor((气攻-气防)/div + extra)，div：难度1→9/2→8/3→7/4→7/其余5，非队内 10；
##     太玄经（主运102 或 ID680+习得102）JLSD(30,70)：val = -floor(val/2)「太玄之轻」并置化解；
##     val 夹取 [-500,1000]，守方集气条 -floor(val)
##   · 命中内伤（化解==0 且受伤>0、敌方、无 MYNS/SXMNS/ZMSZ）：
##     base = myrnd(伤害/16)（非队内）或 myrnd(伤害/8)（队内），攻方 ID80 翻倍；攻方18 ×1.5、守方18 /2、
##     太极传人5 /2、标准8 ×0.7、守方12 老而弥坚 ×0.5、主运 96/97 ×0.4、95/100/104 ×0.7、
##     108↔85 互习得 ×0.7、556 参悟40 ×0.1×(10-层)、守方102 满怒 /2、攻方102 满怒 ×1.3、防具59 -5-floor(/8)
##   · 云淡风轻：化解>0 且受伤>50、武功36、攻方 ID172 → 伤害 += floor(气攻×0.05)
##   返回 {hurt, time_penalty, injury, events, neutral}
static func apply_hit_aftermath(a: Dictionary, d: Dictionary, ctx: Dictionary, sk_dict: Dictionary,
		hurt: float, neutral: int) -> Dictionary:
	var base_am: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var pid_a: int = _unit_pid(a)
	var pid_d: int = _unit_pid(d)
	var events_am: Array = []
	var out_hurt: float = hurt
	var neutral_am: int = neutral
	var enemy_am := is_enemy_hit(a, d, ctx)
	var difficulty_am: int = maxi(1, int(ctx.get("difficulty", 1)))
	var excess_am := maxf(0.0, float(ctx.get("ang", 0)) - float(ctx.get("dng", 0)))
	if match_id(pid_d, 64, base_am):
		excess_am = maxf(0.0, excess_am - float(d.get("kmht", 0)))
	var in_team_d: bool = bool(d.get("is_party", ctx.get("defender_in_party", String(d.get("team", "")) == "ally")))
	# ID188 精打细算
	if match_id(pid_a, 188, base_am) and out_hurt > 0.0:
		var cnt88: int = 0
		if int(out_hurt) % 9 == 0:
			events_am.append("九出十三归")
			out_hurt = float(floorf(out_hurt / 9.0 * 13.0))
			cnt88 += 1
		if digit_value(int(out_hurt), 1) == 9:
			events_am.append("九九归一")
			d["nqbz"] = 1
			cnt88 += 2
		if int(_unit_person_dict(a).get("六如觉醒", 0)) == 1:
			if cnt88 != 3:
				out_hurt += 1.0
				if cnt88 == 1:
					if digit_value(int(out_hurt), 1) == 9:
						events_am.append("九九归一")
						d["nqbz"] = 1
						cnt88 += 2
						events_am.append("精打细算")
				elif cnt88 == 2:
					if int(out_hurt) % 9 == 0:
						events_am.append("九出十三归")
						out_hurt = float(floorf(out_hurt / 9.0 * 13.0))
						cnt88 += 1
						events_am.append("精打细算")
				else:
					if int(out_hurt) % 9 == 0:
						events_am.append("九出十三归")
						out_hurt = float(floorf(out_hurt / 9.0 * 13.0))
						cnt88 += 1
					if digit_value(int(out_hurt), 1) == 9:
						events_am.append("九九归一")
						d["nqbz"] = 1
						cnt88 += 1
					if cnt88 > 0:
						events_am.append("精打细算")
		var pczt_v: Variant = a.get("pczt", [])
		var pczt88: Array = pczt_v if pczt_v is Array else []
		var recorded88: bool = pczt88.has(pid_d)
		if cnt88 == 3 or recorded88:
			if not recorded88:
				pczt88.append(pid_d)
				a["pczt"] = pczt88
			# [2393] 化解值只保留 1，其余清 0；[2395] 守方怒气封闭并清怒
			neutral_am = 1 if neutral_am == 1 else 0
			d["nqbz"] = 1
			d["rage"] = 0
			d["lqz"] = 0
	# 受击集气延迟
	var time_penalty: int = 0
	if neutral_am == 0 and out_hurt > 0.0 and enemy_am and not bool(d.get("buff_azy_r", d.get("buff_azyr", false))):
		var extra_am: float = 0.0
		if in_team_d and difficulty_am > 3:
			extra_am = out_hurt * 0.6
		var rp_a_am: Dictionary = _unit_person_dict(a)
		if match_id(pid_a, 556, base_am) and int(rp_a_am.get("参悟2", 0)) > 0 \
				and bool(ctx.get("attacker_stick_type1", false)):
			extra_am += out_hurt * 0.3
		if passive_person_kf(d, 101):
			extra_am = 0.0
		var a_ng103: bool = passive_curr_ng(a, 103, base_am)
		if a_ng103:
			extra_am += out_hurt * 0.6
		elif passive_person_kf(a, 103):
			extra_am += out_hurt * 0.3
		if match_id(pid_a, 170, base_am):
			extra_am += out_hurt * 0.4
		if a_ng103 and match_id_awakened(pid_a, 62, 1, base_am, _personal_awakening(a)):
			extra_am *= 1.5
		if passive_curr_ng(d, 101, base_am) or bool(d.get("jyfxbh", _raw_props(d).get("jyfxbh", false))):
			extra_am = 0.0
		var div_am: int = 5
		match difficulty_am:
			1: div_am = 9
			2: div_am = 8
			3: div_am = 7
			4: div_am = 7
		if not in_team_d:
			div_am = 10
		var val_am: float = floorf(excess_am / float(div_am) + extra_am)
		if (passive_curr_ng(d, 102, base_am) or (match_id(pid_d, 680, base_am) and passive_person_kf(d, 102))) \
				and passive_jlsd(d, 30, 70, base_am, int(ctx.get("txzq_roll100", -1))):
			val_am = -floorf(val_am / 2.0)
			events_am.append("太玄之轻")
			neutral_am = 1
		val_am = clampf(val_am, -500.0, 1000.0)
		time_penalty = int(floorf(val_am))
	# 命中内伤
	var injury: int = 0
	if neutral_am == 0 and out_hurt > 0.0 and enemy_am \
			and not (_unit_flag(d, "MYNS") or _unit_flag(d, "SXMNS") or _unit_flag(d, "ZMSZ")) \
			and bool(ctx.get("allow_effects", true)):
		var rp_d_am: Dictionary = _unit_person_dict(d)
		var base_in: float = myrnd(out_hurt / (8.0 if in_team_d else 16.0))
		if match_id(pid_a, 80, base_am):
			base_in = myrnd(out_hurt * 2.0 / (8.0 if in_team_d else 16.0))
		if match_id(pid_a, 18, base_am):
			base_in = floorf(base_in * 1.5)
		if match_id(pid_d, 18, base_am):
			base_in = floorf(base_in / 2.0)
		# 109893–109903：太极内伤只减半一次，早于防具减免。
		var ih_mult_am: float = passive_inflict_hurt_mult(d, base_am)
		if ih_mult_am != 1.0:
			base_in = floorf(base_in * ih_mult_am)
		if match_bz(pid_d, 8, base_am):
			base_in = floorf(base_in * 0.7)
		if match_id(pid_d, 12, base_am) and int(d.get("ywmj", 0)) == 1:
			base_in = floorf(base_in * 0.5)
		var d_ng_am: int = int(rp_d_am.get("主运内功", 0))
		if d_ng_am == 96 or d_ng_am == 97:
			base_in = floorf(base_in * 0.4)
		elif d_ng_am == 95 or d_ng_am == 100 or d_ng_am == 104:
			base_in = floorf(base_in * 0.7)
		if (passive_curr_ng(d, 108, base_am) and passive_person_kf(d, 85)) \
				or (passive_curr_ng(d, 85, base_am) and passive_person_kf(d, 108)):
			base_in = floorf(base_in * 0.7)
		if match_id(pid_d, 556, base_am) and int(rp_d_am.get("参悟40", 0)) > 0:
			base_in = floorf(base_in * 0.1 * float(10 - int(rp_d_am.get("参悟40", 0))))
		# 109972–109992 枯减伤在未暴怒时，荣增伤在暴怒时。
		if match_id(pid_d, 102, base_am) and int(d.get("lqz", d.get("rage", 0))) != 100:
			base_in = floorf(base_in * 0.5)
		if match_id(pid_a, 102, base_am) and int(a.get("lqz", a.get("rage", 0))) == 100:
			base_in = floorf(base_in * 1.3)
		if int(rp_d_am.get("防具", 0)) == 59:
			base_in = base_in - 5.0 - floorf(base_in / 8.0)
		if base_in > 0.0:
			injury = int(base_in)
			events_am.append("内伤+%d" % injury)
	# 云淡风轻
	if neutral_am > 0 and out_hurt > 50.0 and int(sk_dict.get("id", 0)) == 36 \
			and match_id(pid_a, 172, base_am):
		out_hurt += floorf(float(int(ctx.get("ang", 0))) * 0.05)
		events_am.append("云淡风轻")
	return {"hurt": out_hurt, "time_penalty": time_penalty, "injury": injury,
		"events": events_am, "neutral": neutral_am}

## Round 88：命中中毒精确链（War_WugongHurtLife 115095-115172）。
##   抗毒 = 守方抗毒能力；DrugLY +200 / DrugNH +100 / DrugHL +50（互斥，按 LY>NH>HL 优先）。
##   基数 = 截断(级数 × 武功「敌人中毒点数」 + 5 × 攻方「攻击带毒」)
##   毒量 = 截断(基数 / 10 - 抗毒 - 守方内力 / 150)
##   门槛：毒量 > 0 且 化解（_t0[291]）== 0 且 攻方非 ID48 且 敌对（IsEnemy）。
##   ID102：守方未暴怒 → 毒量 ×0.5；攻方暴怒 → 毒量 ×1.3。
##   实际增量 = myrnd(毒量)（截断(毒量) ≤ 1 → 0；否则 random(截断(毒量/2), 截断(毒量))）。
##   级数 level_2 = 990<=kungfulv ? 11 : 截断(kungfulv/100)+1，并按内力不足逐级下探（affordable_level）。
##   末尾清零（115172-115190）：守/攻方带 ZMSZ 或 SXMZD 或 ID53 觉醒 1 → 中毒程度清零。
##   本引擎未建模 NZQK/TBLJ（内讧/同盟），IsEnemy 以队伍不同近似。
## ctx: base；可用覆盖 poison_myrnd（直接给实际增量）。返回 {poison, base, raw, clear_d, clear_a, events}
static func apply_hit_poison(a: Dictionary, d: Dictionary, ctx: Dictionary, sk_dict: Dictionary, neutral: int) -> Dictionary:
	var out: Dictionary = {"poison": 0, "base": 0, "raw": 0, "clear_d": false, "clear_a": false, "events": []}
	if a.is_empty() or d.is_empty():
		return out
	var base_p: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var pid_a: int = _unit_pid(a)
	var pid_d: int = _unit_pid(d)
	var events: Array = []
	var rp_a: Dictionary = _raw_props(a)
	var rp_d: Dictionary = _raw_props(d)
	var anti: int = int(d.get("antipoison", rp_d.get("抗毒能力", 0)))
	if drug_has(d, "LY"):
		anti += 200
	elif drug_has(d, "NH"):
		anti += 100
	elif drug_has(d, "HL"):
		anti += 50
	var kflv: int = int(ctx.get("kungfulv", a.get("skill_raw_level", a.get("skill_level", 1))))
	var mp_a: int = int(a.get("mp", rp_a.get("内力", 0)))
	var lv: int = affordable_level(kflv, mp_a, mp_cost_of(sk_dict, pid_a, base_p))
	var sk_poison: int = skill_jy_int(sk_dict, "敌人中毒点数", 0)
	var atk_poison: int = int(rp_a.get("攻击带毒", a.get("atk_poison", 0)))
	var base_v: int = int(floorf(float(lv * sk_poison + 5 * atk_poison)))
	var mp_d: int = int(d.get("mp", rp_d.get("内力", 0)))
	var raw: int = int(floorf(float(base_v) / 10.0 - float(anti) - float(mp_d) / 150.0))
	out["base"] = base_v
	out["raw"] = raw
	var enemy := is_enemy_hit(a, d, ctx)
	if raw > 0 and neutral == 0 and not match_id(pid_a, 48, base_p) and enemy:
		if match_id(pid_d, 102, base_p) and int(d.get("lqz", d.get("rage", 0))) != 100:
			raw = int(floorf(float(raw) * 0.5))
		if match_id(pid_a, 102, base_p) and int(a.get("lqz", a.get("rage", 0))) == 100:
			raw = int(floorf(float(raw) * 1.3))
		if raw > 0:
			var amt: int = 0
			var ov_v: Variant = ctx.get("poison_myrnd", null)
			if ov_v != null:
				amt = int(ov_v)
			else:
				amt = int(myrnd(float(raw)))
			if amt > 0:
				out["poison"] = amt
				events.append("中毒+%d" % amt)
	if _unit_flag(d, "ZMSZ") or _unit_flag(d, "SXMZD")             or match_id_awakened(pid_d, 53, 1, base_p, _personal_awakening(d)):
		out["clear_d"] = true
	if _unit_flag(a, "ZMSZ") or _unit_flag(a, "SXMZD")             or match_id_awakened(pid_a, 53, 1, base_p, _personal_awakening(a)):
		out["clear_a"] = true
	out["events"] = events
	return out


## War_WugongHurtLife 的核心链（不含逐人物/逐状态特例，见下方 ID_* 表与 TODO 列表）。
## a: 攻击方字典；d: 防御方字典；ctx 键见下。返回 {hurt: float, crit: bool, steps: PackedStringArray}
## src: dream_v2.lua:98026-98380, 101095-101171
# War_WugongHurtLife 100172–100230. ACT is shared by every target of one swing.
static func followup_multiplier(a: Dictionary, sid: int, ctx: Dictionary) -> float:
	var act := int(ctx.get("act", ctx.get("actz", 1)))
	if act <= 1 or act == 99:
		return 1.0
	if int(a.get("xyjf", 0)) == 1:
		return 1.1
	var pid := _unit_pid(a)
	var base: Dictionary = ctx.get("base", {})
	if sid in [49, 62] or _pid_in_list(pid, [27, 138], base) or (sid == 7 and match_id(pid, 171, base)):
		return 1.0
	if (pid >= 0 and int(ctx.get("xnhyp_pid", a.get("xnhyp", -1))) == pid) or bool(ctx.get("ldjx", a.get("ldjx", false))):
		return 1.0
	if bool(ctx.get("tsfj", a.get("tsfj", false))) or bool(a.get("tjfj", false)) or bool(a.get("dgfj", false)) or bool(a.get("aqkb", false)) or bool(a.get("qsj", false)):
		return 1.0
	if int(ctx.get("wtkm", a.get("wtkm", 0))) == 2 and match_id_awakened(pid, 64, 1, base, _personal_awakening(a)):
		return 1.0
	return 0.7

# Lua 124643–124649, 104210–104220. The two truncations are independent.
static func mastery_and_defense_damage(a: Dictionary, d: Dictionary, base: Dictionary, hurt: float, defense: float) -> float:
	var mastered := float(get_extrm_kf_num(a))
	if match_bz(_unit_pid(a), 6, base):
		mastered *= 0.5
	var rate := 0.01 if match_bz(_unit_pid(d), 6, base) else 0.04
	var subtotal := int(hurt * (1.0 + rate * (mastered - get_extrm_kf_num(d))))
	return float(int(subtotal * (1.0 - defense / 5000.0)))

static func hurt_life(a: Dictionary, d: Dictionary, ctx: Dictionary) -> Dictionary:
	var cast_guards: Array = ctx.get("cast_visual_guards", [])
	var steps := PackedStringArray()
	var txwz: Array[String] = []
	var wghurt := float(int(ctx.get("power", 0))) / 3.0
	var hurt := wghurt
	steps.append("威力/3=%.2f" % wghurt)
	var base_hl: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var pid_a_hl: int = _unit_pid(a)
	var pid_d_hl: int = _unit_pid(d)
	# Round 76：在 calc_shaqi 可能重算 attacker_special_bonus 之前先快照故弄玄虚标记
	var gnxx_a_hl: bool = int(a.get("gnxx", 0)) == 1
	var awk_d_hl: int = _personal_awakening(d)
	# Round 84：不动如山 FLHS4 为逐次受击标志（原版 War_WugongHurtLife 末尾清零）
	d.erase("flhs4")
	var att_party: bool = bool(ctx.get("attacker_in_party", ctx.get("attacker_in_team", true)))
	var def_party: bool = bool(ctx.get("defender_in_party", ctx.get("defender_in_team", false)))

	var raw_attack := int(a.get("atk", 0))
	if int(a.get("ysfxj", 0)) == 1: raw_attack = maxi(raw_attack, int(a.get("agi", 0)))
	var atk := float(raw_attack) + float(int(a.get("atk_jc", 0)))
	var def := float(int(d.get("def", 0))) + float(int(d.get("def_jc", 0)))
	# 98070–98082 情侣攻防在破甲和人物倍率之前计入。
	var companions: Array = ctx.get("units", [])
	var war := int(ctx.get("zddh", 0))
	atk += companion_bonus(pid_a_hl, companions, "attack", base_hl, war)
	def += companion_bonus(pid_d_hl, companions, "defense", base_hl, war)

	# src: dream_v2.lua:98106-98112  match_ID(pid,158) → atk*1.2
	if match_id(pid_a_hl, 158, base_hl):
		atk = floorf(atk * 1.2)

	# src: dream_v2.lua:98118-98130  破甲/威力欠缺状态（WLQQ>1→def*0.9；PJZT→def*0.8）
	if int(d.get("wlqq", 0)) > 1:
		def = def * 0.9
	if int(d.get("pjzt", 0)) != 0:
		def = def * 0.8

	var difficulty := int(ctx.get("difficulty", 1))
	if difficulty <= 0:
		difficulty = 1
	var ang := float(int(ctx.get("ang", 0)))
	var dng := float(int(ctx.get("dng", 0)))
	var my_wuxue := float(int(ctx.get("my_wuxue", 0)))
	var enemy_wuxue := float(int(ctx.get("enemy_wuxue", 0)))
	var sk_dict: Dictionary = ctx.get("skill_dict", {}) if ctx.get("skill_dict", null) is Dictionary else {}
	# 98171 的攻击比值只使用本段气攻，兵器系数另在本系乘区结算。
	# Round 84：五意尽失 JJJP（src: 109232-109238 / 100342-100362）：攻方 JJJP 2..6 且本次武功种类==JJJP-1 → 精通减半；
	# 守方 JJJP==7 → 气防减半；独孤九剑招式 2..6 且守方 JJJP==招式 → 守方该类精通减半（以守方武学项近似，src: 100540-100593）
	var sk_id84: int = int(sk_dict.get("id", 0))
	var sk_kind84: int = true_kf_kind(sk_dict, sk_id84, pid_a_hl, base_hl)

	# Round 92：IsEnemy()（96884-96895）——同阵营时仅内讧（NZQK>0）或 TBLJ 视为敌方
	var is_enemy84 := is_enemy_hit(a, d, ctx)
	if is_enemy84 and int(d.get("jjjp", 0)) == 7:
		dng = floorf(dng * 0.5)
	var jjzs84: int = int(ctx.get("jjzs", a.get("jjzs", 0)))
	var jj_half84: bool = is_enemy84 and sk_id84 == 47 and jjzs84 >= 2 and jjzs84 <= 6 			and int(d.get("jjjp", 0)) == jjzs84
	if jj_half84:
		enemy_wuxue = floorf(enemy_wuxue * 0.5)
	var ang_eff := ang

	# src: dream_v2.lua:98142-98152  非队友：hurt*1.2+30，t 由难度决定
	var t2 := 1.0
	if not bool(ctx.get("attacker_in_team", true)):
		hurt = hurt * 1.2 + 30.0
		t2 = 1.2 if difficulty == DIFF_EASY else 2.0
		steps.append("非队友加成 → %.2f" % hurt)

	var hurt3 := hurt + (my_wuxue - enemy_wuxue) / 2.0
	var atk2 := atk + getnl(int(a.get("mp", 0)), int(a.get("mp_max", 0))) / 50.0
	var hurt4 := hurt3 + t2 * atk2 / 3.0

	# src: dream_v2.lua:98158-98172  防御方 t_3 与 def_2
	var t3 := 1.0
	if not bool(ctx.get("defender_in_team", false)):
		t3 = 1.2 if difficulty == DIFF_EASY else 2.0
	var atk3 := atk2 + my_wuxue + ang_eff / 20.0
	var def2 := (def + getnl(int(d.get("mp", 0)), int(d.get("mp_max", 0))) / 40.0 + enemy_wuxue) * t3
	# 灼烧降低守方防御（src: dream_v2_zh.lua:98173-98197）：>0 ×0.9，>30 ×0.8；觉醒48 反向 1.2/1.3
	var d_burn_hl: int = int(d.get("burn_deg", 0))
	if d_burn_hl > 0:
		if match_id_awakened(pid_d_hl, 48, 1, base_hl, awk_d_hl):
			def2 *= 1.3 if d_burn_hl > 30 else 1.2
		else:
			def2 *= 0.8 if d_burn_hl > 30 else 0.9
	steps.append("攻=%.2f 防=%.2f" % [atk3, def2])

	# src: dream_v2.lua:98180  hurt_5 = hurt_4 * atk_3 / (atk_3 + def_2)
	var denom := atk3 + def2
	var hurt5 := 0.0
	if denom > 0.0:
		hurt5 = hurt4 * atk3 / denom
	steps.append("比例伤害=%.2f" % hurt5)

	# src: dream_v2_zh.lua:98208（体力差而非品德差）
	var sta_a := float(int(a.get("stamina", 100)))
	var sta_d := float(int(d.get("stamina", 100)))
	var hurt6 := 0.0
	# Round 67：ID567 百战百胜（BZBS）伤害公式改版（src: 98199-98211）：
	#   体力项改为 (100 - 守方体力)/5，真内伤/真毒只计守方。
	if match_id(pid_a_hl, 567, base_hl) \
			and (int(a.get("bzbs", 0)) != 0 or _unit_flag(a, "bzbs")):
		hurt6 = hurt5 - def2 / 5.0 - dng / 30.0 \
			+ (100.0 - sta_d) / 5.0 \
			+ float(status_true_ns(d, base_hl)) / 3.0 \
			+ float(status_true_poison(d, base_hl)) / 2.0
	else:
		hurt6 = hurt5 - def2 / 5.0 - dng / 30.0 \
			+ (sta_a - sta_d) / 5.0 \
			+ float(status_true_ns(d, base_hl) - status_true_ns(a, base_hl)) / 3.0 \
			+ float(status_true_poison(d, base_hl) - status_true_poison(a, base_hl)) / 2.0

	# src: dream_v2_zh.lua:98221-98301  装备攻防波动 myrnd
	var atk_slots: Variant = a.get("equip_atk_slots", [])
	if atk_slots is Array:
		for v_atk in atk_slots:
			var av := int(v_atk)
			if av > 0:
				hurt6 += myrnd(float(av))
	var def_slots: Variant = d.get("equip_def_slots", [])
	if def_slots is Array:
		for v_def in def_slots:
			var dv := int(v_def)
			if dv > 0:
				hurt6 -= myrnd(float(dv))

	# 98307–98334 距离衰减（只对队友攻击者；天罗地网 141 主运无视距离衰减）
	var att_team := bool(ctx.get("attacker_in_team", true))
	var row_depth := int(ctx.get("gsdn", 0))
	var skip := row_depth != 0 or _pid_in_list(pid_a_hl, [585, 586, 587], base_hl)
	if match_id(pid_a_hl, 55, base_hl) and int(a.get("zbss", 0)) > 0:
		skip = true
	var use_distance := att_team and not skip and not bool(a.get("ignore_distance", false)) \
			and not passive_curr_qg(a, 141, base_hl)
	var f := distance_factor(int(ctx.get("offset", 0))) if use_distance else 1.0
	var defense_script: Script = load("res://scripts/battle/battle_rules.gd")
	var reduce_gender := TalentDefense.gender_reduction(defense_script, a, d, base_hl)
	# 99062–99084 乘八成后立即截断，先于 XTLS、唐沛、内伤、连击、保底和极数防御。
	if reduce_gender:
		if use_distance:
			hurt6 *= f
			steps.append("距离×%.2f" % f)
		hurt6 = float(int(hurt6 * 0.8))
		steps.append("性别减伤×0.8 → %.2f" % hurt6)
	var xtls_active := a.has("xtls") or d.has("xtls")
	if xtls_active:
		hurt6 = xtls_damage(a, d, hurt6, base_hl, false, bool(ctx.get("commit_hit", false)))
	if TalentAttack.tangpei_hit(defense_script, a, ctx):
		hurt6 = float(int(hurt6 * 1.14))
		ang += 700.0
		ctx["ang"] = ang
		steps.append("甘霖惠七省")
	if use_distance and not reduce_gender:
		hurt6 *= f
		steps.append("距离×%.2f" % f)

# Round 90：破绽链（War_WugongHurtLife 104222-104880）；原版位于 ID588/四状态/ID114 之前，
	#   故乘区在此处应用（场景已提前判定并缓存 ctx["ws_judge"]，避免重复 roll 与重复副作用）
	var ws90: Dictionary = {}
	var ws90_v: Variant = ctx.get("ws_judge", null)
	if ws90_v is Dictionary and not (ws90_v as Dictionary).is_empty():
		ws90 = ws90_v as Dictionary
	else:
		ws90 = weakspot_judge(a, d, ctx, sk_dict)
	# 99260–99269：斗转先按原伤害截断，再给后续判定追加气攻。
	var dzxy_rate := int(ctx.get("dzxylv", 0))
	if bool(ctx.get("dzxy", false)) and dzxy_rate > 10:
		hurt6 = float(int(hurt6 * dzxy_rate / 100.0))
		ang += dzxy_rate * 10
		ctx["ang"] = int(ang)
		steps.append("斗转×%d%% → %.2f" % [dzxy_rate, hurt6])
	# 受伤程度增减伤（仅队伍成员，src: dream_v2_zh.lua:99305-99317）
	#   攻方受伤 → 伤害 ×(1 - 受伤*0.002)；守方受伤 → 伤害 ×(1 + 受伤*0.0015)
	if att_party:
		var a_hurt_hl: int = int(a.get("hurt_deg", 0))
		hurt6 = float(int(hurt6 * (1.0 - float(a_hurt_hl) * 0.002)))
		if a_hurt_hl > 0:
			steps.append("攻方内伤减伤 → %.2f" % hurt6)
	if def_party:
		var d_hurt_hl: int = int(d.get("hurt_deg", 0))
		hurt6 = float(int(hurt6 * (1.0 + float(d_hurt_hl) * 0.0015)))
		if d_hurt_hl > 0:
			steps.append("守方内伤增伤 → %.2f" % hurt6)
	if int(ctx.get("zddh",-1)) in [171,314] and pid_d_hl == 60:
		hurt6 = float(int(hurt6 * 1.1)) # 99354–99362
	# Lua 98336–98379. Armor break is granted after this blow's defense snapshot.
	if sk_id84 == 181 and hurt6 > 0.0 and match_id(pid_a_hl,151,base_hl) and is_enemy_hit(a,d,ctx) and bool(ctx.get("allow_effects",true)):
		var armor_chance := 50 if int(a.get("rage",0)) == 100 else 30
		if passive_jlsd(a,10,armor_chance,base_hl,int(ctx.get("pjzt_roll100",-1))):
			nil_add_set(d,"pjzt",30,60)
			txwz.append("破甲")
	var followup := followup_multiplier(a, sk_id84, ctx)
	if followup != 1.0:
		hurt6 = float(int(hurt6 * followup))
		steps.append("连击段×%.1f → %.2f" % [followup,hurt6])
	# 100032、100050：魂系一刀破如阴及无根无形在标准天赋和伤害下限之前截断。
	var tj_hurt_mult := float(ctx.get("tai_ji_hurt_mult", 1.0))
	if tj_hurt_mult != 1.0:
		hurt6 = float(int(hurt6 * tj_hurt_mult))
		steps.append("太极减伤 → %.2f" % hurt6)
	if int(a.get("lxzq", 0)) == 1 and match_bz(pid_a_hl, 1, base_hl): hurt6 = floorf(hurt6 * 1.33)
	if int(a.get("ajstg", 0)) == 1 and match_bz(pid_a_hl, 6, base_hl): hurt6 = floorf(hurt6 * 1.3)
	# 本系系数（100740-100940）：刀阵先逐层截断，标准5的有利差值留到 103938 处理。
	var coeff: Dictionary = ws90.get("mastery", {})
	var formation: Dictionary = coeff.get("formation", {})
	if not formation.is_empty():
		var layers := int(formation.extra)
		if formation.defending:
			for _i in range(layers):
				hurt6 = float(int(hurt6 * 0.9))
			dng = (dng if dng > 0.0 else calc_defense_qi(a, d, ctx)) + 200.0 * layers
			ctx["dng"] = int(dng)
			txwz.append("四象刀阵抵御")
			cast_guards.append("四象刀阵抵御")
		else:
			for _i in range(layers):
				hurt6 = float(int(hurt6 * 1.1))
			ang = (ang if ang > 0.0 else _fallback_attack_qi(a, ctx, sk_dict)) + 100.0 * layers
			ctx["ang"] = int(ang)
			txwz.append("四象刀阵加力")
	var ratio := float(coeff.get("ratio", 1.0))
	var mastery_adv_pct := int((ratio - 1.0) * 100.0)
	if not coeff.is_empty() and not bool(coeff.late):
		hurt6 *= ratio
		steps.append("本系系数×%.3f → %.2f" % [ratio, hurt6])
	# 100942–100958 一阳指·登峰造极命中队友时先减内伤，普通一阳指不减。
	if int(a.get("ypyy", 0)) == 2 and bool(ctx.get("commit_hit", false)) and not is_enemy_hit(a, d, ctx):
		d["hurt_deg"] = maxi(0, int(d.get("hurt_deg", 0)) - 20)
	# Round 87：ID672 罩门 ZMBP（src: 100986-101095）。基准 _t0[557] = 攻_3/7 + 武功威力/3/5 + random(5)（攻方非队内 ×1.4）；
	#   守方 ID672：非队内 → 伤害 >= 基准+50 时 20%（random(100)<21）或 ZMBP 已为 1 → ZMBP=1「击中罩门」（不减伤），
	#   否则 ×0.85；伤害 < 基准+50 → 压到 基准×0.7。队内 ID672：阈值 30、否则 ×0.9、低于阈值 基准×0.8（已挂判定为真值）。
	#   ZMBP 的消费端见 apply_jingang_hujia（133+ID672+无 ZMBP → 水火不侵 0.8/0.8）。
	#   ZWQJ 仅在战286启用：阵眼以外的守方受击参考未破防伤害。
	hurt6 = TalentAttack.monks_damage(defense_script, a, d, hurt6, ctx, true)
	var ref557: float = atk3 / 7.0 + wghurt / 5.0 + float(_roll_n(ctx.get("zmbp_ref_rnd5", -1), 5))
	if not att_party:
		ref557 *= 1.4
	# Lua 101004–101026. Non-672 defenders have a minimum before the difficulty multiplier.
	if not match_id(pid_d_hl, 672, base_hl) and hurt6 < ref557:
		hurt6 = ref557
		steps.append("基础伤害下限 → %.2f" % hurt6)
	hurt6 = TalentDefense.formation_floor(defense_script, d, ctx, ref557, hurt6)
	if match_id(pid_d_hl, 672, base_hl):
		var zmbp_roll: int = _roll_n(ctx.get("zmbp_roll100", -1), 100)
		if not def_party:
			if hurt6 - 50.0 >= ref557:
				if zmbp_roll < 21 or int(d.get("zmbp", 0)) == 1:
					d["zmbp"] = 1
					txwz.append("击中罩门")
				else:
					hurt6 = floorf(hurt6 * 0.85)
					steps.append("罩门减伤×0.85 → %.2f" % hurt6)
			else:
				hurt6 = floorf(ref557 * 0.7)
				steps.append("罩门压制×0.7基准 → %.2f" % hurt6)
		else:
			if hurt6 - 30.0 >= ref557:
				if zmbp_roll < 21 or int(d.get("zmbp", 0)) != 0:
					d["zmbp"] = 1
					txwz.append("击中罩门")
				else:
					hurt6 = floorf(hurt6 * 0.9)
					steps.append("罩门减伤×0.9 → %.2f" % hurt6)
			else:
				hurt6 = floorf(ref557 * 0.8)
				steps.append("罩门压制×0.8基准 → %.2f" % hurt6)

	# 原版全局 0.7 系数（在最终难度倍率之前，对齐 War_WugongHurtLife）
	hurt6 = floorf(hurt6 * 0.7)
	steps.append("全局×0.7 → %.2f" % hurt6)

	# 7 档难度最终伤害倍率（对齐原版 dream_v2_zh.lua:101095-101171）
	var diff_mul: float = 1.0
	if not att_team:
		match difficulty:
			1: diff_mul = 0.60
			2: diff_mul = 0.80
			3: diff_mul = 1.10
			4: diff_mul = 1.20
			5: diff_mul = 1.30
			6: diff_mul = 1.50
			_: diff_mul = 1.60
	else:
		if difficulty <= 2:
			diff_mul = 0.90
		elif difficulty >= 6:
			diff_mul = 1.10
	hurt6 = float(int(hurt6 * diff_mul))
	# 重度流血（>80）守方承伤 ×1.1（src: 101172-101182）
	if int(d.get("bleed_deg", 0)) > 80:
		hurt6 = float(int(hurt6 * 1.1))
		steps.append("流血破绽×1.1 → %.2f" % hurt6)
	# 101328–101385：暴击按攻击段共骰，暴伤按目标计算，在极数、防御和破绽之前截断增量。
	var is_raging := int(a.get("rage", 0)) >= RAGE_MAX or bool(ctx.get("raging", false))
	var crit_roll_hit := bool(ctx.get("allow_crit", true)) and (TalentRates.critical_hit(a, ctx, defense_script) or (sk_id84 == 131 and _unit_flag(d, "HGSS")) or (CheatSystemScript.is_flag("always_crit_combo") and String(a.get("team", "")) == "ally"))
	var is_crit := crit_roll_hit and not match_id(pid_d_hl, 68, base_hl)
	# 98481–98523、115493–115501：九阳九阴齐备者在暴击分支获得双修保护。
	var dual_guard := crit_roll_hit and (int(ctx.get("slwx", 0)) == 2 or (passive_person_kf(d, 106) and passive_person_kf(d, 107)))
	if is_crit:
		var crit_ctx := ctx
		if dual_guard:
			crit_ctx = ctx.duplicate()
			crit_ctx["slwx"] = 2
		var bonus := TalentRates.critical_bonus(a, d, crit_ctx, defense_script)
		hurt6 += int(hurt6 * bonus * 0.01)
		txwz.insert(0, "击中要害！")
	elif is_raging and not bool(ctx.get("dzxy", false)) and not match_id(pid_d_hl, 68, base_hl):
		hurt6 += int(hurt6 * 0.1)
		steps.append("暴怒+10%% → %.2f" % hurt6)
	# 101590 乾坤聚气与气攻同一倍率，仅截断增量。
	var qk_layers := int(a.get("qkjq", 0))
	if qk_layers > 0 and not bool(ctx.get("ldjx", a.get("ldjx", false))) and not bool(ctx.get("tsfj", a.get("tsfj", false))):
		hurt6 = qkjq_ang_bonus(hurt6, qk_layers)
		steps.append("乾坤聚气 %d → %.2f" % [qk_layers, hurt6])
	if row_depth != 0:
		hurt6 = maxf(0.0, hurt6 + int(hurt6 * (0.10 if row_depth > 0 else 0.15) * row_depth))
		if row_depth > 0:
			ang = (ang if ang > 0 else _fallback_attack_qi(a, ctx, sk_dict)) + 500 * row_depth
			ctx["ang"] = int(ang)
		steps.append("隔山打牛 %d → %.2f" % [row_depth, hurt6])
	if xtls_active:
		hurt6 = xtls_damage(a, d, hurt6, base_hl, true, bool(ctx.get("commit_hit", false)))
	# 法无定法（102201-102222）：逐项截断增减量，守方气防增量取攻方已加成的气攻。
	var fw_a := int(ws90["fwdf_a"]) if ws90.has("fwdf_a") else _ws_fwdf(a, base_hl)
	var fw_d := int(ws90["fwdf_d"]) if ws90.has("fwdf_d") else _ws_fwdf(d, base_hl)
	if fw_a > 0 or fw_d > 0:
		var fw_ang := ang if ang > 0.0 else _fallback_attack_qi(a, ctx, sk_dict)
		if fw_a > 0:
			hurt6 += int(hurt6 * 0.08 * fw_a)
			fw_ang += int(fw_ang * 0.08 * fw_a)
			steps.append("法无定法攻方%d层 → %.2f" % [fw_a, hurt6])
		if fw_d > 0:
			hurt6 -= int(hurt6 * 0.08 * fw_d)
			var fw_dng := dng if dng > 0.0 else calc_defense_qi(a, d, ctx)
			ctx["dng"] = fw_dng + int(fw_ang * 0.08 * fw_d)
			steps.append("法无定法守方%d层 → %.2f" % [fw_d, hurt6])
		ctx["ang"] = int(fw_ang)
	if int(a.get("jsyx", 0)) == 1 and a.has("cell") and d.has("cell"):
		var offset: Vector2i = a.cell - d.cell
		if absi(offset.x) + absi(offset.y) <= 15:
			hurt6 = floorf(hurt6 * 1.05)
			ctx["ang"] = int(float(ctx.get("ang", ang)) * 1.1)
	# Round 51：683 应援 攻击/防御光环（src: 102464-102487）
	if int(a.get("gj_mjp", 0)) > 0:
		hurt6 = float(int(hurt6 * 1.2))
		steps.append("攻击光环 → %.2f" % hurt6)
	if int(d.get("fy_mjp", 0)) > 0:
		hurt6 = float(int(hurt6 * 0.8))
		steps.append("防御光环 → %.2f" % hurt6)
	# 102489–102494: 气劳 overwrites qi defense with 90% of damage at this stage.
	var labor_guard := int(hurt6 * 0.9) if int(d.get("wlqq", 0)) > 0 else -1
	# 102496–102517。先算气劳，再按第五、六层增加七伤拳伤害。
	if sk_id84 == 23 and int(a.get("wlqq", 0)) >= 5 and _pid_in_list(pid_a_hl, [8,13,186,600], base_hl):
		hurt6 = float(int(hurt6 * 1.14))
	var tao_hit := tao_on_hit(a, d, sk_id84, hurt6, ctx, txwz)
	hurt6 = float(tao_hit.hurt)
	# 102831–102857：96 习得神照经后每损失整 3% 生命，减伤或增伤 1%。
	# 双方都有时原版先算守方，再用截断后的数值计算攻方。
	if match_id(pid_d_hl, 96, base_hl) and passive_person_kf(d, 94):
		var defender_max := maxi(1, int(d.get("max_hp", 1)))
		var defender_loss := float(defender_max - int(d.get("hp", defender_max))) / defender_max
		hurt6 = float(int(hurt6 * (1.0 - floorf(defender_loss * 100.0 / 3.0) / 100.0)))
	if match_id(pid_a_hl, 96, base_hl) and passive_person_kf(a, 94):
		var attacker_max := maxi(1, int(a.get("max_hp", 1)))
		var attacker_loss := float(attacker_max - int(a.get("hp", attacker_max))) / attacker_max
		hurt6 = float(int(hurt6 * (1.0 + floorf(attacker_loss * 100.0 / 3.0) / 100.0)))
	# 102878-102883 另有一次独立的守方每层减伤 5%，不分内力性质。
	if int(d.get("xtls", 0)) > 0:
		hurt6 -= int(hurt6 * int(d["xtls"]) / 20.0)
	if int(ctx.get("xlqb", 0)) > 0:
		hurt6 = float(int(hurt6 * 1.1)) # 102343。按目标独立计算。
		txwz.append("星罗棋布·%d" % int(ctx.xlqb))
	# 102371–102393。笑傲江湖合击气攻、伤害同步提升。
	if int(a.get("xajh", 0)) == 1:
		var factor := 1.2 if xajh_enhanced(a, base_hl) else 1.1
		hurt6 = floorf(hurt6 * factor)
		var before := float(ctx.get("ang", 0))
		ctx["ang"] = int((before if before > 0.0 else _fallback_attack_qi(a, ctx, sk_dict)) * factor)
	# 102437–102438：ID566 的 HXYD 在九剑 0.85（102978）与合击 ×1.2（102998）之前结算。
	var fold_count := _hxyd_mult(a, base_hl)
	if fold_count > 1:
		hurt6 = float(int(hurt6 * fold_count * 0.85))
		steps.append("HXYD×%d×0.85 → %.2f" % [fold_count, hurt6])
	# 102978–102996：九剑破式在合击 ×1.2（102998）与后续闪避/减伤修正之前结算。
	# Round 94：九剑受击文本改挂守方（原版写 WAR.Person[enemyid]["特效文字3"]），不再混进攻方 txwz
	var rh85_opts := {"jlsd_roll100": int(ctx.get("jz_jlsd_roll100", -1))}
	if int(ctx.get("ngxs", 0)) >= 1 and int(ctx.get("ngxs", 0)) <= 5:
		rh85_opts["ngxs"] = int(ctx["ngxs"])
	var rh85_txt: String = apply_jianzhao_reset_on_hit(d, sk_dict, pid_a_hl, base_hl, is_enemy84, rh85_opts)
	if not rh85_txt.is_empty():
		hurt6 = floorf(hurt6 * 0.85)
		steps.append("独孤九剑减伤 → %.2f" % hurt6)
	# 102998 / 103073：冰心玉女素心沿用合击乘区，太玄十步一杀按原版单独翻倍。
	if bool(ctx.get("wgzh",false)) or (sk_id84 == 130 and match_id(pid_a_hl, 59, base_hl) and int(a.get("lnbx", 0)) > 0 and not a.has("wgzh")):
		hurt6 = float(int(hurt6 * 1.2))
		steps.append(("玉女素心×1.2 → %.2f" if sk_id84 == 130 else "天衣无缝×1.2 → %.2f") % hurt6)
	if sk_id84 == 24 and match_id(pid_a_hl, 149, base_hl) and int(a.get("qsrl", 0)) > 0:
		hurt6 = float(int(hurt6 * (1.0 + 0.05 * int(a.qsrl)))) # 103005–103020
	if bool(ws90.get("dyjf", false)):
		hurt6 = float(int(hurt6 * 1.1))
		steps.append("岱宗如何×1.1 → %.2f" % hurt6)
	if sk_id84 == 102 and int(a.get("sbys", 0)) == 1 and _pid_in_list(pid_a_hl, [38, 680], base_hl):
		hurt6 = float(int(hurt6 * 2.0))
		steps.append("十步一杀×2 → %.2f" % hurt6)
	hurt6 = xixing_nature_damage(a, d, hurt6, base_hl)
	hurt6 = aqing_combat_value(a, hurt6, base_hl, true, false)
	hurt6 = aqing_combat_value(d, hurt6, base_hl, false, false)
	if not coeff.is_empty():
		if int(coeff.gap) > 50:
			txwz.append("本系优势·伤害加深%d%%" % mastery_adv_pct)
		elif int(coeff.gap) < -50:
			txwz.append("本系劣势·伤害减少%d%%" % absi(mastery_adv_pct))
	# 103781–103886。紫霞等内功修正逐项截断，再进入模板、极数与防御。
	var internal := internal_hurt_modifiers(a, d, hurt6, ctx)
	hurt6 = float(internal.hurt)
	for reason in internal.notes:
		steps.append("内功·%s" % String(reason))
	hurt6 = template_damage(a, d, hurt6, base_hl)
	# 103937–103972。奇门有利系数在极数减伤截断之后再乘，并同步来袭气攻。
	if bool(coeff.get("late", false)):
		hurt6 *= ratio
		var late_ang := float(ctx.get("ang", 0))
		if late_ang <= 0.0:
			late_ang = _fallback_attack_qi(a, ctx, sk_dict)
		ctx["ang"] = int(late_ang * ratio)
		steps.append("本系系数×%.3f → %.2f" % [ratio, hurt6])
	if match_bz(_unit_pid(d), 4, base_hl):
		ang = floorf(ang * (1.0 - 0.03 * clampi(get_kfj_num(d, 4, base_hl), 0, 7)))
	hurt6 = mastery_and_defense_damage(a, d, base_hl, hurt6, def)
	steps.append("极数与防御 → %.2f" % hurt6)
	ctx["ws_tier"] = int(ws90.get("tier", 0))
	if bool(ws90.get("major", false)):
		ctx["major_weakspot"] = true
	var ws90_hm: Variant = ws90.get("hurt_mults", [])
	if ws90_hm is Array:
		for ws90_m in (ws90_hm as Array):
			hurt6 = float(int(hurt6 * float(ws90_m)))
			steps.append("破绽×%s → %.2f" % [str(ws90_m), hurt6])
	var ws90_am: Variant = ws90.get("ang_mults", [])
	if ws90_am is Array and not (ws90_am as Array).is_empty():
		var ws90_ang: float = float(int(ctx.get("ang", 0)))
		for ws90_ma in (ws90_am as Array):
			ws90_ang = float(int(ws90_ang * float(ws90_ma)))
		ctx["ang"] = int(ws90_ang)
	var ws90_ev: Variant = ws90.get("events", [])
	if ws90_ev is Array:
		for ws90_e in (ws90_ev as Array):
			txwz.append(String(ws90_e))
	var ws90_dev: Variant = ws90.get("def_events", [])
	if ws90_dev is Array:
		for ws90_de in (ws90_dev as Array):
			txwz.append(String(ws90_de))
			cast_guards.append(String(ws90_de))

	# Round 69：ID588 且 XYHQ==2（小宝神枪·一枪爆头期间）伤害 ×3（src: 105292-105302）
	if match_id(pid_a_hl, 588, base_hl) and int(a.get("xyhq", 0)) == 2:
		hurt6 = float(int(hurt6 * 3.0))
		steps.append("小宝神枪×3 → %.2f" % hurt6)
	# Round 75：四状态直伤加成（src: 105303-105330）：LHQ_BNZ +50 / JGZ_DMZ +100 / WD_CLSZ +55 / XM_RLZ +50
	if int(a.get("lhq_bnz", 0)) == 1:
		hurt6 += 50.0
		steps.append("LHQ_BNZ +50 → %.2f" % hurt6)
	if int(a.get("jgz_dmz", 0)) == 1:
		hurt6 += 100.0
		steps.append("JGZ_DMZ +100 → %.2f" % hurt6)
	if int(a.get("wd_clsz", 0)) == 1:
		hurt6 += 55.0
		steps.append("WD_CLSZ +55 → %.2f" % hurt6)
	if int(a.get("xm_rlz", 0)) == 1:
		hurt6 += 50.0
		steps.append("XM_RLZ +50 → %.2f" % hurt6)
	if sk_id84 == 69 and match_id(pid_a_hl,163,base_hl) and passive_jlsd(a,10,60,base_hl,int(ctx.get("jiujie_roll100",-1))):
		hurt6 += 50.0 # 105332–105348
		txwz.append("九节毒龙")
	hurt6 = apply_id_mods(str(a.get("code", "")), str(d.get("code", "")), hurt6, a, d, ctx)
	var ink_multiplier := TalentStatus.ink_multiplier(a, d, base_hl, load("res://scripts/battle/battle_rules.gd"))
	if ink_multiplier != 1.0:
		hurt6 = float(int(hurt6 * ink_multiplier))
	var bone_multiplier := TalentStatus.bone_multiplier(a, d)
	if bone_multiplier != 1.0:
		hurt6 = float(int(hurt6 * bone_multiplier))
	if match_id(pid_d_hl, 669, base_hl):
		hurt6 -= int(hurt6 * 0.01 * int(d.get("killadd_js", 0)))
	if int(a.get("hdwl", 0)) > 0:
		hurt6 += int(hurt6 * int(a.hdwl) / 20.0)
	if sk_id84 == 26 and int(a.get("yybj", 0)) > 0:
		hurt6 = float(int(hurt6 * (1.0 + 0.08 * int(a.yybj))))
	hurt6 = TalentStatus.group_hurt(a, d, hurt6, base_hl, load("res://scripts/battle/battle_rules.gd"))

	hurt6 = TalentAttack.early_damage(defense_script, a, d, hurt6, ctx)
	if bool(ctx.get("taiji_swordmaster_hit", false)):
		txwz.append("太极剑魁")
	if bool(ctx.get("mingwang", false)):
		txwz.append("明王震怒")
	hurt6 = TalentDefense.early_damage(defense_script, a, d, hurt6, ctx, true)
	# 99728–99788。攻击种类选取文字，倍率另抽 5、6 或 7 成。
	var secret_text := ""
	if is_enemy84 and match_id_awakened(_unit_pid(d), 35, 3, base_hl, _personal_awakening(d)) \
			and passive_jlsd(d, 15, 85, base_hl, int(ctx.get("dugu_secret_roll100", -1))):
		var secret_type := 7 if skill_jy_int(sk_dict, "武功类型", 0) > 10 else sk_kind84
		if secret_type >= 1 and secret_type <= 7:
			secret_text = "秘传·" + JJZS_NAME[8 if secret_type == 6 else (7 if secret_type == 7 else secret_type + 1)]
		var roll3 := int(ctx.get("dugu_secret_roll3", 0))
		if roll3 < 1 or roll3 > 3: roll3 = randi_range(1, 3)
		hurt6 = floorf(hurt6 * (4 + roll3) / 10.0)
		steps.append("九剑秘传 → %.2f" % hurt6)



	# 105531–106385。葵花、神行与凌波单独在破绽之后消费。
	var r17_hl: Dictionary = evasion_hurt_modifiers(d, hurt6)
	hurt6 = float(r17_hl.get("hurt", hurt6))
	var r17_hl_notes: Variant = r17_hl.get("notes", [])
	if r17_hl_notes is Array:
		for pn in (r17_hl_notes as Array):
			steps.append("内功·%s" % String(pn))

	if not secret_text.is_empty():
		rh85_txt = secret_text if rh85_txt.is_empty() else secret_text + " " + rh85_txt

	# WAR.Drug* 药效（标准主角 8 回天圣手）：攻方增伤 / 守方减伤（src: dream_v2_zh.lua:103974-104119）
	var base_d: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var pid_a_drug: int = _unit_pid(a)
	var pid_d_drug: int = _unit_pid(d)
	if match_bz(pid_a_drug, 8, base_d):
		var am_d: float = bz8_drug_damage_mult(a, true)
		if am_d != 1.0:
			hurt6 = float(int(hurt6 * am_d))
			steps.append("服药增伤×%.2f → %.2f" % [am_d, hurt6])
	if match_bz(pid_d_drug, 8, base_d):
		var dm_d: float = bz8_drug_damage_mult(d, false)
		if dm_d != 1.0:
			hurt6 = float(int(hurt6 * dm_d))
			steps.append("服药减伤×%.2f → %.2f" % [dm_d, hurt6])

	# 104120–104126：赵敏的剑法到极数与集气共用 Get_KFJ_Num，守方每门减伤 2%。
	if match_id(pid_d_drug, 625, base_d):
		var sword_count := clampi(get_kfj_num(d, 3, base_d), 0, 7)
		hurt6 = float(int(hurt6 * (1.0 - 0.02 * sword_count)))
		if sword_count > 0:
			steps.append("剑法到极%d门，赵敏减伤%d%% → %.2f" % [sword_count, sword_count * 2, hurt6])

	# 战术·蓄力（WAR.Actup）：伤害 ×1.25；主运龙象103/蛤蟆95 → ×1.5（src: 100095-100107）
	if int(a.get("actup", 0)) > 0 or bool(ctx.get("actup", false)):
		var actup_mul: float = 1.5 if (passive_curr_ng(a, 103, base_d) or passive_curr_ng(a, 95, base_d)) else 1.25
		hurt6 = float(int(hurt6 * actup_mul))
		steps.append("蓄力×%.2f → %.2f" % [actup_mul, hurt6])
	# 战术·防御（WAR.Defup）：×0.75；主运八荒101 / 习得101+条件 → ×0.6（src: 100109-100142）
	if bool(d.get("defending", false)):
		var defup_r17: Dictionary = passive_defup_mods(d, base_d)
		var defup_mul: float = float(defup_r17.get("hurt_mult", 0.75))
		hurt6 = float(int(hurt6 * defup_mul))
		steps.append("防御×%.2f → %.2f" % [defup_mul, hurt6])
	# 一日不过三/四 DB3 伤害修正（src: 102518-102556）
	if match_id(pid_a_hl, 162, base_d):
		var db3_a: int = clampi(int(a.get("db3", 0)), 0, 3)
		if db3_a > 0:
			hurt6 += float(int(hurt6 * 0.07 * float(3 - db3_a)))
			steps.append("一日不过三 DB3=%d → 伤害+%d%%" % [db3_a, (3 - db3_a) * 7])
	if match_id(pid_d_hl, 163, base_d):
		var db3_d: int = clampi(int(d.get("db3", 0)), 0, 4)
		if db3_d > 0:
			hurt6 -= float(int(hurt6 * 0.05 * float(4 - db3_d)))
			steps.append("一日不过四 DB3=%d → 受伤-%d%%" % [db3_d, (4 - db3_d) * 5])

	# 破绽提示仅使用上面的实际命中判定，避免免疫或已出带时重复飘字。
	var flaw_bonus_pct: int = 0

	# 跳字只来自实际触发的加持，不能凭招式匹配或攻防比推测护体。
	var inflict_hurt: int = clampi(row_depth * 8, 0, 100)
	var inflict_poison: int = TalentAttack.hooded_dart_poison(load("res://scripts/battle/battle_rules.gd"), a, d, ctx)
	var inflict_seal: int = 0
	var inflict_khcm: int = 0
	# Round 84：基础命中内伤改为原版 [2436]-[2479] 精确链（apply_hit_aftermath，受化解门控）
	# Round 87：此前「武功类型2 → fx_rate+15 几率封穴+1」为未经原版证实的近似，已移除；
	#   封穴改由命中封穴链 apply_seal_on_hit（src: 111008-111747）在场景按最终伤害结算，inflict_seal 恒 0。
	# Round 88：基础命中中毒改为原版 115095-115172 精确链（apply_hit_poison，受化解门控）；
	#   原「武功中毒点数 + 截断(用毒能力/25)、上限 2..30」为未经原版证实的近似，已移除。

	# Round 66：151 奔雷手 / 四象掌法少阴（SXQF==2 且 SXJY==2）命中敌方 → 追加内伤 +10
	# （src: 114118-114184；敌方且非 MYNS/SXMNS/ZMSZ）
	if String(a.get("team", "")) != String(d.get("team", "")) \
			and not (_unit_flag(d, "MYNS") or _unit_flag(d, "SXMNS") or _unit_flag(d, "ZMSZ")):
		var bunlei_ok: bool = false
		var bunlei_path: bool = false
		var sx_sk_id: int = int(sk_dict.get("id", 0))
		if match_id(pid_a_hl, 151, base_hl):
			var sx_kf: int = skill_jy_int(sk_dict, "武功类型", 0)
			if sx_kf <= 0:
				sx_kf = _content_wugong_type(sx_sk_id)
			if sx_kf == 1:
				var bl_roll: int = int(ctx.get("bunlei_roll100", -1))
				if passive_jlsd(a, 10, 50, base_hl, bl_roll) \
						or int(a.get("rage", 0)) >= RAGE_MAX:
					bunlei_ok = true
					bunlei_path = true
		if not bunlei_ok and int(a.get("sxqf", 0)) == 2 and int(a.get("sxjy", 0)) == 2:
			bunlei_ok = true
		if bunlei_ok:
			inflict_hurt = mini(100, inflict_hurt + 10)
			txwz.append("内伤+10")
			if bunlei_path:
				var scxs_n: int = int(a.get("scxs", 0)) + 1
				a["scxs"] = scxs_n
				if scxs_n == 1:
					txwz.append("奔雷手")
	# Round 76：QZSD/WXJZ4/ID161/ID60 vs 58·69 与 WD_CLSZ 附加中毒（src: 110041-110209）
	if String(a.get("team", "")) != String(d.get("team", "")):
		var extra_poison76: int = 0
		var qz_poison_ok: bool = match_id(pid_a_hl, 161, base_hl) \
			or int(a.get("wxiz", 0)) == 4 or int(a.get("qzsd", 0)) == 1
		if not qz_poison_ok and match_id(pid_a_hl, 60, base_hl) \
				and (match_id(pid_d_hl, 58, base_hl) or match_id(pid_d_hl, 69, base_hl)):
			if int(ctx.get("poison_id60_roll2", randi_range(1, 2))) == 1:
				qz_poison_ok = true
		if qz_poison_ok:
			extra_poison76 += 10 + int(ctx.get("poison_qzsd_rand10", randi_range(1, 10)))
		if int(a.get("wd_clsz", 0)) == 1:
			extra_poison76 += 14 + int(ctx.get("poison_wd_clsz_rand3", randi_range(1, 3)))
		if extra_poison76 > 0:
			inflict_poison = mini(100, inflict_poison + extra_poison76)
			txwz.append("中毒+%d" % extra_poison76)
	# Round 78：WXJZ==5 / 武功13 / 武功149 / (武功5+WGZH13) → JLSD(30,80) 追加内伤（src: 114046-114116）
	#   ID67+武功13 用 17+Rnd(5)，其余 11+Rnd(5)；守方 MYNS/SXMNS/ZMSZ 免疫
	if String(a.get("team", "")) != String(d.get("team", "")) \
			and not (_unit_flag(d, "MYNS") or _unit_flag(d, "SXMNS") or _unit_flag(d, "ZMSZ")):
		var wx5_ok78: bool = int(a.get("wxiz", 0)) == 5 \
			or int(sk_dict.get("id", 0)) == 13 or int(sk_dict.get("id", 0)) == 149 \
			or (int(sk_dict.get("id", 0)) == 5 \
				and (int(a.get("wgzh", _raw_props(a).get("wgzh", 0))) == 13 or bool(ctx.get("wgzh", false))))
		if wx5_ok78 and passive_jlsd(a, 30, 80, base_hl, int(ctx.get("wxiz5_roll100", -1))):
			var wx5_r78: int = int(ctx.get("wxiz5_rand5", randi_range(0, 4)))
			var wx5_amt78: int = 11 + wx5_r78
			if match_id(pid_a_hl, 67, base_hl) and int(sk_dict.get("id", 0)) == 13:
				wx5_amt78 = 17 + wx5_r78
			inflict_hurt = mini(100, inflict_hurt + wx5_amt78)
			txwz.append("内伤+%d" % wx5_amt78)

	if is_raging:
		txwz.insert(0, "怒气爆发·一击")
	# Round 42：一阳指·点破（src: 105404-105416）：伤害 += limitX(截断((dng+KMHT)/15),0,111)
	if int(a.get("ydpq", 0)) == 1:
		var dq_base: float = dng + float(int(d.get("kmht", ctx.get("kmht", 0))))
		if dq_base > 0.0:
			var dq_add: int = clampi(int(dq_base / 15.0), 0, 111)
			hurt6 += float(dq_add)
			steps.append("一阳指·点破 +%d" % dq_add)

	# 金刀无敌的×2.5作用于武功威力，已由 resolved_skill_power 按原版入口结算。
	# Round 43：虚弱 XRZT 攻方伤害/气攻 ×0.5（src: 105043-105047）
	if int(a.get("xrzt", 0)) > 0:
		hurt6 = float(int(hurt6 * 0.5))
		steps.append("虚弱×0.5 → %.2f" % hurt6)
	# src: dream_v2_zh.lua:101184-101206：RogueID 伤害分支（math.modf 朝零截断）。
	if _rogue_id(a, base_hl, 1):
		hurt6 = float(int(hurt6 * 1.08))
	if _rogue_id(d, base_hl, 1):
		hurt6 = float(int(hurt6 * 0.92))
	if _rogue_id(a, base_hl, 2) or _rogue_id(d, base_hl, 3):
		hurt6 = float(int(hurt6 * 1.1))
	# Round 47：普照 SYMBZ（ID579 攻×1.2 / 守×0.8；src: 101227-101263）
	if match_id(pid_a_hl, 579, base_d) and int(a.get("symbz", 0)) > 0:
		hurt6 = float(int(hurt6 * 1.2))
		steps.append("十一面遍照攻×1.2 → %.2f" % hurt6)
	if match_id(pid_d_hl, 579, base_d) and int(d.get("symbz", 0)) > 0:
		hurt6 = float(int(hurt6 * 0.8))
		steps.append("十一面遍照守×0.8 → %.2f" % hurt6)
	# Round 47：死战（ID160 对锁定目标 ×1.3；src: 100083-100093）
	if match_id(pid_a_hl, 160, base_d) and int(a.get("szsdg", -1)) == pid_d_hl and pid_d_hl >= 0:
		hurt6 = float(int(hurt6 * 1.3))
		steps.append("死战×1.3 → %.2f" % hurt6)
	# Round 47：追杀（ID1 对被追杀目标每轮 +5%；src: 101598-101609）
	if match_id(pid_a_hl, 1, base_d) and int(a.get("zssd_target_pid", -1)) == pid_d_hl \
			and pid_d_hl >= 0 and int(a.get("zssd_count", 0)) > 0:
		var zc_hl: int = int(a.get("zssd_count", 0))
		hurt6 += float(int(hurt6 * 0.05 * float(zc_hl)))
		steps.append("追杀×%d层 → %.2f" % [zc_hl, hurt6])
	# Round 47：老而弥坚 YWMJ=1 攻/守按受伤程度减伤 hurt*0.003（src: 103757-103779）
	if match_id(pid_d_hl, 12, base_d) and int(d.get("ywmj", 0)) == 1:
		var dh_hl: int = int(d.get("hurt_deg", 0))
		hurt6 -= float(int(hurt6 * float(dh_hl) * 0.003))
		steps.append("老而弥坚守伤 → %.2f" % hurt6)
	if match_id(pid_a_hl, 12, base_d) and int(a.get("ywmj", 0)) == 1:
		var ah_hl: int = int(a.get("hurt_deg", 0))
		hurt6 -= float(int(hurt6 * float(ah_hl) * 0.003))
		steps.append("老而弥坚攻伤 → %.2f" % hurt6)
	# Round 48：564 回溯：HUISUTIME 期间攻方伤害+20% / 守方受伤-20%（src: 102587-102599）
	if int(a.get("huisutime", 0)) > 0:
		hurt6 += float(int(hurt6 * 0.2))
		steps.append("回溯攻+20%% → %.2f" % hurt6)
	if int(d.get("huisutime", 0)) > 0:
		hurt6 -= float(int(hurt6 * 0.2))
		steps.append("回溯守-20%% → %.2f" % hurt6)
	# Round 48：564 回溯：HUISUBUFF 行动伤害+20%（src: 102121-102127）
	if match_id(pid_a_hl, 564, base_d) and bool(a.get("huisubuff", false)):
		hurt6 = float(int(hurt6 * 1.2))
		steps.append("时光回溯·向死而生 → %.2f" % hurt6)
	# Round 53：56/57 奇门遁甲（伤门攻×1.2 / 休门守×0.9）与 680 饮酒减增伤
	if int(a.get("djwz", 0)) == 3:
		hurt6 = float(int(hurt6 * 1.2))
		steps.append("奇门遁甲伤门 → %.2f" % hurt6)
	if has_xiu_gate(d, base_d):
		hurt6 = float(int(hurt6 * 0.9))
		steps.append("奇门遁甲休门 → %.2f" % hurt6)
	if match_id(pid_d_hl, 680, base_d) and int(d.get("hj_lh", 0)) > 0:
		hurt6 = float(int(hurt6 * 0.9))
	if match_id(pid_d_hl, 680, base_d) and bool(d.get("dzmd", false)):
		hurt6 = float(int(hurt6 * 0.8))
	if match_id(pid_a_hl, 680, base_d) and int(a.get("hj_jm", 0)) > 0:
		hurt6 = float(int(hurt6 * 1.1))
	if match_id(pid_a_hl, 680, base_d) and bool(a.get("dzmd", false)):
		hurt6 = float(int(hurt6 * 1.2))
	# Round 85：号令天下 HLTX_WF ×1.1 / HLTX_DF ×0.9（src: 101239-101251）
	if int(a.get("hltx_wf", 0)) > 0:
		hurt6 = float(int(hurt6 * 1.1))
	if int(a.get("hltx_df", 0)) > 0:
		hurt6 = float(int(hurt6 * 0.9))
	# src: dream_v2_zh.lua:101265-101309：药罐子 RogueID(6) 与 Rogue 3/18、4/17 伤害分支（math.modf 朝零截断）。
	if int(ctx.get("take_pill", 0)) >= 8:
		if _rogue_id(d, base_hl, 6):
			hurt6 = float(int(hurt6 * 1.2))
		if _rogue_id(a, base_hl, 6):
			hurt6 = float(int(hurt6 * 0.8))
	if _rogue_id(a, base_hl, 3) or _rogue_id(d, base_hl, 18):
		hurt6 = float(int(hurt6 * 1.2))
	if _rogue_id(d, base_hl, 4) or _rogue_id(a, base_hl, 17):
		hurt6 = float(int(hurt6 * 0.8))
	# Rogue #8 极焰寒冰（雪天冰封武学 ×1.1）与 #9 焚世冰心（晴天灼烧武学 ×1.1）（src: 101714-101744）
	var w_hl: int = int(ctx.get("weather", -1))
	var wxiz_hl: int = int(ctx.get("wxiz", a.get("wxiz", 0)))
	if _rogue_id(a, base_hl, 8) and (w_hl in [2, 5, 8, 9]):
		var is_ice_sk: bool = int(ctx.get("bfwg", a.get("bfwg", 0))) > 0 \
			or skill_jy_int(sk_dict, "冰封系数", 0) == 1 or wxiz_hl == 2
		if is_ice_sk:
			hurt6 = float(int(hurt6 * 1.1))
			steps.append("极焰寒冰·雪天×1.1 → %.2f" % hurt6)
	if _rogue_id(a, base_hl, 9) and w_hl == 0:
		var is_burn_sk: bool = int(ctx.get("zswg", a.get("zswg", 0))) > 0 \
			or skill_jy_int(sk_dict, "灼烧系数", 0) == 1 or wxiz_hl == 3
		if is_burn_sk:
			hurt6 = float(int(hurt6 * 1.1))
			steps.append("焚世冰心·晴天×1.1 → %.2f" % hurt6)
	# Round 54：556 安身法领域 参悟29 减伤
	if match_id(pid_d_hl, 556, base_d) and int(d.get("asfw", 0)) > 0:
		var fs_cw29: int = int(_raw_props(d).get("参悟29", 0))
		if fs_cw29 > 0:
			hurt6 -= float(int(hurt6 * 0.05 * float(fs_cw29)))
	# Round 70：556 铜头铁骨 tttg 时 参悟40 减拳/指伤害、参悟42 减剑/刀/奇伤害 5%/级（src: 101790-101837）
	if match_id(pid_d_hl, 556, base_d) and bool(d.get("tttg", false)):
		var wglx_d70: int = true_kf_kind(sk_dict, int(sk_dict.get("id", 0)), pid_a_hl, base_d)
		var rp_d70: Dictionary = _raw_props(d)
		if wglx_d70 == 1 or wglx_d70 == 2:
			var cw40_d70: int = int(rp_d70.get("参悟40", 0))
			if cw40_d70 > 0:
				hurt6 -= float(int(hurt6 * 0.05 * float(cw40_d70)))
		elif wglx_d70 == 3 or wglx_d70 == 4 or wglx_d70 == 5:
			var cw42_d70: int = int(rp_d70.get("参悟42", 0))
			if cw42_d70 > 0:
				hurt6 -= float(int(hurt6 * 0.05 * float(cw42_d70)))

	# Round 57：逆运筋脉 tmp1000 伤害修正（src: 99271-99294）
	if int(a.get("tmp1000", 0)) == 1 and bool(a.get("is_party", false)):
		hurt6 = float(int(hurt6 * 1.1))
		steps.append("逆运筋脉攻×1.1 → %.2f" % hurt6)
	if int(d.get("tmp1000", 0)) == 1 and bool(d.get("is_party", false)):
		hurt6 = float(int(hurt6 * 0.9))
		steps.append("逆运筋脉守×0.9 → %.2f" % hurt6)
	# Round 60：87 回眸 美人三招·飞燕回翔：每层 MRSZ 伤害 +8%，首次触发 Event（src: 102601-102619）
	if match_id(pid_a_hl, 87, base_d) and int(a.get("mrsz", 0)) > 0:
		var mrsz_a: int = clampi(int(a.get("mrsz", 0)), 0, 3)
		hurt6 += float(int(hurt6 * 0.08 * float(mrsz_a)))
		steps.append("美人三招 MRSZ=%d → %.2f" % [mrsz_a, hurt6])
		if int(a.get("scxs", 0)) == 0:
			a["scxs"] = 1
			steps.append("美人三招·飞燕回翔")
	# 102664–102690：韩宝驹瘦黄马增伤、小红马减伤，原版逐步取整。
	if match_id(pid_a_hl, 132, base_d) and _unit_aux_id(a) == 287:
		hurt6 = float(int(hurt6 * 1.15))
		steps.append("瘦黄马攻×1.15 → %.2f" % hurt6)
	if match_id(pid_d_hl, 132, base_d) and _unit_aux_id(d) == 289:
		hurt6 = float(int(hurt6 * 0.85))
		steps.append("小红马守×0.85 → %.2f" % hurt6)
	# Round 62：ID151 对 盲目 / KHCM==2 / XZMD{13,78,130,600} 伤害 ×1.2（src: 101633-101650）
	if match_id(pid_a_hl, 151, base_d):
		var d_khcm_z: int = int(_raw_props(d).get("khcm", d.get("khcm", 0)))
		if int(d.get("buff_lime", 0)) > 0 or d_khcm_z == 2 \
				or _pid_in_list(pid_d_hl, [13, 78, 130, 600], base_d):
			hurt6 = float(int(hurt6 * 1.2))
			steps.append("灵鹫·敌明×1.2 → %.2f" % hurt6)
	# 101681–101707：莫大持广陵散、五岳齐极且满血时，衡山五神剑伤害提高20%。
	if sk_id84 == 32 and match_id(pid_a_hl, 20, base_d) and wuyue_jf(a) and _unit_aux_id(a) == 224 \
			and int(a.get("hp", 0)) == int(a.get("max_hp", 0)):
		hurt6 = float(int(hurt6 * 1.2))
		steps.append("衡山五神剑·广陵散×1.2")
	# Round 62：八荒六合/ID117 种符 ZSSF（src: 98639-98691）
	if String(a.get("team", "")) != String(d.get("team", "")) and int(d.get("zssf", 0)) <= 0 \
			and int(d.get("mp", 0)) <= int(a.get("mp", 0)):
		var rp_a_z: Dictionary = _raw_props(a)
		var szadd_z: int = clampi(int(float(int(rp_a_z.get("实战", 0))) / 20.0), 0, 35)
		var id117_z: bool = match_id(pid_a_hl, 117, base_d)
		var z_ok: bool = false
		var z_roll: int = int(ctx.get("zssf_roll100", -1))
		if id117_z and passive_jlsd(a, 10, 40, base_d, z_roll):
			z_ok = true
		elif passive_curr_ng(a, 101, base_d) and int(rp_a_z.get("八荒", 0)) == 1 \
				and (passive_true_nl(a, 0, base_d) or passive_true_nl(a, 1, base_d) or id117_z):
			if passive_jlsd(a, 0, 10 + szadd_z + int(base_d.get("天书数量", 0)), base_d, z_roll):
				z_ok = true
		if z_ok:
			d["zssf"] = 30
			steps.append("种符")
	# Round 63：生死符 TZ_XZ 命中后给敌方挂 tz_xz_ssh（src: 115079-115089）
	if int(a.get("tz_xz", 0)) == 1 and is_enemy_hit(a,d,ctx):
		d["tz_xz_ssh"] = 1
	# Round 60：御兽 YSBH 649/宠物存活攻守修正（src: 103397-103440）
	hurt6 = TalentAttack.late_damage(defense_script, a, d, hurt6, ctx)
	var qiu_injury_event := String(ctx.get("qiu_injury_event", ""))
	if not qiu_injury_event.is_empty():
		txwz.append(qiu_injury_event)
	hurt6 = TalentDefense.late_damage(defense_script, a, d, hurt6, ctx)
	if ysbh_attacker_bonus(a, ctx, base_d):
		hurt6 = float(int(hurt6 * 1.1))
		steps.append("御兽攻×1.1 → %.2f" % hurt6)
	if ysbh_defender_bonus(d, ctx, base_d):
		hurt6 = float(int(hurt6 * 0.9))
		steps.append("御兽守×0.9 → %.2f" % hurt6)
	# Round 63：金刚不坏体/少林九阳 金钟罩护体减伤链（src: 108044-108309）
	var jgh_ov: Variant = ctx.get("jingang_opts", null)
	var jgh_opts: Dictionary = {"base": base_d}
	if jgh_ov is Dictionary:
		for jk in (jgh_ov as Dictionary).keys():
			jgh_opts[jk] = (jgh_ov as Dictionary)[jk]
	var jgh_res: Dictionary = apply_jingang_hujia(a, d, int(hurt6), jgh_opts)
	var jgh_hm: float = float(jgh_res.get("hurt_mult", 1.0))
	if jgh_hm != 1.0:
		hurt6 = _jingang_value(hurt6, jgh_hm)
	var jgh_ev: Variant = jgh_res.get("events", [])
	var jgh_events_arr: Array = []
	if jgh_ev is Array:
		for je in (jgh_ev as Array):
			var je_s: String = String(je)
			steps.append(je_s)
			jgh_events_arr.append(je_s)
	# Round 87：金刚不坏系列标记按原版 WAR.MYNS/MYLX/MYBF/MYZS 写大写键（消费端 _unit_flag(d,"MYNS") 此前读不到小写键），
	#   行动结束由 reset_action_states 清空（原版 124700-124713 每次行动结束清空）
	if bool(jgh_res.get("myns", false)):
		d["MYNS"] = 1
	if bool(jgh_res.get("mylx", false)):
		d["MYLX"] = 1
	if bool(jgh_res.get("mybf", false)):
		d["MYBF"] = 1
	if bool(jgh_res.get("myzs", false)):
		d["MYZS"] = 1
	ctx["jgh_ang_mult"] = float(jgh_res.get("ang_mult", 1.0))
	hurt6 = maxf(1.0, hurt6)
	# 105774–105833、105902–105961。满影先消耗免打断效果，普通情况终止后续攻击段。
	var shadow_break := false
	if is_enemy84 and bool(ctx.get("commit_hit", false)) and (
			(match_id(pid_d_hl, 55, base_hl) and passive_person_kf(d,107) and int(d.get("yyhq", 1)) >= 7)
			or (match_id(pid_d_hl,679,base_hl) and int(d.get("lxjq", 1)) >= 9)):
		var chain_guard := resolve_yin_interrupt(a, base_hl, ctx, "难知如阴")
		if bool(chain_guard.interrupt):
			a["_attack_interrupted"] = true
		shadow_break = chain_guard.mode == "hunxi"
		if shadow_break:
			hurt6 = float(int(hurt6 * 0.5))
		txwz.append(String(chain_guard.event))
		cast_guards.append(String(chain_guard.event))
	var special_defense: Dictionary = TalentDefense.late_avoidance(defense_script, a, d, hurt6, ctx)
	hurt6 = float(special_defense.hurt)
	if not String(special_defense.event).is_empty():
		steps.append(String(special_defense.event))
		txwz.append(String(special_defense.event))
		cast_guards.append(String(special_defense.event))
	if bool(special_defense.dodge):
		return {"hurt": 0.0, "crit": false, "steps": steps, "txwz": txwz, "shaqi": 0,
			"time_penalty": 0, "raging": is_raging, "talent_dodged": true, "dodge_reason": special_defense.event,
			"nght": 0, "jgh_events": jgh_events_arr, "def_guard_events": cast_guards.duplicate()}
	# 107156–107166。八影追加伤害在破绽、减伤及定值伤害之后。
	if match_id(pid_a_hl, 679, base_hl) and int(a.get("lxjq", 1)) >= 8:
		hurt6 += 200.0
		steps.append("螺旋八影 +200")
	# 107665–107734：裘千仞铁掌免软猬甲；黄蓉的独立下毒在110259另判。
	if hurt6 > 20 and is_enemy84 and int(_raw_props(d).get("防具",d.get("armor",-1))) == 58 and not (sk_id84 == 13 and match_id(pid_a_hl,67,base_hl)):
		hurt6 -= 20
		if true_kf_kind(sk_dict,sk_id84,pid_a_hl,base_hl) in [1,2] and int(_raw_props(a).get("武器",a.get("weapon",-1))) not in [277,320]:
			ctx["ruanwei_spikes"] = true
	# 白蟒鞭法（107168-107229）。悬停预估和 AI 试算不改变装备。
	if sk_id84 == 164 and bool(ctx.get("commit_hit", false)):
		var whip := apply_whip_disarm(a, d, hurt6, base_hl, ctx)
		if not whip.is_empty():
			txwz.append(String(whip["event"]))
			if bool(whip.get("unarmed", false)):
				hurt6 = float(int(hurt6 * 1.1))
				var whip_ang := int(ctx.get("ang", 0))
				if whip_ang <= 0:
					whip_ang = int(_fallback_attack_qi(a, ctx, sk_dict))
				ctx["ang"] = whip_ang + 1000
			elif bool(whip.get("counter", false)):
				ctx["dgmb"] = true
	var nzft: Dictionary = {}
	if bool(ctx.get("commit_hit", false)):
		nzft = apply_nzft(a, d, hurt6, ctx) if ctx.has("nzft") else TalentDefense.reflect(defense_script, a, d, hurt6, ctx)
		if nzft.is_empty():
			nzft = nine_yang_reflect(a, d, hurt6, ctx)
		if not nzft.is_empty():
			hurt6 = float(nzft["hurt"])
	if uses_friendly_damage(a, d):
		hurt6 = yirong_hurt(a, d, hurt6, ctx)
		if hurt6 < 0.0:
			return {"hurt": 0, "heal": -int(hurt6), "txwz": txwz, "shaqi": 0, "crit": false, "raging": is_raging}
	hurt6 = TalentAttack.fold_damage_cap(defense_script, a, hurt6, base_hl)
	# 109255-109827：化解与杀气共用一份攻防结果。
	var qi_ctx := ctx.duplicate()
	if labor_guard >= 0:
		qi_ctx["labor_guard"] = labor_guard
	qi_ctx.merge(hit_qi_values(a, d, qi_ctx), true)
	if dual_guard and is_raging:
		qi_ctx.dng = int(qi_ctx.dng) + 1500
	if shadow_break:
		qi_ctx.ang = int(float(qi_ctx.ang) * 0.5)
	# Lua 108674–108692：前50时序的机敏无双仅在实际伤害超过50时生效。
	if hurt6 > 50.0 and int(ctx.get("sxtj", 0)) < 50 and match_id(pid_d_hl, 588, base_hl):
		hurt6 = 30.0 + float(_roll_n(ctx.get("quick_wit_roll20", -1), 20))
		qi_ctx.ang = int(float(qi_ctx.ang) * 0.5)
		txwz.append("机敏无双")
		cast_guards.append("机敏无双")
	if is_enemy84 and int(d.get("jjjp", 0)) == 7:
		qi_ctx.dng = int(float(qi_ctx.dng) * 0.5)
	# Round 57：ID60 习得逆运筋脉 104 受击且体力>50 → tmp1000=1（src: 99319-99353）
	var tmp1000_event: String = ""
	if int(d.get("tmp1000", 0)) != 1 and match_id(pid_d_hl, 60, base_hl) \
			and passive_person_kf(d, 104) and int(d.get("stamina", 0)) > 50 \
			and int(ctx.get("zddh", 0)) != 171 and int(ctx.get("zddh", 0)) != 314:
		d["tmp1000"] = 1
		if match_id_awakened(pid_d_hl, 60, 1, base_hl, awk_d_hl):
			tmp1000_event = "真·逆运筋脉·随心所欲"
		else:
			tmp1000_event = "真·逆运筋脉·走火入魔"
		steps.append(tmp1000_event)
	# Round 69：刺目 KHCM（src: 110765-110790）：攻方 KHBX==2 且伤害>0 → 守方 KHCM=2
	# （XZMD{13,78,130,600} 免疫；CMMY 守方 50% 抵抗：random(10)<6 跳过）
	if hurt6 > 0.0 and int(a.get("khbx", 0)) == 2 \
			and String(a.get("team", "")) != String(d.get("team", "")):
		if not _pid_in_list(pid_d_hl, [13, 78, 130, 600], base_hl):
			var cmmy_kh: bool = _pid_in_list(pid_d_hl, [5, 114, 596, 624, 679, 680], base_hl)
			var kh_roll: int = int(ctx.get("khcm_cmmy_roll10", randi_range(1, 10)))
			if not cmmy_kh or kh_roll >= 6:
				inflict_khcm = 1
	# Round 76：故弄玄虚 GNXX→XXDF（src: 99954-99969）：武功64 且伤害>30 → 守方 XXDF=30
	if hurt6 > 30.0 and gnxx_a_hl and int(sk_dict.get("id", 0)) == 64:
		d["xxdf"] = 30
		steps.append("故弄玄虚·破防30")
	# Round 85：被主运 104 逆运经脉的攻方命中 → 守方怒气封闭（src: 113385-113390）
	if is_enemy84 and passive_curr_ng(a, 104, base_hl) and int(ctx.get("ws_tier", 0)) >= 1:
		d["nqbz"] = 1
# Round 90：破绽命中链已前移到 ID588 之前（原版 104222 早于 105292/105984），此处不再重复调用
	if is_enemy84:
		var discovered := discover_dugu_flaw(a, d, sk_id84, ctx, base_hl)
		if discovered > 0:
			var flaw_skill := sk_dict if discovered == sk_id84 else ContentDB.get_skill(str(discovered))
			var flaw_tag := "发现%s破绽" % String(flaw_skill.get("name", str(discovered)))
			txwz.append(flaw_tag)
			cast_guards.append(flaw_tag)

	# Round 84：以身化影（ID55）/ 螺旋九影（ID679）受击叠层与七影/九影额外行动（src: 105590-105725）
	var sh84: Dictionary = ctx.get("shadow_precomputed", {})
	if sh84.is_empty() and bool(ctx.get("commit_hit", false)):
		sh84 = apply_shadow_stacks(a, d, ctx)
	var sh84_ev: Variant = sh84.get("events", [])
	if sh84_ev is Array:
		for le_sh in (sh84_ev as Array):
			txwz.append(String(le_sh))
			cast_guards.append(String(le_sh))
	# Round 84：六如真意（LRHT==91；不动如山伤害封顶 30、如林叠层/飞天神行、难知如阴额外行动）
	var shield_amount := bahuang_shield(a,d,hurt6,qi_ctx)
	if shield_amount > 0:
		hurt6 -= shield_amount
		txwz.append("天长地久·不老长春" if passive_true_nl(d,1,base_hl) else "八荒六合·唯我独尊")
		cast_guards.append(String(txwz.back()))
	if bool(d.get("lrht91", false)):
		var lr84: Dictionary = apply_liuru_true_meaning(a, d, ctx, hurt6)
		hurt6 = float(lr84.get("hurt", hurt6))
		ctx["liuru_mode"] = int(lr84.get("mode", 0))
		var lr84_ev: Variant = lr84.get("events", [])
		if lr84_ev is Array:
			for le_lr in (lr84_ev as Array):
				txwz.append(String(le_lr))
				cast_guards.append(String(le_lr))
# Round 90：ID149 千手如来掌 QSRL 消层（src: 107805-107836）：受伤>30 且守方有层数时
	#   重大破绽 → 清空；普通破绽 → -2；否则 -1（NilAdd 上限 6，<1 归 nil）
	if hurt6 > 30.0 and match_id(pid_d_hl, 149, base_hl) and d.has("qsrl"):
		var ws149_tier: int = int(ctx.get("ws_tier", 0))
		if ws149_tier == 2:
			d.erase("qsrl")
		elif ws149_tier >= 1:
			nil_add_set(d, "qsrl", -2, 6)
		else:
			nil_add_set(d, "qsrl", -1, 6)

	# Round 84：命中化解（_t0[291]）与化解门控链（ID188 精打细算 / 受击集气延迟 / 命中内伤 / 云淡风轻）
	var ne84: Dictionary = calc_hit_neutralized(a, d, qi_ctx, hurt6)
	if int(qi_ctx.get("dysz", 1)) == 0:
		ctx["dysz"] = 0
	var ne84_ev: Variant = ne84.get("events", [])
	if ne84_ev is Array:
		for le_ne in (ne84_ev as Array):
			txwz.append(String(le_ne))
			cast_guards.append(String(le_ne))
	var am84: Dictionary = apply_hit_aftermath(a, d, qi_ctx, sk_dict, hurt6, int(ne84.get("neutral", 0)))
	if match_id(pid_d_hl, 64, base_hl) and bool(ctx.get("commit_hit", false)):
		d["kmht"] = clampi(int(qi_ctx.dng) + int(d.get("kmht", 0)) - int(qi_ctx.ang), 0, 2000)
	hurt6 = float(am84.get("hurt", hurt6))
	inflict_hurt = clampi(inflict_hurt + int(am84.get("injury", 0)), 0, 100)
	if _unit_flag(d, "MYNS") or _unit_flag(d, "SXMNS") or _unit_flag(d, "ZMSZ"):
		inflict_hurt = 0
	# 114298–114321：match_ID(588,pid) 顺序特殊，仅588本人。此处在刀枪不入免伤判断之后。
	if pid_a_hl == 588 and int(a.get("xyhq",0)) > 0 and is_enemy84:
		var xyh_inj := 19 + rnd(6)
		inflict_hurt = mini(100, inflict_hurt + xyh_inj)
		txwz.append("内伤+%d" % xyh_inj)
	ctx["hit_neutralized"] = int(am84.get("neutral", 0))
	var am84_ev: Variant = am84.get("events", [])
	if am84_ev is Array:
		for le_am in (am84_ev as Array):
			txwz.append(String(le_am))
	# Round 88：命中中毒精确链（src: 115095-115172；化解后才判定）
	var sanxiao := TalentAttack.sanxiao(defense_script, a, d, hurt6, ctx)
	hurt6 = float(sanxiao.hurt)
	if bool(sanxiao.get("inner_stopped", false)):
		txwz.append("神木王鼎·化去功力")
	if int(sanxiao.poison) > 0:
		inflict_poison = mini(100, inflict_poison + int(sanxiao.poison))
		txwz.append("三笑逍遥散")
	var xiaoyao_poison := TalentAttack.xiaoyao_poison(defense_script, a, d, ctx)
	if xiaoyao_poison > 0:
		inflict_poison = mini(100, inflict_poison + xiaoyao_poison)
		txwz.append("逍遥毒功")
	var po88: Dictionary = apply_hit_poison(a, d, ctx, sk_dict, int(am84.get("neutral", 0)))
	if int(po88.get("poison", 0)) > 0:
		inflict_poison = mini(100, inflict_poison + int(po88.get("poison", 0)))
		txwz.append("中毒+%d" % int(po88.get("poison", 0)))
	if bool(po88.get("clear_d", false)):
		ctx["poison_clear_d"] = true
	if bool(po88.get("clear_a", false)):
		ctx["poison_clear_a"] = true
		# Round 83：命中后长尾状态产生端与伤害修正（TGLX/LSQ/XMQT/DJSG/HGSS/DQHS/GMYS）
	var late83: Dictionary = _apply_late_hit_states(a, d, sk_dict, hurt6, ctx)
	hurt6 = float(late83.get("hurt", hurt6))
	var late83_ev: Variant = late83.get("events", [])
	if late83_ev is Array:
		for le83 in (late83_ev as Array):
			txwz.append(String(le83))
	var def_guard_events: Array = cast_guards.duplicate()
	for je2 in jgh_events_arr:
		if not def_guard_events.has(je2):
			def_guard_events.append(je2)
	var dq_ev_one: String = String(d.get("def_qi_event", "")).strip_edges()
	if not dq_ev_one.is_empty() and not def_guard_events.has(dq_ev_one):
		def_guard_events.append(dq_ev_one)
	var dq_ev_list: Variant = d.get("def_qi_events", [])
	if dq_ev_list is Array:
		for dqe in (dq_ev_list as Array):
			var dqes: String = String(dqe).strip_edges()
			if not dqes.is_empty() and not def_guard_events.has(dqes):
				def_guard_events.append(dqes)
	return {
		"hurt": hurt6,
		"crit": is_crit,
		"steps": steps,
		"mastery_adv_pct": mastery_adv_pct,
		"flaw_bonus_pct": flaw_bonus_pct,
		"inflict_hurt": inflict_hurt,
		"base_injury": int(am84.get("injury", 0)),
		"inflict_poison": inflict_poison,
		"inflict_seal": inflict_seal,
		"inflict_khcm": inflict_khcm,
		"txwz": txwz,
		"jz_txt": rh85_txt,
		"shaqi": maxi(0, int(am84.time_penalty)),
		"final_ang": qi_ctx.ang, "final_dng": qi_ctx.dng,
		"nght": int(qi_ctx.get("nght", 0)),
		"jgh_events": jgh_events_arr,
		"def_guard_events": def_guard_events,
		"tao_speed_changed":tao_hit.speed_changed,
		"raging": is_raging,
		"tmp1000_event": tmp1000_event,
		"nzft_hits": nzft.get("hits", []),
		"reflection_name": nzft.get("name", "逆转乾坤反弹" if ctx.has("nzft") else "乾坤大挪移反弹"),
		"dgmb": bool(ctx.get("dgmb", false)),
		"time_penalty": int(am84.get("time_penalty", 0)),
		"hit_neutralized": int(am84.get("neutral", 0)),
		"poison_clear_d": bool(ctx.get("poison_clear_d", false)),
		"poison_clear_a": bool(ctx.get("poison_clear_a", false)),
	}

## 护体真气类天赋气防加成（src: 97327-97593 / 97419-97485）
## 队伍守方先判定 JLSD(0, 实战/20 上限35 + 天书数量*3)；非队伍直接生效。
## 名单：胡家真气568、铁锁横江595、独孤真气596、擒龙功护体50、珈楼罗真气103、
## 混元霹雳功护体13/18、鹰王真气12、寒冰真气22/497/498、参合真气113、日月·同辉26、
## 丐王真气69（战188除外）、玉女真气607（战272/273除外）、奇门奥义57、碧针绕体164、
## 玄冥真气592/593、大鹏展翅597(六如觉醒1)、59(六如觉醒1)。
## opts: def_qi_roll100, warid
static func defender_qi_talent_bonus(d: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"bonus": 0, "event": "", "gate": false}
	if d.is_empty():
		return out
	var pid: int = _unit_pid(d)
	var in_team: bool = bool(d.get("is_party", String(d.get("team", "")) == "ally"))
	var rp: Dictionary = _raw_props(d)
	var szadd: int = clampi(int(float(int(rp.get("实战", d.get("war_exp", 0)))) / 20.0), 0, 35)
	var tianshu: int = int(base.get("天书数量", 0))
	var gate_ok: bool = true
	if in_team:
		var roll: int = int(opts.get("def_qi_roll100", -1))
		gate_ok = passive_jlsd(d, 0, szadd + tianshu * 3, base, roll)
	out["gate"] = gate_ok
	if not gate_ok:
		return out
	var bonus: int = 0
	var ev: String = ""
	var awk: int = int(rp.get("六如觉醒", d.get("liuru_awaken", 0)))
	if match_id(pid, 47, base):
		var zs_def: int = maxi(0, int(d.get("zsmt", 0)))
		if zs_def > 0:
			bonus = 200 * zs_def
			ev = "紫色曼陀"
	elif match_id(pid, 568, base):
		bonus = 800 if in_team else 1600
		ev = "胡家真气"
	elif match_id(pid, 595, base):
		bonus = 800 if in_team else 1600
		ev = "铁锁横江"
	elif match_id(pid, 596, base):
		bonus = 1000 if in_team else 2000
		ev = "独孤真气"
	elif match_id(pid, 50, base):
		bonus = 1000 if in_team else 2000
		ev = "擒龙功护体"
	elif match_id(pid, 103, base):
		bonus = 800 if in_team else 1200
		ev = "珈楼罗真气"
	elif match_id(pid, 13, base) or match_id(pid, 18, base):
		bonus = 600 if in_team else 1200
		ev = "混元霹雳功护体"
	elif match_id(pid, 12, base):
		bonus = 600 if in_team else 1200
		ev = "鹰王真气"
	elif match_id(pid, 22, base) or match_id(pid, 497, base) or match_id(pid, 498, base):
		bonus = 500 if in_team else 1500
		ev = "寒冰真气"
	elif match_id(pid, 113, base):
		bonus = 600 if in_team else 1800
		ev = "参合真气"
	elif match_id(pid, 26, base):
		bonus = 600 if in_team else 1800
		ev = "日月·同辉"
	elif match_id(pid, 69, base):
		if int(opts.get("warid", -1)) != 188:
			bonus = 800 if in_team else 1200
			ev = "丐王真气"
	elif match_id(pid, 607, base):
		if int(opts.get("warid", -1)) != 272 and int(opts.get("warid", -1)) != 273:
			bonus = 500 if in_team else 1000
			ev = "玉女真气"
	elif match_id(pid, 57, base):
		bonus = 600 if in_team else 1200
		ev = "奇门奥义"
	elif match_id(pid, 164, base):
		bonus = 500 if in_team else 1000
		ev = "碧针绕体"
	elif match_id(pid, 592, base) or match_id(pid, 593, base):
		bonus = 500 if in_team else 1000
		ev = "玄冥真气"
	elif match_id(pid, 597, base) and awk >= 1:
		bonus = 1000
		ev = "大鹏展翅"
	elif match_id(pid, 59, base) and awk >= 1:
		bonus = 1000
	out["bonus"] = bonus
	out["event"] = ev
	return out

## 太极宗师·难知如阴 / 无根无形（src: 99971-100043 / 105831 / 105959）
## 守方 ID5：
##   第1次 random(10)<6（1..5）：未处于天网恢恢(TLDW)时「无根无形」伤害 ×0.5；
##   否则第2次 random(10)<=5（1..5）触发如阴：
##     攻方心念合一 → 消耗一次心念免疫（心念合一·破），不打断；
##     攻方 QKJQ==7 且非 LDJX/TSFJ → QKJQ=4（乾坤聚气·破），不打断；
##     攻方 ID624 且天书>=9 → 天外飞仙·破，不打断；
##     攻方 ID566 且 HXYD>2 → 魂系一刀·破，伤害/气攻 ×0.5，不打断；
##     其余：ACT=99 打断（interrupt=true），事件「太极宗师·难知如阴」。
## opts: base, r1_10, r2_10, tldw, ldjx, tsfj, hxyd, tianshu, defer_xnh_consume
static func tai_ji_zongshi_defense(a: Dictionary, d: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"triggered": false, "hurt_mult": 1.0, "ang_mult": 1.0,
		"interrupt": false, "event": "", "xnh_consumed": false, "xnh_would_consume": false, "mode": ""}
	if a.is_empty() or d.is_empty():
		return out
	if String(a.get("team", "")) == String(d.get("team", "")):
		return out
	if not match_id(_unit_pid(d), 5, base):
		return out
	var r1: int = int(opts.get("r1_10", randi_range(1, 10)))
	if r1 < 6:
		out["triggered"] = true
		if bool(opts.get("tldw", false)):
			out["mode"] = "tldw_bypass"
			return out
		out["hurt_mult"] = 0.5
		out["event"] = "无根无形"
		out["mode"] = "wugen"
		return out
	var r2: int = int(opts.get("r2_10", randi_range(1, 10)))
	if r2 > 5:
		return out
	return resolve_yin_interrupt(a, base, opts, "太极宗师·难知如阴")

static func resolve_yin_interrupt(a: Dictionary, base: Dictionary, opts: Dictionary, caption: String) -> Dictionary:
	var out: Dictionary = {"triggered": true, "hurt_mult": 1.0, "ang_mult": 1.0,
		"interrupt": false, "event": "", "xnh_consumed": false, "xnh_would_consume": false, "mode": ""}
	if int(a.get("xnh_active", 0)) > 0:
		out["event"] = "难知如阴·心念合一·破"
		out["mode"] = "xnh"
		if bool(opts.get("defer_xnh_consume", false)):
			out["xnh_would_consume"] = true
		else:
			out["xnh_consumed"] = xnh_consume_immunity(a)
		return out
	var qkjq: int = int(opts.get("qkjq", a.get("qkjq", 0)))
	if qkjq == 7 and not bool(opts.get("ldjx", a.get("ldjx", false))) 			and not bool(opts.get("tsfj", a.get("tsfj", false))):
		a["qkjq"] = 4
		out["event"] = "难知如阴·乾坤聚气·破"
		out["mode"] = "qkjq"
		return out
	var pid: int = _unit_pid(a)
	var tianshu: int = int(opts.get("tianshu", base.get("天书数量", 0)))
	if match_id(pid, 624, base) and tianshu >= 9:
		out["event"] = "难知如阴·天外飞仙·破"
		out["mode"] = "tianwai"
		return out
	if match_id(pid, 566, base) and int(opts.get("hxyd", a.get("hxyd", 0))) > 2:
		out["hurt_mult"] = 0.5
		out["ang_mult"] = 0.5
		out["event"] = "难知如阴·魂系一刀·破"
		out["mode"] = "hunxi"
		return out
	out["interrupt"] = true
	out["event"] = caption
	out["mode"] = "interrupt"
	return out

## 攻方队友真气/天赋加力（src: 129573-129805；队伍成员需先过 JLSD(0, 实战/20 + 天书*3) 门槛）
## 覆盖：595 铁锁横江、596 独孤真气、69 丐王真气、57 奇门奥义、22/497/498 寒冰真气、
## 113 参合真气、26 魔帝·吸星、18 混元霹雳功加力/魔相·幻阴、12 鹰王真气、47 紫色曼陀（ZSMT*200）。
## 返回 {"gate":bool,"ang_add":int,"events":Array}
static func attacker_qi_extra_bonus(a: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"gate": true, "ang_add": 0, "events": []}
	if a.is_empty():
		return out
	var rp: Dictionary = _raw_props(a)
	var pid: int = _unit_pid(a)
	var in_team: bool = bool(a.get("is_party", String(a.get("team", "")) == "ally"))
	var szadd: int = clampi(int(float(int(rp.get("实战", a.get("war_exp", 0)))) / 20.0), 0, 35)
	var tianshu: int = int(base.get("天书数量", 0))
	if in_team:
		var gate: bool = passive_jlsd(a, 0, szadd + tianshu * 3, base,
			int(opts.get("att_qi_roll100", -1)))
		out["gate"] = gate
		if not gate:
			return out
	var add: int = 0
	var events: Array = []
	if match_id(pid, 595, base):
		add = 600 if in_team else 1200
		events.append("铁锁横江")
	elif match_id(pid, 596, base):
		add = 1000 if in_team else 2000
		events.append("独孤真气")
	elif match_id(pid, 69, base):
		add = 800 if in_team else 1200
		events.append("丐王真气")
	elif match_id(pid, 57, base):
		add = 500 if in_team else 1000
		events.append("奇门奥义")
	elif match_id(pid, 22, base) or match_id(pid, 497, base) or match_id(pid, 498, base):
		add = 500 if in_team else 1000
		events.append("寒冰真气")
	elif match_id(pid, 113, base):
		add = 600 if in_team else 1200
		events.append("参合真气")
	elif match_id(pid, 26, base):
		add = 600 if in_team else 1200
		events.append("魔帝·吸星")
	elif match_id(pid, 18, base):
		add = 600 if in_team else 1200
		events.append("混元霹雳功加力")
		events.append("魔相·幻阴")
	elif match_id(pid, 12, base):
		add = 600 if in_team else 1200
		events.append("鹰王真气")
	if match_id(pid, 47, base):
		var zs_att: int = maxi(0, int(a.get("zsmt", 0)))
		if zs_att > 0:
			add += 200 * zs_att
			events.append("紫色曼陀")
	out["ang_add"] = add
	out["events"] = events
	return out

## 武功到极判定（PersonKFJ）：raw_props 武功1..12 中指定武功等级 >= 990 + add_lv
static func passive_person_kf_max(u: Dictionary, kf: int, add_lv: int = 0) -> bool:
	if u.is_empty() or kf <= 0:
		return false
	var rp: Dictionary = _raw_props(u)
	for i in range(1, 13):
		if int(rp.get("武功%d" % i, 0)) == kf and int(rp.get("武功等级%d" % i, 0)) >= 990 + add_lv:
			return true
	return false

## 天赋外功判定 Given_WG：raw_props 天赋外功1..4 是否包含指定武功
static func given_wg(u: Dictionary, wg_id: int) -> bool:
	if u.is_empty():
		return false
	var rp: Dictionary = _raw_props(u)
	for i in range(1, 5):
		if int(rp.get("天赋外功%d" % i, 0)) == wg_id:
			return true
	return false

## TrueZF（指法系真实兵器值；src: 49553-49569）：指法技巧 + PersonKF98?10 + 武器277?30 + 主运98×1.2
static func true_zf(u: Dictionary, base: Dictionary = {}) -> int:
	if u.is_empty():
		return 0
	var rp: Dictionary = _raw_props(u)
	var zf: int = int(rp.get("指法技巧", u.get("finger", 0)))
	if passive_person_kf(u, 98):
		zf += 10
	if int(rp.get("武器", u.get("weapon", -1))) == 277:
		zf += 30
	if passive_curr_ng(u, 98, base):
		zf += int(float(zf) * 0.2)
	return zf

## TrueQZ（拳掌系真实兵器值；src: 49532-49552）
static func true_qz(u: Dictionary, base: Dictionary = {}) -> int:
	if u.is_empty():
		return 0
	var rp: Dictionary = _raw_props(u)
	var qz: int = int(rp.get("拳掌功夫", u.get("palm", 0)))
	if match_id(_unit_pid(u), 69, base):
		qz += int(float(qz + int(rp.get("特殊兵器", u.get("special_weapon", 0)))) * 0.15)
	if passive_person_kf(u, 98):
		qz += 10
	if int(rp.get("武器", u.get("weapon", -1))) == 277:
		qz += 30
	if passive_curr_ng(u, 98, base):
		qz += int(float(qz) * 0.2)
	return qz

## TrueKfKind(wugong, pid)（src: 51275-51286）：武功自身类型；武功 181（专属武功）按人物
## 专属 CC.ZSZS 类型覆盖（单机 GetPersonID：标准主角→280+标准、畅想→Base.畅想；目前 ZSZS 表仅含
## 24 摧心掌=1、151 霹雳掌=1、625 太乙分光剑=3、676 虎爪绝户手=2）。
const CustomRange := preload("res://scripts/battle/custom_skill_range.gd")
static func true_kf_kind(skill: Dictionary, skill_id: int, pid: int, base: Dictionary = {}) -> int:
	var kf: int = skill_jy_int(skill, "武功类型", 0)
	if kf <= 0:
		kf = _content_wugong_type(skill_id)
	if skill_id == 181:
		kf = int(CustomRange.resolve(pid, base).get("wt", kf))
	return kf

## WeaponForgeType(id, type_2)（src: 35695-35760）：单机 GetForgeIndexByID=1。
## forge_list 为 4 个打造武器 id（对应 type_2=1..4，通常来自存档「锻造数据」）。
## 返回 1=主武器匹配；2=副手匹配（217/218 仅 ID154 可计入）；0=不匹配。
static func weapon_forge_type(u: Dictionary, type_2: int, forge_list: Array = [], base: Dictionary = {}) -> int:
	if u.is_empty() or type_2 < 1 or type_2 > 4:
		return 0
	if forge_list.size() < type_2:
		return 0
	var forge_id: int = int(forge_list[type_2 - 1])
	if forge_id <= 0:
		return 0
	var rp: Dictionary = _raw_props(u)
	var t1: int = int(rp.get("武器", u.get("weapon", -1)))
	var t2: int = int(rp.get("副手", u.get("offhand", -1)))
	var pid: int = _unit_pid(u)
	if t1 > 0:
		if t1 == forge_id:
			return 1
		if t2 > 0:
			if (t2 == 217 or t2 == 218) and match_id(pid, 154, base):
				if t2 == forge_id:
					return 2
			return 0
		return 0
	if t2 > 0:
		if (t2 == 217 or t2 == 218) and match_id(pid, 154, base):
			if t2 == forge_id:
				return 2
		return 0
	return 0

## CC.NWZH 表（src: 61936-61965）：主运内功 id → 浑然天成可加成武功列表
const NWZH_TABLE := {
	0: [999], 85: [14], 87: [131, 146, 167, 176], 88: [71, 72, 73, 81, 121, 173],
	89: [30, 31, 32, 33, 34, 48, 166], 90: [40, 60, 114, 169], 92: [23, 24],
	94: [28, 63], 95: [9, 144], 96: [1, 35, 61], 97: [4, 5, 23, 93, 56, 174],
	98: [51, 123, 126, 66, 43, 178], 99: [7, 10, 36], 100: [39, 158],
	101: [8, 14], 102: [28, 163], 103: [83, 148], 104: [77], 105: [48, 166],
	106: [20, 65, 117, 16, 46, 179, 41, 170, 37, 60], 107: [164, 165],
	108: [86, 127, 155], 132: [3, 6, 79, 42, 130], 133: [22, 82, 119, 125],
	160: [20, 65, 117], 161: [16, 46, 179], 162: [41, 170, 37, 60],
	177: [10, 40, 60, 114, 169, 154, 7, 36],
}

## NWZHWG(pid, wugong)（src: 47401-47780）：浑然天成判定（flag nil 口径）
static func nwzhwg_ok(u: Dictionary, wugong: int, base: Dictionary = {}, opts: Dictionary = {}) -> bool:
	if u.is_empty() or wugong <= 0:
		return false
	var rp: Dictionary = _raw_props(u)
	var pid: int = _unit_pid(u)
	var dzxy: int = int(opts.get("dzxy", base.get("dzxy", 0)))
	var r3: int = int(opts.get("nwzh_roll3", randi_range(1, 3)))
	var main_ng: int = int(rp.get("主运内功", u.get("curr_ng", 0)))
	var kf9: int = int(rp.get("九阳", u.get("jiuyang", 0)))
	var talent: int = int(rp.get("天赋内功", u.get("tf_ng", 0)))
	if main_ng == 0:
		if match_bz(pid, 6, base) and passive_person_kf(u, talent) and r3 == 1:
			var ng2: int = talent
			if ng2 == 106:
				if kf9 == 1:
					ng2 = 160
				elif kf9 == 2:
					ng2 = 161
				elif kf9 == 3:
					ng2 = 162
			var arr: Variant = NWZH_TABLE.get(ng2, [])
			return arr is Array and wugong in (arr as Array)
		return false
	var nw: int = wugong
	if dzxy == 1:
		nw = 43
	if match_id(pid, 118, base) and wugong == int(rp.get("武功3", 0)):
		nw = 43
	var zyng: int = main_ng
	if zyng == 106 and not match_id(pid, 9, base):
		if kf9 == 1:
			zyng = 160
		elif kf9 == 2:
			zyng = 161
		elif kf9 == 3:
			zyng = 162
	if zyng == 105:
		var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
		var kh: int = int(rp.get("葵花", u.get("kuihua", 0)))
		if (not in_team) or kh != 1:
			zyng = 0
	var arr2: Variant = NWZH_TABLE.get(zyng, [])
	if arr2 is Array:
		for v in (arr2 as Array):
			if int(v) == nw:
				return true
		if zyng == 107 and match_id(pid, 55, base) and nw == 26:
			return true
	if match_bz(pid, 6, base) and passive_person_kf(u, talent) and r3 == 1:
		var nw2: int = 43 if dzxy == 1 else wugong
		var ng3: int = talent
		if ng3 == 106:
			if kf9 == 1:
				ng3 = 160
			elif kf9 == 2:
				ng3 = 161
			elif kf9 == 3:
				ng3 = 162
		var arr3: Variant = NWZH_TABLE.get(ng3, [])
		if arr3 is Array:
			for v3 in (arr3 as Array):
				if int(v3) == nw2:
					return true
	return false

## WuyueJF(id)（src: 49449-49466）：武功1..12 中 30..34（五岳剑法）等级>=990 的数量 >=5
static func wuyue_jf(u: Dictionary) -> bool:
	var rp: Dictionary = _raw_props(u)
	var n: int = 0
	for i in range(1, 13):
		var kf: int = int(rp.get("武功%d" % i, 0))
		if kf >= 30 and kf <= 34 and int(rp.get("武功等级%d" % i, 0)) >= 990:
			n += 1
	return n >= 5

## TrueWGM(wugongid, pid)（src: dream_v2_zh.lua:49709-49825）：
## 先按战中招式变体标志替换，再按人物身份/装备/觉醒覆写；供喊招语音等一致调用。
static func true_wgm(wugongid: int, actor: Dictionary, skill_name: String = "", base: Dictionary = {}, opts: Dictionary = {}) -> String:
	var wgm: String = skill_name
	if wugongid == 1 and int(actor.get("lhq_bnz", 0)) == 1:
		wgm = "般若掌"
	elif wugongid == 22 and int(actor.get("jgz_dmz", 0)) == 1:
		wgm = "达摩掌"
	elif wugongid == 24 and int(actor.get("xm_rlz", 0)) == 1:
		wgm = "千手如来掌"
	elif wugongid == 3 and int(actor.get("wd_clsz", 0)) == 1:
		wgm = "赤练神掌"
	elif (wugongid == 13 or wugongid == 5) and (bool(opts.get("wgzh", false)) or bool(actor.get("wgzh", false))):
		wgm = "寒冰烈火掌"
	if wugongid == 0:
		return wgm
	var rp: Dictionary = _raw_props(actor)
	var pid: int = _unit_pid(actor)
	if wugongid == 64:
		if match_bz(pid, 4, base):
			wgm = "无名刀法"
	elif wugongid == 4:
		if match_id(pid, 109, base) and int(rp.get("武器", actor.get("weapon_id", 0))) == 276:
			wgm = "鹰蛇生死搏"
	elif wugongid == 101:
		if int(rp.get("八荒", 0)) == 1:
			var nl_type: int = int(rp.get("内力性质", actor.get("neili_type", 0)))
			if nl_type == 1 or match_bz(pid, 6, base):
				wgm = "不老长春功"
			elif nl_type == 0:
				wgm = "唯我独尊功"
	elif wugongid == 3:
		if match_id(pid, 2, base):
			wgm = "五毒神砂掌" if int(rp.get("个人觉醒", 0)) == 11111 else "毒砂掌"
	elif wugongid == 32:
		if match_id(pid, 20, base) and wuyue_jf(actor):
			wgm = "衡山五神剑"
	elif wugongid == 91:
		var lq: int = int(rp.get("六如觉醒", 0))
		wgm = "风林火山功" if lq == 1 else ("六如苍龙诀" if lq == 2 else "炎炎功")
	elif wugongid == 28:
		if match_id(pid, 680, base):
			wgm = "青莲剑歌"
	elif wugongid == 78:
		if match_id(pid, 594, base):
			wgm = "呼延十八鞭"
	return wgm

## TrueYJ（御剑系真实兵器值；src: 49571-49588）：御剑能力 + PersonKF98?10 + 五岳剑法?70 + 主运98×1.2
static func true_yj(u: Dictionary, base: Dictionary = {}) -> int:
	if u.is_empty():
		return 0
	var rp: Dictionary = _raw_props(u)
	var yj: int = int(rp.get("御剑能力", u.get("sword", 0)))
	if passive_person_kf(u, 98):
		yj += 10
	if wuyue_jf(u):
		yj += 70
	if passive_curr_ng(u, 98, base):
		yj += int(float(yj) * 0.2)
	if int(u.get("jjjp", rp.get("jjjp", 0))) == 4:
		yj = int(yj / 2)
	return yj

## TrueSD（刀法系真实兵器值；src: 49589-49603）：耍刀技巧 + PersonKF98?10 + 主运98×1.2；JJJP==5 时再×0.5。
static func true_sd(u: Dictionary, base: Dictionary = {}) -> int:
	if u.is_empty():
		return 0
	var rp: Dictionary = _raw_props(u)
	var sd: int = int(rp.get("耍刀技巧", u.get("blade", 0)))
	if passive_person_kf(u, 98):
		sd += 10
	if passive_curr_ng(u, 98, base):
		sd += int(float(sd) * 0.2)
	if int(u.get("jjjp", rp.get("jjjp", 0))) == 5:
		sd = int(float(sd) * 0.5)
	return sd


## WXBG 兵器归类计数（src: 49467-49480）：掌法类武功 {16,46,37,60,56,170,174,179} 数 - 1；
## 181 且 ID625 额外 +1。
static func wxbg_count(u: Dictionary, base: Dictionary = {}) -> int:
	if u.is_empty():
		return -1
	var rp: Dictionary = _raw_props(u)
	var n: int = -1
	var has_slots: bool = rp.has("武功1") or rp.has("武功2")
	var pid: int = _unit_pid(u)
	if has_slots:
		for i in range(1, 13):
			var kf: int = int(rp.get("武功%d" % i, 0))
			if kf in [16, 46, 37, 60, 56, 170, 174, 179]:
				n += 1
			elif kf == 181 and match_id(pid, 625, base):
				n += 1
		return n
	var sl_v: Variant = u.get("skills_list", null)
	if sl_v is Array:
		for sk_v in (sl_v as Array):
			if not (sk_v is Dictionary):
				continue
			var kf2: int = int((sk_v as Dictionary).get("id", 0))
			if kf2 in [16, 46, 37, 60, 56, 170, 174, 179]:
				n += 1
			elif kf2 == 181 and match_id(pid, 625, base):
				n += 1
	return n

## get_random_array(WAR.SXSX, 1, maxn)（src: 36598-36615）：从 SXSX {1,2,3,4,1,2,3,4} 前 maxn 项生成乱序序列。
## opts 可传 sixiang_seq_override（数组）或 sixiang_seq_rands（0..1 浮点数组）作确定性探针。
static func _sixiang_gen_seq(maxn: int, override_v: Variant = null, rands_v: Variant = null) -> Array:
	var src: Array = [1, 2, 3, 4, 1, 2, 3, 4]
	if override_v is Array and not (override_v as Array).is_empty():
		var ov: Array = override_v as Array
		var out_ov: Array = []
		for i in range(maxn):
			out_ov.append(int(ov[i % ov.size()]))
		return out_ov
	return _draw_permutation(src.slice(0, maxn), rands_v)


# Lua get_random_array 36598–36615，对剩余下标区间四舍五入后从末位开始写入。
static func _draw_permutation(array: Array, rands_v: Variant = null) -> Array:
	var maxn := array.size()
	var rnd_arr: Array = []
	rnd_arr.resize(maxn)
	var length2: int = maxn
	for i3 in range(1, maxn + 1):
		var rv: float = float((rands_v as Array)[i3 - 1]) \
			if (rands_v is Array and i3 - 1 < (rands_v as Array).size()) else randf()
		var idx2: int = clampi(int(floor(1.0 + float(maxn - i3) * rv + 0.5)), 1, maxn)
		rnd_arr[length2 - 1] = array[idx2 - 1]
		var tmp: int = int(array[idx2 - 1])
		array[idx2 - 1] = array[length2 - 1]
		array[length2 - 1] = tmp
		length2 -= 1
	return rnd_arr

## 四象掌法 170（src: 122433-122442 / 135306-135560）
##   · 首次使用初始化 SXZF；按 _t0[290]（ID6/629/646觉醒1/564+天赋162或106/WXBG>=3）决定强化（序列）或随机；
##   · 强化：SXZSX = get_random_array(SXSX,1,maxn)（ID6=6、觉醒646=4、564天赋/629/WXBG>=3=7、否则8），
##     按 GXSX 依次取 SXQF；集齐 4 象或（暴怒 LQZ==100 且（Given_WG170 / TrueQZ>=200 / JLSD(0,50)））→
##     SXLJ=1、SXJY=1（强化=2）、气攻 +1000、WS=1；
##   · 强化完成时按 SXQF 置 WXJZ（1→3 太阳·灼烧 / 2→5 少阳·内伤 / 3→2 太阴·冰封 / 4→4 少阴·中毒）；
##   · 主运轻功 140 且 SXJY 存在 → KFKJ=1 事件「四象步法」。
## opts: base, sixiang_seq_override, sixiang_seq_rands, sixiang_rand4, sixiang_jlsd_roll100, sixiang_act
static func apply_sixiang_attack(a: Dictionary, skill: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ang_add": 0, "events": [], "completed": false, "sxqf": 0, "sxjy": 0,
		"wxiz": 0, "kfkj": false, "maxn": 0, "seq_len": 0, "sxzf_len": 0}
	if a.is_empty():
		return out
	var sk_id: int = int(skill.get("id", a.get("skill_id", 0)))
	if sk_id != 170:
		return out
	var pid: int = _unit_pid(a)
	var rp: Dictionary = _raw_props(a)
	var awk: int = _personal_awakening(a)
	var events: Array = []
	# 首次使用 170：初始化本场四象收集表（122433-122442）
	if not bool(a.get("sxfr_used", false)):
		a["sxzf"] = []
		a["sxfr_used"] = true
	var sxzf: Array = []
	var sz_v: Variant = a.get("sxzf", null)
	if sz_v is Array:
		for zv in (sz_v as Array):
			sxzf.append(int(zv))
	# _t0[290] 特殊（135310-135338）
	var tf_ng: int = int(rp.get("天赋内功", a.get("tf_ng", 0)))
	var given_162: bool = tf_ng == 162
	var given_106: bool = tf_ng == 106
	var special: bool = match_id_awakened(pid, 646, 1, base, awk) or match_id(pid, 6, base) \
		or match_id(pid, 629, base) or (match_id(pid, 564, base) and (given_162 or given_106)) \
		or wxbg_count(a, base) >= 3
	var jy: int = int(rp.get("九阳", 0))
	var person106: bool = passive_person_kf(a, 106)
	var person162: bool = passive_person_kf(a, 162)
	var curr106: bool = passive_curr_ng(a, 106, base)
	var curr162: bool = passive_curr_ng(a, 162, base)
	var strong: bool = special or (jy == 3 and person106) or person162
	var maxn: int = 0
	var sxqf: int = 0
	if not strong:
		# 135355-135358：随机 1..4
		sxqf = int(opts.get("sixiang_rand4", randi_range(1, 4)))
		if sxqf < 1 or sxqf > 4:
			sxqf = randi_range(1, 4)
	else:
		maxn = 8
		if match_id(pid, 6, base):
			maxn = 6
		if match_id_awakened(pid, 646, 1, base, awk):
			maxn = 4
		if match_id(pid, 564, base) and (given_162 or given_106):
			maxn = 7
		if match_id(pid, 629, base) or wxbg_count(a, base) >= 3:
			maxn = 7
		if sxzf.is_empty():
			# 135397-135405
			a["sxsx_seq"] = _sixiang_gen_seq(maxn, opts.get("sixiang_seq_override", null),
				opts.get("sixiang_seq_rands", null))
			a["gxsx"] = 0
		var seq_v: Variant = a.get("sxsx_seq", [])
		var seq: Array = seq_v as Array if seq_v is Array else []
		var gx: int = int(a.get("gxsx", 0)) + 1
		a["gxsx"] = gx
		if maxn < gx or gx < 1 or gx > seq.size():
			sxqf = int(opts.get("sixiang_rand4", randi_range(1, 4)))
			if sxqf < 1 or sxqf > 4:
				sxqf = randi_range(1, 4)
		else:
			sxqf = int(seq[gx - 1])
	# 135418-135423：加入 SXZF
	if not sxzf.has(sxqf):
		sxzf.append(sxqf)
	a["sxzf"] = sxzf
	# 135423-135489：齐 4 象 / 强化追加判定
	var to2489: bool = sxzf.size() == 4
	if not to2489:
		var strong_ok: bool = special or (jy == 3 and curr106) or curr162
		var lqz_full_a: bool = int(a.get("rage", 0)) >= RAGE_MAX
		if strong_ok and lqz_full_a:
			if given_wg(a, 170) or true_qz(a, base) >= 200 \
					or passive_jlsd(a, 0, 50, base, int(opts.get("sixiang_jlsd_roll100", -1))):
				to2489 = true
	var goto2490: bool = false
	if to2489:
		var lqz_full_b: bool = int(a.get("rage", 0)) >= RAGE_MAX
		if int(opts.get("sixiang_act", 1)) == 1 or int(a.get("sxlj", 0)) != 0 or lqz_full_b:
			goto2490 = true
	var completed: bool = false
	var sxjy: int = 0
	var ang_add: int = 0
	if goto2490:
		completed = true
		a["sxlj"] = 1
		sxjy = 2 if special else 1
		a["sxjy"] = sxjy
		ang_add += 1000
		a["ws"] = 1
		events.append("四象掌法·太极生两仪·两仪生四象")
	elif a.has("sxjy"):
		a.erase("sxjy")
	a["sxqf"] = sxqf
	# 135491-135543：效果事件 / WXJZ
	var wxiz: int = 0
	if sxjy == 2:
		match sxqf:
			1:
				wxiz = 3
				events.append("太阳·灼烧")
			2:
				wxiz = 5
				events.append("少阳·内伤")
			3:
				wxiz = 2
				events.append("太阴·冰封")
			4:
				wxiz = 4
				events.append("少阴·中毒")
		a["wxiz"] = wxiz
	else:
		var wx_names: Dictionary = {1: "太阳", 2: "少阳", 3: "太阴", 4: "少阴"}
		events.append("四象.%s" % String(wx_names.get(sxqf, "太阳")))
	# 135544-135560：四象步法 KFKJ
	var kfkj_set: bool = false
	if passive_curr_qg(a, 140, base) and int(a.get("sxjy", 0)) != 0:
		a["kfkj"] = 1
		kfkj_set = true
		events.append("四象步法")
	out["ang_add"] = ang_add
	out["events"] = events
	out["completed"] = completed
	out["sxqf"] = sxqf
	out["sxjy"] = sxjy
	out["wxiz"] = wxiz
	out["kfkj"] = kfkj_set
	out["maxn"] = maxn
	out["seq_len"] = (a["sxsx_seq"] as Array).size() if a.get("sxsx_seq", null) is Array else 0
	out["sxzf_len"] = sxzf.size()
	return out


## Round 89：四象掌法·太极生两仪·两仪生四象 的 9×9 范围标记格（src: 135482-135489 + 138026-138038
##   SetWarMap(x±4, y±4, 4, 1)；SetWarMap 越界 0..63 直接返回，src: 170311-170325）
static func sixiang_mark_cells(center: Vector2i, size: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for mx in range(center.x - 4, center.x + 5):
		for my in range(center.y - 4, center.y + 5):
			if mx < 0 or my < 0 or mx > 63 or my > 63:
				continue
			if size > 0 and (mx >= size or my >= size):
				continue
			cells.append(Vector2i(mx, my))
	return cells


## 太玄经（130488-130728）：先判定十步一杀是否将杀伤范围收为单点，再向所有命中目标复用气攻结果。
static func taixuan_segment(a: Dictionary, base: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var pid := _unit_pid(a)
	var raging := int(a.get("rage", 0)) >= RAGE_MAX
	var single := false
	var events: Array = []
	var add := 0
	# ID38 太玄经（130488-130595）
	if match_id(pid, 38, base):
		var ts: int = int(a.get("tszs", opts.get("tszs", 0)))
		var poem: Dictionary = {1: "赵客缦胡缨 吴钩霜雪明", 2: "银鞍照白马 飒沓如流星",
			3: "三杯吐然诺 五岳倒为轻", 4: "纵死侠骨香 不惭世上英", 5: "谁能书阁下 白首太玄经"}
		if ts >= 1 and ts <= 5:
			if raging or passive_jlsd(a, 20, 90, base, int(opts.get("tai_xuan_roll100", -1))):
				add += 1200
				events.append(String(poem.get(ts, "太玄经")))
		elif ts >= 6:
			if raging or passive_jlsd(a, 20, 90, base, int(opts.get("tai_xuan_roll100", -1))):
				add += 1200
				events.append("十步杀一人 千里不留行")
				if passive_jlsd(a, 20, 70, base,
						int(opts.get("tai_xuan_roll2_100", opts.get("tai_xuan_roll100", -1)))):
					add += 1200
					events.append("十步一杀")
					single = true
	# ID680 太玄经（130597-130728）
	if match_id(pid, 680, base):
		var ts2: int = int(a.get("tszs", opts.get("tszs", 0)))
		var lbys: bool = bool(opts.get("lbys", a.get("lbys", false)))
		var poem2: Dictionary = {1: "赵客缦胡缨 吴钩霜雪明", 2: "银鞍照白马 飒沓如流星",
			3: "三杯吐然诺 五岳倒为轻", 4: "纵死侠骨香 不惭世上英", 5: "谁能书阁下 白首太玄经"}
		if ts2 == 0 and match_id(pid, 680, base) and not lbys:
			add += 1200
		elif ts2 >= 1 and ts2 <= 5:
			add += 1200
			events.append(String(poem2.get(ts2, "太玄经")))
			if not lbys:
				add += 1200
		elif ts2 == 6 or (match_id(pid, 680, base) and lbys):
			if not lbys:
				add += 1200
			add += 1200
			events.append("十步杀一人 千里不留行")
			var dzmd_b: bool = bool(opts.get("dzmd", a.get("dzmd", false)))
			var r680: int = int(opts.get("id680_roll100", opts.get("tai_xuan_roll100", -1)))
			var ok680: bool = passive_jlsd(a, 0, 50 + (30 if dzmd_b else 0), base, r680)
			if not ok680 and raging:
				ok680 = passive_jlsd(a, 0, 40 + (60 if dzmd_b else 0), base,
					int(opts.get("id680_rage_roll100", r680)))
			if lbys or ok680:
				add += 1200
				events.append("十步一杀")
				single = true
	return {"ang_add": add, "events": events, "single": single}

## 179136-179145：李白本尊醉态太玄，预览与结算共享同一次掷骰。
static func prepare_lbys(u: Dictionary, roll10: int = -1) -> void:
	if _unit_pid(u) != 680 or not bool(u.get("dzmd", false)) or int(u.get("skill_id", 0)) != 102 or u.has("lbys"):
		return
	u["lbys"] = (roll10 if roll10 > 0 else randi_range(1, 10)) < 3

## 127316-127483：原本为吸星性质，首段按阴阳轮换推进，额外段不推进。
static func sun_moon_segment(a: Dictionary, base: Dictionary, opts: Dictionary = {}) -> int:
	var nature := unit_neili_nature(a)
	if int(a.get("xxnsbj", -1)) != 3 or nature == 3:
		return -1
	var phase := int(a.get("rysz", -1))
	if int(opts.get("act", 1)) == 1:
		if phase < 0 and nature in [0, 1]:
			phase = nature
		elif phase == 0 and nature == 1:
			phase = 3
		elif phase == 1 and nature == 0:
			phase = 2
		elif phase in [2, 3]:
			phase = 4
		if phase >= 0:
			a["rysz"] = phase
	if int(a.get("bd_rwx", 0)) == 2 and passive_jlsd(a, 10, 60, base, int(opts.get("bd_roll100", -1))):
		return 2
	if phase == 4:
		var chance := 20 + clampi(int(float(_raw_props(a).get("实战", 0)) / 20.0), 0, 35) + int(base.get("天书数量", 0))
		if passive_jlsd(a, 10, chance, base, int(opts.get("ry_roll100", -1))) or match_id(_unit_pid(a), 26, base):
			return 2
		if _pid_in_list(_unit_pid(a), [561, 73], base) and passive_jlsd(a, 10, 40, base, int(opts.get("ry_extra_roll100", -1))):
			return 2
		return nature if nature in [0, 1] else -1
	return phase % 2 if phase >= 0 else -1

## 123388、124137、125995：八门与死门的连击都置 fightnum=2。暴击每段独立判定。
static func gate_combo(a: Dictionary, base: Dictionary, opts: Dictionary = {}) -> bool:
	var gate := int(a.get("djwz", 0))
	if gate > 0 and int(a.get("skill_id", 0)) == 174 and passive_jlsd(a, 10, 60, base, int(opts.get("gate_roll100", -1))):
		return true
	return gate == 7 and _ws_roll(opts, "death_roll10", 10) < 4

## 133830、134052～134652。范围与伤害必须使用同一段的同一次抽取。
static func standard_ultimate(a: Dictionary, skill: Dictionary, base: Dictionary, opts: Dictionary = {}) -> int:
	var pid := _unit_pid(a)
	if not match_bz(pid, -1, base): return 0
	var std := int(base["标准"])
	var rp := _raw_props(a)
	if int(rp.get("六如觉醒", a.get("liuru_awaken", 0))) <= 0: return 0
	if std != 6 and int(rp.get("武功9", 0)) <= 0: return 0
	var sid := int(skill.get("id", a.get("skill_id", 0)))
	var kind := true_kf_kind(skill, sid, pid, base)
	var stats := [int(rp.get("拳掌功夫", a.get("palm", 0))), int(rp.get("指法技巧", a.get("finger", 0))),
		int(rp.get("御剑能力", a.get("sword", 0))), int(rp.get("耍刀技巧", a.get("blade", 0))),
		int(rp.get("特殊兵器", a.get("special_weapon", 0)))]
	if std in [1, 2, 3, 4, 5]:
		if stats[std - 1] < 140 or (kind != std and not (std == 3 and sid == 49)): return 0
	elif std == 6:
		if bool(opts.get("dzxy", a.get("dzxy", false))) and kind != 12: return 0
		# Get_KF_Num(12) 统计已学的内功，不要求练到极。
		var count := 0
		for i in range(1, 13):
			var wg := int(rp.get("武功%d" % i, 0))
			if wg <= 0: break
			if wg in [43, 109] or true_kf_kind({}, wg, pid, base) in [12, 13]: count += 1
		if count < 8: return 0
	elif std == 9:
		if int(a.get("poison_deg", rp.get("中毒程度", 0))) < 70: return 0
	elif std != 10:
		return 0
	var pz := ceili(float(rp.get("资质", a.get("qualification", 60))) / 4.0 + (int(stats.max()) - 140) / 10.0)
	var roll := int(opts.get("bz_passive_roll100", a.get("bz_roll_override", -1)))
	if std == 6: roll = int(opts.get("jueshi_roll100", roll))
	if std == 10: roll = int(opts.get("yousi_roll100", roll))
	return std if passive_jlsd(a, 0, 25 + pz, base, roll) else 0

static func xuanming_burst(a: Dictionary, base: Dictionary, opts: Dictionary = {}) -> bool:
	var pid := _unit_pid(a)
	var raging := int(a.get("rage", 0)) >= RAGE_MAX
	if match_bz(pid, -1, base) and not match_bz(pid, 7, base):
		return raging or _ws_roll(opts, "ws_roll10", 10) < 5
	return _pid_in_list(pid, [592,593], base) and (raging or int(_raw_props(a).get("六如觉醒", 0)) > 0 or _ws_roll(opts, "ws_roll10", 10) < 5)

## 131131–131201、138621–138634。一级半径 0，极境半径 5，醉梦再加一。
static func qinglian_burst(a: Dictionary, base: Dictionary, opts: Dictionary = {}) -> bool:
	if not match_id(_unit_pid(a), 680, base): return false
	var roll := int(opts.get("qinglian_roll100", -1))
	if passive_jlsd(a, 0, 30, base, roll): return true
	return bool(a.get("dzmd", false)) and (int(a.get("rage", 0)) >= RAGE_MAX or passive_jlsd(a, 40, 70, base, int(opts.get("qinglian_roll2_100", roll))))

## 132647–132686、133129–133171、135255–135304 的范围、气攻、无误伤共用段判定。
static func major_burst(a: Dictionary, sid: int, base: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var pid := _unit_pid(a)
	var raging := int(a.get("rage", 0)) >= RAGE_MAX
	var roll := int(opts.get("ws_roll100", a.get("major_burst_roll100_override", -1)))
	var raw := int(a.get("skill_raw_level", 0))
	var level := int(a.get("skill_level", 1))
	# 132938–133008、138304–138319。金蛇的范围、气攻和友伤保护共用同一次判定。
	if sid == 40 and int(a.get("skill_raw_level", 990 if int(opts.get("skill_level", level)) >= LEVEL_CAP else 0)) >= 990:
		var special := match_id(pid, 669, base)
		if special or match_id(pid, 54, base) or match_bz(pid, -1, base):
			var armed := int(_raw_props(a).get("武器", a.get("weapon", -1))) == 40
			var proc := armed and (passive_jlsd(a, 30, 80, base, roll) or raging)
			if not proc and special:
				proc = passive_jlsd(a, 30, 50, base, int(opts.get("ws_roll2", a.get("major_burst_roll2_100_override", -1))))
			if proc:
				var names := ["极意·金蛇万道", "极意·金蛇狂舞", "极意·金光蛇影", "极意·灵蛇电闪", "极意·金蛇化龙"]
				return {"radius":5 if special else 4, "ang":1500, "event":names.pick_random()}
	if sid == 25 and (match_id(pid,58,base) or match_zj(pid,base)) and passive_person_kf(a,25,1):
		var rp := _raw_props(a)
		var mult := maxi(1, int(a.get("hp_mult", rp.get("血量翻倍", 1))))
		var hp := int(float(a.get("hp", 0)) / mult)
		var max_hp := int(float(a.get("max_hp", 0)) / mult)
		var injury := int(a.get("hurt_deg", 0))
		var chance := 10.0 + maxf(0.0, float(injury - 20) / 2.0)
		if int(a.get("hp", 0)) * 2 < int(a.get("max_hp", 0)):
			chance += 10.0 + ceilf((max_hp * 0.5 - hp) / 10.0)
		var trial := int(opts.get("zddh", 0)) == 239
		if trial or (roll if roll > 0 else randi_range(1,100)) < chance or (raging and (hp < max_hp - 300 or injury > 30)):
			var partner := false
			for u in opts.get("units", []):
				if u is Dictionary and bool(u.get("alive", false)) and match_id(_unit_pid(u),59,base):
					partner = true
					break
			var triple := (match_id(pid,58,base) and (not partner or hp * 2 < max_hp)) or match_bz(pid,1,base) \
				or (match_zj(pid,base) and int(opts.get("take_pill",0)) >= 8 and int(base.get("NetBattle",0)) == 0 and true_qz(a,base) >= 250)
			var force_hits := 3 if trial else (2 + int(_roll_n(opts.get("anran_roll2",a.get("anran_roll2_override", -1)),2) == 1) if triple else 0)
			return {"ang":1200,"event":"黯然销魂·极意","hits":force_hits}
	elif sid == 147 and match_id(pid, 48, base):
		var rp := _raw_props(a)
		if int(a.get("ice_deg", rp.get("冰封程度", 0))) > 0 and int(a.get("burn_deg", rp.get("灼烧程度", 0))) > 0:
			if passive_jlsd(a, 30, 80, base, roll) or raging:
				return {"ang":1500,"event":"冰蚕毒掌·冰火两重天"}
	elif sid == 4:
		var rp := _raw_props(a)
		var weapon := int(rp.get("武器", a.get("weapon", -1)))
		var injury := int(a.get("hurt_deg", rp.get("受伤程度",0)))
		if weapon == 276 and match_id(pid,12,base) and int(opts.get("ywmj",a.get("ywmj",0))) == 1 and injury >= 50:
			return {"ang":injury*20,"event":"真·鹰蛇生死搏","protect":false}
		var member := match_id(pid,109,base)
		if passive_person_kf_max(a,4) and (weapon == 276 or member):
			var training := clampi(int(int(rp.get("实战",a.get("war_exp",0))) / 20.0),0,35)
			var chance := 30 + training + int(base.get("天书数量",0))
			var first := int(opts.get("yingshe_roll1_100",roll))
			var second := int(opts.get("yingshe_roll2_100",first))
			if (weapon == 276 or passive_jlsd(a,20,chance,base,first)) and (passive_jlsd(a,20,chance,base,second) or member):
				return {"ang":1100,"event":"鹰蛇生死搏","protect":false,"radius":5,"frame":true}
	elif sid == 39 and match_id(pid, 123, base):
		if (level >= LEVEL_CAP or raw >= 990) \
				and passive_jlsd(a, 10, 50, base, roll):
			return {"ang":1000,"event":"北斗七星·全真剑法·极意"}
	elif sid == 67:
		if (level >= LEVEL_CAP or raw >= 990) and (match_bz(pid, -1, base) or _pid_in_list(pid, [1,566,568], base) \
				or (raw >= 991 and (true_sd(a, base) >= 250 or given_wg(a, 67)))):
			var fightnum := int(opts.get("fightnum", 1))
			var is_hu := match_id(pid, 566, base)
			var is_fox := match_id(pid, 568, base)
			var chance := 40 + 10 * fightnum if is_hu else (70 if is_fox else 50)
			if passive_jlsd(a, 0, chance, base, roll) or raging:
				var radius := 5 if is_fox or (raw >= 991 and (is_hu or match_id(pid, 1, base) or match_bz(pid, 4, base))) else 4
				return {"ang":1500,"event":"胡家刀法·极意","radius":radius + int(is_hu and fightnum >= 3)}
	elif sid == 45:
		var known := (level >= LEVEL_CAP or raw >= 990) and (match_bz(pid, -1, base) or _pid_in_list(pid, [58,596,597], base))
		var move_text := bool(opts.get("has_effect_text3", false)) or not String(a.get("effect_text3", "")).is_empty()
		if (known or (raw >= 991 and match_zj(pid, base))) and (raging or not move_text):
			return {"ang":1800,"event":"重剑真传·浪如山涌剑如虹","radius":5}
	elif sid == 80 and (level >= LEVEL_CAP or raw >= 990) and not bool(a.get("dgfj", false)):
		var dog := match_zj(pid, base) and raging and (given_wg(a, 80) or _ws_true_ts(a, base) >= 250)
		if not dog: dog = passive_jlsd(a, 30, 70, base, roll)
		if not dog and (match_bz(pid, 5, base) or match_id(pid, 69, base)):
			dog = passive_jlsd(a,30,75,base,int(opts.get("ws_roll2", a.get("major_burst_roll2_100_override", -1))))
		if dog: return {"ang":2000,"event":"打狗棒法绝学·天下无狗","radius":5}
	elif sid == 145:
		var rp := _raw_props(a)
		var awaken := int(rp.get("六如觉醒", a.get("liuru_awake", 0)))
		var aq := match_id(pid, 624, base)
		var gift := given_wg(a, 145)
		if aq or (match_zj(pid, base) and awaken > 0):
			var training := clampi(int(int(rp.get("实战", a.get("war_exp", 0))) / 20.0), 0, 35)
			if passive_jlsd(a,0,25+training,base,int(opts.get("yunv_roll100",roll))) or (raging and (gift or true_yj(a,base) >= 250)):
				var bonus := 2 if aq else int(gift or match_bz(pid, 3, base))
				return {"ang":1500,"event":"越女剑法极意","radius":maxi(0, int(level / 2.0) + bonus - 1)}
	elif sid == 123 and (level >= LEVEL_CAP or raw >= 990) and match_id(pid,673,base):
		var rp := _raw_props(a)
		var count := 0
		for slot in range(1,13):
			if int(rp.get("武功%d" % slot,0)) in TalentRates.SHAOLIN_SKILLS: count += 1
		var training := clampi(int(int(rp.get("实战",a.get("war_exp",0))) / 20.0),0,35)
		if (count >= 11 or (count >= 10 and _personal_awakening(a) == 1)) and (passive_jlsd(a,0,25+training,base,roll) or raging):
			return {"ang":1500,"event":"一花一世界·一叶一菩提"}
	elif sid == 3 and match_id(pid, 2, base):
		var awake := _personal_awakening(a)
		var first_roll := int(opts.get("wudu_roll100", roll))
		var reached := digit_value(awake, 5) == 1 and passive_jlsd(a, 10, 40, base, first_roll)
		if not reached and awake == 11111:
			reached = passive_jlsd(a, 10, 30, base, int(opts.get("wudu_roll2_100", a.get("major_burst_roll2_100_override", first_roll)))) or raging
		if reached:
			return {"ang":1500 if awake == 11111 else 1000,"event":"灵枢素问·五毒神砂" if awake == 11111 else ""}
	return {}

static func expand_burst_area(a: Dictionary, sid: int, aim: Vector2i, cells: Dictionary, state: Dictionary, base: Dictionary, bounds: int, opts: Dictionary = {}) -> bool:
	var radius := -1
	if sid == 21:
		if not state.has("cold_burst"): state["cold_burst"] = xuanming_burst(a, base)
		if state.cold_burst: radius = 4
	elif sid == 26:
		if not state.has("dragon"):
			state["dragon"] = TalentRates.dragon_strike(a, base, opts, load("res://scripts/battle/battle_rules.gd"))
		if int(state.dragon.kind) == 1:
			radius = int(int(state.dragon.level) / 2.0)
		elif int(state.dragon.kind) == 2:
			# 138720–138735：普通降龙以施法者为中心，偶数间隔的四象限奇数坐标。
			var origin: Vector2i = a.get("cell", aim)
			var extent := int((int(state.dragon.level) + 1) / 2.0) * 2 - 1
			for x in range(-extent, extent + 1, 2):
				for y in range(-extent, extent + 1, 2):
					var pos := origin + Vector2i(x,y)
					if pos.x >= 0 and pos.x < bounds and pos.y >= 0 and pos.y < bounds:
						cells[pos] = true
			return true
	elif sid == 28:
		if not state.has("qinglian"): state["qinglian"] = qinglian_burst(a, base)
		if state.qinglian:
			radius = int(clampi(int(a.get("skill_level", 1)), 1, 10) / 2.0) + int(bool(a.get("dzmd", false)))
	elif sid in [3, 4, 25, 39, 40, 45, 67, 80, 123, 145, 147]:
		if not state.has("major_burst"): state["major_burst"] = major_burst(a, sid, base, opts)
		if not state.major_burst.is_empty(): radius = int(state.major_burst.get("radius", 4))
	if radius < 0: return false
	for x in range(maxi(0, aim.x - radius), mini(bounds, aim.x + radius + 1)):
		for y in range(maxi(0, aim.y - radius), mini(bounds, aim.y + radius + 1)):
			if sid == 4 and bool(state.major_burst.get("frame", false)):
				if x != aim.x and y != aim.y and absi(x - aim.x) != radius and absi(y - aim.y) != radius: continue
			cells[Vector2i(x,y)] = true
	return true

## 114376–114426。神照等复活已结算后，场上至多保留一个勾魂对象。
static func try_ghdm(a: Dictionary, d: Dictionary, units: Array, base: Dictionary, roll: int = -1) -> bool:
	if not match_id(_unit_pid(a), 155, base) or int(d.get("hp", 0)) > 0 or a.get("team") == d.get("team"): return false
	for u in units:
		if bool(u.get("alive", false)) and int(u.get("ghlq", 0)) > 0: return false
	var chance := 30 if int(_raw_props(a).get("武器", a.get("weapon", -1))) == 53 else 20
	if (roll if roll >= 1 else randi_range(1,100)) > chance: return false
	d.merge({"hp":1, "alive":true, "team":a.team, "ghlq":70}, true)
	return true

static func expire_ghdm(u: Dictionary) -> bool:
	if int(u.get("ghlq", 0)) <= 0: return false
	u["ghlq"] -= 1
	if u.ghlq > 0: return false
	u.erase("ghlq")
	u["hp"] = 0
	u["alive"] = false
	return true

static func can_follow_empty(a: Dictionary, base: Dictionary) -> bool:
	return _pid_in_list(_unit_pid(a), [2, 58, 34], base)

static func sword_ultimate_area(a: Dictionary, units: Array) -> Dictionary:
	var cells := {}
	for u in units:
		if bool(u.get("alive", false)) and u.get("team") != a.get("team"):
			cells[u.cell] = true
	return cells

static func medicine_ultimate(a: Dictionary, units: Array, roll: int = -1) -> void:
	a["dsyw"] = mini(10, int(a.get("dsyw", 0)) + 1)
	for u in units:
		if not bool(u.get("alive", false)) or u.get("team") == a.get("team") or int(u.get("zmsz", 0)) > 0: continue
		var amount := 28 + (roll if roll > 0 else randi_range(1, 5))
		var poison := int(u.get("poison_deg", 0)) + amount
		if poison >= 80:
			u["dxtx"] = mini(999, int(u.get("dxtx", 0)) + 30)
		else:
			poison += amount
		u["poison_deg"] = mini(100, poison)

static func finish_standard_ultimate(a: Dictionary, base: Dictionary) -> int:
	if a.has("dsyw"):
		a["poison_deg"] = maxi(0, int(a.get("poison_deg", 0)) - 10 * int(a.dsyw))
		a.erase("dsyw")
	if a.erase("ysfx") and match_bz(_unit_pid(a), 10, base): return 500
	return 0

const STANDARD_BURST := {1:[1200, "lxzq", "盖世神拳"], 2:[2000, "lxyz", "灵犀一指"], 3:[1500, "jsyx", "剑神一笑"],
	4:[2000, "askd", "傲世狂刀"], 5:[1000, "gctj", "奇门无双"], 6:[1500, "ajstg", "绝世天罡"],
	9:[1000, "wdbrz", "毒手药王"], 10:[1200, "ysfxj", "游丝飞絮"]}

## 649御兽内功加力：原版126007–126066、138986–139011、105383–105395。
## 在攻方已有加力标记尚未普遍接通前，仅由人物649消费本分支，避免改变其他人物。
static func inner_force_649(a: Dictionary, base: Dictionary, opts: Dictionary, initial_ang: int) -> Dictionary:
	if not match_id(_unit_pid(a), 649, base):
		return {"ang_add": 0, "damage_add": 0, "skill": 0, "event": ""}
	return select_inner_force(a, base, opts, initial_ang)


## 126007–126066、138986–139011：先主运加力，失败则逐槽选择成功且功率最高的内功。
static func select_inner_force(a: Dictionary, base: Dictionary, opts: Dictionary, initial_ang: int) -> Dictionary:
	var result := {"ang_add": 0, "damage_add": 0, "skill": 0, "event": ""}
	var rp := _raw_props(a)
	var main := int(rp.get("主运内功", a.get("curr_ng", 0)))
	var main_used := main > 0 and passive_person_kf(a, main) and _content_wugong_type(main) == 12 and main not in [91,92,133] and passive_jlsd(a,30,65,base,int(opts.get("inner_main_roll100", opts.get("inner649_main_roll100", -1))))
	var chosen := 0
	var selected_ang := initial_ang
	for slot in range(1, 13):
		var id := int(rp.get("武功%d" % slot, 0))
		if id <= 0 or id in [91,92,133] or _content_wugong_type(id) != 12 or (main_used and id != main):
			continue
		var sk: Dictionary = ContentDB.get_skill(str(id))
		var raw := int(rp.get("武功等级%d" % slot, 0))
		var power := resolved_skill_power(a, sk, skill_level_of(raw), base, {"raw_kungfulv":raw})
		if main_used:
			selected_ang = initial_ang + power
			chosen = id
			break
		var times := 3
		if bool(a.get("is_party", false)):
			var exp_roll := _roll_n(opts.get("inner_exp_roll1000", opts.get("inner649_exp_roll1000", -1)), 1000)
			times = 2 if exp_roll < int(rp.get("实战", 0)) else 1
		var chance := passive_proaddition(a, 10, {"base":base})
		var succeeded := false
		for i in range(times):
			if _roll_n(opts.get("inner_roll120", opts.get("inner649_roll120", -1)), 120) + 10 <= chance:
				succeeded = true
				break
		if succeeded and power > selected_ang:
			selected_ang = power
			chosen = id
	if chosen > 0:
		var chosen_skill: Dictionary = ContentDB.get_skill(str(chosen))
		result = {"ang_add": selected_ang - initial_ang, "damage_add": int(skill_jy_int(chosen_skill,"攻击力10",0) / 12.0),
			"skill": chosen, "event": String(chosen_skill.get("name", "内功")) + "加力"}
	return result


## 攻方特殊天赋加力与段内状态（129806 起），同一段的多个目标共用 opts.segment_effects。
# Lua 126007–126092、138987–139010。NGJL 按攻击段掷一次，各目标共用，连击另掷。
static func prepare_inner_force(a: Dictionary, sid: int, base: Dictionary, segment: Dictionary, opts: Dictionary = {}) -> Dictionary:
	if segment.has("inner_force"):
		return segment.inner_force
	var pid := _unit_pid(a)
	var prior := 500 if sid == 77 and (true_yj(a,base) + true_sd(a,base) >= 200 or _pid_in_list(pid,[616,644],base)) else 0
	if sid == 180 and int(a.get("ryzs",0)) == 2:
		prior += 600
	var force := select_inner_force(a, base, opts, prior)
	var chosen := int(segment.get("ngjl", opts.get("ngjl_override", force.skill)))
	# 特例只改 NGJL，已经加到气攻的值保留。
	if _pid_in_list(pid,[36,19],base) and passive_person_kf(a,105) and passive_jlsd(a,30,80,base,int(opts.get("kuihua_inner_roll100",-1))):
		chosen = 105
	segment["inner_force"] = force
	segment["ngjl"] = chosen
	if chosen == 105:
		segment["ngjl_kuihua_override"] = true
	return force

static func attacker_special_bonus(a: Dictionary, skill: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ang_add": 0, "events": []}
	var cast_visual: Array = opts.get("cast_visual_events", [])
	if a.is_empty():
		return out
	var rp: Dictionary = _raw_props(a)
	var pid: int = _unit_pid(a)
	var events: Array = []
	var add: int = 0
	var sk_id: int = int(skill.get("id", a.get("skill_id", 0)))
	var sk_lv: int = int(a.get("skill_level", 1))
	var raging: bool = int(a.get("rage", 0)) >= RAGE_MAX
	var baihua: Dictionary = opts.get("baihua", {})
	if sk_id == 57 and match_id(pid,579,base) and int(a.get("dbzt",0)) > 0:
		add += 1200 # 128285–128299
		events.append("悲天悯人")
		if raging: # 128300–128305 明王震怒
			a["bpqf"] = 1
	# Lua 124742, 126935–126965 and 128370–128405. A single roll per segment,
	# with 607's independent check only on failure of the active inner skill.
	a.erase("aqkb")
	var jade := passive_curr_ng(a,132,base)
	var jade_gift := match_id(pid,607,base)
	if jade or jade_gift:
		var books := int(base.get("天书数量",0))
		var practice := int(rp.get("实战",0))
		if int(opts.get("act",opts.get("actz",1))) > 1:
			if (jade and passive_jlsd(a,0,30+books*2,base,int(opts.get("jade_chain_roll100",-1)))) or (jade_gift and _roll10(opts.get("jade_chain_roll10",-1)) < 4):
				a["aqkb"] = 1
				events.append("飞云化龙·夭矫空碧")
		var calm := jade and match_zj(pid,base) and passive_jlsd(a,0,10+int(practice/20),base,int(opts.get("jade_zj_roll100",-1)))
		if calm or (jade and passive_jlsd(a,0,10+books+int(practice/50),base,int(opts.get("jade_calm_roll100",-1)))) or (jade_gift and _roll10(opts.get("jade_calm_roll10",-1)) < 4):
			a["sjsk"] = 1
			events.append("心如止水")
	if match_id(pid, 122, base) and sk_id == 81 and not a.has("hdwl"):
		a["hdwl"] = 0
		events.append("画地为牢")
	var status_rules: GDScript = load("res://scripts/battle/battle_rules.gd")
	var segment: Dictionary = opts.get("segment_effects", {})
	var palm_force := 0
	if match_id(pid, 564, base) and bool(a.get("huisubuff", false)):
		a["qqsh1"] = 1
		events.append("时光回溯·向死而生")
	if sk_id == 26:
		if not segment.has("dragon"):
			segment["dragon"] = TalentRates.dragon_strike(a, base, opts, status_rules)
		palm_force = int(segment.dragon.force)
		var dragon_kind := int(segment.dragon.kind)
		if dragon_kind == 1:
			add += 2300
			a["ws"] = 1
			events.append("降龙极意")
		elif dragon_kind == 2:
			add += 1500
			events.append("降龙十八掌")
	if palm_force > 0:
		a["yybj"] = palm_force
		add += palm_force * 150
		events.append("有余不尽·%d道后劲" % palm_force)
	elif sk_id == 26 and match_id(pid, 55, base):
		a.erase("yybj")
	TalentStatus.defense_rest_attack(a, sk_id, skill, base, opts, events, status_rules)
	if TalentStatus.foguang(a, base, opts, status_rules):
		add += 1000
		events.append("佛光普照")
	var six: Dictionary = opts.get("six_fold_result", {})
	if six.is_empty():
		six = TalentRates.six_attack(a, sk_id, base, opts.get("units", []), opts, status_rules)
		a["six_pending"] = int(a.get("six_pending", 0)) + int(six.get("extra", 0))
	add += int(six.get("ang", 0))
	events.append_array(six.get("events", []))
	if sk_id == 10 and not baihua.is_empty():
		add += int(baihua.ang)
		if bool(baihua.get("burst", not baihua.chain)):
			a["ws"] = 1
			events.append("百花错拳·庖丁解牛")
		elif int(baihua.get("rows", 0)) > 0:
			events.append("隔山打牛·%d" % int(baihua.rows))
	# Round 75：每次出招先清上一击遗留的全局状态标记（原版 War_Fight_Sub 124770-124773 重置）
	for k75_clr in ["lhq_bnz", "jgz_dmz", "wd_clsz", "xm_rlz", "qzsd", "gnxx", "qqsh_extra_pending"]:
		a.erase(k75_clr)
	# 标准主角6 天罡真气（129806-129834）
	if match_bz(pid, 6, base) and skill_jy_int(skill, "武功类型", 0) == 12 and sk_lv >= LEVEL_CAP:
		a["ws"] = 1 # 129830-129834：不要求天罡真气加力成功。
		if passive_jlsd(a, 25, 75, base, int(opts.get("tiangang_roll100", -1))):
			var pwr: int = skill_jy_int(skill, "攻击力10", 0)
			if pwr <= 0:
				pwr = int(skill.get("power", 0))
			add += pwr
			var sk_nm: String = String(skill.get("name", a.get("skill", "")))
			events.append("天罡真气·%s" % sk_nm)
	# ID9 真传加力（129873-129899）
	if match_id(pid, 9, base) and passive_person_kf(a, 97):
		var eff2: String = String(a.get("effect_text2", ""))
		if eff2.is_empty():
			var r9: int = int(opts.get("id9_roll2", randi_range(1, 2)))
			if r9 == 1:
				a["effect_text2"] = "乾坤大挪移真传·加力"
				events.append("乾坤大挪移真传·加力")
			else:
				a["effect_text2"] = "九阳神功真传·加力"
				events.append("九阳神功真传·加力")
			add += 1500
	var force := prepare_inner_force(a, sk_id, base, segment, opts)
	if int(force.skill) > 0:
		add += int(force.ang_add)
		events.append(force.event)
	if int(segment.ngjl) == 96:
		events.append("罗汉伏魔")
		if match_id(pid, 38, base):
			out["luohan_inner_skill"] = 96
	if not segment.has("zxzq"):
		var zopts := opts.duplicate()
		zopts["segment_effects"] = segment
		segment["zxzq"] = zixia_segment(a, base, zopts)
	out["ngjl"] = int(segment.ngjl)
	if int(segment.ngjl) > 0 and (sk_id == 65 or match_id(pid,649,base)):
		var inner_skill: Dictionary = ContentDB.get_skill(str(segment.ngjl))
		var inner_power := skill_jy_int(inner_skill, "攻击力10", 0)
		out["inner_force_damage"] = (int(inner_power / 16.0) if sk_id == 65 else 0) + (int(inner_power / 12.0) if match_id(pid,649,base) else 0)
	if not segment.has("beidou_star"):
		segment["beidou_star"] = TalentAttack.beidou_begin(status_rules, a, sk_id, base, opts)
	var beidou: Dictionary = TalentAttack.beidou_effects(status_rules, a, sk_id, int(segment.beidou_star), int(opts.get("effective_level", sk_lv)) >= LEVEL_CAP, base, opts)
	add += int(beidou.ang_add)
	events.append_array(beidou.events)
	if not segment.has("personal_attack"):
		segment["personal_attack"] = TalentAttack.segment(status_rules, a, base, opts)
	var personal_attack: Dictionary = segment.personal_attack
	out.merge(personal_attack, true)
	add += int(personal_attack.get("kuihua_seal_ang", 0))
	events.append_array(personal_attack.events)
	if not segment.has("fire_blade"):
		segment["fire_blade"] = TalentAttack.fire_blade(status_rules, a, sk_id, base, opts)
	add += int(segment.fire_blade.ang_add)
	events.append_array(segment.fire_blade.events)
	if not segment.has("aqrl_extra"):
		segment["aqrl_extra"] = TalentAttack.aqing_extra(status_rules, a, base, opts)
		if segment.aqrl_extra:
			a["six_pending"] = int(a.get("six_pending", 0)) + 1
	if segment.aqrl_extra:
		events.append("进趋如风")
	# 135675–135699：丘处机全真剑法到极后独立触发天权星。
	if not segment.has("tianquan"):
		segment["tianquan"] = sk_id == 39 and int(opts.get("effective_level", sk_lv)) >= LEVEL_CAP and match_id(pid, 68, base) and passive_jlsd(a, 10, 50, base, int(opts.get("tianquan_roll100", -1)))
	if segment.tianquan:
		a["bpqf"] = 1
		out["tianquan"] = true
		add += 1000
		events.append("北斗七星·天权星·破")
	# 132404–132418：张三丰有招式文字时才独立判定化朽为奇。
	if match_id(pid, 5, base) and not String(opts.get("submove_name", "")).is_empty() and passive_jlsd(a, 30, 70, base, int(opts.get("huaqi_roll100", -1))):
		add += 1000
		events.append("化朽为奇")
	# 128325–128336 乾坤一气同一击只抽一次。
	var layers := int(a.get("qkjq", 0))
	if layers > 0 and not bool(opts.get("ldjx", a.get("ldjx", false))):
		if not segment.has("qk_one"):
			var roll_qk := int(opts.get("qkjq_roll100", -1))
			segment["qk_one"] = (roll_qk if roll_qk > 0 else randi_range(1, 100)) <= 50 + 7 * layers
		if segment.qk_one:
			a["qqsh1"] = 1
			events.append("逆转乾坤·乾坤一气")
	if sk_id == 102 and sk_lv >= LEVEL_CAP:
		if not segment.has("taixuan"):
			segment["taixuan"] = taixuan_segment(a, base, opts)
		var tx: Dictionary = segment.taixuan
		add += int(tx.ang_add)
		events.append_array(tx.events)
		if tx.single:
			a["bpqf"] = 1
			a["qzmz"] = 1
			a["sbys"] = 1
	if sk_id == 173:
		if not segment.has("sun_moon"):
			segment["sun_moon"] = sun_moon_segment(a, base, opts)
		var mode := int(segment.sun_moon)
		if mode >= 0:
			a["rylz"] = mode
			events.append(["日月神掌·月之掌", "日月神掌·日之掌", "日月神掌·日月轮转"][mode])
			if mode != 1:
				a["bfwg"] = 1
			if mode != 0:
				a["zswg"] = 1
			if mode == 2:
				add += 1000
				a["ws"] = 1
	if bool(opts.get("wgzh",false)):
		add += 500 # 128159–128165。与正反两仪的额外气攻叠加。
		var linked: Dictionary = opts.get("combo_partner", {})
		if match_id(pid,607,base) and match_id(_unit_pid(linked),129,base):
			a["hwpz"] = 1
			events.append("浪迹天涯")
	elif sk_id == 130 and match_id(pid, 59, base) and int(a.get("lnbx", 0)) > 0 and not a.has("wgzh"):
		add += 500
		out["jade_combo"] = true
		events.append("玉女素心")
	if sk_id == 174 and int(a.get("djwz", 0)) > 0:
		events.append("八门遁甲")
	if int(a.get("djwz", 0)) == 7:
		if not segment.has("death_crit"):
			segment["death_crit"] = _ws_roll(opts, "dunjia_death_roll10", 10)
		out["dunjia_death_roll10"] = segment.death_crit
	# 六脉齐射（130144-130212）
	if sk_id == 49 and passive_person_kf_max(a, 49):
		var trig_lm: bool = false
		var know17: bool = passive_person_kf_max(a, 17)
		var szadd_lm: int = clampi(int(float(int(rp.get("实战", a.get("war_exp", 0)))) / 20.0), 0, 35)
		var tianshu_lm: int = int(base.get("天书数量", 0))
		var pid53: bool = match_id(pid, 53, base) or match_bz(pid, 2, base)
		if know17:
			if passive_jlsd(a, 20, 30 + szadd_lm + tianshu_lm, base,
					int(opts.get("liu_mai_roll100", -1))) or pid53:
				trig_lm = true
			elif raging and (given_wg(a, 49) or true_zf(a, base) >= 250):
				trig_lm = true
		else:
			var lm_rnd: int = int(opts.get("liu_mai_rand10", randi_range(1, 10)))
			if lm_rnd < 4 and pid53:
				trig_lm = true
		if trig_lm:
			events.append("六脉神剑·化境·六脉齐射")
			if not String(a.get("effect_text3", "")).is_empty() and not pid53:
				add -= 700
			add += 2000
	# 一阳指·点破（130016-130079）
	if sk_id == 17 and sk_lv >= LEVEL_CAP:
		var awk_a: int = int(rp.get("六如觉醒", a.get("liuru_awaken", 0)))
		var yz_base: bool = (match_zj(pid, base) and awk_a > 0) or match_id(pid, 65, base)
		var zf_v: int = true_zf(a, base)
		var yz_ok: bool = false
		if yz_base and raging and (given_wg(a, 17) or zf_v >= 250):
			yz_ok = true
		if not yz_ok:
			var yz_r1: int = int(opts.get("yizhi_roll1_100", -1))
			if match_bz(pid, 2, base) or match_id(pid, 65, base):
				yz_ok = passive_jlsd(a, 30, 75, base, yz_r1)
			if not yz_ok and zf_v >= 250:
				yz_ok = passive_jlsd(a, 30, 70, base,
					int(opts.get("yizhi_roll2_100", yz_r1)))
		if yz_ok:
			events.append("一阳指·点破")
			a["ydpq"] = 1
			if not match_id(pid, 65, base):
				a["ws"] = 1
	# 参合指·看破（130081-130142）
	if sk_id == 128 and sk_lv >= LEVEL_CAP:
		var awk_c: int = int(rp.get("六如觉醒", a.get("liuru_awaken", 0)))
		var ch_base: bool = (match_zj(pid, base) and awk_c > 0) or match_id(pid, 113, base)
		var zf_vc: int = true_zf(a, base)
		var ch_ok: bool = false
		if ch_base and raging and (given_wg(a, 113) or zf_vc >= 250):
			ch_ok = true
		if not ch_ok:
			var ch_r1: int = int(opts.get("canhe_roll1_100", -1))
			if match_bz(pid, 2, base) or match_id(pid, 113, base):
				ch_ok = passive_jlsd(a, 30, 75, base, ch_r1)
			if not ch_ok and zf_vc >= 250:
				ch_ok = passive_jlsd(a, 30, 70, base,
					int(opts.get("canhe_roll2_100", ch_r1)))
		if ch_ok:
			events.append("参合指·看破")
			a["chkp"] = 1
			a["ws"] = 1
			add += 1200
	# 北斗七星 / 铁掌水上漂 / 葵花魅影（129474-129553）：仅置行动结束标记与事件
	var szadd_fl: int = clampi(int(float(int(rp.get("实战", a.get("war_exp", 0)))) / 20.0), 0, 35)
	if match_id(pid, 124, base) and sk_id == 39 and passive_jlsd(a, 10, 50, base,
			int(opts.get("beidou_roll100", -1))):
		events.append("北斗七星·天璇星·中")
		a["qdmz"] = 1
	if match_id(pid, 125, base) and sk_id == 39 and passive_jlsd(a, 10, 50, base,
			int(opts.get("beidou_roll100", -1))):
		events.append("北斗七星·天玑星·回")
		a["bdrf"] = 1
	if match_id(pid, 67, base) and sk_id == 13 and passive_jlsd(a, 10, 50, base,
			int(opts.get("tiezhang_roll100", -1))):
		events.append("铁掌水上漂")
		a["bdrf"] = 1
	if sk_id == 48 or sk_id == 105 or sk_id == 166:
		var kh_r: int = int(opts.get("kuihua_roll100", -1))
		var kh_ok: bool = passive_jlsd(a, 20, 45, base, kh_r)
		if not kh_ok and passive_curr_ng(a, 105, base):
			kh_ok = passive_jlsd(a, 20, 45 + szadd_fl, base,
				int(opts.get("kuihua_roll2_100", kh_r)))
		if kh_ok:
			events.append("葵花魅影")
			a["bxfj"] = 1
	# 168 小宝神枪（ID588 + 背包312）：气攻 +3000；1/20 一枪爆头，其余小宝神枪（src: 129345-129365）
	if sk_id == 168 and match_id(pid, 588, base) and _base_has_item(base, 312) 			and int(rp.get("武器", a.get("weapon", -1))) == 311:
		a["xbhq"] = 70
		add += 3000
		var xy_roll: int = int(opts.get("xbhq_roll20", randi_range(1, 20)))
		if xy_roll < 2:
			a["xyhq"] = 2
			events.append("一枪爆头")
		else:
			a["xyhq"] = 1
			events.append("小宝神枪")
		a["qzmz"] = 1
		out["use_item312"] = 1
		out["firearm_mode"] = int(a["xyhq"])
	# Round 63：灵鹫宫绝学·生死符（武功 8/14 + 习得101 + JLSD(30,80) 或 临运98）→ 气攻+1700、攻击挂 TZ_XZ
	# （src: 132016-132044 / 115079-115089）
	if match_id(pid,49,base) and sk_id in [8,14] and passive_person_kf(a, 101):
		var tz_jlsd: int = int(opts.get("shengsi_roll100", -1))
		if passive_jlsd(a, 30, 80, base, tz_jlsd) or int(segment.ngjl) == 98:
			events.append("灵鹫宫绝学·生死符")
			add += 1700
			a["tz_xz"] = 1
	# Round 64：ID142 狂风快剑：使用剑法（TrueKfKind=3）置 KFKJ，行动结束回气 +100
	# （src: 131748-131759 / 159963-159974）
	if match_id(pid, 142, base):
		if true_kf_kind(skill, sk_id, pid, base) == 3:
			a["kfkj"] = 1
			events.append("狂风快剑")
	# Round 68：106 金到 · 金刀无敌：JDWD==1 + 刀法（TrueKfKind==4）+ JLSD(30,90) → 气攻 +1000（src: 131312-131328）
	if match_id(pid, 106, base) and int(a.get("jdwd", 0)) == 1 \
			and true_kf_kind(skill, sk_id, pid, base) == 4:
		if passive_jlsd(a, 30, 90, base, int(opts.get("jindao_roll100", -1))):
			events.append("金刀无敌")
			add += 1000
	# 128961–129019。主运紫霞接管葵花加力后，刺目不能重复用原先的加力。
	if opts.has("segment_effects") and not segment.has("zxzq"):
		segment["zxzq"] = zixia_segment(a, base, opts)
	# Round 69：葵花神针 166 / 辟邪剑法 48（11 级）· 刺目攻击（src: 133736-133809）
	#   条件：攻方无 KHCM==2/Buff_Lime；(队内且 葵花==1 跳过)；NGJL==105 且 JLSD(20,80)，或
	#   习得105 + match_BZ + JLSD(0,10+资质/10)；ID19 非队内再 random(10)==1 跳过。
	if (sk_id == 48 or sk_id == 166):
		var raw_lv_kh: int = int(a.get("skill_raw_level", 0))
		var lv_ok_kh: bool = raw_lv_kh >= 990 or (raw_lv_kh == 0 and sk_lv >= LEVEL_CAP)
		if lv_ok_kh and int(a.get("khcm", 0)) != 2 \
				and int(a.get("buff_lime", 0)) <= 0:
			var in_team_kh: bool = bool(a.get("is_party", String(a.get("team", "")) == "ally"))
			var flower_kh: int = int(rp.get("葵花", a.get("kuihua", 0)))
			var skip_kh: bool = in_team_kh and flower_kh == 1
			if not skip_kh:
				var khbx_ok: bool = false
				var ngjl_kh: int = int(segment.get("ngjl", opts.get("ngjl_override", a.get("war_ngjl", 0))))
				var roll_kh: int = int(opts.get("ci_mu_roll100", -1))
				if ngjl_kh == 105 and passive_jlsd(a, 20, 80, base, roll_kh):
					khbx_ok = true
				else:
					var qual_kh: int = int(rp.get("资质", a.get("qualification", 60)))
					var chance_kh: int = 10 + int(float(qual_kh) / 10.0)
					if passive_person_kf(a, 105) and match_bz(pid, -1, base) \
							and passive_jlsd(a, 0, chance_kh, base,
								int(opts.get("ci_mu_bz_roll100", roll_kh))):
						khbx_ok = true
				if khbx_ok:
					var id19_skip: bool = match_id(pid, 19, base) and not in_team_kh \
						and int(opts.get("ci_mu_rnd10", randi_range(1, 10))) == 1
					if not id19_skip:
						a["khbx"] = 2
						events.append("葵花神针·刺目攻击" if sk_id == 166 else "刺目攻击")
	# 128166–128239。两仪合击与正反两仪合击分别取判定状态。
	var liangyi: Dictionary = TalentAttack.liangyi_segment(status_rules, a, sk_id, base, opts)
	add += int(liangyi.ang_add)
	out["lyhj"] = bool(liangyi.lyhj)
	events.append_array(liangyi.events)
	# Round 69：556 法术 · 参悟30 百眼 / 参悟31 烈烈（安身法领域 field12；src: 128707-128739）
	if match_id(pid, 556, base) and int(a.get("asfw", 0)) > 0:
		var cw30: int = int(rp.get("参悟30", 0))
		if cw30 > 0:
			a["asgj"] = cw30
			events.append("百眼·%d" % cw30)
		if int(rp.get("参悟31", 0)) == 1 and int(a.get("asfw", 0)) == 2:
			a["wxiz"] = 3
			events.append("烈烈")
	# Round 69：ID588 使用武功 135 → WTKM=3、XYHQ=1（src: 129308-129319）
	if match_id(pid,679,base) and int(a.get("lxjq",1)) > 4:
		a["qdmz"] = 1 # 131017–131027
	if sk_id == 135 and match_id(pid, 588, base):
		a["wtkm"] = 3
		a["xyhq"] = 1
		out["wtkm"] = 3
	# Round 71：攻方气攻常驻/条件天赋（src: 126140-126161 / 127853-127913 / 131242-131292）
	var szadd71: int = clampi(int(float(int(rp.get("实战", a.get("war_exp", 0)))) / 20.0), 0, 35)
	if match_id(pid, 62, base):
		add += 2000
		if int(a.get("actup", 0)) > 0 and match_id_awakened(pid, 62, 1, base, _personal_awakening(a)) \
				and passive_curr_ng(a, 103, base) and passive_jlsd(a, 10, 35, base, int(opts.get("dragon_roll100", -1))):
			a["bpqf"] = 1
			events.append("蓄力攻击·十龙十象")
	if match_id(pid, 160, base):
		add += 1500
	if match_id(pid, 84, base):
		add += 1000
	if match_id(pid, 52, base) and sk_id == 70:
		add += 1500
	if match_id(pid, 83, base) and sk_id == 3:
		if not segment.has("hts"):
			var hts_roll := int(opts.get("hts_rand4", -1))
			segment["hts"] = 1 + (hts_roll if hts_roll >= 1 and hts_roll <= 4 else randi_range(1, 4))
		a["hts"] = int(segment.hts)
		a["ws"] = 1
	if match_id(pid, 138, base) and sk_id == 119:
		if passive_jlsd(a, 20, 60, base, int(opts.get("yizhi_roll100", -1))):
			add += 1000
			events.append("一指镇江南")
	if match_id(pid, 91, base) and sk_id == 129 and passive_person_kf(a, 40):
		if passive_jlsd(a, 10, 70, base, int(opts.get("jinshe_roll100", -1))):
			add += 1000
			events.append("金蛇雷震")
	# 一阳指·登峰造极：ID65 + 武功17；JLSD(0,15+SZadd) → YPYY=2/+1500，否则 YPYY=1
	if match_id(pid, 65, base) and sk_id == 17:
		if passive_jlsd(a, 0, 15 + szadd71, base, int(opts.get("yiyang_roll100", -1))):
			a["ypyy"] = 2
			add += 1500
			events.append("一阳指·登峰造极")
		else:
			a["ypyy"] = 1
	# 越女真气：ID624 非队内 → +2000（src: 127942-127951）
	if match_id(pid, 624, base):
		add += aqing_base_qi(a)
		events.append("越女真气")
	# 气贯五岳：标准主角 + 五岳剑法 30..34 五门到极 + 武功30..34 + (JLSD(0,25+2*SZadd) 或暴怒) → +1000
	if match_zj(pid, base) and sk_id >= 30 and sk_id <= 34:
		var wy_cnt71: int = 0
		for wi71 in range(1, 13):
			var wkw71: int = int(rp.get("武功%d" % wi71, 0))
			if wkw71 >= 30 and wkw71 <= 34 \
					and int(rp.get("武功等级%d" % wi71, 0)) >= 990:
				wy_cnt71 += 1
		if wy_cnt71 >= 5:
			if int(a.get("rage", 0)) >= RAGE_MAX \
					or passive_jlsd(a, 0, 25 + szadd71 * 2, base,
						int(opts.get("qiguan_roll100", -1))):
				add += 1000
				events.append("气贯五岳")
	# Round 72：条件/人物专属气攻
	# ID159：暴怒 +1000；个人觉醒==0 另记 YQYS=1「意气用事」（src: 131677-131696）
	if match_id(pid, 159, base) and int(a.get("rage", 0)) >= RAGE_MAX:
		add += 1000
		if _personal_awakening(a) == 0:
			a["yqys"] = 1
			events.append("意气用事")
	# ID152：武功169 70%「夺命追魂」；武功159 70%「连环迷踪」（src: 131697-131734）
	if match_id(pid, 152, base):
		if sk_id == 169:
			if int(opts.get("duoming_roll10", randi_range(1, 10))) < 7:
				a["xzz"] = 1
				add += 1000
				events.append("夺命追魂")
		elif sk_id == 159:
			if int(opts.get("lianhuan_roll10", randi_range(1, 10))) < 7:
				a["lhmz"] = 2
				add += 1000
				events.append("连环迷踪")
	# ID18 + 武功19：JLSD(10,20+SZadd+天书) 或暴怒 → +1000、XMSZ=1、WXJZ=2、WS=1「幻阴破六魔」（src: 135000-135023）
	if match_id(pid, 18, base) and sk_id == 19:
		var tianshu72: int = int(base.get("天书数量", 0))
		if int(a.get("rage", 0)) >= RAGE_MAX \
				or passive_jlsd(a, 10, 20 + szadd71 + tianshu72, base,
					int(opts.get("huanyin_roll100", -1))):
			add += 1000
			a["xmsz"] = 1
			a["wxiz"] = 2
			a["ws"] = 1
			events.append("幻阴破六魔")
	# ID597 + JLSD(20,60) + 六如觉醒==1 → +1000「大鹏展翅」（src: 128682-128699）
	if match_id(pid, 597, base) and int(rp.get("六如觉醒", a.get("liuru_awake", 0))) == 1:
		if passive_jlsd(a, 20, 60, base, int(opts.get("dapeng_roll100", -1))):
			add += 1000
			events.append("大鹏展翅")
	# 青莲剑歌极意：ID680 + 武功28；酒效置 BFWG/ZSWG，DZMD 置 BJ=1；
	# JLSD(0,30) 或 (DZMD 且 (JLSD(40,70) 或暴怒)) → +1800（src: 131131-131187）
	if match_id(pid, 680, base) and sk_id == 28:
		if int(a.get("hj_xb", 0)) > 0:
			a["bfwg"] = 1
			a["zswg"] = 1
		elif int(a.get("hj_hm", 0)) > 0:
			a["zswg"] = 1
		elif int(a.get("hj_yl", 0)) > 0:
			a["bfwg"] = 1
		var dzmd72: bool = bool(a.get("dzmd", false))
		if dzmd72:
			a["bj"] = 1
		if not segment.has("qinglian"): segment["qinglian"] = qinglian_burst(a, base, opts)
		if segment.qinglian:
			add += 1800
			a["ws"] = 1
			events.append("青莲剑歌极意")
	# Round 73：更多攻方条件气攻（src: 128414-128428 / 130105-130142 / 132046-132062 / 133346-133654 / 135255-135295）
	# 心秀天铃·星月争辉：ID590 + 奇门(TrueKfKind=5) + JLSD(0,30+天书+实战/25) → +1200
	if match_id(pid, 590, base) and true_kf_kind(skill, sk_id, pid, base) == 5:
		var ts73: int = int(base.get("天书数量", 0))
		var sz25_73: int = int(float(int(rp.get("实战", a.get("war_exp", 0)))) / 25.0)
		if passive_jlsd(a, 0, 30 + ts73 + sz25_73, base,
				int(opts.get("xingyue_roll100", -1))):
			add += 1200
			events.append("心秀天铃·星月争辉")
	# 虎爪绝户：ID676 random(10)<7 → +800、HZJHS=1（src: 133624-133636）
	if match_id(pid, 676, base):
		if int(opts.get("huzhao_roll10", randi_range(1, 10))) < 7:
			a["hzjhs"] = 1
			add += 800
			events.append("虎爪绝户")
	# 武当绵掌·连绵不断：武功7 + ID171 + JLSD(10,60) → +1000（src: 133638-133654）
	if sk_id == 7 and match_id(pid, 171, base):
		if passive_jlsd(a, 10, 60, base, int(opts.get("wudang_roll100", -1))):
			add += 1000
			events.append("武当绵掌·连绵不断")
	# 133829–133869：重剑无锋的暴破判定与重剑真传的范围、加力分开。
	if sk_id == 45 and (_pid_in_list(pid, [58,596,597], base) or (match_bz(pid, -1, base) and passive_person_kf(a, 45, 1) \
			and int(rp.get("武器", a.get("weapon", -1))) == 36)):
		var coeffs := [int(rp.get("拳掌功夫", a.get("palm", 0))), int(rp.get("指法技巧", a.get("finger", 0))),
			int(rp.get("御剑能力", a.get("sword", 0))), int(rp.get("耍刀技巧", a.get("blade", 0))), int(rp.get("特殊兵器", a.get("special_weapon", 0)))]
		var max_coeff := int(coeffs.max())
		var pz := ceili(int(rp.get("资质", a.get("talent", 60))) / 4.0 + (max_coeff - 140) / 10.0)
		if passive_jlsd(a,10,35+pz,base,int(opts.get("heavy_blade_roll100",-1))):
			a["hwpz"] = 1
			a["bpqf"] = 1
			add += 1600
			events.append("重剑无锋·破尽天下")
	# 罗汉伏魔：武功62 + 武器217/218 → +500、WS=1（src: 128414-128428）
	if sk_id == 62 and int(rp.get("武器", a.get("weapon", -1))) in [217, 218]:
		a["ws"] = 1
		add += 500
	# 无影神拳：主运94的畅想37在非斗转攻击时，以 JLSD(10,20+SZadd+天书) 或暴怒触发（130777–130805）。
	if not bool(opts.get("dzxy", false)) and passive_curr_ng(a, 94, base) and match_zj(pid, base) and match_id(pid, 37, base):
		var ts73b: int = int(base.get("天书数量", 0))
		if int(a.get("rage", 0)) >= RAGE_MAX \
				or passive_jlsd(a, 10, 20 + szadd71 + ts73b, base,
					int(opts.get("wuying_roll100", -1))):
			a["sjsk"] = 1
			add += 1000
			events.append("无影神拳")
	if sk_id == 94 and match_id(pid, 37, base) and sk_lv >= LEVEL_CAP \
			and passive_jlsd(a, 20, 80, base, int(opts.get("shenzhao_attack_roll100", -1))):
		add += 1200
		events.append("神照经")
	if sk_id in [3,4,25,39,40,45,67,80,123,145,147]:
		if not segment.has("major_burst"): segment["major_burst"] = major_burst(a, sk_id, base, opts)
		var area_proc: Dictionary = segment.major_burst
		if not area_proc.is_empty():
			if bool(area_proc.get("protect", true)): a["ws"] = 1
			if sk_id == 4:
				a["ysssb"] = 1
				a["qzsd"] = 1
			add += int(area_proc.ang)
			if sk_id in [40, 67] and not String(a.get("effect_text3", "")).is_empty(): add -= 700
			if sk_id == 80 and (not String(opts.get("submove_name", "")).is_empty() or not String(a.get("effect_text3", "")).is_empty()): add -= 1000
			if not String(area_proc.event).is_empty(): events.append(area_proc.event)
	# 127558、127651、127745、127811、128098、128113。按出招段设置冰封与灼烧。
	if (sk_id == 37 and match_id(pid, 7, base)) or (sk_id == 60 and match_id(pid, 107, base)):
		a["zswg"] = 1 # 127612–127631，无需先触发合击。
	if (sk_id == 37 and match_id(pid, 166, base)) or (sk_id == 60 and match_id(pid, 108, base)):
		a["bfwg"] = 1 # 127633–127661。
	# 127705–127744。5 和 13 的特殊合击只有寒冰烈火掌，普通同招合击不设置 WGZH。
	if sk_id in [5, 13] and bool(opts.get("wgzh", false)):
		a["bfwg"] = 1
		a["zswg"] = 1
	if match_id_awakened(pid, 38, 1, base, _personal_awakening(a)):
		if passive_true_nl(a, 1, base):
			a["zswg"] = 1
		elif passive_true_nl(a, 0, base):
			a["bfwg"] = 1
	if (sk_id == 67 and match_id(pid, 566, base)) or (sk_id == 3 and match_id(pid, 2, base) and int(_personal_awakening(a) / 1000.0) % 10 == 1):
		a["bfwg"] = 1
	if match_id(pid, 607, base) and bool(a.get("is_party", a.get("team") == "ally")) and int(a.get("ice_deg", 0)) > 0:
		a["bfwg"] = 1
		if int(a.ice_deg) > 50: a["wxiz"] = 2
	# 127522–127544、127768–127789：冰封系数与人物附冰共用 BFWG，九阴条件将其提升至确定冰封。
	if skill_jy_int(skill, "冰封系数", 0) == 1 or (sk_id in [49,128] and person_kfj(a, 163) and passive_true_nl(a, 0, base)):
		a["bfwg"] = 1
	if int(a.get("bfwg", 0)) > 0 and (not bool(a.get("is_party", a.get("team") == "ally")) \
			or (passive_person_kf(a, 107) and (passive_true_nl(a, 0, base) or match_id(pid, 679, base)))):
		a["wxiz"] = 2
	if sk_id == 23 and match_id(pid, 600, base) and passive_jlsd(a, 0, 60, base, int(opts.get("yinyang_roll100", -1))):
		add += 600
		events.append("阴阳磨")
		var frozen := int(a.get("ice_deg", 0)) > 0
		var burning := int(a.get("burn_deg", 0)) > 0
		if frozen or burning: a["wxiz"] = (10 if burning else 3) if frozen else 2
	if sk_id == 11:
		# 133573–133584、134711–134747。觉醒一强制上毒，只有学会九阴才判真爪。
		var awakened_claw := match_id(pid, 629, base) and _personal_awakening(a) == 1
		if awakened_claw: a["qzsd"] = 1
		if not segment.has("claw_burst"):
			var claw_proc := passive_person_kf(a, 107) and (passive_jlsd(a, 30, 90, base, int(opts.get("ws_roll100", -1))) \
					or (awakened_claw and passive_jlsd(a, 30, 50, base, int(opts.get("claw_roll100", -1)))))
			var demonic := awakened_claw or int(opts.get("moral", rp.get("品德", 0))) < 50
			segment["claw_burst"] = (2000 if demonic else 1500) if claw_proc else 0
		var claw_bonus := int(segment.claw_burst)
		if claw_bonus > 0:
			add += claw_bonus
			if claw_bonus == 1500: a["ws"] = 1
			events.append("真·九阴神爪" if claw_bonus == 1500 else "真·九阴魔爪")
	if sk_id == 21:
		if not segment.has("cold_burst"): segment["cold_burst"] = xuanming_burst(a, base, opts)
		if segment.cold_burst:
			add += 1500
			a["ws"] = 1
			events.append("玄冥·极意")
			if _pid_in_list(pid, [592,593], base):
				a["xmsz"] = 1
				a["wxiz"] = 2
				events.append("寒毒侵体")
	if (sk_id == 35 and _pid_in_list(pid, [43, 93], base)) or (match_id(pid, 626, base) and true_kf_kind(skill, sk_id, pid, base) == 3):
		a["wxiz"] = 2
	if sk_id == 34 and int(opts.get("act", opts.get("actz", 1))) == 1:
		var swords := wuyue_jf(a) and passive_jlsd(a, 10, 50, base, int(opts.get("swords_roll100", -1)))
		if swords or (_pid_in_list(pid, [19,79,141,142], base) and passive_jlsd(a, 10, 50, base, int(opts.get("xyjf_roll100", -1)))):
			a["xyjf"] = 1
			events.append("夺命连环三仙剑")
	# 133318–133372。五岳判定失败，人物仍可独立再判一次。
	if sk_id in [32,33]:
		var roll_key := "huifeng_roll100" if sk_id == 32 else "diecui_roll100"
		var roll := int(opts.get(roll_key, -1))
		var ok := wuyue_jf(a) and passive_jlsd(a, 10, 50, base, roll)
		if not ok and match_id(pid, 20 if sk_id == 32 else 22, base):
			ok = passive_jlsd(a, 10, 50, base, int(opts.get(roll_key + "_person", roll)))
		if ok and sk_id == 33:
			add += 1000
			events.append("叠翠浮青")
		elif ok:
			a["nyjf"] = 1
			events.append("回风落雁剑")
	# 133517–133545。灵蛇杖法暴怒时在本段清除蓄劲之前判定。
	if match_id(pid,176,base):
		var charged := sk_id == 144 and int(a.get("lsxj",0)) >= 300 and (int(a.get("lsbf",0)) == 1 or (raging and sk_lv >= LEVEL_CAP and (given_wg(a,144) or _ws_true_ts(a,base) >= 250)))
		if _roll10(opts.get("lingshe_roll10",-1)) < 7 or charged: a["qzsd"] = 1
	# 黑煞掌劲：武功5 + ID162/578 + JLSD(10,60) → QZSD=1（src: 133606-133622）
	if sk_id == 5 and (match_id(pid, 162, base) or match_id(pid, 578, base)):
		if passive_jlsd(a, 10, 60, base, int(opts.get("heisha_roll100", -1))):
			a["qzsd"] = 1
			events.append("黑煞掌劲")
	# Round 74：攻方条件气攻/标记第四批（src: 128430-128595 / 131029-131046 / 130730-130775 /
	#   133010-133040 / 133500-133686 / 134594-134616 / 134751-134789 / 135939-136004 / 131767-131797 /
	#   130997-131016）
	# 绝技系列（LQZ==100 暴怒 且 武学常识>=30）
	var wx_r74: int = int(rp.get("武学常识", a.get("wuxue", 0)))
	# 鸳鸯侠女·绝技·天下无双：ID77 + 武功54；或 ID154 + 武功54 + 队内 + 背包157/205（src: 128430-128485）
	if sk_id == 54 and raging:
		if (match_id(pid, 77, base) and wx_r74 >= 30) or (match_id(pid, 154, base) \
				and bool(a.get("is_party", String(a.get("team", "")) == "ally")) \
				and (_base_has_item(base, 157) or _base_has_item(base, 205))):
			a["txdh"] = 6
			add += 3000
			events.append("鸳鸯侠女·绝技·天下无双")
	# 太极两仪分光·阳/阴：武功181 + ID625 + 暴怒 + 武学常识>=30 → +3000、txdh=6、随机2（src: 128485-128517）
	if sk_id == 181 and match_id(pid, 625, base) and raging and wx_r74 >= 30:
		a["txdh"] = 6
		add += 3000
		if int(opts.get("liangyi_roll2", randi_range(1, 2))) == 1:
			a["wxiz"] = 3
			events.append("绝技·太极两仪分光·阳")
		else:
			a["wxiz"] = 2
			events.append("绝技·太极两仪分光·阴")
	# 五罗青烟：ID681 + 武功172（src: 128518-128548）
	if match_id(pid, 681, base) and _unit_aux_id(a) == 286:
		a["nyjf"] = 1 # 128528：装备黑玫瑰时每次攻击登记回气，行动末一次结算。
	if match_id(pid, 681, base) and sk_id == 172 and raging and wx_r74 >= 30:
		a["txdh"] = 6
		add += 3000
		events.append("绝技·五罗青烟")
	# 黄沙万里：ID590 + 武功78（src: 128548-128572）
	if match_id(pid, 590, base) and sk_id == 78 and raging and wx_r74 >= 30:
		a["txdh"] = 6
		add += 3000
		events.append("绝技·黄沙万里")
	# 金蛇缠丝：ID683 + 武功176（src: 128572-128596）
	if match_id(pid, 683, base) and sk_id == 176 and raging and wx_r74 >= 30:
		a["txdh"] = 6
		add += 3000
		events.append("绝技·金蛇缠丝")
	# 哭丧棒·毒砂：ID157 random(10)<7 → QZSD=1（src: 133504-133516）
	if match_id(pid, 157, base) and int(opts.get("kuzang_roll10", randi_range(1, 10))) < 7:
		a["qzsd"] = 1
		events.append("哭丧棒·毒砂")
	# 连珠镖：ID569 random(10)<7 → QZSD=1（src: 133546-133559）
	if match_id(pid, 569, base) and int(opts.get("lianzhu_roll10", randi_range(1, 10))) < 7:
		a["qzsd"] = 1
		events.append("连珠镖")
	# 金蚕蛊毒：ID109 random(10)<7 → QZSD=1（src: 133559-133572）
	if match_id(pid, 109, base) and int(opts.get("jincan_roll10", randi_range(1, 10))) < 7:
		a["qzsd"] = 1
		events.append("金蚕蛊毒")
	# 闪电貂咬他：ID90 且（武功175 或 武功51 + 习得175）→ QZSD=1（src: 133584-133605）
	if match_id(pid, 90, base) and (sk_id == 175 or (sk_id == 51 and passive_person_kf(a, 175))):
		a["qzsd"] = 1
		events.append("闪电貂咬他")
	# 故弄玄虚：武功64；ID677 且 random(10)<7，或 random(10)<3 → GNXX=1（src: 133655-133686）
	if sk_id == 64:
		if match_id(pid, 677, base) \
				and int(opts.get("gunong_roll1_10", randi_range(1, 10))) < 7:
			a["gnxx"] = 1
			events.append("故弄玄虚")
		if int(opts.get("gunong_roll2_10", randi_range(1, 10))) < 3:
			a["gnxx"] = 1
			events.append("故弄玄虚")
	# 剑中藏锥：ID669；武功40 且 TSZS==2 → QZSD=1、ACTZ==1 耗背包 30；JSLJ 存在 → HWPZ=1
	# （src: 133010-133042）
	if match_id(pid, 669, base):
		var tszs74: int = int(a.get("tszs", opts.get("tszs", 0)))
		if sk_id == 40 and tszs74 == 2:
			a["qzsd"] = 1
			events.append("剑中藏锥")
			if int(opts.get("actz", opts.get("actz_override", 1))) == 1:
				out["use_item30"] = 1
		if int(a.get("jslj", 0)) > 0:
			a["hwpz"] = 1
	# 破隐一击：ID556 + 参悟36==1 + 615 同队（无用==pid）→ +500、QZMZ=1；
	#   JXJS[615]<=10 且 RYZS∈{3,6,8} 记「真·破隐一击」（src: 130730-130776）
	if match_id(pid, 556, base) and int(rp.get("参悟36", 0)) == 1:
		var ally615_74: bool = bool(opts.get("has_ally615", a.get("has_ally615", false)))
		var unused615_74: int = int(opts.get("ally615_unused_pid", a.get("ally615_unused_pid", -1)))
		var jxjs615_74: int = int(opts.get("jxjs615", a.get("jxjs615", -1)))
		if ally615_74 and unused615_74 == pid and jxjs615_74 >= 0:
			a["qzmz"] = 1
			add += 500
			var ryzs74: int = int(opts.get("ryzs", a.get("ryzs", 0)))
			if jxjs615_74 <= 10 and (ryzs74 == 3 or ryzs74 == 6 or ryzs74 == 8):
				events.append("真·破隐一击")
			else:
				events.append("破隐一击")

	# 大伏魔拳·阴极转阳：武功165 +（习得107&JLSD(30,60) 或 ID64&JLSD(30,60)
	#   或 冰封>50 或 JLSD(0,冰封)）→ +1000+20×冰封、WXJZ=3、冰封-10、BFXS=1（src: 134751-134789）
	if sk_id == 165:
		var ice74: int = int(rp.get("冰封程度", a.get("ice_deg", 0)))
		var dfm74_a: bool = passive_person_kf(a, 107) and passive_jlsd(a, 30, 60, base,
			int(opts.get("dafumo_roll1_100", -1)))
		var dfm74_b: bool = match_id(pid, 64, base) and passive_jlsd(a, 30, 60, base,
			int(opts.get("dafumo_roll2_100", -1)))
		var dfm74_ok: bool = dfm74_a or dfm74_b or ice74 > 50 \
			or passive_jlsd(a, 0, ice74, base, int(opts.get("dafumo_roll3_100", -1)))
		if dfm74_ok:
			add += 1000 + 20 * ice74
			a["wxiz"] = 3
			events.append("大伏魔拳·阴极转阳")
			if ice74 > 0:
				var nice74: int = clampi(ice74 - 10, 0, 100)
				a["ice_deg"] = nice74
				if rp.has("冰封程度") or not rp.has("raw_props"):
					rp["冰封程度"] = nice74
				a["bfxs"] = 1
	# 天人化生·其疾如风：ID27 置 WS=1；random(10)<4 且未置 DFRF → DFRF=1、txdh=6（src: 130997-131016）
	if match_id(pid, 27, base):
		a["ws"] = 1
		if int(a.get("dfrf", 0)) == 0 \
				and int(opts.get("tianren_roll10", randi_range(1, 10))) < 4:
			a["dfrf"] = 1
			a["txdh"] = 6
			events.append("天人化生·其疾如风")
	# 八臂神剑：ID626 剑法（TrueKfKind==3）random(10)<4 → BBSJ=min(6,BBSJ+1)；非剑法清空 BBSJ
	# （src: 131767-131797）
	if match_id(pid, 626, base):
		if true_kf_kind(skill, sk_id, pid, base) == 3:
			if int(opts.get("babishen_roll10", randi_range(1, 10))) < 4:
				a["bbsj"] = mini(6, int(a.get("bbsj", 0)) + 1)
				events.append("八臂神剑")
		else:
			a.erase("bbsj")
	# 叠（ID566 武功67）：fightnum==1 时 HDDJ+1（上限10）；fightnum>=2 时 HXYD=fightnum，
	#   「一刀X叠/叠改」，并置 QZMZ(>=4)/BPQF(>=5)/SQDD(>=6)（src: 135939-136004）
	if match_id(pid, 566, base) and sk_id == 67:
		var fnum74: int = int(opts.get("fightnum_override", opts.get("fightnum", a.get("fightnum", 1))))
		if fnum74 <= 1:
			a["hddj"] = mini(10, int(a.get("hddj", 0)) + 1)
		else:
			var cn74: Array = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
			var cn_i74: int = clampi(fnum74 - 1, 0, cn74.size() - 1)
			a["hxyd"] = fnum74
			out["fold_count"] = fnum74
			if int(a.get("hddjg", 0)) == 1:
				events.append("一刀%s叠改" % String(cn74[cn_i74]))
				a.erase("hddjg")
			else:
				events.append("一刀%s叠" % String(cn74[cn_i74]))
			if fnum74 >= 4:
				a["qzmz"] = 1
			if fnum74 >= 5:
				a["bpqf"] = 1
			if fnum74 >= 6:
				a["sqdd"] = 1
	# 不差毫厘：ID624 + JLSD(0, SZadd+天书*3) + 天书>=6 → QZMZ=1（src: 131029-131045）
	if match_id(pid, 624, base):
		var ts74b: int = int(base.get("天书数量", 0))
		if ts74b >= 6 and passive_jlsd(a, 0, szadd71 + ts74b * 3, base,
				int(opts.get("bucha_roll100", -1))):
			a["qzmz"] = 1
			events.append("不差毫厘")
	# Round 75：攻击方状态产生端（LHQ_BNZ / JGZ_DMZ / XM_RLZ / WD_CLSZ；src: 130319-130487）
	# LHQ_BNZ：武功1 + 习得108（队内 80%；非队内必发）或 ID134+武功1+六如觉醒>0 → +50 伤害
	if sk_id == 1 and passive_person_kf(a, 108):
		var lhq_in_team75: bool = bool(a.get("is_party", String(a.get("team", "")) == "ally"))
		if (not lhq_in_team75) \
				or int(opts.get("lhq_bnz_roll10", randi_range(1, 10))) < 8:
			a["lhq_bnz"] = 1
	if match_id(pid, 134, base) and sk_id == 1 \
			and int(rp.get("六如觉醒", a.get("liuru_awaken", 0))) > 0:
		a["lhq_bnz"] = 1
	# JGZ_DMZ：武功22 + 习得108 且（roll10<5 或 ID114）；或 ID481..489 roll10<6 → +100 伤害
	if sk_id == 22 and passive_person_kf(a, 108):
		if int(opts.get("jgz_roll10", randi_range(1, 10))) < 5 \
				or match_id(pid, 114, base):
			a["jgz_dmz"] = 1
	if pid > 480 and pid < 490 \
			and int(opts.get("jgz_pid_roll10", randi_range(1, 10))) < 6:
		a["jgz_dmz"] = 1
	# XM_RLZ：武功24 +（习得92 或 ID149）且（roll10<7 或 ID149）→ +50 伤害
	if sk_id == 24 and (passive_person_kf(a, 92) or match_id(pid, 149, base)):
		if int(opts.get("xm_rlz_roll10", randi_range(1, 10))) < 7 \
				or match_id(pid, 149, base):
			a["xm_rlz"] = 1
	# 130420–130463。李莫愁用五毒且已学132时直接跳到1306，不再掷骰。
	if sk_id == 3:
		var red_palm_user := match_id(pid, 161, base)
		var red_palm_learned := passive_person_kf(a, 132)
		if red_palm_user and red_palm_learned:
			a["wd_clsz"] = 1
			add += 1000
		elif ((red_palm_user and match_zj(pid, base)) or red_palm_learned) and passive_jlsd(a, 10, 80, base, int(opts.get("buchang_roll100", -1))):
			a["wd_clsz"] = 1
	# 130464–130487。童姥返老只追加气攻，不触发赤练神掌的伤害和毒。
	if match_id(pid, 117, base) and int(a.get("htfl_count", rp.get("htfl_count", 0))) == 6:
		if passive_jlsd(a, 20, 80, base, int(opts.get("buchang117_roll100", -1))) or raging:
			add += 1200
			events.append("八荒六合 不老长春")
	# Round 76：ID64 一阳指/六脉神剑（武功15/165 极）WTKM 四态（src: 133206-133257）：需 fightnum>1
	if (sk_id == 15 or sk_id == 165) and sk_lv >= LEVEL_CAP and match_id(pid, 64, base):
		var fnum76: int = int(opts.get("fightnum", a.get("fightnum", 1)))
		if fnum76 > 1:
			var act76: int = int(opts.get("war_act", opts.get("act", opts.get("actz", 1))))
			if act76 == 1:
				a["wtkm"] = 1
				add += 1500
				events.append("以虚击实")
			elif act76 == 2:
				a["wtkm"] = 2
				events.append("避实击虚")
			elif act76 == 3:
				a["wtkm"] = 3
				events.append("以空而明")
			elif act76 > 3:
				a["wtkm"] = 4
				events.append("空而明之")
			out["wtkm"] = int(a.get("wtkm", 0))
	# Round 77：琴棋书画 QQsh（武功73/72/84/81；标准/ID625声望10 且四门中至少4门极）+ 天山折梅 / 潇湘夜雨 / 绝世天罡
	#   （src: 123825-123878 / 127202-127296 / 128046-128143 / 134520-134556）
	if sk_id == 73 or sk_id == 72 or sk_id == 84 or sk_id == 81:
		var qq_zj77: bool = match_zj(pid, base) \
			or (match_id(pid, 625, base) and int(rp.get("声望", a.get("fame", 0))) == 10)
		var qq_cnt77: int = 0
		for i77 in range(1, 13):
			var qk77: int = int(rp.get("武功%d" % i77, 0))
			if (qk77 == 72 or qk77 == 73 or qk77 == 84 or qk77 == 81) \
					and int(rp.get("武功等级%d" % i77, 0)) >= 990:
				qq_cnt77 += 1
		if qq_zj77 and qq_cnt77 >= 4:
			# Round 78：标准主角5 + random(3)==1 → 额外连击（src: 123868-123878）
			if not segment.has("music_extra"):
				segment["music_extra"] = match_bz(pid, 5, base) and int(opts.get("qqsh_hit_roll3", randi_range(1, 3))) == 1
			if segment.music_extra:
				a["qqsh_extra_pending"] = 1
			var tax77: int = int(float(int(rp.get("资质", a.get("qualification", 60)))) / 4.0)
			if match_id(pid, 115, base) or match_id(pid, 116, base):
				tax77 += 20
			# 菩提清心：武功73 或 ID105+JLSD(0,50) → QQSH1=1；再判定 set2+事件
			var qq73_77: bool = sk_id == 73
			if not qq73_77 and match_id(pid, 105, base):
				qq73_77 = passive_jlsd(a, 0, 50, base, int(opts.get("qqsh_105_roll100", -1)))
			if qq73_77:
				a["qqsh1"] = 1
				a["effect_text3"] = "琴棋书画·琴音悦耳"
				cast_visual.append("琴棋书画·琴音悦耳")
				var qq_pu_ok77: bool = passive_jlsd(a, 0, 25 + tax77, base,
					int(opts.get("qqsh_pu_roll100", -1)))
				if not qq_pu_ok77 and match_id(pid, 105, base):
					qq_pu_ok77 = passive_jlsd(a, 0, 20, base,
						int(opts.get("qqsh_pu_105_roll100", opts.get("qqsh_pu_roll100", -1))))
				if qq_pu_ok77:
					a["qqsh1"] = 2
					events.append("菩提清心")
			# 星罗棋布：武功72 → +1200；JLSD(0,25+tax) 再 +1000 与事件
			if sk_id == 72:
				a["effect_text3"] = "琴棋书画·棋高一着"
				cast_visual.append("琴棋书画·棋高一着")
				add += 1200
				if passive_jlsd(a, 0, 25 + tax77, base, int(opts.get("qqsh_qi_roll100", -1))):
					add += 1000
					events.append("星罗棋布")
			# 秉笔直书：武功84 + JLSD(0,30+tax) → QQSH3=1
			if sk_id == 84:
				if passive_jlsd(a, 0, 30 + tax77, base, int(opts.get("qqsh_shu_roll100", -1))):
					a["qqsh3"] = 1
					a["effect_text3"] = "琴棋书画·秉笔直书"
					cast_visual.append("琴棋书画·秉笔直书")
			# 画地为牢/江山如画：武功81 + JLSD(0,30+2*tax) → WXJZ=2；再 JLSD(0,25+tax) → QQSH4=2+事件
			if sk_id == 81:
				if passive_jlsd(a, 0, 30 + tax77 * 2, base,
						int(opts.get("qqsh_hua_roll100", -1))):
					a["wxiz"] = 2
					a["effect_text3"] = "琴棋书画·画地为牢"
					cast_visual.append("琴棋书画·画地为牢")
					if passive_jlsd(a, 0, 25 + tax77, base,
							int(opts.get("qqsh_hua2_roll100", -1))):
						a["qqsh4"] = 2
						events.append("江山如画")
	# 127298–127314：张翠山单独以倚天屠龙功触发书，不要求四门琴棋书画。
	if sk_id == 84 and match_id(pid, 562, base):
		var tax562 := int(float(int(rp.get("资质", a.get("qualification", 60)))) / 4.0)
		if passive_jlsd(a, 0, 30 + tax562, base, int(opts.get("qqsh_562_roll100", -1))):
			a["qqsh3"] = 1
			a["effect_text3"] = "琴棋书画·秉笔直书"
			cast_visual.append("琴棋书画·秉笔直书")
	# 天山折梅：武功14 极 + 已极武功数-1>0 → 气攻 +100×数、事件「天山折梅X」
	if sk_id == 14 and sk_lv >= LEVEL_CAP:
		var max_cnt77: int = 0
		for j77 in range(1, 13):
			if int(rp.get("武功等级%d" % j77, 0)) >= 990:
				max_cnt77 += 1
		if max_cnt77 - 1 > 0:
			add += 100 * (max_cnt77 - 1)
			var cn77: Array = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二"]
			events.append("天山折梅" + String(cn77[clampi(max_cnt77 - 2, 0, cn77.size() - 1)]))
	# 潇湘夜雨：武功32 + ID20 + 五岳剑法 + 辅助装备224 → +500、WXJZ=1+random(5)、事件按 2..6
	if sk_id == 32 and match_id(pid, 20, base) and wuyue_jf(a) \
			and int(rp.get("辅助装备", a.get("aux_equip", -1))) == 224:
		add += 500
		var xx_wx77: int = 1 + int(opts.get("xiaoxiang_rand5", randi_range(1, 5)))
		a["wxiz"] = xx_wx77
		var xx_ev77: String = ""
		match xx_wx77:
			2: xx_ev77 = "潇湘夜雨·冰封"
			3: xx_ev77 = "潇湘夜雨·灼烧"
			4: xx_ev77 = "潇湘夜雨·中毒"
			5: xx_ev77 = "潇湘夜雨·内伤"
			6: xx_ev77 = "潇湘夜雨·流血"
		if not xx_ev77.is_empty():
			events.append(xx_ev77)

	# Round 78：弹指神通·无影神石（src: 130947-130996；队内 + 武功18 + TSZS==2 + 背包28 + 单机）
	if bool(a.get("is_party", String(a.get("team", "")) == "ally")) \
			and sk_id == 18 and int(a.get("tszs", opts.get("tszs", 0))) == 2 \
			and _base_has_item(base, 28):
		a["tzst"] = 1
		var wzs_roll78: int = int(opts.get("wuying_shenshi_roll10", randi_range(1, 10)))
		if wzs_roll78 < 7 or match_id(pid, 57, base) or match_id(pid, 164, base):
			a["bj"] = 1
		events.append("弹指神通·无影神石")
		add += 1500
		var actz78: int = int(opts.get("actz", opts.get("actz_override", 1)))
		if actz78 == 1 or not match_id(pid, 57, base):
			out["use_item28"] = 1
	# Round 79：浑然天成 NWZHWG（src: 127966-127972 / 47401-47780）
	if nwzhwg_ok(a, sk_id, base, opts):
		add += 300
		events.append("浑然天成")
	# Round 88：阴阳倒乱 YYDL 产生端（src: 125890-125923）
	#   武功 77 且（真剑 + 真刀 >= 200 或 ID616 或 ID644）→ 气攻 +500，并按真刀/真剑比较置 YYDL：
	#   真刀 < 真剑 → 0「假剑非剑」；真剑 < 真刀 → 1「假刀非刀」；相等 → 2「非刀非剑」。
	if sk_id == 77:
		var yj88: int = true_yj(a, base)
		var sd88: int = true_sd(a, base)
		if yj88 + sd88 >= 200 or match_id(pid, 616, base) or match_id(pid, 644, base):
			add += 500
			if sd88 < yj88:
				a["yydl"] = 0
				events.append("阴阳倒乱·假剑非剑")
			elif yj88 < sd88:
				a["yydl"] = 1
				events.append("阴阳倒乱·假刀非刀")
			else:
				a["yydl"] = 2
				events.append("阴阳倒乱·非刀非剑")
	# Round 88：刀气迸发 DQBF（src: 125973-125993）
	#   武功类型 4（刀法）或 YYDL==1，且真刀 >= 250 且 random(400) <= 真刀 → DQBF=1。
	#   消费端（WarMain 时序循环 173419/173451：PQZT 冰封状态 +random(2)，上限 50）本引擎未建模 PQZT，待后续补。
	if true_kf_kind(skill, sk_id, pid, base) == 4         or int(a.get("yydl", a.get("yyld", rp.get("yyld", 0)))) == 1:
		var sd_dq88: int = true_sd(a, base)
		if sd_dq88 >= 250 and int(opts.get("dqbf_roll400", randi_range(1, 400))) <= sd_dq88:
			a["dqbf"] = 1
			events.append("刀气迸发")
	# Round 79：屠龙刀（武器43）判定（src: 125925-125971）
	if int(rp.get("武器", a.get("weapon", -1))) == 43:
		var tld_pre79: bool = true_kf_kind(skill, sk_id, pid, base) == 4 \
			or int(a.get("yydl", a.get("yyld", rp.get("yyld", 0)))) == 1 \
			or (sk_id == 179 and int(a.get("tjzs", opts.get("tjzs", 0))) == 3) \
			or match_id(pid, 562, base)
		if not tld_pre79 and match_id_awakened(pid, 13, 1, base, _personal_awakening(a)) \
				and int(opts.get("tld_awk_roll2", randi_range(1, 2))) == 1:
			tld_pre79 = true
		if tld_pre79:
			var tld_r1_79: int = int(opts.get("tld_roll1_10", randi_range(1, 10)))
			if tld_r1_79 < 4:
				a["tld"] = 1
				a["effect_text1"] = "武林至尊·宝刀屠龙"
				cast_visual.append("武林至尊·宝刀屠龙")
			elif int(opts.get("tld_roll2_10", randi_range(1, 10))) < 5:
				a["bj"] = 1
				a["effect_text1"] = "号令天下·莫敢不从"
				cast_visual.append("号令天下·莫敢不从")
	var segment_bz: Dictionary = opts.get("segment_effects", {})
	var burst := int(segment_bz["standard_ultimate"]) if segment_bz.has("standard_ultimate") else standard_ultimate(a, skill, base, opts)
	if STANDARD_BURST.has(burst):
		var info: Array = STANDARD_BURST[burst]
		add += int(info[0])
		a["ws"] = 1
		a[info[1]] = 1
		a["txdh"] = 6
		if burst in [4, 6]: a["bpqf"] = 1
		if burst == 9: medicine_ultimate(a, opts.get("units", []), int(opts.get("poison_roll5", -1)))
		if burst == 10: a["ysfx"] = 1
		var previous := String(a.get("effect_text1", ""))
		a["effect_text1"] = String(info[2]) + ("·" + previous if not previous.is_empty() else "")
		events.append(info[2])
	# WXJZ 在原版每段开头清零，当前段按目标依次结算时复用第一次生成的值。
	# 原版 124651-124661 / 124708-124724：CXTJ 持续到下一次自身行动，其余只存在于本段。
	if sk_id == 46 and match_id(pid, 575, base) and int(opts.get("act", opts.get("actz", 1))) == 1:
		a["cxtj"] = 2
	if sk_id == 40 and passive_person_kf(a, 176):
		out["pzfw"] = true
	# 岱宗如何（133290-133316）：五岳剑法和 ID23 是两个独立的判定机会。
	if sk_id == 31:
		if not segment.has("dyjf"):
			var dy_hit := wuyue_jf(a) and passive_jlsd(a, 10, 50, base, int(opts.get("dyjf_roll100", -1)))
			if not dy_hit and match_id(pid, 23, base):
				dy_hit = passive_jlsd(a, 10, 50, base, int(opts.get("dyjf_id_roll100", -1)))
			segment["dyjf"] = dy_hit
		out["dyjf"] = segment.dyjf
		if segment.dyjf:
			events.append("岱宗如何")
	# 异想天开（134971-134998）：先满足天赋或特殊兵器要求，再判概率或暴怒第一段。
	if sk_id == 93:
		if not segment.has("yxtk"):
			var yx_hit := false
			if given_wg(a, 93) or _ws_true_ts(a, base) >= 200:
				yx_hit = passive_jlsd(a, 10, 20 + szadd71 + int(base.get("天书数量", 0)), base, int(opts.get("yxtk_roll100", -1)))
				if bool(opts.get("raging_before_attack", raging)) and int(opts.get("act", opts.get("actz", 1))) == 1:
					yx_hit = true
			segment["yxtk"] = yx_hit
		out["yxtk"] = segment.yxtk
		if segment.yxtk:
			events.append("异想天开")
	# 135024–135049。冰蚕毒掌只在本段首次命中前判定，后续目标共用寒毒标记。
	if sk_id == 147 and match_id(pid, 48, base) and not segment.has("wxiz") and int(a.get("ice_deg", rp.get("冰封程度", 0))) > 50:
		if passive_jlsd(a, 10, 20 + szadd71 + int(base.get("天书数量", 0)), base, int(opts.get("cold147_roll100", -1))) or raging:
			a["xmsz"] = 1
			a["wxiz"] = 2
			events.append("寒毒侵体")
	# 131047–131058 标准八玄冰碧火酒走普通冰灼概率，有独立的两次判定。
	if match_bz(pid, 8, base) and drug_has(a, "XB") and not segment.has("wxiz"):
		a["bfwg"] = 1
		a["zswg"] = 1
	if sk_id in [151, 65] and not segment.has("wxiz"):
		var forge: Array = base.get("forge_list", [])
		if sk_id == 65 and weapon_forge_type(a, 2, forge, base) > 0:
			a["wxiz"] = 3
		if sk_id == 151:
			if weapon_forge_type(a, 1, forge, base) > 0:
				a["wxiz"] = 2
			if int(a.get("xmsz", 0)) != 1:
				var cold := passive_person_kf(a, 163) and passive_true_nl(a, 0, base) and (given_wg(a, 151) or true_sd(a, base) >= 200)
				cold = cold and passive_jlsd(a, 10, 20 + szadd71 + int(base.get("天书数量", 0)), base, int(opts.get("cold151_roll100", -1)))
				if not cold and _pid_in_list(pid, [173,174,175], base):
					cold = passive_jlsd_gl(a, 10, 30, 10, base, int(opts.get("cold151_person_roll100", -1)))
				if cold:
					a["xmsz"] = 1
					a["wxiz"] = 2
					events.append("寒毒侵体")
	# Round 66：四象掌法 170（SXQF/SXZF/SXJY/SXLJ/WXZJ/KFKJ；src: 122433-122442 / 135306-135560）
	if sk_id == 170:
		if not segment.has("sixiang"):
			segment["sixiang"] = apply_sixiang_attack(a, skill, base, opts)
		var sx_res: Dictionary = segment.sixiang
		if sx_res.completed:
			a["ws"] = 1
		if int(sx_res.get("ang_add", 0)) > 0:
			add += int(sx_res.get("ang_add", 0))
		var sx_evs_v: Variant = sx_res.get("events", [])
		if sx_evs_v is Array:
			for sxe in (sx_evs_v as Array):
				events.append(String(sxe))
	# Round 67：ID567 百战百胜（武功 156；JLSD(0, 20+实战/10) → bzbs=1、气攻 + 实战*2；
	# Round 83：一震七伤 WLQQ（武功23；src: 129146-129258 / 136893-136904）
	if sk_id == 23:
		var wv: int = int(a.get("wlqq", rp.get("wlqq", 0)))
		var wroll10: int = int(opts.get("wlqq_roll10", randi_range(1, 10)))
		var wq_ok: bool = wroll10 < 6
		if not wq_ok and _pid_in_list(pid, [13, 186, 600], base):
			wq_ok = passive_jlsd(a, 10, 50 + 10 * wv, base, int(opts.get("wlqq_roll100", -1))) or wv == 5
		if not wq_ok and match_id(pid, 8, base):
			wq_ok = true
		if wq_ok:
			a["qsq"] = 1
			if match_id(pid, 600, base) and wv == 0:
				wv = 1
				a["wlqq"] = 1
			if _pid_in_list(pid, [8, 13, 186, 600], base):
				if wv == 5 or wv == 6:
					var win_act: int = int(opts.get("actz", 1))
					if (win_act == 1 and wv == 5) or wv == 6:
						a["wlqq"] = 6
						a["qzsd"] = 1
						add += 1400
						events.append("一震七伤·七者皆伤")
					else:
						events.append("一震七伤")
				else:
					var nw: int = mini(5, (wv if wv > 0 else 0) + 1)
					a["wlqq"] = nw
					var wnames := ["一震七伤·久卧伤气", "一震七伤·久坐伤肉",
						"一震七伤·久立伤骨", "一震七伤·久行伤筋", "一震七伤·久视伤血"]
					events.append(wnames[clampi(nw, 1, 5) - 1])
			elif match_id(pid, 9, base):
				var w9_ok: bool = passive_jlsd(a, 10, 50, base, int(opts.get("wlqq_roll100", -1)))
				var w_awk: int = int(rp.get("六如觉醒", a.get("liuru_awake", 0)))
				var w9_act: int = int(opts.get("actz", 1))
				if w9_ok and (w9_act == 1 or (w_awk > 0 and w9_act == 2)):
					a["wlqq"] = 6
					a["qzsd"] = 1
					events.append("一震七伤·七者皆伤")
				else:
					events.append("一震七伤")
			else:
				events.append("一震七伤")
	# Round 83：念头通达/世情通达 TYBT→GPBT（ID121；src: 129021-129122）
	if match_id(pid, 121, base) and int(opts.get("actz", 1)) == 1 \
			and int(base.get("DZXY", 0)) != 1:
		var tybt: int = int(a.get("tybt", rp.get("tybt", 0)))
		if tybt == 111 or tybt == 222:
			pass
		else:
			if tybt > 111:
				tybt = 0
			var ty_roll: int = clampi(int(opts.get("tybt_roll2", randi_range(1, 2))), 1, 2)
			if tybt == 0:
				tybt = ty_roll
				events.append("念头通达" if tybt == 1 else "念头不通")
			elif tybt < 3:
				tybt += ty_roll * 10
				events.append("思绪通达" if ty_roll == 1 else "思绪不通")
			elif tybt < 30:
				tybt += ty_roll * 100
				events.append("世情通达" if ty_roll == 1 else "世情不通")
			a["tybt"] = tybt
			if tybt == 222:
				a["gpbt"] = 50
				events.append("念头不通·内息失衡")
	# 132688–132816：附加标记由选格和结算共用，气攻及命中标志按每个受击者恢复。
	if sk_id == 180 and match_id(pid, 556, base):
		match int(opts.get("ryzs", a.get("ryzs", 1))):
			3:
				add += 1000
				a["txdh"] = 6
				a["bpqf"] = 1
				a["ws"] = 1
				if int(a.get("qsj", 0)) != 2:
					events.append("斩棍式")
			6:
				var count_tdq := tdq_ids(a).size()
				add += 500 + 200 * count_tdq
				a["ws"] = 1
				a["hzjhs"] = 1
				events.append("天地倾·%d" % count_tdq if count_tdq > 0 else "天地倾")
			8:
				add += 1200
				a["hwpz"] = 1
				events.append("凤穿花")
	# 个人觉醒>=20 再 +1300 与「百战百胜·摧枯拉朽」；src: 132420-132455）
	if sk_id == 156 and match_id(pid, 567, base):
		var exp567: int = int(rp.get("实战", a.get("war_exp", 0)))
		var triggered := bool(opts.precomputed_bzbs) if opts.has("precomputed_bzbs") else roll_bzbs(a, skill, base, int(opts.get("bzbs_roll100", -1)))
		if triggered:
			a["bzbs"] = 1
			add += exp567 * 2
			if _personal_awakening(a) >= 20:
				add += 1300
				events.append("百战百胜·摧枯拉朽")
			else:
				events.append("百战百胜")
	if segment.has("wxiz"):
		for state in ["wxiz", "xmsz", "bfwg", "zswg"]:
			if int(segment[state]) != 0:
				a[state] = segment[state]
			else:
				a.erase(state)
	else:
		# Round 70：八荒六合·逆阴转阳/逆阳转阴（WXJZ 2↔3 + BFWG/ZSWG 互换；src: 135865-135937）
		if passive_person_kf(a, 101) and int(rp.get("八荒", 0)) == 1 and passive_curr_ng(a, 101, base):
			var nx_a70: int = int(rp.get("内力性质", a.get("mp_type", 0)))
			var hjxb_a70: bool = int(a.get("hj_xb", 0)) > 0 or int(rp.get("hj_xb", 0)) > 0
			var rylz_a70: int = int(a.get("rylz", rp.get("rylz", 0)))
			if not hjxb_a70 and rylz_a70 != 2:
				if nx_a70 == 0 and int(a.get("wxiz", 0)) == 2:
					a["wxiz"] = 3
					events.append("八荒六合·逆阴转阳")
					var bfwg_a70: int = int(a.get("bfwg", 0))
					if bfwg_a70 > 0:
						a["zswg"] = bfwg_a70
						a["bfwg"] = 0
				elif nx_a70 == 1 and int(a.get("wxiz", 0)) == 3:
					a["wxiz"] = 2
					events.append("八荒六合·逆阳转阴")
					var zswg_a70: int = int(a.get("zswg", 0))
					if zswg_a70 > 0:
						a["bfwg"] = zswg_a70
						a["zswg"] = 0
		for state in ["wxiz", "xmsz", "bfwg", "zswg"]:
			segment[state] = int(a.get(state, 0))
	out["ang_add"] = add
	out["events"] = events
	out["sjsk"] = maxi(int(out.get("sjsk", 0)), int(a.get("sjsk", 0)))
	return out

## 第二组内力/真气护体加成（src: 97720-97910）
## 该组不受前组队伍 JLSD 门槛限制：
## 556 参悟39 铜头铁骨（JLSD(0,40+8*参悟41) +1000，参悟44 记 tttb）；
## 北冥真气（习得85/ID49 按 JLSD(0,45)，或 ID116/117）+800；
## 九阴真气（TrueNL0 或 ID679：主运107/JLSD(0,50) 或 习得104+107/JLSD(0,50)）+999；
## 九阳真气（习得106+TrueNL1+JLSD(0,20+天书*3)）+500；
## 易筋真气（习得108+JLSD(0,20+天书*3)）+500；
## 天赋内功护体（主运==天赋>0 且 WTKM!=3）：+200，JLSD(0,35) 再 +300 并记事件；
## 防具62 清凉佛心甲：+300。
static func defender_qi_extra_bonus(d: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"bonus": 0, "events": []}
	if d.is_empty():
		return out
	var rp: Dictionary = _raw_props(d)
	var pid: int = _unit_pid(d)
	var events: Array = []
	var bonus: int = 0
	var tianshu: int = int(base.get("天书数量", 0))
	if match_id(pid, 556, base) and int(rp.get("参悟39", 0)) == 1:
		var tbjl: int = 40 + 8 * int(rp.get("参悟41", 0))
		if passive_jlsd(d, 0, tbjl, base, int(opts.get("tietou_roll100", -1))):
			bonus += 1000
			events.append("铜头铁骨")
			d["tttg"] = true
			if int(rp.get("参悟44", 0)) == 1:
				d["tttb"] = true
	var bm_ok: bool = false
	if passive_person_kf(d, 85) or match_id(pid, 49, base):
		bm_ok = passive_jlsd(d, 0, 45, base, int(opts.get("beiming_roll100", -1)))
	if not bm_ok and (match_id(pid, 117, base) or match_id(pid, 116, base)):
		bm_ok = true
	if bm_ok:
		opts["bmht"] = true
		bonus += 800
		events.append("北冥真气")
	if passive_true_nl(d, 0, base) or match_id(pid, 679, base):
		var ny_ok: bool = false
		if passive_curr_ng(d, 107, base):
			ny_ok = passive_jlsd(d, 0, 50, base, int(opts.get("nine_yin_roll100", -1)))
		if not ny_ok and passive_person_kf(d, 104) and passive_person_kf(d, 107):
			ny_ok = passive_jlsd(d, 0, 50, base,
				int(opts.get("nine_yin_roll2_100", opts.get("nine_yin_roll100", -1))))
		if ny_ok:
			bonus += 999
			events.append("九阴真气")
	if passive_person_kf(d, 106) and passive_true_nl(d, 1, base) 			and passive_jlsd(d, 0, 20 + tianshu * 3, base, int(opts.get("nine_yang_roll100", -1))):
		bonus += 500
		events.append("九阳真气")
	if passive_person_kf(d, 108) 			and passive_jlsd(d, 0, 20 + tianshu * 3, base, int(opts.get("yi_jin_roll100", -1))):
		bonus += 500
		events.append("易筋真气")
	var main_ng: int = int(rp.get("主运内功", 0))
	var tf_ng: int = int(rp.get("天赋内功", 0))
	if main_ng > 0 and main_ng == tf_ng and int(opts.get("wtkm", 0)) != 3:
		bonus += 200
		if passive_jlsd(d, 0, 35, base, int(opts.get("talent_ng_roll100", -1))):
			bonus += 300
			events.append("天赋内功护体")
	if int(rp.get("防具", d.get("armor", -1))) == 62:
		bonus += 300
	out["bonus"] = bonus
	out["events"] = events
	return out

## 共享气防 dng 计算（供 calc_shaqi、场景 _perform_attack 的 hurt_life/ydpq 共用）。
## src: dream_v2_zh.lua:98050 起气防段；原版 ang/dng 为同一 War_Fight_Sub 上下文变量。
static func calc_defense_qi(a: Dictionary, d: Dictionary, ctx: Dictionary) -> float:
	if bool(ctx.get("dng_resolved", false)):
		return float(ctx.dng)
	var sk_v: Variant = ctx.get("skill_dict", null)
	var sk_dict: Dictionary = sk_v as Dictionary if sk_v is Dictionary else {}
	var base_sq: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	var dng: float = float(int(ctx.get("dng", 0)))
	# 96975、97093：初始气防为零，另计护体、天赋与战术。
	if dng <= 0.0 and not bool(ctx.get("combat_qi", false)):
		var d_def: float = float(int(d.get("def", d.get("防御力", 0)))) + float(int(d.get("def_jc", 0)))
		var d_mp: int = int(d.get("mp", d.get("内力", 0)))
		var d_mp_max: int = int(d.get("mp_max", d.get("内力最大值", 0)))
		var d_mastery: int = mastery_for_skill(d, sk_dict)
		d_mastery = maxi(d_mastery, maxi(int(d.get("palm", 0)), maxi(int(d.get("finger", 0)), maxi(int(d.get("sword", 0)), maxi(int(d.get("blade", 0)), int(d.get("special_weapon", 0)))))))
		var enemy_wuxue: float = float(int(ctx.get("enemy_wuxue", d.get("wuxue", 0))))
		dng = d_def * 2.0 + getnl(d_mp, d_mp_max) * 0.12 + float(d_mastery) * 2.0 + enemy_wuxue * 6.0
		var d_rp_v: Variant = d.get("raw_props", null)
		if d_rp_v is Dictionary:
			var d_rp: Dictionary = d_rp_v as Dictionary
			if int(d_rp.get("主运内功", 0)) > 0 or int(d_rp.get("天赋内功", 0)) > 0:
				dng += 120.0
		var d_eq_v: Variant = d.get("equip_def_slots", null)
		if d_eq_v is Array:
			for dv: Variant in (d_eq_v as Array):
				var dv_i: int = int(dv)
				if dv_i > 0:
					dng += float(dv_i)
		# Round 17 防御方内功气防被动（src: 103647-103660 / 99362-99372）
		if passive_person_kf(d, 98):
			dng *= 1.1
		if passive_curr_ng(d, 98, base_sq):
			dng *= 1.2
		if passive_curr_ng(d, 85, base_sq):
			dng += 30.0 * float(maxi(0, int(d.get("bcrh", 0))))
	if match_id(_unit_pid(d), 624, base_sq):
		dng += aqing_base_qi(d)
	# 护体真气类天赋气防加成（97327-97593，队伍需过 JLSD 门槛）
	if float(int(ctx.get("dng", 0))) <= 0.0:
		d.erase("def_qi_event")
		d.erase("def_qi_events")
	if String(a.get("team", "")) != String(d.get("team", "")):
		var dq_res: Dictionary = defender_qi_talent_bonus(d, base_sq, {
			"def_qi_roll100": int(ctx.get("def_qi_roll100", -1)),
			"warid": int(ctx.get("warid", -1)),
		})
		var dq_b: int = int(dq_res.get("bonus", 0))
		if dq_b > 0:
			dng += float(dq_b)
			var dq_ev: String = String(dq_res.get("event", ""))
			if not dq_ev.is_empty():
				d["def_qi_event"] = dq_ev
		# 第二组内力/真气护体（97720-97910）
		var dq2_res: Dictionary = defender_qi_extra_bonus(d, base_sq, ctx)
		var dq2_b: int = int(dq2_res.get("bonus", 0))
		if dq2_b > 0:
			dng += float(dq2_b)
		var dq2_evs: Variant = dq2_res.get("events", [])
		if dq2_evs is Array and not (dq2_evs as Array).is_empty():
			var merged: Array = []
			var prev_evs: Variant = d.get("def_qi_events", [])
			if prev_evs is Array:
				for pe in (prev_evs as Array):
					merged.append(pe)
			for ne in (dq2_evs as Array):
				merged.append(ne)
			d["def_qi_events"] = merged

	# 蛤蟆功 95 护体气防：习得 95 时气防至少 900；主运 95 再加全部蓄力值（97150-97172）
	if String(a.get("team", "")) != String(d.get("team", "")) and passive_person_kf(d, 95):
		dng = maxf(dng, 900.0)
		if passive_curr_ng(d, 95, base_sq):
			dng += float(maxi(0, int(d.get("hmg_charge", 0))))
	# 战术·防御：守方气防 +500 / 八荒101 特例 +1000（src: 100137-100142）
	if bool(d.get("defending", false)):
		dng += float(passive_defup_mods(d, base_sq).get("dng_add", 500.0))
	# Round 60：御兽 YSBH 守方气防 ×1.1（src: 103415-103417）
	if ysbh_defender_bonus(d, ctx, base_sq):
		dng = float(int(dng * 1.1))

	# Round 84：内功护体保底 + 六如真意入口（src: 97017-97116；每次受击重新判定 LRHT）
	# 仅战斗场景 ctx.ng_huti=true 且本次为全新计算（ctx.dng<=0）时启用；探针夹具默认关闭，保持确定性
	if float(int(ctx.get("dng", 0))) <= 0.0:
		d.erase("lrht91")
	if float(int(ctx.get("dng", 0))) <= 0.0 and is_enemy_hit(a,d,ctx) and bool(ctx.get("ng_huti", false)):
		var nh84: Dictionary = apply_ng_huti(a, d, dng, {
			"base": base_sq, "wtkm": int(ctx.get("wtkm",a.get("wtkm",0))), "nzqk":int(ctx.get("nzqk",0)),
			"myrandom_roll120": ctx.get("ng_huti_roll120", null),
			"lrht_jlsd_roll100": int(ctx.get("lrht_jlsd_roll100", -1)),
			"lrht_jlsd2_roll100": int(ctx.get("lrht_jlsd2_roll100", -1))})
		dng = float(nh84.get("dng", dng))
		ctx["nght"] = int(nh84.get("nght",0))
		if match_id(_unit_pid(d), 9, base_sq) and passive_person_kf(d, 106) and dng < 1200:
			dng = 1200.0
			nh84.events.append("九阳神功补偿护体")
		if bool(nh84.get("lrht91", false)):
			d["lrht91"] = true
		var nh84_ev: Variant = nh84.get("events", [])
		if nh84_ev is Array and not (nh84_ev as Array).is_empty():
			var merged_nh: Array = []
			var prev_nh: Variant = d.get("def_qi_events", [])
			if prev_nh is Array:
				for pe_nh in (prev_nh as Array):
					merged_nh.append(pe_nh)
			for ne_nh in (nh84_ev as Array):
				merged_nh.append(ne_nh)
			d["def_qi_events"] = merged_nh
	if bool(ctx.get("combat_qi", false)):
		if passive_curr_ng(d, 85, base_sq):
			dng += 30.0 * float(maxi(0, int(d.get("bcrh", 0))))
		if passive_person_kf(d, 98):
			dng *= 1.1
		if passive_curr_ng(d, 98, base_sq):
			dng *= 1.2
	# Round 76：故弄玄虚 XXDF 守方气防 ×0.8（src: 109218-109223）
	if int(d.get("xxdf", 0)) > 0:
		dng = dng * 0.8

	# Round 89：破气状态 PQZT 守方气防 ×0.8（src: 109225-109230）
	if int(d.get("pqzt", 0)) > 0:
		dng = dng * 0.8
	dng += 100.0 * int(d.get("mggw", 0))
	# Lua 103579–103645：内功护体已结算，158的银两折算保留小数。
	if match_id(_unit_pid(d), 158, base_sq):
		var gold := float(ctx.get("gold", base_sq.get("银两", 0)))
		var percent := gold / 1000.0 if bool(d.get("is_party", d.get("team") == "ally")) else 10.0
		dng *= 1.0 - percent / 100.0
	dng = aqing_combat_value(d, dng, base_sq, false, true)

	return dng

## 每击只计算一次气攻和气防，化解判定、集气增减共用。
static func hit_qi_values(a: Dictionary, d: Dictionary, ctx: Dictionary) -> Dictionary:
	var cast_visual: Array = ctx.get("cast_visual_events", [])
	var sk_v: Variant = ctx.get("skill_dict", null)
	var sk_dict: Dictionary = sk_v as Dictionary if sk_v is Dictionary else {}
	var is_raging: bool = int(a.get("rage", 0)) >= RAGE_MAX or bool(ctx.get("raging", false))

	var ang: float = float(int(ctx.get("ang", 0)))
	if ang <= 0.0:
		ang = _fallback_attack_qi(a, ctx, sk_dict)
	if is_raging and not bool(ctx.get("combat_qi", false)):
		ang += 1500.0
	var base_sq: Dictionary = ctx.get("base", {}) if ctx.get("base", null) is Dictionary else {}
	# 攻方 103 珈楼罗真气：非队伍直接生效；队伍按 JLSD(0, 实战/20 + 天书*3) 气攻 +800（129573-129596）
	if match_id(_unit_pid(a), 103, base_sq):
		var a_in_team_sq: bool = bool(a.get("is_party", String(a.get("team", "")) == "ally"))
		var a_sz_sq: int = clampi(int(float(int(_raw_props(a).get("实战", a.get("war_exp", 0)))) / 20.0), 0, 35)
		var a_tianshu_sq: int = int(base_sq.get("天书数量", 0))
		var a_roll_sq: int = int(ctx.get("att_qi_roll100", -1))
		if (not a_in_team_sq) or passive_jlsd(a, 0, a_sz_sq + a_tianshu_sq * 3, base_sq, a_roll_sq):
			ang += 800.0
			a["jialuoluo_triggered"] = true
			cast_visual.append("珈楼罗真气")
	# Round 38：攻方真气/天赋加力（129573-129805，队伍先过 JLSD 门槛）
	var att_extra: Dictionary = attacker_qi_extra_bonus(a, base_sq, ctx)
	var att_add: int = int(att_extra.get("ang_add", 0))
	if att_add > 0:
		ang += float(att_add)
		var att_evs_v: Variant = att_extra.get("events", [])
		if att_evs_v is Array and not (att_evs_v as Array).is_empty():
			_push_talent_events(a, (att_evs_v as Array).duplicate())
			cast_visual.append_array(att_evs_v as Array)
	# 攻方 九阴真气（129836-129871，不经队伍门槛）：TrueNL0/ID679 且（习得107 或 主运107）JLSD(0,50) → 气攻 +999
	if passive_true_nl(a, 0, base_sq) or match_id(_unit_pid(a), 679, base_sq):
		var a9y_ok: bool = false
		var a9y_roll: int = int(ctx.get("att_jiuyin_roll100", -1))
		if passive_person_kf(a, 107):
			a9y_ok = passive_jlsd(a, 0, 50, base_sq, a9y_roll)
		if not a9y_ok and passive_curr_ng(a, 107, base_sq):
			a9y_ok = passive_jlsd(a, 0, 50, base_sq, a9y_roll)
		if a9y_ok:
			ang += 999.0
			_push_talent_events(a, ["九阴真气"])
			cast_visual.append("九阴真气")
	# Round 27：太极·借力打力（太极拳16/太极剑179 且蓄力>0；src: 132190-132232）
	var sk_id_tj: int = int(sk_dict.get("id", 0))
	if (sk_id_tj == 16 or sk_id_tj == 179) and int(a.get("tj_charge", 0)) > 0:
		var apid_tj: int = _unit_pid(a)
		if match_id(apid_tj, 5, base_sq):
			ang += 1500.0
			a["effect_text3"] = "太极宗师·借力打力"
		elif match_id(apid_tj, 678, base_sq):
			ang += 1200.0
			a["effect_text3"] = "太极真传·借力打力"
		elif match_id(apid_tj, 9, base_sq) or match_zj(apid_tj, base_sq):
			ang += 900.0
			a["effect_text3"] = "太极传人·借力打力"
		else:
			ang += 500.0
			a["effect_text3"] = "太极拳借力打力"
		cast_visual.append(String(a.get("effect_text3", "")))
	# 蛤蟆功 95 · 蟾震九天：蓄力 >=100 时消耗部分蓄力追加气攻（126863-126893）
	if passive_person_kf(a, 95) and int(ctx.get("hmg_dzxy", 0)) == 0:
		var hc_z: int = int(a.get("hmg_charge", 0))
		if hc_z >= 100:
			var take_z: int = 100 + int(float(hc_z - 100) / 5.0)
			hc_z = maxi(0, hc_z - take_z)
			a["hmg_charge"] = hc_z
			var zadd: float = float(clampi(take_z * 3, 300, 2000))
			ang += zadd
			a["hmg_zhen_add"] = int(zadd)
			cast_visual.append("蟾震九天")
	# src: dream_v2_zh.lua:101289-101309：RogueID 气攻分支须在攻方加力之后、SXAY(102139)/LXCS(103684)/ID157(103553)/Drug(103974) 之前结算。
	if _rogue_id(a, base_sq, 3) or _rogue_id(d, base_sq, 18):
		ang = float(int(ang * 1.2))
	if _rogue_id(d, base_sq, 4) or _rogue_id(a, base_sq, 17):
		ang = float(int(ang * 0.8))
	# 飞天神行·神行余威 SXAY（+2%/层）与龙象 LXCS 攻击/防御（+5%/-2%/层）（102139-102140 / 103684-103706）
	var sxay_sq: int = maxi(0, int(a.get("sxay", 0)))
	if sxay_sq > 0:
		ang += float(int(ang * 0.02 * float(sxay_sq)))
	var lx_a_sq: int = maxi(0, int(a.get("lxcs", 0)))
	if lx_a_sq > 0:
		var lx_pct: int = 5 if passive_curr_ng(a, 103, base_sq) else 2
		ang = float(int(ang * (1.0 + float(lx_a_sq * lx_pct) / 100.0)))
	var lx_d_sq: int = maxi(0, int(d.get("lxcs", 0)))
	if lx_d_sq > 0:
		ang = float(int(ang * (1.0 - float(lx_d_sq) * 0.02)))
	# 紫霞真气 zxzq：气攻 +1200（src: 103862-103873）
	if passive_person_kf(a, 89) and int(a.get("zxzq", 0)) == 1:
		ang += 1200.0
	# 千手如来掌：ID149 且 QSRL>1 时气攻 +800（src: 126219-126224）
	# Round 45：攻方特殊天赋提前结算气攻加值（场景直接传 att_special_pre；规则直调时按 ctx 现算）
	var asp_v: Variant = ctx.get("att_special_pre", null)
	var att_sp_rec: Dictionary = {}
	if asp_v is Dictionary:
		att_sp_rec = asp_v as Dictionary
	else:
		att_sp_rec = attacker_special_bonus(a, sk_dict, base_sq, ctx)
	var asp_add: int = int(att_sp_rec.get("ang_add", 0))
	if asp_add > 0:
		ang += float(asp_add)
	var asp_evs_v: Variant = att_sp_rec.get("events", [])
	if asp_evs_v is Array and not (asp_evs_v as Array).is_empty():
		_push_talent_events(a, (asp_evs_v as Array).duplicate())
		cast_visual.append_array(asp_evs_v as Array)
	var followup := followup_multiplier(a, int(sk_dict.get("id", a.get("skill_id", 0))), ctx)
	if followup != 1.0:
		ang = float(int(ang * followup))
	# 100033：魂系一刀破如阴在心念合一、乾坤聚气和药效之前。
	var tj_ang_mult := float(ctx.get("tai_ji_ang_mult", 1.0))
	if tj_ang_mult != 1.0:
		ang = float(int(ang * tj_ang_mult))
	# WAR.Drug* 药效（标准主角 8）：攻方/守方气攻倍率（src: dream_v2_zh.lua:103974-104119）
	if match_bz(_unit_pid(a), 8, base_sq):
		var am_sq: float = bz8_drug_ang_mult(a, true)
		if am_sq != 1.0:
			ang = float(int(ang * am_sq))
	if match_bz(_unit_pid(d), 8, base_sq):
		var dm_sq: float = bz8_drug_ang_mult(d, false)
		if dm_sq != 1.0:
			ang = float(int(ang * dm_sq))
	# 战术·蓄力：气攻 +600；主运龙象103/蛤蟆95 → +1200（src: 134676-134688 / 100098-100107）
	if int(a.get("actup", 0)) > 0 or bool(ctx.get("actup", false)):
		var act_ang_add: float = 1200.0 if (passive_curr_ng(a, 103, base_sq) or passive_curr_ng(a, 95, base_sq)) else 600.0
		ang += act_ang_add

	var dng: float = calc_defense_qi(a, d, ctx)
	if ding_minjun_guard(a, d, ctx):
		dng += int(dng * 0.2)
	if ctx.has("labor_guard"):
		dng = float(ctx.labor_guard)
	# 103553–103570。未观武时攻方杀气九成，守方气防始终增加两成。
	if match_id(_unit_pid(a),157,base_sq) and int(_raw_props(a).get("六如觉醒",0)) == 0:
		ang *= 0.9
	if match_id(_unit_pid(d),157,base_sq):
		dng *= 1.2
	# src: dream_v2_zh.lua:103572-103577：RogueID(eid, 22) → 守方气防 ×1.2。
	if _rogue_id(d, base_sq, 22):
		dng *= 1.2


	# 葵花移形（受击标记）：本次杀气 ×0.7（105531-105535）
	if bool(d.get("kfxy_active", false)):
		ang = float(int(ang * 0.7))
	# 神行百变减伤杀气 ×0.65；凌波微步减伤杀气 ×0.6（106311-106316 / 106364-106385）
	if bool(d.get("sx_reduce_active", false)):
		ang = float(int(ang * 0.65))
	if bool(d.get("lb_reduce_active", false)):
		ang = float(int(ang * 0.6))
	# 九阳/少林九阳条件 _t0[348]（src: 107842-107872）——梯云纵横追加判定与太极真义共用
	var rp_d_sq: Dictionary = _raw_props(d)
	var dpid_sq: int = _unit_pid(d)
	var tf_sq: int = int(rp_d_sq.get("天赋内功", d.get("tf_ng", 0)))
	var d_348: bool = (passive_curr_ng(d, 161, base_sq) \
			and (passive_true_nl(d, 1, base_sq) or tf_sq == 161)) \
		or (passive_curr_ng(d, 106, base_sq) and int(rp_d_sq.get("九阳", 0)) == 2 \
			and (passive_true_nl(d, 1, base_sq) or tf_sq == 106))
	# Round 60：御兽 YSBH 攻方气攻 ×1.1（src: 103432-103439）
	if ysbh_attacker_bonus(a, ctx, base_sq):
		ang = float(int(ang * 1.1))
	ang = aqing_combat_value(a,ang,base_sq,true,true)
	# 梯云纵横 143：被攻击 60% 几率（math.random(10)<6）杀气 ×0.6（108694-108721）；
	# Round 59：满足 _t0[348] 且首次未中时再以 50% 追加判定（math.random(10)<5）
	d.erase("tyzh_triggered")
	if passive_curr_qg(d, 143, base_sq):
		var ty_roll: int = int(ctx.get("tyzh_roll10", randi_range(1, 10)))
		if ty_roll < 6:
			ang = float(int(ang * 0.6))
			d["tyzh_triggered"] = true
		elif d_348:
			var ty_roll2: int = int(ctx.get("tyzh_roll2_10", randi_range(1, 10)))
			if ty_roll2 < 5:
				ang = float(int(ang * 0.6))
				d["tyzh_triggered"] = true

	# 107874–108015、109305。先尝试直接触发真义，只有普通奥义分支削减气攻。
	var tj_ao_345 := match_id(dpid_sq,5,base_sq) and passive_person_kf_max(d,179)
	var tj_ao_347 := passive_person_kf_max(d,16) and passive_person_kf_max(d,46)
	if tj_ao_345 or tj_ao_347:
		d.erase("taiji_ao")
		d.erase("taiji_heal")
		var roll_ao := int(ctx.get("taiji_ao_roll100",-1))
		var direct := tj_ao_345 and passive_jlsd(d,0,20,base_sq,int(ctx.get("taiji_master_roll100",roll_ao)))
		if not direct and d_348:
			direct = passive_jlsd(d,0,25,base_sq,int(ctx.get("taiji_jiuyang_roll100",roll_ao)))
		var apt_sq := int(rp_d_sq.get("资质",d.get("talent",50)))
		if not direct and passive_jlsd(d,20,55+int(apt_sq/4.0),base_sq,roll_ao):
			ang = float(int(ang*0.75))
			direct = passive_jlsd(d,30,65,base_sq,int(ctx.get("taiji_true_roll100",roll_ao)))
		if direct:
			d["taiji_ao"] = 1
			if d_348:
				d["hurt_deg"] = maxi(0,int(d.get("hurt_deg",0))-10)
				d["taiji_heal"] = 10

	# Round 34：心念合一气攻提升（从第一击起 +30%×ACTZ，上限 3 次；src: 101563-101577）
	if int(a.get("xnh_active", 0)) > 0:
		ang = xnh_boost(ang, int(ctx.get("xnh_actz", 1)))
	# 101579-101591：乾坤聚气不要求激活心念合一。
	ang = qkjq_ang_bonus(ang, int(a.get("qkjq", 0)), bool(ctx.get("ldjx", a.get("ldjx", false))), bool(ctx.get("tsfj", a.get("tsfj", false))))
	# Round 43：虚弱 XRZT 攻方气攻 ×0.5（src: 105043-105047）
	if int(a.get("xrzt", 0)) > 0:
		ang = float(int(ang * 0.5))
	# Round 47：追杀（ID1 对被追杀目标每轮气攻 +5%；src: 101598-101609）
	var zssd_d_sq: int = _unit_pid(d)
	if match_id(_unit_pid(a), 1, base_sq) and int(a.get("zssd_target_pid", -1)) == zssd_d_sq \
			and zssd_d_sq >= 0 and int(a.get("zssd_count", 0)) > 0:
		ang += float(int(ang * 0.05 * float(int(a.get("zssd_count", 0)))))
	# Round 48：564 回溯：HUISUBUFF 行动气攻+20%（src: 102121-102127）
	if match_id(_unit_pid(a), 564, base_sq) and bool(a.get("huisubuff", false)):
		ang = float(int(ang * 1.2))
	# Round 50：681 真心 JH_MWQ 目标被攻时气攻减半（src: 103353-103358）
	if int(d.get("jh_mwq", 0)) > 0:
		ang = float(int(ang * 0.5))
	# Round 51：683 应援 攻击光环气攻+1000 / 防御光环气防+1000（src: 102464-102487）
	if int(a.get("gj_mjp", 0)) > 0:
		ang += 1000.0
	if int(d.get("fy_mjp", 0)) > 0 and not ctx.has("labor_guard"):
		dng += 1000.0
	# Round 53：56/57 奇门遁甲惊门 气攻 +1000（src: 128749-128756）
	if int(a.get("djwz", 0)) == 4:
		ang += 1000.0
	var fold_count := _hxyd_mult(a, base_sq)
	if fold_count > 1:
		ang = float(int(ang * (1.0 + fold_count / 10.0)))
	var ink_multiplier := TalentStatus.ink_multiplier(a, d, base_sq, load("res://scripts/battle/battle_rules.gd"))
	if ink_multiplier != 1.0:
		ang = float(int(ang * ink_multiplier))
	var bone_multiplier := TalentStatus.bone_multiplier(a, d)
	if bone_multiplier != 1.0:
		ang = float(int(ang * bone_multiplier))
	ang += 100.0 * int(a.get("mggw", 0))
	# Round 62：盲目部分命中气攻 ×0.5（场景由 pre_hit 结果写入 ctx）
	var blind_am: float = float(ctx.get("blind_ang_mult", 1.0))
	if blind_am != 1.0:
		ang = float(int(ang * blind_am))
	# Round 63：金刚不坏/金钟罩 同倍率气攻折减
	var jgh_am: float = float(ctx.get("jgh_ang_mult", 1.0))
	if jgh_am != 1.0:
		ang = _jingang_value(ang, jgh_am)
	var attack_ctx := ctx.duplicate()
	attack_ctx["att_special_pre"] = att_sp_rec
	var talent_rules: Script = load("res://scripts/battle/battle_rules.gd")
	ang = TalentAttack.qi(talent_rules, a, d, ang, attack_ctx)
	dng = TalentAttack.qi_defense(talent_rules, a, d, dng, attack_ctx)
	var defense_qi: Dictionary = TalentDefense.qi_modifiers(talent_rules, a, d, ang, dng, ctx)
	return {"ang":int(defense_qi.ang), "dng":int(defense_qi.dng)}

## 173403-173517：TimeAdd 每次消耗 20，尾数也走完整一步。正数表示倒退，负数表示太玄反推。
static func apply_hit_time(target: Dictionary, penalty: int, base: Dictionary = {}, attacker: Dictionary = {}) -> int:
	if penalty == 0 or not bool(target.get("alive", true)):
		return 0
	var before := float(target.get("atb", 0.0))
	var step := ceili(absf(float(penalty)) / 20.0) * 20
	var after := maxf(-500.0, before - step) if penalty > 0 else maxf(before, minf(995.0, before + step))
	target["atb"] = after
	# 173403–173444：已处在-500后还有正杀气步骤才触发。324战原版本尊624不清异常。
	var reaches_bottom := ceili(maxf(0.0, before + 500.0) / 20.0) * 20
	if penalty > 0 and step > reaches_bottom:
		var war_id := int(target.get("zddh", base.get("zddh", base.get("warid", 0))))
		if match_id(_unit_pid(target), 624, base) and not (war_id == 324 and _unit_pid(target) == 624):
			for key in ["seal_deg", "bleed_deg", "ice_deg", "burn_deg", "poison_deg", "hurt_deg"]:
				target[key] = 0
		# Lua 126409–126420、173422、173454：已在底部的每个额外20点杀气单独累加冰封。
		elif not attacker.is_empty() and not _unit_flag(target, "ZMSZ") and (match_id(_unit_pid(attacker), 607, base) or passive_curr_ng(attacker, 132, base)):
			for overflow in range(reaches_bottom, step, 20):
				if int(target.get("ice_deg", 0)) >= 100:
					break
				target["ice_deg"] = mini(100, int(target.get("ice_deg", 0)) + randi_range(1, 3))
	return roundi(before - after)

## 预估裸气攻差；实战以 hurt_life 返回的 time_penalty 为准。
static func calc_shaqi(a: Dictionary, d: Dictionary, ctx: Dictionary, life_hurt: float = 0.0) -> int:
	var qi := hit_qi_values(a, d, ctx)
	var diff := float(qi.ang) - float(qi.dng)
	if diff <= 0.0:
		return 0

	var defender_in_team: bool = bool(ctx.get("defender_in_team", false))
	var difficulty: int = maxi(1, int(ctx.get("difficulty", 1)))
	var denom: float = 10.0
	if defender_in_team:
		match difficulty:
			1:
				denom = 9.0
			2:
				denom = 8.0
			3, 4:
				denom = 7.0
			_:
				denom = 5.0
	var extra: float = life_hurt * 0.6 if (defender_in_team and difficulty > 3) else 0.0
	return clampi(int(floorf(diff / denom + extra)), 0, 1000)

## Person_LJ（48920–49124）。轻功取人物值，不重复计装备。乾坤聚气、共赴可超过 100。
static func person_lj(p: Dictionary, base: Dictionary = {}) -> int:
	var rp := _raw_props(p)
	var pid := int(p.get("person_id", rp.get("代号", _unit_pid(p))))
	var agi := int(p.get("agi", rp.get("轻功", 0)))
	var mp := int(p.get("mp", rp.get("内力", 0)))
	var mp_max := int(p.get("mp_max", rp.get("内力最大值", 0)))
	var iq := int(p.get("talent", rp.get("资质", 50)))
	var party := bool(p.get("is_party", String(p.get("team", "ally")) == "ally"))
	var training := int(rp.get("实战", 0))
	var awake := int(rp.get("个人觉醒", 0))
	var speed := int(agi / 18) + clampi(int((agi - 200) / 5), 0, 64)
	var rate := (speed + int((mp_max + mp) / 1000) + int(iq / (5 if party else 10))) * 0.5
	if not party:
		rate += (100 - rate) * 0.3
	elif match_id(pid, 49, base):
		rate += (100 - rate) * (0.15 if _unit_aux_id(p) == 200 else 0.1)
	if _pid_in_list(pid, [189,595,112], base) or (awake >= 2 and match_id(pid,35,base)):
		rate += (100 - rate) * 0.5
	if match_bz(pid,10,base):
		rate += (100 - rate) * mini(3, get_kfj_num(p,11,base)) * 0.06
	if match_id(pid,567,base):
		rate += (100 - rate) * training / 1000.0
	if match_id(pid,588,base):
		rate += (100 - rate) * 0.4
	if match_id(pid,99,base):
		rate += (100 - rate) * int(base.get("邪线数量", 0)) * 0.04
	if match_id(pid,37,base) and match_zj(pid,base) and passive_curr_ng(p,94,base):
		rate += (100 - rate) * 0.3
	if (match_id(pid,19,base) and int(rp.get("武器",-1)) == 279) or (match_id(pid,38,base) and person_kfj(p,102)):
		rate += (100 - rate) * 0.2
	var fists := 0
	var shaolin := 0
	var continuous := true
	for slot in range(1, 13):
		var sid := int(rp.get("武功%d" % slot, 0))
		if sid <= 0:
			continuous = false
			continue
		if sid in [1,6,10,15,16,23,109,165] and int(rp.get("武功等级%d" % slot, 0)) >= 990:
			fists += 1
		if sid in [1,20,22,24,65,82,86,92,96,106,108,115,117,118,119,122,123,125,126,127,133,155,160]:
			shaolin += 1
		if continuous and sid in [10,15,28,42,32,54,60,68,76,79,118,122,124,130,137]:
			rate += (100 - rate) * 0.025
		elif continuous and sid == 47:
			rate += (100 - rate) * 0.05
	if match_id(pid,186,base):
		rate += (100 - rate) * fists * 0.07
	if match_id(pid,673,base) and (shaolin >= 11 or (shaolin >= 10 and awake == 1)):
		rate += (100 - rate) * 0.44
	if match_bz(pid,9,base) and int(rp.get("六如觉醒",0)) > 0:
		rate += (100 - rate) * int(p.get("poison_deg",rp.get("中毒程度",0))) * 0.0025
	if match_id(pid,556,base):
		rate += (100 - rate) * 0.05 * maxi(0, int(rp.get("参悟18",0)))
	if match_id(pid,26,base):
		var bd := int(p.get("bd_rwx",0))
		if bd == 2:
			rate += (100 - rate) * 0.3
		elif bd == 0 and unit_neili_nature(p) == 0:
			rate += (100 - rate) * 0.2
	if match_id(pid,55,base):
		rate += (100 - rate) * int(p.get("yyhq",1)) * 0.05
	if match_id(pid,679,base):
		rate += (100 - rate) * int(p.get("lxjq",1)) * 0.05
	if int(p.get("qpxg",0)) == 2:
		rate += (100 - rate) * 0.1
	if party and int(rp.get("葵花",0)) == 1 and passive_curr_ng(p,105,base):
		rate += (100 - rate) * 0.2
	if int(p.get("hj_yl",0)) > 0:
		rate += (100 - rate) * 0.1
	if match_id(pid,564,base) and bool(p.get("huisubuff",false)):
		rate += (100 - rate) * 0.3
	rate += (100 - rate) * 0.05 * int(p.get("hdwl",0))
	if match_id(pid,162,base):
		rate += (100 - rate) * 0.1 * int(p.get("db3",0))
	if int(p.get("tybt",0)) == 111:
		rate += (100 - rate) * 0.5
	if int(p.get("jh_mwq",0)) > 0:
		rate += (100 - rate) * 0.3
	var ice := int(p.get("ice_deg",rp.get("冰封程度",0)))
	if party and match_id(pid,607,base) and ice > 0:
		rate += (100 - rate) * (0.5 if ice > 50 else 0.25)
	if match_zj(pid,base) and int(base.get("至尊",0)) == 1:
		rate += (100 - rate) * 0.3
	if party and _rogue_id(p, base, 13):
		rate += (100 - rate) * 0.2
	rate += (100 - rate) * (training / 4000.0)
	if _pid_in_list(pid,[27,608],base):
		rate = 100
	if int(p.get("dqhs",0)) == 3:
		rate -= 20
	return maxi(1, int(rate + 9 * int(p.get("qkjq",0))))

## 二级战斗属性（连击% / 暴击% / 特效% / 暴伤%），兼容人物原始字典与战场单位字典
static func calc_secondary_rates(p: Dictionary, opts: Dictionary = {}) -> Dictionary:
	if p.is_empty():
		return {"combo": 10, "crit": 12, "fx": 15, "crit_dmg": 135}
	var atk: int = int(p.get("攻击力", int(p.get("atk", 0)) + int(p.get("atk_jc", 0))))
	var mp: int = int(p.get("内力", p.get("mp", 0)))
	var mp_max: int = int(p.get("内力最大值", p.get("mp_max", 0)))
	var iq: int = int(p.get("资质", p.get("talent", 50)))
	var stamina: int = int(p.get("体力", p.get("stamina", 100)))
	var hp: int = int(p.get("生命", p.get("hp", 100)))
	var hp_max: int = int(p.get("生命最大值", p.get("max_hp", maxi(1, hp))))
	var in_team: bool = bool(p.get("is_party", String(p.get("team", "ally")) == "ally"))

	var pid_rates := _unit_pid(p)
	var db3_rates := maxi(0, int(p.get("db3", 0)))
	var combo_rate := person_lj(p, opts.get("base", {}))
	if int(p.get("zl_lwx", 0)) > 0:
		combo_rate += int(opts.get("gf_combo_add", 0))
	# 死门是独立的三成机会，面板展示合并概率。实际判定使用 person_lj。
	if int(p.get("djwz", 0)) == 7 and combo_rate < 100:
		combo_rate += int((100 - combo_rate) * 0.3)

	var rate_rules: GDScript = load("res://scripts/battle/battle_rules.gd")
	var crit_rate := TalentRates.person_bj(p, opts, rate_rules)

	# 特效几率（对齐 probrandom）
	var iq_eff: int = mini(70, maxi(1, iq))
	var lost_step: int = int(floorf(float(maxi(0, hp_max - hp)) / float(maxi(1, hp_max)) * 10.0))
	var p2: float = 10.0 + float(lost_step) + 1.0
	# Round 58：逆运筋脉 tmp1000 特效几率 +10，未觉醒 60 再 +10（src: 183082-183091）
	if int(p.get("tmp1000", 0)) == 1 and int(p.get("yyzq", 0)) == 0:
		p2 += 10.0
		var awk_fx: int = int(p.get("个人觉醒", _personal_awakening(p)))
		if not match_id_awakened(pid_rates, 60, 1, {}, awk_fx):
			p2 += 10.0
	var total_prob: float = clampf(p2 / 120.0, 0.05, 0.85)
	var prob2: float = float(110 - iq_eff) / 120.0
	total_prob = 1.0 - (1.0 - total_prob) * (1.0 - total_prob * prob2)
	var fx_rate: int = clampi(int(floorf(total_prob * 100.0)), 8, 90)

	var crit_dmg := 100 + TalentRates.critical_bonus(p, {}, opts, rate_rules)


	return {"combo": combo_rate, "crit": crit_rate, "fx": fx_rate, "crit_dmg": crit_dmg}

static func _unit_knows_skill(u: Dictionary, target_sid: int) -> bool:
	if target_sid <= 0:
		return false
	if int(u.get("skill_id", 0)) == target_sid:
		return true
	var slist_v: Variant = u.get("skills_list", [])
	if slist_v is Array:
		for sk_v in (slist_v as Array):
			if sk_v is Dictionary and int((sk_v as Dictionary).get("id", 0)) == target_sid:
				return true
	return false

static func _unit_aux_id(u: Dictionary) -> int:
	if u.has("aux_equip"):
		return int(u.get("aux_equip", -1))
	return int(u.get("辅助装备", -1))

## 57997–58015、122358–122427、122495–122725。先查特殊组合，再查同招。
const COMBO_PAIRS := [[62,62],[82,82],[137,137],[37,60],[39,42],[39,130],[42,130],[35,61],
	[38,73],[21,147],[164,11],[165,15],[146,167],[48,166],[40,176],[55,78]]
const COMBO_ROLES := [[155,13,156,5],[592,21,593,21],[-1,20,676,181],[-1,37,625,181],[-1,46,625,181]]

static func _combo_legend(aid: int, sid: int, bid: int, other: int, base: Dictionary) -> bool:
	for pair in COMBO_PAIRS:
		if (pair[0] == sid and pair[1] == other) or (pair[1] == sid and pair[0] == other):
			return sid != 62 or (match_bz(aid,-1,base) and bid == 77) or (aid == 77 and match_bz(bid,-1,base))
	for pair in COMBO_ROLES:
		if pair[1] == sid and pair[3] == other and (pair[0] == -1 or match_id(aid,pair[0],base)) and match_id(bid,pair[2],base):
			return true
		if pair[1] == other and pair[3] == sid and (pair[0] == -1 or match_id(bid,pair[0],base)) and match_id(aid,pair[2],base):
			return true
	return false

static func _combo_between(t: int, a: int, b: int, aligned: bool) -> bool:
	if aligned or absi(a-b) <= 1:
		return mini(a,b) <= t and t <= maxi(a,b)
	return mini(a,b) < t and t < maxi(a,b)

static func find_combo_partner(actor: Dictionary, target: Dictionary, units: Array, skill_dict: Dictionary, base: Dictionary = {}) -> Dictionary:
	var none := {"triggered":false, "partner":{}, "title":"", "is_legend":false, "mult":1.0}
	if actor.is_empty() or target.is_empty(): return none
	var ac: Vector2i = actor.get("cell", Vector2i(-99,-99))
	var tc: Vector2i = target.get("cell", Vector2i(-99,-99))
	var sid := int(actor.get("skill_id",0))
	if sid <= 0: sid = int(skill_dict.get("id",0))
	if sid <= 0 or (sid in [48,166] and int(_raw_props(actor).get("葵花",0)) == 0): return none
	var same: Dictionary = {}
	for u in units:
		if not (u is Dictionary) or not bool(u.get("alive",false)) or u.get("team") != actor.get("team"): continue
		var uc: Vector2i = u.get("cell", Vector2i(-99,-99))
		if uc == ac or absi(uc.x-ac.x) + absi(uc.y-ac.y) >= 9: continue
		if not _combo_between(tc.x,ac.x,uc.x,ac.y==uc.y) or not _combo_between(tc.y,ac.y,uc.y,ac.x==uc.x): continue
		var known := {}
		var rp := _raw_props(u)
		for slot in range(1,13):
			var id := int(rp.get("武功%d"%slot,0))
			if id > 0: known[id] = true
		if known.is_empty():
			for sk in u.get("skills_list",u.get("skills",[])):
				if sk is Dictionary: known[int(sk.get("id",0))] = true
			known[int(u.get("skill_id",0))] = true
		for other in known:
			if not _combo_legend(_unit_pid(actor),sid,_unit_pid(u),int(other),base): continue
			var title := "天衣无缝·合击"
			if sid in [5,13]: title += "·寒冰烈火掌"
			if sid in [37,60] and int(other) != 181: title += "·正反两仪刀剑"
			if sid in [38,73]: title = "笑傲江湖·琴箫合奏"
			return {"triggered":true,"partner":u,"partner_skill":other,"title":title,"is_legend":true,"mult":1.2}
		if same.is_empty() and known.has(sid): same = u
	if not same.is_empty():
		return {"triggered":true,"partner":same,"title":"双人合击·"+str(skill_dict.get("name",actor.get("skill","合击"))),"is_legend":false,"mult":1.0}
	return none

static func _route_identity(u: Dictionary, expected: int, ctx: Dictionary) -> bool:
	# 48668–48686。网络映射槽记录原人物编号，615 使用关联人物的身份。
	var pid := _unit_pid(u)
	var props := _raw_props(u)
	if pid == 615 and int(props.get("无用", 0)) > 0:
		pid = int(props["无用"])
		for member in ctx.get("units", []):
			if member is Dictionary and _unit_pid(member) == pid:
				props = _raw_props(member)
				break
	if pid in NET_ROUTE_SLOTS:
		return int(props.get("类型", 0)) == 2 and int(props.get("编号", -1)) == expected
	return match_id(pid, expected, ctx.get("base", {}))

# 62698–62702。justice(id) 只对这些编号读取个人正线数。
const NET_ROUTE_SLOTS := [501,502,503,504,505,506,511,512,513,514,515,516,521,522,523,524,525,526,527,528,529,530,615]

static func _route_count(u: Dictionary, ctx: Dictionary) -> int:
	if _unit_pid(u) in NET_ROUTE_SLOTS:
		return int(_raw_props(u).get("正线", 0))
	return int(ctx.get("justice", ctx.get("base", {}).get("正线数量", 0)))

static func ding_minjun_guard(a: Dictionary, d: Dictionary, ctx: Dictionary) -> bool:
	var base: Dictionary = ctx.get("base", {})
	return int(base.get("NetBattle", 0)) == 1 and int(base.get("BossRush", 0)) == 0 \
		and _route_identity(d, 574, ctx) and _route_count(a, ctx) < _route_count(d, ctx)

## War_WugongHurtLife 98515–98599，99034、99208、99250、115462–115489。
## 先后次序决定每次取整结果。守方 134、40 的减伤只读取受击方。
static func apply_id_mods(a_code: String, d_code: String, hurt: float, a: Dictionary, d: Dictionary, ctx: Dictionary) -> float:
	var out := hurt
	var base: Dictionary = ctx.get("base", {})
	var aid := _unit_pid(a)
	var did := _unit_pid(d)
	if aid < 0 and a_code.is_valid_int(): aid = int(a_code)
	if did < 0 and d_code.is_valid_int(): did = int(d_code)
	if match_id(aid, 133, base): out = floorf(out * 1.3)
	if match_id(did, 134, base): out = floorf(out * 0.8)
	if match_id(aid, 135, base):
		var enemies := int(ctx.get("enemy_alive", 0))
		if enemies > 0: out = floorf(out * (1.16 + float(enemies) * 0.02))
	if match_id(aid, 63, base) and int(a.get("hp", 0)) < int(int(a.get("max_hp", 0)) / 1.5):
		out = floorf(out * 1.2)
	if match_id(aid, 39, base): out = floorf(out * 1.2)
	if match_id(did, 40, base): out = floorf(out * 0.8)
	var women := 0
	var ally_buff := false
	for member in ctx.get("units", []):
		if not member is Dictionary or not member.get("alive", true) or member.get("team") != a.get("team"):
			continue
		var ally := _unit_pid(member)
		if match_id(ally, 80, base) or match_id(ally, 86, base):
			ally_buff = true
		if int(_raw_props(member).get("性别", 0)) == 1:
			women += 1
	if women > 0 and match_id(aid, 82, base): out = floorf(out * (1 + women / 10.0))
	# 99224–99238、115449–115459。仪琳守方分支实际读取攻方武功槽。
	if match_id(aid, 79, base) or match_id(did, 682, base):
		var props := _raw_props(a)
		var swords := 0
		for i in range(1, 13):
			if int(props.get("武功等级%d" % i, 0)) >= 990 and _content_wugong_type(int(props.get("武功%d" % i, 0))) == 3:
				swords += 1
		if match_id(aid,79,base): out = floorf(out * (1 + swords * 0.05))
		if match_id(did,682,base): out = floorf(out * (1 - swords * 0.05))
	if ally_buff: out = floorf(out * 1.1)
	# Lua 102044–102100：单机张三检查攻方所属天书线路，李四检查守方所属天书线路；
	# 原版排在 82/79/682/80/86 之后（依次取整）。
	if int(base.get("NetBattle", 0)) == 0:
		if match_id(did, 41, base) and int(ctx.get("attacker_book_reputation", 0)) == 2:
			out = float(int(out * 0.8))
		if match_id(aid, 42, base) and int(ctx.get("defender_book_reputation", 0)) == 1:
			out = float(int(out * 1.2))
	elif int(base.get("NetBattle", 0)) == 1 and int(_raw_props(a).get("道德", 0)) > 60:
		# 102056 / 102085 两支都读攻方道德，李四的说明与执行式相反。
		if _route_identity(d, 41, ctx):
			out = float(int(out * 0.8))
		if _route_identity(a, 42, ctx):
			out = float(int(out * 1.2))
	return out

# Lua 103888–103937。奇门防守分支的原文读取攻方武功数。
static func template_damage(a: Dictionary, d: Dictionary, hurt: float, base: Dictionary) -> float:
	var kind := int(base.get("标准", 0))
	if kind < 1 or kind > 5: return hurt
	var out := hurt
	if _unit_pid(a) == 0 and kind <= 3:
		var n := clampi(get_kfj_num(a, kind, base), 0, 7)
		out = floorf(out * (1.0 + (0.02 if kind == 3 else 0.05) * n))
	if _unit_pid(d) == 0 and kind != 3:
		var n := clampi(get_kfj_num(a if kind == 5 else d, kind, base), 0, 7)
		var rate := 0.05 if kind == 4 else (0.03 if kind == 5 else 0.04)
		out = floorf(out * (1.0 - rate * n))
	return out

# ================================================================
# Round 17 战斗钩子引擎：主运内功 / 轻功被动（统一入口，数据驱动）
# ----------------------------------------------------------------
# 统一钩子点（battle_scene 调用）：
#   · 伤害计算：hurt_life 内 → passive_hurt_modifiers
#   · 气攻/气防：calc_shaqi 内 → passive_defup_mods / 内功气防加成
#   · 命中后受击吸内链：_perform_attack → apply_passive_after_hit
#   · 行动结束回复：_finish_actor → apply_end_action_passives
#   · 集气速度：_build_unit / _recalc_unit_speed → apply_passive_speed
# 每条公式均注明 dream_v2_zh.lua 行号；未知字段走 fallback，不臆造。
# ================================================================

## 读取人物原始快照字典（raw_props）；缺省退回单位自身
static func _raw_props(u: Dictionary) -> Dictionary:
	var v: Variant = u.get("raw_props", null)
	if v is Dictionary:
		return v as Dictionary
	return u

## 战斗单位 → 人物属性字典（raw_props 非空优先，否则单位顶层）；供 Get_Attrib_Max_Limit 使用
static func _unit_person_dict(u: Dictionary) -> Dictionary:
	var v: Variant = u.get("raw_props", null)
	if v is Dictionary and not (v as Dictionary).is_empty():
		return v as Dictionary
	return u

## 读人物字段（单位顶层优先，其次 raw_props；用于丹药剧情/觉醒字段）
static func _pill_field(u: Dictionary, key: String, default_v: int = 0) -> int:
	if u.has(key):
		return int(u.get(key, default_v))
	var rp: Variant = u.get("raw_props", null)
	if rp is Dictionary and (rp as Dictionary).has(key):
		return int((rp as Dictionary).get(key, default_v))
	return default_v

## 写人物字段（同步 raw_props 与单位顶层已存在的同名字段）
static func _pill_set_field(u: Dictionary, key: String, value: int) -> void:
	var rp: Variant = u.get("raw_props", null)
	if rp is Dictionary:
		(rp as Dictionary)[key] = value
	if u.has(key):
		u[key] = value

## 读取 WAR 状态/天赋标志（如 DrugXB/SXMBF/ZMSZ/MYBF/MYZS），兼容单位字段与 raw_props 字段
static func _unit_flag(u: Dictionary, key: String) -> bool:
	if u.is_empty():
		return false
	for src_v in [u, _raw_props(u)]:
		if not (src_v is Dictionary):
			continue
		var src: Dictionary = src_v as Dictionary
		var state_key := key if src.has(key) else key.to_lower()
		if not src.has(state_key):
			continue
		var v: Variant = src[state_key]
		if v is bool and bool(v):
			return true
		if (v is int or v is float) and int(v) != 0:
			return true
		if v is String and str(v) != "" and str(v) != "0":
			return true
	return false

## PersonKF(id, kf, lv)（src: dream_v2_zh.lua:182706-182731）
## 优先读 raw_props 的 武功1..12 / 武功等级1..12；缺失时退回 skills_list。
## lv == -1 等价原版 lv == nil（只判定是否习得）。
static func passive_person_kf(u: Dictionary, kf: int, lv: int = -1) -> bool:
	if kf <= 0:
		return false
	var rp: Dictionary = _raw_props(u)
	if rp.has("武功1") or rp.has("武功2"):
		for i in range(1, 13):
			var wg: int = int(rp.get("武功%d" % i, 0))
			if wg <= 0:
				return false
			if wg == kf:
				if lv < 0:
					return true
				var wglv: int = int(rp.get("武功等级%d" % i, 0))
				if lv == 900 and lv <= wglv:
					return true
				if wglv == 900 + lv or wglv == 990 + lv:
					return true
		return false
	var slist_v: Variant = u.get("skills_list", null)
	if slist_v is Array:
		for sk_v in (slist_v as Array):
			if not (sk_v is Dictionary):
				continue
			var sk: Dictionary = sk_v as Dictionary
			if int(sk.get("id", 0)) != kf:
				continue
			if lv < 0:
				return true
			var raw_lv: int = int(sk.get("raw_level", 0))
			if lv == 900 and lv <= raw_lv:
				return true
			if raw_lv == 900 + lv or raw_lv == 990 + lv:
				return true
	return false

## Curr_NG(personid, NGid)（src: dream_v2_zh.lua:48845-48859）
## 主运内功 == NGid，或（标准 6 且 天赋内功==NGid 且 习得该内功）。
static func passive_curr_ng(u: Dictionary, ng_id: int, base: Dictionary = {}) -> bool:
	if ng_id <= 0:
		return false
	var rp: Dictionary = _raw_props(u)
	var main_ng: int = int(rp.get("主运内功", u.get("curr_ng", 0))) if rp.has("主运内功") else int(u.get("curr_ng", 0))
	if main_ng == ng_id:
		return true
	if match_bz(_unit_pid(u), 6, base):
		var tf: int = int(rp.get("天赋内功", u.get("tf_ng", 0)))
		if tf == ng_id and passive_person_kf(u, ng_id):
			return true
	return false

## Curr_QG(personid, QGid)（src: dream_v2_zh.lua:48860-48874）
## 主运轻功 == QGid，或（标准 10 且 天赋轻功==QGid 且 习得该轻功）。
static func passive_curr_qg(u: Dictionary, qg_id: int, base: Dictionary = {}) -> bool:
	if qg_id <= 0:
		return false
	var rp: Dictionary = _raw_props(u)
	var main_qg: int = int(rp.get("主运轻功", u.get("curr_qg", 0))) if rp.has("主运轻功") else int(u.get("curr_qg", 0))
	if main_qg == qg_id:
		return true
	if match_bz(_unit_pid(u), 10, base):
		var tf: int = int(rp.get("天赋轻功", u.get("tf_qg", 0)))
		if tf == qg_id and passive_person_kf(u, qg_id):
			return true
	return false

## TrueNL(id, flag)（src: dream_v2_zh.lua:49700-49708）：内力性质==flag 或 标准主角 6
static func passive_true_nl(u: Dictionary, flag: int, base: Dictionary = {}) -> bool:
	var rp: Dictionary = _raw_props(u)
	var nx_v: Variant = rp.get("内力性质", null)
	if nx_v != null and int(nx_v) == flag:
		return true
	return match_bz(_unit_pid(u), 6, base)

## 防御姿态特殊减伤（War_DefupMenu + 受击判定，src: dream_v2_zh.lua:100109-100142）
##   主运八荒六合功 101 或（习得 101 且 [主运小无相 98 / ID49,117 / 32<资质<49]）→ ×0.6、气防+1000；
##   其余防御 → ×0.75、气防+500。
static func passive_defup_mods(d: Dictionary, base: Dictionary = {}) -> Dictionary:
	var pid: int = _unit_pid(d)
	var weak: bool = false
	if passive_curr_ng(d, 101, base):
		weak = true
	elif passive_person_kf(d, 101):
		if passive_curr_ng(d, 98, base) or pid == 49 or pid == 117:
			weak = true
		else:
			var apt: int = int(_raw_props(d).get("资质", d.get("talent", 50)))
			if apt < 49 and apt > 31:
				weak = true
	if weak:
		return {"hurt_mult": 0.6, "dng_add": 1000.0}
	return {"hurt_mult": 0.75, "dng_add": 500.0}

## 受击前被动钩子（每次攻击结算前调用一次）
## 覆盖（均按 Lua 行号）：
##   · 蛤蟆功 95 蓄力（97117-97187）：被击中时累计 `hmg_charge`；攻击武功为一阳指(17)时改为把目标蓄力减半；
##   · 紫霞神功 89 紫霞真气（128961-129019）：攻方主运89 时 JLSD(30,80)（或葵花加力105），
##     或习得89+105 / 习得89+ID19/140 时 JLSD(30,60) → 本次 `zxzq=1`（伤害×1.1、气攻+1200）；
##   · 葵花移形（105501-105555）：主运105 先判定 10% 真·葵花移形闪避（非重大破绽、可闪避、JLSD(0,10,gl=10)），
##     未闪避则 30% 减伤/减气攻 ×0.7；主运89+习得105 只有 30% 减伤分支；
##   · 神行百变 138（97273-97285 / 106262-106316）：被击累计 `bbhx`；按 `sxsb` 判定闪避与 35% 减伤 ×0.65；
##   · 凌波微步 139（104284-104325 / 106334-106385）：按 JLSD(0,15+weather) 闪避 或 JLSD(0,20+weather) 减伤 ×0.6。
## opts: base, skill_id, hmg_roll10, kfxy_true_roll100, kfxy_roll100, can_dodge(bool), major_weakspot(bool),
##       zxzq_roll100, ngjl_override, bbhx_roll100, sx_dodge_roll100, sx_reduce_roll100,
##       ly_roll1_100, ly_roll2_100, ly_half_roll2, weather4(bool), weather_bonus
static func zixia_segment(a: Dictionary, base: Dictionary, opts: Dictionary) -> bool:
	var roll := int(opts.get("zxzq_roll100", -1))
	var pid := _unit_pid(a)
	var active := passive_curr_ng(a, 89, base)
	var boost := int(opts.get("segment_effects", {}).get("ngjl", opts.get("ngjl_override", a.get("war_ngjl", 0))))
	if active and (passive_jlsd(a, 30, 80, base, roll) or boost == 105):
		if boost == 105 and opts.has("segment_effects"): opts.segment_effects["ngjl"] = 89
		return true
	if not passive_person_kf(a, 89): return false
	if passive_person_kf(a, 105) and passive_jlsd(a, 30, 60, base, roll): return true
	return (match_id(pid, 19, base) or match_id(pid, 140, base)) and passive_jlsd(a, 30, 60, base, roll)

static func apply_passive_pre_hit(a: Dictionary, d: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var events: Array[String] = []
	var out: Dictionary = {
		"events": events, "hmg_added": 0, "hmg_charge": int(d.get("hmg_charge", 0)),
		"hmg_halved": false, "kfxy": false, "dodge": false, "dodge_reason": "",
		"hurt_mult": 1.0, "ang_mult": 1.0, "zxzq": false,
		"blind_hurt_mult": 1.0, "blind_ang_mult": 1.0,
	}
	if a.is_empty() or d.is_empty():
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var a_pid: int = _unit_pid(a)
	var d_pid: int = _unit_pid(d)
	var can_dodge: bool = bool(opts.get("can_dodge", true))
	d.erase("fjfk") # 97911–97916：受击消除枯荣待清异常状态。
	if int(d.get("xlqb",0)) == 4 or d.has("yjzsz"):
		can_dodge = false
	if int(d.get("mhsy", 0)) >= 150 or (int(d.get("mhsy", 0)) > 0 and _roll10(opts.get("ink_dodge_roll10", -1)) > 6):
		can_dodge = false
	# Round 42：参合指·看破残留（CHBKP）：本次直接不可闪避并消耗（src: 188801-188805）
	if bool(d.get("chbkp", false)):
		d.erase("chbkp")
		can_dodge = false
		out["chbkp_block"] = true
	# Round 47：普照 SYMBZ / 死战锁定 / 追杀 >=4 层 → 目标不可闪避（src: 188806-188941）
	if can_dodge and force_hit_by_attacker(a, d, base):
		can_dodge = false
		out["force_hit_block"] = true
	# Round 55：QZMZ（太玄/十步一杀/北斗等攻方标记）令本次不可闪避（src: 188812-188813）
	if can_dodge and bool(a.get("qzmz", false)):
		can_dodge = false
		out["force_hit_block"] = true
	# Round 50：55 哲别 ZBSS：武功171 必中，其余武功 math.random(10)<6 强制命中
	if can_dodge and match_id(a_pid, 55, base) and int(a.get("zbss", 0)) > 0:
		var z_skill: int = int(opts.get("skill_id", a.get("skill_id", 0)))
		var z_ok: bool = z_skill == 171
		if not z_ok:
			z_ok = int(opts.get("zhebie_roll10", randi_range(1, 10))) < 6
		if z_ok:
			can_dodge = false
			out["force_hit_block"] = true
	out["can_dodge"] = can_dodge
	d.erase("kfxy_active")
	d.erase("sx_reduce_active")
	d.erase("lb_reduce_active")
	a.erase("zxzq")
	if String(a.get("team", "")) == String(d.get("team", "")):
		return out
	# Round 44：特色指令 53 凌波：至下次行动前 50% 闪避（src: 143226 / 104290 / 104350）
	if can_dodge and int(d.get("tz_dy", 0)) == 1:
		var tz_roll: int = int(opts.get("tz_dy_roll100", randi_range(1, 100)))
		if tz_roll >= 1 and tz_roll <= 50:
			out["dodge"] = true
			out["dodge_reason"] = "凌波"
			events.append("凌波")
			return out
	# Round 49：155/156 移形换位 YXHW（30 时序）：受击时 JLSD(0,20) 额外闪避（src: 106096-106118）
	if can_dodge and int(d.get("yxhw", 0)) > 0 and (match_id(d_pid, 155, base) or match_id(d_pid, 156, base)):
		var yx_roll: int = int(opts.get("yxhw_roll100", -1))
		if passive_jlsd(d, 0, 20, base, yx_roll):
			out["dodge"] = true
			out["dodge_reason"] = "移形换位"
			events.append("移形换位")
			return out
	# Round 53：680 饮酒 醉仙望月步：受击时概率闪避（src: 106140-106154）
	if can_dodge and match_id(d_pid, 680, base):
		var zx_chance: int = 10
		if int(d.get("hj_lh", 0)) > 0:
			zx_chance += 5
		if int(d.get("hj_yl", 0)) > 0:
			zx_chance += 8
		if int(d.get("hj_jm", 0)) > 0:
			zx_chance += 12
		if int(d.get("hj_hm", 0)) > 0:
			zx_chance += 15
		if int(d.get("hj_xb", 0)) > 0:
			zx_chance += 20
		zx_chance = clampi(zx_chance, 10, 40)
		var zx_roll: int = int(opts.get("zuixian_roll100", -1))
		if passive_jlsd(d, 0, zx_chance, base, zx_roll):
			out["dodge"] = true
			out["dodge_reason"] = "醉仙望月步"
			events.append("醉仙望月步")
			return out
	# 106201–106223：九书阿青按书数×2进行 JLSD，仍受 CanDodge 门控。
	var sky_books := int(base.get("天书数量", 0))
	if can_dodge and sky_books >= 9 and match_id(d_pid, 624, base) \
			and passive_jlsd(d, 0, sky_books * 2, base, int(opts.get("aqing_dodge_roll100", -1))):
		out["dodge"] = true
		out["dodge_reason"] = "天外飞仙"
		events.append("天外飞仙")
		return out
	# 0) 紫霞神功 89 · 紫霞真气（128961-129019）
	var zx_segment: Dictionary = opts.get("segment_effects", {})
	if not zx_segment.has("zxzq"): zx_segment["zxzq"] = zixia_segment(a, base, opts)
	if zx_segment.zxzq:
		a["zxzq"] = 1
		out["zxzq"] = true
		events.append("紫霞真气")
	# 1) 蛤蟆功 95：被攻击蓄力 / 一阳指削半（97117-97187）
	if passive_person_kf(d, 95):
		var skill_id: int = int(opts.get("skill_id", a.get("skill_id", 0)))
		var charge: int = int(d.get("hmg_charge", 0))
		if skill_id == 17:
			if d.has("hmg_charge") and charge > 0:
				charge = int(float(charge) / 2.0)
				d["hmg_charge"] = charge
				out["hmg_charge"] = charge
				out["hmg_halved"] = true
				events.append("一阳指克蛤蟆功")
		else:
			var max_hp: int = maxi(1, int(d.get("max_hp", 1)))
			var hp: int = int(d.get("hp", 0))
			var hp_mult: int = maxi(1, int(d.get("hp_mult", 1)))
			var hmxl: int = 30 + int(float(maxi(0, max_hp - hp)) / float(hp_mult * 10))
			if passive_curr_ng(d, 95, base):
				hmxl *= 2
			var roll10: int = int(opts.get("hmg_roll10", randi_range(1, 10)))
			if roll10 < 1 or roll10 > 10:
				roll10 = 1
			var add: int = hmxl + roll10
			charge = mini(9999, charge + add)
			d["hmg_charge"] = charge
			out["hmg_added"] = add
			out["hmg_charge"] = charge
			events.append("蛤蟆功蓄力")
	# 2) 葵花移形：主运 105 真闪避 10% + 30% 减伤；主运89+习得105 仅 30% 减伤（105501-105555）
	var kf_cond: bool = passive_curr_ng(d, 105, base) \
		or (passive_curr_ng(d, 89, base) and passive_person_kf(d, 105))
	if kf_cond:
		var dodge_kf: bool = false
		if passive_curr_ng(d, 105, base) and can_dodge and not bool(opts.get("major_weakspot", false)) \
			and int(opts.get("ws_tier", 0)) != 2:
			var jc_d: int = 0
			if match_id(d_pid, 49, base):
				jc_d = 10
				if _unit_aux_id(d) == 200:
					jc_d += 5
			var roll_true: int = int(opts.get("kfxy_true_roll100", -1))
			if roll_true < 1 or roll_true > 100:
				roll_true = randi_range(1, 100)
			var in_team_d: bool = bool(d.get("is_party", String(d.get("team", "")) == "ally"))
			var true_ok: bool = (roll_true <= 10 + jc_d) if in_team_d else (roll_true < 20 + jc_d)
			if true_ok:
				dodge_kf = true
				out["dodge"] = true
				out["dodge_reason"] = "真·葵花移形"
				events.append("真·葵花移形")
		if not dodge_kf and not (bool(opts.get("tldw", false)) or bool(a.get("tldw", false))):
			var kroll: int = int(opts.get("kfxy_roll100", -1))
			if passive_jlsd(d, 30, 60, base, kroll):
				d["kfxy_active"] = true
				out["kfxy"] = true
				out["hurt_mult"] = minf(float(out.get("hurt_mult", 1.0)), 0.7)
				out["ang_mult"] = minf(float(out.get("ang_mult", 1.0)), 0.7)
				events.append("葵花移形")
	# 3) 神行百变 138：百变幻行叠层 + 闪避/减伤（97273-97285 / 106262-106316）
	if bool(out.get("dodge", false)) == false and passive_curr_qg(d, 138, base):
		var rp_d: Dictionary = _raw_props(d)
		var szadd: int = clampi(int(float(int(rp_d.get("实战", 0))) / 20.0), 0, 35)
		var tianshu: int = int(base.get("天书数量", 0))
		var roll_bb: int = int(opts.get("bbhx_roll100", -1))
		if passive_jlsd(d, 0, 15 + szadd + tianshu, base, roll_bb):
			d["bbhx"] = mini(30, maxi(0, int(d.get("bbhx", 0))) + 2)
		var w4: int = int(opts.get("weather_bonus", 5 if bool(opts.get("weather4", false)) else 0))
		var sxsb: int = int(d.get("sxsb", -1))
		if sxsb < 0:
			sxsb = 5
			d["sxsb"] = 5
		var roll_sd: int = int(opts.get("sx_dodge_roll100", -1))
		var hit_sx_dodge: bool = sxsb > 0 and passive_jlsd(d, 0, sxsb + w4, base, roll_sd)
		if hit_sx_dodge and can_dodge:
			out["dodge"] = true
			out["dodge_reason"] = "神行百变"
			events.append("神行百变")
		elif not bool(out.get("dodge", false)):
			var rem_sx: int = 40 - sxsb
			var roll_sr: int = int(opts.get("sx_reduce_roll100", -1))
			if rem_sx != 0 and passive_jlsd(d, 0, rem_sx + w4, base, roll_sr):
				d["sxsb"] = sxsb + 5
				d["sx_reduce_active"] = true
				out["hurt_mult"] = minf(float(out.get("hurt_mult", 1.0)), 0.65)
				out["ang_mult"] = minf(float(out.get("ang_mult", 1.0)), 0.65)
				events.append("神行百变减伤")
# 4) 凌波微步 139 / ID116 / 特色指令53（104284-104361 单次判定 → 106318-106385 消费）
	#    Round 90：opts["ws_flags"] 存在时按原版消费语义（不再各自 roll）：
	#    t487 且可闪避（或 LDJX）→ 闪避；t486 且可闪避 → 闪避；否则 TLDW 时无效果；t485 → 减伤 ×0.6；
	#    t486 且不可闪避 → 50%（random(2)==1）减伤 ×0.6。封穴减半只在闪避分支生效（106390-106422）。
	var ws_flags_v: Variant = opts.get("ws_flags", null)
	if ws_flags_v is Dictionary:
		if not bool(out.get("dodge", false)):
			var f485: bool = bool((ws_flags_v as Dictionary).get("t485", false))
			var f486: bool = bool((ws_flags_v as Dictionary).get("t486", false))
			var f487: bool = bool((ws_flags_v as Dictionary).get("t487", false))
			var lb_dodge90: bool = false
			var lb_reduce90: bool = false
			if f487 and (can_dodge or bool(opts.get("ldjx", false))):
				lb_dodge90 = true
			elif f486 and can_dodge:
				lb_dodge90 = true
			elif bool(opts.get("tldw", false)) or bool(a.get("tldw", false)):
				pass
			elif f485:
				lb_reduce90 = true
			elif f486 and not can_dodge:
				var rh90: int = int(opts.get("ly_half_roll2", -1))
				if rh90 < 1 or rh90 > 2:
					rh90 = randi_range(1, 2)
				if rh90 == 1:
					lb_reduce90 = true
			if lb_dodge90:
				out["dodge"] = true
				out["dodge_reason"] = "凌波微步"
				events.append("凌波微步")
				var seal_v90: int = int(d.get("seal_deg", 0))
				if seal_v90 > 0:
					d["seal_deg"] = 0 if seal_v90 <= 10 else int(float(seal_v90) * 0.5)
					out["seal_halved"] = true
			elif lb_reduce90:
				d["lb_reduce_active"] = true
				out["hurt_mult"] = minf(float(out.get("hurt_mult", 1.0)), 0.6)
				out["ang_mult"] = minf(float(out.get("ang_mult", 1.0)), 0.6)
				events.append("凌波微步减伤")
	elif bool(out.get("dodge", false)) == false and passive_curr_qg(d, 139, base):
		var w4b: int = int(opts.get("weather_bonus", 5 if bool(opts.get("weather4", false)) else 0))
		var roll_l1: int = int(opts.get("ly_roll1_100", -1))
		var roll_l2: int = int(opts.get("ly_roll2_100", -1))
		var hit_l1: bool = passive_jlsd(d, 0, 15 + w4b, base, roll_l1)
		var hit_l2: bool = false
		if not hit_l1:
			hit_l2 = passive_jlsd(d, 0, 20 + w4b, base, roll_l2)
		var lb_reduce: bool = false
		var lb_reason: String = "凌波微步减伤"
		if hit_l1:
			if can_dodge:
				out["dodge"] = true
				out["dodge_reason"] = "凌波微步"
				events.append("凌波微步")
			else:
				var rh: int = int(opts.get("ly_half_roll2", -1))
				if rh < 1 or rh > 2:
					rh = randi_range(1, 2)
				if rh == 1:
					lb_reduce = true
					lb_reason = "凌波·腾挪"
		elif hit_l2:
			lb_reduce = true
		if bool(out.get("dodge", false)) or lb_reduce:
			# 凌波微步闪避/减伤：自身封穴减半（<=10 直接清零；106390-106422）
			var seal_v: int = int(d.get("seal_deg", 0))
			if seal_v > 0:
				d["seal_deg"] = 0 if seal_v <= 10 else int(float(seal_v) * 0.5)
				out["seal_halved"] = true
		if lb_reduce:
			d["lb_reduce_active"] = true
			out["hurt_mult"] = minf(float(out.get("hurt_mult", 1.0)), 0.6)
			out["ang_mult"] = minf(float(out.get("ang_mult", 1.0)), 0.6)
			events.append(lb_reason)
	# Round 62/67/75：588 石灰 盲目（Buff_Lime）/ KHCM==2 第二层（src: 133687-133734 / 105432-105487）
	#   TLDW、QZMZ、BZBS、ID679(LXJQ>4) 豁免；普通盲目（可闪避）→ 攻击无效；
	#   CMMY / 标准主角+至尊 / Focus 可部分命中：精英+Focus→×0.5，其余部分命中→×0.35，气攻 ×0.5
	var a_khcm_bl: int = int(_raw_props(a).get("khcm", a.get("khcm", 0)))
	var a_bzbs_bl: bool = int(a.get("bzbs", 0)) != 0 or _unit_flag(a, "bzbs")
	var a_tldw_bl: bool = bool(a.get("tldw", false)) or bool(opts.get("tldw", false))
	var a_qzmz_bl: bool = bool(a.get("qzmz", false))
	var a_skip_bl: bool = a_bzbs_bl or a_tldw_bl or a_qzmz_bl
	if not a_skip_bl and match_id(a_pid, 679, base) \
			and int(a.get("lxjq", _raw_props(a).get("lxjq", 0))) > 4:
		a_skip_bl = true
	# 106048–106069: active on the turn following the stance, until its next end.
	if can_dodge and not bool(out.dodge) and match_id(d_pid, 152, base) and int(d.get("lhmz",0)) == 1 and passive_jlsd(d,0,15,base,int(opts.get("lhmz_roll100",-1))):
		out.dodge = true
		out.dodge_reason = "连环迷踪步"
		events.append(out.dodge_reason)
	# Lua 106458–106469. The mark belongs to the attacker and is not consumed.
	if can_dodge and not bool(out.dodge) and int(a.get("dqhs", 0)) == 1 and _roll_n(opts.get("dqhs_miss_roll100"), 100) <= 15:
		out.dodge = true
		out.dodge_reason = "丹青化实·猪"
		events.append(out.dodge_reason)
	# Rogue #2 怒如山火 / #16 厄运缠身（10% 未命中）与 #12 天人化生（10% 闪避）（src: 106520-106560）
	if can_dodge and not bool(out.dodge) and _rogue_id(a, base, 2) and _roll10(opts.get("rogue2_miss_roll10", -1)) == 3:
		out.dodge = true
		out.dodge_reason = "怒如山火"
		events.append("怒如山火")
	if can_dodge and not bool(out.dodge) and _rogue_id(a, base, 16) and _roll10(opts.get("rogue16_miss_roll10", -1)) == 3:
		out.dodge = true
		out.dodge_reason = "厄运缠身"
		events.append("厄运缠身")
	if can_dodge and not bool(out.dodge) and _rogue_id(d, base, 12) and _roll10(opts.get("rogue12_dodge_roll10", -1)) == 1:
		out.dodge = true
		out.dodge_reason = "天人化生"
		events.append("天人化生")
	var blind_active: bool = (int(a.get("buff_lime", 0)) > 0 or a_khcm_bl == 2) and not a_skip_bl
	if not bool(out.get("dodge", false)) and can_dodge and blind_active:
		var elite_bl: bool = (match_zj(a_pid, base) and int(base.get("至尊", 0)) == 1) \
			or _pid_in_list(a_pid, [5, 114, 596, 624, 679, 680], base)
		var focus_bl: bool = int(a.get("focus", 0)) > 0
		if elite_bl or focus_bl:
			var blind_hurt: float = 0.5 if (focus_bl and elite_bl) else 0.35
			out["blind_hurt_mult"] = blind_hurt
			out["blind_ang_mult"] = 0.5
			events.append("盲目")
		else:
			out["dodge"] = true
			out["dodge_reason"] = "盲目"
			events.append("盲目")
	out["events"] = events
	return out

## 伤害阶段的主动/被动内功修正（src: dream_v2_zh.lua:101922-103886）
## 依次：北冥真气层数 → 小无相幻真层数 → 主运小无相守方减伤 → 龙象层数 → 易筋经 →
##       九阴/少林九阳/九阳/龙象主运。全部按原版 math.modf 向零截断（int()）。
static func passive_hurt_modifiers(a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary) -> Dictionary:
	var early := internal_hurt_modifiers(a, d, hurt, ctx)
	var late := evasion_hurt_modifiers(d, float(early.hurt))
	early.notes.append_array(late.notes)
	return {"hurt": late.hurt, "notes":early.notes}

static func internal_hurt_modifiers(a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary) -> Dictionary:
	var out: float = hurt
	var notes: Array[String] = []
	var base_v: Variant = ctx.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var rp_a: Dictionary = _raw_props(a)
	var rp_d: Dictionary = _raw_props(d)
	var a_pid: int = _unit_pid(a)
	var d_pid: int = _unit_pid(d)

	# 北冥真气 BCRH：攻方 +0.5%/层，守方 -0.5%/层（101922-101945）
	if passive_curr_ng(a, 85, base):
		var st_a: int = maxi(0, int(a.get("bcrh", 0)))
		if st_a > 0:
			out += float(int(out * 0.005 * float(st_a)))
			notes.append("北冥真气+")
	if passive_curr_ng(d, 85, base):
		var st_d: int = maxi(0, int(d.get("bcrh", 0)))
		if st_d > 0:
			out -= float(int(out * 0.005 * float(st_d)))
			notes.append("北冥护体")
	# 小无幻真层数：攻方每层 +2%，上限 30 层（101946-101957）
	if passive_curr_ng(a, 98, base):
		var xw: int = mini(30, maxi(0, int(a.get("xwhz_count", 0))))
		if xw > 0:
			out += float(int(out * 0.02 * float(xw)))
			notes.append("小无幻真")
	# 飞天神行·神行余威 SXAY：攻方每层伤害 +2%（102129-102140）
	var sxay_a: int = maxi(0, int(a.get("sxay", 0)))
	if sxay_a > 0:
		out += float(int(out * 0.02 * float(sxay_a)))
		notes.append("神行余威")
	# 蛤蟆功 95 蓄力增伤/减伤：攻守主运时各按 min(1000,蓄力)/5000 最多 ±20%（103261-103295）
	if passive_curr_ng(a, 95, base):
		var hc_a: int = mini(1000, maxi(0, int(a.get("hmg_charge", 0))))
		if hc_a > 0:
			out += float(int(out * float(hc_a) / 5000.0))
			notes.append("蛤蟆蓄力·攻")
	if passive_curr_ng(d, 95, base):
		var hc_d: int = mini(1000, maxi(0, int(d.get("hmg_charge", 0))))
		if hc_d > 0:
			out -= float(int(out * float(hc_d) / 5000.0))
			notes.append("蛤蟆蓄力·守")
	# 守方主运小无相：伤害 ×0.9（103654-103660）
	if passive_curr_ng(d, 98, base):
		out = float(int(out * 0.9))
		notes.append("小无相·守")
	# 龙象层数：攻方按 主运5%/其他2% 每层增伤；守方每层 -2%（103662-103707）
	var lx_a: int = maxi(0, int(a.get("lxcs", 0)))
	if lx_a > 0:
		var pct: int = 5 if passive_curr_ng(a, 103, base) else 2
		out = float(int(out * (1.0 + float(lx_a * pct) / 100.0)))
	if int(d.get("lxcs", 0)) > 0:
		out = float(int(out * (1.0 - float(int(d.get("lxcs", 0))) * 0.02)))
		notes.append("龙象·防")
	# 易筋神功 108：按受伤程度增/减伤；兼修北冥(85)且调和时倍率翻倍（103709-103755）
	var a_hurt: int = int(rp_a.get("受伤程度", a.get("hurt_deg", 0)))
	if passive_curr_ng(a, 108, base):
		var rate_a: float = 0.002 if (passive_person_kf(a, 85) and passive_true_nl(a, 2, base)) else 0.001
		out += float(int(out * float(100 - a_hurt) * rate_a))
		notes.append("易筋·攻")
	var d_hurt: int = int(rp_d.get("受伤程度", d.get("hurt_deg", 0)))
	if passive_curr_ng(d, 108, base):
		var rate_d: float = 0.002 if (passive_person_kf(d, 85) and passive_true_nl(d, 2, base)) else 0.001
		out -= float(int(out * float(d_hurt) * rate_d))
		notes.append("易筋·守")
	# 九阴神功 107（103781-103818）
	if passive_curr_ng(a, 107, base):
		if passive_true_nl(a, 0, base) or int(rp_a.get("天赋内功", 0)) == 107:
			out = float(int(out * 1.2))
			notes.append("九阴·攻")
	if passive_person_kf(a, 107) and passive_true_nl(a, 0, base):
		out = float(int(out * 1.1))
	if passive_person_kf(d, 107) and passive_true_nl(d, 0, base):
		out = float(int(out * 0.9))
		notes.append("九阴·守")
	# 少林九阳功 160（103820-103833）
	if passive_curr_ng(d, 160, base):
		if passive_true_nl(d, 1, base) or int(rp_d.get("天赋内功", 0)) == 160:
			out = float(int(out * 0.9))
			notes.append("少林九阳")
	# 九阳神功 106（103835-103860）：主运 ×0.8；再按习得+阳性 ×0.9
	if passive_curr_ng(d, 106, base):
		if passive_true_nl(d, 1, base) or int(rp_d.get("天赋内功", 0)) == 106:
			out = float(int(out * 0.8))
			notes.append("九阳神功")
	if passive_person_kf(d, 106) and passive_true_nl(d, 1, base):
		out = float(int(out * 0.9))
	# 紫霞真气：习得 89 且本次标记 zxzq=1 时伤害 ×1.1（103862-103873）
	if passive_person_kf(a, 89) and int(a.get("zxzq", 0)) == 1:
		out = float(int(out * 1.1))
		notes.append("紫霞真气")
	# 龙象般若功 103 主运基础：攻 ×1.1 / 守 ×0.9（103874-103886）
	if passive_curr_ng(a, 103, base):
		out = float(int(out * 1.1))
		notes.append("龙象·攻")
	if passive_curr_ng(d, 103, base):
		out = float(int(out * 0.9))
		notes.append("龙象·守")
	return {"hurt": maxf(0.0, out), "notes": notes}

static func evasion_hurt_modifiers(d: Dictionary, hurt: float) -> Dictionary:
	var out := hurt
	var notes: Array[String] = []
	# 葵花移形：受击标记生效时本次伤害 ×0.7（105531-105535）
	if bool(d.get("kfxy_active", false)):
		out = float(int(out * 0.7))
		notes.append("葵花移形")
	# 神行百变减伤 ×0.65（106311-106316）；凌波微步减伤 ×0.6（106364-106385）
	if bool(d.get("sx_reduce_active", false)):
		out = float(int(out * 0.65))
		notes.append("神行百变减伤")
	if bool(d.get("lb_reduce_active", false)):
		out = float(int(out * 0.6))
		notes.append("凌波微步减伤")
	# 守方习得小无相：气防 ×1.1（在 calc_shaqi 中消费，此处不重复）
	return {"hurt": maxf(0.0, out), "notes": notes}

## JLSD(s1, s2, dw, gl)（src: dream_v2_zh.lua:5081-5113）：队伍 s1<roll<=s2+jc；
## 非队伍 s1-20<roll<s2+10+jc（roll 1..100；ID49 缘法 +10，搭辅助装备 200 再 +5）。
static func passive_jlsd(u: Dictionary, s1: int, s2: int, base: Dictionary = {}, roll_override: int = -1) -> bool:
	var roll: int = roll_override if roll_override >= 1 and roll_override <= 100 else randi_range(1, 100)
	var jc: int = 0
	if match_id(_unit_pid(u), 49, base):
		jc = 10
		if _unit_aux_id(u) == 200:
			jc += 5
	var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
	if in_team:
		return s1 < roll and roll <= s2 + jc
	return s1 - 20 < roll and roll < s2 + 10 + jc

## XNJM(eid, enemyid)（src: dream_v2_zh.lua:189496-189523）：药物对内功吸力的折损倍率
static func passive_xnjm(u: Dictionary) -> float:
	if drug_has(u, "JZ") or drug_has(u, "SS"):
		return 0.3
	if drug_has(u, "TW") or drug_has(u, "TQ") or drug_has(u, "JH"):
		return 0.5
	if drug_has(u, "BY"):
		return 0.7
	return 1.0

## 命中后受击方被动吸内链（src: dream_v2_zh.lua:110790-111007）
## 守方主运北冥(85)/ID116 → 百川入海·北冥神功（吸攻方内力，兼修易筋经+调和叠北冥真气 BCRH）；
## 守方主运吸星(88) → 万物相吸·吸星大法（吸一半，上限成长较低）；
## 守方主运化功(87) → 化功大法（毒攻方并扣其内力）。
## opts: base, warid, damage(>0 才触发), jlsd_override, rnd20_override, rnd10_override,
##       rnd6_override, rnd3_override（确定性测试）。
static func apply_passive_after_hit(a: Dictionary, d: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {
		"triggered": false, "mode": "", "amount": 0, "events": [],
		"actor_loss_mp": 0, "target_gain_mp": 0, "target_gain_mp_max": 0,
		"actor_poison_added": 0, "bcrh": int(d.get("bcrh", 0)),
	}
	if a.is_empty() or d.is_empty() or not is_enemy_hit(a,d,opts):
		return out
	var dmg: int = int(opts.get("damage", 0))
	if dmg <= 0:
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var a_pid: int = _unit_pid(a)
	var d_pid: int = _unit_pid(d)
	var amount: int = 180 + int(opts.get("rnd20_override", rnd(20)))
	if passive_curr_ng(d, 87, base) and _unit_aux_id(d) == 323:
		amount = int(float(amount) * 1.3)
	if match_id(a_pid, 149, base) and passive_curr_ng(a, 108, base):
		amount = 0
	amount = int(float(amount) * passive_xnjm(a))
	if amount <= 0:
		return out
	var roll_override: int = int(opts.get("jlsd_override", -1))
	var warid: int = int(opts.get("warid", -1))
	var a_mp_max: int = maxi(0, int(a.get("mp_max", 0)))
	var a_mp_before: int = int(a.get("mp", 0))
	var d_mp_max: int = maxi(0, int(d.get("mp_max", 0)))
	var d_mp_before: int = int(d.get("mp", 0))

	# 1) 北冥神功 / ID116：百川入海（110834-111007）
	if passive_curr_ng(d, 85, base) or match_id(d_pid, 116, base):
		var hit_bm: bool = passive_jlsd(d, 30, 80, base, roll_override)
		if not hit_bm and passive_true_nl(d, 2, base) and passive_person_kf(d, 108):
			hit_bm = passive_jlsd(d, 45, 75, base, roll_override)
		if hit_bm:
			var d_new: int = clampi(d_mp_before + amount, 0, d_mp_max)
			var a_new: int = clampi(a_mp_before - amount, 0, a_mp_max)
			d["mp"] = d_new
			a["mp"] = a_new
			var grow: int = 0
			if warid < 2000:
				grow = (100 + int(opts.get("rnd10_override", randi_range(1, 10)))) * 3
				d["mp_max"] = clampi(d_mp_max + grow, 0, 9999)
			if passive_true_nl(d, 2, base) and passive_person_kf(d, 108):
				d["bcrh"] = mini(20, int(d.get("bcrh", 0)) + 1)
				d["bmyj"] = 1
			out["triggered"] = true
			out["mode"] = "beiming"
			out["amount"] = amount
			out["actor_loss_mp"] = a_mp_before - a_new
			out["target_gain_mp"] = d_new - d_mp_before
			out["target_gain_mp_max"] = grow
			out["events"] = ["百川入海·北冥神功"]
			out["bcrh"] = int(d.get("bcrh", 0))
			return out

	# 2) 吸星大法：万物相吸（110864-110962）
	if passive_curr_ng(d, 88, base) and passive_jlsd(d, 30, 80, base, roll_override):
		var gain_x: int = int(float(amount) * 0.5)
		var d_new2: int = clampi(d_mp_before + gain_x, 0, d_mp_max)
		var a_new2: int = clampi(a_mp_before - amount, 0, a_mp_max)
		d["mp"] = d_new2
		a["mp"] = a_new2
		var grow2: int = 0
		if warid < 2000:
			grow2 = (60 + int(opts.get("rnd10_override", randi_range(1, 10)))) * 3
			d["mp_max"] = clampi(d_mp_max + grow2, 0, 9999)
		out["triggered"] = true
		out["mode"] = "xixing"
		out["amount"] = amount
		out["actor_loss_mp"] = a_mp_before - a_new2
		out["target_gain_mp"] = d_new2 - d_mp_before
		out["target_gain_mp_max"] = grow2
		out["events"] = ["万物相吸·吸星大法"]
		return out

	# 3) 化功大法（110873-110931）
	if passive_curr_ng(d, 87, base) and passive_jlsd(d, 30, 80, base, roll_override):
		var a_new3: int = clampi(a_mp_before - amount, 0, a_mp_max)
		a["mp"] = a_new3
		var a_antipoison: int = int(a.get("antipoison", _raw_props(a).get("抗毒能力", 0)))
		var p_add: int = 0
		if a_antipoison == 999:
			p_add = int(opts.get("rnd3_override", rnd(3))) + 1
		else:
			p_add = 10 + int(opts.get("rnd6_override", rnd(6)))
		var p_before: int = int(a.get("poison_deg", 0))
		a["poison_deg"] = clampi(p_before + p_add, 0, 100)
		if passive_person_kf(d, 87, 1) or (match_bz(d_pid, 9, base) and _personal_awakening(d) == 1):
			d["hgxn"] = 1
		out["triggered"] = true
		out["mode"] = "huagong"
		out["amount"] = amount
		out["actor_loss_mp"] = a_mp_before - a_new3
		out["actor_poison_added"] = int(a["poison_deg"]) - p_before
		out["events"] = ["化功大法"]
		return out
	return out

## Round 87：行动结束全局状态标记重置（原版 War_Fight_Sub 124672-124775：一次行动的全部攻击段结束后清空 WAR.* 行动态）。
##   本引擎把这些行动态存放在单位字典上；此前只清理其中一部分（场景 7 项 + 出招前 7 项），
##   rjdg/nqbz/tld/lxzq/jsyx/bfwg/qqsh3/hzjhs 等会跨行动残留（例：被主运 104 命中一次后怒气永久封闭）。
##   原版 WAR.RJDG/NQBZ/MYNS/BMYJ 等为按人物编号的全局表，任何单位行动结束都整体清空 → 对全部单位执行。
##   另含原版在每次出招起点重置的 TSZS/TJZS/RYZS（src: 136828-136831、137087）与本引擎的 LXXS 流血新挂标记：
##   它们只被出招计算读取，行动结束清空与「出招起点清空」等价（KFZS 招式菜单选值发生在两者之间）。
const ACTION_STATE_KEYS := ["ws", "bj", "qqsh4", "qqsh3", "qqsh1", "wxiz", "bpqf", "nqbz", "khbx", "rylz",
	"hwpz", "qsq", "yyld", "yydl", "ysssb", "asgj", "rjdg", "ydpq", "chkp", "qdmz", "hxyd", "bzbs", "yybj",
	"sbys", "scxs", "bfwg", "zswg", "qzsd", "xmsz", "hzjhs", "gnxx", "zxzq", "ypyy", "slsx", "qzmz",
	"tld", "tzst", "sjsk", "wtkm", "sqdd", "MYNS", "MYLX", "MYBF", "MYZS", "bmyj", "xyhq", "hts",
	"tz_xz", "lxzq", "ajstg", "ysfxj", "wdbrz", "jsyx", "gctj", "askd", "lxyz", "jgz_dmz", "lhq_bnz", "wd_clsz", "xm_rlz",
	"xyjf", "qqsh_extra_pending", "tszs", "tjzs", "ryzs", "lxxs", "kfzs_sel", "kfzs_skill_id", "zmbp", "txdh"]

static func reset_action_states(actor: Dictionary, units: Array) -> void:
	for uv in units:
		if uv is Dictionary:
			for k87 in ACTION_STATE_KEYS:
				(uv as Dictionary).erase(k87)
	if not actor.is_empty():
		for k87 in ACTION_STATE_KEYS:
			actor.erase(k87)


## Round 89：每段开头重置（原版 War_Fight_Sub 124668-124775 在 `WAR.ACT <= fightnum` 循环头清空；124776 CleanWarMap(4,0)）。
##   引擎此前只在行动结束重置 → 多段连击时行动态会跨段残留。
##   dqbf（刀气迸发）只在「下一段开头」清空、行动结束不清，以便时间轴循环消费（src: 173419/173451）。
##   引擎自建键（招式菜单选值 tszs/tjzs/ryzs、流血新挂 lxxs、琴棋书画余韵 qqsh_extra_pending）不在原版每段重置块内，
##   且由场景在出招前写入 → 不纳入段重置。
const SEGMENT_RESET_KEYS := ["ws", "bj", "qqsh4", "qqsh3", "qqsh1", "wxiz", "bpqf", "nqbz", "khbx", "rylz",
	"hwpz", "qsq", "yyld", "yydl", "ysssb", "asgj", "rjdg", "ydpq", "chkp", "qdmz", "hxyd", "bzbs", "yybj",
	"sbys", "scxs", "bfwg", "zswg", "qzsd", "xmsz", "hzjhs", "gnxx", "zxzq", "ypyy", "slsx", "qzmz",
	"tld", "tzst", "sjsk", "wtkm", "sqdd", "MYNS", "MYLX", "MYBF", "MYZS", "bmyj", "xyhq", "hts",
	"tz_xz", "lxzq", "ajstg", "ysfxj", "wdbrz", "jsyx", "gctj", "askd", "lxyz", "jgz_dmz", "lhq_bnz", "wd_clsz", "xm_rlz", "dqbf", "txdh"]

static func reset_segment_states(actor: Dictionary, units: Array) -> void:
	for uv in units:
		if uv is Dictionary:
			for k89 in SEGMENT_RESET_KEYS:
				(uv as Dictionary).erase(k89)
	if not actor.is_empty():
		for k89 in SEGMENT_RESET_KEYS:
			actor.erase(k89)


## 行动结束被动回复（src: dream_v2_zh.lua:159572-159761）
##   · 罗汉伏魔功 96（习得即可）：按已损生命×10%（主运 20%）回复生命；
##   · 九阳神功 106（习得 + 阳性/标准6）：按已损内力×15%（主运 25%）回复内力，JY.Person["九阳"]==2 再 +5%；
##   · 混元功 90 / 混元无极功 177：体力 +6、受伤 -(5+截断(受伤/10))，主运或 ID185 再回内力 300。
static func xajh_enhanced(u: Dictionary, base: Dictionary) -> bool:
	return match_id(_unit_pid(u), 73, base) or (match_id(_unit_pid(u), 35, base) and passive_person_kf(u, 38))

static func apply_end_action_passives(u: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var events: Array[String] = []
	var delta: Dictionary = {"hp": 0, "mp": 0, "stamina": 0, "hurt": 0}
	if u.is_empty() or not bool(u.get("alive", false)):
		return {"events": events, "delta": delta}
	var hp: int = int(u.get("hp", 0))
	if hp <= 0:
		return {"events": events, "delta": delta}
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var pid: int = _unit_pid(u)
	if match_id(pid, 188, base): u.erase("pczt") # 160844–160852
	if int(u.get("xajh", 0)) == 1:
		u["atb"] = float(u.get("atb", 0)) + (200.0 if xajh_enhanced(u, base) else 100.0) # 160351–160372
	u.erase("jjjp") # 160501–160506。五意尽失在受影响者本轮行动结束时清除。
	# Round 83：一震七伤 WLQQ==6 行动结束清除（ID600 回落到 1；src: 136893-136904）
	if int(u.get("wlqq", 0)) == 6:
		if match_id(pid, 600, base):
			u["wlqq"] = 1
		else:
			u.erase("wlqq")
	# Round 64：浩然紫气 YYZQ 行动结束时先清除，再重新判定（src: 160307-160312）
	if u.has("yyzq"):
		u.erase("yyzq")
	# Round 68：killperson 行动结束清除（对应原版 WarMain 159524-159530）
	if u.has("killperson"):
		u.erase("killperson")
	# Round 69：刺目 KHCM==2 行动结束恢复（src: 160649-160658）
	var rp_kh_end: Dictionary = _raw_props(u)
	if int(u.get("khcm", 0)) == 2 or int(rp_kh_end.get("khcm", 0)) == 2:
		u.erase("khcm")
		if rp_kh_end.has("khcm") and int(rp_kh_end.get("khcm", 0)) == 2:
			rp_kh_end["khcm"] = 0
		events.append("盲目状态恢复")
	# Round 66：四象掌法 攻击后状态清理（src: 136798-136820）
	if u.has("sxzf") or u.has("sxqf") or u.has("sxjy") or u.has("sxlj"):
		var sz_v66: Variant = u.get("sxzf", null)
		if sz_v66 is Array and (sz_v66 as Array).size() == 4 and int(u.get("sxlj", 0)) != 0 \
				and int(u.get("rage", 0)) < RAGE_MAX:
			u["sxzf"] = []
		u.erase("sxqf")
		u.erase("sxjy")
		u.erase("sxlj")
	# Round 58：天罗地网 141 柔网势 TLRW 在自身行动结束时清除（src: 160936-160939）
	if u.has("tlrw"):
		u.erase("tlrw")
	# Round 60：87 回眸 美人三招 MRSZ 行动结束 -1（src: 160422-160432）
	if match_id(pid, 87, base) and u.has("mrsz"):
		var mz_dec: int = int(u.get("mrsz", 0)) - 1
		if mz_dec < 1:
			u.erase("mrsz")
		else:
			u["mrsz"] = mz_dec
	var max_hp: int = int(u.get("max_hp", hp))
	var hp_mult: int = maxi(1, int(u.get("hp_mult", 1)))

	# 罗汉伏魔功（159572-159594）
	if passive_person_kf(u, 96):
		var missing: int = int(float(max_hp - hp) / float(hp_mult))
		var rate: float = 0.2 if passive_curr_ng(u, 96, base) else 0.1
		var gain: int = int(float(missing) * rate)
		if gain > 0:
			var nh: int = mini(max_hp, hp + gain)
			u["hp"] = nh
			delta["hp"] = int(u["hp"]) - hp
			events.append("罗汉伏魔功恢复生命")
			hp = nh

	# 九阳神功（159641-159670）
	if passive_person_kf(u, 106) and passive_true_nl(u, 1, base):
		var mp: int = int(u.get("mp", 0))
		var mp_max: int = int(u.get("mp_max", mp))
		var extra: float = 0.05 if int(_raw_props(u).get("九阳", 0)) == 2 else 0.0
		var rate2: float = (0.25 if passive_curr_ng(u, 106, base) else 0.15) + extra
		var gain_mp: int = int(float(mp_max - mp) * rate2)
		if gain_mp > 0:
			var nm: int = clampi(mp + gain_mp, 0, mp_max)
			u["mp"] = nm
			delta["mp"] = int(u["mp"]) - mp
			events.append("九阳神功回复内力")

	# 混元功 / 混元无极功（159727-159761）
	if passive_person_kf(u, 90) or passive_person_kf(u, 177):
		var st_before: int = int(u.get("stamina", 0))
		u["stamina"] = clampi(st_before + 6, 0, 100)
		delta["stamina"] = int(u["stamina"]) - st_before
		var hurt_before: int = int(u.get("hurt_deg", 0))
		var cut: int = 5 + int(float(hurt_before) / 10.0)
		var nh2: int = maxi(0, hurt_before - cut)
		u["hurt_deg"] = nh2
		delta["hurt"] = nh2 - hurt_before
		if passive_curr_ng(u, 90, base) or passive_curr_ng(u, 177, base) or match_id(pid, 185, base):
			var mp2: int = int(u.get("mp", 0))
			var mm2: int = int(u.get("mp_max", mp2))
			var nm2: int = clampi(mp2 + 300, 0, mm2)
			u["mp"] = nm2
			delta["mp"] = int(delta.get("mp", 0)) + (nm2 - mp2)
		events.append("混元功回体疗伤")
	# src: dream_v2_zh.lua:159762-159772（::label_214::）：独立于混元功 90/177，RogueID(pid, 12) 额外回 体力5 / 内力150 / 生命60。
	if _rogue_id(u, base, 12):
		var st_r12: int = int(u.get("stamina", 0))
		u["stamina"] = clampi(st_r12 + 5, 0, 100)
		delta["stamina"] = int(delta.get("stamina", 0)) + int(u["stamina"]) - st_r12
		var mp_r12: int = int(u.get("mp", 0))
		var mm_r12: int = int(u.get("mp_max", mp_r12))
		u["mp"] = clampi(mp_r12 + 150, 0, mm_r12)
		delta["mp"] = int(delta.get("mp", 0)) + int(u["mp"]) - mp_r12
		var hp_r12: int = int(u.get("hp", 0))
		var hm_r12: int = int(u.get("max_hp", hp_r12))
		u["hp"] = clampi(hp_r12 + 60, 0, hm_r12)
		delta["hp"] = int(delta.get("hp", 0)) + int(u["hp"]) - hp_r12
		events.append("天人化生回体疗伤")
	# 蛤蟆功蓄力连动回气：HMGXL 标记消费并回气 +300（src: 159853-159859）
	var status_rules: GDScript = load("res://scripts/battle/battle_rules.gd")
	TalentStatus.end_action(u, base, delta, events, status_rules)
	TalentStatus.extra_end_action(u, base, delta, events, opts, status_rules)
	TalentStatus.defense_rest_end(u, base, delta, events, opts, status_rules)
	if bool(u.get("flhs1", false)):
		if match_zj(pid, base):
			var prior_atb := float(u.get("atb", 0.0))
			u["atb"] = prior_atb + 500.0
			delta["atb"] = int(delta.get("atb", 0)) + 500
			events.append("其疾如风")
		u.erase("flhs1")
	if match_id(pid, 679, base):
		var shadows := int(u.get("lxjq", 0))
		var used := int(u.get("jyrf", 0))
		if used > 0 or shadows > 3:
			var gain := 100 + used * 50 if used > 0 else int((100 + shadows * 50) / 2)
			u["atb"] = float(u.get("atb", 0.0)) + gain
			delta["atb"] = int(delta.get("atb", 0)) + gain
			u.erase("jyrf")
			events.append("螺旋九影回气")
	if match_id(pid, 29, base) and int(u.get("kfrf", 0)) == 1:
		u["atb"] = float(u.get("atb", 0.0)) + 300.0
		delta["atb"] = int(delta.get("atb", 0)) + 300
		u.erase("kfrf")
		events.append("狂风骤雨回气")
	if u.has("hdwl"):
		u["hdwl"] = mini(5, int(u.hdwl) + 1)
	u.erase("six_count")
	u.erase("six_pending")
	if int(u.get("hmgxl", 0)) == 1:
		u["hmgxl"] = 0
		var hmg_atb_b: float = float(u.get("atb", 0.0))
		u["atb"] = clampf(hmg_atb_b + 300.0, -500.0, 1000.0)
		delta["atb"] = int(delta.get("atb", 0)) + int(round(float(u["atb"]) - hmg_atb_b))
		events.append("蛤蟆余威")
	# 紫霞神功 89 · 浩然紫气：行动结束按几率回气（src: 160314-160349）
	if passive_person_kf(u, 89):
		var hrzq_chance: int = 60
		var hrzq_gain: int = 100
		if passive_curr_ng(u, 89, base):
			hrzq_chance += 15
			hrzq_gain += 100
			if passive_person_kf(u, 105):
				hrzq_chance += 25
		elif passive_person_kf(u, 105):
			hrzq_chance += 15
			hrzq_gain += 50
		var hrzq_roll: int = int(opts.get("hrzq_roll100", -1))
		if hrzq_roll < 1 or hrzq_roll > 100:
			hrzq_roll = randi_range(1, 100)
		if hrzq_roll <= hrzq_chance:
			u["yyzq"] = 1
			var atb_b: float = float(u.get("atb", 0.0))
			u["atb"] = clampf(atb_b + float(hrzq_gain), -500.0, 1000.0)
			delta["atb"] = int(round(float(u["atb"]) - atb_b))
			events.append("浩然紫气")
	# 神行百变 138 行动结束：神行闪避 SXSB 递减并清空百变幻行 BBHX（161398-161423）
	if passive_curr_qg(u, 138, base):
		if u.has("sxsb"):
			var sv: int = int(u["sxsb"])
			sv -= 15 if sv >= 25 else 10
			if sv <= 5:
				sv = 5
			u["sxsb"] = sv
		if u.has("bbhx"):
			u.erase("bbhx")
	# 觉醒62 / 龙象之力 行动结束自动蓄力（src: 160668-160693）
	var auto_actup: bool = false
	if match_id_awakened(pid, 62, 1, base, _personal_awakening(u)):
		var a62_roll: int = int(opts.get("awk62_roll10", -1))
		if a62_roll < 1 or a62_roll > 10:
			a62_roll = randi_range(1, 10)
		if a62_roll < 6:
			auto_actup = true
			events.append("觉醒62·蓄力")
	if not auto_actup and passive_curr_ng(u, 103, base):
		var lx_auto: int = maxi(0, int(u.get("lxcs", 0)))
		if lx_auto > 0:
			var lx_roll: int = int(opts.get("lxcs_auto_roll25", -1))
			if lx_roll < 1 or lx_roll > 25:
				lx_roll = randi_range(1, 25)
			if lx_roll <= lx_auto:
				auto_actup = true
				events.append("龙象蓄力")
	if auto_actup:
		u["actup"] = 2
		u["defending"] = true
	# 千手如来掌：ID149 且 QSRL>4 时行动结束回气 +200（src: 160266-160281）
	if match_id(pid, 149, base) and int(u.get("qsrl", 0)) > 4:
		var qs_atb_b: float = float(u.get("atb", 0.0))
		u["atb"] = clampf(qs_atb_b + 200.0, -500.0, 1000.0)
		delta["atb"] = int(delta.get("atb", 0)) + int(round(float(u["atb"]) - qs_atb_b))
		events.append("千手如来·回气")
	if int(u.get("zfly", 0)) == 2:
		u["zfly"] = 1
	else:
		u.erase("zfly")
	if int(u.get("lyht", 0)) == 2:
		u["lyht"] = 1
	else:
		u.erase("lyht")
	# 太极·起势持续计数递减（src: 160747-160753）
	if u.has("taiji"):
		var tj_left: int = int(u.get("taiji", 0)) - 1
		if tj_left <= 0:
			u.erase("taiji")
		else:
			u["taiji"] = tj_left
	# 飞天神行 140：行动结束回气 +200（src: 160183-160188）
	if passive_curr_qg(u, 140, base):
		var ft_atb_b: float = float(u.get("atb", 0.0))
		u["atb"] = clampf(ft_atb_b + 200.0, -500.0, 1000.0)
		delta["atb"] = int(delta.get("atb", 0)) + int(round(float(u["atb"]) - ft_atb_b))
		events.append("飞天神行·回气")
	# Round 64：狂风快剑 / 四象步法 KFKJ 行动结束回气 +100（src: 159963-159974 / 160198-160209）
	if int(u.get("kfkj", 0)) == 1 and (match_id(pid, 142, base) or passive_person_kf(u, 140)):
		u.erase("kfkj")
		var kf_atb_b: float = float(u.get("atb", 0.0))
		u["atb"] = clampf(kf_atb_b + 100.0, -500.0, 1000.0)
		delta["atb"] = int(delta.get("atb", 0)) + int(round(float(u["atb"]) - kf_atb_b))
		events.append("四象步法·回气" if passive_person_kf(u, 140) else "狂风快剑·回气")
	# Round 74：626 八臂神剑 BBSJ 行动结束回气 += BBSJ×50，>5 重置为 1（src: 160125-160141）
	if match_id(pid, 626, base) and int(u.get("bbsj", 0)) > 0:
		var bbsj_n74: int = int(u.get("bbsj", 0))
		var bbsj_atb_b: float = float(u.get("atb", 0.0))
		u["atb"] = clampf(bbsj_atb_b + float(bbsj_n74 * 50), -500.0, 1000.0)
		delta["atb"] = int(delta.get("atb", 0)) + int(round(float(u["atb"]) - bbsj_atb_b))
		if bbsj_n74 > 5:
			u["bbsj"] = 1
		events.append("八臂神剑·回气")
	# 160143–160154。暴怒攻击可以多段，意气用事只在行动结束结算一次。
	if match_id(pid, 159, base) and int(u.get("yqys", 0)) == 1:
		u.erase("yqys")
		u["atb"] = float(u.get("atb", 0.0)) - 200.0
		delta["atb"] = int(delta.get("atb", 0)) - 200
		events.append("意气用事·回气降低")
	# Round 74：ID27 天人化生·其疾如风 DFRF 行动结束回气 +400（src: 160569-160581）
	if match_id(pid, 27, base) and int(u.get("dfrf", 0)) == 1:
		u.erase("dfrf")
		var dfrf_atb_b: float = float(u.get("atb", 0.0))
		u["atb"] = clampf(dfrf_atb_b + 400.0, -500.0, 1000.0)
		delta["atb"] = int(delta.get("atb", 0)) + int(round(float(u["atb"]) - dfrf_atb_b))
		events.append("天人化生·其疾如风·回气")
	# 瞬息千里 142：千里一瞬（src: 160904-160934）
	if passive_curr_qg(u, 142, base) and int(opts.get("dzxy", 0)) == 0:
		var rp_ql: Dictionary = _raw_props(u)
		var sz_ql: int = clampi(int(float(int(rp_ql.get("实战", 0))) / 20.0), 0, 35)
		var ts_ql: int = int(base.get("天书数量", 0))
		var roll_ql: int = int(opts.get("qianli_roll100", -1))
		if roll_ql < 1 or roll_ql > 100:
			roll_ql = randi_range(1, 100)
		if passive_jlsd(u, 0, 40 + sz_ql + ts_ql, base, roll_ql):
			var add_ql: int = 25 + int(opts.get("qianli_rnd5", randi_range(1, 5)))
			var rb_ql: int = int(u.get("rage", 0))
			u["rage"] = clampi(rb_ql + add_ql, 0, RAGE_MAX)
			delta["rage"] = int(u["rage"]) - rb_ql
			if int(u["rage"]) >= RAGE_MAX:
				if int(u.get("seal_deg", 0)) > 0:
					u["seal_deg"] = 0
				events.append("千里一瞬·怒气爆发")
			else:
				events.append("千里一瞬")
	# Round 41：北斗回气 BDRF（159944-159961）与葵花魅影 KHMY（160234-160264）
	if bool(u.get("bdrf", false)) and _pid_in_list(pid, [129,125,67], base):
		u.erase("bdrf")
		var atb_bd: float = float(u.get("atb", 0.0))
		u["atb"] = clampf(atb_bd + 200.0, -500.0, 1000.0)
		delta["atb"] = int(delta.get("atb", 0)) + int(round(float(u["atb"]) - atb_bd))
	if bool(u.get("bxfj", false)):
		u.erase("bxfj")
		var kh_add: int = int(u.get("khmy", 0)) + 5
		var kh_cap: int = 15 if pid == 27 else 10
		u["khmy"] = mini(kh_cap, kh_add)
	return {"events": events, "delta": delta}

## 使用攻击武功/出手时的内功被动：
##   · 小无幻真 XWHZ（129289-129307）：主运小无相功 98 记录本场使用过的不同武功 id，每多一种 xwhz_count+1（上限 30）；
##   · 龙象之力 LXCS 生成（126226-126293）：习得龙象般若功 103（PersonKF 103）时按 内功加力/已有层数随机/主运30%/觉醒62 触发，
##     触发后按 ZDDH/ACTZ 分支决定是否 +2 层（上限 10；2 层时置 slsx=2）。
## opts: base, actz_override(默认1), lxcs_ngjl(默认 actor.war_ngjl), lxcs_zddh(默认 actor.zddh),
##       lxcs_roll10/lxcs_roll20（确定性测试）
## 返回 {"gained", "xwhz_count", "lxcs_gained", "lxcs", "skill_id", "events"}。
static func apply_passive_on_skill_use(actor: Dictionary, skill_id: int, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {
		"gained": false, "xwhz_count": int(actor.get("xwhz_count", 0)),
		"lxcs_gained": false, "lxcs": int(actor.get("lxcs", 0)),
		"qsrl_gained": false, "qsrl": int(actor.get("qsrl", 0)),
		"skill_id": skill_id, "events": [],
	}
	if actor.is_empty():
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var events: Array[String] = []
	# 1) 小无幻真（需要有效武功 id）
	if skill_id > 0 and passive_curr_ng(actor, 98, base):
		var ids_v: Variant = actor.get("xwhz_ids", null)
		var ids: Array = ids_v as Array if ids_v is Array else []
		if not ids.has(skill_id):
			ids.append(skill_id)
			actor["xwhz_ids"] = ids
			var cnt: int = mini(30, ids.size())
			actor["xwhz_count"] = cnt
			out["gained"] = true
			out["xwhz_count"] = cnt
			events.append("小无幻真:%d" % cnt)
	# 2) 龙象之力 LXCS 生成（126226-126293）
	var cur_lx: int = maxi(0, int(actor.get("lxcs", 0)))
	var pid_lx: int = _unit_pid(actor)
	var ngjl_lx: int = int(opts.get("lxcs_ngjl", actor.get("war_ngjl", 0)))
	var actz_lx: int = int(opts.get("actz_override", actor.get("actz", 1)))
	var trigger_lx: bool = false
	if ngjl_lx == 103:
		trigger_lx = true
	elif cur_lx > 0:
		var r20: int = int(opts.get("lxcs_roll20", randi_range(1, 20)))
		if r20 < cur_lx:
			trigger_lx = true
	if not trigger_lx and passive_curr_ng(actor, 103, base):
		var r10: int = int(opts.get("lxcs_roll10", randi_range(1, 10)))
		if r10 < 4:
			trigger_lx = true
	if not trigger_lx and match_id_awakened(pid_lx, 62, 1, base, _personal_awakening(actor)):
		trigger_lx = true
	if trigger_lx:
		out["ang_add"] = 1000
		var zddh_lx: int = int(opts.get("lxcs_zddh", actor.get("zddh", 0)))
		var in_team_lx: bool = bool(actor.get("is_party", String(actor.get("team", "")) == "ally"))
		var no_stack: bool = (zddh_lx == 262 or zddh_lx == 259) and not in_team_lx
		if no_stack:
			events.append("龙象之力")
		elif cur_lx > 0 and actz_lx == 1 and not passive_curr_ng(actor, 103, base):
			events.append("龙象之力")
		else:
			var nv: int = mini(10, cur_lx + 2)
			actor["lxcs"] = nv
			out["lxcs_gained"] = true
			out["lxcs"] = nv
			events.append("龙象之力·%d龙%d象" % [nv, nv])
			if nv == 2:
				actor["slsx"] = 2
	# 3) 千手如来掌（ID149 使用武功24；src: 126178-126224）
	if skill_id == 24 and match_id(pid_lx, 149, base):
		var roll_z: int = int(opts.get("qsrl_roll100", -1))
		if passive_jlsd(actor, 20, 70, base, roll_z):
			var nv_z: int = mini(6, maxi(0, int(actor.get("qsrl", 0))) + 1)
			actor["qsrl"] = nv_z
			out["qsrl_gained"] = true
			out["qsrl"] = nv_z
			# Lua 126163–126224：只有本段成功发动且新层数大于一才加气攻。
			if nv_z > 1:
				out["ang_add"] = int(out.get("ang_add", 0)) + 800
			out["palm_title"] = ["一掌变二掌","二掌变四掌","四掌变八掌","八掌变十六掌","十六掌变三十二掌","千手如来掌"][nv_z-1]
			events.append("千手如来掌:%d" % nv_z)
	out["events"] = events
	return out

## 运行任意轻功即可无视 ZOC 限制移动（数据说明 62982；主运轻功>0 或 标准10 天赋轻功>0）
static func qinggong_ignores_zoc(u: Dictionary, base: Dictionary = {}) -> bool:
	if u.is_empty():
		return false
	var rp: Dictionary = _raw_props(u)
	var main_qg: int = int(rp.get("主运轻功", u.get("curr_qg", 0))) if rp.has("主运轻功") else int(u.get("curr_qg", 0))
	if main_qg > 0:
		return true
	if match_bz(_unit_pid(u), 10, base):
		var tf_qg: int = int(rp.get("天赋轻功", u.get("tf_qg", 0)))
		if tf_qg > 0:
			return true
	return false

## ZOC 判定：目标格四正交邻格若有不同阵营存活敌人，则进入后不可继续前进（src: 168382-168416）
static func zoc_cell_blocked(cell: Vector2i, mover_team: String, units: Array, ignore_zoc: bool = false) -> bool:
	if ignore_zoc:
		return false
	for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1)]:
		var adj: Vector2i = cell + d
		for u_v in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			if not bool(u.get("alive", false)):
				continue
			if String(u.get("team", "")) == mover_team:
				continue
			var ucell: Vector2i = u.get("cell", Vector2i(-99, -99))
			if ucell == adj:
				return true
	return false

## 天罗地网 141 · 天网恢恢·疏而不漏：攻击时强制命中（src: 129415-129439 / 122224）
##   主运/天赋轻功 141：队伍 JLSD(0,45+SZadd)；非队伍先 JLSD(0,45+SZadd)，未成再 JLSD(0,25+SZadd)
##   SZadd = limitX(截断(实战/20), 0, 35)。
static func passive_tianluo_force_hit(a: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> bool:
	if a.is_empty() or not passive_curr_qg(a, 141, base):
		return false
	var rp: Dictionary = _raw_props(a)
	var szadd: int = clampi(int(float(int(rp.get("实战", 0))) / 20.0), 0, 35)
	var in_team: bool = bool(a.get("is_party", String(a.get("team", "")) == "ally"))
	var r1: int = int(opts.get("force_hit_roll1_100", -1))
	if r1 < 1 or r1 > 100:
		r1 = randi_range(1, 100)
	var r2: int = int(opts.get("force_hit_roll2_100", -1))
	if r2 < 1 or r2 > 100:
		r2 = randi_range(1, 100)
	if passive_jlsd(a, 0, 45 + szadd, base, r1):
		if in_team:
			return true
	if passive_jlsd(a, 0, 25 + szadd, base, r2):
		if not in_team:
			return true
	return false

## 轻功移动格数加成（描述：138 神行百变 +2 / 139 凌波微步 +1 / 140 飞天神行 +1 / 141 天罗地网 +1 /
## 142 瞬息千里 +2 / 143 梯云纵横 +2；提升需下回合生效）
static func qinggong_move_bonus(qg_id: int) -> int:
	match qg_id:
		138, 142, 143:
			return 2
		139, 140, 141:
			return 1
		_:
			return 0

## 行动开始时把上回合运行的轻功移动加成转为本回合生效值（返回生效值）
static func apply_pending_move_bonus(u: Dictionary) -> int:
	if u.is_empty():
		return 0
	if u.has("qg_move_bonus_pending"):
		var v: int = maxi(0, int(u.get("qg_move_bonus_pending", 0)))
		u.erase("qg_move_bonus_pending")
		u["move_bonus_active"] = v
		return v
	return maxi(0, int(u.get("move_bonus_active", 0)))

## 天罗地网 141 · 柔网势 TLRW（src: dream_v2_zh.lua:106653-106739）
## 攻方主运/天赋轻功 141 命中后按 roll 叠层：<=50→1；51..70→2；71..90→3；>90→10（1..3 只升不降）；
## 暴怒时 roll 改为 10..105（random(10,105)）。目标每行动结束清除（160936-160939），
## 移动步数 -TLRW（190501-190503）。opts: base, tlrw_roll100, dzxy, ldjx, raging
static func apply_tianluo_rouwang(actor: Dictionary, target: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"changed": false, "level": int(target.get("tlrw", 0)), "event": ""}
	if actor.is_empty() or target.is_empty():
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	if not passive_curr_qg(actor, 141, base):
		return out
	if String(actor.get("team", "")) == String(target.get("team", "")):
		return out
	if int(opts.get("dzxy", actor.get("dzxy", 0))) == 1 or int(opts.get("ldjx", actor.get("ldjx", 0))) == 1:
		return out
	var roll: int = int(opts.get("tlrw_roll100", -1))
	if roll < 1 or roll > 105:
		if int(actor.get("rage", 0)) >= RAGE_MAX or bool(opts.get("raging", false)):
			roll = randi_range(10, 105)
		else:
			roll = randi_range(1, 100)
	var cur: int = int(target.get("tlrw", 0))
	var new_lv: int = cur
	var event: String = ""
	if roll <= 50:
		if cur < 1:
			new_lv = 1
	elif roll <= 70:
		if cur < 2:
			new_lv = 2
			event = "柔网势二"
	elif roll <= 90:
		if cur < 3:
			new_lv = 3
			event = "柔网势三"
	else:
		new_lv = 10
		event = "柔网势十"
	if new_lv == cur and event.is_empty():
		return out
	target["tlrw"] = new_lv
	out["changed"] = true
	out["level"] = new_lv
	out["event"] = event
	return out

## WarCalSetp 的 JSYD：ID126 或（主运 140 且 140 到极）时为 false，此时不受 TLRW 减速（src: 189524-189535）
static func move_step_jsyd(u: Dictionary, base: Dictionary = {}) -> bool:
	var pid: int = _unit_pid(u)
	if match_id(pid, 126, base):
		return false
	if passive_curr_qg(u, 140, base) and passive_person_kf(u, 140, 1):
		return false
	return true

## WarCalSetp 末段移动步数修正：上限 10；JSYD 时减去 TLRW（src: 190497-190508）
static func apply_move_step_mods(u: Dictionary, step: int, base: Dictionary = {}) -> int:
	var st: int = mini(10, step)
	if move_step_jsyd(u, base):
		var tlr: int = int(u.get("tlrw", 0))
		if tlr != 0:
			st = clampi(st - tlr, 0, 10)
	return st

## 纯阳无极功 104 主运：封穴施加跳过（src: 111291-111293 -> 111331-111334）
## Round 58：ID60 逆运筋脉 tmp1000=1 且已觉醒 60（随心所欲）时封穴跳过（src: 111294-111301）
## Round 59：补 SXMFX/ZMSZ 免疫，以及 ZDDH==215 + 天书≥10 + 主角调和（内力性质==2）免疫（src: 111303-111322）
## opts: warid(int), hero_mp_type(int)（战斗场景传入；规则层也可直接传）
static func passive_inflict_seal_mult(d: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> float:
	if passive_curr_ng(d, 104, base):
		return 0.0
	var pid: int = _unit_pid(d)
	if int(d.get("tmp1000", 0)) == 1 and match_id_awakened(pid, 60, 1, base, _personal_awakening(d)):
		return 0.0
	if _unit_flag(d, "SXMFX") or _unit_flag(d, "ZMSZ"):
		return 0.0
	var warid_s: int = int(opts.get("warid", base.get("warid", -1)))
	var hero_nl_s: int = int(opts.get("hero_mp_type", base.get("主角内力性质", -1)))
	if warid_s == 215 and int(base.get("天书数量", 0)) >= 10 and hero_nl_s == 2:
		return 0.0
	return 1.0

## JLSD(s1, s2, dw, gl)（src: dream_v2_zh.lua:5081-5113）：gl<0 等价 nil（20 且不计 ID49 加成）
static func passive_jlsd_gl(u: Dictionary, s1: int, s2: int, gl: int = 20, base: Dictionary = {}, roll_override: int = -1) -> bool:
	var roll: int = roll_override if roll_override >= 1 and roll_override <= 100 else randi_range(1, 100)
	var jc: int = 0
	if gl == -1:
		gl = 20
		jc = 0
	elif match_id(_unit_pid(u), 49, base):
		jc = 10
		if _unit_aux_id(u) == 200:
			jc += 5
	var in_team_u: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
	if in_team_u:
		return s1 < roll and roll <= s2 + jc
	return s1 - gl < roll and roll < s2 + 10 + jc

## InArray_id(value, list) 单机口径：value==0 且 base.畅想>0 时按畅想值判断
static func _pid_in_list(pid: int, ids: Array, base: Dictionary = {}) -> bool:
	var v: int = pid
	if v == 0 and int(base.get("畅想", -1)) > 0:
		v = int(base.get("畅想", -1))
	if v == 615:
		for pair in CLDY_PAIRS:
			if int(base.get("畅想", -1)) == pair[0]:
				v = pair[1]
				break
	return ids.has(v)

## THLY(id)（src: 49481-49490）：武功1..12 中属于 {12, 38, 150} 的数量 - 1
static func _thly_count(u: Dictionary) -> int:
	var rp: Dictionary = _raw_props(u)
	var n: int = -1
	var has_slots: bool = rp.has("武功1") or rp.has("武功2")
	if has_slots:
		for i in range(1, 13):
			var kf: int = int(rp.get("武功%d" % i, 0))
			if kf == 12 or kf == 38 or kf == 150:
				n += 1
		return n
	var sl_v: Variant = u.get("skills_list", null)
	if sl_v is Array:
		for sk_v in (sl_v as Array):
			if not (sk_v is Dictionary):
				continue
			var sid: int = int((sk_v as Dictionary).get("id", 0))
			if sid == 12 or sid == 38 or sid == 150:
				n += 1
	return n

## 技能附带异常状态（冰封/灼烧/流血）施加（src: 111794-113292）
## 冰封系数为1与人物附冰共用 BFWG。伤害超过30且随机1至5时，以截断(伤害/10)为基础，防具63/329减半并限制上限75/50。
##   主运90/177（或ID185+习得90）JLSD(30,80) 半减；习得99 ×0.7；习得177 ×0.85；丹药 SS .3/TW .5/TQ .7/XH·TX·HY .5；
##   守方ID102非暴怒 ×0.5；攻方ID102暴怒 ×1.3。
## 灼烧系数==1：伤害>30 时 70%（math.random(10)<7）→ 按伤害档 1..40，守方队伍 ×1.3，上限40；
##   防具62 半减；主运90/177 同上半减；习得177 ×0.85；丹药 SS .3/TW .5/JH .7；ID102 同上；最终上限 50。
## 流血（Round 57，src: 111794-112219）：门槛链 + 抗性/范围内上限/丹药倍率（drug_bleed_mult），
##   ID150 一剑无血改为等量追加伤害（不入 LXZT）。
## opts: base, ice_roll10, burn_roll10, ice_rnd5, burn_rnd2, jlsd_override,
##       bleed_jlsd_roll100, bleed_roll10, bleed_rnd10, bleed_range_roll10, weakspot_tier,
##       wglx, rjdg, askd, gctj, tld, cmdf, tzst, xyhq, jjjp, weapon_forge_type3, att_lqz, def_lqz
static func qixin_haitang(a: Dictionary, units: Array, base: Dictionary) -> int:
	# 131798–131819、138599–138619。每出招段一次，不限攻击范围。
	if not match_id(_unit_pid(a),2,base): return 0
	var count := 0
	for d in units:
		if not bool(d.get("alive",false)) or d.get("team") == a.get("team"): continue
		if match_id_awakened(_unit_pid(d),53,1,base,_personal_awakening(d)): continue
		d["poison_deg"] = mini(100,int(d.get("poison_deg",0))+20)
		count += 1
	return count

static func apply_skill_statuses(a: Dictionary, d: Dictionary, skill: Dictionary, dmg: int, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ice_added": 0, "burn_added": 0, "bleed_added": 0, "bleed_eligible": false,
		"damage_add": 0, "ice_events": [], "burn_events": [], "bleed_events": []}
	if a.is_empty() or d.is_empty() or skill.is_empty():
		return out
	if not is_enemy_hit(a, d, opts):
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var rp_d: Dictionary = _raw_props(d)
	var rp_a: Dictionary = _raw_props(a)
	var d_pid: int = _unit_pid(d)
	var a_pid: int = _unit_pid(a)
	var in_team_d: bool = bool(d.get("is_party", String(d.get("team", "")) == "ally"))
	var armor: int = int(rp_d.get("防具", d.get("armor", -1)))
	var m90: bool = passive_curr_ng(d, 90, base) or passive_curr_ng(d, 177, base) 		or (match_id(d_pid, 185, base) and passive_person_kf(d, 90))
	var jl_roll: int = int(opts.get("jlsd_override", -1))
	var skill_id: int = int(skill.get("id", 0))
	# 110260–110282。软猬甲反毒独立于30点伤害门槛，Rnd(9) = 0..8。
	if armor == 58 and match_id_awakened(d_pid, 56, 1, base, _personal_awakening(d)):
		var old_poison := int(a.get("poison_deg", 0))
		a["poison_deg"] = mini(100, old_poison + 15 + int(opts.get("ruanwei_rnd9", rnd(9))))
		out["ruanwei_poison"] = int(a.poison_deg) - old_poison
	# 110569–110639、58339。三分剑术和柔云剑法的额外耗体。
	if not match_id(d_pid,89,base) and ((skill_id == 29 and match_id(a_pid,74,base)) or (skill_id == 36 and match_id(a_pid,80,base))):
		var resistant := _pid_in_list(d_pid,[5,27,114,596,624,679,680],base)
		var amount := (3 if resistant else 6) if skill_id == 29 else (5 if resistant else 10)
		amount += int(opts.get("blade_stamina_roll",randi_range(1,3 if skill_id == 36 and not resistant else 2)))
		d["stamina"] = maxi(0,int(d.get("stamina",0))-amount)
	if skill_id == 27 and match_id(a_pid, 24, base) and (int(a.get("rage", 0)) == 100 or passive_jlsd(a, 20, 90, base, jl_roll)):
		d["stamina"] = maxi(0, int(d.get("stamina", 0)) - 2 - int(opts.get("songfeng_roll2", randi_range(1, 2))))
	if skill_id == 22 and match_id(a_pid, 627, base) and not _unit_flag(d, "MYNS") and not _unit_flag(d, "SXMNS") and not _unit_flag(d, "ZMSZ"):
		if int(a.get("rage", 0)) > 0 or passive_jlsd(a, 10, 60, base, jl_roll):
			d["hurt_deg"] = mini(100, int(d.get("hurt_deg", 0)) + 15 + int(opts.get("jingang_rnd5", rnd(5))))
	if dmg <= 30: return out
	var weapon: int = int(rp_a.get("武器", a.get("weapon", -1)))
	var offhand: int = int(rp_a.get("副手", a.get("offhand", -1)))
	# 免疫标志（src: 112323-112365 / 112945-112980 / 112808-112824）
	var mybf556: bool = match_id(d_pid, 556, base) and int(rp_d.get("参悟31", 0)) > 0 \
		and int(d.get("asfw", 0)) > 0
	var ice_immune: bool = d_pid == 607 or drug_has(d, "XB") 		or _unit_flag(d, "DrugXB") or _unit_flag(d, "SXMBF") or _unit_flag(d, "ZMSZ") 		or _unit_flag(d, "MYBF") or mybf556 or _rogue_id(a, base, 9)
	var burn_immune: bool = drug_has(d, "XB") or _unit_flag(d, "DrugXB") 		or _unit_flag(d, "SXMBF") or _unit_flag(d, "ZMSZ") or _unit_flag(d, "MYZS") or _rogue_id(a, base, 8)
	var cap_ice: int = 75 if armor == 63 else (50 if armor == 329 else 100)
	var coef_burn: bool = skill_jy_int(skill, "灼烧系数", 0) == 1
	var wxiz_v: int = int(opts.get("wxiz", a.get("wxiz", 0)))
	var wlqq_v: int = int(opts.get("wlqq", a.get("wlqq", 0)))
	var xlqb_v: int = int(opts.get("xlqb", d.get("xlqb", 0)))
	var bfwg_v: int = maxi(int(opts.get("bfwg", a.get("bfwg", 0))), int(skill_jy_int(skill, "冰封系数", 0) == 1))
	var hx_m: int = _hxyd_mult(a, base)
	var qqsh4_v: int = int(opts.get("qqsh4", a.get("qqsh4", 0)))
	# 冰封（系数路径：src 112307 起；额外专属分支：112411-112574 / 112576-112770）
	if not ice_immune and int(d.get("ice_deg", 0)) < 100:
		var ice_total: int = 0
		# Rogue #8 极焰寒冰：攻击附带强制 10 点冰封（src: 112372-112385）
		if _rogue_id(a, base, 8):
			ice_total += 10 * hx_m
			out["ice_events"].append("极焰寒冰")
		# 专属：武器38 → 10+Rnd(3)（112411-112453）
		if weapon == 38:
			var wr: int = int(opts.get("ice_weapon_roll10", randi_range(1, 10)))
			if wr >= 1 and wr < 6:
				ice_total += (10 + int(opts.get("ice_rnd3", randi_range(0, 2)))) * hx_m
				out["ice_events"].append("霜冷剑气")
		# 112460–112527：冰封锻造是独立来源，胡一刀叠刀仅乘这条和武器冰封。
		if weapon_forge_type(a, 1, base.get("forge_list", []), base) > 0 \
				and (a.get("team") == "ally" or (int(base.get("NetBattle", 0)) == 1 and int(base.get("BossRush", 0)) == 0)):
			if _roll10(opts.get("ice_forge_roll10", -1)) < 7:
				ice_total += (12 + int(opts.get("ice_forge_rnd3", rnd(3)))) * hx_m
				out["ice_events"].append("霜冷真气")
		# 专属：武功130 + 武器280 + 副手279 → 15+Rnd(3)（112529-112574）
		if skill_id == 130 and weapon == 280 and offhand == 279:
			var sr: int = int(opts.get("ice_skill130_roll10", randi_range(1, 10)))
			if sr >= 1 and sr < 7:
				ice_total += 15 + int(opts.get("ice_rnd3", randi_range(0, 2)))
				out["ice_events"].append("霜冷真气")
		# 专属：攻方 22/42/498、WXJZ 2/10、WLQQ6、XLQB>2 或 BFWG 触发基础冰封（112576-112770）
		var spec_ice_ok: bool = _pid_in_list(a_pid, [22, 42, 498], base) 			or wxiz_v == 2 or wxiz_v == 10 or wlqq_v == 6 or xlqb_v > 2
		if not spec_ice_ok and bfwg_v > 0:
			var bfwg_roll := _roll10(opts.get("ice_special_broll10", opts.get("ice_roll10", -1)))
			if bfwg_roll < 5 + bfwg_v:
				spec_ice_ok = true
		if spec_ice_ok:
			var sp_amt: int = int(float(dmg) / 10.0)
			if in_team_d and is_wofang(d) and sp_amt < 15:
				sp_amt += int(opts.get("ice_rnd5", randi_range(1, 5)))
			if qqsh4_v == 2:
				sp_amt += 20
			if not match_id_awakened(d_pid, 48, 1, base, _personal_awakening(d)):
				if armor == 63 or armor == 329:
					sp_amt = int(float(sp_amt) * 0.5)
					out["def_ice_guard"] = true
				if m90 and passive_jlsd(d, 30, 80, base, jl_roll):
					sp_amt = int(float(sp_amt) * 0.5)
					out["def_ice_guard"] = true
				if passive_person_kf(d, 99):
					sp_amt = int(float(sp_amt) * 0.7)
				if passive_person_kf(d, 177):
					sp_amt = int(float(sp_amt) * 0.85)
				if drug_has(d, "SS"):
					sp_amt = int(float(sp_amt) * 0.3)
				elif drug_has(d, "TW"):
					sp_amt = int(float(sp_amt) * 0.5)
				elif drug_has(d, "TQ"):
					sp_amt = int(float(sp_amt) * 0.7)
				if match_id(d_pid, 102, base) and int(d.get("rage", 0)) < RAGE_MAX:
					sp_amt = int(float(sp_amt) * 0.5)
				if match_id(a_pid, 102, base) and int(a.get("rage", 0)) >= RAGE_MAX:
					sp_amt = int(float(sp_amt) * 1.3)
			ice_total += sp_amt
		if ice_total > 0:
			var ib: int = int(d.get("ice_deg", 0))
			d["ice_deg"] = clampi(ib + ice_total, 0, cap_ice)
			out["ice_added"] = int(d["ice_deg"]) - ib
	# 112881–112943、113024–113096。毒、炎独立判定，叠刀倍率只取对应人物。
	if a.get("team") == "ally" or (int(base.get("NetBattle", 0)) == 1 and int(base.get("BossRush", 0)) == 0):
		var forge: Array = base.get("forge_list", [])
		if weapon_forge_type(a, 4, forge, base) > 0 and _roll10(opts.get("poison_forge_roll10", -1)) < 8:
			var prev := int(d.get("poison_deg", 0))
			d["poison_deg"] = mini(100, prev + (12 + int(opts.get("poison_forge_roll3", randi_range(1, 3)))) * hx_m)
			out["forge_poison"] = int(d.poison_deg) - prev
		if weapon_forge_type(a, 2, forge, base) > 0 and not _unit_flag(d, "MYZS") and _roll10(opts.get("burn_forge_roll10", -1)) < 7:
			var prev := int(d.get("burn_deg", 0))
			d["burn_deg"] = mini(50, prev + (5 + int(opts.get("burn_forge_rnd3", rnd(3)))) * hx_m)
			out["burn_added"] = int(d.burn_deg) - prev
			out["burn_events"].append("灼热真气")
	# 113098–113155。火系人物、WXJZ 和武功灼烧各有自己的触发条件。
	out["ice_added"] = int(out.get("ice_added", 0)) + TalentAttack.youtanzhi_extra_ice(load("res://scripts/battle/battle_rules.gd"), a, d, cap_ice, opts)
	var burn_need := 0
	if wxiz_v in [3, 10] or wlqq_v == 6:
		burn_need = 11
	elif _pid_in_list(a_pid, [3, 23, 41], base):
		burn_need = 8
	elif coef_burn or int(a.get("zswg", 0)) > 0 or (match_id(a_pid, 574, base) and (bool(d.get("lxzt", false)) or int(d.get("bleed_deg", 0)) > 0)):
		burn_need = 7
	if not burn_immune and int(d.get("burn_deg", 0)) < 50:
		# Rogue #9 焚世冰心：攻击附带强制 5 点灼烧（src: 112990-113005）
		if _rogue_id(a, base, 9):
			var bb_r9: int = int(d.get("burn_deg", 0))
			d["burn_deg"] = clampi(bb_r9 + 5 * hx_m, 0, 50)
			out["burn_added"] += int(d["burn_deg"]) - bb_r9
			out["burn_events"].append("焚世冰心")
	if not burn_immune and int(d.get("burn_deg", 0)) < 50 and burn_need > 0:
		var br: int = int(opts.get("burn_roll10", randi_range(1, 10)))
		if br >= 1 and br < burn_need:
			var bamt: int = 0
			var brnd: int = int(opts.get("burn_rnd2", randi_range(1, 2)))
			if dmg >= 240:
				bamt = 17 + int(float(dmg - 240) / 20.0) + brnd
			elif dmg >= 120:
				bamt = 9 + int(float(dmg - 120) / 15.0) + brnd
			else:
				bamt = int(float(dmg - 30) / 10.0) + 1
			bamt *= hx_m
			if in_team_d and is_wofang(d, d.get("team", "ally") == "ally"):
				bamt = int(float(bamt) * 1.3)
				# 113171–113188。我方低灼烧补至5..7，互斗时不补。
				if bamt < 5:
					bamt = 4 + _roll_n(opts.get("burn_rnd3", -1), 3)
			if bamt > 40:
				bamt = 40
			if not match_id_awakened(d_pid, 48, 1, base, _personal_awakening(d)):
				if armor == 62:
					bamt = int(float(bamt) * 0.5)
					out["def_burn_guard"] = true
				if m90 and passive_jlsd(d, 30, 80, base, jl_roll):
					bamt = int(float(bamt) * 0.5)
					out["def_burn_guard"] = true
				if passive_person_kf(d, 177):
					bamt = int(float(bamt) * 0.85)
				if drug_has(d, "SS"):
					bamt = int(float(bamt) * 0.3)
				elif drug_has(d, "TW"):
					bamt = int(float(bamt) * 0.5)
				elif drug_has(d, "JH"):
					bamt = int(float(bamt) * 0.7)
				if match_id(d_pid, 102, base) and int(d.get("rage", 0)) < RAGE_MAX:
					bamt = int(float(bamt) * 0.5)
				if match_id(a_pid, 102, base) and int(a.get("rage", 0)) >= RAGE_MAX:
					bamt = int(float(bamt) * 1.3)
			var bb: int = int(d.get("burn_deg", 0))
			d["burn_deg"] = clampi(bb + bamt, 0, 50)
			out["burn_added"] += int(d["burn_deg"]) - bb
	# 流血（WAR.LXZT，src: 111794-112219；Round 57）
	var bleed_immune: bool = _unit_flag(d, "MYLX") or _unit_flag(d, "SXMLX") \
		or _unit_flag(d, "ZMSZ") \
		or (match_id(d_pid, 556, base) and int(rp_d.get("参悟42", 0)) >= 4)
	var bleed_ok: bool = false
	# Round 63：WGLX 实际为 TrueKfKind(当前武功) = 武功类型（src: 96872 / 111973-112045 / 112119-112125）
	var wglx_v: int = int(opts.get("wglx", -1))
	if wglx_v < 0:
		wglx_v = true_kf_kind(skill, skill_id, a_pid, base)
	var rjdg_d: bool = bool(opts.get("rjdg", d.get("rjdg", false)))
	var wft3: bool = bool(opts.get("weapon_forge_type3", false))
	if not wft3:
		var fl_v: Variant = opts.get("forge_list", base.get("forge_list", a.get("forge_list", null)))
		if fl_v is Array and not (fl_v as Array).is_empty():
			wft3 = weapon_forge_type(a, 3, fl_v as Array, base) > 0
	if not bleed_immune:
		var bjlsd: int = int(opts.get("bleed_jlsd_roll100", -1))
		var r10_ov: int = int(opts.get("bleed_roll10", -1))
		var roll10: int = r10_ov if r10_ov >= 1 and r10_ov <= 10 else randi_range(1, 10)
		var askd_v: int = int(opts.get("askd", a.get("askd", 0)))
		var gctj_v: int = int(opts.get("gctj", a.get("gctj", 0)))
		var tld_v: int = int(opts.get("tld", a.get("tld", 0)))
		var cmdf_v: int = int(opts.get("cmdf", a.get("cmdf", 0)))
		var tzst_v: int = int(opts.get("tzst", a.get("tzst", 0)))
		var xyhq_v: int = int(opts.get("xyhq", a.get("xyhq", 0)))
		var jjjp_v: int = int(opts.get("jjjp", 0))
		var kf_type: int = skill_jy_int(skill, "武功类型", 0)
		# 人物/技能门槛（111795-111970）
		var b_id_list := [6, 3, 40, 97, 103, 19, 71, 189, 27]
		if _pid_in_list(a_pid, b_id_list, base) and passive_jlsd_gl(a, 30, 70, 20, base, bjlsd):
			bleed_ok = true
		if _thly_count(a) == 2 and (skill_id == 38 or skill_id == 150) \
				and passive_jlsd_gl(a, 30, 70, 20, base, bjlsd):
			bleed_ok = true
		if match_id(a_pid, 672, base) and skill_id == 20:
			bleed_ok = true
		if match_id(a_pid, 12, base):
			bleed_ok = true
		if xyhq_v > 0 or wlqq_v == 6 or wxiz_v == 6:
			bleed_ok = true
		if skill_id == 47 and jjjp_v == 3:
			bleed_ok = true
		var bleed_weapon_hit: bool = (weapon == 37 and kf_type == 3) \
			or (match_id(a_pid, 72, base) and weapon == 202) \
			or (weapon == 44 and skill_id == 63)
		if bleed_weapon_hit and roll10 < 7:
			bleed_ok = true
		if rjdg_d:
			bleed_ok = true
		if skill_id == 130 and weapon == 279 and offhand == 280 and roll10 < 7:
			bleed_ok = true
		if (askd_v == 1 and passive_jlsd_gl(a, 25, 75, 20, base, bjlsd)) \
				or gctj_v == 1 or (tld_v == 1 and weapon != 37) or cmdf_v == 1:
			bleed_ok = true
		if weapon == 268 and skill_id == 135:
			bleed_ok = true
		# 武功类型/招式门槛（111971-112046）
		if wglx_v == 3:
			if passive_jlsd_gl(a, 30, 80, 10, base, bjlsd):
				bleed_ok = true
		elif wglx_v == 4 or skill_id == 77 or skill_id in [68, 70, 75, 77]:
			if passive_jlsd_gl(a, 30, 75, 10, base, bjlsd):
				bleed_ok = true
		elif skill_id in [4, 12, 20, 157] or tzst_v == 1 \
				or (skill_id == 176 and passive_person_kf(a, 40)):
			if passive_jlsd_gl(a, 30, 70, 10, base, bjlsd):
				bleed_ok = true
		elif wglx_v == 5:
			if passive_jlsd_gl(a, 30, 65, 10, base, bjlsd):
				bleed_ok = true
		else:
			if passive_jlsd_gl(a, 35, 60, 10, base, bjlsd) \
					and passive_jlsd_gl(a, 30, 70, 10, base, bjlsd):
				bleed_ok = true
		# 免疫（112047-112066）
		if _unit_flag(d, "MYLX") or _unit_flag(d, "SXMLX") or _unit_flag(d, "ZMSZ") \
				or (match_id(d_pid, 556, base) and int(rp_d.get("参悟42", 0)) >= 4):
			bleed_ok = false
	out["bleed_eligible"] = bleed_ok and dmg > 30
	if bleed_ok and dmg > 30:
		var bleed_add_val: int = 0
		if match_id(a_pid, 150, base):
			# 一剑无血：不写入 LXZT，改为等量追加伤害（src: 112183-112220）
			bleed_add_val = int(float(dmg) / 10.0)
			if bleed_add_val < 0:
				bleed_add_val = 0
			if bleed_add_val > 100:
				bleed_add_val = 100
			out["bleed_events"].append("一剑无血")
			out["damage_add"] = bleed_add_val
		else:
			var current_val: int = int(d.get("bleed_deg", 0))
			var exrange: float = 25.0 + float(int(float(dmg) * 0.015))
			var rf: float = 1.0
			var rng_f: float = 25.0 + float(int(opts.get("bleed_rnd10", rnd(10))))
			if current_val >= 80:
				rf = 0.4
				rng_f = 19.0 + exrange
			elif current_val >= 50:
				rf = 0.55
				rng_f = 21.0 + exrange
			elif current_val >= 20:
				rf = 0.7
				rng_f = 23.0 + exrange
			elif current_val >= 10:
				rf = 0.85
				rng_f = 25.0 + exrange
			if rjdg_d:
				rf += 0.2
				rng_f *= 1.2
			if wglx_v == 3 or wglx_v == 4:
				rf += 0.2
				rng_f *= 1.2
			if wft3:
				rf += 0.2
				rng_f *= 1.2
			var weakspot_tier: int = int(opts.get("weakspot_tier", 0))
			if weakspot_tier == 1:
				rng_f *= 1.2
			elif weakspot_tier == 2:
				rng_f *= 1.5
			var range_3: int = int(rng_f)
			var d_weapon_pill: int = int(rp_d.get("武器", d.get("weapon", -1)))
			var d_aux_pill: int = int(rp_d.get("辅助装备", d.get("aux_equip", -1)))
			if d_weapon_pill == 277 or d_weapon_pill == 320:
				rf *= 0.8
			if d_aux_pill == 327:
				rf *= 0.6666666666666666
			rf *= drug_bleed_mult(d)
			var d_lqz_v: int = int(opts.get("def_lqz", d.get("lqz", 100 if int(d.get("rage", 0)) >= RAGE_MAX else 0)))
			var a_lqz_v: int = int(opts.get("att_lqz", a.get("lqz", 100 if int(a.get("rage", 0)) >= RAGE_MAX else 0)))
			if match_id(d_pid, 102, base) and d_lqz_v != 100:
				rf *= 0.5
			if match_id(a_pid, 102, base) and a_lqz_v == 100:
				rf *= 1.3
			if rf < 0.15:
				rf = 0.15
			bleed_add_val = int((float(dmg) / 10.0) * rf)
			if range_3 < bleed_add_val:
				bleed_add_val = range_3
			if bleed_add_val < 1 and dmg > 50:
				bleed_add_val = 1
			if wlqq_v == 6:
				bleed_add_val += 7
			if bleed_add_val < 0:
				bleed_add_val = 0
			if bleed_add_val > 0:
				var old_b: int = int(d.get("bleed_deg", 0))
				var new_b: int = clampi(old_b + bleed_add_val, 0, 100)
				if new_b < 1:
					new_b = 0
				d["bleed_deg"] = new_b
				out["bleed_added"] = new_b - old_b
				# Round 87：流血新挂标记 LXXS（src: 112207-112209；ID616 封穴免疫解除条件，行动结束清空）
				if new_b > 0:
					d["lxxs"] = 1
	return out

## Round 87：命中封穴链（War_WugongHurtLife 111008-111747）。
##   门槛：最终伤害（_t0[491][1]）> 80、攻守异方，且「可封穴」标志 _t0[193] 为真。标志来源（逐项或）：
##     攻方 ID ∈ {114,26,129,65,18,39,70,98,57,138,185,498,645} 且 JLSD(30,70)；武功 ∈ {120,150,17,166} 或 TZST==1 或
##     (YYDL==2 且 六如觉醒>0) 或 (武功40 且 TSZS==2) 或 (THLY==2 且 武功∈{12,38}) → JLSD(30,70)；武功180：RYZS==8 且
##     random(10)<7 或 RYZS==7 且 参悟13>0 且 random(10)<4；LXZQ==1 且 JLSD(25,75)；GCTJ/QQSH3/LXYZ==1、WLQQ==6、YPYY==2；
##     JLSD(30,75) 下：武功类型 1/2、类型 3 且 ID150、否则 武功∈{66,163} 且 (PersonKFJ 49 或 128) 或 JLSD(35,70)；
##     武功47 且 守方五意尽失 severity==2；天气5 且 (WeatherKF(武功,5) 或 武功181+ID151) 且 random(100)<=20；
##     武功类型 ∈ {3,4,5} 且 random(100)<=20。战号 177 且攻方 ID129 → 关闭。
##     关闭条件（passive_inflict_seal_mult）：守方主运104 / 逆运 tmp1000+觉醒60 / SXMFX / ZMSZ / 战215 天书>=10+主角调和。
##     WAR.YZZJN 在原版全文件无赋值点（恒 nil），不建模。
##   封穴量：>=310 → 21+截断((v-320)/20)+random(4)；>=190 → 13+截断((v-200)/15)+random(3)；
##     >=130 → 8+截断((v-130)/12)+random(2)；否则 截断((v-50)/10)+1；守方非队内 -5-random(3)（下限 0）；
##     YPYY==2 +10；攻方 WLQQ==6 +7；守方 ID173/174/175、主运97 → ×0.5；主运108 → (习得85+真内2 ? ×0.5 : ×0.7)；
##     主运107+习得104+调和 → ×0.5；习得104 或 (习得107+ID679) → ×0.5；(习得106 且 九阳==3) 或 习得162 → ×0.85；
##     ID55 且 YYHQ>3、ID679 且 LXJQ>3、ID40、ID102 非暴怒 → ×0.5；ID556 且 参悟40>0 → ×0.1×(10-参悟40)；
##     HGXN==1、凌波腾挪(_t0[485]) → ×0.5；<5 且 GCTJ/LXYZ==1 → 5；<1 → 1；主运106 且 JYFX>0 → -5；
##     防具60 → -5；ID644 → -6；BMYJ==1 → -10；攻方 ID102 暴怒 → ×1.3；守方觉醒 2/11111 → 以中毒程度抵扣；
##     标准2 攻方 → ×(100+5×极剑意数)/100，守方 → ×(100-3×极剑意数)/100（上限 7 层）；下限 0；
##     习得106+调和+JYFXBH →「清风拂山·封穴免疫」置 0；ID616 非队内或无 LXXS → 0；
##     写入 NilAdd(FXDS, s, 50+截断(百分比/2))；YPYY==2 且非敌方命中 → 守方封穴 -10（上限 85，<1 清零）。
## opts: base, warid, hero_mp_type, weather5, weather_kf5, wglx 及各 roll 覆盖（seal_*）。
##   返回 {seal_added, seal_amount, seal_cap, capable, applied(=_t0[193] 终值，供摧心判定), jjjp_sev, events, speed_recalc}
static func apply_seal_on_hit(a: Dictionary, d: Dictionary, skill: Dictionary, dmg: int, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"seal_added": 0, "seal_amount": 0, "seal_cap": 50, "capable": false,
		"applied": false, "jjjp_sev": 0, "events": [], "speed_recalc": false}
	if a.is_empty() or d.is_empty():
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var events: Array = []
	var rp_a: Dictionary = _raw_props(a)
	var rp_d: Dictionary = _raw_props(d)
	var a_pid: int = _unit_pid(a)
	var d_pid: int = _unit_pid(d)
	var skill_id: int = int(skill.get("id", 0))
	var is_enemy := is_enemy_hit(a, d, opts)
	var in_team_d: bool = bool(d.get("is_party", String(d.get("team", "")) == "ally"))
	var wlqq_a: int = int(a.get("wlqq", rp_a.get("wlqq", 0)))
	var yypy_v: int = int(a.get("ypyy", rp_a.get("ypyy", 0)))
	var gctj_a: int = int(a.get("gctj", 0))
	var lxyz_a: int = int(a.get("lxyz", 0))
	# _t0[195]：守方五意尽失等级（JJJP 2→1、3→2、4/5→3、6→random(3)）；攻方非 ID596 时 50+截断(资质/2) < random(100) → 0
	var sev: int = 0
	var jjjp_d: int = int(d.get("jjjp", 0))
	if jjjp_d == 2:
		sev = 1
	elif jjjp_d == 3:
		sev = 2
	elif jjjp_d == 4 or jjjp_d == 5:
		sev = 3
	elif jjjp_d == 6:
		sev = _roll_n(opts.get("seal_sev_roll3", -1), 3)
	if sev > 0 and not match_id(a_pid, 596, base):
		var zz_d: int = int(float(int(rp_d.get("资质", d.get("qualification", 0)))) / 2.0)
		if 50 + zz_d < _roll_n(opts.get("seal_sev_zz_roll100", -1), 100):
			sev = 0
	out["jjjp_sev"] = sev
	# 114278–114296：九剑命中五意尽失第一档，复用本次判定，独立于封穴量及金钟罩。
	if skill_id == 47 and sev == 1:
		out["jiujian_injury"] = 10 + rnd(5)
	# _t0[193] 可封穴标志
	var capable: bool = false
	var j3070: int = int(opts.get("seal_jlsd3070_roll100", -1))
	var tszs_a: int = int(a.get("tszs", opts.get("tszs", 0)))
	if _pid_in_list(a_pid, [114, 26, 129, 65, 18, 39, 70, 98, 57, 138, 185, 498, 645], base) \
			and passive_jlsd(a, 30, 70, base, j3070):
		capable = true
	var yydl_a: int = int(a.get("yydl", a.get("yyld", rp_a.get("yyld", 0))))
	if skill_id == 120 or skill_id == 150 or skill_id == 17 or skill_id == 166 \
			or int(a.get("tzst", 0)) == 1 \
			or (yydl_a == 2 and int(rp_a.get("六如觉醒", a.get("liuru_awake", a.get("liuru_awaken", 0)))) > 0) \
			or (skill_id == 40 and tszs_a == 2) \
			or (_thly_count(a) == 2 and (skill_id == 12 or skill_id == 38)):
		if passive_jlsd(a, 30, 70, base, j3070):
			capable = true
	if skill_id == 180:
		var ryzs_v: int = int(a.get("ryzs", opts.get("ryzs", 0)))
		var r10_s: int = _roll_n(opts.get("seal_ryzs_roll10", -1), 10)
		if ryzs_v == 8 and r10_s < 7:
			capable = true
		elif ryzs_v == 7 and int(rp_a.get("参悟13", 0)) > 0 and r10_s < 4:
			capable = true
	var warid_s: int = int(opts.get("warid", d.get("zddh", base.get("warid", -1))))
	if warid_s == 177 and a_pid == 129:
		capable = false
	if int(a.get("lxzq", 0)) == 1 \
			and passive_jlsd(a, 25, 75, base, int(opts.get("seal_lxzq_roll100", -1))):
		capable = true
	if gctj_a == 1 or int(a.get("qqsh3", 0)) == 1 or lxyz_a == 1 or yypy_v == 2 or wlqq_a == 6:
		capable = true
	var wglx: int = int(opts.get("wglx", -1))
	if wglx < 0:
		wglx = true_kf_kind(skill, skill_id, a_pid, base)
	if passive_jlsd(a, 30, 75, base, int(opts.get("seal_jlsd3075_roll100", -1))):
		if wglx == 1 or wglx == 2:
			capable = true
		elif wglx == 3 and match_id(a_pid, 150, base):
			capable = true
		else:
			if (skill_id == 66 or skill_id == 163) and (person_kfj(a, 49) or person_kfj(a, 128)):
				capable = true
			if passive_jlsd(a, 35, 70, base, int(opts.get("seal_jlsd3570_roll100", -1))):
				capable = true
	if skill_id == 47 and sev == 2:
		capable = true
	if bool(opts.get("weather5", false)):
		if bool(opts.get("weather_kf5", false)) or (skill_id == 181 and match_id(a_pid, 151, base)):
			if _roll_n(opts.get("seal_weather_roll100", -1), 100) <= 20:
				capable = true
	if wglx >= 3 and wglx <= 5 and _roll_n(opts.get("seal_wglx_roll100", -1), 100) <= 20:
		capable = true
	var imm_opts: Dictionary = {"hero_mp_type": int(opts.get("hero_mp_type", base.get("主角内力性质", -1)))}
	if opts.has("warid"):
		imm_opts["warid"] = int(opts.get("warid", -1))
	elif d.has("zddh"):
		imm_opts["warid"] = int(d.get("zddh", -1))
	if passive_inflict_seal_mult(d, base, imm_opts) <= 0.0:
		capable = false
	out["capable"] = capable
	var s: int = 0
	var t189: int = 0
	if dmg > 80 and capable and is_enemy:
		# 最终伤害（_t0[491][1]）；攻方主运 87+辅助 323 且守方中毒时在扣血后再加 截断(中毒程度/2)（src: 109248-109255）
		var v: int = dmg
		var pz_now: int = int(d.get("poison_deg", rp_d.get("中毒程度", 0)))
		if passive_curr_ng(a, 87, base) and int(rp_a.get("辅助装备", a.get("aux_equip", -1))) == 323 \
				and pz_now > 0:
			v += int(float(pz_now) / 2.0)
		if v >= 310:
			s = 21 + int(float(v - 320) / 20.0) + _roll_n(opts.get("seal_r4", -1), 4)
		elif v >= 190:
			s = 13 + int(float(v - 200) / 15.0) + _roll_n(opts.get("seal_r3", -1), 3)
		elif v >= 130:
			s = 8 + int(float(v - 130) / 12.0) + _roll_n(opts.get("seal_r2", -1), 2)
		else:
			s = int(float(v - 50) / 10.0) + 1
		if not in_team_d:
			s -= 5 + _roll_n(opts.get("seal_r3b", -1), 3)
			if s < 0:
				s = 0
		if yypy_v == 2:
			s += 10
		if wlqq_a == 6:
			s += 7
		if _pid_in_list(d_pid, [173, 174, 175], base):
			s = int(float(s) * 0.5)
		if passive_curr_ng(d, 97, base):
			s = int(float(s) * 0.5)
		if passive_curr_ng(d, 108, base):
			if passive_person_kf(d, 85) and passive_true_nl(d, 2, base):
				s = int(float(s) * 0.5)
			else:
				s = int(float(s) * 0.7)
		if passive_curr_ng(d, 107, base) and passive_person_kf(d, 104) and passive_true_nl(d, 0, base):
			s = int(float(s) * 0.5)
		if passive_person_kf(d, 104) or (passive_person_kf(d, 107) and match_id(d_pid, 679, base)):
			s = int(float(s) * 0.5)
		if (passive_person_kf(d, 106) and int(rp_d.get("九阳", d.get("九阳", 0))) == 3) \
				or passive_person_kf(d, 162):
			s = int(float(s) * 0.85)
		if match_id(d_pid, 55, base) and int(d.get("yyhq", rp_d.get("yyhq", 0))) > 3:
			s = int(float(s) * 0.5)
		if match_id(d_pid, 679, base) and int(d.get("lxjq", rp_d.get("lxjq", 0))) > 3:
			s = int(float(s) * 0.5)
		if match_id(d_pid, 40, base):
			s = int(float(s) * 0.5)
		if match_id(d_pid, 102, base) and int(d.get("rage", 0)) < RAGE_MAX:
			s = int(float(s) * 0.5)
		if match_id(d_pid, 556, base) and int(rp_d.get("参悟40", 0)) > 0:
			s = int(float(s) * 0.1 * float(10 - int(rp_d.get("参悟40", 0))))
		if int(d.get("hgxn", 0)) == 1:
			s = int(float(s) * 0.5)
		if bool(d.get("lb_reduce_active", false)):
			s = int(float(s) * 0.5)
		if s < 5 and (gctj_a == 1 or lxyz_a == 1):
			s = 5
		if s < 1:
			s = 1
		# _t0[186]/_t0[187]（JYFX 截断值）在原版无后续消费，不建变量
		if passive_curr_ng(d, 106, base) and int(d.get("jyfx", 0)) > 0:
			s -= 5
		if int(rp_d.get("防具", d.get("armor", -1))) == 60:
			s -= 5
		if match_id(d_pid, 644, base):
			s -= 6
		if int(d.get("bmyj", 0)) == 1:
			s -= 10
		if match_id(a_pid, 102, base) and int(a.get("rage", 0)) >= RAGE_MAX:
			s = int(float(s) * 1.3)
		if match_id_awakened(d_pid, 2, 11111, base, _personal_awakening(d)):
			if s < pz_now:
				pz_now -= s
				s = 0
			else:
				s -= pz_now
				pz_now = 0
			d["poison_deg"] = pz_now
			if rp_d.has("中毒程度"):
				rp_d["中毒程度"] = pz_now
		if match_bz(a_pid, 2, base):
			t189 = 5 * clampi(get_kfj_num(a, 2, base), 0, 7)
			s = int(float(s) * float(100 + t189) / 100.0)
		if match_bz(d_pid, 2, base):
			t189 = -3 * clampi(get_kfj_num(d, 2, base), 0, 7)
			s = int(float(s) * float(100 + t189) / 100.0)
		if s < 0:
			s = 0
		if s > 0 and passive_person_kf(d, 106) and passive_true_nl(d, 1, base) \
				and int(d.get("jyfxbh", rp_d.get("jyfxbh", 0))) > 0:
			events.append("清风拂山·封穴免疫")
			s = 0
		if match_id(d_pid, 616, base) and not (in_team_d and int(d.get("lxxs", 0)) == 1):
			s = 0
		if s > 0:
			var cap_s: int = 50 + int(float(t189) / 2.0)
			var old_s: int = int(d.get("seal_deg", 0))
			var new_s: int = old_s + s
			if new_s > cap_s:
				new_s = cap_s
			if new_s < 1:
				new_s = 0
			d["seal_deg"] = new_s
			out["seal_added"] = new_s - old_s
			out["seal_amount"] = s
			out["seal_cap"] = cap_s
			out["applied"] = true
			out["speed_recalc"] = true
	out["seal_cap"] = 50 + int(float(t189) / 2.0)
	# YPYY==2（一阳指·登峰造极）且非敌方命中：守方封穴 -10（src: 111726-111747）
	if yypy_v == 2 and not is_enemy:
		var old_y: int = int(d.get("seal_deg", 0))
		if old_y > 0:
			var new_y: int = mini(85, old_y - 10)
			if new_y < 1:
				new_y = 0
			d["seal_deg"] = new_y
			out["speed_recalc"] = true
			events.append("一阳指·解穴%d" % (old_y - new_y))
	out["events"] = events
	return out

## 摧心 CXCS（src: dream_v2_zh.lua:112222-112291）
## 武功 181 且施术者 ID24、跨阵营、伤害>0，且本次未附加 内伤/流血/封穴（三个资格标记均为 false）
## → CXCS+1（上限 5），每次 +1 事件「摧心」；满 5 时清空并：受伤程度 +50、封穴 +50（上限 50）、
## 中毒程度 +50、伤害额外 +200。
## opts: base, damage(int), hurt_applied(int), bleed_applied(int), seal_applied(int), warid
static func apply_cuixin(actor: Dictionary, target: Dictionary, skill_id: int, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"triggered": false, "stack": int(target.get("cxcs", 0)), "event": "",
		"procced": false, "damage_add": 0}
	if actor.is_empty() or target.is_empty() or skill_id != 181:
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	if not match_id(_unit_pid(actor), 24, base):
		return out
	if String(actor.get("team", "")) == String(target.get("team", "")):
		return out
	if int(opts.get("damage", 0)) <= 0:
		return out
	if int(opts.get("hurt_applied", 0)) != 0 or int(opts.get("bleed_applied", 0)) != 0 \
			or int(opts.get("seal_applied", 0)) != 0:
		return out
	var cur: int = int(target.get("cxcs", 0)) + 1
	if cur > 5:
		cur = 5
	out["triggered"] = true
	out["event"] = "摧心"
	if cur >= 5:
		target.erase("cxcs")
		out["procced"] = true
		out["stack"] = 0
		out["damage_add"] = 200
		target["hurt_deg"] = clampi(int(target.get("hurt_deg", 0)) + 50, 0, 100)
		target["seal_deg"] = clampi(int(target.get("seal_deg", 0)) + 50, 0, 50)
		target["poison_deg"] = clampi(int(target.get("poison_deg", 0)) + 50, 0, 100)
	else:
		target["cxcs"] = cur
		out["stack"] = cur
	return out

## Get_KFJ_Num(pid, kfkind)（src: 39608-39760）：武功1..12（遇空槽止）中「TrueKfKind==kfkind 且 等级>=990」的数量；
##   另按反编译控制流：武功43 与 武功109 对所有 kfkind 计入，kfkind==12 时 类型 12/13 均计入。
##   Round 87 精确化：此前近似不要求等级>=990 且不含 43/109（会高估集气/伤害中的「极」武功数）。
static func get_kfj_num(u: Dictionary, kfkind: int, base: Dictionary = {}) -> int:
	var rp: Dictionary = _raw_props(u)
	var n: int = 0
	var pid: int = _unit_pid(u)
	var has_slots: bool = rp.has("武功1") or rp.has("武功2")
	if has_slots:
		for i in range(1, 13):
			var wg: int = int(rp.get("武功%d" % i, 0))
			if wg <= 0:
				break
			if _kfj_slot_counts(wg, int(rp.get("武功等级%d" % i, 0)), kfkind, pid, base):
				n += 1
		return n
	var sl_v: Variant = u.get("skills_list", null)
	if sl_v is Array:
		for sk_v in (sl_v as Array):
			if not (sk_v is Dictionary):
				continue
			var sk: Dictionary = sk_v as Dictionary
			var sid: int = int(sk.get("id", 0))
			if sid > 0 and _kfj_slot_counts(sid, int(sk.get("raw_level", 0)), kfkind, pid, base):
				n += 1
	return n

static func _kfj_slot_counts(wg: int, lv: int, kfkind: int, pid: int, base: Dictionary) -> bool:
	if wg == 43 or wg == 109:
		return true
	if lv < 990:
		return false
	var kind: int = true_kf_kind({}, wg, pid, base)
	if kfkind == 12:
		return kind == 12 or kind == 13
	return kind == kfkind

## PersonKFJ(id, kf, lv=0)（src: 182944-182959）：武功槽中 武功==kf 且 等级>=990+lv；遇 -1 槽即 false（Round 87）
static func person_kfj(u: Dictionary, kf: int, lv: int = 0) -> bool:
	if kf <= 0:
		return false
	var rp: Dictionary = _raw_props(u)
	if rp.has("武功1") or rp.has("武功2"):
		for i in range(1, 13):
			var wg: int = int(rp.get("武功%d" % i, 0))
			if wg == -1:
				return false
			if wg == kf and int(rp.get("武功等级%d" % i, 0)) >= 990 + lv:
				return true
		return false
	var sl_v: Variant = u.get("skills_list", null)
	if sl_v is Array:
		for sk_v in (sl_v as Array):
			if sk_v is Dictionary and int((sk_v as Dictionary).get("id", 0)) == kf \
					and int((sk_v as Dictionary).get("raw_level", 0)) >= 990 + lv:
				return true
	return false

## Get_ExtrmKF_num(pid)（src: 48896-48907）：武功1..12（遇空槽止）中等级>=990 的数量（Round 87）
static func get_extrm_kf_num(u: Dictionary) -> int:
	var rp: Dictionary = _raw_props(u)
	var n: int = 0
	if rp.has("武功1") or rp.has("武功2"):
		for i in range(1, 13):
			if int(rp.get("武功%d" % i, 0)) <= 0:
				break
			if int(rp.get("武功等级%d" % i, 0)) >= 990:
				n += 1
		return n
	var sl_v: Variant = u.get("skills_list", null)
	if sl_v is Array:
		for sk_v in (sl_v as Array):
			if sk_v is Dictionary and int((sk_v as Dictionary).get("raw_level", 0)) >= 990:
				n += 1
	return n

## 1..n 随机；override 取 1..n 内的整数（Round 87）
static func _roll_n(override: Variant, n: int) -> int:
	var v: int = -1
	if override is int or override is float:
		v = int(override)
	if v >= 1 and v <= n:
		return v
	return randi_range(1, n)

## GetGFID(pid) 单机口径（src: 36301-36331）：标准>0 且 人物625声望==40 → GF 对 [0, 590]
static func get_gf_pair(base: Dictionary = {}) -> Array:
	if int(base.get("标准", 0)) > 0 \
			and int(base.get("人物625声望", base.get("声望625", 0))) == 40:
		return [0, 590]
	return []

## GfExist(pid) 简化（src: 36200-36300）：GF 对双方均存活且与 u 同队
static func gf_pair_units(u: Dictionary, units: Array, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"exists": false, "u1": {}, "u2": {}}
	var gf: Array = get_gf_pair(base)
	if gf.size() < 2:
		return out
	var team_u: String = String(u.get("team", ""))
	var f1: Dictionary = {}
	var f2: Dictionary = {}
	for uv in units:
		if not (uv is Dictionary) or not bool((uv as Dictionary).get("alive", false)):
			continue
		var ud: Dictionary = uv
		if String(ud.get("team", "")) != team_u:
			continue
		var pid: int = _unit_pid(ud)
		if pid == int(gf[0]):
			f1 = ud
		elif pid == int(gf[1]):
			f2 = ud
	if not f1.is_empty() and not f2.is_empty():
		out["exists"] = true
		out["u1"] = f1
		out["u2"] = f2
	return out

## 590 共赴共享连击/暴击：自身带 zl_lwx 且 GfExist、自身为 GF 之一时返回搭档 rates（供相加）
## src: 122917-122935 / 125547-125566
static func gf_partner_rates(u: Dictionary, units: Array, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"combo": 0, "crit": 0}
	if u.is_empty() or int(u.get("zl_lwx", 0)) <= 0:
		return out
	var gf: Dictionary = gf_pair_units(u, units, base)
	if not bool(gf.get("exists", false)):
		return out
	var pid: int = _unit_pid(u)
	if pid != 0 and pid != 590:
		return out
	var partner: Dictionary = (gf["u2"] as Dictionary) if pid == 0 else (gf["u1"] as Dictionary)
	var pr: Dictionary = calc_secondary_rates(partner, {"base":base})
	out["combo"] = person_lj(partner,base)
	out["crit"] = int(pr.get("crit", 0))
	return out

## 590 共赴共享怒气：双方 rage 同步为较大值（src: 113339-113378 / 113696-113735）
static func sync_gongfu_rage(u: Dictionary, units: Array, base: Dictionary = {}) -> void:
	if u.is_empty() or int(u.get("zl_lwx", 0)) <= 0:
		return
	var gf: Dictionary = gf_pair_units(u, units, base)
	if not bool(gf.get("exists", false)):
		return
	var pid: int = _unit_pid(u)
	if pid != 0 and pid != 590:
		return
	var u1: Dictionary = gf["u1"]
	var u2: Dictionary = gf["u2"]
	var mx: int = maxi(int(u1.get("rage", 0)), int(u2.get("rage", 0)))
	u1["rage"] = mx
	u2["rage"] = mx

## 金刚不坏体 133 / 少林九阳 160·106 金钟罩护体减伤链（src: 108044-108309）
## 伤害>30 时：
##   · 133 + ID672 + 无 zmbp → 0.8/0.8 水火不侵（MYBF/MYZS），再按 2058/2061 判定额外 0.7/0.7 刀枪不入（MYNS/MYLX）；
##   · 否则 133 的 JLSD(0,35)/主运133 JLSD(0,40)/主运160或106(九阳1)+TrueNL1/天赋 经 JLSD(0,38) → 2079：
##     主运133 必进 2082；主运160 或 主运106+九阳1 以 random(10)<5 进 2082，否则走 2090；
##     2082 → 0.7/0.7，若 ID604 或（133+TrueNL1+九阳1&习得106/习得160）→ MYNS/MYLX「刀枪不入」，否则仅「金钟罩护体」；
##     2090 → 0.8/0.8，ID604 且非盲目 → MYBF/MYZS「金刚不坏·水火不侵」，否则「金刚不坏」。
## opts: base, jgh_jlsd_roll100, jgh_roll10
static func apply_jingang_hujia(a: Dictionary, d: Dictionary, dmg: int, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"hurt_mult": 1.0, "ang_mult": 1.0, "events": [],
		"myns": false, "mylx": false, "mybf": false, "myzs": false}
	if d.is_empty() or dmg <= 30:
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var rp: Dictionary = _raw_props(d)
	var d_pid: int = _unit_pid(d)
	var d133: bool = passive_person_kf(d, 133)
	var ng133: bool = passive_curr_ng(d, 133, base)
	var ng160: bool = passive_curr_ng(d, 160, base)
	var ng106: bool = passive_curr_ng(d, 106, base)
	var tf: int = int(rp.get("天赋内功", d.get("tf_ng", 0)))
	var tnl1: bool = passive_true_nl(d, 1, base)
	var jy: int = int(rp.get("九阳", 0))
	var jroll: int = int(opts.get("jgh_jlsd_roll100", -1))
	var jroll2: int = int(opts.get("jgh_jlsd_roll2_100", jroll))
	var r10_ov: int = int(opts.get("jgh_roll10", -1))
	var r10: int = r10_ov if r10_ov >= 1 and r10_ov <= 10 else randi_range(1, 10)
	var hm: float = 1.0
	var am: float = 1.0
	var events: Array = []
	var myns: bool = false
	var mylx: bool = false
	var mybf: bool = false
	var myzs: bool = false
	if d133 and match_id(d_pid, 672, base) and int(d.get("zmbp", 0)) == 0:
		hm *= 0.8
		am *= 0.8
		mybf = true
		myzs = true
		events.append("金刚不坏·水火不侵")
		var to2058: bool = false
		if ng133 and passive_jlsd(d, 0, 70, base, jroll):
			to2058 = true
		elif ng160:
			to2058 = true
		elif (ng106 and jy == 1) \
				or (ng133 and ((passive_person_kf(d, 106) and jy == 1) or passive_person_kf(d, 160))):
			if d133 and tnl1 and passive_jlsd(d, 0, 38, base, jroll2):
				to2058 = true
		if to2058:
			var go2061: bool = false
			if ng133:
				go2061 = true
			elif ng160 or (ng106 and jy == 1):
				if r10 < 5:
					go2061 = true
			if go2061:
				hm *= 0.7
				am *= 0.7
				myns = true
				mylx = true
				events.append("金钟罩护体·刀枪不入")
	else:
		var to2079: bool = false
		if d133 and passive_jlsd(d, 0, 35, base, jroll):
			to2079 = true
		elif ng133 and passive_jlsd(d, 0, 40, base, jroll):
			to2079 = true
		if not to2079:
			var to2076: bool = false
			if ng160 and (tnl1 or tf == 160):
				to2076 = true
			elif ng106 and jy == 1 and (tnl1 or tf == 106):
				to2076 = true
			elif ng133 and ((passive_person_kf(d, 106) and jy == 1) or passive_person_kf(d, 160)):
				to2076 = true
			if to2076 and d133 and passive_jlsd(d, 0, 38, base, jroll2):
				to2079 = true
		if to2079:
			var go2082: bool = false
			var go2090: bool = false
			if ng133:
				go2082 = true
			elif ng160 or (ng106 and jy == 1):
				if r10 < 5:
					go2082 = true
				else:
					go2090 = true
			else:
				go2090 = true
			if go2082:
				hm *= 0.7
				am *= 0.7
				if match_id(d_pid, 604, base) \
						or (ng133 and tnl1 and ((jy == 1 and passive_person_kf(d, 106)) or passive_person_kf(d, 160))):
					myns = true
					mylx = true
					events.append("金钟罩护体·刀枪不入")
				else:
					events.append("金钟罩护体")
			elif go2090:
				hm *= 0.8
				am *= 0.8
				if match_id(d_pid, 604, base) and int(d.get("buff_lime", 0)) <= 0:
					mybf = true
					myzs = true
					events.append("金刚不坏·水火不侵")
				else:
					events.append("金刚不坏")
	# Round 70：XYHQ>0 时清除 MYBF/MYZS（原版 WAR.MYBF={} / WAR.MYZS={}；src: 108310-108316）
	if int(a.get("xyhq", 0)) > 0 or int(_raw_props(a).get("xyhq", 0)) > 0:
		mybf = false
		myzs = false
		d.erase("MYBF")
		d.erase("MYZS")
	out["hurt_mult"] = hm
	out["ang_mult"] = am
	out["events"] = events
	out["myns"] = myns
	out["mylx"] = mylx
	out["mybf"] = mybf
	out["myzs"] = myzs
	return out


static func _jingang_value(value: float, multiplier: float) -> float:
	# 108219–108220、108303–108304：未破罩门时先结算水火不侵，再结算刀枪不入。
	if is_equal_approx(multiplier, 0.56):
		return float(int(int(value * 0.8) * 0.7))
	return float(int(value * multiplier))

## 87 回眸 · 美人三招防御（src: 106553-106651）
##   守方 ID87 且跨阵营：
##   1) JLSD(0, 10+szadd+天书数量, 87)（szadd=limitX(实战/20,0,35)）→ mrsz+1（上限 3），事件「美人三招·小怜横陈」+数字；
##   2) 若伤害>0 且 mrsz>0 且 JLSD(0, mrsz*5, 87) → 本次伤害清零（贵妃回眸）；
##      个人觉醒1且伤害为零时申请位移，只有场景实际移动成功后才标记。
## opts: base, damage(int), mrsz_roll1_100, mrsz_roll2_100, jlsd_override（两处共用默认）
static func apply_mrsz_defense(attacker: Dictionary, defender: Dictionary, damage: int, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"mrsz_added": 0, "mrsz": int(defender.get("mrsz", 0)),
		"mrsz_event": "", "nullified": false, "guifei": false, "mark_attacker": false}
	if attacker.is_empty() or defender.is_empty():
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	if not match_id(_unit_pid(defender), 87, base):
		return out
	if String(attacker.get("team", "")) == String(defender.get("team", "")):
		return out
	var rp_d: Dictionary = _raw_props(defender)
	var szadd: int = clampi(int(float(int(rp_d.get("实战", defender.get("shizhan", 0)))) / 20.0), 0, 35)
	var r_book: int = int(base.get("天书数量", 0))
	var roll_base: int = int(opts.get("jlsd_override", -1))
	var roll1: int = int(opts.get("mrsz_roll1_100", roll_base))
	var roll2: int = int(opts.get("mrsz_roll2_100", roll_base))
	if passive_jlsd_gl(defender, 0, 10 + szadd + r_book, 20, base, roll1):
		var cur: int = int(defender.get("mrsz", 0)) + 1
		if cur > 3:
			cur = 3
		defender["mrsz"] = cur
		out["mrsz_added"] = 1
		out["mrsz"] = cur
		var num_arr: Array = ["", "一", "二", "三"]
		out["mrsz_event"] = "美人三招·小怜横陈" + String(num_arr[clampi(cur, 0, 3)])
	if damage > 0:
		var cur2: int = int(defender.get("mrsz", 0))
		if cur2 > 0 and passive_jlsd_gl(defender, 0, cur2 * 5, 20, base, roll2):
			out["nullified"] = true
			out["guifei"] = true
	if (damage == 0 or bool(out.nullified)) and _personal_awakening(defender) == 1:
		out["mark_attacker"] = true
	return out

## Round 68：106 金到 · 武器 47 刀法额外连击（src: 123513-123533）
##   武器==47 且 TrueKfKind==4 且 JLSD(30,60) 且 JDWD==1 → fightnum=2
static func jdwd_weapon47_extra_hit(a: Dictionary, skill: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> bool:
	if a.is_empty():
		return false
	var pid: int = _unit_pid(a)
	var rp: Dictionary = _raw_props(a)
	if not match_id(pid, 106, base):
		return false
	if int(a.get("jdwd", 0)) != 1:
		return false
	if int(rp.get("武器", a.get("weapon", -1))) != 47:
		return false
	var sk_id: int = int(skill.get("id", a.get("skill_id", 0)))
	if true_kf_kind(skill, sk_id, pid, base) != 4:
		return false
	return passive_jlsd(a, 30, 60, base, int(opts.get("jdwd_combo_roll100", -1)))

## 114557–114580、160941–160975。小龙女确实退场才触发，反击中暂存至整次行动结束。
static func xikuang_loss(d: Dictionary, units: Array, base: Dictionary, war: int) -> void:
	if war in [272,292,314,317] or int(d.get("rwsw",0)) != 1 or int(d.get("hp",1)) > 0: return
	if not match_id(_unit_pid(d),59,base): return
	for member in units:
		if member.get("team") == d.get("team") and bool(member.get("alive",false)) and match_id(_unit_pid(member),58,base) and not match_zj(_unit_pid(member),base):
			member["xk_pending"] = true

static func xikuang_ready(current: Dictionary, units: Array) -> void:
	for member in units:
		if member.erase("xk_pending") and member.get("team") != current.get("team") and bool(member.get("alive",false)):
			member["atb"] = 980.0
			member["xk_roar"] = true

## 131330–131436。TimeAdd 是待结算集气增量，按 173403–173515 每步 20 消费。
static func xikuang_roar(a: Dictionary, units: Array, base: Dictionary, moral_roll := -1) -> Dictionary:
	var result := {"title":"", "targets":[], "charged":false}
	if not match_id(_unit_pid(a),58,base): return result
	var charged := a.erase("xk_roar") and not match_zj(_unit_pid(a),base)
	result.charged = charged
	result.title = "西狂之震怒·雷霆狂啸" if charged else "西狂之怒啸"
	var mp := int(a.get("mp",0))
	for target in units:
		if not bool(target.get("alive",false)) or target.get("team") == a.get("team"): continue
		if not charged:
			if match_id(_unit_pid(target),114,base): continue
			if bool(target.get("is_party",false)) and _rogue_id(target, base, 7): continue
		var penalty := int(mp/5.0) if charged else 100
		apply_hit_time(target,penalty,base)
		if penalty > 0 and float(target.get("atb",0)) <= -500: xtls_after_push(a,target,base)
		if charged:
			target["mp"] = maxi(0,int(target.get("mp",0))-penalty)
			target["hp"] = maxi(0,int(target.get("hp",0))-int(mp/25.0))
		result.targets.append(target)
	if charged:
		if bool(a.get("is_party",false)):
			var rp := _raw_props(a)
			a["mp_max"] = clampi(int(a.get("mp_max",0))-1000,1000,9999)
			a["virtue"] = clampi(int(rp.get("品德",a.get("virtue",0)))+600+(moral_roll if moral_roll > 0 else randi_range(1,200)),0,6000)
			rp["品德"] = a.virtue
			rp["内力最大值"] = a.mp_max
			a["mp"] = 0
		else:
			a["mp"] = maxi(0,mp-1000)
	return result

## Round 68：击杀标记 RWSW[eid]=1 / killperson=1（src: 114539-114540）
static func apply_kill_marks(actor: Dictionary, target: Dictionary) -> Dictionary:
	var out: Dictionary = {"rwsw": false, "killperson": false}
	if target.is_empty():
		return out
	target["rwsw"] = 1
	out["rwsw"] = true
	if not actor.is_empty():
		actor["killperson"] = 1
		out["killperson"] = true
	return out

## Round 68：87 回眸 · 个人觉醒==1 的「美人三招·贵妃回眸」位移（src: 106598-106651）
##   目的地是攻击者身后一格，dir：0 上 / 1 右 / 2 左 / 3 下。
static func guifei_shift_dest(attacker: Dictionary, defender: Dictionary) -> Dictionary:
	if attacker.is_empty() or defender.is_empty():
		return {"can_move": false, "dest": Vector2i.ZERO, "dir_vec": Vector2i.ZERO}
	var d: int = int(attacker.get("dir", 0))
	var vec: Vector2i = Vector2i.ZERO
	match d:
		0:
			vec = Vector2i(0, -1)
		1:
			vec = Vector2i(1, 0)
		2:
			vec = Vector2i(-1, 0)
		3:
			vec = Vector2i(0, 1)
	var origin: Vector2i = attacker.get("cell", Vector2i.ZERO)
	return {"can_move": attacker.has("cell") and vec != Vector2i.ZERO, "dest": origin - vec, "dir_vec": -vec}

## 御兽 YSBH 判定（src: 103373-103440 / 145326-145331）
##   pet649：存在主人为 649 且存活的友方宠物（pet_owner_pid==649，对应 _t0[520]）
##   owner649：友方存活 649（含 畅想 649，对应 War_ExistAlly(649)）
static func ysbh_flags(units: Array, base: Dictionary = {}) -> Dictionary:
	var owner649: bool = false
	var pet649: bool = false
	for uv in units:
		if not (uv is Dictionary) or not bool((uv as Dictionary).get("alive", false)):
			continue
		var ud: Dictionary = uv
		if String(ud.get("team", "")) != "ally":
			continue
		if match_id(_unit_pid(ud), 649, base):
			owner649 = true
		if int(ud.get("pet_owner_pid", -1)) == 649:
			pet649 = true
	return {"owner649": owner649, "pet649": pet649}

static func _unit_sex(u: Dictionary) -> int:
	var rp: Dictionary = _raw_props(u)
	return int(rp.get("性别", u.get("sex", 0)))

## 御兽 YSBH 攻守修正（src: 103397-103440）：649/宠物存活时，动物(性别3)或 649 造成伤害/气攻 ×1.1，
## 受到伤害 ×0.9、气防 ×1.1。
static func ysbh_attacker_bonus(a: Dictionary, ctx: Dictionary, base: Dictionary = {}) -> bool:
	if bool(ctx.get("ysbh_owner649", false)) and _unit_sex(a) == 3:
		return true
	if bool(ctx.get("ysbh_pet649", false)) and match_id(_unit_pid(a), 649, base):
		return true
	return false

static func ysbh_defender_bonus(d: Dictionary, ctx: Dictionary, base: Dictionary = {}) -> bool:
	if bool(ctx.get("ysbh_owner649", false)) and _unit_sex(d) == 3:
		return true
	if bool(ctx.get("ysbh_pet649", false)) and match_id(_unit_pid(d), 649, base):
		return true
	return false

## 太极·起势 自身内伤减免倍率（ID5 且 taiji 标记，src: 109893-109904）：内伤 ×0.5
static func passive_inflict_hurt_mult(d: Dictionary, base: Dictionary = {}) -> float:
	if bool(d.get("taiji", false)) and match_id(_unit_pid(d), 5, base):
		return 0.5
	return 1.0

## 太极蓄力（WAR.tmp[3000]）：受击时累积（src: 108777-108811）
##   base = 旧蓄力×0.6（太极·起势）/×0.5（其余）+ 本次伤害，上限 540；
##   习得太极拳、太极或 575 的太极剑，受伤超过 50 时积蓄。我方乘 1.3。
static func apply_tai_chi_charge(d: Dictionary, hurt: int, base: Dictionary = {}) -> int:
	if d.is_empty() or hurt <= 50:
		return int(d.get("tj_charge", 0))
	var is_tj: bool = bool(d.get("taiji", false))
	if not (passive_person_kf(d, 16) or passive_person_kf(d, 179) or (match_id(_unit_pid(d), 575, base) and passive_person_kf(d, 46))):
		return int(d.get("tj_charge", 0))
	var old: int = maxi(0, int(d.get("tj_charge", 0)))
	var mult: float = 0.6 if is_tj else 0.5
	var nv: int = mini(540, int(float(old) * mult) + hurt)
	if is_wofang(d):
		nv = mini(540, int(nv * 1.3))
	if is_tj and nv < old:
		nv = old
	d["tj_charge"] = nv
	return nv

## 太极蓄力攻击威力加成（src: 47125-47140）
##   太极拳(16) 威力 += 蓄力×3；太极剑(179) 仅 ID5 且蓄力×3；太极刀/剑(46) 仅 ID575 且蓄力×2。
static func passive_power_bonus(u: Dictionary, skill_id: int, base: Dictionary = {}) -> int:
	var bonus: int = 0
	if skill_id == 174 and int(u.get("djwz", 0)) > 0:
		bonus += 200
	# 47158-47163：ID88 的武功2按酒神秘踪层数增威力。
	if skill_id == 2 and match_id(_unit_pid(u), 88, base):
		bonus += 200 * clampi(int(u.get("jsmz", 0)), 0, 5)
	if skill_id == 117:
		bonus += 100 * _ws_fwdf(u, base)
	# Round 60：680 饮酒 + 打狗棒(武功28) 威力加成（src: 47344-47365）
	if skill_id == 28 and match_id(_unit_pid(u), 680, base):
		if int(u.get("hj_xb", 0)) > 0:
			bonus += 500
		elif int(u.get("hj_hm", 0)) > 0:
			bonus += 400
		elif int(u.get("hj_jm", 0)) > 0:
			bonus += 300
		elif int(u.get("hj_yl", 0)) > 0:
			bonus += 200
		elif int(u.get("hj_lh", 0)) > 0:
			bonus += 100
	var ch: int = maxi(0, int(u.get("tj_charge", 0)))
	if ch <= 0:
		return bonus
	var pid: int = _unit_pid(u)
	if skill_id == 16:
		return bonus + ch * 3
	if skill_id == 179 and match_id(pid, 5, base):
		return bonus + ch * 3
	if skill_id == 46 and match_id(pid, 575, base):
		return bonus + ch * 2
	return bonus

## 斗转星移兵器总值（TrueQZ+TrueZF+TrueYJ+TrueSD+TrueTS；src: 49532-49612）
static func counter_weapon_total(u: Dictionary, base: Dictionary = {}) -> int:
	var rp: Dictionary = _raw_props(u)
	var qz: int = int(rp.get("拳掌功夫", u.get("palm", 0)))
	var zf: int = int(rp.get("指法技巧", u.get("finger", 0)))
	var yj: int = int(rp.get("御剑能力", u.get("sword", 0)))
	var sd: int = int(rp.get("耍刀技巧", u.get("blade", 0)))
	var ts: int = int(rp.get("特殊兵器", u.get("special_weapon", 0)))
	var pid: int = _unit_pid(u)
	if match_id(pid, 69, base):
		var add: int = int(float(qz + ts) * 0.15)
		qz += add
		ts += add
	if passive_person_kf(u, 98):
		qz += 10
		zf += 10
		yj += 10
		sd += 10
		ts += 10
	var weapon: int = int(rp.get("武器", u.get("weapon", -1)))
	if weapon == 277:
		zf += 30
	if passive_curr_ng(u, 98, base):
		sd += int(float(sd) * 0.2)
	return qz + zf + yj + sd + ts

## 左右互搏触发判定（src: 122750-122880 / 158957-158970 / 161983-161994）
## 只有攻击时判定：左右互搏==1、斗转逆转==0、非 CC.DZZY(76)、非 XNHY(58/152/645)、
## 当前无 ZYHB 行动态、非 DZXY/LDJX/TSFJ；几率 = max(0, 80-资质)，ID64=100 / ID59=70 / ID55=80；
## JLSD(0, 几率, pid, -1)（gl=-1 不吃 ID49 加成）；match_ZJ 且怒气 100 时强制成功。
## opts: base, zyhb_roll100(1..100 确定性), zyhb_active(当前已有行动态), dzxy/ldjx/tsfj
static func zyhb_trigger(u: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"triggered": false, "chance": 0, "roll": 0, "forced": false,
		"reason": "", "xnhy": false, "zylj": false}
	if u.is_empty():
		out["reason"] = "empty"
		return out
	var rp: Dictionary = _raw_props(u)
	if int(u.get("double_hit", rp.get("左右互搏", 0))) != 1:
		out["reason"] = "no_trait"
		return out
	var pid: int = _unit_pid(u)
	# 王语嫣（ID76，CC.DZZY）可同时修炼斗转星移/逆转乾坤与左右互搏（src: 122755-122760）
	if int(rp.get("斗转逆转", u.get("dzxy", 0))) != 0 and not match_id(pid, 76, base):
		out["reason"] = "dz"
		return out
	if _pid_in_list(pid, [58, 152, 645], base):
		out["xnhy"] = true
		out["reason"] = "xnhy"
		return out
	if bool(opts.get("zyhb_active", false)) or int(u.get("zyhb", 0)) != 0:
		out["reason"] = "active"
		return out
	if int(opts.get("dzxy", u.get("dzxy", 0))) == 1 or int(opts.get("ldjx", 0)) == 1 or bool(opts.get("tsfj", false)):
		out["reason"] = "priority"
		return out
	var talent: int = clampi(int(rp.get("资质", u.get("talent", 50))), 0, 100)
	var chance: int = maxi(0, 80 - talent)
	if match_id(pid, 64, base):
		chance = 100
	elif match_id(pid, 59, base):
		chance = 70
	elif match_id(pid, 55, base):
		chance = 80
	var roll: int = int(opts.get("zyhb_roll100", -1))
	if roll < 1 or roll > 100:
		roll = randi_range(1, 100)
	var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
	var jlsd_ok: bool = (roll > 0 and roll <= chance) if in_team else (roll > -20 and roll < chance + 10)
	var forced: bool = match_zj(pid, base) and int(u.get("rage", 0)) >= RAGE_MAX
	out["chance"] = chance
	out["roll"] = roll
	out["forced"] = forced
	out["triggered"] = jlsd_ok or forced
	# Round 55：ZYLJ 记录——左右互搏判定成功且主角暴怒时打标，供本次攻击连击判定消耗（src: 122895-123030）
	u.erase("zylj")
	var zylj_ok: bool = jlsd_ok and forced
	out["zylj"] = zylj_ok
	if zylj_ok:
		u["zylj"] = 1
	if not bool(out["triggered"]):
		out["reason"] = "roll"
	return out

## 消耗 ZYLJ 记录：本次攻击连击判定 JLSD(25,55)（src: 123025-123030）
static func consume_zylj_combo(u: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> bool:
	if u.is_empty() or not bool(u.get("zylj", false)):
		return false
	u.erase("zylj")
	var roll: int = int(opts.get("zylj_roll100", -1))
	if roll < 1 or roll > 100:
		roll = randi_range(1, 100)
	return passive_jlsd(u, 25, 55, base, roll)

## 心念合一触发判定（src: 122750-122880 / 139086-139098）
## 仅 CC.XNHY（58/152/645）使用；条件/几率与左右互搏一致：左右互搏==1、斗转逆转==0、
## 当前无心念态、非 DZXY/LDJX/TSFJ；几率=max(0,80-资质)，JLSD(0,几率,pid,gl=-1)；
## match_ZJ 且怒气 100 时强制成功。触发后本次行动内伤害/气攻按 ACTZ 提升（从第1击起）。
## opts: base, xnh_roll100(1..100 确定性), xnh_active, dzxy/ldjx/tsfj
static func xnh_trigger(u: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"triggered": false, "chance": 0, "roll": 0, "forced": false, "reason": ""}
	if u.is_empty():
		out["reason"] = "empty"
		return out
	var pid: int = _unit_pid(u)
	if not _pid_in_list(pid, [58, 152, 645], base):
		out["reason"] = "not_xnh"
		return out
	var rp: Dictionary = _raw_props(u)
	if int(u.get("double_hit", rp.get("左右互搏", 0))) != 1:
		out["reason"] = "no_trait"
		return out
	if int(rp.get("斗转逆转", u.get("dzxy", 0))) != 0:
		out["reason"] = "dz"
		return out
	if bool(opts.get("xnh_active", false)) or int(u.get("xnh_active", 0)) > 0:
		out["reason"] = "active"
		return out
	if int(opts.get("dzxy", u.get("dzxy", 0))) == 1 or int(opts.get("ldjx", 0)) == 1 or bool(opts.get("tsfj", false)):
		out["reason"] = "priority"
		return out
	var talent: int = clampi(int(rp.get("资质", u.get("talent", 50))), 0, 100)
	var chance: int = maxi(0, 80 - talent)
	var roll: int = int(opts.get("xnh_roll100", opts.get("zyhb_roll100", -1)))
	if roll < 1 or roll > 100:
		roll = randi_range(1, 100)
	var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
	var jlsd_ok: bool = (roll > 0 and roll <= chance) if in_team else (roll > -20 and roll < chance + 10)
	var forced: bool = match_zj(pid, base) and int(u.get("rage", 0)) >= RAGE_MAX
	out["chance"] = chance
	out["roll"] = roll
	out["forced"] = forced
	out["triggered"] = jlsd_ok or forced
	if not bool(out["triggered"]):
		out["reason"] = "roll"
	return out

## 心念合一伤害/气攻增幅（src: 101563-101577）：value += 截断(value × 0.3 × min(3, actz))
static func xnh_boost(value: float, actz: int = 1) -> float:
	var a: int = clampi(actz, 1, 3)
	return value + float(int(value * 0.3 * float(a)))

## 消耗一次「心念合一」免疫如阴打断（src: 99986-100040 / 105831 / 105959）
static func xnh_consume_immunity(u: Dictionary) -> bool:
	if u.is_empty() or int(u.get("xnh_active", 0)) <= 0:
		return false
	u["xnh_active"] = int(u.get("xnh_active", 0)) - 1
	return true

## 斗转星移反击触发（src: 97918-98047）
## 门槛：守方 raw_props 斗转逆转 >1、体力 >10、跨阵营、未处于反击待发、非 DZXY/LDJX/TSFJ；
## 被反击武功 49/168 在单机不触发；先 JLSD(0,50,gl=-1)；
## 失败后 ID51 追加 JLSD(0,60) 或 HMPM==7；ID113 直接触发。
## 按兵器总值判定等级：<280 北斗移辰(60%,气攻+600)；280..399 斗转星移(85%,+850)；>=400 离合参商(110%,+1100)。
## opts: base, skill_id, counter_roll100, counter_roll2_100, dzxy(0/1), ldjx(0/1), tsfj, hmpm(0..7)
## 返回 {"triggered","level","name","mult","ang_add","weapon_total","forced","roll2","reason"}
static func apply_counter_trigger(a: Dictionary, d: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"triggered": false, "level": 0, "name": "", "mult": 1.0, "ang_add": 0,
		"weapon_total": 0, "forced": false, "roll2": 0, "reason": ""}
	if a.is_empty() or d.is_empty():
		out["reason"] = "empty"
		return out
	if String(a.get("team", "")) == String(d.get("team", "")):
		out["reason"] = "team"
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var rp: Dictionary = _raw_props(d)
	if int(rp.get("斗转逆转", d.get("dzxy", 0))) <= 1:
		out["reason"] = "no_dz"
		return out
	if int(d.get("stamina", 0)) <= 10:
		out["reason"] = "stamina"
		return out
	if bool(d.get("counter_pending", false)):
		out["reason"] = "pending"
		return out
	var skill_id: int = int(opts.get("skill_id", a.get("skill_id", 0)))
	if skill_id == 49 or skill_id == 168:
		out["reason"] = "skill_block"
		return out
	if int(opts.get("dzxy", 0)) == 1 or int(opts.get("ldjx", 0)) == 1 or bool(opts.get("tsfj", false)):
		out["reason"] = "priority"
		return out
	var pid_d: int = _unit_pid(d)
	var roll: int = int(opts.get("counter_roll100", -1))
	if roll < 1 or roll > 100:
		roll = randi_range(1, 100)
	var in_team_d: bool = bool(d.get("is_party", String(d.get("team", "")) == "ally"))
	# JLSD(0, 50, d, -1)：gl=-1 时不享受 ID49 加成，非队伍 s1-20 < roll < s2+10
	var ok: bool = (roll <= 50) if in_team_d else (roll < 60)
	var forced: bool = false
	if not ok:
		if match_id(pid_d, 51, base):
			var r2: int = int(opts.get("counter_roll2_100", -1))
			if r2 < 1 or r2 > 100:
				r2 = randi_range(1, 100)
			out["roll2"] = r2
			# JLSD(0,60) 默认 gl=20：队伍 roll<=60，非队伍 roll<70
			ok = (r2 <= 60) if in_team_d else (r2 < 70)
			if not ok and int(opts.get("hmpm", d.get("hmpm", 0))) == 7:
				ok = true
				forced = true
		if not ok and match_id(pid_d, 113, base):
			ok = true
			forced = true
	if not ok:
		out["reason"] = "roll"
		return out
	var total: int = counter_weapon_total(d, base)
	var lvl: int = 1
	var nm: String = "北斗移辰"
	if total >= 400 or match_id(pid_d, 51, base) or match_id(pid_d, 113, base) or match_bz(pid_d, 6, base):
		lvl = 3
		nm = "离合参商"
	elif total >= 280:
		lvl = 2
		nm = "斗转星移"
	if match_id(pid_d, 51, base) and int(d.get("hmpm", 0)) == 5:
		nm = "幻梦星辰"
	var val: int = 60 if lvl == 1 else (85 if lvl == 2 else 110)
	d["counter_pending"] = true
	d["counter_level"] = lvl
	d["counter_name"] = nm
	d["counter_skill_id"] = skill_id
	out["triggered"] = true
	out["forced"] = forced
	out["level"] = lvl
	out["name"] = nm
	out["mult"] = float(val) / 100.0
	out["ang_add"] = val * 10
	out["weapon_total"] = total
	return out

## 离合参商 + F1 原路返回：第一击必定将攻击者所在位置纳入反击范围，后续连击 50%（random(2)==1）
## src: 133871-133910 / 133991-133991 / 149407-149443 / 137350-137476
static func counter_lhc_attacker_cell(cinfo: Dictionary, is_extra: bool, roll2: int = -1) -> Dictionary:
	var out: Dictionary = {"add": false, "roll2": 0, "reason": ""}
	if String(cinfo.get("name", "")) != "离合参商":
		out["reason"] = "not_lhc"
		return out
	if not is_extra:
		out["add"] = true
		return out
	var r: int = roll2
	if r < 1 or r > 2:
		r = randi_range(1, 2)
	out["roll2"] = r
	out["add"] = r == 1
	return out

## 斗转可控判定（src: 137386-137439 / 139817-139824）
## 仅 ID51 或 斗转逆转==3；须在队伍、非自动、非 PMZT/HMPM5。
## opts: base, auto(bool), pmzt(bool), hmpm(int)
static func counter_control_allowed(d: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> bool:
	if d.is_empty():
		return false
	var pid: int = _unit_pid(d)
	var rp: Dictionary = _raw_props(d)
	var rev: int = int(rp.get("斗转逆转", d.get("dzxy", 0)))
	if not (match_id(pid, 51, base) or rev == 3):
		return false
	var in_team: bool = bool(d.get("is_party", String(d.get("team", "")) == "ally"))
	if not in_team:
		return false
	if (bool(opts.get("auto",false)) or bool(d.get("auto_ai",false))) and not (int(base.get("NetBattle",0)) == 1 and int(base.get("BossRush",0)) == 0):
		return false
	if bool(opts.get("pmzt", d.get("pmzt", false))) or int(opts.get("hmpm", d.get("hmpm", 0))) == 5:
		return false
	return true

## 移星换斗：取消斗转并存储（src: 149488-149527 / 149790-149802）
## 单机上限 1（NilAdd(old,1,1)）；ID76 且资质<49 不可存。
static func store_yixing_counter(d: Dictionary, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"stored": false, "savedz": int(d.get("savedz", 0)), "added": 0, "reason": ""}
	if d.is_empty():
		out["reason"] = "empty"
		return out
	var pid: int = _unit_pid(d)
	var rp: Dictionary = _raw_props(d)
	var talent: int = int(rp.get("资质", d.get("talent", 0)))
	if match_id(pid, 76, base) and talent < 49:
		out["reason"] = "wyy_low_talent"
		return out
	var old: int = maxi(0, int(d.get("savedz", 0)))
	var nv: int = mini(1, old + 1)
	d["savedz"] = nv
	out["stored"] = true
	out["savedz"] = nv
	out["added"] = nv - old
	return out

## 消耗一次移星换斗存储（src: 124627-124634；下次攻击/斗转连击数 +1）
static func consume_savedz(u: Dictionary) -> int:
	if u.is_empty():
		return 0
	var n: int = maxi(0, int(u.get("savedz", 0)))
	if n > 0:
		u.erase("savedz")
	return n

## 临运内功（ID64 · 左右互搏中临时切换主运内功；src: 140318-140328 / 140544-140572 / 159532-159538）
## 条件：match_ID(id,64)、raw_props 斗转逆转==0、单位/环境 zyhb!=0、已有主运内功、未处于临运态。
static func can_temp_neigong(u: Dictionary, base: Dictionary = {}) -> bool:
	if u.is_empty():
		return false
	if not match_id(_unit_pid(u), 64, base):
		return false
	var rp: Dictionary = _raw_props(u)
	if int(rp.get("斗转逆转", 0)) != 0:
		return false
	if int(u.get("zyhb", rp.get("zyhb", 0))) == 0:
		return false
	var main_ng: int = int(rp.get("主运内功", u.get("curr_ng", 0)))
	if main_ng <= 0:
		return false
	if u.has("temp_ng_old"):
		return false
	return true

## 临运内功切换：记录原主运内功到 temp_ng_old 并替换主运内功（不扣内力/体力，回到 action 结束恢复）
static func swap_temp_neigong(u: Dictionary, new_id: int, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "", "old": 0, "new": new_id}
	if not can_temp_neigong(u, base):
		out["reason"] = "not_allowed"
		return out
	if new_id <= 0 or new_id == 91 or new_id == 152:
		out["reason"] = "invalid"
		return out
	var rp: Dictionary = _raw_props(u)
	var old: int = int(rp.get("主运内功", u.get("curr_ng", 0)))
	if new_id == old:
		out["reason"] = "same"
		return out
	u["temp_ng_old"] = old
	u["curr_ng"] = new_id
	if u.get("raw_props", null) is Dictionary:
		(u["raw_props"] as Dictionary)["主运内功"] = new_id
	out["ok"] = true
	out["old"] = old
	out["new"] = new_id
	return out

## 行动结束恢复临运前的主运内功（src: 159532-159538）
static func restore_temp_neigong(u: Dictionary) -> Dictionary:
	var out: Dictionary = {"restored": false, "old": 0}
	if u.is_empty() or not u.has("temp_ng_old"):
		return out
	var old: int = int(u.get("temp_ng_old", 0))
	u.erase("temp_ng_old")
	u["curr_ng"] = old
	if u.get("raw_props", null) is Dictionary:
		(u["raw_props"] as Dictionary)["主运内功"] = old
	out["restored"] = true
	out["old"] = old
	return out

## 击杀天赋（src: dream_v2_zh.lua:114692-114782）
## 跨阵营击杀敌方时：ID28 平一指「杀人明医」PYZ 层数 +1（NilAdd(...,1,5)，上限 5）。
## opts: base
static func apply_kill_talents(actor: Dictionary, target: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"triggered": false, "events": [], "pyz": int(actor.get("pyz", 0))}
	if actor.is_empty() or target.is_empty():
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var actor_pid: int = _unit_pid(actor)
	if match_id(actor_pid, 669, base):
		nil_add_set(actor, "killadd_js", 1, 25)
		out["triggered"] = true
		(out["events"] as Array).append("寡情薄幸")
	if String(actor.get("team", "")) == String(target.get("team", "")):
		return out
	if match_id(actor_pid, 28, base):
		var nv: int = mini(5, maxi(0, int(actor.get("pyz", 0))) + 1)
		actor["pyz"] = nv
		out["triggered"] = true
		out["pyz"] = nv
		(out["events"] as Array).append("杀人明医")
	if match_id(actor_pid, 624, base) and int(base.get("天书数量", 0)) >= 12:
		actor["cqzr"] = true
		out["triggered"] = true
		(out["events"] as Array).append("长驱直入")
	# Round 37：击杀叠层/回血天赋（src: 114692-114782）
	if match_id(actor_pid, 604, base):
		actor["killadd_ab"] = mini(15, int(actor.get("killadd_ab", 0)) + 1)
		out["triggered"] = true
		(out["events"] as Array).append("巴图鲁勇")
	if match_id(actor_pid, 47, base):
		var zs_nv: int = mini(6, maxi(0, int(actor.get("zsmt", 0))) + 1)
		actor["zsmt"] = zs_nv
		out["triggered"] = true
		out["zsmt"] = zs_nv
		(out["events"] as Array).append("杀人取乐")
	if match_id(actor_pid, 162, base):
		var db3_a: int = mini(3, maxi(0, int(actor.get("db3", 0))) + 1)
		actor["db3"] = db3_a
		out["triggered"] = true
		out["db3"] = db3_a
		(out["events"] as Array).append("一日不过三")
	if match_id(actor_pid, 163, base):
		var db3_b: int = mini(4, maxi(0, int(actor.get("db3", 0))) + 1)
		actor["db3"] = db3_b
		out["triggered"] = true
		out["db3"] = db3_b
		(out["events"] as Array).append("一日不过四")
	if match_id(actor_pid, 156, base):
		var sm_roll: int = int(opts.get("sou_ming_roll100", randi_range(1, 100)))
		var sm_need: int = 20 if _unit_aux_id(actor) == 224 else 40
		if sm_roll >= 1 and sm_roll <= sm_need:
			var hp_old: int = int(actor.get("hp", 0))
			var hp_max_v: int = maxi(hp_old, int(actor.get("max_hp", hp_old)))
			actor["hp"] = clampi(hp_old + 150, 0, hp_max_v)
			out["triggered"] = true
			out["healed"] = int(actor["hp"]) - hp_old
			(out["events"] as Array).append("索命")
	return out

## 假身/战前状态继承（src: 173717-173770）
## 条件：目标带 ZL_MWQ 标记；单机下（标准>0 且 625 声望==30）或 畅想==53；源 ZXID 生命>0。
## 转移源 FXDS(上限50)、受伤/灼烧/冰封/中毒到目标并清空源相应值；ZL_MWQ 层数 -1（下限0）。
## 注：原版 173764-173766 在转移中毒后误写源「冰封程度」=0；此处按原版保留该行为（源中毒不清零）。
## opts: base, zl_mwq(bool, 默认读目标字段), p625_reputation, zxid(默认0)
static func transfer_clone_statuses(target: Dictionary, source: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"transferred": false, "reason": "", "fields": [], "zl_mwq": int(target.get("zl_mwq", 0))}
	if target.is_empty() or source.is_empty():
		out["reason"] = "empty"
		return out
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var has_mwq: bool = bool(opts.get("zl_mwq", target.get("zl_mwq", 0) != 0))
	if not has_mwq:
		out["reason"] = "no_mwq"
		return out
	var std: int = int(base.get("标准", 0))
	var cx: int = int(base.get("畅想", -1))
	var rep625: int = int(opts.get("p625_reputation", base.get("625声望", -1)))
	var eligible: bool = (std > 0 and rep625 == 30) or cx == 53
	if not eligible:
		out["reason"] = "not_eligible"
		return out
	if int(source.get("hp", 0)) <= 0:
		out["reason"] = "source_dead"
		return out
	var fields: Array = []
	# Round 87 封穴字段统一：原版 WAR.FXDS 即唯一封穴值，本引擎统一写入 seal_deg
	var src_fx: int = int(source.get("seal_deg", 0))
	if src_fx > 0:
		target["seal_deg"] = mini(50, maxi(0, int(target.get("seal_deg", 0))) + src_fx)
		source["seal_deg"] = 0
		fields.append("seal_deg")
	for key in ["hurt_deg", "burn_deg", "ice_deg"]:
		var sv: int = maxi(0, int(source.get(key, 0)))
		if sv > 0:
			target[key] = maxi(0, int(target.get(key, 0))) + sv
			source[key] = 0
			fields.append(key)
	var sp_v: int = maxi(0, int(source.get("poison_deg", 0)))
	if sp_v > 0:
		target["poison_deg"] = maxi(0, int(target.get("poison_deg", 0))) + sp_v
		fields.append("poison_deg")
	# 原版 173766 的误写：转移中毒后把源冰封再清零（保留以对齐原版；源中毒不清零）
	if int(source.get("ice_deg", 0)) != 0:
		source["ice_deg"] = 0
	var old_mwq: int = int(target.get("zl_mwq", 0))
	target["zl_mwq"] = maxi(0, old_mwq - 1)
	out["transferred"] = true
	out["fields"] = fields
	out["zl_mwq"] = int(target["zl_mwq"])
	return out

## 七心海棠毒发（src: dream_v2_zh.lua:159834-159843）：行动结束消费 WAR.QXHT 标记，
## 造成 截断(当前生命 × 中毒程度 / 1000) 点伤害并清除标记。
## opts: base
static func apply_qxht_trigger(u: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"triggered": false, "damage": 0}
	if u.is_empty():
		return out
	var hp_before: int = int(u.get("hp", 0))
	var poison: int = int(u.get("poison_deg", _raw_props(u).get("中毒程度", 0)))
	var dmg: int = int(float(hp_before) * float(poison) / 1000.0)
	if dmg > 0:
		var max_hp: int = maxi(hp_before, int(u.get("max_hp", hp_before)))
		u["hp"] = clampi(hp_before - dmg, 0, max_hp)
	out["triggered"] = true
	out["damage"] = dmg
	return out

## 神照功 94 起死回生（src: dream_v2_zh.lua:108964-109098）
## 被击退时若习得神照功：首次 100% 复活；之后仅当已复活次数 <3 且 math.random(16)==6（6.25%）。
##   · 主运神照：复活生命 81%（ID589 为 70%），体力/内力恢复 (当前+最大值)/2（ID589 为 (当前+2×最大)/3）；
##   · 未主运：生命 35%（ID589 为 50%）；
##   · ID37 狄云：满血、半体力/半内力、集气 990；主运神照且 match_ZJ 时清空全部异常；
##   · 之后中毒减半（BZ9/ID368 改为 +30）、受伤减半、集气 +500（上限 990）、复活次数 +1。
## opts: base, no_revive(bool), revive_roll16(1..16, 确定性测试)
static func apply_passive_revive(u: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {
		"revived": false, "reason": "", "hp": int(u.get("hp", 0)),
		"revive_count": int(u.get("revive_count", 0)), "events": [],
	}
	if u.is_empty():
		out["reason"] = "empty"
		return out
	if int(u.get("hp", 0)) > 0:
		out["reason"] = "not_dying"
		return out
	var pid: int = _unit_pid(u)
	var base: Dictionary = opts.get("base", {})
	if bool(u.get("retreated", false)) or bool(opts.get("no_revive", false)) \
			or bool(u.get("no_revive_mark", false)) \
			or int(u.get("rwsw", 0)) == 1 \
			or bool(opts.get("dssm", false)) \
			or _rogue_id(u, base, 20) \
			or TalentStatus.revive_prohibited(opts.get("units", []), base, load("res://scripts/battle/battle_rules.gd"), bool(opts.get("dssm", false))):
		out["reason"] = "no_revive"
		return out
	var no_sz := _pid_in_list(pid, [45, 96, 129, 595], base)
	var sz_eligible: bool = not no_sz \
		and passive_person_kf(u, 94)
	if no_sz:
		out["reason"] = "nosz"
	elif not passive_person_kf(u, 94):
		out["reason"] = "no_skill"
	if not sz_eligible:
		return _fallback_talent_revive(u, out, opts, pid)
	var cnt: int = int(u.get("revive_count", 0))
	var chance_ok: bool = false
	if cnt == 0:
		chance_ok = true
	elif cnt < 3:
		var roll: int = int(opts.get("revive_roll16", -1))
		if roll < 1 or roll > 16:
			roll = randi_range(1, 16)
		chance_ok = roll == 6
	else:
		chance_ok = false
	if not chance_ok:
		out["reason"] = "chance"
		return _fallback_talent_revive(u, out, opts, pid)
	var max_hp: int = maxi(1, int(u.get("max_hp", 1)))
	var stamina: int = int(u.get("stamina", 0))
	var mp: int = int(u.get("mp", 0))
	var mp_max: int = maxi(0, int(u.get("mp_max", mp)))
	var new_hp: int = 0
	u.erase("khcm")
	if match_id(pid, 37, base):
		new_hp = max_hp
		u["stamina"] = clampi(int(float(stamina + 100) / 2.0), 0, 100)
		u["mp"] = clampi(int(float(mp + mp_max) / 2.0), 0, mp_max)
		u["atb"] = 990.0
		# 109047：ID37 神照回满后，下一次受击的化解链可消费 DYSZ（4两拨千斤）。
		u["dysz"] = 1
		if passive_curr_ng(u, 94, base) and match_zj(pid, base):
			u["zmsz"] = 100
			u["bleed_deg"] = 0
			u["seal_deg"] = 0
			u["ice_deg"] = 0
			u["burn_deg"] = 0
			u["hurt_deg"] = 0
			u["poison_deg"] = 0
	elif passive_curr_ng(u, 94, base) or (bool(u.get("is_party", false)) and _rogue_id(u, base, 15)):
		if match_id(pid, 589, base):
			new_hp = int(float(max_hp) * 0.7)
			u["stamina"] = clampi(int(float(stamina + 200) / 3.0), 0, 100)
			u["mp"] = clampi(int(float(mp + mp_max * 2) / 3.0), 0, mp_max)
		else:
			new_hp = int(float(max_hp) * 0.81)
			u["stamina"] = clampi(int(float(stamina + 100) / 2.0), 0, 100)
			u["mp"] = clampi(int(float(mp + mp_max) / 2.0), 0, mp_max)
	elif match_id(pid, 589, base):
		new_hp = int(float(max_hp) * 0.5)
	else:
		new_hp = int(float(max_hp) * 0.35)
	new_hp = clampi(new_hp, 0, max_hp)
	u["hp"] = new_hp
	# label_2258：中毒减半（BZ9/ID368 +30）、受伤减半、集气 +500（上限 990）、复活次数 +1
	if match_bz(pid, 9, base) or match_id(pid, 368, base):
		u["poison_deg"] = clampi(int(u.get("poison_deg", 0)) + 30, 0, 100)
	else:
		u["poison_deg"] = int(float(int(u.get("poison_deg", 0))) / 2.0)
	u["hurt_deg"] = int(float(int(u.get("hurt_deg", 0))) / 2.0)
	u["atb"] = clampf(float(u.get("atb", 0.0)) + 500.0, -500.0, 990.0)
	u["revive_count"] = mini(100, cnt + 1)
	out["revived"] = true
	out["hp"] = int(u.get("hp", 0))
	out["revive_count"] = int(u["revive_count"])
	out["events"] = ["神照功·起死回生"]
	return out

static func _fallback_talent_revive(u: Dictionary, out: Dictionary, opts: Dictionary, pid: int) -> Dictionary:
	var personal := _apply_wcy_revive(u, out, opts, pid)
	if bool(personal.get("revived", false)):
		return personal
	return TalentStatus.xue_revive(u, personal, opts, load("res://scripts/battle/battle_rules.gd"))

## Round 95：通用一次濒死回生 WAR.WCY（src: 109099-109145）：
## 神照功未救回 / 不满足时，仅 ID129（被 ID607 击倒时除外）与 ID595 可回生一次；
## 生命=70% 上限、内力回满、中毒/受伤减半、体力=(体力+100)/2、集气=980、WCY=1。
static func _apply_wcy_revive(u: Dictionary, out: Dictionary, opts: Dictionary, pid: int) -> Dictionary:
	var attacker_pid: int = int(opts.get("attacker_pid", -1))
	var base: Dictionary = opts.get("base", {})
	if match_id(pid, 129, base) and match_id(attacker_pid, 607, base):
		out["reason"] = "pair_block"
		return out
	if not _pid_in_list(pid, [129, 595], base):
		return out
	if bool(u.get("retreated", false)) or bool(opts.get("no_revive", false)) \
			or bool(u.get("no_revive_mark", false)) or int(u.get("rwsw", 0)) == 1 \
			or bool(opts.get("dssm", false)):
		out["reason"] = "no_revive"
		return out
	if int(u.get("wcy", 0)) != 0:
		if String(out.get("reason", "")).is_empty():
			out["reason"] = "wcy_used"
		return out
	var max_hp: int = maxi(1, int(u.get("max_hp", 1)))
	u["wcy"] = 1
	u["fhcg"] = 1
	u["hp"] = clampi(int(float(max_hp) * 0.7), 1, max_hp)
	u["mp"] = maxi(0, int(u.get("mp_max", int(u.get("mp", 0)))))
	u["poison_deg"] = int(float(int(u.get("poison_deg", 0))) / 2.0)
	u["hurt_deg"] = int(float(int(u.get("hurt_deg", 0))) / 2.0)
	u["stamina"] = clampi(int(float(int(u.get("stamina", 0)) + 100) / 2.0), 0, 100)
	u["atb"] = 980.0
	out["revived"] = true
	out["hp"] = int(u["hp"])
	out["reason"] = "wcy"
	out["events"] = ["闭气离墙·起死回生" if match_id(pid, 595, base) else "先天一阳 起死回生"]
	return out

## 同队存活友方中是否存在 match_ID(pid, target_pid)（War_ExistAlly 简化；src: 36140-36164）
static func _has_ally_pid_sp(units: Array, self_u: Dictionary, target_pid: int, base: Dictionary = {}) -> bool:
	var team_s: String = String(self_u.get("team", ""))
	var self_pid: int = _unit_pid(self_u)
	for uv in units:
		if not (uv is Dictionary) or not bool((uv as Dictionary).get("alive", false)):
			continue
		var ud: Dictionary = uv
		if String(ud.get("team", "")) != team_s:
			continue
		var upid: int = _unit_pid(ud)
		if upid == self_pid:
			continue
		if match_id(upid, target_pid, base):
			return true
	return false

## 集气速度被动（GetJiqi，src: dream_v2_zh.lua:147356-147862）
##   PersonKF 105 +3；主运玉女心经132 +2、习得132 +1；主运飞天神行140 +3；
##   主运轻功==天赋轻功 +1；主运葵花神功105 最终 ×1.15。
## 注：原版此处还会做 5..66（或 138/140 天赋扩展）夹取；本函数只叠加技能项，不改既有基线。
## opts: units(Array，供 590 GfExist / 139↔86 / 同场 92 / 辅助 284-285 等判定)
static func apply_passive_speed(u: Dictionary, ta: int, base: Dictionary = {}, opts: Dictionary = {}) -> int:
	if u.is_empty():
		return ta
	var out: int = ta
	var rp: Dictionary = _raw_props(u)
	var units_sp: Array = opts.get("units", []) if opts.get("units", null) is Array else []
	var pid: int = _unit_pid(u)
	var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
	var awk_sp: int = _personal_awakening(u)
	# ===== 147327-147352：早期修正（在 5 下限之前）=====
	# 159 / 645 觉醒 0 → -3
	if (match_id(pid, 159, base) or match_id(pid, 645, base)) and awk_sp == 0:
		out -= 3
	# DJSG -4；DQHS==4 -6；HGSS -6；HGQS -3；WLQQ>2 -2
	if bool(u.get("djsg", rp.get("djsg", false))):
		out -= 4
	if int(u.get("dqhs", rp.get("dqhs", 0))) == 4:
		out -= 6
	if bool(u.get("hgss", rp.get("hgss", false))):
		out -= 6
	if bool(u.get("hgqs", rp.get("hgqs", false))):
		out -= 3
	if int(u.get("wlqq", rp.get("wlqq", 0))) > 2:
		out -= 2
	# 147353-147355：下限 5
	if out < 5:
		out = 5
	# ===== 147356-147475：早期加项 =====
	if passive_person_kf(u, 105):
		out += 3
	if passive_curr_ng(u, 132, base):
		out += 2
	if passive_person_kf(u, 132):
		out += 1
	# 主运 132 + ID607 → +3（147365-147369）
	if passive_curr_ng(u, 132, base) and match_id(pid, 607, base):
		out += 3
	# 习得 141：ID59 / ID58 各 +3（147370-147379）
	if passive_person_kf(u, 141):
		if match_id(pid, 59, base):
			out += 3
		if match_id(pid, 58, base):
			out += 3
	# 同阵营存活/阵亡计数（ID29 / ID616 / ZDDH 用）
	var alive_same: int = 0
	var dead_same: int = 0
	if units_sp.is_empty():
		alive_same = 1
	else:
		for sv in units_sp:
			if not (sv is Dictionary):
				continue
			var sd: Dictionary = sv as Dictionary
			if String(sd.get("team", "")) != String(u.get("team", "")):
				continue
			if bool(sd.get("alive", false)):
				alive_same += 1
			else:
				dead_same += 1
	# ID29：+20，每个同阵营存活（含自己）-4（147380-147389）
	if match_id(pid, 29, base):
		out += 20 - 4 * alive_same
	# 天罗? TGLX1 -3；TGLX4 -5；TGLX5 -5（147390-147398）
	if int(u.get("tglx1", rp.get("tglx1", 0))) == 1:
		out -= 3
	if int(u.get("tglx4", rp.get("tglx4", 0))) == 1:
		out -= 5
	if int(u.get("tglx5", rp.get("tglx5", 0))) == 1:
		out -= 5
	# HZJH 每层 -4（147399-147401）
	var hzjh_v: int = int(u.get("hzjh", rp.get("hzjh", 0)))
	if hzjh_v > 0:
		out -= 4 * hzjh_v
	# ID616：每个同阵营阵亡 +2（147402-147410）
	if match_id(pid, 616, base):
		out += 2 * dead_same
	# ZDDH 分支（147411-147475）：14（173/174/175 同阵营存活==3 → +20）；
	# 73/187/228（非队内 +10）；286（非队内 同阵营存活×2）
	var zddh_v: int = int(opts.get("zddh", u.get("zddh", base.get("zddh", 0))))
	if zddh_v == 14:
		if (match_id(pid, 173, base) or match_id(pid, 174, base) or match_id(pid, 175, base)) \
				and alive_same == 3:
			out += 20
	elif zddh_v in [73, 187, 228]:
		if not in_team:
			out += 10
	elif zddh_v == 286:
		if not in_team:
			out += 2 * alive_same
	# ===== 147477-147790：主加项（夹取前）=====
	# ID14 +12；ID57 / DZMD +10；ID679 LXJQ>4 +9
	if match_id(pid, 14, base):
		out += 12
	if match_id(pid, 57, base):
		out += 10
	elif bool(u.get("dzmd", false)) or bool(rp.get("dzmd", false)):
		out += 10
	if match_id(pid, 679, base) and int(rp.get("lxjq", u.get("lxjq", 0))) > 4:
		out += 9
	# 轻功/内功集气 +6 链（147492-147588）
	var sp_cond6: bool = (match_id(pid, 645, base) and awk_sp >= 1) \
		or match_id(pid, 566, base) or match_id(pid, 568, base) \
		or int(u.get("huisutime", 0)) > 0 or int(rp.get("gmys", u.get("gmys", 0))) == 20 \
		or match_id(pid, 1, base)
	var sp_add6: bool = false
	if passive_person_kf(u, 140) and match_id(pid, 100, base):
		sp_add6 = true
	elif match_id(pid, 67, base) or match_id(pid, 27, base):
		sp_add6 = true
	elif passive_person_kf(u, 108):
		if match_id(pid, 35, base):
			if passive_true_nl(u, 2, base) or sp_cond6:
				sp_add6 = true
		elif sp_cond6:
			sp_add6 = true
	elif sp_cond6:
		sp_add6 = true
	if sp_add6:
		out += 6
	# ID129/65 WCY 层数 ×5（147589-147597）
	if match_id(pid, 129, base) or match_id(pid, 65, base):
		var wcy_v: int = int(rp.get("wcy", u.get("wcy", 0)))
		if wcy_v > 0:
			out += wcy_v * 5
	# 147598-147610：HJHM / ID646 / 觉醒60 / 标准6+天赋108
	if int(u.get("hj_hm", 0)) > 0 or int(rp.get("hj_hm", 0)) > 0:
		out += 5
	elif match_id(pid, 646, base):
		out += 5
	elif match_id_awakened(pid, 60, 1, base, awk_sp):
		out += 5
	elif match_bz(pid, 6, base) and int(rp.get("天赋内功", u.get("tf_ng", 0))) == 108 \
			and passive_person_kf(u, 108):
		out += 5
	# ID55 YYHQ>4 +5（147611-147617）
	if match_id(pid, 55, base) and int(rp.get("yyhq", u.get("yyhq", 0))) > 4:
		out += 5
	# QPXG==2 集气 +8；否则 ID50 擒龙 +8（147618-147622）
	if int(rp.get("qpxg", u.get("qpxg", 0))) == 2:
		out += 8
	elif match_id(pid, 50, base):
		out += 8
	# MGGW 层数（147623-147625）
	var mggw_sp: int = int(rp.get("mggw", u.get("mggw", 0)))
	if mggw_sp > 0:
		out += mggw_sp
	# 590 共赴 ZL_LWX 集气 +8（147626-147629；提供 units 时校验 GfExist）；117 长春 次数6 +6（147667-147671）
	if int(u.get("zl_lwx", 0)) > 0:
		var gf_ok60: bool = true
		if not units_sp.is_empty():
			gf_ok60 = bool(gf_pair_units(u, units_sp, base).get("exists", false))
		if gf_ok60:
			out += 8
	if match_id(pid, 117, base) and int(u.get("htfl_count", 0)) == 6:
		out += 6
	# ID28 平一指「杀人明医」PYZ 层数：每层集气 +3（147631-147634）
	if match_id(pid, 28, base):
		var pyz_sp: int = maxi(0, int(u.get("pyz", 0)))
		if pyz_sp > 0:
			out += pyz_sp * 3
	# ID47 紫色曼陀 ZSMT：每层集气 +2（147636-147640）
	if match_id(pid, 47, base):
		var zsmt_sp: int = maxi(0, int(u.get("zsmt", 0)))
		if zsmt_sp > 0:
			out += zsmt_sp * 2
	# Round 64：ID51 HMPM 每层 +2；ID52 ZPWD 每层 +2；HDWL 直接加集气（147641-147652）
	if match_id(pid, 51, base):
		var hmpm_sp: int = int(rp.get("hmpm", u.get("hmpm", 0)))
		if hmpm_sp > 0:
			out += hmpm_sp * 2
	if match_id(pid, 52, base):
		var zpwd_sp: int = int(rp.get("zpwd", u.get("zpwd", 0)))
		if zpwd_sp > 0:
			out += zpwd_sp * 2
	var hdwl_sp: int = int(rp.get("hdwl", u.get("hdwl", 0)))
	if hdwl_sp > 0:
		out += hdwl_sp
	# 139↔86 同场 +6（147654-147666）
	if not units_sp.is_empty():
		if match_id(pid, 139, base) and _has_ally_pid_sp(units_sp, u, 86, base):
			out += 6
		elif match_id(pid, 86, base) and _has_ally_pid_sp(units_sp, u, 139, base):
			out += 6
	# 神行百变「百变幻行」BBHX：每层集气 +1（147674-147676）
	var bbhx_sp: int = maxi(0, int(u.get("bbhx", 0)))
	if bbhx_sp > 0:
		out += bbhx_sp
	# 标准主角：FLHS2 上限（20/至尊 30）计层 + 同场92 +2 / 至尊 +6（147677-147698）
	if match_zj(pid, base):
		var supreme61: bool = int(base.get("至尊", 0)) == 1
		var flhs2_v: int = int(rp.get("flhs2", u.get("flhs2", 0)))
		if flhs2_v > 0:
			flhs2_v = mini(flhs2_v, 30 if supreme61 else 20)
			u["flhs2"] = flhs2_v
			out += flhs2_v
		if not units_sp.is_empty() and _has_ally_pid_sp(units_sp, u, 92, base):
			out += 2
		if supreme61:
			out += 6
	# 辅助装备 230：集气 +2（ID590 共赴 +5）（147699-147704）
	if _unit_aux_id(u) == 230:
		out += 5 if match_id(pid, 590, base) else 2
	# 辅助装备 284/285/286/287/288/289（147706-147759）
	var aux_sp61: int = _unit_aux_id(u)
	if aux_sp61 == 284:
		out += 2
		if not units_sp.is_empty():
			for uv61 in units_sp:
				if uv61 is Dictionary and bool((uv61 as Dictionary).get("alive", false)) \
						and String((uv61 as Dictionary).get("team", "")) == String(u.get("team", "")) \
						and _unit_aux_id(uv61 as Dictionary) == 285 and int((uv61 as Dictionary).get("rwsw", 0)) == 0:
					out += 2
					break
	elif aux_sp61 == 285:
		out += 4 if match_id(pid, 93, base) else 2
		if not units_sp.is_empty():
			for uv61b in units_sp:
				if uv61b is Dictionary and bool((uv61b as Dictionary).get("alive", false)) \
						and String((uv61b as Dictionary).get("team", "")) == String(u.get("team", "")) \
						and _unit_aux_id(uv61b as Dictionary) == 284 and int((uv61b as Dictionary).get("rwsw", 0)) == 0:
					out += 2
					break
	elif aux_sp61 == 286:
		out += 4 if match_id(pid, 681, base) else 2
	elif aux_sp61 == 287:
		out += 3
	elif aux_sp61 == 288:
		out += 4
	elif aux_sp61 == 289:
		var hp_max89: int = int(u.get("max_hp", rp.get("生命最大值", 100)))
		var hp_cur89: int = int(u.get("hp", rp.get("生命", hp_max89)))
		var syxl89: int = int(float(hp_max89) / float(maxi(1, hp_cur89)))
		out += 5 if syxl89 >= 3 else (4 if syxl89 >= 2 else 3)
	# ID579 +5（马匹辅助 +1）；ID132 马匹 +6（147760-147773）
	if match_id(pid, 579, base):
		out += 5
		if aux_sp61 in [230, 284, 285, 286, 287, 288, 289]:
			out += 1
	if match_id(pid, 132, base) and aux_sp61 in [230, 284, 285, 286, 287, 288, 289]:
		out += 6
	# 普照 SYMBZ 集气 +3（147766-147768）
	if int(u.get("symbz", 0)) > 0:
		out += 3
	# 九阳 1 + 主运 106 + 真内力 1：JYFXBH 来源集气 +6（147774-147781）
	var jyfxbh_sp: int = int(rp.get("jyfxbh", u.get("jyfxbh", 0)))
	if jyfxbh_sp > 0 and int(rp.get("九阳", 0)) == 1 \
			and passive_curr_ng(u, 106, base) and passive_true_nl(u, 1, base):
		out += 6
	# 主运轻功 140 +3（147783-147785）
	if passive_curr_qg(u, 140, base):
		out += 3
	# 主运轻功 == 天赋轻功 +1（147786-147789）
	if rp.has("主运轻功"):
		var main_qg: int = int(rp.get("主运轻功", 0))
		var tf_qg: int = int(rp.get("天赋轻功", u.get("tf_qg", 0)))
		if main_qg > 0 and main_qg == tf_qg:
			out += 1
	# Round 67：非队内难度倍率（147791-147820，原版在主加项之后、644/158/夹取之前乘算）
	# 仅当调用方显式给出难度（opts.difficulty 或 base.难度）时生效；难度1时仅对非我方生效。
	var has_diff67: bool = opts.has("difficulty") or base.has("难度")
	if has_diff67 and not in_team:
		var diff67: int = int(opts.get("difficulty", base.get("难度", 1)))
		if diff67 <= 1:
			if not is_wofang(u):
				out = int(float(out) * 0.6)
		elif diff67 == 2:
			out = int(float(out) * 0.8)
		elif diff67 == 3:
			out = int(float(out) * 1.0) + 2
		elif diff67 == 4:
			out = int(float(out) * 1.1) + 2
		elif diff67 == 5:
			out = int(float(out) * 1.2) + 3
		elif diff67 == 6:
			out = int(float(out) * 1.3) + 6
		else:
			out = int(float(out) * 1.35) + 7
	# 敌方存活 match_ID 644 → 集气 -2（147822-147823）
	if not units_sp.is_empty():
		for ev64 in units_sp:
			if ev64 is Dictionary and bool((ev64 as Dictionary).get("alive", false)) \
					and String((ev64 as Dictionary).get("team", "")) != String(u.get("team", "")) \
					and match_id(_unit_pid(ev64 as Dictionary), 644, base):
				out -= 2
				break
	# ID158 金钱加成：非队内按 10 计（×1.1），队内按 银两/1000（147825-147828）
	if match_id(pid, 158, base):
		var gold64: float = 10.0
		if in_team:
			gold64 = float(int(opts.get("gold", rp.get("银两", base.get("银两", 0))))) / 1000.0
		out = int(float(out) * (1.0 + gold64 / 100.0))
	# ===== 147830-147862：主运 105 ×1.15、夹取 5..66（138/140 天赋扩展）=====
	var jqsx_v: int = 66
	var jqxx_v: int = 5
	# src: dream_v2_zh.lua:147832-147844：RogueID 1/4/11/19 的集气与上下限修正。
	if _rogue_id(u, base, 1):
		out += 3
	if _rogue_id(u, base, 4):
		out -= 6
	if _rogue_id(u, base, 11):
		jqsx_v += 10
		out += 5
	if _rogue_id(u, base, 19):
		jqsx_v -= 10
		out -= 5
	if passive_curr_ng(u, 105, base):
		out = int(float(out) * 1.15)
	# Curr_QG(140) 且 140 到极 → 上限 +10（147846-147850）
	if passive_curr_qg(u, 140, base) and passive_person_kf(u, 140, 1):
		jqsx_v += 10
	# Curr_QG(138) 且 习得 138 → 下限 +10 + FLHS2（147851-147857）
	if passive_curr_qg(u, 138, base) and passive_person_kf(u, 138):
		jqxx_v += 10 + int(rp.get("flhs2", u.get("flhs2", 0)))
	out = clampi(out, jqxx_v, jqsx_v)
	# ===== 147863-147958：夹取后加项 =====
	# 葵花魅影 KHMY：集气速度 +层数（147863-147865）
	var khmy_sp: int = maxi(0, int(u.get("khmy", 0)))
	if khmy_sp > 0:
		out += khmy_sp
	# HLTX_WF ×1.2 / HLTX_DF ×0.8（147866-147871）
	if bool(u.get("hltx_wf", rp.get("hltx_wf", false))):
		out = int(float(out) * 1.2)
	if bool(u.get("hltx_df", rp.get("hltx_df", false))):
		out = int(float(out) * 0.8)
	# 标准 3 剑法数×2（上限7）；标准 10 轻功数×4（上限3）；标准 8 丹药加成（147872-147889）
	if match_bz(pid, 3, base):
		out += clampi(get_kfj_num(u, 3, base), 0, 7) * 2
	if match_bz(pid, 10, base):
		out += clampi(get_kfj_num(u, 11, base), 0, 3) * 4
	if match_bz(pid, 8, base):
		if drug_has(u, "SS"):
			out += 10
		elif drug_has(u, "YL"):
			out += 8
		elif drug_has(u, "TW"):
			out += 6
		elif drug_has(u, "XH"):
			out += 4
	# 觉醒 567：个人觉醒截断 0..110 的 1/10；ID625：剑法数（上限7）（147891-147897）
	if match_id_awakened(pid, 567, 1, base, awk_sp):
		var bzbs64: int = clampi(awk_sp, 0, 110)
		out += int(float(bzbs64) * 0.1)
	if match_id(pid, 625, base):
		out += clampi(get_kfj_num(u, 3, base), 0, 7)
	# 59 冰心 LNBX 集气×1.5（147899-147902）
	if match_id(pid, 59, base) and int(u.get("lnbx", 0)) > 0:
		out = int(float(out) * 1.5)
	# 标准主角 + 590 共赴：Get_KFJ_Num(id,5) 上限 7 的武功数 ×2（147904-147908）
	if match_zj(pid, base) and match_id(pid, 590, base):
		var jsyx590: int = clampi(get_kfj_num(u, 5, base), 0, 7)
		if jsyx590 > 0:
			out += jsyx590 * 2
	# 主角 + 主运轻功140：飞天神行 FTSX 加集气（147909-147912）
	if match_zj(pid, base) and passive_curr_qg(u, 140, base):
		var ftsx64: int = int(rp.get("ftsx", u.get("ftsx", 0)))
		if ftsx64 > 0:
			out += ftsx64
	# ID1 追宗 ZSCGJQ 集气加成（147915-147918）
	if match_id(pid, 1, base) and int(rp.get("zscgjq", u.get("zscgjq", 0))) > 0:
		out += int(rp.get("zscgjq", u.get("zscgjq", 0)))
	# ID624 阿青集气加成（147920-147940）
	if match_id(pid, 624, base):
		if in_team:
			var aq_sp: int = 0
			for i_sp in range(1, 13):
				if int(rp.get("武功等级%d" % i_sp, 0)) >= 900:
					aq_sp += 2
			if int(rp.get("内力性质", u.get("mp_type", 0))) == 2:
				aq_sp += 6
			out += aq_sp
		else:
			out += 10
	# 开门（1）集气 +5（147945-147947）
	if int(u.get("djwz", 0)) == 1:
		out += 5
	# 556 参悟45 集气（安身法领域内 3*参悟45，否则 2*参悟45；147948-147956）
	if match_id(pid, 556, base):
		var fs_mj45: int = maxi(0, int(rp.get("参悟45", 0)))
		if fs_mj45 > 0:
			out += (3 if int(u.get("asfw", 0)) > 0 else 2) * fs_mj45
	# 飞天神行 140：集气 >66 且轻功到极（PersonKF(140,1)）时累积神行余威 SXAY（147958-147970）
	if passive_curr_qg(u, 140, base) and passive_person_kf(u, 140, 1) and out > 66:
		u["sxay"] = clampi(out - 66, 1, 10)
	elif u.has("sxay"):
		u.erase("sxay")
	# 催符 CSSF 期间集气速度 ×0.9（147971-147973）
	if int(u.get("cssf", 0)) > 0:
		out = int(float(out) * 0.9)
	# ID608 集气恒 0（147974-147976）；ID615 头像380 且 参悟38==0 → 0（147977-147983）
	if pid == 608:
		return 0
	if pid == 615 and int(rp.get("头像代号", u.get("head_icon", 0))) == 380 \
			and int(rp.get("参悟38", 0)) == 0:
		return 0
	return maxi(1, out)

# ---------------- 休息（打坐）----------------

## War_RestMenu：体力/内力/生命回复
## src: dream_v2_zh.lua:168829-168908
##   vv   = 截断(体力/100 - 受伤程度/50 - 中毒程度/50) + 2
##   若 0 < WAR.Person[CurID]["移动步数"]（本回合还未移动）则 vv += 2
##   vv2  = 队友(is_party) ? vv + math.random(3) : vv + 6
##   vv3  = vv2 / 120
##   体力 += 3 + Rnd(3)（Rnd 取 0..n-1）
##   若 加体力后体力 > 0：
##     生命 += 3 + 截断(生命最大值 / 血量翻倍 * vv3)
##     内力 += 3 + 截断(内力最大值 * vv3)
## Round 57：WAR.tmp[1000+pid]==1 特殊分支（168834-168871）：
##   若未满足 match_ID_awakened(pid, 60, 1)（逆运筋脉走火入魔未觉醒）则本次休息不回复（直接返回 1）；
##   觉醒 60 走同样回复公式。
## 「血量翻倍」在战斗单位上记为 hp_mult（_build_unit 计算/保留的有效倍率），
## 生命最大值已按该倍率放大，故此处除 hp_mult 还原基数（对齐原版 Health_in_Battle 放大口径）。
static func rest_recover(u: Dictionary, in_team: bool, has_move_left: bool = true, base: Dictionary = {}) -> Dictionary:
	if int(u.get("tmp1000", 0)) == 1:
		var awk_r: int = _personal_awakening(u)
		var pid_r: int = _unit_pid(u)
		if not match_id_awakened(pid_r, 60, 1, base, awk_r):
			return {"stamina": 0, "hp": 0, "mp": 0, "vv": 0, "vv3": 0.0, "blocked_tmp1000": true}
	var stamina := int(u.get("stamina", 0))
	var hurt_deg := int(u.get("hurt_deg", 0))
	var poison_deg := int(u.get("poison_deg", 0))
	# Lua math.modf 向零截断；负数不可用 floorf
	var vv := int(float(stamina) / 100.0 - float(hurt_deg) / 50.0 - float(poison_deg) / 50.0) + 2
	if has_move_left:
		vv += 2
	var vv2 := float(vv) + 6.0
	if in_team:
		vv2 = float(vv) + float(randi_range(1, 3))
	var vv3 := vv2 / 120.0
	var d_stamina := 3 + rnd(3)
	var new_stamina := clampi(stamina + d_stamina, 0, 100)
	var d_hp := 0
	var d_mp := 0
	if new_stamina > 0:
		var hp_div: int = maxi(1, int(u.get("hp_mult", 1)))
		d_hp = 3 + int(float(int(u.get("max_hp", 0))) / float(hp_div) * vv3)
		d_mp = 3 + int(float(int(u.get("mp_max", 0))) * vv3)
	return {"stamina": d_stamina, "hp": d_hp, "mp": d_mp, "vv": vv, "vv3": vv3, "blocked_tmp1000": false}

# ---------------- 战斗指令：医疗 / 解毒 / 用毒 ----------------

## CC.CLDY（dream_v2_zh.lua:58363）与 CC.COUPLEID（58383-58387）
const CLDY_PAIRS := [[607, 129], [592, 593], [155, 156], [556, 556]]
const COUPLE_ID := {143: [144, 145, 146, 147, 148], 155: [615], 585: [586, 587], 592: [615]}
## CC.AddDoc / CC.AddPoi（dream_v2_zh.lua:62483-62484）：[拥有者, 同场队友, 加成]
# Lua 62346–62484，键为受益者，列表项为在场伙伴和加值。
const COMPANIONS := {
	"attack": {
		-3: [[-2, 50]], -2: [[-3, 50]], 1: [[2, 50], [565, 30]], 564: [[1, 50]],
		37: [[589, 50]], 50: [[104, 100]], 86: [[588, 50]], 87: [[588, 100]],
		644: [[58, 50]], 597: [[58, 50]], 58: [[597, 50]], 53: [[90, 30], [76, 100], [50, 50]],
		10: [[15, 50]], 11: [[15, 50]], 12: [[15, 50]], 13: [[15, 50]],
		14: [[15, 50]], 48: [[47, 100]], 47: [[50, 100]], 79: [[36, 60]],
		74: [[75, 50]], 59: [[58, 100]], 54: [[91, 100]], 99: [[70, 100]],
		119: [[65, 50]], 120: [[65, 50]], 121: [[65, 50]], 122: [[65, 50]],
		151: [[154, 50]], 592: [[593, 50]], 593: [[592, 50]], 9: [[625, 50]],
		629: [[9, 50]], 682: [[35, 50]], 129: [[607, 100]], 607: [[129, 100]],
		68: [[129, 50]], 123: [[129, 50]], 124: [[129, 50]], 125: [[129, 50]],
		126: [[129, 50]], 127: [[129, 50]], 128: [[129, 50]], 683: [[588, 30]],
		588: [[683, 30]], 38: [[93, 50]], 574: [[82, 50]], 49: [[50, 50]],
		82: [[629, 50]],
	},
	"defense": {
		-3: [[-2, 50]], -2: [[-3, 50]], 565: [[1, 30]], 589: [[37, 100]],
		104: [[50, 100]], 86: [[588, 100]], 87: [[588, 50]], 588: [[87, 50]],
		58: [[597, 50], [59, 50]], 53: [[90, 30], [681, 30]], 90: [[53, 50]], 76: [[51, 100]],
		55: [[56, 50]], 56: [[55, 100]], 35: [[73, 100]], 79: [[36, 60]],
		73: [[35, 50]], 74: [[75, 50]], 59: [[58, 50]], 644: [[58, 50]],
		66: [[9, 50]], 91: [[54, 100]], 119: [[65, 50]], 120: [[65, 50]],
		121: [[65, 50]], 122: [[65, 50]], 592: [[593, 50]], 593: [[592, 50]],
		9: [[629, 50]], 681: [[53, 50]], 682: [[29, 50]], 129: [[607, 100]],
		607: [[129, 100]], 68: [[129, 50]], 123: [[129, 50]], 124: [[129, 50]],
		125: [[129, 50]], 126: [[129, 50]], 127: [[129, 50]], 128: [[129, 50]],
		151: [[154, 30]], 154: [[151, 30]], 93: [[38, 50]], 50: [[49, 50]],
		38: [[93, 50]], 574: [[82, 50]],
	},
	"speed": {
		-3: [[-2, 50]], -2: [[-3, 50]], 565: [[1, 30]], 1: [[565, 30]],
		37: [[589, 50]], 50: [[104, 50], [53, 50]], 104: [[50, 50]], 588: [[86, 50], [683, 30]],
		597: [[58, 50]], 644: [[58, 50]], 90: [[53, 50]], 25: [[35, 50]],
		55: [[56, 100]], 56: [[55, 50]], 35: [[79, 100]], 73: [[35, 50]],
		74: [[75, 50]], 58: [[59, 100]], 63: [[58, 60]], 83: [[54, 50]],
		592: [[593, 50]], 593: [[592, 50]], 625: [[9, 50]], 681: [[53, 50]],
		53: [[681, 30]], 682: [[29, 50]], 683: [[588, 30]], 93: [[38, 50]],
		154: [[151, 50]],
	},
	"doctor": {
		2: [[1, 120]], 16: [[17, 50]],
	},
	"poison": {
		17: [[16, 50]],
	},
}


## match_ID(personid_2, id)（src: dream_v2_zh.lua:48635；单机 NetBattle==0 口径）
static func match_id(pid: int, tid: int, base: Dictionary = {}) -> bool:
	if pid == tid:
		return true
	if pid == 0:
		return int(base.get("畅想", -1)) == tid
	if pid == 615:
		var cx: int = int(base.get("畅想", -1))
		for pair in CLDY_PAIRS:
			if cx == int(pair[0]) and tid == int(pair[1]):
				return true
		return false
	return false

## match_BZ(personid_2, flag)（src: dream_v2_zh.lua:48734）；flag<0 等价原版 nil
static func match_bz(pid: int, flag: int, base: Dictionary = {}) -> bool:
	var std: int = int(base.get("标准", 0))
	if std <= 0 or pid != 0:
		return false
	if flag < 0:
		return true
	return std == flag

## match_ZJ(personid_2)（src: dream_v2_zh.lua:48776）+ CheckCouple（48791）
static func match_zj(pid: int, base: Dictionary = {}) -> bool:
	if pid == 0:
		return true
	var cx: int = int(base.get("畅想", -1))
	if COUPLE_ID.has(cx):
		for v in COUPLE_ID[cx]:
			if int(v) == pid:
				return true
	return false

## match_ID_awakened(personid_2, id, awkntimes)（src: dream_v2_zh.lua:48716-48724）
## 个人觉醒层数来自人物原始字段「个人觉醒」；awkntimes <= 个人觉醒 且 match_ID 成立
static func match_id_awakened(pid: int, tid: int, awkntimes: int, base: Dictionary = {}, personal_awk: int = 0) -> bool:
	if awkntimes > personal_awk:
		return false
	return match_id(pid, tid, base)

## TrueYD / TrueJD / TrueKD（src: dream_v2_zh.lua:49633-49655）
static func true_yd(u: Dictionary) -> int:
	var yd: int = int(u.get("poison", 0))
	var aux: int = int(u.get("aux_equip", -1))
	if aux == 207:
		yd += 100
	elif aux == 232:
		yd += 80
	return yd

static func true_jd(u: Dictionary) -> int:
	var jd: int = int(u.get("antidote", 0))
	if int(u.get("aux_equip", -1)) == 207:
		jd += 100
	return jd

static func true_kd(u: Dictionary) -> int:
	var kd: int = int(u.get("antipoison", 0))
	if int(u.get("aux_equip", -1)) == 207:
		kd += 100
	return kd

## TrueAQ(pid)（src: dream_v2_zh.lua:49656-49661）：暗器技巧；原版判定「暗器技巧==322」再 +20（照抄）
static func true_aq(u: Dictionary) -> int:
	var aq: int = int(u.get("hidden", 0))
	if aq == 322:
		aq += 20
	return aq

## 指令施术范围：原版 War_ExecuteMenu 的 step，再 limitX(step, 6, 15)
## src: dream_v2_zh.lua:165576-165585
##   用毒 = 截断(TrueYD / 25) + 5
##   解毒 = 截断(TrueJD / 100) + 6
##   医疗 = 截断(医疗能力 / 100) + 6
##   暗器 = 截断(TrueAQ / 25) + 5
static func command_step(kind: String, u: Dictionary) -> int:
	var step := 6
	if kind == "poison":
		step = int(float(true_yd(u)) / 25.0) + 5
	elif kind == "dec_poison":
		step = int(float(true_jd(u)) / 100.0) + 6
	elif kind == "doctor":
		step = int(float(int(u.get("heal", 0))) / 100.0) + 6
	elif kind == "anqi":
		step = int(float(true_aq(u)) / 25.0) + 5
	return clampi(step, 6, 15)

## 暗器范围特例 AQFZ（src: dream_v2_zh.lua:172703-172714）：7×7 范围投掷
##   ID153 恒可；ID83/588 且 辅助装备==322 且 暗器为 33/34/35（玉蜂针/冰魄银针/黑血神针）
static func anqi_aoe(actor: Dictionary, thing_id: int, base: Dictionary = {}) -> bool:
	var pid: int = int(actor.get("person_id", -1))
	if match_id(pid, 153, base):
		return true
	if match_id(pid, 83, base) or match_id(pid, 588, base):
		if int(actor.get("aux_equip", -1)) == 322 and thing_id in [33, 34, 35]:
			return true
	return false

## 暗器投掷倍率 WAR.AQBS（src: dream_v2_zh.lua:172732-172780）
##   默认 math.random(3)（1..3）；ID54/669 或 玉蜂针 对 430..439 敌方 → 6；ID54/669 掷金蛇锥(30) → 3
##   roll3 可注入 1..3 用于确定性测试
static func anqi_multiplier(actor_pid: int, target_pid: int, thing_id: int, base: Dictionary = {}, roll3: int = -1) -> int:
	var r3: int = roll3 if roll3 >= 1 and roll3 <= 3 else randi_range(1, 3)
	var is_54 := match_id(actor_pid, 54, base)
	var is_669 := match_id(actor_pid, 669, base)
	if is_54 or is_669:
		if thing_id == 30:
			return 3
		if thing_id == 33:
			if target_pid > 429 and target_pid < 440:
				return 6
			return r3
		return r3
	if thing_id == 33:
		if target_pid > 429 and target_pid < 440:
			return 6
		return r3
	return r3

## 暗器物品数值：加生命（伤害基数，负值）/ 加中毒解毒（带毒）
static func anqi_profile(item: Dictionary) -> Dictionary:
	var jy_v: Variant = item.get("jy", {})
	var jy: Dictionary = jy_v as Dictionary if jy_v is Dictionary else {}
	var fields_v: Variant = item.get("fields", {})
	var fields: Dictionary = fields_v as Dictionary if fields_v is Dictionary else {}
	return {
		"life": int(jy.get("加生命", fields.get("13", 0))),
		"poison": int(jy.get("加中毒解毒", fields.get("15", 0))),
		"name": str(item.get("name", "")),
	}

## War_AnqiHurt（src: dream_v2_zh.lua:164360-164408）
##   num_2 = 加生命/3 - Rnd(5)
##   目标受伤>19：<=50 加 加生命/5 - Rnd(3)，否则 加生命/4 - Rnd(3)；目标流血>19 同理
##   num_3 = 截断(num_2 - TrueAQ(攻)/4 + TrueAQ(守)/4)
##   受伤程度 += 截断(-num_3/6)；生命 += 截断(num_3 * AQBS)
##   ID129 且战号!=177 时保留 1 血；击杀：攻方战场经验 += 目标等级*5
##   加中毒解毒>0 且守方非「ID53 且觉醒>=1」：中毒 += limitX(截断(加中毒解毒 + TrueAQ(攻)/4) - 抗毒, 0, 200)
##   opts: base(Dictionary), warid(int), rnd5/3a/3b_override(int), bleed_rnd_override(int)
static func exec_anqi(actor: Dictionary, target: Dictionary, thing: Dictionary, aqbs: int, opts: Dictionary = {}) -> Dictionary:
	var life: int = int(thing.get("life", 0))
	var poison_v: int = int(thing.get("poison", 0))
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var rnd5: int = int(opts.get("rnd5_override", rnd(5)))
	var num2: float = float(life) / 3.0 - float(rnd5)
	var t_hurt: int = int(target.get("hurt_deg", 0))
	if t_hurt > 19:
		var r3: int = int(opts.get("rnd3_override", rnd(3)))
		if t_hurt <= 50:
			num2 += float(life) / 5.0 - float(r3)
		else:
			num2 += float(life) / 4.0 - float(r3)
	var t_bleed: int = int(target.get("bleed_deg", 0))
	if t_bleed > 19:
		var r3b: int = int(opts.get("bleed_rnd_override", rnd(3)))
		if t_bleed <= 50:
			num2 += float(life) / 5.0 - float(r3b)
		else:
			num2 += float(life) / 4.0 - float(r3b)
	var num3: int = int(num2 - float(true_aq(actor)) / 4.0 + float(true_aq(target)) / 4.0)
	var hurt_before: int = t_hurt
	target["hurt_deg"] = clampi(hurt_before + int(-float(num3) / 6.0), 0, 100)
	var hurt_added: int = int(target["hurt_deg"]) - hurt_before
	var hp_before: int = int(target.get("hp", 0))
	var max_hp: int = int(target.get("max_hp", hp_before))
	var dam: int = int(float(num3) * float(aqbs))
	target["hp"] = clampi(hp_before + dam, 0, maxi(max_hp, 0))
	var target_pid: int = int(target.get("person_id", -1))
	var warid: int = int(opts.get("warid", -1))
	if target_pid == 129 and warid != 177 and int(target["hp"]) <= 0:
		target["hp"] = 1
	var hp_after: int = int(target["hp"])
	var killed: bool = hp_after <= 0
	if killed:
		actor["war_exp"] = int(actor.get("war_exp", 0)) + int(target.get("level", 0)) * 5
	var poison_added := 0
	if poison_v > 0:
		var raw_v: Variant = target.get("raw_props", {})
		var raw: Dictionary = raw_v as Dictionary if raw_v is Dictionary else {}
		var personal_awk: int = int(raw.get("个人觉醒", 0))
		if not match_id_awakened(target_pid, 53, 1, base, personal_awk):
			var num4: int = int(float(poison_v) + float(true_aq(actor)) / 4.0)
			var num5: int = num4 - int(target.get("antipoison", 0))
			var num6: int = clampi(num5, 0, 200)
			var p_before: int = int(target.get("poison_deg", 0))
			target["poison_deg"] = clampi(p_before + num6, 0, 100)
			poison_added = int(target["poison_deg"]) - p_before
	return {
		"ok": true,
		"num3": num3,
		"aqbs": aqbs,
		"damage": hp_before - hp_after,
		"hp_after": hp_after,
		"hurt_added": hurt_added,
		"poison_added": poison_added,
		"killed": killed,
	}

## WarGetCouple 96426–96603。双方共用在场表，134战只排除129、607的攻防。
static func companion_bonus(actor_pid: int, units: Array, kind: String, base: Dictionary = {}, war: int = 0) -> int:
	var table: Dictionary = COMPANIONS.get(kind, {})
	var rows: Array = table.get(actor_pid, [])
	if actor_pid in [0, 615]:
		rows = []
		for role in table:
			if match_id(actor_pid, role, base) and not (war == 134 and role in [129,607] and kind in ["attack","defense"]):
				rows.append_array(table[role])
	elif war == 134 and actor_pid in [129,607] and kind in ["attack","defense"]:
		return 0
	if rows.is_empty():
		return 0
	var total := 0
	var net := int(base.get("NetBattle", 0)) == 1
	var counted := {}
	for u in units:
		if not u is Dictionary or not bool(u.get("alive", false)) or int(u.get("hp", 0)) <= 0:
			continue
		var pid := _unit_pid(u)
		if match_id(pid, 616, base):
			return 0
		for row in rows:
			if match_id(pid, int(row[0]), base):
				if net:
					if counted.has(row[0]):
						continue
					counted[row[0]] = true
				total += int(row[1])
	return total


static func refresh_companions(units: Array, base: Dictionary, war: int) -> Array:
	var speed_changed := []
	for u in units:
		var id := _unit_pid(u)
		u["atkjc"] = companion_bonus(id, units, "attack", base, war)
		u["defjc"] = companion_bonus(id, units, "defense", base, war)
		var speed := companion_bonus(id, units, "speed", base, war)
		if speed != int(u.get("spdjc", 0)):
			speed_changed.append(u)
		u["spdjc"] = speed
	return speed_changed


## ExecDoctor（src: dream_v2_zh.lua:96810-96862）：返回并写入治疗后的生命/受伤程度
##   opts: doc_bonus(int), match_zj(bool), target_in_team(bool), rnd5_override(int), pyz(int), base(Dictionary)
##   ID28 平一指「杀人明医」：WAR.PYZ≥1 时 add = 截断(医疗能力 × (1 + PYZ/10))（战斗态 GAME_WMAP）。
static func exec_doctor(actor: Dictionary, target: Dictionary, opts: Dictionary = {}) -> Dictionary:
	if int(actor.get("stamina", 0)) < 50:
		return {"ok": false, "reason": "体力不足50", "healed": 0, "ns_reduced": 0}
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var add: int = int(actor.get("heal", 0))
	# 96814–96829，伤重门槛只看基础医疗，平一指和同伴加成仅提升疗效。
	var value: int = int(target.get("hurt_deg", 0))
	if add + 20 < value:
		return {"ok": false, "reason": "伤重难医", "healed": 0, "ns_reduced": 0}
	var pyz_d: int = int(opts.get("pyz", actor.get("pyz", 0)))
	if pyz_d > 0 and match_id(_unit_pid(actor), 28, base):
		add = int(float(add) * (1.0 + float(pyz_d) / 10.0))
	add += int(opts.get("doc_bonus", 0))
	var add_2: float = float(add) - float(add) * float(value) / 200.0
	var roll5: int = int(opts.get("rnd5_override", rnd(5)))
	var add_3: int = int(add_2) + roll5
	var raw_heal: int = add_3
	var hp_div: int = maxi(1, int(target.get("hp_mult", 1)))
	if hp_div == 1 or bool(opts.get("match_zj", false)) or bool(opts.get("target_in_team", false)):
		raw_heal = add_3
	else:
		raw_heal = int(float(add_3) * 2.0)
	var hp_before: int = int(target.get("hp", 0))
	var max_hp: int = int(target.get("max_hp", hp_before + maxi(raw_heal, 0)))
	target["hp"] = clampi(hp_before + raw_heal, 0, maxi(max_hp, 0))
	var healed: int = int(target["hp"]) - hp_before
	var hurt_before: int = value
	var ns_cut: int = int(float(add_3) / 10.0)
	target["hurt_deg"] = maxi(0, hurt_before - ns_cut)
	return {"ok": true, "healed": healed, "raw_heal": raw_heal,
		"ns_reduced": hurt_before - int(target["hurt_deg"]), "add_3": add_3}

## ExecDecPoison（src: dream_v2_zh.lua:13241-13249）：返回并写入解毒后的中毒程度
##   add_2 = limitX(截断(解毒能力/3) + Rnd(10) - Rnd(10), 0, 原中毒程度)
static func exec_dec_poison(actor: Dictionary, target: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var add: int = int(actor.get("antidote", 0))
	var value: int = int(target.get("poison_deg", 0))
	if add + 20 < value:
		return {"ok": false, "reason": "毒深难解", "cured": 0}
	var r10a: int = int(opts.get("rnd10a_override", rnd(10)))
	var r10b: int = int(opts.get("rnd10b_override", rnd(10)))
	var add_2: int = clampi(int(float(add) / 3.0) + r10a - r10b, 0, value)
	var before: int = value
	target["poison_deg"] = clampi(before - add_2, 0, 100)
	return {"ok": true, "cured": before - int(target["poison_deg"])}

## War_PoisonHurt（src: dream_v2_zh.lua:96403-96425）：返回并写入施毒后的中毒程度
##   vv = (TrueYD(攻方) - TrueKD(守方) + POIJC*4) / 4，再减 守方内力/200
##   攻方非 BZ9 / 非 ID638 时，守方身上有武功108（百毒不侵）则归零
##   opts: poi_bonus(int), base(Dictionary)
static func exec_poison(actor: Dictionary, target: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var pid: int = int(actor.get("person_id", -1))
	var base_v: Variant = opts.get("base", {})
	var base: Dictionary = base_v as Dictionary if base_v is Dictionary else {}
	var kd_eff: int = true_kd(target) + drug_poison_resist(target)
	var vv: float = float(true_yd(actor) - kd_eff) / 4.0
	if int(opts.get("poi_bonus", 0)) > 0:
		vv += float(int(opts.get("poi_bonus", 0))) / 4.0
	var vv2: float = vv - float(int(target.get("mp", 0))) / 200.0
	if not match_bz(pid, 9, base) and not match_id(pid, 638, base):
		var raw_v: Variant = target.get("raw_props", {})
		var raw: Dictionary = raw_v as Dictionary if raw_v is Dictionary else {}
		for i in range(1, 11):
			if int(raw.get("武功%d" % i, 0)) == 108:
				vv2 = 0.0
				break
	var add: int = int(vv2)
	if add < 0:
		add = 0
	var before: int = int(target.get("poison_deg", 0))
	target["poison_deg"] = clampi(before + add, 0, 100)
	return {"ok": true, "added": int(target["poison_deg"]) - before, "raw": add}

## 特色指令查询（GRTS；src: 141902-142025 / 60184 / 60180）
## 仅 raw_props 特色指令==1 的角色可用；目前接入 565 镇静、4 虚弱，其余返回空名。
static func tgrts_command(u: Dictionary, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"id": 0, "name": "", "mode": ""}
	if u.is_empty():
		return out
	var rp: Dictionary = _raw_props(u)
	if int(rp.get("特色指令", u.get("特色指令", 0))) != 1:
		return out
	var pid: int = _unit_pid(u)
	if match_id(pid, 565, base):
		out["id"] = 565
		out["name"] = "镇静"
		out["mode"] = "zhenjing"
	elif match_id(pid, 4, base):
		out["id"] = 4
		out["name"] = "虚弱"
		out["mode"] = "xuruo"
	elif match_id(pid, 63, base):
		out["id"] = 63
		out["name"] = "青箫"
		out["mode"] = "qingxiao"
	elif match_id(pid, 74, base):
		out["id"] = 74
		out["name"] = "统率"
		out["mode"] = "tongshuai"
	elif match_id(pid, 88, base):
		out["id"] = 88
		out["name"] = "传功"
		out["mode"] = "chuangong"
	elif match_id(pid, 89, base):
		out["id"] = 89
		out["name"] = "气补"
		out["mode"] = "qibu"
	elif match_id(pid, 93, base):
		out["id"] = 93
		out["name"] = "冰雪"
		out["mode"] = "bingxue"
	elif match_id(pid, 53, base):
		out["id"] = 53
		out["name"] = "凌波"
		out["mode"] = "lingbo"
	elif match_id(pid, 25, base):
		out["id"] = 25
		out["name"] = "放血"
		out["mode"] = "fangxue"
	elif match_id(pid, 568, base):
		if int(u.get("melee_mode", 0)) == 1: return out
		out["id"] = 568
		out["name"] = "飞狐"
		out["mode"] = "feihu"
	elif match_id(pid, 578, base):
		out["id"] = 578
		out["name"] = "铃铛"
		out["mode"] = "lingdang"
	elif match_id(pid, 16, base):
		out["id"] = 16
		out["name"] = "群疗"
		out["mode"] = "qunliao"
	elif match_id(pid, 17, base):
		out["id"] = 17
		out["name"] = "施毒"
		out["mode"] = "shidu"
	elif match_id(pid, 49, base):
		out["id"] = 49
		out["name"] = "催符"
		out["mode"] = "cuifu"
	elif match_id(pid, 570, base):
		out["id"] = 570
		out["name"] = "引毒"
		out["mode"] = "yindu"
	elif match_id(pid, 12, base):
		out["id"] = 12
		out["name"] = "弥坚"
		out["mode"] = "laoer"
	elif match_id(pid, 59, base):
		out["id"] = 59
		out["name"] = "冰心"
		out["mode"] = "bingxin"
	elif match_id(pid, 669, base):
		out["id"] = 669
		out["name"] = "灵蛇"
		out["mode"] = "lingshe"
	elif match_id(pid, 579, base):
		out["id"] = 579
		out["name"] = "普照"
		out["mode"] = "puzhao"
	elif match_id(pid, 1, base):
		out["id"] = 1
		out["name"] = "追杀"
		out["mode"] = "zhuisha"
	elif match_id(pid, 160, base):
		out["id"] = 160
		out["name"] = "死战"
		out["mode"] = "sizhan"
	elif match_id(pid, 564, base):
		out["id"] = 564
		out["name"] = "回溯"
		out["mode"] = "huisuo"
	elif match_id(pid, 9, base):
		out["id"] = 9
		out["name"] = "挪移"
		out["mode"] = "nuoyi"
	elif match_id(pid, 50, base):
		out["id"] = 50
		out["name"] = "擒龙"
		out["mode"] = "qinlong"
	elif match_id(pid, 589, base):
		out["id"] = 589
		out["name"] = "傲寒"
		out["mode"] = "aohan"
	elif match_id(pid, 103, base):
		out["id"] = 103
		out["name"] = "控鹤"
		out["mode"] = "konghe"
	elif match_id(pid, 77, base) or (int(base.get("NetBattle", 0)) == 1 and ((pid > 501 and pid < 507) or (pid > 511 and pid < 517)) and int(rp.get("类型", 0)) == 2 and int(rp.get("编号", 0)) == 77):
		out["id"] = 77
		out["name"] = "慧心"
		out["mode"] = "huixin"
	elif match_id(pid, 625, base):
		if match_zj(pid, base):
			return tgrts_alt_command(u, base)
		out["id"] = 625
		out["name"] = "同寿"
		out["mode"] = "tongshou"
	elif match_id(pid, 26, base):
		out["id"] = 26
		out["name"] = "霸道"
		out["mode"] = "badao"
	elif match_id(pid, 106, base):
		out["id"] = 106
		out["name"] = "金到"
		out["mode"] = "jindao"
	elif match_id(pid, 155, base):
		out["id"] = 155
		out["name"] = "移形"
		out["mode"] = "yixing"
	elif match_id(pid, 156, base):
		out["id"] = 156
		out["name"] = "换位"
		out["mode"] = "huanwei"
	elif match_id(pid, 117, base):
		out["id"] = 117
		out["name"] = "长春"
		out["mode"] = "changchun"
	elif match_id(pid, 681, base):
		out["id"] = 681
		out["name"] = "真心"
		out["mode"] = "zhenxin"
	elif match_id(pid, 590, base):
		out["id"] = 590
		out["name"] = "共赴"
		out["mode"] = "gongfu"
	elif match_id(pid, 55, base):
		out["id"] = 55
		out["name"] = "哲别"
		out["mode"] = "zhebie"
	elif match_id(pid, 588, base):
		out["id"] = 588
		out["name"] = "石灰"
		out["mode"] = "shihui"
	elif match_id(pid, 683, base):
		out["id"] = 683
		out["name"] = "应援"
		out["mode"] = "yingyuan"
	elif match_id(pid, 646, base):
		out["id"] = 646
		out["name"] = "金针"
		out["mode"] = "jinzhen"
	elif match_id(pid, 118, base):
		out["id"] = 118
		out["name"] = "幻化"
		out["mode"] = "huanhua"
	elif match_id(pid, 87, base):
		out["id"] = 87
		out["name"] = "回眸"
		out["mode"] = "huimou"
	elif match_id(pid, 104, base):
		out["id"] = 104
		out["name"] = "易容"
		out["mode"] = "yirong"
	elif match_id(pid, 649, base):
		out["id"] = 649
		out["name"] = "御兽"
		out["mode"] = "yushou"
	elif match_id(pid, 56, base) or match_id(pid, 57, base):
		out["id"] = 57 if match_id(pid, 57, base) else 56
		out["name"] = "遁甲"
		out["mode"] = "dunjia"
	elif match_id(pid, 680, base):
		out["id"] = 680
		out["name"] = "饮酒"
		out["mode"] = "yinjiu"
	elif match_id(pid, 556, base):
		out["id"] = 556
		out["name"] = "法术"
		out["mode"] = "fashu"
	if int(base.get("NetBattle", 0)) == 1 and int(out.id) in [118,646,649]: # CC.NetNoTgrts 62797, 139838
		return {"id": 0, "name": "", "mode": ""}
	return out

# ---------------- Round 46 特色指令规则（群疗/施毒/催符/引毒/铃铛/蓄力判定） ----------------

## 9×9 范围（以行动者为中心，Chebyshev<=4）内活着的友方/敌方。
## src: dream_v2_zh.lua:145719-145777（群疗16/施毒17）；施毒跳过觉醒>=1 的 ID53。
static func tgrts_area_targets(actor: Dictionary, units: Array, friend: bool,
		exclude_awakened53: bool = false, base: Dictionary = {}) -> Array:
	var out: Array = []
	if actor.is_empty():
		return out
	var acell: Vector2i = actor.get("cell", Vector2i.ZERO)
	var ateam: String = String(actor.get("team", ""))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not bool(u.get("alive", false)):
			continue
		var same: bool = String(u.get("team", "")) == ateam
		if friend != same:
			continue
		var c: Vector2i = u.get("cell", Vector2i.ZERO)
		if absi(c.x - acell.x) > 4 or absi(c.y - acell.y) > 4:
			continue
		if exclude_awakened53 and match_id_awakened(_unit_pid(u), 53, 1, base, _personal_awakening(u)):
			continue
		out.append(u)
	return out

## 16 群疗：范围内友方（含自身）获得 L_HQNZL=40（每时序回血1+(max-hp)/50、内伤-1）
## src: dream_v2_zh.lua:144709-144753 / 145719-145747 / 174629-174637
static func apply_qunliao(actor: Dictionary, units: Array) -> Array:
	var hits: Array = tgrts_area_targets(actor, units, true, false)
	for uv in hits:
		var u: Dictionary = uv as Dictionary
		u["hqnzl"] = 40
	return hits

## 17 施毒：范围内敌方（排除觉醒>=1 的 ID53）获得 L_WNGZL=50（每时序毒+1、生命-(生命/350)）
## src: dream_v2_zh.lua:144663-144707 / 145748-145777 / 174620-174628
static func apply_shidu(actor: Dictionary, units: Array, base: Dictionary = {}) -> Array:
	var hits: Array = tgrts_area_targets(actor, units, false, true, base)
	for uv in hits:
		var u: Dictionary = uv as Dictionary
		u["wngzl"] = 50
	return hits

## 49 催符可作用目标：敌方的 ZSSF/种符潜伏（战前天罪 TZ_XZ_SSH）活体
static func tgrts_cuifu_targets(actor: Dictionary, units: Array) -> Array:
	var out: Array = []
	if actor.is_empty():
		return out
	var ateam: String = String(actor.get("team", ""))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not bool(u.get("alive", false)):
			continue
		if String(u.get("team", "")) == ateam:
			continue
		if bool(u.get("zssf", false)) or bool(u.get("tz_xz_ssh", false)):
			out.append(u)
	return out

## 49 催符：封穴 FXDS=min(50,old+25)（NilAdd(…,25,50)）、清 ZSSF/TZ_XZ_SSH、CSSF=20、
## 集气值 >995 钳到 995（src: 146367-146400）。CSSF 期间集气 ×0.9（147971-147973）、每时序 -1（174756-174758）。
static func apply_cuifu(actor: Dictionary, units: Array) -> Array:
	var hits: Array = tgrts_cuifu_targets(actor, units)
	for uv in hits:
		var u: Dictionary = uv as Dictionary
		u["seal_deg"] = mini(50, int(u.get("seal_deg", 0)) + 25)
		u.erase("zssf")
		u.erase("tz_xz_ssh")
		u["cssf"] = 20
		if float(u.get("atb", 0.0)) > 995.0:
			u["atb"] = 995.0
	return hits

## 570 引毒可作用目标：中毒程度==100 的活体敌方
static func tgrts_yindu_targets(actor: Dictionary, units: Array) -> Array:
	var out: Array = []
	if actor.is_empty():
		return out
	var ateam: String = String(actor.get("team", ""))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not bool(u.get("alive", false)):
			continue
		if String(u.get("team", "")) == ateam:
			continue
		if int(u.get("poison_deg", 0)) == 100:
			out.append(u)
	return out

## 570 引毒：生命 -100*limitX(血量翻倍,1,2)（最低留 1）、毒清零、集气值 -200（下限 -500）
## src: dream_v2_zh.lua:146833-146869 / 142026-142096
static func apply_yindu(actor: Dictionary, units: Array) -> Array:
	var hits: Array = tgrts_yindu_targets(actor, units)
	var results: Array = []
	for uv in hits:
		var u: Dictionary = uv as Dictionary
		var dmg: int = 100 * clampi(int(u.get("hp_mult", 1)), 1, 2)
		var hp_before: int = int(u.get("hp", 1))
		u["hp"] = maxi(1, hp_before - dmg)
		u["poison_deg"] = 0
		u["atb"] = maxf(-500.0, float(u.get("atb", 0.0)) - 200.0)
		results.append({"unit": u, "damage": mini(dmg, maxi(0, hp_before - 1))})
	return results

## 139647、142103、145780、161241。铃铛随机数从 1 开始，两位无常共享一次换位。
static func command_available(a: Dictionary, mode: String, units: Array = []) -> bool:
	if mode == "huanhua": return int(a.get("stamina",0)) >= 20 and int(a.get("mp",0)) >= 1000
	if mode == "cuifu":
		if int(a.get("stamina",0)) < 10 or int(a.get("mp",0)) < 1000: return false
		for u in units:
			if u.get("alive", false) and int(u.get("tz_xz_ssh",0)) == 1: return true
		return false
	if mode in ["lingdang", "yixing", "huanwei"] and int(a.get("zlxd", 0)) == 1: return false
	if mode == "bingxin": return not a.has("zlxd") and _personal_awakening(a) <= 14
	if mode == "puzhao": return not a.has("zlxd") and _personal_awakening(a) <= 11
	if mode == "badao": return int(a.get("xxnsbj", -1)) == 3 and not a.has("bd_rwx")
	if mode == "zhebie": return bool(zhebie_check(a).get("ok", false)) # 139579–139588
	if mode == "nuoyi" and int(a.get("stamina", 0)) < 20: return false
	return true

static func lingdang_shuffle(actor: Dictionary, units: Array, opts: Dictionary = {}) -> Dictionary:
	if actor.is_empty() or not command_available(actor, "lingdang"):
		return {"ok": false}
	var base: Dictionary = opts.get("base", {}) if opts.get("base", null) is Dictionary else {}
	var ateam: String = String(actor.get("team", ""))
	var self_roll_ov: int = int(opts.get("self_roll", -1))
	var enemy_roll_ov: int = int(opts.get("enemy_roll", -1))
	var ally_roll_ov: int = int(opts.get("ally_roll", -1))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not bool(u.get("alive", false)):
			continue
		if String(u.get("team", "")) == ateam:
			var ar: int = ally_roll_ov if ally_roll_ov > 0 else randi_range(1, 1000)
			u["atb"] = float(clampi(ar, 1, 1000))
		else:
			var er: int = enemy_roll_ov if enemy_roll_ov > 0 else randi_range(1, 1500)
			u["atb"] = float(clampi(er - 500, -499, 1000))
	var sr: int = self_roll_ov if self_roll_ov > 0 else randi_range(1, 700)
	actor["atb"] = float(clampi(300 + sr, 301, 1000))
	actor["defending"] = true
	actor["zlxd"] = -1 if match_zj(_unit_pid(actor), base) else 1
	return {"ok": true, "atb": float(actor["atb"]), "zlxd": int(actor["zlxd"])}

## War_ActupMenu 普通/89 男性分支的队友判定：BZ/ID556/非在队 必成功；在队者 JLSD(15,85)。
## src: dream_v2_zh.lua:147084-147144
static func actup_jlsd_ok(u: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> bool:
	if u.is_empty():
		return false
	var pid: int = _unit_pid(u)
	# 147086、147122：match_BZ(id) 不限标准主角的类型。
	if match_bz(pid, -1, base) or match_id(pid, 556, base):
		return true
	if not bool(u.get("is_party", String(u.get("team", "")) == "ally")):
		return true
	return passive_jlsd(u, 15, 85, base, int(opts.get("actup_roll100", -1)))

# ---------------- Round 47 特色指令：老而弥坚/冰心/灵蛇/普照/追杀/死战 ----------------

static func unit_awakening(u: Dictionary) -> int:
	return _personal_awakening(u)

static func add_unit_awakening(u: Dictionary, delta: int) -> int:
	if u.is_empty():
		return 0
	var nv: int = _personal_awakening(u) + delta
	var rp_v: Variant = u.get("raw_props", null)
	if rp_v is Dictionary:
		(rp_v as Dictionary)["个人觉醒"] = nv
	else:
		u["raw_props"] = {"个人觉醒": nv}
	u["personal_awakening"] = nv
	return nv

## 12 老而弥坚：每场一次（zlxd 未置），置 YWMJ=1；原版 War_TgrtsMenu return 70 = 自由行动不扣行动。
## src: 141690-141728 / 49676-49684 / 103757-103779 / 109914-109924 / 114345-114374 / 147296-147299
static func tgrts_laoer(u: Dictionary) -> Dictionary:
	if u.is_empty():
		return {"ok": false, "reason": "无可行动角色"}
	if int(u.get("zlxd", 0)) != 0:
		return {"ok": false, "reason": "每次战斗只能使用一次哦。"}
	u["zlxd"] = 1
	u["ywmj"] = 1
	return {"ok": true, "events": ["老而弥坚"]}

## 59 冰心：每场一次，个人觉醒<=14；ID59 自身觉醒+1；LNBX=100。
## src: 141730-141783 / 147899-147902 / 175128-175152
static func tgrts_bingxin(u: Dictionary, base: Dictionary = {}) -> Dictionary:
	if u.is_empty():
		return {"ok": false, "reason": "无可行动角色"}
	var pid: int = _unit_pid(u)
	if _personal_awakening(u) > 14:
		return {"ok": false, "reason": "你已超过限定次数，无法使用冰心。"}
	if int(u.get("zlxd", 0)) != 0:
		return {"ok": false, "reason": "每次战斗只能使用一次哦。"}
	if pid == 59:
		add_unit_awakening(u, 1)
	u["zlxd"] = 1
	u["lnbx"] = 100
	return {"ok": true, "events": ["冰心"]}

## 669 灵蛇：每场一次，个人觉醒<=14；JSLJ=200（原版 pid==699 才觉醒+1，照源保留）。
## src: 141785-141838 / 173785-175149
static func tgrts_lingshe(u: Dictionary, _base: Dictionary = {}) -> Dictionary:
	if u.is_empty():
		return {"ok": false, "reason": "无可行动角色"}
	var pid: int = _unit_pid(u)
	if _personal_awakening(u) > 14:
		return {"ok": false, "reason": "你已超过限定次数，无法使用灵蛇。"}
	if int(u.get("zlxd", 0)) != 0:
		return {"ok": false, "reason": "每次战斗只能使用一次哦。"}
	if pid == 699:
		add_unit_awakening(u, 1)
	u["zlxd"] = 1
	u["jslj"] = 200
	return {"ok": true, "events": ["灵蛇"]}

## 579 普照：每场一次，个人觉醒<=11；ID579 觉醒+1；我方全体 SYMBZ=100。
## src: 141840-141900 / 146940-146953 / 174944-174945
static func tgrts_puzhao(u: Dictionary, units: Array, base: Dictionary = {}) -> Dictionary:
	if u.is_empty():
		return {"ok": false, "reason": "无可行动角色"}
	var pid: int = _unit_pid(u)
	if _personal_awakening(u) > 11:
		return {"ok": false, "reason": "你已超过限定次数，无法使用普照。"}
	if int(u.get("zlxd", 0)) != 0:
		return {"ok": false, "reason": "每次战斗只能使用一次哦。"}
	if pid == 579:
		add_unit_awakening(u, 1)
	u["zlxd"] = 1
	var hits: Array = []
	var ateam: String = String(u.get("team", ""))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var uu: Dictionary = uv as Dictionary
		if bool(uu.get("alive", false)) and String(uu.get("team", "")) == ateam:
			uu["symbz"] = 100
			hits.append(uu)
	return {"ok": true, "hits": hits, "events": ["十一面遍照"]}

## 1 追杀：锁定敌方目标，ZSSDSX[目标]=80；攻击者 zssd_target_pid/zssd_count=0。
## src: 141475-141530 / 100090-100103 / 101598-101615 / 175107-175116
static func apply_zhuisha(actor: Dictionary, target: Dictionary) -> void:
	if actor.is_empty() or target.is_empty():
		return
	actor["zssd_target_pid"] = _unit_pid(target)
	actor["zssd_count"] = 0
	target["zssdsx"] = 80

## 160 死战：互锁标记 SZSDG[攻]=守方pid、SZSDF[守]=攻方pid；src: 145137-145152 / 100083-100093 / 114430-114436
static func apply_sizhan(actor: Dictionary, target: Dictionary) -> void:
	if actor.is_empty() or target.is_empty():
		return
	actor["szsdg"] = _unit_pid(target)
	target["szsdf"] = _unit_pid(actor)

static func touch_target_marks(actor: Dictionary, target: Dictionary) -> void:
	if actor.is_empty() or target.is_empty():
		return
	if int(actor.get("zssd_target_pid", -1)) == _unit_pid(target) and target.has("zssdsx"):
		if int(target.get("zssdsx", 0)) < 40:
			target["zssdsx"] = 40

## 清理已死亡/过期的追杀与死战标记（跨单位同步；src: 114430-114482 / 175107-175116）
static func sync_target_marks(units: Array) -> void:
	if units.is_empty():
		return
	var alive_by_pid: Dictionary = {}
	for uv in units:
		if uv is Dictionary and bool((uv as Dictionary).get("alive", false)):
			alive_by_pid[_unit_pid(uv as Dictionary)] = uv
	# pass 1: hunter marks whose target is dead / missing / expired
	for uv2 in units:
		if not (uv2 is Dictionary):
			continue
		var u: Dictionary = uv2 as Dictionary
		if not bool(u.get("alive", false)):
			continue
		if u.has("szsdg"):
			var tp: int = int(u.get("szsdg", -1))
			if tp < 0 or not alive_by_pid.has(tp):
				u.erase("szsdg")
		if u.has("zssd_target_pid"):
			var zt: int = int(u.get("zssd_target_pid", -1))
			var keep: bool = zt >= 0 and alive_by_pid.has(zt)
			if keep:
				var tu: Dictionary = alive_by_pid[zt] as Dictionary
				if not tu.has("zssdsx"):
					keep = false
			if not keep:
				u.erase("zssd_target_pid")
				u.erase("zssd_count")
	# pass 2: target-side marks without a live hunter link
	for uv3 in units:
		if not (uv3 is Dictionary):
			continue
		var u2: Dictionary = uv3 as Dictionary
		if u2.has("szsdf"):
			var hp_id: int = int(u2.get("szsdf", -1))
			var linked_sz: bool = false
			if hp_id >= 0 and alive_by_pid.has(hp_id):
				var hu: Dictionary = alive_by_pid[hp_id] as Dictionary
				if bool(hu.get("alive", false)) and int(hu.get("szsdg", -1)) == _unit_pid(u2):
					linked_sz = true
			if not linked_sz:
				u2.erase("szsdf")
		if u2.has("zssdsx"):
			var linked_zs: bool = false
			for hv in units:
				if hv is Dictionary and bool((hv as Dictionary).get("alive", false)) 						and int((hv as Dictionary).get("zssd_target_pid", -1)) == _unit_pid(u2):
					linked_zs = true
					break
			if not linked_zs:
				u2.erase("zssdsx")

## 击杀结算：ID1 击杀被追杀目标 → ZSCG=1、ZSCGJQ+2(上限10)、清除自身异常；并同步清理标记。
## src: 114482-114514
static func apply_target_mark_kill(actor: Dictionary, target: Dictionary, units: Array,
		base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"triggered": false, "events": []}
	if actor.is_empty() or target.is_empty():
		return out
	var tpid: int = _unit_pid(target)
	var apid: int = _unit_pid(actor)
	var evs: Array = []
	if match_id(apid, 1, base) and int(actor.get("zssd_target_pid", -1)) == tpid 			and target.has("zssdsx") and int(actor.get("zscg", 0)) == 0:
		actor["zscg"] = 1
		actor["zscgjq"] = mini(10, int(actor.get("zscgjq", 0)) + 2)
		actor.erase("bleed_deg")
		actor["seal_deg"] = 0
		actor["hurt_deg"] = 0
		actor["poison_deg"] = 0
		actor["ice_deg"] = 0
		actor["burn_deg"] = 0
		evs.append("千里追凶")
		out["triggered"] = true
	out["events"] = evs
	sync_target_marks(units)
	return out

## 12 老而弥坚死亡特例：HP>0 时，YWMJ==1 且受伤>=100 → YWMJ=2、HP=0；YWMJ==2 且仍存活 → HP=0。
## src: 114345-114374
static func apply_ywmj_fatality(u: Dictionary, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"killed": false, "line": ""}
	if u.is_empty() or not match_id(_unit_pid(u), 12, base):
		return out
	if int(u.get("hp", 0)) <= 0:
		return out
	var yw: int = int(u.get("ywmj", 0))
	if yw == 1 and int(u.get("hurt_deg", 0)) >= 100:
		u["ywmj"] = 2
		u["hp"] = 0
		out["killed"] = true
		out["line"] = "哈哈哈，痛快……痛……快！"
	elif yw == 2:
		u["hp"] = 0
		out["killed"] = true
	return out

## 59 冰心 LNBX 到期：曼哈顿距离<=8 的存活敌方获得 YFLW=30（玉蜂乱舞，停止/迟滞集气）
## src: 175128-175146（RealJL 176219-176235 为曼哈顿距离）
static func apply_lnbx_expire(actor: Dictionary, units: Array) -> Array:
	var hits: Array = []
	if actor.is_empty():
		return hits
	var acell: Vector2i = actor.get("cell", Vector2i.ZERO)
	var ateam: String = String(actor.get("team", ""))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if u == actor or not bool(u.get("alive", false)):
			continue
		if String(u.get("team", "")) == ateam:
			continue
		var c: Vector2i = u.get("cell", Vector2i.ZERO)
		if absi(c.x - acell.x) + absi(c.y - acell.y) <= 8:
			u["yflw"] = 30
			hits.append(u)
	return hits

## YFLW 期间单时序集气：jq=random(TimeAdd)；jq2=limitX(jq,5,random(TimeAdd))。src: 173800-175152
static func yflw_tick_gain(time_add: int, rnd_a: int = -1, rnd_b: int = -1) -> int:
	if time_add <= 0:
		return 0
	var a: int = rnd_a if rnd_a >= 1 and rnd_a <= time_add else randi_range(1, time_add)
	var b: int = rnd_b if rnd_b >= 1 and rnd_b <= time_add else randi_range(1, time_add)
	if a < 5:
		a = 5
	if b < a:
		a = b
	return a

## 669 灵蛇 JSLJ 集气判定：每时序 math.random(5)==2（1/5）额外 +1 倍 TimeAdd。
## src: 173785-173788
static func jslj_tick_proc(u: Dictionary, opts: Dictionary = {}) -> bool:
	if int(u.get("jslj", 0)) <= 0:
		return false
	var roll: int = int(opts.get("jslj_roll5", u.get("jslj_roll5_override", -1)))
	if roll < 1 or roll > 5:
		roll = randi_range(1, 5)
	return roll == 2

## 时序走火状态 WLID(jqid)（src: 188997-189173）
## 返回 0=正常（Lua false），1=LSQ 状态，2=逆运筋脉 104（未满足 107/ID58/BZ8/觉醒60），3=Lua true（走火入魔）
static func wlid_state(u: Dictionary, base: Dictionary = {}) -> int:
	if u.is_empty():
		return 0
	var pid: int = _unit_pid(u)
	var rp: Dictionary = _raw_props(u)
	if match_id(pid, 123, base):
		return 0
	if int(u.get("yyzq", 0)) != 0:
		return 0
	if int(u.get("lsq", 0)) > 0:
		return 1
	var awk: int = _personal_awakening(u)
	var burn35: bool = int(u.get("burn_deg", 0)) > 35
	var yflw: bool = int(u.get("yflw", 0)) > 0
	var gpbt: bool = int(rp.get("gpbt", u.get("gpbt", 0))) > 0
	var mp_type3: bool = int(rp.get("内力性质", u.get("mp_type", 0))) == 3
	var qpxg: int = int(rp.get("qpxg", u.get("qpxg", 0)))
	var awk48: bool = match_id_awakened(pid, 48, 1, base, awk)
	var inner_true: bool = yflw or gpbt or (mp_type3 and qpxg != 1)
	if passive_person_kf(u, 104):
		var special104: bool = passive_person_kf(u, 107) or match_id(pid, 58, base) \
			or match_bz(pid, 8, base) or match_id_awakened(pid, 60, 1, base, awk)
		if not special104:
			return 2
	if awk48:
		return 3 if inner_true else 0
	if burn35 or inner_true:
		return 3
	return 0

## WLID 非正常状态时单时序集气（src: 173800-173835）
## jq = random(TimeAdd)；jq2 = limitX(jq, 5, random(TimeAdd))；
##   1：1/3 再 -2*jq2；2：JLSD(0,20) → ID60 难度1/2/其它 +20/50/80，否则 +30，体力<20 清 tmp1000；
##   3(true)：JLSD(0,25) → 队内 +30，否则难度1/2/其它 +30/40/50。
## opts: base, rnd_a, rnd_b, roll3, jlsd_roll100, difficulty
static func wlid_tick_gain(time_add: int, state: int, u: Dictionary, opts: Dictionary = {}) -> int:
	if time_add <= 0:
		return 0
	var base: Dictionary = opts.get("base", {}) if opts.get("base", null) is Dictionary else {}
	var a: int = int(opts.get("rnd_a", -1))
	var b: int = int(opts.get("rnd_b", -1))
	if a < 1 or a > time_add:
		a = randi_range(1, time_add)
	if b < 1 or b > time_add:
		b = randi_range(1, time_add)
	if a < 5:
		a = 5
	if b < a:
		a = b
	var gain: int = a
	var pid: int = _unit_pid(u)
	var diff: int = int(opts.get("difficulty", base.get("难度", 1)))
	if state == 1:
		var r3: int = int(opts.get("roll3", randi_range(1, 3)))
		if r3 == 1:
			gain -= 2 * a
	elif state == 2:
		var r100: int = int(opts.get("jlsd_roll100", -1))
		if passive_jlsd(u, 0, 20, base, r100):
			if match_id(pid, 60, base):
				if diff == 1:
					gain += 20
				elif diff == 2:
					gain += 50
				else:
					gain += 80
			else:
				gain += 30
		if int(u.get("tmp1000", 0)) == 1 and int(u.get("stamina", 0)) < 20:
			u.erase("tmp1000")
	else:
		var r25: int = int(opts.get("jlsd_roll100", -1))
		if passive_jlsd(u, 0, 25, base, r25):
			var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
			if in_team:
				gain += 30
			elif diff == 1:
				gain += 30
			elif diff == 2:
				gain += 40
			else:
				gain += 50
	return gain

## 攻方强制命中来源：普照 SYMBZ / 死战锁定 / 追杀 4 层以上（src: 188806-188941）
static func force_hit_by_attacker(a: Dictionary, d: Dictionary, _base: Dictionary = {}) -> bool:
	if a.is_empty() or d.is_empty():
		return false
	var dpid: int = _unit_pid(d)
	if int(a.get("symbz", 0)) > 0:
		return true
	if a.has("szsdg") and int(a.get("szsdg", -1)) == dpid:
		return true
	if int(a.get("zssd_target_pid", -1)) == dpid and int(a.get("zssd_count", 0)) >= 4:
		return true
	return false

# ---------------- Round 48 特色指令：回溯/挪移/擒龙/傲寒/控鹤/慧心 ----------------

## 564 回溯：每场一次，个人觉醒<=14；ID564 觉醒+1；HUISUTIME=100；保存当前状态快照；自由行动。
## src: 141616-141688 / 175154-175173
static func tgrts_huisuo(u: Dictionary, base: Dictionary = {}) -> Dictionary:
	if u.is_empty():
		return {"ok": false, "reason": "无可行动角色"}
	var pid: int = _unit_pid(u)
	if _personal_awakening(u) > 14:
		return {"ok": false, "reason": "你已超过限定次数，无法回溯。"}
	if int(u.get("zlxd", 0)) != 0:
		return {"ok": false, "reason": "每次战斗只能使用一次哦。"}
	if pid == 564:
		add_unit_awakening(u, 1)
	u["zlxd"] = 1
	u["huisutime"] = 100
	u["huisusnap"] = {
		"hp": int(u.get("hp", 0)), "mp": int(u.get("mp", 0)),
		"stamina": int(u.get("stamina", 0)),
		"hurt_deg": int(u.get("hurt_deg", 0)), "poison_deg": int(u.get("poison_deg", 0)),
		"ice_deg": int(u.get("ice_deg", 0)), "burn_deg": int(u.get("burn_deg", 0)),
		"seal_deg": int(u.get("seal_deg", 0)),
		"bleed_deg": int(u.get("bleed_deg", 0)), "khcm": int(u.get("khcm", 0)),
	}
	return {"ok": true, "events": ["回溯"]}

## 589 傲寒：同阵营（除ID607）冰封 -50（match_zj 则 -100）；敌方（除ID607）冰封 + 施术者当前冰封值；
## 施术者生命 + 原冰封值×5。src: 144321-144369 / 145942-145957
static func apply_aohan(actor: Dictionary, units: Array, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"hits": [], "ice_self": 0, "healed": 0}
	if actor.is_empty():
		return out
	var ice_self: int = int(actor.get("ice_deg", 0))
	var clear_amt: int = 100 if match_zj(_unit_pid(actor), base) else 50
	var ateam: String = String(actor.get("team", ""))
	var hits: Array = []
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not bool(u.get("alive", false)):
			continue
		if match_id(_unit_pid(u), 607, base):
			continue
		if String(u.get("team", "")) == ateam:
			u["ice_deg"] = clampi(int(u.get("ice_deg", 0)) - clear_amt, 0, 100)
		else:
			u["ice_deg"] = clampi(int(u.get("ice_deg", 0)) + ice_self, 0, 100)
		hits.append(u)
	var hp_before: int = int(actor.get("hp", 0))
	var max_hp: int = maxi(1, int(actor.get("max_hp", hp_before)))
	actor["hp"] = clampi(hp_before + ice_self * 5, 0, max_hp)
	out["hits"] = hits
	out["ice_self"] = ice_self
	out["healed"] = int(actor["hp"]) - hp_before
	return out

## 103 控鹤：控制者 kkgz=目标pid；目标 kkgc=控制者pid（目标移动步数归零；控制者每时序耗内9，<=200解除）。
## src: 144321-144048? 实际 143978-144048 / 174009-174015 / 190505-190507 / 168571-168576
static func apply_konghe(controller: Dictionary, target: Dictionary) -> void:
	if controller.is_empty() or target.is_empty():
		return
	controller["kkgz"] = _unit_pid(target)
	target["kkgc"] = _unit_pid(controller)

static func clear_konghe(controller: Dictionary, units: Array) -> void:
	if controller.is_empty() or not controller.has("kkgz"):
		return
	var tpid: int = int(controller.get("kkgz", -1))
	var cpid: int = _unit_pid(controller)
	controller.erase("kkgz")
	for uv in units:
		if uv is Dictionary and _unit_pid(uv as Dictionary) == tpid \
				and int((uv as Dictionary).get("kkgc", -1)) == cpid:
			(uv as Dictionary).erase("kkgc")

static func sync_konghe(units: Array) -> void:
	if units.is_empty():
		return
	var alive_by_pid: Dictionary = {}
	for uv in units:
		if uv is Dictionary and bool((uv as Dictionary).get("alive", false)):
			alive_by_pid[_unit_pid(uv as Dictionary)] = uv
	for uv2 in units:
		if not (uv2 is Dictionary):
			continue
		var u: Dictionary = uv2 as Dictionary
		if not bool(u.get("alive", false)):
			if u.has("kkgz"):
				u.erase("kkgz")
			if u.has("kkgc"):
				u.erase("kkgc")
			continue
		if u.has("kkgz"):
			var tp: int = int(u.get("kkgz", -1))
			var ok: bool = tp >= 0 and alive_by_pid.has(tp)
			if ok:
				var tu: Dictionary = alive_by_pid[tp] as Dictionary
				if int(tu.get("kkgc", -1)) != _unit_pid(u):
					ok = false
			if not ok:
				u.erase("kkgz")
	for uv3 in units:
		if not (uv3 is Dictionary):
			continue
		var u2: Dictionary = uv3 as Dictionary
		if not bool(u2.get("alive", false)) or not u2.has("kkgc"):
			continue
		var cp: int = int(u2.get("kkgc", -1))
		var ok2: bool = cp >= 0 and alive_by_pid.has(cp)
		if ok2:
			var cu: Dictionary = alive_by_pid[cp] as Dictionary
			if int(cu.get("kkgz", -1)) != _unit_pid(u2):
				ok2 = false
		if not ok2:
			u2.erase("kkgc")

## 77 慧心：HXID 解析（单机：标准>0 且 人物625 声望==20 → HXID=0；否则 -1）。
## 要求施术者生命>500、内伤<50。src: 142112-142232 / 48734-48749
static func huixin_resolve(pid: int, base: Dictionary, caster: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": false, "target_pid": -1, "reason": "未满足发动条件"}
	if match_zj(pid, base):
		return out
	var netb: int = int(base.get("NetBattle", 0))
	var hxid: int = -1
	if int(base.get("标准", 0)) > 0 and int(base.get("人物625声望", base.get("声望625", 0))) == 20 and netb == 0:
		hxid = 0
	if netb == 1:
		if pid > 501 and pid < 507:
			hxid = 501
		if pid > 511 and pid < 517:
			hxid = 511
		# match_BZ 48750–48761 按联机主角槽位的角色类型判定。
		if int(base.get("人物%d类型" % hxid, 0)) != 1:
			return out
	if hxid == -1:
		return out
	if int(caster.get("hp", 0)) <= 500 or int(caster.get("hurt_deg", 0)) >= 50:
		return out
	out["ok"] = true
	out["target_pid"] = hxid
	return out

static func apply_huixin(caster: Dictionary, target: Dictionary) -> void:
	if caster.is_empty() or target.is_empty():
		return
	caster["hp"] = 1
	caster["hurt_deg"] = 100
	caster["atb"] = -500.0
	caster["seal_deg"] = 20
	target["hp"] = int(target.get("max_hp", target.get("hp", 1)))
	target["hurt_deg"] = 0
	target["seal_deg"] = 0
	target["rage"] = 100
	target["atb"] = 999.0

# ---------------- Round 49 特色指令：同寿/霸道/金到/移形/换位 ----------------

# 103595–103645. Book and nature bonuses truncate independently.
# 97287–97318/115504–115509、127933–127964/138737–138742。
# 气攻气防都数原始等级达到900的槽，越女剑法威力才要求990且排除本招。
static func aqing_base_qi(u: Dictionary) -> int:
	if not bool(u.get("is_party", u.get("team", "") == "ally")):
		return 2000
	var props := _raw_props(u)
	var total := 0
	for slot in range(1, 13):
		if int(props.get("武功等级%d" % slot, 0)) >= 900:
			total += 200
	return total

static func aqing_combat_value(u: Dictionary, value: float, base: Dictionary, attacking: bool, qi: bool) -> float:
	if not match_id(_unit_pid(u),624,base):
		return value
	var books := int(base.get("天书数量",0))
	var direction := 1.0 if attacking or qi else -1.0
	if books > 0:
		value = float(int(value * (1.0 + direction * 0.01 * books)))
	if unit_neili_nature(u) == (0 if attacking else 1):
		value = float(int(value * (1.0 + direction * 0.1)))
	return value

static func unit_neili_nature(u: Dictionary) -> int:
	var rp: Dictionary = _raw_props(u)
	if rp.has("内力性质"):
		return int(rp.get("内力性质", 2))
	return int(u.get("nx", u.get("内力性质", 2)))

static func set_unit_neili_nature(u: Dictionary, val: int) -> void:
	if u.is_empty():
		return
	var rp: Dictionary = _raw_props(u)
	rp["内力性质"] = val
	if u.has("nx"):
		u["nx"] = val

## 107168-107229。只在战斗副本卸下武器，实际装备栏与物品表留到战后核验。
static func apply_whip_disarm(a: Dictionary, d: Dictionary, hurt: float, base: Dictionary, opts: Dictionary = {}) -> Dictionary:
	if hurt <= 30.0 or (a.get("team") == d.get("team") and int(opts.get("nzqk", 0)) <= 0 and not bool(d.get("tblj", false))):
		return {}
	var ok := passive_jlsd(a, 30, 50, base, int(opts.get("jx_roll", -1)))
	if not ok:
		ok = passive_jlsd(a, 40, 70, base, int(opts.get("jx_ng_roll", -1))) and passive_person_kf(a, 107)
	if not ok:
		ok = passive_jlsd(a, 40, 60, base, int(opts.get("jx_78_roll", -1))) and match_id(_unit_pid(a), 78, base)
	if not ok:
		return {}
	var rp := _raw_props(d)
	var weapon := int(rp.get("武器", d.get("weapon", -1)))
	if weapon == -1:
		return {"event": "手无寸铁", "unarmed": true}
	d["jxjl"] = weapon
	d["jxzt"] = 50
	rp["武器"] = -1
	if d.has("weapon"):
		d["weapon"] = -1
	return {"event": "白蟒鞭法·缴械", "counter": weapon == 49 and match_id(_unit_pid(d), 69, base)}

## 175287-175299 / 121969-121976。被换装或旧武器另有使用人时不得覆盖。
static func restore_disarm(u: Dictionary, ctx: Variant = null) -> bool:
	var weapon := int(u.get("jxjl", -1))
	u.erase("jxjl")
	u.erase("jxzt")
	var rp := _raw_props(u)
	if weapon < 0 or int(rp.get("武器", 0)) != -1:
		return false
	var pid := _unit_pid(u)
	if ctx != null:
		if ctx.persons.has(pid) and int(ctx.persons[pid].get("武器", -1)) not in [-1, weapon]:
			return false
		if ctx.things.has(weapon) and int(ctx.things[weapon].get("使用人", -1)) not in [-1, pid]:
			return false
	rp["武器"] = weapon
	if u.has("weapon"):
		u["weapon"] = weapon
	return true

## 173554-173715：只有原本为 3 的内力按时序轮转，霸道的 XXNS 计时器本身不能证明原性质。
# Lua 103129–103260. Both mixed-nature penalties check the attacker's QPXG.
static func xixing_nature_damage(a: Dictionary, d: Dictionary, hurt: float, base: Dictionary = {}) -> float:
	var an := unit_neili_nature(a) if int(a.get("xxnsbj", -1)) == 3 else -1
	var dn := unit_neili_nature(d) if int(d.get("xxnsbj", -1)) == 3 else -1
	if an == 0:
		var ap := match_id(_unit_pid(a), 26, base)
		var ag := passive_curr_ng(a, 88, base)
		if ap or ag:
			hurt = float(int(hurt * (1.2 if ap and ag else 1.1)))
	if dn == 1:
		var dp := match_id(_unit_pid(d), 26, base)
		var dg := passive_curr_ng(d, 88, base)
		if dp or dg:
			hurt = float(int(hurt * (0.8 if dp and dg else 0.9)))
	if int(a.get("qpxg", 0)) != 1:
		if an == 3:
			hurt = float(int(hurt * 0.9))
		if dn == 3:
			hurt = float(int(hurt * 1.1))
	return hurt

static func roll_xixing_nature(u: Dictionary, base: Dictionary, opts: Dictionary = {}) -> void:
	if u.has("xxns") or not bool(u.get("alive", true)):
		return
	if unit_neili_nature(u) == 3:
		u["xxnsbj"] = 3
	if int(u.get("xxnsbj", -1)) != 3:
		return
	var pid := _unit_pid(u)
	if match_id(pid, 35, base) and not passive_person_kf(u, 88):
		u["xxns"] = 999
		return
	var cap := 100
	if match_bz(pid, 8, base) or int(u.get("qpxg", 0)) == 1 or passive_person_kf(u, 101) \
			or match_id_awakened(pid, 38, 1, base, _personal_awakening(u)):
		cap = 90
	var roll := int(opts.get("xxns_roll", -1))
	if roll < 1 or roll > cap:
		roll = randi_range(1, cap)
	var threshold := 36 if passive_curr_ng(u, 106, base) else (56 if passive_curr_ng(u, 107, base) else 46)
	var nature := 0 if roll < threshold else (1 if roll < 91 else 3)
	set_unit_neili_nature(u, nature)
	if nature == 3:
		u["xxns"] = 30
	elif match_id(pid, 26, base):
		u["xxns"] = 50
	elif match_id(pid, 35, base):
		u["xxns"] = 45
	else:
		u["xxns"] = 30 + randi_range(1, 20)

## 26 霸道：体力>20；选择阴/阳；改内力性质，特色指令置0，XXNS=300、BD_RWX=2。
## 300 时序后转调和、XXNS=50、BD_RWX=1；再过 50 时序恢复特色指令=1。src: 146729-146760 / 175220-175249
static func apply_badao(u: Dictionary, choice: int) -> Dictionary:
	if u.is_empty() or not command_available(u, "badao"):
		return {"ok": false}
	var nat: int = 1 if choice == 1 else 0
	set_unit_neili_nature(u, nat)
	var rp: Dictionary = _raw_props(u)
	rp["特色指令"] = 0
	if u.has("特色指令"):
		u["特色指令"] = 0
	u["xxns"] = 300
	u["bd_rwx"] = 2
	return {"ok": true, "nature": nat, "events": ["霸道"]}

static func _base_has_item(base: Dictionary, tid: int) -> bool:
	for i in range(1, 401):
		if int(base.get("物品%d" % i, -1)) == tid:
			return true
	return false

static func normal_hp_factor(diff: int) -> int:
	if diff < 3:
		return 201
	if diff < 5:
		return 301
	if diff < 7:
		return 501
	return 801 if diff == 7 else 0

## 625 同寿：单机条件/生命折算/等级门槛；src: 142259-142470 / 142512-142526
static func tongshou_zmhp(u: Dictionary, base: Dictionary = {}) -> int:
	var hp_mult: int = maxi(1, int(u.get("hp_mult", 1)))
	var zmhp: int = int(float(int(u.get("hp", 0))) / float(hp_mult))
	if int(u.get("hp_normal_count", 0)) == 1:
		zmhp -= int(u.get("hp_normal_bonus", normal_hp_factor(int(base.get("难度", 1)))))
	return zmhp

static func tongshou_check(u: Dictionary, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件", "zmhp": 0}
	if u.is_empty():
		return out
	var pid: int = _unit_pid(u)
	var is_zj: bool = match_zj(pid, base)
	if is_zj:
		var req: bool = _base_has_item(base, 43) \
			or (_base_has_item(base, 37) and _base_has_item(base, 283)) \
			or int(base.get("NetBattle", 0)) == 1
		if not req:
			return out
	var fame: int = int(base.get("人物625声望", base.get("声望625", 0)))
	var csxz: int = 20 if fame == 10 else 10
	if int(u.get("zlxd", 0)) != 0:
		out["reason"] = "每次战斗只能使用一次哦。"
		return out
	if csxz < _personal_awakening(u):
		out["reason"] = "不要命了么，你已经承受不了了。"
		return out
	var zmhp: int = tongshou_zmhp(u, base)
	if zmhp <= 500 or int(u.get("hurt_deg", 0)) >= 50:
		return out
	out["ok"] = true
	out["zmhp"] = zmhp
	return out

static func apply_tongshou(caster: Dictionary, target: Dictionary, base: Dictionary = {},
		units: Array = []) -> Dictionary:
	var out: Dictionary = {"ok": false, "events": []}
	var chk: Dictionary = tongshou_check(caster, base)
	if not bool(chk.get("ok", false)):
		out["reason"] = String(chk.get("reason", "未满足发动条件"))
		return out
	var pid: int = _unit_pid(caster)
	var zmhp: int = mini(999, int(chk.get("zmhp", 0)))
	target["poison_deg"] = clampi(int(target.get("poison_deg", 0)) + 50, 0, 100)
	target["hurt_deg"] = clampi(int(target.get("hurt_deg", 0)) + 50, 0, 100)
	target["seal_deg"] = mini(50, int(target.get("seal_deg", 0)) + 25)
	target["hp"] = maxi(0, int(target.get("hp", 0)) - zmhp)
	target["atb"] = clampf(float(target.get("atb", 0.0)) - 500.0, -500.0, 1000.0)
	var is_zj: bool = match_zj(pid, base)
	var fame: int = int(base.get("人物625声望", base.get("声望625", 0)))
	if match_id(pid, 625, base) and not is_zj:
		add_unit_awakening(caster, 1)
		if fame == 10 and int(base.get("NetBattle", 0)) == 0:
			for uv in units:
				if uv is Dictionary and _unit_pid(uv as Dictionary) == 0:
					(uv as Dictionary)["rage"] = 100
		var red: int = 25 if fame == 10 else 50
		var hpm: int = maxi(1, int(caster.get("hp_mult", 1)))
		caster["max_hp"] = maxi(1, int(caster.get("max_hp", 1)) - red * hpm)
		# 142410-142435：只给真实施术者记一次战外代价，战内倍率不能带回存档。
		caster["tongshou_cost"] = red
	caster["hp"] = 1
	if not is_zj:
		caster["hurt_deg"] = 100
		caster["seal_deg"] = 20
	caster["zlxd"] = 1
	caster["atb"] = -500.0
	out["ok"] = true
	out["zmhp"] = zmhp
	out["events"] = ["天地同寿"]
	return out

# ---------------- Round 50 特色指令：长春/真心/共赴/哲别/石灰 ----------------

static func _resolve_hxid(pid: int, base: Dictionary, fame_req: int, allow_cx53: bool = false) -> int:
	var netb: int = int(base.get("NetBattle", 0))
	var hxid: int = -1
	if netb == 0:
		if int(base.get("标准", 0)) > 0 and int(base.get("人物625声望", base.get("声望625", 0))) == fame_req:
			hxid = 0
		elif allow_cx53 and int(base.get("畅想", -1)) == 53:
			hxid = 0
	else:
		if pid > 501 and pid < 507:
			hxid = 501
		if pid > 511 and pid < 517:
			hxid = 511
	return hxid

static func _scale_combat_stats(u: Dictionary, mult: float) -> void:
	u["atk"] = int(float(int(u.get("atk", 0))) * mult)
	u["def"] = int(float(int(u.get("def", 0))) * mult)
	u["agi"] = int(float(int(u.get("agi", 0))) * mult)

## 145075 / 174775-174897。形态更替时同时切换人物表、头像及战斗贴图缓存。
static func _changchun_form(u: Dictionary, head: int) -> void:
	var rp := _raw_props(u)
	rp["头像代号"] = head
	u["head_id"] = str(head)
	u["fight_id"] = str(head)
	u["fight"] = "fight%03d" % head

static func restore_changchun(u: Dictionary) -> void:
	if int(u.get("htfl_count", 0)) < 1:
		return
	for stat in ["atk", "def", "agi"]:
		if u.has("htfl_base_" + stat):
			u[stat] = u["htfl_base_" + stat]
			u.erase("htfl_base_" + stat)
	_changchun_form(u, 117)
	var rp := _raw_props(u)
	rp["特色指令"] = 1
	rp["天赋外功3"] = 0
	for key in ["特色指令", "天赋外功3"]:
		if u.has(key):
			u[key] = rp[key]
	for key in ["htfl_count", "htfl_buff", "htfl1"]:
		u.erase(key)

## 117 长春：每场一次（htfl1 未置）；需体力>=30、内力>=1000；耗体力10内力500；三维×0.7；
## 每次 Buff_HTFL 到期按 次数 1→2→3→4→5→6 交替 ×1.6/×0.7，第6次置天赋外功3=101。
## src: 145007-145098 / 174759-174907
static func tgrts_changchun(u: Dictionary, base: Dictionary = {}) -> Dictionary:
	if u.is_empty():
		return {"ok": false, "reason": "无可行动角色"}
	if u.has("htfl1"):
		return {"ok": false, "reason": "未满足发动条件"}
	if int(u.get("stamina", 0)) < 30 or int(u.get("mp", 0)) < 1000:
		return {"ok": false, "reason": "条件不足（长春需体力≥30、内力≥1000）"}
	var rp: Dictionary = _raw_props(u)
	var shizhan: int = int(rp.get("实战", u.get("war_exp", 0)))
	var bhsx: int = 20 if _personal_awakening(u) >= 10 else 0
	var buff_t: int = 100 - int(float(shizhan) / 10.0) - bhsx
	u["stamina"] = clampi(int(u.get("stamina", 0)) - 10, 0, 100)
	u["mp"] = clampi(int(u.get("mp", 0)) - 500, 0, int(u.get("mp_max", u.get("mp", 0))))
	u["htfl1"] = 1
	u["htfl_count"] = 1
	u["htfl_buff"] = buff_t
	u["htfl_base_atk"] = int(u.get("atk", 0))
	u["htfl_base_def"] = int(u.get("def", 0))
	u["htfl_base_agi"] = int(u.get("agi", 0))
	_changchun_form(u, 650)
	_scale_combat_stats(u, 0.7)
	rp["特色指令"] = 0
	if u.has("特色指令"):
		u["特色指令"] = 0
	u["defending"] = true
	return {"ok": true, "events": ["长春"]}

static func changchun_tick(u: Dictionary) -> bool:
	if u.is_empty() or not u.has("htfl_buff"):
		return false
	var b: int = int(u.get("htfl_buff", 0)) - 1
	if b >= 1:
		u["htfl_buff"] = b
		return false
	var cnt: int = int(u.get("htfl_count", 1))
	if cnt >= 6:
		u.erase("htfl_buff")
		return false
	cnt += 1
	u["htfl_count"] = cnt
	_changchun_form(u, 651 if cnt == 6 else (117 if cnt % 2 == 0 else 650))
	var rp: Dictionary = _raw_props(u)
	var shizhan: int = int(rp.get("实战", u.get("war_exp", 0)))
	var bhsx: int = 20 if _personal_awakening(u) >= 10 else 0
	var new_buff: int = 100 - int(float(shizhan) / 10.0) - bhsx
	if cnt == 6:
		u.erase("htfl_buff")
		_scale_combat_stats(u, 1.6)
		rp["天赋外功3"] = 101
		if u.has("天赋外功3"):
			u["天赋外功3"] = 101
	elif cnt == 2 or cnt == 4:
		u["htfl_buff"] = new_buff
		_scale_combat_stats(u, 1.6)
	elif cnt == 3 or cnt == 5:
		u["htfl_buff"] = new_buff
		_scale_combat_stats(u, 0.7)
	else:
		u["htfl_buff"] = new_buff
	return true

## 681 真心：标准>0 且 人物625声望==30（或畅想53）→ 目标主角(0)；需非虚弱、HP>500、内伤<50；
## 施术者 zy_mwq=70、xrzt=100；目标 jh_mwq=70；耗体力10内力150。src: 142608-142758 / 173717-173770
static func zhenxin_check(caster: Dictionary, base: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": false, "target_pid": -1, "reason": "未满足发动条件"}
	if caster.is_empty():
		return out
	var pid: int = _unit_pid(caster)
	if match_zj(pid, base):
		return out
	var hxid: int = _resolve_hxid(pid, base, 30, true)
	if hxid == -1:
		return out
	if not (match_bz(hxid, -1, base) or match_id(hxid, 53, base)):
		return out
	if int(caster.get("xrzt", 0)) > 0:
		out["reason"] = "你现在还在虚弱状态无法使用指令"
		return out
	if int(caster.get("hp", 0)) <= 500 or int(caster.get("hurt_deg", 0)) >= 50:
		return out
	out["ok"] = true
	out["target_pid"] = hxid
	return out

static func apply_zhenxin(caster: Dictionary, target: Dictionary, _base: Dictionary = {}) -> Dictionary:
	if caster.is_empty() or target.is_empty():
		return {"ok": false}
	caster["stamina"] = clampi(int(caster.get("stamina", 0)) - 10, 0, 100)
	caster["mp"] = clampi(int(caster.get("mp", 0)) - 150, 0, int(caster.get("mp_max", caster.get("mp", 0))))
	caster["zy_mwq"] = 70
	caster["xrzt"] = 100
	target["jh_mwq"] = 70
	return {"ok": true, "events": ["温柔真心"]}

static func zhenxin_tick(units: Array, base: Dictionary = {}) -> Array:
	var changed: Array = []
	if units.is_empty():
		return changed
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not bool(u.get("alive", false)) or not u.has("zy_mwq"):
			continue
		var pid: int = _unit_pid(u)
		var hxid: int = _resolve_hxid(pid, base, 30, true)
		if hxid == -1:
			continue
		var src: Dictionary = {}
		for tv in units:
			if tv is Dictionary and bool((tv as Dictionary).get("alive", false)) \
					and _unit_pid(tv as Dictionary) == hxid:
				src = tv as Dictionary
				break
		var src_hp: int = int(src.get("hp", 0)) if not src.is_empty() else 0
		if src_hp > 0:
			# 转移封穴 NilAdd(目标, 源, 50)、源清空（src: 173748-173751；Round 87 封穴字段统一）
			var sseal: int = int(src.get("seal_deg", 0))
			if sseal > 0:
				var s_new: int = mini(50, int(u.get("seal_deg", 0)) + sseal)
				u["seal_deg"] = maxi(0, s_new)
				src["seal_deg"] = 0
			var sh: int = int(src.get("hurt_deg", 0))
			if sh > 0:
				u["hurt_deg"] = clampi(int(u.get("hurt_deg", 0)) + sh, 0, 100)
				src["hurt_deg"] = 0
			var sb: int = int(src.get("burn_deg", 0))
			if sb > 0:
				u["burn_deg"] = clampi(int(u.get("burn_deg", 0)) + sb, 0, 100)
				src["burn_deg"] = 0
			var si: int = int(src.get("ice_deg", 0))
			if si > 0:
				u["ice_deg"] = clampi(int(u.get("ice_deg", 0)) + si, 0, 100)
				src["ice_deg"] = 0
			var sp: int = int(src.get("poison_deg", 0))
			if sp > 0:
				u["poison_deg"] = clampi(int(u.get("poison_deg", 0)) + sp, 0, 100)
				# 原版源码缺陷：未清源中毒，反而再次将源冰封置 0
				src["ice_deg"] = 0
			changed.append(u)
		var dec: int = int(u.get("zy_mwq", 0)) - 1
		if dec < 1:
			u.erase("zy_mwq")
		else:
			u["zy_mwq"] = dec
	return changed

## 590 共赴：标准>0 且 人物625声望==40 → 目标主角(0)；需 HP>500、内伤<20、无 zl_lwx；
## 施术者与目标 zl_lwx=100；耗体力10内力150。src: 142765-142916 / 159911-159914 / 174909-174927
static func gongfu_check(caster: Dictionary, base: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": false, "target_pid": -1, "reason": "未满足发动条件"}
	if caster.is_empty():
		return out
	var pid: int = _unit_pid(caster)
	if match_zj(pid, base):
		return out
	var hxid: int = _resolve_hxid(pid, base, 40, false)
	if hxid == -1:
		return out
	if not match_bz(hxid, -1, base):
		return out
	if caster.has("zl_lwx"):
		out["reason"] = "共赴状态不能重复使用指令"
		return out
	if int(caster.get("hp", 0)) <= 500 or int(caster.get("hurt_deg", 0)) >= 20:
		return out
	out["ok"] = true
	out["target_pid"] = hxid
	return out

static func apply_gongfu(caster: Dictionary, target: Dictionary, _base: Dictionary = {}) -> Dictionary:
	if caster.is_empty() or target.is_empty():
		return {"ok": false}
	caster["stamina"] = clampi(int(caster.get("stamina", 0)) - 10, 0, 100)
	caster["mp"] = clampi(int(caster.get("mp", 0)) - 150, 0, int(caster.get("mp_max", caster.get("mp", 0))))
	caster["zl_lwx"] = 100
	target["zl_lwx"] = 100
	return {"ok": true, "events": ["共赴患难"]}

## 55 哲别：需副手47、武功1 非空、未处于哲别状态；置 zbss=100，保存原武功2并把武功2变为171。
## 期间攻击无视距离损耗；普通武功 60% 强制命中，武功171 必定命中。src: 144379-144408 / 98315-98322 / 136088-136118
static func zhebie_check(u: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件"}
	if u.is_empty():
		return out
	var rp: Dictionary = _raw_props(u)
	if int(rp.get("武功2", 0)) == 171 or int(u.get("zbss", 0)) > 0:
		out["reason"] = "你已经发动指令"
		return out
	if u.has("zbss_jl") and int(u.get("zbss_jl", 0)) != 0:
		out["reason"] = "你已经发动指令"
		return out
	if int(rp.get("副手", u.get("offhand", -1))) != 47:
		out["reason"] = "需装备副手47"
		return out
	if int(rp.get("武功1", 0)) == 0:
		out["reason"] = "武功1为空"
		return out
	out["ok"] = true
	return out

static func apply_zhebie(u: Dictionary) -> Dictionary:
	var chk: Dictionary = zhebie_check(u)
	if not bool(chk.get("ok", false)):
		return chk
	var rp: Dictionary = _raw_props(u)
	u["zbss_jl"] = int(rp.get("武功2", 0))
	u["zbss"] = 100
	rp["武功2"] = 171
	return {"ok": true, "events": ["哲别"], "slot": 2, "skill_id": 171,
		"raw_level": int(rp.get("武功等级2", 0))}

## 588 石灰：9×9 内其他存活单位 buff_lime=70、中毒100、灼烧50（主运内功133清除）；
## 实战>=500 时序时自身中毒100/灼烧50/HP=1；否则自身倒下。src: 144791-144875 / 145673-145718
static func apply_shihui(actor: Dictionary, units: Array, sxtj: int) -> Dictionary:
	var out: Dictionary = {"hits": [], "survived": false, "self_killed": false}
	if actor.is_empty():
		return out
	var ac: Vector2i = actor.get("cell", Vector2i.ZERO)
	var hits: Array = []
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if u == actor or not bool(u.get("alive", false)):
			continue
		var c: Vector2i = u.get("cell", Vector2i.ZERO)
		if absi(c.x - ac.x) > 4 or absi(c.y - ac.y) > 4:
			continue
		u["buff_lime"] = 70
		u["poison_deg"] = 100
		u["burn_deg"] = 50
		var rp: Dictionary = _raw_props(u)
		if int(rp.get("主运内功", 0)) == 133:
			rp["主运内功"] = 0
			u["curr_ng"] = 0
		hits.append(u)
	out["hits"] = hits
	actor["stamina"] = clampi(int(actor.get("stamina", 0)) - 30, 0, 100)
	if sxtj >= 500:
		actor["poison_deg"] = 100
		actor["burn_deg"] = 50
		actor["hp"] = 1
		out["survived"] = true
	else:
		actor["hp"] = 0
		out["self_killed"] = true
	return out

## War_ExecuteMenu_Sub 尾部行动消耗（src: dream_v2_zh.lua:173079-173083）
##   WAR.Person[CurID].经验 += 1；体力 -2，若在队（is_party）再 -4。
static func apply_command_cost(actor: Dictionary) -> Dictionary:
	var before: int = int(actor.get("stamina", 0))
	var cost: int = 2 + (4 if bool(actor.get("is_party", false)) else 0)
	actor["stamina"] = clampi(before - cost, 0, 100)
	actor["war_exp"] = int(actor.get("war_exp", 0)) + 1
	return {"stamina_cost": before - int(actor["stamina"]), "war_exp": int(actor["war_exp"])}

# ---------------- 战斗丹药（UseThing_Type3 战斗态 + WAR.Drug*） ----------------

## WAR.Drug* 药物编号 → 名称（src: dream_v2_zh.lua:116406-116457 / 28080-28111）
const DRUG_NAMES := {
	"XH": "小还丹", "TX": "天香续命膏", "HY": "黑玉断续膏", "BY": "白云熊胆丸",
	"TQ": "田七鲨胆散", "JH": "九花玉露丸", "JZ": "九转熊蛇丸", "WC": "无常丹",
	"TW": "天王保命丹", "HL": "黄连解毒丸", "NH": "牛黄血蝎丹", "LY": "六阳正气丹",
	"JQ": "精气丸", "YL": "玉灵散", "SS": "生生造化丹", "XB": "玄冰碧火酒",
}
## 物品 id → [Drug 编号, 每次增加值]（src: dream_v2_zh.lua:28080-28111）
const DRUG_ITEM_ADD := {
	0: ["XH", 40], 1: ["TX", 80], 2: ["HY", 80], 3: ["BY", 40], 4: ["TQ", 80],
	5: ["JH", 80], 6: ["JZ", 80], 7: ["WC", 60], 8: ["TW", 50], 9: ["HL", 40],
	10: ["NH", 80], 11: ["LY", 80], 12: ["JQ", 40], 13: ["YL", 80],
	96: ["SS", 100], 223: ["XB", 100],
}

## CC.PersonAttribMax（src: dream_v2_zh.lua:58451-58480）
const ATTRIB_MAX_DEFAULT := {
	"经验": 60000, "物品修炼点数": 30000, "修炼点数": 30000,
	"生命最大值": 999, "受伤程度": 100, "中毒程度": 100, "内力最大值": 9999,
	"体力": 100, "攻击力": 520, "防御力": 520, "轻功": 520,
	"医疗能力": 200, "用毒能力": 200, "解毒能力": 200, "抗毒能力": 200,
	"拳掌功夫": 320, "指法技巧": 320, "御剑能力": 320, "耍刀技巧": 320,
	"特殊兵器": 320, "暗器技巧": 300, "武学常识": 200,
	"冰封程度": 100, "灼烧程度": 100, "品德": 120,
	"实战": 500, "资质": 100, "攻击带毒": 340,
}

## 取人物字典里某项数值（raw_props 优先，缺省回退人物/单位顶层）
static func _attr_field(p: Dictionary, key: String, fallback: int = 0) -> int:
	if p.has(key):
		return int(p.get(key, fallback))
	return fallback

## 技能武功类型（JY.Wugong[id]["武功类型"]，12 内功 / 13 轻功）
static func _content_wugong_type(skill_id: int) -> int:
	if skill_id <= 0:
		return 0
	var sd: Dictionary = ContentDB.get_skill(str(skill_id))
	var jy_v: Variant = sd.get("jy", null)
	if jy_v is Dictionary:
		return int((jy_v as Dictionary).get("武功类型", 0))
	return 0

## ExistSTNG(pid)（src: 36786-36810）：武功1..12 同时习得 106 与 107，且未习得 85/108
static func _exist_stng(p: Dictionary) -> bool:
	var ngsl: int = 0
	for i in range(1, 13):
		var wg: int = int(p.get("武功%d" % i, 0))
		if wg == 85 or wg == 108:
			return false
		if wg == 106 or wg == 107:
			ngsl += 1
	return ngsl == 2

## Num_of_Neigong(id)（src: 49437-49448）：武功1..12 中 武功类型 12/13 的数量
static func num_of_neigong(p: Dictionary) -> int:
	var n: int = 0
	for i in range(1, 13):
		var kfid: int = int(p.get("武功%d" % i, 0))
		if kfid <= 0:
			continue
		var t: int = _content_wugong_type(kfid)
		if t == 12 or t == 13:
			n += 1
	return n

## Get_Attrib_Max_Limit(id, str, flag)（src: dream_v2_zh.lua:22348-23499，可达分支）
## p 为人物字典（人物表或战斗单位 raw_props）；pid 为人物编号（match_ID/match_BZ 判定用）。
##   · 内力最大值/内力：资质 base_cap → ID53/114/38/9 覆写 5499 → 内功数加成（624 或 >2 +4500 / 2 +3000 / 1 +1500）
##     → 武功 85/88 与（资质>=50 或 天赋内功=85/88）+300（flag==1 另 +300）→ ID58 扣品德 → clampi 2999..9999
##     → match_BZ(id,6) +1000；
##   · 攻击力：ID624 = 620，其余 520；抗毒能力：ID53 = 999，其余 200；
##   · 生命最大值：ID625 非 match_ZJ 时 999 - 个人觉醒×(声望==10?10:20)，其余 999；
##   · 实战：ID50 = 700，其余 500；其余属性取 CC.PersonAttribMax 默认值。
## 说明：ID58 时原版读 JY.Person[58]["品德"]；本引擎无全局人物表访问，取当前人物字典的「品德」。
static func get_attrib_max_limit(p: Dictionary, attr: String, pid: int = -1, flag: int = 0, base: Dictionary = {}) -> int:
	var limit: int = int(ATTRIB_MAX_DEFAULT.get(attr, 9999))
	if attr == "内力最大值" or attr == "内力":
		var zz: int = int(p.get("资质", 0))
		var base_cap: int = 1500
		if zz <= 15:
			base_cap = 5499
		elif zz <= 30:
			base_cap = 5000
		elif zz <= 45:
			base_cap = 4500
		elif zz <= 50:
			base_cap = 4000
		elif zz <= 60:
			base_cap = 3300
		elif zz <= 75:
			base_cap = 2700
		elif zz <= 90:
			base_cap = 2100
		var limit_2: int = base_cap
		if match_id(pid, 53, base) or match_id(pid, 114, base) \
				or match_id(pid, 38, base) or match_id(pid, 9, base):
			limit_2 = 5499
		var ng_num_2: int = 3 if flag == 1 else num_of_neigong(p)
		if match_id(pid, 624, base):
			limit_2 += 4500
		elif ng_num_2 > 2:
			limit_2 += 4500
		elif ng_num_2 == 2:
			limit_2 += 3000
		elif ng_num_2 == 1:
			limit_2 += 1500
		var tf_ng: int = int(p.get("天赋内功", 0))
		for i in range(1, 13):
			var kfid: int = int(p.get("武功%d" % i, 0))
			if kfid == 85 and (zz >= 50 or tf_ng == 85):
				limit_2 += 300
				break
			if kfid == 88 and (zz >= 50 or tf_ng == 88):
				limit_2 += 300
				break
			if flag == 1:
				limit_2 += 300
				break
		if match_id(pid, 58, base) and flag != 1:
			limit_2 -= int(p.get("品德", 0))
		var limit_3: int = clampi(limit_2, 2999, 9999)
		if match_bz(pid, 6, base):
			limit_3 += 1000
		return limit_3
	if attr == "生命最大值":
		if pid == 625:
			if match_zj(pid, base):
				return limit
			var reduction_625: int = 10 if int(p.get("声望", 0)) == 10 else 20
			return limit - int(p.get("个人觉醒", 0)) * reduction_625
		return limit
	if attr == "攻击力" and match_id(pid, 624, base):
		return 620
	if attr == "抗毒能力" and match_id(pid, 53, base):
		return 999
	# Get_Attrib_Max_Limit 22519–22999：人物天赋与标准模板的医毒上限。
	if attr == "用毒能力":
		if _pid_in_list(pid, [2, 83, 17], base) or match_bz(pid, 9, base):
			return maxi(limit, 500)
		if _pid_in_list(pid, [25, 176, 570], base) or match_bz(pid, 8, base):
			return maxi(limit, 400)
		if match_id(pid, 4, base):
			return maxi(limit, 300)
	if attr == "解毒能力":
		if match_bz(pid, 9, base):
			return maxi(limit, 500)
		if match_bz(pid, 8, base) or match_id(pid, 570, base):
			return maxi(limit, 400)
	if attr == "医疗能力":
		if _pid_in_list(pid, [16, 28, 45], base):
			return maxi(limit, 500)
		if _pid_in_list(pid, [2, 570], base) or match_bz(pid, 8, base):
			return maxi(limit, 400)
		if _pid_in_list(pid, [85, 4], base) or match_bz(pid, 9, base):
			return maxi(limit, 300)
	if attr == "实战" and match_id(pid, 50, base):
		return 700
	return limit

## justice(id)/evil(id)（src: dream_v2_zh.lua:32614-32703，单机分支）
## 战斗侧由 battle_scene 预计算「正线数量/邪线数量」写入 opts（justice/evil）或 base；
## 缺省均按 0（不再从背包/S 表反推，避免臆造）。返回 {"justice": int, "evil": int}
static func justice_evil_counts(base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var j: int = int(opts.get("justice", base.get("正线数量", 0)))
	var e: int = int(opts.get("evil", base.get("邪线数量", 0)))
	return {"justice": j, "evil": e}

static func _unit_pid(u: Dictionary) -> int:
	if u.has("person_id"):
		return int(u.get("person_id", -1))
	var code_s: String = str(u.get("code", ""))
	if code_s.is_valid_int():
		return int(code_s)
	return -1

## WAR.Drug* 读取/增加/递减（NilAdd(x, add, 200)：<1 视为不存在）
static func drug_get(u: Dictionary, code: String) -> int:
	var d_v: Variant = u.get("drugs", null)
	if not (d_v is Dictionary):
		return 0
	return int((d_v as Dictionary).get(code, 0))

static func drug_has(u: Dictionary, code: String) -> bool:
	return drug_get(u, code) > 0

static func drug_add(u: Dictionary, code: String, add: int, cap: int = 200) -> int:
	var d_v: Variant = u.get("drugs", null)
	if not (d_v is Dictionary):
		d_v = {}
		u["drugs"] = d_v
	var drugs: Dictionary = d_v as Dictionary
	var nv: int = int(drugs.get(code, 0)) + add
	if nv > cap:
		nv = cap
	if nv < 1:
		drugs.erase(code)
		return 0
	drugs[code] = nv
	return nv

## 每时序递减（DrawTimeBar 内逐时序 -1；XH 在原版连续扣两次，src: dream_v2_zh.lua:174947-174996）
static func drug_tick(u: Dictionary) -> void:
	var d_v: Variant = u.get("drugs", null)
	if not (d_v is Dictionary):
		return
	var drugs: Dictionary = d_v as Dictionary
	for code_v in drugs.keys():
		var code: String = String(code_v)
		var passes: int = 2 if code == "XH" else 1
		for _p in passes:
			if not drugs.has(code):
				break
			var nv: int = int(drugs[code]) - 1
			if nv < 1:
				drugs.erase(code)
			else:
				drugs[code] = nv

## 抗毒丹加成（src: dream_v2_zh.lua:115091-115110）：LY+200 / NH+100 / HL+50（if/elseif 优先级）
static func drug_poison_resist(u: Dictionary) -> int:
	if drug_has(u, "LY"):
		return 200
	if drug_has(u, "NH"):
		return 100
	if drug_has(u, "HL"):
		return 50
	return 0

## 异常状态减免倍率（流血/冰封/灼烧，src: dream_v2_zh.lua:112144-112153 / 112727-112744 / 113250-113267）
static func drug_bleed_mult(u: Dictionary) -> float:
	if drug_has(u, "SS"):
		return 0.3
	if drug_has(u, "XH") or drug_has(u, "TX") or drug_has(u, "HY") or drug_has(u, "TW"):
		return 0.5
	return 1.0

static func drug_ice_mult(u: Dictionary) -> float:
	if drug_has(u, "SS"):
		return 0.3
	if drug_has(u, "TW"):
		return 0.5
	if drug_has(u, "TQ"):
		return 0.7
	return 1.0

static func drug_burn_mult(u: Dictionary) -> float:
	if drug_has(u, "SS"):
		return 0.3
	if drug_has(u, "TW"):
		return 0.5
	if drug_has(u, "JH"):
		return 0.7
	return 1.0

static func drug_immune_ice_fire(u: Dictionary) -> bool:
	return drug_has(u, "XB")

## 标准主角 8 回天圣手药效倍率（src: dream_v2_zh.lua:103974-104119）
static func bz8_drug_damage_mult(u: Dictionary, attacker: bool) -> float:
	if attacker:
		if drug_has(u, "SS"): return 1.25
		if drug_has(u, "HY"): return 1.2
		if drug_has(u, "TW"): return 1.15
		if drug_has(u, "TX"): return 1.1
		if drug_has(u, "XH"): return 1.05
		return 1.0
	if drug_has(u, "SS"): return 0.75
	if drug_has(u, "HY"): return 0.8
	if drug_has(u, "TW"): return 0.85
	if drug_has(u, "TX"): return 0.9
	if drug_has(u, "XH"): return 0.95
	return 1.0

static func bz8_drug_ang_mult(u: Dictionary, attacker: bool) -> float:
	if attacker:
		if drug_has(u, "SS"): return 1.25
		if drug_has(u, "XB") or drug_has(u, "JZ"): return 1.2
		if drug_has(u, "TW"): return 1.15
		if drug_has(u, "TQ") or drug_has(u, "JH"): return 1.1
		if drug_has(u, "BY"): return 1.05
		return 1.0
	if drug_has(u, "SS"): return 0.75
	if drug_has(u, "XB") or drug_has(u, "JZ"): return 0.8
	if drug_has(u, "TW"): return 0.85
	if drug_has(u, "TQ") or drug_has(u, "JH"): return 0.9
	if drug_has(u, "BY"): return 0.95
	return 1.0

## 出招体力消耗（src: dream_v2_zh.lua:137129-137231）：
##   按武功「攻击力10」分档 base=2..5 加 math.random(2)，队外恒 1。
##   玉灵散(DrugYL) 减半、精气丸(DrugJQ) ×2/3
## opts: rnd2_override(1/2)
static func skill_stamina_cost(skill: Dictionary, actor: Dictionary, opts: Dictionary = {}) -> int:
	if skill.is_empty():
		return 0
	var is_ally_party: bool = is_wofang(actor) and bool(actor.get("is_party", false))
	if not is_ally_party:
		return 1
	if match_id(_unit_pid(actor), 89, opts.get("base", {})):
		return 0
	var atk10: int = skill_jy_int(skill, "攻击力10", 0)
	var base: int = 2
	if atk10 >= 1100:
		base = 5
	elif atk10 >= 900:
		base = 4
	elif atk10 >= 600:
		base = 3
	else:
		base = 2
	# 137118–137196。这里是 math.random(2) 而非从零起算的 Rnd(2)。
	var r2: int = int(opts.get("rnd2_override", randi_range(1, 2)))
	var cost: int = base + r2
	if match_id(_unit_pid(actor), 596, opts.get("base", {})) and (bool(actor.get("ldjx", false)) or bool(actor.get("tjfj", false))):
		cost = 2
	if match_id(_unit_pid(actor), 673, opts.get("base", {})) and TalentDefense._shaolin11(load("res://scripts/battle/battle_rules.gd"), actor, {}):
		cost = int(cost / 2.0)
	if passive_person_kf(actor, 108) and passive_person_kf(actor, 85):
		cost = int(cost / 2.0)
	if drug_has(actor, "YL"):
		cost = int(float(cost) / 2.0)
	elif drug_has(actor, "JQ"):
		cost = int(float(cost) * 2.0 / 3.0)
	if actor.has("asgj"):
		cost = int(cost * 0.1 * (10 - int(actor.asgj)))
	if int(skill.get("id", 0)) == 43 and match_id(_unit_pid(actor), 51, opts.get("base", {})):
		cost = int(cost / 2.0)
	return maxi(0, cost)

## 战斗态丹药结算（UseThingEffect 的战斗分支，src: dream_v2_zh.lua:28079-28557）
## actor=当前行动者(WAR.CurID)，target=服药人；opts: base/units/steal/amount
## 返回 {"ok", "lines", "text", "delta": {...}}
static func apply_battle_pill(actor: Dictionary, target: Dictionary, item: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var amount: int = maxi(1, int(opts.get("amount", 1)))
	var base: Dictionary = opts.get("base", {}) if opts.get("base", null) is Dictionary else {}
	var units: Array = opts.get("units", []) if opts.get("units", null) is Array else []
	var steal: bool = bool(opts.get("steal", false))
	var item_id: int = int(str(item.get("id", "-1"))) if str(item.get("id", "")).is_valid_int() else -1
	var jy_v: Variant = item.get("jy", {})
	var jy: Dictionary = jy_v as Dictionary if jy_v is Dictionary else {}
	var target_pid: int = _unit_pid(target)
	var actor_pid: int = _unit_pid(actor)
	var aux: int = int(target.get("aux_equip", -1))
	var in_team: bool = bool(target.get("is_party", false))
	var lines: Array[String] = []
	lines.append("使用 %s × %d" % [str(item.get("name", "物品#%d" % item_id)), amount])
	var delta := {"hp": 0, "mp": 0, "stamina": 0, "hurt": 0, "poison": 0, "ice": 0, "burn": 0, "bleed": 0}
	var drug_gain := {"code": "", "value": 0}
	var lc_pill: Dictionary = justice_evil_counts(base, opts)
	var t_person: Dictionary = _unit_person_dict(target)

	# ---- 28126-28140 流血缓解 ----
	var bleed_map := {0: 10, 1: 20, 2: 50, 7: 20, 8: 30, 96: 50}
	var bleed_old: int = int(target.get("bleed_deg", 0))
	if bleed_old > 0 and bleed_map.has(item_id):
		var nb: int = maxi(0, bleed_old - int(bleed_map[item_id]))
		target["bleed_deg"] = nb
		delta["bleed"] = nb - bleed_old
		if nb != bleed_old:
			lines.append("流血程度 减少 %d" % (bleed_old - nb))

	# ---- 28141-28268 冰封 / 灼烧 清除 ----
	var ice_map := {4: 60, 8: 15, 96: 30, 223: 100}
	var addbf: int = int(ice_map.get(item_id, 0))
	if addbf > 0:
		if aux == 319:
			addbf = int(float(addbf) * 1.1)
		# src: dream_v2_zh.lua:28157-28159 / 28183-28185：RogueID(target, 6) → 冰封清除量 ×1.3。
		if _rogue_id(target, base, 6):
			addbf = int(float(addbf) * 1.3)
		if match_id(target_pid, 48, base):
			addbf = -addbf
		if match_id(target_pid, 607, base) and in_team:
			addbf = -addbf
		var ice_old: int = int(target.get("ice_deg", 0))
		if ice_old > 0 or match_id(target_pid, 48, base) or match_id(target_pid, 607, base):
			var ni: int = clampi(ice_old - addbf, 0, 100)
			target["ice_deg"] = ni
			delta["ice"] = ni - ice_old
			if ni != ice_old:
				lines.append("冰封程度 减少 %d" % (ice_old - ni) if ni < ice_old else "冰封程度 增加 %d" % (ni - ice_old))
	var burn_map := {5: 30, 8: 8, 96: 15, 223: 50}
	var addzs: int = int(burn_map.get(item_id, 0))
	if addzs > 0:
		if aux == 319:
			addzs = int(float(addzs) * 1.1)
		# src: dream_v2_zh.lua:28239-28241 / 28261-28263：RogueID(target, 6) → 灼烧清除量 ×1.3。
		if _rogue_id(target, base, 6):
			addzs = int(float(addzs) * 1.3)
		if match_id(target_pid, 48, base):
			addzs = -addzs
		var burn_old: int = int(target.get("burn_deg", 0))
		if burn_old > 0 or match_id(target_pid, 48, base):
			var nbu: int = clampi(burn_old - addzs, 0, 50)
			target["burn_deg"] = nbu
			delta["burn"] = nbu - burn_old
			if nbu != burn_old:
				lines.append("灼烧程度 减少 %d" % (burn_old - nbu) if nbu < burn_old else "灼烧程度 增加 %d" % (nbu - burn_old))

	# ---- 28270-28433 加生命（治疗/内伤结算/豹胎逆疗/血量翻倍倍率） ----
	var add_life: int = int(jy.get("加生命", 0))
	var nsjy := 0
	if add_life > 0:
		var hurt_v: int = int(target.get("hurt_deg", 0))
		nsjy = int(float(add_life * hurt_v) / 200.0) - rnd(5)
		# ID67：正线-邪线 >= 3 时药效不受受伤折减（src: 28272-28284）
		# 12 老而弥坚 YWMJ=1：药效不受受伤折减（src: 28276-28283）
		if match_id(target_pid, 67, base):
			if int(lc_pill.get("justice", 0)) - int(lc_pill.get("evil", 0)) >= 3:
				nsjy = 0
			elif match_id(target_pid, 12, base) and int(target.get("ywmj", 0)) == 1:
				nsjy = 0
		elif match_id(target_pid, 12, base) and int(target.get("ywmj", 0)) == 1:
			nsjy = 0
		var add: int = add_life - nsjy
		# 28286–28346。医主只保证本人有资格，胡青牛入队或畅想时队友也有资格。
		if in_team and int(base.get("NetBattle", 0)) == 0:
			var eligible := is_in_team(16, base) or int(base.get("畅想", -1)) == 16 or match_bz(target_pid, 8, base)
			var present := false
			for member in units:
				if not member is Dictionary:
					continue
				var upid := _unit_pid(member)
				if upid == 16 and bool(member.get("is_party", false)):
					eligible = true
				if bool(member.get("alive", false)) and member.get("team") == "ally" and (match_id(upid, 16, base) or match_bz(upid, 8, base)):
					present = true
			if eligible and present:
				add = int(float(add) * 1.3)
		if not in_team and add < 200 and target_pid != 61:
			add = 190 + rnd(10)
		if add <= 0:
			add = 5 + rnd(5)
		if aux == 319:
			add = int(float(add) * 1.1)
		var add_2: int = int(float(add))
		if not match_bz(actor_pid, 8, base) and not steal:
			for u_v2 in units:
				if not (u_v2 is Dictionary):
					continue
				var u2: Dictionary = u_v2
				if not bool(u2.get("alive", false)) or String(u2.get("team", "")) == String(actor.get("team", "ally")):
					continue
				if match_id(_unit_pid(u2), 71, base):
					add_2 = -add_2
					lines.append("豹胎易筋丸·药力逆转")
					break
		# 内伤减少（GAME_WMAP，src: 28381-28393）
		var hns: int = add_2
		if item_id == 7:
			hns *= 2
		var hns_f: float = float(hns)
		if nsjy == 0:
			hns_f = hns_f / 2.0
		var hurt_cut: int = (-int(hns_f / 10.0)) if in_team else (-int(hns_f / 5.0))
		var hurt_before: int = int(target.get("hurt_deg", 0))
		target["hurt_deg"] = clampi(hurt_before + hurt_cut, 0, 100)
		delta["hurt"] = int(target["hurt_deg"]) - hurt_before
		if int(target["hurt_deg"]) != hurt_before:
			lines.append("受伤程度 %s %d" % ["减少" if int(target["hurt_deg"]) < hurt_before else "增加", absi(int(target["hurt_deg"]) - hurt_before)])
		# 血量翻倍倍率（src: 28394-28422；单机 NetBattle==0）
		var hp_div: int = int(target.get("hp_mult", 1))
		if hp_div > 1:
			if String(actor.get("team", "")) == "ally":
				if hp_div > 3:
					add_2 = int(float(add_2) * 2.0)
				elif hp_div == 3:
					add_2 = int(float(add_2) * 1.5)
				else:
					add_2 = int(float(add_2) * 1.2)
			else:
				if hp_div > 3:
					add_2 = int(float(add_2) * 3.0)
				else:
					add_2 = int(float(add_2) * 2.0)
		var hp_before: int = int(target.get("hp", 0))
		var max_hp: int = int(target.get("max_hp", hp_before))
		target["hp"] = clampi(hp_before + add_2 * amount, 0, maxi(max_hp, 0))
		delta["hp"] = int(target["hp"]) - hp_before
		if delta["hp"] != 0:
			lines.append("生命 增加 %d" % delta["hp"] if delta["hp"] > 0 else "生命 减少 %d" % -int(delta["hp"]))

	# ---- 28434-28524 ThingAddAttrib 各属性 ----
	# Round 57：AddPersonAttrib 走 Get_Attrib_Max_Limit 上限（src: 23500-23528）
	var hp_cap_pill: int = get_attrib_max_limit(t_person, "生命最大值", target_pid, 0, base)
	var hp_div_pill: int = maxi(1, int(target.get("hp_mult", 1)))
	var maxhp_add: int = int(jy.get("加生命最大值", 0))
	if maxhp_add != 0:
		var old_mx: int = int(target.get("max_hp", 0))
		var base_mx: int = old_mx if hp_div_pill == 1 else int(float(old_mx) / float(hp_div_pill))
		var new_base_mx: int = clampi(base_mx + maxhp_add * amount, 1, hp_cap_pill)
		var new_mx: int = new_base_mx if hp_div_pill == 1 else new_base_mx * hp_div_pill
		target["max_hp"] = new_mx
		if new_mx != old_mx:
			lines.append("生命最大值 %s %d" % ["增加" if new_mx > old_mx else "减少", absi(new_mx - old_mx)])
	# 加中毒解毒 < 0（src: 28460-28503）
	var poison_v: int = int(jy.get("加中毒解毒", 0))
	if poison_v < 0:
		var raw_v: Variant = target.get("raw_props", {})
		var raw: Dictionary = raw_v as Dictionary if raw_v is Dictionary else {}
		var personal_awk: int = int(raw.get("个人觉醒", 0))
		var full_cure: bool = match_id(target_pid, 638, base) or match_bz(target_pid, 9, base) \
			or (match_id(target_pid, 2, base) and personal_awk == 11111)
		var p_delta: int = 0
		if full_cure:
			p_delta = -poison_v
		elif in_team:
			p_delta = poison_v
		else:
			p_delta = -100
		var p_before: int = int(target.get("poison_deg", 0))
		target["poison_deg"] = clampi(p_before + p_delta, 0, 100)
		delta["poison"] = int(target["poison_deg"]) - p_before
		if delta["poison"] != 0:
			lines.append("中毒程度 %s %d" % ["减少" if int(target["poison_deg"]) < p_before else "增加", absi(int(target["poison_deg"]) - p_before)])
	# 体力 / 内力 / 内力最大值（依次；src: 28504-28510）
	var st_add: int = int(jy.get("加体力", 0))
	if st_add != 0:
		var st_before: int = int(target.get("stamina", 0))
		target["stamina"] = clampi(st_before + st_add * amount, 0, 100)
		delta["stamina"] = int(target["stamina"]) - st_before
		if delta["stamina"] != 0:
			lines.append("体力 %s %d" % ["增加" if int(target["stamina"]) > st_before else "减少", absi(int(target["stamina"]) - st_before)])
	var mp_add: int = int(jy.get("加内力", 0))
	if mp_add != 0:
		var mp_before: int = int(target.get("mp", 0))
		target["mp"] = clampi(mp_before + mp_add * amount, 0, int(target.get("mp_max", mp_before)))
		delta["mp"] = int(target["mp"]) - mp_before
		if delta["mp"] != 0:
			lines.append("内力 %s %d" % ["增加" if int(target["mp"]) > mp_before else "减少", absi(int(target["mp"]) - mp_before)])
	var mpmax_add: int = int(jy.get("加内力最大值", 0))
	if mpmax_add != 0:
		var old_mm: int = int(target.get("mp_max", 0))
		var mp_cap_pill: int = get_attrib_max_limit(t_person, "内力最大值", target_pid, 0, base)
		target["mp_max"] = clampi(old_mm + mpmax_add * amount, 0, mp_cap_pill)
		if int(target["mp_max"]) != old_mm:
			lines.append("内力最大值 %s %d" % ["增加" if int(target["mp_max"]) > old_mm else "减少", absi(int(target["mp_max"]) - old_mm)])
	# 战斗属性映射到战场单位字段 + raw_props（src: 28511-28524）
	var attr_fields := {
		"攻击力": "atk", "防御力": "def", "轻功": "agi", "医疗能力": "heal",
		"用毒能力": "poison", "解毒能力": "antidote", "抗毒能力": "antipoison",
		"拳掌功夫": "palm", "指法技巧": "finger", "御剑能力": "sword",
		"耍刀技巧": "blade", "特殊兵器": "special_weapon", "暗器技巧": "hidden",
		"武学常识": "wuxue",
	}
	var raw_v2: Variant = target.get("raw_props", null)
	var raw2: Dictionary = raw_v2 as Dictionary if raw_v2 is Dictionary else {}
	for attr_key_v in attr_fields.keys():
		var attr_key: String = String(attr_key_v)
		var val: int = int(jy.get("加" + attr_key, 0)) * amount
		if val == 0:
			continue
		var ukey: String = String(attr_fields[attr_key])
		var old_v: int = int(target.get(ukey, 0))
		var attr_cap_pill: int = get_attrib_max_limit(t_person, attr_key, target_pid, 0, base)
		var new_v: int = clampi(old_v + val, 0, attr_cap_pill)
		target[ukey] = new_v
		if not raw2.is_empty():
			raw2[attr_key] = new_v
		var dv: int = new_v - old_v
		lines.append("%s %s %d" % [attr_key, "增加" if dv > 0 else "减少", absi(dv)])
	var atk_poison_add: int = int(jy.get("加攻击带毒", 0)) * amount
	if atk_poison_add != 0 and not raw2.is_empty():
		var ap_cap: int = get_attrib_max_limit(t_person, "攻击带毒", target_pid, 0, base)
		raw2["攻击带毒"] = clampi(int(raw2.get("攻击带毒", 0)) + atk_poison_add, 0, ap_cap)
		lines.append("攻击带毒 增加 %d" % atk_poison_add)
	# 药物计时（WAR.Drug*，src: 28080-28111）——放在最前语义上，但结果只需最终值；统一在此写入并记录
	if DRUG_ITEM_ADD.has(item_id):
		var dm: Array = DRUG_ITEM_ADD[item_id]
		var code: String = String(dm[0])
		var nv_d: int = drug_add(target, code, int(dm[1]), 200)
		drug_gain["code"] = code
		drug_gain["value"] = nv_d
		lines.append("%s 药效 %d" % [String(DRUG_NAMES.get(code, code)), nv_d])
	# Round 57：玄冰碧火酒 223 畅想 38 剧情觉醒（src: 28112-28124）
	#   畅想==38 且目标为 0 号、内力性质==2、个人觉醒==0、ExistSTNG（武功含106+107 且无85/108）
	#   → 内力性质=3（调和）、个人觉醒+1，并输出台词。
	var xb38_awakened: bool = false
	if item_id == 223 and int(base.get("畅想", -1)) == 38 and target_pid == 0:
		var nl_v: int = _pill_field(target, "内力性质", -1)
		var awk_v: int = _pill_field(target, "个人觉醒", 0)
		if nl_v == 2 and awk_v == 0 and _exist_stng(t_person):
			_pill_set_field(target, "内力性质", 3)
			_pill_set_field(target, "个人觉醒", awk_v + 1)
			lines.append("啊……好冷……不……好热！")
			xb38_awakened = true
	return {
		"ok": true,
		"lines": lines,
		"text": "\n".join(PackedStringArray(lines)),
		"delta": delta,
		"drug": drug_gain,
		"awakened": xb38_awakened,
	}

# ---------------- 回合异常状态（冰封/灼烧/流血/中毒/内伤/封穴） ----------------

static func _personal_awakening(u: Dictionary) -> int:
	var rp_v: Variant = u.get("raw_props", null)
	if rp_v is Dictionary:
		return int((rp_v as Dictionary).get("个人觉醒", 0))
	return 0

## GetDigitValue(num, flag)（src: dream_v2_zh.lua:48800）：flag=1 个位，flag=2 十位
static func digit_value(num: int, flag: int) -> int:
	var s: String = str(absi(num))
	if flag <= 0 or flag > s.length():
		return 0
	return int(s.substr(s.length() - flag, 1))

## TrueNS(id)（src: dream_v2_zh.lua:49676-49684）：受伤程度；ID12 且 YWMJ==1 时取负
static func status_true_ns(u: Dictionary, base: Dictionary = {}) -> int:
	var v: int = int(u.get("hurt_deg", u.get("true_ns", 0)))
	if match_id(_unit_pid(u), 12, base) and int(u.get("ywmj", 0)) == 1:
		return -v
	return v

## TruePoison(id)（src: dream_v2_zh.lua:49663）：ID638 / BZ9 / (ID2 且觉醒个位=1) 时取 -截断(中毒/2)
static func status_true_poison(u: Dictionary, base: Dictionary = {}) -> int:
	var v: int = int(u.get("poison_deg", u.get("true_poison", 0)))
	var pid: int = _unit_pid(u)
	if match_id(pid, 638, base) or match_bz(pid, 9, base):
		return -int(float(v) / 2.0)
	if match_id(pid, 2, base) and digit_value(_personal_awakening(u), 1) == 1:
		return -int(float(v) / 2.0)
	return v

## 异常状态对集气速度的惩罚项（GetJiqi，src: dream_v2_zh.lua:147222-147326）
##   nsy = 队伍 ? 截断(受伤/10 + 受伤/20) : 截断(受伤/25)
##   zdy = 截断(中毒/25)；冰封>50 → 6，冰封>0 → 3
##   标准8 三项减半；ID132+辅助288 / ID126 减半；ID48/1/589 冰封项清零；ID607 队内冰封项取负
##   BZ9 / ID638 / ID2 觉醒十位=1 → 中毒项取负（加速）
static func status_speed_penalty(u: Dictionary, in_team: bool, base: Dictionary = {}) -> int:
	var hurt := int(u.get("hurt_deg", 0))
	var poison := int(u.get("poison_deg", 0))
	var ice := int(u.get("ice_deg", 0))
	var nsy: int = int(float(hurt) / 10.0 + float(hurt) / 20.0) if in_team else int(float(hurt) / 25.0)
	var zdy: int = int(float(poison) / 25.0)
	var bfy: int = 6 if ice > 50 else (3 if ice > 0 else 0)
	var pid: int = _unit_pid(u)
	var rp_sp: Dictionary = _raw_props(u)
	# 小九天 XMQT：冰封速度惩罚 ×2（src: dream_v2_zh.lua:147245-147247）
	if bool(u.get("xmqt", rp_sp.get("xmqt", false))):
		bfy *= 2
	# 瞬息千里 142：异常状态三项惩罚减半（src: dream_v2_zh.lua:147248-147252，先于其它减半）
	if passive_curr_qg(u, 142, base):
		bfy = int(float(bfy) / 2.0)
		nsy = int(float(nsy) / 2.0)
		zdy = int(float(zdy) / 2.0)
	# ID67 队内且 正线-邪线 >= 3 → 内伤/中毒速度惩罚清零（src: 147272-147279）
	if in_team and match_id(pid, 67, base):
		var je_sp: Dictionary = justice_evil_counts(base)
		if int(je_sp.get("justice", 0)) - int(je_sp.get("evil", 0)) >= 3:
			nsy = 0
			zdy = 0
	var halve := false
	if match_bz(pid, 8, base):
		halve = true
	elif match_id(pid, 132, base) and int(u.get("aux_equip", -1)) == 288:
		halve = true
	elif match_id(pid, 126, base):
		halve = true
	if halve:
		bfy = int(float(bfy) / 2.0)
		nsy = int(float(nsy) / 2.0)
		zdy = int(float(zdy) / 2.0)
	if match_id(pid, 48, base) or match_id(pid, 1, base) or match_id(pid, 589, base):
		bfy = 0
	if match_id(pid, 607, base) and in_team:
		bfy = -bfy
	var special_poison: bool = match_bz(pid, 9, base) or match_id(pid, 638, base) \
		or (match_id(pid, 2, base) and digit_value(_personal_awakening(u), 2) == 1)
	if special_poison:
		zdy = -zdy
	# Round 47：12 老而弥坚 YWMJ=1 → 内伤速度惩罚清零（src: 147296-147299）
	if match_id(pid, 12, base) and int(u.get("ywmj", 0)) == 1:
		nsy = 0
	# Round 67：ID27 DFPZ 标记（队内 >10 或 非队内 >5 时清除，否则置 true；src: 147306-147325）
	if match_id(pid, 27, base):
		var df_sum: int = zdy + nsy + bfy
		var df_thr: int = 10 if in_team else 5
		if df_sum > df_thr:
			u.erase("dfpz")
		else:
			u["dfpz"] = 1
	return zdy + nsy + bfy

## 封穴时的单时序集气推进（src: dream_v2_zh.lua:173800-173835）
## jq = random(TimeAdd)（1..TimeAdd）；jq2 = limitX(jq, 5, random(TimeAdd))
static func seal_tick_advance(time_add: int, rnd_a: int = -1, rnd_b: int = -1) -> int:
	if time_add <= 0:
		return 0
	var a: int = rnd_a if rnd_a >= 1 else randi_range(1, time_add)
	var b: int = rnd_b if rnd_b >= 1 else randi_range(1, time_add)
	return clampi(a, 5, maxi(5, b))

## Round 86：封穴单时序集气推进的期望值（seal_tick_advance 的闭式期望，替代此前的 ta/3 近似）
##   E[clamp(a,5,max(5,b))]，a、b 独立均匀取 1..time_add：b<5 时恒为 5；b>=5 时 Σ_a = 20 + Σ_{a=5..b} a + (ta-b)·b
static func seal_tick_expected(time_add: int) -> float:
	if time_add <= 0:
		return 0.0
	var ta: int = time_add
	var total: float = 0.0
	var lo: int = mini(4, ta)
	total += 5.0 * float(ta) * float(lo)
	for b in range(5, ta + 1):
		total += 20.0 + float((5 + b) * (b - 4)) / 2.0 + float((ta - b) * b)
	return total / float(ta * ta)

## 丹药对内伤的自然恢复加成（src: dream_v2_zh.lua:174334-174366）
static func _drug_injury_recovery(u: Dictionary, tick: int) -> int:
	if drug_has(u, "TW") or drug_has(u, "SS"):
		return 1
	if tick % 2 == 0:
		if drug_has(u, "HY"):
			return 1
		if tick % 3 == 0:
			if drug_has(u, "TX"):
				return 1
			if tick % 5 == 0 and drug_has(u, "XH"):
				return 1
		elif tick % 5 == 0 and drug_has(u, "XH"):
			return 1
		return 0
	if tick % 3 == 0:
		if drug_has(u, "TX"):
			return 1
		if tick % 5 == 0 and drug_has(u, "XH"):
			return 1
		return 0
	if tick % 5 == 0 and drug_has(u, "XH"):
		return 1
	return 0

## 逐时序异常状态结算（DrawTimeBar 内状态循环，src: dream_v2_zh.lua:173772-176120）
## 覆盖：流血掉血与消退、冰封掉内与消退、灼烧增内伤与消退、封穴消退、
##       中毒丹药/毒手药王时序变化、内伤自然恢复（主运内功/丹药/标准8 回天圣手）
## opts: base(Dictionary), warid(int), in_team(bool, 默认 is_party),
##       bleed_base_override(int), bleed_burn_override(int)（用于确定性测试）
## 161200–161225：丹青化实在后续再次行动之前限制普通回气。
static func turtle_recovery(u: Dictionary, base: Dictionary) -> void:
	if int(u.get("dqhs",0)) == 4 and float(u.atb) <= 1000.0:
		var cap := 500.0 if passive_curr_qg(u,140,base) and passive_person_kf(u,140,1) else 400.0
		u.atb = minf(float(u.atb), cap)


## 159673、161302–161382。HTSS 是全战场的计数，每次开始行动减一。
static func huatian_again(u: Dictionary, base: Dictionary, cooldown: int, roll: int = -1) -> int:
	if not match_id(_unit_pid(u),27,base) or not u.get("alive",false):
		return cooldown
	var party := bool(u.get("is_party",false))
	var rp := _raw_props(u)
	if (party and int(rp.get("六如觉醒",0)) <= 0) or int(u.get("focus",0)) > 0 or u.get("resting",false):
		return cooldown
	if int(u.get("stamina",0)) <= 50:
		return 0
	var extra := int(int(rp.get("资质",0)) / 10.0) if party else 5
	if cooldown > 0 or _roll_n(roll,100) >= 15 + extra:
		return cooldown
	u.atb = 1005.0
	u.stamina -= 10 if party else 3
	return 2


static func apply_status_tick(u: Dictionary, tick: int, opts: Dictionary = {}) -> Dictionary:
	var base: Dictionary = opts.get("base", {}) if opts.get("base", null) is Dictionary else {}
	var in_team: bool = bool(opts.get("in_team", bool(u.get("is_party", false))))
	var warid: int = int(opts.get("warid", -1))
	var pid: int = _unit_pid(u)
	var awk: int = _personal_awakening(u)
	var before := {
		"hp": int(u.get("hp", 0)), "mp": int(u.get("mp", 0)), "stamina": int(u.get("stamina", 0)),
		"hurt": int(u.get("hurt_deg", 0)), "poison": int(u.get("poison_deg", 0)),
		"ice": int(u.get("ice_deg", 0)), "burn": int(u.get("burn_deg", 0)),
		"bleed": int(u.get("bleed_deg", 0)), "seal": int(u.get("seal_deg", 0)),
	}
	var hp := int(u.get("hp", 0))
	var max_hp := int(u.get("max_hp", hp))
	var mp := int(u.get("mp", 0))
	var mp_max := int(u.get("mp_max", mp))
	var stamina := int(u.get("stamina", 0))
	var hurt := int(u.get("hurt_deg", 0))
	var poison := int(u.get("poison_deg", 0))
	var ice := int(u.get("ice_deg", 0))
	var burn := int(u.get("burn_deg", 0))
	var bleed := int(u.get("bleed_deg", 0))
	var seal := int(u.get("seal_deg", 0))
	var events: Array[String] = []
	var asfsx_expired: bool = false
	var zbss_expired: bool = false
	roll_xixing_nature(u, base, opts)

	# 标准8 回天圣手时序回复（src: 174113-174120）
	if match_bz(pid, 8, base):
		hp = mini(max_hp, hp + 1)
		if tick % 4 == 0:
			stamina = mini(100, stamina + 1)
		hurt = maxi(0, hurt - 1)
		poison = maxi(0, poison - 1)

	# Round 18 内功/轻功时序被动（src: 174021-174112）
	#   先天功100（习得）：每时序生命 +limitX(血量翻倍,1,2)、内力 +3；
	#   易筋神功108（习得）：每时序内力 +6；玉女神功132（习得）：每时序内力 +3；
	#   凌波微步139（主运）：每时序内力 +3。
	if passive_person_kf(u, 100):
		hp = mini(max_hp, hp + clampi(int(u.get("hp_mult", 1)), 1, 2))
		mp = mini(mp_max, mp + 3)
	if passive_person_kf(u, 108):
		mp = mini(mp_max, mp + 6)
	if passive_person_kf(u, 132):
		mp = mini(mp_max, mp + 3)
	if passive_curr_qg(u, 139, base):
		mp = mini(mp_max, mp + 3)

	# Round 20 内功时序被动（src: 174017-174104）
	var rp_tick20: Dictionary = u.get("raw_props", {}) if u.get("raw_props", null) is Dictionary else {}
	var liuru_awake := int(rp_tick20.get("六如觉醒", 0))
	var awakened_ice_fire := match_id_awakened(pid, 48, 1, base, awk)
	var preserve_ice_fire := awakened_ice_fire and drug_has(u, "XB")
	var status_rules: GDScript = load("res://scripts/battle/battle_rules.gd")
	var active_units: Array = opts.get("units", [])
	if match_id(pid, 624, base):
		var recover := 2 if liuru_awake > 0 else 1
		if tick % 3 == 0:
			hurt = maxi(0, hurt - recover)
	# 阳性/调和（TrueNL1）：九阳106 内力+9；少林九阳160/161/162 内力+3（174017-174027）
	if passive_true_nl(u, 1, base):
		if passive_person_kf(u, 106):
			mp = mini(mp_max, mp + 9)
		elif passive_person_kf(u, 160) or passive_person_kf(u, 161) or passive_person_kf(u, 162):
			mp = mini(mp_max, mp + 3)
	# 九阴神功107：TrueNL0 或 ID679 每时序生命 +1，主运107 再 +2；标准6且天赋107 再 +2（174035-174081）
	if passive_person_kf(u, 107) and (passive_true_nl(u, 0, base) or match_id(pid, 679, base)):
		if not (int(opts.get("zddh", warid)) == 131 and pid == 679):
			hp = mini(max_hp, hp + 1)
			if passive_curr_ng(u, 107, base):
				hp = mini(max_hp, hp + 2)
			elif match_bz(pid, 6, base) and int(rp_tick20.get("天赋内功", u.get("tf_ng", 0))) == 107:
				hp = mini(max_hp, hp + 2)
	# 八荒六合功101 主运 + 八荒==1 + TrueNL1：生命+2，每6时序体力+1（174082-174091）
	if passive_curr_ng(u, 101, base) and int(rp_tick20.get("八荒", 0)) == 1 and passive_true_nl(u, 1, base):
		hp = mini(max_hp, hp + 2)
		if tick % 6 == 0:
			stamina = mini(100, stamina + 1)
	# 主运纯阳无极功104：未习得107、非ID58/69、非标准8 时每时序生命 -1（174095-174104）
	if int(rp_tick20.get("主运内功", u.get("curr_ng", 0))) == 104:
		if not passive_person_kf(u, 107) and not match_id(pid, 58, base) \
				and not match_id(pid, 69, base) and not match_bz(pid, 8, base):
			hp = maxi(0, hp - 1)

	# Round 21 每 6/5 时序体力回复（src: 174509-174546）
	if tick % 6 == 0:
		if passive_curr_ng(u, 107, base) or passive_curr_ng(u, 104, base):
			stamina = mini(100, stamina + 1)
		if passive_curr_ng(u, 105, base):
			if passive_person_kf(u, 89):
				stamina = mini(100, stamina + 1)
		elif passive_curr_ng(u, 89, base):
			if passive_person_kf(u, 105) or match_id(pid, 140, base):
				stamina = mini(100, stamina + 1)
	if tick % 5 == 0:
		if passive_curr_ng(u, 90, base) or passive_curr_ng(u, 177, base) \
				or (match_id(pid, 185, base) and (passive_person_kf(u, 90) or passive_person_kf(u, 177))):
			stamina = mini(100, stamina + 1)

	# 流血：掉血（最低保留 1 命）并消退 1（src: 175326-175355 / 175471-175524）
	if bleed > 0:
		var bleed_base: int = int(opts.get("bleed_base_override", -1))
		if bleed_base < 0:
			if bleed >= 80:
				bleed_base = 1 + randi_range(1, 3)
			elif bleed >= 50:
				bleed_base = 1 + randi_range(1, 2)
			elif bleed >= 25:
				bleed_base = randi_range(1, 2)
			else:
				bleed_base = 1
		var lxz3: int = bleed_base + int(float(hurt) / 60.0)
		if in_team:
			lxz3 += int(float(hurt) / 40.0)
		if burn > 0:
			var burn_roll: int = int(opts.get("bleed_burn_override", -1))
			if burn_roll < 0:
				burn_roll = randi_range(0, 2) if in_team else randi_range(0, 1)
			lxz3 += burn_roll
		var hp_div: int = maxi(1, int(u.get("hp_mult", 1)))
		var bdmg: int = lxz3 if hp_div == 1 else int(float(lxz3) * float(hp_div) / 2.0)
		if bdmg > 0:
			hp = maxi(1, hp - bdmg)
			events.append("流血 -%d" % bdmg)
		# 流血额外消退（src: 175391-175505）
		var bleed_extra: int = 0
		if passive_curr_ng(u, 96, base) or passive_curr_ng(u, 97, base) or passive_curr_ng(u, 162, base):
			bleed_extra = 1
		elif passive_curr_ng(u, 106, base):
			if int(rp_tick20.get("九阳", 0)) == 3 or passive_person_kf(u, 132):
				bleed_extra = 1
		elif passive_person_kf(u, 132):
			bleed_extra = 1
		if match_id(pid, 624, base):
			bleed_extra += 1
			if awk > 0:
				bleed_extra += 1
		if _unit_aux_id(u) == 327:
			bleed_extra += 1
		# Round 47：冰心 LNBX / 普照 SYMBZ 额外流血消退（175412-175419 / 175507-175513）
		if match_id(pid, 59, base) and int(u.get("lnbx", 0)) > 0:
			bleed_extra += 1
		if int(u.get("symbz", 0)) > 0:
			bleed_extra += 1
		# Rogue #21 刺络攻邪：存在中毒或内伤时流血加速恢复（src: 175379）
		if _rogue_id(u, base, 21) and (hurt > 0 or poison > 0):
			bleed_extra += 1
		var congeal := maxi(0, int(u.get("nxsz", 0)) - 1)
		if congeal <= 50 and (not (congeal > 0 or int(u.get("wlqq", 0)) >= 5) or tick % 2 == 0):
			bleed = maxi(0, bleed - 1 - bleed_extra)
		if bleed == 0 and match_id(pid, 616, base):
			seal = 0 # 175522–175529：闭穴功流血消退即解穴。

	# 冰封：掉内力并消退（src: 175544-175762）
	ice += TalentStatus.ice_aura(u, active_units, base, status_rules)
	if ice > 0:
		var jnl2: int = (5 + int(float(hurt) / 10.0)) if in_team else (5 + int(float(hurt) / 20.0))
		if ice > 50:
			jnl2 += 10
		if burn > 0:
			jnl2 = int(float(jnl2) * 2.0)
		if int(u.get("xmqt", 0)) > 0:
			jnl2 *= 2
		if match_id_awakened(pid, 48, 1, base, awk):
			jnl2 = -int(float(jnl2) * 0.5)
		if match_id(pid, 607, base) and in_team:
			jnl2 = -jnl2
		mp = clampi(mp - jnl2, 0, mp_max)
		if jnl2 > 0:
			events.append("冰封 内力-%d" % jnl2)
		var sxhbf: int = 1
		var lcymbf_ice: bool = match_id(pid, 607, base) and in_team
		if lcymbf_ice:
			var hbf: int = 3 if ice > 50 else 2
			sxhbf = 1 if tick % hbf == 0 else 0
		# 冰封消退额外加成（src: 175595-175659）
		if not awakened_ice_fire and not lcymbf_ice:
			var main_ice: int = int(rp_tick20.get("主运内功", u.get("curr_ng", 0)))
			if main_ice == 99 or main_ice == 177:
				sxhbf += 1
			elif main_ice == 106 and passive_true_nl(u, 1, base):
				sxhbf += 1
			elif main_ice == 162 and passive_true_nl(u, 1, base):
				sxhbf += 1
			if passive_person_kf(u, 132):
				sxhbf += 1
			if main_ice == 101 and int(rp_tick20.get("八荒", 0)) == 1 \
					and (passive_true_nl(u, 0, base) or match_id(pid, 117, base)):
				sxhbf += 1
			if passive_true_nl(u, 2, base):
				if passive_curr_ng(u, 108, base) and passive_person_kf(u, 85):
					sxhbf += 1
				elif passive_curr_ng(u, 85, base) and passive_person_kf(u, 108):
					sxhbf += 1
			if match_id(pid, 1, base):
				sxhbf += 1
			if match_id(pid, 624, base):
				sxhbf += 1
				if liuru_awake > 0:
					sxhbf += 1
			# Round 47：冰心 LNBX / 普照 SYMBZ 额外冰封消退（175649-175655 / 175737-175743）
			if match_id(pid, 59, base) and int(u.get("lnbx", 0)) > 0:
				sxhbf += 1
			if int(u.get("symbz", 0)) > 0:
				sxhbf += 1
			# Rogue #9 焚世冰心：时序恢复 2 点冰封（src: CC.RogueIntro[9] / 175610）
			if _rogue_id(u, base, 9):
				sxhbf += 2
		if not preserve_ice_fire:
			ice = maxi(0, ice - sxhbf)

	# 灼烧：>35 增内伤，随后按 sxhzs 消退（src: 175769-175915；334 号战由特殊规则处理）
	if burn > 0 and warid != 334:
		if burn > 35:
			if awakened_ice_fire:
				hurt = maxi(0, hurt - 1)
			else:
				hurt = mini(100, hurt + 1)
		var sxhzs: int = 1
		if not awakened_ice_fire:
			var main_burn: int = int(rp_tick20.get("主运内功", u.get("curr_ng", 0)))
			if main_burn == 177:
				sxhzs += 1
			elif main_burn == 107 and (passive_true_nl(u, 0, base) or match_id(pid, 679, base)):
				sxhzs += 1
			if main_burn == 101 and int(rp_tick20.get("八荒", 0)) == 1 \
					and (passive_true_nl(u, 1, base) or match_id(pid, 117, base)):
				sxhzs += 1
			if match_id(pid, 624, base):
				sxhzs += 1
				if liuru_awake > 0:
					sxhzs += 1
			if passive_true_nl(u, 2, base):
				if (passive_curr_ng(u, 108, base) and passive_person_kf(u, 85)) \
						or (passive_curr_ng(u, 85, base) and passive_person_kf(u, 108)):
					sxhzs += 1
			# Round 47：冰心 LNBX / 普照 SYMBZ 额外灼烧消退（175810-175815 / 175877-175882）
			if match_id(pid, 59, base) and int(u.get("lnbx", 0)) > 0:
				sxhzs += 1
			if int(u.get("symbz", 0)) > 0:
				sxhzs += 1
			# Rogue #8 极焰寒冰：时序恢复 1 点灼烧（src: 175801）
			if _rogue_id(u, base, 8):
				sxhzs += 1
		if bool(opts.get("weather3", false)):
			sxhzs *= 2
		var burn_tick: bool = true
		if bool(opts.get("weather1", false)):
			burn_tick = (tick % 2 != 0)
		# Lua 中数值 0 亦为真，175904 的天气判断并不跳过偶数时序。
		if (burn_tick or awakened_ice_fire) and not preserve_ice_fire:
			burn = maxi(0, burn - sxhzs)

	# 封穴：每时序消退 1 + 内功/天赋加成 SXJFX（src: 173841-173977）
	if seal > 0:
		var sxjfx: int = 1
		if int(u.get("rage", 0)) >= RAGE_MAX:
			sxjfx += 2
		if passive_curr_ng(u, 132, base):
			if passive_person_kf(u, 100):
				sxjfx += 1
		elif passive_curr_ng(u, 100, base):
			if passive_person_kf(u, 132):
				sxjfx += 1
		if passive_curr_ng(u, 103, base) and match_id_awakened(pid, 62, 1, base, awk):
			sxjfx += 1
		if passive_curr_ng(u, 98, base):
			sxjfx += 1
		if passive_curr_ng(u, 105, base):
			if passive_person_kf(u, 89):
				sxjfx += 2
		elif passive_person_kf(u, 105) and passive_person_kf(u, 89):
			sxjfx += 1
		if passive_true_nl(u, 2, base):
			if (passive_curr_ng(u, 108, base) and passive_person_kf(u, 85)) \
					or (passive_curr_ng(u, 85, base) and passive_person_kf(u, 108)):
				sxjfx += 1
		if passive_person_kf(u, 108):
			sxjfx += 1
		elif passive_person_kf(u, 107):
			if passive_person_kf(u, 100) and (passive_true_nl(u, 0, base) or match_id(pid, 679, base)):
				sxjfx += 1
			elif passive_person_kf(u, 132) and passive_person_kf(u, 100):
				sxjfx += 1
		elif passive_person_kf(u, 132) and passive_person_kf(u, 100):
			sxjfx += 1
		if match_id(pid, 579, base):
			sxjfx += 1
		# Round 47：普照 SYMBZ 封穴恢复 +1（src: 173931-173933）
		if int(u.get("symbz", 0)) > 0:
			sxjfx += 1
		# Round 51：683 应援 恢复光环 HF_MJP 封穴恢复 +1（src: 173850-173852）
		if int(u.get("hf_mjp", 0)) > 0:
			sxjfx += 1
		# Rogue #6 术精岐黄：时序解封穴 +1（src: 173930）
		if _rogue_id(u, base, 6):
			sxjfx += 1
		if match_id(pid, 624, base):
			sxjfx += 1
			if liuru_awake > 0:
				sxjfx += 1
		if passive_curr_ng(u, 94, base) and match_zj(pid, base) and match_id(pid, 37, base):
			sxjfx += 1
		if bool(opts.get("weather4", false)):
			sxjfx += 1
		if bool(opts.get("djwz8", false)) or int(u.get("djwz", 0)) == 8:
			sxjfx += 1
		if not u.has("dsfsx_owner") and match_id(pid, 556, base) and int(u.get("asfw", 0)) > 0:
			sxjfx += 1 + maxi(0, int(_raw_props(u).get("参悟32", 0)))
		if u.has("dsfsx_owner"):
			sxjfx = 1
			if int(u.get("rage", 0)) >= RAGE_MAX:
				sxjfx += int(opts.get("dsfsx_roll2", randi_range(1, 2)))
		if passive_curr_ng(u, 107, base) and (passive_true_nl(u, 0, base) or match_id(pid, 679, base)):
			sxjfx *= 2
		seal = maxi(0, seal - sxjfx)
		# Round 87：九阳冲穴（src: 173978-173998）：仍处于封穴且 习得106+调和 → JYFX +1（首次置 1，上限 9）；
		#   已到 9 再叠 → 冲穴：封穴清零、JYFX 清除、JYFXBH=10；主运106 耗内 1，否则耗内 20×当前封穴值。
		#   （原版封穴被自然消退清空时不清 JYFX，保留其残留值；仅冲穴时清零）
		if seal > 0 and passive_person_kf(u, 106) and passive_true_nl(u, 1, base):
			var jyfx87: int = int(u.get("jyfx", 0))
			if jyfx87 < 1:
				u["jyfx"] = 1
			elif jyfx87 < 9:
				u["jyfx"] = jyfx87 + 1
			else:
				if passive_curr_ng(u, 106, base):
					mp = maxi(0, mp - 1)
				else:
					mp = maxi(0, mp - 20 * seal)
				seal = 0
				u.erase("jyfx")
				u["jyfxbh"] = 10
				events.append("九阳冲穴")
		if seal == 0:
			u.erase("dsfsx_owner")
			u.erase("dsfsx_stacks")
	# Round 87：清风拂山岗 JYFXBH 每时序 -1（src: 174001-174003，与是否封穴无关）
	if int(u.get("jyfxbh", 0)) > 0:
		var jbh87: int = int(u.get("jyfxbh", 0)) - 1
		if jbh87 < 1:
			u.erase("jyfxbh")
		else:
			u["jyfxbh"] = jbh87

	# 中毒时序变化（src: 174121-174227 / 174548-174618）
	var special_poison: bool = match_bz(pid, 9, base) or match_id(pid, 638, base) \
		or (match_id(pid, 2, base) and awk >= 11111)
	var sxhd: int = 1 if special_poison else -1
	poison = mini(100, poison + TalentStatus.poison_aura(u, active_units, base, status_rules))
	if drug_has(u, "HL") or drug_has(u, "NH") or drug_has(u, "LY") or drug_has(u, "SS"):
		poison = clampi(poison + sxhd, 0, 100)
	# Lua 174165–174182：普照和光环先改毒量，阿青再回复。
	if int(u.get("symbz", 0)) > 0:
		hurt = maxi(0, hurt - 1)
		poison = clampi(poison + sxhd, 0, 100)
	# Rogue #21 刺络攻邪：每时序按 SXHD 改毒量（增毒角色加深中毒）、每 3 时序回复 1 点内伤（src: 174189）
	if _rogue_id(u, base, 21):
		if tick % 3 == 1:
			hurt = maxi(0, hurt - 1)
		poison = clampi(poison + sxhd, 0, 100)
	if match_id(pid, 624, base):
		poison = maxi(0, poison - (2 if liuru_awake > 0 else 1))
	if match_id(pid, 59, base) and int(u.get("lnbx", 0)) > 0:
		hurt = maxi(0, hurt - 1)
		poison = maxi(0, poison - 1)
	if special_poison and (not match_id(pid, 638, base) or match_zj(pid, base) or match_bz(pid, 9, base)):
		var liuru: int = int((u.get("raw_props", {}) as Dictionary).get("六如觉醒", 0)) if u.get("raw_props", null) is Dictionary else 0
		poison = clampi(poison + (2 if liuru > 0 else sxhd), 0, 100)
	# 主运特定内功每时序解毒：104/99/177/106/108/161 按 SXHD 变化（174548-174601）
	if tick % 5 == 1 and unit_neili_nature(u) == 3: # 174228–174231
		hurt = mini(100, hurt + 1)
	if poison > 0 or match_id(pid, 638, base) or match_id(pid, 679, base) or match_bz(pid, 9, base):
		var rp_p20: Dictionary = u.get("raw_props", {}) if u.get("raw_props", null) is Dictionary else {}
		var main_ng_p20: int = int(rp_p20.get("主运内功", u.get("curr_ng", 0)))
		if main_ng_p20 in [104, 99, 177, 106, 108, 161]:
			poison = clampi(poison + sxhd, 0, 100)
	if match_id(pid, 44, base) and int(rp_tick20.get("防具", u.get("armor", -1))) == 61:
		poison = maxi(0, poison - 1)
	if match_id(pid, 579, base) and int(rp_tick20.get("主运内功", u.get("curr_ng", 0))) != 0:
		poison = maxi(0, poison - 1)
	if match_id_awakened(pid, 48, 1, base, awk):
		poison = maxi(0, poison - 1)

	# 内伤自然恢复（src: 174233-174505）
	if hurt > 0 and (in_team or tick % 2 == 0):
		var sxhns := 0
		var main_ng_ir: int = int(rp_tick20.get("主运内功", u.get("curr_ng", 0)))
		var tf_ng_ir: int = int(rp_tick20.get("天赋内功", u.get("tf_ng", 0)))
		if tick % 3 == 0:
			if main_ng_ir in [106, 107, 108, 103]:
				sxhns += 1
				if hurt > 50:
					sxhns += 1
			elif main_ng_ir in [85, 87, 88, 89, 95, 98, 101, 102, 104, 132, 133, 177]:
				sxhns += 1
			if passive_curr_ng(u, 94, base) and match_zj(pid, base) and match_id(pid, 37, base):
				sxhns += 1
			if in_team and passive_curr_ng(u, 105, base) and int(rp_tick20.get("葵花", 0)) == 1:
				sxhns += 1
			if main_ng_ir != 0 and match_id(pid, 579, base):
				sxhns += 1
		if tick % 5 == 0:
			if tf_ng_ir != 0 and main_ng_ir == tf_ng_ir:
				sxhns += 1
			if main_ng_ir == 160:
				sxhns += 1
				if hurt > 50:
					sxhns += 1
			elif main_ng_ir == 161 or main_ng_ir == 162:
				sxhns += 1
				if hurt > 50:
					sxhns += 1
			if main_ng_ir in [90, 97, 100]:
				sxhns += 1
			if passive_curr_ng(u, 105, base):
				if in_team:
					if int(rp_tick20.get("葵花", 0)) != 1:
						sxhns += 1
				else:
					sxhns += 1
		if tick % 3 == 0 and int(u.get("qxly", 0)) > 0:
			sxhns += 1
		sxhns += _drug_injury_recovery(u, tick)
		hurt = clampi(hurt - sxhns, 0, 100)
		if bool(opts.get("weather2", false)):
			mp = maxi(0, mp - sxhns)

	# Round 19 主运内功/轻功每时序消耗与自动停运（src: 175919-176006）
	#   · 轻功：每 12 时序（ID14 为 18）扣 1 体力（主运=天赋且非标准/畅想且非ID1 时；否则 random(2)）；
	#     ASWZ>0 且参悟32>0 时 ID556 免耗；
	#   · 内功：每时序扣 6 内力（主运=天赋且非标准/畅想）或 9 内力（其余）；
	#     主运=天赋且 match_ZJ（标准主角/畅想）免耗；ASWZ>0 且参悟32>0 时 ID556 免耗；
	#   · 体力<20 自动停运轻功；体力<10 或内力<500 自动停运内功（仅队友）。
	if bool(opts.get("yungong_cost", false)):
		var rp_y: Dictionary = u.get("raw_props", {}) if u.get("raw_props", null) is Dictionary else {}
		var main_ng_y: int = int(rp_y.get("主运内功", u.get("curr_ng", 0)))
		var tf_ng_y: int = int(rp_y.get("天赋内功", u.get("tf_ng", 0)))
		var main_qg_y: int = int(rp_y.get("主运轻功", u.get("curr_qg", 0)))
		var tf_qg_y: int = int(rp_y.get("天赋轻功", u.get("tf_qg", 0)))
		var aswz_y: int = int(opts.get("aswz", 0))
		var free556_y: bool = aswz_y > 0 and int(rp_y.get("参悟32", 0)) > 0 and match_id(pid, 556, base)
		if in_team and main_qg_y > 0:
			var qgxh_y: int = 18 if match_id(pid, 14, base) else 12
			if tick % qgxh_y == 0:
				var cost_qg: int = 0
				if not free556_y:
					if main_qg_y == tf_qg_y:
						if not match_zj(pid, base) and not match_id(pid, 1, base):
							cost_qg = 1
					else:
						var qroll: int = int(opts.get("qg_cost_rnd2", randi_range(1, 2)))
						cost_qg = clampi(qroll, 1, 2)
				stamina = maxi(0, stamina - cost_qg)
		if in_team and main_ng_y > 0:
			var ng_cost_y: int = 0
			if not free556_y:
				if main_ng_y == tf_ng_y:
					if not match_zj(pid, base):
						ng_cost_y = 6
				else:
					ng_cost_y = 9
			mp = maxi(0, mp - ng_cost_y)
		if in_team and main_qg_y > 0 and stamina < 20:
			if rp_y.has("主运轻功"):
				rp_y["主运轻功"] = 0
			u["curr_qg"] = 0
			main_qg_y = 0
		if in_team and main_ng_y > 0 and (stamina < 10 or mp < 500):
			if rp_y.has("主运内功"):
				rp_y["主运内功"] = 0
			u["curr_ng"] = 0

	# 写回并钳制
	# Round 43：虚弱 XRZT 每时序 -1（src: 175119-175120）
	if u.has("xrzt"):
		var xr_dec: int = int(u.get("xrzt", 0)) - 1
		if xr_dec <= 0:
			u.erase("xrzt")
		else:
			u["xrzt"] = xr_dec
	# Round 42：葵花魅影 KHMY 每 5 时序 -1（src: 175212-175219）
	if u.has("khmy") and tick % 5 == 1:
		var kh_dec: int = int(u.get("khmy", 0)) - 1
		if kh_dec < 0:
			u.erase("khmy")
		else:
			u["khmy"] = kh_dec
	# Round 46：施毒 L_WNGZL（174620-174628）、群疗 L_HQNZL（174629-174637）、催符 CSSF（174756-174758）
	if u.has("wngzl"):
		var wn_dec: int = int(u.get("wngzl", 0))
		if wn_dec > 0:
			poison = clampi(poison + 1, 0, 100)
			hp = maxi(0, hp - int(float(hp) / 350.0))
			wn_dec -= 1
		if wn_dec < 1:
			u.erase("wngzl")
		else:
			u["wngzl"] = wn_dec
	# 175264–175270。神木王鼎的停运计时和施毒相互独立。
	if u.has("tyzt"):
		u["tyzt"] = int(u.tyzt) - 1
		if int(u.tyzt) < 1:
			u.erase("tyzt")
			if u.has("tyjl"):
				u["curr_ng"] = int(u.tyjl)
				rp_tick20["主运内功"] = int(u.tyjl)
				u.erase("tyjl")
	# Round 53：56/57 奇门遁甲时序效果（休门内伤-1 / 景门灼烧-1 / 杜门冰封-1 / 生门生命+2中毒-1）
	if has_xiu_gate(u, base):
		hurt = maxi(0, hurt - 1)
	if int(u.get("djwz", 0)) == 5:
		burn = maxi(0, burn - 1)
	if int(u.get("djwz", 0)) == 6:
		ice = maxi(0, ice - 1)
	if int(u.get("djwz", 0)) == 8:
		poison = maxi(0, poison - 1)
		hp = mini(max_hp, hp + 2)
	# Round 51：683 应援 恢复光环 HF_MJP 每时序生命 +2（src: 174092-174093）
	if int(u.get("hf_mjp", 0)) > 0:
		hp = mini(max_hp, hp + 2)
	if u.has("hqnzl"):
		var hq_dec: int = int(u.get("hqnzl", 0))
		if hq_dec > 0:
			hp = mini(max_hp, hp + 1 + int(float(maxi(0, max_hp - hp)) / 50.0))
			hurt = maxi(0, hurt - 1)
			hq_dec -= 1
		if hq_dec < 1:
			u.erase("hqnzl")
		else:
			u["hqnzl"] = hq_dec
	if u.has("cssf"):
		var cs_dec: int = int(u.get("cssf", 0)) - 1
		if cs_dec < 1:
			u.erase("cssf")
		else:
			u["cssf"] = cs_dec
	# Round 62：种符/生死符 ZSSF 每时序 -1（暴怒 -2），归零时封穴+10(上限50)并进入 CSSF=20（src: 174741-174754）
	if int(u.get("zssf", 0)) > 0:
		var ssfsd: int = 2 if int(u.get("rage", 0)) >= RAGE_MAX else 1
		var z_new: int = int(u.get("zssf", 0)) - ssfsd
		if z_new < 1:
			u.erase("zssf")
			seal = mini(50, seal + 10)
			u["cssf"] = 20
			events.append("生死符")
		else:
			u["zssf"] = z_new
	# Round 56：168 小宝神枪 枪管冷却 XBHQ 计时（175125-175128）
	if u.has("xbhq"):
		var xb_dec: int = mini(70, int(u.get("xbhq", 0)) - 1)
		if xb_dec < 1:
			u.erase("xbhq")
		else:
			u["xbhq"] = xb_dec
	# Round 54：556 法术冷却/持续/假身计时（175175-175190）
	if u.has("dsf"):
		var dsf_dec: int = int(u.get("dsf", 0)) - 1
		if dsf_dec < 1:
			u.erase("dsf")
		else:
			u["dsf"] = dsf_dec
	if u.has("asf"):
		var asf_dec: int = int(u.get("asf", 0)) - 1
		if asf_dec < 1:
			u.erase("asf")
		else:
			u["asf"] = asf_dec
	if u.has("jxsq"):
		var jxsq_dec: int = int(u.get("jxsq", 0)) - 1
		if jxsq_dec < 1:
			u.erase("jxsq")
		else:
			u["jxsq"] = jxsq_dec
	if u.has("asfsx"):
		var asx_dec: int = int(u.get("asfsx", 0)) - 1
		if asx_dec < 1:
			u.erase("asfsx")
			asfsx_expired = true
		else:
			u["asfsx"] = asx_dec
	if u.has("jxjs"):
		var jx_dec: int = mini(140, int(u.get("jxjs", 0)) - 1)
		if jx_dec < 1:
			u.erase("jxjs")
			if bool(u.get("alive", false)):
				hp = 0
				u["hp"] = 0
				u["alive"] = false
				u["death_t"] = 0.0
				events.append("假身消散")
		else:
			u["jxjs"] = jx_dec
	# 104 易容 Buff_AZYR 到期后即恢复原有外观与五套出招数据（174678-174695）。
	if u.has("buff_azy_r"):
		var by_dec: int = int(u.get("buff_azy_r", 0)) - 1
		if by_dec < 1:
			u.erase("buff_azy_r")
			restore_all_yirong([u])
		else:
			u["buff_azy_r"] = by_dec
	# Round 51：683 应援光环计时（174928-174936）
	for aura_k in ["gj_mjp", "fy_mjp", "hf_mjp"]:
		if u.has(aura_k):
			var aura_dec: int = int(u.get(aura_k, 0)) - 1
			if aura_dec < 1:
				u.erase(aura_k)
			else:
				u[aura_k] = aura_dec
	# Round 50：117 长春 Buff_HTFL 计时（174759-174907）
	if u.has("htfl_buff"):
		changchun_tick(u)
	# Round 50：55 哲别 ZBSS 计时与武功2恢复（174937-174942）
	if u.has("zbss"):
		var zb_dec: int = int(u.get("zbss", 0)) - 1
		if zb_dec < 1:
			u.erase("zbss")
			var rp_zb: Dictionary = _raw_props(u)
			var jl_zb: int = int(u.get("zbss_jl", -1))
			if jl_zb >= 0:
				rp_zb["武功2"] = jl_zb
			u["zbss_jl"] = -1
			zbss_expired = true
		else:
			u["zbss"] = zb_dec
	# Round 50：588 石灰盲目计时（174671-174675）
	if u.has("buff_lime"):
		var bl_dec: int = int(u.get("buff_lime", 0)) - 1
		if bl_dec < 1:
			u.erase("buff_lime")
		else:
			u["buff_lime"] = bl_dec
	# Round 76：故弄玄虚 XXDF 每时序 -1（src: 175300-175305）
	if u.has("xxdf"):
		var xx_dec: int = int(u.get("xxdf", 0)) - 1
		if xx_dec < 1:
			u.erase("xxdf")
		else:
			u["xxdf"] = xx_dec

	# Round 89：破气状态 PQZT —— 刀气迸发 DQBF 期间每时序 +random(2)、上限 50（src: 173419/173451），
	#   其余每时序 -1（src: 175080-175082）
	var pqzt_v89: int = int(u.get("pqzt", 0))
	if bool(opts.get("dqbf_active", false)):
		var pq_roll89: int = int(opts.get("pqzt_roll2", 0))
		if pq_roll89 < 1 or pq_roll89 > 2:
			pq_roll89 = randi_range(1, 2)
		pqzt_v89 = mini(50, pqzt_v89 + pq_roll89)
	if pqzt_v89 > 0:
		pqzt_v89 -= 1
	if pqzt_v89 > 0:
		u["pqzt"] = pqzt_v89
	else:
		u.erase("pqzt")

	# Round 83：长尾状态计时（src: 174697-174730 / 175306-175316）
	if u.has("gpbt"):
		var gp_dec: int = int(u.get("gpbt", 0)) - 1
		if gp_dec < 1:
			u.erase("gpbt")
			u.erase("tybt")
		else:
			u["gpbt"] = gp_dec
	if int(u.get("pjzt",0)) > 0:
		nil_add_set(u,"pjzt",-1,60) # 175272–175274
	if u.has("dqsx"):
		var dq_dec: int = int(u.get("dqsx", 0)) - 1
		if dq_dec < 1:
			u.erase("dqsx")
			u.erase("dqhs")
		else:
			u["dqsx"] = dq_dec
	if u.has("hgmz"):
		var hgmz_dec: int = int(u.get("hgmz", 0)) - 1
		if hgmz_dec < 1:
			u.erase("hgmz")
			if bool(opts.get("enemy_has_71", false)) or TalentStatus.has_person(u, active_units, 71, false, base, status_rules):
				u["hgss"] = 50
			else:
				u["hgqs"] = 40
			poison = mini(100, poison + 30)
			hurt = mini(100, hurt + 20)
			events.append("化骨绵掌·发作")
		else:
			u["hgmz"] = hgmz_dec
	if u.has("hgss"):
		var hgss_dec: int = int(u.get("hgss", 0)) - 1
		if hgss_dec < 1:
			u.erase("hgss")
		else:
			u["hgss"] = hgss_dec
	if u.has("hgqs"):
		var hgqs_dec: int = int(u.get("hgqs", 0)) - 1
		if hgqs_dec < 1:
			u.erase("hgqs")
		else:
			u["hgqs"] = hgqs_dec
	if u.has("djsg"):
		var dj_dec: int = int(u.get("djsg", 0)) - 1
		if dj_dec < 1:
			u.erase("djsg")
		else:
			u["djsg"] = dj_dec
	# Round 83：73 琴曲 QPSX 70 时序到期清 QPXG（src: 174730-174737）
	if u.has("qpsx"):
		var qp_dec: int = int(u.get("qpsx", 0)) - 1
		if qp_dec < 1:
			u.erase("qpsx")
			u.erase("qpxg")
			u.erase("xajh")
		else:
			u["qpsx"] = qp_dec

	# Round 85：号令 HLTX_WF/DF/SX 150 时序递减
	for hl_k in ["hltx_wf", "hltx_df", "hltx_sx"]:
		if u.has(hl_k):
			var hl_dec: int = int(u.get(hl_k, 0)) - 1
			if hl_dec <= 0:
				u.erase(hl_k)
				if hl_k == "hltx_sx": u.erase("hltx")
			else:
				u[hl_k] = hl_dec
	if u.has("xmqt"):
		var xm_dec: int = int(u.get("xmqt", 0)) - 1
		if xm_dec < 1:
			u.erase("xmqt")
		else:
			u["xmqt"] = xm_dec
	if int(u.get("nxsz",0)) > 0:
		nil_add_set(u, "nxsz", -1, 70)
	if int(u.get("mhsy",0)) > 0:
		nil_add_set(u, "mhsy", -1, 200)
	if int(u.get("pmzt", 0)) > 0:
		nil_add_set(u, "pmzt", -1, 999)
		if not u.has("pmzt"):
			u["hmpm"] = 7
	if int(u.get("dxtx", 0)) > 0:
		hp -= maxi(1, int(u.get("hp_mult", 1))) * (4 if int(u.get("rage", 0)) == 100 else 2)
		nil_add_set(u, "dxtx", -1, 999)
	if int(u.get("zmsz", 0)) > 0:
		nil_add_set(u, "zmsz", -1, 200)
	# 176012–176016。逐时序独立判定，非固定每三时序一次。
	if match_id(pid, 159, base) and _roll_n(opts.get("yqys_roll3"), 3) > 1:
		u["rage"] = mini(RAGE_MAX, int(u.get("rage",0)) + 1)
	if match_id(pid, 112, base):
		u["rage"] = mini(RAGE_MAX, int(u.get("rage",0)) + 1)
	# 176023–176035. The two sources can stack.
	if match_id(pid,579,base) and int(u.get("dbzt",0)) > 0:
		u["rage"] = mini(RAGE_MAX,int(u.get("rage",0))+1)
	if match_zj(pid,base) and int(base.get("至尊",0)) == 1:
		u["rage"] = mini(RAGE_MAX,int(u.get("rage",0))+1)
	# Rogue #2 怒如山火：每时序怒气增加 1 点（src: CC.RogueIntro[2] / 176038）
	if _rogue_id(u, base, 2):
		u["rage"] = mini(RAGE_MAX, int(u.get("rage", 0)) + 1)
	# 176040–176062、189440–189494：时序棍势按原值增长，无招式乘数。
	if match_id(pid, 556, base):
		var stick_gain := int(int(u.get("actup", 0)) > 0)
		if int(u.get("asfw", 0)) > 0:
			stick_gain += clampi(int(rp_tick20.get("参悟32", 0)), 0, 2) * 2
		if stick_gain > 0:
			rp_tick20["专用2"] = clampi(int(rp_tick20.get("专用2", 0)) + stick_gain, 0, _stick_capacity(rp_tick20))
	# Round 50：590 共赴 ZL_LWX 到期惩罚（174909-174927）
	if u.has("zl_lwx"):
		var zl_dec: int = int(u.get("zl_lwx", 0)) - 1
		if zl_dec < 1:
			u.erase("zl_lwx")
			if match_id(pid, 590, base):
				hurt = 100
				poison = 100
				hp = maxi(1, int(float(hp) / 2.0))
		else:
			u["zl_lwx"] = zl_dec
	# Round 50：681 真心 JH_MWQ 每时序怒气 +2 并递减（176028-176030）
	if u.has("jh_mwq"):
		u["rage"] = clampi(int(u.get("rage", 0)) + 2, 0, RAGE_MAX)
		var jh_dec: int = int(u.get("jh_mwq", 0)) - 1
		if jh_dec < 1:
			u.erase("jh_mwq")
		else:
			u["jh_mwq"] = jh_dec
	if u.has("jxzt"):
		u["jxzt"] = int(u["jxzt"]) - 1
		if int(u["jxzt"]) < 1:
			restore_disarm(u, opts.get("event_ctx"))
	# Round 49：26 霸道 XXNS/BD_RWX 计时（300→调和/50→恢复特色指令；src: 175220-175249）
	if u.has("xxns"):
		var xn: int = int(u.get("xxns", 0)) - 1
		var bd_rwx: int = int(u.get("bd_rwx", 0))
		if bd_rwx == 2:
			if xn < 1:
				set_unit_neili_nature(u, 3)
				u["xxns"] = 50
				u["bd_rwx"] = 1
			else:
				u["xxns"] = xn
		elif bd_rwx == 1:
			if xn < 1:
				u.erase("xxns")
				u.erase("bd_rwx")
				var rp_bd: Dictionary = _raw_props(u)
				rp_bd["特色指令"] = 1
				if u.has("特色指令"):
					u["特色指令"] = 1
			else:
				u["xxns"] = xn
		else:
			if xn < 1:
				u.erase("xxns")
			else:
				u["xxns"] = xn
	if u.has("yxhw"):
		var yx_dec: int = int(u.get("yxhw", 0)) - 1
		if yx_dec < 1:
			u.erase("yxhw")
		else:
			u["yxhw"] = yx_dec
	# Round 48：103 控鹤 控制者每时序耗内 9，内力<=200 自动解除（src: 174009-174015）
	if u.has("kkgz"):
		if mp > 200:
			mp = maxi(0, mp - 9)
		else:
			clear_konghe(u, active_units)
	var huisuo_expired: bool = false
	if u.has("huisutime"):
		var hs_dec: int = int(u.get("huisutime", 0)) - 1
		if hs_dec < 1:
			u.erase("huisutime")
			var snap_v: Variant = u.get("huisusnap", null)
			if snap_v is Dictionary:
				var snap: Dictionary = snap_v as Dictionary
				hp = int(snap.get("hp", hp))
				mp = int(snap.get("mp", mp))
				stamina = int(snap.get("stamina", stamina))
				hurt = int(snap.get("hurt_deg", hurt))
				poison = int(snap.get("poison_deg", poison))
				ice = int(snap.get("ice_deg", ice))
				burn = int(snap.get("burn_deg", burn))
				bleed = int(snap.get("bleed_deg", bleed))
				seal = int(snap.get("seal_deg", seal))
				if snap.has("khcm"):
					u["khcm"] = int(snap.get("khcm", 0))
			u["huisubuff"] = 1
			huisuo_expired = true
		else:
			u["huisutime"] = hs_dec
	# 174998-175078：五种酒效分别递减，过期后按剩余酒种重算醉态。
	if match_id(pid, 680, base):
		for key in ["hj_lh", "hj_yl", "hj_jm", "hj_hm", "hj_xb"]:
			if u.has(key):
				nil_add_set(u, key, -1, 300)
		u["dzmd"] = wine_drunk(u)
		if not u.dzmd:
			u.erase("lbys")
	# Round 47：冰心 LNBX（100）/ 灵蛇 JSLJ（200）/ 普照 SYMBZ（100）/ 玉蜂乱舞 YFLW（30）/ 追杀 ZSSDSX（80）
	var lnbx_expired: bool = false
	if u.has("lnbx"):
		var lb_dec: int = int(u.get("lnbx", 0)) - 1
		if lb_dec < 1:
			u.erase("lnbx")
			lnbx_expired = true
		else:
			u["lnbx"] = lb_dec
	if u.has("jslj"):
		var js_dec: int = int(u.get("jslj", 0)) - 1
		if js_dec < 1:
			u.erase("jslj")
		else:
			u["jslj"] = js_dec
	if u.has("symbz"):
		var sy_dec: int = int(u.get("symbz", 0)) - 1
		if sy_dec < 1:
			u.erase("symbz")
		else:
			u["symbz"] = sy_dec
	if u.has("yflw"):
		var yf_dec: int = int(u.get("yflw", 0)) - 1
		if yf_dec < 1:
			u.erase("yflw")
		else:
			u["yflw"] = yf_dec
	if u.has("zssdsx"):
		var zx_dec: int = int(u.get("zssdsx", 0)) - 1
		if zx_dec < 1:
			u.erase("zssdsx")
		else:
			u["zssdsx"] = zx_dec
	u["hp"] = clampi(hp, 0, maxi(max_hp, 0))
	u["mp"] = clampi(mp, 0, maxi(mp_max, 0))
	u["stamina"] = 100 if match_id(pid, 89, base) else clampi(stamina, 0, 100)
	u["hurt_deg"] = clampi(hurt, 0, 100)
	u["poison_deg"] = clampi(poison, 0, 100)
	var ice_armor := int(rp_tick20.get("防具", u.get("armor", -1)))
	var ice_limit := 75 if ice_armor == 63 else (50 if ice_armor == 329 else 100)
	u["ice_deg"] = clampi(ice, 0, ice_limit)
	u["burn_deg"] = clampi(burn, 0, 50)
	u["bleed_deg"] = clampi(bleed, 0, 100)
	u["seal_deg"] = clampi(seal, 0, 100)
	# Round 57：逆运筋脉 tmp1000：ID60 习得 104 未觉醒、体力<20 时序清除（src: 173808-173824）
	if int(u.get("tmp1000", 0)) == 1 and match_id(pid, 60, base) and passive_person_kf(u, 104) \
			and awk < 1 and int(u["stamina"]) < 20:
		u.erase("tmp1000")
	var delta := {
		"hp": int(u["hp"]) - int(before["hp"]), "mp": int(u["mp"]) - int(before["mp"]),
		"stamina": int(u["stamina"]) - int(before["stamina"]),
		"hurt": int(u["hurt_deg"]) - int(before["hurt"]),
		"poison": int(u["poison_deg"]) - int(before["poison"]),
		"ice": int(u["ice_deg"]) - int(before["ice"]),
		"burn": int(u["burn_deg"]) - int(before["burn"]),
		"bleed": int(u["bleed_deg"]) - int(before["bleed"]),
		"seal": int(u["seal_deg"]) - int(before["seal"]),
	}
	return {"ok": true, "delta": delta, "events": events, "lnbx_expired": lnbx_expired,
		"huisuo_expired": huisuo_expired, "asfsx_expired": asfsx_expired,
		"zbss_expired": zbss_expired}

# ---------------- 物品 ----------------

## 丹药效果字段：13=加生命、18=加内力、16=加体力（推断，见 items.json 逐项对照）
## src: dream_v2.lua:168925-168970（War_ThingMenu 只收 类型 1/3/4 的物品，交给 UseThing）
## 说明：原版从主角背包 JY.Base[物品N] 取物；重制版无 Base 背包表，改用 replay 快照的
##       携带物品N / 携带物品数量N（字段存在），属于字段替换，已在报告标注。
static func item_effect(item: Dictionary) -> Dictionary:
	var fields: Dictionary = item.get("effect_fields", {})
	return {
		"hp": int(fields.get("13", 0)),
		"mp": int(fields.get("18", 0)),
		"stamina": int(fields.get("16", 0)),
		"name": str(item.get("name", "")),
	}

## 可用品类型：1/3/4（src: dream_v2.lua:168934-168952）
static func item_usable(item: Dictionary) -> bool:
	var kind := int(item.get("kind_raw", 0))
	return kind == 1 or kind == 3 or kind == 4

# ---------------- 撤退 ----------------

## War_Retreat：确认后该员 Rest=1 / RWSW=1 / killperson=1，并置 死亡=true（即退出本场、视同减员）
## src: dream_v2.lua:185794-185826
## 返回 true 表示该员已退出战斗。
static func can_retreat(actor: Dictionary = {}, base: Dictionary = {}) -> bool:
	# 139812–139816、140244–140248，两套指令菜单均限制畅想慕容复的队友。
	return int(base.get("畅想", -1)) != 51 or match_id(_unit_pid(actor), 51, base)

# ---------------- 原版时序集气速度与移动步数 ----------------

## WarPersonSort 96604–96665。对方额外用最大内力与等级修正战场轻功，不回写人物。
static func battle_agility(u: Dictionary, base: Dictionary, war_id: int) -> int:
	var pid := _unit_pid(u)
	var value := int(u.get("agi", 0)) + int(u.get("agi_jc", 0)) + maxi(0, int(u.get("spdjc", 0)))
	if match_zj(pid, base) and wuyue_jf(u):
		value += 20
	if not is_wofang(u, u.get("team") != "enemy") or (war_id == 200 and pid == 50):
		value += int(float(u.get("mp_max", 0)) / 50.0) + int(u.get("level", 0))
	return value

## 158294、163257–163447。用副本按原版选择排序，保留场景里阵位、选人和录像的原有顺序。
static func set_opening_atb(units: Array, base: Dictionary, war_id: int, rolls: Dictionary) -> void:
	refresh_companions(units, base, war_id)
	var order := []
	for unit in units:
		order.append({"unit":unit, "agi":battle_agility(unit, base, war_id)})
	for i in order.size():
		var best := i
		for j in range(i + 1, order.size()):
			if order[j].agi > order[best].agi:
				best = j
		var entry: Dictionary = order[best]
		order[best] = order[i]
		order[i] = entry
		var u: Dictionary = entry.unit
		var pid := _unit_pid(u)
		var p := _raw_props(u)
		# 158618–158705。仅开局免费触发，重新排阵沿用同一光环。
		if pid == 0 and int(base.get("畅想", -1)) == 683 and int(p.get("武学常识", 0)) >= 100 and not u.has("opening_aura"):
			var kind := int(p.get("个人觉醒", 0))
			if kind in [1, 2, 3]:
				u["yygh"] = 1
			else:
				if not rolls.has("yingyuan"): rolls["yingyuan"] = randi_range(1,3)
				kind = int(rolls["yingyuan"])
			u["opening_aura"] = ["gj","fy","hf"][kind - 1]
			yingyuan_apply_aura(u, u["opening_aura"])
		var value := 800.0 - 1000.0 * i / order.size()
		if match_id(pid, 79, base):
			for sk in u.get("skills_list", []):
				if int(sk.get("wg_type", 0)) == 3:
					value += 50.0
		if match_id(pid, 673, base):
			var count := 0
			for slot in range(1, 13):
				if int(p.get("武功%d" % slot, 0)) in [1,20,22,24,65,82,86,92,96,106,108,115,117,118,119,122,123,125,126,127,133,155,160]:
					count += 1
			if count >= 11 or (count == 10 and _personal_awakening(u) == 1):
				value += 333.0
		value = minf(value, 990.0)
		if match_id_awakened(pid, 35, 1, base, _personal_awakening(u)) or match_id(pid, 140, base):
			value = 998.0
		elif _pid_in_list(pid, [596,624], base):
			value = 999.0
		elif _pid_in_list(pid, [97,588], base):
			value = 900.0
		if int(p.get("性别", 0)) == 2:
			value -= 100.0 * maxi(0, int(p.get("休战", 0)))
		if match_id(pid, 36, base) or (match_id(pid, 590, base) and int(p.get("辅助装备", -1)) == 230) or (war_id == 274 and pid == 103):
			value = 900.0
		if pid == 608 and war_id == 226:
			value = 0.0
		# 轻功仅取首个命中项。重新勾选队伍时沿用同一人物的骰值。
		for sid in [140,142,138,139,143,141]:
			if not passive_person_kf(u, sid):
				continue
			if not rolls.has(pid):
				rolls[pid] = randi_range(1, 100)
			value += (300 if sid == 140 else (250 if sid == 142 else 200)) + int(rolls[pid])
			if sid == 141 and match_id(pid, 607, base):
				value += 250.0
			break
		if match_id(pid, 158, base):
			value += 200.0
		u["atb"] = minf(990.0, value)

## 原版集气速度基准（src: dream_v2_zh.lua:147194-147218 & 147326 & 147791-147831 & 147992-147998）
## getnewmove(轻功, inteam) + getnewmove1(内力, 内力最大值, inteam) + 难度倍率 + 暴怒态加速
static func calc_time_add(agility: int, mp: int, mp_max: int, in_team: bool, difficulty: int = 1, rage: int = 0, curr_qg: int = 0, stamina: int = 0) -> int:
	var qg := float(agility)
	if not in_team:
		qg *= 2.0
	var s1 := qg / 40.0
	var x := (float(mp) * 2.0 + float(mp_max)) / 3.0
	if not in_team:
		x *= 2.0
	var s2 := 0.0
	if x > 5600.0:
		s2 = 8.0 + minf((x - 5600.0) / 1200.0, 3.0)
	elif x > 3600.0:
		s2 = 6.0 + (x - 3600.0) / 1000.0
	elif x > 2000.0:
		s2 = 4.0 + (x - 2000.0) / 800.0
	elif x > 800.0:
		s2 = 2.0 + (x - 800.0) / 600.0
	else:
		s2 = x / 400.0
	var base := maxi(3, int(floorf(s1 + s2 + float(stamina) / 30.0)) + 5)
	# Round 67：难度非队内倍率改在 apply_passive_speed 主加项之后结算（src: 147791-147820），
	# 此处只计算基础集气；保留 difficulty 参数以兼容既有调用。
	var base_spd: int = clampi(base, 3, 66)
	if rage >= RAGE_MAX:
		var mult: float = RAGE_SPEED_MULT_SHENXING if curr_qg == 142 else RAGE_SPEED_MULT
		return maxi(1, int(floorf(float(base_spd) * mult)))
	return base_spd

## WarCalSetp 190393–190508：非队员与敌方各加一格，再叠人物天赋和主运轻功。
static func battle_move_steps(u: Dictionary, units: Array, base: Dictionary, war_id: int) -> int:
	var pid := _unit_pid(u)
	var p := _raw_props(u)
	var poison := int(u.get("poison_deg", 0))
	var steps := calc_move_steps(battle_agility(u, base, war_id), int(u.get("stamina", 100)),
			int(u.get("hurt_deg", 0)), poison, bool(u.get("is_party", u.get("team") == "ally")), u.get("team") == "enemy")
	if match_bz(pid, 9, base) or match_id(pid, 638, base) or (match_id(pid, 2, base) and digit_value(_personal_awakening(u), 2) == 1):
		steps += int(poison / 30.0)
	var slowed := move_step_jsyd(u, base)
	if slowed:
		for other in units:
			if other.get("team") != u.get("team") and other.get("alive", false) and match_id(_unit_pid(other), 66, base):
				steps -= 3
		if _unit_flag(u, "DJSG"):
			steps -= 3
		if int(u.get("wlqq", 0)) > 3:
			steps -= 2
	steps = maxi(1, steps)
	if _pid_in_list(pid, [35,97,597], base):
		steps += 3
	if match_id(pid, 5, base):
		steps = maxi(8, steps)
	var aux := int(p.get("辅助装备", -1))
	if (match_id(pid, 590, base) and aux == 230) or match_id(pid, 50, base):
		steps += 2
	if int(p.get("防具", -1)) == 329 and _pid_in_list(pid, [1,566,568], base):
		steps += 2
	steps += maxi(0, int(u.get("move_bonus_active", 0)))
	if int(base.get("畅想", -1)) == 684:
		const FY := preload("res://scripts/data/fangyuan_system.gd")
		steps += FY.move_bonus(u, base)
	if match_id(pid, 596, base) or (match_id(pid, 132, base) and aux in [230,284,285,286,287,288,289]):
		steps = 10
	if slowed:
		if int(u.get("dqhs", 0)) == 2:
			steps -= 3
		if _unit_flag(u, "HGSS"):
			steps -= 3
		if _unit_flag(u, "HGQS"):
			steps -= 2
	if war_id == 296 and pid == 652:
		return 0
	return apply_move_step_mods(u, maxi(0, steps), base)

## 原版移动步数（src: dream_v2_zh.lua:190264-190315）
static func calc_move_steps(agility: int, stamina: int, hurt_deg: int, poison_deg: int, in_party: bool, enemy: bool = false) -> int:
	var x := float(agility)
	var base := 0.0
	if x > 220.0:
		base = 7.0 + (x - 220.0) / 80.0
	elif x > 90.0:
		base = 5.0 + (x - 90.0) / 65.0
	elif x > 30.0:
		base = 3.0 + (x - 30.0) / 30.0
	else:
		base = x / 10.0
	var step := int(floorf(base - float(hurt_deg) / 50.0 - float(poison_deg) / 60.0 + float(stamina) / 70.0 - 1.0))
	return maxi(1, step + int(not in_party) + int(enemy))

# ---------------- 秘籍修炼、人物升级与战后结算 ----------------

## 原版 CC.Exp（src: dream_v2_zh.lua:56644-56677，1..30 级累计经验阈值）
const MAX_LEVEL := 30
const EXP_TABLE := [
	0, 50, 150, 300, 500, 750, 1050, 1400, 1800, 2250, 2750,
	3850, 5050, 6350, 7750, 9250, 10850, 12550, 14350, 16750,
	18250, 21400, 24700, 28150, 31750, 35500, 39400, 43450, 47650, 52000, 60000,
]

## 资质对修炼所需经验的影响。先乘秘籍经验与等级系数，最后再取整。
static func train_exp_percent(iq: int) -> int:
	return (150 - iq) * 2

## 原版 TrainNeedExp(id)（src: dream_v2_zh.lua:39584-39607）
static func train_need_exp(ctx: Variant, pid: int) -> int:
	if ctx == null or not ctx.persons.has(pid):
		return 0
	var p: Dictionary = ctx.persons[pid]
	var tid := int(p.get("修炼物品", -1))
	if tid < 0 or not ctx.things.has(tid):
		return 0
	var thing: Dictionary = ctx.things[tid]
	var wgid := int(thing.get("练出武功", -1))
	var apt := int(p.get("资质", 50))
	var need_exp := int(thing.get("需经验", 0))
	if wgid >= 0:
		var level := 0
		for i in range(1, 13):
			if int(p.get("武功%d" % i, 0)) == wgid:
				level = int(floorf(float(int(p.get("武功等级%d" % i, 0))) / 100.0))
				break
		if level < 9:
			return maxi(1, int(floorf(float(train_exp_percent(apt) * need_exp * (level + 1)) / 100.0)))
		return 2147483647
	return maxi(1, int(floorf(float(train_exp_percent(apt) * need_exp * 2) / 100.0)))

static func _add_person_attr(p: Dictionary, key: String, delta: int, lo: int = 0, hi: int = 999999) -> void:
	if delta == 0:
		return
	p[key] = clampi(int(p.get(key, 0)) + delta, lo, hi)

## AddPersonAttrib 带 Get_Attrib_Max_Limit 上限（src: 23500-23528）
static func _add_person_attr_cap(p: Dictionary, key: String, delta: int, pid: int, base: Dictionary, lo: int = 0) -> void:
	var hi: int = get_attrib_max_limit(p, key, pid, 0, base)
	p[key] = clampi(int(p.get(key, 0)) + delta, lo, hi)

## 原版 War_PersonTrainBook(pid)（src: dream_v2_zh.lua:140630-141301）
## 返回 {"ok": bool, "trained": bool, "messages": Array[String], "wugong_id": int, "level": int}
static func train_book(ctx: Variant, pid: int, war_id: int = -1) -> Dictionary:
	var msgs: Array[String] = []
	if ctx == null or not ctx.persons.has(pid):
		return {"ok": false, "trained": false, "messages": msgs, "wugong_id": -1, "level": 0}
	var p: Dictionary = ctx.persons[pid]
	var tid := int(p.get("修炼物品", -1))
	if war_id == 314:
		return {"ok": true, "trained": false, "messages": msgs, "wugong_id": -1, "level": 0}
	if tid < 0 or not ctx.things.has(tid):
		return {"ok": true, "trained": false, "messages": ["%s 当前尚未装备修炼秘籍" % String(p.get("姓名", "角色"))], "wugong_id": -1, "level": 0}
	var thing: Dictionary = ctx.things[tid]
	var wgid := int(thing.get("练出武功", -1))
	var pname := String(p.get("姓名", "角色"))
	var tname := String(thing.get("名称", "秘籍"))
	var wg_name := String(ctx.wugongs.get(wgid, {}).get("名称", "武功#%d" % wgid)) if wgid >= 0 else ""

	# 若 12 个武功格已满且未习得该武功，原版直接返回（label_90..96）
	if wgid >= 0 and int(p.get("武功12", 0)) > 0:
		var has_wg := false
		for i in range(1, 13):
			if int(p.get("武功%d" % i, 0)) == wgid:
				has_wg = true
				break
		if not has_wg:
			return {"ok": true, "trained": false, "messages": ["%s 武功栏已满，无法继续领悟 %s" % [pname, wg_name]], "wugong_id": wgid, "level": 0}

	# 140652–140742：秘籍剧情强化标记决定第十级与极的尾数。
	var modifier := 0
	var base: Dictionary = ctx.base
	var wg: Dictionary = ctx.wugongs.get(wgid, {})
	var flag116 := int(ctx.things.get(116, {}).get("未知7", 0))
	if wgid in [67, 140] and (int(wg.get("未知3", 0)) == 1 or match_id(pid, 568, base)):
		modifier = 1
	elif (wgid == 25 and ctx.get_s(7, 0, 2, 5) == 1) or (wgid == 87 and ctx.get_d(35, 0, 5) != 6362):
		modifier = 1
	elif wgid == 47:
		if match_id(pid, 35, base) and flag116 == 2:
			modifier = 2
		elif flag116 in [2, 3] or match_id(pid, 596, base):
			modifier = 1
	elif wgid == 45 and (flag116 == 4 or match_id(pid, 596, base)):
		modifier = 1
	var lv10 := 900 + modifier
	var lv11 := 990 + modifier
	var yes1 := false
	var yes2 := false
	var kfnum := -1
	var points := int(p.get("修炼点数", p.get("物品修炼点数", 0)))
	p["修炼点数"] = points

	while true:
		var need := train_need_exp(ctx, pid)
		if need <= 0 or int(p.get("修炼点数", 0)) < need:
			break
		yes1 = true
		_add_person_attr_cap(p, "生命最大值", int(thing.get("加生命最大值", 0)), pid, ctx.base, 1)
		if tid == 139 and not match_id(pid, 37, base):
			_add_person_attr_cap(p, "生命最大值", -15, pid, base, 1)
			p["生命"] = clampi(int(p.get("生命", 1)) - 15, 1, int(p.get("生命最大值", 1)))
		p["生命"] = maxi(1, int(p.get("生命", 1)))
		var chg_nl := int(thing.get("改变内力性质", 0))
		if chg_nl == 3 and not match_bz(pid, 6, base):
			var has_harmonizing_skill := false
			for slot in range(1, 13):
				if int(p.get("武功%d" % slot, 0)) in [85, 108]:
					has_harmonizing_skill = true
					break
			if not has_harmonizing_skill:
				p["内力性质"] = 3
		elif chg_nl == 2:
			if not (tid == 75 and (pid == 0 or int(p.get("内力性质", 0)) == 3)) and not (pid == 0 and wgid == int(p.get("天赋内功", 0))):
				p["内力性质"] = 2
		_add_person_attr_cap(p, "内力最大值", int(thing.get("加内力最大值", 0)) * 3, pid, ctx.base)
		_add_person_attr_cap(p, "攻击力", int(thing.get("加攻击力", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "轻功", int(thing.get("加轻功", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "防御力", int(thing.get("加防御力", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "医疗能力", int(thing.get("加医疗能力", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "用毒能力", int(thing.get("加用毒能力", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "解毒能力", int(thing.get("加解毒能力", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "抗毒能力", int(thing.get("加抗毒能力", 0)), pid, ctx.base)
		var fame625 := int(ctx.persons.get(625, {}).get("声望", 0))
		var bonus_fields: Array[String] = []
		if match_id(pid, 56, base):
			bonus_fields.assign(["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器"])
		else:
			for spec in [[681, 30, "拳掌功夫"], [683, 50, "指法技巧"], [625, 10, "御剑能力"], [77, 20, "耍刀技巧"], [590, 40, "特殊兵器"]]:
				if match_id(pid, int(spec[0]), base) and (pid == 0 or fame625 == int(spec[1])):
					bonus_fields.append(String(spec[2]))
			if match_id(pid, 186, base) and wgid in [1, 6, 10, 15, 16, 23, 109, 165]:
				bonus_fields.append("拳掌功夫")
		for field in ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器"]:
			var delta := int(thing.get("加" + field, 0))
			if delta != 0 and field in bonus_fields:
				delta += 1
			_add_person_attr_cap(p, field, delta, pid, base)
		_add_person_attr_cap(p, "暗器技巧", int(thing.get("加暗器技巧", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "武学常识", int(thing.get("加武学常识", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "品德", int(thing.get("加品德", 0)), pid, ctx.base)
		_add_person_attr_cap(p, "攻击带毒", int(thing.get("加攻击带毒", 0)), pid, ctx.base)
		var atk_times: int = int(thing.get("加攻击次数", 0))
		if atk_times == 1:
			p["左右互搏"] = 1
		elif atk_times == 2:
			if int(p.get("斗转逆转", 0)) == 0:
				var wg43_unk3: int = 0
				if ctx != null and ctx.has_method("wugong"):
					var w43_v: Variant = ctx.wugong(43)
					if w43_v is Dictionary:
						wg43_unk3 = int((w43_v as Dictionary).get("未知3", 0))
				p["斗转逆转"] = 3 if wg43_unk3 == 1 else 2
		elif atk_times == 3:
			if int(p.get("斗转逆转", 0)) == 0:
				p["斗转逆转"] = 1
		p["修炼点数"] = maxi(0, int(p.get("修炼点数", 0)) - need)

		if wgid >= 0:
			yes2 = true
			var found := false
			for i in range(1, 13):
				if int(p.get("武功%d" % i, 0)) == wgid:
					found = true
					var cur_lv := int(p.get("武功等级%d" % i, 0))
					p["武功等级%d" % i] = int(floorf(float(cur_lv + 100) / 100.0)) * 100
					kfnum = i
					break
			if not found:
				for i in range(1, 13):
					if int(p.get("武功%d" % i, 0)) == 0:
						p["武功%d" % i] = wgid
						p["武功等级%d" % i] = 0
						kfnum = i
						break

	# 满 900（第 10 级）时外功升至极 990（src: label_50..59 & label_69）
	if wgid >= 0:
		for i in range(1, 13):
			if int(p.get("武功%d" % i, 0)) == wgid:
				var cur_v := int(p.get("武功等级%d" % i, 0))
				if cur_v >= 900 and cur_v < lv11:
					p["武功等级%d" % i] = lv10
					yes2 = true
					kfnum = i
				break

	var final_lv := 0
	if yes1:
		msgs.append("%s 修炼 %s 成功" % [pname, tname])
	if yes2 and kfnum > 0 and wgid >= 0:
		var lv_raw := int(p.get("武功等级%d" % kfnum, 0))
		if lv_raw == lv10:
			var wg_type := int(ctx.wugongs.get(wgid, {}).get("武功类型", 0))
			var no_extreme := (match_id(pid, 1, base) and wgid == 67) or (match_id(pid, 37, base) and wgid == 94) or (match_id(pid, 38, base) and wgid == 102) or (match_id(pid, 49, base) and wgid == 14)
			var extreme := wg_type not in [11, 12, 13] or wgid in [85, 87, 88] or wgid == int(p.get("天赋内功", 0)) or wgid == int(p.get("天赋轻功", 0)) or (match_bz(pid, 6, base) and wg_type == 12) or (match_bz(pid, 10, base) and wg_type == 11)
			if extreme and not no_extreme:
				p["武功等级%d" % kfnum] = lv11
				lv_raw = lv11
				msgs.append("%s 已修炼到极（第10重）" % wg_name)
			else:
				msgs.append("%s 升为第10级" % wg_name)
		else:
			msgs.append("%s 升为第%d级" % [wg_name, int(floorf(float(lv_raw) / 100.0)) + 1])
		final_lv = int(floorf(float(lv_raw) / 100.0)) + 1
	elif not yes1:
		var need_now := train_need_exp(ctx, pid)
		if need_now >= 2147483647:
			msgs.append("%s 所修「%s」已达满级" % [pname, tname])
		else:
			msgs.append("%s 修炼 %s 点数不足（当前 %d / 需要 %d）" % [pname, tname, int(p.get("修炼点数", 0)), need_now])
	if pid == 0 and yes1 and ctx.has_method("_mirror_to_game_state"):
		for field in ["生命", "生命最大值", "内力最大值", "攻击力", "防御力", "轻功"]:
			ctx.call("_mirror_to_game_state", field, int(p.get(field, 0)))
	return {"ok": true, "trained": yes1 or yes2, "messages": msgs, "wugong_id": wgid, "level": final_lv}

## 原版 InArray_id(value, table)（src: dream_v2_zh.lua:36468-36499，单机 NetBattle==0）
##   value==0 且 Base["畅想"]>0 → 用 畅想；value==615 且 畅想 命中 CC.CLDY → 用对应第二项。
static func _in_array_id(ctx: Variant, value: int, arr: Array) -> bool:
	var v := value
	var cx := int(ctx.base.get("畅想", -1))
	if v == 0 and cx > 0:
		v = cx
	if v == 615:
		for pair in CLDY_PAIRS:
			if cx == int(pair[0]):
				v = int(pair[1])
				break
	for item in arr:
		if int(item) == v:
			return true
	return false

## instruct_32 的背包增删内核（原版 L32487-32506；不含 天书/秘籍首次入手 分支）
static func _bag_add_item(ctx: Variant, thingid: int, num: int) -> int:
	var slot := -1
	for i in range(1, 401):
		if int(ctx.base.get("物品%d" % i, -1)) == thingid:
			slot = i
			ctx.base["物品数量%d" % i] = int(ctx.base.get("物品数量%d" % i, 0)) + num
			break
		if int(ctx.base.get("物品%d" % i, -1)) == -1 and slot < 0:
			# 原版在同一循环里遇到首个空槽就写；若后面已有同 id 槽则不应新建。
			pass
	if slot < 0:
		for i in range(1, 401):
			if int(ctx.base.get("物品%d" % i, -1)) == -1:
				slot = i
				ctx.base["物品%d" % i] = thingid
				ctx.base["物品数量%d" % i] = num
				break
	if slot < 0:
		return -1
	if thingid == 174:
		ctx.gold = int(ctx.base.get("物品数量%d" % slot, 0))
	if int(ctx.base.get("物品数量%d" % slot, 0)) <= 0:
		for i in range(slot + 1, 401):
			ctx.base["物品%d" % (i - 1)] = int(ctx.base.get("物品%d" % i, -1))
			ctx.base["物品数量%d" % (i - 1)] = int(ctx.base.get("物品数量%d" % i, 0))
		ctx.base["物品400"] = -1
		ctx.base["物品数量400"] = 0
	return slot

## 原版 War_PersonTrainDrug(pid)（src: dream_v2_zh.lua:96328-96402）：
##   修炼物品带「练出物品需经验」时，按 物品修炼点数 >= (7 - 截断(资质/15)) * 需经验 判定；
##   背包有「需材料」且数量满足某个「练出物品i / 需要物品数量i」配方时，随机（Rnd(5)+1）选一个
##   数量足够的配方产出 1 件成品、扣对应材料、清空 物品修炼点数。
##   opts: rnd5_override（首抽 Rnd(5) 0..4）、rnd5_sequence（依次抽取，耗尽的后续退回随机）。
## 返回 {"ok","made","new_thing_id","consumed","material_id","messages","draws"}。
static func train_drug(ctx: Variant, pid: int, opts: Dictionary = {}) -> Dictionary:
	var msgs: Array[String] = []
	var out: Dictionary = {
		"ok": true, "made": false, "new_thing_id": -1, "consumed": 0,
		"material_id": -1, "messages": msgs, "draws": 0,
	}
	if ctx == null or not ctx.persons.has(pid):
		out["ok"] = false
		return out
	var p: Dictionary = ctx.persons[pid]
	var tid := int(p.get("修炼物品", -1))
	if tid < 0 or not ctx.things.has(tid):
		return out
	var thing: Dictionary = ctx.things[tid]
	var craft_exp := int(thing.get("练出物品需经验", 0))
	if craft_exp <= 0:
		return out
	var iq := int(p.get("资质", 50))
	var needpoint := (7 - int(float(iq) / 15.0)) * craft_exp
	if int(p.get("物品修炼点数", 0)) < needpoint:
		return out
	var material_id := int(thing.get("需材料", -1))
	var have_material := false
	var material_num := -1
	for i in range(1, 401):
		if int(ctx.base.get("物品%d" % i, -1)) == material_id:
			have_material = true
			material_num = int(ctx.base.get("物品数量%d" % i, 0))
	if not have_material:
		return out
	var enough: Dictionary = {}
	var can_make := false
	for i in range(1, 6):
		var out_id := int(thing.get("练出物品%d" % i, -1))
		if out_id >= 0 and int(thing.get("需要物品数量%d" % i, 0)) <= material_num:
			enough[i] = true
			can_make = true
		else:
			enough[i] = false
	if not can_make:
		return out
	var make_id := 1
	var draws := 0
	while true:
		var r5 := rnd(5)
		if opts.has("rnd5_sequence"):
			var seq_v: Variant = opts.get("rnd5_sequence")
			if seq_v is Array and draws < (seq_v as Array).size():
				r5 = int((seq_v as Array)[draws])
		elif opts.has("rnd5_override") and draws == 0:
			r5 = int(opts.get("rnd5_override"))
		draws += 1
		make_id = clampi(r5, 0, 4) + 1
		# 专属人物覆盖（L96369-96389）
		if tid == 221 and match_id(pid, 88, ctx.base) and bool(enough.get(4, false)):
			make_id = 4
		if tid == 220 and match_id(pid, 89, ctx.base) and bool(enough.get(4, false)):
			make_id = 4
		if tid == 220 and _in_array_id(ctx, pid, [56, 77]) and bool(enough.get(3, false)):
			make_id = 3
		if bool(enough.get(make_id, false)):
			break
		if draws >= 1000:
			for k in range(1, 6):
				if bool(enough.get(k, false)):
					make_id = k
					break
			break
	var new_id := int(thing.get("练出物品%d" % make_id, -1))
	var consume := int(thing.get("需要物品数量%d" % make_id, 0))
	var new_name: String = str(ctx.thing_name(new_id))
	var pname := String(p.get("姓名", "角色"))
	# 原版 instruct_18(newThingID) 两分支都 instruct_32(newThingID, 1)
	_bag_add_item(ctx, new_id, 1)
	_bag_add_item(ctx, material_id, -consume)
	p["物品修炼点数"] = 0
	msgs.append("%s 制造出 %s" % [pname, new_name])
	out["made"] = true
	out["new_thing_id"] = new_id
	out["consumed"] = consume
	out["material_id"] = material_id
	out["draws"] = draws
	return out

## 原版 War_AddPersonLVUP(pid)（src: dream_v2_zh.lua:121314-121471，自由属性点 + 按资质成长）
static func add_person_lvup(ctx: Variant, pid: int) -> Dictionary:
	if ctx == null or not ctx.persons.has(pid):
		return {"leveled": false, "from": 0, "to": 0, "free_points_gained": 0, "free_points_total": 0, "message": ""}
	var p: Dictionary = ctx.persons[pid]
	var cur_lv := int(p.get("等级", 1))
	if cur_lv >= MAX_LEVEL:
		return {"leveled": false, "from": cur_lv, "to": cur_lv, "free_points_gained": 0, "free_points_total": int(p.get("自由属性点", 0)), "message": ""}
	var exp_val := int(p.get("经验", 0))
	var target_lv := cur_lv
	while target_lv < MAX_LEVEL and target_lv < EXP_TABLE.size() and exp_val >= int(EXP_TABLE[target_lv]):
		target_lv += 1
	if target_lv <= cur_lv:
		return {"leveled": false, "from": cur_lv, "to": cur_lv, "free_points_gained": 0, "free_points_total": int(p.get("自由属性点", 0)), "message": ""}
	var add_lv := target_lv - cur_lv
	var hp_grow := int(p.get("生命增长", 5))
	_add_person_attr_cap(p, "生命最大值", (hp_grow + randi_range(1, 2)) * add_lv * 3, pid, ctx.base, 1)
	p["生命"] = int(p.get("生命最大值", 100))
	p["体力"] = 100
	p["受伤程度"] = 0
	p["中毒程度"] = 0
	_add_person_attr_cap(p, "内力最大值", int(floorf(float(add_lv) * float((10 - hp_grow) * 7 + 50))), pid, ctx.base)
	if pid == 0 and int(ctx.base.get("标准", 0)) == 6:
		_add_person_attr_cap(p, "内力最大值", 60 * add_lv, pid, ctx.base)
	p["内力"] = int(p.get("内力最大值", 100))
	# War_AddPersonLVUP 121360–121366：75 的队友身份每次升级额外增加兵器值。
	if pid == 75:
		_add_person_attr_cap(p, "拳掌功夫", randi_range(1, 3) * add_lv, pid, ctx.base)
		for field in ["指法技巧", "御剑能力", "耍刀技巧", "特殊兵器"]:
			_add_person_attr_cap(p, field, (6 + randi_range(1, 2)) * add_lv, pid, ctx.base)

	var iq := maxi(1, int(p.get("资质", 50)))
	var lv_it := cur_lv
	var is_bz := pid == 0 and int(ctx.base.get("标准", 0)) > 0
	for _i in range(add_lv):
		lv_it += 1
		if lv_it % 3 == 0:
			_add_person_attr(p, "参悟点", 1, 0, 999)
		var ups := int(floorf(float(iq - 1) / 15.0)) + 2
		if match_zj(pid, ctx.base) and iq <= 45:
			ups += 1
		if pid == 55 and lv_it > 25:
			ups = 8
		_add_person_attr_cap(p, "攻击力", ups, pid, ctx.base)
		_add_person_attr_cap(p, "防御力", ups, pid, ctx.base)
		_add_person_attr_cap(p, "轻功", ups, pid, ctx.base)
		if is_bz:
			_add_person_attr_cap(p, "攻击力", 1, pid, ctx.base)
			_add_person_attr_cap(p, "轻功", 1, pid, ctx.base)
		if int(p.get("医疗能力", 0)) >= 20:
			_add_person_attr_cap(p, "医疗能力", randi_range(1, 2), pid, ctx.base)
		if int(p.get("用毒能力", 0)) >= 20:
			_add_person_attr_cap(p, "用毒能力", randi_range(1, 2), pid, ctx.base)
		if int(p.get("解毒能力", 0)) >= 20:
			_add_person_attr_cap(p, "解毒能力", randi_range(1, 2), pid, ctx.base)
		if int(p.get("暗器技巧", 0)) >= 20:
			_add_person_attr_cap(p, "暗器技巧", 2, pid, ctx.base)

	p["等级"] = target_lv
	var gain_fp := add_lv * FREE_POINTS_PER_LEVEL
	_add_person_attr(p, "自由属性点", gain_fp, 0, 9999)
	var total_fp := int(p.get("自由属性点", 0))
	if pid == 0 and ctx.has_method("_mirror_to_game_state"):
		for mk in ["等级", "生命", "生命最大值", "内力", "内力最大值", "攻击力", "防御力", "轻功"]:
			ctx.call("_mirror_to_game_state", mk, int(p.get(mk, 0)))
	return {
		"leveled": true,
		"from": cur_lv,
		"to": target_lv,
		"free_points_gained": gain_fp,
		"free_points_total": total_fp,
		"message": "%s 升至 Lv%d（生命 %d / 内力 %d / 自由属性点 +%d，当前可用 %d 点）" % [
			String(p.get("姓名", "角色")), target_lv, int(p["生命最大值"]), int(p["内力最大值"]), gain_fp, total_fp],
	}

## 分配升级自由属性点（攻击力 / 防御力 / 轻功，624 攻击上限 620）。
static func allocate_free_point(ctx: Variant, pid: int, attr_key: String, amount: int = 1) -> Dictionary:
	if ctx == null or not ctx.persons.has(pid):
		return {"ok": false, "spent": 0, "remaining": 0, "value": 0}
	if not (attr_key in ["攻击力", "防御力", "轻功"]) or amount <= 0:
		return {"ok": false, "spent": 0, "remaining": int(ctx.persons[pid].get("自由属性点", 0)), "value": int(ctx.persons[pid].get(attr_key, 0))}
	var p: Dictionary = ctx.persons[pid]
	var avail := int(p.get("自由属性点", 0))
	var cur := int(p.get(attr_key, 0))
	var limit := get_attrib_max_limit(p, attr_key, pid, 0, ctx.base)
	var spend := mini(mini(amount, avail), maxi(0, limit - cur))
	if spend <= 0:
		return {"ok": false, "spent": 0, "remaining": avail, "value": cur}
	p["自由属性点"] = avail - spend
	var nxt := cur + spend
	if pid == 0 and ctx.has_method("set_attrib"):
		ctx.call("set_attrib", 0, attr_key, nxt)
	else:
		p[attr_key] = nxt
	return {"ok": true, "spent": spend, "remaining": int(p["自由属性点"]), "value": nxt}

# ---------------- Round 93：战后状态回写（War_EndPersonData / Health_in_Battle_Reset） ----------------

## 原版 CC.WXZD「不计百战百胜 / 不递减休战」战号表（src: dream_v2_zh.lua:58349-58352）
const WXZD_WARS: Array[int] = [17, 67, 79, 82, 131, 226, 219, 220, 128, 289]
## 原版 Health_in_Battle_Reset 的 nohp / nohp2 名单（src: 185695-185699）
const HP_RESET_NOHP: Array[int] = [143, 144, 145, 146, 147, 148, 585, 586, 587]
const HP_RESET_NOHP2: Array[int] = [592, 593]

## 原版 instruct_16（src: 32051-32082）；inteam(pid) 即 instruct_16(pid)（src: 32008-32010）。
## 战斗态（JY.Status == GAME_WMAP）下就是「pid 是否在 JY.Base[队伍1..15]」：
## 不做 615「无用」映射，也不做畅想→0 映射（那是 inteam1 的口径，src: 32034-32050）。
static func is_in_team(pid: int, base: Dictionary = {}) -> bool:
	if pid < 0:
		return false
	for i in range(1, 16):
		if int(base.get("队伍%d" % i, -1)) == pid:
			return true
	return false

## 原版 Health_in_Battle_Reset（src: 185691-185753）
## hp_bonus_count / hp_normal_count 对应 WAR.HP_Bonus_Count / WAR.HP_Normal_Count：
## 战斗内若已按「血量翻倍」放大过人物生命、或已按六如觉醒 normal_factor 加过生命最大值，此处回退并清标记。
## 引擎战斗单位是人物表的深拷贝（生命倍率只作用在单位上，见 battle_scene 的 hp_applied_mult），
## 故场景层传入空计数表 → 本函数对引擎主流程是空操作；保留完整实现供探针与后续接线核对。
static func health_in_battle_reset(ctx: Variant, pids: Array, hp_bonus_count: Dictionary = {}, hp_normal_count: Dictionary = {}, base: Dictionary = {}) -> Array[String]:
	var lines: Array[String] = []
	if ctx == null:
		return lines
	var hp_type: int = int(base.get("HPTYPE", 1))
	var diff: int = int(base.get("难度", 1))
	for pid_v in pids:
		var pid: int = int(pid_v)
		if pid < 0 or not ctx.persons.has(pid):
			continue
		var p: Dictionary = ctx.persons[pid]
		var normal_factor: int = 0
		if hp_type == 1:
			if match_zj(pid, base):
				if pid in HP_RESET_NOHP:
					p["血量翻倍"] = 1
					normal_factor = 201
				elif pid in HP_RESET_NOHP2:
					p["血量翻倍"] = 1
					normal_factor = 301
		elif diff < 3:
			normal_factor = 201
		elif diff > 2:
			if diff < 5:
				normal_factor = 301
			elif diff >= 5:
				if diff < 7:
					normal_factor = 501
				elif diff == 7:
					normal_factor = 801
		if int(p.get("血量翻倍", 1)) > 1:
			if hp_bonus_count.has(pid):
				var m93: int = int(p.get("血量翻倍", 1))
				p["生命最大值"] = int(float(int(p.get("生命最大值", 0))) / float(m93))
				p["生命"] = int(float(int(p.get("生命", 0))) / float(m93))
				hp_bonus_count.erase(pid)
				lines.append("%s 血量翻倍回退（÷%d）" % [String(p.get("姓名", "角色")), m93])
		if is_in_team(pid, base):
			if int(p.get("血量翻倍", 1)) == 1:
				if int(p.get("六如觉醒", 0)) > 0:
					if hp_normal_count.has(pid):
						var hp_max93: int = int(p.get("生命最大值", 0))
						var hp93: int = int(p.get("生命", 0))
						p["生命最大值"] = hp_max93 - normal_factor
						if int(p["生命最大值"]) < hp93:
							p["生命"] = hp93 - normal_factor
						hp_normal_count.erase(pid)
						lines.append("%s 觉醒生命加成回退（-%d）" % [String(p.get("姓名", "角色")), normal_factor])
	return lines

## 原版 War_EndPersonData（src: 121867-122060）+ 引擎侧「战斗单位终值 → 人物表」回写。
## rows 每行：{"pid", "hp", "mp", "stamina", "hurt", "poison", "ice", "burn", "hp_applied_mult"}；
## 原版战斗直接改 JY.Person，引擎单位是人物表深拷贝，故先按行回写，再执行原版战后结算。
## war_status：1 胜 / 2 败 / 3 平（原版 _t0[422] = War_isEnd()）。
## opts["skip_unit_writeback"]：探针只验证结算段时跳过回写。
## 成就进度由场景转发到本地成就系统，单独调用规则不会写磁盘。
static func war_end_person_data(ctx: Variant, rows: Array, war_status: int, war_id: int, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var lines: Array[String] = []
	var touched: Array[int] = []
	var out: Dictionary = {"lines": lines, "touched": touched}
	if ctx == null:
		return out
	var zhizun: int = int(base.get("至尊", 0))
	var in_wxzd: bool = war_id in WXZD_WARS
	var skip_wb: bool = bool(opts.get("skip_unit_writeback", false))
	var fields: Array = [["生命", "hp"], ["内力", "mp"], ["体力", "stamina"], ["受伤程度", "hurt"], ["中毒程度", "poison"], ["冰封程度", "ice"], ["灼烧程度", "burn"]]
	for row_v in rows:
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v
		var pid: int = int(row.get("pid", -1))
		if pid < 0 or not ctx.persons.has(pid):
			continue
		var p: Dictionary = ctx.persons[pid]
		var pname: String = String(p.get("姓名", "角色"))
		if not skip_wb:
			if row.get("haoling_used", false) and match_id(pid, 625, base) and match_zj(pid, base):
				p["个人觉醒"] = mini(15, int(p.get("个人觉醒", 0)) + 1)
			var cost := int(row.get("tongshou_cost", 0))
			if cost in [25, 50] and match_id(pid, 625, base) and not match_zj(pid, base):
				p["生命最大值"] = maxi(1, int(p.get("生命最大值", 1)) - cost)
				p["个人觉醒"] = int(p.get("个人觉醒", 0)) + 1
			if row.has("pet_data") and match_id(pid, 649, base):
				p["专用1"] = row["pet_data"]
			var m_ap: int = maxi(1, int(row.get("hp_applied_mult", 1)))
			for f in fields:
				if row.has(f[1]):
					var v93: int = int(row[f[1]])
					if String(f[0]) == "生命" and m_ap > 1:
						v93 = int(float(v93) / float(m_ap))
					elif String(f[0]) == "生命" and int(row.get("hp_normal_bonus", 0)) > 0 \
							and v93 > int(p.get("生命最大值", 0)):
						v93 -= int(row["hp_normal_bonus"])
					p[f[0]] = v93
		var in_team: bool = is_in_team(pid, base)
		if zhizun == 1:
			if not in_team:
				p["主运内功"] = 0
				p["主运轻功"] = 0
			else:
				if row.has("curr_ng"):
					p["主运内功"] = int(row["curr_ng"])
				if row.has("curr_qg"):
					p["主运轻功"] = int(row["curr_qg"])
		else:
			p["主运内功"] = 0
			p["主运轻功"] = 0
		var hp_max: int = int(p.get("生命最大值", 0))
		var quarter: float = float(hp_max) / 4.0
		if in_team:
			if war_status == 1:
				var hp0: int = int(p.get("生命", 0))
				var mp_max: int = int(p.get("内力最大值", 0))
				var mp0: int = int(p.get("内力", 0))
				var st0: int = int(p.get("体力", 0))
				p["生命"] = hp0 + int(floorf(float(hp_max - hp0) * 0.3))
				p["内力"] = mp0 + int(floorf(float(mp_max - mp0) * 0.3))
				p["体力"] = st0 + int(floorf(float(100 - st0) * 0.3))
				p["受伤程度"] = int(floorf(float(int(p.get("受伤程度", 0))) / 2.0))
				p["中毒程度"] = int(floorf(float(int(p.get("中毒程度", 0))) / 2.0))
				if float(int(p["生命"])) < quarter:
					p["生命"] = int(floorf(quarter))
					if int(p["生命"]) < 1:
						p["生命"] = 1
				if match_id(pid, 567, base) and not in_wxzd and (war_id < 500 or war_id == 902):
					p["个人觉醒"] = int(p.get("个人觉醒", 0)) + 1
					out["win_count"] = maxi(int(out.get("win_count", 0)), int(p["个人觉醒"]))
					lines.append("%s 百战百胜：个人觉醒 +1（当前 %d）" % [pname, int(p["个人觉醒"])])
			else:
				if match_id(pid, 567, base) and war_id != 226:
					p["个人觉醒"] = 0
				if float(int(p.get("生命", 0))) < quarter:
					p["生命"] = int(floorf(quarter))
				if int(p.get("体力", 0)) < 10:
					p["体力"] = 10
			p["冰封程度"] = 0
			p["灼烧程度"] = 0
			p["出战"] = int(p.get("出战", 0)) + 1
			if not in_wxzd and war_id < 500:
				var xz: int = int(p.get("休战", 0))
				if xz > 1:
					p["休战"] = xz - 1
				elif xz == 1:
					p["休战"] = 0
					if ctx.things.has(78):
						(ctx.things[78] as Dictionary)["未知6"] = -1
		else:
			p["生命"] = hp_max
			p["内力"] = int(p.get("内力最大值", 0))
			p["体力"] = 100
			p["受伤程度"] = 0
			p["中毒程度"] = 0
			p["冰封程度"] = 0
			p["灼烧程度"] = 0
		# 121950-122008：只处理参战者。战斗单位是深拷贝，长春的三维仍保留在人物表。
		if int(row.get("htfl_count", 0)) > 0:
			p["头像代号"] = 117
			p["特色指令"] = 1
			p["天赋外功3"] = 0
		var weapon := int(row.get("jxjl", -1))
		if weapon >= 0 and int(p.get("武器", 0)) == -1 and ctx.things.has(weapon) \
				and int(ctx.things[weapon].get("使用人", 0)) == -1:
			p["武器"] = weapon
			ctx.things[weapon]["使用人"] = pid
		# 内力性质从未由单位回填，存档保留原值。仅在真实轮转过的 26 号身上恢复指令。
		if int(row.get("xxnsbj", -1)) == 3 and match_id(pid, 26, base):
			p["特色指令"] = 1
		if match_id(pid, 649, base):
			p["特色指令"] = 1
		if match_id(pid, 646, base) and ctx.persons.has(646) and int(ctx.persons[646].get("声望", 3)) < 3:
			p["特色指令"] = 1
		if match_id(pid, 104, base):
			p["个人觉醒"] = 0
		if match_id(pid, 118, base):
			p["武功3"] = 152
		if match_id(pid, 55, base) and int(row.get("zbss_jl", -1)) != -1:
			p["武功2"] = int(row["zbss_jl"])
		touched.append(pid)
	_war_end_scene_data(ctx, war_id, war_status)
	return out

## War_EndPersonData 122009-122060。只有 217 号战要求获胜，其他分支败北或平局也执行。
static func _war_end_scene_data(ctx: Variant, war_id: int, war_status: int) -> void:
	if ctx.persons.has(50):
		ctx.persons[50]["武功1"] = 26
	if ctx.wugongs.has(13):
		ctx.wugongs[13]["名称"] = "铁掌"
	match war_id:
		44, 45, 46:
			# instruct_3 的 -2 保留字段 5..7 与 9..10（图片、坐标）。
			var slots: Array = {44: [6, 7], 45: [9], 46: [13]}[war_id]
			for slot in slots:
				ctx.set_d(55, slot, 0, 0 if war_id == 46 else 1)
				for field in [1, 2, 3, 4, 8]:
					ctx.set_d(55, slot, field, 0)
		80:
			var names: Dictionary = {149: "方证", 674: "方生", 169: "空闻", 170: "空性", 673: "空智"}
			for pid in names:
				if ctx.persons.has(pid):
					ctx.persons[pid]["姓名"] = names[pid]
		82:
			ctx.set_s(10, 0, 18, 0, 1)
		175:
			ctx.set_d(32, 12, 0, 1)
			for field in range(1, 8):
				ctx.set_d(32, 12, field, 0)
		214:
			ctx.set_s(10, 0, 19, 0, 1)
		217:
			if war_status == 1:
				ctx.set_s(10, 0, 16, 0, 1)
				ctx.set_s(65, 1, 1, 5, 517)
		334:
			ctx.set_s(128, 25, 23, 1, 0)

# Lua 110732–110764. AddPersonAttrib receives a delta including the current poison.
static func yanji_partner_poison(actor: Dictionary, target: Dictionary, participants: Array, base: Dictionary, roll: int = -1) -> int:
	if not match_id(_unit_pid(actor), 72, base):
		return 0
	var initial := clampi(int(target.get("poison_deg", 0)), 0, 100)
	var poison := initial
	for u in participants:
		if u.get("alive", false) and u.get("team") == actor.get("team") and match_id(_unit_pid(u), 4, base):
			poison = mini(100, poison * 2 + 30 + (roll if roll > 0 else randi_range(1, 10)))
	return poison - initial

# Lua 162763–162782. Reward belongs to the selected protagonist, once per win.
static func victory_ammo(ctx: Variant, war_id: int, victory: bool) -> String:
	if not victory or war_id < 0 or war_id == 226:
		return ""
	var who := int(ctx.base.get("畅想", -1))
	if who not in [153, 164]:
		return ""
	var tid := randi_range(28, 35) if who == 153 else 28
	var count := randi_range(1, 5)
	if _bag_add_item(ctx, tid, count) < 0:
		return ""
	return "获得%s × %d" % [ctx.thing_name(tid), count]

## 固定槽位的无交互剧情授技，与 SetPersonKF 的前一格为空回退规则相同。
static func grant_fixed_story_skill(ctx: Variant, pid: int, slot: int, skill: int, talent_field: String) -> int:
	var target: int = ctx.map_person(pid)
	if slot > 1 and ctx.attrib(target, "武功%d" % (slot - 1)) == 0:
		for next in range(1, 13):
			if ctx.attrib(target, "武功%d" % next) in [0, skill] or next == 12:
				slot = next
				break
	ctx.set_attrib(target, "武功%d" % slot, skill)
	ctx.set_attrib(target, "武功等级%d" % slot, 0)
	ctx.set_attrib(target, talent_field, skill)
	ctx.reset_neili(pid)
	return slot

## 162428–162557：谜之少女胜利后依实际出战者派发一次剧情奖励。
static func trial_story_reward(ctx: Variant, war_id: int) -> String:
	var teammate := int(ctx.cc_vars.get("Teammate", -1))
	var clone := int(ctx.base.get("畅想", -1))
	if war_id == 2003 and teammate == 1 and ctx.attrib(1, "资质") != 50:
		ctx.set_attrib(1, "资质", 50)
		return "胡斐资质提升至50"
	if war_id == 2009:
		var recipient := -1
		if teammate == 82 and ctx.attrib(82, "资质") != 50:
			ctx.set_attrib(82, "资质", 50)
			recipient = 82
		elif clone == 82 and teammate == 0 and ctx.attrib(0, "个人觉醒") == 0:
			ctx.set_attrib(0, "个人觉醒", 1)
			recipient = 0
		if recipient < 0:
			return ""
		for attr in ["攻击力", "防御力", "轻功"]:
			ctx.add_person_attrib(recipient, attr, 10)
		if ctx.has_item(86):
			grant_fixed_story_skill(ctx, 82, 3, 26, "天赋外功2")
		return "宋青书：攻防轻各提升10点"
	if war_id == 2669 and (teammate == 54 or (clone == 54 and teammate == 0)) and ctx.attrib(669, "声望") == 0:
		ctx.set_attrib(669, "声望", 1)
		var recipient := 0 if clone == 54 else 54
		for attr in ["攻击力", "防御力", "轻功"]:
			ctx.add_person_attrib(recipient, attr, 30)
		ctx.set_attrib(recipient, "武功等级2", 0)
		if clone == 54:
			ctx.set_attrib(0, "个人觉醒", ctx.attrib(0, "个人觉醒") + 1)
		return "袁承志：攻防轻各提升30点，金蛇剑法可重新修炼"
	return ""

## 原版 War_EndPersonData 战后经验、秘籍修炼与升级结算（src: dream_v2_zh.lua:121888-122210）
## Round 93：opts["restore"]=false 时跳过「战后恢复 30% + 减半内伤/中毒」（已由 war_end_person_data 统一结算，避免重复）。
static func apply_war_rewards(ctx: Variant, war_id: int, base_exp: int, ally_pids: Array, victory: bool, opts: Dictionary = {}) -> Array[String]:
	var summary: Array[String] = []
	if ctx == null:
		return summary
	var live_pids: Array[int] = []
	for pid_v in ally_pids:
		var pid := int(pid_v)
		if ctx.persons.has(pid):
			live_pids.append(pid)
	if live_pids.is_empty():
		return summary

	var ammo := victory_ammo(ctx, war_id, victory)
	if not ammo.is_empty():
		summary.append(ammo)
	# 162406–162411、162574–162606。战131提示写20，实际传给 AddPersonAttrib 的是50。
	if victory and war_id in [4, 131] and 0 in live_pids:
		var exp_gain: int = ctx.add_person_attrib(0, "实战", 50 if war_id == 131 else 20)
		if exp_gain > 0:
			summary.append("实战增加%d点" % exp_gain)
	if victory and war_id > 2000:
		var trial_reward := trial_story_reward(ctx, war_id)
		if not trial_reward.is_empty():
			summary.append(trial_reward)
	# 原版 162414–162420、162569–162573：达尔巴畅想胜霍都的打狗棒剧情奖励。
	if victory and war_id == 201 and int(ctx.base.get("畅想", -1)) == 160:
		ctx.add_person_attrib(0, "攻击力", 30)
		ctx.add_person_attrib(0, "防御力", 30)
		summary.append("达尔巴：攻击力、防御力各提升30点")
	var war_exp := maxi(1000, base_exp)
	if war_id == 226:
		war_exp = 45000
	var is_super_dummy: bool = war_id == 226 and ctx.persons.has(608) and int(ctx.persons[608].get("内力性质", 0)) == 1
	var live_num := maxi(1, live_pids.size())

	for pid in live_pids:
		var p: Dictionary = ctx.persons[pid]
		var pname := String(p.get("姓名", "角色"))
		if victory:
			if bool(opts.get("restore", true)):
				# 战后恢复 30% 损失血内体力 + 减半内伤/中毒（src: 121890-121899）
				var hp_max := int(p.get("生命最大值", 100))
				var mp_max := int(p.get("内力最大值", 100))
				p["生命"] = clampi(int(p.get("生命", hp_max)) + int(floorf(float(hp_max - int(p.get("生命", hp_max))) * 0.3)), maxi(1, int(hp_max / 4)), hp_max)
				p["内力"] = clampi(int(p.get("内力", mp_max)) + int(floorf(float(mp_max - int(p.get("内力", mp_max))) * 0.3)), 0, mp_max)
				p["体力"] = clampi(int(p.get("体力", 100)) + int(floorf(float(100 - int(p.get("体力", 100))) * 0.3)), 10, 100)
				p["受伤程度"] = int(floorf(float(int(p.get("受伤程度", 0))) / 2.0))
				p["中毒程度"] = int(floorf(float(int(p.get("中毒程度", 0))) / 2.0))

			var gain := 120000 if is_super_dummy else int(floorf(float(war_exp) / float(live_num)))
			var exp_mul := CheatSystemScript.get_exp_mult()
			if exp_mul > 1:
				gain *= exp_mul
			summary.append("%s 获得经验点数 %d" % [pname, gain])
			var train_add := int(floorf(float(gain) * 0.8))
			_add_person_attr(p, "物品修炼点数", train_add, 0, 9999999)
			_add_person_attr(p, "修炼点数", train_add, 0, 9999999)
			if int(p.get("修炼物品", -1)) >= 0:
				var tr := train_book(ctx, pid, war_id)
				for m in tr.get("messages", []):
					summary.append(String(m))
				# 原版 War_PersonTrainBook 之后紧接 War_PersonTrainDrug（L122124-122125）
				var td := train_drug(ctx, pid)
				for m2 in td.get("messages", []):
					summary.append(String(m2))
			_add_person_attr(p, "经验", int(floorf(float(gain) / 2.0)), 0, 9999999)
			var lv := add_person_lvup(ctx, pid)
			if bool(lv.get("leveled", false)):
				summary.append(String(lv.get("message", "")))
	return summary

## 原版 CC.KfName 概率招式名 + 气攻加值 ang（src: dream_v2_zh.lua:132236-132344）
## trigger_roll >= 0 时用于确定性单元测试（1..100，命中条件 20 < roll <= 80）
static func roll_skill_submove(actor: Dictionary, skill_id: int, moves_entry: Dictionary, is_raging: bool, trigger_roll: int = -1, tszs: int = 0, base: Dictionary = {}, dugu_roll50: int = -1) -> Dictionary:
	if skill_id <= 0:
		return {"triggered": false, "name": "", "ang": 0}
	# 132254-132275 JLSD(20,80)：非队伍为 0 < roll < 90，分筋错骨手同样适用。
	var hit := skill_id == 28 or passive_jlsd(actor, 20, 80, base, trigger_roll) or is_raging \
		or match_id(_unit_pid(actor), 76, base) or int(actor.get("ngjl", 0)) == 98 \
		or (passive_person_kf(actor, 98) and passive_jlsd(actor, 30, 70, base))
	if not hit:
		return {"triggered": false, "name": "", "ang": 0}
	if skill_id == 47:
		# 122224、132279–132343：通过普通出招后另判一次，未中沿用九式和1600气攻。
		var practice := int(_raw_props(actor).get("实战", actor.get("war_exp", 0)))
		var threshold := clampi(int(practice / 20.0), 0, 35) + (25 if is_raging else 0)
		if _roll_n(dugu_roll50, 50) <= threshold:
			var wjsyj := true_yj(actor, base) >= 250
			var title := "独孤九剑·无招胜有招" + ("·无剑胜有剑" if wjsyj else "")
			return {"triggered": true, "name": title, "ang": 2300, "wjsyj": wjsyj}
	var moves_v: Variant = moves_entry.get("moves", [])
	if not (moves_v is Array) or (moves_v as Array).is_empty():
		return {"triggered": false, "name": "", "ang": 0}
	var moves: Array = moves_v as Array
	var picked: String = String(moves[randi() % moves.size()]).strip_edges()
	if picked.is_empty():
		return {"triggered": false, "name": "", "ang": 0}
	var ang_val: int = maxi(0, int(moves_entry.get("min_exp", 0)))
	# Round 91：武功 10 百花错拳选定 KFZS 招式后，气攻改用 CC.KFZS[10][TSZS][4]（src: 132334-132346）
	if skill_id == 10 and tszs > 0:
		var kf_e: Dictionary = kfzs_entry(10, tszs)
		if not kf_e.is_empty():
			ang_val = int(kf_e.get("ang", ang_val))
	# 132365–132374。万劫刀法发动招式时，额外气攻固定取熟练度 990 的威力。
	if skill_id == 51 and match_id(_unit_pid(actor), 90, base):
		var knife: Dictionary = actor.get("skill_dict", {})
		if int(knife.get("id", 0)) == 51:
			ang_val += resolved_skill_power(actor, knife, 11, base, {"raw_kungfulv":990})
	return {"triggered": true, "name": picked, "ang": ang_val}

## 原版 WAR.LQZ 受击涨怒公式（src: dream_v2_zh.lua:113532-113675）
static func calc_rage_gain(hurt: int, defender_in_team: bool, difficulty: int) -> int:
	var h: int = maxi(0, hurt)
	var min_r: int = int(h / 10)
	var max_r: int = int(h / 4) + 1
	var r: int = maxi(min_r, randi_range(1, maxi(1, max_r)))
	var diff_bonus: int = 0
	if not defender_in_team:
		if difficulty <= 1:
			diff_bonus = 1
		elif difficulty == 2:
			diff_bonus = 3
		elif difficulty < 5:
			diff_bonus = 5
		else:
			diff_bonus = 9
	return maxi(2, r + 2 + diff_bonus)

## 原版普通出手不自动加怒（预留给特殊内功扩展）
static func calc_attacker_rage_gain() -> int:
	return 0

## 受击怒气被动（src: 113558-113575）：主运蛤蟆功 95 时，
## 怒气增长 += 截断(原增长 × min(1000,蓄力) / 500)（蓄力 1000 时约 3 倍）。
static func passive_rage_gain(u: Dictionary, gain: int, base: Dictionary = {}, attacker: Dictionary = {}) -> int:
	# Round 85：怒气封闭 NQBZ（src: 113469-113471；来源：ID188 精打细算三连、被主运 104 逆运经脉者命中）→ 受击不涨怒
	var protected_gain := match_id(_unit_pid(u), 112, base) or int(u.get("tmp200", u.get("hmg_charge", 0))) > 1000
	if not protected_gain and (int(u.get("nqbz", 0)) == 1 or bool(u.get("tblj", false))):
		return 0
	# 113402–113409：黄蓉攻击走火等WLID非正常状态目标，禁止该次受击怒气上涨。
	if match_id(_unit_pid(attacker), 56, base) and wlid_state(u, base) != 0:
		return 0
	var out: int = maxi(0, gain)
	# 113541–113556。主运132按天书削减涨怒，萧远山和超过1000蓄力者除外。
	if not protected_gain and passive_curr_ng(attacker, 132, base):
		out = int(out * (100 - int(base.get("天书数量", 0)) * 3) / 100.0)
	if passive_curr_ng(u, 95, base):
		var cap: int = mini(1000, maxi(0, int(u.get("hmg_charge", 0))))
		if cap > 0:
			out += int(float(out) * float(cap) / 500.0)
	if match_id(_unit_pid(u),669,base):
		out *= 2 # Lua 113576–113581
	var ink := int(u.get("mhsy", 0))
	if not protected_gain and ink >= 120 and match_id(_unit_pid(attacker), 32, base):
		return 0
	if ink >= 90:
		out = int(out * 0.3)
	elif ink >= 60:
		out = int(out * 0.6)
	elif ink > 0 and ink < 30:
		out = int(out * 1.5)
	return out

# ---------------- Round 51 特色指令：683 应援 / 646 金针 / 118 幻化 ----------------

## 683 应援：标准>0且人物625声望==50（或畅想588/683）单机 → 主角 pid0；网络按 pid 段。
## src: 142918-143165 / 102464-102487 / 173850-173852 / 174092-174093 / 174928-174936
static func yingyuan_hxid(pid: int, base: Dictionary) -> int:
	var netb: int = int(base.get("NetBattle", 0))
	var hxid: int = -1
	if netb == 0:
		var std: int = int(base.get("标准", 0))
		var fame: int = int(base.get("人物625声望", base.get("声望625", 0)))
		var cx: int = int(base.get("畅想", -1))
		if std > 0 and fame == 50:
			hxid = 0
		elif cx == 588 or cx == 683:
			hxid = 0
		return hxid
	else:
		if pid > 501 and pid < 507:
			hxid = 501
		if pid > 511 and pid < 517:
			hxid = 511
	if hxid == -1:
		return -1
	if not (match_bz(hxid, -1, base) or match_id(hxid, 588, base)):
		return -1
	return hxid

static func yingyuan_resolve(caster: Dictionary, units: Array, base: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": false, "target": {}, "reason": "未满足发动条件"}
	if caster.is_empty():
		return out
	var pid: int = _unit_pid(caster)
	var hxid: int = yingyuan_hxid(pid, base)
	if hxid == -1:
		out["reason"] = "无法确定应援的目标主角"
		return out
	if int(caster.get("hp", 0)) <= 500 or int(caster.get("hurt_deg", 0)) >= 20:
		out["reason"] = "条件不足（应援需生命>500、内伤<20）"
		return out

	for uv in units:
		if uv is Dictionary and bool((uv as Dictionary).get("alive", false)) \
				and _unit_pid(uv as Dictionary) == hxid:
			out["ok"] = true
			out["target"] = uv
			return out
	out["reason"] = "没有可应援的目标"
	return out

static func _yingyuan_aura_add(u: Dictionary, key: String) -> void:
	u[key] = mini(200, int(u.get(key, 0)) + 100)

static func yingyuan_apply_aura(u: Dictionary, kind: String) -> bool:
	if u.is_empty():
		return false
	if kind == "gj":
		_yingyuan_aura_add(u, "gj_mjp")
	elif kind == "fy":
		_yingyuan_aura_add(u, "fy_mjp")
	elif kind == "hf":
		_yingyuan_aura_add(u, "hf_mjp")
		# 原版恢复光环：WAR.FXDS[pid] = nil（Round 87 封穴字段统一后写 seal_deg=0）
		u["seal_deg"] = 0
	else:
		return false
	return true

static func tgrts_yingyuan(caster: Dictionary, target: Dictionary, base: Dictionary = {},
		opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "aura": "", "revive": false, "events": []}
	if caster.is_empty() or target.is_empty():
		return out
	var pid: int = _unit_pid(caster)
	var hxid: int = yingyuan_hxid(pid, base)
	if hxid == -1:
		out["reason"] = "无法确定应援的目标主角"
		return out
	if int(caster.get("hp", 0)) <= 500 or int(caster.get("hurt_deg", 0)) >= 20:
		out["reason"] = "条件不足（应援需生命>500、内伤<20）"
		return out
	if _unit_pid(target) != hxid:
		out["reason"] = "目标不是主角"
		return out

	out["ok"] = true
	var awk: int = _personal_awakening(caster)
	var yygh: bool = int(caster.get("yygh", 0)) != 0
	var aura_kind: String = String(opts.get("aura", ""))
	if not yygh and awk >= 1 and awk < 4:
		if awk == 1:
			aura_kind = "gj"
		elif awk == 2:
			aura_kind = "fy"
		else:
			aura_kind = "hf"
		if yingyuan_apply_aura(target, aura_kind):
			out["aura"] = aura_kind
			out["events"] = ["攻击光环" if aura_kind == "gj" else ("防御光环" if aura_kind == "fy" else "恢复光环")]
		caster["yygh"] = 1
	else:
		var enter_random: bool = yygh or awk == 0 or awk == 4
		var revive_attempt: bool = false
		if enter_random:
			if awk == 4:
				var r10: int = int(opts.get("yingyuan_roll10", randi_range(1, 10)))
				revive_attempt = r10 > 7
				if not revive_attempt:
					var r10b: int = int(opts.get("yingyuan_roll10b", randi_range(1, 10)))
					revive_attempt = r10b == 3
			else:
				var r10c: int = int(opts.get("yingyuan_roll10", randi_range(1, 10)))
				revive_attempt = r10c == 3
		if revive_attempt:
			# WAR.tmp[2000+pid] 是已使用的神照复活次数（109091），应援将其清零（143079）。
			var has_token: bool = int(target.get("revive_count", 0)) > 0 or bool(target.get("revive_token", false)) or bool(base.get("tmp2000", false))
			if has_token and not caster.has("fhgh"):
				target.erase("revive_count")
				target.erase("revive_token")
				caster["fhgh"] = 1
				out["revive"] = true
				out["events"] = ["复活光环"]
		# 143081–143107：只有成功复活才跳过普通光环。
		if not out["revive"]:
			if aura_kind == "":
				var r3: int = int(opts.get("yingyuan_roll3", randi_range(1, 3)))
				aura_kind = "gj" if r3 == 1 else ("fy" if r3 == 2 else "hf")
			if yingyuan_apply_aura(target, aura_kind):
				out["aura"] = aura_kind
				out["events"] = ["攻击光环" if aura_kind == "gj" else ("防御光环" if aura_kind == "fy" else "恢复光环")]
	caster["stamina"] = clampi(int(caster.get("stamina", 0)) - 10, 0, 100)
	caster["mp"] = clampi(int(caster.get("mp", 0)) - 150, 0, int(caster.get("mp_max", 0)))
	if int(base.get("畅想", -1)) == 683 and int(base.get("NetBattle", 0)) == 0:
		caster["defending"] = true
	return out

## 646 金针：需体力>=30、内力>=1000、人物646声望<3、背包153或205；耗体力10内力500。
## src: 145458-145537
static func jinzhen_check(caster: Dictionary, base: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件", "item_id": -1}
	if caster.is_empty():
		return out
	if int(caster.get("stamina", 0)) < 30 or int(caster.get("mp", 0)) < 1000:
		out["reason"] = "条件不足（金针需体力≥30、内力≥1000）"
		return out
	if int(base.get("人物646声望", base.get("声望646", 0))) >= 3:
		out["reason"] = "金针已用尽（限 3 次）"
		return out
	var item_id: int = -1
	if _base_has_item(base, 153):
		item_id = 153
	elif _base_has_item(base, 205):
		item_id = 205
	else:
		out["reason"] = "缺少金针（需神雕侠侣或神杖）"
		return out
	out["ok"] = true
	out["item_id"] = item_id
	return out

static func apply_jinzhen_cost(caster: Dictionary) -> Dictionary:
	if caster.is_empty():
		return {"ok": false}
	caster["stamina"] = clampi(int(caster.get("stamina", 0)) - 10, 0, 100)
	caster["mp"] = clampi(int(caster.get("mp", 0)) - 500, 0, int(caster.get("mp_max", 0)))
	caster["defending"] = true
	return {"ok": true}

## 118 幻化：选背包中 jy.类型==2、未知5!=0、id!=118 的秘籍；武功3=练出武功、等级3=990；
## 若原武功3正在主运则清空主运；耗体力10内力500并转防御。src: 144937-145006
static func huanhua_item_ok(jy: Dictionary, tid: int, prebattle: bool = false) -> bool:
	# 战前 WarXWHH 的书目不检查未知5，需确有练出武功的秘籍（156721–156738）。
	if prebattle:
		return tid >= 0 and int(jy.get("类型", 0)) == 2 and int(jy.get("练出武功", -1)) != -1
	if tid <= 0 or tid == 118:
		return false
	if int(jy.get("类型", 0)) != 2:
		return false
	if int(jy.get("未知5", 0)) == 0:
		return false
	if int(jy.get("练出武功", 0)) <= 0:
		return false
	return true

static func apply_huanhua(u: Dictionary, item_jy: Dictionary, tid: int, prebattle: bool = false) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件", "skill_id": 0}
	if u.is_empty():
		return out
	if not prebattle and (int(u.get("stamina", 0)) < 30 or int(u.get("mp", 0)) < 1000):
		out["reason"] = "条件不足（幻化需体力≥30、内力≥1000）"
		return out
	if not huanhua_item_ok(item_jy, tid, prebattle):
		out["reason"] = "该物品不可幻化"
		return out
	var sid: int = int(item_jy.get("练出武功", 0))
	var rp: Dictionary = _raw_props(u)
	var old_s3: int = int(rp.get("武功3", 0))
	if old_s3 > 0:
		if int(rp.get("主运内功", 0)) == old_s3:
			rp["主运内功"] = 0
			u["curr_ng"] = 0
		elif int(rp.get("主运轻功", 0)) == old_s3:
			rp["主运轻功"] = 0
			u["curr_qg"] = 0
	rp["武功3"] = sid
	rp["武功等级3"] = 990
	if not prebattle:
		u["stamina"] = clampi(int(u.get("stamina", 0)) - 10, 0, 100)
		u["mp"] = clampi(int(u.get("mp", 0)) - 500, 0, int(u.get("mp_max", 0)))
	u["defending"] = true
	out["ok"] = true
	out["skill_id"] = sid
	out["events"] = ["幻化"]
	return out

# ---------------- Round 52 特色指令：87 回眸 / 104 易容 / 649 御兽 ----------------

## 87 回眸：无消耗自由行动开关；个人觉醒==1 → 0，否则 → 1。src: 144876-144934
static func toggle_huimou(u: Dictionary) -> Dictionary:
	if u.is_empty():
		return {"ok": false, "reason": "无可行动角色"}
	var rp: Dictionary = _raw_props(u)
	var cur: int = int(rp.get("个人觉醒", u.get("个人觉醒", 0)))
	var nv: int = 0 if cur == 1 else 1
	rp["个人觉醒"] = nv
	if u.has("个人觉醒"):
		u["个人觉醒"] = nv
	u["personal_awakening"] = nv
	return {"ok": true, "awakening": nv, "events": ["贵妃回眸" if nv == 0 else "闭月羞花"]}

## 104 易容：需体力>30；个人觉醒>=1 时必须 match_zj 且个人觉醒<3；耗体力 19（主角）/29。
## src: 143644-143760 / 121952-121959 / 174678-174681
static func yirong_check(caster: Dictionary, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件", "cost": 0}
	if caster.is_empty():
		return out
	if int(caster.get("stamina", 0)) <= 30:
		out["reason"] = "条件不足（易容需体力>30）"
		return out
	var pid: int = _unit_pid(caster)
	var awk: int = _personal_awakening(caster)
	var is_zj: bool = match_zj(pid, base)
	if awk >= 1:
		if not is_zj or awk >= 3:
			return out
	out["ok"] = true
	out["cost"] = 19 if is_zj else 29
	return out

static func apply_yirong(caster: Dictionary, target: Dictionary, enemy_props: Dictionary,
		base: Dictionary = {}, enemy_unit: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件", "swapped": false, "cost": 0}
	var chk: Dictionary = yirong_check(caster, base)
	if not bool(chk.get("ok", false)):
		out["reason"] = String(chk.get("reason", "未满足发动条件"))
		return out
	if target.is_empty() or not bool(target.get("alive", false)):
		out["reason"] = "目标无效"
		return out
	if String(target.get("team", "")) != String(caster.get("team", "")):
		out["reason"] = "只能对同阵营目标易容"
		return out
	var cost: int = int(chk.get("cost", 29))
	caster["stamina"] = clampi(int(caster.get("stamina", 0)) - cost, 0, 100)
	target["buff_azy_r"] = 90
	add_unit_awakening(caster, 1)
	out["ok"] = true
	out["cost"] = cost
	if not target.has("azy_restore") and not enemy_props.is_empty():
		var rp_t: Dictionary = _raw_props(target)
		var orig: Dictionary = {}
		# 稀疏人物表缺失的字段不能补造为 0。
		var fields := ["头像代号"]
		for i in range(1, 6):
			for fk in ["出招动画帧数", "出招动画延迟", "武功音效延迟"]:
				fields.append("%s%d" % [fk, i])
		for key in fields:
			if enemy_props.has(key):
				orig[key] = rp_t.get(key)
				rp_t[key] = enemy_props[key]
		target["azy_restore"] = orig
		# 画面直接读取单位缓存；与人物表一起换装和还原，不改存档中的原始数据。
		var display := {}
		for k in ["head_id", "fight_id", "fight", "fight_style_frames", "fight_style_frames_arr",
				"fight_style_delay_arr", "fight_idle_start", "walk_id", "walk_sprites"]:
			if enemy_unit.has(k):
				display[k] = target.get(k)
				target[k] = enemy_unit[k]
		if not display.is_empty():
			target["azy_display_restore"] = display
		out["swapped"] = true
	return out

## 137524-137550：TBLJ 视敌；内讧可突破普通合击与 WS 保护，不能突破 WGZH。
## 124668 每个攻击段 WS 初值为 0，只有招式明确写入 1 才保护同伴。
static func friendly_hit_allowed(a: Dictionary, d: Dictionary, nzqk: int, flags: Dictionary, base: Dictionary = {}) -> bool:
	if is_same(a, d) or not bool(d.get("alive", true)):
		return false
	if a.get("team") != d.get("team") or bool(d.get("tblj", false)):
		return true
	if bool(flags.get("wgzh", a.get("wgzh", false))):
		return false
	if nzqk > 0:
		return true
	if bool(flags.get("twhj", a.get("twhj", false))):
		return false
	if flags.has("ws"):
		return int(flags.ws) == 0
	return int(a.get("ws", 0)) == 0 and not fixed_friendly_protection(a, int(flags.get("sid", a.get("skill_id", 0))), base, flags)

## 可在选格时确定的 WS 条件，预览不抽取招式概率。
static func fixed_friendly_protection(a: Dictionary, sid: int, base: Dictionary, opts: Dictionary = {}) -> bool:
	var pid := _unit_pid(a)
	if _pid_in_list(pid, [27, 589, 60, 113, 114, 188], base): # 131002、131065、131240
		return true
	if int(opts.get("zddh", 0)) == 286 and _pid_in_list(pid, [82, 171, 320, 629, 675, 676, 677, 678], base):
		return true
	match sid:
		3: return match_id(pid, 83, base)
		26: return _pid_in_list(pid, [50, 55, 69], base) or int(a.get("yybj", 0)) > 10
		47: return match_id_awakened(pid, 35, 3, base, _personal_awakening(a))
		62: return int(_raw_props(a).get("武器", a.get("weapon", -1))) in [217, 218]
		17, 39, 158:
			return int(opts.get("skill_level", a.get("skill_level", 1))) >= LEVEL_CAP and match_id(pid, 129, base) and int(a.get("bdqx", 0)) in [1, 8]
	return false

## 只补 WS 标志。已由 attacker_special_bonus 决定的天赋、四象、太玄等不在此重掷。
static func segment_friendly_protection(a: Dictionary, sid: int, base: Dictionary, opts: Dictionary = {}) -> bool:
	var pid := _unit_pid(a)
	var rp := _raw_props(a)
	var raw := int(a.get("skill_raw_level", 0))
	var mastered := int(opts.get("skill_level", a.get("skill_level", 1))) >= LEVEL_CAP or raw >= 990
	var raging := int(a.get("rage", 0)) >= RAGE_MAX
	var roll := int(opts.get("ws_roll100", -1))
	var sz := clampi(int(float(int(rp.get("实战", a.get("war_exp", 0)))) / 20.0), 0, 35)
	# 132526-132578 灵蛇蓄劲，非暴怒段蓄 100，暴怒段消耗。每段只处理一次。
	var burst := false
	if sid == 144 and mastered and (given_wg(a, 144) or _ws_true_ts(a, base) >= 250):
		if raging:
			burst = int(a.get("lsxj", 0)) >= 300
			a.erase("lsxj")
		else:
			a["lsxj"] = mini(500, int(a.get("lsxj", 0)) + 100)
	if burst or int(a.get("ws", 0)) > 0 or fixed_friendly_protection(a, sid, base, opts):
		return true
	match sid:
		11: # 134711-134747 真·九阴神爪；魔爪不免误伤
			var claw: Dictionary = opts.get("segment_effects", {})
			if claw.has("claw_burst"): return int(claw.claw_burst) == 1500
			if passive_person_kf(a, 107) and int(opts.get("moral", rp.get("品德", 0))) >= 50 \
					and not (match_id(pid, 629, base) and _personal_awakening(a) == 1):
				return passive_jlsd(a, 30, 90, base, roll)
		21: # 134800-134870。玄冥极意的扩圈和无误伤必须与气攻共用一次判定。
			var shared: Dictionary = opts.get("segment_effects", {})
			return bool(shared.cold_burst) if shared.has("cold_burst") else xuanming_burst(a, base, opts)
		26:
			var dragon_shared: Dictionary = opts.get("segment_effects", {})
			if not dragon_shared.has("dragon"):
				dragon_shared["dragon"] = TalentRates.dragon_strike(a, base, opts, load("res://scripts/battle/battle_rules.gd"))
			return int(dragon_shared.dragon.kind) == 1
		3, 25, 39, 40, 45, 67, 80, 123, 145, 147:
			var area_shared: Dictionary = opts.get("segment_effects", {})
			if not area_shared.has("major_burst"): area_shared["major_burst"] = major_burst(a, sid, base, opts)
			return not area_shared.major_burst.is_empty()
		48, 166:
			if mastered and (int(rp.get("葵花", 0)) == 1 or passive_curr_ng(a, 89, base)):
				return raging or passive_jlsd(a, 20, 45 + sz, base, roll)
		148: # 132581-132623、138369-138505 五轮大转按九个落点的敌人数判定
			if given_wg(a, 148) or _ws_true_ts(a, base) >= 250:
				var count := 0
				var center: Vector2i = opts.get("center", Vector2i.ZERO)
				for u in opts.get("units", []):
					if bool(u.get("alive", false)) and u.get("team") != a.get("team") and u.has("cell"):
						var delta: Vector2i = u.cell - center
						if delta.x in [-4, 0, 4] and delta.y in [-4, 0, 4]:
							count += 1
				return count >= 3
	return false

static func friendly_preview(a: Dictionary, d: Dictionary, units: Array, base: Dictionary, war_id: int, opts: Dictionary = {}) -> String:
	var sid := int(a.get("skill_id", 0))
	# 选格预览只能使用已能确定的条件：合击/天赋外功标志由场景按当前选格传入；
	# 不读取单位上残留的旧段 ws/wgzh/twhj，也不调用会抽签的 segment_friendly_protection。
	var flags: Dictionary = opts.duplicate()
	if not flags.has("zddh"): flags["zddh"] = war_id
	if not flags.has("wgzh"): flags["wgzh"] = false
	if not flags.has("twhj"): flags["twhj"] = false
	if not flags.has("sid"): flags["sid"] = sid
	if not flags.has("ws"):
		# 固定保护可按技能与身份确定；其余 WS 保护需要段内掷骰，预览仍保守提示。
		flags["ws"] = 1 if fixed_friendly_protection(a, sid, base, flags) else 0
	if not friendly_hit_allowed(a, d, int(flags.get("nzqk", 0)), flags, base):
		return ""
	var pid := _unit_pid(a)
	if sid == 130 and match_id(pid, 59, base) and int(a.get("lnbx", 0)) > 0:
		return ""
	if match_bz(pid, 6, base) and int(a.get("skill_level", 1)) >= LEVEL_CAP and skill_jy_int(a.get("skill_dict", {}), "武功类型", 0) == 12:
		return ""
	if (sid == 17 and match_id(pid, 65, base)) or (sid == 57 and match_id(pid, 579, base)) or (match_id(pid, 155, base) and bool(d.get("ghlq", false))):
		for u in units:
			if bool(u.get("alive", false)) and match_id(_unit_pid(u), 97, base):
				return "可能误伤"
		return "可能治疗"
	return "可能误伤"

## 96884 IsEnemy：内讧中的同伴接受敌方命中效果，但生命伤害另用 IsEnemy1。
static func is_enemy_hit(a: Dictionary, d: Dictionary, ctx: Dictionary) -> bool:
	# 独立伤害计算可只提供攻守属性，双方都明确同阵营时才套用误伤限制。
	return not a.has("team") or not d.has("team") or a.team != d.team or int(ctx.get("nzqk", 0)) > 0 or bool(d.get("tblj", false))

## 96896 IsEnemy1 不因 NZQK 把同伴改判为敌人，易容中的敌人也走此段。
static func uses_friendly_damage(a: Dictionary, d: Dictionary) -> bool:
	return int(d.get("buff_azy_r", d.get("buff_azyr", 0))) > 0 \
		or (a.has("team") and a.team == d.get("team") and not bool(d.get("tblj", false)))

## 108545-108673：部分招式转为回复，负值表示加血。
static func yirong_hurt(a: Dictionary, d: Dictionary, amount: float, ctx: Dictionary) -> float:
	if not uses_friendly_damage(a, d):
		return amount
	var base: Dictionary = ctx.get("base", {})
	var has97 := false
	var has578 := false
	for u in ctx.get("units", [a, d]):
		if bool(u.get("alive", true)):
			has97 = has97 or match_id(_unit_pid(u), 97, base)
			has578 = has578 or match_id(_unit_pid(u), 578, base)
	if int(ctx.get("nzqk", 0)) == 2 and int(ctx.get("actz", 1)) > 1:
		return int(amount * (0.7 if has578 else 0.5)) + rnd(9)
	var pid := _unit_pid(a)
	if match_id(pid, 669, base) or has97:
		return amount
	var skill: Dictionary = ctx.get("skill_dict", {})
	var sid := int(skill.get("id", 0))
	if int(a.get("ypyy", 0)) > 0:
		return -50.0
	if sid == 57 and match_id(pid, 579, base):
		if bool(ctx.get("commit_hit", false)):
			d["hurt_deg"] = maxi(0, int(d.get("hurt_deg", 0)) - 5)
			d["poison_deg"] = maxi(0, int(d.get("poison_deg", 0)) - 5)
		return -50.0
	if bool(d.get("ghlq", false)) and match_id(pid, 155, base):
		return -30.0
	var mult := 2 if has578 else 1
	if not is_wofang(a):
		return int(amount * 0.05 * mult) + rnd(3)
	var diff := int(ctx.get("difficulty", base.get("难度", 1)))
	var scale := (0.1 if diff == 1 else (0.2 if diff == 2 else 0.3)) * mult
	if sid == 47 and int(_raw_props(a).get("武器", a.get("weapon", -1))) == 324:
		scale *= 1.5 * mult
	return int(amount * scale) + rnd(9)

static func restore_all_yirong(units: Array) -> int:
	var n: int = 0
	if units.is_empty():
		return n
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not u.has("azy_restore"):
			continue
		for source in ["azy_restore", "azy_display_restore"]:
			var dest: Dictionary = _raw_props(u) if source == "azy_restore" else u
			var orig: Dictionary = u.get(source, {})
			for k in orig:
				if orig[k] == null:
					dest.erase(k)
				else:
					dest[k] = orig[k]
			u.erase(source)
		u.erase("buff_azy_r")
		n += 1
	return n

## 649 御兽：专用1 为 JSON 数组 [{id, count}]；捕捉/召唤消耗体力10内力500，召唤后 特色指令=0。
## src: 145168-145458 / 114438-114486
static func pet_list_of(u: Dictionary) -> Array:
	var out: Array = []
	if u.is_empty():
		return out
	var rp: Dictionary = _raw_props(u)
	var v: Variant = rp.get("专用1", u.get("专用1", 0))
	if not (v is String):
		return out
	var txt: String = String(v).strip_edges()
	if txt == "" or txt == "0":
		return out
	var parsed: Variant = JSON.parse_string(txt)
	if not (parsed is Array):
		return out
	for ev in (parsed as Array):
		if ev is Dictionary:
			var ed: Dictionary = ev as Dictionary
			out.append({"id": int(ed.get("id", 0)), "count": int(ed.get("count", 0))})
	return out

static func _pet_store(u: Dictionary, arr: Array) -> void:
	var rp: Dictionary = _raw_props(u)
	var val: Variant = 0
	if not arr.is_empty():
		var clean: Array = []
		for ev in arr:
			if ev is Dictionary:
				clean.append({"id": int((ev as Dictionary).get("id", 0)),
					"count": int((ev as Dictionary).get("count", 0))})
		val = JSON.stringify(clean)
	rp["专用1"] = val
	u["pet_data_changed"] = true
	if u.has("专用1"):
		u["专用1"] = val

static func pet_capture_targets(actor: Dictionary, units: Array, _base: Dictionary = {}) -> Array:
	var out: Array = []
	if actor.is_empty():
		return out
	var acell: Vector2i = actor.get("cell", Vector2i.ZERO)
	var ateam: String = String(actor.get("team", ""))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not bool(u.get("alive", false)):
			continue
		if String(u.get("team", "")) == ateam:
			continue
		var uc: Vector2i = u.get("cell", Vector2i.ZERO)
		if absi(uc.x - acell.x) + absi(uc.y - acell.y) > 8:
			continue
		var rp: Dictionary = _raw_props(u)
		if int(rp.get("性别", u.get("性别", 0))) != 3:
			continue
		# 原版 145576 比较的是人物表与整数，实际并未排除神雕。
		out.append(u)
	return out

static func pet_capture_roll(hp: int, max_hp: int, opts: Dictionary = {}) -> bool:
	if 70 < int(opts.get("pet_roll1", randi_range(1, 100))):
		return true
	if float(hp) < float(max_hp) * 0.7:
		if 90 < int(opts.get("pet_roll2", randi_range(1, 100))):
			return true
	if float(hp) < float(max_hp) * 0.4:
		if 80 < int(opts.get("pet_roll3", randi_range(1, 100))):
			return true
	if float(hp) < float(max_hp) * 0.2:
		if 70 < int(opts.get("pet_roll4", randi_range(1, 100))):
			return true
	return false

static func apply_pet_capture(caster: Dictionary, target: Dictionary, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "captured": false, "pet_id": 0}
	if caster.is_empty() or target.is_empty():
		return out
	var roll_ok: bool = pet_capture_roll(int(target.get("hp", 0)), int(target.get("max_hp", 0)), opts)
	caster["stamina"] = clampi(int(caster.get("stamina", 0)) - 10, 0, 100)
	caster["mp"] = clampi(int(caster.get("mp", 0)) - 500, 0, int(caster.get("mp_max", 0)))
	out["ok"] = true
	if roll_ok:
		var rp_c: Dictionary = _raw_props(caster)
		rp_c["特色指令"] = 0
		if caster.has("特色指令"):
			caster["特色指令"] = 0
		var pet_id: int = _unit_pid(target)
		var arr: Array = pet_list_of(caster)
		arr.append({"id": pet_id, "count": 10})
		_pet_store(caster, arr)
		target["alive"] = false
		target["hp"] = 0
		target["death_t"] = 0.0
		out["captured"] = true
		out["pet_id"] = pet_id
	return out

static func pet_begin_summon(caster: Dictionary, index: int) -> Dictionary:
	var out: Dictionary = {"ok": false, "pet_id": 0, "depleted": false, "count": 0}
	if caster.is_empty():
		return out
	if int(caster.get("stamina", 0)) <= 10 or int(caster.get("mp", 0)) <= 500:
		out["reason"] = "条件不足（御兽需体力>10、内力>500）"
		return out
	var arr: Array = pet_list_of(caster)
	if index < 0 or index >= arr.size():
		out["reason"] = "没有可出战的宠物"
		return out
	var p: Dictionary = arr[index]
	var pet_id: int = int(p.get("id", 0))
	var cnt: int = int(p.get("count", 0)) - 1
	out["pet_id"] = pet_id
	if cnt <= 0:
		arr.remove_at(index)
		out["depleted"] = true
	else:
		p["count"] = cnt
		arr[index] = p
		out["count"] = cnt
	_pet_store(caster, arr)
	var rp_c: Dictionary = _raw_props(caster)
	rp_c["特色指令"] = 0
	if caster.has("特色指令"):
		caster["特色指令"] = 0
	caster["stamina"] = clampi(int(caster.get("stamina", 0)) - 10, 0, 100)
	caster["mp"] = clampi(int(caster.get("mp", 0)) - 500, 0, int(caster.get("mp_max", 0)))
	caster["defending"] = true
	out["ok"] = true
	return out

static func pet_release(caster: Dictionary, index: int) -> Dictionary:
	if caster.is_empty():
		return {"ok": false, "reason": "无可行动角色"}
	var arr: Array = pet_list_of(caster)
	if index < 0 or index >= arr.size():
		return {"ok": false, "reason": "没有该宠物"}
	var removed: Dictionary = arr[index]
	arr.remove_at(index)
	_pet_store(caster, arr)
	return {"ok": true, "pet_id": int(removed.get("id", 0))}

static func pet_on_death(dead: Dictionary, units: Array, _base: Dictionary = {}) -> bool:
	if dead.is_empty():
		return false
	if not dead.has("pet_owner_pid"):
		return false
	var owner_pid: int = int(dead.get("pet_owner_pid", -1))
	var pet_id: int = _unit_pid(dead)
	dead.erase("pet_owner_pid")
	if owner_pid < 0:
		return false
	for uv in units:
		if not (uv is Dictionary):
			continue
		if _unit_pid(uv as Dictionary) != owner_pid:
			continue
		var arr: Array = pet_list_of(uv as Dictionary)
		for i in range(arr.size()):
			if int((arr[i] as Dictionary).get("id", 0)) == pet_id:
				arr.remove_at(i)
				_pet_store(uv as Dictionary, arr)
				return true
	return false

# ---------------- Round 53 特色指令：56/57 奇门遁甲 / 680 饮酒 ----------------

## 56/57 奇门遁甲：在自身为中心的 13×13（56：半径6，四象限各2格）或 17×17（57：半径8，各4格）
## 随机布下 1..6 / 1..8 号门；中心格亦随机。消耗体力10内力500。src: 144409-144515 / 145818-145950
static func dunjia_is57(u: Dictionary, base: Dictionary = {}) -> bool:
	return match_id(_unit_pid(u), 57, base)

static func tgrts_dunjia(caster: Dictionary, base: Dictionary = {}, opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件", "gates": {}, "range": 0, "center": 0}
	if caster.is_empty():
		return out
	var opening := bool(opts.get("opening", false))
	if not opening and (int(caster.get("stamina", 0)) <= 20 or int(caster.get("mp", 0)) <= 1000):
		out["reason"] = "条件不足（奇门遁甲需体力>20、内力>1000）"
		return out
	var is57: bool = dunjia_is57(caster, base)
	var rng: int = 8 if is57 else 6
	var per_q: int = 4 if is57 else 2
	var origin: Vector2i = caster.get("cell", Vector2i.ZERO)
	var gates: Dictionary = {}
	var quad_signs: Array = [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, -1), Vector2i(-1, 1)]
	var val_pool: Array = []
	var pool_v: Variant = opts.get("dunjia_values", null)
	if pool_v is Array and not (pool_v as Array).is_empty():
		val_pool = (pool_v as Array).duplicate()
	else:
		val_pool = _draw_permutation(range(1, rng + 1), opts.get("dunjia_rands"))
	var center_val: int = int(opts.get("dunjia_center", 0))
	if center_val == 0: center_val = randi_range(1, rng)
	if center_val < 1 or center_val > rng:
		center_val = 1
	gates[origin] = center_val
	for qi in range(quad_signs.size()):
		var sg: Vector2i = quad_signs[qi]
		for k in range(per_q):
			var draws: Array = opts.get("dunjia_draws", [])
			var index := qi * per_q + k
			var offset: Vector2i = draws[index] if index < draws.size() else Vector2i(randi_range(1, rng), randi_range(1, rng))
			var cell := origin + sg * offset
			# 原版直接写格子，重合时后写覆盖，不补抽。战场坐标为 0..63。
			if cell.x >= 0 and cell.y >= 0 and cell.x < 64 and cell.y < 64:
				gates[cell] = int(val_pool[index % val_pool.size()])
	if not opening:
		caster["stamina"] = clampi(int(caster.get("stamina", 0)) - 10, 0, 100)
		caster["mp"] = maxi(0, int(caster.get("mp", 0)) - 500)
	out["ok"] = true
	out["gates"] = gates
	out["range"] = rng
	out["center"] = center_val
	return out

## 休门（2）：减伤 10%、每时序内伤 -1；NPC 56 未入队自带。
static func has_xiu_gate(u: Dictionary, base: Dictionary = {}) -> bool:
	if u.is_empty():
		return false
	if int(u.get("djwz", 0)) == 2:
		return true
	if match_id(_unit_pid(u), 56, base):
		var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
		if not in_team:
			return true
	return false

## 回气、禁复活允许 NPC 57 在战314/316 外自带。暴击和连击始终要求实际位于死门。
static func death_gate_active(u: Dictionary, base: Dictionary = {}, warid: int = -1) -> bool:
	if u.is_empty():
		return false
	if int(u.get("djwz", 0)) == 7:
		return true
	if match_id(_unit_pid(u), 57, base):
		var in_team: bool = bool(u.get("is_party", String(u.get("team", "")) == "ally"))
		if not in_team and warid != 314 and warid != 316:
			return true
	return false

## 124740：本场第一次出现死门/悲天悯人、ID579 带 DBZT 使用 57、ID90 使用 51 时
## WAR.DSSM=1，整场禁止复活。`dssm` 是本场状态，不随段或单位清除。
static func dssm_trigger(a: Dictionary, skill_id: int, base: Dictionary = {}, warid: int = -1) -> bool:
	if death_gate_active(a, base, warid):
		return true
	if skill_id == 57 and match_id(_unit_pid(a), 579, base) and int(a.get("dbzt", 0)) > 0:
		return true
	return skill_id == 51 and match_id(_unit_pid(a), 90, base)

## 景门（5）攻击附带冰封 15；杜门（6）攻击附带灼烧 10；死门命中目标标记不可复活。
static func apply_dunjia_attack_status(a: Dictionary, d: Dictionary, base: Dictionary = {}, warid: int = -1) -> Dictionary:
	var out: Dictionary = {"ice_added": 0, "burn_added": 0, "events": [], "death_gate": false}
	if a.is_empty() or d.is_empty():
		return out
	if String(a.get("team", "")) == String(d.get("team", "")):
		return out
	var d_pid: int = _unit_pid(d)
	if int(a.get("djwz", 0)) == 5:
		var ice_immune: bool = d_pid == 607 or drug_has(d, "XB") \
			or _unit_flag(d, "DrugXB") or _unit_flag(d, "SXMBF") \
			or _unit_flag(d, "ZMSZ") or _unit_flag(d, "MYBF")
		if not ice_immune:
			# 112823：与该次受击的冰封上限共用防具63/329档位。
			var armor := int(_raw_props(d).get("防具", d.get("armor", -1)))
			var cap := 75 if armor == 63 else (50 if armor == 329 else 100)
			var old_ice: int = int(d.get("ice_deg", 0))
			d["ice_deg"] = clampi(old_ice + 15, 0, cap)
			out["ice_added"] = int(d["ice_deg"]) - old_ice
			(out["events"] as Array).append("景门·冰封")
	if int(a.get("djwz", 0)) == 6:
		var rogue_fire: bool = bool(a.get("is_party", false)) and (int(base.get("模式", 0)) >= 2 or int(base.get("BossRush", 0)) != 0) and 8 in base.get("Rogue效果", [])
		var burn_immune: bool = drug_has(d, "XB") or _unit_flag(d, "DrugXB") \
			or _unit_flag(d, "SXMBF") or _unit_flag(d, "ZMSZ") or _unit_flag(d, "MYZS") or rogue_fire
		if not burn_immune and int(d.get("burn_deg", 0)) < 50:
			var old_burn: int = int(d.get("burn_deg", 0))
			d["burn_deg"] = clampi(old_burn + 10, 0, 50)
			out["burn_added"] = int(d["burn_deg"]) - old_burn
			(out["events"] as Array).append("杜门·灼烧")
	if death_gate_active(a, base, warid):
		d["no_revive_mark"] = true
		out["death_gate"] = true
		(out["events"] as Array).append("死门")
	return out

## 680 饮酒：菜单 1..5 = 梨花酒22/玉露酒23/即墨老酒24/五宝花蜜酒25/玄冰碧火酒223。
## Buffs: HJLH 40, HJYL 50, HJJM 60, HJHM 80, HJXB 100 (+10 若辅助装备228)，上限300；
## 223 另加 DrugXB +100（上限200）。DZMD 条件见 src: 146510-146556。
static func yinjiu_wine_id(index: int) -> int:
	match index:
		1: return 22
		2: return 23
		3: return 24
		4: return 25
		5: return 223
	return -1

static func yinjiu_has_any(base: Dictionary) -> bool:
	for wid in [22, 23, 24, 25, 223]:
		if _base_has_item(base, wid):
			return true
	return false

static func yinjiu_buff_add(u: Dictionary, key: String, add: int, cap: int) -> void:
	u[key] = mini(cap, int(u.get(key, 0)) + add)

static func apply_yinjiu(u: Dictionary, index: int, pill_opts: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "wine_id": 0, "dzmd": false, "reason": "未满足发动条件"}
	if u.is_empty():
		return out
	var wid: int = yinjiu_wine_id(index)
	if wid < 0:
		return out
	var bonus: int = 10 if int(_raw_props(u).get("辅助装备", _unit_aux_id(u))) == 228 else 0
	match index:
		1:
			yinjiu_buff_add(u, "hj_lh", 40 + bonus, 300)
		2:
			yinjiu_buff_add(u, "hj_yl", 50 + bonus, 300)
		3:
			yinjiu_buff_add(u, "hj_jm", 60 + bonus, 300)
		4:
			yinjiu_buff_add(u, "hj_hm", 80 + bonus, 300)
		5:
			# 146451–146457、146483–146485：先按物品服用，再叠指令酒效。
			apply_battle_pill(u, u, ContentDB.get_item(str(wid)), pill_opts)
			yinjiu_buff_add(u, "hj_xb", 100 + bonus, 300)
			drug_add(u, "XB", 100 + bonus, 200)
	var dz := wine_drunk(u)
	u["dzmd"] = dz
	out["ok"] = true
	out["wine_id"] = wid
	out["dzmd"] = dz
	return out

static func wine_drunk(u: Dictionary) -> bool:
	if int(u.get("hj_xb", 0)) > 0:
		return true
	var kinds := 0
	for key in ["hj_lh", "hj_yl", "hj_jm", "hj_hm"]:
		if int(u.get(key, 0)) > 0:
			kinds += 1
	return kinds >= 2

## 680 HJCS 交替：第1次 return 0（不耗行动），第2次 return 1（耗行动）并归零。
static func yinjiu_cs_step(cs: int) -> Dictionary:
	var ncs: int = cs + 1
	var consume_action: bool = false
	if ncs == 1:
		consume_action = false
	elif ncs == 2:
		consume_action = true
		ncs = 0
	else:
		ncs = 0
	return {"consume_action": consume_action, "next_cs": ncs}

# ---------------- Round 54 特色指令：556 法术（定身法/安身法/聚形散气） ----------------

## 556 法术：子菜单按 参悟21/27/33 启用；法力存于 专用1。
## src: 141304-141440 / 144049-144408 / 145966-146095 / 175175-175210 / 114515-114560 / 121952
static func fashu_canwu(u: Dictionary, n: int) -> int:
	if u.is_empty():
		return 0
	return int(_raw_props(u).get("参悟%d" % n, 0))

static func fashu_options(u: Dictionary) -> Array:
	var out: Array = []
	if u.is_empty():
		return out
	if fashu_canwu(u, 21) == 1:
		out.append({"index": 1, "label": "定身法"})
	if fashu_canwu(u, 27) == 1:
		out.append({"index": 2, "label": "安身法"})
	if fashu_canwu(u, 33) == 1:
		out.append({"index": 3, "label": "聚形散气"})
	return out

static func fashu_mana(u: Dictionary) -> int:
	if u.is_empty():
		return 0
	var rp: Dictionary = _raw_props(u)
	var v: Variant = rp.get("专用1", u.get("专用1", 0))
	if v is String:
		var s: String = String(v).strip_edges()
		if s.is_valid_int():
			return int(s)
		return 0
	return int(v)

static func fashu_set_mana(u: Dictionary, val: int) -> void:
	var rp: Dictionary = _raw_props(u)
	rp["专用1"] = val
	u["专用1"] = val

## 定身法：参悟21==1；DSF 冷却为空；法力 >= 25+10*参悟26；8 格（RealJL）内敌方候选。
static func fashu_dingshen_check(caster: Dictionary, units: Array, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件", "mana_cost": 0, "candidates": []}
	if caster.is_empty():
		return out
	if fashu_canwu(caster, 21) != 1:
		return out
	if int(caster.get("dsf", 0)) > 0:
		out["reason"] = "离定身法冷却结束还有%d时序" % int(caster.get("dsf", 0))
		return out
	var cost: int = 25 + 10 * fashu_canwu(caster, 26)
	if fashu_mana(caster) < cost:
		out["reason"] = "法力不足，无法施展定身法"
		return out
	var cands: Array = []
	var acell: Vector2i = caster.get("cell", Vector2i.ZERO)
	var ateam: String = String(caster.get("team", ""))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv as Dictionary
		if not bool(u.get("alive", false)) or String(u.get("team", "")) == ateam:
			continue
		var uc: Vector2i = u.get("cell", Vector2i.ZERO)
		if absi(uc.x - acell.x) + absi(uc.y - acell.y) <= 8:
			cands.append(u)
	if cands.is_empty():
		out["reason"] = "周围八格没有敌人"
		return out
	out["ok"] = true
	out["mana_cost"] = cost
	out["candidates"] = cands
	return out

static func apply_dingshen(caster: Dictionary, target: Dictionary, units: Array, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "targets": [], "finish_gauge": 0.0, "amount": 0}
	if caster.is_empty() or target.is_empty():
		return out
	var cost: int = 25 + 10 * fashu_canwu(caster, 26)
	if fashu_mana(caster) < cost:
		out["reason"] = "法力不足，无法施展定身法"
		return out
	var amount: int = 30 + 10 * fashu_canwu(caster, 23)
	var cooldown: int = 150 - 25 * fashu_canwu(caster, 25)
	var targets: Array = [target]
	if fashu_canwu(caster, 24) > 0:
		var tcell: Vector2i = target.get("cell", Vector2i.ZERO)
		var tteam: String = String(target.get("team", ""))
		for uv in units:
			if not (uv is Dictionary):
				continue
			var u: Dictionary = uv as Dictionary
			if u == target or not bool(u.get("alive", false)):
				continue
			if String(u.get("team", "")) != tteam:
				continue
			var uc: Vector2i = u.get("cell", Vector2i.ZERO)
			if absi(uc.x - tcell.x) + absi(uc.y - tcell.y) <= 3:
				targets.append(u)
	for tv in targets:
		var t: Dictionary = tv as Dictionary
		var old_seal: int = int(t.get("seal_deg", 0))
		var new_seal: int = old_seal + amount
		if new_seal > 50:
			new_seal = 50
		if new_seal < 1:
			new_seal = 0
		t["seal_deg"] = new_seal
		var old_rage: int = int(t.get("rage", 0))
		var nr: int = old_rage - 20
		if nr > 80:
			nr = 80
		if nr < 1:
			nr = 0
		t["rage"] = nr
		t["dsfsx_owner"] = _unit_pid(caster)
		t["dsfsx_stacks"] = fashu_canwu(caster, 23) * 2
	fashu_set_mana(caster, fashu_mana(caster) - cost)
	caster["dsf"] = cooldown
	var finish_gauge: float = 600.0
	if fashu_canwu(caster, 26) == 1:
		caster["dsfsj"] = 1
		finish_gauge = 0.0
	out["ok"] = true
	out["targets"] = targets
	out["amount"] = amount
	out["finish_gauge"] = finish_gauge
	out["events"] = ["定身"]
	return out

## 安身法：参悟27==1；ASF 冷却为空；法力 >= 25+15*limitX(参悟32,0,1)；
## 半径 6+参悟28 菱形领域：内部（含边界）field12=1，边界外环覆盖为 2；持续 100+30*参悟28；冷却200。
static func apply_anshen(caster: Dictionary, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "asfw": {}, "cells": [], "finish_gauge": 500.0, "reason": "未满足发动条件"}
	if caster.is_empty():
		return out
	if fashu_canwu(caster, 27) != 1:
		return out
	if int(caster.get("asf", 0)) > 0:
		out["reason"] = "离安身法冷却结束还有%d时序" % int(caster.get("asf", 0))
		return out
	var c32: int = clampi(fashu_canwu(caster, 32), 0, 1)
	var cost: int = 25 + 15 * c32
	if fashu_mana(caster) < cost:
		out["reason"] = "法力不足，无法施展安身法"
		return out
	var radius: int = 6 + fashu_canwu(caster, 28)
	var origin: Vector2i = caster.get("cell", Vector2i.ZERO)
	var asfw: Dictionary = {}
	var cells: Array = []
	for dx in range(-radius, radius + 1):
		for dy in range(-radius, radius + 1):
			if absi(dx) + absi(dy) <= radius:
				var c: Vector2i = origin + Vector2i(dx, dy)
				asfw[c] = 1
				cells.append(c)
	for dx2 in range(-radius, radius + 1):
		for dy2 in range(-radius, radius + 1):
			if absi(dx2) + absi(dy2) == radius:
				var c2: Vector2i = origin + Vector2i(dx2, dy2)
				asfw[c2] = 2
	fashu_set_mana(caster, fashu_mana(caster) - cost)
	caster["asfsx"] = 100 + fashu_canwu(caster, 28) * 30
	caster["asf"] = 200
	caster["asffw_cells"] = cells
	out["ok"] = true
	out["asfw"] = asfw
	out["cells"] = cells
	out["radius"] = radius
	out["finish_gauge"] = 500.0
	out["events"] = ["安身法"]
	return out

## 聚形散气：参悟33==1；JXSQ 冷却为空；场上没有存活 615；法力 >= 30+15*参悟38+10*参悟35。
static func fashu_juxing_check(caster: Dictionary, units: Array, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "未满足发动条件", "mana_cost": 0, "range": 0}
	if caster.is_empty():
		return out
	if fashu_canwu(caster, 33) != 1:
		return out
	if int(caster.get("jxsq", 0)) > 0:
		out["reason"] = "离聚形散气冷却结束还有%d时序" % int(caster.get("jxsq", 0))
		return out
	for uv in units:
		if uv is Dictionary and bool((uv as Dictionary).get("alive", false)) \
				and _unit_pid(uv as Dictionary) == 615:
			out["reason"] = "战场上假身所需编号已存在，无法召唤"
			return out
	var cost: int = 30 + 15 * fashu_canwu(caster, 38) + 10 * fashu_canwu(caster, 35)
	if fashu_mana(caster) < cost:
		out["reason"] = "法力不足，无法聚形"
		return out
	out["ok"] = true
	out["mana_cost"] = cost
	out["range"] = 6 + int(float(fashu_canwu(caster, 35)) * 0.5)
	return out

static func juxing_clone_props(caster: Dictionary, base: Dictionary = {}) -> Dictionary:
	var rp: Dictionary = _raw_props(caster)
	var percent: float = (3.0 + float(fashu_canwu(caster, 34))) * 0.1
	var out: Dictionary = rp.duplicate(true)
	out["person_id"] = 615
	out["无用"] = _unit_pid(caster)
	out["姓名"] = "假身"
	var max_hp_c: int = int(caster.get("max_hp", 0))
	var max_mp_c: int = int(caster.get("mp_max", 0))
	out["生命最大值"] = int(float(max_hp_c) * percent)
	out["生命"] = int(float(max_hp_c) * percent)
	out["内力最大值"] = int(float(max_mp_c) * percent)
	out["内力"] = int(float(max_mp_c) * percent)
	out["攻击力"] = int(float(int(caster.get("atk", 0))) * percent)
	out["防御力"] = int(float(int(caster.get("def", 0))) * percent)
	out["轻功"] = int(float(int(caster.get("agi", 0))) * percent)
	for k in ["医疗能力", "用毒能力", "解毒能力", "拳掌功夫", "指法技巧", "御剑能力",
			"耍刀技巧", "特殊兵器", "暗器技巧", "武学常识", "攻击带毒"]:
		out[k] = int(float(int(rp.get(k, 0))) * percent)
	out["受伤程度"] = 0
	out["中毒程度"] = 0
	out["冰封程度"] = 0
	out["灼烧程度"] = 0
	out["特色指令"] = 0
	out["武器"] = -1
	out["副手"] = -1
	out["防具"] = -1
	out["辅助装备"] = -1
	if fashu_canwu(caster, 38) == 1:
		if int(rp.get("斗转逆转", 0)) == 1:
			out["斗转逆转"] = 3
	else:
		out["左右互搏"] = 0
		out["斗转逆转"] = 0
	return out

static func fashu_juxing_build(caster: Dictionary, base: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"ok": false, "clone_props": {}, "jxjs": 0, "swap": false, "finish_gauge": 0.0}
	if caster.is_empty():
		return out
	var cost: int = 30 + 15 * fashu_canwu(caster, 38) + 10 * fashu_canwu(caster, 35)
	if fashu_mana(caster) < cost:
		out["reason"] = "法力不足，无法聚形"
		return out
	fashu_set_mana(caster, fashu_mana(caster) - cost)
	caster["jxsq"] = 200
	caster["defending"] = true
	out["ok"] = true
	out["clone_props"] = juxing_clone_props(caster, base)
	out["jxjs"] = 60 + fashu_canwu(caster, 35) * 10
	out["swap"] = fashu_canwu(caster, 37) == 1
	out["finish_gauge"] = 0.0
	return out
