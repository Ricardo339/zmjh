## 隐藏内置修改器核心系统（「超级无敌修改器」）。
##
## 隐蔽性约定：
##   - 默认完全隐藏（unlocked = false），所有游戏内入口与快捷键 F9 均静默失效，且 is_flag() 恒返回 false；
##   - 仅当玩家在开局创建人物的姓名栏输入「超级无敌修改器」时激活并弹出面板；
##   - 激活后在本次会话内可随时按 F9 或点击可选悬浮徽标呼出，也可随时点击「锁定并隐藏」恢复彻底隐藏状态；
##   - 「记住激活状态」默认关闭，仅当玩家在修改器内主动开启时才写入 user://cheat_config.json。
class_name CheatSystem
extends RefCounted

const SECRET_CODE := "超级无敌修改器"
const CONFIG_PATH := "user://cheat_config.json"

const EventInterpreterScript := preload("res://scripts/events/event_interpreter.gd")
const RogueSystemScript := preload("res://scripts/data/rogue_system.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const XiangxiangUnlockScript := preload("res://scripts/data/xiangxiang_unlock.gd")
const AchievementsScript := preload("res://scripts/data/achievements_system.gd")

## 常用顶级丹药礼包（小还/天香/黑玉/九花/九转/天王/生生造化/玄冰碧火酒）
const TOP_PILL_IDS: Array[int] = [2, 5, 6, 8, 96, 223]
## 全部十四天书 ID
const BOOK_IDS: Array[int] = [144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157]

static var _config_loaded: bool = false
static var unlocked: bool = false
static var remember_unlock: bool = false
static var show_float_button: bool = true

## 全局实时修改开关（仅在 unlocked == true 时对外生效）
static var flags: Dictionary = {
	"god_mode": false,             # 战斗：我方无敌锁血
	"one_hit_kill": false,         # 战斗：一击必杀
	"inf_mp": false,               # 战斗：无限内力
	"inf_stamina": false,          # 战斗：无限体力
	"fast_atb": false,             # 战斗：我方光速集气
	"freeze_enemy_atb": false,     # 战斗：敌方集气冻结
	"always_crit_combo": false,    # 战斗：必定暴击与连击
	"immune_debuff": false,        # 战斗：免疫异常状态
	"ignore_train_req": false,     # 养成：无视秘籍修炼条件（含自宫/内属/资质/方源限制）
	"unlock_save_anywhere": false, # 系统：解除娱乐/铁人模式存档与读档限制
	"exp_mult": 1,                 # 战后经验与修炼点数倍率 (1/2/5/10/50/100)
}

## 新档开局预置（在创建人物面板打开修改器设置后，进入新档自动生效一次）
static var new_game_presets: Dictionary = {
	"bonus_gold": 0,
	"bonus_free_points": 0,
	"start_all_books": false,
	"start_max_stats": false,
	"start_pill_pack": false,
}

# ==============================================================================
# 配置加载与持久化
# ==============================================================================

static func ensure_loaded() -> void:
	if _config_loaded:
		return
	_config_loaded = true
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed as Dictionary
	remember_unlock = bool(d.get("remember_unlock", false))
	show_float_button = bool(d.get("show_float_button", true))
	if remember_unlock:
		unlocked = true

static func save_config() -> void:
	if not remember_unlock:
		if FileAccess.file_exists(CONFIG_PATH):
			DirAccess.remove_absolute(CONFIG_PATH)
		return
	var data := {
		"version": 1,
		"remember_unlock": remember_unlock,
		"show_float_button": show_float_button,
	}
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data, "  "))
	f.close()

static func is_unlocked() -> bool:
	ensure_loaded()
	return unlocked

static func unlock_by_code(raw_text: String) -> bool:
	ensure_loaded()
	if raw_text.strip_edges() != SECRET_CODE:
		return false
	unlocked = true
	return true

static func lock_and_hide() -> void:
	unlocked = false
	remember_unlock = false
	for k in flags.keys():
		var ks: String = str(k)
		if ks == "exp_mult":
			flags[ks] = 1
		else:
			flags[ks] = false
	save_config()

