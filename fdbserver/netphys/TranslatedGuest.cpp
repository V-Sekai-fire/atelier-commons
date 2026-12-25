/*
 * TranslatedGuest.cpp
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

#include "fdbserver/netphys/TranslatedGuest.h"

#ifdef NETPHYS_HAS_TRANSLATED_GUEST
namespace netphys::guest_native {
extern FlowRV::NativeGuest const avbd; // tools/guest_translator.cpp writes it
}
#endif

namespace netphys {

FlowRV::NativeProgram const* translated_guest(std::string_view p_sha256, char const*& r_reason) {
#ifdef NETPHYS_HAS_TRANSLATED_GUEST
	if (p_sha256 != guest_native::avbd.sha256) {
		r_reason = "this build has another guest translated";
		return nullptr;
	}
	if (!__builtin_cpu_supports("fma") || !__builtin_cpu_supports("sse4.1")) {
		r_reason = "the processor has no fused multiply-add";
		return nullptr;
	}
	static FlowRV::NativeProgram const program(guest_native::avbd);
	return &program;
#else
	(void)p_sha256;
	r_reason = "this build has no guest translated";
	return nullptr;
#endif
}

} // namespace netphys
