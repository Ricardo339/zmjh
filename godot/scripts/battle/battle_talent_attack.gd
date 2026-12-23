extends RefCounted
## 人物攻击专属分支，接入既有伤害、气攻、出招段及怒气结算。

const BEIDOU_SKILLS := [39,17,158]
const BEIDOU_NAMES := ["天枢星","天璇星","天玑星","天权星","玉衡星","开阳星","摇光星","七星聚会"]


## 124149–124195：产生无重复的七星排列，先预测来临星位供连击与范围使用。
static func beidou_next(rules: Script, a: Dictionary, sid: int, base: Dictionary, opts: Dictionary = {}) -> int:
	if not rules.match_id(rules._unit_pid(a), 129, base):
		return 0
	if int(a.get("bdqx", 0)) == 0:
		var order: Array = opts.get("beidou_sequence", a.get("beidou_sequence_override", [])).duplicate()
		if order.size() != 7 or not [1,2,3,4,5,6,7].all(func(star): return order.has(star)):
			order = [1,2,3,4,5,6,7]
			order.shuffle()
		a["sxzsz"] = order
		a["qxjh"] = 0
		# 尚无出招时不推进星数；非七星武功同样初始化但保留此序列。
	if sid not in BEIDOU_SKILLS:
		return 0
	if int(a.get("xtls", 0)) == 5:
		return 8
	var position := int(a.get("qxjh", 0))
	if position >= 7:
		return 8
	var sequence: Array = a.get("sxzsz", [])
	if position < 0 or position >= sequence.size():
		return 0
	return int(sequence[position])


## 125304–125449：一轮攻击仅首段推进一次，五气朝元不推进自然序列。
static func beidou_begin(rules: Script, a: Dictionary, sid: int, base: Dictionary, opts: Dictionary = {}) -> int:
	if not rules.match_id(rules._unit_pid(a), 129, base) or sid not in BEIDOU_SKILLS:
		return 0
	if int(opts.get("act", opts.get("actz", 1))) > 1:
		return int(a.get("bdqx", 0))
	var star := int(opts.get("beidou_next_star", 0))
	if star == 0:
		star = beidou_next(rules, a, sid, base, opts)
	var five := int(a.get("xtls", 0)) == 5
	if not five:
		a["qxjh"] = int(a.get("qxjh", 0)) + 1
	if star == 8 and not five and int(opts.get("zddh", -1)) == 177:
		star = 0
	a["bdqx"] = star
	return star


## 136906–136938：自然七星聚会清空；五气朝元保留自然星数并回到天玑星状态。
static func beidou_finish(a: Dictionary) -> void:
	if int(a.get("bdqx", 0)) != 8:
		return
	if int(a.get("xtls", 0)) == 5:
		a["bdqx"] = 3
		a["xtls"] = 4
		a["xtlsql"] = 2
	else:
		a["bdqx"] = 0
		a["qxjh"] = 0
		a.erase("sxzsz")


static func beidou_area(star: int, sid: int, mastered: bool) -> bool:
	return mastered and sid in [39,158] and star in [1,8]


static func beidou_flags(a: Dictionary, star: int, mastered: bool) -> void:
	if star in [2,8]:
		a["qzmz"] = 1
	if star in [3,8]:
		a["bdrf"] = 1
	if star in [7,8]:
		a["bj"] = 1
	if mastered and star in [1,8]:
		a["ws"] = 1
	if mastered and star in [4,8]:
		a["bpqf"] = 1


## 125388–125449、125675–125690、129457–129472、133139–133204、135612–135735。
static func beidou_effects(rules: Script, a: Dictionary, sid: int, star: int, mastered: bool, base: Dictionary, opts: Dictionary) -> Dictionary:
	var result := {"ang_add": 0, "events": []}
	if not rules.match_id(rules._unit_pid(a), 129, base) or sid not in BEIDOU_SKILLS:
		return result
	if sid == 39 and rules.passive_jlsd(a, 0, 60, base, int(opts.get("chongyang_roll100", -1))):
		result.ang_add += 777
		result.events.append("重阳剑气")
	if star <= 0:
		return result
	result.events.append("北斗七星·" + BEIDOU_NAMES[mini(star,8)-1])
	beidou_flags(a, star, mastered)
	if mastered and star in [1,8]:
		result.ang_add += 1000
	if mastered and star in [4,8]:
		result.ang_add += 1000
	return result


## 108846–108888：原版五叠大于3999截3999，其余高于2999截2999。
static func fold_damage_cap(rules: Script, a: Dictionary, value: float, base: Dictionary) -> float:
	if not rules.match_id(rules._unit_pid(a), 566, base):
		return minf(value, 1999.0)
	var count := int(a.get("hxyd", rules._raw_props(a).get("hxyd", 0)))
	if count >= 6:
		return value
	if count < 3:
		return minf(value, 1999.0)
	if count == 5 and value > 3999.0:
		return 3999.0
	return minf(value, 2999.0)


## 130923–130946、138652–138693：首段魔音影响二十格内的敌方，内力不足才伤生命。
static func bihai(rules: Script, a: Dictionary, units: Array, base: Dictionary, opts: Dictionary = {}) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not rules.match_id(rules._unit_pid(a), 57, base) or int(opts.get("act", opts.get("actz", 1))) != 1:
		return events
	for d in units:
		if not d is Dictionary or not bool(d.get("alive", true)) or d.get("team") == a.get("team"):
			continue
		if bool(d.get("is_party", false)) and rules._rogue_id(d, base, 7):
			continue
		var offset: Vector2i = d.get("cell", Vector2i.ZERO) - a.get("cell", Vector2i.ZERO)
		var distance := absi(offset.x) + absi(offset.y)
		if distance >= 20:
			continue
		var amount := 500 if distance <= 8 else 520 - (distance - 8) * 40
		var before_mp := int(d.get("mp", 0))
		var before_hp := int(d.get("hp", 0))
		d["mp"] = maxi(0, before_mp - amount)
		if before_mp <= amount:
			var multiple := int(rules._raw_props(d).get("血量翻倍", d.get("hp_mult", 1)))
			d["hp"] = maxi(0, before_hp - int(amount * 0.1 * multiple))
		events.append({"target":d, "mp_loss":before_mp - int(d.mp),"damage":before_hp - int(d.hp)})
	return events


static func _ally(rules: Script, u: Dictionary, id: int, ctx: Dictionary) -> bool:
	return bool(rules._has_ally_pid_sp(ctx.get("units", []), u, id, ctx.get("base", {}))) or rules.match_id(rules._unit_pid(u), id, ctx.get("base", {}))


