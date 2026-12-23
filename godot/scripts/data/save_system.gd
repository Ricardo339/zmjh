## 存档管理：JSON 写入 user://saves/，并配套保存游戏画面缩略图（slot_N_thumb.png）。
## 10 个可视化玩家槽位映射到 [1, 2, 3, 4, 5, 6, 7, 8, 10, 11]（进度一..进度九 + 自动档），
## 保留 slot 9 给自动化校验 F1，互不干扰。
class_name SaveSystem
extends RefCounted

const SAVE_DIR := "user://saves/"
const PLAYER_SLOTS := 10
const PLAYER_SLOT_IDS := [1, 2, 3, 4, 5, 6, 7, 8, 10, 11]
const PLAYER_SLOT_NAMES := {
	1: "进度一", 2: "进度二", 3: "进度三", 4: "进度四", 5: "进度五",
	6: "进度六", 7: "进度七", 8: "进度八", 10: "进度九", 11: "自动档",
}

static func _ensure_dir() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)

static func _path(slot: int) -> String:
	return SAVE_DIR + "slot_%d.json" % slot

static func _thumb_path(slot: int) -> String:
	return SAVE_DIR + "slot_%d_thumb.png" % slot

static func slot_title(slot: int) -> String:
	return String(PLAYER_SLOT_NAMES.get(slot, "进度 %d" % slot))

static func has_slot(slot: int) -> bool:
	return FileAccess.file_exists(_path(slot))

static func save_slot(slot: int, payload: Dictionary) -> bool:
	_ensure_dir()
	# 先写临时文件，确认写入无错后再覆盖正式档；避免写入中断/磁盘满时
	# 直接截断旧档留下半截 JSON，导致下一次读档提示“存档为空或已损坏”。
	var tmp := _path(slot) + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("无法写入存档：" + _path(slot))
		return false
	var now := Time.get_unix_time_from_system()
	var wrapper := {
		"version": 3,
		"timestamp": now,
		"time_text": _format_time(now),
		"payload": payload,
	}
	var text := JSON.stringify(wrapper) if payload.has("event_ctx") else JSON.stringify(wrapper, "  ")
	f.store_string(text)
	f.flush()
	var write_err := f.get_error()
	f.close()
	if write_err != OK:
		DirAccess.remove_absolute(tmp)
		push_error("写入存档失败（%s）：%s" % [error_string(write_err), _path(slot)])
		return false
	var rename_err := DirAccess.rename_absolute(tmp, _path(slot))
	if rename_err != OK:
		DirAccess.remove_absolute(tmp)
		push_error("替换存档失败（%s）：%s" % [error_string(rename_err), _path(slot)])
		return false
	return true

static func save_slot_thumb(slot: int, img: Image) -> bool:
	if img == null or img.is_empty():
		return false
	_ensure_dir()
	var copy: Image = img.duplicate() as Image
	copy.resize(960, 540, Image.INTERPOLATE_LANCZOS)
	var tmp := _thumb_path(slot) + ".tmp"
	if copy.save_png(tmp) != OK:
		DirAccess.remove_absolute(tmp)
		return false
	if DirAccess.rename_absolute(tmp, _thumb_path(slot)) != OK:
		DirAccess.remove_absolute(tmp)
		return false
	return true

static func load_slot_thumb(slot: int) -> Texture2D:
	var p := _thumb_path(slot)
	if not FileAccess.file_exists(p):
		return null
	var img := Image.new()
	if img.load(p) != OK:
		return null
	return ImageTexture.create_from_image(img)

static func load_slot(slot: int) -> Dictionary:
	var wrapper := _load_wrapper(slot)
	if wrapper.is_empty():
		return {}
	var p: Variant = wrapper.get("payload", {})
	return p if p is Dictionary else {}

static func delete_slot(slot: int) -> bool:
	if not has_slot(slot):
		return false
	var err := DirAccess.remove_absolute(_path(slot))
	if FileAccess.file_exists(_thumb_path(slot)):
		DirAccess.remove_absolute(_thumb_path(slot))
	return err == OK

static func list_slots() -> Array:
	_ensure_dir()
	var out: Array = []
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("slot_") and name.ends_with(".json"):
			var slot := int(name.trim_prefix("slot_").trim_suffix(".json"))
			out.append(slot)
		name = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out

static func list_player_slots() -> Array:
	var out: Array = []
	for s in PLAYER_SLOT_IDS:
		if has_slot(int(s)):
			out.append(int(s))
	return out

static func has_any_player_slot() -> bool:
	return not list_player_slots().is_empty()

static func latest_player_slot() -> int:
	var best_slot := -1
	var best_ts := -1.0
	for s in list_player_slots():
		var meta := get_slot_summary(int(s))
		var ts := float(meta.get("timestamp", 0.0))
		if ts > best_ts:
			best_ts = ts
			best_slot = int(s)
	return best_slot

static func get_slot_summary(slot: int) -> Dictionary:
	var wrapper := _load_wrapper(slot)
	if wrapper.is_empty():
		return {"exists": false, "slot": slot, "slot_title": slot_title(slot)}
	var payload: Dictionary = wrapper.get("payload", {})
	var ts := float(wrapper.get("timestamp", 0.0))
	var time_text := String(wrapper.get("time_text", ""))
	if time_text.is_empty() and ts > 0.0:
		time_text = _format_time(ts)
	var sm: Variant = payload.get("summary", null)
	if sm is Dictionary and not (sm as Dictionary).is_empty():
		var out := (sm as Dictionary).duplicate(true)
		out["exists"] = true
		out["slot"] = slot
		out["slot_title"] = slot_title(slot)
		out["timestamp"] = ts
		out["time_text"] = time_text
		return out
	var st: Variant = payload.get("state", {})
	var st_d: Dictionary = st if st is Dictionary else {}
	var pos: Variant = payload.get("position", {})
	var pos_d: Dictionary = pos if pos is Dictionary else {}
	return {
		"exists": true,
		"slot": slot,
		"slot_title": slot_title(slot),
		"timestamp": ts,
		"time_text": time_text,
		"hero_name": String(st_d.get("name", "陆离")),
		"level": int(st_d.get("level", 1)),
		"head_id": "",
		"iq": 50,
		"mp_type_label": "调和",
		"sex_label": String(st_d.get("sex_label", "男")),
		"difficulty": "入门",
		"mode": "普通",
		"hero_kind": "标准",
		"week": 1,
		"tianshu": 0,
		"scene_name": String(payload.get("scene_name", payload.get("map", "大地图"))),
		"x": int(pos_d.get("x", 0)),
		"y": int(pos_d.get("y", 0)),
		"gold": 0,
		"party_count": 1,
		"has_event_ctx": payload.has("event_ctx"),
	}

static func _load_wrapper(slot: int) -> Dictionary:
	if not has_slot(slot):
		return {}
	var f := FileAccess.open(_path(slot), FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}

static func _format_time(unix_ts: float) -> String:
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(int(unix_ts) + 8 * 3600)
	return "%04d-%02d-%02d %02d:%02d:%02d" % [
		int(dt.get("year", 2026)), int(dt.get("month", 1)), int(dt.get("day", 1)),
		int(dt.get("hour", 0)), int(dt.get("minute", 0)), int(dt.get("second", 0))]
