## 大地图菜单的非 UI 语义层（Round 16）
## 纯逻辑：直接读写 EventContext，不依赖场景树，便于无头探针与 Explore 复用。
## 对照原版（只读参考 dream_v2_zh.lua）：
##   · Menu_Doctor / ExecDoctor         L13141-13190 / L96810-96862
##   · Menu_DecPoison / ExecDecPoison   L13191-13249
##   · Menu_TZDY                        L7578-7632 / L7652-7713（大地图菜单版本）
##   · Menu_WPZL                        L6832-7005
extends RefCounted

const Rules := preload("res://scripts/battle/battle_rules.gd")

## 原版 CC.TeamNum / CC.MyThingNum（dream_v2_zh.lua:56316-56317）
const TEAM_NUM := 15
const MY_THING_NUM := 400
## Menu_TZDY 不允许调整位置的固定队友（L7590-7592）
const TZDY_LOCKED := [144, 145, 146, 147, 148, 586, 587, 615]

# ---------------------------------------------------------------- 选人条目（供 MenuPanelTeam）

static func _entry(ctx: Variant, pid: int, slot: int, label: String) -> Dictionary:
	return {"name": ctx.person_name(pid), "label": label, "enabled": true, "slot": slot}

## Menu_Doctor 第一步：队伍里 医疗能力 >= 20 的人（姓名 + 医疗能力，%-10s%4d）
static func doctor_actor_entries(ctx: Variant) -> Array:
	var out: Array = []
	for i in range(1, TEAM_NUM + 1):
		var pid: int = ctx.party_at(i)
		if pid < 0:
			continue
		var heal: int = ctx.attrib(pid, "医疗能力")
		if heal >= 20:
			out.append(_entry(ctx, pid, i, "%-10s%4d" % [ctx.person_name(pid), heal]))
	return out

## Menu_Doctor 第二步：全部在队成员（姓名 + 生命/生命最大值，%-10s%4d/%4d）
static func doctor_target_entries(ctx: Variant) -> Array:
	var out: Array = []
	for i in range(1, TEAM_NUM + 1):
		var pid: int = ctx.party_at(i)
		if pid < 0:
			continue
		out.append(_entry(ctx, pid, i, "%-10s%4d/%4d" % [
			ctx.person_name(pid), ctx.attrib(pid, "生命"), ctx.attrib(pid, "生命最大值")]))
	return out

## Menu_DecPoison 第一步：队伍里 解毒能力 >= 20 的人（姓名 + 解毒能力，%-10s%4d）
static func dec_poison_actor_entries(ctx: Variant) -> Array:
	var out: Array = []
	for i in range(1, TEAM_NUM + 1):
		var pid: int = ctx.party_at(i)
		if pid < 0:
			continue
		var jd: int = ctx.attrib(pid, "解毒能力")
		if jd >= 20:
			out.append(_entry(ctx, pid, i, "%-10s%4d" % [ctx.person_name(pid), jd]))
	return out

## Menu_DecPoison 第二步：全部在队成员（姓名 + 中毒程度，%-10s%5d）
static func dec_poison_target_entries(ctx: Variant) -> Array:
	var out: Array = []
	for i in range(1, TEAM_NUM + 1):
		var pid: int = ctx.party_at(i)
		if pid < 0:
			continue
		out.append(_entry(ctx, pid, i, "%-10s%5d" % [
			ctx.person_name(pid), ctx.attrib(pid, "中毒程度")]))
	return out

## Menu_TZDY 选人：仅 队伍3 > 0（至少三人）才开放；id > 0（主角 0 不在列表）、
## 非 TZDY_LOCKED、且 生命 > 0。返回原版 1 基槽位（保留隐藏槽的原始下标）。
static func team_sort_entries(ctx: Variant, exclude_slot: int = -1) -> Array:
	if ctx.party_at(3) <= 0:
		return []
	var out: Array = []
	for i in range(1, TEAM_NUM + 1):
		if i == exclude_slot:
			continue
		var pid: int = ctx.party_at(i)
		if pid <= 0:
			continue
		if TZDY_LOCKED.has(pid):
			continue
		if ctx.attrib(pid, "生命") <= 0:
			continue
		out.append(_entry(ctx, pid, i, ctx.person_name(pid)))
	return out

