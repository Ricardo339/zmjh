extends RefCounted

## 原版 unnamed（94145–94880）的 CLASSIC 分支。先选武功，再比较各站位的
## 攻击分，只有达到最高分一半的站位才会叠加 GetMovePoint 的队形分。
const Rules = preload("res://scripts/battle/battle_rules.gd")
const DIRS := [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP,
		Vector2i(1,1), Vector2i(-1,1), Vector2i(1,-1), Vector2i(-1,-1)]

static func applies(actor: Dictionary, difficulty: int) -> bool:
	# GetCurrentAIProfile 94414–94436
	return difficulty < 3 or int(actor.get("raw_props", {}).get("资质", 70)) < 70 or (
			int(actor.get("hurt_deg", 0)) > 80 and int(actor.get("poison_deg", 0)) > 80)

static func choose(scene: Variant, actor: Dictionary, skills: Array, reach: Dictionary) -> Dictionary:
	var size: int = scene.WAR_SIZE
	if not actor.get("alive",false) or not scene._in_war_bounds(actor.cell):
		return {}
	var occupied := PackedInt32Array()
	occupied.resize(size * size)
	var foes := {}
	var balance := 0
	for u in scene.units:
		if not u.alive or not scene._in_war_bounds(u.cell):
			continue
		var here: Vector2i = u.cell
		var ally: bool = u.team == actor.team
		if not ally:
			foes[here] = u
		balance += 1 if ally else -1
		occupied[here.y * size + here.x] = 2 if here == actor.cell else (1 if ally else -1)
	if foes.is_empty():
		return {}
	var origins: Array = [actor.cell]
	for cell: Vector2i in reach:
		if scene._in_war_bounds(cell) and occupied[cell.y * size + cell.x] == 0:
			origins.append(cell)
	var probe := actor.duplicate()
	var options: Array[Dictionary] = []
	var preferred := int(actor.get("raw_props", {}).get("优先使用", 0)) if actor.get("is_party",false) else 0
	for idx in skills:
		scene._apply_unit_skill(probe, idx)
		var sk: Dictionary = probe.skill_dict
		var lv := int(probe.skill_level)
		var power := Rules.resolved_skill_power(probe, sk, lv, scene._event_base(),
				{"preview":true, "weather":int(scene._head.get("天气",-1))}) if not sk.is_empty() else 0
		var table_level := mini(lv,10)
		var length := Rules.skill_jy_int(sk,"移动范围%d" % table_level) + maxi(0, Rules.skill_jy_int(sk,"杀伤范围%d" % table_level))
		options.append({"idx":idx, "power":power, "bonus":length * (20 if balance < 0 else 10),
				"priority":preferred > 0 and preferred == int(probe.skill_id)})
	while not options.is_empty():
		var selection := _skill_index(options)
		var skill: Dictionary = options.pop_at(selection)
		scene._apply_unit_skill(probe, skill.idx)
		probe.cell = actor.cell
		var result := _placement(scene, probe, origins, occupied, foes, int(skill.power))
		if not result.is_empty():
			if probe.has("lbys"):
				result.lbys = probe.lbys
			result.skill_idx = skill.idx
			return result
	return {}

## War_AutoFight 118714 和 War_AutoSelectWugong 117314–117405。可用招式已由战斗场景过滤。
static func _skill_index(options: Array[Dictionary]) -> int:
	if options.size() == 1:
		return 0
	var strongest := 0
	for i in options.size():
		if options[i].priority:
			return i
		strongest = maxi(strongest, int(options[i].power))
	var total := 0
	var weights := PackedInt32Array()
	for skill in options:
		var power := int(skill.power)
		if power > 0 and (power >= 1000 or power * 10 >= strongest * 7):
			total += power + int(skill.bonus)
		weights.append(total)
	if total > 0:
		var roll := randi_range(0,total - 1)
		for i in weights.size():
			if roll < weights[i]:
				return i
	return 0

