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
// The world ticks 32 times a second; a step of the legs is at every tick and halfway between two. So whoever draws a
// person, and at whatever rate, takes the steps of them at the same moments.
constexpr double tick_seconds = 1.0 / 64.0;
constexpr int ticks_most = 15; // in one drawn frame, after a stall
constexpr double hands_follow = 0.03; // halved in
constexpr double runs_from = 2.0; // legs a second
constexpr double beside_thigh = 0.12; // of a leg, a wrist from the middle of the thigh
constexpr double arm_straightens = 0.97; // of an arm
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

// The hands of the clip, for a person whose own nobody tracks: where a wrist is from its shoulder, of an arm's length,
// and the way the fingers and the thumb point; as the body faces, +Z ahead and +X to its left.
struct Hands
{
    Vector reach[2], fingers[2], thumb[2];
    bool swing = false; // the person walks: standing, they are not the clip's
};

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
    bool asked_search = false, asked_anew = false;
    bool anew = false; // they stood still, and nothing of how they stood is to tell in which way they go on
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
    double moment = 0; // of the last drawn frame, in seconds of the world
    int64_t step = 0; // the last step's, of all since the world's moment 0
    int64_t searched = 0; // the last tenth of a second that was searched for
    Vector seen_speed; // of the head between the last two drawn frames
    Vector velocity, tick_head;
    Hands hands_before, hands;
    double size = 1;
    int turn = 0; // of this person among all, to spread the searches
};

// Where everybody starts from.
inline int standing_clip()
{
    for (size_t index = 0; index < g_db.clips.size(); index++)
        if (g_db.clips[index].name == "idle")
            return (int)index;
    return 0;
}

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
        if (person.asked_anew)
            mm_reset(person.asked_from.x, person.asked_from.z, person.asked[3], standing_clip());
        // The tenths of a second in which there is a search are the world's, and not counted from the first step.
        g_ctl.since_search = person.asked_search ? 1e9f : -1.0f;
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
constexpr int steps_to_search = 6, middle_steps_to_search = 24; // near every step asks, and so many apart are searches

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
    const bool stood = !person.walk.moving && !person.walk.turning;
    person.walk.step(frame, leg);
    if (stood && (person.walk.moving || person.walk.turning))
        person.anew = true;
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
                mm_reset(at.x, at.z, walk.yaw, standing_clip());
                person.answer = mm_step(1e-4, 0, 0, walk.yaw, walk.crouched, 0).value.reals;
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
    // Not everybody searches in the same step.
    const int64_t search = (person.step + person.turn) / (person.level == MIDDLE ? middle_steps_to_search : steps_to_search);
    if (person.under_way || (person.level == MIDDLE && search == person.searched && !person.own_clip && !person.anew))
        return true;
    person.asked_anew = person.anew && !person.own_clip;
    person.asked_search = search != person.searched || person.anew;
    person.searched = search;
    person.anew = false;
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

// The hands go after the clip's in a twentieth of a second, so that they do not jump where another clip begins.
inline void step_hands(Person& person)
{
    const walk_clips::Clip& clip = loaded[(size_t)person.clip];
    float world[walk_clips::JOINTS * 12], arms[18];
    walk_clips::pose_at(clip, (float)person.time, world);
    walk_clips::arms_at(clip, (float)person.time, arms);
    const Place hips = [&] {
        Place place;
        std::copy(world, world + 9, place.turn.m);
        place.at = {world[9], world[10], world[11]};
        return place;
    }();
    const Turn to_body = about_up(person.walk.yaw).transposed() * person.pose.space;
    Hands& hands = person.hands;
    person.hands_before = hands;
    const bool fresh = !hands.swing;
    hands.swing = person.walk.moving && person.level != FAR && person.avatar.arm[0] > 0 && person.avatar.arm[1] > 0;
    const double old = fresh ? 0.0 : left_after(tick_seconds, hands_follow);
    // Who was recorded walking also scratched their head. In a walk a hand hangs; a run and a crouch have it higher.
    const double leg = person.avatar.leg() * person.size;
    const double free = person.walk.crouched ? 1.0 : eased((flat_length(person.walk.stand_velocity) / leg - runs_from) / 0.8);
    const auto hang = [&](Vector way, double highest) {
        way.y = std::min(way.y, highest + (1.0 - highest) * free);
        return way;
    };
    for (int side = 0; side < 2; side++)
    {
        const float *arm = arms + side * 9, *hand = world + (walk_clips::LEFT_HAND + side) * 12 + 9;
        const Vector shoulder = hips.turn * Vector{arm[0], arm[1], arm[2]} + hips.at;
        const Vector reach = hang(to_body * (Vector{hand[0], hand[1], hand[2]} - shoulder) * (1.0 / std::max((double)clip.arm_length, 0.01)), -0.75);
        hands.reach[side] = hands.reach[side] * old + reach * (1.0 - old);
        hands.fingers[side] = hands.fingers[side] * old + hang(to_body * (hips.turn * Vector{arm[3], arm[4], arm[5]}), -0.6) * (1.0 - old);
        hands.thumb[side] = hands.thumb[side] * old + to_body * (hips.turn * Vector{arm[6], arm[7], arm[8]}) * (1.0 - old);
    }
    if (fresh)
        person.hands_before = hands;
}

