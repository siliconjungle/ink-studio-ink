module Studio.FieldReflection;
import "portlens_optics.ink" as optics;
import "rig.ink" as r;
import "js_math.ink" as m;
import "pixel_labels.ink" as label;
import "render_shadow_art.ink" as art;

record Plane {id:String,at:r.Point,normal:r.Point,bias:f64,tags:List<String>,}
record Capture {view:List<f64>,equation:List<f64>,bias:f64,}
fn finite(a:r.Point)->Bool {return is_finite(a.x)&&is_finite(a.y)&&is_finite(a.z);}
fn norm(a:r.Point)->f64 {return m.hypot_all([a.x,a.y,a.z]);}
pub fn plane(id:String,at:r.Point,normal:r.Point,bias:f64,tags:List<String>)->Result<Plane,String> {
    if !label.present(id)||!finite(at)||!finite(normal)||norm(normal)<=1e-9f64||!is_finite(bias)||bias<0f64 {
        return Err("Invalid reflection plane");
    }
    return Ok(Plane{id:id,at:at,normal:optics.normal(normal),bias:bias,tags:tags});
}
fn row(v:List<f64>,i:u32,p:Plane)->optics.Row {
    let axis=r.point(v.at_or(i,0f64),v.at_or(i+4,0f64),v.at_or(i+8,0f64));
    return optics.mirror(axis,v.at_or(i+12,0f64),p.normal,r.dot(p.at,p.normal));
}
// Column-major world-to-view matrix. The fourth row can be projective.
pub fn reflectedView(v:List<f64>,p:Plane)->List<f64> {
    let a=row(v,0,p);
    let b=row(v,1,p);
    let c=row(v,2,p);
    return [a.axis.x,b.axis.x,c.axis.x,v.at_or(3,0f64),a.axis.y,b.axis.y,c.axis.y,v.at_or(7,0f64),
        a.axis.z,b.axis.z,c.axis.z,v.at_or(11,0f64),a.offset,b.offset,c.offset,v.at_or(15,1f64)];
}
pub fn captureView(v:List<f64>,p:Plane,eye:r.Point)->Option<Capture> {
    if optics.distance(eye,p.at,p.normal)<=p.bias {return None;}
    let n=p.normal;
    return Some(Capture{view:reflectedView(v,p),equation:[n.x,n.y,n.z,-r.dot(p.at,n)],bias:p.bias});
}
record Bounds {min:r.Point,max:r.Point,feather:f64,}
record Probe {id:String,at:r.Point,size:u32,near:f64,bounds:Option<Bounds>,capture:Option<art.Mask>,}
pub fn probe(id:String,at:r.Point,size:u32,near:f64,bounds:Option<Bounds>,capture:Option<art.Mask>)->Result<Probe,String> {
    let dimensions=size==32||size==64||size==128||size==256;
    if !art.named(id)||!finite(at)||!dimensions||!optics.within(near,0.005f64,10f64) {return Err("Invalid reflection probe");}
    if !bounds.fold(fn(b)=>finite(b.min)&&finite(b.max)&&optics.inside(at,b.min,b.max)&&
        is_finite(b.feather)&&b.feather>=0f64,fn(unit)=>true) {return Err("Probe bounds must enclose its origin");}
    if !art.maskValid(capture) {return Err("Invalid probe capture selection");}
    return Ok(Probe{id:id,at:at,size:size,near:near,bounds:bounds,capture:capture});
}
record Basis {right:r.Point,up:r.Point,forward:r.Point,}
pub fn basis(face:u32)->Basis {
    let sign=choose((face&1)==0,1f64,-1f64);
    let y=face==2||face==3;
    let axis=if face<2 {r.point(sign,0f64,0f64)} else {if y {r.point(0f64,sign,0f64)} else {r.point(0f64,0f64,sign)}};
    let up=if y {r.point(0f64,0f64,-sign)} else {r.point(0f64,1f64,0f64)};
    return Basis{forward:axis,right:r.cross(axis,up),up:up};
}
pub fn probeView(at:r.Point,face:u32)->List<f64> {
    let b=basis(face);
    let u=b.right;
    let v=b.up;
    let w=b.forward;
    return [u.x,v.x,-w.x,0f64,u.y,v.y,-w.y,0f64,u.z,v.z,-w.z,0f64,-r.dot(u,at),-r.dot(v,at),r.dot(w,at),1f64];
}
fn edge(x:f64,lo:f64,hi:f64)->f64 {return m.min(x-lo,hi-x);}
fn exitAt(x:f64,d:f64,lo:f64,hi:f64)->f64 {
    if d>1e-8f64 {return (hi-x)/d;}
    if d< -1e-8f64 {return (lo-x)/d;}
    return 1e308f64;
}
record Projection {ray:r.Point,influence:f64,}
fn inBox(at:r.Point,b:Bounds,point:r.Point,ray:r.Point)->Option<Projection> {
    let lo=b.min;
    let hi=b.max;
    let dist=m.min(edge(point.x,lo.x,hi.x),m.min(edge(point.y,lo.y,hi.y),edge(point.z,lo.z,hi.z)));
    if dist<0f64 || (b.feather>0f64&&dist==0f64) {return None;}
    let weight=if b.feather>0f64 {optics.weight(dist,0f64,b.feather)} else {1f64};
    let t=m.min(exitAt(point.x,ray.x,lo.x,hi.x),
        m.min(exitAt(point.y,ray.y,lo.y,hi.y),exitAt(point.z,ray.z,lo.z,hi.z)));
    let hit=r.sub(r.add(point,r.scale(ray,t)),at);
    return Some(Projection{ray:if norm(hit)>1e-8f64 {hit} else {ray},influence:weight});
}
pub fn project(p:Probe,point:r.Point,ray:r.Point)->Option<Projection> {
    return match p.bounds {
        None=>Some(Projection{ray:ray,influence:1f64}),
        Some(b)=>inBox(p.at,b,point,ray),
    };
}

