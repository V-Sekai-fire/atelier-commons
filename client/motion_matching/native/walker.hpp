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

// Clips have 60 frames a second, and so has everything that is decided: which clip, which foot stands, which lets go.
// Drawn frames come at any rate and only show what is between two of these.
constexpr double tick_seconds = 1.0 / 60.0;
constexpr int ticks_most = 15; // in one drawn frame, after a stall
constexpr double velocity_settles = 0.083; // halved in

// What a drawn frame brings.
struct Seen
{
    Vector head; // the head bone's place
    double head_yaw = 0, floor = 0;
    Place skeleton; // where the avatar's is, its size apart
};
inline Seen between(const Seen& a, const Seen& b, double share)
{
    return {a.head * (1.0 - share) + b.head * share, wrapped(a.head_yaw + wrapped(b.head_yaw - a.head_yaw) * share), a.floor + (b.floor - a.floor) * share,
        {Fit::between(a.skeleton.turn, b.skeleton.turn, share), a.skeleton.at * (1.0 - share) + b.skeleton.at * share}};
}

struct Person
{
    mm::Controller controller;
    const float* baked = nullptr; // the database this controller was started on
    Avatar avatar;
    Walk walk;
    Fit fit;
    // The matcher's last answer, as mm_step gives it, and how long ago it was right; the next one, when one is under way.
    std::vector<float> answer, next_answer;
    double answer_age = 0, asked_age = 0;
    // The clip of a person far away, which the matcher did not choose, until it has taken it over from there.
    bool own_clip = false, hand_over = false;
    int own_clip_now = 0;
    double own_time = 0;
    int level = 0;
    double asked[4] = {}; // seconds, velocity x and z, facing: of the step under way
    Vector asked_from; // where the person was before it, in the matcher's metres
    int asked_mode = 0;
    // How far the person was put elsewhere since the last step was asked for, and before that; in the matcher's metres.
    Vector moved, asked_moved;
    bool under_way = false;
    int clip = -1;
    double time = 0;
    bool switched = false;
    double matcher_size = 1; // the person's metres to a metre of the clips
    Pose pose;
    // The step that is under way, and where the avatar's skeleton is then, its size apart.
    Frame frame;
    Place skeleton;
    bool pending = false; // it is matched and not yet fitted
    Seen seen; // the last drawn frame
    bool seen_any = false, waits = false;
    double since_tick = 0, drawn_seconds = 0;
    Vector seen_speed; // of the head between the last two drawn frames
    Vector velocity, tick_head;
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
    // The answer, if it has come. A frame does not wait for one: the last is played on.
    bool take_answer(Person& person)
    {
        const std::lock_guard<std::mutex> held(queue_lock);
        if (person.under_way || person.next_answer.empty())
            return false;
        person.answer.swap(person.next_answer);
        person.next_answer.clear();
        person.answer_age = person.asked_age;
        person.answer[2] += (float)person.moved.x;
        person.answer[3] += (float)person.moved.z;
        if (person.hand_over)
            person.own_clip = person.hand_over = false;
        return true;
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
        const mm::v3 moved{(float)person.asked_moved.x, 0, (float)person.asked_moved.z};
        g_ctl.char_pos = g_ctl.char_pos + moved;
        for (mm::Controller::Past& past : g_ctl.history)
            past.pos = past.pos + moved;
        if (person.hand_over)
        {
            g_ctl.clip = person.own_clip_now;
            g_ctl.time = (float)person.own_time;
            g_ctl.char_pos = {(float)person.asked_from.x, 0, (float)person.asked_from.z};
            g_ctl.char_yaw = (float)person.asked[3];
            g_ctl.history.clear();
            g_ctl.since_search = 1e9f;
        }
        g_ctl.sim_pos = {(float)person.asked_from.x, 0, (float)person.asked_from.z};
        g_ctl.sim_vel = {(float)person.asked[1], 0, (float)person.asked[2]};
        g_ctl.sim_acc = {};
        person.next_answer = mm_step(person.asked[0], person.asked[1], person.asked[2], person.asked[3], person.asked_mode, 0).value.reals;
        const mm::v3 off = g_ctl.char_pos - g_ctl.sim_pos;
        g_ctl.char_pos = g_ctl.sim_pos + off * std::min(1.0f, character_strays / std::max(mm::len(off), 1e-6f));
        person.next_answer[2] = g_ctl.char_pos.x;
        person.next_answer[3] = g_ctl.char_pos.z;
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

// How much is done for a person, by how near they are.
enum Level { NEAR, MIDDLE, FAR };
constexpr double middle_asks_after = 0.4; // seconds; near it is every frame, of which every tenth of a second is a search

// The pose of a clip that is at the same place in its stride.
inline double time_in_phase(const mm::Clip& clip, double phase)
{
    double best = 9, time = 0;
    for (int frame = 0; frame < clip.frames - clip.fps; frame++)
    {
        const double gap = std::fabs(std::remainder(clip.phase[(size_t)frame] - phase, 1.0));
        if (gap < best - 0.01)
        {
            best = gap;
            time = frame / (double)clip.fps;
        }
    }
    return time;
}

// Far away nobody is searched for: one walk, one run for all, at the person's own speed, and in the stride they were in.
inline void play_far(Person& person, double seconds)
{
    static const mm::Database* of = nullptr;
    static int walk = 0, run = 0;
    if (of != &g_db || walk >= (int)g_db.clips.size() || g_db.clips[(size_t)walk].name != "walk")
    {
        of = &g_db;
        for (int index = 0; index < (int)g_db.clips.size(); index++)
        {
            if (g_db.clips[(size_t)index].name == "walk")
                walk = index;
            if (g_db.clips[(size_t)index].name == "jog")
                run = index;
        }
    }
    const double speed = flat_length(person.walk.stand_velocity) / person.matcher_size;
    const int wanted = speed > (person.own_clip_now == run ? 1.7 : 2.0) ? run : walk;
    if (!person.own_clip || person.own_clip_now != wanted)
    {
        const mm::Clip& now = g_db.clips[(size_t)person.clip];
        const int frame = std::clamp((int)std::lround(person.time * now.fps), 0, now.frames - 1);
        person.own_clip = true;
        if (person.clip != wanted)
            person.time = time_in_phase(g_db.clips[(size_t)wanted], now.phase[(size_t)frame]);
        person.own_clip_now = wanted;
    }
    const mm::Clip& clip = g_db.clips[(size_t)wanted];
    person.time += seconds * std::clamp(speed / (wanted == run ? 2.4 : 1.08), 0.0, 1.6);
    if (person.time >= clip.len_s() - 0.1)
        person.time = time_in_phase(clip, clip.phase[(size_t)(clip.frames - 4)]);
    person.own_time = person.time;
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
    person.matcher_size = ratio;
    if (first || frame.jumped)
    {
        matcher.wait_for(person);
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
            std::vector<float>& answer = person.next_answer.empty() ? person.answer : person.next_answer;
            answer[2] = at.x;
            answer[3] = at.z;
        });
    }
    if (person.waits)
        matcher.wait_for(person);
    const bool came = matcher.take_answer(person);
    person.answer_age += frame.seconds;
    person.asked_age += frame.seconds;

