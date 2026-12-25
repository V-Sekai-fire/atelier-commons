// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Two sets of motions for the same body, clip by clip: the torque left over, the help at the pelvis, and how far the worst
// part is from the clip. It says where the second set is over a limit of live_body_test.cpp.
//   compare body.mjb OLD.bin NEW.bin walk.clips [LONGEST]     LONGEST: leave out clips of more frames
#define main live_body_test_main
#include "../native/live_body_test.cpp"
#undef main

int main(int argc, char** argv) {
	if (argc < 5) {
		std::fprintf(stderr, "compare body.mjb OLD.bin NEW.bin walk.clips [LONGEST]\n");
		return 2;
	}
	Files before{ read(argv[1]), read(argv[2]), read(argv[4]), {} };
	Files after{ read(argv[1]), read(argv[3]), read(argv[4]), {} };
	before.walk = after.walk = walk_clips::read(before.clips.data(), before.clips.size());
	const int longest = argc > 5 ? std::atoi(argv[5]) : 1 << 30;
	std::printf("%-20s %-28s %-28s\n", "clip", "old torque/pelvis/apart", "new torque/pelvis/apart");
	for (const walk_clips::Clip& clip : after.walk) {
		if (clip.frames > longest) {
			continue;
		}
		const Outcome was = compute(before, clip.name.c_str());
		const Outcome is = compute(after, clip.name.c_str());
		const bool within = is.torque_off <= TORQUE_OFF && is.pelvis <= PELVIS_HELP && is.apart <= PART_APART;
		std::printf("%-20s %5.1f%% %4.0f%% %4.0f mm       %5.1f%% %4.0f%% %4.0f mm %s\n", clip.name.c_str(),
				was.torque_off * 100, was.pelvis * 100, was.apart * 1e3, is.torque_off * 100, is.pelvis * 100, is.apart * 1e3,
				within ? "" : "OVER A LIMIT");
		std::fflush(stdout);
	}
	return 0;
}
