## 古月方源（ID 684 · 异界硬核蛊师线）核心规则与状态管理器。
##
## 体系设计：
##   1. 异界境界与「空窍真元」：一转青铜 → 二转赤铁 → 三转白银 → 四转黄金 → 五转紫晶巅峰（严控六转以下，无仙蛊/仙道杀招）。
##   2. 彻底隔离武侠体系：禁止修炼任何武林秘籍；身无分蛊不可施法，行囊持何蛊动态解锁对应蛊术，集齐高转凡蛊领悟五转凡道复合杀招。
##   3. 「春秋蝉」硬核铁人存档：封禁常规自由存档与 SL，仅留「休眠暂存（读完即毁）」防关机丢档；
##      全流程共 3 次「春秋蝉·刻录光阴」，每次触发「光阴逆转」消耗该锚点（独立账本防 SL），
##      不永久废除核心攻防，但叠加「黑棺厄运（暴击/闪避各-5%）」+「天意狙击（3战敌方攻防+8%）」+「银两折半」；
##      每集齐 5 本天书可借天地气运洗去 1 层黑棺厄运。
##   4. 千面魔心（品德联动）：≤40「炼天态」（伤+12%/气攻+600/击杀吸血回真元）；≥70「大爱态」（减伤12%/气防+600）。
class_name FangyuanSystem
extends RefCounted

const SaveSystemScript := preload("res://scripts/data/save_system.gd")

const PID := 684
const MAX_RANK := 5                  # 严格止步六转以下（五转紫晶巅峰）
const MAX_CICADA_USES := 3           # 全流程春秋蝉刻录/逆转总上限
const IRONMAN_LEDGER_PATH := "user://fangyuan_ironman.json"
const IRONMAN_EXIT_SLOT := 98        # 单槽休眠暂存（退出防丢，读完即毁）
const CHUNQIU_ANCHOR_SLOT := 99      # 春秋蝉光阴锚点专属槽

const ITEM_CICADA := 347
const GU_ITEM_MIN := 332
const GU_ITEM_MAX := 346
const GU_SKILL_MIN := 182
const GU_SKILL_MAX := 195

const BOOK_IDS: Array[int] = [144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, 155, 156, 157]

const RANK_NAMES := {
	1: "一转·青铜真元",
	2: "二转·赤铁真元",
	3: "三转·白银真元",
	4: "四转·黄金真元",
	5: "五转·紫晶巅峰",
}

const RANK_SHORT := {
	1: "一转青铜",
	2: "二转赤铁",
	3: "三转白银",
	4: "四转黄金",
	5: "五转紫晶",
}

## 15 只凡蛊元数据：item_id -> {name, rank, skill_id(0=纯被动), passive_stats}
const GU_DEFS := {
	332: {"name": "月光蛊", "rank": 1, "skill_id": 182, "stats": {}},
	333: {"name": "酒虫",   "rank": 1, "skill_id": 0,   "stats": {"内力最大值": 250}},
	334: {"name": "黑豕蛊", "rank": 1, "skill_id": 183, "stats": {"攻击力": 20, "生命最大值": 80}},
	335: {"name": "玉皮蛊", "rank": 2, "skill_id": 184, "stats": {"防御力": 25, "生命最大值": 60}},
	336: {"name": "血月蛊", "rank": 2, "skill_id": 185, "stats": {}},
	337: {"name": "电翼蛊", "rank": 2, "skill_id": 0,   "stats": {"轻功": 32}},
	338: {"name": "白豕蛊", "rank": 2, "skill_id": 186, "stats": {"攻击力": 35, "生命最大值": 120}},
	339: {"name": "百毒蛊", "rank": 3, "skill_id": 187, "stats": {"用毒能力": 80}},
	340: {"name": "骨枪蛊", "rank": 3, "skill_id": 188, "stats": {"攻击力": 25}},
	341: {"name": "天蓬蛊", "rank": 3, "skill_id": 0,   "stats": {"防御力": 45, "生命最大值": 150}},
	342: {"name": "全意蛊", "rank": 4, "skill_id": 189, "stats": {"攻击力": 30}},
	343: {"name": "飞剑蛊", "rank": 4, "skill_id": 190, "stats": {"攻击力": 25, "轻功": 18}},
	344: {"name": "噬魂蛊", "rank": 4, "skill_id": 191, "stats": {"内力最大值": 350}},
	345: {"name": "血颅蛊", "rank": 5, "skill_id": 192, "stats": {"攻击力": 45, "生命最大值": 160, "内力最大值": 400}},
	346: {"name": "落魄蛊", "rank": 5, "skill_id": 193, "stats": {"防御力": 35, "内力最大值": 450}},
}

