extends RefCounted
## UseThingEffect(id, personid_2, amount)（物品效果结算）
## src: dream_v2_zh.lua:28070-28557；控制流参照未结构化平坦版 dream_flat.lua:26592-27362 重建。
##
## 契约：setup(ut)；run(id, pid, amount) -> {"ok", "value", "note", "lines", "text"}
##   value = 原版 UseThingEffect 的返回值（非战斗态恒为 1）；text = 结果框文本（已交 ut.draw_box 暂存）。
##   ok=false 表示该分支依赖宿主未接入的数据（WAR.YWMJ / Rogue.Effect / 武功表），
##   此时不修改任何人物或物品状态（所有依赖在 _preflight 里先判定）。
##
## 非战斗态（GAME_SMAP=4 / GAME_MMAP=2）已覆盖：
##   加生命（含 nsjy / 非队伍 190..199 / 辅助装备 319 / RogueID / 上限夹取）
##   加生命最大值 / 加中毒解毒 / 加体力 / 改变内力性质（仅显示行） /
##   加内力、加内力最大值、加攻击力、加防御力、加轻功、加医疗能力、加用毒能力、加解毒能力、
##   加抗毒能力、加拳掌功夫、加御剑能力、加耍刀技巧、加特殊兵器、加暗器技巧、加武学常识、加攻击带毒。
##   （原版 UseThingEffect 不处理 加指法技巧 / 加品德，此处同样不处理。）
##
## 战斗态（GAME_WMAP=5）：委托 ut.apply_battle_pill_effect → 活动 BattleScene → Rules.apply_battle_pill，
##   覆盖 WAR.Drug* 计时与药效、加生命/内伤/血量翻倍/豹胎逆疗、解毒/体力/内力、冰封/灼烧/流血清除；
##   无活动 BattleScene 时如实 ok=false 不改状态。
##
## 本文件内按原版重建的辅助函数：AddPersonAttrib + Get_Attrib_Max_Limit、match_ID / match_BZ /
##   match_ZJ（CheckCouple）、RogueID、justice / evil、Num_of_Neigong、Rnd。
##   单机口径：CC.NetBattle 恒按 0 处理（本工程无联机模式）。

const KF_NUM := 12
## CC.CLDY（dream_v2_zh.lua:58363）
const CLDY_PAIRS := [[607, 129], [592, 593], [155, 156], [556, 556]]
## CC.COUPLEID（dream_v2_zh.lua:58383-58387）
const COUPLE_ID := {143: [144, 145, 146, 147, 148], 155: [615], 585: [586, 587], 592: [615]}
## CC.PersonAttribMax（dream_v2_zh.lua:58451-58480）
const PERSON_ATTRIB_MAX := {
	"经验": 60000, "物品修炼点数": 30000, "修炼点数": 30000, "生命最大值": 999,
	"受伤程度": 100, "中毒程度": 100, "内力最大值": 9999, "体力": 100,
	"攻击力": 520, "防御力": 520, "轻功": 520,
	"医疗能力": 200, "用毒能力": 200, "解毒能力": 200, "抗毒能力": 200,
	"拳掌功夫": 320, "指法技巧": 320, "御剑能力": 320, "耍刀技巧": 320, "特殊兵器": 320,
	"暗器技巧": 300, "武学常识": 200, "冰封程度": 100, "灼烧程度": 100,
	"品德": 120, "实战": 500, "资质": 100, "攻击带毒": 340,
}
## ThingAddAttrib 的调用顺序（dream_v2_zh.lua:28459-28524；生命最大值与毒 单独处理）
const THING_ATTR_AFTER_NEILI := [
	"内力", "内力最大值", "攻击力", "防御力", "轻功", "医疗能力", "用毒能力", "解毒能力", "抗毒能力",
	"拳掌功夫", "御剑能力", "耍刀技巧", "特殊兵器", "暗器技巧", "武学常识", "攻击带毒",
]

var ut: Variant
## 武功 id -> 武功类型（skills.json fields["8"]；12/13 = 内功）
var _skill_type: Dictionary = {}
var _skills_tried: bool = false
var _skills_ok: bool = false

func setup(host: Variant) -> void:
	ut = host

func _fail(note: String) -> Dictionary:
	return {"ok": false, "value": null, "note": note, "lines": [], "text": ""}

