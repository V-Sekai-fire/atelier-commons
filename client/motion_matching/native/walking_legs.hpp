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
    static constexpr double crouches_under = 0.80, stands_over = 0.86;

    Vector stand; // the point the body stands over
    Vector stand_velocity;
    double yaw = 0; // the way the body faces
    bool moving = false, turning = false, crouched = false, known = false;
    double slow_for = 0;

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
        if (moving && slow_for > stops_after)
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
        const double turn = wrapped(frame.head_yaw - yaw);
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
    // Joint ranges, in radians.
    double knee_most = 2.4, ankle_up_most = 0.52, ankle_down_most = 0.68, toe_most = 0.5;

    double leg() const
    {
        return length(bones[LEFT_SHIN].place.at - bones[LEFT_LEG].place.at) + length(bones[LEFT_FOOT].place.at - bones[LEFT_SHIN].place.at);
    }
};

struct Foot
{
    // As shown: the ankle, the way it points and how far its heel is up.
    Vector ankle;
    double yaw = 0, pitch = 0;
    bool planted = false;
    int pivot = 0; // the part of the sole that is down: 0 the heel, 1 the ball
    Vector lock; // where that is, on the floor
    // Where the foot was let go, from where the pose has it, and how long ago.
    Vector carry;
    double carry_yaw = 0, let_go = 1e9;
    bool steps = false; // a step that is not in the clip, to bring a foot back under the body
    Vector sole_before[2];
    bool known = false;
};

struct Fit
{
    static constexpr double low = 0.06, slow = 0.35, fast = 0.6; // Body.cpp: 0.06 m, and 0.01 m a frame at 30 a second
    static constexpr double reach = 0.997;
    static constexpr double drop_most = 0.14; // of a leg
    static constexpr double heel_behind = 0.36; // of the way from the ankle to the toe joint, behind the ankle
    static constexpr double sole_slack = 0.012, pitch_slack = 4.0 * pi / 180.0; // what a clip's flat foot is off by
    static constexpr double carry_seconds = 0.22;
    static constexpr double stray_most = 0.22; // of a leg, a standing foot from where the pose has it
    static constexpr double stray_yaw_most = 0.7;

    Foot feet[2];
    double pelvis_drop = 0;
    Vector lean; // the hips from under the neck, along the floor
    bool planting = true; // off: a control
    bool started = false;
    Place out[BONES]; // each bone's pose against its parent

    // p_skeleton: where the avatar's skeleton is, its size apart. p_stand: the point the hips are put over.
    void step(const Avatar& avatar, const Pose& pose, const Frame& frame, const Place& skeleton, double size, Vector stand)
    {
        const double seconds = frame.seconds, leg = avatar.leg() * size;
        const Vector neck = skeleton.turn * avatar.bones[NECK].place.at * size + skeleton.at;
        const Vector torso = (avatar.bones[NECK].place.at - avatar.bones[HIPS].place.at) * size;

        // The hips: as far behind the head as the pose has them, and as high as the torso is long.
        const Vector part_hips = pose.to_world(pose.parts[walk_clips::HIPS].at), part_head = pose.to_world(pose.parts[walk_clips::HEAD].at);
        Vector behind{part_hips.x - part_head.x, 0, part_hips.z - part_head.z};
        behind = behind * std::min(1.0, 0.7 * length(torso) / std::max(flat_length(behind), 1e-9));
        const double old = started && !frame.jumped ? left_after(seconds, 0.07) : 0.0;
        lean = lean * old + behind * (1.0 - old);
        Vector hips{stand.x + lean.x, 0, stand.z + lean.z};
        Vector across{hips.x - neck.x, 0, hips.z - neck.z};
        across = across * std::min(1.0, 0.8 * length(torso) / std::max(flat_length(across), 1e-9));
        hips = neck + across;
        hips.y = neck.y - std::sqrt(dot(torso, torso) - dot(across, across));
        const Turn hips_turn = pose.space * pose.parts[walk_clips::HIPS].turn;

        Vector sockets[2];
        for (int side = 0; side < 2; side++)
            sockets[side] = hips_turn * (avatar.bones[LEFT_LEG + 4 * side].place.at - avatar.bones[HIPS].place.at) * size;

        for (int side = 0; side < 2; side++)
            place_foot(avatar, pose, frame, size, leg, side, hips + sockets[side]);
        started = true;

        // Body.cpp: the pelvis drops until a leg reaches its foot. A knee that would bend too far holds it up.
        pelvis_drop = 0;
        double lift = 0;
        for (int side = 0; side < 2; side++)
        {
            const Vector socket = hips + sockets[side];
            const double flat = flat_length(feet[side].ankle - socket);
            const double thigh = segment(avatar, side, 0) * size, shin = segment(avatar, side, 1) * size;
            const double longest = reach * (thigh + shin);
            const double shortest = std::sqrt(thigh * thigh + shin * shin + 2 * thigh * shin * std::cos(avatar.knee_most));
            if (flat < longest)
                pelvis_drop = std::max(pelvis_drop, socket.y - feet[side].ankle.y - std::sqrt(longest * longest - flat * flat));
            if (flat < shortest)
                lift = std::max(lift, feet[side].ankle.y + std::sqrt(shortest * shortest - flat * flat) - socket.y);
        }
        pelvis_drop = std::min(pelvis_drop, drop_most * leg);
        if (lift > 0)
            pelvis_drop = -lift;
        hips.y -= pelvis_drop;

        Place world[BONES];
        world[HIPS] = {hips_turn, hips};
        pose_spine(avatar, skeleton, size, neck, world);
        for (int side = 0; side < 2; side++)
            solve_leg(avatar, pose, size, side, hips + sockets[side], world);
        write(avatar, skeleton, size, world);
    }

