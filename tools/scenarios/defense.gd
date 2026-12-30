# 격리된 테스트 프로필에서 실행한다. 구간 경계, 스킬 중첩, 무한 야근 성장과 이전 저장을 검사한다.
extends Node


func run(dev) -> void:
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	_check_curve()
	_check_boss_waves()
	var b := Battle.new()
	b.setup(4, 72.0)
	_check_skills(b)
	_check_growth(b)
	_check_legacy_save(b)
	b.free()
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var stage = get_tree().current_scene
	stage.battle.wave_index = 18
	assert(stage.battle.preview_boss_index() == 19)
	assert(stage._defense_text(20) == "20 (-16%)")
	stage._show_boss_preview(stage.battle.preview_boss_type())
	stage._open_help()
	await dev.frames(3)
	dev.say("defense PASS")
	dev.finish()


func _check_curve() -> void:
	assert(Enemy.damage_reduction(0) == 0)
	assert(is_equal_approx(Enemy.damage_reduction(20), 0.16))
	assert(is_equal_approx(Enemy.damage_reduction(-62.5), -0.25))
	assert(Enemy.damage_reduction(10000) == Enemy.MAX_MITIGATION)
	var previous := -Enemy.MAX_AMPLIFICATION
	for d in range(-1000, 1001):
		var r := Enemy.damage_reduction(d)
		assert(r >= previous and r <= Enemy.MAX_MITIGATION)
		previous = r
	for d in [0.0, 20.0]:
		var left := (Enemy.damage_reduction(d) - Enemy.damage_reduction(d - 0.001)) / 0.001
		var right := (Enemy.damage_reduction(d + 0.001) - Enemy.damage_reduction(d)) / 0.001
		assert(absf(left - right) < 0.00001)


func _check_skills(b: Battle) -> void:
	var e := Enemy.new("boss_armor", 10000, b)
	e.set_base_defense(Vector2(90, 8))  # 보스 밸런스와 독립된 중첩·만료 검사용 입력
	b.enemies.append(e)
	e.pos = b.cell_center(b.desk_cells[0])
	for id in ["tower_hr2", "tower_hr7", "tower_hr6_3"]:
		var t := b._place(id, b.desk_cells[b.towers.size()])
		assert(t.skill._apply(t))
	assert(is_equal_approx(e.pdef, 90 * 0.2975) and is_equal_approx(e.mdef, 8 * 0.2975))
	b._run_tasks(4)
	assert(e.pdef == 45 and e.mdef == 4)
	b._run_tasks(2)
	assert(e.pdef == 90 and e.mdef == 8)
	for seconds in range(1, 8):
		e.reduce_defense(0.5, 0, seconds)
	assert(is_equal_approx(e.pdef, 4.5) and e.mdef == 8)
	b._run_tasks(3)
	assert(is_equal_approx(e.pdef, 90.0 / 16.0))
	b._run_tasks(4)
	assert(e.pdef == 90)
	e.set_base_defense(Vector2(-62.5, 20))
	e.reduce_defense(0.5, 0, 1)
	e.shield = 9
	e.damage(100, 100)
	assert(e.hp == 9800 and e.shield == 0)
	b._run_tasks(1)
	b.enemies.clear()
	b.towers.clear()


## 물리, 반반, 마법 순으로 처치에 필요한 피해량을 잰다. 의장의 방어 전환도 거친다.
func _required_damage(b: Battle, id: String, hp: float, index: int) -> Vector3:
	var result := Vector3.ZERO
	var hit := hp * 0.01
	for i in 3:
		var e := Enemy.new(id, hp, b, index)
		for n in range(1, 1001):
			e.damage(hit * (1.0 - i * 0.5), hit * i * 0.5)
			if e.dead:
				result[i] = n * hit
				break
		assert(e.dead, id)
	return result


