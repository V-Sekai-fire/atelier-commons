/*
 * freestanding_guest.cpp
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

// The header as a freestanding rv64imac guest sees it: no C++ standard library, no libc, one memcpy of the
// guest's own. It is compiled and linked to show the header asks for nothing else; it is not run.
#define BLAKE3_FREESTANDING
#include "contrib/blake3/blake3.h"

extern "C" void* memcpy(void* destination, const void* source, size_t count) {
	uint8_t* to = static_cast<uint8_t*>(destination);
	const uint8_t* from = static_cast<const uint8_t*>(source);
	for (size_t index = 0; index < count; index++) {
		to[index] = from[index];
	}
	return destination;
}

extern "C" void _start() {
	static const uint8_t input[3] = { 0, 1, 2 };
	uint8_t digest[32];
	blake3::digest(input, sizeof input, digest);
	volatile uint64_t fingerprint = blake3::digest_u64(input, sizeof input) ^ digest[31];
	(void)fingerprint;
	for (;;) {
	}
}