static func reset_all_flags() -> void:
	for k in flags.keys():
		var ks: String = str(k)
		if ks == "exp_mult":
			flags[ks] = 1
		else:
			flags[ks] = false
	new_game_presets["bonus_gold"] = 0
	new_game_presets["bonus_free_points"] = 0
	new_game_presets["start_all_books"] = false
	new_game_presets["start_max_stats"] = false
	new_game_presets["start_pill_pack"] = false

static func is_flag(key: String) -> bool:
	if not unlocked:
		return false
	return bool(flags.get(key, false))

static func set_flag(key: String, value: Variant) -> void:
	if key == "exp_mult":
		flags[key] = clampi(int(value), 1, 100)
	else:
		flags[key] = bool(value)

static func get_exp_mult() -> int:
	if not unlocked:
		return 1
	return clampi(int(flags.get("exp_mult", 1)), 1, 100)

# ==============================================================================
# 新档开局预置落地
# ==============================================================================

static func has_active_presets() -> bool:
	if not unlocked:
		return false
	return int(new_game_presets.get("bonus_gold", 0)) > 0 \
		or int(new_game_presets.get("bonus_free_points", 0)) > 0 \
		or bool(new_game_presets.get("start_all_books", false)) \
		or bool(new_game_presets.get("start_max_stats", false)) \
		or bool(new_game_presets.get("start_pill_pack", false))

static func apply_new_game_presets(ctx: EventContext) -> Array[String]:
	var notes: Array[String] = []
	if not unlocked or ctx == null:
		return notes
	var bgold: int = int(new_game_presets.get("bonus_gold", 0))
	if bgold > 0:
		give_item(ctx, EventContext.MONEY_THING_ID, bgold)
		notes.append("开局银两 +%d" % bgold)
	var bfp: int = int(new_game_presets.get("bonus_free_points", 0))
	if bfp > 0:
		var cur_fp: int = ctx.attrib(0, "自由属性点")
		ctx.set_attrib(0, "自由属性点", cur_fp + bfp)
		notes.append("自由属性点 +%d" % bfp)
	if bool(new_game_presets.get("start_max_stats", false)):
		max_person_stats(ctx, 0)
		notes.append("主角属性拉满")
	if bool(new_game_presets.get("start_pill_pack", false)):
		grant_pill_pack(ctx, 10)
		notes.append("神药礼包 ×10")
	if bool(new_game_presets.get("start_all_books", false)):
		grant_all_books(ctx)
		notes.append("十四天书全齐")
	return notes

# ==============================================================================
# 人物属性 / 状态修改
# ==============================================================================

static func party_member_ids(ctx: EventContext) -> Array[int]:
	var out: Array[int] = []
	if ctx == null:
		return out
	for i in range(1, EventContext.TEAM_NUM + 1):
		var pid: int = ctx.party_at(i)
		if pid >= 0 and not (pid in out):
			out.append(pid)
	if out.is_empty() and ctx.persons.has(0):
		out.append(0)
	return out

static func sync_hero_mirror(ctx: EventContext, pid: int) -> void:
	if ctx == null or pid != 0 or not ctx.persons.has(0):
		return
	var p: Dictionary = ctx.person(0)
	for k in ["生命", "生命最大值", "内力", "内力最大值", "经验", "等级", "攻击力", "防御力", "轻功", "资质"]:
		if p.has(k):
			ctx.call("_mirror_to_game_state", k, int(p[k]))
	var game := _game_node()
	if game != null:
		var st: Variant = game.get("state")
		if st != null:
			var nm: String = String(p.get("姓名", ""))
			if not nm.is_empty():
				st.set("name", nm)
			var attrs_v: Variant = st.get("attrs")
			if attrs_v is Dictionary:
				var attrs: Dictionary = attrs_v as Dictionary
				attrs["品德"] = int(p.get("品德", 50))
				attrs["体力"] = int(p.get("体力", 100))
				attrs["内力性质"] = int(p.get("内力性质", 2))
				attrs["生命"] = int(p.get("生命", 50))
				attrs["生命最大值"] = int(p.get("生命最大值", 50))
				attrs["内力"] = int(p.get("内力", 100))
				attrs["内力最大值"] = int(p.get("内力最大值", 100))
	var db := _content_db()
	if db != null and db.has_method("patch_hero"):
		var nm2: String = String(p.get("姓名", ""))
		if not nm2.is_empty():
			db.call("patch_hero", {"name": nm2, "level": int(p.get("等级", 1))})

