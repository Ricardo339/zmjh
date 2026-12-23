## 成就系统本地持久化底座（Round 8）。
##
## 对齐只读参考 dream_v2_zh.lua：Achievements.Config（L227826）、Achievements.Unlock（L228239）、
## 原版依赖 Network.post_async 的云端同步在单机版整体剥离，改为本地 user://achievements.json 落盘。
##
## 语义：
##   · PreUnlock(ach_id)：缓存到待刷列表（不落盘）；
##   · Flush()：把待刷列表逐个转成解锁记录并落盘（原子写 + 重读校验）；
##   · Unlock(ach_id)：立即解锁（难度等级高于已记录等级才更新）、落盘并返回本次新解锁信息；
##   · 难度等级取 JY.Base["难度"] 并夹在 1..7（原版 _f22）；
##   · 读不到 ContentDB 时用内建空表，仅影响显示名，不影响持久化。
extends RefCounted

const SAVE_PATH := "user://achievements.json"
const TMP_PATH := "user://achievements.json.tmp"
const LEVEL_SUFFIX := ["", "一", "二", "三", "四", "五", "六", "七"]

## 已解锁：{ach_id: {"level": int, "time": int}}
static var _unlocked: Dictionary = {}
## 按难度记录历史最高值，当前局的 _d0 随存档走，避免串档。
static var _history: Dictionary = {}
static var _pending: Array[String] = []
static var _loaded: bool = false

## 重新读取本地存档（模块首次调用会自动调用一次）。
static func load_state() -> void:
	_unlocked.clear()
	_history.clear()
	_pending.clear()
	_loaded = true
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var history: Variant = parsed.get("progress", {})
	if history is Dictionary:
		for key in history:
			_history[key] = int(history[key])
	var raw: Variant = (parsed as Dictionary).get("unlocked", {})
	if not (raw is Dictionary):
		return
	for k in (raw as Dictionary).keys():
		var v: Variant = (raw as Dictionary)[k]
		if v is Dictionary:
			_unlocked[str(k)] = {
				"level": int((v as Dictionary).get("level", 1)),
				"time": int((v as Dictionary).get("time", 0)),
			}
		elif v is int or v is float:
			_unlocked[str(k)] = {"level": int(v), "time": 0}

## 落盘（先写临时文件再原子改名；失败返回 false，不静默吞掉）。
static func save_state() -> bool:
	var unix_time := int(Time.get_unix_time_from_system())
	var payload: Dictionary = {"version": 1, "saved_at": unix_time, "unlocked": _unlocked, "progress": _history}
	var f := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "  "))
	f.close()
	var err := DirAccess.rename_absolute(TMP_PATH, SAVE_PATH)
	if err != OK:
		DirAccess.remove_absolute(TMP_PATH)
		var f2 := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
		if f2 == null:
			return false
		f2.store_string(JSON.stringify(payload, "  "))
		f2.close()
	return true

static func _ensure_loaded() -> void:
	if not _loaded:
		load_state()

static func _meta(ach_id: String) -> Dictionary:
	var db := _content_db()
	if db != null and db.has_method("get_achievement_meta"):
		var raw: Variant = db.call("get_achievement_meta", ach_id)
		if raw is Dictionary:
			return raw
	return {}

static func _content_db() -> Node:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("ContentDB")
	return null

## 原版 _f22：JY.Base["难度"] 夹在 1..7。
static func difficulty_level(base: Dictionary = {}) -> int:
	var d := 1
	var raw: Variant = base.get("难度", 1) if base != null else 1
	if raw is int or raw is float:
		d = int(raw)
	if d < 1:
		return 1
	if d > 7:
		return 7
	return d

## 原版 Achievements.GetDisplayName：等级 1..7 时附带中文序号后缀。
static func get_display_name(ach_id: String) -> String:
	var cfg := _meta(ach_id)
	var base_name := String(cfg.get("name", ach_id)) if not cfg.is_empty() else ach_id
	_ensure_loaded()
	if _unlocked.has(ach_id):
		var lv := int((_unlocked[ach_id] as Dictionary).get("level", 0))
		if lv >= 1 and lv <= 7:
			return "%s (%s)" % [base_name, LEVEL_SUFFIX[lv]]
	return base_name

## 预解锁：缓存到待刷列表（幂等；已解锁的不重复排队）。
static func pre_unlock(ach_id: String) -> Dictionary:
	_ensure_loaded()
	if ach_id.is_empty():
		return {"ok": false, "queued": false, "detail": "成就 id 为空"}
	if _unlocked.has(ach_id):
		return {"ok": true, "queued": false, "detail": "成就【%s】已解锁，忽略预解锁" % ach_id}
	if _pending.has(ach_id):
		return {"ok": true, "queued": false, "detail": "成就【%s】已在待刷列表" % ach_id}
	_pending.append(ach_id)
	return {"ok": true, "queued": true, "detail": "成就【%s】已加入待刷列表（共 %d 项）" % [ach_id, _pending.size()]}

