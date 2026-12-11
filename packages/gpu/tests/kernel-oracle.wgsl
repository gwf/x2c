struct Params {
  scale: f32,
  bias: f32,
  limit: f32,
  count: u32,
}

@group(0) @binding(0) var<uniform> params: Params;
@group(0) @binding(1) var<storage, read_write> values: array<f32>;

@compute @workgroup_size(64)
fn oracle(@builtin(global_invocation_id) id: vec3u) {
  let i = id.x;
  if (i >= params.count) { return; }
  let value = values[i];
  if (value < params.limit) {
    values[i] = value * params.scale + params.bias;
  } else {
    values[i] = value - params.bias;
  }
}
