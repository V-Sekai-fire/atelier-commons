// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
//
// Included before everything else, in place of picoquic's wincompat.h, whose include guard it takes. That file is for
// MSVC: it defines __attribute__ away and makes ssize_t an int, which breaks the C++ headers of each file that
// includes picoquic.h. llvm-mingw has gettimeofday, ssize_t and __attribute__, so only the Windows headers remain.
#ifndef WINCOMPAT_H
#define WINCOMPAT_H

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>

#include <stdint.h>
#include <sys/time.h>
#include <sys/types.h>

#endif // WINCOMPAT_H