# ---------------------------------------------------------------- 医疗 / 解毒

static func _in_team(ctx: Variant, pid: int) -> bool:
	for i in range(1, TEAM_NUM + 1):
		if ctx.party_at(i) == pid:
			return true
	return false

## 原版 AddPersonAttrib 的夹取（生命=生命最大值、体力=100）；返回实际变化
static func _add_attr(ctx: Variant, pid: int, key: String, delta: int, cap: int) -> int:
	var old: int = ctx.attrib(pid, key)
	var nv: int = clampi(old + delta, 0, maxi(0, cap))
	ctx.set_attrib(pid, key, nv)
	return nv - old

## Menu_Doctor 执行段（L13181-13185）：
##   num = ExecDoctor(id1, id2)；num > 0 → 施术者 体力 -2；提示「<名> 生命增加 <num>」
## 原版大地图态（JY.Status != GAME_WMAP）不走 WAR.PYZ / WAR.DOCJC 分支。
## opts 原样交给 Rules.exec_doctor（rnd5_override 等用于确定性测试）。
static func exec_doctor(ctx: Variant, actor_pid: int, target_pid: int, opts: Dictionary = {}) -> Dictionary:
	if actor_pid < 0 or target_pid < 0:
		return {"ok": false, "executed": false, "healed": 0, "ns_reduced": 0,
			"stamina_spent": 0, "message": "", "reason": "人物编号无效"}
	var actor := {
		"stamina": ctx.attrib(actor_pid, "体力"),
		"heal": ctx.attrib(actor_pid, "医疗能力"),
	}
	var hp_old: int = ctx.attrib(target_pid, "生命")
	var max_hp: int = ctx.attrib(target_pid, "生命最大值")
	var hp_div: int = 1 if ctx.attrib(target_pid, "血量翻倍") == 1 else 2
	var target := {
		"hurt_deg": ctx.attrib(target_pid, "受伤程度"),
		"hp": hp_old,
		"max_hp": max_hp,
		"hp_mult": hp_div,
	}
	var ropts: Dictionary = opts.duplicate()
	if not ropts.has("doc_bonus"):
		ropts["doc_bonus"] = 0
	if not ropts.has("target_in_team"):
		ropts["target_in_team"] = _in_team(ctx, target_pid)
	if not ropts.has("match_zj"):
		ropts["match_zj"] = Rules.match_zj(target_pid, ctx.base)
	var res: Dictionary = Rules.exec_doctor(actor, target, ropts)
	var executed: bool = bool(res.get("ok", false))
	var healed: int = int(res.get("healed", 0)) if executed else 0
	var ns_red: int = 0
	if executed:
		# 原版先写受伤程度再写生命；生命被 AddPersonAttrib 夹在 [0, 生命最大值]
		var hurt_old: int = ctx.attrib(target_pid, "受伤程度")
		var hurt_new: int = clampi(int(target.get("hurt_deg", hurt_old)), 0, 100)
		ctx.set_attrib(target_pid, "受伤程度", hurt_new)
		ns_red = hurt_old - hurt_new
		var hp_new: int = clampi(int(target.get("hp", hp_old)), 0, maxi(0, max_hp))
		ctx.set_attrib(target_pid, "生命", hp_new)
		healed = hp_new - hp_old
	var spent := 0
	if healed > 0:
		spent = -_add_attr(ctx, actor_pid, "体力", -2, 100)
	var pname: String = ctx.person_name(target_pid)
	var msg := "%s 生命增加 %d" % [pname, healed]
	return {
		"ok": true, "executed": executed, "healed": healed, "ns_reduced": ns_red,
		"stamina_spent": spent, "message": msg,
		"reason": String(res.get("reason", "")),
	}

