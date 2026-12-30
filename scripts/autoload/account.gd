# 구글 계정 연동과 클라우드 저장 (Firebase Auth REST + Realtime Database REST).
# 웹은 Google 로그인 리디렉션, Android는 Credential Manager 플러그인을 사용한다.
# 연동 정보(refresh token)는 user://account.json 에만 두고 클라우드 저장 데이터에는 넣지 않는다.
extends Node

const Guide = preload("res://scripts/screens/service_guide.gd")
const Channel = preload("res://scripts/autoload/service_channel.gd")
var WEB_STATE := "CompanyDefense.google.request." + Channel.tag
var DELETE_URL := "" if Channel.live else "https://us-central1-company-defense.cloudfunctions.net/deleteAccount"
const Weekly = preload("res://scripts/stage/weekly_audit.gd")

## 웹 redirect / 기기 코드 로그인이 끝나면 (error 가 "" 이면 성공)
signal login_done(error: String)
signal device_code_ready(user_code: String, url: String)
## 프로필(이름, 사진)이 바뀌었을 때 (연동, 해제, 사진을 다 받았을 때)
signal profile_changed

const TEST_API_KEY := "AIzaSyBR1kQXuUPKbRROAN8u-EHDOFcPna0ZM0E"
## OAuth 클라이언트 값은 커밋하지 않는 파일에 둔다 (account_keys.example.gd 참고, 웹 배포는 GitHub Actions 시크릿으로 만든다)
const KEYS_PATH := "res://scripts/autoload/account_keys.gd"
var API_KEY := "" if Channel.live else TEST_API_KEY
var DB_URL := "" if Channel.live else "https://company-defense-default-rtdb.firebaseio.com"
var ACCOUNT_PATH := Channel.prefix + "account.json"
var ANON_PATH := Channel.prefix + "anon.json"  # 구글 연동 전 닉네임 등록에 쓰는 기기별 익명 계정 {uid, refresh_token}
var AVATAR_PATH := Channel.prefix + "avatar.bin"  # 구글 프로필 사진 캐시 (원본 바이트)
const SCOPE := "openid email profile"
const UPLOAD_INTERVAL := 20.0
## 슈퍼계정 (골드/시간 무한, 전 스테이지와 직원 최대 레벨). Firebase 콘솔 > Authentication > 사용자의 UID 를 넣는다
const SUPER_UIDS: Array[String] = ["l9csSd4AsET2ciaLLVSLg6Ryv482", "poG6CZrbcNb6QWPbU4Bip54z1xf1", "31mb0ULOX0aGjdcAlDvV0qve74b2", "wPNsq70FCUQ21Cxd70U2Wv6ZLMJ2"]

var web_client_id := ""
## "TV 및 입력 제한 기기" 유형 OAuth 클라이언트 (기기 코드 로그인)
var device_client_id := ""
var device_client_secret := ""
var uid := ""
var email := ""
var display_name := ""
var photo_url := ""
var avatar: Texture2D  # 프로필 사진 (없거나 아직 못 받았으면 null)
var _profile_loading := false
var _refresh_token := ""
var _id_token := ""
var _expires_at := 0
var _dirty := false
var _uploading := false
var _weekly_sent := []  # 같은 기록을 세이브 업로드와 랭킹 조회 때마다 다시 쓰지 않는다.
var _login_attempt := 0
var redirecting := false
var delete_requested := false
var deletion := {}  # 재인증 결과는 메모리에만 보관한다.
var deleting := false
var sync_pending := false
var _etag := ""
var _anon := {}  # 구버전의 uid와 refresh_token
## 웹에서 로그인 페이지로 다녀온 직후의 결과. 타이틀이 뜰 때 take_pending() 으로 가져간다
var _pending: Variant = null


