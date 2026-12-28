module Studio.RenderVolumePixels;

import "render_volume_lighting.ink" as vol;
import "render_splats.ink" as splats;
import "render_grid.ink" as image;
import "render_edge_pixels.ink" as rgb;
import "rig.ink" as r;

// KIT.rendering.volumeLighting.create, rendering/volume-lighting.js.
// This is the Gaussian air pass. The scene supplies world-space dabs and
// the caller's shaded colors in scene order. A Camera uses view rows and
// half spans. The clip distance is separate from the linear fog range.
record Screen {
    base:image.Frame,depth:List<f64>,camera:vol.Camera,focal:f64,clip:f64,dilate:f64,
}
// Two RGBA8 words per pixel: premultiplied RGB and alpha, then
// premultiplied depth, zero, light and alpha. Empty means clear.
record Frame {
    next:vol.Lighting,off:vol.Disabled,clouds:vol.Clouds,screen:Screen,
    enabled:Bool,order:List<u32>,layers:List<u32>,
}
record Stamp {
    x:f64,y:f64,q:splats.Conic,firstX:u32,firstY:u32,width:u32,height:u32,
    depth:f64,alpha:f64,color:r.Point,lit:f64,
}
fn viewSpace(s:Screen,d:vol.Caster)->r.Point {
    return r.apply(s.camera.view,r.sub(d.position,s.camera.eye));
}
fn projection(s:Screen,d:vol.Caster,p:r.Point)->splats.Projection {
    let last=r.point(d.cov.y.y,d.cov.y.z,d.cov.z.z);
    let cov=splats.covariance(d.cov.x,last,p,s.camera.view,f64_from_u32(s.base.w),
        f64_from_u32(s.base.h),s.focal,s.camera.ortho);
    let material=splats.Surface{alpha:d.alpha,projection:0f64,body:false,crisp:false};
    return splats.project(cov,s.dilate,material,false);
}
fn bound(k:f64,n:u32)->u32 {
    return u32_from_f64(r.min(f64_from_u32(n),r.max(0f64,k))).fold(fn(v)=>v,fn(e)=>0);
}
fn center(axis:f64,span:f64,distance:f64,n:u32)->f64 {
    return 0.5f64*(1f64+axis/(span*distance))*f64_from_u32(n);
}
fn projected(s:Screen,d:vol.Caster,color:r.Point,lit:f64)->Option<Stamp> {
    let p=viewSpace(s,d);
    if p.z> -s.clip {return None;}
    let shape=projection(s,d,p);
    if !shape.valid {return None;}
    let c=s.camera;
    let distance=if c.ortho {1f64} else {-p.z};
    let x=center(p.x,c.x,distance,s.base.w);
    let y=center(p.y,c.y,distance,s.base.h);
    let left=bound(-floor(shape.halfX+0.5f64-x),s.base.w);
    let bottom=bound(-floor(shape.halfY+0.5f64-y),s.base.h);
    let right=bound(floor(x+shape.halfX-0.5f64)+1f64,s.base.w);
    let top=bound(floor(y+shape.halfY-0.5f64)+1f64,s.base.h);
    if left>=right || bottom>=top {return None;}
    let depth=r.sat((-p.z-c.near)/(c.far-c.near));
    return Some(Stamp{x:x,y:y,q:shape.q,firstX:left,firstY:bottom,width:right-left,height:top-bottom,
        depth:depth,alpha:d.alpha,color:color,lit:lit});
}

