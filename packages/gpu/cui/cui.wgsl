struct Screen { size: vec2f, }
@group(0) @binding(0) var<uniform> screen: Screen;
@group(1) @binding(0) var image: texture_2d<f32>;
@group(1) @binding(1) var image_sampler: sampler;
@group(1) @binding(2) var<uniform> premultiplied: u32;

struct Vertex {
  @builtin(position) clip: vec4f,
  @location(0) uv: vec2f,
  @location(1) local: vec2f,
  @location(2) @interpolate(flat) half_size: vec2f,
  @location(3) @interpolate(flat) corners: vec4f,
  @location(4) @interpolate(flat) params: vec2f,
  @location(5) color: vec4f,
  @location(6) @interpolate(flat) border: vec4f,
}

@vertex fn ui_vertex(
  @location(0) point: vec2f, @location(1) uv: vec2f, @location(2) local: vec2f,
  @location(3) half_size: vec2f, @location(4) corners: vec4f, @location(5) params: vec2f,
  @location(6) color: vec4f, @location(7) border: vec4f
) -> Vertex {
  let clip = point / screen.size * vec2f(2, -2) + vec2f(-1, 1);
  return Vertex(vec4f(clip, 0, 1), uv, local, half_size, corners, params, color, border);
}

fn distance_to_rect(p: vec2f, bounds: vec2f, radii: vec4f) -> f32 {
  let top = select(radii.y, radii.x, p.x < 0);
  let bottom = select(radii.z, radii.w, p.x < 0);
  let radius = min(select(bottom, top, p.y < 0), min(bounds.x, bounds.y));
  let q = abs(p) - bounds + radius;
  return min(max(q.x, q.y), 0) + length(max(q, vec2f(0))) - radius;
}

fn erf(x: f32) -> f32 {
  let a = abs(x);
  let t = 1.0 / (1.0 + 0.3275911 * a);
  let p = ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592);
  return sign(x) * (1.0 - p * t * exp(-a * a));
}

fn bayer8(p: vec2f) -> f32 {
  let q = vec2i(floor(p)) & vec2i(7);
  let a = q.x ^ q.y;
  let y = q.y;
  let m = ((a & 1) << 5) | ((y & 1) << 4) | ((a & 2) << 2) |
          ((y & 2) << 1) | ((a & 4) >> 1) | ((y & 4) >> 2);
  return (f32(m) + 0.5) / 64.0;
}

@fragment fn ui_pixel(v: Vertex) -> @location(0) vec4f {
  let mode = i32(v.params.y + 0.5);
  let color = v.color;
  let d = distance_to_rect(v.local, v.half_size, v.corners);
  let coverage = clamp(0.5 - d, 0, 1);
  switch mode {
    case 0: {
      let a = color.a * textureSampleLevel(image, image_sampler, v.uv, 0).r;
      return vec4f(color.rgb * a, a);
    }
    case 1: {
      let w = v.params.x;
      let inner = select(coverage, clamp(0.5 - (d + w), 0, 1), w > 0);
      let fa = color.a * inner;
      let ba = v.border.a * (coverage - inner);
      return vec4f(color.rgb * fa + v.border.rgb * ba, fa + ba);
    }
    case 2: {
      let sigma = max(v.params.x, 0.01);
      let a = color.a * 0.5 * (1.0 - erf(d / (sigma * 1.41421356)));
      return vec4f(color.rgb * a, a);
    }
    case 4: { return vec4f(color.rgb * color.a, color.a); }
    case 5: {
      let t = bayer8(v.uv);
      let a = select(0, v.border.a * coverage, t >= v.params.x && t < color.a);
      return vec4f(v.border.rgb * a, a);
    }
    default: {
      let texel = textureSampleLevel(image, image_sampler, v.uv, 0);
      let rgb = select(texel.rgb * texel.a, texel.rgb, premultiplied != 0);
      let alpha = color.a * coverage;
      return vec4f(rgb * color.rgb * alpha, texel.a * alpha);
    }
  }
}
