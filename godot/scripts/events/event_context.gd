## 指令层运行时状态：按原版 JY / CC 结构组织，并把能读的字段接到工程真实数据。
##
## 接线来源（只读，不回写任何 data 文件）：
##   JY.Person[id]  ← assets/content/roles.json（人物基表）+ save_state.json#hero（主角存档态）
##   JY.Base        ← save_state.json#inventory（按 base_index 对齐 物品i / 物品数量i）
##   JY.Thing[id]   ← assets/content/items.json（id = Thing key，0 基）
##   JY.Scene[id]   ← assets/content/scenes.json（名称 / BGM / 入口坐标 / 进入条件）
##   JY.GOLD        ← save_state.json#inventory 中「银两」（id 174）的数量
##   写操作          → 内存态；personid == 0 时同步到 Game.state（可存档）
##
## 字段命名沿用原版中文键（便于与只读参考逐条对读），但值来自上表，不是照抄原版字段：
## roles.json 的 attrs 本身就是中文键；攻防轻 / 技巧是数组，逐项归属未定者一律不猜，
## 见 missing_sources() / binding_notes()。
##
## 取写原语严格照原版：GetD 不做 -2 归一，SetD / GetS / SetS 把 -2 归一为当前场景
## （SetD 还归一 id）。
class_name EventContext
extends RefCounted

## 队伍容量（原版 CC.TeamNum，src: dream_v2.lua:56316）
const TEAM_NUM := 15
## 背包容量（原版 CC.MyThingNum，src: dream_v2.lua:56317）
const MY_THING_NUM := 400
## 武功格数（原版 CC.KfNum）
const KF_NUM := 12
## 子场景宽高（原版 CC.SWidth / CC.SHeight）
const S_WIDTH := 64
const S_HEIGHT := 64

## 存档表（只读）：assets/content/save_state.json
const SAVE_STATE_REL := "content/save_state.json"
## save_state.inventory 的 base_index 与原版 JY.Base[物品i] 的对齐起点（银两 = 42）
const BASE_ITEM_INDEX := 42
## 银两的 Thing key（save_state.inventory 里 name=银两，id=174）
const MONEY_THING_ID := 174
## 人物属性里与 roles.json / hero.attrs 同名的字段，直接搬
const ATTR_DIRECT := ["生命", "生命最大值", "内力", "内力最大值", "体力", "资质",
	"经验", "生命增长", "内力性质", "血量翻倍"]
## 攻防轻 数组下标 → 中文键。顺序已由 field_maps.json 的 listing_name 证实：
## Person idx39=攻击力 / idx40=轻功 / idx41=防御力（旧映射「攻/防/轻」是错的）
const GONG_FANG_QING := ["攻击力", "轻功", "防御力"]
## 12 项技巧（Person idx42..53，listing_name 已逐项确认）
const JIQIAO := ["医疗能力", "用毒能力", "解毒能力", "抗毒能力", "拳掌功夫", "指法技巧",
	"御剑能力", "耍刀技巧", "特殊兵器", "暗器技巧", "武学常识", "品德"]
## 三项阈值（Person idx128..130）
const YUZHI := ["生命阈值", "内力阈值", "体力阈值"]
## 需要追踪「读到未接线字段」的键（只有这些会进 missing_sources）
const TRACKED_FIELDS := ["品德", "声望", "自愈能力", "受伤程度", "中毒程度", "抗毒能力",
	"用毒能力", "天赋内功", "修炼物品", "优先使用", "主运内功", "主运轻功", "个人觉醒",
	"性别", "攻击力", "防御力", "轻功", "内力", "内力最大值", "生命", "生命最大值",
	"资质", "体力", "经验", "等级"]
const TRACKED_PREFIXES := ["武功", "武功等级", "携带物品", "携带物品数量"]

## 站位 / 环境类状态
var cur_scene: int = -1
var cur_event: int = -1
var scene_x: int = 0
var scene_y: int = 0
var my_pic: float = 0.0
var darkness: int = 0
var restart: int = 0
var status: int = 0
var mmap_music: int = -1
var gold: int = 0
var current_thing: int = -1
## JY.AutoSave：WarMain 结束时置 1（ZDDH != 226），CallCEvent 结束时若为 1 写自动档并清 0。
var auto_save_flag: int = 0

## 表：JY.Base / JY.Person / JY.Thing / JY.Scene / JY.Wugong
var base: Dictionary = {}
## 原版 CC.* 运行期可写变量（事件里的 CC.WarArg1 / CC.Teammate / CC.LOSE 等赋值落在这里，
## 经 _cc_table() 共享同一份字典；并随存档持久化，保证跨场景/读档后 WarLoad 仍能读到）。
var cc_vars: Dictionary = {}
# 9903 选择单人后写入，战斗桥仅向当前 246 战传递。
var melee_mode := 0
# CallCEvent 31272–31303: only consecutive fights within this event share stick stance.
var battle_stick_stock: Dictionary = {}
var persons: Dictionary = {}
var things: Dictionary = {}
var scenes: Dictionary = {}
var wugongs: Dictionary = {}
## 主地图入口格 -> 场景 id 列表（按 id 升序）；由 scenes.json 的 main_map_entrance_points 建索引，
## 供 can_enter_scene_at() 按原版 CanEnterScene 规则判定进入条件
var _scene_entrances: Dictionary = {}

## 事件槽 D 表：sceneid -> { 槽位号 -> {字段号: 值} }
## 槽位号 = events_real.json 里该场景 events 数组的下标（**不是**记录里的 index 字段：
## 那是记录的第 2 个 int16，同一场景内大量重复为 0，不能当槽位号用）。
## 已用原版事件交叉验证：instruct_3(70, 4, …, 695, …, 8250…) ↔ events[4] = (7,21) pic 8250（北丑）；
## instruct_3(70, 5, …, 101, …, 5166…) ↔ events[5] = (25,7)（胡斐预留位）。
var _slots: Dictionary = {}
## 已从内容层灌过初始槽数据的场景
var _slot_bound: Dictionary = {}
## 每次 set_d 递增；地图层据此判断要不要重取槽记录
var slots_version: int = 0
## D 表字段号 -> events_real.json 槽记录键（src: dream_v2_zh.lua:31482-31514 instruct_3 的 v0..v10）
const D_FIELD_KEYS := {
	0: "cannot_walk", 1: "index", 2: "event1", 3: "event2", 4: "event3",
	5: "current_pic", 6: "end_pic", 7: "begin_pic", 8: "pic_delay",
	9: "x", 10: "y",
}
## 场景格层 S 表：sceneid -> { "x,y,level" -> value }
var _grids: Dictionary = {}

