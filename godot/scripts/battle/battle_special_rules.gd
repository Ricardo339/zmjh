class_name BattleSpecialRules
extends RefCounted
## 原版特殊剧情战规则引擎（CC.SpecialWar / 固定 Boss BGM / WAR.ZDDH 开战·回合·胜负条件）。
## 权威数据来源：res://assets/content/war_special_rules.json（提取自 dream_v2_zh.lua）。

const RULES_PATH := "res://assets/content/war_special_rules.json"

static var _loaded: bool = false
static var _fixed_bgm: Dictionary = {}
static var _banners: Dictionary = {}
static var _war_rules: Dictionary = {}

static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(RULES_PATH):
		push_error("BattleSpecialRules: 缺少规则表 %s" % RULES_PATH)
		return
	var raw_txt: String = FileAccess.get_file_as_string(RULES_PATH)
	var parsed: Variant = JSON.parse_string(raw_txt)
	if not (parsed is Dictionary):
		push_error("BattleSpecialRules: %s JSON 解析失败" % RULES_PATH)
		return
	var root: Dictionary = parsed as Dictionary
	var bgm_v: Variant = root.get("fixed_bgm", {})
	if bgm_v is Dictionary:
		_fixed_bgm = bgm_v as Dictionary
	var ban_v: Variant = root.get("special_war_banners", {})
	if ban_v is Dictionary:
		_banners = ban_v as Dictionary
	var wr_v: Variant = root.get("war_rules", {})
	if wr_v is Dictionary:
		_war_rules = wr_v as Dictionary

static func _unit_pid(u: Dictionary) -> int:
	if u.has("person_id"):
		return int(u.get("person_id", -1))
	if u.has("code"):
		var code_s: String = String(u.get("code", ""))
		if code_s.is_valid_int():
			return int(code_s)
	return -1

static func _unit_alive(u: Dictionary) -> bool:
	if u.has("alive") and not bool(u.get("alive", false)):
		return false
	if u.has("hp") and int(u.get("hp", 1)) <= 0:
		return false
	return true

static func _unit_team(u: Dictionary) -> String:
	return String(u.get("team", ""))

static func _unit_knows_skill(u: Dictionary, target_sid: int) -> bool:
	if target_sid <= 0:
		return false
	if int(u.get("skill_id", 0)) == target_sid:
		return true
	var slist_v: Variant = u.get("skills_list", [])
	if slist_v is Array:
		var slist: Array = slist_v as Array
		for sk_v: Variant in slist:
			if sk_v is Dictionary and int((sk_v as Dictionary).get("id", 0)) == target_sid:
				return true
	var rp_v: Variant = u.get("raw_props", null)
	if rp_v is Dictionary:
		var rp: Dictionary = rp_v as Dictionary
		if int(rp.get("天赋内功", 0)) == target_sid or int(rp.get("主运内功", 0)) == target_sid:
			return true
		for i: int in range(1, 13):
			if int(rp.get("武功%d" % i, 0)) == target_sid:
				return true
	return false

## 返回指定战号的完整规则表（深拷贝）；无特殊规则返回 {}。
static func get_rule(warid: int) -> Dictionary:
	_ensure()
	var key: String = str(warid)
	if _war_rules.has(key):
		var r_v: Variant = _war_rules[key]
		if r_v is Dictionary:
			return (r_v as Dictionary).duplicate(true)
	return {}

## 返回指定战号的固定 Boss BGM 曲名（如 "GAME200"），未配置返回 ""。
static func fixed_bgm_for(warid: int) -> String:
	_ensure()
	return String(_fixed_bgm.get(str(warid), ""))

## 返回 CC.SpecialWar 横幅提示（{"title": String, "desc": String} 或 {}）。
static func special_banner_for(warid: int) -> Dictionary:
	_ensure()
	var key: String = str(warid)
	if not _banners.has(key):
		return {}
	var b_v: Variant = _banners[key]
	if not (b_v is Dictionary):
		return {}
	var b: Dictionary = b_v as Dictionary
	return {
		"title": String(b.get("title", "")),
		"desc": String(b.get("desc", "")),
	}

