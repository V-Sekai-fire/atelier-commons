// AnyHair by DSH Studio. Copyright 2026 baitouwuya. Apache License 2.0, see LICENSE.
// Anime Atelier modification of web/src/solver.worker.ts: plain JavaScript,
// one worker where memory cannot be shared between threads, and no packing
// for upstream's own viewport and motion. The solver calls are unchanged.
const BUILD = 'v1_4_0_20261223-h1';
const EXPECTED_ABI = 101; // MTG_ABI_VERSION in mesh_to_groom_c_api.h
const CARDS_LAYOUT = 2;
const singleThread = !self.crossOriginIsolated || typeof SharedArrayBuffer === 'undefined';

let modulePromise;

function detectMemory64Shared() {
  try {
    new WebAssembly.Memory({ initial: 1n, maximum: 2n, address: 'i64', shared: true });
    return true;
  } catch {
    return false;
  }
}

async function load(name) {
  const url = file => new URL(`./${file}?v=${BUILD}`, import.meta.url).href;
  const script = url(`${name}.js`);
  let timer;
  const start = import(script)
    .then(m => m.default({ singleThread, mainScriptUrlOrBlob: script, locateFile: url }))
    .then(mod => {
      const version = mod._mtg_wasm_abi_version();
      if (version !== EXPECTED_ABI) throw new Error(`The hair solver reports ABI ${version}, expected ${EXPECTED_ABI}.`);
      return mod;
    });
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error('The hair solver did not start in 25 seconds. Reload the editor and try again.')), 25000);
  });
  try {
    return await Promise.race([start, timeout]);
  } finally {
    clearTimeout(timer);
  }
}

function getModule() {
  return modulePromise ??= (async () => {
    if (!singleThread && detectMemory64Shared()) {
      try {
        return await load('mesh_to_groom_64');
      } catch (err) {
        console.warn('The 64-bit hair solver did not start. Using the 32-bit one.', err);
      }
    }
    return load('mesh_to_groom');
  })();
}

function byteOffset(ptr) {
  // Raw wasm32 exports return signed i32 values.
  const offset = typeof ptr === 'number' && ptr < 0 ? ptr + 0x100000000 : Number(ptr);
  if (!Number.isSafeInteger(offset) || offset <= 0) throw new RangeError(`Invalid solver address ${ptr}.`);
  return offset;
}

function slice(heap, ptr, start, count) {
  if (!count) return heap.slice(0, 0);
  const first = byteOffset(ptr) / heap.BYTES_PER_ELEMENT + start;
  const end = first + count;
  if (!Number.isSafeInteger(first) || !Number.isSafeInteger(count) || start < 0 || count < 0 || end > heap.length) {
    throw new RangeError('The hair solver returned an invalid memory range.');
  }
  // Copy out of memory that may be shared, so the result can be transferred.
  return new heap.constructor(heap.subarray(first, end));
}

const decoder = new TextDecoder();
function text(mod, ptr, length) {
  if (!ptr) return '';
  const first = byteOffset(ptr);
  const bytes = new Uint8Array(mod.HEAPU8.subarray(first, first + (length ?? 16384)));
  const nul = bytes.indexOf(0);
  return decoder.decode(bytes.subarray(0, nul < 0 ? bytes.length : nul));
}