## 技能 ID 对应的转数（用于高转真元压制低转蛊的耗元与增伤计算）
const SKILL_RANK := {
	182: 1, 183: 1,
	184: 2, 185: 2, 186: 2,
	187: 3, 188: 3,
	189: 4, 190: 4, 191: 4,
	192: 5, 193: 5,
	194: 5, 195: 5,
}

## 境界突破（2..5转）给予的空窍温养与肉身蜕变（弥补不练武侠秘籍的属性缺口）
const RANK_BREAKTHROUGH_BONUS := {
	2: {"生命最大值": 120, "内力最大值": 450, "攻击力": 28, "防御力": 26, "轻功": 24, "指法技巧": 35},
	3: {"生命最大值": 180, "内力最大值": 750, "攻击力": 42, "防御力": 38, "轻功": 32, "指法技巧": 45},
	4: {"生命最大值": 240, "内力最大值": 1100, "攻击力": 58, "防御力": 52, "轻功": 40, "指法技巧": 60},
	5: {"生命最大值": 320, "内力最大值": 1600, "攻击力": 78, "防御力": 70, "轻功": 50, "指法技巧": 80},
}

## 五转凡道复合杀招触发条件（非仙道杀招，靠高转凡蛊复道合催）
const KILLER_MOVES := [
	{"skill_id": 194, "name": "凡道杀招·万兽镇魂", "min_rank": 4, "reqs": [334, 338, 342, 344]},
	{"skill_id": 195, "name": "凡道杀招·血魂寂灭", "min_rank": 5, "reqs": [336, 339, 345, 346]},
]

## 战斗招式爆幕台词
const SKILL_SHOUTS := {
	182: "青铜真元，月刃破空！",
	183: "黑豕蛮力，一力破万法！",
	184: "玉皮护体，坚若磐石！",
	185: "血月横空，饮血自养！",
	186: "黑白双豕，奔雷踏阵！",
	187: "万毒蚀心，尽化腐骨！",
	188: "螺旋骨枪，洞穿护罡！",
	189: "全力以赴，兽力虚影现！",
	190: "银芒飞剑，千里破罡！",
	191: "荡魂长啸，摄魄夺元！",
	192: "血颅镇世，血海焚天！",
	193: "凡道极境——落魄印！",
	194: "四蛊同催，凡道杀招·万兽镇魂！",
	195: "血毒魂寂，凡道杀招·血魂寂灭！",
}

# ==============================================================================
# 身份识别
# ==============================================================================

static func is_fangyuan(base: Dictionary) -> bool:
	return int(base.get("畅想", -1)) == PID

static func is_fangyuan_ctx(ctx: Variant) -> bool:
	if ctx == null:
		return false
	var b: Variant = ctx.get("base")
	return b is Dictionary and is_fangyuan(b as Dictionary)

static func is_fangyuan_unit(pid: int, base: Dictionary) -> bool:
	return pid == PID or (pid == 0 and is_fangyuan(base))

static func is_gu_item(item_id: int) -> bool:
	return item_id >= GU_ITEM_MIN and item_id <= ITEM_CICADA

static func is_mortal_gu(item_id: int) -> bool:
	return item_id >= GU_ITEM_MIN and item_id <= GU_ITEM_MAX

static func is_gu_skill(skill_id: int) -> bool:
	return skill_id >= GU_SKILL_MIN and skill_id <= GU_SKILL_MAX

static func is_book_item(item_id: int) -> bool:
	return item_id in BOOK_IDS

# ==============================================================================
# 境界、空窍真元与品德心境
# ==============================================================================

static func rank_name(rank: int) -> String:
	return String(RANK_NAMES.get(clampi(rank, 1, MAX_RANK), "一转·青铜真元"))

static func rank_short(rank: int) -> String:
	return String(RANK_SHORT.get(clampi(rank, 1, MAX_RANK), "一转青铜"))

static func count_books(ctx: Variant) -> int:
	if ctx == null:
		return 0
	var n := 0
	for bid in BOOK_IDS:
		if ctx.has_item(bid):
			n += 1
	return n

static func count_mortal_gu(ctx: Variant) -> int:
	if ctx == null:
		return 0
	var n := 0
	for gid in range(GU_ITEM_MIN, GU_ITEM_MAX + 1):
		if ctx.has_item(gid):
			n += 1
	return n

static func held_gu_ids(ctx: Variant) -> Array[int]:
	var out: Array[int] = []
	if ctx == null:
		return out
	for gid in range(GU_ITEM_MIN, GU_ITEM_MAX + 1):
		if ctx.has_item(gid):
			out.append(gid)
	return out