# ------------------------------------------------------------------ 主流程

func run(id: int, pid: int, amount: int = 1) -> Dictionary:
	if amount < 0:
		amount = 1
	# 战斗态（GAME_WMAP=5）：整段由 Rules.apply_battle_pill 结算（通过活动 BattleScene 的战场单位）
	if int(ut.ctx.status) == 5:
		var battle_r: Variant = null
		if ut.has_method("apply_battle_pill_effect"):
			battle_r = ut.apply_battle_pill_effect(id, pid, amount)
		if not (battle_r is Dictionary) or not bool((battle_r as Dictionary).get("ok", false)):
			var why: String = "战斗态 UseThingEffect 需要活动战斗场景（WAR.Drug*/内伤/冰封/灼烧/药罐子等）"
			if battle_r is Dictionary and String((battle_r as Dictionary).get("note", "")) != "":
				why = String((battle_r as Dictionary).get("note", why))
			return _fail(why)
		var br: Dictionary = battle_r as Dictionary
		var blines_v: Variant = br.get("lines", [])
		var blines: Array = blines_v as Array if blines_v is Array else []
		var btext: String = String(br.get("text", ""))
		return {
			"ok": true, "value": 1,
			"note": "%s（UseThingEffect 战斗态返回 1）" % btext,
			"lines": blines, "text": btext,
		}
	var pre: String = _preflight(id, pid)
	if pre != "":
		return _fail(pre)

	var lines: Array[String] = []
	lines.append("使用 %s × %d" % [ut.thing_name(id), amount])

	# ---- src: 28270-28433 加生命 > 0 ----
	var add_life: int = ut.thing_int(id, "加生命", 0)
	if add_life > 0:
		var hurt: int = ut.pget(pid, "受伤程度", 0)
		# nsjy = math.modf(加生命 * 受伤程度 / 200) - Rnd(5)
		var nsjy: int = int(float(add_life * hurt) / 200.0) - _rnd(5)
		if _match_id(pid, 67):
			if _justice(pid) - _evil(pid) >= 3:
				nsjy = 0
			# 否则继续走 match_ID(pid, 12) + WAR.YWMJ：_preflight 已对可达情形拦截
		elif _match_id(pid, 12):
			# WAR.YWMJ[pid] == 1 → nsjy = 0；_preflight 已拦截（WAR 未接入）
			pass
		var add: int = add_life - nsjy
		# JY.Status == GAME_WMAP 分支（我方 16/标准8 在场时 add*1.3）只在战斗态，_preflight 已拦截
		if not ut.in_team(pid):
			if add < 200:
				if pid != 61:
					add = 190 + _rnd(10)
		if add <= 0:
			add = 5 + _rnd(5)
		if ut.pget(pid, "辅助装备", -1) == 319:
			add = int(float(add) * 1.1)
		if _rogue_id(pid, 6):
			add = int(float(add) * 1.3)
		var add_2: int = add
		# JY.Status == GAME_WMAP 分支（豹胎易筋丸 / 内伤点数 / 血量翻倍）只在战斗态
		var life_res: Dictionary = _add_person_attrib(pid, "生命", add_2 * amount)
		if int(life_res.get("add", 0)) != 0:
			lines.append(String(life_res.get("show", "")))

	# ---- src: 28459 ThingAddAttrib("生命最大值") ----
	var r_maxhp: Dictionary = _thing_add_attrib(id, pid, "生命最大值", amount)
	if int(r_maxhp.get("add", 0)) != 0:
		lines.append(String(r_maxhp.get("show", "")))

	# ---- src: 28460-28503 加中毒解毒 < 0 ----
	var poison_v: int = ut.thing_int(id, "加中毒解毒", 0)
	if poison_v < 0:
		# 分支：match_ID(638) / match_BZ(9) / (match_ID(2) 且 个人觉醒==11111) → -modf(加中毒解毒)
		#       否则：inteam → 加中毒解毒；不在队 → -100
		var full_cure: bool = _match_id(pid, 638) or _match_bz(pid, 9) \
			or (_match_id(pid, 2) and ut.pget(pid, "个人觉醒", 0) == 11111)
		var delta: int = 0
		if full_cure:
			delta = -poison_v
		elif ut.in_team(pid):
			delta = poison_v
		else:
			delta = -100
		var poison_res: Dictionary = _add_person_attrib(pid, "中毒程度", delta)
		if int(poison_res.get("add", 0)) != 0:
			lines.append(String(poison_res.get("show", "")))

	# ---- src: 28504 ThingAddAttrib("体力") ----
	var r_tili: Dictionary = _thing_add_attrib(id, pid, "体力", amount)
	if int(r_tili.get("add", 0)) != 0:
		lines.append(String(r_tili.get("show", "")))

	# ---- src: 28505-28508 改变内力性质 == 2：只追加一行提示（实际改内力门路在 War_PersonTrainBook）----
	if ut.thing_int(id, "改变内力性质", 0) == 2:
		lines.append("内力门路改为阴阳合一")

	# ---- src: 28509-28524 ThingAddAttrib(...) ----
	for attr_key in THING_ATTR_AFTER_NEILI:
		var one: Dictionary = _thing_add_attrib(id, pid, String(attr_key), amount)
		if int(one.get("add", 0)) != 0:
			lines.append(String(one.get("show", "")))

	# ---- src: 28525-28556 Cls + 结果框（多行：str[0] + 各属性变化）----
	# Cls / ShowScreen / DrawBox / DrawString 属绘制层；宿主用 ut.draw_box(DrawStrBox 语义) 暂存文本，
	# 随后由 UseThing_Type3 的 WaitKey 呈现。
	var parts: PackedStringArray = PackedStringArray(lines)
	var text: String = "\n".join(parts)
	await ut.draw_box(text)
	return {
		"ok": true, "value": 1,
		"note": "%s（UseThingEffect 返回 1）" % "；".join(parts),
		"lines": lines, "text": text,
	}

