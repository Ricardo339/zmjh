extends RefCounted
## UseThing_Type3（灵丹妙药）（src: dream_v2_zh.lua:29311-31154；控制流参照平坦版 dream_flat.lua:28220-28424）
##
## 流程：
##   JY.Status == GAME_MMAP(2) / GAME_SMAP(4)：
##     「谁要使用X?」→ SelectTeamMenu 选人 → 扫背包取 max_amount → InputNum("使用数量",1,max,1)
##     → amount_use == nil（取消输入）则原版不调用效果、不扣物品、返回 1
##     → 否则 r = UseThingEffect(id, pid, amount)：
##         r == 1 → instruct_32(id, -amount) → WaitKey()
##         r == 2 → instruct_32(id, -amount)
##         之后无论 r 为何值都 SetS(88, thingx, thingy, 2, tnum + amount) 并返回 1。
##   JY.Status == GAME_WMAP(5)：通过 ut.begin_battle_pill(id) 交给活动 BattleScene：
##     内部按原版 War_ThingMenu → UseThingEffect 战斗分支结算（Rules.apply_battle_pill：
##     WAR.Drug* 计时/药效、加生命与内伤/血量翻倍/豹胎逆疗/回天圣手 1.3 倍、解毒/体力/内力、
##     冰封/灼烧/流血清除、药罐子 WAR.TakePill>=8、胡青牛 ID16 8 格内选人、扣物与结束行动）。
##   其它 status：原版无分支命中（usepersonid 保持 -1）直接返回 0。
##
## 注：原版 14..25 / 305..307 的「返回 0」守卫只出现在 GAME_WMAP 分支内（平坦版 28329-28345），
##     GAME_MMAP / GAME_SMAP 下不检查；WMAP 分支入口已按原版先行拦截。
## 联机 NetAction 写值属 CC.NetBattle==1 分支，本工程无联机模式，跳过。

const EffectScript := preload("res://scripts/items/use_thing_effect.gd")
const GAME_MMAP := 2
const GAME_SMAP := 4
const GAME_WMAP := 5

var ut: Variant

func setup(host: Variant) -> void:
	ut = host

func _ret(value: Variant, note: String) -> Dictionary:
	return {"ok": true, "value": value, "note": note}

func _fail(note: String) -> Dictionary:
	return {"ok": false, "value": null, "note": note}

## 原版 GAME_WMAP 守卫（dream_v2_zh.lua:28329-28345 / 30907-30915）：14..25、305..307 直接返回 0。
static func battle_pill_forbidden(id: int) -> bool:
	return (id >= 14 and id <= 25) or (id >= 305 and id <= 307)

