# Whose the walk is

`walk.clips` and the two libraries beside it are made from
[interactor-motion-matching-guest](https://github.com/V-Sekai-fire/interactor-motion-matching-guest) at commit
`2ec81273d0f361df4c03240e0388394ac6c3c4d7`. Its citation file is beside this one and names every source.

| Part | Licence |
| --- | --- |
| The controller, a port of godot-motion-matching by Guilherme Sousa and contributors | MIT |
| Clips `crouching_1`, `turn_on_spot_1`, `walk_1` and `walk_stop_turn_1`: motion capture of the MotionMatching gem of the Open 3D Engine, copyright Contributors to the Open 3D Engine Project | Apache-2.0 OR MIT |
| All other clips: output of Kimodo-SOMA-RP-v1.1, a model of NVIDIA. No person was recorded | The model is under the NVIDIA Open Model License, under which NVIDIA claims no ownership of its output |
| The engine's C interface, from godot-cpp | MIT |

Every clip was changed: the joints that the legs do not need were taken out, and the numbers were rounded to 16 bits.