    Pose& pose = person.pose;
    const mm::v3 here{(float)(walk.stand.x / ratio), 0, (float)(walk.stand.z / ratio)};
    const int clip_before = person.clip;
    mm::v3 at = here;
    double yaw = walk.yaw;
    if (person.level == FAR && person.clip >= 0)
    {
        play_far(person, frame.seconds);
        person.clip = person.own_clip_now;
    }
    else if (!person.own_clip)
    {
        const std::vector<float>& answer = person.answer;
        person.clip = (int)answer[0];
        const mm::Clip& playing = g_db.clips[(size_t)person.clip];
        // mm::Controller::step's own way on from the answer: along the clip, and the clip's root with it.
        const double full = playing.len_s(), next = answer[1] + person.answer_age;
        const float now = (float)(playing.loop ? next : std::min(next, full));
        const mm::v3 gone = mm::to_local(mm::Database::root_at(playing, now), mm::Database::root_at(playing, answer[1]), mm::Database::yaw_at(playing, answer[1]));
        at = mm::v3{answer[2], 0, answer[3]} + mm::rotate_y({gone.x, 0, gone.z}, answer[4]);
        yaw = answer[4] + mm::wrap_angle(mm::Database::yaw_at(playing, now) - mm::Database::yaw_at(playing, answer[1]));
        const mm::v3 off = at - here;
        at = here + off * std::min(1.0f, Matcher::character_strays / std::max(mm::len(off), 1e-6f));
        person.time = playing.loop && now >= full ? std::fmod(now, full) : now;
    }
    else
        play_far(person, frame.seconds); // until the matcher has taken it up
    const mm::Clip& playing = g_db.clips[(size_t)person.clip];
    person.switched = person.clip != clip_before || (came && !person.own_clip && person.answer[8] > 0.5f);
    const mm::v3 root = mm::Database::sample_root(playing, (float)person.time);
    pose.space = about_up(yaw - mm::Database::sample_yaw(playing, (float)person.time));
    pose.size = ratio;
    pose.switched = person.switched;
    pose.of_clip = true;
    pose.origin = (Vector{at.x, 0, at.z} - pose.space * Vector{root.x, 0, root.z}) * ratio;
    pose.origin.y = frame.floor;