## Menu_DecPoison 执行段（L13231-13234）：
##   num = ExecDecPoison(id1, id2)；提示「<名> 中毒程度减少 <num>」
static func exec_dec_poison(ctx: Variant, actor_pid: int, target_pid: int, opts: Dictionary = {}) -> Dictionary:
	if actor_pid < 0 or target_pid < 0:
		return {"ok": false, "executed": false, "cured": 0, "message": "", "reason": "人物编号无效"}
	var actor := {"antidote": ctx.attrib(actor_pid, "解毒能力")}
	var poison_old: int = ctx.attrib(target_pid, "中毒程度")
	var target := {"poison_deg": poison_old}
	var res: Dictionary = Rules.exec_dec_poison(actor, target, opts)
	var executed: bool = bool(res.get("ok", false))
	var cured := 0
	if executed:
		var poison_new: int = clampi(int(target.get("poison_deg", poison_old)), 0, 100)
		ctx.set_attrib(target_pid, "中毒程度", poison_new)
		cured = poison_old - poison_new
	var msg := "%s 中毒程度减少 %d" % [ctx.person_name(target_pid), cured]
	return {
		"ok": true, "executed": executed, "cured": cured, "message": msg,
		"reason": String(res.get("reason", "")),
	}

# ---------------------------------------------------------------- 队伍排序

## Menu_TZDY 交换段（L7618-7629）：交换 slot_a（首次选中）与 slot_b（第二次选中）。
## 原版 m1 = 队伍[slot_b]，m2 = 队伍[slot_a]；交换后提示「m2 和 m1 交换了位置。」
## TalkEx 的头像参数传的是 Person[m2]["头像代号"]，ishead=1。
static func swap_team_slots(ctx: Variant, slot_a: int, slot_b: int) -> Dictionary:
	if slot_a < 1 or slot_a > TEAM_NUM or slot_b < 1 or slot_b > TEAM_NUM:
		return {"ok": false, "changed": false, "message": ""}
	if slot_a == slot_b:
		return {"ok": true, "changed": false, "message": ""}
	var m1: int = ctx.party_at(slot_b)
	var m2: int = ctx.party_at(slot_a)
	ctx.set_party_at(slot_a, m1)
	ctx.set_party_at(slot_b, m2)
	var n1: String = ctx.person_name(m1) if m1 >= 0 else ""
	var n2: String = ctx.person_name(m2) if m2 >= 0 else ""
	var head: int = int(ctx.person(m2).get("头像代号", 0)) if m2 >= 0 else 0
	return {
		"ok": true, "changed": true,
		"slot_a": slot_a, "slot_b": slot_b, "m1": m1, "m2": m2,
		"speaker_head": head, "speaker_name": n2,
		"message": "Ｇ%sＷ 和 Ｇ%sＷ 交换了位置。" % [n2, n1],
	}

# ---------------------------------------------------------------- 物品整理（Menu_WPZL）

static func _rec_int(rec: Dictionary, key: String, fallback: int) -> int:
	var v: Variant = rec.get(key, null)
	if v is int or v is float:
		return int(v)
	if v is String and str(v).is_valid_int():
		return int(str(v))
	return fallback

## wp 重映射（L6855-6872）：96→13.1、223→13.2、174→143.5（原版浮点比较口径）
static func _wp_id(tid: int) -> float:
	if tid == 96:
		return 13.1
	if tid == 223:
		return 13.2
	if tid == 174:
		return 143.5
	return float(tid)

static func _skill_atk10(ctx: Variant, wg_id: int) -> int:
	var rec_v: Variant = ctx.wugongs.get(wg_id, {})
	if rec_v is Dictionary:
		return _rec_int(rec_v as Dictionary, "攻击力10", 0)
	return 0