# ------------------------------------------------------------------ 前置依赖检查

## 返回 "" 表示可完整按原版执行；否则说明为何不能执行（此时未改任何状态）
func _preflight(id: int, pid: int) -> String:
	if ut.thing_int(id, "加生命", 0) > 0:
		# 非战斗态（战斗态在 run() 开头已交给 apply_battle_pill_effect）：
		# match_ID 12 的 WAR.YWMJ 读不到时按 0 处理（Lua nil == 1 为假），
		# RogueID(pid, 6) 用 base 的 Rogue效果/模式/BossRush 判定。
		pass
	if ut.thing_int(id, "加内力最大值", 0) != 0:
		if not _ensure_skills():
			return "加内力最大值需要 Get_Attrib_Max_Limit 的 Num_of_Neigong（JY.Wugong[武功i][\"武功类型\"]）；宿主未提供武功表且 skills.json 读取失败，未执行"
	return ""

# ------------------------------------------------------------------ 属性加法 / 上限（原版重建）

## JY.Thing[id]["加"..s] 非 0 时 AddPersonAttrib(pid, s, 值 * amount)；返回 {"add","show"}
func _thing_add_attrib(id: int, pid: int, key: String, amount: int) -> Dictionary:
	var tv: int = ut.thing_int(id, "加" + key, 0)
	if tv == 0:
		return {"add": 0, "show": ""}
	return _add_person_attrib(pid, key, tv * amount)

## AddPersonAttrib(id, str, value)（dream_v2_zh.lua:23500-23547）：夹 [0, 上限]，返回 {"add","show"}
## 只覆盖物品结算用到的属性；"实战" 的 畅想==143 特殊分支与 参悟点 与本路径无关。
func _add_person_attrib(pid: int, key: String, value: int) -> Dictionary:
	var old: int = ut.pget(pid, key, 0)
	var cap: int = 0
	if key == "生命":
		cap = ut.pget(pid, "生命最大值", 0)
	elif key == "内力":
		cap = ut.pget(pid, "内力最大值", 0)
	elif key == "体力" or key == "受伤程度" or key == "中毒程度" or key == "冰封程度" or key == "灼烧程度":
		cap = 100
	else:
		cap = _attrib_max_limit(pid, key, 0)
	var nv: int = old + value
	if nv < 0:
		nv = 0
	if cap < nv:
		nv = cap
	ut.pset(pid, key, nv)
	var add: int = nv - old
	var show: String = ""
	if add > 0:
		show = "%s 增加 %d" % [key, add]
	elif add < 0:
		show = "%s 减少 %d" % [key, -add]
	return {"add": add, "show": show}