func _ready() -> void:
	if OS.has_feature("web"):
		return
	if Channel.live:
		# 정식 프로젝트가 준비되기 전에는 게스트만 허용한다.
		var project := str(ProjectSettings.get_setting("live/firebase_project", ""))
		var api := str(ProjectSettings.get_setting("live/firebase_api_key", ""))
		var client := str(ProjectSettings.get_setting("live/web_client_id", ""))
		if project == "company-defense" or not RegEx.create_from_string("^[a-z][a-z0-9-]{4,28}[a-z0-9]$").search(project) or api.is_empty() or api == TEST_API_KEY or client.is_empty():
			return
		API_KEY = api
		web_client_id = client
		DB_URL = "https://%s-default-rtdb.firebaseio.com" % project
		DELETE_URL = "https://us-central1-%s.cloudfunctions.net/deleteAccount" % project
	elif ResourceLoader.exists(KEYS_PATH):
		var keys: GDScript = load(KEYS_PATH)
		web_client_id = keys.WEB_CLIENT_ID
		device_client_id = keys.DEVICE_CLIENT_ID
		device_client_secret = keys.DEVICE_CLIENT_SECRET
	var data = JSON.parse_string(FileAccess.get_file_as_string(ACCOUNT_PATH)) if FileAccess.file_exists(ACCOUNT_PATH) else null
	if data is Dictionary:
		uid = data.get("uid", "")
		email = data.get("email", "")
		display_name = data.get("name", "")
		photo_url = data.get("photo", "")
		_refresh_token = data.get("refresh_token", "")
		sync_pending = data.get("sync_pending", false) or not Save.has_user() or not Guide.accepted("online")
		_etag = data.get("etag", "")
	var anon = JSON.parse_string(FileAccess.get_file_as_string(ANON_PATH)) if FileAccess.file_exists(ANON_PATH) else null
	if anon is Dictionary and anon.has("uid") and anon.has("refresh_token"):
		_anon = {"uid": anon.uid, "refresh_token": anon.refresh_token}
	# Save 가 먼저 로드되어 그때는 연동 정보를 몰랐으므로 여기서 슈퍼계정 혜택을 적용한다
	if is_super() and Save.has_user():
		Save.apply_rich_start()
		Save.save()
	Save.changed.connect(func(): _dirty = true)
	var timer := Timer.new()
	timer.wait_time = UPLOAD_INTERVAL
	timer.autostart = true
	timer.timeout.connect(_auto_upload)
	add_child(timer)
	if OS.has_feature("web"):
		delete_requested = str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('delete-account')")) == "1"
		if delete_requested:
			JavaScriptBridge.eval("history.replaceState(null, '', location.pathname + location.hash)")
		_consume_web_redirect()
	if not delete_requested and not redirecting:
		_load_profile()


func is_linked() -> bool:
	return uid != "" and _refresh_token != ""


func is_super() -> bool:
	return not Channel.live and is_linked() and not sync_pending and uid in SUPER_UIDS


func can_sync() -> bool:
	return is_linked() and not sync_pending and Guide.accepted() and Guide.accepted("online") and not deleting and not redirecting and not delete_requested and deletion.is_empty()


func has_legacy() -> bool:
	return not _anon.is_empty()


func pause_sync() -> bool:
	if not is_linked() or _uploading or deleting:
		return false
	sync_pending = true
	return _save_account()


func resume_sync() -> bool:
	if not is_linked() or not Guide.accepted() or not Guide.accepted("online"):
		return false
	sync_pending = false
	if not _save_account():
		sync_pending = true
		return false
	if is_super() and Save.has_user():
		Save.apply_rich_start()
		Save.save()
	_load_profile()
	return true


func use_redirect_login() -> bool:
	return OS.has_feature("web")


func can_reload_web() -> bool:
	# 로그인 결과를 처리하거나 클라우드에 변경 사항을 보내는 중에는 새 버전을 기다린다.
	if _pending != null or redirecting or deleting or _uploading or (can_sync() and _dirty):
		return false
	for child in get_children():
		if child is HTTPRequest:
			return false
	return true


func take_pending() -> Variant:
	var p = _pending
	_pending = null
	return p


func unlink() -> void:
	if is_linked() and Engine.has_singleton("CompanyGoogle"):
		var provider := Engine.get_singleton("CompanyGoogle")
		if provider.has_method("clearCredentialState"):
			provider.call_deferred("clearCredentialState")
	sync_pending = false
	_etag = ""
	_dirty = false
	_weekly_sent.clear()
	if Save.settings.has_section_key("service", "online"):
		Save.settings.erase_section_key("service", "online")
		Save.settings.erase_section_key("service", "online_at")
		Save.settings.save(Save.SETTINGS_PATH)
	uid = ""
	email = ""
	display_name = ""
	photo_url = ""
	avatar = null
	_refresh_token = ""
	_id_token = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACCOUNT_PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ACCOUNT_PATH + ".tmp"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(AVATAR_PATH))
	profile_changed.emit()


