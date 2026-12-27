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
        // Opposite corners disagree: bilinear interpolation would bend
        // both triangles. The diagonal has one shared value.
        let heights=Vec4<f32>(1.0,3.0,4.0,10.0);
        let field=sampling.triangleSample(heights,uv);
        let ramp=1.0+2.0*uv.x+3.0*uv.y;
        let diagonal=uv.x+uv.y-1.0;
        let slope=select(Vec2<f32>(2.0,3.0),Vec2<f32>(6.0,7.0),diagonal>0.0);
        if length(field-Vec3<f32>(ramp+4.0*max(0.0,diagonal),slope))>0.00001 {return bad;}
        if abs(sampling.triangleSample(heights,Vec2<f32>(0.25,0.75)).x-3.75)>0.00001 {return bad;}
        let tap=sampling.linearTexels(5u,Vec2<f32>(3.0,2.0),uv+Vec2<f32>(1.0,0.0));
        if any(tap.addresses!=Vec4<u32>(6u,7u,9u,10u)) {return bad;}
        let corners=Vec4<u32>(255u,65280u,16711680u,4278190080u);
        let color=sampling.linearRgba(corners,tap.weights);
        let weights=Vec4<f32>((1.0-uv.x)*(1.0-uv.y),uv.x*(1.0-uv.y),(1.0-uv.x)*uv.y,uv.x*uv.y);
        if length(color-weights)>0.00001 {return bad;}
        // Bytes 1..12. The second pixel straddles words one and two.
        let seq=Vec3<u32>(0x04030201u,0x08070605u,0x0c0b0a09u);
        if any(sampling.rgb24Pair(seq,0u)!=Vec2<u32>(0x030201u,0x060504u)) {return bad;}
        if any(sampling.rgb24Pair(seq,1u)!=Vec2<u32>(0x060504u,0x090807u)) {return bad;}
        if any(sampling.rgb24Pair(seq,2u)!=Vec2<u32>(0x050403u,0x080706u)) {return bad;}
        if any(sampling.rgb24Pair(seq,3u)!=Vec2<u32>(0x040302u,0x070605u)) {return bad;}
        if sampling.rgb24Word(8u,3u)!=10u || sampling.rgb24Word(8u,4u)!=11u {return bad;}
        let single=sampling.chartSpan(9u,Vec2<u32>(3u,1u),Vec2<u32>(2u,1u),Vec2<f32>(2.3,0.8));
        if single.first!=12u || single.second!=12u || any(single.weights!=Vec2<f32>(1.0,0.0)) {return bad;}
        let panel=sampling.chartSpan(4u,Vec2<u32>(0u),Vec2<u32>(2u),uv);
        let firstRow=Vec3<u32>(255u,255u,0u);
        let lastRow=Vec3<u32>(4294901760u,65535u,0u);
        let actual=sampling.linearRgb24(firstRow,lastRow,panel);
        let sample=Vec3<f32>(weights.x+weights.w,weights.y+weights.w,weights.z+weights.w);
        if length(actual-sample)>0.00001 {return bad;}
        // Two texels straddle the page directory both horizontally and
        // vertically. Verify all byte offsets, including the last pixel.
        let edge=sampling.linearTexels(0u,Vec2<f32>(48.0,32.0),uv+Vec2<f32>(15.0));
        if any(sampling.tile16(8u,48u,edge.addresses.x)!=Vec2<u32>(8u,255u)) {return bad;}
        if any(sampling.tile16(8u,48u,edge.addresses.y)!=Vec2<u32>(9u,240u)) {return bad;}
        if any(sampling.tile16(8u,48u,edge.addresses.z)!=Vec2<u32>(11u,15u)) {return bad;}
        if any(sampling.tile16(8u,48u,edge.addresses.w)!=Vec2<u32>(12u,0u)) {return bad;}
        if sampling.rgb24Pixel(0x03020100u,0u,0u)!=0x020100u ||
            sampling.rgb24Pixel(0x03020100u,0x07060504u,1u)!=0x050403u ||
            sampling.rgb24Pixel(0x07060504u,0x0b0a0908u,2u)!=0x080706u ||
            sampling.rgb24Pixel(0x0b0a0908u,0u,255u)!=0x0b0a09u {return bad;}
        // 5 green, 3 red-green and 2 blue-green bits, starting at bit 30.
        // Residuals 29, 6 and 3 give RGB (35,39,54) from bases (10,118,140).
        let block=sampling.rgbBlock(Vec2<u32>(0x358c760au,0x20000005u),3u);
        if block.word!=5u || block.shift!=30u {return bad;}
        let restored=sampling.blockRgb24(block,Vec2<u32>(0x40000000u,247u));
        if length(restored*255.0-Vec3<f32>(35.0,39.0,54.0))>0.0001 {return bad;}
        let solid=sampling.rgbBlock(Vec2<u32>(0x00817fffu,0u),63u);
        let white=sampling.blockRgb24(solid,Vec2<u32>(0xffffffffu));
        if length(white*255.0-Vec3<f32>(254.0,255.0,0.0))>0.0001 {return bad;}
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
