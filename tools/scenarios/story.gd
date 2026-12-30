extends Node

const Story = preload("res://scripts/stage/story.gd")
const Equipment = preload("res://scripts/screens/tabs/equipment_tab.gd")

var dev


func _shot(label: String) -> void:
	await dev.frames(14)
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
	await UI.go("res://scenes/stage.tscn")
	assert(not get_tree().has_group("ui_modal") and not Save.user.has("story_seen"))
	Save.user["onboarding"] = {"phase": "complete"}
	await UI.go("res://scenes/stage.tscn")
	var scene = get_tree().current_scene
	scene._on_wave_pressed()
	assert(not scene.battle.wave_running and Save.user.story_seen.enter_1)
	await _shot("brief")
	assert(dev.press("건너뛰기"))
	await dev.frames(12)
	assert(not get_tree().has_group("ui_modal"))
	scene.battle._place("tower_hr1", Vector2i(1, 1))
	scene.battle._place("tower_sl1", Vector2i(2, 1))
	scene.battle._place("tower_dv1", Vector2i(2, 2))
	scene._refresh_hud()
	assert(Save.user.story_seen.cooperation and not get_tree().has_group("ui_modal"))
	await _shot("lesson")
	scene.battle.wave_index = scene.battle.wave_count()
	scene.battle._end(true)
	await dev.frames(48)
	assert(Save.stars_for(1) > 0)
	await _shot("result")
	Save.replace_user(JSON.parse_string(Save.export_user_json()))
	await UI.go("res://scenes/stage.tscn")
	scene = get_tree().current_scene
	assert(not get_tree().has_group("ui_modal"))
	Story.open_archive(scene)
	await _shot("archive")
	var endings := get_tree().get_first_node_in_group("ui_modal").find_children("*", "Button", true, false)
	var opened := 0
	for btn in endings:
		if btn.text == "퇴근 기록" and not btn.disabled:
			opened += 1
	assert(opened == 1)
	assert(dev.press("퇴근 기록"))
	await _shot("ending")
	var popup: Control = get_tree().get_nodes_in_group("ui_modal").back()
	assert(get_tree().get_nodes_in_group("ui_modal").size() == 2)
	UI.close_modal(popup)
	await dev.frames(12)
	assert(dev.press("실전 교육"))
	await _shot("lessons")
	assert(dev.press("닫기"))
	await dev.frames(12)
	await UI.go("res://scenes/stage.tscn", func(s): s.audit_week = Battle.Weekly.index())
	scene = get_tree().current_scene
	assert(Save.user.story_seen.weekly and not Save.user.story_seen.has("enter_%d" % scene.stage_id))
	assert(not get_tree().has_group("ui_modal"))
	await UI.go("res://scenes/stage.tscn")
	scene = get_tree().current_scene
	for id in StageDefs.CAMPAIGN.slice(1) + [StageDefs.ENDLESS_ID]:
		assert(Story.enter(scene, id) != null)
		assert(dev.press("대응 요령"))
		await _shot("story_%d" % id)
		assert(dev.press("배치 준비"))
		await dev.frames(12)
		assert(Story.enter(scene, id) == null)
		var result := UI.vbox(8)
		Story.append_result(result, id, id != StageDefs.ENDLESS_ID)
		assert(result.get_child_count() == 1)
		result.free()
	var equipment := Equipment.new()
	equipment.main = scene
	scene.add_child(equipment)
	Save.user.gold = 50000
	equipment._open(GameData.equipment_ids[0])
	var buy = dev.find_button(scene, "구매")
	assert(buy.action.call() and Save.user.story_seen.equipment)
	assert(Story.teach("equipment") == null)
	# 사무용품 안내가 사라진 뒤 무한 야근의 실제 정비 정책과 각성 조건을 확인한다.
	await dev.wait(4.6)
	Save.set_endless_auto_rest(true)
	for id in Save.user.towers:
		Save.user.towers[id] = GameData.MAX_TOWER_LEVEL
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = StageDefs.ENDLESS_ID)
	scene = get_tree().current_scene
	var battle: Battle = scene.battle
	battle.relics = 1
	scene._refresh_hud()
	assert(Save.user.story_seen.relic)
	battle.wave_index = 8
	battle._next_round()
	await dev.frames(16)
	assert(battle.resting and not is_instance_valid(scene._lesson) and dev.press("채택"))
	await _shot("policy")
	assert(Save.user.story_seen.policy and battle.policy_history.size() == 1)
	scene._clear_guidance()
	await dev.frames(2)
	battle._place("tower_dv5_1", battle.desk_cells[0])
	battle._place("tower_hr5_1", battle.desk_cells[1])
	battle._place("tower_sl5_2", battle.desk_cells[2])
	scene._refresh_hud()
	assert(Save.user.story_seen.mythic and not get_tree().has_group("ui_modal"))
	assert(Save.valid_user(Save.user))
	dev.say("story PASS")
	dev.finish()