record Band {lo:f64,hi:f64,}
record Proxy {distance:Option<Band>,roughnessRange:Option<Band>,roughness:f64,probe:Option<String>,probeSize:u32,}
pub fn proxy(roughness:f64)->Proxy {
    return Proxy{distance:Some(Band{lo:7f64,hi:12f64}),roughnessRange:Some(Band{lo:0.5f64,hi:0.85f64}),
        roughness:roughness,probe:None,probeSize:32};
}
fn validBand(b:Band,limit:f64)->Bool {return b.lo>=0f64&&b.lo<=b.hi&&b.hi<=limit;}
pub fn prepareProxy(value:Option<Proxy>)->Result<Option<Proxy>,String> {
    let p=value.fold(fn(q)=>q,fn(unit)=>proxy(0f64));
    let size=p.probeSize;
    if !optics.within(p.roughness,0f64,1f64)||!(size==16||size==32||size==64)||
        !p.probe.fold(fn(id)=>art.named(id),fn(unit)=>true)||
        !p.distance.fold(fn(b)=>validBand(b,10000f64),fn(unit)=>true)||
        !p.roughnessRange.fold(fn(b)=>validBand(b,1f64),fn(unit)=>true) {return Err("Invalid reflection proxy");}
    return Ok(value);
}
pub fn keep(value:f64,band:Option<Band>)->f64 {
    return band.fold(fn(b)=>optics.keep(value,b.lo,b.hi),fn(unit)=>1f64);
}
pub fn planarWeight(p:Proxy,depth:f64)->f64 {
    return keep(depth,p.distance)*keep(p.roughness,p.roughnessRange);
}
pub fn reflected(toward:r.Point,normal:r.Point)->r.Point {
    return r.sub(r.scale(normal,2f64*r.dot(toward,normal)),toward);
}

