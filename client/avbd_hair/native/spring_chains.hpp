// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// The spring bones of a VRM file, stepped as VRMC_springBone 1.0 says, at STEPS a second whatever the frame rate. The
// format has the drag act once a step and not by the second, so a file moves differently at every frame rate where a
// step is a frame; files are made and looked at with 60 frames a second. What carries the chains and the colliders is
// taken at the moment of each step, between the last frame and this one, and what is shown is the turn of each joint
// between the last two steps. Places are metres of the model as its file has it, in a frame that does not turn.
#pragma once
#include <algorithm>
#include <cmath>
#include <vector>

namespace spring_chains
{
constexpr double STEPS = 60;
// After a frame longer than LONGEST seconds, or one in which every bone went further than JUMP metres or turned by more
// than JUMP_TURN radians, somebody was put somewhere else: the chains hang still there at once. One bone alone that
// jumps is not that. LONGEST also bounds the steps of one frame.
constexpr double LONGEST = 0.25, JUMP = 0.5, JUMP_TURN = 0.5;
constexpr int SETTLING_STEPS = 24;
constexpr double SETTLING_SECONDS = 0.1;

struct Vector
{
    double x = 0, y = 0, z = 0;
    Vector operator+(Vector o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vector operator-(Vector o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vector operator*(double s) const { return {x * s, y * s, z * s}; }
    double dot(Vector o) const { return x * o.x + y * o.y + z * o.z; }
    Vector cross(Vector o) const { return {y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x}; }
    double length() const { return std::sqrt(dot(*this)); }
    Vector unit() const
    {
        const double long_ = length();
        return long_ > 0 ? *this * (1 / long_) : Vector{0, 0, 0};
    }
};
struct Turn
{
    double x = 0, y = 0, z = 0, w = 1;
    Turn operator*(Turn o) const
    {
        return {w * o.x + x * o.w + y * o.z - z * o.y, w * o.y - x * o.z + y * o.w + z * o.x, w * o.z + x * o.y - y * o.x + z * o.w,
            w * o.w - x * o.x - y * o.y - z * o.z};
    }
    Turn back() const { return {-x, -y, -z, w}; }
    Vector operator*(Vector v) const
    {
        const Vector q{x, y, z}, t = q.cross(v) * 2;
        return v + t * w + q.cross(t);
    }
    Turn unit() const
    {
        const double s = 1 / std::sqrt(x * x + y * y + z * z + w * w);
        return {x * s, y * s, z * s, w * s};
    }
    // The way between two turns by the shorter arc. They are a step apart, so the straight line will do.
    Turn towards(Turn o, double share) const
    {
        const double sign = x * o.x + y * o.y + z * o.z + w * o.w < 0 ? -share : share, rest = 1 - share;
        return Turn{x * rest + o.x * sign, y * rest + o.y * sign, z * rest + o.z * sign, w * rest + o.w * sign}.unit();
    }
};
inline Turn arc(Vector from, Vector to)
{
    const double along = from.dot(to);
    if (along < -0.999999)
    {
        const Vector aside = from.cross(std::fabs(from.x) < 0.9 ? Vector{1, 0, 0} : Vector{0, 1, 0}).unit();
        return {aside.x, aside.y, aside.z, 0};
    }
    const Vector axis = from.cross(to);
    return Turn{axis.x, axis.y, axis.z, 1 + along}.unit();
}
struct Pose
{
    Turn turn;
    Vector place;
    Vector operator*(Vector v) const { return turn * v + place; }
};

struct Joint
{
    // The joint before it in its chain, or -1 and the bone that carries the chain. The centre is a bone or -1.
    int before, carrier, center, first_collider, colliders;
    Vector at;
    Turn rest;
    Vector tail;
    double stiffness, drag, radius;
    Vector gravity;
};
struct Collider
{
    int bone;
    Vector from, to;
    double radius, radius_to;
};

struct Chains
{
    std::vector<Joint> joints;
    std::vector<Collider> colliders;
    std::vector<int> lists;
    int bones = 0;

    // The poses of the bones as of the last frame, and as of the last step.
    std::vector<Pose> last, stepped;
    std::vector<Pose> now;
    std::vector<Vector> tails, tails_before;
    std::vector<Turn> turns, turns_before;
    double left_over = 0;
    bool stands = false;

    void stand(const std::vector<Pose>& poses)
    {
        now.resize(joints.size());
        tails.resize(joints.size());
        turns.resize(joints.size());
        for (size_t k = 0; k < joints.size(); k++)
        {
            const Joint& joint = joints[k];
            const Pose& holds = joint.before < 0 ? poses[(size_t)joint.carrier] : now[(size_t)joint.before];
            now[k] = {holds.turn * joint.rest, holds * joint.at};
            tails[k] = now[k] * joint.tail;
            turns[k] = joint.rest;
        }
        last = stepped = poses;
        // Without swing a chain creeps to where it hangs, which the drag has no part in.
        for (int count = 0; count < SETTLING_STEPS; count++)
        {
            tails_before = tails;
            step(poses, SETTLING_SECONDS);
        }
        tails_before = tails;
        turns_before = turns;
        left_over = 0;
        stands = true;
    }

    void step(const std::vector<Pose>& poses, double seconds = 1 / STEPS)
    {
        turns_before = turns;
        for (size_t k = 0; k < joints.size(); k++)
        {
            const Joint& joint = joints[k];
            const Pose& holds = joint.before < 0 ? poses[(size_t)joint.carrier] : now[(size_t)joint.before];
            const Vector head = holds * joint.at;
            const Turn rest = holds.turn * joint.rest;
            const double length = joint.tail.length();
            const Vector along = rest * joint.tail.unit();
            Vector tail = tails[k], before = tails_before[k];
            if (joint.center >= 0)
            {
                // The swing is counted against the centre: what moves with it is not felt.
                const Pose &was = stepped[(size_t)joint.center], &is = poses[(size_t)joint.center];
                tail = is * (was.turn.back() * (tail - was.place));
                before = is * (was.turn.back() * (before - was.place));
            }
            Vector next = tail + (tail - before) * (1 - joint.drag) + along * (joint.stiffness * seconds) + joint.gravity * seconds;
            next = head + (next - head).unit() * length;
            for (int at = joint.first_collider; at < joint.first_collider + joint.colliders; at++)
            {
                const Collider& collider = colliders[(size_t)lists[(size_t)at]];
                const Pose& pose = poses[(size_t)collider.bone];
                const Vector from = pose * collider.from, axis = pose * collider.to - from;
                const double long_ = axis.dot(axis), share = long_ > 0 ? std::clamp((next - from).dot(axis) / long_, 0.0, 1.0) : 0;
                const Vector middle = from + axis * share, away = next - middle;
                const double apart = joint.radius + collider.radius + (collider.radius_to - collider.radius) * share;
                if (away.dot(away) < apart * apart)
                    next = head + (middle + away.unit() * apart - head).unit() * length;
            }
            tails_before[k] = tail;
            tails[k] = next;
            now[k] = {arc(along, (next - head).unit()) * rest, head};
            turns[k] = (holds.turn.back() * now[k].turn).unit();
        }
        stepped = poses;
    }

    void frame(const std::vector<Pose>& poses, double seconds)
    {
        bool went = stands, turned = stands;
        for (size_t k = 0; k < poses.size() && stands; k++)
        {
            const Turn way = last[k].turn.back() * poses[k].turn;
            went = went && (poses[k].place - last[k].place).length() > JUMP;
            turned = turned && 2 * std::acos(std::min(std::fabs(way.w), 1.0)) > JUMP_TURN;
        }
        if (!stands || seconds > LONGEST || went || turned)
            return stand(poses);
        if (seconds <= 0)
            return;
        std::vector<Pose> then(poses.size());
        const double length = 1 / STEPS, before = left_over;
        left_over += seconds;
        // The slack keeps 60 frames a second at one step each.
        for (int count = 1; left_over >= length - 1e-9; count++)
        {
            left_over = std::max(left_over - length, 0.0);
            const double share = std::clamp((count * length - before) / seconds, 0.0, 1.0);
            for (size_t k = 0; k < poses.size(); k++)
                then[k] = {last[k].turn.towards(poses[k].turn, share), last[k].place + (poses[k].place - last[k].place) * share};
            step(then);
        }
        last = poses;
    }

    Turn shown(size_t joint) const { return turns_before[joint].towards(turns[joint], std::min(left_over * STEPS, 1.0)); }
};

// How many joints, colliders, entries of the joints' lists of colliders, and bones that carry. Then for each joint its
// before, carrier, center, first_collider and colliders; for each collider its bone; the entries. Reals: for each joint
// at, rest, tail, stiffness, drag, radius and gravity; for each collider from, to, radius and radius_to. Chains without a
// joint when anything in it does not fit.
inline Chains read(const std::vector<int>& integers, const std::vector<double>& reals)
{
    if (integers.size() < 4 || integers[0] < 0 || integers[1] < 0 || integers[2] < 0)
        return {};
    const size_t joints = (size_t)integers[0], colliders = (size_t)integers[1], entries = (size_t)integers[2];
    const int bones = integers[3];
    if (integers.size() != 4 + 5 * joints + colliders + entries || reals.size() != 16 * joints + 8 * colliders)
        return {};
    const int* from = integers.data() + 4;
    const double* real = reals.data();
    Chains made;
    made.bones = bones;
    const auto known = [&](int bone) { return bone >= 0 && bone < bones; };
    for (size_t k = 0; k < joints; k++, from += 5, real += 16)
    {
        const bool good = from[0] < (int)k && (from[0] >= 0 || known(from[1])) && from[2] < bones && from[3] >= 0 && from[4] >= 0
            && (size_t)from[3] + (size_t)from[4] <= entries;
        if (!good)
            return {};
        made.joints.push_back({from[0], from[1], from[2], from[3], from[4], {real[0], real[1], real[2]}, {real[3], real[4], real[5], real[6]},
            {real[7], real[8], real[9]}, real[10], real[11], real[12], {real[13], real[14], real[15]}});
    }
    for (size_t k = 0; k < colliders; k++, from++, real += 8)
    {
        if (!known(*from))
            return {};
        made.colliders.push_back({*from, {real[0], real[1], real[2]}, {real[3], real[4], real[5]}, real[6], real[7]});
    }
    for (size_t k = 0; k < entries; k++, from++)
    {
        if (*from < 0 || (size_t)*from >= colliders)
            return {};
        made.lists.push_back(*from);
    }
    return made;
}
} // namespace spring_chains
