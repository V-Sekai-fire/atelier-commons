/*
 * NetphysHost.h
 *
 * Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in
 * compliance with the License. You may obtain a copy at http://www.apache.org/licenses/LICENSE-2.0
 *
 * What netphysd takes from the host: sockets, OS entropy and timer setup, on POSIX and on Windows. The calls that
 * are the same on both (recvfrom, sendto, bind, listen, shutdown, clock_gettime) stay at their call sites.
 */

#ifndef FDBSERVER_NETPHYS_NETPHYSHOST_H
#define FDBSERVER_NETPHYS_NETPHYSHOST_H
#pragma once

#include <cerrno>
#include <cstddef>
#include <cstdint>

#ifdef _WIN32
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <bcrypt.h>
#include <mmsystem.h>
#include <mstcpip.h>
#include <sys/types.h>
#ifndef SIO_UDP_CONNRESET // Microsoft's mstcpip.h has it, mingw's does not
#define SIO_UDP_CONNRESET _WSAIOW(IOC_VENDOR, 12)
#endif
#else
#include <arpa/inet.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#if defined(__linux__) || defined(__APPLE__)
#include <sys/random.h>
#endif
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#endif

namespace netphys::host {

#ifdef _WIN32

// A SOCKET is a kernel handle, which Windows keeps to 32 significant bits, so an int holds one as it does a POSIX fd.
constexpr int SEND_FLAGS = 0;
constexpr int SHUTDOWN_WRITE = SD_SEND;

// Before the first socket. Also asks for a 1 ms timer: the default 15.6 ms one is as long as a whole 64 Hz tick, so
// each wait would end a tick late.
inline bool start() {
	WSADATA data;
	if (WSAStartup(MAKEWORD(2, 2), &data) != 0)
		return false;
	timeBeginPeriod(1);
	return true;
}

inline void closeSocket(int p_fd) {
	closesocket((SOCKET)p_fd);
}

inline bool setNonBlocking(int p_fd, bool p_on) {
	u_long mode = p_on ? 1 : 0;
	return ioctlsocket((SOCKET)p_fd, FIONBIO, &mode) == 0;
}

inline int openSocket(int p_family, int p_type) {
	SOCKET opened = WSASocketW(p_family, p_type, 0, nullptr, 0, WSA_FLAG_OVERLAPPED | WSA_FLAG_NO_HANDLE_INHERIT);
	if (opened == INVALID_SOCKET)
		return -1;
	if (p_type == SOCK_DGRAM) {
		// Without this, one ICMP port-unreachable from a peer that left makes the next recvfrom fail.
		BOOL report = FALSE;
		DWORD returned = 0;
		WSAIoctl(opened, SIO_UDP_CONNRESET, &report, sizeof report, nullptr, 0, &returned, nullptr, nullptr);
	}
	setNonBlocking((int)opened, true);
	return (int)opened;
}

// SO_REUSEADDR on Windows lets another process take a port in use, so a listener asks for the opposite.
inline void setListenerOptions(int p_fd) {
	BOOL one = TRUE;
	setsockopt((SOCKET)p_fd, SOL_SOCKET, SO_EXCLUSIVEADDRUSE, (char const*)&one, sizeof one);
}

// Blocking calls on p_fd that give up after p_milliseconds. An accepted socket inherits the listener's nonblocking
// mode on Windows, so that is cleared first.
inline void setBlockingWithTimeout(int p_fd, int p_milliseconds) {
	setNonBlocking(p_fd, false);
	DWORD timeout = (DWORD)p_milliseconds;
	setsockopt((SOCKET)p_fd, SOL_SOCKET, SO_RCVTIMEO, (char const*)&timeout, sizeof timeout);
	setsockopt((SOCKET)p_fd, SOL_SOCKET, SO_SNDTIMEO, (char const*)&timeout, sizeof timeout);
}

inline bool wouldBlock() {
	return WSAGetLastError() == WSAEWOULDBLOCK;
}

inline bool connectPending() {
	return WSAGetLastError() == WSAEWOULDBLOCK;
}

inline bool writable(int p_fd) {
	WSAPOLLFD check{ (SOCKET)p_fd, POLLOUT, 0 };
	return WSAPoll(&check, 1, 0) > 0;
}

inline int socketError(int p_fd) {
	int error = 0;
	int length = sizeof error;
	return getsockopt((SOCKET)p_fd, SOL_SOCKET, SO_ERROR, (char*)&error, &length) == 0 ? error : -1;
}

inline bool randomBytes(void* r_bytes, size_t p_count) {
	return BCryptGenRandom(nullptr, (PUCHAR)r_bytes, (ULONG)p_count, BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0;
}

#else

constexpr int SEND_FLAGS = MSG_NOSIGNAL;
constexpr int SHUTDOWN_WRITE = SHUT_WR;

inline bool start() {
	return true;
}

inline void closeSocket(int p_fd) {
	close(p_fd);
}

inline bool setNonBlocking(int p_fd, bool p_on) {
	int flags = fcntl(p_fd, F_GETFL, 0);
	return fcntl(p_fd, F_SETFL, p_on ? flags | O_NONBLOCK : flags & ~O_NONBLOCK) == 0;
}

inline int openSocket(int p_family, int p_type) {
	int opened = socket(p_family, p_type, 0);
	if (opened >= 0) {
		fcntl(opened, F_SETFD, FD_CLOEXEC);
		setNonBlocking(opened, true);
	}
	return opened;
}

inline void setListenerOptions(int p_fd) {
	int one = 1;
	setsockopt(p_fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
}

inline void setBlockingWithTimeout(int p_fd, int p_milliseconds) {
	struct timeval timeout = { p_milliseconds / 1000, (p_milliseconds % 1000) * 1000 };
	setsockopt(p_fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);
	setsockopt(p_fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof timeout);
}

inline bool wouldBlock() {
	return errno == EAGAIN || errno == EWOULDBLOCK;
}

inline bool connectPending() {
	return errno == EINPROGRESS;
}

inline bool writable(int p_fd) {
	pollfd check{ p_fd, POLLOUT, 0 };
	return ::poll(&check, 1, 0) > 0;
}

inline int socketError(int p_fd) {
	int error = 0;
	socklen_t length = sizeof error;
	return getsockopt(p_fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0 ? error : -1;
}

inline bool randomBytes(void* r_bytes, size_t p_count) {
	size_t done = 0;
	while (done < p_count) {
		ssize_t got = getrandom((uint8_t*)r_bytes + done, p_count - done, 0);
		if (got <= 0)
			return false;
		done += (size_t)got;
	}
	return true;
}

#endif

} // namespace netphys::host

#endif // FDBSERVER_NETPHYS_NETPHYSHOST_H
