module Studio.SpineSamples;
import "../src/animation_spine.ink" as curve;
import "std:render" as r;
import "std:depth" as d;

fn frame()->d.SizedFrame {
    let pass=r.Pass{vertex:"quad",fragment:"checkSpine",topology:r.Topology.Triangles,
        blend:false,bindings:[],attachments:[r.clear("surface",0xff0000ff)],draw:r.direct(3,1)};
    return d.SizedFrame{textures:[],passes:[d.layer(pass,d.Depth.Disabled)]};
}
graphics {
    @vertex @builtin(position)
    fn quad(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let xy=Vec2<f32>(f32((i<<1u)&2u),f32(i&2u));
        return Vec4<f32>(2.0*xy-Vec2<f32>(1.0),0.0,1.0);
    }
    // Same controls and KIT.spine positions as deform_paths.test.ink.
    @fragment @location(0)
    fn checkSpine(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        let bad=Vec4<f32>(1.0,0.0,0.0,1.0);
        let j=select(11.0,23.0,p.x>0.5);
        let thumb=curve.spineFour(Vec3<f32>(-0.363,-0.168,0.0),Vec3<f32>(-0.951,-0.028,0.196),
            Vec3<f32>(-1.15,0.347,0.484),Vec3<f32>(-0.86088,0.569,0.911),j/23.0);
        let expected=select(Vec3<f32>(-1.06919834,0.09265858,0.28491057),
            Vec3<f32>(-0.86088053,0.56899961,0.91099924),p.x>0.5);
        if !(length(thumb-expected)<0.0002) {return bad;}
        let crest=curve.spineFour(Vec3<f32>(-0.107,2.044,0.0),Vec3<f32>(-0.468,2.353,-0.158),
            Vec3<f32>(-0.389,2.674,-0.154),Vec3<f32>(0.126,2.681,0.059),0.48);
        if !(length(crest-Vec3<f32>(-0.4839009,2.5290025,-0.1791348))<0.0002) {return bad;}
        let at=Vec3<f32>(0.1,p.y,0.3);
        let still=curve.spineFour(at,at,at,at,0.58);
        if !(length(still-at)<0.000001) {return bad;}
        return Vec4<f32>(0.0,1.0,0.0,1.0);
    }
}
