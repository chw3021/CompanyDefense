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
var route: Array[Vector2]
var phase := 1
var max_hp: float
var hp: float
var spawn_index := 0
var boss_spawn_time := -1.0
var base_defense: Vector2
var _defense_factors: Array[Vector2] = []
var _physical_taken: float
var _magic_taken: float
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


const SIZE_FACTOR := 0.62
const BOSS_RING_FACTOR := 0.62


static func reaches_ring(distance_sq: float, radius: float, ring: float) -> bool:
	var reach := radius + ring
	return distance_sq <= reach * reach or is_equal_approx(distance_sq, reach * reach)


func within_range(origin: Vector2, radius: float) -> bool:
	var distance_sq := pos.distance_squared_to(origin)
	if anchored:
		return reaches_ring(distance_sq, radius, size * BOSS_RING_FACTOR)
	return distance_sq <= radius * radius


func _init(p_type_id: String, health: float, p_battle, index := 0) -> void:
	type_id = p_type_id
	type = StageDefs.ENEMIES[type_id]
	battle = p_battle
	route = battle.path
	pos = route[0]
	max_hp = health
	hp = health
	spawn_index = index
	if is_boss():
		boss_spawn_time = battle.game_time()
	var defense := StageDefs.defenses(type, index)
	if not is_boss():
		defense.x += float(battle.def.get("armor", 0.0))
	set_base_defense(defense)
	speed_px = type.speed * battle.cell
	size = battle.cell * SIZE_FACTOR * type.scale
	max_shield = health * type.get("shield", 0.0)
	shield = 0.0 if battle.order_active.has("outage") else max_shield
	var delay: float = battle.rng.randf_range(0.5, 1.0) if battle.audit_week else randf_range(0.5, 1.0)
	ability_timer = type.get("interval", 0.0) * delay


## 보스방 보스: 그 자리에 서서 버틴다
func anchor(at: Vector2) -> void:
	pos = at
	anchored = true


## 분열로 생긴 적: 부모 자리에서 이어서 출발한다
func follow(parent: Enemy, delay: float) -> void:
	route = parent.route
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
	if battle.order_active.has("meeting"):
		return
	if max_shield > 0 and shield < max_shield and _since_hit >= type.shield_delay and not battle.order_active.has("outage"):
		shield = minf(max_shield, shield + max_shield * type.shield_regen * delta)
	if type.has("regen") and hp < max_hp and not battle.order_active.has("outage"):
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
		var target: Vector2 = route[_path_index]
		var distance := pos.distance_to(target)
		if distance <= step:
			pos = target
			progress += distance
			step -= distance
			_path_index += 1
			if _path_index >= route.size():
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
	if type_id == "boss_chairman" and phase < 3:
		return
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
		if battle.order_active.has("outage"):
			return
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


## 방어력 20까지 1당 0.8%p. 경계에서 값과 기울기가 이어지도록 로그의 폭을 정한다.
const LINEAR_END := 20.0
const LINEAR_RATE := 0.008
const LOG_SCALE := 0.26
const MAX_MITIGATION := 0.85
const MAX_AMPLIFICATION := 0.5
const MAX_SHRED := 0.95


static func damage_reduction(defense: float) -> float:
	if defense < 0.0:
		return MAX_AMPLIFICATION * defense / (MAX_AMPLIFICATION / LINEAR_RATE - defense)
	if defense <= LINEAR_END:
		return LINEAR_RATE * defense
	var extra := LOG_SCALE * log(1.0 + (defense - LINEAR_END) * LINEAR_RATE / LOG_SCALE)
	return minf(MAX_MITIGATION, LINEAR_RATE * LINEAR_END + extra)


func set_base_defense(value: Vector2) -> void:
	base_defense = value
	_refresh_defense()


## 상한 적용 전의 효과들을 보존해 만료 순서에 관계없이 남은 효과만 적용한다.
func _refresh_defense() -> void:
	var factor := Vector2.ONE
	for f in _defense_factors:
		factor *= f
	# 비율 감소는 양수 방어력에만 적용한다.
	pdef = base_defense.x * maxf(1.0 - MAX_SHRED, factor.x) if base_defense.x > 0 else base_defense.x
	mdef = base_defense.y * maxf(1.0 - MAX_SHRED, factor.y) if base_defense.y > 0 else base_defense.y
	_physical_taken = 1.0 - damage_reduction(pdef)
	_magic_taken = 1.0 - damage_reduction(mdef)


func add_defense_factor(factor: Vector2) -> void:
	_defense_factors.append(factor)
	_refresh_defense()


func remove_defense_factor(factor: Vector2) -> void:
	_defense_factors.erase(factor)
	_refresh_defense()


## 물리/마법 피해를 각각 보정한 뒤 보호막부터 차감한다.
func damage(physical: float, magic: float, source_id := "", basic := false) -> void:
	if dead:
		return
	if type.has("dodge") and battle.rng.randf() < type.dodge:
		if miss_text_cd <= 0:
			miss_text_cd = 0.5
			battle.floating.emit("빗나감", pos + Vector2(0, -size * 0.6), UI.MUTED)
		return
	var p := physical * _physical_taken
	var m := magic * _magic_taken
	var raw := p + m
	if is_boss() and battle.cooperation.active.has("board"):
		raw *= 1.2
		m *= 1.2
	hit_flash = 0.12
	_since_hit = 0.0
	if raw <= 0:
		return
	var absorbed := minf(shield, raw)
	shield -= absorbed
	var total := minf(raw - absorbed, hp) + absorbed
	hp = maxf(0.0, hp - (raw - absorbed))
	if total > 0:
		battle.on_enemy_damaged(self, total, m / raw, source_id)
		if basic and m > 0 and battle.cooperation.active.has("digital"):
			battle.spread_magic(self, total * m / raw, source_id)
	if hp <= 0:
		kill(source_id)
	elif type_id == "boss_chairman":
		_update_phase()


func _update_phase() -> void:
	var next := 3 if hp_ratio() <= 1.0 / 3.0 else (2 if hp_ratio() <= 2.0 / 3.0 else 1)
	if next <= phase:
		return
	phase = next
	if phase == 2:
		set_base_defense(Vector2(15, 105))
		battle.floating.emit("2단계 / 물리 공격 유리", pos, UI.WARN)
	else:
		set_base_defense(Vector2(38, 38))
		ability_timer = 0.0
		battle.floating.emit("3단계 / 공격 속도 방해", pos, UI.DANGER)
	battle.hud_changed.emit()


func kill(source_id := "") -> void:
	if dead:
		return
	dead = true
	hp = 0
	battle.on_enemy_killed(self, source_id)


func reduce_defense(physical_ratio: float, magic_ratio: float, duration: float, source_id := "") -> void:
	if dead or duration <= 0:
		return
	var factor := Vector2.ONE - Vector2(physical_ratio, magic_ratio).clamp(Vector2.ZERO, Vector2.ONE)
	add_defense_factor(factor)
	if source_id != "":
		battle.staff_stats[source_id].defense_debuffs += 1
	battle.schedule_effect("defense_ratio", [self], duration, factor.x, factor.y)


## 그릴 때 쓰는 살짝 통통 튀는 오프셋
func bob_offset() -> float:
	return 0.0 if stun_left > 0 else sin(_bob) * size * 0.04
