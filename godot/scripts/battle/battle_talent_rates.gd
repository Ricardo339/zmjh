## 原版人物暴击率、暴击伤害与出招共用暴击判定。
extends RefCounted

const BJ_SKILLS = [18, 22, 39, 40, 56, 65, 71, 78, 74, 61, 21, 114, 17]
const BS_SKILLS = [173, 14, 159, 117, 31, 41, 54, 156, 83, 84]
const FIST_SKILLS = [1, 6, 10, 15, 16, 23, 109, 165]
const SHAOLIN_SKILLS = [1, 20, 22, 24, 65, 82, 86, 92, 96, 106, 108, 115, 117, 118, 119, 122, 123, 125, 126, 127, 133, 155, 160]

static func _party(p: Dictionary) -> bool:
	return bool(p.get("is_party", String(p.get("team", "ally")) == "ally"))

static func _rogue(p: Dictionary, base: Dictionary, id: int) -> bool:
	return _party(p) and (int(base.get("模式", 0)) >= 2 or int(base.get("BossRush", 0)) != 0) and id in base.get("Rogue效果", [])

## Person_BJ（49125–49299）
static func person_bj(p: Dictionary, opts: Dictionary, rules: GDScript) -> int:
	var base: Dictionary = opts.get("base", {})
	var rp: Dictionary = rules._raw_props(p)
	var pid: int = int(p.get("person_id", rp.get("代号", rules._unit_pid(p))))
	var attack := int(p.get("攻击力", int(p.get("atk", rp.get("攻击力", 0))) + int(p.get("atk_jc", 0))))
	var mp := int(p.get("mp", rp.get("内力", 0)))
	var max_mp := int(p.get("mp_max", rp.get("内力最大值", 0)))
	var stamina := int(p.get("stamina", rp.get("体力", 100)))
	var training := int(rp.get("实战", 0))
	var rate := (int(attack / 18) + int(max_mp / 500.0 + mp / 1000.0) + int(stamina / 10)) * 0.5
	if not _party(p):
		rate += (100 - rate) * 0.3
	elif rules.match_id(pid, 49, base):
		rate += (100 - rate) * (0.15 if rules._unit_aux_id(p) == 200 else 0.1)
	if rules._pid_in_list(pid, [97, 50, 54, 184, 189, 598, 112], base):
		rate += (100 - rate) * 0.35
	if rules.match_id(pid, 567, base):
		rate += (100 - rate) * training / 1000.0
	if rules.match_id(pid, 99, base):
		rate += (100 - rate) * int(base.get("邪线数量", 0)) * 0.04
	if rules.match_id(pid, 130, base):
		rate += (100 - rate) * int(base.get("正线数量", 0)) * 0.05
	var fists := 0
	var shaolin := 0
	for slot in range(1, 13):
		var sid := int(rp.get("武功%d" % slot, 0))
		if sid in FIST_SKILLS and int(rp.get("武功等级%d" % slot, 0)) >= 990:
			fists += 1
		if sid in SHAOLIN_SKILLS:
			shaolin += 1
	if rules.match_id(pid, 186, base):
		rate += (100 - rate) * fists * 0.05
	if rules.match_id(pid, 673, base) and (shaolin >= 11 or (shaolin >= 10 and int(rp.get("个人觉醒", 0)) == 1)):
		rate += (100 - rate) * 0.44
	if rules.match_id(pid, 55, base):
		rate += (100 - rate) * int(p.get("yyhq", 1)) * 0.05
	if rules.match_id(pid, 679, base):
		rate += (100 - rate) * int(p.get("lxjq", 1)) * 0.05
	if rules.match_id(pid, 26, base):
		if int(p.get("bd_rwx", 0)) == 2:
			rate += (100 - rate) * 0.5
		elif int(p.get("bd_rwx", 0)) == 0 and rules.unit_neili_nature(p) == 1:
			rate += (100 - rate) * 0.3
	var has_partner := false
	if rules.match_id(pid, 48, base):
		for other in opts.get("rate_units", []):
			if other is Dictionary and int(other.get("hp", 0)) > 0 and other.get("team", "ally") == p.get("team", "ally") and rules.match_id(rules._unit_pid(other), 47, base):
				has_partner = true
				break
	if has_partner or int(p.get("gmys", 0)) == 20:
		rate += (100 - rate) * 0.5
	if rules.match_id(pid, 669, base):
		rate += (100 - rate) * int(p.get("killadd_js", 0)) * 0.03
	if rules.match_id(pid, 556, base) and int(rp.get("参悟9", 0)) > 0 and int(p.get("ryzs", 0)) == 5:
		rate += (100 - rate) * 0.0025 * int(rp.get("专用2", 0))
	if rules.match_id(pid, 58, base):
		var hp := int(p.get("hp", rp.get("生命", 100)))
		var max_hp := int(p.get("max_hp", rp.get("生命最大值", hp)))
		if hp < max_hp / 4.0:
			rate *= 3
		elif hp < max_hp / 2.0:
			rate *= 2
	for slot in range(1, 13):
		var sid := int(rp.get("武功%d" % slot, 0))
		if sid <= 0:
			break
		if sid in BJ_SKILLS:
			rate += (100 - rate) * 0.04
	rate += (100 - rate) * training / 3000.0
	if rules.passive_curr_ng(p, 104, base):
		rate += (100 - rate) * 0.3
	if _rogue(p, base, 14):
		rate += (100 - rate) * 0.4
	if rules._unit_aux_id(p) == 322:
		rate += (100 - rate) * 0.1
	if rules.match_id(pid, 6, base):
		rate = 100
	if int(p.get("talent", rp.get("资质", 50))) == 1:
		rate += 10
	if rules.match_id(pid, 60, base) and int(p.get("tmp1000", 0)) == 1:
		rate = 100
	rate += (100 - rate) * int(p.get("hdwl", 0)) * 0.05
	if rules.match_id(pid, 163, base):
		rate += (100 - rate) * int(p.get("db3", 0)) * 0.1
	if int(p.get("focus", 0)) > 0:
		rate += (100 - rate) * 0.15
	var raging := int(p.get("rage", 0)) == 100
	if raging and not bool(opts.get("dzxy", false)):
		rate *= 2
	if int(p.get("dqhs", 0)) == 3:
		rate -= 20
	if rules.match_id(pid, 579, base) and int(p.get("dbzt", 0)) > 0 and raging:
		rate = 100
	var result := clampi(int(rate), 1, 100)
	if int(base.get("畅想", -1)) == 684:
		const FY := preload("res://scripts/data/fangyuan_system.gd")
		result += FY.crit_rate_delta(p, base)
	return clampi(result + int(opts.get("gf_crit_add", 0)), 1, 100)

