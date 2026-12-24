# 저장 경로가 분리된 테스트 프로젝트에서 탭별 수령, 정렬, 중복 지급 방지를 확인한다.
extends Node

var dev
var saves := 0


func _shot(id: String) -> void:
	await dev.frames(4)
	if DisplayServer.get_name() != "headless":
		await dev.shot(id)


func _button(text: String) -> Button:
	return dev.find_button(get_tree().root, text)


func _check_badges(daily: int, achievements: int) -> void:
	for pair in [["일일 미션", daily], ["업적", achievements]]:
		var badge: Label = _button(pair[0]).get_node("RewardCount")
		assert(badge.visible == (pair[1] > 0) and badge.text == str(pair[1]))
	var main = get_tree().current_scene
	assert(main._mission_badge.visible == (daily + achievements > 0))
	assert(main._mission_badge.text == str(daily + achievements))


func run(p_dev) -> void:
	dev = p_dev
	if ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스" or not OS.is_debug_build():
		push_error("앱 이름을 변경한 테스트 복사본에서만 실행하세요.")
		get_tree().quit(1)
		return
	Save.reset()
	Save.create_user("테스터")
	Save.user.max_cleared = 2
	Save.user.games_played = 6
	Save.user.games_won = 3
	Save.user.round_best = 12
	Save.user.daily = {"date": Missions.today(), "bonus_claimed": false, "missions": [
		{"id": "play", "progress": 3, "claimed": true},
		{"id": "boss", "progress": 2, "claimed": false},
		{"id": "win", "progress": 1, "claimed": false},
	]}
	Save.record_session({"boss_kills": 12, "merges": 12, "hires": 30, "skills": 120, "max_grade": 4})
	await UI.go("res://scenes/main.tscn")
	await dev.wait(0.6)
	await _shot("mis_00_main")
	var main := get_tree().current_scene
	main.open_missions()
	await dev.wait(0.5)
	await _shot("mis_01_daily")
	_check_badges(3, 11)
	assert(_button("일괄 수령 (3)") != null)
	# 미수령 보너스까지 모두 수령 완료 카드보다 위에 있어야 한다.
	var claimed_y := _button("광고 +50%").global_position.y
	var ready := 0
	for button in main.find_children("*", "Button", true, false):
		if button.text == "받기":
			assert(button.global_position.y < claimed_y)
			ready += 1
	assert(ready == 3)
	var gold := Save.gold()
	var time := int(Save.user.time)
	Save.changed.connect(func(): saves += 1)
	await dev.tap(_button("일괄 수령").get_global_rect().get_center())
	assert(saves == 1 and Save.gold() == gold + 1200 and Save.user.time == time + 1)
	assert(_button("일괄 수령").disabled and Save.claim_all_mission_rewards(true) == 0)
	_check_badges(0, 11)
	await _shot("mis_01_receipt")
	await dev.tap(_button("업적").get_global_rect().get_center())
	await dev.wait(1.5)
	await _shot("mis_02_achievements")
	assert(_button("일괄 수령 (11)") != null)
	assert(dev.press("받기"))
	assert(Save.user.achievements.bosses == 1)
	_check_badges(0, 10)
	await dev.tap(_button("일괄 수령").get_global_rect().get_center())
	assert(saves == 3 and Save.gold() == gold + 1200 + 5000)
	assert(_button("일괄 수령").disabled and Save.claim_all_mission_rewards(false) == 0)
	assert(saves == 3 and Save.user.get("achievement_ad", {}).is_empty())
	_check_badges(0, 0)
	await dev.wait(1.6)
	await _shot("mis_03_claimed")
	# 업적 두 단계의 광고 보상은 선택할 때만 한 단계씩 지급된다.
	Save.user.ads_removed = true
	assert(dev.press("광고 +50%"))
	assert(Save.gold() == gold + 6200 + 500)
	assert(dev.press("광고 +50%"))
	assert(Save.gold() == gold + 6200 + 500 + 150)
	assert(dev.press("닫기"))
	await dev.wait(0.3)
	assert(_button("일괄 수령") == null)
	dev.say("mission rewards PASS")
	dev.finish()
