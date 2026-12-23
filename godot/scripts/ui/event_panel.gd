## 事件槽信息面板：展示事件元数据 + 程序执行结果 + 数据接线缺口。
##
## 本版本能做什么：
##   · 68 条事件指令（instruct_0 .. instruct_67）的语义已实现（scripts/events/event_interpreter.gd）；
##   · event_program@2 结构化事件体（if / for / forin / while / local / assign / return /
##     call / talk / callfn / unsupported）由 EventRunner 执行，本面板显示执行轨迹、
##     对白原文、无法求值的位置与原因；
##   · event_program@1 扁平指令序列仍可执行（同面板，标记为 @1）；
##   · 事件上下文接的是工程真实数据（roles.json / items.json / scenes.json /
##     save_state.json）；主角写操作落在 Game.state。
## 本版本不能做什么（面板如实写缺口，不填占位故事）：
##   · 事件体数据 event_programs.json 若不存在，就没有可执行的事件体；
##   · 对白 / 战斗 / 地图 / 音频 / 菜单类渲染尚未接线，效果记录里标「需引擎」；
##   · 人物 品德 / 声望 等字段 roles.json 未导出，读到的是运行期默认 0。
class_name EventPanel
extends Control

## 新加的 class_name 未进全局类缓存前也能实例化，故用 preload
const RUNNER_SCRIPT := preload("res://scripts/events/event_runner.gd")
const DialogueTextParser := preload("res://scripts/ui/dialogue_text_parser.gd")

const MAX_TRACE_ROWS := 24
const MAX_TALK_ROWS := 6

var _body: VBoxContainer
var _store: EventProgramStore
var _interp: EventInterpreter
var _runner: RefCounted
var _ctx: EventContext
var _gap_label: Label

func _ready() -> void:
	# 与 TransportPanel 同理：自身由 .new() 挂到 CanvasLayer，必须先铺满视口，
	# 否则 FULL_RECT 子节点尺寸为 0，卡片会整个跑到屏幕外。
	# set_anchors_preset() 在已入树的控件上会保持原有矩形（0×0），故必须把 offset 归零。
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 0.0
	offset_top = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	theme = UITheme.make_sw_theme()
	_store = EventProgramStore.new()
	_interp = EventInterpreter.new()
	_runner = RUNNER_SCRIPT.new()
	_runner.store = _store
	_ctx = EventContext.new()
	_build()

func _build() -> void:
	var veil := ColorRect.new()
	veil.color = Color(0.05, 0.08, 0.09, 0.62)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(veil)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(960, 640)
	var sb: StyleBoxFlat = UITheme.sw_card_style(Color(UITheme.SW_IVORY_PURE, 0.97), UITheme.SW_BRASS, 2, 24, 20, 22, 8)
	card.add_theme_stylebox_override("panel", sb)
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(col)

	var title := Label.new()
	title.text = "事件信息"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	col.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 8)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_body)

	_gap_label = Label.new()
	_gap_label.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	_gap_label.add_theme_font_size_override("font_size", 13)
	_gap_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gap_label.text = "可执行：68 条指令语义 + event_program@2 结构化事件体（有 if / for / call / talk 等控制流）。
	不能用：event_programs.json 若缺失则无事件体；对白 / 战斗 / 地图 / 音频 / 菜单的渲染未接线。
	以下数据缺口逐条列出，不填占位内容。"
	col.add_child(_gap_label)

	var close := Button.new()
	close.text = "关闭 (Esc)"
	close.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	UITheme.style_sw_button(close, "celadon", 16, 8)
	close.pressed.connect(hide)
	col.add_child(close)