## 战号是否允许撤退（联机对战 128、论剑大会 902 禁用）。
static func can_retreat_in_war(warid: int) -> bool:
	_ensure()
	var key: String = str(warid)
	if _war_rules.has(key):
		var r_v: Variant = _war_rules[key]
		if r_v is Dictionary:
			return bool((r_v as Dictionary).get("can_retreat", true))
	return true

## 原版剧情单挑一击制胜特判（src: dream_v2_zh.lua:114323-114344）
static func should_instant_kill_target(warid: int, target_person_id: int) -> bool:
	if warid == 205 and target_person_id == 141:
		return true
	if warid == 325 and target_person_id == 569:
		return true
	return false

## 开战前注入特殊规则（姓名替换、初始集气/速度加成、属性缩放与开场提示）。
static func apply_battle_start(warid: int, units: Array, _ctx: Variant = null) -> Array[String]:
	var logs: Array[String] = []
	var rule: Dictionary = get_rule(warid)
	if rule.is_empty():
		return logs

	var bs_v: Variant = rule.get("battle_start", {})
	if bs_v is Dictionary:
		var bs: Dictionary = bs_v as Dictionary

		var open_v: Variant = bs.get("opening_lines", [])
		if open_v is Array:
			var open_arr: Array = open_v as Array
			for line_v: Variant in open_arr:
				var line_s: String = String(line_v)
				if not line_s.is_empty():
					logs.append(line_s)

		var name_ov_v: Variant = bs.get("name_overrides", {})
		if name_ov_v is Dictionary:
			var name_ov: Dictionary = name_ov_v as Dictionary
			for u_v: Variant in units:
				if not (u_v is Dictionary):
					continue
				var u: Dictionary = u_v as Dictionary
				var pid_s: String = str(_unit_pid(u))
				if name_ov.has(pid_s):
					var new_name: String = String(name_ov[pid_s])
					u["name"] = new_name
					var rp_v: Variant = u.get("raw_props", null)
					if rp_v is Dictionary:
						(rp_v as Dictionary)["姓名"] = new_name
					logs.append("少林五玄现身：%s" % new_name)

		var td_v: Variant = bs.get("time_add_delta", {})
		if td_v is Dictionary and not (td_v as Dictionary).is_empty():
			var td: Dictionary = td_v as Dictionary
			var target_team: String = String(td.get("team", "enemy"))
			var delta: int = int(td.get("delta", 0))
			if delta != 0:
				var affected: int = 0
				for u_v: Variant in units:
					if not (u_v is Dictionary):
						continue
					var u: Dictionary = u_v as Dictionary
					if target_team == "all" or _unit_team(u) == target_team:
						u["time_add"] = maxi(1, int(u.get("time_add", 0)) + delta)
						affected += 1
				if affected > 0:
					logs.append("特殊战压制：%s 集气速度 %+d" % [target_team, delta])

		var atb_v: Variant = bs.get("atb_set", {})
		if atb_v is Dictionary and not (atb_v as Dictionary).is_empty():
			var atb_cfg: Dictionary = atb_v as Dictionary
			var has_pid_filter: bool = atb_cfg.has("pid")
			var target_pid: int = int(atb_cfg.get("pid", -1))
			var target_team: String = String(atb_cfg.get("team", "all"))
			var atb_val: float = float(atb_cfg.get("value", 0.0))
			var affected: int = 0
			for u_v: Variant in units:
				if not (u_v is Dictionary):
					continue
				var u: Dictionary = u_v as Dictionary
				var matched: bool = false
				if has_pid_filter:
					matched = (_unit_pid(u) == target_pid)
				else:
					matched = (target_team == "all" or _unit_team(u) == target_team)
				if matched:
					u["atb"] = atb_val
					affected += 1
			if affected > 0:
				if has_pid_filter:
					logs.append("战前先声夺人：单位#%d 初始集气设为 %.0f" % [target_pid, atb_val])
				else:
					logs.append("战前气机变动：%s 初始集气设为 %.0f" % [target_team, atb_val])

		var sm_v: Variant = bs.get("stat_mults", {})
		if sm_v is Dictionary and not (sm_v as Dictionary).is_empty():
			var sm: Dictionary = sm_v as Dictionary
			var sm_pid: int = int(sm.get("pid", -1))
			var atk_m: float = float(sm.get("atk_mult", 1.0))
			var def_m: float = float(sm.get("def_mult", 1.0))
			var agi_m: float = float(sm.get("agi_mult", 1.0))
			for u_v: Variant in units:
				if not (u_v is Dictionary):
					continue
				var u: Dictionary = u_v as Dictionary
				if _unit_pid(u) == sm_pid:
					if u.has("atk"):
						u["atk"] = maxi(1, int(floorf(float(int(u.get("atk", 0))) * atk_m)))
					if u.has("def"):
						u["def"] = maxi(1, int(floorf(float(int(u.get("def", 0))) * def_m)))
					if u.has("agi"):
						u["agi"] = maxi(1, int(floorf(float(int(u.get("agi", 0))) * agi_m)))
					logs.append("%s 属性状态变更（攻×%.1f / 防×%.1f / 轻×%.1f）" % [
						String(u.get("name", "单位#%d" % sm_pid)), atk_m, def_m, agi_m
					])

		var hp_ov_v: Variant = bs.get("hp_mult_override", {})
		if hp_ov_v is Dictionary and not (hp_ov_v as Dictionary).is_empty():
			var hp_ov: Dictionary = hp_ov_v as Dictionary
			var pids_v: Variant = hp_ov.get("pids", [])
			var target_mult: int = maxi(1, int(hp_ov.get("hp_mult", 1)))
			if pids_v is Array:
				var pid_arr: Array = pids_v as Array
				for u_v: Variant in units:
					if not (u_v is Dictionary):
						continue
					var u: Dictionary = u_v as Dictionary
					var pid: int = _unit_pid(u)
					var in_list: bool = false
					for pv: Variant in pid_arr:
						if int(pv) == pid:
							in_list = true
							break
					if in_list:
						var cur_mult: int = maxi(1, int(u.get("hp_mult", 1)))
						if cur_mult != target_mult and u.has("max_hp"):
							var base_max: int = maxi(1, int(floorf(float(int(u.get("max_hp", 1))) / float(cur_mult))))
							u["max_hp"] = base_max * target_mult
							u["hp"] = mini(int(u["max_hp"]), maxi(1, int(floorf(float(int(u.get("hp", base_max))) / float(cur_mult))) * target_mult))
							u["hp_mult"] = target_mult

	var banner: Dictionary = special_banner_for(warid)
	if not banner.is_empty():
		logs.append("【%s】%s" % [String(banner.get("title", "")), String(banner.get("desc", ""))])
	if bool(rule.get("no_drug", false)):
		logs.append("本战规则：禁用药品")
	if not bool(rule.get("can_retreat", true)):
		logs.append("本战规则：禁止撤退")
	return logs