static func set_person_name(ctx: EventContext, pid: int, new_name: String) -> bool:
	if ctx == null:
		return false
	var nm: String = new_name.strip_edges()
	if nm.is_empty():
		return false
	var p: Dictionary = ctx.person(pid)
	p["姓名"] = nm
	sync_hero_mirror(ctx, pid)
	return true

static func set_person_field(ctx: EventContext, pid: int, key: String, val: int) -> void:
	if ctx == null:
		return
	ctx.set_attrib(pid, key, val)
	if key == "生命最大值":
		if ctx.attrib(pid, "生命") > val:
			ctx.set_attrib(pid, "生命", val)
	elif key == "内力最大值":
		if ctx.attrib(pid, "内力") > val:
			ctx.set_attrib(pid, "内力", val)
	if pid == 0:
		sync_hero_mirror(ctx, 0)

static func heal_person(ctx: EventContext, pid: int) -> void:
	if ctx == null or not ctx.persons.has(pid):
		return
	ctx.restore_party_member(pid)
	ctx.set_attrib(pid, "冰封程度", 0)
	ctx.set_attrib(pid, "灼烧程度", 0)
	if pid == 0:
		sync_hero_mirror(ctx, 0)

static func heal_party(ctx: EventContext) -> int:
	if ctx == null:
		return 0
	var count: int = 0
	for pid in party_member_ids(ctx):
		heal_person(ctx, pid)
		count += 1
	return count

static func level_up_person(ctx: EventContext, pid: int, delta_levels: int) -> int:
	if ctx == null or not ctx.persons.has(pid) or delta_levels <= 0:
		return 0
	var p: Dictionary = ctx.person(pid)
	var cur_lv: int = int(p.get("等级", 1))
	var target_lv: int = clampi(cur_lv + delta_levels, 1, 99)
	var actual: int = target_lv - cur_lv
	if actual <= 0:
		return 0
	var hp_inc: int = maxi(8, int(p.get("生命增长", 10))) * actual
	var mp_inc: int = 40 * actual
	p["等级"] = target_lv
	p["生命最大值"] = clampi(int(p.get("生命最大值", 50)) + hp_inc, 1, 99999)
	p["生命"] = int(p["生命最大值"])
	p["内力最大值"] = clampi(int(p.get("内力最大值", 100)) + mp_inc, 0, 99999)
	p["内力"] = int(p["内力最大值"])
	p["体力"] = 100
	var rules_scr: GDScript = load("res://scripts/battle/battle_rules.gd")
	var fp_per_lv: int = int(rules_scr.get("FREE_POINTS_PER_LEVEL")) if rules_scr != null else 4
	p["自由属性点"] = int(p.get("自由属性点", 0)) + actual * fp_per_lv
	if pid == 0:
		sync_hero_mirror(ctx, 0)
	return actual