## Person_BS（49301–49436）；结果为暴击增伤百分点。
static func critical_bonus(p: Dictionary, defender: Dictionary, opts: Dictionary, rules: GDScript) -> int:
	var base: Dictionary = opts.get("base", {})
	var rp: Dictionary = rules._raw_props(p)
	var pid := int(p.get("person_id", rp.get("代号", rules._unit_pid(p))))
	var iq := int(p.get("talent", rp.get("资质", 50)))
	var stamina := int(p.get("stamina", rp.get("体力", 100)))
	var max_skill := maxi(rules.true_qz(p, base), maxi(rules.true_zf(p, base), maxi(rules.true_yj(p, base), maxi(rules.true_sd(p, base), rules._ws_true_ts(p, base)))))
	var bs3 := int(stamina / 20)
	if not _party(p):
		bs3 += int(int(p.get("mp_max", rp.get("内力最大值", 0))) / 1000.0 + int(p.get("mp", rp.get("内力", 0))) / 400.0)
	var result := (int(iq / 10) + int(max_skill / 16) + bs3) * 0.5
	for slot in range(1, 13):
		var sid := int(rp.get("武功%d" % slot, 0))
		if sid <= 0:
			break
		if int(rp.get("武功等级%d" % slot, 0)) >= 900:
			result += 1
		if sid in BS_SKILLS:
			result += 3
	if rules.match_id(pid, 556, base):
		result += 6 * maxi(0, int(rp.get("参悟19", 0)))
	if _rogue(p, base, 14):
		result += 15
	if rules._pid_in_list(pid, [44, 98, 99, 100], base):
		result += 10
	if int(opts.get("weather", base.get("天气", -1))) == 5:
		result += 5
	if int(p.get("actup", 0)) == 2:
		result += 15 if rules.passive_curr_ng(p, 103, base) or rules.passive_curr_ng(p, 95, base) else 10
	if rules.drug_has(p, "WC"):
		result += 15
	if bool(opts.get("defender_pqzt", false)) or int(defender.get("pqzt", 0)) > 0:
		result += 20
	result += int(p.get("bsnum", 0))
	var charge := int(p.get("tmp200", p.get("hmg_charge", 0)))
	if charge >= 100:
		result += mini(1000, int(p.get("hmbs", charge - (100 + int((charge - 100) / 5))))) / 100.0
	var skill: Dictionary = opts.get("skill_dict", opts.get("skill", p.get("skill_dict", {})))
	var sid := int(skill.get("id", p.get("skill_id", 0)))
	var kind: int = rules.skill_jy_int(skill, "武功类型")
	var weapon := int(p.get("weapon", rp.get("武器", -1)))
	if weapon == 36:
		result += 15 if sid == 45 else (5 if kind == 3 else 0)
	if weapon == 50 and sid == 86:
		result += 10
	if weapon == 43 and (kind == 4 or (sid == 179 and int(p.get("tjzs", 0)) == 3)):
		result += 10
	if int(defender.get("defup", 0)) == 1:
		var strong := bool(rules.passive_curr_ng(defender, 101, base)) or (bool(rules.passive_curr_ng(defender, 98, base)) and bool(rules._unit_knows_skill(defender, 101)))
		result -= 15 if strong else 10
	var drp: Dictionary = rules._raw_props(defender)
	if int(defender.get("armor", drp.get("防具", -1))) == 60:
		result -= 10
	if rules.passive_curr_ng(p, 104, base):
		result += 30
	if int(p.get("rage", 0)) == 100 and not bool(opts.get("dzxy", false)):
		result += 10
	if int(opts.get("slwx", 0)) == 2:
		result *= 0.5
	if rules.match_id(rules._unit_pid(defender), 49, base):
		result *= 0.5
	return maxi(1, int(result))

