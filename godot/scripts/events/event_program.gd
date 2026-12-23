## 事件程序数据模型 + 校验：同时承载两种 schema。
##
##   event_program@1（旧）：扁平指令序列，按事件号索引一组指令
##     A 显式：{"op": 3, "args": [12, 4, 0, -2, -1]}
##     B 紧凑：[3, 12, 4, 0, -2, -1]        # 首元素为指令号
##   event_program@2（结构化 AST，优先）：
##     {"body": [<node>, ...], "unsupported": ["<原因>"]}
##     语句节点 t = call / talk / callfn / if / for / forin / while /
##                    local / assign / return / unsupported
##     表达式 <expr> 由 EventExpr 求值；本类只原样保留，不预解析、不改写。
##
## 本类只负责「有数据时如何解析、如何统计」，不生成、不臆造任何语句。
class_name EventProgram
extends RefCounted

const SCHEMA_V1 := "event_program@1"
const SCHEMA_V2 := "event_program@2"

## @2 允许的语句节点类型
const KNOWN_NODES := ["call", "talk", "callfn", "if", "for", "forin", "while", "repeat",
	"break", "local", "assign", "return", "unsupported"]

## 事件号
var event_id: int = -1
## 触发类型：1=主动(event1) 2=物品(event2) 3=经过(event3) 0=未知（仅 @1 携带）
var trigger: int = 0
## 数据 schema：SCHEMA_V1 / SCHEMA_V2 / 空串（未标注）
var schema: String = ""
## @1 扁平指令：[{op:int, args:Array}]
var instructions: Array[Dictionary] = []
## @2 语句节点（原样保留，执行在 EventRunner）
var nodes: Array = []
## 转写期已标注 unsupported 的原始行（@2）
var unsupported: Array[String] = []
## 文件级 source / counts（可选，便于对账）
var source: Dictionary = {}
var counts: Dictionary = {}
## 解析期发现的问题（不丢弃语句，逐条记录，交由 UI 呈现）
var issues: Array[String] = []

## 从 @1 单事件字典解析；d 可为 {"trigger":1,"instructions":[...]} 或直接是指令数组
static func from_dict(event_id: int, d: Variant) -> EventProgram:
	var prog := EventProgram.new()
	prog.event_id = event_id
	prog.schema = SCHEMA_V1
	var raw: Array = []
	if d is Dictionary:
		var dd: Dictionary = d
		prog.trigger = int(dd.get("trigger", 0))
		var ins: Variant = dd.get("instructions", [])
		if ins is Array:
			raw = ins
	elif d is Array:
		raw = d
	else:
		prog.issues.append("事件 #%d 的程序不是数组/字典（实际 %s）" % [event_id, type_string(typeof(d))])
		return prog
	for idx in raw.size():
		var one: Variant = raw[idx]
		var op := -1
		var args: Array = []
		if one is Dictionary:
			var od: Dictionary = one
			op = int(od.get("op", -1))
			var a: Variant = od.get("args", [])
			if a is Array:
				args = a
		elif one is Array:
			var oa: Array = one
			if oa.is_empty():
				prog.issues.append("事件 #%d 第 %d 条指令是空数组" % [event_id, idx + 1])
				continue
			op = int(oa[0])
			args = oa.slice(1)
		else:
			prog.issues.append("事件 #%d 第 %d 条指令类型不支持" % [event_id, idx + 1])
			continue
		prog._append(op, args, idx, event_id)
	return prog

func _append(op: int, args: Array, idx: int, event_id: int) -> void:
	if not EventOpcodes.has_opcode(op):
		issues.append("事件 #%d 第 %d 条：未知指令号 %d（有效范围 0..67）" % [event_id, idx + 1, op])
		return
	var want := EventOpcodes.arity(op)
	if want >= 0 and args.size() != want:
		issues.append("事件 #%d 第 %d 条：指令 %d 期望 %d 个参数，实际 %d 个（照实执行，缺省按 0 处理）" % [
			event_id, idx + 1, op, want, args.size()
		])
	instructions.append({"op": op, "args": args})

