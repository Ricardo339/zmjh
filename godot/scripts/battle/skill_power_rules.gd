extends RefCounted
## 原版 get_skill_power（46141–47389）。保持倍率、天赋外功和后置加成的结算顺序。
## 传入 BattleRules 作为现有武学、人物身份、化境等查询接口，避免循环加载。

const ALWAYS_MULTIPLIERS := [
	[7, [171], 2.0], [59, [598], 2.0], [69, [599], 2.0], [69, [650], 3.0],
	[74, [651], 2.0], [171, [55], 1.5], [134, [604], 2.5],
]
const ALWAYS_ADDITIONS := [
	[4, [647], 200], [19, [18], 200], [13, [67], 200], [20, [170], 100],
	[20, [672], 200], [22, [169], 200], [30, [21], 300], [32, [20], 300],
	[84, [562], 200], [125, [672], 200], [157, [563], 200], [167, [46], 300],
	[131, [71], 100],
]
const AWAKENED_MULTIPLIERS := [
	[1, [134], 2.0], [4, [12], 2.0], [5, [14], 2.0], [5, [162], 1.5],
	[10, [75], 2.0], [8, [115,116], 1.5], [11, [78], 1.5],
	[35, [96], 1.5], [35, [43], 2.0], [36, [95,172], 2.0],
	[39, [123,124,125,126,127,128,129,68], 2.0], [42, [607], 1.5],
	[53, [133], 3.0], [56, [572], 2.0], [57, [579], 2.0], [52, [94], 2.0],
	[61, [38], 1.5], [69, [163], 3.0], [74, [157], 2.0],
	[76, [135], 2.0], [137, [131], 2.0], [158, [129], 2.0], [176, [87], 1.5],
]
const AWAKENED_ADDITIONS := [
	[30, [682], 300], [35, [93], 200], [5, [578], 200], [51, [90], 200], [121, [33], 300],
]
const LATE_ADDITIONS := [
	[17, [102], 100], [17, [65], 150], [37, [7,166], 200], [60, [107,108], 200],
	[83, [160], 200], [119, [138], 200], [173, [561], 100], [173, [26], 200],
	[170, [646], 200],
]
const EXTRA_OFFENSE := [
	[52,75,100], [45,67,100], [48,51,100], [202,67,100], [37,41,100],
	[49,80,200], [44,63,200], [40,40,200], [36,45,100], [51,78,200],
	[50,86,100], [279,39,100], [280,42,100], [276,144,200], [276,4,100],
	[320,110,100], [55,111,100], [56,112,100], [57,113,100], [278,77,200],
	[39,44,100], [236,46,100], [236,179,100], [47,61,200], [47,59,100],
	[38,35,100], [41,36,200], [224,73,200], [225,73,200], [226,73,300],
	[95,93,200], [53,120,100], [53,71,100], [324,47,100], [330,180,200],
]
const SPECIAL_POWER := {24: 850, 151: 900, 625: 1150, 676: 900}
const SPECIAL_NG := {24: 107, 151: 177, 625: 161, 676: 161}
const WXBG := [16,46,37,60,56,170,174,179]
const THLY := [12,38,150]
const FISTS := [1,6,10,15,16,23,109,165]
const SHAOLIN := [1,20,22,24,65,82,86,92,96,106,108,115,117,118,119,122,123,125,126,127,133,155,160]
const ARTS := [73,72,84,81]


static func _matches(ids: Array, pid: int, base: Dictionary, rules: Script) -> bool:
	for id: int in ids:
		if rules.match_id(pid, id, base):
			return true
	return false


static func _table_modifier(power: float, sid: int, pid: int, base: Dictionary, rules: Script,
		table: Array, multiply: bool) -> float:
	for row: Array in table:
		if sid == int(row[0]) and _matches(row[1], pid, base, rules):
			power = float(int(power * float(row[2]))) if multiply else power + float(row[2])
	return power


static func _person_key(pid: int, base: Dictionary) -> int:
	if pid == 0:
		var standard := int(base.get("标准", 0))
		return 280 + standard if standard > 0 else int(base.get("畅想", -1))
	return pid


