## 교육 전용 전투. 실전의 경로, 직원, 승진, 공격, 스킬 규칙을 그대로 사용한다.
extends Battle

const FIRST := Vector2i(5, 5)
const SECOND := Vector2i(5, 2)
const FRONT := Vector2i(2, 2)


func prepare() -> void:
	# 이어하기와 마찬가지로 다음 판의 시드와 시작 보너스를 소비하지 않는다.
	setup(1, 66.0, true)
	def = def.duplicate()
	def.hp_scale = 1.0
	def.waves = [
		[1.4, [["printer", 12, 3]]],
		[1.0, [["boss", 24, 1]]],
	]
	coins = 300
	speed = 1.0
	target_mode = "auto"
	revive_used = true
	for id in ["tower_dv1", "tower_dv2"]:
		templates[id] = Tower.make_template(id, 1, GameData.stat_bonus({}, "dv"))


func recruit_intern(desk: Vector2i) -> void:
	# 교육에서는 직원과 좌석을 지정하되 일반 고용 비용만 받는다.
	if recruit(desk, "dv"):
		coins -= hire_cost("")


func pick_id(ids: Array) -> String:
	return "tower_dv2" if ids.has("tower_dv2") else super.pick_id(ids)


func _spawn_enemy(spawn: Array) -> void:
	# 교육에서 만난 적은 실전의 첫 발견 기록에 반영하지 않는다.
	var enemy := Enemy.new(spawn[0], spawn[1], self, spawn[2])
	enemies.append(enemy)
	enemy_spawned.emit(enemy)


func _end(victory: bool) -> void:
	# 결과, 미션, 보상, 순위를 기록하는 일반 전투 종료 경로를 사용하지 않는다.
	wave_running = false
	finished = true
	won = victory


func _process(delta: float) -> void:
	if wave_running:
		super._process(delta)
	else:
		# 설명을 읽는 동안 스킬이 미리 충전되지 않도록 배치 애니메이션만 진행한다.
		for t: Tower in towers:
			t.spawn_anim = maxf(0.0, t.spawn_anim - delta * 4.0)