## 一次攻击段所有目标共享 WAR.BJ；下一段另行判定。
static func critical_hit(p: Dictionary, opts: Dictionary, rules: GDScript) -> bool:
	var segment: Dictionary = opts.get("rate_segment", {})
	if segment.has("person_bj_hit"):
		return bool(segment.person_bj_hit)
	var roll := int(opts.get("crit_roll100", -1))
	if roll < 0:
		roll = randi_range(1, 100)
	var hit := roll <= person_bj(p, opts, rules) or int(p.get("bj", 0)) == 1 \
		or bool(p.get("dzmd", false)) or int(p.get("wldz", 0)) > 1
	if not hit:
		hit = _special_critical(p, opts, rules)
	if not hit and int(p.get("djwz", 0)) == 7:
		var death_roll := int(opts["dunjia_death_roll10"]) if opts.has("dunjia_death_roll10") else randi_range(1, 10)
		hit = death_roll < 4
	segment["person_bj_hit"] = hit
	return hit

## War_Fight_Sub 125574–125998：技能、门派和兵器的独立暴击机会。
static func _special_critical(p: Dictionary, opts: Dictionary, rules: GDScript) -> bool:
	var base: Dictionary = opts.get("base", {})
	var rp: Dictionary = rules._raw_props(p)
	var pid: int = rules._unit_pid(p)
	var skill: Dictionary = opts.get("skill_dict", opts.get("skill", p.get("skill_dict", {})))
	var sid := int(skill.get("id", p.get("skill_id", 0)))
	var weapon := int(p.get("weapon", rp.get("武器", -1)))
	var roll := int(opts.get("special_crit_roll100", -1))
	var check := func(lo: int, hi: int) -> bool:
		return bool(rules.passive_jlsd(p, lo, hi, base, roll))
	if sid in [11, 13, 28, 33, 58, 59, 72, 75, 121, 123, 129, 158, 169] and check.call(20, 70):
		return true
	if sid == 17:
		for pair in [[98,30],[102,20],[65,10]]:
			if rules.match_id(pid, int(pair[0]), base) and check.call(int(pair[1]), 60):
				return true
	if sid == 46 and rules.match_id(pid, 675, base) and check.call(30, 50):
		return true
	if sid == 72 and int(p.get("atk", rp.get("攻击力", 0))) - 200 > int(rules._roll_n(opts.get("crit_attack_roll500"), 500)):
		return true
	if rules.match_id(pid, 129, base) and sid in [39, 17, 158] and int(p.get("bdqx", 0)) in [7, 8]:
		return true
	if sid == 39 and rules.match_id(pid, 128, base) and check.call(10, 30):
		return true
	for pair in [[180,330,10,40],[45,36,30,50],[86,50,30,50],[77,278,50,80],[44,39,50,80],[39,279,30,80],[75,52,30,80]]:
		if sid == int(pair[0]) and weapon == int(pair[1]) and check.call(int(pair[2]), int(pair[3])):
			return true
	if sid == 130 and (weapon == 279 or int(rp.get("副手", -1)) == 279) and check.call(50, 80):
		return true
	if weapon == 236 and (sid == 46 or (sid == 179 and int(p.get("tjzs", 0)) in [2, 3])) and check.call(30, 80):
		return true
	return weapon == 47 and sid == 59

