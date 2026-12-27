## 事件执行接入玩法层（阶段一）：子图事件槽真正调用 EventRunner 执行事件体，
## 把对白类效果交给 DialogueBox 逐句展示，执行期写入（人物/背包/场景变量等）留在跨场景
## 持久的 EventContext 上（由 Game 持有）。
##
## 阶段二：交互 UI（ChoicePanel）已接入——对白逐句等待玩家推进，菜单 / 消息框 / 等待按键
## 在事件执行中途真正挂起并取回玩家选择；对白与选择框进行中由 is_busy() 挡住移动与触发。
## 阶段二（跳转）：事件里的 Go_SubScene / Init_SMap / JY.SubScene 写入会向探索层返回
## jump 信息（scene/x/y/dir），由 Explore 在事件体执行完后真正切子地图（落点 / 朝向按原版）。
## 阶段三（进入条件）：事件里的 `JY.Scene[i]["进入条件"] = 0/1` 赋值与指令 39/54 直接写入
## EventContext.scenes；拜师事件结尾的 BaiShi()（runner 未接线）由本层在事件体执行完后
## 调 EventContext.apply_bai_shi() 落地（原版 dream_v2.lua:5054-5080）。
## 菜单面板（menus 子代理交付，见 docs/notes-menus.md §5.10）由本层作为宿主挂到 UILayer：
## ui_item_grid / ui_team / ui_input_num / ui_challenge / ui_trade，面板活动期间 is_busy() 为真。
class_name EventGameplay
extends RefCounted