static func compute_rank(ctx: Variant) -> int:
	if ctx == null:
		return 1
	var books := count_books(ctx)
	var gus := count_mortal_gu(ctx)
	var lv := 1
	var p0: Variant = ctx.person(0)
	if p0 is Dictionary:
		lv = int((p0 as Dictionary).get("等级", 1))
	var r := 1
	if books >= 11 or gus >= 13 or (books >= 9 and lv >= 28):
		r = 5
	elif books >= 7 or gus >= 10 or (books >= 6 and lv >= 22):
		r = 4
	elif books >= 4 or gus >= 7 or (books >= 3 and lv >= 16):
		r = 3
	elif books >= 2 or gus >= 4 or (books >= 1 and lv >= 10):
		r = 2
	return clampi(r, 1, MAX_RANK)

static func current_rank(base: Dictionary) -> int:
	return clampi(int(base.get("方源转数", 1)), 1, MAX_RANK)

static func morality_mode(person: Dictionary) -> String:
	var m := int(person.get("品德", 35))
	if m <= 40:
		return "炼天态"
	if m >= 70:
		return "大爱态"
	return "无相态"

static func dynamic_title(person: Dictionary, base: Dictionary) -> String:
	var r := current_rank(base)
	if r < 3:
		return "天外之魔"
	var m := int(person.get("品德", 35))
	if m <= 40:
		return "炼天魔尊" if r >= 5 else "古月魔头"
	if m >= 70:
		return "大爱仙尊" if r >= 5 else "大爱居士"
	return "天外之魔"

# ==============================================================================
# 状态同步：破转成长 + 被动蛊增益 + 动态「无蛊不施技」技能栏
# ==============================================================================

static func init_new_run(ctx: Variant) -> void:
	if ctx == null:
		return
	var run_id := "fy_%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 100000]
	ctx.base["方源局号"] = run_id
	ctx.base["方源转数"] = 1
	ctx.base["方源真元名"] = rank_name(1)
	ctx.base["春秋蝉余次"] = MAX_CICADA_USES
	ctx.base["春秋蝉已用"] = 0
	ctx.base["黑棺厄运"] = 0
	ctx.base["已洗厄运档"] = 0
	ctx.base["天意狙击战数"] = 0
	ctx.base["方源已领增益"] = []
	ctx.base["方源已获蛊"] = []
	ctx.base["方源天书独白"] = []
	ctx.base["方源开场完成"] = 0
	ctx.base["方源击杀数"] = 0
	var ledger := _load_ledger()
	ledger[run_id] = {
		"inscribed": 0,
		"reversals": 0,
		"has_anchor": false,
		"created_at": int(Time.get_unix_time_from_system()),
	}
	_save_ledger(ledger)
	# 清理旧局残留的休眠暂存与光阴锚点
	SaveSystemScript.delete_slot(IRONMAN_EXIT_SLOT)
	SaveSystemScript.delete_slot(CHUNQIU_ANCHOR_SLOT)

