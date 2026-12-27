class_name BattleFxMap
extends RefCounted

## 原版战斗单位特效（CC.TXDH / CurIDTXDH / PLAYTXDH / LoadEft）统一映射表。
## 严格对照 dream_v2_zh.lua 五大动画通道，纯数据驱动，无副作用，便于单测与维护。

## 攻方高优覆写特效（War_Fight_Sub 在通用内功加力之后直接覆盖 CC.TXDH，对应原版精确编号）
const ATTACKER_OVERRIDE_EFT := {
	# L123274 / L126553..126783 / L126804 / L128451..128594 / L130879..134665 -> etf006
	"万里独行·狂风骤雨": 6,
	"其疾如风": 6,
	"侵略如火": 6,
	"动如雷震": 6,
	"进趋如风": 6,
	"胡刀苗剑 归真合一": 6,
	"胡刀苗剑·归真合一": 6,
	"归真合一": 6,
	"天人化生·其疾如风": 6,
	"西狂之震怒·雷霆狂啸": 6,
	"冰蚕毒掌·冰火两重天": 6,
	"天地倾": 6,
	"斩棍式": 6,
	"胡家刀法·极意": 6,
	"越女剑法极意": 6,
	"刺目攻击": 6,
	"葵花神针·刺目攻击": 6,
	"真辟邪剑法·葵花刺目": 6,
	"盖世神拳": 6,
	"灵犀一指": 6,
	"剑神一笑": 6,
	"傲世狂刀": 6,
	"奇门无双": 6,
	"绝世天罡": 6,
	"毒手药王": 6,
	"游丝飞絮": 6,
	"会心之一击": 6,
	# 专属覆写非 6 号特效（War_Fight_Sub 直接赋值，可覆写普通内功加力）
	"魔音·碧海潮生曲": 39,
	"红莲业火·烈火焚城": 58,
	"沧海藏名·冰封万里": 58,
	"七心海棠": 64,
	"退寸": 72,
	"慕容复失控": 72,
	"重剑真传·浪如山涌剑如虹": 84,
	"狮子吼": 85,
	"狮王咆哮": 85,
	"七弦无形剑气": 89,
	"七弦无琴剑气": 89,
	"菩提清心": 89,
	"笑傲江湖": 89,
	"清心普善": 89,
	"打狗棒法绝学·天下无狗": 89,
	"打狗棒法绝学--天下无狗": 89,
	"暗箭·扇中钉": 89,
	"九阳神功真传·加力": 91,
	"乾坤大挪移真传·加力": 92,
}

const ATTACKER_ULTIMATE_PREFIXES: Array[String] = [
	"绝技·",
	"极意·",
	"万里独行",
	"进趋如风",
	"天人化生",
	"西狂之震怒",
	"天地倾",
	"葵花神针",
	"绝世天罡",
	"游丝飞絮",
	"胡家刀法·极意",
]

## 攻方天赋/真气加力特效（War_Fight_Sub -> etfNNN，对应原版 == -1 时写入，不覆盖已有内功加力）
const ATTACKER_TAG_EFT := {
	"魔帝·吸星": 6,
	"魔相·幻阴": 6,
	"混元霹雳功加力": 6,
	"丐王真气": 67,
	"奇门奥义": 95,
	"九阴真气": 92,
	"紫色曼陀": 92,
	"化功大法": 92,
	"重阳剑气": 93,
	"大鹏展翅": 93,
	"迦楼罗真气": 93,
	"珈楼罗真气": 93,
	"铁锁横江": 93,
	"独孤真气": 93,
	"寒冰真气": 93,
	"参合真气": 93,
	"鹰王真气": 93,
	"吸星大法": 93,
	"北冥神功": 90,
	"大伏魔拳·阴极转阳": 88,
	"西狂之怒啸": 89,
}