## 物品 id -> 名称（items.json）
var _thing_names: Dictionary = {}
var _things_ready: bool = false
## 已接线 / 仍缺的数据来源说明
var _bound: Array[String] = []
var _missing: Array[String] = []
var _notes: Array[String] = []
## 本次会话里被读到但没来源的字段：{字段名: 次数}
var _unbound_reads: Dictionary = {}
## 主角来源标记
var _hero_source: String = ""
## 背包实占格数
var _bag_slots: int = 0
var _game_cache: Node = null
var _npc_defaults_applied := false
var _db_cache: Node = null
var _config_items: Dictionary = {}

func _init() -> void:
	_init_base()
	_load_thing_names()
	_load_wugongs()
	_bind_roles()
	_bind_hero()
	_bind_scenes()
	_bind_inventory()

func _init_base() -> void:
	base = {
		"人X1": 1, "人Y1": 1, "人方向": 0,
		"畅想": -1,
		"天书数量": 0,
		"一档": 0,
		# 原版 Base 初始化表里「标准」= 0（src: dream_v2_zh.lua:62521）；
		# 1..10 由「选择标准主角」流程写入（3799-4074），未选择时为 0（match_BZ 分支不启用）
		"标准": 0,
		"难度": 1,
		"forge_list": [0, 0, 0, 0],
	}
	for i in range(1, TEAM_NUM + 1):
		base["队伍%d" % i] = -1
	for i in range(1, MY_THING_NUM + 1):
		base["物品%d" % i] = -1
		base["物品数量%d" % i] = 0

# ---------------------------------------------------------------- 接真实数据

## items.json：物品 id -> 名称 / 类型（id 与原版 Thing key 一致，0 基）
func _load_thing_names() -> void:
	if _things_ready:
		return
	_things_ready = true
	var db := _content_db()
	if db == null or not db.has_method("get_items"):
		_missing.append("items.json 未加载：物品名回退为 物品#id")
		return
	var raw_items: Variant = db.call("get_items")
	if not (raw_items is Array):
		_missing.append("items.json 返回的不是数组")
		return
	var items: Array = raw_items
	for it in items:
		if not (it is Dictionary):
			continue
		var row: Dictionary = it
		var raw := str(row.get("id", ""))
		if not raw.is_valid_int():
			continue
		var tid := int(raw)
		var nm := String(row.get("name", ""))
		var kind := String(row.get("kind", ""))
		_thing_names[tid] = nm
		var rec := {"名称": nm, "类型": kind}
		var jy: Variant = row.get("jy", null)
		if jy is Dictionary:
			# items.json 的 jy：原版中文键全字段（使用人 / 装备类型 / 加生命 / 未知5 …），
			# 0 与 -1 都保留——UseThing 的「使用人 == -1」「装备类型 == 0」判定依赖真实默认值。
			for k in (jy as Dictionary).keys():
				rec[k] = (jy as Dictionary)[k]
		things[tid] = rec
	if not things.is_empty():
		_bound.append("items.json（JY.Thing：%d 条 id→原版中文键全字段，含 使用人/装备类型/加生命 等）" % things.size())

## 物品名称；无表时返回显式占位，不编造名字
func thing_name(thingid: int) -> String:
	# 运行期改写（如 68 混元功融合为混元无极功，L28742-28743）优先于静态 items.json。
	if things.has(thingid) and things[thingid] is Dictionary:
		var cur := String((things[thingid] as Dictionary).get("名称", ""))
		if not cur.is_empty():
			return cur
	if _thing_names.has(thingid):
		var n := String(_thing_names[thingid])
		if not n.is_empty():
			return n
	return "物品#%d" % thingid

## skills.json：武功基表，按原版中文键落到 JY.Wugong（秘籍融合 / 替换分支要读 未知1 / 未知3）
func _load_wugongs() -> void:
	var db := _content_db()
	if db == null or not db.has_method("get_skills"):
		_missing.append("skills.json 未加载：JY.Wugong 不可用")
		return
	var raw: Variant = db.call("get_skills")
	if not (raw is Array):
		_missing.append("skills.json 返回的不是数组")
		return
	for one in (raw as Array):
		if not (one is Dictionary):
			continue
		var row: Dictionary = one
		var rid := str(row.get("id", ""))
		if not rid.is_valid_int():
			continue
		var rec := {"名称": String(row.get("name", ""))}
		var jy: Variant = row.get("jy", null)
		if jy is Dictionary:
			for k in (jy as Dictionary).keys():
				rec[k] = (jy as Dictionary)[k]
		wugongs[int(rid)] = rec
	if not wugongs.is_empty():
		_bound.append("skills.json（JY.Wugong：%d 条原版中文键全字段）" % wugongs.size())

## 武功记录（不存在则创建空记录，与 Lua 直接取表再赋值等价）
func wugong(wugongid: int) -> Dictionary:
	if not wugongs.has(wugongid):
		wugongs[wugongid] = {}
	return wugongs[wugongid]

## roles.json：人物基表，按原版中文键落到 JY.Person
func _bind_roles() -> void:
	var db := _content_db()
	if db == null or not db.has_method("get_roles"):
		_missing.append("roles.json 未加载：JY.Person 只有运行期写入的字段")
		return
	var raw_roles: Variant = db.call("get_roles")
	if not (raw_roles is Array):
		_missing.append("roles.json 返回的不是数组")
		return
	var roles: Array = raw_roles
	var n := 0
	for r in roles:
		if not (r is Dictionary):
			continue
		var row: Dictionary = r
		var raw := str(row.get("id", ""))
		if not raw.is_valid_int():
			continue
		persons[int(raw)] = _person_from_row(row)
		n += 1
	if n > 0:
		_bound.append("roles.json（JY.Person：%d 人；姓名/性别/等级/生命·内力·体力·资质/攻防轻/武功格）" % n)