static func _placement(scene: Variant, probe: Dictionary, origins: Array, occupied: PackedInt32Array,
		foes: Dictionary, power: int) -> Dictionary:
	var profile: Dictionary = scene._skill_range_info(probe)
	var weights := {}
	# WarDrawAtt(flag=2) 150007–150035，满血普通目标通常值 10 分，不调用伤害及随机判定。
	for cell in foes:
		var foe: Dictionary = foes[cell]
		var hp := int(foe.hp)
		var bonus := 2 if hp * 6 < power else (1 if hp * 3 < power else 0)
		weights[cell] = 2 * (5 + int(bonus * int(foe.get("mp_max",0)) / 500.0))
	var highest := 0
	var candidates: Array[Dictionary] = []
	var cached := {}
	var reverse := _square_scores(scene,profile,origins,weights,cached)
	var directional := _direction_scores(scene,probe,profile,weights)
	for origin: Vector2i in origins:
		if not reverse.is_empty():
			var attack := int(reverse.get(origin,0))
			if attack > 0:
				highest = maxi(highest,attack)
				candidates.append({"cell":origin, "attack":attack})
			continue
		probe.cell = origin
		var best := 0
		var target := Vector2i.ZERO
		for aim: Vector2i in _aims(scene,probe,profile):
			var score := int(cached.get(aim,-1))
			# 94591–94597。剑、刀等方向招式随站位改变，同一瞄准格也必须重算。
			if not directional.is_empty():
				score = int(directional[aim-origin].get(origin,0))
			elif score < 0 or int(profile.shape) > 9:
				score = 0
				for hit in scene._compute_aoe_cells(probe, aim, profile):
					score += int(weights.get(hit,0))
				cached[aim] = score
			if score > best:
				best = score
				target = aim
		if best > 0:
			highest = maxi(highest,best)
			candidates.append({"cell":origin,"target_cell":target,"attack":best})
	var winners: Array[Dictionary] = []
	var top := -1000000
	var approach: bool = probe.team == "ally" or scene._battle_war_id == 128
	for candidate in candidates:
		if int(candidate.attack) * 2 < highest:
			continue
		var position := move_point(candidate.cell, scene._war_build, occupied, scene.WAR_SIZE, approach)
		var total := int(candidate.attack) + position
		if total > top:
			top = total
			winners.clear()
		if total == top:
			candidate.score = total
			winners.append(candidate)
	if winners.is_empty():
		return {}
	# 94855–94867 同分才掷两面骰，逐个比较第一位。
	var selected := winners[0]
	for i in range(1,winners.size()):
		if randi_range(1,2) == 2:
			selected = winners[i]
	if not reverse.is_empty():
		# 最后对胜出站位正向遍历一次，保留原版平分时的选点顺序。
		probe.cell = selected.cell
		for aim in _aims(scene,probe,profile):
			if cached.get(aim,0) == selected.attack:
				selected.target_cell = aim
				break
		if not selected.has("target_cell"):
			return {}
	return selected

## 相邻方向招式只需生成八次相对覆盖格。按敌人位置反推能命中的站位，
## 方向随站位变化的格子仍分别计分。附加扫击或超大范围用通用路径。
static func _direction_scores(scene: Variant, probe: Dictionary, profile: Dictionary, weights: Dictionary) -> Dictionary:
	if not profile.directional or profile.cast_range != 1 or profile.move not in [2,3]:
		return {}
	if probe.has("tszs") or probe.has("ryzs") or probe.has("dbzt"):
		return {}
	var size: int = scene.WAR_SIZE
	if maxi(maxi(profile.a,profile.b),maxi(profile.c,profile.d)) * 6 >= size:
		return {}
	var center := Vector2i.ONE * (size >> 1)
	var by_direction := {}
	for i in (8 if profile.move == 3 else 4):
		var direction: Vector2i = DIRS[i]
		var scores := {}
		for hit in Rules.range_cells(center,center+direction,profile,size):
			var offset := hit - center
			for foe: Vector2i in weights:
				var origin := foe - offset
				scores[origin] = int(scores.get(origin,0)) + int(weights[foe])
		by_direction[direction] = scores
	return by_direction

## 远程小方阵的落点和施法方向无关。对能覆盖敌人的少量中心反向扩展，
## 避免每个候选站位各遍历上千格。边缘和非对称形状仍使用通用路径。
static func _square_scores(scene: Variant, profile: Dictionary, origins: Array, weights: Dictionary, cached: Dictionary) -> Dictionary:
	if profile.shape != 3 or profile.a != profile.b or profile.move != 0 or profile.cast_range < 8 or not profile.self_ok:
		return {}
	var size: int = scene.WAR_SIZE
	var radius: int = profile.a
	if weights.size() * (2 * radius + 1) * (2 * radius + 1) >= origins.size():
		return {}
	var buildings: PackedInt32Array = scene._war_build
	var interior := Rect2i(1,1,size-2,size-2)
	for cell: Vector2i in origins:
		var idx := cell.y * size + cell.x
		if not interior.has_point(cell) or (idx < buildings.size() and buildings[idx] > 0):
			return {}
	for foe: Vector2i in weights:
		for x in range(foe.x-radius,foe.x+radius+1):
			for y in range(foe.y-radius,foe.y+radius+1):
				var cell := Vector2i(x,y)
				var idx := y * size + x
				if interior.has_point(cell) and (idx >= buildings.size() or buildings[idx] <= 0):
					cached[cell] = int(cached.get(cell,0)) + int(weights[foe])
	var scores := {origins[0]:0}
	for aim in cached:
		var score := int(cached[aim])
		for origin in _area_aims(aim,profile.cast_range,true,buildings,size):
			scores[origin] = maxi(int(scores.get(origin,0)),score)
	return scores