    if (person.level == FAR)
        return true;
    if (person.under_way || (person.level == MIDDLE && person.asked_age < middle_asks_after && !person.own_clip))
        return true;
    const Vector velocity = walk.stand_velocity;
    person.hand_over = person.own_clip;
    person.asked[0] = person.hand_over ? 1e-4 : person.asked_age;
    person.asked_age = 0;
    person.asked_from = (walk.stand - velocity * person.asked[0]) * (1.0 / ratio);
    person.asked[1] = velocity.x / ratio;
    person.asked[2] = velocity.z / ratio;
    person.asked[3] = walk.yaw;
    person.asked_mode = walk.crouched;
    person.asked_moved = person.moved;
    person.moved = {};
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

inline void fit_pending(Person& person)
{
    if (person.pending)
        person.fit.step(person.avatar, person.pose, person.frame, person.skeleton, person.size, person.walk);
    person.pending = false;
}

// A drawn frame: does the steps that are due by now, but for the third of the last one, which may get another pose first.
// Each step is for where the body will be at the next, so that what is drawn between two is not behind the head.
// shifted: how far the body was put elsewhere since the last drawn frame, by a correction and not by the person.
inline bool advance(Person& person, const Seen& now, double seconds, bool jumped, double standing_height, Vector shifted = {})
{
    if (person.seen_any && !jumped && length(shifted) > 0)
    {
        const Vector along{shifted.x, 0, shifted.z};
        person.seen.head = person.seen.head + shifted;
        person.seen.skeleton.at = person.seen.skeleton.at + shifted;
        person.tick_head = person.tick_head + along;
        person.walk.stand = person.walk.stand + along;
        person.fit.move(along);
        const Vector for_matcher = along * (1.0 / person.matcher_size);
        person.moved = person.moved + for_matcher;
        if (!person.answer.empty())
        {
            person.answer[2] += (float)for_matcher.x;
            person.answer[3] += (float)for_matcher.z;
        }
    }
    const bool fresh = !person.seen_any || jumped;
    const double had = fresh ? 0.0 : person.since_tick, due = fresh ? 0.0 : had + seconds;
    const int count = fresh ? 1 : (int)std::floor(due / tick_seconds + 1e-9), from = std::max(1, count - ticks_most + 1);
    const Vector speed = fresh || seconds <= 0 ? Vector{} : (now.head - person.seen.head) * (1.0 / seconds);
    const Vector bends = fresh || seconds <= 0 || person.drawn_seconds <= 0 ? Vector{} : (speed - person.seen_speed) * (seconds * seconds / (seconds + person.drawn_seconds));
    bool switched = false;
    for (int tick = from; tick <= count; tick++)
    {
        if (person.pending)
        {
            take_clip_pose(person);
            fit_pending(person);
        }
        const double share = fresh || seconds <= 0 ? 1.0 : (tick * tick_seconds - had) / seconds;
        Seen at = share >= 1.0 ? now : between(person.seen, now, share);
        // A head goes in curves: on the straight line between two frames it is a millimetre off, and the fewer the frames the more.
        const Vector curve = bends * (share * (share - 1.0));
        at.head = at.head + curve;
        at.skeleton.at = at.skeleton.at + curve;
        const double gap = tick == from ? from * tick_seconds : tick_seconds;
        const Vector moved{at.head.x - person.tick_head.x, 0, at.head.z - person.tick_head.z};
        if (!fresh)
            person.velocity = person.velocity + (moved * (1.0 / gap) - person.velocity) * (1.0 - left_after(gap, velocity_settles));
        person.tick_head = at.head;
        const Vector next = person.velocity * tick_seconds;
        person.frame = {tick_seconds, at.head + next, at.head_yaw, person.velocity, at.floor, jumped, standing_height};
        person.skeleton = {at.skeleton.turn, at.skeleton.at + next};
        if (!match(person, person.frame, person.size))
            return false;
        switched = switched || person.switched;
        person.pending = true;
    }
    person.switched = switched;
    person.since_tick = fresh ? 0.0 : due - count * tick_seconds;
    person.seen_speed = speed;
    person.seen = now;
    person.seen_any = true;
    person.drawn_seconds = seconds;
    return true;
}
} // namespace walking_legs