## 守方基础真气/阵法/内功护体（War_WugongHurtLife 前段 L97095-104950）
const DEFENDER_PASSIVE_TAG_EFT := {
	"蛤蟆功蓄力": 90,
	"蛤蟆功补偿护体·蓄力": 90,
	"九阳神功补偿护体": 91,
	"峨眉九阳功补偿护体": 91,
	"九阳真气": 91,
	"混元霹雳功护体": 91,
	"擒龙功护体": 53,
	"独孤真气": 132,
	"丐王真气": 67,
	"玉女真气": 95,
	"奇门奥义": 95,
	"碧针绕体": 23,
	"碧针掌意": 23,
	"玄冥真气": 6,
	"日月·同辉": 6,
	"北冥真气": 85,
	"胡家真气": 92,
	"紫色曼陀": 92,
	"九阴真气": 92,
	"铁锁横江": 93,
	"迦楼罗真气": 93,
	"珈楼罗真气": 93,
	"鹰王真气": 93,
	"寒冰真气": 93,
	"参合真气": 93,
	"铜头铁骨": 93,
	"大鹏展翅": 93,
	"易筋真气": 93,
	"天罡北斗阵抵御": 93,
	"真武七截阵抵御": 93,
	"四象刀阵抵御": 93,
	"真·金刚伏魔圈抵御": 92,
	"金刚伏魔圈抵御": 91,
	"真·逆运筋脉·走火入魔": 89,
	"真·逆运筋脉·随心所欲": 89,
	"秘传·破指式": 83,
	"太极宗师·难知如阴": 6,
	"无根无形": 6,
	"林满如阴": 6,
	"纵横无极": 63,
	"八荒六合·唯我独尊": 86,
	"天长地久·不老长春": 86,
}

## 守方闪避/护盾/反弹/减伤/吸内（War_WugongHurtLife 后段 L105521-111007，高优先级覆盖基础护体）
const DEFENDER_ACTIVE_TAG_EFT := {
	"八卦游身步": 89,
	"不讲武德": 89,
	"酒神秘踪步": 89,
	"连环迷踪步": 89,
	"头晕眼花·攻击落空": 89,
	"移形换位": 89,
	"梦幻泡影": 89,
	"醉仙望月步": 89,
	"天外飞仙": 89,
	"天机身法": 89,
	"真·葵花移形": 89,
	"闹市侠隐": 89,
	"作贼心虚": 89,
	"天机身法减伤": 51,
	"葵花移形": 51,
	"神行百变减伤": 51,
	"凌波微步减伤": 51,
	"人马合一": 88,
	"神行百变": 88,
	"凌波微步": 90,
	"真凌波微步": 90,
	"凌波·腾挪": 90,
	"凌波": 90,
	"机敏无双": 90,
	"无形气墙·不动如山": 39,
	"易筋真谛": 39,
	"固若金汤": 39,
	"美人三招·贵妃回眸": 72,
	"贵妃回眸": 72,
	"乾坤大挪移反弹": 92,
	"逆转乾坤反弹": 92,
	"太极奥义": 21,
	"太极真义·四两拨千斤": 21,
	"金钟罩护体": 158,
	"金钟罩护体·刀枪不入": 158,
	"金刚不坏·水火不侵": 158,
	"梯云纵横": 153,
	"刀体禅心": 10,
	"盖世无双": 10,
	"太玄之轻": 63,
	"百川入海·北冥神功": 63,
	"化功大法": 64,
	"万物相吸·吸星大法": 71,
}

## 守方冰火护体事件（War_WugongHurtLife L112396-113241 -> etf080，仅当无更高优先级特效时触发）
const DEFENDER_ELEMENT_TAG_EFT := {
	"极焰寒心": 80,
	"极焰寒冰": 80,
	"霜冷剑气": 80,
	"霜冷真气": 80,
	"貂皮御寒": 80,
	"皮衣御寒": 80,
	"混元一气·御寒": 80,
	"焚世冰心": 80,
	"灼热真气": 80,
	"清凉佛心甲": 80,
	"混元一气·御炎": 80,
}

