// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Which foot stands and which lets go must not depend on who draws the person, and how often: the same scripted one, at
// 72, 90 and 144 uneven frames a second and seen from different moments on, plants and lifts the same feet at the same
// steps of the world. Somebody whose steps lie off the world's is to be caught. No engine is needed.
//   legs_rate_test walk.clips [--per-frame]     --per-frame moves the steps to the drawn frames, as they once were, and
//                                               is to end in FAIL
// The avatar is a plain one of 1.6 m with straight legs. PASS or FAIL.
#include "api.hpp"
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#define main() declared_by_the_guest(); void register_guest()
#include "guest/mm/main.cpp"
#undef main
#include "walker.hpp"

namespace
{
using namespace walking_legs;

// tests/motion_matching/scripted_person.gd: name, seconds, speed ahead and to the right, turn, height at its end.
struct Part
{
    const char* name;
    double seconds, ahead, right, turn, height;
};
const Part parts[] = {{"stand", 1.5, 0, 0, 0, 1}, {"walk", 4, 1.3, 0, 0, 1}, {"stop", 1.5, 0, 0, 0, 1}, {"small_side_step", 0.9, 0, 0.6, 0, 1}, {"stop_1", 1.5, 0, 0, 0, 1},
    {"side_step", 3, 0, 0.7, 0, 1}, {"stop_2", 1.5, 0, 0, 0, 1}, {"walk_back", 3, -0.8, 0, 0, 1}, {"stop_3", 1.5, 0, 0, 0, 1}, {"turn_on_the_spot", 2.5, 0, 0, pi, 1},
    {"stand_2", 1.5, 0, 0, 0, 1}, {"walk_a_curve", 4, 1.2, 0, -pi / 2, 1}, {"stop_4", 1, 0, 0, 0, 1}, {"crouch", 2, 0, 0, 0, 0.66}, {"crouch_walk", 3, 0.7, 0, 0, 0.66},
    {"stand_up", 2, 0, 0, 0, 1}, {"jog", 3, 2.6, 0, 0, 1}, {"stop_5", 1.5, 0, 0, 0, 1}};
constexpr double sample = 1.0 / 240.0, head_height = 1.5;
struct Head
{
    Vector at;
    double turn;
    int part;
};
std::vector<Head> path(double pace = 1)
{
    std::vector<Head> heads;
    Vector place;
    double ahead = 0, right = 0, turn = 0, height = 1, stride = 0;
    int number = 0;
    for (const Part& part : parts)
    {
        const int count = (int)std::lround(part.seconds / sample);
        const double turned = turn, from_height = height;
        for (int index = 0; index < count; index++)
        {
            const double along = (double)index / count, off = std::hypot(part.ahead - ahead, part.right - right);
            const double step = std::min(off, 2.6 / 0.45 * sample * std::max(0.5, off)), share = off > 0 ? step / off : 0;
            ahead += (part.ahead - ahead) * share;
            right += (part.right - right) * share;
            turn = turned + part.turn * eased(along);
            height = from_height + (part.height - from_height) * eased(along / 0.8);
            // The person faces -Z when their turn is 0, and the legs' yaw is from +Z.
            place = place + about_up(turn) * Vector{right, 0, -ahead} * (sample * pace);
            const double speed = std::hypot(ahead, right) * pace;
            stride += speed * sample / 0.7;
            heads.push_back({{place.x, head_height * height - std::min(speed, 1.4) * 0.012 * (1 - std::cos(stride * 2 * pi)), place.z}, turn, number});
        }
        number++;
    }
    return heads;
}

void bone(Avatar& avatar, int index, Vector at, int above)
{
    avatar.bones[index] = {true, {Turn(), at}, above, {Turn(), {}}};
}
Avatar plain_avatar()
{
    Avatar avatar;
    bone(avatar, HIPS, {0, 0.97, 0}, -1);
    bone(avatar, SPINE, {0, 1.05, 0}, HIPS);
    bone(avatar, CHEST, {0, 1.15, 0}, SPINE);
    bone(avatar, UPPER_CHEST, {0, 1.25, 0}, CHEST);
    bone(avatar, NECK, {0, 1.40, 0}, UPPER_CHEST);
    for (int side = 0; side < 2; side++)
    {
        const double x = side == 0 ? 0.08 : -0.08;
        bone(avatar, LEFT_LEG + 4 * side, {x, 0.90, 0}, HIPS);
        bone(avatar, LEFT_SHIN + 4 * side, {x, 0.49, 0.005}, LEFT_LEG + 4 * side);
        bone(avatar, LEFT_FOOT + 4 * side, {x, 0.07, -0.02}, LEFT_SHIN + 4 * side);
        bone(avatar, LEFT_TOE + 4 * side, {x, 0.02, 0.10}, LEFT_FOOT + 4 * side);
        avatar.ankle_over_sole[side] = 0.07;
        avatar.heel_back[side] = 0.07;
        avatar.tip_ahead[side] = 0.08;
        avatar.shoulder[side] = {side == 0 ? 0.16 : -0.16, 1.32, 0};
        avatar.arm[side] = 0.5;
    }
    return avatar;
}

const char* part_at(const std::vector<Head>& heads, int64_t step)
{
    return parts[heads[std::min((size_t)((double)step * tick_seconds / sample), heads.size() - 1)].part].name;
}
// How far something drawn is off the way it had in the step before, m.
struct Off
{
    double hand = 0, foot = 0, pelvis = 0; // the farther hand; a foot in the air
};

struct Run
{
    std::vector<Fit::Told> events;
    double plain_seconds = 0;
    std::vector<Off> offs; // step by step, in even frames
    std::vector<bool> switches;
    long steps = 0, glides = 0, both_up = 0;
    // The hands that nobody tracks: how far they swing against the feet, m x m over the walk; their fastest, and how high the fingers point.
    double hands_with_feet = 0, hand_most = 0, hand_most_at = 0, fingers_up = -1, hands_apart_least = 9, hands_high = -9;
    long hand_changes = 0;
    double ankle_most_at = 0, slide = 0, slide_at = 0, sunk = 0, sunk_at = 0, off = 0, ankle_most = 0;
};

// A correction puts the person 3 m aside within 0.3 s of their walk, and the legs are told of it or not.
enum Moved { NOT_MOVED, MOVED, MOVED_UNTOLD };

Run run(const std::vector<Head>& heads, double rate, bool per_frame, double start = 0, double off_grid = 0, Moved moved = NOT_MOVED)
{
    static const double uneven[] = {1.0, 0.6, 1.4, 1.0, 0.8, 1.9, 0.3, 1.0};
    Person person;
    person.avatar = plain_avatar();
    person.waits = true;
    Run out;
    person.fit.told = &out.events;
    const bool even = rate == 1.0 / tick_seconds;
    Vector places[5], went[5]; // the hands about the floor under the head, the feet, the pelvis
    int known_for = 0;
    bool switched = false;
    Vector ankle[2], touch[2][3], low_before[2];
    bool touch_known[2][3] = {}, swung = false;
    Vector hand_before[2];
    double now = start, seconds = 0, put_before = 0;
    for (int index = 0; now < (double)(heads.size() - 2) * sample; index++, seconds = (even ? 1.0 : uneven[index % 8]) / rate, now += seconds)
    {
        const size_t at = std::min((size_t)(now / sample), heads.size() - 2);
        const double share = now / sample - (double)at;
        const Head &a = heads[at], &b = heads[at + 1];
        Seen seen;
        seen.head = a.at * (1 - share) + b.at * share;
        seen.head_yaw = wrapped(a.turn + (b.turn - a.turn) * share + pi);
        seen.skeleton = {about_up(seen.head_yaw), seen.head - Vector{0, head_height, 0}};
        const double put = moved == NOT_MOVED ? 0.0 : 3.0 * std::clamp((now - 3.5) / 0.3, 0.0, 1.0);
        const Vector shifted{put - put_before, 0, 0};
        put_before = put;
        seen.head.x += put;
        seen.skeleton.at.x += put;
        const double moment = per_frame ? index * tick_seconds : now + off_grid * tick_seconds;
        if (!advance(person, seen, per_frame && index > 0 ? tick_seconds : seconds, false, person.avatar.bones[NECK].place.at.y, moved == MOVED ? shifted : Vector(), moment))
            std::exit(1);
        if (person.pending)
        {
            take_clip_pose(person);
            fit_pending(person);
        }
        person.fit.show(person.avatar, seen.skeleton, person.size, 0, seconds, person.since_tick / tick_seconds);
        out.steps++;
        const Foot* feet = person.fit.shown;
        const std::string part = parts[a.part].name;
        out.both_up += !feet[0].planted && !feet[1].planted && (part.rfind("st", 0) == 0) && part != "stop_5";
        Place hands[2];
        const bool swing = hand_shown(person, 0, hands[0]) && hand_shown(person, 1, hands[1]);
        if (even)
        {
            const Vector at[5] = {hands[0].at, hands[1].at, feet[0].ankle, feet[1].ankle, person.fit.world_shown[HIPS].at};
            double off[5];
            for (int k = 0; k < 5; k++)
            {
                const Vector gone = at[k] - places[k];
                off[k] = known_for > 1 ? length(gone - went[k]) : 0;
                went[k] = gone;
                places[k] = at[k];
            }
            known_for++;
            out.offs.push_back({std::max(off[0], off[1]), std::max(feet[0].planted ? 0 : off[2], feet[1].planted ? 0 : off[3]), off[4]});
            out.switches.push_back(switched); // what is drawn is a step behind
            switched = person.pose.switched && person.walk.moving;
        }
        out.hand_changes += swing != swung;
        if (swing)
        {
            const Vector ahead = about_up(seen.head_yaw) * Vector{0, 0, 1};
            if (part == "walk")
                out.hands_with_feet += (hands[1].at.z - hands[0].at.z) * dot(feet[0].ankle - feet[1].ankle, ahead) * seconds;
            for (int side = 0; side < 2; side++)
            {
                const double speed = length(hands[side].at - hand_before[side]) / std::max(seconds, 1e-9);
                if (swung && speed > out.hand_most)
                {
                    out.hand_most = speed;
                    out.hand_most_at = now;
                }
                if (part.rfind("walk", 0) == 0)
                    out.fingers_up = std::max(out.fingers_up, -hands[side].turn.m[5]);
                if (part.rfind("walk", 0) == 0)
                    out.hands_high = std::max(out.hands_high, hands[side].at.y - seen.head.y);
                out.hands_apart_least = std::min(out.hands_apart_least, std::fabs(hands[side].at.x));
                hand_before[side] = hands[side].at;
            }
        }
        swung = swing;
        for (int side = 0; side < 2; side++)
        {
            if (index > 0)
            {
                const double speed = length(feet[side].ankle - ankle[side]) / std::max(seconds, 1e-9);
                if (speed > out.ankle_most)
                    out.ankle_most_at = now;
                out.ankle_most = std::max(out.ankle_most, speed);
            }
            ankle[side] = feet[side].ankle;
            // The sole as the bones have it, and not as the legs wanted it.
            const Place* bones = person.fit.world_shown;
            const Vector points[3] = {{0, -0.07, -0.07}, {0, -0.02, 0}, {0, -0.02, 0.08}};
            double low = 1e9;
            int lower = 0;
            Vector lowest_at;
            for (int k = 0; k < 3; k++)
            {
                const Place& of = bones[(k < 1 ? LEFT_FOOT : LEFT_TOE) + 4 * side];
                const Vector point = of.turn * points[k] + of.at;
                if (point.y < low - 1e-6)
                {
                    low = point.y;
                    lower = k;
                    lowest_at = point;
                }
            }
            if (-low > out.sunk)
            {
                out.sunk = -low;
                out.sunk_at = now;
            }
            out.glides += !feet[side].planted && index > 0 && low < 0.004 && flat_length(lowest_at - low_before[side]) > 0.25 * seconds;
            low_before[side] = lowest_at;
            if (!feet[side].planted)
                touch_known[side][0] = touch_known[side][1] = touch_known[side][2] = false;
            else
            {
                out.off = std::max(out.off, low);
                if (!touch_known[side][lower])
                    touch[side][lower] = lowest_at;
                touch_known[side][lower] = true;
                const double slid = flat_length(lowest_at - touch[side][lower]);
                if (slid > out.slide)
                {
                    out.slide = slid;
                    out.slide_at = now;
                }
            }
        }
    }
    out.plain_seconds = person.fit.plain_seconds;
    matcher.wait_for(person);
    // Somebody who comes into view comes down on both feet at once, at whatever moment that is.
    std::erase_if(out.events, [](const Fit::Told& event) { return (double)event.step * tick_seconds < parts[0].seconds - 0.05; });
    for (const Fit::Told& event : out.events)
        if (std::getenv("LEGS_SAY"))
            std::printf("    %3.0f  %7.3f %s %s %s\n", rate, (double)event.step * tick_seconds, event.side == 0 ? "left " : "right", event.plants ? "stands" : "goes  ", part_at(heads, event.step));
    return out;
}
} // namespace

