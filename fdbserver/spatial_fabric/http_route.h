/*
 * http_route.h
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

// What a request router needs over a parsed request, with no socket, no clock and no store: a table of
// routes, percent decoding, the fields of a JSON or form body and of the query as one JSON object, cookies,
// and an answer of any status with any headers.
//
// A JSON answer is written by canonical_json.h, like every other JSON text the map sends.
#ifndef FDBSERVER_SPATIAL_FABRIC_HTTP_ROUTE_H
#define FDBSERVER_SPATIAL_FABRIC_HTTP_ROUTE_H

#include "fdbserver/spatial_fabric/canonical_json.h"
#include "fdbserver/spatial_fabric/http_request.h"

#include "rapidjson/document.h"

#include <cstdint>
#include <deque>
#include <memory>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace spatial_fabric {

struct RouteResponse {
	int status = 404;
	std::vector<HttpHeader> headers; // neither Content-Type nor Content-Length
	std::string content_type;
	std::string body;
};

inline const char* http_reason(int status) {
	switch (status) {
	case 200:
		return "OK";
	case 204:
		return "No Content";
	case 302:
		return "Found";
	case 400:
		return "Bad Request";
	case 401:
		return "Unauthorized";
	case 403:
		return "Forbidden";
	case 404:
		return "Not Found";
	case 405:
		return "Method Not Allowed";
	case 413:
		return "Content Too Large";
	case 423:
		return "Locked";
	case 429:
		return "Too Many Requests";
	case 500:
		return "Internal Server Error";
	case 502:
		return "Bad Gateway";
	case 503:
		return "Service Unavailable";
	default:
		return "Unknown";
	}
}

inline int hexadecimal_digit(char character) {
	if (character >= '0' && character <= '9') {
		return character - '0';
	}
	if (character >= 'a' && character <= 'f') {
		return character - 'a' + 10;
	}
	if (character >= 'A' && character <= 'F') {
		return character - 'A' + 10;
	}
	return -1;
}

// False when a percent sign is not followed by two hexadecimal digits. In a form and in a query a plus sign
// is a space; in a path it is a plus sign.
inline bool percent_decode(std::string_view text, bool plus_is_space, std::string& out) {
	out.clear();
	out.reserve(text.size());
	for (size_t index = 0; index < text.size(); index++) {
		char character = text[index];
		if (character == '+' && plus_is_space) {
			out += ' ';
		} else if (character == '%') {
			bool whole = index + 2 < text.size();
			int high = whole ? hexadecimal_digit(text[index + 1]) : -1;
			int low = whole ? hexadecimal_digit(text[index + 2]) : -1;
			if (high < 0 || low < 0) {
				return false;
			}
			out += static_cast<char>(high * 16 + low);
			index += 2;
		} else {
			out += character;
		}
	}
	return true;
}

// Writes `text` so that percent_decode reads it back: everything but RFC 3986's unreserved characters is
// escaped.
inline std::string percent_encode(std::string_view text) {
	const char* digits = "0123456789ABCDEF";
	std::string out;
	for (char character : text) {
		uint8_t byte = static_cast<uint8_t>(character);
		bool unreserved = (byte >= 'A' && byte <= 'Z') || (byte >= 'a' && byte <= 'z') ||
		                  (byte >= '0' && byte <= '9') || byte == '-' || byte == '.' || byte == '_' || byte == '~';
		if (unreserved) {
			out += character;
		} else {
			out += '%';
			out += digits[byte >> 4];
			out += digits[byte & 15];
		}
	}
	return out;
}

struct FormField {
	std::string name;
	std::string value;
};

// The fields of `name=value&name=value`, decoded, in the order written. False when an escape is malformed.
inline bool parse_form(std::string_view text, std::vector<FormField>& fields) {
	size_t offset = 0;
	while (offset < text.size()) {
		size_t end = text.find('&', offset);
		if (end == std::string_view::npos) {
			end = text.size();
		}
		std::string_view pair = text.substr(offset, end - offset);
		offset = end + 1;
		if (pair.empty()) {
			continue;
		}
		size_t equals = pair.find('=');
		FormField field;
		if (!percent_decode(pair.substr(0, equals), true, field.name) ||
		    (equals != std::string_view::npos && !percent_decode(pair.substr(equals + 1), true, field.value))) {
			return false;
		}
		fields.push_back(std::move(field));
	}
	return true;
}

// The value of one cookie of the request, or null. A cookie's value is taken as it is written.
inline bool request_cookie(const HttpRequest& request, std::string_view name, std::string& value) {
	for (const HttpHeader& header : request.headers) {
		if (header.name != "cookie") {
			continue;
		}
		std::string_view text = header.value;
		size_t offset = 0;
		while (offset < text.size()) {
			size_t end = text.find(';', offset);
			if (end == std::string_view::npos) {
				end = text.size();
			}
			std::string_view pair = text.substr(offset, end - offset);
			offset = end + 1;
			while (!pair.empty() && pair.front() == ' ') {
				pair.remove_prefix(1);
			}
			size_t equals = pair.find('=');
			if (equals != std::string_view::npos && pair.substr(0, equals) == name) {
				value = std::string(pair.substr(equals + 1));
				return true;
			}
		}
	}
	return false;
}

// Puts a form's fields into a request's parameters. `user[name]` is the member `name` of the object `user`, one level
// deep, which is as deep as any request here goes. A name already there is left: the first writer wins.
class FormWriter {
public:
	explicit FormWriter(rapidjson::Document* parameters) : parameters(parameters) { top.see(*parameters); }

	void put(const FormField& field) {
		const size_t open = field.name.find('[');
		if (open == std::string::npos || open == 0 || field.name.back() != ']') {
			add(*parameters, top, field.name, text_value(field.value));
			return;
		}
		const size_t place =
		    add(*parameters, top, field.name.substr(0, open), rapidjson::Value(rapidjson::kObjectType));
		rapidjson::Value& object = (parameters->MemberBegin() + place)->value;
		if (!object.IsObject()) {
			return;
		}
		if (inner.size() <= place) {
			inner.resize(place + 1);
		}
		if (inner[place] == nullptr) {
			inner[place] = std::make_unique<Names>();
			inner[place]->see(object);
		}
		add(object, *inner[place], field.name.substr(open + 1, field.name.size() - open - 2), text_value(field.value));
	}

private:
	// The names of an object's members. The texts are kept here: rapidjson moves its own as the object grows.
	struct Names {
		std::deque<std::string> texts;
		NamePlaces places;

		void see(const rapidjson::Value& object) {
			size_t place = 0;
			for (rapidjson::Value::ConstMemberIterator member = object.MemberBegin(); member != object.MemberEnd();
			     ++member) {
				texts.emplace_back(member->name.GetString(), member->name.GetStringLength());
				places.first_place(texts.back(), place++);
			}
		}
	};

	rapidjson::Value text_value(const std::string& text) {
		return rapidjson::Value(text.data(), static_cast<rapidjson::SizeType>(text.size()), parameters->GetAllocator());
	}

	// Where the member `name` stands, once it is there.
	size_t add(rapidjson::Value& object, Names& names, std::string name, rapidjson::Value value) {
		names.texts.push_back(std::move(name));
		const size_t end = object.MemberCount();
		const size_t place = names.places.first_place(names.texts.back(), end);
		if (place == end) {
			object.AddMember(text_value(names.texts.back()), std::move(value), parameters->GetAllocator());
		}
		return place;
	}

	rapidjson::Document* parameters;
	Names top;
	std::vector<std::unique_ptr<Names>> inner; // of the objects among the members, by the member's place
};

// The request's fields as one JSON object: the body's, read as JSON or as a form by its Content-Type, and
// then the query's where the body named none. False when the body is neither, is malformed, or is JSON that
// is not an object.
inline bool request_parameters(const HttpRequest& request, rapidjson::Document& parameters) {
	parameters.SetObject();
	const std::string* stated = find_header(request, "content-type");
	std::string type = stated == nullptr ? std::string() : to_lowercase(*stated);
	std::vector<FormField> fields;
	if (type.rfind("application/x-www-form-urlencoded", 0) == 0) {
		if (!parse_form(request.body, fields)) {
			return false;
		}
	} else if (!request.body.empty()) {
		if (!type.empty() && type.find("json") == std::string::npos) {
			return false;
		}
		parameters.Parse<JAVASCRIPT_PARSE>(request.body.data(), request.body.size());
		if (parameters.HasParseError() || !parameters.IsObject()) {
			parameters.SetObject();
			return false;
		}
	}
	if (!parse_form(request.query, fields)) {
		return false;
	}
	FormWriter writer(&parameters);
	for (const FormField& field : fields) {
		writer.put(field);
	}
	return true;
}

// The member `name` of `object` when it is a string. A name written twice has its last value.
inline bool parameter_text(const rapidjson::Value& object, std::string_view name, std::string& text) {
	bool found = false;
	if (!object.IsObject()) {
		return false;
	}
	for (rapidjson::Value::ConstMemberIterator member = object.MemberBegin(); member != object.MemberEnd(); ++member) {
		if (std::string_view(member->name.GetString(), member->name.GetStringLength()) != name) {
			continue;
		}
		found = member->value.IsString();
		if (found) {
			text.assign(member->value.GetString(), member->value.GetStringLength());
		}
	}
	return found;
}

inline const rapidjson::Value* parameter_object(const rapidjson::Value& object, std::string_view name) {
	const rapidjson::Value* found = nullptr;
	if (!object.IsObject()) {
		return nullptr;
	}
	for (rapidjson::Value::ConstMemberIterator member = object.MemberBegin(); member != object.MemberEnd(); ++member) {
		if (std::string_view(member->name.GetString(), member->name.GetStringLength()) == name) {
			found = member->value.IsObject() ? &member->value : nullptr;
		}
	}
	return found;
}

// A JSON object written member by member, in the order they are added.
struct JsonObjectText {
	std::string text = "{";

	void name(std::string_view member) {
		if (text.size() > 1) {
			text += ',';
		}
		append_json_string(text, member);
		text += ':';
	}
	void string(std::string_view member, std::string_view value) {
		name(member);
		append_json_string(text, value);
	}
	void integer(std::string_view member, int64_t value) {
		name(member);
		text += std::to_string(value);
	}
	void boolean(std::string_view member, bool value) {
		name(member);
		text += value ? "true" : "false";
	}
	void null(std::string_view member) {
		name(member);
		text += "null";
	}
	// `json` is a JSON text of its own.
	void json(std::string_view member, std::string_view json) {
		name(member);
		text += json;
	}
	std::string done() const { return text + "}"; }
};

// An answer whose body is `json`, as JavaScript would write it. A text that is not JSON is this host's
// defect, and is answered as one.
inline RouteResponse json_response(int status, std::string_view json) {
	RouteResponse response;
	response.content_type = "application/json; charset=utf-8";
	if (!canonical_json(json, response.body)) {
		response.status = 500;
		response.body = "{\"message\":\"Internal Server Error\",\"code\":\"internal_server_error\"}";
		return response;
	}
	response.status = status;
	return response;
}

// A refusal in the one shape most of them have: the message, then the status as a word.
inline RouteResponse json_refusal(int status, std::string_view message, std::string_view code) {
	JsonObjectText body;
	body.string("message", message);
	body.string("code", code);
	return json_response(status, body.done());
}

inline RouteResponse text_response(int status, std::string_view content_type, std::string_view body) {
	RouteResponse response;
	response.status = status;
	response.content_type = std::string(content_type);
	response.body = std::string(body);
	return response;
}

struct Route {
	const char* method;
	const char* pattern; // segments between slashes; one that begins with a colon takes any one segment
	int handler;
};

// The path's segments, each decoded. False when the path does not begin with a slash, holds an empty
// segment past the first, or holds a malformed escape or an escaped slash.
inline bool path_segments(std::string_view path, std::vector<std::string>& segments) {
	segments.clear();
	if (path.empty() || path[0] != '/') {
		return false;
	}
	size_t offset = 1;
	while (offset <= path.size()) {
		size_t end = path.find('/', offset);
		if (end == std::string_view::npos) {
			end = path.size();
		}
		std::string segment;
		if (!percent_decode(path.substr(offset, end - offset), false, segment) ||
		    segment.find('/') != std::string::npos) {
			return false;
		}
		// One slash at the end names the same thing as none.
		if (segment.empty() && end != path.size()) {
			return false;
		}
		if (!segment.empty()) {
			segments.push_back(std::move(segment));
		}
		offset = end + 1;
	}
	return true;
}

// The first route whose method and pattern the request fits, with what its colon segments took, in order.
// Null when there is none. The method "*" fits every method.
template <size_t count>
const Route* match_route(const Route (&routes)[count],
                         std::string_view method,
                         const std::vector<std::string>& segments,
                         std::vector<std::string>& taken) {
	for (const Route& route : routes) {
		if (method != route.method && std::string_view(route.method) != "*") {
			continue;
		}
		std::vector<std::string> pattern;
		if (!path_segments(route.pattern, pattern) || pattern.size() != segments.size()) {
			continue;
		}
		taken.clear();
		bool fits = true;
		for (size_t index = 0; index < pattern.size() && fits; index++) {
			if (!pattern[index].empty() && pattern[index][0] == ':') {
				taken.push_back(segments[index]);
			} else {
				fits = pattern[index] == segments[index];
			}
		}
		if (fits) {
			return &route;
		}
	}
	return nullptr;
}

} // namespace spatial_fabric

#endif
