# 격리한 사용자 데이터 폴더에서 실행하는 무한 야근 저장/복구 회귀 검사.
extends Node


func run(dev) -> void:
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.start_wave()
	b._process(0.05)
	b.hire()
	var t: Tower = b.towers[0]
	var e: Enemy = b.enemies[0]
	t.target = e
	t.buff_attack(0.5, 1.0)
	t.buff_speed(0.3, 0.5)
	t.buff_cooldown(0.1, 0.5)
	t.skill._elapsed = 3.75
	e.set_base_defense(Vector2(20, 40))
	e.reduce_defense(0.5, 0.5, 1.0)
	e.reduce_defense(0.3, 0.3, 0.5)
	b.schedule_effect("damage", [e], 0.5, 2, 0, 2)
	b.add_projectile(t.center(), e, 1, 1, null, 20, 1)
	b.select(t)
	b.relics = 2
	b.team_level.hr = 3
	b.wave_index = 6
	b.event_id = "overtime_pay"
	b.coin_mult = 2
	stage._background()
	assert(not b.paused and EndlessRun.read().coins == b.coins)
	stage._toggle_pause()
	stage._open_relic_picker()
	var initial_candidate := b.relic_candidate
	assert(GameData.SPECIALS.has(initial_candidate) and EndlessRun.read().relic_candidate == initial_candidate)
	assert(dev.press("다시 뽑기"))
	var candidate := b.relic_candidate
	assert(candidate != initial_candidate and EndlessRun.read().relic_candidate == candidate)
	assert(dev.press("취소"))
	stage._background()
	var left := b.round_left
	var state := b.rng.state
	var pos := e.pos
	var coins := b.coins
	var pending := b._pending.size()
	await dev.frames(3)
	assert(b.paused and b.round_left == left)
	assert(EndlessRun.read().rng_state == state)
	stage._save_and_leave()
	await dev.wait(0.5)
	assert(dev.press("무한 야근 이어하기"))
	await dev.wait(0.5)
	stage = get_tree().current_scene
	b = stage.battle
	assert(b.paused and b.round_left == left and b.wave_index == 6)
	assert(stage._pause_button.icon == UI.play_icon())
	assert(b.coins == coins and b.relics == 2 and b.team_level.hr == 3)
	assert(b.rng.state == state and b._pending.size() == pending and b.coin_mult == 2)
	assert(b.relic_candidate == candidate and b.roll_special_id() == candidate and b.rng.state == state)
	assert(b.session.hires == 1 and b.selected == b.towers[0])
	e = b.enemies[0]
	t = b.towers[0]
	assert(t.target == e and e.pos == pos and b.projectiles[0].target == e)
	assert(t.skill._elapsed == 3.75 and t.attack_buff == 0.5)
	assert(is_equal_approx(e.pdef, 7) and is_equal_approx(e.mdef, 14))
	var hp := e.hp
	b._run_tasks(0.5)
	assert(e.hp < hp and e.pdef == 10 and t.cooldown_reduction == 0 and t.speed_buff == 0)
	b._run_tasks(0.5)
	assert(b._tasks.is_empty() and e.pdef == 20 and t.attack_buff == 0)
	stage._resume_setup()
	b._next_round()
	assert(b.coins == coins + 200 and b.coin_mult == 1.0 and b.event_id.is_empty())
	b._next_round()
	assert(b.coins == coins + 200 + 110)
	assert(stage._pause_button.icon == UI.symbol("pause"))
	b._begin_rest("정비")
	assert(stage._pause_button.icon == UI.play_icon())
	stage._buy_rest_coin()
	stage._background()
	var data := EndlessRun.read()
	assert(data.resting and data.rest_coin_used)
	await UI.go("res://scenes/stage.tscn", func(s):
		s.stage_id = 4
		s.resume_data = data)
	stage = get_tree().current_scene
	b = stage.battle
	assert(b.resting and not b.paused and not b.buy_rest_coin_bonus())
	assert(stage._pause_button.icon == UI.play_icon())
	await dev.tap(stage._pause_button.get_global_rect().get_center())
	await dev.frames(2)
	assert(not b.setup_frozen() and b.round_left > 0)
	assert(stage._pause_button.icon == UI.symbol("pause"))
	b._offer_or_end_defeat()
	assert(EndlessRun.read().revive_pending)
	b.decline_revive()
	await dev.frames(2)
	assert(b.finished and EndlessRun.read().is_empty())
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	stage = get_tree().current_scene
	assert(not EndlessRun.read().is_empty())
	stage._abandon()
	await dev.wait(0.5)
	assert(EndlessRun.read().is_empty())
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 1)
	stage = get_tree().current_scene
	stage._background()
	assert(not stage.battle.paused and EndlessRun.read().is_empty())
	dev.say("endless_resume PASS")
	dev.finish()
