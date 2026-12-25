// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// One person's walk: walking_legs.hpp's steps with the matcher between the first and the second. The matcher is asked
// through the guest's own functions (guest/mm/main.cpp), which are to be there already.
//
// A search looks at nearly every pose and costs a millisecond or more, ten times a second for each person, so the
// matcher runs on a thread of its own: a frame asks, and the next frame has the answer. The clip is not late for
// that: the answer is played on by the frame's own time, as the matcher itself will.
#pragma once
#include "walking_legs.hpp"
#include <condition_variable>
#include <deque>
#include <mutex>
#include <thread>

namespace walking_legs
{
inline std::vector<walk_clips::Clip> loaded;

struct Person
{
    mm::Controller controller;
    const float* baked = nullptr; // the database this controller was started on
    Avatar avatar;
    Walk walk;
    Fit fit;
    // The matcher's last answer, as mm_step gives it, and whether one is under way.
    std::vector<float> answer;
    double asked[4] = {}; // seconds, velocity x and z, facing: of the step under way
    Vector asked_from; // where the person was before it, in the matcher's metres
    int asked_mode = 0;
    bool under_way = false;
    int clip = -1;
    double time = 0;
    bool switched = false;
    Pose pose;
    // The frame being drawn: the head, and where the avatar's skeleton is, its size apart.
    Frame frame;
    Place skeleton;
    double size = 1;
    int turn = 0; // of this person among all, to spread the searches
};

// The guest has one controller: it is a person's while a call to it lasts.
struct Matcher
{
    static constexpr float character_strays = 0.05f;
    std::mutex guest;
    std::mutex queue_lock;
    std::condition_variable changed;
    std::deque<Person*> queue;
    std::thread thread;
    bool ends = false;