static func max_person_stats(ctx: EventContext, pid: int) -> void:
	if ctx == null:
		return
	var p: Dictionary = ctx.person(pid)
	p["等级"] = maxi(int(p.get("等级", 1)), 30)
	p["生命最大值"] = maxi(int(p.get("生命最大值", 0)), 9999)
	p["生命"] = int(p["生命最大值"])
	p["内力最大值"] = maxi(int(p.get("内力最大值", 0)), 9999)
	p["内力"] = int(p["内力最大值"])
	p["体力"] = 100
	p["受伤程度"] = 0
	p["中毒程度"] = 0
	p["冰封程度"] = 0
	p["灼烧程度"] = 0
	p["攻击力"] = maxi(int(p.get("攻击力", 0)), 500)
	p["防御力"] = maxi(int(p.get("防御力", 0)), 500)
	p["轻功"] = maxi(int(p.get("轻功", 0)), 500)
	p["内力性质"] = 2
	for k in ["拳掌功夫", "指法技巧", "御剑能力", "耍刀技巧", "特殊兵器", "暗器技巧",
			"医疗能力", "用毒能力", "解毒能力", "抗毒能力"]:
		p[k] = maxi(int(p.get(k, 0)), 200)
	p["武学常识"] = maxi(int(p.get("武学常识", 0)), 100)
	p["声望"] = maxi(int(p.get("声望", 0)), 500)
	p["实战"] = maxi(int(p.get("实战", 0)), 500)
	p["自由属性点"] = maxi(int(p.get("自由属性点", 0)), 200)
	p["修炼点数"] = maxi(int(p.get("修炼点数", 0)), 100000)
	p["参悟点"] = maxi(int(p.get("参悟点", 0)), 100)
	p["左右互搏"] = 1
	p["六如觉醒"] = 1
	if pid == 0:
		sync_hero_mirror(ctx, 0)

# ==============================================================================
# 武功与天赋修改
# ==============================================================================

static func set_skill_slot(ctx: EventContext, pid: int, slot_1based: int, skill_id: int, level_val: int) -> bool:
	if ctx == null or slot_1based < 1 or slot_1based > EventContext.KF_NUM:
		return false
	var p: Dictionary = ctx.person(pid)
	var old_id: int = int(p.get("武功%d" % slot_1based, 0))
	if old_id > 0 and skill_id <= 0:
		for mark_k in ["优先使用", "主运内功", "主运轻功"]:
			if int(p.get(mark_k, 0)) == old_id:
				p[mark_k] = 0
	p["武功%d" % slot_1based] = maxi(0, skill_id)
	p["武功等级%d" % slot_1based] = clampi(level_val, 0, 999) if skill_id > 0 else 0
	if pid == 0:
		sync_hero_mirror(ctx, 0)
	return true

static func learn_skill(ctx: EventContext, pid: int, skill_id: int, level_val: int = 990, target_slot: int = 0) -> int:
	if ctx == null or skill_id <= 0:
		return -1
	var p: Dictionary = ctx.person(pid)
	if target_slot >= 1 and target_slot <= EventContext.KF_NUM:
		set_skill_slot(ctx, pid, target_slot, skill_id, level_val)
		return target_slot
	for i in range(1, EventContext.KF_NUM + 1):
		if int(p.get("武功%d" % i, 0)) == skill_id:
			set_skill_slot(ctx, pid, i, skill_id, level_val)
			return i
	for i in range(1, EventContext.KF_NUM + 1):
		if int(p.get("武功%d" % i, 0)) <= 0:
			set_skill_slot(ctx, pid, i, skill_id, level_val)
			return i
	set_skill_slot(ctx, pid, EventContext.KF_NUM, skill_id, level_val)
	return EventContext.KF_NUM

static func max_all_skills(ctx: EventContext, pid: int) -> int:
	if ctx == null:
		return 0
	var p: Dictionary = ctx.person(pid)
	var count: int = 0
	for i in range(1, EventContext.KF_NUM + 1):
		if int(p.get("武功%d" % i, 0)) > 0:
			p["武功等级%d" % i] = 990
			count += 1
	return count

static func set_innate_skill(ctx: EventContext, pid: int, slot_key: String, skill_id: int) -> bool:
	if ctx == null:
		return false
	if not (slot_key in ["天赋外功1", "天赋外功2", "天赋外功3", "天赋外功4", "天赋内功", "天赋轻功", "主运内功", "主运轻功"]):
		return false
	ctx.set_attrib(pid, slot_key, maxi(0, skill_id))
	return true

