# 배치된 직원(타워) 한 명. 공격 대상 찾기, 공격 모션, 스킬, 버프를 관리한다.
class_name Tower
extends RefCounted

## 기본 사거리(칸)로 공격 방식을 정한다. 사거리가 늘어도 근접 직원은 그대로 유지한다.
const RANGED_THRESHOLD := 4.0

var id: String          # tower_dv1
var data: Dictionary    # gamedata 의 타워 정보
var battle: Battle
var cell: Vector2i
var name: String
var team: String
var grade: int
var attack_type: String

# 레벨/취미/장비가 반영된 기본 능력치 (팀 업그레이드, 버프 제외)
var base_physical: float
var base_magic: float
var base_speed: float
var base_range: float
# 현재 능력치
var range_px: float
var physical := 0.0
var magic := 0.0
var attack_speed := 1.0
var attack_buff := 0.0
var speed_buff := 0.0
var cooldown_reduction := 0.0

var target: Enemy
var skill: Skill
var attack_cooldown := 0.0
var attacking := false
var attack_elapsed := 0.0
var attack_duration := 0.0
var spawn_anim := 0.0   # 배치 직후 튀어나오는 연출
var buff_glow := 0.0
var stun_left := 0.0    # 전화기 벨소리에 통화 중 (공격도 스킬도 못 한다)
var reposition_cd := 0  # 자리 이동 남은 웨이브/라운드 수
var locked := false  # 잠근 직원도 배치는 바꿀 수 있다.
var in_startup := false
var in_project := false


func _init(p_id: String, template: Dictionary, p_battle, p_cell: Vector2i) -> void:
	id = p_id
	data = GameData.towers[id]
	battle = p_battle
	cell = p_cell
	name = data.towerName
	team = data.team
	grade = int(data.towerGrade)
	attack_type = data.attackType
	base_physical = template.physical
	base_magic = template.magic
	base_speed = template.speed
	base_range = float(data.towerAttackRange)
	skill = Skill.new(GameData.skill_for_tower(data), battle, template.cooldown_mult)
	spawn_anim = 1.0
	recalculate()


## 레벨, 취미/장비 보너스가 반영된 기본 능력치 (스테이지 시작 시 직원별로 한 번 계산)
static func make_template(tower_id: String, level: int, bonus: Dictionary) -> Dictionary:
	var d: Dictionary = GameData.towers[tower_id]
	var level_mult := 1.0 + float(d.towerAttackMult) * (level - 1)
	return {
		"physical": float(d.towerPhysicalAttack) * level_mult * bonus.physical,
		"magic": float(d.towerMagicAttack) * level_mult * bonus.magic,
		"speed": float(d.towerAttackSpeed) * bonus.speed,
		"cooldown_mult": bonus.cooldown,
	}


func center() -> Vector2:
	return battle.cell_center(cell)


func can_merge_with(other: Tower) -> bool:
	return other != null and other != self and grade < GameData.MAX_GRADE \
			and not locked and not other.locked and other.id == id and other.grade == grade


## 보스가 회의실 중앙에 있을 때의 기본 공격 사거리. 공격 대상 판정과 같은 거리식을 쓴다.
func reaches_boss_from(desk: Vector2i) -> bool:
	return battle.has_boss_room and Enemy.reaches_ring(
			battle.cell_center(desk).distance_squared_to(battle.boss_room), range_px, battle.boss_ring_radius())


## 모든 직원 책상 이동/자리 교체 가능 (쿨만 등급별로 다름)
func can_reposition() -> bool:
	return grade >= GameData.MOVE_MIN_GRADE and reposition_cd <= 0


func can_ever_reposition() -> bool:
	return grade >= GameData.MOVE_MIN_GRADE