## 回合/时序推进特殊规则（灼烧蔓延、九阴回血、范遥倒戈、风清扬退场、杨过飞石等）。
## 159183–159205、182931–182942。第239战超过200时序，杨过轮到行动才领悟。
static func unlock_anran(actor: Dictionary, units: Array, ctx: Variant = null) -> bool:
	if not _unit_alive(actor) or actor.get("_war239_unlocked", false):
		return false
	if ctx != null:
		if ctx.get_s(7,0,2,5) != 0:
			return false
		ctx.set_s(7,0,2,5,1)
		for pid in ctx.persons:
			for i in range(1,13):
				var key := "武功等级%d" % i
				if ctx.attrib(pid,"武功%d" % i) == 25 and ctx.attrib(pid,key) in [900,990]:
					ctx.set_attrib(pid,key,ctx.attrib(pid,key)+1)
	actor["_war239_unlocked"] = true
	for u in units:
		var rp: Dictionary = u.get("raw_props",{})
		for i in range(1,13):
			if int(rp.get("武功%d" % i,-1)) != 25: continue
			var key := "武功等级%d" % i
			var current := int(rp.get(key,0))
			if current in [900,990]:
				current += 1
				rp[key] = current
			for entry in u.get("skills_list",[]):
				if int(entry.get("slot",0)) == i: entry["raw_level"] = current
			if int(u.get("skill_id",0)) == 25: u["skill_raw_level"] = current
	return true