static func _count_skills(rp: Dictionary, ids: Array, extreme: bool = false, exclude: int = 0) -> int:
	var count := 0
	for slot in range(1, 13):
		var learned := int(rp.get("武功%d" % slot, 0))
		if learned <= 0 or learned == exclude:
			continue
		if not ids.is_empty() and learned not in ids:
			continue
		if extreme and int(rp.get("武功等级%d" % slot, 0)) < 990:
			continue
		count += 1
	return count


static func _random_percent(maximum: int, opts: Dictionary) -> int:
	# 同一段的实战随机威力由调用方生成/保存；预览用中位值而不消耗 RNG。
	var forced := int(opts.get("random_roll", -1))
	if forced >= 1:
		return clampi(forced, 1, maximum)
	if bool(opts.get("preview", false)):
		return int(maximum / 2)
	return randi_range(1, maximum)


static func _paired_power(power: float) -> float:
	if power < 601:
		return 800.0
	if power < 1001:
		return power + 199.0
	if power < 1200:
		return 1199.0
	return power


static func _paired(u: Dictionary, rp: Dictionary, sid: int, pid: int, base: Dictionary,
		opts: Dictionary, rules: Script) -> bool:
	if opts.has("paired_override"):
		return bool(opts.paired_override)
	# NWZHWG(flag=1)（47401–47744）使用确定性化境查询，不应消耗段数或预览随机数。
	var counter := int(opts.get("dzxy", 0)) == 1
	var effective_sid := 43 if counter else sid
	var variant := int(rp.get("九阳", 0))
	var main := int(rp.get("主运内功", u.get("curr_ng", 0)))
	if main > 0:
		if rules.match_id(pid, 118, base) and sid == int(rp.get("武功3", 0)):
			effective_sid = 43
		var special_ng := int(SPECIAL_NG.get(_person_key(pid, base), -1))
		if sid == 181 and special_ng < 0:
			return false
		if main == 106 and variant in [1,2,3] and not rules.match_id(pid, 9, base):
			main = 159 + variant
		if main == 105 and (not bool(u.get("is_party", rules.is_in_team(pid, base))) or int(rp.get("葵花", 0)) != 1):
			main = 0
		var skills: Array = rules.NWZH_TABLE.get(main, [])
		if effective_sid in skills:
			return true
		if main == 107 and rules.match_id(pid, 55, base) and effective_sid == 26:
			return true
		if sid == 181 and effective_sid == 181 and main == special_ng:
			return true
	if rules.match_bz(pid, 6, base):
		var talent := int(rp.get("天赋内功", u.get("tf_ng", 0)))
		if talent > 0 and rules.passive_person_kf(u, talent):
			if talent == 106 and variant in [1,2,3]:
				talent = 159 + variant
			return (43 if counter else sid) in rules.NWZH_TABLE.get(talent, [])
	return false


