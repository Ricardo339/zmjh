## R103：原版人物的全场时序光环及回合结束规则。
extends RefCounted

static func _same_side(u: Dictionary, v: Dictionary) -> bool:
	return String(u.get("team", "")) == String(v.get("team", ""))

static func has_person(u: Dictionary, units: Array, pid: int, allied: bool, base: Dictionary, rules: GDScript) -> bool:
	for unit in units:
		if unit is Dictionary and bool(unit.get("alive", false)) and _same_side(u, unit) == allied and rules.match_id(rules._unit_pid(unit), pid, base):
			return true
	return false

## 174129–174155 与 175531–175543。
static func poison_aura(u: Dictionary, units: Array, base: Dictionary, rules: GDScript) -> int:
	var pid: int = rules._unit_pid(u)
	if not has_person(u, units, 570, false, base, rules):
		return 0
	if rules.match_id(pid, 2, base):
		return 1 if has_person(u, units, 1, true, base, rules) else 0
	if rules.match_id_awakened(pid, 53, 1, base, rules._personal_awakening(u)):
		return 0
	if rules.match_id(pid, 1, base) and has_person(u, units, 2, true, base, rules):
		return 0
	return 1

static func ice_aura(u: Dictionary, units: Array, base: Dictionary, rules: GDScript) -> int:
	if not has_person(u, units, 497, false, base, rules):
		return 0
	var rp: Dictionary = rules._raw_props(u)
	if int(u.get("asfw", 0)) > 0 and int(rp.get("参悟31", 0)) > 0 and rules.match_id(rules._unit_pid(u), 556, base):
		return 0
	return 2

## 159774–159814、160434–160451。
static func end_action(u: Dictionary, base: Dictionary, delta: Dictionary, events: Array, rules: GDScript) -> void:
	var pid: int = rules._unit_pid(u)
	if rules.match_id(pid, 54, base) and int(u.get("hurt_deg", 0)) > 0:
		delta["hurt"] = int(delta.get("hurt",0)) - int(u.hurt_deg)
		u["hurt_deg"] = 0
		events.append("志垂日月回复内伤")
	if rules.match_id(pid, 126, base) and int(u.get("poison_deg", 0)) > 0:
		var cut := mini(25, int(u.poison_deg))
		u["poison_deg"] -= cut
		delta["poison"] = -cut
		events.append("清水解毒")
	if rules.match_id(pid, 624, base):
		var mp := int(u.get("mp", 0))
		if mp < 2000:
			u["mp"] = mini(int(u.get("mp_max", mp)), mp + 2000)
			delta["mp"] = int(delta.get("mp", 0)) + int(u.mp) - mp
			events.append("内力回复")
		var stamina := int(u.get("stamina", 0))
		if stamina < 50:
			u["stamina"] = stamina + 50
			delta["stamina"] = int(delta.get("stamina", 0)) + 50
			events.append("体力回复")

## 108908–108926、159860–159873。单轮最高命中伤害的三分之一，行动结束消费一次。
static func record_lipo_damage(u: Dictionary, damage: int, base: Dictionary, rules: GDScript) -> void:
	if damage > 0 and rules.match_id_awakened(rules._unit_pid(u), 36, 1, base, rules._personal_awakening(u)):
		u["lipo_recovery"] = mini(400, maxi(int(u.get("lipo_recovery", 0)), int(damage / 3.0)))


static func take_lipo_recovery(u: Dictionary) -> int:
	var value := int(u.get("lipo_recovery", 0))
	u.erase("lipo_recovery")
	return value


