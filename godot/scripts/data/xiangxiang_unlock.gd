## 畅想主角 1～6 阶科技树解锁与进度管理（原版 TechTree / _t1 / _t2 / ClearData.tree1）。
## 默认按原版进度从 1 阶逐步通关解锁；提供无损「一键解锁全部」开关与「回退/重置」支持。
## 持久化位置：user://clear_data.json（真实通关列表 cleared_ids 与作弊开关 unlock_all 分开存放，可随时切换恢复）。
class_name XiangxiangUnlock
extends RefCounted

const SAVE_PATH := "user://clear_data.json"

## 原版 TechTree（src: dream_v2_zh.lua:61886-61915）：29 条解锁链，列索引 0..5 对应 1..6 阶。
## 隐藏角色（如 684 古月方源）不列入常规科技树，须通过特定彩蛋条件（标准主角姓名栏输入「古月方源」）单独解锁。
const SECRET_ROLE_IDS := [684]
const TECH_TREE := [
	[[4, 72, 569, 572], [565, 570], [2, 3, 564, 567], [1, 568], [566]],
	[[96, 589], [97, 595], [37], [680]],
	[[115], [118], [117], [116], [49]],
	[[674], [149]],
	[[400], [70], [112], [114]],
	[[105], [51], [113, 76]],
	[[99, 100, 44, 45], [46], [103]],
	[[63], [78], [56], [55, 57]],
	[[130, 131, 132, 133, 134, 135, 136], [55], [624]],
	[[90, 681], [47], [48, 104], [50, 69]],
	[[81, 121, 122], [98], [102], [65], [53]],
	[[645], [67], [61], [60], [129, 607]],
	[[123, 124, 125, 126, 127, 128, 68], [64], [129], [679]],
	[[644], [616, 649], [161], [59, 597], [579, 607, 58], [596]],
	[[157, 158, 159, 160, 84, 652], [646], [62]],
	[[627, 628], [626], [625], [592]],
	[[86, 139, 150, 598], [604, 683, 600], [87, 563], [71, 588]],
	[[20, 21, 23, 24, 682], [22], [575, 19, 149], [140], [27, 596]],
	[[142, 143, 29, 106, 79], [36], [35], [596]],
	[[25, 28, 31, 32, 33, 34], [73, 561], [26, 35], [27]],
	[[151, 153, 154, 74, 155], [80], [670, 152], [75]],
	[[162, 163, 43, 41, 42], [93, 164, 578], [85], [39, 40], [38], [680]],
	[[7, 8, 107, 108, 109, 166, 574], [629], [18, 6], [646, 5]],
	[[16, 17, 12, 173, 174, 175], [14, 15, 66, 638], [13, 10, 11]],
	[[170], [673], [169], [672], [585]],
	[[82, 171, 172, 675, 677, 678], [562, 676], [9], [5]],
	[[91, 176, 182, 188, 184], [83, 186], [185], [54, 669]],
	[[88, 89, 594], [77], [189, 624]],
	[[138], [590], [624]],
]

## 原版 _t1 额外前置表（src: dream_v2_zh.lua:1536-1557）
const REQ_OVERRIDES := {
	5: [18, 9],
	9: [13],
	27: [19, 26],
	35: [36, 73],
	50: [104],
	58: [59, 646],
	62: [646],
	64: [67],
	69: [48],
	70: [400, 99],
	114: [113, 50, 103],
	129: [60, 64],
	149: [575],
	556: [159, 44, 163, 188],
	566: [564],
	607: [59, 60],
	624: [77, 590, 625, 681, 683],
	646: [6],
	679: [607, 129],
	680: [38, 37],
}

## 原版 _t2 阶数覆写表（src: dream_v2_zh.lua:1558-1582）
const TIER_OVERRIDES := {
	5: 6, 9: 5, 27: 6, 35: 5, 50: 5, 55: 5, 58: 5, 62: 5,
	64: 4, 69: 4, 70: 3, 112: 4, 114: 6, 129: 5, 149: 4,
	556: 6, 566: 5, 596: 6, 607: 5, 624: 6, 646: 4, 679: 6, 680: 6,
}

static var _loaded: bool = false
static var _cleared_ids: Array[int] = []
static var _backup_cleared_ids: Array[int] = []
static var _secret_unlocked_ids: Array[int] = []
static var _unlock_all: bool = false
static var _role_tier_cache: Dictionary = {}
static var _tier1_cache: Dictionary = {}
static var _in_tree_cache: Dictionary = {}

