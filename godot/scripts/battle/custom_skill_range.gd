## 专属武功 181 的人物范围表。原版 CC.ZSZS 57390–57447、refw 176267–176285。
## 类型与形状对所有等级生效；距离及半径只替换第 10 档，供 10 级和极境使用。
extends RefCounted

const PROFILES := {
	24: {"kind": 0, "wt": 1, "dist": 5, "radius": 0, "mp_cost": 25},   # 摧心掌
	151: {"kind": 0, "wt": 1, "dist": 6, "radius": 0, "mp_cost": 30},  # 霹雳掌
	625: {"kind": 2, "wt": 3, "dist": 7, "radius": 0, "mp_cost": 15},  # 太乙分光剑
	676: {"kind": 0, "wt": 2, "dist": 6, "radius": 0, "mp_cost": 15},  # 虎爪绝户手
}

## 单机 GetPersonID(id) 12964–12980。615 的四种伙伴映射（58363）均无专属表项。
## 无表项时由调用方分别采用 refw 的默认范围或 TrueKfKind 的原武功类型。
static func resolve(pid: int, base: Dictionary = {}) -> Dictionary:
	var key := pid
	if pid == 0:
		var standard := int(base.get("标准", 0))
		key = 280 + standard if standard > 0 else int(base.get("畅想", -1))
	if not PROFILES.has(key):
		return {}
	return (PROFILES[key] as Dictionary).duplicate()
