## 战斗场景（规格 `docs/逻辑规格-战斗.md` §11.1 P1/P2，本轮推进：真实战场图层 + AI 底图、立绘取图口径、
## ATB 时序条 + 行动菜单、原版 eft 演出序列、skills.json 十级威力/内力表）。
## 未证实的系数（ATB 速率、伤害权重、攻防轻顺序、战场 bin 映射）一律在文档 §12 标注 TODO_USER，不写死。
extends Node2D

const CELL_W := 36.0
const CELL_H := 18.0
const BS := 2.0                        # 64×64 战场统一等距渲染倍率（地图与人物 1:1 同坐标系）
const WAR_SIZE := 64

## 战斗数值规则（原版 dream_v2.lua 静态抄录，逐条来源行号见 battle_rules.gd）
const Rules := preload("res://scripts/battle/battle_rules.gd")
const TalentDefense := preload("res://scripts/battle/battle_talent_defense.gd")
const Achievements := preload("res://scripts/data/achievements_system.gd")
const SpecialRules := preload("res://scripts/battle/battle_special_rules.gd")
const RogueSystemScript := preload("res://scripts/data/rogue_system.gd")
const FangyuanSystemScript := preload("res://scripts/data/fangyuan_system.gd")
const CheatSystemScript := preload("res://scripts/data/cheat_system.gd")
const FxMap := preload("res://scripts/battle/battle_fx_map.gd")
## 李沅芷战前布阵（163971–164026、165417–165469、168379–168478）。
class Preformation:
	extends RefCounted

	var members: Array[Dictionary] = []
	var origins: Array[Vector2i] = []
	var index := 0
	var tiles := 0

	static func radius(ctx: Variant, war_id: int) -> int:
		if ctx == null or war_id < 0 or war_id == 226 or int(ctx.base.get("NetBattle", 0)) == 1 or int(ctx.cc_vars.get("NetBattle", 0)) == 1:
			return 0
		# 原版战场 inteam(92) 不映射畅想角色 0；队伍成员无需实际出战。
		var in_party := false
		for slot in range(1, EventContext.TEAM_NUM + 1):
			if ctx.party_at(slot) == 92:
				in_party = true
				break
		if not in_party:
			return 0
		return 4 if war_id in [133, 134, 245, 300, 301, 302] else 2

	func begin(units: Array, radius_tiles: int) -> bool:
		members.clear()
		origins.clear()
		index = 0
		tiles = radius_tiles
		if tiles <= 0:
			return false
		for u in units:
			if u is Dictionary and u.get("team", "") == "ally" and bool(u.get("alive", false)):
				members.append(u)
				origins.append(u.cell)
		return not members.is_empty()

	func current() -> Dictionary:
		return members[index] if index < members.size() else {}

	## 固定布阵步数，不取人物身法。障碍/水地/其他人占格均不可通过；进入敌方邻格即停止继续扩展。
	func legal_cells(units: Array, map_size: int, blocked: Callable) -> Dictionary:
		var u := current()
		if u.is_empty():
			return {}
		var start: Vector2i = u.cell
		var occupied: Dictionary = {}
		for member in units:
			if member is Dictionary and bool(member.get("alive", false)):
				occupied[member.cell] = String(member.get("team", ""))
		var cells := {start: 0}
		var frontier: Array[Vector2i] = [start]
		while not frontier.is_empty():
			var cell: Vector2i = frontier.pop_front()
			var distance: int = int(cells[cell])
			if distance >= tiles:
				continue
			for direction in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
				var next: Vector2i = cell + direction
				if next.x < 0 or next.x >= map_size or next.y < 0 or next.y >= map_size:
					continue
				if (direction.x != 0 and (next.x <= 0 or next.x >= map_size - 1)) or (direction.y != 0 and (next.y <= 0 or next.y >= map_size - 1)):
					continue
				if cells.has(next) or occupied.has(next) or bool(blocked.call(next)):
					continue
				cells[next] = distance + 1
				var enemy_adjacent := false
				for neighbor in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]:
					if occupied.has(next + neighbor) and occupied[next + neighbor] != u.get("team", ""):
						enemy_adjacent = true
						break
				if not enemy_adjacent:
					frontier.append(next)
		return cells

	func place(cell: Vector2i, allowed: Dictionary) -> bool:
		var u := current()
		if u.is_empty() or not allowed.has(cell):
			return false
		u["cell"] = cell
		index += 1
		return true

	func cancel() -> void:
		for i in members.size():
			members[i]["cell"] = origins[i]
		index = members.size()
const TalentPopupScript := preload("res://scripts/ui/talent_detail_popup.gd")
const ReplaySystemScript := preload("res://scripts/data/replay_system.gd")
const ImpactStyle := preload("res://scripts/battle/battle_impact_style.gd")
const SoloCharge := preload("res://scripts/battle/battle_solo_charge.gd")
const FusionCast := preload("res://scripts/battle/battle_fusion_cast.gd")
# 四向逐帧确认过的持势帧。键完整记录实际图集和四个方向各自的帧起点/数量，
# 值为四向持势局部帧。未核实布局沿用原站立和原动作，不根据人物或武功名称猜姿势。
const SOLO_PREPARE_FRAMES := {
	"fight000:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight000:136,12;148,12;160,12;172,12": [1, 1, 1, 1],
	"fight000:184,12;196,12;208,12;220,12": [1, 1, 1, 1],
	"fight000:40,12;52,12;64,12;76,12": [1, 1, 1, 1],
	"fight000:88,12;100,12;112,12;124,12": [1, 1, 1, 1],
	"fight001:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight001:44,11;55,11;66,11;77,11": [0, 0, 0, 0],
	"fight002:0,8;8,8;16,8;24,8": [1, 1, 1, 1],
	"fight002:32,10;42,10;52,10;62,10": [1, 1, 1, 1],
	"fight003:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight005:0,13;13,13;26,13;39,13": [3, 3, 3, 3],
	"fight006:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight007:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight008:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight009:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight009:40,13;53,13;66,13;79,13": [1, 1, 1, 1],
	"fight010:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight011:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight012:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight013:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight013:36,9;45,9;54,9;63,9": [0, 0, 0, 0],
	"fight014:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight015:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight016:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight016:52,7;59,7;66,7;73,7": [0, 0, 0, 0],
	"fight017:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight017:40,7;47,7;54,7;61,7": [0, 0, 0, 0],
	"fight018:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight019:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight020:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight021:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight022:0,16;16,16;32,16;48,16": [1, 1, 1, 1],
	"fight023:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight024:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight025:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight026:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight026:36,8;44,8;52,8;60,8": [1, 1, 1, 1],
	"fight027:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight028:0,16;16,16;32,16;48,16": [1, 1, 1, 1],
	"fight028:64,13;77,13;90,13;103,13": [1, 1, 1, 1],
	"fight029:0,14;14,14;28,14;42,14": [1, 1, 1, 1],
	"fight031:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight032:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight033:0,15;15,15;30,15;45,15": [0, 0, 0, 0],
	"fight034:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight035:0,16;16,16;32,16;48,16": [0, 0, 0, 0],
	"fight036:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight036:52,13;65,13;78,13;91,13": [0, 0, 0, 0],
	"fight037:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight037:40,10;50,10;60,10;70,10": [0, 0, 0, 0],
	"fight038:0,20;20,20;40,20;60,20": [0, 0, 0, 0],
	"fight038:80,20;100,20;120,20;140,20": [0, 0, 0, 0],
	"fight039:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight041:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight042:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight043:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight044:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight044:44,11;55,11;66,11;77,11": [1, 1, 1, 1],
	"fight045:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight045:40,10;50,10;60,10;70,10": [1, 1, 1, 1],
	"fight046:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight046:52,9;61,9;70,9;79,9": [0, 0, 0, 0],
	"fight047:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight048:0,17;17,17;34,17;51,17": [0, 0, 0, 0],
	"fight049:0,20;20,20;40,20;60,20": [0, 0, 0, 0],
	"fight050:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight051:0,16;16,16;32,16;48,16": [1, 1, 1, 1],
	"fight051:64,18;82,18;100,18;118,18": [1, 1, 1, 1],
	"fight052:0,6;6,6;12,6;18,6": [0, 0, 0, 0],
	"fight053:0,14;14,14;28,14;42,14": [1, 1, 1, 1],
	"fight053:56,14;70,14;84,14;98,14": [1, 1, 1, 1],
	"fight054:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight055:0,14;14,14;28,14;42,14": [1, 1, 1, 1],
	"fight055:56,14;70,14;84,14;98,14": [1, 1, 1, 1],
	"fight056:0,29;29,29;58,29;87,29": [0, 0, 0, 0],
	"fight057:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight058:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight059:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight060:72,14;86,14;100,14;114,14": [0, 0, 0, 0],
	"fight061:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight062:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight063:0,23;23,23;46,23;69,23": [0, 0, 0, 0],
	"fight064:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight065:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight066:0,17;17,17;34,17;51,17": [0, 0, 0, 0],
	"fight067:0,15;15,15;30,15;45,15": [1, 1, 1, 1],
	"fight068:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight069:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight070:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight071:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight072:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight073:0,19;19,19;38,19;57,19": [0, 0, 0, 0],
	"fight074:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight075:0,20;20,20;40,20;60,20": [0, 0, 0, 0],
	"fight076:0,20;20,20;40,20;60,20": [0, 0, 0, 0],
	"fight077:0,8;8,8;16,8;24,8": [1, 1, 1, 1],
	"fight078:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight079:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight080:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight081:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight082:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight083:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight084:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight086:0,18;18,18;36,18;54,18": [0, 0, 0, 0],
	"fight087:0,15;15,15;30,15;45,15": [0, 0, 0, 0],
	"fight088:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight089:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight090:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight091:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight092:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight093:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight094:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight095:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight096:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight097:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight098:0,16;16,16;32,16;48,16": [1, 1, 1, 1],
	"fight099:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight099:40,12;52,12;64,12;76,12": [1, 1, 1, 1],
	"fight101:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight102:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight103:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight104:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight105:0,17;17,17;34,17;51,17": [0, 0, 0, 0],
	"fight106:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight107:0,7;7,7;14,7;21,7": [1, 1, 1, 1],
	"fight108:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight109:0,14;14,14;28,14;42,14": [1, 1, 1, 1],
	"fight110:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight111:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight112:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight113:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight114:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight115:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight116:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight117:0,17;17,17;34,17;51,17": [0, 0, 0, 0],
	"fight118:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight119:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight120:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight121:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight122:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight123:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight124:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight125:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight126:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight127:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight128:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight129:0,9;9,9;18,9;27,9": [2, 2, 2, 2],
	"fight130:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight131:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight131:132,11;143,11;154,11;165,11": [0, 0, 0, 0],
	"fight131:176,15;191,15;206,15;221,15": [0, 0, 0, 0],
	"fight131:40,12;52,12;64,12;76,12": [0, 0, 0, 0],
	"fight132:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight133:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight134:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight135:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight136:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight137:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight138:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight140:0,16;16,16;32,16;48,16": [4, 4, 4, 4],
	"fight141:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight142:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight143:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight144:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight145:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight146:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight147:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight148:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight149:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight150:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight151:0,16;16,16;32,16;48,16": [1, 1, 1, 1],
	"fight152:0,9;9,9;18,9;27,9": [2, 2, 2, 2],
	"fight153:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight154:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight155:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight156:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight157:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight158:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight159:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight160:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight161:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight162:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight163:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight164:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight165:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight166:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight167:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight168:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight169:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight170:0,14;14,14;28,14;42,14": [2, 2, 2, 2],
	"fight171:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight172:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight173:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight174:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight176:0,23;23,23;46,23;69,23": [0, 0, 0, 0],
	"fight177:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight178:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight179:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight180:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight181:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight182:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight183:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight184:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight185:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight186:0,16;16,16;32,16;48,16": [1, 1, 1, 1],
	"fight187:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight188:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight190:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight191:0,8;8,8;16,8;24,8": [1, 1, 1, 1],
	"fight193:0,16;16,16;32,16;48,16": [2, 1, 1, 1],
	"fight194:0,16;16,16;32,16;48,16": [0, 0, 0, 0],
	"fight195:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight196:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight197:0,10;10,10;20,10;30,10": [2, 1, 1, 1],
	"fight198:0,9;9,9;18,9;27,9": [2, 1, 1, 1],
	"fight199:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight200:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight201:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight202:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight203:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight204:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight205:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight206:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight207:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight207:36,9;45,9;54,9;63,9": [1, 1, 1, 1],
	"fight208:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight209:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight210:0,12;12,12;24,12;36,12": [2, 1, 1, 1],
	"fight211:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight212:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight213:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight214:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight215:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight216:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight217:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight218:0,5;5,5;10,5;15,5": [0, 0, 0, 0],
	"fight220:0,12;12,12;24,12;36,12": [2, 1, 1, 1],
	"fight225:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight225:32,7;39,7;46,7;53,7": [0, 0, 0, 0],
	"fight226:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight250:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight254:0,14;14,14;28,14;42,14": [1, 1, 1, 1],
	"fight266:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight300:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight300:100,9;109,9;118,9;127,9": [0, 0, 0, 0],
	"fight300:36,8;44,8;52,8;60,8": [2, 2, 2, 2],
	"fight300:68,8;76,8;84,8;92,8": [0, 0, 0, 0],
	"fight305:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight306:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight308:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight309:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight310:0,22;22,22;44,22;66,22": [0, 0, 0, 0],
	"fight311:0,14;14,14;28,14;42,14": [1, 1, 1, 1],
	"fight312:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight313:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight316:0,9;9,9;18,9;27,9": [0, 0, 0, 0],
	"fight318:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight319:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight320:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight321:0,17;17,17;34,17;51,17": [0, 0, 0, 0],
	"fight322:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight323:0,10;10,10;20,10;30,10": [2, 2, 2, 2],
	"fight324:0,11;11,11;22,11;33,11": [2, 2, 2, 2],
	"fight325:0,18;18,18;36,18;54,18": [1, 1, 1, 1],
	"fight326:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight332:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight333:0,30;30,30;60,30;90,30": [0, 0, 0, 0],
	"fight334:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight335:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight336:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight337:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight338:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight339:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight340:0,28;28,28;56,28;84,28": [0, 0, 0, 0],
	"fight341:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight342:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight343:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight344:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight345:0,16;16,16;32,16;48,16": [0, 0, 0, 0],
	"fight346:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight347:0,16;16,16;32,16;48,16": [0, 0, 0, 0],
	"fight348:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight348:44,12;56,12;68,12;80,12": [1, 1, 1, 1],
	"fight349:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight350:0,10;10,10;20,10;30,10": [2, 2, 2, 2],
	"fight350:40,10;50,10;60,10;70,10": [0, 0, 0, 0],
	"fight351:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight352:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight353:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight354:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight355:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight356:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight357:0,19;19,19;38,19;57,19": [0, 0, 0, 0],
	"fight358:0,13;13,13;26,13;39,13": [1, 1, 1, 1],
	"fight359:0,44;44,44;88,44;132,44": [0, 0, 0, 0],
	"fight360:0,14;14,14;28,14;42,14": [1, 1, 1, 1],
	"fight361:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight362:0,10;10,10;20,10;30,10": [0, 0, 0, 0],
	"fight363:0,15;15,15;30,15;45,15": [0, 0, 0, 0],
	"fight364:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight365:0,15;15,15;30,15;45,15": [0, 0, 0, 0],
	"fight366:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight367:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight368:0,9;9,9;18,9;27,9": [1, 1, 1, 1],
	"fight369:0,8;8,8;16,8;24,8": [0, 0, 0, 0],
	"fight370:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight371:0,7;7,7;14,7;21,7": [0, 0, 0, 0],
	"fight372:0,14;14,14;28,14;42,14": [0, 0, 0, 0],
	"fight373:0,11;11,11;22,11;33,11": [0, 0, 0, 0],
	"fight375:0,15;15,15;30,15;45,15": [1, 1, 1, 1],
	"fight375:60,9;69,9;78,9;87,9": [0, 0, 0, 0],
	"fight376:0,10;10,10;20,10;30,10": [1, 1, 1, 1],
	"fight377:0,11;11,11;22,11;33,11": [1, 1, 1, 1],
	"fight378:0,12;12,12;24,12;36,12": [1, 1, 1, 1],
	"fight379:0,13;13,13;26,13;39,13": [0, 0, 0, 0],
	"fight380:0,12;12,12;24,12;36,12": [0, 0, 0, 0],
	"fight380:144,12;156,12;168,12;180,12": [0, 0, 0, 0],
	"fight380:48,12;60,12;72,12;84,12": [0, 0, 0, 0],
	"fight380:96,12;108,12;120,12;132,12": [0, 0, 0, 0],
	"fight381:0,11;11,10;21,11;32,11": [0, 0, 0, 0],
	"fight382:0,22;22,22;44,22;66,22": [0, 0, 0, 0],
}


## 每帧 80 ms，特效播完与交棒使用同一时长。
const FALLBACK_FX_DT := 0.08

## 原版集气时间轴（src: dream_v2_zh.lua:173086-173290 & 147194-147218）：
## 范围 -500..+1000（0 为中线，-200..+200 为破绽带，到达 1000 立即行动）；
## 集气速度取原版 BattleRules.calc_time_add(轻功, 内力, 内力最大值, 我方)，
## 并按全员当前到顶最短时间自适应缩放推进速率：保持相对快慢比严格不变，同时单轮等待恒在 0.24~0.75 秒内。
const ATB_MIN := -500.0
const ATB_MAX := 1000.0
const ENEMY_ACT_DELAY := 0.78          # 敌方行动前停顿（演出节拍）
const AI_ACT_DELAY := 0.60             # 友军自动战斗 / 助战 NPC 行动前停顿
const WINDUP_DUR := 0.96               # 出招起手蓄力顿帧时长
const RAGE_WINDUP_DUR := 1.24          # 暴怒蓄力加长（含电光一闪蓄能）
const COMBO_ANNOUNCE_DUR := 0.62       # 双人合击先兆宣名 + 羁绊连线阶段
const RAGE_COMBO_WINDUP_DUR := 1.80    # 暴怒 + 双人合击同时触发时长
const BATTLE_FRAME := 0.030            # Dream.ini BattleDelay
const HIT_PAUSE := 0.400               # War_ShowFight 171253–56 两次闪白停顿
const NUMBER_DUR := 11 * BATTLE_FRAME  # War_ShowNum 一组数字
const IMPACT_HOLD_DUR := 2 * NUMBER_DUR
const CHAIN_CUE_DUR := 0.050           # 124899–916，10 个缩放步骤
const EFT_RIPPLE_STEP := 0.025         # 全覆盖格 eft 从中心向外涟漪延迟（秒/格）
const UNIT_ACT_ANIM_DUR := 0.95        # 出招动作播放时长
const BATTLE_STEP_TIME := 0.14         # 战场单位沿路径每格平移耗时
const WALK_ANIM_FPS := 13.5            # 战斗内行走步态帧率
const HIT_FLASH_DUR := 0.48            # 受击闪白/微后仰时长
const IMPACT_RING_DUR := 0.36          # 重击笔锋收势时长
const DEATH_ANIM_DUR := 1.05           # 击倒演出总时长（前 0.42s 保留站姿受击闪红，后 0.63s 平滑淡出）
const SETTLE_FX_DELAY := 1.25          # 击杀时等待招式特效与击倒淡出播完再弹结算面板

static func calc_attack_windup_dur(is_raging: bool, is_dual_combo: bool) -> float:
	if is_raging and is_dual_combo:
		return RAGE_COMBO_WINDUP_DUR
	if is_dual_combo:
		return COMBO_ANNOUNCE_DUR + WINDUP_DUR
	if is_raging:
		return RAGE_WINDUP_DUR
	return WINDUP_DUR

## 右上角悬浮无框原版时序轴（去黑底框、去冗余图例，直接悬浮在地图上方）
const GATE_NAMES := ["", "开门", "休门", "伤门", "惊门", "景门", "杜门", "死门", "生门"]
const GATE_COLORS := [Color.WHITE, Color("9ae4de"), Color("a7d3ff"), Color("ff9c61"), Color("ddaaff"),
	Color("86cbff"), Color("ff795e"), Color("fd5263"), Color("78e096")]

class TimeBarControl extends Control:
	var owner_scene: Node = null

	func _draw_outlined_text(font: Font, pos: Vector2, text: String, align: HorizontalAlignment, width: float, fsize: int, col: Color) -> void:
		draw_string(font, pos + Vector2(1, 1), text, align, width, fsize, Color(0, 0, 0, 0.90))
		draw_string(font, pos + Vector2(-1, 1), text, align, width, fsize, Color(0, 0, 0, 0.65))
		draw_string(font, pos, text, align, width, fsize, col)

	func _draw() -> void:
		if owner_scene == null:
			return
		var units_arr: Array = owner_scene.units
		var actor_dict: Dictionary = owner_scene._actor
		var font := UITheme.load_font()
		var w := size.x

		# 中央水平悬浮轨道（[-500, 0] 占 1/3，[0, 1000] 占 2/3，完全对照原版结构）
		var bar_h := 14.0
		var bar_y := 58.0
		var pad_l := 26.0
		var pad_r := 46.0
		var total_w := maxf(280.0, w - pad_l - pad_r)
		var width_pos := total_w * (2.0 / 3.0)
		var x_neg_start := pad_l
		var x_zero := pad_l + total_w * (1.0 / 3.0)
		var x_pos_end := x_zero + width_pos
		var px_per_200 := width_pos * 0.2
		var x_flaw_neg := x_zero - px_per_200
		var x_flaw_pos := x_zero + px_per_200

		# 柔和投影 + 四段半透明原版色带
		draw_rect(Rect2(x_neg_start + 1, bar_y + 2, total_w, bar_h), Color(0.0, 0.0, 0.0, 0.45))
		draw_rect(Rect2(x_neg_start, bar_y, x_flaw_neg - x_neg_start, bar_h), Color(0.18, 0.20, 0.24, 0.72))
		draw_rect(Rect2(x_flaw_neg, bar_y, x_zero - x_flaw_neg, bar_h), Color(0.76, 0.16, 0.26, 0.80))
		draw_rect(Rect2(x_zero, bar_y, x_flaw_pos - x_zero, bar_h), Color(0.86, 0.50, 0.14, 0.80))
		draw_rect(Rect2(x_flaw_pos, bar_y, x_pos_end - x_flaw_pos, bar_h), Color(0.36, 0.24, 0.08, 0.76))
		# 轨道上半玻璃高光与细金边
		draw_rect(Rect2(x_neg_start, bar_y, total_w, bar_h * 0.44), Color(1.0, 1.0, 1.0, 0.18))
		draw_rect(Rect2(x_neg_start, bar_y, total_w, bar_h), Color(0.10, 0.09, 0.08, 0.88), false, 1.2)
		draw_line(Vector2(x_zero, bar_y - 3), Vector2(x_zero, bar_y + bar_h + 3), Color(1.0, 1.0, 1.0, 0.96), 2.0)

		# 刻度数字（描边防草地/屋顶反光）
		for val in [-400, -200, 0, 200, 400, 600, 800]:
			var tx := x_zero + float(val) * (width_pos / 1000.0)
			if val != 0:
				draw_line(Vector2(tx, bar_y + 1), Vector2(tx, bar_y + bar_h - 1), Color(1.0, 1.0, 1.0, 0.26), 1.0)
				_draw_outlined_text(font, Vector2(tx - 16, bar_y + 11.5), str(val), HORIZONTAL_ALIGNMENT_CENTER, 32, 10, Color(0.98, 0.96, 0.90))

		# 右侧简洁「时序」字样
		_draw_outlined_text(font, Vector2(x_pos_end + 8, bar_y + 12.0), "时序", HORIZONTAL_ALIGNMENT_LEFT, 40, 13, UITheme.SW_BRASS_LIGHT)

		# 存活单位悬浮头像：我方在轴上方，敌方在轴下方（读取平滑视觉集气与杀气倒退表现态）
		var allies_draw: Array = []
		var foes_draw: Array = []
		for source in units_arr:
			var u: Dictionary = owner_scene.call("_display_unit", source)
			if not bool(u.get("alive", false)):
				continue
			var vis_state: Dictionary = owner_scene.call("_visual_atb_state", source)
			var tv := clampf(float(vis_state.get("vis_atb", float(u.get("atb", 0.0)))), ATB_MIN, ATB_MAX)
			var cx := x_zero + tv * (width_pos / 1000.0)
			var rec := {"u": u, "source": source, "cx": cx, "vis": vis_state}
			if String(u.get("team", "")) == "ally":
				allies_draw.append(rec)
			else:
				foes_draw.append(rec)

		# 先绘制集气条轨道上的杀气倒退 / 集气推进动态拖痕与方向气劲，再绘制角色头像
		_draw_atb_motion_trails(allies_draw, foes_draw, x_zero, x_neg_start, width_pos, bar_y, bar_h)

		allies_draw.sort_custom(func(a, b): return float(a.cx) < float(b.cx))
		foes_draw.sort_custom(func(a, b): return float(a.cx) < float(b.cx))

		_draw_side_tokens(allies_draw, true, bar_y, bar_h, actor_dict, font, x_zero, width_pos)
		_draw_side_tokens(foes_draw, false, bar_y, bar_h, actor_dict, font, x_zero, width_pos)

	func _draw_atb_motion_trails(allies_draw: Array, foes_draw: Array, x_zero: float, x_neg_start: float, width_pos: float, bar_y: float, bar_h: float) -> void:
		var scale_x := width_pos / 1000.0
		for group in [allies_draw, foes_draw]:
			for rec in group:
				var vis: Dictionary = rec.get("vis", {})
				var kind := String(vis.get("kind", ""))
				if kind != "shaqi" and kind != "boost":
					continue
				var fade := float(vis.get("fade", 0.0))
				if fade <= 0.01:
					continue
				var from_v := clampf(float(vis.get("from_atb", 0.0)), ATB_MIN, ATB_MAX)
				var cur_v := clampf(float(vis.get("vis_atb", from_v)), ATB_MIN, ATB_MAX)
				var x_from := x_zero + from_v * scale_x
				var x_cur := x_zero + cur_v * scale_x
				var span := absf(x_from - x_cur)
				var moving: bool = bool(vis.get("moving", false))
				var hit_bottom: bool = bool(vis.get("hit_bottom", false))
				var is_shaqi := (kind == "shaqi")

				if span >= 2.0:
					var seg_n := clampi(int(span / 8.0), 4, 18)
					var left_x := minf(x_from, x_cur)
					var seg_w := span / float(seg_n)
					for si in seg_n:
						var sx := left_x + float(si) * seg_w
						# 靠向移动前端（杀气为左端 x_cur，推进为右端 x_cur）更炽烈，起点端柔和拖尾淡出
						var t_grad := (1.0 - float(si) / float(seg_n)) if is_shaqi else (float(si + 1) / float(seg_n))
						var alpha := (0.20 + 0.68 * t_grad) * fade
						var seg_col := Color(0.98, 0.22 + 0.24 * t_grad, 0.16, alpha) if is_shaqi else Color(0.24, 0.90, 0.72 + 0.16 * t_grad, alpha)
						draw_rect(Rect2(sx, bar_y + 1.0, seg_w + 0.8, bar_h - 2.0), seg_col)

					# 轨道内流动方向箭纹（<<< 表示被杀气猛推后退，>>> 表示集气猛进）
					var phase := fmod(float(Time.get_ticks_msec()) * 0.014, 1.0)
					var chev_step := 14.0
					var chev_col := Color(1.0, 0.92, 0.72, 0.86 * fade) if is_shaqi else Color(0.92, 1.0, 0.96, 0.86 * fade)
					var mid_y := bar_y + bar_h * 0.5
					var count := int(span / chev_step)
					for ci in count:
						var frac := (float(ci) + (1.0 - phase if is_shaqi else phase)) / maxf(1.0, float(count))
						var px := left_x + frac * span
						if px < left_x + 4.0 or px > left_x + span - 4.0:
							continue
						var dir_s := 1.0 if is_shaqi else -1.0
						draw_polyline(PackedVector2Array([
							Vector2(px + 3.5 * dir_s, mid_y - 3.6),
							Vector2(px - 2.5 * dir_s, mid_y),
							Vector2(px + 3.5 * dir_s, mid_y + 3.6),
						]), chev_col, 1.6, true)

					# 起点残影竖线（一眼看清原本在何处被杀退）
					var orig_col := Color(1.0, 0.45, 0.35, 0.70 * fade) if is_shaqi else Color(0.45, 0.96, 0.82, 0.65 * fade)
					draw_line(Vector2(x_from, bar_y - 4.0), Vector2(x_from, bar_y + bar_h + 4.0), orig_col, 1.8)

				# 杀爆底（撞至 -500 左壁）冲击闪弧
				if is_shaqi and hit_bottom and cur_v <= ATB_MIN + 18.0:
					var slam_a := (0.95 if moving else 0.72) * fade
					draw_rect(Rect2(x_neg_start - 3.0, bar_y - 5.0, 6.0, bar_h + 10.0), Color(1.0, 0.28, 0.20, slam_a))
					draw_line(Vector2(x_neg_start - 5.0, bar_y - 7.0), Vector2(x_neg_start - 5.0, bar_y + bar_h + 7.0), Color(1.0, 0.86, 0.52, slam_a), 2.0)

	static func status_badge(u: Dictionary) -> Dictionary:
		var result := {}
		var highest := 0
		for entry in [["seal_deg", "封", "c9bbff"], ["bleed_deg", "血", "ff919c"], ["ice_deg", "冰", "9ee9ff"],
				["burn_deg", "灼", "ffb05f"], ["poison_deg", "毒", "82ef99"]]:
			var value := int(u.get(entry[0], 0))
			if value > highest:
				highest = value
				result = {"text":"%s%d" % [entry[1], value], "color":Color(entry[2])}
		return result

	func _draw_side_tokens(list: Array, is_ally: bool, bar_y: float, bar_h: float, actor_dict: Dictionary, font: Font, x_zero: float = 0.0, width_pos: float = 1.0) -> void:
		var avatar_sz := 32.0
		var last_x := -9999.0
		var stagger := 0
		for rec in list:
			var u: Dictionary = rec.u
			var vis: Dictionary = rec.get("vis", {})
			var kind := String(vis.get("kind", ""))
			var fade := float(vis.get("fade", 0.0))
			var moving: bool = bool(vis.get("moving", false))
			var is_shaqi: bool = (kind == "shaqi" and fade > 0.01)
			var is_boost: bool = (kind == "boost" and fade > 0.01)
			var shake_x: float = float(vis.get("shake_x", 0.0)) if is_shaqi else 0.0

			var cx: float = float(rec.cx) + shake_x
			if absf(cx - last_x) < 38.0:
				stagger = (stagger + 1) % 2
			else:
				stagger = 0
			last_x = cx
			var is_actor: bool = not actor_dict.is_empty() and actor_dict == u
			var is_raging: bool = int(u.get("rage", 0)) >= Rules.RAGE_MAX
			var rage_pulse: float = 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.008) if is_raging else 0.0
			var spd: int = int(u.get("time_add", 10))
			var tex: Texture2D = owner_scene.call("_load_head", String(u.get("head_id", "")))
			var frame_col: Color = UITheme.SW_BRASS_LIGHT if is_actor else (Color(0.45, 0.85, 0.96, 0.95) if is_ally else Color(0.95, 0.38, 0.34, 0.95))
			if is_raging:
				frame_col = Color(1.0, lerpf(0.32, 0.72, rage_pulse), 0.16, 1.0)
			if is_shaqi and (moving or fade > 0.45):
				frame_col = Color(1.0, 0.24, 0.18, 1.0)
			elif is_boost and moving:
				frame_col = Color(0.34, 0.96, 0.78, 1.0)
			var ay: float = (bar_y - avatar_sz - 6.0 - float(stagger) * 4.0) if is_ally else (bar_y + bar_h + 6.0 + float(stagger) * 4.0)

			# 小三角指针
			if is_ally:
				draw_colored_polygon(PackedVector2Array([Vector2(cx, bar_y - 1), Vector2(cx - 4, bar_y - 6), Vector2(cx + 4, bar_y - 6)]), frame_col)
			else:
				draw_colored_polygon(PackedVector2Array([Vector2(cx, bar_y + bar_h + 1), Vector2(cx - 4, bar_y + bar_h + 6), Vector2(cx + 4, bar_y + bar_h + 6)]), frame_col)

			# 悬浮头像 + 杀气滑行残影 + 投影 + 边框
			var r := Rect2(cx - avatar_sz * 0.5, ay, avatar_sz, avatar_sz)
			if is_shaqi and moving and tex != null:
				# 杀气倒退过程中的双层残影（向右拖尾，凸显猛烈击退动势）
				for gi in [2, 1]:
					var g_rect := Rect2(r.position + Vector2(float(gi) * 7.5, 0.0), r.size)
					draw_texture_rect(tex, g_rect, false, Color(1.0, 0.34, 0.28, (0.42 - float(gi) * 0.13) * fade))
			draw_rect(Rect2(r.position + Vector2(2, 2), r.size), Color(0, 0, 0, 0.55))
			if is_shaqi:
				draw_rect(r.grow(2.6), Color(1.0, 0.26, 0.20, 0.78 * fade), false, 2.0)
			elif is_boost:
				draw_rect(r.grow(2.2), Color(0.32, 0.95, 0.78, 0.72 * fade), false, 1.8)
			elif is_raging:
				draw_rect(r.grow(2.5), Color(1.0, 0.76, 0.22, lerpf(0.42, 0.88, rage_pulse)), false, 1.8)
			if tex != null:
				var tint := Color(1.0, 0.72, 0.68, 1.0) if (is_shaqi and moving) else Color.WHITE
				draw_texture_rect(tex, r, false, tint)
			else:
				draw_rect(r, Color(0.18, 0.38, 0.48, 0.95) if is_ally else Color(0.48, 0.20, 0.20, 0.95))
			draw_rect(r, frame_col, false, 2.6 if (is_shaqi or is_raging) else (2.2 if is_actor else 1.4))

			# 简洁描边姓名与集气速度（无沉重胶囊底框）
			var uname: String = String(u.get("name", ""))
			var name_col: Color = Color(1.0, 0.56, 0.46) if is_shaqi else (Color(1.0, lerpf(0.76, 0.92, rage_pulse), 0.28) if is_raging else (UITheme.SW_BRASS_LIGHT if is_actor else (Color(0.96, 0.98, 1.0) if is_ally else Color(1.0, 0.86, 0.84))))
			var spd_col: Color = Color(1.0, 0.44, 0.24) if is_raging else (Color(0.96, 0.92, 0.72) if is_ally else Color(0.96, 0.84, 0.76))
			# 头像左下角显示数值最高的异常状态，右侧数字始终为集气速度。
			var state := status_badge(u)
			if not state.is_empty():
				var badge := Rect2(r.position.x - 4, r.end.y - 12, 35, 14)
				draw_rect(badge, Color(0.03, 0.045, 0.055, 0.92))
				_draw_outlined_text(font, badge.position + Vector2(0, 11), state.text, HORIZONTAL_ALIGNMENT_CENTER, 35, 11, state.color)
			if is_ally:
				_draw_outlined_text(font, Vector2(cx - 40, ay - 4), uname, HORIZONTAL_ALIGNMENT_CENTER, 80, 12, name_col)
				_draw_outlined_text(font, Vector2(r.end.x + 2, r.end.y - 2), "%d" % spd, HORIZONTAL_ALIGNMENT_LEFT, 26, 11, spd_col)
			else:
				_draw_outlined_text(font, Vector2(cx - 40, ay + avatar_sz + 14), uname, HORIZONTAL_ALIGNMENT_CENTER, 80, 12, name_col)
				_draw_outlined_text(font, Vector2(r.end.x + 2, ay + 12), "%d" % spd, HORIZONTAL_ALIGNMENT_LEFT, 26, 11, spd_col)

			# 集气条专属「杀气-N / 杀爆底 / 集气+N」动态指示标，直接跟随滑动头像或浮于拖痕中点
			if (is_shaqi or is_boost) and int(vis.get("amount", 0)) > 0:
				var amt := int(vis.get("amount", 0))
				var hit_bot: bool = bool(vis.get("hit_bottom", false))
				var custom_lbl := String(vis.get("label", ""))
				var tag_txt := custom_lbl if not custom_lbl.is_empty() else (
					("杀爆底 -%d" % amt if hit_bot else "杀气 -%d" % amt) if is_shaqi else "集气 +%d" % amt)
				var from_cx := x_zero + clampf(float(vis.get("from_atb", 0.0)), ATB_MIN, ATB_MAX) * (width_pos / 1000.0)
				var tag_cx := lerpf(cx, (cx + from_cx) * 0.5, 0.35)
				var lift := (1.0 - fade) * 6.0
				var tag_y := (ay - 19.0 - lift) if is_ally else (ay + avatar_sz + 29.0 + lift)
				var pill_w := maxf(66.0, float(tag_txt.length()) * 9.5 + 14.0)
				tag_cx = clampf(tag_cx, pill_w * 0.5 + 4.0, size.x - pill_w * 0.5 - 4.0)
				var pill := Rect2(tag_cx - pill_w * 0.5, tag_y - 13.0, pill_w, 17.0)
				var bg_c := Color(0.46, 0.06, 0.08, 0.90 * fade) if is_shaqi else Color(0.06, 0.34, 0.28, 0.90 * fade)
				var bd_c := Color(1.0, 0.54, 0.36, 0.95 * fade) if is_shaqi else Color(0.42, 0.96, 0.80, 0.95 * fade)
				var tx_c := Color(1.0, 0.92, 0.78, fade) if is_shaqi else Color(0.88, 1.0, 0.94, fade)
				draw_rect(pill, bg_c)
				draw_rect(pill, bd_c, false, 1.2)
				_draw_outlined_text(font, Vector2(pill.position.x, pill.position.y + 13.0), tag_txt, HORIZONTAL_ALIGNMENT_CENTER, pill_w, 11, tx_c)

## 右下角现代战场角色状态卡（放大尺寸与字号，1600×900 下清晰易读）
class UnitStatusCard extends Control:
	var owner_scene: Node = null

	# 头像旁的长招式和带加成的数值按实际行宽回退字号，普通短行放大。
	func _fit_size(font: Font, text: String, width: float, original: int, mobile: int) -> int:
		if not MobileUI.active:
			return original
		var px := mobile if MobileUI.phone else maxi(original, mobile - 1)
		while px > original and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
			px -= 1
		return px

	func _draw() -> void:
		if owner_scene == null:
			return
		var inspected_src: Dictionary = owner_scene.call("_inspected_unit")
		var u: Dictionary = owner_scene.call("_display_unit", inspected_src)
		if u.is_empty():
			return
		var font := UITheme.load_font()
		var w := size.x
		var h := size.y
		var is_ally := String(u.get("team", "")) == "ally"

		# 宋瓷墨玉底卡 + 铜金/朱砂描边
		var card := Rect2(Vector2.ZERO, Vector2(w, h))
		draw_rect(card, Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.94))
		var accent := UITheme.SW_BRASS if is_ally else UITheme.SW_CINNABAR
		draw_rect(card, accent, false, 2.0)
		draw_rect(card.grow(-4.0), Color(accent.r, accent.g, accent.b, 0.30), false, 1.0)

		# 顶部：放大头像 (96×96) + 姓名 / 等级 / 当前武功 / 攻防轻 / 二级率
		var head_sz := 96.0
		var hr := Rect2(14, 14, head_sz, head_sz)
		draw_rect(Rect2(hr.position + Vector2(2, 2), hr.size), Color(0.08, 0.12, 0.13, 0.22))
		var tex: Texture2D = owner_scene.call("_load_head", String(u.get("head_id", "")))
		if tex != null:
			draw_texture_rect(tex, hr, false)
		else:
			draw_rect(hr, Color(0.86, 0.84, 0.78, 1.0))
		draw_rect(hr, accent, false, 1.8)

		var tx := hr.end.x + 14.0
		var tw := w - tx - 14.0
		draw_string(font, Vector2(tx, 34), String(u.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, tw, 21, UITheme.SW_INK if is_ally else UITheme.SW_CINNABAR)
		var side_txt := ""
		if not is_ally:
			side_txt = "敌方 · Lv %d" % int(u.get("level", 1))
		elif not bool(u.get("is_party", true)) and bool(owner_scene.call("_is_ai_controlled", u)):
			side_txt = "AI助战 · Lv %d" % int(u.get("level", 1))
		elif bool(owner_scene.call("_is_ai_controlled", u)):
			side_txt = "自动 · Lv %d" % int(u.get("level", 1))
		else:
			side_txt = "我方 · Lv %d" % int(u.get("level", 1))
		draw_string(font, Vector2(tx, 54), side_txt, HORIZONTAL_ALIGNMENT_LEFT, tw, 17 if MobileUI.active else 13, UITheme.SW_INK_SOFT)
		var sk_txt := String(u.get("skill", ""))
		if sk_txt.is_empty():
			sk_txt = "普通拳脚"
		else:
			var slv_disp: int = int(u.get("skill_level", 1))
			var lv_tag: String = "极" if slv_disp >= 11 else ("%d重" % slv_disp)
			sk_txt = "%s %s" % [sk_txt, lv_tag]
		draw_string(font, Vector2(tx, 75), sk_txt, HORIZONTAL_ALIGNMENT_LEFT, tw, _fit_size(font, sk_txt, tw, 14, 18), Color("#785217") if MobileUI.active else Color(0.60, 0.41, 0.10))
		var ajc := int(u.get("atk_jc", 0)) + int(u.get("atkjc", 0))
		var djc := int(u.get("def_jc", 0)) + int(u.get("defjc", 0))
		var gjc := int(u.get("agi_jc", 0)) + int(u.get("spdjc", 0))
		var stat_str := "攻%d%s 防%d%s 轻%d%s" % [
			int(u.get("atk", 0)), ("(+%d)" % ajc) if ajc > 0 else "",
			int(u.get("def", 0)), ("(+%d)" % djc) if djc > 0 else "",
			int(u.get("agi", 0)), ("(+%d)" % gjc) if gjc > 0 else "",
		]
		draw_string(font, Vector2(tx, 95), stat_str,
			HORIZONTAL_ALIGNMENT_LEFT, tw, _fit_size(font, stat_str, tw, 13, 17), UITheme.SW_INK)
		var rates_v: Variant = u.get("rates", {})
		var rates_d: Dictionary = rates_v as Dictionary if rates_v is Dictionary else {}
		var r_combo: int = int(rates_d.get("combo", 0))
		var r_crit: int = int(rates_d.get("crit", 0))
		var r_fx: int = int(rates_d.get("fx", 0))
		var r_cdmg: int = int(rates_d.get("crit_dmg", 135))
		var rate_line := "连%d%% 暴%d%% 特%d%% 伤%d%%" % [r_combo, r_crit, r_fx, r_cdmg]
		draw_string(font, Vector2(tx, 114), rate_line,
			HORIZONTAL_ALIGNMENT_LEFT, tw, _fit_size(font, rate_line, tw, 12, 16), Color(0.11, 0.44, 0.36))

		# 中部：命 / 内 / 体 三条属性槽
		var by := 130.0
		_draw_stat_bar(font, 14.0, by, w - 28.0, "命", int(u.get("hp", 0)), maxi(1, int(u.get("max_hp", 1))), Color(0.84, 0.24, 0.24, 0.96))
		_draw_stat_bar(font, 14.0, by + 29.0, w - 28.0, "内", int(u.get("mp", 0)), maxi(1, int(u.get("mp_max", 1))), Color(0.50, 0.36, 0.86, 0.96))
		_draw_stat_bar(font, 14.0, by + 58.0, w - 28.0, "体", int(u.get("stamina", 100)), 100, Color(0.82, 0.68, 0.24, 0.96))

		# 分隔线
		draw_line(Vector2(14, by + 88.0), Vector2(w - 14, by + 88.0), Color(accent.r, accent.g, accent.b, 0.34), 1.0)

		# 底部：2 列高可读战场状态（13.5px 字号，行距 24px）
		var gy := by + 109.0
		var col1_x := 16.0
		var col2_x := w * 0.5 + 8.0
		var cw := w * 0.5 - 24.0
		var step_val: int = int(owner_scene.call("_move_range_of", u))
		var spd_val := int(u.get("time_add", 0))
		var atb_val := int(round(float(owner_scene.call("_visual_atb_of", inspected_src))))
		var rage_val := int(u.get("rage", 0))
		var ice_val := int(u.get("ice_deg", 0))
		var burn_val := int(u.get("burn_deg", 0))
		var seal_val := int(u.get("seal_deg", 0))
		var bleed_val := int(u.get("bleed_deg", 0))
		var hurt_val := int(u.get("hurt_deg", 0))
		var poison_val := int(u.get("poison_deg", 0))
		var st_tags := PackedStringArray()
		if bool(u.get("defending", false)):
			st_tags.append("防御")
		if int(u.get("actup", 0)) > 0:
			st_tags.append("蓄力")
		if int(u.get("focus", 0)) > 0:
			st_tags.append("集中")
		var def_txt := "/".join(st_tags) if not st_tags.is_empty() else "—"
		var sv87: Dictionary = _status_values(u)

		_draw_kv(font, col1_x, gy, cw, "集气", "%d(+%d)" % [atb_val, spd_val], UITheme.SW_INK)
		_draw_kv(font, col2_x, gy, cw, "移动", "%d 格" % step_val, Color(0.11, 0.42, 0.59))
		_draw_kv(font, col1_x, gy + 24.0, cw, "怒气", String(sv87.get("rage", "")), UITheme.SW_CINNABAR if rage_val > 0 else UITheme.SW_INK_MUTED)
		_draw_kv(font, col2_x, gy + 24.0, cw, "防御", def_txt, Color(0.11, 0.45, 0.34) if bool(u.get("defending", false)) else UITheme.SW_INK_MUTED)
		_draw_kv(font, col1_x, gy + 48.0, cw, "冰封", str(ice_val), Color(0.11, 0.44, 0.65) if ice_val > 0 else UITheme.SW_INK_MUTED)
		_draw_kv(font, col2_x, gy + 48.0, cw, "灼烧", str(burn_val), Color(0.71, 0.35, 0.08) if burn_val > 0 else UITheme.SW_INK_MUTED)
		_draw_kv(font, col1_x, gy + 72.0, cw, "封穴", String(sv87.get("seal", "")), Color(0.61, 0.43, 0.10) if seal_val > 0 else UITheme.SW_INK_MUTED)
		_draw_kv(font, col2_x, gy + 72.0, cw, "流血", String(sv87.get("bleed", "")), UITheme.SW_CINNABAR if bleed_val > 0 else UITheme.SW_INK_MUTED)
		_draw_kv(font, col1_x, gy + 96.0, cw, "内伤", String(sv87.get("hurt", "")), Color(0.68, 0.18, 0.24) if hurt_val > 0 else UITheme.SW_INK_MUTED)
		_draw_kv(font, col2_x, gy + 96.0, cw, "中毒", String(sv87.get("poison", "")), Color(0.14, 0.48, 0.24) if poison_val > 0 else UITheme.SW_INK_MUTED)
		_draw_kv(font, col1_x, gy + 120.0, cw, "血药", String(sv87.get("pill", "※")), sv87.get("pill_col", UITheme.SW_INK_MUTED) as Color)
		_draw_kv(font, col2_x, gy + 120.0, cw, "如林", String(sv87.get("rulin", "※")), sv87.get("rulin_col", UITheme.SW_INK_MUTED) as Color)

		# 天赋徽记条
		var tname: String = String(u.get("talent_name", ""))
		var tpill_y: float = gy + 142.0
		var tpill_rect := Rect2(14.0, tpill_y, w - 28.0, 24.0)
		draw_rect(tpill_rect, Color(UITheme.SW_CELADON, 0.65))
		draw_rect(tpill_rect, Color(accent.r, accent.g, accent.b, 0.55), false, 1.0)
		var t_disp: String = ("天赋 · %s" % tname) if not tname.is_empty() else "天赋 · 江湖本色"
		draw_string(font, Vector2(22.0, tpill_y + 17.0), t_disp, HORIZONTAL_ALIGNMENT_LEFT, w - 44.0, _fit_size(font, t_disp, w - 44, 13, 17), UITheme.SW_INK)
		# Round 87：状态文字（原版 DrawStatus 列表 src: 116406-116720 中本引擎已建模的状态），最多 2 行
		var slines87: PackedStringArray = _status_lines(u)
		for si87 in range(mini(2, slines87.size())):
			draw_string(font, Vector2(16.0, tpill_y + 40.0 + 18.0 * float(si87)), slines87[si87],
				HORIZONTAL_ALIGNMENT_LEFT, w - 32.0, _fit_size(font, slines87[si87], w - 32, 12, 15), UITheme.SW_INK_SOFT)

	const DRUG_STATUS_NAME := {"XH": "小还丹", "TX": "天香断续膏", "HY": "黑玉断续膏", "BY": "白云熊胆丸",
		"TQ": "田七鲨胆散", "JH": "九花玉露丸", "JZ": "九转熊蛇丸", "WC": "无常丹", "TW": "天王保命丹",
		"HL": "黄连解毒丸", "NH": "牛黄血蝎丹", "LY": "六阳正气丹", "JQ": "精气丸", "YL": "玉灵散",
		"SS": "生生造化丹", "XB": "玄冰碧火酒"}

	## Round 87：状态卡数值文字（对齐原版状态栏 src: 117102-117166）：怒气 100 / 封穴 50 / 流血·内伤·中毒 100 显示「极」；
	##   血药 = WAR.TakePill（队内 0 → ※、>=8 → 罐、其余数字；非队内 ※）；
	##   如林 = 主角 FLHS2（主运轻功140 时再 + FTSX），非主角或未挂 FLHS2 → ※（src: 117124-117139）
	func _status_values(u: Dictionary) -> Dictionary:
		var card_base: Dictionary = owner_scene.call("_event_base")
		var is_ally_v: bool = String(u.get("team", "")) == "ally"
		var rage_val: int = int(u.get("rage", 0))
		var seal_val: int = int(u.get("seal_deg", 0))
		var bleed_val: int = int(u.get("bleed_deg", 0))
		var hurt_val: int = int(u.get("hurt_deg", 0))
		var poison_val: int = int(u.get("poison_deg", 0))
		var pill_val: int = int(owner_scene.get("_take_pill"))
		var pill_txt: String = "※"
		var pill_col: Color = UITheme.SW_INK_MUTED
		if bool(u.get("is_party", is_ally_v)):
			if pill_val >= 8:
				pill_txt = "罐"
			elif pill_val > 0:
				pill_txt = str(pill_val)
			if pill_val > 0:
				pill_col = Color(0.86, 0.62, 0.96)
		var rulin_txt: String = "※"
		var rulin_col: Color = UITheme.SW_INK_MUTED
		var rulin_val: int = 0
		if Rules.match_zj(int(u.get("person_id", -1)), card_base):
			var rp_card: Dictionary = Rules._raw_props(u)
			if u.has("flhs2") or rp_card.has("flhs2"):
				rulin_val = int(u.get("flhs2", rp_card.get("flhs2", 0)))
				if Rules.passive_curr_qg(u, 140, card_base):
					rulin_val += int(u.get("ftsx", rp_card.get("ftsx", 0)))
				rulin_txt = str(rulin_val)
				if rulin_val > 0:
					rulin_col = Color(0.40, 0.74, 1.0)
		return {"rage": "极" if rage_val >= Rules.RAGE_MAX else str(rage_val),
			"seal": "极" if seal_val >= 50 else str(seal_val),
			"bleed": "极" if bleed_val >= 100 else str(bleed_val),
			"hurt": "极" if hurt_val >= 100 else str(hurt_val),
			"poison": "极" if poison_val >= 100 else str(poison_val),
			"pill": pill_txt, "pill_col": pill_col,
			"rulin": rulin_txt, "rulin_col": rulin_col, "rulin_val": rulin_val}

	## Round 87：原版 DrawStatus 状态文字（src: 116406-116720）中本引擎已建模的部分，按原版顺序；每行 4 条、共 2 行
	func _status_lines(u: Dictionary) -> PackedStringArray:
		var tags: PackedStringArray = PackedStringArray()
		var captured := PackedStringArray()
		for part in range(1, 7):
			if int(u.get("tglx%d" % part, 0)) == 1:
				captured.append(["头", "左手", "右手", "左脚", "右脚", "躯体"][part - 1])
		var drugs_v: Variant = u.get("drugs", null)
		if drugs_v is Dictionary:
			for dc in DRUG_STATUS_NAME.keys():
				var dn: int = int((drugs_v as Dictionary).get(dc, 0))
				if dn > 0:
					tags.append("%s:%d" % [String(DRUG_STATUS_NAME[dc]), dn])
		if int(u.get("wcy", 0)) == 1:
			tags.append("已复活")
		if int(u.get("zmsz", 0)) > 0:
			tags.append("入神坐照:%d" % int(u.get("zmsz", 0)))
		if int(u.get("symbz", 0)) > 0:
			tags.append("十一面遍照:%d" % int(u.get("symbz", 0)))
		var jj87: int = int(u.get("jjjp", 0))
		if jj87 >= 2 and jj87 <= 7:
			tags.append(["", "拳意尽失", "指劲湮灭", "剑气溃散", "刀势瓦解", "奇术尽废", "内劲消弭"][jj87 - 1])
		var ws87: Variant = u.get("weakspot", null)
		if ws87 != null and int(ws87) > 0:
			tags.append("破绽次数:" + String(Rules.SZB_NAME[clampi(int(ws87), 1, 9)]))
		if int(u.get("fwdf", 0)) > 0:
			tags.append("法无定法:%d" % int(u.get("fwdf", 0)))
		if int(u.get("jsmz", 0)) > 0:
			tags.append("酒神秘踪:%d" % int(u.get("jsmz", 0)))

		if int(u.get("szsdf", -1)) >= 0:
			tags.append("死战目标")
		if int(u.get("szsdg", -1)) >= 0:
			tags.append("死战")
		if int(u.get("zssdsx", 0)) > 0:
			tags.append("追杀目标")

		if int(u.get("pqzt", 0)) > 0:
			tags.append("破气状态:%d" % int(u.get("pqzt", 0)))

		var zt_keys87: Array = [["tyzt", "停运状态"], ["pjzt", "破甲状态"], ["hlzt", "混乱状态"],
			["lnbx", "冰心状态"], ["yflw", "玉蜂乱舞"], ["jslj", "灵蛇状态"], ["xrzt", "虚弱状态"],
			["gj_mjp", "攻击光环"], ["fy_mjp", "防御光环"], ["hf_mjp", "恢复光环"], ["buff_lime", "石灰"],
			["zssf", "种符·潜伏"], ["jyfxbh", "清风拂山岗"], ["buff_azy_r", "易容"], ["jxzt", "缴械"]]
		for zk87 in zt_keys87:
			var zv87: int = int(u.get(String(zk87[0]), 0))
			if zv87 > 0:
				tags.append("%s:%d" % [String(zk87[1]), zv87])
		if int(u.get("khcm", 0)) == 2:
			tags.append("盲目状态")
		var gate := int(u.get("djwz", 0))
		if gate >= 1 and gate <= 8:
			tags.append("遁甲" + GATE_NAMES[gate])
		if int(u.get("asfw", 0)) > 0:
			tags.append("安身法·内圈" if int(u.asfw) == 2 else "安身法")
		if int(u.get("tj_charge", 0)) > 0:
			tags.append("太极蓄力:%d" % int(u.tj_charge))
		if int(u.get("xtls", 0)) > 0:
			tags.append("先天一气:%s层" % String(Rules.SZB_NAME[clampi(int(u.xtls), 1, 5)]))
		var out87 := PackedStringArray()
		if not captured.is_empty():
			out87.append("被抓 %d/6 %s" % [captured.size(), "·".join(captured)])
		if tags.is_empty():
			return out87
		var line87: String = ""
		var cnt87: int = 0
		for i87 in range(mini(8, tags.size())):
			line87 += (" · " if cnt87 > 0 else "") + tags[i87]
			cnt87 += 1
			if cnt87 >= 4:
				out87.append(line87)
				line87 = ""
				cnt87 = 0
		if cnt87 > 0:
			out87.append(line87)
		return out87

	func _draw_stat_bar(font: Font, x: float, y: float, w: float, tag: String, cur: int, mx: int, col: Color) -> void:
		draw_string(font, Vector2(x, y + 17), tag, HORIZONTAL_ALIGNMENT_LEFT, 26, 18 if MobileUI.active else 15, UITheme.SW_INK)
		var bx := x + 28.0
		var bw := w - 28.0
		var bh := 22.0
		draw_rect(Rect2(bx, y, bw, bh), Color(0.38, 0.37, 0.34, 0.86))
		var ratio := clampf(float(cur) / float(maxi(1, mx)), 0.0, 1.0)
		if ratio > 0.0:
			draw_rect(Rect2(bx, y, bw * ratio, bh), col)
			draw_rect(Rect2(bx, y, bw * ratio, bh * 0.42), Color(1, 1, 1, 0.22))
		draw_rect(Rect2(bx, y, bw, bh), Color(UITheme.SW_BRASS, 0.52), false, 1.1)
		var txt := "%d / %d" % [cur, mx]
		var px := 18 if MobileUI.active else 14
		if MobileUI.active:
			draw_string_outline(font, Vector2(bx, y + 16), txt, HORIZONTAL_ALIGNMENT_CENTER, bw, px, 3, Color(0.07, 0.08, 0.09, 0.65))
		else:
			draw_string(font, Vector2(bx + 1, y + 17), txt, HORIZONTAL_ALIGNMENT_CENTER, bw, px, Color(0, 0, 0, 0.45))
		draw_string(font, Vector2(bx, y + 16), txt, HORIZONTAL_ALIGNMENT_CENTER, bw, px, Color(0.99, 0.99, 0.99))

	func _draw_kv(font: Font, x: float, y: float, w: float, k: String, v: String, vcol: Color) -> void:
		var px := 18 if MobileUI.active else 14
		draw_string(font, Vector2(x, y), k, HORIZONTAL_ALIGNMENT_LEFT, 48, px, UITheme.SW_INK_SOFT if MobileUI.active else UITheme.SW_INK_MUTED)
		draw_string(font, Vector2(x + 42, y), v, HORIZONTAL_ALIGNMENT_RIGHT, w - 42, _fit_size(font, v, w - 42, 14, px), vcol)

var units: Array = []
var _head: Dictionary = {}
## Round 80：战斗录像关键帧记录（ReplaySystem）+ 2026-12-23 真·战场重演（方案 A）
var _replay_rec: Dictionary = {}
var _replay_seed: int = 0
var _replay_playback: bool = false
var _replay_paused: bool = false
var _replay_speed: float = 1.0
var _replay_events_in: Array = []
var _replay_cursor: int = 0
var _replay_step_delay: float = 0.0
var _replay_override_base: Dictionary = {}
var _replay_bar: PanelContainer = null
var _replay_info_label: Label = null
var _replay_pause_btn: Button = null
var _replay_speed_btns: Dictionary = {}
var _replay_restart_requested: bool = false
var _replay_exhausted_fallback: bool = false

## 事件战斗（EventBattleBridge 注入）：非空即「叠加层模式」，战斗结束发 battle_finished 而不是切回探索场景。
## 必须在 add_child 之前调用 configure(request)。
signal battle_finished(result: Dictionary)
var _request: Dictionary = {}
var _embedded := false
var _outcome := 0
var _outcome_reason := ""
var _result_title := ""
var _closed := false

## 真实 64×64 战场图层（支持 maps/war/0..33.bin + wmap 与 maps/sub/<id> + smap）
class WarGroundLayer extends Node2D:
	var earth_draws: Array = []   # [[Texture2D, dest: Rect2, src: Rect2], ...]
	var backdrop_rect := Rect2(-3200.0, -2400.0, 11000.0, 7200.0)

	func _draw() -> void:
		draw_rect(backdrop_rect, Color(0.05, 0.07, 0.09, 1.0))
		for entry in earth_draws:
			draw_texture_rect_region(entry[0] as Texture2D, entry[1] as Rect2, entry[2] as Rect2, Color.WHITE, false)

var _war_id := 0
var _battle_war_id: int = -1
# 246 单人。敌方临时立场只在本次自动行动存在，单独记录以跨越移动和动画回调。
var _melee_mode := 0
var _melee_count := 0
var _melee_limit := 6
var _melee_switched: Array[Dictionary] = []
var _war_submap_id := ""
var _war_div2 := true                  # maps/war/*.bin 为原始未除 2 值；maps/sub/* 已除 2
var _war_earth := PackedInt32Array()
var _war_surface := PackedInt32Array()
var _war_build := PackedInt32Array()
var _war_height_b := PackedInt32Array()
var _war_height_d := PackedInt32Array()
var _war_blocked := PackedByteArray()
var _war_atlas: AssetLoader.AtlasData = null
var _war_ground_layer: WarGroundLayer = null
var _war_static_props: Array = []      # 预排好序的静态建筑/装饰绘制列表
var _rage_pulse_acc: float = 0.0
var _last_inspected_sig: String = ""
var _water_ids: Dictionary = {}

## ATB / 行动 / 64×64 战棋交互
var _actor: Dictionary = {}
var _selected_target: Dictionary = {}
var _mode := "idle"                    # "idle" | "move" | "attack" | "acting"
var _actor_moved := false
var _aqing_move_pending := false
var _aqing_confirm_cell := false
var _aqing_move_gauge := 0.0
var _yin_previous_actor: Dictionary = {}
## Round 33：左右互搏第二行动状态机（0=无 / 1=首行动已触发待再动 / 2=第二行动进行中）
var _zyhb_state: int = 0
var _zyhb_actor: Dictionary = {}
## Round 35：斗转可控待选择状态（ESC/右键=移星换斗；F1/中键=原路返回；左键/回车=正常反击）
var _counter_control: Dictionary = {}
var _counter_finish_gauge: float = 0.0
var _move_cells: Dictionary = {}       # Vector2i -> true
var _move_parents: Dictionary = {}     # Vector2i -> Vector2i（BFS 前驱，用于还原平滑平移路径）
var _move_anim: Dictionary = {}        # {"unit": Dictionary, "path": Array[Vector2i], "seg": int, "t": float, "on_done": Callable}
var _action_lock_t := 0.0              # 出招分段演出期间锁住时序推进与输入
var _attack_cells: Dictionary = {}     # Vector2i -> true（当前武功射程内可点选格）
var _aoe_cells: Dictionary = {}        # Vector2i -> true（悬停目标格的杀伤溅射预览）
var _hover_cell := Vector2i(-1, -1)
## Round 11 医疗/解毒/用毒 选格：_range_cells=施术可达格，_command_cells=有效目标格（BZ8/BZ9 为全部可达格）
var _range_cells: Dictionary = {}
var _command_cells: Dictionary = {}
## 原版 WAR.QXHT（ID2 + 辅助装备207 用毒命中后标记敌方）；供后续特色指令（引毒等）消费
var _war_qxht: Dictionary = {}
var _cam_target := Vector2.ZERO
var _enemy_delay := 0.0
var _over := false
var _settle_delay := -1.0              # 击杀后等待招式特效与飘字播完再弹出结算面板
var _turn_tick_scale := 0.0            # 当前轮次的自适应集气推进倍率（锁一次，保持相对比例不变）
var _turn_ticks: int = 0                # 累计原版时序推进计数（供 BattleSpecialRules 特殊战判定）
var _turn_tick_accum: float = 0.0
var _special_start_msgs: Array[String] = []
var _battle_start_rules_applied: bool = false
var _prep_open := false                # 战前选人准备阶段开关（暂停时序推进，允许实时勾选出战队员）
var _preformation := Preformation.new()
var _formation_offer_open := false
var _formation_active := false
var _formation_offered := false
var _formation_dialog: ConfirmationDialog
var _dunjia_offered := false
var _dunjia_dialog: ConfirmationDialog
var _pre_huanhua_offered := false
var _pre_huanhua_open := false
var _pre_huanhua_target: Dictionary = {}
var _pre_huanhua_menu: PopupMenu
var _opening_rolls: Dictionary = {}
var _prep_data: Dictionary = {}
var _menu_open := false
var _detail_open := false
var _global_auto := false
var _reward_lines: Array[String] = []

## 演出（武功 eft 特效 + 伤害飘字 + 招式横幅 + 震屏 + 分段特效队列）
var _fx: Array = []
var _fx_cache: Dictionary = {}
var _popups: Array = []                # [{"cell": Vector2i, "text": String, "color": Color, "t": float, "dur": float, "row": int, "size": int}]
var _readout_font: FontVariation
var _readout_actor_bounds: Dictionary = {}
## 原版每个 ACT 依次展示招式、伤害和异常，再决定是否进入下一段。
## 只使用战斗时钟，倍速、暂停、反击和退出均不会留下独立的场景计时器。
signal _strike_elapsed_signal
var _strike_tail := 0.0
var _shake_rng := RandomNumberGenerator.new()
var _vital_queue: Array[Dictionary] = []
## 集气条动态演播表（还原原版 DrawTimeBar TimeAdd 逐刻击退视觉表现；不污染角色字典、回放或存档）
var _atb_vis: Array[Dictionary] = []

func _find_atb_vis(u: Dictionary) -> Dictionary:
	for rec in _atb_vis:
		if is_same(rec.get("unit", null), u):
			return rec
	return {}

func _ensure_atb_vis(u: Dictionary) -> Dictionary:
	var rec := _find_atb_vis(u)
	if not rec.is_empty():
		return rec
	var cur := clampf(float(_display_unit(u).get("atb", 0.0)), ATB_MIN, ATB_MAX)
	rec = {
		"unit": u,
		"vis_atb": cur,
		"last_seen_atb": cur,
		"from_atb": cur,
		"to_atb": cur,
		"kind": "",
		"amount": 0,
		"label": "",
		"t": 0.0,
		"dur": 0.0,
		"settle_t": 0.0,
		"trail_t": 0.0,
		"trail_dur": 0.0,
		"hit_bottom": false,
		"stage2_pending": false,
		"stage2_to": 0.0,
		"stage2_label": "",
	}
	_atb_vis.append(rec)
	return rec

func _snap_all_atb_visuals() -> void:
	_atb_vis.clear()
	for u in units:
		if not (u is Dictionary):
			continue
		var rec := _ensure_atb_vis(u)
		var cur := clampf(float(_display_unit(u).get("atb", 0.0)), ATB_MIN, ATB_MAX)
		rec["vis_atb"] = cur
		rec["last_seen_atb"] = cur
		rec["from_atb"] = cur
		rec["to_atb"] = cur
		rec["kind"] = ""
		rec["amount"] = 0
		rec["t"] = 0.0
		rec["dur"] = 0.0
		rec["settle_t"] = 0.0
		rec["trail_t"] = 0.0
		rec["trail_dur"] = 0.0
		rec["hit_bottom"] = false
		rec["stage2_pending"] = false

func _start_atb_slide(u: Dictionary, from_atb: float, to_atb: float, kind: String, amount: int = 0, hit_bottom: bool = false, rebound_to: float = NAN, rebound_label: String = "") -> void:
	if u.is_empty() or DisplayServer.get_name() == "headless":
		return
	var rec := _ensure_atb_vis(u)
	var f_val := clampf(from_atb, ATB_MIN, ATB_MAX)
	var t_val := clampf(to_atb, ATB_MIN, ATB_MAX)
	# 同段连击连续触发杀气时，无缝从当前视觉位置接续后退并累加显示杀气量
	if kind == "shaqi" and String(rec.get("kind", "")) == "shaqi" and float(rec.get("trail_t", 0.0)) < float(rec.get("trail_dur", 0.0)):
		f_val = float(rec.get("vis_atb", f_val))
		amount += int(rec.get("amount", 0))
	var dist := absf(t_val - f_val)
	if dist < 4.0 and not hit_bottom:
		return
	var dur := 0.22
	var settle := 0.0
	var trail := 0.0
	if kind == "shaqi":
		# 对齐原版 TimeAdd 每刻 -20 的肉眼可读击退节奏：小杀气 0.28s 利落一震，大杀气 0.50~0.72s 凌厉击退
		dur = clampf(0.18 + dist / 880.0, 0.28, 0.72)
		settle = 0.14 if hit_bottom else 0.10
		trail = 0.56 if hit_bottom else 0.44
	elif kind == "boost":
		dur = clampf(0.16 + dist / 1050.0, 0.24, 0.50)
		settle = 0.08
		trail = 0.36
	else:
		# 正常行动完毕归位（reset）：轻盈滑回，不阻塞时序推进、不显示受击红痕
		dur = 0.20
		settle = 0.0
		trail = 0.0
	rec["from_atb"] = f_val
	rec["vis_atb"] = f_val
	rec["to_atb"] = t_val
	rec["last_seen_atb"] = clampf(rebound_to, ATB_MIN, ATB_MAX) if not is_nan(rebound_to) else t_val
	rec["kind"] = kind
	rec["amount"] = maxi(0, amount)
	rec["label"] = ""
	rec["t"] = 0.0
	rec["dur"] = dur
	rec["settle_t"] = settle
	rec["trail_t"] = 0.0
	rec["trail_dur"] = trail
	rec["hit_bottom"] = hit_bottom
	rec["stage2_pending"] = not is_nan(rebound_to)
	rec["stage2_to"] = clampf(rebound_to, ATB_MIN, ATB_MAX) if not is_nan(rebound_to) else 0.0
	rec["stage2_label"] = rebound_label

func _has_blocking_atb_slide() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	for rec in _atb_vis:
		var u: Variant = rec.get("unit", null)
		if not (u is Dictionary) or not bool((u as Dictionary).get("alive", false)):
			continue
		var kind := String(rec.get("kind", ""))
		if kind != "shaqi" and kind != "boost":
			continue
		if bool(rec.get("stage2_pending", false)):
			return true
		if float(rec.get("t", 0.0)) < float(rec.get("dur", 0.0)) + float(rec.get("settle_t", 0.0)):
			return true
	return false

func _visual_atb_of(u: Dictionary) -> float:
	var rec := _find_atb_vis(u)
	if not rec.is_empty():
		return float(rec.get("vis_atb", float(_display_unit(u).get("atb", 0.0))))
	return float(_display_unit(u).get("atb", 0.0))

func _visual_atb_state(u: Dictionary) -> Dictionary:
	var disp := _display_unit(u)
	var fallback := clampf(float(disp.get("atb", 0.0)), ATB_MIN, ATB_MAX)
	var rec := _find_atb_vis(u)
	if rec.is_empty():
		return {"vis_atb": fallback, "kind": "", "fade": 0.0, "moving": false, "shake_x": 0.0}
	var kind := String(rec.get("kind", ""))
	var dur := float(rec.get("dur", 0.0))
	var t := float(rec.get("t", 0.0))
	var moving := (dur > 0.0 and t < dur)
	var fade := 0.0
	var shake_x := 0.0
	if kind == "shaqi" or kind == "boost":
		if moving:
			fade = 1.0
			var prog := clampf(t / maxf(0.01, dur), 0.0, 1.0)
			if kind == "shaqi":
				var amp := (4.2 if bool(rec.get("hit_bottom", false)) else 3.0) * (1.0 - prog * 0.65)
				shake_x = sin(t * 78.0) * amp
		else:
			var trail_dur := float(rec.get("trail_dur", 0.0))
			var trail_t := float(rec.get("trail_t", 0.0))
			if trail_dur > 0.0 and trail_t < trail_dur:
				fade = clampf(1.0 - (trail_t / trail_dur), 0.0, 1.0)
				if kind == "shaqi" and bool(rec.get("hit_bottom", false)) and trail_t < 0.14:
					shake_x = sin(trail_t * 95.0) * 4.8 * (1.0 - trail_t / 0.14)
	return {
		"vis_atb": float(rec.get("vis_atb", fallback)),
		"from_atb": float(rec.get("from_atb", fallback)),
		"kind": kind,
		"amount": int(rec.get("amount", 0)),
		"label": String(rec.get("label", "")),
		"hit_bottom": bool(rec.get("hit_bottom", false)),
		"moving": moving,
		"fade": fade,
		"shake_x": shake_x,
	}

func _update_atb_visuals(delta: float) -> void:
	var is_headless := DisplayServer.get_name() == "headless"
	for u in units:
		if not (u is Dictionary):
			continue
		var ud: Dictionary = u as Dictionary
		var rec := _ensure_atb_vis(ud)
		var disp := _display_unit(ud)
		var auth_atb := clampf(float(disp.get("atb", 0.0)), ATB_MIN, ATB_MAX)
		if is_headless or _prep_open or not bool(disp.get("alive", false)):
			rec["vis_atb"] = auth_atb
			rec["last_seen_atb"] = auth_atb
			rec["from_atb"] = auth_atb
			rec["to_atb"] = auth_atb
			rec["kind"] = ""
			rec["dur"] = 0.0
			rec["trail_dur"] = 0.0
			rec["stage2_pending"] = false
			continue

		var kind := String(rec.get("kind", ""))
		var dur := float(rec.get("dur", 0.0))
		var t := float(rec.get("t", 0.0))
		var active_move := (dur > 0.0 and t < dur)

		# 自动捕获所有非 _resolve_hit 通道产生的瞬时杀气（如西狂之怒啸、防御反杀气、传功+500 等）
		var prev_seen := float(rec.get("last_seen_atb", auth_atb))
		if not active_move and absf(auth_atb - prev_seen) >= 24.0:
			var diff := auth_atb - prev_seen
			if diff <= -24.0:
				_start_atb_slide(ud, prev_seen, auth_atb, "shaqi", roundi(-diff), auth_atb <= ATB_MIN + 0.5)
				kind = String(rec.get("kind", ""))
				dur = float(rec.get("dur", 0.0))
				t = float(rec.get("t", 0.0))
				active_move = (dur > 0.0 and t < dur)
			elif diff >= 55.0:
				_start_atb_slide(ud, prev_seen, auth_atb, "boost", roundi(diff), false)
				kind = String(rec.get("kind", ""))
				dur = float(rec.get("dur", 0.0))
				t = float(rec.get("t", 0.0))
				active_move = (dur > 0.0 and t < dur)
		rec["last_seen_atb"] = auth_atb

		if dur > 0.0:
			t += delta
			rec["t"] = t
			if t < dur:
				var p := clampf(t / dur, 0.0, 1.0)
				# 杀气倒退采用快出急刹曲线（受击瞬间猛弹后退、贴近落点刹停），兼顾原版干脆击退手感
				var ease_p := (1.0 - pow(1.0 - p, 2.2)) if kind == "shaqi" else (1.0 - pow(1.0 - p, 2.0))
				rec["vis_atb"] = lerpf(float(rec.get("from_atb", auth_atb)), float(rec.get("to_atb", auth_atb)), ease_p)
			else:
				var settle_t := float(rec.get("settle_t", 0.0))
				if bool(rec.get("stage2_pending", false)):
					rec["vis_atb"] = float(rec.get("to_atb", auth_atb))
					if t >= dur + settle_t:
						var s2_from := float(rec.get("to_atb", ATB_MIN))
						var s2_to := float(rec.get("stage2_to", auth_atb))
						var s2_lbl := String(rec.get("stage2_label", ""))
						rec["stage2_pending"] = false
						_start_atb_slide(ud, s2_from, s2_to, "boost", roundi(absf(s2_to - s2_from)), false)
						rec["label"] = s2_lbl
				else:
					# 滑行与停顿结束后时序已恢复推进，头像平滑跟随真实集气，避免停在旧落点再瞬移。
					rec["vis_atb"] = auth_atb if t >= dur + settle_t else float(rec.get("to_atb", auth_atb))
					var trail_dur := float(rec.get("trail_dur", 0.0))
					if trail_dur > 0.0:
						var tr_t := float(rec.get("trail_t", 0.0)) + delta
						rec["trail_t"] = tr_t
						if tr_t >= trail_dur:
							rec["kind"] = ""
							rec["dur"] = 0.0
							rec["trail_dur"] = 0.0
							rec["vis_atb"] = auth_atb
					elif t >= dur + settle_t:
						rec["kind"] = ""
						rec["dur"] = 0.0
						rec["vis_atb"] = auth_atb
		else:
			rec["vis_atb"] = auth_atb

func _release_strike() -> void:
	_strike_elapsed_signal.emit()

func _pause_strike(duration: float) -> void:
	_action_lock_t = duration + 0.10
	_schedule_fx(duration, _release_strike)
	await _strike_elapsed_signal

func _drain_strike() -> void:
	var duration := _strike_tail
	_strike_tail = 0.0
	if duration > 0.0:
		await _pause_strike(duration)
	# 资源表可能含特别长的特效，不能让下一段覆盖最后几帧。
	while not _over and _has_active_fx():
		await _pause_strike(0.04)

## 数值层按同段内的受击次序推演。用于显示的属性保留到该格的命中时刻。
## 每个单位独立存放，不把临时字段写进角色、战斗回放或存档。
func _hold_vitals(unit: Dictionary, delay: float) -> void:
	if delay <= 0.0 or unit.is_empty():
		return
	for previous in _vital_queue:
		if is_same(previous.unit, unit) and previous.delay >= delay:
			return
	var pending := {"unit":unit, "view":unit.duplicate(), "delay":delay}
	_vital_queue.append(pending)
	_schedule_fx(delay, func() -> void:
		for i in _vital_queue.size():
			if is_same(_vital_queue[i], pending):
				_vital_queue.remove_at(i)
				break)

func _display_unit(unit: Dictionary) -> Dictionary:
	for pending in _vital_queue:
		if is_same(pending.unit, unit):
			return pending.view
	return unit

func _battle_frame() -> float:
	if Game != null and Game.settings != null:
		return clampf(float(Game.settings.battle_delay_ms) / 1000.0, 0.010, 0.200)
	return BATTLE_FRAME

func _readout_time(impact: float, effect: String) -> float:
	var frames := int(_resolve_etf(effect).get("count", 0))
	return impact + (frames * _battle_frame() if frames > 0 else 4 * FALLBACK_FX_DT) + HIT_PAUSE

func _segment_duration(impact: float, ripple: float, effect: String) -> float:
	return _readout_time(impact, effect) + maxf(IMPACT_HOLD_DUR, ripple - HIT_PAUSE)

var _strike_elapsed := 0.0  # 本帧已经过的起手时间，防止延迟起手和首帧特效错开
var _delayed_fx_queue: Array = []      # [{"delay": float, "cb": Callable}]
var _shake_t := 0.0
var _shake_dur := 0.0
var _shake_amp := 0.0
var _chain_text: Label
var _chain_age := 0.0
var _skill_banner_t := 0.0
var _skill_banner_dur := 1.6
var _anim_speed_mult: float = 1.0
var _hitstop_t: float = 0.0
var _special_dim_t: float = 0.0
var _special_dim_dur: float = 0.0
var _special_dim_col: Color = Color(0.04, 0.02, 0.02, 0.36)
var _combo_link_fx: Dictionary = {}

var cam: Camera2D
var _ui_root: Control
var _status_label: Label
var _head_label: Label
var _skill_banner: PanelContainer
var _skill_banner_title: Label
var _skill_banner_sub: Label
var _cast_lines: Array[Label] = []
var _cast_backplate: Panel
var _cast_header: Label
var _cast_lines_t := 0.0
var _cast_tier := 1
var _cast_age := 0.0
var _cast_cue_age := 0.0
var _solo_announcement := false
var _solo_announce_sizes: Dictionary = {}
var _solo_announce_rows: Array[Dictionary] = []
var _solo_main_slot := -1
var _solo_light_at := -1.0
var _solo_light_strength := 0.0
var _solo_title_base := Color.WHITE
var _solo_line_base_colors: Dictionary = {}
var _cast_cue_order: Array[int] = []
var _cast_history: Array[String] = []
var _cast_report_button: Button
var _cast_report: AcceptDialog
var _cast_report_body: RichTextLabel
var _cast_source := ""
var _cast_report_raw: Array = []
var _cast_anchor := Vector2(24.0, 112.0)
var _cast_anchor_cell := Vector2i(-1, -1)
var _audit_context: Dictionary = {}
var _audit_active_context: Dictionary = {}
var _audit_path := "user://popup_audit.log"
var _battle_dssm := 0
var _solo_charge := SoloCharge.new()
var _fusion_cast := FusionCast.new()
var _solo_pose: Dictionary = {}
var _special_banner_panel: PanelContainer
var _victory_banner: PanelContainer
var _result_panel: Control
var _result_rewards_label: Label
var _result_alloc_panel: VBoxContainer
var _result_alloc_label: Label
var _result_alloc_preview: Label
var _result_alloc_commit_btn: Button
var _result_alloc_undo_btn: Button
var _result_back_btn: Button
var _pending_alloc: Dictionary = {"攻击力": 0, "防御力": 0, "轻功": 0}
var _menu_panel: Control
var _touch_stick: Control
var _touch_confirm: Button
var _touch_repeat := 0.0
var _touch_dir := -1
var _move_btn: Button
var _attack_btn: Button
var _doctor_btn: Button
var _decpoison_btn: Button
var _poison_btn: Button
var _item_btn: Button
var _tgrts_btn: Button
var _view_btn: Button
var _retreat_btn: Button
var _menu_auto_btn: Button
var _auto_toggle_btn: Button
var _speed_toggle_btn: Button
var _rogue_hud_row: HFlowContainer = null
var _skill_panel: Control
var _skill_list: VBoxContainer
var _item_panel: Control
var _item_list: VBoxContainer
var _tactics_panel: Control
var _tactics_list: VBoxContainer
var _yungong_panel: Control
var _yungong_list: VBoxContainer
## 战斗态暗器选格（War_UseAnqi）：当前待投掷暗器物品信息
var _tgrts_pending_unit: Dictionary = {}
var _badao_menu: PopupMenu = null
var _wxb_lime := false
var _huanhua_menu: PopupMenu = null
var _huanhua_items: Array = []
var _huimou_menu: PopupMenu = null
var _yirong_menu: PopupMenu = null
var _yirong_items: Array = []
var _yushou_menu: PopupMenu = null
var _yushou_mode: String = ""
var _yushou_items: Array = []
var _yushou_pet_index: int = -1
var _war_map_gates: Dictionary = {}
var _yinjiu_menu: PopupMenu = null
## Round 84：独孤九剑招式菜单
var _jianzhao_menu: PopupMenu = null
## Round 91：KFZS 招式选择菜单
var _kfzs_menu: PopupMenu = null
var _range_menu: PopupMenu
# Round 92：内讧 / 逆转乾坤（NZQK）状态与选择控件
var _nzqk_state: Dictionary = Rules.nzqk_new_state()
var _revive_state: Dictionary = {}
var _nzqk_control: Dictionary = {}
var _nzqk_cells: Array = []
var _nzqk_hover: Vector2i = Vector2i.ZERO
var _nzqk_mode_cur: int = 0
## Round 85：基础/扩展特色指令二选一菜单
var _tgrts_pick_menu: PopupMenu = null
var _yinjiu_hjcs: int = 0
var _war_map_asfw: Dictionary = {}
var _war_map_mark4: Dictionary = {}      # Vector2i -> int（原版战场图层 4：本次攻击段的范围标记；每段开头 CleanWarMap(4,0)）
var _fashu_menu: PopupMenu = null
var _fashu_target_menu: PopupMenu = null
var _fashu_targets: Array = []
var _anqi_item_id: String = ""
var _anqi_item_int: int = -1
var _anqi_life: int = 0
var _anqi_poison: int = 0
## Round 14 战斗丹药：WAR.TakePill（队内服药计数）/ WAR.Steal（豹胎易筋丸偷药态，暂恒 false）
var _take_pill: int = 0
var _war_steal: bool = false
var _war_food_found: bool = false # WAR.ZJZ，人物81每场战斗至多一次食材奖励。
## 战斗中胡青牛（ID16）选队友服药的待定物品
var _pill_item_id: String = ""
var _time_bar: TimeBarControl
var _status_card: UnitStatusCard
var _talent_inspect_btn: Button
var _talent_popup: Control
var _talent_unit: Dictionary = {}
var _talent_vitals := Vector4i.ZERO
var _prep_panel: PanelContainer
var _prep_roster_box: VBoxContainer
var _prep_count_label: Label
var _prep_start_btn: Button
var _hover_unit: Dictionary = {}
## 本场背包副本（来源 save_state.inventory，即原版 JY.Base 物品N/物品数量N 口径）；
## 只在本地扣减，不回写 ContentDB 状态。
var _battle_inventory: Array = []
var _battle_routes: Dictionary = {}
var _yanji_silver_pending := 0

static var _atlas_cache: Dictionary = {}
static var _fight_cache: Dictionary = {}
static var _walk_cache: Dictionary = {}
static var _head_cache: Dictionary = {}

func _ready() -> void:
	_battle_dssm = 0
	_ensure_water_ids()
	if Game != null:
		Game.active_battle_scene = self
	_capture_battle_line_counts()
	cam = Camera2D.new()
	add_child(cam)
	cam.make_current()
	if not _request.is_empty():
		# 事件驱动（WarMain/ReBattle/TryBattle）：warid → 真实 64×64 战场图层 + 敌我双方；不读 replay 样例。
		_embedded = true
		_replay_playback = bool(_request.get("replay_playback", false))
		if _replay_playback:
			_replay_override_base = (_request.get("replay_base", {}) as Dictionary).duplicate(true) if _request.get("replay_base", null) is Dictionary else {}
			_replay_events_in = (_request.get("replay_events", []) as Array).duplicate(true) if _request.get("replay_events", null) is Array else []
			_replay_cursor = 0
			_replay_paused = false
			_replay_speed = 1.0
			_replay_step_delay = 0.35
			_replay_exhausted_fallback = false
			_replay_restart_requested = false
		_head = _request_head()
		_init_battle_inventory()
		_battle_war_id = int(_request.get("warid", -1))
		_war_id = clampi(int(_request.get("map_id", 0)), 0, 33)
		_war_submap_id = String(_request.get("submap_id", ""))
		_load_war_layer()
		if _battle_war_id == 246 and int(_request.get("melee_mode", 0)) == 1:
			_melee_mode = 1
			_melee_arena(true)
		_deploy_from_request()
		if _request.get("prep", null) is Dictionary and not (_request["prep"] as Dictionary).is_empty():
			_prep_data = (_request["prep"] as Dictionary).duplicate(true)
			_prep_open = bool(_prep_data.get("show_prep", false))
	else:
		_load_replay()
		_init_battle_inventory()
		_resolve_war_id()
		_battle_war_id = int(_head.get("战斗ID", -1))
		_war_submap_id = ""
		_load_war_layer()
		_deploy()
	# Round 83：WAR.ZDDH = 当前战斗号，同步到单位/上下文（原版大量战号特例判定依赖它）
	for u_v in units:
		if u_v is Dictionary:
			(u_v as Dictionary)["zddh"] = _battle_war_id
			if _melee_mode == 1: (u_v as Dictionary)["melee_mode"] = 1
	_turn_ticks = 0
	_turn_tick_accum = 0.0
	_replay_init_seed()
	_opening_rolls.clear()
	_battle_start_rules_applied = false
	if _prep_open and not _replay_playback:
		_rebuild_allies_from_prep()
	else:
		Rules.set_opening_atb(units, _event_base(), _battle_war_id, _opening_rolls)
		_apply_battle_start_rules_once()
	for u_v in units:
		if u_v is Dictionary:
			_recalc_unit_speed(u_v as Dictionary)
	_snap_all_atb_visuals()
	_init_unit_facings()
	_cam_target = _units_center_world()
	cam.global_position = _cam_target
	_build_ui()
	if _prep_open:
		_refresh_prep_panel()
		if _status_label != null:
			_status_label.text = "战前选人：全员默认待命，请点选出战队员后再点「开始战斗」（或按 Enter / Space 开战）"
			if MobileUI.active:
				_status_label.text = "请点选出战队员后，再点「开始战斗」"
	elif not _offer_preformation() and not _offer_pre_huanhua() and not _special_start_msgs.is_empty() and _status_label != null:
		_status_label.text = "；".join(_special_start_msgs)
	var fixed_bgm: String = SpecialRules.fixed_bgm_for(_battle_war_id)
	if fixed_bgm.is_empty():
		fixed_bgm = String(_request.get("fixed_bgm", ""))
	if not bool(_request.get("_bgm_started", false)):
		AudioManager.play_battle_bgm(fixed_bgm)
	_replay_start()
	queue_redraw()

## 事件战斗入口：request 结构见 EventBattleBridge._build_request()（allies/enemies/inventory/map_id/warid...）。
## 只允许在 add_child 之前调用；独立启动 battle.tscn 时不调用，行为与旧版一致。
func configure(request: Dictionary) -> void:
	_request = request.duplicate(true)
	_zyhb_state = 0
	_zyhb_actor = {}
	_counter_control = {}
	_counter_finish_gauge = 0.0

func _request_head() -> Dictionary:
	return {
		"难度": int(_request.get("difficulty", 0)),
		"天气": int(_request.get("weather", -1)),
		"子场景ID": int(_request.get("scene_id", -1)),
		"战斗ID": int(_request.get("warid", -1)),
		"网战战场": int(_request.get("map_id", 0)),
		"玩家数量": (_request.get("allies", []) as Array).size() + (_request.get("enemies", []) as Array).size(),
	}

# ---------------- 数据载入 ----------------

func _load_replay() -> void:
	_head = ContentDB.get_replay_head()

## 头部信息核对行：难度 / 天气 / 子场景ID / 战斗ID / 网战战场 / 玩家数量。
func _head_text() -> String:
	var title := String(_request.get("title", ""))
	if not title.is_empty():
		return title
	if _war_submap_id != "":
		var sc := ContentDB.get_scene(_war_submap_id)
		var sn := String(sc.get("name", ""))
		if not sn.is_empty():
			return "%s · 战斗" % sn
	return ""

## 战场 bin 选择：网战战场 / 战斗ID 与 war bin 序号（0..33）的对应关系未解码（规格 §12.5），
## 本轮先把命中值钳到 0..33，越界回退 0；映射表落地前保持 TODO_USER。
func _resolve_war_id() -> void:
	var raw := int(_head.get("网战战场", 0))
	if raw < 0 or raw > 33:
		raw = int(_head.get("战斗ID", 0)) % 34
	_war_id = clampi(raw, 0, 33)

func _ensure_water_ids() -> void:
	if not _water_ids.is_empty():
		return
	for r_v in MapData.WATER_RAW_RANGES:
		var r: Array = r_v
		var lo: int = int(r[0]) >> 1
		var hi: int = int(r[1]) >> 1
		for tid in range(lo, hi + 1):
			_water_ids[tid] = true

func _load_war_layer() -> void:
	_ensure_water_ids()
	var total := WAR_SIZE * WAR_SIZE
	_war_earth = PackedInt32Array()
	_war_surface = PackedInt32Array()
	_war_build = PackedInt32Array()
	_war_height_b = PackedInt32Array()
	_war_height_d = PackedInt32Array()
	_war_blocked = PackedByteArray()
	_war_earth.resize(total)
	_war_surface.resize(total)
	_war_build.resize(total)
	_war_blocked.resize(total)

	# 优先加载指定子地图作为战场（如木桩战 warid=226 使用寻梦阁 70、warid=322 使用少林后山 115）
	if _war_submap_id != "":
		var sub_earth := AssetLoader.resolve("maps/sub/%s/earth.bin" % _war_submap_id)
		if FileAccess.file_exists(sub_earth):
			_war_div2 = false
			_war_earth = _read_i16_file(sub_earth, total)
			var sub_surf := AssetLoader.resolve("maps/sub/%s/surface.bin" % _war_submap_id)
			if FileAccess.file_exists(sub_surf):
				_war_surface = _read_i16_file(sub_surf, total)
			var sub_bld := AssetLoader.resolve("maps/sub/%s/building.bin" % _war_submap_id)
			if FileAccess.file_exists(sub_bld):
				_war_build = _read_i16_file(sub_bld, total)
			var sub_bx := AssetLoader.resolve("maps/sub/%s/buildx.bin" % _war_submap_id)
			if FileAccess.file_exists(sub_bx):
				_war_height_b = _read_i16_file(sub_bx, total)
			else:
				_war_height_b.resize(total)
			var sub_by := AssetLoader.resolve("maps/sub/%s/buildy.bin" % _war_submap_id)
			if FileAccess.file_exists(sub_by):
				_war_height_d = _read_i16_file(sub_by, total)
			else:
				_war_height_d.resize(total)
			var sub_blk := AssetLoader.resolve("maps/sub/%s/blocked.bin" % _war_submap_id)
			if FileAccess.file_exists(sub_blk):
				var bf := FileAccess.open(sub_blk, FileAccess.READ)
				if bf != null:
					for i in total:
						_war_blocked[i] = int(bf.get_8())
					bf.close()
			else:
				for i in total:
					_war_blocked[i] = 1 if _war_build[i] > 0 else 0
			_apply_s_overrides()
			_war_atlas = AssetLoader.load_atlas("smap")
			_rebuild_war_draw_cache()
			return

	# 标准战场地图 maps/war/<0..33>.bin（原始值 = 2 * wmap_id，earth 4096 int16 + building 4096 int16）
	_war_div2 = true
	_war_height_b = PackedInt32Array()
	_war_height_d = PackedInt32Array()
	var path := AssetLoader.resolve("maps/war/%d.bin" % _war_id)
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	for i in total:
		var v := int(f.get_16())
		_war_earth[i] = v - 65536 if v >= 32768 else v
	for i in total:
		var v := int(f.get_16())
		_war_build[i] = v - 65536 if v >= 32768 else v
	f.close()
	for i in total:
		_war_blocked[i] = 1 if (_war_build[i] > 0 or _war_earth[i] <= 0) else 0
	_war_atlas = AssetLoader.load_atlas("wmap")
	_rebuild_war_draw_cache()

## 预烘焙静态战场地面与预排序静态建筑/表面列表：
## 地面交给独立静态 Node2D 一次性提交到引擎渲染列表，建筑/表面预排好序按视口 O(1) 裁剪，
## 彻底消除每帧 2000 格 GDScript 双层循环与临时字典排序（安卓端帧率提升的核心路径）。
func _rebuild_war_draw_cache() -> void:
	_war_static_props.clear()
	if _war_ground_layer == null:
		_war_ground_layer = WarGroundLayer.new()
		_war_ground_layer.name = "WarGroundLayer"
		_war_ground_layer.z_index = -1
		add_child(_war_ground_layer)
	var earths: Array = []
	if _war_atlas != null and not _war_atlas.textures.is_empty() and not _war_earth.is_empty():
		var ts: float = _war_atlas.tile_scale
		var inv_ts_bs: float = BS / ts
		var surf_size: int = _war_surface.size()
		var bld_size: int = _war_build.size()
		for s in range(0, WAR_SIZE * 2 - 1):
			var x_lo := maxi(0, s - (WAR_SIZE - 1))
			var x_hi := mini(WAR_SIZE - 1, s)
			for x in range(x_lo, x_hi + 1):
				var y := s - x
				var c := Vector2i(x, y)
				var p := cell_world(c)
				var idx := y * WAR_SIZE + x
				var eid := _war_earth[idx]
				if eid > 0:
					var eframes := _wmap_frames(eid)
					if not eframes.is_empty():
						var ef: Dictionary = eframes[0]
						var etex: Texture2D = _war_atlas.textures[int(ef.get("atlas", 0))]
						if etex != null:
							var erect: Rect2 = ef.rect
							var edest := Rect2(p - Vector2(ef.anchor) * inv_ts_bs, erect.size * inv_ts_bs)
							earths.append([etex, edest, erect])
				if idx < bld_size and _war_build[idx] > 0:
					var bframes := _wmap_frames(_war_build[idx])
					if not bframes.is_empty():
						var bf: Dictionary = bframes[0]
						var btex: Texture2D = _war_atlas.textures[int(bf.get("atlas", 0))]
						if btex != null:
							var bpos := p - Vector2(0.0, _cell_height_b(c) * BS)
							var brect: Rect2 = bf.rect
							var bdest := Rect2(bpos - Vector2(bf.anchor) * inv_ts_bs, brect.size * inv_ts_bs)
							_war_static_props.append([float(s), float(x), 0, btex, bdest, brect, p.x, p.y])
				if idx < surf_size and _war_surface[idx] > 0:
					var sframes := _wmap_frames(_war_surface[idx])
					if not sframes.is_empty():
						var sf: Dictionary = sframes[0]
						var stex: Texture2D = _war_atlas.textures[int(sf.get("atlas", 0))]
						if stex != null:
							var spos := p - Vector2(0.0, _cell_height_d(c) * BS)
							var srect: Rect2 = sf.rect
							var sdest := Rect2(spos - Vector2(sf.anchor) * inv_ts_bs, srect.size * inv_ts_bs)
							_war_static_props.append([float(s), float(x), 2, stex, sdest, srect, p.x, p.y])
	_war_ground_layer.earth_draws = earths
	_war_ground_layer.queue_redraw()

func _apply_s_overrides() -> void:
	var raw_ov: Variant = _request.get("s_overrides", null)
	if not (raw_ov is Dictionary):
		return
	var ov: Dictionary = raw_ov as Dictionary
	for k_v in ov.keys():
		var parts: PackedStringArray = String(k_v).split(",")
		if parts.size() != 3:
			continue
		if not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int():
			continue
		var x: int = int(parts[0])
		var y: int = int(parts[1])
		var lv: int = int(parts[2])
		if x < 0 or x >= WAR_SIZE or y < 0 or y >= WAR_SIZE:
			continue
		var i: int = y * WAR_SIZE + x
		var val: int = int(ov[k_v])
		match lv:
			0:
				_war_earth[i] = val >> 1
			1:
				_war_build[i] = val >> 1
				_war_blocked[i] = 1 if (val >> 1) > 0 else 0
			2:
				_war_surface[i] = val >> 1
			4:
				_war_height_b[i] = val
			5:
				_war_height_d[i] = val

static func _read_i16_file(path: String, count: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(count)
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var available: int = mini(count, int(f.get_length() / 2))
	for i in available:
		var v := int(f.get_16())
		out[i] = v - 65536 if v >= 32768 else v
	f.close()
	return out

func _in_war_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < WAR_SIZE and c.y < WAR_SIZE

# 170025–170107、170249–170278、161477–161517、161694–161705。
func _melee_arena(closed: bool) -> void:
	for y in range(21, 40):
		for x in range(18, 37):
			var idx := y * WAR_SIZE + x
			if idx >= _war_build.size() or idx >= _war_earth.size() or idx >= _war_blocked.size():
				continue
			var edge_x := x == 18 or x == 36
			var edge_y := y == 21 or y == 39
			var corner := edge_x and edge_y
			if edge_x or edge_y:
				var wall := (2960 if corner else 1174) if closed else 0
				_war_build[idx] = wall if _war_div2 else wall >> 1
				_war_blocked[idx] = int(closed)
			if corner or (closed and not edge_x and not edge_y):
				var floor_id := 1174 if closed and corner else 1216
				_war_earth[idx] = floor_id if _war_div2 else floor_id >> 1
	_rebuild_war_draw_cache()
	queue_redraw()

func _melee_begin_ai(actor: Dictionary) -> void:
	if _melee_mode != 1 or actor.team != "enemy" or _melee_count >= _melee_limit or not _melee_switched.is_empty():
		return
	# 159399–159478。只剩两名敌人时结束互斗，当前行动后才撤栏。
	if _alive_count("enemy") <= 2:
		_melee_mode = 2
		for unit in units:
			unit["melee_mode"] = 2
		return
	for unit in units:
		if not is_same(unit, actor) and unit.team == "enemy":
			unit.team = "ally"
			_melee_switched.append(unit)

func _melee_end_ai() -> void:
	for unit in _melee_switched:
		if unit.team == "ally":
			unit.team = "enemy"
	_melee_switched.clear()
	if _melee_mode == 2:
		_melee_arena(false)
		_melee_mode = 3
		for unit in units:
			unit["melee_mode"] = 3

func _melee_hit(actor: Dictionary, target: Dictionary, segment: Dictionary) -> void:
	if _melee_mode != 1:
		return
	# 129136–129144、97000–97017。一次出招段只加一次，主角挨打时重置。
	if not segment.has("melee_counted"):
		if not Rules.match_zj(Rules._unit_pid(actor), _event_base()):
			_melee_count += 1
		segment["melee_counted"] = true
	if Rules.match_zj(Rules._unit_pid(target), _event_base()):
		if _melee_count >= _melee_limit:
			_melee_limit = maxi(3, _melee_limit - 1)
		_melee_count = 0

func _is_war_blocked(c: Vector2i) -> bool:
	if not _in_war_bounds(c):
		return true
	var i := c.y * WAR_SIZE + c.x
	if i < _war_blocked.size() and _war_blocked[i] != 0:
		return true
	if i < _war_build.size() and _war_build[i] > 0:
		return true
	_ensure_water_ids()
	if i < _war_earth.size():
		var eid_norm: int = (_war_earth[i] >> 1) if _war_div2 else _war_earth[i]
		if _water_ids.has(eid_norm):
			return true
	return false

# ---------------- 部署 ----------------

func _deploy() -> void:
	units = []
	var used: Dictionary = {}
	var persons: Dictionary = ContentDB.get_replay_persons()
	if persons.is_empty():
		units = _placeholder_units()
		for u in units:
			u["atb"] = 0.0
		return
	var stands: Array = ContentDB.get_stand_positions()
	var ally_i := 0
	var enemy_i := 0
	for code in persons:
		var props: Dictionary = persons[code]
		var team := "ally" if str(code) == "0" else "enemy"
		var stand_idx: int = ally_i if team == "ally" else (stands.size() - 1 - enemy_i)
		var pos: Dictionary = stands[clampi(stand_idx, 0, stands.size() - 1)]
		var cell := _request_cell(int(pos.get("x", 32)), int(pos.get("y", 32)), team, used)
		used[cell] = true
		var u := _build_unit(str(code), props, team, cell)
		units.append(u)
		if team == "ally":
			ally_i += 1
		else:
			enemy_i += 1

## 事件战斗部署：参战者直接落位到原版 WAR 表的 64×64 真实战场坐标（不压缩为 10×6）。
func _deploy_from_request() -> void:
	units = []
	var used: Dictionary = {}
	for spec in _request.get("allies", []):
		if spec is Dictionary:
			_add_request_unit(spec, "ally", used)
	for spec in _request.get("enemies", []):
		if spec is Dictionary:
			_add_request_unit(spec, "enemy", used)

func _add_request_unit(spec: Dictionary, team: String, used: Dictionary) -> void:
	var pid := int(spec.get("person_id", 0))
	var props: Dictionary = spec.get("props", {})
	var cell := _request_cell(int(spec.get("x", -1)), int(spec.get("y", -1)), team, used)
	used[cell] = true
	var is_party := team == "ally" and bool(spec.get("is_party", true))
	var u := _build_unit(str(pid), props, team, cell, is_party)
	u["person_id"] = pid
	u["auto_ai"] = not is_party
	units.append(u)

## 64×64 真实战场站位：直接采用原版坐标，越界时给战场中心两侧默认位，被占或阻挡则按曼哈顿距离找最近空位。
func _request_cell(x: int, y: int, team: String, used: Dictionary) -> Vector2i:
	var target := Vector2i(x, y)
	var was_in_bounds: bool = _in_war_bounds(target)
	if not was_in_bounds:
		target = Vector2i(35 if team == "ally" else 29, 32)
	if not used.has(target):
		if not _is_war_blocked(target):
			return target
		if was_in_bounds and _war_submap_id != "":
			for dir_v in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1)]:
				var nb: Vector2i = target + dir_v
				if _in_war_bounds(nb) and not _is_war_blocked(nb):
					return target
	for d in range(1, WAR_SIZE):
		for dx in range(-d, d + 1):
			for dy in range(-d, d + 1):
				if absi(dx) + absi(dy) != d:
					continue
				var c := target + Vector2i(dx, dy)
				if _in_war_bounds(c) and not used.has(c) and not _is_war_blocked(c):
					return c
	return target

func _init_unit_facings() -> void:
	for u in units:
		var foe := _nearest_foe(u)
		if not foe.is_empty():
			u["dir"] = _calc_towards(u.cell, foe.cell)
		else:
			u["dir"] = 2 if u.team == "ally" else 1

func _units_center_world() -> Vector2:
	if units.is_empty():
		return cell_world(Vector2i(WAR_SIZE / 2, WAR_SIZE / 2))
	var sum := Vector2.ZERO
	var cnt := 0
	for u in units:
		if u.alive:
			var uc: Vector2i = u.cell
			sum += cell_world(uc) - Vector2(0.0, _cell_height_b(uc) * BS)
			cnt += 1
	return sum / float(maxi(cnt, 1))

static func _calc_towards(from_c: Vector2i, to_c: Vector2i) -> int:
	var d := to_c - from_c
	if d == Vector2i.ZERO:
		return 0
	# 对齐 Point.h Towards：0 右上(0,-1) / 1 右下(+1,0) / 2 左上(-1,0) / 3 左下(0,+1)
	if absi(d.y) >= absi(d.x):
		return 0 if d.y < 0 else 3
	return 2 if d.x < 0 else 1

## 165536–165542：War_Direct 同格时返回当前人物朝向，不是 _calc_towards 的固定 0。
## 122622、122713：合击双方朝向都取 War_Direct；同格选格时保持/反向当前朝向。
static func _war_direct_towards(actor: Dictionary, to_c: Vector2i) -> int:
	var from_c: Vector2i = actor.get("cell", Vector2i.ZERO)
	if from_c == to_c:
		return int(actor.get("dir", 0))
	return _calc_towards(from_c, to_c)

## 人物基表回查：战斗代号 = 表 key = 资产序号（0 基）。replay 快照字段优先，基表补资产序号与槽位。
func _role_for(code: String) -> Dictionary:
	# 畅想主角（Person[0] 由 ClonePerson 从 #clone_role_id 复制）：走路/战斗资产沿用克隆源。
	if code == "0" and ContentDB != null:
		var hero: Dictionary = ContentDB.get_hero()
		var crid := str(hero.get("clone_role_id", ""))
		if crid.is_valid_int() and int(crid) > 0:
			var src: Dictionary = ContentDB.get_role(crid)
			if not src.is_empty():
				var merged: Dictionary = src.duplicate(true)
				merged["id"] = "0"
				merged["head_id"] = str(hero.get("head_id", merged.get("head_id", "0")))
				return merged
	return ContentDB.get_role(code)

## 从 replay 176 字段快照 + roles.json 基表组装战斗单位；未解码 / 为 0 的字段保留原值，不编造数值。
func _build_unit(code: String, props: Dictionary, team: String, cell: Vector2i, party_member: bool = true) -> Dictionary:
	var role := _role_for(code)
	var role_attrs: Dictionary = role.get("attrs", {})

	var hp := int(props.get("生命", 0))
	var hp_max := int(props.get("生命最大值", 0))
	if hp <= 0:
		hp = hp_max
	var mp := int(props.get("内力", 0))
	var mp_max := int(props.get("内力最大值", 0))

	# 攻防轻：replay 快照已是具名字段（攻击力/防御力/轻功），顺序可靠；
	# 基表 attrs.攻防轻 三项顺序未定（idx39/40/41 同值，见规格 §4.1 / §12.1），不得按数组下标写死公式。
	var atk := int(props.get("攻击力", 0))
	var def := int(props.get("防御力", 0))
	var agi := int(props.get("轻功", 0))
	var eq := _collect_equip_bonuses(props)
	var atk_jc := int(eq.get("atk_jc", 0))
	var def_jc := int(eq.get("def_jc", 0))
	var agi_jc := int(eq.get("agi_jc", 0))

	# 收集全部已学武功（武功1..12 + 武功等级1..12，供战斗中切换招式与判定射程）
	var skills_list: Array = []
	for si_k in range(1, 13):
		var sid_k := int(props.get("武功%d" % si_k, 0))
		if sid_k <= 0:
			continue
		var sraw_lv := int(props.get("武功等级%d" % si_k, 0))
		var slv: int = Rules.skill_level_of(sraw_lv)
		var sd := ContentDB.get_skill(str(sid_k))
		if sd.is_empty():
			continue
		var s_jy: Dictionary = sd.get("jy", {}) if sd.get("jy", null) is Dictionary else {}
		var wg_type := int(s_jy.get("武功类型", 0))
		# 过滤纯内功/轻功（11/12/13），外功/特技可出招；若全为内功仍保留首项兜底
		skills_list.append({
			"id": sid_k,
			"name": "衡山五神剑" if sid_k == 32 and Rules.match_id(int(props.get("person_id", int(code))), 20, _event_base()) and Rules.wuyue_jf({"raw_props":props}) else ContentDB.display(sd.get("name", "武功#%d" % sid_k)),
			"level": slv,
			"raw_level": sraw_lv,
			"dict": sd,
			"effect_id": str(sd.get("effect_id", "")),
			"wg_type": wg_type,
			"slot": si_k,
		})
	if skills_list.is_empty() and not role.get("skills", []).is_empty():
		var rs: Dictionary = role.get("skills", [])[0]
		var rsid := int(rs.get("id", 0))
		if rsid > 0:
			var rsd := ContentDB.get_skill(str(rsid))
			if not rsd.is_empty():
				var r_lv: int = clampi(int(rs.get("level", 1)), 1, Rules.LEVEL_CAP)
				var r_raw_lv: int = 990 if r_lv >= Rules.LEVEL_CAP else (r_lv - 1) * 100
				skills_list.append({
					"id": rsid,
					"name": ContentDB.display(rsd.get("name", "")),
					"level": r_lv,
					"raw_level": r_raw_lv,
					"dict": rsd,
					"effect_id": str(rsd.get("effect_id", "")),
					"wg_type": int((rsd.get("jy", {}) as Dictionary).get("武功类型", 0)),
					"slot": 1,
				})

	var skill_id := 0
	var skill_level := 1
	var skill_raw_level := 0
	var skill_name := ""
	var skill: Dictionary = {}
	var effect_id := ""
	var active_idx := 0
	var base_early: Dictionary = Game.event_ctx.base if (Game != null and Game.event_ctx != null) else {}
	var pid_early: int = int(props.get("person_id", int(code) if code.is_valid_int() else -1))
	if not skills_list.is_empty():
		for idx_s in skills_list.size():
			var sk_e: Dictionary = skills_list[idx_s]
			if Rules.can_use_skill_as_attack(pid_early, int(sk_e.get("slot", 0)), int(sk_e.get("id", 0)),
					sk_e.get("dict", {}), base_early, {"person_id": pid_early, "raw_props": props}):
				active_idx = idx_s
				break
		var cur_sk: Dictionary = skills_list[active_idx]
		skill_id = int(cur_sk.get("id", 0))
		skill_level = int(cur_sk.get("level", 1))
		skill_raw_level = int(cur_sk.get("raw_level", 0))
		skill_name = String(cur_sk.get("name", ""))
		skill = cur_sk.get("dict", {})
		effect_id = String(cur_sk.get("effect_id", ""))
	var role_jy: Dictionary = role.get("jy", {}) if role.get("jy", null) is Dictionary else {}
	var curr_ng: int = int(props.get("主运内功", role_jy.get("主运内功", 0)))
	var tf_ng: int = int(props.get("天赋内功", role_jy.get("天赋内功", 0)))
	var curr_qg: int = int(props.get("主运轻功", role_jy.get("主运轻功", 0)))
	var tf_qg: int = int(props.get("天赋轻功", role_jy.get("天赋轻功", 0)))
	# Health_in_Battle 185059–185180：非队伍通常自动运行天赋功法，标准7/8/9另有天赋内功特例。
	var auto_war_id := int(_request.get("warid", _battle_war_id))
	if team == "enemy" or (not party_member and auto_war_id != 292):
		if tf_ng > 0:
			curr_ng = tf_ng
		if tf_qg > 0:
			curr_qg = tf_qg
	if curr_ng == 0 and tf_ng in [85, 87, 88] and pid_early == 0 and int(base_early.get("标准", 0)) in [7, 8, 9]:
		curr_ng = tf_ng
	# 185181–185689：六人物已习得对应轻功且空运功栏，直接运行实际天赋轻功。
	if curr_qg == 0 and tf_qg > 0:
		for spec in [[607, 141], [1, 140], [60, 142], [5, 143], [116, 139], [184, 138]]:
			if Rules.match_id(pid_early, int(spec[0]), base_early) and Rules.passive_person_kf({"raw_props":props}, int(spec[1])):
				curr_qg = tf_qg
				break
	var battle_diff := maxi(1, int(_head.get("难度", 1)))
	var time_add: int = Rules.calc_time_add(agi + agi_jc, mp, mp_max, team == "ally", battle_diff, 0, curr_qg)

	# 立绘取图口径（规格 §10.5 / §12.15）：优先用角色的 fight_id；标准女主另行按原版
	# 覆盖为 fight300（见下）；缺图时兜底 fight000，避免退成方形头像。
	var head_id := str(int(props.get("头像代号", role.get("head_id", "0"))))
	var fight_id := str(role.get("fight_id", ""))
	# 原版标准女主把人物头像代号写成 300（dream_v2_zh.lua:3789/4104/4831/4840），
	# 战斗图集由 LoadFights 按头像代号加载（39443-39448），所以标准女主走 fight300 的
	# 五套动作。重制版头像/行走图沿用 500+标准 的展示约定，不能直接按 head_id 取图集；
	# 这里只匹配「标准模板 + 当前仍是标准女主头像 + pid 0 + 非畅想复制」的人物。
	var std_template := int(props.get("标准", base_early.get("标准", 0)))
	var std_female := false
	if pid_early == 0 and int(props.get("性别", role.get("sex", 0))) == 1 and std_template > 0:
		var hero_clone := 0
		if ContentDB != null:
			var hero_row: Dictionary = ContentDB.get_hero()
			var crid_h := str(hero_row.get("clone_role_id", ""))
			if crid_h.is_valid_int():
				hero_clone = int(crid_h)
		var head_num := int(head_id) if head_id.is_valid_int() else -1
		# 500+标准 是本工程的女性模板头像；300 是原版标准女主头像（若读入旧档）。
		std_female = hero_clone <= 0 and (head_num == 500 + std_template or head_num == 300)
	if std_female:
		fight_id = "300"
	if ContentDB.is_todo(fight_id):
		fight_id = ""
	var walk_id := str(role.get("walk_id", ""))
	if ContentDB.is_todo(walk_id):
		walk_id = ""
	var fight_key := "fight%03d" % int(fight_id) if fight_id != "" else "fight000"
	if _load_fight(fight_key).tex == null:
		fight_key = "fight000"
	# Round 94：五套出招动画（出招动画帧数1..5 / 出招动画延迟1..5）全部收集；
	#   站立沿用首组非零套（原版 WarCalPersonPic 115673-115678），出招按武功类型选套（War_ShowFight 170418-170449）
	# 缺图时出招帧表也必须对应兜底图集，不能沿用原人物的偏移。
	var anim_props := props
	if fight_key == "fight000" and fight_id != "0":
		anim_props = ContentDB.get_role("0").get("jy", {})
	var female_frames := [0, 9, 8, 8, 9]
	var female_delays := [0, 5, 4, 4, 5]
	var female_sounds := [0, 7, 6, 6, 7]
	var use_female_anim := std_female and fight_key == "fight300"
	var style_frames := 0
	var style_frames_arr: Array = []
	var style_delay_arr: Array = []
	var style_sound_arr: Array = []
	for si in range(1, 6):
		var fk := "出招动画帧数%d" % si
		var dk := "出招动画延迟%d" % si
		var sk := "武功音效延迟%d" % si
		var fn := int(anim_props.get(fk, female_frames[si - 1] if use_female_anim else role_jy.get(fk, 0)))
		var fd := int(anim_props.get(dk, female_delays[si - 1] if use_female_anim else role_jy.get(dk, 0)))
		var fs := int(anim_props.get(sk, female_sounds[si - 1] if use_female_anim else role_jy.get(sk, fd)))
		style_frames_arr.append(fn)
		style_delay_arr.append(fd)
		style_sound_arr.append(fs)
		if fn > 0 and style_frames <= 0:
			style_frames = fn
	var idle_info: Dictionary = Rules.fight_anim_idle(style_frames_arr)
	var idle_start: int = int(idle_info.get("start", 0))

	var pid_int: int = int(props.get("person_id", int(code) if code.is_valid_int() else -1))
	var ctx_base: Dictionary = Game.event_ctx.base if (Game != null and Game.event_ctx != null) else {}
	var has_pid: bool = code.is_valid_int() or props.has("person_id")
	var hp_pid: int = int(props.get("person_id", int(code) if code.is_valid_int() else -1))
	# Health_in_Battle 184813、185059 判断是否入队。剧情助战与主角同阵营，仍按 NPC 算血量。
	var is_party := team == "ally" and party_member
	var hp_mult := 1
	var normal_bonus := 0
	var hp_div: int = maxi(1, int(props.get("血量翻倍", 1)))
	if has_pid and not bool(props.get("_hp_multiplied", false)) and hp_div == 1 and hp_max > 0:
		var adjustment := Rules.entry_hp_adjustment(hp_pid, props, ctx_base, battle_diff, is_party)
		# 184982–184986：宋青书作为队友挑战张无忌时，敌方张无忌不翻倍生命。
		if hp_pid == 9 and int(_request.get("warid", _battle_war_id)) == 2009 \
				and Game != null and Game.event_ctx != null and int(Game.event_ctx.cc_vars.get("Teammate", -1)) == 82:
			adjustment = Vector2i(1, adjustment.y)
		hp_mult = adjustment.x
		normal_bonus = adjustment.y
		if hp > 250:
			hp = hp * hp_mult + int(float(normal_bonus) * hp / hp_max)
		hp_max = hp_max * hp_mult + normal_bonus
		hp_div = hp_mult
	# Health_in_Battle 184158–184179：非在队人物按本场最终上限补满，292 战剧情友军除外。
	# 228 的 5 号与 331 第三分支保留 PNLBD 设定的伤势和内力。
	if not is_party:
		var wid := int(_request.get("warid", _battle_war_id))
		var scripted := (wid == 228 and hp_pid == 5) or (wid == 331 and int(_request.get("war_arg1", 0)) == 3) or (wid == 292 and team == "ally")
		if hp_max > 0:
			hp = clampi(hp, 1, hp_max) if scripted else hp_max
		if mp_max > 0:
			mp = clampi(mp, 0, mp_max) if scripted else mp_max
	var talent_name: String = ""
	if ContentDB != null and ContentDB.has_method("get_talent_name"):
		talent_name = String(ContentDB.call("get_talent_name", pid_int, props, ctx_base))

	var unit_out: Dictionary = {
		"code": code,
		"person_id": pid_int,
		"raw_props": props.duplicate(true),
		"aux_equip": int(props.get("辅助装备", -1)),
		"talent_name": talent_name,
		"name": ContentDB.display(props.get("姓名", role.get("name", "无名"))),
		"team": team,
		"cell": cell,
		"dir": 2 if team == "ally" else 1,
		"hp": hp, "max_hp": hp_max,
		"hp_mult": hp_div,
		"hp_applied_mult": hp_mult,
		"hp_normal_count": int(normal_bonus > 0),
		"hp_normal_bonus": normal_bonus,
		"mp": mp, "mp_max": mp_max,
		"atk": atk, "def": def, "agi": agi,
		"atk_jc": atk_jc, "def_jc": def_jc, "agi_jc": agi_jc,
		"equip_atk_slots": eq.get("atk_slots", []),
		"equip_def_slots": eq.get("def_slots", []),
		"level": int(props.get("等级", role.get("level", 0))),
		"head_id": head_id,
		"sex": int(props.get("性别", 0)),
		"fight_id": fight_id,
		"walk_id": walk_id,
		"walk_sprites": role.get("walk_sprites", []),
		"curr_qg": curr_qg,
		"curr_ng": curr_ng,
		"tf_ng": tf_ng,
		"tf_qg": tf_qg,
		"palm": int(props.get("拳掌功夫", 0)),
		"sword": int(props.get("御剑能力", 0)),
		"blade": int(props.get("耍刀技巧", 0)),
		"hidden": int(props.get("暗器技巧", 0)),
		"finger": int(props.get("指法技巧", 0)),
		"special_weapon": int(props.get("特殊兵器", 0)),
		"double_hit": int(props.get("左右互搏", 0)),
		"poison": int(props.get("用毒能力", 0)),
		"heal": int(props.get("医疗能力", 0)),
		"antidote": int(props.get("解毒能力", 0)),
		"antipoison": int(props.get("抗毒能力", 0)),
		"war_exp": 0,
		"talent": int(props.get("资质", 0)),
		"virtue": int(props.get("品德", 0)),
		"book_affiliation": int(props.get("天书归属", role_jy.get("天书归属", 0))),
		"is_party": is_party,
		"auto_ai": team != "ally",
		"skill_id": skill_id,
		"skill_slot": int((skills_list[active_idx] as Dictionary).get("slot", 0)) if not skills_list.is_empty() else 0,
		"skill_level": clampi(skill_level, 1, Rules.LEVEL_CAP),
		"skill_raw_level": clampi(skill_raw_level, 0, 999),
		"skill": skill_name,
		"skill_dict": skill,
		"skills_list": skills_list,
		"active_skill_idx": active_idx,
		"effect_id": effect_id,
		"effect": _legacy_kind(props),   # eft 缺失时的旧重绘套色回退
		"fight": fight_key,
		"fight_style_frames": style_frames,
		"fight_style_frames_arr": style_frames_arr,
		"fight_style_delay_arr": style_delay_arr,
		"fight_sound_delay_arr": style_sound_arr,
		"fight_idle_start": idle_start,
		"act_anim_t": -1.0,
		"windup_aura_t": -1.0,
		"windup_aura_dur": WINDUP_DUR,
		"windup_aura_style": "normal",
		"rage_flash_t": -1.0,
		"hit_flash_t": -1.0,
		"impact_ring_t": -1.0,
		"impact_tier": 0,
		"death_t": -1.0,
		"alive": true,
		"defending": false,
		"retreated": false,
		"actup": 0,
		"focus": 0,
		"atb": 0.0, # 整队就绪后由 set_opening_atb 排定起点
		"time_add": time_add,
		"move_bonus_active": Rules.qinggong_move_bonus(curr_qg),
		"rage": 0,
		"ice_deg": int(props.get("冰封程度", 0)),
		"burn_deg": int(props.get("灼烧程度", 0)),
		"seal_deg": 0,
		"bleed_deg": 0,
		# 原版 War_RestMenu / War_WugongHurtLife 用到的状态字段（person_fields.json 已含）
		"stamina": int(props.get("体力", 0)),
		"wuxue": int(props.get("武学常识", 0)),
		"hurt_deg": int(props.get("受伤程度", 0)),
		"poison_deg": int(props.get("中毒程度", 0)),
		# 出招演出：帧数与每帧毫秒来自人物字段（出招动画帧数N / 出招动画延迟N）
		"fx_frames": int(props.get("出招动画帧数1", 0)),
		"fx_delay_ms": int(props.get("出招动画延迟1", 0)),
		"carried": _carried_items(props),
	}
	# PNLBD[331] 的两项临时状态仅属于本场，不写入角色表。
	if int(_request.get("warid", _battle_war_id)) == 331 and int(_request.get("war_arg1", 0)) == 3:
		if pid_int == 570: unit_out["bleed_deg"] = 100
		if pid_int == 72: unit_out["xrzt"] = 250
	# 当前运功字段在场景与规则中均可读取，必须与初始化的主运状态一致。
	unit_out.raw_props["主运内功"] = curr_ng
	unit_out.raw_props["主运轻功"] = curr_qg
	unit_out["rates"] = Rules.calc_secondary_rates(_battle_person_view(unit_out))
	if Rules.match_id(pid_int, 556, base_early):
		# Health_in_Battle 185051–185057. Mana always refills. Stance can carry across fights.
		var minimum := 20 * int(props.get("参悟17", 0))
		var stock: Dictionary = Game.event_ctx.battle_stick_stock if Game != null and Game.event_ctx != null else {}
		unit_out.raw_props["专用1"] = 80 + 12 * int(props.get("参悟16", 0))
		unit_out.raw_props["专用2"] = maxi(minimum, int(stock.get(pid_int, minimum)))
	# Round 17：主运内功/轻功对集气速度的被动修正（统一钩子）
	# Round 64：传入银两供 ID158 金钱集气加成（JY.GOLD）
	var gold_early: int = int(Game.event_ctx.gold) if (Game != null and Game.event_ctx != null) else 0
	unit_out["time_add"] = Rules.apply_passive_speed(unit_out, int(unit_out.get("time_add", time_add)),
		base_early, {"gold": gold_early, "difficulty": battle_diff, "zddh": _battle_war_id})
	return unit_out

## 刷新单位集气速度（受轻功、内力、暴怒、主运轻功、难度影响）
func _recalc_unit_speed(u: Dictionary) -> void:
	if u.is_empty():
		return
	var battle_diff: int = maxi(1, int(_head.get("难度", 1)))
	var base_s: Dictionary = _tgrts_base() if u.has("zl_lwx") else _event_base()
	var agi_total := Rules.battle_agility(u, base_s, _battle_war_id)
	var in_party := bool(u.get("is_party", u.get("team") == "ally"))
	var rage_val := int(u.get("rage", 0))
	var curr_qg_val := int(u.get("curr_qg", 0))
	var ta := Rules.calc_time_add(agi_total, int(u.get("mp", 0)), int(u.get("mp_max", 0)),
		in_party, battle_diff, 0, curr_qg_val, int(u.get("stamina", 0)))
	ta -= Rules.status_speed_penalty(u, in_party, base_s)
	# Round 92：乾坤聚气集气 +9×QKJQ（src: 49114-49118）
	ta += Rules.qkjq_speed_bonus(int(u.get("qkjq", 0)))
	ta += FangyuanSystemScript.atb_speed_bonus(u, base_s)
	ta = maxi(1, ta)
	# Round 17：主运内功/轻功集气被动（统一钩子）
	# Round 64：传入银两供 ID158 金钱集气加成（JY.GOLD）
	var gold_s: int = int(Game.event_ctx.gold) if (Game != null and Game.event_ctx != null) else 0
	ta = Rules.apply_passive_speed(u, ta, base_s, {"units": units, "gold": gold_s,
		"difficulty": battle_diff, "zddh": _battle_war_id})
	# 战术·集中（WAR.Focus）：集气速度 ×1.3（src: dream_v2_zh.lua:147942-147944）
	if int(u.get("focus", 0)) > 0:
		ta = int(float(ta) * 1.3)
	# 147991–148010 暴怒放大结算后的完整集气速度，包括体力、难度与被动。
	if rage_val >= Rules.RAGE_MAX:
		ta = int(ta * (Rules.RAGE_SPEED_MULT_SHENXING if curr_qg_val == 142 else Rules.RAGE_SPEED_MULT))
	# 重度流血 >80 降速（rage 时 0.6，否则 0.8，src: dream_v2_zh.lua:148001-148010）
	if int(u.get("bleed_deg", 0)) > 80:
		ta = maxi(1, int(float(ta) * (0.6 if rage_val >= Rules.RAGE_MAX else 0.8)))
	# 封穴：原版每时序按 clamp(Rnd(ta),5,max(5,Rnd(ta))) 随机小步推进（173800-173835）；
	# Round 86：连续模型取其闭式期望 Rules.seal_tick_expected（替代此前未经证实的 /3 近似）
	if int(u.get("seal_deg", 0)) > 0:
		ta = maxi(1, int(round(Rules.seal_tick_expected(ta))))
	u["time_add"] = ta

func _exit_tree() -> void:
	if Game != null and Game.active_battle_scene == self:
		Game.active_battle_scene = null

## 旧 8 套重绘 sheet 的选套（仅作 eft 演出缺失时的回退；新演出以 skill.effect_id → etf<NNN> 为准）。
## 解析装备表项字典（优先 Game.event_ctx.things，回退 ContentDB.get_item）
func _resolve_thing_dict(tid: int) -> Dictionary:
	if tid < 0:
		return {}
	if Game != null and Game.event_ctx != null and Game.event_ctx.things.has(tid):
		var rec: Variant = Game.event_ctx.things[tid]
		if rec is Dictionary:
			return rec as Dictionary
	var item: Dictionary = ContentDB.get_item(str(tid))
	var jy: Variant = item.get("jy", null)
	return jy as Dictionary if jy is Dictionary else {}

func _refresh_disarm_bonuses(u: Dictionary) -> void:
	var eq := _collect_equip_bonuses(u.get("raw_props", u))
	for key in ["atk_jc", "def_jc", "agi_jc"]:
		u[key] = eq[key]
	u["equip_atk_slots"] = eq["atk_slots"]
	u["equip_def_slots"] = eq["def_slots"]
	_recalc_unit_speed(u)

func _collect_equip_bonuses(props: Dictionary) -> Dictionary:
	var atk_jc := 0
	var def_jc := 0
	var agi_jc := 0
	var atk_slots: Array = []
	var def_slots: Array = []
	for slot_def in [["武器", 1.0], ["副手", 0.5], ["防具", 1.0], ["辅助装备", 1.0]]:
		var key: String = String(slot_def[0])
		var mul: float = float(slot_def[1])
		var tid := int(props.get(key, -1))
		if tid < 0:
			continue
		var th := _resolve_thing_dict(tid)
		if th.is_empty():
			continue
		var ga := int(float(int(th.get("加攻击力", 0))) * mul)
		var gd := int(float(int(th.get("加防御力", 0))) * mul)
		var gq := int(float(int(th.get("加轻功", 0))) * mul)
		if ga > 0:
			atk_jc += ga
			atk_slots.append(ga)
		if gd > 0:
			def_jc += gd
			def_slots.append(gd)
		agi_jc += gq
	return {"atk_jc": atk_jc, "def_jc": def_jc, "agi_jc": agi_jc, "atk_slots": atk_slots, "def_slots": def_slots}

func _legacy_kind(props: Dictionary) -> String:
	var palm := int(props.get("拳掌功夫", 0))
	var sword := int(props.get("御剑能力", 0))
	var blade := int(props.get("耍刀技巧", 0))
	var hidden := int(props.get("暗器技巧", 0))
	var finger := int(props.get("指法技巧", 0))
	var poison := int(props.get("用毒能力", 0))
	var heal := int(props.get("医疗能力", 0))
	if palm >= sword and palm > 0:
		return "palm_wind"
	if sword > 0:
		return "sword_qi"
	if blade > 0:
		return "blade_light"
	if finger > 0:
		return "thunder"
	if hidden > 0 or poison > 0:
		return "poison"
	if heal > 0:
		return "heal"
	return "sword_qi"

## 样例缺失时的内置兜底（不替代真实解码数据，仅防空场）
static func _placeholder_units() -> Array:
	return [
		{"name": "陆离", "team": "ally", "cell": Vector2i(35, 32), "dir": 2, "hp": 50, "max_hp": 50,
			"mp": 100, "mp_max": 100, "atk": 30, "def": 30, "agi": 30, "level": 1,
			"fight_id": "0", "fight": "fight000", "fight_style_frames": 10, "act_anim_t": -1.0,
			"head_id": "0", "skill": "", "effect": "palm_wind", "alive": true, "defending": false},
		{"name": "武状元", "team": "enemy", "cell": Vector2i(29, 32), "dir": 1, "hp": 10, "max_hp": 10,
			"mp": 200, "mp_max": 200, "atk": 1, "def": 1, "agi": 1, "level": 300,
			"fight_id": "0", "fight": "fight000", "fight_style_frames": 10, "act_anim_t": -1.0,
			"head_id": "0", "skill": "", "effect": "thunder", "alive": true, "defending": false},
	]

# ---------------- 武功数值（skills.json 十级表） ----------------

## 威力：原版读武功表「攻击力N」，级数>10 取「攻击力10」（src: dream_v2.lua:46150-46156）
func _skill_power(skill: Dictionary, level: int) -> int:
	return Rules.skill_power_of(skill, level)

## TrueHN 供选招与降级使用，实付则要等同一段的所有目标都结算完。
func _skill_mp(skill: Dictionary, u: Dictionary) -> int:
	if CheatSystemScript.is_flag("inf_mp") and String(u.get("team", "")) == "ally":
		return 0
	return Rules.mp_cost_of(skill, int(u.get("person_id", -1)), _event_base())

func _pay_segment_mp(u: Dictionary, opts: Dictionary = {}) -> void:
	Rules.TalentAttack.finish_segment(u)
	if not bool(opts.get("spend_mp", true)):
		return
	var skill: Dictionary = opts.get("counter_skill_dict", u.get("skill_dict", {}))
	if skill.is_empty():
		return
	var level := int(opts.get("counter_skill_level", u.get("skill_level", 1)))
	var cost := Rules.segment_mp_cost(u, skill, level, _event_base())
	if CheatSystemScript.is_flag("inf_mp") and String(u.get("team", "")) == "ally":
		u["mp"] = int(u.get("mp_max", u.get("mp", 0)))
	else:
		u["mp"] = maxi(0, int(u.get("mp", 0)) - cost)
	# 136183–136217 太极拳每段后结算蓄力，5和678保留至整招结束。
	if int(skill.get("id", 0)) in [16, 179] and int(u.get("tj_charge", 0)) > 0:
		var base := _event_base()
		if not Rules._pid_in_list(Rules._unit_pid(u), [5, 678], base):
			var retain := Rules.passive_curr_ng(u, 161, base) or (int(Rules._raw_props(u).get("九阳", 0)) == 2 and Rules.passive_curr_ng(u, 106, base))
			u["tj_charge"] = clampi(int(u.tj_charge) - 100, 0, 540) if retain else 0
	_advance_shenzhao_mastery(u, skill, opts)

## 原版136290–136519：狄云神照、虚竹折梅手、石破天太玄，900起主动攻击每段熟练度+33。
## 进度与首次到极奖励即时同步，战败仍可保留。
func _advance_shenzhao_mastery(u: Dictionary, skill: Dictionary, opts: Dictionary) -> void:
	var base := _event_base()
	var pid := int(u.get("person_id", -1))
	var sid := int(skill.get("id", 0))
	var zhemei := sid == 14 and Rules.match_id(pid, 49, base)
	var taixuan := sid == 102 and Rules.match_id(pid, 38, base)
	if not zhemei and not taixuan and (sid != 94 or not Rules.match_id(pid, 37, base)):
		return
	if bool(opts.get("is_counter", false)) or not bool(u.get("is_party", false)) or u.get("team", "") != "ally" or int(base.get("NetBattle", 0)) != 0:
		return
	var rp: Dictionary = u.get("raw_props", {})
	var slot := int(u.get("skill_slot", 0))
	if slot < 1 or int(rp.get("武功%d" % slot, 0)) != sid:
		return
	var key := "武功等级%d" % slot
	var old := int(rp.get(key, 0))
	if old < 900 or old >= 990:
		return
	var next := mini(990, old + 33)
	var ctx: Variant = Game.event_ctx if _embedded and Game != null else null
	rp[key] = next
	u["skill_raw_level"] = next
	u["skill_level"] = Rules.skill_level_of(next)
	for listed in u.get("skills_list", []):
		if int(listed.get("slot", 0)) == slot:
			listed["raw_level"] = next
			listed["level"] = u["skill_level"]
			break
	if ctx != null:
		ctx.set_attrib(pid, key, next)
	if zhemei:
		if next == 990 and Rules.unit_awakening(u) == 0:
			# 48630–48634：畅想虚竹的武学常识直接加50；队友改资质。
			var attr := "资质" if pid == 49 else "武学常识"
			var amount := 50 if pid == 49 else int(rp.get(attr, 0)) + 50
			rp[attr] = amount
			u["talent" if pid == 49 else "wuxue"] = amount
			var awake := Rules.add_unit_awakening(u, 1)
			if ctx != null:
				ctx.set_attrib(pid, attr, amount)
				ctx.set_attrib(pid, "个人觉醒", awake)
			_spawn_popup(u.get("cell", Vector2i.ZERO), "虚竹资质改变" if pid == 49 else "虚竹武学常识提升50点！", Color(0.95, 0.82, 0.36), 2, 22)
		return
	if next == 990:
		var before := int(rp.get("轻功", u.get("agi", 0)))
		var increase := mini(20, maxi(0, Rules.get_attrib_max_limit(rp, "轻功", pid, 0, base) - before))
		if ctx != null:
			increase = ctx.add_person_attrib(pid, "轻功", 20)
		rp["轻功"] = before + increase
		u["agi"] = int(u.get("agi", before)) + increase
		if taixuan and Rules.match_zj(pid, base):
			rp["天赋外功3"] = 102
			if ctx != null:
				ctx.set_attrib(pid, "天赋外功3", 102)
		var name_text := "太玄神功" if taixuan else "神照经"
		_spawn_popup(u.get("cell", Vector2i.ZERO), "%s·轻功+%d" % [name_text, increase], Color(0.95, 0.82, 0.36), 2, 22)

# ---------------- ATB 时序与行动 ----------------

func _is_ai_controlled(u: Dictionary) -> bool:
	if u.is_empty():
		return false
	if String(u.get("team", "")) != "ally":
		return true
	# 幻梦破灭期间原版强制自动战斗，时序届满恢复。
	for member in units:
		if bool(member.get("alive", false)) and int(member.get("pmzt", 0)) > 0:
			return true
	# Lua PersonKK 182626–182633、182668–182675，判原始援军编号，不使用畅想映射。
	if int(u.get("person_id", -1)) == int({274:103, 200:50, 285:10, 287:9}.get(_battle_war_id, -2)):
		return _global_auto and int(Rules._raw_props(u).get("禁用自动", 0)) != 1
	if bool(u.get("enchant_manual", false)):
		if Game != null and Game.event_ctx != null and int(Game.event_ctx.cc_vars.get("NetBattle", 0)) != 0:
			return true
		return _global_auto
	# PersonKK 182590–182602，畅想御兽可指挥己方兽类，无需将它们加入队伍。
	if Game != null and Game.event_ctx != null and Rules._unit_sex(u) == 3:
		var ctx = Game.event_ctx
		if int(ctx.base.get("畅想", -1)) == 649 and int(ctx.cc_vars.get("NetBattle", ctx.base.get("NetBattle", 0))) == 0:
			return _global_auto and int(Rules._raw_props(u).get("禁用自动", 0)) != 1
	if not bool(u.get("is_party", true)):
		return true
	return _global_auto or bool(u.get("auto_ai", false))

func _process(delta: float) -> void:
	if _touch_stick != null:
		_update_touch_grid(delta)
	if not _talent_unit.is_empty() and _talent_popup.visible:
		_refresh_talent_vitals()
	var is_headless: bool = DisplayServer.get_name() == "headless"
	var anim_delta: float = delta if is_headless else delta * _anim_speed_mult
	if _replay_playback:
		anim_delta = 0.0 if _replay_paused else delta * _replay_speed
		if _replay_paused:
			queue_redraw()
			return
	if _hitstop_t > 0.0 and not is_headless:
		_hitstop_t = maxf(0.0, _hitstop_t - delta)
		if cam != null:
			if _shake_t > 0.0:
				_shake_t = maxf(0.0, _shake_t - delta)
				var hs_prog: float = _shake_t / maxf(0.01, _shake_dur)
				var hs_amp: float = _shake_amp * hs_prog
				cam.offset = Vector2(_shake_rng.randf_range(-hs_amp, hs_amp), _shake_rng.randf_range(-hs_amp, hs_amp))
			else:
				cam.offset = Vector2.ZERO
		queue_redraw()
		return
	if _special_dim_dur > 0.0:
		_special_dim_t += anim_delta
		if _special_dim_t >= _special_dim_dur:
			_special_dim_t = 0.0
			_special_dim_dur = 0.0
	if not _combo_link_fx.is_empty():
		var cl_t: float = float(_combo_link_fx.get("t", 0.0)) + anim_delta
		var cl_dur: float = maxf(0.05, float(_combo_link_fx.get("dur", COMBO_ANNOUNCE_DUR)))
		if cl_t >= cl_dur:
			_combo_link_fx.clear()
		else:
			_combo_link_fx["t"] = cl_t
	if not _over:
		if not _move_anim.is_empty():
			_update_move_anim(anim_delta)
		elif _action_lock_t > 0.0:
			_action_lock_t = maxf(0.0, _action_lock_t - anim_delta)
		elif _prep_open:
			if _replay_playback:
				_replay_step_delay -= anim_delta
				if _replay_step_delay <= 0.0:
					_replay_consume_prep()
		elif not _formation_offer_open and not _formation_active and not _pre_huanhua_open:
			if not _dunjia_offered:
				_offer_opening_dunjia()
			if is_instance_valid(_dunjia_dialog):
				return
			if _actor.is_empty():
				if not _has_blocking_atb_slide():
					_tick_atb(anim_delta)
					_pick_actor()
			else:
				if not _counter_control.is_empty() or not _nzqk_control.is_empty() or _aqing_move_pending:
					pass
				elif _is_ai_controlled(_actor):
					var delay_lim := ENEMY_ACT_DELAY if String(_actor.get("team", "")) != "ally" else AI_ACT_DELAY
					_enemy_delay += anim_delta
					if _enemy_delay >= delay_lim:
						_enemy_delay = 0.0
						_ai_act(_actor)
				elif _replay_playback and not _replay_exhausted_fallback:
					_replay_step_delay -= anim_delta
					if _replay_step_delay <= 0.0:
						_replay_dispatch_next()
	elif _settle_delay >= 0.0:
		_settle_delay -= anim_delta
		if _settle_delay <= 0.0 or (not _has_active_fx() and not _has_active_death()):
			if _settle_delay <= 0.0 or not _has_active_fx():
				_settle_delay = -1.0
				if _victory_banner != null:
					_victory_banner.visible = false
				if _result_panel != null:
					_result_panel.visible = true
	var any_unit_anim := false
	var any_raging := false
	for u in units:
		if bool(u.get("alive", false)) and int(u.get("rage", 0)) >= Rules.RAGE_MAX:
			any_raging = true
		var at := float(u.get("act_anim_t", -1.0))
		if at >= 0.0:
			any_unit_anim = true
			at += anim_delta
			var anim_duration := float(u.get("act_timing", {}).get("duration", UNIT_ACT_ANIM_DUR))
			u["act_anim_t"] = at if at < anim_duration else -1.0
		var wat: float = float(u.get("windup_aura_t", -1.0))
		if wat >= 0.0:
			any_unit_anim = true
			var wdur: float = maxf(0.05, float(u.get("windup_aura_dur", WINDUP_DUR)))
			wat += anim_delta
			if wat < wdur:
				u["windup_aura_t"] = wat
			else:
				u["windup_aura_t"] = -1.0
				u.erase("windup_aura_style")
		var rft: float = float(u.get("rage_flash_t", -1.0))
		if rft >= 0.0:
			any_unit_anim = true
			rft += anim_delta
			u["rage_flash_t"] = rft if rft < 0.20 else -1.0
		var ht := float(u.get("hit_flash_t", -1.0))
		if ht >= 0.0:
			any_unit_anim = true
			ht += anim_delta
			u["hit_flash_t"] = ht if ht < HIT_FLASH_DUR else -1.0
		var irt: float = float(u.get("impact_ring_t", -1.0))
		if irt >= 0.0:
			any_unit_anim = true
			irt += anim_delta
			u["impact_ring_t"] = irt if irt < IMPACT_RING_DUR else -1.0
		var dt := float(u.get("death_t", -1.0))
		if dt >= 0.0 and dt < DEATH_ANIM_DUR:
			any_unit_anim = true
			u["death_t"] = minf(DEATH_ANIM_DUR, dt + anim_delta)
	var cam_moved := false
	if cam != null:
		var old_cam := cam.global_position
		cam.global_position = cam.global_position.lerp(_cam_target, clampf(anim_delta * 8.0, 0.0, 1.0))
		if cam.global_position.distance_squared_to(old_cam) > 0.02:
			cam_moved = true
		if _shake_t > 0.0:
			cam_moved = true
			_shake_t = maxf(0.0, _shake_t - anim_delta)
			var s_prog: float = _shake_t / maxf(0.01, _shake_dur)
			var cur_amp: float = _shake_amp * s_prog
			cam.offset = Vector2(_shake_rng.randf_range(-cur_amp, cur_amp), _shake_rng.randf_range(-cur_amp, cur_amp))
		else:
			cam.offset = Vector2.ZERO
	_solo_charge.advance(anim_delta)
	if not _solo_pose.is_empty() and bool(_solo_pose.get("released", false)):
		var posing_actor: Dictionary = _solo_pose.actor
		if float(posing_actor.get("act_anim_t", -1.0)) < 0.0:
			_solo_pose.clear()
	var had_fx := not _fx.is_empty() or not _popups.is_empty() or not _delayed_fx_queue.is_empty()
	_update_cast_titles(anim_delta)
	_update_followup_caption(anim_delta)
	_update_delayed_fx(anim_delta)
	_update_fx(anim_delta)
	_update_popups(anim_delta)
	_update_atb_visuals(anim_delta)
	var atb_anim_active := false
	for rec in _atb_vis:
		if float(rec.get("dur", 0.0)) > 0.0 or float(rec.get("trail_dur", 0.0)) > 0.0 or bool(rec.get("stage2_pending", false)):
			atb_anim_active = true
			break
	var atb_running := (not _over and not _prep_open and not _formation_offer_open and not _formation_active
		and not _pre_huanhua_open and _move_anim.is_empty() and _action_lock_t <= 0.0 and _actor.is_empty())
	var scene_dirty := (any_unit_anim or cam_moved or had_fx or not _fx.is_empty() or not _popups.is_empty()
		or not _move_anim.is_empty() or _special_dim_dur > 0.0 or not _combo_link_fx.is_empty()
		or _solo_charge.is_active() or _replay_playback)
	var insp_u := _inspected_unit()
	var insp_sig := "%s|%d|%d|%d|%d|%d|%s" % [
		String(insp_u.get("name", "")), int(insp_u.get("hp", -1)), int(insp_u.get("mp", -1)),
		int(round(float(insp_u.get("atb", 0.0)))), int(insp_u.get("rage", 0)),
		int(insp_u.get("stamina", 0)), _mode]
	var insp_changed := insp_sig != _last_inspected_sig
	if insp_changed:
		_last_inspected_sig = insp_sig
	var bar_dirty := atb_running or atb_anim_active or insp_changed or scene_dirty
	if any_raging and not scene_dirty:
		_rage_pulse_acc += delta
		if _rage_pulse_acc >= 0.05:
			_rage_pulse_acc = 0.0
			scene_dirty = true
			bar_dirty = true
	if bar_dirty:
		_refresh_atb_bar()
	if scene_dirty:
		queue_redraw()

## 集气条推进基速：以固定原版刻速（55 刻/秒）推进，忠实保留前期轻功成长、强敌压迫与暴怒提速的手感差异；
## 仅当全员极端低速或被杀气推底（自然等待超过上限秒数）时才做温和封顶，避免卡顿拖沓。
const ATB_BASE_TICKS_PER_SEC := 55.0
const ATB_MAX_WAIT_SEC := 2.4

func _ensure_turn_tick_scale() -> void:
	if _turn_tick_scale > 0.0:
		return
	var min_ticks := 1e9
	for u in units:
		if not u.alive:
			continue
		var spd := maxf(1.0, float(int(u.get("time_add", 5))))
		var rem := maxf(0.0, ATB_MAX - float(u.atb))
		var ticks := rem / spd
		if ticks < min_ticks:
			min_ticks = ticks
	if min_ticks >= 1e8:
		_turn_tick_scale = ATB_BASE_TICKS_PER_SEC
		return
	var natural_sec: float = min_ticks / ATB_BASE_TICKS_PER_SEC
	if natural_sec > ATB_MAX_WAIT_SEC:
		_turn_tick_scale = clampf(min_ticks / ATB_MAX_WAIT_SEC, ATB_BASE_TICKS_PER_SEC, 220.0)
	else:
		_turn_tick_scale = ATB_BASE_TICKS_PER_SEC

func _ready_unit() -> Dictionary:
	# 158963–158981 按战场顺序找人。自然集气恰好 1000 时尚不能行动。
	for u in units:
		if u.alive and float(u.atb) > ATB_MAX:
			return u
	return {}

func _tick_atb(delta: float) -> void:
	if not _ready_unit().is_empty():
		return
	_ensure_turn_tick_scale()
	var battle_diff: int = maxi(1, int(_head.get("难度", 1)))
	_turn_tick_accum += _turn_tick_scale * delta
	while _turn_tick_accum >= 1.0:
		_turn_tick_accum -= 1.0
		_turn_ticks += 1
		# 173799 每次时序推进一次，状态和速度变化在下一时序生效。
		for u in units:
			if not u.alive:
				continue
			var spd := int(u.get("time_add", 0))
			if not u.has("time_add"):
				spd = Rules.calc_time_add(int(u.get("agi", 0)) + int(u.get("agi_jc", 0)),
					int(u.get("mp", 0)), int(u.get("mp_max", 0)), String(u.get("team", "")) == "ally",
					battle_diff, int(u.get("rage", 0)), int(u.get("curr_qg", 0)))
			var is_ally_tick: bool = String(u.get("team", "")) == "ally"
			if is_ally_tick and CheatSystemScript.is_flag("fast_atb"):
				spd = maxi(spd * 5, 100)
			elif not is_ally_tick and CheatSystemScript.is_flag("freeze_enemy_atb"):
				spd = 0
			u.atb = maxf(float(u.atb) + spd, ATB_MIN)
		_on_turn_tick_step()
		# 176155–176159 每时序调用 DrawTimeBar_sub；173172–173179 在状态增减后
		# 把实际集气截在 [-500, 1001]。严格大于 1000 才出手，溢出至多保留 1。
		for u in units:
			if u.alive:
				u.atb = clampf(float(u.atb), ATB_MIN, ATB_MAX + 1.0)
				# 自然时序推进始终同步视觉基线（含暴怒 3×/3.5× 加速），绝不误触发瞬时「集气+N」滑行与阻塞
				var vrec := _ensure_atb_vis(u)
				var cv := clampf(float(u.atb), ATB_MIN, ATB_MAX)
				vrec["last_seen_atb"] = cv
				var vk := String(vrec.get("kind", ""))
				if vk == "" or (not bool(vrec.get("stage2_pending", false)) and float(vrec.get("t", 0.0)) >= float(vrec.get("dur", 0.0)) + float(vrec.get("settle_t", 0.0))):
					vrec["vis_atb"] = cv
		if _over or not _ready_unit().is_empty():
			_turn_tick_accum = fmod(_turn_tick_accum, 1.0)
			break

func _on_turn_tick_step() -> void:
	# 回合异常状态逐时序结算（src: dream_v2_zh.lua:173772-176120），随后 WAR.Drug* 计时递减
	_sync_map_gates()

	# Round 89：刀气迸发 DQBF 为全局标记（原版 WAR.DQBF），任一单位带标记即对全员生效（src: 173419/173451）
	var dqbf_active89: bool = false
	for u_dq89 in units:
		if u_dq89 is Dictionary and int((u_dq89 as Dictionary).get("dqbf", 0)) == 1:
			dqbf_active89 = true
			break

	for u_d in units:
		if u_d is Dictionary and bool(u_d.get("alive", false)):
			var ud: Dictionary = u_d as Dictionary
			if TalentDefense.tick_charm(ud):
				_spawn_popup(ud.cell, "魅惑消退", Color(0.82, 0.72, 0.98), 1, 18)
			var was_disarmed := ud.has("jxzt")
			var was_broken := int(ud.get("pmzt",0)) > 0
			var _w_tk: int = int(_head.get("天气", -1))
			var tick_res: Dictionary = Rules.apply_status_tick(ud, _turn_ticks, {
				"event_ctx": Game.event_ctx if _embedded and Game != null else null,
				"base": _event_base(), "warid": _battle_war_id, "zddh": _battle_war_id,
				"in_team": bool(ud.get("is_party", false)), "yungong_cost": true,
				"dqbf_active": dqbf_active89,
				"weather": _w_tk,
				"weather1": RogueSystemScript.is_weather_type(_w_tk, 1),
				"weather2": RogueSystemScript.is_weather_type(_w_tk, 2),
				"weather3": RogueSystemScript.is_weather_type(_w_tk, 3),
				"weather4": RogueSystemScript.is_weather_type(_w_tk, 4),
				"weather5": RogueSystemScript.is_weather_type(_w_tk, 5),
				"units": units,
			})
			# 175188–175195。勾魂到期直接退场，不再走受击复活。
			if was_broken and not ud.has("pmzt"):
				_global_auto = false
				_refresh_auto_buttons()
			if Rules.expire_ghdm(ud):
				_spawn_popup(ud.cell, "勾魂已尽", Color(0.68, 0.75, 0.92), 1, 20)
				continue
			if String(ud.get("team", "")) == "ally":
				if CheatSystemScript.is_flag("god_mode"):
					ud["hp"] = int(ud.get("max_hp", ud.get("hp", 1)))
				if CheatSystemScript.is_flag("inf_mp"):
					ud["mp"] = int(ud.get("mp_max", ud.get("mp", 0)))
				if CheatSystemScript.is_flag("inf_stamina"):
					ud["stamina"] = 100
				if CheatSystemScript.is_flag("immune_debuff"):
					ud["hurt_deg"] = 0
					ud["poison_deg"] = 0
					ud["seal_deg"] = 0
					ud["ice_deg"] = 0
					ud["burn_deg"] = 0
					ud["bleed_deg"] = 0
					ud["khcm"] = 0
					ud.erase("charm")
					ud.erase("charm_turns")
			if was_disarmed and not ud.has("jxzt"):
				_refresh_disarm_bonuses(ud)
			Rules.drug_tick(ud)
			_recalc_unit_speed(ud)
			var tick_evs_v: Variant = tick_res.get("events", [])
			if tick_evs_v is Array:
				for tev_v in (tick_evs_v as Array):
					var tev_s: String = String(tev_v)
					var tev_eft: int = FxMap.tick_event_eft(tev_s)
					if tev_eft >= 0:
						_play_unit_eft(ud.cell, tev_eft, 0.86, -1.0, false)
						if tev_s == "生死符":
							_spawn_popup(ud.cell, "生死符", Color(0.62, 0.80, 1.0), 2, 20)
			if bool(tick_res.get("lnbx_expired", false)):
				var yf_hits: Array = Rules.apply_lnbx_expire(ud, units)
				for yv in yf_hits:
					if yv is Dictionary:
						_play_unit_eft((yv as Dictionary).cell, 80, 0.86, -1.0, false)
						_spawn_popup((yv as Dictionary).cell, "玉蜂乱舞", Color(0.94, 0.74, 0.32), 2, 20)
			if bool(tick_res.get("huisuo_expired", false)):
				ud["atb"] = 999.0
				_play_unit_eft(ud.cell, 93, 0.88, -1.0, false)
				_spawn_popup(ud.cell, "时光回溯", Color(0.74, 0.74, 1.0), 2, 22)
			if bool(tick_res.get("asfsx_expired", false)):
				var af_cells_v: Variant = ud.get("asffw_cells", [])
				if af_cells_v is Array:
					for af_v in (af_cells_v as Array):
						if af_v is Vector2i:
							_war_map_asfw.erase(af_v as Vector2i)
				ud.erase("asffw_cells")
			if bool(tick_res.get("zbss_expired", false)):
				# Round 62：哲别到期恢复原武功2，同步技能槽（src: 174937-174942）
				var rp_zb1: Variant = ud.get("raw_props", {})
				var rp_zb1_d: Dictionary = rp_zb1 as Dictionary if rp_zb1 is Dictionary else {}
				_refresh_unit_skill_slot(ud, 2, int(rp_zb1_d.get("武功2", 0)),
					int(rp_zb1_d.get("武功等级2", 0)))
			# Round 64：WLID 时序（非封穴时）：0 正常；1/2/3 → 随机小步集气 + 分支额外集气（src: 173772-173835）
			var wl_base: Dictionary = _event_base()
			var wl_state: int = 0
			if int(ud.get("seal_deg", 0)) <= 0:
				wl_state = Rules.wlid_state(ud, wl_base)
			if wl_state != 0:
				var spd_w: int = int(ud.get("time_add", 0))
				var wl_opts: Dictionary = {"base": wl_base}
				if ud.has("wlid_roll_a_override"):
					wl_opts["rnd_a"] = int(ud.get("wlid_roll_a_override", -1))
				if ud.has("wlid_roll_b_override"):
					wl_opts["rnd_b"] = int(ud.get("wlid_roll_b_override", -1))
				if ud.has("wlid_roll3_override"):
					wl_opts["roll3"] = int(ud.get("wlid_roll3_override", -1))
				if ud.has("wlid_jlsd_override"):
					wl_opts["jlsd_roll100"] = int(ud.get("wlid_jlsd_override", -1))
				var gain_w: int = Rules.wlid_tick_gain(spd_w, wl_state, ud, wl_opts)
				ud["atb"] = maxf(float(ud.get("atb", 0.0)) - float(spd_w) + float(gain_w), ATB_MIN)
			elif int(ud.get("jslj", 0)) > 0:
				var jroll_ov: int = int(ud.get("jslj_roll5_override", -1))
				if Rules.jslj_tick_proc(ud, {"jslj_roll5": jroll_ov}):
					var spd_j: int = int(ud.get("time_add", 0))
					ud["atb"] = maxf(float(ud.get("atb", 0.0)) + float(spd_j), ATB_MIN)
			# LSQ 每时序递减（src: 173837-173839）
			if ud.has("lsq"):
				var lsq_d: int = int(ud.get("lsq", 0)) - 1
				if lsq_d < 1:
					ud.erase("lsq")
				else:
					ud["lsq"] = lsq_d
	_sync_map_gates()
	Rules.zhenxin_tick(units, _tgrts_base())
	Rules.sync_target_marks(units)
	Rules.sync_konghe(units)
	if _battle_war_id != 285:
		_apply_story_turn()
	var sp_out: Dictionary = SpecialRules.evaluate_special_outcome(_battle_war_id, _turn_ticks, units)
	if bool(sp_out.get("decided", false)):
		var out_code: int = int(sp_out.get("outcome", 1))
		var out_reason: String = String(sp_out.get("reason", "special_rule"))
		var out_title: String = "胜利 · %s" % out_reason if out_code == 1 else ("败北 · %s" % out_reason if out_code == 2 else "平局 · %s" % out_reason)
		_settle(out_title, out_code, out_reason)

func _apply_story_turn() -> void:
	var tick_msgs: Array[String] = SpecialRules.apply_turn_tick(_battle_war_id, _turn_ticks, units,
		Game.event_ctx if _embedded and Game != null else null)
	if not tick_msgs.is_empty():
		for u_v in units:
			if u_v is Dictionary:
				var updated: Dictionary = u_v
				if updated.has("story_granted_slot"):
					_refresh_unit_skill_slot(updated, int(updated["story_granted_slot"]), 97, 0)
					updated.erase("story_granted_slot")
				_recalc_unit_speed(updated)
		if _status_label != null:
			_status_label.text = "；".join(tick_msgs)

## Lua 159030–159085, 163044–163177. Scan once at the start of an action.
func _yang_wave() -> void:
	if _battle_war_id != 314 or int(_request.get("war_arg1", 0)) != 1:
		return
	var difficulty := int(_event_base().get("难度", 1))
	var factor := 2 if difficulty < 3 else (3 if difficulty < 6 else (4 if difficulty == 6 else 5))
	var threshold := factor * 225
	for idx in units.size():
		var old: Dictionary = units[idx]
		var phase := [60,69,57].find(int(old.get("person_id", -1)))
		if phase < 0 or not old.alive or old.team != "enemy" or int(old.max_hp) - int(old.hp) <= threshold * (phase+1):
			continue
		var pid := int([69,57,59][phase])
		var raw: Dictionary = _role_for(str(pid)).get("jy", {})
		if Game.event_ctx != null:
			raw = Game.event_ctx.persons.get(pid, raw)
		if raw.is_empty(): return
		var next := _build_unit(str(pid), raw.duplicate(true), "enemy", old.cell, false)
		next.person_id = pid
		next.auto_ai = true
		next.max_hp = int(raw.get("生命最大值", 0)) * factor
		next.hp = threshold * (3-phase)
		next.atb = maxf(600.0, float(old.atb))
		next.dir = old.dir
		for kind in ["hurt_deg","poison_deg","ice_deg","burn_deg"]:
			next[kind] = int(int(old.get(kind, 0)) / 3.0)
		for kind in ["lqz","lxzt"]:
			if old.has(kind): next[kind] = old[kind]
		old.hp = 0
		old.alive = false
		units[idx] = next
		_recalc_unit_speed(next)
		var sid := int([80,18,42][phase])
		for who in units:
			if int(who.get("person_id", -1)) == 58:
				who.raw_props["武功1"] = sid
				who.raw_props["武功等级1"] = 990
				_refresh_unit_skill_slot(who,1,sid,990)
				if _status_label != null:
					_status_label.text = "%s上场，杨过第一格换为%s" % [next.name, ContentDB.display(ContentDB.get_skill(str(sid)).get("name", ""))]
		return

var _htss := 0

func _pick_actor() -> void:
	if _over:
		return
	var best := _ready_unit()
	if not best.is_empty():
		_yang_wave()
		if _battle_war_id == 285:
			_apply_story_turn() # 159086–159103。超过150时序后的首个行动开始才倒戈。
		if not best.alive: return
		_turn_tick_scale = 0.0
		_actor = best
		if _battle_war_id == 239 and Rules.match_id(Rules._unit_pid(best),58,_event_base()) and _turn_ticks > 200:
			var event_ctx = Game.event_ctx if _embedded and Game != null else null
			if SpecialRules.unlock_anran(best, units, event_ctx):
				_spawn_popup(best.cell, "黯然销魂掌·极意", Color("ffdb84"), 2, 22)
		_htss = maxi(0,_htss-1)
		_actor.erase("resting")
		if _embedded and Game != null and Game.event_ctx != null:
			var learned_arrow_slots := Rules.learn_arrow_stance(_actor, Game.event_ctx, _battle_war_id)
			if not learned_arrow_slots.is_empty():
				var previous_skill := int(_actor.get("active_skill_idx", -1))
				for slot in learned_arrow_slots:
					_refresh_unit_skill_slot(_actor, slot, 47, 992)
				_apply_unit_skill(_actor, previous_skill)
				_spawn_popup(_actor.cell, "独孤九剑·破箭式", Color(0.92, 0.77, 0.43))
				Achievements.unlock("剑破苍穹", _event_base())
		# Round 44：凌波（ID53 特色指令）在本人下次行动开始时清除（src: 159023-159028）
		if _match_id(int(_actor.get("person_id", -1)), 53) and _actor.has("tz_dy"):
			_actor.erase("tz_dy")
		if _htss != 1: _actor.defending = false
		if int(_actor.get("rage", 0)) >= Rules.RAGE_MAX:
			_actor["_acted_in_rage"] = true
		_actor_moved = false
		_actor.erase("_rest_steps_left")
		_actor.erase("_shaolin_steps")
		_actor.erase("_shaolin_attack")
		Rules.apply_pending_move_bonus(_actor)
		_mode = "idle"
		_move_cells.clear()
		_attack_cells.clear()
		_aoe_cells.clear()
		_range_cells.clear()
		_command_cells.clear()
		_enemy_delay = 0.0
		_menu_open = false
		_cam_target = cell_world(_actor.cell)
		if _actor.team == "ally":
			if _selected_target.is_empty() or not bool(_selected_target.get("alive", false)) or _selected_target.get("team", "") == "ally":
				_selected_target = _nearest_foe(_actor)
			if _is_ai_controlled(_actor):
				_close_menu()
				_close_skill_menu()
				_close_item_menu()
				if _status_label != null:
					var ai_tag := "AI助战" if not bool(_actor.get("is_party", true)) else "自动战斗"
					_status_label.text = "%s [%s] 正在思考招式…" % [_actor.name, ai_tag]
			else:
				if _replay_playback:
					_close_menu()
					_replay_step_delay = 0.28
					if _status_label != null:
						_status_label.text = "回放中 · 轮到 %s 行动…" % _actor.name
				else:
					_open_menu()
					if _status_label != null:
						var rinfo := _skill_range_info(_actor)
						var sname := String(_actor.get("skill", ""))
						var sk_txt := sname if not sname.is_empty() else "普通拳脚"
						_status_label.text = "轮到 %s 行动 · 招式「%s」（%s） · 可先「移动」靠近再「攻击」，或按 O 切换「自动」" % [
							_actor.name, sk_txt, _aim_hint(rinfo)]
						if MobileUI.active:
							_status_label.text = "%s · %s（%s） · 可先移动，再点攻击" % [_actor.name, sk_txt, _aim_hint(rinfo)]

func _nearest_foe(actor: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var bd := 1 << 30
	for u in units:
		if u.alive and u.team != actor.team and _in_war_bounds(u.cell):
			var d: int = absi(u.cell.x - actor.cell.x) + absi(u.cell.y - actor.cell.y)
			if d < bd:
				bd = d
				best = u
	return best

func _unit_at(c: Vector2i) -> Dictionary:
	for u in units:
		if u.alive and u.cell == c:
			return u
	return {}

func _move_range_of(u: Dictionary) -> int:
	if not _yin_previous_actor.is_empty() and is_same(u, _actor):
		return 6
	# Round 48：103 控鹤 被控者移动步数归零（src: 190505-190507）
	if u.has("kkgc"):
		return 0
	var steps := Rules.battle_move_steps(u, units, _event_base(), _battle_war_id)
	return mini(steps, int(u.get("_shaolin_steps", steps)))

## 选格与落点共用同一份范围参数。招式覆盖只对当前武功生效。
func _skill_range_info(u: Dictionary) -> Dictionary:
	Rules.prepare_lbys(u, int(u.get("lbys_roll10_override", -1)))
	var sk: Dictionary = u.get("skill_dict", {})
	var lv := int(u.get("skill_level", 1))
	var base := _event_base()
	var opts := Rules.range_options(u, sk, base, _is_ai_controlled(u), int(_head.get("天气", -1)))
	if int(sk.get("id", 0)) == 82 and lv == 11 and Rules._pid_in_list(int(u.get("person_id", -1)), [585,586,587], base):
		var count := 0
		for ally in units:
			if ally.alive and ally.team == u.team and Rules._pid_in_list(int(ally.get("person_id", -1)), [585,586,587], base):
				count += 1
		if count >= 2:
			opts = {"m1":0, "m2":4 if count == 2 else 6, "a1":7, "a2":4 + int(opts.bonus)}
	return Rules.calc_skill_range_profile(sk, lv, opts)

func _compute_attack_cells(u: Dictionary, profile: Dictionary = {}) -> Dictionary:
	var p := _skill_range_info(u) if profile.is_empty() else profile
	var origin: Vector2i = u.cell
	var out := {}
	var r := int(p.cast_range)
	# War_CalMoveStep(flag=1/2)：建筑挡选点路径，角色与水面不挡。171/178 可穿越建筑。
	var sid := int(u.get("skill_dict", {}).get("id", 0))
	var limit := r * 2 if p.move in [1, 3] else r
	var queue: Array[Vector2i] = [origin]
	var steps := {origin:0}
	var index := 0
	while index < queue.size():
		var cell := queue[index]
		index += 1
		if Rules.can_aim_at(p, cell - origin):
			out[cell] = true
		if steps[cell] >= limit:
			continue
		for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := cell + dir
			if steps.has(next) or not _in_war_bounds(next):
				continue
			var idx := next.y * WAR_SIZE + next.x
			if sid not in [171, 178] and idx < _war_build.size() and _war_build[idx] > 0:
				continue
			steps[next] = steps[cell] + 1
			queue.append(next)
	return out

func _compute_aoe_cells(u: Dictionary, target_cell: Vector2i, profile: Dictionary = {}) -> Dictionary:
	var p := _skill_range_info(u) if profile.is_empty() else profile
	var out := {}
	if int(u.get("skill_id", 0)) == 10 and int(u.get("tszs", 0)) == 2:
		for pos in Rules.gsdn_rows(u.cell, target_cell, _calc_towards(u.cell, target_cell), units):
			out[pos] = true
	for cell in Rules.range_cells(u.cell, target_cell, p, WAR_SIZE):
		out[cell] = true
	# 128285–128299 / 149933: use the same three extra sweeps for preview and resolution.
	if int(u.get("skill_id",0)) == 57 and int(u.get("dbzt",0)) > 0 and Rules.match_id(int(u.get("person_id",-1)),579,_event_base()):
		var prev := maxi(1, int(u.get("skill_level",1)) - 1)
		var arm := Rules.skill_jy_int(u.get("skill_dict",{}),"移动范围%d" % prev,1)-1
		out = Rules.jyfw4(u,target_cell,out,WAR_SIZE,arm)
	if int(u.get("skill_id", 0)) == 180 and int(u.get("ryzs", 0)) in [3, 6]:
		Rules.mark_stick_aoe(u, target_cell, out, units, WAR_SIZE, _event_base())
	return out

## 122617-122714、149180-149320：合击伙伴的投射范围。
## 只有传奇合击且伙伴使用 37/60 时，原版才用伙伴自己的武功与等级重算 refw；
## 其余合击沿用攻击者当前武功的 atkfanwei。伙伴视图不得改动实战单位。
func _combo_partner_profile(u: Dictionary, combo_info: Dictionary) -> Dictionary:
	var partner: Dictionary = combo_info.get("partner", {})
	var skill_id := int(combo_info.get("partner_skill", 0))
	var entry: Dictionary = {}
	for entry_v in partner.get("skills_list", []):
		if entry_v is Dictionary and int((entry_v as Dictionary).get("id", 0)) == skill_id:
			entry = entry_v as Dictionary
			break
	var sk: Dictionary = {}
	if entry.get("dict", null) is Dictionary:
		sk = entry.get("dict", {})
	if sk.is_empty():
		sk = ContentDB.get_skill(str(skill_id))
	var view: Dictionary = u.duplicate(true)
	view["skill_id"] = skill_id
	view["skill_dict"] = sk
	view["skill_level"] = clampi(int(entry.get("level", 1)), 1, Rules.LEVEL_CAP)
	view["skill_raw_level"] = int(entry.get("raw_level", 0))
	view["skill"] = String(entry.get("name", ContentDB.display(sk.get("name", ""))))
	view["effect_id"] = String(entry.get("effect_id", sk.get("effect_id", "")))
	# 125495-125517：refw(WAR.WGZH, WAR.ZHLV) 用伙伴的武功/等级，但
	# refw 内部 pid = WAR.Person[WAR.CurID]（攻击者）仍读攻击者的 ZFLY/天赋，
	# 因此这里保留 view 从攻击者复制来的 zfly，不能给伙伴强行置 1。
	return _skill_range_info(view)

## 将伙伴投射范围并入主范围。combo_info 必须来自本次选点（后续段沿用同一身份）。
func _merge_combo_partner_area(area: Dictionary, u: Dictionary, target_cell: Vector2i, combo_info: Dictionary, profile: Dictionary = {}) -> Dictionary:
	if not bool(combo_info.get("triggered", false)):
		return area
	var partner_v: Variant = combo_info.get("partner", {})
	if not (partner_v is Dictionary):
		return area
	var partner: Dictionary = partner_v as Dictionary
	if partner.is_empty():
		return area
	var p: Dictionary = profile
	if p.is_empty():
		p = _skill_range_info(u)
	var partner_skill := int(combo_info.get("partner_skill", 0))
	if bool(combo_info.get("is_legend", false)) and partner_skill in [37, 60]:
		p = _combo_partner_profile(u, combo_info)
	var actor_cell: Vector2i = u.get("cell", Vector2i.ZERO)
	var partner_cell: Vector2i = partner.get("cell", Vector2i.ZERO)
	# 125544: WarDrawAtt(partner.x + x0 - x_2, partner.y + y0 - y_2, ...)
	var reflected: Vector2i = partner_cell + (actor_cell - target_cell)
	for cell in Rules.range_cells(partner_cell, reflected, p, WAR_SIZE):
		area[cell] = true
	return area

## 合击主范围（WarAllatt）+ 伙伴投射（WarDrawAtt flag=4）的并集。
func _compute_combo_aoe_cells(u: Dictionary, target_cell: Vector2i, profile: Dictionary = {}, allow_combo: bool = true, combo_info: Dictionary = {}) -> Dictionary:
	var p: Dictionary = profile if not profile.is_empty() else _skill_range_info(u)
	var area: Dictionary = _compute_aoe_cells(u, target_cell, p)
	if not allow_combo:
		return area
	var info: Dictionary = combo_info
	if info.is_empty():
		var sk: Dictionary = u.get("skill_dict", {})
		if sk.is_empty():
			return area
		info = Rules.find_combo_partner(u, {"cell": target_cell}, units, sk, _event_base())
	return _merge_combo_partner_area(area, u, target_cell, info, p)

## WarAllatt 148182–148184、WarDrawAtt 149933–149936。橙格只提示可触发范围。
func _bzbs_preview(u: Dictionary, aim: Vector2i, normal: Dictionary) -> Dictionary:
	if normal.is_empty() or int(u.get("skill_id", 0)) != 156 or not Rules.bzbs_preview_enabled(u, _event_base()):
		return {}
	var extra := Rules.jyfw4(u, aim, {}, WAR_SIZE, int(_skill_range_info(u).a))
	for cell in normal:
		extra.erase(cell)
	return extra

# 方向技可以点远处的敌人，前提是所选方向的真实覆盖格包含它。
func _aim_for_cell(cell: Vector2i) -> Vector2i:
	if _attack_cells.has(cell) or _actor.is_empty() or not _in_war_bounds(cell):
		return cell
	var p := _skill_range_info(_actor)
	if not p.directional and int(p.cast_range) != 0:
		return cell
	var best := cell
	var score := -INF
	var delta: Vector2i = cell - _actor.cell
	var check_bzbs := Rules.bzbs_preview_enabled(_actor, _event_base())
	for aim: Vector2i in _attack_cells:
		var guaranteed := cell in Rules.range_cells(_actor.cell, aim, p, WAR_SIZE)
		if guaranteed or (check_bzbs and Rules.jyfw4(_actor, aim, {}, WAR_SIZE, int(p.a)).has(cell)):
			var dot := Vector2(aim - _actor.cell).normalized().dot(Vector2(delta)) + (3.0 if guaranteed else 0.0)
			if dot > score:
				score = dot
				best = aim
	return best

func _refresh_attack_preview() -> void:
	_attack_cells = _compute_attack_cells(_actor)
	_aoe_cells.clear()
	var aim := _aim_for_cell(_hover_cell)
	if not _attack_cells.has(aim):
		aim = _actor.cell
		for foe in units:
			if foe.alive and foe.team != _actor.team:
				var candidate := _aim_for_cell(foe.cell)
				if _attack_cells.has(candidate):
					aim = candidate
					break
	if _attack_cells.has(aim):
		_hover_cell = aim
		_aoe_cells = _compute_combo_aoe_cells(_actor, aim)

## 预览首段费用，日月阶段只在副本上推演，不消耗战斗随机数。
func _cast_mp_hint(u: Dictionary) -> String:
	var skill: Dictionary = u.get("skill_dict", {})
	if skill.is_empty():
		return ""
	var actor := u.duplicate()
	var base := _event_base()
	if int(skill.get("id", 0)) == 173:
		Rules.sun_moon_segment(actor, base, {"bd_roll100":100, "ry_roll100":100, "ry_extra_roll100":100})
	if Rules.match_id(int(actor.get("person_id", -1)), 556, base) and int(actor.get("asfw", 0)) > 0:
		actor["asgj"] = int(actor.get("raw_props", {}).get("参悟30", 0))
	var level := int(actor.get("skill_level", 1))
	var mp := int(actor.get("mp", 0))
	var minimum := _skill_mp(skill, actor)
	if mp < minimum:
		return " · 内力不足（至少 %d）" % minimum
	var cost := Rules.segment_mp_cost(actor, skill, level, base)
	var affordable := Rules.affordable_level_from_lv(level, mp, minimum)
	var note := " · 首段耗内 %d" % mini(cost, mp)
	if affordable < level:
		note += "（降至%d重）" % affordable
	return note

func _aim_hint(p: Dictionary) -> String:
	var mp_hint := _cast_mp_hint(_actor)
	if p.directional:
		var hint := "选择相邻方向（含斜向）" if p.move == 3 else "选择上下左右方向"
		if Rules.bzbs_preview_enabled(_actor, _event_base()):
			hint += " · 橙色为百战百胜可能追加范围"
		return hint + mp_hint
	if p.cast_range == 0:
		return "以自身为中心" + mp_hint
	return ("选点距离 %d 格" % int(p.cast_range)) + mp_hint

func _compute_move_cells(u: Dictionary) -> Dictionary:
	var max_step := _move_range_of(u)
	if _aqing_confirm_cell and int(u.get("_zyyd", 0)) > 0:
		max_step = int(u._zyyd)
	var start: Vector2i = u.cell
	var visited: Dictionary = {start: 0}
	_move_parents = {start: start}
	var queue: Array = [start]
	var out: Dictionary = {}
	var mover_team: String = String(u.get("team", ""))
	var ignore_zoc: bool = Rules.qinggong_ignores_zoc(u, _event_base())
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		var dist: int = int(visited[cur])
		if dist >= max_step:
			continue
		for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1)]:
			var nxt: Vector2i = cur + d
			if not _in_war_bounds(nxt) or visited.has(nxt):
				continue
			if _is_war_blocked(nxt):
				continue
			var occ := _unit_at(nxt)
			if not occ.is_empty():
				continue
			visited[nxt] = dist + 1
			_move_parents[nxt] = cur
			out[nxt] = true
			# Round 32：ZOC——进入敌人正交相邻格后可落脚但不可继续前进（运行轻功无视 ZOC）
			if not Rules.zoc_cell_blocked(nxt, mover_team, units, ignore_zoc):
				queue.append(nxt)
	return out

## 按 BFS 前驱表还原从 start 到 dest 的逐格移动路径（不含起点）
func _reconstruct_move_path(start: Vector2i, dest: Vector2i) -> Array:
	var rev: Array = []
	var cur := dest
	var guard := 0
	while cur != start and guard < 64:
		guard += 1
		rev.append(cur)
		if not _move_parents.has(cur):
			return [dest]
		cur = _move_parents[cur]
	rev.reverse()
	return rev

## 启动战场单位沿路径的逐格平滑平移（移动中播放 walk 步态帧，停步切回 fight 备战姿）
func _start_move_anim(u: Dictionary, path: Array, on_done: Callable) -> void:
	if path.is_empty():
		on_done.call()
		return
	# War_Move 168654–168686：休息按实际剩余步数加成，进入敌方控制区则归零。
	var stopped := Rules.zoc_cell_blocked(path.back(), String(u.team), units, Rules.qinggong_ignores_zoc(u, _event_base()))
	u["_rest_steps_left"] = 0 if stopped else maxi(0, _move_range_of(u) - path.size())
	Rules.TalentStatus.reset_on_move(u, _event_base(), Rules)
	var start_cell: Vector2i = u.cell
	var full: Array = [start_cell]
	for c in path:
		full.append(c)
	u["render_pos"] = cell_world(start_cell)
	u["render_h"] = _cell_height_b(start_cell) * BS
	u["walk_anim_t"] = 0.0
	u["dir"] = _calc_towards(full[0], full[1])
	_move_anim = {
		"unit": u,
		"path": full,
		"seg": 0,
		"t": 0.0,
		"on_done": on_done,
	}

func _update_move_anim(delta: float) -> void:
	if _move_anim.is_empty():
		return
	var u: Dictionary = _move_anim["unit"]
	var path: Array = _move_anim["path"]
	var seg: int = int(_move_anim["seg"])
	var t: float = float(_move_anim["t"]) + delta
	u["walk_anim_t"] = float(u.get("walk_anim_t", 0.0)) + delta
	while t >= BATTLE_STEP_TIME and seg < path.size() - 1:
		t -= BATTLE_STEP_TIME
		seg += 1
		u["cell"] = path[seg]
		if seg < path.size() - 1:
			u["dir"] = _calc_towards(path[seg], path[seg + 1])
	if seg >= path.size() - 1:
		var end_cell: Vector2i = path[path.size() - 1]
		u["cell"] = end_cell
		u.erase("render_pos")
		u.erase("render_h")
		u.erase("walk_anim_t")
		_cam_target = cell_world(end_cell) - Vector2(0.0, _cell_height_b(end_cell) * BS)
		_replay_capture("%s 移动至 (%d, %d)" % [String(u.get("name", "")), end_cell.x, end_cell.y], {"kind": "move"})
		var cb: Callable = _move_anim["on_done"]
		_move_anim = {}
		cb.call()
		return
	var from_c: Vector2i = path[seg]
	var to_c: Vector2i = path[seg + 1]
	var alpha: float = clampf(t / BATTLE_STEP_TIME, 0.0, 1.0)
	var pos: Vector2 = cell_world(from_c).lerp(cell_world(to_c), alpha)
	var h_px: float = lerpf(_cell_height_b(from_c), _cell_height_b(to_c), alpha) * BS
	u["render_pos"] = pos
	u["render_h"] = h_px
	u["dir"] = _calc_towards(from_c, to_c)
	_cam_target = pos - Vector2(0.0, h_px)
	_move_anim["seg"] = seg
	_move_anim["t"] = t

func _enemy_act() -> void:
	if not _actor.is_empty():
		_ai_act(_actor)

## 切换某单位当前主动武功（idx = -1 表示普通拳脚）
func _apply_unit_skill(u: Dictionary, idx: int) -> void:
	_clear_kfzs_state(u)
	var slist: Array = u.get("skills_list", [])
	if idx < 0 or idx >= slist.size():
		u["active_skill_idx"] = -1
		u["skill_id"] = 0
		u["skill_slot"] = 0
		u["skill_level"] = 1
		u["skill_raw_level"] = 0
		u["skill"] = ""
		u["skill_dict"] = {}
		u["effect_id"] = ""
		return
	var sk: Dictionary = slist[idx]
	u["active_skill_idx"] = idx
	u["skill_id"] = int(sk.get("id", 0))
	u["skill_slot"] = int(sk.get("slot", 0))
	u["skill_level"] = int(sk.get("level", 1))
	u["skill_raw_level"] = clampi(int(sk.get("raw_level", 0)), 0, 999)
	u["skill"] = String(sk.get("name", ""))
	u["skill_dict"] = sk.get("dict", {})
	u["effect_id"] = String(sk.get("effect_id", ""))

## 通用战斗 AI：支持危机吃药、缺内休整、走位 + 多武功 AoE 综合评分择优
# War_AutoSelectWugong 117439–117471、117556–117566。天罡手动可选金刚不坏体，自动只选伤害类型0且排除该招。
func _ai_can_use_tiangang_inner(u: Dictionary, sk: Dictionary) -> bool:
	return Rules.match_bz(int(u.get("person_id", -1)), 6, _event_base()) \
			and int(sk.get("id", 0)) != 133 \
			and Rules.skill_jy_int(sk.get("dict", {}), "伤害类型", 0) == 0

const ClassicAI = preload("res://scripts/battle/battle_classic_ai.gd")

func _ai_act(u: Dictionary) -> void:
	if u.is_empty() or not bool(u.get("alive", false)) or not _in_war_bounds(u.cell):
		_finish_actor(0.0)
		return
	if _melee_mode == 1:
		_melee_begin_ai(u)
	var is_ally := String(u.get("team", "")) == "ally"
	var is_party := bool(u.get("is_party", false))
	# War_Think 118672–118711：只有常驻队员可指定防御、休息、走避。
	if is_party and int(_event_base().get("NetBattle", 0)) == 0:
		match int(Rules._raw_props(u).get("行为模式", 0)):
			2:
				_do_defend()
				return
			3:
				_do_rest()
				return
			4:
				_ai_reposition(u, true)
				return

	# 1. 常驻友军低血量优先尝试服丹保命（左右互搏第二行动禁用物品，src: 94915-94917 / 139817-139824）
	if is_ally and is_party and _zyhb_state != 2 and int(u.get("hp", 0)) <= int(float(int(u.get("max_hp", 1))) * 0.30):
		var best_item_id := ""
		var best_eff: Dictionary = {}
		var best_hp := 0
		for entry in _battle_inventory:
			var iid := str(entry.get("id", ""))
			var cnt := int(entry.get("count", 0))
			if iid == "" or cnt <= 0:
				continue
			var item := ContentDB.get_item(iid)
			# Round 56：AI 自动服丹统一走完整战斗丹药规则（仅类型3丹药，且受药罐子限制）
			if item.is_empty() or int(item.get("kind_raw", 0)) != 3:
				continue
			if _pill_blocked_by_takepill(item):
				continue
			var jy_ai_v: Variant = item.get("jy", {})
			if not (jy_ai_v is Dictionary):
				continue
			var h_add := int((jy_ai_v as Dictionary).get("加生命", 0))
			if h_add > best_hp:
				best_hp = h_add
				best_item_id = iid
				best_eff = item
		if best_item_id != "":
			_ai_reposition(u, true, best_item_id)
			return

	# 117450 / 118029：主动选招以 TrueHN 为门槛；追加段与反击不重走选招菜单。
	var slist: Array = u.get("skills_list", [])
	var cand_skills: Array = []
	var cur_mp := int(u.get("mp", 0))
	for i in slist.size():
		var sk: Dictionary = slist[i]
		var wt := int(sk.get("wg_type", 0))
		if wt == 11 or ((wt == 12 or wt == 13) and not _ai_can_use_tiangang_inner(u, sk)):
			continue
		if int(sk.get("id", 0)) == 168 and not Rules.can_use_skill_as_attack(int(u.get("person_id", -1)), int(sk.get("slot", 0)), 168, sk.get("dict", {}), _event_base(), u):
			continue
		var sd: Dictionary = sk.get("dict", {})
		var cost := _skill_mp(sd, u)
		if cost <= 0 or cur_mp >= cost:
			cand_skills.append(i)
	var nearest := _nearest_foe(u)
	if nearest.is_empty():
		_finish_actor(0.0)
		return
	# War_AutoFight 118744–118747：无可选武功先走避再休息，不生成空手攻击。
	if cand_skills.is_empty() or int(u.get("stamina", 0)) <= 10:
		_ai_reposition(u, true)
		return

	# 3. CLASSIC 会比较所有可达格，左右互搏第二行动只能原地出招。
	var can_move := _zyhb_state != 2 and not (_actor_moved and is_same(u, _actor))
	var reach: Dictionary = _compute_move_cells(u) if can_move else {}
	var classic := ClassicAI.applies(u, int(_head.get("难度", 1)))
	var plan := ClassicAI.choose(self, u, cand_skills, reach) if classic else {}
	var move_cands: Array = []
	for c_v in reach.keys():
		var c: Vector2i = c_v
		var md := absi(c.x - int(nearest.cell.x)) + absi(c.y - int(nearest.cell.y))
		move_cands.append({"cell": c, "dist": md})
	move_cands.sort_custom(func(a, b): return int(a["dist"]) < int(b["dist"]))
	var cand_cells: Array = []
	if not classic:
		cand_cells.append(u.cell)
		for k in mini(move_cands.size(), 32):
			cand_cells.append((move_cands[k] as Dictionary)["cell"])

	var orig_cell: Vector2i = u.cell
	var orig_idx := int(u.get("active_skill_idx", 0))
	var best_score := -1e9
	var best_cell: Vector2i = plan.get("cell", orig_cell)
	var best_sk := int(plan.get("skill_idx", -999))
	var best_target_cell: Vector2i = plan.get("target_cell", Vector2i(-1, -1))

	for c_v in cand_cells:
		var from_c: Vector2i = c_v
		var step_dist := absi(from_c.x - orig_cell.x) + absi(from_c.y - orig_cell.y)
		for sk_idx_v in cand_skills:
			var sk_idx := int(sk_idx_v)
			_apply_unit_skill(u, sk_idx)
			u["cell"] = from_c
			var eval := _eval_ai_cast(u, from_c)
			if not bool(eval.get("ok", false)):
				continue
			var score := float(eval.get("score", 0.0)) - float(step_dist) * 1.5
			if score > best_score:
				best_score = score
				best_cell = from_c
				best_sk = sk_idx
				best_target_cell = eval.get("target_cell", Vector2i(-1, -1))

	if not classic:
		u["cell"] = orig_cell
		_apply_unit_skill(u, orig_idx)

	# 4. 命中评估成功 → 选定最佳武功并移动出招；否则向最近敌人逼近
	if best_sk != -999 and best_target_cell.x >= 0:
		_apply_unit_skill(u, best_sk)
		if plan.has("lbys"):
			u["lbys"] = plan.lbys
		if best_cell != orig_cell:
			var path := _reconstruct_move_path(orig_cell, best_cell)
			var acting_u := u
			var tgt_cell := best_target_cell
			_start_move_anim(acting_u, path, func() -> void:
				if _over or not bool(acting_u.get("alive", false)):
					return
				_sync_map_gates()
				if _handover_cancelled_ai_move(acting_u, true):
					return
				_execute_ai_attack_cell(acting_u, tgt_cell))
			return
		_execute_ai_attack_cell(u, best_target_cell)
		return

	_ai_reposition(u, false)

## 94885–94989、118897–118905：有招但够不到先逼近，无招或服丹前走避。
func _ai_reposition(u: Dictionary, flee: bool, item_id: String = "") -> void:
	var path: Array = []
	if _zyhb_state != 2 and not _actor_moved:
		if flee:
			var cell := ClassicAI.escape_cell(self, u, _compute_move_cells(u))
			path = _reconstruct_move_path(u.cell, cell)
		else:
			path = ClassicAI.approach_path(self, u, _move_range_of(u))
	var moved_by_ai := not path.is_empty()
	_start_move_anim(u, path, func() -> void:
		if _over or not bool(u.get("alive", false)):
			return
		if moved_by_ai:
			_sync_map_gates()
		if _handover_cancelled_ai_move(u, moved_by_ai):
			return
		if item_id != "":
			_ai_use_battle_pill(u, item_id)
		else:
			_do_rest())

## 自动战斗移动期间被玩家取消自动：落步后不继续 AI 出招/服丹/休息，立即移交本回合手动控制。
func _handover_cancelled_ai_move(u: Dictionary, did_move: bool) -> bool:
	if _replay_playback or not is_same(u, _actor) or String(u.get("team", "")) != "ally" or _is_ai_controlled(u):
		return false
	if did_move:
		_actor_moved = true
		Rules.clear_konghe(u, units)
	_clear_kfzs_state(u)
	_enemy_delay = 0.0
	_mode = "idle"
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_clear_command_state()
	_clear_anqi_state()
	_close_skill_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_open_menu()
	if _status_label != null:
		_status_label.text = "已关闭自动战斗，%s 到达 (%d, %d)，请手动继续操作" % [String(u.get("name", "")), u.cell.x, u.cell.y]
	return true

## 评估单位 u 在 from_cell 使用当前已选武功的最佳落点与期望收益
func _eval_ai_cast(u: Dictionary, from_cell: Vector2i) -> Dictionary:
	var profile := _skill_range_info(u)
	var atk_cells := _compute_attack_cells(u, profile)
	if atk_cells.is_empty():
		return {"ok": false}
	var sk: Dictionary = u.get("skill_dict", {})
	var raw_lv := int(u.get("skill_level", 1))
	var mp := int(u.get("mp", 0))
	var mp_cost := _skill_mp(sk, u) if not sk.is_empty() else 0
	if mp < mp_cost:
		return {"ok": false}
	var lv := Rules.affordable_level_from_lv(raw_lv, mp, mp_cost)
	var power := Rules.resolved_skill_power(u, sk, lv, _event_base(), {"preview": true, "weather": int(_head.get("天气", -1))}) if not sk.is_empty() else 0
	var difficulty := maxi(1, int(_head.get("难度", 1)))
	var my_wx := _team_wuxue(u)
	var att_team := bool(u.get("is_party", String(u.get("team", "")) == "ally"))

	var best_score := -1e9
	var best_cell := Vector2i(-1, -1)
	# 从合法落点反查覆盖。相同命中组合只评分一次，避免大范围武功重复结算。
	var scored := {}
	for tc: Vector2i in atk_cells:
		var aoe := _compute_combo_aoe_cells(u, tc, profile)
		var group: Array[Vector2i] = []
		for foe in units:
			if foe.alive and foe.team != u.team and aoe.has(foe.cell):
				group.append(foe.cell)
		if group.is_empty() or scored.has(group):
			continue
		scored[group] = true
		var hits := 0
		var total_dmg := 0.0
		var kill_bonus := 0.0
		for h_v in units:
			var hu: Dictionary = h_v
			if not bool(hu.get("alive", false)) or String(hu.get("team", "")) == String(u.get("team", "")):
				continue
			if not aoe.has(hu.cell):
				continue
			hits += 1
			var off := absi(int(hu.cell.x) - from_cell.x) + absi(int(hu.cell.y) - from_cell.y)
			var res := Rules.hurt_life(u.duplicate(true), hu.duplicate(true), {
				"gold": _battle_gold(), "sxtj": _turn_ticks,
				"apply_mastery": int(sk.get("id", 0)) > 0, "mastery_preview": true, "zddh": _battle_war_id,
				"power": power, "skill_dict": sk, "ang": 0, "dng": 0,
				"my_wuxue": my_wx, "enemy_wuxue": _team_wuxue(hu),
				"difficulty": difficulty, "offset": off,
				"attacker_in_team": att_team,
				"take_pill": _take_pill,
				"defender_in_team": bool(hu.get("is_party", String(hu.get("team", "")) == "ally")),
				"attacker_in_party": bool(u.get("is_party", false)),
				"defender_in_party": bool(hu.get("is_party", false)),
				"enemy_alive": _alive_count(String(hu.get("team", ""))),
				"base": _event_base(),
				"attacker_book_reputation": _book_route_reputation(u),
				"defender_book_reputation": _book_route_reputation(hu),
				"allow_crit": false,
			})
			var d := float(res.get("hurt", 0.0))
			total_dmg += d
			if d >= float(int(hu.get("hp", 0))):
				kill_bonus += 150.0
		if hits > 0:
			var sc := total_dmg + kill_bonus + float(hits - 1) * 40.0
			if sc > best_score:
				best_score = sc
				best_cell = tc
	if best_cell.x < 0:
		return {"ok": false}
	return {"ok": true, "score": best_score, "target_cell": best_cell}

func _execute_ai_attack_cell(u: Dictionary, target_cell: Vector2i) -> void:
	if not _compute_attack_cells(u).has(target_cell):
		_finish_actor(0.0)
		return
	_set_audit_context(u, {}, target_cell, int(u.get("skill_id", 0)), 0)
	var aoe := _compute_combo_aoe_cells(u, target_cell)
	var hits := _nzqk_collect_hits(u, aoe, 0)
	if hits.is_empty():
		_finish_actor(0.0)
		return
	_run_attack_sequence(u, target_cell, hits, aoe, false)

## 我方行动入口：移动（64×64 战棋走位，每回合一次，移动后可继续攻击/休息/防御/等待/物品）
func _do_move() -> void:
	if _actor.is_empty() or _actor.team != "ally" or _actor_moved:
		return
	if _zyhb_state == 2:
		if _status_label != null:
			_status_label.text = "%s 左右互搏再动不可移动" % _actor.name
		return
	_move_cells = _compute_move_cells(_actor)
	if _move_cells.is_empty():
		_status_label.text = "%s 周围没有可移动的空位" % _actor.name
		return
	_attack_cells.clear()
	_aoe_cells.clear()
	_mode = "move"
	_close_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_close_skill_menu()
	_release_ui_focus()
	if not _move_cells.has(_hover_cell):
		var first_mc: Variant = _move_cells.keys()[0]
		if first_mc is Vector2i:
			_hover_cell = first_mc as Vector2i
	_status_label.text = "点击或按方向键/空格确认蓝色高亮格移动 %s（移动力 %d 格，右键或 Esc 返回）" % [_actor.name, _move_range_of(_actor)]
	if MobileUI.active:
		_status_label.text = "%s · 点蓝色格移动，最多 %d 格 · 点返回取消" % [_actor.name, _move_range_of(_actor)]

## 我方 UI 点击「攻击」：进入射程选格模式（严格按当前武功射程校验，不再隔空打人）
func _start_attack_mode() -> void:
	if _actor.is_empty() or _actor.team != "ally":
		return
	if int(_actor.get("skill_id", 0)) == 168 and not _firearm_available(_actor):
		var available := -1
		var skills: Array = _actor.get("skills_list", [])
		for i in skills.size():
			var sk: Dictionary = skills[i]
			if Rules.can_use_skill_as_attack(int(_actor.get("person_id", -1)), int(sk.get("slot", 0)), int(sk.get("id", 0)), sk.get("dict", {}), _event_base(), _actor):
				available = i
				break
		_apply_unit_skill(_actor, available)
	if int(_actor.get("mp", 0)) >= _skill_mp(_actor.get("skill_dict", {}), _actor):
		_maybe_open_kfzs_menu()
	_aoe_cells.clear()
	_mode = "attack"
	_close_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_release_ui_focus()
	var rinfo := _skill_range_info(_actor)
	var sk_name := String(_actor.get("skill", ""))
	if sk_name.is_empty():
		sk_name = "普通拳脚"
	_refresh_attack_preview()
	_status_label.text = "「%s」%s · 青色可选，红色杀伤 · 空格确认，右键返回" % [sk_name, _aim_hint(rinfo)]
	if MobileUI.active:
		_status_label.text = "「%s」%s · 点青色格出招，红色为伤害范围" % [sk_name, _aim_hint(rinfo)]
	_open_skill_menu_if_multi()

## 执行对指定射程格的攻击（支持点/线/十字/面范围内的全部敌方目标）
func _execute_attack_at_cell(target_cell: Vector2i) -> void:
	if _mode != "attack" or _action_lock_t > 0.0 or _actor.is_empty() or not _attack_cells.has(target_cell):
		return
	if int(_actor.get("mp", 0)) < _skill_mp(_actor.get("skill_dict", {}), _actor):
		_status_label.text = "当前武功内力不足，请换招或返回打坐"
		return
	if int(_actor.get("skill_id", 0)) == 168 and not _firearm_available(_actor):
		_status_label.text = "火枪需装备火枪、携带子弹并等待枪管冷却，请更换武功"
		return
	_set_audit_context(_actor, _selected_target, target_cell, int(_actor.get("skill_id", 0)), 0)
	var aoe := _compute_combo_aoe_cells(_actor, target_cell)
	var hits := _nzqk_collect_hits(_actor, aoe, 0)
	var possible := _nzqk_collect_hits(_actor, _bzbs_preview(_actor, target_cell, aoe), 0) if hits.is_empty() else []
	_replay_record_event("attack", {
		"pid": int(_actor.get("person_id", -1)),
		"skill_idx": int(_actor.get("active_skill_idx", 0)),
		"skill_id": int(_actor.get("skill_id", 0)),
		"cell": target_cell,
		"jjzs": int(_actor.get("jjzs", 0)),
		"tjzs": int(_actor.get("tjzs", 0)),
		"ryzs": int(_actor.get("ryzs", 0)),
	})
	# 原版 War_KfMove 只校验主角可选格：范围内没有敌人也可确认空挥并消耗行动/招式。
	_selected_target = hits[0] if not hits.is_empty() else ({} if possible.is_empty() else possible[0])
	_run_attack_sequence(_actor, target_cell, hits, aoe, false)

## 无头回归接口（供 verify_rewrite.gd H4 直接调用；不破坏现有校验脚本）
func _do_attack() -> void:
	if _actor.is_empty():
		return
	var target := _selected_target
	if target.is_empty() or not bool(target.get("alive", false)) or target.get("team", "") == _actor.get("team", ""):
		target = _nearest_foe(_actor)
	if not target.is_empty():
		var tc: Vector2i = target.cell
		var aoe: Dictionary = _compute_combo_aoe_cells(_actor, tc)
		_run_attack_sequence(_actor, tc, [target], aoe, true)
	else:
		_finish_actor(0.0)

## 等待：原版 CC.XT["等待"] = 消耗一次行动，下回合集气 +400（从集气条中间开始集气），快捷键 W
func _do_wait() -> void:
	if _actor.is_empty() or _actor.team != "ally":
		return
	# 等待（War_Wait，src: 185767-185785）：ID185 蓄力；ID5+习得179(太极拳) 进入太极·起势（防御+太极蓄力）
	var wait_pid: int = int(_actor.get("person_id", -1))
	if _match_id(wait_pid, 185):
		_actor["actup"] = 2
	var wait_txt: String = "伺机待发"
	_replay_record_event("wait", {"pid": wait_pid})
	_replay_capture("%s 等待（%s）" % [String(_actor.get("name", "")), "蓄力待发" if wait_pid == 185 else "伺机待发"], {"kind": "wait"})
	if _match_id(wait_pid, 5) and Rules.passive_person_kf(_actor, 179):
		_actor["defending"] = true
		_actor["taiji"] = 2
		wait_txt = "太极·起势"
		_spawn_popup(_actor.cell, "太极·起势", Color(0.62, 0.90, 0.70), 1, 22)
		_recalc_unit_speed(_actor)
	else:
		_spawn_popup(_actor.cell, "等待", Color(0.72, 0.82, 0.92), 0, 20)
	_play_unit_eft(_actor.cell, 72, 0.86, -1.0, true)
	_status_label.text = "%s %s（行动结束集气 +400）" % [_actor.name, wait_txt]
	_finish_actor(maxf(0.0, float(_actor.atb) - ATB_MAX) + 400.0)

## 休息/打坐：体力 += 3+Rnd(3)；内力 += 3+截断(内力最大值*vv3)；生命 += 3+截断(生命最大值/血量翻倍*vv3)
## src: dream_v2_zh.lua:168829-168908（War_RestMenu）
func _do_rest() -> void:
	if _actor.is_empty():
		return
	var in_party := bool(_actor.get("is_party", false))
	var has_steps := _zyhb_state != 2 and int(_actor.get("_rest_steps_left", _move_range_of(_actor))) > 0
	var r: Dictionary = Rules.rest_recover(_actor, in_party, has_steps, _event_base())
	if bool(r.get("blocked_tmp1000", false)):
		_spawn_popup(_actor.cell, "真·逆运筋脉·走火入魔", Color(0.64, 0.44, 0.96), 1, 20)
		_status_label.text = "%s 真气逆行，无法运功回复" % _actor.name
		_finish_actor(0.0)
		return
	var old_st := int(_actor.get("stamina", 0))
	var d_mp := int(r.mp)
	var d_hp := int(r.hp)
	var old_hp := int(_actor.get("hp", 0))
	var old_mp := int(_actor.get("mp", 0))
	_actor.stamina = clampi(old_st + int(r.stamina), 0, 100)
	var d_st := int(_actor.stamina) - old_st
	_actor.mp = clampi(old_mp + d_mp, 0, int(_actor.get("mp_max", 0)))
	_actor.hp = clampi(old_hp + d_hp, 0, int(_actor.get("max_hp", old_hp)))
	var hp_gain := int(_actor.hp) - old_hp
	var mp_gain := int(_actor.mp) - old_mp
	var rest_cell: Vector2i = _actor.cell
	var pop_row := 0
	if hp_gain != 0:
		_spawn_popup(rest_cell, "生命%+d" % hp_gain, Color(0.42, 0.90, 0.52), pop_row, 20)
		pop_row += 1
	if mp_gain != 0:
		_spawn_popup(rest_cell, "内力%+d" % mp_gain, Color(0.36, 0.72, 0.98), pop_row, 20)
		pop_row += 1
	if d_st != 0:
		_spawn_popup(rest_cell, "体力%+d" % d_st, Color(0.94, 0.78, 0.36), pop_row, 20)
	# 168891–168904：临时友军与敌人均按回复后的生命判断，只结算一次行动。
	if not in_party and int(_event_base().get("XTTX", 0)) == 0:
		if int(_actor.hp) * 2 > int(_actor.max_hp):
			_do_actup()
		else:
			_do_defend()
		return
	_actor["resting"] = true
	_status_label.text = "%s 打坐休整：体力 +%d，生命 %+d，内力 %+d" % [_actor.name, d_st, hp_gain, mp_gain]
	_replay_record_event("rest", {"pid": int(_actor.get("person_id", -1))})
	_replay_capture("%s 打坐休整：生命%+d 内力%+d 体力+%d" % [String(_actor.get("name", "")), hp_gain, mp_gain, d_st], {"kind": "rest"})
	_finish_actor(0.0)

## CurIDTXDH 85/86 + WarDelay(400)；姿态类指令与普通出手均扣 1000 集气。
func _finish_stance(message: String, effect: String, color: Color) -> void:
	var animation := 0.0
	if effect != "":
		animation = _play_unit_eft(_actor.cell, int(effect), 0.96, -1.0, false)
	if _ui_root != null:
		_schedule_fx(animation, _show_stance_box.bind(message, color))
	if _status_label != null:
		_status_label.text = "%s %s" % [_actor.name, message]
	_finish_actor(0.0)
	_action_lock_t = maxf(_action_lock_t, animation + 0.4)

## DrawStrBox(-1,-1) 在特效播完后显示。由战斗动画时钟回收，切场景时随 UI 根节点释放。
func _show_stance_box(message: String, color: Color) -> void:
	var box := Label.new()
	box.name = "StanceFeedback"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.text = message
	box.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	box.add_theme_font_size_override("font_size", 32)
	box.add_theme_color_override("font_color", color)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.95)
	style.border_color = UITheme.SW_BRASS
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12.0)
	style.content_margin_left = 24.0
	style.content_margin_right = 24.0
	box.add_theme_stylebox_override("normal", style)
	box.add_theme_color_override("font_color", UITheme.SW_INK if color == Color.GOLD else color.darkened(0.28))
	_ui_root.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_schedule_fx(0.4, box.queue_free)

## 防御架势：War_DefupMenu 置 WAR.Defup[id]=1（src: dream_v2_zh.lua:147146-147190）
## 效果在 Rules.hurt_life（伤害×0.75 / 八荒101 特例 ×0.6）与 calc_shaqi（气防+500 / 1000）消费；
## 太玄神功 102（主运或习得 50% 概率）防御时额外获得蓄力（Actup=2）。
func _do_defend() -> void:
	if _actor.is_empty():
		return
	_actor.defending = true
	var base_d: Dictionary = _event_base()
	var tx_act: bool = false
	if Rules.passive_person_kf(_actor, 102):
		if Rules.rnd(2) == 0 or Rules.passive_curr_ng(_actor, 102, base_d):
			tx_act = true
	elif Rules.passive_curr_ng(_actor, 102, base_d):
		tx_act = true
	if tx_act:
		_actor["actup"] = 2
	_replay_record_event("defend", {"pid": int(_actor.get("person_id", -1))})
	_replay_capture("%s 防御%s" % [String(_actor.get("name", "")), "·太玄蓄力" if tx_act else ""], {"kind": "defend"})
	_finish_stance("防御开始·太玄蓄力" if tx_act else "防御开始", "86", Color.GOLD if tx_act else Color(0.50, 0.88, 0.62))

## 蓄力：War_ActupMenu（src: dream_v2_zh.lua:147026-147145）
## 主运蛤蟆功 95：攻击×1.5、气攻+1200，并连带防御（Defup=1）与 HMGXL；
## 习得龙象般若功 103：攻击×1.5、气攻+1200，并连带防御；
## 习得紫霞神功 89（男）：另获紫霞蓄势层数（2+天书/7，敌方 4），层数耗尽前蓄力持续；
## 其余：基础蓄力×1.25 / 气攻+600。
func _apply_zxxs_a(base_a: Dictionary) -> void:
	if bool(_actor.get("is_party", false)):
		var tianshu_a: int = int(base_a.get("天书数量", 0))
		_actor["zxxs"] = 2 + int(float(tianshu_a) / 7.0)
	else:
		_actor["zxxs"] = 4

func _do_actup() -> void:
	if _actor.is_empty():
		return
	var base_a: Dictionary = _event_base()
	var sex_a: int = int(_actor.get("sex", Rules._raw_props(_actor).get("性别", 0)))
	var has89_a: bool = Rules.passive_person_kf(_actor, 89)
	var special_note: String = ""
	var failed_a: bool = false
	if Rules.passive_curr_ng(_actor, 95, base_a):
		_actor["actup"] = 2
		_actor["defending"] = true
		_actor["hmgxl"] = 1
		special_note = "攻守兼备·蓄势待发"
		if has89_a and sex_a != 1:
			_apply_zxxs_a(base_a)
			if int(_actor.get("zxxs", 1)) > 1:
				special_note += "·连绵不绝"
	elif Rules.passive_person_kf(_actor, 103):
		_actor["actup"] = 2
		_actor["defending"] = true
		special_note = "龙之蓄力·象之防御"
		if has89_a and sex_a != 1:
			_apply_zxxs_a(base_a)
			if int(_actor.get("zxxs", 1)) > 1:
				special_note += "·连绵不绝"
	elif has89_a and sex_a != 1:
		_actor["actup"] = 2
		_apply_zxxs_a(base_a)
		special_note = "紫霞蓄势·连绵不绝"
	else:
		var ok_a: bool = Rules.actup_jlsd_ok(_actor, base_a, {
			"actup_roll100": int(_actor.get("actup_roll100_override", -1)),
		})
		if ok_a:
			_actor["actup"] = 2
		else:
			failed_a = true
			special_note = "蓄力失败"
	_close_tactics_menu()
	var message := special_note if special_note != "" else "蓄力成功"
	_replay_record_event("actup", {"pid": int(_actor.get("person_id", -1))})
	_replay_capture("%s %s" % [String(_actor.get("name", "")), message], {"kind": "actup", "success": not failed_a})
	_finish_stance(message, "" if failed_a else "85", Color(0.78, 0.62, 0.62) if failed_a else Color.GOLD)

## 集中：War_Focus 置 WAR.Focus[id]=2（src: dream_v2_zh.lua:185787-185793）
## 持续期间暴击/命中类判定 +15%、集气速度×1.3；回合结束递减（2→1→无）。
func _do_focus() -> void:
	if _actor.is_empty() or _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	_actor["focus"] = 2
	_play_unit_eft(_actor.cell, 151, 0.88, -1.0, true)
	_spawn_popup(_actor.cell, "集中", UITheme.SW_BRASS_LIGHT, 0, 22, 0.0, 1.0, true)
	_close_tactics_menu()
	_status_label.text = "%s 凝神集中（集气速度与暴击判定提升）" % _actor.name
	_replay_record_event("focus", {"pid": int(_actor.get("person_id", -1))})
	_replay_capture("%s 集中" % String(_actor.get("name", "")), {"kind": "focus"})
	_finish_actor(0.0)

func _do_status() -> void:
	_detail_open = not _detail_open
	_refresh_status_detail()

# ---------------- Round 11 战斗指令：医疗 / 解毒 / 用毒 / 查看 ----------------

func _event_base() -> Dictionary:
	if _replay_playback and not _replay_override_base.is_empty():
		return _replay_override_base
	if Game != null and Game.event_ctx != null:
		var eb: Dictionary = Game.event_ctx.base
		# Round 80：同步锻造数据（CC.ForgeList / GetLocalForgeData）到战斗 base
		eb["forge_list"] = Game.event_ctx.forge_list()
		return eb
	return {}

## 2026-12-23：在 set_opening_atb 之前初始化确定性随机种子，确保回放起手顺序完全一致。
func _replay_init_seed() -> void:
	if _replay_playback:
		_replay_seed = int(_request.get("replay_seed", 0))
		seed(_replay_seed)
		return
	var sv: Variant = _request.get("replay_seed", null)
	if sv is int or sv is float:
		_replay_seed = int(sv)
	else:
		_replay_seed = (int(Time.get_unix_time_from_system()) % 1000000) * 100 + randi_range(0, 99)
	seed(_replay_seed)

## Round 80 + 2026-12-23：开始录像并写入完整入战快照（供真·战场重演方案 A）。
func _replay_start() -> void:
	_replay_rec = {}
	if _replay_playback:
		_refresh_replay_bar()
		return
	var rtitle: String = _head_text()
	if rtitle.is_empty():
		rtitle = String(_request.get("title", ""))
	if rtitle.is_empty():
		rtitle = "战斗#%d" % _battle_war_id
	_replay_rec = ReplaySystemScript.make_recording(rtitle, _battle_war_id, _replay_seed,
		{"difficulty": int(_head.get("难度", 1))})
	if _embedded and not _request.is_empty():
		ReplaySystemScript.set_live_snapshot(_replay_rec, _request, _event_base())
	ReplaySystemScript.add_step(_replay_rec, "战斗开始：%s（种子 %d）" % [rtitle, _replay_seed],
		units, {"kind": "start"})

func _replay_record_event(kind: String, data: Dictionary = {}, allow_ai: bool = false) -> void:
	if _replay_playback or _replay_rec.is_empty():
		return
	if not allow_ai:
		if _actor.is_empty() or String(_actor.get("team", "")) != "ally" or _is_ai_controlled(_actor):
			return
	ReplaySystemScript.add_event(_replay_rec, kind, data)

func _replay_capture(action_text: String, extra: Dictionary = {}) -> void:
	if _replay_playback or _replay_rec.is_empty():
		return
	ReplaySystemScript.add_step(_replay_rec, action_text, units, extra)

func _replay_consume_prep() -> void:
	var selected_idx: Array = []
	if _replay_cursor < _replay_events_in.size():
		var ev: Dictionary = _replay_events_in[_replay_cursor]
		if String(ev.get("kind", "")) == "prep_done":
			var data: Dictionary = ev.get("data", {}) if ev.get("data", null) is Dictionary else {}
			var si: Variant = data.get("selected_indices", [])
			if si is Array:
				selected_idx = si as Array
			_replay_cursor += 1
	if not selected_idx.is_empty():
		var roster: Array = _prep_data.get("roster", [])
		for i in roster.size():
			if roster[i] is Dictionary:
				(roster[i] as Dictionary)["selected"] = (i in selected_idx)
		_rebuild_allies_from_prep()
	else:
		var roster_fb: Array = _prep_data.get("roster", [])
		var any_sel := false
		for rec_fb in roster_fb:
			if rec_fb is Dictionary and bool((rec_fb as Dictionary).get("selected", false)):
				any_sel = true
				break
		if not any_sel and not roster_fb.is_empty():
			var max_fb: int = maxi(1, int(_prep_data.get("max_allies", 6)))
			var picked := 0
			for rec_fb in roster_fb:
				if picked >= max_fb:
					break
				if rec_fb is Dictionary and bool((rec_fb as Dictionary).get("default_selected", false)):
					(rec_fb as Dictionary)["selected"] = true
					picked += 1
			if picked == 0 and roster_fb[0] is Dictionary:
				(roster_fb[0] as Dictionary)["selected"] = true
			_rebuild_allies_from_prep()
	_refresh_replay_bar()
	_confirm_prep()

func _replay_dispatch_next() -> void:
	if _over or _actor.is_empty() or _is_ai_controlled(_actor):
		return
	while _replay_cursor < _replay_events_in.size():
		var ev: Dictionary = _replay_events_in[_replay_cursor]
		var kind := String(ev.get("kind", ""))
		var data: Dictionary = ev.get("data", {}) if ev.get("data", null) is Dictionary else {}
		if kind == "prep_done":
			_replay_cursor += 1
			continue
		_replay_cursor += 1
		_refresh_replay_bar()
		match kind:
			"set_auto":
				_global_auto = bool(data.get("value", false))
				_refresh_auto_buttons()
				if _is_ai_controlled(_actor):
					_enemy_delay = 0.0
					return
				_replay_step_delay = 0.12
				return
			"yungong":
				var op := String(data.get("op", ""))
				var sid := int(data.get("skill_id", 0))
				match op:
					"run_ng": _run_neigong(sid)
					"stop_ng": _stop_neigong()
					"run_qg": _run_qinggong(sid)
					"stop_qg": _stop_qinggong()
					"linyun": _run_linyun_neigong(sid)
				_close_menu()
				_replay_step_delay = 0.22
				return
			"tgrts_pick":
				_actor["tgrts_pick_alt"] = bool(data.get("alt", false))
				_do_tgrts()
				_replay_step_delay = 0.20
				return
			"move":
				var mc: Variant = data.get("cell", Vector2i(-1, -1))
				if mc is Vector2i:
					var mcv: Vector2i = mc as Vector2i
					_move_cells = _compute_move_cells(_actor)
					if _move_cells.has(mcv):
						_mode = "move"
						_confirm_move_to_cell(mcv)
						return
			"attack":
				var sk_idx := int(data.get("skill_idx", -1))
				var sk_id := int(data.get("skill_id", 0))
				var slist: Array = _actor.get("skills_list", [])
				if sk_idx >= 0 and sk_idx < slist.size() and int((slist[sk_idx] as Dictionary).get("id", -1)) == sk_id:
					_apply_unit_skill(_actor, sk_idx)
				else:
					for i in slist.size():
						if int((slist[i] as Dictionary).get("id", -1)) == sk_id:
							_apply_unit_skill(_actor, i)
							break
				var jj := int(data.get("jjzs", 0))
				var tj := int(data.get("tjzs", 0))
				var ry := int(data.get("ryzs", 0))
				if jj > 0: _actor["jjzs"] = jj
				if tj > 0: _actor["tjzs"] = tj
				if ry > 0: _actor["ryzs"] = ry
				var tc: Variant = data.get("cell", Vector2i(-1, -1))
				if tc is Vector2i:
					var tcv: Vector2i = tc as Vector2i
					_refresh_attack_preview()
					_mode = "attack"
					_attack_cells[tcv] = true
					_execute_attack_at_cell(tcv)
					return
			"wait":
				_do_wait()
				return
			"rest":
				_do_rest()
				return
			"defend":
				_do_defend()
				return
			"actup":
				_do_actup()
				return
			"focus":
				_do_focus()
				return
			"retreat":
				_do_retreat()
				return
			"command":
				var ck := String(data.get("kind", ""))
				var cc: Variant = data.get("cell", Vector2i(-1, -1))
				_pill_item_id = String(data.get("item_id", ""))
				if not ck.is_empty() and cc is Vector2i:
					var ccv: Vector2i = cc as Vector2i
					_mode = ck
					_range_cells[ccv] = true
					_execute_command_at_cell(ck, ccv)
					return
		break
	# 录制的指令已播完（如旧/截断录像或数值改动引起额外回合）→ 自动接管，绝不卡死
	_replay_exhausted_fallback = true
	_global_auto = true
	_refresh_auto_buttons()
	if _status_label != null:
		_status_label.text = "录像指令已播完，已由 AI 自动接管收尾"

func _toggle_replay_pause() -> void:
	if not _replay_playback:
		return
	_replay_paused = not _replay_paused
	_refresh_replay_bar()

func _set_replay_speed(sp: float) -> void:
	if not _replay_playback:
		return
	_replay_speed = clampf(sp, 0.5, 4.0)
	_refresh_replay_bar()

func _refresh_replay_bar() -> void:
	if not _replay_playback or _replay_bar == null:
		return
	_replay_bar.visible = true
	if _replay_info_label != null:
		var rtitle := String(_request.get("replay_title", _head_text()))
		_replay_info_label.text = "回放中 · %s  |  指令 %d / %d" % [rtitle, _replay_cursor, _replay_events_in.size()]
	if _replay_pause_btn != null:
		_replay_pause_btn.text = "▶ 继续[Space]" if _replay_paused else "⏸ 暂停[Space]"
		UITheme.style_sw_button(_replay_pause_btn, "cinnabar" if _replay_paused else "ink", 12, 6)
	for sp_k in _replay_speed_btns.keys():
		var sb: Button = _replay_speed_btns[sp_k]
		var sp_v := float(sp_k)
		UITheme.style_sw_button(sb, "celadon" if is_equal_approx(_replay_speed, sp_v) else "normal", 10, 6)

func _match_id(pid: int, tid: int) -> bool:
	return Rules.match_id(pid, tid, _event_base())

func _match_bz(pid: int, flag: int) -> bool:
	return Rules.match_bz(pid, flag, _event_base())

func _match_zj(pid: int) -> bool:
	return Rules.match_zj(pid, _event_base())

func _is_command_mode() -> bool:
	return _mode == "doctor" or _mode == "dec_poison" or _mode == "poison" or _mode == "anqi" or _mode == "pill" 		or _mode.begins_with("tgrts_")

func _clear_command_state() -> void:
	_range_cells.clear()
	_command_cells.clear()
	_tgrts_pending_unit = {}

func _clear_anqi_state() -> void:
	_anqi_item_id = ""
	_anqi_item_int = -1
	_anqi_life = 0
	_anqi_poison = 0

## 施术范围：对齐原版 War_CanMoveXY(flag=1) / War_FindNextStep：忽略单位，仅被阻挡/建筑阻断
func _compute_command_range(actor: Dictionary, step: int, relocate := false) -> Dictionary:
	var start: Vector2i = actor.cell
	var visited: Dictionary = {start: 0}
	var out: Dictionary = {start: true}
	var queue: Array = [start]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		var d: int = int(visited[cur])
		if d >= step:
			continue
		# War_FindNextStep 168423–168467 挪移/擒龙按右、左、下、上遍历，空位仍由玩家选。
		var directions := [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP] if relocate else [Vector2i.UP, Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN]
		for dv in directions:
			var nc: Vector2i = cur + dv
			if not _in_war_bounds(nc) or visited.has(nc):
				continue
			if relocate:
				# War_CanMoveXY(flag=1) 可越过水面和单位，落点另行检查。
				if (dv.x != 0 and (nc.x <= 0 or nc.x >= WAR_SIZE - 1)) or (dv.y != 0 and (nc.y <= 0 or nc.y >= WAR_SIZE - 1)):
					continue
				var index := nc.y * WAR_SIZE + nc.x
				if (index < _war_blocked.size() and _war_blocked[index] != 0) or (index < _war_build.size() and _war_build[index] > 0):
					continue
			elif _is_war_blocked(nc):
				continue
			visited[nc] = d + 1
			out[nc] = true
			queue.push_back(nc)
	return out

## 特色指令入口（GRTS 565 镇静 / 4 虚弱；src: 141902-142025）
func _do_tgrts() -> void:
	if _actor.is_empty() or _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	if _zyhb_state == 2:
		return
	var tcmd: Dictionary = Rules.tgrts_command(_actor, _tgrts_base())
	var tmode: String = String(tcmd.get("mode", ""))

	if tmode == "":
		if _status_label != null:
			_status_label.text = "%s 没有可用的特色指令" % _actor.name
		return
	if not Rules.command_available(_actor, tmode, units): return
	if tmode == "feihu":
		if not _actor.has("zlxd"):
			_actor["zlxd"] = -2
		if int(_actor.get("zlxd", -2)) >= 1:
			if _status_label != null:
				_status_label.text = "%s 雪山飞狐已用尽（限 3 次）" % _actor.name
			return
		if int(_actor.get("stamina", 0)) <= 20:
			if _status_label != null:
				_status_label.text = "%s 体力不足（雪山飞狐需体力>20）" % _actor.name
			return
		_enter_command_mode("tgrts_feihu")
		return
	if tmode in ["qingxiao", "tongshuai", "bingxue", "lingbo", "lingdang", "qunliao", "shidu", "cuifu", "yindu",
			"laoer", "bingxin", "lingshe", "puzhao", "aohan", "huixin", "huisuo", "jindao",
			"changchun", "zhenxin", "gongfu", "shihui", "zhebie", "yingyuan", "huanhua",
			"huimou", "yirong", "yushou", "dunjia", "yinjiu", "fashu", "haoling"]:
		_execute_tgrts_immediate(tmode)
		return
	if tmode == "badao":
		if int(_actor.get("stamina", 0)) <= 20:
			if _status_label != null:
				_status_label.text = "%s 体力不足（霸道需体力>20）" % _actor.name
			return
		if _actor.has("badao_choice_override"):
			_execute_tgrts_badao(int(_actor.get("badao_choice_override", 1)))
		else:
			_open_badao_menu()
		return
	if tmode in ["yixing", "huanwei"]:
		_execute_tgrts_wuchang(tmode)
		return
	if tmode == "tongshou":
		var ts_chk: Dictionary = Rules.tongshou_check(_actor, _tgrts_base())
		if not bool(ts_chk.get("ok", false)):
			if _status_label != null:
				_status_label.text = "%s 无法施展同寿：%s" % [_actor.name, String(ts_chk.get("reason", "未满足发动条件"))]
			return
	if tmode == "jinzhen":
		var jz_chk: Dictionary = Rules.jinzhen_check(_actor, _tgrts_base())
		if not bool(jz_chk.get("ok", false)):
			if _status_label != null:
				_status_label.text = "%s 无法施展金针：%s" % [_actor.name, String(jz_chk.get("reason", "未满足发动条件"))]
			return
	if tmode in ["nuoyi", "qinlong"]:
		if int(_actor.get("stamina", 0)) <= 10 or int(_actor.get("mp", 0)) <= 500:
			if _status_label != null:
				_status_label.text = "%s 条件不足（%s需体力>10、内力>500）" % [
					_actor.name, "挪移" if tmode == "nuoyi" else "擒龙"]
			return
	if tmode == "konghe":
		if int(_actor.get("stamina", 0)) <= 10 or int(_actor.get("mp", 0)) <= 500:
			if _status_label != null:
				_status_label.text = "%s 条件不足（控鹤需体力>10、内力>500）" % _actor.name
			return
		if _actor.has("kkgz"):
			if _status_label != null:
				_status_label.text = "%s 正在控鹤，无法再次施展" % _actor.name
			return
	if tmode in ["zhuisha", "sizhan"]:
		if int(_actor.get("stamina", 0)) <= 20 or int(_actor.get("mp", 0)) <= 1000:
			if _status_label != null:
				_status_label.text = "%s 条件不足（%s需体力>20、内力>1000）" % [
					_actor.name, "追杀" if tmode == "zhuisha" else "死战"]
			return
		if tmode == "zhuisha" and _actor.has("zssd_target_pid"):
			if _status_label != null:
				_status_label.text = "%s 已有追杀目标" % _actor.name
			return
		if tmode == "sizhan" and _actor.has("szsdg"):
			if _status_label != null:
				_status_label.text = "%s 已锁定死战目标" % _actor.name
			return
	if tmode in ["zhenjing", "xuruo"] and int(_actor.get("stamina", 0)) < 21:
		if _status_label != null:
			_status_label.text = "%s 体力不足（特色指令需体力>20）" % _actor.name
		return
	if tmode == "chuangong" and not _can_pass_energy(_actor):
		if _status_label != null:
			_status_label.text = "%s 传功需体力≥20、内力≥1000，且五格内有其他友方" % _actor.name
		return
	if tmode == "qibu" and (int(_actor.get("stamina", 0)) <= 25 or int(_actor.get("mp", 0)) <= 300):
		if _status_label != null:
			_status_label.text = "%s 条件不足（气补需体力>25、内力>300）" % _actor.name
		return
	if tmode == "fangxue" and (int(_actor.get("stamina", 0)) <= 25 or int(_actor.get("mp", 0)) <= 300):
		if _status_label != null:
			_status_label.text = "%s 条件不足（放血需体力>25、内力>300）" % _actor.name
		return
	_enter_command_mode("tgrts_" + tmode)

## 特色指令即时型：青箫63 / 统率74 / 冰雪93 / 凌波53（src: 143166-143196 / 143225-143229 / 144514-144556）
## Round 47 自由行动类特色指令：12 老而弥坚 / 59 冰心 / 669 灵蛇 / 579 普照
## 原版 War_TgrtsMenu return 70：不结束行动、回到行动菜单（不扣体力/内力）。
func _execute_tgrts_free_buff(mode: String, base: Dictionary) -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var res: Dictionary = {}
	match mode:
		"laoer":
			res = Rules.tgrts_laoer(a)
		"bingxin":
			res = Rules.tgrts_bingxin(a, base)
		"lingshe":
			res = Rules.tgrts_lingshe(a, base)
		"puzhao":
			res = Rules.tgrts_puzhao(a, units, base)
		"huisuo":
			res = Rules.tgrts_huisuo(a, base)
		"zhebie":
			res = Rules.apply_zhebie(a)
		_:
			return
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s %s" % [a.name, String(res.get("reason", "无法施展"))]
		return
	var pid := int(a.get("person_id", -1))
	if ((mode == "bingxin" and pid == 59) or (mode == "puzhao" and pid == 579)) and Game != null and Game.event_ctx != null:
		Game.event_ctx.set_attrib(pid, "个人觉醒", Rules.unit_awakening(a))
	var label_txt: String = "老而弥坚"
	if mode == "bingxin":
		label_txt = "冰心"
	elif mode == "lingshe":
		label_txt = "灵蛇"
	elif mode == "puzhao":
		label_txt = "十一面遍照"
	elif mode == "huisuo":
		label_txt = "回溯"
	elif mode == "zhebie":
		label_txt = "哲别"
		# Round 62：55 哲别 武功2 → 171（神射），同步技能槽（src: 144388-144390）
		var rp_zb0: Variant = a.get("raw_props", {})
		var rp_zb_d: Dictionary = rp_zb0 as Dictionary if rp_zb0 is Dictionary else {}
		_refresh_unit_skill_slot(a, 2, 171, int(rp_zb_d.get("武功等级2", 0)))
	_play_tgrts_eft(mode, a.cell, [], false)
	_spawn_popup(a.cell, label_txt, Color(0.86, 0.86, 1.0), 0, 22)
	if mode == "puzhao":
		var hits_v: Variant = res.get("hits", [])
		if hits_v is Array:
			for hv in (hits_v as Array):
				if hv is Dictionary:
					_spawn_popup((hv as Dictionary).cell, "十一面遍照", Color(0.94, 0.86, 0.52), 1, 18)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【%s】（自由行动）" % [a.name, label_txt]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_open_menu()

func _execute_tgrts_immediate(mode: String) -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var base: Dictionary = _event_base()
	if mode in ["laoer", "bingxin", "lingshe", "puzhao", "huisuo", "zhebie"]:
		_execute_tgrts_free_buff(mode, base)
		return
	if mode == "changchun":
		_execute_tgrts_changchun()
		return
	if mode == "haoling":
		_execute_tgrts_haoling()
		return
	if mode == "zhenxin":
		_execute_tgrts_zhenxin()
		return
	if mode == "gongfu":
		_execute_tgrts_gongfu()
		return
	if mode == "shihui":
		_execute_tgrts_shihui()
		return
	if mode == "yingyuan":
		_execute_tgrts_yingyuan()
		return
	if mode == "huanhua":
		if int(a.get("stamina",0)) < 30:
			if _status_label != null: _status_label.text = "幻化需体力≥30、内力≥1000"
			return
		_open_huanhua_menu()
		return
	if mode == "huimou":
		_execute_tgrts_huimou()
		return
	if mode == "yirong":
		_open_yirong_menu()
		return
	if mode == "yushou":
		_open_yushou_menu()
		return
	if mode == "dunjia":
		_execute_tgrts_dunjia()
		return
	if mode == "yinjiu":
		_open_yinjiu_menu()
		return
	if mode == "fashu":
		_open_fashu_menu()
		return
	if mode == "huixin":
		_execute_tgrts_huixin()
		return
	if mode == "jindao":
		_execute_tgrts_jindao()
		return
	var pid: int = int(a.get("person_id", -1))
	var st: int = int(a.get("stamina", 0))
	var mp: int = int(a.get("mp", 0))
	var need_st: int = 0
	var need_mp: int = 0
	var cost_st: int = 0
	var cost_mp: int = 0
	var label: String = ""
	match mode:
		"qingxiao":
			need_st = 20
			need_mp = 500
			label = "青箫"
			if Rules.match_zj(pid, base):
				cost_st = 5
				cost_mp = 150
			else:
				cost_st = 10
				cost_mp = 300
		"tongshuai":
			need_st = 11
			need_mp = 151
			cost_st = 10
			cost_mp = 150
			label = "统率"
		"bingxue":
			need_st = 11
			need_mp = 201
			cost_st = 10
			cost_mp = 200
			label = "冰雪"
		"lingbo":
			need_st = 21
			cost_st = 10
			label = "凌波"
		"lingdang":
			need_st = 11
			need_mp = 201
			cost_st = 10
			cost_mp = 200
			label = "铃铛"
		"qunliao":
			need_st = 30
			need_mp = 300
			cost_st = 15
			cost_mp = 300
			label = "群疗"
		"shidu":
			need_st = 30
			need_mp = 300
			cost_st = 15
			cost_mp = 300
			label = "施毒"
		"cuifu":
			need_st = 10
			need_mp = 1000
			cost_st = 5
			cost_mp = 500
			label = "催符"
		"yindu":
			need_st = 21
			need_mp = 1001
			cost_st = 5
			cost_mp = 500
			label = "引毒"
		"aohan":
			need_st = 11
			need_mp = 201
			cost_st = 10
			cost_mp = 200
			label = "傲寒"
		_:
			return
	if st < need_st or mp < need_mp:
		if _status_label != null:
			_status_label.text = "%s 条件不足（需体力≥%d、内力≥%d）" % [a.name, need_st, need_mp]
		return
	if mode == "cuifu" and Rules.tgrts_cuifu_targets(a, units).is_empty():
		if _status_label != null:
			_status_label.text = "%s 没有可催动的符（需敌方带种符/天罪印记）" % a.name
		return
	if mode == "yindu" and Rules.tgrts_yindu_targets(a, units).is_empty():
		if _status_label != null:
			_status_label.text = "%s 没有中毒达到 100 的敌人可引毒" % a.name
		return
	a["stamina"] = clampi(st - cost_st, 0, 100)
	a["mp"] = clampi(mp - cost_mp, 0, int(a.get("mp_max", mp)))
	var team_a: String = String(a.get("team", ""))
	var tgrts_fx_targets: Array[Vector2i] = []
	if mode == "qingxiao":
		for u in units:
			if bool(u.get("alive", false)) and String(u.get("team", "")) == team_a:
				var hv: int = int(u.get("hurt_deg", 0))
				u["hurt_deg"] = maxi(0, hv - 35)
				if hv > 0:
					_spawn_popup(u.cell, "内伤-%d" % mini(35, hv), Color(0.62, 0.92, 0.66), 1, 18)
		a["qxly"] = 2
	elif mode == "tongshuai":
		for u in units:
			if not is_same(u, a) and bool(u.get("alive", false)) and String(u.get("team", "")) == team_a:
				var ab: float = float(u.get("atb", 0.0))
				u["atb"] = minf(ab + 200.0, 999.0)
				_spawn_popup(u.cell, "集气+200", Color(0.86, 0.92, 0.62), 1, 18)
	elif mode == "bingxue":
		for u in units:
			if bool(u.get("alive", false)) and String(u.get("team", "")) == team_a:
				u["burn_deg"] = 0
				if Rules.match_id(int(u.get("person_id", -1)), 589, base):
					u["ice_deg"] = mini(100, int(u.get("ice_deg", 0)) + 50)
		a["defending"] = true
	elif mode == "lingbo":
		a["tz_dy"] = 1
	elif mode == "lingdang":
		var ld_rolls: Dictionary = {"base": base}
		var ld_ov: Variant = a.get("lingdang_roll_override", null)
		if ld_ov is Dictionary:
			for ld_k in (ld_ov as Dictionary).keys():
				ld_rolls[ld_k] = (ld_ov as Dictionary)[ld_k]
		Rules.lingdang_shuffle(a, units, ld_rolls)
		_spawn_popup(a.cell, "铃铛·叮叮当当", Color(0.86, 0.86, 0.66), 0, 20)
		for u_ld in units:
			if bool(u_ld.get("alive", false)):
				_spawn_popup(u_ld.cell, "集气重排", Color(0.74, 0.78, 0.92), 2, 16)
	elif mode == "qunliao":
		var q_hits: Array = Rules.apply_qunliao(a, units)
		for uv_q in q_hits:
			var uq: Dictionary = uv_q as Dictionary
			tgrts_fx_targets.append(uq.cell)
			_spawn_popup(uq.cell, "群疗·40", Color(0.52, 0.92, 0.62), 1, 18)
		label = "群疗（%d 人）" % q_hits.size()
	elif mode == "shidu":
		var s_hits: Array = Rules.apply_shidu(a, units, base)
		for uv_s in s_hits:
			var us: Dictionary = uv_s as Dictionary
			tgrts_fx_targets.append(us.cell)
			_spawn_popup(us.cell, "施毒·50", Color(0.62, 0.90, 0.42), 1, 18)
		label = "施毒（%d 人）" % s_hits.size()
	elif mode == "cuifu":
		var c_hits: Array = Rules.apply_cuifu(a, units)
		for uv_c in c_hits:
			var uc: Dictionary = uv_c as Dictionary
			tgrts_fx_targets.append(uc.cell)
			_spawn_popup(uc.cell, "催符", Color(0.94, 0.84, 0.44), 1, 18)
		label = "催符（%d 符）" % c_hits.size()
	elif mode == "yindu":
		var y_res: Array = Rules.apply_yindu(a, units)
		for yr_v in y_res:
			var yr: Dictionary = yr_v as Dictionary
			var uy_v: Variant = yr.get("unit", {})
			if uy_v is Dictionary and not (uy_v as Dictionary).is_empty():
				tgrts_fx_targets.append((uy_v as Dictionary).cell)
				_spawn_popup((uy_v as Dictionary).cell, "引毒 -%d" % int(yr.get("damage", 0)), Color(0.84, 0.52, 0.92), 1, 20)
		label = "引毒（%d 人）" % y_res.size()
	elif mode == "aohan":
		var ao_res: Dictionary = Rules.apply_aohan(a, units, base)
		var ao_hits_v: Variant = ao_res.get("hits", [])
		if ao_hits_v is Array:
			for ao_v in (ao_hits_v as Array):
				if ao_v is Dictionary:
					_spawn_popup((ao_v as Dictionary).cell, "傲寒", Color(0.62, 0.88, 1.0), 1, 18)
		a["defending"] = true
		var ao_heal: int = int(ao_res.get("healed", 0))
		if ao_heal > 0:
			_spawn_popup(a.cell, "傲寒·生命+%d" % ao_heal, Color(0.52, 0.92, 0.62), 0, 20)
		label = "傲寒（治疗+%d）" % ao_heal
	_play_tgrts_eft(mode, a.cell, tgrts_fx_targets, true)
	_spawn_popup(a.cell, label, Color(0.78, 0.86, 1.0), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【%s】（体力 -%d，内力 -%d）" % [a.name, label, cost_st, cost_mp]
	_close_menu()
	_close_tactics_menu()
	var finish_gauge: float = 0.0
	if mode == "qingxiao" and Rules.match_zj(pid, base):
		finish_gauge = 500.0
	elif mode == "lingdang":
		finish_gauge = float(a.get("atb", 0.0))
	_finish_actor(finish_gauge)

func _can_pass_energy(actor: Dictionary) -> bool:
	if int(actor.get("stamina", 0)) < 20 or int(actor.get("mp", 0)) < 1000:
		return false
	for u in units:
		if is_same(actor, u) or not u.get("alive", false) or u.team != actor.team:
			continue
		var offset: Vector2i = u.cell - actor.cell
		if absi(offset.x) + absi(offset.y) <= 5:
			return true
	return false

func _tgrts_base() -> Dictionary:
	var b: Dictionary = _event_base().duplicate()
	if Game != null and Game.event_ctx != null:
		if int(Game.event_ctx.cc_vars.get("NetBattle", 0)) == 1:
			b["NetBattle"] = 1
			b["BossRush"] = int(Game.event_ctx.cc_vars.get("BossRush",b.get("BossRush",0)))
		b["人物625声望"] = int(Game.event_ctx.attrib(625, "声望"))
		b["人物646声望"] = int(Game.event_ctx.attrib(646, "声望"))
	else:
		if not b.has("人物625声望"):
			b["人物625声望"] = 0
		if not b.has("人物646声望"):
			b["人物646声望"] = 0
	if not b.has("NetBattle"):
		b["NetBattle"] = 0
	return b

func _battle_gold() -> int:
	if Game == null or Game.event_ctx == null:
		return 0
	return int(Game.event_ctx.gold)

func _battle_spend_gold(amount: int) -> bool:
	if Game == null or Game.event_ctx == null:
		return false
	var ctx = Game.event_ctx
	if int(ctx.gold) < amount:
		return false
	var new_gold: int = int(ctx.gold) - amount
	var slot: int = int(ctx.bag_slot_of(174))
	if slot > 0:
		ctx.set_bag_at(slot, 174, new_gold)
	ctx.gold = new_gold
	return true

func _battle_popup() -> PopupMenu:
	var popup := PopupMenu.new()
	if MobileUI.active:
		popup.add_theme_font_size_override("font_size", MobileUI.size_for(28, 22))
		popup.add_theme_constant_override("v_separation", MobileUI.size_for(26, 21))
		popup.add_theme_color_override("font_disabled_color", Color("#a6a6a6"))
	return popup

func _open_badao_menu() -> void:
	if _badao_menu == null:
		_badao_menu = _battle_popup()
		add_child(_badao_menu)
		_badao_menu.add_item("阴性", 0)
		_badao_menu.add_item("阳性", 1)
		_badao_menu.id_pressed.connect(_on_badao_menu_id)
	_badao_menu.popup_centered()

func _on_badao_menu_id(id: int) -> void:
	_execute_tgrts_badao(id)

## 26 霸道（src: 146729-146760）：选阴/阳改内力性质，300 时序后转调和，再 50 时序恢复特色指令。
func _execute_tgrts_badao(choice: int) -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	if not Rules.apply_badao(a, 1 if choice == 1 else 0).ok: return
	_play_tgrts_eft("badao", a.cell, [], true)
	_spawn_popup(a.cell, "真气压制·%s" % ("阳" if choice == 1 else "阴"), Color(0.86, 0.86, 1.0), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【霸道】：内力性质转为%s（300 时序后冲突 50 时序）" % [
			a.name, "阳性" if choice == 1 else "阴性"]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 106 金到（src: 144755-144789）：花 1000 两，本场战斗金刀威力提升。
func _execute_tgrts_jindao() -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	if a.has("jdwd"):
		if _status_label != null:
			_status_label.text = "%s 本场战斗已施展金到" % a.name
		return
	if not _battle_spend_gold(1000):
		if _status_label != null:
			_status_label.text = "%s 银两不足 1000 两，无法施展金到" % a.name
		return
	a["jdwd"] = 1
	_play_tgrts_eft("jindao", a.cell, [], true)
	_spawn_popup(a.cell, "金到·财可通神", Color(0.98, 0.84, 0.42), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 花费 1000 两施展【金到】：金刀威力提升（本场有效）" % a.name
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 155 移形 / 156 换位（src: 143451-143557 / 146221-146240）：与黑白无常换位，
## 伙伴集气置 1001 立即行动，其余 >990 钳到 990；双方 YXHW=30；自身行动后集气 +500。
func _execute_tgrts_wuchang(mode: String) -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	if int(a.get("stamina", 0)) <= 10 or int(a.get("mp", 0)) <= 700:
		if _status_label != null:
			_status_label.text = "%s 条件不足（%s需体力>10、内力>700）" % [
				a.name, "移形" if mode == "yixing" else "换位"]
		return
	var my_pid: int = int(a.get("person_id", -1))
	var partner_id: int = 156 if Rules.match_id(my_pid, 155, _event_base()) else 155
	var partner: Dictionary = {}
	var ac: Vector2i = a.cell
	for u in units:
		if u == a or not bool(u.get("alive", false)):
			continue
		if String(u.get("team", "")) != String(a.get("team", "")):
			continue
		if not Rules.match_id(int(u.get("person_id", -1)), partner_id, _event_base()) or int(u.get("zlxd", 0)) == 1:
			continue
		var uc: Vector2i = u.cell
		if absi(uc.x - ac.x) + absi(uc.y - ac.y) <= 15:
			partner = u
			break
	if partner.is_empty():
		if _status_label != null:
			_status_label.text = "%s 未找到 15 格内的%s" % [
				a.name, "黑无常" if partner_id == 156 else "白无常"]
		return
	var old_cell: Vector2i = a.cell
	a["cell"] = partner.cell
	partner["cell"] = old_cell
	a["dir"] = _calc_towards(old_cell, a.cell)
	partner["dir"] = _calc_towards(partner.cell, old_cell)
	a["yxhw"] = 30
	partner["yxhw"] = 30
	a["zlxd"] = 1
	partner["zlxd"] = 1
	for u in units:
		if u == partner or u == a or not bool(u.get("alive", false)):
			continue
		if float(u.get("atb", 0.0)) > 990.0:
			u["atb"] = 990.0
	partner["atb"] = 1001.0
	a["stamina"] = clampi(int(a.get("stamina", 0)) - 10, 0, 100)
	a["mp"] = clampi(int(a.get("mp", 0)) - 200, 0, int(a.get("mp_max", 0)))
	_play_tgrts_eft(mode, a.cell, [partner.cell], true)
	_spawn_popup(partner.cell, "移形换位", Color(0.76, 0.78, 1.0), 0, 22)
	_spawn_popup(a.cell, "移形换位", Color(0.76, 0.78, 1.0), 1, 22)
	if _status_label != null:
		_status_label.text = "%s 施展【%s】与 %s 互换位置（双方闪避提升 30 时序，%s 立即行动）" % [
			a.name, "移形" if mode == "yixing" else "换位", String(partner.get("name", "")),
			String(partner.get("name", ""))]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(500.0)

## 117 长春（src: 145007-145098）：三维×0.7，Buff_HTFL 6 次交替后觉醒。
## Round 85：基础/扩展特色指令二选一菜单（同寿 / 号令）
func _open_tgrts_pick_menu(base_cmd: Dictionary, alt_cmd: Dictionary) -> void:
	if _tgrts_pick_menu == null:
		_tgrts_pick_menu = _battle_popup()
		add_child(_tgrts_pick_menu)
		_tgrts_pick_menu.id_pressed.connect(_on_tgrts_pick_menu_id)
	_tgrts_pick_menu.clear()
	_tgrts_pick_menu.title = "特色指令"
	_tgrts_pick_menu.add_item(String(base_cmd.get("name", "")), 0)
	_tgrts_pick_menu.add_item(String(alt_cmd.get("name", "")), 1)
	_tgrts_pick_menu.popup_centered()

func _on_tgrts_pick_menu_id(id: int) -> void:
	if _actor.is_empty():
		return
	_replay_record_event("tgrts_pick", {"pid": int(_actor.get("person_id", -1)), "alt": id == 1})
	_actor["tgrts_pick_alt"] = id == 1
	_do_tgrts()

## Round 85：号令天下（ID625 特色指令；src: 120241-120680）：150 时序内 8 格内友方集气×1.2/伤害×1.1，
## 8 格内敌方集气×0.8/伤害×0.9；不消耗回合（行动后立即再动）
func _execute_tgrts_haoling() -> void:
	if _actor.is_empty():
		return
	var res: Dictionary = Rules.apply_haoling(_actor, units, _event_base())
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法号令：%s" % [_actor.name, String(res.get("reason", ""))]
		return
	_actor["xdhq2"] = true
	var hl_cells: Array[Vector2i] = []
	_spawn_popup(_actor.cell, "号令天下 莫敢不从", Color(0.98, 0.84, 0.36), 2, 24)
	for u_hl in units:
		if not (u_hl is Dictionary) or not bool((u_hl as Dictionary).get("alive", false)):
			continue
		var ud_hl: Dictionary = u_hl
		if int(ud_hl.get("hltx_wf", 0)) > 0:
			if not is_same(ud_hl, _actor):
				hl_cells.append(ud_hl.cell)
			_spawn_popup(ud_hl.cell, "号令·同仇", Color(0.98, 0.84, 0.36), 1, 18)
		elif int(ud_hl.get("hltx_df", 0)) > 0:
			hl_cells.append(ud_hl.cell)
			_spawn_popup(ud_hl.cell, "号令·震慑", Color(0.74, 0.74, 0.86), 1, 18)
		_recalc_unit_speed(ud_hl)
	_play_tgrts_eft("haoling", _actor.cell, hl_cells, false)
	if _status_label != null:
		_status_label.text = "%s 号令天下：友方 %d 人士气大振、敌方 %d 人被震慑（150 时序，不消耗回合）" % [
			_actor.name, int(res.get("ally", 0)), int(res.get("enemy", 0))]

func _execute_tgrts_changchun() -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var res: Dictionary = Rules.tgrts_changchun(a, _event_base())
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展长春：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	_play_tgrts_eft("changchun", a.cell, [], true)
	_spawn_popup(a.cell, "长春·返老还童", Color(0.74, 0.92, 0.72), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【长春】：三维×0.7，蓄力 6 次后觉醒" % a.name
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 681 真心（src: 142608-142758）：主角异常转移给施术者，目标获真心加护，自身虚弱100时序。
func _execute_tgrts_zhenxin() -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var base: Dictionary = _tgrts_base()
	var chk: Dictionary = Rules.zhenxin_check(a, base)
	if not bool(chk.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展真心：%s" % [a.name, String(chk.get("reason", "未满足发动条件"))]
		return
	var tpid: int = int(chk.get("target_pid", -1))
	var tgt: Dictionary = {}
	for u in units:
		if bool(u.get("alive", false)) and int(u.get("person_id", -1)) == tpid:
			tgt = u
			break
	if tgt.is_empty():
		if _status_label != null:
			_status_label.text = "%s 无法施展真心：没有可守护的目标" % a.name
		return
	Rules.apply_zhenxin(a, tgt, base)
	_play_tgrts_eft("zhenxin", a.cell, [tgt.cell], true)
	_spawn_popup(a.cell, "温柔真心", Color(0.94, 0.66, 0.82), 0, 22)
	_spawn_popup(tgt.cell, "真心加护", Color(0.84, 0.86, 1.0), 1, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【真心】：%s 获得真心加护（70时序），自身虚弱100时序" % [
			a.name, String(tgt.get("name", ""))]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 590 共赴（src: 142765-142916）：自身与主角共赴状态100时序，到期满毒满内伤并减半生命。
func _execute_tgrts_gongfu() -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var base: Dictionary = _tgrts_base()
	var chk: Dictionary = Rules.gongfu_check(a, base)
	if not bool(chk.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展共赴：%s" % [a.name, String(chk.get("reason", "未满足发动条件"))]
		return
	var tpid: int = int(chk.get("target_pid", -1))
	var tgt: Dictionary = {}
	for u in units:
		if bool(u.get("alive", false)) and int(u.get("person_id", -1)) == tpid:
			tgt = u
			break
	if tgt.is_empty():
		if _status_label != null:
			_status_label.text = "%s 无法施展共赴：没有可共赴的目标" % a.name
		return
	Rules.apply_gongfu(a, tgt, base)
	_play_tgrts_eft("gongfu", a.cell, [tgt.cell], true)
	_spawn_popup(a.cell, "共赴患难", Color(0.96, 0.66, 0.56), 0, 22)
	_spawn_popup(tgt.cell, "共赴患难", Color(0.96, 0.78, 0.68), 1, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【共赴】：与 %s 共赴患难 100 时序" % [
			a.name, String(tgt.get("name", ""))]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 588 石灰（src: 144791-144875）：9×9 内其他单位盲目70/中毒100/灼烧50；
## 实战>=500 时序自身 HP=1、中毒100、灼烧50、品德-5；否则自身倒地。
func _execute_tgrts_shihui() -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	if int(a.get("stamina", 0)) < 50 or _turn_ticks < 100 or _wxb_lime:
		if _status_label != null:
			_status_label.text = "%s 无法施展石灰（需体力≥50、实战100时序后且本场未使用）" % a.name
		return
	_wxb_lime = true
	var res: Dictionary = Rules.apply_shihui(a, units, _turn_ticks)
	var hits_v: Variant = res.get("hits", [])
	if hits_v is Array:
		for hv in (hits_v as Array):
			if hv is Dictionary:
				_spawn_popup((hv as Dictionary).cell, "石灰·盲目70", Color(0.86, 0.86, 0.78), 1, 18)
	_play_tgrts_eft("shihui", a.cell, [], true)
	_spawn_popup(a.cell, "石灰", Color(0.90, 0.90, 0.84), 0, 22)
	if bool(res.get("survived", false)):
		if Game != null and Game.event_ctx != null:
			Game.event_ctx.set_attrib(0, "品德", Game.event_ctx.attrib(0, "品德") - 5)
		if _status_label != null:
			_status_label.text = "%s 施展【石灰】：HP=1、中毒100、灼烧50（品德 -5）" % a.name
	else:
		a["alive"] = false
		if _status_label != null:
			_status_label.text = "%s 施展【石灰】后倒地（实战未满 500 时序）" % a.name
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 556 法术（src: 141304-141440 / 144049-144408 / 145966-146095）：定身法/安身法/聚形散气。
func _open_fashu_menu() -> void:
	if _actor.is_empty():
		return
	if _actor.has("fashu_choice_override"):
		_execute_tgrts_fashu(clampi(int(_actor.get("fashu_choice_override", 1)), 1, 3))
		return
	var opts: Array = Rules.fashu_options(_actor)
	if opts.is_empty():
		if _status_label != null:
			_status_label.text = "%s 尚未参悟法术" % _actor.name
		return
	if _fashu_menu == null:
		_fashu_menu = _battle_popup()
		add_child(_fashu_menu)
		_fashu_menu.id_pressed.connect(_on_fashu_menu_id)
	_fashu_menu.clear()
	for ov in opts:
		if ov is Dictionary:
			_fashu_menu.add_item(String((ov as Dictionary).get("label", "法术")), int((ov as Dictionary).get("index", 1)))
	_fashu_menu.popup_centered()

func _on_fashu_menu_id(id: int) -> void:
	_execute_tgrts_fashu(id)

func _execute_tgrts_fashu(zlnum: int) -> void:
	if _actor.is_empty():
		return
	if zlnum == 1:
		var chk: Dictionary = Rules.fashu_dingshen_check(_actor, units, _tgrts_base())
		if not bool(chk.get("ok", false)):
			if _status_label != null:
				_status_label.text = "%s 无法施展定身法：%s" % [_actor.name, String(chk.get("reason", "未满足发动条件"))]
			return
		var cands: Array = chk.get("candidates", [])
		if _actor.has("fashu_target_pid_override"):
			var want_pid: int = int(_actor.get("fashu_target_pid_override", -1))
			for cv in cands:
				if cv is Dictionary and int((cv as Dictionary).get("person_id", -1)) == want_pid:
					_execute_tgrts_dingshen_target(cv as Dictionary)
					return
		_fashu_targets = cands
		if _fashu_target_menu == null:
			_fashu_target_menu = _battle_popup()
			add_child(_fashu_target_menu)
			_fashu_target_menu.id_pressed.connect(_on_fashu_target_id)
		_fashu_target_menu.clear()
		for i in cands.size():
			_fashu_target_menu.add_item(String((cands[i] as Dictionary).get("name", "敌人")), i)
		_fashu_target_menu.popup_centered()
	elif zlnum == 2:
		var a2: Dictionary = _actor
		var res2: Dictionary = Rules.apply_anshen(a2, _tgrts_base())
		if not bool(res2.get("ok", false)):
			if _status_label != null:
				_status_label.text = "%s 无法施展安身法：%s" % [a2.name, String(res2.get("reason", "未满足发动条件"))]
			return
		var asfw_v: Variant = res2.get("asfw", {})
		if asfw_v is Dictionary:
			var asfw_d: Dictionary = asfw_v as Dictionary
			for ck in asfw_d.keys():
				if ck is Vector2i and _in_war_bounds(ck as Vector2i):
					_war_map_asfw[ck as Vector2i] = int(asfw_d[ck])
		_sync_map_gates()
		_play_tgrts_eft("anshen", a2.cell, [], true)
		_spawn_popup(a2.cell, "安身法", Color(0.62, 0.84, 1.0), 0, 22)
		if _status_label != null:
			_status_label.text = "%s 施展【安身法】：领域半径 %d（%d 时序，冷却 200）" % [
				a2.name, int(res2.get("radius", 6)), int(a2.get("asfsx", 0))]
		_mode = "idle"
		_clear_command_state()
		_move_cells.clear()
		_attack_cells.clear()
		_aoe_cells.clear()
		_close_menu()
		_close_tactics_menu()
		_finish_actor(float(res2.get("finish_gauge", 500.0)))
	elif zlnum == 3:
		var chk3: Dictionary = Rules.fashu_juxing_check(_actor, units, _tgrts_base())
		if not bool(chk3.get("ok", false)):
			if _status_label != null:
				_status_label.text = "%s 无法施展聚形散气：%s" % [_actor.name, String(chk3.get("reason", "未满足发动条件"))]
			return
		_mode = "tgrts_juxing_cell"
		_range_cells = _compute_tgrts_dest_range(_actor, int(chk3.get("range", 6)))
		_command_cells = _range_cells.duplicate()
		_close_menu()
		_close_item_menu()
		_close_tactics_menu()
		_close_yungong_menu()
		_close_skill_menu()
		_move_cells.clear()
		_attack_cells.clear()
		_aoe_cells.clear()
		if _status_label != null:
			_status_label.text = "请选择聚形散气位置（%d 步内空位）" % int(chk3.get("range", 6))

func _on_fashu_target_id(id: int) -> void:
	if id < 0 or id >= _fashu_targets.size():
		return
	_execute_tgrts_dingshen_target(_fashu_targets[id])

func _execute_tgrts_dingshen_target(target: Dictionary) -> void:
	if _actor.is_empty() or target.is_empty():
		return
	var a: Dictionary = _actor
	var res: Dictionary = Rules.apply_dingshen(a, target, units, _tgrts_base())
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展定身法：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	var targets_v: Variant = res.get("targets", [])
	var ds_cells: Array[Vector2i] = []
	if targets_v is Array:
		for tv in (targets_v as Array):
			if tv is Dictionary:
				var dsc: Vector2i = (tv as Dictionary).get("cell", a.cell)
				ds_cells.append(dsc)
				_spawn_popup(dsc, "定身", Color(0.94, 0.86, 0.40), 1, 20)
	_play_tgrts_eft("dingshen", a.cell, ds_cells, true)
	_spawn_popup(a.cell, "定身法", Color(0.94, 0.86, 0.40), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展【定身法】：封穴 +%d（上限50）、怒气 -20、冷却 %d" % [
			a.name, int(res.get("amount", 0)), int(a.get("dsf", 0))]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(float(res.get("finish_gauge", 0.0)))

func _execute_tgrts_juxing_spawn(cell: Vector2i) -> bool:
	if _actor.is_empty():
		return false
	var a: Dictionary = _actor
	var res: Dictionary = Rules.fashu_juxing_build(a, _tgrts_base())
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展聚形散气：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return false
	var cp_v: Variant = res.get("clone_props", {})
	var cp: Dictionary = cp_v if cp_v is Dictionary else {}
	var origin: Vector2i = a.get("cell", Vector2i.ZERO)
	var pu: Dictionary = _build_unit("615", cp, "ally", cell)
	pu["person_id"] = 615
	pu["name"] = "假身"
	pu["team"] = "ally"
	pu["is_party"] = false
	pu["auto_ai"] = true
	pu["alive"] = true
	pu["cell"] = cell
	pu["atb"] = 500.0
	var c_hp: int = maxi(1, int(cp.get("生命", 1)))
	var c_mp: int = maxi(0, int(cp.get("内力", 0)))
	pu["max_hp"] = c_hp
	pu["hp"] = c_hp
	pu["mp_max"] = c_mp
	pu["mp"] = c_mp
	pu["atk"] = int(cp.get("攻击力", pu.get("atk", 0)))
	pu["def"] = int(cp.get("防御力", pu.get("def", 0)))
	pu["agi"] = int(cp.get("轻功", pu.get("agi", 0)))
	pu["jxjs"] = int(res.get("jxjs", 0))
	pu["jx_owner_pid"] = int(a.get("person_id", -1))
	if bool(res.get("swap", false)):
		pu["cell"] = origin
		a["cell"] = cell
		a["dir"] = _calc_towards(a.cell, pu.cell)
		pu["dir"] = _calc_towards(pu.cell, a.cell)
	else:
		var foe_cell: Vector2i = cell
		var found_foe: bool = false
		for fv in units:
			if fv is Dictionary and bool((fv as Dictionary).get("alive", false)) \
					and String((fv as Dictionary).get("team", "")) != "ally":
				foe_cell = (fv as Dictionary).get("cell", cell)
				found_foe = true
				break
		if found_foe:
			pu["dir"] = _calc_towards(cell, foe_cell)
	units.append(pu)
	_sync_map_gates()
	_play_tgrts_eft("juxing", a.cell, [pu.cell], true)
	_spawn_popup(cell, "聚形散气", Color(0.74, 0.68, 0.98), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展【聚形散气】：假身现身（持续 %d 时序，冷却 200）" % [
			a.name, int(pu.get("jxjs", 0))]
	return true

# 156603–156695、158889–158945。先选黄药师，其次黄蓉，开战前只问一次。
func _opening_dunjia_owner() -> Dictionary:
	var base := _event_base()
	if int(base.get("NetBattle",0)) == 1: return {}
	for pid in [57,56]:
		for u in units:
			if u.team == "ally" and bool(u.get("alive", false)) and Rules.match_id(Rules._unit_pid(u), pid, base):
				return u
	return {}

func _offer_opening_dunjia() -> void:
	_dunjia_offered = true
	if not _embedded or bool(_request.get("replay_playback", false)) or DisplayServer.get_name()=="headless":
		return
	var owner := _opening_dunjia_owner()
	if owner.is_empty(): return
	var dialog := ConfirmationDialog.new()
	_dunjia_dialog = dialog
	dialog.title = "%s · 奇门遁甲" % owner.name
	dialog.dialog_text = "是否在开战前布下奇门遁甲？本次不消耗体力和内力。"
	dialog.ok_button_text = "布阵"
	dialog.cancel_button_text = "跳过"
	dialog.confirmed.connect(_finish_opening_dunjia.bind(true))
	dialog.canceled.connect(_finish_opening_dunjia.bind(false))
	dialog.close_requested.connect(_finish_opening_dunjia.bind(false))
	add_child(dialog)
	dialog.popup_centered(Vector2i(490, 170))

func _finish_opening_dunjia(accept: bool) -> void:
	if not is_instance_valid(_dunjia_dialog): return
	_dunjia_dialog.queue_free()
	_dunjia_dialog = null
	if not accept: return
	var owner := _opening_dunjia_owner()
	if owner.is_empty(): return
	var res := Rules.tgrts_dunjia(owner, _event_base(), {"opening":true})
	if res.ok:
		_war_map_gates = res.gates
		_sync_map_gates()
		_play_tgrts_eft("dunjia", owner.cell, [], false)
		_spawn_popup(owner.cell, "奇门遁甲", Color(0.88, 0.80, 0.54), 0, 22)
		queue_redraw()

## 56/57 奇门遁甲（src: 144409-144515 / 145818-145950）：清空旧门并随机布下新门。
func _execute_tgrts_dunjia() -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var res: Dictionary = Rules.tgrts_dunjia(a, _tgrts_base(), {})
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展奇门遁甲：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	_war_map_gates = (res.get("gates", {}) as Dictionary).duplicate(true)
	_sync_map_gates()
	var is57: bool = int(res.get("range", 6)) == 8
	_play_tgrts_eft("dunjia", a.cell, [], true)
	_spawn_popup(a.cell, "奇门遁甲", Color(0.88, 0.80, 0.54), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【奇门遁甲】：布下 %s 奇阵（体力 -10，内力 -500）" % [
			a.name, "17×17" if is57 else "13×13"]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

func _sync_map_gates() -> void:
	for uv in units:
		if not (uv is Dictionary):
			continue
		var ud: Dictionary = uv as Dictionary
		var c: Vector2i = ud.get("cell", Vector2i.ZERO)
		ud["djwz"] = int(_war_map_gates.get(c, 0))
		ud["asfw"] = int(_war_map_asfw.get(c, 0))

func _battle_item_present(tid: int) -> bool:
	if Game != null and Game.event_ctx != null and Game.event_ctx.has_item(tid):
		return true
	for entry in _battle_inventory:
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("id", "")) == str(tid) \
				and int(entry.get("count", 0)) > 0:
			return true
	return false

func _battle_remove_item(tid: int) -> bool:
	var done: bool = false
	if Game != null and Game.event_ctx != null:
		var slot: int = int(Game.event_ctx.bag_slot_of(tid))
		if slot > 0 and int(Game.event_ctx.bag_count_at(slot)) > 0:
			var cnt: int = int(Game.event_ctx.bag_count_at(slot)) - 1
			if cnt <= 0:
				Game.event_ctx.set_bag_at(slot, -1, 0)
			else:
				Game.event_ctx.set_bag_at(slot, tid, cnt)
			done = true
	if not done:
		for entry in _battle_inventory:
			if typeof(entry) == TYPE_DICTIONARY and str(entry.get("id", "")) == str(tid) \
					and int(entry.get("count", 0)) > 0:
				entry["count"] = int(entry.get("count", 0)) - 1
				done = true
				break
	return done

## 原版 instruct_32 的战斗内奖励及消耗同步到事件背包和战斗快照。
func _change_battle_bag(tid: int, delta: int) -> bool:
	if Game == null or Game.event_ctx == null:
		if delta < 0:
			return _battle_remove_item(tid)
		_battle_gain_item(tid, delta)
		return true
	var ctx := Game.event_ctx
	var slot := ctx.bag_slot_of(tid)
	if delta < 0 and (slot <= 0 or ctx.bag_count_at(slot) < -delta):
		return false
	var interpreter: RefCounted = load("res://scripts/events/event_interpreter.gd").new()
	var result: Dictionary = interpreter.call_op(32, [tid, delta], ctx)
	if not bool(result.get("ok", false)):
		return false
	slot = ctx.bag_slot_of(tid)
	var cnt := ctx.bag_count_at(slot) if slot > 0 else 0
	for entry in _battle_inventory:
		if str(entry.get("id", "")) == str(tid):
			entry["count"] = cnt
			return true
	if cnt > 0:
		_battle_inventory.append({"id":str(tid), "count":cnt})
	return true

## 110700–110731、58349–58352：在队阎基击退非队内敌人，非特殊无损战，累计36..50两。
func _collect_yanji_silver(actor: Dictionary, target: Dictionary) -> void:
	if not _match_id(int(actor.get("person_id", -1)), 4) or not bool(actor.get("is_party", false)):
		return
	if actor.get("team", "") == target.get("team", "") or bool(target.get("is_party", false)) or int(target.get("hp", 1)) > 0:
		return
	if _battle_war_id >= 1000 or _battle_war_id in [17, 67, 79, 82, 131, 226, 219, 220, 128, 289]:
		return
	var roll := int(actor.get("yanji_silver_roll_override", 0))
	if roll < 1 or roll > 15:
		roll = randi_range(1, 15)
	_yanji_silver_pending += 35 + roll

## 160640–160647、162037–162044：行动结尾发放；战斗提前结束也结清一次。
func _flush_yanji_silver() -> void:
	if _yanji_silver_pending <= 0:
		return
	if _change_battle_bag(174, _yanji_silver_pending):
		if not _actor.is_empty():
			_spawn_popup(_actor.get("cell", Vector2i.ZERO), "获得%d两" % _yanji_silver_pending, Color(0.95, 0.82, 0.36), 2, 22)
		_yanji_silver_pending = 0

func _firearm_available(u: Dictionary) -> bool:
	return Rules.can_use_skill_as_attack(int(u.get("person_id", -1)), int(u.get("skill_slot", 0)), 168, u.get("skill_dict", {}), _event_base(), u)

## 160403–160420：人物81行动结束时 40% 概率获得食材10，单场首次成功才消耗 WAR.ZJZ。
func _finish_food_award(u: Dictionary) -> void:
	if _war_food_found or not _match_id(int(u.get("person_id", -1)), 81):
		return
	var roll := int(u.get("food_roll100_override", 0))
	if roll < 1 or roll > 100:
		roll = randi_range(1, 100)
	if roll <= 60:
		return
	_war_food_found = true
	if _change_battle_bag(210, 10):
		_spawn_popup(u.cell, "获得食材×10", Color(0.98, 0.78, 0.36), 2, 22)

## 680 饮酒（src: 146401-146590）：选酒消耗一瓶，叠 HJ* 酒效并判定 DZMD；HJCS 交替免行动/耗行动。
func _open_yinjiu_menu() -> void:
	if _actor.is_empty():
		return
	var any_wine: bool = false
	for wid in [22, 23, 24, 25, 223]:
		if _battle_item_present(int(wid)):
			any_wine = true
			break
	if not any_wine:
		if _status_label != null:
			_status_label.text = "没有可饮用的酒"
		return
	if _actor.has("wine_choice_override"):
		_execute_tgrts_yinjiu(clampi(int(_actor.get("wine_choice_override", 1)), 1, 5))
		return
	if _yinjiu_menu == null:
		_yinjiu_menu = _battle_popup()
		add_child(_yinjiu_menu)
		_yinjiu_menu.id_pressed.connect(_on_yinjiu_menu_id)
	_yinjiu_menu.clear()
	var names: Array = ["梨花酒", "玉露酒", "即墨老酒", "五宝花蜜酒", "玄冰碧火酒"]
	for i in range(5):
		var idx: int = i + 1
		var wid: int = Rules.yinjiu_wine_id(idx)
		_yinjiu_menu.add_item(names[i], idx)
		if not _battle_item_present(wid):
			_yinjiu_menu.set_item_disabled(i, true)
	_yinjiu_menu.popup_centered()

func _on_yinjiu_menu_id(id: int) -> void:
	_execute_tgrts_yinjiu(id)

func _execute_tgrts_yinjiu(index: int) -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var wid: int = Rules.yinjiu_wine_id(index)
	if wid < 0:
		return
	if not _battle_item_present(wid):
		if _status_label != null:
			_status_label.text = "没有这坛酒"
		return
	var res: Dictionary = Rules.apply_yinjiu(a, index, {"base": _event_base(), "units": units})
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法饮酒：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	_battle_remove_item(wid)
	if wid == 223:
		_recalc_unit_speed(a)
	var names: Array = ["", "梨花酒", "玉露酒", "即墨老酒", "五宝花蜜酒", "玄冰碧火酒"]
	var step: Dictionary = Rules.yinjiu_cs_step(_yinjiu_hjcs)
	_yinjiu_hjcs = int(step.get("next_cs", 0))
	var consume_action: bool = bool(step.get("consume_action", false))
	_play_tgrts_eft("yinjiu", a.cell, [], consume_action)
	_spawn_popup(a.cell, "对酒当歌·%s" % String(names[index]), Color(0.96, 0.78, 0.46), 0, 22)
	if bool(res.get("dzmd", false)):
		_spawn_popup(a.cell, "醉仙望月", Color(0.98, 0.88, 0.56), 1, 20)
	if _status_label != null:
		_status_label.text = "%s 饮下【%s】：酒效累积%s" % [
			a.name, String(names[index]), "（醉仙望月已触发）" if bool(res.get("dzmd", false)) else ""]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	if consume_action:
		_finish_actor(0.0)
	else:
		_open_menu()

## 87 回眸（src: 144876-144934）：无消耗自由行动；切换个人觉醒 0↔1。
func _execute_tgrts_huimou() -> void:
	if _actor.is_empty():
		return
	if _actor.has("huimou_choice_override"):
		_apply_tgrts_huimou(int(_actor.get("huimou_choice_override", 1)))
		return
	_open_huimou_menu()

func _open_huimou_menu() -> void:
	if _huimou_menu == null:
		_huimou_menu = _battle_popup()
		add_child(_huimou_menu)
		_huimou_menu.id_pressed.connect(_on_huimou_menu_id)
	_huimou_menu.clear()
	var cur: int = int(Rules.unit_awakening(_actor))
	_huimou_menu.add_item("开启" if cur == 1 else "关闭", 0)
	_huimou_menu.add_item("取消", 1)
	_huimou_menu.popup_centered()

func _on_huimou_menu_id(id: int) -> void:
	if id == 0:
		_apply_tgrts_huimou(1)

func _apply_tgrts_huimou(choice: int) -> void:
	if choice != 1 or _actor.is_empty():
		return
	var a: Dictionary = _actor
	var res: Dictionary = Rules.toggle_huimou(a)
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展回眸：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	var nv: int = int(res.get("awakening", 0))
	# 原版145658–145671直接写人物表，下一战沿用此开关。
	if Game != null and Game.event_ctx != null and _embedded:
		Game.event_ctx.set_attrib(int(a.get("person_id", -1)), "个人觉醒", nv)
	_play_tgrts_eft("huimou", a.cell, [], false)
	_spawn_popup(a.cell, "闭月羞花" if nv == 1 else "贵妃回眸", Color(0.74, 0.56, 0.96), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【回眸】：当前状态 %s（自由行动）" % [
			a.name, "开启" if nv == 0 else "关闭"]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_open_menu()

## 104 易容（src: 143644-143760）：选 5 格内同阵营目标，随机取存活敌人外貌替换；
## 目标获得 Buff_AZYR=90，施术者个人觉醒 +1；耗体力 29（主角 19）。
func _open_yirong_menu() -> void:
	if _actor.is_empty():
		return
	var chk: Dictionary = Rules.yirong_check(_actor, _tgrts_base())
	if not bool(chk.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展易容：%s" % [_actor.name, String(chk.get("reason", "未满足发动条件"))]
		return
	var cands: Array = []
	var acell: Vector2i = _actor.get("cell", Vector2i.ZERO)
	var ateam: String = String(_actor.get("team", ""))
	for u in units:
		if not (u is Dictionary):
			continue
		var ud: Dictionary = u as Dictionary
		if not bool(ud.get("alive", false)) or String(ud.get("team", "")) != ateam:
			continue
		var c: Vector2i = ud.get("cell", Vector2i.ZERO)
		if absi(c.x - acell.x) + absi(c.y - acell.y) <= 5:
			cands.append(ud)
	if cands.is_empty():
		if _status_label != null:
			_status_label.text = "%s 周围 5 格内没有可易容的同伴" % _actor.name
		return
	_yirong_items = cands
	if _yirong_menu == null:
		_yirong_menu = _battle_popup()
		add_child(_yirong_menu)
		_yirong_menu.id_pressed.connect(_on_yirong_menu_id)
	_yirong_menu.clear()
	for i in cands.size():
		_yirong_menu.add_item(String((cands[i] as Dictionary).get("name", "同伴")), i)
	_yirong_menu.popup_centered()

func _on_yirong_menu_id(id: int) -> void:
	if id < 0 or id >= _yirong_items.size():
		return
	_execute_tgrts_yirong(_yirong_items[id])

func _execute_tgrts_yirong(target: Dictionary) -> void:
	if _actor.is_empty() or target.is_empty():
		return
	var a: Dictionary = _actor
	var enemies: Array = []
	for u in units:
		if u is Dictionary and bool((u as Dictionary).get("alive", false)) \
				and String((u as Dictionary).get("team", "")) != String(a.get("team", "")):
			enemies.append(u)
	var enemy_props: Dictionary = {}
	var ev: Dictionary = {}
	if not enemies.is_empty():
		ev = enemies[randi() % enemies.size()]
		var erp_v: Variant = ev.get("raw_props", null)
		if erp_v is Dictionary:
			enemy_props = erp_v as Dictionary
	var res: Dictionary = Rules.apply_yirong(a, target, enemy_props, _tgrts_base(), ev)
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展易容：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	_play_tgrts_eft("yirong", a.cell, [target.get("cell", a.cell)], true)
	_spawn_popup(a.cell, "无双妙手", Color(0.76, 0.86, 1.0), 0, 22)
	_spawn_popup(target.get("cell", a.cell), "易容", Color(0.86, 0.78, 1.0), 1, 20)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【易容】：%s 获得易容（%d 时序，体力 -%d）" % [
			a.name, String(target.get("name", "同伴")), 90, int(res.get("cost", 29))]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 649 御兽（src: 145168-145458）：专用1 JSON 保存宠物列表；捕捉 8 格内性别3敌人，
## 或带宠物在 6 步内空位出场（消耗 1 次，归零移除）。
func _open_yushou_menu() -> void:
	if _actor.is_empty():
		return
	if int(_actor.get("stamina", 0)) <= 10 or int(_actor.get("mp", 0)) <= 500:
		if _status_label != null:
			_status_label.text = "%s 条件不足（御兽需体力>10、内力>500）" % _actor.name
		return
	var pets: Array = Rules.pet_list_of(_actor)
	var choices: Array = []
	if pets.is_empty():
		choices = [{"label": "确定捕捉", "action": "capture"}]
	elif pets.size() < 3:
		choices = [{"label": "捕捉", "action": "capture"}, {"label": "御兽", "action": "summon"}]
	else:
		choices = [{"label": "放生", "action": "release"}, {"label": "御兽", "action": "summon"}]
	_open_yushou_popup("main", choices)

func _open_yushou_popup(mode: String, items: Array) -> void:
	_yushou_mode = mode
	_yushou_items = items
	if _yushou_menu == null:
		_yushou_menu = _battle_popup()
		add_child(_yushou_menu)
		_yushou_menu.id_pressed.connect(_on_yushou_menu_id)
	_yushou_menu.clear()
	for i in items.size():
		_yushou_menu.add_item(String((items[i] as Dictionary).get("label", "")), i)
	_yushou_menu.popup_centered()

func _on_yushou_menu_id(id: int) -> void:
	if _actor.is_empty() or id < 0 or id >= _yushou_items.size():
		return
	var sel: Dictionary = _yushou_items[id]
	if _yushou_mode == "main":
		var act: String = String(sel.get("action", ""))
		if act == "capture":
			var cands: Array = Rules.pet_capture_targets(_actor, units, _tgrts_base())
			if cands.is_empty():
				if _status_label != null:
					_status_label.text = "你周围没有能捕捉的宠物"
				return
			var items: Array = []
			for cu in cands:
				if cu is Dictionary:
					items.append({"label": String((cu as Dictionary).get("name", "宠物")), "target": cu})
			_open_yushou_popup("capture", items)
		elif act == "summon":
			var pets: Array = Rules.pet_list_of(_actor)
			if pets.is_empty():
				if _status_label != null:
					_status_label.text = "%s 没有可出战的宠物" % _actor.name
				return
			var items2: Array = []
			for i in pets.size():
				var p: Dictionary = pets[i]
				var pid: int = int(p.get("id", 0))
				var pname: String = ContentDB.display(ContentDB.get_role(str(pid)).get("name", "宠物#%d" % pid))
				items2.append({"label": "%s（剩余%d）" % [pname, int(p.get("count", 0))], "index": i})
			_open_yushou_popup("summon", items2)
		elif act == "release":
			var pets2: Array = Rules.pet_list_of(_actor)
			var items3: Array = []
			for i in pets2.size():
				var p2: Dictionary = pets2[i]
				var pid2: int = int(p2.get("id", 0))
				var pname2: String = ContentDB.display(ContentDB.get_role(str(pid2)).get("name", "宠物#%d" % pid2))
				items3.append({"label": "%s（剩余%d）" % [pname2, int(p2.get("count", 0))], "index": i})
			_open_yushou_popup("release", items3)
	elif _yushou_mode == "capture":
		var tv: Variant = sel.get("target", {})
		if tv is Dictionary:
			_execute_tgrts_yushou_capture(tv as Dictionary)
	elif _yushou_mode == "summon":
		_yushou_pet_index = int(sel.get("index", -1))
		_enter_tgrts_yushou_cell()
	elif _yushou_mode == "release":
		_execute_tgrts_yushou_release(int(sel.get("index", -1)))

func _enter_tgrts_yushou_cell() -> void:
	if _actor.is_empty() or _yushou_pet_index < 0:
		return
	_mode = "tgrts_yushou_cell"
	_range_cells = _compute_tgrts_dest_range(_actor, 6)
	_command_cells = _range_cells.duplicate()
	_close_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_close_skill_menu()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	if _status_label != null:
		_status_label.text = "请选择宠物出场位置（6 步内空位）"

func _execute_tgrts_yushou_capture(target: Dictionary, opts: Dictionary = {}) -> void:
	if _actor.is_empty() or target.is_empty():
		return
	var a: Dictionary = _actor
	var res: Dictionary = Rules.apply_pet_capture(a, target, opts)
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法捕捉：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	var cell_t: Vector2i = target.get("cell", a.cell)
	_play_tgrts_eft("yushou", a.cell, [cell_t], true)
	if bool(res.get("captured", false)):
		_spawn_popup(cell_t, "捕捉成功", Color(0.48, 0.92, 0.62), 0, 22)
		Rules.pet_on_death(target, units, _tgrts_base())
		Rules.sync_target_marks(units)
		if _status_label != null:
			_status_label.text = "%s 施展特色指令【御兽】：捕捉成功（体力 -10，内力 -500）" % a.name
	else:
		_spawn_popup(cell_t, "捕捉失败", Color(0.92, 0.52, 0.44), 0, 22)
		if _status_label != null:
			_status_label.text = "%s 施展特色指令【御兽】：捕捉失败（体力 -10，内力 -500）" % a.name
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

func _execute_tgrts_yushou_release(index: int) -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var res: Dictionary = Rules.pet_release(a, index)
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法放生：%s" % [a.name, String(res.get("reason", "没有该宠物"))]
		return
	var pid: int = int(res.get("pet_id", 0))
	var pname: String = ContentDB.display(ContentDB.get_role(str(pid)).get("name", "宠物#%d" % pid))
	_spawn_popup(a.cell, "放生·%s" % pname, Color(0.84, 0.84, 0.94), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 放生了 %s" % [a.name, pname]
	_mode = "idle"
	_clear_command_state()
	_close_menu()
	_close_tactics_menu()
	_open_menu()

func _execute_tgrts_yushou_spawn(cell: Vector2i) -> bool:
	if _actor.is_empty() or _yushou_pet_index < 0:
		return false
	var a: Dictionary = _actor
	var res: Dictionary = Rules.pet_begin_summon(a, _yushou_pet_index)
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法御兽：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		_yushou_pet_index = -1
		return false
	var pet_id: int = int(res.get("pet_id", 0))
	if pet_id <= 0:
		_yushou_pet_index = -1
		return false
	var role: Dictionary = ContentDB.get_role(str(pet_id))
	if role.is_empty():
		if _status_label != null:
			_status_label.text = "御兽：宠物数据缺失 #%d" % pet_id
		_yushou_pet_index = -1
		return false
	var props: Dictionary = {}
	var jy_v: Variant = role.get("jy", null)
	if jy_v is Dictionary:
		props = (jy_v as Dictionary).duplicate(true)
	if not props.has("person_id"):
		props["person_id"] = pet_id
	var pu: Dictionary = _build_unit(str(pet_id), props, "ally", cell)
	pu["team"] = "ally"
	pu["is_party"] = false
	pu["auto_ai"] = true
	pu["alive"] = true
	pu["cell"] = cell
	pu["atb"] = 500.0
	pu["pet_owner_pid"] = int(a.get("person_id", -1))
	pu["temporary_summon"] = true
	var foe_cell: Vector2i = cell
	var found_foe: bool = false
	for fv in units:
		if fv is Dictionary and bool((fv as Dictionary).get("alive", false)) \
				and String((fv as Dictionary).get("team", "")) != "ally":
			foe_cell = (fv as Dictionary).get("cell", cell)
			found_foe = true
			break
	if found_foe:
		pu["dir"] = _calc_towards(cell, foe_cell)
	units.append(pu)
	var pname: String = String(pu.get("name", "宠物"))
	_play_tgrts_eft("yushou", a.cell, [cell], true)
	_spawn_popup(cell, "御兽·%s" % pname, Color(0.96, 0.82, 0.48), 0, 22)
	if bool(res.get("depleted", false)):
		_spawn_popup(a.cell, "谢谢一直以来的帮助", Color(0.84, 0.84, 0.94), 1, 18)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【御兽】：%s 出战（体力 -10，内力 -500）" % [a.name, pname]
	_yushou_pet_index = -1
	return true

## 683 应援（src: 142918-143165）：主角光环，施术者耗体力10内力150。
func _execute_tgrts_yingyuan() -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var base: Dictionary = _tgrts_base()
	var rr: Dictionary = Rules.yingyuan_resolve(a, units, base)
	if not bool(rr.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展应援：%s" % [a.name, String(rr.get("reason", "未满足发动条件"))]
		return
	var tgt_v: Variant = rr.get("target", {})
	var tgt: Dictionary = tgt_v if tgt_v is Dictionary else {}
	var res: Dictionary = Rules.tgrts_yingyuan(a, tgt, base)
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展应援：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	var aura_lbl: String = ""
	if bool(res.get("revive", false)):
		aura_lbl = "复活光环"
	elif String(res.get("aura", "")) == "gj":
		aura_lbl = "攻击光环"
	elif String(res.get("aura", "")) == "fy":
		aura_lbl = "防御光环"
	elif String(res.get("aura", "")) == "hf":
		aura_lbl = "恢复光环"
	_play_tgrts_eft("yingyuan", a.cell, [tgt.cell], true)
	_spawn_popup(a.cell, "应援", Color(1.0, 0.86, 0.58), 0, 22)
	if not aura_lbl.is_empty():
		_spawn_popup(tgt.cell, aura_lbl, Color(1.0, 0.92, 0.62), 1, 22)
	if _status_label != null:
		if aura_lbl.is_empty():
			_status_label.text = "%s 施展特色指令【应援】（体力 -10，内力 -150）" % a.name
		else:
			_status_label.text = "%s 施展特色指令【应援】：%s 获得%s（体力 -10，内力 -150）" % [
				a.name, String(tgt.get("name", "")), aura_lbl]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 118 幻化：列出背包中类型2/未知5非0/非118的秘籍，选择后写入武功3（极）并清空对应主运。
func _append_huanhua_entry(out: Array, seen: Dictionary, tid: int, prebattle: bool = false) -> void:
	if tid <= 0 or seen.has(tid):
		return
	var it: Dictionary = ContentDB.get_item(str(tid))
	if it.is_empty():
		return
	var jy_v: Variant = it.get("jy", null)
	if not (jy_v is Dictionary):
		return
	var jy: Dictionary = jy_v
	if not Rules.huanhua_item_ok(jy, tid, prebattle):
		return
	seen[tid] = true
	var sid: int = int(jy.get("练出武功", 0))
	var sk_name: String = ContentDB.display(ContentDB.get_skill(str(sid)).get("name", "武功#%d" % sid))
	out.append({
		"id": tid,
		"name": ContentDB.display(it.get("name", "物品#%d" % tid)),
		"jy": jy,
		"skill_id": sid,
		"skill_name": sk_name,
	})

func _huanhua_eligible_entries(prebattle: bool = false) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	if not prebattle:
		for entry in _battle_inventory:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			if int(entry.get("count", 0)) <= 0:
				continue
			var id_s: String = str(entry.get("id", ""))
			if not id_s.is_valid_int():
				continue
			_append_huanhua_entry(out, seen, int(id_s))
	if Game != null and Game.event_ctx != null:
		for i in range(1, EventContext.MY_THING_NUM + 1):
			var tid: int = int(Game.event_ctx.bag_id_at(i))
			if tid < 0 or int(Game.event_ctx.bag_count_at(i)) <= 0:
				continue
			_append_huanhua_entry(out, seen, tid, prebattle)
	return out

func _open_huanhua_menu() -> void:
	if _actor.is_empty():
		return
	var items: Array = _huanhua_eligible_entries()
	if items.is_empty():
		if _status_label != null:
			_status_label.text = "%s 没有可幻化的秘籍" % _actor.name
		return
	_huanhua_items = items
	if _huanhua_menu == null:
		_huanhua_menu = _battle_popup()
		add_child(_huanhua_menu)
		_huanhua_menu.id_pressed.connect(_on_huanhua_menu_id)
	_huanhua_menu.clear()
	for i in items.size():
		var it: Dictionary = items[i]
		_huanhua_menu.add_item("%s（%s）" % [String(it.get("name", "")), String(it.get("skill_name", ""))], i)
	_huanhua_menu.popup_centered()

func _on_huanhua_menu_id(id: int) -> void:
	if id < 0 or id >= _huanhua_items.size():
		return
	var it: Dictionary = _huanhua_items[id]
	_execute_tgrts_huanhua(int(it.get("id", -1)))

func _refresh_unit_skill_slot(a: Dictionary, slot: int, sid: int, raw_lv: int) -> void:
	var kept: Array = []
	for sv in a.get("skills_list", []):
		if sv is Dictionary and int((sv as Dictionary).get("slot", 0)) != slot:
			kept.append(sv)
	if sid > 0:
		var sd: Dictionary = ContentDB.get_skill(str(sid))
		if not sd.is_empty():
			var sjy: Dictionary = sd.get("jy", {}) if sd.get("jy", null) is Dictionary else {}
			kept.append({
				"id": sid,
				"name": ContentDB.display(sd.get("name", "武功#%d" % sid)),
				"level": Rules.skill_level_of(raw_lv),
				"raw_level": raw_lv,
				"dict": sd,
				"effect_id": str(sd.get("effect_id", "")),
				"wg_type": int(sjy.get("武功类型", 0)),
				"slot": slot,
			})
	kept.sort_custom(func(x, y): return int(x.get("slot", 0)) < int(y.get("slot", 0)))
	a["skills_list"] = kept
	if int(a.get("skill_slot", 0)) == slot and sid > 0:
		for sv2 in kept:
			if sv2 is Dictionary and int((sv2 as Dictionary).get("slot", 0)) == slot:
				a["skill_id"] = int(sv2.get("id", 0))
				a["skill_level"] = int(sv2.get("level", 1))
				a["skill_raw_level"] = int(sv2.get("raw_level", 0))
				a["skill_name"] = String(sv2.get("name", ""))
				a["skill"] = sv2.get("dict", {})
				a["skill_dict"] = sv2.get("dict", {})
				a["effect_id"] = String(sv2.get("effect_id", ""))
				a["wg_type"] = int(sv2.get("wg_type", 0))
				break

## 158856–158889：选人、布阵完成后，六如觉醒的我方李秋水可免费幻化一次。
func _prepare_pre_huanhua() -> bool:
	if _pre_huanhua_offered or not _embedded or bool(_request.get("replay_playback", false)):
		return false
	var ctx: Variant = Game.event_ctx if Game != null else null
	if ctx == null or _battle_war_id < 0 or int(ctx.base.get("NetBattle", 0)) != 0 or int(ctx.cc_vars.get("NetBattle", 0)) != 0:
		return false
	for u in units:
		if bool(u.get("alive", false)) and u.get("team", "") == "ally" \
				and Rules.match_id(int(u.get("person_id", -1)), 118, ctx.base) \
				and int(Rules._raw_props(u).get("六如觉醒", 0)) >= 1:
			if _huanhua_eligible_entries(true).is_empty():
				return false
			_pre_huanhua_offered = true
			_pre_huanhua_open = true
			_pre_huanhua_target = u
			return true
	return false

func _offer_pre_huanhua() -> bool:
	if DisplayServer.get_name() == "headless" or not _prepare_pre_huanhua():
		return false
	_pre_huanhua_menu = _battle_popup()
	_pre_huanhua_menu.title = "%s · 小无幻化" % _pre_huanhua_target.get("name", "李秋水")
	add_child(_pre_huanhua_menu)
	_pre_huanhua_menu.add_item("不幻化，直接开始战斗", -1)
	_pre_huanhua_menu.add_separator("选择要免费幻化的秘笈")
	for it in _huanhua_eligible_entries(true):
		_pre_huanhua_menu.add_item("%s（%s）" % [it.name, it.skill_name], int(it.id))
	_pre_huanhua_menu.id_pressed.connect(_on_pre_huanhua_id)
	_pre_huanhua_menu.popup_hide.connect(_on_pre_huanhua_hidden)
	_pre_huanhua_menu.popup_centered(Vector2i(460, 320))
	if _status_label != null:
		_status_label.text = "小无幻化：战前可免费幻化一种武功"
	return true

func _on_pre_huanhua_id(id: int) -> void:
	# PopupMenu 的负数 id 为自动编号，取消项固定为第一项（id 0）。
	if id <= 0 or not _apply_pre_huanhua(id):
		_cancel_pre_huanhua()

func _on_pre_huanhua_hidden() -> void:
	# id_pressed 与 popup_hide 可先后到达，等待选择回调完成再处理 Esc/点外取消。
	_cancel_pre_huanhua.call_deferred()

func _cancel_pre_huanhua() -> void:
	if not _pre_huanhua_open:
		return
	_pre_huanhua_open = false
	_pre_huanhua_target = {}
	if is_instance_valid(_pre_huanhua_menu):
		_pre_huanhua_menu.queue_free()
	_pre_huanhua_menu = null
	if _status_label != null:
		_status_label.text = "战斗开始！等待角色集气满 1000 后即可行动"
	queue_redraw()

func _apply_pre_huanhua(item_id: int) -> bool:
	if not _pre_huanhua_open or _pre_huanhua_target.is_empty():
		return false
	var selected: Dictionary = {}
	for it in _huanhua_eligible_entries(true):
		if int(it.id) == item_id:
			selected = it
			break
	if selected.is_empty():
		return false
	var u := _pre_huanhua_target
	var res := Rules.apply_huanhua(u, selected.jy, item_id, true)
	if not bool(res.get("ok", false)):
		return false
	var old_slot := int(u.get("skill_slot", 0))
	_refresh_unit_skill_slot(u, 3, int(res.skill_id), 990)
	# 保留仍可出招的原选招，若槽位换成内轻功则切至其他可用招式。
	var active := -1
	for i in u.skills_list.size():
		var sk: Dictionary = u.skills_list[i]
		if Rules.can_use_skill_as_attack(int(u.person_id), int(sk.slot), int(sk.id), sk.dict, _event_base(), u):
			if active < 0 or int(sk.slot) == old_slot:
				active = i
			if int(sk.slot) == old_slot:
				break
	_apply_unit_skill(u, active)
	u["pre_huanhua_applied"] = true
	_recalc_unit_speed(u)
	_cancel_pre_huanhua()
	_spawn_popup(u.cell, "幻化·%s" % selected.skill_name, Color(0.82, 0.74, 1.0), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 战前幻化%s" % [u.name, selected.skill_name]
	_replay_capture("战前幻化%s" % selected.skill_name, {"kind": "pre_huanhua", "person_id": int(u.person_id), "skill_id": int(res.skill_id)})
	return true

func _execute_tgrts_huanhua(item_id: int) -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var it: Dictionary = ContentDB.get_item(str(item_id))
	var jy_v: Variant = it.get("jy", null)
	var jy: Dictionary = jy_v if jy_v is Dictionary else {}
	var res: Dictionary = Rules.apply_huanhua(a, jy, item_id)
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展幻化：%s" % [a.name, String(res.get("reason", "未满足发动条件"))]
		return
	var sid: int = int(res.get("skill_id", 0))
	_refresh_unit_skill_slot(a, 3, sid, 990)
	var sk_name: String = ContentDB.display(ContentDB.get_skill(str(sid)).get("name", "武功#%d" % sid))
	_play_tgrts_eft("huanhua", a.cell, [], true)
	_spawn_popup(a.cell, "幻化·%s" % sk_name, Color(0.82, 0.74, 1.0), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【幻化】：小无相功强运%s（体力 -10，内力 -500）" % [a.name, sk_name]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(0.0)

## 646 金针（src: 145458-145537）：6 步内空位召唤杨过（pid58，Time=500），本场消耗一次。
func _spawn_jinzhen_yangguo(cell: Vector2i) -> Dictionary:
	var role: Dictionary = ContentDB.get_role("58")
	var props: Dictionary = {}
	var jy_v: Variant = role.get("jy", null)
	if jy_v is Dictionary:
		props = (jy_v as Dictionary).duplicate(true)
	if not props.has("person_id"):
		props["person_id"] = 58
	var u: Dictionary = _build_unit("58", props, "ally", cell)
	u["temporary_summon"] = true
	u["team"] = "ally"
	u["is_party"] = false
	u["auto_ai"] = true
	u["alive"] = true
	u["cell"] = cell
	u["atb"] = 500.0
	u["hp"] = maxi(1, int(u.get("hp", 1)))
	var foe_cell: Vector2i = cell
	var found_foe: bool = false
	for fv in units:
		if fv is Dictionary and bool((fv as Dictionary).get("alive", false)) \
				and String((fv as Dictionary).get("team", "")) != "ally":
			foe_cell = (fv as Dictionary).get("cell", cell)
			found_foe = true
			break
	if found_foe:
		u["dir"] = _calc_towards(cell, foe_cell)
	units.append(u)
	return u

func _execute_tgrts_jinzhen_at(cell: Vector2i) -> bool:
	if _actor.is_empty():
		return false
	var a: Dictionary = _actor
	var chk: Dictionary = Rules.jinzhen_check(a, _tgrts_base())
	if not bool(chk.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展金针：%s" % [a.name, String(chk.get("reason", "未满足发动条件"))]
		return false
	Rules.apply_jinzhen_cost(a)
	if Game != null and Game.event_ctx != null:
		# 145526、145531：原版召唤后先清零再加一，背包只检验、不扣除。
		Game.event_ctx.set_attrib(646, "声望", 1)
	var yang: Dictionary = _spawn_jinzhen_yangguo(cell)
	_play_tgrts_eft("jinzhen", a.cell, [cell], true)
	_spawn_popup(cell, "金针·杨过", Color(0.92, 0.84, 0.42), 0, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【金针】：%s 现身助战（体力 -10，内力 -500）" % [
			a.name, String(yang.get("name", "杨过"))]
	return true

## 77 慧心（src: 142112-142247）：主角生命全复/内伤清零/怒气回满，自身 HP=1/内伤100/集气-500/封穴20。
func _execute_tgrts_huixin() -> void:
	if _actor.is_empty():
		return
	var a: Dictionary = _actor
	var base: Dictionary = _tgrts_base()
	if int(base.get("NetBattle", 0)) == 1:
		for member in units:
			var mid := Rules._unit_pid(member)
			if mid in [501, 511]:
				base["人物%d类型" % mid] = int(Rules._raw_props(member).get("类型", 0))
	var pid: int = int(a.get("person_id", -1))
	var chk: Dictionary = Rules.huixin_resolve(pid, base, a)
	if not bool(chk.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法施展慧心（需标准模式、人物625声望20、生命>500、内伤<50）" % a.name
		return
	var target_pid: int = int(chk.get("target_pid", -1))
	var tgt: Dictionary = {}
	for u in units:
		if bool(u.get("alive", false)) and int(u.get("person_id", -1)) == target_pid:
			tgt = u
			break
	if tgt.is_empty():
		if _status_label != null:
			_status_label.text = "%s 无法施展慧心：没有可救援的目标" % a.name
		return
	Rules.apply_huixin(a, tgt)
	_play_tgrts_eft("huixin", a.cell, [tgt.cell], true)
	_spawn_popup(a.cell, "我心本慧·侠女柔情", Color(0.96, 0.56, 0.72), 0, 22)
	_spawn_popup(tgt.cell, "侠女柔情", Color(0.72, 0.92, 1.0), 1, 22)
	if _status_label != null:
		_status_label.text = "%s 施展特色指令【慧心】：%s 生命全复、内伤清零、怒气回满（自身奄奄一息）" % [
			a.name, String(tgt.get("name", ""))]
	_mode = "idle"
	_clear_command_state()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_close_menu()
	_close_tactics_menu()
	_finish_actor(-500.0)

func _open_doctor_mode() -> void:
	if _actor.is_empty() or _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	if _zyhb_state == 2:
		return
	if int(_actor.get("stamina", 0)) < 50 or int(_actor.get("heal", 0)) < 20:
		if _status_label != null:
			_status_label.text = "%s 无法施展医疗（需体力≥50 且医疗能力≥20）" % _actor.name
		return
	_enter_command_mode("doctor")

func _open_dec_poison_mode() -> void:
	if _actor.is_empty() or _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	if _zyhb_state == 2:
		return
	if int(_actor.get("stamina", 0)) < 10 or int(_actor.get("antidote", 0)) < 20:
		if _status_label != null:
			_status_label.text = "%s 无法施展解毒（需体力≥10 且解毒能力≥20）" % _actor.name
		return
	_enter_command_mode("dec_poison")

func _open_poison_mode() -> void:
	if _actor.is_empty() or _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	if int(_actor.get("stamina", 0)) < 10 or int(_actor.get("poison", 0)) < 20:
		if _status_label != null:
			_status_label.text = "%s 无法施展用毒（需体力≥10 且用毒能力≥20）" % _actor.name
		return
	_enter_command_mode("poison")

func _enter_command_mode(kind: String) -> void:
	if _actor.is_empty():
		return
	var name_map := {"doctor": "医疗", "dec_poison": "解毒", "poison": "用毒",
		"tgrts_zhenjing": "镇静", "tgrts_xuruo": "虚弱",
		"tgrts_chuangong": "传功", "tgrts_qibu": "气补", "tgrts_fangxue": "放血",
		"tgrts_feihu": "飞狐", "tgrts_zhuisha": "追杀", "tgrts_sizhan": "死战",
		"tgrts_nuoyi": "挪移", "tgrts_qinlong": "擒龙", "tgrts_konghe": "控鹤",
		"tgrts_tongshou": "同寿", "tgrts_jinzhen": "金针"}
	var step: int = 10 if kind == "tgrts_feihu" else (8 if kind.begins_with("tgrts_") else Rules.command_step(kind, _actor))
	_range_cells = {}
	_command_cells = {}
	_tgrts_pending_unit = {}
	var actor_team: String = String(_actor.get("team", ""))
	var pid: int = int(_actor.get("person_id", -1))
	if kind == "tgrts_feihu":
		# 雪山飞狐：10 步内无视阻挡，落点须为空位且非障碍/水面（src: 141570-141597）
		var origin_f: Vector2i = _actor.cell
		var rng_f: Dictionary = {}
		for dx_f in range(-10, 11):
			for dy_f in range(-10, 11):
				if absi(dx_f) + absi(dy_f) > 10 or (dx_f == 0 and dy_f == 0):
					continue
				var cf: Vector2i = origin_f + Vector2i(dx_f, dy_f)
				if not _in_war_bounds(cf) or _is_war_blocked(cf):
					continue
				if not _unit_at(cf).is_empty():
					continue
				rng_f[cf] = true
		_range_cells = rng_f
		_command_cells = rng_f.duplicate()
	elif kind == "tgrts_jinzhen":
		# 646 金针：6 步内空位召唤杨过（src: 145498-145522）
		_range_cells = _compute_tgrts_dest_range(_actor, 6)
		_command_cells = _range_cells.duplicate()
	elif kind.begins_with("tgrts_"):
		# 特色指令目标：镇静/虚弱 8 格敌方；传功/气补 5 格友方；
		# Round 47：追杀/死战按原版 RealJL 曼哈顿距离 <=8 选敌（src: 176219-176235）
		var friend_mode: bool = kind == "tgrts_chuangong" or kind == "tgrts_qibu" or kind == "tgrts_nuoyi"
		# RealJL 176219–176235。以横纵距离之和限制目标。
		var lim_t: int = 3 if kind == "tgrts_tongshou" else (5 if ((friend_mode and kind != "tgrts_nuoyi") or kind == "tgrts_fangxue") else 8)
		step = lim_t
		var origin_t: Vector2i = _actor.cell
		for u_t in units:
			if bool(u_t.get("alive", false)):
				var uc_t: Vector2i = u_t.cell
				var in_range_t := absi(uc_t.x - origin_t.x) + absi(uc_t.y - origin_t.y) <= lim_t
				if in_range_t:
					_range_cells[uc_t] = true
				if friend_mode:
					if String(u_t.get("team", "")) == actor_team and _range_cells.has(uc_t):
						if not is_same(u_t, _actor):
							_command_cells[uc_t] = true
				elif String(u_t.get("team", "")) != actor_team and _range_cells.has(uc_t):
					_command_cells[uc_t] = true
	else:
		_range_cells = _compute_command_range(_actor, step)
	if kind == "doctor":
		if _match_bz(pid, 8):
			# 标准主角 8：以选定格为中心 7×7 治疗同阵营全部单位（src: 172988-173005）
			_command_cells = _range_cells.duplicate()
		else:
			for u in units:
				if bool(u.get("alive", false)) and String(u.get("team", "")) == actor_team and _range_cells.has(u.cell):
					_command_cells[u.cell] = true
	elif kind == "dec_poison":
		for u in units:
			if bool(u.get("alive", false)) and String(u.get("team", "")) == actor_team and _range_cells.has(u.cell):
				_command_cells[u.cell] = true
	elif kind == "poison":
		if _match_bz(pid, 9):
			# 标准主角 9：选定格 7×7 内同阵营（含自身）另作毒效结算（src: 173007-173031）
			_command_cells = _range_cells.duplicate()
		else:
			for u in units:
				if bool(u.get("alive", false)) and String(u.get("team", "")) != actor_team and _range_cells.has(u.cell):
					_command_cells[u.cell] = true
	_mode = kind
	_close_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_close_skill_menu()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_release_ui_focus()
	var first_cell := Vector2i(-1, -1)
	for cv in _command_cells.keys():
		if cv is Vector2i:
			first_cell = cv
			break
	if first_cell.x >= 0:
		_hover_cell = first_cell
		_hover_unit = _unit_at(first_cell)
		_cam_target = cell_world(first_cell)
	_update_command_preview()
	var label_txt: String = String(name_map.get(kind, kind))
	if _status_label != null:
		_status_label.text = "%s [%s]：施术范围 %d 格，可选目标 %d 处；方向键/鼠标选中后左键或回车确认（右键/Esc 返回）" % [
			_actor.name, label_txt, step, _command_cells.size()]

## 战斗态暗器入口（War_UseAnqi / UseThing_Type4）：校验物品与行动者后进入选格模式
## 返回 {ok, value, note}，供 UseThing_Type4 战斗态调用；成功时 value=1（按原版 War_ExecuteMenu 返回口径，待选格确认）
func begin_anqi_item(item_id: String) -> Dictionary:
	if _actor.is_empty() or not bool(_actor.get("alive", false)):
		return {"ok": false, "value": 0, "note": "暗器：当前没有可行动的角色"}
	if _actor.team != "ally" or _is_ai_controlled(_actor):
		return {"ok": false, "value": 0, "note": "暗器需要手动操控的我方角色"}
	var item_int := int(item_id) if item_id.is_valid_int() else -1
	var item: Dictionary = ContentDB.get_item(str(item_int)) if item_int >= 0 else {}
	if item.is_empty() or int(item.get("kind_raw", 0)) != 4:
		return {"ok": false, "value": 0, "note": "物品 #%s 不是暗器（类型4）" % item_id}
	var cnt := 0
	for entry in _battle_inventory:
		if str(entry.get("id", "")) == str(item_int):
			cnt = int(entry.get("count", 0))
			break
	if cnt <= 0:
		return {"ok": false, "value": 0, "note": "本场背包没有可用的暗器「%s」" % ContentDB.display(item.get("name", item_id))}
	var prof: Dictionary = Rules.anqi_profile(item)
	_anqi_item_id = str(item_int)
	_anqi_item_int = item_int
	_anqi_life = int(prof.get("life", 0))
	_anqi_poison = int(prof.get("poison", 0))
	var step: int = Rules.command_step("anqi", _actor)
	_range_cells = _compute_command_range(_actor, step)
	_command_cells = {}
	var aqfz: bool = Rules.anqi_aoe(_actor, item_int, _event_base())
	if aqfz:
		# AQFZ（ID153 / ID83·588+辅助装备322+33/34/35）：任意射程格为中心 7×7 范围投掷
		_command_cells = _range_cells.duplicate()
	else:
		for u in units:
			if bool(u.get("alive", false)) and String(u.get("team", "")) != String(_actor.get("team", "")) and _range_cells.has(u.cell):
				_command_cells[u.cell] = true
	_mode = "anqi"
	_close_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_skill_menu()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_release_ui_focus()
	var first_cell := Vector2i(-1, -1)
	for cv in _command_cells.keys():
		if cv is Vector2i:
			first_cell = cv
			break
	if first_cell.x < 0:
		first_cell = _actor.cell
	_hover_cell = first_cell
	_hover_unit = _unit_at(first_cell)
	_cam_target = cell_world(first_cell)
	_update_command_preview()
	if _status_label != null:
		_status_label.text = "%s 暗器「%s」：射程 %d 格，%s；选格后左键/回车投掷（右键/Esc 返回）" % [
			_actor.name, ContentDB.display(item.get("name", item_id)), step,
			"范围 7×7 投掷" if aqfz else "可选目标 %d 处" % _command_cells.size()]
	return {"ok": true, "value": 1, "note": "战斗态暗器「%s」：已进入选格（待确认目标）" % ContentDB.display(item.get("name", item_id))}

func _execute_anqi_at_cell(cell: Vector2i, actor: Dictionary) -> void:
	var base := _event_base()
	var aqfz: bool = Rules.anqi_aoe(actor, _anqi_item_int, base)
	var thing := {"life": _anqi_life, "poison": _anqi_poison, "name": _anqi_item_id}
	var anqi_item: Dictionary = ContentDB.get_item(_anqi_item_id)
	var anqi_jy: Dictionary = anqi_item.get("jy", {}) if anqi_item.get("jy", null) is Dictionary else {}
	var anqi_eft: int = int(anqi_jy.get("暗器动画编号", 125))
	if anqi_eft < 0:
		anqi_eft = 125
	var anqi_fx_cells: Array[Vector2i] = []
	var notes := PackedStringArray()
	if aqfz:
		# src: dream_v2_zh.lua:173032-173051：AQFZ 时以落点为中心 7×7 命中全部敌方，倍率统一 random(3)
		var aqbs: int = randi_range(1, 3)
		var hit_any := false
		for uv in units:
			if not bool(uv.get("alive", false)) or String(uv.get("team", "")) == String(actor.get("team", "")):
				continue
			var uc: Vector2i = uv.cell
			if absi(uc.x - cell.x) > 3 or absi(uc.y - cell.y) > 3:
				continue
			hit_any = true
			anqi_fx_cells.append(uc)
			_apply_anqi_result(actor, uv, thing, aqbs, base, notes)
		if not hit_any:
			notes.append("范围 7×7 内无敌方")
	else:
		var tgt: Dictionary = _unit_at(cell)
		if not tgt.is_empty():
			if String(tgt.get("team", "")) != String(actor.get("team", "")):
				var aqbs2: int = Rules.anqi_multiplier(
					int(actor.get("person_id", -1)), int(tgt.get("person_id", -1)), _anqi_item_int, base)
				anqi_fx_cells.append(tgt.cell)
				_apply_anqi_result(actor, tgt, thing, aqbs2, base, notes)
			else:
				notes.append("命中同阵营目标，暗器落空")
		else:
			notes.append("所选格没有目标")
	if anqi_fx_cells.is_empty():
		_play_unit_eft(cell, anqi_eft, 0.90, -1.0, true)
	else:
		for ac_fx: Vector2i in anqi_fx_cells:
			_play_unit_eft(ac_fx, anqi_eft, 0.90, -1.0, true)
	_consume_one(_anqi_item_id)
	_spawn_popup(cell, "暗器", Color(0.92, 0.80, 0.52), 2, 18)
	if _status_label != null:
		var act_txt := "；".join(notes) if not notes.is_empty() else "暗器已投出"
		_status_label.text = "%s 投掷暗器：%s" % [actor.name, act_txt]
	_finish_actor(0.0)

func _apply_anqi_result(actor: Dictionary, tgt: Dictionary, thing: Dictionary, aqbs: int, base: Dictionary, notes: PackedStringArray) -> void:
	var res: Dictionary = Rules.exec_anqi(actor, tgt, thing, aqbs, {
		"base": base, "warid": _battle_war_id,
	})
	var dmg: int = int(res.get("damage", 0))
	var hurt_added: int = int(res.get("hurt_added", 0))
	var poison_added: int = int(res.get("poison_added", 0))
	var tcell: Vector2i = tgt.cell
	if dmg > 0:
		_spawn_popup(tcell, "-%d" % dmg, Color(1.0, 0.42, 0.30), 0, 24 if dmg >= 60 else 20)
		tgt["hit_flash_t"] = 0.0
	if hurt_added != 0:
		_spawn_popup(tcell, "内伤+%d" % hurt_added, Color(0.92, 0.30, 0.62), 1, 18)
	if poison_added > 0:
		_spawn_popup(tcell, "中毒+%d" % poison_added, Color(0.32, 0.92, 0.48), 2, 18)
	var detail: String = "%s 暗器×%d -%d" % [String(tgt.get("name", "")), aqbs, dmg]
	if hurt_added != 0:
		detail += " 内伤+%d" % hurt_added
	if poison_added > 0:
		detail += " 中毒+%d" % poison_added
	notes.append(detail)
	_recalc_unit_speed(tgt)
	if bool(res.get("killed", false)):
		if bool(tgt.get("alive", false)):
			tgt["alive"] = false
			tgt["hp"] = 0
		Rules.pet_on_death(tgt, units, _event_base())
		tgt["death_t"] = 0.0

func _compute_tgrts_dest_range(actor: Dictionary, step: int) -> Dictionary:
	var raw: Dictionary = _compute_command_range(actor, step, true)
	var out: Dictionary = {}
	for cv in raw.keys():
		if cv is Vector2i:
			var c: Vector2i = cv as Vector2i
			if c == actor.cell:
				continue
			if _is_war_blocked(c):
				continue
			if not _unit_at(c).is_empty():
				continue
			out[c] = true
	return out

func _cancel_command_mode() -> void:
	_yushou_pet_index = -1
	_mode = "idle"
	_clear_command_state()
	_clear_anqi_state()
	_pill_item_id = ""
	_aoe_cells.clear()
	_move_cells.clear()
	_attack_cells.clear()
	_close_skill_menu()
	_open_menu()

## 悬停目标格预览：BZ8 医疗 / BZ9 用毒 为以光标为中心的 7×7 覆盖格
func _update_command_preview() -> void:
	_aoe_cells.clear()
	if _actor.is_empty():
		return
	var pid: int = int(_actor.get("person_id", -1))
	if _mode == "doctor" and _match_bz(pid, 8):
		for dx in range(-3, 4):
			for dy in range(-3, 4):
				var c := _hover_cell + Vector2i(dx, dy)
				if _in_war_bounds(c):
					_aoe_cells[c] = true
	elif _mode == "poison" and _match_bz(pid, 9):
		for dx in range(-3, 4):
			for dy in range(-3, 4):
				var c2 := _hover_cell + Vector2i(dx, dy)
				if _in_war_bounds(c2):
					_aoe_cells[c2] = true
	elif (_mode == "tgrts_qunliao" or _mode == "tgrts_shidu") and not _actor.is_empty():
		var ac0: Vector2i = _actor.cell
		for dx_q in range(-4, 5):
			for dy_q in range(-4, 5):
				var cq: Vector2i = ac0 + Vector2i(dx_q, dy_q)
				if _in_war_bounds(cq):
					_aoe_cells[cq] = true
	elif _mode == "anqi" and _anqi_item_int >= 0 and Rules.anqi_aoe(_actor, _anqi_item_int, _event_base()):
		for dx in range(-3, 4):
			for dy in range(-3, 4):
				var c3 := _hover_cell + Vector2i(dx, dy)
				if _in_war_bounds(c3):
					_aoe_cells[c3] = true

func _doc_bonus_for(actor_pid: int) -> int:
	return Rules.companion_bonus(actor_pid, units, "doctor", _event_base())

func _poi_bonus_for(actor_pid: int) -> int:
	return Rules.companion_bonus(actor_pid, units, "poison", _event_base())

## 执行已选格的医疗/解毒/用毒结算；按原版即使未命中有效目标也消耗一次行动
## src: dream_v2_zh.lua:172694-173084（War_ExecuteMenu_Sub）
func _execute_command_at_cell(kind: String, cell: Vector2i) -> void:
	if _actor.is_empty() or not _range_cells.has(cell):
		return
	_replay_record_event("command", {"pid": int(_actor.get("person_id", -1)), "kind": kind, "cell": cell, "item_id": _pill_item_id})
	if kind == "tgrts_feihu":
		if not _range_cells.has(cell):
			return
		var af: Dictionary = _actor
		Rules.clear_konghe(af, units)
		var zl_now: int = int(af.get("zlxd", -2)) if af.has("zlxd") else -2
		af["zlxd"] = zl_now + 1
		af["dir"] = _calc_towards(af.cell, cell)
		af["cell"] = cell
		af["stamina"] = clampi(int(af.get("stamina", 0)) - 10, 0, 100)
		af["xdhq2"] = 1
		_play_tgrts_eft("feihu", cell, [], true)
		_spawn_popup(cell, "雪山飞狐", Color(0.74, 0.62, 1.0), 0, 22)
		_mode = "idle"
		_clear_command_state()
		_move_cells.clear()
		_attack_cells.clear()
		_aoe_cells.clear()
		if _status_label != null:
			_status_label.text = "%s 施展【雪山飞狐】瞬移至 (%d, %d)（体力 -10，剩余 %d 次）" % [
				String(af.get("name", "")), cell.x, cell.y, maxi(0, -zl_now)]
		_finish_actor(0.0)
		return
	if kind == "tgrts_juxing_cell":
		if _is_war_blocked(cell) or not _unit_at(cell).is_empty():
			if _status_label != null:
				_status_label.text = "请选择空位放置假身（右键/Esc 取消）"
			return
		if _execute_tgrts_juxing_spawn(cell):
			_mode = "idle"
			_clear_command_state()
			_move_cells.clear()
			_attack_cells.clear()
			_aoe_cells.clear()
			_finish_actor(0.0)
		return
	if kind == "tgrts_yushou_cell":
		if _is_war_blocked(cell) or not _unit_at(cell).is_empty():
			if _status_label != null:
				_status_label.text = "请选择 6 步内的空位让宠物出场（右键/Esc 取消）"
			return
		if _execute_tgrts_yushou_spawn(cell):
			_mode = "idle"
			_clear_command_state()
			_move_cells.clear()
			_attack_cells.clear()
			_aoe_cells.clear()
			_finish_actor(0.0)
		return
	if kind == "tgrts_jinzhen":
		if _is_war_blocked(cell) or not _unit_at(cell).is_empty():
			if _status_label != null:
				_status_label.text = "请选择 6 步内的空位召唤杨过（右键/Esc 取消）"
			return
		if _execute_tgrts_jinzhen_at(cell):
			_mode = "idle"
			_clear_command_state()
			_move_cells.clear()
			_attack_cells.clear()
			_aoe_cells.clear()
			_finish_actor(0.0)
		return
	if kind == "tgrts_nuoyi" or kind == "tgrts_qinlong":
		var sel_u: Dictionary = _unit_at(cell)
		var want_friend: bool = kind == "tgrts_nuoyi"
		if sel_u.is_empty() or sel_u == _actor \
				or (want_friend and String(sel_u.get("team", "")) != String(_actor.get("team", ""))) \
				or (not want_friend and String(sel_u.get("team", "")) == String(_actor.get("team", ""))):
			if _status_label != null:
				_status_label.text = "请选择高亮范围内的%s目标（右键/Esc 返回）" % ("友方" if want_friend else "敌方")
			return
		var dest_rng: Dictionary = _compute_tgrts_dest_range(_actor, 8)
		if dest_rng.is_empty():
			if _status_label != null:
				_status_label.text = "%s 周围没有可挪移的空位" % _actor.name
			return
		_tgrts_pending_unit = sel_u
		_range_cells = dest_rng
		_command_cells = dest_rng.duplicate()
		_mode = kind + "_dest"
		var first_dest := Vector2i(-1, -1)
		for cv_d in _range_cells.keys():
			if cv_d is Vector2i:
				first_dest = cv_d as Vector2i
				break
		if first_dest.x >= 0:
			_hover_cell = first_dest
			_hover_unit = {}
			_cam_target = cell_world(first_dest)
		_update_command_preview()
		if _status_label != null:
			_status_label.text = "已选择 %s，请选择 8 格内空位落点（%s，右键/Esc 取消）" % [
				String(sel_u.get("name", "")), "挪移" if want_friend else "擒龙"]
		return
	if kind == "tgrts_nuoyi_dest" or kind == "tgrts_qinlong_dest":
		if _tgrts_pending_unit.is_empty() or not _range_cells.has(cell):
			return
		if _is_war_blocked(cell) or not _unit_at(cell).is_empty():
			if _status_label != null:
				_status_label.text = "目标位置已有单位，请重新选择空位（右键/Esc 取消）"
			return
		var pu: Dictionary = _tgrts_pending_unit
		var actor_m: Dictionary = _actor
		Rules.clear_konghe(pu, units)
		pu["dir"] = _calc_towards(pu.cell, cell)
		pu["cell"] = cell
		actor_m["dir"] = _calc_towards(actor_m.cell, pu.cell)
		actor_m["stamina"] = clampi(int(actor_m.get("stamina", 0)) - 10, 0, 100)
		actor_m["mp"] = clampi(int(actor_m.get("mp", 0)) - 500, 0, int(actor_m.get("mp_max", 0)))
		var is_ny: bool = kind == "tgrts_nuoyi_dest"
		_play_tgrts_eft("nuoyi" if is_ny else "qinlong", actor_m.cell, [cell], true)
		_spawn_popup(cell, "挪移" if is_ny else "擒龙", Color(0.74, 0.86, 1.0), 0, 22)
		if _status_label != null:
			_status_label.text = "%s 施展【%s】：%s 移至 (%d, %d)（体力 -10，内力 -500）" % [
				String(actor_m.get("name", "")), "挪移" if is_ny else "擒龙",
				String(pu.get("name", "")), cell.x, cell.y]
		_mode = "idle"
		_clear_command_state()
		_move_cells.clear()
		_attack_cells.clear()
		_aoe_cells.clear()
		_finish_actor(0.0)
		return
	if kind.begins_with("tgrts_"):
		var t_tgt: Dictionary = _unit_at(cell)
		var friend_t: bool = kind == "tgrts_chuangong" or kind == "tgrts_qibu"
		if t_tgt.is_empty() or (friend_t and String(t_tgt.get("team", "")) != String(_actor.get("team", ""))) \
				or (not friend_t and String(t_tgt.get("team", "")) == String(_actor.get("team", ""))):
			if _status_label != null:
				_status_label.text = "请选择高亮范围内的%s目标（右键/Esc 返回）" % ("友方" if friend_t else "敌方")
			return
		var actor_t: Dictionary = _actor
		actor_t["dir"] = _calc_towards(actor_t.cell, cell)
		var t_note: String = ""
		var st_cost_t: int = 10
		var mp_cost_t: int = 0
		var tgrts_finish: float = 0.0
		if kind == "tgrts_zhenjing":
			t_tgt["rage"] = 0
			t_tgt.erase("_acted_in_rage")
			_recalc_unit_speed(t_tgt)
			_spawn_popup(t_tgt.cell, "镇静", Color(0.66, 0.86, 1.0), 0, 22)
			t_note = "%s 怒气清零" % String(t_tgt.get("name", ""))
		elif kind == "tgrts_xuruo":
			t_tgt["xrzt"] = 40
			_spawn_popup(t_tgt.cell, "虚弱", Color(0.78, 0.62, 0.96), 0, 22)
			t_note = "%s 陷入虚弱 40 时序" % String(t_tgt.get("name", ""))
		elif kind == "tgrts_fangxue":
			mp_cost_t = 300
			var poi_t: int = int(t_tgt.get("poison_deg", 0))
			var hpm_t: int = maxi(1, int(t_tgt.get("hp_mult", 1)))
			var hp_before_v: int = int(t_tgt.get("hp", 1))
			var bleed_dmg: int = clampi(int(poi_t * hpm_t), 0, maxi(0, hp_before_v - 1))
			t_tgt["hp"] = maxi(1, hp_before_v - bleed_dmg)
			t_tgt["poison_deg"] = 0
			_spawn_popup(t_tgt.cell, "血偿蛊契 -%d" % bleed_dmg, Color(0.92, 0.42, 0.42), 0, 22)
			t_note = "%s 放血 %d（中毒清零）" % [String(t_tgt.get("name", "")), bleed_dmg]
		elif kind == "tgrts_chuangong":
			mp_cost_t = 700
			var ab_t: float = float(t_tgt.get("atb", 0.0))
			t_tgt["atb"] = clampf(ab_t + 500.0, ATB_MIN, 999.0)
			_spawn_popup(t_tgt.cell, "传功·集气+500", Color(0.86, 0.92, 0.62), 0, 20)
			t_note = "%s 集气 +500" % String(t_tgt.get("name", ""))
		elif kind == "tgrts_qibu":
			st_cost_t = 0
			mp_cost_t = 300
			var st_t: int = int(t_tgt.get("stamina", 0))
			t_tgt["stamina"] = clampi(st_t + 50, 0, 100)
			_spawn_popup(t_tgt.cell, "气补·体力+%d" % (int(t_tgt["stamina"]) - st_t), Color(0.94, 0.78, 0.36), 0, 20)
			t_note = "%s 体力 +%d" % [String(t_tgt.get("name", "")), int(t_tgt["stamina"]) - st_t]
		elif kind == "tgrts_zhuisha":
			mp_cost_t = 500
			Rules.apply_zhuisha(actor_t, t_tgt)
			_spawn_popup(t_tgt.cell, "追杀·锁定", Color(0.96, 0.54, 0.36), 0, 22)
			t_note = "锁定 %s（追杀 80 时序）" % String(t_tgt.get("name", ""))
		elif kind == "tgrts_sizhan":
			mp_cost_t = 500
			Rules.apply_sizhan(actor_t, t_tgt)
			_spawn_popup(t_tgt.cell, "死战·锁定", Color(0.98, 0.42, 0.32), 0, 22)
			t_note = "锁定 %s（死战增伤 30%%、不可闪避）" % String(t_tgt.get("name", ""))
		elif kind == "tgrts_konghe":
			mp_cost_t = 200
			Rules.apply_konghe(actor_t, t_tgt)
			_spawn_popup(t_tgt.cell, "控鹤", Color(0.72, 0.86, 1.0), 0, 22)
			t_note = "控制 %s（目标无法移动，每时序耗内 9）" % String(t_tgt.get("name", ""))
		elif kind == "tgrts_tongshou":
			st_cost_t = 0
			mp_cost_t = 0
			var ts_res: Dictionary = Rules.apply_tongshou(actor_t, t_tgt, _tgrts_base(), units)
			if not bool(ts_res.get("ok", false)):
				if _status_label != null:
					_status_label.text = "%s 施展同寿失败：%s" % [
						String(actor_t.get("name", "")), String(ts_res.get("reason", "未满足发动条件"))]
				return
			_spawn_popup(actor_t.cell, "天地同寿", Color(0.94, 0.52, 0.72), 0, 22)
			_spawn_popup(t_tgt.cell, "天地同寿", Color(0.96, 0.42, 0.32), 0, 22)
			tgrts_finish = -500.0
			t_note = "%s 同寿（生命 -%d，中毒/内伤 +50，封穴 +25，集气 -500）" % [
				String(t_tgt.get("name", "")), int(ts_res.get("zmhp", 0))]
		actor_t["stamina"] = clampi(int(actor_t.get("stamina", 0)) - st_cost_t, 0, 100)
		actor_t["mp"] = clampi(int(actor_t.get("mp", 0)) - mp_cost_t, 0, int(actor_t.get("mp_max", 0)))
		_mode = "idle"
		_clear_command_state()
		_move_cells.clear()
		_attack_cells.clear()
		_aoe_cells.clear()
		var free_action_t: bool = false
		if kind == "tgrts_zhuisha":
			if int(actor_t.get("zscg", 0)) != 0:
				actor_t.erase("zscg")
				free_action_t = true
			else:
				actor_t["defending"] = true
		_play_tgrts_eft(kind, actor_t.cell, [t_tgt.cell], not free_action_t)
		if _status_label != null:
			_status_label.text = "%s 施展特色指令：%s（体力 -%d，内力 -%d）" % [
				String(actor_t.get("name", "")), t_note, st_cost_t, mp_cost_t]
		if free_action_t:
			# 原版 WAR.ZSCG 消耗后 return 71：不结束行动、回到菜单
			_open_menu()
		else:
			_finish_actor(tgrts_finish)
		return
	if kind == "pill":
		if _pill_item_id == "":
			return
		var pt: Dictionary = _unit_at(cell)
		if pt.is_empty() or String(pt.get("team", "")) != String(_actor.get("team", "")):
			if _status_label != null:
				_status_label.text = "请选择高亮范围内的同阵营目标服药（右键/Esc 返回）"
			return
		var actor_p: Dictionary = _actor
		actor_p["dir"] = _calc_towards(actor_p.cell, cell)
		var item_id_p: String = _pill_item_id
		_mode = "idle"
		_clear_command_state()
		_aoe_cells.clear()
		_move_cells.clear()
		_attack_cells.clear()
		_apply_battle_pill_to(pt, item_id_p)
		return
	if kind == "anqi":
		if _anqi_item_id == "":
			return
		var aqfz_t: bool = Rules.anqi_aoe(_actor, _anqi_item_int, _event_base())
		if not aqfz_t and _unit_at(cell).is_empty():
			# 原版 War_ExecuteMenu_Sub flag=4 对空点返回 0：不消耗暗器与行动，停留在选格
			if _status_label != null:
				_status_label.text = "所选格没有目标，请点选射程内敌方目标（右键/Esc 返回）"
			return
		var actor_a: Dictionary = _actor
		actor_a["dir"] = _calc_towards(actor_a.cell, cell)
		_mode = "idle"
		_clear_command_state()
		_aoe_cells.clear()
		_move_cells.clear()
		_attack_cells.clear()
		_execute_anqi_at_cell(cell, actor_a)
		return
	var actor: Dictionary = _actor
	var actor_pid: int = int(actor.get("person_id", -1))
	actor["dir"] = _calc_towards(actor.cell, cell)
	_mode = "idle"
	_clear_command_state()
	_aoe_cells.clear()
	_move_cells.clear()
	_attack_cells.clear()
	var notes := PackedStringArray()
	if kind == "doctor":
		var targets: Array = []
		if _match_bz(actor_pid, 8):
			for u in units:
				if not bool(u.get("alive", false)) or String(u.get("team", "")) != String(actor.get("team", "")):
					continue
				var uc: Vector2i = u.cell
				if absi(uc.x - cell.x) <= 3 and absi(uc.y - cell.y) <= 3:
					targets.append(u)
		else:
			var t: Dictionary = _unit_at(cell)
			if not t.is_empty() and String(t.get("team", "")) == String(actor.get("team", "")):
				targets.append(t)
		var doc_bonus: int = _doc_bonus_for(actor_pid)
		for tv in targets:
			var tgt: Dictionary = tv
			var res: Dictionary = Rules.exec_doctor(actor, tgt, {
				"doc_bonus": doc_bonus,
				"match_zj": _match_zj(int(tgt.get("person_id", -1))),
				"target_in_team": bool(tgt.get("is_party", false)),
				"pyz": int(actor.get("pyz", 0)), "base": _event_base(),
			})
			if bool(res.get("ok", false)):
				_play_unit_eft(tgt.cell, 0, 0.90, -1.0, true)
				var healed := int(res.get("healed", 0))
				var ns_red := int(res.get("ns_reduced", 0))
				if healed != 0:
					_spawn_popup(tgt.cell, "生命%+d" % healed, Color(0.42, 0.90, 0.52), 0, 20)
				if ns_red > 0:
					_spawn_popup(tgt.cell, "内伤-%d" % ns_red, Color(0.86, 0.72, 0.42), 1, 18)
				notes.append("%s 生命%+d 内伤-%d" % [String(tgt.get("name", "")), healed, ns_red])
			else:
				notes.append("%s 医疗无效（%s）" % [String(tgt.get("name", "")), String(res.get("reason", ""))])
		if targets.is_empty():
			_play_unit_eft(cell, 0, 0.84, -1.0, true)
			notes.append("所选格无同阵营目标")
	elif kind == "dec_poison":
		var t2: Dictionary = _unit_at(cell)
		if not t2.is_empty() and String(t2.get("team", "")) == String(actor.get("team", "")):
			var res2: Dictionary = Rules.exec_dec_poison(actor, t2)
			if bool(res2.get("ok", false)):
				_play_unit_eft(t2.cell, 36, 0.90, -1.0, true)
				var cured := int(res2.get("cured", 0))
				_spawn_popup(t2.cell, "中毒-%d" % cured, Color(0.42, 0.90, 0.52), 0, 20)
				notes.append("%s 中毒程度减少 %d" % [String(t2.get("name", "")), cured])
			else:
				notes.append("%s 解毒无效（%s）" % [String(t2.get("name", "")), String(res2.get("reason", ""))])
		else:
			_play_unit_eft(cell, 36, 0.84, -1.0, true)
			notes.append("所选格无同阵营目标")
	elif kind == "poison":
		var poi_bonus: int = _poi_bonus_for(actor_pid)
		var poi_fx_played: bool = false
		var t3: Dictionary = _unit_at(cell)
		if not t3.is_empty() and String(t3.get("team", "")) != String(actor.get("team", "")):
			var res3: Dictionary = Rules.exec_poison(actor, t3, {
				"poi_bonus": poi_bonus, "base": _event_base(),
			})
			if bool(res3.get("ok", false)):
				_play_unit_eft(t3.cell, 30, 0.90, -1.0, true)
				poi_fx_played = true
				var added := int(res3.get("added", 0))
				if added != 0:
					_spawn_popup(t3.cell, "中毒+%d" % added, Color(0.52, 0.92, 0.42), 0, 20)
				notes.append("%s 中毒 +%d" % [String(t3.get("name", "")), added])
				if _match_id(actor_pid, 2) and int(actor.get("aux_equip", -1)) == 207:
					_war_qxht[int(t3.get("person_id", -1))] = 1
		elif _match_bz(actor_pid, 9):
			pass
		else:
			notes.append("所选格无敌方目标")
		if _match_bz(actor_pid, 9):
			for u2 in units:
				if not bool(u2.get("alive", false)) or String(u2.get("team", "")) != String(actor.get("team", "")):
					continue
				var uc2: Vector2i = u2.cell
				if absi(uc2.x - cell.x) > 3 or absi(uc2.y - cell.y) > 3:
					continue
				var res4: Dictionary = Rules.exec_poison(actor, u2, {
					"poi_bonus": poi_bonus, "base": _event_base(),
				})
				if bool(res4.get("ok", false)) and int(res4.get("added", 0)) != 0:
					_play_unit_eft(uc2, 30, 0.88, -1.0, true)
					poi_fx_played = true
					_spawn_popup(uc2, "中毒+%d" % int(res4.get("added", 0)), Color(0.52, 0.92, 0.42), 1, 18)
		if not poi_fx_played:
			_play_unit_eft(cell, 30, 0.84, -1.0, true)
	Rules.apply_command_cost(actor)
	if _status_label != null:
		var act_txt := "；".join(notes) if not notes.is_empty() else "未命中有效目标"
		_status_label.text = "%s 施展%s：%s（体力 -%d）" % [
			actor.name, String({"doctor": "医疗", "dec_poison": "解毒", "poison": "用毒"}.get(kind, kind)),
			act_txt, 2 + (4 if bool(actor.get("is_party", false)) else 0)]
	_finish_actor(0.0)

## 查看：原版 War_ViewMenu → MapWatch 全图移动光标查看人物；不消耗行动
## src: dream_v2_zh.lua:168915-168924 / 185755-185766
func _do_view() -> void:
	if _actor.is_empty() or not bool(_actor.get("alive", false)):
		return
	if _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	_mode = "view"
	_close_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_close_skill_menu()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_clear_command_state()
	_release_ui_focus()
	if _status_label != null:
		_status_label.text = "查看模式：方向键/鼠标移动光标查看角色，左键查看天赋详情，右键/Esc/Enter 返回"
		if MobileUI.active:
			_status_label.text = "点选角色查看天赋详情 · 点返回退出"

func _exit_view() -> void:
	if _mode != "view":
		return
	_mode = "idle"
	_open_menu()
	if not _actor.is_empty() and _status_label != null:
		_status_label.text = "%s 返回行动菜单" % _actor.name

func _view_status_text(u: Dictionary) -> String:
	if u.is_empty():
		return "查看：空位 (%d, %d)" % [_hover_cell.x, _hover_cell.y]
	var base_txt_nz: String = "查看：%s（%s）生命 %d/%d · 内力 %d/%d · 体力 %d · 受伤 %d · 中毒 %d · 攻 %d 防 %d 轻 %d" % [
		String(u.get("name", "")), "我方" if String(u.get("team", "")) == "ally" else "敌方",
		int(u.get("hp", 0)), int(u.get("max_hp", 0)), int(u.get("mp", 0)), int(u.get("mp_max", 0)),
		int(u.get("stamina", 0)), int(u.get("hurt_deg", 0)), int(u.get("poison_deg", 0)),
		int(u.get("atk", 0)), int(u.get("def", 0)), int(u.get("agi", 0))]
	# Round 92：乾坤聚气层数（src: 116639-116640）
	var qkjq_nz: int = int(u.get("qkjq", 0))
	if qkjq_nz > 0:
		base_txt_nz += " · 乾坤聚气 %d 层" % qkjq_nz
	return base_txt_nz

## 背包：save_state.inventory 即原版 JY.Base 物品N / 物品数量N 的 34 槽口径。
func _carried_items(_props: Dictionary) -> Array:
	return []

func _init_battle_inventory() -> void:
	_battle_inventory = []
	if _request.get("inventory", null) is Array:
		# 事件上下文 Base 物品N/物品数量N 口径（战斗内消耗会后写回 ctx，见 EventBattleBridge._apply_inventory）
		for entry in _request.get("inventory", []):
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			_battle_inventory.append({"id": str(entry.get("id", "")), "count": int(entry.get("count", 0))})
		return
	for entry in ContentDB.get_inventory():
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = entry.duplicate()
		_battle_inventory.append(rec)

## 战术菜单（War_TacticsMenu）：蓄力 / 防御 / 等待 / 集中（src: dream_v2_zh.lua:140575-140629）
func _open_tactics_menu() -> void:
	if _actor.is_empty() or _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	if _tactics_panel == null:
		return
	_close_item_menu()
	_close_yungong_menu()
	_close_skill_menu()
	_tactics_panel.visible = true

func _close_tactics_menu() -> void:
	if _tactics_panel != null:
		_tactics_panel.visible = false

# ---------------- Round 13 运功（War_YunGongMenu：运行/停运内功与轻功） ----------------

func _open_yungong_menu() -> void:
	if _actor.is_empty() or _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	if _yungong_panel == null:
		return
	_close_item_menu()
	_close_tactics_menu()
	_close_skill_menu()
	_yungong_panel.visible = true
	_build_yungong_main()

func _close_yungong_menu() -> void:
	if _yungong_panel != null:
		_yungong_panel.visible = false

func _yungong_clear() -> void:
	if _yungong_list == null:
		return
	for c in _yungong_list.get_children():
		c.queue_free()

func _yungong_add_label(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(268, 0)
	_yungong_list.add_child(l)

func _yungong_add_button(text: String, cb: Callable, disabled: bool = false, active: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = disabled
	b.custom_minimum_size = Vector2(268, 30)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(b, "ink" if active else "normal", 10, 4)
	b.pressed.connect(cb)
	_yungong_list.add_child(b)
	return b

func _skill_display_by_id(sid: int) -> String:
	if sid <= 0:
		return "无"
	var sd: Dictionary = ContentDB.get_skill(str(sid))
	if sd.is_empty():
		return "武功#%d" % sid
	return ContentDB.display(sd.get("name", "武功#%d" % sid))

func _build_yungong_main() -> void:
	_yungong_clear()
	if _actor.is_empty():
		return
	_yungong_add_label("运功（状态切换不结束行动）")
	_yungong_add_label("主运内功：%s　主运轻功：%s" % [
		_skill_display_by_id(int(_actor.get("curr_ng", 0))),
		_skill_display_by_id(int(_actor.get("curr_qg", 0)))])
	_yungong_add_button("运行内功", _show_yungong_neigong_list)
	_yungong_add_button("停运内功", _stop_neigong)
	_yungong_add_button("运行轻功", _show_yungong_qinggong_list)
	_yungong_add_button("停运轻功", _stop_qinggong)
	if Rules.can_temp_neigong(_actor, _event_base()):
		_yungong_add_button("临运内功", _show_yungong_linyun_list)
	_yungong_add_button("返回", _close_yungong_menu, false, true)

func _show_yungong_neigong_list() -> void:
	_yungong_clear()
	if _actor.is_empty():
		return
	_yungong_add_label("运行内功（消耗 200 内力 / 2 体力，不结束行动）")
	var a_pid: int = int(_actor.get("person_id", -1))
	var base := _event_base()
	var cur_ng: int = int(_actor.get("curr_ng", 0))
	var shown := 0
	for sk_v in _actor.get("skills_list", []):
		if not (sk_v is Dictionary):
			continue
		var sk: Dictionary = sk_v
		var sid := int(sk.get("id", 0))
		if sid <= 0:
			continue
		var sd: Dictionary = sk.get("dict", {}) if sk.get("dict", null) is Dictionary else {}
		var wt: int = Rules.skill_jy_int(sd, "武功类型", 0)
		if wt != 12 and wt != 13:
			continue
		var can: bool = Rules.can_run_neigong(a_pid, sid, sd, base)
		var mark := "▶ " if sid == cur_ng else ""
		var tag := "" if can else "（不可运行）"
		_yungong_add_button("%s%s%s" % [mark, String(sk.get("name", "武功#%d" % sid)), tag],
			_run_neigong.bind(sid), not can, sid == cur_ng)
		shown += 1
	if shown == 0:
		_yungong_add_label("未习得任何可运行的内功")
	_yungong_add_button("返回", _build_yungong_main, false, true)

func _show_yungong_qinggong_list() -> void:
	_yungong_clear()
	if _actor.is_empty():
		return
	_yungong_add_label("运行轻功（普通消耗 10 体力并结束行动；ID14 / 标准10 消耗 5 体力且不结束行动）")
	var a_pid: int = int(_actor.get("person_id", -1))
	var base := _event_base()
	var cur_qg: int = int(_actor.get("curr_qg", 0))
	var tf_qg: int = int(_actor.get("tf_qg", 0))
	var shown := 0
	for sk_v in _actor.get("skills_list", []):
		if not (sk_v is Dictionary):
			continue
		var sk: Dictionary = sk_v
		var sid := int(sk.get("id", 0))
		if sid <= 0:
			continue
		var sd: Dictionary = sk.get("dict", {}) if sk.get("dict", null) is Dictionary else {}
		var wt: int = Rules.skill_jy_int(sd, "武功类型", 0)
		if wt != 11:
			continue
		var can: bool = Rules.can_run_qinggong(a_pid, sid, sd, tf_qg, base)
		var mark := "▶ " if sid == cur_qg else ""
		var tag := "" if can else "（不可运行）"
		_yungong_add_button("%s%s%s" % [mark, String(sk.get("name", "武功#%d" % sid)), tag],
			_run_qinggong.bind(sid), not can, sid == cur_qg)
		shown += 1
	if shown == 0:
		_yungong_add_label("未习得任何可运行的轻功")
	_yungong_add_button("返回", _build_yungong_main, false, true)

## 临运内功（ID64 · 左右互搏中临时切换主运内功；src: 140318-140328 / 140544-140572）
func _show_yungong_linyun_list() -> void:
	_yungong_clear()
	if _actor.is_empty():
		return
	_yungong_add_label("临运内功（左右互搏中临时切换，行动结束恢复原主运内功）")
	var a_pid: int = int(_actor.get("person_id", -1))
	var base := _event_base()
	var cur_ng: int = int(_actor.get("curr_ng", 0))
	var shown := 0
	for sk_v in _actor.get("skills_list", []):
		if not (sk_v is Dictionary):
			continue
		var sk: Dictionary = sk_v as Dictionary
		var sid := int(sk.get("id", 0))
		if sid <= 0 or sid == 91 or sid == 152:
			continue
		var sd: Dictionary = sk.get("dict", {}) if sk.get("dict", null) is Dictionary else {}
		var wt: int = Rules.skill_jy_int(sd, "武功类型", 0)
		if wt != 12 and wt != 13:
			continue
		if Rules.match_bz(a_pid, 6, base) and (sid == 106 or sid == 107 or sid == 108):
			continue
		var mark := "▶ " if sid == cur_ng else ""
		_yungong_add_button("%s%s" % [mark, String(sk.get("name", "武功#%d" % sid))],
			_run_linyun_neigong.bind(sid), sid == cur_ng, false)
		shown += 1
	if shown == 0:
		_yungong_add_label("无可临运的内功")
	_yungong_add_button("返回", _build_yungong_main, false, true)

func _run_linyun_neigong(skill_id: int) -> void:
	if _actor.is_empty():
		return
	var res: Dictionary = Rules.swap_temp_neigong(_actor, skill_id, _event_base())
	if not bool(res.get("ok", false)):
		if _status_label != null:
			_status_label.text = "%s 无法临运该内功" % _actor.name
		_close_yungong_menu()
		_open_menu()
		return
	_recalc_unit_speed(_actor)
	_replay_record_event("yungong", {"pid": int(_actor.get("person_id", -1)), "op": "linyun", "skill_id": skill_id})
	var sk_nm := _skill_display_by_id(skill_id)
	_play_unit_eft(_actor.cell, 9, 0.88, -1.0, false)
	_spawn_popup(_actor.cell, "临运·%s" % sk_nm, Color(0.82, 0.76, 0.98), 0, 20)
	if _status_label != null:
		_status_label.text = "%s 临运内功「%s」（行动结束恢复）" % [_actor.name, sk_nm]
	_close_yungong_menu()
	_open_menu()

func _run_neigong(skill_id: int) -> void:
	if _actor.is_empty():
		return
	var cur_ng: int = int(_actor.get("curr_ng", 0))
	if skill_id == cur_ng:
		if _status_label != null:
			_status_label.text = "%s 已运此内功无需重复运功" % _actor.name
		_close_yungong_menu()
		_open_menu()
		return
	var mp_b: int = int(_actor.get("mp", 0))
	var st_b: int = int(_actor.get("stamina", 0))
	_actor["mp"] = maxi(0, mp_b - 200)
	_actor["stamina"] = clampi(st_b - 2, 0, 100)
	_actor["curr_ng"] = skill_id
	var rp_v: Variant = _actor.get("raw_props", {})
	if rp_v is Dictionary:
		(rp_v as Dictionary)["主运内功"] = skill_id
	_recalc_unit_speed(_actor)
	_replay_record_event("yungong", {"pid": int(_actor.get("person_id", -1)), "op": "run_ng", "skill_id": skill_id})
	var sk_nm := _skill_display_by_id(skill_id)
	_play_unit_eft(_actor.cell, 9, 0.88, -1.0, false)
	_spawn_popup(_actor.cell, "内功·%s" % sk_nm, Color(0.82, 0.76, 0.98), 0, 20)
	if _status_label != null:
		_status_label.text = "%s 运行内功「%s」：内力 %+d，体力 %+d" % [
			_actor.name, sk_nm, int(_actor["mp"]) - mp_b, int(_actor["stamina"]) - st_b]
	_close_yungong_menu()
	_open_menu()

func _stop_neigong() -> void:
	if _actor.is_empty():
		return
	_actor["curr_ng"] = 0
	var rp_v: Variant = _actor.get("raw_props", {})
	if rp_v is Dictionary:
		(rp_v as Dictionary)["主运内功"] = 0
	_recalc_unit_speed(_actor)
	_replay_record_event("yungong", {"pid": int(_actor.get("person_id", -1)), "op": "stop_ng", "skill_id": 0})
	if _status_label != null:
		_status_label.text = "%s 停止了运行主内功" % _actor.name
	_close_yungong_menu()
	_open_menu()

func _run_qinggong(skill_id: int) -> void:
	if _actor.is_empty():
		return
	var cur_qg: int = int(_actor.get("curr_qg", 0))
	if skill_id == cur_qg:
		if _status_label != null:
			_status_label.text = "%s 已运此轻功无需重复运功" % _actor.name
		_close_yungong_menu()
		_open_menu()
		return
	var pid: int = int(_actor.get("person_id", -1))
	var base := _event_base()
	var special: bool = Rules.match_id(pid, 14, base) or Rules.match_bz(pid, 10, base)
	var cost: int = 5 if special else 10
	var st_b: int = int(_actor.get("stamina", 0))
	_actor["stamina"] = clampi(st_b - cost, 0, 100)
	_actor["curr_qg"] = skill_id
	var rp_v: Variant = _actor.get("raw_props", {})
	if rp_v is Dictionary:
		(rp_v as Dictionary)["主运轻功"] = skill_id
	# 轻功移动格数提升下回合生效（记入 pending，下次 _pick_actor 转为 active）
	_actor["qg_move_bonus_pending"] = Rules.qinggong_move_bonus(skill_id)
	_recalc_unit_speed(_actor)
	_replay_record_event("yungong", {"pid": int(_actor.get("person_id", -1)), "op": "run_qg", "skill_id": skill_id})
	var sk_nm := _skill_display_by_id(skill_id)
	_play_unit_eft(_actor.cell, 9, 0.88, -1.0, not special)
	_spawn_popup(_actor.cell, "轻功·%s" % sk_nm, Color(0.56, 0.86, 0.98), 0, 20)
	_close_yungong_menu()
	if special:
		# ID14 / 标准主角 10：仅耗 5 体力，不结束行动（ZYQG=0，回到行动菜单）
		if _status_label != null:
			_status_label.text = "%s 运行轻功「%s」：体力 %+d（不结束行动）" % [
				_actor.name, sk_nm, int(_actor["stamina"]) - st_b]
		_open_menu()
	else:
		if _status_label != null:
			_status_label.text = "%s 运行轻功「%s」：体力 %+d，本回合结束（下回合集气 +500）" % [
				_actor.name, sk_nm, int(_actor["stamina"]) - st_b]
		_finish_actor(500.0)

func _stop_qinggong() -> void:
	if _actor.is_empty():
		return
	_actor["curr_qg"] = 0
	var rp_v: Variant = _actor.get("raw_props", {})
	if rp_v is Dictionary:
		(rp_v as Dictionary)["主运轻功"] = 0
	_actor["qg_move_bonus_pending"] = 0
	_recalc_unit_speed(_actor)
	_replay_record_event("yungong", {"pid": int(_actor.get("person_id", -1)), "op": "stop_qg", "skill_id": 0})
	if _status_label != null:
		_status_label.text = "%s 停止了运行主轻功" % _actor.name
	_close_yungong_menu()
	_open_menu()

## 物品菜单：只列 类型 1/3/4（src: dream_v2.lua:168934-168952 War_ThingMenu 的过滤条件）
## 类型 4 暗器命中的是选格模式（War_UseAnqi），不按丹药/装备直接施效。
func _open_item_menu() -> void:
	if _actor.is_empty() or _item_panel == null:
		return
	if _zyhb_state == 2:
		if _status_label != null:
			_status_label.text = "%s 左右互搏再动不可使用物品" % _actor.name
		return
	_close_tactics_menu()
	_close_yungong_menu()
	_clear_item_list()
	var tip := Label.new()
	tip.text = "物品（可选 %d 项）" % _battle_inventory.size()
	tip.add_theme_font_size_override("font_size", 13)
	tip.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	_item_list.add_child(tip)
	var shown := 0
	for entry in _battle_inventory:
		var item_id := str(entry.get("id", ""))
		var count := int(entry.get("count", 0))
		if item_id == "" or count <= 0:
			continue
		var item: Dictionary = ContentDB.get_item(item_id)
		if item.is_empty() or not Rules.item_usable(item):
			continue
		var eff: Dictionary = Rules.item_effect(item)
		var kind_raw: int = int(item.get("kind_raw", 0))
		var b := Button.new()
		if kind_raw == 4:
			var prof: Dictionary = Rules.anqi_profile(item)
			var tag := "伤害%d" % absi(int(prof.get("life", 0)))
			if int(prof.get("poison", 0)) > 0:
				tag += " 毒%d" % int(prof.get("poison", 0))
			b.text = "%s ×%d（%s）" % [ContentDB.display(item.get("name", item_id)), count, tag]
			b.pressed.connect(_start_anqi_from_menu.bind(item_id))
		elif kind_raw == 3:
			var jy_p: Variant = item.get("jy", {})
			var eff2 := eff.duplicate()
			if jy_p is Dictionary:
				eff2["hp"] = int((jy_p as Dictionary).get("加生命", eff2.get("hp", 0)))
				eff2["mp"] = int((jy_p as Dictionary).get("加内力", eff2.get("mp", 0)))
				eff2["stamina"] = int((jy_p as Dictionary).get("加体力", eff2.get("stamina", 0)))
			b.text = "%s ×%d%s" % [ContentDB.display(item.get("name", item_id)), count, _effect_text(eff2)]
			b.pressed.connect(_start_pill_from_menu.bind(item_id))
		else:
			var slot_type := int(_resolve_thing_dict(int(item_id)).get("装备类型", -1))
			var slot_name: String = ["兵器", "防具", "辅助装备"][slot_type] if slot_type in [0, 1, 2] else "装备"
			b.text = "%s ×%d（%s）" % [ContentDB.display(item.get("name", item_id)), count, slot_name]
			b.pressed.connect(_start_equip_from_menu.bind(item_id))
		b.custom_minimum_size = Vector2(248, 30)
		b.add_theme_font_size_override("font_size", 13)
		UITheme.style_sw_button(b, "normal", 10, 4)
		_item_list.add_child(b)
		shown += 1
	if shown == 0:
		var empty := Label.new()
		empty.text = "背包内无 类型 1/3/4 的物品"
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
		_item_list.add_child(empty)
	var back := Button.new()
	back.text = "返回"
	back.custom_minimum_size = Vector2(248, 30)
	back.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(back, "celadon", 10, 4)
	back.pressed.connect(_close_item_menu)
	_item_list.add_child(back)
	_item_panel.visible = true

func _effect_text(eff: Dictionary) -> String:
	var parts := PackedStringArray()
	if int(eff.get("hp", 0)) != 0:
		parts.append("生命%+d" % int(eff.get("hp", 0)))
	if int(eff.get("mp", 0)) != 0:
		parts.append("内力%+d" % int(eff.get("mp", 0)))
	if int(eff.get("stamina", 0)) != 0:
		parts.append("体力%+d" % int(eff.get("stamina", 0)))
	if parts.is_empty():
		return ""
	return "（%s）" % " ".join(parts)

## UseThing_Type1 / SelectTeamMenu：战斗换装可指定队伍中的任一人物。
func _clear_item_list() -> void:
	for child in _item_list.get_children():
		_item_list.remove_child(child)
		child.queue_free()
	var scroll := _item_list.get_parent() as ScrollContainer
	if scroll != null:
		scroll.scroll_vertical = 0

func _equip_menu_button(label: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size = Vector2(248, 30)
	button.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(button, "normal", 10, 4)
	button.pressed.connect(callback)
	_item_list.add_child(button)

func _start_equip_from_menu(item_id: String) -> void:
	if _actor.is_empty() or Game == null or Game.event_ctx == null:
		return
	var ctx := Game.event_ctx
	_clear_item_list()
	var tip := Label.new()
	tip.text = "谁要配备%s？" % ctx.thing_name(int(item_id))
	_item_list.add_child(tip)
	for slot in range(1, EventContext.TEAM_NUM + 1):
		var pid := ctx.party_at(slot)
		if pid >= 0 and int(ctx.person(pid).get("生命", -1)) >= 0:
			_equip_menu_button(ctx.person_name(pid), _choose_equip_person.bind(item_id, pid))
	_equip_menu_button("返回", _open_item_menu)

func _battle_equipment_module() -> RefCounted:
	var use: RefCounted = load("res://scripts/items/use_thing.gd").new(Game.event_ctx, null)
	for u in units:
		use.person_views[int(u.get("person_id", -1))] = _battle_person_view(u)
	var module: RefCounted = load("res://scripts/items/use_thing_type1.gd").new()
	module.setup(use)
	return module

func _choose_equip_person(item_id: String, pid: int) -> void:
	var plan: Dictionary = _battle_equipment_module().equipment_plan(int(item_id), pid)
	if not bool(plan.get("value", false)):
		_status_label.text = String(plan.get("note", "此人不适合配备此物品"))
		_close_item_menu()
		return
	if bool(plan.get("choose_hand", false)):
		_clear_item_list()
		var tip := Label.new()
		tip.text = "请选择使用武器的手位"
		_item_list.add_child(tip)
		_equip_menu_button("主手", _equip_battle_person.bind(item_id, pid, "武器"))
		_equip_menu_button("副手", _equip_battle_person.bind(item_id, pid, "副手"))
	else:
		_equip_battle_person(item_id, pid)

## 168954–168965：成功装备消耗本次行动，132 装辅助和 588 装备任意物品不结束行动。
func _equip_battle_person(item_id: String, pid: int, hand: String = "武器") -> void:
	if _actor.is_empty() or Game == null or Game.event_ctx == null:
		return
	var present := false
	for entry in _battle_inventory:
		if str(entry.get("id", "")) == item_id and int(entry.get("count", 0)) > 0:
			present = true
			break
	if not present:
		_close_item_menu()
		return
	var result: Dictionary = _battle_equipment_module().equip_for_person(int(item_id), pid, hand)
	_close_item_menu()
	if _status_label != null:
		_status_label.text = String(result.get("note", ""))
	if not bool(result.get("value", false)):
		return
	var changes: Dictionary = result.get("changes", {})
	for u in units:
		var uid := int(u.get("person_id", -1))
		if not changes.has(uid):
			continue
		var raw: Dictionary = u.get("raw_props", u)
		for slot in changes[uid]:
			raw[slot] = changes[uid][slot]
		var aliases := {"武器": "weapon", "副手": "offhand", "防具": "armor", "辅助装备": "aux_equip"}
		for slot in changes[uid]:
			if u.has(aliases[slot]) or slot == "辅助装备":
				u[aliases[slot]] = changes[uid][slot]
		_refresh_disarm_bonuses(u)
		if u.has("rates"):
			u["rates"] = Rules.calc_secondary_rates(_battle_person_view(u))
	var actor_pid := int(_actor.get("person_id", -1))
	var slot_type := int(result.get("slot_type", -1))
	_replay_capture(String(result.get("note", "")), {"kind": "equip", "item_id": int(item_id), "person_id": pid, "hand": hand})
	if _match_id(actor_pid, 588) or (slot_type == 2 and _match_id(actor_pid, 132)):
		_open_menu()
	else:
		_finish_actor(0.0)

## Round 56：AI 自动服丹走完整 Rules.apply_battle_pill（支持冰火/流血/内伤/Drug*/药罐子等）
func _ai_use_battle_pill(u: Dictionary, item_id: String) -> void:
	if u.is_empty():
		return
	if _actor.is_empty() or _actor != u:
		_actor = u
	_apply_battle_pill_to(u, item_id)

func _start_anqi_from_menu(item_id: String) -> void:
	_close_item_menu()
	var res: Dictionary = begin_anqi_item(item_id)
	if not bool(res.get("ok", false)) and _status_label != null:
		_status_label.text = String(res.get("note", "无法使用暗器"))

# ---------------- Round 14 战斗丹药（UseThing_Type3 战斗态） ----------------

func _pill_add_life_of(item: Dictionary) -> int:
	var jy_v: Variant = item.get("jy", {})
	if not (jy_v is Dictionary):
		return 0
	return int((jy_v as Dictionary).get("加生命", 0))

## UseThing_Type3 GAME_WMAP 守卫（src: dream_v2_zh.lua:30907-30915 / dream_flat.lua:28329-28345）：
## 14..25、305..307 原版直接返回 0，不扣物、不结算、不结束行动。
func _pill_id_forbidden_battle(item_id: String) -> bool:
	if not item_id.is_valid_int():
		return false
	var tid := int(item_id)
	return (tid >= 14 and tid <= 25) or (tid >= 305 and tid <= 307)

## 药罐子限制：加生命>0 且 WAR.TakePill>=8；标准主角 8 回天圣手与 WAR.Steal 状态不受限
func _pill_blocked_by_takepill(item: Dictionary) -> bool:
	if _pill_add_life_of(item) <= 0:
		return false
	if _take_pill < 8:
		return false
	if _actor.is_empty():
		return false
	if _match_bz(int(_actor.get("person_id", -1)), 8):
		return false
	if _war_steal:
		return false
	return true

func _start_pill_from_menu(item_id: String) -> void:
	if _actor.is_empty() or _actor.team != "ally" or _is_ai_controlled(_actor):
		return
	var item: Dictionary = ContentDB.get_item(item_id)
	if item.is_empty() or int(item.get("kind_raw", 0)) != 3:
		return
	_close_item_menu()
	if _pill_blocked_by_takepill(item):
		if _status_label != null:
			_status_label.text = "那位玩家，你不能再吃喽。再吃就成药罐子啦！"
		_open_menu()
		return
	if _pill_id_forbidden_battle(item_id):
		_open_menu()
		return
	if _match_id(int(_actor.get("person_id", -1)), 16):
		_enter_pill_mode(item_id)
		return
	_apply_battle_pill_to(_actor, item_id)

## 胡青牛（ID16）可让 8 格内同阵营单位服药（War_CalMoveStep(CurID,8,1)）
func _enter_pill_mode(item_id: String) -> void:
	if _actor.is_empty():
		return
	_pill_item_id = item_id
	_mode = "pill"
	_range_cells = _compute_command_range(_actor, 8)
	_command_cells = {}
	for u in units:
		if bool(u.get("alive", false)) and String(u.get("team", "")) == String(_actor.get("team", "")) and _range_cells.has(u.cell):
			_command_cells[u.cell] = true
	_close_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_close_skill_menu()
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_release_ui_focus()
	var first_cell := Vector2i(-1, -1)
	for cv in _command_cells.keys():
		if cv is Vector2i:
			first_cell = cv
			break
	if first_cell.x < 0:
		first_cell = _actor.cell
	_hover_cell = first_cell
	_hover_unit = _unit_at(first_cell)
	_cam_target = cell_world(first_cell)
	if _status_label != null:
		_status_label.text = "%s 备药「%s」：选择 8 格内同阵营目标服药（右键/Esc 返回）" % [
			_actor.name, ContentDB.display(ContentDB.get_item(item_id).get("name", item_id))]

## Round 57：justice()/evil() 正邪线计数（src: 32614/32659 单机分支；同 event_runner._line_count）
## 入战即缓存，保证开场集气、面板、连击暴击等只读 base 的规则也使用真实路线数。
func _capture_battle_line_counts() -> void:
	_battle_routes.clear()
	_battle_routes = _battle_line_counts()
	if Game != null and Game.event_ctx != null:
		Game.event_ctx.base["正线数量"] = int(_battle_routes.get("justice", 0))
		Game.event_ctx.base["邪线数量"] = int(_battle_routes.get("evil", 0))

func _battle_line_counts() -> Dictionary:
	if not _battle_routes.is_empty():
		return _battle_routes
	if Game == null or Game.event_ctx == null:
		return {"justice": 0, "evil": 0}
	var ctx = Game.event_ctx
	var flag_all: bool = int(ctx.get_s(10, 0, 9, 0)) == 1 or int(ctx.base.get("NetBattle", 0)) == 1
	var j: int = 0
	var e: int = 0
	for i in range(1, 15):
		if not (flag_all or ctx.has_item(143 + i)):
			continue
		var rep: int = int(ctx.attrib(400 + i, "声望"))
		if rep == 1:
			j += 1
		elif rep == 2:
			e += 1
	return {"justice": j, "evil": e}

## Lua 102065、102094：直接读取所属天书的人物路线记录，无需已经取得天书。
func _book_route_reputation(u: Dictionary) -> int:
	if Game == null or Game.event_ctx == null:
		return 0
	return int(Game.event_ctx.attrib(400 + int(u.get("book_affiliation", u.get("raw_props", {}).get("天书归属", 0))), "声望"))

## Round 59：主角内力性质（ZDDH==215 封穴免疫判定用；src: 111309-111319）
func _hero_neili_nature() -> int:
	if Game == null or Game.event_ctx == null:
		return -1
	return int(Game.event_ctx.attrib(0, "内力性质"))

func _apply_battle_pill_to(target: Dictionary, item_id: String) -> void:
	if _actor.is_empty() or target.is_empty():
		return
	var item: Dictionary = ContentDB.get_item(item_id)
	if item.is_empty():
		return
	var actor: Dictionary = _actor
	var lc_sc: Dictionary = _battle_line_counts()
	var res: Dictionary = Rules.apply_battle_pill(actor, target, item, {
		"base": _event_base(), "units": units, "steal": _war_steal, "amount": 1,
		"justice": int(lc_sc.get("justice", 0)), "evil": int(lc_sc.get("evil", 0)),
	})
	var life_add: int = _pill_add_life_of(item)
	_consume_one(item_id)
	if life_add > 0 and not _war_steal:
		_take_pill += 1
	_recalc_unit_speed(target)
	var d_v: Variant = res.get("delta", {})
	var delta: Dictionary = d_v as Dictionary if d_v is Dictionary else {}
	var tcell: Vector2i = target.cell
	var prow := 0
	if int(delta.get("hp", 0)) != 0:
		var dh: int = int(delta.get("hp", 0))
		_spawn_popup(tcell, "生命%+d" % dh, Color(0.42, 0.90, 0.52) if dh > 0 else Color(1.0, 0.42, 0.30), prow, 20)
		prow += 1
	if int(delta.get("mp", 0)) != 0:
		_spawn_popup(tcell, "内力%+d" % int(delta.get("mp", 0)), Color(0.36, 0.72, 0.98), prow, 20)
		prow += 1
	if int(delta.get("stamina", 0)) != 0:
		_spawn_popup(tcell, "体力%+d" % int(delta.get("stamina", 0)), Color(0.94, 0.78, 0.36), prow, 20)
		prow += 1
	if int(delta.get("hurt", 0)) != 0:
		_spawn_popup(tcell, "内伤%+d" % int(delta.get("hurt", 0)), Color(0.90, 0.68, 0.42), prow, 18)
		prow += 1
	if int(delta.get("poison", 0)) != 0:
		_spawn_popup(tcell, "中毒%+d" % int(delta.get("poison", 0)), Color(0.52, 0.92, 0.42), prow, 18)
		prow += 1
	if int(delta.get("ice", 0)) != 0:
		_spawn_popup(tcell, "冰封%+d" % int(delta.get("ice", 0)), Color(0.56, 0.84, 0.98), prow, 18)
		prow += 1
	if int(delta.get("burn", 0)) != 0:
		_spawn_popup(tcell, "灼烧%+d" % int(delta.get("burn", 0)), Color(1.0, 0.56, 0.24), prow, 18)
		prow += 1
	if int(delta.get("bleed", 0)) != 0:
		_spawn_popup(tcell, "流血%+d" % int(delta.get("bleed", 0)), Color(0.92, 0.36, 0.44), prow, 18)
		prow += 1
	var drug_v: Variant = res.get("drug", {})
	if drug_v is Dictionary and String((drug_v as Dictionary).get("code", "")) != "":
		var dcode: String = String((drug_v as Dictionary).get("code", ""))
		var dval: int = int((drug_v as Dictionary).get("value", 0))
		_spawn_popup(tcell, "%s·%d" % [String(Rules.DRUG_NAMES.get(dcode, dcode)), dval], Color(0.82, 0.76, 0.98), prow, 18)
	var lines_v: Variant = res.get("lines", [])
	var parts := PackedStringArray()
	var baotai_reversed: bool = false
	if lines_v is Array:
		var arr: Array = lines_v as Array
		for i in range(1, arr.size()):
			var line_s: String = String(arr[i])
			parts.append(line_s)
			if line_s.contains("豹胎易筋丸"):
				baotai_reversed = true
	if baotai_reversed:
		var bt_cell: Vector2i = tcell
		var bt_base: Dictionary = _event_base()
		for u_bt in units:
			if u_bt is Dictionary and bool((u_bt as Dictionary).get("alive", false)) \
					and String((u_bt as Dictionary).get("team", "")) != String(actor.get("team", "")) \
					and Rules.match_id(int((u_bt as Dictionary).get("person_id", -1)), 71, bt_base):
				bt_cell = (u_bt as Dictionary).cell
				break
		_play_unit_eft(bt_cell, 92, 0.88, -1.0, true)
		_spawn_popup(bt_cell, "豹胎易筋丸", Color(0.86, 0.42, 0.92), 2, 22)
	if _status_label != null:
		_status_label.text = "%s 服用 %s：%s" % [
			String(actor.get("name", "")), ContentDB.display(item.get("name", item_id)),
			"；".join(parts) if not parts.is_empty() else "无可见变化"]
	_finish_actor(0.0)

## 战斗态 UseThing_Type3 入口（由 use_thing_type3.run 在 status==5 时调用）
func begin_pill_item(item_id: String) -> Dictionary:
	if _actor.is_empty() or not bool(_actor.get("alive", false)):
		return {"ok": false, "value": 0, "note": "丹药：当前没有可行动的角色"}
	if _actor.team != "ally" or _is_ai_controlled(_actor):
		return {"ok": false, "value": 0, "note": "丹药需要手动操控的我方角色"}
	var item_int := int(item_id) if item_id.is_valid_int() else -1
	var item: Dictionary = ContentDB.get_item(str(item_int)) if item_int >= 0 else {}
	if item.is_empty() or int(item.get("kind_raw", 0)) != 3:
		return {"ok": false, "value": 0, "note": "物品 #%s 不是丹药（类型3）" % item_id}
	var cnt := 0
	for entry in _battle_inventory:
		if str(entry.get("id", "")) == str(item_int):
			cnt = int(entry.get("count", 0))
			break
	if cnt <= 0:
		return {"ok": false, "value": 0, "note": "本场背包没有可用的丹药「%s」" % ContentDB.display(item.get("name", item_id))}
	if _pill_blocked_by_takepill(item):
		return {"ok": true, "value": 0, "note": "那位玩家，你不能再吃喽。再吃就成药罐子啦！"}
	if _pill_id_forbidden_battle(str(item_int)):
		return {"ok": true, "value": 0, "note": "战斗态 GAME_WMAP 守卫：物品 #%d 属 14..25 / 305..307，原版 UseThing_Type3 直接返回 0（不扣物、不结算、不结束行动）" % item_int}
	if _match_id(int(_actor.get("person_id", -1)), 16):
		_enter_pill_mode(str(item_int))
		return {"ok": true, "value": 1, "note": "胡青牛：已进入服药目标选择"}
	_apply_battle_pill_to(_actor, str(item_int))
	return {"ok": true, "value": 1, "note": "战斗态丹药「%s」已结算（不额外扣物，由本函数内部消耗）" % ContentDB.display(item.get("name", item_id))}

## 供 UseThingEffect 战斗分支调用：按人物编号应用丹药效果（不扣物品）
func apply_pill_effect_by_pid(item_id: String, pid: int, amount: int = 1) -> Dictionary:
	var item_int := int(item_id) if item_id.is_valid_int() else -1
	var item: Dictionary = ContentDB.get_item(str(item_int)) if item_int >= 0 else {}
	if item.is_empty() or int(item.get("kind_raw", 0)) != 3:
		return {"ok": false, "value": null, "note": "物品 #%s 不是丹药（类型3）" % item_id, "lines": [], "text": ""}
	var target: Dictionary = {}
	for u in units:
		if bool(u.get("alive", false)) and int(u.get("person_id", -999)) == pid:
			target = u
			break
	if target.is_empty():
		return {"ok": false, "value": null, "note": "战场中没有人物编号 %d 的存活单位" % pid, "lines": [], "text": ""}
	var actor: Dictionary = _actor if not _actor.is_empty() else target
	var lc_sc2: Dictionary = _battle_line_counts()
	var res: Dictionary = Rules.apply_battle_pill(actor, target, item, {
		"base": _event_base(), "units": units, "steal": _war_steal, "amount": maxi(1, amount),
		"justice": int(lc_sc2.get("justice", 0)), "evil": int(lc_sc2.get("evil", 0)),
	})
	return {
		"ok": true, "value": 1, "note": String(res.get("text", "")),
		"lines": res.get("lines", []), "text": String(res.get("text", "")),
	}

## Lua 110284–110441, 171259–171297. 同段只得一物，只有137当场使用。
func _steal_carried_after_hit(actor: Dictionary, target: Dictionary, skill_id: int, state: Dictionary = {}) -> void:
	if skill_id not in [175, 136, 137] or actor.is_empty() or target.is_empty() or state.has("rob"):
		return
	if String(actor.get("team", "")) == String(target.get("team", "")):
		return
	var base: Dictionary = _event_base()
	var apid: int = int(actor.get("person_id", -1))
	if skill_id == 137:
		var rp_a: Dictionary = actor.get("raw_props", {}) if actor.get("raw_props", null) is Dictionary else {}
		if not Rules.match_id(apid, 131, base) or not Rules.match_zj(apid, base) or int(rp_a.get("六如觉醒", actor.get("六如觉醒", actor.get("liuru_awake", 0)))) != 1:
			return
	var allow_special := skill_id == 136 and (int(base.get("畅想", -1)) == 131 or Rules.match_zj(int(target.get("person_id", -1)), base))
	var rp_t: Dictionary = target.get("raw_props", target) if target.get("raw_props", null) is Dictionary else target
	var picked_slot: int = -1
	var picked_tid: int = -1
	# 110337–110370。出招文字在本段生效，抽中空槽时最多重试两次。
	var tries := 3 if actor.get("特效文字3") or bool(state.get("rob_submove", false)) else 1
	for attempt in range(tries):
		var slot := int(actor.get("steal_slot_override", -1))
		if slot < 1 or slot > 4:
			slot = randi_range(1, 4)
		var tid := int(rp_t.get("携带物品%d" % slot, -1))
		if tid < 0 or int(rp_t.get("携带物品数量%d" % slot, 0)) <= 0:
			continue
		for sl in range(1, 5):
			var candidate := int(rp_t.get("携带物品%d" % sl, -1))
			if candidate < 0 or int(rp_t.get("携带物品数量%d" % sl, 0)) <= 0:
				continue
			if int(ContentDB.get_item(str(candidate)).get("kind_raw", 0)) in [1, 2]:
				tid = candidate
				slot = sl
				break
		if tid in [118, 237] and not allow_special:
			return
		picked_tid = tid
		picked_slot = slot
		break
	if picked_tid < 0:
		return
	state["rob"] = picked_tid
	if int(target.get("rage", 0)) < Rules.RAGE_MAX:
		state["rob_rage"] = 20 + randi_range(1, 5)
	var new_cnt: int = maxi(0, int(rp_t.get("携带物品数量%d" % picked_slot, 0)) - 1)
	rp_t["携带物品数量%d" % picked_slot] = new_cnt
	if new_cnt <= 0:
		rp_t["携带物品%d" % picked_slot] = -1
	var it_p: Dictionary = ContentDB.get_item(str(picked_tid))
	var iname: String = ContentDB.display(it_p.get("name", "物品#%d" % picked_tid))
	var jy_p: Dictionary = it_p.get("jy", {}) if it_p.get("jy", null) is Dictionary else {}
	var add_life_p: int = int(jy_p.get("加生命", 0))
	var max_hp_p: int = maxi(1, int(actor.get("max_hp", 1)))
	var used_now: bool = false
	if skill_id != 137:
		_battle_gain_item(picked_tid, 1)
	elif picked_tid >= 28 and picked_tid <= 35:
		# 171259–171268: use the stolen projectile immediately. The enclosing hit
		# handles death/revival, so do not finalize the target a second time.
		if int(target.get("hp", 0)) > 0:
			var thrown := Rules.exec_anqi(actor, target, Rules.anqi_profile(it_p), randi_range(1,3), {"base":base,"warid":_battle_war_id})
			state["stolen_anqi"] = int(thrown.get("damage",0))
			_spawn_popup(target.cell, "暗器 -%d" % int(state.stolen_anqi), Color("ffac75"), 1, 21)
			_recalc_unit_speed(target)
	elif add_life_p > 0 and int(actor.get("hp", 0)) < int(float(max_hp_p) * 0.3):
		Rules.apply_battle_pill(actor, actor, it_p, {"base": base, "units": units, "steal": true, "amount": 1})
		used_now = true
	else:
		_battle_gain_item(picked_tid, 1)
	_spawn_popup(actor.cell, "顺手牵羊·%s%s" % [iname, "（服用）" if used_now else ""],
		Color(0.98, 0.78, 0.36), 2, 22)
	if _status_label != null:
		_status_label.text = "%s 偷取了 %s 的 %s%s" % [
			String(actor.get("name", "")), String(target.get("name", "")), iname,
			"并当场服用" if used_now else ""]

func _battle_gain_item(tid: int, count: int = 1) -> void:
	if tid < 0 or count <= 0:
		return
	if Game != null and Game.event_ctx != null:
		var ctx: Variant = Game.event_ctx
		var slot: int = int(ctx.bag_slot_of(tid))
		if slot > 0:
			ctx.set_bag_at(slot, tid, int(ctx.bag_count_at(slot)) + count)
			return
		for i in range(1, int(ctx.MY_THING_NUM) + 1):
			if int(ctx.bag_id_at(i)) < 0:
				ctx.set_bag_at(i, tid, count)
				return
	for entry in _battle_inventory:
		if typeof(entry) == TYPE_DICTIONARY and str(entry.get("id", "")) == str(tid):
			entry["count"] = int(entry.get("count", 0)) + count
			return
	_battle_inventory.append({"id": str(tid), "count": count})

## Round 83：73 琴曲光环 QPXG/QPSX（清心普善 225 → 全队 QPXG=1；笑傲江湖 226 → 全队 QPXG=2；70 时序；
## src: 131507-131610 / 174730-174737）
func _apply_qpxg_aura(actor: Dictionary, skill_id: int, combined := false) -> void:
	var base := _event_base()
	if skill_id != 73 or actor.is_empty() or not Rules.match_id(Rules._unit_pid(actor), 73, base):
		return
	var rp_a: Dictionary = actor.get("raw_props", {}) if actor.get("raw_props", null) is Dictionary else {}
	var aux: int = int(rp_a.get("辅助装备", actor.get("aux_equip", -1)))
	if aux != 225 and aux != 226:
		return
	var own: int = int(actor.get("qpxg", 0))
	# 131617–131662。合击增益独立判定，琴曲尚未结束时也可追加。
	if aux == 226 and combined:
		for u in units:
			if u is Dictionary and u.get("team") == actor.get("team") and bool(u.get("alive", false)):
				u["xajh"] = 1
	if aux == 225 and own == 1:
		return
	if aux == 226 and own == 2:
		return
	if aux == 225:
		actor["effect_text1"] = "清心普善"
		var q1: int = int(actor.get("qqsh1", rp_a.get("qqsh1", 0)))
		if q1 == 1 and Rules.passive_jlsd(actor, 0, 20, base, int(actor.get("qpxg_roll100", -1))):
			actor["qqsh2"] = 2
			_spawn_popup(actor.cell, "菩提清心", Color(0.86, 0.94, 1.0), 1, 20)
	else:
		actor["effect_text1"] = "笑傲江湖"
	actor["txdh"] = 89
	var qv: int = 1 if aux == 225 else 2
	var ateam: String = String(actor.get("team", ""))
	for uv in units:
		if not (uv is Dictionary):
			continue
		var u: Dictionary = uv
		if String(u.get("team", "")) != ateam or not bool(u.get("alive", false)):
			continue
		u["qpxg"] = qv
		u["qpsx"] = 70
		if aux == 225:
			u["hurt_deg"] = 0 # 131603。随后针对35号的分支重复清零。
	if _status_label != null:
		_status_label.text = "%s 奏响「%s」：全队 QPXG=%d（70 时序）" % [
			String(actor.get("name", "")), String(actor.get("effect_text1", "")), qv]

func _consume_one(item_id: String) -> void:
	for entry in _battle_inventory:
		if str(entry.get("id", "")) == item_id:
			var c := int(entry.get("count", 0))
			if c > 0:
				entry["count"] = c - 1
			return

func _close_item_menu() -> void:
	if _item_panel != null:
		_item_panel.visible = false

## 撤退：原版 War_Retreat 置 Rest/RWSW/killperson 并把该员标记为离场（src: dream_v2.lua:185794-185826）
func _do_retreat() -> void:
	if _actor.is_empty() or not Rules.can_retreat(_actor, _event_base()):
		return
	if not SpecialRules.can_retreat_in_war(_battle_war_id):
		if _status_label != null:
			_status_label.text = "本场特殊战斗不可撤退！"
		return
	var who := String(_actor.name)
	_actor.alive = false
	_actor.retreated = true
	_actor["rwsw"] = 1
	_status_label.text = "%s 退出战斗（我方减员）" % who
	_replay_record_event("retreat", {"pid": int(_actor.get("person_id", -1))})
	_replay_capture("%s 撤退离场" % who, {"kind": "retreat"})
	_finish_actor(0.0)

func _finish_actor(reset_gauge: float) -> void:
	var aqing_chain := false
	# Round 35：斗转可控待玩家选择时，暂缓结束当前行动，等选择后继续
	if not _counter_control.is_empty():
		_counter_finish_gauge = reset_gauge
		return
	for changed in Rules.refresh_companions(units, _event_base(), _battle_war_id):
		_recalc_unit_speed(changed)
	if _melee_mode in [1, 2]:
		_melee_end_ai()
	# Round 33：左右互搏首行动结束 → 跳过全部行动结束效果，立即进入第二行动；
	# 第二行动结束才执行临运内功恢复/行动结束被动/QXHT/蓄力防御递减/怒气清零（src: 159499-159539 / 161983-161994）。
	if _actor.erase("_yin_stop_zyhb") and is_same(_actor, _zyhb_actor):
		_zyhb_state = 0
		_zyhb_actor = {}
		_actor["zyhb"] = 0
		_actor.erase("_zyhb_second")
	if not _actor.is_empty() and _zyhb_state != 0 and is_same(_actor, _zyhb_actor):
		var zyhb_foe_alive: bool = false
		for zu in units:
			if bool(zu.get("alive", false)) and String(zu.get("team", "")) != String(_actor.get("team", "")):
				zyhb_foe_alive = true
				break
		if _zyhb_state == 1 and bool(_actor.get("alive", false)) and zyhb_foe_alive:
			_begin_zyhb_second_action()
			return
		if _zyhb_state == 2 and bool(_actor.get("alive", false)):
			_zyhb_state = 0
			_zyhb_actor = {}
			_actor["zyhb"] = 0
			_actor.erase("_zyhb_second")
			_refresh_auto_buttons()
		else:
			_zyhb_state = 0
			_zyhb_actor = {}
			_actor["zyhb"] = 0
			_actor.erase("_zyhb_second")
			_refresh_auto_buttons()
	# 161058–161143。空智只能手动使用剩余步数，结束移动时不能再次触发。
	if _take_yin_move(reset_gauge):
		return
	if _actor.erase("_shaolin_attack") and bool(_actor.get("alive", false)) and not _is_ai_controlled(_actor):
		if _begin_aqing_end_move(reset_gauge, "少林绝学", false):
			return
	if not _actor.is_empty() and Rules.TalentAttack.aqing_take_move(Rules, _actor, _event_base()):
		if _begin_aqing_end_move(reset_gauge):
			return
	_actor.erase("_zyyd")
	# 159672、160037。左右互搏两个动作结束后才结清本回合。
	_yinjiu_hjcs = 0
	_flush_yanji_silver()
	Rules.xikuang_ready(_actor,units)
	if _jinhua_yinye(_actor,_event_base()):
		_play_unit_eft(_actor.cell, 91, 0.86, -1.0, false)
		_spawn_popup(_actor.cell,"金花银叶",Color.GOLD,1,20)
	if int(_actor.get("qxly", 0)) > 0:
		_actor["qxly"] -= 1
		if _actor["qxly"] <= 0: _actor.erase("qxly")
	# Round 92：行动结束复位 NZQK（src: 136784-136787，WAR.LDJX==0 时）
	if not _actor.is_empty():
		Rules.advance_tdq(_actor, _event_base())
	if not _actor.is_empty() and not bool(_actor.get("ldjx", false)):
		Rules.xtls_mark_redirect(_nzqk_state, units)
		Rules.nzqk_reset(_nzqk_state)
	_nzqk_mode_cur = 0
	_nzqk_control = {}
	_nzqk_cells = []
	var xdhq_extra: bool = false
	if not _actor.is_empty() and bool(_actor.get("xdhq2", false)):
		xdhq_extra = true
		_actor.erase("xdhq2")
	# Round 54：556 定身法 参悟26==1 瞬机，行动后立即再动（src: 159502-159515 / 161925-161936）
	if not _actor.is_empty() and bool(_actor.get("dsfsj", false)):
		xdhq_extra = true
		_actor.erase("dsfsj")
		_play_unit_eft(_actor.cell, 2, 0.88, -1.0, false)
		_spawn_popup(_actor.cell, "瞬机", Color(0.94, 0.86, 0.40), 2, 22)
	if not _actor.is_empty():
		if xdhq_extra:
			# Round 46：雪山飞狐 XDHQ2：行动后立即再动（Time=1005；其余人集气钳至 990）
			_actor.atb = ATB_MAX + 5.0
			for _ou_v in units:
				if _ou_v is Dictionary and _ou_v != _actor and bool((_ou_v as Dictionary).get("alive", false)):
					if float((_ou_v as Dictionary).get("atb", 0.0)) > 990.0:
						(_ou_v as Dictionary)["atb"] = 990.0
		else:
			var actor_atb_before := float(_actor.get("atb", ATB_MAX))
			var actor_atb_after := maxf(0.0, actor_atb_before - ATB_MAX) if reset_gauge == 0.0 else reset_gauge
			_actor.atb = actor_atb_after
			_start_atb_slide(_actor, actor_atb_before, actor_atb_after, "reset", 0, false)
		Rules.haoling_end_turn(_actor, units)
		# Round 34：心念合一行动态在整次行动结束后清除（src: 136789-136795）
		if _actor.has("xnh_active"):
			_actor.erase("xnh_active")
		if _actor.has("xnhyp"):
			_actor.erase("xnhyp")
		if _actor.has("_attack_interrupted"):
			_actor.erase("_attack_interrupted")
		if int(_actor.get("lhmz", 0)) > 0:
			Rules.nil_add_set(_actor, "lhmz", -1, 2) # Lua 161425–161430
		# Round 42：本次行动临时标记清理（src: 124697-124700 等价）
		for tf_key in ["ydpq", "chkp", "qdmz", "qzmz", "ws", "xyhq", "tz_xz"]:
			if _actor.has(tf_key):
				_actor.erase(tf_key)
		# Round 87：行动结束全局状态标记重置（原版 War_Fight_Sub 124672-124775；对全部单位执行，
		#   此前 rjdg/nqbz/tld/lxzq/jsyx/bfwg/qqsh3 等会跨行动残留）
		Rules.reset_action_states(_actor, units)
		# 原版 _t0[397] 是本次行动者，其他人保留各自的破绽次数与酒神秘踪层数。
		Rules.reset_weakspot_states([_actor])

		# Round 48：回溯 HUISUBUFF 在行动结束后清除（src: 160071-160076）
		if _actor.has("huisubuff"):
			_actor.erase("huisubuff")
		# Round 23：临运内功在行动结束恢复原主运内功（src: 159532-159538）
		Rules.restore_temp_neigong(_actor)
		if bool(_actor.get("_acted_in_rage", false)):
			_actor["rage"] = 0
			_actor.erase("_acted_in_rage")
		# Round 17：行动结束被动回复（罗汉伏魔功/九阳神功/混元功；src: 159572-159761）
		# Round 84：独孤九剑招式冷却全表 -1（src: 160756-161900）
		Rules.tick_jianzhao_cooldowns(_actor)
		if bool(_actor.get("alive", false)):
			var fy_regen: int = FangyuanSystemScript.tick_essence_regen(_actor, _event_base())
			if fy_regen > 0:
				var cur_mp_fy: int = int(_actor.get("mp", 0))
				var max_mp_fy: int = int(_actor.get("mp_max", cur_mp_fy))
				var gain_fy: int = mini(fy_regen, maxi(0, max_mp_fy - cur_mp_fy))
				if gain_fy > 0:
					_actor["mp"] = cur_mp_fy + gain_fy
					_spawn_popup(_actor.cell, "空窍真元+%d" % gain_fy, Color(0.32, 0.90, 0.72), 1, 18)
			var end_res: Dictionary = Rules.apply_end_action_passives(_actor, {"base": _event_base(), "units": units})
			var end_ev_v: Variant = end_res.get("events", [])
			if end_ev_v is Array and not (end_ev_v as Array).is_empty():
				var played_end_efts: Dictionary = {}
				for eev_v in (end_ev_v as Array):
					var eeft: int = FxMap.tick_event_eft(String(eev_v))
					if eeft >= 0 and not played_end_efts.has(eeft):
						played_end_efts[eeft] = true
						_play_unit_eft(_actor.cell, eeft, 0.86, -1.0, false)
				var ev_txt: String = "、".join(PackedStringArray(end_ev_v as Array))
				_spawn_popup(_actor.cell, ev_txt, Color(0.56, 0.92, 0.62), 2, 18)
				if _status_label != null:
					_status_label.text = "%s（%s）" % [String(_status_label.text), ev_txt]
				_recalc_unit_speed(_actor)
		# Round 20：七心海棠毒发（行动结束消费 WAR.QXHT 标记；src: 159834-159843）
		var qx_pid: int = int(_actor.get("person_id", -1))
		if int(_war_qxht.get(qx_pid, 0)) == 1:
			_war_qxht.erase(qx_pid)
			var qx_res: Dictionary = Rules.apply_qxht_trigger(_actor, {"base": _event_base()})
			if bool(qx_res.get("triggered", false)):
				var qx_dmg: int = int(qx_res.get("damage", 0))
				_spawn_popup(_actor.cell, "七心海棠中毒", Color(0.74, 0.30, 0.92), 2, 20)
				if _status_label != null:
					_status_label.text = "%s 七心海棠毒发 生命-%d" % [String(_actor.get("name", "")), qx_dmg]
				if int(_actor.get("hp", 0)) <= 0:
					_actor["alive"] = false
					_actor["death_t"] = 0.0
				else:
					_recalc_unit_speed(_actor)
		# 回合结束递减 WAR.Actup / WAR.Focus（src: dream_v2_zh.lua:160695-160745）
		# 紫霞蓄势层数（zxxs）存在时优先消耗层数，层数归零才清除蓄力（160695-160720）。
		var act_v: int = int(_actor.get("actup", 0))
		if act_v > 0:
			if _actor.has("zxxs"):
				var zx: int = int(_actor["zxxs"]) - 1
				if zx <= 0:
					_actor.erase("zxxs")
					_actor.erase("actup")
				else:
					_actor["zxxs"] = zx
			else:
				act_v -= 1
				if act_v <= 0:
					_actor.erase("actup")
				else:
					_actor["actup"] = act_v
		var foc_v: int = int(_actor.get("focus", 0))
		Rules.TalentAttack.daci_end_action(_actor)
		if foc_v > 0:
			foc_v -= 1
			if foc_v <= 0:
				_actor.erase("focus")
			else:
				_actor["focus"] = foc_v
		var lipo: int = Rules.TalentStatus.take_lipo_recovery(_actor)
		if lipo > 0:
			_actor.atb = clampf(float(_actor.atb) + lipo, ATB_MIN, ATB_MAX)
		# Round 47：追杀：行动结束轮数 +1、集气 +200（src: 160816-160821 / 159916-159921）
		if _actor.has("zssd_target_pid"):
			_actor["zssd_count"] = int(_actor.get("zssd_count", 0)) + 1
			_actor.atb = clampf(float(_actor.atb) + 200.0, ATB_MIN, ATB_MAX)
		# Round 50：590 共赴 行动结束集气 +300（src: 159911-159914）
		if _actor.has("zl_lwx"):
			_actor.atb = clampf(float(_actor.atb) + 300.0, ATB_MIN, ATB_MAX)
		# 159923–159929：黑玫瑰/回风落雁剑共用 NYJF，一次行动结算回气200。
		if int(_actor.get("nyjf", 0)) == 1:
			_actor.erase("nyjf")
			_actor.atb = clampf(float(_actor.atb) + 200.0, ATB_MIN, ATB_MAX)
		var ultimate_atb := Rules.finish_standard_ultimate(_actor, _event_base())
		if ultimate_atb > 0:
			_actor.atb = clampf(float(_actor.atb) + ultimate_atb, ATB_MIN, ATB_MAX)
		if _actor.has("xtlsql"):
			_actor.atb = clampf(float(_actor.atb) + Rules.xtls_finish_action(_actor), ATB_MIN, ATB_MAX)
		if _actor.has("hzjh"):
			var hz_penalty := Rules.finish_hzjh(_actor)
			_actor.atb = maxf(ATB_MIN,float(_actor.atb)-hz_penalty)
			_recalc_unit_speed(_actor)
		# Round 53：奇门遁甲死门 / NPC 57 行动结束集气 +200（src: 160374-160386）
		_sync_map_gates()
		if Rules.death_gate_active(_actor, _tgrts_base(), _battle_war_id):
			_actor.atb = clampf(float(_actor.atb) + 200.0, ATB_MIN, ATB_MAX)
			_play_unit_eft(_actor.cell, 2, 0.84, -1.0, false)
		# Lua 161200–161226. Turtle reduces the normal ceiling by 200, before forced re-actions.
		Rules.turtle_recovery(_actor, _event_base())
		_htss = Rules.huatian_again(_actor, _event_base(), _htss, int(_actor.get("htss_roll100_override",-1)))
		if _htss == 2:
			_spawn_popup(_actor.cell, "风云再起", Color("ffdb84"), 2, 22)
		_finish_food_award(_actor)
		_recalc_unit_speed(_actor)
		aqing_chain = Rules.TalentAttack.aqing_kill_finish(Rules, _actor, units, _event_base())
		if aqing_chain:
			_spawn_popup(_actor.cell, "长驱直入", Color(0.94,0.86,0.40), 2, 22)
	Rules.sync_target_marks(units)
	Rules.sync_konghe(units)
	_actor = {}
	_mode = "idle"
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_clear_command_state()
	_anqi_item_id = ""
	_anqi_item_int = -1
	_anqi_life = 0
	_anqi_poison = 0
	_pill_item_id = ""
	_menu_open = false
	_close_menu()
	_close_skill_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_check_settle()
	if aqing_chain and not _over:
		_pick_actor()

## Round 33：攻击时判定左右互搏（src: 122750-122880 / 158957-158970 / 161983-161994）
## 触发后进入 WAR.ZYHB=1：本次行动结束后跳过结算，同角色立即获得第二行动（WAR.ZYHB=2）。
func _try_trigger_zyhb(actor: Dictionary) -> Dictionary:
	var out: Dictionary = {"triggered": false}
	if _over or actor.is_empty() or not bool(actor.get("alive", false)):
		return out
	if _zyhb_state != 0:
		out["reason"] = "active"
		return out
	var z_opts: Dictionary = {"base": _event_base(), "zyhb_active": false}
	var roll_ov: int = int(actor.get("zyhb_roll100_override", -1))
	if roll_ov >= 1 and roll_ov <= 100:
		z_opts["zyhb_roll100"] = roll_ov
	if bool(actor.get("dzxy", false)):
		z_opts["dzxy"] = 1
	if bool(actor.get("ldjx", false)):
		z_opts["ldjx"] = 1
	if bool(actor.get("tsfj", false)):
		z_opts["tsfj"] = true
	var zr: Dictionary = Rules.zyhb_trigger(actor, _event_base(), z_opts)
	out = zr
	if bool(zr.get("xnhy", false)):
		# 心念合一（CC.XNHY）走独立分支（_try_trigger_xnh），不伪造成左右互搏
		return out
	if not bool(zr.get("triggered", false)):
		return out
	_zyhb_state = 1
	_zyhb_actor = actor
	actor["zyhb"] = 1
	_spawn_popup(actor.cell, "左右互搏", Color(0.66, 0.86, 1.0), 2, 24)
	if _status_label != null:
		_status_label.text = "%s 触发【左右互搏】" % String(actor.get("name", ""))
	return out

## Round 34：心念合一触发（src: 122750-122880 / 139086-139098）
## 触发后本次行动内 xnh_active=1：伤害/气攻按 ACTZ 提升（见 Rules.xnh_boost），并可消耗一次免疫如阴打断。
func _try_trigger_xnh(actor: Dictionary) -> Dictionary:
	var out: Dictionary = {"triggered": false}
	if _over or actor.is_empty() or not bool(actor.get("alive", false)):
		return out
	var x_opts: Dictionary = {"base": _event_base()}
	var roll_ov: int = int(actor.get("xnh_roll100_override", actor.get("zyhb_roll100_override", -1)))
	if roll_ov >= 1 and roll_ov <= 100:
		x_opts["xnh_roll100"] = roll_ov
	if bool(actor.get("dzxy", false)):
		x_opts["dzxy"] = 1
	if bool(actor.get("ldjx", false)):
		x_opts["ldjx"] = 1
	if bool(actor.get("tsfj", false)):
		x_opts["tsfj"] = true
	var xr: Dictionary = Rules.xnh_trigger(actor, _event_base(), x_opts)
	out = xr
	if not bool(xr.get("triggered", false)):
		return out
	actor["xnh_active"] = 1
	actor["xnhyp"] = int(actor.get("person_id", -1))
	_spawn_popup(actor.cell, "心念合一", Color(0.66, 0.86, 1.0), 2, 24)
	if _status_label != null:
		_status_label.text = "%s 触发【心念合一】" % String(actor.get("name", ""))
	return out

## Round 33：进入左右互搏第二行动（WAR.ZYHB=2）
## 原版第二行动禁用：移动、医疗、解毒、物品、特色、自动；行动结束效果与临运内功恢复延后到第二行动结束。
func _begin_zyhb_second_action() -> void:
	# 161992–161994：额外移动沿用首动步数。
	if Rules.match_id(Rules._unit_pid(_actor), 624, _event_base()):
		_actor["_zyyd"] = _move_range_of(_actor)
	_zyhb_state = 2
	var u: Dictionary = _actor
	u.atb = 1001.0
	u["_zyhb_second"] = true
	u.defending = false
	_actor_moved = true
	_mode = "idle"
	_strike_tail = 0.0
	_action_lock_t = 0.0
	_move_cells.clear()
	_attack_cells.clear()
	_aoe_cells.clear()
	_range_cells.clear()
	_command_cells.clear()
	_enemy_delay = 0.0
	_menu_open = false
	_close_menu()
	_close_skill_menu()
	_close_item_menu()
	_close_tactics_menu()
	_close_yungong_menu()
	_refresh_auto_buttons()
	if String(u.get("team", "")) == "ally" and not _is_ai_controlled(u):
		_open_menu()
		if _status_label != null:
			_status_label.text = "%s 左右互搏·再动（不可移动/医疗/解毒/物品/自动）" % String(u.get("name", ""))
	else:
		if _status_label != null:
			_status_label.text = "%s 左右互搏·再动%s" % [String(u.get("name", "")),
				"（自动）" if String(u.get("team", "")) == "ally" else ""]
	_spawn_popup(u.cell, "左右互搏 · 再动", Color(0.66, 0.86, 1.0), 2, 20)

## 统一出招节奏协调器：起手蓄力 (WINDUP_DUR) → 全覆盖格 eft 爆气 + 受击震屏飘字 → 受击停顿 (IMPACT_HOLD_DUR) → 交棒/左右互搏。
## headless 或 instant_sync=true 时跳过分段等待，直接同步结算与生成 _fx，确保自动化校验毫秒级通过。
func _begin_strike(u: Dictionary, windup: float) -> void:
	# 招名及内功的展示不拉长挥剑帧。延迟字段沿用原版每帧约 30 ms。
	var strike_time := clampf(float(u.get("act_delay", 7)) * 0.03, 0.18, 0.46)
	if windup > strike_time + 0.001:
		_schedule_fx(windup - strike_time, _begin_strike.bind(u, strike_time))
		return
	if _solo_charge.is_active() and _solo_charge.actor_cell == u.cell:
		_solo_charge.release()
		_cam_target = cell_world(_solo_charge.aim_cell)
		if _cast_lines_t > 0.0:
			_cast_lines_t = minf(_cast_lines_t, 0.10)
		if _skill_banner_t > 0.0:
			_skill_banner_t = minf(_skill_banner_t, 0.10)
	var frames := int(u.get("act_style_frames", 0))
	if frames <= 0:
		frames = int(u.get("fight_style_frames", 1))
	var strip := Rules.fight_strip(String(u.get("fight", "")), int(u.get("dir", 0)), int(u.get("act_style_start", 0)), frames)
	var strike := int(u.get("act_delay", 0))
	if strip.y != frames and frames > 0:
		strike = roundi(float(strike) * strip.y / frames)
	u["act_timing"] = Rules.fight_timing(strip.y, strike, windup,
			String(u.get("fight", "")), int(u.get("act_style_start", 0)))
	if _same_solo_pose(u):
		var actual_timing: Dictionary = u.act_timing
		if _solo_charge.is_active() and _solo_charge.actor_cell == u.cell and strip == _solo_pose.strip \
				and int(u.get("act_style_start", 0)) == int(_solo_pose.start) and int(u.get("dir", 0)) == int(_solo_pose.direction) \
				and (int(_solo_pose.hold) == 0 or int(_solo_pose.hold) + 1 < int(actual_timing.strike)):
			_solo_pose["released"] = true
		else:
			_solo_pose.clear()
	u["act_anim_t"] = _strike_elapsed

static func _impact_time(center: Vector2i, cell: Vector2i, windup: float) -> float:
	var step := (cell - center).abs()
	return windup + (step.x + step.y) * EFT_RIPPLE_STEP

func _run_attack_sequence(actor: Dictionary, target_cell: Vector2i, hits: Array, aoe_cells: Dictionary, instant_sync: bool = false) -> void:
	if int(actor.get("skill_id", 0)) == 168 and not _firearm_available(actor):
		if _status_label != null:
			_status_label.text = "火枪需装备火枪、携带子弹并等待枪管冷却"
		if _is_ai_controlled(actor):
			_finish_actor(0.0)
		return
	actor.erase("_attack_interrupted")
	actor.erase("six_count")
	actor.erase("six_pending")
	var is_sync: bool = instant_sync or (DisplayServer.get_name() == "headless")
	# 122617-122714：选点后先固定伙伴身份，每段主范围与伙伴投射都按当前中心重算；
	# 伙伴范围不再等首目标存活才出现。
	var seq_combo_info: Dictionary = {"triggered": false, "partner": {}, "title": "", "is_legend": false, "mult": 1.0}
	var combo_actor_skill: Dictionary = actor.get("skill_dict", {})
	if not combo_actor_skill.is_empty():
		seq_combo_info = Rules.find_combo_partner(actor, {"cell": target_cell}, units, combo_actor_skill, _event_base())
	var resolved_aoe: Dictionary = aoe_cells
	if resolved_aoe.is_empty():
		resolved_aoe = _compute_combo_aoe_cells(actor, target_cell, {}, true, seq_combo_info)
	else:
		_merge_combo_partner_area(resolved_aoe, actor, target_cell, seq_combo_info)
	# Round 92：内讧 / 逆转乾坤（CheckNZQK 166958-166988 + SetNZQK 166989-168345）
	if int(_nzqk_state.get("qkid", -1)) == -1:
		var nz_att: Array = []
		var possible := _bzbs_preview(actor, target_cell, resolved_aoe)
		for nz_u_v in units:
			if not (nz_u_v is Dictionary):
				continue
			var nz_u: Dictionary = nz_u_v as Dictionary
			var nz_cell: Vector2i = nz_u.get("cell", Vector2i(-1, -1))
			if bool(nz_u.get("alive", false)) and (resolved_aoe.has(nz_cell) or possible.has(nz_cell)):
				nz_att.append(nz_u)
		var nz_qk: Dictionary = Rules.check_nzqk(nz_att, actor, _event_base(), {
			"ldjx": int(actor.get("ldjx", 0)),
			"qkid": int(_nzqk_state.get("qkid", -1)),
			"nzqk_roll100": int(actor.get("nzqk_roll100_override", -1)),
		})
		if not nz_qk.is_empty():
			var nz_auto: int = 1 if _is_ai_controlled(nz_qk) else 0
			if Rules.nzqk_menu_gate(nz_qk, {"auto_fight": nz_auto}):
				_nzqk_state["qkid"] = int(nz_qk.get("person_id", -1))
				if Rules.nzqk_force_stay(nz_qk):
					_nzqk_state["nzqk"] = 1
					_nzqk_state["nzft"] = int(nz_qk.get("person_id", -1))
				else:
					var nz_ov: Variant = actor.get("nzqk_sel_cell_override", null)
					if nz_ov is Vector2i:
						Rules.apply_nzqk_select(_nzqk_state, nz_qk, target_cell, nz_ov as Vector2i, _event_base())
					elif is_sync:
						_nzqk_state["nzqk"] = 1
						_nzqk_state["nzft"] = int(nz_qk.get("person_id", -1))
					else:
						_nzqk_control = {"actor": actor, "qk_unit": nz_qk, "target_cell": target_cell,
							"hits": hits, "aoe_cells": aoe_cells, "instant_sync": instant_sync}
						_nzqk_cells = Rules.nzqk_cells(target_cell, WAR_SIZE, WAR_SIZE)
						_nzqk_hover = target_cell
						if _status_label != null:
							_status_label.text = "逆转乾坤：选择挪移格（回车/左键确认，Esc/右键放弃）"
						return
	var segment_effects := {}
	# 124775：每次出手段都会掷一次兵法克星；同段多目标共用，空挥同样消耗。
	segment_effects["ngxs"] = Rules.inner_attack_kind(actor, int(actor.get("skill_id", 0)), _event_base(), randi_range(1, 5), false)
	_sync_map_gates()
	var gate_extra := Rules.gate_combo(actor, _event_base(), {
		"gate_roll100": int(actor.get("gate_roll100_override", -1)), "death_roll10": int(actor.get("death_roll10_override", -1))})
	gate_extra = gate_extra or Rules.xtls_five(actor, _event_base())
	var seq_sid := int(actor.get("skill_id", 0))
	var next_star := Rules.TalentAttack.beidou_next(Rules, actor, seq_sid, _event_base())
	var beidou_expanded := Rules.TalentAttack.beidou_area(next_star, seq_sid, int(actor.get("skill_level", 1)) >= Rules.LEVEL_CAP)
	if beidou_expanded:
		resolved_aoe = resolved_aoe.duplicate()
		for pos in Rules.sixiang_mark_cells(target_cell, WAR_SIZE):
			resolved_aoe[pos] = true
	if seq_sid == 102 and int(actor.get("skill_level", 1)) >= Rules.LEVEL_CAP:
		var tx := Rules.taixuan_segment(actor, _event_base())
		segment_effects["taixuan"] = tx
		if tx.single:
			resolved_aoe = {target_cell: true}
			_merge_combo_partner_area(resolved_aoe, actor, target_cell, seq_combo_info)
			hits = _nzqk_collect_hits(actor, resolved_aoe, 0)
	if seq_sid == 173:
		segment_effects["sun_moon"] = Rules.sun_moon_segment(actor, _event_base(), {"bd_roll100": int(actor.get("bd_roll100_override", -1))})
	var four_complete := false
	if int(actor.get("skill_id", 0)) == 170:
		var four := Rules.apply_sixiang_attack(actor, actor.skill_dict, _event_base())
		segment_effects["sixiang"] = four
		four_complete = four.completed
	var baihua := Rules.baihua_move(actor, _event_base(), int(actor.get("baihua_roll_override", -1)))
	var rows := {}
	if not baihua.is_empty():
		if baihua.chain:
			rows = Rules.gsdn_rows(actor.cell, target_cell, _calc_towards(actor.cell, target_cell), units)
			baihua["rows"] = -int(rows.get(target_cell, 0))
	if four_complete or int(segment_effects.get("sun_moon", -1)) == 2 or bool(baihua.get("burst", false)):
		resolved_aoe = resolved_aoe.duplicate()
		for pos in Rules.sixiang_mark_cells(target_cell, WAR_SIZE):
			resolved_aoe[pos] = true
		hits = hits.duplicate()
		for enemy in _nzqk_collect_hits(actor, resolved_aoe, 0):
			if not hits.has(enemy):
				hits.append(enemy)
	var nzqk_mode: int = int(_nzqk_state.get("nzqk", 0))
	_nzqk_mode_cur = nzqk_mode
	var redirect_cell: Vector2i = Vector2i(int(_nzqk_state.get("nzqkx", 0)), int(_nzqk_state.get("nzqky", 0)))
	# 逆转乾坤选格返回后才掷骰，百战百胜扩展格与原范围合并，再按单位取一次命中。
	var bzbs_skill: Dictionary = actor.get("skill_dict", {})
	var bzbs := Rules.roll_bzbs(actor, bzbs_skill, _event_base(), int(actor.get("bzbs_roll100_override", -1)))
	if bzbs:
		resolved_aoe = Rules.bzbs_aoe(actor, bzbs_skill, target_cell, resolved_aoe, WAR_SIZE)
	var burst_expanded := false
	var burst_skill := int(actor.get("skill_id", 0))
	if burst_skill == 66 and Rules.match_id(int(actor.get("person_id", -1)), 103, _event_base()):
		segment_effects["fire_blade"] = Rules.TalentAttack.fire_blade(Rules, actor, burst_skill, _event_base(), {"fire_blade_roll100":int(actor.get("fire_blade_roll100_override", -1)), "fire_blade_common_roll100":int(actor.get("fire_blade_common_roll100_override", -1))})
		if segment_effects.fire_blade.triggered:
			resolved_aoe = _fire_blade_area(actor, target_cell, resolved_aoe)
			burst_expanded = true
	if burst_skill in [3,4,21,25,26,28,39,40,80,123,145,147]:
		resolved_aoe = resolved_aoe.duplicate()
		burst_expanded = Rules.expand_burst_area(actor, burst_skill, target_cell, resolved_aoe, segment_effects, _event_base(), WAR_SIZE, {"actz":1, "zddh":_battle_war_id, "units":units, "take_pill":_take_pill})
	segment_effects["standard_ultimate"] = Rules.standard_ultimate(actor, bzbs_skill, _event_base())
	if segment_effects.standard_ultimate == 3:
		resolved_aoe = Rules.sword_ultimate_area(actor, units)
		_merge_combo_partner_area(resolved_aoe, actor, target_cell, seq_combo_info)
		var sword_hits := _nzqk_collect_hits(actor, resolved_aoe, 0)
		if not hits.is_empty() and sword_hits.has(hits[0]):
			sword_hits.erase(hits[0])
			sword_hits.push_front(hits[0])
		hits = sword_hits
	elif nzqk_mode > 0:
		hits = _nzqk_collect_hits(actor, resolved_aoe, nzqk_mode)
	elif bzbs or burst_expanded or beidou_expanded:
		# 保留原首个目标（合击、追击的依据），只追加新覆盖的敌人。
		hits = hits.duplicate()
		for extra in _nzqk_collect_hits(actor, resolved_aoe, 0):
			if not hits.has(extra):
				hits.append(extra)
	if nzqk_mode == 2:
		_play_unit_eft(redirect_cell, 161, 0.86, -1.0, false)
		_spawn_popup(redirect_cell, "逆转乾坤·挪移", Color(0.98, 0.72, 0.36), 2, 22)
	# 133991–134001。普通出招保留五层幻梦，仅离合参商反击可以引爆。
	resolved_aoe = resolved_aoe.duplicate()
	var taunt_marks := TalentDefense.redirect_113(Rules, actor, hits, units, _event_base(), resolved_aoe)
	var origin_cell: Vector2i = actor.get("cell", Vector2i.ZERO)
	var aim_cell: Vector2i = target_cell
	if aim_cell == origin_cell and not hits.is_empty():
		aim_cell = (hits[0] as Dictionary).get("cell", target_cell)
	var eft_center: Vector2i = target_cell

	if not is_sync:
		_mode = "acting"
		_move_cells.clear()
		_attack_cells.clear()
		_aoe_cells.clear()
		_menu_open = false
		_close_menu()
		_close_skill_menu()
		_close_item_menu()

	var first_hit: Dictionary = {}
	for h_v in hits:
		var hd: Dictionary = h_v as Dictionary
		if bool(hd.get("alive", false)):
			first_hit = hd
			break
	var is_raging_seq: bool = int(actor.get("rage", 0)) >= Rules.RAGE_MAX
	# Round 35：移星换斗存储在下一次攻击开始时消费，追加一次连击（src: 124627-124634）
	var savedz_extra: int = Rules.consume_savedz(actor)
	if savedz_extra > 0:
		actor["savedz_last_used"] = savedz_extra
	var is_dual_combo_seq: bool = bool(seq_combo_info.get("triggered", false))
	if is_dual_combo_seq and int(seq_combo_info.get("partner_skill", 0)) in [37, 60] and bool(seq_combo_info.get("is_legend", false)):
		var partner: Dictionary = seq_combo_info.partner
		for partner_id in [7, 166, 107, 108]:
			if Rules.match_id(int(partner.get("person_id", -1)), partner_id, _event_base()):
				partner["zfly"] = 1
				break
	Rules.prepare_inner_force(actor, int(actor.get("skill_id",0)), _event_base(), segment_effects)
	var seq_submove: Dictionary = _roll_skill_submove_and_ang(actor, is_raging_seq, segment_effects)
	var windup_t: float = 0.0 if is_sync else calc_attack_windup_dur(is_raging_seq, is_dual_combo_seq)
	var max_ripple: float = 0.0
	if not is_sync:
		for c_v in resolved_aoe.keys():
			if c_v is Vector2i:
				var c: Vector2i = c_v as Vector2i
				var dist: int = absi(c.x - eft_center.x) + absi(c.y - eft_center.y)
				max_ripple = maxf(max_ripple, float(dist) * EFT_RIPPLE_STEP)

	# Round 33/55：左右互搏/心念合一触发提前到出招前（ZYLJ 与心念增幅作用于本次攻击）
	_try_trigger_zyhb(actor)
	_try_trigger_xnh(actor)
	# 122913–124634。按出手前状态判定一次，同段所有目标共享，不在反击/追加段递归。
	Rules.prepare_xiaofeng_mp(actor, _event_base())
	var attack_hits := Rules.ordinary_combo_hits(actor, units, _event_base(), {
		"weather":_head.get("天气", -1), "warid":_battle_war_id, "dark_palm":segment_effects.get("major_burst", {})})
	if next_star > 0:
		segment_effects["beidou_star"] = Rules.TalentAttack.beidou_begin(Rules,actor,seq_sid,_event_base(),{"beidou_next_star":next_star,"zddh":_battle_war_id})
	var addition := Rules.combo_addition(actor, _event_base())
	var fold_planned := 0
	var folded_six: Dictionary = {}
	if seq_sid == 67 and Rules.match_id(int(actor.get("person_id", -1)), 566, _event_base()):
		var fold_zy := Rules.consume_zylj_combo(actor, _event_base(), {
			"zylj_roll100":int(actor.get("zylj_consume_roll100_override", actor.get("zylj_roll100_override", -1)))})
		var fold_gold := Rules.jdwd_weapon47_extra_hit(actor, actor.get("skill_dict", {}), _event_base(), {
			"jdwd_combo_roll100":int(actor.get("jdwd_combo_roll100_override", -1))})
		fold_planned = 1 + Rules.followup_count(attack_hits, gate_extra, fold_zy, fold_gold, false, savedz_extra)
		fold_planned += 0 if addition.is_empty() else 1
		fold_planned = Rules.TalentRates.fold_combo_hits(actor, fold_planned, Rules)
		folded_six = Rules.TalentRates.six_fold(actor, fold_planned, _event_base(), units, Rules)
		fold_planned = int(folded_six.hits)
	if seq_sid in [45,67]:
		# 玄铁读取当前段已有招式，胡刀读取已规划的叠刀数，再统一扩展实际命中目标。
		resolved_aoe = resolved_aoe.duplicate()
		var burst_opts := {"fightnum":fold_planned if fold_planned > 0 else attack_hits, "has_effect_text3":bool(seq_submove.get("triggered", false))}
		if Rules.expand_burst_area(actor, seq_sid, target_cell, resolved_aoe, segment_effects, _event_base(), WAR_SIZE, burst_opts):
			hits = hits.duplicate()
			for enemy in _nzqk_collect_hits(actor, resolved_aoe, nzqk_mode):
				if not hits.has(enemy): hits.append(enemy)
	# 同一击的所有目标共用四象及属性结果，追击、反击各自重新判定。
	var director_batch := {} if is_sync else _director_batch(0.0)
	if not is_sync:
		_strike_tail = _segment_duration(windup_t, max_ripple, str(actor.get("effect_id", "")))
		_hold_vitals(actor, windup_t)
	# 仅橙格有敌人且本段未覆盖：仍消耗一次行动与招式资源，不创建虚拟受击者。
	if hits.is_empty() and seq_sid in [102, 156]:
		_resolve_segment_hit(actor, {}, false, {"aim_cell": aim_cell, "windup_dur": windup_t, "is_sync": is_sync})
	hits = hits.duplicate()
	var enemy_hit_count := 0
	for hit in hits:
		if hit.get("team") != actor.get("team"):
			enemy_hit_count += 1
	var hit_index := 0
	while hit_index < hits.size():
		var i := hit_index
		hit_index += 1
		var h: Dictionary = hits[i] as Dictionary
		var seg_aim_nz: Vector2i = aim_cell
		# ACT 是攻击段序号，同一段的第二名受击者仍在原范围。
		if not bool(h.get("alive", false)):
			continue
		_resolve_segment_hit(actor, h, false, {
			"director_batch": director_batch,
			"windup_start": 0.0,
			"windup_dur": windup_t,
			"segment_impact": windup_t,
			"impact_delay": 0.0 if is_sync else _readout_time(windup_t, str(actor.get("effect_id",""))),
			"primary": i == 0,
			"skip_fx": true,
			"aim_cell": seg_aim_nz,
			"baihua": baihua,
			"cast_center": target_cell,
			"gsdn": int(rows.get(h.cell, 0)),
			"is_sync": is_sync,
			"enemy_hit_count": enemy_hit_count,
			"nzqk": nzqk_mode,
			"fightnum": fold_planned if fold_planned > 0 else attack_hits,
			"attacker_special_opts": {"precomputed_bzbs": bzbs, "segment_effects": segment_effects, "six_fold_result": folded_six},
			"precomputed_combo": seq_combo_info,
			"precomputed_submove": seq_submove,
		})
		if bool(actor.get("_attack_interrupted", false)):
			break
		if i == 0 and nzqk_mode == 0:
			_append_friendly_hits(actor, resolved_aoe, hits, segment_effects)

	TalentDefense.clear_redirect_113(taunt_marks)
	_pay_segment_mp(actor)
	_resolve_taiji_pending(segment_effects)
	var director_delay := _director_commit(director_batch)
	_spawn_eft_sequence(actor, eft_center, resolved_aoe, windup_t + director_delay, is_sync)
	if not is_sync:
		await _drain_strike()
		if _over or not is_same(_actor, actor):
			return
	# 每个真正的追加段都有独立的出手及特效时刻。同段多目标仅复用这一次演出。
	var followup_base: Dictionary = aoe_cells.duplicate() if not aoe_cells.is_empty() else _compute_combo_aoe_cells(actor, target_cell, {}, true, seq_combo_info)
	_merge_combo_partner_area(followup_base, actor, target_cell, seq_combo_info)
	var followup_clock := {"center":target_cell,
		"combo_protection":segment_effects.get("friendly", {}),
		"combo_info":seq_combo_info, "base_area":followup_base}
	if seq_sid == 25: followup_clock["dark_palm"] = segment_effects.get("major_burst", {})
	# Round 92：追加连击段（左右互搏 / 移星换斗 / 金刀 / 琴棋书画，ACT>=2）随 NZQK 挪移
	if nzqk_mode == 2:
		followup_clock.center = redirect_cell
		followup_clock.base_area = _compute_combo_aoe_cells(actor, redirect_cell, {}, true, seq_combo_info)
		aim_cell = redirect_cell
	# 136692–136716。程灵素、杨过和 34 号即使原范围无人，后续段也要重算并扣内。
	var keep_empty := Rules.can_follow_empty(actor, _event_base())
	# 首目标已倒下时，同范围其余目标仍可承接下一段。
	if nzqk_mode == 2 or (not first_hit.is_empty() and not first_hit.get("alive", false)):
		var remaining := _nzqk_collect_hits(actor, followup_clock.base_area, nzqk_mode)
		first_hit = remaining[0] if not remaining.is_empty() else (first_hit if keep_empty else {})

	# 多项武功/天赋都能把普通攻击变成二连，只结算一段。移星换斗最后另加。
	var music_extra := int(actor.get("qqsh_extra_pending", 0)) == 1
	actor.erase("qqsh_extra_pending")
	if fold_planned == 0 and actor.alive and not first_hit.is_empty() and (first_hit.alive or keep_empty) and not bool(actor.get("_attack_interrupted", false)):
		var zylj := Rules.consume_zylj_combo(actor, _event_base(), {
			"zylj_roll100":int(actor.get("zylj_consume_roll100_override", actor.get("zylj_roll100_override", -1)))})
		var gold := Rules.jdwd_weapon47_extra_hit(actor, actor.get("skill_dict", {}), _event_base(), {
			"jdwd_combo_roll100":int(actor.get("jdwd_combo_roll100_override", -1))})
		var extra_count := Rules.followup_count(attack_hits, gate_extra, zylj, gold, music_extra, savedz_extra)
		if not addition.is_empty():
			extra_count += 1
		extra_count += int(actor.get("six_pending", 0))
		actor.erase("six_pending")
		if seq_sid == 168:
			# 129370–129386：仍有子弹且武器锻造类型3才可继续连段（最多三段）。
			var forge_base := _event_base()
			extra_count = mini(2, extra_count) if Rules.weapon_forge_type(actor, 3, forge_base.get("forge_list", []), forge_base) > 0 else 0
		var index := 0
		while index < extra_count:
			if not actor.alive or bool(actor.get("_attack_interrupted", false)):
				break
			if seq_sid == 168 and not _battle_item_present(312):
				break
			if not first_hit.alive:
				var survivors := _nzqk_collect_hits(actor, followup_clock.base_area, nzqk_mode)
				if survivors.is_empty():
					if not keep_empty: break
				else:
					first_hit = survivors[0]
			var caption := _followup_caption(actor, seq_sid, index+2, nzqk_mode)
			if index >= extra_count - savedz_extra:
				caption = "斗转星移·移星换斗"
			elif not addition.is_empty() and index == extra_count - savedz_extra - 1:
				caption = addition
			elif index == 0:
				if zylj:
					caption = "左右互搏·连击"
				elif gold:
					caption = "金刀·连击"
				elif music_extra:
					caption = "琴棋书画·余韵"
			if not is_sync:
				# 连击标签和真实先兆同下一段招名一起报幕，原分段时钟仍保留。
				await _pause_strike(CHAIN_CUE_DUR)
				if _over or not is_same(_actor, actor):
					return
			_perform_extra_segment(actor, first_hit, {"followup_clock":followup_clock, "chain_caption":caption,
				"primary":false, "spend_stamina":false, "skip_fx":true, "aim_cell":aim_cell,
				"is_sync":is_sync, "actz":index+2, "fightnum":extra_count+1,
				"precomputed_combo":seq_combo_info, "combo_followup":true})
			if not is_sync:
				await _drain_strike()
				if _over or not is_same(_actor, actor):
					return
			extra_count += int(actor.get("six_pending", 0))
			actor.erase("six_pending")
			index += 1
	else:
		actor.erase("zylj")
	actor.erase("qqsh_extra_pending")
	actor.erase("lbys")
	actor.erase("hfxz")
	if nzqk_mode == 2:
		for member in units:
			if int(member.get("person_id", -1)) == int(_nzqk_state.get("pzid", -2)):
				member.erase("hfxz")
	if int(actor.get("rysz", -1)) == 4:
		actor.erase("rysz")
	# 末个敌人倒下或挪移落空也要结清首段用掉的蓄力、棍势和分身。
	_pay_attack_stamina(actor, actor.get("skill_dict", {}))
	Rules.TalentAttack.beidou_finish(actor)
	if Rules.TalentAttack.daci_finish_attack(actor):
		_spawn_popup(actor.cell, "大悲", Color(0.84,0.64,0.32), 2, 20)
	if not hits.is_empty():
		Rules.xtls_finish_attack(actor, _event_base())
		Rules.finish_range_move(actor, _event_base(), units)
	if Rules.match_id(Rules._unit_pid(actor), 673, _event_base()) and bool(actor.get("is_party", false)) and TalentDefense._shaolin11(Rules, actor, {"commit_hit":true}):
		actor["_shaolin_attack"] = true
		if Rules.match_id(int(actor.get("person_id", -1)), 679, _event_base()):
			if int(actor.get("lxjq", 1)) > 3:
				actor["jyrf"] = int(actor.lxjq)
			actor["lxjq"] = 1
		if Rules.match_id(int(actor.get("person_id", -1)), 55, _event_base()):
			actor["yyhq"] = 1

	# Round 33/34：左右互搏与心念合一已在出招前判定（见上），本次行动结束进入第二行动由 _finish_actor 处理

	_action_lock_t = 0.0
	_finish_actor(0.0)

## 124650、125464 每段独立绘制范围，137463–137467 斗转重新进入 War_Fight_Sub。
## 需重绘范围的追加段，反击按 122320–122335 取极级，不改反击者当前选招。
func _extra_segment_plan(actor: Dictionary, target: Dictionary, opts: Dictionary) -> Dictionary:
	var sid := int(opts.get("counter_skill_id", actor.get("skill_id", 0)))
	var pid := int(actor.get("person_id", -1))
	var special := sid in [156, 180] and Rules.match_id(pid, 567 if sid == 156 else 556, _event_base())
	var reflected := bool(opts.get("counter_lhc_return", false)) or bool(opts.get("counter_aimed",false))
	var clock: Dictionary = opts.get("followup_clock", {})
	var combo_info: Dictionary = clock.get("combo_info", {}) if not bool(opts.get("is_counter", false)) else {}
	var merge_combo := bool(combo_info.get("triggered", false))
	var dream := bool(opts.get("is_counter", false)) and roundi(float(opts.get("counter_damage_mult", 0.0)) * 100.0) == 110 \
			and Rules.match_id(pid, 51, _event_base()) and int(actor.get("hmpm", 0)) == 5
	if clock.is_empty() and not special and not reflected and not dream and not bool(opts.get("gate_extra", false)) and sid not in [26, 173, 102] and not Rules.match_bz(pid, 3, _event_base()):
		return {}
	var counter := bool(opts.get("is_counter", false))
	var view := actor.duplicate()
	if counter:
		view["skill_id"] = sid
		view["skill_dict"] = opts.counter_skill_dict
		view["skill_level"] = 11
		view["dzxy"] = true
		view["ryzs"] = 1
	# 137486、149407：记录来招相对施法者的偏移，再从反击者本格反向投射。
	var aim: Vector2i = target.cell if counter and not reflected else opts.get("aim_cell", target.cell)
	# 普通追击复用本次选格的完整基础范围；依赖招式或场上单位的范围必须每段重算。
	var area: Dictionary
	if not counter and not special and sid not in [10, 66, 102, 170, 173] and clock.has("base_area"):
		area = clock.base_area
	else:
		area = _compute_aoe_cells(view, aim)
	var bzbs := special and Rules.roll_bzbs(view, view.skill_dict, _event_base(), int(actor.get("bzbs_roll100_override", -1)))
	if bzbs:
		area = Rules.bzbs_aoe(view, view.skill_dict, aim, area, WAR_SIZE)
	var effects := {}
	if sid == 66 and Rules.match_id(int(view.get("person_id", -1)), 103, _event_base()):
		effects["fire_blade"] = Rules.TalentAttack.fire_blade(Rules, view, sid, _event_base(), {"fire_blade_roll100":int(actor.get("fire_blade_roll100_override", -1)), "fire_blade_common_roll100":int(actor.get("fire_blade_common_roll100_override", -1))})
		if effects.fire_blade.triggered:
			area = _fire_blade_area(view, aim, area)
	if sid == 170 and not counter:
		effects["sixiang"] = Rules.apply_sixiang_attack(actor, view.skill_dict, _event_base(), {"sixiang_act":int(opts.get("actz", 2))})
		if effects.sixiang.completed:
			for pos in Rules.sixiang_mark_cells(aim, WAR_SIZE):
				area[pos] = true
	if sid == 10 and not counter:
		var move := Rules.baihua_move(actor, _event_base(), int(actor.get("baihua_roll_override", -1)))
		if not move.is_empty():
			opts["baihua"] = move
			if move.chain:
				effects["rows"] = Rules.gsdn_rows(actor.cell, aim, _calc_towards(actor.cell, aim), units)
				move["rows"] = -int(effects.rows.get(aim, 0))
			elif bool(move.get("burst", false)):
				for pos in Rules.sixiang_mark_cells(aim, WAR_SIZE):
					area[pos] = true
	if sid == 173:
		effects["sun_moon"] = Rules.sun_moon_segment(view, _event_base(), {"act":2})
		if effects.sun_moon == 2:
			for pos in Rules.sixiang_mark_cells(aim, WAR_SIZE):
				area[pos] = true
	if sid == 102 and int(view.get("skill_level", 1)) >= Rules.LEVEL_CAP:
		effects["taixuan"] = Rules.taixuan_segment(view, _event_base())
		if effects.taixuan.single:
			area = {aim: true}
	if bool(opts.get("counter_lhc_follow", false)):
		area[target.cell] = true
	if sid in [3,4,21,25,26,28,39,40,45,67,80,123,145,147]:
		area = area.duplicate()
		if sid == 25 and not counter and clock.has("dark_palm"): effects["major_burst"] = clock.dark_palm
		Rules.expand_burst_area(view, sid, aim, area, effects, _event_base(), WAR_SIZE, {"actz":int(opts.get("actz", 1)), "zddh":_battle_war_id, "fightnum":int(opts.get("fightnum", 1)), "has_effect_text3":bool(opts.get("precomputed_submove", {}).get("triggered", false)), "units":units, "take_pill":_take_pill})
	if not counter and Rules.match_id(int(actor.get("person_id", -1)),129,_event_base()) and Rules.TalentAttack.beidou_area(int(actor.get("bdqx",0)),sid,int(view.get("skill_level",1)) >= Rules.LEVEL_CAP):
		area = area.duplicate()
		for pos in Rules.sixiang_mark_cells(aim,WAR_SIZE):
			area[pos] = true
	effects["standard_ultimate"] = Rules.standard_ultimate(view, view.get("skill_dict", {}), _event_base(), {"dzxy":counter})
	if effects.standard_ultimate == 3:
		area = Rules.sword_ultimate_area(actor, units)
	if dream:
		area = TalentDefense.hallucination_area(Rules, actor, units, _event_base())
		_spawn_popup(actor.cell, "幻梦星辰", Color(0.94, 0.86, 0.48), 2, 22)
	# 每一段都按固定伙伴身份重画 WarDrawAtt 投射范围（含被终极大范围覆盖后的段）。
	if merge_combo:
		_merge_combo_partner_area(area, actor, aim, combo_info)
	return {"area": area, "effects": effects, "bzbs": bzbs, "light": special and sid == 180 and int(view.get("ryzs", 1)) == 1}


func _fire_blade_area(actor: Dictionary, center: Vector2i, area: Dictionary) -> Dictionary:
	for event in Rules.TalentAttack.fire_blade_injury(Rules, actor, units):
		var victim: Dictionary = event.unit
		_spawn_popup(victim.cell, "红莲业火 内伤+%d" % int(event.amount), Color(0.95,0.55,0.3), 1, 20)
		_recalc_unit_speed(victim)
	var skill: Dictionary = actor.get("skill_dict", {})
	var previous_level := maxi(1, int(actor.get("skill_level", 1)) - 1)
	var arm := maxi(0, Rules.skill_jy_int(skill, "移动范围%d" % previous_level, 1) - 1)
	return Rules.jyfw4(actor, center, area, WAR_SIZE, arm)

## 用同一时钟为每次追击、斗转、太极及反击单独分配出招和命中时刻。
## 反击在命中判定中触发，先接到当前段尾部，再释放下一次普通追击。
func _prepare_extra_visual(actor: Dictionary, target: Dictionary, opts: Dictionary) -> void:
	var counter := bool(opts.get("is_counter", false))
	var start := _strike_tail if counter else 0.0
	var batch := _director_batch(start)
	opts["director_batch"] = batch
	var aim: Vector2i = opts.get("aim_cell", target.cell)
	var caption := String(opts.get("chain_caption", ""))
	if counter and not caption.is_empty():
		start += CHAIN_CUE_DUR
	batch["start"] = start
	var release := WINDUP_DUR
	var impact := start + release
	var skill: Dictionary = opts.get("counter_skill_dict",actor.get("skill_dict",{}))
	var readout := _readout_time(impact, str(skill.get("effect_id",actor.get("effect_id",""))))
	opts.merge({"segment_style":{}, "windup_start":start, "windup_dur":release,
		"segment_impact":impact, "impact_delay":readout,
		"present_segment":true, "skip_fx":true}, true)
	_hold_vitals(actor, impact)
	var pending_style: Dictionary = opts.segment_style
	var follow_combo: Dictionary = opts.get("precomputed_combo", {}) if bool(opts.get("combo_followup", false)) else {}
	_schedule_fx(start, func() -> void:
		actor.merge(pending_style, true)
		actor["dir"] = _war_direct_towards(actor, aim)
		_begin_strike(actor, release)
		if bool(follow_combo.get("triggered", false)):
			var partner: Dictionary = follow_combo.get("partner", {})
			if not partner.is_empty() and bool(partner.get("alive", false)):
				# 122713：伙伴朝攻击的反方向，同格时 War_Direct 回落到当前朝向。
				partner["dir"] = 3 - _war_direct_towards(actor, aim)
				_begin_strike(partner, release))
	_strike_tail = readout + IMPACT_HOLD_DUR

func _paint_extra_visual(actor: Dictionary, target: Dictionary, opts: Dictionary) -> void:
	var area: Dictionary = opts.get("followup_cells", {target.cell:true})
	var aim: Vector2i = opts.get("aim_cell",target.cell)
	var view := actor
	if opts.has("counter_skill_dict"):
		var skill: Dictionary = opts.counter_skill_dict
		view = {"effect_id":skill.get("effect_id",""), "effect":skill.get("effect","sword_qi")}
	var ripple := 0.0
	for pos: Vector2i in area:
		ripple = maxf(ripple, _impact_time(aim, pos, 0.0))
	var impact := float(opts.segment_impact) + _director_commit(opts.get("director_batch", {}))
	_strike_tail = maxf(_strike_tail, _segment_duration(impact, ripple, str(view.get("effect_id", ""))))
	_spawn_eft_sequence(view, aim, area, impact)

func _perform_extra_segment(actor: Dictionary, target: Dictionary, opts: Dictionary) -> void:
	var clock: Dictionary = opts.get("followup_clock", {})
	if not clock.is_empty():
		opts["aim_cell"] = clock.get("center", opts.get("aim_cell", target.cell))
		opts["cast_center"] = opts.aim_cell
		_war_map_mark4.clear()
	# 审计上下文必须在排队前落到当前追加段，否则延迟回调会沿用上一段的段号。
	_set_audit_context(actor, target, opts.get("aim_cell", target.get("cell", Vector2i(-1, -1))),
		int(opts.get("counter_skill_id", actor.get("skill_id", 0))), int(opts.get("actz", 2)))
	if bool(opts.get("is_sync", DisplayServer.get_name() == "headless")):
		if opts.has("chain_caption"):
			var name_sync := String(opts.chain_caption)
			_spawn_popup(actor.cell, "移星换斗·连击" if name_sync == "斗转星移·移星换斗" else name_sync, Color("99eaff"), 2, 36, 0.0, 0.56, true)
		_resolve_extra_segment(actor, target, opts)
		return
	# 不让临时的技能、目标、延迟字段污染下一次斗转的原始选项。
	var step := opts.duplicate()
	_prepare_extra_visual(actor, target, step)
	_resolve_extra_segment(actor, target, step)
	_paint_extra_visual(actor, target, step)

func _resolve_extra_segment(actor: Dictionary, target: Dictionary, opts: Dictionary) -> void:
	var extra_opts: Dictionary = opts.get("attacker_special_opts", {}).duplicate()
	var inner_effects := {}
	Rules.prepare_inner_force(actor, int(opts.get("counter_skill_id",actor.get("skill_id",0))), _event_base(), inner_effects, extra_opts)
	# 124662、124777、132254、136691：追加段重新判定招式，同一段所有目标共享气攻。
	if not opts.has("precomputed_submove"):
		var view := actor.duplicate()
		if opts.has("counter_skill_id"):
			view["skill_id"] = opts.counter_skill_id
			view["tszs"] = 0
		opts["precomputed_submove"] = _roll_skill_submove_and_ang(view, int(actor.get("rage", 0)) >= Rules.RAGE_MAX, inner_effects)
	var plan := _extra_segment_plan(actor, target, opts)
	if plan.is_empty():
		opts["present_segment"] = true
		extra_opts["segment_effects"] = inner_effects
		opts["attacker_special_opts"] = extra_opts
		_perform_attack(actor, target, false, opts)
		return
	plan.effects.merge(inner_effects, true)
	var counter := bool(opts.get("is_counter", false))
	var previous_bzbs: Variant = actor.get("bzbs")
	var segment := opts.duplicate()
	opts["followup_cells"] = plan.area
	if counter:
		actor.erase("bzbs")
		segment["counter_skill_level"] = 11
	segment["attacker_special_opts"] = {"precomputed_bzbs": plan.bzbs, "segment_effects": plan.effects}
	segment["nzqk"] = 0 if counter else _nzqk_mode_cur
	segment["skip_fx"] = true
	var victims := _nzqk_collect_hits(actor, plan.area, int(segment.nzqk))
	# 136692–136716：程灵素的空连段仍出招；七心海棠先于逐目标伤害，影响范围外敌人。
	if victims.is_empty() and not counter and Rules.match_id(int(actor.get("person_id", -1)), 2, _event_base()):
		if Rules.qixin_haitang(actor, units, _event_base()) > 0:
			_play_unit_eft(actor.cell, 64, 0.94, -1.0, false)
			_spawn_popup(actor.cell, "七心海棠", Color(0.72, 0.86, 0.98), 1, 20)
	var taunt_marks := TalentDefense.redirect_113(Rules, actor, victims, units, _event_base(), plan.area)
	segment["enemy_hit_count"] = 0
	for victim in victims:
		if victim.get("team") != actor.get("team"):
			segment.enemy_hit_count += 1
	var index := 0
	while index < victims.size():
		var victim: Dictionary = victims[index]
		index += 1
		if not bool(actor.get("alive", false)) or bool(actor.get("_attack_interrupted", false)):
			break
		if bool(victim.get("alive", false)):
			if segment.has("followup_clock"):
				segment["gsdn"] = int(plan.effects.get("rows", {}).get(victim.cell, 0))
			segment["present_segment"] = index == 1
			_resolve_segment_hit(actor, victim, false, segment)
			if index == 1 and not counter and int(segment.nzqk) == 0:
				_append_friendly_hits(actor, plan.area, victims, plan.effects)
	TalentDefense.clear_redirect_113(taunt_marks)
	_pay_segment_mp(actor, segment)
	_resolve_taiji_pending(plan.effects)
	if counter:
		Rules.TalentAttack.beidou_finish(actor)
		if previous_bzbs == null:
			actor.erase("bzbs")
		else:
			actor["bzbs"] = previous_bzbs
	if plan.light:
		Rules.gain_light_stick(actor, _event_base())

## 137712-137829：九剑抢在本段结算之前，保护外层招式状态、范围和选招，不能再触发斗转。
func _dugu_preempt(user: Dictionary, victim: Dictionary, sync: bool) -> void:
	var skill: Dictionary = ContentDB.get_skill("47")
	var rp: Dictionary = user.get("raw_props", {})
	var level := 1
	for slot in range(1, 13):
		if int(rp.get("武功%d" % slot, 0)) == 47:
			level = Rules.skill_level_of(int(rp.get("武功等级%d" % slot, 0)))
			break
	var outer := {}
	var keys := Rules.SEGMENT_RESET_KEYS.duplicate()
	keys.append_array(["ldjx", "jjzs", "tszs", "skill_level", "skill_id", "skill_dict", "skill", "effect_id", "_attack_interrupted"])
	for key in keys:
		if user.has(key):
			outer[key] = user[key]
			user.erase(key)
	var marks := _war_map_mark4
	_war_map_mark4 = {victim.cell:1}
	user.merge({"ldjx":1, "qzmz":1, "skill_id":47, "skill_level":level, "skill_dict":skill,
		"skill":String(skill.get("name", "独孤九剑")), "effect_id":skill.get("effect_id", "")}, true)
	_spawn_popup(user.cell, "独孤九剑·料敌机先·后发先至", Color(0.98, 0.86, 0.46), 2, 22)
	_perform_attack(user, victim, false, {"is_counter":true, "is_sync":sync, "primary":false,
		"spend_mp":true, "nzqk":0, "actz":99, "aim_cell":victim.cell, "precomputed_combo":{"triggered":false}})
	_war_map_mark4 = marks
	for key in keys:
		user.erase(key)
	user.merge(outer, true)

func _pay_attack_stamina(actor: Dictionary, skill: Dictionary) -> void:
	# 137118–137234：一次 War_Fight_Sub 只在末尾付一次，所有目标、连击段先按原体力结算。
	if CheatSystemScript.is_flag("inf_stamina") and String(actor.get("team", "")) == "ally":
		actor["stamina"] = 100
		return
	var cost := Rules.skill_stamina_cost(skill, actor, {"base": _event_base()})
	if cost > 0:
		actor["stamina"] = maxi(0, int(actor.get("stamina", 0)) - cost)


## 单次出招共用一次体力消耗。多段攻击由外层在全部连击结束时统一扣体力。
func _perform_attack(actor: Dictionary, target: Dictionary, is_combo: bool = false, opts: Dictionary = {}) -> void:
	var show_counter := bool(opts.get("is_counter",false)) and not opts.has("segment_impact") and not bool(opts.get("is_sync",DisplayServer.get_name() == "headless"))
	if show_counter:
		_prepare_extra_visual(actor, target, opts)
	var victims: Array = [target]
	var area: Dictionary = {target.get("cell", Vector2i.ZERO): true}
	var marks := TalentDefense.redirect_113(Rules, actor, victims, units, _event_base(), area)
	if not marks.is_empty():
		var shared: Dictionary = opts.get("attacker_special_opts", {})
		shared["segment_effects"] = shared.get("segment_effects", {})
		opts["attacker_special_opts"] = shared
	for victim in victims:
		if bool(actor.get("alive", false)) and bool(victim.get("alive", false)):
			_resolve_segment_hit(actor, victim, is_combo, opts)
	TalentDefense.clear_redirect_113(marks)
	_pay_segment_mp(actor, opts)
	if show_counter:
		_paint_extra_visual(actor, target, opts)
	_resolve_taiji_pending(opts.get("attacker_special_opts",{}).get("segment_effects",{}))
	if bool(opts.get("spend_stamina", opts.get("spend_mp", true))):
		_pay_attack_stamina(actor, opts.get("counter_skill_dict", actor.get("skill_dict", {})))
	if bool(opts.get("is_counter", false)):
		Rules.TalentAttack.beidou_finish(actor)
		Rules.TalentAttack.daci_finish_attack(actor)

## 同段多目标逐人算伤害。调用方在本段完成时统一扣内，单体反击走上面的入口。
func _apply_star_board(cell: Vector2i, ctx: Dictionary, hit_opts: Dictionary) -> void:
	var around := 0
	for dir in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		var next: Vector2i = cell + dir
		# WAR_AroundNum 165471 的人层判断为 > 0，战场第0号单位不贡献层数。
		if (dir.x != 0 and next.x == 0) or (dir.y != 0 and next.y == 0):
			continue
		if _is_war_blocked(next) or units.find(_unit_at(next)) > 0:
			around += 1
	ctx["xlqb"] = around
	if around > 1:
		ctx["ang"] = int(ctx.get("ang", 0)) + 600
	if around == 4:
		hit_opts["can_dodge"] = false

func _resolve_segment_hit(actor: Dictionary, target: Dictionary, is_combo: bool, opts: Dictionary) -> void:
	var segment_state: Dictionary = opts.get("attacker_special_opts", {}).get("segment_effects", {})
	# 124775 / 137818：每个行动段开头无条件抽一次 NGAtkKind(1..5)，类型 102 再按招式/十步一杀覆盖。
	# 同一段的多个目标共用这一次结果；空目标段也必须消耗这次随机数。
	if not segment_state.has("ngxs"):
		var ng_sid := int(actor.get("skill_id", 0))
		var ng_skill_v: Variant = opts.get("counter_skill_dict", null)
		if ng_skill_v is Dictionary:
			ng_sid = int(opts.get("counter_skill_id", int((ng_skill_v as Dictionary).get("id", ng_sid))))
		segment_state["ngxs"] = Rules.inner_attack_kind(actor, ng_sid, _event_base(), randi_range(1, 5), bool(opts.get("is_counter", false)))
	if not target.is_empty() and actor.get("team") == target.get("team"):
		if bool(opts.get("is_counter", false)) and not bool(target.get("tblj", false)):
			return
		var initial_combo: Dictionary = opts.get("precomputed_combo", {})
		var initial_flags := {"wgzh": bool(actor.get("wgzh", false)) or (bool(initial_combo.get("triggered", false)) and bool(initial_combo.get("is_legend", false)))}
		if not Rules.friendly_hit_allowed(actor, target, int(opts.get("nzqk", _nzqk_mode_cur)), segment_state.get("friendly", initial_flags), _event_base()):
			return
	_sync_map_gates()


	# Round 89：行动态按攻击段重置（原版 War_Fight_Sub 124668-124775 每段开头清空 + 124776 CleanWarMap(4,0)）。
	#   · 首段（primary=true）：上一行动结束已整体清空，这里只清 dqbf（刀气迸发要留到下一段开头才失效，
	#     以便时间轴循环消费，src: 173419/173451）；出招前由菜单/特色指令写入的标记保持有效。
	#   · 追加段只在首个有效目标前清空一次。同段命中其他目标时继续使用已抽出的天赋和状态。
	#   · 斗转反击在引擎内嵌于外层段中执行，跳过以免清掉外层行动仍在使用的标记。
	if not bool(opts.get("is_counter", false)) and not segment_state.has("talent_attack"):
		if bool(opts.get("primary", true)) or not opts.has("cast_center"):
			_war_map_mark4.clear()
		if bool(opts.get("primary", true)):
			for u_dq89b in units:
				if u_dq89b is Dictionary:
					(u_dq89b as Dictionary).erase("dqbf")
			actor.erase("dqbf")
		else:
			Rules.reset_segment_states(actor, units)


	if not target.is_empty():
		target.erase("no_revive_mark")
	var skill: Dictionary = actor.get("skill_dict", {})
	var raw_level := int(actor.get("skill_level", 1))
	var skill_name := String(actor.get("skill", ""))
	var skill_id_eff := int(actor.get("skill_id", 0))
	var counter_dict_v: Variant = opts.get("counter_skill_dict", null)
	if counter_dict_v is Dictionary:
		skill = (counter_dict_v as Dictionary).duplicate(true)
		raw_level = int(opts.get("counter_skill_level", raw_level))
		skill_name = String(opts.get("counter_skill_name", skill_name))
		skill_id_eff = int(opts.get("counter_skill_id", int(skill.get("id", skill_id_eff))))
	if not target.is_empty():
		Rules.record_arrow_stance_hit(target, skill_id_eff, _battle_war_id, _event_base())
	# 124740 开局清零；本作战内一旦悲天悯人、死门或 51+ID90 出手，整场禁复活。
	if Rules.dssm_trigger(actor, skill_id_eff, _event_base(), _battle_war_id):
		_battle_dssm = 1
	_set_audit_context(actor, target, target.get("cell", opts.get("aim_cell", Vector2i(-1, -1))) if not target.is_empty() else opts.get("aim_cell", Vector2i(-1, -1)), skill_id_eff, int(opts.get("actz", 1)))
	var mp_cost := _skill_mp(skill, actor) if not skill.is_empty() else 0
	var mp := int(actor.get("mp", 0))

	# 内力不足则逐级下探，最低 1 级（src: 96912-96921）
	var level := Rules.affordable_level_from_lv(raw_level, mp, mp_cost)
	var power := 0

	var primary: bool = bool(opts.get("primary", true))
	var skip_fx: bool = bool(opts.get("skip_fx", false))
	var is_sync: bool = bool(opts.get("is_sync", DisplayServer.get_name() == "headless"))

	if not is_sync:
		_hold_vitals(target, float(opts.get("impact_delay", 0.0)))
	var used_skill := not skill.is_empty()
	var level_note := "（内力不足，降为 %d 级）" % level if used_skill and level < raw_level else ""

	# Round 18/19：出手时的内功被动（小无相 XWHZ；龙象 LXCS 生成；src: 129289-129307 / 126226-126293）
	if target.is_empty() and skill_id_eff in [102, 156]:
		if not is_sync:
			var miss_style := Rules.fight_anim_pick(actor.get("fight_style_frames_arr", []), actor.get("fight_style_delay_arr", []), 4 if skill_id_eff == 156 else 12, int(segment_state.get("ngxs", 0)))
			actor["act_style"] = miss_style.style
			actor["act_style_frames"] = miss_style.frames
			actor["act_style_start"] = miss_style.start
			actor["act_delay"] = miss_style.delay
			actor["dir"] = _calc_towards(actor.cell, opts.aim_cell)
			_begin_strike(actor, float(opts.windup_dur))
			AudioManager.play_sfx(resolve_skill_atk_sfx(skill))
			_spawn_popup(actor.cell, "落空", Color(0.98, 0.72, 0.36), 1, 20, 0.0, 0.95, false, "note", "miss")
		return
	if not segment_state.has("passive_use"):
		Rules.prepare_inner_force(actor, skill_id_eff, _event_base(), segment_state, opts.get("attacker_special_opts",{}))
		var use_opts: Dictionary = {"base": _event_base(), "actz_override": int(opts.get("actz", 2 if is_combo else 1)), "lxcs_zddh":_battle_war_id}
		use_opts["lxcs_ngjl"] = int(segment_state.ngjl)
		var puo_v: Variant = opts.get("passive_use_opts", null)
		if puo_v is Dictionary:
			for puk in (puo_v as Dictionary).keys():
				use_opts[puk] = (puo_v as Dictionary)[puk]
		var use_res: Dictionary = Rules.apply_passive_on_skill_use(actor, skill_id_eff, use_opts)
		segment_state["passive_use"] = use_res
		if use_res.has("palm_title"):
			_spawn_popup(actor.cell, String(use_res.palm_title), Color("ffdb84"), 2, 23)
		if bool(use_res.get("gained", false)):
			_spawn_popup(actor.cell, "小无幻真%d" % int(use_res.get("xwhz_count", 0)),
				Color(0.76, 0.66, 0.98), 1, 20)
		if bool(use_res.get("lxcs_gained", false)):
			var lx_n: int = int(use_res.get("lxcs", 0))
			_spawn_popup(actor.cell, "龙象·%d龙%d象" % [lx_n, lx_n], Color(0.98, 0.78, 0.36), 1, 20)

	# 内功攻击（伤害类型==1 且 攻击范围∈{0,3}）：不扣生命，走 War_WugongHurtNeili 扣/吸内力
	# src: dream_v2_zh.lua:137553-137606
	if used_skill and Rules.is_neili_attack_skill(skill) \
			and Rules.can_use_skill_as_attack(int(actor.get("person_id", -1)), int(actor.get("skill_slot", 0)),
				int(actor.get("skill_id", 0)), skill, _event_base(), actor):
		var na: Dictionary = Rules.exec_neili_attack(actor, target, skill, mini(level, 10), {"base": _event_base()})
		if bool(na.get("ok", false)):
			var drained_n: int = int(na.get("drained", 0))
			var gain_mp_n: int = int(na.get("gain_mp", 0))
			var gain_max_n: int = int(na.get("gain_mp_max", 0))
			if drained_n > 0:
				_spawn_popup(target.cell, "内力-%d" % drained_n, Color(0.42, 0.74, 0.98), 0, 22)
			if gain_mp_n != 0:
				_spawn_popup(actor.cell, "内力%+d" % gain_mp_n, Color(0.36, 0.88, 0.72), 0, 20)
			if gain_max_n > 0:
				_spawn_popup(actor.cell, "内力上限+%d" % gain_max_n, Color(0.72, 0.92, 0.44), 1, 18)
			if _status_label != null:
				var note_n: String = "%s 运转「%s」：%s 内力-%d" % [
					String(actor.get("name", "")), skill_name, String(target.get("name", "")), drained_n]
				if gain_mp_n != 0:
					note_n += "，自身内力%+d" % gain_mp_n
				if gain_max_n > 0:
					note_n += "，内力上限+%d" % gain_max_n
				_status_label.text = note_n
			return

	var combo_info: Dictionary = {}
	if not is_combo:
		if opts.has("precomputed_combo"):
			combo_info = opts["precomputed_combo"] as Dictionary
		else:
			combo_info = Rules.find_combo_partner(actor, target, units, skill, _event_base())
	var combo_triggered: bool = bool(combo_info.get("triggered", false))
	# 170665–170821：同一行动的自然追加段仍把 ZHEN_ID 传给 War_ShowFight，
	# 原版每段都会按 WAR.WGZH/TWHJ 生成合击标题；保留合击报幕与身份。
	# 但首段起手的专属暗幕/连线仍只由 primary 的 fire_windup 触发，不套用单人宗师暗幕。
	var combo_present: bool = combo_triggered

	var actor_prev_rage: int = int(actor.get("rage", 0))
	var target_prev_rage: int = int(target.get("rage", 0))
	var is_raging_pre: bool = actor_prev_rage >= Rules.RAGE_MAX
	var submove_info: Dictionary = {"triggered": false, "name": "", "ang": 0}
	if used_skill:
		if opts.has("precomputed_submove"):
			submove_info = opts["precomputed_submove"] as Dictionary
		else:
			var move_user := actor
			if opts.has("counter_skill_id"):
				move_user = actor.duplicate()
				move_user.merge({"skill_id":skill_id_eff, "skill_dict":skill, "tszs":0}, true)
			submove_info = _roll_skill_submove_and_ang(move_user, is_raging_pre, segment_state)
	var submove_name: String = String(submove_info.get("name", "")) if bool(submove_info.get("triggered", false)) else ""
	var submove_ang: int = int(submove_info.get("ang", 0))

	var offset: int = absi(int(target.cell.x) - int(actor.cell.x)) + absi(int(target.cell.y) - int(actor.cell.y))
	var ctx := {
		"power": power,
		"skill_dict": skill,
		"ang": submove_ang,
		"combat_qi": true,
		"gsdn": int(opts.get("gsdn", 0)),
		"wjsyj": skill_id_eff == 47 and bool(submove_info.get("wjsyj", false)),
		"dng": 0,
		"my_wuxue": _team_wuxue(actor),
		"enemy_wuxue": _team_wuxue(target),
		"difficulty": maxi(1, int(_head.get("难度", 1))),
		"offset": offset,
		# Lua instruct_16 reads the active party. Friendly story NPCs can fight alongside it.
		"attacker_in_team": bool(actor.get("is_party", actor.get("team", "") == "ally")),
		"take_pill": _take_pill,
		"defender_in_team": bool(target.get("is_party", target.get("team", "") == "ally")),
		"attacker_in_party": bool(actor.get("is_party", false)),
		"defender_in_party": bool(target.get("is_party", false)),
		"enemy_alive": _alive_count(String(target.get("team", ""))),
		"allow_crit": bool(opts.get("allow_crit", true)),
		"crit_roll100": int(opts.get("crit_roll100", actor.get("crit_roll100_override", -1))),
		"allow_effects": bool(opts.get("allow_effects", true)),
		"counter_ang_add": int(opts.get("counter_ang_add", 0)),
		"xnh_actz": int(opts.get("actz", 1)),
		"xnhyp_pid": int(actor.get("xnhyp", -1)),
		"is_wofang": Rules.is_wofang(target),
		"zddh": _battle_war_id,
		"dysz": int(target.get("dysz", 0)),
		"base": _event_base(),
		# Round 92：内讧 NZQK>0 时同阵营目标同样按敌方结算（IsEnemy 96884-96895）
		"nzqk": int(opts.get("nzqk", _nzqk_mode_cur)),
		"act": int(opts.get("dugu_act", opts.get("actz", 1))),
		"dzxy": opts.has("counter_damage_mult"),
		"dzxylv": roundi(float(opts.get("counter_damage_mult", 0.0)) * 100.0),
		"ldjx": bool(actor.get("ldjx", false)),
		"rate_segment": segment_state,
		"rate_units": units,
	}
	ctx.merge(_battle_line_counts(), true)
	ctx["attacker_book_reputation"] = _book_route_reputation(actor)
	ctx["defender_book_reputation"] = _book_route_reputation(target)
	if Game != null and Game.event_ctx != null:
		ctx["hero_moral"] = int(Game.event_ctx.person(0).get("品德", 0))
		ctx["reputation_625"] = int(Game.event_ctx.person(625).get("声望", 0))
	ctx["enemy_hit_count"] = int(opts.get("enemy_hit_count", 1 if actor.get("team") != target.get("team") else 0))
	if ctx.nzqk == 2 and int(_nzqk_state.get("pzid", -1)) >= 0:
		for member in units:
			if int(member.get("person_id", -1)) == int(_nzqk_state.pzid):
				ctx["pz_unit"] = member
				break
	# Round 60：590 共赴共享连击/暴击（搭档 rates 相加）与御兽 YSBH 存活标记
	var gf_add60: Dictionary = Rules.gf_partner_rates(actor, units, _tgrts_base() if actor.has("zl_lwx") else _event_base())
	ctx["gf_combo_add"] = int(gf_add60.get("combo", 0))
	ctx["gf_crit_add"] = int(gf_add60.get("crit", 0))
	var ysbh60: Dictionary = Rules.ysbh_flags(units, _event_base())
	ctx["ysbh_owner649"] = bool(ysbh60.get("owner649", false))
	ctx["ysbh_pet649"] = bool(ysbh60.get("pet649", false))
	# Round 55：共享气防 dng 管线（hurt_life 公式与一阳指·点破 YDPQ 均使用该 dng；calc_shaqi 不再重复计算）
	# Round 84：内功护体保底 + 六如真意入口（War_WugongHurtLife 内功循环）在实战中启用；独孤九剑招式 JJZS
	ctx["ng_huti"] = true
	if bool(actor.get("tsfj",false)):
		var duel_base := _tgrts_base()
		ctx["NetBattle"] = int(duel_base.get("NetBattle",0))
		ctx["BossRush"] = int(duel_base.get("BossRush",0))
	ctx["jjzs"] = int(actor.get("jjzs", 0))
	ctx["gold"] = _battle_gold()
	ctx["sxtj"] = _turn_ticks
	ctx["weather"] = int(_head.get("天气", -1))
	ctx["dng"] = Rules.calc_defense_qi(actor, target, ctx)
	ctx["dng_resolved"] = true
	# Round 45：攻方特殊天赋提前到受击/闪避前结算（QZMZ 强制命中、CHKP/YDPQ 等标记需在本次命中生效）
	var att_sp_opts: Dictionary = {"base": _event_base(), "baihua":opts.get("baihua", {})}
	var aso_v: Variant = opts.get("attacker_special_opts", null)
	if aso_v is Dictionary:
		for asok in (aso_v as Dictionary).keys():
			att_sp_opts[asok] = (aso_v as Dictionary)[asok]
	# Round 74：传入 actz/fightnum 供剑中藏锥耗物与 566 叠层判定；并探测同队 615（破隐一击）
	att_sp_opts["segment_effects"] = segment_state
	if opts.get("passive_hit_opts",{}).has("zxzq_roll100"):
		att_sp_opts["zxzq_roll100"] = opts.passive_hit_opts.zxzq_roll100
	att_sp_opts["actz"] = int(opts.get("actz", 1))
	att_sp_opts["act"] = int(opts.get("actz", 2 if is_combo else 1))
	att_sp_opts["raging_before_attack"] = is_raging_pre
	att_sp_opts["fightnum"] = int(opts.get("fightnum", opts.get("actz", 1)))
	att_sp_opts["evil"] = int(ctx.evil)
	att_sp_opts["initial_ang"] = submove_ang
	att_sp_opts["submove_name"] = submove_name
	att_sp_opts["effective_level"] = level
	var prior_combo: Dictionary = opts.get("followup_clock", {}).get("combo_protection", {})
	att_sp_opts["wgzh"] = bool(prior_combo.get("wgzh", false)) or (combo_triggered and bool(combo_info.get("is_legend", false)))
	att_sp_opts["twhj"] = bool(prior_combo.get("twhj", false)) or (combo_triggered and not bool(combo_info.get("is_legend",false)) and Rules.given_wg(actor, skill_id_eff))
	att_sp_opts["combo_partner"] = combo_info.get("partner", {})
	att_sp_opts["dzxy"] = bool(ctx.dzxy)
	var ally615_74 := Rules.stick_clone(actor, units, _event_base())
	if not ally615_74.is_empty():
		att_sp_opts["has_ally615"] = true
		att_sp_opts["ally615_unused_pid"] = int(actor.get("person_id", -1))
		att_sp_opts["jxjs615"] = int(ally615_74.get("jxjs", 0))
	att_sp_opts["ryzs"] = 1 if bool(opts.get("is_counter", false)) else int(actor.get("ryzs", opts.get("ryzs", 1)))
	ctx["ryzs"] = att_sp_opts.ryzs
	# Round 91：KFZS 招式选择值透传（太玄 102 / 金蛇 40 / 弹指 18 消费端）
	att_sp_opts["tszs"] = int(actor.get("tszs", opts.get("tszs", 0)))
	att_sp_opts["units"] = units
	att_sp_opts["zddh"] = _battle_war_id
	if skill_id_eff == 11 and Game != null and Game.event_ctx != null:
		att_sp_opts["moral"] = int(Game.event_ctx.person(0).get("品德", 0))
	if _melee_mode == 1:
		_melee_hit(actor, target, segment_state)
	if not segment_state.has("friendly"):
		# 124668 每段 WAR.WS 初值为 0：上一段掷出的免误伤不能带到下一段。
		actor.erase("ws")
	if not segment_state.has("talent_attack"):
		var visual_events: Array = []
		att_sp_opts["cast_visual_events"] = visual_events
		segment_state["talent_attack"] = Rules.attacker_special_bonus(actor, skill, _event_base(), att_sp_opts)
		att_sp_opts.erase("cast_visual_events")
		segment_state["cast_special_visual"] = visual_events
		Rules.TalentAttack.drain_mastery(Rules, actor, segment_state.talent_attack, Game.event_ctx if _embedded and Game != null else null)
		segment_state.talent_attack.ang_add += int(segment_state.passive_use.get("ang_add", 0))
		var xikuang_result := Rules.xikuang_roar(actor,units,_event_base())
		if not xikuang_result.title.is_empty():
			segment_state.talent_attack.events.append(xikuang_result.title)
			if xikuang_result.charged and bool(actor.get("is_party",false)) and Game.event_ctx != null:
				var person: Dictionary = Game.event_ctx.person(58)
				person["品德"] = actor.virtue
				person["内力最大值"] = actor.mp_max
				person["内力"] = 0
			for enemy in xikuang_result.targets:
				if int(enemy.hp) <= 0:
					enemy["alive"] = false
					enemy["death_t"] = 0.0
					Rules.apply_kill_marks(actor,enemy)
					Rules.pet_on_death(enemy,units,_event_base())
					for affected in Rules.TalentStatus.ally_death(enemy,units,_event_base(),Rules):
						_recalc_unit_speed(affected)
					Rules.sync_target_marks(units)
				else:
					_recalc_unit_speed(enemy)
			if not bool(target.get("alive",true)): return
		if Rules.qixin_haitang(actor,units,_event_base()) > 0:
			segment_state.talent_attack.events.append("七心海棠")
		var lion_hits: Array = TalentDefense.lion_roar(Rules, actor, skill_id_eff, units, _event_base(), att_sp_opts)
		if not lion_hits.is_empty() and not segment_state.talent_attack.events.has("狮王咆哮"):
			segment_state.talent_attack.events.append("狮王咆哮")
		for roar in lion_hits:
			var roar_target: Dictionary = roar.unit
			_spawn_popup(roar_target.cell, "狮王咆哮", Color(0.88, 0.70, 0.40), 2, 20)
			if int(roar_target.get("hp", 0)) <= 0:
				roar_target["alive"] = false
				roar_target["death_t"] = 0.0
				Rules.apply_kill_marks(actor, roar_target)
				Rules.pet_on_death(roar_target, units, _event_base())
				for member in Rules.TalentStatus.ally_death(roar_target, units, _event_base(), Rules):
					_recalc_unit_speed(member)
				Rules.sync_target_marks(units)
			else:
				_recalc_unit_speed(roar_target)
		var bihai_hits: Array = Rules.TalentAttack.bihai(Rules,actor,units,_event_base(),att_sp_opts)
		if not bihai_hits.is_empty() and not segment_state.talent_attack.events.has("魔音·碧海潮生曲"):
			segment_state.talent_attack.events.append("魔音·碧海潮生曲")
		for event in bihai_hits:
			var victim: Dictionary = event.target
			_spawn_popup(victim.cell, "碧海潮生曲 内力-%d" % int(event.mp_loss), Color(0.45,0.72,1.0),1,20)
			if int(event.damage) > 0:
				_spawn_popup(victim.cell, "碧海潮生曲 -%d" % int(event.damage),Color(0.8,0.75,1.0),2,20)
			if int(victim.hp) <= 0:
				victim["alive"] = false
				victim["death_t"] = 0.0
				Rules.apply_kill_marks(actor, victim)
				Rules.pet_on_death(victim, units, _event_base())
				for affected in Rules.TalentStatus.ally_death(victim, units, _event_base(), Rules):
					_recalc_unit_speed(affected)
				Rules.sync_target_marks(units)
			else:
				_recalc_unit_speed(victim)
		if not bool(target.get("alive", true)):
			return
		if skill_id_eff == 73:
			var qixian_hits: Array = Rules.TalentAttack.qixian(Rules, actor, units, _event_base(), att_sp_opts)
			if not qixian_hits.is_empty() and not segment_state.talent_attack.events.has("七弦无形剑气"):
				segment_state.talent_attack.events.append("七弦无形剑气")
			for event in qixian_hits:
				var victim: Dictionary = event.target
				_spawn_popup(victim.cell, "七弦无形剑气 -%d" % int(event.damage), Color(0.8, 0.75, 1.0), 1, 20)
				if int(victim.hp) <= 0:
					victim["alive"] = false
					victim["death_t"] = 0.0
					Rules.apply_kill_marks(actor, victim)
					Rules.pet_on_death(victim, units, _event_base())
					for affected in Rules.TalentStatus.ally_death(victim, units, _event_base(), Rules):
						_recalc_unit_speed(affected)
					Rules.sync_target_marks(units)
			if not bool(target.get("alive", true)):
				return
	var att_special_pre: Dictionary = segment_state["talent_attack"]
	if bool(att_special_pre.get("tianquan", false)):
		actor["bpqf"] = 1
	if int(att_special_pre.get("wtkm", 0)) > 0:
		actor["wtkm"] = int(att_special_pre.wtkm)
		ctx["wtkm"] = int(att_special_pre.wtkm)
	# 同一出招段的第二名及后续目标复用七星与叠刀状态，不重复掷骰或消费层数。
	if int(segment_state.get("beidou_star", 0)) > 0:
		Rules.TalentAttack.beidou_flags(actor,int(segment_state.beidou_star),level >= Rules.LEVEL_CAP)
	var fold_count := int(att_special_pre.get("fold_count", 0))
	if fold_count >= 2:
		actor["hxyd"] = fold_count
		if fold_count >= 4: actor["qzmz"] = 1
		if fold_count >= 5: actor["bpqf"] = 1
		if fold_count >= 6: actor["sqdd"] = 1
	if int(att_special_pre.get("firearm_mode", 0)) > 0:
		# 同一段其他受击者共享枪械标记及本段耗弹。
		actor["xyhq"] = int(att_special_pre.firearm_mode)
		actor["qzmz"] = 1
	# 人物威力需要在攻方特殊状态产生后计算（如五毒神掌随机倍率 HTS）。
	if used_skill:
		var power_opts := {"weather": int(_head.get("天气", -1)), "dzxy": int(ctx.dzxy),
			"tszs": int(att_sp_opts.tszs)}
		if counter_dict_v is Dictionary:
			power_opts["raw_kungfulv"] = 990 if level >= 11 else (level - 1) * 100
		if Game != null and Game.event_ctx != null:
			power_opts["reputation_625"] = int(Game.event_ctx.person(625).get("声望", 0))
		power = Rules.resolved_skill_power(actor, skill, level, _event_base(), power_opts)
		ctx["power"] = power
	if not segment_state.has("friendly"):
		# WGZH、TWHJ 在本行动确定，124668 只重置段内 WS。
		var prior: Dictionary = opts.get("followup_clock", {}).get("combo_protection", {})
		att_sp_opts["zddh"] = _battle_war_id
		att_sp_opts["skill_level"] = raw_level
		att_sp_opts["center"] = opts.get("cast_center", target.cell)
		att_sp_opts["units"] = units
		var protects := Rules.segment_friendly_protection(actor, skill_id_eff, _event_base(), att_sp_opts)
		segment_state["friendly"] = {
			"ws":int(protects),
			"wgzh":bool(prior.get("wgzh", actor.get("wgzh", false))) or bool(att_special_pre.get("jade_combo", false)) or (combo_triggered and bool(combo_info.get("is_legend", false))),
			"twhj":bool(prior.get("twhj", actor.get("twhj", false))) or bool(att_sp_opts.get("twhj",false)),
			"ypyy":int(actor.get("ypyy", 0)),
		}
	elif int(segment_state.friendly.get("ypyy", 0)) > 0:
		actor["ypyy"] = int(segment_state.friendly.ypyy)
	if actor.get("team") == target.get("team") and not Rules.friendly_hit_allowed(actor, target, int(ctx.nzqk), segment_state.friendly, _event_base()):
		return
	if att_special_pre.has("dunjia_death_roll10"):
		ctx["dunjia_death_roll10"] = att_special_pre.dunjia_death_roll10
	ctx["att_special_pre"] = att_special_pre
	var attack_type := Rules.skill_jy_int(skill, "武功类型", Rules._content_wugong_type(skill_id_eff))
	if skill_id_eff == 180 and Rules.match_id(int(actor.get("person_id", -1)), 556, _event_base()):
		# War_ShowFight 136252–136288：如意按招式选动画，默认轻击。
		attack_type = [5, 1, 1, 3, 3, 3, 4, 4][clampi(int(att_sp_opts.ryzs), 1, 8) - 1]
	var ngxs := int(segment_state.get("ngxs", 0))
	ctx["ngxs"] = ngxs
	if attack_type in [12, 13] and used_skill:
		skill_name += "·" + ["土拳", "火指", "木剑", "金刀", "水奇"][clampi(ngxs, 1, 5) - 1]
	# 追加段独立选套，直到它的起手时刻才替换上一段的动作。
	if opts.has("segment_style") and opts.segment_style.is_empty():
		var next_style := Rules.fight_anim_pick(actor.get("fight_style_frames_arr", []), actor.get("fight_style_delay_arr", []),
			attack_type, ngxs)
		opts.segment_style.merge({"act_style":next_style.style, "act_style_frames":next_style.frames,
			"act_style_start":next_style.start, "act_delay":next_style.delay})
	if primary:
		var style := Rules.fight_anim_pick(actor.get("fight_style_frames_arr", []), actor.get("fight_style_delay_arr", []),
			attack_type, ngxs)
		actor["act_style"] = style.style
		actor["act_style_frames"] = style.frames
		actor["act_style_start"] = style.start
		actor["act_delay"] = style.delay
		if combo_triggered:
			var partner: Dictionary = combo_info.get("partner", {})
			if not partner.is_empty():
				var partner_style := Rules.fight_anim_pick(partner.get("fight_style_frames_arr", []), partner.get("fight_style_delay_arr", []), attack_type, ngxs)
				partner["act_style_frames"] = partner_style.frames
				partner["act_style_start"] = partner_style.start
				partner["act_delay"] = partner_style.delay
	elif combo_triggered:
		# 追加段由 _prepare_extra_visual 延迟起手；先在结算时给伙伴选好本段动作。
		var follow_partner: Dictionary = combo_info.get("partner", {})
		if not follow_partner.is_empty():
			var follow_style := Rules.fight_anim_pick(follow_partner.get("fight_style_frames_arr", []), follow_partner.get("fight_style_delay_arr", []), attack_type, ngxs)
			follow_partner["act_style_frames"] = follow_style.frames
			follow_partner["act_style_start"] = follow_style.start
			follow_partner["act_delay"] = follow_style.delay



	# Round 89：四象掌法·太极生两仪·两仪生四象 → 特效文字1 + 目标 9×9 范围标记（src: 135479-135489 / 138026-138038）
	if skill_id_eff == 170 and int(actor.get("sxlj", 0)) == 1 and int(actor.get("sxjy", 0)) > 0 \
			and not target.is_empty():
		var sx_txt89: String = "四象掌法·太极生两仪·两仪生四象"
		var prev_sx89: String = String(actor.get("effect_text1", ""))
		actor["effect_text1"] = sx_txt89 if prev_sx89.is_empty() else prev_sx89 + "+" + sx_txt89
		(segment_state.get("cast_special_visual", []) as Array).append(sx_txt89)
		var sx_cells89: Array[Vector2i] = Rules.sixiang_mark_cells(opts.get("cast_center", target.cell), WAR_SIZE)
		for sc89 in sx_cells89:
			_war_map_mark4[sc89] = 1
		actor["mark4_count"] = sx_cells89.size()

	if not segment_state.has("item_cost_paid"):
		if int(att_special_pre.get("use_item30", 0)) == 1:
			_battle_remove_item(30)
		if int(att_special_pre.get("use_item28", 0)) == 1:
			_battle_remove_item(28)
		if int(att_special_pre.get("use_item312", 0)) == 1:
			_change_battle_bag(312, -1)
		segment_state["item_cost_paid"] = true
	if used_skill and not bool(ctx.ldjx):
		var preempt := Rules.consume_dugu_flaw(actor, target, skill_id_eff, ctx, _event_base())
		if not preempt.is_empty():
			_dugu_preempt(target, preempt.target, is_sync)
			if not bool(actor.get("alive", true)) or int(actor.get("hp", 0)) <= 0:
				actor["_attack_interrupted"] = true
				return
	# Round 19：受击前被动（蛤蟆功 95 蓄力/一阳指削半；葵花移形 105/89+105 减伤标记；src: 97117-97187 / 105501-105555）
	var _w_hit: int = int(_head.get("天气", -1))
	var hit_opts: Dictionary = {
		"base": _event_base(), "skill_id": skill_id_eff,
		"weather": _w_hit,
		"weather4": RogueSystemScript.is_weather_type(_w_hit, 4),
	}
	var huo_v: Variant = opts.get("passive_hit_opts", null)
	if huo_v is Dictionary:
		for hok in (huo_v as Dictionary).keys():
			hit_opts[hok] = (huo_v as Dictionary)[hok]
	# Round 32：天罗地网 141 天网恢恢·疏而不漏 → 强制命中（令本次不可闪避）
	var force_hit_opts: Dictionary = {}
	var fho_v: Variant = opts.get("force_hit_opts", null)
	if fho_v is Dictionary:
		force_hit_opts = fho_v as Dictionary
	var force_hit_forced: bool = Rules.passive_tianluo_force_hit(actor, _event_base(), force_hit_opts)
	if force_hit_forced:
		hit_opts["can_dodge"] = false
		_spawn_popup(actor.cell, "天网恢恢·疏而不漏", Color(0.86, 0.94, 0.62), 1, 20)
	# Round 45：QZMZ（太玄/十步一杀/北斗等标记）令本次不可闪避（src: 188812-188813）
	# 126200: this segment only, shared by every target of the sixth palm.
	var palm: Dictionary = segment_state.get("passive_use", {})
	if bool(actor.get("qzmz", false)) or (bool(palm.get("qsrl_gained", false)) and int(palm.get("qsrl", 0)) == 6):
		hit_opts["can_dodge"] = false
	if int(actor.get("jsyx", 0)) == 1:
		var delta_sword: Vector2i = actor.cell - target.cell
		if absi(delta_sword.x) + absi(delta_sword.y) <= 15:
			hit_opts["can_dodge"] = false
# Round 90：破绽链入口判定（原版 104222 早于 105501 葵花移形 / 105426 CanDodge）；
	#   结果缓存到 ctx["ws_judge"] 供 hurt_life 复用（避免重复 roll 与重复副作用），
	#   闪避/减伤标志交给 apply_passive_pre_hit 单次消费。
	hit_opts["tldw"] = force_hit_forced
	var ws_judge_opts: Dictionary = {}
	for wsok90 in hit_opts.keys():
		ws_judge_opts[wsok90] = hit_opts[wsok90]
	for wsc90 in ctx.keys():
		if not ws_judge_opts.has(wsc90):
			ws_judge_opts[wsc90] = ctx[wsc90]
	ws_judge_opts["def_time"] = float(target.get("atb", 0.0))
	ws_judge_opts["skill_id"] = skill_id_eff
	ws_judge_opts["apply_mastery"] = used_skill and skill_id_eff > 0
	if _battle_war_id in [104, 333]:
		ws_judge_opts["formation_units"] = units
		if _embedded and Game != null and Game.event_ctx != null:
			var p401: Dictionary = Game.event_ctx.persons.get(401, {})
			ws_judge_opts["reputation_401"] = int(p401.get("声望", 0))
	var ws_judge90: Dictionary = Rules.weakspot_judge(actor, target, ws_judge_opts, skill)
	ctx["ws_judge"] = ws_judge90
	ctx["ws_tier"] = int(ws_judge90.get("tier", 0))
	hit_opts["ws_tier"] = int(ws_judge90.get("tier", 0))
	hit_opts["ws_flags"] = ws_judge90.get("flags", {})
	var ws_dev90: Variant = ws_judge90.get("def_events", [])
	if ws_dev90 is Array:
		for wsde90 in (ws_dev90 as Array):
			_spawn_popup(target.cell, String(wsde90), Color(0.72, 0.86, 1.0), 2, 20)

	# 98758–98788、165471。每个受击目标单独统计，连击和下一人不继承。
	if skill_id_eff in [72,121] and Rules.match_id(Rules._unit_pid(actor),33,_event_base()) and int(Rules._raw_props(actor).get("六如觉醒",0)) > 0:
		_apply_star_board(target.cell, ctx, hit_opts)
	target.erase("txdh")
	hit_opts["segment_effects"] = segment_state
	var pre_hit_res: Dictionary = Rules.apply_passive_pre_hit(actor, target, hit_opts)
	var pre_dodged: bool = bool(pre_hit_res.get("dodge", false))
	var pre_dodge_reason: String = String(pre_hit_res.get("dodge_reason", ""))
	ctx["can_dodge"] = bool(pre_hit_res.get("can_dodge", hit_opts.get("can_dodge",true)))

	# Round 62：盲目（Buff_Lime）部分命中气攻倍率（供 hurt_life → calc_shaqi 使用）
	ctx["blind_ang_mult"] = float(pre_hit_res.get("blind_ang_mult", 1.0))
	# 紫霞真气由段级招式行绘制（129019），避免在标题前额外弹一次。
	if bool(pre_hit_res.get("kfxy", false)):
		_spawn_popup(target.cell, "葵花移形", Color(0.72, 0.86, 1.0), 1, 20)
	if bool(pre_hit_res.get("hmg_halved", false)):
		_spawn_popup(target.cell, "一阳指·破蛤蟆", Color(0.98, 0.78, 0.32), 1, 20)
	if pre_dodged:
		_spawn_popup(target.cell, pre_dodge_reason if not pre_dodge_reason.is_empty() else "闪避",
			Color(0.72, 0.86, 1.0), 1, 22)
	var ws_ev90: Variant = ws_judge90.get("events", [])
	if ws_ev90 is Array:
		for wse90 in (ws_ev90 as Array):
			_spawn_popup(actor.cell, String(wse90), Color(0.98, 0.78, 0.32), 1, 20)

	# Round 36：太极宗师·难知如阴 / 无根无形（src: 99971-100043）；闪避时不触发
	var tai_ji_res: Dictionary = {"triggered": false, "hurt_mult": 1.0, "ang_mult": 1.0,
		"interrupt": false, "event": "", "xnh_consumed": false, "xnh_would_consume": false, "mode": ""}
	if not pre_dodged:
		var tai_ji_opts: Dictionary = {"base": _event_base(), "tldw": force_hit_forced, "defer_xnh_consume": true}
		var tjo_v: Variant = opts.get("tai_ji_def_opts", null)
		if tjo_v is Dictionary:
			for tjok in (tjo_v as Dictionary).keys():
				tai_ji_opts[tjok] = (tjo_v as Dictionary)[tjok]
			tai_ji_opts["defer_xnh_consume"] = true
		tai_ji_res = Rules.tai_ji_zongshi_defense(actor, target, _event_base(), tai_ji_opts)
		ctx["tai_ji_hurt_mult"] = float(tai_ji_res.get("hurt_mult", 1.0))
		var tj_ang_m: float = float(tai_ji_res.get("ang_mult", 1.0))
		if tj_ang_m != 1.0:
			ctx["tai_ji_ang_mult"] = tj_ang_m
	var cast_hit_visual: Array = []
	var cast_guard_visual: Array = []
	var mrsz_res: Dictionary = {}
	var res: Dictionary
	if pre_dodged:
		res = {"hurt": 0.0, "crit": false, "raging": false, "shaqi": 0,
			"inflict_hurt": 0, "inflict_poison": 0, "inflict_seal": 0}
	else:
		# Round 83：大力金刚指（武功125）断筋碎骨标记 DLJGZ（src: 133407-133429）
		if skill_id_eff == 125:
			var dlgz_base: Dictionary = _event_base()
			var dlgz_ok: bool = int(actor.get("lqz", 100 if int(actor.get("rage", 0)) >= Rules.RAGE_MAX else 0)) == 100 \
				or Rules.passive_jlsd(actor, 40, 80, dlgz_base, int(opts.get("dljgz_roll100", -1)))
			var dlgz_act_ok: bool = int(opts.get("actz", 1)) == 1 \
				or Rules.match_id(int(actor.get("person_id", -1)), 628, dlgz_base)
			if dlgz_ok and dlgz_act_ok:
				actor["dljgz"] = 1
			else:
				actor.erase("dljgz")
		else:
			actor.erase("dljgz")
		ctx["commit_hit"] = true
		ctx["units"] = units
		ctx["defender_enemy_alive"] = _alive_count(String(actor.get("team", "")))
		ctx["wgzh"] = bool(att_sp_opts.get("wgzh", false))
		if used_skill and skill_id_eff == 73:
			_apply_qpxg_aura(actor, skill_id_eff, bool(ctx.wgzh))
		if opts.has("qk_reflect_rolls"):
			ctx["qk_reflect_rolls"] = opts.qk_reflect_rolls
		# NZFT 跟随本次攻击的各段，反击不能继承外层的反弹目标（136764-136787）。
		if not bool(opts.get("is_counter", false)) and int(ctx.get("nzqk", 0)) == 1 \
				and int(_nzqk_state.get("nzft", -1)) == int(target.get("person_id", -1)):
			ctx["nzft"] = int(_nzqk_state.get("nzft", -1))
			ctx["units"] = units
			ctx["wgzh"] = bool(att_sp_opts.get("wgzh", false))
			if opts.has("nzft_rolls"):
				ctx["nzft_rolls"] = opts["nzft_rolls"]
		ctx["actz"] = int(opts.get("actz", 1))
		if Rules.uses_friendly_damage(actor, target):
			ctx["units"] = units
		if skill_id_eff == 164:
			for key in ["jx_roll", "jx_ng_roll", "jx_78_roll"]:
				if opts.has(key):
					ctx[key] = opts[key]
		var was_disarmed := target.has("jxzt")
		Rules.record_tdq(actor, target, _event_base(), int(ctx.nzqk))
		ctx["cast_visual_events"] = cast_hit_visual
		ctx["cast_visual_guards"] = cast_guard_visual
		res = Rules.hurt_life(actor, target, ctx)
		if int(ctx.get("dysz", 1)) == 0:
			target.erase("dysz")
		ctx.erase("cast_visual_events")
		ctx.erase("cast_visual_guards")
		if bool(ctx.get("shaolin11_awakened", false)) and Game != null and Game.event_ctx != null:
			Game.event_ctx.set_attrib(Rules._unit_pid(target), "个人觉醒", Rules.unit_awakening(target))
		if bool(res.get("talent_dodged", false)):
			pre_dodged = true
			pre_dodge_reason = String(res.get("dodge_reason", ""))
		if not was_disarmed and target.has("jxzt"):
			_refresh_disarm_bonuses(target)
		if int(res.get("heal", 0)) > 0:
			var heal := mini(int(res["heal"]), maxi(0, int(target.max_hp) - int(target.hp)))
			target.hp += heal
			if int(actor.get("ypyy", 0)) == 2 and not Rules.is_enemy_hit(actor, target, ctx):
				var relief := Rules.apply_seal_on_hit(actor, target, skill, 0, {"base":_event_base()})
				if relief.speed_recalc:
					_recalc_unit_speed(target)
					for relief_event in relief.events:
						_spawn_popup(target.cell, relief_event, Color(0.52, 1.0, 0.72), 2, 18)
			_spawn_popup(target.cell, "生命+%d" % heal, Color(0.4, 0.95, 0.52), 1, 20)
			return
		# Round 47：追杀命中刷新 ZSSDSX 至少 40 时序（src: 101610-101615）
		Rules.touch_target_marks(actor, target)
		# Round 57：ID60 逆运筋脉 tmp1000 触发提示（src: 99347-99351）
		var tl_ev: String = String(res.get("tmp1000_event", ""))
		if not tl_ev.is_empty():
			_spawn_popup(actor.cell, tl_ev, Color(0.64, 0.44, 0.96), 1, 22)
		# Round 60：87 回眸 · 美人三招防御（叠层/贵妃回眸免伤；src: 106553-106651）
		var mrsz_opts: Dictionary = {"base": _event_base(),
			"damage": int(floorf(float(res.get("hurt", 0.0))))}
		var mrsz_ov: Variant = opts.get("mrsz_opts", null)
		if mrsz_ov is Dictionary:
			for mzk in (mrsz_ov as Dictionary).keys():
				mrsz_opts[mzk] = (mrsz_ov as Dictionary)[mzk]
		mrsz_res = Rules.apply_mrsz_defense(actor, target,
			int(mrsz_opts.get("damage", 0)), mrsz_opts)
		var mrsz_ev: String = String(mrsz_res.get("mrsz_event", ""))
		if not mrsz_ev.is_empty():
			_spawn_popup(target.cell, mrsz_ev, Color(0.98, 0.72, 0.82), 1, 20)
		if bool(mrsz_res.get("nullified", false)):
			res["hurt"] = 0
			_spawn_popup(target.cell, "贵妃回眸", Color(0.86, 0.88, 1.0), 2, 22)
		if bool(mrsz_res.get("mark_attacker", false)):
			_try_guifei_shift(actor, target)
	# Round 42：参合指·看破命中后给目标挂 CHBKP（下一次攻击不可闪避；src: 106740-106746）
	if bool(actor.get("chkp", false)) and bool(target.get("alive", true)) and not pre_dodged:
		target["chbkp"] = 1
	# 87 的 MRSZBJ 已在破绽判定消费，命中后清除（104881-104891）。
	if not pre_dodged and target.has("mrszbj") and _match_id(int(actor.get("person_id", -1)), 87):
		target.erase("mrszbj")
	# Round 58：天罗地网 141 · 柔网势 TLRW 叠层（src: 106653-106739）
	if not pre_dodged:
		var rw_opts: Dictionary = {"base": _event_base()}
		var rw_v: Variant = opts.get("rouwang_opts", null)
		if rw_v is Dictionary:
			for rwk in (rw_v as Dictionary).keys():
				rw_opts[rwk] = (rw_v as Dictionary)[rwk]
		var rw_res: Dictionary = Rules.apply_tianluo_rouwang(actor, target, rw_opts)
		var rw_ev: String = String(rw_res.get("event", ""))
		if not rw_ev.is_empty():
			_spawn_popup(target.cell, rw_ev, Color(0.72, 0.86, 1.0), 1, 22)
	var raw_hurt: float = float(res.get("hurt", 0.0))
	# Round 62：盲目部分命中伤害倍率（CMMY/主角+至尊：Focus ×0.5，否则 ×0.35；src: 105479-105487）
	var blind_hm: float = float(pre_hit_res.get("blind_hurt_mult", 1.0))
	if blind_hm != 1.0:
		raw_hurt *= blind_hm
	# Round 34：心念合一伤害提升（从第一击起 +30%×ACTZ，上限 3 次；src: 101563-101577）
	if int(actor.get("xnh_active", 0)) > 0:
		raw_hurt = Rules.xnh_boost(raw_hurt, int(opts.get("actz", 1)))
		cast_hit_visual.append("心念合一")
	# 99971–100051：伤害和气攻已在规则层结算，这里只提交消耗和打断。
	if bool(tai_ji_res.get("xnh_would_consume", false)):
		if Rules.xnh_consume_immunity(actor):
			tai_ji_res["xnh_consumed"] = true
	if bool(tai_ji_res.get("interrupt", false)):
		actor["_attack_interrupted"] = true
	var tj_event: String = String(tai_ji_res.get("event", ""))
	if not tj_event.is_empty():
		_spawn_popup(target.cell, tj_event, Color(0.86, 0.92, 1.0), 1, 22)
	var fy_base := _event_base()
	if FangyuanSystemScript.is_fangyuan(fy_base) and not pre_dodged:
		raw_hurt *= FangyuanSystemScript.attack_damage_mul(actor, fy_base)
		raw_hurt *= FangyuanSystemScript.incoming_damage_mul(target, fy_base)
	var dmg: int = int(floorf(raw_hurt))
	if SpecialRules.should_instant_kill_target(_battle_war_id, int(target.get("person_id", -1))):
		dmg = maxi(dmg, int(target.hp))
	var cheat_god_hit: bool = CheatSystemScript.is_flag("god_mode") and String(target.get("team", "")) == "ally"
	if cheat_god_hit:
		dmg = 0
	elif CheatSystemScript.is_flag("one_hit_kill") and String(actor.get("team", "")) == "ally" and String(target.get("team", "")) != "ally":
		pre_dodged = false
		dmg = maxi(dmg, int(target.hp) + 9999)
	var is_crit: bool = bool(res.get("crit", false))
	var is_raging_atk: bool = bool(res.get("raging", false)) or is_raging_pre
	if not is_combo and actor_prev_rage >= Rules.RAGE_MAX:
		actor["_acted_in_rage"] = true
	var shaqi := 0
	var hit_time := int(res.get("time_penalty", 0)) if not pre_dodged and dmg > 0 else 0
	if FangyuanSystemScript.is_fangyuan(fy_base) and not pre_dodged and dmg > 0:
		var extra_qi_fy := FangyuanSystemScript.skill_extra_qi_attack(skill_id_eff, actor, fy_base)
		if extra_qi_fy > 0:
			hit_time += int(extra_qi_fy / 12)
		if primary and FangyuanSystemScript.SKILL_SHOUTS.has(skill_id_eff):
			_spawn_popup(actor.cell, String(FangyuanSystemScript.SKILL_SHOUTS[skill_id_eff]), Color(0.45, 0.96, 0.78), 2, 20)
		var ls_ratio := FangyuanSystemScript.skill_lifesteal_ratio(skill_id_eff)
		if ls_ratio > 0.0:
			var steal_hp := mini(maxi(1, int(round(float(dmg) * ls_ratio))), maxi(0, int(actor.get("max_hp", 0)) - int(actor.get("hp", 0))))
			if steal_hp > 0:
				actor["hp"] = int(actor.get("hp", 0)) + steal_hp
				_spawn_popup(actor.cell, "血蛊汲血+%d" % steal_hp, Color(0.92, 0.34, 0.36), 1, 18)
		if skill_id_eff in [191, 193, 194, 195]:
			var drain_mp := mini(int(target.get("mp", 0)), 140 if skill_id_eff == 191 else 220)
			if drain_mp > 0:
				target["mp"] = int(target.get("mp", 0)) - drain_mp
				_spawn_popup(target.cell, "魂震削内-%d" % drain_mp, Color(0.68, 0.52, 0.96), 1, 18)
		if skill_id_eff in [193, 195]:
			target["seal_deg"] = mini(100, int(target.get("seal_deg", 0)) + 25)
		if int(target.hp) - dmg <= 0 and FangyuanSystemScript.is_fangyuan_unit(int(actor.get("person_id", -1)), fy_base):
			var rp_fy: Dictionary = actor.get("raw_props", {}) if actor.get("raw_props", null) is Dictionary else {}
			if FangyuanSystemScript.morality_mode(rp_fy) == "炼天态":
				var p_hp := mini(maxi(15, int(int(actor.get("max_hp", 100)) * 0.08)), maxi(0, int(actor.get("max_hp", 100)) - int(actor.get("hp", 0))))
				var p_mp := mini(maxi(30, int(int(actor.get("mp_max", 100)) * 0.10)), maxi(0, int(actor.get("mp_max", 100)) - int(actor.get("mp", 0))))
				actor["hp"] = int(actor.get("hp", 0)) + p_hp
				actor["mp"] = int(actor.get("mp", 0)) + p_mp
				_spawn_popup(actor.cell, "炼天掠元 +%d血/+%d元" % [p_hp, p_mp], Color(0.94, 0.42, 0.42), 2, 18)

	# 立即更新战斗数值（确保无头回归与 AI 回合状态完全同步）
	var hp_after_attack := int(target.hp) - dmg
	if not pre_dodged and dmg > 0 and int(target.hp) > 0:
		Rules.TalentStatus.record_lipo_damage(actor, dmg, _event_base(), Rules)
		target.hp = Rules.TalentAttack.daci_after_damage(Rules, actor, hp_after_attack, skill_id_eff, _event_base(), int(_head.get("天气", -1)))
	else:
		target.hp = maxi(0, hp_after_attack)
	if not pre_dodged and dmg > 0:
		Rules.TalentStatus.first_hit_training(actor, target, units, _event_base(), _battle_war_id,
			Game.event_ctx if _embedded and Game != null else null, Rules)
		Rules.advance_unnamed_blade(actor, target, skill_id_eff, _battle_war_id, _event_base(), segment_state,
			Game.event_ctx if _embedded and Game != null else null)
	# Round 27：太极蓄力受击累积（src: 108777-108811）
	var tai_ji_counter_ready := false
	if not pre_dodged and dmg > 0:
		var charge: int = Rules.apply_tai_chi_charge(target, dmg, _event_base())
		tai_ji_counter_ready = dmg > 50 and charge >= 450 and bool(target.get("taiji", false)) and Rules.passive_person_kf(target, 179)
	# Round 28：技能附带异常状态（冰封系数/灼烧系数，src: 112068-113292）
	# Round 57：新增流血 WAR.LXZT 施加链与 ID150 一剑无血追加伤害
	var inf_ice: int = 0
	var inf_burn: int = 0
	var inf_bleed: int = 0
	var inf_bleed_eligible: bool = false
	var inf_bleed_events: Array = []
	var cuixin_events: Array = []
	var seal87_res: Dictionary = {}
	var st_res: Dictionary = {}
	if not pre_dodged and dmg > 0 and bool(target.get("alive", true)):
		Rules.TalentAttack.transfer_poison(Rules, actor, target, ctx)
		var _w_st: int = int(_head.get("天气", -1))
		var st_opts: Dictionary = {
			"base": _event_base(),
			"weather": _w_st,
			"weather5": RogueSystemScript.is_weather_type(_w_st, 5),
		}
		var sso_v: Variant = opts.get("skill_status_opts", null)
		if sso_v is Dictionary:
			for ssok in (sso_v as Dictionary).keys():
				st_opts[ssok] = (sso_v as Dictionary)[ssok]
		# Round 87：命中封穴链（src: 111008-111747）——最终伤害>80 且「可封穴」时按伤害档位写入 seal_deg，
		#   替代此前 hurt_life 内「武功类型2 → 封穴+1」的未证实近似；同函数处理 YPYY==2 非敌方命中解穴 -10
		st_opts["warid"] = _battle_war_id
		st_opts["hero_mp_type"] = _hero_neili_nature()
		st_opts["weakspot_tier"] = int(ctx.get("ws_tier", 0))
		st_opts["nzqk"] = int(ctx.nzqk)
		if Rules.TalentStatus.congeal(actor, target, skill_id_eff, _event_base(), segment_state, st_opts, Rules):
			inf_bleed_events.append("凝血")

		seal87_res = Rules.apply_seal_on_hit(actor, target, skill, dmg, st_opts)
		st_opts["xlqb"] = int(ctx.get("xlqb",0))
		st_res = Rules.apply_skill_statuses(actor, target, skill, dmg, st_opts)
		if int(st_res.get("ruanwei_poison", 0)) > 0:
			_spawn_popup(actor.cell, "中毒+%d" % int(st_res.ruanwei_poison), Color(0.5, 0.8, 0.3), 1, 20)
		if int(st_res.get("forge_poison", 0)) > 0:
			_spawn_popup(target.cell, "中毒+%d" % int(st_res.forge_poison), Color(0.5, 0.8, 0.3), 1, 20)
		inf_ice = int(st_res.get("ice_added", 0))
		inf_burn = int(st_res.get("burn_added", 0))
		inf_bleed = int(st_res.get("bleed_added", 0))
		inf_bleed_eligible = bool(st_res.get("bleed_eligible", false))
		var st_dmg_add: int = int(st_res.get("damage_add", 0))
		if st_dmg_add > 0 and not cheat_god_hit:
			target.hp = maxi(0, int(target.hp) - st_dmg_add)
			dmg += st_dmg_add
		var st_bev: Variant = st_res.get("bleed_events", [])
		if st_bev is Array:
			for be_v in (st_bev as Array):
				inf_bleed_events.append(String(be_v))
		# Round 53：56/57 奇门遁甲 景门冰封/杜门灼烧/死门禁复活
		var dj_st: Dictionary = Rules.apply_dunjia_attack_status(actor, target, _event_base(), _battle_war_id)
		inf_ice += int(dj_st.get("ice_added", 0))
		inf_burn += int(dj_st.get("burn_added", 0))
	# Round 84：受击集气延迟（化解门控；src: 109659-109827）与化解事件记录
	if not pre_dodged and dmg > 0:
		if int(res.get("hit_neutralized", 0)) > 0:
			target["neutralized_hit"] = 1
	var rob_rage := 0
	if not pre_dodged and dmg > 0 and skill_id_eff in [175, 136, 137]:
		segment_state["rob_submove"] = not submove_name.is_empty()
		_steal_carried_after_hit(actor, target, skill_id_eff, segment_state)
		rob_rage = int(segment_state.get("rob_rage", 0))
		segment_state.erase("rob_rage")
	# Round 18：神照功 94 起死回生（src: dream_v2_zh.lua:108964-109098）
	var revived_now: bool = false
	var revive_event_text: String = ""
	if int(target.hp) <= 0:
		var rev_opts: Dictionary = {"base": _event_base(),
			"attacker_pid": int(actor.get("person_id", -1)), "units": units,
			"revive_state": _revive_state, "melee_mode": _melee_mode, "dssm": _battle_dssm == 1}
		var ro_v: Variant = opts.get("revive_opts", null)
		if ro_v is Dictionary:
			for rok in (ro_v as Dictionary).keys():
				rev_opts[rok] = (ro_v as Dictionary)[rok]
		if Rules.TalentStatus.attack_forbids_revive(actor, skill_id_eff, _event_base(), Rules):
			rev_opts["no_revive"] = true
		var rev_res: Dictionary = Rules.apply_passive_revive(target, rev_opts)
		if bool(rev_res.get("revived", false)):
			revived_now = true
			target["alive"] = true
			var revive_events_v: Variant = rev_res.get("events", [])
			revive_event_text = "起死回生"
			if revive_events_v is Array and not (revive_events_v as Array).is_empty():
				revive_event_text = String((revive_events_v as Array)[0])
			_spawn_popup(target.cell, revive_event_text, Color(0.96, 0.72, 0.28), 2, 22)
			_recalc_unit_speed(target)
	var inf_hurt: int = int(res.get("inflict_hurt", 0)) + int(seal87_res.get("jiujian_injury", 0))
	var inf_poison: int = int(res.get("inflict_poison", 0))
	if not pre_dodged and dmg > 0:
		inf_poison += Rules.yanji_partner_poison(actor, target, units, _event_base())
	# Round 87：封穴量改由命中封穴链 apply_seal_on_hit 直接写入 seal_deg（含免疫、上限 50+ 与 YPYY 解穴），
	#   这里只取显示值；hurt_life 的 inflict_seal 自 Round 87 起恒 0（原「武功类型2 → 封穴+1」近似已移除）
	var inf_seal: int = int(seal87_res.get("seal_added", 0))
	if inf_seal < 0:
		inf_seal = 0
	var inf_khcm: int = int(res.get("inflict_khcm", 0))
	if inf_hurt > 0:
		target["hurt_deg"] = mini(100, int(target.get("hurt_deg", 0)) + inf_hurt)
	if inf_poison > 0:
		target["poison_deg"] = mini(100, int(target.get("poison_deg", 0)) + inf_poison)
	# Round 88：命中中毒链末尾清零（src: 115172-115190）：ZMSZ / SXMZD / ID53 觉醒1 → 中毒程度清零
	if bool(res.get("poison_clear_d", false)):
		target["poison_deg"] = 0
	if bool(res.get("poison_clear_a", false)):
		actor["poison_deg"] = 0
	if inf_khcm > 0:
		# Round 69：刺目 KHCM=2（src: 110765-110790）
		target["khcm"] = 2
	if not pre_dodged:
		var jade_drain: int = Rules.TalentAttack.jade_flute_drain(Rules, actor, target, ctx)
		if jade_drain > 0:
			_spawn_popup(target.cell, "玉箫剑法 内力-%d" % jade_drain, Color(0.45, 0.72, 1.0), 1, 20)
		Rules.TalentAttack.leech(Rules, actor, target, dmg, ctx)
		ctx["damage"] = dmg
		for response in TalentDefense.post_hit(Rules, actor, target, ctx):
			var response_unit: Dictionary = response.unit
			_spawn_popup(response_unit.cell, String(response.text), Color(0.76, 0.88, 0.62), 1, 20)
			_recalc_unit_speed(response_unit)
	# Round 59：摧心 CXCS（武功181+ID24；未附加内伤/流血/封穴时叠层，5 层爆发；src: 112222-112291）
	if not pre_dodged and skill_id_eff == 181:
		# 110006、111714–111723、112068–112082：用基础判定，忽略附魔和状态上限截断。
		var cx_opts: Dictionary = {"base": _event_base(), "damage": dmg,
			"hurt_applied": int(res.get("base_injury", 0)), "bleed_applied": int(inf_bleed_eligible),
			"seal_applied": int(seal87_res.get("seal_amount", 0))}
		var cx_ov: Variant = opts.get("cuixin_opts", null)
		if cx_ov is Dictionary:
			for cxk in (cx_ov as Dictionary).keys():
				cx_opts[cxk] = (cx_ov as Dictionary)[cxk]
		var cx_res: Dictionary = Rules.apply_cuixin(actor, target, skill_id_eff, cx_opts)
		if bool(cx_res.get("triggered", false)):
			var cx_ev: String = String(cx_res.get("event", ""))
			if not cx_ev.is_empty():
				cuixin_events.append(cx_ev)
			var cx_dmg: int = int(cx_res.get("damage_add", 0))
			if cx_dmg > 0 and not cheat_god_hit:
				target.hp = maxi(0, int(target.hp) - cx_dmg)
				dmg += cx_dmg
			if bool(target.get("alive", false)):
				_recalc_unit_speed(target)
	if (inf_hurt > 0 or inf_poison > 0 or inf_seal > 0 or inf_ice > 0 or inf_burn > 0 or inf_bleed > 0 \
			or bool(seal87_res.get("speed_recalc", false))) and bool(target.get("alive", false)):
		_recalc_unit_speed(target)
	# Round 47：老而弥坚（ID12 YWMJ）：HP>0 时受伤达 100 油尽灯枯（src: 114345-114374）
	if bool(target.get("alive", true)) and int(target.get("hp", 0)) > 0 and not cheat_god_hit:
		var yw_res: Dictionary = Rules.apply_ywmj_fatality(target, _event_base())
		if bool(yw_res.get("killed", false)):
			target["hp"] = 0
			_spawn_popup(target.cell, String(yw_res.get("line", "哈哈哈，痛快……痛……快！")),
				Color(0.96, 0.52, 0.36), 2, 22)

	# Round 17：命中后受击方被动吸内链（北冥神功/吸星大法/化功大法；src: 110790-111007）
	var passive_note: String = "；" + revive_event_text if revived_now \
		else ("；" + pre_dodge_reason if pre_dodged and not pre_dodge_reason.is_empty() else "")
	var passive_opts: Dictionary = {"base": _event_base(), "warid": _battle_war_id, "damage": dmg, "nzqk":int(ctx.get("nzqk",0))}
	var po_v: Variant = opts.get("passive_opts", null)
	if po_v is Dictionary:
		for pk in (po_v as Dictionary).keys():
			passive_opts[pk] = (po_v as Dictionary)[pk]
	var passive_after: Dictionary = Rules.apply_passive_after_hit(actor, target, passive_opts)
	var drained := Rules.TalentAttack.drain_on_hit(Rules, actor, target, dmg, ctx)
	if not drained.is_empty():
		if drained.loss > 0:
			_spawn_popup(target.cell, "内力-%d" % drained.loss, Color(0.42, 0.74, 0.98), 2, 20)
		if drained.gain > 0:
			_spawn_popup(actor.cell, "内力+%d" % drained.gain, Color(0.36, 0.88, 0.72), 2, 20)
		if drained.stamina > 0:
			_spawn_popup(target.cell, "体力-%d" % drained.stamina, Color(0.98, 0.75, 0.36), 3, 20)
		if drained.poison > 0:
			_spawn_popup(target.cell, "中毒+%d" % drained.poison, Color(0.32, 0.92, 0.48), 4, 20)
		if _embedded and Game != null and Game.event_ctx != null and bool(actor.get("is_party", false)) and int(att_special_pre.get("bmxh", 0)) in [1, 2]:
			Game.event_ctx.set_attrib(Rules._unit_pid(actor), "内力最大值", int(actor.mp_max))
	if bool(passive_after.get("triggered", false)):
		var p_ev_v: Variant = passive_after.get("events", [])
		var p_ev_txt: String = ""
		if p_ev_v is Array and not (p_ev_v as Array).is_empty():
			p_ev_txt = String((p_ev_v as Array)[0])
		var p_mode: String = String(passive_after.get("mode", ""))
		if p_mode == "huagong":
			if int(passive_after.get("actor_loss_mp", 0)) > 0:
				_spawn_popup(actor.cell, "内力-%d" % int(passive_after.get("actor_loss_mp", 0)),
					Color(0.42, 0.74, 0.98), 2, 20)
			if int(passive_after.get("actor_poison_added", 0)) > 0:
				_spawn_popup(actor.cell, "中毒+%d" % int(passive_after.get("actor_poison_added", 0)),
					Color(0.32, 0.92, 0.48), 3, 20)
		else:
			if int(passive_after.get("target_gain_mp", 0)) > 0:
				_spawn_popup(target.cell, "内力+%d" % int(passive_after.get("target_gain_mp", 0)),
					Color(0.36, 0.88, 0.72), 2, 20)
			if int(passive_after.get("actor_loss_mp", 0)) > 0:
				_spawn_popup(actor.cell, "内力-%d" % int(passive_after.get("actor_loss_mp", 0)),
					Color(0.42, 0.74, 0.98), 2, 20)
		if not p_ev_txt.is_empty():
			passive_note += "；" + p_ev_txt
		_recalc_unit_speed(actor)
		if bool(target.get("alive", false)):
			_recalc_unit_speed(target)

	if Rules.try_ghdm(actor, target, units, _event_base(), int(opts.get("ghdm_roll100", -1))):
		_recalc_unit_speed(target)
		_spawn_popup(target.cell, "勾魂", Color(0.68, 0.75, 0.92), 1, 20)
	var killed_now: bool = int(target.hp) <= 0
	var atb_before_push := float(target.get("atb", 0.0))
	var atb_after_push := atb_before_push
	var atb_after_xtls := atb_before_push
	if killed_now:
		target.alive = false
		target["revived_this_hit"] = false
		_collect_yanji_silver(actor, target)
		# Round 68：击杀标记 RWSW=1 / killperson=1（src: 114539-114540）
		Rules.apply_kill_marks(actor, target)
		Rules.xikuang_loss(target,units,_event_base(),_battle_war_id)
		Rules.pet_on_death(target, units, _event_base())
		for affected in Rules.TalentStatus.ally_death(target, units, _event_base(), Rules):
			_recalc_unit_speed(affected)
			if bool(affected.get("zpwd_defected", false)):
				affected.erase("zpwd_defected")
				_spawn_popup(affected.cell, "临阵倒戈", Color(0.98, 0.68, 0.36), 2, 22)
		# Round 20/37：击杀天赋（ID28 杀人明医 / ID47 杀人取乐 / ID162·163 一日不过三·四 / ID156 索命；src: 114692-114782）
		var kill_res: Dictionary = Rules.apply_kill_talents(actor, target, {"base": _event_base()})
		if bool(kill_res.get("triggered", false)):
			var kev_v: Variant = kill_res.get("events", [])
			var kevs: Array = kev_v as Array if kev_v is Array else []
			var ktxt: String = "、".join(PackedStringArray(kevs)) if not kevs.is_empty() else "击杀天赋"
			_spawn_popup(actor.cell, ktxt, Color(0.98, 0.72, 0.36), 2, 20)
		# Round 47：击杀被追杀目标 → ZSCG/千里追凶；同步清理追杀/死战标记（src: 114482-114514）
		var mark_res: Dictionary = Rules.apply_target_mark_kill(actor, target, units, _event_base())
		if bool(mark_res.get("triggered", false)):
			_spawn_popup(actor.cell, "千里追凶", Color(0.98, 0.72, 0.36), 3, 20)
			_recalc_unit_speed(actor)
		Rules.sync_target_marks(units)
	elif revived_now:
		target["revived_this_hit"] = true
	elif hit_time != 0 and bool(target.get("alive", false)):
		# 109827 是唯一一次扣气。按集气条实际变化飘字，防止气防化解后再扣一次。
		var ice_before_push := int(target.get("ice_deg", 0))
		shaqi = Rules.apply_hit_time(target, hit_time, _event_base(), actor)
		atb_after_push = float(target.get("atb", atb_before_push))
		if ice_before_push != int(target.get("ice_deg", 0)) or (hit_time > 0 and float(target.get("atb", 0)) <= ATB_MIN and Rules.match_id(int(target.get("person_id", -1)), 624, _event_base())):
			_recalc_unit_speed(target)
	if bool(res.get("tao_speed_changed", false)) and not killed_now:
		_recalc_unit_speed(target)
	# 173403-173506：推到集气条底部时检查先天一气。
	var xtls_triggered := false
	if not killed_now and not revived_now and float(target.get("atb", 0.0)) <= ATB_MIN \
			and hit_time > 0:
		xtls_triggered = Rules.xtls_after_push(actor, target, _event_base())
		if xtls_triggered:
			atb_after_xtls = float(target.get("atb", atb_after_push))
			_recalc_unit_speed(target)
	# Round 80：录像关键帧（命中后记录行动/伤害/关键状态）
	var rp_sk_nm: String = skill_name if not skill_name.is_empty() else "普通拳脚"
	_replay_capture("%s 施展「%s」→ %s，伤害 %d%s" % [
		String(actor.get("name", "")), rp_sk_nm, String(target.get("name", "")),
		dmg, "（击倒）" if killed_now else ""], {
		"kind": "attack", "actor": String(actor.get("name", "")),
		"target": String(target.get("name", "")), "skill": rp_sk_nm,
		"attack_qi": int(res.get("final_ang", 0)), "defense_qi": int(res.get("final_dng", 0)),
		"neutralized": int(res.get("hit_neutralized", 0)), "shaqi": shaqi,
		"damage": dmg, "killed": killed_now, "crit": is_crit})

	# 怒气涨跌：还原原版 WAR.LQZ（普通出手不自动加怒，受击存活按伤势与难度增量，满 100 触发 etf168 爆气与 3× 加速）
	var actor_burst_now: bool = false
	var atk_rage_add: int = Rules.calc_attacker_rage_gain()
	if atk_rage_add > 0 and primary and actor_prev_rage < Rules.RAGE_MAX and bool(actor.get("alive", false)):
		actor["rage"] = clampi(actor_prev_rage + atk_rage_add, 0, Rules.RAGE_MAX)
		if int(actor.get("rage", 0)) >= Rules.RAGE_MAX:
			actor_burst_now = true
			_recalc_unit_speed(actor)

	var target_burst_now: bool = false
	if not killed_now and not pre_dodged and bool(target.get("alive", false)):
		var battle_diff: int = maxi(1, int(_head.get("难度", 1)))
		# 113504–113527：涨怒要求实际伤害且 IsEnemy1 为真，内讧同伴不算敌方。
		var add_rage := 0
		if dmg > 0 and (actor.team != target.team or bool(target.get("tblj", false))):
			add_rage = Rules.calc_rage_gain(dmg, Rules.is_wofang(target), battle_diff)
		add_rage = Rules.passive_rage_gain(target, add_rage, _event_base(), actor)
		if int(opts.get("gsdn", 0)) > 0:
			add_rage = 0
		# 110443–110454。偷取成功的怒气只归本次失物者。
		target["rage"] = Rules.TalentAttack.rage_after(Rules, actor, target, mini(Rules.RAGE_MAX, target_prev_rage + rob_rage), add_rage, ctx)
		if bool(ctx.get("txzz_break", false)):
			_spawn_popup(target.cell, "救赵挥金锤·邯郸先震惊", Color(0.91, 0.81, 0.46), 2, 20)
		if bool(ctx.get("mingwang_rage", false)):
			_spawn_popup(target.cell, "明王制怒", Color(0.91, 0.81, 0.46), 2, 20)
		if target_prev_rage == Rules.RAGE_MAX and int(target.get("rage", 0)) < Rules.RAGE_MAX:
			_recalc_unit_speed(target)
		if target_prev_rage < Rules.RAGE_MAX and int(target.get("rage", 0)) >= Rules.RAGE_MAX:
			target_burst_now = true
			_recalc_unit_speed(target)
	# Round 60：590 共赴共享怒气（GF 对双方 rage 取较大值；src: 113339-113378 / 113696-113735）
	if target.has("zl_lwx"):
		Rules.sync_gongfu_rage(target, units, _tgrts_base())
	if not killed_now and not pre_dodged:
		var charm_opts := {"base": _event_base(), "units": units, "zddh": _battle_war_id}
		for key in ["charm_attack_roll100", "charm_defense_roll100"]:
			if opts.has(key):
				charm_opts[key] = opts[key]
		var charm_result: Dictionary = TalentDefense.charm(Rules, actor, target, charm_opts)
		if not charm_result.is_empty():
			var charmed: Dictionary = charm_result.unit
			_spawn_popup(charmed.cell, String(charm_result.text), Color(0.94, 0.62, 0.84), 2, 20)
			_recalc_unit_speed(charmed)

	# 组装顶部书法招式横幅与三拍飘字
	var banner_title: String = "普通拳脚"
	var banner_style: String = "normal"
	if bool(att_special_pre.get("jade_combo", false)):
		banner_title = "玉女素心"
		banner_style = "legend"
	elif combo_present:
		banner_title = String(combo_info.get("title", "双人合击"))
		banner_style = "legend" if bool(combo_info.get("is_legend", false)) else "combo"
	elif is_combo:
		banner_title = "左右互搏 · %s" % (skill_name if not skill_name.is_empty() else "连环出招")
		banner_style = "combo"
	elif used_skill:
		banner_title = skill_name
	if is_raging_atk:
		if banner_style == "normal":
			banner_style = "rage"

	var friendly: bool = actor.get("team") == target.get("team") and not bool(target.get("tblj", false)) and dmg > 0

	var txwz_list: Array = []
	var raw_txwz: Variant = res.get("txwz", [])
	if raw_txwz is Array:
		txwz_list = (raw_txwz as Array).duplicate()

	var beat1_actor_tags: Array[String] = []
	var beat1_target_tags: Array[String] = []
	if is_raging_atk:
		beat1_actor_tags.append("暴怒爆发！")
	var has_crit_tag: bool = false
	for raw_tag_v in txwz_list:
		var t_str: String = String(raw_tag_v)
		if t_str.is_empty():
			continue
		if t_str.begins_with("内伤") or t_str.begins_with("中毒") or t_str.begins_with("封穴"):
			continue
		if cast_guard_visual.has(t_str):
			cast_guard_visual.erase(t_str)
			beat1_target_tags.append(t_str)
			continue
		if t_str.begins_with("击中要害") or t_str.begins_with("暴击"):
			has_crit_tag = true
		if t_str.begins_with("内功护体") or t_str.begins_with("抓住") or t_str.begins_with("撕开·") or t_str.begins_with("本系优势") or t_str.begins_with("本系劣势"):
			beat1_target_tags.append(t_str)
		else:
			beat1_actor_tags.append(t_str)
	if is_crit and not has_crit_tag:
		beat1_actor_tags.append("暴击加力！")
	for actual_tag in cast_hit_visual:
		if not String(actual_tag).is_empty() and not beat1_actor_tags.has(String(actual_tag)):
			beat1_actor_tags.append(String(actual_tag))

	var target_cell: Vector2i = target.cell
	var actor_cell: Vector2i = actor.get("cell", Vector2i.ZERO)
	var aim_cell: Vector2i = opts.get("aim_cell", target_cell)
	var windup_start: float = 0.0 if is_sync else float(opts.get("windup_start", 0.0))
	var windup_dur: float = 0.0 if is_sync else float(opts.get("windup_dur", WINDUP_DUR))
	var impact_delay: float = 0.0 if is_sync else float(opts.get("impact_delay", 0.0))

	var special_cast := int(segment_state.get("standard_ultimate", 0)) > 0
	var triggered := is_crit or is_raging_atk or combo_present
	var exceptional := special_cast or (combo_present and bool(combo_info.get("is_legend", false)))
	for tag_v in beat1_actor_tags:
		var t_str2: String = String(tag_v)
		if t_str2.begins_with("击中要害") or t_str2.begins_with("击中破绽"):
			triggered = true
	for tag in beat1_target_tags:
		exceptional = exceptional or tag.begins_with("撕开·")
	var impact_tier := ImpactStyle.resolve(power, dmg, int(target.get("max_hp", 100)), triggered, exceptional)
	var shake_amp := ImpactStyle.shake_amp(impact_tier)
	var shake_dur := ImpactStyle.shake_duration(impact_tier)
	# 画面只需展示主要读数，战报保留本段各目标的完整防守和状态原文。
	var report_parts: Array[String] = ["%s  生命-%d" % [target.name, dmg]]
	report_parts.append_array(beat1_target_tags)
	var guard_text := String(res.get("jz_txt", ""))
	if not guard_text.is_empty():
		report_parts.append(guard_text)
	if pre_dodged:
		var dodge_lbl: String = pre_dodge_reason if not pre_dodge_reason.is_empty() else "闪避"
		if not report_parts.has(dodge_lbl):
			report_parts.append(dodge_lbl)
	if friendly:
		report_parts.append("内讧" if int(ctx.nzqk) > 0 else "误伤")
	if target_burst_now:
		report_parts.append("怒气爆发")
	var report_rows: Array = segment_state.get("cast_report_details", [])
	var report_index := report_rows.size()
	report_rows.append(" · ".join(report_parts))
	segment_state["cast_report_details"] = report_rows

	if killed_now and impact_delay > 0.0:
		target["pending_death"] = true

	# 第 1 拍（t = windup_start）：分流演出——双人合击两段先兆 / 暴怒电光蓄能 / 常规起手
	var is_gui: bool = not is_sync and DisplayServer.get_name() != "headless"
	# 首段及追加段均显示本段的武功、四行加持/招式和声音，多目标只登记一次。
	var presentation_tags: Array = segment_state.get("presentation_tags", [])
	for tag in beat1_actor_tags:
		if not presentation_tags.has(tag):
			presentation_tags.append(tag)
	segment_state["presentation_tags"] = presentation_tags
	# 保留原全部标题文字与战报；档位只读攻方真实触发的展示通道。
	# 同一段多目标累积，绝不把混在 hurt_life.txwz 的防守提示当作出招方强化。
	var cast_attack_events: Array = segment_state.get("cast_attacker_hit_visual", [])
	for tag in cast_hit_visual:
		if not cast_attack_events.has(tag):
			cast_attack_events.append(tag)
	if ws_ev90 is Array:
		for tag in ws_ev90:
			if not cast_attack_events.has(tag):
				cast_attack_events.append(tag)
	for tag in beat1_actor_tags:
		if _fusion_known_hit_boost(String(tag)) and not cast_attack_events.has(tag):
			cast_attack_events.append(tag)
	segment_state["cast_attacker_hit_visual"] = cast_attack_events
	# 起手由实际武功威力保证层级，命中表现继续取真实受击结果。
	var power_tier := 3 if power >= 1600 or special_cast else (2 if power >= 1000 or triggered else 0)
	segment_state["cast_tier"] = maxi(int(segment_state.get("cast_tier", 0)), maxi(impact_tier, power_tier))
	var present_segment := bool(opts.get("present_segment", primary)) and not segment_state.has("cast_presented")
	var director_batch: Dictionary = opts.get("director_batch", {})
	if present_segment:
		segment_state["cast_presented"] = true
		var impact := float(opts.get("segment_impact", windup_start + windup_dur))
		var ordinal := int(opts.get("actz", 1))
		var count_text := "第%d击" % ordinal if ordinal > 1 and ordinal != 99 else ("抢先" if ordinal == 99 else "")
		var charged := int(actor.get("actup", 0)) > 0 or bool(ctx.get("actup", false))
		var eastern := Rules.match_id(int(actor.get("person_id", -1)), 27, _event_base())
		var source := String(actor.get("name", ""))
		var partner_head_id := ""
		if combo_present and not combo_info.get("partner", {}).is_empty():
			source += " · " + String(combo_info.partner.get("name", ""))
			partner_head_id = String(combo_info.partner.get("head_id", ""))
		var pose_style: Dictionary = opts.get("segment_style", actor)
		var cast_info := {"actor":actor, "actor_cell":actor_cell, "aim_cell":aim_cell, "title":banner_title,
			"submove":submove_name, "state":segment_state, "tags":presentation_tags, "charged":charged,
			"eastern":eastern, "source":source, "partner_head_id":partner_head_id, "count":count_text, "style":banner_style,
			"follow":String(opts.get("chain_caption", "")), "ordinal":ordinal, "start":windup_start,
			"windup":maxf(0.0, impact - windup_start), "is_combo":combo_present, "raging":is_raging_atk,
			"is_counter":bool(opts.get("is_counter", false)),
			"attack_type":attack_type, "primary":primary,
			"submove_peak":bool(submove_info.get("wjsyj", false)),
			"act_delay":int(pose_style.get("act_delay", actor.get("act_delay", 7))),
			"pose_atlas":String(actor.get("fight", "")), "pose_start":int(pose_style.get("act_style_start", -1)),
			"pose_frames":int(pose_style.get("act_style_frames", 0))}
		if not director_batch.is_empty() and is_gui:
			director_batch["cast"] = cast_info
		else:
			_present_regular_cast(cast_info, is_sync)
		_queue_cast_audio(actor, skill, opts, power, windup_start, impact, is_sync)
	var fire_windup := func() -> void:
		if primary and present_segment:
			var directed := bool(director_batch.get("enabled", false))
			if is_gui and combo_present:
				var partner_d: Dictionary = combo_info.get("partner", {})
				var has_partner: bool = not partner_d.is_empty() and bool(partner_d.get("alive", false))
				var partner_cell: Vector2i = partner_d.get("cell", actor_cell) if has_partner else actor_cell
				actor["dir"] = _war_direct_towards(actor, aim_cell)
				actor["act_anim_t"] = -1.0
				if has_partner:
					partner_d["dir"] = 3 - _war_direct_towards(actor, aim_cell)
					partner_d["act_anim_t"] = -1.0
				if not directed:
					_special_dim_t = 0.0
					_special_dim_dur = maxf(COMBO_ANNOUNCE_DUR + WINDUP_DUR, windup_dur + 0.10) if is_raging_atk else (COMBO_ANNOUNCE_DUR + WINDUP_DUR)
					_special_dim_col = Color(0.03, 0.04, 0.10, 0.36)
				if has_partner:
					_combo_link_fx = {
						"actor_cell": actor_cell,
						"partner_cell": partner_cell,
						"t": 0.0,
						"dur": COMBO_ANNOUNCE_DUR + 0.32,
						"title": banner_title,
					}
				_spawn_fx_for_ids(actor_cell, "168", "thunder", 0.80, false)
				if has_partner:
					_spawn_fx_for_ids(partner_cell, "168", "thunder", 0.80, false)
					_cam_target = (cell_world(actor_cell) + cell_world(partner_cell)) * 0.5
				else:
					_cam_target = cell_world(actor_cell)
				AudioManager.play_sfx("E110")
				var fire_combo_strike := func() -> void:
					actor["dir"] = _war_direct_towards(actor, aim_cell)
					_begin_strike(actor, windup_dur - COMBO_ANNOUNCE_DUR)
					var phase_b_dur: float = maxf(WINDUP_DUR, windup_dur - COMBO_ANNOUNCE_DUR)
					actor["windup_aura_t"] = 0.0
					actor["windup_aura_dur"] = phase_b_dur
					actor["windup_aura_style"] = "rage" if is_raging_atk else "combo"
					if is_raging_atk:
						actor["rage_flash_t"] = 0.0
					if has_partner:
						partner_d["dir"] = 3 - _war_direct_towards(actor, aim_cell)
						_begin_strike(partner_d, windup_dur - COMBO_ANNOUNCE_DUR if is_gui else windup_dur)
						partner_d["windup_aura_t"] = 0.0
						partner_d["windup_aura_dur"] = phase_b_dur
						partner_d["windup_aura_style"] = "combo"
					_cam_target = cell_world(aim_cell)
				if COMBO_ANNOUNCE_DUR <= 0.0:
					fire_combo_strike.call()
				else:
					_schedule_fx(COMBO_ANNOUNCE_DUR, fire_combo_strike)
			elif is_gui and is_raging_atk and not is_combo:
				actor["dir"] = _war_direct_towards(actor, aim_cell)
				actor["act_anim_t"] = -1.0
				if not directed:
					_special_dim_t = 0.0
					_special_dim_dur = windup_dur + 0.14
					_special_dim_col = Color(0.08, 0.02, 0.02, 0.38)
					actor["windup_aura_t"] = 0.0
					actor["windup_aura_dur"] = windup_dur
					actor["windup_aura_style"] = "rage"
					_spawn_fx_for_ids(actor_cell, "168", "thunder", 0.96, true)
					AudioManager.play_sfx("E110")
				_cam_target = cell_world(actor_cell)
				var release_delay: float = maxf(0.0, windup_dur - 0.34)
				var fire_rage_release := func() -> void:
					actor["dir"] = _war_direct_towards(actor, aim_cell)
					_begin_strike(actor, windup_dur - release_delay)
					if not directed:
						actor["rage_flash_t"] = 0.0
						_cam_target = cell_world(aim_cell)
				if release_delay <= 0.0:
					fire_rage_release.call()
				else:
					_schedule_fx(release_delay, fire_rage_release)
			else:
				actor["dir"] = _war_direct_towards(actor, aim_cell)
				_begin_strike(actor, windup_dur)
				if is_gui and not directed:
					actor["windup_aura_t"] = 0.0
					actor["windup_aura_dur"] = windup_dur
					actor["windup_aura_style"] = "ultimate" if special_cast else "normal"
					if special_cast:
						_special_dim_t = 0.0
						_special_dim_dur = windup_dur
						_special_dim_col = Color(0.035, 0.025, 0.06, 0.20)
				if combo_present:
					var partner_d: Dictionary = combo_info.get("partner", {})
					if not partner_d.is_empty() and bool(partner_d.get("alive", false)):
						partner_d["dir"] = 3 - _war_direct_towards(actor, aim_cell)
						_begin_strike(partner_d, windup_dur - COMBO_ANNOUNCE_DUR if is_gui else windup_dur)
				if not directed:
					_cam_target = cell_world(aim_cell)
		for ti in beat1_target_tags.size():
			var dtag: String = beat1_target_tags[ti]
			if dtag.begins_with("抓住") or dtag.begins_with("撕开·") or dtag.begins_with("本系优势") or dtag.begins_with("本系劣势"):
				continue
			if pre_dodged and not pre_dodge_reason.is_empty() and dtag == pre_dodge_reason:
				continue
			_spawn_popup(target_cell, dtag, _txwz_color(dtag), 1, 18, 0.0, 0.74, false, "guard", "jianzhao_guard")
		# Round 94：独孤九剑受击文本挂守方（原版 WAR.Person[enemyid]["特效文字3"]）
		var jz_txt94: String = String(res.get("jz_txt", ""))
		if not jz_txt94.is_empty():
			_spawn_popup(target_cell, jz_txt94, _txwz_color(jz_txt94), 1, 18, 0.0, 0.74, false, "guard", "jianzhao_guard")

	if is_sync or (windup_start <= 0.0 and director_batch.is_empty()):
		fire_windup.call()
	else:
		_schedule_fx(maxf(0.0, windup_start), fire_windup)

	# Channel B：解析守方本次受击/护体/闪避/反弹/复活的单位特效（WAR.Person[enemyid][CC.TXDH]）
	var def_txdh: int = FxMap.resolve_defender_txdh(res, target, {
		"pre_hit_res": pre_hit_res,
		"tai_ji_res": tai_ji_res,
		"mrsz_res": mrsz_res,
		"st_res": st_res,
		"passive_after": passive_after,
		"revived_now": revived_now,
		"revive_text": revive_event_text,
		"pre_dodged": pre_dodged,
		"pre_dodge_reason": pre_dodge_reason,
	})
	var extra_guard_popups: Array[String] = []
	var jgh_pop_v: Variant = res.get("jgh_events", [])
	if jgh_pop_v is Array:
		for je_p in (jgh_pop_v as Array):
			var jes_p: String = String(je_p).strip_edges()
			if not jes_p.is_empty() and not beat1_target_tags.has(jes_p) and not extra_guard_popups.has(jes_p):
				extra_guard_popups.append(jes_p)
	var dqe_one: String = String(target.get("def_qi_event", "")).strip_edges()
	if not dqe_one.is_empty() and not beat1_target_tags.has(dqe_one) and not extra_guard_popups.has(dqe_one):
		extra_guard_popups.append(dqe_one)
	var dqe_list_v: Variant = target.get("def_qi_events", [])
	if dqe_list_v is Array:
		for dqe_item in (dqe_list_v as Array):
			var dqe_s: String = String(dqe_item).strip_edges()
			if not dqe_s.is_empty() and not beat1_target_tags.has(dqe_s) and not extra_guard_popups.has(dqe_s):
				extra_guard_popups.append(dqe_s)

	# 第 2 拍：受击、生命读数。杀气和状态在下一拍集中展示。
	var reflected_hits: Array = res.get("nzft_hits", [])
	# 白闪紧随特效，数字和血条在停顿之后同帧揭示。
	var flash_delay := impact_delay - HIT_PAUSE
	if is_gui and flash_delay > 0.0 and dmg > 0:
		_schedule_fx(flash_delay, func() -> void:
			target["hit_flash_t"] = 0.0
			target["impact_tier"] = impact_tier)
	var fire_hit_fx := func() -> void:
		target.erase("pending_death")
		if (not is_gui or flash_delay <= 0.0) and dmg > 0:
			target["hit_flash_t"] = 0.0
		if is_gui:
			actor["windup_aura_t"] = -1.0
			actor.erase("windup_aura_style")
			target["impact_tier"] = impact_tier
			target["impact_brush_tier"] = impact_tier if primary else mini(impact_tier, ImpactStyle.HEAVY)
			target["impact_ring_t"] = 0.0 if dmg > 0 and impact_tier >= ImpactStyle.HEAVY else -1.0
			target["impact_direction"] = (cell_world(target_cell) - cell_world(actor_cell)).normalized()
			if primary and impact_tier == ImpactStyle.PEAK:
				_hitstop_t = maxf(_hitstop_t, 0.075)
			if primary and combo_present:
				var partner_d_imp: Dictionary = combo_info.get("partner", {})
				if not partner_d_imp.is_empty():
					partner_d_imp["windup_aura_t"] = -1.0
					partner_d_imp.erase("windup_aura_style")
					var partner_eff_id: String = str(partner_d_imp.get("effect_id", ""))
					if not partner_eff_id.is_empty() and partner_eff_id != str(actor.get("effect_id", "")):
						_spawn_fx_for_ids(target_cell, partner_eff_id, str(partner_d_imp.get("effect", "sword_qi")), 0.72, false)
		if killed_now and float(target.get("death_t", -1.0)) < 0.0:
			target["death_t"] = 0.0
		if primary:
			_cam_target = cell_world(aim_cell)
			if shake_amp > 0.0:
				_trigger_shake(shake_amp, shake_dur)
		if not skip_fx:
			_spawn_fx(target, actor)
		if def_txdh >= 0:
			_play_unit_eft(target_cell, def_txdh, 0.96, -1.0, false)
		if pre_dodged and not pre_dodge_reason.is_empty() and beat1_target_tags.has(pre_dodge_reason):
			_spawn_popup(target_cell, pre_dodge_reason, _txwz_color(pre_dodge_reason), 1, 20, 0.0, 0.76, false, "guard", "dodge_guard")
		for gpop: String in extra_guard_popups:
			_spawn_popup(target_cell, gpop, _txwz_color(gpop), 1, 18, 0.0, 0.74, false, "guard", "def_guard")
		# 每击只显示一个主要生命读数；真实触发原因保留在目标的次要文字。
		for dtag in beat1_target_tags:
			if dtag.begins_with("抓住") or dtag.begins_with("撕开·"):
				var split := dtag.begins_with("撕开·")
				_spawn_popup(target_cell, dtag, Color("ffad50") if split else Color("f7d9a2"),
					1, 18, 0.0, 0.70, false, "guard",
					"%s → %s" % [actor.name, target.name])
			elif dtag.begins_with("本系优势") or dtag.begins_with("本系劣势"):
				_spawn_popup(target_cell, dtag, _txwz_color(dtag),
					1, 18, 0.0, 0.74, false, "guard",
					"%s → %s" % [actor.name, target.name])
		if dmg > 0:
			_spawn_popup(target_cell, "-%d" % dmg, ImpactStyle.number_color(impact_tier), 0,
				ImpactStyle.number_size(impact_tier), 0.0, ImpactStyle.number_duration(impact_tier),
				impact_tier >= ImpactStyle.HEAVY, "damage", "segment_damage", impact_tier)
			if friendly:
				_spawn_popup(target_cell, "内讧" if int(ctx.nzqk) > 0 else "误伤", Color("eb9e65"), 1, 16, 0.0, 0.60)
		elif not pre_dodged:
			_spawn_popup(target_cell, "未伤", Color("c9d5c8"), 0, 17, 0.0, 0.46)
		if xtls_triggered:
			_spawn_popup(target_cell, "先天一气", Color(0.62, 0.94, 0.80), 2, 21)
		# 在命中揭示同帧启动集气条动态杀气击退（或太玄反推/先天一气二段反弹出底）
		if not is_sync and not killed_now:
			if shaqi > 0:
				var hit_bot := atb_after_push <= ATB_MIN + 0.5
				if xtls_triggered:
					_start_atb_slide(target, atb_before_push, atb_after_push, "shaqi", shaqi, true, atb_after_xtls, "先天一气 +%d" % roundi(atb_after_xtls - atb_after_push))
				else:
					_start_atb_slide(target, atb_before_push, atb_after_push, "shaqi", shaqi, hit_bot)
			elif shaqi < 0:
				_start_atb_slide(target, atb_before_push, atb_after_push, "boost", -shaqi, false)
		if not reflected_hits.is_empty():
			_spawn_popup(target_cell, String(res.get("reflection_name", "逆转乾坤反弹")), Color(0.66, 0.88, 1.0), 2, 21)
			for hit in reflected_hits:
				_spawn_popup(hit.cell, "-%d" % int(hit.damage), ImpactStyle.number_color(ImpactStyle.REGULAR), 0, 29, 0.0, 0.49, false, "damage", "reflect_damage", ImpactStyle.REGULAR)
				_spawn_popup(hit.cell, "反弹", Color("a5d6c9"), 1, 16)
				if int(hit.seal) > 0:
					_spawn_popup(hit.cell, "封穴 +%d" % int(hit.seal), Color(0.94, 0.80, 0.32), 2, 20)
		var show_rage_fx := int(opts.get("enemy_hit_count", 1)) <= 2
		if actor_burst_now:
			_trigger_rage_burst(actor, show_rage_fx)
		if target_burst_now:
			_trigger_rage_burst(target, show_rage_fx)

	if impact_delay <= 0.0 or is_sync:
		fire_hit_fx.call()
	else:
		_schedule_fx(impact_delay, fire_hit_fx)
	if not is_sync and def_txdh >= 0:
		var def_frames: int = maxi(1, int(_resolve_etf(str(def_txdh)).get("count", 16)))
		var def_dur: float = minf(0.76, float(def_frames) * _txdh_frame_dt(def_frames))
		_strike_tail = maxf(_strike_tail, impact_delay + def_dur + 0.08)

	# 第三拍独立显示异常，避免覆盖同一格的伤害数字。
	var ailments: Array[Dictionary] = []
	if shaqi > 0 and not killed_now:
		ailments.append({"txt": "杀气-%d" % shaqi, "col": Color("a6dfd9")})
	elif shaqi < 0 and not killed_now:
		ailments.append({"txt": "集气+%d" % (-shaqi), "col": Color("a6dfd9")})
	if inf_hurt > 0:
		ailments.append({"txt": "内伤 +%d" % inf_hurt, "col": Color(0.92, 0.30, 0.62)})
	if inf_poison > 0:
		ailments.append({"txt": "中毒 +%d" % inf_poison, "col": Color(0.32, 0.92, 0.48)})
	if inf_seal > 0:
		ailments.append({"txt": "封穴 %d" % int(target.get("seal_deg", 0)), "col": Color(0.46, 0.56, 0.98)})
	if inf_ice > 0:
		ailments.append({"txt": "冰封 +%d" % inf_ice, "col": Color(0.48, 0.78, 0.98)})
	if inf_burn > 0:
		ailments.append({"txt": "灼烧 +%d" % inf_burn, "col": Color(0.98, 0.54, 0.26)})
	if inf_bleed > 0:
		ailments.append({"txt": "流血 %d" % int(target.get("bleed_deg", 0)), "col": Color(0.92, 0.36, 0.44)})
	for bevt_v in inf_bleed_events:
		ailments.append({"txt": String(bevt_v), "col": Color(0.96, 0.40, 0.40)})
	for cxev_v in cuixin_events:
		ailments.append({"txt": String(cxev_v), "col": Color(0.92, 0.42, 0.72)})
	var seal87_ev_v: Variant = seal87_res.get("events", [])
	if seal87_ev_v is Array:
		for sevt87_v in (seal87_ev_v as Array):
			var sevt87: String = String(sevt87_v)
			if not sevt87.is_empty():
				ailments.append({"txt": sevt87, "col": Color(0.60, 0.66, 1.0)})
	if not ailments.is_empty():
		for ail in ailments:
			var ail_text := String(ail.get("txt", ""))
			if not ail_text.is_empty() and not report_parts.has(ail_text):
				report_parts.append(ail_text)
		report_rows[report_index] = " · ".join(report_parts)
		var spawn_ailments := func() -> void:
			for ail in ailments:
				_spawn_popup(target_cell, String(ail.get("txt", "")), ail.get("col", Color.WHITE) as Color, 1, 16, 0.0, 0.50, false, "status", "segment_status")
		var ail_delay: float = 0.0 if is_sync else (impact_delay + NUMBER_DUR)
		if ail_delay <= 0.0:
			spawn_ailments.call()
		else:
			_schedule_fx(ail_delay, spawn_ailments)

	var note := "（击倒）" if not target.alive else ""
	var skill_note_lv: String = "极" if level >= 11 else ("%d 级" % level)
	var skill_note := "，使出 %s（%s · 威力 %d）" % [skill_name, skill_note_lv, power] if used_skill else ""
	var combo_tag := "【%s】" % banner_title if combo_present else ("【左右互搏】" if is_combo else "")
	if friendly:
		combo_tag = "【内讧】" if int(ctx.nzqk) > 0 else "【误伤】"
	var hit_status := "%s%s（Lv%d）攻击 %s（Lv%d），造成 %d 点伤害%s%s%s%s" % [
		combo_tag, actor.name, actor.level, target.name, target.level, dmg, skill_note, level_note, note, passive_note]
	_cast_at(impact_delay, is_sync, func() -> void:
		if _counter_control.is_empty() and not _over:
			_status_label.text = hit_status)

	# Round 22：龙象 N龙N象 第一击后重置为二龙二象（src: 136219-136230）
	if int(opts.get("actz", 2 if is_combo else 1)) == 1 and int(actor.get("lxcs", 0)) > 0:
		actor["lxcs"] = 2

	# 108813–108831、137236–137295：起势时以太极定点反击当前攻击者。
	if tai_ji_counter_ready and not bool(opts.get("is_counter", false)) and Rules.is_enemy_hit(actor, target, ctx) \
			and bool(actor.get("alive", false)) and bool(target.get("alive", false)):
		# 108831、137236：同段只保存最后一个有效反击者，命中结算完再出招。
		segment_state["taiji_pending"] = {"taiji":true, "attacker":actor, "defender":target, "is_sync":is_sync, "skip_fx":skip_fx, "manual":bool(opts.get("counter_manual",false))}
		if not opts.get("attacker_special_opts",{}).has("segment_effects"):
			_resolve_taiji_pending(segment_state)
		return

	# 137297-137323：69 号被缴下 49 号武器，存活时以第二格武功反击，随后收回兵器。
	if bool(res.get("dgmb", false)) and int(target.get("hp", 0)) > 0:
		var dg_props: Dictionary = target.get("raw_props", target)
		var dg_sid := int(dg_props.get("武功2", 0))
		var dg_skill: Dictionary = ContentDB.get_skill(str(dg_sid)) if dg_sid > 0 else {}
		if not dg_skill.is_empty() and bool(actor.get("alive", false)) and not bool(opts.get("is_counter", false)):
			target["dgfj"] = true
			target["tsfj"] = true
			_perform_attack(target, actor, false, {"is_counter": true, "primary": false, "aim_cell":actor.cell,
				"skip_fx": skip_fx, "is_sync": is_sync, "counter_skill_dict": dg_skill, "counter_skill_id": dg_sid,
				"counter_skill_name": String(dg_skill.get("name", "")),
				"counter_skill_level": Rules.skill_level_of(int(dg_props.get("武功等级2", 0)))})
			target.erase("dgfj")
			target.erase("tsfj")
		Rules.restore_disarm(target, Game.event_ctx if _embedded and Game != null else null)
		_refresh_disarm_bonuses(target)

	# Round 24/35：斗转星移反击 + 斗转可控/移星换斗（src: 97940-98047 / 137366-137476 / 149488-149527 / 149790-149802）
	if not bool(opts.get("is_counter", false)) and not pre_dodged and not killed_now 			and bool(target.get("alive", false)) and bool(actor.get("alive", false)):
		var cinfo: Dictionary = Rules.apply_counter_trigger(actor, target, {
			"base": _event_base(), "skill_id": skill_id_eff,
			"counter_roll100": int(opts.get("counter_roll100", -1)),
		})
		if bool(cinfo.get("triggered", false)):
			if def_txdh < 0:
				_cast_at(impact_delay, is_sync, func() -> void:
					_play_unit_eft(target_cell, 94, 0.96, -1.0, false))
			var cname: String = String(cinfo.get("name", "斗转星移"))
			target.erase("counter_pending")
			var counter_base_opts: Dictionary = {
				"return_offset": Vector2i(opts.get("cast_center", aim_cell)) - actor_cell,
				"return_requested": false,
				"is_sync": is_sync, "skip_fx": skip_fx,
				"allow_crit": bool(opts.get("allow_crit", true)),
				"allow_effects": bool(opts.get("allow_effects", true)),
			}
			var ctrl_ok: bool = Rules.counter_control_allowed(target, _tgrts_base(), {
				"auto": _is_ai_controlled(target),
			})
			var manual_ctrl: bool = ctrl_ok and _counter_control.is_empty() 				and (bool(opts.get("counter_manual", false)) or not is_sync)
			if manual_ctrl:
				_counter_control = {
					"attacker": actor, "defender": target,
					"skill": skill, "skill_name": skill_name,
					"raw_level": raw_level, "skill_id": skill_id_eff,
					"cinfo": cinfo, "base_opts": counter_base_opts,
				}
				_counter_finish_gauge = 0.0
				_prepare_counter_aim()
				_spawn_popup(target.cell, "斗转可控", Color(0.94, 0.86, 0.48), 2, 22)
				if _status_label != null:
					_status_label.text = "%s 斗转可控：方向键或鼠标选落点，回车或左键反击，F1或中键原路返回，Esc或右键存储" % String(target.get("name", ""))
				return
			_spawn_popup(target.cell, cname, Color(0.94, 0.86, 0.48), 2, 22)
			_perform_counter_attack(target, actor, skill, skill_name, raw_level, skill_id_eff, cinfo, counter_base_opts)

func _resolve_taiji_pending(state: Dictionary) -> void:
	if not state.has("taiji_pending"): return
	var pending: Dictionary = state.taiji_pending
	state.erase("taiji_pending")
	if not pending.attacker.alive or not pending.defender.alive: return
	if _counter_control.is_empty() and not _is_ai_controlled(pending.defender) and (pending.manual or not pending.is_sync):
		_counter_control = pending
		_counter_finish_gauge = 0.0
		if _status_label != null:
			_status_label.text = "太极·以静制动：1 拳式，2 剑式，3 刀式，Esc 或右键取消"
		return
	_perform_taiji_counter(pending.defender,pending.attacker,1,pending.is_sync,pending.skip_fx)


func _perform_taiji_counter(user: Dictionary, victim: Dictionary, style: int, sync: bool, skip_fx: bool) -> void:
	if not bool(user.get("alive", false)) or not bool(victim.get("alive", false)):
		return
	var skill: Dictionary = ContentDB.get_skill("179")
	if skill.is_empty():
		return
	var level := 1
	var props: Dictionary = Rules._raw_props(user)
	for slot in range(1, 13):
		if int(props.get("武功%d" % slot, 0)) == 179:
			level = Rules.skill_level_of(int(props.get("武功等级%d" % slot, 0)))
			break
	var saved := {}
	var keys := Rules.SEGMENT_RESET_KEYS.duplicate()
	keys.append_array(["tsfj", "tjfj", "tjzs", "_attack_interrupted"])
	for key in keys:
		if user.has(key):
			saved[key] = user[key]
			user.erase(key)
	user.merge({"tsfj":true, "tjfj":true, "tjzs":style}, true)
	if not skip_fx:
		_spawn_popup(user.cell, "太极·以静制动", Color(0.86, 0.86, 1.0), 2, 22)
	_perform_attack(user, victim, false, {"is_counter":true, "primary":false,
		"spend_mp":true, "is_sync":sync, "skip_fx":skip_fx, "aim_cell":victim.cell,
		"counter_skill_dict":skill, "counter_skill_id":179, "counter_skill_name":String(skill.get("name", "太极")),
		"counter_skill_level":level, "precomputed_combo":{"triggered":false}})
	for key in keys:
		user.erase(key)
	user.merge(saved, true)
	user.erase("tj_charge")


## Round 35：执行一次斗转反击（含移星换斗 savedz 额外连击消费）
func _perform_counter_attack(counter_user: Dictionary, counter_target: Dictionary, skill: Dictionary,
		skill_name: String, _raw_level: int, skill_id_eff: int, cinfo: Dictionary,
		base_opts: Dictionary) -> void:
	var saved_marks := _war_map_mark4
	_war_map_mark4 = {}
	var outer_state := {}
	for key in ["wxiz", "xmsz", "bfwg", "zswg", "ws", "sxjy", "sxqf", "sxlj"]:
		if counter_user.has(key):
			outer_state[key] = counter_user[key]
			counter_user.erase(key)
	counter_user.erase("_attack_interrupted")
	var savedz_n: int = Rules.consume_savedz(counter_user)
	var natural_hits := Rules.TalentRates.counter_attack_hits(counter_user, skill, units, _event_base(), Rules)
	if savedz_n > 0:
		counter_user["savedz_last_used"] = savedz_n
		counter_user["counter_range_bonus_last"] = savedz_n
		counter_user["counter_savedz_for"] = int(counter_target.get("person_id", -1))
	var is_return: bool = bool(base_opts.get("return_requested", counter_user.get("yixing_return_last", false)))
	var lhc_first: Dictionary = {"add": false}
	if is_return:
		lhc_first = Rules.counter_lhc_attacker_cell(cinfo, false)
	if bool(lhc_first.get("add", false)):
		counter_user["counter_lhc_follow_last"] = 1
		counter_user["counter_lhc_attacker_cell"] = counter_target.get("cell", Vector2i.ZERO)
		_spawn_popup(counter_user.cell, "离合参商·追打", Color(0.94, 0.86, 0.48), 2, 20)
	var c_opts: Dictionary = base_opts.duplicate(true)
	c_opts["is_counter"] = true
	c_opts["dugu_act"] = 1
	c_opts["fightnum"] = natural_hits + savedz_n
	if bool(lhc_first.get("add", false)):
		c_opts["counter_lhc_return"] = true
		c_opts["aim_cell"] = counter_user.cell - Vector2i(base_opts.get("return_offset", counter_user.cell - counter_target.cell))
	c_opts["spend_stamina"] = false
	c_opts["primary"] = false
	c_opts["counter_skill_dict"] = skill
	c_opts["counter_skill_name"] = skill_name
	c_opts["counter_skill_level"] = Rules.LEVEL_CAP  # 斗转固定极境（122321–122335）。
	c_opts["counter_skill_id"] = skill_id_eff
	c_opts["counter_damage_mult"] = float(cinfo.get("mult", 1.0))
	c_opts["counter_ang_add"] = int(cinfo.get("ang_add", 0))
	c_opts["precomputed_combo"] = {"triggered": false, "partner": {}, "title": "", "is_legend": false, "mult": 1.0}
	if savedz_n > 0:
		c_opts["actz"] = 2
	if bool(lhc_first.get("add", false)):
		c_opts["counter_lhc_follow"] = true
	_perform_extra_segment(counter_user, counter_target, c_opts)
	for extra_index in range(natural_hits - 1 + savedz_n):
		if not bool(counter_user.get("alive", false)) or not bool(counter_target.get("alive", false)) or bool(counter_user.get("_attack_interrupted", false)):
			break
		var saved_extra := extra_index >= natural_hits - 1
		var extra_name := "移星换斗·连击" if saved_extra else "斗转连击"
		var lhc_extra: Dictionary = {"add": false}
		if is_return:
			var roll_ov: int = int(counter_user.get("counter_lhc_roll2_override",
				int(counter_target.get("counter_lhc_roll2_override", -1))))
			lhc_extra = Rules.counter_lhc_attacker_cell(cinfo, true, roll_ov)
		counter_user["counter_lhc_extra_last"] = bool(lhc_extra.get("add", false))
		if bool(lhc_extra.get("add", false)):
			_spawn_popup(counter_user.cell, "离合参商·追打", Color(0.94, 0.86, 0.48), 2, 20)
		var e_opts: Dictionary = c_opts.duplicate(true)
		e_opts["actz"] = extra_index + 2 + int(savedz_n > 0)
		e_opts["counter_savedz_extra"] = saved_extra
		e_opts["chain_caption"] = extra_name
		e_opts["dugu_act"] = extra_index + 2
		e_opts["counter_lhc_follow"] = bool(lhc_extra.get("add", false))
		_perform_extra_segment(counter_user, counter_target, e_opts)
	_pay_attack_stamina(counter_user, skill)
	Rules.TalentAttack.daci_finish_attack(counter_user)
	_war_map_mark4 = saved_marks
	counter_user.erase("hfxz")
	for key in ["wxiz", "xmsz", "bfwg", "zswg", "ws", "sxjy", "sxqf", "sxlj"]:
		counter_user.erase(key)
	counter_user.merge(outer_state, true)
	counter_user.erase("_attack_interrupted")

## Round 35：读取斗转可控按键（ESC/右键=移星换斗；F1/中键=原路返回；左键/回车=正常反击）
## 137438–137467、149393–149439：斗转的普通反击可重新选点，F1沿原路。
func _prepare_counter_aim() -> void:
	var pending := _counter_control
	var view: Dictionary = pending.defender.duplicate()
	view.merge({"skill_id":pending.skill_id, "skill_dict":pending.skill, "skill_level":11, "dzxy":true,"ryzs":1},true)
	pending["aim_view"] = view
	pending["aim_profile"] = _skill_range_info(view)
	pending["aim_cells"] = _compute_attack_cells(view,pending.aim_profile)
	var initial: Vector2i = pending.attacker.cell
	if not pending.aim_cells.has(initial):
		var nearest := 100000
		for c: Vector2i in pending.aim_cells:
			var distance := c.distance_squared_to(pending.attacker.cell)
			if distance < nearest:
				nearest = distance
				initial = c
	_update_counter_aim(initial)


func _update_counter_aim(cell: Vector2i) -> void:
	var pending := _counter_control
	if not pending.has("aim_cells") or not _in_war_bounds(cell): return
	pending["cursor"] = cell
	pending["area"] = _compute_aoe_cells(pending.aim_view,cell,pending.aim_profile) if pending.aim_cells.has(cell) else {}
	queue_redraw()


func _handle_counter_control_input(event: InputEvent) -> bool:
	if _counter_control.is_empty():
		return false
	if bool(_counter_control.get("taiji", false)):
		if event is InputEventKey and event.pressed and not event.echo:
			match event.keycode:
				KEY_UP, KEY_DOWN:
					var style := wrapi(int(_counter_control.get("style",1)) + (-1 if event.keycode == KEY_UP else 1),1,4)
					_counter_control["style"] = style
					if _status_label != null:
						_status_label.text = "以静制动 · %s　↑↓选择　回车反击　Esc取消" % ["太极拳","太极剑","太极刀"][style-1]
				KEY_ENTER, KEY_KP_ENTER: _resolve_counter_control(str(_counter_control.get("style",1)))
				KEY_1: _resolve_counter_control("1")
				KEY_2: _resolve_counter_control("2")
				KEY_3: _resolve_counter_control("3")
				KEY_ESCAPE: _resolve_counter_control("0")
		elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			_resolve_counter_control("0")
		return true
	if _counter_control.has("aim_cells"):
		if event is InputEventMouse and cam != null:
			var world_position: Vector2 = cam.global_position + (event.position - get_viewport().get_visible_rect().size / 2.0)
			var cell := world_to_cell(world_position)
			if not _in_war_bounds(cell):
				if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT: return true
			else: _update_counter_aim(cell)
		if event is InputEventKey and event.pressed:
			var step: Vector2i = {KEY_LEFT:Vector2i.LEFT,KEY_UP:Vector2i.UP,KEY_RIGHT:Vector2i.RIGHT,KEY_DOWN:Vector2i.DOWN}.get(event.keycode,Vector2i.ZERO)
			if step != Vector2i.ZERO:
				_update_counter_aim(_counter_control.cursor + step)
				_cam_target = cell_world(_counter_control.cursor)
				return true
	if event is InputEventKey:
		var ek: InputEventKey = event as InputEventKey
		if ek.pressed and not ek.echo:
			match ek.keycode:
				KEY_ESCAPE:
					_resolve_counter_control("yixing")
					return true
				KEY_F1:
					_resolve_counter_control("return")
					return true
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					_resolve_counter_control("normal")
					return true
		return true
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed:
			match mb.button_index:
				MOUSE_BUTTON_RIGHT:
					_resolve_counter_control("yixing")
					return true
				MOUSE_BUTTON_MIDDLE:
					_resolve_counter_control("return")
					return true
				MOUSE_BUTTON_LEFT:
					_resolve_counter_control("normal")
					return true
		return true
	return false

## Round 35：结算斗转可控选择
func _resolve_counter_control(choice: String) -> void:
	if _counter_control.is_empty():
		return
	var pending: Dictionary = _counter_control
	if choice == "normal" and pending.has("aim_cells"):
		if not pending.aim_cells.has(pending.cursor):
			if _status_label != null: _status_label.text = "请选择蓝色范围内的反击落点，F1原路返回，Esc存储"
			return
		pending.base_opts["counter_aimed"] = true
		pending.base_opts["aim_cell"] = pending.cursor
	elif choice == "return" and pending.has("aim_cells"):
		pending.base_opts["counter_aimed"] = true
		pending.base_opts["aim_cell"] = Vector2i(pending.defender.cell) - Vector2i(pending.base_opts.return_offset)
	_counter_control = {}
	queue_redraw()
	var attacker_v: Variant = pending.get("attacker", null)
	var defender_v: Variant = pending.get("defender", null)
	if not (attacker_v is Dictionary) or not (defender_v is Dictionary):
		_finish_actor(_counter_finish_gauge)
		return
	var attacker: Dictionary = attacker_v as Dictionary
	var defender: Dictionary = defender_v as Dictionary
	var cinfo_v: Variant = pending.get("cinfo", {})
	var cinfo: Dictionary = cinfo_v as Dictionary if cinfo_v is Dictionary else {}
	var gauge: float = _counter_finish_gauge
	_counter_finish_gauge = 0.0
	if bool(pending.get("taiji", false)):
		var style := int(choice)
		if style > 0:
			_perform_taiji_counter(defender, attacker, style, bool(pending.get("is_sync", false)), bool(pending.get("skip_fx", false)))
		if _strike_tail > 0.0:
			await _drain_strike()
			_action_lock_t = 0.0
		_finish_actor(gauge)
		return
	if choice == "yixing":
		var st: Dictionary = Rules.store_yixing_counter(defender, _event_base())
		if bool(st.get("stored", false)):
			_play_tgrts_eft("yixing_huandou", defender.cell, [], true)
			_spawn_popup(defender.cell, "斗转星移·移星换斗", Color(0.94, 0.86, 0.48), 2, 22)
			if _status_label != null:
				_status_label.text = "%s 发动移星换斗：取消反击并存储（下次攻击/斗转追加连击）" % String(defender.get("name", ""))
		else:
			_spawn_popup(defender.cell, "移星换斗失败", Color(0.78, 0.72, 0.62), 2, 20)
			if _status_label != null:
				_status_label.text = "%s 无法存储移星换斗（%s）" % [String(defender.get("name", "")), String(st.get("reason", ""))]
	else:
		var is_return: bool = choice == "return"
		if is_return:
			defender["yixing_return_last"] = true
			_spawn_popup(defender.cell, "斗转星移·原路返回", Color(0.94, 0.86, 0.48), 2, 22)
		else:
			_spawn_popup(defender.cell, String(cinfo.get("name", "斗转星移")), Color(0.94, 0.86, 0.48), 2, 22)
		var skill_v: Variant = pending.get("skill", {})
		var skill_d: Dictionary = skill_v as Dictionary if skill_v is Dictionary else {}
		var base_opts_v: Variant = pending.get("base_opts", {})
		var base_opts: Dictionary = base_opts_v as Dictionary if base_opts_v is Dictionary else {}
		base_opts["return_requested"] = is_return
		_perform_counter_attack(defender, attacker, skill_d, String(pending.get("skill_name", "")),
			int(pending.get("raw_level", 1)), int(pending.get("skill_id", 0)), cinfo, base_opts)
	if _strike_tail > 0.0:
		await _drain_strike()
		_action_lock_t = 0.0
	_finish_actor(gauge)

## 137524-137550：先由本段首个敌人固化 WS、合击与招式判定，再追加可波及的同伴。
func _append_friendly_hits(actor: Dictionary, area: Dictionary, hits: Array, effects: Dictionary) -> void:
	if not effects.has("friendly"):
		return
	var base := _event_base()
	for member in units:
		if member.get("team") == actor.get("team") and area.has(member.get("cell")) and not hits.has(member) \
				and Rules.friendly_hit_allowed(actor, member, 0, effects.friendly, base):
			hits.append(member)

## 内讧时优先选敌人，免得同伴成为合击和追击的首目标。
func _nzqk_collect_hits(actor: Dictionary, aoe: Dictionary, nzqk_mode: int) -> Array:
	var out_nh: Array = []
	var allies: Array = []
	for u_v in units:
		if not (u_v is Dictionary):
			continue
		var u_nh: Dictionary = u_v as Dictionary
		if not bool(u_nh.get("alive", false)):
			continue
		if u_nh == actor:
			continue
		var c_nh: Variant = u_nh.get("cell", null)
		if not (c_nh is Vector2i) or not aoe.has(c_nh):
			continue
		if String(u_nh.get("team", "")) != String(actor.get("team", "")) or bool(u_nh.get("tblj", false)):
			out_nh.append(u_nh)
		elif nzqk_mode > 0 and Rules.friendly_hit_allowed(actor, u_nh, nzqk_mode, {}):
			allies.append(u_nh)
	out_nh.append_array(allies)
	return out_nh

## Round 92：读取逆转乾坤选择输入（方向键/WASD 移动；回车/空格/左键确认；Esc/右键放弃）
func _handle_nzqk_control_input(event: InputEvent) -> bool:
	if _nzqk_control.is_empty():
		return false
	if event is InputEventMouseMotion:
		var mm_nz := event as InputEventMouseMotion
		var hc_nz := world_to_cell(get_canvas_transform().affine_inverse() * mm_nz.position)
		if _nzqk_cells.has(hc_nz):
			_nzqk_hover = hc_nz
		return true
	if event is InputEventKey:
		var ek_nz := event as InputEventKey
		if ek_nz.pressed and not ek_nz.echo:
			var step_nz := Vector2i.ZERO
			match ek_nz.keycode:
				KEY_UP, KEY_W:
					step_nz = Vector2i(0, -1)
				KEY_DOWN, KEY_S:
					step_nz = Vector2i(0, 1)
				KEY_LEFT, KEY_A:
					step_nz = Vector2i(-1, 0)
				KEY_RIGHT, KEY_D:
					step_nz = Vector2i(1, 0)
			if step_nz != Vector2i.ZERO:
				var nc_nz: Vector2i = _nzqk_hover + step_nz
				if _nzqk_cells.has(nc_nz):
					_nzqk_hover = nc_nz
				return true
			if ek_nz.keycode == KEY_ENTER or ek_nz.keycode == KEY_KP_ENTER or ek_nz.keycode == KEY_SPACE:
				_resolve_nzqk_control(true)
				return true
			if ek_nz.keycode == KEY_ESCAPE:
				_resolve_nzqk_control(false)
				return true
		return true
	if event is InputEventMouseButton:
		var mb_nz := event as InputEventMouseButton
		if mb_nz.pressed:
			if mb_nz.button_index == MOUSE_BUTTON_RIGHT:
				_resolve_nzqk_control(false)
				return true
			if mb_nz.button_index == MOUSE_BUTTON_LEFT:
				var clicked := world_to_cell(get_canvas_transform().affine_inverse() * mb_nz.position)
				if _nzqk_cells.has(clicked):
					_nzqk_hover = clicked
					_resolve_nzqk_control(true)
				return true
		return true
	return false

## Round 92：结算逆转乾坤选择并续跑攻击序列（SetNZQK 167639-167672）
func _resolve_nzqk_control(confirm: bool) -> void:
	if _nzqk_control.is_empty():
		return
	var pend_nz: Dictionary = _nzqk_control
	var actor_nz: Dictionary = pend_nz.get("actor", {})
	var qk_nz: Dictionary = pend_nz.get("qk_unit", {})
	var tc_nz: Vector2i = pend_nz.get("target_cell", Vector2i.ZERO)
	var qkid_nz: int = int(qk_nz.get("person_id", -1))
	if confirm and not actor_nz.is_empty() and not qk_nz.is_empty():
		var sk_nz: Dictionary = actor_nz.get("skill_dict", {})
		if Rules.nzqk_confirm_ok(_nzqk_hover, actor_nz, sk_nz, _event_base()):
			_nzqk_control = {}
			_nzqk_cells = []
			var res_nz: Dictionary = Rules.apply_nzqk_select(_nzqk_state, qk_nz, tc_nz, _nzqk_hover, _event_base())
			if bool(res_nz.get("moved", false)):
				_play_unit_eft(qk_nz.cell, 161, 0.90, -1.0, false)
				_spawn_popup(qk_nz.cell, "逆转乾坤", Color(0.98, 0.72, 0.36), 2, 22)
		else:
			# 原版 167899-167925：选中格不可确认时回车无效，继续选择
			if _status_label != null:
				_status_label.text = "该格不可确认（攻方自身格），请另选一格"
			return
	else:
		_nzqk_control = {}
		_nzqk_cells = []
		_nzqk_state["nzqk"] = 1
		_nzqk_state["nzft"] = qkid_nz
	if actor_nz.is_empty():
		return
	_run_attack_sequence(actor_nz, tc_nz, pend_nz.get("hits", []), pend_nz.get("aoe_cells", {}), bool(pend_nz.get("instant_sync", false)))

## 阵营武学常识：同阵营存活者中的最大值，>10 才计入，上限 200（src: dream_v2.lua:115530-115557）
# 160977–160993、161840–161875。普通行动和左右互搏第二动结束后才结算。
func _jinhua_yinye(actor: Dictionary, base: Dictionary, roll := -1) -> bool:
	if not Rules.match_id(Rules._unit_pid(actor),15,base): return false
	var found := false
	for u in units:
		if not u.alive or u.team == actor.team: continue
		var delta: Vector2i = u.cell - actor.cell
		if absi(delta.x)+absi(delta.y)>6: continue
		found = true
		if Rules.match_id_awakened(Rules._unit_pid(u),53,1,base,Rules._personal_awakening(u)): continue
		u["poison_deg"] = mini(100,int(u.get("poison_deg",0))+10+(roll if roll>0 else randi_range(1,5)))
	return found

func _team_wuxue(u: Dictionary) -> int:
	var team := String(u.get("team", ""))
	var best := 0
	for other in units:
		if not other.alive or String(other.get("team", "")) != team:
			continue
		var w := int(other.get("wuxue", 0))
		# 49685–49699，计数包括已经倒下的出场人员。
		if Rules._pid_in_list(Rules._unit_pid(other),[39,40],_event_base()):
			w += 5*units.size()
		if w > 10 and w > best:
			best = mini(200, w)
	return best

func _alive_count(team: String) -> int:
	var n := 0
	for u in units:
		if u.alive and String(u.get("team", "")) == team:
			n += 1
	return n

# 170421–446、171014–025：出招音走人物动作套的音效帧，特效音走命中帧。
# 两者按段播放，不随命中格数或受击人数增加。喊招只在第一段判定。
# 视觉批次记录现有队列的边界。数值照旧立即结算；确定真实事件后，
# 仅在原起手不足读字时延后这批视觉时刻，动作、音效、特效、伤害读数整体平移。
func _director_batch(start: float) -> Dictionary:
	return {"start":start, "queue":_delayed_fx_queue.size(), "vitals":_vital_queue.size()}

func _director_cues(info: Dictionary) -> Dictionary:
	var state: Dictionary = info.state
	var tags: Array = info.tags.duplicate()
	tags.append_array(state.get("cast_special_visual", []))
	var follow := String(info.follow)
	if not follow.is_empty() and follow != "连击":
		tags.push_front(follow)
	var actor_d: Dictionary = info.get("actor", {})
	var raging_txdh: bool = bool(info.get("raging", false)) and not bool(info.get("is_counter", false)) and int(actor_d.get("ldjx", 0)) != 1
	var cues := _segment_cast_cues(info.title, info.submove, state, tags, info.charged, info.eastern, actor_d, raging_txdh)
	var report: Array = tags.duplicate()
	report.append_array(state.get("talent_attack", {}).get("events", []))
	report.append_array(state.get("cast_report_details", []))
	cues["raw"] = report
	return cues

# 已准备的角色引用和动作快照只属于绘制层，禁写回角色属性或更改出手时钟。
func _prepare_solo_pose(info: Dictionary) -> void:
	_solo_pose.clear()
	var actor: Dictionary = info.actor
	var atlas_name := String(info.pose_atlas)
	var frames := int(info.pose_frames)
	var start := int(info.pose_start)
	if frames <= 0 or start < 0 or atlas_name.is_empty() or String(actor.get("fight", "")) != atlas_name:
		return
	var direction := _calc_towards(info.actor_cell, info.aim_cell)
	var strips: Array[Vector2i] = []
	var layout := PackedStringArray()
	for d in range(4):
		var directional_strip := Rules.fight_strip(atlas_name, d, start, frames)
		if directional_strip.x < 0 or directional_strip.y <= 0:
			return
		strips.append(directional_strip)
		layout.append("%d,%d" % [directional_strip.x, directional_strip.y])
	var key := "%s:%s" % [atlas_name, ";".join(layout)]
	if not SOLO_PREPARE_FRAMES.has(key):
		return
	var atlas := _load_fight(atlas_name)
	if atlas.tex == null:
		return
	for directional_strip in strips:
		if directional_strip.x + directional_strip.y > atlas.frames.size():
			return
	var strip := strips[direction]
	var verified: Array = SOLO_PREPARE_FRAMES[key]
	var hold := int(verified[direction])
	var hit_delay := int(info.act_delay)
	if strip.y != frames:
		hit_delay = roundi(float(hit_delay) * strip.y / frames)
	# 使用现有命中帧约束，禁止把已经出手的帧当作等待姿势。
	# fight000 剑的9帧单次动作与12帧方向跨度仍由原函数决定。
	var timing := Rules.fight_timing(strip.y, hit_delay, 0.20, atlas_name, start)
	if hold < 0 or hold >= int(timing.frames) or (hold > 0 and hold + 1 >= int(timing.strike)):
		return
	_solo_pose = {"actor": actor, "atlas": atlas_name, "start": start, "frames": frames,
		"direction": direction, "strip": strip, "hold": hold, "released": false}

func _same_solo_pose(actor: Dictionary) -> bool:
	return not _solo_pose.is_empty() and is_same(_solo_pose.actor, actor) and String(actor.get("fight", "")) == String(_solo_pose.atlas)

# 在原命中前动作窗口里从持势后的第一帧继续，命中帧及命中后的所有收招仍沿用原时间函数。
func _solo_release_frame(timing: Dictionary, elapsed: float) -> int:
	var original := Rules.fight_frame_at(timing, elapsed)
	var strike := int(timing.strike)
	var first := int(_solo_pose.hold) + 1
	if elapsed >= float(timing.before) or first >= strike:
		return original
	var motion := maxf(0.001, float(timing.get("motion", timing.before)))
	var frame := first + int(floor(maxf(0.0, elapsed) * float(strike - first) / motion))
	return clampi(frame, first, strike - 1)

func _solo_chain_seal(ordinal: int) -> String:
	if ordinal == 99:
		return "抢先"
	if ordinal <= 1:
		return ""
	var n := ordinal - 1
	var digits: Array[String] = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
	if n < 10:
		return "连击" + digits[n]
	if n < 100:
		var tens := int(n / 10.0)
		return "连击" + (digits[tens] if tens > 1 else "") + "十" + digits[n % 10]
	return "连击%d" % n

func _begin_director_title(info: Dictionary, duration: float) -> void:
	_cast_tier = int(info.state.get("cast_tier", 1))
	_cast_anchor_cell = info.actor_cell
	_cast_anchor = _choose_cast_anchor(info.actor_cell)
	var caption := _solo_chain_seal(int(info.ordinal)) if _solo_announcement else String(info.count)
	if _solo_announcement and bool(info.is_combo) and int(info.ordinal) <= 1:
		caption = "合击"
	_show_skill_banner(info.title, caption, info.style, duration, info.source)

# 同步探针与双人合击继续使用旧演出，保留原来专属合击动作和音轨。
func _present_regular_cast(info: Dictionary, sync: bool) -> void:
	var start := float(info.start)
	var windup := float(info.windup)
	var title_time := minf(0.312, maxf(0.08, windup * 0.4))
	_cast_at(start, sync, func() -> void:
		_solo_announcement = false
		_fusion_cast.clear()
		_solo_announce_sizes.clear()
		_solo_announce_rows.clear()
		_solo_main_slot = -1
		if bool(info.is_combo):
			_solo_pose.clear()
			_solo_charge.clear()
		_begin_director_title(info, maxf(title_time, windup)))
	_cast_at(start + title_time, sync, func() -> void:
		var cues := _director_cues(info)
		_cast_report_raw = cues.raw
		_show_cast_lines(cues.lines, info.actor_cell, cues.effect, maxf(0.06, windup - title_time)))

# 五绝（剧情 EVB162）及其明确的宗师级人物真身份。角色表的「类型」全为0，
# 「畅想分阶」是选人难度，均不是可用的 Boss 或战斗强度标签。
const FUSION_MASTER_ROLES := [5, 27, 114, 129, 140, 596, 624, 679]
# 其余名角仅在发动下列原规则明确的顶级专属绝招时获大暗幕。
const FUSION_SIGNATURE_ROLES := {
	49: ["灵鹫宫绝学·生死符"], 50: ["降龙极意"], 53: ["六脉神剑·化境·六脉齐射"],
	55: ["降龙极意"], 58: ["黯然销魂·极意", "重剑真传·浪如山涌剑如虹"],
	69: ["降龙极意", "打狗棒法绝学·天下无狗"], 103: ["红莲业火·烈火焚城"]
}
const FUSION_PEAK_EVENTS := [
	"太极宗师·借力打力", "天人化生·其疾如风", "北斗七星·七星聚会",
	"真·九阴神爪", "六脉神剑·化境·六脉齐射", "降龙极意", "灵鹫宫绝学·生死符",
	"红莲业火·烈火焚城", "越女剑法极意", "气贯五岳"
]

func _fusion_actor_events(info: Dictionary) -> Array:
	var state: Dictionary = info.state
	var events: Array = state.get("talent_attack", {}).get("events", []).duplicate()
	events.append_array(state.get("cast_special_visual", []))
	events.append_array(state.get("cast_attacker_hit_visual", []))
	return events

# hurt_life 的旧混合文字中，以下来源已确认是攻方产生的命中强化。
# 其余照旧显示，但不能据此抬升施招者档位。
func _fusion_known_hit_boost(event: String) -> bool:
	return event in [
		"破甲", "四象刀阵加力", "九节毒龙", "太极剑魁", "明王震怒", "奔雷手",
		"残忍嗜杀", "立地成佛", "白蟒鞭法·缴械", "手无寸铁",
		"神木王鼎·化去功力", "三笑逍遥散", "逍遥毒功", "真灵蛇拳", "灵蛇拳",
		"寒毒侵体", "筋骨折断", "化骨绵掌", "墨痕深印", "咫尺之间·人尽敌国",
		"九出十三归", "九九归一", "精打细算", "云淡风轻"
	] or event.begins_with("星罗棋布·") or event.begins_with("七伤·") or event.begins_with("丹青化实·")

# 成型是可在开局就达成的实际武学生长条件，不用关卡号、等级、伤害或难度推断。
# 标准绝技的六如/武功槽/抽取门槛已经由原 Rules.standard_ultimate 处理。
func _fusion_hero_formed(actor: Dictionary) -> bool:
	if int(actor.get("person_id", -1)) != 0:
		return false
	var props: Dictionary = actor.get("raw_props", {})
	if int(props.get("六如觉醒", 0)) > 0 or int(props.get("个人觉醒", 0)) > 0:
		return true
	var learned := 0
	for i in range(1, 13):
		if int(props.get("武功%d" % i, 0)) > 0:
			learned += 1
	if learned < 8:
		return false
	var base := _event_base()
	var mastery := maxi(Rules.true_qz(actor, base), Rules.true_zf(actor, base))
	mastery = maxi(mastery, Rules.true_yj(actor, base))
	mastery = maxi(mastery, Rules.true_sd(actor, base))
	mastery = maxi(mastery, Rules._ws_true_ts(actor, base))
	return mastery >= 250

# 只采已结算的真实段状态与攻方真实命名事件，禁止调用任何招式抽取规则。
func _fusion_peak_signal(info: Dictionary, events: Array) -> bool:
	var state: Dictionary = info.state
	if Rules.STANDARD_BURST.has(int(state.get("standard_ultimate", 0))):
		return true
	if bool(info.get("submove_peak", false)) and String(info.get("submove", "")).contains("无剑胜有剑"):
		return true
	var burst: Dictionary = state.get("major_burst", {})
	var burst_name := String(burst.get("event", ""))
	if not burst_name.is_empty() and events.has(burst_name):
		return true
	for value in events:
		var event := String(value)
		if event in FUSION_PEAK_EVENTS or event.contains("绝技·"):
			return true
	return false

func _fusion_has_named_boost(info: Dictionary, events: Array) -> bool:
	var state: Dictionary = info.state
	if int(state.get("inner_force", {}).get("skill", 0)) > 0 or bool(state.get("zxzq", false)) or bool(info.get("charged", false)):
		return true
	var move := String(info.get("submove", ""))
	if move.begins_with("独孤九剑·无招胜有招"):
		return true
	# 普通随机招式、系别加减伤、暴击、暴怒、要害词本身只是常规演出。
	for value in events:
		var event := String(value).strip_edges()
		if event.is_empty() or event == move or event == "连击":
			continue
		if event.begins_with("本系") or event.begins_with("暴击") or event.begins_with("暴怒") or event.begins_with("怒气爆发") or event.begins_with("击中"):
			continue
		if event.contains("伤害加深") or event.contains("伤害减少") or event.contains("伤害增加"):
			continue
		return true
	var follow := String(info.get("follow", ""))
	return not follow.is_empty() and follow != "连击"

# 单人三档。追加击重新读本击实际加持，但不重复大暗幕；反击同样保持紧凑。
func _fusion_presentation_mode(info: Dictionary) -> int:
	var actor: Dictionary = info.actor
	var pid := int(actor.get("person_id", -1))
	var state: Dictionary = info.state
	var events := _fusion_actor_events(info)
	var peak := _fusion_peak_signal(info, events)
	if int(info.get("ordinal", 1)) == 1 and peak:
		if pid == 0 and (Rules.STANDARD_BURST.has(int(state.get("standard_ultimate", 0))) or _fusion_hero_formed(actor)):
			return FusionCast.Mode.MASTER
		if pid in FUSION_MASTER_ROLES:
			return FusionCast.Mode.MASTER
		for signature in FUSION_SIGNATURE_ROLES.get(pid, []):
			if events.has(signature):
				return FusionCast.Mode.MASTER
	return FusionCast.Mode.STRONG if peak or _fusion_has_named_boost(info, events) else FusionCast.Mode.NORMAL

func _director_commit(batch: Dictionary) -> float:
	if batch.is_empty() or not batch.has("cast"):
		return 0.0
	var info: Dictionary = batch.cast
	var cues := _director_cues(info)
	var actor: Dictionary = info.actor
	var is_combo := bool(info.is_combo)
	var followup := int(info.ordinal) > 1 and int(info.ordinal) != 99
	var fusion_mode := (FusionCast.Mode.MASTER if String(info.style) == "legend" else FusionCast.Mode.STRONG) if is_combo else _fusion_presentation_mode(info)
	var planned_lines: Array = cues.lines.duplicate()
	var cue_slots: Array[int] = []
	var cue_count := 0
	var cue_chars := 0
	for slot in [1, 2, 0, 3]:
		var text := String(planned_lines[slot])
		if text.is_empty():
			continue
		cue_slots.append(slot)
		cue_count += text.split("+", false).size()
		cue_chars += text.length()
	var windup := float(info.windup)
	# 原动画本来就在命中前的固定窗口内播；读字可直接占用此前的起手时段。
	var strike_time := clampf(float(info.act_delay) * 0.03, 0.18, 0.46)
	if bool(info.raging) and bool(info.primary):
		strike_time = minf(strike_time, 0.34)
	var natural_charge := maxf(0.0, windup - strike_time)
	var tier := int(info.state.get("cast_tier", 1))
	# 每击起势第一刻完整展示，本击字数只决定一次稳定阅读窗口。
	var minimum_charge := 0.62 if not followup else 0.58
	if cue_count > 0:
		minimum_charge = 0.80 if followup else 0.98
		if cue_count >= 3:
			minimum_charge = 0.88 if followup else 1.08
		if cue_count >= 4 or cue_chars >= 48:
			var richness := clampf(float(cue_count - 4) * 0.020 + maxf(0.0, float(cue_chars - 48)) * 0.001, 0.0, 0.05)
			minimum_charge = (0.88 if followup else 1.15) + richness
	var cast_eft: int = int(cues.get("effect", -1))
	var cast_eft_dur: float = 0.0
	if cast_eft >= 0:
		var cast_frames: int = maxi(1, int(_resolve_etf(str(cast_eft)).get("count", 16)))
		cast_eft_dur = minf(0.74, float(cast_frames) * _txdh_frame_dt(cast_frames))
	if cast_eft >= 0:
		minimum_charge = maxf(minimum_charge, cast_eft_dur + 0.22)
	var extra := 0.0 if is_combo else maxf(0.0, minimum_charge - natural_charge)
	# 反击可能已在本段之后入队，连同它的既定相对时刻整体平移。
	if extra > 0.0:
		for i in range(int(batch.queue), _delayed_fx_queue.size()):
			_delayed_fx_queue[i]["delay"] = float(_delayed_fx_queue[i].delay) + extra
		for i in range(int(batch.vitals), _vital_queue.size()):
			_vital_queue[i]["delay"] = float(_vital_queue[i].delay) + extra
		_strike_tail += extra
	batch["enabled"] = true
	var start := float(info.start)
	var charge_end := natural_charge + extra
	var total_window := windup + extra
	# 原挥招、特效和目标结算整体平移；所有真实文字同一时刻显示。
	_cast_at(start, false, func() -> void:
		if is_combo:
			_solo_pose.clear()
			_solo_charge.clear()
		else:
			actor["dir"] = _calc_towards(info.actor_cell, info.aim_cell)
			_prepare_solo_pose(info)
		_solo_announcement = true
		var portrait: Texture2D = _load_head(String(actor.get("head_id", ""))) if fusion_mode != FusionCast.Mode.NORMAL else null
		var partner_hid := String(info.get("partner_head_id", ""))
		var partner_portrait: Texture2D = _load_head(partner_hid) if (is_combo and not partner_hid.is_empty() and fusion_mode != FusionCast.Mode.NORMAL) else null
		_fusion_cast.start(fusion_mode, portrait, planned_lines, partner_portrait)
		_configure_solo_announcement(planned_lines)
		_begin_director_title(info, total_window)
		_cast_report_raw = cues.raw
		_record_cast(cues.lines)
		_render_cast_lines(planned_lines, maxf(0.12, total_window - 0.08) if is_combo else maxf(0.12, charge_end + 0.08))
		if not is_combo:
			actor["windup_aura_t"] = -1.0
			actor.erase("windup_aura_style")
			_solo_charge.start(info.actor_cell, info.aim_cell, tier, cue_count, int(info.attack_type), bool(info.raging))
			if tier >= 2 and not followup and not cue_slots.is_empty():
				AudioManager.play_sfx("E110")
			_cam_target = cell_world(info.actor_cell))
	if cast_eft >= 0 and not (is_combo and cast_eft == 168):
		# 在镜头落位后于蓄势中段触发单位加力特效，避免 9 帧短特效（如紫霞加力 etf094）在横幅刚开/移镜时一闪而过
		var cast_eft_delay: float = 0.0 if is_combo else minf(0.14, charge_end * 0.16)
		_cast_at(start + cast_eft_delay, false, func() -> void:
			_play_unit_eft(info.actor_cell, cast_eft, 0.96, -1.0, false))
	# 全部真加持在起势即显示，中后段只统一提亮一次，同脚下收势相接。
	if not cue_slots.is_empty():
		var accent_slot := 2 if cue_slots.has(2) else int(cue_slots[0])
		_cast_at(start + charge_end * 0.58, false, func() -> void:
			_solo_light_at = _cast_age
			if not is_combo:
				_solo_charge.beat(accent_slot))
	if not is_combo:
		var peak_at := maxf(0.0, charge_end - 0.16)
		_cast_at(start + peak_at, false, _solo_charge.hold_peak)
	return extra

func _cast_at(delay: float, sync: bool, cb: Callable) -> void:
	if sync:
		cb.call()
	else:
		_schedule_fx(maxf(0.0, delay), cb)

func _queue_cast_audio(actor: Dictionary, skill: Dictionary, opts: Dictionary, power: int, start: float, impact: float, sync: bool) -> void:
	var style: Dictionary = opts.get("segment_style", actor)
	var slot := int(style.get("act_style", 0))
	var hit_frame := int(style.get("act_delay", 0))
	# 出招帧表因缺图回退 fight000 时，音效延迟也要跟着回退到该图集对应人物的值
	# （dream_v2_zh.lua War_ShowFight 170418-170449 同一套人物表取帧数与音效延迟）。
	var sound_delays: Array = actor.get("fight_sound_delay_arr", [])
	var sound_frame := hit_frame
	if slot >= 1 and slot <= sound_delays.size():
		sound_frame = int(sound_delays[slot - 1])
	else:
		sound_frame = int(actor.get("raw_props", {}).get("武功音效延迟%d" % slot, hit_frame))
	var attack_at := maxf(start, impact + (sound_frame - hit_frame) * 0.030)
	var atk := resolve_skill_atk_sfx(skill)
	if int(skill.get("id", 0)) == 181:
		# 171016–021、57390–57447：专属招式的出招音效随人物替换。
		var pid := int(actor.get("person_id", -1))
		var base := _event_base()
		if Rules.match_id(pid, 151, base):
			atk = "Atk20"
		elif Rules.match_id(pid, 24, base) or Rules.match_id(pid, 625, base) or Rules.match_id(pid, 676, base):
			atk = "Atk00"
	var eft := resolve_skill_eft_sfx(str(skill.get("effect_id", actor.get("effect_id", ""))))
	if not atk.is_empty() and sound_frame >= 0:
		_cast_at(attack_at, sync, AudioManager.play_sfx.bind(atk))
	if not eft.is_empty():
		_cast_at(impact, sync, AudioManager.play_sfx.bind(eft))
	if not bool(opts.get("primary", true)) or bool(opts.get("is_counter", false)) or int(actor.get("ldjx", 0)) == 1:
		return
	var mode := int(Game.settings.shouting) if Game and Game.settings else 2
	var sid := int(skill.get("id", 0))
	if sid <= 0 or mode == 0:
		return
	var gifted := Rules.given_wg(actor, sid)
	if (mode == 3 and not gifted) or (mode == 2 and power < 1000 and not gifted):
		return
	var voice_at := maxf(start, impact - maxf(0.0, hit_frame - 1) * 0.030)
	# src: dream_v2_zh.lua:171039-171070：性别 0/3 → 男；1 → 女；2 仅 ID27 或标准主角 → 女。
	var voice_pid := int(actor.get("person_id", -1))
	var voice_base := _event_base()
	var voice_rp: Dictionary = actor.get("raw_props", {}) if actor.get("raw_props", null) is Dictionary else {}
	var voice_sex_raw := int(voice_rp.get("性别", actor.get("sex", 0)))
	var voice_sex := 1
	if voice_sex_raw == 0 or voice_sex_raw == 3:
		voice_sex = 0
	elif voice_sex_raw == 1:
		voice_sex = 1
	elif voice_sex_raw == 2:
		voice_sex = 1 if (Rules.match_id(voice_pid, 27, voice_base) or Rules.match_bz(voice_pid, -1, voice_base)) else 0
	else:
		voice_sex = 1
	var shout_name := Rules.true_wgm(sid, actor, String(skill.get("name", "")), voice_base, opts)
	_cast_at(voice_at, sync, AudioManager.play_shout.bind(AudioManager.current_shout_pack(),
		shout_name, voice_sex))

# 126048、139008 的加力特效与文字取本段实际选中的内功。避免从人物继承上一段的特效。
func _segment_cast_cues(title: String, move: String, segment: Dictionary, tags: Array, charged := false, eastern := false, actor: Dictionary = {}, raging := false) -> Dictionary:
	var force: Dictionary = segment.get("inner_force", {})
	var inner := int(force.get("skill", 0))
	var rows: Array = [[], [], [], []]
	var seen := {title:true, "":true}
	if not move.is_empty() and not seen.has(move):
		rows[3].append(move)
		seen[move] = true
	# Dream 36577–36590、127972、129019、132301–332、133287–404：
	# 特效文字3在招式前后依次拼接，本段多目标只显示一次。
	if bool(segment.get("zxzq", false)):
		rows[3].push_front("紫霞真气")
		seen["紫霞真气"] = true
	if inner > 0:
		var boost := String(force.get("event", ""))
		if not seen.has(boost):
			rows[2].append(boost)
			seen[boost] = true
	var burst := int(segment.get("standard_ultimate", 0))
	var ultimate := String(Rules.STANDARD_BURST[burst][2]) if Rules.STANDARD_BURST.has(burst) else ""
	var events: Array = segment.get("talent_attack", {}).get("events", []).duplicate()
	events.append_array(tags)
	# 134676–709：蓄力与十龙十象共用红色一行。126809–826：已有加力时不覆盖金字。
	if charged and not events.has("蓄力攻击·十龙十象"):
		events.append("蓄力攻击")
	var crit_seen := false
	for item in events:
		var tag := String(item).strip_edges()
		if seen.has(tag):
			continue
		seen[tag] = true
		if tag.begins_with("击中要害") or tag.begins_with("暴击"):
			crit_seen = true
			var crit_text := "日出东方  唯我不败" if eastern else "暴击加力"
			if not rows[2].has(crit_text):
				rows[2].append(crit_text)
		elif tag == ultimate or tag.contains("绝技·"):
			rows[1].push_front(tag)
		elif tag.begins_with("蓄力攻击"):
			rows[1].append(tag)
		elif tag in ["招招成圆，余意不尽", "岱宗如何", "回风落雁剑", "叠翠浮青", "夺命连环三仙剑"]:
			rows[3].append(tag)
		elif tag in ["浑然天成", "凶神恶煞加力", "无相幻真·随心所欲", "一阳指·点破", "参合指·看破", "六脉神剑·化境·六脉齐射", "鹰蛇生死搏", "真·鹰蛇生死搏", "八荒六合 不老长春", "越女剑法极意", "青莲剑歌极意", "武当绵掌·连绵不断", "故弄玄虚"] or tag.begins_with("天山折梅"):
			rows[3].push_front(tag)
		elif tag.ends_with("加力") or tag.begins_with("天罡真气"):
			rows[2].append(tag)
		elif tag.begins_with("暴") or tag.begins_with("击中"):
			rows[1].append(tag)
		else:
			rows[0].append(tag)
	var effect: int = FxMap.resolve_attacker_txdh(segment, events, actor, crit_seen, ultimate, raging)
	var lines := []
	for row in rows:
		lines.append("+".join(row))
	return {"lines":lines, "effect":effect}

# ---------------- 演出：原版 eft 序列 ----------------

## target: 被击单位；actor 提供 effect_id（skill.effect_id）与旧回退套色。
func _spawn_fx(target: Dictionary, actor: Dictionary) -> void:
	_spawn_fx_at_cell(target.cell, actor, 0.98, true)

## 按本次杀伤覆盖格批量生成 eft 特效（从中心向外涟漪延迟 0.025s * dist，适度降透防过曝）
func _spawn_eft_sequence(actor: Dictionary, center_cell: Vector2i, aoe_cells: Dictionary, base_delay: float = 0.0, instant_sync: bool = false) -> void:
	var cells: Array[Vector2i] = []
	for c_v in aoe_cells.keys():
		if c_v is Vector2i:
			var c: Vector2i = c_v as Vector2i
			if _in_war_bounds(c):
				cells.append(c)
	if cells.is_empty() and _in_war_bounds(center_cell):
		cells.append(center_cell)
	var n_cells: int = cells.size()
	var eff_id: String = str(actor.get("effect_id", ""))
	var leg_eff: String = str(actor.get("effect", "sword_qi"))
	var focal := center_cell
	if not cells.has(focal) and not cells.is_empty():
		focal = cells[0]
		for c in cells:
			if c.distance_squared_to(center_cell) < focal.distance_squared_to(center_cell):
				focal = c
	for c: Vector2i in cells:
		# 主招清晰可辨，外围仍播放原招式帧序列，但按覆盖范围收束透明度。
		var outer_alpha := clampf(0.58 / sqrt(float(maxi(n_cells, 1))), 0.10, 0.35)
		var fx_alpha := 0.98 if c == focal else outer_alpha
		var delay: float = 0.0 if instant_sync else _impact_time(center_cell, c, base_delay)
		if delay <= 0.0:
			_spawn_fx_for_ids(c, eff_id, leg_eff, fx_alpha, false)
		else:
			_schedule_fx(delay, _spawn_fx_for_ids.bind(c, eff_id, leg_eff, fx_alpha, false))

func _spawn_fx_at_cell(cell: Vector2i, actor: Dictionary, alpha: float = 0.98, show_ring: bool = true) -> void:
	_spawn_fx_for_ids(cell, str(actor.get("effect_id", "")), str(actor.get("effect", "sword_qi")), alpha, show_ring)

func _txdh_frame_dt(frame_count: int = 16) -> float:
	if frame_count <= 12:
		return maxf(0.046, clampf(_battle_frame() * 1.45, 0.044, 0.056))
	if frame_count <= 22:
		return clampf(_battle_frame() * 1.15, 0.032, 0.042)
	return clampf(_battle_frame(), 0.024, 0.032)

## 在指定棋盘格播放原版 etfNNN 单位特效（攻方起手/守方护体闪避/运功/战术/特色指令/时序事件）。
## 返回特效预计持续时长（秒），可选锁定行动时钟以便短演出完整播完。
func _play_unit_eft(cell: Vector2i, eft_id: int, alpha: float = 0.96, frame_dt: float = -1.0, lock_action: bool = false) -> float:
	if eft_id < 0 or not _in_war_bounds(cell):
		return 0.0
	_spawn_fx_for_ids(cell, str(eft_id), "", alpha, false)
	if _fx.is_empty():
		return 0.0
	var fx_entry: Dictionary = _fx.back()
	var cnt: int = maxi(1, int(fx_entry.get("count", 1)))
	var dt: float = _txdh_frame_dt(cnt) if frame_dt <= 0.0 else maxf(0.016, frame_dt)
	fx_entry["frame_dt"] = dt
	var dur: float = minf(0.76, float(cnt) * dt)
	if lock_action and DisplayServer.get_name() != "headless":
		_action_lock_t = maxf(_action_lock_t, dur + 0.08)
	return dur

func _play_tgrts_eft(mode: String, caster_cell: Vector2i, target_cells: Array[Vector2i] = [], lock_action: bool = true) -> void:
	var spec: Dictionary = FxMap.tgrts_eft(mode)
	var self_id: int = int(spec.get("self", -1))
	var tgt_id: int = int(spec.get("target", -1))
	if self_id >= 0:
		_play_unit_eft(caster_cell, self_id, 0.96, -1.0, lock_action)
	if tgt_id >= 0:
		for tc: Vector2i in target_cells:
			_play_unit_eft(tc, tgt_id, 0.94, -1.0, lock_action)

func _spawn_fx_for_ids(cell: Vector2i, effect_id: String, legacy_eff: String, alpha: float = 0.98, show_ring: bool = true) -> void:
	var entry := _resolve_etf(effect_id).duplicate(true)
	if entry.is_empty():
		# eft 缺失回退：旧重绘 sheet
		entry = {"legacy": legacy_eff, "frames": [], "tex": null, "count": 0}
	entry["effect_id"] = effect_id
	entry["cell"] = cell
	entry["t"] = 0.0
	entry["done"] = false
	entry["alpha"] = alpha
	entry["show_ring"] = show_ring
	# 原版特效按 BattleDelay 逐帧播放。只有缺失资源的旧四帧图集用回退间隔。
	entry["frame_dt"] = _battle_frame() if int(entry.get("count", 0)) > 0 else FALLBACK_FX_DT
	if int(entry.get("count", 0)) <= 0:
		entry["count"] = maxi(4, (entry.get("frames", []) as Array).size())
	_fx.append(entry)

## 解析 eft<NNN>：json 帧表 + png；帧数优先 config_ini.effect_frames[effect_id]，缺省用 json 帧数。
func _resolve_etf(effect_id: String) -> Dictionary:
	if effect_id == "":
		return {}
	if _fx_cache.has(effect_id):
		return _fx_cache[effect_id]
	var entry: Dictionary = {"frames": [], "tex": null, "count": 0, "legacy": ""}
	var num := int(effect_id)
	var jpath := AssetLoader.resolve("eft/etf%03d.json" % num)
	if FileAccess.file_exists(jpath):
		var f := FileAccess.open(jpath, FileAccess.READ)
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			entry.frames = parsed.get("frames", [])
		var tpath := AssetLoader.resolve("eft/etf%03d.png" % num)
		if ResourceLoader.exists(tpath):
			entry.tex = load(tpath)
	var cfg: Dictionary = ContentDB.get_effect_frames()
	entry.count = int(cfg.get(effect_id, entry.frames.size()))
	if entry.count <= 0:
		entry.count = entry.frames.size()
	_fx_cache[effect_id] = entry
	return entry

func _update_fx(delta: float) -> void:
	var kept: Array = []
	for fx in _fx:
		if bool(fx.get("done", false)):
			continue
		fx.t += delta
		var frame_count: int = int(fx.get("count", 0))
		if frame_count <= 0:
			# 旧 sheet 4 帧 / 480ms
			frame_count = 4
		var dt := float(fx.get("frame_dt", _fx_frame_dt()))
		if dt <= 0.0:
			dt = FALLBACK_FX_DT
		var frame_idx := int(fx.t / dt)
		if frame_idx >= frame_count:
			fx.done = true
		else:
			kept.append(fx)
	_fx = kept

func _fx_frame_dt() -> float:
	return FALLBACK_FX_DT

func _has_active_fx() -> bool:
	if not _delayed_fx_queue.is_empty():
		return true
	for fx in _fx:
		if not bool(fx.get("done", true)):
			return true
	return false

func _has_active_death() -> bool:
	for u in units:
		var dt := float(u.get("death_t", -1.0))
		if dt >= 0.0 and dt < DEATH_ANIM_DUR:
			return true
	return false

## 右下角状态卡当前展示的角色：鼠标悬停在某角色格上时优先看该角色，否则看当前行动者，否则看我方首个存活角色
func _inspected_unit() -> Dictionary:
	if not _hover_unit.is_empty() and (bool(_hover_unit.get("alive", false)) or float(_hover_unit.get("death_t", -1.0)) >= 0.0):
		return _hover_unit
	if not _actor.is_empty():
		return _actor
	for u in units:
		if bool(u.get("alive", false)) and String(u.get("team", "")) == "ally":
			return u
	for u in units:
		if bool(u.get("alive", false)):
			return u
	return units[0] if not units.is_empty() else {}

func _trigger_rage_burst(u: Dictionary, show_effect: bool = true) -> void:
	if u.is_empty() or not bool(u.get("alive", false)):
		return
	_recalc_unit_speed(u)
	var uc: Vector2i = u.get("cell", Vector2i.ZERO)
	# Round 26：瞬息千里 142 怒气爆发时封穴清零（src: 176072-176079）
	if Rules.passive_curr_qg(u, 142, _event_base()) and int(u.get("seal_deg", 0)) > 0:
		u["seal_deg"] = 0
		_spawn_popup(uc, "瞬息千里·解封", Color(0.56, 0.86, 1.0), 2, 20)
		_recalc_unit_speed(u)
	_spawn_fx_for_ids(uc, "168", "fire", 0.68 if show_effect else 0.0, false)
	if DisplayServer.get_name() != "headless" and show_effect:
		AudioManager.play_sfx("E110")
	if show_effect:
		_spawn_popup(uc, "怒气爆发", Color("ffbf8e"), 1, 18, 0.0, 0.58, false)

func _spawn_popup(cell: Vector2i, text: String, col: Color, row: int = 0, font_size: int = 22, x_off: float = 0.0,
		dur: float = 0.95, bounce_in: bool = false, kind: String = "note", source: String = "", tier: int = ImpactStyle.LIGHT) -> void:
	if text.is_empty():
		return
	# 同一目标的上一击读数及时收回。其他真实事件仍保留原始文本，在绘制层归并。
	if kind == "damage":
		_popups = _popups.filter(func(p): return p.cell != cell or p.kind != "damage")
	_popups.append({"cell": cell, "text": text, "color": col, "t": 0.0, "dur": dur, "row": row, "size": font_size,
		"x_off": x_off, "bounce": bounce_in, "kind": kind, "source": source, "tier": tier})
	# Round 94：飘字审计（--popup-audit 启动参数开启）：把每条飘字原文写入 user://popup_audit.log，
	#   用于核对「不该出现的文本」到底来自哪条路径；默认关闭，不影响正常游玩
	if _popup_audit_enabled():
		_append_popup_audit(_audit_line(source if not source.is_empty() else "popup", kind, text, cell))

func _popup_audit_enabled() -> bool:
	return OS.get_cmdline_args().has("--popup-audit") or OS.get_cmdline_user_args().has("--popup-audit")

func _set_audit_context(actor: Dictionary, target: Dictionary, cell: Vector2i, skill_id: int, segment: int) -> void:
	var ctx := {
		"battle_id": _battle_war_id,
		"actor_id": int(actor.get("person_id", -1)),
		"target_id": int(target.get("person_id", -1)),
		"skill_id": skill_id,
		"segment": segment,
		"cell": cell,
	}
	_audit_context = ctx
	# 若当前正在延迟回调内推进新一段，排队的后续回调也必须继承新段上下文。
	if not _audit_active_context.is_empty():
		_audit_active_context = ctx.duplicate()

func _audit_ctx_now() -> Dictionary:
	if not _audit_active_context.is_empty():
		return _audit_active_context
	return _audit_context

func _audit_line(source: String, kind: String, text: String, cell: Variant = null) -> String:
	var ctx := _audit_ctx_now()
	var cell_value: Variant = ctx.get("cell", Vector2i(-1, -1)) if cell == null else cell
	return "%s\tbattle=%d\tsource=%s\tactor=%d\ttarget=%d\tskill=%d\tsegment=%d\tcell=%s\tkind=%s\ttext=%s" % [
		Time.get_datetime_string_from_system(),
		int(ctx.get("battle_id", _battle_war_id)),
		source.replace("\t", " "),
		int(ctx.get("actor_id", -1)),
		int(ctx.get("target_id", -1)),
		int(ctx.get("skill_id", 0)),
		int(ctx.get("segment", 0)),
		str(cell_value),
		kind,
		text.replace("\t", " ").replace("\n", " | "),
	]

func _append_popup_audit(entry: String) -> void:
	var path := _audit_path
	var mode := FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE
	var file := FileAccess.open(path, mode)
	if file == null:
		push_warning("popup audit open failed %s" % FileAccess.get_open_error())
		return
	file.seek_end()
	file.store_line(entry)
	file.close()

# Lua 124778–124918. Only an actual additional strike announces its chain.
func _followup_caption(actor: Dictionary, sid: int, ordinal: int, mode: int) -> String:
	var pid := int(actor.get("person_id",-1))
	var base := _event_base()
	if mode == 2: return "逆转乾坤·挪移"
	if sid == 25:
		return ["黯然销魂·无中生有","黯然销魂·杞人忧天","黯然销魂·徘徊空谷"][ordinal % 3]
	if sid == 62:
		if Rules.match_bz(pid, -1, base): return "英雄无双风流婿"
		if Rules.match_id(pid, 77, base): return "碧箫声里双鸣凤"
	if Rules.match_id(pid, 596, base): return "动如雷震"
	if Rules.match_id(pid, 27, base): return "风云再起"
	# 124783、170865–882：第三击以后的次数跟随武功名，顶部仍是「连击」。
	return "连击"

func _show_followup_caption(caption: String) -> void:
	if _chain_text == null or caption.is_empty():
		return
	if _solo_announcement:
		_solo_announce_sizes.clear()
		_solo_main_slot = -1
	_chain_text.text = caption
	_chain_text.reset_size()
	_chain_age = 0.0
	_chain_text.modulate.a = 1.0
	_chain_text.visible = true
	_layout_cast_titles()

func _update_followup_caption(delta: float) -> void:
	if _chain_text == null or not _chain_text.visible:
		return
	_chain_age += delta
	if _over or (_chain_age > 0.056 and _skill_banner_t <= 0.0 and _cast_lines_t <= 0.0):
		_chain_text.hide()
		return
	_chain_text.reset_size()
	_chain_text.modulate.a = minf(1.0, maxf(_skill_banner_t, _cast_lines_t) / 0.08) if _chain_age > 0.056 else 1.0
	_layout_cast_titles()

func _schedule_fx(delay: float, cb: Callable) -> void:
	var ctx_now: Dictionary = _audit_active_context if not _audit_active_context.is_empty() else _audit_context
	_delayed_fx_queue.append({"delay": delay, "cb": cb, "audit_ctx": ctx_now.duplicate()})

func _update_delayed_fx(delta: float) -> void:
	if _delayed_fx_queue.is_empty():
		return
	var pending := _delayed_fx_queue
	_delayed_fx_queue = []
	for item_v in pending:
		var item: Dictionary = item_v as Dictionary
		var d: float = float(item.get("delay", 0.0)) - delta
		if d <= 0.0:
			var cb: Callable = item.get("cb", Callable())
			if cb.is_valid():
				_strike_elapsed = -d
				var previous_audit_ctx := _audit_active_context
				_audit_active_context = item.get("audit_ctx", {})
				cb.call()
				_audit_active_context = previous_audit_ctx
				_strike_elapsed = 0.0
		else:
			item["delay"] = d
			_delayed_fx_queue.append(item)

func _trigger_shake(amp: float, dur: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_shake_amp = maxf(_shake_amp, amp) if _shake_t > 0.0 else amp
	_shake_dur = maxf(0.05, dur)
	_shake_t = maxf(_shake_t, dur)

func _pick_skill_submove(skill_id: int) -> String:
	if skill_id <= 0:
		return ""
	if ContentDB != null and ContentDB.has_method("get_skill_moves"):
		var mv_v: Variant = ContentDB.call("get_skill_moves", skill_id)
		if mv_v is Dictionary:
			var moves_v: Variant = (mv_v as Dictionary).get("moves", [])
			if moves_v is Array and not (moves_v as Array).is_empty():
				var moves: Array = moves_v as Array
				var picked: String = String(moves[randi() % moves.size()]).strip_edges()
				return picked
	return ""

func _roll_skill_submove_and_ang(actor: Dictionary, is_raging: bool, effects: Dictionary = {}) -> Dictionary:
	var sid: int = int(actor.get("skill_id", 0))
	if sid <= 0:
		return {"triggered": false, "name": "", "ang": 0}
	var mv_entry: Dictionary = {}
	if ContentDB != null and ContentDB.has_method("get_skill_moves"):
		var mv_v: Variant = ContentDB.call("get_skill_moves", sid)
		if mv_v is Dictionary:
			mv_entry = mv_v as Dictionary
	var view := actor.duplicate()
	view["ngjl"] = int(effects.get("ngjl",0))
	return Rules.roll_skill_submove(view, sid, mv_entry, is_raging, -1, int(actor.get("tszs", 0)), _event_base())

static func resolve_skill_atk_sfx(skill_dict: Dictionary) -> String:
	if skill_dict.is_empty():
		return "Atk01"
	var jy_v: Variant = skill_dict.get("jy", null)
	var jy: Dictionary = jy_v as Dictionary if jy_v is Dictionary else {}
	if jy.has("出招音效"):
		var sfx_v: Variant = jy.get("出招音效", -1)
		# JSON 读出的编号可能是浮点数，转成 "1.0" 后再判整数会误用兵器默认音。
		if (sfx_v is int or sfx_v is float) and sfx_v >= 0:
			return "Atk%02d" % int(sfx_v)
		var sfx_s: String = str(sfx_v).strip_edges()
		if sfx_s.is_valid_int() and int(sfx_s) >= 0:
			return "Atk%02d" % int(sfx_s)
	var wg_type: int = int(jy.get("武功类型", 0))
	match wg_type:
		1:
			return "Atk01"
		2:
			return "Atk06"
		3:
			return "Atk06"
		4:
			return "Atk05"
		5:
			return "Atk04"
		6:
			return "Atk02"
		_:
			return "Atk01"

static func resolve_skill_eft_sfx(effect_id: String) -> String:
	var s: String = effect_id.strip_edges()
	if s.is_empty() or not s.is_valid_int():
		return ""
	var idx: int = int(s)
	if idx < 0:
		return ""
	return "E%02d" % idx

static func _txwz_color(tag: String) -> Color:
	if tag.begins_with("暴怒"):
		return Color(1.0, 0.46, 0.16)
	if tag.begins_with("击中要害") or tag.begins_with("击中破绽") or tag.begins_with("暴击"):
		return Color(0.95, 0.28, 0.24)
	if tag.begins_with("天赋外功") or tag.begins_with("合击") or tag.begins_with("天衣无缝") or tag.begins_with("笑傲江湖") or tag.begins_with("双人合击"):
		return Color(0.98, 0.80, 0.30)
	if tag.begins_with("内功护体") or tag.begins_with("本系优势"):
		return Color(0.48, 0.86, 0.82)
	if tag.begins_with("本系劣势"):
		return Color(0.92, 0.62, 0.44)
	if tag.begins_with("中毒"):
		return Color(0.36, 0.88, 0.48)
	if tag.begins_with("内伤"):
		return Color(0.92, 0.32, 0.62)
	if tag.begins_with("封穴"):
		return Color(0.46, 0.56, 0.98)
	return Color(0.96, 0.88, 0.66)

func _cast_style() -> StyleBoxEmpty:
	return StyleBoxEmpty.new()

# 同一演员的题字以头顶血条上缘为共同焦点，镜头移动时跟随角色。
func _choose_cast_anchor(actor_cell: Vector2i) -> Vector2:
	if not is_instance_valid(_ui_root) or not is_inside_tree():
		return Vector2(800.0, 230.0)
	var canvas := get_global_transform_with_canvas()
	var world_foot := cell_world(actor_cell) - Vector2(0.0, _cell_height_b(actor_cell) * BS)
	var foot := canvas * world_foot
	var head_y := foot.y - 112.0
	if _readout_actor_bounds.has(actor_cell):
		var bounds: Rect2 = _readout_actor_bounds[actor_cell]
		head_y = minf(head_y, (canvas * bounds.position).y - 12.0)
	return Vector2(clampf(foot.x, 90.0, _ui_root.size.x - 90.0), maxf(112.0, head_y))

# 高阶题字仅在首次起势有一线金色扫光，底图与人物保持可见。
func _draw_cast_glint(control: Control) -> void:
	if _solo_announcement:
		return
	if _cast_tier < 2 or _cast_age >= 0.20:
		return
	var p := clampf(_cast_age / 0.13, 0.0, 1.0)
	var alpha := 1.0 - smoothstep(0.08, 0.20, _cast_age)
	var x := control.size.x * p
	var y := control.size.y - 2.0
	control.draw_line(Vector2(maxf(0.0, x - 38.0), y + 1.0), Vector2(x, y - 3.0), Color(1.0, 0.88, 0.56, alpha), 1.6, true)

func _cast_label(font: Font, col: Color, font_size: int) -> Label:
	var line := Label.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_theme_font_override("font", font)
	line.add_theme_font_size_override("font_size", font_size)
	line.add_theme_color_override("font_color", col)
	line.add_theme_constant_override("outline_size", 6)
	line.add_theme_color_override("font_outline_color", Color("15180fe8"))
	line.add_theme_color_override("font_shadow_color", Color("000000bf"))
	line.add_theme_constant_override("shadow_offset_y", 2)
	return line

func _show_skill_banner(title_txt: String, sub_txt: String = "", style_kind: String = "normal", dur: float = 0.312, source: String = "") -> void:
	if _skill_banner == null:
		return
	_cast_lines_t = 0.0
	_cast_backplate.hide()
	_cast_age = 0.0
	_cast_cue_age = 0.0
	_solo_light_at = -1.0
	_solo_light_strength = 0.0
	_solo_line_base_colors.clear()
	_cast_cue_order.clear()
	_cast_report_raw.clear()
	var followup := sub_txt.begins_with("第") and sub_txt.ends_with("击") and _cast_source.split(" · ")[0] == source.split(" · ")[0]
	var combo_banner := style_kind in ["combo", "legend"] or title_txt.begins_with("天衣无缝") or title_txt.begins_with("双人合击")
	_cast_source = source
	_cast_header.hide()
	for line in _cast_lines:
		line.hide()
	_skill_banner_title.text = title_txt
	_skill_banner_sub.text = sub_txt
	_skill_banner_sub.hide()
	if not _solo_announcement:
		_skill_banner_title.add_theme_color_override("font_outline_color", Color("15180fe8"))
		_skill_banner_title.add_theme_color_override("font_shadow_color", Color("000000bf"))
		_skill_banner_sub.remove_theme_stylebox_override("normal")
		_skill_banner_sub.add_theme_font_override("font", UITheme.load_font())
		_skill_banner_sub.add_theme_color_override("font_outline_color", Color("15180fe8"))
		_skill_banner_sub.add_theme_font_size_override("font_size", 21)
		_skill_banner_sub.add_theme_constant_override("outline_size", 6)
		_skill_banner_sub.add_theme_color_override("font_color", Color("ffe7c3"))
	_cast_tier = clampi(maxi(_cast_tier, 3 if style_kind == "legend" else (2 if style_kind in ["combo", "rage"] else 0)), 0, 3)
	var palette: Array[Color] = [Color("ffe0a3"), Color("ffe3a0"), Color("ffe3a2"), Color("ffdb7c")]
	if _solo_announcement:
		palette = [Color("ffe7b2"), Color("fff0b9"), Color("ffe097"), Color("ffdc79")]
	_solo_title_base = palette[_cast_tier]
	_skill_banner_title.add_theme_color_override("font_color", palette[_cast_tier])
	_skill_banner_title.add_theme_font_size_override("font_size", [38, 42, 47, 50][_cast_tier] if _solo_announcement else [29, 32, 39, 45][_cast_tier])
	_skill_banner_title.add_theme_constant_override("outline_size", [6, 7, 8, 8][_cast_tier] if _solo_announcement else 6)
	var title_font := FontVariation.new()
	title_font.base_font = UITheme.load_font()
	title_font.variation_embolden = [0.65, 0.76, 0.90, 1.0][_cast_tier] if _solo_announcement else [0.30, 0.42, 0.55, 0.76][_cast_tier]
	_skill_banner.scale = Vector2.ONE
	_chain_text.scale = Vector2.ONE
	if _cast_tier >= 2:
		title_font.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(-0.10 if _cast_tier == 3 else -0.04, 1.0), Vector2.ZERO)
	_skill_banner_title.add_theme_font_override("font", title_font)
	if _solo_announcement:
		_chain_text.hide()
		_skill_banner.visible = true
		_skill_banner.modulate.a = 1.0
		_skill_banner_sub.visible = not sub_txt.is_empty()
		var seal := StyleBoxFlat.new()
		seal.bg_color = Color("9b3227f2")
		seal.border_color = Color("e5b367")
		seal.set_border_width_all(2)
		seal.content_margin_left = 9.0
		seal.content_margin_right = 9.0
		seal.content_margin_top = 4.0
		seal.content_margin_bottom = 4.0
		_skill_banner_sub.add_theme_stylebox_override("normal", seal)
		var seal_font := FontVariation.new()
		seal_font.base_font = UITheme.load_font()
		seal_font.variation_embolden = 0.62
		_skill_banner_sub.add_theme_font_override("font", seal_font)
		_skill_banner_sub.add_theme_font_size_override("font_size", 21)
		_skill_banner_sub.add_theme_constant_override("outline_size", 3)
		_skill_banner_sub.add_theme_color_override("font_outline_color", Color("3a1b15de"))
		_skill_banner_sub.add_theme_color_override("font_color", Color("fff0d4"))
		_skill_banner_sub.modulate.a = 1.0
	elif followup and not combo_banner:
		# 保留原双人/同步/非导演独立演出。
		var caption := _chain_text.text if _chain_text.visible else "连击"
		_chain_text.text = caption + " · " + sub_txt if not caption.contains(sub_txt) else caption
		_chain_text.visible = true
		_chain_text.modulate.a = 1.0
		_chain_age = 0.0
		_skill_banner.hide()
	else:
		_chain_text.hide()
		_skill_banner.visible = true
		_skill_banner.modulate.a = 1.0
	_skill_banner.reset_size()
	_skill_banner_dur = dur
	_skill_banner_t = dur
	_update_cast_titles(0.0)

# 单人报幕尺寸按实际分拍的完整词组预留，续拍只补内容，不推移已经落定的词。
func _configure_solo_announcement(lines: Array) -> void:
	_solo_announce_sizes.clear()
	_solo_announce_rows.clear()
	_solo_main_slot = -1
	if not is_instance_valid(_ui_root):
		return
	var width_limit := minf(1120.0, _ui_root.size.x * 0.78)
	var row_slots: Array[int] = []
	var row_width := 0.0
	var row_height := 0.0
	for slot in [1, 2, 0, 3]:
		var text := String(lines[slot])
		if text.is_empty():
			continue
		if _solo_main_slot == -1:
			_solo_main_slot = slot
		var primary: bool = slot == _solo_main_slot or slot in [1, 2]
		var line := _cast_lines[slot]
		var cue_font := FontVariation.new()
		cue_font.base_font = UITheme.load_font()
		cue_font.variation_embolden = 0.58 if primary else 0.42
		var size := 29 if primary else 25
		var cue_color: Color = [Color("f7ead7"), Color("ffd097"), Color("ffe78d"), Color("fff5e3")][slot]
		if slot == _solo_main_slot and slot not in [1, 2]:
			cue_color = Color("ffd3b2") if text.contains("劣势") or text.contains("伤害减少") else Color("ffe398")
		line.add_theme_font_override("font", cue_font)
		line.add_theme_font_size_override("font_size", size)
		line.add_theme_color_override("font_color", cue_color)
		line.add_theme_constant_override("outline_size", 5 if primary else 4)
		line.text = _wrap_cast_text(text, cue_font, size, width_limit - 16.0, true)
		var measured := 0.0
		for row in line.text.split("\n", false):
			measured = maxf(measured, cue_font.get_string_size(row, HORIZONTAL_ALIGNMENT_CENTER, -1, size).x)
		line.size.x = minf(width_limit, measured + 16.0)
		line.size.y = line.get_minimum_size().y + 2.0
		_solo_announce_sizes[slot] = line.size
		line.hide()
		var space := 10.0 if not row_slots.is_empty() else 0.0
		if not row_slots.is_empty() and row_width + space + line.size.x > width_limit:
			_solo_announce_rows.append({"slots":row_slots.duplicate(), "width":row_width, "height":row_height})
			row_slots.clear()
			row_width = 0.0
			row_height = 0.0
			space = 0.0
		row_slots.append(slot)
		row_width += space + line.size.x
		row_height = maxf(row_height, line.size.y)
	if not row_slots.is_empty():
		_solo_announce_rows.append({"slots":row_slots.duplicate(), "width":row_width, "height":row_height})

func _layout_solo_announcement() -> void:
	_fusion_cast.layout(_ui_root.size, _skill_banner, _skill_banner_title, _skill_banner_sub,
		_cast_lines, _cast_backplate, _cast_age, _solo_light_strength)

func _draw_solo_cast_frame(control: Control) -> void:
	if not _solo_announcement or not control.visible:
		return
	var phase := int(_solo_charge._phase)
	var phase_age := float(_solo_charge._phase_age)
	if not _solo_charge.is_active() and _skill_banner_t > 0.0 and _skill_banner_t <= 0.12:
		phase = 3
		phase_age = 0.12 - _skill_banner_t
	_fusion_cast.draw(control, _cast_age, _solo_light_at, _solo_light_strength, phase, phase_age)

func _draw_solo_chain_seal(line: Label) -> void:
	if not _solo_announcement or not line.visible or _cast_age >= 0.06:
		return
	var progress := clampf(_cast_age / 0.06, 0.0, 1.0)
	line.draw_line(Vector2(3, 3), Vector2(3 + (line.size.x - 6) * progress, 3), Color(1.0, 0.82, 0.48, 1.0 - progress), 1.4, true)

func _layout_cast_titles() -> void:
	if not is_instance_valid(_ui_root):
		return
	if _cast_anchor_cell.x >= 0:
		_cast_anchor = _choose_cast_anchor(_cast_anchor_cell)
	if _solo_announcement:
		_layout_solo_announcement()
		return
	var safe_width := _ui_root.size.x - 32.0
	var y := _cast_anchor.y
	# 各行自人物上方递增，中心一致；超出视口时只移动整体，不拆散文字。
	var stack_height := 0.0
	for slot in _cast_cue_order:
		if _cast_lines[slot].visible:
			stack_height += _cast_lines[slot].size.y + 2.0
	if _chain_text.visible:
		stack_height += _chain_text.size.y + 3.0
	var widest := 0.0
	for slot in _cast_cue_order:
		if _cast_lines[slot].visible:
			widest = maxf(widest, _cast_lines[slot].size.x)
	if _chain_text.visible:
		widest = maxf(widest, _chain_text.size.x)
	if _skill_banner.visible:
		widest = maxf(widest, _skill_banner.size.x)
	var center := clampf(_cast_anchor.x, minf(safe_width, widest) * 0.5 + 16.0, _ui_root.size.x - minf(safe_width, widest) * 0.5 - 16.0)
	y = maxf(y, stack_height + 8.0)
	var reverse_order := _cast_cue_order.duplicate()
	reverse_order.reverse()
	for slot in reverse_order:
		var line := _cast_lines[slot]
		if line.visible:
			y -= line.size.y
			line.position = Vector2(center - line.size.x * 0.5, y)
			y -= 2.0
	if _chain_text.visible:
		y -= _chain_text.size.y
		_chain_text.position = Vector2(center - _chain_text.size.x * 0.5, y)
	if _skill_banner.visible:
		_skill_banner.position = Vector2(center - _skill_banner.size.x * 0.5, maxf(8.0, _cast_anchor.y - _skill_banner.size.y))
		_skill_banner.queue_redraw()

func _update_cast_titles(delta: float) -> void:
	if _skill_banner == null:
		return
	_cast_age += delta
	if _skill_banner_t > 0.0:
		_skill_banner_t = maxf(0.0, _skill_banner_t - delta)
		if _skill_banner_t <= 0.0:
			_skill_banner.hide()
		elif _skill_banner.visible:
			_skill_banner.modulate.a = minf(1.0, _skill_banner_t / 0.07)
	if _cast_lines_t > 0.0:
		_cast_cue_age += delta
		_cast_lines_t = maxf(0.0, _cast_lines_t - delta)
		for slot in _cast_cue_order:
			var line := _cast_lines[slot]
			line.visible = _cast_lines_t > 0.0
			line.modulate.a = minf(1.0, _cast_lines_t / 0.08)
			if _solo_announcement:
				line.queue_redraw()
	if _skill_banner.visible or _cast_lines_t > 0.0 or _chain_text.visible:
		if _solo_announcement:
			_update_solo_accent()
		_layout_cast_titles()
	elif _solo_announcement:
		_cast_backplate.hide()
		_fusion_cast.clear()

# 一次短暂温金提亮，原字形、位置、完整阅读时间均不改变。
func _update_solo_accent() -> void:
	if _solo_light_at < 0.0:
		return
	var age := _cast_age - _solo_light_at
	_solo_light_strength = lerpf(0.23, 1.0, 1.0 - smoothstep(0.05, 0.18, age))
	_skill_banner_title.add_theme_color_override("font_color", _solo_title_base.lerp(Color("fff7df"), _solo_light_strength * 0.45))
	for slot in _cast_cue_order:
		var line := _cast_lines[slot]
		var base: Color = _solo_line_base_colors.get(slot, line.get_theme_color("font_color"))
		var weight := 0.58 if slot in [1, 2] or slot == _solo_main_slot else 0.34
		line.add_theme_color_override("font_color", base.lerp(Color("fffbe4"), _solo_light_strength * weight))

func _record_cast(lines: Array) -> void:
	var title := "%s · %s %s" % [_cast_source, _skill_banner_title.text, _skill_banner_sub.text]
	var details := PackedStringArray()
	for slot in [1, 3, 2, 0]:
		if not String(lines[slot]).is_empty():
			details.append(String(lines[slot]).replace("+", " · "))
	var reported := "\n".join(details)
	for raw in _cast_report_raw:
		var actual := String(raw)
		if not actual.is_empty() and not reported.contains(actual):
			details.append(actual)
			reported += "\n" + actual
	_cast_history.append(title.strip_edges() + ("\n" + "\n".join(details) if not details.is_empty() else ""))
	if is_instance_valid(_cast_report_button):
		_cast_report_button.disabled = false
	if is_instance_valid(_cast_report) and _cast_report.visible:
		_refresh_cast_report()
	if _popup_audit_enabled():
		_append_popup_audit(_audit_line("cast", "cast", _cast_history.back()))

func _refresh_cast_report() -> void:
	var entries := _cast_history.duplicate()
	entries.reverse()
	_cast_report_body.text = "\n\n────────────\n\n".join(entries)

func _wrap_cast_text(text: String, font: Font, font_size: int, width: float, prefix_next: bool = false) -> String:
	var rows := PackedStringArray()
	var current := ""
	for tag in text.split("+", false):
		var candidate := tag if current.is_empty() else current + "＋" + tag
		if not current.is_empty() and font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x > width:
			rows.append(current if prefix_next else current + "＋")
			current = "＋" + tag if prefix_next else tag
		else:
			current = candidate
	if not current.is_empty():
		rows.append(current)
	return "\n".join(rows)

func _show_cast_lines(lines: Array, cell: Vector2i, effect: int, duration: float) -> void:
	if effect >= 0:
		# 保留双人合击与未进入导演时钟的原加力特效（含无头同步验证通道）。
		_play_unit_eft(cell, effect, 0.96, -1.0, false)
	if _skill_banner == null:
		return
	_record_cast(lines)
	_render_cast_lines(lines, duration)

func _render_cast_lines(lines: Array, duration: float) -> void:
	if _skill_banner == null:
		return
	_cast_lines_t = duration
	_cast_cue_age = 0.0
	_cast_cue_order.clear()
	var font := UITheme.load_font()
	var width_limit := minf(1050.0, _ui_root.size.x * 0.67)
	# 加力/暴击用暖金，绝技与招式名、实际天赋用同焦点的明亮字体分层。
	for slot in [1, 2, 0, 3]:
		var line := _cast_lines[slot]
		line.hide()
		var text := String(lines[slot])
		if text.is_empty():
			continue
		if _solo_announcement and _solo_announce_sizes.has(slot):
			var extent: Vector2 = _solo_announce_sizes[slot]
			line.text = _wrap_cast_text(text, line.get_theme_font("font"), line.get_theme_font_size("font_size"), extent.x - 16.0, true)
			line.size = extent
		else:
			var font_size := 27 if slot in [1, 2] else 23
			line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line.add_theme_font_override("font", font)
			line.add_theme_font_size_override("font_size", font_size)
			line.add_theme_color_override("font_color", [Color("fff4df"), Color("ffe09b"), Color("ffdf78"), Color("fff8e9")][slot])
			line.add_theme_constant_override("outline_size", 6)
			line.add_theme_color_override("font_outline_color", Color("15180fe8"))
			line.add_theme_color_override("font_shadow_color", Color("000000bf"))
			line.scale = Vector2.ONE
			line.text = _wrap_cast_text(text, font, font_size, width_limit - 16.0)
			line.size.x = width_limit
			line.size = Vector2(width_limit, line.get_minimum_size().y)
		if _solo_announcement:
			_solo_line_base_colors[slot] = line.get_theme_color("font_color")
		line.modulate.a = 1.0
		line.show()
		_cast_cue_order.append(slot)
	# 原版由武功名接转加持，两者使用同一个锚点。无加持则维持原招名到出手。
	if _solo_announcement:
		# 主标题仍在上方，本击各真实加持同框累积到实际挥出。
		_skill_banner_t = maxf(_skill_banner_t, duration)
	elif not _cast_cue_order.is_empty():
		_skill_banner_t = 0.0
		_skill_banner.hide()
	elif _skill_banner.visible:
		_skill_banner_t = maxf(_skill_banner_t, duration)
	if not _solo_announcement:
		_cast_backplate.hide()
	_update_cast_titles(0.0)

func _update_popups(delta: float) -> void:
	var kept: Array = []
	for p in _popups:
		p["t"] = float(p.get("t", 0.0)) + delta
		if float(p["t"]) < float(p.get("dur", 0.85)):
			kept.append(p)
	_popups = kept

# ---------------- 胜负结算 ----------------

func _check_settle() -> void:
	if _over:
		return
	var sp_out: Dictionary = SpecialRules.evaluate_special_outcome(_battle_war_id, _turn_ticks, units)
	if bool(sp_out.get("decided", false)):
		var out_code: int = int(sp_out.get("outcome", 1))
		var out_reason: String = String(sp_out.get("reason", "special_rule"))
		var out_title: String = "胜利 · %s" % out_reason if out_code == 1 else ("败北 · %s" % out_reason if out_code == 2 else "平局 · %s" % out_reason)
		_settle(out_title, out_code, out_reason)
		return
	var allies_alive := false
	var foes_alive := false
	for u in units:
		if not u.alive:
			continue
		if u.team == "ally":
			allies_alive = true
		else:
			foes_alive = true
	# War_isEnd（src: dream_v2_zh.lua:115694 起）：1 胜 / 2 败 / 3 平（双方全灭；ZDDH==237 例外）
	if not foes_alive and not allies_alive:
		_settle("平局 · 双方全灭", 3, "both_all_dead")
	elif not foes_alive:
		_settle("胜利 · 敌方全灭", 1, "enemy_all_dead")
	elif not allies_alive:
		_settle("败北 · 我方全灭", 2, "ally_all_dead")

func _settle(result: String, outcome: int = 1, reason: String = "enemy_all_dead") -> void:
	_over = true
	_flush_yanji_silver()
	_strike_tail = 0.0
	Rules.restore_all_yirong(units)
	if not _embedded or Game == null or Game.event_ctx == null:
		for u in units:
			_restore_transient_unit(u, null)
	_zyhb_state = 0
	_zyhb_actor = {}
	_counter_control = {}
	_counter_finish_gauge = 0.0
	_outcome = outcome
	_outcome_reason = reason
	_result_title = result
	# Round 80：录像落盘（胜/败/和 + 关键帧）；回放模式下绝不重复落盘或污染真实存档/成就。
	if not _replay_playback and not _replay_rec.is_empty():
		_replay_rec["result"] = 1 if outcome == 1 else (2 if outcome == 2 else 3)
		_replay_rec["result_title"] = result
		_replay_capture("战斗结束：%s" % result, {"kind": "end", "outcome": outcome, "reason": reason})
		ReplaySystemScript.save_record(_replay_rec)
		_replay_rec = {}
	_reward_lines.clear()
	if _replay_playback:
		var exp_t := String(_request.get("replay_expected_title", ""))
		_reward_lines.append("录像回放完成（不影响实际存档、奖励与成就）")
		if not exp_t.is_empty():
			_reward_lines.append("原战记录：%s" % exp_t)
	elif _embedded and Game != null and Game.event_ctx != null:
		# Round 93：战后状态回写（原版 War_EndPersonData + Health_in_Battle_Reset，src: 121867-121949 / 185691-185753）
		_apply_post_battle_writeback(outcome)
		var ally_pids: Array = []
		for u in units:
			if bool(u.get("temporary_summon", false)):
				continue
			if String(u.get("team", "")) == "ally" and bool(u.get("alive", false)):
				var pid := int(u.get("person_id", -1))
				if pid >= 0:
					ally_pids.append(pid)
		if outcome == 1 and not ally_pids.is_empty():
			var rw93: Array[String] = Rules.apply_war_rewards(
				Game.event_ctx,
				int(_request.get("warid", -1)),
				int(_request.get("exp", 0)),
				ally_pids,
				true,
				{"restore": false})
			_reward_lines.append_array(rw93)
	var title := _result_panel.find_child("Title", true, false) as Label
	if title:
		title.text = ("回放结束 · %s" % result) if _replay_playback else result
	if _result_rewards_label != null:
		if _reward_lines.is_empty():
			_result_rewards_label.text = ""
		else:
			_result_rewards_label.text = "\n".join(_reward_lines)
	_pending_alloc = {"攻击力": 0, "防御力": 0, "轻功": 0}
	_refresh_result_alloc_panel()
	var is_headless: bool = DisplayServer.get_name() == "headless"
	# 胜利先呈现宋瓷鎏金「战斗胜利」横幅，再展开战后结算卡
	if outcome == 1 and not is_headless and _victory_banner != null:
		_victory_banner.visible = true
		_settle_delay = maxf(SETTLE_FX_DELAY if (_has_active_fx() or _has_active_death()) else 0.78, 0.78)
		_result_panel.visible = false
	elif _has_active_fx() or _has_active_death():
		_settle_delay = SETTLE_FX_DELAY
		_result_panel.visible = false
	else:
		_settle_delay = -1.0
		_result_panel.visible = true

## 战后状态回写（原版 War_EndPersonData 121867-122060 + Health_in_Battle_Reset 185691-185753）。
## 先把战斗单位终值写回人物表（引擎单位是深拷贝，原版直接改 JY.Person），再按原版结算。
func _restore_transient_unit(u: Dictionary, ctx: Variant) -> void:
	Rules.restore_changchun(u)
	if u.has("jxjl"):
		Rules.restore_disarm(u, ctx)
		_refresh_disarm_bonuses(u)
	if int(u.get("xxnsbj", -1)) == 3:
		Rules.set_unit_neili_nature(u, 3)
		if Rules.match_id(int(u.get("person_id", -1)), 26, ctx.base if ctx != null else {}):
			var rp: Dictionary = u.get("raw_props", u)
			rp["特色指令"] = 1
			if u.has("特色指令"):
				u["特色指令"] = 1
		for key in ["xxnsbj", "xxns", "bd_rwx"]:
			u.erase(key)

func _apply_post_battle_writeback(outcome: int) -> void:
	if not _embedded or Game == null or Game.event_ctx == null:
		return
	var ctx: Variant = Game.event_ctx
	var rows: Array = []
	var pids: Array = []
	Rules.restore_all_yirong(units)
	for u in units:
		if bool(u.get("temporary_summon", false)):
			_restore_transient_unit(u, ctx)
			continue
		var pid: int = int(u.get("person_id", -1))
		if pid < 0:
			continue
		if bool(u.get("pre_huanhua_applied", false)) and Rules.match_id(pid, 118, ctx.base):
			# 原版121986–122005战后把武功3复位152，保留幻化后的极级熟练度。
			ctx.set_attrib(pid, "武功等级3", 990)
		pids.append(pid)
		rows.append({
			"pid": pid,
			"hp": int(u.get("hp", 0)), "mp": int(u.get("mp", 0)),
			"stamina": int(u.get("stamina", 0)),
			"hurt": int(u.get("hurt_deg", 0)), "poison": int(u.get("poison_deg", 0)),
			"ice": int(u.get("ice_deg", 0)), "burn": int(u.get("burn_deg", 0)),
			"hp_applied_mult": maxi(1, int(u.get("hp_applied_mult", 1))),
			"htfl_count": int(u.get("htfl_count", 0)),
			"zbss_jl": int(u.get("zbss_jl", -1)),
			"jxjl": int(u.get("jxjl", -1)),
			"xxnsbj": int(u.get("xxnsbj", -1)),
			"tongshou_cost": int(u.get("tongshou_cost", 0)),
			"haoling_used": bool(u.get("haoling_used", false)),
			"hp_normal_bonus": int(u.get("hp_normal_bonus", 0)),
		})
		if Rules.match_id(pid,556,ctx.base):
			ctx.battle_stick_stock[pid] = int(u.raw_props.get("专用2",0))
		if bool(u.get("pet_data_changed", false)):
			rows.back()["pet_data"] = u.get("raw_props", u)["专用1"]
		_restore_transient_unit(u, ctx)
		if u.has("curr_ng"):
			rows.back()["curr_ng"] = int(u["curr_ng"])
		if u.has("curr_qg"):
			rows.back()["curr_qg"] = int(u["curr_qg"])
	var war_id93: int = int(_request.get("warid", -1))
	var hb93: Dictionary = {}
	var hn93: Dictionary = {}
	for ln in Rules.health_in_battle_reset(ctx, pids, hb93, hn93, ctx.base):
		_reward_lines.append(String(ln))
	var wb93: Dictionary = Rules.war_end_person_data(ctx, rows, outcome, war_id93, ctx.base)
	if wb93.has("win_count"):
		_reward_lines.append_array(Achievements.update_progress_max("百战百胜", int(wb93["win_count"]), ctx.base))
	for ln2 in wb93.get("lines", []):
		_reward_lines.append(String(ln2))

# ---------------- 坐标换算与绘制（真实 64×64 等距战棋网格） ----------------

func cell_world(c: Vector2i) -> Vector2:
	return Vector2(
		(c.x - c.y) * CELL_W / 2.0 + WAR_SIZE * CELL_W / 2.0,
		(c.x + c.y) * CELL_H / 2.0 + CELL_H) * BS

func world_to_cell(world_pos: Vector2) -> Vector2i:
	var half_w := CELL_W / 2.0
	var half_h := CELL_H / 2.0
	var p := world_pos / BS
	var s := (p.y - CELL_H) / half_h
	var d := (p.x - WAR_SIZE * half_w) / half_w
	return Vector2i(int(round((s + d) / 2.0)), int(round((s - d) / 2.0)))

func _unhandled_input(event: InputEvent) -> void:
	if Game != null and Game.is_cheat_panel_open():
		return
	if _replay_playback:
		if event is InputEventMouseMotion and cam != null:
			var rmm := event as InputEventMouseMotion
			var rvp := get_viewport().get_visible_rect().size
			var rworld: Vector2 = cam.global_position + (rmm.position - rvp / 2.0)
			_hover_cell = world_to_cell(rworld)
			_hover_unit = _unit_at(_hover_cell)
		elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
			var rek := event as InputEventKey
			match rek.keycode:
				KEY_ESCAPE:
					_replay_restart_requested = false
					_close_battle()
					get_viewport().set_input_as_handled()
				KEY_SPACE:
					_toggle_replay_pause()
					get_viewport().set_input_as_handled()
				KEY_1:
					_set_replay_speed(1.0)
					get_viewport().set_input_as_handled()
				KEY_2:
					_set_replay_speed(2.0)
					get_viewport().set_input_as_handled()
				KEY_3:
					_set_replay_speed(4.0)
					get_viewport().set_input_as_handled()
		return
	if is_instance_valid(_cast_report) and _cast_report.visible:
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(_dunjia_dialog):
		return
	if _pre_huanhua_open:
		return
	if _handle_preformation_input(event):
		return
	if _handle_nzqk_control_input(event):
		return
	if _action_lock_t <= 0.0 and _handle_counter_control_input(event):
		return
	if _talent_popup != null and _talent_popup.visible:
		return
	if _over:
		return
	if event is InputEventMouseMotion and cam != null:
		var mm := event as InputEventMouseMotion
		var vp := get_viewport().get_visible_rect().size
		var world: Vector2 = cam.global_position + (mm.position - vp / 2.0)
		_hover_cell = world_to_cell(world)
		_hover_unit = _unit_at(_hover_cell)
		if _mode == "attack" and not _actor.is_empty():
			_hover_cell = _aim_for_cell(_hover_cell)
			_hover_unit = _unit_at(_hover_cell)
			if _attack_cells.has(_hover_cell):
				_aoe_cells = _compute_combo_aoe_cells(_actor, _hover_cell)
			else:
				_aoe_cells.clear()
		elif _is_command_mode():
			_update_command_preview()
		elif _mode == "view" and _status_label != null:
			_status_label.text = _view_status_text(_hover_unit)
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var ek := event as InputEventKey
		if _prep_open:
			if ek.keycode == KEY_ENTER or ek.keycode == KEY_KP_ENTER or ek.keycode == KEY_SPACE:
				_confirm_prep()
			return
		if ek.keycode == KEY_O:
			_toggle_global_auto()
			get_viewport().set_input_as_handled()
			return
		if not _move_anim.is_empty() or _action_lock_t > 0.0 or _mode == "acting":
			return
		if _mode == "view":
			var vstep := Vector2i.ZERO
			match ek.keycode:
				KEY_UP, KEY_W:
					vstep = Vector2i(0, -1)
				KEY_DOWN, KEY_S:
					vstep = Vector2i(0, 1)
				KEY_LEFT, KEY_A:
					vstep = Vector2i(-1, 0)
				KEY_RIGHT, KEY_D:
					vstep = Vector2i(1, 0)
			if vstep != Vector2i.ZERO:
				var vc: Vector2i = _hover_cell + vstep
				if _in_war_bounds(vc):
					_hover_cell = vc
					_hover_unit = _unit_at(vc)
					_cam_target = cell_world(vc)
					if _status_label != null:
						_status_label.text = _view_status_text(_hover_unit)
					get_viewport().set_input_as_handled()
				return
			if ek.keycode == KEY_ENTER or ek.keycode == KEY_KP_ENTER or ek.keycode == KEY_SPACE or ek.keycode == KEY_ESCAPE:
				_exit_view()
				get_viewport().set_input_as_handled()
				return
		if _mode == "move" or _mode == "attack" or _is_command_mode():
			var step_dir := Vector2i.ZERO
			match ek.keycode:
				KEY_UP, KEY_W:
					step_dir = Vector2i(0, -1)
				KEY_DOWN, KEY_S:
					step_dir = Vector2i(0, 1)
				KEY_LEFT, KEY_A:
					step_dir = Vector2i(-1, 0)
				KEY_RIGHT, KEY_D:
					step_dir = Vector2i(1, 0)
			if step_dir != Vector2i.ZERO:
				var nxt_cell: Vector2i = _hover_cell + step_dir
				var allow_step: bool = _in_war_bounds(nxt_cell)
				if _is_command_mode():
					allow_step = allow_step and _range_cells.has(nxt_cell)
				if allow_step:
					_hover_cell = nxt_cell
					_hover_unit = _unit_at(_hover_cell)
					_cam_target = cell_world(_hover_cell)
					if _mode == "attack" and not _actor.is_empty():
						if _attack_cells.has(_hover_cell):
							_aoe_cells = _compute_combo_aoe_cells(_actor, _hover_cell)
						else:
							_aoe_cells.clear()
					elif _is_command_mode():
						_update_command_preview()
					get_viewport().set_input_as_handled()
				return
			if ek.keycode == KEY_ENTER or ek.keycode == KEY_KP_ENTER or ek.keycode == KEY_SPACE:
				if _mode == "move":
					if _move_cells.has(_hover_cell):
						_confirm_move_to_cell(_hover_cell)
						get_viewport().set_input_as_handled()
				elif _mode == "attack":
					var atk_cell: Vector2i = _hover_cell
					if not _attack_cells.has(atk_cell) and not _selected_target.is_empty() and bool(_selected_target.get("alive", false)) and _attack_cells.has(_selected_target.cell):
						atk_cell = _selected_target.cell
					if _attack_cells.has(atk_cell):
						_execute_attack_at_cell(atk_cell)
						get_viewport().set_input_as_handled()
				elif _is_command_mode():
					if _range_cells.has(_hover_cell):
						_execute_command_at_cell(_mode, _hover_cell)
						get_viewport().set_input_as_handled()
				return
		if _mode == "idle" and _menu_open and not _actor.is_empty() and _actor.team == "ally" and not _is_ai_controlled(_actor):
			match ek.keycode:
				KEY_M:
					_do_move()
					return
				KEY_A:
					_start_attack_mode()
					return
				KEY_Y:
					if _yungong_panel != null and _yungong_panel.visible:
						_close_yungong_menu()
					else:
						_open_yungong_menu()
					return
				KEY_T:
					_open_tactics_menu()
					return
				KEY_G:
					_do_actup()
					return
				KEY_C:
					_do_focus()
					return
				KEY_P:
					_open_poison_mode()
					return
				KEY_J:
					_open_dec_poison_mode()
					return
				KEY_F:
					_open_doctor_mode()
					return
				KEY_V:
					_do_view()
					return
				KEY_W:
					_do_wait()
					return
				KEY_R:
					_do_rest()
					return
				KEY_D:
					_do_defend()
					return
				KEY_E:
					_open_item_menu()
					return
				KEY_X:
					_do_retreat()
					return
				KEY_Q:
					_do_tgrts()
					return
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					if (_item_panel == null or not _item_panel.visible) and (_skill_panel == null or not _skill_panel.visible) and (_tactics_panel == null or not _tactics_panel.visible) and (_yungong_panel == null or not _yungong_panel.visible):
						_start_attack_mode()
						get_viewport().set_input_as_handled()
						return
	if event.is_action_pressed("ui_cancel"):
		if _item_panel != null and _item_panel.visible:
			_close_item_menu()
			return
		if _aqing_move_pending and _mode == "move":
			_cancel_extra_move()
			return
		if _mode == "view":
			_exit_view()
			return
		if _tactics_panel != null and _tactics_panel.visible:
			_close_tactics_menu()
			return
		if _yungong_panel != null and _yungong_panel.visible:
			_close_yungong_menu()
			return
		if _mode == "move" or _mode == "attack" or _is_command_mode():
			if _mode == "attack":
				_clear_kfzs_state(_actor)
			_mode = "idle"
			_move_cells.clear()
			_attack_cells.clear()
			_aoe_cells.clear()
			_clear_command_state()
			_clear_anqi_state()
			_close_skill_menu()
			_open_menu()
			return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT and _mode == "view":
			_exit_view()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and _is_command_mode():
			_cancel_command_mode()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and _mode == "idle" and _tactics_panel != null and _tactics_panel.visible:
			_close_tactics_menu()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and _mode == "idle" and _yungong_panel != null and _yungong_panel.visible:
			_close_yungong_menu()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and (_mode == "move" or _mode == "attack"):
			if _aqing_move_pending and _mode == "move":
				_cancel_extra_move()
				return
			if _mode == "attack":
				_clear_kfzs_state(_actor)
			_mode = "idle"
			_move_cells.clear()
			_attack_cells.clear()
			_aoe_cells.clear()
			_close_skill_menu()
			_open_menu()
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and _mode == "idle" and not _prep_open and cam != null:
			var vp_r: Vector2 = get_viewport().get_visible_rect().size
			var world_r: Vector2 = cam.global_position + (mb.position - vp_r / 2.0)
			var cell_r: Vector2i = world_to_cell(world_r)
			var clicked_r: Dictionary = _unit_at(cell_r)
			if not clicked_r.is_empty():
				_open_talent_popup_for_unit(clicked_r)
				get_viewport().set_input_as_handled()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and cam != null and not _prep_open and _move_anim.is_empty() and _action_lock_t <= 0.0 and _mode != "acting" and not _actor.is_empty() and _actor.team == "ally" and not _is_ai_controlled(_actor):
			if MobileUI.active and _touch_stick != null and _touch_stick.is_visible_in_tree():
				if (_touch_stick.has_method("blocks_point") and bool(_touch_stick.call("blocks_point", mb.position))) or (_touch_stick.has_method("recently_released") and bool(_touch_stick.call("recently_released", 220))):
					return
			var vp := get_viewport().get_visible_rect().size
			var world: Vector2 = cam.global_position + (mb.position - vp / 2.0)
			var cell := world_to_cell(world)
			if _mode == "view":
				var vclicked := _unit_at(cell)
				if not vclicked.is_empty():
					_open_talent_popup_for_unit(vclicked)
					get_viewport().set_input_as_handled()
				return
			if _mode == "move":
				if _move_cells.has(cell):
					_confirm_move_to_cell(cell)
				return
			if _mode == "attack":
				var aim := _aim_for_cell(cell)
				if _attack_cells.has(aim):
					_execute_attack_at_cell(aim)
				else:
					var rinfo := _skill_range_info(_actor)
					_status_label.text = "该格不可选 · %s（右键返回）" % _aim_hint(rinfo)
				return
			if _is_command_mode():
				if _range_cells.has(cell):
					_execute_command_at_cell(_mode, cell)
				elif _status_label != null:
					_status_label.text = "超出施术范围，请选择高亮格内的目标（右键/Esc 返回）"
				return
			var clicked := _unit_at(cell)
			if not clicked.is_empty() and clicked.team != "ally":
				_selected_target = clicked
				_actor["dir"] = _calc_towards(_actor.cell, clicked.cell)
				var dist_t := absi(int(clicked.cell.x) - int(_actor.cell.x)) + absi(int(clicked.cell.y) - int(_actor.cell.y))
				_status_label.text = "目标：%s（Lv%d，生命 %d/%d，距离 %d 格）" % [
					clicked.name, clicked.level, clicked.hp, clicked.max_hp, dist_t]

func _confirm_move_to_cell(cell: Vector2i) -> void:
	if _actor.is_empty() or not _move_cells.has(cell):
		return
	if _aqing_confirm_cell and cell == _actor.cell:
		_end_aqing_move()
		return
	_replay_record_event("move", {"pid": int(_actor.get("person_id", -1)), "cell": cell})
	# Round 48：控鹤控制者移动时解除控制（src: 168571-168576）
	Rules.clear_konghe(_actor, units)
	var mpath := _reconstruct_move_path(_actor.cell, cell)
	if Rules.match_id(Rules._unit_pid(_actor), 673, _event_base()):
		_actor["_shaolin_steps"] = maxi(0, _move_range_of(_actor) - mpath.size())
	_actor_moved = true
	_mode = "idle"
	_move_cells.clear()
	_close_menu()
	var moving_u := _actor
	_status_label.text = "%s 正在移动至 (%d, %d)…" % [moving_u.name, cell.x, cell.y]
	_start_move_anim(moving_u, mpath, func() -> void:
		if _over or not bool(moving_u.get("alive", false)):
			return
		_sync_map_gates()
		if _aqing_move_pending:
			_end_aqing_move()
			return
		if _replay_playback:
			_replay_step_delay = 0.22
			_status_label.text = "回放中 · %s 到达 (%d, %d)" % [moving_u.name, cell.x, cell.y]
		elif _is_ai_controlled(moving_u):
			_menu_open = false
			_close_menu()
			_enemy_delay = AI_ACT_DELAY
			_status_label.text = "自动战斗接管：%s 到达 (%d, %d)…" % [moving_u.name, cell.x, cell.y]
		else:
			_open_menu()
			_status_label.text = "%s 到达 (%d, %d)，可继续攻击 / 等待 / 休息 / 防御" % [moving_u.name, cell.x, cell.y])


## 161102–161175：出招追加段后仅可再移动一次，不能再开启攻击或物品菜单。
# 106593–106651 空位校验成功才位移并标记。
func _try_guifei_shift(actor: Dictionary, target: Dictionary) -> bool:
	var shift := Rules.guifei_shift_dest(actor, target)
	var dest: Vector2i = shift.dest
	if not shift.can_move or _is_war_blocked(dest) or not _unit_at(dest).is_empty():
		return false
	target["cell"] = dest
	target.erase("render_pos")
	actor["mrszbj"] = 1
	_spawn_popup(dest, "美人三招·贵妃回眸", Color(0.86, 0.88, 1.0), 2, 22)
	return true

func _begin_aqing_end_move(reset_gauge: float, label := "进趋如风", confirm_cell := true) -> bool:
	var foe := _nearest_foe(_actor)
	if foe.is_empty():
		return false
	_aqing_confirm_cell = confirm_cell
	var reach := _compute_move_cells(_actor)
	if reach.is_empty():
		_aqing_confirm_cell = false
		return false
	if _is_ai_controlled(_actor):
		_aqing_confirm_cell = false
		var dest: Vector2i = _actor.cell
		var best := (dest - Vector2i(foe.cell)).abs().x + (dest - Vector2i(foe.cell)).abs().y
		for pos: Vector2i in reach:
			var offset := (pos - Vector2i(foe.cell)).abs()
			if offset.x + offset.y < best:
				best = offset.x + offset.y
				dest = pos
		if dest != _actor.cell:
			Rules.clear_konghe(_actor, units)
			Rules.TalentStatus.reset_on_move(_actor, _event_base(), Rules)
			_actor["cell"] = dest
			_actor["render_pos"] = cell_world(dest)
			_sync_map_gates()
		return false
	_aqing_move_pending = true
	_aqing_move_gauge = reset_gauge
	_actor_moved = false
	_do_move()
	if _aqing_confirm_cell:
		_move_cells[_actor.cell] = true
		_hover_cell = _actor.cell
	if _status_label != null:
		_status_label.text = label + ("　选择落点，确认原地可停步" if _aqing_confirm_cell else "　选择额外移动位置，或右键 / Esc 结束行动")
	return true


func _cancel_extra_move() -> void:
	# 阿青的 War_SelectMove 返回空值时会重新选格，其他移动保持既有取消方式。
	if _aqing_confirm_cell:
		_hover_cell = _actor.cell
		queue_redraw()
	else:
		_end_aqing_move()


# 160994–161056、161794–161837。如阴只给我方存活队员一次六格移动，不改双方集气。
func _take_yin_move(reset_gauge: float) -> bool:
	var mover: Dictionary = {}
	for member in units:
		if not member.erase("flhs5"):
			continue
		member.erase("ryid")
		if member.get("team") == "ally" and bool(member.get("is_party", false)) and bool(member.get("alive", false)) and int(member.get("hp", 0)) > 0:
			mover = member
	if mover.is_empty() or _actor.is_empty() or _is_ai_controlled(mover) or _status_label == null:
		return false
	_yin_previous_actor = _actor
	_actor = mover
	_actor["flhs5"] = 2 # 161836，移动期间保留画地为牢等免清层标记。
	if _begin_aqing_end_move(reset_gauge, "难知如阴", false):
		return true
	_restore_yin_actor()
	return false

func _restore_yin_actor() -> void:
	if not _yin_previous_actor.is_empty():
		_actor.erase("flhs5")
		_actor = _yin_previous_actor
		_yin_previous_actor = {}

func _end_aqing_move() -> void:
	_aqing_confirm_cell = false
	_restore_yin_actor()
	_aqing_move_pending = false
	_mode = "idle"
	_move_cells.clear()
	_finish_actor(_aqing_move_gauge)

func _release_ui_focus() -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var fo: Control = vp.gui_get_focus_owner()
	if fo != null:
		fo.release_focus()

func _cell_height_b(c: Vector2i) -> float:
	if _war_height_b.is_empty() or not _in_war_bounds(c):
		return 0.0
	var i: int = c.y * WAR_SIZE + c.x
	return float(_war_height_b[i]) if i < _war_height_b.size() else 0.0

func _cell_height_d(c: Vector2i) -> float:
	if _war_height_d.is_empty() or not _in_war_bounds(c):
		return 0.0
	var i: int = c.y * WAR_SIZE + c.x
	return float(_war_height_d[i]) if i < _war_height_d.size() else 0.0

func _draw() -> void:
	_readout_actor_bounds.clear()
	if _war_ground_layer == null:
		_draw_backdrop()
	var vp := get_viewport().get_visible_rect()
	var cam_pos := cam.global_position if cam else Vector2.ZERO
	var world_rect := Rect2(cam_pos - vp.size / 2.0, vp.size)

	# 静态地面已由 WarGroundLayer (z_index=-1) 一次性烘焙提交；
	# 本函数只绘制格子高亮、合并裁剪后的预排序建筑/装饰与参战单位、以及动态特效。
	var half_w := CELL_W / 2.0
	var half_h := CELL_H / 2.0
	var margin_w := half_w * BS * 12.0
	var margin_h_top := half_h * BS * 12.0
	var margin_h_bottom := half_h * BS * 24.0
	var cull_min_x := world_rect.position.x - margin_w
	var cull_max_x := world_rect.end.x + margin_w
	var cull_min_y := world_rect.position.y - margin_h_top
	var cull_max_y := world_rect.end.y + margin_h_bottom

	# 战棋格高亮（行动者金框、可移动青框、锁定目标红框）
	_draw_grid_highlights()

	if _special_dim_dur > 0.0 and DisplayServer.get_name() != "headless":
		var dim_in: float = clampf(_special_dim_t / 0.14, 0.0, 1.0)
		var dim_out: float = clampf((_special_dim_dur - _special_dim_t) / 0.18, 0.0, 1.0)
		var dim_a: float = _special_dim_col.a * minf(dim_in, dim_out)
		if dim_a > 0.005:
			draw_rect(world_rect, Color(_special_dim_col.r, _special_dim_col.g, _special_dim_col.b, dim_a))

	# Pass 2：仅对少量参战人物排序，再与预排序的静态建筑/装饰线性归并绘制（零临时字典分配）
	var unit_items: Array = []
	for u in units:
		var pending_death: bool = bool(u.get("pending_death", false))
		var dying: bool = float(u.get("death_t", -1.0)) >= 0.0 and float(u.get("death_t", -1.0)) < DEATH_ANIM_DUR
		if not u.alive and not dying and not pending_death:
			continue
		var s_val: float = float(int(u.cell.x) + int(u.cell.y))
		var x_val: float = float(int(u.cell.x))
		if u.has("render_pos") and u["render_pos"] is Vector2:
			var rp: Vector2 = (u["render_pos"] as Vector2) / BS
			s_val = (rp.y - CELL_H) / half_h
			var d_val := (rp.x - WAR_SIZE * half_w) / half_w
			x_val = (s_val + d_val) * 0.5
		unit_items.append([s_val, x_val, u])
	unit_items.sort_custom(func(a: Array, b: Array) -> bool:
		var sa: float = float(a[0])
		var sb: float = float(b[0])
		if not is_equal_approx(sa, sb):
			return sa < sb
		return float(a[1]) < float(b[1]))

	var pi := 0
	var ui := 0
	var p_cnt := _war_static_props.size()
	var u_cnt := unit_items.size()
	while pi < p_cnt or ui < u_cnt:
		if pi < p_cnt:
			var sp: Array = _war_static_props[pi]
			var sp_x: float = float(sp[6])
			var sp_y: float = float(sp[7])
			if sp_x < cull_min_x or sp_x > cull_max_x or sp_y < cull_min_y or sp_y > cull_max_y:
				pi += 1
				continue
			if ui < u_cnt:
				var u_it: Array = unit_items[ui]
				var ps: float = float(sp[0])
				var us: float = float(u_it[0])
				var take_prop: bool
				if not is_equal_approx(ps, us):
					take_prop = ps < us
				else:
					var px_f: float = float(sp[1])
					var ux_f: float = float(u_it[1])
					if not is_equal_approx(px_f, ux_f):
						take_prop = px_f < ux_f
					else:
						take_prop = int(sp[2]) < 1
				if take_prop:
					draw_texture_rect_region(sp[3] as Texture2D, sp[4] as Rect2, sp[5] as Rect2, Color.WHITE, false)
					pi += 1
				else:
					_draw_unit(u_it[2] as Dictionary)
					ui += 1
			else:
				draw_texture_rect_region(sp[3] as Texture2D, sp[4] as Rect2, sp[5] as Rect2, Color.WHITE, false)
				pi += 1
		else:
			_draw_unit((unit_items[ui] as Array)[2] as Dictionary)
			ui += 1

	_draw_fx()

func _draw_war_fields(hw: float, hh: float) -> void:
	for cell: Vector2i in _war_map_asfw:
		var pos := cell_world(cell) - Vector2(0.0, _cell_height_b(cell) * BS)
		_draw_diamond(pos, hw, hh, Color(0.96, 0.71, 0.26, 0.19 if int(_war_map_asfw[cell]) == 2 else 0.09))
		_draw_diamond_outline(pos, hw, hh, Color(0.95, 0.72, 0.24, 0.24), 1.0)
	if not _war_map_gates.is_empty():
		var font := UITheme.load_font()
		for cell: Vector2i in _war_map_gates:
			var gate := int(_war_map_gates[cell])
			if gate < 1 or gate > 8 or not _in_war_bounds(cell):
				continue
			var pos := cell_world(cell) - Vector2(0.0, _cell_height_b(cell) * BS)
			var tint: Color = GATE_COLORS[gate]
			_draw_diamond(pos, hw, hh, Color(tint, 0.34))
			_draw_diamond_outline(pos, hw, hh, Color(tint, 0.85))
			if font != null:
				draw_string_outline(font, pos + Vector2(-20, 5), GATE_NAMES[gate], HORIZONTAL_ALIGNMENT_CENTER, 40, 13, 3, Color.BLACK)
				draw_string(font, pos + Vector2(-20, 5), GATE_NAMES[gate], HORIZONTAL_ALIGNMENT_CENTER, 40, 13, tint)
	if _mode == "acting":
		for cell: Vector2i in _war_map_mark4:
			var pos := cell_world(cell) - Vector2(0.0, _cell_height_b(cell) * BS)
			_draw_diamond(pos, hw, hh, Color(0.97, 0.64, 0.19, 0.23))
			_draw_diamond_outline(pos, hw, hh, Color(1.0, 0.83, 0.49, 0.44), 1.0)

func _draw_grid_highlights() -> void:
	var hw := CELL_W / 2.0 * BS
	var hh := CELL_H / 2.0 * BS
	_draw_war_fields(hw, hh)
	if _counter_control.has("aim_cells"):
		for c: Vector2i in _counter_control.aim_cells:
			_draw_diamond(cell_world(c)-Vector2(0.0,_cell_height_b(c)*BS),hw,hh,Color(0.24,0.76,0.86,0.26))
		for c: Vector2i in _counter_control.area:
			_draw_diamond(cell_world(c)-Vector2(0.0,_cell_height_b(c)*BS),hw,hh,Color(0.98,0.38,0.18,0.45))
		var cursor: Vector2i = _counter_control.cursor
		_draw_diamond_outline(cell_world(cursor)-Vector2(0.0,_cell_height_b(cursor)*BS),hw,hh,Color("ffe395"),2.5)
	elif _mode == "move" or _mode == "formation":
		for c_v in _move_cells.keys():
			var c: Vector2i = c_v
			var col := Color(0.28, 0.78, 0.96, 0.55) if c == _hover_cell else Color(0.20, 0.62, 0.88, 0.32)
			_draw_diamond(cell_world(c) - Vector2(0.0, _cell_height_b(c) * BS), hw, hh, col)
	elif _mode == "attack":
		for c_v in _attack_cells.keys():
			var c: Vector2i = c_v
			var cp: Vector2 = cell_world(c) - Vector2(0.0, _cell_height_b(c) * BS)
			_draw_diamond(cp, hw, hh, Color(0.24, 0.76, 0.86, 0.24))
			_draw_diamond_outline(cp, hw, hh, Color(0.55, 0.92, 0.98, 0.72), 1.4)
		for a_v in _aoe_cells.keys():
			var ac: Vector2i = a_v
			var acp: Vector2 = cell_world(ac) - Vector2(0.0, _cell_height_b(ac) * BS)
			_draw_diamond(acp, hw, hh, Color(0.88, 0.26, 0.20, 0.42))
			_draw_diamond_outline(acp, hw, hh, Color(0.95, 0.78, 0.34, 0.92), 2.2)
		for ac: Vector2i in _bzbs_preview(_actor, _hover_cell, _aoe_cells):
			var cp := cell_world(ac) - Vector2(0.0, _cell_height_b(ac) * BS)
			_draw_diamond(cp, hw, hh, Color(0.99, 0.58, 0.13, 0.24))
			_draw_diamond_outline(cp, hw, hh, Color(1.0, 0.65, 0.18, 0.9), 1.4)
	elif _is_command_mode():
		var tint := Color(0.30, 0.84, 0.66, 0.22)
		if _mode == "dec_poison":
			tint = Color(0.36, 0.78, 0.96, 0.22)
		elif _mode == "poison":
			tint = Color(0.64, 0.88, 0.32, 0.22)
		elif _mode == "anqi":
			tint = Color(0.92, 0.74, 0.34, 0.22)
		for c_v in _range_cells.keys():
			var c: Vector2i = c_v
			var cp: Vector2 = cell_world(c) - Vector2(0.0, _cell_height_b(c) * BS)
			_draw_diamond(cp, hw, hh, tint)
		for t_v in _command_cells.keys():
			var tc: Vector2i = t_v
			var tcp: Vector2 = cell_world(tc) - Vector2(0.0, _cell_height_b(tc) * BS)
			_draw_diamond(tcp, hw, hh, Color(0.92, 0.78, 0.30, 0.42))
			_draw_diamond_outline(tcp, hw, hh, Color(0.98, 0.86, 0.42, 0.95), 2.0)
		for a_v in _aoe_cells.keys():
			var ac2: Vector2i = a_v
			var acp2: Vector2 = cell_world(ac2) - Vector2(0.0, _cell_height_b(ac2) * BS)
			_draw_diamond(acp2, hw, hh, Color(0.88, 0.26, 0.20, 0.36))
			_draw_diamond_outline(acp2, hw, hh, Color(0.95, 0.78, 0.34, 0.88), 2.0)
	elif not _nzqk_control.is_empty():
		for nz_c_v in _nzqk_cells:
			var nz_c: Vector2i = nz_c_v
			var nz_cp: Vector2 = cell_world(nz_c) - Vector2(0.0, _cell_height_b(nz_c) * BS)
			var nz_col := Color(0.98, 0.72, 0.36, 0.50) if nz_c == _nzqk_hover else Color(0.98, 0.72, 0.36, 0.24)
			_draw_diamond(nz_cp, hw, hh, nz_col)
			_draw_diamond_outline(nz_cp, hw, hh, Color(0.99, 0.86, 0.52, 0.95), 2.0)
	elif _mode == "view":
		var vc2: Vector2 = cell_world(_hover_cell) - Vector2(0.0, _cell_height_b(_hover_cell) * BS)
		_draw_diamond(vc2, hw, hh, Color(0.94, 0.80, 0.38, 0.28))
		_draw_diamond_outline(vc2, hw, hh, Color(0.98, 0.88, 0.48, 0.95), 2.2)
	if not _over and not _actor.is_empty() and _actor.alive:
		var ac_cell: Vector2i = _actor.cell
		var ap := cell_world(ac_cell) - Vector2(0.0, _cell_height_b(ac_cell) * BS)
		_draw_diamond(ap, hw, hh, Color(0.92, 0.76, 0.32, 0.30))
		_draw_diamond_outline(ap, hw, hh, Color(0.96, 0.82, 0.36, 0.95), 2.0)
	if not _over and not _selected_target.is_empty() and bool(_selected_target.get("alive", false)):
		var tc_cell: Vector2i = _selected_target.cell
		var tp := cell_world(tc_cell) - Vector2(0.0, _cell_height_b(tc_cell) * BS)
		_draw_diamond(tp, hw, hh, Color(0.90, 0.25, 0.25, 0.24))
		_draw_diamond_outline(tp, hw, hh, Color(0.96, 0.32, 0.32, 0.90), 2.0)

func _draw_backdrop() -> void:
	var vp := get_viewport().get_visible_rect()
	var cam_pos := cam.global_position if cam else Vector2.ZERO
	var world_rect := Rect2(cam_pos - vp.size / 2.0, vp.size)
	draw_rect(world_rect, Color(0.05, 0.07, 0.09, 1.0))

## 图集帧解析：maps/war/*.bin 为原始未除 2 值（100% 需 id >> 1 查 wmap）；maps/sub/* 已除 2（直查 smap）。
func _wmap_frames(id: int) -> Array:
	if id <= 0 or _war_atlas == null:
		return []
	var tid: int = (id >> 1) if _war_div2 else id
	return _war_atlas.get_frames(tid)

func _draw_wmap_frame(frame: Dictionary, anchor: Vector2, modulate: Color) -> void:
	var tex: Texture2D = _war_atlas.textures[frame.get("atlas", 0)] if not _war_atlas.textures.is_empty() else null
	if tex == null:
		return
	var ts := _war_atlas.tile_scale if _war_atlas else 1.0
	var rect: Rect2 = frame.rect
	var dest := Rect2(anchor - Vector2(frame.anchor) / ts * BS, rect.size / ts * BS)
	draw_texture_rect_region(tex, dest, rect, modulate, false)

func _draw_unit(u: Dictionary) -> void:
	var p: Vector2
	if u.has("render_pos") and u["render_pos"] is Vector2:
		var uc_rp: Vector2i = u.cell
		var h_px: float = float(u.get("render_h", _cell_height_b(uc_rp) * BS))
		p = (u["render_pos"] as Vector2) - Vector2(0.0, h_px)
	else:
		var uc: Vector2i = u.cell
		p = cell_world(uc) - Vector2(0.0, _cell_height_b(uc) * BS)
	var ht := float(u.get("hit_flash_t", -1.0))
	var dt := float(u.get("death_t", -1.0))
	var mod := Color.WHITE
	var offset := Vector2.ZERO
	# 高低威力共同使用短促受击；峰值才出现更明显的收势。
	if ht >= 0.0 and ht < HIT_FLASH_DUR:
		var tier := clampi(int(u.get("impact_tier", 0)), 0, 3)
		var hit_decay := 1.0 - smoothstep(0.0, 0.29, ht)
		var shake := sin(ht * 28.0) * hit_decay * float([1.1, 2.0, 3.5, 5.0][tier])
		offset.x += shake
		var warmth := float([0.12, 0.19, 0.35, 0.60][tier]) * hit_decay
		mod = Color(1.0 + warmth, 1.0 + warmth * 0.3, 1.0 - warmth * 0.35, 1.0)
	# 击倒演出：前 0.42s 保留实体（HP 清零 + 受击反馈），后 0.36s 平滑下沉淡出
	if dt >= 0.0:
		if dt < 0.42:
			mod = Color(1.25, 0.65, 0.65, 1.0)
		else:
			var fade := clampf(1.0 - (dt - 0.42) / maxf(0.01, DEATH_ANIM_DUR - 0.42), 0.0, 1.0)
			mod = Color(0.85, 0.55, 0.55, fade)
			offset.y += (1.0 - fade) * 8.0
	var draw_p := p + offset
	var wat: float = float(u.get("windup_aura_t", -1.0))
	var wa_style: String = String(u.get("windup_aura_style", "normal"))
	var rage_scale: float = 1.0
	if DisplayServer.get_name() != "headless":
		if bool(u.get("alive", false)) and int(u.get("rage", 0)) >= Rules.RAGE_MAX:
			var r_pulse: float = 0.5 + 0.5 * sin(float(Time.get_ticks_msec()) * 0.006)
			_draw_iso_ring(draw_p, lerpf(28.0, 34.0, r_pulse), Color(0.98, 0.28, 0.14, lerpf(0.55, 0.90, r_pulse)), 2.6, lerpf(0.08, 0.18, r_pulse))
			_draw_iso_ring(draw_p, lerpf(20.0, 24.0, r_pulse), Color(1.0, 0.82, 0.26, lerpf(0.65, 0.95, r_pulse)), 1.8, 0.0)
		if wat >= 0.0:
			var wdur: float = maxf(0.05, float(u.get("windup_aura_dur", WINDUP_DUR)))
			var wp: float = clampf(wat / wdur, 0.0, 1.0)
			if wa_style == "rage":
				var pulse_r: float = 0.5 + 0.5 * sin(wat * 24.0)
				rage_scale = lerpf(1.02, 1.12, pulse_r)
				if dt < 0.0 and (ht < 0.0 or ht >= HIT_FLASH_DUR):
					mod = Color(lerpf(1.06, 1.24, pulse_r), lerpf(1.02, 1.12, pulse_r), 0.94, mod.a)
				_draw_iso_ring(draw_p, lerpf(50.0, 18.0, wp), Color(1.0, 0.34, 0.14, lerpf(0.45, 0.95, wp)), 3.2, lerpf(0.10, 0.26, wp))
				_draw_iso_ring(draw_p, lerpf(32.0, 12.0, wp), Color(1.0, 0.86, 0.28, lerpf(0.40, 0.95, wp)), 2.2, 0.0)
			elif wa_style == "ultimate":
				var belt := lerpf(58.0, 16.0, wp)
				_draw_iso_ring(draw_p, belt, Color(1.0, 0.71, 0.24, lerpf(0.32, 0.98, wp)), 3.2, 0.16 * wp)
				_draw_iso_ring(draw_p, belt * 0.64, Color(1.0, 0.94, 0.68, 0.85), 2.4, 0.0)
				for spoke in 8:
					var angle := float(spoke) * TAU / 8.0 + wp * PI * 0.5
					var dir := Vector2(cos(angle), sin(angle) * 0.5)
					draw_line(draw_p + dir * belt, draw_p + dir * (belt + 16.0), Color(1.0, 0.84, 0.4, wp), 2.2, true)
			elif wa_style == "combo":
				_draw_iso_ring(draw_p, lerpf(44.0, 16.0, wp), Color(0.38, 0.92, 1.0, lerpf(0.38, 0.94, wp)), 2.6, lerpf(0.08, 0.22, wp))
				_draw_iso_ring(draw_p, lerpf(28.0, 10.0, wp), Color(1.0, 0.86, 0.32, lerpf(0.36, 0.92, wp)), 2.0, 0.0)
			else:
				var is_ally_u: bool = String(u.get("team", "")) == "ally"
				var aura_col: Color = Color(0.96, 0.80, 0.34, lerpf(0.32, 0.92, wp)) if is_ally_u else Color(0.95, 0.36, 0.28, lerpf(0.32, 0.92, wp))
				_draw_iso_ring(draw_p, lerpf(42.0, 14.0, wp), aura_col, 2.4, lerpf(0.08, 0.24, wp))
				_draw_iso_ring(draw_p, lerpf(26.0, 8.0, wp), Color(1.0, 0.94, 0.72, lerpf(0.25, 0.88, wp)), 1.6, 0.0)
	var solo_active: bool = _solo_charge.is_active() and _solo_charge.actor_cell == u.cell
	var solo_aim: Vector2 = cell_world(_solo_charge.aim_cell) if solo_active else draw_p
	if solo_active:
		_solo_charge.draw_back(self, draw_p, solo_aim)
	var drawn := false
	var top_h := 48.0 * BS
	var bob_y: float = 0.0
	# 移动中仅在拥有专属 walk 资源时播放走路帧；无专属 walk 的角色保持自身 fight 贴图微沉步态
	if u.has("walk_anim_t"):
		var wsheet: Dictionary = _load_walk_sheet(u)
		if not wsheet.is_empty():
			var wtex: Texture2D = wsheet.get("tex", null) as Texture2D
			var wframes_v: Variant = wsheet.get("frames", [])
			var wframes: Array = wframes_v as Array if wframes_v is Array else []
			if wtex != null and not wframes.is_empty():
				var wdirs: int = maxi(1, int(wsheet.get("dirs", 4)))
				var wper_dir: int = maxi(1, int(wsheet.get("per_dir", 7)))
				var wdir: int = clampi(int(u.get("dir", 0)), 0, wdirs - 1)
				var stride_frames: int = maxi(1, wper_dir - 1)
				var walk_t: float = float(u.get("walk_anim_t", 0.0))
				var wstep: int = 1 + (int(floor(walk_t * WALK_ANIM_FPS)) % stride_frames)
				var wfidx: int = clampi(wdir * wper_dir + wstep, 0, wframes.size() - 1)
				var wf: Dictionary = wframes[wfidx] as Dictionary
				var wscale: float = float(wsheet.get("scale", 1.0))
				var wrect := Rect2(float(wf.get("x", 0)), float(wf.get("y", 0)), float(wf.get("w", 0)), float(wf.get("h", 0)))
				var wdest := Rect2(draw_p - Vector2(float(wf.get("dx", 0)), float(wf.get("dy", 0))) * wscale * BS * rage_scale, Vector2(float(wf.get("w", 0)), float(wf.get("h", 0))) * wscale * BS * rage_scale)
				draw_texture_rect_region(wtex, wdest, wrect, mod, false)
				top_h = maxf(float(wf.get("dy", 0)), float(wf.get("h", 0)) * 0.8) * wscale * BS * rage_scale
				drawn = true
		else:
			var wt_bob: float = float(u.get("walk_anim_t", 0.0))
			bob_y = absf(sin(wt_bob * 10.0)) * -1.8
	var sprite_p: Vector2 = draw_p + Vector2(0.0, bob_y)
	var atlas := _load_fight(String(u.get("fight", "")))
	if not drawn and atlas.tex != null and not atlas.frames.is_empty():
		var dir := clampi(int(u.get("dir", 0)), 0, 3)
		var sf := int(u.get("fight_style_frames", 0))
		var start_off := int(u.get("fight_idle_start", 0))
		var anim_t := float(u.get("act_anim_t", -1.0))
		var preparing: bool = solo_active and _solo_charge.is_preparing() and dt < 0.0
		var pose_matches := _same_solo_pose(u)
		var prepared: bool = preparing and pose_matches and not bool(_solo_pose.get("released", false))
		# 等待只使用已经核过的持势帧；未知图集/动作保守等待于原站立。
		# 追加段也按已解析的本段选套快照，避免读取尚未切换的上一招动作套。
		if prepared:
			dir = int(_solo_pose.direction)
			sf = int(_solo_pose.frames)
			start_off = int(_solo_pose.start)
		elif preparing:
			anim_t = -1.0
		elif anim_t >= 0.0 and int(u.get("act_style_frames", 0)) > 0:
			sf = int(u.get("act_style_frames", 0))
			start_off = int(u.get("act_style_start", 0))
		if sf <= 0:
			sf = maxi(1, atlas.frames.size() / 4)
			start_off = 0
		var strip := Rules.fight_strip(String(u.get("fight", "")), dir, start_off, sf)
		var base := strip.x
		sf = strip.y
		var fidx := base
		if prepared:
			fidx = base + int(_solo_pose.hold)
		elif anim_t >= 0.0 and sf > 1:
			var timing: Dictionary = u.get("act_timing", {})
			var frame := Rules.fight_frame_at(timing, anim_t) if not timing.is_empty() else int(anim_t / UNIT_ACT_ANIM_DUR * sf)
			if pose_matches and dt < 0.0 and bool(_solo_pose.get("released", false)) and strip == _solo_pose.strip and not timing.is_empty():
				frame = _solo_release_frame(timing, anim_t)
			fidx = base + clampi(frame, 0, sf - 1)
		fidx = clampi(fidx, 0, atlas.frames.size() - 1)
		var f: Dictionary = atlas.frames[fidx]
		var fscale: float = float(atlas.get("scale", 1.0))
		var rect := Rect2(f.x, f.y, f.w, f.h)
		var dest := Rect2(sprite_p - Vector2(f.dx, f.dy) * fscale * BS * rage_scale, Vector2(f.w, f.h) * fscale * BS * rage_scale)
		draw_texture_rect_region(atlas.tex, dest, rect, mod, false)
		top_h = maxf(float(f.dy), float(f.h) * 0.8) * fscale * BS * rage_scale
		drawn = true
	if not drawn:
		var head := _load_head(String(u.get("head_id", "")))
		if head != null:
			var size := Vector2(48, 48) * BS * rage_scale
			draw_texture_rect(head, Rect2(sprite_p - Vector2(size.x / 2.0, size.y), size), false, mod)
			top_h = size.y
		else:
			_draw_diamond(sprite_p, 18.0 * BS * rage_scale, 9.0 * BS * rage_scale, Color(0.35, 0.45, 0.55, 0.9 * mod.a))
			top_h = 20.0 * BS * rage_scale
	if DisplayServer.get_name() != "headless":
		if wat >= 0.0 and wa_style == "rage":
			var step_seed: int = int(wat * 18.0)
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(Vector2i(step_seed, int(u.get("id", 0)) * 31 + 7))
			var center_b: Vector2 = draw_p - Vector2(0.0, 26.0)
			for bi: int in 5:
				var base_ang: float = float(bi) * TAU / 5.0 + rng.randf_range(-0.35, 0.35)
				var outer_r: float = rng.randf_range(36.0, 56.0)
				var inner_r: float = rng.randf_range(8.0, 16.0)
				var p0: Vector2 = center_b + Vector2(cos(base_ang), sin(base_ang) * 0.72) * inner_r
				var p3: Vector2 = center_b + Vector2(cos(base_ang), sin(base_ang) * 0.72) * outer_r
				var perp: Vector2 = Vector2(-sin(base_ang), cos(base_ang))
				var p1: Vector2 = p0.lerp(p3, 0.35) + perp * rng.randf_range(-10.0, 10.0)
				var p2: Vector2 = p0.lerp(p3, 0.70) + perp * rng.randf_range(-12.0, 12.0)
				var bolt_pts := PackedVector2Array([p0, p1, p2, p3])
				draw_polyline(bolt_pts, Color(1.0, 0.82, 0.28, 0.85), 4.5)
				draw_polyline(bolt_pts, Color(0.92, 0.98, 1.0, 0.98), 2.0)
		var rft: float = float(u.get("rage_flash_t", -1.0))
		if rft >= 0.0 and rft < 0.20:
			var rfp: float = clampf(rft / 0.20, 0.0, 1.0)
			var rf_a: float = 1.0 - rfp
			var fc: Vector2 = draw_p - Vector2(0.0, 26.0)
			var arm_long: float = lerpf(48.0, 12.0, rfp)
			var arm_diag: float = lerpf(32.0, 8.0, rfp)
			var glow_col := Color(1.0, 0.84, 0.28, 0.85 * rf_a)
			var core_col := Color(0.98, 1.0, 1.0, 0.98 * rf_a)
			for dir_v: Vector2 in [Vector2(arm_long, 0.0), Vector2(0.0, arm_long), Vector2(arm_diag, arm_diag), Vector2(arm_diag, -arm_diag)]:
				draw_line(fc - dir_v, fc + dir_v, glow_col, lerpf(5.0, 1.5, rfp))
				draw_line(fc - dir_v * 0.85, fc + dir_v * 0.85, core_col, lerpf(2.4, 0.8, rfp))
			draw_circle(fc, lerpf(10.0, 2.0, rfp), core_col)
	if DisplayServer.get_name() != "headless":
		var irt: float = float(u.get("impact_ring_t", -1.0))
		if irt >= 0.0 and irt < IMPACT_RING_DUR:
			_draw_impact_brush(draw_p - Vector2(0.0, top_h * 0.4), u, irt)
	# 血条锚定人物站立头顶固定高度，不随出招/步行/暴怒帧起伏，也不做自动避让（允许单位间自然遮挡）。
	var bar_h := _stable_unit_bar_height(u)
	_draw_hud(_display_unit(u), p, bar_h, mod.a)
	# 用固定头顶高度计算安全区，避免读数与血条随动作帧上下跳动。
	_readout_actor_bounds[u.cell] = Rect2(p + Vector2(-27.0, -bar_h - 19.0), Vector2(54.0, bar_h + 24.0))

var _unit_bar_height_cache: Dictionary = {}

func _stable_unit_bar_height(u: Dictionary) -> float:
	var fight_id := String(u.get("fight", ""))
	var sf := int(u.get("fight_style_frames", 0))
	var start_off := int(u.get("fight_idle_start", 0))
	var head_id := String(u.get("head_id", ""))
	var key := "%s|%d|%d|%s" % [fight_id, start_off, sf, head_id]
	if _unit_bar_height_cache.has(key):
		return float(_unit_bar_height_cache[key])
	var h := 48.0 * BS
	var atlas := _load_fight(fight_id)
	if atlas.tex != null and not atlas.frames.is_empty():
		var fscale: float = float(atlas.get("scale", 1.0))
		var eff_sf := sf if sf > 0 else maxi(1, atlas.frames.size() / 4)
		var eff_off := start_off if sf > 0 else 0
		var atlas_img: Image = atlas.tex.get_image()
		var max_h := 0.0
		for d in 4:
			var strip := Rules.fight_strip(fight_id, d, eff_off, eff_sf)
			var fidx := clampi(strip.x, 0, atlas.frames.size() - 1)
			var f: Dictionary = atlas.frames[fidx]
			var fh := maxf(float(f.dy), float(f.h) * 0.8) * fscale * BS
			if atlas_img != null and int(f.w) > 0 and int(f.h) > 0:
				var rx := clampi(int(f.x), 0, atlas_img.get_width() - 1)
				var ry := clampi(int(f.y), 0, atlas_img.get_height() - 1)
				var rw := mini(int(f.w), atlas_img.get_width() - rx)
				var rh := mini(int(f.h), atlas_img.get_height() - ry)
				if rw > 0 and rh > 0:
					var used: Rect2i = atlas_img.get_region(Rect2i(rx, ry, rw, rh)).get_used_rect()
					if used.size.y > 0:
						fh = maxf(24.0, (float(f.dy) - float(used.position.y)) * fscale * BS)
			max_h = maxf(max_h, fh)
		if max_h > 0.0:
			h = max_h
	elif _load_head(head_id) == null:
		h = 20.0 * BS
	_unit_bar_height_cache[key] = h
	return h

## 重击是短促偏锋，绝顶一击才有墨迹、金锋和残笔。随时间收束，无持续光晕。
func _draw_impact_brush(center: Vector2, u: Dictionary, elapsed: float) -> void:
	var peak := int(u.get("impact_brush_tier", 0)) == ImpactStyle.PEAK
	var progress := clampf(elapsed / (IMPACT_RING_DUR if peak else 0.20), 0.0, 1.0)
	var alpha := 1.0 - smoothstep(0.04, 1.0, progress)
	if alpha <= 0.001:
		return
	var direction: Vector2 = u.get("impact_direction", Vector2.RIGHT)
	var sign_x := -1.0 if direction.x < 0.0 else 1.0
	var axis := Vector2(sign_x, -0.42).normalized()
	var normal := Vector2(-axis.y, axis.x)
	var length := lerpf(56.0 if peak else 31.0, 23.0, progress)
	var spread := lerpf(8.0 if peak else 2.2, 0.6, progress)
	# 半干笔迹沿攻击方向短扫，尾部收尖。
	for i in range(3 if peak else 1):
		var lateral := (float(i) - 1.0) * 12.0 if peak else 0.0
		var origin := center + normal * lateral + axis * (7.0 + progress * 9.0)
		var tip := origin + axis * length
		var tail := origin - axis * length * 0.68
		var body := PackedVector2Array([tail, origin - axis * length * 0.36 - normal * spread,
			origin + axis * length * 0.12 - normal * spread * 0.8, tip,
			origin + axis * length * 0.02 + normal * spread * 0.48, origin - axis * length * 0.50 + normal * spread * 0.65])
		if peak:
			draw_colored_polygon(body, Color("241912", alpha * 0.72))
		var edge := PackedVector2Array([tail + normal * spread * 0.2, origin - normal * spread * 0.24, tip, origin + normal * spread * 0.22])
		draw_colored_polygon(edge, Color("ffe4aa", alpha * (0.96 if peak else 0.68)))
		if peak and i == 1:
			draw_line(origin - axis * length * 0.15 - normal * spread * 0.34, tip, Color("fff2d4", alpha), 1.35, true)

func _draw_iso_ring(center: Vector2, radius: float, col: Color, width: float = 2.0, fill_alpha: float = 0.0) -> void:
	var pts := PackedVector2Array()
	var segs: int = 24
	for i: int in range(segs + 1):
		var ang: float = float(i) / float(segs) * TAU
		pts.append(center + Vector2(cos(ang) * radius, sin(ang) * radius * 0.5))
	if fill_alpha > 0.0:
		draw_colored_polygon(pts, Color(col.r, col.g, col.b, fill_alpha))
	draw_polyline(pts, col, width)

func _draw_diamond(c: Vector2, hw: float, hh: float, col: Color) -> void:
	var pts := PackedVector2Array([
		c + Vector2(0, -hh), c + Vector2(hw, 0),
		c + Vector2(0, hh), c + Vector2(-hw, 0)])
	draw_colored_polygon(pts, col)

func _draw_diamond_outline(c: Vector2, hw: float, hh: float, col: Color, width: float = 1.5) -> void:
	var pts := PackedVector2Array([
		c + Vector2(0, -hh), c + Vector2(hw, 0),
		c + Vector2(0, hh), c + Vector2(-hw, 0), c + Vector2(0, -hh)])
	draw_polyline(pts, col, width)

## 精简头顶微血/内条（对齐原版战场观感：不堆叠大段重叠属性文字，详细属性看右下角状态卡）
func _draw_hud(u: Dictionary, p: Vector2, sprite_h: float, alpha: float = 1.0) -> void:
	var bar_w := 44.0
	var bar_p := p + Vector2(-bar_w / 2.0, -sprite_h - 14.0)
	var is_ally := String(u.get("team", "")) == "ally"
	# 生命条
	draw_rect(Rect2(bar_p - Vector2(1, 1), Vector2(bar_w + 2, 10)), Color(0.05, 0.06, 0.08, 0.85 * alpha))
	var hp_ratio := clampf(float(u.hp) / float(maxi(1, int(u.max_hp))), 0.0, 1.0)
	var hp_col := Color(0.30, 0.82, 0.44, 0.95 * alpha) if is_ally else Color(0.90, 0.28, 0.26, 0.95 * alpha)
	if hp_ratio > 0.0:
		draw_rect(Rect2(bar_p, Vector2(bar_w * hp_ratio, 4.5)), hp_col)
	# 内力条
	var mp_ratio := clampf(float(u.mp) / float(maxi(1, int(u.mp_max))), 0.0, 1.0)
	if mp_ratio > 0.0:
		draw_rect(Rect2(bar_p + Vector2(0, 5.0), Vector2(bar_w * mp_ratio, 3.0)), Color(0.45, 0.62, 0.96, 0.92 * alpha))

func _draw_fx() -> void:
	var font := UITheme.load_font()
	if not _combo_link_fx.is_empty() and DisplayServer.get_name() != "headless":
		var cl_t: float = float(_combo_link_fx.get("t", 0.0))
		var cl_dur: float = maxf(0.05, float(_combo_link_fx.get("dur", COMBO_ANNOUNCE_DUR)))
		var cl_p: float = clampf(cl_t / cl_dur, 0.0, 1.0)
		var cl_fade: float = minf(clampf(cl_t / 0.12, 0.0, 1.0), clampf((cl_dur - cl_t) / 0.18, 0.0, 1.0))
		var a_cell: Vector2i = _combo_link_fx.get("actor_cell", Vector2i.ZERO)
		var p_cell: Vector2i = _combo_link_fx.get("partner_cell", Vector2i.ZERO)
		var a_foot: Vector2 = cell_world(a_cell) - Vector2(0.0, _cell_height_b(a_cell) * BS)
		var p_foot: Vector2 = cell_world(p_cell) - Vector2(0.0, _cell_height_b(p_cell) * BS)
		_draw_iso_ring(a_foot, lerpf(24.0, 32.0, 0.5 + 0.5 * sin(cl_t * 14.0)), Color(1.0, 0.86, 0.30, 0.90 * cl_fade), 2.8, 0.16 * cl_fade)
		_draw_iso_ring(p_foot, lerpf(24.0, 32.0, 0.5 + 0.5 * cos(cl_t * 14.0)), Color(0.36, 0.94, 0.86, 0.90 * cl_fade), 2.8, 0.16 * cl_fade)
		var a_pos: Vector2 = cell_world(a_cell) - Vector2(0.0, 18.0)
		var p_pos: Vector2 = cell_world(p_cell) - Vector2(0.0, 18.0)
		var arc_pts := PackedVector2Array()
		var segs: int = 24
		var arch_h: float = clampf(a_pos.distance_to(p_pos) * 0.24, 24.0, 72.0)
		for si: int in range(segs + 1):
			var st: float = float(si) / float(segs)
			var base_pt: Vector2 = a_pos.lerp(p_pos, st)
			var lift: float = 4.0 * st * (1.0 - st) * arch_h
			arc_pts.append(base_pt - Vector2(0.0, lift))
		draw_polyline(arc_pts, Color(0.36, 0.94, 0.86, 0.55 * cl_fade), 6.0)
		draw_polyline(arc_pts, Color(1.0, 0.90, 0.42, 0.95 * cl_fade), 2.4)
		var orb_t: float = 0.5 - 0.5 * cos(cl_p * PI * 3.0)
		var orb_pt: Vector2 = a_pos.lerp(p_pos, orb_t) - Vector2(0.0, 4.0 * orb_t * (1.0 - orb_t) * arch_h)
		draw_circle(orb_pt, 9.0, Color(0.42, 0.96, 0.90, 0.48 * cl_fade))
		draw_circle(orb_pt, 4.5, Color(1.0, 0.96, 0.72, 0.98 * cl_fade))
	var active_fx: Array = []
	for fx in _fx:
		if not bool(fx.get("done", false)):
			active_fx.append(fx)
	active_fx.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca: Vector2i = a.get("cell", Vector2i.ZERO)
		var cb: Vector2i = b.get("cell", Vector2i.ZERO)
		var sa: int = ca.x + ca.y
		var sb: int = cb.x + cb.y
		if sa != sb:
			return sa < sb
		return ca.x < cb.x)
	for fx in active_fx:
		if float(fx.get("alpha", 0.98)) <= 0.005:
			continue
		var p := cell_world(fx.cell) - Vector2(0.0, _cell_height_b(fx.cell) * BS)
		if not fx.legacy.is_empty():
			_draw_legacy_fx(fx, p)
			continue
		var frames: Array = fx.frames
		if frames.is_empty() or fx.tex == null:
			continue
		var count: int = maxi(1, int(fx.count))
		var dt := float(fx.get("frame_dt", _fx_frame_dt()))
		if dt <= 0.0:
			dt = FALLBACK_FX_DT
		var frame_idx := clampi(int(fx.t / dt), 0, count - 1)
		var f: Dictionary = frames[frame_idx % frames.size()]
		var rect := Rect2(f.x, f.y, f.w, f.h)
		var scale := BS
		var dest := Rect2(p - Vector2(f.dx, f.dy) * scale, Vector2(f.w, f.h) * scale)
		var fx_alpha: float = float(fx.get("alpha", 0.98))
		draw_texture_rect_region(fx.tex, dest, rect, Color(1, 1, 1, fx_alpha), false)
	_draw_popup_readouts(font)
	_draw_hover_damage_preview(font)

# 以目标立绘旁的固定位置展示生命读数。其他信息按目标归并，字形的墨边提供可读性。
func _layout_popup_readouts(font: Font) -> Array[Dictionary]:
	if _readout_font == null:
		_readout_font = FontVariation.new()
		_readout_font.base_font = font
		_readout_font.variation_embolden = 0.55
	font = _readout_font
	var canvas := get_global_transform_with_canvas()
	var viewport_size := _ui_root.size
	var safe := Rect2(Vector2(17, 115), viewport_size - Vector2(34, 148))
	var occupied: Array[Rect2] = []
	for control in [_status_card, _skill_banner, _chain_text, _menu_panel] + _cast_lines:
		if is_instance_valid(control) and control.visible:
			occupied.append(control.get_global_rect().grow(6.0))
	var actor_bounds := {}
	for u in units:
		var cell: Vector2i = u.cell
		if not bool(u.get("alive", false)) and float(u.get("death_t", -1.0)) < 0.0 and not bool(u.get("pending_death", false)):
			continue
		var foot := canvas * (cell_world(cell) - Vector2(0, _cell_height_b(cell) * BS))
		var body := Rect2(foot + Vector2(-27, -108), Vector2(54, 112))
		if _readout_actor_bounds.has(cell):
			var world_bounds: Rect2 = _readout_actor_bounds[cell]
			body = canvas * world_bounds
		body = body.grow(4.0)
		actor_bounds[cell] = body
		occupied.append(body)

	var main: Array[Dictionary] = []
	var secondary := {}
	for pop in _popups:
		if pop.kind == "damage" or (pop.kind == "burst" and String(pop.text).begins_with("-")):
			main.append(pop)
		else:
			if not secondary.has(pop.cell):
				secondary[pop.cell] = []
			secondary[pop.cell].append(pop)
	# 同时受击者先分配空间，所有守方和状态信息随后按格合并。
	main.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("tier", 0)) > int(b.get("tier", 0)))
	var layouts: Array[Dictionary] = []
	var primary_rects := {}
	for pop in main:
		var tier := int(pop.get("tier", 0))
		var fsz := int(pop.size)
		var reserve := 1.16 if tier == ImpactStyle.PEAK else (1.08 if tier == ImpactStyle.HEAVY else 1.0)
		var size := Vector2(font.get_string_size(String(pop.text), HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x * reserve + 10.0,
			font.get_height(fsz) * reserve + 6.0)
		var foot := canvas * (cell_world(pop.cell) - Vector2(0, _cell_height_b(pop.cell) * BS))
		var body: Rect2 = actor_bounds.get(pop.cell, Rect2(foot + Vector2(-24, -85), Vector2(48, 87)))
		var side := _readout_open_side(body, actor_bounds.values())
		var best := _readout_near_unit(size, body, safe, occupied, Rect2(), true, side)
		if not best.has_area():
			continue
		occupied.append(best.grow(3.0))
		primary_rects[pop.cell] = best
		var t := float(pop.t)
		var prog := clampf(t / maxf(0.01, float(pop.dur)), 0.0, 1.0)
		var settle := lerpf(reserve, 1.0, smoothstep(0.0, 0.115 if tier == ImpactStyle.PEAK else 0.08, t))
		layouts.append({"pop": pop, "rect": best, "anchor": body.get_center(), "bounce": settle, "prog": prog, "lines": []})

	for cell in secondary:
		var notes: Array = secondary[cell]
		var lines := _readout_note_lines(notes, font, secondary.size() > 3)
		if lines.is_empty():
			continue
		var width := 0.0
		for line in lines:
			width = maxf(width, float(line.width))
		var size := Vector2(width + 8.0, float(lines.size()) * 23.0 + 4.0)
		var foot := canvas * (cell_world(cell) - Vector2(0, _cell_height_b(cell) * BS))
		var body: Rect2 = actor_bounds.get(cell, Rect2(foot + Vector2(-23, -85), Vector2(46, 87)))
		var primary: Rect2 = primary_rects.get(cell, Rect2())
		var side := _readout_open_side(body, actor_bounds.values())
		var best := _readout_near_unit(size, body, safe, occupied, primary, false, side)
		if not best.has_area():
			continue
		occupied.append(best.grow(3.0))
		layouts.append({"pop": notes[0], "rect": best, "anchor": body.get_center(), "bounce": 1.0, "prog": 0.0, "lines": lines})
	return layouts

func _readout_open_side(body: Rect2, actor_bounds: Array) -> float:
	var pressure := 0.0
	for other in actor_bounds:
		if other == body:
			continue
		var delta: Vector2 = other.get_center() - body.get_center()
		if delta.length() < 175.0:
			pressure += delta.x / (20.0 + delta.length_squared())
	return -1.0 if pressure > 0.0 else 1.0

func _readout_near_unit(size: Vector2, body: Rect2, safe: Rect2, occupied: Array[Rect2], primary: Rect2 = Rect2(), main: bool = false, preferred_side: float = 1.0) -> Rect2:
	var center := body.get_center()
	var candidates: Array[Vector2] = []
	# 次要文字优先就近贴在本击数字边上，但绝不盖过人物、血条或其他读数。
	if primary.has_area():
		candidates.append(Vector2(primary.get_center().x - size.x * 0.5, primary.end.y + 5.0))
		candidates.append(Vector2(primary.get_center().x - size.x * 0.5, primary.position.y - size.y - 5.0))
	# 原版数字靠近人物上方。无遮挡时优先正对本人的血条。
	if main:
		candidates.append(Vector2(center.x - size.x * 0.5, body.position.y - size.y - 6.0))
		for shift in [preferred_side * 25.0, preferred_side * -25.0]:
			candidates.append(Vector2(center.x - size.x * 0.5 + float(shift), body.position.y - size.y - 6.0))
	for side in [preferred_side, -preferred_side]:
		var x := body.end.x + 7.0 if side > 0.0 else body.position.x - size.x - 7.0
		for shift in [-18.0, 0.0, -44.0, 25.0, 48.0]:
			candidates.append(Vector2(x, center.y - size.y * 0.5 + float(shift)))
	candidates.append(Vector2(center.x - size.x * 0.5, body.end.y + 8.0))
	candidates.append(Vector2(center.x - size.x * 0.5, body.position.y - size.y - 8.0))
	# 挤满时仅向附近扩一格，不把数字挪到与另一位角色难以区分的位置。
	for side in [preferred_side, -preferred_side]:
		for step in [0.0, -30.0, 30.0, -58.0, 58.0]:
			candidates.append(center + Vector2(float(side) * (body.size.x * 0.5 + size.x * 0.5 + 27.0), float(step)) - size * 0.5)
	if main:
		# 紧邻阵型仍保留每一击的主数字。先圆周附近，再扩大一个格距。
		for distance in [86.0, 110.0, 138.0, 166.0, 200.0, 240.0]:
			for i in 16:
				var angle := -PI * 0.5 + TAU * float(i) / 16.0
				candidates.append(center + Vector2(cos(angle), sin(angle)) * float(distance) - size * 0.5)
	for pos in candidates:
		var rect := Rect2(pos.clamp(safe.position, (safe.end - size).max(safe.position)), size)
		var blocked := false
		for other in occupied:
			if other.intersects(rect, true):
				blocked = true
				break
		if not blocked:
			return rect
	return Rect2()

func _readout_note_lines(notes: Array, font: Font, crowded: bool = false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var parts: Array[Dictionary] = []
	var width := 0.0
	var latest := {}
	for note in notes:
		latest[String(note.text)] = note
	for note in latest.values():
		var t := float(note.t)
		var prog := clampf(t / maxf(0.01, float(note.dur)), 0.0, 1.0)
		var alpha := 1.0 - smoothstep(0.83, 1.0, prog)
		var text := String(note.text)
		var measured := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		if not parts.is_empty() and width + measured + 10.0 > 196.0:
			result.append({"parts": parts, "width": width})
			parts = []
			width = 0.0
		var gap := 10.0 if not parts.is_empty() else 0.0
		parts.append({"text": text, "color": note.color, "alpha": alpha, "width": measured, "gap": gap})
		width += gap + measured
	if not parts.is_empty():
		result.append({"parts": parts, "width": width})
	# 一处最多两行；详细状态仍由角色面板显示。
	return result.slice(0, 1 if crowded else 2)

func _draw_popup_readouts(font: Font) -> void:
	var inv := get_global_transform_with_canvas().affine_inverse()
	draw_set_transform_matrix(inv)
	var layouts := _layout_popup_readouts(font)
	font = _readout_font
	for item in layouts:
		var pop: Dictionary = item.pop
		var rect: Rect2 = item.rect
		if not item.lines.is_empty():
			for i in item.lines.size():
				var line: Dictionary = item.lines[i]
				var x := rect.get_center().x - float(line.width) * 0.5
				var y := rect.position.y + 2.0 + float(i) * 23.0 + font.get_ascent(18)
				for part in line.parts:
					x += float(part.gap)
					var color: Color = part.color
					color = color.lerp(Color("fff4dd"), 0.40)
					color.a = float(part.alpha)
					draw_string_outline(font, Vector2(x, y), part.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 5, Color("171917", color.a))
					draw_string(font, Vector2(x, y), part.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, color)
					x += float(part.width)
			continue
		var tier := int(pop.get("tier", 0))
		var alpha := 1.0 - smoothstep(0.80, 1.0, float(item.prog))
		var fsz := roundi(float(pop.size) * float(item.bounce))
		var baseline := rect.get_center().y + (font.get_ascent(fsz) - font.get_descent(fsz)) * 0.5
		var color: Color = pop.color
		color.a = alpha
		var outline := 7 if tier >= ImpactStyle.HEAVY else 5
		var text_pos := Vector2(rect.position.x, baseline)
		if tier >= ImpactStyle.HEAVY:
			# 绝顶数字下的朱墨露锋，轻轻落定，不跟着跳字。
			var left := Vector2(rect.position.x + 5.0, rect.end.y - 5.0)
			var right := Vector2(rect.end.x - 4.0, rect.end.y - 12.0)
			var brush := PackedVector2Array([left - Vector2(3, 5), left + Vector2(11, -8),
				right + Vector2(-16, -9), right + Vector2(3, 1), left + Vector2(20, 3)])
			draw_colored_polygon(brush, Color("513023", 0.90 * alpha))
			draw_line(left + Vector2(3, -1), right, Color("e1b46a", 0.88 * alpha), 2.0 if tier == ImpactStyle.PEAK else 1.0, true)
		draw_string_outline(font, text_pos + Vector2(1, 1), pop.text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fsz, outline, Color("241613", alpha))
		draw_string(font, text_pos, pop.text, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fsz, color)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

## 悬停友伤提示只使用当前选格已能确定的合击/固定保护条件；
## 与 _refresh_attack_preview 的选格一致，不抽签、不写单位状态。
func _friendly_preview_hint(hu: Dictionary, sk: Dictionary, lv: int) -> String:
	var preview_combo: Dictionary = {}
	if not sk.is_empty():
		preview_combo = Rules.find_combo_partner(_actor, {"cell": _hover_cell}, units, sk, _event_base())
	var preview_flags: Dictionary = {
		"zddh": _battle_war_id,
		"wgzh": bool(preview_combo.get("is_legend", false)),
		"twhj": bool(preview_combo.get("triggered", false)) and not bool(preview_combo.get("is_legend", false)) \
			and Rules.given_wg(_actor, int(_actor.get("skill_id", 0))),
		"nzqk": _nzqk_mode_cur,
		"skill_level": lv,
	}
	return Rules.friendly_preview(_actor, hu, units, _event_base(), _battle_war_id, preview_flags)

func _draw_hover_damage_preview(font: Font) -> void:
	if _mode != "attack" or _aoe_cells.is_empty() or _actor.is_empty():
		return
	var sk: Dictionary = _actor.get("skill_dict", {})
	var raw_lv: int = int(_actor.get("skill_level", 1))
	var mp: int = int(_actor.get("mp", 0))
	var mp_cost: int = _skill_mp(sk, _actor) if not sk.is_empty() else 0
	if mp < mp_cost:
		return
	var lv: int = Rules.affordable_level_from_lv(raw_lv, mp, mp_cost)
	var power: int = Rules.resolved_skill_power(_actor, sk, lv, _event_base(), {"preview": true, "weather": int(_head.get("天气", -1))}) if not sk.is_empty() else 0
	var difficulty: int = maxi(1, int(_head.get("难度", 1)))
	var my_wx: int = _team_wuxue(_actor)
	var att_team: bool = bool(_actor.get("is_party", String(_actor.get("team", "")) == "ally"))
	for u_v in units:
		var hu: Dictionary = u_v as Dictionary
		if not bool(hu.get("alive", false)):
			continue
		var hc: Vector2i = hu.cell
		if not _aoe_cells.has(hc):
			continue
		if hu.team == _actor.team and not bool(hu.get("tblj", false)):
			# 随机招式保护仍提示风险；不在绘制时抽签或调用伤害链。
			var hint := _friendly_preview_hint(hu, sk, lv)
			if not hint.is_empty():
				var pos := cell_world(hc) - Vector2(0.0, _cell_height_b(hc) * BS + 106.0)
				var clr := Color(1.0, 0.69, 0.28) if hint == "可能误伤" else Color(0.48, 1.0, 0.66)
				draw_rect(Rect2(pos - Vector2(48, 25), Vector2(96, 25)), Color(0.12, 0.08, 0.045, 0.95))
				draw_string(font, pos + Vector2(-48, -6), hint, HORIZONTAL_ALIGNMENT_CENTER, 96.0, 15, clr)
			continue
		var off: int = absi(hc.x - int(_actor.cell.x)) + absi(hc.y - int(_actor.cell.y))
		var res: Dictionary = Rules.hurt_life(_actor.duplicate(true), hu.duplicate(true), {
			"gold": _battle_gold(), "sxtj": _turn_ticks,
			"apply_mastery": int(sk.get("id", 0)) > 0, "mastery_preview": true, "zddh": _battle_war_id,
			"power": power,
			"units": units,
			"skill_dict": sk,
			"ang": 0,
			"dng": 0,
			"my_wuxue": my_wx,
			"enemy_wuxue": _team_wuxue(hu),
			"difficulty": difficulty,
			"offset": off,
			"attacker_in_team": att_team,
			"take_pill": _take_pill,
			"defender_in_team": bool(hu.get("is_party", String(hu.get("team", "")) == "ally")),
			"attacker_in_party": bool(_actor.get("is_party", false)),
			"defender_in_party": bool(hu.get("is_party", false)),
			"enemy_alive": _alive_count(String(hu.get("team", ""))),
			"base": _event_base(),
			"attacker_book_reputation": _book_route_reputation(_actor),
			"defender_book_reputation": _book_route_reputation(hu),
			"allow_crit": false,
			"allow_effects": false,
		})
		var est_dmg: int = int(floorf(float(res.get("hurt", 0.0))))
		var hp_cur: int = int(hu.get("hp", 0))
		var hp_mx: int = maxi(1, int(hu.get("max_hp", 1)))
		var pill_pos: Vector2 = cell_world(hc) - Vector2(0.0, _cell_height_b(hc) * BS + 106.0)
		var pill_w: float = 136.0
		var pill_h: float = 38.0
		var pill_rect := Rect2(pill_pos.x - pill_w * 0.5, pill_pos.y - pill_h, pill_w, pill_h)
		draw_rect(Rect2(pill_rect.position + Vector2(2, 2), pill_rect.size), Color(0, 0, 0, 0.55))
		draw_rect(pill_rect, Color(0.075, 0.135, 0.145, 0.94))
		draw_rect(pill_rect, Color(0.95, 0.78, 0.34, 0.92), false, 1.5)
		var hp_line: String = "%d / %d" % [hp_cur, hp_mx]
		var dmg_line: String = "预计 -%d%s" % [est_dmg, " 击倒!" if est_dmg >= hp_cur else ""]
		draw_string(font, Vector2(pill_rect.position.x, pill_rect.position.y + 15.0), hp_line, HORIZONTAL_ALIGNMENT_CENTER, pill_w, 12, Color(0.86, 0.94, 0.92))
		draw_string(font, Vector2(pill_rect.position.x, pill_rect.position.y + 32.0), dmg_line, HORIZONTAL_ALIGNMENT_CENTER, pill_w, 13, Color(1.0, 0.80, 0.34))

## 旧重绘 sheet 回退（4 帧 256 横向），eft 不可用时使用。
func _draw_legacy_fx(fx: Dictionary, p: Vector2) -> void:
	var tex := _legacy_sheet(fx.legacy)
	if tex == null:
		return
	var dur := _legacy_duration(fx.legacy) / 1000.0
	var frame := clampi(int(fx.t / dur * 4), 0, 3)
	var fs := 256.0
	var rect := Rect2(frame * fs, 0, fs, fs)
	var dest := Rect2(p - Vector2(fs, fs) / 2.0 * BS, Vector2(fs, fs) * BS)
	draw_texture_rect_region(tex, dest, rect, Color(1, 1, 1, float(fx.get("alpha", 0.9))), false)

func _legacy_duration(kind: String) -> int:
	var manifest := _legacy_manifest()
	for e in manifest.get("effects", []):
		if str(e.get("id", "")) == kind:
			return int(e.get("duration_ms", 480))
	return 480

func _legacy_manifest() -> Dictionary:
	if _fx_cache.has("legacy_manifest"):
		return _fx_cache["legacy_manifest"]
	var m: Dictionary = {}
	var path := AssetLoader.resolve("eft/redraw/manifest.json")
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		m = JSON.parse_string(f.get_as_text())
		f.close()
	_fx_cache["legacy_manifest"] = m if typeof(m) == TYPE_DICTIONARY else {}
	return _fx_cache["legacy_manifest"]

func _legacy_sheet(kind: String) -> Texture2D:
	if _fx_cache.has(kind):
		return _fx_cache[kind]
	var tex: Texture2D = null
	var m := _legacy_manifest()
	for e in m.get("effects", []):
		if str(e.get("id", "")) == kind:
			var tpath := AssetLoader.resolve("eft/redraw/" + str(e.get("file", "")))
			if ResourceLoader.exists(tpath):
				tex = load(tpath)
			break
	_fx_cache[kind] = tex
	return tex

# ---------------- 图集加载 ----------------

static func _load_fight(fight: String) -> Dictionary:
	if fight == "":
		return {"tex": null, "frames": []}
	if _fight_cache.has(fight):
		return _fight_cache[fight]
	var entry: Dictionary = {"tex": null, "frames": [], "scale": 1.0}
	var jpath := AssetLoader.resolve("fight/%s.json" % fight)
	if FileAccess.file_exists(jpath):
		var f := FileAccess.open(jpath, FileAccess.READ)
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if typeof(parsed) == TYPE_DICTIONARY:
			entry.frames = parsed.get("frames", [])
			entry.scale = float(parsed.get("scale", 1.0))
			var tpath := AssetLoader.resolve("fight/%s.png" % fight)
			if ResourceLoader.exists(tpath):
				entry.tex = load(tpath)
	_fight_cache[fight] = entry
	return entry

## 加载并缓存战斗内移动用专属行走图集（严禁对非主角借用 walk000m/f，无专属 walk 直接返回 {}）
static func _load_walk_sheet(u: Dictionary) -> Dictionary:
	var pid: int = int(u.get("person_id", -1))
	if pid < 0:
		var code_s: String = str(u.get("code", "")).strip_edges()
		if code_s.is_valid_int():
			pid = int(code_s)
	var walk_id: String = str(u.get("walk_id", "")).strip_edges()
	if walk_id.begins_with("TODO"):
		walk_id = ""
	var fight_id: String = str(u.get("fight_id", "")).strip_edges()
	if fight_id.begins_with("TODO"):
		fight_id = ""
	var sex: int = int(u.get("sex", 0))

	var ws_list: Array[String] = []
	var ws_v: Variant = u.get("walk_sprites", [])
	if ws_v is Array:
		for s_v in (ws_v as Array):
			var s_str: String = str(s_v).strip_edges()
			if not s_str.is_empty():
				ws_list.append(s_str)

	var cache_key: String = "%d|%s|%s|%d|%s" % [pid, walk_id, fight_id, sex, ",".join(PackedStringArray(ws_list))]
	if _walk_cache.has(cache_key):
		var cached_v: Variant = _walk_cache[cache_key]
		return cached_v as Dictionary if cached_v is Dictionary else {}

	var candidates: Array[String] = []
	var allow_hero_zero: bool = (pid == 0)

	for s_str: String in ws_list:
		if s_str.begins_with("walk000") and not allow_hero_zero:
			continue
		if not (s_str in candidates):
			candidates.append(s_str)

	if walk_id.is_valid_int():
		var wid_num: int = int(walk_id)
		if wid_num == 0:
			if allow_hero_zero:
				var zero_stem: String = "walk000f" if sex == 1 else "walk000m"
				if not (zero_stem in candidates):
					candidates.append(zero_stem)
				if not ("walk000m" in candidates):
					candidates.append("walk000m")
		elif wid_num > 0:
			var wstem: String = "walk%03d" % wid_num
			if not (wstem in candidates):
				candidates.append(wstem)
	elif not walk_id.is_empty():
		if not (walk_id.begins_with("walk000") and not allow_hero_zero):
			if not (walk_id in candidates):
				candidates.append(walk_id)

	for id_raw: String in [fight_id, str(pid) if pid >= 0 else ""]:
		if id_raw.is_valid_int():
			var nid: int = int(id_raw)
			if nid == 0:
				if allow_hero_zero:
					var hero_stem: String = "walk000f" if sex == 1 else "walk000m"
					if not (hero_stem in candidates):
						candidates.append(hero_stem)
					if not ("walk000m" in candidates):
						candidates.append("walk000m")
			elif nid > 0:
				var pstem: String = "walk%03d" % nid
				if not (pstem in candidates):
					candidates.append(pstem)

	var result: Dictionary = {}
	for stem: String in candidates:
		var jpath: String = AssetLoader.resolve("chars/%s.json" % stem)
		var tpath: String = AssetLoader.resolve("chars/%s.png" % stem)
		if not FileAccess.file_exists(jpath) or not ResourceLoader.exists(tpath):
			continue
		var f: FileAccess = FileAccess.open(jpath, FileAccess.READ)
		if f == null:
			continue
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		f.close()
		if not (parsed is Dictionary):
			continue
		var pd: Dictionary = parsed as Dictionary
		var frames_v: Variant = pd.get("frames", [])
		if not (frames_v is Array) or (frames_v as Array).is_empty():
			continue
		var tex: Texture2D = load(tpath) as Texture2D
		if tex == null:
			continue
		result = {
			"tex": tex,
			"dirs": int(pd.get("dirs", 4)),
			"per_dir": int(pd.get("per_dir", 7)),
			"scale": float(pd.get("scale", 1.0)),
			"frames": frames_v,
		}
		break
	_walk_cache[cache_key] = result
	return result

func _load_head(head_id: String) -> Texture2D:
	if head_id == "":
		return null
	if _head_cache.has(head_id):
		return _head_cache[head_id]
	var tex := AssetLoader.load_first(PackedStringArray(["portraits/head/%s.png" % head_id]))
	_head_cache[head_id] = tex
	return tex

# ---------------- UI：ATB 时序条 / 行动菜单 / 结算 ----------------

func _build_ui() -> void:
	var ui := CanvasLayer.new()
	# 叠加在 Explore 上时要比 Explore.UILayer(10) 高，否则界面被探索层 HUD 遮挡。
	ui.layer = 50 if _embedded else 10
	add_child(ui)

	var sw_theme: Theme = UITheme.make_sw_theme()
	var font: Font = UITheme.load_font()
	_ui_root = Control.new()
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.theme = sw_theme
	ui.add_child(_ui_root)
	MobileUI.protect_edges(_ui_root)

	var head := Label.new()
	head.name = "Head"
	head.set_anchors_preset(Control.PRESET_TOP_WIDE)
	head.offset_left = 24.0
	head.offset_right = -24.0
	head.offset_top = 14.0
	head.offset_bottom = 40.0
	head.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	head.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.88))
	head.add_theme_constant_override("shadow_offset_x", 1)
	head.add_theme_constant_override("shadow_offset_y", 1)
	head.add_theme_font_override("font", font)
	head.text = _head_text()
	_ui_root.add_child(head)
	_head_label = head

	# 无框宋体题字随实际施招人出现，金色起势后接续真实加持。
	_skill_banner = PanelContainer.new()
	_skill_banner.add_theme_stylebox_override("panel", _cast_style())
	_skill_banner.visible = false
	_skill_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_skill_banner)
	_skill_banner.draw.connect(_draw_cast_glint.bind(_skill_banner))
	var banner_vbox := VBoxContainer.new()
	banner_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_vbox.add_theme_constant_override("separation", 2)
	_skill_banner.add_child(banner_vbox)
	_cast_header = _cast_label(font, Color("ddd4bc"), 18)
	_cast_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	banner_vbox.add_child(_cast_header)
	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_theme_constant_override("separation", 22)
	banner_vbox.add_child(title_row)
	_skill_banner_title = _cast_label(font, Color("f9e7b1"), 32)
	_skill_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title_row.add_child(_skill_banner_title)
	_skill_banner_sub = _cast_label(font, Color("ffe7c3"), 21)
	_skill_banner_sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_skill_banner_sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(_skill_banner_sub)
	_cast_backplate = Panel.new()
	_cast_backplate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cast_backplate.add_theme_stylebox_override("panel", _cast_style())
	_cast_backplate.hide()
	_ui_root.add_child(_cast_backplate)
	_ui_root.move_child(_cast_backplate, _skill_banner.get_index())
	_cast_backplate.draw.connect(_draw_solo_cast_frame.bind(_cast_backplate))
	_skill_banner_sub.draw.connect(_draw_solo_chain_seal.bind(_skill_banner_sub))
	
	for col in [Color("fff4df"), Color("ffe09b"), Color("ffdf78"), Color("fff8e9")]:
		var line := _cast_label(font, col, 21)
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.clip_text = false
		line.visible = false
		_cast_lines.append(line)
		_ui_root.add_child(line)

	# 右上角悬浮无框原版时序轴
	_time_bar = TimeBarControl.new()
	_time_bar.owner_scene = self
	_time_bar.anchor_left = 1.0
	_time_bar.anchor_right = 1.0
	_time_bar.anchor_top = 0.0
	_time_bar.anchor_bottom = 0.0
	_time_bar.offset_left = -760.0
	_time_bar.offset_right = -18.0
	_time_bar.offset_top = 8.0
	_time_bar.offset_bottom = 148.0
	_time_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_time_bar)

	_chain_text = Label.new()
	_chain_text.name = "ChainCaption"
	_chain_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chain_text.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_chain_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chain_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_chain_text.add_theme_font_override("font", font)
	_chain_text.add_theme_font_size_override("font_size", 28)
	_chain_text.add_theme_color_override("font_color", Color("f3d9a7"))
	_chain_text.add_theme_color_override("font_outline_color", Color("15180f"))
	_chain_text.add_theme_constant_override("outline_size", 6)
	_chain_text.add_theme_color_override("font_shadow_color", Color(0.0,0.0,0.0,0.8))
	_chain_text.add_theme_constant_override("shadow_offset_y", 3)
	_chain_text.visible = false
	_ui_root.add_child(_chain_text)

	# 右下角现代角色状态卡（356×492，含二级属性、血药/如林、天赋徽记、状态文字与天赋详情按钮）
	_status_card = UnitStatusCard.new()
	_status_card.owner_scene = self
	_status_card.anchor_left = 1.0
	_status_card.anchor_right = 1.0
	_status_card.anchor_top = 1.0
	_status_card.anchor_bottom = 1.0
	_status_card.offset_left = -372.0
	_status_card.offset_right = -16.0
	_status_card.offset_top = -508.0
	_status_card.offset_bottom = -16.0
	_status_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_status_card.gui_input.connect(_on_status_card_gui_input)
	_ui_root.add_child(_status_card)

	_talent_inspect_btn = Button.new()
	_talent_inspect_btn.text = "天赋详情 (右键角色)"
	_talent_inspect_btn.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_talent_inspect_btn.offset_left = 14.0
	_talent_inspect_btn.offset_right = -14.0
	_talent_inspect_btn.offset_top = -38.0
	_talent_inspect_btn.offset_bottom = -10.0
	_talent_inspect_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(_talent_inspect_btn, "celadon", 10, 4)
	_talent_inspect_btn.pressed.connect(func() -> void:
		var u: Dictionary = _inspected_unit()
		if not u.is_empty():
			_open_talent_popup_for_unit(u))
	_status_card.add_child(_talent_inspect_btn)

	var status := Label.new()
	status.name = "Status"
	status.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	status.offset_left = 24.0
	status.offset_right = -388.0
	status.offset_top = -34.0
	status.offset_bottom = -10.0
	status.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
	status.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.90))
	status.add_theme_constant_override("shadow_offset_x", 1)
	status.add_theme_constant_override("shadow_offset_y", 1)
	status.add_theme_font_override("font", font)
	_ui_root.add_child(status)
	_status_label = status

	# 底部居中偏左宋瓷横排行动栏（支持键盘快捷键 M/A/Y/T/P/J/F/E/V/R/D/W/X/O）
	_menu_panel = PanelContainer.new()
	_menu_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_menu_panel.anchor_left = 0.5
	_menu_panel.anchor_right = 0.5
	_menu_panel.offset_left = -540.0
	_menu_panel.offset_right = 460.0
	_menu_panel.offset_top = -96.0
	_menu_panel.offset_bottom = -42.0
	_menu_panel.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.94), Color(0.769, 0.604, 0.322, 0.65), 1, 14, 7))
	_menu_panel.visible = false
	_ui_root.add_child(_menu_panel)
	var menu_hbox: Container
	if MobileUI.active:
		# 两排各七个，右边留给人物卡。自动战斗已有独立的顶部按钮。
		_menu_panel.anchor_left = 0.0
		_menu_panel.anchor_right = 1.0
		_menu_panel.offset_left = 22
		_menu_panel.offset_right = -MobileUI.size_for(486, 446)
		_menu_panel.offset_top = -200
		_menu_panel.offset_bottom = -48
		var grid := GridContainer.new()
		grid.columns = 7
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 8)
		menu_hbox = grid
	else:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 3)
		menu_hbox = row
	_menu_panel.add_child(menu_hbox)
	_move_btn = _make_dock_button(menu_hbox, "移动[M]", _do_move)
	_attack_btn = _make_dock_button(menu_hbox, "攻击[A]", _start_attack_mode)
	_make_dock_button(menu_hbox, "运功[Y]", _open_yungong_menu)
	_make_dock_button(menu_hbox, "战术[T]", _open_tactics_menu)
	_poison_btn = _make_dock_button(menu_hbox, "用毒[P]", _open_poison_mode)
	_decpoison_btn = _make_dock_button(menu_hbox, "解毒[J]", _open_dec_poison_mode)
	_doctor_btn = _make_dock_button(menu_hbox, "医疗[F]", _open_doctor_mode)
	_item_btn = _make_dock_button(menu_hbox, "物品[E]", _open_item_menu)
	_view_btn = _make_dock_button(menu_hbox, "查看[V]", _do_view)
	_tgrts_btn = _make_dock_button(menu_hbox, "特色[Q]", _do_tgrts)
	_make_dock_button(menu_hbox, "休息[R]", _do_rest)
	_make_dock_button(menu_hbox, "防御[D]", _do_defend)
	_make_dock_button(menu_hbox, "等待[W]", _do_wait)
	_retreat_btn = _make_dock_button(menu_hbox, "撤退[X]", _do_retreat)
	_retreat_btn.disabled = not SpecialRules.can_retreat_in_war(_battle_war_id)
	_menu_auto_btn = _make_dock_button(menu_hbox, "自动[O]", _toggle_global_auto)

	# 顶部左侧悬浮「自动战斗」总开关按钮 + 演出倍速轻巧切换按钮
	_auto_toggle_btn = Button.new()
	_auto_toggle_btn.text = "自动战斗：关 [O]"
	_auto_toggle_btn.position = Vector2(24, 52)
	_auto_toggle_btn.custom_minimum_size = Vector2(156, 36)
	_auto_toggle_btn.focus_mode = Control.FOCUS_NONE
	_auto_toggle_btn.add_theme_font_size_override("font_size", 14)
	_auto_toggle_btn.pressed.connect(_toggle_global_auto)
	_ui_root.add_child(_auto_toggle_btn)
	_refresh_auto_buttons()

	_speed_toggle_btn = Button.new()
	_speed_toggle_btn.position = Vector2(190, 52)
	_speed_toggle_btn.custom_minimum_size = Vector2(104, 36)
	_speed_toggle_btn.focus_mode = Control.FOCUS_NONE
	_speed_toggle_btn.add_theme_font_size_override("font_size", 14)
	_speed_toggle_btn.pressed.connect(_toggle_anim_speed)
	_ui_root.add_child(_speed_toggle_btn)
	_refresh_speed_button()

	_cast_report_button = Button.new()
	_cast_report_button.text = "招式战报"
	_cast_report_button.position = Vector2(304, 52)
	_cast_report_button.custom_minimum_size = Vector2(104, 36)
	_cast_report_button.add_theme_font_size_override("font_size", 14)
	_cast_report_button.focus_mode = Control.FOCUS_NONE
	_cast_report_button.disabled = true
	_ui_root.add_child(_cast_report_button)
	_cast_report = AcceptDialog.new()
	_cast_report.title = "招式战报"
	_cast_report.ok_button_text = "关闭"
	_cast_report.transient = true
	_cast_report.exclusive = true
	var report_theme := sw_theme.duplicate() as Theme
	var window_edge := ThemeDB.get_default_theme().get_stylebox("embedded_border", "Window").duplicate() as StyleBoxFlat
	window_edge.bg_color = Color("182622")
	window_edge.border_color = UITheme.SW_BRASS_LIGHT
	window_edge.set_border_width_all(1)
	window_edge.set_corner_radius_all(3)
	report_theme.set_stylebox("embedded_border", "Window", window_edge)
	report_theme.set_stylebox("embedded_unfocused_border", "Window", window_edge)
	report_theme.set_color("title_color", "Window", Color("f3e4be"))
	report_theme.set_font("title_font", "Window", font)
	report_theme.set_font_size("title_font_size", "Window", 22)
	var dialog_surface := StyleBoxFlat.new()
	dialog_surface.bg_color = Color("182622")
	dialog_surface.content_margin_left = 10
	dialog_surface.content_margin_right = 10
	dialog_surface.content_margin_top = 10
	dialog_surface.content_margin_bottom = 10
	report_theme.set_stylebox("panel", "AcceptDialog", dialog_surface)
	_cast_report.theme = report_theme
	_cast_report_body = RichTextLabel.new()
	_cast_report_body.custom_minimum_size = Vector2(560, 360)
	_cast_report_body.add_theme_font_override("normal_font", font)
	_cast_report_body.add_theme_font_size_override("normal_font_size", 22)
	_cast_report_body.add_theme_color_override("default_color", Color("f4ead1"))
	var report_paper := StyleBoxFlat.new()
	report_paper.bg_color = Color("17231f")
	report_paper.border_color = Color("92754d")
	report_paper.set_border_width_all(1)
	report_paper.content_margin_left = 16
	report_paper.content_margin_right = 16
	report_paper.content_margin_top = 12
	report_paper.content_margin_bottom = 12
	_cast_report_body.add_theme_stylebox_override("normal", report_paper)
	_cast_report.add_child(_cast_report_body)
	add_child(_cast_report)
	_cast_report_button.pressed.connect(func() -> void:
		_refresh_cast_report()
		_cast_report.popup_centered(Vector2i(860, 560) if MobileUI.active else Vector2i(640, 440)))

	# 顶部中左肉鸽天候与生效词条徽标栏（紧邻招式战报按钮右侧，绝不遮挡时序轴、选人面板或爆幕）
	_rogue_hud_row = HFlowContainer.new()
	_rogue_hud_row.name = "BattleRogueHud"
	_rogue_hud_row.position = Vector2(418, 54)
	_rogue_hud_row.custom_minimum_size = Vector2(398, 0)
	_rogue_hud_row.add_theme_constant_override("h_separation", 6)
	_rogue_hud_row.add_theme_constant_override("v_separation", 4)
	_rogue_hud_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_rogue_hud_row)
	_refresh_rogue_battle_hud(font)

	# 左上方古铜暗墨特殊战斗条件提示条（若当前战斗有特殊规则）
	var sp_banner: Dictionary = SpecialRules.special_banner_for(_battle_war_id)
	var prep_y: float = 56.0
	if not sp_banner.is_empty():
		_special_banner_panel = PanelContainer.new()
		_special_banner_panel.position = Vector2(24, 96)
		_special_banner_panel.custom_minimum_size = Vector2(316, 0)
		_special_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sp_sb := StyleBoxFlat.new()
		sp_sb.bg_color = Color(0.055, 0.085, 0.095, 0.90)
		sp_sb.border_color = UITheme.SW_BRASS
		sp_sb.set_border_width_all(1)
		sp_sb.set_corner_radius_all(6)
		sp_sb.content_margin_left = 12
		sp_sb.content_margin_right = 12
		sp_sb.content_margin_top = 8
		sp_sb.content_margin_bottom = 8
		sp_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
		sp_sb.shadow_offset = Vector2(0, 3)
		sp_sb.shadow_size = 6
		_special_banner_panel.add_theme_stylebox_override("panel", sp_sb)
		_ui_root.add_child(_special_banner_panel)
		var sp_vbox := VBoxContainer.new()
		sp_vbox.add_theme_constant_override("separation", 3)
		sp_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_special_banner_panel.add_child(sp_vbox)
		var sp_t_lbl := Label.new()
		sp_t_lbl.text = "❖ " + String(sp_banner.get("title", "特殊战局"))
		sp_t_lbl.add_theme_font_size_override("font_size", 14)
		sp_t_lbl.add_theme_color_override("font_color", UITheme.SW_BRASS_LIGHT)
		sp_t_lbl.add_theme_font_override("font", font)
		sp_vbox.add_child(sp_t_lbl)
		var sp_desc_txt: String = String(sp_banner.get("desc", "")).strip_edges()
		if not sp_desc_txt.is_empty():
			var sp_d_lbl := Label.new()
			sp_d_lbl.text = sp_desc_txt
			sp_d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			sp_d_lbl.custom_minimum_size = Vector2(300, 0)
			sp_d_lbl.add_theme_font_size_override("font_size", 12)
			sp_d_lbl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
			sp_d_lbl.add_theme_font_override("font", font)
			sp_vbox.add_child(sp_d_lbl)
		prep_y = 178.0

	# 战前准备 / 选人出战面板（宋瓷天青月白左侧卡片）
	_prep_panel = PanelContainer.new()
	_prep_panel.position = Vector2(20, prep_y)
	_prep_panel.custom_minimum_size = Vector2(376, 0)
	_prep_panel.size = Vector2(376, 510)
	_prep_panel.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.72), 2, 16, 14, 18, 6))
	_prep_panel.visible = false
	_ui_root.add_child(_prep_panel)
	var prep_vbox := VBoxContainer.new()
	prep_vbox.add_theme_constant_override("separation", 8)
	_prep_panel.add_child(prep_vbox)
	var prep_title := Label.new()
	var t_name := _head_text()
	prep_title.text = "战前准备 · %s" % (t_name if not t_name.is_empty() else "布阵出战")
	prep_title.add_theme_font_size_override("font_size", 20)
	prep_title.add_theme_color_override("font_color", UITheme.SW_INK)
	prep_title.add_theme_font_override("font", font)
	prep_vbox.add_child(prep_title)
	var prep_rule_hint := Label.new()
	prep_rule_hint.text = "仅在可自由调度多队员时开启战前准备"
	prep_rule_hint.add_theme_font_size_override("font_size", 12)
	prep_rule_hint.add_theme_color_override("font_color", UITheme.SW_INK_MUTED)
	prep_rule_hint.add_theme_font_override("font", font)
	prep_vbox.add_child(prep_rule_hint)
	_prep_count_label = Label.new()
	_prep_count_label.add_theme_font_size_override("font_size", 14)
	_prep_count_label.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	_prep_count_label.add_theme_font_override("font", font)
	prep_vbox.add_child(_prep_count_label)
	var prep_scroll := ScrollContainer.new()
	prep_scroll.custom_minimum_size = Vector2(340, 310)
	prep_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	prep_vbox.add_child(prep_scroll)
	_prep_roster_box = VBoxContainer.new()
	_prep_roster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prep_roster_box.add_theme_constant_override("separation", 6)
	prep_scroll.add_child(_prep_roster_box)
	var prep_btns := HBoxContainer.new()
	prep_btns.add_theme_constant_override("separation", 8)
	prep_vbox.add_child(prep_btns)
	var start_btn := Button.new()
	start_btn.text = "开始战斗 (Enter)"
	start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	start_btn.custom_minimum_size = Vector2(0, 40)
	start_btn.add_theme_font_size_override("font_size", 16)
	UITheme.style_sw_button(start_btn, "ink", 14, 8)
	start_btn.pressed.connect(_confirm_prep)
	prep_btns.add_child(start_btn)
	_prep_start_btn = start_btn
	var all_btn := Button.new()
	all_btn.text = "全选"
	all_btn.custom_minimum_size = Vector2(66, 40)
	all_btn.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(all_btn, "celadon", 10, 8)
	all_btn.pressed.connect(_select_all_prep)
	prep_btns.add_child(all_btn)
	var reset_btn := Button.new()
	reset_btn.text = "清空"
	reset_btn.custom_minimum_size = Vector2(66, 40)
	reset_btn.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(reset_btn, "normal", 10, 8)
	reset_btn.pressed.connect(_reset_prep_default)
	prep_btns.add_child(reset_btn)

	# 招式切换面板（攻击模式下多武功时显示在左下角）
	_skill_panel = PanelContainer.new()
	_skill_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_skill_panel.offset_left = 24.0
	_skill_panel.offset_right = 316.0
	_skill_panel.offset_top = -310.0
	_skill_panel.offset_bottom = -56.0
	_skill_panel.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.68), 1, 12, 10, 14, 4))
	_skill_panel.visible = false
	_ui_root.add_child(_skill_panel)
	var skill_scroll := ScrollContainer.new()
	skill_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_skill_panel.add_child(skill_scroll)
	_skill_list = VBoxContainer.new()
	_skill_list.add_theme_constant_override("separation", 5)
	_skill_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skill_scroll.add_child(_skill_list)

	# 物品面板（左下）
	_item_panel = PanelContainer.new()
	_item_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_item_panel.offset_left = 24.0
	_item_panel.offset_right = 304.0
	_item_panel.offset_top = -280.0
	_item_panel.offset_bottom = -42.0
	_item_panel.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.68), 1, 12, 10, 14, 4))
	_item_panel.visible = false
	_ui_root.add_child(_item_panel)
	var item_scroll := ScrollContainer.new()
	item_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_item_panel.add_child(item_scroll)
	_item_list = VBoxContainer.new()
	_item_list.add_theme_constant_override("separation", 5)
	_item_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_scroll.add_child(_item_list)

	# 战术面板（War_TacticsMenu：蓄力 / 防御 / 等待 / 集中）
	_tactics_panel = PanelContainer.new()
	_tactics_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_tactics_panel.offset_left = 24.0
	_tactics_panel.offset_right = 304.0
	_tactics_panel.offset_top = -330.0
	_tactics_panel.offset_bottom = -42.0
	_tactics_panel.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.68), 1, 12, 10, 14, 4))
	_tactics_panel.visible = false
	_ui_root.add_child(_tactics_panel)
	_tactics_list = VBoxContainer.new()
	_tactics_list.add_theme_constant_override("separation", 5)
	_tactics_panel.add_child(_tactics_list)
	var tac_tip := Label.new()
	tac_tip.text = "战术指令"
	tac_tip.add_theme_font_size_override("font_size", 13)
	tac_tip.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	_tactics_list.add_child(tac_tip)
	for tac_def in [
		["蓄力[G] · 下回合伤害/气攻提升", _do_actup],
		["防御[D] · 减伤并稳守架势", _do_defend],
		["等待[W] · 下回合集气 +400", _do_wait],
		["集中[C] · 集气与暴击判定提升", _do_focus],
		["返回", _close_tactics_menu],
	]:
		var tb := Button.new()
		tb.text = String(tac_def[0])
		tb.custom_minimum_size = Vector2(248, 32)
		tb.add_theme_font_size_override("font_size", 13)
		UITheme.style_sw_button(tb, "celadon" if String(tac_def[0]) == "返回" else "normal", 10, 4)
		tb.pressed.connect(tac_def[1])
		_tactics_list.add_child(tb)

	# 运功面板（War_YunGongMenu：运行/停运内功与轻功）
	_yungong_panel = PanelContainer.new()
	_yungong_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_yungong_panel.offset_left = 24.0
	_yungong_panel.offset_right = 328.0
	_yungong_panel.offset_top = -430.0
	_yungong_panel.offset_bottom = -42.0
	_yungong_panel.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_IVORY_PURE, Color(0.769, 0.604, 0.322, 0.68), 1, 12, 10, 14, 4))
	_yungong_panel.visible = false
	_ui_root.add_child(_yungong_panel)
	_yungong_list = VBoxContainer.new()
	_yungong_list.add_theme_constant_override("separation", 5)
	_yungong_panel.add_child(_yungong_list)

	# 胜利先导金匾横幅（结算卡出现前展示）
	var vic_center := CenterContainer.new()
	vic_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	vic_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(vic_center)
	_victory_banner = PanelContainer.new()
	_victory_banner.visible = false
	_victory_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_victory_banner.custom_minimum_size = Vector2(440, 104)
	_victory_banner.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(UITheme.SW_IVORY.r, UITheme.SW_IVORY.g, UITheme.SW_IVORY.b, 0.96), UITheme.SW_BRASS, 2, 32, 20, 22, 8))
	vic_center.add_child(_victory_banner)
	var vic_vbox := VBoxContainer.new()
	vic_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vic_vbox.add_theme_constant_override("separation", 4)
	_victory_banner.add_child(vic_vbox)
	var vic_lbl := Label.new()
	vic_lbl.text = "战  斗  胜  利"
	vic_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vic_lbl.add_theme_font_size_override("font_size", 32)
	vic_lbl.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	vic_lbl.add_theme_font_override("font", font)
	vic_vbox.add_child(vic_lbl)
	var vic_sub := Label.new()
	vic_sub.text = "刀剑收鞘 · 战局既定"
	vic_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vic_sub.add_theme_font_size_override("font_size", 14)
	vic_sub.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	vic_sub.add_theme_font_override("font", font)
	vic_vbox.add_child(vic_sub)

	# 战后结算（宋瓷天青月白卡片 + 自由属性点预分配与撤销/确认）
	var panel := Control.new()
	panel.name = "Result"
	panel.visible = false
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(panel)
	_result_panel = panel

	var veil := ColorRect.new()
	veil.color = Color(0.055, 0.095, 0.105, 0.68)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(veil)

	var res_center := CenterContainer.new()
	res_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(res_center)

	var res_card := PanelContainer.new()
	res_card.custom_minimum_size = Vector2(580, 0)
	res_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		UITheme.SW_IVORY_PURE, UITheme.SW_BRASS, 2, 28, 22, 20, 8))
	res_center.add_child(res_card)

	var res_vbox := VBoxContainer.new()
	res_vbox.add_theme_constant_override("separation", 12)
	res_card.add_child(res_vbox)

	var title := Label.new()
	title.name = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	title.add_theme_font_override("font", font)
	res_vbox.add_child(title)

	_result_rewards_label = Label.new()
	_result_rewards_label.name = "Rewards"
	_result_rewards_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_rewards_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_rewards_label.custom_minimum_size = Vector2(510, 0)
	_result_rewards_label.add_theme_font_size_override("font_size", 16)
	_result_rewards_label.add_theme_color_override("font_color", UITheme.SW_INK)
	_result_rewards_label.add_theme_font_override("font", font)
	res_vbox.add_child(_result_rewards_label)

	_result_alloc_panel = VBoxContainer.new()
	_result_alloc_panel.name = "AllocPanel"
	_result_alloc_panel.add_theme_constant_override("separation", 8)
	_result_alloc_panel.visible = false
	res_vbox.add_child(_result_alloc_panel)

	var alloc_card := PanelContainer.new()
	alloc_card.add_theme_stylebox_override("panel", UITheme.sw_card_style(
		Color(0.945, 0.962, 0.955, 0.95), Color(0.769, 0.604, 0.322, 0.45), 1, 14, 10, 14, 2))
	_result_alloc_panel.add_child(alloc_card)
	var alloc_inner := VBoxContainer.new()
	alloc_inner.add_theme_constant_override("separation", 6)
	alloc_card.add_child(alloc_inner)

	_result_alloc_label = Label.new()
	_result_alloc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_alloc_label.add_theme_font_size_override("font_size", 15)
	_result_alloc_label.add_theme_color_override("font_color", UITheme.SW_INK)
	_result_alloc_label.add_theme_font_override("font", font)
	alloc_inner.add_child(_result_alloc_label)

	_result_alloc_preview = Label.new()
	_result_alloc_preview.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_alloc_preview.add_theme_font_size_override("font_size", 14)
	_result_alloc_preview.add_theme_color_override("font_color", UITheme.SW_CINNABAR)
	_result_alloc_preview.add_theme_font_override("font", font)
	alloc_inner.add_child(_result_alloc_preview)

	for attr_def in [["攻击力", "攻"], ["防御力", "防"], ["轻功", "轻"]]:
		var akey: String = String(attr_def[0])
		var albl: String = String(attr_def[1])
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 6)
		alloc_inner.add_child(row)
		var lbl_k := Label.new()
		lbl_k.text = "%s：" % albl
		lbl_k.custom_minimum_size = Vector2(44, 0)
		lbl_k.add_theme_font_size_override("font_size", 14)
		lbl_k.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
		row.add_child(lbl_k)
		for step_def in [[-5, "-5"], [-1, "-1"], [1, "+1"], [5, "+5"]]:
			var delta_v: int = int(step_def[0])
			var btn_t: String = String(step_def[1])
			var ab := Button.new()
			ab.text = btn_t
			ab.custom_minimum_size = Vector2(54, 30)
			ab.add_theme_font_size_override("font_size", 13)
			UITheme.style_sw_button(ab, "celadon" if delta_v > 0 else "normal", 8, 4)
			ab.pressed.connect(_on_result_alloc.bind(akey, delta_v))
			row.add_child(ab)
		var ball := Button.new()
		ball.text = "全加"
		ball.custom_minimum_size = Vector2(62, 30)
		ball.add_theme_font_size_override("font_size", 13)
		UITheme.style_sw_button(ball, "normal", 8, 4)
		ball.pressed.connect(_on_result_alloc.bind(akey, 9999))
		row.add_child(ball)

	var alloc_actions := HBoxContainer.new()
	alloc_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	alloc_actions.add_theme_constant_override("separation", 12)
	alloc_inner.add_child(alloc_actions)
	_result_alloc_undo_btn = Button.new()
	_result_alloc_undo_btn.text = "撤销重来"
	_result_alloc_undo_btn.custom_minimum_size = Vector2(120, 34)
	_result_alloc_undo_btn.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(_result_alloc_undo_btn, "normal", 12, 6)
	_result_alloc_undo_btn.pressed.connect(_undo_result_alloc)
	alloc_actions.add_child(_result_alloc_undo_btn)
	_result_alloc_commit_btn = Button.new()
	_result_alloc_commit_btn.text = "确认分配"
	_result_alloc_commit_btn.custom_minimum_size = Vector2(130, 34)
	_result_alloc_commit_btn.add_theme_font_size_override("font_size", 14)
	UITheme.style_sw_button(_result_alloc_commit_btn, "cinnabar", 12, 6)
	_result_alloc_commit_btn.pressed.connect(_commit_result_alloc)
	alloc_actions.add_child(_result_alloc_commit_btn)

	var back_row := HBoxContainer.new()
	back_row.alignment = BoxContainer.ALIGNMENT_CENTER
	res_vbox.add_child(back_row)
	_result_back_btn = Button.new()
	_result_back_btn.text = "返回录像" if _replay_playback else "返回江湖"
	_result_back_btn.custom_minimum_size = Vector2(180, 42)
	_result_back_btn.add_theme_font_size_override("font_size", 16)
	UITheme.style_sw_button(_result_back_btn, "ink", 18, 8)
	_result_back_btn.pressed.connect(_on_back)
	back_row.add_child(_result_back_btn)
	if _replay_playback:
		var rpt_btn := Button.new()
		rpt_btn.text = "再看一遍"
		rpt_btn.custom_minimum_size = Vector2(140, 42)
		rpt_btn.add_theme_font_size_override("font_size", 16)
		UITheme.style_sw_button(rpt_btn, "cinnabar", 16, 8)
		rpt_btn.pressed.connect(func() -> void:
			_replay_restart_requested = true
			_close_battle())
		back_row.add_child(rpt_btn)

	# 2026-12-23：真·战场重演控制栏（仅回放模式显示，偏左避开右侧状态卡）
	_replay_bar = PanelContainer.new()
	_replay_bar.name = "ReplayBar"
	_replay_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_replay_bar.anchor_left = 0.5
	_replay_bar.anchor_right = 0.5
	_replay_bar.offset_left = -560.0
	_replay_bar.offset_right = 360.0
	_replay_bar.offset_top = -92.0
	_replay_bar.offset_bottom = -38.0
	_replay_bar.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
		Color(UITheme.SW_IVORY_PURE.r, UITheme.SW_IVORY_PURE.g, UITheme.SW_IVORY_PURE.b, 0.95), UITheme.SW_BRASS, 2, 16, 7))
	_replay_bar.visible = _replay_playback
	_ui_root.add_child(_replay_bar)
	var rp_row := HBoxContainer.new()
	rp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rp_row.add_theme_constant_override("separation", 8)
	_replay_bar.add_child(rp_row)
	_replay_info_label = Label.new()
	_replay_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_replay_info_label.clip_text = true
	_replay_info_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_replay_info_label.add_theme_font_size_override("font_size", 14)
	_replay_info_label.add_theme_color_override("font_color", UITheme.SW_INK)
	rp_row.add_child(_replay_info_label)
	_replay_pause_btn = Button.new()
	_replay_pause_btn.text = "⏸ 暂停[Space]"
	_replay_pause_btn.focus_mode = Control.FOCUS_NONE
	_replay_pause_btn.custom_minimum_size = Vector2(118, 34)
	_replay_pause_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(_replay_pause_btn, "ink", 10, 5)
	_replay_pause_btn.pressed.connect(_toggle_replay_pause)
	rp_row.add_child(_replay_pause_btn)
	_replay_speed_btns.clear()
	for sp_item in [[1.0, "1×"], [2.0, "2×"], [4.0, "4×"]]:
		var sp_v := float(sp_item[0])
		var sb := Button.new()
		sb.text = String(sp_item[1])
		sb.focus_mode = Control.FOCUS_NONE
		sb.custom_minimum_size = Vector2(46, 34)
		sb.add_theme_font_size_override("font_size", 13)
		UITheme.style_sw_button(sb, "celadon" if is_equal_approx(sp_v, 1.0) else "normal", 8, 5)
		sb.pressed.connect(_set_replay_speed.bind(sp_v))
		rp_row.add_child(sb)
		_replay_speed_btns[sp_v] = sb
	var rp_exit_btn := Button.new()
	rp_exit_btn.text = "退出回放[Esc]"
	rp_exit_btn.focus_mode = Control.FOCUS_NONE
	rp_exit_btn.custom_minimum_size = Vector2(112, 34)
	rp_exit_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_sw_button(rp_exit_btn, "normal", 10, 5)
	rp_exit_btn.pressed.connect(func() -> void:
		_replay_restart_requested = false
		_close_battle())
	rp_row.add_child(rp_exit_btn)
	if _replay_playback:
		if _auto_toggle_btn != null: _auto_toggle_btn.visible = false
		if _speed_toggle_btn != null: _speed_toggle_btn.visible = false
		_refresh_replay_bar()

	# 右键角色 / 天赋详情卷轴弹窗（置于 UI 层最上层）
	_talent_popup = TalentPopupScript.new()
	_ui_root.add_child(_talent_popup)
	_talent_popup.connect("closed", func() -> void: _talent_unit = {})
	if MobileUI.active:
		_menu_auto_btn.hide()
		head.add_theme_font_size_override("font_size", MobileUI.size_for(24, 20))
		_cast_report_body.add_theme_font_size_override("normal_font_size", MobileUI.size_for(26, 22))
		_status_card.pivot_offset = Vector2(356, 492)
		_status_card.scale = Vector2.ONE * (1.25 if MobileUI.phone else 1.14)
		_talent_inspect_btn.text = "天赋详情"
		_talent_inspect_btn.offset_right = -140
		_talent_inspect_btn.offset_top = -52
		_talent_inspect_btn.add_theme_font_size_override("font_size", 20)
		var fold := Button.new()
		fold.text = "收起"
		fold.focus_mode = Control.FOCUS_NONE
		fold.add_theme_font_size_override("font_size", 22)
		UITheme.style_sw_button(fold, "ink", 10, 4)
		fold.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		fold.offset_right = -34
		fold.offset_left = -166
		fold.offset_bottom = -28
		fold.offset_top = -78
		fold.pressed.connect(func():
			_status_card.visible = not _status_card.visible
			fold.text = "收起" if _status_card.visible else "人物状态")
		_ui_root.add_child(fold)
		_status_label.add_theme_font_size_override("font_size", MobileUI.size_for(25, 19))
		_status_label.add_theme_stylebox_override("normal", UITheme.sw_pill_style(Color(0.045, 0.074, 0.08, 0.84), Color.TRANSPARENT, 0, 14, 1))
		_status_label.offset_right = _menu_panel.offset_right
		_status_label.offset_top = -44
		_status_label.offset_bottom = -6
		_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if _special_banner_panel != null:
			_special_banner_panel.position.y = 116
			MobileUI.readable(_special_banner_panel, MobileUI.size_for(22, 18))
		start_btn.text = "开始战斗"
		_prep_panel.position.y = 228 if _special_banner_panel != null else 116
		_prep_panel.custom_minimum_size = Vector2(MobileUI.size_for(520, 460), 0)
		_prep_panel.size = Vector2(MobileUI.size_for(520, 460), 560)
		prep_scroll.custom_minimum_size = Vector2(MobileUI.size_for(480, 420), 340)
		MobileUI.touch_scroll(prep_scroll)
		MobileUI.readable(_prep_panel, MobileUI.size_for(23, 19), MobileUI.size_for(56, 48))
		res_card.custom_minimum_size = Vector2(MobileUI.size_for(860, 740), 0)
		_result_rewards_label.custom_minimum_size = Vector2(MobileUI.size_for(780, 660), 0)
		MobileUI.readable(res_card, MobileUI.size_for(23, 19), MobileUI.size_for(54, 46))
		for ab_node in _result_alloc_panel.find_children("*", "Button", true, false):
			var ab_btn := ab_node as Button
			if ab_btn != null and ab_btn != _result_alloc_undo_btn and ab_btn != _result_alloc_commit_btn:
				ab_btn.custom_minimum_size = Vector2(MobileUI.size_for(86, 74), MobileUI.size_for(52, 44))
		MobileUI.readable(_replay_bar, MobileUI.size_for(21, 18), MobileUI.size_for(52, 44))
		_replay_bar.offset_top = -108.0
		_replay_bar.offset_bottom = -38.0
		var back := Button.new()
		back.text = "返回"
		back.focus_mode = Control.FOCUS_NONE
		UITheme.style_sw_button(back, "normal", 12, 6)
		back.pressed.connect(func(): MobileUI.back(get_viewport()))
		_ui_root.add_child(back)
		var left := 24.0
		for button: Button in [_auto_toggle_btn, _speed_toggle_btn, _cast_report_button, back]:
			button.add_theme_font_size_override("font_size", MobileUI.size_for(23, 19))
			var bw := 190.0 if button == _auto_toggle_btn else (112.0 if button == back else 134.0)
			button.custom_minimum_size = Vector2(bw, 58)
			button.position = Vector2(left, 48)
			left += button.custom_minimum_size.x + 10
		_rogue_hud_row.position = Vector2(left + 8.0, 52)
		_rogue_hud_row.custom_minimum_size.x = clampf(get_viewport_rect().size.x - left - 760.0, 144, 398)
		_rogue_hud_row.size.x = _rogue_hud_row.custom_minimum_size.x
		_refresh_auto_buttons()
		for submenu: PanelContainer in [_tactics_panel, _yungong_panel, _item_panel, _skill_panel]:
			submenu.offset_right = 460
			submenu.offset_top = -684
			submenu.offset_bottom = -212
		_skill_panel.offset_bottom = -MobileUI.size_for(340, 304)
		_touch_stick = preload("res://scripts/ui/touch_stick.gd").new()
		_ui_root.add_child(_touch_stick)
		_touch_stick.offset_top -= 30
		_touch_stick.offset_bottom -= 30
		_touch_stick.hide()
		_touch_confirm = Button.new()
		_touch_confirm.text = "确认"
		_touch_confirm.focus_mode = Control.FOCUS_NONE
		_touch_confirm.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		_touch_confirm.offset_right = _menu_panel.offset_right
		_touch_confirm.offset_left = _touch_confirm.offset_right - 145
		_touch_confirm.offset_top = -154
		_touch_confirm.offset_bottom = -62
		_touch_confirm.add_theme_font_size_override("font_size", MobileUI.size_for(30, 25))
		UITheme.style_sw_button(_touch_confirm, "cinnabar", 14, 7)
		_touch_confirm.modulate.a = 0.85
		_touch_confirm.pressed.connect(pad_key.bind(KEY_ENTER))
		_ui_root.add_child(_touch_confirm)
		_touch_confirm.hide()
		MobileUI.readable(_tactics_list, MobileUI.size_for(23, 19), 56)
		for list: VBoxContainer in [_item_list, _yungong_list, _skill_list]:
			list.child_entered_tree.connect(_touch_list_row)

func pad_grid_active() -> bool:
	if _over or _prep_open or _formation_offer_open or _pre_huanhua_open or (is_instance_valid(_talent_popup) and _talent_popup.visible) or (is_instance_valid(_cast_report) and _cast_report.visible) or is_instance_valid(_dunjia_dialog):
		return false
	return _formation_active or not _nzqk_control.is_empty() or not _counter_control.is_empty() or _mode in ["move", "attack", "view"] or _is_command_mode()

func pad_panel() -> Control:
	if _formation_offer_open or _pre_huanhua_open or (is_instance_valid(_cast_report) and _cast_report.visible) or is_instance_valid(_dunjia_dialog):
		return null
	for panel in [_talent_popup, _result_panel, _prep_panel, _item_panel, _tactics_panel, _yungong_panel, _menu_panel]:
		if is_instance_valid(panel) and panel.is_visible_in_tree():
			return panel
	return null

func pad_key(code: Key) -> void:
	# 直接送到战棋的选格逻辑，不让上一个按钮的键盘焦点消费确认键。
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	_unhandled_input(event)

func pad_button(btn: int) -> bool:
	if _replay_playback:
		if btn == JOY_BUTTON_A:
			pad_key(KEY_SPACE)
		elif btn == JOY_BUTTON_B:
			pad_key(KEY_ESCAPE)
		return true
	if (is_instance_valid(_talent_popup) and _talent_popup.visible) or _over or _formation_offer_open or _pre_huanhua_open or (is_instance_valid(_cast_report) and _cast_report.visible) or is_instance_valid(_dunjia_dialog):
		return false
	if btn == JOY_BUTTON_START:
		if _prep_open:
			_confirm_prep()
		else:
			_toggle_anim_speed()
		return true
	if _prep_open:
		return false
	if btn == JOY_BUTTON_Y:
		_toggle_global_auto()
		return true
	if btn == JOY_BUTTON_B:
		pad_key(KEY_ESCAPE)
		return true
	if pad_grid_active():
		if btn == JOY_BUTTON_A:
			pad_key(KEY_ENTER)
		elif btn in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER] and _skill_panel.visible:
			var options: Array[Button] = []
			var selected := 0
			for b in _skill_list.get_children():
				if b is Button and not b.disabled and not b.is_queued_for_deletion():
					if b.text.begins_with("▶"):
						selected = options.size()
					options.append(b)
			if not options.is_empty():
				var step := 1 if btn == JOY_BUTTON_RIGHT_SHOULDER else -1
				options[posmod(selected + step, options.size())].pressed.emit()
		return true
	if btn == JOY_BUTTON_X and _menu_open:
		pad_key(KEY_A)
		return true
	return false

func _update_touch_grid(delta: float) -> void:
	var show_stick := pad_grid_active() and not Game.controls.pad_active and not _replay_playback
	_touch_stick.visible = show_stick
	_touch_confirm.visible = show_stick
	if not show_stick or _touch_stick.axis.is_zero_approx():
		_touch_dir = -1
		return
	var axis: Vector2 = _touch_stick.axis
	# 将屏幕上的斜向对应到等距棋盘的四条边。
	var next := (1 if axis.y >= 0 else 0) if axis.x >= 0 else (2 if axis.y >= 0 else 3)
	_touch_repeat -= delta
	if next == _touch_dir and _touch_repeat > 0:
		return
	_touch_repeat = 0.16 if next == _touch_dir else 0.36
	_touch_dir = next
	pad_key([KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_LEFT][next])

func _touch_list_row(row: Node) -> void:
	if row is Button or row is Label:
		row.add_theme_font_size_override("font_size", MobileUI.size_for(25, 19))
		if row is Button:
			row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row.custom_minimum_size.y = 56

func _make_dock_button(parent: Container, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(66, 36)
	b.add_theme_font_size_override("font_size", 12)
	if MobileUI.active:
		b.text = text.get_slice("[", 0)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 60
		b.add_theme_font_size_override("font_size", MobileUI.size_for(29, 22))
	UITheme.style_sw_button(b, "normal", 10, 6)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _make_menu_button(parent: VBoxContainer, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(180, 30)
	UITheme.style_sw_button(b, "normal", 10, 5)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _refresh_action_buttons() -> void:
	if _actor.is_empty():
		return
	var st := int(_actor.get("stamina", 0))
	var zyhb_second: bool = _zyhb_state == 2
	if _move_btn != null:
		_move_btn.disabled = _actor_moved or zyhb_second
	if _doctor_btn != null:
		_doctor_btn.disabled = zyhb_second or st < 50 or int(_actor.get("heal", 0)) < 20
	if _decpoison_btn != null:
		_decpoison_btn.disabled = zyhb_second or st < 10 or int(_actor.get("antidote", 0)) < 20
	if _poison_btn != null:
		_poison_btn.disabled = st < 10 or int(_actor.get("poison", 0)) < 20
	if _item_btn != null:
		_item_btn.disabled = zyhb_second
	if _menu_auto_btn != null:
		_menu_auto_btn.disabled = zyhb_second and not _global_auto
	if _auto_toggle_btn != null:
		_auto_toggle_btn.disabled = zyhb_second and not _global_auto
	if _tgrts_btn != null:
		var tcmd: Dictionary = Rules.tgrts_command(_actor, _tgrts_base())
		# 体力、内力和场上目标由各指令独立判断，真心、共赴和慧心不要求体力 21。
		var mode := String(tcmd.get("mode", ""))
		_tgrts_btn.disabled = zyhb_second or mode.is_empty() or not Rules.command_available(_actor, mode, units) or (mode == "chuangong" and not _can_pass_energy(_actor))
	if _view_btn != null:
		_view_btn.disabled = false

func _open_menu() -> void:
	if _replay_playback:
		_menu_open = false
		if _menu_panel != null: _menu_panel.visible = false
		return
	_menu_open = true
	if _move_btn != null:
		_move_btn.disabled = _actor_moved or _zyhb_state == 2
	if _retreat_btn != null:
		_retreat_btn.disabled = not SpecialRules.can_retreat_in_war(_battle_war_id) or not Rules.can_retreat(_actor, _event_base())
	_refresh_action_buttons()
	_refresh_auto_buttons()
	_menu_panel.visible = true
	if DisplayServer.get_name() != "headless":
		if _attack_btn != null and is_instance_valid(_attack_btn) and _attack_btn.is_inside_tree():
			_attack_btn.grab_focus()

func _close_menu() -> void:
	_menu_panel.visible = false

func _refresh_auto_buttons() -> void:
	var disable_auto_btn := _zyhb_state == 2 and not _global_auto
	if _auto_toggle_btn != null:
		_auto_toggle_btn.text = "自动战斗：开 [O]" if _global_auto else "自动战斗：关 [O]"
		if MobileUI.active:
			_auto_toggle_btn.text = "自动战斗：开" if _global_auto else "自动战斗：关"
		_auto_toggle_btn.disabled = disable_auto_btn
		UITheme.style_sw_button(_auto_toggle_btn, "cinnabar" if _global_auto else "normal", 14, 6)
	if _menu_auto_btn != null:
		_menu_auto_btn.text = "自动:开[O]" if _global_auto else "自动[O]"
		_menu_auto_btn.disabled = disable_auto_btn
		UITheme.style_sw_button(_menu_auto_btn, "cinnabar" if _global_auto else "normal", 10, 6)

func _refresh_speed_button() -> void:
	if _speed_toggle_btn == null:
		return
	var is_fast: bool = _anim_speed_mult > 1.25
	_speed_toggle_btn.text = "速度 1.5×" if is_fast else "速度 1×"
	UITheme.style_sw_button(_speed_toggle_btn, "celadon" if is_fast else "normal", 12, 6)

func _refresh_rogue_battle_hud(font: Font = null) -> void:
	if _rogue_hud_row == null:
		return
	for ch in _rogue_hud_row.get_children():
		_rogue_hud_row.remove_child(ch)
		ch.queue_free()
	var base: Dictionary = _event_base()
	var w_id: int = int(_head.get("天气", -1))
	var effects: Array[int] = []
	if RogueSystemScript.is_rogue_mode(base):
		effects = RogueSystemScript.active_effects(base)
	if w_id < 0 and effects.is_empty():
		_rogue_hud_row.visible = false
		return
	_rogue_hud_row.visible = true
	if font == null:
		font = UITheme.load_font()
	if w_id >= 0:
		var wp := PanelContainer.new()
		wp.add_theme_stylebox_override("panel", UITheme.sw_pill_style(
			Color(0.06, 0.11, 0.13, 0.90), UITheme.SW_CELADON, 1, 10, 4))
		wp.tooltip_text = RogueSystemScript.weather_hint(w_id)
		var wl := Label.new()
		wl.text = "天候·%s" % RogueSystemScript.weather_name(w_id)
		wl.add_theme_font_override("font", font)
		wl.add_theme_font_size_override("font_size", 12)
		if MobileUI.active:
			wl.add_theme_font_size_override("font_size", MobileUI.size_for(21, 18))
		wl.add_theme_color_override("font_color", UITheme.SW_IVORY_PURE)
		wp.add_child(wl)
		_rogue_hud_row.add_child(wp)
	for cid in effects:
		var tier: String = String(RogueSystemScript.card_info(cid).get("tier", "normal"))
		var bg := Color(0.18, 0.14, 0.05, 0.92) if tier == "gold" else (Color(0.22, 0.06, 0.06, 0.92) if tier == "curse" else Color(0.07, 0.12, 0.12, 0.92))
		var bd := UITheme.SW_BRASS_LIGHT if tier == "gold" else (UITheme.SW_CINNABAR if tier == "curse" else UITheme.SW_CELADON)
		var tc := Color("f7e4ad") if tier == "gold" else (Color("f8c5bc") if tier == "curse" else UITheme.SW_IVORY_PURE)
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", UITheme.sw_pill_style(bg, bd, 1, 9, 4))
		chip.tooltip_text = RogueSystemScript.card_tooltip(cid)
		var cl := Label.new()
		cl.text = RogueSystemScript.card_name(cid)
		cl.add_theme_font_override("font", font)
		cl.add_theme_font_size_override("font_size", 12)
		if MobileUI.active:
			cl.add_theme_font_size_override("font_size", MobileUI.size_for(21, 18))
		cl.add_theme_color_override("font_color", tc)
		chip.add_child(cl)
		_rogue_hud_row.add_child(chip)

func _toggle_anim_speed() -> void:
	_anim_speed_mult = 1.0 if _anim_speed_mult > 1.25 else 1.5
	_refresh_speed_button()
	_release_ui_focus()
	if _status_label != null and not _over:
		_status_label.text = "战斗演出节奏已切换为 %s" % ("1.5× 轻快" if _anim_speed_mult > 1.25 else "1× 舒缓")

func _toggle_global_auto() -> void:
	if _over or _replay_playback:
		return
	for u in units:
		if bool(u.get("alive", false)) and int(u.get("pmzt", 0)) > 0:
			return
	if _zyhb_state == 2 and not _global_auto:
		return
	_global_auto = not _global_auto
	_replay_record_event("set_auto", {"value": _global_auto}, true)
	_refresh_auto_buttons()
	_release_ui_focus()
	var can_act_now := (not _prep_open
		and not _formation_offer_open and not _formation_active and not _pre_huanhua_open
		and not is_instance_valid(_dunjia_dialog)
		and _move_anim.is_empty() and _action_lock_t <= 0.0 and _mode != "acting"
		and _counter_control.is_empty() and _nzqk_control.is_empty() and not _aqing_move_pending)
	if _global_auto:
		if can_act_now and not _actor.is_empty() and String(_actor.get("team", "")) == "ally" and _is_ai_controlled(_actor):
			_clear_kfzs_state(_actor)
			_mode = "idle"
			_move_cells.clear()
			_attack_cells.clear()
			_aoe_cells.clear()
			_clear_command_state()
			_clear_anqi_state()
			_menu_open = false
			_close_menu()
			_close_skill_menu()
			_close_item_menu()
			_close_tactics_menu()
			_close_yungong_menu()
			_enemy_delay = AI_ACT_DELAY
			if _status_label != null:
				_status_label.text = "已开启自动战斗，%s 即将自动行动…" % String(_actor.get("name", ""))
		elif _status_label != null:
			_status_label.text = "已开启自动战斗，当前动作结束后自动接管"
	else:
		if can_act_now and not _actor.is_empty() and String(_actor.get("team", "")) == "ally" and not _is_ai_controlled(_actor):
			_clear_kfzs_state(_actor)
			_enemy_delay = 0.0
			_mode = "idle"
			_move_cells.clear()
			_attack_cells.clear()
			_aoe_cells.clear()
			_clear_command_state()
			_clear_anqi_state()
			_close_skill_menu()
			_close_item_menu()
			_close_tactics_menu()
			_close_yungong_menu()
			_open_menu()
			if _status_label != null:
				if _zyhb_state == 2:
					_status_label.text = "已关闭自动战斗，已切回 %s 左右互搏·再动手动操作" % String(_actor.get("name", ""))
				else:
					_status_label.text = "已关闭自动战斗，已切回 %s 手动操作" % String(_actor.get("name", ""))
		elif not _move_anim.is_empty() and is_same(_move_anim.get("unit", {}), _actor) and String(_actor.get("team", "")) == "ally" and not _is_ai_controlled(_actor):
			if _status_label != null:
				_status_label.text = "已关闭自动战斗，%s 移动结束后立即切回手动操作" % String(_actor.get("name", ""))
		elif _status_label != null:
			_status_label.text = "已关闭自动战斗，当前动作结束后恢复手动操作（临时助战 NPC 仍由 AI 控制）"

func _pending_alloc_total() -> int:
	var tot: int = 0
	for k in _pending_alloc.keys():
		tot += int(_pending_alloc[k])
	return tot

func _refresh_result_alloc_panel() -> void:
	if _result_alloc_panel == null or _result_alloc_label == null:
		return
	if not _embedded or _outcome != 1 or Game == null or Game.event_ctx == null or not Game.event_ctx.persons.has(0):
		_result_alloc_panel.visible = false
		if _result_back_btn != null:
			_result_back_btn.text = "返回江湖"
		return
	var p0: Dictionary = Game.event_ctx.persons[0]
	var fp_real: int = int(p0.get("自由属性点", 0))
	var pending_tot: int = _pending_alloc_total()
	if fp_real <= 0 and pending_tot <= 0:
		_result_alloc_panel.visible = false
		if _result_back_btn != null:
			_result_back_btn.text = "返回江湖"
		return
	_result_alloc_panel.visible = true
	var fp_rem: int = maxi(0, fp_real - pending_tot)
	_result_alloc_label.text = "主角自由属性点：可用 %d 点（已预分配 %d 点，确认后生效）" % [fp_rem, pending_tot]
	if _result_alloc_preview != null:
		var prev_parts: PackedStringArray = PackedStringArray()
		for pair in [["攻击力", "攻"], ["防御力", "防"], ["轻功", "轻"]]:
			var k: String = String(pair[0])
			var lbl: String = String(pair[1])
			var base_v: int = int(p0.get(k, 0))
			var d_v: int = int(_pending_alloc.get(k, 0))
			if d_v > 0:
				prev_parts.append("%s %d → %d (+%d)" % [lbl, base_v, base_v + d_v, d_v])
			else:
				prev_parts.append("%s %d" % [lbl, base_v])
		_result_alloc_preview.text = "   |   ".join(prev_parts)
	if _result_alloc_undo_btn != null:
		_result_alloc_undo_btn.disabled = (pending_tot <= 0)
	if _result_alloc_commit_btn != null:
		_result_alloc_commit_btn.disabled = (pending_tot <= 0)
	if _result_back_btn != null:
		_result_back_btn.text = "暂不分配继续" if pending_tot > 0 else "返回江湖"

func _on_result_alloc(attr_key: String, delta: int) -> void:
	if Game == null or Game.event_ctx == null or not Game.event_ctx.persons.has(0):
		return
	var p0: Dictionary = Game.event_ctx.persons[0]
	var fp_real: int = int(p0.get("自由属性点", 0))
	var cur_val: int = int(p0.get(attr_key, 0))
	var cur_pend: int = int(_pending_alloc.get(attr_key, 0))
	var rem: int = maxi(0, fp_real - _pending_alloc_total())
	if delta > 0:
		var cap_add: int = maxi(0, Rules.get_attrib_max_limit(p0, attr_key, 0, 0, Game.event_ctx.base) - (cur_val + cur_pend))
		var add_amt: int = mini(mini(delta, rem), cap_add)
		if add_amt > 0:
			_pending_alloc[attr_key] = cur_pend + add_amt
	elif delta < 0:
		var sub_amt: int = mini(-delta, cur_pend)
		if sub_amt > 0:
			_pending_alloc[attr_key] = cur_pend - sub_amt
	_refresh_result_alloc_panel()

func _undo_result_alloc() -> void:
	_pending_alloc = {"攻击力": 0, "防御力": 0, "轻功": 0}
	_refresh_result_alloc_panel()

func _commit_result_alloc() -> void:
	if Game == null or Game.event_ctx == null:
		return
	for attr_key in ["攻击力", "防御力", "轻功"]:
		var amt: int = int(_pending_alloc.get(attr_key, 0))
		if amt > 0:
			Rules.allocate_free_point(Game.event_ctx, 0, attr_key, amt)
	_pending_alloc = {"攻击力": 0, "防御力": 0, "轻功": 0}
	_refresh_result_alloc_panel()

func _on_status_card_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			var u: Dictionary = _inspected_unit()
			if not u.is_empty():
				_open_talent_popup_for_unit(u)

## raw_props 保留战前人物数据供结算使用。血条、详情与特效概率读取同一份场内数值。
func _battle_person_view(u: Dictionary) -> Dictionary:
	var raw: Dictionary = u.get("raw_props", {})
	var view := (u if raw.is_empty() else raw).duplicate()
	view["姓名"] = u.get("name", view.get("姓名", "无名"))
	view["生命"] = int(u.get("hp", 0))
	view["生命最大值"] = int(u.get("max_hp", 1))
	view["内力"] = int(u.get("mp", 0))
	view["内力最大值"] = int(u.get("mp_max", 1))
	view["体力"] = int(u.get("stamina", view.get("体力", 100)))
	return view

func _unit_vitals(u: Dictionary) -> Vector4i:
	return Vector4i(u.hp, u.max_hp, u.mp, u.mp_max)

func _refresh_talent_vitals() -> void:
	var current := _unit_vitals(_talent_unit)
	if current == _talent_vitals:
		return
	_talent_vitals = current
	var view := _battle_person_view(_talent_unit)
	_talent_popup.call("refresh_vitals", view, Rules.calc_secondary_rates(view))

func _open_talent_popup_for_unit(u: Dictionary) -> void:
	if _talent_popup == null or u.is_empty():
		return
	var pid: int = int(u.get("person_id", -1))
	if pid < 0 and String(u.get("code", "")).is_valid_int():
		pid = int(String(u.get("code", "")))
	_talent_unit = u
	_talent_vitals = _unit_vitals(u)
	var pdict := _battle_person_view(u)
	var ctx_base: Dictionary = Game.event_ctx.base if (Game != null and Game.event_ctx != null) else {}
	_talent_popup.call("open_person", pid, pdict, ctx_base, Rules.calc_secondary_rates(pdict))

func _open_skill_menu_if_multi() -> void:
	if _skill_panel == null or _skill_list == null or _actor.is_empty():
		return
	var slist: Array = _actor.get("skills_list", [])
	if slist.is_empty():
		_skill_panel.visible = false
		return
	for c in _skill_list.get_children():
		c.queue_free()
	var tip := Label.new()
	tip.text = "选择出招武功："
	tip.add_theme_font_size_override("font_size", 13)
	tip.add_theme_color_override("font_color", UITheme.SW_INK_SOFT)
	_skill_list.add_child(tip)
	var cur_idx := int(_actor.get("active_skill_idx", 0))
	var a_pid := int(_actor.get("person_id", -1))
	var base_m: Dictionary = _event_base()
	for i in slist.size():
		var sk: Dictionary = slist[i]
		if not Rules.can_use_skill_as_attack(a_pid, int(sk.get("slot", 0)), int(sk.get("id", 0)),
				sk.get("dict", {}), base_m, _actor):
			continue
		var b := Button.new()
		var mark := "▶ " if i == cur_idx else ""
		var sk_lv: int = int(sk.get("level", 1))
		var sk_lv_tag: String = "极" if sk_lv >= 11 else ("%d重" % sk_lv)
		b.text = "%s%s（%s）" % [mark, String(sk.get("name", "")), sk_lv_tag]
		b.disabled = int(_actor.get("mp", 0)) < _skill_mp(sk.get("dict", {}), _actor)
		if b.disabled:
			b.text += " · 真元不足" if FangyuanSystemScript.is_fangyuan_unit(int(_actor.get("person_id", -1)), _event_base()) else " · 内力不足"
		b.custom_minimum_size = Vector2(242, 30)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 13)
		UITheme.style_sw_button(b, "ink" if i == cur_idx else "normal", 10, 4)
		b.pressed.connect(_select_skill.bind(i))
		_skill_list.add_child(b)
	_skill_panel.visible = _skill_list.get_child_count() > 1

func _select_skill(idx: int) -> void:
	if _actor.is_empty():
		return
	var slist: Array = _actor.get("skills_list", [])
	if idx < 0 or idx >= slist.size():
		return
	var sk: Dictionary = slist[idx]
	if int(_actor.get("mp", 0)) < _skill_mp(sk.get("dict", {}), _actor):
		return
	_actor["active_skill_idx"] = idx
	_actor["skill_id"] = int(sk.get("id", 0))
	_actor["skill_slot"] = int(sk.get("slot", 0))
	_actor["skill_level"] = int(sk.get("level", 1))
	_actor["skill_raw_level"] = clampi(int(sk.get("raw_level", 0)), 0, 999)
	_actor["skill"] = String(sk.get("name", ""))
	_actor["skill_dict"] = sk.get("dict", {})
	_actor["effect_id"] = String(sk.get("effect_id", ""))
	_clear_kfzs_state(_actor)
	_attack_cells = _compute_attack_cells(_actor)
	_aoe_cells.clear()
	_open_skill_menu_if_multi()
	_maybe_open_kfzs_menu()
	# Round 84：独孤九剑招式选择（ID596/ID35/标准3；自动战斗与敌方 AI 不选，保持 JJZS=0，同原版单机口径）
	# Round 94：补齐原版门控（src: 179251-179862）：武功 47 且等级到极（level_2 == 11）
	if int(sk.get("id", 0)) == 47 and int(sk.get("level", 1)) >= 11 \
			and Rules.jianzhao_user(_actor, _event_base()) and not _is_ai_controlled(_actor):
		if _actor.has("jianzhao_choice_override"):
			Rules.apply_jianzhao_select(_actor, clampi(int(_actor.get("jianzhao_choice_override", 1)), 1, 8), _event_base())
		else:
			_open_jianzhao_menu()
	_refresh_attack_preview()
	_status_label.text = "「%s」%s · 青色可选，红色杀伤" % [String(_actor.skill), _aim_hint(_skill_range_info(_actor))]

## Round 84：独孤九剑招式菜单（JiuJianZhaoShi）：列出可用招式，冷却中置灰；选定后写入 JJZS 并进入冷却
func _open_jianzhao_menu() -> void:
	if _actor.is_empty():
		return
	var lst: Array = Rules.jianzhao_list(_actor, _event_base())
	if lst.is_empty():
		return
	if _jianzhao_menu == null:
		_jianzhao_menu = _battle_popup()
		add_child(_jianzhao_menu)
		_jianzhao_menu.id_pressed.connect(_on_jianzhao_menu_id)
	_jianzhao_menu.clear()
	_jianzhao_menu.title = "独孤九剑·选招式"
	var jq: Array = Rules.jianzhao_cooldowns(_actor)
	for e in lst:
		var zs_i: int = int((e as Dictionary).get("zs", 0))
		var nm: String = String((e as Dictionary).get("name", ""))
		if zs_i < jq.size() and int(jq[zs_i]) > 0:
			nm += "（冷却 %d）" % int(jq[zs_i])
		_jianzhao_menu.add_item(nm, zs_i)
		if not bool((e as Dictionary).get("usable", true)):
			_jianzhao_menu.set_item_disabled(_jianzhao_menu.item_count - 1, true)
	_jianzhao_menu.popup_centered()

func _on_jianzhao_menu_id(id: int) -> void:
	if _actor.is_empty():
		return
	var res: Dictionary = Rules.apply_jianzhao_select(_actor, id, _event_base())
	if res.get("ok", false):
		_refresh_attack_preview()
	if _status_label != null:
		_status_label.text = "独孤九剑·%s" % String(res.get("name", "")) if bool(res.get("ok", false)) 				else "无法选用：%s" % String(res.get("reason", ""))


## Round 91：清 KFZS 招式选择状态（切换武功 / 行动结束）
func _clear_kfzs_state(u: Dictionary) -> void:
	u.erase("lbys")
	if u.is_empty():
		return
	u.erase("tszs")
	u.erase("kfzs_sel")
	u.erase("jjzs")
	u.erase("kfzs_skill_id")
	u.erase("tjzs")
	u.erase("ryzs")

func _open_range_menu() -> void:
	_sync_map_gates()
	_actor.erase("tjzs")
	_actor.erase("ryzs")
	var choices := Rules.special_range_choices(_actor, _event_base())
	if choices.is_empty():
		return
	if _range_menu == null:
		_range_menu = _battle_popup()
		add_child(_range_menu)
		_range_menu.id_pressed.connect(_select_range_move)
		_range_menu.popup_hide.connect(_cancel_range_move, CONNECT_DEFERRED)
	var stock := int(_actor.raw_props.get("专用2", 0))
	_range_menu.clear()
	_range_menu.title = "太极·选招式" if _actor.skill_id == 179 else "如意·棍势 %d" % stock
	for move in choices:
		var label := String(move.name)
		if _actor.skill_id == 180:
			var cost := "耗尽" if move.need < 0 else "消耗 %d" % move.need
			label += "（棍势 %d · %s）" % [stock, "增长" if move.zs == 1 else cost]
		_range_menu.add_item(label, move.zs)
		_range_menu.set_item_disabled(_range_menu.item_count - 1, not move.usable)
	_range_menu.popup_centered()

func _select_range_move(id: int) -> void:
	if _actor.is_empty() or _mode != "attack" or _is_ai_controlled(_actor):
		return
	for move in Rules.special_range_choices(_actor, _event_base()):
		if move.zs == id and move.usable:
			_actor["tjzs" if _actor.skill_id == 179 else "ryzs"] = id
			_refresh_attack_preview()
			_status_label.text = "「%s」%s · 青色可选，红色杀伤" % [move.name, _aim_hint(_skill_range_info(_actor))]
			break

func _cancel_range_move() -> void:
	if _mode == "attack" and not _actor.is_empty() and not _range_menu.visible and _actor.skill_id in [179, 180]:
		if not _actor.has("tjzs") and not _actor.has("ryzs"):
			_cancel_command_mode()

## KFZS：选中后才写入招式。关闭菜单时由延迟回调判断是否需要取消本次选格。
func _maybe_open_kfzs_menu() -> void:
	if _actor.is_empty() or _is_ai_controlled(_actor):
		return
	var sk_id_kf: int = int(_actor.get("skill_id", 0))
	if sk_id_kf in [179, 180]:
		_open_range_menu()
		return
	if int(_actor.get("kfzs_skill_id", -1)) == sk_id_kf and int(_actor.get("tszs", 0)) > 0:
		return
	var lst_kf: Array = Rules.kfzs_list(_actor, sk_id_kf, _event_base())
	if lst_kf.is_empty():
		return
	if _kfzs_menu == null:
		_kfzs_menu = _battle_popup()
		add_child(_kfzs_menu)
		_kfzs_menu.id_pressed.connect(_on_kfzs_menu_id)
		_kfzs_menu.popup_hide.connect(_cancel_kfzs_menu, CONNECT_DEFERRED)
	_kfzs_menu.clear()
	_kfzs_menu.title = "选择招式"
	for e_kf in lst_kf:
		var ed_kf: Dictionary = e_kf as Dictionary
		_kfzs_menu.add_item("%s（%s）" % [String(ed_kf.get("name", "")), String(ed_kf.get("desc", ""))],
				int(ed_kf.get("zs", 0)))
	_kfzs_menu.popup_centered()

func _cancel_kfzs_menu() -> void:
	if _mode == "attack" and not _actor.is_empty() and not _kfzs_menu.visible and not _actor.has("kfzs_sel"):
		if Rules.KFZS_TABLE.has(int(_actor.get("skill_id", 0))):
			_cancel_command_mode()

func _on_kfzs_menu_id(id: int) -> void:
	if _actor.is_empty() or _mode != "attack" or _is_ai_controlled(_actor):
		return
	var sk_id_kf2: int = int(_actor.get("skill_id", 0))
	var res_kf2: Dictionary = Rules.apply_kfzs_select(_actor, sk_id_kf2, id, _event_base())
	if not bool(res_kf2.get("ok", false)):
		if _status_label != null:
			_status_label.text = "无法选用：%s" % String(res_kf2.get("reason", ""))
		return
	_actor["kfzs_skill_id"] = sk_id_kf2
	_refresh_attack_preview()
	if _status_label != null:
		var rinfo_kf := _skill_range_info(_actor)
		_status_label.text = "已选招式「%s」（射程 %d 格），青色可选，红色杀伤" % [
				String(res_kf2.get("name", "")), int(rinfo_kf.cast_range)]

func _close_skill_menu() -> void:
	if _skill_panel != null:
		_skill_panel.visible = false

func _refresh_atb_bar() -> void:
	if _time_bar != null:
		_time_bar.queue_redraw()
	if _status_card != null:
		_status_card.queue_redraw()

# ---------------- 战前准备：选人出战面板与实时布阵 ----------------

func _refresh_prep_panel() -> void:
	if _prep_panel == null or _prep_roster_box == null:
		return
	_prep_panel.visible = _prep_open
	if not _prep_open:
		return
	var roster: Array = _prep_data.get("roster", [])
	var max_allies: int = maxi(1, int(_prep_data.get("max_allies", 6)))
	var sel_cnt := 0
	for rec in roster:
		if rec is Dictionary and bool((rec as Dictionary).get("selected", false)):
			sel_cnt += 1
	if _prep_count_label != null:
		var mode_note := "（本战必出锁定）" if bool(_prep_data.get("is_auto_only", false)) else "（点选队员加入出战）"
		_prep_count_label.text = "已选出战：%d / %d  %s" % [sel_cnt, max_allies, mode_note]
	if _prep_start_btn != null:
		_prep_start_btn.disabled = sel_cnt <= 0

	for c in _prep_roster_box.get_children():
		c.queue_free()
	for i in roster.size():
		var rec: Dictionary = roster[i]
		var pid: int = int(rec.get("person_id", 0))
		var props: Dictionary = rec.get("props", {})
		var req: bool = bool(rec.get("required", false))
		var sel: bool = bool(rec.get("selected", false))
		var is_party: bool = bool(rec.get("is_party", true))
		var nm := String(props.get("姓名", "角色#%d" % pid))
		var lv := int(props.get("等级", 1))
		var hp := int(props.get("生命", props.get("生命最大值", 0)))
		var hp_max := int(props.get("生命最大值", hp))
		var mp := int(props.get("内力", props.get("内力最大值", 0)))
		var badge := "【AI助战】" if not is_party else ("【必出】" if req else ("【已出战】" if sel else "【待命】"))

		var btn := Button.new()
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, MobileUI.size_for(78, 66)) if MobileUI.active else Vector2(328, 56)
		btn.add_theme_font_size_override("font_size", MobileUI.size_for(22, 19) if MobileUI.active else 14)
		btn.text = "%s  %s  Lv%d\n生命 %d/%d  ·  内力 %d" % [badge, nm, lv, hp, hp_max, mp]
		var head_id := str(int(props.get("头像代号", 0)))
		var htex := _load_head(head_id)
		if htex != null:
			btn.icon = htex
			btn.expand_icon = true
		var btn_kind: String = "ink" if req else ("celadon" if sel else "normal")
		UITheme.style_sw_button(btn, btn_kind, 12, 8)
		btn.pressed.connect(_toggle_prep_member.bind(i))
		_prep_roster_box.add_child(btn)

func _toggle_prep_member(idx: int) -> void:
	var roster: Array = _prep_data.get("roster", [])
	if idx < 0 or idx >= roster.size():
		return
	var rec: Dictionary = roster[idx]
	if bool(rec.get("required", false)):
		var is_party: bool = bool(rec.get("is_party", true))
		if not is_party:
			_status_label.text = "%s 为剧情助战 NPC，不可撤下，将由 AI 自动控制" % String((rec.get("props", {}) as Dictionary).get("姓名", ""))
		else:
			_status_label.text = "%s 为本战必出角色，不可撤下" % String((rec.get("props", {}) as Dictionary).get("姓名", ""))
		return
	var max_allies: int = maxi(1, int(_prep_data.get("max_allies", 6)))
	var sel_cnt := 0
	for r in roster:
		if r is Dictionary and bool((r as Dictionary).get("selected", false)):
			sel_cnt += 1
	if bool(rec.get("selected", false)):
		rec["selected"] = false
	else:
		if sel_cnt >= max_allies:
			_status_label.text = "本场最多只能出战 %d 人，请先取消其他队员" % max_allies
			return
		rec["selected"] = true
	_rebuild_allies_from_prep()
	_refresh_prep_panel()

func _select_all_prep() -> void:
	var roster: Array = _prep_data.get("roster", [])
	var max_allies: int = maxi(1, int(_prep_data.get("max_allies", 6)))
	var sel_cnt := 0
	for r in roster:
		if r is Dictionary and bool((r as Dictionary).get("selected", false)):
			sel_cnt += 1
	for r in roster:
		if sel_cnt >= max_allies:
			break
		if r is Dictionary and not bool((r as Dictionary).get("selected", false)):
			(r as Dictionary)["selected"] = true
			sel_cnt += 1
	_rebuild_allies_from_prep()
	_refresh_prep_panel()

func _reset_prep_default() -> void:
	var roster: Array = _prep_data.get("roster", [])
	for r in roster:
		if r is Dictionary and not bool((r as Dictionary).get("required", false)):
			(r as Dictionary)["selected"] = false
	_rebuild_allies_from_prep()
	_refresh_prep_panel()

func _rebuild_allies_from_prep() -> void:
	var kept_enemies: Array = []
	var used: Dictionary = {}
	for u in units:
		if String(u.get("team", "")) != "ally":
			kept_enemies.append(u)
			used[u.cell] = true
	var new_units: Array = []
	var positions: Array = _prep_data.get("positions", [])
	var roster: Array = _prep_data.get("roster", [])
	var slot_i := 0
	for rec in roster:
		if not (rec is Dictionary) or not bool((rec as Dictionary).get("selected", false)):
			continue
		var px := -1
		var py := -1
		if slot_i < positions.size() and positions[slot_i] is Dictionary:
			px = int((positions[slot_i] as Dictionary).get("x", -1))
			py = int((positions[slot_i] as Dictionary).get("y", -1))
		var cell := _request_cell(px, py, "ally", used)
		used[cell] = true
		var pid := int((rec as Dictionary).get("person_id", 0))
		var is_party := bool((rec as Dictionary).get("is_party", true))
		var u := _build_unit(str(pid), (rec as Dictionary).get("props", {}), "ally", cell, is_party)
		u["person_id"] = pid
		u["auto_ai"] = not is_party
		new_units.append(u)
		slot_i += 1
	for e in kept_enemies:
		new_units.append(e)
	units = new_units
	# 变更出战名单会改变所有人的轻功排名，战场指定起点仍优先。
	Rules.set_opening_atb(units, _event_base(), _battle_war_id, _opening_rolls)
	var forced: Dictionary = SpecialRules.get_rule(_battle_war_id).get("battle_start", {}).get("atb_set", {})
	for u in units:
		u["zddh"] = _battle_war_id
		if _melee_mode == 1:
			u["melee_mode"] = 1
		_recalc_unit_speed(u)
		if not forced.is_empty() and int(forced.get("pid", u.person_id)) == u.person_id and forced.get("team", "all") in ["all", u.team]:
			u.atb = float(forced.value)
	_snap_all_atb_visuals()
	_init_unit_facings()
	_cam_target = _units_center_world()
	_refresh_atb_bar()
	queue_redraw()

func _apply_battle_start_rules_once() -> void:
	if _battle_start_rules_applied:
		return
	_battle_start_rules_applied = true
	# Round 83：战 332 且 WarArg1==0 时为 564 预置回溯（HUISUTIME=100 + 快照；src: 158582-158616）
	var wararg83: int = 0
	if Game != null and Game.event_ctx != null and Game.event_ctx.cc_vars is Dictionary:
		wararg83 = int(Game.event_ctx.cc_vars.get("WarArg1", 0))
	if _battle_war_id == 332 and wararg83 == 0:
		for u_v in units:
			if u_v is Dictionary and _match_id(int(u_v.get("person_id", -1)), 564):
				var uz: Dictionary = u_v
				uz["huisutime"] = 100
				uz["huisusnap"] = {
					"hp": int(uz.get("hp", 0)), "mp": int(uz.get("mp", 0)),
					"stamina": int(uz.get("stamina", 0)),
					"hurt_deg": int(uz.get("hurt_deg", 0)), "poison_deg": int(uz.get("poison_deg", 0)),
					"ice_deg": int(uz.get("ice_deg", 0)), "burn_deg": int(uz.get("burn_deg", 0)),
					"seal_deg": 0, "bleed_deg": 0,
				}
	_special_start_msgs = SpecialRules.apply_battle_start(_battle_war_id, units, Game.event_ctx if Game != null else null)

func _confirm_prep() -> void:
	if not _prep_open:
		return
	var sel_indices: Array = []
	var sel_cnt := 0
	var roster_list: Array = _prep_data.get("roster", [])
	for ri in roster_list.size():
		var rec = roster_list[ri]
		if rec is Dictionary and bool((rec as Dictionary).get("selected", false)):
			sel_cnt += 1
			sel_indices.append(ri)
	if sel_cnt <= 0:
		if _status_label != null:
			_status_label.text = "请至少选择 1 名我方角色出战"
		return
	_replay_record_event("prep_done", {"selected_indices": sel_indices}, true)
	_prep_open = false
	if _prep_panel != null:
		_prep_panel.visible = false
	_apply_battle_start_rules_once()
	for u_v in units:
		if u_v is Dictionary:
			_recalc_unit_speed(u_v as Dictionary)
	_turn_tick_scale = 0.0
	_snap_all_atb_visuals()
	_refresh_atb_bar()
	if _offer_preformation() or _offer_pre_huanhua():
		return
	if _status_label != null:
		if not _special_start_msgs.is_empty():
			_status_label.text = "；".join(_special_start_msgs)
		else:
			_status_label.text = "战斗开始！等待角色集气满 1000 后即可行动"
	queue_redraw()

## 原版布阵询问发生在选人之后、时序开始之前。无头、非事件样例保留旧默认站位。
func _offer_preformation() -> bool:
	if _formation_offered or not _embedded or _replay_playback or DisplayServer.get_name() == "headless":
		return false
	var ctx: Variant = Game.event_ctx if Game != null else null
	var radius := Preformation.radius(ctx, _battle_war_id)
	if radius <= 0:
		return false
	_formation_offered = true
	_formation_offer_open = true
	_formation_dialog = ConfirmationDialog.new()
	_formation_dialog.title = "李沅芷 · 战前布阵"
	_formation_dialog.dialog_text = "是否布置阵型？每名我方单位可以移动最多%d格。" % radius
	_formation_dialog.ok_button_text = "布阵"
	_formation_dialog.cancel_button_text = "按原阵型开始"
	add_child(_formation_dialog)
	_formation_dialog.confirmed.connect(_accept_preformation.bind(radius))
	_formation_dialog.canceled.connect(_decline_preformation)
	_formation_dialog.close_requested.connect(_decline_preformation)
	_formation_dialog.popup_centered(Vector2i(460, 170))
	_formation_dialog.get_cancel_button().call_deferred("grab_focus")
	return true

func _dismiss_preformation_dialog() -> void:
	_formation_offer_open = false
	if is_instance_valid(_formation_dialog):
		_formation_dialog.queue_free()
	_formation_dialog = null

func _accept_preformation(radius: int) -> void:
	_dismiss_preformation_dialog()
	if not _preformation.begin(units, radius):
		_finish_preformation(false)
		return
	_formation_active = true
	_mode = "formation"
	_refresh_preformation_target()

func _decline_preformation() -> void:
	if not _formation_offer_open:
		return
	_dismiss_preformation_dialog()
	_finish_preformation(false)

func _refresh_preformation_target() -> void:
	var mover: Dictionary = _preformation.current()
	if mover.is_empty():
		_finish_preformation(false)
		return
	_move_cells = _preformation.legal_cells(units, WAR_SIZE, _is_war_blocked)
	_hover_cell = mover.cell
	_hover_unit = mover
	_cam_target = cell_world(mover.cell)
	if _status_label != null:
		_status_label.text = "布阵 %d/%d：%s  · 点击格子或方向键后回车；原地确认保留，Esc取消整次布阵" % [
			_preformation.index + 1, _preformation.members.size(), mover.get("name", "队友")]
	queue_redraw()

func _place_preformation_unit(cell: Vector2i) -> bool:
	if not _formation_active:
		return false
	if not _preformation.place(cell, _move_cells):
		return false
	_refresh_preformation_target()
	return true

func _finish_preformation(cancel: bool) -> void:
	if cancel:
		_preformation.cancel()
	_formation_active = false
	_move_cells.clear()
	_mode = "idle"
	_turn_tick_scale = 0.0
	_init_unit_facings()
	_cam_target = _units_center_world()
	if _offer_pre_huanhua():
		return
	if _status_label != null:
		_status_label.text = "战斗开始！等待角色集气满 1000 后即可行动"
	queue_redraw()

func _handle_preformation_input(event: InputEvent) -> bool:
	if _formation_offer_open:
		return true
	if not _formation_active:
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		var step := Vector2i.ZERO
		match event.keycode:
			KEY_ESCAPE: _finish_preformation(true)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: _place_preformation_unit(_hover_cell)
			KEY_UP, KEY_W: step = Vector2i.UP
			KEY_DOWN, KEY_S: step = Vector2i.DOWN
			KEY_LEFT, KEY_A: step = Vector2i.LEFT
			KEY_RIGHT, KEY_D: step = Vector2i.RIGHT
		if step != Vector2i.ZERO and _in_war_bounds(_hover_cell + step):
			_hover_cell += step
			queue_redraw()
	elif event is InputEventMouseMotion:
		_hover_cell = world_to_cell(get_global_mouse_position())
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_place_preformation_unit(world_to_cell(get_global_mouse_position()))
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_finish_preformation(true)
	return true

func _refresh_status_detail() -> void:
	if _status_label == null:
		return
	if not _detail_open or _actor.is_empty():
		return
	var u := _actor
	var msg: String = "%s Lv%d · 生命 %d/%d · 内力 %d/%d · 攻 %d 防 %d 轻功 %d · 体力 %d · 受伤 %d 中毒 %d 冰封 %d 灼烧 %d 流血 %d 封穴 %d · 武功 %s" % [
		u.name, u.level, u.hp, u.max_hp, u.mp, u.mp_max, u.atk, u.def, u.agi,
		int(u.get("stamina", 0)), int(u.get("hurt_deg", 0)), int(u.get("poison_deg", 0)),
		int(u.get("ice_deg", 0)), int(u.get("burn_deg", 0)), int(u.get("bleed_deg", 0)),
		int(u.get("seal_deg", 0)), u.skill]
	var d_v: Variant = u.get("drugs", null)
	if d_v is Dictionary and not (d_v as Dictionary).is_empty():
		var dparts := PackedStringArray()
		for dk in (d_v as Dictionary).keys():
			dparts.append("%s:%d" % [String(Rules.DRUG_NAMES.get(String(dk), String(dk))), int((d_v as Dictionary)[dk])])
		msg += " · 药效 " + " ".join(dparts)
	if "--debug" in OS.get_cmdline_args():
		msg += "\n未落地：特色 缺特色指令表"
	_status_label.text = msg

func _on_back() -> void:
	_pending_alloc = {"攻击力": 0, "防御力": 0, "轻功": 0}
	_close_battle()

## 结束战斗：事件叠加层模式只发结果信号并自毁（由 EventBattleBridge 恢复探索层）；
## 独立启动（battle.tscn 直切）保持旧行为：回到探索场景。
func _close_battle() -> void:
	if _embedded:
		if _closed:
			return
		_closed = true
		battle_finished.emit(_result_dict())
		queue_free()
		return
	AudioManager.restore_pre_battle_bgm()
	Game.change_scene("res://scenes/explore.tscn")

## 战斗结果（事件层只关心 outcome 1 胜 / 2 败 / 3 平，win = outcome==1 与原版 WarMain 返回值一致）。
func _result_dict() -> Dictionary:
	var allies: Array = []
	var enemies: Array = []
	for u in units:
		var row := {
			"person_id": int(u.get("person_id", -1)),
			"code": String(u.get("code", "")),
			"name": String(u.get("name", "")),
			"hp": int(u.get("hp", 0)),
			"max_hp": int(u.get("max_hp", 0)),
			"mp": int(u.get("mp", 0)),
			"alive": bool(u.get("alive", false)),
			"retreated": bool(u.get("retreated", false)),
		}
		if str(u.get("team", "")) == "ally":
			allies.append(row)
		else:
			enemies.append(row)
	return {
		"ok": true,
		"win": _outcome == 1,
		"outcome": _outcome,
		"reason": _outcome_reason,
		"title": _result_title,
		"warid": int(_request.get("warid", -1)),
		"allies": allies,
		"enemies": enemies,
		"inventory": _battle_inventory.duplicate(true),
		"source": "event_battle_bridge",
		"replay_action": "restart" if _replay_restart_requested else "exit",
	}

# ---------------- 内置修改器战斗控制接口 ----------------

func cheat_instant_win() -> bool:
	if _over or _replay_playback:
		return false
	for u in units:
		if u is Dictionary and String(u.get("team", "")) != "ally" and bool(u.get("alive", false)):
			u["hp"] = 0
			u["alive"] = false
	_zyhb_state = 0
	_zyhb_actor = {}
	_counter_control = {}
	_check_settle()
	if not _over:
		_settle("胜利 · 敌方全灭", 1, "enemy_all_dead")
	queue_redraw()
	return true

func cheat_restore_allies() -> int:
	var n: int = 0
	for u in units:
		if u is Dictionary and String(u.get("team", "")) == "ally" and bool(u.get("alive", false)):
			u["hp"] = int(u.get("max_hp", u.get("hp", 1)))
			u["mp"] = int(u.get("mp_max", u.get("mp", 0)))
			u["stamina"] = 100
			u["hurt_deg"] = 0
			u["poison_deg"] = 0
			u["seal_deg"] = 0
			u["ice_deg"] = 0
			u["burn_deg"] = 0
			u["bleed_deg"] = 0
			u["khcm"] = 0
			u.erase("charm")
			u.erase("charm_turns")
			_recalc_unit_speed(u)
			n += 1
	queue_redraw()
	return n

func cheat_boost_allies() -> int:
	var n: int = 0
	for u in units:
		if u is Dictionary and String(u.get("team", "")) == "ally" and bool(u.get("alive", false)):
			u["rage"] = Rules.RAGE_MAX
			u["atb"] = ATB_MAX + 1.0
			n += 1
	queue_redraw()
	return n

func cheat_weaken_enemies() -> int:
	var n: int = 0
	for u in units:
		if u is Dictionary and String(u.get("team", "")) != "ally" and bool(u.get("alive", false)):
			u["hp"] = 1
			n += 1
	queue_redraw()
	return n

func cheat_freeze_enemies() -> int:
	var n: int = 0
	for u in units:
		if u is Dictionary and String(u.get("team", "")) != "ally" and bool(u.get("alive", false)):
			u["atb"] = ATB_MIN
			u["seal_deg"] = 100
			_recalc_unit_speed(u)
			n += 1
	queue_redraw()
	return n
