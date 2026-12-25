// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Writes the file of clips.hpp from clip directories of interactor-motion-matching-guest (skeleton.txt, parents.txt,
// transforms.f32, and loop.txt in a loop), and beside it the same clips as directories again, read back from that
// file: the pinned repository's own test runs on those, so it and the client's controller have the same numbers.
//   pack_clips OUT.clips OUT_DIRECTORY CLIP_DIRECTORY...
#include "clips.hpp"
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <sstream>

using namespace walk_clips;

namespace
{
std::string read_text(const std::filesystem::path& path)
{
    std::ifstream file(path, std::ios::binary);
    return {std::istreambuf_iterator<char>(file), {}};
}

float tenth_percentile(std::vector<float> values)
{
    std::sort(values.begin(), values.end());
    return values[values.size() / 10];
}

bool load(const std::filesystem::path& directory, Clip& clip)
{
    std::istringstream skeleton(read_text(directory / "skeleton.txt")), parents_text(read_text(directory / "parents.txt"));
    const std::string bytes = read_text(directory / "transforms.f32");
    std::vector<std::string> names;
    std::vector<int> parents;
    std::string line;
    size_t joints = 0;
    while (std::getline(skeleton, line))
    {
        if (joints > 0 && names.size() < joints)
            names.push_back(line);
        else if (std::sscanf(line.c_str(), "frames %d fps %f joints %zu", &clip.frames, &clip.rate, &joints) == 3)
            continue;
    }
    for (int parent = 0; parents_text >> parent;)
        parents.push_back(parent);
    if (joints == 0 || names.size() != joints || parents.size() != joints || bytes.size() != (size_t)clip.frames * joints * 48)
        return false;
    int source[JOINTS];
    for (int joint = 0; joint < JOINTS; joint++)
    {
        const std::vector<std::string>::iterator found = std::find(names.begin(), names.end(), joint_names[joint]);
        if (found == names.end())
            return false;
        source[joint] = (int)(found - names.begin());
    }
    clip.name = directory.filename().string();
    clip.loop = std::filesystem::exists(directory / "loop.txt");
    clip.transforms.assign((size_t)clip.frames * JOINTS * 12, 0.0f);
    std::vector<float> local(joints * 12), world(joints * 12), ankles, toes;
    for (int frame = 0; frame < clip.frames; frame++)
    {
        std::memcpy(local.data(), bytes.data() + (size_t)frame * joints * 48, joints * 48);
        for (size_t joint = 0; joint < joints; joint++)
        {
            const float* in = &local[joint * 12];
            float* out = &world[joint * 12];
            if (parents[joint] < 0)
            {
                std::memcpy(out, in, 48);
                continue;
            }
            const float* parent = &world[(size_t)parents[joint] * 12];
            for (int row = 0; row < 3; row++)
            {
                const float* p = parent + row * 3;
                for (int column = 0; column < 3; column++)
                    out[row * 3 + column] = p[0] * in[column] + p[1] * in[3 + column] + p[2] * in[6 + column];
                out[9 + row] = parent[9 + row] + p[0] * in[9] + p[1] * in[10] + p[2] * in[11];
            }
        }
        float* to = &clip.transforms[(size_t)frame * JOINTS * 12];
        const float* hips = &world[(size_t)source[HIPS] * 12];
        for (int joint = 0; joint < JOINTS; joint++)
        {
            float* out = to + joint * 12;
            if (joint >= HEAD && joint <= RIGHT_HAND)
            {
                const float* place = &world[(size_t)source[joint] * 12 + 9];
                out[0] = out[4] = out[8] = 1.0f;
                for (int k = 0; k < 3; k++)
                    out[9 + k] = hips[k] * (place[0] - hips[9]) + hips[3 + k] * (place[1] - hips[10]) + hips[6 + k] * (place[2] - hips[11]);
            }
            else
                std::memcpy(out, &local[(size_t)source[joint] * 12], 48);
        }
        ankles.push_back(std::min(world[(size_t)source[LEFT_FOOT] * 12 + 10], world[(size_t)source[RIGHT_FOOT] * 12 + 10]));
        toes.push_back(std::min(world[(size_t)source[LEFT_TOE] * 12 + 10], world[(size_t)source[RIGHT_TOE] * 12 + 10]));
    }
    clip.ankle_height = tenth_percentile(ankles);
    clip.toe_height = tenth_percentile(toes);
    return true;
}
// How far a joint jumps when a loop goes on from its frame `last` to its first: from the hips and as they face, the farthest.
float seam(const Clip& clip, int last)
{
    float worlds[2][JOINTS * 12], farthest = 0;
    for (int k = 0; k < 2; k++)
        place_joints(&clip.transforms[(size_t)(k == 0 ? 0 : last) * JOINTS * 12], worlds[k]);
    for (int joint = 0; joint < JOINTS; joint++)
    {
        float places[2][3];
        for (int k = 0; k < 2; k++)
        {
            const float *world = worlds[k], *place = world + joint * 12 + 9;
            const float x = world[2], z = world[8], size = std::max(std::hypot(x, z), 1e-6f), right = place[0] - world[9], ahead = place[2] - world[11];
            places[k][0] = (right * z - ahead * x) / size;
            places[k][1] = place[1];
            places[k][2] = (right * x + ahead * z) / size;
        }
        farthest = std::max(farthest, std::hypot(places[0][0] - places[1][0], places[0][1] - places[1][1], places[0][2] - places[1][2]));
    }
    return farthest;
}
} // namespace

