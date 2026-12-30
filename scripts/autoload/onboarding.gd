## 가입 전에는 기기 설정에, 사원증 발급 이후에는 저장본에 교육 진도를 보관한다.
extends RefCounted

const MAIN := "res://scenes/main.tscn"
const WELCOME := "res://scenes/welcome.tscn"
const TRAINING := "res://scenes/training.tscn"


static func is_new_hire() -> bool:
	return Save.user.get("onboarding") is Dictionary and not Save.user.onboarding.is_empty()


static func phase() -> String:
	if not Save.has_user():
		return "prologue"
	return Save.user.onboarding.get("phase", "complete") if is_new_hire() else "complete"


static func enter() -> void:
	match phase():
		"prologue", "badge", "reward":
			UI.go(WELCOME)
		"training":
			UI.go(TRAINING)
		_:
			UI.go(MAIN)


static func start_training(skip := false) -> void:
	if phase() == "badge":
		Save.user.onboarding.phase = "reward" if skip else "training"
		Save.save()
		enter()


static func training_step() -> int:
	return clampi(int(Save.user.onboarding.get("step", 0)), 0, 8) if is_new_hire() else 0


static func set_training_step(step: int) -> void:
	if phase() == "training" and training_step() != step:
		Save.user.onboarding.step = clampi(step, 0, 8)
		Save.save()


static func finish_training(replay: bool) -> void:
	if replay:
		UI.go(MAIN)
	elif phase() == "training":
		Save.user.onboarding.phase = "reward"
		Save.save()
		enter()


static func collect_welcome() -> void:
	if phase() != "reward":
		return
	var state: Dictionary = Save.user.onboarding
	var previous := Save.user.duplicate(true)
	state.phase = "complete"
	# 기존 입사 축하 메일을 사용해 교육 수료와 건너뛰기에 같은 보상을 한 번만 준다.
	for mail in Save.user.mails:
		if mail.get("id") == state.get("welcome_id") and not mail.claimed:
			mail.claimed = true
			Save.user.gold += int(mail.gold)
			Save.user.time += int(mail.time)
			break
	if Save.commit_change(previous):
		UI.go(MAIN)
