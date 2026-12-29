# 격리한 프로젝트에서 전투 기여도, 이전 버전 이어하기, 결과 화면 왕복을 검사한다.
extends Node

var summary := {}


func _capture(_won: bool, result: Dictionary) -> void:
	summary = result


func _enemy(b: Battle, kind: String, hp: float) -> Enemy:
	var e := Enemy.new(kind, hp, b, b.wave_index)
	e.pos = b.towers[0].center()
	e.set_base_defense(Vector2.ZERO)
	b.enemies.append(e)
	return e


func _cast(t: Tower, e: Enemy) -> void:
	t.target = e
	t.skill._elapsed = t.skill.cooldown
	t.skill.use(t)


func _check_restore() -> void:
	var b := Battle.new()
	b.setup(4, 72.0)
	var dev1 := b._place("tower_dv1", b.desk_cells[0])
	var dev3 := b._place("tower_dv3", b.desk_cells[1])
	b.wave_index = 4
	var first := _enemy(b, "boss", 12.0)
	b._time = 3.0
	first.damage(30.0, 0, dev1.id)
	assert(b.staff_stats[dev1.id].boss_damage == 12 and b.boss_history[0].seconds == 3.0)
	b.wave_index = 9
	var boss := _enemy(b, "boss_armor", 100000.0)
	_cast(dev1, boss)
	_cast(dev3, boss)
	assert(b.projectiles.size() == 1 and b._tasks.size() == 1)
	b._remove(dev1)
	b.toggle_lock(dev3)
	b._time += 2.0
	assert(EndlessRun.write(b, false))
	var saved := EndlessRun.read()
	assert(not saved.partial_stats)
	var restored := Battle.new()
	restored.setup(4, b.cell, true)
	EndlessRun.restore(restored, saved)
	assert(restored.towers[0].locked and restored.boss_history.size() == 1)
	restored._update_projectiles(1.0)
	restored._run_tasks(0.1)
	assert(restored.staff_stats[dev1.id].boss_damage > 12)
	assert(restored.staff_stats[dev3.id].damage > 0)
	assert(restored.staff_stats[dev1.id].kills == 1)
	restored._time += 4.0
	restored.enemies[0].kill(dev3.id)
	assert(restored.boss_history[1].seconds == 6.0 and restored.boss_history[1].wave == 10)
	restored.free()
	# 버전 2에는 직원별 내역과 발사한 직원의 식별자가 없다. 복구 후 변경된 세션 대신 원본을 읽는다.
	saved = EndlessRun.read()
	saved.version = 2
	for key in ["partial_stats", "staff_stats", "boss_history", "relic_candidate"]:
		saved.erase(key)
	saved.towers[0].erase("locked")
	saved.enemies[0].erase("boss_spawn_time")
	saved.projectiles[0].erase("source_id")
	saved.tasks[0].erase("source_id")
	var payload := Marshalls.variant_to_base64(saved)
	var file := FileAccess.open(EndlessRun.PATH, FileAccess.WRITE)
	file.store_string(payload.sha256_text() + payload)
	file.close()
	var legacy := Battle.new()
	legacy.setup(4, b.cell, true)
	EndlessRun.restore(legacy, EndlessRun.read())
	assert(legacy.partial_stats and not legacy.towers[0].locked)
	assert(legacy.session.damage == 12 and legacy.staff_stats[dev3.id].damage == 0)
	legacy._update_projectiles(1.0)
	legacy._run_tasks(0.1)
	assert(legacy.session.damage > 12 and legacy.staff_stats[dev3.id].damage == 0)
	legacy.enemies[0].kill(dev3.id)
	assert(legacy.boss_history[0].seconds == -1.0)
	legacy.free()
	b.free()
	EndlessRun.clear()


func _shot(dev, key: String) -> void:
	await dev.wait(0.35)
	if DisplayServer.get_name() != "headless":
		await dev.shot(key)


func run(dev) -> void:
	if not OS.is_debug_build() or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 변경한 테스트 복사본에서만 실행하세요.")
		get_tree().quit(1)
		return
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	Save.user.best_scores["4"] = 1280
	Save.user.round_best = 11
	_check_restore()
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.set_process(false)
	b.game_over.connect(_capture)
	var melee := b._place("tower_sl1", Vector2i(2, 2))
	var ranged := b._place("tower_dv1", Vector2i(3, 2))
	var sales := b._place("tower_sl3", Vector2i(4, 2))
	var support := b._place("tower_hr6_3", Vector2i(6, 3))
	var instant := b._place("tower_sl5_1", Vector2i(7, 5))
	var mage := b._place("tower_dv6_1", Vector2i(3, 6))
	var e := _enemy(b, "laptop", 50)
	e.shield = 12
	melee.physical = 20.9
	melee.magic = 0
	melee.target = e
	melee._resolve_attack()
	assert(b.staff_stats[melee.id].damage == 20 and e.shield == 0)
	ranged.magic = 100
	ranged.target = e
	ranged._resolve_attack()
	b._update_projectiles(1.0)
	assert(b.staff_stats[ranged.id].damage == 41 and e.dead)
	e = _enemy(b, "printer", 100)
	e.hp = 1
	_cast(instant, e)
	assert(e.dead and b.staff_stats[instant.id].kills == 1 and b.staff_stats[instant.id].damage == 0)
	b.wave_index = 4
	var boss := _enemy(b, "boss", 5000)
	_cast(sales, boss)
	assert(b.staff_stats[sales.id].coins == roundi(sales.skill.mult))
	_cast(support, boss)
	assert(b.staff_stats[support.id].speed_buffs == b.towers.size())
	assert(b.staff_stats[support.id].defense_debuffs == 1)
	b._time += 5.5
	_cast(mage, boss)
	assert(b.staff_stats[mage.id].boss_damage > 0)
	boss.damage(10000, 0, melee.id)
	b.wave_index = 9
	var second := _enemy(b, "boss_armor", 20000)
	var extra := b._place(melee.id, Vector2i(8, 0))
	second.damage(300, 0, extra.id)
	b._time += 12.25
	b.wave_index = 12
	b.score = 1700
	b._end(false)
	assert(summary.previous_round == 11 and summary.previous_score == 1280 and summary.new_record)
	assert(summary.staff.size() == 6 and summary.staff[melee.id].damage == summary.staff[melee.id].boss_damage + 20)
	var total := 0
	for row in summary.staff.values():
		total += int(row.damage)
	assert(total == summary.damage and summary.kills == 3)
	assert(summary.bosses.size() == 2 and summary.bosses[0].status == "처치")
	assert(summary.bosses[1].hp == 19700 and summary.bosses[1].status == "생존")
	await dev.wait(0.8)
	await _shot(dev, "report_summary")
	assert(dev.press("상세 통계"))
	await _shot(dev, "report_staff")
	for label in ["지원", "보스", "최종 배치"]:
		assert(dev.press(label))
		await _shot(dev, "report_" + label)
	var popup: Control = get_tree().get_nodes_in_group("ui_modal").back()
	var clicked := false
	for child in popup.find_children("*", "Button", true, false):
		if child.is_visible_in_tree() and child.toggle_mode and child.icon != null:
			await dev.tap(child.get_global_rect().get_center())
			clicked = child.button_pressed
			break
	assert(clicked)
	await _shot(dev, "report_selected")
	assert(dev.press("직원"))
	assert(dev.press("닫기"))
	await dev.wait(0.4)
	assert(dev.press("다시 하기"))
	await dev.wait(0.6)
	assert(get_tree().current_scene.battle.staff_stats.is_empty())
	dev.say("battle_report PASS")
	dev.finish()