## 角色特色指令（Channel D：War_TgrtsMenu / War_Auto / War_KfMove）
## 字段 self = 施术者身上特效，target = 目标/波及单位特效（-1 表示无）
const TGRTS_EFT_MAP := {
	"yixing_huandou": {"self": 93, "target": -1},
	"badao": {"self": 93, "target": -1},
	"jindao": {"self": 93, "target": -1},
	"qingxiao": {"self": 93, "target": -1},
	"huanhua": {"self": 93, "target": -1},
	"zhuisha": {"self": 92, "target": 93},
	"sizhan": {"self": 92, "target": 93},
	"fangxue": {"self": 92, "target": 92},
	"zhebie": {"self": 92, "target": -1},
	"konghe": {"self": 92, "target": 92},
	"nuoyi": {"self": 92, "target": 92},
	"qinlong": {"self": 92, "target": 92},
	"qibu": {"self": 92, "target": 92},
	"juxing": {"self": 92, "target": 92},
	"yushou": {"self": 92, "target": 92},
	"jinzhen": {"self": 92, "target": 92},
	"laoer": {"self": 91, "target": -1},
	"bingxin": {"self": 91, "target": -1},
	"lingshe": {"self": 91, "target": -1},
	"puzhao": {"self": 91, "target": -1},
	"huisuo": {"self": 91, "target": -1},
	"anshen": {"self": 91, "target": -1},
	"changchun": {"self": 91, "target": -1},
	"chuangong": {"self": 91, "target": 91},
	"zhenjing": {"self": 91, "target": 91},
	"xuruo": {"self": 91, "target": 91},
	"yinjiu": {"self": 88, "target": -1},
	"tongshou": {"self": 88, "target": 91},
	"yixing": {"self": 88, "target": 88},
	"huanwei": {"self": 88, "target": 88},
	"zhenxin": {"self": 80, "target": 80},
	"bingxue": {"self": 80, "target": -1},
	"gongfu": {"self": 80, "target": 80},
	"huixin": {"self": 80, "target": 80},
	"shihui": {"self": 80, "target": -1},
	"yingyuan": {"self": 80, "target": 80},
	"feihu": {"self": 25, "target": -1},
	"huimou": {"self": 25, "target": -1},
	"lingbo": {"self": 72, "target": -1},
	"aohan": {"self": 59, "target": -1},
	"tongshuai": {"self": 79, "target": -1},
	"lingdang": {"self": 89, "target": -1},
	"dingshen": {"self": 78, "target": 78},
	"yirong": {"self": 78, "target": 78},
	"yindu": {"self": 89, "target": 67},
	"haoling": {"self": 90, "target": 25},
	"cuifu": {"self": 89, "target": 8},
	"qunliao": {"self": -1, "target": 77},
	"shidu": {"self": -1, "target": 148},
	"dunjia": {"self": 95, "target": -1},
}

## 时序 / 回合 / 丹药触发特效（Channel E：WarMain / DrawTimeBar / SetNZQK / UseThingEffect）
const TICK_EVENT_EFT := {
	"生死符": 78,
	"玉蜂乱舞": 80,
	"时光回溯": 93,
	"螺旋九影回气": 167,
	"浩然紫气": 67,
	"逆转乾坤": 161,
	"逆转乾坤·挪移": 161,
	"金花银叶": 91,
	"瞬机": 2,
	"云中一鹤": 2,
	"奇门遁甲死门·回气": 2,
	"死门回气": 2,
	"圣火心魔": 168,
	"圣火心魔·怒气爆发": 168,
	"千里一瞬": 168,
	"千里一瞬·怒气爆发": 168,
	"怒气爆发": 168,
	"豹胎易筋丸": 92,
	"豹胎易筋丸·药力逆转": 92,
	"觉醒62·蓄力": 85,
	"龙象蓄力": 85,
}

