# SPDX-License-Identifier: MIT
## The companion (editor/companion/asyncapi.yaml), from Godot.
##
## Pairs once with POST /v1/godot-pair, then calls the bakes and the package
## library. Every request carries the Godot origin; paired requests carry the
## token as a Bearer. The bakes take and return binary data.
class_name CompanionClient
extends Node

const ORIGIN := "https://atelier-godot.local"
static var base_url := "http://127.0.0.1:5868"

signal completed(path: String, response_code: int, body: PackedByteArray, headers: PackedStringArray)

var _request: HTTPRequest
var _token := ""
var _pending_path := ""


func _init() -> void:
	_request = HTTPRequest.new()
	_request.timeout = 1200.0
	add_child(_request)
	_request.request_completed.connect(_on_completed)


func set_token(p_token: String) -> void:
	_token = p_token


func pair() -> void:
	_send("POST", "/v1/godot-pair", PackedByteArray(), ["Content-Type: application/json"])


func status(p_feature: String = "") -> void:
	var path := "/v1/status"
	if p_feature != "":
		path += "?feature=" + p_feature
	_send("GET", path, PackedByteArray(), [])


func godot_scene(p_calls: PackedByteArray) -> void:
	_send("POST", "/api/godot/scene", p_calls,
		["Content-Type: application/octet-stream", "X-Forma: 1"])


func post_json(p_path: String, p_body: Dictionary) -> void:
	_send("POST", p_path, JSON.stringify(p_body).to_utf8_buffer(),
		["Content-Type: application/json"])


func post_binary(p_path: String, p_body: PackedByteArray) -> void:
	_send("POST", p_path, p_body,
		["Content-Type: application/octet-stream", "X-Forma: 1"])


func get_package(p_path: String) -> void:
	_send("GET", p_path, PackedByteArray(), [])


func intern_fields() -> void:
	_send("GET", "/api/intern", PackedByteArray(), [])


func intern_field(p_kind: String, p_key: String) -> void:
	_send("GET", "/api/intern/%s/%s" % [p_kind, p_key], PackedByteArray(), [])


func intern_set(p_kind: String, p_key: String, p_value: Variant) -> void:
	_send("POST", "/api/intern/%s/%s" % [p_kind, p_key],
		JSON.stringify({"value": p_value}).to_utf8_buffer(),
		["Content-Type: application/json"])


func vis_status() -> void:
	_send("GET", "/api/vis", PackedByteArray(), [])


func picked_image() -> void:
	_send("GET", "/api/vis/picked-image", PackedByteArray(), [])


func pick_image(p_name: String, p_content_type: String, p_bytes: PackedByteArray) -> void:
	_send("POST", "/api/vis/picked-image", p_bytes,
		["Content-Type: " + p_content_type, "X-Vis-Name: " + p_name])


func _headers(p_extra: PackedStringArray) -> PackedStringArray:
	var headers := PackedStringArray(["Origin: " + ORIGIN])
	if _token != "":
		headers.append("Authorization: Bearer " + _token)
	for extra in p_extra:
		headers.append(extra)
	return headers


func _send(p_method: String, p_path: String, p_body: PackedByteArray, p_extra: PackedStringArray) -> void:
	_pending_path = p_path
	var method := HTTPClient.METHOD_GET
	if p_method == "POST":
		method = HTTPClient.METHOD_POST
	_request.request_raw(base_url + p_path, _headers(p_extra), method, p_body)


func _on_completed(_result: int, p_response_code: int, p_headers: PackedStringArray, p_body: PackedByteArray) -> void:
	var path := _pending_path
	_pending_path = ""
	completed.emit(path, p_response_code, p_body, p_headers)
