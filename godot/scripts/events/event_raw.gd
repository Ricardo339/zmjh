## raw 表达式求值器：求值 event_program@2 转写时未结构化的 Lua 表达式子集。
##
## 真实验据（event_programs.json，113 条唯一 raw 式）只用到：
##   字面量（数字 / 字符串 / nil）、表构造（位置字段、[k]=v、name=v、嵌套表中表）、
##   `#` 长度、`..` 拼接、`+` 算术、变量、点 / 下标索引、具名函数调用、
##   `:` 字符串方法调用（reverse / sub）。
## 这里按 Lua 5.1 的优先级与类型规则实现同一子集，并额外保留比较 / 逻辑 / 四则，
## 让转写以后出现的新 raw 式也能直接求值。
##
## 语义约定：
##   · 表一律为 Dictionary + 1 基整数键（位置字段从 1 起；显式 [k]=v 不移动位置计数）；
##   · `#` 对表取 1 起的连续整数键个数（Lua border），对字符串取 UTF-8 字节数；
##   · 只有 false / nil 为假值；`+` 只做数值加法（不做字符串拼接，拼接只有 `..`）；
##   · `..` 连接数字 / 字符串，遇 nil / 布尔 / 表失败（Lua 同样报错）；
##   · 调用具名函数走宿主 EventRunner.call_fn；宿主值不支持就显式失败，不猜值。
##
## 失败一律返回 {"ok": false, "value": null, "why": ...}，由 EventExpr 写进执行轨迹。
extends RefCounted

const MAX_DEPTH := 64

