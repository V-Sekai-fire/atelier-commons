/*
 * state_machine.h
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

// A state machine in the manner of Erlang's gen_statem, and the actor that runs one.
//
// A machine is a class with a named state and one transition function:
//
//   State state;
//   std::vector<Action> handle_event(const Event& event);
//   bool stopped() const;
//
// handle_event reads no clock, touches no socket and awaits nothing: all it does is move `state`, change the
// machine's own data, and say what is to be done. That is what lets a machine be read, and tested, alone.
//
// The actor owns the machine. It takes events from the machine's mailbox one at a time, in the order they
// arrived, and carries out each action through the machine's shell:
//
//   Future<Void> Shell::perform(const Action& action, std::vector<Event>& next);
//
// An event the shell puts in `next` is the outcome of what it just performed, and the machine gets it before
// anything waiting in the mailbox (gen_statem's next_event). Nobody reads a machine's fields to learn what
// it did: what one machine has to tell another goes into that machine's mailbox.
//
// A timeout is an event. A machine starts a timer with an action and gets the timer's event when the time is
// out; starting a timer again moves it, and a negative time cancels it:
//
//   static bool timer_request(const Action& action, int& timer, double& seconds);
//   static Event timeout_event(int timer);
//
// A machine that has to know how late it is asks for the time of each event. The actor writes it into the event as
// the event is handled, so a timer that fires late says so:
//
//   static void handled_at(Event& event, double seconds);
#ifndef FDBSERVER_SPATIAL_FABRIC_STATE_MACHINE_H
#define FDBSERVER_SPATIAL_FABRIC_STATE_MACHINE_H

#include "flow/CoroUtils.h"
#include "flow/flow.h"

#include <cstddef>
#include <deque>
#include <functional>
#include <utility>
#include <vector>

namespace spatial_fabric {

// Where to send something to an actor: a message handed to an address is in that actor's mailbox. It is
// what a process identifier is to gen_statem, with the message's type in it.
template <class Message>
using Address = std::function<void(Message)>;

struct MachineTimer {
	int timer = 0;
	double deadline = 0;
};

// Longer than any run: a timer asked for with this much time or more is never started.
constexpr double MACHINE_TIMER_NEVER = 1e8;

template <class Machine, class Shell>
Future<Void> run_state_machine(Machine* machine, FutureStream<typename Machine::Event> mailbox, Shell* shell) {
	std::deque<typename Machine::Event> next;
	std::vector<MachineTimer> timers;
	for (;;) {
		typename Machine::Event event;
		if (!next.empty()) {
			event = std::move(next.front());
			next.pop_front();
		} else {
			if (machine->stopped()) {
				co_return;
			}
			size_t due = timers.size();
			for (size_t index = 0; index < timers.size(); index++) {
				if (due == timers.size() || timers[index].deadline < timers[due].deadline) {
					due = index;
				}
			}
			bool fired = false;
			Future<Void> timer = Never();
			if (due != timers.size()) {
				timer = delay(timers[due].deadline > now() ? timers[due].deadline - now() : 0);
			}
			// The mailbox is asked first: what arrived before a deadline is acted on before the deadline's event.
			co_await Choose()
			    .When(mailbox, [&event](typename Machine::Event const& arrived) { event = arrived; })
			    .When(timer, [&fired](Void const&) { fired = true; })
			    .run();
			if (fired) {
				event = Machine::timeout_event(timers[due].timer);
				timers.erase(timers.begin() + static_cast<std::ptrdiff_t>(due));
			}
		}
		if constexpr (requires { Machine::handled_at(event, 0.0); }) {
			Machine::handled_at(event, now());
		}
		std::vector<typename Machine::Action> actions = machine->handle_event(event);
		for (const typename Machine::Action& action : actions) {
			int timer = 0;
			double seconds = 0;
			if (Machine::timer_request(action, timer, seconds)) {
				for (size_t index = 0; index < timers.size();) {
					if (timers[index].timer == timer) {
						timers.erase(timers.begin() + static_cast<std::ptrdiff_t>(index));
					} else {
						index++;
					}
				}
				if (seconds >= 0 && seconds < MACHINE_TIMER_NEVER) {
					timers.push_back(MachineTimer{ timer, now() + seconds });
				}
				continue;
			}
			std::vector<typename Machine::Event> produced;
			co_await shell->perform(action, produced);
			for (typename Machine::Event& outcome : produced) {
				next.push_back(std::move(outcome));
			}
		}
	}
}

} // namespace spatial_fabric

#endif
