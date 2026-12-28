// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The FoundationDB-backed store, over the libfdb_c surface netphysd
// uses. Keys are standard FDB string tuples via releng::encodeTuple:
// ("atelier", "doc", key) and ("atelier", "blob", key). Documents are
// stored as JSON text and blobs as raw bytes with their content type
// appended after a NUL separator. No editor logic here.
#define FDB_API_VERSION 800
#include "atelier_fdb.h"

#include <foundationdb/fdb_c.h>
#include "fdbserver/netphys/RelEngine.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

namespace atelier {
namespace {

std::string docKeyOf(const std::string& space, const std::string& key) {
	return netphys::releng::encodeTuple({ "doc", netphys::ByteView(space), netphys::ByteView(key) });
}

std::string blobKeyOf(const std::string& space, const std::string& key) {
	return netphys::releng::encodeTuple({ "blob", netphys::ByteView(space), netphys::ByteView(key) });
}

void die(fdb_error_t error, const char* what) {
	if (error != 0) {
		std::fprintf(stderr, "atelierd: %s failed: fdb error %d\n", what, error);
		std::exit(1);
	}
}

} // namespace

FdbStore::FdbStore(const char* clusterFile) {
	die(fdb_select_api_version(FDB_API_VERSION), "select api version");
	die(fdb_setup_network(), "setup network");
	die(fdb_create_database(clusterFile, &db_), "database open");
	if (!db_) {
		std::fprintf(stderr, "atelierd: could not open cluster %s\n", clusterFile);
		std::exit(1);
	}
}

bool FdbStore::getDoc(const std::string& space, const std::string& key, std::string& out) {
	FDBTransaction* txn = nullptr;
	die(fdb_database_create_transaction(db_, &txn), "begin transaction");
	std::string full = docKeyOf(space, key);
	FDBFuture* future = fdb_transaction_get(txn, reinterpret_cast<const uint8_t*>(full.data()), full.size(), 0);
	die(fdb_future_get_error(future), "get");
	fdb_bool_t present = 0;
	const uint8_t* value = nullptr;
	int valueLength = 0;
	die(fdb_future_get_value(future, &present, &value, &valueLength), "get value");
	if (present)
		out.assign(reinterpret_cast<const char*>(value), valueLength);
	FDBFuture* committed = fdb_transaction_commit(txn);
	die(fdb_future_get_error(committed), "commit");
	fdb_future_destroy(committed);
	fdb_transaction_destroy(txn);
	return present != 0;
}

void FdbStore::setDoc(const std::string& space, const std::string& key, const std::string& value) {
	FDBTransaction* txn = nullptr;
	die(fdb_database_create_transaction(db_, &txn), "begin transaction");
	std::string full = docKeyOf(space, key);
	fdb_transaction_set(txn,
	                    reinterpret_cast<const uint8_t*>(full.data()),
	                    full.size(),
	                    reinterpret_cast<const uint8_t*>(value.data()),
	                    value.size());
	FDBFuture* committed = fdb_transaction_commit(txn);
	die(fdb_future_get_error(committed), "commit");
	fdb_future_destroy(committed);
	fdb_transaction_destroy(txn);
}

bool FdbStore::getBlob(const std::string& space, const std::string& key, Blob& out) {
	FDBTransaction* txn = nullptr;
	die(fdb_database_create_transaction(db_, &txn), "begin transaction");
	std::string full = blobKeyOf(space, key);
	FDBFuture* future = fdb_transaction_get(txn, reinterpret_cast<const uint8_t*>(full.data()), full.size(), 0);
	die(fdb_future_get_error(future), "get");
	fdb_bool_t present = 0;
	const uint8_t* value = nullptr;
	int valueLength = 0;
	die(fdb_future_get_value(future, &present, &value, &valueLength), "get value");
	if (present) {
		const char* raw = reinterpret_cast<const char*>(value);
		const char* sep = static_cast<const char*>(std::memchr(value, '\0', valueLength));
		if (sep) {
			out.bytes.assign(raw, sep - raw);
			out.contentType.assign(sep + 1, valueLength - (sep - raw) - 1);
		} else {
			out.bytes.assign(raw, valueLength);
			out.contentType = "application/octet-stream";
		}
	}
	FDBFuture* committed = fdb_transaction_commit(txn);
	die(fdb_future_get_error(committed), "commit");
	fdb_future_destroy(committed);
	fdb_transaction_destroy(txn);
	return present != 0;
}

void FdbStore::setBlob(const std::string& space,
                       const std::string& key,
                       const std::string& bytes,
                       const std::string& contentType) {
	std::string stored = bytes + '\0' + contentType;
	FDBTransaction* txn = nullptr;
	die(fdb_database_create_transaction(db_, &txn), "begin transaction");
	std::string full = blobKeyOf(space, key);
	fdb_transaction_set(txn,
	                    reinterpret_cast<const uint8_t*>(full.data()),
	                    full.size(),
	                    reinterpret_cast<const uint8_t*>(stored.data()),
	                    stored.size());
	FDBFuture* committed = fdb_transaction_commit(txn);
	die(fdb_future_get_error(committed), "commit");
	fdb_future_destroy(committed);
	fdb_transaction_destroy(txn);
}

} // namespace atelier
