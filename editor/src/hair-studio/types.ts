// SPDX-FileCopyrightText: 2026 DSH Studio
// SPDX-FileCopyrightText: 2026 baitouwuya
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
export interface CardsAtlasPlane {
  /** Color with alpha, tangent normal with flow, or lock ID with depth. */
  semantic: 0x201 | 0x202 | 0x203;
  width: number;
  height: number;
  /** The first row holds V=0. */
  rowOrder: 0;
  rgba8: Uint8Array;
}
/** Z up, in the frame of the mesh that was solved. */
export interface CardsBuffers {
  positions: Float32Array;
  normals: Float32Array;
  tangents: Float32Array;
  uvs: Float32Array;
  colors: Float32Array;
  indices: Uint32Array;
  atlasPlanes: CardsAtlasPlane[];
  stats: { vertexCount: number; materialMode: number };
}
