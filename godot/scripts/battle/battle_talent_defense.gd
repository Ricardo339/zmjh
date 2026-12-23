extends RefCounted
## 人物受击专属效果，按原版 War_WugongHurtLife 的对应分支接入。

const ZWQJ_MEMBERS := [82,171,320,675,676,677,678]
const SHAOLIN := [1,20,22,24,65,82,86,92,96,106,108,115,117,118,119,122,123,125,126,127,133,155,160]
const CHARM_RESIST := [5,27,50,55,58,59,114,596,679,680]
const REBOUND_RESIST := [5,27,50,114,596,624,679,680]


static func _live(u: Dictionary) -> bool:
	return bool(u.get("alive", true)) and int(u.get("hp", 1)) > 0


static func _has_teammate(rules: Script, u: Dictionary, tid: int, ctx: Dictionary) -> bool:
	var base: Dictionary = ctx.get("base", {})
	for member in ctx.get("units", [u]):
		if member is Dictionary and _live(member) and member.get("team") == u.get("team") and rules.match_id(rules._unit_pid(member), tid, base):
			return true
	return false


static func _member(rules: Script, u: Dictionary) -> bool:
	return rules._unit_pid(u) in ZWQJ_MEMBERS


static func _formation_count(rules: Script, ctx: Dictionary) -> int:
	if int(ctx.get("zddh", -1)) != 286:
		return 0
	var count := 0
	for member in ctx.get("units", []):
		# 115354–115379，各编号检查最终都落到 label_99，双方未阵亡者均计数。
		# 阵眼仍只从七人中选，攻防加成也只给原版指定人物。
		if member is Dictionary and _live(member):
			count += 1
	return count


static func _formation_actor(rules: Script, u: Dictionary) -> bool:
	return _member(rules, u) or rules._unit_pid(u) == 629


static func _shaolin11(rules: Script, d: Dictionary, ctx: Dictionary) -> bool:
	var props: Dictionary = rules._raw_props(d)
	var count := 0
	for i in range(1, 13):
		if int(props.get("武功%d" % i, 0)) in SHAOLIN:
			count += 1
	var awakened := int(rules._personal_awakening(d))
	if count >= 11 and awakened == 0 and bool(ctx.get("commit_hit", false)):
		rules.add_unit_awakening(d, 1)
		ctx["shaolin11_awakened"] = true
	return count >= 11 or (count >= 10 and awakened == 1)


## 99062–99084：郑克爽判断攻方性别，贝海石判断守方自身性别。
static func gender_reduction(rules: Script, a: Dictionary, d: Dictionary, base: Dictionary) -> bool:
	var pid: int = rules._unit_pid(d)
	return (rules.match_id(pid, 139, base) and rules._unit_sex(a) == 1) or (
			rules.match_id(pid, 85, base) and rules._unit_sex(d) == 0)


## 98532–99914：低生命、性别、支援和阵法伤害分支。单独预估时仍计入性别减伤。
static func early_damage(rules: Script, a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary, gender_resolved := false) -> float:
	var base: Dictionary = ctx.get("base", {})
	var pid: int = rules._unit_pid(d)
	var sex_a := int(rules._raw_props(a).get("性别", a.get("sex", 0)))
	# 98552–98575：以守方实战为基准，以攻方为 JLSD 判定者。
	if rules.match_id(pid, 130, base) and not rules.match_id(rules._unit_pid(a), 69, base):
		var routes: Dictionary = rules.justice_evil_counts(base, ctx)
		var exp := clampi(int(int(rules._raw_props(d).get("实战", 0)) / 20.0), 0, 35)
		if int(routes.evil) == 0 and rules.passive_jlsd(a, 0, exp + int(routes.justice), base, int(ctx.get("zhangyi_roll100", -1))) and bool(ctx.get("commit_hit", false)):
			a["zzxx"] = 2
	if not gender_resolved and gender_reduction(rules, a, d, base):
		hurt = int(hurt * 0.8)
	if rules._pid_in_list(pid, [10,11], base) and sex_a != 0:
		hurt = int(hurt * 0.8)
	if _has_teammate(rules, d, 74, ctx) or _has_teammate(rules, d, 87, ctx):
		hurt = int(hurt * 0.9)
	var count := _formation_count(rules, ctx)
	if count > 1 and rules.is_enemy_hit(a, d, ctx):
		for index in range(count - 1):
			if _formation_actor(rules, d):
				hurt = int(hurt * 0.95)
			elif _formation_actor(rules, a):
				hurt = int(hurt * 1.1)
	if rules.match_id(pid, 50, base) and not bool(ctx.get("defender_in_party", d.get("is_party", false))):
		var scaled := int(hurt * 0.7)
		var hp_ratio := float(d.get("hp", 0)) / maxf(1.0, float(d.get("max_hp", 1)))
		hurt = maxf(int(float(scaled) / 5.0), int(float(scaled) * hp_ratio))
	return hurt


