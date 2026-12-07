# 적 한 마리. 경로(칸 중심 좌표 목록)를 따라 이동하고, 끝에 닿으면 battle 에 알린다.
# 특수 능력 (StageDefs.ENEMIES 의 키): split 분열, heal 주변 회복, cc_immune 기절/감속 면역,
# shield 보호막, ring 주변 직원 기절, jam/jam_team/jam_amount 공속 방해,
# haste 주변 적 가속, dodge 회피, cloak 투명, dash 돌진, regen 자가 회복, bonus 놓쳐도 목숨 유지.
class_name Enemy
extends RefCounted

var type_id: String
var type: Dictionary
var battle  # Battle
var pos: Vector2
var max_hp: float
var hp: float
var pdef: float
var mdef: float
var speed_px: float
var size: float
var dead := false
var progress := 0.0  # 이동한 거리 (클수록 출구에 가깝다)
var stun_left := 0.0
var slow_left := 0.0
var slow_factor := 0.0
var hit_flash := 0.0
var hp_trail := 1.0  # 체력바에서 하얗게 남았다가 천천히 줄어드는 부분 (그리기 전용)
var max_shield := 0.0
var shield := 0.0
var ability_timer := 0.0  # 회복/전화벨 주기
var ability_flash := 0.0  # 능력을 쓴 직후 연출용 (그리기 전용)
var hold := 0.0           # 분열로 태어난 적이 겹치지 않게 잠깐 멈춰 있는 시간
var anchored := false     # 보스방 보스: 움직이지 않는다
var haste_left := 0.0     # 커피머신에게 받은 가속 남은 시간
var haste_factor := 0.0
var cloak_left := 0.0     # 빔프로젝터: 투명해서 공격받지 않는 남은 시간
var dash_left := 0.0      # 사무용 의자: 돌진 남은 시간
var miss_text_cd := 0.0   # '빗나감' 글자가 도배되지 않게
var _since_hit := 0.0
var _path_index := 0
var _bob := randf() * TAU


func _init(p_type_id: String, health: float, p_battle) -> void:
	type_id = p_type_id
	type = StageDefs.ENEMIES[type_id]
	battle = p_battle
	pos = battle.path[0]
	max_hp = health
	hp = health
	pdef = type.pdef
	mdef = type.mdef
	speed_px = type.speed * battle.cell
	size = battle.cell * 0.62 * type.scale
	max_shield = health * type.get("shield", 0.0)
	shield = max_shield
	ability_timer = type.get("interval", 0.0) * randf_range(0.5, 1.0)


## 보스방 보스: 그 자리에 서서 버틴다
func anchor(at: Vector2) -> void:
	pos = at
	anchored = true


## 분열로 생긴 적: 부모 자리에서 이어서 출발한다
func follow(parent: Enemy, delay: float) -> void:
	pos = parent.pos
	progress = parent.progress
	_path_index = parent._path_index
	hold = delay


func is_boss() -> bool:
	return type.boss


func is_cc_immune() -> bool:
	return type.get("cc_immune", false)


func is_cloaked() -> bool:
	return cloak_left > 0


func hp_ratio() -> float:
	return hp / max_hp


func shield_ratio() -> float:
	return shield / max_shield if max_shield > 0 else 0.0


func stun(duration: float) -> void:
	if is_cc_immune():
		return
	stun_left = maxf(stun_left, duration)


## factor 만큼 느리게 (0.4 = 40% 감속). 더 강한 감속이 우선한다
func slow(factor: float, duration: float) -> void:
	if is_cc_immune():
		return
	if factor >= slow_factor or slow_left <= 0:
		slow_factor = minf(factor, 0.9)
	slow_left = maxf(slow_left, duration)


