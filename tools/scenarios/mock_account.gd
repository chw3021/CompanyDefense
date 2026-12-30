## 격리한 테스트 프로젝트에서만 Account 자동 로드를 이 스크립트로 교체한다.
extends "res://scripts/autoload/account.gd"

var simulated := true
var responses := []
var requests := []


func simulate(code: int, data: Variant, etag := "") -> void:
	responses.append({"code": code, "data": data, "etag": etag})


func _request(method: int, url: String, body := "", headers: Array = []) -> Dictionary:
	requests.append({"method": method, "url": url, "body": body, "headers": headers})
	if responses.is_empty():
		push_error("예정에 없는 네트워크 요청")
		get_tree().quit(1)
		return {"code": 0, "data": null}
	await get_tree().process_frame
	return responses.pop_front()


func _download(_url: String) -> PackedByteArray:
	push_error("예정에 없는 외부 이미지 요청")
	get_tree().quit(1)
	return PackedByteArray()