## 101013–101038、132078–132188：战286中除阵眼及629外，维持未破防伤害。
static func formation_floor(rules: Script, d: Dictionary, ctx: Dictionary, reference: float, hurt: float) -> float:
	if int(ctx.get("zddh", -1)) != 286:
		return hurt
	var minimum: Dictionary = {}
	for member in ctx.get("units", []):
		if not (member is Dictionary) or not _live(member) or not _member(rules, member):
			continue
		# 132093–132188 按角色编号依次取严格更低生命，平局时与战斗队列顺序无关。
		var hp := int(member.get("hp", 0))
		if minimum.is_empty() or hp < int(minimum.get("hp", 0)) \
				or (hp == int(minimum.get("hp", 0)) and rules._unit_pid(member) < rules._unit_pid(minimum)):
			minimum = member
	if not minimum.is_empty() and rules._unit_pid(d) not in [rules._unit_pid(minimum),629]:
		return reference
	return hurt


## 104176–104208：TrueHN读取武功基础耗内（自定义181按守方人物解析）。
static func xiang_absorption(rules: Script, d: Dictionary, ctx: Dictionary) -> float:
	var base: Dictionary = ctx.get("base", {})
	if not rules.match_id(rules._unit_pid(d), 561, base):
		return 1.0
	var skill: Dictionary = ctx.get("skill_dict", {})
	var cost: int = rules.mp_cost_of(skill, rules._unit_pid(d), base)
	if int(base.get("NetBattle", 0)) == 1 and int(base.get("BossRush", 0)) == 0:
		cost = mini(60, cost)
	var percentage := floori(float(d.get("mp", 0)) * cost / 20000.0) + 1
	return 1.0 - percentage / 100.0