## 128914–128959。
static func foguang(u: Dictionary, base: Dictionary, opts: Dictionary, rules: GDScript) -> bool:
	var pid: int = rules._unit_pid(u)
	var rp: Dictionary = rules._raw_props(u)
	var awake := int(rp.get("个人觉醒", 0))
	var m646 := bool(rules.match_id_awakened(pid, 646, 1, base, awake))
	if m646 and (rules.passive_curr_ng(u, 162, base) or (rules.passive_curr_ng(u, 106, base) and int(rp.get("九阳", 0)) == 3)):
		return true
	var eligible := m646 or bool(rules.match_id(pid, 6, base)) or (awake == 2 and bool(rules.match_id(pid, 629, base)))
	if rules.match_id(pid, 564, base):
		eligible = eligible or int(rp.get("天赋内功", u.get("tf_ng", 0))) in [162, 106]
	return eligible and int(rules._roll_n(opts.get("foguang_roll10"), 10)) < 6

## 98449–98476：凝血神爪只在当前段首次命中叠 20 时序。
static func congeal(a: Dictionary, d: Dictionary, skill_id: int, base: Dictionary, segment: Dictionary, opts: Dictionary, rules: GDScript) -> bool:
	if skill_id != 157 or segment.has("congeal_applied"):
		return false
	var master := bool(rules.match_id(rules._unit_pid(a), 563, base))
	if not master and not rules.passive_jlsd(a, 10, 45, base, int(opts.get("congeal_roll100", -1))):
		return false
	segment["congeal_applied"] = true
	rules.nil_add_set(d, "nxsz", 20, 70 if master else 50)
	return true
# 原版 WARSZJY 敌人首击实战表（58622）。
const EXPERIENCE_BY_TARGET = [
	3, 2, 5, 2, 30, 8, 5, 5, 5, 5, 5, 5, 5, 5, 3, 2,
	2, 10, 8, 4, 4, 5, 4, 2, 2, 15, 30, 2, 3, 2, 3, 3,
	3, 3, 5, 3, 4, 4, 8, 8, 4, 4, 4, 4, 2, 5, 3, 4,
	3, 25, 4, 2, 3, 3, 4, 4, 10, 5, 5, 10, 3, 10, 3, 10,
	10, 2, 8, 3, 10, 7, 8, 3, 3, 3, 4, 2, 2, 2, 2, 4,
	2, 2, 2, 3, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2,
	7, 7, 4, 4, 2, 2, 12, 2, 2, 2, 3, 3, 3, 3, 3, 7,
	10, 35, 3, 10, 8, 8, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3,
	12, 3, 3, 3, 3, 3, 3, 3, 2, 3, 2, 10, 2, 2, 2, 2,
	2, 2, 2, 2, 10, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3,
	3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 4, 3, 4, 4, 4, 2,
	2, 2, 2, 2, 2, 2, 3, 7, 7, 4, 3, 5, 5, 3, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 6,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 3, 3, 2, 3, 2, 3, 2, 2, 2, 3, 2, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 5, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 5, 5, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
	4, 2, 3, 5, 2, 10, 8, 10, 2, 3, 2, 2, 2, 2, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 10, 9, 9, 3, 2, 2, 2, 9,
	9, 5, 8, 35, 6, 3, 3, 5, 3, 3, 8, 5, 3, 3, 12, 0,
	1, 1, 1, 1, 1, 1, 0, 8, 1, 1, 1, 1, 1, 1, 1, 35,
	2, 8, 8, 8, 5, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0,
	0, 0, 0, 2, 4, 2, 1, 1, 5, 1, 1, 3, 1, 1, 1, 1,
	1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 10, 1, 5, 12,
	3, 3, 2, 2, 2, 2, 35, 20, 2, 2, 2,
]