## Channel A：解析攻方本段起手特效（WAR.Person[CurID][CC.TXDH]）
## 严格按原版 dream_v2_zh.lua War_Fight_Sub 的写入与覆写次序结算。
static func resolve_attacker_txdh(segment: Dictionary, tags: Array, actor: Dictionary = {}, is_crit: bool = false, ultimate_tag: String = "", is_raging: bool = false) -> int:
	# 1. 标准绝技 / 暴怒满气（L134665 会心之一击）/ 显式 6 号大招最高优先
	if int(segment.get("standard_ultimate", 0)) > 0:
		return 6
	if is_raging:
		return 6
	var explicit_txdh: int = int(actor.get("txdh", -1))
	if explicit_txdh == 6:
		return 6

	var all_tags: Array[String] = []
	for t_v in tags:
		var ts: String = String(t_v).strip_edges()
		if not ts.is_empty():
			all_tags.append(ts)
	var ta_v: Variant = segment.get("talent_attack", {})
	if ta_v is Dictionary:
		var ta_ev: Variant = (ta_v as Dictionary).get("events", [])
		if ta_ev is Array:
			for ev_v in (ta_ev as Array):
				var es: String = String(ev_v).strip_edges()
				if not es.is_empty():
					all_tags.append(es)
	for extra_key: String in ["cast_special_visual", "cast_attacker_hit_visual"]:
		var arr_v: Variant = segment.get(extra_key, [])
		if arr_v is Array:
			for ev_v2 in (arr_v as Array):
				var es2: String = String(ev_v2).strip_edges()
				if not es2.is_empty():
					all_tags.append(es2)
	var mb_v: Variant = segment.get("major_burst", {})
	if mb_v is Dictionary:
		var mbe: String = String((mb_v as Dictionary).get("event", "")).strip_edges()
		if not mbe.is_empty():
			all_tags.append(mbe)

	# 2. 6 号绝技/六如/刺目/极意覆写（最高特效优先）
	for tag: String in all_tags:
		if not ultimate_tag.is_empty() and tag == ultimate_tag:
			return 6
		if int(ATTACKER_OVERRIDE_EFT.get(tag, -1)) == 6 or tag.contains("绝技·") or tag.contains("冰火两重天"):
			return 6
		for pfx: String in ATTACKER_ULTIMATE_PREFIXES:
			if tag.begins_with(pfx):
				return 6

	# 3. 通用内功加力（Lua L126048 / L139008：85 + inner % 10；L126092 特例：葵花神功 105 -> 89）
	var force_v: Variant = segment.get("inner_force", {})
	var inner_id: int = int((force_v as Dictionary).get("skill", 0)) if force_v is Dictionary else 0
	var ngjl_id: int = int(segment.get("ngjl", 0))
	var effect: int = -1
	if bool(segment.get("ngjl_kuihua_override", false)) or ngjl_id == 105 or inner_id == 105:
		effect = 89
	elif inner_id > 0:
		effect = 85 + (inner_id % 10)
	elif ngjl_id > 0:
		effect = 85 + (ngjl_id % 10)

	# 4. 专属武功/绝学覆写（Lua L126891 / L126926 / L129892..134015：在通用内功加力之后直接赋值）
	for tag_ovr: String in all_tags:
		if ATTACKER_OVERRIDE_EFT.has(tag_ovr):
			effect = int(ATTACKER_OVERRIDE_EFT[tag_ovr])
		elif tag_ovr.begins_with("蟾震九天") and effect != 6:
			effect = 90
		elif tag_ovr.begins_with("盲目状态"):
			effect = 89

	# 5. 角色专属真气/天赋加力（仅在尚未设置内功/覆写特效时写入，对应原版 == -1 判断）
	if effect < 0:
		for tag2: String in all_tags:
			if ATTACKER_TAG_EFT.has(tag2):
				effect = int(ATTACKER_TAG_EFT[tag2])
				break

	# 6. 暴击加力（Lua L126814-L126819：未设内功/真气加力时显示 etf089）
	if effect < 0:
		if is_crit:
			effect = 89
		else:
			for tag3: String in all_tags:
				if tag3.begins_with("击中要害") or tag3.begins_with("暴击"):
					effect = 89
					break

	# 7. 规则层直写的攻方 txdh（兜底）
	if effect < 0 and explicit_txdh >= 0:
		effect = explicit_txdh

	return effect


