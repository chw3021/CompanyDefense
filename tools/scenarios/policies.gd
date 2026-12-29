# 격리한 테스트 프로젝트에서 정책 제안, 보류, 이어하기, 결과 확인을 검사한다.
extends Node

var dev


func _shot(label: String) -> void:
	await dev.wait(0.35)
	if DisplayServer.get_name() != "headless":
		await dev.shot(label)


func _check_duration(modal: Control) -> void:
	var scroll: ScrollContainer = modal.find_children("*", "ScrollContainer", true, false).front()
	var labels := modal.find_children("*", "Label", true, false)
	var banners := labels.filter(func(l): return l.text.contains("이번 야근이 끝날 때까지"))
	assert(banners.size() == 1 and banners[0].is_visible_in_tree())
	assert(banners[0].get_global_rect().end.y <= scroll.get_global_rect().position.y)


func _check_draws() -> void:
	var found := {}
	for n in 64:
		var options := Battle.Policies.draw(n, 10, [], true)
		assert(options == Battle.Policies.draw(n, 10, [], true))
		for id in options:
			found[id] = true
		assert("venture" not in Battle.Policies.draw(n, 10, [], false))
	assert(found.size() == 10)
	var b := Battle.new()
	b.setup(4, 72.0)
	b.wave_running = true
	Save.set_endless_auto_rest(false)
	for i in range(1, 17):
		b.wave_index = i * 10 - 2
		b._next_round()
		assert(not b.resting and b.policy_pending_count() == i)
		assert(b.policy_round() == 10)
	for i in range(1, 17):
		var options := b.policy_options.duplicate()
		assert(options.size() == 3 and b.policy_round() == i * 10)
		for id in options:
			assert(options.count(id) == 1)
			assert(not b.has_policy(id) or id in Battle.Policies.TRAINING)
		assert(not b.choose_policy("invalid", i * 10))
		assert(b.choose_policy(options[0], i * 10))
		assert(not b.choose_policy(options[0], i * 10))
	assert(b.policy_history.size() == 16 and b.policy_options.is_empty())
	b.free()


func _check_old_save() -> void:
	var b := Battle.new()
	b.setup(4, 72.0)
	b.wave_running = true
	b.wave_index = 18
	var data := EndlessRun._snapshot(b, false)
	data.version = 3
	for key in ["policy_options", "policy_rounds", "policy_history", "policy_exit_used"]:
		data.erase(key)
	var payload := Marshalls.variant_to_base64(data)
	var file := FileAccess.open(EndlessRun.PATH, FileAccess.WRITE)
	file.store_string(payload.sha256_text() + payload)
	file.close()
	b.free()
	var loaded := Battle.new()
	loaded.setup(4, 72.0, true)
	EndlessRun.restore(loaded, EndlessRun.read())
	assert(loaded.policy_options.is_empty() and not loaded.partial_stats)
	loaded._next_round()
	assert(loaded.policy_rounds == [20])
	loaded.free()
	EndlessRun.clear()