## War_Fight 专属二连/三连（123146–124544），独立概率保持原版百分位。
static func special_combo_hits(a: Dictionary, hits: int, base: Dictionary, opts: Dictionary, rules: GDScript) -> int:
	var rp: Dictionary = rules._raw_props(a)
	var pid: int = rules._unit_pid(a)
	var sid := int(a.get("skill_id", 0))
	var skill: Dictionary = a.get("skill_dict", {})
	var kind: int = rules.skill_jy_int(skill, "武功类型")
	var weapon := int(a.get("weapon", rp.get("武器", -1)))
	var awake := int(rp.get("个人觉醒", 0))
	var raging := int(a.get("rage", 0)) == 100
	var r := int(a.get("combo_bonus_roll100_override", -1))
	var ten := int(a.get("combo_special_roll10_override", -1))
	var sz := clampi(int(int(rp.get("实战", 0)) / 20.0), 0, 35)
	var book := int(base.get("天书数量", 0))
	var check := func(lo: int, hi: int) -> bool:
		return bool(rules.passive_jlsd(a, lo, hi, base, r))
	var is_id := func(id: int) -> bool:
		return bool(rules.match_id(pid, id, base))
	if is_id.call(50) and sid == 26 and (check.call(0, 20 + (3 * book if rules.match_zj(pid, base) else 0)) or raging):
		hits = 3
	if is_id.call(59) and sid == 130 and int(rules._roll_n(ten, 10)) <= 6:
		hits = 2
	if sid in [16, 46, 37, 60, 56, 170, 174, 179] or (sid == 181 and is_id.call(625)):
		if int(rules._roll_n(a.get("combo_wxbg_roll25_override"), 25)) <= int(rules.wxbg_count(a, base)):
			hits = 2
	if sid == 55 and rules.match_id_awakened(pid, 29, 1, base, awake) and int(a.get("kfrf", 0)) == 0 and check.call(0, sz + book):
		a["kfrf"] = 1
		hits = 2
	if is_id.call(629) and ((sid == 11 and awake == 1) or (sid in [170, 41] and awake == 2)) and check.call(30, 60):
		hits = 2
	if is_id.call(60) and int(a.get("tmp1000", 0)) == 1 and int(opts.get("warid", 0)) in [176, 133]:
		hits = 2
	if int(opts.get("warid", 0)) == 237 and is_id.call(18) and check.call(30, 80):
		hits = 1
	if sid == 28 and rules._pid_in_list(pid, [37, 589], base) and check.call(10, 20):
		hits = 2
	if sid == 176 and _knows(a, 40, rules) and check.call(10, 60):
		hits = 2
	if sid == 174 and int(a.get("djwz", 0)) > 0 and check.call(10, 60):
		hits = 2
	if sid == 144 and int(a.get("skill_raw_level", 0)) >= 990 and raging and int(rules._roll_n(r, 100)) < int(a.get("lsxj", 0)) * 0.06:
		hits = 2
	if is_id.call(93) and ((sid == 35 and _knows(a, 61, rules)) or (sid == 61 and _knows(a, 35, rules))) and check.call(40, 70):
		hits = 2
	if sid == 128 and is_id.call(51) and int(a.get("hmpm", 0)) == 7 and check.call(10, 60):
		hits = 2
	if sid == 49 and is_id.call(53) and _knows(a, 17, rules) and check.call(30, 60):
		hits = 2
	if weapon == 47 and kind == 4 and int(a.get("jdwd", 0)) == 1 and check.call(30, 60):
		hits = 2
	if sid == 17 and ((is_id.call(98) and check.call(30, 60)) or (is_id.call(102) and check.call(20, 60)) or (is_id.call(65) and check.call(10, 60))):
		hits = 2
	if sid == 46 and is_id.call(675) and check.call(30, 50):
		hits = 2
	if sid == 7 and is_id.call(171):
		hits = 2
	if int(a.get("tmp3000", a.get("tj_charge", 0))) > 300:
		if (is_id.call(5) and sid in [16, 46, 179]) or (is_id.call(575) and sid == 46) or (is_id.call(678) and sid == 16):
			hits = 2
	if weapon == 37 and kind == 3 and rules._pid_in_list(pid, [629, 6, 646, 625], base) and check.call(30, 60):
		hits = 2
	if weapon == 43 and kind == 4 and rules._pid_in_list(pid, [13, 562, 677], base) and check.call(30, 60):
		hits = 2
	if weapon == 43 and sid == 84 and is_id.call(562):
		hits = 2
	if sid == 39 and is_id.call(127) and check.call(20, 60):
		hits = 2
	if sid == 56 and is_id.call(572) and int(base.get("邪线数量", 0)) > 6:
		hits = 2
	if sid == 24 and is_id.call(149) and int(a.get("qsrl", 0)) > 3 and check.call(20, 50):
		hits = 2
	if is_id.call(679) and int(a.get("lxjq", 1)) > 6:
		hits = 2
	if sid == 62 and is_id.call(77) and int(rules._roll_n(ten, 10)) <= 7:
		hits = 2
	if sid == 67 and is_id.call(568) and weapon == 202 and check.call(30, 60):
		hits = 2
	# 通用装备专属连击。
	for pair in [[62,217,30,80],[62,218,30,80],[44,39,40,60],[40,40,20,60],[51,48,20,60],[36,41,20,60],[80,49,30,50],[69,51,30,60],[78,51,30,60],[164,51,30,60],[71,53,20,70],[42,280,50,80]]:
		if sid == int(pair[0]) and weapon == int(pair[1]) and check.call(int(pair[2]), int(pair[3])):
			hits = 2
	if sid == 120 and weapon == 53:
		hits = 2
	if sid == 130 and (weapon == 280 or int(rp.get("副手", -1)) == 280) and check.call(50, 80):
		hits = 2
	if int(a.get("djwz", 0)) == 7 and int(rules._roll_n(ten, 10)) < 4:
		hits = 2
	if is_id.call(129) and sid in [39, 17, 158]:
		var choices: Array = a.get("sxzsz", [])
		var pos := int(a.get("qxjh", 0))
		if pos == 7 or int(a.get("xtls", 0)) == 5 or (pos >= 0 and pos < choices.size() and int(choices[pos]) == 6):
			hits = 2
	if rules.match_bz(pid, 4, base) and _knows(a, 64, rules):
		if (sid == 64 and int(rules._roll_n(a.get("combo_awakening_roll_override"), 4000)) < awake) or (kind == 4 and sid != 64 and int(rules._roll_n(a.get("combo_awakening_roll_override"), 8000)) < awake):
			hits = 2
	return hits