static func finish_current_training(ctx: EventContext, pid: int) -> Dictionary:
	if ctx == null or not ctx.persons.has(pid):
		return {"ok": false, "msg": "人物不存在"}
	var p: Dictionary = ctx.person(pid)
	var tid: int = int(p.get("修炼物品", -1))
	if tid < 0:
		return {"ok": false, "msg": "当前未装备修炼秘籍"}
	p["修炼点数"] = maxi(int(p.get("修炼点数", 0)), 999999)
	p["物品修炼点数"] = maxi(int(p.get("物品修炼点数", 0)), 999999)
	var msgs: Array[String] = []
	var rules_scr: GDScript = load("res://scripts/battle/battle_rules.gd")
	for _step in range(12):
		var tr: Dictionary = rules_scr.train_book(ctx, pid, -1)
		for m in tr.get("messages", []):
			msgs.append(String(m))
		if not bool(tr.get("trained", false)):
			break
	if pid == 0:
		sync_hero_mirror(ctx, 0)
	return {"ok": true, "msg": msgs[-1] if not msgs.is_empty() else "修炼已拉满"}

# ==============================================================================
# 物品、银两与超级礼包
# ==============================================================================

static func give_item(ctx: EventContext, tid: int, count: int) -> Dictionary:
	if ctx == null or tid < 0 or count == 0:
		return {"ok": false, "detail": "参数无效"}
	var interp := EventInterpreterScript.new()
	var res: Dictionary = interp.call_op(32, [tid, count], ctx)
	if FangyuanSystemScript.is_fangyuan(ctx.base) and (FangyuanSystemScript.is_gu_item(tid) or FangyuanSystemScript.is_book_item(tid)):
		FangyuanSystemScript.sync_fangyuan_state(ctx)
	return res

static func get_item_count(ctx: EventContext, tid: int) -> int:
	if ctx == null:
		return 0
	var slot: int = ctx.bag_slot_of(tid)
	if slot <= 0:
		return 0
	return ctx.bag_count_at(slot)

static func set_item_count(ctx: EventContext, tid: int, target_count: int) -> Dictionary:
	if ctx == null or tid < 0:
		return {"ok": false, "detail": "参数无效"}
	var cur: int = get_item_count(ctx, tid)
	var want: int = maxi(0, target_count)
	var delta: int = want - cur
	if delta == 0:
		return {"ok": true, "detail": "数量未变更"}
	return give_item(ctx, tid, delta)

static func set_gold(ctx: EventContext, amount: int) -> void:
	if ctx == null:
		return
	var target: int = clampi(amount, 0, 99999999)
	var cur: int = get_item_count(ctx, EventContext.MONEY_THING_ID)
	var delta: int = target - cur
	if delta != 0:
		give_item(ctx, EventContext.MONEY_THING_ID, delta)
	ctx.gold = target

static func grant_all_books(ctx: EventContext) -> int:
	if ctx == null:
		return 0
	var added: int = 0
	for bid in BOOK_IDS:
		if not ctx.has_item(bid):
			give_item(ctx, bid, 1)
			added += 1
	return added

static func grant_pill_pack(ctx: EventContext, qty: int = 10) -> int:
	if ctx == null:
		return 0
	var added: int = 0
	for pid_item in TOP_PILL_IDS:
		var r: Dictionary = give_item(ctx, pid_item, qty)
		if bool(r.get("ok", false)):
			added += 1
	return added

static func grant_all_fangyuan_gu(ctx: EventContext) -> int:
	if ctx == null:
		return 0
	var added: int = 0
	for gid in range(FangyuanSystemScript.GU_ITEM_MIN, FangyuanSystemScript.ITEM_CICADA + 1):
		if not ctx.has_item(gid):
			give_item(ctx, gid, 1)
			added += 1
	if FangyuanSystemScript.is_fangyuan(ctx.base):
		FangyuanSystemScript.sync_fangyuan_state(ctx)
	return added

# ==============================================================================
# 队友管理
# ==============================================================================

