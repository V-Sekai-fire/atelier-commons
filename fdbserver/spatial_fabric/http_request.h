/*
 * http_request.h
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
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

// HTTP/1.1 request parsing and response writing over byte buffers: no socket, no clock.
//
// A request with neither Content-Length nor Transfer-Encoding has an empty body, which is what every
// browser GET is. A chunked request body is refused with 501: no client of the map service sends one.
#ifndef FDBSERVER_SPATIAL_FABRIC_HTTP_REQUEST_H
#define FDBSERVER_SPATIAL_FABRIC_HTTP_REQUEST_H

#include "fdbserver/spatial_fabric/byte_text.h"

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace spatial_fabric {

enum class ParseStatus { incomplete, complete, invalid };

struct HttpHeader {
	std::string name; // lowercase
	std::string value;
};

struct HttpRequest {
	std::string method;
	std::string target;
	std::string path;
	std::string query;
	std::vector<HttpHeader> headers;
	std::string body;
};

struct HttpParseResult {
	ParseStatus status = ParseStatus::incomplete;
	size_t consumed = 0; // bytes of the buffer this request took, when complete
	int error_status = 0; // the response status to send, when invalid
	HttpRequest request;
};

inline const std::string* find_header(const HttpRequest& request, std::string_view lowercase_name) {
	for (const HttpHeader& header : request.headers) {
		if (header.name == lowercase_name) {
			return &header.value;
		}
	}
	return nullptr;
}

// Whether a comma-separated header value names `lowercase_token`, compared without case.
inline bool header_has_token(std::string_view value, std::string_view lowercase_token) {
	size_t offset = 0;
	while (offset <= value.size()) {
		size_t comma = value.find(',', offset);
		if (comma == std::string_view::npos) {
			comma = value.size();
		}
		size_t begin = offset;
		size_t end = comma;
		while (begin < end && (value[begin] == ' ' || value[begin] == '\t')) {
			begin++;
		}
		while (end > begin && (value[end - 1] == ' ' || value[end - 1] == '\t')) {
			end--;
		}
		if (to_lowercase(value.substr(begin, end - begin)) == lowercase_token) {
			return true;
		}
		offset = comma + 1;
	}
	return false;
}

inline HttpParseResult invalid_http_request(int error_status) {
	HttpParseResult result;
	result.status = ParseStatus::invalid;
	result.error_status = error_status;
	return result;
}

inline HttpParseResult parse_http_request(std::string_view buffer,
                                          size_t maximum_head = 16384,
                                          size_t maximum_body = 1048576) {
	HttpParseResult result;
	size_t head_end = buffer.find("\r\n\r\n");
	if (head_end == std::string_view::npos) {
		if (buffer.size() > maximum_head) {
			return invalid_http_request(431);
		}
		return result;
	}
	if (head_end > maximum_head) {
		return invalid_http_request(431);
	}
	std::string_view head = buffer.substr(0, head_end);
	size_t line_end = head.find("\r\n");
	std::string_view request_line = head.substr(0, line_end);
	size_t first_space = request_line.find(' ');
	size_t last_space = request_line.rfind(' ');
	if (first_space == std::string_view::npos || last_space == first_space || first_space == 0) {
		return invalid_http_request(400);
	}
	std::string_view version = request_line.substr(last_space + 1);
	if (version != "HTTP/1.1" && version != "HTTP/1.0") {
		return invalid_http_request(505);
	}
	HttpRequest& request = result.request;
	request.method = std::string(request_line.substr(0, first_space));
	request.target = std::string(request_line.substr(first_space + 1, last_space - first_space - 1));
	if (request.target.empty() || request.target.find(' ') != std::string::npos) {
		return invalid_http_request(400);
	}
	size_t question = request.target.find('?');
	request.path = request.target.substr(0, question);
	if (question != std::string::npos) {
		request.query = request.target.substr(question + 1);
	}

	size_t offset = line_end == std::string_view::npos ? head.size() : line_end + 2;
	while (offset < head.size()) {
		size_t next = head.find("\r\n", offset);
		if (next == std::string_view::npos) {
			next = head.size();
		}
		std::string_view line = head.substr(offset, next - offset);
		size_t colon = line.find(':');
		// A name ending in white space before the colon is how request smuggling is spelled.
		if (colon == std::string_view::npos || colon == 0 || line[colon - 1] == ' ' || line[colon - 1] == '\t') {
			return invalid_http_request(400);
		}
		size_t value_begin = colon + 1;
		size_t value_end = line.size();
		while (value_begin < value_end && (line[value_begin] == ' ' || line[value_begin] == '\t')) {
			value_begin++;
		}
		while (value_end > value_begin && (line[value_end - 1] == ' ' || line[value_end - 1] == '\t')) {
			value_end--;
		}
		HttpHeader header;
		header.name = to_lowercase(line.substr(0, colon));
		header.value = std::string(line.substr(value_begin, value_end - value_begin));
		request.headers.push_back(std::move(header));
		offset = next + 2;
	}

	if (find_header(request, "transfer-encoding") != nullptr) {
		return invalid_http_request(501);
	}
	uint64_t body_length = 0;
	bool seen_length = false;
	for (const HttpHeader& header : request.headers) {
		if (header.name != "content-length") {
			continue;
		}
		uint64_t value = 0;
		if (header.value.empty() || header.value.size() > 18) {
			return invalid_http_request(400);
		}
		for (char digit : header.value) {
			if (digit < '0' || digit > '9') {
				return invalid_http_request(400);
			}
			value = value * 10 + static_cast<uint64_t>(digit - '0');
		}
		// Two lengths that disagree leave the end of the message open to two readings.
		if (seen_length && value != body_length) {
			return invalid_http_request(400);
		}
		seen_length = true;
		body_length = value;
	}
	if (body_length > maximum_body) {
		return invalid_http_request(413);
	}
	size_t body_begin = head_end + 4;
	if (buffer.size() - body_begin < body_length) {
		return result;
	}
	request.body = std::string(buffer.substr(body_begin, body_length));
	result.status = ParseStatus::complete;
	result.consumed = body_begin + body_length;
	return result;
}

// Content-Length is written here; the caller's headers must not carry one.
inline std::string format_http_response(int status,
                                        std::string_view reason,
                                        const std::vector<HttpHeader>& headers,
                                        std::string_view body) {
	std::string out = "HTTP/1.1 " + std::to_string(status) + " " + std::string(reason) + "\r\n";
	for (const HttpHeader& header : headers) {
		out += header.name;
		out += ": ";
		out += header.value;
		out += "\r\n";
	}
	out += "Content-Length: " + std::to_string(body.size()) + "\r\n\r\n";
	out += body;
	return out;
}

struct HttpResponse {
	ParseStatus status = ParseStatus::incomplete;
	size_t consumed = 0;
	int code = 0;
	std::vector<HttpHeader> headers;
	std::string body;
};

// A response whose body length is stated. One that states none is refused: the only responses read here
// are a map host's own, which always state it.
inline HttpResponse parse_http_response(std::string_view buffer,
                                        size_t maximum_head = 16384,
                                        size_t maximum_body = 1048576) {
	HttpResponse response;
	size_t head_end = buffer.find("\r\n\r\n");
	if (head_end == std::string_view::npos) {
		response.status = buffer.size() > maximum_head ? ParseStatus::invalid : ParseStatus::incomplete;
		return response;
	}
	std::string_view head = buffer.substr(0, head_end);
	size_t line_end = head.find("\r\n");
	std::string_view status_line = head.substr(0, line_end);
	if (status_line.size() < 12 || status_line.substr(0, 7) != "HTTP/1." || status_line[8] != ' ') {
		response.status = ParseStatus::invalid;
		return response;
	}
	for (size_t index = 9; index < 12; index++) {
		if (status_line[index] < '0' || status_line[index] > '9') {
			response.status = ParseStatus::invalid;
			return response;
		}
		response.code = response.code * 10 + (status_line[index] - '0');
	}
	bool has_length = false;
	uint64_t body_length = 0;
	size_t offset = line_end == std::string_view::npos ? head.size() : line_end + 2;
	while (offset < head.size()) {
		size_t next = head.find("\r\n", offset);
		if (next == std::string_view::npos) {
			next = head.size();
		}
		std::string_view line = head.substr(offset, next - offset);
		size_t colon = line.find(':');
		if (colon == std::string_view::npos || colon == 0) {
			response.status = ParseStatus::invalid;
			return response;
		}
		size_t value_begin = colon + 1;
		while (value_begin < line.size() && (line[value_begin] == ' ' || line[value_begin] == '\t')) {
			value_begin++;
		}
		HttpHeader header;
		header.name = to_lowercase(line.substr(0, colon));
		header.value = std::string(line.substr(value_begin));
		if (header.name == "content-length") {
			body_length = 0;
			if (header.value.empty() || header.value.size() > 18) {
				response.status = ParseStatus::invalid;
				return response;
			}
			for (char digit : header.value) {
				if (digit < '0' || digit > '9') {
					response.status = ParseStatus::invalid;
					return response;
				}
				body_length = body_length * 10 + static_cast<uint64_t>(digit - '0');
			}
			has_length = true;
		}
		response.headers.push_back(std::move(header));
		offset = next + 2;
	}
	if (!has_length || body_length > maximum_body) {
		response.status = ParseStatus::invalid;
		return response;
	}
	size_t body_begin = head_end + 4;
	if (buffer.size() - body_begin < body_length) {
		return response;
	}
	response.body = std::string(buffer.substr(body_begin, body_length));
	response.status = ParseStatus::complete;
	response.consumed = body_begin + body_length;
	return response;
}

inline std::string format_http_get(std::string_view host, std::string_view target) {
	return "GET " + std::string(target) + " HTTP/1.1\r\nHost: " + std::string(host) + "\r\n\r\n";
}

} // namespace spatial_fabric

#endif