static func _knows(a: Dictionary, sid: int, rules: GDScript) -> bool:
	var rp: Dictionary = rules._raw_props(a)
	for slot in range(1, 13):
		if int(rp.get("武功%d" % slot, 0)) == sid:
			return true
	return bool(rules._unit_knows_skill(a, sid))

## 124471–124492 连击附加段数，在斗转限制之前判定。
static func late_combo_hits(a: Dictionary, hits: int, base: Dictionary, opts: Dictionary, rules: GDScript) -> int:
	var pid: int = rules._unit_pid(a)
	var rp: Dictionary = rules._raw_props(a)
	var roll := int(a.get("combo_bonus_roll100_override", -1))
	var sid := int(a.get("skill_id", 0))
	var pz := int(int(rp.get("资质", a.get("qualification", a.get("talent", 60)))) / 4.0)
	if sid == 26 and rules.match_bz(pid, 1, base) and int(a.get("rage", 0)) == 100:
		if rules.passive_jlsd(a, 0, 50 + pz, base, roll):
			hits = 3 if rules.passive_jlsd(a, 0, 30 + pz, base, int(opts.get("dragon_combo_roll2", roll))) else 2
	if int(opts.get("warid", 0)) == 239:
		hits = 3
	if rules.match_id(pid, 596, base) and not bool(opts.get("dzxy", false)) and not bool(opts.get("ldjx", a.get("ldjx", false))):
		var chance := 20 + clampi(int(int(rp.get("实战", 0)) / 20.0), 0, 35) + int(base.get("天书数量", 0))
		if rules.passive_jlsd(a, 20, chance, base, roll):
			hits = 3
	return hits

