# Notes on the design

This page covers notes that explain a choice and bind nothing. Read [verbs](verbs.md) and
[geometry codes](geometry_codes.md) first.

## Design notes

- One factored primitive covers geometry, motion, and behavior. The basis picks the use case. Point clouds and
  Gaussian splats are bases, not new primitives.
- Looped keyframes are casync in time. A quiet entity commits nothing per tick, because viewers extrapolate
  from its last keyframe. A loop ships only if its extrapolation satisfies the vis-check bit-exactly.
- The accelerator design is beside its code, in
  [`guests/microcKernel/ACCELERATOR.md`](../../../guests/microcKernel/ACCELERATOR.md). It cuts a guest run at
  its ECALLs into jobs, sends latency-bound work to the CPU and throughput-bound work to the GPU, and produces
  the same bytes either way.