func _save_account() -> bool:
	return Save.write_json(ACCOUNT_PATH, {"uid": uid, "email": email, "refresh_token": _refresh_token,
			"name": display_name, "photo": photo_url, "sync_pending": sync_pending, "etag": _etag})


# ------------------------------------------------------------------ 프로필 (이름, 사진)

## 보여 줄 이름: 구글 이름이 없으면 이메일 앞부분
func profile_name() -> String:
	if display_name != "":
		return display_name
	return email.get_slice("@", 0)


## 연동돼 있으면 프로필 사진을 준비한다. 예전에 연동해 사진 주소가 없으면 한 번 조회해 온다
func _load_profile() -> void:
	if not can_sync() or _profile_loading:
		return
	_profile_loading = true
	var owner := uid
	if photo_url == "" and display_name == "" and await _ensure_token():
		var r := await _post_json("https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=" + API_KEY, {"idToken": _id_token})
		if uid != owner or not can_sync():
			_profile_loading = false
			return
		if r.code == 200 and r.data is Dictionary and not r.data.get("users", []).is_empty():
			var u: Dictionary = r.data.users[0]
			display_name = u.get("displayName", "")
			photo_url = u.get("photoUrl", "")
			_save_account()
	var bytes := PackedByteArray()
	if FileAccess.file_exists(AVATAR_PATH):
		bytes = FileAccess.get_file_as_bytes(AVATAR_PATH)
	elif photo_url != "":
		bytes = await _download(photo_url)
		if uid != owner or not can_sync():
			_profile_loading = false
			return
		if not bytes.is_empty():
			var f := FileAccess.open(AVATAR_PATH, FileAccess.WRITE)
			if f:
				f.store_buffer(bytes)
				f.close()
	avatar = _decode_image(bytes)
	_profile_loading = false
	profile_changed.emit()


func _download(url: String) -> PackedByteArray:
	var req := HTTPRequest.new()
	req.timeout = 20.0
	req.accept_gzip = false
	add_child(req)
	if req.request(url) != OK:
		req.queue_free()
		return PackedByteArray()
	var res: Array = await req.request_completed
	req.queue_free()
	return res[3] if res[0] == HTTPRequest.RESULT_SUCCESS and res[1] == 200 else PackedByteArray()


## PNG / JPG / WEBP 바이트를 텍스처로 (형식은 앞 몇 바이트로 구분)
static func _decode_image(bytes: PackedByteArray) -> Texture2D:
	if bytes.size() < 12:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0x89 and bytes[1] == 0x50:
		err = img.load_png_from_buffer(bytes)
	elif bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
		err = img.load_webp_from_buffer(bytes)
	return ImageTexture.create_from_image(img) if err == OK else null


# ------------------------------------------------------------------ 웹: 구글 로그인 페이지 이동

func start_redirect_login(for_delete := false) -> void:
	var state := Crypto.new().generate_random_bytes(24).hex_encode()
	# 리디렉션은 user://의 비동기 쓰기보다 먼저 일어날 수 있어 요청은 같은 탭에 보관한다.
	var payload := JSON.stringify({"state": state, "delete": for_delete, "owner": uid, "time": _now()})
	var saved = JavaScriptBridge.eval("(function(){try {sessionStorage.setItem('%s', %s);return 'ok'} catch(e){return ''}})()" % [WEB_STATE, JSON.stringify(payload)])
	if str(saved) != "ok":
		UI.toast("브라우저 저장 권한을 확인해 주세요.", UI.WARN)
		return
	redirecting = true
	JavaScriptBridge.force_fs_sync()
	# OAuth 클라이언트에 등록한 리디렉션 URI 와 글자까지 같아야 하므로 index.html 은 뗀다
	var page: String = str(JavaScriptBridge.eval("location.origin + location.pathname")).trim_suffix("index.html")
	var url := "https://accounts.google.com/o/oauth2/v2/auth?client_id=%s&redirect_uri=%s&response_type=token&scope=%s&state=%s&prompt=select_account" % [
			web_client_id, page.uri_encode(), SCOPE.uri_encode(), state]
	JavaScriptBridge.eval("window.location.href = %s" % JSON.stringify(url))


