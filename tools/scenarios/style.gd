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
	var initial := UI.Style.equipped()
	assert(initial.hr == "default" and initial.frame == "default")
	assert(not UI.Style.lock_reason("desk", "gold").is_empty())
	assert(not UI.Style.lock_reason("floor", "stellar").is_empty())
	assert(not UI.Style.lock_reason("frame", "dv").is_empty())
	var forgery := initial.duplicate()
	forgery.dv = "winter"
	assert(not UI.Style.apply(forgery))
	assert(UI.Style.equipped() == initial)
	await UI.go("res://scenes/main.tscn")
	var main = get_tree().current_scene
	await _shot("lobby")
	assert(dev.press("사무실 꾸미기"))
	await dev.wait(0.4)
	assert(dev.press("별빛 사무실"))
	await _shot("locked")
	assert(UI.Style.equipped() == initial)
	assert(dev.press("취소"))
	await dev.wait(0.3)
	for id in StageDefs.CAMPAIGN:
		Save.user.stage_stars[str(id)] = 3
	Save.user.max_cleared = 8
	for id in GameData.MYTHICS:
		Save.register_awakening(id)
	assert(Save.total_stars() == 24)
	Save.save()
	assert(dev.press("사무실 꾸미기"))
	await dev.wait(0.3)
	assert(dev.press("별빛 사무실"))
	await dev.frames(2)
	for pair in [["책상","황금 책상"], ["벽지","별이 뜨는 밤"], ["회의실","별빛 회의실"]]:
		assert(dev.press(pair[0]))
		await dev.frames(2)
		assert(dev.press(pair[1]))
		await dev.frames(2)
	await _shot("office")
	assert(dev.press("직원 스킨"))
	await dev.frames(2)
	for pair in [["인사팀","겨울 출근길"], ["개발팀","야근 복장"], ["영업팀","자율 복장"]]:
		assert(dev.press(pair[0]))
		await dev.frames(2)
		assert(dev.press(pair[1]))
		await dev.frames(2)
	await _shot("wardrobe")
	assert(dev.press("테두리"))
	await dev.frames(2)
	assert(dev.press("개발의 달인"))
	await _shot("frame")
	assert(dev.press("적용"))
	await dev.wait(0.35)
	Save.replace_user(JSON.parse_string(Save.export_user_json()))
	var look := UI.Style.equipped()
	assert(look.floor == "stellar" and look.desk == "gold" and look.wall == "stellar" and look.room == "stellar")
	assert(look.hr == "winter" and look.dv == "night" and look.sl == "casual" and look.frame == "dv")
	assert(main._avatar.visible)
	for style in UI.Style.CATALOG.uniform:
		var regions := {}
		for id in GameData.towers:
			var t: Dictionary = GameData.towers[id]
			var sprite := UI.Style.sprite(t, style)
			assert(sprite and sprite.get_width() == 128 and sprite.get_height() == 128)
			if style != UI.Style.BASE:
				assert(sprite is AtlasTexture and sprite.atlas)
				assert(not regions.has(sprite.region))
				assert(Rect2(Vector2.ZERO, sprite.atlas.get_size()).encloses(sprite.region))
				assert(sprite.get_image().get_used_rect().size.x > 32)
				regions[sprite.region] = true
	main.show_tab(1)
	await _shot("staff")
	var levels: Dictionary = Save.user.towers.duplicate()
	await UI.go("res://scenes/stage.tscn", func(s): s.stage_id = 4)
	var scene = get_tree().current_scene
	var game: Battle = scene.battle
	game.set_process(false)
	var i := 0
	for team in GameData.TEAMS:
		for role in ["1","2","4","5_1","7","6_2"]:
			game._place("tower_" + team + role, Vector2i(2 + i % 6, [2,3,7][i/6]))
			i += 1
	scene._refresh_hud()
	await dev.wait(2.6)
	await _shot("battle")
	assert(game.towers.size() == 18 and Save.user.towers == levels)
	# 인사기록부와 별점이 없는 이전 세이브로 바꾸면 잠긴 외형이 적용되지 않는다.
	var legacy := Save.user.duplicate(true)
	legacy.mythic_book = {}
	legacy.stage_stars = {}
	Save.replace_user(legacy)
	assert(UI.Style.equipped() == initial)
	dev.finish()