int main(int count, char** arguments)
{
    if (count < 4)
        return 2;
    std::vector<Clip> clips;
    for (int k = 3; k < count; k++)
    {
        Clip clip;
        if (!load(arguments[k], clip))
        {
            std::fprintf(stderr, "not a clip: %s\n", arguments[k]);
            return 1;
        }
        if (clip.loop)
        {
            // The last frame of a loop has to be the first, moved on: where the pose comes again a frame earlier it ends there.
            const int had = clip.frames;
            int last = had - 1;
            for (int frame = had - 2; frame >= had - 4 && frame > 1; frame--)
                if (seam(clip, frame) < seam(clip, last))
                    last = frame;
            const float jumped = seam(clip, had - 1);
            clip.frames = last + 1;
            clip.transforms.resize((size_t)clip.frames * JOINTS * 12);
            std::printf("%-24s a joint jumps %.4f m where the loop begins again, %.4f m before %d frames were cut\n", clip.name.c_str(), (double)seam(clip, last), (double)jumped, had - clip.frames);
            if (seam(clip, last) > 0.005f)
                return 1;
        }
        clips.push_back(std::move(clip));
    }
    const std::vector<uint8_t> packed = write(clips);
    std::ofstream(arguments[1], std::ios::binary).write(reinterpret_cast<const char*>(packed.data()), (std::streamsize)packed.size());
    const std::vector<Clip> again = read(packed.data(), packed.size());
    if (again.size() != clips.size())
        return 1;
    float turned = 0, moved = 0, frames = 0;
    for (size_t index = 0; index < clips.size(); index++)
    {
        const Clip& clip = again[index];
        for (int frame = 0; frame < clip.frames; frame++)
        {
            float before[JOINTS * 12], after[JOINTS * 12];
            place_joints(&clips[index].transforms[(size_t)frame * JOINTS * 12], before);
            place_joints(&clip.transforms[(size_t)frame * JOINTS * 12], after);
            for (int k = 0; k < JOINTS * 12; k++)
                (k % 12 < 9 ? turned : moved) = std::max(k % 12 < 9 ? turned : moved, std::fabs(before[k] - after[k]));
        }
        frames += (float)clip.frames;
        const std::filesystem::path directory = std::filesystem::path(arguments[2]) / clip.name;
        std::filesystem::create_directories(directory);
        std::ofstream skeleton(directory / "skeleton.txt"), parents(directory / "parents.txt");
        skeleton << "model walk_clips\nprompt none\nframes " << clip.frames << " fps " << clip.rate << " joints " << (int)JOINTS << "\n";
        for (int joint = 0; joint < JOINTS; joint++)
        {
            skeleton << joint_names[joint] << "\n";
            parents << joint_parents[joint] << "\n";
        }
        if (clip.loop)
            std::ofstream(directory / "loop.txt") << "loop\n";
        std::ofstream(directory / "transforms.f32", std::ios::binary)
            .write(reinterpret_cast<const char*>(clip.transforms.data()), (std::streamsize)(clip.transforms.size() * 4));
        std::printf("%-24s %5d frames%s, a planted ankle at %.3f m, a toe joint at %.3f m\n", clip.name.c_str(), clip.frames,
            clip.loop ? ", a loop" : "", (double)clip.ankle_height, (double)clip.toe_height);
    }
    std::printf("PACKED %zu clips, %.0f frames, %zu bytes; at most %.5f m and %.6f of a rotation's entry off\n", clips.size(), (double)frames,
        packed.size(), (double)moved, (double)turned);
    return moved < 0.001f ? 0 : 1;
}
