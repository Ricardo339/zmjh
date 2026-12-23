## 肉鸽模式核心规则引擎（对齐原版 dream_v2_zh.lua:51958-52026 / 53888-54250 / 62869-62970 / 162845-162870）。
##
## 全部运行状态直接挂载在 EventContext.base 下（自动随 SaveSystem 存档往返持久化）：
##   · base["模式"]            : 0 普通 / 1 单通 / 2 娱乐（肉鸽） / 3 娱单（单通+肉鸽）
##   · base["BossRush"]        : 0 正常 / 1 黄粱惊梦八连战
##   · base["RogueEffectSlots"]: 长度 4 的固定槽位数组 [e1, e2, e3, e4]（0=空槽）
##   · base["Rogue效果"]       : 压缩后的非零生效词条 ID 数组（供 battle_rules.gd 高效查询）
##   · base["RogueList"]       : 剩余未抽卡池（初始 1..22，共 22 张；抽满 10 次后重置为 1..22）
##   · base["RogueCount"]      : 当前循环写入槽指针（1..slot_limit）
##   · base["RogueWeather"]    : 当前随机天气（0..10；-1=无天气）
class_name RogueSystem
extends RefCounted

const POOL_SIZE := 22
const RESET_AFTER_PICKS := 10
const SPECIAL_CARD_ID := 22

## 原版 CC.CaveList（dream_v2_zh.lua:58366-58370）：洞窟/室内场景不触发天气
const CAVE_LIST: Array[int] = [
	7, 10, 13, 14, 18, 41, 42, 46,
	65, 66, 67, 72, 74, 79, 82, 83,
	84, 85, 101, 113, 117, 125,
]

## 原版 GetWeatherDescription（dream_v2_zh.lua:51966-51968）
const WEATHER_NAMES := {
	0: "晴",
	1: "雨",
	2: "雪",
	3: "风",
	4: "雷",
	5: "雨雪",
	6: "风雨",
	7: "雷雨",
	8: "风雪",
	9: "雷雪",
	10: "风雷",
}

const WEATHER_HINTS := {
	0: "晴天：灼烧系武学联动增强",
	1: "雨天：水/雨系武学联动，内伤恢复耗内",
	2: "雪天：冰封系武学联动增强",
	3: "风天：风系武学联动，灼烧消退加倍",
	4: "雷天：雷系武学联动，封穴恢复+1",
	5: "雨雪：雨+雪双重天候联动，暴伤+5%",
	6: "风雨：风+雨双重天候联动",
	7: "雷雨：雷+雨双重天候联动",
	8: "风雪：风+雪双重天候联动",
	9: "雷雪：雷+雪双重天候联动",
	10: "风雷：风+雷双重天候联动",
}

