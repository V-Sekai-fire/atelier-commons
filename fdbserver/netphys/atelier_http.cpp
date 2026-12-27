// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Generic HTTP front for the store. Routes are path prefixes over
// documents and blobs; every rule about their contents lives in the
// client. Tokens are issued generically on /v1/native-pair.
#include "atelier_store.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <string>
#include <unordered_set>
#include <vector>
#include <algorithm>

namespace atelier {
namespace {

std::string header(const std::string& request, const char* name) {
  std::string wanted = std::string(name) + ":";
  std::size_t at = request.find(wanted);
  if (at == std::string::npos) return "";
  std::size_t end = request.find("\r\n", at);
  std::string value = request.substr(at + wanted.size(), end - at - wanted.size());
  while (!value.empty() && value[0] == ' ') value.erase(value.begin());
  return value;
}

std::string urlDecode(const std::string& in) {
  std::string out;
  for (std::size_t i = 0; i < in.size(); ++i) {
    if (in[i] == '%' && i + 2 < in.size()) {
      out += static_cast<char>(std::stoi(in.substr(i + 1, 2), nullptr, 16));
      i += 2;
    } else {
      out += in[i];
    }
  }
  return out;
}

std::string randomToken() {
  static const char* alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-";
  std::string token;
  while (token.size() < 43) token += alphabet[std::rand() % 64];
  return token;
}

void reply(int fd, int code, const std::string& body, const std::string& contentType) {
  std::string response = "HTTP/1.1 " + std::to_string(code) + " OK\r\nContent-Type: " + contentType +
                         "\r\nContent-Length: " + std::to_string(body.size()) + "\r\nConnection: close\r\n\r\n" + body;
  ::send(fd, response.data(), response.size(), 0);
}

}  // namespace

class AtelierHttp {
 public:
  explicit AtelierHttp(IAtelierStore& store) : store_(store) {}
  void setSeed(const std::string& seed) { seed_ = seed; }

  void serve(int port) {
    int listener = ::socket(AF_INET, SOCK_STREAM, 0);
    int reuse = 1;
    ::setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    address.sin_port = htons(port);
    if (::bind(listener, reinterpret_cast<sockaddr*>(&address), sizeof(address)) != 0 ||
        ::listen(listener, 16) != 0) {
      std::perror("atelierd: listen");
      std::exit(1);
    }
    std::fprintf(stderr, "Anime Atelier Companion ready at http://127.0.0.1:%d\n", port);
    while (true) {
      int client = ::accept(listener, nullptr, nullptr);
      if (client < 0) continue;
      handle(client);
      ::close(client);
    }
  }

 private:
  IAtelierStore& store_;
  std::map<std::string, std::string> spaces_;  // token -> space partition
  std::string seed_;

  std::string spaceFor(const std::string& request) {
    std::string auth = header(request, "Authorization");
    if (auth.rfind("Bearer ", 0) != 0) return "";
    auto it = spaces_.find(auth.substr(7));
    return it == spaces_.end() ? "" : it->second;
  }

