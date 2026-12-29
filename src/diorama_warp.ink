module Studio.DioramaWarp;
import "std:json" as j;
import "geometry_math.ink" as g;
import "geometry_spatial.ink" as spatial;
import "geometry_profile.ink" as profile;
import "diorama_shapes.ink" as shapes;
import "portauthor_assets.ink" as assets;
import "portauthor_document.ink" as d;
import "rig.ink" as r;
import "js_math.ink" as math;

record Mirror {axis:r.Point,side:f64,}
record Radial {axis:String,angle:f64,sector:f64,}
record ArrayFold {start:r.Point,step:r.Point,counts:r.Point,}
record Taper {bottom:f64,top:f64,lo:f64,hi:f64,}
enum Mapping {Mirror(Mirror),Polar(Radial),ArrayFold(ArrayFold),Stretch(r.Point),Twist(f64),Bend(f64),Taper(Taper),}
record Warp {origin:r.Point,kind:Mapping,copies:u32,lip:f64,sampleScale:f64,reach:f64,}
record Bound {center:r.Point,radius:f64,}

fn rotate(v:r.Point,a:f64)->r.Point {
    let c=math.cos(a);
    let s=math.sin(a);
    return r.point(v.x*c-v.y*s,v.x*s+v.y*c,v.z);
}
// Swap the rotation plane into XY. The inverse permutation restores it.
fn plane(axis:String,v:r.Point)->r.Point {
    if axis=="x" {return r.point(v.z,v.x,v.y);}
    return if axis=="y" {r.point(v.x,v.z,v.y)} else {v};
}
fn world(axis:String,v:r.Point)->r.Point {
    if axis=="x" {return r.point(v.y,v.z,v.x);}
    return plane(axis,v);
}
fn sectors(v:r.Point,radial:Radial,i:u32,back:Bool)->r.Point {
    // A polar fold evaluates just the sector containing the source solid.
    let p=world(radial.axis,v);
    if !back {return plane(radial.axis,rotate(p,f64_from_u32(i)*radial.sector));}
    let dist=math.hypot(p.x,p.y);
    let half=radial.sector/2f64;
    let angle=g.mod(math.atan2(p.y,p.x)-radial.angle+half,radial.sector)-half+radial.angle;
    return plane(radial.axis,r.point(math.cos(angle)*dist,math.sin(angle)*dist,p.z));
}
fn flip(v:r.Point,mirror:Mirror,i:u32,back:Bool)->r.Point {
    let x=r.dot(mirror.axis,v);
    if back {return g.mad(v,mirror.axis,mirror.side*math.abs(x)-x);}
    return if i==0 {v} else {g.mad(v,mirror.axis,-2f64*x)};
}
fn nearest(x:f64,at:f64,step:f64,n:f64)->f64 {
    if step==0f64||n<=1f64 {return x;}
    return x-step*g.clamp(floor((x-at)/step+0.5f64),0f64,n-1f64);
}
fn repeated(p:r.Point,a:ArrayFold,i:u32,back:Bool)->r.Point {
    let n=a.counts;
    let s=a.step;
    let c=a.start;
    if back {return r.point(nearest(p.x,c.x,s.x,n.x),nearest(p.y,c.y,s.y,n.y),nearest(p.z,c.z,s.z,n.z));}
    let index=f64_from_u32(i);
    let x=floor(index/(ceil(n.y)*ceil(n.z)));
    let y=g.mod(floor(index/ceil(n.z)),ceil(n.y));
    let z=g.mod(index,ceil(n.z));
    return r.add(p,r.point(x*s.x,y*s.y,z*s.z));
}
fn bend(v:r.Point,k:f64,back:Bool)->r.Point {
    let radius=1f64/k;
    let y=radius-v.y;
    if back {
        let sign=math.sign(radius);
        return r.point(math.atan2(v.x*sign,y*sign)/k,radius-math.hypot(v.x,y)*sign,v.z);
    }
    let angle=k*v.x;
    return r.point(y*math.sin(angle),radius-y*math.cos(angle),v.z);
}
fn scale(v:r.Point,k:r.Point,back:Bool)->r.Point {
    return if back {r.point(v.x/k.x,v.y/k.y,v.z/k.z)} else {r.point(v.x*k.x,v.y*k.y,v.z*k.z)};
}
fn taper(v:r.Point,t:Taper,back:Bool)->r.Point {
    let k=r.mix(t.bottom,t.top,r.sat((v.y-t.lo)/(t.hi-t.lo)));
    return scale(v,r.point(k,1f64,k),back);
}
fn transform(w:Warp,q:r.Point,i:u32,back:Bool)->r.Point {
    let p=r.sub(q,w.origin);
    let v=match w.kind {
        Mapping.Mirror(m)=>flip(p,m,i,back),
        Mapping.Polar(a)=>sectors(p,a,i,back),
        Mapping.ArrayFold(a)=>repeated(p,a,i,back),
        Mapping.Stretch(k)=>scale(p,k,back),
        Mapping.Twist(k)=>plane("y",rotate(plane("y",p),(if back {-k} else {k})*p.y)),
        Mapping.Bend(k)=>bend(p,k,back),
        Mapping.Taper(t)=>taper(p,t,back),
    };
    return r.add(w.origin,v);
}
pub fn forward(w:Warp,p:r.Point,copy:u32)->r.Point {return transform(w,p,copy,false);}
pub fn inverse(w:Warp,p:r.Point)->r.Point {return transform(w,p,0,true);}