## Get_Attrib_Max_Limit(id, str, flag)（dream_v2_zh.lua:22348-23499；平坦 dream_flat.lua:21174-21543）
func _attrib_max_limit(pid: int, key: String, flag: int = 0) -> int:
	var limit: int = int(PERSON_ATTRIB_MAX.get(key, 9999))
	if key == "内力最大值" or key == "内力":
		var zz: int = ut.pget(pid, "资质", 0)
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
		var limit2: int = base_cap
		if _match_id(pid, 53) or _match_id(pid, 114) or _match_id(pid, 38) or _match_id(pid, 9):
			limit2 = 5499
		var ng: int = 3 if flag == 1 else _num_of_neigong(pid)
		if _match_id(pid, 624) or ng > 2:
			limit2 += 4500
		elif ng == 2:
			limit2 += 3000
		elif ng == 1:
			limit2 += 1500
		# CC.KfNum 恒为 12：武功里有 85/88 且（资质>=50 或 天赋内功对应）→ +300；flag==1 时首个循环项 +300
		for i in range(1, KF_NUM + 1):
			var kfid: int = ut.pget(pid, "武功%d" % i, 0)
			var hit: bool = false
			if kfid == 85:
				if zz >= 50 or ut.pget(pid, "天赋内功", 0) == 85:
					hit = true
			elif kfid == 88:
				if zz >= 50 or ut.pget(pid, "天赋内功", 0) == 88:
					hit = true
			if not hit and flag == 1:
				hit = true
			if hit:
				limit2 += 300
				break
		if _match_id(pid, 58) and flag != 1:
			limit2 -= ut.pget(58, "品德", 0)
		var limit3: int = limit2
		if limit3 < 2999:
			limit3 = 2999
		if limit3 > 9999:
			limit3 = 9999
		if _match_bz(pid, 6):
			limit3 += 1000
		return limit3
	if key == "实战" and _match_id(pid, 50):
		return 700
	if key == "攻击力" and _match_id(pid, 624):
		limit = 620
	if key == "医疗能力" or key == "用毒能力" or key == "解毒能力" or key == "抗毒能力":
		if key == "抗毒能力" and _match_id(pid, 53):
			return 999
		var max_limit: int = limit
		if key == "用毒能力":
			if _match_id(pid, 2) or _match_id(pid, 83) or _match_id(pid, 17) or _match_bz(pid, 9):
				max_limit = maxi(max_limit, 500)
			if _match_id(pid, 25) or _match_id(pid, 176) or _match_bz(pid, 8) or _match_id(pid, 570):
				max_limit = maxi(max_limit, 400)
			if _match_id(pid, 4):
				max_limit = maxi(max_limit, 300)
		elif key == "解毒能力":
			if _match_bz(pid, 9):
				max_limit = maxi(max_limit, 500)
			if _match_bz(pid, 8) or _match_id(pid, 570):
				max_limit = maxi(max_limit, 400)
		elif key == "医疗能力":
			if _match_id(pid, 16) or _match_id(pid, 28) or _match_id(pid, 45):
				max_limit = maxi(max_limit, 500)
			if _match_id(pid, 2) or _match_bz(pid, 8) or _match_id(pid, 570):
				max_limit = maxi(max_limit, 400)
			if _match_id(pid, 85) or _match_bz(pid, 9) or _match_id(pid, 4):
				max_limit = maxi(max_limit, 300)
		return max_limit
	if key == "生命最大值":
		if pid == 625 and not _match_zj(pid):
			var reduction: int = 10 if ut.pget(625, "声望", 0) == 10 else 20
			return limit - ut.pget(625, "个人觉醒", 0) * reduction
		return limit
	return limit

# ------------------------------------------------------------------ 原版判定函数（单机 NetBattle==0 口径）

## match_ID(personid_2, id)（dream_v2_zh.lua:48635）
func _match_id(pid: int, tid: int) -> bool:
	if pid == tid:
		return true
	if pid == 0:
		if ut.base_get("畅想", -1) == tid:
			return true
		return false
	if pid == 615:
		var cx: int = ut.base_get("畅想", -1)
		for pair in CLDY_PAIRS:
			if cx == int(pair[0]) and tid == int(pair[1]):
				return true
		return false
	return false