## 124547–124569：叠劲层数独立判定额外一段，并在折叠前消耗。
static func fold_combo_hits(a: Dictionary, hits: int, rules: GDScript) -> int:
	var stacks := int(a.get("hddj", 0))
	if stacks > 0 and int(rules._roll_n(a.get("fold_roll5_override"), 5)) <= stacks:
		a.erase("hddj")
		a["hddjg"] = 1
		return hits + 1
	return hits

## 126455–126786 / 138868–138966：六如攻击端（每实际段一次，雷最多三次）。
static func six_attack(a: Dictionary, skill_id: int, base: Dictionary, units: Array, opts: Dictionary, rules: GDScript, folding: bool = false) -> Dictionary:
	var out := {"ang":0,"extra":0,"events":[]}
	var pid: int = rules._unit_pid(a)
	var rp: Dictionary = rules._raw_props(a)
	var awake := int(rp.get("六如觉醒", 0))
	var standard := bool(rules.match_bz(pid, -1, base))
	var std7 := bool(rules.match_bz(pid, 7, base))
	if awake <= 0 or not _knows(a, 91, rules) or (not std7 and not rules.match_zj(pid, base)):
		return out
	var fold_skill := bool(rules.match_id(pid, 566, base)) and skill_id == 67
	if fold_skill != folding:
		return out
	var chance := 45 if std7 else (30 if folding else 20)
	chance += int(base.get("天书数量", 0)) * 3
	if rules.passive_curr_ng(a, 107, base) and (rules.passive_true_nl(a, 0, base) or rules.match_id(pid, 679, base)):
		chance += 10
	if _rogue(a, base, 15):
		chance += 10
	var roll := int(opts.get("six_roll100", a.get("six_roll100_override", -1)))
	if not rules.passive_jlsd(a, 0, chance, base, roll):
		return out
	var choice: int = rules._roll_n(opts.get("six_choice", a.get("six_choice_override")), 2 if std7 else 4)
	var extra_used := int(a.get("six_count", 0))
	if std7:
		choice += 1
		if int(rules._roll_n(opts.get("six_wind_roll10", a.get("six_wind_roll10_override")), 10)) < 6:
			choice = 3
	elif rules.match_bz(pid, 9, base) and (awake == 1 or (awake == 2 and int(rules._roll_n(opts.get("six_poison_roll10"), 10)) < 5)):
		choice = int(rules._roll_n(opts.get("six_redirect_roll2"), 2)) + 1
	if not std7 and standard and awake == 2 and extra_used >= 3 and choice in [1,4]:
		choice = int(rules._roll_n(opts.get("six_redirect_roll2"), 2)) + 1
	if choice == 3:
		if standard and bool(a.get("flhs1", false)):
			choice = 2 if extra_used >= 3 else int(rules._roll_n(opts.get("six_redirect_roll2"), 2))
		elif int(base.get("天书数量", 0)) >= 9:
			a["flhs1"] = 1
			out.events.append("其疾如风")
			for member in units:
				if bool(member.get("alive", false)) and member.get("team", "") == a.get("team", ""):
					member["atb"] = minf(980.0, float(member.get("atb", 0.0)) + 100.0)
	if std7:
		if int(rules._roll_n(opts.get("six_fire_roll10", a.get("six_fire_roll10_override")), 10)) < 6:
			choice = 2
		if choice == 2:
			out.ang = 3000
			out.events.append("侵略如火")
		if awake == 2 and extra_used < 3 and int(rules._roll_n(opts.get("six_thunder_roll10", a.get("six_thunder_roll10_override")), 10)) < 4:
			out.extra = 1
	elif choice == 2:
		out.ang = 3000
		out.events.append("侵略如火")
	elif choice != 3 and awake == 2 and extra_used < 3:
		var iq := int(a.get("talent", rp.get("资质", 50)))
		var threshold := 6 if iq <= 31 else (7 if iq <= 49 else 5)
		if int(rules._roll_n(opts.get("six_thunder_roll10", a.get("six_thunder_roll10_override")), 10)) < threshold:
			out.extra = 1
	if int(out.extra) > 0:
		a["six_count"] = extra_used + 1
		out.events.append("动如雷震")
	return out