    template <class Function> void as(Person& person, Function function)
    {
        const std::lock_guard<std::mutex> held(guest);
        if (g_baked && person.baked != g_db.data.data())
        {
            person.controller = mm::Controller();
            person.controller.db = &g_db;
            person.controller.reset({}, 0, 0);
        }
        std::swap(g_ctl, person.controller);
        function();
        std::swap(g_ctl, person.controller);
        person.baked = g_baked ? g_db.data.data() : nullptr;
    }
    void ask(Person& person)
    {
        const std::lock_guard<std::mutex> held(queue_lock);
        if (!thread.joinable())
            thread = std::thread([this] { serve(); });
        person.under_way = true;
        queue.push_back(&person);
        changed.notify_all();
    }
    void wait_for(Person& person)
    {
        std::unique_lock<std::mutex> held(queue_lock);
        changed.wait(held, [&] { return !person.under_way; });
    }
    void serve()
    {
        std::unique_lock<std::mutex> held(queue_lock);
        while (true)
        {
            changed.wait(held, [&] { return ends || !queue.empty(); });
            if (queue.empty())
                return;
            Person* person = queue.front();
            held.unlock();
            as(*person, [person] { step(*person); });
            held.lock();
            queue.pop_front();
            person->under_way = false;
            changed.notify_all();
        }
    }
    // The person is the matcher's simulation: it goes where they go, as fast, and does not brake after them. Its
    // character, whose place is the clip's, is brought to within a few centimetres of them.
    static void step(Person& person)
    {
        g_ctl.sim_pos = {(float)person.asked_from.x, 0, (float)person.asked_from.z};
        g_ctl.sim_vel = {(float)person.asked[1], 0, (float)person.asked[2]};
        g_ctl.sim_acc = {};
        person.answer = mm_step(person.asked[0], person.asked[1], person.asked[2], person.asked[3], person.asked_mode, 0).value.reals;
        const mm::v3 off = g_ctl.char_pos - g_ctl.sim_pos;
        g_ctl.char_pos = g_ctl.sim_pos + off * std::min(1.0f, character_strays / std::max(mm::len(off), 1e-6f));
        person.answer[2] = g_ctl.char_pos.x;
        person.answer[3] = g_ctl.char_pos.z;
    }
    void end()
    {
        {
            const std::lock_guard<std::mutex> held(queue_lock);
            ends = true;
            changed.notify_all();
        }
        if (thread.joinable())
            thread.join();
        ends = false;
    }
};
inline Matcher matcher;

inline double matched_leg()
{
    const std::vector<float>& t = loaded.front().transforms;
    double sum = 0;
    for (const int joint : {walk_clips::LEFT_SHIN, walk_clips::LEFT_FOOT})
        sum += length({t[(size_t)joint * 12 + 9], t[(size_t)joint * 12 + 10], t[(size_t)joint * 12 + 11]});
    return sum;
}

// The first step, and the matcher's: which clip, at which time, and where that puts the clip in the world.
inline bool match(Person& person, const Frame& frame, double size)
{
    if (loaded.empty() || !g_baked)
        return false;
    const double leg = person.avatar.leg() * size, ratio = leg / matched_leg();
    person.walk.step(frame, leg);
    const Walk& walk = person.walk;
    const bool first = person.answer.empty() && !person.under_way;
    if (person.under_way)
        matcher.wait_for(person);
    if (first || frame.jumped)
        matcher.as(person, [&] {
            const mm::v3 at{(float)(walk.stand.x / ratio), 0, (float)(walk.stand.z / ratio)};
            if (first)
            {
                mm_reset(at.x, at.z, walk.yaw, 0);
                // Everybody searches ten times a second, and not all in the same frame.
                person.answer = mm_step(0.0125 * (person.turn % 8), 0, 0, walk.yaw, walk.crouched, 0).value.reals;
                return;
            }
            const mm::v3 moved = at - g_ctl.sim_pos;
            for (mm::Controller::Past& past : g_ctl.history)
                past.pos = past.pos + moved;
            g_ctl.sim_pos = g_ctl.char_pos = at;
            person.answer[2] = at.x;
            person.answer[3] = at.z;
        });
    const std::vector<float>& answer = person.answer;
    const int clip = (int)answer[0];
    const mm::Clip& playing = g_db.clips[(size_t)clip];
    person.switched = clip != person.clip || answer[8] > 0.5f;
    person.clip = clip;
    // mm::Controller::step's own way on from the answer: along the clip, and the clip's root with it.
    const double full = playing.len_s(), next = answer[1] + frame.seconds;
    const float now = (float)(playing.loop ? next : std::min(next, full));
    const mm::v3 gone = mm::to_local(mm::Database::root_at(playing, now), mm::Database::root_at(playing, answer[1]), mm::Database::yaw_at(playing, answer[1]));
    const mm::v3 there = mm::rotate_y({gone.x, 0, gone.z}, answer[4]);
    const double yaw = answer[4] + mm::wrap_angle(mm::Database::yaw_at(playing, now) - mm::Database::yaw_at(playing, answer[1]));
    person.time = playing.loop && now >= full ? now - full : now;
    const mm::v3 root = mm::Database::sample_root(playing, (float)person.time);
    Pose& pose = person.pose;
    pose.space = about_up(yaw - mm::Database::sample_yaw(playing, (float)person.time));
    pose.size = ratio;
    pose.switched = person.switched;
    pose.of_clip = true;
    pose.origin = (Vector{answer[2] + there.x, 0, answer[3] + there.z} - pose.space * Vector{root.x, 0, root.z}) * ratio;
    pose.origin.y = frame.floor;

    const Vector velocity = walk.stand_velocity;
    person.asked_from = (walk.stand - velocity * frame.seconds) * (1.0 / ratio);
    person.asked[0] = frame.seconds;
    person.asked[1] = velocity.x / ratio;
    person.asked[2] = velocity.z / ratio;
    person.asked[3] = walk.yaw;
    person.asked_mode = walk.crouched;
    matcher.ask(person);
    return true;
}

// The second: the clip's own pose.
inline void take_clip_pose(Person& person)
{
    const walk_clips::Clip& clip = loaded[(size_t)person.clip];
    float world[walk_clips::JOINTS * 12];
    walk_clips::pose_at(clip, (float)person.time, world);
    for (int joint = 0; joint < walk_clips::JOINTS; joint++)
    {
        const float* from = world + joint * 12;
        Place& to = person.pose.parts[joint];
        std::copy(from, from + 9, to.turn.m);
        to.at = {from[9], from[10], from[11]};
    }
    person.pose.ankle_height = clip.ankle_height;
    person.pose.toe_height = clip.toe_height;
}
} // namespace walking_legs
