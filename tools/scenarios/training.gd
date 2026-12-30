## 빈 프로필을 쓰는 별도 프로젝트 사본에서 --dev-script=res://tools/scenarios/training.gd 로 실행한다.
extends Node

const Flow = preload("res://scripts/autoload/onboarding.gd")
const Practice = preload("res://scripts/screens/training_battle.gd")


func run(dev) -> void:
	if not OS.has_feature("editor") or Save.has_user() or ProjectSettings.get_setting("application/config/name") == "컴퍼니 디펜스":
		push_error("사용자 저장소와 분리한 빈 테스트 프로젝트에서만 실행할 수 있습니다.")
		get_tree().quit(1)
		return
	Save.create_user("테스터", true)
	Save.set_pending_run_seed(1234)
	var before := Save.user.duplicate(true)
	await UI.go(Flow.TRAINING, func(s): s.replay = true)
	var screen = get_tree().current_scene
	var battle: Battle = screen.battle
	await _shot(dev, "01-welcome")
	dev.press("교육 시작")
	dev.press("고용")
	assert(battle.coins == 200 and battle.session.hires == 1)
	await _shot(dev, "02-move")
	await _drag(screen, Practice.FIRST, Vector2i.ZERO)
	assert(battle.tower_at_cell(Practice.FIRST) != null)
	await _drag(screen, Practice.FIRST, Practice.FRONT)
	assert(battle.tower_at_cell(Practice.FRONT) != null)
	dev.press("웨이브 시작")
	await dev.frames(10)
	dev.press("건너뛰기")
	await dev.frames(15)
	assert(battle.paused and battle.wave_running)
	dev.press("계속하기")
	await dev.frames(15)
	assert(not battle.paused)
	dev.press("두 배속")
	assert(battle.speed == 2.0)
	await _wait_wave(dev, battle)
	assert(battle.kills == 3 and battle.wave_index == 1)
	dev.press("고용")
	await _shot(dev, "03-merge")
	await _drag(screen, Practice.SECOND, Practice.FRONT)
	assert(battle.session.merges == 1 and battle.towers[0].grade == 2)
	var coins := battle.coins
	dev.press("개발팀 강화")
	assert(battle.team_level.dv == 2 and battle.coins == coins - 50)
	dev.press("보스 웨이브")
	await dev.frames(35)
	await _shot(dev, "04-boss")
	await _wait_wave(dev, battle)
	assert(battle.won and battle.session.boss_kills == 1)
	assert(Save.user == before and Save.pending_run_seed() == 1234)
	await _shot(dev, "05-complete")
	dev.press("교육 마치기")
	await dev.frames(35)
	assert(get_tree().current_scene.scene_file_path == Flow.MAIN)

	# 최초 교육에서 동작 대행, 중간 재시작, 보스전 직전 복구를 검증한다.
	Flow.start_training()
	await dev.frames(35)
	for label in ["교육 시작", "고용", "대신 이동하기", "웨이브 시작"]:
		dev.press(label)
	assert(Flow.training_step() == 3)
	await UI.go(Flow.TRAINING)
	screen = get_tree().current_scene
	assert(screen.battle.session.hires == 1 and not screen.battle.wave_running)
	dev.press("웨이브 시작")
	await _wait_wave(dev, screen.battle)
	for label in ["고용", "대신 승진하기", "개발팀 강화"]:
		dev.press(label)
	assert(Flow.training_step() == 7)
	await UI.go(Flow.TRAINING)
	screen = get_tree().current_scene
	assert(screen.battle.wave_index == 1 and screen.battle.team_level.dv == 2)
	dev.press("보스 웨이브")
	await _wait_wave(dev, screen.battle)
	assert(Flow.training_step() == 8)
	await UI.go(Flow.TRAINING)
	assert(get_tree().current_scene.battle.won)
	assert(Save.user.gold == before.gold and Save.user.time == before.time)
	dev.press("교육 마치기")
	await dev.frames(35)
	assert(Flow.phase() == "reward")
	dev.press("받고 출근하기")
	await dev.frames(35)
	assert(Flow.phase() == "complete" and Save.user.gold == before.gold + 500)
	await UI.go(Flow.TRAINING, func(s): s.replay = true)
	dev.press("건너뛰기")
	await dev.frames(15)
	dev.press("교육 종료")
	await dev.frames(35)
	assert(get_tree().current_scene.scene_file_path == Flow.MAIN)
	assert(Flow.phase() == "complete" and Save.user.gold == before.gold + 500)
	dev.say("training: PASS")
	dev.finish()


func _drag(screen, from: Vector2i, to: Vector2i) -> void:
	var transform: Transform2D = screen._board.get_global_transform()
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	button.position = transform * screen.battle.cell_center(from)
	get_viewport().push_input(button, true)
	await get_tree().process_frame
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = transform * screen.battle.cell_center(to)
	motion.relative = motion.position - button.position
	get_viewport().push_input(motion, true)
	await get_tree().process_frame
	button.pressed = false
	button.position = motion.position
	get_viewport().push_input(button, true)
	await get_tree().process_frame


func _wait_wave(dev, battle: Battle) -> void:
	for frame in 1200:
		if not battle.wave_running:
			break
		await get_tree().process_frame
	assert(not battle.wave_running)
	await dev.frames(3)


func _shot(dev, id: String) -> void:
	if DisplayServer.get_name() != "headless":
		await dev.shot(id)