## 填充一条事件槽数据。event 为 events_real.json 单条记录。
func setup(event: Dictionary, scene_name: String) -> void:
	for c in _body.get_children():
		c.queue_free()

	var ev1 := int(event.get("event1", -1))
	var ev2 := int(event.get("event2", -1))
	var ev3 := int(event.get("event3", -1))
	var ids: Array[String] = []
	if ev1 > 0:
		ids.append("Event1(主动) #%d" % ev1)
	if ev2 > 0:
		ids.append("Event2(物品) #%d" % ev2)
	if ev3 > 0:
		ids.append("Event3(经过) #%d" % ev3)
	if ids.is_empty():
		ids.append("无触发事件号（锚点 / 纯帧）")

	var kind := String(event.get("slot_kind", "—"))
	var x := int(event.get("x", 0))
	var y := int(event.get("y", 0))
	var pic := int(event.get("current_pic", 0))
	var begin_pic := int(event.get("begin_pic", -1))
	var end_pic := int(event.get("end_pic", -1))
	var conf := String(event.get("confidence", "—"))
	var evidence := String(event.get("evidence", "—"))
	var refs: Array = event.get("closure_refs", [])
	var ref_parts: Array[String] = []
	for r in refs:
		ref_parts.append(str(r))

	_row("场景", scene_name)
	_row("事件号", "、".join(ids))
	_row("槽位类型", kind)
	_row("坐标", "X %d · Y %d" % [x, y])
	_row("图帧", "current %d · begin %d · end %d" % [pic, begin_pic, end_pic])
	_row("置信度", conf)
	_row("软引用", "、".join(ref_parts) if not refs.is_empty() else "无")
	_row("证据", evidence)
	_section("执行")
	await _setup_command_layer(event)

## 事件槽 → 取事件体并执行，把「执行了什么 / 缺什么」如实写进面板
func _setup_command_layer(event: Dictionary) -> void:
	var trigger := EventProgram.trigger_flag_for_slot(event)
	_row("触发类型", EventProgram.trigger_label(trigger))
	_row("指令语义", EventOpcodes.status_line())

	var st := _store.status()
	_row("事件程序库", String(st.get("line", "—")))

	if trigger == 0:
		_row("执行结果", "该槽没有事件号，旧逻辑不会触发任何事件体（oldEventExecute 只在 eventnum > 0 时调用）")
		_add_data_section()
		return

	var prog := _store.resolve_for_slot(event, trigger)
	var eid := _event_id_for(event, trigger)
	if prog == null:
		_row("执行结果", "未执行：事件 #%d 没有事件体数据" % eid)
		_add_data_section()
		return

	var tag := "结构化 @2" if prog.is_structured() else "扁平 @1"
	_row("事件体", "#%d · %s · 顶层语句 %d 个" % [eid, tag, prog.stmt_count()])
	var prof := prog.profile()
	_row("语句分布", _kinds_text(prof.get("node_kinds", {})))
	var exprs: Dictionary = prof.get("expr_kinds", {})
	if not exprs.is_empty():
		_row("表达式分布", _kinds_text(exprs))
	if not prog.issues.is_empty():
		_row("校验问题", "\n".join(prog.issues))
	if not prog.unsupported.is_empty():
		_row("转写期 unsupported", "\n".join(prog.unsupported))

	_ctx.cur_event = eid
	var res: Dictionary = await _runner.run(prog, _ctx)
	var trace_rows: Array = res.get("trace", [])
	var shown := mini(trace_rows.size(), MAX_TRACE_ROWS)
	for i in shown:
		var one: Dictionary = trace_rows[i]
		var mark := "✓" if bool(one.get("ok", false)) else "✗"
		var depth := int(one.get("depth", 1)) - 1
		var indent := "  ".repeat(maxi(depth, 0))
		var line := "%s%s [%s] %s" % [indent, mark, String(one.get("kind", "?")), String(one.get("detail", ""))]
		var todo := String(one.get("todo", ""))
		if not todo.is_empty():
			line += "  ← " + todo
		_row("执行 %d" % (i + 1), line)
	if trace_rows.size() > shown:
		_row("…", "另有 %d 条轨迹未展示" % (trace_rows.size() - shown))

	var talks: Array = res.get("talk_lines", [])
	if not talks.is_empty():
		_section("对白原文")
		var t_shown := mini(talks.size(), MAX_TALK_ROWS)
		for i in t_shown:
			var t: Dictionary = talks[i]
			var who: String = DialogueTextParser.to_plain(String(t.get("name", "")))
			var text: String = DialogueTextParser.to_plain(String(t.get("text", "")))
			var line: String = ("%s：%s" % [who, text]) if not who.is_empty() else text
			_row("对白 %d" % (i + 1), line)
		if talks.size() > t_shown:
			_row("…", "另有 %d 句未展示" % (talks.size() - t_shown))
		_row("渲染", "对白框 / 头像 / 打字机效果需引擎层；文本已完整取得")

	var un: Array = res.get("unevaluable", [])
	if not un.is_empty():
		_section("无法求值（不是 0，也不是 false）")
		var u_shown := mini(un.size(), 6)
		for i in u_shown:
			var u: Dictionary = un[i]
			_row(String(u.get("node", "?")), String(u.get("why", "")))
		if un.size() > u_shown:
			_row("…", "另有 %d 处未展示" % (un.size() - u_shown))

	var stopped := String(res.get("stopped", ""))
	if not stopped.is_empty():
		_row("提前停止", stopped)
	_row("执行汇总", "节点 %d · 循环 %d 轮 · 效果 %d 条（成功 %d / 待补 %d）· 无法求值 %d 处" % [
		int(res.get("nodes", 0)), int(res.get("iterations", 0)),
		(res.get("effects", []) as Array).size(), int(res.get("effects_ok", 0)),
		int(res.get("effects_todo", 0)), un.size(),
	])
	if bool(res.get("has_returned", false)):
		_row("return", "已返回 %s（终止整个事件体）" % str(res.get("return_value")))
	_add_data_section()