## 102720–102730，103297–103370：后置人物伤害倍率。
static func late_damage(rules: Script, a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary) -> float:
	var base: Dictionary = ctx.get("base", {})
	var aid: int = rules._unit_pid(a)
	var did: int = rules._unit_pid(d)
	# 102239–102257：念头档个位改变攻方伤害；防守十位独立结算。
	if rules.match_id(aid, 121, base):
		var attack_digit := int(a.get("tybt", 0)) % 10
		if attack_digit == 1:
			hurt = int(hurt * 1.25)
		elif attack_digit == 2:
			hurt = int(hurt * 0.9)
	# 102259–102277：思绪档在防守时同时改变伤害和所受气攻。
	if rules.match_id(did, 121, base):
		var digit := int(int(d.get("tybt", 0)) / 10) % 10
		if digit == 1:
			hurt = int(hurt * 0.75)
		elif digit == 2:
			hurt = int(hurt * 1.1)
	# 101651–101662：挑拨离间成功后自身伤害减半。
	if rules.match_id(did, 113, base) and bool(d.get("ytdl", false)):
		hurt = int(hurt * 0.5)
	# 吸星入地按实际内力和该武功基础耗内减伤。
	if rules.match_id(did, 561, base):
		hurt = int(hurt * xiang_absorption(rules, d, ctx))
	# 102640–102662。
	if rules.match_id(aid, 130, base) and int(d.get("zzxx", 0)) > 0:
		hurt = int(hurt * 1.2)
	if rules.match_id(did, 130, base) and int(a.get("zzxx", 0)) > 0:
		hurt = int(hurt * 0.8)
	# 97667–97695、102708–102718：受击碧针护体与实际气防同一次掷骰。
	if rules.match_id(did, 164, base) and int(d.get("bzrt", 0)) > 0 and rules.is_enemy_hit(a, d, ctx):
		if int(ctx.get("def_qi_roll100", -1)) < 1 or int(ctx.get("def_qi_roll100", -1)) > 100:
			ctx["def_qi_roll100"] = randi_range(1, 100)
		var guard: Dictionary = rules.defender_qi_talent_bonus(d, base, ctx)
		if int(guard.bonus) > 0:
			ctx["bzht"] = true
			hurt = int(hurt * 0.8)
	if rules.match_id(did, 9, base):
		hurt = int(hurt * 0.9)
	if (rules.match_id(aid, 5, base) and rules.match_id(did, 646, base)) or (rules.match_id(aid, 53, base) and rules.match_id(did, 76, base)) or (rules.match_id(aid, 35, base) and rules.match_id(did, 79, base)):
		hurt = int(hurt * 0.5)
	if rules.match_id(did, 673, base) and _shaolin11(rules, d, ctx):
		hurt = int(hurt * 0.78)
	if _has_teammate(rules, d, 670, ctx):
		hurt = int(hurt * 0.8)
	# 103106–103127：觉醒游坦之以武功147攻击已冰封目标。
	if int(ctx.get("skill_dict", {}).get("id", 0)) == 147 and rules.match_id_awakened(aid, 48, 1, base, rules._personal_awakening(a)):
		var ice := int(d.get("ice_deg", 0))
		if ice > 0:
			hurt = int(hurt * (1.2 if ice > 50 else 1.1))
	if rules.match_id(aid, 48, base) and rules.match_id(did, 47, base):
		hurt = int(hurt * 0.5)
	if rules.match_id(aid, 47, base) and rules.match_id(did, 48, base):
		hurt = int(hurt * 1.2)
	# 105489–105499 七影先减半，判定在本次叠影之前。
	if rules.match_id(did, 679, base) and int(d.get("lxjq", 1)) >= 7:
		hurt = int(hurt * 0.5)
	# 105664–105725先叠影，再按105834–105882本次实时影数消费。
	var guo := bool(rules.match_id(did, 55, base)) and bool(rules.passive_person_kf(d, 107))
	if (guo or rules.match_id(did, 679, base)) and bool(ctx.get("commit_hit", false)) and not ctx.has("shadow_precomputed"):
		ctx["shadow_precomputed"] = rules.apply_shadow_stacks(a, d, ctx)
	if guo and int(d.get("yyhq", 1)) > 1:
		hurt = int(hurt * 0.9)
	if rules.match_id(aid, 679, base) and int(a.get("lxjq", 1)) > 1:
		hurt += int(hurt * 0.05 * (int(a.lxjq) - 1))
	if rules.match_id(did, 679, base) and int(d.get("lxjq", 1)) > 1:
		hurt -= int(hurt * 0.05 * (int(d.lxjq) - 1))
	return hurt


## 同一批人物分支对应的气攻、气防数值。
static func qi_modifiers(rules: Script, a: Dictionary, d: Dictionary, ang: float, dng: float, ctx: Dictionary) -> Dictionary:
	var base: Dictionary = ctx.get("base", {})
	var aid: int = rules._unit_pid(a)
	var did: int = rules._unit_pid(d)
	if (rules.match_id(aid, 5, base) and rules.match_id(did, 646, base)) or (rules.match_id(aid, 53, base) and rules.match_id(did, 76, base)) or (rules.match_id(aid, 35, base) and rules.match_id(did, 79, base)):
		ang = int(ang * 0.5)
	var sex_a := int(rules._raw_props(a).get("性别", a.get("sex", 0)))
	if rules._pid_in_list(did, [10,11], base) and sex_a != 0:
		ang -= 500.0
	if rules.match_id(aid, 121, base):
		var attack_digit := int(a.get("tybt", 0)) % 10
		if attack_digit == 1:
			ang = int(ang * 1.25)
		elif attack_digit == 2:
			ang = int(ang * 0.9)
	if rules.match_id(did, 121, base):
		var digit := int(int(d.get("tybt", 0)) / 10) % 10
		if digit == 1:
			ang = int(ang * 0.75)
		elif digit == 2:
			ang = int(ang * 1.1)
	var count := _formation_count(rules, ctx)
	if count > 1 and rules.is_enemy_hit(a, d, ctx):
		if _formation_actor(rules, d):
			dng += 200.0 * (count - 1)
		elif _formation_actor(rules, a):
			ang += 100.0 * (count - 1)
	if _has_teammate(rules, d, 670, ctx):
		ang -= 100.0
	if rules.match_id(aid, 48, base) and rules.match_id(did, 47, base):
		ang = int(ang * 0.5)
	if rules.match_id(did, 114, base):
		dng += 1500.0
	if rules.match_id(did, 113, base) and bool(d.get("ytdl", false)):
		ang = int(ang * 0.5)
	if rules.match_id(did, 561, base):
		ang = int(ang * xiang_absorption(rules, d, ctx))
	if bool(ctx.get("tianji_reduce", false)):
		ang = int(ang * 0.6)
	if rules.match_id(did, 55, base) and rules.passive_person_kf(d, 107) and int(d.get("yyhq", 1)) > 2:
		dng += 600
	if rules.match_id(aid, 679, base) and int(a.get("lxjq", 1)) > 2:
		ang += 500 * (int(a.lxjq) - 1)
	if rules.match_id(did, 679, base) and int(d.get("lxjq", 1)) > 2:
		dng += 500 * (int(d.lxjq) - 1)
	return {"ang": ang, "dng": dng}


