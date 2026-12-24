// SPDX-FileCopyrightText: 2026 DSH Studio
// SPDX-License-Identifier: Apache-2.0
// Anime Atelier modification: only the fields the exporters read.
export interface GroomBuffers {
  guideCount: number;
  renderCount: number;
  /** Curve n covers points offsets[n] to offsets[n + 1] of its own stream. */
  renderOffsets: Int32Array;
  renderPointCount: number;
  renderPositions: Float32Array;
  renderRadius: Float32Array;
  renderColor: Float32Array;
  renderRootUv: Float32Array;
  renderLockId: Int32Array;
  guideOffsets: Int32Array;
  guidePointCount: number;
  guidePositions: Float32Array;
  guideRadius: Float32Array;
  guideColor: Float32Array;
  guideRootUv: Float32Array;
  guideLockId: Int32Array;
  scalpVertexCount: number;
  scalpTriangleCount: number;
  scalpPositions: Float32Array;
  scalpIndices: Int32Array;
  scalpUv: Float32Array;
}
