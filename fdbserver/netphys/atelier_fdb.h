// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Declaration of the FoundationDB-backed store. The definition lives in
// atelier_fdb.cpp, which is the only file that includes fdb_c.h.
#pragma once
#include "atelier_store.h"

typedef struct FDB_database FDBDatabase;

namespace atelier {
class FdbStore : public IAtelierStore {
public:
	explicit FdbStore(const char* clusterFile);
	bool getDoc(const std::string& space, const std::string& key, std::string& out) override;
	void setDoc(const std::string& space, const std::string& key, const std::string& value) override;
	bool getBlob(const std::string& space, const std::string& key, Blob& out) override;
	void setBlob(const std::string& space,
	             const std::string& key,
	             const std::string& bytes,
	             const std::string& contentType) override;

private:
	FDBDatabase* db_ = nullptr;
};
} // namespace atelier