func run(driver) -> void:
	if not OS.is_debug_build() or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 변경한 테스트 복사본에서만 실행하세요.")
		get_tree().quit(1)
		return
	dev = driver
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	for id in GameData.tower_ids:
		Save.user.towers[id] = 5
	_check_draws()
	_check_old_save()
	Save.set_endless_auto_rest(true)
	for n in range(1, 128):
		if "remote" in Battle.Policies.draw(n, 10, [], true):
			Save.set_pending_run_seed(n)
			break
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.set_process(false)
	var t := b._place("tower_dv2", Vector2i(0, 4))
	b._place("tower_sl3", Vector2i(3, 3))
	b._place("tower_hr4", Vector2i(5, 2))
	b._place("tower_dv5_1", Vector2i(6, 5))
	assert(not t.reaches_boss_from(t.cell))
	await dev.wait(2.5)
	b.start_wave()
	b._pending.clear()
	b.wave_index = 8
	b.round_left = 0.01
	var state := b.rng.state
	b.advance(0.05)
	assert(b.resting and b.policy_round() == 10 and b.rng.state == state)
	var options := b.policy_options.duplicate()
	await _shot("offer")
	assert(is_instance_valid(stage._policy_modal) and "remote" in options)
	_check_duration(stage._policy_modal)
	assert(dev.press("나중에 선택"))
	await _shot("held")
	assert(b.resting and b.policy_options == options)
	assert(EndlessRun.read().policy_options == options)
	var save := EndlessRun.read()
	await UI.go("res://scenes/stage.tscn", func(s):
		s.stage_id = 4
		s.resume_data = save)
	stage = get_tree().current_scene
	b = stage.battle
	b.set_process(false)
	await dev.wait(0.5)
	assert(b.resting and b.policy_options == options)
	var pick: Button = stage._policy_modal.find_child("Pick_remote", true, false)
	assert(pick.is_visible_in_tree())
	await dev.tap(pick.get_global_rect().get_center())
	assert(b.policy_history.size() == 1 and b.has_policy("remote"))
	assert(EndlessRun.read().policy_history == b.policy_history)
	assert(b.towers[0].reaches_boss_from(b.towers[0].cell))
	await dev.wait(0.4)
	assert(b.resting and b.policy_pending_count() == 0)
	assert(b.rng.state == state)
	await _shot("adopted")
	await dev.tap(stage._policy_button.get_global_rect().get_center())
	await _shot("history")
	_check_duration(stage._policy_modal)
	assert(not is_instance_valid(stage._policy_toast))
	assert(dev.press("닫기"))
	await dev.wait(0.4)
	assert(b.resting and dev.press("계속하기"))
	assert(not b.setup_frozen())
	Save.set_endless_auto_rest(false)
	b.wave_index = 18
	b._pending.clear()
	b._next_round()
	b.wave_index = 28
	b._pending.clear()
	b._next_round()
	await dev.wait(0.4)
	assert(not b.setup_frozen() and b.policy_rounds == [20, 30])
	assert(not is_instance_valid(stage._policy_modal))
	await dev.tap(stage._policy_button.get_global_rect().get_center())
	await _shot("backlog")
	_check_duration(stage._policy_modal)
	assert(b.paused)
	var next: String = b.policy_options[0]
	var button: Button = stage._policy_modal.find_child("Pick_" + next, true, false)
	button.pressed.emit()
	button.pressed.emit()
	assert(b.has_policy(next) and b.policy_rounds == [30])
	await dev.wait(0.4)
	assert(not b.setup_frozen() and b.policy_history.size() == 2)
	stage._toggle_pause()
	stage._open_policies()
	await dev.wait(0.3)
	assert(dev.press("채택"))
	await dev.wait(0.4)
	assert(b.paused and b.policy_history.size() == 3)
	assert(EndlessRun.write(b, false))
	var resumed := Battle.new()
	resumed.setup(4, b.cell, true)
	EndlessRun.restore(resumed, EndlessRun.read())
	assert(resumed.policy_history == b.policy_history and resumed.policy_rounds.is_empty())
	assert(resumed.towers[0].range_px == 5.0 * b.cell)
	resumed.free()
	b._end(false)
	await dev.wait(1.0)
	assert(dev.press("상세 통계"))
	await dev.wait(0.4)
	assert(dev.press("최종 배치"))
	await dev.wait(0.4)
	var modal: Control = get_tree().get_nodes_in_group("ui_modal").back()
	var history := modal.find_children("*", "Label", true, false).any(func(l): return l.text.begins_with("채택한 사내 정책"))
	assert(history)
	modal.find_children("*", "ScrollContainer", true, false).front().scroll_vertical = 100000
	await _shot("final")
	assert(dev.press("닫기"))
	await dev.wait(0.4)
	assert(dev.press("다시 하기"))
	await dev.wait(0.6)
	b = get_tree().current_scene.battle
	assert(b.policy_history.is_empty() and b.policy_options.is_empty() and b.policy_rounds.is_empty())
	dev.say("policies PASS")
	dev.finish()