func _consume_web_redirect() -> void:
	var hash_text: String = str(JavaScriptBridge.eval("location.hash"))
	if not hash_text.contains("access_token=") and not hash_text.contains("error="):
		return
	JavaScriptBridge.eval("history.replaceState(null, '', location.pathname + location.search)")
	var params := {}
	for pair in hash_text.trim_prefix("#").split("&"):
		var kv := pair.split("=", true, 1)
		if kv.size() == 2:
			params[kv[0]] = kv[1].uri_decode()
	var stored = JavaScriptBridge.eval("(function(){try {const k='%s',v=sessionStorage.getItem(k);sessionStorage.removeItem(k);return v||'null'} catch(e){return 'null'}})()" % WEB_STATE)
	var expected = JSON.parse_string(str(stored))
	var error := ""
	redirecting = true
	if not params.has("access_token"):
		error = "Google 로그인이 취소되었습니다."
	elif not expected is Dictionary or params.get("state", "") == "" or params.state != expected.get("state") or expected.get("owner") != uid or absi(_now() - int(expected.get("time", 0))) > 900:
		error = "로그인 요청이 만료되었거나 올바르지 않습니다. 다시 시도해 주세요."
	else:
		error = await _firebase_sign_in("access_token=%s&providerId=google.com" % str(params.access_token).uri_encode(), expected.get("delete", false))
	redirecting = false
	_pending = error
	login_done.emit(error)


## Android는 네이티브 계정 선택창에서 발급한 Google ID 토큰만 Firebase에 전달한다.
func start_native_login(for_delete: bool) -> String:
	if not Engine.has_singleton("CompanyGoogle") or web_client_id.is_empty():
		return "이 빌드에는 Google 로그인이 설정되지 않았습니다. 게스트로 이용하거나 고객지원에 문의해 주세요."
	var provider := Engine.get_singleton("CompanyGoogle")
	if not provider.has_signal("sign_in_finished") or not provider.has_method("signIn"):
		return "이 빌드의 Google 로그인 모듈을 확인해 주세요."
	provider.call_deferred("signIn", web_client_id)
	var result: Array = await Signal(provider, "sign_in_finished")
	if result.size() != 2 or str(result[0]).is_empty() or not str(result[1]).is_empty():
		return "Google 로그인이 취소되었거나 계정을 확인할 수 없습니다."
	return await _firebase_sign_in("id_token=%s&providerId=google.com" % str(result[0]).uri_encode(), for_delete)


# ------------------------------------------------------------------ 기기 코드

## 코드를 받으면 device_code_ready 를 보내고, 사용자가 브라우저에서 승인할 때까지 기다린다. 성공하면 ""
func start_device_login(for_delete := false) -> String:
	if device_client_id == "":
		return "계정 연동이 아직 준비되지 않았습니다."
	_login_attempt += 1
	var attempt := _login_attempt
	var r := await _post_form("https://oauth2.googleapis.com/device/code", {"client_id": device_client_id, "scope": SCOPE})
	if attempt != _login_attempt:
		return "로그인이 취소되었습니다."
	if r.code != 200:
		return "로그인 코드를 받지 못했습니다. 인터넷 연결을 확인해 주세요."
	var d: Dictionary = r.data
	device_code_ready.emit(d.user_code, d.get("verification_url", "https://www.google.com/device"))
	var interval := float(d.get("interval", 5))
	var deadline := Time.get_ticks_msec() + int(d.get("expires_in", 600)) * 1000
	while Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(interval).timeout
		if attempt != _login_attempt:
			return "로그인이 취소되었습니다."
		var t := await _post_form("https://oauth2.googleapis.com/token", {
			"client_id": device_client_id, "client_secret": device_client_secret,
			"device_code": d.device_code, "grant_type": "urn:ietf:params:oauth:grant-type:device_code"})
		if attempt != _login_attempt:
			return "로그인이 취소되었습니다."
		if t.code == 200:
			return await _firebase_sign_in("id_token=%s&providerId=google.com" % t.data.id_token, for_delete, attempt)
		var err: String = t.data.get("error", "") if t.data is Dictionary else ""
		if err == "slow_down":
			interval += 5
		elif err != "authorization_pending":
			return "구글 로그인이 거부되었습니다."
	return "로그인 시간이 지났습니다. 다시 시도해 주세요."


func cancel_device_login() -> void:
	_login_attempt += 1


# ------------------------------------------------------------------ Firebase