static func _lines(ctx: Dictionary, key: String) -> int:
	var base: Dictionary = ctx.get("base", {})
	return int(ctx.get(key, base.get("正线数量" if key == "justice" else "邪线数量", 0)))


static func _increase(value: float, ratio: float) -> float:
	return value + int(value * ratio)


## 99124–99147 的甘霖惠七省作用于单次伤害，三才刀法限定只属于二连分支。
static func tangpei_hit(rules: Script, a: Dictionary, ctx: Dictionary) -> bool:
	var base: Dictionary = ctx.get("base", {})
	if not rules.match_id(rules._unit_pid(a),572,base) or _lines(ctx,"evil") <= 6:
		return false
	var training := int(rules._raw_props(a).get("实战", a.get("war_exp", 0)))
	var chance := 10 + clampi(int(training / 20.0), 0, 35) + int(base.get("天书数量", 0))
	return rules.passive_jlsd(a,0,chance,base,int(ctx.get("tangpei_roll100", a.get("tangpei_roll100_override", -1))))


static func _junzi_ratio(rules: Script, a: Dictionary, ctx: Dictionary) -> float:
	if not rules.match_id(rules._unit_pid(a), 19, ctx.get("base", {})) or not bool(a.get("is_party", false)) or _lines(ctx, "evil") < 3:
		return 0.0
	var moral := int(ctx.get("hero_moral", ctx.get("base", {}).get("品德", 0)))
	if moral < 50:
		return 0.0
	return 0.01 * ((_lines(ctx, "evil") - 3) * 3 + moral - 80)


static func _female_teammates(rules: Script, u: Dictionary, ctx: Dictionary) -> int:
	var count := 0
	for member in ctx.get("units", [u]):
		if member is Dictionary and bool(member.get("alive", true)) and member.get("team") == u.get("team") and int(rules._raw_props(member).get("性别", member.get("sex", 0))) == 1:
			count += 1
	return count


static func _couple_adjust(rules: Script, a: Dictionary, d: Dictionary, value: float, ctx: Dictionary) -> float:
	var base: Dictionary = ctx.get("base", {})
	if rules.match_id(rules._unit_pid(a), 91, base) and _ally(rules, a, 54, ctx):
		value = _increase(value, 0.07 * (_female_teammates(rules, a, ctx) - 1))
	if rules.match_id(rules._unit_pid(d), 54, base) and _ally(rules, d, 91, ctx) and _female_teammates(rules, d, ctx) == 1:
		value = int(value * 0.8)
	return value


static func _formation_count(rules: Script, u: Dictionary, ctx: Dictionary, ids: Array = [], skill: int = 0) -> int:
	var count := 0
	for member in ctx.get("units", [u]):
		if not member is Dictionary or not bool(member.get("alive", true)) or member.get("team") != u.get("team"):
			continue
		if not ids.is_empty() and not rules._pid_in_list(rules._unit_pid(member), ids, ctx.get("base", {})):
			continue
		if skill > 0 and not rules.passive_person_kf(member, skill):
			continue
		count += 1
	return count


static func _three_envoys(rules: Script, u: Dictionary, ctx: Dictionary) -> int:
	if int(ctx.get("zddh", -1)) != 14 or not rules._pid_in_list(rules._unit_pid(u), [173,174,175], ctx.get("base", {})):
		return 0
	return _formation_count(rules, u, ctx)


static func _monks_attack(rules: Script, a: Dictionary, d: Dictionary, ctx: Dictionary) -> int:
	if int(ctx.get("zddh", -1)) == 227 or int(ctx.get("skill_dict", {}).get("id", 0)) != 82 or not rules.is_enemy_hit(a, d, ctx) or not rules._pid_in_list(rules._unit_pid(a), [585,586,587], ctx.get("base", {})):
		return 0
	return _formation_count(rules, a, ctx, [585,586,587])


static func _monks_defense(rules: Script, a: Dictionary, d: Dictionary, ctx: Dictionary) -> int:
	if not rules.is_enemy_hit(a, d, ctx) or not rules.passive_person_kf(d, 82):
		return 0
	return _formation_count(rules, d, ctx, [], 82)


## 103440–103456、115299–115332：647/648/650/651按攻方阵营分别叠加。
static func monks_damage(rules: Script, a: Dictionary, d: Dictionary, value: float, ctx: Dictionary, early: bool) -> float:
	# 99454–99504、104893–104964：227或普通习武者在破防前，其他战斗三渡在破防后。
	var late := int(ctx.get("zddh", -1)) != 227 and bool(rules._pid_in_list(rules._unit_pid(d), [585,586,587], ctx.get("base", {})))
	if early == late:
		return value
	var count := _monks_defense(rules, a, d, ctx)
	return int(value * (0.85 if count == 2 else 0.7)) if count >= 2 else value


static func _beast_count(rules: Script, a: Dictionary, ctx: Dictionary) -> int:
	var count := 0
	for id in [647,648,650,651]:
		if _ally(rules, a, id, ctx):
			count += 1
	return count


## 99050–99060、99161–99187、99929–99940。
static func early_damage(rules: Script, a: Dictionary, d: Dictionary, value: float, ctx: Dictionary) -> float:
	var base: Dictionary = ctx.get("base", {})
	var aid: int = rules._unit_pid(a)
	# 98978–99004：太极剑魁按本次命中目标判一次，伤害与气攻共享结果。
	if taiji_swordmaster(rules, a, ctx):
		value = int(value * 1.2)
	# 101208–101225：南海神尼暴怒时独立增伤10%。
	if rules.match_id(aid, 579, base) and int(a.get("rage", 0)) >= 100:
		ctx["mingwang"] = true
		value = int(value * 1.1)
	if rules.match_id(aid, 100, base) and int(rules._raw_props(d).get("性别", d.get("sex", 0))) == 1:
		value = int(value * 1.2)
	if _ally(rules, a, 563, ctx):
		var own := 2 if rules.match_id(aid, 563, base) else 1
		# 原版执行式使用 justice(pid)，即使NPC也取当前线路数。
		value = _increase(value, _lines(ctx, "justice") * 0.01 * own)
	if rules.match_id(aid, 47, base) and rules.is_enemy_hit(a, d, ctx):
		var ailments := int(d.get("hurt_deg", 0)) + int(d.get("poison_deg", 0)) + int(d.get("ice_deg", 0)) + int(d.get("burn_deg", 0))
		value = _increase(value, ailments / 300.0)
	if rules.match_id(aid, 5, base):
		value = int(value * 1.2)
	# 101464–101474：只对摧心掌按该目标已有的摧心层数增伤。
	if rules.match_id(aid, 24, base) and int(ctx.get("skill_dict", {}).get("id", 0)) == 181:
		value = _increase(value, 0.05 * clampi(int(d.get("cxcs", 0)), 0, 5))
	if bool(ctx.get("att_special_pre", {}).get("hdwz", false)) and rules.is_enemy_hit(a, d, ctx):
		value += 50
	# 99374–99452：仅战14；人数包含阵营内所有存活单位。
	var envoys_a := _three_envoys(rules, a, ctx)
	var envoys_d := _three_envoys(rules, d, ctx)
	if envoys_a in [2,3]:
		value = int(value * (1.2 if envoys_a == 2 else 1.5))
	if envoys_d in [2,3]:
		value = int(value * (0.8 if envoys_d == 2 else 0.5))
	return value


