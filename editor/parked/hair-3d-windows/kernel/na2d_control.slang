struct Na2dParams {
  uint B;
  uint H;
  uint W;
  uint heads;
  uint d;
  uint dv;
  uint kh;
  uint kw;
  uint dlh;
  uint dlw;
  uint first;
  float scale;
};

[[vk::binding(0, 0)]]
ConstantBuffer<Na2dParams> params;
[[vk::binding(1, 0)]]
StructuredBuffer<float> q;
[[vk::binding(2, 0)]]
StructuredBuffer<float> k;
[[vk::binding(3, 0)]]
StructuredBuffer<float> val;
[[vk::binding(4, 0)]]
RWStructuredBuffer<float> dst;

int window_start(int i, int len, int ks, int dl) {
  int n = (ks / 2);
  if ((dl <= 1)) {
    int s = max((i - n), 0);
    if (((i + n) >= len)) {
      s = (s + (((len - i) - n) - 1));
    }
    return s;
  }
  int reach = (n * dl);
  int ni = (i - reach);
  int m = (i % dl);
  if ((ni < 0)) {
    return m;
  }
  if (((i + reach) >= len)) {
    int a = ((len / dl) * dl);
    int b = (len - a);
    if ((m < b)) {
      return (((len - b) + m) - (2 * reach));
    }
    return ((a + m) - (ks * dl));
  }
  return ni;
}

[shader("compute")] [numthreads(64, 1, 1)]
void main(uint3 tid : SV_DispatchThreadID) {
  uint i = (tid.x + params.first);
  if ((i >= (((params.B * params.H) * params.W) * params.heads))) {
    return;
  }
  uint hd = (i % params.heads);
  uint px = ((i / params.heads) % params.W);
  uint py = ((i / (params.heads * params.W)) % params.H);
  uint b = (i / ((params.heads * params.W) * params.H));
  int sy = window_start(int(py), int(params.H), int(params.kh), int(params.dlh));
  int sx = window_start(int(px), int(params.W), int(params.kw), int(params.dlw));
  uint qo = (i * params.d);
  uint oo = (tid.x * params.dv);
  float mx = (-3.0e38f);
  for (uint a = 0u; a < params.kh; ++a) {
    for (uint c = 0u; c < params.kw; ++c) {
      uint ny = (uint(sy) + (a * params.dlh));
      uint nx = (uint(sx) + (c * params.dlw));
      uint ky = ((ny + 1u) % params.H);
      uint ko = (((((((b * params.H) + ky) * params.W) + nx) * params.heads) + hd) * params.d);
      float l = 0.0f;
      for (uint e = 0u; e < params.d; ++e) {
        l = (l + (q[(qo + e)] * k[(ko + e)]));
      }
      l = (l * params.scale);
      mx = max(mx, l);
    }
  }
  for (uint z = 0u; z < params.dv; ++z) {
    dst[(oo + z)] = 0.0f;
  }
  float total = 0.0f;
  for (uint a = 0u; a < params.kh; ++a) {
    for (uint c = 0u; c < params.kw; ++c) {
      uint ny = (uint(sy) + (a * params.dlh));
      uint nx = (uint(sx) + (c * params.dlw));
      uint ky = ((ny + 1u) % params.H);
      uint ko = (((((((b * params.H) + ky) * params.W) + nx) * params.heads) + hd) * params.d);
      float l = 0.0f;
      for (uint e = 0u; e < params.d; ++e) {
        l = (l + (q[(qo + e)] * k[(ko + e)]));
      }
      l = (l * params.scale);
      float w = exp((l - mx));
      total = (total + w);
      uint vo = (((((((b * params.H) + ny) * params.W) + nx) * params.heads) + hd) * params.dv);
      for (uint z = 0u; z < params.dv; ++z) {
        dst[(oo + z)] = (dst[(oo + z)] + (w * val[(vo + z)]));
      }
    }
  }
  float inv = (1.0f / total);
  for (uint z = 0u; z < params.dv; ++z) {
    dst[(oo + z)] = (dst[(oo + z)] * inv);
  }
}