func _firebase_sign_in(post_body: String, for_delete: bool, attempt := -1) -> String:
	if not for_delete and (is_linked() or not Guide.accepted() or not Guide.accepted("online")):
		return "연동 상태와 이용 동의를 확인해 주세요."
	var r := await _post_json("https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=" + API_KEY, {
		"postBody": post_body, "requestUri": "http://localhost", "returnSecureToken": true, "autoCreate": not for_delete})
	if attempt != -1 and attempt != _login_attempt:
		return "로그인이 취소되었습니다."
	if r.code != 200 or not r.data is Dictionary or not r.data.has_all(["idToken", "localId", "refreshToken"]):
		return "계정을 확인하지 못했습니다. 기존에 연동한 Google 계정인지 확인해 주세요." if for_delete else "계정 연동에 실패했습니다. 잠시 후 다시 시도해 주세요."
	if for_delete:
		if is_linked() and r.data.localId != uid:
			return "이 기기에 연동된 Google 계정으로 다시 로그인해 주세요."
		deletion = {"token": r.data.idToken, "uid": r.data.localId, "email": r.data.get("email", "")}
		return ""
	sync_pending = true
	uid = r.data.localId
	email = r.data.get("email", "")
	display_name = r.data.get("displayName", r.data.get("fullName", ""))
	photo_url = r.data.get("photoUrl", "")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(AVATAR_PATH))  # 다른 계정 사진이 남지 않게
	_refresh_token = r.data.refreshToken
	_id_token = r.data.idToken
	_expires_at = _now() + int(r.data.get("expiresIn", 3600))
	if not _save_account():
		unlink()
		return "연동 상태를 저장하지 못했습니다. 저장 공간을 확인해 주세요."
	profile_changed.emit()
	return ""


func _ensure_token() -> bool:
	if not is_linked() or not Guide.accepted() or not Guide.accepted("online") or deleting:
		return false
	var owner := uid
	if _id_token != "" and _now() < _expires_at - 60:
		return true
	var r := await _post_form("https://securetoken.googleapis.com/v1/token?key=" + API_KEY,
			{"grant_type": "refresh_token", "refresh_token": _refresh_token})
	if owner != uid or r.code != 200 or not r.data is Dictionary or r.data.get("user_id") != uid:
		return false
	_id_token = r.data.id_token
	_expires_at = _now() + int(r.data.get("expires_in", 3600))
	return true


# ------------------------------------------------------------------ 닉네임 (중복 방지)
# names/<키> = 주인 uid. 새 게스트는 온라인 등록을 하지 않는다.
# DB 규칙이 "비어 있거나 내 것일 때만 쓰기"를 보장하므로 동시에 같은 이름을 잡아도 한 명만 성공한다.

## 대소문자를 무시하고, DB 키에 못 쓰는 글자(. $ # [ ] /)가 있어도 되도록 16진수로 바꾼다
static func name_key(nick: String) -> String:
	return nick.strip_edges().to_lower().to_utf8_buffer().hex_encode()


## 구버전이 발급한 익명 계정은 기존 닉네임 이전과 탈퇴에만 사용한다.
func _anon_token() -> String:
	if not has_legacy():
		return ""
	var r := await _post_form("https://securetoken.googleapis.com/v1/token?key=" + API_KEY,
			{"grant_type": "refresh_token", "refresh_token": _anon.refresh_token})
	if r.code != 200 or not r.data is Dictionary or r.data.get("user_id") != _anon.get("uid"):
		return ""
	return r.data.get("id_token", "")


func _name_session() -> Dictionary:
	if OS.has_feature("web"):
		return {}
	if can_sync() and await _ensure_token() and can_sync():
		return {"uid": uid, "token": _id_token}
	return {}


