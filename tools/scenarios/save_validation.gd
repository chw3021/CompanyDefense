## 저장 데이터 검증은 프로젝트 이름을 바꾼 격리 복사본에서 실행한다.
extends Node


func run(dev) -> void:
	if not OS.has_feature("editor") or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("앱 이름을 바꾼 별도 테스트 프로젝트에서만 실행하세요.")
		get_tree().quit(1)
		return
	Save.reset()
	Save.create_user("복구테스트", true)
	Save.record_session({"kills": 21, "hires": 6, "damage": 830, "games": 1})
	Save.set_desk_prefs(1, [Vector2i(1, 1), Vector2i(2, 1)])
	Save.register_awakening(GameData.MYTHICS.keys()[0])
	Save.user.story_seen = {"enter_1": true}
	Save.user.audit = {"week": 2900, "score": 3000024, "waves": 3, "won": false}
	Save.user.executive_skills = ["meeting", "overtime"]
	Save.user.office_style = {"floor": "base"}
	Save.user.seen_enemies = ["printer"]
	Save.user.achievements = {"wins": 1}
	Save.user.achievement_ad = {"wins:0": true}
	Save.user["pass"].claimed_free = [1]
	Save.time_ad_left()
	Save.save()
	var profile := Save.export_user_json()
	var file_text := FileAccess.get_file_as_string(Save.SAVE_PATH)
	assert(Save.valid_user(Save.user))
	assert(not Save.parse_user_json(profile).is_empty())
	var run_state := Battle.new()
	run_state.setup(StageDefs.ENDLESS_ID, 72.0)
	assert(EndlessRun.write(run_state, false))
	run_state.free()
	var run_text := FileAccess.get_file_as_string(EndlessRun.PATH)
	assert(not run_text.is_empty())
	var invalid := [
		{"name": []}, {"name": ""}, {"name": "김\n사원"}, {"name": "a".repeat(11)},
		{"gold": 1.5}, {"gold": -100}, {"gold": "12"}, {"gold": 1e25}, {"time": {}},
		{"towers": {"tower_hr1": 31}}, {"hobbies": {"stock": -1}}, {"equipment": {"badge": 101}},
		{"best_scores": {"4": []}}, {"stage_stars": {"1": 4}}, {"max_cleared": 9},
		{"best_scores": {"9999999999999999999999": 5}}, {"executive_skills": ["meeting", "meeting"]},
		{"seen_enemies": [true]}, {"executive_skills": [[], {}]}, {"mythic_book": {"x": {"count": 1, "damage": "3"}}},
		{"daily": {"date": Missions.today(), "bonus_claimed": false, "missions": [null, {}, 9]}},
		{"stats": {"kills": null}}, {"kills": []}, {"achievements": {"wins": -1}}, {"achievement_ad": 0},
		{"pass": {"claimed_free": [0]}}, {"pass": {"xp": -1}}, {"ads_daily": {"corp": 9999}},
		{"onboarding": {"phase": "badge"}}, {"onboarding": {"phase": "unknown"}}, {"onboarding": {"phase": "complete", "step": -1}},
		{"office_style": {"floor": []}}, {"story_seen": {"enter_1": 1}}, {"mails": [null]},
		{"mails": [{"claimed": false, "gold": 3, "time": 0, "title": "받기", "content": []}]},
		{"desk_prefs": {"1": {"0": ["-1,2"]}}}, {"desk_prefs": {"1": {"0": [11]}}},
		{"audit": {"week": 1, "score": 3, "waves": -1, "won": false}}, {"audit": {"week": []}},
		{"extra": [[[[[[["too deep"]]]]]]]},
	]
	for change in invalid:
		var bad := Save.user.duplicate(true)
		bad.merge(change, true)
		assert(not Save.valid_user(bad), str(change))
		assert(not Save.import_user_json(JSON.stringify(bad)).is_empty(), str(change))
	for text in ["", "{", "[]", '{"name":"테스트"}', profile + " ".repeat(Save.MAX_USER_BYTES)]:
		assert(not Save.import_user_json(text).is_empty())
	assert(Save.export_user_json() == profile)
	assert(FileAccess.get_file_as_string(Save.SAVE_PATH) == file_text)
	assert(FileAccess.get_file_as_string(EndlessRun.PATH) == run_text)
	var old := {"name": "이전사원", "gold": 124, "time": 5, "towers": {"tower_hr1": 4},
			"equipment": {"badge": 3}, "desk_prefs": {"1": ["1,1"]}, "max_cleared": 3}
	assert(Save.import_user_json(JSON.stringify(old)).is_empty())
	assert(Save.user.equipment.badge == 30 and Save.stars_for(3) == 1 and Save.desk_prefs(1, 0) == ["1,1"])
	assert(not FileAccess.file_exists(EndlessRun.PATH))
	assert(Save.import_user_json(profile).is_empty())
	assert(Save.user.onboarding.phase == "badge" and Save.user.story_seen.enter_1 and Save.user.audit.score == 3000024)
	assert(Save.unclaimed_mail_count() == 1 and Missions.claimable_count(Save.user) >= 0)
	dev.say("save validation PASS")
	dev.finish()