func _check_boss_waves() -> void:
	for stage_id in StageDefs.CAMPAIGN + [StageDefs.ENDLESS_ID]:
		var b := Battle.new()
		b.setup(stage_id, 72.0)
		var previous := Vector3.ZERO
		for index in range(200 if b.endless else b.wave_count()):
			b._queue_wave(index)
			var strongest := Vector3.ZERO
			var count := 0
			for unit in b._pending:
				if not StageDefs.ENEMIES[unit[0]].boss:
					continue
				count += 1
				if b.endless:
					var expected := StageDefs.endless_hp(index) * StageDefs.BOSS_HP_MULT * (index + 1) / 10.0
					assert(is_equal_approx(unit[1], expected))
				elif unit[0] == "boss_chairman":
					assert(is_equal_approx(unit[1], 102300.0))
				# 인수합병의 같은 웨이브에 나오는 두 보스 모두 앞 웨이브와 비교한다.
				var needed := _required_damage(b, unit[0], unit[1], unit[2])
				assert(needed.x > previous.x and needed.y > previous.y and needed.z > previous.z,
						"stage=%d wave=%d boss=%s" % [stage_id, index + 1, unit[0]])
				strongest = strongest.max(needed)
			if b.endless:
				assert(count == (1 if (index + 1) % 5 == 0 else 0))
				if count:
					_check_boss_spread(b, index)
			if count:
				previous = strongest
			b._pending.clear()
		b.free()


## 같은 라운드에서 약점을 공략할 여지는 남기되 특정 보스만 지나치게 오래 버티지 않도록 한다.
func _check_boss_spread(b: Battle, index: int) -> void:
	var low := Vector3.INF
	var high := Vector3.ZERO
	for id in StageDefs.ENDLESS_BOSSES:
		var needed := _required_damage(b, id, StageDefs.ENEMIES[id].hp_mult, index)
		low = low.min(needed)
		high = high.max(needed)
	var ratio := high / low
	assert(ratio.x <= 1.30 and ratio.y <= 1.03 and ratio.z <= 1.30)


func _check_growth(b: Battle) -> void:
	for index in range(1, 151):
		assert(StageDefs.endless_hp(index) > StageDefs.endless_hp(index - 1))
		for kind in StageDefs.ENEMIES.values():
			var diff := StageDefs.defenses(kind, index) - StageDefs.defenses(kind, index - 1)
			assert(diff.x > 0 and diff.y > 0)
	b.wave_index = 19
	b.start_wave()
	assert(b.preview_boss_index() == 19)
	while not b._pending.is_empty():
		b._since_spawn = 100
		b._update_wave(0)
	var boss: Enemy = b.enemies.back()
	assert(boss.type_id == "boss_armor" and boss.spawn_index == 19)
	assert(boss.base_defense == StageDefs.defenses(boss.type, 19))
	boss.kill()
	assert(b.preview_boss_index() == 24)
	var parent := Enemy.new("parcel", 100, b, 8)
	b._split(parent)
	assert(b.enemies.back().spawn_index == 8)
	b.enemies.clear()


func _check_legacy_save(b: Battle) -> void:
	b.enemies.append(Enemy.new("copier", 100, b))
	var data := EndlessRun._snapshot(b, false)
	data.version = 1
	data._pending = [["printer", 40.0]]
	data.enemies[0].erase("base_defense")
	data.enemies[0].erase("spawn_index")
	data.enemies[0].pdef = 25.0
	data.enemies[0].mdef = 0.0
	data.tasks = [{"left": 1.0, "kind": "defense", "targets": [0], "on_towers": false,
			"a": 15.0, "b": 5.0, "repeats": 1, "interval": 1.0}]
	var payload := Marshalls.variant_to_base64(data)
	var file := FileAccess.open(EndlessRun.PATH, FileAccess.WRITE)
	file.store_string(payload.sha256_text() + payload)
	file.close()
	var restored := Battle.new()
	restored.setup(4, 72.0, true)
	EndlessRun.restore(restored, EndlessRun.read())
	assert(restored._pending[0][2] == 0)
	var e: Enemy = restored.enemies[0]
	e.reduce_defense(0.5, 0.5, 2)
	assert(e.pdef == 12.5 and e.mdef == 0)
	restored._run_tasks(1)
	assert(e.pdef == 20 and e.mdef == 2.5)
	restored._run_tasks(1)
	assert(e.pdef == 40 and e.mdef == 5)
	restored.free()