static func _paired_multiplier(rules: Script, a: Dictionary, value: float, ctx: Dictionary) -> float:
	var base: Dictionary = ctx.get("base", {})
	var aid: int = rules._unit_pid(a)
	# 101624–101631：气势值为个人觉醒，上限100。
	if rules.match_id_awakened(aid, 567, 1, base, rules._personal_awakening(a)):
		value = _increase(value, 0.003 * clampi(rules._personal_awakening(a), 0, 100))
	# 102440–102462、137831–137853：以本段命中区域中的敌方人数计数。
	if rules.match_id(aid, 594, base) and int(ctx.get("skill_dict", {}).get("id", 0)) == 78:
		value = _increase(value, 0.05 * clampi(int(ctx.get("enemy_hit_count", 1)), 0, 10))
	return value


## 125495–125517、128166–128239：同武功天外合击与正反两仪分别产生效果。
static func liangyi_segment(rules: Script, a: Dictionary, sid: int, base: Dictionary, opts: Dictionary) -> Dictionary:
	var result := {"ang_add": 0, "lyhj": false, "events": []}
	if sid not in [37,60]:
		return result
	var pid: int = rules._unit_pid(a)
	var selected := bool(rules._pid_in_list(pid, [7,166] if sid == 37 else [107,108], base))
	if selected and bool(opts.get("twhj", false)):
		result.ang_add += 600
		result.lyhj = true
		result.events.append("两仪合击")
	if bool(opts.get("wgzh", false)):
		if selected:
			result.ang_add += 1200
			a["zfly"] = 2
			result.events.append("正反两仪")
		elif not rules._pid_in_list(pid, [7,166,107,108], base):
			a["lyht"] = 2
		var partner: Dictionary = opts.get("combo_partner", {})
		if not partner.is_empty():
			if rules._pid_in_list(rules._unit_pid(partner), [7,166,107,108], base):
				partner["zfly"] = maxi(int(partner.get("zfly", 0)), 1)
			else:
				partner["lyht"] = maxi(int(partner.get("lyht", 0)), 1)
	return result


## 102558–102585：正反两仪状态本身也参与攻击后续乘区。
static func liangyi_damage(a: Dictionary, d: Dictionary, value: float, ctx: Dictionary) -> float:
	if int(a.get("zfly", 0)) > 0:
		value = _increase(value, int(a.zfly) * 0.1)
	if bool(ctx.get("att_special_pre", {}).get("lyhj", false)):
		value = _increase(value, 0.1)
	if int(d.get("zfly", 0)) > 0:
		var rep := int(ctx.get("reputation_625", ctx.get("base", {}).get("人物625声望", ctx.get("base", {}).get("声望625", 0))))
		value -= int(value * (0.1 if rep == 10 else 0.2))
	return value


## 102859–102869、105174–105199。
## 104128–104174：NGJL96才触发罗汉伏魔。按实际消耗内力、当前内力和人物38增幅。
static func luohan_multiplier(rules: Script, a: Dictionary, ctx: Dictionary) -> float:
	var base: Dictionary = ctx.get("base", {})
	var special: Dictionary = ctx.get("att_special_pre", {})
	if int(special.get("ngjl", special.get("luohan_inner_skill", 0))) != 96:
		return 1.0
	var skill: Dictionary = ctx.get("skill_dict", {})
	var cost: int = rules.mp_cost_of(skill, rules._unit_pid(a), base)
	if int(skill.get("id",0)) == 65 and rules.match_id(rules._unit_pid(a),400,base):
		cost *= 2
	if int(base.get("NetBattle", 0)) == 1 and int(base.get("BossRush", 0)) == 0:
		cost = mini(60, cost)
	return (1.0 + (float(a.get("mp", 0)) / 5000.0) * (float(cost) / 200.0)) * (1.1 if rules.match_id(rules._unit_pid(a),38,base) else 1.0)