## 105557–106094、106423–106452，全部使用已计算的最终基础伤害及真实破绽/强制命中条件。
static func late_avoidance(rules: Script, a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary) -> Dictionary:
	var base: Dictionary = ctx.get("base", {})
	var pid: int = rules._unit_pid(d)
	var ret := {"hurt": hurt, "dodge": false, "event": ""}
	var tier := int(ctx.get("ws_tier", 0))
	var can_dodge := bool(ctx.get("can_dodge", true))
	# 105756–105772 / 105884–105900，先判能否闪避，再掷十面骰。
	if can_dodge:
		var guo := tier != 2 and not bool(ctx.get("major_weakspot",false)) and bool(rules.match_id(pid, 55, base)) and int(d.get("yyhq", 1)) >= 6 and bool(rules.passive_person_kf(d, 107))
		var spiral := bool(rules.match_id(pid, 679, base)) and int(d.get("lxjq", 1)) >= 7
		if (guo or spiral) and rules._roll10(ctx.get("shadow_dodge_roll10", -1)) < (3 if guo else 4):
			return {"hurt":0.0, "dodge":true, "event":"闪避"}
	# 105962–105982：深度灼烧造成落空，觉醒游坦之免除此判定。
	if int(a.get("burn_deg", 0)) > 35 and not rules.match_id_awakened(rules._unit_pid(a), 48, 1, base, rules._personal_awakening(a)):
		if rules._roll_n(ctx.get("burn_miss_roll5", -1), 5) == 1 and can_dodge:
			d["effect_text1"] = "头晕眼花·攻击落空"
			d["txdh"] = 89
			return {"hurt": 0.0, "dodge": true, "event": "头晕眼花·攻击落空"}
	if rules.match_bz(pid, 10, base):
		var count := clampi(int(rules.get_kfj_num(d, 11, base)), 0, 3)
		if rules.passive_jlsd(d, 0, 10 + count * 6, base, int(ctx.get("tianji_roll100", -1))):
			if can_dodge or (int(a.get("qzmz", 0)) == 1 and bool(ctx.get("ldjx", false))):
				ret = {"hurt": 0.0, "dodge": true, "event": "天机身法"}
			else:
				ctx["tianji_reduce"] = true
				ret = {"hurt": float(int(hurt * 0.6)), "dodge": false, "event": "天机身法减伤"}
	if rules.match_id(pid, 114, base):
		var wall_roll: int = rules._roll10(ctx.get("wuxing_wall_roll10", -1))
		ctx["ws_dng_add114"] = 1500
		d["effect_text2"] = "天地独尊"
		if hurt > 50.0 and wall_roll < 3 and tier != 2 and not bool(ctx.get("major_weakspot", false)) and int(a.get("xyhq", 0)) != 2:
			ret = {"hurt": 30.0, "dodge": false, "event": "无形气墙·不动如山"}
			d["effect_text2"] = ret.event
	# 106230–106253：人马合一独立于 CanDodge，仍有伤害且主运神行/凌波时掷固定10%。
	if float(ret.hurt) > 0.0 and rules.match_id(pid, 132, base) and rules._unit_aux_id(d) == 284:
		if rules.passive_curr_qg(d, 138, base) or rules.passive_curr_qg(d, 139, base):
			var horse_roll := int(ctx.get("horse_dodge_roll100", -1))
			if horse_roll < 1 or horse_roll > 100:
				horse_roll = randi_range(1, 100)
			if horse_roll <= 10:
				d["effect_text2"] = "人马合一"
				d["txdh"] = 88
				return {"hurt":0.0, "dodge":true, "event":"人马合一"}
	# 106476–106492：原版此特效不检查 CanDodge。
	if rules.match_id(pid, 130, base) and int(a.get("zzxx", 0)) > 0 and rules.passive_jlsd(d, 0, 20, base, int(ctx.get("zuozei_roll100", -1))):
		return {"hurt":0.0, "dodge":true, "event":"作贼心虚"}
	if tier == 2:
		return ret
	if rules.match_id(pid, 88, base) and rules.passive_jlsd(d, 0, 30, base, int(ctx.get("jsmz_roll100", -1))) and can_dodge:
		var cap := 5 if int(rules._raw_props(d).get("六如觉醒", 0)) > 0 else 3
		rules.nil_add_set(d, "jsmz", 1, cap)
		d["effect_text2"] = "酒神秘踪步"
		return {"hurt": 0.0, "dodge": true, "event": "酒神秘踪步"}
	if rules.match_id(pid, 569, base) and rules.passive_jlsd(d, 0, 20, base, int(ctx.get("bagua_roll100", -1))):
		if can_dodge:
			return {"hurt": 0.0, "dodge": true, "event": "八卦游身步"}
		if not rules.passive_person_kf(d, 140):
			return {"hurt": hurt * 2.0, "dodge": false, "event": "不讲武德"}
	if rules.match_id(pid, 135, base) and can_dodge and float(ret.hurt) > 0.0:
		var enemy_count := int(ctx.get("defender_enemy_alive", -1))
		if enemy_count < 0:
			enemy_count = 0
			for member in ctx.get("units", [a]):
				if member is Dictionary and _live(member) and member.get("team") != d.get("team"):
					enemy_count += 1
		if enemy_count > 2 and rules.passive_jlsd(d, 0, 16 + enemy_count, base, int(ctx.get("market_dodge_roll100", -1))):
			return {"hurt": 0.0, "dodge": true, "event": "闹市侠隐"}
	return ret