## 同步方源的境界、被动淬体、黑棺洗运与动态蛊术技能栏。返回本轮触发的新事件提示数组。
static func sync_fangyuan_state(ctx: Variant) -> Array[String]:
	var notices: Array[String] = []
	if not is_fangyuan_ctx(ctx):
		return notices
	var p0: Dictionary = ctx.person(0)
	if p0.is_empty():
		return notices
	var applied: Array = []
	var av: Variant = ctx.base.get("方源已领增益", [])
	if av is Array:
		applied = (av as Array).duplicate()

	var old_rank := clampi(int(ctx.base.get("方源转数", 1)), 1, MAX_RANK)
	var new_rank := maxi(old_rank, compute_rank(ctx))
	ctx.base["方源转数"] = new_rank
	ctx.base["方源真元名"] = rank_name(new_rank)
	# 同步天书数量字段（兼容原版事件判断）
	var book_cnt := count_books(ctx)
	ctx.base["天书数量"] = maxi(int(ctx.base.get("天书数量", 0)), book_cnt)

	# 1) 破转空窍温养与肉身蜕变（幂等）
	for r in range(2, new_rank + 1):
		var key := "rank_%d" % r
		if key in applied:
			continue
		applied.append(key)
		var bonus: Dictionary = RANK_BREAKTHROUGH_BONUS.get(r, {})
		for stat_k in bonus.keys():
			var dv := int(bonus[stat_k])
			p0[String(stat_k)] = int(p0.get(stat_k, 0)) + dv
		p0["生命"] = int(p0.get("生命最大值", 60))
		p0["内力"] = int(p0.get("内力最大值", 120))
		var cap_hint := "（已达此界天地法则极致，六转难破）" if r == MAX_RANK else ""
		notices.append("空窍破境！晋升【%s】%s" % [rank_name(r), cap_hint])

	# 2) 被动蛊虫永久淬体（每只蛊首次入手生效一次，幂等）
	var held := held_gu_ids(ctx)
	var seen_gu: Array = []
	var sv: Variant = ctx.base.get("方源已获蛊", [])
	if sv is Array:
		seen_gu = (sv as Array).duplicate()
	for gid in held:
		if not (gid in seen_gu):
			seen_gu.append(gid)
		var gkey := "gu_%d" % gid
		if gkey in applied:
			continue
		applied.append(gkey)
		var def: Dictionary = GU_DEFS.get(gid, {})
		var st: Dictionary = def.get("stats", {})
		for stat_k in st.keys():
			var dv := int(st[stat_k])
			p0[String(stat_k)] = int(p0.get(stat_k, 0)) + dv
		if st.has("生命最大值"):
			p0["生命"] = mini(int(p0.get("生命最大值", 60)), int(p0.get("生命", 60)) + int(st["生命最大值"]))
		if st.has("内力最大值"):
			p0["内力"] = mini(int(p0.get("内力最大值", 120)), int(p0.get("内力", 120)) + int(st["内力最大值"]))
	ctx.base["方源已获蛊"] = seen_gu
	ctx.base["方源已领增益"] = applied

	# 3) 每集齐 5 本天书自动洗去 1 层黑棺厄运
	var wash_tier := int(book_cnt / 5)
	var old_wash := int(ctx.base.get("已洗厄运档", 0))
	if wash_tier > old_wash:
		var delta := wash_tier - old_wash
		ctx.base["已洗厄运档"] = wash_tier
		var cur_curse := int(ctx.base.get("黑棺厄运", 0))
		if cur_curse > 0:
			var next_curse := maxi(0, cur_curse - delta)
			ctx.base["黑棺厄运"] = next_curse
			notices.append("天书气运汇聚，借此界天道之力洗去黑棺厄运（当前 %d 层）！" % next_curse)

	# 4) 保持空窍真元调和（无内属冲突）与特色指令
	p0["内力性质"] = 2
	p0["特色指令"] = 1
	p0["外号"] = dynamic_title(p0, ctx.base)

	# 5) 严格「无蛊不施技」：按当前背包持有蛊虫动态装配武功1..12
	var unlocked_km := _sync_gu_skills(ctx, p0, held, new_rank)
	for km_name in unlocked_km:
		var km_key := "km_%s" % km_name
		if not (km_key in applied):
			applied.append(km_key)
			notices.append("多蛊同催，领悟【%s】！" % km_name)
	ctx.base["方源已领增益"] = applied

	# 6) 同步 ContentDB 主角镜像与 Game.state，保证状态栏与战斗一致
	_mirror_to_game_state(p0)
	return notices

static func _sync_gu_skills(ctx: Variant, p0: Dictionary, held: Array[int], rank: int) -> Array[String]:
	var skill_lv_by_rank := {1: 250, 2: 450, 3: 680, 4: 860, 5: 990}
	var base_lv: int = int(skill_lv_by_rank.get(rank, 250))
	var chosen: Array[int] = []
	var km_names: Array[String] = []

	# 优先检测五转凡道复合杀招
	for km in KILLER_MOVES:
		if rank < int(km["min_rank"]):
			continue
		var ok := true
		for req_id in (km["reqs"] as Array):
			if not (int(req_id) in held):
				ok = false
				break
		if ok:
			chosen.append(int(km["skill_id"]))
			km_names.append(String(km["name"]))

	# 按高转到低转收入持有蛊虫的主动蛊术；若已持有进阶蛊，让低阶同类退后（防止超12格）
	var has_blood_moon := 336 in held
	var has_white_boar := 338 in held
	var gu_order := [346, 345, 344, 343, 342, 340, 339, 338, 336, 335, 334, 332]
	for gid in gu_order:
		if not (gid in held):
			continue
		if chosen.size() >= 12:
			break
		# 当格数紧张（>=11）且已领悟双杀招时，先让位给进阶蛊
		if chosen.size() >= 11 and ((gid == 332 and has_blood_moon) or (gid == 334 and has_white_boar)):
			continue
		var sid := int((GU_DEFS[gid] as Dictionary).get("skill_id", 0))
		if sid > 0 and not (sid in chosen):
			chosen.append(sid)

	# 写入武功1..12（清除任何非蛊术技能，严格贯彻无武功、无蛊不施技）
	for i in range(1, 13):
		if i - 1 < chosen.size():
			var sid := chosen[i - 1]
			var s_rank := int(SKILL_RANK.get(sid, 1))
			# 高转真元催低转凡蛊自动拉满熟练度
			var lv := 990 if rank > s_rank else base_lv
			p0["武功%d" % i] = sid
			p0["武功等级%d" % i] = lv
		else:
			p0["武功%d" % i] = 0
			p0["武功等级%d" % i] = 0
	return km_names