static func late_damage(rules: Script, a: Dictionary, d: Dictionary, value: float, ctx: Dictionary) -> float:
	value = _paired_multiplier(rules, a, value, ctx)
	var luohan := luohan_multiplier(rules, a, ctx)
	if luohan != 1.0:
		value = int(value * luohan)
	value = liangyi_damage(a, d, value, ctx)
	var base: Dictionary = ctx.get("base", {})
	var aid: int = rules._unit_pid(a)
	var did: int = rules._unit_pid(d)
	# 105115–105172：裘千仞正邪分支，NPC默认处于残忍嗜杀。
	if rules.match_id(aid, 67, base):
		var party := bool(a.get("is_party", false))
		var lines := _lines(ctx, "evil") - _lines(ctx, "justice")
		if (not party or lines >= 3) and int(d.get("hurt_deg", 0)) > 0:
			value = _increase(value, 0.003 * int(d.hurt_deg))
			ctx["qiu_injury_event"] = "残忍嗜杀"
		elif party and lines <= -3 and int(a.get("hurt_deg", 0)) > 0:
			value = _increase(value, 0.003 * int(a.hurt_deg))
			ctx["qiu_injury_event"] = "立地成佛"
	if huangyao_relationship(rules, a, d, ctx):
		value = int(value * 1.2)
	# 105090–105113：王处一的玉衡星独立按命中目标判定。
	if rules.match_id(aid, 126, base) and int(ctx.get("skill_dict", {}).get("id", 0)) == 39 and rules.passive_jlsd(a, 10, 60, base, int(ctx.get("yuheng_roll100", -1))):
		value = int(value * 1.15)
	# 108009–108038：周伯通的四态伤害倍率。
	if rules.match_id(aid, 64, base):
		match int(ctx.get("att_special_pre", {}).get("wtkm", a.get("wtkm", 0))):
			1: value = int(value * 0.7)
			2: value = int(value * 1.5)
			4: value = int(value * 1.2)
	if rules.match_id(aid, 129, base) and int(ctx.get("skill_dict", {}).get("id", 0)) in BEIDOU_SKILLS and int(a.get("bdqx", 0)) in [5,8]:
		value = int(value * 1.15)
	if rules.match_id(aid, 649, base) or int(ctx.get("skill_dict", {}).get("id", 0)) == 65:
		value += int(ctx.get("att_special_pre", {}).get("inner_force_damage", 0))
	value = _increase(value, _junzi_ratio(rules, a, ctx))
	value = _couple_adjust(rules, a, d, value, ctx)
	if rules.match_id(aid, 5, base) and int(a.get("tj_charge", 0)) > 0 and int(a.get("time_add", 0)) < int(d.get("time_add", 0)):
		value = _increase(value, 0.2)
	if rules.match_id(aid, 604, base):
		value = _increase(value, 0.02 * clampi(int(a.get("killadd_ab", 0)), 0, 15))
	if rules.match_id(aid, 55, base) and int(ctx.get("skill_dict", {}).get("id", 0)) == 171:
		value = _increase(value, 0.2 * (clampi(int(ctx.get("enemy_hit_count", 1)), 1, 10) - 1))
	if rules.match_id(aid, 37, base) and rules.match_zj(aid, base) and rules.passive_curr_ng(a, 94, base) and int(a.get("revive_count", 0)) > 0:
		value = int(value * 1.2)
	if rules.match_id(did, 37, base) and rules.match_zj(did, base) and rules.passive_curr_ng(d, 94, base) and int(d.get("revive_count", 0)) > 0:
		value = int(value * 0.8)
	for i in range(_beast_count(rules, a, ctx)):
		if int(rules._raw_props(d).get("性别", d.get("sex", 0))) == 3:
			value = int(value * 0.9)
		if int(rules._raw_props(a).get("性别", a.get("sex", 0))) == 3:
			value = int(value * 1.1)
	var max_hp := maxf(1.0, a.get("max_hp", 1))
	var hp_ratio := float(a.get("hp", 0)) / max_hp
	if rules.match_id(aid, 50, base) and bool(a.get("is_party", false)):
		value = int(value * (1.3 if hp_ratio < 0.25 else (1.2 if hp_ratio < 0.5 else (1.1 if hp_ratio < 0.8 else 1.0))))
	if rules.match_id(aid, 669, base):
		var low_hp_steps := maxi(0, int((max_hp / 2.0 - float(a.get("hp", 0))) / (max_hp / 10.0)))
		value = _increase(value, 0.1 * low_hp_steps)
	if rules.match_id(aid, 629, base) and rules.match_id(did, 9, base):
		value = int(value * 1.2)
	if rules.match_id(aid, 574, base) and int(rules._raw_props(a).get("资质", 50)) < int(rules._raw_props(d).get("资质", 50)):
		value = int(value * 1.2)
	# 102178–102199 丁敏君的网络守方判定，截去的是减量的小数。
	if rules.ding_minjun_guard(a, d, ctx):
		value -= int(value * 0.2)
	if rules.match_id(aid, 169, base) and int(a.get("rage", 0)) >= 100:
		value = int(value * 1.5)
	var monks_a := _monks_attack(rules, a, d, ctx)
	if monks_a >= 2:
		value = int(value * (1.15 if monks_a == 2 else 1.3))
	value = monks_damage(rules, a, d, value, ctx, false)
	# 102621–102638。觉醒一的增伤独立于对张无忌的加成，分两次取整。
	if rules.match_id(aid, 629, base) and rules._personal_awakening(a) == 1:
		value = int(value * 1.2)
	if rules.match_id(aid, 9, base) and rules.match_id(did, 629, base) and rules._personal_awakening(d) == 1:
		value = int(value * 0.8)
	if rules.match_id(aid, 98, base) and bool(ctx.get("att_special_pre", {}).get("egmy", false)):
		value = _increase(value, _lines(ctx, "evil") * 0.03)
	if rules.match_id(aid, 638, base) and int(a.get("poison_deg", 0)) > 6 and rules.is_enemy_hit(a, d, ctx):
		value = _increase(value, 0.0015 * int(a.poison_deg))
	return value


static func qi(rules: Script, a: Dictionary, d: Dictionary, value: float, ctx: Dictionary) -> float:
	value = _paired_multiplier(rules, a, value, ctx)
	var luohan := luohan_multiplier(rules, a, ctx)
	if luohan != 1.0:
		value = int(value * luohan)
	var base: Dictionary = ctx.get("base", {})
	var aid: int = rules._unit_pid(a)
	if taiji_swordmaster(rules, a, ctx):
		value = int(value * 1.2)
	if huangyao_relationship(rules, a, d, ctx):
		value = int(value * 1.2)
	if rules.match_id(aid, 64, base):
		match int(ctx.get("att_special_pre", {}).get("wtkm", a.get("wtkm", 0))):
			2: value = int(value * 0.5)
			4: value = int(value * 1.2)
	value = _increase(value, _junzi_ratio(rules, a, ctx))
	value = _couple_adjust(rules, a, d, value, ctx)
	if int(rules._raw_props(a).get("性别", a.get("sex", 0))) == 3:
		for i in range(_beast_count(rules, a, ctx)):
			value = int(value * 1.1)
	if rules.match_id(aid, 574, base) and int(rules._raw_props(a).get("资质", 50)) < int(rules._raw_props(d).get("资质", 50)):
		value = int(value * 1.2)
	var envoys_a := _three_envoys(rules, a, ctx)
	if envoys_a in [2,3]:
		value += 1000 * (envoys_a - 1)
	var monks_a := _monks_attack(rules, a, d, ctx)
	if monks_a >= 2:
		value += 500 if monks_a == 2 else 1000
	if rules.match_id(aid, 50, base) and rules._roll10(ctx.get("xiaofeng_roll10", -1)) < 5:
		value += 2000
	if rules.match_id(aid, 44, base) and bool(ctx.get("att_special_pre", {}).get("xses", false)):
		value += _lines(ctx, "evil") * 100
	if rules.match_id(aid, 638, base) and int(a.get("poison_deg", 0)) > 6 and rules.is_enemy_hit(a, d, ctx):
		value = _increase(value, 0.0015 * int(a.poison_deg))
	# 108722–108727：苗若兰在受击方阵营时降低所受杀气。
	if _ally(rules, d, 565, ctx):
		value = int(value * 0.75)
	# 108729–108748：ZFLY==2无条件减35%杀气，其他两仪护体50%几率减25%。
	if int(d.get("zfly", 0)) == 2:
		value = int(value * 0.65)
	elif int(d.get("lyht", 0)) > 0 and rules._roll10(ctx.get("liangyi_guard_roll10", -1)) < 6:
		value = int(value * 0.75)
	return value


