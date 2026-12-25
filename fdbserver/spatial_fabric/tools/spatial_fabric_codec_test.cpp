/*
 * spatial_fabric_codec_test.cpp
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// spatial_fabric_codec_test -- the spatial fabric codecs against bytes fixed outside them.
//
// Each codec under fdbserver/spatial_fabric is checked against vectors from the standard that defines it
// (RFC 4648, RFC 6455), against files the stock engine's own tools wrote (corpus/, see its README), and
// against results worked by hand. No FoundationDB, no socket, no clock: the one time-dependent check, the
// certificate chain, is judged at times passed in.
//
// A check that cannot fail proves nothing, so each group carries planted controls: an input with one
// defect put in, which the codec must refuse. A control is counted apart and the run fails if any control
// passes.
//
//   spatial_fabric_codec_test <corpus directory>
#include "fdbserver/spatial_fabric/byte_text.h"
#include "fdbserver/spatial_fabric/canonical_json.h"
#include "fdbserver/spatial_fabric/datagram_fragment.h"
#include "fdbserver/spatial_fabric/engine_io.h"
#include "fdbserver/spatial_fabric/fabric_document.h"
#include "fdbserver/spatial_fabric/http_request.h"
#include "fdbserver/spatial_fabric/map_trigonometry.h"
#include "fdbserver/spatial_fabric/object_json.h"
#include "fdbserver/spatial_fabric/session.h"
#include "fdbserver/spatial_fabric/signed_fabric.h"
#include "fdbserver/spatial_fabric/socket_io.h"
#include "fdbserver/spatial_fabric/web_socket_frame.h"

#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/rsa.h>
#include <openssl/x509.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace {

using namespace spatial_fabric;

size_t checks_run = 0;
size_t checks_failed = 0;
size_t controls_run = 0;
size_t controls_failed = 0;

void check(const char* name, bool held) {
	checks_run++;
	if (!held) {
		checks_failed++;
		std::printf("FAIL    %s\n", name);
	}
}

// `refused` is true when the codec turned the defective input away.
void control(const char* name, bool refused) {
	controls_run++;
	if (!refused) {
		controls_failed++;
		std::printf("CONTROL PASSED (it must not): %s\n", name);
	}
}

void check_text(const char* name, const std::string& got, const std::string& expected) {
	checks_run++;
	if (got != expected) {
		checks_failed++;
		std::printf("FAIL    %s\n        got      %s\n        expected %s\n", name, got.c_str(), expected.c_str());
	}
}

bool read_file(const std::string& path, std::string& out) {
	std::ifstream file(path, std::ios::binary);
	if (!file.is_open()) {
		return false;
	}
	std::ostringstream buffer;
	buffer << file.rdbuf();
	out = buffer.str();
	return true;
}

std::string bytes_of(std::initializer_list<int> values) {
	std::string out;
	for (int value : values) {
		out += static_cast<char>(value);
	}
	return out;
}

void test_byte_text() {
	// RFC 4648 section 10.
	check_text("base64 f", encode_base64("f", false, true), "Zg==");
	check_text("base64 fo", encode_base64("fo", false, true), "Zm8=");
	check_text("base64 foobar", encode_base64("foobar", false, true), "Zm9vYmFy");
	check_text("base64url unpadded", encode_base64(bytes_of({ 0xFB, 0xFF }), true, false), "-_8");
	std::string decoded;
	check("base64 decodes padded", decode_base64("Zm9vYg==", false, decoded) && decoded == "foob");
	check("base64url decodes unpadded", decode_base64("-_8", true, decoded) && decoded == bytes_of({ 0xFB, 0xFF }));
	check_text("hex", encode_hex(bytes_of({ 0x00, 0xAB, 0xFF })), "00abff");
	std::string quoted;
	append_json_string(quoted, std::string("a\"b\\c\n") + '\x01');
	check_text("json string", quoted, "\"a\\\"b\\\\c\\n\\u0001\"");
	// What JSON.stringify("\b\f\t\r\u001f\u007f\u00e9") gives: short forms where there are any, lowercase hex
	// below 0x20, and everything from 0x20 up as it is.
	std::string canonical;
	append_json_string(canonical, std::string("\b\f\t\r\x1f\x7f") + "\xc3\xa9");
	check_text(
	    "json string, by the JavaScript rules", canonical, std::string("\"\\b\\f\\t\\r\\u001f\x7f") + "\xc3\xa9\"");

	control("base64 with a character of the other alphabet", !decode_base64("-_8", false, decoded));
	control("base64 with wrong padding", !decode_base64("Zg=", false, decoded));
	control("base64 with a stray length", !decode_base64("Zm9vY", false, decoded));
	// "Zh==" spells the same byte as "Zg==" with a low bit set that no encoder writes.
	control("base64 with unused bits set", !decode_base64("Zh==", false, decoded));
}

void test_http_request() {
	HttpParseResult get = parse_http_request("GET /fabric/73/1/?x=1 HTTP/1.1\r\nHost: map.example.org\r\n\r\nNEXT");
	check("a GET with no length is whole", get.status == ParseStatus::complete);
	check_text("path", get.request.path, "/fabric/73/1/");
	check_text("query", get.request.query, "x=1");
	check("the next request's bytes are left",
	      get.consumed == std::string("GET /fabric/73/1/?x=1 HTTP/1.1\r\nHost: map.example.org\r\n\r\n").size());
	const std::string* host = find_header(get.request, "host");
	check("header names are lowercase", host != nullptr && *host == "map.example.org");

	std::string post = "POST /login HTTP/1.1\r\nContent-Type: application/json\r\nContent-Length: 7\r\n\r\n{\"a\":1}";
	HttpParseResult posted = parse_http_request(post);
	check("a POST carries its body", posted.status == ParseStatus::complete && posted.request.body == "{\"a\":1}");
	check("a short body waits", parse_http_request(post.substr(0, post.size() - 1)).status == ParseStatus::incomplete);
	check("a short head waits", parse_http_request("GET / HTTP/1.1\r\nHost: a\r\n").status == ParseStatus::incomplete);
	check("connection tokens",
	      header_has_token("keep-alive, Upgrade", "upgrade") && !header_has_token("upgraded", "upgrade"));
	check_text("response",
	           format_http_response(200, "OK", { HttpHeader{ "Content-Type", "application/json" } }, "{}"),
	           "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\n\r\n{}");

	const std::string chunked =
	    "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3;x=1\r\nabc\r\nA\r\n0123456789\r\n0\r\nX: y\r\n\r\n";
	HttpResponse whole = parse_http_response(chunked + "NEXT", 16384, 13);
	check("a response in chunks is whole",
	      whole.status == ParseStatus::complete && whole.body == "abc0123456789" && whole.consumed == chunked.size());
	bool all_wait = true;
	for (size_t length = 0; length < chunked.size(); length++) {
		all_wait =
		    all_wait && parse_http_response(chunked.substr(0, length), 16384, 13).status == ParseStatus::incomplete;
	}
	check("and waits at every byte before its end", all_wait);
	control("chunks over the limit", parse_http_response(chunked, 16384, 12).status == ParseStatus::invalid);
	control("a chunk longer than it says",
	        parse_http_response("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n1\r\nab\r\n0\r\n\r\n", 16384, 99)
	                .status == ParseStatus::invalid);
	control("chunks and a length together",
	        parse_http_response(
	            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n", 16384, 99)
	                .status == ParseStatus::invalid);
	control("white space before a header's colon",
	        parse_http_request("GET / HTTP/1.1\r\nContent-Length : 3\r\n\r\nabc").status == ParseStatus::invalid);
	control("two lengths that disagree",
	        parse_http_request("POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\nab").status ==
	            ParseStatus::invalid);
	control("a chunked body",
	        parse_http_request("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n").error_status == 501);
	control("a head with no end", parse_http_request(std::string(20000, 'a')).error_status == 431);
	control("a length that is not a number",
	        parse_http_request("POST / HTTP/1.1\r\nContent-Length: 0x10\r\n\r\n").status == ParseStatus::invalid);
	control("a body over the limit",
	        parse_http_request("POST / HTTP/1.1\r\nContent-Length: 2000000\r\n\r\n").error_status == 413);
}

void test_web_socket_frame() {
	// RFC 6455 section 1.3 and section 5.7.
	check_text("accept key", web_socket_accept_key("dGhlIHNhbXBsZSBub25jZQ=="), "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
	std::string masked_hello = bytes_of({ 0x81, 0x85, 0x37, 0xfa, 0x21, 0x3d, 0x7f, 0x9f, 0x4d, 0x51, 0x58 });
	WebSocketDecodeResult from_client = decode_web_socket_frames(masked_hello, true, 1000000);
	check("the RFC's masked Hello",
	      !from_client.invalid && from_client.frames.size() == 1 && from_client.frames[0].payload == "Hello" &&
	          from_client.frames[0].opcode == WEB_SOCKET_TEXT && from_client.consumed == masked_hello.size());
	std::string plain_hello = bytes_of({ 0x81, 0x05, 0x48, 0x65, 0x6c, 0x6c, 0x6f });
	check_text("the RFC's unmasked Hello", encode_web_socket_frame(WEB_SOCKET_TEXT, "Hello", nullptr), plain_hello);
	const uint8_t mask[4] = { 0x37, 0xfa, 0x21, 0x3d };
	check_text(
	    "the RFC's masked Hello, written", encode_web_socket_frame(WEB_SOCKET_TEXT, "Hello", mask), masked_hello);

	for (size_t length : { size_t(125), size_t(126), size_t(65535), size_t(65536) }) {
		std::string payload(length, 'x');
		std::string frame = encode_web_socket_frame(WEB_SOCKET_BINARY, payload, mask);
		WebSocketDecodeResult round = decode_web_socket_frames(frame, true, 1000000);
		check("a length at each width boundary", round.frames.size() == 1 && round.frames[0].payload == payload);
		check("a frame short one byte waits",
		      decode_web_socket_frames(frame.substr(0, frame.size() - 1), true, 1000000).frames.empty());
	}

	// A message in two fragments with a ping between them, as section 5.4 allows.
	std::string fragments =
	    bytes_of({ 0x01, 0x03, 'H', 'e', 'l' }) + bytes_of({ 0x89, 0x00 }) + bytes_of({ 0x80, 0x02, 'l', 'o' });
	WebSocketDecodeResult parts = decode_web_socket_frames(fragments, false, 1000000);
	WebSocketMessageJoiner joiner(1000000);
	std::vector<WebSocketFrame> messages;
	bool joined = parts.frames.size() == 3;
	for (const WebSocketFrame& frame : parts.frames) {
		WebSocketFrame message;
		bool whole = false;
		joined = joiner.add(frame, message, whole) && joined;
		if (whole) {
			messages.push_back(message);
		}
	}
	check("fragments join around a control frame",
	      joined && messages.size() == 2 && messages[0].opcode == WEB_SOCKET_PING && messages[1].payload == "Hello");

	// The plan's control: with one mask byte wrong the frame still parses, and must not read as Hello.
	std::string wrong_mask = masked_hello;
	wrong_mask[2] = static_cast<char>(0x36);
	WebSocketDecodeResult garbled = decode_web_socket_frames(wrong_mask, true, 1000000);
	control("a frame under the wrong mask", garbled.frames.size() == 1 && garbled.frames[0].payload != "Hello");
	control("an unmasked frame from a client", decode_web_socket_frames(plain_hello, true, 1000000).invalid);
	control("a masked frame from a server", decode_web_socket_frames(masked_hello, false, 1000000).invalid);
	control("a frame over the limit", decode_web_socket_frames(masked_hello, true, 4).invalid);
	control("a reserved bit", decode_web_socket_frames(bytes_of({ 0xC1, 0x80, 0, 0, 0, 0 }), true, 100).invalid);
	control("a fragmented ping", decode_web_socket_frames(bytes_of({ 0x09, 0x80, 0, 0, 0, 0 }), true, 100).invalid);
	WebSocketMessageJoiner strict(1000000);
	WebSocketFrame stray;
	stray.opcode = WEB_SOCKET_CONTINUATION;
	WebSocketFrame ignored;
	bool whole = false;
	control("a continuation of nothing", !strict.add(stray, ignored, whole));
}

void test_engine_and_socket_io() {
	check_text(
	    "open packet",
	    encode_engine_io_open("abc", 25000, 20000, 1000000),
	    "0{\"sid\":\"abc\",\"upgrades\":[],\"pingInterval\":25000,\"pingTimeout\":20000,\"maxPayload\":1000000}");
	EngineIoPacket engine_packet;
	check("message packet",
	      parse_engine_io_packet("42[\"a\"]", engine_packet) && engine_packet.type == EngineIoType::message &&
	          engine_packet.data == "2[\"a\"]");

	SocketIoPacket packet;
	check("an event with an acknowledgement id",
	      parse_socket_io_packet("217[\"RMRoot:update\",{\"twRMRootIx\":1}]", packet) &&
	          packet.type == SocketIoType::event && packet.has_identifier && packet.identifier == 17 &&
	          packet.name_space == "/");
	SocketIoEvent event;
	check("its name and argument",
	      parse_socket_io_event(packet.data, event) && event.name == "RMRoot:update" && event.has_argument &&
	          event.argument == "{\"twRMRootIx\":1}");
	// The argument is the bytes that were sent: a reader compares an event's text byte for byte, and the stock
	// texts have spaces that parsing and writing again would lose.
	SocketIoEvent spaced;
	check("an argument is kept as it was sent",
	      parse_socket_io_event("[\"refresh\", { \"a\": [1, \"]},\\\"\"], \"b\": { } } , 2]", spaced) &&
	          spaced.argument == "{ \"a\": [1, \"]},\\\"\"], \"b\": { } }");
	control("writing the argument again would not give the same bytes",
	        spaced.argument != "{\"a\":[1,\"]},\\\"\"],\"b\":{}}");
	check("an event with no id", parse_socket_io_packet("2[\"logout\"]", packet) && !packet.has_identifier);
	check("an event with no argument",
	      parse_socket_io_event(packet.data, event) && event.name == "logout" && !event.has_argument);
	check("a namespace",
	      parse_socket_io_packet("0/admin,{\"a\":1}", packet) && packet.name_space == "/admin" &&
	          packet.data == "{\"a\":1}");
	check("a namespace with nothing after it",
	      parse_socket_io_packet("0/admin", packet) && packet.name_space == "/admin");

	SocketIoPacket answer;
	answer.type = SocketIoType::acknowledgement;
	answer.has_identifier = true;
	answer.identifier = 17;
	answer.data = encode_socket_io_acknowledgement_data("{\"nResult\":0}");
	check_text("an acknowledgement", encode_socket_io_packet(answer), "317[{\"nResult\":0}]");
	check_text("a pushed event",
	           encode_socket_io_event_data("refresh", "{\"sType\":\"NAME\"}"),
	           "[\"refresh\",{\"sType\":\"NAME\"}]");

	std::string object;
	check("an object stays an object", normalize_action_data("{\"a\":1}", object) && object == "{\"a\":1}");
	check("a string holding an object is opened",
	      normalize_action_data("\"{\\\"a\\\":1}\"", object) && object == "{\"a\":1}");

	control("an engine packet of no known type", !parse_engine_io_packet("9x", engine_packet));
	control("a binary socket packet", !parse_socket_io_packet("51-[\"a\"]", packet));
	control("an event that is not an array", !parse_socket_io_event("{\"a\":1}", event));
	control("an event whose name is a number", !parse_socket_io_event("[1,2]", event));
	control("action data that is a number", !normalize_action_data("5", object));
	control("action data that is a string of a list", !normalize_action_data("\"[1]\"", object));
}

void test_datagram_fragment() {
	std::string message;
	for (size_t index = 0; index < 3000; index++) {
		message += static_cast<char>('a' + index % 23);
	}
	std::vector<std::string> datagrams = split_into_datagrams(7, message, 1200);
	bool within = datagrams.size() == 3;
	for (const std::string& datagram : datagrams) {
		within = within && datagram.size() <= 1200;
	}
	check("3000 bytes make three datagrams of at most 1200", within);

	DatagramReassembler in_order(1000000, 16, 5.0);
	std::string out;
	check("in order",
	      !in_order.add(datagrams[0], 0, out) && !in_order.add(datagrams[1], 0, out) &&
	          in_order.add(datagrams[2], 0, out) && out == message);

	DatagramReassembler reversed(1000000, 16, 5.0);
	check("in reverse",
	      !reversed.add(datagrams[2], 0, out) && !reversed.add(datagrams[1], 0, out) &&
	          reversed.add(datagrams[0], 0, out) && out == message);
	check("a late duplicate delivers nothing", !reversed.add(datagrams[1], 0, out) && reversed.pending_count() == 0);

	DatagramReassembler single(1000000, 16, 5.0);
	std::vector<std::string> one = split_into_datagrams(9, "42[\"a\"]", 1200);
	check("a short message is one datagram", one.size() == 1 && single.add(one[0], 0, out) && out == "42[\"a\"]");
	check("the same datagram again delivers nothing", !single.add(one[0], 0, out));
	std::vector<std::string> empty = split_into_datagrams(10, "", 1200);
	check("an empty message is one datagram", empty.size() == 1 && single.add(empty[0], 0, out) && out.empty());

	DatagramReassembler interleaved(1000000, 16, 5.0);
	std::vector<std::string> other = split_into_datagrams(8, std::string(2000, 'z'), 1200);
	bool first_whole = false;
	bool second_whole = false;
	interleaved.add(datagrams[0], 0, out);
	interleaved.add(other[0], 0, out);
	interleaved.add(datagrams[1], 0, out);
	second_whole = interleaved.add(other[1], 0, out) && out == std::string(2000, 'z');
	first_whole = interleaved.add(datagrams[2], 0, out) && out == message;
	check("two messages interleaved", first_whole && second_whole);

	// The plan's control: a reassembly with one fragment dropped must deliver nothing, then let go.
	DatagramReassembler lossy(1000000, 16, 5.0);
	bool delivered = lossy.add(datagrams[0], 0, out) || lossy.add(datagrams[2], 0, out);
	control("a message with a fragment dropped", !delivered && lossy.pending_count() == 1);
	lossy.add(one[0], 6.0, out);
	control("it is forgotten after its time", lossy.pending_count() == 0);
	control("and its late fragment alone delivers nothing", !lossy.add(datagrams[1], 6.0, out));

	DatagramReassembler small(100, 16, 5.0);
	control("a message over the limit",
	        !small.add(datagrams[0], 0, out) && !small.add(datagrams[1], 0, out) && !small.add(datagrams[2], 0, out));
	DatagramReassembler narrow(1000000, 1, 5.0);
	narrow.add(datagrams[0], 0, out);
	control("more partial messages than allowed", !narrow.add(other[0], 0, out) && narrow.pending_count() == 1);
	std::string lying = datagrams[1];
	lying[5] = 9; // a different count than its siblings claim
	DatagramReassembler mixed(1000000, 16, 5.0);
	mixed.add(datagrams[0], 0, out);
	control("a fragment that disagrees on the count", !mixed.add(lying, 0, out) && !mixed.add(datagrams[2], 0, out));
	control("a datagram shorter than its header", !mixed.add("abc", 0, out));
	control("an index past the count", !mixed.add(bytes_of({ 0, 1, 0, 5, 0, 2, 'x' }), 0, out));
	control("no room for payload", split_into_datagrams(1, "abc", 6).empty());
}

EngineIoServer::Event engine_event(EngineIoServer::EventKind kind, std::string text) {
	EngineIoServer::Event event;
	event.kind = kind;
	event.text = std::move(text);
	return event;
}

SocketIoServer::Event socket_event(SocketIoServer::EventKind kind, std::string text) {
	SocketIoServer::Event event;
	event.kind = kind;
	event.text = std::move(text);
	return event;
}

bool transmits(const std::vector<EngineIoServer::Action>& actions, const std::string& packet) {
	for (const EngineIoServer::Action& action : actions) {
		if (action.kind == EngineIoServer::ActionKind::transmit && action.text == packet) {
			return true;
		}
	}
	return false;
}

bool starts_timer(const std::vector<EngineIoServer::Action>& actions, int timer, double seconds) {
	for (const EngineIoServer::Action& action : actions) {
		if (action.kind == EngineIoServer::ActionKind::timer && action.timer == timer && action.seconds == seconds) {
			return true;
		}
	}
	return false;
}

// The sends among the actions, joined by a bar, with a run shown as "run:" and its action's name.
std::string sent_by(const std::vector<SocketIoServer::Action>& actions) {
	std::string all;
	for (const SocketIoServer::Action& action : actions) {
		std::string one;
		switch (action.kind) {
		case SocketIoServer::ActionKind::send:
			one = action.text;
			break;
		case SocketIoServer::ActionKind::run:
			one = "run:" + action.action;
			break;
		case SocketIoServer::ActionKind::sync:
			one = "sync:" + std::to_string(action.version);
			break;
		case SocketIoServer::ActionKind::reopen:
			one = "reopen";
			break;
		case SocketIoServer::ActionKind::close:
			one = "close";
			break;
		}
		all += (all.empty() ? "" : "|") + one;
	}
	return all;
}

// The two machines of session.h, each driven by hand: one event in, its actions out. Neither reads a clock
// or awaits anything, so everything a session does can be checked here without a cluster.
void test_session() {
	SessionOptions options;
	EngineIoServer engine("engine-1", options);
	std::vector<EngineIoServer::Action> did =
	    engine.handle_event(engine_event(EngineIoServer::EventKind::packet, "40"));
	check("a packet before the carrier is up is not acted on", did.empty());
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::carrier_up, ""));
	check("the carrier coming up sends the open packet and starts the ping's timer",
	      did.size() == 2 && did[0].kind == EngineIoServer::ActionKind::transmit &&
	          did[0].text == "0{\"sid\":\"engine-1\",\"upgrades\":[],\"pingInterval\":25000,\"pingTimeout\":20000,"
	                         "\"maxPayload\":1000000}" &&
	          starts_timer(did, EngineIoServer::PING_TIMER, 25.0));
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::packet, "40"));
	check("a message is passed up without its type",
	      did.size() == 1 && did[0].kind == EngineIoServer::ActionKind::message && did[0].text == "0");
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::send, "0{\"sid\":\"socket-1\"}"));
	check("a message to send is given its type", transmits(did, "40{\"sid\":\"socket-1\"}"));
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::packet, "2probe"));
	check("a ping from the client is answered with its payload", transmits(did, "3probe"));
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::ping_due, ""));
	check("when the ping is due it is sent and the pong's timer started",
	      engine.state == EngineIoServer::State::awaiting_pong && transmits(did, "2") &&
	          starts_timer(did, EngineIoServer::PONG_TIMER, 20.0) &&
	          starts_timer(did, EngineIoServer::PING_TIMER, 25.0));
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::packet, "42[\"a\"]"));
	check("on a reliable carrier only a pong answers a ping", engine.state == EngineIoServer::State::awaiting_pong);
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::packet, "3"));
	check("the pong ends the wait and stops its timer",
	      engine.state == EngineIoServer::State::open && starts_timer(did, EngineIoServer::PONG_TIMER, -1));
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::pong_due, ""));
	check("a pong's timer that runs out after the pong does nothing",
	      did.empty() && engine.state == EngineIoServer::State::open);
	engine.handle_event(engine_event(EngineIoServer::EventKind::ping_due, ""));
	did = engine.handle_event(engine_event(EngineIoServer::EventKind::pong_due, ""));
	check("a ping left unanswered closes the session",
	      did.size() == 1 && did[0].kind == EngineIoServer::ActionKind::closed && engine.stopped());
	check("a closed session does nothing more",
	      engine.handle_event(engine_event(EngineIoServer::EventKind::packet, "40")).empty());

	EngineIoServer other("engine-2", options);
	other.handle_event(engine_event(EngineIoServer::EventKind::carrier_up, ""));
	did = other.handle_event(engine_event(EngineIoServer::EventKind::packet, "x"));
	control("a packet that is not Engine.IO closes the session",
	        did.size() == 1 && did[0].kind == EngineIoServer::ActionKind::closed);
	SessionOptions small = options;
	small.maximum_payload = 8;
	EngineIoServer limited("engine-3", small);
	limited.handle_event(engine_event(EngineIoServer::EventKind::carrier_up, ""));
	did = limited.handle_event(engine_event(EngineIoServer::EventKind::packet, "42[\"a long one\"]"));
	control("a packet over the payload limit closes the session",
	        did.size() == 1 && did[0].kind == EngineIoServer::ActionKind::closed);

	// On a carrier that loses packets the ping is repeated, and anything heard is life.
	SessionOptions lossy_options;
	lossy_options.lossy_carrier = true;
	EngineIoServer lossy("engine-4", lossy_options);
	lossy.handle_event(engine_event(EngineIoServer::EventKind::carrier_up, ""));
	did = lossy.handle_event(engine_event(EngineIoServer::EventKind::ping_due, ""));
	check("on a lossy carrier the ping has a timer to be sent again",
	      starts_timer(did, EngineIoServer::PING_AGAIN_TIMER, 1.0));
	did = lossy.handle_event(engine_event(EngineIoServer::EventKind::ping_again, ""));
	check("and is sent again while unanswered",
	      transmits(did, "2") && starts_timer(did, EngineIoServer::PING_AGAIN_TIMER, 1.0));
	did = lossy.handle_event(engine_event(EngineIoServer::EventKind::packet, "42[\"a\"]"));
	check("and anything heard from the client ends the wait",
	      lossy.state == EngineIoServer::State::open && starts_timer(did, EngineIoServer::PONG_TIMER, -1) &&
	          starts_timer(did, EngineIoServer::PING_AGAIN_TIMER, -1));
	check("a ping's repeat that comes due after that sends nothing",
	      lossy.handle_event(engine_event(EngineIoServer::EventKind::ping_again, "")).empty());

	// The Socket.IO layer. A place in the log is ten bytes, and an event's has two more.
	const std::string before_place = std::string(9, '\0') + "\x05";
	const std::string answer_place = std::string(9, '\0') + "\x07";
	SocketIoServer socket("socket-1", options);
	std::vector<SocketIoServer::Action> made =
	    socket.handle_event(socket_event(SocketIoServer::EventKind::message, "2[\"early\"]"));
	check("an event before the connect is not run", made.empty());
	SocketIoServer::Event log_event = socket_event(SocketIoServer::EventKind::log_event, "{\"early\":1}");
	log_event.place = before_place + std::string(2, '\0');
	check("and nothing is pushed before the connect", socket.handle_event(log_event).empty());
	made = socket.handle_event(socket_event(SocketIoServer::EventKind::message, "0"));
	check_text("the connect is answered with the socket's id", sent_by(made), "0{\"sid\":\"socket-1\"}");
	made = socket.handle_event(socket_event(SocketIoServer::EventKind::message, "0/admin,"));
	check_text("another namespace is refused", sent_by(made), "4/admin,{\"message\":\"Invalid namespace\"}");
	made = socket.handle_event(
	    socket_event(SocketIoServer::EventKind::message, "21[\"RMRoot:update\",{ \"twRMRootIx\" : 1 }]"));
	check("a request is run, with its id and its argument's own bytes",
	      made.size() == 1 && made[0].kind == SocketIoServer::ActionKind::run && made[0].action == "RMRoot:update" &&
	          made[0].has_argument && made[0].argument == "{ \"twRMRootIx\" : 1 }" && made[0].has_identifier &&
	          made[0].identifier == 1 && socket.state == SocketIoServer::State::running);
	made = socket.handle_event(socket_event(SocketIoServer::EventKind::message, "22[\"second\"]"));
	check("a request that arrives while one is in hand waits", made.empty());

	SocketIoServer::Event done = socket_event(SocketIoServer::EventKind::done, "{\"nResult\":0}");
	done.has_identifier = true;
	done.identifier = 1;
	done.place = answer_place;
	done.version = 7;
	made = socket.handle_event(done);
	check_text("an answer the log has not been read up to is held, and the log asked for", sent_by(made), "sync:7");
	log_event.text = "{\"before\":1}";
	made = socket.handle_event(log_event);
	check_text("an event before the answer's place is sent, and the answer still held",
	           sent_by(made),
	           "2[\"refresh\",{\"before\":1}]");
	control("the answer does not go ahead of what the log has yet to say",
	        socket.state == SocketIoServer::State::releasing);
	log_event.text = "{\"after\":1}";
	log_event.place = answer_place + std::string(2, '\0');
	made = socket.handle_event(log_event);
	check_text("an event at the answer's place lets the answer go first, then itself, then the request that waited",
	           sent_by(made),
	           "31[{\"nResult\":0}]|2[\"refresh\",{\"after\":1}]|run:second");

	done.identifier = 2;
	done.version = 9;
	made = socket.handle_event(done);
	check_text("the second answer is held in its turn", sent_by(made), "sync:9");
	SocketIoServer::Event through = socket_event(SocketIoServer::EventKind::log_through, "");
	through.version = 8;
	check("the log read short of the answer's version does not let it go", socket.handle_event(through).empty());
	through.version = 9;
	check_text(
	    "the log read through the answer's version does", sent_by(socket.handle_event(through)), "32[{\"nResult\":0}]");

	socket.handle_event(socket_event(SocketIoServer::EventKind::message, "23[\"third\"]"));
	done.identifier = 3;
	done.version = 9;
	check_text("an answer the log has already been read up to goes at once",
	           sent_by(socket.handle_event(done)),
	           "33[{\"nResult\":0}]");
	socket.handle_event(socket_event(SocketIoServer::EventKind::message, "24[\"forwarded\"]"));
	done.identifier = 4;
	done.version = 0;
	done.place.clear();
	check_text("an answer with no place in this map's log goes at once",
	           sent_by(socket.handle_event(done)),
	           "34[{\"nResult\":0}]");
	made = socket.handle_event(socket_event(SocketIoServer::EventKind::message, "2[\"quiet\"]"));
	check("an event that asks for no answer is run without an id",
	      made.size() == 1 && made[0].kind == SocketIoServer::ActionKind::run && !made[0].has_identifier);
	done.has_identifier = false;
	check("and its end sends nothing",
	      socket.handle_event(done).empty() && socket.state == SocketIoServer::State::idle);
	// A subscribe's state goes out as `recover`, just before the answer it belongs to.
	socket.handle_event(socket_event(SocketIoServer::EventKind::message, "25[\"subscribe\"]"));
	done.has_identifier = true;
	done.identifier = 5;
	done.has_recover = true;
	done.recover = "{\"nResult\":0,\"aResultSet\":[[]]}";
	check_text("a state to recover is sent before its answer",
	           sent_by(socket.handle_event(done)),
	           "2[\"recover\",{\"nResult\":0,\"aResultSet\":[[]]}]|35[{\"nResult\":0}]");
	socket.handle_event(socket_event(SocketIoServer::EventKind::message, "26[\"subscribe\"]"));
	done.identifier = 6;
	done.place = answer_place;
	done.version = 11;
	check_text("held with its answer while the log is behind", sent_by(socket.handle_event(done)), "sync:11");
	through.version = 11;
	check_text("and let go with it",
	           sent_by(socket.handle_event(through)),
	           "2[\"recover\",{\"nResult\":0,\"aResultSet\":[[]]}]|36[{\"nResult\":0}]");
	socket.handle_event(socket_event(SocketIoServer::EventKind::message, "27[\"next\"]"));
	done.identifier = 7;
	done.has_recover = false;
	done.place.clear();
	control("an answer after it carries no state of the one before",
	        sent_by(socket.handle_event(done)) == "37[{\"nResult\":0}]");
	done.has_identifier = false;
	check_text("an event the upstream pushed is passed on",
	           sent_by(socket.handle_event(socket_event(SocketIoServer::EventKind::relay, "{\"theirs\":1}"))),
	           "2[\"refresh\",{\"theirs\":1}]");
	check_text("a disconnect ends the session",
	           sent_by(socket.handle_event(socket_event(SocketIoServer::EventKind::message, "1"))),
	           "close");

	SocketIoServer lossy_socket("socket-2", lossy_options);
	check_text("on a lossy carrier every connect brings the open packet again",
	           sent_by(lossy_socket.handle_event(socket_event(SocketIoServer::EventKind::message, "0"))),
	           "reopen|0{\"sid\":\"socket-2\"}");
	check_text("however often it is asked",
	           sent_by(lossy_socket.handle_event(socket_event(SocketIoServer::EventKind::message, "0"))),
	           "reopen|0{\"sid\":\"socket-2\"}");
	SocketIoServer broken("socket-3", options);
	control("a message that is not Socket.IO closes the session",
	        sent_by(broken.handle_event(socket_event(SocketIoServer::EventKind::message, "x"))) == "close");
}

// Runs `recurse` in a process of its own and says whether it died there.
template <class Function>
bool dies(Function recurse) {
	std::fflush(stdout);
	pid_t child = fork();
	if (child == 0) {
		struct rlimit no_core = { 0, 0 };
		setrlimit(RLIMIT_CORE, &no_core);
		recurse();
		_exit(0);
	}
	int status = 0;
	return child > 0 && waitpid(child, &status, 0) == child && WIFSIGNALED(status);
}

std::string nested(const char* open, const char* innermost, const char* close, size_t depth) {
	std::string text;
	for (size_t level = 0; level < depth; level++) {
		text += open;
	}
	text += innermost;
	for (size_t level = 0; level < depth; level++) {
		text += close;
	}
	return text;
}

// The deepest texts a message can hold. JavaScript's own reader takes them, so what refuses one is what the action
// wants of its data, as with any other data of the wrong kind.
void test_deep_json() {
	const size_t message = SessionOptions().maximum_payload;
	const std::string lists = nested("[", "", "]", message / 2 - 20);
	const std::string objects = nested("{\"a\":", "1", "}", message / 6 - 20);
	std::string written;
	check("lists as deep as a message allows are read and written back", canonical_json(lists, written));
	check("and are what was sent", written == lists);
	check("objects as deep as a message allows are read and written back", canonical_json(objects, written));
	check("and are what was sent", written == objects);
	control("lists left open as deep as a message allows", !canonical_json(std::string(message, '['), written));
	control("objects left open as deep as a message allows",
	        !canonical_json(nested("{\"a\":", "", "", message / 5), written));

	SocketIoEvent event;
	check("an event whose argument is that deep is read",
	      parse_socket_io_event("[\"login\"," + lists + "]", event) && event.name == "login" && event.argument == lists);
	std::string data;
	control("lists are no action's data, however deep", !normalize_action_data(lists, data));
	check("an object that deep is an object", normalize_action_data(objects, data) && data == objects);
	control("the parser that recurses dies of the same lists", dies([&lists] {
		        rapidjson::Document document;
		        document.Parse<JAVASCRIPT_PARSE & ~unsigned(rapidjson::kParseIterativeFlag)>(lists.data(), lists.size());
	        }));
}

// An object of `count` names. `name_of` gives the name of each.
template <class NameOf>
std::string object_of(size_t count, NameOf name_of) {
	std::string text = "{";
	for (size_t index = 0; index < count; index++) {
		text += (index == 0 ? "\"" : ",\"") + name_of(index) + "\":" + std::to_string(index % 10);
	}
	return text + "}";
}

// The most comparisons `count` names may take: a balanced tree's, twice the logarithm for each, and one to tell
// equal from greater.
uint64_t allowed_comparisons(uint64_t count) {
	uint64_t logarithm = 1;
	while ((uint64_t(1) << logarithm) < count + 1) {
		logarithm++;
	}
	return count * (2 * logarithm + 1);
}

// As many names as a message holds. The work is counted and not timed.
void test_many_names() {
	struct Names {
		const char* name;
		std::string text;
		size_t count;
	};
	const size_t count = 75000;
	const Names many[] = {
		{ "names in rising order", object_of(count, [](size_t index) { return std::to_string(1000000 + index); }), count },
		{ "names in falling order", object_of(count, [](size_t index) { return std::to_string(1999999 - index); }), count },
		{ "names that are no indexes", object_of(count, [](size_t index) { return "a" + std::to_string(index); }), count },
		{ "every name twice", object_of(count, [](size_t index) { return "a" + std::to_string(index % 37500); }), count },
	};
	for (const Names& one : many) {
		rapidjson::Document document;
		document.Parse<JAVASCRIPT_PARSE>(one.text.data(), one.text.size());
		uint64_t comparisons = 0;
		std::string written;
		check(one.name, one.text.size() <= SessionOptions().maximum_payload && !document.HasParseError() &&
		                    append_canonical_json(written, document, &comparisons));
		check("take no more comparisons than a tree of them",
		      comparisons > one.count && comparisons <= allowed_comparisons(one.count));
	}
	std::string written;
	canonical_json(many[0].text, written);
	check("names in rising order are written as they came", written == many[0].text);
	canonical_json(many[2].text, written);
	check("and so are names that are no indexes", written == many[2].text);
	canonical_json(many[1].text, written);
	check("indexes in falling order are written in rising order",
	      written.rfind("{\"1925000\":9,\"1925001\":8,", 0) == 0 && written.size() == many[1].text.size());
	canonical_json("{\"b\":1,\"7\":2,\"a\":3,\"b\":4,\"3\":5,\"7\":6}", written);
	check_text("a name written twice keeps its first place among many",
	           written,
	           "{\"3\":5,\"7\":6,\"b\":4,\"a\":3}");
	// The planted defect: each name looked for among all before it. A tenth of the names is enough to see it.
	uint64_t comparisons = 0;
	std::vector<std::string> met;
	for (size_t index = 0; index < count / 10; index++) {
		std::string name = "a" + std::to_string(index);
		for (const std::string& earlier : met) {
			comparisons++;
			if (earlier == name) {
				break;
			}
		}
		met.push_back(std::move(name));
	}
	control("a search of the names one by one takes more than is allowed",
	        comparisons > allowed_comparisons(count / 10));
}

// JSON as JavaScript reads and writes it. Each expected text is what JSON.stringify(JSON.parse(input)) gives.
void test_canonical_json() {
	struct Number {
		double value;
		const char* text;
	};
	const Number numbers[] = { { 0.0, "0" },
		                       { -0.0, "0" },
		                       { 1.0, "1" },
		                       { -1.5, "-1.5" },
		                       { 150.0, "150" },
		                       { 0.5, "0.5" },
		                       { 0.1 + 0.2, "0.30000000000000004" },
		                       { 1e21, "1e+21" },
		                       { 1e20, "100000000000000000000" },
		                       { 123456789012345680000.0, "123456789012345680000" },
		                       { 0.000001, "0.000001" },
		                       { 1e-7, "1e-7" },
		                       { 1.5e-7, "1.5e-7" },
		                       { 1.5e300, "1.5e+300" },
		                       { 5e-324, "5e-324" },
		                       { 6371000.0, "6371000" },
		                       { 149598023000.0, "149598023000" },
		                       { 0.7071067811865476, "0.7071067811865476" },
		                       { 9007199254740991.0, "9007199254740991" },
		                       // Numbers for which the library's own digits are not the fewest.
		                       { 751427.20723, "751427.20723" },
		                       { 145087.67886, "145087.67886" },
		                       { 580.734338694521, "580.734338694521" },
		                       { 4188.890450536353, "4188.890450536353" },
		                       { 50795864152661500.0, "50795864152661500" },
		                       { 914438.33223, "914438.33223" } };
	for (const Number& one : numbers) {
		check_text(one.text, format_js_number(one.value), one.text);
	}
	struct Text {
		const char* name;
		const char* input;
		const char* output;
	};
	const Text texts[] = {
		{ "spacing is dropped", "{ \"a\" : [ 1 , 2 ] , \"b\" : null }", "{\"a\":[1,2],\"b\":null}" },
		{ "a number is written as JavaScript writes it",
		  "[1.50, 1e2, 5E-1, -0, 100e-2, 1.5e+2]",
		  "[1.5,100,0.5,0,1,150]" },
		{ "a name written twice keeps its first place and its last value",
		  "{\"a\":1,\"b\":2,\"a\":3}",
		  "{\"a\":3,\"b\":2}" },
		{ "names that are array indexes come first, in rising order",
		  "{\"b\":1,\"10\":2,\"2\":3,\"a\":4,\"01\":5}",
		  "{\"2\":3,\"10\":2,\"b\":1,\"a\":4,\"01\":5}" },
		{ "an escape that need not be one is undone", "\"\\u0041\\/\\u00e9\"", "\"A/\xc3\xa9\"" },
		{ "a control character has its short form, or lowercase hex",
		  "\"\\u000A\\u001F\\u0008\"",
		  "\"\\n\\u001f\\b\"" },
		{ "nesting", "{\"o\":{\"z\":true,\"y\":[{\"x\":false}]}}", "{\"o\":{\"z\":true,\"y\":[{\"x\":false}]}}" },
		{ "a long number is read exactly",
		  "[123456789.123456789, 0.1, 9007199254740993, 4.9e-324, 1.7976931348623157e308]",
		  "[123456789.12345679,0.1,9007199254740992,5e-324,1.7976931348623157e+308]" },
	};
	for (const Text& one : texts) {
		std::string written;
		check(one.name, canonical_json(one.input, written));
		check_text(one.name, written, one.output);
	}
	std::string written;
	control("text that is not JSON", !canonical_json("{\"a\":}", written));
	control("a number too large for a double", !canonical_json("[1e999]", written));
	control("bytes that are not UTF-8", !canonical_json(std::string("\"\xff\xfe\""), written));
	control("a trailing comma", !canonical_json("[1,]", written));

	int64_t integer = 0;
	check("5.0 is the integer 5", js_safe_integer(5.0, integer) && integer == 5);
	check("the largest integer a double holds exactly", js_safe_integer(9007199254740991.0, integer));
	control("a number with a fraction is not an integer", !js_safe_integer(5.5, integer));
	control("an integer past what a double holds exactly is not one", !js_safe_integer(9007199254740992.0, integer));
}

void test_object_json() {
	// The worked examples of design/stock/physical.md section 3.1, which were read from the stock database's
	// own number function.
	struct Worked {
		double value;
		const char* text;
	};
	const Worked worked[] = { { 0.0, "0" },
		                      { -0.0, "0" },
		                      { 1.0, "1" },
		                      { -1.0, "-1" },
		                      { 2.5, "2.5" },
		                      { 9.75, "9.75" },
		                      { 10.0, "1e+1" },
		                      { 150.0, "1.5e+2" },
		                      { 123.456, "1.23456e+2" },
		                      { 6371000.0, "6.371e+6" },
		                      { 149598023000.0, "1.49598023e+11" },
		                      { 0.5, "5e-1" },
		                      { 0.1, "1e-1" },
		                      { -0.000125, "-1.25e-4" },
		                      { 1.0 / 3.0, "3.333333333333333e-1" },
		                      { 0.1 + 0.2, "3.0000000000000004e-1" },
		                      { 134.65382385253906, "1.3465382385253906e+2" },
		                      { 13.596150933846705, "1.3596150933846705e+1" },
		                      { 129.60743890149325, "1.2960743890149325e+2" },
		                      { 1e21, "1e+21" },
		                      { 0.7071067811865476, "7.071067811865476e-1" } };
	for (const Worked& one : worked) {
		check_text(one.text, format_double(one.value), one.text);
	}
	check_text("float 0.25", format_float(0.25f), "2.5e-1");
	check_text("float 0.3", format_float(0.3f), "3e-1");
	check_text("float 7", format_float(7.0f), "7");
	const double list[3] = { 0, 0.5, 10 };
	check_text("a list", format_double_list(list, 3), "[0,5e-1,1e+1]");

	// Every text must read back as the number it was written from, bit for bit.
	bool reads_back = true;
	for (double value :
	     { 134.65382385253906, 0.428, -6371000.0, 1e-7, 123456789.125, 9.999999999999999, 3.0e300, 4.9e-300 }) {
		std::string text = format_double(value);
		double parsed = std::strtod(text.c_str(), nullptr);
		reads_back = reads_back && parsed == value;
	}
	check("a text reads back as exactly its number", reads_back);
	// The form is the map's, not the library's own: the library alone prints 134.65382385253906.
	control("the map's form always has one digit before the point",
	        format_double(134.65382385253906) != "134.65382385253906");
}

struct TestIdentity {
	std::string private_key_pem;
	std::string certificate_pem;
};

std::string pem_of_key(EVP_PKEY* key) {
	std::unique_ptr<BIO, OpenSslFree> out(BIO_new(BIO_s_mem()));
	PEM_write_bio_PrivateKey(out.get(), key, nullptr, nullptr, 0, nullptr, nullptr);
	return read_bio(out.get());
}

// A self-signed certificate for a key made here, so the signing checks need no key from anyone else.
TestIdentity make_identity(EVP_PKEY* key, const char* organization) {
	TestIdentity identity;
	std::unique_ptr<X509, OpenSslFree> certificate(X509_new());
	X509_set_version(certificate.get(), 2);
	ASN1_INTEGER_set(X509_get_serialNumber(certificate.get()), 1);
	ASN1_TIME_set(X509_getm_notBefore(certificate.get()), 1700000000);
	ASN1_TIME_set(X509_getm_notAfter(certificate.get()), 1900000000);
	X509_set_pubkey(certificate.get(), key);
	X509_NAME* name = X509_get_subject_name(certificate.get());
	X509_NAME_add_entry_by_txt(
	    name, "O", MBSTRING_ASC, reinterpret_cast<const unsigned char*>(organization), -1, -1, 0);
	X509_NAME_add_entry_by_txt(
	    name, "CN", MBSTRING_ASC, reinterpret_cast<const unsigned char*>("codec test"), -1, -1, 0);
	X509_set_issuer_name(certificate.get(), name);
	X509_sign(certificate.get(), key, EVP_sha256());
	std::unique_ptr<BIO, OpenSslFree> out(BIO_new(BIO_s_mem()));
	PEM_write_bio_X509(out.get(), certificate.get());
	identity.certificate_pem = read_bio(out.get());
	identity.private_key_pem = pem_of_key(key);
	return identity;
}

void test_signed_fabric(const std::string& corpus) {
	std::string sample;
	std::string provider;
	std::string authority;
	if (!read_file(corpus + "/sample.msf", sample) || !read_file(corpus + "/provider-cert.pem", provider) ||
	    !read_file(corpus + "/ca-cert.pem", authority)) {
		check("the corpus is readable", false);
		return;
	}
	const int64_t inside_validity = 1795000000; // 2026-11-18, within the test certificates' year
	const int64_t after_validity = 1900000000; // 2030
	std::string error;
	SignedFabric fabric;
	check("the stock tool's file parses",
	      parse_signed_fabric(sample, "https://example.org/sample.msf", fabric, error) && fabric.is_signed);
	check_text("algorithm", fabric.algorithm, "RS256");
	check_text("organization", fabric.organization, "Test Provider Inc.");
	// Computed with the openssl command line, as the corpus README records.
	check_text("fingerprint", fabric.fingerprint, "482cda4c2b6c2a81f46a39ec4232f140b24b439dba4b6040b4b7610506c490b7");
	check("organization hash is a SHA-256", fabric.organization_hash.size() == 64);
	check("the payload is the document the tool signed",
	      fabric.payload.find("\"successor\": \"deadbeef0123456789abcdef\"") != std::string::npos);
	check("its signature holds", verify_fabric_signature(fabric, error));
	check("its chain reaches the test root",
	      verify_fabric_chain(fabric, { authority }, inside_validity, error) == ChainVerdict::trusted);
	check("its trust level", fabric_trust_level(fabric, { authority }, inside_validity, error) == TrustLevel::verified);
	check("after the certificates' year it is expired, not untrusted",
	      fabric_trust_level(fabric, { authority }, after_validity, error) == TrustLevel::expired);

	// The plan's control: one byte of the payload changed. The segment still decodes; the signature must not hold.
	size_t first_dot = sample.find('.');
	std::string altered = sample;
	altered[first_dot + 20] = altered[first_dot + 20] == 'A' ? 'B' : 'A';
	SignedFabric altered_fabric;
	bool altered_parses = parse_signed_fabric(altered, "", altered_fabric, error);
	control("a payload changed by one byte", !altered_parses || !verify_fabric_signature(altered_fabric, error));
	control("a root the file does not chain to",
	        verify_fabric_chain(fabric, { provider }, inside_validity, error) == ChainVerdict::untrusted);
	control("no roots at all", fabric_trust_level(fabric, {}, inside_validity, error) == TrustLevel::unverified);
	SignedFabric confused = fabric;
	confused.algorithm = "ES256";
	control("an RSA key read under an elliptic algorithm", !verify_fabric_signature(confused, error));
	confused.algorithm = "none";
	control("the algorithm called none", !verify_fabric_signature(confused, error));
	control("two segments", !parse_signed_fabric("abc.def", "", altered_fabric, error));
	control("four segments", !parse_signed_fabric("a.b.c.d", "", altered_fabric, error));

	SignedFabric plain;
	check("plain JSON is an unsigned fabric",
	      parse_signed_fabric("\xEF\xBB\xBF {\"Container\":\"a\"}", "https://example.org/a.msf", plain, error) &&
	          !plain.is_signed);
	check_text("named by the hash of its address and content",
	           plain.fingerprint,
	           sha256_hex(std::string("https://example.org/a.msf") + "\xEF\xBB\xBF {\"Container\":\"a\"}"));
	check("and has no trust", fabric_trust_level(plain, { authority }, inside_validity, error) == TrustLevel::none);
	control("plain text that is not JSON", !parse_signed_fabric("{not json", "", plain, error));

	std::string document = "{\"Container\":\"signed here\",\"Services\":{},\"Modules\":[]}";
	std::unique_ptr<EVP_PKEY, OpenSslFree> elliptic_key(EVP_EC_gen("P-256"));
	std::unique_ptr<EVP_PKEY, OpenSslFree> wide_key(EVP_EC_gen("P-384"));
	std::unique_ptr<EVP_PKEY, OpenSslFree> rsa_key(EVP_RSA_gen(2048));
	if (!elliptic_key || !wide_key || !rsa_key) {
		check("test keys can be made", false);
		return;
	}
	TestIdentity elliptic = make_identity(elliptic_key.get(), "Elliptic Here");
	TestIdentity wide = make_identity(wide_key.get(), "Wide Here");
	TestIdentity rsa = make_identity(rsa_key.get(), "RSA Here");
	struct Case {
		const char* algorithm;
		const TestIdentity* identity;
	};
	for (const Case& entry :
	     { Case{ "ES256", &elliptic }, Case{ "ES384", &wide }, Case{ "RS256", &rsa }, Case{ "RS512", &rsa } }) {
		std::string compact = sign_fabric(
		    document, entry.identity->private_key_pem, entry.identity->certificate_pem, entry.algorithm, error);
		SignedFabric round;
		bool held = !compact.empty() && parse_signed_fabric(compact, "", round, error) && round.payload == document &&
		            round.algorithm == entry.algorithm && verify_fabric_signature(round, error) &&
		            fabric_trust_level(round, { entry.identity->certificate_pem }, inside_validity, error) ==
		                TrustLevel::verified;
		check("a file signed here verifies under its own root", held);
		// The other identity's root must not vouch for it.
		control("a file signed here under somebody else's root",
		        fabric_trust_level(round, { authority }, inside_validity, error) == TrustLevel::unverified);
	}
	control("an elliptic key of the wrong curve for the algorithm",
	        sign_fabric(document, wide.private_key_pem, wide.certificate_pem, "ES256", error).empty());
	std::string compact = sign_fabric(document, elliptic.private_key_pem, elliptic.certificate_pem, "ES256", error);
	SignedFabric swapped;
	parse_signed_fabric(compact, "", swapped, error);
	std::string kept = swapped.signature;
	swapped.signature = kept.substr(32) + kept.substr(0, 32);
	control("an elliptic signature with its halves swapped", !verify_fabric_signature(swapped, error));
	swapped.signature = kept.substr(0, 63);
	control("an elliptic signature a byte short", !verify_fabric_signature(swapped, error));

	// FIPS 180-2's "abc".
	check("a module pin in hex",
	      module_matches_pin("sha256-ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "abc"));
	check("a module pin in base64", module_matches_pin("sha256-ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0=", "abc"));
	control("a pin for other bytes",
	        !module_matches_pin("sha256-ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "abd"));
	control("a pin of an unknown digest", !module_matches_pin("md5-900150983cd24fb0d6963f7d28e17f72", "abc"));
}

void test_fabric_document(const std::string& corpus) {
	std::string stool;
	std::string scene;
	if (!read_file(corpus + "/stool.json", stool) || !read_file(corpus + "/stool-and-bucket.json", scene)) {
		check("the corpus is readable", false);
		return;
	}
	std::string error;
	FabricDocument document;
	check("the quickstart's fabric parses", parse_fabric_document(stool, document, error));
	check_text("container", document.container, "example-stool");
	check("the older Services array reads as none", document.services.empty());
	check("one module",
	      document.modules.size() == 1 && document.modules[0].url == "wasm/map.wasm" &&
	          document.modules[0].hash.empty());
	check("one physical node, its index assigned",
	      document.has_scene && document.scene.object_class == CLASS_PHYSICAL && document.scene.index_assigned &&
	          document.scene.index == 1 && document.scene.reference == "assets/Stool.glb" &&
	          count_fabric_nodes(document.scene) == 1);
	check("no lights of its own", !document.has_primary);
	check("an absent transform is the identity",
	      document.scene.position[2] == 0 && document.scene.rotation[3] == 1 && document.scene.scale[0] == 1);

	check("the nested fabric parses", parse_fabric_document(scene, document, error));
	check("four nodes", document.has_scene && count_fabric_nodes(document.scene) == 4 && document.has_primary);
	const FabricNode& root = document.scene;
	// The bucket names itself P-1, so the stool's assigned index is the next free one.
	check("an assigned index avoids the ones in use",
	      root.index == 2 && root.children[0].index == 1 && !root.children[0].index_assigned);
	check("lights are their own class, numbered apart",
	      root.children[1].object_class == CLASS_LIGHT && root.children[1].index == 1 && root.children[2].index == 2 &&
	          root.children[1].has_type && root.children[1].type == 2);
	check("a child's position", root.children[0].position[2] == 0.428);
	check("properties are kept as written",
	      root.children[2].properties.find("\"fAngleOpening\":35") != std::string::npos);
	check("the map service",
	      document.services.size() == 1 && document.services[0].name == "Map" &&
	          document.services[0].object_class == 73 && document.services[0].object_index == 1 &&
	          document.services[0].service == "MVIO" && document.services[0].root_url == "https://map.example.org");
	check("the module's pin is carried", document.modules[0].hash.rfind("sha256-", 0) == 0);

	check_text("a reference beside the fabric",
	           resolve_fabric_reference("https://host.example/my-fabric/stool.json?v=1", "assets/Stool.glb"),
	           "https://host.example/my-fabric/assets/Stool.glb");
	check_text("a reference from the root",
	           resolve_fabric_reference("https://host.example/my-fabric/stool.json", "/objects/a.glb"),
	           "https://host.example/objects/a.glb");
	check_text("an absolute reference",
	           resolve_fabric_reference("https://host.example/a.json", "https://other.example/b.glb"),
	           "https://other.example/b.glb");
	check_text("a fabric at the root",
	           resolve_fabric_reference("https://host.example", "a.glb"),
	           "https://host.example/a.glb");

	check("a composed integer names class and index",
	      parse_fabric_document("{\"Data\":{\"Scene\":{\"Head\":{\"Self\":20547673299877893}}}}", document, error) &&
	          document.scene.object_class == 73 && document.scene.index == 5);

	control("a node with no Head.Self",
	        !parse_fabric_document("{\"Data\":{\"Scene\":{\"Name\":\"x\"}}}", document, error));
	control("an index that is not decimal",
	        !parse_fabric_document("{\"Data\":{\"Scene\":{\"Head\":{\"Self\":\"P-1x\"}}}}", document, error));
	control("a position of two numbers",
	        !parse_fabric_document(
	            "{\"Data\":{\"Scene\":{\"Head\":{\"Self\":\"P-1\"},\"Transform\":{\"Position\":[1,2]}}}}",
	            document,
	            error));
	control("a module with no address",
	        !parse_fabric_document("{\"Modules\":[{\"sHash\":\"sha256-00\"}]}", document, error));
	std::string deep = "{\"Head\":{\"Self\":\"P-?\"}}";
	for (int level = 0; level < FABRIC_MAXIMUM_DEPTH + 2; level++) {
		deep = "{\"Head\":{\"Self\":\"P-?\"},\"aChildren\":[" + deep + "]}";
	}
	control("a scene nested past the limit",
	        !parse_fabric_document("{\"Data\":{\"Scene\":" + deep + "}}", document, error));
	control("a fabric that is a list", !parse_fabric_document("[]", document, error));
}

bool every_index_is_stated(const FabricNode& node) {
	bool stated = !node.index_assigned;
	for (const FabricNode& child : node.children) {
		stated = stated && every_index_is_stated(child);
	}
	return stated;
}

// The fabric and the module a stock deployment serves, fetched at their pinned hashes by the flake (see
// corpus/README.md). These are files this code had no hand in.
void test_stock_fabric(const std::string& stock) {
	std::string fabric_text;
	std::string module_bytes;
	if (!read_file(stock + "/artemis.msf.json", fabric_text) || !read_file(stock + "/map.wasm", module_bytes)) {
		check("the stock files are readable", false);
		return;
	}
	std::string error;
	SignedFabric fabric;
	check("the stock fabric is plain JSON, unsigned",
	      parse_signed_fabric(fabric_text, "https://cdn.rp1.com/fabric/artemis.msf.json", fabric, error) &&
	          !fabric.is_signed);
	FabricDocument document;
	check("the stock fabric parses", parse_fabric_document(fabric.payload, document, error));
	check_text("its container", document.container, "solar-system");
	check("its scene is 49 celestial nodes, every index stated",
	      document.has_scene && count_fabric_nodes(document.scene) == 49 &&
	          document.scene.object_class == CLASS_CELESTIAL && document.scene.index == 2 && document.scene.type == 9 &&
	          every_index_is_stated(document.scene));
	check("it sets its own lights and names no service", document.has_primary && document.services.empty());
	const FabricNode& sun = document.scene.children[0];
	check("the Sun: its bound, its surface's orbit and texture",
	      sun.name == "Sun" && sun.has_bound && sun.bound[0] == 695700000 && sun.children.size() == 1 &&
	          sun.children[0].type == 17 && sun.children[0].reference == "/res/texture/celestial/sun.jpg" &&
	          sun.children[0].orbit.find("\"tmPeriod\":140341220") != std::string::npos);

	// The stock file pins the stock module. That the two agree settles how a pin is written: lowercase hex.
	check("one pinned module", document.modules.size() == 1 && document.modules[0].url == "wasm/map.wasm");
	check("the stock module matches the stock fabric's pin",
	      document.modules.size() == 1 && module_matches_pin(document.modules[0].hash, module_bytes));
	check_text("where the module is fetched from",
	           resolve_fabric_reference("https://cdn.rp1.com/fabric/artemis.msf.json", document.modules[0].url),
	           "https://cdn.rp1.com/fabric/wasm/map.wasm");
	std::string altered = module_bytes;
	altered[altered.size() / 2] = static_cast<char>(altered[altered.size() / 2] ^ 1);
	control("the stock module with one bit changed",
	        document.modules.size() == 1 && !module_matches_pin(document.modules[0].hash, altered));
}

// A row of the Lean model's table (lean/MapTrigonometry.lean): an argument and the result there, each written
// as the shortest decimal that reads back as its double.
struct TrigonometryRow {
	const char* argument;
	const char* result;
};

using TrigonometryFunction = bool (*)(double, double&);

// Whether the function gives exactly the claimed double at the argument.
bool trigonometry_row_holds(TrigonometryFunction function, const char* argument, const char* claimed) {
	double result = 0;
	return function(std::strtod(argument, nullptr), result) &&
	       double_bits_of(result) == double_bits_of(std::strtod(claimed, nullptr));
}

// How many doubles apart two doubles of one sign are.
uint64_t doubles_apart(double left, double right) {
	uint64_t left_bits = double_bits_of(left);
	uint64_t right_bits = double_bits_of(right);
	return left_bits > right_bits ? left_bits - right_bits : right_bits - left_bits;
}

void test_map_trigonometry() {
	// The thirteen rows the model holds, proved there from a series in exact arithmetic: the radians of 0, 30, 60,
	// 90 and 180 degrees, and the three chords the script measures.
	const TrigonometryRow sines[] = { { "0", "0" },
		                              { "0.5235987755982988", "0.49999999999999994" },
		                              { "1.0471975511965976", "0.8660254037844386" },
		                              { "1.5707963267948966", "1" },
		                              { "3.141592653589793", "1.2246467991473532e-16" } };
	const TrigonometryRow cosines[] = { { "0", "1" },
		                                { "0.5235987755982988", "0.8660254037844387" },
		                                { "1.0471975511965976", "0.5000000000000001" },
		                                { "1.5707963267948966", "6.123233995736766e-17" },
		                                { "3.141592653589793", "-1" } };
	const TrigonometryRow arcsines[] = { { "0", "0" },
		                                 { "0.7071067811865475", "0.7853981633974482" },
		                                 { "1", "1.5707963267948966" } };
	for (const TrigonometryRow& row : sines) {
		check((std::string("the model's sine of ") + row.argument).c_str(),
		      trigonometry_row_holds(map_sine, row.argument, row.result));
	}
	for (const TrigonometryRow& row : cosines) {
		check((std::string("the model's cosine of ") + row.argument).c_str(),
		      trigonometry_row_holds(map_cosine, row.argument, row.result));
	}
	for (const TrigonometryRow& row : arcsines) {
		check((std::string("the model's arcsine of ") + row.argument).c_str(),
		      trigonometry_row_holds(map_arcsine, row.argument, row.result));
	}
	check("the radians of a degree are the double nearest pi over 180",
	      double_bits_of(std::strtod("0.017453292519943295", nullptr)) == 0x3F91DF46A2529D39);
	check("thirty degrees in radians is the model's argument",
	      30.0 * double_of_bits(0x3F91DF46A2529D39) == std::strtod("0.5235987755982988", nullptr));

	double result = 0;
	check("a sine is odd", map_sine(-0.5235987755982988, result) && result == -0.49999999999999994);
	check("a cosine is even", map_cosine(-1.0471975511965976, result) && result == 0.5000000000000001);
	check("an arcsine is odd", map_arcsine(-0.7071067811865475, result) && result == -0.7853981633974482);
	check("a small angle is its own sine", map_sine(0x1p-40, result) && result == 0x1p-40);
	check("and its cosine is one", map_cosine(0x1p-40, result) && result == 1);
	check("a sine at four, the last angle answered", map_sine(4, result) && doubles_apart(result, std::sin(4.0)) <= 1);

	// Nothing here asks the platform's library, whose last digit is its own. It is asked now, as a second
	// opinion: a sound library is never more than one double away.
	uint64_t seed = 20261223;
	bool sines_near = true;
	bool cosines_near = true;
	bool arcsines_near = true;
	for (int sample = 0; sample < 2000; sample++) {
		seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
		double angle = (static_cast<double>(seed >> 11) / 9007199254740992.0) * 8 - 4;
		double sine = 0;
		double cosine = 0;
		sines_near = sines_near && map_sine(angle, sine) && doubles_apart(sine, std::sin(angle)) <= 1;
		cosines_near = cosines_near && map_cosine(angle, cosine) && doubles_apart(cosine, std::cos(angle)) <= 1;
	}
	for (int sample = 0; sample < 200; sample++) {
		seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
		double chord = (static_cast<double>(seed >> 11) / 9007199254740992.0) * 2 - 1;
		double angle = 0;
		arcsines_near = arcsines_near && map_arcsine(chord, angle) && doubles_apart(angle, std::asin(chord)) <= 1;
	}
	check("2000 sines are within one double of the platform library's", sines_near);
	check("2000 cosines are within one double of the platform library's", cosines_near);
	check("200 arcsines are within one double of the platform library's", arcsines_near);

	// The model's own planted rows, each a digit off, and the arguments past which there is no answer.
	control("the sine of a sixth of a turn a digit up", !trigonometry_row_holds(map_sine, "0.5235987755982988", "0.5"));
	control("the cosine of a quarter turn taken as zero",
	        !trigonometry_row_holds(map_cosine, "1.5707963267948966", "0"));
	control("the cosine of a quarter turn a digit off",
	        !trigonometry_row_holds(map_cosine, "1.5707963267948966", "6.123233995736767e-17"));
	control("the sine of a half turn taken as zero", !trigonometry_row_holds(map_sine, "3.141592653589793", "0"));
	control("the arcsine of a quarter turn's chord a digit up",
	        !trigonometry_row_holds(map_arcsine, "0.7071067811865475", "0.7853981633974483"));
	control("the arcsine of one a digit up", !trigonometry_row_holds(map_arcsine, "1", "1.5707963267948968"));
	control("a sine past four", !map_sine(4.000000000000001, result));
	control("a cosine past four the other way", !map_cosine(-4.000000000000001, result));
	control("an arcsine past one", !map_arcsine(1.0000000000000002, result));
}

} // namespace

int main(int argc, char** argv) {
	if (argc < 3) {
		std::printf("usage: spatial_fabric_codec_test <corpus directory> <stock directory>\n");
		return 2;
	}
	std::string corpus = argv[1];
	test_stock_fabric(argv[2]);
	test_byte_text();
	test_http_request();
	test_web_socket_frame();
	test_engine_and_socket_io();
	test_datagram_fragment();
	test_session();
	test_canonical_json();
	test_deep_json();
	test_many_names();
	test_object_json();
	test_map_trigonometry();
	test_signed_fabric(corpus);
	test_fabric_document(corpus);

	std::printf("spatial_fabric_codec_test: %zu checks, %zu failed; %zu planted controls, %zu not caught\n",
	            checks_run,
	            checks_failed,
	            controls_run,
	            controls_failed);
	if (checks_failed != 0 || controls_failed != 0 || checks_run == 0 || controls_run == 0) {
		std::printf("SPATIAL_FABRIC_CODEC_FAIL\n");
		return 1;
	}
	std::printf("SPATIAL_FABRIC_CODEC_PASS\n");
	return 0;
}