static func _mirror_to_game_state(p0: Dictionary) -> void:
	var loop := Engine.get_main_loop()
	if not (loop is SceneTree):
		return
	var root := (loop as SceneTree).root
	if root == null:
		return
	var db := root.get_node_or_null("ContentDB")
	if db != null and db.has_method("get_hero") and db.has_method("patch_hero"):
		var hero: Dictionary = db.call("get_hero")
		if hero is Dictionary:
			var skills: Array = []
			for i in range(1, 13):
				var sid := int(p0.get("武功%d" % i, 0))
				if sid > 0:
					skills.append({"id": str(sid), "level": int(p0.get("武功等级%d" % i, 0))})
			var attrs: Dictionary = (hero.get("attrs", {}) as Dictionary).duplicate(true) if hero.get("attrs", {}) is Dictionary else {}
			attrs["生命"] = int(p0.get("生命", 60))
			attrs["生命最大值"] = int(p0.get("生命最大值", 60))
			attrs["内力"] = int(p0.get("内力", 120))
			attrs["内力最大值"] = int(p0.get("内力最大值", 120))
			attrs["体力"] = int(p0.get("体力", 100))
			attrs["经验"] = int(p0.get("经验", 0))
			attrs["攻防轻"] = [int(p0.get("攻击力", 36)), int(p0.get("防御力", 34)), int(p0.get("轻功", 36))]
			db.call("patch_hero", {
				"level": int(p0.get("等级", 1)),
				"attrs": attrs,
				"skills": skills,
				"jy": p0.duplicate(true),
			})
	var game := root.get_node_or_null("Game")
	if game != null and game.get("state") != null:
		var st = game.get("state")
		st.level = int(p0.get("等级", 1))
		st.hp = int(p0.get("生命", 60))
		st.hp_max = int(p0.get("生命最大值", 60))
		st.mp = int(p0.get("内力", 120))
		st.mp_max = int(p0.get("内力最大值", 120))
		st.attack = int(p0.get("攻击力", 36))
		st.defense = int(p0.get("防御力", 34))
		st.agility = int(p0.get("轻功", 36))
		st.inner = int(p0.get("内力", 120))

# ==============================================================================
# 春秋蝉硬核存档与光阴逆转体系（全流程限 3 次 + 独立铁人账本防 SL）
# ==============================================================================

static func _load_ledger() -> Dictionary:
	if not FileAccess.file_exists(IRONMAN_LEDGER_PATH):
		return {}
	var f := FileAccess.open(IRONMAN_LEDGER_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}

static func _save_ledger(d: Dictionary) -> void:
	var f := FileAccess.open(IRONMAN_LEDGER_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(d, "  "))
	f.close()

static func _run_entry(base: Dictionary) -> Dictionary:
	var rid := String(base.get("方源局号", ""))
	if rid.is_empty():
		return {"inscribed": int(base.get("春秋蝉已用", 0)), "reversals": int(base.get("黑棺厄运", 0)), "has_anchor": SaveSystemScript.has_slot(CHUNQIU_ANCHOR_SLOT)}
	var ledger := _load_ledger()
	var e: Variant = ledger.get(rid, null)
	if e is Dictionary:
		return e as Dictionary
	return {"inscribed": int(base.get("春秋蝉已用", 0)), "reversals": int(base.get("黑棺厄运", 0)), "has_anchor": SaveSystemScript.has_slot(CHUNQIU_ANCHOR_SLOT)}

static func remaining_cicada_inscriptions(base: Dictionary) -> int:
	if not is_fangyuan(base):
		return 0
	var e := _run_entry(base)
	var used := maxi(int(base.get("春秋蝉已用", 0)), int(e.get("inscribed", 0)))
	return clampi(MAX_CICADA_USES - used, 0, MAX_CICADA_USES)

static func has_active_anchor(base: Dictionary) -> bool:
	if not is_fangyuan(base):
		return false
	if not SaveSystemScript.has_slot(CHUNQIU_ANCHOR_SLOT):
		return false
	var e := _run_entry(base)
	return bool(e.get("has_anchor", false))