## 普通乾坤大挪移：107231–107524。逆转仍由既有 apply_nzft 入口结算。
static func reflect(rules: Script, a: Dictionary, d: Dictionary, hurt: float, ctx: Dictionary) -> Dictionary:
	var base: Dictionary = ctx.get("base", {})
	var aid: int = rules._unit_pid(a)
	var did: int = rules._unit_pid(d)
	var double: bool = rules.match_id(did, 9, base)
	if hurt <= 30.0 or not _live(d) or not rules.is_enemy_hit(a, d, ctx) or bool(ctx.get("qkwx", false)):
		return {}
	if double and rules.match_id(aid, 629, base):
		return {}
	var sid := int((ctx.get("skill_dict", {}) as Dictionary).get("id", 0))
	if bool(ctx.get("wgzh", false)) and ((sid == 60 and rules._pid_in_list(aid, [107,108], base)) or (sid == 37 and rules._pid_in_list(aid, [7,166], base))):
		return {}
	if not rules.passive_person_kf(d, 97) and not rules.role_mid(d, base):
		return {}
	var main: bool = rules.passive_curr_ng(d, 97, base)
	var stronger := int(a.get("mp", 0)) < int(d.get("mp", 0))
	var rolls: Dictionary = ctx.get("qk_reflect_rolls", {})
	if not stronger and not main and not (rules._roll10(rolls.get("gate", -1)) < 6 and rules.match_id(did, 11, base)):
		return {}
	var triggered: bool = rules._roll10(rolls.get("base", -1)) < 6
	if not triggered and main:
		triggered = rules._roll10(rolls.get("main", -1)) < 6
	if not triggered and rules.match_id(did, 11, base):
		triggered = rules._roll10(rolls.get("id11", -1)) < 4
	if not triggered:
		return {}
	var amount: int = int(hurt * (0.4 if double else (0.3 if main and stronger else (0.15 if main else 0.2))))
	var retained: int = int(hurt * (0.65 if double else (0.7 if main and stronger else (0.85 if main else 0.8))))
	var war := int(ctx.get("zddh", -1))
	if war != 22 and not (war == 324 and rules.match_id(aid, 624, base)) and rules._pid_in_list(aid, REBOUND_RESIST, base):
		amount = rules._roll_n(rolls.get("limit", -1), 9)
	var candidates: Array[Dictionary] = []
	for member in ctx.get("units", [a]):
		if member is Dictionary and _live(member) and member.get("team") != d.get("team"):
			candidates.append(member)
	if candidates.is_empty():
		return {}
	var first: int = rules._roll_n(rolls.get("first", -1), candidates.size()) - 1
	var second: int = rules._roll_n(rolls.get("second", -1), candidates.size()) - 1
	var difficulty := int(ctx.get("difficulty", base.get("难度", 1)))
	var mult := 0.6 if difficulty == 7 else (0.7 if difficulty == 6 else (0.8 if difficulty in [3,4,5] else 1.0))
	var hits: Array[Dictionary] = []
	for n in range(2 if double and first != second else 1):
		var victim := candidates[first if n == 0 else second]
		var damage := int((amount + (rules._roll_n(rolls.get("bonus", -1), 3) - 1 if n == 0 else 0)) * mult)
		var old_hp := int(victim.get("hp", 0))
		var old_seal := int(victim.get("seal_deg", 0))
		victim["hp"] = maxi(1, old_hp - damage)
		if old_hp < damage + 1 and (n == 1 or not rules.passive_curr_ng(victim, 104, base)):
			var seal: int = (8 if n == 0 else 5) + rules._roll_n(rolls.get("seal%d" % n, -1), 3) - 1
			victim["seal_deg"] = mini(50, old_seal + seal)
		hits.append({"pid": rules._unit_pid(victim), "cell": victim.get("cell", Vector2i.ZERO),
			"damage": old_hp - int(victim.hp), "seal": int(victim.get("seal_deg", 0)) - old_seal})
	return {"hurt": retained, "hits": hits}