fn copies(n:f64)->u32 {return u32_from_f64(ceil(n)).fold(fn(value)=>value,fn(u)=>0);}
fn fold(row:j.Json,source:Bound,c:r.Point)->Result<Warp,String> {
    let v=r.sub(source.center,c);
    let base=Warp{kind:Mapping.Twist(0f64),origin:c,copies:1,lip:1f64,sampleScale:1f64,reach:0f64};
    if d.has(row,"polar") {
        let n=d.number(d.get(row,"polar"));
        let axis=if d.has(row,"axis") {d.text(row,"axis")} else {"y"};
        let p=world(axis,v);
        let angle=math.atan2(p.y,p.x);
        let radial=Radial{axis:axis,angle:angle,sector:r.tau()/n};
        if copies(n)==0 {return Err("Invalid polar repeat count");}
        return Ok(Warp{..base,kind:Mapping.Polar(radial),copies:copies(n)});
    }
    if d.has(row,"mirror") {
        let axis=d.text(row,"mirror");
        let normal=if axis=="x" {r.identity().x} else {if axis=="y" {r.identity().y} else {r.identity().z}};
        let mirror=Mirror{axis:normal,side:if r.dot(v,normal)>=0f64 {1f64} else {-1f64}};
        return Ok(Warp{..base,kind:Mapping.Mirror(mirror),copies:2});
    }
    // Repetition is relative to the source center. DIO ignores centre
    // for this fold, unlike the mirror and polar forms.
    let count=if d.has(row,"count") {shapes.vector(row,"count")} else {shapes.uniform(1f64)};
    let n=copies(ceil(count.x)*ceil(count.y)*ceil(count.z));
    if n==0||count.x<=0f64||count.y<=0f64||count.z<=0f64 {return Err("Invalid repeat counts");}
    let grid=ArrayFold{start:source.center,step:shapes.vector(row,"repeat"),counts:count};
    return Ok(Warp{..base,kind:Mapping.ArrayFold(grid),origin:r.zero(),copies:n});
}
pub fn make(row:j.Json,source:Bound,reach:f64)->Result<Warp,String> {
    let c=shapes.vector(row,"centre");
    if d.text(row,"kind")=="fold" {return fold(row,source,c);}
    let base=Warp{kind:Mapping.Twist(0f64),origin:c,copies:1,lip:1f64,sampleScale:1f64,reach:0.06f64};
    if d.has(row,"stretch") {
        let k=shapes.vector(row,"stretch");
        let least=r.min(k.x,r.min(k.y,k.z));
        let most=r.max(k.x,r.max(k.y,k.z));
        if least<=0f64 {return Err("A stretch needs positive scale factors");}
        return Ok(Warp{..base,kind:Mapping.Stretch(k),lip:1f64/least,sampleScale:most,reach:r.max(0.06f64,reach*most)});
    }
    let twist=assets.num(row,"twist",0f64);
    if twist!=0f64 {
        let side=twist*r.min(source.radius,assets.num(row,"wide",source.radius));
        return Ok(Warp{..base,kind:Mapping.Twist(twist),lip:sqrt(1f64+side*side)});
    }
    let arc=assets.num(row,"bend",0f64);
    if arc!=0f64 {return Ok(Warp{..base,kind:Mapping.Bend(arc),lip:1f64+math.abs(arc)});}
    let pair=assets.numbers(d.get(row,"taper"));
    if length(pair)==2 {
        let y=source.center.y-c.y;
        let t=Taper{bottom:pair.at_or(0,1f64),top:pair.at_or(1,1f64),lo:y-source.radius,hi:y+source.radius};
        return Ok(Warp{..base,kind:Mapping.Taper(t),lip:1f64/r.min(1f64,r.min(t.bottom,t.top))});
    }
    return Err("warp: twist, bend, taper, stretch or map");
}
fn folded(w:Warp)->Bool {
    return match w.kind {
        Mapping.Mirror(m)=>true, Mapping.Polar(a)=>true, Mapping.ArrayFold(a)=>true,
        Mapping.Stretch(k)=>false, Mapping.Twist(k)=>false, Mapping.Bend(k)=>false, Mapping.Taper(t)=>false,
    };
}
fn corners(source:Bound,i:u32)->r.Point {
    let p=r.point(f64_from_u32(rem_or(i,3,0))-1f64,f64_from_u32(rem_or(quot_or(i,3,0),3,0))-1f64,
        f64_from_u32(quot_or(i,9,0))-1f64);
    return g.mad(source.center,p,source.radius);
}
pub fn bounds(w:Warp,source:Bound)->Bound {
    if folded(w) {
        if source.radius>1e8f64 {return Bound{center:r.zero(),radius:1e9f64};}
        let inv=1f64/f64_from_u32(w.copies);
        let center=repeat_until(w.copies,r.zero(),fn(q)=>false,fn(i)=>fn(q)=>g.mad(q,forward(w,source.center,i),inv));
        let radius=repeat_until(w.copies,0f64,fn(q)=>false,fn(i)=>fn(size)=>r.max(size,g.dist(center,forward(w,source.center,i))+source.radius));
        return Bound{center:center,radius:radius};
    }
    let box=spatial.boxOf(profile.indices(27).map(fn(i)=>forward(w,corners(source,i),0)));
    let center=r.scale(r.add(box.min,box.max),0.5f64);
    return Bound{center:center,radius:if source.radius>1e8f64 {1e9f64} else {g.dist(box.min,box.max)*0.5f64}};
}