## 98978–99004：概率和暴怒门槛由同一目标的伤害、杀气计算共用。
static func taiji_swordmaster(rules: Script, a: Dictionary, ctx: Dictionary) -> bool:
	if not rules.match_id(rules._unit_pid(a), 675, ctx.get("base", {})) or int(ctx.get("skill_dict", {}).get("id", 0)) != 46:
		return false
	if not ctx.has("taiji_swordmaster_hit"):
		ctx["taiji_swordmaster_hit"] = int(a.get("rage", 0)) >= 100 or rules.passive_jlsd(a, 0, 60, ctx.get("base", {}), int(ctx.get("taiji_swordmaster_roll100", -1)))
	return bool(ctx.taiji_swordmaster_hit)


## 110159–110190：苏星河觉醒1、童姥觉醒个位1，均为独立强制上毒。
static func xiaoyao_poison(rules: Script, a: Dictionary, d: Dictionary, ctx: Dictionary) -> int:
	var pid: int = rules._unit_pid(a)
	var base: Dictionary = ctx.get("base", {})
	var awake: int = rules._personal_awakening(a)
	var eligible := bool(rules.match_id_awakened(pid, 115, 1, base, awake)) or (bool(rules.match_id(pid, 117, base)) and awake % 10 == 1)
	if not eligible or not rules.is_enemy_hit(a, d, ctx) or not rules.passive_jlsd(a, 10, 40, base, int(ctx.get("xiaoyao_poison_roll100", -1))):
		return 0
	return 20 + clampi(int(ctx.get("xiaoyao_poison_rnd21", rules.rnd(21))), 0, 20)


## 108908–108958：致死慈悲刀在大慈时留1生命，烈火天气及大悲例外。
static func daci_after_damage(rules: Script, a: Dictionary, remaining: int, sid: int, base: Dictionary, weather: int) -> int:
	if sid != 57 or remaining > 0 or not rules.match_id(rules._unit_pid(a), 579, base):
		return maxi(0, remaining)
	a["cbbs"] = 1
	if int(a.get("dbzt", 0)) <= 0 and weather not in [1,5,6,7]:
		return 1
	return maxi(0, remaining)


## 136833–136839：整个攻击序列结束后才切换状态，致死伤害不会使本段后续目标立即受大悲。
static func daci_finish_attack(a: Dictionary) -> bool:
	if int(a.get("cbbs", 0)) != 1:
		return false
	a.erase("cbbs")
	a["dbzt"] = 2
	return true


## 160729–160734：每次完整行动结束减一层，大悲持续到下一次行动结束。
static func daci_end_action(a: Dictionary) -> void:
	var remaining := int(a.get("dbzt", 0)) - 1
	if remaining > 0:
		a["dbzt"] = remaining
	else:
		a.erase("dbzt")


static func qi_defense(rules: Script, a: Dictionary, d: Dictionary, value: float, ctx: Dictionary) -> float:
	if int(rules._raw_props(d).get("性别", d.get("sex", 0))) == 3:
		for i in range(_beast_count(rules, a, ctx)):
			value = int(value * 1.1)
	var envoys_d := _three_envoys(rules, d, ctx)
	if envoys_d in [2,3]:
		value += 1000 * (envoys_d - 1)
	var monks_d := _monks_defense(rules, a, d, ctx)
	if monks_d >= 2:
		value += 500 if monks_d == 2 else 1000
	return value