 public:
  void handle(int fd) {
    std::string request;
    char buffer[8192];
    while (request.find("\r\n\r\n") == std::string::npos) {
      ssize_t n = ::recv(fd, buffer, sizeof(buffer), 0);
      if (n <= 0) return;
      request.append(buffer, n);
    }
    std::size_t headEnd = request.find("\r\n\r\n");
    std::string head = request.substr(0, headEnd);
    std::string body = request.substr(headEnd + 4);
    std::size_t contentLength = 0;
    try {
      contentLength = static_cast<std::size_t>(std::stoul(header(request, "Content-Length")));
    } catch (...) {
    }
    while (body.size() < contentLength) {
      ssize_t n = ::recv(fd, buffer, std::min<std::size_t>(sizeof(buffer), contentLength - body.size()), 0);
      if (n <= 0) break;
      body.append(buffer, n);
    }

    std::string firstLine;
    {
      std::size_t lineEnd = head.find("\r\n");
      firstLine = head.substr(0, lineEnd);
    }
    std::vector<std::string> parts;
    std::size_t cursor = 0;
    while (cursor < firstLine.size()) {
      std::size_t space = firstLine.find(' ', cursor);
      parts.push_back(firstLine.substr(cursor, space - cursor));
      if (space == std::string::npos) break;
      cursor = space + 1;
    }
    if (parts.size() < 2) return;
    const std::string& method = parts[0];
    std::string path = urlDecode(parts[1].substr(0, parts[1].find('?')));
    const std::string& origin = header(request, "Origin");
    const std::string space = spaceFor(request);
    const bool allowedOrigin = origin == "http://127.0.0.1:5848" || origin == "https://atelier-tui.local" ||
                               origin == "http://localhost:5848";

    auto json = [&](int code, const std::string& value) { reply(fd, code, value, "application/json"); };
    auto requireSpace = [&](int code) { return space.empty() ? (json(code, "{\"error\":\"Connect Anime Atelier Companion first.\"}"), true) : false; };

    if (path == "/v1/native-pair" && method == "POST") {
      std::string token = randomToken();
      spaces_[token] = "s" + randomToken();
      json(200, "{\"service\":\"atelier-companion\",\"token\":\"" + token + "\"}");
      return;
    }
    if (path == "/v1/status") {
      json(200, "{\"protocol\":1,\"service\":\"atelier-companion\",\"paired\":false}");
      return;
    }
    if (path == "/api/intern" || path.rfind("/api/intern/", 0) == 0) {
      if (!allowedOrigin) return json(403, "{\"error\":\"Access denied.\"}");
      if (requireSpace(401)) return;
      if (path == "/api/intern") {
        if (method == "GET") {
          std::string doc;
          json(200, store_.getDoc(space, "intern:root", doc) ? doc : (seed_.empty() ? "{\"fields\":[]}" : seed_));
        } else if (method == "POST") {
          store_.setDoc(space, "intern:root", body);
          json(200, "{\"stored\":true}");
        } else {
          json(405, "{\"error\":\"Unsupported method.\"}");
        }
        return;
      }
      std::string key = path.substr(std::string("/api/intern/").size());
      if (method == "GET") {
        std::string doc;
        if (store_.getDoc(space, "intern:" + key, doc)) json(200, doc);
        else json(404, "{\"error\":\"Unknown intern field.\"}");
      } else if (method == "POST") {
        store_.setDoc(space, "intern:" + key, body);
        json(200, body);
      } else {
        json(405, "{\"error\":\"Unsupported method.\"}");
      }
      return;
    }
    if (path == "/api/fabric") {
      if (!allowedOrigin) return json(403, "{\"error\":\"Access denied.\"}");
      if (requireSpace(401)) return;
      if (method == "GET") {
        std::string doc;
        json(200, store_.getDoc(space, "fabric:root", doc) ? doc : "{\"entities\":[]}");
      } else if (method == "POST") {
        store_.setDoc(space, "fabric:root", body);
        json(200, "{\"stored\":true}");
      } else {
        json(405, "{\"error\":\"Unsupported method.\"}");
      }
      return;
    }
    if (path == "/api/vis/picked-image" || path.rfind("/api/vis/picked/", 0) == 0) {
      if (!allowedOrigin) return json(403, "{\"error\":\"Access denied.\"}");
      if (requireSpace(401)) return;
      std::string kind = path == "/api/vis/picked-image" ? "image" : path.substr(std::string("/api/vis/picked/").size());
      if (method == "POST") {
        store_.setBlob(space, "vis:" + kind, body, header(request, "Content-Type"));
        json(200, "{\"stored\":true}");
      } else if (method == "GET") {
        Blob blob;
        if (store_.getBlob(space, "vis:" + kind, blob)) reply(fd, 200, blob.bytes, blob.contentType);
        else json(404, "{\"error\":\"Nothing picked for this modality yet.\"}");
      }
      return;
    }
    if (path == "/api/vis") {
      if (requireSpace(401)) return;
      json(200, "{\"ok\":true}");
      return;
    }
    json(404, "{\"error\":\"Unknown companion route.\"}");
  }
};

}  // namespace atelier