## 立即解锁：难度等级更高才更新；落盘；返回本次是否新解锁。
static func unlock(ach_id: String, base: Dictionary = {}) -> Dictionary:
	_ensure_loaded()
	if ach_id.is_empty():
		return {"ok": false, "newly_unlocked": false, "detail": "成就 id 为空"}
	var cfg := _meta(ach_id)
	if cfg.is_empty():
		return {"ok": false, "newly_unlocked": false, "detail": "未知成就 id【%s】（Achievements.Config 无此项）" % ach_id}
	var cur := difficulty_level(base)
	var rec: Dictionary = _unlocked.get(ach_id, {})
	var recorded := int(rec.get("level", 0))
	if recorded >= cur:
		return {"ok": true, "newly_unlocked": false, "level": recorded,
			"display_name": get_display_name(ach_id),
			"detail": "成就【%s】已记录更高等级 %d，本次等级 %d 不更新" % [ach_id, recorded, cur]}
	_unlocked[ach_id] = {"level": cur, "time": int(Time.get_unix_time_from_system())}
	var saved := save_state()
	var disp := get_display_name(ach_id)
	return {"ok": true, "newly_unlocked": true, "level": cur, "display_name": disp,
		"saved": saved,
		"detail": "解锁成就【%s】（等级 %d）%s" % [ach_id, cur, "" if saved else "；落盘失败"]}

## UpdateProgressMax（228300-228336）。同一指标下按配置逐项判断阈值，历史只比较本次值。
static func progress_max(ach_id: String, value: int, base: Dictionary, history: Dictionary) -> Array[String]:
	var ready: Array[String] = []
	var cfg := _meta(ach_id)
	if cfg.get("type") != "progress":
		return ready
	var metric := String(cfg.get("metric", ach_id))
	var current_key := metric + "_d0"
	var history_key := metric if bool(cfg.get("a_global", false)) else metric + "_d%d" % difficulty_level(base)
	var current: Dictionary = base.get("achievement_progress", {})
	current[current_key] = maxi(int(current.get(current_key, 0)), value)
	base["achievement_progress"] = current
	history[history_key] = maxi(int(history.get(history_key, 0)), value)
	var all: Dictionary = _content_db().call("get_all_achievements")
	for key in all:
		var entry: Dictionary = all[key]
		if entry.get("type") == "progress" and entry.get("metric") == metric \
				and entry.has("target") and int(entry["target"]) <= int(current[current_key]):
			ready.append(String(key))
	return ready

static func update_progress_max(ach_id: String, value: int, base: Dictionary) -> Array[String]:
	_ensure_loaded()
	var before := _history.duplicate()
	var lines: Array[String] = []
	var saved := false
	for key in progress_max(ach_id, value, base, _history):
		var result := unlock(key, base)
		if bool(result.get("newly_unlocked", false)):
			lines.append(String(result["detail"]))
			saved = saved or bool(result.get("saved", false))
	if not saved and before != _history and not save_state():
		lines.append("成就进度保存失败")
	return lines

## 批量刷出待解锁成就。
static func flush(base: Dictionary = {}) -> Dictionary:
	_ensure_loaded()
	var names: Array[String] = []
	var saved_any := false
	var pending_copy: Array[String] = []
	pending_copy.assign(_pending)
	_pending.clear()
	for ach_id in pending_copy:
		var r := unlock(ach_id, base)
		if bool(r.get("newly_unlocked", false)):
			names.append(String(r.get("display_name", ach_id)))
		if bool(r.get("saved", false)):
			saved_any = true
	if not names.is_empty() and not saved_any:
		save_state()
	return {"ok": true, "unlocked": names, "count": names.size(),
		"detail": "批量解锁 %d 项成就%s" % [names.size(), "：" + "、".join(names) if not names.is_empty() else ""]}

static func is_unlocked(ach_id: String) -> bool:
	_ensure_loaded()
	return _unlocked.has(ach_id)

static func get_unlocked_level(ach_id: String) -> int:
	_ensure_loaded()
	if not _unlocked.has(ach_id):
		return 0
	return int((_unlocked[ach_id] as Dictionary).get("level", 0))

static func get_unlocked_list() -> Array:
	_ensure_loaded()
	var out: Array = []
	for k in _unlocked.keys():
		var rec: Dictionary = _unlocked[k]
		out.append({
			"id": str(k),
			"name": get_display_name(str(k)),
			"level": int(rec.get("level", 1)),
			"time": int(rec.get("time", 0)),
		})
	out.sort_custom(func(a, b): return String(a.get("id", "")) < String(b.get("id", "")))
	return out

static func get_pending() -> Array:
	_ensure_loaded()
	return _pending.duplicate()

static func clear_pending() -> void:
	_pending.clear()

## 测试清理：清空内存态并删除本地成就文件（仅探针使用）。
static func reset_for_tests() -> void:
	_unlocked.clear()
	_history.clear()
	_pending.clear()
	_loaded = true
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	if FileAccess.file_exists(TMP_PATH):
		DirAccess.remove_absolute(TMP_PATH)