## 全部 22 张肉鸽卡牌定义（对齐 CC.RogueName / CC.RogueColor / CC.RogueIntro，L62884-62970）
## tier: "gold"=强力增益（金），"normal"=双刃/特色（紫/青），"curse"=负面挑战（绿/朱）
const CARDS := {
	1: {
		"name": "披坚执锐", "tier": "normal",
		"pros": ["伤害、减伤提升 8%，集气速度提升 3 点"],
		"cons": [],
	},
	2: {
		"name": "怒如山火", "tier": "normal",
		"pros": ["伤害提升 10%，每时序怒气增加 1 点"],
		"cons": ["10% 几率无法命中目标"],
	},
	3: {
		"name": "势如破竹", "tier": "normal",
		"pros": ["伤害、气攻提升 20%"],
		"cons": ["受击承受伤害提升 10%"],
	},
	4: {
		"name": "镇如五岳", "tier": "normal",
		"pros": ["减伤、气防提升 20%"],
		"cons": ["集气速度减少 6 点"],
	},
	5: {
		"name": "固若金汤", "tier": "normal",
		"pros": ["免疫普通破绽，受击时 10% 概率产生绝对气防"],
		"cons": ["重大破绽时承受伤害提升 20%"],
	},
	6: {
		"name": "术精岐黄", "tier": "normal",
		"pros": ["药物回复量提升 30%，时序解封穴增加 1 点"],
		"cons": ["药罐子后伤害、减伤降低 20%"],
	},
	7: {
		"name": "天残地缺", "tier": "curse",
		"pros": ["免疫刺目和音波类附带特效"],
		"cons": ["初始集气和行动后回气减少 100 点"],
	},
	8: {
		"name": "极焰寒冰", "tier": "normal",
		"pros": ["时序恢复 1 点灼烧，攻击附带强制 10 点冰封", "雪天冰封系武功伤害提升 10%"],
		"cons": ["灼烧武功无法产生对应特效"],
	},
	9: {
		"name": "焚世冰心", "tier": "normal",
		"pros": ["时序恢复 2 点冰封，攻击附带强制 5 点灼烧", "晴天灼烧系武功伤害提升 10%"],
		"cons": ["冰封武功无法产生对应特效"],
	},
	10: {
		"name": "触手可及", "tier": "normal",
		"pros": ["攻击范围提升 1 格"],
		"cons": [],
	},
	11: {
		"name": "身轻如燕", "tier": "gold",
		"pros": ["集气速度提升 5 点、集气上限提升 10 点，行动后回气 100 点"],
		"cons": [],
	},
	12: {
		"name": "天人化生", "tier": "gold",
		"pros": ["行动后回复 60 生命、150 内力、5 体力", "10% 几率闪避对方攻击"],
		"cons": [],
	},
	13: {
		"name": "踏雪寻梅", "tier": "gold",
		"pros": ["连击率提升 20%，10% 几率强制命中破绽"],
		"cons": [],
	},
	14: {
		"name": "天外飞仙", "tier": "gold",
		"pros": ["暴击率提升 40%，暴击伤害额外提升 15%（高优先级）"],
		"cons": [],
	},
	15: {
		"name": "女神庇佑", "tier": "gold",
		"pros": ["神照复活无需主运即享主运加成，特效判定提升 10%（含风雷火）"],
		"cons": [],
	},
	16: {
		"name": "厄运缠身", "tier": "curse",
		"pros": [],
		"cons": ["10% 几率无法命中目标", "10% 几率内功护体失效"],
	},
	17: {
		"name": "淤筋滞脉", "tier": "curse",
		"pros": [],
		"cons": ["攻击伤害、气攻降低 20%"],
	},
	18: {
		"name": "气淤弱体", "tier": "curse",
		"pros": [],
		"cons": ["所受伤害、气攻增加 20%"],
	},
	19: {
		"name": "如俎随行", "tier": "curse",
		"pros": [],
		"cons": ["集气降低 5 点，集气上限降低 10 点"],
	},
	20: {
		"name": "阎王索命", "tier": "curse",
		"pros": [],
		"cons": ["被攻击无法复活，特效判定降低 10%"],
	},
	21: {
		"name": "刺络攻邪", "tier": "gold",
		"pros": ["时序回复 1 中毒、每 3 时序回复 1 内伤", "存在中毒或内伤时，流血状态加速恢复"],
		"cons": ["时序增毒型角色解毒会变为加深中毒"],
	},
	22: {
		"name": "气定神闲", "tier": "gold",
		"pros": ["敌我双方气防提升 30%", "攻破敌方气防后，敌方怒气不涨"],
		"cons": [],
	},
}

static func is_rogue_mode(base: Dictionary) -> bool:
	return int(base.get("模式", 0)) >= 2 or int(base.get("BossRush", 0)) != 0

static func is_entertainment_mode(base: Dictionary) -> bool:
	return int(base.get("模式", 0)) >= 2 and int(base.get("BossRush", 0)) == 0

static func card_info(card_id: int) -> Dictionary:
	return CARDS.get(card_id, {"name": "词条#%d" % card_id, "tier": "normal", "pros": [], "cons": []})