class Parser:
	var toks: Array = []
	var pos: int = 0
	var err: String = ""

	func peek() -> Dictionary:
		if pos >= toks.size():
			return {"t": "eof", "v": ""}
		return toks[pos]

	func advance() -> Dictionary:
		var t := peek()
		pos += 1
		return t

	func at_sym(s: String) -> bool:
		var t := peek()
		return t.get("t", "") == "sym" and t.get("v", "") == s

	func at_name(s: String) -> bool:
		var t := peek()
		return t.get("t", "") == "name" and t.get("v", "") == s

	func expect_sym(s: String) -> bool:
		if at_sym(s):
			pos += 1
			return true
		err = "期望 '%s'，遇到 '%s'" % [s, str(peek().get("v", ""))]
		return false

	func parse_expr() -> Variant:
		return _parse_or()

	func _parse_or() -> Variant:
		var left: Variant = _parse_and()
		if left == null:
			return null
		while at_name("or"):
			pos += 1
			var right: Variant = _parse_and()
			if right == null:
				return null
			left = {"k": "binop", "op": "or", "l": left, "r": right}
		return left

	func _parse_and() -> Variant:
		var left: Variant = _parse_cmp()
		if left == null:
			return null
		while at_name("and"):
			pos += 1
			var right: Variant = _parse_cmp()
			if right == null:
				return null
			left = {"k": "binop", "op": "and", "l": left, "r": right}
		return left

	func _parse_cmp() -> Variant:
		var left: Variant = _parse_concat()
		if left == null:
			return null
		while true:
			var t := peek()
			if t.get("t", "") != "sym" or not ["==", "~=", "<", ">", "<=", ">="].has(t.get("v", "")):
				break
			var op := String(t.get("v", ""))
			pos += 1
			var right: Variant = _parse_concat()
			if right == null:
				return null
			left = {"k": "binop", "op": op, "l": left, "r": right}
		return left

	func _parse_concat() -> Variant:
		var left: Variant = _parse_add()
		if left == null:
			return null
		while at_sym(".."):
			pos += 1
			var right: Variant = _parse_add()
			if right == null:
				return null
			left = {"k": "binop", "op": "..", "l": left, "r": right}
		return left

	func _parse_add() -> Variant:
		var left: Variant = _parse_mul()
		if left == null:
			return null
		while at_sym("+") or at_sym("-"):
			var op := String(peek().get("v", ""))
			pos += 1
			var right: Variant = _parse_mul()
			if right == null:
				return null
			left = {"k": "binop", "op": op, "l": left, "r": right}
		return left

	func _parse_mul() -> Variant:
		var left: Variant = _parse_unary()
		if left == null:
			return null
		while at_sym("*") or at_sym("/") or at_sym("%"):
			var op := String(peek().get("v", ""))
			pos += 1
			var right: Variant = _parse_unary()
			if right == null:
				return null
			left = {"k": "binop", "op": op, "l": left, "r": right}
		return left

	func _parse_unary() -> Variant:
		if at_sym("-") or at_sym("#"):
			var op := String(peek().get("v", ""))
			pos += 1
			var v: Variant = _parse_unary()
			if v == null:
				return null
			return {"k": "unop", "op": op, "v": v}
		if at_name("not"):
			pos += 1
			var v2: Variant = _parse_unary()
			if v2 == null:
				return null
			return {"k": "unop", "op": "not", "v": v2}
		return _parse_postfix()

	func _parse_postfix() -> Variant:
		var node: Variant = _parse_primary()
		if node == null:
			return null
		while true:
			if at_sym("."):
				pos += 1
				var t := peek()
				if t.get("t", "") != "name":
					err = "'.' 后需要字段名"
					return null
				pos += 1
				node = {"k": "field", "base": node, "n": String(t.get("v", ""))}
			elif at_sym("["):
				pos += 1
				var key: Variant = parse_expr()
				if key == null:
					return null
				if not expect_sym("]"):
					return null
				node = {"k": "index", "base": node, "key": key}
			elif at_sym(":"):
				pos += 1
				var t2 := peek()
				if t2.get("t", "") != "name":
					err = "':' 后需要方法名"
					return null
				pos += 1
				var margs: Variant = _parse_args()
				if margs == null:
					return null
				node = {"k": "mcall", "base": node, "name": String(t2.get("v", "")), "args": margs}
			elif at_sym("("):
				var args: Variant = _parse_args()
				if args == null:
					return null
				var fname := _pure_name(node)
				if fname.is_empty():
					err = "只支持具名函数调用"
					return null
				node = {"k": "call", "n": fname, "args": args}
			else:
				break
		return node

	func _pure_name(node: Variant) -> String:
		if not (node is Dictionary):
			return ""
		var d: Dictionary = node
		match String(d.get("k", "")):
			"name":
				return String(d.get("n", ""))
			"field":
				var b := _pure_name(d.get("base"))
				if b.is_empty():
					return ""
				return b + "." + String(d.get("n", ""))
		return ""

	func _parse_primary() -> Variant:
		var t := peek()
		var ty := String(t.get("t", ""))
		if ty == "num" or ty == "str":
			pos += 1
			return {"k": "lit", "v": t.get("v")}
		if ty == "name":
			pos += 1
			var nm := String(t.get("v", ""))
			if nm == "nil":
				return {"k": "lit", "v": null}
			if nm == "true":
				return {"k": "lit", "v": true}
			if nm == "false":
				return {"k": "lit", "v": false}
			return {"k": "name", "n": nm}
		if ty == "sym" and t.get("v", "") == "(":
			pos += 1
			var e: Variant = parse_expr()
			if e == null:
				return null
			if not expect_sym(")"):
				return null
			return e
		if ty == "sym" and t.get("v", "") == "{":
			return _parse_table()
		err = "无法识别的 token '%s'" % str(t.get("v", ""))
		return null

	func _parse_args() -> Variant:
		if not expect_sym("("):
			return null
		var args: Array = []
		if at_sym(")"):
			pos += 1
			return args
		while true:
			var e: Variant = parse_expr()
			if e == null:
				return null
			args.append(e)
			if at_sym(","):
				pos += 1
				continue
			if at_sym(")"):
				pos += 1
				return args
			err = "函数参数列表缺少 ',' 或 ')'"
			return null
		return null

	func _parse_table() -> Variant:
		if not expect_sym("{"):
			return null
		var items: Array = []
		while not at_sym("}"):
			if peek().get("t", "") == "eof":
				err = "表未闭合"
				return null
			var key_node: Variant = null
			if at_sym("["):
				pos += 1
				key_node = parse_expr()
				if key_node == null:
					return null
				if not expect_sym("]"):
					return null
				if not expect_sym("="):
					return null
			elif peek().get("t", "") == "name" and pos + 1 < toks.size() \
					and toks[pos + 1].get("t", "") == "sym" and toks[pos + 1].get("v", "") == "=":
				var name_tok: Dictionary = advance()
				pos += 1
				key_node = {"k": "lit", "v": String(name_tok.get("v", ""))}
			var val: Variant = parse_expr()
			if val == null:
				return null
			items.append({"key": key_node, "value": val})
			if at_sym(",") or at_sym(";"):
				pos += 1
				continue
			if at_sym("}"):
				break
			err = "表元素之间缺少 ','"
			return null
		if not expect_sym("}"):
			return null
		return {"k": "table", "items": items}