## 114586–114674：每个敌人首次受队伍成员攻击时增加实战；桃谷共享经 AddPersonAttrib 统一入口。
static func first_hit_training(a: Dictionary, d: Dictionary, units: Array, base: Dictionary, war_id: int, event_ctx: Variant, rules: GDScript) -> int:
	if not bool(a.get("is_party", false)) or _same_side(a, d) or bool(d.get("szjpyx", false)) or war_id in rules.WXZD_WARS:
		return 0
	d["szjpyx"] = true
	var pid: int = rules._unit_pid(a)
	var eid: int = rules._unit_pid(d)
	var gain: int = int(EXPERIENCE_BY_TARGET[eid - 1]) if eid > 0 and eid <= EXPERIENCE_BY_TARGET.size() else 1
	if war_id > 2000:
		if event_ctx != null and ((rules.match_id(pid, 1, base) and rules.match_id(eid, 3, base) and int(event_ctx.things.get(145, {}).get("需内力", -1)) == 0) or (rules.match_id(pid, 9, base) and rules.match_id(eid, 5, base) and int(event_ctx.things.get(155, {}).get("需内力", -1)) == 0)):
			gain += 100
		if rules._pid_in_list(pid, [50, 556], base):
			gain = 0
	if gain <= 0:
		return 0
	var shared: bool = int(base.get("畅想", -1)) == 143 and rules._pid_in_list(pid, [143, 144, 145, 146, 147, 148], base)
	if event_ctx != null:
		event_ctx.add_person_attrib(pid, "实战", gain)
		for member in units:
			var member_id: int = rules._unit_pid(member)
			if member_id == pid or (shared and member_id in [0, 143, 144, 145, 146, 147, 148]):
				var raw: Dictionary = rules._raw_props(member)
				raw["实战"] = event_ctx.attrib(member_id if member_id != 143 or not shared else 0, "实战")
	else:
		for member in units:
			var member_id: int = rules._unit_pid(member)
			if member_id == pid or (shared and member_id in [0, 143, 144, 145, 146, 147, 148]):
				var raw: Dictionary = rules._raw_props(member)
				var cap: int = rules.get_attrib_max_limit(raw, "实战", member_id, 0, base)
				raw["实战"] = mini(cap, int(raw.get("实战", 0)) + gain)
	return gain

## 102279–102341：墨痕深印伤害及气攻共用倍率。
static func ink_multiplier(a: Dictionary, d: Dictionary, base: Dictionary, rules: GDScript) -> float:
	var source_ink := int(a.get("mhsy", 0))
	var target_ink := int(d.get("mhsy", 0))
	var rate := 1.0
	if source_ink > 0 and source_ink < 30 and rules.match_id(rules._unit_pid(d), 32, base):
		rate *= 1.07
	if target_ink >= 30 and rules.match_id(rules._unit_pid(a), 32, base):
		rate *= 1.0 + mini(5, int(target_ink / 30)) * 0.07
	return rate

## 102395–102425：化骨蚀髓/侵髓的攻守伤害及气攻倍率。
static func bone_multiplier(a: Dictionary, d: Dictionary) -> float:
	var rate := 1.0
	if int(a.get("hgss", 0)) > 0:
		rate *= 0.8
	if int(a.get("hgqs", 0)) > 0:
		rate *= 0.9
	if int(d.get("hgss", 0)) > 0:
		rate *= 1.2
	if int(d.get("hgqs", 0)) > 0:
		rate *= 1.1
	return rate