static func add_party_member(ctx: EventContext, pid: int) -> Dictionary:
	if ctx == null or pid <= 0:
		return {"ok": false, "msg": "无效人物编号"}
	if not ctx.persons.has(pid):
		var db := _content_db()
		if db != null and db.has_method("get_role"):
			var row: Variant = db.call("get_role", str(pid))
			if row is Dictionary and not (row as Dictionary).is_empty():
				ctx.persons[pid] = ctx.call("_person_from_row", row as Dictionary)
	if not ctx.persons.has(pid):
		return {"ok": false, "msg": "角色 #%d 不存在" % pid}
	for i in range(1, EventContext.TEAM_NUM + 1):
		if ctx.party_at(i) == pid:
			return {"ok": false, "msg": "%s 已在队伍中" % ctx.person_name(pid)}
	for i in range(2, EventContext.TEAM_NUM + 1):
		if ctx.party_at(i) < 0:
			ctx.set_party_at(i, pid)
			var p: Dictionary = ctx.person(pid)
			if int(p.get("生命", 0)) <= 0:
				p["生命"] = maxi(100, int(p.get("生命最大值", 100)))
			return {"ok": true, "slot": i, "msg": "已将 %s 加入队伍第 %d 位" % [ctx.person_name(pid), i]}
	return {"ok": false, "msg": "队伍已满（上限 %d 人）" % EventContext.TEAM_NUM}

static func remove_party_member(ctx: EventContext, slot_1based: int) -> bool:
	if ctx == null or slot_1based <= 1 or slot_1based > EventContext.TEAM_NUM:
		return false
	if ctx.party_at(slot_1based) < 0:
		return false
	for i in range(slot_1based, EventContext.TEAM_NUM):
		ctx.set_party_at(i, ctx.party_at(i + 1))
	ctx.set_party_at(EventContext.TEAM_NUM, -1)
	return true

# ==============================================================================
# 世界场景 / 规则 / 肉鸽 / 方源 / 全局解锁
# ==============================================================================

static func unlock_all_scenes(ctx: EventContext) -> int:
	if ctx == null:
		return 0
	var count: int = 0
	var db := _content_db()
	if db != null and db.has_method("get_scenes"):
		var scenes_v: Variant = db.call("get_scenes")
		if scenes_v is Array:
			for s in (scenes_v as Array):
				if s is Dictionary:
					var sid_str: String = str((s as Dictionary).get("id", ""))
					if sid_str.is_valid_int():
						var sid: int = int(sid_str)
						if ctx.scene_enter_cond(sid) != 0:
							ctx.set_scene_enter_cond(sid, 0)
							count += 1
	return count

static func set_game_difficulty(ctx: EventContext, diff_no: int) -> void:
	var d: int = clampi(diff_no, 1, 7)
	if ctx != null:
		ctx.base["难度"] = d
	var game := _game_node()
	if game != null:
		var diffs: Variant = game.call("difficulty_options") if game.has_method("difficulty_options") else null
		var cfg: Variant = game.get("new_game_config")
		var der: Variant = game.get("new_game_derived")
		if cfg is Dictionary and diffs is Array and d - 1 < (diffs as Array).size():
			(cfg as Dictionary)["difficulty"] = str((diffs as Array)[d - 1])
		if der is Dictionary:
			(der as Dictionary)["difficulty_no"] = d

static func set_game_mode(ctx: EventContext, mode_no: int) -> void:
	var m: int = clampi(mode_no, 0, 3)
	if ctx != null:
		ctx.base["模式"] = m
		if m >= 2:
			RogueSystemScript.ensure_initialized(ctx)
	var game := _game_node()
	if game != null:
		var modes: Variant = game.call("mode_options") if game.has_method("mode_options") else null
		var cfg: Variant = game.get("new_game_config")
		var der: Variant = game.get("new_game_derived")
		if cfg is Dictionary and modes is Array and m < (modes as Array).size():
			(cfg as Dictionary)["mode"] = str((modes as Array)[m])
		if der is Dictionary:
			(der as Dictionary)["mode_no"] = m
			(der as Dictionary)["solo_battle"] = (m == 1 or m == 3)
			(der as Dictionary)["roguelike"] = (m == 2 or m == 3)
			(der as Dictionary)["team_limit"] = 1 if (m == 1 or m == 3) else 6