static func has_exit_suspend() -> bool:
	return SaveSystemScript.has_slot(IRONMAN_EXIT_SLOT)

## 刻录光阴锚点（消耗 1 次春秋蝉次数，全流程最多 3 次）
static func inscribe_anchor(ctx: Variant, payload: Dictionary, thumb: Image = null) -> Dictionary:
	if not is_fangyuan_ctx(ctx):
		return {"ok": false, "reason": "非古月方源存档"}
	var rem := remaining_cicada_inscriptions(ctx.base)
	if rem <= 0:
		return {"ok": false, "reason": "春秋蝉三次光阴残光已尽，再无力刻录光阴锚点！"}
	var rid := String(ctx.base.get("方源局号", ""))
	if rid.is_empty():
		init_new_run(ctx)
		rid = String(ctx.base.get("方源局号", ""))
	var ledger := _load_ledger()
	var e: Dictionary = (ledger.get(rid, {}) as Dictionary).duplicate(true) if ledger.get(rid, null) is Dictionary else {}
	var next_inscribed := maxi(int(ctx.base.get("春秋蝉已用", 0)), int(e.get("inscribed", 0))) + 1
	ctx.base["春秋蝉已用"] = next_inscribed
	ctx.base["春秋蝉余次"] = maxi(0, MAX_CICADA_USES - next_inscribed)
	# 更新 payload 内的 event_ctx 计数使落盘同步
	if payload.has("event_ctx") and payload["event_ctx"] is Dictionary:
		var ectx_d: Dictionary = payload["event_ctx"]
		if ectx_d.has("base") and ectx_d["base"] is Dictionary:
			(ectx_d["base"] as Dictionary)["春秋蝉已用"] = next_inscribed
			(ectx_d["base"] as Dictionary)["春秋蝉余次"] = maxi(0, MAX_CICADA_USES - next_inscribed)
	if not SaveSystemScript.save_slot(CHUNQIU_ANCHOR_SLOT, payload):
		return {"ok": false, "reason": "写入春秋蝉光阴锚点失败"}
	if thumb != null:
		SaveSystemScript.save_slot_thumb(CHUNQIU_ANCHOR_SLOT, thumb)
	e["inscribed"] = next_inscribed
	e["has_anchor"] = true
	ledger[rid] = e
	_save_ledger(ledger)
	return {
		"ok": true,
		"remaining": maxi(0, MAX_CICADA_USES - next_inscribed),
		"inscribed": next_inscribed,
	}

## 催动春秋蝉·光阴逆转（战败或主动回档）：
## 读取并立即销毁光阴锚点（严防同档反复 SL），在回档后的状态上施加「黑棺厄运+1」「天意狙击 3 战」「银两折半」。
static func trigger_time_reversal(base: Dictionary) -> Dictionary:
	if not has_active_anchor(base):
		return {"ok": false, "reason": "未曾刻录春秋蝉光阴锚点，光阴长河无可回溯！"}
	var payload: Dictionary = SaveSystemScript.load_slot(CHUNQIU_ANCHOR_SLOT)
	if payload.is_empty():
		return {"ok": false, "reason": "光阴锚点已破损"}
	var rid := String(base.get("方源局号", ""))
	if rid.is_empty() and payload.has("event_ctx") and payload["event_ctx"] is Dictionary:
		var pb: Variant = (payload["event_ctx"] as Dictionary).get("base", {})
		if pb is Dictionary:
			rid = String((pb as Dictionary).get("方源局号", ""))
	var ledger := _load_ledger()
	var e: Dictionary = (ledger.get(rid, {}) as Dictionary).duplicate(true) if ledger.get(rid, null) is Dictionary else {}
	var next_rev := int(e.get("reversals", 0)) + 1
	var used_ins := maxi(int(e.get("inscribed", 1)), int(base.get("春秋蝉已用", 1)))
	e["reversals"] = next_rev
	e["inscribed"] = used_ins
	e["has_anchor"] = false
	if not rid.is_empty():
		ledger[rid] = e
		_save_ledger(ledger)

	# 销毁锚点与休眠暂存（严防反复 SL）
	SaveSystemScript.delete_slot(CHUNQIU_ANCHOR_SLOT)
	SaveSystemScript.delete_slot(IRONMAN_EXIT_SLOT)

	# 将反噬写入回档后的 payload
	var washed := 0
	if payload.has("event_ctx") and payload["event_ctx"] is Dictionary:
		var ectx_d: Dictionary = payload["event_ctx"]
		var pb2: Dictionary = ectx_d.get("base", {}) as Dictionary if ectx_d.get("base", null) is Dictionary else {}
		washed = int(pb2.get("已洗厄运档", 0))
		var next_curse := maxi(1, next_rev - washed)
		pb2["春秋蝉已用"] = used_ins
		pb2["春秋蝉余次"] = maxi(0, MAX_CICADA_USES - used_ins)
		pb2["黑棺厄运"] = next_curse
		pb2["天意狙击战数"] = 3
		ectx_d["base"] = pb2
		# 舍财保命：银两折半（同步 gold 与背包 174）
		var old_gold := int(ectx_d.get("gold", 0))
		var new_gold := int(old_gold / 2)
		ectx_d["gold"] = new_gold
		for bi in range(1, 401):
			var bk := "物品%d" % bi
			if int(pb2.get(bk, -1)) == 174:
				pb2["物品数量%d" % bi] = new_gold
				break
		payload["event_ctx"] = ectx_d
		return {
			"ok": true,
			"payload": payload,
			"curse": next_curse,
			"remaining": maxi(0, MAX_CICADA_USES - used_ins),
			"gold_lost": old_gold - new_gold,
		}
	return {"ok": true, "payload": payload, "curse": next_rev, "remaining": maxi(0, MAX_CICADA_USES - used_ins), "gold_lost": 0}

