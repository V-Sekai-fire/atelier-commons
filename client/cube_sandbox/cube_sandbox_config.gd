# SPDX-License-Identifier: MIT
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
extends RefCounted
## Where the cube sandbox connects, read as hidama's page reads it (spike/5020-cube-sandbox/net/config.mjs):
## ?gw=<session url>&disc=<discovery url>&cert=<base64url sha-256>&zone=<n>&player=<n>&body=<gid,gid,gid>&poses=<source>. Query parameters win over the
## server host the publish writes into the page's hidama-server meta tag (on desktop, the hidama/server_host
## project setting). No host and no query: no server.

const DEFAULT_ZONE := 7777
const DEFAULT_BODY := "14,15,16"
const AvatarCache := preload("avatar_cache.gd")
const SESSION_PATH := "/zone"
const DISCOVERY_PATH := "/cert-hash"
const SERVER_MISSING_MESSAGE := "No server address is set. Add ?gw=<session url> and ?disc=<discovery url> to the page address."


static func _query_parameters(p_search: String) -> Dictionary:
	var parameters := {}
	for pair in p_search.trim_prefix("?").split("&", false):
		var separator := pair.find("=")
		var name := pair if separator < 0 else pair.substr(0, separator)
		var value := "" if separator < 0 else pair.substr(separator + 1)
		name = name.replace("+", " ").uri_decode()
		# URLSearchParams keeps the first of a repeated name for get().
		if not parameters.has(name):
			parameters[name] = value.replace("+", " ").uri_decode()
	return parameters


static func from_query(p_search: String, p_server_host: String) -> Dictionary:
	var parameters := _query_parameters(p_search)
	var host := p_server_host.strip_edges()
	var default_url := func(p_path: String) -> String: return "" if host.is_empty() else "https://%s%s" % [host, p_path]
	var zone_text: String = parameters.get("zone", "")
	var player_text: String = parameters.get("player", "")
	return {
		url = parameters.get("gw", default_url.call(SESSION_PATH)),
		discovery_url = parameters.get("disc", default_url.call(DISCOVERY_PATH)),
		certificate_hash = parameters.get("cert", ""),
		zone = int(zone_text) & 0xffffffff if zone_text.is_valid_int() else DEFAULT_ZONE,
		# The player this client acts for, where the authority grants by player; 0: a random one.
		player = int(player_text) & 0xffffff if player_text.is_valid_int() else 0,
		# The cubes that are this person's head, left hand and right hand (body_cubes.gd), and what tracks the
		# person (pose_source.gd): openxr, file:<path>, generator:<name> or desktop.
		body = parameters.get("body", DEFAULT_BODY),
		poses = parameters.get("poses", ""),
		# joints=0..3: the joint display to start in (off, bones, bones and axes, full).
		joints = int(parameters.get("joints", "0")),
		# The .vrm a tracked person wears, or "none".
		avatar = parameters.get("avatar", AvatarCache.default_avatar()),
		# The .vrm every other person is drawn in, or "none": no message says yet which avatar a person wears.
		peer_avatar = parameters.get("peer-avatar", AvatarCache.default_avatar()),
		# dead-reckoning=0 holds a body at its newest sample; net-delay-ms, net-jitter-ms and net-loss-percent make
		# the network worse, each way, for measuring the client at a distance.
		dead_reckoning = parameters.get("dead-reckoning", "1") != "0",
		net_delay_ms = float(parameters.get("net-delay-ms", "0")),
		net_jitter_ms = float(parameters.get("net-jitter-ms", "0")),
		net_loss_percent = float(parameters.get("net-loss-percent", "0")),
		# How far behind its newest packet another participant is drawn (jitter_buffer.gd): buffer-ms fixes it;
		# without it the delay follows the waits measured, between the floor and the ceiling.
		buffer_ms = float(parameters.get("buffer-ms", "-1")),
		buffer_floor_ticks = float(parameters.get("buffer-floor-ticks", "3")),
		buffer_ceiling_ticks = float(parameters.get("buffer-ceiling-ticks", "8")),
		buffer_percentile = float(parameters.get("buffer-percentile", "97")),
		# Who makes what this person places: the pen-name it is published under and the name of the one who made it.
		circle = parameters.get("circle", ""),
		creator_name = parameters.get("creator-name", ""),
		# resend-ms fixes how long a grab or a release waits for its answer before it is asked again; without it the
		# wait follows the time answers take (round_trip.gd).
		resend_ms = float(parameters.get("resend-ms", "-1")),
		# party-seed=<n> shows the party's beacon from that seed: a local preview, since no authority announces one.
		party_seed = parameters.get("party-seed", ""),
		# own-from-feed=1 draws the cube this person holds where the authority last said: a control.
		own_from_feed = parameters.get("own-from-feed", "0") == "1",
		# smooth=0 draws other players' held cubes at each packet as it comes, with no interpolation.
		smooth = parameters.get("smooth", "1") != "0",
		# muscles=1 shows the diagram of the wearer's muscles from the start; the key M shows it and takes it away.
		muscles = parameters.get("muscles", "0") == "1",
		# muscles-simulate=1 lets a simulated skeleton move the wearer's avatar: an experiment, and not calm.
		muscles_simulate = parameters.get("muscles-simulate", "0") == "1",
	}


## The page's query string and injected host. A desktop build has no page: the publish writes the host
## into this project setting at export.
const SERVER_HOST_SETTING := "hidama/server_host"


## The desktop's query string: user arguments after `--`, each `--name=value`, so a desktop run takes
## --gw, --disc, --cert and --zone as the page takes ?gw=, ?disc=, ?cert= and &zone=.
static func search_from_arguments(p_arguments: PackedStringArray) -> String:
	var pairs := PackedStringArray()
	for argument in p_arguments:
		if not argument.begins_with("--"):
			continue
		var separator := argument.find("=")
		if separator > 2:
			pairs.append("%s=%s" % [argument.substr(2, separator - 2).uri_encode(), argument.substr(separator + 1).uri_encode()])
	return "" if pairs.is_empty() else "?" + "&".join(pairs)


static func from_page() -> Dictionary:
	if not OS.has_feature("web"):
		return from_query(search_from_arguments(OS.get_cmdline_user_args()),
				str(ProjectSettings.get_setting(SERVER_HOST_SETTING, "")))
	var search: Variant = JavaScriptBridge.eval("window.location.search", true)
	var host: Variant = JavaScriptBridge.eval(
			"document.querySelector('meta[name=\"hidama-server\"]')?.content ?? ''", true)
	return from_query(search if search is String else "", host if host is String else "")


## The base64url sha-256 values in a discovery reply {"serverCertificateHashes":[{"algorithm","value"}]}.
static func certificate_hashes_from_discovery(p_text: String) -> PackedStringArray:
	var hashes := PackedStringArray()
	var parser := JSON.new()
	if parser.parse(p_text) != OK or not parser.data is Dictionary:
		return hashes
	var reply: Dictionary = parser.data
	var listed: Variant = reply.get("serverCertificateHashes", [])
	if not listed is Array:
		return hashes
	for entry: Variant in listed:
		if entry is Dictionary and entry.get("value") is String and not entry.value.is_empty():
			hashes.append(entry.value)
	return hashes