static func _ensure_caches() -> void:
	if not _role_tier_cache.is_empty():
		return
	for chain in TECH_TREE:
		for col_idx in (chain as Array).size():
			var col: Array = (chain as Array)[col_idx]
			for pid_v in col:
				var pid := int(pid_v)
				_in_tree_cache[pid] = true
				if col_idx == 0:
					_tier1_cache[pid] = true
				if not _role_tier_cache.has(pid):
					_role_tier_cache[pid] = col_idx + 1
	for pid_k in TIER_OVERRIDES:
		_role_tier_cache[int(pid_k)] = int(TIER_OVERRIDES[pid_k])

static func load_state(force: bool = false) -> void:
	_ensure_caches()
	if _loaded and not force:
		return
	_loaded = true
	_cleared_ids.clear()
	_backup_cleared_ids.clear()
	_secret_unlocked_ids.clear()
	_unlock_all = false
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed
	_unlock_all = bool(d.get("unlock_all", false))
	var cl: Variant = d.get("cleared_ids", [])
	if cl is Array:
		for x in (cl as Array):
			var pid := int(x)
			if pid > 0 and not (pid in _cleared_ids):
				_cleared_ids.append(pid)
	var bk: Variant = d.get("backup_cleared_ids", [])
	if bk is Array:
		for x in (bk as Array):
			var pid := int(x)
			if pid > 0 and not (pid in _backup_cleared_ids):
				_backup_cleared_ids.append(pid)
	var sec: Variant = d.get("secret_unlocked_ids", [])
	if sec is Array:
		for x in (sec as Array):
			var pid := int(x)
			if pid > 0 and not (pid in _secret_unlocked_ids):
				_secret_unlocked_ids.append(pid)

static func save_state() -> void:
	var data := {
		"version": 1,
		"unlock_all": _unlock_all,
		"cleared_ids": _cleared_ids,
		"backup_cleared_ids": _backup_cleared_ids,
		"secret_unlocked_ids": _secret_unlocked_ids,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data, "  "))
	f.close()

static func is_secret_role(pid: int) -> bool:
	return pid in SECRET_ROLE_IDS

static func is_secret_unlocked(pid: int) -> bool:
	load_state()
	return pid in _secret_unlocked_ids

static func unlock_secret(pid: int) -> bool:
	load_state()
	if not is_secret_role(pid):
		return false
	if pid in _secret_unlocked_ids:
		return false
	_secret_unlocked_ids.append(pid)
	_secret_unlocked_ids.sort()
	save_state()
	return true

static func set_secret_unlocked_for_tests(pid: int, enabled: bool) -> void:
	load_state()
	if enabled:
		if not (pid in _secret_unlocked_ids):
			_secret_unlocked_ids.append(pid)
	else:
		_secret_unlocked_ids.erase(pid)
	save_state()

static func is_unlock_all() -> bool:
	load_state()
	return _unlock_all

## 无损一键解锁开关：开启时全部角色可选；关闭时立刻回退到真实通关进度（不会删 cleared_ids）。
static func set_unlock_all(enabled: bool) -> void:
	load_state()
	_unlock_all = enabled
	save_state()

static func get_cleared_ids() -> Array[int]:
	load_state()
	return _cleared_ids.duplicate()

static func has_backup_progress() -> bool:
	load_state()
	return not _backup_cleared_ids.is_empty()

## 记录一次畅想角色通关（供 instruct_62 结局结算调用）。
static func record_clear(clone_pid: int) -> bool:
	load_state()
	if clone_pid <= 0:
		return false
	if clone_pid in _cleared_ids:
		return false
	_cleared_ids.append(clone_pid)
	_cleared_ids.sort()
	save_state()
	return true

## 回退解锁进度至仅一阶初始状态，并保留一份备份以便随时恢复。
static func reset_to_tier1() -> void:
	load_state()
	if not _cleared_ids.is_empty():
		_backup_cleared_ids = _cleared_ids.duplicate()
	_cleared_ids.clear()
	_unlock_all = false
	save_state()

## 恢复上次被「回退至一阶」清空前的真实通关进度。
static func restore_backup_progress() -> bool:
	load_state()
	if _backup_cleared_ids.is_empty():
		return false
	_cleared_ids = _backup_cleared_ids.duplicate()
	_backup_cleared_ids.clear()
	save_state()
	return true