static func apply_turn_tick(warid: int, turn_count: int, units: Array, ctx: Variant = null) -> Array[String]:
	var logs: Array[String] = []
	var rule: Dictionary = get_rule(warid)
	if rule.is_empty():
		return logs

	var tt_v: Variant = rule.get("turn_tick", {})
	if not (tt_v is Dictionary) or (tt_v as Dictionary).is_empty():
		return logs
	var tt: Dictionary = tt_v as Dictionary

	# 1. war 334：每 N 时序全场灼烧加深
	var burn_interval: int = int(tt.get("burn_tick_interval", 0))
	if burn_interval > 0 and turn_count > 0 and (turn_count % burn_interval) == 0:
		var delta: int = maxi(1, int(tt.get("burn_tick_delta", 1)))
		for u_v: Variant in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			if _unit_alive(u):
				u["burn_deg"] = int(u.get("burn_deg", 0)) + delta
		var msg: String = String(tt.get("message", "火势蔓延：全场灼烧程度+%d！" % delta))
		if not msg.is_empty():
			logs.append(msg)

	# 2. war 131：九阴神功逐时序回血（黄裳 679 本人除外）
	if bool(tt.get("skill_107_regen", false)) and turn_count > 0:
		var ex_pid: int = int(tt.get("exclude_pid", -1))
		for u_v: Variant in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			if not _unit_alive(u):
				continue
			if _unit_pid(u) == ex_pid:
				continue
			if _unit_knows_skill(u, 107):
				var hp: int = int(u.get("hp", 0))
				var max_hp: int = int(u.get("max_hp", 0))
				if max_hp > 0 and hp < max_hp:
					var heal_amt: int = 3
					u["hp"] = mini(max_hp, hp + heal_amt)
					logs.append("%s 运起九阴神功，回复生命 +%d" % [String(u.get("name", "单位")), heal_amt])

	# 3. war 285：超过 150 时序且范遥(10)存活，倒戈加入我方
	if tt.has("defect_to_ally_pid") and turn_count > int(tt.get("after_turn", 150)):
		var dpid: int = int(tt.get("defect_to_ally_pid", -1))
		for u_v: Variant in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			var pid := _unit_pid(u)
			var clone := pid == 0 and ctx != null and int(ctx.base.get("畅想", -1)) == dpid
			var rp: Dictionary = u.get("raw_props", {})
			if (pid == dpid or clone) and _unit_alive(u) and int(rp.get("个人觉醒", 0)) == 0 \
					and not bool(u.get("story_defected", false)):
				u["story_defected"] = true
				rp["个人觉醒"] = 1
				u["personal_awakening"] = 1
				if ctx != null and warid == 285 and dpid == 10:
					# 163022–163041：真正的范遥倒戈同时觉醒、洗乾坤和天内。
					var battle_rules: GDScript = load("res://scripts/battle/battle_rules.gd")
					ctx.set_attrib(10, "个人觉醒", 1)
					var mapped: int = ctx.map_person(10)
					ctx.set_attrib(mapped, "个人觉醒", 1)
					var slot: int = battle_rules.grant_fixed_story_skill(ctx, 10, 3, 97, "天赋内功")
					if pid == mapped:
						rp["武功%d" % slot] = 97
						rp["武功等级%d" % slot] = 0
						rp["天赋内功"] = 97
						u["tf_ng"] = 97
						u["story_granted_slot"] = slot
				if _unit_team(u) == "enemy":
					u["is_party"] = false
				u["team"] = "ally"
				var msg: String = String(tt.get("message", "范遥临阵倒戈加入我方！"))
				if not msg.is_empty():
					logs.append(msg)

	# 4. war 56：超过 100 时序、岳不群(19)存活、令狐冲(35)已败，风清扬(140)退场
	if tt.has("withdraw_pid") and turn_count > int(tt.get("after_turn", 100)):
		var keep_pid: int = int(tt.get("keep_alive_pid", 19))
		var trig_pid: int = int(tt.get("defeat_trigger_pid", 35))
		var wd_pid: int = int(tt.get("withdraw_pid", 140))
		var keep_alive: bool = false
		var trig_dead: bool = false
		var wd_unit: Dictionary = {}
		for u_v: Variant in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			var pid: int = _unit_pid(u)
			if pid == keep_pid and _unit_alive(u):
				keep_alive = true
			elif pid == trig_pid and not _unit_alive(u):
				trig_dead = true
			elif pid == wd_pid and _unit_alive(u) and _unit_team(u) == "enemy":
				wd_unit = u
		if keep_alive and trig_dead and not wd_unit.is_empty():
			wd_unit["alive"] = false
			wd_unit["hp"] = 0
			var msg: String = String(tt.get("message", ""))
			if not msg.is_empty():
				logs.append(msg)

	# 5. war 296：超过 200 时序、杨过(58)存活、金轮法王(62)已败，飞石击倒蒙哥(652)致敌溃退
	if warid == 296 and turn_count > int(tt.get("after_turn", 200)):
		var yang_alive: bool = false
		var jinlun_dead: bool = false
		var mengge_alive: bool = false
		for u_v: Variant in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			var pid: int = _unit_pid(u)
			if pid == 58 and _unit_alive(u):
				yang_alive = true
			elif pid == 62 and not _unit_alive(u):
				jinlun_dead = true
			elif pid == 652 and _unit_alive(u):
				mengge_alive = true
		if yang_alive and jinlun_dead and mengge_alive:
			for u_v: Variant in units:
				if not (u_v is Dictionary):
					continue
				var u: Dictionary = u_v as Dictionary
				if _unit_team(u) == "enemy" and _unit_alive(u):
					u["alive"] = false
					u["hp"] = 0
			var msg: String = String(tt.get("message", ""))
			if not msg.is_empty():
				logs.append(msg)

	# 7. war 7：主将(97)阵亡后余众转我方
	if tt.has("leader_defeat_converts_allies"):
		var leader_pid: int = int(tt.get("leader_defeat_converts_allies", -1))
		var leader_dead: bool = false
		var has_enemy_left: bool = false
		for u_v: Variant in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			if _unit_pid(u) == leader_pid and not _unit_alive(u):
				leader_dead = true
			elif _unit_pid(u) != leader_pid and _unit_team(u) == "enemy" and _unit_alive(u):
				has_enemy_left = true
		if leader_dead and has_enemy_left:
			for u_v: Variant in units:
				if not (u_v is Dictionary):
					continue
				var u: Dictionary = u_v as Dictionary
				if _unit_pid(u) != leader_pid and _unit_team(u) == "enemy" and _unit_alive(u):
					u["team"] = "ally"
			logs.append("敌方首领已败，余众归顺我方！")

	return logs

