# 격리한 사용자 데이터 폴더에서 실행한다.
extends Node


func run(dev) -> void:
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	Save.user.hobbies.stock = 3
	for id in [1, 4]:
		await UI.go("res://scenes/stage.tscn", func(s):
			s.stage_id = id
			s.start_coin_ad = true)
		var stage = get_tree().current_scene
		var expected := int(StageDefs.STAGES[id].start_coins) + 60
		assert(stage.battle.coins == expected + Save.START_COIN_AD_BONUS)
		stage.battle.hire()
		stage.battle.start_wave()
		stage.battle.coins = 98765
		if id == 4:
			stage._toggle_pause()
			var data := EndlessRun.read()
			await UI.go("res://scenes/stage.tscn", func(s):
				s.stage_id = id
				s.resume_data = data)
			stage = get_tree().current_scene
			assert(stage.battle.coins == 98765)
		stage.battle._end(id == 1)
		await dev.wait(0.9)
		var gold: int = Save.user.gold
		Save.settings.set_value("game", "pending_start_coin", 98765)
		assert(dev.press("다시 하기"))
		await dev.wait(0.6)
		stage = get_tree().current_scene
		var b: Battle = stage.battle
		dev.say("retry stage %d: 98765 -> %d (expected %d)" % [id, b.coins, expected])
		assert(b.stage_id == id and not b.wave_running and not b.finished)
		assert(Ads.live_battle)
		assert(b.coins == expected and stage._coin_label.text == str(expected))
		assert(b.towers.is_empty() and b.wave_index == 0 and Save.user.gold == gold)
		if id == 4:
			assert(EndlessRun.read().coins == expected)
	dev.say("stage_retry PASS")
	dev.finish()