## 팀 강화, 일시 버프와 사내 정책을 기본 능력치에 한 번씩 반영한다.
func recalculate() -> void:
	var team_mult: float = battle.team_multiplier(team)
	physical = base_physical * team_mult * (1.0 + attack_buff)
	magic = base_magic * team_mult * (1.0 + attack_buff)
	attack_speed = base_speed * maxf(0.1, 1.0 + speed_buff)
	if in_project:
		physical *= 1.2
		magic *= 1.2
	if in_startup:
		attack_speed *= 1.25
	if battle.order_active.has("overtime"):
		attack_speed *= 2.0
	if battle.has_policy("short_week"):
		physical *= Battle.Policies.SHORT_ATTACK
		magic *= Battle.Policies.SHORT_ATTACK
		attack_speed *= Battle.Policies.SHORT_SPEED
	if battle.has_policy("dev_invest"):
		if team == "dv":
			magic *= Battle.Policies.DEV_MAGIC
		elif team == "sl":
			physical *= Battle.Policies.SALES_ATTACK
			magic *= Battle.Policies.SALES_ATTACK
	range_px = (base_range + (Battle.Policies.REMOTE_RANGE if battle.has_policy("remote") else 0.0)) * battle.cell
	var cooldown_mult := 1.0 - cooldown_reduction
	if battle.has_policy("focus"):
		cooldown_mult *= Battle.Policies.FOCUS_COOLDOWN
	skill.cooldown = skill.base_cooldown * maxf(0.3, cooldown_mult)


func buff_attack(mult: float, duration: float) -> void:
	attack_buff += mult
	buff_glow = maxf(buff_glow, duration)
	recalculate()
	battle.schedule_effect("attack_buff", [self], duration, mult)


func buff_speed(mult: float, duration: float, source_id := "") -> void:
	speed_buff += mult
	if source_id != "" and mult > 0.0:
		battle.staff_stats[source_id].speed_buffs += 1
	buff_glow = maxf(buff_glow, duration)
	recalculate()
	battle.schedule_effect("speed_buff", [self], duration, mult)


func buff_cooldown(mult: float, duration: float) -> void:
	cooldown_reduction += mult
	recalculate()
	battle.schedule_effect("cooldown_reduction", [self], duration, mult)


func _find_target() -> Enemy:
	var best: Enemy = null
	var best_value := -INF
	var c := center()
	var mode: String = battle.target_mode if battle.target_mode != "auto" else attack_type
	var radius_sq := range_px * range_px
	var share := battle.order_active.has("delegate")
	for enemy: Enemy in battle.enemies:
		var distance_sq := enemy.pos.distance_squared_to(c)
		if enemy.anchored:
			if not Enemy.reaches_ring(distance_sq, range_px, enemy.size * Enemy.BOSS_RING_FACTOR):
				continue
		elif distance_sq > radius_sq:
			continue
		if not battle.can_target(enemy):
			continue
		if share and best != null and not best.is_boss() and enemy.is_boss():
			continue
		var value: float
		match mode:
			"furthest":
				value = enemy.progress
			"strongest":
				value = enemy.hp
			"weakest":
				value = -enemy.hp
			"boss":
				value = (100000.0 if enemy.is_boss() else 0.0) + enemy.progress
			_:
				value = -distance_sq
		if best == null or value > best_value or (share and best.is_boss() and not enemy.is_boss()):
			best_value = value
			best = enemy
	return best


func _in_range(enemy: Enemy) -> bool:
	return enemy != null and battle.can_target(enemy) and enemy.within_range(center(), range_px)


func stun(duration: float) -> void:
	stun_left = maxf(stun_left, duration)
	attacking = false


func update(delta: float) -> void:
	spawn_anim = maxf(0.0, spawn_anim - delta * 4.0)
	buff_glow = maxf(0.0, buff_glow - delta)
	attack_cooldown -= delta
	skill.update(delta)
	if stun_left > 0:
		stun_left -= delta
		return
	if attacking:
		attack_elapsed += delta
		if attack_elapsed >= attack_duration:
			attacking = false
			_resolve_attack()
			if target == null:
				return
	elif attack_cooldown <= 0:
		target = _find_target()
		if target == null:
			return
		attack_cooldown = 1.0 / attack_speed
		attack_duration = attack_cooldown * 0.5
		attack_elapsed = 0.0
		attacking = true
	if not _in_range(target):
		target = _find_target()
	if target != null:
		skill.use(self)


## 공격 모션이 끝났을 때 실제 피해를 준다
func _resolve_attack() -> void:
	if not _in_range(target):
		target = _find_target()
		if target == null:
			return
	var melee := base_range < RANGED_THRESHOLD
	battle.tower_attacked.emit(self, target, melee)
	if melee:
		target.damage(physical, magic, id, true)
	else:
		battle.add_projectile(center(), target, physical, magic, null, battle.cell * 0.4, 0.5, team, grade, id)


func attack_progress() -> float:
	return clampf(attack_elapsed / attack_duration, 0.0, 0.999) if attacking and attack_duration > 0 else -1.0