## Channel B：解析守方受击/护体/闪避/反弹/复活特效（WAR.Person[enemyid][CC.TXDH]）
## opts 可选键：pre_hit_res, tai_ji_res, mrsz_res, st_res, passive_after, revived_now, revive_text, counter_douzhuan, pre_dodged, pre_dodge_reason
static func resolve_defender_txdh(res: Dictionary, target: Dictionary, opts: Dictionary = {}) -> int:
	# 最高优先级：濒死复活（神照功 89 / 戚长发·王重阳 WCY 19）
	if bool(opts.get("revived_now", false)):
		var rtxt: String = String(opts.get("revive_text", ""))
		if rtxt.contains("神照") or rtxt.is_empty():
			return 89
		return 19

	var effect: int = -1

	# 阶段 1：通用内功护体（Lua L97095：85 + nght % 10）
	var nght: int = int(res.get("nght", 0))
	if nght > 0:
		effect = 85 + (nght % 10)

	# 汇总守方所有触发事件文本
	var def_events: Array[String] = []
	var def_guard_v: Variant = res.get("def_guard_events", [])
	if def_guard_v is Array:
		for ev_v in (def_guard_v as Array):
			var s: String = String(ev_v).strip_edges()
			if not s.is_empty():
				def_events.append(s)
	var jgh_v: Variant = res.get("jgh_events", [])
	if jgh_v is Array:
		for jv in (jgh_v as Array):
			var js: String = String(jv).strip_edges()
			if not js.is_empty():
				def_events.append(js)
	var txwz_v: Variant = res.get("txwz", [])
	if txwz_v is Array:
		for tv in (txwz_v as Array):
			var ts: String = String(tv).strip_edges()
			if not ts.is_empty():
				def_events.append(ts)
	var pre_v: Variant = opts.get("pre_hit_res", {})
	if pre_v is Dictionary:
		var pre_d: Dictionary = pre_v as Dictionary
		var pre_ev: Variant = pre_d.get("events", [])
		if pre_ev is Array:
			for pev in (pre_ev as Array):
				var ps: String = String(pev).strip_edges()
				if not ps.is_empty():
					def_events.append(ps)
		if bool(pre_d.get("kfxy", false)):
			def_events.append("葵花移形")
		var pdr: String = String(pre_d.get("dodge_reason", "")).strip_edges()
		if not pdr.is_empty():
			def_events.append(pdr)
	var dodge_reason: String = String(opts.get("pre_dodge_reason", res.get("dodge_reason", ""))).strip_edges()
	if not dodge_reason.is_empty():
		def_events.append(dodge_reason)
	var tmp1000_ev: String = String(res.get("tmp1000_event", "")).strip_edges()
	if not tmp1000_ev.is_empty():
		def_events.append(tmp1000_ev)
	var tj_v: Variant = opts.get("tai_ji_res", {})
	if tj_v is Dictionary:
		var tj_ev: String = String((tj_v as Dictionary).get("event", "")).strip_edges()
		if not tj_ev.is_empty():
			def_events.append(tj_ev)
	var mrsz_v: Variant = opts.get("mrsz_res", {})
	if mrsz_v is Dictionary:
		var md: Dictionary = mrsz_v as Dictionary
		if bool(md.get("nullified", false)):
			def_events.append("美人三招·贵妃回眸")
	var pa_v: Variant = opts.get("passive_after", {})
	if pa_v is Dictionary and bool((pa_v as Dictionary).get("triggered", false)):
		var pa_ev: Variant = (pa_v as Dictionary).get("events", [])
		if pa_ev is Array:
			for pav in (pa_ev as Array):
				var pas: String = String(pav).strip_edges()
				if not pas.is_empty():
					def_events.append(pas)

	# 阶段 1B：守方被动真气/阵法护体（仅在无内功护体或直接覆盖类命中时写入）
	for ev: String in def_events:
		if ev == "天赋内功护体" and effect < 0:
			var rp_v: Variant = target.get("raw_props", {})
			var curr_ng: int = int(target.get("curr_ng", (rp_v as Dictionary).get("主运内功", 0) if rp_v is Dictionary else 0))
			effect = 85 + (curr_ng % 10) if curr_ng > 0 else 85
		elif ev.begins_with("难知如阴·") and ev.ends_with("·破"):
			effect = 94
		elif ev.begins_with("螺旋·") and effect < 0:
			effect = 167
		elif DEFENDER_PASSIVE_TAG_EFT.has(ev):
			var peft: int = int(DEFENDER_PASSIVE_TAG_EFT[ev])
			# 擒龙/蛤蟆/九阳补偿/太极如阴/阵法可直接覆盖；其余按 == -1 兜底
			if effect < 0 or peft in [6, 53, 83, 89, 90, 91, 92, 93]:
				effect = peft

	# 独孤九剑受击破式（jz_txt）
	var jz_txt: String = String(res.get("jz_txt", "")).strip_edges()
	if not jz_txt.is_empty():
		effect = 83

	# 阶段 2：守方主动闪避 / 护盾 / 减伤 / 反弹 / 吸内（覆盖基础护体）
	var nzft_v: Variant = res.get("nzft_hits", [])
	if nzft_v is Array and not (nzft_v as Array).is_empty():
		effect = 92
	for ev2: String in def_events:
		if DEFENDER_ACTIVE_TAG_EFT.has(ev2):
			effect = int(DEFENDER_ACTIVE_TAG_EFT[ev2])

	# 若发生闪避但事件名未命中明细表（如普通“闪避”），按原版统一兜底 etf089
	if effect < 0 and (bool(opts.get("pre_dodged", false)) or bool(res.get("talent_dodged", false))):
		effect = 89

	# 阶段 3：规则层直写的守方 txdh（如 battle_talent_defense 写入的 89/88）
	if effect < 0:
		var target_txdh: int = int(target.get("txdh", -1))
		if target_txdh >= 0:
			effect = target_txdh

	# 阶段 4：斗转星移反击触发（Lua L98044：未设置其他特效时置 94）
	if effect < 0 and bool(opts.get("counter_douzhuan", false)):
		effect = 94

	# 阶段 5：冰火护体 / 冰火特效（Lua L112396-113241：仅在 == -1 时置 80）
	if effect < 0:
		var st_v: Variant = opts.get("st_res", {})
		if st_v is Dictionary:
			var st_d: Dictionary = st_v as Dictionary
			if bool(st_d.get("def_ice_guard", false)) or bool(st_d.get("def_burn_guard", false)):
				effect = 80
			else:
				for k_el: String in ["ice_events", "burn_events"]:
					var el_arr: Variant = st_d.get(k_el, [])
					if el_arr is Array and not (el_arr as Array).is_empty():
						effect = 80
						break
		if effect < 0:
			for ev3: String in def_events:
				if DEFENDER_ELEMENT_TAG_EFT.has(ev3):
					effect = 80
					break

	return effect


## Channel D：角色特色指令（tgrts）特效编号
static func tgrts_eft(mode: String) -> Dictionary:
	var key: String = mode
	if key.begins_with("tgrts_"):
		key = key.substr(6)
	if TGRTS_EFT_MAP.has(key):
		return TGRTS_EFT_MAP[key] as Dictionary
	return {"self": -1, "target": -1}


## Channel E：时序 / 回合结束 / 丹药触发事件特效编号
static func tick_event_eft(event_name: String) -> int:
	var ev: String = event_name.strip_edges()
	if ev.is_empty():
		return -1
	if TICK_EVENT_EFT.has(ev):
		return int(TICK_EVENT_EFT[ev])
	if ev.begins_with("螺旋·"):
		return 167
	return -1