## 数据接线：接上了什么、还缺什么、哪些是推测映射
func _add_data_section() -> void:
	_section("数据接线")
	var rep := _ctx.data_report()
	_row("规模", "人物 %d · 物品 %d · 场景 %d · 背包格 %d · 金钱 %d" % [
		int(rep.get("persons", 0)), int(rep.get("things", 0)), int(rep.get("scenes", 0)),
		int(rep.get("bag_slots", 0)), int(rep.get("gold", 0)),
	])
	var bound := _ctx.bound_sources()
	if not bound.is_empty():
		_row("已接上", "\n".join(bound))
	var missing := _ctx.missing_sources()
	if not missing.is_empty():
		_row("仍缺数据", "\n".join(missing))
	var notes := _ctx.binding_notes()
	if not notes.is_empty():
		_row("接线备注", "\n".join(notes))
	var blocked := EventOpcodes.blocked_ids()
	var parts: Array[String] = []
	for b in blocked:
		parts.append(str(b))
	_row("需补条目", "%d 条指令需补数据或补引擎（编号）：%s" % [parts.size(), "、".join(parts)])

## 字典分布 → "if×3 · call×12"（按出现次数降序）
func _kinds_text(kinds: Variant) -> String:
	if not (kinds is Dictionary) or (kinds as Dictionary).is_empty():
		return "—"
	var d: Dictionary = kinds
	var keys := d.keys()
	keys.sort_custom(func(a, b): return int(d[a]) > int(d[b]))
	var parts: Array[String] = []
	for k in keys:
		parts.append("%s×%d" % [str(k), int(d[k])])
	return " · ".join(parts)

func _event_id_for(event: Dictionary, trigger: int) -> int:
	match trigger:
		1: return int(event.get("event1", -1))
		2: return int(event.get("event2", -1))
		3: return int(event.get("event3", -1))
		_: return -1

func _section(title: String) -> void:
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	_body.add_child(l)

func _row(label: String, value: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_child(row)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(110, 0)
	l.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	row.add_child(l)
	var v := Label.new()
	v.text = value
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_color_override("font_color", UITheme.SW_INK)
	v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(v)

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()
