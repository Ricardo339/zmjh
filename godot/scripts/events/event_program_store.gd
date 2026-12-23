## 事件程序仓库：按事件号提供「可执行事件体」。
##
## 同时支持两种 schema，@2 优先：
##   event_program@1  扁平指令序列（history：工程早期只有这一种形态）
##   event_program@2  结构化 AST（语句节点 + 表达式），由转写侧产出
## 判定顺序：文件顶层 schema 字段 → 单事件是否带 body 字段 → 回退 @1。
##
## 文件形态：
## {
##   "schema": "event_program@2",
##   "source": {...},
##   "counts": {"events": 1057, "nodes": 0, "unsupported": 0},
##   "events": {"1000": {"body": [<node>, ...], "unsupported": ["<原因>"]}}
## }
## 文件缺失时保持空表、不报错，由 UI 如实说明缺口（不编造事件体）。
class_name EventProgramStore
extends RefCounted

const PROGRAM_PATH := "res://assets/content/event_programs.json"

var _programs: Dictionary = {}
var _loaded: bool = false
var _file_present: bool = false
var _load_error: String = ""
## 文件顶层 schema；空串表示文件未标注，按单事件形态逐条判定
var _schema: String = ""
var _counts: Dictionary = {}
var _source: Dictionary = {}
## 结构化 / 扁平 程序数
var _structured_count: int = 0
## 聚合统计（首次访问时计算并缓存）
var _agg: Dictionary = {}
var _agg_ready: bool = false

## 读取（一次）程序文件；缺失时保持空表，不报错
func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	if not FileAccess.file_exists(PROGRAM_PATH):
		return
	var f := FileAccess.open(PROGRAM_PATH, FileAccess.READ)
	if f == null:
		_load_error = "无法打开 %s" % PROGRAM_PATH
		return
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		_load_error = "%s 解析失败（顶层不是对象）" % PROGRAM_PATH
		return
	_file_present = true
	var root: Dictionary = parsed
	_schema = String(root.get("schema", ""))
	var c: Variant = root.get("counts", {})
	if c is Dictionary:
		_counts = c
	var s: Variant = root.get("source", {})
	if s is Dictionary:
		_source = s
	var events: Variant = root.get("events", {})
	if not (events is Dictionary):
		_load_error = "%s 缺少 events 对象" % PROGRAM_PATH
		return
	var ev: Dictionary = events
	for key in ev.keys():
		var raw_key := str(key)
		if not raw_key.is_valid_int():
			continue
		var eid := int(raw_key)
		var one: Variant = ev[key]
		if _is_v2(one):
			_programs[eid] = EventProgram.from_v2(eid, one)
			_structured_count += 1
		else:
			_programs[eid] = EventProgram.from_dict(eid, one)
	_agg_ready = false

## 单事件是否为 @2 形态：先看该条自身形态，再看文件级 schema
##   · 数组 / 带 instructions → @1（扁平指令序列）
##   · 带 body → @2（结构化 AST）
##   · 两者都没有 → 以文件 schema 为准，未标注时按 @1
func _is_v2(one: Variant) -> bool:
	if one is Array:
		return false
	if one is Dictionary:
		var d: Dictionary = one
		if d.has("body"):
			return true
		if d.has("instructions"):
			return false
	return _schema == EventProgram.SCHEMA_V2

func has_program(event_id: int) -> bool:
	ensure_loaded()
	return _programs.has(event_id)

func get_program(event_id: int) -> EventProgram:
	ensure_loaded()
	if not _programs.has(event_id):
		return null
	return _programs[event_id] as EventProgram

## 按事件槽记录 + 触发类型取程序；返回 null 表示该事件号没有事件体
func resolve_for_slot(event: Dictionary, trigger: int) -> EventProgram:
	var key := ""
	match trigger:
		1: key = "event1"
		2: key = "event2"
		3: key = "event3"
		_: key = ""
	if key.is_empty():
		return null
	var eid := int(event.get(key, -1))
	if eid <= 0:
		return null
	return get_program(eid)

## 注册一条程序（内存态，供测试或运行期注入；不写盘）
func register(event_id: int, data: Variant) -> void:
	ensure_loaded()
	if _is_v2(data):
		_programs[event_id] = EventProgram.from_v2(event_id, data)
		_structured_count += 1
	else:
		_programs[event_id] = EventProgram.from_dict(event_id, data)
	_agg_ready = false

func program_count() -> int:
	ensure_loaded()
	return _programs.size()

## 文件顶层 schema（空串 = 未标注）
func schema() -> String:
	ensure_loaded()
	return _schema

func counts() -> Dictionary:
	ensure_loaded()
	return _counts.duplicate(true)

## 聚合统计：语句类型 / 表达式类型分布、无法转写条目、有解析问题的程序数
func aggregate() -> Dictionary:
	ensure_loaded()
	if _agg_ready:
		return _agg
	var node_kinds := {}
	var expr_kinds := {}
	var statements := 0
	var unsupported := 0
	var with_issues := 0
	for eid in _programs.keys():
		var prog: EventProgram = _programs[eid]
		if prog == null:
			continue
		var prof := prog.profile()
		statements += int(prof.get("statements", 0))
		unsupported += int(prof.get("unsupported", 0))
		var nk: Dictionary = prof.get("node_kinds", {})
		for k in nk.keys():
			node_kinds[k] = int(node_kinds.get(k, 0)) + int(nk[k])
		var ek: Dictionary = prof.get("expr_kinds", {})
		for k2 in ek.keys():
			expr_kinds[k2] = int(expr_kinds.get(k2, 0)) + int(ek[k2])
		if not prog.issues.is_empty():
			with_issues += 1
	_agg = {
		"events": _programs.size(),
		"structured_events": _structured_count,
		"statements": statements,
		"node_kinds": node_kinds,
		"expr_kinds": expr_kinds,
		"unsupported": unsupported,
		"events_with_issues": with_issues,
		"schema": _schema,
		"file_counts": _counts.duplicate(true),
	}
	_agg_ready = true
	return _agg

## 供 UI 直接展示的状态摘要
func status() -> Dictionary:
	ensure_loaded()
	var line := ""
	if _programs.is_empty():
		if not _load_error.is_empty():
			line = "事件程序：加载失败（%s）" % _load_error
		else:
			line = "事件程序：未取得（%s 不存在）" % PROGRAM_PATH
	else:
		var agg := aggregate()
		line = "事件程序：已载入 %d 个事件（%s；语句 %d 个；unsupported %d 条）" % [
			_programs.size(),
			"结构化 @2" if _structured_count > 0 else "扁平 @1",
			int(agg.get("statements", 0)),
			int(agg.get("unsupported", 0)),
		]
	return {
		"available": not _programs.is_empty(),
		"count": _programs.size(),
		"path": PROGRAM_PATH,
		"file_present": _file_present,
		"error": _load_error,
		"schema": _schema,
		"structured_count": _structured_count,
		"counts": _counts.duplicate(true),
		"line": line,
	}
