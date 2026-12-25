# Whose the muscles are

| File | Made from | Licence |
| --- | --- | --- |
| `mujoco.dll`, `libmujoco.so.3.4.0` | MuJoCo 3.4.0, copyright DeepMind Technologies Limited, unchanged | Apache-2.0, `LICENSE.mujoco.txt`; what is in it, `THIRD_PARTY_NOTICES.mujoco.txt` |
| `body.mjb` | MS-Human-700 of the LNS Group, from the [MuJoCo Menagerie](https://github.com/google-deepmind/mujoco_menagerie) at commit `0b8773ab17a2472e819ac366cd9f73d4df352435` | Apache-2.0, `LICENSE.ms_human_700.txt` |
| `muscle_motions.bin` | The clips of the walk, from [interactor-motion-matching-guest](https://github.com/V-Sekai-fire/interactor-motion-matching-guest) at commit `2ec81273d0f361df4c03240e0388394ac6c3c4d7` | As `LICENSES_OF_THE_CLIPS.md` has it: output of NVIDIA's Kimodo-SOMA-RP-v1.1, whose model is under the NVIDIA Open Model License, and motion capture of the Open 3D Engine, Apache-2.0 OR MIT |
| The engine's C interface | godot-cpp | MIT |

`body.mjb` was changed from MS-Human-700: the six joints of the pelvis are one free joint, a floor was added, and the
meshes and the shapes that no muscle wraps around and no foot stands on were taken out (`make_body.cpp`).

`muscle_motions.bin` was changed from the clips: they were put on that skeleton, a hundred frames a second, and smoothed
(`make_motions.cpp`). Which joint of the clips goes with which bone was decided for that program from the two skeletons'
own names and places, and from no other body model.
