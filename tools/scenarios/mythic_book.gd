extends Node

var dev


func _shot(label: String) -> void:
	await dev.wait(0.35)
	if DisplayServer.get_name() != "headless":
		await dev.shot(label)


func _check_promotion(stage, b: Battle) -> void:
	var previous := Save.settings
	Save.settings = ConfigFile.new()
	assert(Save.merge_auto_grade() == 4 and Save.merge_auto_team() == "")
	var locked := b._place("tower_dv4", b.desk_cells[0])
	b.toggle_lock(locked)
	b._place("tower_dv4", b.desk_cells[1])
	b._place("tower_dv4", b.desk_cells[2])
	stage._refresh_hud()
	assert(stage._merge_button.text == "자동 승진 1")
	await dev.frames(3)
	await dev.tap(stage._merge_button.get_global_rect().get_center())
	assert(b.towers.size() == 2 and locked in b.towers and b.towers.back().grade == 5)
	b._place("tower_dv4", b.desk_cells[3])
	b._place("tower_dv4", b.desk_cells[4])
	# 이전 기본값과 같은 1성도 직접 저장했다면 그대로 유지한다.
	for grade in [1, 2, 3, 4]:
		Save.set_merge_auto_grade(grade)
		Save.set_merge_auto_team("hr" if grade == 4 else "")
		Save.settings = ConfigFile.new()
		assert(Save.settings.load(Save.SETTINGS_PATH) == OK)
		assert(Save.merge_auto_grade() == grade)
		assert(Save.merge_auto_team() == ("hr" if grade == 4 else ""))
		stage._refresh_hud()
		assert(stage._merge_button.text == "자동 승진" and b.merge_auto() == 0)
	Save.settings = previous
	Save.settings.save(Save.SETTINGS_PATH)
	for t in b.towers.duplicate():
		b._remove(t)


func run(driver) -> void:
	if not OS.has_feature("editor") or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 바꾼 별도 테스트 프로젝트에서만 실행하세요.")
		get_tree().quit(1)
		return
	dev = driver
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 3
	for id in GameData.tower_ids:
		Save.user.towers[id] = 5
	assert(Save.user.mythic_book.is_empty())
	await UI.go("res://scenes/main.tscn", func(s): s.start_tab = 1)
	await dev.wait(0.5)
	assert(dev.press("신화 인사기록부"))
	await _shot("empty")
	var item: Button = get_tree().current_scene.find_child("Record_tower_dv6_1", true, false)
	assert(item)
	item.pressed.emit()
	await dev.wait(0.25)
	assert(dev.press("목표 지정"))
	await dev.wait(0.3)
	assert(Save.user.mythic_goal == "tower_dv6_1")
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var stage = get_tree().current_scene
	var b: Battle = stage.battle
	b.set_process(false)
	await dev.wait(2.5)
	await _check_promotion(stage, b)
	var i := 0
	for id in GameData.MYTHICS:
		var m: Dictionary = GameData.MYTHICS[id]
		var pos := Vector2i(2 + i % 3, 2 + i / 3)
		if pos == Vector2i(4, 4):
			pos = Vector2i(6, 4)
		var base := b._place(m.base, pos)
		b._place(m.recipe[0], Vector2i(7, 3))
		b._place(m.recipe[1], Vector2i(3, 7))
		if id == "tower_hr6_2":
			b.select(base)
			assert(b.can_awaken(base) and "board" in b.cooperation.for_employee(base))
			assert(b.cooperation.links.get(base, {}).is_empty())
			await _shot("welfare")
		if i == 0:
			b._place("tower_hr4", Vector2i(6, 7))
			b.select(base)
			stage._refresh_hud()
			await _shot("goal")
		if i == 0 or GameData.SPECIALS.has(base.id):
			b.select(null)
			stage._refresh_hud()
			await dev.frames(3)
			await dev.tap(stage._recipe_button.get_global_rect().get_center())
			await _shot("recipe")
			var button: Button = stage._recipe_modal.find_child("Awaken_" + id, true, false)
			assert(button != null and button.is_visible_in_tree())
			await dev.tap(button.get_global_rect().get_center())
			await dev.wait(0.25)
			if i == 0:
				assert(dev.press("취소"))
				await dev.wait(0.25)
				assert(b.can_awaken(base) and b.session.mythics == 0)
				await dev.tap(button.get_global_rect().get_center())
				await dev.wait(0.25)
			assert(dev.press("각성하기"))
			await dev.wait(0.3)
			assert(not is_instance_valid(stage._recipe_modal))
		else:
			b.awaken(base)
		assert(b.selected.id == id and "board" not in b.cooperation.for_employee(b.selected))
		assert(Save.user.mythic_book[id].count == 1)
		var enemy := Enemy.new("printer", 321, b)
		enemy.damage(5000, 0, id)
		i += 1
	assert(Save.has_frame("hr") and Save.has_frame("dv") and Save.has_frame("sl"))
	assert(EndlessRun.write(b, false))
	var clone := Battle.new()
	clone.setup(4, 72.0, true)
	EndlessRun.restore(clone, EndlessRun.read())
	clone.flush_session()
	clone.flush_session()
	clone.free()
	Save.replace_user(JSON.parse_string(Save.export_user_json()))
	for id in GameData.MYTHICS:
		var row: Dictionary = Save.user.mythic_book[id]
		assert(row.count == 1 and row.kills == 1 and row.damage == 321)
	assert(Save.user.mythic_goal == "tower_dv6_1")
	await UI.go("res://scenes/main.tscn", func(s): s.start_tab = 1)
	await dev.wait(0.4)
	assert(dev.press("신화 인사기록부"))
	await _shot("full")
	get_tree().current_scene.find_child("Record_tower_dv6_1", true, false).pressed.emit()
	await _shot("details")
	assert(dev.press("목표 해제"))
	assert(Save.user.mythic_goal.is_empty())
	dev.finish()
