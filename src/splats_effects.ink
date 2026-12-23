module StudioSplatEffects;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as n;

record Segment {start:r.Point,axis:r.Point,side:r.Point,size:f64,offset:f64,}
record Projection {ok:Bool,segments:List<Segment>,}
fn valid(a:r.Point)->Bool {let size=m.len(a);return is_finite(size)&&size>1e-8f64;}
pub fn ribbon(points:List<r.Point>,up:r.Point)->Projection {
    var segments:Buffer<Segment>=Buffer.empty();
    var start:r.Point=points.at_or(0,r.zero());
    var offset:f64=0f64;
    var first:Bool=true;
    var ok:Bool=true;
    for end in points {
        if !first {
            let delta=m.sub(end,start);
            let size=m.len(delta);
            let axis=m.norm(delta,r.zero());
            let side=m.cross(axis,up);
            ok=ok&&valid(delta)&&valid(side);
            segments=segments.push(Segment{start:start,axis:axis,side:m.norm(side,r.zero()),size:size,offset:offset});
            offset=offset+size;
        }
        first=false;
        start=end;
    }
    return Projection{ok:ok,segments:segments.freeze()};
}
record UV {u:f64,v:f64,}
pub fn nearest(segments:List<Segment>,p:r.Point)->UV {
    var best:f64=f64_from_bits(9218868437227405312);
    var result:UV=UV{u:0f64,v:0f64};
    var index:u32=0;
    for s in segments {
        let d=m.sub(p,s.start);
        let along=m.dot(d,s.axis);
        let t=r.max(0f64,r.min(s.size,along));
        let q=m.sub(d,m.mul(s.axis,t));
        let distance=m.dot(q,q);
        if !(distance>=best) {
            best=distance;
            let outside=(index==0&&along<0f64)||(index+1==length(segments)&&along>s.size);
            result=UV{u:s.offset+(if outside {along} else {t}),v:m.dot(d,s.side)};
        }
        index=index+1;
    }
    return result;
}
record Basis {ok:Bool,usable:Bool,x:r.Point,y:r.Point,z:r.Point,}
pub fn basis(along:r.Point,across:r.Point,up:r.Point,cylinder:Bool)->Basis {
    let x=m.norm(along,r.zero());
    let y=m.norm(up,r.zero());
    let axis=m.norm(x,r.zero());
    let side=if cylinder {m.cross(y,x)} else {m.sub(across,m.mul(axis,m.dot(axis,across)))};
    let z=m.norm(side,r.zero());
    return Basis{ok:valid(along),usable:valid(side)&&(!cylinder||valid(up)),x:if cylinder {m.cross(z,y)} else {x},y:y,z:z};
}
fn fract(x:f64)->f64 {return x-floor(x);}
pub fn projected(a:Basis,p:r.Point,origin:r.Point,radius:f64)->UV {
    let q=m.sub(p,origin);
    let x=m.dot(q,a.x);
    let z=m.dot(q,a.z);
    if radius==0f64 {return UV{u:x,v:z};}
    let pi=3.141592653589793f64;
    return UV{u:fract(math.atan2(z,x)/(pi*2f64)+1f64)*pi*2f64*radius,v:m.dot(q,a.y)};
}
pub fn axis(p:r.Point,direction:r.Point,offset:f64)->f64 {return m.dot(p,direction)+offset;}
pub fn coverage(value:f64,lo:f64,hi:f64,mode:u32,invert:Bool)->f64 {
    let x=r.min(1f64,r.max(0f64,(value-lo)/(hi-lo)));
    let amount=if mode==0 {x*x*(3f64-2f64*x)} else {if mode==1&&x!=1f64 {0f64} else {x}};
    return if invert {1f64-amount} else {amount};
}
record Image {width:f64,height:f64,frames:f64,channels:f64,fps:f64,wrap:Bool,repeat:Bool,}
record Pixel {frame:f64,offset:f64,}
pub fn texel(img:Image,uv:UV,offset:UV,scale:UV,time:f64)->Pixel {
    let u=(uv.u-offset.u)/scale.u;
    let v=(uv.v-offset.v)/scale.v;
    if !img.wrap&&(u<0f64||v<0f64||u>=1f64||v>=1f64) {return Pixel{frame:0f64,offset:-1f64};}
    let tick=r.max(0f64,floor(time*img.fps));
    let frame=if img.repeat {n.remainder(tick,img.frames)} else {r.min(tick,img.frames-1f64)};
    return Pixel{frame:frame,offset:(floor(fract(v)*img.height)*img.width+floor(fract(u)*img.width))*img.channels};
}
pub fn channel(slot:u32,red:f64,green:f64,blue:f64,alpha:f64)->f64 {
    let a=alpha/255f64;
    if slot==4||a==0f64 {return a;}
    let rgb=r.point(red/255f64,green/255f64,blue/255f64);
    if slot==3 {return a*m.dot(rgb,r.point(0.30f64,0.55f64,0.15f64));}
    return a*(if slot==0 {rgb.x} else {if slot==1 {rgb.y} else {rgb.z}});
}
pub fn pick(random:f64,count:f64)->f64 {return floor(random*count);}
pub fn accepts(draw:f64,weight:f64)->Bool {return draw<m.clamp(weight,0f64,1f64);}
pub fn luma(rgb:r.Point)->f64 {return m.dot(rgb,r.point(0.3f64,0.55f64,0.15f64));}
fn byte(c:u32)->f64 {return f64_from_u32(c&255)/255f64;}
record Surface {position:r.Point,normal:r.Point,view:r.Point,rgb:r.Point,visible:Bool,}
pub fn surface(p:r.Point,normal:r.Point,flags:f64,spin:f64,time:f64,hasEye:Bool,eye:r.Point,grazing:f64,packed:f64)->Surface {
    let rotate=n.remainder(n.round(flags),16f64)==5f64;
    let rotation=m.rot(r.point(0f64,1f64,0f64),time*spin);
    let position=if rotate {r.apply(rotation,p)} else {p};
    let axis=if rotate {r.apply(rotation,normal)} else {normal};
    let view=if hasEye {m.norm(m.sub(eye,position),r.point(0f64,1f64,0f64))} else {axis};
    let facing=m.dot(view,axis);
    let c=n.uint32(packed);
    let high=f64_from_u32(wrapping_shr(c,16));
    let blue=if high>=32768f64 {high-65536f64} else {high};
    let rgb=r.point(byte(c),byte(wrapping_shr(c,8)),blue/255f64);
    return Surface{position:position,normal:axis,view:view,rgb:rgb,visible:!hasEye||(!(facing<0f64)&&!(facing>grazing))};
}
record Emitter {drift:r.Point,speed:f64,spread:f64,gravity:r.Point,size:f64,density:f64,}
record Particle {position:r.Point,width:f64,density:f64,}
fn move(x:f64,v:f64,g:f64,t:f64)->f64 {return x+v*t+0.5f64*g*t*t;}
pub fn emit(e:Emitter,p:r.Point,axis:r.Point,jitter:r.Point,age:f64,phase:f64,width:f64)->Particle {
    let u=m.sub(m.mul(jitter,2f64),r.point(1f64,1f64,1f64));
    let v=m.mad(m.mad(e.drift,axis,e.speed),u,e.spread);
    let q=r.point(move(p.x,v.x,e.gravity.x,age),move(p.y,v.y,e.gravity.y,age),move(p.z,v.z,e.gravity.z,age));
    let alpha=e.density*r.min(1f64,phase*12f64)*(1f64-phase*phase);
    return Particle{position:q,width:e.size*(0.75f64+0.5f64*width),density:alpha};
}
pub fn packed(c:r.Point)->f64 {return c.x+c.y*256f64+c.z*65536f64;}
pub fn rgb(c:r.Point)->f64 {return packed(r.point(n.round(c.x*255f64),n.round(c.y*255f64),n.round(c.z*255f64)));}
pub fn row(p:Particle,color:f64)->List<f64> {
    let s=p.width*p.width;
    return [p.position.x,p.position.y,p.position.z,p.density,s,0f64,0f64,color,s,0f64,s,48f64];
}