func run(id: int) -> Dictionary:
	var status: int = int(ut.ctx.status)
	if status == GAME_WMAP:
		# 战斗态：原版走 War_ThingMenu → UseThingEffect 战斗分支（WAR.Drug* 药效、内伤、冰封/灼烧、
		# 药罐子 WAR.TakePill、胡青牛 ID16 8 格内选人等）；本工程由活动 BattleScene 内同一套 rules 结算。
		if battle_pill_forbidden(id):
			return _ret(0, "战斗态 GAME_WMAP 守卫：物品 #%d 属 14..25 / 305..307，原版直接返回 0（不扣物、不结算、不结束行动）" % id)
		var res: Dictionary = ut.begin_battle_pill(id)
		if not bool(res.get("ok", false)):
			return _fail(String(res.get("note", "战斗态丹药流程不可用")))
		return _ret(int(res.get("value", 0)), String(res.get("note", "")))
	if status != GAME_MMAP and status != GAME_SMAP:
		return _ret(0, "JY.Status=%d 不属 GAME_MMAP(2)/GAME_SMAP(4)：原版 UseThing_Type3 无分支命中（usepersonid=-1），直接返回 0，未改任何状态" % status)

	# src: 29318-29320 thingx / thingy / tnum = GetS(88, thingx, thingy, 2)
	var thingx: int = int(float(id) / 50.0) + 1
	var thingy: int = id % 50 + 1
	var tnum: int = int(ut.ctx.get_s(88, thingx, thingy, 2))

	var name: String = ut.thing_name(id)
	# src: 29588-29590（与 MMAP 侧 29324-29326 相同）
	await ut.draw_box("谁要使用%s?" % name)
	var rv: Variant = await ut.select_team_menu()
	if rv == null:
		return _fail("选人界面不可用（SelectTeamMenu 返回 null）：%s" % String(ut.last_error))
	var r: int = int(rv)
	if r <= 0:
		# src: label_15 → usepersonid 保持 -1 → return 0
		return _ret(0, "未选择使用者（SelectTeamMenu 返回 %d）：原版 usepersonid 保持 -1，返回 0，未改任何状态" % r)
	var pid: int = ut.ctx.party_at(r)
	if pid < 0:
		return _ret(0, "队伍第 %d 槽为空（队伍值=%d）：原版 usepersonid < 0，返回 0，未改任何状态" % [r, pid])

	# src: 29593-29600 max_amount 扫背包（CC.MyThingNum = 400 槽，取第一格命中）
	var max_amount: int = 0
	var slot: int = ut.ctx.bag_slot_of(id)
	if slot > 0:
		max_amount = ut.ctx.bag_count_at(slot)
	if max_amount <= 0:
		return _fail("背包中找不到物品 %d 的持有格（max_amount=0）：原版仅从背包选择物品后调用，InputNum(1, 0) 的上限语义未确认，未执行" % id)

	# src: 29600 amount_use = InputNum("使用数量", 1, max_amount, 1)
	var amt_v: Variant = await ut.input_num("使用数量", 1, max_amount, true)
	if amt_v == null:
		if String(ut.last_error) != "":
			return _fail("数量输入界面不可用（InputNum 返回 null）：%s" % String(ut.last_error))
		# src: label_23 → amount_use == nil → 跳过效果/扣物品/SetS → label_34 return 1
		return _ret(1, "取消数量输入（InputNum 返回 nil）：原版 amount_use=nil，不调用 UseThingEffect、不扣物品、不写 SetS，返回 1")
	var amount: int = int(amt_v)

	# src: 29672 / 29625 UseThingEffect(id, usepersonid, amount)
	var eff: Variant = EffectScript.new()
	eff.setup(ut)
	var eff_res: Dictionary = await eff.run(id, pid, amount)
	if not bool(eff_res.get("ok", false)):
		return _fail("UseThingEffect(id=%d, personid=%d, amount=%d) 未执行：%s" % [id, pid, amount, String(eff_res.get("note", ""))])
	var r2: int = int(eff_res.get("value", 0))
	var eff_text: String = String(eff_res.get("text", ""))
	var notes: Array[String] = []

	# src: 29672-29680：r_2 == 1 → instruct_32(id, -amount) + WaitKey()；r_2 == 2 → instruct_32(id, -amount)
	if r2 == 1 or r2 == 2:
		var ins: Dictionary = ut.instruct(32, [id, -amount])
		if bool(ins.get("ok", false)):
			notes.append("instruct_32(%d, %d)：%s" % [id, -amount, String(ins.get("detail", ""))])
		else:
			notes.append("instruct_32(%d, %d) 失败：%s" % [id, -amount, String(ins.get("detail", ""))])
	if r2 == 1:
		await ut.wait_key(eff_text)
		var wait_err: String = String(ut.last_error)
		if wait_err != "":
			notes.append("WaitKey 展示失败（UI 不可用）：%s" % wait_err)

	# src: 29679 SetS(88, thingx, thingy, 2, tnum + amount_use)：无论 r_2 何值都会执行
	ut.ctx.set_s(88, thingx, thingy, 2, tnum + amount)
	notes.append("SetS(88, %d, %d, 2, %d)" % [thingx, thingy, tnum + amount])
	notes.append("对象=%s(%d)；UseThingEffect：%s" % [ut.ctx.person_name(pid), pid, String(eff_res.get("note", ""))])
	return _ret(1, "；".join(PackedStringArray(notes)))