static func card_name(card_id: int) -> String:
	return String(card_info(card_id).get("name", "词条#%d" % card_id))

static func card_tooltip(card_id: int) -> String:
	var info := card_info(card_id)
	var parts: Array[String] = ["【%s】" % String(info.get("name", ""))]
	for p in info.get("pros", []):
		parts.append("＋ " + String(p))
	for c in info.get("cons", []):
		parts.append("－ " + String(c))
	return "\n".join(parts)

static func card_art_rel(card_id: int, selected: bool = false) -> String:
	var idx := (850 if selected else 800) + clampi(card_id, 1, POOL_SIZE)
	return "portraits/head/%d.png" % idx

static func weather_name(w: int) -> String:
	return String(WEATHER_NAMES.get(w, ""))

static func weather_hint(w: int) -> String:
	return String(WEATHER_HINTS.get(w, ""))

## 原版 IsWeatherActive(checkType)：1=晴 2=雨 3=雪 4=风 5=雷（dream_v2_zh.lua:51987-52008）
static func is_weather_type(w: int, check_type: int) -> bool:
	if w < 0 or w > 10:
		return false
	match check_type:
		1: return w == 0
		2: return w in [1, 5, 6, 7]
		3: return w in [2, 5, 8, 9]
		4: return w in [3, 6, 8, 10]
		5: return w in [4, 7, 9, 10]
	return false

## 原版 SetWeather（dream_v2_zh.lua:51958-51965）：1..140 权重抽取 0..10
static func roll_weather(rng: RandomNumberGenerator = null) -> int:
	var r: int = rng.randi_range(1, 140) if rng != null else randi_range(1, 140)
	if r <= 40: return 0
	if r <= 50: return 1
	if r <= 60: return 2
	if r <= 70: return 3
	if r <= 80: return 4
	if r <= 90: return 5
	if r <= 100: return 6
	if r <= 110: return 7
	if r <= 120: return 8
	if r <= 130: return 9
	return 10

## 检查当前场景/战场是否生效天气（原版 CheckWeatherOn，L51969-51986）
## status: 2=大地图, 4=子地图, 5=战斗
static func active_weather(base: Dictionary, status: int, scene_or_field_id: int = -1) -> int:
	if not is_rogue_mode(base):
		return -1
	var w: int = int(base.get("RogueWeather", -1))
	if w < 0 or w > 10:
		return -1
	if status == 2:
		return w
	if scene_or_field_id >= 0 and scene_or_field_id in CAVE_LIST:
		return -1
	return w

## 初始化 / 补齐肉鸽运行字段（不破坏既有存档内容）
static func ensure_initialized(ctx: EventContext, roll_if_missing_weather: bool = true) -> void:
	if ctx == null:
		return
	var base: Dictionary = ctx.base
	if not base.has("RogueList") or not (base["RogueList"] is Array) or (base["RogueList"] as Array).is_empty():
		var pool: Array = []
		for i in range(1, POOL_SIZE + 1):
			pool.append(i)
		base["RogueList"] = pool
	if not base.has("RogueEffectSlots") or not (base["RogueEffectSlots"] is Array) or (base["RogueEffectSlots"] as Array).size() != 4:
		var slots: Array = [0, 0, 0, 0]
		var existing: Variant = base.get("Rogue效果", [])
		if existing is Array:
			for i in range(mini(4, (existing as Array).size())):
				slots[i] = int((existing as Array)[i])
		base["RogueEffectSlots"] = slots
	if not base.has("RogueCount") or int(base.get("RogueCount", 0)) < 1:
		base["RogueCount"] = 1
	if roll_if_missing_weather and is_rogue_mode(base) and int(base.get("RogueWeather", -1)) < 0:
		base["RogueWeather"] = roll_weather()
	sync_active_array(base)

