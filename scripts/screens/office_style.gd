## 외형은 능력치 데이터와 분리한다. 색상 배열은 기본색, 밝은색, 강조색 순서다.
extends RefCounted

const BASE := "default"
const TITLES := {"floor": "바닥", "desk": "책상", "wall": "벽지", "room": "회의실", "uniform": "직원 스킨", "frame": "테두리"}
const CATALOG := {
	"floor": {
		"default": {"name": "근무지 기본", "colors": []},
		"mint": {"name": "민트 타일", "colors": ["477875", "c6f5e7", "46c7ae"]},
		"sand": {"name": "오크 마루", "stars": 3, "colors": ["a97452", "ffe3b9", "e8ac63"]},
		"velvet": {"name": "포도빛 카펫", "stars": 6, "colors": ["5a407b", "b5a7e8", "9275ca"]},
		"stellar": {"name": "별빛 사무실", "mythic": true, "colors": ["202650", "7382cc", "c29cff"]},
	},
	"desk": {
		"default": {"name": "부서 기본", "colors": []},
		"wood": {"name": "월넛 책상", "stars": 3, "colors": ["663d31", "e1ae74", "95623d"]},
		"glass": {"name": "유리 책상", "stars": 12, "colors": ["245a80", "9eeafb", "4cb5d4"]},
		"gold": {"name": "황금 책상", "stars": 24, "colors": ["955119", "ffdf72", "ffc137"]},
		"stellar": {"name": "은하 책상", "mythic": true, "colors": ["3c2969", "b49bff", "8160c6"]},
	},
	"wall": {
		"default": {"name": "도시의 밤", "colors": ["244572", "101e38", "bedfff"], "art": 3},
		"garden": {"name": "실내 정원", "stars": 6, "colors": ["205f52", "0b3038", "abf8c7"], "art": 1},
		"sunset": {"name": "노을 전망", "stars": 12, "colors": ["9b495b", "432539", "ffd790"], "art": 2},
		"stellar": {"name": "별이 뜨는 밤", "mythic": true, "colors": ["544483", "1d1944", "bceafe"], "art": 3},
	},
	"room": {
		"default": {"name": "회의실 기본", "colors": ["5a2430", "7a3040", "ff657a"]},
		"teal": {"name": "전략 회의실", "stars": 6, "colors": ["1a3b48", "205e61", "4affd5"]},
		"executive": {"name": "임원 회의실", "stars": 18, "colors": ["512f1b", "7a4930", "ffd865"]},
		"stellar": {"name": "별빛 회의실", "mythic": true, "colors": ["261850", "4d367e", "b9ceff"]},
	},
	"uniform": {
		"default": {"name": "개인 복장"}, "formal": {"name": "기념식 정장"},
		"casual": {"name": "자율 복장", "stars": 3}, "night": {"name": "야근 복장", "stars": 12},
		"winter": {"name": "겨울 출근길", "stars": 18},
	},
	"frame": {
		"default": {"name": "기본 테두리"}, "hr": {"name": "인사의 달인"},
		"dv": {"name": "개발의 달인"}, "sl": {"name": "영업의 달인"},
	},
}
const ROLES := ["1", "2", "3", "4", "5_1", "5_2", "7", "6_1", "6_2", "6_3"]
static var _sprites := {}


static func category(part: String) -> String:
	return "uniform" if part in GameData.TEAMS else part


static func lock_reason(part: String, id: String) -> String:
	var tab := category(part)
	if not CATALOG.has(tab) or not CATALOG[tab].has(id):
		return "선택할 수 없습니다."
	var d: Dictionary = CATALOG[tab][id]
	if d.has("stars") and Save.total_stars() < d.stars:
		return "별 %d개" % d.stars
	if d.get("mythic", false) and Save.user.get("mythic_book", {}).size() < GameData.MYTHICS.size():
		return "신화 9명 등록"
	if tab == "frame" and id != BASE and not Save.has_frame(id):
		return "%s팀 신화 3명" % GameData.team_name(id)
	return ""


static func equipped() -> Dictionary:
	var result := {}
	var data = Save.user.get("office_style", {})
	for part in ["floor", "desk", "wall", "room", "hr", "dv", "sl", "frame"]:
		var id := str(data.get(part, BASE)) if data is Dictionary else BASE
		if part == "frame":
			id = str(Save.user.get("frame", ""))
		result[part] = id if lock_reason(part, id).is_empty() else BASE
	return result


static func apply(draft: Dictionary) -> bool:
	for part in equipped():
		if not draft.has(part) or not lock_reason(part, draft[part]).is_empty():
			return false
	var data := draft.duplicate()
	Save.user.frame = "" if data.frame == BASE else data.frame
	data.erase("frame")
	Save.user.office_style = data
	Save.save()
	return true


static func sprite(data: Dictionary, style: String = "") -> Texture2D:
	if style == "":
		var look = Save.user.get("office_style", {})
		style = str(look.get(data.team, BASE)) if look is Dictionary else BASE
		if style != BASE and not lock_reason("uniform", style).is_empty():
			style = BASE
	var key: String = style + data.towerId
	if not _sprites.has(key):
		if style == BASE:
			_sprites[key] = load(GameData.asset(data.towerSpritePath))
		else:
			var tile := AtlasTexture.new()
			tile.atlas = load("res://assets/tower/uniform_%s.svg" % style)
			var role: String = data.towerId.trim_prefix("tower_" + data.team)
			var col := ROLES.find(role)
			var row := GameData.TEAMS.find(data.team)
			tile.region = Rect2(col * 128, row * 128, 128, 128)
			tile.filter_clip = true
			_sprites[key] = tile
	return _sprites[key]


static func palette(part: String, id: String, fallback: Array = []) -> Array:
	var colors: Array = CATALOG[part][id].colors
	return colors if not colors.is_empty() else fallback
