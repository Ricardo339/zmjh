## 结构化事件程序（schema event_program@2）的表达式求值器。
##
## 覆盖 <expr> 子集：字面量 / call / index / field / var / binop / unop / raw。
##
## 硬约束：未覆盖构造、raw 表达式、无返回值的指令、缺键索引，一律返回
##   {"ok": false, "why": ...}，由调用方写进执行轨迹。**禁止静默当成 0 / false**。
##
## 语义对齐 Lua 5.1 表达式语境（src: dream_v2.lua 全文的 if / 赋值表达式）：
##   · and / or 返回操作数本身；0 与 "" 为真值，只有 false / nil 为假
##   · / 为浮点除法；% 为 fmod（a - floor(a/b)*b，与 fposmod 在正除数下一致）
##   · 两个整数做 + - * % 时结果仍是整数（Lua 5.1 只有 number，这里为下标语义与可读性保留整数）
##   · 索引缺键在 Lua 里是 nil；本层显式判为「无法求值」，避免把缺数据当 0 用
##
## 宿主协议（host 为 Object，可实现任意子集）：
##   call_op(op:int, args:Array) -> Dictionary          instruct_N 的执行记录，需带 value 键
##   call_fn(name:String, args:Array) -> Dictionary     具名函数（WarMain / inbag / SetPersonKF …），
##                                                     返回 {ok, plane, value, detail, note}
##   get_var_value(name:String) -> Dictionary          变量解析（建议内部再回落全局）
##   get_global_value(name:String) -> Dictionary       JY / CC / JY.* 等全局解析
##
## 真实验据里 {"e":"call","name":"WarMain"} 这类具名函数是常见形态，同样走上面这张映射表。
## 三者统一返回 {"ok": bool, "value": Variant, "why": String}。
class_name EventExpr
extends RefCounted

## raw 表达式子集求值器（阶段二 s2-raw 接入；preload 避免与 class_name 循环依赖）
const Raw := preload("res://scripts/events/event_raw.gd")

## 表达式嵌套上限（防病态输入打穿调用栈）
const MAX_EXPR_DEPTH := 64
const INSTRUCT_PREFIX := "instruct_"

## 求值成功
static func ok(value: Variant) -> Dictionary:
	return {"ok": true, "value": value, "why": ""}

## 求值失败：why 必须写明原因，调用方不得忽略
static func fail(why: String) -> Dictionary:
	return {"ok": false, "value": null, "why": why}

## 求值入口；depth 由递归内部自增，外部传 0。
## 自阶段二起改为可等待协程：表达式里的具名调用可能等待玩家交互（菜单 / 对话框）。
## 调用方必须 await，不能把协程对象当结果用。
static func eval(expr: Variant, host: Object, scope: Dictionary, depth: int = 0) -> Dictionary:
	if depth > MAX_EXPR_DEPTH:
		return fail("表达式嵌套超过 %d 层" % MAX_EXPR_DEPTH)
	if expr == null:
		return ok(null)
	var ty := typeof(expr)
	if ty == TYPE_BOOL or ty == TYPE_INT or ty == TYPE_FLOAT or ty == TYPE_STRING:
		return ok(expr)
	if not (expr is Dictionary):
		return fail("表达式类型不支持：%s" % type_string(ty))
	var node: Dictionary = expr
	var tag := String(node.get("e", ""))
	match tag:
		"call": return await _eval_call(node, host, scope, depth)
		"index": return await _eval_index(node, host, scope, depth)
		"field": return await _eval_field(node, host, scope, depth)
		"var": return await _eval_var(node, host, scope)
		"binop": return await _eval_binop(node, host, scope, depth)
		"unop": return await _eval_unop(node, host, scope, depth)
		"raw":
			return await _eval_raw(node, host, scope, depth)
		"":
			return fail("表达式字典缺少 e 标识：%s" % JSON.stringify(node))
		_:
			return fail("未实现的表达式类型 \"%s\"" % tag)

