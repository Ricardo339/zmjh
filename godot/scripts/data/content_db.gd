## 内容层数据库（autoload 名 ContentDB）
## 读取 res://assets/content/*.json 内容表：items.json（物品）、skills.json（武功）、roles.json（人物）。
## 文件缺失 / 解析失败时回退到内置占位数据，不报错；字段值为 TODO_USER（或以 TODO 开头）的条目在 UI 显示"待补充"。
## 字段 schema 以 docs/内容层说明.md 为准；该文件出现后按其字段名对齐。
extends Node

const BattleRules := preload("res://scripts/battle/battle_rules.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const CONTENT_DIR := "res://assets/content/"
const TODO_USER := "TODO_USER"

var _items: Array = []
var _skills: Array = []
var _roles: Array = []
var _maps: Array = []
var _scripts: Array = []
var _triggers: Array = []
var _script_entries: Array = []
var _stories: Array = []
var _scenes: Array = []
## 场景按 `block`（allsin 图层块序号 = 子地图目录名，0 基）索引；`id` 为原版游戏场景编号（BGM 用）。
var _scenes_by_block: Dictionary = {}
var _events_by_block: Dictionary = {}
var _battlefields: Array = []
var _beats: Array = []
var _replay: Dictionary = {}
var _config_items: Dictionary = {}
var _effect_frames: Dictionary = {}
var _save_state: Dictionary = {}
## 事件槽精灵表（event_sprites.json，schema event_sprites@1）：current_pic -> 图集帧
var _event_sprites: Dictionary = {}
## 武功招式与最低经验表（skill_moves.json）
var _skill_moves_by_id: Dictionary = {}
## 天赋 / 外号 / 称号 / 绝学描述表（talents.json）
var _talents: Dictionary = {}
## Round 8 原版配置表：造型 Shape[id][flag]（shapes.json）
var _shapes: Dictionary = {}
## 离队归位事件 CC.PersonExit（person_exit.json）：person_id -> event_id
var _person_exit_by_pid: Dictionary = {}
var _person_exit_entries: Array = []
## 成就元数据 Achievements.Config（achievements.json）
var _achievements_meta: Dictionary = {}
var _achievement_order: Array = []

func _ready() -> void:
	load_all()

## （重）加载全部内容表；JSON 缺失或非法时静默回退内置占位
func load_all() -> void:
	_items = _sanitize(_load_table("items.json", "items", _fallback_items()))
	_skills = _sanitize(_load_table("skills.json", "skills", _fallback_skills()))
	_roles = _sanitize(_load_table("roles.json", "roles", _fallback_roles()))
	_maps = _sanitize(_load_table("maps_meta.json", "maps", []))
	_scripts = _sanitize(_load_table("scripts_index.json", "scripts", []))
	_triggers = _load_string_list("scripts_index.json", "triggers")
	# 完整脚本和剧情片段只供资料页浏览。安卓开局先加载玩法实际使用的索引与事件。
	_script_entries = [] if OS.has_feature("android") else _load_script_dir()
	_stories = _sanitize(_load_table("story_text.json", "entries", []))
	_scenes = _sanitize(_load_table("scenes.json", "scenes", []))
	# 场景目录 / 事件槽均按 `block` 显式对齐：scenes.json 的 `block` 即 maps/sub/<block>/ 目录；
	# `id` 是原版游戏场景编号（BGM：bgm/GAME<id>.ogg），不能当目录名。
	for s in _scenes:
		_scenes_by_block[str(s.get("block", ""))] = s
	var ev_list := _load_table("events_real.json", "scenes", [])
	for e in ev_list:
		_events_by_block[str(e.get("id", ""))] = e.get("events", [])
	_battlefields = _load_table("battlefields.json", "fields", [])
	_beats = [] if OS.has_feature("android") else _load_table("story_beats.json", "beats", [])
	_replay = _load_object("replay_sample.json")
	_save_state = _load_object("save_state.json")
	# 原版 Dream.ini 展开值（sections[0].items: {key,value,comment}）与特效帧数表
	var sections: Array = _load_object("config_ini.json").get("sections", [])
	for sec in sections:
		for it in sec.get("items", []):
			_config_items[str(it.get("key", ""))] = it.get("value", "")
	_effect_frames = _load_object("config_ini.json").get("effect_frames", {})
	_event_sprites = _load_object("event_sprites.json")
	var sm_obj: Dictionary = _load_object("skill_moves.json")
	var sm_map: Variant = sm_obj.get("moves_by_id", {})
	_skill_moves_by_id = sm_map if sm_map is Dictionary else {}
	_talents = _load_object("talents.json")
	# Round 8：造型 / 离队归位 / 成就元数据（缺表时为空，调用方显式回退）
	var shapes_raw: Variant = _load_object("shapes.json").get("shapes", {})
	_shapes = shapes_raw if shapes_raw is Dictionary else {}
	var exit_obj: Dictionary = _load_object("person_exit.json")
	var exit_list: Variant = exit_obj.get("entries", [])
	_person_exit_entries = exit_list if exit_list is Array else []
	_person_exit_by_pid.clear()
	for e in _person_exit_entries:
		if e is Dictionary:
			var pid_v := int((e as Dictionary).get("person_id", -1))
			if pid_v >= 0:
				_person_exit_by_pid[pid_v] = int((e as Dictionary).get("event_id", -1))
	var ach_obj: Dictionary = _load_object("achievements.json")
	var ach_map: Variant = ach_obj.get("achievements", {})
	_achievements_meta = ach_map if ach_map is Dictionary else {}
	var ach_order: Variant = ach_obj.get("order", [])
	_achievement_order = ach_order if ach_order is Array else []

## 剔除名称为 TODO_USER 的空占位条目
static func _sanitize(arr: Array) -> Array:
	var out: Array = []
	for e in arr:
		if e is Dictionary and not is_todo(e.get("name", "")):
			out.append(e)
	return out

func get_items() -> Array:
	return _items

func get_skills() -> Array:
	return _skills

func get_roles() -> Array:
	return _roles

func get_maps() -> Array:
	return _maps

func get_scripts() -> Array:
	return _scripts

func get_triggers() -> Array:
	return _triggers

func get_map(id: String) -> Dictionary:
	for e in _maps:
		if String(e.get("id", "")) == id:
			return e
	return {}

func get_script_entry(id: String) -> Dictionary:
	for e in _scripts:
		if String(e.get("id", "")) == id:
			return e
	return {}

## 展开后的事件脚本条目（scripts/*.json，含 lines 指令序列）
func get_script_entries() -> Array:
	if OS.has_feature("android") and _script_entries.is_empty():
		_script_entries = _load_script_dir()
	return _script_entries

## 故事文本条目（story_text.json，含整段 text）
func get_stories() -> Array:
	return _stories

## 子地图场景清单（scenes.json.scenes）
func get_scenes() -> Array:
	return _scenes

## 按 `block`（子地图目录序号，0 基）取场景；未命中返回空字典。
func get_scene(block: String) -> Dictionary:
	return _scenes_by_block.get(str(block), {})

## ---------------- 事件槽精灵表（event_sprites.json） ----------------
## 原版事件槽 current_pic 经 `CurrentPic / 2` 映射到 smap 贴图组；本表以 current_pic 为 key 存帧。
## 缺表 / 未命中时返回空字典或空串，调用方据此回退，不伪造精灵。

## 整张事件精灵索引（含 image / size / frames / stats）；缺失返回 {}
func get_event_sprites() -> Dictionary:
	return _event_sprites

## 事件槽精灵图集本体相对路径（相对 res://assets/）；缺失返回 ""
func get_event_sprite_image() -> String:
	return str(_event_sprites.get("image", ""))

## 已导出的事件槽精灵数量（去重后的 current_pic 数）
func get_event_sprite_count() -> int:
	var frames = _event_sprites.get("frames", {})
	return frames.size() if frames is Dictionary else 0

## 取 current_pic 对应的图集帧 {x,y,w,h,dx,dy,smap_id}；未命中返回 {}
func get_event_sprite(pic: int) -> Dictionary:
	if pic <= 0:
		return {}
	var frames = _event_sprites.get("frames", {})
	if frames is Dictionary:
		var frame = frames.get(str(pic), {})
		if frame is Dictionary:
			return frame
	return {}

## 按原版游戏场景编号 `id` 取场景（BGM / 场景核对用）。
func get_scene_by_id(game_id: String) -> Dictionary:
	for s in _scenes:
		if str(s.get("id", "")) == str(game_id):
			return s
	return {}

## 指定场景（`block`）的事件槽列表（events_real.json 按 block 对齐）
func get_events(block: String) -> Array:
	return _events_by_block.get(str(block), [])

## 战场表（battlefields.json.fields，34 个；两层 int16 小端，见 docs/原版配置与行为参数.md）
func get_battlefields() -> Array:
	return _battlefields

func get_battlefield(id: String) -> Dictionary:
	for f in _battlefields:
		if str(f.get("id", "")) == str(id):
			return f
	return {}

## 剧情片段（story_beats.json.beats，1356 段；rejected/unresolved 不进入可浏览列表）
func get_beats() -> Array:
	if OS.has_feature("android") and _beats.is_empty():
		_beats = _load_table("story_beats.json", "beats", [])
	return _beats

## 真实战斗样例（replay_sample.json，解码自游戏战斗前状态）
func get_replay() -> Dictionary:
	return _replay

func get_replay_head() -> Dictionary:
	return _replay.get("头部", {})

func get_replay_persons() -> Dictionary:
	return _replay.get("战斗前状态", {}).get("所有战斗人物属性", {})

## 原版 Dream.ini 单项取值；未命中返回 fallback。
func get_config(key: String, fallback: Variant = "") -> Variant:
	return _config_items.get(key, fallback)

## 特效帧数表：特效序号（字符串）→ 帧数（4–44），共 171 条。
func get_effect_frames() -> Dictionary:
	return _effect_frames

## 默认站位表：Net.StandX1..12 / StandY1..12 展开为 12 个 {x,y}（对角线 25,5 → 47,27）。
func get_stand_positions() -> Array:
	var out: Array = []
	for i in range(1, 13):
		var x := int(_config_items.get("Net.StandX%d" % i, 0))
		var y := int(_config_items.get("Net.StandY%d" % i, 0))
		out.append({"x": x, "y": y})
	return out

## 脚本条目的首行文本（Talk 文本）；无则空串
static func script_first_line(entry: Dictionary) -> String:
	var lines: Array = entry.get("lines", [])
	if lines.is_empty():
		return ""
	var first: Dictionary = lines[0]
	var args: Array = first.get("args", [])
	var fallback: Variant = args[0] if not args.is_empty() else ""
	return String(first.get("text", fallback))

func get_item(id: String) -> Dictionary:
	for e in _items:
		if String(e.get("id", "")) == id:
			return e
	return {}

func get_skill(id: String) -> Dictionary:
	for e in _skills:
		if String(e.get("id", "")) == id:
			return e
	return {}

func get_role(id: String) -> Dictionary:
	for e in _roles:
		if String(e.get("id", "")) == id:
			return e
	return {}

## 按武功 id 取招式表与最低修炼经验：{moves: Array, min_exp: int}；未命中返回 {}。
func get_skill_moves(skill_id: int) -> Dictionary:
	var raw: Variant = _skill_moves_by_id.get(str(skill_id), null)
	if not (raw is Dictionary):
		return {}
	var d: Dictionary = raw
	var moves_v: Variant = d.get("moves", [])
	var moves_arr: Array = moves_v if moves_v is Array else []
	return {
		"moves": moves_arr.duplicate(),
		"min_exp": int(d.get("min_exp", 0)),
	}

## ---------------- Round 8：原版配置表（shapes / person_exit / achievements） ----------------

## 造型表 Shape[pid][flag]：{name, num, frameNum[5], frameDelay[5], soundDelay[5]}；未命中返回 {}。
func get_shape(pid: int, flag: int) -> Dictionary:
	var by_id: Variant = _shapes.get(str(pid), null)
	if not (by_id is Dictionary):
		return {}
	var by_flag: Variant = (by_id as Dictionary).get(str(flag), null)
	if by_flag is Dictionary:
		return by_flag
	return {}

func get_shapes() -> Dictionary:
	return _shapes

## CC.PersonExit 查表：人物 pid 离队时触发的归位事件号；未命中返回 -1。
func get_person_exit_event(pid: int) -> int:
	return int(_person_exit_by_pid.get(pid, -1))

func get_person_exit_entries() -> Array:
	return _person_exit_entries

## 成就元数据（Achievements.Config）：按成就 id 取 {id, order, name, desc, ...}；未命中返回 {}。
func get_achievement_meta(ach_id: String) -> Dictionary:
	var rec: Variant = _achievements_meta.get(ach_id, null)
	return rec if rec is Dictionary else {}

func get_all_achievements() -> Dictionary:
	return _achievements_meta

func get_achievement_order() -> Array:
	return _achievement_order

## 解析人物的天赋查询键（对齐原版 GetPersonID(id, 1)）。
func _resolve_talent_key(pid: int, person_dict: Dictionary, ctx_base: Dictionary) -> String:
	# GetPersonID(id, 1) 12964–13056。人物、畅想、绑定同伴共用战斗身份规则。
	var who := pid
	if pid == 0:
		var standard := int(ctx_base.get("标准", 0))
		if standard > 0:
			return str(280 + standard)
		who = maxi(0, int(ctx_base.get("畅想", 0)))
	elif pid == 615:
		for pair in BattleRules.CLDY_PAIRS:
			if int(ctx_base.get("畅想", -1)) == pair[0]:
				who = pair[1]
				break
	var awake := int(person_dict.get("个人觉醒", 0))
	if who == 91 and awake >= 1:
		return "91-1"
	if not BattleRules.match_zj(pid, ctx_base):
		return str(who)
	match who:
		2:
			if awake >= 11111: return "2-1"
		35:
			if int(person_dict.get("武功等级1", 0)) == 992: return "35-1"
		38, 75:
			if awake >= 1: return "%d-1" % who
		50:
			if int(person_dict.get("天赋内功", 0)) == 96: return "50-1"
		55:
			if int(person_dict.get("副手", 0)) == 47: return "55-1"
		625:
			for i in range(1, EventContext.MY_THING_NUM + 1):
				if int(ctx_base.get("物品%d" % i, -1)) == 43: return "625-1"
			return "625-0"
		629:
			if awake in [1, 2]: return "629-%d" % awake
		646:
			if awake >= 2: return "646-1"
	return str(who)

## 取人物天赋名称（查 RWTFLB，缺失返回 "—"）。
func get_talent_name(pid: int, person_dict: Dictionary = {}, ctx_base: Dictionary = {}) -> String:
	var rwtflb_v: Variant = _talents.get("rwtflb", {})
	var rwtflb: Dictionary = rwtflb_v if rwtflb_v is Dictionary else {}
	var key: String = _resolve_talent_key(pid, person_dict, ctx_base)
	if rwtflb.has(key):
		var val: String = str(rwtflb[key])
		if not val.is_empty():
			return val
	if key.contains("-"):
		var base_key: String = key.split("-")[0]
		if rwtflb.has(base_key):
			var val2: String = str(rwtflb[base_key])
			if not val2.is_empty():
				return val2
	return "—"

## 取人物称号 / 外号（对齐原版状态面板称号逻辑：标准/特殊/畅想/普通人物外号）。
func get_title_name(pid: int, person_dict: Dictionary = {}, ctx_base: Dictionary = {}) -> String:
	if FangyuanSystemScript.is_fangyuan_unit(pid, ctx_base):
		return FangyuanSystemScript.dynamic_title(person_dict, ctx_base)
	if pid == 0 and int(ctx_base.get("标准", 0)) > 0:
		return "觉醒之苍龙" if int(person_dict.get("六如觉醒", 0)) > 0 else "江湖小虾米"
	if pid == 0 and int(ctx_base.get("特殊", 0)) > 0:
		var tstf_v: Variant = _talents.get("tstf", {})
		var tstf: Dictionary = tstf_v if tstf_v is Dictionary else {}
		var ts_key: String = str(int(ctx_base.get("特殊", 0)))
		if tstf.has(ts_key):
			return str(tstf[ts_key])
	var rwwh_v: Variant = _talents.get("rwwh", {})
	var rwwh: Dictionary = rwwh_v if rwwh_v is Dictionary else {}
	var base_id: int = pid
	if pid == 0:
		var cx: int = int(ctx_base.get("畅想", -1))
		if cx > 0:
			base_id = cx
	var awk: int = int(person_dict.get("个人觉醒", 0))
	if awk > 0:
		var awk_exact: String = "%d-%d" % [base_id, awk]
		if rwwh.has(awk_exact):
			return str(rwwh[awk_exact])
		var awk_one: String = "%d-1" % base_id
		if rwwh.has(awk_one):
			return str(rwwh[awk_one])
	var base_key: String = str(base_id)
	if rwwh.has(base_key):
		return str(rwwh[base_key])
	var role: Dictionary = get_role(str(pid))
	return str(person_dict.get("外号", role.get("title", "")))

## 取人物天赋详细描述行列表（TFJS + 主角风林/六如觉醒时的 ZJZSJS）。
func get_talent_desc_lines(pid: int, person_dict: Dictionary = {}, ctx_base: Dictionary = {}, include_common: bool = true) -> Array:
	var tfjs_v: Variant = _talents.get("tfjs", {})
	var tfjs: Dictionary = tfjs_v if tfjs_v is Dictionary else {}
	var key: String = _resolve_talent_key(pid, person_dict, ctx_base)
	var out: Array = []
	var raw_lines: Variant = tfjs.get(key, null)
	if raw_lines == null and key.contains("-"):
		raw_lines = tfjs.get(key.split("-")[0], null)
	if raw_lines is Array:
		for line in (raw_lines as Array):
			var desc := str(line)
			if key == "84":
				desc = desc.replace("\\\"", "\"")
			if key == "556" and desc.contains("棍势上限"):
				# GetMaxStick(0) 189479–189494。天命人的棍势取自主角参悟。
				var hero := person_dict
				if pid != 0 and Game.event_ctx != null:
					hero = Game.event_ctx.persons.get(0, {})
				var cap := 100
				for i in range(1, 16):
					if int(hero.get("参悟%d" % i, 0)) > 0:
						cap += 60 if i % 5 == 0 else 10
				desc = "Ｗ使用如意棒法攻击时，每次增加20点棍势，棍势上限Ｒ%dＷ点" % cap
			out.append(desc)
	# 12623–12630 状态页面始终附主角共通说明，包括尚未学到的能力和取得方式。
	if pid == 0 and include_common:
		var zj_v: Variant = _talents.get("zjzsjs", [])
		if zj_v is Array:
			var zj: Array = zj_v
			if not out.is_empty() and str(out[out.size() - 1]) != "Ｎ" and not zj.is_empty():
				out.append("Ｎ")
			for zline in zj:
				out.append(str(zline))
	return out

## 存档主角运行时状态（save_state.hero）；缺失返回空字典，由调用方回退 roles[0]。
func get_hero() -> Dictionary:
	return _save_state.get("hero", {})

## 改写运行时主角（save_state.hero）：同名字段直接覆盖，`attrs` 做浅合并。
## 只改内存中的内容表副本，不回写 assets/content/save_state.json。
## 供「开局 · 创建人物」写入姓名 / 性别标签 / 资质。
func patch_hero(patch: Dictionary) -> void:
	if patch.is_empty():
		return
	var hero = _save_state.get("hero", null)
	if not (hero is Dictionary):
		hero = {}
		_save_state["hero"] = hero
	for k in patch:
		if k == "attrs":
			var attrs = hero.get("attrs", {})
			if not (attrs is Dictionary):
				attrs = {}
			var src: Dictionary = patch["attrs"]
			for ak in src:
				attrs[ak] = src[ak]
			hero["attrs"] = attrs
		else:
			hero[k] = patch[k]

## 存档物品栏（save_state.inventory，34 项）；每项 {id, name, count, base_index}。
func get_inventory() -> Array:
	return _save_state.get("inventory", [])

# ---------------- 内部 ----------------

static func _load_table(file: String, key: String, fallback: Array) -> Array:
	var path := AssetLoader.resolve("content/" + file)
	if not FileAccess.file_exists(path):
		return fallback.duplicate(true)
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback.duplicate(true)
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return fallback.duplicate(true)
	var arr: Array = parsed.get(key, parsed.get("list", []))
	if arr.is_empty():
		return fallback.duplicate(true)
	return arr

## 展开 scripts/ 目录下全部 *.json 的脚本条目（不读取 reference/ 参考表）
static func _load_script_dir() -> Array:
	var out: Array = []
	var dir := DirAccess.open(CONTENT_DIR + "scripts")
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".json"):
			out.append_array(_load_table("scripts/" + fname, "scripts", []))
		fname = dir.get_next()
	dir.list_dir_end()
	return out

