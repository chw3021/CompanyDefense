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
	var legacy := Save.user.duplicate(true)
	legacy.erase("stage_stars")
	legacy.max_cleared = 3
	legacy.best_scores = {"4": 1287}
	Save.replace_user(legacy)
	assert(Save.total_stars() == 3 and Save.is_stage_unlocked(4) and Save.is_stage_unlocked(5))
	assert(not Save.is_stage_unlocked(6))
	assert(StageDefs.next_stage(3) == 5 and StageDefs.next_stage(9) == 0)
	assert(not Save.is_stage_unlocked(10))
	for id in StageDefs.Expansion.OFFICES:
		_check_map(id)
		assert(Save.is_stage_unlocked(id))
		var n := StageDefs.number(id)
		var mails: int = Save.user.mails.size()
		for life in [4, 5, 8, 3]:
			var b := Battle.new()
			b.setup(id, 72.0)
			b.life = life
			b._end(true)
			assert(Save.stars_for(id) == (1 if life == 4 else (2 if life == 5 else 3)))
			assert(Save.user.max_cleared == n)
			b.free()
		assert(Save.user.mails.size() == mails + 1 and Save.user.mails.front().gold == n * 300)
	assert(Save.user.best_scores["4"] == 1287 and Save.total_stars() == 18)
	Save.replace_user(JSON.parse_string(Save.export_user_json()))
	assert(Save.total_stars() == 18)
	await UI.go("res://scenes/main.tscn")
	var home = get_tree().current_scene
	await _shot("campaign")
	var tab = home._content.get_child(-1)
	var list: ScrollContainer
	for child in tab.get_children():
		if child is ScrollContainer:
			list = child
	assert(list)
	await dev.frames(2)
	var bar := list.get_v_scroll_bar()
	list.scroll_vertical = maxi(0, int(bar.max_value - bar.page - 172))
	await _shot("new_stages")
	tab._open_stage(8)
	await _shot("intro")
	assert(dev.press("바로 시작"))
	await dev.wait(2.7)
	var scene = get_tree().current_scene
	assert(scene.stage_id == 8)
	var battle: Battle = scene.battle
	battle.set_process(false)
	battle.start_wave()
	for i in 70:
		battle.advance(0.1)
	await _shot("dual")
	battle._end(true)
	await dev.wait(0.8)
	await _shot("result")
	assert(dev.press("다음 단계"))
	await dev.wait(0.9)
	assert(dev.press("바로 시작"))
	await dev.wait(2.6)
	scene = get_tree().current_scene
	assert(scene.stage_id == 9)
	battle = scene.battle
	battle.set_process(false)
	battle.wave_index = 11
	battle.start_wave()
	battle._pending = [battle._pending.back()]
	battle.advance(0.1)
	var boss: Enemy = battle.enemies.front()
	assert(boss.type_id == "boss_chairman" and boss.pdef > boss.mdef)
	boss.pos = Vector2(3.5, 5.5) * 72
	await _shot("armor")
	boss.damage(0, boss.max_hp * 0.48)
	assert(boss.phase == 2 and boss.mdef > boss.pdef)
	await dev.frames(2)
	assert("의장 2단계" in scene._status.text and "물리 공격 유리" in scene._status.text)
	var hr := battle._place("tower_hr4", Vector2i(2, 4))
	boss.damage(boss.max_hp * 0.4, 0)
	assert(boss.phase == 3 and not boss.dead)
	boss.update(0.1)
	assert(hr.speed_buff < 0.0)
	boss.hit_flash = 0
	await _shot("chairman")
	assert("의장 3단계" in scene._status.text)
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 7)
	await dev.wait(2.7)
	await _shot("seats")
	dev.finish()


func _check_map(id: int) -> void:
	var b := Battle.new()
	b.setup(id, 72.0)
	assert(not b.endless and b.wave_count() >= 10)
	if id == 7:
		assert(b.desk_cells.size() == 14)
		var hero := b._place("tower_hr1", b.desk_cells.front())
		assert(not b.reposition(hero, Vector2i(9, 9)))
		b._remove(hero)
	for idx in b.wave_count():
		b._queue_wave(idx)
		assert(not b._pending.is_empty())
		for row in b._pending:
			assert(row[0] in StageDefs.ENEMIES and row[1] > 0)
		b._pending.clear()
	b.start_wave()
	b.advance(0.05)
	if id in [5, 8]:
		assert(b.routes.size() == 2)
		assert(b.enemies.size() == (1 if id == 5 else 2))
		if id == 5:
			b.advance(b._spawn_delay)
		assert(b.enemies[0].route != b.enemies[1].route)
		var parcel := Enemy.new("parcel", 500, b)
		parcel.route = b.routes[1]
		parcel.pos = parcel.route.front()
		b.enemies.append(parcel)
		parcel.update(1)
		parcel.kill()
		assert(b.enemies.back().route == b.routes[1] and b.enemies.back().pos == parcel.pos)
	if id == 6:
		assert(b.enemies.front().pdef == 70)
	for path in b.routes:
		var e := Enemy.new("printer", 400, b)
		e.route = path
		e.pos = path.front()
		b.enemies.append(e)
		for tick in 500:
			if e.dead:
				break
			assert(b.map[int(e.pos.y / 72)][int(e.pos.x / 72)] > 0)
			e.update(0.05)
		assert(e.dead and e.pos == path.back())
	b.free()
