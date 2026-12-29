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


func _check_daily_unlocks() -> void:
	var user := {"max_cleared": 0, "towers": {}}
	for i in 64:
		user.name = "신입%d" % i
		user.erase("daily")
		var missions: Array = Missions.daily(user).missions
		var ids := {}
		for m in missions:
			assert(m.id not in ["round", "mythic"])
			ids[m.id] = true
		assert(ids.size() == Missions.DAILY_COUNT)
	# 당일 저장의 진행도, 수령, 광고 보상을 보존하고 잠긴 항목만 교체한다.
	var played := {"id": "play", "progress": 1, "claimed": false}
	var claimed := {"id": "boss", "progress": 2, "claimed": true, "ad_bonus": true}
	var locked := {"id": "round", "progress": 0, "claimed": false}
	user.daily = {"date": Missions.today(), "bonus_claimed": false, "missions": [played, claimed, locked]}
	var fixed: Array = Missions.daily(user).missions
	assert(is_same(fixed[0], played) and played.progress == 1)
	assert(is_same(fixed[1], claimed) and claimed.claimed and claimed.ad_bonus)
	assert(fixed[2].id not in ["play", "boss", "round", "mythic"])
	assert(fixed[2].progress == 0 and not fixed[2].claimed)
	var snapshot := fixed.duplicate(true)
	user.max_cleared = 3
	assert(Missions.daily(user).missions == snapshot)
	var mythic := {"id": "mythic", "progress": 0, "claimed": false}
	user.daily.missions = [locked, mythic, played]
	fixed = Missions.daily(user).missions
	assert(is_same(fixed[0], locked) and fixed[1].id != "mythic")
	for id in GameData.tower_ids:
		if GameData.towers[id].team == "dv":
			user.towers[id] = GameData.MYTHIC_UNLOCK_LEVEL
	user.daily.missions = [locked, mythic, played]
	assert(is_same(Missions.daily(user).missions[1], mythic))


func run(p_dev) -> void:
	dev = p_dev
	if ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스" or not OS.is_debug_build():
		push_error("앱 이름을 변경한 테스트 복사본에서만 실행하세요.")
		get_tree().quit(1)
		return
	_check_daily_unlocks()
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
	assert(dev.press("광고 +50%"))
	# 시스템 대체 글꼴이 없는 웹에서도 광고 안내 전체가 게임 글꼴로 표시되어야 한다.
	var notice: Label = UI._toast_layer.get_child(-1).get_child(0)
	assert(notice.text == "광고 시청 중 (미션 추가 보상)")
	var font := notice.get_theme_font("font")
	assert(font == UI.theme.default_font and font.has_char(0x2026) and font.has_char(0xD7A3))
	for i in notice.text.length():
		assert(font.has_char(notice.text.unicode_at(i)))
	await dev.wait(0.2)
	await _shot("mis_04_ad")
	await dev.wait(0.4)
	assert(Save.gold() == gold + 6200 + 500)
	Save.user.ads_removed = true
	assert(dev.press("광고 +50%"))
	assert(Save.gold() == gold + 6200 + 500 + 150)
	assert(dev.press("닫기"))
	await dev.wait(0.3)
	assert(_button("일괄 수령") == null)
	dev.say("mission rewards PASS")
	dev.finish()