## 重置全部效果槽与卡池（BossRush 开局 / 结束 / 新档）
static func reset_all(ctx: EventContext) -> void:
	if ctx == null:
		return
	ctx.rogue_restore(true)
	ctx.base["RogueEffectSlots"] = [0, 0, 0, 0]
	ctx.base["RogueCount"] = 1
	ctx.base["RogueWeather"] = roll_weather() if is_rogue_mode(ctx.base) else -1
	sync_active_array(ctx.base)

static func sync_active_array(base: Dictionary) -> Array[int]:
	var out: Array[int] = []
	var slots_v: Variant = base.get("RogueEffectSlots", [])
	if slots_v is Array:
		for v in (slots_v as Array):
			var id := int(v)
			if id > 0 and not out.has(id):
				out.append(id)
	else:
		var old_v: Variant = base.get("Rogue效果", [])
		if old_v is Array:
			for v in (old_v as Array):
				var id := int(v)
				if id > 0 and not out.has(id):
					out.append(id)
	base["Rogue效果"] = out
	return out

static func active_effects(base: Dictionary) -> Array[int]:
	var out: Array[int] = []
	var v: Variant = base.get("Rogue效果", [])
	if v is Array:
		for item in (v as Array):
			var id := int(item)
			if id > 0 and not out.has(id):
				out.append(id)
	return out

## 原版槽位上限：正常娱乐按 天书数量/7 得 1..3 槽；一梦按 天书数量/5 得 1..4 槽；BossRush 固定 3 槽
static func slot_limit(base: Dictionary) -> int:
	if int(base.get("BossRush", 0)) != 0:
		return 3
	var is_ym: bool = int(base.get("一梦", 0)) == 1
	var step: int = 5 if is_ym else 7
	var cap: int = 4 if is_ym else 3
	var books: int = int(base.get("天书数量", 0))
	return clampi(1 + int(books / step), 1, cap)

## 原版 ShuffleWithRules（dream_v2_zh.lua:54008-54041）：
## 前 4 轮（非一梦）把 22 号「气定神闲」放到牌堆末尾，之后完全随机洗牌。
static func shuffle_with_rules(current_list: Array, is_yimeng: bool = false, rng: RandomNumberGenerator = null) -> Array[int]:
	var round_count: int = POOL_SIZE - current_list.size() + 1
	var arr: Array[int] = []
	var has_special := false
	for v in current_list:
		var cid := int(v)
		if cid == SPECIAL_CARD_ID:
			has_special = true
		elif cid >= 1 and cid <= POOL_SIZE:
			arr.append(cid)
	for i in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i) if rng != null else randi_range(0, i)
		var tmp := arr[j]
		arr[j] = arr[i]
		arr[i] = tmp
	if has_special:
		var insert_pos: int
		if round_count <= 4 and not is_yimeng:
			insert_pos = arr.size()
		else:
			insert_pos = rng.randi_range(0, arr.size()) if rng != null else randi_range(0, arr.size())
		arr.insert(insert_pos, SPECIAL_CARD_ID)
	return arr

## 原版 RogueSelection 抽牌数概率：70% 三选一 / 20% 二选一 / 10% 单选（L54044-54075）
static func draw_choices(base: Dictionary, rng: RandomNumberGenerator = null) -> Array[int]:
	var pool_v: Variant = base.get("RogueList", [])
	var pool: Array = pool_v if pool_v is Array and not (pool_v as Array).is_empty() else range(1, POOL_SIZE + 1)
	var shuffled: Array[int] = shuffle_with_rules(pool, int(base.get("一梦", 0)) == 1, rng)
	var roll: int = rng.randi_range(1, 100) if rng != null else randi_range(1, 100)
	var count: int = 3 if roll < 71 else (2 if roll < 91 else 1)
	count = mini(count, shuffled.size())
	var out: Array[int] = []
	for i in count:
		out.append(shuffled[i])
	return out