## NewGame 3118–3164。模板与难度确定后、开场剧情之前只执行一次。
## 旧版存档只修复仍等于人物基表的数值，不改队伍、剧情伤势和已经修炼的武功。
func apply_npc_defaults(legacy: bool = false) -> void:
	if _npc_defaults_applied:
		return
	var db := _content_db()
	if db == null or persons.is_empty() or db.get_person_exit_entries().is_empty():
		return
	var min_level := 700 if int(base.get("难度", 1)) == 1 else 900
	var skip := {0: true, 615: true}
	if legacy:
		for slot in range(1, TEAM_NUM + 1):
			skip[party_at(slot)] = true
	for pid in persons:
		if skip.has(pid) or db.get_person_exit_event(pid) >= 0:
			continue
		var p: Dictionary = persons[pid]
		var original: Dictionary = {}
		if legacy:
			original = _person_from_row(db.get_role(str(pid)))
			if original.is_empty() or p.get("姓名") != original.get("姓名"):
				continue
		for stat in ["生命", "内力"]:
			var cap: String = stat + "最大值"
			if not p.has(cap) or (legacy and (p.get(stat) != original.get(stat) or p[cap] != original.get(cap))):
				continue
			if pid != 608 or stat != "生命":
				p[cap] = maxi(200, int(p[cap]))
			p[stat] = p[cap]
		if pid <= 190 or pid in [455, 456, 457]:
			continue
		for i in range(1, KF_NUM + 1):
			var skill := "武功%d" % i
			var level := "武功等级%d" % i
			if int(p.get(skill, 0)) <= 0:
				break
			if legacy and (p[skill] != original.get(skill) or p.get(level) != original.get(level)):
				continue
			p[level] = maxi(min_level, int(p.get(level, 0)))
	_npc_defaults_applied = true