static func qixian(rules: Script, a: Dictionary, units: Array, base: Dictionary, opts: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not rules.match_id(rules._unit_pid(a), 34, base) or int(rules._raw_props(a).get("六如觉醒", 0)) <= 0:
		return events
	# RogueID(pid, 7, 2) targets out-of-party actors (53897–53966).
	if not bool(a.get("is_party", a.get("team") == "ally")) \
			and (int(base.get("模式", 0)) >= 2 or int(base.get("BossRush", 0)) != 0) and 7 in base.get("Rogue效果", []):
		return events
	if rules._roll10(opts.get("qixian_roll10", -1)) >= 7:
		return events
	for d in units:
		if not d is Dictionary or not bool(d.get("alive", true)) or d.get("team") == a.get("team"):
			continue
		var offset: Vector2i = d.get("cell", Vector2i.ZERO) - a.get("cell", Vector2i.ZERO)
		var distance := absi(offset.x) + absi(offset.y)
		if distance >= 15:
			continue
		var amount := (50 - maxi(0, distance - 5) * 5) * clampi(int(rules._raw_props(d).get("血量翻倍", 1)), 1, 2)
		var old := int(d.get("hp", 0))
		d["hp"] = maxi(0, old - amount)
		events.append({"target": d, "damage": old - int(d.hp)})
	return events


# Lua 126967–127200。主运有独立入口，主运吸星可覆盖北冥，丁春秋可保留两路效果。
static func _drain_segment(rules: Script, a: Dictionary, base: Dictionary, opts: Dictionary, effects: Dictionary) -> void:
	var pid: int = rules._unit_pid(a)
	var ding: bool = rules.match_id(pid, 46, base)
	var poison_master: bool = rules.match_bz(pid, 9, base)
	var growth: Array[int] = []
	var mode := 0
	if (rules.passive_person_kf(a, 85) and rules.passive_jlsd(a, 20, 50, base, int(opts.get("bm_roll100", -1)))) \
			or ((rules.passive_curr_ng(a, 85, base) or rules.match_id(pid, 116, base)) and (rules.passive_jlsd(a, 30, 60, base, int(opts.get("bm_curr_roll100", -1))) \
			or (rules.passive_true_nl(a, 2, base) and rules.passive_person_kf(a, 108) and rules.passive_jlsd(a, 45, 75, base, int(opts.get("bm_yj_roll100", -1)))))):
		mode = 1
		growth.append(85)
		effects.events.append("北冥神功")
	if (rules.passive_person_kf(a, 88) and rules.passive_jlsd(a, 20, 50, base, int(opts.get("xx_roll100", -1))) and mode == 0) \
			or (rules.passive_curr_ng(a, 88, base) and rules.passive_jlsd(a, 30, 55, base, int(opts.get("xx_curr_roll100", -1)))):
		mode = 2
		growth.append(88)
		effects.events.append("吸星大法")
	if (rules.passive_person_kf(a, 87) and (mode == 0 or ding) and rules.passive_jlsd(a, 20, 50, base, int(opts.get("zjhg_roll100", -1)))) \
			or (rules.passive_curr_ng(a, 87, base) and rules.passive_jlsd(a, 30, 55, base, int(opts.get("zjhg_curr_roll100", -1)))) \
			or (poison_master and rules._roll10(opts.get("hg_roll10", -1)) < 5 and rules._personal_awakening(a) == 1):
		if ding or poison_master:
			effects.zjhg = true
		else:
			mode = 3
		growth.append(87)
		effects.events.append("神木王鼎·化功大法" if ding else "化功大法")
	effects["bmxh"] = mode
	effects["drain_growth"] = growth


static func drain_mastery(rules: Script, a: Dictionary, effects: Dictionary, context: Variant) -> void:
	if context != null and int(context.base.get("NetBattle", 0)) != 0:
		return
	var props: Dictionary = rules._raw_props(a)
	for sid in effects.get("drain_growth", []):
		var cap := 991 if sid == 87 and context != null and context.get_d(35, 0, 5) != 6362 else 990
		for slot in range(1, 13):
			if int(props.get("武功%d" % slot, 0)) != sid:
				continue
			var key := "武功等级%d" % slot
			var val := mini(cap, int(props.get(key, 0)) + 15)
			props[key] = val
			if int(a.get("skill_slot", 0)) == slot:
				a["skill_raw_level"] = val
				a["skill_level"] = rules.skill_level_of(val)
			for entry in a.get("skills_list", []):
				if int(entry.get("slot", 0)) == slot:
					entry["raw_level"] = val
					entry["level"] = rules.skill_level_of(val)
			if context != null and bool(a.get("is_party", false)):
				context.set_attrib(rules._unit_pid(a), key, val)
			break


# Lua 114854–115034。吸内先算，化功基于扣减后的内力，149主运易筋只挡吸内、吸体。
static func drain_on_hit(rules: Script, a: Dictionary, d: Dictionary, damage: int, ctx: Dictionary) -> Dictionary:
	var effects: Dictionary = ctx.get("att_special_pre", {})
	var mode := int(effects.get("bmxh", 0))
	var hg := mode == 3 or bool(effects.get("zjhg", false))
	if (mode == 0 and not hg) or damage <= 0 or not rules.is_enemy_hit(a, d, ctx):
		return {}
	var base: Dictionary = ctx.get("base", {})
	var id: int = rules._unit_pid(a)
	var immune: bool = rules.match_id(rules._unit_pid(d), 149, base) and rules.passive_curr_ng(d, 108, base)
	var factor: float = rules.passive_xnjm(d)
	var mp := int(d.get("mp", 0))
	var before := int(a.get("mp", 0))
	var sta := int(d.get("stamina", 0))
	var poison := int(d.get("poison_deg", 0))
	if mode in [1, 2] and not immune:
		var amount := int(mini(300, int(mp / 15.0 + 10)) * factor)
		d["mp"] = maxi(0, mp - amount)
		var old_max := int(a.get("mp_max", before))
		a["mp"] = mini(old_max, before + amount)
		var cap: int = rules.get_attrib_max_limit(rules._unit_person_dict(a), "内力最大值", id, 0, base)
		a["mp_max"] = mini(cap, old_max + 3 * int(amount * 2.0 / 3.0 + 20))
	if hg:
		var now := int(d.get("mp", 0))
		var amount := clampi(int(now / 20.0 + 2), 100, 300)
		if rules.passive_curr_ng(a, 87, base) and int(rules._raw_props(a).get("辅助装备", a.get("aux", 0))) == 323:
			amount = int(amount * 1.3)
		d["mp"] = maxi(0, now - int(amount * factor))
		d["poison_deg"] = mini(100, poison + 16 + (int(ctx.hg_rnd5) if ctx.has("hg_rnd5") else rules.rnd(5)))
	if mode == 2 and not immune:
		var times := 2 if rules.match_id(id, 26, base) or rules.match_id(id, 73, base) else 1
		var loss: int = 2 + (int(ctx.xx_rnd3) if ctx.has("xx_rnd3") else rules.rnd(3))
		var gain := 1 + (int(ctx.xx_roll2) if ctx.has("xx_roll2") else randi_range(1, 2))
		d["stamina"] = maxi(0, sta - loss * times)
		a["stamina"] = mini(100, int(a.get("stamina", 0)) + gain * times)
	return {"gain":int(a.get("mp", 0)) - before, "loss":mp - int(d.get("mp", 0)), "stamina":sta - int(d.get("stamina", 0)), "poison":int(d.get("poison_deg", 0)) - poison}

## 126094–126138、128272–128283、128338–128369 的每段判定。
static func segment(rules: Script, a: Dictionary, base: Dictionary, opts: Dictionary) -> Dictionary:
	var id: int = rules._unit_pid(a)
	var effects := {"egmy": false, "xses": false, "cbwh": false, "sjsk": 0, "zjhg": false, "kuihua_seal_ang": 0, "events": []}
	# 133485–133503：霍都需特效文字1尚未占用，按段六成暗箭。
	if rules.match_id(id, 84, base) and String(a.get("effect_text1", "")).is_empty() and rules._roll10(opts.get("hdwz_roll10", -1)) < 7:
		effects["hdwz"] = true
		effects.events.append("暗箭·扇中钉")
	_drain_segment(rules, a, base, opts, effects)
	# 131735–131746：东方不败独立六成追加1200气攻。
	if rules.match_id(id, 27, base) and rules._roll10(opts.get("kuihua_seal_roll10", -1)) < 7:
		effects.kuihua_seal_ang = 1200
		effects.events.append("葵花点穴手")
	if bool(a.get("is_party", false)) and int(opts.get("evil", base.get("邪线数量", 0))) > 0:
		if rules.match_id(id, 98, base) and rules.passive_jlsd(a, 10, 70, base, int(opts.get("egmy_roll100", -1))):
			effects.egmy = true
			effects.events.append("恶贯满盈")
		if rules.match_id(id, 44, base) and rules.passive_jlsd(a, 10, 70, base, int(opts.get("xses_roll100", -1))):
			effects.xses = true
			effects.events.append("凶神恶煞加力")
	# Lua 128248–128270：同段共用一次太玄之重，斗转不发动。
	if not bool(opts.get("dzxy", false)) and (rules.passive_curr_ng(a, 102, base) or (rules.match_id(id, 680, base) and rules.passive_person_kf(a, 102))):
		if rules._war_jl_tssz_25(25, 75, a, base, opts, "txzz_roll100", false):
			effects["txzz"] = true
			effects.events.append("太玄之重")
	if rules.match_id(id, 579, base) and rules.passive_jlsd(a, 0, 50, base, int(opts.get("cbwh_roll100", -1))):
		effects.cbwh = true
		effects.events.append("慈悲为怀")
	if rules.match_id(id, 70, base) and not bool(opts.get("dzxy", false)):
		if int(a.get("rage", 0)) >= 100:
			effects.sjsk = 2
			effects.events.append("一空到底")
		elif rules._roll10(opts.get("sjsk_roll10", -1)) < 5:
			effects.sjsk = 1
			effects.events.append("色即是空")
	return effects


## 99708–99726：暗箭加50伤害（early_damage），逐敌方目标强制毒11–16点。
static func hooded_dart_poison(rules: Script, a: Dictionary, d: Dictionary, ctx: Dictionary) -> int:
	if bool(ctx.get("att_special_pre", {}).get("hdwz", false)) and rules.is_enemy_hit(a, d, ctx):
		return 10 + clampi(int(ctx.get("hdwz_roll6", randi_range(1, 6))), 1, 6)
	return 0


## 102154–102163。黄药师检测五类在场加成的并集，与实际加成共用名单和例外。
static func huangyao_relationship(rules: Script, a: Dictionary, d: Dictionary, ctx: Dictionary) -> bool:
	var base: Dictionary = ctx.get("base", {})
	if not rules.match_id(rules._unit_pid(a), 176, base):
		return false
	for kind in rules.COMPANIONS:
		if rules.companion_bonus(rules._unit_pid(d), ctx.get("units", []), kind, base, int(ctx.get("zddh", 0))) > 0:
			return true
	return false


## 110675–110698：程英的玉箫剑法逐目标扣内，与抗毒、气防无关。
static func jade_flute_drain(rules: Script, a: Dictionary, d: Dictionary, ctx: Dictionary) -> int:
	if not rules.match_id(rules._unit_pid(a), 63, ctx.get("base", {})) or int(ctx.get("skill_dict", {}).get("id", 0)) != 38 or not rules.is_enemy_hit(a, d, ctx):
		return 0
	var old := int(d.get("mp", 0))
	d["mp"] = maxi(0, old - 350 - clampi(int(ctx.get("jade_flute_roll10", rules.rnd(10))), 0, 9))
	return old - int(d.mp)


## 131821–131970：鸠摩智火焰刀必具资格；队友刀系数/10+10、NPC固定30，暴怒翻倍。
static func fire_blade(rules: Script, a: Dictionary, sid: int, base: Dictionary, opts: Dictionary) -> Dictionary:
	var result := {"triggered": false, "ang_add": 0, "events": []}
	if sid != 66 or not rules.match_id(rules._unit_pid(a), 103, base):
		return result
	var party := bool(a.get("is_party", false))
	var chance := int(rules.true_sd(a, base) / 10.0) + 10 if party else 30
	if int(a.get("rage", 0)) >= 100:
		chance *= 2
	var advanced: bool = rules.passive_jlsd(a, 0, chance, base, int(opts.get("fire_blade_roll100", -1)))
	var common: bool = rules.passive_jlsd(a, 0, 15, base, int(opts.get("fire_blade_common_roll100", -1)))
	if advanced or common:
		result.triggered = true
		result.ang_add = 1300
		result.events.append("红莲业火·烈火焚城")
	return result


## 138549–138598：全场存活敌人，主角队伍固定内伤10，NPC 21–25；免灼烧/至尊免疫。
static func fire_blade_injury(rules: Script, a: Dictionary, units: Array, opts: Dictionary = {}) -> Array[Dictionary]:
	var affected: Array[Dictionary] = []
	for unit in units:
		if not bool(unit.get("alive", false)) or unit.get("team") == a.get("team") or rules._unit_flag(unit, "MYZS") or rules._unit_flag(unit, "ZMSZ"):
			continue
		var amount := 10 if bool(a.get("is_party", false)) else 20 + clampi(int(opts.get("fire_blade_roll5", randi_range(1, 5))), 1, 5)
		var old := int(unit.get("hurt_deg", 0))
		unit["hurt_deg"] = mini(100, old + amount)
		if int(unit.hurt_deg) > old:
			affected.append({"unit": unit, "amount": int(unit.hurt_deg) - old})
	return affected


## 126788–126807：阿青每段独立概率加一击，本回合最多min(书数/3,3)。
static func aqing_extra(rules: Script, a: Dictionary, base: Dictionary, opts: Dictionary) -> bool:
	if not rules.match_id(rules._unit_pid(a), 624, base):
		return false
	var books := int(base.get("天书数量", 0))
	var maximum := clampi(int(books / 3.0), 0, 3)
	if int(a.get("aqrl", 0)) >= maximum:
		return false
	var experience := clampi(int(int(rules._raw_props(a).get("实战", 0)) / 20.0), 0, 35)
	if not rules.passive_jlsd(a, 0, experience + books, base, int(opts.get("aqrl_roll100", -1))):
		return false
	a["aqrl"] = int(a.get("aqrl", 0)) + 1
	return true


## 161102–161175、161295–161300：仅有进趋如风的阿青在行动后取得一次移动权。
static func aqing_take_move(rules: Script, a: Dictionary, base: Dictionary) -> bool:
	var allowed := bool(rules.match_id(rules._unit_pid(a), 624, base)) and int(a.get("aqrl", 0)) > 0 and bool(a.get("alive", false))
	a.erase("aqrl")
	return allowed


## 161261–161300：长驱直入将自己置1005，其他所有单位扣10并限制至995。
static func aqing_kill_finish(rules: Script, a: Dictionary, units: Array, base: Dictionary) -> bool:
	if not rules.match_id(rules._unit_pid(a), 624, base) or not bool(a.get("cqzr", false)):
		return false
	a.erase("cqzr")
	if not bool(a.get("alive", false)):
		return false
	var enemy_alive := false
	for unit in units:
		if bool(unit.get("alive", false)) and unit.get("team") != a.get("team"):
			enemy_alive = true
			break
	if not enemy_alive:
		return false
	for unit in units:
		if not is_same(unit, a):
			unit["atb"] = minf(995.0, float(unit.get("atb", 0.0)) - 10.0)
	a["atb"] = 1005.0
	return true


## 111753–111792：同一化功出招，对没有主运内功的敌人改为三笑逍遥散。
static func sanxiao(rules: Script, a: Dictionary, d: Dictionary, value: float, ctx: Dictionary) -> Dictionary:
	var base: Dictionary = ctx.get("base", {})
	var result := {"hurt": value, "poison": 0}
	if value <= 30.0 or not rules.match_id(rules._unit_pid(a), 46, base) or not rules.is_enemy_hit(a, d, ctx):
		return result
	if not bool(ctx.get("att_special_pre", {}).get("zjhg", false)):
		return result
	var main_ng := int(rules._raw_props(d).get("主运内功", d.get("curr_ng", 0)))
	if main_ng != 0:
		if bool(ctx.get("commit_hit", false)):
			if not d.has("tyjl"):
				d["tyjl"] = main_ng
			d["tyzt"] = 50
			d["curr_ng"] = 0
			var props: Dictionary = rules._raw_props(d)
			props["主运内功"] = 0
			result["inner_stopped"] = true
		return result
	result.hurt = float(int(value * 1.2))
	result.poison = 8 + clampi(int(ctx.get("sanxiao_roll7", randi_range(1, 7))), 1, 7)
	return result


## 113396–113401、113458–113496、113833–113852。
static func rage_after(rules: Script, a: Dictionary, d: Dictionary, old: int, gain: int, ctx: Dictionary) -> int:
	var base: Dictionary = ctx.get("base", {})
	# 113411–113426：任一方为冰心中的小龙女，该次受击不增加怒气。
	if (rules.match_id(rules._unit_pid(a), 59, base) and int(a.get("lnbx", 0)) > 0) or (rules.match_id(rules._unit_pid(d), 59, base) and int(d.get("lnbx", 0)) > 0):
		gain = 0
	var effects: Dictionary = ctx.get("att_special_pre", {})
	var sjsk := maxi(int(effects.get("sjsk", 0)), int(a.get("sjsk", 0)))
	var aid: int = rules._unit_pid(a)
	var did: int = rules._unit_pid(d)
	if rules.match_id(aid,188,base) and int(d.get("nqbz",0)) > 0 and did in a.get("pczt",[]):
		return 0
	if rules.match_id(did, 70, base) and rules._roll10(ctx.get("kongjishi_roll10", -1)) < 5:
		gain = int(gain * 1.5)
	if rules.match_id(did, 48, base) and rules.match_id(aid, 50, base):
		gain *= 2
	if rules.match_id(did, 48, base) and rules.match_id(aid, 47, base):
		gain = 0
	# 113393–113502：傲世狂刀等在112判定之前禁止涨怒。后续扣怒独立结算。
	var blade := int(a.get("askd", 0)) == 1
	if blade or bool(effects.get("cbwh", false)) or rules.match_id(aid, 670, base):
		gain = 0
	var forced_gain: bool = rules.match_id(did,112,base) or int(d.get("tmp200", d.get("hmg_charge",0))) > 1000
	var music := int(a.get("qqsh1", 0))
	if not forced_gain and (sjsk > 0 or music > 0 or bool(effects.get("txzz", false)) \
			or bool(ctx.get("dzxy", false)) or bool(ctx.get("ldjx", false)) or bool(a.get("tsfj", false))):
		gain = 0
	# Lua 113737–113756：满怒另掷一次，112 免疫。
	if bool(effects.get("txzz", false)) and old + gain >= 100 and not rules.match_id(did, 112, base):
		if rules._war_jl_tssz_25(25, 75, a, base, ctx, "txzz_break_roll100", false):
			ctx["txzz_break"] = true
			gain = 80 - old
	var value := clampi(old + gain, 0, 100)
	var enemy: bool = rules.is_enemy_hit(a, d, ctx)
	# 113758–113784。双方已暴怒且未进入大悲状态时，另将敌人旧怒气改为80。
	if bool(effects.get("cbwh", false)) and value == 100 and int(a.get("rage", 0)) == 100 \
			and int(a.get("dbzt", 0)) == 0 and enemy:
		ctx["mingwang_rage"] = true
		value = 80
	# 113786–113853：依次处理如意、菩提清心、傲世狂刀、心如止水。
	if int(ctx.get("ryzs", a.get("ryzs", 0))) == 3 and enemy:
		value = maxi(0, value - 20)
	if music == 2:
		value = int(value / 2)
	if blade and enemy:
		value = int(value / 2)
	if sjsk == 2 and enemy and not rules.match_id(did, 112, base):
		value = clampi(value - 20, 0, 80)
	return value


## 105200–105212、136161–136181：逐目标传毒，出招段完毕才清空自身毒。
static func transfer_poison(rules: Script, a: Dictionary, d: Dictionary, ctx: Dictionary) -> int:
	if int(ctx.get("skill_dict", {}).get("id", 0)) != 146 or not rules.match_id(rules._unit_pid(a), 638, ctx.get("base", {})) or not rules.is_enemy_hit(a, d, ctx):
		return 0
	var poison := int(a.get("poison_deg", 0))
	if poison <= 6:
		return 0
	var old := int(d.get("poison_deg", 0))
	d["poison_deg"] = mini(100, old + poison)
	a["_attack_poison_transfer"] = true
	return int(d.poison_deg) - old


static func finish_segment(a: Dictionary) -> void:
	if bool(a.get("_attack_poison_transfer", false)):
		a["poison_deg"] = 0
		a.erase("_attack_poison_transfer")
	if a.has("wyxleech"):
		a["hp"] = mini(int(a.get("max_hp", 0)), int(a.get("hp", 0)) + int(a.wyxleech))
		a.erase("wyxleech")


## 110505–110516、136231–136249：出招段内吸血累积8%，最大99点。
static func leech(rules: Script, a: Dictionary, d: Dictionary, hurt: int, ctx: Dictionary) -> void:
	if rules.match_id(rules._unit_pid(a), 14, ctx.get("base", {})) and rules.is_enemy_hit(a, d, ctx):
		a["wyxleech"] = mini(99, int(int(a.get("wyxleech", 0)) + hurt * 0.08))


static func youtanzhi_extra_ice(rules: Script, a: Dictionary, d: Dictionary, cap: int, opts: Dictionary) -> int:
	var base: Dictionary = opts.get("base", {})
	if not rules.match_id_awakened(rules._unit_pid(d), 48, 1, base, rules._personal_awakening(d)) or not rules.is_enemy_hit(a,d,opts):
		return 0
	if int(opts.get("wxiz", a.get("wxiz", 0))) == 3 or int(a.get("zswg", 0)) != 0 or not rules.passive_jlsd(d,10,40,base,int(opts.get("youtanzhi_ice_roll100", -1))):
		return 0
	var old := int(d.get("ice_deg", 0))
	d["ice_deg"] = mini(cap, old + 15)
	return int(d.ice_deg) - old
