## 战斗录像/战报回放系统（Round 80 初版 + 2026-12-23 真·战场重演方案 A）。
## v2 录像同时记录：完整入战快照（initial_request）、随机种子、base 快照与玩家每一步决策指令（events），
## 并保留关键帧文字（steps）以兼容旧版 v1 录像的简报查看与列表摘要。
## 落盘：user://replays/<胜|败|和>_<unix>_<title>.rep（UTF-8 JSON，单机版不做加密/压缩）。
extends RefCounted

const REPLAY_DIR := "user://replays/"
const MAX_RECORDS := 30

## 递归转换为纯 JSON 安全值（Vector2i / Vector2 / PackedInt32Array 等显式标记）。
static func pack_value(v: Variant) -> Variant:
	if v is Vector2i:
		var vi := v as Vector2i
		return {"__t": "v2i", "x": vi.x, "y": vi.y}
	if v is Vector2:
		var vf := v as Vector2
		return {"__t": "v2", "x": vf.x, "y": vf.y}
	if v is PackedInt32Array:
		var out_i: Array = []
		for n in (v as PackedInt32Array):
			out_i.append(int(n))
		return out_i
	if v is PackedStringArray:
		var out_s: Array = []
		for s in (v as PackedStringArray):
			out_s.append(String(s))
		return out_s
	if v is Dictionary:
		var d_out: Dictionary = {}
		for k in (v as Dictionary).keys():
			var ks := String(k)
			d_out[ks] = pack_value((v as Dictionary)[k])
		return d_out
	if v is Array:
		var a_out: Array = []
		for item in (v as Array):
			a_out.append(pack_value(item))
		return a_out
	return v

static func unpack_value(v: Variant) -> Variant:
	if v is Dictionary:
		var d := v as Dictionary
		if d.size() == 3 and String(d.get("__t", "")) == "v2i":
			return Vector2i(int(d.get("x", 0)), int(d.get("y", 0)))
		if d.size() == 3 and String(d.get("__t", "")) == "v2":
			return Vector2(float(d.get("x", 0.0)), float(d.get("y", 0.0)))
		var d_out: Dictionary = {}
		for k in d.keys():
			d_out[k] = unpack_value(d[k])
		return d_out
	if v is Array:
		var a_out: Array = []
		for item in (v as Array):
			a_out.append(unpack_value(item))
		return a_out
	return v

static func _ensure_dir() -> void:
	DirAccess.make_dir_recursive_absolute(REPLAY_DIR)

static func _sanitize(s: String) -> String:
	var out := ""
	for ch in s:
		if ch == "/" or ch == "\\" or ch == ":" or ch == "*" or ch == "?" or ch == "\"" or ch == "<" or ch == ">" or ch == "|":
			continue
		if ch == "\n" or ch == "\r" or ch == "\t":
			continue
		out += ch
	if out.length() > 28:
		out = out.substr(0, 28)
	if out.is_empty():
		out = "battle"
	return out

static func _result_prefix(result: int) -> String:
	if result == 1:
		return "胜"
	if result == 2:
		return "败"
	return "和"

static func format_time(ts: int) -> String:
	if ts <= 0:
		return ""
	var dt: Dictionary = Time.get_datetime_dict_from_unix_time(ts + 8 * 3600)
	return "%04d-%02d-%02d %02d:%02d" % [
		int(dt.get("year", 2026)), int(dt.get("month", 1)), int(dt.get("day", 1)),
		int(dt.get("hour", 0)), int(dt.get("minute", 0))]

## 新建一份录像记录（未保存；v2 支持真·战场重演）。
static func make_recording(title: String, warid: int, seed_val: int, extra: Dictionary = {}) -> Dictionary:
	var now := int(Time.get_unix_time_from_system())
	var rec := {
		"version": 2,
		"name": "",
		"title": title if not title.is_empty() else ("战斗#%d" % warid),
		"timestamp": now,
		"result": 0,
		"result_title": "",
		"warid": warid,
		"seed": seed_val,
		"initial_request": {},
		"event_base": {},
		"events": [],
		"steps": [],
		"header": extra.duplicate(true),
	}
	return rec