static func _aims(scene: Variant, probe: Dictionary, profile: Dictionary) -> Array:
	var start: Vector2i = probe.cell
	var r := int(profile.cast_range)
	if profile.move in [0,1]:
		# 94509 只遍历前 len 层，避免为每个站位构建两倍半径的选格字典。
		return _area_aims(start, r, bool(profile.self_ok), scene._war_build, scene.WAR_SIZE)
	var legal: Dictionary = scene._compute_attack_cells(probe, profile)
	var out := []
	# 94523–94580，平分时保留原版方向次序。
	var diagonal: bool = profile.move == 3
	for i in (8 if diagonal else 4):
		for step in range(1, 2 if diagonal else r + 1):
			var next: Vector2i = start + DIRS[i] * step
			if not legal.has(next):
				break
			if diagonal:
				if next.x <= 0 or next.y <= 0 or next.x >= scene.WAR_SIZE - 1 or next.y >= scene.WAR_SIZE - 1:
					continue
				var index: int = next.y * scene.WAR_SIZE + next.x
				var tile := int(scene._war_earth[index]) >> (1 if scene._war_div2 else 0) if index < scene._war_earth.size() else 0
				if scene._water_ids.has(tile) or (index < scene._war_build.size() and scene._war_build[index] > 0):
					continue
			out.append(next)
	return out

## 94477–94522。选点和队形评分均用原版四邻顺序，水面与人物不挡路径。
static func _area_aims(origin: Vector2i, radius: int, self_ok: bool, buildings: PackedInt32Array, size: int) -> Array:
	var start := origin.y * size + origin.x
	var queue: Array[int] = [start]
	var out: Array[Vector2i] = []
	if self_ok:
		out.append(origin)
	if radius <= 0:
		return out
	var visited := PackedByteArray()
	visited.resize(size * size)
	visited[start] = 1
	var offsets := PackedInt32Array([1,-1,size,-size])
	var cursor := 0
	for distance in radius:
		var end := queue.size()
		if cursor == end:
			break
		while cursor < end:
			var here := queue[cursor]
			cursor += 1
			for offset in offsets:
				var nxt := here + offset
				if nxt < size or nxt >= size * (size - 1) or visited[nxt] != 0:
					continue
				visited[nxt] = 1
				var x := nxt % size
				if x == 0 or x == size - 1 or (nxt < buildings.size() and buildings[nxt] > 0):
					continue
				queue.append(nxt)
				@warning_ignore("integer_division")
				out.append(Vector2i(x, nxt / size))
	return out

## 165281–165346：无招时走避。先按最近敌人的距离筛选，再加队形分。
## 原版扫描顺序为 X 在外、Y 在内。两轮比较均严格大于才交换。
static func escape_cell(scene: Variant, actor: Dictionary, reach: Dictionary) -> Vector2i:
	var start: Vector2i = actor.cell
	if int(actor.get("stamina", 0)) <= 5 or reach.is_empty():
		return start
	var size: int = scene.WAR_SIZE
	var occupied := PackedInt32Array()
	occupied.resize(size * size)
	var enemies: Array[Vector2i] = []
	for u in scene.units:
		if not u.alive or not scene._in_war_bounds(u.cell):
			continue
		var same: bool = u.team == actor.team
		if not same:
			enemies.append(u.cell)
		occupied[u.cell.y * size + u.cell.x] = 2 if u.cell == start else (1 if same else -1)
	if enemies.is_empty():
		return start
	var cells := reach.keys()
	if not reach.has(start):
		cells.append(start)
	cells.sort()
	var ranked: Array[Dictionary] = []
	for cell: Vector2i in cells:
		var dist := size * 2
		for foe in enemies:
			dist = mini(dist, absi(cell.x - foe.x) + absi(cell.y - foe.y))
		ranked.append({"cell":cell, "dist":dist})
	var best := start
	var score := -1000000
	for i in ranked.size():
		for j in range(i + 1, ranked.size()):
			if ranked[j].dist > ranked[i].dist:
				var temp := ranked[i]
				ranked[i] = ranked[j]
				ranked[j] = temp
		var candidate := ranked[i]
		if candidate.dist * 2 < ranked[0].dist:
			break
		var value := int(candidate.dist) * 5 + move_point(candidate.cell, scene._war_build, occupied, size, false)
		if value > score:
			score = value
			best = candidate.cell
	return best