static func ok(value: Variant) -> Dictionary:
	return {"ok": true, "value": value, "why": ""}

static func fail(why: String) -> Dictionary:
	return {"ok": false, "value": null, "why": why}

## 入口：解析并求值一段 raw Lua 表达式；失败返回 {ok:false, why}
static func eval(code: String, host: Object, scope: Dictionary, depth: int = 0) -> Dictionary:
	if depth > MAX_DEPTH:
		return fail("raw 表达式嵌套超过 %d 层" % MAX_DEPTH)
	var tk := _tokenize(code)
	if not String(tk.get("error", "")).is_empty():
		return fail("raw 解析失败：%s（代码：%s）" % [String(tk.get("error", "")), code])
	var p := Parser.new()
	p.toks = tk.get("toks", [])
	var ast: Variant = p.parse_expr()
	if p.err.is_empty() and p.peek().get("t", "") != "eof":
		p.err = "表达式末尾有多余内容"
	if not p.err.is_empty() or ast == null:
		return fail("raw 解析失败：%s（代码：%s）" % [p.err, code])
	return await _eval_node(ast, host, scope, depth + 1)

# ------------------------------------------------------------------ 求值

static func _eval_node(node: Variant, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	if depth > MAX_DEPTH:
		return fail("raw 表达式嵌套超过 %d 层" % MAX_DEPTH)
	if not (node is Dictionary):
		return fail("raw 节点不是字典")
	var nd: Dictionary = node
	match String(nd.get("k", "")):
		"lit":
			return ok(nd.get("v"))
		"name":
			return await _eval_name(String(nd.get("n", "")), host, scope)
		"field":
			var b: Dictionary = await _eval_node(nd.get("base"), host, scope, depth + 1)
			if not bool(b.get("ok", false)):
				return fail("raw 字段基对象无法求值：%s" % String(b.get("why", "")))
			return _lookup(b.get("value"), String(nd.get("n", "")), "raw 字段")
		"index":
			var b2: Dictionary = await _eval_node(nd.get("base"), host, scope, depth + 1)
			if not bool(b2.get("ok", false)):
				return fail("raw 索引基对象无法求值：%s" % String(b2.get("why", "")))
			var k2: Dictionary = await _eval_node(nd.get("key"), host, scope, depth + 1)
			if not bool(k2.get("ok", false)):
				return fail("raw 索引键无法求值：%s" % String(k2.get("why", "")))
			return _lookup(b2.get("value"), k2.get("value"), "raw 索引")
		"call":
			var name := String(nd.get("n", ""))
			var argv: Array = []
			for a in nd.get("args", []):
				var r: Dictionary = await _eval_node(a, host, scope, depth + 1)
				if not bool(r.get("ok", false)):
					return fail("raw 调用 %s 的参数无法求值：%s" % [name, String(r.get("why", ""))])
				argv.append(r.get("value"))
			return await _call_fn(name, argv, host)
		"mcall":
			var mb: Dictionary = await _eval_node(nd.get("base"), host, scope, depth + 1)
			if not bool(mb.get("ok", false)):
				return fail("raw 方法调用的基对象无法求值：%s" % String(mb.get("why", "")))
			var margs: Array = []
			for a in nd.get("args", []):
				var r2: Dictionary = await _eval_node(a, host, scope, depth + 1)
				if not bool(r2.get("ok", false)):
					return fail("raw 方法 %s 的参数无法求值：%s" % [String(nd.get("name", "")), String(r2.get("why", ""))])
				margs.append(r2.get("value"))
			return _method(mb.get("value"), String(nd.get("name", "")), margs)
		"table":
			var d := {}
			var idx := 1
			for it in nd.get("items", []):
				var item: Dictionary = it
				var vr: Dictionary = await _eval_node(item.get("value"), host, scope, depth + 1)
				if not bool(vr.get("ok", false)):
					return fail("raw 表元素无法求值：%s" % String(vr.get("why", "")))
				if item.get("key") == null:
					d[idx] = vr.get("value")
					idx += 1
				else:
					var kr: Dictionary = await _eval_node(item.get("key"), host, scope, depth + 1)
					if not bool(kr.get("ok", false)):
						return fail("raw 表键无法求值：%s" % String(kr.get("why", "")))
					d[kr.get("value")] = vr.get("value")
			return ok(d)
		"unop":
			return await _eval_unop(nd, host, scope, depth)
		"binop":
			return await _eval_binop(nd, host, scope, depth)
		_:
			return fail("raw 未知节点类型 \"%s\"" % String(nd.get("k", "")))

static func _eval_name(name: String, host: Object, scope: Dictionary) -> Dictionary:
	if scope != null and scope.has(name):
		return ok(scope[name])
	if host != null and host.has_method("get_var_value"):
		return _as_result(await host.call("get_var_value", name))
	if host != null and host.has_method("get_global_value"):
		return _as_result(await host.call("get_global_value", name))
	return fail("raw 变量 %s 未定义（宿主未提供变量解析）" % name)

static func _as_result(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return fail("宿主返回值不是 {ok,value,why} 结构")
	var d: Dictionary = raw
	var why := String(d.get("why", ""))
	if why.is_empty():
		why = String(d.get("note", ""))
	return {"ok": bool(d.get("ok", false)), "value": d.get("value"), "why": why}

## 具名调用：先处理纯字符串 / 数字工具，其余交给宿主 call_fn（含事件函数 / 随机 / 时间）
static func _call_fn(name: String, args: Array, host: Object) -> Dictionary:
	match name:
		"tostring":
			return ok(_lua_text(args[0]) if not args.is_empty() else "nil")
		"tonumber":
			return _to_number(args[0] if not args.is_empty() else null)
		"string.sub":
			if args.is_empty() or not (args[0] is String):
				return fail("string.sub 第一个参数不是字符串")
			return _string_sub(String(args[0]), args.slice(1))
		"string.len":
			if args.is_empty() or not (args[0] is String):
				return fail("string.len 第一个参数不是字符串")
			return ok(String(args[0]).to_utf8_buffer().size())
		"string.reverse":
			if args.is_empty() or not (args[0] is String):
				return fail("string.reverse 第一个参数不是字符串")
			return _string_reverse(String(args[0]))
		"string.upper":
			if args.is_empty() or not (args[0] is String):
				return fail("string.upper 第一个参数不是字符串")
			return ok(String(args[0]).to_upper())
		"string.lower":
			if args.is_empty() or not (args[0] is String):
				return fail("string.lower 第一个参数不是字符串")
			return ok(String(args[0]).to_lower())
	if host != null and host.has_method("call_fn"):
		var res: Variant = await host.call("call_fn", name, args)
		if not (res is Dictionary):
			return fail("raw 调用 %s：宿主返回值不是字典" % name)
		var d: Dictionary = res
		if bool(d.get("ok", false)):
			if d.has("value") and d["value"] != null:
				return ok(d["value"])
			return fail("raw 调用 %s 不产生返回值，不能当表达式用（%s）" % [name, String(d.get("detail", ""))])
		var why := String(d.get("note", ""))
		if why.is_empty():
			why = String(d.get("detail", ""))
		return fail("raw 调用 %s 无法求值：%s" % [name, why])
	return fail("raw 调用 %s：宿主没有 call_fn" % name)

static func _method(base: Variant, name: String, args: Array) -> Dictionary:
	if base is String:
		match name:
			"reverse":
				return _string_reverse(String(base))
			"sub":
				return _string_sub(String(base), args)
			"len":
				return ok(String(base).to_utf8_buffer().size())
			"upper":
				return ok(String(base).to_upper())
			"lower":
				return ok(String(base).to_lower())
	return fail("raw 方法 %s 不支持（基对象类型 %s）" % [name, type_string(typeof(base))])

## 字符串字节反转（Lua 5.1 的 string 库按字节工作）
static func _string_reverse(s: String) -> Dictionary:
	var bytes := s.to_utf8_buffer()
	var out := PackedByteArray()
	out.resize(bytes.size())
	for i in range(bytes.size()):
		out[i] = bytes[bytes.size() - 1 - i]
	return ok(out.get_string_from_utf8())

## 字符显示宽度（lib.Utf8StringLen/Utf8StringSub 口径：ASCII/半角片假名 1 列、汉字/全角 2 列）。
static func _cp_display_width(cp: int) -> int:
	if cp >= 0xFF61 and cp <= 0xFFDC:
		return 1
	if cp >= 0xFFE8 and cp <= 0xFFEE:
		return 1
	if cp >= 0x2E80 or (cp >= 0xFF00 and cp <= 0xFFEF):
		return 2
	return 1

## stringsub(str, start, end)：按显示列下标截取（src: 31257-31261 / 35038-35043）。
## 负下标按总显示宽度从末尾计；范围落在宽字符中途时保留该完整字符。
static func utf8_display_sub(s: String, start: int, end: int) -> String:
	var n := s.length()
	var widths := PackedInt32Array()
	var total := 0
	for k in range(n):
		var w := _cp_display_width(s.unicode_at(k))
		widths.append(w)
		total += w
	var a := start if start >= 0 else total + start + 1
	var b := end if end >= 0 else total + end + 1
	if a < 1:
		a = 1
	if b > total:
		b = total
	if a > b or a > total:
		return ""
	var out := ""
	var col := 1
	for k in range(n):
		var w := widths[k]
		var c0 := col
		var c1 := col + w - 1
		if c1 >= a and c0 <= b:
			out += s.substr(k, 1)
		col += w
	return out

## string.sub(s, i, j)：Lua 原生按 UTF-8 字节下标截取（显示列口径仅用于 stringsub / lib.Utf8StringSub）。
static func _string_sub(s: String, rest: Array) -> Dictionary:
	var bytes := s.to_utf8_buffer()
	var n := bytes.size()
	var i := 1
	if rest.size() > 0 and is_number(rest[0]):
		i = int(rest[0])
	var j := -1
	if rest.size() > 1 and is_number(rest[1]):
		j = int(rest[1])
	var a := i if i >= 0 else n + i + 1
	var b := j if j >= 0 else n + j + 1
	if a < 1:
		a = 1
	if b > n:
		b = n
	if a > b or a > n:
		return ok("")
	var out := PackedByteArray()
	for k in range(a - 1, b):
		out.append(bytes[k])
	return ok(out.get_string_from_utf8())

static func _to_number(v: Variant) -> Dictionary:
	if is_number(v):
		return ok(v)
	if v is String:
		var s := String(v).strip_edges()
		if s.is_valid_int():
			return ok(int(s))
		if s.is_valid_float():
			return ok(float(s))
	return ok(null)

static func _eval_unop(nd: Dictionary, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	var op := String(nd.get("op", ""))
	var r: Dictionary = await _eval_node(nd.get("v"), host, scope, depth + 1)
	if not bool(r.get("ok", false)):
		return fail("raw 操作数无法求值：%s" % String(r.get("why", "")))
	var v: Variant = r.get("value")
	if op == "not":
		return ok(not _truthy(v))
	if op == "-":
		if not is_number(v):
			return fail("raw 取负需要数值，实际 %s" % type_string(typeof(v)))
		return ok(-float(v) if v is float else -int(v))
	if op == "#":
		if v is String:
			return ok(String(v).to_utf8_buffer().size())
		if v is Array:
			return ok((v as Array).size())
		if v is Dictionary:
			var d: Dictionary = v
			var n := 1
			while d.has(n):
				n += 1
			return ok(n - 1)
		return fail("raw '#' 需要字符串或表，实际 %s" % type_string(typeof(v)))
	return fail("raw 未实现的一元运算符 \"%s\"" % op)

static func _eval_binop(nd: Dictionary, host: Object, scope: Dictionary, depth: int) -> Dictionary:
	var op := String(nd.get("op", ""))
	if op == "and" or op == "or":
		var left: Dictionary = await _eval_node(nd.get("l"), host, scope, depth + 1)
		if not bool(left.get("ok", false)):
			return fail("raw 左操作数无法求值：%s" % String(left.get("why", "")))
		var lt := _truthy(left.get("value"))
		if op == "and" and not lt:
			return ok(left.get("value"))
		if op == "or" and lt:
			return ok(left.get("value"))
		var right: Dictionary = await _eval_node(nd.get("r"), host, scope, depth + 1)
		if not bool(right.get("ok", false)):
			return fail("raw 右操作数无法求值：%s" % String(right.get("why", "")))
		return ok(right.get("value"))
	var l: Dictionary = await _eval_node(nd.get("l"), host, scope, depth + 1)
	if not bool(l.get("ok", false)):
		return fail("raw 左操作数无法求值：%s" % String(l.get("why", "")))
	var r: Dictionary = await _eval_node(nd.get("r"), host, scope, depth + 1)
	if not bool(r.get("ok", false)):
		return fail("raw 右操作数无法求值：%s" % String(r.get("why", "")))
	var lv: Variant = l.get("value")
	var rv: Variant = r.get("value")
	if op == "..":
		if not (lv is String or is_number(lv)) or not (rv is String or is_number(rv)):
			return fail("raw '..' 需要数字或字符串，实际 %s / %s" % [type_string(typeof(lv)), type_string(typeof(rv))])
		return ok(_lua_text(lv) + _lua_text(rv))
	if op == "==" or op == "~=":
		var same := _equal_to(lv, rv)
		return ok(same if op == "==" else not same)
	if op in ["<", ">", "<=", ">="]:
		if is_number(lv) and is_number(rv):
			var a := float(lv)
			var b := float(rv)
			match op:
				"<": return ok(a < b)
				">": return ok(a > b)
				"<=": return ok(a <= b)
				_: return ok(a >= b)
		if lv is String and rv is String:
			match op:
				"<": return ok(String(lv) < String(rv))
				">": return ok(String(lv) > String(rv))
				"<=": return ok(String(lv) <= String(rv))
				_: return ok(String(lv) >= String(rv))
		return fail("raw 比较 %s 需要同为数字或同为字符串" % op)
	if not is_number(lv) or not is_number(rv):
		return fail("raw 运算符 %s 需要数值，实际 %s / %s" % [op, type_string(typeof(lv)), type_string(typeof(rv))])
	var x := float(lv)
	var y := float(rv)
	var both_int := lv is int and rv is int
	match op:
		"+":
			return ok(int(lv) + int(rv) if both_int else x + y)
		"-":
			return ok(int(lv) - int(rv) if both_int else x - y)
		"*":
			return ok(int(lv) * int(rv) if both_int else x * y)
		"/":
			if y == 0.0:
				return fail("raw 除零")
			return ok(x / y)
		"%":
			if y == 0.0:
				return fail("raw 取模除零")
			return ok(int(fposmod(x, y)) if both_int else fposmod(x, y))
		"^":
			return ok(pow(x, y))
	return fail("raw 未实现的二元运算符 \"%s\"" % op)

static func _lookup(base: Variant, key: Variant, what: String) -> Dictionary:
	if base is Dictionary:
		var d: Dictionary = base
		if d.has(key):
			return ok(d[key])
		if key is String and String(key).is_valid_int() and d.has(int(key)):
			return ok(d[int(key)])
		if is_number(key) and d.has(str(int(key))):
			return ok(d[str(int(key))])
		return fail("%s：键 %s 不存在（该字段可能未接线）" % [what, _key_text(key)])
	if base is Array:
		if not is_number(key):
			return fail("%s：数组下标不是数字（%s）" % [what, type_string(typeof(key))])
		var idx := int(key)
		var arr: Array = base
		if idx < 0 or idx >= arr.size():
			return fail("%s：数组下标 %d 越界（长度 %d）" % [what, idx, arr.size()])
		return ok(arr[idx])
	return fail("%s：%s 不可索引" % [what, type_string(typeof(base))])

static func _key_text(key: Variant) -> String:
	if key is String:
		return "\"%s\"" % key
	if key == null:
		return "nil"
	return str(key)

static func is_number(v: Variant) -> bool:
	var ty := typeof(v)
	return ty == TYPE_INT or ty == TYPE_FLOAT

static func _truthy(v: Variant) -> bool:
	if v == null:
		return false
	if v is bool:
		return v
	return true

static func _equal_to(a: Variant, b: Variant) -> bool:
	if a == null or b == null:
		return a == null and b == null
	if is_number(a) and is_number(b):
		return float(a) == float(b)
	if typeof(a) != typeof(b):
		return false
	return a == b

## Lua tostring 口径的数字 / 字符串文本
static func _lua_text(v: Variant) -> String:
	if v == null:
		return "nil"
	if v is bool:
		return "true" if v else "false"
	if v is int:
		return str(v)
	if v is float:
		var f := float(v)
		if is_equal_approx(f, round(f)):
			return str(int(round(f)))
		return str(f)
	return str(v)

# ------------------------------------------------------------------ 词法

static func _is_digit(ch: String) -> bool:
	return ch >= "0" and ch <= "9"

static func _is_ident_start(ch: String) -> bool:
	return (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or ch == "_"

static func _is_ident_char(ch: String) -> bool:
	return _is_ident_start(ch) or _is_digit(ch)

static func _tokenize(code: String) -> Dictionary:
	var toks: Array = []
	var i := 0
	var n := code.length()
	while i < n:
		var ch := code[i]
		if ch == " " or ch == "\t" or ch == "\n" or ch == "\r":
			i += 1
			continue
		if ch == "\"" or ch == "'":
			var quote := ch
			i += 1
			var s := ""
			var closed := false
			while i < n:
				var c := code[i]
				if c == "\\" and i + 1 < n:
					var e := code[i + 1]
					if _is_digit(e):
						var num_txt := ""
						var j := i + 1
						while j < n and num_txt.length() < 3 and _is_digit(code[j]):
							num_txt += code[j]
							j += 1
						s += String.chr(int(num_txt) % 256)
						i = j
						continue
					match e:
						"n": s += "\n"
						"t": s += "\t"
						"r": s += "\r"
						"a": s += String.chr(7)
						"b": s += String.chr(8)
						"f": s += String.chr(12)
						"v": s += String.chr(11)
						"\\": s += "\\"
						"\"": s += "\""
						"'": s += "'"
						_: s += e
					i += 2
					continue
				if c == quote:
					closed = true
					i += 1
					break
				s += c
				i += 1
			if not closed:
				return {"toks": [], "error": "字符串未闭合"}
			toks.append({"t": "str", "v": s})
			continue
		if _is_digit(ch) or (ch == "." and i + 1 < n and _is_digit(code[i + 1])):
			var st := i
			var is_float := false
			while i < n and _is_digit(code[i]):
				i += 1
			if i < n and code[i] == "." and not (i + 1 < n and code[i + 1] == "."):
				is_float = true
				i += 1
				while i < n and _is_digit(code[i]):
					i += 1
			if i < n and (code[i] == "e" or code[i] == "E"):
				is_float = true
				i += 1
				if i < n and (code[i] == "+" or code[i] == "-"):
					i += 1
				while i < n and _is_digit(code[i]):
					i += 1
			var txt := code.substr(st, i - st)
			if is_float:
				toks.append({"t": "num", "v": float(txt)})
			else:
				toks.append({"t": "num", "v": int(txt)})
			continue
		if _is_ident_start(ch):
			var st2 := i
			while i < n and _is_ident_char(code[i]):
				i += 1
			toks.append({"t": "name", "v": code.substr(st2, i - st2)})
			continue
		if i + 1 < n:
			var two := code.substr(i, 2)
			if two in ["..", "==", "~=", "<=", ">="]:
				toks.append({"t": "sym", "v": two})
				i += 2
				continue
		if "{}()[],=+-*/%^#.:<>;".contains(ch):
			toks.append({"t": "sym", "v": ch})
			i += 1
			continue
		return {"toks": [], "error": "无法识别的字符 '%s'" % ch}
	toks.append({"t": "eof", "v": ""})
	return {"toks": toks, "error": ""}
