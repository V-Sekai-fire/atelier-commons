/*
 * TranslatedGuest.h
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

#ifndef FDBSERVER_NETPHYS_TRANSLATED_GUEST_H
#define FDBSERVER_NETPHYS_TRANSLATED_GUEST_H

#include "fdbserver/netphys/FlowRV.h"

#include <string_view>

namespace netphys {

// The guest this build has as C++, for FlowRV::native. Null when it isn't the one p_sha256 names, and r_reason then
// says why: the guest is interpreted, some ten times slower, which whoever runs it has to say aloud.
FlowRV::NativeProgram const* translated_guest(std::string_view p_sha256, char const*& r_reason);

} // namespace netphys

#endif