fn unpack(color:u32,aux:u32)->vol.Pixel {
    let blue=f64_from_u32(wrapping_shr(aux,16)&255)/255f64;
    return vol.Pixel{x:0,y:0,depth:0f64,base:r.zero(),air:rgb.unpack(color),
        alpha:f64_from_u32(wrapping_shr(color,24))/255f64,auxBlue:blue,
        auxAlpha:f64_from_u32(wrapping_shr(aux,24))/255f64};
}
fn put(out:Buffer<u32>,i:u32,d:Stamp,a:f64)->Buffer<u32> {
    let old=out.at_or(i,0);
    let aux=out.at_or(i+1,0);
    let p=vol.airOver(unpack(old,aux),d.color,d.lit,a);
    let z=a*d.depth+(1f64-a)*f64_from_u32(aux&255)/255f64;
    let color=(rgb.packed(p.air)&16777215)|wrapping_shl(rgb.byte(p.alpha),24);
    let back=rgb.byte(z)|wrapping_shl(rgb.byte(p.auxBlue),16)|wrapping_shl(rgb.byte(p.auxAlpha),24);
    return out.set(i,color).set(i+1,back);
}
// Draw in bottom-left coordinates, then store into the top-left image.
fn fragment(out:Buffer<u32>,s:Screen,d:Stamp,k:u32)->Buffer<u32> {
    let x=d.firstX+rem_or(k,d.width,0);
    let y=d.firstY+quot_or(k,d.width,0);
    let i=(s.base.h-1-y)*s.base.w+x;
    let g=splats.gaussian(d.q,f64_from_u32(x)+0.5f64-d.x,f64_from_u32(y)+0.5f64-d.y,d.alpha);
    let a=vol.airAlpha(d.alpha,g,d.depth,s.depth.at_or(i,1f64));
    if a<=0f64 {return out;}
    return put(out,2*i,d,a);
}
fn raster(out:Buffer<u32>,s:Screen,d:Stamp)->Buffer<u32> {
    return repeat_until(d.width*d.height,out,fn(b)=>false,fn(k)=>fn(b)=>fragment(b,s,d,k));
}
fn submit(out:Buffer<u32>,s:Screen,view:vol.Picture,i:u32,d:vol.Caster,color:r.Point)->Buffer<u32> {
    // The list of candidate runs and the AIR flag both gate the splat
    // shader. Runs may temporarily include newly recycled solid rows.
    if (d.tag&131072)==0 {return out;}
    let lit=vol.shade(view,i,d,false,0f64,false).light.lit;
    return match projected(s,d,color,lit) {Some(q)=>raster(out,s,q),None=>out,};
}
fn draw(s:Screen,view:vol.Picture,w:vol.Scene,colors:List<r.Point>,ids:List<u32>)->List<u32> {
    if length(ids)==0 {return [];}
    var out:Buffer<u32>=buffer_fill(2*length(s.depth),0);
    for i in ids {
        let d=w.dabs.at_or(i,vol.blankCaster());
        let color=colors.at_or(i,r.zero());
        out=submit(out,s,view,i,d,color);
    }
    return out.freeze();
}
fn valid(s:Screen)->Bool {
    let n=length(s.base.pixels);
    let c=s.camera;
    return n>0 && n<=2147483647 && n==length(s.depth) &&
        f64_from_u32(s.base.w)*f64_from_u32(s.base.h)==f64_from_u32(n) &&
        s.focal>0f64 && s.clip>0f64 && c.x>0f64 && c.y>0f64 && c.near<c.far &&
        is_finite(s.focal+s.clip+c.x+c.y+c.near+c.far+s.dilate);
}
// Reuse the stable, float32 view-depth order from drawAir. A disabled
// frame needs no particle or depth attachments. A mist-only frame still
// uses input at the current view size even though drawAir is inactive.
pub fn drawAir(view:vol.Picture,w:vol.Scene,off:vol.Disabled,s:Screen,colors:List<r.Point>)->Result<Frame,String> {
    let enabled=vol.wants(view.next,w,off,view.clouds.mists);
    let empty=Frame{next:view.next,off:off,clouds:view.clouds,screen:s,enabled:enabled,order:[],layers:[]};
    if !enabled {return Ok(empty);}
    if !valid(s) {return Err("Invalid volume view or depth attachment");}
    let z=s.camera.view.z;
    let pass=vol.drawAir(view.next,w,off,z,-r.dot(z,s.camera.eye),s.base.w,s.base.h);
    if length(pass.order)>0 && length(colors)!=length(w.dabs) {return Err("Expected one color per scene splat");}
    let words=draw(s,view,w,colors,pass.order);
    return Ok(Frame{..empty,next:vol.input(pass.next,s.base.w,s.base.h),order:pass.order,layers:words});
}
fn pixel(f:Frame,i:u32,base:u32)->vol.Pixel {
    let s=f.screen;
    let x=rem_or(i,s.base.w,0);
    let y=s.base.h-1-quot_or(i,s.base.w,0);
    let p=unpack(f.layers.at_or(2*i,0),f.layers.at_or(2*i+1,0));
    return vol.Pixel{..p,x:x,y:y,depth:s.depth.at_or(i,1f64),base:rgb.unpack(base)};
}
// The original post pass applies lit mist before the indexed particle
// palette. Bayer coordinates are relative to the bottom of this view.
pub fn present(f:Frame,a:vol.Air,time:f64)->image.Frame {
    let base=f.screen.base;
    if !f.enabled {return base;}
    var out:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for word in base.pixels {
        let color=vol.composite(f.next,f.off,f.screen.camera,f.clouds,a,time,pixel(f,i,word));
        out=out.push(rgb.packed(color));
        i=i+1;
    }
    return image.Frame{..base,pixels:out.freeze(),alpha:true};
}
