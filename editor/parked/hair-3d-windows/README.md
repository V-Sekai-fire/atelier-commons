# Photo to 3D hair on Windows (parked 2026-12-22)

Pixal3D turns one or more pictures of a hairstyle into a textured 3D model. This folder is the work that made it run natively on Windows. It is parked: nothing in the editor, the Companion or the web build uses it.

It would become a new step in Hair Studio, after a hair design, in the place where the Tripo job was.

## Where it stands

One full generation ran on Windows on 2026-12-22 (RTX 4090, two views, 1024 cascade).

| | Windows | Linux |
| --- | --- | --- |
| Time | 421 s | 197 s |
| Model | 20.9 MB GLB, 239,820 vertices | 236,479 vertices |
| Mean surface distance to the Linux model | 0.44% of height | 0.26% between two Linux runs |

As a control, one view against two views differs by 1.70%.

NATTEN has no Windows build. Its one function that the pipeline needs, `na2d`, is written in Lean (`kernel/Na2d.lean`, with LeanSlang), emitted as Slang and run from PyTorch through slangpy. On the Windows GPU it matches NATTEN's compiled kernel within 2.1e-6 on six shapes. A planted control that reads its keys one row off differs by about 100%.

## What is here

| Folder | Contents |
| --- | --- |
| `kernel/` | The Lean source, its emitter, and the Slang it emits. `lake exe emit_na2d out` writes the two `.slang` files again, byte for byte |
| `run/` | The slangpy bridge, the `natten` stand-in, the runtime environment and the script that ran the generation |
| `wheels/` | The build environment and script for the three Windows wheels |
| `patches/` | Source changes, against the revisions below |
| `pipeline/`, `pipeline-tools/` | The pipeline exactly as it ran on Windows, with `pipeline.patch` applied. Nine files differ from the branch named below, or are missing there, so this is the copy to go on from. It is kept as it was, not formatted |
| `checks/` | Save NATTEN's outputs on Linux, check the kernel on Windows against them, and compare two models |

| Patch | Applies to |
| --- | --- |
| `FlexGEMM.patch` | [FlexGEMM](https://github.com/JeffreyXiang/FlexGEMM) `6dd94a859c26ee8246888502eada3dd8ad85532e` |
| `o-voxel.patch` | [TRELLIS.2](https://github.com/microsoft/TRELLIS.2) `75fbf0183001ed9876c8dbb35de6b68552ee08bd` |
| `pipeline.patch` | [interactor-pixal3d-guest](https://github.com/V-Sekai-fire/interactor-pixal3d-guest/tree/dev/vendor-pixal3d-ggml), branch `dev/vendor-pixal3d-ggml`, `6a25c0843aeff754eb00b0982f652b427ee02cf1`: `pipeline/generate.py` and `pixi.toml` |

[CuMesh](https://github.com/JeffreyXiang/CuMesh) `12289e1062f0603f2f0d0771b02e1395d247f26f` builds unchanged, with its submodules.

The built wheels are in `wheels/built`. They hold paths of the computer that built them, so build them again before publishing them:

```
c0f262f9c4e194b95cee3de92f43fb8693f6dcdb216ce892d1995f3e6fc04b81  cumesh-0.0.1-cp312-cp312-win_amd64.whl
2fb18d534246be63fec2eb53f8784de6362fa838a6d2da2223ebfc25b737cd70  flex_gemm-1.0.0-cp312-cp312-win_amd64.whl
33d96238dca1e41f8aebb17bfcedc3109b871701bdbc206e6b96f8a91b9ec8c0  o_voxel-0.0.1-cp312-cp312-win_amd64.whl
```

The scripts expect that folder layout under `%USERPROFILE%\work`, with a portable MSVC 14.44 and Windows SDK beside it, and the model weights copied to `pixal3d-win\home`.

## What is left

1. **Check each wheel against Linux.** Only the whole generation has been compared. Run the same inputs through FlexGEMM, CuMesh and o_voxel on both systems.
2. **Build the wheels again** without paths of the computer in them, and publish them beside the Linux ones in `ifire/pixal3d-cuda-wheels`, with build notes and checksums.
3. **Give the Lean kernel a home.** It is here only while parked. `contract-ggml-rd` holds similar kernels and is the suggestion; the owner has not decided.
4. **Add it to Hair Studio** as a Companion package: files pinned at their publishers, its own Python environment, a job that is submitted and polled, a setup step for computers with an NVIDIA GPU, and notices.

## Resume when

Either of these happens:

- the owner names the repository for the Lean kernel, which unblocks step 3, or
- the owner asks for 3D hair in Hair Studio.

Start with step 1. It needs Linux and Windows, each with an NVIDIA GPU.

## Not known yet

- How the time splits. The bridge copies every tensor through the CPU and runs the largest attention call one head at a time, so that is the first place to look.
- Whether the model loads in Hair Studio.
- Other hairstyles, three views, and cards with less than 24 GB.

## Licenses

The code here is MIT. The wheels are other people's work: FlexGEMM and CuMesh (Jianfeng Xiang) and o_voxel (Microsoft) are MIT. CuMesh includes cubvh (kiui, MIT) and xatlas, and o_voxel is built with Eigen. The o_voxel wheel has no license file of its own; its license is the one of TRELLIS.2. Pixal3D's weights are MIT. The DINOv3 encoder it uses carries its publisher's own license, to be passed through with a notice when this ships.
