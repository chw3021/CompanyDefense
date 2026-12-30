## 기본값과 기존 저장소는 모두 테스트용이다. 정식 빌드에서만 별개의 저장소를 선택한다.
extends RefCounted

static var live := OS.has_feature("live_service") or (OS.has_feature("editor") and bool(ProjectSettings.get_setting("testing/live_profile", false)))
static var prefix := "user://live-" if live else "user://"
static var tag := "live" if live else "test"


static func matches(profile: Dictionary) -> bool:
	return profile.get("service_channel", "test") == tag
