# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## The one place that names the engine's WebTransport class. Every call goes through ClassDB and call(),
## so this script parses on an engine without the class, and the tests swap in a fake with the same methods.

enum Status { DOWN, CONNECTING, UP }

const ENGINE_CLASS := "WebTransportPeer"
const Discovery := preload("cube_sandbox_discovery.gd")
## MultiplayerPeer.ConnectionStatus values, which get_connection_status() is expected to return.
const ENGINE_DISCONNECTED := 0
const ENGINE_CONNECTING := 1
const ENGINE_CONNECTED := 2

var _peer: Object
## A worse network, made here: every datagram, each way, is held for delay_seconds and up to jitter_seconds more,
## and loss of them (0 to 1) are dropped. For measuring the client at a distance from the authority.
var delay_seconds := 0.0
var jitter_seconds := 0.0
var loss := 0.0
## This many of the next datagrams sent are lost, whatever else: for a check that loses one request.
var lose_next_sent := 0
## While set, what arrives is thrown away and what is sent still goes: a feed that stalls, for a check to make one.
var deaf := false
var _random := RandomNumberGenerator.new()
## Held datagrams as [release usec, bytes], each way.
var _arriving: Array = []
var _leaving: Array = []


func is_supported() -> bool:
	var method := "connect_to_url" if OS.has_feature("web") else "create_client"
	return ClassDB.class_exists(ENGINE_CLASS) and ClassDB.class_has_method(ENGINE_CLASS, method)


func connect_to_url(p_url: String, p_certificate_hashes: PackedStringArray) -> Error:
	close()
	if not is_supported():
		return ERR_UNAVAILABLE
	_peer = ClassDB.instantiate(ENGINE_CLASS)
	if OS.has_feature("web"):
		return _peer.call("connect_to_url", p_url, p_certificate_hashes)
	# Natively the engine's client is picoquic, opened with create_client(host, port, path): connect_to_url
	# and the datagram reads below are the browser's backend only, and return nothing on desktop.
	var parts := Discovery.split_url(p_url)
	if parts.is_empty():
		return ERR_INVALID_PARAMETER
	# Connect by address: netphysd's QUIC listener does not complete a handshake whose TLS server name
	# is the public host name (the handshake to cube-sandbox.fly.dev:443 never finishes; to its address it
	# does), so the client resolves the host and sends no name.
	var host: String = parts[0]
	if not host.is_valid_ip_address():
		host = IP.resolve_hostname(host, IP.TYPE_IPV4)
		if host.is_empty():
			return ERR_CANT_RESOLVE
	return _peer.call("create_client", host, parts[1], parts[2])


func poll() -> void:
	if _peer != null and _peer.has_method("poll"):
		_peer.call("poll")
	if _peer != null and not _leaving.is_empty():
		for bytes in _released(_leaving):
			_peer.call("send_datagram", bytes)


func _impaired() -> bool:
	return delay_seconds > 0.0 or jitter_seconds > 0.0 or loss > 0.0


## Holds a datagram, or drops it.
func _hold(p_queue: Array, p_bytes: PackedByteArray) -> void:
	if _random.randf() < loss:
		return
	p_queue.append([Time.get_ticks_usec() + int((delay_seconds + _random.randf() * jitter_seconds) * 1e6), p_bytes])


## The held datagrams whose time has come, in the order they are due.
func _released(p_queue: Array) -> Array[PackedByteArray]:
	var due: Array = []
	var now := Time.get_ticks_usec()
	for index in range(p_queue.size() - 1, -1, -1):
		if p_queue[index][0] <= now:
			due.append(p_queue[index])
			p_queue.remove_at(index)
	due.sort_custom(func(p_left: Array, p_right: Array) -> bool: return p_left[0] < p_right[0])
	var bytes: Array[PackedByteArray] = []
	for entry: Array in due:
		bytes.append(entry[1])
	return bytes


func get_status() -> Status:
	if _peer == null:
		return Status.DOWN
	match int(_peer.call("get_connection_status")):
		ENGINE_CONNECTING:
			return Status.CONNECTING
		ENGINE_CONNECTED:
			return Status.UP
	return Status.DOWN


func take_datagrams() -> Array[PackedByteArray]:
	var taken := _take_from_peer()
	if deaf:
		return []
	if not _impaired():
		return taken
	for bytes in taken:
		_hold(_arriving, bytes)
	return _released(_arriving)


func _take_from_peer() -> Array[PackedByteArray]:
	var taken: Array[PackedByteArray] = []
	if _peer == null:
		return taken
	if OS.has_feature("web"):
		while int(_peer.call("get_available_datagram_count")) > 0:
			taken.append(_peer.call("get_datagram"))
		return taken
	# Natively, received datagrams queue as MultiplayerPeer packets.
	while int(_peer.call("get_available_packet_count")) > 0:
		taken.append(_peer.call("get_packet"))
	return taken


func send_datagram(p_bytes: PackedByteArray) -> Error:
	if _peer == null:
		return ERR_UNCONFIGURED
	if lose_next_sent > 0:
		lose_next_sent -= 1
		return OK
	if _impaired():
		_hold(_leaving, p_bytes)
		return OK
	return _peer.call("send_datagram", p_bytes)


func close() -> void:
	if _peer != null and _peer.has_method("close"):
		_peer.call("close")
		# The word that the session is over goes out with the next poll, and there may be no other.
		if _peer.has_method("poll"):
			_peer.call("poll")
	_peer = null