## 159596–159611、160164–160232、160283–160288、160596–160612、161877–161892。
static func extra_end_action(u: Dictionary, base: Dictionary, delta: Dictionary, events: Array, opts: Dictionary, rules: GDScript) -> void:
	var pid: int = rules._unit_pid(u)
	var extra_atb := 0
	# 160809–160814，每完成一次行动累积1层，原版上限999。
	if rules.match_id(pid, 64, base):
		rules.nil_add_set(u, "zbt", 1, 999)
	if rules.match_id(pid, 58, base) and 2 * int(u.get("hp", 0)) < int(u.get("max_hp", 0)):
		# 160628–160638，按血量翻倍换算为真实生命差值。
		var life_multiplier := maxi(1, int(u.get("hp_mult", rules._raw_props(u).get("血量翻倍", 1))))
		extra_atb += floori((float(u.get("max_hp", 0)) / 2.0 - float(u.get("hp", 0))) / float(life_multiplier))
	# 160290–160305。极北寒玉在队内且冰封严格超过50时回气，非队员不触发。
	if rules.match_id(pid, 607, base) and bool(u.get("is_party", false)) and int(u.get("ice_deg", 0)) > 50:
		extra_atb += 300
	if rules.match_id(pid, 123, base) or rules.match_id(pid, 140, base):
		extra_atb += 100
	if rules.match_id(pid, 132, base) and rules._unit_aux_id(u) == 230:
		extra_atb += 200
	if rules.match_id(pid, 100, base) and bool(u.get("is_party", false)) and int(base.get("邪线数量", 0)) > 0:
		if rules.passive_jlsd(u, 10, 70, base, int(opts.get("he_roll100", -1))):
			extra_atb += int(base.get("邪线数量", 0)) * 20
			events.append("云中一鹤")
	if u.has("tybt"):
		var digit := int(int(u.tybt) / 100) % 10
		if digit == 1:
			extra_atb += 250
			events.append("世情通达")
		elif digit == 2:
			extra_atb -= 100
			events.append("世情不通")
	if extra_atb != 0:
		u["atb"] = float(u.get("atb", 0.0)) + extra_atb
		delta["atb"] = int(delta.get("atb", 0)) + extra_atb
		events.append("集气%+d" % extra_atb)
	if rules.match_id(pid, 597, base):
		var old_hp := int(u.get("hp", 0))
		var max_hp := int(u.get("max_hp", old_hp))
		var gain := int(max_hp * 0.15 / maxi(1, int(u.get("hp_mult", 1))))
		u["hp"] = mini(max_hp, old_hp + gain)
		delta["hp"] = int(delta.get("hp", 0)) + int(u.hp) - old_hp
		events.append("寿比南山恢复生命")
	if rules.match_id(pid, 652, base):
		for member in opts.get("units", []):
			if member is Dictionary and bool(member.get("alive", false)) and int(member.get("hp", 0)) > 0 and _same_side(u, member) and not rules.match_id(rules._unit_pid(member), 652, base):
				rules.nil_add_set(member, "mggw", 1, 5)
		events.append("御驾亲征")

## 同方阵亡后的 HMPM/ZPWD（115236–115295，非退场复活）。
static func ally_death(dead: Dictionary, units: Array, base: Dictionary, rules: GDScript) -> Array:
	var changed: Array = []
	if dead.is_empty():
		return changed
	for member in units:
		if not member is Dictionary or member == dead or not bool(member.get("alive", false)) or not _same_side(dead, member):
			continue
		var pid: int = rules._unit_pid(member)
		if rules.match_id(pid, 51, base) and bool(dead.get("is_party", false)) and int(member.get("hmpm", 0)) not in [6, 7]:
			rules.nil_add_set(member, "hmpm", 1, 5)
			changed.append(member)
		if rules.match_id(pid, 52, base):
			member["hp"] = mini(int(member.get("max_hp", 0)), int(member.get("hp", 0)) + 200)
			rules.nil_add_set(member, "zpwd", 1, 10)
			if int(base.get("畅想", -1)) != 52 and int(rules._roll_n(member.get("defection_roll5_override"), 5)) == 2:
				member["team"] = "enemy" if member.get("team", "") == "ally" else "ally"
				member["zpwd_defected"] = true
			changed.append(member)
	return changed

