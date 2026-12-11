struct View {
  origin: vec2f,
  scale: vec2f,
  size_px: vec2f,
  opacity: f32,
  width_px: f32,
  color: vec4f,
}

@group(0) @binding(0) var<uniform> camera: View;
@group(0) @binding(1) var<storage, read> centers: array<vec4f>;

const corners = array<vec2f, 6>(
  vec2f(-1, -1), vec2f(1, -1), vec2f(-1, 1),
  vec2f(-1, 1), vec2f(1, -1), vec2f(1, 1)
);

struct Vertex {
  @builtin(position) position: vec4f,
  @location(0) local: vec2f,
  @location(1) @interpolate(flat) color: vec4f,
}

fn pixels(point: vec2f) -> vec2f {
  return camera.origin + point * camera.scale;
}

fn clip(point: vec2f) -> vec4f {
  return vec4f(point / camera.size_px * vec2f(2.0, -2.0) + vec2f(-1.0, 1.0), 0, 1);
}

@vertex
fn disc(@location(0) center: vec2f, @location(1) style: vec4f,
        @builtin(vertex_index) i: u32) -> Vertex {
  let q = corners[i];
  return Vertex(clip(pixels(center) + q * style.w), q, vec4f(style.xyz, camera.opacity));
}

@fragment
fn disc_color(in: Vertex) -> @location(0) vec4f {
  if (dot(in.local, in.local) > 1.0) { discard; }
  return in.color;
}

@vertex
fn segment(@location(0) edge: vec2u, @builtin(vertex_index) i: u32) -> Vertex {
  let q = corners[i];
  let a = pixels(centers[edge.x].xy);
  let b = pixels(centers[edge.y].xy);
  let d = b - a;
  let n = vec2f(-d.y, d.x) * (0.5 * camera.width_px / max(length(d), 0.0001));
  return Vertex(clip(mix(a, b, q.x * 0.5 + 0.5) + q.y * n), q,
                vec4f(camera.color.rgb, camera.color.a * camera.opacity));
}

@vertex
fn mesh(@location(0) point: vec2f, @location(1) color: vec4f) -> Vertex {
  return Vertex(clip(pixels(point)), vec2f(0), vec4f(color.rgb, color.a * camera.opacity));
}

@fragment
fn flat_color(in: Vertex) -> @location(0) vec4f {
  return in.color;
}

@group(0) @binding(2) var image: texture_2d<f32>;
@group(0) @binding(3) var image_sampler: sampler;

@vertex
fn quad(@builtin(vertex_index) i: u32) -> Vertex {
  let uv = corners[i] * 0.5 + 0.5;
  return Vertex(clip(pixels(uv)), uv, vec4f(camera.color.rgb, camera.color.a * camera.opacity));
}

@fragment
fn image_color(in: Vertex) -> @location(0) vec4f {
  return textureSample(image, image_sampler, in.local) * in.color;
}
