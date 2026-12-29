extends Node

var dev


func _shot(label: String) -> void:
	await dev.wait(0.35)
	if DisplayServer.get_name() != "headless":
		await dev.shot(label)


func run(driver) -> void:
	if not OS.has_feature("editor") or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 바꾼 별도 테스트 프로젝트에서만 실행하세요.")
		get_tree().quit(1)
		return
	dev = driver
	Save.reset()
	Save.create_user("테스터")
	var w := Battle.Weekly.index()
	assert(Battle.Weekly.index(Battle.Weekly.START + w * 604800 - 1) == w - 1)
	assert(Battle.Weekly.index(Battle.Weekly.START + w * 604800) == w)
	Save.set_pending_run_seed(7788)
	var prev := Save.last_run_seed()
	# 동일한 입력에 계정 레벨, 광고, 전역 난수 및 렌더 프레임이 영향을 주지 않는지 검사한다.
	var a := Battle.new()
	a.setup(1, 72, false, true, w)
	assert(a.coins == 1300 and not a.can_offer_revive())
	var desk: Vector2i = a.desk_cells.back()
	Save.set_desk_prefs(a.stage_id, ["%d,%d" % [desk.x, desk.y]])
	for id in GameData.tower_ids:
		Save.user.towers[id] = 30
	for id in GameData.hobby_ids:
		Save.user.hobbies[id] = 50
	for id in GameData.equipment_ids:
		Save.user.equipment[id] = 100
	var b := Battle.new()
	b.setup(1, 72, false, false, w)
	assert(b.stage_id == a.stage_id and a.stage_id == Battle.Weekly.stage(w))
	assert(b.coins == a.coins and b.templates == a.templates)
	assert(b.run_seed == a.run_seed and Save.pending_run_seed() == 7788 and Save.last_run_seed() == prev)
	for battle: Battle in [a, b]:
		battle.speed = 1
		battle.advance(10)
		assert(battle.game_time() == 0)
		for i in 11:
			assert(battle.hire())
		battle.start_wave()
	for i in 300:
		a._process(1.0 / 60.0)
	for i in 150:
		b._process(1.0 / 30.0)
	assert(a.rng.state == b.rng.state and a.kills == b.kills)
	assert(a.towers.size() == b.towers.size() and a.enemies.size() == b.enemies.size())
	for i in a.towers.size():
		assert(a.towers[i].cell == b.towers[i].cell and a.towers[i].id == b.towers[i].id)
	for i in a.enemies.size():
		assert(a.enemies[i].hp == b.enemies[i].hp and a.enemies[i].pos == b.enemies[i].pos)
	a.free()
	b.free()
	Save.reset()
	Save.create_user("감사실")
	var cards := Save.corp_card()
	var ordinary := Battle.new()
	ordinary.setup(4, 72)
	Save.user.max_cleared = 3
	assert(EndlessRun.write(ordinary, false))
	ordinary.free()
	var mail_count: int = Save.user.mails.size()
	var normal_gold := Save.gold()
	var demo := Battle.new()
	demo.setup(9, 72, false, false, w)
	demo.relics = 1
	assert(demo.roll_special_id() != "" and not demo.reroll_special())
	assert(Save.corp_card() == cards)
	var base := demo._place("tower_dv5_1", demo.desk_cells[0])
	demo._place("tower_hr5_1", demo.desk_cells[1])
	demo._place("tower_sl5_2", demo.desk_cells[2])
	assert(demo.can_awaken(base))
	demo.awaken(base)
	assert(Save.user.mythic_book.is_empty())
	demo.life = 0
	demo.wave_index = 3
	demo._offer_or_end_defeat()
	assert(not demo.revive_pending and demo.finished)
	assert(Save.user.mails.size() == mail_count + 1 and Save.user.mails.front().gold == 500)
	var best := Battle.Weekly.best(w)
	assert(best == 3000000)
	assert(Battle.Weekly.record(w, 2, 2, false) == 0)
	assert(Battle.Weekly.record(w-1, 6000000, 6, false) == 0)
	assert(Battle.Weekly.best(w) == best and Battle.Weekly.best(w+1) == 0)
	demo.free()
	var entries := Battle.Weekly.rankings({"a":{"name":"A","score":4}, "b":{"name":"B","score":30},
			"c":{"name":"C","score":30}, "d":false, "e":{"score":-1}}, "a")
	assert(entries.size() == 3 and entries[0].rank == 1 and entries[1].rank == 1 and entries[2].rank == 3 and entries[2].me)
	await UI.go("res://scenes/main.tscn")
	await dev.wait(0.35)
	assert(dev.press("주간 특별 감사"))
	await _shot("intro")
	assert(dev.press("주간 랭킹"))
	await _shot("offline")
	var popups := get_tree().get_nodes_in_group("ui_modal")
	UI.close_modal(popups.back())
	await dev.wait(0.25)
	assert(dev.press("감사 시작"))
	await dev.wait(2.0)
	var scene = get_tree().current_scene
	var game: Battle = scene.battle
	game.set_process(false)
	assert(game.audit_week == w)
	game.hire()
	game.start_wave()
	# 웹 타이머가 불규칙하게 도착해도 일반 프레임 60번과 같은 한 초가 진행된다.
	var baseline := Battle.new()
	baseline.setup(1, 72, false, false, w)
	baseline.hire()
	baseline.start_wave()
	game.speed = 1.0
	baseline.speed = 1.0
	for frame in 60:
		baseline._process(1.0 / 60.0)
	scene._web_last_usec = 1000000
	scene._advance_web_clock(1025000)
	assert(game.game_time() == 0)
	scene._advance_web_clock(1502000)
	scene._advance_web_clock(2000000)
	assert(is_equal_approx(game.game_time(), baseline.game_time()))
	assert(game.rng.state == baseline.rng.state and game.enemies.size() == baseline.enemies.size())
	for i in game.enemies.size():
		assert(game.enemies[i].hp == baseline.enemies[i].hp and game.enemies[i].pos == baseline.enemies[i].pos)
	baseline.free()
	await _shot("battle")
	game.wave_index = game.wave_count()
	game._end(true)
	assert(Save.user.mails.size() == mail_count + 2 and Save.user.mails.front().gold == 1500)
	assert(Battle.Weekly.record(w, game.score, game.wave_count(), true) == 0)
	assert(Save.user.games_played == 0 and Save.user.games_won == 0 and Save.user.best_scores.is_empty())
	assert(Save.user.mythic_book.is_empty() and Save.user.max_cleared == 3 and Save.total_stars() == 0)
	assert(Save.gold() == normal_gold and not EndlessRun.read().is_empty())
	await dev.wait(0.8)
	await _shot("reward")
	assert(dev.find_button(scene, "광고 보고 골드") == null and dev.find_button(scene, "다음 단계") == null)
	assert(dev.press("다시 하기"))
	await dev.wait(0.85)
	assert(get_tree().current_scene.battle.audit_week == w)
	dev.finish()