## 566 的每个待折叠段先掷六如，新增段仍参与，最终只执行一击。
static func six_fold(a: Dictionary, hits: int, base: Dictionary, units: Array, rules: GDScript) -> Dictionary:
	var planned := hits
	var result := {"hits":hits,"ang":0,"events":[]}
	var index := 0
	while index < planned:
		var roll := six_attack(a, 67, base, units, {}, rules, true)
		planned += int(roll.extra)
		result.ang += int(roll.ang)
		result.events.append_array(roll.events)
		index += 1
	result.hits = planned
	return result

## 126303–126392：郭靖的偶数段有余不尽，真实道数取队内天书/NPC指定战斗。
static func guojing_force(a: Dictionary, sid: int, base: Dictionary, opts: Dictionary, rules: GDScript) -> int:
	if sid != 26 or not rules.match_id(rules._unit_pid(a), 55, base):
		return 0
	var act := int(opts.get("actz", 1))
	if act not in [2, 4, 6]:
		return 0
	var maximum := mini(13, int(base.get("天书数量", 0))) if _party(a) else (13 if int(opts.get("zddh", -1)) in [185,302] else 10)
	if maximum <= 0:
		return 0
	if maximum > 11 and int(a.get("yyhq", 1)) == 7:
		return maximum
	var minimum := maxi(1, maximum - 7)
	if int(a.get("rage", 0)) == 100 and maximum > 4:
		minimum = maximum - 4
	var roll := int(opts.get("yybj_roll_override", a.get("yybj_roll_override", -1)))
	return clampi(roll, minimum, maximum) if roll >= 0 else randi_range(minimum, maximum)