## 从 @2 单事件字典解析：{"body": [...], "unsupported": [...]}
static func from_v2(event_id: int, d: Variant) -> EventProgram:
	var prog := EventProgram.new()
	prog.event_id = event_id
	prog.schema = SCHEMA_V2
	if not (d is Dictionary):
		prog.issues.append("事件 #%d 的 @2 记录不是对象（实际 %s）" % [event_id, type_string(typeof(d))])
		return prog
	var dd: Dictionary = d
	var body: Variant = dd.get("body", [])
	if body is Array:
		prog.nodes = body
	else:
		prog.issues.append("事件 #%d 的 body 不是数组（实际 %s）" % [event_id, type_string(typeof(body))])
	var uns: Variant = dd.get("unsupported", [])
	if uns is Array:
		for u in uns:
			prog.unsupported.append(str(u))
	# 只做结构性校验：节点是不是对象、t 是否已知；不改写任何内容
	var idx := 0
	for node in prog.nodes:
		if not (node is Dictionary):
			prog.issues.append("事件 #%d 第 %d 个语句不是对象（%s）" % [event_id, idx + 1, type_string(typeof(node))])
		else:
			var kind := String((node as Dictionary).get("t", ""))
			if not KNOWN_NODES.has(kind):
				prog.issues.append("事件 #%d 第 %d 个语句类型未知：\"%s\"" % [event_id, idx + 1, kind])
		idx += 1
	return prog

## 是否 @2 结构化程序（执行时走 EventRunner 的节点执行器）
func is_structured() -> bool:
	if schema == SCHEMA_V2:
		return true
	return instructions.is_empty() and not nodes.is_empty()

## 顶层语句 / 指令条数
func stmt_count() -> int:
	return nodes.size() if is_structured() else instructions.size()

## 兼容旧调用名
func size() -> int:
	return stmt_count()

## 该程序是否可执行（入口只做范围校验，缺参不阻塞）
func is_runnable() -> bool:
	if is_structured():
		return not nodes.is_empty()
	if instructions.is_empty():
		return false
	for ins in instructions:
		if not EventOpcodes.has_opcode(int(ins.get("op", -1))):
			return false
	return true

## 语句 / 表达式分布统计（只读遍历，不求值）
func profile() -> Dictionary:
	var node_kinds := {}
	var expr_kinds := {}
	if is_structured():
		for node in nodes:
			_walk(node, node_kinds, expr_kinds, 1)
	return {
		"structured": is_structured(),
		"statements": stmt_count(),
		"node_kinds": node_kinds,
		"expr_kinds": expr_kinds,
		"unsupported": unsupported.size(),
	}

## 递归统计：带 e 的字典算表达式，带 t 的字典算语句节点，数组与其余值继续下钻
func _walk(v: Variant, node_kinds: Dictionary, expr_kinds: Dictionary, depth: int) -> void:
	if depth > 64:
		return
	if v is Array:
		var arr: Array = v
		for one in arr:
			_walk(one, node_kinds, expr_kinds, depth + 1)
		return
	if not (v is Dictionary):
		return
	var d: Dictionary = v
	if d.has("e"):
		var tag := String(d.get("e", ""))
		expr_kinds[tag] = int(expr_kinds.get(tag, 0)) + 1
	else:
		var t := String(d.get("t", ""))
		if not t.is_empty():
			node_kinds[t] = int(node_kinds.get(t, 0)) + 1
	for key in d.keys():
		if key == "e" or key == "t":
			continue
		_walk(d[key], node_kinds, expr_kinds, depth + 1)

## 事件槽 → 触发类型。events_real.json 的字段序为
## cannt_walk, index, event1, event2, event3, ...，正对应 GetD(场景, 事件, 2/3/4)；
## 与 oldEventExecute 的 flag 语义一致（src: dream_v2.lua:31166）。
static func trigger_flag_for_slot(event: Dictionary) -> int:
	if int(event.get("event1", -1)) > 0:
		return 1
	if int(event.get("event2", -1)) > 0:
		return 2
	if int(event.get("event3", -1)) > 0:
		return 3
	return 0

## 触发类型 → 中文标签
static func trigger_label(trigger: int) -> String:
	match trigger:
		1: return "主动触发（event1）"
		2: return "物品触发（event2）"
		3: return "经过触发（event3）"
		_: return "无触发事件号"
