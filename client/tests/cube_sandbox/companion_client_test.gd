# SPDX-License-Identifier: MIT
## The companion client (cube_sandbox/companion_client.gd) against a stub
## server on 127.0.0.1: it pairs, asks for the status, then builds a scene,
## and checks the origin and the token on the way.
##   godot --headless --path . --script res://tests/cube_sandbox/companion_client_test.gd
extends SceneTree

const CompanionClient := preload("res://cube_sandbox/companion_client.gd")

var _problems := PackedStringArray()
var _client: CompanionClient
var _server: TCPServer
var _peer: StreamPeerTCP
var _buffer := PackedByteArray()
var _frames := 0
var _done := false
var _close_peer := false


func _expect(p_holds: bool, p_problem: String) -> void:
	if not p_holds:
		_problems.append(p_problem)


func _initialize() -> void:
	_server = TCPServer.new()
	var listen_error := _server.listen(0, "127.0.0.1")
	_expect(listen_error == OK, "the stub server does not listen")
	CompanionClient.base_url = "http://127.0.0.1:%d" % _server.get_local_port()
	_client = CompanionClient.new()
	root.add_child(_client)
	_client.completed.connect(_on_client_completed)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 1:
		_client.pair()
	if _frames > 1800:
		_problems.append("the companion client did not finish in time")
		_done = true
	if _server != null and _server.is_connection_available():
		_peer = _server.take_connection()
	if _peer != null:
		_peer.poll()
		while _peer.get_available_bytes() > 0:
			var result: Array = _peer.get_data(_peer.get_available_bytes())
			if result[0] != OK:
				break
			_buffer.append_array(result[1])
		if _buffer.get_string_from_utf8().find("\r\n\r\n") >= 0:
			_answer()
			_buffer = PackedByteArray()
			_close_peer = true
	if _close_peer:
		_close_peer = false
		if _peer != null:
			_peer.poll()
			_peer.disconnect_stream()
		_peer = null
	if _done:
		for problem in _problems:
			printerr("FAIL " + problem)
		if _problems.is_empty():
			print("COMPANION_CLIENT_PASS")
		else:
			print("COMPANION_CLIENT_FAIL %d problems" % _problems.size())
		return true
	return false


func _answer() -> void:
	var request := _buffer.get_string_from_utf8()
	var line := request.split("\r\n")[0]
	var headers := {}
	var lines := request.split("\r\n")
	for raw in lines.slice(1):
		if raw.contains(":"):
			var parts := raw.split(":", false, 1)
			headers[parts[0].strip_edges().to_lower()] = parts[1].strip_edges()
	var code := 200
	var body := PackedByteArray()
	var content_type := "application/json"
	if line.begins_with("POST /v1/godot-pair"):
		_expect(headers.get("origin", "") == CompanionClient.ORIGIN, "pairing does not carry the Godot origin")
		body = JSON.stringify({"token": "g".repeat(43), "protocol": 1, "service": "atelier-companion"}).to_utf8_buffer()
	elif line.begins_with("GET /v1/status"):
		_expect(headers.get("authorization", "") == "Bearer " + "g".repeat(43), "the status does not carry the paired token")
		body = JSON.stringify({"protocol": 1, "service": "atelier-companion", "paired": true}).to_utf8_buffer()
	elif line.begins_with("POST /api/godot/scene"):
		_expect(headers.get("authorization", "") == "Bearer " + "g".repeat(43), "the scene build does not carry the paired token")
		_expect(headers.get("content-type", "") == "application/octet-stream", "the scene build is not binary")
		body = "SCENE-OK".to_utf8_buffer()
		content_type = "application/octet-stream"
	else:
		code = 404
		body = JSON.stringify({"error": "Unknown companion route."}).to_utf8_buffer()
	var head := "HTTP/1.1 %d\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [code, content_type, body.size()]
	_peer.put_data(head.to_utf8_buffer() + body)


func _on_client_completed(p_path: String, p_code: int, p_body: PackedByteArray, _p_headers: PackedStringArray) -> void:
	if p_path == "/v1/godot-pair":
		_expect(p_code == 200, "pairing does not answer 200")
		var reply: Dictionary = JSON.parse_string(p_body.get_string_from_utf8()) as Dictionary
		_expect(reply.get("service", "") == "atelier-companion", "pairing does not name the companion")
		_client.set_token(str(reply.get("token", "")))
		_client.status()
	elif p_path == "/v1/status":
		_expect(p_code == 200, "the status does not answer 200")
		var reply: Dictionary = JSON.parse_string(p_body.get_string_from_utf8()) as Dictionary
		_expect(reply.get("paired", false) == true, "the status does not say paired")
		var calls := PackedByteArray()
		calls.resize(2000)
		calls.fill(7)
		_client.godot_scene(calls)
	elif p_path == "/api/godot/scene":
		_expect(p_code == 200, "the scene build does not answer 200")
		_expect(p_body == "SCENE-OK".to_utf8_buffer(), "the scene build does not return the scene")
		_done = true
	else:
		_expect(false, "an unexpected reply from " + p_path)
