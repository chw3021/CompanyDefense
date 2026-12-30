extends Node


func run(dev) -> void:
	if not OS.has_feature("editor") or not ProjectSettings.get_setting("application/config/name").begins_with("company-onboarding-"):
		get_tree().quit(1)
		return
	Save.reset()
	assert(Save.create_user("보관함"))
	Save.user.corp_card = 80
	assert(Save.save())
	var path := Save.SAVE_PATH
	var original := Save.export_user_json()
	var mail: Dictionary = Save.user.mails[0]
	Save.SAVE_PATH = "user://missing/path.json"
	for id in ["no_banner", "gold_s", "pass_prem"]:
		assert(Save.buy_shop_item(id).begins_with("저장"))
		assert(Save.export_user_json() == original)
	assert(not Save.claim_mail(mail))
	assert(not mail.claimed and Save.export_user_json() == original)
	assert(not Save.buy_level("towers", GameData.tower_ids[0], 100))
	assert(Save.export_user_json() == original)
	Save.SAVE_PATH = path
	assert(Save.claim_mail(mail))
	assert(not Save.claim_mail(mail))
	assert(Save.buy_shop_item("gold_s") == "구매가 완료되었습니다.")
	assert(Save.gold() == 2500 and Save.corp_card() == 77)
	assert(Save._write_text(path, "{"))
	assert(Save._write_text(path + ".bak", "{}"))
	Save.user = {}
	Save._load()
	assert(Save.gold() == 1000 and Save.corp_card() == 80)
	assert(FileAccess.file_exists(path + ".damaged"))
	Save.SAVE_PATH = "user://missing/path.json"
	Save.record_stage_result(1, true, 300, 120)
	assert(Save.pending_save)
	Save.SAVE_PATH = path
	assert(Save.save() and not Save.pending_save)
	assert(Save.gold() == 1120)
	Save.reset()
	for suffix in ["", ".bak", ".bak2", ".damaged"]:
		assert(not FileAccess.file_exists(path + suffix))
	Save.sync_clock("Thu, 01 Jan 2026 00:00:00 GMT")
	assert(absi(Save.service_time() - 1767225600) < 2)
	dev.say("storage PASS")
	dev.finish()
