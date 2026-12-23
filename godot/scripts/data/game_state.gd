## 角色/队伍状态数据（里程碑一：结构化占位数据）
## 设计目标：后续接入真实数据时，只需从存档/剧情模块构造 dict 调用 from_dict()，
## UI 与战斗逻辑不再改动；真实资产图标走 AssetLoader.resolve("items/thing/<id>.png")。
class_name GameState
extends RefCounted

var name: String = "陆离"
var title: String = "逍遥派 · 传人"
## 性别标签（存档主角原值「男」；「开局 · 创建人物」会改写）
var sex_label: String = "男"
var level: int = 34

var hp: int = 4280
var hp_max: int = 5200
var mp: int = 3140
var mp_max: int = 4900
var exp: int = 18420
var exp_max: int = 26000

var attack: int = 508
var defense: int = 442
var agility: int = 526
var inner: int = 999

## 扩展属性：显示名 -> 数值
var attrs: Dictionary = {
	"攻击": 508, "防御": 442, "轻功": 526, "内力": 999,
	"悟性": 92, "资质": 88, "拳掌功夫": 66, "指法": 41, "剑法": 83,
	"刀法": 12, "特殊兵器": 20, "罡气": 35, "仁心": 58, "医术": 30,
	"毒术": 8, "暗器": 44,
}

## 状态/抗性：显示名 -> 比例(0..1) 或文本
var status_resist: Array = [
	{"name": "中毒", "value": 0.0, "text": "无"},
	{"name": "内伤", "value": 0.18, "text": "18%"},
	{"name": "封穴", "value": 0.0, "text": "无"},
	{"name": "集气速度", "value": 0.71, "text": "71"},
	{"name": "闪避", "value": 0.24, "text": "24%"},
	{"name": "暴击", "value": 0.36, "text": "36%"},
	{"name": "连击", "value": 0.15, "text": "15%"},
	{"name": "吸血", "value": 0.0, "text": "无"},
]

## 已装备：{slot, name, desc, icon}
var equip: Array = [
	{"slot": "武器", "name": "紫薇软剑", "desc": "攻击 +120", "icon": ""},
	{"slot": "护甲", "name": "软猬甲", "desc": "防御 +85", "icon": ""},
	{"slot": "饰品", "name": "玉壶春", "desc": "内力 +200", "icon": ""},
	{"slot": "鞋靴", "name": "犀皮靴", "desc": "轻功 +20", "icon": ""},
	{"slot": "头盔", "name": "黄金锁子盔", "desc": "防御 +40", "icon": ""},
	{"slot": "秘籍", "name": "未装备", "desc": "拖入或双击装备", "icon": ""},
]

## 行囊物品：{id, name, kind, count, desc, stat:[...], icon}
var items: Array = [
	{"id": "t1", "name": "九转金丹", "kind": "药品 · 恢复", "count": 2,
		"desc": "道家至宝，服之可起死回生。重伤濒死时使用，全队气血全满。",
		"stat": ["气血 +100%", "清除内伤", "冷却 3 回合"], "icon": ""},
	{"id": "t5", "name": "小还丹", "kind": "药品 · 恢复", "count": 6,
		"desc": "少林秘制丹药，培元固本。", "stat": ["气血 +800", "内力 +300"], "icon": ""},
	{"id": "t9", "name": "金创药", "kind": "药品 · 恢复", "count": 9,
		"desc": "江湖常备外伤药，止血生肌。", "stat": ["气血 +400"], "icon": ""},
	{"id": "t39", "name": "紫薇软剑", "kind": "装备 · 武器 · 剑", "count": 1,
		"desc": "剑身泛着幽幽紫光，独孤求败少年时所使。", "stat": ["攻击 +120", "剑法 +25", "暴击率 +8%"], "icon": ""},
	{"id": "t36", "name": "青锋剑", "kind": "装备 · 武器 · 剑", "count": 1,
		"desc": "青光凛冽的寻常长剑。", "stat": ["攻击 +86", "剑法 +10"], "icon": ""},
	{"id": "t58", "name": "软猬甲", "kind": "装备 · 护甲", "count": 1,
		"desc": "黄蓉所织，刀剑难伤，反伤来敌。", "stat": ["防御 +85", "反伤 15%"], "icon": ""},
	{"id": "t64", "name": "北冥神功", "kind": "秘籍 · 内功", "count": 1,
		"desc": "百川汇海，吸人内力化为己用。", "stat": ["需 悟性 80", "内力上限 +300"], "icon": ""},
]

## 所习武功：{id, name, kind, level, power, desc, icon}
var skills: Array = [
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

## 从字典回填（存档/真实数据入口）
func from_dict(d: Dictionary) -> void:
	name = d.get("name", name)
	title = d.get("title", title)
	sex_label = str(d.get("sex_label", sex_label))
	level = int(d.get("level", level))
	hp = int(d.get("hp", hp)); hp_max = int(d.get("hp_max", hp_max))
	mp = int(d.get("mp", mp)); mp_max = int(d.get("mp_max", mp_max))
	exp = int(d.get("exp", exp)); exp_max = int(d.get("exp_max", exp_max))
	attack = int(d.get("attack", attack)); defense = int(d.get("defense", defense))
	agility = int(d.get("agility", agility)); inner = int(d.get("inner", inner))
	if d.has("attrs"): attrs = d["attrs"]
	if d.has("status_resist"): status_resist = d["status_resist"]
	if d.has("equip"): equip = d["equip"]
	if d.has("items"): items = d["items"]
	if d.has("skills"): skills = d["skills"]

## 导出为可序列化字典（存档入口）
func to_dict() -> Dictionary:
	return {
		"name": name, "title": title, "sex_label": sex_label, "level": level,
		"hp": hp, "hp_max": hp_max, "mp": mp, "mp_max": mp_max,
		"exp": exp, "exp_max": exp_max,
		"attack": attack, "defense": defense, "agility": agility, "inner": inner,
		"attrs": attrs, "status_resist": status_resist,
		"equip": equip, "items": items, "skills": skills,
	}

## 尝试加载 res://assets/data/player.json；缺失返回内置占位
static func load_default() -> GameState:
	var state := GameState.new()
	var rel := "data/player.json"
	var path := AssetLoader.resolve(rel)
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			state.from_dict(parsed)
	return state
