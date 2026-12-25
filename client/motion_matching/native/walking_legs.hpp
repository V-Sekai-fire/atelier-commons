// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// From a person's head to their hips and legs, in three steps with plain data between them. Standard library only.
//
//   Walk    where the person stands, which way their body faces and whether they crouch, out of the head: what the
//           motion matcher is asked for.
//   Pose    where the named parts of a body are (clips.hpp Joint): the clip's own pose, or another body's that has
//           followed it, such as one moved by muscles.
//   Fit     that pose on an avatar's own bones: the feet planted, the knees solved, the hips under the head.
//
// What is reused, all of the copyright holder above:
//   planting a foot while it is low and slow, its place locked, and the pelvis that drops until the leg reaches it:
//           V-Sekai-fire/interactor-xr-pilot core/src/Body.cpp (Apache-2.0 OR MIT) and V-Sekai-fire/
//           interactor-garment-proxy prototype/plant_feet.py (MIT). Speeds here are a second's and not a frame's.
//   the plane in which a leg bends, and the frame of a bone from its direction and its hinge: editor/src/posing/legs.js
//   which part turns which bone, by the turn from rest: V-Sekai-fire/interactor-anny-follow-guest docs/follow.md (MIT)
// Places are metres in the world, Y up. A turn is the turn from rest, and a body at rest faces +Z.
#pragma once
#include "clips.hpp"
#include <array>
#include <vector>

