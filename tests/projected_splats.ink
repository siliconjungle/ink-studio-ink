module Studio.ProjectedSplatCheck;
import "../src/render_splats.ink" as s;
import "std:render" as r;
import "std:depth" as d;

fn frame()->d.SizedFrame {
    let pass=r.Pass{vertex:"screen",fragment:"checkCorners",topology:r.Topology.Triangles,
        blend:false,bindings:[],attachments:[r.clear("surface",0xff0000ff)],draw:r.direct(3,1)};
    return d.SizedFrame{textures:[],passes:[d.layer(pass,d.Depth.Disabled)]};
}
graphics {
    @vertex @builtin(position)
    fn screen(@builtin(vertex_index) i:u32)->Vec4<f32> {
        let xy=Vec2<f32>(f32((i<<1u)&2u),f32(i&2u));
        return Vec4<f32>(2.0*xy-Vec2<f32>(1.0),0.0,1.0);
    }
    @fragment @location(0)
    fn checkCorners(@builtin(position) p:Vec4<f32>)->Vec4<f32> {
        // The derivative of (2x-y,y+z,x+2z) mixes all three axes.
        // KIT.deform.apply yields these six exact integer entries.
        let shape=s.splatCarry(Vec3<f32>(4.0,1.0,-1.0),Vec3<f32>(3.0,2.0,7.0),
            Vec3<f32>(2.0,-1.0,0.0),Vec3<f32>(0.0,1.0,1.0),Vec3<f32>(1.0,0.0,2.0));
        if any(shape.first!=Vec3<f32>(15.0,-5.0,-1.0)) || any(shape.rest!=Vec3<f32>(14.0,18.0,28.0)) {
            return Vec4<f32>(1.0,0.0,1.0,1.0);
        }
        // Include reflected, degenerate and sheared ellipses. An exact
        // match to the four independent evaluations produces solid green.
        let x=f32(i32(p.x)%113-56)/64.0;
        let y=f32(i32(p.y)%79-39)/32.0;
        let axes=Vec4<f32>(x,y,y*0.5,x);
        let center=Vec4<f32>(p.xy*1.125,0.5,1.0);
        let q=s.ProjectedSplat(center,Vec4<f32>(1.0),s.splatDiagonals(axes,3.0),Vec4<f32>(0.0),3.0);
        let aligned=s.alignedSplat(center,axes.xy,-0.00004,q.tint,q.attributes);
        for(var i=0u;i<4u;i=i+1u) {
            let attr=Vec4<f32>(x,-y,x+y,f32(i));
            let source=s.ProjectedSplat(center,Vec4<f32>(axes.xyz,0.8125),
                q.diagonals,attr,select(f32(i)-1.0,-3.0,i==3u));
            let packed=s.storeSplat(source);
            let card=s.restoreSplat(packed,i);
            if any(card.center!=center) || any(card.tint!=source.tint) ||
                    any(card.diagonals!=q.diagonals) || any(card.attributes!=attr) ||
                    card.extent!=source.extent {
                return Vec4<f32>(0.0,0.0,1.0,1.0);
            }
            let uv=Vec2<f32>(f32(i&1u),f32(i>>1u))*2.0-Vec2<f32>(1.0);
            let a=center+Vec4<f32>(s.splatOffset(axes,uv*q.extent),0.0,0.0);
            let b=center+Vec4<f32>(uv*axes.xy,-0.00004,0.0);
            if any(s.splatClipCorner(q,uv)!=a) || any(s.splatClipCorner(aligned,uv)!=b) {
                return Vec4<f32>(1.0,0.0,0.0,1.0);
            }
        }
        return Vec4<f32>(0.0,1.0,0.0,1.0);
    }
}