## 99018–99032、103510–103551：原版每级独立截断伤害乘数。
static func group_hurt(a: Dictionary, d: Dictionary, hurt: float, base: Dictionary, rules: GDScript) -> float:
	var result := hurt
	var a_mg := int(a.get("mggw", 0))
	var d_mg := int(d.get("mggw", 0))
	if a_mg > 0:
		result = float(int(result * (1 + a_mg / 10.0)))
	if d_mg > 0:
		result = float(int(result * (1 - d_mg / 20.0)))
	# 99006–99016：周伯通已完成行动次数，每层攻击伤害+10%。
	if rules.match_id(rules._unit_pid(a), 64, base) and int(a.get("zbt", 0)) > 0:
		result = float(int(result * (1.0 + int(a.zbt) / 10.0)))
	if rules.match_id(rules._unit_pid(a), 51, base) and int(a.get("hmpm", 0)) > 0:
		result = float(int(result * (1 + 0.05 * int(a.hmpm))))
	if rules.match_id(rules._unit_pid(d), 51, base) and int(d.get("hmpm", 0)) > 0:
		result = float(int(result * (1 - 0.05 * int(d.hmpm))))
	if rules.match_id(rules._unit_pid(a), 52, base) and int(a.get("zpwd", 0)) > 0:
		result = float(int(result * (1 - 0.05 * int(a.zpwd))))
	if rules.match_id(rules._unit_pid(d), 52, base) and int(d.get("zpwd", 0)) > 0:
		result = float(int(result * (1 - 0.05 * int(d.zpwd))))
	return result

## 168579、168705：异动移动保留画地状态，普通移动清除。
static func reset_on_move(u: Dictionary, base: Dictionary, rules: GDScript) -> void:
	if rules.match_id(rules._unit_pid(u), 122, base) and not bool(u.get("flhs5", false)):
		u.erase("hdwl")

## 190510–190528：黑白无常同场且无阎王敌时，禁止所有原版被动回生。
static func revive_prohibited(units: Array, base: Dictionary, rules: GDScript, dssm: bool = false) -> bool:
	# 128299、128791、128804：悲天悯人/死门/51+ID90 置 WAR.DSSM，整场战斗禁复活。
	if dssm:
		return true
	# 原版 RogueID(nil, 20, 0)（190514）：不查队伍归属，但 BossRush!=0 时同样生效（53897-53900）。
	if (int(base.get("模式", 0)) >= 2 or int(base.get("BossRush", 0)) != 0) and 20 in base.get("Rogue效果", []):
		return true
	var black := false
	var white := false
	var doctor := false
	for member in units:
		if not member is Dictionary or not bool(member.get("alive", false)):
			continue
		var pid: int = rules._unit_pid(member)
		black = black or bool(rules.match_id(pid, 155, base))
		white = white or bool(rules.match_id(pid, 156, base))
		doctor = doctor or bool(rules.match_id(pid, 45, base))
	return black and white and not doctor

## 109145–109207：每场战斗仅一次阎王敌的同阵营回生，优先其他自身复活。
static func xue_revive(u: Dictionary, out: Dictionary, opts: Dictionary, rules: GDScript) -> Dictionary:
	var state: Dictionary = opts.get("revive_state", {})
	var base: Dictionary = opts.get("base", {})
	var units: Array = opts.get("units", [])
	if bool(state.get("xmh", false)):
		return out
	for member in units:
		if bool(member.get("xmh_used", false)):
			return out
	var doctor: Dictionary = {}
	for member in units:
		# 109177–109205。混战中只能救自己，撤栏后不再触发。
		var melee := int(opts.get("melee_mode", 0))
		if (melee == 1 and not is_same(u, member)) or melee > 1:
			continue
		if member is Dictionary and bool(member.get("alive", false)) and _same_side(u, member) and rules.match_id(rules._unit_pid(member), 45, base):
			doctor = member
			break
	if doctor.is_empty():
		return out
	state["xmh"] = true
	doctor["xmh_used"] = true
	u["hp"] = int(u.get("max_hp", 1))
	u["mp"] = int(u.get("mp_max", u.get("mp", 0)))
	u["stamina"] = 100
	for key in ["poison_deg", "hurt_deg", "seal_deg", "bleed_deg"]:
		u[key] = 0
	u["fhcg"] = 1
	out["revived"] = true
	out["hp"] = int(u.hp)
	out["reason"] = "xmh"
	out["events"] = ["阎王敌 重生"]
	return out

