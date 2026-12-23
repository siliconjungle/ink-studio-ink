module StudioSculpt;
import "portcurve_implicit.ink" as f;
import "js_math.ink" as m;
import "js_number.ink" as js;
import "rig.ink" as r;
import "geometry_spatial.ink" as spatial;

fn point(a:List<f64>)->r.Point {return r.point(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64));}
fn xyz(a:r.Point)->List<f64> {return [a.x,a.y,a.z];}
fn mag(a:r.Point)->f64 {return m.hypot_all(xyz(a));}
fn clamp(x:f64,hi:f64)->f64 {return m.max(0f64,m.min(hi,x));}
fn mix(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
pub fn local(pose:r.Transform,x:f64,y:f64,z:f64)->List<f64> {return xyz(spatial.inversePoint(pose,r.point(x,y,z)));}
pub fn scaled(distance:f64,scale:f64)->f64 {return distance*scale;}
pub fn shell(distance:f64,high:f64,low:f64)->f64 {return f.shell(distance,high,low);}
pub fn superquadric(x:f64,y:f64,z:f64,rx:f64,ry:f64,rz:f64,p:f64,q:f64)->f64 {return f.superquadric(x,y,z,rx,ry,rz,p,q);}
pub fn loftPoint(x:f64,z:f64,y:f64,center:List<f64>,scale:f64,roll:f64)->List<f64> {return f.loftPoint(x,z,y,center,scale,roll);}
record Box {min:List<f64>,max:List<f64>,}
pub fn symmetric(a:List<f64>)->Box {return Box{min:a.map(fn(n)=>-n),max:a};}
record Band {x:f64,y:f64,z:f64,scale:f64,roll:f64,}
record Section {band:Band,profile:List<List<f64>>,}
record Profile {points:List<List<f64>>,radius:f64,}
fn transform(section:Section)->Profile {
    let b=section.band;
    var radius:f64=0f64;
    var points:Buffer<List<f64>>=Buffer.empty();
    for row in section.profile {
        radius=m.max(radius,m.hypot_all(row));
        points=points.push(f.loftPoint(row.at_or(0,0f64),row.at_or(1,0f64),b.y,[b.x,b.z],b.scale,b.roll));
    }
    return Profile{points:points.freeze(),radius:radius};
}
fn lower(a:r.Point,b:r.Point)->r.Point {return r.point(m.min(a.x,b.x),m.min(a.y,b.y),m.min(a.z,b.z));}
fn upper(a:r.Point,b:r.Point)->r.Point {return r.point(m.max(a.x,b.x),m.max(a.y,b.y),m.max(a.z,b.z));}
fn uniform(x:f64)->r.Point {return r.point(x,x,x);}
fn extend(profile:Profile,band:Band)->List<List<f64>> {
    let d=profile.radius*band.scale;
    return [[band.x-d,band.y,band.z-d],[band.x+d,band.y,band.z+d]];
}
fn bounds(rows:List<List<f64>>)->Box {
    var lo:r.Point=uniform(m.infinity());
    var hi:r.Point=uniform(-m.infinity());
    for row in rows {lo=lower(lo,point(row));hi=upper(hi,point(row));}
    return Box{min:xyz(lo),max:xyz(hi)};
}
fn dummy()->Band {return Band{x:0f64,y:0f64,z:0f64,scale:1f64,roll:0f64};}
record Envelope {box:Box,cost:u32,}
pub fn envelope(sections:List<Section>)->Envelope {
    let bands=sections.map(fn(s)=>s.band);
    var rows:Buffer<List<f64>>=Buffer.empty();
    var i:u32=0;
    var cost:u32=0;
    for section in sections {
        let profile=transform(section);
        if length(profile.points)>cost {cost=length(profile.points);}
        for row in profile.points {rows=rows.push(row);}
        for k in 0..3 {
            if i+k>=1 && i+k<=length(bands) {
                for v in extend(profile,bands.at_or(i+k-1,dummy())) {rows=rows.push(v);}
            }
        }
        i=i+1;
    }
    return Envelope{box:bounds(rows.freeze()),cost:cost*2};
}
record Sample {low:u32,high:u32,t:f64,u:f64,v:f64,scale:f64,height:f64,}
fn sampleBands(a:Band,b:Band,p:r.Point,low:u32,height:f64)->Sample {
    let t=clamp((p.y-a.y)/(b.y-a.y),1f64);
    let px=p.x-mix(a.x,b.x,t);
    let pz=p.z-mix(a.z,b.z,t);
    let angle=a.roll+m.atan2(m.sin(b.roll-a.roll),m.cos(b.roll-a.roll))*t;
    let c=m.cos(angle);
    let s=m.sin(angle);
    let scale=mix(a.scale,b.scale,t);
    return Sample{low:low,high:low+1,t:t,u:(c*px+s*pz)/scale,v:(c*pz-s*px)/scale,scale:scale,height:height};
}
pub fn sample(bands:List<Band>,x:f64,y:f64,z:f64)->Sample {
    var low:u32=0;
    var high:u32=length(bands)-1;
    let height=m.max(bands.at_or(0,dummy()).y-y,y-bands.at_or(high,dummy()).y);
    for step in 0..7 {
        if high>low+1 {
            let mid=quot_or(low+high,2,0);
            if bands.at_or(mid,dummy()).y<=y {low=mid;} else {high=mid;}
        }
    }
    return sampleBands(bands.at_or(low,dummy()),bands.at_or(high,dummy()),r.point(x,y,z),low,height);
}
pub fn loftDistance(row:Sample,a:f64,b:f64)->f64 {return f.intervalDistance(mix(a,b,row.t)*row.scale,row.height);}
record Joint {at:List<f64>,radius:f64,parent:f64,}
record Primitive {origin:r.Point,direction:r.Point,radius:f64,run:f64,shift:f64,slope:f64,}
record Skeleton {box:Box,items:List<Primitive>,}
fn sphere(j:Joint)->Primitive {
    return Primitive{origin:point(j.at),direction:r.zero(),radius:j.radius,run:0f64,shift:0f64,slope:0f64};
}
fn tapered(a:Joint,b:Joint)->Primitive {
    let delta=r.sub(point(b.at),point(a.at));
    let run=mag(delta);
    let rise=b.radius-a.radius;
    if run<=m.abs(rise)+0.00000001f64 {return sphere(if rise>=0f64 {b} else {a});}
    let slope=rise/run;
    return Primitive{origin:point(a.at),direction:r.scale(delta,1f64/run),radius:a.radius,run:run,shift:slope/sqrt(1f64-slope*slope),slope:slope};
}
fn branches(joints:List<Joint>)->List<Bool> {
    var kids:Buffer<Bool>=buffer_fill(length(joints),false);
    for j in joints {if j.parent>=0f64 {kids=kids.set(js.uint32(j.parent),true);}}
    return kids.freeze();
}
pub fn skeleton(joints:List<Joint>,blend:f64)->Skeleton {
    let kids=branches(joints);
    var points:Buffer<List<f64>>=Buffer.empty();
    var items:Buffer<Primitive>=Buffer.empty();
    var i:u32=0;
    for j in joints {
        let extent=uniform(j.radius+blend);
        points=points.push(xyz(r.sub(point(j.at),extent)));
        points=points.push(xyz(r.add(point(j.at),extent)));
        if j.parent>=0f64 {items=items.push(tapered(joints.at_or(js.uint32(j.parent),j),j));}
        else {if !kids.at_or(i,false) {items=items.push(sphere(j));}}
        i=i+1;
    }
    return Skeleton{box:bounds(points.freeze()),items:items.freeze()};
}
fn signed(p:r.Point,j:Primitive)->f64 {
    let v=r.sub(p,j.origin);
    if j.run==0f64 {return mag(v)-j.radius;}
    let axial=r.dot(v,j.direction);
    let radial=sqrt(m.max(0f64,r.dot(v,v)-axial*axial));
    let t=clamp(axial+radial*j.shift,j.run);
    return m.hypot_all([radial,axial-t])-j.radius-j.slope*t;
}
pub fn field(items:List<Primitive>,blend:f64,x:f64,y:f64,z:f64)->f64 {
    let p=r.point(x,y,z);
    var d:f64=m.infinity();
    var first:Bool=true;
    for item in items {
        let near=signed(p,item);
        let h=if blend>0f64 {m.max(0f64,1f64-m.abs(d-near)/blend)} else {0f64};
        d=if first {near} else {m.min(d,near)-0.25f64*blend*h*h};
        first=false;
    }
    return d;
}
record Wave {kind:u32,sheet:Bool,frequency:r.Point,offset:r.Point,size:f64,level:f64,thickness:f64,box:Box,}
pub fn wave(kind:u32,sheet:Bool,scales:List<f64>,phase:List<f64>,level:f64,thickness:f64,box:Box)->Wave {
    let tau=6.283185307179586f64;
    let s=point(scales);
    let size=m.min(s.x,m.min(s.y,s.z))/(if kind==1 {tau} else {tau*2f64});
    return Wave{kind:kind,sheet:sheet,frequency:point(scales.map(fn(x)=>tau/x)),offset:point(phase),size:size,level:level,thickness:thickness,box:box};
}
fn surface(kind:u32,a:f64,b:f64,c:f64)->f64 {
    let s=m.sin(a);
    let t=m.sin(b);
    let u=m.sin(c);
    let p=m.cos(a);
    let q=m.cos(b);
    let v=m.cos(c);
    if kind==0 {return f.gyroid(s,t,u,p,q,v);}
    if kind==1 {return f.schwarz(s,t,u,p,q,v);}
    return f.diamond(s,t,u,p,q,v);
}
pub fn periodic(w:Wave,x:f64,y:f64,z:f64,clip:f64)->f64 {
    let v=(surface(w.kind,x*w.frequency.x+w.offset.x,y*w.frequency.y+w.offset.y,z*w.frequency.z+w.offset.z)-w.level)*w.size;
    let value=if w.sheet {m.abs(v)-w.thickness*0.5f64} else {v};
    return m.max(m.max(value,f.shellTrim(x,y,z,w.box.min,w.box.max)),clip);
}
record Orbit {a:f64,b:f64,c:f64,d:f64,derivative:f64,margin:f64,escaped:Bool,}
fn start(x:f64,y:f64,z:f64,slice:f64)->Orbit {
    return Orbit{a:x,b:y,c:z,d:slice,derivative:1f64,margin:-m.infinity(),escaped:false};
}
fn juliaStep(o:Orbit,k:List<f64>,bailout:f64)->Orbit {
    let aa=o.a*o.a;
    let bb=o.b*o.b;
    let cc=o.c*o.c;
    let dd=o.d*o.d;
    let radius=sqrt(aa+bb+cc+dd);
    let margin=m.max(o.margin,(radius-bailout)/m.max(1f64,o.derivative));
    let twice=2f64*o.a;
    return Orbit{a:aa-bb-cc-dd+k.at_or(0,0f64),b:twice*o.b+k.at_or(1,0f64),c:twice*o.c+k.at_or(2,0f64),d:twice*o.d+k.at_or(3,0f64),
        derivative:o.derivative*(2f64*radius),margin:margin,escaped:radius>bailout};
}
pub fn julia(iterations:u32,k:List<f64>,slice:f64,bailout:f64,x:f64,y:f64,z:f64)->f64 {
    let orbit=repeat_until(iterations+1,start(x,y,z,slice),fn(o)=>o.escaped,fn(i)=>fn(o)=>juliaStep(o,k,bailout));
    return orbit.margin;
}
fn bulbStep(o:Orbit,p:r.Point,power:f64,bailout:f64)->Orbit {
    let radius=sqrt(o.a*o.a+o.b*o.b+o.c*o.c);
    let margin=m.max(o.margin,(radius-bailout)/o.derivative);
    let factor=m.pow(radius,power-1f64);
    let radial=radius*factor;
    let theta=power*m.atan2(m.hypot_all([o.a,o.b]),o.c);
    let phi=power*m.atan2(o.b,o.a);
    let ring=radial*m.sin(theta);
    return Orbit{a:p.x+ring*m.cos(phi),b:p.y+ring*m.sin(phi),c:p.z+radial*m.cos(theta),d:0f64,
        derivative:power*factor*o.derivative+1f64,margin:margin,escaped:radius>bailout};
}
pub fn bulb(iterations:u32,power:f64,bailout:f64,x:f64,y:f64,z:f64)->f64 {
    let p=r.point(x,y,z);
    let orbit=repeat_until(iterations,start(x,y,z,0f64),fn(o)=>o.escaped,fn(i)=>fn(o)=>bulbStep(o,p,power,bailout));
    return orbit.margin;
}
pub fn menger(iterations:u32,gap:f64,x:f64,y:f64,z:f64)->f64 {
    var value:f64=f.boxDistance(x,y,z,[-1f64,-1f64,-1f64],[1f64,1f64,1f64]);
    if value>=gap {return value;}
    var scale:f64=1f64;
    for i in 0..7 {
        if i<iterations {
            let middle=f.orbitMiddle(f.fold(x*scale),f.fold(y*scale),f.fold(z*scale));
            value=m.max(value,(gap-middle)/scale);
            scale=scale*3f64;
        }
    }
    return value;
}
pub fn clipped(x:f64,y:f64,z:f64,lo:List<f64>,hi:List<f64>,value:f64)->f64 {
    return m.max(f.boxDistance(x,y,z,lo,hi),value);
}
