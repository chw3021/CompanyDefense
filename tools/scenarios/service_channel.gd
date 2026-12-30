extends Node


func run(dev) -> void:
	if not OS.has_feature("editor") or not Save.Channel.live or not ProjectSettings.get_setting("application/config/name").begins_with("company-onboarding-"):
		get_tree().quit(1)
		return
	assert(not Save.has_user() and not Account.is_linked())
	assert(Account.API_KEY.is_empty() and Account.DB_URL.is_empty() and Account.DELETE_URL.is_empty())
	assert(not Account.has_legacy() and not Save.is_rich())
	assert(Save.SAVE_PATH != "user://save.json" and Save.SETTINGS_PATH != "user://settings.cfg")
	assert(Account.ACCOUNT_PATH != "user://account.json" and Account.AVATAR_PATH != "user://avatar.bin")
	assert(EndlessRun.PATH != "user://endless.run" and EndlessRun.WEB_KEY != "CompanyDefense.endless")
	var test := {"name": "테스트", "gold": 99999, "time": 5, "towers": {}}
	assert(not Save.valid_user(test) and not Save.replace_user(test))
	test.service_channel = "test"
	assert(not Save.valid_user(test) and not Save.replace_user(test))
	assert(Save.create_user("정식", true))
	assert(Save.user.gold == 1000 and Save.valid_user(Save.user))
	assert(not Save.import_user_json(JSON.stringify(test)).is_empty())
	assert(Save.write_json("user://save.json", test))
	Save._load()
	assert(Save.user.name == "정식")
	assert(await Account.delete_data() == "")
	assert(not Save.has_user() and FileAccess.file_exists("user://save.json"))
	dev.say("service channel PASS")
	dev.finish()
