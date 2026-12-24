module studio.contour_graphics;

graphics {
record Palette {
  settings: Vec4<f32>,
  depth_range: Vec4<f32>,
  colors: Array<Vec4<f32>,64>,
  mapped: Array<Vec4<f32>,64>,
  light_ambient: Vec4<f32>,
  light_key: Vec4<f32>,
}
@group(0) @binding(0) texture high: Texture2D<f32>;
@group(0) @binding(1) texture depth: Texture2D<f32>;
@group(0) @binding(2) texture native: Texture2D<f32>;
@group(0) @binding(3) uniform pal: Palette;
@group(0) @binding(4) texture nativeDepth: Texture2D<f32>;
const weights = Vec3<f32>(0.30,0.55,0.15);
const bayer = Array<f32,16>(0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5);
fn nearest(c: Vec3<f32>, solid: bool) -> u32 {
  let count = u32(pal.settings.x);
  var best = select(0u,1u,solid && count > 1u);
  var distance = 1e9;
  for (var i = best; i < count; i++) {
    let delta = c - pal.colors[i].xyz;
    let d = dot(delta * delta,weights);
    if (d < distance) { best = i; distance = d; }
  }
  return best;
}
fn pixelAt(p: Vec2<i32>, size: Vec2<i32>, offset: Vec2<i32>) -> Vec2<i32> {
  return clamp(p, Vec2<i32>(0), size - 1) + offset;
}
fn pixelDepth(p: Vec2<i32>, size: Vec2<i32>, offset: Vec2<i32>) -> f32 {
  var result = 1.0;
  for (var i = 0i; i < 4; i++) {
    // Sample bottom first to preserve WebGL's ordering when votes tie.
    result = min(result,textureLoad(depth,pixelAt(p*2+Vec2<i32>(i&1,1-(i>>1)), size, offset),0).r);
  }
  return result;
}

fn light_color(color: Vec3<f32>, signal: Vec2<f32>) -> Vec3<f32> {
  if signal.y <= 0.0 { return color; }
  let shade = clamp(signal.x / signal.y, 0.0, 1.0);
  let illumination = pal.light_ambient.xyz + pal.light_key.xyz * shade;
  return clamp(color * mix(Vec3<f32>(1), illumination, signal.y), Vec3<f32>(0), Vec3<f32>(1));
}

@vertex @builtin(position) fn vertex(@builtin(vertex_index) id: u32) ->  Vec4<f32> {
  let corner = Vec2<f32>(f32((id << 1u) & 2u),f32(id & 2u));
  return Vec4<f32>(corner*2.0-1.0,0.0,1.0);
}
fn compose(xy: Vec4<f32>, atlas: bool) -> Vec4<f32> {
  // Keep the hard native grid at the origin. Moving it can shift edge
  // coverage by a raster subpixel on some devices.
  let native_size = select(Vec2<i32>(textureDimensions(native)), Vec2<i32>(textureDimensions(depth)) / Vec2<i32>(2, 3), atlas);
  let high_offset = Vec2<i32>(0, select(0, native_size.y, atlas));
  let high_size = native_size * 2;
  let p = Vec2<i32>(xy.xy);
  var mask = 0u;
  for (var i = 0i; i < 4; i++) {
    if (textureLoad(depth,pixelAt(p*2+Vec2<i32>(i&1,1-(i>>1)), high_size, high_offset),0).r < 0.995) { mask |= 1u << u32(i); }
  }
  if (mask != 0u && (mask != 15u || max(max(pixelDepth(p-Vec2<i32>(1,0), high_size, high_offset),pixelDepth(p+Vec2<i32>(1,0), high_size, high_offset)),
    max(pixelDepth(p-Vec2<i32>(0,1), high_size, high_offset),pixelDepth(p+Vec2<i32>(0,1), high_size, high_offset))) >= 0.995)) {
    var labels = Array<i32,4>(-1,-1,-1,-1);
    for (var i = 0i; i < 4; i++) {
      if ((mask & (1u << u32(i))) != 0u) {
        labels[i] = i32(nearest(textureLoad(high,pixelAt(p*2+Vec2<i32>(i&1,1-(i>>1)), high_size, high_offset),0).rgb,true));
      }
    }
    var best = 0i; var score = 0i;
    for (var i = 0i; i < 4; i++) {
      if (labels[i] < 0) { continue; }
      var count = 0i;
      for (var j = 0i; j < 4; j++) { if (labels[i] == labels[j]) { count++; } }
      if (count > score) { best = labels[i]; score = count; }
    }
    var body = pal.mapped[best].xyz;
    if pal.light_ambient.w > 0.5 {
      var signal = Vec2<f32>(0);
      for (var i = 0i; i < 4; i++) {
        if labels[i] == best {
          signal += textureLoad(depth,pixelAt(p*2+Vec2<i32>(i&1,1-(i>>1)), high_size, high_offset),0).gb;
        }
      }
      body = light_color(body, signal / f32(score));
    }
    let raw = body * 0.64;
    let ink = min(Vec3<f32>(1),raw * max(1.0,0.12 / max(dot(raw,weights),0.001)));
    return Vec4<f32>(mix(pal.mapped[0].xyz,mix(body,ink,0.65),f32(countOneBits(mask))*0.25),1);
  }
  let bottomUp = native_size.y - 1 - p.y;
  let noise = ((bayer[(p.x&3) + ((bottomUp&3)<<2)] + 0.5) / 16.0 - 0.5) * pal.settings.y;
  var color = textureLoad(native,p,0).rgb;
  if (pal.settings.z > 0.0) {
    let offsets = Array<Vec2<i32>,8>(Vec2<i32>(2,0),Vec2<i32>(-2,0),Vec2<i32>(0,2),Vec2<i32>(0,-2),
      Vec2<i32>(1,1),Vec2<i32>(-1,1),Vec2<i32>(1,-1),Vec2<i32>(-1,-1));
    let size = native_size-1;
    let center = textureLoad(nativeDepth,p,0).r;
    var occlusion = 0.0;
    for (var i = 0u; i < 8u; i++) {
      let neighbor = textureLoad(nativeDepth,clamp(p+offsets[i],Vec2<i32>(0),size),0).r;
      let near = (center-neighbor)/pal.settings.w;
      if (near > 0.08 && near < 3.0) { occlusion += min(1.0,near); }
    }
    color *= 1.0-pal.settings.z*min(1.0,occlusion/4.0);
  }
  let pColor = clamp(color + noise,Vec3<f32>(0),Vec3<f32>(1));
  let body = pal.mapped[nearest(pColor,false)].xyz;
  if pal.light_ambient.w > 0.5 {
    return Vec4<f32>(light_color(body, textureLoad(nativeDepth,p,0).gb),1);
  }
  return Vec4<f32>(body,1);
}

@fragment @location(0) fn fragment(@builtin(position) xy: Vec4<f32>) ->  Vec4<f32> {
  return compose(xy, true);
}

@fragment @location(0) fn separate_fragment(@builtin(position) xy: Vec4<f32>) ->  Vec4<f32> {
  return compose(xy, false);
}

// One sorted 13-word row drives both color and depth grids. Projected positions
// and axes are in native-pixel units, independent of the raster target size.
@group(0) @binding(5) storage ellipses: Array<u32>;
@group(0) @binding(6) uniform half_viewport: Vec2<f32>;

record RasterVertex {
    @builtin(position) position: Vec4<f32>,
    @location(0) local: Vec2<f32>,
    @location(1) @interpolate(flat) color: Vec4<f32>,
    @location(2) @interpolate(flat) depth: f32,
    @location(3) @interpolate(flat) light: Vec2<f32>,
}

fn pair(base: u32) -> Vec2<f32> {
    return Vec2<f32>(reinterpret<f32>(ellipses[base]), reinterpret<f32>(ellipses[base + 1u]));
}

fn raster_vertex(corner: u32, index: u32, native: bool) -> RasterVertex {
    if index >= ellipses[0] {
        return RasterVertex(Vec4<f32>(2.0, 2.0, 0.0, 1.0), Vec2<f32>(0.0), Vec4<f32>(0.0), 1.0, Vec2<f32>(0.0));
    }
    let row = 1u + index * 13u;
    let local = Vec2<f32>(f32(corner & 1u), f32(corner >> 1u)) * 2.0 - 1.0;
    let center = pair(row);
    let origin = select(center, floor(center + half_viewport) + 0.5 - half_viewport, native);
    let axes = row + select(6u, 2u, native);
    let point = origin + local.x * pair(axes) + local.y * pair(axes + 2u);
    let packed = ellipses[row + 10u];
    let color = Vec4<f32>(unpack4x8unorm(packed).rgb, reinterpret<f32>(ellipses[row + 11u]));
    let light_code = packed >> 24u;
    let enabled = pal.light_ambient.w > 0.5 && light_code > 0u;
    let light = select(Vec2<f32>(0), Vec2<f32>(f32(max(light_code,1u) - 1u) / 254.0, 1.0), enabled);
    let depth = (reinterpret<f32>(ellipses[row + 12u]) - pal.depth_range.x) / pal.depth_range.y;
    return RasterVertex(Vec4<f32>(point / half_viewport, 0.0, 1.0), local, color, clamp(depth, 0.0, 1.0), light);
}

record RasterPixel {
    @location(0) color: Vec4<f32>,
    @location(1) depth: Vec4<f32>,
}

fn raster_fragment(input: RasterVertex, hard: bool) -> RasterPixel {
    let power = -4.5 * dot(input.local, input.local);
    if power < -4.5 { discard; }
    // For unit-alpha hard splats the only use of exp is a comparison
    // with one half. Keep the existing evaluation close to log(0.5),
    // within a margin larger than the WGSL exp rounding allowance.
    if hard && input.color.a == 1.0 {
        if power < -0.6932 { discard; }
        if !(power > -0.6931) && !(exp(power) > 0.5) { discard; }
        return RasterPixel(Vec4<f32>(input.color.rgb, 1), Vec4<f32>(input.depth, input.light, 1));
    }
    let gaussian = input.color.a * exp(power);
    let solid = input.color.a >= 1.0;
    var alpha = min(0.99, gaussian);
    if solid {
        alpha = select(0.99 * smoothstep(0.38, 0.62, gaussian),
            select(0.0, 1.0, gaussian > 0.5), hard);
    }
    if alpha < 0.004 { discard; }
    let depth_alpha = select(0.0, alpha, solid);
    return RasterPixel(Vec4<f32>(input.color.rgb * alpha, alpha), Vec4<f32>(input.depth * depth_alpha, input.light * depth_alpha, depth_alpha));
}

@vertex fn native_vertex(@builtin(vertex_index) corner: u32, @builtin(instance_index) index: u32) -> RasterVertex {
    return raster_vertex(corner, index, true);
}

@vertex fn high_vertex(@builtin(vertex_index) corner: u32, @builtin(instance_index) index: u32) -> RasterVertex {
    return raster_vertex(corner, index, false);
}

@fragment fn native_fragment(input: RasterVertex) -> RasterPixel {
    return raster_fragment(input, pal.depth_range.z > 0.5);
}

@fragment fn high_fragment(input: RasterVertex) -> RasterPixel {
    return raster_fragment(input, false);
}

}
