module Studio.RenderLiveSurfaceCheck;
import "../src/render_live_surface.ink" as live;
import "std:render" as r;
import "std:depth" as d;

fn frame()->d.SizedFrame {
    let pass=r.Pass{vertex:"quad",fragment:"checkPair",topology:r.Topology.Triangles,
        blend:false,bindings:[],attachments:[r.clear("surface",0xff0000ff)],draw:r.direct(3,1)};
    return d.SizedFrame{textures:[],passes:[d.layer(pass,d.Depth.Disabled)]};
}
graphics {
    @vertex @builtin(position)
    fn quad(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let xy=Vec2<f32>(f32((i<<1u)&2u),f32(i&2u));
        return Vec4<f32>(2.0*xy-Vec2<f32>(1.0),0.0,1.0);
    }
    // Seams from the pinned 0.051 m surface nets, reproduced by
    // rebirth-live-brush.mjs. Compare both location and gradient.
    @fragment @location(0)
    fn checkPair(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        let bad=Vec4<f32>(1.0,0.0,0.0,1.0);
        let blot=live.livePair(Vec3<f32>(0.99601005,0.08748110,0.01763647),
            Vec3<f32>(0.0,0.093,0.0),Vec3<f32>(0.491,0.226,0.396),
            Vec3<f32>(0.0,0.37,0.021),Vec3<f32>(0.415,0.389,0.352),0.117,false);
        if !(length(blot.p-Vec3<f32>(0.438830,0.233500,0.015500))<0.009 &&
            dot(blot.n,Vec3<f32>(0.944651,0.327948,0.009142))>0.995) {return bad;}
        let skim=live.livePair(Vec3<f32>(0.98783960,0.15448464,-0.01753337),
            Vec3<f32>(0.0,0.092,0.0),Vec3<f32>(0.637,0.183,0.465),
            Vec3<f32>(0.03620021,0.251,0.052),Vec3<f32>(0.443,0.257,0.339),0.104,true);
        if !(length(skim.p-Vec3<f32>(0.520751,0.238246,0.013006))<0.021 &&
            dot(skim.n,Vec3<f32>(0.756338,0.651790,-0.055874))>0.995) {return bad;}
        let fold=live.livePair(Vec3<f32>(-0.01425889,-0.99987679,-0.00656395),
            Vec3<f32>(-0.22707257,0.51877829,-0.039),Vec3<f32>(0.336,0.414,0.309),
            Vec3<f32>(0.236,0.45447028,0.066),Vec3<f32>(0.291,0.292,0.261),0.135,true);
        if !(length(fold.p-Vec3<f32>(0.017500,0.197284,0.015500))<0.009 &&
            dot(fold.n,Vec3<f32>(0.197961,-0.979246,0.043458))>0.995) {return bad;}
        let second=p.x>0.5;
        let axis=Vec3<f32>(1.0,0.0,0.0);
        let split=live.livePair(axis,-axis,Vec3<f32>(0.25),axis,Vec3<f32>(0.25),0.1,second);
        if split.p.x!=select(-0.75,1.25,second) {return bad;}
        return Vec4<f32>(0.0,1.0,0.0,1.0);
    }
}
