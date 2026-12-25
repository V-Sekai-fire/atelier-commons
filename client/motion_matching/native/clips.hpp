// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// The clips of the walk in one small file. A clip here is a clip of interactor-motion-matching-guest with the joints
// that neither the matcher nor the legs read taken out, and what is left in 16-bit integers. pack_clips.cpp writes the
// file, motion_matching_extension.cpp reads it. Standard library only, so that a sandbox guest can read it too.
//
//   "WALKCLP2", then 32-bit integers: clips, joints
//   a clip: a 32-byte name, then 32-bit: frames, frames a second (float), loop, height of a planted ankle (float),
//           height of a planted toe joint (float), length of an arm to the wrist (float); then its frames
//   a frame: the hips' place in the world (3 floats); the head and the hands from the hips, in the hips' frame
//           (3 x 3 integers of 1/8192 m); for every joint that turns, the first two rows of its rotation from its
//           parent (6 integers of 1/32767);
//           for the left arm and the right, from the hips and in their frame: the shoulder joint (3 integers of 1/8192 m), the way
//           the fingers point and, square to it, the way the thumb does (6 integers of 1/32767). The matcher does not see these.
//   after the frames, for every leg joint, its place in its parent (3 floats), the same in every frame
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace walk_clips
{
// A parent comes before its children. The matcher finds a hand as the chain on the trunk that holds no foot, so the
// hands hang from the hips; the head does too, and none of the three turns.
enum Joint { HIPS, HEAD, LEFT_HAND, RIGHT_HAND, LEFT_LEG, LEFT_SHIN, LEFT_FOOT, LEFT_TOE, RIGHT_LEG, RIGHT_SHIN, RIGHT_FOOT, RIGHT_TOE, JOINTS };
inline const char* const joint_names[JOINTS] = {"Hips", "Head", "LeftHand", "RightHand", "LeftLeg", "LeftShin", "LeftFoot", "LeftToeBase",
    "RightLeg", "RightShin", "RightFoot", "RightToeBase"};
constexpr int32_t joint_parents[JOINTS] = {-1, 0, 0, 0, 0, 4, 5, 6, 0, 8, 9, 10};
constexpr int turning[] = {HIPS, LEFT_LEG, LEFT_SHIN, LEFT_FOOT, LEFT_TOE, RIGHT_LEG, RIGHT_SHIN, RIGHT_FOOT, RIGHT_TOE};
constexpr size_t frame_bytes = 12 + 3 * 6 + 9 * 12 + 2 * 18;
constexpr float place_unit = 8192.0f, turn_unit = 32767.0f;

struct Clip
{
    std::string name;
    int32_t frames = 0;
    float rate = 60;
    int32_t loop = 0;
    float ankle_height = 0, toe_height = 0, arm_length = 0;
    std::vector<float> arms; // a frame, an arm: the shoulder, the fingers, the thumb; 3 numbers each
    std::vector<float> transforms; // a frame, a joint: the rotation from its parent by rows, then its place in it
};

// Makes the rows of a rotation out of its first two: the first is kept, the second is squared to it.
inline void square_rows(float* m)
{
    const float a = 1.0f / std::sqrt(m[0] * m[0] + m[1] * m[1] + m[2] * m[2]);
    for (int k = 0; k < 3; k++)
        m[k] *= a;
    const float along = m[0] * m[3] + m[1] * m[4] + m[2] * m[5];
    for (int k = 0; k < 3; k++)
        m[3 + k] -= along * m[k];
    const float b = 1.0f / std::sqrt(m[3] * m[3] + m[4] * m[4] + m[5] * m[5]);
    for (int k = 0; k < 3; k++)
        m[3 + k] *= b;
    m[6] = m[1] * m[5] - m[2] * m[4];
    m[7] = m[2] * m[3] - m[0] * m[5];
    m[8] = m[0] * m[4] - m[1] * m[3];
}

inline std::vector<uint8_t> write(const std::vector<Clip>& clips)
{
    std::vector<uint8_t> out;
    const auto put = [&](const void* from, size_t size) {
        const uint8_t* bytes = static_cast<const uint8_t*>(from);
        out.insert(out.end(), bytes, bytes + size);
    };
    const auto put_integer = [&](float value, float unit) {
        const int16_t whole = (int16_t)std::clamp(std::lround(value * unit), -32767L, 32767L);
        put(&whole, 2);
    };
    const int32_t counts[] = {(int32_t)clips.size(), JOINTS};
    put("WALKCLP2", 8);
    put(counts, 8);
    for (const Clip& clip : clips)
    {
        char name[32] = {};
        std::memcpy(name, clip.name.data(), std::min<size_t>(clip.name.size(), 31));
        put(name, 32);
        put(&clip.frames, 4);
        put(&clip.rate, 4);
        put(&clip.loop, 4);
        put(&clip.ankle_height, 4);
        put(&clip.toe_height, 4);
        put(&clip.arm_length, 4);
        for (int frame = 0; frame < clip.frames; frame++)
        {
            const float* joints = &clip.transforms[(size_t)frame * JOINTS * 12];
            put(joints + 9, 12);
            for (int joint = HEAD; joint <= RIGHT_HAND; joint++)
                for (int k = 9; k < 12; k++)
                    put_integer(joints[joint * 12 + k], place_unit);
            for (const int joint : turning)
                for (int k = 0; k < 6; k++)
                    put_integer(joints[joint * 12 + k], turn_unit);
            for (int k = 0; k < 18; k++)
                put_integer(clip.arms[(size_t)frame * 18 + (size_t)k], k % 9 < 3 ? place_unit : turn_unit);
        }
        for (int joint = LEFT_LEG; joint < JOINTS; joint++)
            put(&clip.transforms[(size_t)joint * 12 + 9], 12);
    }
    return out;
}

// No clips when the bytes are not such a file.
inline std::vector<Clip> read(const uint8_t* bytes, size_t size)
{
    std::vector<Clip> clips;
    size_t at = 0;
    bool whole = true;
    const auto get = [&](void* to, size_t count) {
        whole = whole && count <= size - at;
        if (whole)
        {
            std::memcpy(to, bytes + at, count);
            at += count;
        }
    };
    char magic[8] = {};
    int32_t counts[2] = {};
    get(magic, 8);
    get(counts, 8);
    if (!whole || std::memcmp(magic, "WALKCLP2", 8) != 0 || counts[1] != JOINTS || counts[0] < 0)
        return {};
    for (int32_t index = 0; index < counts[0] && whole; index++)
    {
        Clip clip;
        char name[33] = {};
        get(name, 32);
        clip.name = name;
        get(&clip.frames, 4);
        get(&clip.rate, 4);
        get(&clip.loop, 4);
        get(&clip.ankle_height, 4);
        get(&clip.toe_height, 4);
        get(&clip.arm_length, 4);
        if (!whole || clip.frames < 1 || (size_t)clip.frames > (size - at) / frame_bytes)
            return {};
        clip.arms.assign((size_t)clip.frames * 18, 0.0f);
        clip.transforms.assign((size_t)clip.frames * JOINTS * 12, 0.0f);
        for (int frame = 0; frame < clip.frames; frame++)
        {
            float* joints = &clip.transforms[(size_t)frame * JOINTS * 12];
            int16_t places[9], turns[54], arms[18];
            get(joints + 9, 12);
            get(places, sizeof places);
            get(turns, sizeof turns);
            get(arms, sizeof arms);
            for (int k = 0; k < 18; k++)
                clip.arms[(size_t)frame * 18 + (size_t)k] = (float)arms[k] / (k % 9 < 3 ? place_unit : turn_unit);
            for (int joint = HEAD; joint <= RIGHT_HAND; joint++)
            {
                joints[joint * 12] = joints[joint * 12 + 4] = joints[joint * 12 + 8] = 1.0f;
                for (int k = 0; k < 3; k++)
                    joints[joint * 12 + 9 + k] = (float)places[(joint - HEAD) * 3 + k] / place_unit;
            }
            for (int k = 0; k < 9; k++)
            {
                float* turn = joints + turning[k] * 12;
                for (int n = 0; n < 6; n++)
                    turn[n] = (float)turns[k * 6 + n] / turn_unit;
                square_rows(turn);
            }
        }
        for (int joint = LEFT_LEG; joint < JOINTS; joint++)
        {
            float place[3] = {};
            get(place, 12);
            for (int frame = 0; frame < clip.frames; frame++)
                std::memcpy(&clip.transforms[((size_t)frame * JOINTS + (size_t)joint) * 12 + 9], place, 12);
        }
        clips.push_back(std::move(clip));
    }
    return whole ? clips : std::vector<Clip>{};
}

// Where every joint of a frame is in the clip's own space: a rotation by rows and a place, 12 numbers a joint.
inline void place_joints(const float* local, float* world)
{
    for (int joint = 0; joint < JOINTS; joint++, local += 12)
    {
        float* out = world + joint * 12;
        if (joint_parents[joint] < 0)
        {
            std::memcpy(out, local, 12 * sizeof(float));
            continue;
        }
        const float* parent = world + joint_parents[joint] * 12;
        for (int row = 0; row < 3; row++)
        {
            const float* p = parent + row * 3;
            for (int column = 0; column < 3; column++)
                out[row * 3 + column] = p[0] * local[column] + p[1] * local[3 + column] + p[2] * local[6 + column];
            out[9 + row] = parent[9 + row] + p[0] * local[9] + p[1] * local[10] + p[2] * local[11];
        }
    }
}

// The same between two frames, at a time in seconds. The rows are mixed and squared again.
inline void pose_at(const Clip& clip, float time, float* world)
{
    const float at = std::clamp(time * clip.rate, 0.0f, (float)(clip.frames - 1));
    const int first = (int)at, second = std::min(first + 1, clip.frames - 1);
    const float share = at - (float)first;
    float local[JOINTS * 12];
    const float* a = &clip.transforms[(size_t)first * JOINTS * 12];
    const float* b = &clip.transforms[(size_t)second * JOINTS * 12];
    for (int k = 0; k < JOINTS * 12; k++)
        local[k] = a[k] + (b[k] - a[k]) * share;
    for (int joint = 0; joint < JOINTS; joint++)
        square_rows(local + joint * 12);
    place_joints(local, world);
}

// The arms between two frames, as Clip::arms has them.
inline void arms_at(const Clip& clip, float time, float* arms)
{
    const float at = std::clamp(time * clip.rate, 0.0f, (float)(clip.frames - 1));
    const int first = (int)at, second = std::min(first + 1, clip.frames - 1);
    const float share = at - (float)first;
    for (int k = 0; k < 18; k++)
    {
        const float a = clip.arms[(size_t)first * 18 + (size_t)k], b = clip.arms[(size_t)second * 18 + (size_t)k];
        arms[k] = a + (b - a) * share;
    }
}
} // namespace walk_clips