static func resolve(rules: Script, u: Dictionary, skill: Dictionary, level: int,
		base: Dictionary = {}, opts: Dictionary = {}) -> int:
	if skill.is_empty():
		return 0
	var sid := int(skill.get("id", 0))
	var pid: int = rules._unit_pid(u)
	var rp: Dictionary = rules._raw_props(u)
	var liuru := int(rp.get("六如觉醒", u.get("liuru_awaken", 0)))
	var awakening: int = rules._personal_awakening(u)
	var party := bool(u.get("is_party", rules.is_in_team(pid, base)))
	var battle := bool(opts.get("battle", true))
	var weapon := int(rp.get("武器", u.get("weapon", -1)))
	var offhand := int(rp.get("副手", -1))
	var aux := int(rp.get("辅助装备", -1))
	var kind: int = rules.true_kf_kind(skill, sid, pid, base)
	var raw_level := int(opts.get("raw_kungfulv", u.get("skill_raw_level", 990 if level >= 11 else (level - 1) * 100)))
	# 原版10级以上读取攻击力10；降级后不能保留极境强化。
	if level < 11:
		raw_level = mini(raw_level, level * 100 - 1)
	var power := float(rules.skill_power_of(skill, level))
	if sid == 181:
		power = float(SPECIAL_POWER.get(_person_key(pid, base), power))
	var weather := int(opts.get("weather", base.get("天气", -1)))
	var weather_power := 0.0
	var weather_flag := 0
	if rules._combo_weather(sid, weather) > 0:
		weather_power = float(int(1000 * mini(level, 10) / 10.0))

	# Given_NG（46166–46172）
	if int(rp.get("天赋内功", u.get("tf_ng", 0))) == sid and power < 1000.0:
		power = minf(1000.0, power + 100.0)
	power = _table_modifier(power, sid, pid, base, rules, ALWAYS_MULTIPLIERS, true)
	power = _table_modifier(power, sid, pid, base, rules, ALWAYS_ADDITIONS, false)
	if liuru > 0:
		power = _table_modifier(power, sid, pid, base, rules, AWAKENED_MULTIPLIERS, true)
		power = _table_modifier(power, sid, pid, base, rules, AWAKENED_ADDITIONS, false)
	# 修习关联外功（46224、46270–46294）
	if sid == 35 and rules.match_id(pid, 93, base) and rules.passive_person_kf(u, 61):
		power += 300.0
	elif sid == 61 and rules.match_id(pid, 93, base) and rules.passive_person_kf(u, 35):
		power += 300.0
	elif sid == 40 and rules.passive_person_kf(u, 176):
		power += 200.0
	elif sid == 129 and rules.match_id(pid, 91, base) and rules.passive_person_kf(u, 40):
		power += 250.0
		if weather_power > 0.0:
			weather_power += 250.0

	if battle and sid == 59 and rules.match_id(pid, 106, base) and int(u.get("jdwd", 0)) == 1:
		power = float(int(power * 2.5))
	if sid == 172 and rules.match_id(pid, 681, base):
		if int(opts.get("reputation_625", base.get("人物625声望", base.get("声望625", 0)))) == 30 or int(base.get("畅想", -1)) == 681:
			power *= 2.0
	if sid == 176 and liuru > 0 and rules.match_id(pid, 683, base):
		if int(opts.get("reputation_625", base.get("人物625声望", base.get("声望625", 0)))) == 50 or int(base.get("畅想", -1)) == 683:
			power += 400.0
	if sid == 55 and awakening >= 1 and rules.match_id(pid, 29, base):
		power *= 2.0
	if battle and sid == 3 and rules.match_id(pid, 83, base) and int(u.get("hts", 0)) > 0:
		power *= int(u.get("hts", 0))
	if sid == 77:
		var sword: int = rules.true_yj(u, base)
		var blade: int = rules.true_sd(u, base)
		if sword + blade >= 200 or _matches([616,644], pid, base, rules):
			power += 200.0 if sword == blade else 100.0

	# 人物随机武功（46372–46407）。
	if not bool(opts.get("no_random", false)):
		if (sid == 129 and rules.match_id(pid, 91, base)) or (sid == 3 and rules.match_id(pid, 161, base)) or (sid == 51 and rules.match_id(pid, 90, base)):
			var max_roll := 300 if rules.match_id(pid, 91, base) and awakening >= 1 else 200
			power = float(int(power * (1.0 + _random_percent(max_roll, opts) / 100.0)))
		if sid == 137 and liuru > 0 and _matches([143,144,145,146,147,148], pid, base, rules):
			power = float(int(power * (1.0 + _random_percent(150, opts) / 100.0)))

	if _paired(u, rp, sid, pid, base, opts, rules) and not (sid == 3 and rules.match_id(pid, 2, base)):
		power = _paired_power(power)
		if weather_power > 0.0:
			weather_power = _paired_power(weather_power)
	if sid == 91:
		power = 1400.0 if liuru == 1 else (1600.0 if liuru == 2 else 600.0)
	if sid == 181 and weather in [4,7,9,10] and rules.match_id(pid, 151, base):
		power += 200.0
	if sid == 40 and ((rules.match_id(pid, 54, base) and awakening >= 1) or rules.match_id(pid, 669, base)):
		power += 300.0
	if weather_power > power:
		power = weather_power
		weather_flag = 1

	# 天赋外功（46481–46489）：加值顺序会影响后续百分比。
	if rules.given_wg(u, sid):
		if power < 1200.0:
			power += 200.0
		elif power < 1400.0:
			power = 1400.0
	if sid == 23:
		var labor := 1 if rules.match_id(pid, 600, base) else 0
		if battle and int(u.get("wlqq", 0)) > 0:
			labor = clampi(int(u.wlqq), 1, 5)
			if rules.match_id(pid, 9, base):
				labor = 2
		power *= 1.0 + 0.07 * labor
	if sid == 3 and rules.match_id(pid, 2, base):
		power += 200.0 * String.num_int64(awakening).count("1")
	power = _table_modifier(power, sid, pid, base, rules, LATE_ADDITIONS, false)
	if sid == 83:
		var attack := int(rp.get("攻击力", u.get("atk", 0)))
		if rules.match_id(pid, 159, base):
			attack = int(attack * 1.2)
		power += maxi(0, attack - 200)
	if sid in [48,166] and party and int(rp.get("葵花", 0)) == 1 and rules.passive_person_kf(u, 105):
		power += 200.0
	if sid == 14 and (_matches([49,116,117,118], pid, base, rules) or rules.match_bz(pid, -1, base)):
		power += 50.0 * _count_skills(rp, [], true, 14)
	if sid in ARTS and pid == 0 and _count_skills(rp, ARTS, true) >= 4:
		power += 400.0
		if weather_flag == 1:
			weather_flag = 2
	if sid >= 30 and sid <= 34 and rules.wuyue_jf(u):
		power += 500.0 if pid == 0 else 300.0
		if weather_flag == 1:
			weather_flag = 2
	if sid in WXBG or (sid == 181 and rules.match_id(pid, 625, base)):
		power += 50.0 * maxi(0, int(rules.wxbg_count(u, base)))
	if sid in THLY and _count_skills(rp, THLY) > 1:
		power += 200.0 * (_count_skills(rp, THLY) - 1)
		if weather_flag == 1:
			weather_flag = 2
	if sid in FISTS and rules.match_id(pid, 186, base):
		power += 50.0 * _count_skills(rp, FISTS, true)
	if rules.match_id(pid, 673, base):
		var shaolin_count := _count_skills(rp, SHAOLIN)
		if shaolin_count >= 11 and awakening == 0 and battle and not bool(opts.get("preview", false)):
			awakening = int(rules.add_unit_awakening(u, 1))
		if sid in SHAOLIN and (shaolin_count >= 11 or (shaolin_count >= 10 and awakening == 1)):
			power += 220.0
	if sid in [169,159] and awakening >= 1 and rules.match_id(pid, 152, base):
		power += 200.0
	if sid == 156 and rules.match_id(pid, 567, base):
		power += 5.0 * int(float(int(rp.get("实战", u.get("war_exp", 0)))) / 10.0)
	if sid == 64 and rules.match_bz(pid, 4, base):
		power += awakening
	if raw_level >= 991:
		if sid == 47 and (rules.match_zj(pid, base) or rules.match_id(pid, 35, base)):
			power += 100.0
		if sid == 45 and (rules.match_zj(pid, base) or rules.match_id(pid, 58, base)):
			power += 200.0
		if sid == 67 and (_matches([1,566], pid, base, rules) or rules.match_bz(pid, 4, base)):
			power += 100.0
	if sid == 145 and rules.match_id(pid, 624, base):
		power += 100.0 + 50.0 * _count_skills(rp, [], true, 145) if party else 400.0
	if sid == 149 and rules.match_id(pid, 645, base):
		for slot in range(1, 13):
			if int(rules._content_wugong_type(int(rp.get("武功%d" % slot, 0)))) > 10:
				power += 50.0
	for row: Array in EXTRA_OFFENSE:
		if sid == int(row[1]) and int(row[0]) in [weapon, aux]:
			power += int(row[2])
	if sid == 130 and ((weapon == 279 and offhand == 280) or (weapon == 280 and offhand == 279)):
		power += 200.0
	if sid == 68 and weapon == 54:
		power *= 3.0
	if sid == 75 and weapon == 52 and rules.match_id(pid, 44, base):
		power *= 1.5
	if sid == 54 and rules.match_id(pid, 154, base):
		if (weapon == 217 and offhand == 218) or (weapon == 218 and offhand == 217):
			power += 400.0
		elif weapon in [217,218] or offhand in [217,218]:
			power += 200.0
	if sid == 147 and rules.match_id(pid, 48, base):
		if int(u.get("burn_deg", rp.get("灼烧程度", 0))) > 0:
			power += 200.0
		if int(u.get("ice_deg", rp.get("冰封程度", 0))) > 0:
			power += 200.0
	if kind == 3 and weapon == 279 and rules.match_id(pid, 19, base):
		power += 200.0

	if battle:
		var charge := maxi(0, int(u.get("tj_charge", 0)))
		if sid == 16 or (sid == 179 and rules.match_id(pid, 5, base)):
			power += charge * 3.0
		elif sid == 46 and rules.match_id(pid, 575, base):
			power += charge * 2.0
		if sid == 18 and int(opts.get("tszs", u.get("tszs", 0))) == 2:
			power += 200.0
		if sid == 144 and int(u.get("lsxj", 0)) > 0:
			var sword_charge := int(u.get("lsxj", 0))
			power += sword_charge if int(u.get("rage", 0)) >= int(rules.RAGE_MAX) else -sword_charge
		if sid == 2 and rules.match_id(pid, 88, base):
			power += 200.0 * clampi(int(u.get("jsmz", 0)), 0, 5)
		if sid == 174 and int(u.get("djwz", 0)) > 0:
			power += 200.0
		if sid == 38 and int(u.get("qxly", 0)) > 0:
			power += 300.0
		if sid == 103:
			power += 50.0 * maxi(0, int(u.get("lxcs", 0)))

	if kind == 3 and weapon == 37 and _matches([629,6,646,625], pid, base, rules):
		power += 200.0
	if sid == 13 and weapon == 53 and rules.match_id(pid, 155, base):
		power += 300.0
	if sid == 5 and aux == 224 and rules.match_id(pid, 156, base):
		power += 500.0
	if kind == 4 and weapon == 43 and rules.match_bz(pid, 4, base):
		power += 100.0
	if sid == 11 and awakening >= 1 and rules.match_id(pid, 629, base):
		power += 300.0
	if sid == 4 and weapon == 276 and rules.match_id(pid, 109, base):
		power += 450.0
	if battle and sid == 117 and rules.match_id(pid, 674, base):
		power += 100.0 * int(rules._ws_fwdf(u, base))
	var paired_skill := int({66:65,65:66,163:151,151:163}.get(sid, 0))
	if paired_skill > 0 and rules.passive_person_kf(u, paired_skill):
		power += 100.0
	if battle and sid == 28 and rules.match_id(pid, 680, base):
		for pair: Array in [["hj_xb",500],["hj_hm",400],["hj_jm",300],["hj_yl",200],["hj_lh",100]]:
			if int(u.get(pair[0], 0)) > 0:
				power += int(pair[1])
				break
	if sid == 180 and rules.match_id(pid, 556, base):
		for canwu in [5,10,15]:
			if int(rp.get("参悟%d" % canwu, 0)) > 0:
				power += 100.0
	if weather_power > 0.0:
		if weather_flag == 0 and weather_power <= power:
			power += 200.0
		elif weather_flag == 2:
			power -= 300.0
	if sid >= 182 and sid <= 195 and int(base.get("畅想", -1)) == 684:
		const FY := preload("res://scripts/data/fangyuan_system.gd")
		power *= FY.skill_rank_power_mul(sid, base)
	return int(power)