## 128299、128791–128804：击退前禁止本次攻击的复活判定。
static func attack_forbids_revive(a: Dictionary, skill_id: int, base: Dictionary, rules: GDScript) -> bool:
	if skill_id == 51 and rules.match_id(rules._unit_pid(a), 90, base):
		return true
	return skill_id == 57 and int(a.get("dbzt", 0)) > 0 and rules.match_id(rules._unit_pid(a), 579, base)

## 128806–128826、129556–129572、131664–131675、133259–133289。
static func defense_rest_attack(a: Dictionary, sid: int, skill: Dictionary, base: Dictionary, opts: Dictionary, events: Array, rules: GDScript) -> void:
	var pid: int = rules._unit_pid(a)
	if rules.match_id(pid, 5, base) and rules._roll10(opts.get("wanfa_roll10", -1)) < 6:
		a["zsf"] = 1
		events.append("万法自然")
	if rules.match_id(pid, 102, base) and int(a.get("rage", 0)) == 100 and not a.has("fjfk"):
		a["fjfk"] = 2
	if sid == 30:
		var five := bool(rules.wuyue_jf(a))
		# 133264–133288，五岳未中时，仪琳仍有一次独立判定。
		var roll := int(opts.get("zhaozhao_roll100", -1))
		var proc: bool = five and (rules.passive_jlsd(a, 10, 40, base, roll) or rules.match_id(pid, 21, base))
		if not proc and rules._pid_in_list(pid, [21,682], base):
			proc = rules.passive_jlsd(a, 10, 40, base, int(opts.get("zhaozhao_person_roll100", roll)))
		if proc:
			a["byjf"] = 1
			events.append("招招成圆，余意不尽")
	if rules.match_id(pid, 164, base) and int(rules.true_kf_kind(skill, sid, pid, base)) in [1, 2]:
		var szadd := clampi(int(int(rules._raw_props(a).get("实战", 0)) / 20.0), 0, 35)
		if rules.passive_jlsd(a, 0, 10 + szadd + int(base.get("天书数量", 0)), base, int(opts.get("bizhen_roll100", -1))):
			a["bzrt"] = 30
			events.append("碧针清掌")


## 159674–159725、159874–159909、159931–159942、160078–160083、160660–160666。
static func defense_rest_end(u: Dictionary, base: Dictionary, delta: Dictionary, events: Array, opts: Dictionary, rules: GDScript) -> void:
	var pid: int = rules._unit_pid(u)
	var extra := 0
	if rules.match_id(pid, 5, base) and u.erase("zsf"):
		extra += 200
		events.append("万法自然")
	if rules._pid_in_list(pid, [49, 152, 680], base) and u.erase("xzz"):
		extra += 300 if rules.match_id(pid, 49, base) and rules.match_zj(pid, base) and rules._unit_aux_id(u) == 200 else 200
		events.append("回气")
	if extra > 0:
		u["atb"] = float(u.get("atb", 0.0)) + extra
		delta["atb"] = int(delta.get("atb", 0)) + extra
	if int(u.get("fjfk", 0)) == 2:
		u["fjfk"] = 1
	elif int(u.get("fjfk", 0)) == 1:
		u.erase("fjfk")
		for key in ["hurt_deg", "poison_deg", "ice_deg", "burn_deg", "seal_deg", "bleed_deg"]:
			u[key] = 0
		events.append("一荣一枯·非假非空")
	if int(u.get("zzxx", 0)) > 0:
		rules.nil_add_set(u, "zzxx", -1, 2)
	if u.erase("byjf"):
		u["defending"] = true
		if rules.passive_curr_ng(u, 102, base) or (rules.passive_person_kf(u, 102) and int(opts.get("zhaozhao_charge_roll2", randi_range(1, 2))) == 1):
			u["actup"] = 2
		events.append("招招成圆，余意不尽")
