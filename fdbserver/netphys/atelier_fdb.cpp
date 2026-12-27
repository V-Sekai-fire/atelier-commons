// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The FoundationDB-backed store. Keys live under the atelier/ prefix;
// documents are stored as JSON text and blobs as raw bytes with their
// content type appended after a NUL separator. No editor logic here.
#include "atelier_fdb.h"

#include <foundationdb/fdb_c.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

namespace atelier {
namespace {

const char* kPrefix = "atelier/\x00";

std::string keyOf(const std::string& key) { return std::string(kPrefix) + key; }

void die(FDBError* error, const char* what) {
  if (error && error->code != 0) {
    std::fprintf(stderr, "atelierd: %s failed: %s (%d)\n", what, error->error_message, error->code);
    std::exit(1);
  }
}

}  // namespace

class FdbStore : public IAtelierStore {
 public:
  explicit FdbStore(const char* clusterFile) {
    FDBAPIVersionSelect(710);
    FDBError* netError = nullptr;
    FDBNetworkOptionsCreate(netError);
    die(netError, "network options");
    FDBNetworkStart(netError);
    die(netError, "network start");
    FDBError* dbError = nullptr;
    db_ = FDBOpenDatabase(clusterFile, dbError);
    die(dbError, "database open");
    if (!db_) {
      std::fprintf(stderr, "atelierd: could not open cluster %s\n", clusterFile);
      std::exit(1);
    }
  }

  bool getDoc(const std::string& key, std::string& out) override {
    FDBTransaction* txn = FDBBeginTransaction(db_);
    FDBError* error = nullptr;
    FDBFuture* future = FDBGet(txn, keyOf(key).c_str(), error);
    die(error, "get");
    FDBKeyValue kv = {nullptr, 0, nullptr, 0};
    FDBFutureGetValue(future, &kv, error);
    die(error, "get value");
    bool found = kv.value != nullptr;
    if (found) out.assign(kv.value, kv.value_length);
    FDBCommitTransaction(txn, error);
    die(error, "commit");
    FDBFutureRelease(future);
    return found;
  }

  void setDoc(const std::string& key, const std::string& value) override {
    FDBTransaction* txn = FDBBeginTransaction(db_);
    FDBError* error = nullptr;
    FDBSet(txn, keyOf(key).c_str(), value.c_str(), value.size(), error);
    die(error, "set");
    FDBCommitTransaction(txn, error);
    die(error, "commit");
  }

  bool getBlob(const std::string& key, Blob& out) override {
    FDBTransaction* txn = FDBBeginTransaction(db_);
    FDBError* error = nullptr;
    FDBFuture* future = FDBGet(txn, keyOf(key).c_str(), error);
    die(error, "get");
    FDBKeyValue kv = {nullptr, 0, nullptr, 0};
    FDBFutureGetValue(future, &kv, error);
    die(error, "get value");
    bool found = kv.value != nullptr;
    if (found) {
      const char* sep = static_cast<const char*>(std::memchr(kv.value, '\0', kv.value_length));
      if (sep) {
        out.bytes.assign(kv.value, sep - kv.value);
        out.contentType.assign(sep + 1, kv.value_length - (sep - kv.value) - 1);
      } else {
        out.bytes.assign(kv.value, kv.value_length);
        out.contentType = "application/octet-stream";
      }
    }
    FDBCommitTransaction(txn, error);
    die(error, "commit");
    FDBFutureRelease(future);
    return found;
  }

  void setBlob(const std::string& key, const std::string& bytes, const std::string& contentType) override {
    std::string stored = bytes + '\0' + contentType;
    FDBTransaction* txn = FDBBeginTransaction(db_);
    FDBError* error = nullptr;
    FDBSet(txn, keyOf(key).c_str(), stored.c_str(), stored.size(), error);
    die(error, "set");
    FDBCommitTransaction(txn, error);
    die(error, "commit");
  }

 private:
  FDBDatabase db_ = nullptr;
};

}  // namespace atelier