## 183119–183134：先用 flag=1 选寻路距离最近的敌人。人物和水面不挡这一步。
## 95003–95048：实际走法按 flag=0 扩展至100格，不能穿人、穿水或越过敌方控制区。
static func approach_path(scene: Variant, actor: Dictionary, steps: int) -> Array:
	if steps <= 0:
		return []
	var start: Vector2i = actor.cell
	var size: int = scene.WAR_SIZE
	var occupied := {}
	var enemy_zone := {}
	var foes: Array[Vector2i] = []
	for u in scene.units:
		if not u.alive or not scene._in_war_bounds(u.cell):
			continue
		occupied[u.cell] = true
		if u.team != actor.team:
			foes.append(u.cell)
			for i in 4:
				enemy_zone[u.cell + DIRS[i]] = true
	if foes.is_empty():
		return []
	var target := Vector2i(-1,-1)
	var reachable := {}
	for pass_idx in 2:
		var queue: Array[Vector2i] = [start]
		var distance := {start:0}
		var cursor := 0
		while cursor < queue.size():
			var c := queue[cursor]
			cursor += 1
			var next := int(distance[c]) + 1
			if next > 100:
				break
			for i in 4:
				var dst: Vector2i = c + DIRS[i]
				if distance.has(dst) or dst.x <= 0 or dst.y <= 0 or dst.x >= size-1 or dst.y >= size-1:
					continue
				if pass_idx == 0:
					var idx := dst.y * size + dst.x
					if (idx < scene._war_build.size() and scene._war_build[idx] > 0) or (idx < scene._war_blocked.size() and scene._war_blocked[idx] != 0):
						continue
				elif occupied.has(dst) or scene._is_war_blocked(dst):
					continue
				distance[dst] = next
				if pass_idx == 0 or not enemy_zone.has(dst):
					queue.append(dst)
		if pass_idx == 0:
			# 183121–183129：全部不可达（255）时保留首位存活敌人。
			var nearest := 256
			for foe in foes:
				var cost := int(distance.get(foe, 255))
				if cost < nearest:
					target = foe
					nearest = cost
		else:
			reachable = distance
	var min_dest := size * 2
	var dest := start
	var cells := reachable.keys()
	cells.sort()
	for c: Vector2i in cells:
		var md := absi(c.x-target.x) + absi(c.y-target.y)
		if md < min_dest or (md == min_dest and Rules.rnd(2) == 0):
			min_dest = md
			dest = c
	# 退回本回合步数，保留原版的左、右、上、下回溯顺序。
	var path: Array = []
	for d in range(int(reachable[dest]), 0, -1):
		if d <= steps:
			path.push_front(dest)
		for offset in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if reachable.get(dest + offset, -1) == d - 1:
				dest += offset
				break
	return path

## GetMovePoint / MY_CalMoveStep 95051–95100、War_FindNextStep 168379–168478。
## 16 步按右左下上扩展，建筑挡路，人物与水面不挡。遇到本人的原始格时，
## 只跳过该距离余下格的评分，后续层仍需完整扩展。
static func move_point(origin: Vector2i, buildings: PackedInt32Array, occupied: PackedInt32Array,
		size: int, approach: bool) -> int:
	if origin.x < 0 or origin.y < 0 or origin.x >= size or origin.y >= size or occupied.size() < size * size:
		return 0
	var start := origin.y * size + origin.x
	var queue: Array[int] = [start]
	var visited := PackedByteArray()
	visited.resize(size * size)
	visited[start] = 1
	var offsets := PackedInt32Array([1,-1,size,-size])
	var cursor := 0
	var points := 0
	for distance in range(1,17):
		var end := queue.size()
		if cursor == end:
			break
		var skip := false
		while cursor < end:
			var here := queue[cursor]
			cursor += 1
			for offset in offsets:
				var nxt := here + offset
				if nxt < size or nxt >= size * (size - 1) or visited[nxt] != 0:
					continue
				visited[nxt] = 1
				var x := nxt % size
				if x == 0 or x == size - 1 or (nxt < buildings.size() and buildings[nxt] > 0):
					continue
				queue.append(nxt)
				if skip:
					continue
				match occupied[nxt]:
					2: skip = true
					1: points += distance * 2 - 26
					-1: points += 26 - distance if approach else distance - 17
	return points

