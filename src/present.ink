module Studio.Presentation;
import "std:graphics" as pixels;
import "edge_antialias.ink" as edge;

graphics {
    @group(0) @binding(0) texture art: Texture2D<f32>;
    record Vertex {
        @builtin(position) position: Vec4<f32>,
        @location(0) uv: Vec2<f32>,
    }
    @vertex
    fn vertex(@builtin(vertex_index) index:u32) -> Vertex {
        let p=Vec2<f32>(f32((index<<1u)&2u),f32(index&2u));
        let clip=p*Vec2<f32>(2.0,-2.0)+Vec2<f32>(-1.0,1.0);
        return Vertex(Vec4<f32>(clip,0.0,1.0),p);
    }
    @fragment @location(0)
    fn fragment(input:Vertex) -> Vec4<f32> {
        return pixels.sample_nearest(art,input.uv);
    }
    // Optional reconstructed display colour. Keep the nearest paths for pixel art.
    @fragment @location(0)
    fn fragment_antialias(input:Vertex) -> Vec4<f32> {
        let size=Vec2<i32>(textureDimensions(art));
        let at=Vec2<i32>(input.uv*Vec2<f32>(size));
        return Vec4<f32>(edge.edgeColor(art,at,Vec2<i32>(0),size-Vec2<i32>(1)),1.0);
    }
    @fragment @location(0)
    fn fragment_srgb(input:Vertex) -> Vec4<f32> {
        let display=pixels.sample_nearest(art,input.uv);
        let linear=select(pow((display.rgb+0.055)/1.055,Vec3<f32>(2.4)),
            display.rgb/12.92,display.rgb<=Vec3<f32>(0.04045));
        return Vec4<f32>(linear,display.a);
    }
}