## 特殊战专属胜负裁定（返回 {"decided": bool, "outcome": int, "reason": String}）。
## outcome: 0=未定, 1=胜, 2=败, 3=平。
static func evaluate_special_outcome(warid: int, turn_count: int, units: Array) -> Dictionary:
	var undecided: Dictionary = {"decided": false, "outcome": 0, "reason": ""}
	_ensure()

	var rule: Dictionary = get_rule(warid)
	var cond: Dictionary = {}
	var oc_v: Variant = rule.get("outcome_rule", {})
	if oc_v is Dictionary and not (oc_v as Dictionary).is_empty():
		cond = oc_v as Dictionary
	else:
		var key: String = str(warid)
		if _banners.has(key) and (_banners[key] is Dictionary):
			var b_cond_v: Variant = (_banners[key] as Dictionary).get("conditions", {})
			if b_cond_v is Dictionary:
				cond = b_cond_v as Dictionary

	if cond.is_empty():
		return undecided

	var allies_alive: int = 0
	var enemies_alive: int = 0
	var has_team_field: bool = false
	var any_alive: int = 0
	for u_v: Variant in units:
		if not (u_v is Dictionary):
			continue
		var u: Dictionary = u_v as Dictionary
		var alive: bool = _unit_alive(u)
		if alive:
			any_alive += 1
		if u.has("team"):
			has_team_field = true
			if alive:
				if _unit_team(u) == "ally":
					allies_alive += 1
				else:
					enemies_alive += 1

	# 1. 目标血量阈值胜利（如 war 331：150 时序后胡一刀 566 生命 < 40%）
	var thb_v: Variant = cond.get("target_hp_below_pct", {})
	if thb_v is Dictionary and not (thb_v as Dictionary).is_empty():
		var thb: Dictionary = thb_v as Dictionary
		var target_pid: int = int(thb.get("pid", -1))
		var pct: float = float(thb.get("pct", 0.40))
		var after_t: int = int(thb.get("after_turn", 0))
		if turn_count > after_t:
			for u_v: Variant in units:
				if not (u_v is Dictionary):
					continue
				var u: Dictionary = u_v as Dictionary
				if _unit_pid(u) == target_pid and _unit_alive(u):
					var hp: float = float(int(u.get("hp", 0)))
					var max_hp: float = float(int(u.get("max_hp", 0)))
					if max_hp > 0.0 and hp < max_hp * pct:
						return {
							"decided": true,
							"outcome": 1,
							"reason": "special_war_%d_target_hp_below_pct" % warid,
						}

	# 2. 限时胜利（如 war 334：超过 500 时序未胜即判负）
	if cond.has("max_turns_win"):
		var max_t: int = int(cond.get("max_turns_win", 500))
		var foes_remaining: bool = (enemies_alive > 0) if has_team_field else (any_alive > 0)
		if turn_count > max_t and foes_remaining:
			return {
				"decided": true,
				"outcome": 2,
				"reason": "special_war_%d_max_turns_exceeded" % warid,
			}

	# 3. 同归于尽判胜（war 237：War_isEnd 特例）
	if bool(cond.get("mutual_ko_win", false)) and has_team_field and not units.is_empty():
		if allies_alive == 0 and enemies_alive == 0:
			return {
				"decided": true,
				"outcome": 1,
				"reason": "special_war_%d_mutual_ko_win" % warid,
			}

	# 4. 坚持指定时序判胜（如 war 235: 200, war 237: 100）
	if cond.has("survive_turns") and bool(cond.get("auto_win_on_survive", true)):
		var surv_t: int = int(cond.get("survive_turns", 0))
		var ally_ok: bool = (allies_alive > 0) if has_team_field else (any_alive > 0)
		var keep_ok: bool = true
		if cond.has("keep_alive_pid"):
			var kpid: int = int(cond.get("keep_alive_pid", -1))
			keep_ok = false
			for u_v: Variant in units:
				if u_v is Dictionary and _unit_pid(u_v as Dictionary) == kpid and _unit_alive(u_v as Dictionary):
					keep_ok = true
					break
		if surv_t > 0 and turn_count >= surv_t and ally_ok and keep_ok:
			return {
				"decided": true,
				"outcome": 1,
				"reason": "special_war_%d_survive_turns" % warid,
			}

	# 5. war 296：200 时序后杨过(58)存活且金轮法王(62)已被击败
	if warid == 296 and turn_count > int(cond.get("after_turn", 200)):
		var keep_pid: int = int(cond.get("keep_alive_pid", 58))
		var keep_alive: bool = false
		var jinlun_dead: bool = false
		for u_v: Variant in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			var pid: int = _unit_pid(u)
			if pid == keep_pid and _unit_alive(u):
				keep_alive = true
			elif pid == 62 and not _unit_alive(u):
				jinlun_dead = true
		if keep_alive and jinlun_dead:
			return {
				"decided": true,
				"outcome": 1,
				"reason": "special_war_296_jinlun_defeated_yangguo_alive",
			}

	# 6. war 56：100 时序后岳不群(19)存活且按序击败令狐冲(35)、风清扬(140)后敌方无存活
	if warid == 56 and turn_count > int(cond.get("after_turn", 100)):
		var keep_alive_56: bool = false
		var linghu_dead: bool = false
		var feng_dead: bool = false
		for u_v: Variant in units:
			if not (u_v is Dictionary):
				continue
			var u: Dictionary = u_v as Dictionary
			var pid: int = _unit_pid(u)
			if pid == 19 and _unit_alive(u):
				keep_alive_56 = true
			elif pid == 35 and not _unit_alive(u):
				linghu_dead = true
			elif pid == 140 and not _unit_alive(u):
				feng_dead = true
		if keep_alive_56 and linghu_dead and feng_dead and (not has_team_field or enemies_alive == 0):
			return {
				"decided": true,
				"outcome": 1,
				"reason": "special_war_56_defeat_order_complete",
			}

	return undecided
