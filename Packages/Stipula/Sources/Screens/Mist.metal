#include <metal_stdlib>
using namespace metal;

static float hash(float2 p) {
  p = fract(p * float2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

static float noise(float2 p) {
  float2 cell = floor(p), f = fract(p);
  f = f * f * f * (f * (f * 6 - 15) + 10);
  return mix(
    mix(hash(cell), hash(cell + float2(1, 0)), f.x),
    mix(hash(cell + float2(0, 1)), hash(cell + float2(1, 1)), f.x), f.y);
}

static float cloud(float2 p) {
  const float2x2 turn = float2x2(0.8, 0.6, -0.6, 0.8);
  float sum = 0, share = 0.5;
  for (int octave = 0; octave < 4; octave++) {
    sum += share * noise(p);
    p = turn * p * 2.03 + 11.7;
    share *= 0.5;
  }
  return sum / 0.9375;
}

/// Mist that folds into itself, with film grain. `heat` lights its upper right in `tone`.
[[ stitchable ]] half4 mist(
  float2 position, half4 paper, float2 size, float seconds, float strength, float heat,
  half4 ink, half4 tone
) {
  float2 p = position / size.x;
  float t = seconds * 0.1;
  float2 q = float2(
    cloud(p * 1.3 + float2(t * 0.7, -t * 0.4)),
    cloud(p * 1.3 + float2(5.2 - t * 0.5, 1.3 + t * 0.6)));
  float2 r = float2(
    cloud(p * 1.1 + 2.6 * q + float2(1.7, 9.2 + t * 0.5)),
    cloud(p * 1.1 + 2.6 * q + float2(8.3 - t * 0.4, 2.8)));
  float density = saturate(
    smoothstep(0.36, 0.74, cloud(p + 2.4 * r)) * 0.85 + smoothstep(0.5, 0.8, r.x) * 0.25);
  float corner = 1 - smoothstep(0.1, 0.95, 0.72 * distance(p, float2(0.8, 0.1)));
  float glow = saturate(mix(0.35, 1.0, smoothstep(0.5, 0.72, r.y)) * corner * 1.1);

  float2 speck = floor(position / 0.75) + fmod(floor(seconds * 12), 64) * float2(17.3, 9.1);
  float grain = fract(sin(dot(speck, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
  float seen = smoothstep(0, 0.35, density + glow * step(0.001, heat));
  float grey = saturate(density * strength + grain * (0.035 + 0.32 * seen * strength));
  float lit = saturate(glow * heat + grain * 0.22 * glow * heat * 2);
  return half4(mix(mix(paper.rgb, ink.rgb, half(grey)), tone.rgb, half(lit)), 1);
}