## 把 roles.json / save_state.hero 的单行记录翻成原版中文键；缺字段就不写（读时显式追踪）
func _person_from_row(row: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var nm := String(row.get("name", ""))
	if not nm.is_empty():
		out["姓名"] = nm
	var sex: Variant = row.get("sex", null)
	if sex != null and typeof(sex) != TYPE_STRING:
		out["性别"] = int(sex)
	var lv: Variant = row.get("level", null)
	if lv != null and typeof(lv) != TYPE_STRING:
		out["等级"] = int(lv)
	var head: Variant = row.get("head_id", null)
	if head != null:
		var hs := str(head)
		if hs.is_valid_int():
			out["头像代号"] = int(hs)
	var attrs: Variant = row.get("attrs", {})
	if attrs is Dictionary:
		var a: Dictionary = attrs
		for key in ATTR_DIRECT:
			if a.has(key) and typeof(a[key]) != TYPE_STRING:
				out[key] = int(a[key])
		# 攻防轻 / 技巧 / 阈值数组：下标 → 中文键已由结构表（listing_name）证实
		if a.has("攻防轻") and a["攻防轻"] is Array:
			var g: Array = a["攻防轻"]
			for i in mini(g.size(), GONG_FANG_QING.size()):
				if typeof(g[i]) != TYPE_STRING:
					out[GONG_FANG_QING[i]] = int(g[i])
		if a.has("技巧") and a["技巧"] is Array:
			var jq: Array = a["技巧"]
			for i in mini(jq.size(), JIQIAO.size()):
				if typeof(jq[i]) != TYPE_STRING:
					out[JIQIAO[i]] = int(jq[i])
		if a.has("阈值") and a["阈值"] is Array:
			var yz: Array = a["阈值"]
			for i in mini(yz.size(), YUZHI.size()):
				if typeof(yz[i]) != TYPE_STRING:
					out[YUZHI[i]] = int(yz[i])
	# 武功格：skills[i] -> 武功(i+1) / 武功等级(i+1)
	var skills: Variant = row.get("skills", [])
	if skills is Array:
		var arr: Array = skills
		for i in mini(arr.size(), KF_NUM):
			var sk: Variant = arr[i]
			if not (sk is Dictionary):
				continue
			var sd: Dictionary = sk
			var sid := str(sd.get("id", ""))
			if not sid.is_valid_int():
				continue
			out["武功%d" % (i + 1)] = int(sid)
			var lvv: Variant = sd.get("level", 0)
			out["武功等级%d" % (i + 1)] = int(lvv) if typeof(lvv) != TYPE_STRING else 0
	# 原版中文键全字段（roles.json / save_state.hero 的 jy）：权威来源，覆盖上面的数组映射，
	# 并补齐 武器/副手/防具/辅助装备、左右互搏、天赋内功、声望、受伤程度、中毒程度 等。
	var jy: Variant = row.get("jy", null)
	if jy is Dictionary:
		var jy_dict: Dictionary = jy
		for k in jy_dict.keys():
			var val: Variant = jy_dict[k]
			if typeof(val) == TYPE_FLOAT and is_equal_approx(float(val), floorf(float(val))):
				out[k] = int(val)
			else:
				out[k] = val
	return out

## save_state.json#hero：主角存档态（优先于 roles.json 的 0 号）
func _bind_hero() -> void:
	var db := _content_db()
	var hero: Dictionary = {}
	if db != null and db.has_method("get_hero"):
		var raw_hero: Variant = db.call("get_hero")
		if raw_hero is Dictionary:
			hero = raw_hero
	if hero.is_empty():
		_missing.append("save_state.json#hero 缺失：主角 #0 用 roles.json 的 0 号 + Game.state 兜底")
		var p0: Dictionary = persons.get(0, {})
		var filled := _fill_from_game_state(p0)
		if not p0.is_empty():
			persons[0] = p0
		_hero_source = "roles.json#Person[0]" + (" + Game.state" if filled else "")
		return
	var row := _person_from_row(hero)
	# 存档态优先：同名键覆盖基表
	persons[0] = row
	_hero_source = "save_state.json#hero"
	_bound.append("save_state.json#hero（主角 #0：%s·级 %d·生命 %d/%d·内力 %d/%d·武功 %d 格）" % [
		String(row.get("姓名", "?")), int(row.get("等级", 0)),
		int(row.get("生命", 0)), int(row.get("生命最大值", 0)),
		int(row.get("内力", 0)), int(row.get("内力最大值", 0)),
		_count_skills(row),
	])
	_fill_from_game_state(row)

func _count_skills(row: Dictionary) -> int:
	var n := 0
	for i in range(1, KF_NUM + 1):
		if int(row.get("武功%d" % i, 0)) > 0:
			n += 1
	return n

## Game.state（main.gd）作为最后兜底：只补主角缺的字段
func _fill_from_game_state(row: Dictionary) -> bool:
	var st := _game_state()
	if st == null:
		return false
	if not row.has("姓名"):
		row["姓名"] = str(st.name)
	if not row.has("等级"):
		row["等级"] = int(st.level)
	if not row.has("生命"):
		row["生命"] = int(st.hp)
	if not row.has("生命最大值"):
		row["生命最大值"] = int(st.hp_max)
	if not row.has("内力"):
		row["内力"] = int(st.mp)
	if not row.has("内力最大值"):
		row["内力最大值"] = int(st.mp_max)
	if not row.has("经验"):
		row["经验"] = int(st.exp)
	if not row.has("攻击力"):
		row["攻击力"] = int(st.attack)
	if not row.has("防御力"):
		row["防御力"] = int(st.defense)
	if not row.has("轻功"):
		row["轻功"] = int(st.agility)
	var attrs: Variant = st.attrs
	if not row.has("资质") and attrs is Dictionary and (attrs as Dictionary).has("资质"):
		row["资质"] = int((attrs as Dictionary)["资质"])
	return true

## scenes.json：场景名 / BGM / 入口坐标 / 进入条件（idx5 = CC.SaveSchema「场景」第 6 字段）；
## 同时建主地图入口格索引。进入条件运行期会被指令 39/54 与 BaiShi() 改写。
func _bind_scenes() -> void:
	var db := _content_db()
	if db == null or not db.has_method("get_scenes"):
		_missing.append("scenes.json 未加载：JY.Scene 的名称/BGM/入口/进入条件不可用")
		return
	var raw_scenes: Variant = db.call("get_scenes")
	if not (raw_scenes is Array):
		_missing.append("scenes.json 返回的不是数组")
		return
	var list: Array = raw_scenes
	var n := 0
	var n_cond := 0
	_scene_entrances.clear()
	for s in list:
		if not (s is Dictionary):
			continue
		var row: Dictionary = s
		var raw := str(row.get("id", ""))
		if not raw.is_valid_int():
			continue
		var rec := {"名称": String(row.get("name", ""))}
		var bgm := str(row.get("bgm_id", ""))
		if bgm.is_valid_int():
			rec["BGM"] = int(bgm)
		var ent: Variant = row.get("entrance", {})
		if ent is Dictionary:
			var e: Dictionary = ent
			rec["入口X"] = int(e.get("x", 0))
			rec["入口Y"] = int(e.get("y", 0))
		var exits_v: Variant = row.get("exits", [])
		if exits_v is Array and not (exits_v as Array).is_empty():
			var ex_arr: Array = exits_v
			if ex_arr[0] is Dictionary:
				var ex0: Dictionary = ex_arr[0]
				rec["出口X1"] = int(ex0.get("x", 0))
				rec["出口Y1"] = int(ex0.get("y", 0))
		var cond: Variant = row.get("entrance_condition", null)
		if (cond is int or cond is float) and not (cond is bool):
			rec["进入条件"] = int(cond)
			n_cond += 1
		# 主地图入口点：scenes.json 已按唯一基准直写行优先逻辑格 (x=idx6/8, y=idx7/9)，禁止再翻转；
		# 原版 CanEnterScene 逐点比较 (x==X1&&y==Y1) || (x==X2&&y==Y2)，X/Y 为 0 的点永远踩不到
		var pts: Variant = row.get("main_map_entrance_points", [])
		if pts is Array:
			var seen: Dictionary = {}
			for p in pts:
				if not (p is Dictionary):
					continue
				var px := int((p as Dictionary).get("x", 0))
				var py := int((p as Dictionary).get("y", 0))
				if px <= 0 or py <= 0:
					continue
				var cell_key := Vector2i(px, py)
				if seen.has(cell_key):
					continue
				seen[cell_key] = true
				if not _scene_entrances.has(cell_key):
					_scene_entrances[cell_key] = []
				(_scene_entrances[cell_key] as Array).append(int(raw))
		scenes[int(raw)] = rec
		n += 1
	for key in _scene_entrances.keys():
		(_scene_entrances[key] as Array).sort()
	if n > 0:
		_bound.append("scenes.json（JY.Scene：%d 个场景的名称/BGM/入口/进入条件 %d 条；主地图入口格 %d 个）"
			% [n, n_cond, _scene_entrances.size()])
		_notes.append("JY.Scene[i][\"进入条件\"] 基表来自 Scene 记录第 6 字段（idx5，0=可进 / 1=挡路 / 2=跳过看下一场景）；"
			+ "运行期由指令 39(sceneid=0) / 54(批量重置) 与拜师事件里的 BaiShi() 改写")

## save_state.json#inventory：按 base_index 对齐 物品i / 物品数量i；银两 = JY.GOLD
func _bind_inventory() -> void:
	var db := _content_db()
	var inv: Array = []
	if db != null and db.has_method("get_inventory"):
		var raw_inv: Variant = db.call("get_inventory")
		if raw_inv is Array:
			inv = raw_inv
	if inv.is_empty():
		_missing.append("save_state.json#inventory 缺失：背包 / 金钱只有运行期默认值")
		return
	var money := -1
	for one in inv:
		if not (one is Dictionary):
			continue
		var row: Dictionary = one
		var rid := str(row.get("id", ""))
		if not rid.is_valid_int():
			continue
		var tid := int(rid)
		var cnt := int(row.get("count", 0))
		var at := int(row.get("base_index", -1))
		var slot := -1
		if at >= BASE_ITEM_INDEX:
			slot = int((at - BASE_ITEM_INDEX) / 2) + 1
		if slot >= 1 and slot <= MY_THING_NUM:
			set_bag_at(slot, tid, cnt)
			_bag_slots += 1
		if tid == MONEY_THING_ID:
			money = cnt
	if money >= 0:
		gold = money
	_bound.append("save_state.json#inventory（JY.Base 物品格 %d 个 + 银两 %d）" % [_bag_slots, gold])
	_notes.append("物品i 按 inventory 的 base_index 对齐（银两 base_index 42 ↔ 物品1）；" +
		"不是读 Base.base —— 该段在 save_state.json 里是空表（全 -1/0），两处来源不一致")
	_notes.append("Base[0..41]（主角坐标 / 朝向 / 队伍）语义未定：队伍在运行期为空，需地图层写入")

# ---------------------------------------------------------------- 取写原语（src: dream_v2.lua:20924-20945）

## 首次读写某场景的 D 表时，灌入内容层槽记录，并结合 event_index.bin 还原被压缩子场景的原始槽位号。
func _ensure_slots(sceneid: int) -> Dictionary:
	if _slot_bound.has(sceneid):
		var cur: Dictionary = _slots.get(sceneid, {})
		return cur
	_slot_bound[sceneid] = true
	var sc: Dictionary = {}
	var idx_path: String = AssetLoader.resolve("maps/sub/%d/event_index.bin" % sceneid)
	var bytes: PackedByteArray = PackedByteArray()
	if FileAccess.file_exists(idx_path):
		bytes = FileAccess.get_file_as_bytes(idx_path)
	var has_idx: bool = bytes.size() >= 8192
	var db := _content_db()
	if db != null and db.has_method("get_events"):
		var raw: Variant = db.call("get_events", str(sceneid))
		if raw is Array:
			var arr: Array = raw
			for i in arr.size():
				if not (arr[i] is Dictionary):
					continue
				var rec: Dictionary = arr[i]
				var fields := {}
				for f in D_FIELD_KEYS:
					fields[f] = int(rec.get(D_FIELD_KEYS[f], 0))
				var rx: int = int(fields.get(9, 0))
				var ry: int = int(fields.get(10, 0))
				var target_slot: int = i
				if has_idx and (rx > 0 or ry > 0) and rx >= 0 and rx < 64 and ry >= 0 and ry < 64:
					var bin_slot: int = bytes.decode_s16((ry * 64 + rx) * 2)
					if bin_slot >= 0 and not sc.has(bin_slot):
						target_slot = bin_slot
				if sc.has(target_slot):
					var has_nonzero: bool = false
					for fv in fields.values():
						if int(fv) != 0:
							has_nonzero = true
							break
					if not has_nonzero:
						continue
					var free_slot: int = 0
					while sc.has(free_slot):
						free_slot += 1
					target_slot = free_slot
				sc[target_slot] = fields
	_slots[sceneid] = sc
	return sc

## 显式灌入某场景的槽数据（地图层进场景时调用）。
func bind_scene_slots(sceneid: int) -> void:
	_ensure_slots(sceneid)

## 该场景当前的事件槽记录（ContentDB 形状 + slot 槽位号），供地图层渲染 / 触发。
func slot_records(sceneid: int) -> Array:
	var sc := _ensure_slots(sceneid)
	var out: Array = []
	for i in sc.keys():
		var fields: Dictionary = sc[i]
		var rec := {}
		for f in D_FIELD_KEYS:
			rec[D_FIELD_KEYS[f]] = int(fields.get(f, 0))
		rec["slot"] = int(i)
		out.append(rec)
	out.sort_custom(func(a, b): return int(a["slot"]) < int(b["slot"]))
	return out

## 该场景里坐标 (x, y) 上的槽位号（没有返回 -1）。原版 DtoSMap 用 GetD(scene,i,9/10) 维护
## 「格 → 槽位号」索引（src: dream_v2_zh.lua:15663-15669）；这里直接扫槽表，
## 同格多条时优先取带物品事件（字段 3 > 0）的那条。
func slot_at(sceneid: int, x: int, y: int) -> int:
	var sc := _ensure_slots(sceneid)
	var hit := -1
	for i in sc.keys():
		var f: Dictionary = sc[i]
		if int(f.get(9, 0)) != x or int(f.get(10, 0)) != y:
			continue
		if hit < 0 or int(f.get(3, 0)) > 0:
			hit = int(i)
	return hit

## GetD：原版不归一 -2，直接读 (场景, 事件, 字段)
func get_d(sceneid: int, id: int, field: int) -> int:
	var sc := _ensure_slots(sceneid)
	var rec: Dictionary = sc.get(id, {})
	return int(rec.get(field, 0))

## SetD：-2 归一为当前场景 / 当前事件（src: dream_v2.lua:20939）
func set_d(sceneid: int, id: int, field: int, value: int) -> void:
	var sc_id := cur_scene if sceneid == -2 else sceneid
	var ev_id := cur_event if id == -2 else id
	var sc := _ensure_slots(sc_id)
	if not sc.has(ev_id):
		sc[ev_id] = {}
	(sc[ev_id] as Dictionary)[field] = value
	slots_version += 1

## GetS：-2 归一为当前场景
func get_s(sceneid: int, x: int, y: int, level: int) -> int:
	var sc_id := cur_scene if sceneid == -2 else sceneid
	var g: Dictionary = _grids.get(sc_id, {})
	return int(g.get("%d,%d,%d" % [x, y, level], 0))

## SetS：-2 归一为当前场景
func set_s(sceneid: int, x: int, y: int, level: int, value: int) -> void:
	var sc_id := cur_scene if sceneid == -2 else sceneid
	if not _grids.has(sc_id):
		_grids[sc_id] = {}
	_grids[sc_id]["%d,%d,%d" % [x, y, level]] = value
	# 锻造数据：SetS(88,51,1..4,2) ↔ GetLocalForgeData / base["forge_list"]
	if sc_id == 88 and x == 51 and y >= 1 and y <= 4 and level == 2:
		var fl: Array = base.get("forge_list", null) if base.get("forge_list", null) is Array else [0, 0, 0, 0]
		while fl.size() < 4:
			fl.append(0)
		fl[y - 1] = value
		base["forge_list"] = fl

## GetLocalForgeData（src: 35638-35640）：读 S(88,51,1..4,2) 四件打造武器 id。
func forge_list() -> Array:
	var fl: Array = base.get("forge_list", null) if base.get("forge_list", null) is Array else []
	var out: Array = [0, 0, 0, 0]
	for i in range(1, 5):
		var v: int = get_s(88, 51, i, 2)
		if v != 0:
			out[i - 1] = v
		elif i - 1 < fl.size():
			out[i - 1] = int(fl[i - 1])
	base["forge_list"] = out
	return out

# ---------------------------------------------------------------- 人物 / 队伍 / 背包

## 取人物记录（不存在则创建空记录，与 Lua 里直接取表后再赋值等价）
func person(personid: int) -> Dictionary:
	if not persons.has(personid):
		persons[personid] = {}
	return persons[personid]

## 属性读取：有来源就返回；没有来源返回 0，并记入「本次读到的未接线字段」
func attrib(personid: int, key: String) -> int:
	var p := person(personid)
	if p.has(key):
		var v: Variant = p[key]
		return int(v) if v != null else 0
	if _tracked(key):
		_unbound_reads[key] = int(_unbound_reads.get(key, 0)) + 1
	return 0

## 属性写入：内存态；主角（0 号）同步到 Game.state，可随存档保存
func set_attrib(personid: int, key: String, value: int) -> void:
	person(personid)[key] = value
	if personid == 0:
		_mirror_to_game_state(key, value)

## 原版 instruct_16：剧情队伍检查（畅想主角按 0 号，615 始终视为入队）。
func in_team(personid: int) -> bool:
	var probe := map_person(personid) if status != 5 else personid
	for i in range(1, TEAM_NUM + 1):
		if party_at(i) == probe:
			return true
	return personid == 615

## instruct_12（31849–31871）：只恢复队员当前状态，不动属性上限和常驻成长。
func restore_party_member(pid: int) -> void:
	set_attrib(pid, "受伤程度", 0)
	set_attrib(pid, "中毒程度", 0)
	set_attrib(pid, "体力", 100)
	set_attrib(pid, "生命", attrib(pid, "生命最大值"))
	set_attrib(pid, "内力", attrib(pid, "内力最大值"))

## 原版 AddPersonAttrib（23500–23547）。绝对上限由战斗、炼功共用的属性上限计算提供。
## 此入口使用实际人物号，需畅想映射的原版包装函数在调用前 map_person。
func add_person_attrib(personid: int, key: String, delta: int) -> int:
	var rules: GDScript = load("res://scripts/battle/battle_rules.gd")
	var target := personid
	if key == "实战" and int(base.get("畅想", -1)) == 143 and personid in [0, 143, 144, 145, 146, 147, 148]:
		target = map_person(personid)
		for mate in [0, 144, 145, 146, 147, 148]:
			if mate == target:
				continue
			var mate_cap: int = rules.get_attrib_max_limit(person(mate), key, mate, 0, base)
			set_attrib(mate, key, clampi(attrib(mate, key) + delta, 0, mate_cap))
	var before := attrib(target, key)
	var cap: int
	match key:
		"生命": cap = attrib(target, "生命最大值")
		"内力": cap = attrib(target, "内力最大值")
		"体力", "受伤程度", "中毒程度", "冰封程度", "灼烧程度": cap = 100
		_: cap = rules.get_attrib_max_limit(person(target), key, target, 0, base)
	var after := clampi(before + delta, 0, maxi(0, cap))
	set_attrib(target, key, after)
	if key == "实战" and after > before and rules.match_id(target, 556, base):
		var gained := int(floorf(float(after) / 25.0)) - int(floorf(float(before) / 25.0))
		if gained > 0:
			set_attrib(target, "参悟点", attrib(target, "参悟点") + gained)
	return after - before

## 原版 ResetNeili（32794–32805）：修炼配置或资质变化后只重夹在队人物内力。
## 超出新上限时当前内力也直接设置为同一上限；仅当前内力不足不受影响。
func reset_neili(personid: int) -> void:
	if not in_team(personid):
		return
	var target := map_person(personid)
	var rules: GDScript = load("res://scripts/battle/battle_rules.gd")
	var cap: int = rules.get_attrib_max_limit(person(target), "内力最大值", target, 0, base)
	if attrib(target, "内力最大值") > cap:
		set_attrib(target, "内力最大值", cap)
		set_attrib(target, "内力", cap)

## 主角写入镜像到 Game.state（main.gd 的 state: GameState）
func _mirror_to_game_state(key: String, value: int) -> void:
	var st := _game_state()
	if st == null:
		return
	match key:
		"生命":
			st.hp = value
		"生命最大值":
			st.hp_max = value
		"内力":
			st.mp = value
		"内力最大值":
			st.mp_max = value
		"经验":
			st.exp = value
		"等级":
			st.level = value
		"攻击力":
			st.attack = value
			st.attrs["攻击"] = value
		"防御力":
			st.defense = value
			st.attrs["防御"] = value
		"轻功":
			st.agility = value
			st.attrs["轻功"] = value
		"资质":
			st.attrs["资质"] = value
		_:
			pass

## 主角映射：personid == 畅想 时按 0 号取（src: dream_v2.lua:32806 起多处 xwperson 写法）
func map_person(personid: int) -> int:
	return 0 if personid == int(base.get("畅想", -1)) else personid

## 人物名（对白取说话人用）；无名字段则返回空串，不编造
func person_name(personid: int) -> String:
	var rec: Dictionary = persons.get(personid, {})
	return String(rec.get("姓名", ""))

func party_at(i: int) -> int:
	return int(base.get("队伍%d" % i, -1))

func set_party_at(i: int, personid: int) -> void:
	base["队伍%d" % i] = personid

## RogueRestore（src: 54233-54246）。本版本尚无肉鸽三选一界面，Rogue 表由 base 的
## 「Rogue效果 / RogueCount / RogueList」承载：flag 为真时清空 1..4 号效果槽并把计数归 1，
## 无论 flag 都重置待选列表 1..22；无参调用（物品 326，L26797）只重置待选列表。
func rogue_restore(flag: bool = false) -> void:
	if flag:
		# Rogue.Effect[1..4] = 0：原版四个固定槽全部清零；base["Rogue效果"] 只保存非零项。
		base["Rogue效果"] = []
		base["RogueEffectSlots"] = [0, 0, 0, 0]
		base["RogueCount"] = 1
	var pool: Array = []
	for i in range(1, 23):
		pool.append(i)
	base["RogueList"] = pool

func bag_id_at(i: int) -> int:
	return int(base.get("物品%d" % i, -1))

func bag_count_at(i: int) -> int:
	return int(base.get("物品数量%d" % i, 0))

func set_bag_at(i: int, thingid: int, count: int) -> void:
	base["物品%d" % i] = thingid
	base["物品数量%d" % i] = count

## 背包中该物品的格号（1 基），没有返回 -1（src: instruct_18 / GetItemNum 的扫描口径）
func bag_slot_of(thingid: int) -> int:
	for i in range(1, MY_THING_NUM + 1):
		if bag_id_at(i) == thingid:
			return i
	return -1

func first_empty_bag_slot() -> int:
	for i in range(1, MY_THING_NUM + 1):
		if bag_id_at(i) < 0:
			return i
	return -1

func has_item(thingid: int) -> bool:
	return bag_slot_of(thingid) > 0

## 进入条件读取（src: instruct_39 / instruct_54 / BaiShi）；该字段也可被事件体直接赋值改写
func scene_enter_cond(sceneid: int) -> int:
	var s: Dictionary = scenes.get(sceneid, {})
	return int(s.get("进入条件", 0))

func set_scene_enter_cond(sceneid: int, value: int) -> void:
	if not scenes.has(sceneid):
		scenes[sceneid] = {}
	scenes[sceneid]["进入条件"] = value

## 原版 CanEnterScene(x, y)（src: dream_v2.lua:6544-6581）：
##   按场景 id 升序扫描：命中该格的场景，进入条件 0 → 返回场景 id（可进）；
##   1 → 立即返回 -1（挡住同格后续场景）；其它值（2）→ 继续看下一个场景；
##   无命中返回 -1。原版调用方（CanMove / 主循环）把 >=0 当作可切场景、-1 当作不能进。
func can_enter_scene_at(x: int, y: int) -> int:
	var ids: Variant = _scene_entrances.get(Vector2i(x, y), [])
	if not (ids is Array):
		return -1
	for sid in ids:
		var e := scene_enter_cond(int(sid))
		if e == 0:
			return int(sid)
		if e == 1:
			return -1
	return -1

## 返回某主地图格上登记的全部场景 id（按 id 升序，不论进入条件），供探索层提示未解锁地点。
func entrance_scenes_at(x: int, y: int) -> Array:
	var ids: Variant = _scene_entrances.get(Vector2i(x, y), [])
	return (ids as Array).duplicate() if ids is Array else []

## 原版 BaiShi()（src: dream_v2.lua:5054-5080，拜师事件末尾调用）：
## 重置场景进入条件：0..83=0、92..107=0；之后 4,5,7,10,14,15,25,67,72,85,104 置 1；
## 110,112,118,121,124,128,129,130 置 0。调用方：事件 701/722/729/737/9901（见 EventGameplay）。
func apply_bai_shi() -> void:
	if scenes.is_empty():
		_bind_scenes()
	for i in range(0, 84):
		set_scene_enter_cond(i, 0)
	for i in range(92, 108):
		set_scene_enter_cond(i, 0)
	for i in [4, 5, 7, 10, 14, 15, 25, 67, 72, 85, 104]:
		set_scene_enter_cond(i, 1)
	for i in [110, 112, 118, 121, 124, 128, 129, 130]:
		set_scene_enter_cond(i, 0)

# ---------------------------------------------------------------- 自检信息

## 该字段是否需要追踪（武功3 / 携带物品2 这类带序号的按前缀匹配）
func _tracked(key: String) -> bool:
	if TRACKED_FIELDS.has(key):
		return true
	for head in TRACKED_PREFIXES:
		if key.begins_with(head):
			var tail := key.substr(head.length())
			if tail.is_valid_int():
				return true
	return false

## 已绑定的数据来源；供 UI 明确「哪些能算」
func bound_sources() -> Array[String]:
	var out: Array[String] = []
	out.append_array(_bound)
	if things.is_empty():
		out.append("items.json 未加载：物品名回退为 物品#id")
	return out

## 仍缺的来源 / 字段；供 UI 与报告如实呈现（不静默）
func missing_sources() -> Array[String]:
	var out: Array[String] = []
	out.append_array(_missing)
	out.append("对白正文表 CC.TDX / CC.TRP：talk 节点自带解码文本，按 talkid 取正文的 instruct_1 / 51 仍无表")
	out.append("人物 品德 / 声望 / 自愈能力 / 受伤程度 / 中毒程度 / 抗毒 / 用毒：已由 roles.json 的 jy（中文键全字段）提供；自愈能力在结构表里仍无对应键")
	out.append("技巧（12 项）与 阈值：已按 field_maps.json 的 listing_name 逐项绑定（idx42..53 / idx128..130）")
	out.append("携带物品1..4 / 修炼物品 / 优先使用 / 主运内功 / 主运轻功：基表没有，缺表或运行期才有")
	out.append("队伍（队伍1..15）：Base[0..41] 语义未定，需地图层写入当前队伍")
	out.append("战场 / 敌人表（instruct_6 / WarMain）")
	out.append("商店场景表 CC.ShopScene（instruct_65）")
	if not _unbound_reads.is_empty():
		var parts: Array[String] = []
		for k in _unbound_reads.keys():
			parts.append("%s×%d" % [str(k), int(_unbound_reads[k])])
		out.append("本次执行实际读到的未接线字段：" + "、".join(parts))
	return out

## 接线备注：哪些是推测映射（不掩饰不确定性）
func binding_notes() -> Array[String]:
	var out: Array[String] = []
	out.append("主角来源：%s（personid==0 的写操作镜像到 Game.state）" % (_hero_source if not _hero_source.is_empty() else "无"))
	out.append("攻防轻 顺序已由结构表证实：idx39=攻击力 / idx40=轻功 / idx41=防御力（旧文档的「攻/防/轻」为推测，已纠正）")
	out.append_array(_notes)
	return out

## 原版 CC 常量表（Dream.ini 展开值）：借 ContentDB 已解析的 _config_items（只读引用）
## 未命中的键由表达式层显式判为「无法求值」，不回落 0。
func config_values() -> Dictionary:
	if not _config_items.is_empty():
		return _config_items
	var db := _content_db()
	if db != null:
		var raw: Variant = db.get("_config_items")
		if raw is Dictionary:
			_config_items = raw
	return _config_items

## 接线规模概览（报告 / 面板用）
func data_report() -> Dictionary:
	return {
		"persons": persons.size(),
		"things": things.size(),
		"scenes": scenes.size(),
		"bag_slots": _bag_slots,
		"gold": gold,
		"hero_source": _hero_source,
		"unbound_fields": _unbound_reads.size(),
	}

# ---------------------------------------------------------------- 存档序列化

## 导出完整事件运行时状态（供 SaveSystem 持久化，确保长流程事件推进、背包、队伍、
## 场景进入条件与 D/S 表改写读档后原样恢复）。
func to_save_dict() -> Dictionary:
	var persons_out: Dictionary = {}
	for k in persons.keys():
		persons_out[str(k)] = (persons[k] as Dictionary).duplicate(true)
	var things_out: Dictionary = {}
	for k in things.keys():
		var t: Variant = things[k]
		if t is Dictionary:
			things_out[str(k)] = (t as Dictionary).duplicate(true)
	var scenes_out: Dictionary = {}
	for k in scenes.keys():
		var s: Variant = scenes[k]
		if s is Dictionary:
			scenes_out[str(k)] = (s as Dictionary).duplicate(true)
	var wugongs_out: Dictionary = {}
	for k in wugongs.keys():
		var w: Variant = wugongs[k]
		if w is Dictionary:
			wugongs_out[str(k)] = (w as Dictionary).duplicate(true)
	var slots_out: Dictionary = {}
	for sid in _slots.keys():
		var scene_tbl: Dictionary = _slots[sid]
		var st_out: Dictionary = {}
		for slot_idx in scene_tbl.keys():
			var rec: Dictionary = scene_tbl[slot_idx]
			var r_out: Dictionary = {}
			for fk in rec.keys():
				r_out[str(fk)] = rec[fk]
			st_out[str(slot_idx)] = r_out
		slots_out[str(sid)] = st_out
	var bound_out: Array = []
	for sid in _slot_bound.keys():
		bound_out.append(int(sid))
	var grids_out: Dictionary = {}
	for sid in _grids.keys():
		grids_out[str(sid)] = (_grids[sid] as Dictionary).duplicate(true)
	return {
		"npc_defaults_applied": _npc_defaults_applied,
		"cur_scene": cur_scene,
		"cur_event": cur_event,
		"scene_x": scene_x,
		"scene_y": scene_y,
		"my_pic": my_pic,
		"darkness": darkness,
		"restart": restart,
		"status": status,
		"mmap_music": mmap_music,
		"gold": gold,
		"current_thing": current_thing,
		"base": base.duplicate(true),
		"persons": persons_out,
		"things": things_out,
		"scenes": scenes_out,
		"wugongs": wugongs_out,
		"slots": slots_out,
		"slot_bound": bound_out,
		"grids": grids_out,
		"cc_vars": cc_vars.duplicate(true),
		# src: 16028-16105 / 63203：JY.Shop 库存随存档保存（工程内由 EventContext meta 承载）。
		"shop_stock": (get_meta("_shop_stock", {}) as Dictionary).duplicate(true),
	}

## 从存档字典恢复完整事件运行时状态（JSON 的字符串键全部还原为 int 键）。
func from_save_dict(d: Dictionary) -> void:
	if d.is_empty():
		return
	_npc_defaults_applied = bool(d.get("npc_defaults_applied", false))
	cur_scene = int(d.get("cur_scene", cur_scene))
	cur_event = int(d.get("cur_event", cur_event))
	scene_x = int(d.get("scene_x", scene_x))
	scene_y = int(d.get("scene_y", scene_y))
	my_pic = float(d.get("my_pic", my_pic))
	darkness = int(d.get("darkness", darkness))
	restart = int(d.get("restart", restart))
	status = int(d.get("status", status))
	mmap_music = int(d.get("mmap_music", mmap_music))
	gold = int(d.get("gold", gold))
	current_thing = int(d.get("current_thing", current_thing))

	var b_in: Variant = d.get("base", null)
	if b_in is Dictionary:
		base = _normalize_int_values(b_in as Dictionary)
		if not (base.get("forge_list", null) is Array):
			var fl_fix: Array = [0, 0, 0, 0]
			for fi in range(1, 5):
				fl_fix[fi - 1] = get_s(88, 51, fi, 2)
			base["forge_list"] = fl_fix

	var p_in: Variant = d.get("persons", null)
	if p_in is Dictionary:
		persons.clear()
		for k in (p_in as Dictionary).keys():
			var v: Variant = (p_in as Dictionary)[k]
			if v is Dictionary:
				persons[int(str(k))] = _normalize_int_values(v as Dictionary)

	var t_in: Variant = d.get("things", null)
	if t_in is Dictionary:
		for k in (t_in as Dictionary).keys():
			var v: Variant = (t_in as Dictionary)[k]
			if v is Dictionary:
				things[int(str(k))] = _normalize_int_values(v as Dictionary)

	var s_in: Variant = d.get("scenes", null)
	if s_in is Dictionary:
		for k in (s_in as Dictionary).keys():
			var v: Variant = (s_in as Dictionary)[k]
			if v is Dictionary:
				scenes[int(str(k))] = _normalize_int_values(v as Dictionary)

	var w_in: Variant = d.get("wugongs", null)
	if w_in is Dictionary:
		for k in (w_in as Dictionary).keys():
			var v: Variant = (w_in as Dictionary)[k]
			if v is Dictionary:
				wugongs[int(str(k))] = _normalize_int_values(v as Dictionary)

	var sl_in: Variant = d.get("slots", null)
	if sl_in is Dictionary:
		_slots.clear()
		for sid_s in (sl_in as Dictionary).keys():
			var st_raw: Variant = (sl_in as Dictionary)[sid_s]
			if not (st_raw is Dictionary):
				continue
			var st_int: Dictionary = {}
			for slot_s in (st_raw as Dictionary).keys():
				var rec_raw: Variant = (st_raw as Dictionary)[slot_s]
				if not (rec_raw is Dictionary):
					continue
				var rec_int: Dictionary = {}
				for fk_s in (rec_raw as Dictionary).keys():
					rec_int[int(str(fk_s))] = int((rec_raw as Dictionary)[fk_s])
				st_int[int(str(slot_s))] = rec_int
			_slots[int(str(sid_s))] = st_int

	var sb_in: Variant = d.get("slot_bound", null)
	if sb_in is Array:
		_slot_bound.clear()
		for sid_v in (sb_in as Array):
			_slot_bound[int(sid_v)] = true

	var g_in: Variant = d.get("grids", null)
	if g_in is Dictionary:
		_grids.clear()
		for sid_s in (g_in as Dictionary).keys():
			var gr_raw: Variant = (g_in as Dictionary)[sid_s]
			if gr_raw is Dictionary:
				_grids[int(str(sid_s))] = _normalize_int_values(gr_raw as Dictionary)

	var cc_in: Variant = d.get("cc_vars", null)
	if cc_in is Dictionary:
		cc_vars = _normalize_int_values(cc_in as Dictionary)
	# src: dream_v2_zh.lua:16657：LoadRecord 把 CC.WarArg1 归零。
	cc_vars["WarArg1"] = 0
	auto_save_flag = 0
	var ss_in: Variant = d.get("shop_stock", null)
	if ss_in is Dictionary:
		set_meta("_shop_stock", _normalize_int_values(ss_in as Dictionary))
	else:
		# 旧档不含 shop_stock 时清空上一局残留库存，避免串档。
		set_meta("_shop_stock", {})

	slots_version += 1

## JSON 反序列化会把整数读成 float；把整数值的 float 归一为 int，保留字符串与非整数。
func _normalize_int_values(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in src.keys():
		var v: Variant = src[k]
		if v is float and is_equal_approx(v, roundf(v)):
			out[k] = int(roundf(v))
		elif v is Dictionary:
			out[k] = _normalize_int_values(v as Dictionary)
		elif v is Array:
			var arr: Array = []
			for el in (v as Array):
				if el is float and is_equal_approx(el, roundf(el)):
					arr.append(int(roundf(el)))
				else:
					arr.append(el)
			out[k] = arr
		else:
			out[k] = v
	return out

# ---------------------------------------------------------------- Game 兜底

## 取 ContentDB autoload（不直接写 `ContentDB` 标识符：--script / --check-only 阶段 autoload 未注册）
func _content_db() -> Node:
	if _db_cache != null and is_instance_valid(_db_cache):
		return _db_cache
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		_db_cache = (loop as SceneTree).root.get_node_or_null("ContentDB")
	return _db_cache

## 取 main.gd 的 Game 节点（不直接写 `Game` 标识符，便于 --check-only 自检）
func _game_node() -> Node:
	if _game_cache != null and is_instance_valid(_game_cache):
		return _game_cache
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		_game_cache = (loop as SceneTree).root.get_node_or_null("Game")
	return _game_cache

func _game_state() -> GameState:
	var node := _game_node()
	if node == null:
		return null
	return node.get("state") as GameState