    static double segment(const Avatar& avatar, int side, int which)
    {
        const int bone = LEFT_LEG + 4 * side + which;
        return length(avatar.bones[bone + 1].place.at - avatar.bones[bone].place.at);
    }

    // The two parts of the sole that a foot stands on, from its ankle, as it is turned.
    static void sole(const Avatar& avatar, int side, double size, double yaw, double pitch, Vector to[2])
    {
        const Vector ankle = avatar.bones[LEFT_FOOT + 4 * side].place.at;
        const Avatar::Rest& toe = avatar.bones[LEFT_TOE + 4 * side];
        const Vector ahead = toe.there ? toe.place.at - ankle : Vector{0, 0, 1.4 * ankle.y};
        const Turn turn = about_up(yaw) * about_side(pitch);
        to[0] = turn * Vector{0, -ankle.y, -heel_behind * flat_length(ahead)} * size;
        to[1] = turn * Vector{ahead.x, -ankle.y, ahead.z} * size;
    }

    void place_foot(const Avatar& avatar, const Pose& pose, const Frame& frame, double size, double leg, int side, Vector socket)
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

        const Vector ahead = pose.space * (part_ankle.turn * Vector{0, 0, 1});
        const double raw_yaw = std::atan2(ahead.x, ahead.z);
        double pitch = std::asin(std::clamp(-ahead.y, -1.0, 1.0));
        pitch = pitch > 0 ? std::max(0.0, pitch - pitch_slack) : std::min(0.0, pitch + pitch_slack);
        Vector under[2];
        sole(avatar, side, size, raw_yaw, pitch, under);
        Vector raw = pose.to_world(part_ankle.at) + (pose.of_clip ? lean : Vector{});
        raw.y = frame.floor + std::max(0.0, clearance - sole_slack) - std::min(under[0].y, under[1].y);