record Detail {core:f64,along:f64,across:f64,direction:String,rotation:f64,distance:Option<Band>,cluster:u32,}
pub fn detail()->Detail {
    return Detail{core:0.6f64,along:2f64,across:0.55f64,direction:"ripple",rotation:0f64,distance:None,cluster:3};
}
pub fn prepare(value:Option<Detail>)->Result<Option<Detail>,String> {
    let d=value.fold(fn(a)=>a,fn(unit)=>detail());
    let valid=d.distance.fold(fn(b)=>validBand(b,1e6f64)&&optics.distinct(b.lo,b.hi),fn(unit)=>true);
    if !valid||!optics.within(d.core,0f64,1f64)||!optics.within(d.along,0f64,64f64)||
        !optics.within(d.across,0f64,64f64)||!is_finite(m.fround(d.rotation))||
        (d.direction!="ripple"&&d.direction!="surface")||d.cluster<1||d.cluster>16 {return Err("Invalid reflection detail");}
    return Ok(value);
}
pub fn weight(d:Detail,depth:f64)->f64 {
    return d.distance.fold(fn(b)=>optics.weight(depth,b.lo,b.hi),fn(unit)=>0f64);
}
pub fn axis(d:Detail,normal:r.Point,perturbed:r.Point,tangent:r.Point)->r.Point {
    let crest=r.cross(normal,perturbed);
    let along=if d.direction=="ripple"&&norm(crest)>1e-8f64 {optics.normal(crest)} else {tangent};
    if d.rotation==0f64 {return along;}
    return optics.rotate(along,normal,d.rotation);
}
// Return the callback stream in order. A positive cell denotes a block,
// all other rows are subpixel bilinear taps.
pub fn streak(along:f64,across:f64,gain:f64)->List<r.Point> {
    if along==0f64&&across==0f64 {return [r.point(0f64,0f64,gain)];}
    let offsets=[0f64,-1f64,-0.5f64,-2f64,1f64,0.5f64,2f64];
    return offsets.map(fn(q)=>optics.taps(along,across,gain,q));
}
record Pixel {x:f64,y:f64,dx:f64,dy:f64,u:f64,v:f64,depth:f64,blur:f64,scale:f64,}
record Tap {x:f64,y:f64,gain:f64,cell:f64,}
fn shift(p:Pixel,a:r.Point)->Tap {
    let q=optics.tap(p.x,p.y,p.dx,p.dy,p.u,p.v,a.x,a.y);
    return Tap{x:q.x,y:q.y,gain:a.z,cell:0f64};
}
pub fn planar(d:Detail,p:Pixel)->List<Tap> {
    let gains=optics.mix(d.core,weight(d,p.depth));
    let center=Tap{x:p.x,y:p.y,gain:gains.x,cell:0f64};
    var out:List<Tap>=[];
    if gains.x>0f64 {out=[center];}
    if gains.y>0f64 {
        let a=optics.spread(d.along,p.scale,p.blur);
        let b=optics.spread(d.across,p.scale,p.blur);
        out=out.concat(streak(a,b,gains.y).map(fn(t)=>shift(p,t)));
    }
    if gains.z>0f64 {
        let cell=f64_from_u32(d.cluster)*p.scale;
        out=out.concat([Tap{..center,gain:gains.z,cell:choose(cell>1f64,cell,0f64)}]);
    }
    return out;
}

// Pixel centres on a cubemap face. Coordinates beyond a border are allowed
// so a bilinear sampler can project its neighbour onto the adjacent face.
record Texel {face:u32,x:f64,y:f64,}
pub fn directionFor(q:Texel,size:u32)->r.Point {
    let b=basis(q.face);
    let u=(q.x+0.5f64)*2f64/f64_from_u32(size)-1f64;
    let v=(q.y+0.5f64)*2f64/f64_from_u32(size)-1f64;
    return r.add(r.add(b.forward,r.scale(b.right,u)),r.scale(b.up,v));
}
pub fn coordinates(ray:r.Point,size:u32)->Texel {
    let x=m.abs(ray.x);
    let y=m.abs(ray.y);
    let z=m.abs(ray.z);
    let face:u32=if x>=y&&x>=z {choose(ray.x<0f64,1,0)} else {
        if y>=z {choose(ray.y<0f64,3,2)} else {choose(ray.z<0f64,5,4)}
    };
    let b=basis(face);
    let scale=f64_from_u32(size)*0.5f64/r.dot(ray,b.forward);
    let center=(f64_from_u32(size)-1f64)*0.5f64;
    return Texel{face:face,x:center+r.dot(ray,b.right)*scale,y:center+r.dot(ray,b.up)*scale};
}
