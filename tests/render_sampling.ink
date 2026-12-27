module Studio.RenderSamplingCheck;
import "../src/render_sampling.ink" as sampling;
import "std:render" as r;
import "std:depth" as d;

fn frame()->d.SizedFrame {
    let pass=r.Pass{vertex:"quad",fragment:"checkSampling",topology:r.Topology.Triangles,
        blend:false,bindings:[],attachments:[r.clear("surface",0xff0000ff)],draw:r.direct(3,1)};
    return d.SizedFrame{textures:[],passes:[d.layer(pass,d.Depth.Disabled)]};
}
graphics {
    @vertex @builtin(position)
    fn quad(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let xy=Vec2<f32>(f32((i<<1u)&2u),f32(i&2u));
        return Vec4<f32>(2.0*xy-Vec2<f32>(1.0),0.0,1.0);
    }
    // Green checks independent colour and alpha interpolation across a
    // non-square subimage, clamped borders and both anisotropic axes.
    @fragment @location(0)
    fn checkSampling(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        let bad=Vec4<f32>(1.0,0.0,0.0,1.0);
        let uv=fract(p.xy/32.0);
        let tap=sampling.linearTexels(5u,Vec2<f32>(3.0,2.0),uv+Vec2<f32>(1.0,0.0));
        if any(tap.addresses!=Vec4<u32>(6u,7u,9u,10u)) {return bad;}
        let corners=Vec4<u32>(255u,65280u,16711680u,4278190080u);
        let color=sampling.linearRgba(corners,tap.weights);
        let weights=Vec4<f32>((1.0-uv.x)*(1.0-uv.y),uv.x*(1.0-uv.y),(1.0-uv.x)*uv.y,uv.x*uv.y);
        if length(color-weights)>0.00001 {return bad;}
        let border=sampling.linearTexels(5u,Vec2<f32>(3.0,2.0),Vec2<f32>(-0.5,2.2));
        if any(border.addresses!=Vec4<u32>(8u,9u,8u,9u)) || length(border.weights)>0.00001 {return bad;}
        let a=sampling.anisotropicFootprint(Vec2<f32>(12.0,0.0),Vec2<f32>(0.0,2.0),4.0);
        let b=sampling.anisotropicFootprint(Vec2<f32>(1.0,0.0),Vec2<f32>(0.0,3.0),4.0);
        let c=sampling.anisotropicFootprint(Vec2<f32>(0.0),Vec2<f32>(0.0),4.0);
        if length(a-Vec4<f32>(3.0,0.0,3.0,4.0))>0.00001 || length(b-Vec4<f32>(0.0,1.0,1.0,3.0))>0.00001 {return bad;}
        if length(c-Vec4<f32>(0.0,0.0,0.0,1.0))>0.00001 {return bad;}
        let start=sampling.firstAnisotropicTap(uv,a);
        if length(start+1.5*a.xy-uv)>0.00001 || abs(sampling.octaveBlend(8.0,8.0))>0.00001 {return bad;}
        return Vec4<f32>(0.0,1.0,0.0,1.0);
    }
}