        if (!foot.known || frame.jumped || !planting)
        {
            foot.known = true;
            foot.planted = false;
            foot.let_go = 1e9;
            foot.ankle = raw;
            foot.yaw = raw_yaw;
            foot.pitch = pitch;
            if (!planting)
                foot.ankle.y = pose.to_world(part_ankle.at).y + avatar.bones[LEFT_FOOT + 4 * side].place.at.y * size - pose.ankle_height * pose.size;
            if (!planting)
                return;
        }
        const double scale = leg / 0.8;
        foot.let_go += frame.seconds;
        foot.lock.y = frame.floor;
        if (foot.steps && foot.let_go >= carry_seconds)
            foot.steps = false;
        const bool rests = clearance < low * scale && (foot.planted ? speed < fast * scale : speed < slow * scale) && !foot.steps;
        if (foot.planted)
        {
            const Vector stray = foot.ankle - raw;
            const bool strayed = flat_length(stray) > stray_most * leg || std::fabs(wrapped(foot.yaw - raw_yaw)) > stray_yaw_most;
            const double drop = needed_drop(avatar, side, size, socket, foot.ankle);
            const Foot& other = feet[1 - side];
            const bool returns = rests && strayed && other.known && (other.planted && !other.steps);
            if (!rests || returns || drop > drop_most * leg)
            {
                foot.planted = false;
                foot.steps = rests;
                foot.carry = foot.ankle - raw;
                foot.carry_yaw = wrapped(foot.yaw - raw_yaw);
                foot.let_go = 0;
            }
        }
        if (!foot.planted)
        {
            const double left = 1.0 - eased(foot.let_go / carry_seconds);
            foot.ankle = raw + foot.carry * left;
            foot.yaw = wrapped(raw_yaw + foot.carry_yaw * left);
            foot.pitch = pitch;
            if (foot.steps)
                foot.ankle.y += 0.07 * leg * std::sin(pi * std::clamp(foot.let_go / carry_seconds, 0.0, 1.0));
            if (rests)
            {
                foot.planted = true;
                foot.let_go = 1e9;
                sole(avatar, side, size, foot.yaw, pitch, under);
                foot.pivot = under[0].y < under[1].y ? 0 : 1;
                foot.lock = foot.ankle + under[foot.pivot];
            }
        }
        if (foot.planted)
        {
            // It rolls from the heel to the ball: what comes down is locked where it comes down.
            sole(avatar, side, size, foot.yaw, pitch, under);
            const int pivot = under[0].y < under[1].y ? 0 : 1;
            if (pivot != foot.pivot)
            {
                Vector before[2];
                sole(avatar, side, size, foot.yaw, foot.pitch, before);
                foot.lock = foot.ankle + before[pivot];
                foot.pivot = pivot;
            }
            foot.lock.y = frame.floor;
            foot.pitch = pitch;
            foot.ankle = foot.lock - under[pivot];
        }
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

    void solve_leg(const Avatar& avatar, const Pose& pose, double size, int side, Vector socket, Place world[BONES])
    {
        Foot& foot = feet[side];
        const int first = LEFT_LEG + 4 * side, part = walk_clips::LEFT_LEG + 4 * side;
        const double thigh = segment(avatar, side, 0) * size, shin = segment(avatar, side, 1) * size;
        // Body.cpp: the knee goes where the pose has it from the middle of the leg, and a little ahead.
        const Vector part_hip = pose.to_world(pose.parts[part].at), part_knee = pose.to_world(pose.parts[part + 1].at);
        const Vector part_foot = pose.to_world(pose.parts[part + 2].at);
        Vector ankle = foot.ankle, knee, normal, along;
        double pitch = foot.pitch;
        for (int again = 0; again < 2; again++)
        {
            const Vector ahead = about_up(foot.yaw) * Vector{0, 0, 1};
            const double shortest = std::sqrt(thigh * thigh + shin * shin + 2 * thigh * shin * std::cos(avatar.knee_most));
            along = unit(ankle - socket, {0, -1, 0});
            const double distance = std::clamp(length(ankle - socket), shortest, reach * (thigh + shin));
            ankle = socket + along * distance;
            Vector pole = part_knee - (part_hip + part_foot) * 0.5 + ahead * 0.05;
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
            Vector before[2], after[2];
            sole(avatar, side, size, foot.yaw, pitch, before);
            sole(avatar, side, size, foot.yaw, pitch + bend - avatar.ankle_up_most, after);
            pitch += bend - avatar.ankle_up_most;
            ankle = foot.ankle + before[1] - after[1];
        }
        const Vector rest_hip = avatar.bones[first].place.at, rest_knee = avatar.bones[first + 1].place.at, rest_ankle = avatar.bones[first + 2].place.at;
        const Vector rest_upper = unit(rest_knee - rest_hip, {0, -1, 0}), rest_lower = unit(rest_ankle - rest_knee, {0, -1, 0});
        world[first] = {bone_frame(unit(knee - socket, along), normal) * bone_frame(rest_upper, {1, 0, 0}).transposed(), socket};
        world[first + 1] = {bone_frame(unit(ankle - knee, along), normal) * bone_frame(rest_lower, {1, 0, 0}).transposed(), knee};
        const Turn foot_turn = about_up(foot.yaw) * about_side(pitch);
        world[first + 2] = {foot_turn, ankle};
        // The toes stay on the floor under a heel that is up, as far as they bend.
        const Vector rest_toe = avatar.bones[first + 3].place.at;
        const double off_floor = std::max(0.0, (foot.planted ? 0.0 : foot.ankle.y - foot.lock.y - rest_ankle.y * size));
        const double flat = std::clamp(pitch, 0.0, avatar.toe_most) * (1.0 - eased((off_floor - 0.05) / 0.08));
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