static func toggle_rogue_card(ctx: EventContext, card_id: int) -> bool:
	if ctx == null or card_id < 1 or card_id > RogueSystemScript.POOL_SIZE:
		return false
	RogueSystemScript.ensure_initialized(ctx)
	var active: Array[int] = RogueSystemScript.active_effects(ctx.base)
	if card_id in active:
		active.erase(card_id)
	else:
		active.append(card_id)
	ctx.base["Rogue效果"] = active
	var slots: Array = [0, 0, 0, 0]
	for i in range(mini(4, active.size())):
		slots[i] = active[i]
	ctx.base["RogueEffectSlots"] = slots
	return card_id in active

static func set_rogue_weather(ctx: EventContext, weather_id: int) -> void:
	if ctx == null:
		return
	ctx.base["RogueWeather"] = clampi(weather_id, -1, 10)

static func unlock_all_achievements(ctx: EventContext = null) -> int:
	var db := _content_db()
	if db == null or not db.has_method("get_all_achievements"):
		return 0
	var all_v: Variant = db.call("get_all_achievements")
	if not (all_v is Dictionary):
		return 0
	var base_d: Dictionary = {"难度": 7}
	if ctx != null and int(ctx.base.get("难度", 0)) > 0:
		base_d = {"难度": maxi(7, int(ctx.base.get("难度", 7)))}
	var newly: int = 0
	for ach_id in (all_v as Dictionary).keys():
		var res: Dictionary = AchievementsScript.unlock(str(ach_id), base_d)
		if bool(res.get("newly_unlocked", false)):
			newly += 1
	return newly

static func set_fangyuan_rank(ctx: EventContext, rank: int) -> void:
	if ctx == null:
		return
	var r: int = clampi(rank, 1, FangyuanSystemScript.MAX_RANK)
	ctx.base["方源转数"] = r
	ctx.base["方源真元名"] = FangyuanSystemScript.rank_name(r)
	FangyuanSystemScript.sync_fangyuan_state(ctx)

static func reset_fangyuan_cicada(ctx: EventContext) -> void:
	if ctx == null:
		return
	ctx.base["春秋蝉余次"] = FangyuanSystemScript.MAX_CICADA_USES
	ctx.base["春秋蝉已用"] = 0
	ctx.base["黑棺厄运"] = 0
	ctx.base["天意狙击战数"] = 0

# ==============================================================================
# 战斗即时控制（委派至活动 BattleScene）
# ==============================================================================

static func battle_instant_win(battle_scene: Node) -> bool:
	if battle_scene == null or not is_instance_valid(battle_scene):
		return false
	if battle_scene.has_method("cheat_instant_win"):
		return bool(battle_scene.call("cheat_instant_win"))
	return false

static func battle_restore_allies(battle_scene: Node) -> int:
	if battle_scene == null or not is_instance_valid(battle_scene):
		return 0
	if battle_scene.has_method("cheat_restore_allies"):
		return int(battle_scene.call("cheat_restore_allies"))
	return 0

static func battle_boost_allies(battle_scene: Node) -> int:
	if battle_scene == null or not is_instance_valid(battle_scene):
		return 0
	if battle_scene.has_method("cheat_boost_allies"):
		return int(battle_scene.call("cheat_boost_allies"))
	return 0

static func battle_weaken_enemies(battle_scene: Node) -> int:
	if battle_scene == null or not is_instance_valid(battle_scene):
		return 0
	if battle_scene.has_method("cheat_weaken_enemies"):
		return int(battle_scene.call("cheat_weaken_enemies"))
	return 0

static func battle_freeze_enemies(battle_scene: Node) -> int:
	if battle_scene == null or not is_instance_valid(battle_scene):
		return 0
	if battle_scene.has_method("cheat_freeze_enemies"):
		return int(battle_scene.call("cheat_freeze_enemies"))
	return 0

# ==============================================================================
# 内部节点访问（兼容无头 --check-only）
# ==============================================================================

static func _game_node() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("Game")
	return null

static func _content_db() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("ContentDB")
	return null
