// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Tests for the generic HTTP store against MemoryStore: no cluster, no
// fdb_c.h. Exercises pairing, intern documents, fabric documents and
// picked blobs through real sockets.
#include "atelier_store.h"
#include "atelier_http.cpp"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cstdio>
#include <cstring>
#include <string>
#include <thread>

namespace {

int failures = 0;
void expect(bool condition, const char* name) {
	if (!condition) {
		++failures;
		std::fprintf(stderr, "FAIL: %s\n", name);
	}
}

std::string request(int port, const std::string& raw) {
	int fd = ::socket(AF_INET, SOCK_STREAM, 0);
	sockaddr_in address{};
	address.sin_family = AF_INET;
	address.sin_port = htons(port);
	address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	if (::connect(fd, reinterpret_cast<sockaddr*>(&address), sizeof(address)) != 0)
		return "";
	::send(fd, raw.data(), raw.size(), 0);
	std::string response;
	char buffer[4096];
	ssize_t n;
	while ((n = ::recv(fd, buffer, sizeof(buffer), 0)) > 0)
		response.append(buffer, n);
	::close(fd);
	return response;
}

std::string get(int port, const std::string& path, const std::string& token = "") {
	return request(port,
	               "GET " + path + " HTTP/1.1\r\nHost: x\r\nOrigin: http://127.0.0.1:5848\r\n" +
	                   (token.empty() ? "" : "Authorization: Bearer " + token + "\r\n") + "Connection: close\r\n\r\n");
}

std::string post(int port, const std::string& path, const std::string& body, const std::string& token = "") {
	return request(port,
	               "POST " + path +
	                   " HTTP/1.1\r\nHost: x\r\nOrigin: http://127.0.0.1:5848\r\nContent-Type: "
	                   "application/json\r\nContent-Length: " +
	                   std::to_string(body.size()) + "\r\n" +
	                   (token.empty() ? "" : "Authorization: Bearer " + token + "\r\n") + "Connection: close\r\n\r\n" +
	                   body);
}

} // namespace

int main() {
	atelier::MemoryStore store;
	atelier::AtelierHttp http(store);
	int port = 0;
	{
		int listener = ::socket(AF_INET, SOCK_STREAM, 0);
		sockaddr_in address{};
		address.sin_family = AF_INET;
		address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
		address.sin_port = 0;
		::bind(listener, reinterpret_cast<sockaddr*>(&address), sizeof(address));
		socklen_t len = sizeof(address);
		::getsockname(listener, reinterpret_cast<sockaddr*>(&address), &len);
		port = ntohs(address.sin_port);
		::close(listener);
	}
	// Serve on a background thread so the test can drive it over sockets.
	std::thread server([&] {
		int listener = ::socket(AF_INET, SOCK_STREAM, 0);
		int reuse = 1;
		::setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
		sockaddr_in address{};
		address.sin_family = AF_INET;
		address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
		address.sin_port = htons(port);
		::bind(listener, reinterpret_cast<sockaddr*>(&address), sizeof(address));
		::listen(listener, 8);
		for (int i = 0; i < 64; ++i) {
			int client = ::accept(listener, nullptr, nullptr);
			if (client < 0)
				break;
			http.handle(client);
			::close(client);
		}
		::close(listener);
	});
	server.detach();

	std::string paired = post(port, "/v1/native-pair", "{}");
	std::string token;
	{
		std::size_t at = paired.find("\"token\":\"");
		if (at != std::string::npos)
			token = paired.substr(at + 9, 43);
	}
	expect(!token.empty(), "native-pair issues a token");

	expect(get(port, "/api/intern", token).find("{\"fields\":[]}") != std::string::npos, "intern starts empty");
	expect(post(port, "/api/intern", "{\"fields\":[{\"kind\":\"numeric\",\"label\":\"body:icp\",\"value\":70}]}", token)
	               .find("stored") != std::string::npos,
	       "intern document stored");
	expect(get(port, "/api/intern", token).find("body:icp") != std::string::npos, "intern document read back");
	expect(post(port, "/api/intern/numeric/body:icp", "{\"value\":42}", token).find("42") != std::string::npos,
	       "field document stored");
	expect(get(port, "/api/intern/numeric/body:icp", token).find("42") != std::string::npos,
	       "field document read back");
	expect(post(port, "/api/fabric", "{\"entities\":[{\"type\":\"line\"}]}", token).find("stored") != std::string::npos,
	       "fabric document stored");
	expect(get(port, "/api/fabric", token).find("\"line\"") != std::string::npos, "fabric document read back");
	expect(post(port, "/api/vis/picked-image", "PNGDATA", token).find("stored") != std::string::npos,
	       "picked image stored");
	std::string blob = get(port, "/api/vis/picked/image", token);
	expect(blob.find("PNGDATA") != std::string::npos, "picked image read back");
	expect(get(port, "/api/intern").find("401") != std::string::npos, "unauthorized intern is 401");
	// A second pairing is a different space: it must not see the first
	// pairing's documents.
	std::string paired2 = post(port, "/v1/native-pair", "{}");
	std::string token2;
	{
		std::size_t at = paired2.find("\"token\":\"");
		if (at != std::string::npos)
			token2 = paired2.substr(at + 9, 43);
	}
	expect(!token2.empty() && token2 != token, "second pairing gets its own token");
	expect(get(port, "/api/intern", token2).find("body:icp") == std::string::npos, "spaces are partitioned");

	if (failures) {
		std::fprintf(stderr, "%d failures\n", failures);
		return 1;
	}
	std::fprintf(stderr, "atelier_store_test: all checks passed\n");
	return 0;
}