## 写入真·战场重演所需的战前快照（只对嵌入事件战斗 / 完整 request 可用）。
static func set_live_snapshot(rec: Dictionary, request: Dictionary, event_base: Dictionary) -> void:
	if rec.is_empty() or request.is_empty():
		return
	var req_clean := request.duplicate(true)
	req_clean.erase("replay_playback")
	req_clean.erase("replay_events")
	req_clean.erase("replay_base")
	req_clean.erase("_bgm_started")
	rec["initial_request"] = pack_value(req_clean)
	rec["event_base"] = pack_value(event_base)

## 追加一条玩家/流程决策指令（真·战场重演用）。
static func add_event(rec: Dictionary, kind: String, data: Dictionary = {}) -> void:
	if rec.is_empty():
		return
	var evs: Array = rec.get("events", []) if rec.get("events", null) is Array else []
	evs.append({
		"seq": evs.size(),
		"kind": kind,
		"data": pack_value(data),
	})
	rec["events"] = evs

static func has_live_replay(rec: Dictionary) -> bool:
	if rec.is_empty() or int(rec.get("version", 1)) < 2:
		return false
	var req_v: Variant = rec.get("initial_request", null)
	return req_v is Dictionary and not (req_v as Dictionary).is_empty()

static func build_playback_request(rec: Dictionary) -> Dictionary:
	if not has_live_replay(rec):
		return {}
	var req: Dictionary = unpack_value(rec.get("initial_request", {}))
	var base: Dictionary = unpack_value(rec.get("event_base", {}))
	var evs: Array = unpack_value(rec.get("events", []))
	req["replay_playback"] = true
	req["replay_seed"] = int(rec.get("seed", 0))
	req["replay_base"] = base
	req["replay_events"] = evs
	req["replay_title"] = String(rec.get("display_name", rec.get("title", "战斗回放")))
	req["replay_expected_result"] = int(rec.get("result", 0))
	req["replay_expected_title"] = String(rec.get("result_title", ""))
	return req

## 把战斗单位数组压成可 JSON 化的关键帧快照。
static func snapshot_units(units: Array) -> Array:
	var out: Array = []
	for u_v in units:
		if not (u_v is Dictionary):
			continue
		var u: Dictionary = u_v as Dictionary
		var cell_v: Variant = u.get("cell", Vector2i.ZERO)
		var cx := 0
		var cy := 0
		if cell_v is Vector2i:
			cx = (cell_v as Vector2i).x
			cy = (cell_v as Vector2i).y
		out.append({
			"pid": int(u.get("person_id", -1)),
			"name": String(u.get("name", "")),
			"team": String(u.get("team", "")),
			"is_party": bool(u.get("is_party", false)),
			"x": cx, "y": cy,
			"hp": int(u.get("hp", 0)),
			"max_hp": maxi(1, int(u.get("max_hp", 1))),
			"mp": int(u.get("mp", 0)),
			"mp_max": maxi(1, int(u.get("mp_max", 1))),
			"stamina": int(u.get("stamina", 0)),
			"alive": bool(u.get("alive", false)),
			"skill": String(u.get("skill", "")),
			"rage": int(u.get("rage", 0)),
			"hurt": int(u.get("hurt_deg", 0)),
			"poison": int(u.get("poison_deg", 0)),
			"ice": int(u.get("ice_deg", 0)),
			"burn": int(u.get("burn_deg", 0)),
			"bleed": int(u.get("bleed_deg", 0)),
			"seal": int(u.get("seal_deg", 0)),
		})
	return out

## 向录像追加一条关键帧。
static func add_step(rec: Dictionary, text: String, units: Array = [], extra: Dictionary = {}) -> void:
	if rec.is_empty():
		return
	var steps: Array = rec.get("steps", []) if rec.get("steps", null) is Array else []
	steps.append({
		"seq": steps.size(),
		"text": text,
		"extra": extra.duplicate(true),
		"units": snapshot_units(units),
	})
	rec["steps"] = steps

static func _display_name(rec: Dictionary) -> String:
	var ts := int(rec.get("timestamp", 0))
	var title := String(rec.get("title", "战斗"))
	var rt := String(rec.get("result_title", ""))
	var res := int(rec.get("result", 0))
	var prefix := _result_prefix(res)
	if res == 1 or res == 2:
		return "[%s] %s %s" % [prefix, title, format_time(ts)]
	return "%s %s" % [title, format_time(ts)]