// A wrist and its turn in the drawn frame, about the floor under the head as the person faces, -Z ahead: a hand that
// hangs has its -Z down and its +Y, the thumb, ahead. False when they stand, or are far away.
inline bool hand_shown(const Person& person, int side, double share, Place& out)
{
    const Hands &a = person.hands_before, &b = person.hands;
    const Avatar& avatar = person.avatar;
    if (!b.swing)
        return false;
    const auto mixed = [&](const Vector* from, const Vector* to) { return from[side] * (1.0 - share) + to[side] * share; };
    const int above = avatar.bones[UPPER_CHEST].there ? UPPER_CHEST : avatar.bones[CHEST].there ? CHEST : SPINE;
    const Place& chest = person.fit.world_shown[above];
    const Vector shoulder = chest.turn * (avatar.shoulder[side] - avatar.bones[above].place.at) * person.size + chest.at;
    const Turn back = about_up(person.seen.head_yaw).transposed();
    const Vector root{person.seen.head.x, person.seen.floor, person.seen.head.z};
    const Vector from = back * (shoulder - root);
    Vector reach = mixed(a.reach, b.reach) * (avatar.arm[side] * person.size);
    // Beside the hips and the thigh, however wide they are.
    const double outward = side == 0 ? 1.0 : -1.0, least = (std::fabs(avatar.bones[LEFT_LEG + 4 * side].place.at.x) + beside_thigh * avatar.leg()) * person.size;
    if ((from + reach).x * outward < least)
        reach.x = least * outward - from.x;
    const double most = arm_straightens * avatar.arm[side] * person.size;
    reach = reach * std::min(1.0, most / std::max(length(reach), 1e-9));
    const Vector at = from + reach, z = unit(mixed(a.fingers, b.fingers), {0, -1, 0}) * -1.0;
    Vector y = mixed(a.thumb, b.thumb);
    y = unit(y - z * dot(y, z), {0, 0, 1});
    const Turn about{{-1, 0, 0, 0, 1, 0, 0, 0, -1}};
    out = {about * columns(cross(y, z), y, z), about * at};
    return true;
}

inline void fit_pending(Person& person)
{
    if (person.pending)
    {
        person.fit.step(person.avatar, person.pose, person.frame, person.skeleton, person.size, person.walk);
        step_hands(person);
    }
    person.pending = false;
}

// A drawn frame: does the steps that are due by now, but for the third of the last one, which may get another pose first.
// Each step is for where the body will be at the next, so that what is drawn between two is not behind the head.
// moment: the world's, in seconds; who does not know it leaves it out, and the frames are counted instead.
// shifted: how far the body was put elsewhere since the last drawn frame, by a correction and not by the person.
inline bool advance(Person& person, const Seen& now, double seconds, bool jumped, double standing_height, Vector shifted = {}, double moment = -1)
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
    if (moment < 0)
        moment = person.seen_any ? person.moment + seconds : seconds;
    const double gone = moment - person.moment;
    // Another island has another clock: from there on it counts, and what passed is what was drawn.
    if (!fresh && (gone < -ticks_most * tick_seconds || gone > std::max(4.0 * seconds, ticks_most * tick_seconds)))
    {
        person.moment = moment - seconds;
        person.step = (int64_t)std::floor(person.moment / tick_seconds + 1e-6);
    }
    else if (!fresh)
        seconds = std::max(gone, 0.0);
    // Counted from the last drawn frame. One step of somebody new is at the last moment there was one.
    const int64_t newest = (int64_t)std::floor(moment / tick_seconds + 1e-6);
    const double had = fresh ? 0.0 : person.moment / tick_seconds - (double)person.step;
    const int count = fresh ? 1 : (int)std::max<int64_t>(newest - person.step, 0), from = std::max(1, count - ticks_most + 1);
    const int64_t before = fresh ? newest - 1 : person.step;
    if (fresh)
        person.searched = (newest + person.turn) / steps_to_search;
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
        const double share = fresh || seconds <= 0 ? 1.0 : std::clamp((tick - had) * tick_seconds / seconds, 0.0, 1.0);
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
        person.step = before + tick;
        person.fit.step_now = person.step;
        person.frame = {tick_seconds, at.head + next, at.head_yaw, person.velocity, at.floor, jumped, standing_height};
        person.skeleton = {at.skeleton.turn, at.skeleton.at + next};
        if (!match(person, person.frame, person.size))
            return false;
        switched = switched || person.switched;
        person.pending = true;
    }
    person.switched = switched;
    if (fresh || moment > person.moment)
        person.moment = moment;
    person.since_tick = std::clamp(person.moment - (double)person.step * tick_seconds, 0.0, tick_seconds);
    person.seen_speed = speed;
    person.seen = now;
    person.seen_any = true;
    person.drawn_seconds = seconds;
    return true;
}
} // namespace walking_legs