## nick 을 내 닉네임으로 등록하고 old 는 풀어 준다. 성공하면 "", 실패하면 보여 줄 문구.
## 기본 이름은 여러 명이 같이 쓰므로 등록하지 않는다
func claim_name(nick: String, old: String, linking := false) -> String:
	if OS.has_feature("web"):
		return ""
	if not is_linked() or name_key(nick) == name_key(old):
		return ""
	if not can_sync() and not (linking and sync_pending):
		return "계정 관리에서 저장본을 먼저 선택해 주세요."
	if not await _ensure_token():
		return "인터넷 연결과 계정 연동을 확인해 주세요."
	var s := {"uid": uid, "token": _id_token}
	if uid.is_empty():
		return "닉네임을 확인하지 못했습니다. 인터넷 연결을 확인해 주세요."
	if nick != Save.DEFAULT_NAME:
		var url := "%s/names/%s.json?auth=%s" % [DB_URL, name_key(nick), s.token]
		var r := await _request(HTTPClient.METHOD_GET, url)
		if r.code != 200:
			return "닉네임을 확인하지 못했습니다. 인터넷 연결을 확인해 주세요."
		if linking and has_legacy() and r.data == _anon.uid:
			var legacy_token := await _anon_token()
			if legacy_token.is_empty():
				return "이전 닉네임을 확인할 수 없습니다."
			var transfer := "%s/names/%s.json?auth=%s" % [DB_URL, name_key(nick), legacy_token]
			r = await _request(HTTPClient.METHOD_PUT, transfer, JSON.stringify(s.uid))
			if r.code != 200:
				return "기존 닉네임을 이전하지 못했습니다."
		if r.data != null and r.data != s.uid:
			return "이미 사용 중인 닉네임입니다."
		r = await _request(HTTPClient.METHOD_PUT, url, JSON.stringify(s.uid))
		if r.code == 401 or r.code == 403:  # 그 사이 다른 사람이 먼저 등록했다
			return "이미 사용 중인 닉네임입니다."
		if r.code != 200:
			return "닉네임을 확인하지 못했습니다. 인터넷 연결을 확인해 주세요."
	if old.strip_edges() != "" and old != Save.DEFAULT_NAME:
		# 내 것이 아니면 규칙이 막으므로 결과는 보지 않는다
		await _request(HTTPClient.METHOD_DELETE, "%s/names/%s.json?auth=%s" % [DB_URL, name_key(old), s.token])
	return ""


## 저장본을 확인하지 못한 경우는 빈 슬롯과 구분해 업로드를 계속 보류한다.
func download() -> Variant:
	if not sync_pending or not await _ensure_token():
		return null
	var owner := uid
	var r := await _request(HTTPClient.METHOD_GET, "%s/saves/%s.json?auth=%s" % [DB_URL, uid, _id_token], "", ["X-Firebase-ETag: true"])
	if owner != uid or r.code != 200 or not sync_pending:
		return null
	_etag = r.get("etag", "")
	if r.data == null:
		if _etag.is_empty():
			_etag = "null_etag"
		return {}
	if not r.data is Dictionary or not r.data.get("data") is String or not typeof(r.data.get("updated", 0)) in [TYPE_INT, TYPE_FLOAT]:
		return null
	if r.data.get("updated", 0) < 0 or r.data.get("updated", 0) > Save.MAX_TIMESTAMP:
		return null
	var user := Save.parse_user_json(r.data.data)
	if user.is_empty():
		return null
	return {"user": user, "updated": int(r.data.get("updated", 0))}


func upload() -> bool:
	if Save.user.is_empty() or _uploading or not can_sync():
		return false
	_uploading = true
	var owner := uid
	var ok := await _write_save(owner)
	_uploading = false
	if ok and uid == owner:
		await submit_endless_rank()
		await submit_weekly_rank(Weekly.index())
	return ok


func _write_save(owner: String) -> bool:
	if not await _ensure_token() or not can_sync() or owner != uid:
		return false
	_dirty = false
	var body := {"data": JSON.stringify(Save.user), "updated": _now(), "name": Save.user.name}
	var headers := ["Content-Type: application/json", "X-Firebase-ETag: true"]
	if not _etag.is_empty():
		headers.append("if-match: " + _etag)
	var r := await _request(HTTPClient.METHOD_PUT, "%s/saves/%s.json?auth=%s" % [DB_URL, uid, _id_token], JSON.stringify(body), headers)
	if uid != owner:
		return false
	if r.code != 200:
		_dirty = true
		if r.code == 412:
			sync_pending = true
			_save_account()
			UI.toast("다른 기기에서 저장했습니다. 계정 관리에서 저장본을 선택해 주세요.", UI.WARN, 3.0)
		return false
	_etag = r.get("etag", "")
	_save_account()
	return true


func _auto_upload() -> void:
	if _dirty and can_sync() and Dev._scenario == null:
		await upload()


