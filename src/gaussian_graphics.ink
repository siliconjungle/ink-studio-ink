module studio.gaussian_graphics;

graphics {
// Ink's packed List<Ellipse> stores a length word followed by eight words per
// ellipse. The native and browser hosts validate this layout before drawing.
@group(0) @binding(0) storage ellipses: Array<u32>;
@group(0) @binding(1) uniform half_viewport: Vec2<f32>;

record Vertex {
    @builtin(position) position: Vec4<f32>,
    @location(0) uv: Vec2<f32>,
    @location(1) @interpolate(flat) color: Vec4<f32>,
}

fn pair(base: u32) -> Vec2<f32> {
    return Vec2<f32>(reinterpret<f32>(ellipses[base]), reinterpret<f32>(ellipses[base + 1u]));
}

@vertex
fn vertex(@builtin(vertex_index) corner: u32, @builtin(instance_index) index: u32) -> Vertex {
    if index >= ellipses[0] {
        return Vertex(Vec4<f32>(2.0, 2.0, 0.0, 1.0), Vec2<f32>(0.0), Vec4<f32>(0.0));
    }
    let base = 1u + index * 8u;
    let uv = Vec2<f32>(f32(corner & 1u), f32(corner >> 1u)) * 2.0 - 1.0;
    let point = pair(base) + uv.x * pair(base + 2u) + uv.y * pair(base + 4u);
    let color = unpack4x8unorm(ellipses[base + 6u]);
    return Vertex(Vec4<f32>(point / half_viewport, 0.0, 1.0), uv, Vec4<f32>(color.rgb, reinterpret<f32>(ellipses[base + 7u])));
}

@fragment
@location(0) fn fragment(input: Vertex) ->  Vec4<f32> {
    let power = -4.5 * dot(input.uv, input.uv);
    if power < -4.5 { discard; }
    let alpha = min(0.99, input.color.a * exp(power));
    if alpha < 0.004 { discard; }
    return Vec4<f32>(input.color.rgb * alpha, alpha);
}

}