## instruct_N(...) 作为表达式：取该指令的返回值
static func _eval_call(node: Dictionary, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	var name := String(node.get("name", ""))
	if not name.begins_with(INSTRUCT_PREFIX):
		return await _eval_named_call(node, name, host, scope, depth)
	var op_text := name.substr(INSTRUCT_PREFIX.length())
	if not op_text.is_valid_int():
		return fail("表达式函数名非法：%s" % name)
	var op := int(op_text)
	if not EventOpcodes.has_opcode(op):
		return fail("指令号 %d 超出 0..67" % op)
	var raw_args: Variant = node.get("args", [])
	if not (raw_args is Array):
		return fail("%s 的 args 不是数组" % name)
	var argv: Array = []
	var i := 0
	for one in raw_args:
		var r: Dictionary = await eval(one, host, scope, depth + 1)
		if not bool(r.get("ok", false)):
			return fail("%s 第 %d 个参数无法求值：%s" % [name, i + 1, String(r.get("why", ""))])
		argv.append(r.get("value"))
		i += 1
	if host == null or not host.has_method("call_op"):
		return fail("宿主未实现 call_op，取不到指令 %d 的返回值" % op)
	var eff: Variant = await host.call("call_op", op, argv)
	if not (eff is Dictionary):
		return fail("指令 %d 的执行记录不是字典" % op)
	var eff_d: Dictionary = eff
	if not eff_d.has("value") or eff_d["value"] == null:
		var why := "指令 %d 不产生可用的返回值" % op
		var todo := String(eff_d.get("todo", ""))
		var detail := String(eff_d.get("detail", ""))
		if not todo.is_empty():
			why += "（%s）" % todo
		elif not detail.is_empty():
			why += "（%s）" % detail
		return fail(why)
	return ok(eff_d["value"])

## 具名函数调用（WarMain / inbag / SetPersonKF / math.random …）走宿主同一张映射表
static func _eval_named_call(node: Dictionary, name: String, host: Object, scope: Dictionary,
		depth: int) -> Dictionary:
	if host == null or not host.has_method("call_fn"):
		return fail("表达式函数 %s 未接线（宿主没有 call_fn）" % name)
	var raw_args: Variant = node.get("args", [])
	if not (raw_args is Array):
		return fail("%s 的 args 不是数组" % name)
	var argv: Array = []
	var i := 0
	for one in raw_args:
		var r: Dictionary = await eval(one, host, scope, depth + 1)
		if not bool(r.get("ok", false)):
			return fail("%s 第 %d 个参数无法求值：%s" % [name, i + 1, String(r.get("why", ""))])
		argv.append(r.get("value"))
		i += 1
	var res: Variant = await host.call("call_fn", name, argv)
	if not (res is Dictionary):
		return fail("%s 的调用记录不是字典" % name)
	var rd: Dictionary = res
	if bool(rd.get("ok", false)):
		if rd.has("value") and rd["value"] != null:
			return ok(rd["value"])
		return fail("%s 不产生返回值，不能当表达式用（%s）" % [name, String(rd.get("detail", ""))])
	var why := String(rd.get("note", ""))
	if why.is_empty():
		why = String(rd.get("detail", ""))
	return fail("%s 无法求值：%s" % [name, why])

static func _eval_index(node: Dictionary, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	var base: Dictionary = await eval(node.get("base"), host, scope, depth + 1)
	if not bool(base.get("ok", false)):
		return fail("索引基对象无法求值：%s" % String(base.get("why", "")))
	var key: Dictionary = await eval(node.get("key"), host, scope, depth + 1)
	if not bool(key.get("ok", false)):
		return fail("索引键无法求值：%s" % String(key.get("why", "")))
	return lookup(base.get("value"), key.get("value"), "索引")

static func _eval_field(node: Dictionary, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	var base: Dictionary = await eval(node.get("base"), host, scope, depth + 1)
	if not bool(base.get("ok", false)):
		return fail("字段基对象无法求值：%s" % String(base.get("why", "")))
	return lookup(base.get("value"), String(node.get("name", "")), "字段")

static func _eval_var(node: Dictionary, host: Object, scope: Dictionary) -> Dictionary:
	var name := String(node.get("name", ""))
	if scope != null and not scope.is_empty() and scope.has(name):
		return ok(scope[name])
	if host != null and host.has_method("get_var_value"):
		return _as_result(await host.call("get_var_value", name))
	if host != null and host.has_method("get_global_value"):
		return _as_result(await host.call("get_global_value", name))
	return fail("变量 %s 未定义（宿主未提供变量解析）" % name)

static func _eval_binop(node: Dictionary, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	var op := String(node.get("op", ""))
	if op == "and" or op == "or":
		var left: Dictionary = await eval(node.get("l"), host, scope, depth + 1)
		if not bool(left.get("ok", false)):
			return fail("左操作数无法求值：%s" % String(left.get("why", "")))
		var lt := truthy(left.get("value"))
		if op == "and" and not lt:
			return ok(left.get("value"))
		if op == "or" and lt:
			return ok(left.get("value"))
		var right: Dictionary = await eval(node.get("r"), host, scope, depth + 1)
		if not bool(right.get("ok", false)):
			return fail("右操作数无法求值：%s" % String(right.get("why", "")))
		return ok(right.get("value"))
	var l: Dictionary = await eval(node.get("l"), host, scope, depth + 1)
	if not bool(l.get("ok", false)):
		return fail("左操作数无法求值：%s" % String(l.get("why", "")))
	var r: Dictionary = await eval(node.get("r"), host, scope, depth + 1)
	if not bool(r.get("ok", false)):
		return fail("右操作数无法求值：%s" % String(r.get("why", "")))
	var lv: Variant = l.get("value")
	var rv: Variant = r.get("value")
	if op == "==" or op == "~=":
		var same := equal_to(lv, rv)
		return ok(same if op == "==" else not same)
	if op == "+" and (lv is String or rv is String):
		return ok(str(lv) + str(rv))
	if not is_number(lv) or not is_number(rv):
		return fail("运算符 %s 需要数值，实际 %s / %s" % [op, type_string(typeof(lv)), type_string(typeof(rv))])
	var a := float(lv)
	var b := float(rv)
	var both_int := typeof(lv) == TYPE_INT and typeof(rv) == TYPE_INT
	match op:
		"<": return ok(a < b)
		">": return ok(a > b)
		"<=": return ok(a <= b)
		">=": return ok(a >= b)
		"+": return ok(int(lv) + int(rv) if both_int else a + b)
		"-": return ok(int(lv) - int(rv) if both_int else a - b)
		"*": return ok(int(lv) * int(rv) if both_int else a * b)
		"/":
			if b == 0.0:
				return fail("除零：%s / %s" % [str(a), str(b)])
			return ok(a / b)
		"%":
			if b == 0.0:
				return fail("除零取模：%s %% %s" % [str(a), str(b)])
			return ok(int(fposmod(a, b)) if both_int else fposmod(a, b))
		_:
			return fail("未实现的二元运算符 \"%s\"" % op)

static func _eval_unop(node: Dictionary, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	var op := String(node.get("op", ""))
	var v: Dictionary = await eval(node.get("v"), host, scope, depth + 1)
	if not bool(v.get("ok", false)):
		return fail("操作数无法求值：%s" % String(v.get("why", "")))
	var vv: Variant = v.get("value")
	if op == "not":
		return ok(not truthy(vv))
	if op == "-":
		if not is_number(vv):
			return fail("取负需要数值，实际 %s" % type_string(typeof(vv)))
		return ok(-float(vv))
	return fail("未实现的一元运算符 \"%s\"" % op)

## raw 表达式求值入口：交给 Lua 子集求值器（event_raw.gd）。
## 变量先读当前 scope，再回落宿主 get_var_value；具名调用走宿主 call_fn。
static func _eval_raw(node: Dictionary, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	var code := String(node.get("code", ""))
	if code.strip_edges().is_empty():
		return fail("raw 表达式为空")
	return await Raw.eval(code, host, scope, depth + 1)

## 索引 / 字段取值：数组按下标、字典按键；缺键显式失败
static func lookup(base: Variant, key: Variant, what: String) -> Dictionary:
	if base is Array:
		if not is_number(key):
			return fail("%s：数组下标不是数字（%s）" % [what, type_string(typeof(key))])
		var idx := int(key)
		var arr: Array = base
		if idx < 0 or idx >= arr.size():
			return fail("%s：数组下标 %d 越界（长度 %d）" % [what, idx, arr.size()])
		return ok(arr[idx])
	if base is Dictionary:
		var d: Dictionary = base
		if d.has(key):
			return ok(d[key])
		# JSON 里数字默认解析为 float（如 608.0），而表键可能为 int（608）或 String（"608"）
		if is_number(key):
			var ik := int(key)
			if d.has(ik):
				return ok(d[ik])
			if d.has(str(ik)):
				return ok(d[str(ik)])
		if key is String and String(key).is_valid_int() and d.has(int(key)):
			return ok(d[int(key)])
		return fail("%s：键 %s 不存在（该字段可能未接线）" % [what, key_text(key)])
	return fail("%s：%s 不可索引" % [what, type_string(typeof(base))])

## 数值判定：bool 不算数值（Lua 里 true + 1 会报错）
static func is_number(v: Variant) -> bool:
	var ty := typeof(v)
	return ty == TYPE_INT or ty == TYPE_FLOAT

## Lua 真值语义：只有 false 与 nil 为假
static func truthy(v: Variant) -> bool:
	if v == null:
		return false
	if v is bool:
		return v
	return true

## 相等判定：同为数值按数值比，否则按类型比，字符串与数字不互等
static func equal_to(a: Variant, b: Variant) -> bool:
	if a == null or b == null:
		return a == null and b == null
	if is_number(a) and is_number(b):
		return float(a) == float(b)
	if typeof(a) != typeof(b):
		return false
	return a == b

## 键的可读文本
static func key_text(key: Variant) -> String:
	if key is String:
		return "\"%s\"" % key
	if key == null:
		return "null"
	return str(key)

## 把宿主返回值规整成 {ok,value,why}；宿主返回非字典时显式报错
static func _as_result(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return fail("宿主返回值不是 {ok,value,why} 结构")
	var d: Dictionary = raw
	return {
		"ok": bool(d.get("ok", false)),
		"value": d.get("value"),
		"why": String(d.get("why", "")),
	}

## 表达式的单行可读文本，供执行轨迹 / 面板展示（不求值）
static func to_text(expr: Variant, depth: int = 0) -> String:
	if depth > MAX_EXPR_DEPTH:
		return "…"
	if expr == null:
		return "null"
	if expr is bool:
		return "true" if bool(expr) else "false"
	if expr is int or expr is float:
		return str(expr)
	if expr is String:
		return "\"%s\"" % expr
	if not (expr is Dictionary):
		return "?"
	var node: Dictionary = expr
	var tag := String(node.get("e", ""))
	match tag:
		"call":
			var parts: Array[String] = []
			var raw_args: Variant = node.get("args", [])
			if raw_args is Array:
				for one in raw_args:
					parts.append(to_text(one, depth + 1))
			return "%s(%s)" % [String(node.get("name", "?")), ", ".join(parts)]
		"index":
			return "%s[%s]" % [to_text(node.get("base"), depth + 1), to_text(node.get("key"), depth + 1)]
		"field":
			return "%s.%s" % [to_text(node.get("base"), depth + 1), String(node.get("name", ""))]
		"var":
			return String(node.get("name", "?"))
		"binop":
			return "(%s %s %s)" % [to_text(node.get("l"), depth + 1), String(node.get("op", "?")), to_text(node.get("r"), depth + 1)]
		"unop":
			return "%s %s" % [String(node.get("op", "?")), to_text(node.get("v"), depth + 1)]
		"raw":
			return "<raw>%s" % String(node.get("code", ""))
		_:
			return "<%s>" % tag