int main(int count, char** words)
{
    if (count < 2)
        return 2;
    std::ifstream file(words[1], std::ios::binary);
    const std::vector<char> bytes((std::istreambuf_iterator<char>(file)), {});
    loaded = walk_clips::read((const uint8_t*)bytes.data(), bytes.size());
    if (loaded.empty())
        return 2;
    std::string names;
    for (const char* name : walk_clips::joint_names)
        names += std::string(name) + "\n";
    const std::vector<int32_t> parents(walk_clips::joint_parents, walk_clips::joint_parents + walk_clips::JOINTS);
    for (const walk_clips::Clip& clip : loaded)
        mm_add_clip(String(clip.name), String(names), PackedArray<int32_t>(parents), PackedArray<float>(clip.transforms), clip.rate, clip.loop);
    // avatar_legs.gd WEIGHTS
    g_db.settings.w_bone_pos = g_db.settings.w_bone_vel = 2.0f;
    g_db.settings.switch_margin = 0.5f;
    mm_bake();
    const bool per_frame = count > 2 && std::strcmp(words[2], "--per-frame") == 0;
    const std::vector<Head> heads = path();
    std::vector<Run> runs;
    bool good = true;
    struct Case
    {
        double rate, start, off_grid;
    };
    for (const Case& of : {Case{144, 0, 0}, {144, 1.0 / 144, 0}, {90, 1.0 / 90, 0}, {72, 1.0 / 72, 0}, {72, 0.31, 0}, {90, 0.7, 0}, {144, 1.2, 0}, {90, 0, 0.4}})
    {
        const double rate = of.rate;
        runs.push_back(run(heads, rate, per_frame, of.start, of.off_grid));
        const Run &first = runs.front(), &now = runs.back();
        size_t same = 0;
        int64_t apart = 0;
        while (same < std::min(first.events.size(), now.events.size()) && first.events[same].side == now.events[same].side && first.events[same].plants == now.events[same].plants &&
               std::llabs(first.events[same].step - now.events[same].step) <= 1)
        {
            apart = std::max(apart, (int64_t)std::llabs(first.events[same].step - now.events[same].step));
            same++;
        }
        const bool all = same == first.events.size() && same == now.events.size();
        const double up = 100.0 * (double)now.both_up / (double)now.steps;
        std::printf("%3.0f a second, from %.3f s, steps %.1f off the world's: %zu plants and lifts, %zu as the first (%ld steps apart at most)%s; both feet up while standing or stopping in %.2f of 100 frames; an ankle at most %.1f m/s (%.3f s)\n",
            rate, of.start, of.off_grid, now.events.size(), same, (long)apart, same == first.events.size() && same == now.events.size() ? "" : ", then others", up, now.ankle_most, now.ankle_most_at);
        if (same < first.events.size() && same < now.events.size())
            std::printf("    the first other one at %.3f s, in %s\n", (double)now.events[same].step * tick_seconds, part_at(heads, now.events[same].step));
        const bool stands = now.slide < 0.005 && now.off < 0.01 && now.sunk < 0.01;
        std::printf("    a planted sole slides %.1f mm at most (%.3f s) and is %.1f mm over the floor, one in the air goes along it in %.1f of 100 frames; any sole is %.1f mm under it (%.3f s)\n", 1e3 * now.slide, now.slide_at,
            1e3 * now.off, 50.0 * (double)now.glides / (double)now.steps, 1e3 * now.sunk, now.sunk_at);
        std::printf("    hands %+.4f with the feet, at most %.1f m/s (%.3f s), at least %.3f m to the side, at most %.2f m from the head's height, fingers up by %.2f in a walk; they came or went %ld times\n",
            now.hands_with_feet, now.hand_most, now.hand_most_at, now.hands_apart_least, now.hands_high, now.fingers_up, now.hand_changes);
        if (of.off_grid != 0)
            std::printf("    %s  steps off the world's\n", all ? "NOT CAUGHT" : "caught");
        const bool hangs = now.hands_with_feet < 0 && now.hands_apart_least > 0.15 && now.hands_high < -0.4 && now.fingers_up < 0;
        good = good && all == (of.off_grid == 0) && up < 1.0 && stands && hangs;
    }
    for (const Moved moved : {MOVED, MOVED_UNTOLD})
    {
        const Run now = run(heads, 144, per_frame, 0, 0, moved);
        bool same = now.events.size() == runs[0].events.size();
        for (size_t index = 0; same && index < now.events.size(); index++)
            same = now.events[index].step == runs[0].events[index].step && now.events[index].side == runs[0].events[index].side;
        std::printf("put 3 m aside in the walk, %s: %s\n", moved == MOVED ? "and told" : "a control, not told", same ? "the same steps" : "other steps");
        good = good && same == (moved == MOVED);
    }
    // How far what is drawn is off its way, over people of different paces.
    std::vector<Off> at_switch, all;
    double plain_seconds = 0;
    for (const double pace : {0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4})
    {
        const Run one = run(path(pace), 1.0 / tick_seconds, false);
        plain_seconds += one.plain_seconds;
        all.insert(all.end(), one.offs.begin(), one.offs.end());
        for (size_t step = 0; step < one.offs.size(); step++)
            if (one.switches[step])
            {
                Off most;
                for (size_t k = step; k < std::min(step + 3, one.offs.size()); k++)
                    most = {std::max(most.hand, one.offs[k].hand), std::max(most.foot, one.offs[k].foot), std::max(most.pelvis, one.offs[k].pelvis)};
                at_switch.push_back(most);
            }
    }
    const auto say = [](const char* what, const std::vector<Off>& of, double Off::*part) {
        std::vector<double> values;
        for (const Off& one : of)
            values.push_back(100 * one.*part);
        std::sort(values.begin(), values.end());
        std::printf("%s %.2f, %.2f, %.2f cm", what, values[values.size() / 2], values[values.size() * 95 / 100], values.back());
        return values.back();
    };
    std::printf("off the way it had, in a step (median, 95 in 100, most); plain steps in motion %.1f s\n    where another clip begins, %zu times:", plain_seconds, at_switch.size());
    say(" a hand", at_switch, &Off::hand);
    say("; a foot in the air", at_switch, &Off::foot);
    say("; the pelvis", at_switch, &Off::pelvis);
    std::printf("\n    in all steps:");
    const double hands_most = say(" a hand", all, &Off::hand);
    say("; a foot in the air", all, &Off::foot);
    say("; the pelvis", all, &Off::pelvis);
    std::printf("\n");
    good = good && hands_most < 2.0;
    matcher.end();
    std::printf("LEGS_RATE_%s\n", good ? "PASS" : "FAIL");
    return good ? 0 : 1;
}