static func _can_counter_status(rules: Script, a: Dictionary, key: String, base: Dictionary) -> bool:
	if rules.drug_has(a, "XB") or rules._unit_flag(a, "DrugXB") or rules._unit_flag(a, "SXMBF") or rules._unit_flag(a, "ZMSZ") or rules._unit_flag(a, key):
		return false
	if key == "MYBF" and rules._unit_pid(a) == 607:
		return false
	var effect := 9 if key == "MYBF" else 8
	# 单机 RogueID 只对入队且相应肉鸽状态生效（BossRush!=0 同样视为生效，53897-53900）。
	return not (bool(a.get("is_party", false)) and rules._rogue_id(a, base, effect))


## 110216–110258、110474–110503、112835–112879、113303–113324。
static func post_hit(rules: Script, a: Dictionary, d: Dictionary, ctx: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not rules.is_enemy_hit(a, d, ctx):
		return events
	var base: Dictionary = ctx.get("base", {})
	var aid: int = rules._unit_pid(a)
	var did: int = rules._unit_pid(d)
	var sid := int((ctx.get("skill_dict", {}) as Dictionary).get("id", 0))
	if sid != 13 or not rules.match_id(aid, 67, base):
		# 107604–107663：流血50以上反伤8，刺针武器免疫。
		if rules.match_id(did, 164, base) and bool(ctx.get("bzht", false)) and int(ctx.get("damage", 0)) > 0 and int(rules._raw_props(a).get("武器", a.get("weapon", -1))) not in [277, 320]:
			var old_bleed := int(a.get("bleed_deg", 0))
			a["bleed_deg"] = mini(100, old_bleed + (8 if old_bleed > 50 else 15))
			events.append({"unit":a, "text":"碧针尖刺反伤"})
		if ctx.get("ruanwei_spikes",false):
			var current_bleed := int(a.get("bleed_deg",0))
			a["bleed_deg"] = mini(100,current_bleed + (5 if current_bleed > 50 else 10))
			events.append({"unit":a, "text":"软猬宝甲·尖刺伤拳"})
		if rules.match_id(did, 83, base) and int(ctx.get("zddh", -1)) != 164:
			var old_poison := int(a.get("poison_deg", 0))
			var strong: bool = rules.match_zj(did, base) or not bool(d.get("is_party", false))
			var amount: int = (45 if strong else 30) + rules.rnd(5 if strong else 9)
			a["poison_deg"] = mini(100, old_poison + amount)
			events.append({"unit": a, "text": "中毒+%d" % (int(a.poison_deg) - old_poison)})
		if rules.match_id(did, 22, base) and _can_counter_status(rules, a, "MYBF", base):
			var old_ice := int(a.get("ice_deg", 0))
			var armor := int(rules._raw_props(a).get("防具", -1))
			var target_armor := int(rules._raw_props(d).get("防具", -1))
			var cap := 75 if target_armor == 63 else (50 if target_armor == 329 else 100)
			if armor == 63:
				cap = 75
			elif armor == 329:
				cap = 50
			a["ice_deg"] = mini(cap, old_ice + 20 + rules.rnd(9))
			events.append({"unit": a, "text": "冰封+%d" % (int(a.ice_deg) - old_ice)})
		if rules.match_id(did, 2, base) and int(int(rules._personal_awakening(d)) / 100) % 10 == 1 and _can_counter_status(rules, a, "MYZS", base):
			var old_burn := int(a.get("burn_deg", 0))
			a["burn_deg"] = mini(50, old_burn + 10)
			events.append({"unit": a, "text": "灼烧+%d" % (int(a.burn_deg) - old_burn)})
	if rules.match_id(did, 85, base) and _live(d):
		var old_hp := int(d.get("hp", 0))
		var multiple := 1 if bool(d.get("is_party", false)) else maxi(1, int(rules._raw_props(d).get("血量翻倍", 1)))
		d["hp"] = mini(int(d.get("max_hp", old_hp)), old_hp + 80 * multiple)
		if int(d.hp) > old_hp:
			events.append({"unit": d, "text": "回复生命+%d" % (int(d.hp) - old_hp)})
	return events


static func _try_charm(rules: Script, caster: Dictionary, victim: Dictionary, duration: int, opts: Dictionary) -> Dictionary:
	var base: Dictionary = opts.get("base", {})
	var pid: int = rules._unit_pid(caster)
	var threshold := 4000 if rules.match_zj(pid, base) else 2000
	if rules._pid_in_list(rules._unit_pid(victim), CHARM_RESIST, base) and int(victim.get("mp", 0)) > threshold:
		var old_mp := int(victim.get("mp", 0))
		victim["mp"] = maxi(0, old_mp - 300)
		return {"unit": victim, "text": "抵抗魅惑", "resisted": true}
	victim["enchant_old_team"] = victim.get("team", "")
	victim["team"] = caster.get("team", "")
	victim["enchant_remaining"] = duration
	# PersonKK 按主角模板决定能否手控，魅惑也可由同伴施加。
	victim["enchant_manual"] = victim.team == "ally" and int(base.get("畅想", -1)) in [15, 66] and int(base.get("NetBattle", 0)) == 0
	return {"unit": victim, "text": "魅惑", "duration": duration}


## 113855–114014：紫衫龙王攻击魅惑/小昭受击魅惑，每场同一时刻至多二人。
static func charm(rules: Script, a: Dictionary, d: Dictionary, opts: Dictionary) -> Dictionary:
	if not _live(a) or not _live(d) or a.get("team") == d.get("team"):
		return {}
	var units: Array = opts.get("units", [a,d])
	var count := 0
	var enemies := 0
	var allies := 0
	for member in units:
		if not member is Dictionary or not _live(member):
			continue
		if int(member.get("enchant_remaining", 0)) > 0:
			count += 1
		if member.get("team") == a.get("team"):
			allies += 1
		else:
			enemies += 1
	if count >= 2:
		return {}
	var base: Dictionary = opts.get("base", {})
	var aid: int = rules._unit_pid(a)
	var did: int = rules._unit_pid(d)
	var books := int(base.get("天书数量", 0))
	var war := int(opts.get("zddh", 0))
	if rules.match_id(aid, 15, base) and int(rules._personal_awakening(a)) >= 1 and not (war == 228 and aid == 15) and enemies > 1 and int(d.get("enchant_remaining", 0)) <= 0:
		var rate := (10 + books) * (2 if int(a.get("rage", 0)) >= 100 else 1)
		if rules.passive_jlsd(a, 20, 20 + rate, base, int(opts.get("charm_attack_roll100", -1))):
			return _try_charm(rules, a, d, 30, opts)
	if rules.match_id(did, 66, base) and allies > 1 and int(a.get("enchant_remaining", 0)) <= 0:
		var rate := (10 + books) * (2 if int(d.get("rage", 0)) >= 100 else 1)
		if int(d.get("hurt_deg", 0)) > 50 or int(d.get("hp", 0)) < int(d.get("max_hp", 1)) / 2.0:
			rate *= 2
		if rules.passive_jlsd(d, 0, rate, base, int(opts.get("charm_defense_roll100", -1))):
			return _try_charm(rules, d, a, 50, opts)
	return {}


static func tick_charm(u: Dictionary) -> bool:
	if int(u.get("enchant_remaining", 0)) <= 0:
		return false
	u["enchant_remaining"] = int(u.enchant_remaining) - 1
	if int(u.enchant_remaining) > 0:
		return false
	u["team"] = u.get("enchant_old_team", u.get("team", ""))
	u.erase("enchant_old_team")
	u.erase("enchant_remaining")
	u.erase("enchant_manual")
	return true

## 137855–137935：按慕容博面对方向前一格追加目标，且不能是攻击者自己。
static func redirect_113(rules: Script, actor: Dictionary, victims: Array, units: Array, base: Dictionary, area: Dictionary) -> Array:
	var marked: Array = []
	for defender in victims.duplicate():
		if not bool(defender.get("alive", false)) or defender.get("team") == actor.get("team") or not rules.match_id(rules._unit_pid(defender), 113, base):
			continue
		var chance := int(30 + int(actor.get("rage", 0)) * 0.3)
		var roll := int(defender.get("tiaobo_roll100_override", randi_range(1, 100)))
		if roll >= chance:
			continue
		var forward: Vector2i = [Vector2i.UP, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN][clampi(int(defender.get("dir", 0)), 0, 3)]
		var pos: Vector2i = defender.get("cell", Vector2i.ZERO) + forward
		for candidate in units:
			if not bool(candidate.get("alive", false)) or is_same(candidate, actor) or candidate.get("cell", Vector2i.ZERO) != pos:
				continue
			if not defender.has("ytdl"):
				defender["ytdl"] = true
				marked.append({"unit":defender,"key":"ytdl"})
			if not candidate.has("tblj"):
				candidate["tblj"] = true
				marked.append({"unit":candidate,"key":"tblj"})
			if not victims.has(candidate):
				victims.append(candidate)
			area[pos] = true
			break
	return marked


static func clear_redirect_113(marked: Array) -> void:
	for mark in marked:
		(mark.unit as Dictionary).erase(mark.key)


## 134001–134050、138229–138238：幻梦五层首次出手覆盖活着的敌方并强制杀气。
static func hallucination_area(rules: Script, actor: Dictionary, units: Array, base: Dictionary) -> Dictionary:
	var area := {}
	if not rules.match_id(rules._unit_pid(actor), 51, base) or int(actor.get("hmpm", 0)) != 5:
		return area
	for other in units:
		if bool(other.get("alive", false)) and other.get("team") != actor.get("team"):
			area[other.get("cell", Vector2i.ZERO)] = true
			rules.apply_hit_time(other, 300, base)
	var threshold := 4 if int(base.get("至尊", 0)) == 1 else 5
	var roll := int(actor.get("hmpm_roll5_override", randi_range(1, 5)))
	actor["hmpm"] = 7
	if roll < threshold:
		actor["hmpm"] = 6
		actor["pmzt"] = 30 + 10 * int(rules._personal_awakening(actor))
		if int(rules._personal_awakening(actor)) < 5:
			rules.add_unit_awakening(actor, 1)
	return area


## 126895–126934、138745–138841：谢逊狮王咆哮，按内力门槛全场施加。
static func lion_roar(rules: Script, actor: Dictionary, sid: int, units: Array, base: Dictionary, opts: Dictionary) -> Array:
	var changes: Array = []
	if not rules.match_id(rules._unit_pid(actor), 13, base):
		return changes
	var main: bool = rules.passive_curr_ng(actor, 92, base)
	var trained: bool = rules.passive_person_kf(actor, 92) and rules.passive_jlsd(actor, 30, 80, base, int(opts.get("lion_trained_roll100", -1)))
	if sid != 92 and not trained and not (main and rules.passive_jlsd(actor, 30, 70, base, int(opts.get("lion_main_roll100", -1)))):
		return changes
	var attacker_mp := int(actor.get("mp", 0))
	for other in units:
		if not bool(other.get("alive", false)) or other.get("team") == actor.get("team") or rules.match_id(rules._unit_pid(other), 114, base):
			continue
		if bool(other.get("is_party", false)) and rules._rogue_id(other, base, 7):
			continue
		var target_mp := int(other.get("mp", 0))
		var player_side: bool = rules.is_wofang(other)
		var before := int(other.get("hp", 0))
		var penalty := 0
		if target_mp < attacker_mp - 2000 or player_side or target_mp < attacker_mp:
			penalty += 75
			if main:
				penalty += 125
				other["hurt_deg"] = mini(100, int(other.get("hurt_deg", 0)) + 5 + int(opts.get("lion_rnd5", rules.rnd(5))))
		if player_side and target_mp < attacker_mp and rules.passive_jlsd(actor, 30, 80, base, int(opts.get("lion_extra_roll100", -1))):
			other["mp"] = maxi(0, target_mp - 100)
			penalty += 100
			other["hp"] = maxi(0, before - 50)
		if penalty > 0:
			rules.apply_hit_time(other, penalty, base)
			changes.append({"unit":other,"penalty":penalty,"life_loss":before-int(other.get("hp",0))})
	return changes