## 角色是否处于科技树中（不在科技树里的其余 NPC 角色，在「一键解锁」时开放，正常模式下按未解锁或自由处理）。
static func is_in_tree(pid: int) -> bool:
	_ensure_caches()
	return _in_tree_cache.has(pid)

## 角色原生阶数（1..6）；未列入科技树的 NPC 返回 1（如有 _t2 覆写取覆写值）。
static func role_tier(pid: int) -> int:
	_ensure_caches()
	return clampi(int(_role_tier_cache.get(pid, 1)), 1, 6)

static func _check_extra_req(cid: int, unlocked: Array[int]) -> bool:
	if cid == 596:
		var count := 0
		for req in [58, 140, 35]:
			if req in unlocked:
				count += 1
		return count >= 2
	if cid == 55:
		var has_jg := false
		for req in [130, 131, 132, 133, 134, 135, 136]:
			if req in unlocked:
				has_jg = true
				break
		return has_jg and (56 in unlocked) and (69 in unlocked)
	if REQ_OVERRIDES.has(cid):
		for req in REQ_OVERRIDES[cid]:
			if not (int(req) in unlocked):
				return false
		return true
	return true

## 原版 _f3(tid, ClearData.tree1) 判定；隐藏角色需单独彩蛋解锁（不受一键解锁影响）。
static func is_unlocked(pid: int) -> bool:
	load_state()
	if is_secret_role(pid):
		return pid in _secret_unlocked_ids
	if _unlock_all:
		return true
	if _tier1_cache.has(pid):
		return true
	if not _in_tree_cache.has(pid):
		return false
	for chain in TECH_TREE:
		var arr: Array = chain
		for col_idx in range(arr.size() - 1):
			var next_col: Array = arr[col_idx + 1]
			if not (pid in next_col):
				continue
			var parent_col: Array = arr[col_idx]
			var parent_cleared := false
			for p_v in parent_col:
				if int(p_v) in _cleared_ids:
					parent_cleared = true
					break
			if parent_cleared and _check_extra_req(pid, _cleared_ids):
				return true
	return false

## 返回未解锁提示（列出所需前置角色 ID/名；仅在未解锁时用于右栏说明）。
static func unlock_hint(pid: int, name_lookup: Callable = Callable()) -> String:
	load_state()
	if is_secret_role(pid):
		return "隐藏异界人物（已解锁）" if is_secret_unlocked(pid) else "隐藏人物（在标准主角姓名栏输入「古月方源」解锁）"
	if is_unlocked(pid):
		return "已解锁（%d阶）" % role_tier(pid)
	var fmt := func(id: int) -> String:
		if name_lookup.is_valid():
			var nm := String(name_lookup.call(id))
			if not nm.is_empty():
				return "%s(#%d)" % [nm, id]
		return "#%d" % id
	if not _in_tree_cache.has(pid):
		return "非常规畅想角色（不在原版科技树内，需开启「一键解锁全部」后可选）"
	var parts: Array[String] = []
	if pid == 596:
		parts.append("需通关 %s / %s / %s 中至少 2 位" % [fmt.call(58), fmt.call(140), fmt.call(35)])
	elif pid == 55:
		parts.append("需通关 [130..136] 任一 + %s + %s" % [fmt.call(56), fmt.call(69)])
	else:
		var parents: Array[String] = []
		for chain in TECH_TREE:
			var arr: Array = chain
			for col_idx in range(arr.size() - 1):
				if pid in arr[col_idx + 1]:
					for p_v in arr[col_idx]:
						var lbl: String = fmt.call(int(p_v))
						if not (lbl in parents):
							parents.append(lbl)
		if not parents.is_empty():
			parts.append("前置任一：" + " / ".join(PackedStringArray(parents.slice(0, 6))) + (" 等" if parents.size() > 6 else ""))
		if REQ_OVERRIDES.has(pid):
			var reqs: Array[String] = []
			for r in REQ_OVERRIDES[pid]:
				reqs.append(fmt.call(int(r)))
			parts.append("另需全部通关：" + "、".join(PackedStringArray(reqs)))
	return ("未解锁（%d阶）· " % role_tier(pid)) + ("；".join(PackedStringArray(parts)) if not parts.is_empty() else "需通关前置角色") + "。也可点击「一键解锁全部」直接体验。"

## 仅在无头测试中使用：清空缓存并重新读取。
static func reload_for_tests() -> void:
	_loaded = false
	load_state(true)