## match_BZ(personid_2, flag)（dream_v2_zh.lua:48734）；flag<0 等价原版 nil
func _match_bz(pid: int, flag: int = -1) -> bool:
	var std: int = ut.base_get("标准", 0)
	if std > 0:
		if pid == 0:
			if flag < 0:
				return true
			if std == flag:
				return true
			return false
		return false
	return false

## match_ZJ(personid_2)（dream_v2_zh.lua:48776）+ CheckCouple（48791）
func _match_zj(pid: int) -> bool:
	if pid == 0:
		return true
	var cx: int = ut.base_get("畅想", -1)
	if COUPLE_ID.has(cx):
		var arr: Array = COUPLE_ID[cx]
		for v in arr:
			if int(v) == pid:
				return true
	return false

## RogueID(id, num, flag=nil)（dream_v2_zh.lua:53897-53970）
## flag 省略时要求人物在队；模式 >= 2 或 BossRush != 0 时查 base["Rogue效果"]。
func _rogue_id(pid: int, num: int) -> bool:
	if not ut.in_team(pid):
		return false
	if ut.base_get("模式", 0) < 2 and ut.base_get("BossRush", 0) == 0:
		return false
	var eff_v: Variant = ut.ctx.base.get("Rogue效果", [])
	if not (eff_v is Array):
		return false
	for e in eff_v:
		if int(e) == num:
			return true
	return false

## justice(id)（dream_v2_zh.lua:32614；平坦 30763-30813）：14 条正线书
func _justice(_pid: int) -> int:
	var flag: int = 0
	for i in range(1, 15):
		if ut.pget(400 + i, "声望", 0) == 1:
			if ut.has_item(143 + i) or int(ut.ctx.get_s(10, 0, 9, 0)) == 1:
				flag += 1
	return flag

## evil(id)（dream_v2_zh.lua:32659；平坦 30814-30864）：14 条邪线书
func _evil(_pid: int) -> int:
	var flag: int = 0
	for i in range(1, 15):
		if ut.pget(400 + i, "声望", 0) == 2:
			if ut.has_item(143 + i) or int(ut.ctx.get_s(10, 0, 9, 0)) == 1:
				flag += 1
	return flag

## Rnd(i) = math.random(i) - 1（dream_v2_zh.lua:22344）→ 0..i-1
func _rnd(i: int) -> int:
	if i <= 1:
		return 0
	return randi() % i

# ------------------------------------------------------------------ 武功表（Num_of_Neigong 用）

## Num_of_Neigong(id)（dream_v2_zh.lua:49437；平坦 46850-46876）：武功类型 12/13 计为内功
func _num_of_neigong(pid: int) -> int:
	var num: int = 0
	for i in range(1, KF_NUM + 1):
		var kf: int = ut.pget(pid, "武功%d" % i, 0)
		var tp: int = int(_skill_type.get(kf, 0))
		if tp == 12 or tp == 13:
			num += 1
	return num

## 读取武功类型：优先 ctx 的 ContentDB（get_skills），否则直接读 res://assets/content/skills.json。
## skills.json 的 fields["8"] 即 JY.Wugong["武功类型"]（12/13 的 29 条恰为北冥/吸星/九阳/易筋等内功）。
func _ensure_skills() -> bool:
	if _skills_tried:
		return _skills_ok
	_skills_tried = true
	var arr: Array = []
	var db: Variant = null
	if ut != null and ut.ctx != null and ut.ctx.has_method("_content_db"):
		db = ut.ctx._content_db()
	if db != null and db.has_method("get_skills"):
		var raw: Variant = db.call("get_skills")
		if raw is Array:
			arr = raw
	if arr.is_empty():
		var f: FileAccess = FileAccess.open("res://assets/content/skills.json", FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				var s: Variant = (parsed as Dictionary).get("skills", [])
				if s is Array:
					arr = s
	for row in arr:
		if not (row is Dictionary):
			continue
		var rd: Dictionary = row
		var id_s: String = str(rd.get("id", ""))
		if not id_s.is_valid_int():
			continue
		var flds: Variant = rd.get("fields", null)
		if not (flds is Dictionary):
			continue
		var f8: Variant = (flds as Dictionary).get("8", null)
		if f8 is int or f8 is float:
			_skill_type[int(id_s)] = int(f8)
		elif f8 is String and str(f8).is_valid_int():
			_skill_type[int(id_s)] = int(str(f8))
	_skills_ok = not _skill_type.is_empty()
	return _skills_ok