## Google 재인증은 일반 연동과 분리한다. 연동하지 않은 브라우저에서 삭제해도 게스트 진행은 유지한다.
func delete_data(remote_only := false) -> String:
	if _uploading or deleting:
		deletion.clear()
		return "저장이 끝난 뒤 다시 시도해 주세요."
	var google := not deletion.is_empty()
	if (remote_only and not google) or (is_linked() and deletion.get("uid") != uid):
		deletion.clear()
		return "삭제할 Google 계정을 다시 확인해 주세요."
	if is_linked() and not pause_sync():
		deletion.clear()
		return "계정 저장 상태를 확인한 뒤 다시 시도해 주세요."
	deleting = true
	var error := ""
	if not remote_only and has_legacy():
		error = await _remove_remote(await _anon_token())
		if error == "":
			_anon.clear()
			DirAccess.remove_absolute(ProjectSettings.globalize_path(ANON_PATH))
	if error == "" and google:
		error = await _remove_remote(deletion.token)
	deletion.clear()
	if error == "" and not remote_only:
		unlink()
		Save.reset()
		Save.settings.clear()
		# 설정과 임시 파일까지 지워졌는지 확인한다. 실패하면 완료로 안내하지 않는다.
		var paths := [Save.SETTINGS_PATH, Save.SAVE_PATH, Save.SAVE_PATH + ".tmp",
				ACCOUNT_PATH, ACCOUNT_PATH + ".tmp", ANON_PATH, AVATAR_PATH, Channel.prefix + "account_state.txt",
				EndlessRun.PATH, EndlessRun.PATH + ".tmp"]
		var failed := false
		for path in paths:
			if FileAccess.file_exists(path) and DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) != OK:
				failed = true
		if OS.has_feature("web"):
			var local = JavaScriptBridge.eval("(function(){try {return localStorage.getItem('%s')===null?'ok':'failed'} catch(e){return 'failed'}})()" % EndlessRun.WEB_KEY)
			failed = failed or str(local) != "ok"
			JavaScriptBridge.force_fs_sync()
		if failed:
			error = "기기 기록 일부를 지우지 못했습니다. 앱 또는 브라우저의 사이트 데이터를 확인해 주세요."
	deleting = false
	return error


func _remove_remote(token: String) -> String:
	if token != "":
		var r := await _request(HTTPClient.METHOD_POST, DELETE_URL, JSON.stringify({"confirm": true}),
				["Authorization: Bearer " + token, "Content-Type: application/json"])
		if r.code == 200 and r.data is Dictionary and r.data.get("deleted") == true:
			return ""
	return "서버 삭제를 확인하지 못했습니다. 이 기기의 진행 기록은 유지됩니다. 다시 인증하거나 고객지원에 문의해 주세요."


## 주차별 순위는 일반 근무 및 무한 야근과 별도의 경로에 저장한다.
func submit_weekly_rank(week: int) -> bool:
	if Dev._scenario != null or week != Weekly.index() or Weekly.best(week) <= 0:
		return false
	var s := await _name_session()
	if s.is_empty() or week != Weekly.index() or Weekly.best(week) <= 0:
		return false
	var body := {"name": str(Save.user.get("name", Save.DEFAULT_NAME)), "score": Weekly.best(week),
		"week": week, "updated": _now()}
	var record := [s.uid, week, body.score, body.name]
	if record == _weekly_sent:
		return true
	var response := await _request(HTTPClient.METHOD_PUT,
			"%s/leaderboards/weekly/w%d/%s.json?auth=%s" % [DB_URL, week, s.uid, s.token], JSON.stringify(body))
	if response.code == 200:
		_weekly_sent = record
	return response.code == 200


func fetch_weekly_ranks(week: int) -> Variant:
	if Dev._scenario != null or week != Weekly.index():
		return null
	var s := await _name_session()
	if s.is_empty():
		return null
	var url := "%s/leaderboards/weekly/w%d.json?auth=%s" % [DB_URL, week, s.token]
	var response := await _request(HTTPClient.METHOD_GET, url + "&orderBy=%22score%22&limitToLast=50")
	return Weekly.rankings(response.data, s.uid) if response.code == 200 else null


# ------------------------------------------------------------------ 무한 야근 랭킹
# RTDB 경로: leaderboards/endless/{uid} = {name, rounds, score, updated}
# Firebase 규칙 예:
#   "leaderboards": { "endless": {
#     ".read": "auth != null",
#     "$uid": { ".write": "auth != null && auth.uid == $uid",
#       ".validate": "newData.hasChildren(['name','rounds','score','updated'])" } } }

