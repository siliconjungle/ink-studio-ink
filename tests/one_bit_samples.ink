module Studio.OneBitSamples;
import "../src/pixel_one_bit.ink" as tone;
import "std:render" as r;
import "std:depth" as d;

fn frame()->d.SizedFrame {
    let pass=r.Pass{vertex:"quad",fragment:"checkOneBit",topology:r.Topology.Triangles,
        blend:false,bindings:[],attachments:[r.clear("surface",0xff0000ff)],draw:r.direct(3,1)};
    return d.SizedFrame{textures:[],passes:[d.layer(pass,d.Depth.Disabled)]};
}
graphics {
    @vertex @builtin(position)
    fn quad(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let xy=Vec2<f32>(f32((i<<1u)&2u),f32(i&2u));
        return Vec4<f32>(2.0*xy-Vec2<f32>(1.0),0.0,1.0);
    }
    @fragment @location(0)
    fn checkOneBit(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        let bad=Vec4<f32>(1.0,0.0,0.0,1.0);
        let xy=p.xy;
        let index=u32(xy.y)*32u+u32(xy.x);
        if tone.rankIndex(xy-Vec2<f32>(32.0,64.0),32u)!=index {return bad;}
        if tone.rankIndex(xy,4u)!=(u32(xy.y)%4u)*4u+u32(xy.x)%4u {return bad;}
        let rank=(f32(index)+0.5)/1024.0;
        let light=tone.inkLuma(Vec3<f32>(0.5));
        if tone.binaryInk(light,0.5,rank)!=select(0.0,1.0,index<512u) {return bad;}
        if tone.binaryInk(0.3,0.3,0.5)!=1.0 || tone.binaryInk(0.72,0.8,0.25)!=0.0 {return bad;}
        let east=tone.directionCells(Vec3<f32>(1.0,0.0,0.0),320.0,1.0,32u);
        if !(length(east-Vec2<f32>(160.0,0.0))<0.05) {return bad;}
        let west=tone.directionCells(Vec3<f32>(-1.0,0.0,0.0),320.0,1.0,32u);
        if !(length(west+Vec2<f32>(160.0,0.0))<0.05) {return bad;}
        let diagonal=tone.directionCells(Vec3<f32>(1.0,0.0,-1.0),320.0,1.0,32u);
        if !(length(diagonal-Vec2<f32>(80.0,0.0))<0.05) {return bad;}
        let center=Vec4<f32>(1.0,2.0,3.0,9.0);
        let far=Vec4<f32>(1.0,7.0,3.0,18.0);
        let sky=Vec4<f32>(0.0,0.0,0.0,-1.0);
        let dx=tone.nearerTangent(center,Vec4<f32>(0.0,2.0,3.0,8.9),far);
        let dy=tone.nearerTangent(center,far,Vec4<f32>(1.0,2.0,4.0,9.0));
        let back=Vec3<f32>(1.0,0.0,0.0);
        let empty=tone.nearerTangent(center,sky,sky);
        if !(length(tone.surfaceCells(center,dx,dy,back,0.5,xy)-Vec2<f32>(2.0,6.0))<0.001) {return bad;}
        if !(length(tone.surfaceCells(center,empty,dy,back,0.5,xy)-Vec2<f32>(6.0,4.0))<0.001) {return bad;}
        if !(length(tone.surfaceCells(sky,dx,dy,back,0.5,xy)-xy)<0.001) {return bad;}
        return Vec4<f32>(0.0,1.0,0.0,1.0);
    }
}
