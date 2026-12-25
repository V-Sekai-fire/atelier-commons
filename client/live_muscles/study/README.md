# The study behind the live muscles

These scripts chose the body, the motions and the limits of the live muscles. The client doesn't run them. The gate
`live_muscles` makes the shipped files from `../native`, and not from here.

| File | What it does |
| --- | --- |
| `inspect_model.py` | Loads MS-Human-700 as muscle-mimic drives it, and prints what matters of it |
| `bake.py` | Makes the slim body, `baked/body.mjb`, and the smoothed motions, `baked/*.qpos` |
| `shapes.py` | Writes `../muscle_skeleton.tsv` from the body |
| `motions.py` | Packs the motions of the walk's clips into one file |
| `build.sh` | Compiles the solver with its runner, `run` |
| `look.py`, `diff.py`, `film.py` | Read a run: the torque it lacks, how far it is from the clip, and a film of both |
| `compare.cpp` | Sets two files of motions side by side, clip by clip, against the limits of `live_body_test.cpp` |

## Whose the body and the motions are

- **The body** is MS-Human-700, by the [LNS Group](https://lnsgroup.cc/research/MS-Human/) of Tsinghua University, under
  Apache-2.0. The group asks for this citation: Zuo, He, Shao and Sui, "Self model for embodied intelligence", ICRA 2024,
  pages 13062 to 13069.
- **The motions** aren't the group's. They're the 75 clips of
  [interactor-motion-matching-guest](https://github.com/V-Sekai-fire/interactor-motion-matching-guest), put on that body
  at 100 frames a second. By their names, 54 are output of NVIDIA's Kimodo and 21 are motion capture of the Open 3D
  Engine. Their licences are in `../../motion_matching/native/LICENSES_OF_THE_CLIPS.md`.

## To run it

Install the environment with `pixi install` in this folder. `LIVE_MUSCLES` names a folder that holds:

- `musclemimic`: [muscle-mimic](https://github.com/V-Sekai-fire/muscle-mimic), branch `dev/msh700`, at `6f64587`
- `menagerie`: [MuJoCo Menagerie](https://github.com/google-deepmind/mujoco_menagerie) at `0b8773a`
- `clips/msh700-100hz-v2/traj100/`: the motions that `bake.py` reads, one `.npz` for each clip

The clips are a release of `V-Sekai-fire/interactor-muscle-drive`, which is private: `msh700-100hz-v2.tar.zst` of
`v0.0.0-20261103235258-c061f4e11f46`, sha256 `80e1a504d6eee3b2f147f20c7d49d059a8d18b6826d60f1273ad4040ccc7c6b8`. Unpack it
in `clips`. Its notes say that 62 of the 75 clips pass its gates; the crouched walks are among those that don't.

## Checked when it was brought here, 25 December 2026

- `shapes.py` on the kept body gives `../muscle_skeleton.tsv` byte for byte.
- `inspect_model.py` loads the model: 700 muscles, 86 positions, 60.2 kg.
- `compare.cpp` compiles, and for the clips up to 300 frames it gives the figures of the new motions below again.
- `bake.py`, with the clips in place, makes a body, and not the kept one byte for byte, and makes the motions of `walk`, `idle` and `walk_1`.
- `motions.py` lists the clips it would pack; packing wasn't run. `build.sh`, `look.py`, `diff.py` and `film.py` haven't been run
  since their paths became settings.

## What the comparison found

The first motions beside those that `../native/make_motions.cpp` makes. For each: the torque that the muscles leave over,
the help at the pelvis in 100 of the body's weight, and how far the worst part is from the clip. The file of the first
motions wasn't kept, so the left half can't be made again.

```
clip                 old torque/pelvis/apart      new torque/pelvis/apart
crouch_idle            0.1%    0%  132 mm         0.0%    0%  132 mm
crouch_walk           11.5%   10%  124 mm         2.7%   21%  108 mm
crouch_walk_left      11.1%   53%  130 mm         3.6%   64%  116 mm OVER A LIMIT
crouch_walk_right      2.7%   17%  133 mm         1.2%   22%  124 mm
deep_crouch_walk       8.0%   19%  129 mm         2.1%   31%  110 mm OVER A LIMIT
idle                   0.5%    0%  108 mm         0.4%    0%  113 mm
jog                    8.9%  125%  116 mm         5.6%  165%  107 mm OVER A LIMIT
jog_right              6.5%   72%  118 mm         7.6%   84%  103 mm OVER A LIMIT
start_run              7.4%   92%  117 mm         3.8%  114%  106 mm OVER A LIMIT
start_walk             2.0%   12%  104 mm         2.6%   15%  104 mm
stop_run               5.5%   51%  103 mm         5.9%   52%  102 mm OVER A LIMIT
stop_walk              3.3%    7%  114 mm         3.3%   11%  105 mm
turn_left              0.2%    0%  123 mm         0.2%    0%   81 mm
turn_right             0.4%    0%  117 mm         0.9%    4%  109 mm
walk                   1.4%   12%  112 mm         0.9%   15%  105 mm
walk_back              1.4%    6%  130 mm         2.0%    7%  100 mm
walk_circle_left       1.7%   12%  100 mm         1.7%    6%  106 mm
walk_circle_right      1.5%   16%  125 mm         1.2%   15%  107 mm
walk_left              7.5%   14%  125 mm         0.8%    4%   88 mm
walk_right             1.0%   14%  124 mm         0.5%   14%  104 mm
walk_slow              0.5%    1%  100 mm         0.2%    2%  101 mm
walk_to_run            8.7%   95%  119 mm         4.7%   98%  104 mm OVER A LIMIT
run_to_walk            3.7%   46%  120 mm         4.2%   75%  104 mm OVER A LIMIT
turn_on_spot_1         9.3%   20%  111 mm         8.3%   15%  106 mm
walk_1                12.7%   26%  114 mm        10.3%    9%  104 mm OVER A LIMIT
walk_stop_turn_1      10.4%   18%  114 mm        10.5%    7%  108 mm OVER A LIMIT
```