func update(delta: float) -> void:
	if dead:
		return
	_bob += delta * 8.0
	hit_flash = maxf(0.0, hit_flash - delta)
	ability_flash = maxf(0.0, ability_flash - delta)
	_since_hit += delta
	if max_shield > 0 and shield < max_shield and _since_hit >= type.shield_delay:
		shield = minf(max_shield, shield + max_shield * type.shield_regen * delta)
	if type.has("regen") and hp < max_hp:
		hp = minf(max_hp, hp + max_hp * type.regen * delta)
	miss_text_cd = maxf(0.0, miss_text_cd - delta)
	cloak_left = maxf(0.0, cloak_left - delta)
	dash_left = maxf(0.0, dash_left - delta)
	if haste_left > 0:
		haste_left -= delta
		if haste_left <= 0:
			haste_factor = 0.0
	if slow_left > 0:
		slow_left -= delta
		if slow_left <= 0:
			slow_factor = 0.0
	if stun_left > 0:
		stun_left -= delta
		return
	_update_ability(delta)
	if anchored:
		return
	if hold > 0:
		hold -= delta
		return
	var boost := 1.0 + haste_factor
	if dash_left > 0:
		boost *= float(type.dash_speed)
	var step := speed_px * (1.0 - slow_factor) * boost * delta
	while step > 0 and not dead:
		var target: Vector2 = battle.path[_path_index]
		var distance := pos.distance_to(target)
		if distance <= step:
			pos = target
			progress += distance
			step -= distance
			_path_index += 1
			if _path_index >= battle.path.size():
				if battle.loop:  # 고리 맵: 처음 경유지로 돌아가 계속 돈다
					_path_index = 0
				else:
					dead = true
					battle.on_enemy_leaked(self)
		else:
			pos += (target - pos).normalized() * step
			progress += step
			step = 0


func _update_ability(delta: float) -> void:
	if not type.has("interval"):
		return
	ability_timer -= delta
	if ability_timer > 0:
		return
	ability_timer += type.interval
	ability_flash = 0.6
	var radius: float = type.get("radius", 0.0) * battle.cell
	if type.has("cloak"):
		cloak_left = type.cloak
		battle.on_enemy_ability(self)
	elif type.has("dash"):
		if not anchored:
			dash_left = type.dash
	elif type.has("haste"):
		for e: Enemy in battle.enemies:
			if not e.dead and e.pos.distance_to(pos) <= radius and not e.is_boss():
				e.haste_factor = maxf(e.haste_factor, type.haste)
				e.haste_left = maxf(e.haste_left, type.haste_time)
		battle.on_enemy_ability(self)
	elif type.has("heal"):
		# 자기 최대 체력의 일정 비율만큼 주변 적을 회복 (보스도 같은 양이라 보스를 과하게 살리지 않는다)
		var amount: float = max_hp * type.heal
		for e: Enemy in battle.enemies:
			if not e.dead and e.pos.distance_to(pos) <= radius and e.hp < e.max_hp:
				e.hp = minf(e.max_hp, e.hp + amount)
		battle.on_enemy_ability(self)
	elif type.has("ring"):
		for t: Tower in battle.towers:
			if t.center().distance_to(pos) <= radius:
				t.stun(type.ring)
		battle.on_enemy_ability(self)
	elif type.has("jam"):
		var team_filter := str(type.get("jam_team", ""))
		var amount := float(type.get("jam_amount", 0.45))
		for t: Tower in battle.towers:
			if team_filter != "" and t.team != team_filter:
				continue
			if t.center().distance_to(pos) <= radius:
				t.buff_speed(-amount, type.jam)
		battle.on_enemy_ability(self)


## 물리/마법 피해에 방어력 적용: 피해 x (1 - 방어/(방어+100)). 보호막이 먼저 막는다
func damage(physical: float, magic: float) -> void:
	if dead:
		return
	if type.has("dodge") and battle.rng.randf() < type.dodge:
		if miss_text_cd <= 0:
			miss_text_cd = 0.5
			battle.floating.emit("빗나감", pos + Vector2(0, -size * 0.6), UI.MUTED)
		return
	var p := physical * (1.0 - pdef / (pdef + 100.0))
	var m := magic * (1.0 - mdef / (mdef + 100.0))
	var raw := p + m
	hit_flash = 0.12
	_since_hit = 0.0
	if raw <= 0:
		return
	var absorbed := minf(shield, raw)
	shield -= absorbed
	var total := minf(raw - absorbed, hp) + absorbed
	hp = maxf(0.0, hp - (raw - absorbed))
	if total > 0:
		battle.on_enemy_damaged(self, total, m / raw)
	if hp <= 0:
		kill()


func kill() -> void:
	if dead:
		return
	dead = true
	hp = 0
	battle.on_enemy_killed(self)


func reduce_defense(physical_reduction: float, magic_reduction: float, duration: float) -> void:
	if dead:
		return
	# 실제로 깎인 양만 나중에 되돌린다
	var p := minf(physical_reduction, pdef)
	var m := minf(magic_reduction, mdef)
	pdef -= p
	mdef -= m
	battle.schedule(duration, func():
		pdef += p
		mdef += m)


## 그릴 때 쓰는 살짝 통통 튀는 오프셋
func bob_offset() -> float:
	return 0.0 if stun_left > 0 else sin(_bob) * size * 0.04