/** Copies inputs into solver memory. `free` retires them all. */
function inputs(mod) {
  const held = [];
  const nil = typeof mod._mtg_wasm_last_error() === 'bigint' ? 0n : 0;
  function copy(arr) {
    if (!arr?.length) return nil;
    const ptr = mod._mtg_wasm_alloc(arr.byteLength);
    if (!ptr) throw new Error('Not enough memory for this mesh. Try a simpler one.');
    held.push(ptr);
    // The allocation may grow memory and replace HEAPU8. Read it afterwards.
    mod.HEAPU8.set(new Uint8Array(arr.buffer, arr.byteOffset, arr.byteLength), byteOffset(ptr));
    return ptr;
  }
  return {
    source(mesh) {
      const base = mesh.baseColorTex, normal = mesh.normalTex;
      return [mesh.vertexCount, mesh.triangleCount, copy(mesh.positions), copy(mesh.indices), copy(mesh.triangleUv),
        copy(mesh.vertexColors), mesh.vertexColors ? 1 : 0, base?.width ?? 0, base?.height ?? 0, copy(base?.rgba8),
        normal?.width ?? 0, normal?.height ?? 0, copy(normal?.rgba8), ...mesh.baseColorLinear];
    },
    surface: mesh => [mesh?.vertexCount ?? 0, mesh?.triangleCount ?? 0, copy(mesh?.positions), copy(mesh?.indices)],
    copy,
    free() {
      while (held.length) mod._mtg_wasm_free_buf(held.pop());
    },
  };
}

function threads(mode) {
  // Keep the caller and its helpers within the prestarted pool.
  const cores = navigator.hardwareConcurrency || 4;
  if (singleThread || mode === 'single') return 1;
  if (mode === 'max') return Math.max(1, Math.min(cores, 32));
  if (mode === 'half') return Math.max(1, Math.min(16, Math.floor(cores / 2)));
  return Math.max(1, Math.min(cores, 24));
}

function solveGroom(mod, { mesh, headMesh, baseMesh, params: p }) {
  const input = inputs(mod);
  let session;
  try {
    const source = input.source(mesh), collider = input.surface(headMesh), f = p.facial;
    if (f) {
      const base = input.surface(baseMesh), baseUv = input.copy(baseMesh?.triangleUv);
      session = mod._mtg_wasm_solve_facial(...source, ...base, baseUv, ...collider,
        f.preset, f.flags, f.guideCount, p.strandCount, p.pointsPerCurve, p.seed, p.frontAxis, f.upAxis,
        Number(f.autoScaleNormalize), threads(p.threadMode), f.lengthScale, f.densityScale, f.widthScale,
        f.launchAngleDeg, f.clumpStrength, f.frizzStrength, f.curlStrength, f.edgeFeather, f.mouthSetback, f.manualScaleMult);
    } else {
      session = mod._mtg_wasm_solve(...source, ...collider, p.frontAxis, p.partingMode, p.seed, p.strandCount,
        p.pointsPerCurve, p.flowPrecision, threads(p.threadMode), p.rootRadiusMm, p.tipRadiusMm, p.volumeLoft, p.headClearanceMm);
    }
    input.free();
    if (!session) {
      throw new Error(mod._mtg_wasm_solve_out_of_memory() ? 'Not enough memory for this mesh. Try a simpler one.' :
        text(mod, mod._mtg_wasm_last_error()) || 'The hair solver found no strands.');
    }
    self.postMessage({ type: 'progress', stage: 'transfer', percent: 96 });
    const guideCount = mod._mtg_wasm_guide_count(session), renderCount = mod._mtg_wasm_render_count(session);
    const total = mod._mtg_wasm_curve_count(session);
    const offsets = slice(mod.HEAP32, mod._mtg_wasm_curve_offsets(session), 0, total + 1);
    const groom = {
      facial: !!f,
      guideCount, renderCount,
      stats: JSON.parse(text(mod, mod._mtg_wasm_stats_json_ptr(session), mod._mtg_wasm_stats_json_len(session))),
      threadsUsed: threads(p.threadMode),
    };
    // Guides come first in every stream.
    for (const [name, first, count] of [['guide', 0, guideCount], ['render', guideCount, renderCount]]) {
      const start = offsets[first], points = offsets[first + count] - start;
      groom[name + 'Offsets'] = offsets.slice(first, first + count + 1).map(x => x - start);
      groom[name + 'PointCount'] = points;
      groom[name + 'Positions'] = slice(mod.HEAPF32, mod._mtg_wasm_point_positions_xyz(session), start * 3, points * 3);
      groom[name + 'Radius'] = slice(mod.HEAPF32, mod._mtg_wasm_point_radius(session), start, points);
      groom[name + 'Color'] = slice(mod.HEAPF32, mod._mtg_wasm_point_source_color_rgba(session), start * 4, points * 4);
      groom[name + 'RootUv'] = slice(mod.HEAPF32, mod._mtg_wasm_curve_root_uv(session), first * 2, count * 2);
      groom[name + 'LockId'] = slice(mod.HEAP32, mod._mtg_wasm_curve_lock_id(session), first, count);
    }
    return groom;
  } finally {
    if (session) mod._mtg_wasm_destroy(session);
    input.free();
  }
}

