module Studio.EdgeAntialias;
import "std:render" as render;

// KIT.rendering.edgeAntialias.create. Keep additional bindings in their
// original order around the fragment-only color source.
record Stage {target:render.Texture,present:render.Pass,}
pub fn create(name:String,slot:u32,vertex:String,fragment:String,before:List<render.Binding>,after:List<render.Binding>)->Stage {
    let source=render.Binding{slot:slot,source:name,resource:render.Resource.FloatTexture,vertex:false,fragment:true};
    let image=render.Texture{name:name,scale:1,format:render.TextureFormat.Rgba8Unorm};
    let pass=render.Pass{vertex:vertex,fragment:fragment,topology:render.Topology.Triangles,blend:false,
        attachments:[render.clear("surface",0x000000ff)],bindings:before.concat([source]).concat(after),
        draw:render.direct(3,1)};
    return Stage{target:image,present:pass};
}

// The native presentation pass owns only its color target. A successful
// resize or an incomplete target is remembered until the size changes.
// A zero-size request bypasses the pass without invalidating old storage.
record Resident {stage:Stage,width:u32,height:u32,complete:Bool,}
record Target {next:Resident,attachment:Option<render.Texture>,allocate:Bool,resize:Bool,}
record Disposal {next:Resident,release:Option<render.Texture>,}

pub fn retain(stage:Stage)->Resident {
    return Resident{stage:stage,width:0,height:0,complete:false};
}
pub fn target(s:Resident,w:u32,h:u32,supported:fn(u32,u32)->Bool)->Target {
    if w==0 || h==0 {return Target{next:s,attachment:None,allocate:false,resize:false};}
    let changeSize=w!=s.width || h!=s.height;
    let complete=if changeSize {supported(w,h)} else {s.complete};
    let next=Resident{..s,width:w,height:h,complete:complete};
    let attachment:Option<render.Texture>=if complete {Some(s.stage.target)} else {None};
    return Target{next:next,attachment:attachment,allocate:s.width==0,resize:changeSize};
}
// Presentation dimensions belong to the destination, independently of
// the offscreen texture. Submit this pass only for a complete attachment.
pub fn present(t:Target,w:u32,h:u32)->Option<render.ViewportPass> {
    if !t.attachment.fold(fn(a)=>true,fn(unit)=>false) {return None;}
    let viewport=render.Viewport{x:0,y:0,width:w,height:h};
    return Some(render.with_viewport(t.next.stage.present,Some(viewport)));
}
pub fn dispose(s:Resident)->Disposal {
    let owned:Option<render.Texture>=if s.width>0 {Some(s.stage.target)} else {None};
    return Disposal{next:retain(s.stage),release:owned};
}

// Ink Studio rendering/edge-antialias. Work in the actual displayed RGB
// space, before UI compositing. The 0.88-pixel reconstruction fits inside
// the Sobel neighbourhood, so both linear samples can reuse those 9 texels.
graphics {
    fn edgePixel(source:Texture2D<f32>,at:Vec2<i32>,lo:Vec2<i32>,hi:Vec2<i32>)->Vec3<f32> {
        return textureLoad(source,clamp(at,lo,hi),0).xyz;
    }
    fn edgeAxis(gx:Vec3<f32>,gy:Vec3<f32>)->Vec2<f32> {
        let energy=gx*gx+gy*gy;
        if energy.z>max(energy.x,energy.y) {return Vec2<f32>(gx.z,gy.z);}
        if energy.x>energy.y {return Vec2<f32>(gx.x,gy.x);}
        return Vec2<f32>(gx.y,gy.y);
    }
    fn edgeColor(source:Texture2D<f32>,pixel:Vec2<i32>,lo:Vec2<i32>,hi:Vec2<i32>)->Vec3<f32> {
        let center=edgePixel(source,pixel,lo,hi);
        let dx=Vec2<i32>(1,0);
        let dy=Vec2<i32>(0,1);
        let n=edgePixel(source,pixel+dy,lo,hi);
        let s=edgePixel(source,pixel-dy,lo,hi);
        let e=edgePixel(source,pixel+dx,lo,hi);
        let w=edgePixel(source,pixel-dx,lo,hi);
        let light=max(center,max(max(n,s),max(e,w)));
        let dark=min(center,min(min(n,s),min(e,w)));
        let spread=light-dark;
        let contrast=max(spread.x,max(spread.y,spread.z));
        if contrast<0.045 {return center;}
        let nw=edgePixel(source,pixel-dx+dy,lo,hi);
        let ne=edgePixel(source,pixel+dx+dy,lo,hi);
        let sw=edgePixel(source,pixel-dx-dy,lo,hi);
        let se=edgePixel(source,pixel+dx-dy,lo,hi);
        let gx=ne+2.0*e+se-nw-2.0*w-sw;
        let gy=nw+2.0*n+ne-sw-2.0*s-se;
        let normal=edgeAxis(gx,gy);
        let strength=length(normal);
        if strength<0.15 {return center;}
        let axis=abs(normal);
        let diagonal=min(axis.x,axis.y)/max(axis.x,axis.y);
        let weight=0.83*diagonal*smoothstep(0.045,0.15,contrast);
        if weight<0.025 {return center;}
        // The two opposite samples always use the same unsigned weights.
        let d=axis*(0.88/strength);
        var corners=ne+sw;
        if normal.x*normal.y<0.0 {corners=nw+se;}
        let across=mix(mix(center,0.5*(e+w),d.x),mix(0.5*(n+s),0.5*corners,d.x),d.y);
        return mix(center,across,weight);
    }
}