## 读取整个 JSON 对象（字典）；缺失或非法返回空字典。
static func _load_object(file: String) -> Dictionary:
	var path := AssetLoader.resolve("content/" + file)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}

## 读取字符串数组字段（如 scripts_index.json 的 triggers）；缺失返回空
static func _load_string_list(file: String, key: String) -> Array:
	var path := AssetLoader.resolve("content/" + file)
	if not FileAccess.file_exists(path):
		return []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return []
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var arr: Array = parsed.get(key, [])
	return arr.duplicate() if arr is Array else []

## 字段是否为待补充标记
static func is_todo(value: Variant) -> bool:
	if value is String:
		return value.strip_edges().begins_with("TODO")
	return false

## 待补充字段的 UI 显示值；其余原样转字符串
static func display(value: Variant) -> String:
	if is_todo(value):
		return "待补充"
	if value == null:
		return "—"
	return str(value)

# ---------------- 内置占位（内容表缺失时兜底） ----------------

static func _fallback_items() -> Array:
	return [
		{"id": "t1", "name": "九转金丹", "kind": "药品 · 恢复", "count": 2,
			"desc": "道家至宝，服之可起死回生。重伤濒死时使用，全队气血全满。",
			"stat": ["气血 +100%", "清除内伤", "冷却 3 回合"], "icon": ""},
		{"id": "t5", "name": "小还丹", "kind": "药品 · 恢复", "count": 6,
			"desc": "少林秘制丹药，培元固本。", "stat": ["气血 +800", "内力 +300"], "icon": ""},
		{"id": "t9", "name": "金创药", "kind": "药品 · 恢复", "count": 9,
			"desc": "江湖常备外伤药，止血生肌。", "stat": ["气血 +400"], "icon": ""},
		{"id": "t39", "name": "紫薇软剑", "kind": "装备 · 武器 · 剑", "count": 1,
			"desc": "剑身泛着幽幽紫光，独孤求败少年时所使。",
			"stat": ["攻击 +120", "剑法 +25", "暴击率 +8%"], "icon": ""},
		{"id": "t36", "name": "青锋剑", "kind": "装备 · 武器 · 剑", "count": 1,
			"desc": "青光凛冽的寻常长剑。", "stat": ["攻击 +86", "剑法 +10"], "icon": ""},
		{"id": "t58", "name": "软猬甲", "kind": "装备 · 护甲", "count": 1,
			"desc": "黄蓉所织，刀剑难伤，反伤来敌。", "stat": ["防御 +85", "反伤 15%"], "icon": ""},
		{"id": "t64", "name": "北冥神功", "kind": "秘籍 · 内功", "count": 1,
			"desc": "百川汇海，吸人内力化为己用。", "stat": ["需 悟性 80", "内力上限 +300"], "icon": ""},
	]

static func _fallback_skills() -> Array:
	return [
		{"id": "i20", "name": "独孤九剑", "kind": "剑法", "level": 9, "power": 1277,
			"desc": "无招胜有招。破尽天下兵刃与拳脚，后发先至，专攻破绽。", "icon": ""},
		{"id": "i7", "name": "六脉神剑", "kind": "指法", "level": 7, "power": 1600,
			"desc": "十指弹出无形剑气，威力绝伦。", "icon": ""},
		{"id": "i13", "name": "北冥神功", "kind": "内功", "level": 6, "power": 1050,
			"desc": "吸人内力化为己用，海纳百川。", "icon": ""},
		{"id": "i2", "name": "凌波微步", "kind": "轻功", "level": 8, "power": 0,
			"desc": "步法玄妙，闪避大增。", "icon": ""},
		{"id": "i1", "name": "降龙十八掌", "kind": "拳掌", "level": 3, "power": 1380,
			"desc": "刚猛无俦，掌风裂石。", "icon": ""},
	]

static func _fallback_roles() -> Array:
	return [
		{"id": "r1", "name": "陆离", "title": "逍遥派 · 传人", "level": 34},
	]
