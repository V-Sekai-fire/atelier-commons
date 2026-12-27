// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Generic document and blob storage for atelierd. This role knows no
// editor rules: documents and blobs are stored verbatim under string
// keys, and every rule about their shape lives in the client.
#pragma once
#include <map>
#include <string>

namespace atelier {

struct Blob {
  std::string bytes;
  std::string contentType;
};

class IAtelierStore {
 public:
  virtual ~IAtelierStore() = default;
  virtual bool getDoc(const std::string& key, std::string& out) = 0;
  virtual void setDoc(const std::string& key, const std::string& value) = 0;
  virtual bool getBlob(const std::string& key, Blob& out) = 0;
  virtual void setBlob(const std::string& key, const std::string& bytes, const std::string& contentType) = 0;
};

class MemoryStore : public IAtelierStore {
 public:
  bool getDoc(const std::string& key, std::string& out) override {
    auto it = docs_.find(key);
    if (it == docs_.end()) return false;
    out = it->second;
    return true;
  }
  void setDoc(const std::string& key, const std::string& value) override { docs_[key] = value; }
  bool getBlob(const std::string& key, Blob& out) override {
    auto it = blobs_.find(key);
    if (it == blobs_.end()) return false;
    out = it->second;
    return true;
  }
  void setBlob(const std::string& key, const std::string& bytes, const std::string& contentType) override {
    blobs_[key] = Blob{bytes, contentType};
  }

 private:
  std::map<std::string, std::string> docs_;
  std::map<std::string, Blob> blobs_;
};

}  // namespace atelier