const RUNNER_SCRIPT := preload("res://scripts/events/event_runner.gd")
const CHOICE_SCRIPT := preload("res://scripts/ui/choice_panel.gd")
const GAIN_TOAST_SCRIPT := preload("res://scripts/ui/gain_toast.gd")
const ITEM_GRID_SCRIPT := preload("res://scripts/ui/menu_panel_item_grid.gd")
const TEAM_SCRIPT := preload("res://scripts/ui/menu_panel_team.gd")
const INPUT_NUM_SCRIPT := preload("res://scripts/ui/menu_panel_input_num.gd")
const CHALLENGE_SCRIPT := preload("res://scripts/ui/menu_panel_challenge.gd")
const TRADE_SCRIPT := preload("res://scripts/ui/menu_panel_trade.gd")
const ENDING_SCRIPT := preload("res://scripts/ui/ending_panel.gd")
const SAVE_LOAD_SCRIPT := preload("res://scripts/ui/save_load_panel.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const FangyuanStoryScript := preload("res://scripts/events/fangyuan_story.gd")
const DEAD_CG := preload("res://assets/ui/pic/4.png")
const NINE_SWORD_EVENT := 100004

signal dialogue_closed
signal event_executed(event_id: int, result: Dictionary)
signal ending_closed

var ctx: EventContext
var store: EventProgramStore
var runner: RefCounted
var dialogue: DialogueBox = null
var choice: Variant = null
var gain_toast: Variant = null
var map_director: Node = null
var last_blocked: String = ""
var _menu_host: Control = null
var _menu_panel: Variant = null
## 通关结局面板（instruct_62 / ui_ending）
var ending_panel: Variant = null
var death_panel: Control = null
var _ending_result: String = "title"

var _dialogue_open := false
## 本次事件执行中有对白经 UI 逐句展示过（结束后不再批量重放）
var _talked_interactively := false
var _skip_talks := false
var _skip_forced_fx := false
var _prev_fx_speed: float = 1.0
var _active_runner: Variant = null
var _skipped_gains: Array[Dictionary] = []
var last_skip_summary: Array[Dictionary] = []
## 事件体正在执行（含等待菜单 / 是非框 / 按键的挂起期间）。
## 执行期间不再触发其他事件槽；对白展示阶段由 _dialogue_open 继续挡住。
var _running := false

func _init(ctx_: EventContext, store_: EventProgramStore) -> void:
	ctx = ctx_
	store = store_
	runner = RUNNER_SCRIPT.new()
	runner.store = store
	# runner._ctx 原本只在 run() 里赋值；run_use_thing 走 call_fn 不经过 run()，
	# 不在这里绑定的话 UseThing 拿到的 ctx 是 null，直接脚本错误（实测：物品 112 学习即崩）。
	runner._ctx = ctx_

## 挂到当前场景的 UILayer 上（每个 Explore 实例挂一次；Game 持有的 ctx 不动）。
func attach_dialogue(host: Control) -> void:
	_menu_host = host
	if dialogue == null or not is_instance_valid(dialogue):
		dialogue = DialogueBox.new()
		dialogue.name = "DialogueBox"
		host.add_child(dialogue)
		dialogue.finished.connect(_on_dialogue_finished)
		if dialogue.has_signal("skip_requested"):
			dialogue.skip_requested.connect(_on_dialogue_skip_requested)
	if choice == null or not is_instance_valid(choice):
		choice = CHOICE_SCRIPT.new()
		choice.name = "ChoicePanel"
		host.add_child(choice)
	if gain_toast == null or not is_instance_valid(gain_toast):
		gain_toast = GAIN_TOAST_SCRIPT.new()
		gain_toast.name = "GainToast"
		host.add_child(gain_toast)
	runner.ui = self

func is_busy() -> bool:
	return _running or ctx.status == 6 or _dialogue_open or (dialogue != null and is_instance_valid(dialogue) and dialogue.is_open()) \
		or (choice != null and is_instance_valid(choice) and choice.is_open()) \
		or (gain_toast != null and is_instance_valid(gain_toast) and gain_toast.is_open()) \
		or (_menu_panel != null and is_instance_valid(_menu_panel) and _menu_panel.is_open()) \
		or (ending_panel != null and is_instance_valid(ending_panel))

## 触发前把当前子图与主角位置 / 朝向同步到事件上下文
## （GetD/SetD 的 -2 归一、GetS/SetS 用当前场景、JY.SubScene / JY.Base["人X1", "人Y1", "人方向"]）。
## 注意：scene_x / scene_y 是原版子地图视口滚动偏移（SubSceneX/Y），不是主角坐标；事件开始时归零。
func sync_scene(block: String, x: int, y: int, dir: int = -1) -> void:
	ctx.cur_scene = int(block) if block.is_valid_int() else -1
	# 原版 JY.Status：主地图 GAME_MMAP=2 / 子地图 GAME_SMAP=4 / 战斗 GAME_WMAP=5。
	# 物品效果（UseThing_Type0/3/4）与 SelectThing / MenuDSJ 的地图态判定都依赖它。
	ctx.status = 4 if ctx.cur_scene >= 0 else 2
	ctx.base["人X1"] = x
	ctx.base["人Y1"] = y
	if dir >= 0:
		ctx.base["人方向"] = dir
	ctx.scene_x = 0
	ctx.scene_y = 0

## 原版 NEvent4（85493–85546）由确认键进入，未登记在普通事件槽表中。
## 检查的是第一格等级，而不是武功 ID；畅想令狐冲也通过 in_team 映射至人物0。
func active_special_slot(block: String, cell: Vector2i, direction: int) -> Dictionary:
	if block != "7" or cell != Vector2i(34, 11) or direction != 2:
		return {}
	if int(ctx.base.get("天书数量", 0)) <= 10 or not ctx.in_team(35) or not ctx.has_item(114):
		return {}
	if ctx.get_s(10, 1, 1, 0) == 1 or ctx.attrib(ctx.map_person(35), "武功等级1") < 990:
		return {}
	if not store.has_program(NINE_SWORD_EVENT):
		store.register(NINE_SWORD_EVENT, {"body": [
			{"t":"callfn", "name":"SetS", "args":[7, 34, 12, 3, 102]},
			{"t":"call", "op":3, "args":[7, 102, 1, 0, 0, 0, 0, 7148, 7148, 7148, 0, 34, 12]},
			{"t":"talk", "text":"九剑似乎另有奥义，却一时参悟不透。", "pid":35, "flag":1},
			{"t":"call", "op":14, "args":[]},
			{"t":"callfn", "name":"SetS", "args":[7, 33, 12, 3, 101]},
			{"t":"call", "op":3, "args":[7, 101, 1, 0, 0, 0, 0, 5896, 5896, 5896, 0, 33, 12]},
			{"t":"call", "op":13, "args":[]},
			{"t":"callfn", "name":"PlayMIDI", "args":[24]},
			{"t":"talk", "text":"冲儿，听完这首歌，好好体会独孤九剑的真髓。", "pid":140, "flag":0},
			{"t":"call", "op":14, "args":[]},
			{"t":"call", "op":3, "args":[7, 101, 0, 0, 0, 0, 0, -1, -1, -1, 0, 33, 12]},
			{"t":"call", "op":13, "args":[]},
			{"t":"callfn", "name":"DrawStrBoxWaitKey", "args":["三日后，令狐冲领悟九剑之秘传。"]},
			{"t":"callfn", "name":"awakening", "args":[35, 2]},
			{"t":"callfn", "name":"SetPersonKF", "args":[35, 1, 47, 991]},
			{"t":"callfn", "name":"SetS", "args":[10, 1, 1, 0, 1]},
			{"t":"call", "op":3, "args":[7, 102, 0, 0, 0, 0, 0, -1, -1, -1, 0, 34, 12]}
		]})
	return {"slot": NINE_SWORD_EVENT, "event1": NINE_SWORD_EVENT}

## 执行一条事件槽。event: events_real.json 槽记录；trigger: 1 主动 / 2 物品 / 3 经过。
## 返回 {ok, event_id, message, lines, result, jump}；对话非空时由 DialogueBox 逐句展示。
func run_slot(event: Dictionary, trigger: int) -> Dictionary:
	if trigger <= 0 or trigger > 3:
		return {"ok": false, "event_id": -1, "message": "该槽没有事件号", "lines": 0}
	var eid := int(event.get("event%d" % trigger, -1))
	if eid <= 0:
		return {"ok": false, "event_id": -1, "message": "该槽没有事件号", "lines": 0}
	# 原版 EventExecute(d_num, flag) 把 JY.CurrentD 设为「事件槽位号」，instruct_3 / SetD 的 -2
	# 归一按槽位号写。槽记录里的 slot 才是槽位号；没有 slot（主地图 / 校验桩）时退回事件号。
	return await run_event(eid, int(event.get("slot", -1)))

## 按事件号执行事件体（事件槽与新档开场事件共用）。
## 返回 {ok, event_id, message, lines, result, jump}；对话非空时由 DialogueBox 逐句展示。
func run_event(eid: int, slot: int = -1) -> Dictionary:
	if eid <= 0:
		return {"ok": false, "event_id": eid, "message": "没有事件号", "lines": 0}
	if is_busy():
		return {"ok": false, "event_id": eid, "message": "对白进行中", "lines": 0}
	if FangyuanStoryScript.is_fangyuan_event(eid):
		FangyuanStoryScript.ensure_registered(store)
	var prog: EventProgram = store.get_program(eid)
	if prog == null:
		last_blocked = "事件 #%d 没有事件体（未还原或为空事件）" % eid
		return {"ok": false, "event_id": eid, "message": last_blocked, "lines": 0}
	# JY.CurrentD = 事件槽位号（不是事件号）。北丑 695 用 instruct_3(-2, -2, …, 696, 697, …)
	# 往「当前槽」写主动 / 物品事件；按事件号归一会写到不存在的槽 695，物品事件就永远触发不了。
	ctx.cur_event = slot if slot >= 0 else eid
	# src: dream_v2_zh.lua:31271：CallCEvent 开始先清 JY.AutoSave。
	ctx.auto_save_flag = 0
	if dialogue != null and is_instance_valid(dialogue):
		dialogue.reset_stage()
	_running = true
	ui_cutscene_begin()
	_talked_interactively = false
	_skip_talks = false
	_skip_forced_fx = false
	_skipped_gains.clear()
	_active_runner = runner
	var res: Dictionary = await runner.run(prog, ctx)
	_active_runner = null
	_running = false
	var terminal: String = String(res.get("terminal", ""))
	if not terminal.is_empty():
		end_skip(true)
		event_executed.emit(eid, res)
		return {"ok": true, "event_id": eid, "message": "", "lines": 0, "result": res, "jump": {}, "terminal": terminal}
	_apply_post_effects(res)
	# 古月方源异界线：事件结束后自动同步凡蛊/境界，并在命中主线节点或新获天书时追加方源局内推演
	var fy_extra_lines: Array = []
	if FangyuanSystemScript.is_fangyuan(ctx.base):
		fy_extra_lines = FangyuanStoryScript.consume_post_event_lines(ctx, eid)
		if map_director != null and is_instance_valid(map_director) and map_director.has_method("_refresh_event_slots"):
			map_director.call("_refresh_event_slots")
	# src: 31289-31305：CallCEvent 结束若 JY.AutoSave==1 → 写自动档（一梦==0 且 模式<2 或 Rogue 列表已满）。
	if ctx.auto_save_flag == 1:
		ctx.auto_save_flag = 0
		if map_director != null and is_instance_valid(map_director) and map_director.has_method("auto_save_now"):
			map_director.call("auto_save_now")
	var lines := _collect_lines(res.get("talk_lines", []))
	if not fy_extra_lines.is_empty():
		var fy_ui := _collect_lines(fy_extra_lines)
		if _talked_interactively and not _skip_talks and dialogue != null and is_instance_valid(dialogue):
			_dialogue_open = true
			dialogue.open_lines(fy_ui)
		else:
			lines.append_array(fy_ui)
	if not _skip_talks and not lines.is_empty() and not _talked_interactively:
		if dialogue != null and is_instance_valid(dialogue):
			_dialogue_open = true
			dialogue.open_lines(lines)
		else:
			# 没有宿主控件时无法展示：文本仍在 result.talk_lines 里，不丢。
			last_blocked = "事件 #%d 有 %d 句对白，但没有可用的对白框" % [eid, lines.size()]
		event_executed.emit(eid, res)
	if not _dialogue_open and (dialogue == null or not is_instance_valid(dialogue) or not dialogue.is_open()):
		var has_jump: bool = res.get("jump", {}) is Dictionary and not (res.get("jump", {}) as Dictionary).is_empty()
		if has_jump and not _skipped_gains.is_empty():
			# 即将切图销毁本场景的 GainToast，先阻塞展示跳过期间变动摘要，避免一帧闪没
			await flush_skip_before_battle()
		else:
			end_skip()
		_clear_lingering_fx()
		ui_cutscene_reset_camera()
	return {
		"ok": true, "event_id": eid, "message": "", "lines": lines.size(), "result": res,
		"jump": res.get("jump", {}),
	}

## 状态面板「使用」入口：直接调已移植的 UseThing(id)（src: dream_v2_zh.lua:26752 → UseThing_Type0..4）。
## 已移植分支按原版改状态；未移植分支不改任何状态，原因写在 note 里如实返回。
## 返回 {ok, thing_id, message, note, detail, value}。
func run_use_thing(thing_id: int) -> Dictionary:
	if thing_id < 0:
		return {"ok": false, "thing_id": thing_id, "message": "没有选中物品", "note": "", "detail": ""}
	if is_busy():
		return {"ok": false, "thing_id": thing_id, "message": "对白进行中", "note": "", "detail": ""}
	if not ctx.has_item(thing_id):
		return {"ok": false, "thing_id": thing_id, "message": "背包里没有这件物品", "note": "", "detail": ""}
	# call_fn 不走 run()，runner 的累积数组不会自动清空；只取本次新增的对白行。
	# 防御：runner 可能在别处被换过 / 重置过，call_fn 不设 _ctx，这里显式绑定当前上下文。
	runner._ctx = ctx
	if dialogue != null and is_instance_valid(dialogue):
		dialogue.reset_stage()
	var before: int = runner.talk_lines.size()
	_running = true
	ui_cutscene_begin()
	_talked_interactively = false
	_skip_talks = false
	_skip_forced_fx = false
	_skipped_gains.clear()
	_active_runner = runner
	var res_v: Variant = await runner.call_fn("UseThing", [thing_id])
	_active_runner = null
	_running = false
	if not String(runner.terminal).is_empty():
		end_skip(true)
		return {"ok": true, "thing_id": thing_id, "terminal": runner.terminal, "message": ""}
	# 内部脚本错误会让 call_fn 交回 null；这里兜成如实失败，绝不让调用方拿到 null。
	var res: Dictionary = res_v if res_v is Dictionary else {
		"ok": false, "value": null, "detail": "",
		"note": "UseThing(%d) 没有返回结果（内部脚本错误），未执行" % thing_id}
	var lines := _collect_lines(runner.talk_lines.slice(before))
	if not _skip_talks and not lines.is_empty() and not _talked_interactively and dialogue != null and is_instance_valid(dialogue):
		_dialogue_open = true
		dialogue.open_lines(lines)
	if not _dialogue_open and (dialogue == null or not is_instance_valid(dialogue) or not dialogue.is_open()):
		var has_jump: bool = res.get("jump", {}) is Dictionary and not (res.get("jump", {}) as Dictionary).is_empty()
		if has_jump and not _skipped_gains.is_empty():
			# 即将切图销毁本场景的 GainToast，先阻塞展示跳过期间变动摘要，避免一帧闪没
			await flush_skip_before_battle()
		else:
			end_skip()
		_clear_lingering_fx()
		ui_cutscene_reset_camera()
	var ok := bool(res.get("ok", false))
	var note := String(res.get("note", ""))
	return {
		"ok": ok,
		"thing_id": thing_id,
		"message": "" if ok else note,
		"note": note,
		"detail": String(res.get("detail", "")),
		"value": res.get("value", null),
	}

## 大地图「离队」菜单入口（原版 Menu_PersonExit → LeaveTeam(r, 2)）：
## 选中 1 基队伍槽号后调用 LeaveTeam；离队归位事件由 runner 嵌套执行（CC.PersonExit）。
## 返回 {ok, slot, message, note, detail, value, lines}。
func run_leave_team(slot: int) -> Dictionary:
	if slot <= 0:
		return {"ok": false, "slot": slot, "message": "没有选中队员", "note": "", "detail": "", "value": null, "lines": 0}
	if is_busy():
		return {"ok": false, "slot": slot, "message": "对白进行中", "note": "", "detail": "", "value": null, "lines": 0}
	runner._ctx = ctx
	if dialogue != null and is_instance_valid(dialogue):
		dialogue.reset_stage()
	var before: int = runner.talk_lines.size()
	_running = true
	ui_cutscene_begin()
	_talked_interactively = false
	_skip_talks = false
	_skip_forced_fx = false
	_skipped_gains.clear()
	_active_runner = runner
	var res_v: Variant = await runner.call_fn("LeaveTeam", [slot, 2])
	_active_runner = null
	_running = false
	if not String(runner.terminal).is_empty():
		end_skip(true)
		return {"ok": true, "slot": slot, "terminal": runner.terminal, "message": ""}
	var res: Dictionary = res_v if res_v is Dictionary else {
		"ok": false, "value": null, "detail": "",
		"note": "LeaveTeam(%d, 2) 没有返回结果（内部脚本错误），未执行" % slot}
	var lines := _collect_lines(runner.talk_lines.slice(before))
	if not _skip_talks and not lines.is_empty() and not _talked_interactively and dialogue != null and is_instance_valid(dialogue):
		_dialogue_open = true
		dialogue.open_lines(lines)
	if not _dialogue_open and (dialogue == null or not is_instance_valid(dialogue) or not dialogue.is_open()):
		var has_jump: bool = res.get("jump", {}) is Dictionary and not (res.get("jump", {}) as Dictionary).is_empty()
		if has_jump and not _skipped_gains.is_empty():
			# 即将切图销毁本场景的 GainToast，先阻塞展示跳过期间变动摘要，避免一帧闪没
			await flush_skip_before_battle()
		else:
			end_skip()
		_clear_lingering_fx()
		ui_cutscene_reset_camera()
	var ok := bool(res.get("ok", false))
	var note := String(res.get("note", ""))
	return {
		"ok": ok, "slot": slot, "message": "" if ok else note, "note": note,
		"detail": String(res.get("detail", "")), "value": res.get("value", null), "lines": lines.size(),
	}

## 通关结局画面（instruct_62）：无头测试直接返回 title 不阻塞；GUI 下挂 EndingPanel，
## 等待玩家选择「返回标题」或「结束游戏」，随后切回主菜单 / 退出。
func ui_ending(data: Dictionary) -> String:
	if DisplayServer.get_name() == "headless":
		return "title"
	end_skip()
	if _menu_host == null or not is_instance_valid(_menu_host):
		return "title"
	var panel: Variant = ENDING_SCRIPT.new()
	panel.name = "EndingPanel"
	panel.set("_data", data.duplicate(true))
	panel.connect("finished", _on_ending_finished)
	_menu_host.add_child(panel)
	ending_panel = panel
	_ending_result = "title"
	await ending_closed
	var action := _ending_result
	if ending_panel != null and is_instance_valid(ending_panel):
		ending_panel.queue_free()
	ending_panel = null
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var game := tree.root.get_node_or_null("Game")
		if game != null:
			if action == "title" and game.has_method("change_scene"):
				game.call_deferred("change_scene", "res://scenes/main_menu.tscn")
			elif action == "quit" and game.has_method("request_quit"):
				game.call_deferred("request_quit")
	return action

func _on_ending_finished(action: String) -> void:
	_ending_result = action
	ending_closed.emit()

## 事件体 / 物品效果产出的对白行转成 DialogueBox 结构。
func _collect_lines(raw: Variant) -> Array:
	var lines: Array = []
	if not (raw is Array):
		return lines
	for t in raw:
		if t is Dictionary:
			lines.append(_line_for(t))
	return lines

func is_skipping() -> bool:
	return _skip_talks

func end_skip(defer_summary_display: bool = false) -> void:
	var was_forced: bool = _skip_forced_fx
	var was_skipping: bool = _skip_talks
	_skip_talks = false
	_skip_forced_fx = false
	if was_forced:
		if _active_runner != null:
			_active_runner.fx_speed = _prev_fx_speed
		elif runner != null:
			runner.fx_speed = _prev_fx_speed
	if was_skipping or was_forced:
		var target_runner: Variant = _active_runner if _active_runner != null else runner
		if target_runner != null and target_runner.has_method("restore_fx_after_skip"):
			target_runner.call("restore_fx_after_skip")
	var summary: Array[Dictionary] = []
	summary.assign(_skipped_gains)
	_skipped_gains.clear()
	if not summary.is_empty():
		last_skip_summary = summary
	if not summary.is_empty() and not defer_summary_display and DisplayServer.get_name() != "headless" and gain_toast != null and is_instance_valid(gain_toast):
		gain_toast.show_summary(summary)

func flush_skip_before_battle() -> void:
	var pending: Array[Dictionary] = []
	pending.assign(_skipped_gains)
	end_skip(true)
	if not pending.is_empty() and DisplayServer.get_name() != "headless" and gain_toast != null and is_instance_valid(gain_toast):
		await gain_toast.show_summary_and_wait(pending, 2.2)

func record_skip_gain(text: String, icon_rel: String = "", seal: String = "物") -> void:
	if text.is_empty():
		return
	_skipped_gains.append({"text": text, "icon_rel": icon_rel, "seal": seal})

## EventRunner 经 ui 回调：展示一句对白并等待玩家推进（左键 / Enter）。
func ui_talk(line: Dictionary) -> void:
	if dialogue == null or not is_instance_valid(dialogue):
		return
	_talked_interactively = true
	if _skip_talks:
		return
	dialogue.open_lines([_line_for(line)])
	await dialogue.finished

## EventRunner 经 ui 回调：打开选择 / 消息 / 等待面板，返回选中项 0 基下标（取消 -1）。
func ui_choice(spec: Dictionary) -> int:
	if not _skipped_gains.is_empty():
		await flush_skip_before_battle()
	else:
		end_skip()
	if choice == null or not is_instance_valid(choice):
		return -1
	var r: int = await choice.choose(spec)
	return r

## EventRunner 经 ui 回调：等待玩家按键 / 点击，可带显示文本。
func ui_wait(text: String) -> void:
	if not _skipped_gains.is_empty():
		await flush_skip_before_battle()
	else:
		end_skip()
	if choice == null or not is_instance_valid(choice):
		return
	await choice.choose({"mode": "wait", "body": text})

## 大地图菜单的 DrawStrBoxWaitKey 等价呈现：GUI 下弹出等待面板，无头下不阻塞。
func show_map_wait(text: String) -> void:
	if text.is_empty():
		return
	if DisplayServer.get_name() == "headless":
		return
	if choice == null or not is_instance_valid(choice):
		return
	end_skip()
	await choice.choose({"mode": "wait", "body": text})

## 大地图菜单的 TalkEx 等价呈现（如队伍排序后的换位提示）：GUI 下由对白框显示，
## 无头下不阻塞；pid 按原版口径传入（ishead=1 时直接作头像代号）。
func show_map_talk(text: String, pid: int = 0, flag: int = 0, name: String = "", ishead: int = 1) -> void:
	if text.is_empty():
		return
	if DisplayServer.get_name() == "headless":
		return
	if dialogue == null or not is_instance_valid(dialogue):
		return
	var line: Dictionary = {
		"text": text, "pid": pid, "flag": flag, "name": name,
		"name_explicit": not name.is_empty(), "fn": "TalkEx", "ishead": ishead, "notes": [],
	}
	_dialogue_open = true
	dialogue.open_lines([_line_for(line)])
	await dialogue.finished

## EventRunner 经 ui 回调：居中顶部获得/失去物品、武功、属性提示条。
func ui_gain_toast(text: String, icon_rel: String = "", seal: String = "物") -> void:
	if _skip_talks:
		record_skip_gain(text, icon_rel, seal)
		return
	if DisplayServer.get_name() == "headless":
		return
	if gain_toast == null or not is_instance_valid(gain_toast):
		return
	await gain_toast.show_toast(text, icon_rel, seal)

## QZXS 居中提示框：跳过态下只记录跳过摘要；无头测试不阻塞；正常游玩下以等待面板展示。
func ui_qzxs(text: String, _color: Color = Color(0.925, 0.784, 0.157), _size: int = 39) -> void:
	if text.is_empty():
		return
	if _skip_talks:
		record_skip_gain(text, "", "示")
		return
	if DisplayServer.get_name() == "headless":
		return
	await ui_wait(text)

## 过场钩子：主角原地出招动作演出（fightaction）。
func ui_fightaction() -> void:
	if _skip_talks or DisplayServer.get_name() == "headless":
		return
	if map_director != null and is_instance_valid(map_director) and map_director.has_method("cutscene_fightaction"):
		await map_director.cutscene_fightaction()
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		await tree.create_timer(0.45, true).timeout

## 结局 / 强制退出：单机版返回主菜单（原版 Game_Over 为 error("QUIT")）。
func ui_game_over() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var game := tree.root.get_node_or_null("Game")
	if game != null and game.has_method("change_scene"):
		game.call_deferred("change_scene", "res://scenes/main_menu.tscn")

## instruct_15 / Dead：死亡画面及读档选项（原版 Cls 以第4张 CG 绘制）。
func ui_player_dead() -> void:
	end_skip(true)
	if gain_toast != null and is_instance_valid(gain_toast):
		gain_toast.dismiss_summary()
	if DisplayServer.get_name() == "headless" or _menu_host == null or not is_instance_valid(_menu_host):
		return
	if is_instance_valid(death_panel):
		return
	death_panel = Control.new()
	death_panel.name = "DeathPanel"
	death_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	death_panel.theme = UITheme.make_sw_theme()
	_menu_host.add_child(death_panel)
	death_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var cg := TextureRect.new()
	cg.name = "DeathCG"
	cg.texture = DEAD_CG
	cg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	cg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_panel.add_child(cg)
	cg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	death_panel.add_child(actions)
	actions.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	actions.offset_left = -248.0
	actions.offset_right = -28.0
	actions.offset_top = -144.0
	actions.offset_bottom = -28.0
	var read := Button.new()
	var is_fy_dead: bool = FangyuanSystemScript.is_fangyuan(ctx.base)
	var dream_mode: bool = int(ctx.base.get("一梦", 0)) == 1
	if is_fy_dead:
		var has_anc_d: bool = FangyuanSystemScript.has_active_anchor(ctx.base)
		var rem_d: int = FangyuanSystemScript.remaining_cicada_inscriptions(ctx.base)
		read.text = "催动春秋蝉 · 光阴逆转" if has_anc_d else "春秋蝉无锚 · 身死道消"
		read.disabled = not has_anc_d
		SaveSystem.delete_slot(FangyuanSystemScript.IRONMAN_EXIT_SLOT)
		read.custom_minimum_size.y = float(MobileUI.size_for(64, 54)) if MobileUI.active else 50.0
		UITheme.style_sw_button(read, "cinnabar" if has_anc_d else "normal", 20, 8)
		read.add_theme_font_size_override("font_size", MobileUI.size_for(25, 21) if MobileUI.active else 19)
		actions.add_child(read)
		if has_anc_d:
			read.pressed.connect(func() -> void:
				var rev: Dictionary = FangyuanSystemScript.trigger_time_reversal(ctx.base)
				if bool(rev.get("ok", false)):
					var pl: Dictionary = rev.get("payload", {})
					if not pl.is_empty():
						Game.apply_save_payload(pl, true))
		var tip := Label.new()
		tip.text = "剩余刻录 %d/3 · 逆转将叠加黑棺厄运与3战天意狙击" % rem_d if has_anc_d else "未刻录光阴锚点，天外之魔陨落于此界。"
		tip.add_theme_font_size_override("font_size", MobileUI.size_for(21, 18) if MobileUI.active else 13)
		tip.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		actions.add_child(tip)
	else:
		read.text = "继续梦境" if dream_mode else "选择读档"
		read.custom_minimum_size.y = float(MobileUI.size_for(64, 54)) if MobileUI.active else 50.0
		UITheme.style_sw_button(read, "ink", 20, 8)
		read.add_theme_font_size_override("font_size", MobileUI.size_for(25, 21) if MobileUI.active else 20)
		read.add_theme_color_override("font_focus_color", UITheme.SW_IVORY_PURE)
		actions.add_child(read)
		if dream_mode:
			read.disabled = SaveSystem.load_slot(11).is_empty()
			read.pressed.connect(func() -> void:
				var payload: Dictionary = SaveSystem.load_slot(11)
				if not payload.is_empty():
					Game.apply_save_payload(payload, true))
		else:
			read.pressed.connect(_open_death_load)
	var home := Button.new()
	home.text = "回家睡觉去"
	home.custom_minimum_size.y = float(MobileUI.size_for(64, 54)) if MobileUI.active else 50.0
	UITheme.style_sw_button(home, "normal", 20, 8)
	home.add_theme_font_size_override("font_size", MobileUI.size_for(25, 21) if MobileUI.active else 20)
	actions.add_child(home)
	home.pressed.connect(func() -> void:
		Game.call_deferred("change_scene", "res://scenes/main_menu.tscn"))
	read.grab_focus()

func _open_death_load() -> void:
	if death_panel == null or death_panel.get_node_or_null("DeathLoadPanel") != null:
		return
	var panel: Variant = SAVE_LOAD_SCRIPT.new()
	panel.name = "DeathLoadPanel"
	panel.set("load_only", true)
	death_panel.add_child(panel)
	panel.closed.connect(func() -> void: panel.queue_free())
	panel.open("load")

func ui_cutscene_begin() -> void:
	if map_director != null and is_instance_valid(map_director) and map_director.has_method("cutscene_begin"):
		map_director.cutscene_begin()

func ui_cutscene_player_visible(show_player: bool) -> void:
	if _director_has_current_scene() and map_director.has_method("cutscene_player_visible"):
		map_director.cutscene_player_visible(show_player)

## 跳图在事件体末尾兑现，目标场景的动作必须更新目标坐标，不能在旧地图演出或反写旧场景。
func _director_has_current_scene() -> bool:
	if map_director == null or not is_instance_valid(map_director):
		return false
	return not map_director.has_method("cutscene_matches_scene") or map_director.cutscene_matches_scene(ctx.cur_scene)

## Init_SMap 的即时演出使用同一个探索宿主，保留当前执行器和所有挂起对白。
func ui_cutscene_init_scene(sid: int, x: int, y: int, dir: int, show_name: int) -> bool:
	if map_director == null or not is_instance_valid(map_director) or not map_director.has_method("cutscene_init_scene"):
		return false
	return await map_director.cutscene_init_scene(sid, x, y, dir, show_name, _skip_talks)

func ui_cutscene_set_grid(scene_id: int, x: int, y: int, level: int, raw_pic: int) -> void:
	var sid: int = ctx.cur_scene if scene_id == -2 else scene_id
	if map_director != null and is_instance_valid(map_director) and map_director.has_method("cutscene_set_grid"):
		map_director.cutscene_set_grid(sid, x, y, level, raw_pic)

## 过场钩子：刷新地图事件槽渲染（op 3 / TurnLight 调用）。
func ui_cutscene_refresh_slots() -> void:
	if not _director_has_current_scene():
		return
	if map_director.has_method("cutscene_refresh_slots"):
		map_director.call("cutscene_refresh_slots")
	elif map_director.has_method("_refresh_event_slots"):
		map_director.call("_refresh_event_slots")

## 过场钩子：主角瞬移到 (x, y)（op 19）。
func ui_cutscene_teleport(x: int, y: int) -> void:
	if not _director_has_current_scene():
		return
	if map_director.has_method("cutscene_teleport"):
		map_director.call("cutscene_teleport", x, y)

## 过场钩子：主角转向（op 40）。
func ui_cutscene_face(dir: int) -> void:
	if not _director_has_current_scene():
		return
	if map_director.has_method("cutscene_face"):
		map_director.call("cutscene_face", dir)

## 过场钩子：仅平滑平移镜头 (x1, y1) -> (x2, y2)（op 25，不移动主角棋盘坐标）。
func ui_cutscene_pan(x1: int, y1: int, x2: int, y2: int, duration: float = 0.55) -> void:
	if not _director_has_current_scene():
		return
	if map_director.has_method("cutscene_pan"):
		var dur: float = 0.0 if _skip_talks else duration
		await map_director.cutscene_pan(x1, y1, x2, y2, dur)

## 过场钩子：恢复镜头跟随主角并恢复主角精灵显隐，同时将视口偏移清零。
func ui_cutscene_reset_camera() -> void:
	if ctx != null:
		ctx.scene_x = 0
		ctx.scene_y = 0
		ctx.my_pic = float(int(ctx.base.get("人方向", 0)) * 7)
	if map_director == null or not is_instance_valid(map_director):
		return
	if map_director.has_method("cutscene_reset_camera"):
		map_director.call("cutscene_reset_camera")

## 过场钩子：主角逐格行走 (x1, y1) -> (x2, y2)（op 30）。
func ui_cutscene_walk(x1: int, y1: int, x2: int, y2: int) -> void:
	if _director_has_current_scene() and map_director.has_method("cutscene_walk"):
		await map_director.cutscene_walk(x1, y1, x2, y2)
	else:
		# 原版 SceneCanPass：目标子图的建筑、水域及 D 槽阻挡；步后坐标限制为 [1,62]。
		var data := MapData.new()
		var has_map: bool = ctx.cur_scene >= 0 and data.load("maps/sub/%d/map.json" % ctx.cur_scene)
		var cell := Vector2i(int(ctx.base.get("人X1", 0)), int(ctx.base.get("人Y1", 0)))
		var dx: int = x2 - x1
		var dy: int = y2 - y1
		var steps: Array[Vector2i] = []
		for _i in range(absi(dx)):
			steps.append(Vector2i(signi(dx), 0))
		for _i in range(absi(dy)):
			steps.append(Vector2i(0, signi(dy)))
		var dir: int = int(ctx.base.get("人方向", 0))
		for delta in steps:
			dir = 1 if delta.x > 0 else (2 if delta.x < 0 else (3 if delta.y > 0 else 0))
			var target: Vector2i = cell + delta
			var slot: int = ctx.slot_at(ctx.cur_scene, target.x, target.y)
			if (not has_map or not data.is_blocked(target.x, target.y)) and (slot < 0 or ctx.get_d(ctx.cur_scene, slot, 0) == 0):
				cell = target
			cell.x = clampi(cell.x, 1, 62)
			cell.y = clampi(cell.y, 1, 62)
		ctx.base["人X1"] = cell.x
		ctx.base["人Y1"] = cell.y
		ctx.base["人方向"] = dir
		ctx.my_pic = float(dir * 7)

## 过场钩子：事件槽/主角过场动画（op 27 / op 44）。
func ui_cutscene_animate(s1: int, p1s: int, p1e: int, s2: int = -1, p2s: int = 0, p2e: int = 0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not _director_has_current_scene():
		return
	if _skip_talks:
		if map_director.has_method("_refresh_event_slots"):
			map_director.call("_refresh_event_slots")
		return
	if map_director.has_method("cutscene_animate"):
		await map_director.cutscene_animate(s1, p1s, p1e, s2, p2s, p2e)

## 过场钩子：清除跟随队列（op 40 / ClearFollow）。
func ui_clear_follow() -> void:
	if not _director_has_current_scene():
		return
	if map_director.has_method("clear_follow"):
		map_director.call("clear_follow")

# ---------------------------------------------------------------- 菜单面板宿主桥接

func _mount_menu_panel(script: Script) -> Variant:
	if _menu_host == null or not is_instance_valid(_menu_host):
		return null
	var panel: Variant = script.new()
	panel.name = script.resource_path.get_file().get_basename()
	_menu_host.add_child(panel)
	_menu_panel = panel
	return panel

func _unmount_menu_panel(panel: Variant) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	if _menu_panel == panel:
		_menu_panel = null
	panel.queue_free()

## SelectThing / MenuDSJ / UseThingMenu：物品网格。返回
## {cancelled, index, thing_id, count}（取消时 cancelled=true, thing_id=-1）。
func ui_item_grid(ids: Array, counts: Array, title: String = "选择物品", allow_cancel: bool = true,
		names: Dictionary = {}, infos: Dictionary = {}, icons: Dictionary = {}) -> Dictionary:
	if not _skipped_gains.is_empty():
		await flush_skip_before_battle()
	else:
		end_skip()
	var panel: Variant = _mount_menu_panel(ITEM_GRID_SCRIPT)
	if panel == null:
		return {"cancelled": true, "index": -1, "thing_id": -1, "count": 0}
	var res: Dictionary = await panel.choose_from_items(ids, counts, title, allow_cancel, names, infos, icons)
	_unmount_menu_panel(panel)
	return res

## SelectTeamMenu：返回 1 基队伍槽号；取消 0。
func ui_team(entries: Array, title: String = "选择队员", allow_cancel: bool = true) -> int:
	if not _skipped_gains.is_empty():
		await flush_skip_before_battle()
	else:
		end_skip()
	var panel: Variant = _mount_menu_panel(TEAM_SCRIPT)
	if panel == null:
		return 0
	var r: int = await panel.choose_team(entries, title, allow_cancel)
	_unmount_menu_panel(panel)
	return r

## InputNum：返回 int；取消返回 null。
func ui_input_num(title: String, min_num: int, max_num: int, allow_cancel: bool = true,
		default_value: int = -1) -> Variant:
	if not _skipped_gains.is_empty():
		await flush_skip_before_battle()
	else:
		end_skip()
	var panel: Variant = _mount_menu_panel(INPUT_NUM_SCRIPT)
	if panel == null:
		return null
	var v: Variant = await panel.choose_input(title, min_num, max_num, allow_cancel, default_value)
	_unmount_menu_panel(panel)
	return v

## ChallengeMenu：返回选中格 value；取消 -1。
func ui_challenge(menu: Variant, headers: Array = []) -> int:
	if not _skipped_gains.is_empty():
		await flush_skip_before_battle()
	else:
		end_skip()
	var panel: Variant = _mount_menu_panel(CHALLENGE_SCRIPT)
	if panel == null:
		return -1
	var arr: Array = menu if menu is Array else []
	var r: int = await panel.choose_challenge(arr, headers)
	_unmount_menu_panel(panel)
	return r

## 通用交易/制作面板。payload 字段：title, items, currency, headers（见 MenuPanelActions）。
## on_confirm(cost, items) 每次确认回调；面板保持打开直到离开/取消。
func ui_trade(payload: Dictionary, on_confirm: Callable) -> Dictionary:
	if not _skipped_gains.is_empty():
		await flush_skip_before_battle()
	else:
		end_skip()
	var panel: Variant = _mount_menu_panel(TRADE_SCRIPT)
	if panel == null:
		return {"transactions": [], "remaining": int((payload.get("currency", {}) as Dictionary).get("val", 0))}
	panel.confirmed.connect(on_confirm)
	var currency: Dictionary = payload.get("currency", {"val": 0})
	var res: Dictionary = await panel.choose_trade(str(payload.get("title", "交易")),
		payload.get("items", []), currency, payload.get("headers", []))
	_unmount_menu_panel(panel)
	return res

func advance_dialogue() -> void:
	if dialogue != null and is_instance_valid(dialogue):
		dialogue.advance()

func _clear_lingering_fx() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var fx: Node = tree.root.get_node_or_null("EventFxLayer")
		if fx != null and fx.has_method("reset_veil"):
			var has_items: bool = fx.has_method("item_count") and int(fx.call("item_count")) > 0
			var has_veil: bool = fx.has_method("veil_alpha") and float(fx.call("veil_alpha")) > 0.001
			if has_items or has_veil:
				fx.call("reset_veil")
	if ctx != null and ctx.darkness != 0:
		ctx.darkness = 0

func _on_dialogue_finished() -> void:
	_dialogue_open = false
	if not _running:
		end_skip()
		_clear_lingering_fx()
		if dialogue != null and is_instance_valid(dialogue):
			dialogue.reset_stage()
		ui_cutscene_reset_camera()
	dialogue_closed.emit()

func _on_dialogue_skip_requested() -> void:
	_skip_talks = true
	if not _skip_forced_fx:
		var target_runner: Variant = _active_runner if _active_runner != null else runner
		_prev_fx_speed = float(target_runner.get("fx_speed")) if target_runner != null else 1.0
		_skip_forced_fx = true
	if _active_runner != null:
		_active_runner.fx_speed = 0.0
	if runner != null:
		runner.fx_speed = 0.0

## 事件体执行后的补接线：runner 把 BaiShi 归为未接线（event_runner.gd 的未接线名单），
## 原版 BaiShi()（src: dream_v2.lua:5054-5080）只在 5 个拜师事件末尾调用，语义已确认：
## 重置全部场景「进入条件」。这里在事件执行完后真正执行，并把对应 effect/trace 改为已执行。
func _apply_post_effects(res: Dictionary) -> void:
	var effs: Variant = res.get("effects", [])
	if not (effs is Array):
		return
	var changed := false
	for e in effs:
		if not (e is Dictionary):
			continue
		var ef: Dictionary = e
		if String(ef.get("kind", "")) != "callfn" or bool(ef.get("ok", false)):
			continue
		if not String(ef.get("detail", "")).begins_with("BaiShi"):
			continue
		ctx.apply_bai_shi()
		ef["ok"] = true
		ef["plane"] = "logic"
		ef["todo"] = ""
		ef["todo_user"] = ""
		changed = true
	if not changed:
		return
	var ok_n := 0
	for e in effs:
		if e is Dictionary and bool((e as Dictionary).get("ok", false)):
			ok_n += 1
	res["effects_ok"] = ok_n
	res["effects_todo"] = effs.size() - ok_n
	var tr: Variant = res.get("trace", [])
	if tr is Array:
		for t in tr:
			if t is Dictionary and String((t as Dictionary).get("kind", "")) == "callfn" \
					and String((t as Dictionary).get("label", "")) == "BaiShi" \
					and not bool((t as Dictionary).get("ok", true)):
				(t as Dictionary)["ok"] = true
				(t as Dictionary)["detail"] = String((t as Dictionary).get("detail", "")) + "（事件层后处理已执行：重置全部场景进入条件）"

## 原版 say() 的取说话人 / 名牌 / 立绘规则（src: dream_v2_zh.lua:34698-34832）：
##   · pid 缺省 = 0（主角）；flag 缺省 = pid==0 ? 1 : 0；ishead 缺省由调用函数决定
##     （TalkEx 补 1，Talk / say 补 0 —— 转写器已按调用函数写进 talk 节点的 ishead / fn 字段）。
##   · flag == 2 是旁白式排版：不画名牌、不画立绘。
##   · 名牌缺省（name 未传）：pid 255/256/261 → 南贤/北丑/双儿；
##     ishead == 1 且 189 < pid < 496 → 空字符串；其余取 JY.Person[pid].姓名。
##   · 立绘代号：ishead == 1 → pid 本身（对任意 pid 成立，不限于 189..496）；
##     否则取 JY.Person[pid].头像代号。
##   · pid == 0（主角）另有一组覆盖：标准 > 0 → 性别 1 用 500+标准、否则 280+标准；
##     特殊 == 1 → 性别 0 用 290、否则 368；都不满足取 JY.Person[0].头像代号。
##   · CC.NetZJID 分支未接线（本工程未导出该表），命中时按基础规则取值。
func _line_for(t: Dictionary) -> Dictionary:
	var flag: int = int(t.get("flag", 0))
	var pid: int = int(t.get("pid", 0))
	var ishead: int = int(t.get("ishead", 0))
	var hero_head: String = _hero_head_id()
	var hero_name: String = ctx.person_name(0) if ctx != null else ""
	# pid 透传给 DialogueBox：0 = 主角本人（右侧立绘），其余为对话对象（左侧立绘）。
	if flag == 2:
		return {
			"text": str(t.get("text", "")),
			"speaker": "",
			"head": "",
			"hero_head": hero_head,
			"hero_name": hero_name,
			"flag": flag,
			"pid": pid,
		}
	return {
		"text": str(t.get("text", "")),
		"speaker": _speaker_name(t, pid, ishead),
		"head": _head_id_for(pid, ishead),
		"hero_head": hero_head,
		"hero_name": hero_name,
		"flag": flag,
		"pid": pid,
	}

func _speaker_name(t: Dictionary, pid: int, ishead: int) -> String:
	# runner 用 name_explicit 区分「事件显式给了名字」与「按 pid 回填的人物表名」；
	# 原版只有 name 为 nil 时才走缺省名牌规则，显式传空串则保持空串。
	if bool(t.get("name_explicit", false)):
		return str(t.get("name", ""))
	if pid == 255:
		return "南贤"
	if pid == 256:
		return "北丑"
	if pid == 261:
		return "双儿"
	if ishead == 1 and pid > 189 and pid < 496:
		return ""
	return ctx.person_name(pid)

static func _normalize_head_id(raw: Variant) -> String:
	if raw == null or raw is bool:
		return ""
	if raw is int:
		var iv: int = int(raw)
		return str(iv) if iv >= 0 else ""
	if raw is float:
		var fv: float = float(raw)
		if is_nan(fv) or is_inf(fv):
			return ""
		var iv: int = int(round(fv))
		return str(iv) if iv >= 0 else ""
	var hs: String = str(raw).strip_edges()
	if hs.is_empty():
		return ""
	if hs.is_valid_int():
		var iv: int = int(hs)
		return str(iv) if iv >= 0 else ""
	if hs.is_valid_float():
		var iv: int = int(round(hs.to_float()))
		return str(iv) if iv >= 0 else ""
	return ""

static func _portrait_exists(head_id: String) -> bool:
	if head_id.is_empty():
		return false
	for rel in ["portraits/head/%s.png" % head_id, "portraits/body/%s.png" % head_id]:
		var resolved: String = AssetLoader.resolve(rel)
		if ResourceLoader.exists(resolved):
			return true
	return false

func _head_id_for(pid: int, ishead: int) -> String:
	if pid == 0:
		return _hero_head_id()
	if ishead == 1:
		var pid_str: String = str(pid)
		if _portrait_exists(pid_str):
			return pid_str
	var rec: Dictionary = ctx.person(pid)
	return _normalize_head_id(rec.get("头像代号", null))

## 主角立绘代号（src: dream_v2_zh.lua:34817-34825）
func _hero_head_id() -> String:
	var rec0: Dictionary = ctx.person(0)
	var sex0 := int(rec0.get("性别", 0))
	var bz := int(ctx.base.get("标准", 0))
	if bz > 0:
		return str(500 + bz if sex0 == 1 else 280 + bz)
	if int(ctx.base.get("特殊", 0)) == 1:
		return "290" if sex0 == 0 else "368"
	return _normalize_head_id(rec0.get("头像代号", null))