## 落盘一次战后肉鸽选择（L162847-162868 & L54209-54218）
## 返回 {picked_id, slot_index, slot_limit, replaced_id, reset_triggered, weather, remaining_to_save}
static func apply_pick(ctx: EventContext, picked_id: int, rng: RandomNumberGenerator = null) -> Dictionary:
	ensure_initialized(ctx, false)
	var base: Dictionary = ctx.base
	var limit: int = slot_limit(base)
	var slots: Array = base["RogueEffectSlots"]
	# 原版：先检查当前槽位，若存在空槽先填第一个空槽，否则 RogueCount+1 循环覆盖 1..limit
	var target_slot: int = -1
	for i in range(limit):
		if int(slots[i]) == 0:
			target_slot = i + 1
			break
	if target_slot < 0:
		var next_cnt: int = int(base.get("RogueCount", 1)) + 1
		if next_cnt > limit:
			next_cnt = 1
		target_slot = next_cnt
	base["RogueCount"] = target_slot
	var replaced_id: int = int(slots[target_slot - 1])
	slots[target_slot - 1] = picked_id
	base["RogueEffectSlots"] = slots
	sync_active_array(base)

	# 从待选池移除已选卡牌；满 10 次后触发 RogueRestore()（只重置待选池，保留生效词条与计数）
	var pool: Array = base["RogueList"]
	var idx := pool.find(picked_id)
	if idx >= 0:
		pool.remove_at(idx)
	var reset_triggered := false
	if pool.size() <= POOL_SIZE - RESET_AFTER_PICKS:
		ctx.rogue_restore(false)
		reset_triggered = true
	else:
		base["RogueList"] = pool

	# 战后同步切换下一战随机天气（L162847 SetWeather()）
	var new_weather := roll_weather(rng)
	base["RogueWeather"] = new_weather

	return {
		"picked_id": picked_id,
		"slot_index": target_slot,
		"slot_limit": limit,
		"replaced_id": replaced_id,
		"reset_triggered": reset_triggered,
		"weather": new_weather,
		"remaining_to_save": picks_until_save(base),
	}

## 娱乐 / 娱单存档门禁：仅当待选池为满池（22 张，即开局 / 刚满 10 战重置 / 刚用「如梦令」）时可手动存档
static func can_manual_save(base: Dictionary) -> bool:
	if int(base.get("模式", 0)) < 2:
		return true
	if int(base.get("BossRush", 0)) != 0:
		return false
	if not base.has("RogueList"):
		return true
	var pool_v: Variant = base.get("RogueList", [])
	return (pool_v is Array) and (pool_v as Array).size() >= POOL_SIZE

## 距离下一次 10 战肉鸽重置（可存档窗口）还需多少场胜利；0 表示当前可直接存档
static func picks_until_save(base: Dictionary) -> int:
	if can_manual_save(base):
		return 0
	var pool_v: Variant = base.get("RogueList", [])
	if not (pool_v is Array):
		return 0
	return maxi(0, (pool_v as Array).size() - (POOL_SIZE - RESET_AFTER_PICKS))

## 娱乐/娱单新档初始发放「如梦令」（物品 326）：难三以上开局自动获得（难度 - 2）枚（src: L1371-1377）
static func grant_new_game_rumengling(ctx: EventContext) -> int:
	if ctx == null:
		return 0
	var mode: int = int(ctx.base.get("模式", 0))
	var diff: int = int(ctx.base.get("难度", 1))
	if mode <= 1 or diff <= 2:
		return 0
	var zhd: int = diff - 2
	ctx.set_s(88, 7, 27, 2, -zhd)
	# 按 EventContext 背包槽位写入 326
	var slot: int = ctx.bag_slot_of(326)
	if slot > 0:
		ctx.set_bag_at(slot, 326, ctx.bag_count_at(slot) + zhd)
	else:
		var empty_slot: int = ctx.first_empty_bag_slot()
		if empty_slot > 0:
			ctx.set_bag_at(empty_slot, 326, zhd)
	return zhd
