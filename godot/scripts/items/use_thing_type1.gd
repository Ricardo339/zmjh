extends RefCounted
## UseThing_Type1（装备）（src: dream_v2_zh.lua:28558-28672）
##
## 流程：提示「谁要配备X?」→ SelectTeamMenu 选人 → CanUseThing 判定 → 按装备类型写装备槽：
##   装备类型 0 = 兵器（武器 / 副手，左右互搏时让玩家选主手或副手）
##   装备类型 1 = 防具        装备类型 2 = 辅助装备
## 并维护 JY.Thing[id]["使用人"] 与换下装备的「使用人 = -1」。
## 原版的 NetAction 联机分支（CC.NetBattle == 1）未接线，本工程没有联机模式，直接跳过。

var ut: Variant

func setup(host: Variant) -> void:
	ut = host

func run(id: int) -> Dictionary:
	var name: String = ut.thing_name(id)
	await ut.draw_box("谁要配备%s?" % name)
	var r: Variant = await ut.select_team_menu()
	if r == null:
		return {"ok": false, "value": 0, "note": "选人界面不可用：%s" % ut.last_error}
	if int(r) <= 0:
		return {"ok": true, "value": 0, "note": "取消配备（SelectTeamMenu 返回 %d）" % int(r)}
	var pid: int = ut.ctx.party_at(int(r))
	if pid < 0:
		return {"ok": false, "value": 0, "note": "队伍第 %d 槽为空" % int(r)}
	var plan := equipment_plan(id, pid)
	if not bool(plan.get("value", false)):
		# src: 28667：原版固定文案「此人不适合配备此物品」；未移植/缺数据时保留诊断 note。
		var wait_txt := "此人不适合配备此物品" if bool(plan.get("ok", false)) else String(plan.get("note", "此人不适合配备此物品"))
		await ut.wait_key(wait_txt)
		return plan
	var hand := "武器"
	if bool(plan.get("choose_hand", false)):
		var r2: Variant = await ut.msgbox("请选择", "你已学会左右互搏，*请选择用哪只手使用武器？",
			["主手", "副手"], 2, pid)
		if r2 == null:
			return {"ok": false, "value": 0, "note": "左右互搏选择框不可用：%s" % ut.last_error}
		if int(r2) != 1:
			hand = "副手"
	return equip_for_person(id, pid, hand)

## 先判定资格和是否需要手位选择，界面取消时尚未修改装备。
func equipment_plan(id: int, pid: int) -> Dictionary:
	var can: Dictionary = ut.can_use_thing(id, pid)
	if not bool(can.get("ok", false)):
		return {"ok": false, "value": 0, "note": "适用判定未移植：%s" % str(can.get("why", ""))}
	if not bool(can.get("value", false)):
		return {"ok": true, "value": 0, "note": "此人不适合配备此物品（CanUseThing = false）"}
	var slot_type: int = ut.thing_int(id, "装备类型", -1)
	var choose_hand := false
	if slot_type == 0:
		var dw: Dictionary = ut.double_weapon(pid)
		if not bool(dw.get("ok", false)):
			return {"ok": false, "value": 0, "note": "左右互搏判定未移植：%s" % str(dw.get("why", ""))}
		choose_hand = bool(dw.get("value", false))
	return {"ok": true, "value": 1, "slot_type": slot_type, "choose_hand": choose_hand}

## 地图和战斗共用装备转移。返回实际写入的装备槽，供战斗同步单位副本。
func equip_for_person(id: int, pid: int, hand: String = "武器") -> Dictionary:
	var plan := equipment_plan(id, pid)
	if not bool(plan.get("value", false)):
		return plan
	var slot_type := int(plan.get("slot_type", -1))
	var changes: Dictionary = {}
	var prev_user: int = ut.thing_int(id, "使用人", -1)
	if slot_type in [0, 1, 2]:
		var slot: String = ["武器", "防具", "辅助装备"][slot_type]
		var prev_slot := slot
		if slot_type == 0:
			if prev_user >= 0 and ut.pget(prev_user, "武器", -1) != id and ut.pget(prev_user, "副手", -1) == id:
				prev_slot = "副手"
			if bool(plan.get("choose_hand", false)) and hand == "副手":
				slot = "副手"
		if prev_user >= 0:
			_set_slot(changes, prev_user, prev_slot, -1)
		var old: int = ut.pget(pid, slot, -1)
		if old >= 0:
			ut.set_thing_int(old, "使用人", -1)
		_set_slot(changes, pid, slot, id)
	ut.set_thing_int(id, "使用人", pid)
	return {"ok": true, "value": 1, "slot_type": slot_type, "changes": changes,
		"note": "「%s」已配备给 %s" % [ut.thing_name(id), ut.ctx.person_name(pid)]}

func _set_slot(changes: Dictionary, pid: int, slot: String, value: int) -> void:
	ut.pset(pid, slot, value)
	if not changes.has(pid):
		changes[pid] = {}
	changes[pid][slot] = value