## 129901–130006：降龙极意与普通降龙招式互斥；郭靖后劲必须先生成。
static func dragon_strike(a: Dictionary, base: Dictionary, opts: Dictionary, rules: GDScript) -> Dictionary:
	var pid: int = rules._unit_pid(a)
	var level := int(opts.get("skill_level", a.get("skill_level", 1)))
	var force := guojing_force(a, 26, base, opts, rules)
	var kind := 0
	var strong_roll := int(opts.get("dragon_roll10", opts.get("ws_roll10", a.get("dragon_roll10_override", -1))))
	if not rules.match_id(pid, 69, base):
		if rules.match_id(pid, 50, base):
			var qualification := int(rules._raw_props(a).get("资质", a.get("qualification", a.get("talent", 60))))
			if rules.passive_jlsd(a, 0, 65 + int(qualification / 4.0), base, int(opts.get("dragon_roll100", -1))) or not _party(a):
				kind = 1
		elif rules.match_id(pid, 55, base) and (strong_roll if strong_roll > 0 else randi_range(1, 10)) < 5:
			kind = 1
		if force > 10:
			kind = 1
		if kind == 0 and rules.match_bz(pid, 1, base) and level >= 11:
			if (strong_roll if strong_roll > 0 else randi_range(1, 10)) < 5:
				kind = 1
	if kind == 0:
		# myrandom(20+level,id,1)：队内按实战抽二次机会，NPC三次机会。
		var exp_roll := int(opts.get("dragon_exp_roll1000", randi_range(1, 1000)))
		var exp := int(rules._raw_props(a).get("实战", a.get("war_exp", 0)))
		var times := (2 if exp_roll < exp else 1) if _party(a) else 3
		var probability_opts := opts.duplicate()
		probability_opts["base"] = base
		var threshold: int = rules.passive_proaddition(a, 20 + level, probability_opts)
		var weak_roll := int(opts.get("dragon_roll120", a.get("dragon_roll120_override", -1)))
		var ordinary: bool = rules.match_id(pid, 69, base)
		for i in range(times):
			if ordinary: break
			ordinary = (weak_roll if weak_roll > 0 else randi_range(1, 120)) + 10 <= threshold
		if ordinary or (int(a.get("rage", 0)) >= 100 and rules.true_qz(a, base) >= 250):
			kind = 2
	return {"kind":kind, "force":force, "level":level}

## 124496–124506：慕容博的斗转不压制普通连击。
static func counter_attack_hits(u: Dictionary, skill: Dictionary, units: Array, base: Dictionary, rules: GDScript) -> int:
	# 124491–124545。慕容博保留自然连击；主角在斗转压到一段后还有内外联动和至尊判定。
	var pid := int(rules._unit_pid(u))
	if not rules.match_id(pid, 113, base) and not rules.match_zj(pid, base):
		return 1
	var view := u.duplicate()
	view["skill_id"] = int(skill.get("id", 0))
	view["skill_dict"] = skill
	view["skill_level"] = 11
	view["skill_raw_level"] = 990
	return int(rules.ordinary_combo_hits(view, units, base, {"dzxy":1}))
