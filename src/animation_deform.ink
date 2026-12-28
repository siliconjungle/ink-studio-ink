module StudioAnimationDeform;
import "animation_raised.ink" as raised;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as js;

pub fn basis(up:r.Point,side:r.Point,explicit:Bool)->r.Matrix {
    let u=m.unit(up);
    let x=r.point(1f64,0f64,0f64);
    let a=if m.abs(u.y)>0.9f64 {x} else {r.cross(r.point(0f64,1f64,0f64),u)};
    let b=if explicit {m.mad(side,u,-r.dot(side,u))} else {a};
    let ax=m.norm(b,x);
    return r.axes(ax,u,r.cross(ax,u));
}
pub fn plane(x:r.Point,y:r.Point)->r.Matrix {
    let u=m.unit(x);
    let v=m.unit(y);
    return r.axes(u,v,r.cross(u,v));
}
fn local(f:r.Matrix,base:r.Point,p:r.Point)->r.Point {return r.apply(f,r.sub(p,base));}
fn world(f:r.Matrix,base:r.Point,q:r.Point)->r.Point {
    return m.mad(m.mad(m.mad(base,f.x,q.x),f.y,q.y),f.z,q.z);
}
pub fn body(f:r.Matrix,base:r.Point,p:r.Point,height:f64,waist:f64,stretch:f64,bx:f64,bz:f64)->r.Point {
    let half=height/2f64;
    let q=local(f,base,p);
    let y=q.y-half;
    let u=y/half;
    let a=1f64-waist;
    let s=r.max(0.05f64,stretch);
    let norm=1f64/sqrt(s*(a*a+2f64*a*waist/3f64+waist*waist/5f64));
    let radius=(a+waist*u*u)*norm;
    let lean=half*(u+1f64)*(u+1f64)*0.25f64;
    return world(f,base,r.point(q.x*radius+bx*lean,(y+half)*s,q.z*radius+bz*lean));
}
// Keep subtraction relative to the pivot even for distant world points.
// KIT.deform.squash
pub fn squash(p:r.Point,pivot:r.Point,axis:r.Point,s:f64,keep:Bool)->r.Point {
    return r.add(pivot,r.apply(m.stretch(m.unit(axis),s,keep),r.sub(p,pivot)));
}
pub fn fold(f:r.Matrix,origin:r.Point,p:r.Point,axis:f64,angle:f64,offset:f64,width:f64)->r.Point {
    let q=local(f,origin,p);
    let c=m.cos(axis);
    let s=m.sin(axis);
    let along=q.x*c+q.y*s;
    let d=-q.x*s+q.y*c-offset;
    if d<=0f64 || m.abs(angle)<1e-7f64 {return p;}
    let sharp=width<1e-6f64;
    let t=if sharp {angle} else {angle*r.min(d,width)/width};
    let rad=width/angle;
    let tail=r.max(0f64,d-width);
    let y0=if sharp {d*m.cos(t)} else {rad*m.sin(t)+tail*m.cos(t)};
    let h0=if sharp {d*m.sin(t)} else {rad*(1f64-m.cos(t))+tail*m.sin(t)};
    let y=y0+(offset-q.z*m.sin(t));
    let h=h0+q.z*m.cos(t);
    return world(f,origin,r.point(along*c-y*s,along*s+y*c,h));
}
pub fn morph(f:r.Matrix,base:r.Point,p:r.Point,height:f64,inflate:f64,taper:f64,arc:f64,twist:f64)->r.Point {
    let q=local(f,base,p);
    let u=r.sat(q.y/height);
    let k=(1f64+inflate*m.sin(r.pi()*u))*(1f64+taper*(2f64*u-1f64));
    let a=twist*u;
    let x=(q.x*m.cos(a)+q.z*m.sin(a))*k;
    let z=(-q.x*m.sin(a)+q.z*m.cos(a))*k;
    if m.abs(arc)<=1e-6f64 {return world(f,base,r.point(x,q.y,z));}
    let h=m.clamp(q.y,0f64,height);
    let theta=arc*h/height;
    let radius=height/arc;
    let over=q.y-h;
    let cx=radius-(radius-x)*m.cos(theta);
    let cy=(radius-x)*m.sin(theta);
    return world(f,base,r.point(cx+over*m.sin(theta),cy+over*m.cos(theta),z));
}
// Static smears use len and dir directly. A moving one remembers its
// most recent direction and leading point even during a stop.
record Smear {
    dir:r.Point,len:f64,front:r.Point,extent:f64,power:f64,
    threshold:f64,gain:f64,max:f64,
}
pub fn smearDefaults()->Smear {
    return Smear{dir:r.point(1f64,0f64,0f64),len:0f64,front:r.zero(),extent:1f64,power:1.6f64,
        threshold:4f64,gain:0.05f64,max:0.6f64};
}
// KIT.deform.smear
pub fn smearMap(o:Smear)->Smear {
    return Smear{..o,dir:m.unit(o.dir),extent:if o.extent==0f64 {1f64} else {o.extent}};
}
pub fn smearWeight(behind:f64,extent:f64,power:f64)->f64 {
    return js.pow(r.sat(behind/extent),power);
}
pub fn smear(p:r.Point,front:r.Point,dir:r.Point,extent:f64,power:f64,size:f64)->r.Point {
    if size==0f64 {return p;}
    let w=smearWeight(r.dot(r.sub(front,p),dir),extent,power);
    return m.mad(p,dir,-size*w);
}
pub fn smearPoint(s:Smear,p:r.Point)->r.Point {
    return smear(p,s.front,s.dir,s.extent,s.power,s.len);
}
record Trail {axis:r.Point,len:f64,keep:Bool,}
pub fn velocity(v:r.Point,threshold:f64,cap:f64,gain:f64)->Trail {
    let speed=m.len(v);
    return Trail{axis:if speed>1e-6f64 {r.scale(v,1f64/speed)} else {v},len:r.min(cap,r.max(0f64,speed-threshold)*gain),keep:speed<=1e-6f64};
}
pub fn smearFrom(s:Smear,v:r.Point,front:Option<r.Point>)->Smear {
    let q=velocity(v,s.threshold,s.max,s.gain);
    return Smear{..s,dir:if q.keep {s.dir} else {q.axis},len:q.len,
        front:front.fold(fn(p)=>p,fn(unit)=>s.front)};
}
pub fn centre(pieces:List<r.Point>)->r.Point {
    var sum:r.Point=r.zero();
    for p in pieces {sum=m.mad(sum,p,1f64/f64_from_u32(length(pieces)));}
    return sum;
}
pub fn burst_velocity(c:r.Point,start:r.Point,i:f64,up:f64,vary:f64,speed:f64)->r.Point {
    let h=raised.launchSeed(i*12.9898f64+4.1f64,43758.5453f64);
    let b=raised.launchSeed(i*78.233f64+1.7f64,12543.123f64);
    let x=c.x-start.x;
    let z=c.z-start.z;
    let radius=js.hypot(x,z);
    let flat=if radius>1e-6f64 {r.point(x/radius,0f64,z/radius)}
        else {r.point(m.cos(b*6.283f64),0f64,m.sin(b*6.283f64))};
    let v=m.unit(r.point(flat.x,up+0.4f64*vary*(b-0.5f64),flat.z));
    return r.scale(v,speed*(1f64-0.4f64*vary+0.8f64*vary*h));
}
pub fn nearest(p:r.Point,centres:List<r.Point>)->u32 {
    var best:f64=1e18f64;
    var index:u32=0;
    var i:u32=0;
    for c in centres {
        let delta=r.sub(p,c);
        let d=r.dot(delta,delta);
        if d<best {best=d;index=i;}
        i=i+1;
    }
    return index;
}
record Burst {point:r.Point,scale:f64,}
record BurstFrame {travel:f64,fall:f64,scale:f64,}
fn integrate(t:f64,drag:f64,g:f64,shrink:f64,life:f64)->BurstFrame {
    if !(t>0f64) {return BurstFrame{travel:0f64,fall:0f64,scale:1f64};}
    let k=if drag>0f64 {(1f64-js.exp(-drag*t))/drag} else {t};
    let s=r.max(0f64,1f64-(1f64-shrink)*js.pow(r.min(1f64,t/life),1.5f64));
    return BurstFrame{travel:k,fall:0.5f64*g*t*t,scale:s};
}
fn translate(p:r.Point,v:r.Point,f:BurstFrame)->r.Point {
    let q=m.mad(p,v,f.travel);
    return r.point(q.x,q.y+f.fall,q.z);
}
pub fn burst(p:r.Point,c:r.Point,v:r.Point,t:f64,drag:f64,g:f64,shrink:f64,life:f64)->Burst {
    if !(t>0f64) {return Burst{point:p,scale:1f64};}
    let f=integrate(t,drag,g,shrink,life);
    return Burst{point:translate(m.lerp(c,p,f.scale),v,f),scale:f.scale};
}
// Each centre has a deterministic launch velocity. The map and the
// indexed piece sampler share that launch, independent of sample order.
record Launch {speed:f64,up:f64,gravity:f64,drag:f64,shrink:f64,life:f64,vary:f64,}
record BurstMap {pieces:List<r.Point>,velocities:List<r.Point>,launch:Launch,}
pub fn burstDefaults()->Launch {
    return Launch{speed:1.6f64,up:0.8f64,gravity:-4f64,drag:1.2f64,shrink:0f64,life:1f64,vary:1f64};
}
// KIT.deform.burst
pub fn burstMap(pieces:List<r.Point>,from:Option<r.Point>,o:Launch)->BurstMap {
    let origin=from.fold(fn(p)=>p,fn(unit)=>centre(pieces));
    let v=pieces.map_indexed(fn(i)=>fn(c)=>burst_velocity(c,origin,f64_from_u32(i),o.up,o.vary,o.speed));
    let launch=Launch{..o,life:if o.life==0f64 || is_nan(o.life) {1f64} else {o.life}};
    return BurstMap{pieces:pieces,velocities:v,launch:launch};
}
// All centres in one burst share the same drag integral, drop and scale.
// A renderer sampling every piece can compute these once per frame.
pub fn burstFrame(s:BurstMap,t:f64)->BurstFrame {
    let o=s.launch;
    return integrate(t,o.drag,o.gravity,o.shrink,o.life);
}
pub fn centersAt(s:BurstMap,f:BurstFrame)->List<r.Point> {
    return s.pieces.map_indexed(fn(i)=>fn(p)=>translate(p,s.velocities.at_or(i,r.zero()),f));
}
fn atPiece(s:BurstMap,index:u32,p:r.Point,t:f64)->Burst {
    let o=s.launch;
    return burst(p,s.pieces.at_or(index,r.zero()),s.velocities.at_or(index,r.zero()),t,
        o.drag,o.gravity,o.shrink,o.life);
}
pub fn piece(s:BurstMap,index:u32,t:f64)->Result<Burst,String> {
    if index>=length(s.pieces) || !is_finite(t) {
        return Err("Burst sampling needs a piece index and a finite time");
    }
    // The centre itself is translated without any radial scaling. Even
    // a non-real scale cannot contaminate the sampled trajectory.
    let frame=burstFrame(s,t);
    let point=translate(s.pieces.at_or(index,r.zero()),s.velocities.at_or(index,r.zero()),frame);
    return Ok(Burst{point:point,scale:frame.scale});
}
pub fn burstPoint(s:BurstMap,p:r.Point,t:f64)->r.Point {
    if !(t>0f64) || length(s.pieces)==0 {return p;}
    return atPiece(s,nearest(p,s.pieces),p,t).point;
}
// A source map may be empty at rest. After launch it has no nearest
// piece to deform about. Preserve that distinction for checked callers.
pub fn checkedBurstPoint(s:BurstMap,p:r.Point,t:f64)->Result<r.Point,String> {
    if t>0f64 && length(s.pieces)==0 {return Err("An active burst needs a piece");}
    return Ok(burstPoint(s,p,t));
}
fn jitter(c:r.Point,fr:f64,amp:f64,i:f64)->f64 {
    return (m.hash(c.x+fr*17.3f64+i*5.1f64,c.y+i*3.7f64,c.z+fr*0.71f64)-0.5f64)*2f64*amp;
}
pub fn boil(p:r.Point,t:f64,fps:f64,amp:f64,cell:f64)->r.Point {
    let frame=floor(t*fps);
    let c=r.point(floor(p.x/cell),floor(p.y/cell),floor(p.z/cell));
    return r.add(p,r.point(jitter(c,frame,amp,1f64),jitter(c,frame,amp,2f64),jitter(c,frame,amp,3f64)));
}
pub fn jacobian(a:r.Point,b:r.Point,c:r.Point,d:r.Point,e:r.Point,f:r.Point,step:f64)->r.Matrix {
    let k=0.5f64/step;
    return r.transpose(r.axes(r.scale(r.sub(a,b),k),r.scale(r.sub(c,d),k),r.scale(r.sub(e,f),k)));
}
pub fn euler(a:r.Point)->r.Matrix {
    let k=r.pi()/180f64;
    let x=m.rot(r.point(1f64,0f64,0f64),a.x*k);
    let y=m.rot(r.point(0f64,1f64,0f64),a.y*k);
    let z=m.rot(r.point(0f64,0f64,1f64),a.z*k);
    return r.multiply(x,r.multiply(y,z));
}
pub fn short_angle(a:f64,b:f64)->f64 {
    return raised.short_angle(a,b);
}
fn closest(a:r.Point,b:r.Point)->r.Point {
    return r.add(a,r.point(short_angle(a.x,b.x),short_angle(a.y,b.y),short_angle(a.z,b.z)));
}
pub fn angles(q:r.Matrix,near:r.Point,use:Bool)->r.Point {
    let degrees=180f64/r.pi();
    let y=js.asin(m.clamp(q.x.z,-1f64,1f64));
    let normal=m.abs(q.x.z)<1f64-1e-12f64;
    let z=if normal {js.atan2(-q.x.y,q.x.x)} else {near.z/degrees};
    let x=if normal {js.atan2(-q.y.z,q.z.z)} else {js.atan2(q.z.y,q.y.y)-js.sign(y)*z};
    let primary=r.scale(r.point(x,y,z),degrees);
    if !use {return primary;}
    let first=closest(near,primary);
    let second=closest(near,r.point(primary.x+180f64,180f64-primary.y,primary.z+180f64));
    return if m.dist(near,first)<=m.dist(near,second) {first} else {second};
}