namespace walking_legs
{
constexpr double pi = 3.14159265358979323846;

struct Vector
{
    double x = 0, y = 0, z = 0;
};
inline Vector operator+(Vector a, Vector b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
inline Vector operator-(Vector a, Vector b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline Vector operator*(Vector a, double s) { return {a.x * s, a.y * s, a.z * s}; }
inline double dot(Vector a, Vector b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vector cross(Vector a, Vector b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline double length(Vector a) { return std::sqrt(dot(a, a)); }
inline double flat_length(Vector a) { return std::sqrt(a.x * a.x + a.z * a.z); }
inline Vector unit(Vector a, Vector otherwise)
{
    const double size = length(a);
    return size > 1e-9 ? a * (1.0 / size) : otherwise;
}

// By rows, on columns.
struct Turn
{
    double m[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
    Turn transposed() const { return {{m[0], m[3], m[6], m[1], m[4], m[7], m[2], m[5], m[8]}}; }
};
inline Vector operator*(const Turn& t, Vector v)
{
    return {t.m[0] * v.x + t.m[1] * v.y + t.m[2] * v.z, t.m[3] * v.x + t.m[4] * v.y + t.m[5] * v.z, t.m[6] * v.x + t.m[7] * v.y + t.m[8] * v.z};
}
inline Turn operator*(const Turn& a, const Turn& b)
{
    Turn out;
    for (int row = 0; row < 3; row++)
        for (int column = 0; column < 3; column++)
            out.m[row * 3 + column] = a.m[row * 3] * b.m[column] + a.m[row * 3 + 1] * b.m[3 + column] + a.m[row * 3 + 2] * b.m[6 + column];
    return out;
}
inline Turn columns(Vector x, Vector y, Vector z) { return {{x.x, y.x, z.x, x.y, y.y, z.y, x.z, y.z, z.z}}; }
inline Turn about_up(double angle) { return {{std::cos(angle), 0, std::sin(angle), 0, 1, 0, -std::sin(angle), 0, std::cos(angle)}}; }
inline Turn about_side(double angle) { return {{1, 0, 0, 0, std::cos(angle), -std::sin(angle), 0, std::sin(angle), std::cos(angle)}}; }
// The smallest turn that takes one direction to another.
inline Turn from_to(Vector a, Vector b)
{
    const Vector axis = cross(a, b);
    const double c = dot(a, b), k = 1.0 / (1.0 + std::max(c, -0.999));
    return {{c + axis.x * axis.x * k, axis.x * axis.y * k - axis.z, axis.x * axis.z * k + axis.y, axis.x * axis.y * k + axis.z, c + axis.y * axis.y * k,
        axis.y * axis.z * k - axis.x, axis.x * axis.z * k - axis.y, axis.y * axis.z * k + axis.x, c + axis.z * axis.z * k}};
}
// legs.js frame(): a bone's frame from its direction and the axis its hinge turns about.
inline Turn bone_frame(Vector direction, Vector hinge)
{
    const Vector side = unit(hinge - direction * dot(hinge, direction), {1, 0, 0});
    return columns(side, direction, cross(side, direction));
}

struct Place
{
    Turn turn;
    Vector at;
};
inline Place operator*(const Place& a, const Place& b) { return {a.turn * b.turn, a.turn * b.at + a.at}; }
inline Place inverse(const Place& a)
{
    const Turn back = a.turn.transposed();
    return {back, (back * a.at) * -1.0};
}

inline double wrapped(double angle) { return std::remainder(angle, 2.0 * pi); }
inline double toward(double from, double to, double most) { return from + std::clamp(to - from, -most, most); }
// The share of a way that is left after a time, for a way halved in half_life.
inline double left_after(double seconds, double half_life) { return std::exp2(-seconds / half_life); }
inline double eased(double share)
{
    const double t = std::clamp(share, 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

struct Frame
{
    double seconds = 0;
    Vector head; // the head bone's place
    double head_yaw = 0; // which way the head faces, about +Y from +Z
    Vector velocity; // of the head along the floor, settled
    double floor = 0;
    bool jumped = false; // the person was put elsewhere
    double standing_height = 1.5; // the head bone's over the floor when the person stands
};

// What the matcher is asked for. Lengths in legs' own metres are for a person whose legs are `leg` long.
struct Walk
{
    static constexpr double lean_most = 0.17, lean_quick = 0.08, quick = 0.5; // a head goes so far before the feet follow
    static constexpr double stops_under = 0.12, stops_after = 0.25;
    static constexpr double turns_from = 45.0 * pi / 180.0, turned_within = 4.0 * pi / 180.0;
    static constexpr double aims_after = 1.1, aims_most = 45.0 * pi / 180.0, settles_from = 12.0 * pi / 180.0;
    static constexpr double crouches_under = 0.80, stands_over = 0.86;

    Vector stand; // the point the body stands over
    Vector stand_velocity;
    double yaw = 0; // the way the body faces
    bool moving = false, turning = false, crouched = false, known = false;
    double slow_for = 0, gone_sideways = 0, aim = 0;

    void step(const Frame& frame, double leg)
    {
        const Vector head{frame.head.x, 0, frame.head.z};
        if (!known || frame.jumped)
        {
            stand = head;
            stand_velocity = {};
            yaw = frame.head_yaw;
            moving = turning = false;
            known = true;
        }
        const Vector off = head - stand;
        const double speed = flat_length(frame.velocity);
        if (!moving && (flat_length(off) > lean_most * leg || (speed > quick && flat_length(off) > lean_quick * leg)))
            moving = true;
        slow_for = speed < stops_under ? slow_for + frame.seconds : 0;
        const bool stopped = moving && slow_for > stops_after;
        if (stopped)
            moving = false;
        if (moving && frame.seconds > 0)
        {
            const Vector before = stand;
            stand = stand + frame.velocity * frame.seconds;
            stand = stand + (head - stand) * (1.0 - left_after(frame.seconds, 0.08));
            stand_velocity = (stand - before) * (1.0 / frame.seconds);
        }
        else
            stand_velocity = {};
        // Somebody who goes sideways for a step or two keeps facing ahead. For a longer way their hips turn toward it.
        const Vector goes = about_up(frame.head_yaw).transposed() * stand_velocity;
        const bool sideways = moving && std::fabs(goes.x) > 0.15 && std::fabs(goes.x) > (aim != 0 ? 0.4 : 1.0) * std::fabs(goes.z);
        gone_sideways = sideways ? gone_sideways + std::fabs(goes.x) * frame.seconds : 0;
        aim = gone_sideways > aims_after * leg ? std::clamp(std::atan2(goes.x, std::fabs(goes.z)), -aims_most, aims_most) * (goes.z < -0.3 * std::fabs(goes.x) ? -1.0 : 1.0) : 0;
        if (stopped)
            turning = std::fabs(wrapped(frame.head_yaw - yaw)) > settles_from;
        const double turn = wrapped(frame.head_yaw + aim - yaw);
        turning = turning ? std::fabs(turn) > turned_within : std::fabs(turn) > turns_from;
        if (moving || turning)
        {
            const double step = turn * (1.0 - left_after(frame.seconds, 0.12));
            yaw = wrapped(yaw + std::clamp(step, -4.5 * frame.seconds, 4.5 * frame.seconds));
        }
        const double height = (frame.head.y - frame.floor) / frame.standing_height;
        crouched = height < (crouched ? stands_over : crouches_under);
    }
};

struct Pose
{
    Place parts[walk_clips::JOINTS]; // in `space`
    Turn space; // takes the parts to the world: a turn, a size and a place
    double size = 1;
    Vector origin;
    double ankle_height = 0.066, toe_height = 0.015; // of a planted foot, in `space`
    bool switched = false; // the parts did not move here from where they were
    bool of_clip = false; // its hips are over the point the person stands on, and go with those of the avatar
    Vector to_world(Vector v) const { return space * v * size + origin; }
};

enum Bone { HIPS, SPINE, CHEST, UPPER_CHEST, NECK, LEFT_LEG, LEFT_SHIN, LEFT_FOOT, LEFT_TOE, RIGHT_LEG, RIGHT_SHIN, RIGHT_FOOT, RIGHT_TOE, BONES };

struct Avatar
{
    struct Rest
    {
        bool there = false;
        Place place; // in the skeleton, at rest
        int above = -1; // the nearest bone of these above it
        Place between; // from that bone to its own parent, at rest
    } bones[BONES];
    // Of each shoe's mesh: how far the ankle is over the bottom of the sole, and how far behind it the heel is; 0, 0 is not known.
    // tip_ahead: how far the front of the sole is before the toe joint. A stiff shoe does not bend there.
    double ankle_over_sole[2] = {0, 0}, heel_back[2] = {0, 0}, tip_ahead[2] = {0, 0};
    bool stiff[2] = {false, false};
    double toes_bend_most(int side) const { return stiff[side] || !bones[LEFT_TOE + 4 * side].there ? 0.0 : toe_most; }
    double ankle_height(int side) const { return ankle_over_sole[side] > 0 ? ankle_over_sole[side] : bones[LEFT_FOOT + 4 * side].place.at.y; }
    // Each shoulder joint at rest in the skeleton, and how long the arm is to the wrist; 0 is not known.
    Vector shoulder[2];
    double arm[2] = {0, 0};
    // Joint ranges, in radians.
    double knee_most = 2.4, ankle_up_most = 0.52, ankle_down_most = 0.68, toe_most = 0.5;

    double leg() const
    {
        return length(bones[LEFT_SHIN].place.at - bones[LEFT_LEG].place.at) + length(bones[LEFT_FOOT].place.at - bones[LEFT_SHIN].place.at);
    }
};

struct Foot
{
    // As shown: the ankle, the way it points, how far its heel is up, and which way its knee goes from the leg's line.
    Vector ankle;
    double yaw = 0, pitch = 0;
    Vector pole{0, 0, 1};
    bool planted = false;
    bool alone = false; // the other foot does not stand, so this one only goes down
    bool pulled = false; // the leg did not reach where the clip has the foot, and the foot was put nearer
    bool early = false; // planted on such a short step, while the clip still brings its own foot down
    // Its print on the floor while it is planted: where the heel, the ball and the tip are when the sole is flat. It rolls
    // from one to the next, and none moves.
    Vector print[3];
    // Where the foot was let go, from where it is wanted, and how long ago.
    Vector carry, goal;
    bool behind = false; // its goal is not yet where it is wanted
    double carry_yaw = 0, carry_pitch = 0, let_go = 1e9;
    bool steps = false; // a step that is not in the clip, to bring a foot back under the body
    Vector sole_before[2];
    int quick = 0; // steps for which the clip's foot has gone faster than a standing one
    bool lifted = false; // since it was let go the clip's foot came off the floor, or went on by a part of a step
    Vector let_go_at; // where the clip had its ball then
    int64_t turned_at = 0; // the step in which it last came down or let go
    double hover = 0; // how far over the floor it is kept while it is in the air
    bool known = false;
};

// The body as one step left it: where the hips are from under the neck, how they are turned, and the feet.
struct Settled
{
    Vector across;
    Turn hips;
    Foot feet[2];
};

// Why the matched pose was not shown. A person sees a body that is wrong at once, and a plain stand not at all.
// SIDEWAYS is no fault of a pose: the clips step sideways with one leg across the other, and that looks odd.
enum Fault { UNSUPPORTED, LEGS_CROSS, HIP_RANGE, JUMPED, NOT_REACHED, SIDEWAYS, FAULTS };

struct Fit
{
    static constexpr double low = 0.06, comes_down = 0.025, slow = 0.35, fast = 0.6; // Body.cpp: 0.06 m, and 0.01 m a frame at 30 a second
    static constexpr double stepped_within = 0.03; // of a leg, a step without a lift from where it is to come down
    static constexpr double level_behind = 0.12, level_apart = 0.15; // of a leg, feet that would leave the floor together
    static constexpr double lifted_after = 0.12; // of a leg
    static constexpr int quick_most = 3;
    static constexpr double reach = 0.999, solved_reach = 0.9997;
    static constexpr double heel_behind = 0.36; // of the way from the ankle to the toe joint, behind the ankle
    static constexpr double sole_slack = 0.012, pitch_slack = 4.0 * pi / 180.0; // what a clip's flat foot is off by
    static constexpr double heel_up_most = 1.0, toes_up_most = 0.45;
    static constexpr double clears = 0.02, clears_quick = 0.6; // of a leg, a foot in the air over the floor; and how fast it gets there
    static constexpr double comes_down_within = 0.15; // of a leg, from where it is to stand
    static constexpr double toes_clear = 0.03; // m over the floor, of a toe that hangs from a foot in the air
    static constexpr double foot_turns_most = 9.0; // radians a second, of a foot that rolls on the floor
    static constexpr double carry_seconds = 0.22, plain_step_seconds = 0.3;
    static constexpr double stray_most = 0.45; // of a leg, a standing foot from where the pose has it
    static constexpr double stray_yaw_most = 0.7;
    // The plain stand: a foot this far from its place under the body steps there, of a leg.
    static constexpr double plain_stray_still = 0.10, plain_stray = 0.16, plain_stray_yaw = 0.45;
    static constexpr double goal_goes_most = 4.0; // of a leg, a second
    static constexpr double plain_apart_least = 0.14;
    static constexpr double plain_least = 0.6, plain_eases = 0.3; // seconds it is kept, and taken up in
    static constexpr double trunk_bends = 36.0 * pi / 180.0; // of a deep crouch
    // What a matched pose may do, lengths of a leg.
    static constexpr double support_walking = 0.28, support_running = 0.5, feet_apart_least = 0.07, crossed_most = 0.05;
    static constexpr double hip_back_most = 0.52, hip_ahead_most = 2.0;
    static constexpr double jump_turn_most = 12.0 * pi / 180.0, jump_foot_most = 0.045;

    Vector goes; // the body, along the floor
    Foot feet[2];
    // The last two steps, and what is drawn between them.
    Settled before, latest;
    Foot shown[2];
    double pelvis_drop = 0, shown_drop = 0;
    // The hips from under the neck, along the floor: of the matched pose, and as shown.
    Vector matched_lean, lean, lean_from;
    bool planting = true; // off: a control
    bool started = false;
    // The plain stand and its short steps, shown in place of the matched pose.
    bool plain = true;
    double plain_for = 0, since_change = 1e9;
    long faults[FAULTS] = {}, plain_begins = 0;
    double plain_seconds = 0, matched_seconds = 0, still_seconds = 0;
    Turn hips_shown, hips_from; // against the way the body faces
    long fault_frames[FAULTS] = {};
    Turn matched_hips_before;
    Vector matched_ankle_before[2];
    Place out[BONES]; // each bone's pose against its parent
    Place world_shown[BONES]; // turned from rest, in the world

    struct Wanted
    {
        Vector ankle;
        double yaw = 0, pitch = 0;
        bool rests = false;
        bool near = false; // the clip's foot is at the floor after a step, though it may still go on
        Vector pole; // of the knee
        Vector ball; // where the clip has the ball of the foot
    };

    // p_skeleton: where the avatar's skeleton is, its size apart. The hips are put over the point the body stands over.
    void step(const Avatar& avatar, const Pose& pose, const Frame& frame, const Place& skeleton, double size, const Walk& walk)
    {
        const double seconds = frame.seconds, leg = avatar.leg() * size;
        const Vector neck = skeleton.turn * avatar.bones[NECK].place.at * size + skeleton.at;
        const Vector torso = (avatar.bones[NECK].place.at - avatar.bones[HIPS].place.at) * size;
        const double trunk = length(torso);
        const Turn faces = about_up(walk.yaw), faces_back = faces.transposed();
        const bool fresh = !started || frame.jumped;
        goes = frame.velocity;

        // The matched pose: its feet, its pelvis, and how far that is behind its head.
        Wanted wanted[2];
        for (int side = 0; side < 2; side++)
            wanted[side] = matched_foot(avatar, pose, frame, size, leg, side);
        const Vector part_hips = pose.to_world(pose.parts[walk_clips::HIPS].at), part_head = pose.to_world(pose.parts[walk_clips::HEAD].at);
        Vector behind{part_hips.x - part_head.x, 0, part_hips.z - part_head.z};
        // Who does not crouch stands over their feet, whatever the clip does with its trunk.
        const double behind_most = (walk.crouched ? 0.7 : 0.15) * trunk;
        behind = behind * std::min(1.0, behind_most / std::max(flat_length(behind), 1e-9));
        const Turn matched_hips = pose.space * pose.parts[walk_clips::HIPS].turn;
        Turn hips_wanted = faces_back * matched_hips;
        const double old = fresh ? 0.0 : left_after(seconds, 0.07);
        matched_lean = matched_lean * old + behind * (1.0 - old);

        const bool still = !walk.moving && !walk.turning;
        const int fault = planting ? fault_of(avatar, pose, size, leg, wanted, matched_hips, walk, matched_lean) : -1;
        if (fault >= 0 && !still)
            fault_frames[fault]++;
        for (int side = 0; side < 2; side++)
            matched_ankle_before[side] = wanted[side].ankle;
        matched_hips_before = matched_hips;
        if (fault >= 0 && !still)
            plain_for = std::max(plain_for, fault == JUMPED ? plain_step_seconds : plain || since_change > 1.5 ? plain_least : 2.0 * plain_least);
        else
            plain_for -= seconds;
        const bool plain_now = planting && (still || plain_for > 0);
        since_change += seconds;
        if (fresh || plain_now != plain)
        {
            if (!fresh && !still && plain_now)
            {
                plain_begins++;
                faults[fault]++;
            }
            plain = plain_now;
            since_change = fresh ? 1e9 : 0;
            hips_from = hips_shown;
            lean_from = lean;
            changed = !fresh;
        }
        else
            changed = false;
        (still ? still_seconds : plain ? plain_seconds : matched_seconds) += seconds;

        if (plain)
        {
            const double bend = trunk_bends * eased((0.97 - (frame.head.y - frame.floor) / frame.standing_height) / 0.3);
            behind = faces * Vector{0, 0, -length(torso) * std::sin(bend)};
            hips_wanted = about_side(0.6 * bend);
            for (int side = 0; side < 2; side++)
                wanted[side] = plain_foot(avatar, frame, size, side, walk, behind);
            // A foot that steps comes down beside the one that stands, and not across it.
            for (int side = 0; side < 2; side++)
            {
                const Foot& other = feet[1 - side];
                const double outward = side == 0 ? 1.0 : -1.0;
                const Vector stands = other.planted ? other.ankle : wanted[1 - side].ankle;
                const double gap = (faces_back * (wanted[side].ankle - stands)).x * outward;
                if (!feet[side].planted && gap < plain_apart_least * leg)
                    wanted[side].ankle = wanted[side].ankle + faces * Vector{outward * (plain_apart_least * leg - gap), 0, 0};
            }
        }

        // The hips: as far behind the head as the pose has them, and as high as the torso is long. It is never longer:
        // the head is where the person has it, so the hips come down only as far as the torso can stand up straight.
        const double taken = eased(since_change / plain_eases);
        lean = lean_from * (1.0 - taken) + (plain ? behind : matched_lean) * taken;
        Vector across{walk.stand.x + lean.x - neck.x, 0, walk.stand.z + lean.z - neck.z};
        across = across * std::min(1.0, 0.8 * trunk / std::max(flat_length(across), 1e-9));
        Vector hips = neck + across;
        hips.y = neck.y - std::sqrt(trunk * trunk - dot(across, across));
        const double room = hips.y - (neck.y - trunk);
        hips_shown = between(hips_from, hips_wanted, taken);
        const Turn hips_turn = faces * hips_shown;

        Vector sockets[2];
        for (int side = 0; side < 2; side++)
            sockets[side] = hips_turn * (avatar.bones[LEFT_LEG + 4 * side].place.at - avatar.bones[HIPS].place.at) * size;

        for (int side = 0; side < 2; side++)
        {
            place_foot(avatar, wanted, frame, size, leg, side, hips + sockets[side], still, room);
            keep_in_reach(avatar, wanted[side], size, leg, side, hips + sockets[side], frame.floor, room);
        }
        started = true;
        Place world[BONES];
        settle(avatar, wanted, skeleton, size, across, hips_turn, frame.floor, seconds, fresh, pelvis_drop, world);
        for (int side = 0; side < 2; side++)
            if (feet[side].planted != (started_before && latest.feet[side].planted))
                feet[side].turned_at = step_now;
        started_before = true;
        for (int side = 0; told != nullptr && side < 2; side++)
            if (feet[side].turned_at == step_now)
                told->push_back({step_now, side, feet[side].planted});
        before = latest;
        latest = {across, hips_turn, {feet[0], feet[1]}};
        if (fresh)
            before = latest;
    }

    // One drawn frame: the body between the last two steps, under the neck as it is now. Nothing is decided here: a foot
    // that stands goes on standing on its print, and rolls as far as the leg asks.
    void show(const Avatar& avatar, const Place& skeleton, double size, double floor, double seconds, double share)
    {
        const Foot kept[2] = {feet[0], feet[1]};
        for (int side = 0; side < 2; side++)
        {
            const Foot &from = before.feet[side], &to = latest.feet[side];
            Foot& foot = feet[side];
            foot = to;
            foot.planted = from.planted && to.planted;
            foot.pitch = from.pitch + (to.pitch - from.pitch) * share;
            foot.yaw = wrapped(from.yaw + wrapped(to.yaw - from.yaw) * share);
            foot.pole = unit(from.pole * (1.0 - share) + to.pole * share, to.pole);
            foot.ankle = from.ankle * (1.0 - share) + to.ankle * share;
            if (foot.planted)
                stand_on_print(avatar, size, side);
        }
        const Vector across = before.across * (1.0 - share) + latest.across * share;
        const Turn hips_turn = between(before.hips, latest.hips, share);
        drawing = true;
        Place (&world)[BONES] = world_shown;
        settle(avatar, nullptr, skeleton, size, across, hips_turn, floor, seconds, !drawn, shown_drop, world);
        drawing = false;
        drawn = true;
        write(avatar, skeleton, size, world);
        for (int side = 0; side < 2; side++)
        {
            shown[side] = feet[side];
            feet[side] = kept[side];
        }
    }
    bool drawing = false, drawn = false;
    // For a test: each plant and lift, with the step it came in.
    struct Told
    {
        int64_t step;
        int side;
        bool plants;
    };
    std::vector<Told>* told = nullptr;
    int64_t step_now = 0;
    bool started_before = false;

    void settle(const Avatar& avatar, const Wanted* wanted, const Place& skeleton, double size, Vector across, const Turn& hips_turn, double floor, double seconds,
        bool fresh, double& pelvis_drop, Place world[BONES])
    {
        const double leg = avatar.leg() * size;
        const Vector neck = skeleton.turn * avatar.bones[NECK].place.at * size + skeleton.at;
        const double trunk = length((avatar.bones[NECK].place.at - avatar.bones[HIPS].place.at) * size);
        Vector hips = neck + across;
        hips.y = neck.y - std::sqrt(trunk * trunk - dot(across, across));
        const double room = hips.y - (neck.y - trunk);
        Vector sockets[2];
        for (int side = 0; side < 2; side++)
            sockets[side] = hips_turn * (avatar.bones[LEFT_LEG + 4 * side].place.at - avatar.bones[HIPS].place.at) * size;
        for (int side = 0; drawing && side < 2; side++)
            keep_in_reach(avatar, Wanted(), size, leg, side, hips + sockets[side], floor, room);

        // Body.cpp: the pelvis drops until a leg reaches its foot. A knee that would bend too far holds it up.
        double drop = 0, lift = 0;
        for (int side = 0; side < 2; side++)
        {
            const Vector socket = hips + sockets[side];
            const double flat = flat_length(feet[side].ankle - socket);
            const double thigh = segment(avatar, side, 0) * size, shin = segment(avatar, side, 1) * size;
            const double shortest = std::sqrt(thigh * thigh + shin * shin + 2 * thigh * shin * std::cos(avatar.knee_most));
            drop = std::max(drop, needed_drop(avatar, side, size, socket, feet[side].ankle));
            if (flat < shortest)
                lift = std::max(lift, feet[side].ankle.y + std::sqrt(shortest * shortest - flat * flat) - socket.y);
        }
        // What comes up again comes up like a body, and not at once.
        drop = std::min(std::max(drop, fresh || pelvis_drop <= 0 ? 0.0 : pelvis_drop * left_after(seconds, 0.05)), room);
        pelvis_drop = lift > 0 ? -lift : drop;
        hips.y -= pelvis_drop;
        const double upright = std::min(neck.y - hips.y, trunk), over = std::sqrt(trunk * trunk - upright * upright);
        const Vector out_of_line = unit(across, hips_turn * Vector{0, 0, -1}) * over;
        hips.x = neck.x + out_of_line.x;
        hips.z = neck.z + out_of_line.z;
        for (int side = 0; side < 2; side++)
            keep_in_reach(avatar, wanted == nullptr ? Wanted() : wanted[side], size, leg, side, hips + sockets[side], floor, 0.0005 * leg);

        world[HIPS] = {hips_turn, hips};
        pose_spine(avatar, skeleton, size, neck, world);
        for (int side = 0; side < 2; side++)
            solve_leg(avatar, size, side, hips + sockets[side], world);
    }

    // The body was put elsewhere along the floor, and did not go there: its feet, and where they step to, go with it.
    void move(Vector by)
    {
        for (Foot* of : {feet, before.feet, latest.feet})
            for (int side = 0; side < 2; side++)
            {
                Foot& foot = of[side];
                for (Vector* at : {&foot.ankle, &foot.goal, &foot.let_go_at, &foot.print[0], &foot.print[1], &foot.print[2]})
                    *at = *at + by;
            }
        for (Vector& ankle : matched_ankle_before)
            ankle = ankle + by;
    }

    bool changed = false; // the plain stand came or went in this frame

    static double angle_between(const Turn& a, const Turn& b)
    {
        double trace = 0;
        for (int k = 0; k < 9; k++)
            trace += a.m[k] * b.m[k];
        return std::acos(std::clamp((trace - 1.0) / 2.0, -1.0, 1.0));
    }
    // A share of the way from one turn to another near it, by the axes.
    static Turn between(const Turn& a, const Turn& b, double share)
    {
        if (share >= 1.0)
            return b;
        const Vector x = unit(Vector{a.m[0], a.m[3], a.m[6]} * (1 - share) + Vector{b.m[0], b.m[3], b.m[6]} * share, {1, 0, 0});
        Vector y = Vector{a.m[1], a.m[4], a.m[7]} * (1 - share) + Vector{b.m[1], b.m[4], b.m[7]} * share;
        y = unit(y - x * dot(x, y), {0, 1, 0});
        return columns(x, y, cross(x, y));
    }

    int fault_of(const Avatar& avatar, const Pose& pose, double size, double leg, const Wanted wanted[2], const Turn& turn, const Walk& walk, Vector behind) const
    {
        const Vector hips{walk.stand.x + behind.x, 0, walk.stand.z + behind.z};
        const Vector goes = about_up(walk.yaw).transposed() * walk.stand_velocity;
        if (walk.moving && std::fabs(goes.x) > (plain ? 1.2 : 1.4) * std::fabs(goes.z) && std::fabs(goes.x) > 0.15)
            return SIDEWAYS;
        const bool runs = flat_length(walk.stand_velocity) > 1.9 * leg / 0.8;
        // The hips from the line between the feet.
        const Vector first{wanted[0].ankle.x, 0, wanted[0].ankle.z}, second{wanted[1].ankle.x, 0, wanted[1].ankle.z}, line = second - first;
        const double along = std::clamp(dot(hips - first, line) / std::max(dot(line, line), 1e-9), 0.0, 1.0);
        if (flat_length(hips - first - line * along) > (runs ? support_running : support_walking) * leg)
            return UNSUPPORTED;
        const Vector apart = about_up(walk.yaw).transposed() * (first - second);
        if (apart.x < -crossed_most * leg)
            return LEGS_CROSS;
        if (std::fabs(apart.z) < 0.12 * leg && std::fabs(apart.x) < feet_apart_least * leg && std::fabs(wanted[0].ankle.y - wanted[1].ankle.y) < 0.2 * leg)
            return LEGS_CROSS;
        for (int side = 0; side < 2; side++)
        {
            const Vector socket = hips + turn * (avatar.bones[LEFT_LEG + 4 * side].place.at - avatar.bones[HIPS].place.at) * size;
            const Vector part_hip = pose.to_world(pose.parts[walk_clips::LEFT_LEG + 4 * side].at), part_knee = pose.to_world(pose.parts[walk_clips::LEFT_SHIN + 4 * side].at);
            const Vector thigh = turn.transposed() * (part_knee - part_hip);
            const double ahead = std::atan2(thigh.z, -thigh.y);
            if (ahead < -hip_back_most || ahead > hip_ahead_most)
                return HIP_RANGE;
            if (flat_length(wanted[side].ankle - socket) > (runs ? 0.9 : 0.7) * leg)
                return NOT_REACHED;
        }
        if (started && pose.switched && !plain)
        {
            if (angle_between(turn, matched_hips_before) > jump_turn_most)
                return JUMPED;
            for (int side = 0; side < 2; side++)
                if (!feet[side].planted && length(wanted[side].ankle - matched_ankle_before[side]) > jump_foot_most * leg)
                    return JUMPED;
        }
        return -1;
    }

    static double segment(const Avatar& avatar, int side, int which)
    {
        const int bone = LEFT_LEG + 4 * side + which;
        return length(avatar.bones[bone + 1].place.at - avatar.bones[bone].place.at);
    }

    // The parts of the sole that a foot stands on, from its ankle, as it is turned: the heel, the ball, and the tip under
    // toes that are bent as far as they go.
    using Sole = Vector[3];
    static int lowest(const Sole& of) { return of[0].y < of[1].y && of[0].y < of[2].y ? 0 : of[2].y < of[1].y - 1e-9 ? 2 : 1; }
    static void sole(const Avatar& avatar, int side, double size, double yaw, double pitch, Sole& to)
    {
        const Vector ankle = avatar.bones[LEFT_FOOT + 4 * side].place.at;
        const Avatar::Rest& toe = avatar.bones[LEFT_TOE + 4 * side];
        const Vector ahead = toe.there ? toe.place.at - ankle : Vector{0, 0, 1.4 * ankle.y};
        const Turn turn = about_up(yaw) * about_side(pitch);
        const double under = avatar.ankle_height(side), heel = avatar.ankle_over_sole[side] > 0 ? avatar.heel_back[side] : heel_behind * flat_length(ahead);
        to[0] = turn * Vector{0, -under, -heel} * size;
        // Under a heel that comes up the toes lie still, and so does the joint above them.
        const Turn toes = about_up(yaw) * about_side(pitch - std::clamp(pitch, 0.0, avatar.toes_bend_most(side)));
        const double joint = toe.there ? std::clamp(ahead.y, -under, 0.0) : -under;
        to[1] = (turn * Vector{ahead.x, joint, ahead.z} + toes * Vector{0, -under - joint, 0}) * size;
        to[2] = to[1] + toes * Vector{0, 0, avatar.tip_ahead[side]} * size;
    }

    Wanted matched_foot(const Avatar& avatar, const Pose& pose, const Frame& frame, double size, double leg, int side)
    {
        Foot& foot = feet[side];
        const Place& part_ankle = pose.parts[walk_clips::LEFT_FOOT + 4 * side];
        const Place& part_toe = pose.parts[walk_clips::LEFT_TOE + 4 * side];
        const double sole_length = flat_length(part_ankle.turn.transposed() * (part_toe.at - part_ankle.at));
        const Vector part_sole[2] = {part_ankle.at + part_ankle.turn * Vector{0, -pose.ankle_height, -heel_behind * sole_length},
            part_toe.at + part_ankle.turn * Vector{0, -pose.toe_height, 0}};
        const int lower = part_sole[0].y < part_sole[1].y ? 0 : 1;
        const double clearance = pose.to_world(part_sole[lower]).y - frame.floor;
        // A foot is as fast as the pose moves it, whatever the body under it does; across a switch that is not known.
        const bool measured = foot.known && !pose.switched && frame.seconds > 0;
        const double speed = measured ? length(part_sole[lower] - foot.sole_before[lower]) * pose.size / frame.seconds : 0;
        for (int k = 0; k < 2; k++)
            foot.sole_before[k] = part_sole[k];

        Wanted wanted;
        const Vector ahead = pose.space * (part_ankle.turn * Vector{0, 0, 1});
        wanted.yaw = std::atan2(ahead.x, ahead.z);
        const double pitch = std::asin(std::clamp(-ahead.y, -1.0, 1.0));
        wanted.pitch = pitch > 0 ? std::max(0.0, pitch - pitch_slack) : std::min(0.0, pitch + pitch_slack);
        Sole under;
        sole(avatar, side, size, wanted.yaw, wanted.pitch, under);
        wanted.ankle = pose.to_world(part_ankle.at) + (pose.of_clip ? matched_lean : Vector{});
        wanted.ankle.y = frame.floor + std::max(0.0, clearance - sole_slack) - under[lowest(under)].y;
        if (!planting)
        {
            wanted.pitch = pitch;
            wanted.ankle.y = pose.to_world(part_ankle.at).y + avatar.ankle_height(side) * size - pose.ankle_height * pose.size;
        }
        const double scale = leg / 0.8;
        wanted.ball = pose.to_world(part_sole[1]);
        // One quick frame of a clip lifts no foot, and a foot that was let go has to go before it can come down,
        // unless nothing else holds the body.
        foot.quick = speed < fast * scale ? 0 : foot.quick + 1;
        foot.lifted = foot.lifted || clearance > comes_down * scale || flat_length(wanted.ball - foot.let_go_at) > lifted_after * leg;
        wanted.rests = foot.planted ? clearance < low * scale && foot.quick < quick_most : clearance < comes_down * scale && speed < slow * scale && (foot.lifted || !feet[1 - side].planted);
        // A foot that the clip lets glide the last way, or that the leg cannot bring as far as the clip does, would be drawn
        // along the floor until the clip's own foot stands: it stands at once instead, and the step is shorter.
        // Only a foot that goes ahead of the body comes down so; one that is left behind goes up.
        const Vector from_hip = pose.space * (part_ankle.at - pose.parts[walk_clips::LEFT_LEG + 4 * side].at);
        const bool leads = dot(from_hip, frame.velocity) >= 0;
        wanted.near = leads && !foot.planted && foot.lifted && foot.let_go > 0.15 && clearance < comes_down * scale;
        if (wanted.near && (foot.pulled || (clearance < 0.5 * comes_down * scale && speed < 1.0 * scale)))
            foot.early = wanted.rests = true;
        else if (foot.early && foot.planted && !wanted.rests && foot.let_go < 0.3)
            wanted.rests = true;
        else
            foot.early = false;
        // Body.cpp: the knee goes where the pose has it from the middle of the leg, and a little ahead.
        const Vector part_hip = pose.to_world(pose.parts[walk_clips::LEFT_LEG + 4 * side].at), part_knee = pose.to_world(pose.parts[walk_clips::LEFT_SHIN + 4 * side].at);
        wanted.pole = part_knee - (part_hip + pose.to_world(part_ankle.at)) * 0.5 + about_up(wanted.yaw) * Vector{0, 0, 0.05};
        return wanted;
    }

    // Feet under the body as at rest, and as far ahead as the body is when a step has come down.
    static Wanted plain_foot(const Avatar& avatar, const Frame& frame, double size, int side, const Walk& walk, Vector behind)
    {
        const Vector rest = avatar.bones[LEFT_FOOT + 4 * side].place.at, hips = avatar.bones[HIPS].place.at;
        const double out = side == 0 ? 0.12 : -0.12;
        Wanted wanted;
        wanted.yaw = wrapped(walk.yaw + out);
        const Vector stance = about_up(walk.yaw) * Vector{rest.x - hips.x + (side == 0 ? 0.02 : -0.02), 0, rest.z - hips.z + 0.02} * size;
        wanted.ankle = walk.stand + behind * 0.6 + stance + walk.stand_velocity * (0.5 * plain_step_seconds);
        wanted.ankle.y = frame.floor + avatar.ankle_height(side) * size;
        wanted.rests = true;
        wanted.pole = about_up(wanted.yaw) * Vector{0, 0, 1};
        return wanted;
    }

    void place_foot(const Avatar& avatar, const Wanted both[2], const Frame& frame, double size, double leg, int side, Vector socket, bool still, double room)
    {
        Foot& foot = feet[side];
        const Wanted& wanted = both[side];
        const Vector raw = wanted.ankle, pole = unit(wanted.pole, {0, 0, 1});
        const double old_pole = plain || since_change < plain_eases ? left_after(frame.seconds, 0.05) : 0.0;
        foot.pole = foot.known && !frame.jumped ? unit(foot.pole * old_pole + pole * (1.0 - old_pole), pole) : pole;
        if (!foot.known || frame.jumped || !planting)
        {
            foot.known = true;
            foot.planted = foot.steps = false;
            foot.let_go = 1e9;
            foot.lifted = true;
            foot.ankle = raw;
            foot.yaw = wanted.yaw;
            foot.pitch = wanted.pitch;
            if (!planting)
                return;
        }
        foot.let_go += frame.seconds;
        foot.print[0].y = foot.print[1].y = foot.print[2].y = frame.floor;
        const double step_seconds = foot.steps ? plain_step_seconds : carry_seconds;
        if (foot.steps && foot.let_go >= step_seconds)
            foot.steps = false;
        if (foot.planted)
        {
            const Foot& other = feet[1 - side];
            const Vector stray = foot.ankle - raw;
            const double yaw_off = std::fabs(wrapped(foot.yaw - wanted.yaw));
            // Of two feet as far off the one goes first that is on the side the body goes to.
            const Vector way = raw - foot.ankle, apart = both[side].ankle - both[1 - side].ankle;
            const bool ahead = plain && !still && dot(apart, way) > 0.3 * length(apart) * length(way), after = plain && !still && dot(apart, way) < -0.3 * length(apart) * length(way);
            const double off = flat_length(stray) / leg + 0.25 * yaw_off + (ahead ? 0.1 : 0.0);
            const Vector other_stray = other.ankle - both[1 - side].ankle;
            const double other_off = flat_length(other_stray) / leg + 0.25 * std::fabs(wrapped(other.yaw - both[1 - side].yaw)) + (after ? 0.1 : 0.0);
            const bool strayed = plain ? flat_length(stray) > (still ? plain_stray_still : ahead ? 0.4 * plain_stray : plain_stray) * leg || yaw_off > plain_stray_yaw
                                       : flat_length(stray) > stray_most * leg || yaw_off > stray_yaw_most;
            const bool far = needed_drop(avatar, side, size, socket, foot.ankle) > room + 0.02 * leg;
            const bool other_holds = other.known && other.planted && other.let_go > 0.04;
            const bool returns = wanted.rests && (strayed || far) && other_holds && off >= other_off;
            // Past where a leg reaches with its heel up a foot cannot stay, whatever the other does.
            const bool lost = needed_drop(avatar, side, size, socket, foot.ankle) > 0.6 * leg || flat_length(foot.ankle - socket) > 0.75 * leg;
            // In a walk one foot stands until the other does.
            const bool runs = flat_length(goes) > 1.9 * leg / 0.8, waits = !wanted.rests && !runs && !other.planted;
            // Two feet beside each other behind a body that walks would run out of reach together: one goes first.
            const Vector goes_to = unit(Vector{goes.x, 0, goes.z}, {0, 0, 0});
            const double left_behind = dot(socket - foot.ankle, goes_to), apart_along = dot(other.ankle - foot.ankle, goes_to);
            const bool first = !plain && !still && !runs && other_holds && left_behind > level_behind * leg && apart_along < level_apart * leg &&
                (apart_along > 0.02 * leg || (apart_along > -0.02 * leg && off >= other_off));
            if ((!wanted.rests && !waits) || returns || lost || first)
            {
                foot.planted = false;
                foot.steps = wanted.rests || first;
                foot.alone = !feet[1 - side].planted;
                let_go(foot, wanted);
            }
        }
        else if (changed)
        {
            foot.steps = wanted.rests;
            foot.alone = !feet[1 - side].planted;
            let_go(foot, wanted);
        }
        if (!foot.planted)
        {
            const double left = 1.0 - eased(foot.let_go / (foot.steps ? plain_step_seconds : carry_seconds));
            // Where a step goes to may change while it is under way, as when the other foot comes down.
            const Vector further = raw - foot.goal;
            const double most = (plain ? goal_goes_most : 2.0 * goal_goes_most) * leg * frame.seconds;
            foot.goal = foot.steps || foot.behind ? foot.goal + further * std::min(1.0, most / std::max(length(further), 1e-9)) : raw;
            foot.behind = length(raw - foot.goal) > 1e-6;
            foot.pulled = false;
            foot.ankle = foot.goal + foot.carry * left;
            bring_near(avatar, size, side, socket, frame.floor, room);
            foot.yaw = wrapped(wanted.yaw + foot.carry_yaw * left);
            foot.pitch = wanted.pitch + foot.carry_pitch * left;
            // A foot the leg took along before its clip lifts it goes over the floor, and not along it.
            foot.hover = toward(foot.hover, (wanted.rests || wanted.near) && flat_length(foot.ankle - raw) < comes_down_within * leg ? 0.0 : clears * leg, clears_quick * leg * frame.seconds);
            Sole now;
            sole(avatar, side, size, foot.yaw, foot.pitch, now);
            foot.ankle.y = std::max(foot.ankle.y, frame.floor + foot.hover - now[lowest(now)].y);
            if (foot.steps && !foot.alone)
                foot.ankle.y += std::max(0.0, (plain ? 0.09 : 0.05) * leg - std::max(0.0, foot.carry.y)) * std::sin(pi * std::clamp(foot.let_go / plain_step_seconds, 0.0, 1.0));
            else if ((wanted.rests || (wanted.near && foot.pulled)) && std::fabs(foot.ankle.y - raw.y) < 0.01 && (!foot.steps || flat_length(foot.ankle - raw) < stepped_within * leg))
            {
                Sole under;
                foot.planted = true;
                foot.early = foot.early || !wanted.rests;
                foot.let_go = 0;
                foot.hover = 0;
                sole(avatar, side, size, foot.yaw, foot.pitch, under);
                const int pivot = lowest(under);
                Sole flat;
                sole(avatar, side, size, foot.yaw, 0, flat);
                for (int k = 0; k < 3; k++)
                {
                    foot.print[k] = foot.ankle + under[pivot] + flat[k] - flat[pivot];
                    foot.print[k].y = frame.floor;
                }
            }
        }
        if (foot.planted)
        {
            foot.pitch = toward(foot.pitch, wanted.pitch, foot_turns_most * frame.seconds);
            stand_on_print(avatar, size, side);
        }
    }
    void stand_on_print(const Avatar& avatar, double size, int side)
    {
        Foot& foot = feet[side];
        Sole under;
        sole(avatar, side, size, foot.yaw, foot.pitch, under);
        const int pivot = lowest(under);
        foot.ankle = foot.print[pivot] - under[pivot];
    }
    // A foot far behind the body stands on its ball, the higher its heel the farther it is, and one far ahead on its
    // heel. One in the air is brought nearer. room: how far the hips can still come down.
    void keep_in_reach(const Avatar& avatar, const Wanted& wanted, double size, double leg, int side, Vector socket, double floor, double room)
    {
        Foot& foot = feet[side];
        if (!planting)
            return;
        const Vector ahead = about_up(foot.yaw) * Vector{0, 0, 1};
        const double before_hip = dot(ahead, foot.ankle - socket), had = foot.pitch;
        const bool leads = before_hip > 0.15 * leg, either = std::fabs(before_hip) < 0.3 * leg;
        // One way for the whole frame: a foot under the hip that is asked again after every turn goes to and fro.
        for (int way = 0; foot.planted && way < (either ? 2 : 1) && needed_drop(avatar, side, size, socket, foot.ankle) > room; way++)
        {
            const bool toes = (way == 0) == leads;
            const double least = std::max(-toes_up_most, way ? had - 0.2 : -toes_up_most), most = std::min(heel_up_most, way ? had + 0.2 : heel_up_most);
            foot.pitch = had;
            stand_on_print(avatar, size, side);
            while (needed_drop(avatar, side, size, socket, foot.ankle) > room && (toes ? foot.pitch > least : foot.pitch < most))
            {
                foot.pitch += toes ? -0.02 : 0.02;
                stand_on_print(avatar, size, side);
            }
        }
        if (drawing && foot.planted)
            return;
        if (foot.planted && needed_drop(avatar, side, size, socket, foot.ankle) > room + 1e-4)
        {
            foot.pitch = had;
            stand_on_print(avatar, size, side);
        }
        if (foot.planted)
        {
            if (needed_drop(avatar, side, size, socket, foot.ankle) <= room + 1e-4)
                return;
            foot.planted = false;
            foot.steps = wanted.rests;
            foot.alone = !feet[1 - side].planted;
            let_go(foot, wanted);
        }
        Sole under;
        sole(avatar, side, size, foot.yaw, foot.pitch, under);
        foot.ankle.y = std::max(foot.ankle.y, floor - under[lowest(under)].y);
        bring_near(avatar, size, side, socket, floor, room);
    }
    // A step is as long as the leg allows at the height the hips have: the foot in the air is nearer, and not higher.
    void bring_near(const Avatar& avatar, double size, int side, Vector socket, double floor, double room)
    {
        Foot& foot = feet[side];
        const double longest = reach * (segment(avatar, side, 0) + segment(avatar, side, 1)) * size, hips = socket.y - room, least = 0.1 * longest;
        foot.ankle.y = std::max(foot.ankle.y, hips - std::sqrt(longest * longest - least * least));
        // One that comes ahead is to reach the floor from where it is, and not only the air over it.
        const bool leads = dot(foot.ankle - socket, goes) > 0;
        const double down = hips - (leads ? std::min(foot.ankle.y, floor + avatar.ankle_height(side) * size) : foot.ankle.y);
        const double most = std::sqrt(std::max(longest * longest - down * down, least * least)), flat = flat_length(foot.ankle - socket);
        foot.pulled = foot.pulled || flat > most + 0.005 * longest;
        if (flat > most)
        {
            foot.ankle.x = socket.x + (foot.ankle.x - socket.x) * most / flat;
            foot.ankle.z = socket.z + (foot.ankle.z - socket.z) * most / flat;
        }
    }
    static void let_go(Foot& foot, const Wanted& wanted)
    {
        foot.carry = foot.ankle - wanted.ankle;
        foot.carry_yaw = wrapped(foot.yaw - wanted.yaw);
        foot.goal = wanted.ankle;
        foot.carry_pitch = foot.pitch - wanted.pitch;
        foot.let_go = 0;
        foot.let_go_at = wanted.ball;
        foot.lifted = false;
    }

    static double needed_drop(const Avatar& avatar, int side, double size, Vector socket, Vector ankle)
    {
        const double longest = reach * (segment(avatar, side, 0) + segment(avatar, side, 1)) * size, flat = flat_length(ankle - socket);
        return flat < longest ? socket.y - ankle.y - std::sqrt(longest * longest - flat * flat) : 1e9;
    }

    // The neck stays where it is. The torso leans from the hips to it, and turns from the way they face to its own.
    static void pose_spine(const Avatar& avatar, const Place& skeleton, double size, Vector neck, Place world[BONES])
    {
        const Vector from = avatar.bones[NECK].place.at - avatar.bones[HIPS].place.at;
        const Vector now = skeleton.turn.transposed() * (neck - world[HIPS].at);
        const Turn leaning = skeleton.turn * from_to(unit(from, {0, 1, 0}), unit(now, {0, 1, 0}));
        const Vector facing = world[HIPS].turn * Vector{0, 0, 1}, faces = skeleton.turn * Vector{0, 0, 1};
        const double twist = wrapped(std::atan2(facing.x, facing.z) - std::atan2(faces.x, faces.z));
        const Vector line = unit(neck - world[HIPS].at, {0, 1, 0});
        int count = 0, index = 0;
        for (int bone = SPINE; bone <= UPPER_CHEST; bone++)
            count += avatar.bones[bone].there;
        const double stretch = length(neck - world[HIPS].at) / (length(from) * size);
        for (int bone = SPINE; bone <= UPPER_CHEST; bone++)
        {
            if (!avatar.bones[bone].there)
                continue;
            index++;
            const double share = 1.0 - (double)index / (count + 1);
            // About the line of the torso.
            const double angle = twist * share, c = std::cos(angle), s = std::sin(angle);
            const Vector a = line;
            const Turn about{{c + a.x * a.x * (1 - c), a.x * a.y * (1 - c) - a.z * s, a.x * a.z * (1 - c) + a.y * s, a.x * a.y * (1 - c) + a.z * s,
                c + a.y * a.y * (1 - c), a.y * a.z * (1 - c) - a.x * s, a.x * a.z * (1 - c) - a.y * s, a.y * a.z * (1 - c) + a.x * s, c + a.z * a.z * (1 - c)}};
            const Vector offset = avatar.bones[bone].place.at - avatar.bones[HIPS].place.at;
            world[bone] = {about * leaning, world[HIPS].at + about * (leaning * offset) * (size * stretch)};
        }
        world[NECK] = {skeleton.turn, neck};
    }

    void solve_leg(const Avatar& avatar, double size, int side, Vector socket, Place world[BONES])
    {
        Foot& foot = feet[side];
        const int first = LEFT_LEG + 4 * side;
        const double thigh = segment(avatar, side, 0) * size, shin = segment(avatar, side, 1) * size;
        Vector ankle = foot.ankle, knee, normal, along;
        double pitch = foot.pitch;
        for (int again = 0; again < 2; again++)
        {
            const Vector ahead = about_up(foot.yaw) * Vector{0, 0, 1};
            const double shortest = std::sqrt(thigh * thigh + shin * shin + 2 * thigh * shin * std::cos(avatar.knee_most));
            along = unit(ankle - socket, {0, -1, 0});
            const double distance = std::clamp(length(ankle - socket), shortest, solved_reach * (thigh + shin));
            ankle = socket + along * distance;
            Vector pole = foot.pole;
            pole = pole - along * dot(pole, along);
            const Vector front = ahead - along * dot(ahead, along);
            if (dot(pole, front) < 0) // never backwards
                pole = pole - front * (dot(pole, front) / std::max(dot(front, front), 1e-9)) + front * 0.05;
            pole = unit(pole, ahead);
            const double share = std::clamp((thigh * thigh + distance * distance - shin * shin) / (2 * thigh * distance), -1.0, 1.0);
            knee = socket + along * (thigh * share) + pole * (thigh * std::sqrt(1 - share * share));
            normal = cross(pole, along);
            // An ankle bends up only so far: then the heel comes off the floor, about the ball.
            const Vector up = unit(knee - ankle, {0, 1, 0});
            const double bend = std::atan2(dot(up, ahead), up.y) - pitch;
            if (bend <= avatar.ankle_up_most || again == 1)
                break;
            Sole before, after;
            sole(avatar, side, size, foot.yaw, pitch, before);
            sole(avatar, side, size, foot.yaw, pitch + bend - avatar.ankle_up_most, after);
            pitch += bend - avatar.ankle_up_most;
            ankle = foot.ankle + before[1] - after[1];
            ankle.y = std::max(ankle.y, foot.print[0].y - after[lowest(after)].y);
            if (foot.planted)
            {
                foot.pitch = pitch;
                stand_on_print(avatar, size, side);
                ankle = foot.ankle;
            }
        }
        const Vector rest_hip = avatar.bones[first].place.at, rest_knee = avatar.bones[first + 1].place.at, rest_ankle = avatar.bones[first + 2].place.at;
        const Vector rest_upper = unit(rest_knee - rest_hip, {0, -1, 0}), rest_lower = unit(rest_ankle - rest_knee, {0, -1, 0});
        world[first] = {bone_frame(unit(knee - socket, along), normal) * bone_frame(rest_upper, {1, 0, 0}).transposed(), socket};
        world[first + 1] = {bone_frame(unit(ankle - knee, along), normal) * bone_frame(rest_lower, {1, 0, 0}).transposed(), knee};
        const Turn foot_turn = about_up(foot.yaw) * about_side(pitch);
        world[first + 2] = {foot_turn, ankle};
        // The toes stay on the floor under a heel that is up, as far as they bend.
        const Vector rest_toe = avatar.bones[first + 3].place.at;
        Sole under;
        sole(avatar, side, size, foot.yaw, pitch, under);
        const double ball_height = std::max(0.0, ankle.y + under[1].y - foot.print[0].y), tip = avatar.tip_ahead[side] * size;
        const double hangs = foot.planted || tip <= 0 ? 0.0 : std::asin(std::clamp((ball_height - toes_clear * size) / tip, 0.0, 1.0));
        const double flat = std::clamp(pitch - hangs, 0.0, avatar.toes_bend_most(side));
        world[first + 3] = {about_up(foot.yaw) * about_side(pitch - flat), ankle + foot_turn * (rest_toe - rest_ankle) * size};
    }

    void write(const Avatar& avatar, const Place& skeleton, double size, const Place world[BONES])
    {
        Place in_skeleton[BONES];
        const Turn back = skeleton.turn.transposed();
        for (int bone = 0; bone < BONES; bone++)
        {
            const Avatar::Rest& rest = avatar.bones[bone];
            if (!rest.there)
                continue;
            in_skeleton[bone] = {back * world[bone].turn * rest.place.turn, back * (world[bone].at - skeleton.at) * (1.0 / size)};
            const Place parent = rest.above < 0 ? rest.between : in_skeleton[rest.above] * rest.between;
            out[bone] = inverse(parent) * in_skeleton[bone];
        }
    }
};
} // namespace walking_legs
