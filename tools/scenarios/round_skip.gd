# 무한 야근에서 마지막 적 처치 후 남은 대기 시간만 건너뛰는지 검사한다.
extends Node

var dev


func _shot(label: String) -> void:
	await dev.wait(0.35)
	if DisplayServer.get_name() != "headless":
		await dev.shot(label)


func _check_modes() -> void:
	for week in [0, Battle.Weekly.index()]:
		var b := Battle.new()
		b.setup(1, 72.0, false, false, week)
		b.start_wave()
		b._pending.clear()
		assert(not b.can_skip_round() and not b.skip_round())
		b.advance(0.05)
		assert(b.wave_index == 1 and not b.wave_running and b.can_start_wave())
		b.free()


func _check_round_end() -> void:
	var b := Battle.new()
	b.setup(StageDefs.ENDLESS_ID, 72.0)
	b.wave_index = 6
	b.start_wave()
	b._pending.clear()
	b.event_id = "overtime_pay"
	b.coin_mult = 2.0
	var coins := b.coins
	assert(b.skip_round())
	assert(b.wave_index == 7 and b.coins == coins + 200 and b.score == 100)
	assert(b.event_id.is_empty() and b.coin_mult == 1.0)
	assert(not b.skip_round() and b.coins == coins + 200)
	# 버튼을 누르지 않으면 기존 시간 만료 경로로 한 번만 넘어간다.
	b._pending.clear()
	b.round_left = 0.15
	b.advance(0.05)
	assert(b.wave_index == 7 and b.can_skip_round())
	b.advance(0.11)
	assert(b.wave_index == 8 and b.coins == coins + 310 and not b.skip_round())
	b.free()


func _check_timers() -> void:
	var b := Battle.new()
	b.setup(StageDefs.ENDLESS_ID, 72.0)
	var staff := b._place("tower_hr1", Vector2i(9, 9))
	b.start_wave()
	b._pending.clear()
	b.round_left = 3.25
	var remaining := b.round_left
	staff.buff_attack(0.3, remaining)
	assert(Battle.Orders.activate(b, "overtime"))
	var cooldown: float = b.order_cooldowns.overtime
	var active: float = b.order_active.overtime
	assert(b.skip_round())
	assert(is_zero_approx(staff.attack_buff))
	assert(is_equal_approx(b.order_cooldowns.overtime, cooldown - remaining))
	assert(is_equal_approx(b.order_active.overtime, active - remaining))
	assert(is_equal_approx(staff.attack_speed, staff.base_speed * 2.0))
	b._pending.clear()
	remaining += b.round_left
	assert(b.skip_round())
	assert(not b.order_active.has("overtime"))
	assert(is_equal_approx(staff.attack_speed, staff.base_speed))
	assert(is_equal_approx(b.order_cooldowns.overtime, cooldown - remaining))
	b.free()


func run(driver) -> void:
	if not OS.has_feature("editor") or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 바꾼 별도 테스트 프로젝트에서만 실행하세요.")
		get_tree().quit(1)
		return
	dev = driver
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	Save.set_endless_auto_rest(true)
	_check_modes()
	_check_round_end()
	_check_timers()
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = StageDefs.ENDLESS_ID)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.set_process(false)
	var button: Button = stage._wave_button
	var staff := b._place("tower_hr1", Vector2i(9, 9))
	staff.reposition_cd = 2
	await dev.wait(2.5)
	assert(not b.can_skip_round() and not b.skip_round())
	await dev.tap(button.get_global_rect().get_center())
	assert(b.wave_running and not b._pending.is_empty())
	# 등장 간격 사이에 맵이 비는 순간과 마지막 적이 살아 있는 순간은 모두 차단한다.
	while not b._pending.is_empty():
		assert(b.enemies.is_empty() and not b.can_skip_round() and not b.skip_round())
		b.advance(b._spawn_delay)
		assert(b.enemies.size() == 1 and not b.can_skip_round() and not b.skip_round())
		if b._pending.is_empty():
			await dev.frames(2)
			assert(button.disabled)
		b.enemies.front().kill()
	assert(b.can_skip_round() and b.round_left > 0)
	await _shot("ready")
	assert(not button.disabled and button.text == "다음 라운드")
	stage._toggle_pause()
	assert(not b.can_skip_round() and not b.skip_round() and button.text == "계속하기")
	stage._resume_setup()
	var coins := b.coins
	var score := b.score
	var at := button.get_global_rect().get_center()
	await dev.tap(at)
	await dev.tap(at)
	assert(b.wave_index == 1 and b.coins == coins + 40 and b.score == score + 100)
	assert(staff.reposition_cd == 1 and not b.skip_round() and button.disabled)
	await _shot("next")
	assert(EndlessRun.read().wave_index == 1)

	# 9라운드에서 건너뛰어도 10라운드의 보스 전 정비와 정책 제안은 유지한다.
	b.wave_index = 8
	b._pending.clear()
	b.enemies.clear()
	b.hud_changed.emit()
	await dev.frames(2)
	await dev.tap(at)
	assert(b.resting and b.wave_index == 9 and b.wave_has_boss(9))
	assert(not b.can_skip_round() and not b.skip_round())
	assert(b.policy_rounds == [10] and b.policy_options.size() == 3)
	await _shot("policy")
	assert(is_instance_valid(stage._policy_modal) and dev.press("나중에 선택"))
	await dev.wait(0.4)
	assert(b.resting and button.text == "계속하기")
	await dev.tap(at)
	assert(not b.resting and b.wave_index == 9 and b.policy_rounds == [10])
	assert(b._pending.any(func(item): return StageDefs.ENEMIES[item[0]].boss))
	dev.say("round_skip PASS")
	dev.finish()