## 退出休眠暂存（仅用于下线防丢，下次读完即焚毁，不可 SL）
static func save_exit_suspend(payload: Dictionary, thumb: Image = null) -> bool:
	var ok := SaveSystemScript.save_slot(IRONMAN_EXIT_SLOT, payload)
	if ok and thumb != null:
		SaveSystemScript.save_slot_thumb(IRONMAN_EXIT_SLOT, thumb)
	return ok

static func consume_exit_suspend() -> Dictionary:
	if not SaveSystemScript.has_slot(IRONMAN_EXIT_SLOT):
		return {}
	var payload := SaveSystemScript.load_slot(IRONMAN_EXIT_SLOT)
	SaveSystemScript.delete_slot(IRONMAN_EXIT_SLOT)
	return payload

# ==============================================================================
# 战斗钩子（集中提供给 battle_rules.gd / battle_scene.gd / skill_power_rules.gd）
# ==============================================================================

## 高转真元压制低转凡蛊：每高 1 转，威力 +10%
static func skill_rank_power_mul(skill_id: int, base: Dictionary) -> float:
	if not is_fangyuan(base) or not is_gu_skill(skill_id):
		return 1.0
	var r := current_rank(base)
	var sr := int(SKILL_RANK.get(skill_id, 1))
	var diff := maxi(0, r - sr)
	return 1.0 + 0.10 * float(diff)

## 高转真元压制低转凡蛊：每高 1 转，真元消耗 -15%（最低降至 40%）
static func skill_mp_cost_mul(skill_id: int, base: Dictionary) -> float:
	if not is_fangyuan(base) or not is_gu_skill(skill_id):
		return 1.0
	var r := current_rank(base)
	var sr := int(SKILL_RANK.get(skill_id, 1))
	var diff := maxi(0, r - sr)
	return maxf(0.40, 1.0 - 0.15 * float(diff))

## 炼天态/大爱态攻击倍率
static func attack_damage_mul(u: Dictionary, base: Dictionary) -> float:
	var pid := int(u.get("person_id", -1))
	if not is_fangyuan_unit(pid, base):
		# 敌方在「天意狙击」期间获得 +8% 攻防压迫
		if String(u.get("team", "")) != "ally" and is_fangyuan(base) and int(base.get("天意狙击战数", 0)) > 0:
			return 1.08
		return 1.0
	var rp: Dictionary = u.get("raw_props", {}) if u.get("raw_props", null) is Dictionary else {}
	if morality_mode(rp) == "炼天态":
		return 1.12
	return 1.0

## 防御减伤倍率（玉皮蛊 / 天蓬蛊 / 大爱态 / 敌方天意狙击）
static func incoming_damage_mul(u: Dictionary, base: Dictionary) -> float:
	var pid := int(u.get("person_id", -1))
	if not is_fangyuan_unit(pid, base):
		if String(u.get("team", "")) != "ally" and is_fangyuan(base) and int(base.get("天意狙击战数", 0)) > 0:
			return 0.92
		return 1.0
	var mul := 1.0
	var rp: Dictionary = u.get("raw_props", {}) if u.get("raw_props", null) is Dictionary else {}
	if morality_mode(rp) == "大爱态":
		mul *= 0.88
	var owned: Array = base.get("方源已获蛊", []) if base.get("方源已获蛊", null) is Array else []
	if 335 in owned:
		mul *= 0.92
	if 341 in owned:
		mul *= 0.85
	return maxf(0.55, mul)