pub fn emote_field(motion:String,x:f64,y:f64,t:f64,intensity:f64)->List<f64> {
    return raised.emote_field(motion,x,y,t,intensity);
}
record Emote {center:r.Point,right:r.Point,up:r.Point,width:f64,height:f64,
    motion:String,time:f64,speed:f64,intensity:f64,}
pub fn emote(p:r.Point,frame:Emote)->r.Point {
    let delta=r.sub(p,frame.center);
    let x=r.dot(delta,frame.right)/frame.width;
    let y=m.clamp(r.dot(delta,frame.up)/frame.height,-0.5f64,0.5f64);
    let f=emote_field(frame.motion,x,y,frame.time*frame.speed,frame.intensity);
    let across=r.scale(r.scale(frame.right,f.at_or(0,0f64)),frame.width);
    let along=r.scale(r.scale(frame.up,f.at_or(1,0f64)),frame.height);
    return r.add(p,r.add(across,along));
}
record Plant {kind:String,height:f64,width:f64,time:f64,phase:f64,wind:f64,bx:f64,bz:f64,impact:f64,}
fn grass(q:r.Point,h:f64,t:f64,o:Plant)->r.Point {
    let wind=js.sin(o.time*1.1f64+o.phase)*0.055f64+js.sin(o.time*1.83f64+o.phase*0.7f64)*0.022f64;
    let w=t*t;
    let lower=r.min(h*0.34f64,js.hypot(o.bx,o.bz)*0.28f64);
    return r.point(q.x+(wind*h*o.wind+o.bx)*w,q.y-lower*w,q.z+o.bz*w);
}
fn bush(q:r.Point,h:f64,t:f64,o:Plant)->r.Point {
    let angle=m.clamp(-o.bx/h*0.9f64,-0.55f64,0.55f64)+js.sin(o.time*1.2f64+o.phase)*0.012f64*o.wind;
    let w=t*(2f64-t);
    let c=js.cos(angle);
    let s=js.sin(angle);
    let x=r.mix(q.x,q.x*c-q.y*s,w);
    let y=r.mix(q.y,q.x*s+q.y*c,w)-m.clamp(o.bz*0.55f64,-h*0.22f64,h*0.3f64)*w;
    return r.point(x,y,q.z+o.bz*w);
}
fn weight(x:f64,y:f64)->f64 {
    return js.exp(-(x*x/0.009f64+y*y/0.009f64));
}
fn tree(q:r.Point,h:f64,o:Plant)->r.Point {
    let x=q.x/o.width+0.5f64;
    let y=q.y/h;
    let canopy=r.smooth((y-0.44f64)/0.34f64);
    let left=weight(x-0.23f64,y-0.43f64);
    let right=weight(x-0.75f64,y-0.5f64);
    let gust=0.82f64+0.18f64*js.sin(o.time*0.37f64+o.phase*0.3f64);
    let breeze=(js.sin(o.time*0.83f64+o.phase)*0.65f64+js.sin(o.time*1.31f64+o.phase*0.6f64)*0.35f64)*gust*o.wind;
    let branch=left*js.sin(o.time*1.8f64+o.phase)*0.024f64*o.wind;
    let branch2=right*js.sin(o.time*1.6f64+o.phase+1f64)*0.024f64*o.wind;
    let dx=h*(canopy*breeze*0.052f64+branch+branch2);
    let dy=h*canopy*js.sin(o.time*1.12f64+o.phase+x*3f64)*0.014f64*o.wind;
    return r.point(q.x+dx+h*o.impact*(canopy+left*0.28f64+right*0.18f64),
        q.y+dy-h*m.abs(o.impact)*canopy*0.16f64,q.z);
}
pub fn foliage(f:r.Matrix,base:r.Point,p:r.Point,o:Plant)->r.Point {
    let q=local(f,base,p);
    let h=o.height;
    let t=r.sat(q.y/h);
    let value=if o.kind=="grass" {grass(q,h,t,o)}
        else {if o.kind=="bush" {bush(q,h,t,o)} else {tree(q,h,o)}};
    return world(f,base,value);
}

// Keep the artist's local basis fixed while animating the body controls.
record Body {axes:r.Matrix,base:r.Point,height:f64,waist:f64,stretch:f64,bendX:f64,bendZ:f64,}
pub fn bodyRest(base:r.Point,up:r.Point,side:Option<r.Point>,height:f64)->Body {
    let axes=basis(up,side.fold(fn(p)=>p,fn(unit)=>r.zero()),side!=None);
    return Body{axes:axes,base:base,height:if height==0f64 {1f64} else {height},
        waist:0f64,stretch:1f64,bendX:0f64,bendZ:0f64};
}
pub fn bodyPose(form:Body,points:List<r.Point>)->List<r.Point> {
    return points.map(fn(p)=>body(form.axes,form.base,p,form.height,form.waist,form.stretch,form.bendX,form.bendZ));
}