## 第一段比较（L6846-6928 + flat 9572-9620）：按 未知5 / 编号重映射 / 练出武功攻击力10
static func _wp_need_swap_1(ctx: Variant, tid1: int, tid2: int) -> bool:
	var t1: Dictionary = ctx.things.get(tid1, {}) if ctx.things.get(tid1, null) is Dictionary else {}
	var t2: Dictionary = ctx.things.get(tid2, {}) if ctx.things.get(tid2, null) is Dictionary else {}
	var wg1: int = _rec_int(t1, "练出武功", -1)
	var wg2: int = _rec_int(t2, "练出武功", -1)
	var wz1: int = _rec_int(t1, "未知5", -1)
	var wz2: int = _rec_int(t2, "未知5", -1)
	var wp1: float = _wp_id(tid1)
	var wp2: float = _wp_id(tid2)
	if wz2 < 0:
		if wz1 >= 0:
			return true
		if wz1 < 0 and wp2 < wp1:
			return true
		# 其余落到 label_16；wz1 < 0 时不会换位
		return false
	if wz1 >= 0:
		if wz2 < wz1:
			return true
		if wz1 == wz2 and wg1 != -1 and wg2 != -1:
			if _skill_atk10(ctx, wg2) < _skill_atk10(ctx, wg1):
				return true
	return false

## 第二段比较（L6929-6998 + flat 9453-9513）：按 装备类型 / (辅助装备轻功、其余攻防轻之和) 降序
static func _wp_need_swap_2(ctx: Variant, tid1: int, tid2: int) -> bool:
	var t1: Dictionary = ctx.things.get(tid1, {}) if ctx.things.get(tid1, null) is Dictionary else {}
	var t2: Dictionary = ctx.things.get(tid2, {}) if ctx.things.get(tid2, null) is Dictionary else {}
	var zb1: int = _rec_int(t1, "装备类型", -1)
	var zb2: int = _rec_int(t2, "装备类型", -1)
	if zb2 < 0:
		return zb1 >= 0
	if zb1 < 0:
		return false
	if zb2 < zb1:
		return true
	if zb1 != zb2:
		return false
	if zb1 == 2:
		var qg1: int = _rec_int(t1, "加轻功", 0)
		var qg2: int = _rec_int(t2, "加轻功", 0)
		return qg2 < qg1
	var max1: int = _rec_int(t1, "加攻击力", 0) + _rec_int(t1, "加防御力", 0) + _rec_int(t1, "加轻功", 0)
	var max2: int = _rec_int(t2, "加攻击力", 0) + _rec_int(t2, "加防御力", 0) + _rec_int(t2, "加轻功", 0)
	return max2 < max1

static func _swap_bag(ctx: Variant, a: int, b: int) -> void:
	var id_a: int = ctx.bag_id_at(a)
	var cnt_a: int = ctx.bag_count_at(a)
	ctx.set_bag_at(a, ctx.bag_id_at(b), ctx.bag_count_at(b))
	ctx.set_bag_at(b, id_a, cnt_a)

## Menu_WPZL（L6832-7005）：冒泡整理行囊。外层 i=1..400，每轮先跑一遍第一段比较、
## 再跑一遍第二段比较；整轮无交换即停。空槽（id<0）不参与比较也不移动。
## 返回 {"ok": true, "swaps": int, "messages": ["行囊整理完毕"]}。
static func organize_bag(ctx: Variant) -> Dictionary:
	var swaps := 0
	for pass_i in range(1, MY_THING_NUM + 1):
		var moved := false
		# 原版内层上界为 MyThingNum - i + 1（比较 j 与 j+1）；j+1 不得越过 MyThingNum
		var bound: int = mini(MY_THING_NUM - 1, MY_THING_NUM - pass_i + 1)
		if bound < 1:
			break
		for j in range(1, bound + 1):
			var a: int = ctx.bag_id_at(j)
			var b: int = ctx.bag_id_at(j + 1)
			if a >= 0 and b >= 0 and _wp_need_swap_1(ctx, a, b):
				_swap_bag(ctx, j, j + 1)
				swaps += 1
				moved = true
		for j in range(1, bound + 1):
			var a2: int = ctx.bag_id_at(j)
			var b2: int = ctx.bag_id_at(j + 1)
			if a2 >= 0 and b2 >= 0 and _wp_need_swap_2(ctx, a2, b2):
				_swap_bag(ctx, j, j + 1)
				swaps += 1
				moved = true
		if not moved:
			break
	return {"ok": true, "swaps": swaps, "messages": ["行囊整理完毕"]}