## 현재 세이브의 최고 라운드를 랭킹에 올린다. 성공하면 true
## 실패 시 콘솔 스팸을 막기 위해 401/403 은 한 줄만 남긴다
func submit_endless_rank() -> bool:
	if Save.user.is_empty() or Dev._scenario != null:
		return false
	var rounds := int(Save.user.get("round_best", 0))
	if rounds <= 0:
		return false
	var s := await _name_session()
	if s.is_empty():
		return false
	var body := {
		"name": str(Save.user.get("name", Save.DEFAULT_NAME)),
		"rounds": rounds,
		"score": int(Save.user.best_scores.get("4", 0)),
		"updated": _now(),
	}
	# ID 토큰은 ?auth= 만 인정 (Bearer 는 서비스계정용 → 401). saves 와 동일하게 원문 토큰.
	var r := await _request(HTTPClient.METHOD_PUT,
			"%s/leaderboards/endless/%s.json?auth=%s" % [DB_URL, s.uid, s.token], JSON.stringify(body))
	if r.code == 200:
		return true
	# 규칙 미설정(401/403)은 매 판마다 찍지 않는다
	if r.code != 401 and r.code != 403:
		push_warning("무한 야근 랭킹 등록 실패: %d" % r.code)
	return false


## await 없이 호출해도 Account 쪽에서 끝까지 돌아가게 한다
func queue_submit_endless_rank() -> void:
	await submit_endless_rank()


## 무한 야근 랭킹 목록. 실패하면 null, 비어 있으면 []
## 항목: {uid, name, rounds, score, updated, me}
func fetch_endless_ranks() -> Variant:
	var s := await _name_session()
	if s.is_empty():
		return null
	var r := await _request(HTTPClient.METHOD_GET,
			"%s/leaderboards/endless.json?auth=%s" % [DB_URL, s.token])
	if r.code != 200:
		return null
	var rows: Array = []
	if r.data is Dictionary:
		for id in r.data:
			var e = r.data[id]
			if not e is Dictionary:
				continue
			var entry_rounds := int(e.get("rounds", 0))
			if entry_rounds <= 0:
				continue
			rows.append({
				"uid": str(id),
				"name": str(e.get("name", Save.DEFAULT_NAME)),
				"rounds": entry_rounds,
				"score": int(e.get("score", 0)),
				"updated": int(e.get("updated", 0)),
				"me": str(id) == str(s.uid),
			})
	rows.sort_custom(func(a, b):
		if a.rounds != b.rounds:
			return a.rounds > b.rounds
		if a.score != b.score:
			return a.score > b.score
		return a.updated > b.updated)
	return rows


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_auto_upload()


# ------------------------------------------------------------------ HTTP

func _now() -> int:
	return int(Time.get_unix_time_from_system())


func _post_form(url: String, fields: Dictionary) -> Dictionary:
	var parts := []
	for key in fields:
		parts.append("%s=%s" % [key, String(fields[key]).uri_encode()])
	return await _request(HTTPClient.METHOD_POST, url, "&".join(parts), ["Content-Type: application/x-www-form-urlencoded"])


func _post_json(url: String, body: Dictionary) -> Dictionary:
	return await _request(HTTPClient.METHOD_POST, url, JSON.stringify(body), ["Content-Type: application/json"])


## {code, data}. 네트워크 오류면 code 는 0
func _request(method: int, url: String, body := "", headers: Array = []) -> Dictionary:
	if OS.has_feature("web") or API_KEY.is_empty():
		return {"code": 0, "data": null}
	var req := HTTPRequest.new()
	req.timeout = 130.0 if url == DELETE_URL else 20.0
	# 웹에서는 브라우저가 이미 압축을 풀어 주므로 Godot 가 다시 풀다 실패해 응답이 비어 버린다
	req.accept_gzip = false
	add_child(req)
	if req.request(url, PackedStringArray(headers), method, body) != OK:
		req.queue_free()
		return {"code": 0, "data": null}
	var res: Array = await req.request_completed
	req.queue_free()
	var etag := ""
	for header in res[2]:
		if str(header).to_lower().begins_with("etag:"):
			etag = str(header).substr(5).strip_edges()
	var text: String = res[3].get_string_from_utf8()
	var data = JSON.parse_string(text) if not text.is_empty() else null
	var status := int(res[1]) if res[0] == HTTPRequest.RESULT_SUCCESS else 0
	if status == 200 and data == null and text.strip_edges() != "null":
		status = 0
	return {"code": status, "data": data, "etag": etag}
