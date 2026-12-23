# 브라우저 프레임과 타이머에 같은 시각을 주고, 탭 동결 후의 경과 시간도 검사한다.
extends Node


func run(dev) -> void:
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	Save.set_endless_auto_rest(true)
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.set_process(false)
	b.speed = 2.0
	b.start_wave()
	var now := Time.get_ticks_usec()
	stage._web_last_usec = now
	var start := b.game_time()
	stage._background()
	now += 1500000
	stage._advance_web_clock(now)
	stage._advance_web_clock(now)
	assert(is_equal_approx(b.game_time() - start, 3.0))
	assert(is_equal_approx(b.round_left, 17.0) and not b.enemies.is_empty())
	stage._toggle_pause()
	now += 30000000
	stage._advance_web_clock(now)
	assert(b.paused and is_equal_approx(b.round_left, 17.0))
	stage._resume_setup()
	now += 6000000
	for i in 3:
		stage._advance_web_clock(now)
	assert(is_equal_approx(b.round_left, 5.0))
	b.wave_index = 3
	now += 60000000
	for i in 3:
		stage._advance_web_clock(now)
	assert(b.resting and b.wave_index == 4 and stage._web_pending == 0.0)
	stage._resume_setup()
	now += 500000
	stage._advance_web_clock(now)
	assert(is_equal_approx(b.round_left, 19.0))
	b._offer_or_end_defeat()
	now += 10000000
	stage._advance_web_clock(now)
	assert(b.revive_pending and is_equal_approx(b.round_left, 19.0))
	dev.say("background PASS")
	dev.finish()