## 暴击 / 闪避修正（黑棺厄运每层 -5，绝不废面板）
static func crit_rate_delta(u: Dictionary, base: Dictionary) -> int:
	if not is_fangyuan_unit(int(u.get("person_id", -1)), base):
		return 0
	var curse := clampi(int(base.get("黑棺厄运", 0)), 0, 3)
	return -5 * curse

static func dodge_rate_delta(u: Dictionary, base: Dictionary) -> int:
	if not is_fangyuan_unit(int(u.get("person_id", -1)), base):
		return 0
	var curse := clampi(int(base.get("黑棺厄运", 0)), 0, 3)
	return -5 * curse

## 移动格数加成（电翼蛊 +2）
static func move_bonus(u: Dictionary, base: Dictionary) -> int:
	if not is_fangyuan_unit(int(u.get("person_id", -1)), base):
		return 0
	var owned: Array = base.get("方源已获蛊", []) if base.get("方源已获蛊", null) is Array else []
	return 2 if (337 in owned) else 0

## 集气速度修正（电翼蛊 +3；敌方天意狙击 +2）
static func atb_speed_bonus(u: Dictionary, base: Dictionary) -> int:
	if not is_fangyuan(base):
		return 0
	var pid := int(u.get("person_id", -1))
	if is_fangyuan_unit(pid, base):
		var owned: Array = base.get("方源已获蛊", []) if base.get("方源已获蛊", null) is Array else []
		return 3 if (337 in owned) else 0
	if String(u.get("team", "")) != "ally" and int(base.get("天意狙击战数", 0)) > 0:
		return 2
	return 0

## 每时序空窍真元自动恢复（酒虫 +15，随转数递增）
static func tick_essence_regen(u: Dictionary, base: Dictionary) -> int:
	if not is_fangyuan_unit(int(u.get("person_id", -1)), base):
		return 0
	var r := current_rank(base)
	var owned: Array = base.get("方源已获蛊", []) if base.get("方源已获蛊", null) is Array else []
	var regen := r * 2
	if 333 in owned:
		regen += 8 + r * 2
	return regen

## 特定蛊术附带吸血比例（血月刃 18%、血海焚天 28%、血魂寂灭 30%）
static func skill_lifesteal_ratio(skill_id: int) -> float:
	match skill_id:
		185: return 0.18
		192: return 0.28
		195: return 0.30
	return 0.0

## 特定蛊术附带额外气攻（全意蛊/落魄蛊/杀招）
static func skill_extra_qi_attack(skill_id: int, u: Dictionary, base: Dictionary) -> int:
	var extra := 0
	match skill_id:
		183: extra = 260
		186: extra = 520
		189: extra = 1100
		190: extra = 950
		191: extra = 1350
		192: extra = 1200
		193: extra = 1800
		194: extra = 2000
		195: extra = 2200
	var rp: Dictionary = u.get("raw_props", {}) if u.get("raw_props", null) is Dictionary else {}
	if is_fangyuan_unit(int(u.get("person_id", -1)), base) and morality_mode(rp) == "炼天态":
		extra += 600
	return extra

## 战后结算（推进天意狙击倒计时 + 同步境界与蛊术）
static func on_battle_finished(ctx: Variant, win: bool) -> Array[String]:
	if not is_fangyuan_ctx(ctx):
		return []
	var notes: Array[String] = []
	if win:
		var hw := int(ctx.base.get("天意狙击战数", 0))
		if hw > 0:
			hw -= 1
			ctx.base["天意狙击战数"] = hw
			if hw == 0:
				notes.append("渡过三战险关，天意狙击已然消散！")
			else:
				notes.append("天意狙击余 %d 战。" % hw)
	notes.append_array(sync_fangyuan_state(ctx))
	return notes

## 探索与状态栏显示的紧凑状态摘要
static func hud_summary(base: Dictionary, person: Dictionary = {}) -> String:
	var r := current_rank(base)
	var rem := remaining_cicada_inscriptions(base)
	var anchor := "有锚" if has_active_anchor(base) else "无锚"
	var curse := int(base.get("黑棺厄运", 0))
	var hw := int(base.get("天意狙击战数", 0))
	var parts: PackedStringArray = PackedStringArray([
		rank_short(r),
		"春秋蝉 %d/%d(%s)" % [rem, MAX_CICADA_USES, anchor],
	])
	if curse > 0:
		parts.append("黑棺%d层" % curse)
	if hw > 0:
		parts.append("天意%d战" % hw)
	if not person.is_empty():
		parts.append(morality_mode(person))
	return " · ".join(parts)
