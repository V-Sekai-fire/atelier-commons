/*
 * NetphysDrive.h - netphysd's event loop state and the drive that runs one transaction to completion on it.
 *
 * An FDBFuture callback, fired on the fdb network thread, pushes the suspended coroutine handle onto `ready`
 * and signals `completionEventFd`; the loop thread drains the queue and resumes each handle. The main loop
 * waits on `loopEpollFd` (the eventfd, the UDP socket, the discovery listener); a drive waits on
 * `driveEpollFd`. The Flow port of the owner loop replaces this file whole.
 */
#ifndef FDBSERVER_NETPHYS_NETPHYSDRIVE_H
#define FDBSERVER_NETPHYS_NETPHYSDRIVE_H
#pragma once

#include <algorithm>
#include <chrono>
#include <coroutine>
#include <cstdint>
#include <deque>
#include <functional>
#ifdef _WIN32
#include "fdbserver/netphys/NetphysHost.h"
#include <vector>
#else
#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <unistd.h>
#endif

namespace netphys {

#ifdef _WIN32

// The same two wait sets as the epoll loop below, over WSAPoll. The completion signal is a UDP socket connected to
// itself: a byte sent on it makes it readable until the loop thread drains it, as an eventfd does.
struct LoopState {
	int completionSocket = -1;
	std::vector<WSAPOLLFD> loopSet; // the completion socket first, then what watchLoopFd adds
	bool driveWaitsOnLoopSet = false; // only drive_spin_proof's planted control sets this
	std::deque<std::coroutine_handle<>> ready;
	// What must not wait for a transaction. A drive calls it before each wait, and again after at most the microseconds
	// it returns. It must start no drive of its own.
	std::function<uint64_t()> whileDriving;
	uint64_t driveWakeups = 0;
};

inline void watchLoopFd(LoopState& r_loop, int p_fd) {
	r_loop.loopSet.push_back(WSAPOLLFD{ (SOCKET)p_fd, POLLIN, 0 });
}

inline void closeLoopState(LoopState& r_loop) {
	if (r_loop.completionSocket >= 0)
		host::closeSocket(r_loop.completionSocket);
	r_loop.completionSocket = -1;
	r_loop.loopSet.clear();
}

inline bool openLoopState(LoopState& r_loop) {
	r_loop.completionSocket = host::openSocket(AF_INET, SOCK_DGRAM);
	if (r_loop.completionSocket < 0)
		return false;
	SOCKET self = (SOCKET)r_loop.completionSocket;
	sockaddr_in address{};
	address.sin_family = AF_INET;
	address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	int length = sizeof address;
	if (bind(self, (sockaddr*)&address, sizeof address) != 0 || getsockname(self, (sockaddr*)&address, &length) != 0 ||
	    connect(self, (sockaddr*)&address, sizeof address) != 0) {
		closeLoopState(r_loop);
		return false;
	}
	watchLoopFd(r_loop, r_loop.completionSocket);
	return true;
}

// From any thread. A full socket buffer drops the byte, and then the socket is readable already.
inline void signalCompletion(LoopState& r_loop) {
	char one = 1;
	send((SOCKET)r_loop.completionSocket, &one, 1, 0);
}

inline void drainCompletionSignal(LoopState& r_loop) {
	char drained[64];
	while (recv((SOCKET)r_loop.completionSocket, drained, sizeof drained, 0) > 0) {
	}
}

// Both return the number of ready descriptors, 0 on timeout, below 0 on error.
inline int waitLoop(LoopState& r_loop, int p_timeoutMs) {
	return WSAPoll(r_loop.loopSet.data(), (ULONG)r_loop.loopSet.size(), p_timeoutMs);
}

inline int waitDrive(LoopState& r_loop, int p_timeoutMs) {
	return r_loop.driveWaitsOnLoopSet ? waitLoop(r_loop, p_timeoutMs) : WSAPoll(r_loop.loopSet.data(), 1, p_timeoutMs);
}

#else

struct LoopState {
	int completionEventFd = -1;
	int loopEpollFd = -1;
	int driveEpollFd = -1;
	std::deque<std::coroutine_handle<>> ready;
	// What must not wait for a transaction. A drive calls it before each wait, and again after at most the microseconds
	// it returns. It must start no drive of its own.
	std::function<uint64_t()> whileDriving;
	uint64_t driveWakeups = 0; // epoll_wait returns inside drives, the spin's measure
};

// Create the eventfd and the epoll set the main loop waits on; watchLoopFd adds its sockets to that set.
inline bool openLoopState(LoopState& r_loop) {
	r_loop.completionEventFd = eventfd(0, EFD_NONBLOCK);
	r_loop.loopEpollFd = epoll_create1(0);
	if (r_loop.completionEventFd < 0 || r_loop.loopEpollFd < 0)
		return false;
	struct epoll_event registration{};
	registration.events = EPOLLIN;
	registration.data.fd = r_loop.completionEventFd;
	epoll_ctl(r_loop.loopEpollFd, EPOLL_CTL_ADD, r_loop.completionEventFd, &registration);
	// A drive waits on the eventfd alone. The UDP socket is level-triggered and a drive leaves it unread,
	// so a drive that waited on the loop's set would spin on a queued datagram until its commit landed.
	r_loop.driveEpollFd = epoll_create1(0);
	if (r_loop.driveEpollFd < 0)
		return false;
	epoll_ctl(r_loop.driveEpollFd, EPOLL_CTL_ADD, r_loop.completionEventFd, &registration);
	return true;
}

inline void watchLoopFd(LoopState& r_loop, int p_fd) {
	struct epoll_event registration{};
	registration.events = EPOLLIN;
	registration.data.fd = p_fd;
	epoll_ctl(r_loop.loopEpollFd, EPOLL_CTL_ADD, p_fd, &registration);
}

inline void closeLoopState(LoopState& r_loop) {
	if (r_loop.driveEpollFd >= 0 && r_loop.driveEpollFd != r_loop.loopEpollFd)
		close(r_loop.driveEpollFd);
	close(r_loop.loopEpollFd);
	close(r_loop.completionEventFd);
}

// From any thread.
inline void signalCompletion(LoopState& r_loop) {
	uint64_t one = 1;
	ssize_t written = write(r_loop.completionEventFd, &one, sizeof one);
	(void)written;
}

inline void drainCompletionSignal(LoopState& r_loop) {
	uint64_t drained = 0;
	ssize_t got = read(r_loop.completionEventFd, &drained, sizeof drained);
	(void)got;
}

// Both return the number of ready descriptors, 0 on timeout, below 0 on error.
inline int waitLoop(LoopState& r_loop, int p_timeoutMs) {
	struct epoll_event events[8];
	return epoll_wait(r_loop.loopEpollFd, events, 8, p_timeoutMs);
}

inline int waitDrive(LoopState& r_loop, int p_timeoutMs) {
	struct epoll_event events[8];
	return epoll_wait(r_loop.driveEpollFd, events, 8, p_timeoutMs);
}

#endif

// Wait for a completion, at most p_timeoutMs, and call whileDriving meanwhile. Above 0: signalled. `ready` belongs to
// the signalling thread until then.
inline int waitCompletion(LoopState& r_loop, int p_timeoutMs) {
	std::chrono::steady_clock::time_point end =
	    std::chrono::steady_clock::now() + std::chrono::milliseconds(p_timeoutMs);
	int wait = p_timeoutMs;
	while (true) {
		if (r_loop.whileDriving) {
			wait = (int)std::min<uint64_t>((uint64_t)wait, (r_loop.whileDriving() + 999) / 1000);
		}
		int ready = waitDrive(r_loop, wait);
		if (ready != 0) {
			return ready;
		}
		int64_t left =
		    std::chrono::duration_cast<std::chrono::milliseconds>(end - std::chrono::steady_clock::now()).count();
		if (left <= 0) {
			return 0;
		}
		wait = (int)left;
	}
}

// Drive one root task to completion on the loop thread: resume it, then pump fdb completions until it
// finishes. The drive itself serves no UDP: inbound datagrams queue in the socket buffer until the next loop turn, or
// until whileDriving takes them. Task is CTask<T> or any coroutine task with the same handle and promise shape.
template <class T, class Task>
T runToCompletion(LoopState& r_loop, Task& r_task, T p_onTimeout) {
	r_task.handle.resume();
	while (!r_task.handle.done()) {
		int ready = waitCompletion(r_loop, 5000);
		r_loop.driveWakeups++;
		if (ready <= 0) {
			return p_onTimeout;
		}
		drainCompletionSignal(r_loop);
		while (!r_loop.ready.empty()) {
			std::coroutine_handle<> next = r_loop.ready.front();
			r_loop.ready.pop_front();
			next.resume();
		}
	}
	if (r_task.handle.promise().value.has_value()) {
		return *r_task.handle.promise().value;
	}
	return p_onTimeout;
}

} // namespace netphys

#endif // FDBSERVER_NETPHYS_NETPHYSDRIVE_H