function solveCards(mod, { mesh, headMesh, params: p }) {
  if (mod._mtg_wasm_cards_layout() !== CARDS_LAYOUT) throw new Error('The hair card solver does not match this editor.');
  const input = inputs(mod);
  let session;
  try {
    session = mod._mtg_wasm_solve_cards_v2(...input.source(mesh), ...input.surface(headMesh), p.frontAxis, p.partingMode,
      p.seed, p.flowPrecision, threads(p.threadMode), p.volumeLoft, p.headClearanceMm, p.styleMode, p.materialMode,
      p.triangleBudget, p.atlasWidth, p.atlasHeight, p.tileCount, p.cardFlags);
    // Retire the inputs before copying the large atlas.
    input.free();
    if (!session) {
      throw new Error(mod._mtg_wasm_cards_out_of_memory() ? 'Not enough memory for these hair cards. Try fewer triangles.' :
        text(mod, mod._mtg_wasm_cards_last_error()) || 'The hair card solver found no locks.');
    }
    const scalar = name => mod[`_mtg_wasm_cards_${name}`](session);
    const plane = (name, i) => mod[`_mtg_wasm_cards_plane_${name}`](session, i);
    const vertexCount = scalar('vertex_count'), indexCount = scalar('index_count');
    const floats = (name, width) => slice(mod.HEAPF32, scalar(name), 0, vertexCount * width);
    const atlasPlanes = [];
    const planeCount = scalar('plane_count');
    if (planeCount > 3) throw new Error('Invalid hair card textures.');
    for (let i = 0; i < planeCount; i++) {
      const width = plane('width', i), height = plane('height', i), byteCount = plane('byte_count', i);
      if (plane('row_order', i) !== 0 || width > 4096 || height > 4096 || byteCount !== width * height * 4) {
        throw new Error('Invalid hair card textures.');
      }
      atlasPlanes.push({ semantic: plane('semantic', i), width, height, rowOrder: 0,
        rgba8: slice(mod.HEAPU8, plane('pixels_ptr', i), 0, byteCount) });
    }
    return {
      positions: floats('positions', 3), normals: floats('normals', 3), tangents: floats('tangents', 4),
      uvs: floats('uvs', 2), colors: floats('colors', 4),
      indices: slice(mod.HEAPU32, scalar('indices'), 0, indexCount), atlasPlanes,
      stats: { vertexCount, indexCount, cardCount: scalar('card_count'), triangleBudget: scalar('triangle_budget'),
        styleMode: scalar('style_mode'), materialMode: scalar('material_mode') },
    };
  } finally {
    if (session) mod._mtg_wasm_free_cards_v2(session);
    input.free();
  }
}

const buffers = value => ArrayBuffer.isView(value) ? [value.buffer] :
  Array.isArray(value) ? value.flatMap(buffers) : value && typeof value === 'object' ? Object.values(value).flatMap(buffers) : [];

self.onmessage = async ({ data }) => {
  try {
    self.postMessage({ type: 'progress', stage: 'init', percent: 4 });
    const mod = await getModule();
    self.postMessage({ type: 'progress', stage: 'solving', percent: 16 });
    const cards = data.type === 'solveCards';
    const result = cards ? solveCards(mod, data) : solveGroom(mod, data);
    self.postMessage(cards ? { type: 'cardsDone', cards: result } : { type: 'done', groom: result }, buffers(result));
  } catch (err) {
    self.postMessage({ type: 'error', error: err instanceof Error ? err.message : String(err) });
  }
};