## 保存录像并清理超过上限的旧记录。
static func save_record(rec: Dictionary) -> Dictionary:
	if rec.is_empty():
		return {"ok": false, "file": "", "detail": "空录像"}
	_ensure_dir()
	if int(rec.get("timestamp", 0)) <= 0:
		rec["timestamp"] = int(Time.get_unix_time_from_system())
	rec["display_name"] = _display_name(rec)
	var file := String(rec.get("name", ""))
	if file.is_empty() or not file.ends_with(".rep"):
		file = "%s_%d_%s.rep" % [
			_result_prefix(int(rec.get("result", 0))),
			int(rec.get("timestamp", 0)),
			_sanitize(String(rec.get("title", "battle")))]
		rec["name"] = file
	var path := REPLAY_DIR + file
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "file": file, "detail": "无法写入 %s" % path}
	f.store_string(JSON.stringify(rec))
	f.close()
	_prune()
	return {"ok": true, "file": file, "display_name": String(rec.get("display_name", ""))}

static func _prune() -> void:
	_ensure_dir()
	var dir := DirAccess.open(REPLAY_DIR)
	if dir == null:
		return
	var files: Array = []
	dir.list_dir_begin()
	var n := dir.get_next()
	while n != "":
		if n.ends_with(".rep"):
			files.append(n)
		n = dir.get_next()
	dir.list_dir_end()
	if files.size() <= MAX_RECORDS:
		return
	var metas: Array = []
	for file in files:
		var rec := load_record(String(file))
		metas.append({"file": String(file), "ts": int(rec.get("timestamp", 0))})
	metas.sort_custom(func(a, b): return int(a["ts"]) < int(b["ts"]))
	var remove_n := metas.size() - MAX_RECORDS
	for i in remove_n:
		DirAccess.remove_absolute(REPLAY_DIR + String((metas[i] as Dictionary)["file"]))

static func load_record(file: String) -> Dictionary:
	if file.is_empty():
		return {}
	var path := file if file.begins_with("user://") or file.begins_with("res://") else REPLAY_DIR + file
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}

## 列出录像摘要；filter_result 0=全部、1=胜、2=败、3=和。
static func list_records(filter_result: int = 0) -> Array:
	_ensure_dir()
	var out: Array = []
	var dir := DirAccess.open(REPLAY_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var n := dir.get_next()
	while n != "":
		if n.ends_with(".rep"):
			var rec := load_record(n)
			if not rec.is_empty():
				var res := int(rec.get("result", 0))
				if filter_result == 0 or res == filter_result:
					var steps_v: Variant = rec.get("steps", [])
					out.append({
						"file": n,
						"title": String(rec.get("title", "战斗")),
						"display_name": _display_name(rec),
						"timestamp": int(rec.get("timestamp", 0)),
						"time_text": format_time(int(rec.get("timestamp", 0))),
						"result": res,
						"result_title": String(rec.get("result_title", "")),
						"warid": int(rec.get("warid", -1)),
						"seed": int(rec.get("seed", 0)),
						"step_count": (steps_v as Array).size() if steps_v is Array else 0,
						"event_count": (rec.get("events", []) as Array).size() if rec.get("events", null) is Array else 0,
						"live": has_live_replay(rec),
					})
		n = dir.get_next()
	dir.list_dir_end()
	out.sort_custom(func(a, b): return int(a["timestamp"]) > int(b["timestamp"]))
	return out

static func delete_record(file: String) -> bool:
	if file.is_empty():
		return false
	var path := REPLAY_DIR + file
	if not FileAccess.file_exists(path):
		return false
	return DirAccess.remove_absolute(path) == OK

## 探针清理：删除测试录像目录内的所有 .rep。
static func clear_for_tests() -> void:
	_ensure_dir()
	var dir := DirAccess.open(REPLAY_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var n := dir.get_next()
	while n != "":
		if n.ends_with(".rep"):
			DirAccess.remove_absolute(REPLAY_DIR + n)
		n = dir.get_next()
	dir.list_dir_end()
