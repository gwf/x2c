struct Params {
  size_px: vec2f,
  dt: f32,
  first_frame: u32,
  count: u32,
  radius_px: f32,
  colors: u32,
}

@group(0) @binding(0) var<uniform> frame: Params;
// xy = position in the unit square, zw = velocity in unit squares per second.
@group(0) @binding(1) var<storage, read_write> particles: array<vec4f>;

fn random_unit(seed: u32) -> f32 {
  var h = seed;
  h = (h ^ (h >> 16u)) * 0x7feb352du;
  h = (h ^ (h >> 15u)) * 0x846ca68bu;
  return f32((h ^ (h >> 16u)) >> 8u) / 16777216.0;
}

@compute @workgroup_size(64)
fn advance(@builtin(global_invocation_id) id: vec3u) {
  let i = id.x;
  if (i >= arrayLength(&particles)) { return; }

  if (frame.first_frame != 0u) {
    let s = 4u * i;
    let position = vec2f(random_unit(s), random_unit(s + 1u));
    let velocity = 0.1 * (vec2f(random_unit(s + 2u), random_unit(s + 3u)) - 0.5);
    particles[i] = vec4f(position, velocity);
    return;
  }

  if (i >= frame.count) { return; }
  let p = particles[i];
  particles[i] = vec4f(fract(p.xy + frame.dt * p.zw), p.zw);
}

const palette = array<vec3f, 6>(
  vec3f(1.0, 0.18, 0.25), vec3f(1.0, 0.52, 0.08),
  vec3f(0.90, 0.82, 0.16), vec3f(0.10, 0.88, 0.52),
  vec3f(0.13, 0.53, 1.0), vec3f(0.66, 0.28, 1.0)
);

@compute @workgroup_size(64)
fn style(@builtin(global_invocation_id) id: vec3u) {
  let i = id.x;
  if (i >= frame.count) { return; }
  let color = palette[u32(random_unit(i) * f32(frame.colors))];
  particles[i] = vec4f(color, frame.radius_px);
}
